import AppKit
import Testing
@testable import Zigzag

/// Pictures of each getting-started step in a browser window, light and dark, for review. Drawn from the window's
/// layers, never captured from the screen; written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct TourShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func save(_ view: NSView, _ name: String) throws {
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
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("tour-\(name).png"))
    }

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    @Test func shotsOfEachStep() throws {
        let name = "TourShots.\(UUID().uuidString)"
        let saved = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: name)!
        defer {
            Tutorial.store.removeScratchSuite(name)
            Tutorial.store = saved
        }
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        for dark in [false, true] {
            Tutorial.restart()
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
            _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let root = controller.root
            root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
            root.layoutSubtreeIfNeeded()
            // Each step drawn as the guide first shows it, started fresh with the steps before it done: a step change
            // fades the card through an animation the hidden test host doesn't finish.
            var before: Set<String> = []
            for task in Tutorial.tasks {
                // The last step points at the space just made.
                if task.id == "switch" { _ = Library.shared.addSpace(name: "Work") }
                Tutorial.done = before
                GuidedTour.start(in: controller)
                #expect(Tutorial.current?.id == task.id)
                pump(1.0)
                let content = try #require(controller.window?.contentView)
                try save(content, "\(task.id)-\(dark ? "dark" : "light")")
                before.insert(task.id)
            }
        }
    }
}
