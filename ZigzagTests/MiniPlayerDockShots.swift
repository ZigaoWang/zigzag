import AppKit
import Testing
@testable import Zigzag

/// Pictures of the mini player docked in the sidebar (#711), light and dark, left and right, for review. Drawn from
/// the window's layers, never captured; written to build/test-logs/shots. A gradient stands in for the video.
@MainActor @Suite(.serialized)
struct MiniPlayerDockShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func render(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let layer = try #require(view.layer)
        let scale: CGFloat = 2
        let size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: scale, y: scale)
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        return rep
    }

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// What stands in for the page's video: a still gradient, under the card's controls.
    private final class Picture: NSView {
        private let gradient = CAGradientLayer()
        static let mid = [NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.62, alpha: 1), NSColor(calibratedRed: 0.86, green: 0.55, blue: 0.36, alpha: 1)]
        /// A snowy, sunlit frame, where white glyphs are hardest to read.
        static let bright = [NSColor(calibratedRed: 0.97, green: 0.97, blue: 0.95, alpha: 1), NSColor(calibratedRed: 0.99, green: 0.9, blue: 0.62, alpha: 1)]
        /// A night scene.
        static let dark = [NSColor(calibratedRed: 0.03, green: 0.04, blue: 0.08, alpha: 1), NSColor(calibratedRed: 0.1, green: 0.12, blue: 0.2, alpha: 1)]
        init(frame: NSRect, colors: [NSColor] = Picture.mid) {
            super.init(frame: frame)
            wantsLayer = true
            gradient.colors = colors.map(\.cgColor)
            gradient.startPoint = CGPoint(x: 0, y: 0)
            gradient.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(gradient)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            gradient.frame = bounds
        }
    }

    @Test func dockedLightAndDarkLeftAndRight() throws {
        let space = Library.shared.spaces[0].id
        let onRight = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight } }
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        let variants: [(String, Bool, CGFloat, CGFloat?, [NSColor])] = [
            ("left", false, 16.0 / 9, nil, Picture.mid), ("right", true, 16.0 / 9, nil, Picture.mid), ("upright", true, 9.0 / 16, nil, Picture.mid),
            ("upright-narrowest", true, 9.0 / 16, Tokens.Metric.sidebarMinWidth, Picture.mid), ("folded", false, 16.0 / 9, nil, Picture.mid),
            ("narrowest-bright", true, 16.0 / 9, Tokens.Metric.sidebarMinWidth, Picture.bright),
            ("widest-dark", true, 16.0 / 9, Tokens.Metric.sidebarMaxWidth, Picture.dark),
        ]
        for (side, controls, aspect, width, colors) in variants {
            let right = side == "right" || side.hasPrefix("widest")
            if BrowserRootView.sidebarOnRight != right { BrowserRootView.sidebarOnRight = right }
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Hacker News")
                let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Big Buck Bunny")
                manager.select(first)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 620), sidebarWidth: width)
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(x: 0, y: 0, width: 900, height: 620)
                controller.root.layoutSubtreeIfNeeded()
                pump(0.5)
                let sidebar = controller.sidebar, dock = sidebar.playerDock
                let folded = side == "folded"
                sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: folded ? .show : .undock))
                let card = MiniPlayerView()
                card.siteName = "videos.example"
                card.dockControl = folded ? nil : .undock
                card.update(Self.video(playing: true))
                let picture = Picture(frame: card.bounds, colors: colors)
                // In the card's rounded clip, where the page sits.
                card.subviews.first?.addSubview(picture)
                dock.tab = playing
                dock.aspect = aspect
                dock.isFolded = folded
                dock.adopt(card)
                sidebar.dockChanged(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                if controls { card.debugHover(true) }
                // A turn of the run loop puts the new views' layers in the window's.
                pump(0.3)
                let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
                Tokens.Motion.settle(row)
                row.alphaValue = 1
                // The picture whole in the card, as the page is fitted in it.
                let fit = min(card.bounds.width, round(card.bounds.height * aspect))
                picture.frame = NSRect(x: round((card.bounds.width - fit) / 2), y: 0, width: fit, height: card.bounds.height)
                let content = try #require(controller.window?.contentView)
                let rep = try render(content)
                let name = "mini-dock-\(side)-\(dark ? "dark" : "light").png"
                let png = try #require(rep.representation(using: .png, properties: [:]))
                try png.write(to: Self.shots.appendingPathComponent(name))
                print("MiniPlayerDockShots \(Self.shots.appendingPathComponent(name).path)")

                // Measured: the slot as wide as its row, a gap above it, and the list ending above the slot.
                #expect(sidebar.dockShows == !folded)
                guard !folded else { continue }
                #expect(dock.frame.minX == row.frame.minX && dock.frame.maxX == row.frame.maxX)
                #expect(row.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap)
                try measureControls(of: card, docked: true, name: name)
                // 16:9, or for an upright picture as tall toward square as the window leaves room for.
                let widest = round(dock.frame.width * 9 / 16)
                #expect(aspect < 1 ? dock.frame.height >= widest && dock.frame.height <= dock.frame.width : dock.frame.height == widest, "\(name): \(dock.frame.size)")
                // One family of corners: the slot's, the card's and the row's alike, a 2-point seam between.
                #expect(dock.layer?.cornerRadius == row.layer?.cornerRadius && card.subviews.first?.layer?.cornerRadius == row.layer?.cornerRadius)
                // The picture reaches the slot's edges for 16:9, and sits in its middle upright.
                let inContent = content.convert(dock.bounds, from: dock)
                let top = content.isFlipped ? inContent.minY : content.bounds.height - inContent.maxY
                let middle = rep.colorAt(x: Int(inContent.midX * 2), y: Int((top + inContent.height / 2) * 2))?.usingColorSpace(.deviceRGB)
                let edge = rep.colorAt(x: Int((inContent.minX + 12) * 2), y: Int((top + inContent.height / 2) * 2))?.usingColorSpace(.deviceRGB)
                if colors == Picture.mid { #expect((middle?.blueComponent ?? 0) > 0.2, "\(name): the picture shows in the slot's middle") }
                if side.hasPrefix("upright") {
                    // The whole slot, whatever the picture's width.
                    #expect(card.frame == dock.bounds, "\(name): the card is \(card.frame)")
                }
                if side == "upright" {
                    #expect((edge?.redComponent ?? 1) < 0.05 && (edge?.blueComponent ?? 1) < 0.05, "\(name): black beside an upright picture")
                }
            }
        }
    }

    /// The docked card for pictures of four shapes, with the pointer on it and not, light and dark: the card as tall
    /// as the shape allows (16:9 to square), the shade and the controls on the whole card, and the row under it its
    /// caption. The page around the picture is a light page, which the card's black covers.
    @Test func dockedShapes() throws {
        let space = Library.shared.spaces[0].id
        let onRight = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight } }
        if onRight { BrowserRootView.sidebarOnRight = false }
        let folder = Self.shots.appendingPathComponent("dock-shapes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shapes: [(String, CGFloat, CGFloat?)] = [("portrait", 9.0 / 16, nil), ("square", 1, nil), ("4x3", 4.0 / 3, nil), ("16x9", 16.0 / 9, nil),
                                                     ("portrait-narrowest", 9.0 / 16, Tokens.Metric.sidebarMinWidth), ("portrait-widest", 9.0 / 16, 320 + Tokens.Sidebar.edge * 2)]
        for (shape, aspect, width) in shapes {
            for dark in [false, true] {
                var idle: NSBitmapImageRep?
                for hovered in [false, true] {
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                    let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Helping Wife. - YouTube Shorts with a long title")
                    manager.select(first)
                    let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 760), sidebarWidth: width)
                    defer { controller.window?.close() }
                    controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    controller.root.frame = NSRect(x: 0, y: 0, width: 900, height: 760)
                    controller.root.layoutSubtreeIfNeeded()
                    pump(0.3)
                    let sidebar = controller.sidebar, dock = sidebar.playerDock
                    sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: .undock))
                    let card = MiniPlayerView()
                    card.dockControl = .undock
                    card.update(Self.video(playing: true))
                    card.pictureAspect = aspect
                    dock.tab = playing
                    dock.aspect = aspect
                    dock.adopt(card)
                    sidebar.dockChanged(animated: false)
                    sidebar.layoutSubtreeIfNeeded()
                    // The page in the card: a light page, the video whole in its middle, as the card places it.
                    let page = NSView(frame: card.bounds)
                    page.wantsLayer = true
                    page.layer?.backgroundColor = NSColor(white: 0.93, alpha: 1).cgColor
                    let size = card.bounds.width / card.bounds.height > aspect
                        ? CGSize(width: card.bounds.height * aspect, height: card.bounds.height) : CGSize(width: card.bounds.width, height: card.bounds.width / aspect)
                    let picture = Picture(frame: NSRect(x: (card.bounds.width - size.width) / 2, y: (card.bounds.height - size.height) / 2,
                                                        width: size.width, height: size.height))
                    page.addSubview(picture)
                    card.debugPageHost.addSubview(page)
                    if hovered { card.debugHover(true) }
                    pump(0.3)
                    let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
                    Tokens.Motion.settle(row)
                    row.alphaValue = 1
                    let content = try #require(controller.window?.contentView)
                    let rep = try render(content)
                    let name = "mini-dock-\(shape)-\(hovered ? "hover" : "idle")-\(dark ? "dark" : "light").png"
                    let png = try #require(rep.representation(using: .png, properties: [:]))
                    try png.write(to: folder.appendingPathComponent(name))
                    print("MiniPlayerDockShots \(folder.appendingPathComponent(name).path) card \(card.bounds.size)")

                    // The card as tall as its shape allows, from 16:9 to square, as wide as the rows.
                    let w = dock.frame.width
                    #expect(sidebar.dockShows, "\(name)")
                    #expect(dock.frame.height == round(w / min(max(aspect, 1), 16.0 / 9)), "\(name): \(dock.frame.size)")
                    #expect(card.frame == dock.bounds, "\(name)")
                    // The row under it is its caption: one edge on each side, the rows' gap between, the volume alone.
                    #expect(row.isCaption, "\(name)")
                    #expect(row.frame.minX == dock.frame.minX && row.frame.maxX == dock.frame.maxX, "\(name): \(row.frame) under \(dock.frame)")
                    #expect(row.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap, "\(name)")
                    #expect(row.playButton.isHidden && row.hideButton.isHidden && row.dockButton.isHidden && !row.muteButton.isHidden, "\(name)")
                    #expect(row.muteButton.frame.maxX == row.bounds.width - SidebarRowView.buttonEdge, "\(name)")
                    // The shade on the whole card, with its corners.
                    let shade = card.debugShade
                    #expect(shade.frame == card.bounds && shade.radius == Tokens.Sidebar.rowRadius, "\(name): shade \(shade.frame)")
                    // Play in the card's middle, the skips as far either side.
                    let frames = card.debugControlFrames
                    let play = try #require(frames["play"]), back = try #require(frames["rewind"]), ahead = try #require(frames["forward"])
                    #expect(abs(play.midX - card.bounds.midX) <= 0.5 && abs(play.midY - card.bounds.midY) <= 0.5, "\(name): play \(play) in \(card.bounds)")
                    #expect(abs((play.midX - back.midX) - (ahead.midX - play.midX)) <= 0.5, "\(name)")
                    try measureControls(of: card, docked: true, name: name)

                    // In pixels: the card's black beside a picture of another shape, none of the page; the shade
                    // reaching both edges alike.
                    let inContent = content.convert(dock.bounds, from: dock)
                    let top = content.isFlipped ? inContent.minY : content.bounds.height - inContent.maxY
                    func pixel(_ x: CGFloat, _ y: CGFloat) -> NSColor? {
                        rep.colorAt(x: Int((inContent.minX + x) * 2), y: Int((top + y) * 2))?.usingColorSpace(.deviceRGB)
                    }
                    let hole = card.debugPictureHole
                    let mid = card.bounds.height / 2
                    if aspect < 1 {
                        let hole = try #require(hole, "\(name): a matte beside the picture")
                        #expect(hole.width < card.bounds.width && hole.height == card.bounds.height)
                        for x in [2, hole.minX - 1, hole.maxX + 1, card.bounds.width - 2] {
                            let c = pixel(x, mid)
                            #expect((c?.redComponent ?? 1) < 0.03 && (c?.greenComponent ?? 1) < 0.03 && (c?.blueComponent ?? 1) < 0.03,
                                    "\(name): black at x \(x), \(String(describing: c))")
                        }
                    } else {
                        #expect(hole == nil, "\(name): the picture fills the card")
                    }
                    if hovered, let idle {
                        // Inside the picture by each side edge, the same darkening on the left as on the right.
                        let span: CGRect = hole ?? card.bounds
                        let edgeX: [CGFloat] = [span.minX + 2, span.maxX - 2]
                        func sum(_ color: NSColor?) -> CGFloat {
                            guard let color else { return 0 }
                            return color.redComponent + color.greenComponent + color.blueComponent
                        }
                        var ratios: [CGFloat] = []
                        for x in edgeX {
                            let px = Int((inContent.minX + x) * 2), py = Int((top + mid) * 2)
                            let a = sum(idle.colorAt(x: px, y: py)?.usingColorSpace(.deviceRGB))
                            let b = sum(pixel(x, mid))
                            ratios.append(a > 0 ? b / a : 0)
                        }
                        #expect(ratios.allSatisfy { $0 > 0.7 && $0 < 0.95 }, "\(name): shaded by \(ratios)")
                        #expect(abs(ratios[0] - ratios[1]) < 0.03, "\(name): shaded by \(ratios)")
                    }
                    if !hovered { idle = rep }
                }
            }
        }
    }

    /// The floating card state by state, for each shape at its smallest and largest: playing and paused at rest, with
    /// the pointer on it, with no picture it can show (protected, or a frame not found) and ended. Measured: the same
    /// margin at every edge, play in the card's middle, every control at least `MiniPlayerView.leastTarget` to press.
    @Test func floatingStateByState() throws {
        let folder = Self.shots.appendingPathComponent("states")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let area = CGSize(width: 1400, height: 900)
        for (shape, aspect) in [("16x9", 16.0 / 9), ("4x3", 4.0 / 3), ("square", 1.0), ("portrait", 9.0 / 16)] {
            for (sizeName, extent) in [("smallest", 0.0), ("largest", 480.0)] {
                let size = MiniPlayerLayout.cardSize(aspect: aspect, extent: extent, in: area)
                for state in ["playing", "paused", "hover", "nopicture", "ended"] {
                    for dark in state == "hover" || state == "nopicture" ? [false, true] : [false] {
                        let pad: CGFloat = 30
                        let frame = NSRect(x: -6000, y: 200, width: size.width + pad * 2, height: size.height + pad * 2)
                        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
                        defer { window.close() }
                        window.isReleasedWhenClosed = false
                        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                        let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
                        content.wantsLayer = true
                        content.layer?.backgroundColor = (dark ? NSColor(white: 0.12, alpha: 1) : NSColor.white).cgColor
                        window.contentView = content
                        let card = MiniPlayerView(frame: NSRect(x: pad, y: pad, width: size.width, height: size.height))
                        card.autoresizingMask = []
                        content.addSubview(card)
                        card.siteName = "youtube.com"
                        card.dockControl = .dock
                        // In the page's place, under the dark card that stands in when no picture can show.
                        card.debugPageHost.addSubview(Picture(frame: card.bounds, colors: Picture.mid))
                        var video = Self.video(playing: state == "playing" || state == "hover" || state == "nopicture")
                        if state == "ended" { video.isPlaying = false; video.hasEnded = true; video.time = 120 }
                        card.update(video)
                        card.showsPicture = state != "nopicture"
                        card.debugHover(state == "hover" || state == "nopicture")
                        pump(0.2)
                        let rep = try render(content)
                        let name = "mini-float-\(shape)-\(sizeName)-\(state)-\(dark ? "dark" : "light").png"
                        try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                        print("MiniPlayerDockShots \(folder.appendingPathComponent(name).path) card \(size)")
                        guard state == "hover" else { continue }
                        try measureControls(of: card, docked: false, name: name)
                        let frames = card.debugControlFrames
                        let play = try #require(frames["play"])
                        #expect(abs(play.midX - card.bounds.midX) <= 0.5 && abs(play.midY - card.bounds.midY) <= 0.5, "\(name)")
                        for (key, f) in frames where key != "time" && key != "site" {
                            #expect(f.width >= MiniPlayerView.leastTarget && f.height >= MiniPlayerView.leastTarget, "\(name): \(key) is \(f.size)")
                        }
                        #expect(card.debugShade.frame == card.bounds, "\(name)")
                    }
                }
            }
        }
    }

    /// The docked card's other states: paused, no picture, folded into its row (which then offers Show Video), and
    /// in the narrowest and widest sidebars on either side. Measured: every control's target at least
    /// `MiniPlayerView.leastTarget`, by where the pointer finds it.
    @Test func dockedStateByState() throws {
        let space = Library.shared.spaces[0].id
        let onRight = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight } }
        let folder = Self.shots.appendingPathComponent("states")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let variants: [(String, Bool, CGFloat?)] = [("paused", false, nil), ("nopicture", false, nil), ("folded", false, nil),
                                                    ("narrowest-right", true, Tokens.Metric.sidebarMinWidth), ("widest-left", false, Tokens.Metric.sidebarMaxWidth)]
        for (state, right, width) in variants {
            if BrowserRootView.sidebarOnRight != right { BrowserRootView.sidebarOnRight = right }
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Big Buck Bunny - YouTube")
                manager.select(first)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 760), sidebarWidth: width)
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(x: 0, y: 0, width: 900, height: 760)
                controller.root.layoutSubtreeIfNeeded()
                pump(0.3)
                let sidebar = controller.sidebar, dock = sidebar.playerDock
                let folded = state == "folded"
                sidebar.setNowPlaying([(tab: playing, paused: state == "paused")], dock: (tab: playing, control: folded ? .show : .undock))
                let card = MiniPlayerView()
                card.dockControl = .undock
                card.update(Self.video(playing: state != "paused"))
                card.debugPageHost.addSubview(Picture(frame: NSRect(x: 0, y: 0, width: 400, height: 400), colors: Picture.mid))
                card.showsPicture = state != "nopicture"
                dock.tab = playing
                dock.isFolded = folded
                dock.adopt(card)
                sidebar.dockChanged(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                if state == "nopicture" || state.hasPrefix("narrowest") || state.hasPrefix("widest") { card.debugHover(true) }
                pump(0.3)
                let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
                Tokens.Motion.settle(row)
                row.alphaValue = 1
                let content = try #require(controller.window?.contentView)
                let rep = try render(content)
                let name = "mini-dock-\(state)-\(dark ? "dark" : "light").png"
                try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                print("MiniPlayerDockShots \(folder.appendingPathComponent(name).path) card \(card.bounds.size)")
                if folded {
                    // Folded, the row is a full row again, and Show Video brings the card back.
                    #expect(!row.isCaption && row.dockControl == .show && !row.dockButton.isHidden && !row.playButton.isHidden, "\(name)")
                    continue
                }
                #expect(row.isCaption, "\(name)")
                guard card.debugControlFrames["close"] != nil, state != "paused" else { continue }
                try measureControls(of: card, docked: true, name: name)
                // Each top button takes a press anywhere in a 28-point square on its middle, the nearest where two reach.
                let frames = card.debugControlFrames
                for key in ["dock", "minimize", "close"] {
                    let f = try #require(frames[key])
                    let reach = (MiniPlayerView.leastTarget - 0.5) / 2
                    for (dx, dy) in [(0.0, -reach), (0.0, reach)] {
                        #expect(card.debugHit(at: NSPoint(x: f.midX + dx, y: max(0.5, f.midY + dy))) == key, "\(name): \(key) at \(dx), \(dy)")
                    }
                }
                #expect(card.debugHit(at: NSPoint(x: frames["close"]!.maxX + 3, y: frames["close"]!.midY)) == "close", "\(name)")
            }
        }
    }

    /// A now-playing row offering Show Video, with the glyph for where the video goes.
    @Test func aRowOfferingShowVideo() throws {
        let space = Library.shared.spaces[0].id
        let folder = Self.shots.appendingPathComponent("states")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for docks in [false, true] {
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Big Buck Bunny - YouTube")
                manager.select(first)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 760))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(x: 0, y: 0, width: 900, height: 760)
                controller.root.layoutSubtreeIfNeeded()
                pump(0.3)
                let sidebar = controller.sidebar
                sidebar.setNowPlaying([(tab: playing, paused: false)], showable: [playing.id], showDocks: docks)
                sidebar.layoutSubtreeIfNeeded()
                pump(0.3)
                let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
                Tokens.Motion.settle(row)
                row.alphaValue = 1
                #expect(row.dockControl == .show && row.dockButton.symbol == (docks ? SidebarView.toggleSymbol(onRight: BrowserRootView.sidebarOnRight) : "pip"))
                let rep = try render(try #require(controller.window?.contentView))
                let name = "row-show-video-\(docks ? "sidebar" : "floating")-\(dark ? "dark" : "light").png"
                try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                let place = row.convert(row.bounds, to: nil)
                print("MiniPlayerDockShots \(folder.appendingPathComponent(name).path) row \(place)")
            }
        }
    }

    /// Settings › Tabs' Video rows with Mini player among them, light and dark: its title, line and choice on the same
    /// edges as the rows around it.
    @Test func theSettingSitsWithTheVideoRows() throws {
        let folder = Self.shots.appendingPathComponent("states")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func rows(in view: NSView) -> [FormRow] { view.subviews.flatMap { ($0 as? FormRow).map { [$0] } ?? rows(in: $0) } }
        for dark in [false, true] {
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 820, height: 2400), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let settings = SettingsView(pane: .tabs)
            settings.frame = NSRect(x: 0, y: 0, width: 820, height: 2400)
            window.contentView?.addSubview(settings)
            settings.layoutSubtreeIfNeeded()
            pump(0.2)
            let all = rows(in: settings)
            let video = ["Show a mini player when you switch tabs", "Show a mini player when you leave Zigzag", "Mini player", "Full screen videos fill"]
            let found = try video.map { name in try #require(all.first { $0.debugTitle == name }, "\(name)") }
            let frames = found.map { settings.convert($0.bounds, from: $0) }
            print("MiniPlayerDockShots settings rows " + zip(video, frames).map { "\($0) \(NSStringFromRect($1))" }.joined(separator: ", "))
            // One column: the same left and right edges as its neighbors, its line under its title as theirs are.
            for frame in frames { #expect(frame.minX == frames[0].minX && frame.maxX == frames[0].maxX, "\(frame)") }
            let place = settings.debugMiniPlayerPlace, fill = try #require(found[3].subviews.first { $0 is DropdownButton })
            let a = settings.convert(place.bounds, from: place), b = settings.convert(fill.bounds, from: fill)
            #expect(a.maxX == b.maxX && a.height == b.height, "Mini player's choice \(a), Full screen's \(b)")
            #expect(abs((a.midY - frames[2].minY) - (b.midY - frames[3].minY)) <= 0.5, "the choice sits in its row as Full screen's does")
            let titleX = found.map { row in row.debugDetail.convert(row.debugDetail.bounds, to: settings).minX }
            #expect(Set(titleX).count == 1, "detail lines start at \(titleX)")
            // The group, drawn.
            let union = frames.reduce(frames[0]) { $0.union($1) }.insetBy(dx: -16, dy: -16)
            let rep = try render(settings)
            let scale: CGFloat = 2
            let top = settings.isFlipped ? union.minY : settings.bounds.height - union.maxY
            let crop = try #require(rep.cgImage?.cropping(to: CGRect(x: union.minX * scale, y: top * scale, width: union.width * scale, height: union.height * scale)))
            let name = "settings-video-\(dark ? "dark" : "light").png"
            try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
            print("MiniPlayerDockShots \(folder.appendingPathComponent(name).path)")
        }
    }

    private static func video(playing: Bool) -> PageVideo {
        PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 640, height: 360), natural: CGSize(width: 1280, height: 720),
                  isPlaying: playing, time: 40, duration: 120)
    }

    /// The floating card on a page, light and dark, over a bright and a dark frame: idle (paused, its play button
    /// alone) and with the pointer on it (minimize hovered).
    @Test func floatingIdleAndHovered() throws {
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        for dark in [false, true] {
            for (frameName, colors) in [("bright", Picture.bright), ("dark", Picture.dark)] {
                for state in ["idle", "hover", "pressed"] {
                    let hovered = state != "idle"
                    let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 380, height: 240), styleMask: [.borderless], backing: .buffered, defer: false)
                    defer { window.close() }
                    window.isReleasedWhenClosed = false
                    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    let content = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 240))
                    content.wantsLayer = true
                    content.layer?.backgroundColor = (dark ? NSColor(white: 0.12, alpha: 1) : NSColor.white).cgColor
                    window.contentView = content
                    let card = MiniPlayerView(frame: NSRect(x: 30, y: 30, width: 320, height: 180))
                    card.autoresizingMask = []
                    content.addSubview(card)
                    card.siteName = "youtube.com"
                    card.dockControl = .dock
                    let picture = Picture(frame: card.bounds, colors: colors)
                    card.subviews.first?.addSubview(picture)
                    card.update(Self.video(playing: hovered))
                    card.debugHover(hovered)
                    if state == "hover" { card.debugButton("minimize", "hover") }
                    // Pressing play, the pointer then on the time line.
                    if state == "pressed" {
                        // Held still: a picture drawn from the layers can't show the press's scale.
                        Tokens.Motion.debugReduceMotion = true
                        card.debugButton("play", "press")
                        Tokens.Motion.debugReduceMotion = false
                        card.debugTimeHot(true)
                    }
                    pump(0.3)
                    let rep = try render(content)
                    let name = "mini-float-\(frameName)-\(state)-\(dark ? "dark" : "light").png"
                    let png = try #require(rep.representation(using: .png, properties: [:]))
                    try png.write(to: Self.shots.appendingPathComponent(name))
                    print("MiniPlayerDockShots \(Self.shots.appendingPathComponent(name).path)")
                    if state == "hover" { try measureControls(of: card, docked: false, name: name) }
                }
            }
        }
    }

    /// The card as it first shows, a still of the video in it, and settled, its page in it: floating and docked,
    /// light and dark. Measured: the picture fills the same place in both, so nothing changes as the page takes over.
    @Test func firstFrameAndSettled() throws {
        let folder = Self.shots.appendingPathComponent("at-once")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let space = Library.shared.spaces[0].id
        let onRight = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight } }
        if onRight { BrowserRootView.sidebarOnRight = false }
        // The video's frame as its page shows it, for the still.
        func picture(_ size: CGSize) throws -> CGImage {
            let view = Picture(frame: NSRect(origin: .zero, size: size))
            view.layoutSubtreeIfNeeded()
            return try #require(try render(view).cgImage)
        }
        func color(_ rep: NSBitmapImageRep, _ point: NSPoint) -> [CGFloat] {
            let c = rep.colorAt(x: Int(point.x * 2), y: Int(point.y * 2))?.usingColorSpace(.deviceRGB)
            return [c?.redComponent ?? 0, c?.greenComponent ?? 0, c?.blueComponent ?? 0]
        }
        for dark in [false, true] {
            var middles: [String: [CGFloat]] = [:]
            for state in ["first", "settled"] {
                // Floating.
                let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 380, height: 240), styleMask: [.borderless], backing: .buffered, defer: false)
                defer { window.close() }
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let content = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 240))
                content.wantsLayer = true
                content.layer?.backgroundColor = (dark ? NSColor(white: 0.12, alpha: 1) : NSColor.white).cgColor
                window.contentView = content
                let card = MiniPlayerView(frame: NSRect(x: 30, y: 30, width: 320, height: 180))
                card.autoresizingMask = []
                content.addSubview(card)
                card.siteName = "youtube.com"
                card.dockControl = .dock
                card.update(Self.video(playing: true))
                if state == "first" {
                    card.setStill(try picture(card.bounds.size), animated: false)
                } else {
                    card.debugPageHost.addSubview(Picture(frame: card.bounds))
                }
                pump(0.3)
                let rep = try render(content)
                let name = "mini-floating-\(state)-\(dark ? "dark" : "light").png"
                try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name))
                print("MiniPlayerDockShots \(folder.appendingPathComponent(name).path)")
                middles["floating \(state)"] = color(rep, NSPoint(x: 190, y: 120))

                // Docked.
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Hacker News")
                let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Big Buck Bunny")
                manager.select(first)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 620))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(x: 0, y: 0, width: 900, height: 620)
                controller.root.layoutSubtreeIfNeeded()
                pump(0.5)
                let sidebar = controller.sidebar, dock = sidebar.playerDock
                sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: .undock))
                let docked = MiniPlayerView()
                docked.siteName = "videos.example"
                docked.dockControl = .undock
                docked.update(Self.video(playing: true))
                dock.tab = playing
                dock.aspect = 16.0 / 9
                dock.adopt(docked)
                sidebar.dockChanged(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                if state == "first" {
                    docked.setStill(try picture(docked.bounds.size), animated: false)
                } else {
                    docked.debugPageHost.addSubview(Picture(frame: docked.bounds))
                }
                pump(0.3)
                let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
                Tokens.Motion.settle(row)
                row.alphaValue = 1
                let whole = try #require(controller.window?.contentView)
                let shot = try render(whole)
                let dockedName = "mini-docked-\(state)-\(dark ? "dark" : "light").png"
                try #require(shot.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(dockedName))
                print("MiniPlayerDockShots \(folder.appendingPathComponent(dockedName).path)")
                let inContent = whole.convert(dock.bounds, from: dock)
                let top = whole.isFlipped ? inContent.minY : whole.bounds.height - inContent.maxY
                middles["docked \(state)"] = color(shot, NSPoint(x: inContent.midX, y: top + inContent.height / 2))
                #expect(sidebar.dockShows && row.isCaption, "\(dockedName)")
            }
            // The still's picture is where the page's will be: the same color in the card's middle, and never black.
            for place in ["floating", "docked"] {
                let first = try #require(middles["\(place) first"]), settled = try #require(middles["\(place) settled"])
                #expect(zip(first, settled).allSatisfy { abs($0 - $1) < 0.06 }, "\(place) \(dark): \(first) then \(settled)")
                #expect(first.reduce(0, +) > 0.5, "\(place) \(dark): the still is empty")
            }
        }
    }

    /// The controls' places, measured: the same margin at every edge, nothing touching.
    private func measureControls(of card: MiniPlayerView, docked: Bool, name: String) throws {
        card.layoutSubtreeIfNeeded()
        let frames = card.debugControlFrames
        print("MiniPlayerDockShots \(name) card \(card.bounds.size) " + frames.sorted { $0.key < $1.key }.map { "\($0.key) \(NSStringFromRect($0.value))" }.joined(separator: ", "))
        let w = card.bounds.width, h = card.bounds.height
        let sizes: MiniPlayerView.Sizes = docked ? .docked(width: w) : .floating
        let pad = sizes.inset
        let close = try #require(frames["close"]), time = try #require(frames["time"])
        // Docked, the row below names the site: no site name on the card.
        #expect((frames["site"] == nil) == docked, "\(name)")
        if let site = frames["site"] { #expect(site.minX == pad && site.minY == pad, "\(name)") }
        // The site's name: a capsule, its words a quiet pill's pad from the round end.
        let siteButton = card.debugSiteButton
        if !siteButton.isHidden, siteButton.showsName {
            print("MiniPlayerDockShots \(name) site radius \(siteButton.layer?.cornerRadius ?? 0) height \(siteButton.bounds.height) trail \(siteButton.debugNameTrail)")
            #expect(abs(siteButton.debugNameTrail - MiniPlayerSiteButton.wordsPad) < 0.01, "\(name): name trail \(siteButton.debugNameTrail)")
        }
        PanelPolishShots.expectCapsuleButtons(in: card)
        #expect(close.maxX == w - pad && close.minY == pad, "\(name)")
        // The time line as far from the bottom and sides as the corner glyphs' ink is from the top and sides.
        let margin = card.debugMargin
        #expect(margin > pad && margin < pad + sizes.top / 2, "\(name): margin \(margin)")
        #expect(time.minX == margin && time.maxX == w - margin && time.midY + sizes.line / 2 == h - margin, "\(name)")
        // Nothing touching: at least the row's gap between any two.
        let shown = frames.filter { $0.key != "time" }
        for (a, one) in shown {
            for (b, other) in shown where a < b {
                #expect(!one.insetBy(dx: -sizes.gap / 2 + 0.5, dy: -sizes.gap / 2 + 0.5).intersects(other), "\(name): \(a) and \(b) touch")
            }
            #expect(one.minX >= pad && one.maxX <= w - pad && one.minY >= pad && one.maxY <= time.minY, "\(name): \(a) out of its room")
        }
    }
}
