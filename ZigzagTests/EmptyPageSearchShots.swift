import AppKit
import Testing
@testable import Zigzag

/// Pictures of the empty page with its search field and favorites (#1035), light and dark, for review. Drawn from the
/// window's layers over a stand-in desktop, never captured; written to build/test-logs/shots as empty-<look>-<state>.
@MainActor @Suite(.serialized)
struct EmptyPageSearchShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private struct Look { var name: String, dress: (inout SpaceInfo) -> Void }
    private struct State {
        var name: String, favorites = 3, form = BrowserRootView.SidebarForm.full, top = false, bookmarks = false, onRight = false, open = false, hover = false
        var size = NSSize(width: 1100, height: 720), position: [String: Double] = [:], isPrivate = false, swipe = false
    }

    private static let states: [State] = [
        State(name: "3"), State(name: "0", favorites: 0), State(name: "12", favorites: 12), State(name: "12-hover", favorites: 12, hover: true),
        State(name: "folded", form: .folded), State(name: "hidden", form: .hidden), State(name: "right", onRight: true),
        State(name: "bar", top: true), State(name: "bar-bookmarks", top: true, bookmarks: true),
        State(name: "small", favorites: 12, size: NSSize(width: 560, height: 400)), State(name: "short", favorites: 12, size: NSSize(width: 900, height: 480)),
        State(name: "open", open: true), State(name: "right-folded", form: .folded, onRight: true), State(name: "swipe", favorites: 12, swipe: true),
    ]

    private static func looks(picture: String) -> [Look] {
        [Look(name: "glass") { $0.translucency = 0.6 },
         Look(name: "color") { $0 = $0.withDefaultColors(NSApp.effectiveAppearance.isDark ? .navy : .coral); $0.translucency = nil },
         Look(name: "white") { $0 = $0.withDefaultColors(.snow); $0.translucency = nil },
         Look(name: "graphite") { $0 = $0.withDefaultColors(.graphite); $0.translucency = nil },
         Look(name: "picture") { _ in }]
    }

    private func save(_ view: NSView, _ name: String, dark: Bool, crop: NSRect? = nil) throws {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let layer = try #require(view.layer), scale: CGFloat = 2, size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: scale, y: scale)
        // The desktop as glass shows it.
        let ends = dark ? [CGColor(srgbRed: 0.15, green: 0.17, blue: 0.22, alpha: 1), CGColor(srgbRed: 0.26, green: 0.22, blue: 0.27, alpha: 1)]
            : [CGColor(srgbRed: 0.8, green: 0.86, blue: 0.92, alpha: 1), CGColor(srgbRed: 0.92, green: 0.87, blue: 0.84, alpha: 1)]
        let gradient = try #require(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: ends as CFArray, locations: nil))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("empty-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// A photo's range: a bright sky, dark hills and a busy middle.
    private func picture() throws -> String {
        let size = NSSize(width: 1600, height: 1000)
        let image = NSImage(size: size, flipped: true) { rect in
            NSGradient(colors: [NSColor(srgbRed: 0.35, green: 0.6, blue: 0.85, alpha: 1), NSColor(srgbRed: 0.98, green: 0.93, blue: 0.8, alpha: 1)])?.draw(in: rect, angle: 90)
            for (i, shade) in [0.55, 0.35, 0.18].enumerated() {
                let hill = NSBezierPath()
                let base = 480 + CGFloat(i) * 150
                hill.move(to: NSPoint(x: 0, y: size.height))
                for x in stride(from: CGFloat(0), through: size.width, by: 20) { hill.line(to: NSPoint(x: x, y: base + sin(x / (130 + CGFloat(i) * 60) + CGFloat(i)) * 60)) }
                hill.line(to: NSPoint(x: size.width, y: size.height))
                NSColor(srgbRed: shade * 0.7, green: shade, blue: shade * 0.9, alpha: 1).setFill()
                hill.fill()
            }
            return true
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("empty-search-\(UUID().uuidString).png")
        let data = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        return try #require(SpaceBackground.store(file, for: UUID(), screen: CGSize(width: 1600, height: 1000)))
    }

    private func take(_ look: Look, _ state: State, dark: Bool, picture: String) throws {
        let app = NSApp.appearance
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { NSApp.appearance = app }
        try AddressOptionsTests.with(["addressBarPlace": state.top ? "always" : "off", BookmarksBar.key: state.bookmarks]) {
            try EmptyPageSearchTests.window(favorites: state.favorites, size: state.size, isPrivate: state.isPrivate, position: state.position, look: look.dress) { controller in
                // The light or dark this space's window really takes: white is never dark.
                let space = controller.tabManager.currentSpace
                guard state.isPrivate || space.windowAppearance.isDark == dark else { return }
                controller.window?.appearance = NSApp.appearance
                if look.name == "picture" {
                    Library.shared.setBackgroundImage(picture, forSpace: space.id)
                    controller.root.showEmptyPage(of: space, isPrivate: false, animated: false)
                    controller.root.emptyBackdrop.debugLoadNow()
                    #expect(controller.root.emptyBackdrop.showsPicture)
                }
                let root = controller.root
                controller.placeAddress()
                root.showsTopBar = state.top
                root.setSidebarForm(state.form, animated: false)
                if state.onRight { root.setSidebarOnRight(true, animated: false) }
                EmptyPageSearchTests.pump(look.name == "picture" ? 1 : 0.4)
                root.layoutSubtreeIfNeeded()
                controller.layoutTrafficLights()
                if state.hover {
                    root.emptySearch.favorites.first?.isHovered = true
                }
                if state.open { controller.commandBar.show(mode: .newTab) }
                if state.swipe {
                    root.slidePages(share: 1, side: -1, incoming: nil, of: controller.tabManager.currentSpace)
                    root.emptySearch.isHidden = true
                    root.emptyHint.isHidden = true
                }
                // The served page isn't in a picture of layers: its native mark shows the same.
                root.emptyHint.alphaValue = 1
                EmptyPageSearchTests.pump(0.2)
                if let field = state.open ? Optional(controller.commandBar.debugPanelFrame) : root.emptySearch.plan?.field.offsetBy(dx: root.emptySearch.frame.minX, dy: root.emptySearch.frame.minY) {
                    print("empty \(look.name)-\(state.name): page \(root.cardFrame) field \(field) favorites \(root.emptySearch.plan?.favorites.count ?? 0) mark \(root.emptyHint.frame)")
                }
                try save(try #require(controller.window?.contentView), "\(look.name)-\(state.name)", dark: dark)
                if state.open { controller.commandBar.dismiss() }
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZIGZAG_EMPTY_SHOTS"] != nil, "60 windows for review: set TEST_RUNNER_ZIGZAG_EMPTY_SHOTS=1"), .timeLimit(.minutes(30)))
    func shots() throws {
        let picture = try picture()
        defer { try? FileManager.default.removeItem(at: SpaceBackground.folder.appendingPathComponent(picture)) }
        for look in Self.looks(picture: picture) {
            // Every state on glass; on the others what the ground changes.
            let states = look.name == "glass" ? Self.states : Self.states.filter { ["3", "12-hover", "open", "small"].contains($0.name) }
            for state in states { for dark in [false, true] { try take(look, state, dark: dark, picture: picture) } }
        }
        for open in [false, true] {
            for dark in [false, true] { try take(Look(name: "private") { _ in }, State(name: open ? "open" : "rest", open: open, isPrivate: true), dark: dark, picture: picture) }
        }
    }
}
