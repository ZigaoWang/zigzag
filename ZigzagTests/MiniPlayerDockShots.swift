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
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            gradient.colors = [NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.62, alpha: 1).cgColor,
                               NSColor(calibratedRed: 0.86, green: 0.55, blue: 0.36, alpha: 1).cgColor]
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
        for (side, controls, aspect) in [("left", false, 16.0 / 9), ("right", true, 16.0 / 9), ("upright", false, 9.0 / 16), ("folded", false, 16.0 / 9)] {
            if BrowserRootView.sidebarOnRight != (side == "right") { BrowserRootView.sidebarOnRight = side == "right" }
            for dark in [false, true] {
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
                let folded = side == "folded"
                sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: folded ? .show : .undock))
                let card = MiniPlayerView()
                card.siteName = "videos.example"
                let picture = Picture(frame: card.bounds)
                card.addSubview(picture, positioned: .above, relativeTo: card.subviews.first)
                dock.tab = playing
                dock.aspect = aspect
                dock.isFolded = folded
                dock.adopt(card)
                sidebar.dockChanged(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                picture.frame = card.bounds
                if controls { card.debugHover(true) }
                // A turn of the run loop puts the new views' layers in the window's.
                pump(0.3)
                let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
                Tokens.Motion.settle(row)
                row.alphaValue = 1
                picture.frame = card.bounds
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
                #expect(row.frame.minY - dock.frame.maxY == Tokens.Space.x1)
                #expect(dock.frame.height == round(dock.frame.width * 9 / 16))
                #expect(dock.layer?.cornerRadius == row.layer?.cornerRadius)
                // The picture reaches the slot's edges for 16:9, and sits in its middle upright.
                let inContent = content.convert(dock.bounds, from: dock)
                let top = content.isFlipped ? inContent.minY : content.bounds.height - inContent.maxY
                let middle = rep.colorAt(x: Int(inContent.midX * 2), y: Int((top + inContent.height / 2) * 2))?.usingColorSpace(.deviceRGB)
                let edge = rep.colorAt(x: Int((inContent.minX + 12) * 2), y: Int((top + inContent.height / 2) * 2))?.usingColorSpace(.deviceRGB)
                #expect((middle?.blueComponent ?? 0) > 0.2, "\(name): the picture shows in the slot's middle")
                if side == "upright" {
                    #expect((edge?.redComponent ?? 1) < 0.05 && (edge?.blueComponent ?? 1) < 0.05, "\(name): black beside an upright picture")
                }
            }
        }
    }
}
