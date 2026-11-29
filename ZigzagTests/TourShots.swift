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

    private func save(_ view: NSView, _ name: String, over: [NSWindow] = []) throws {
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
        // Windows over this one (a Zigzag Mini), drawn where they are on screen.
        for other in over {
            guard let host = view.window, let content = other.contentView, let top = content.layer else { continue }
            let frame = view.convert(host.convertFromScreen(other.frame), from: nil)
            content.layoutSubtreeIfNeeded()
            content.displayIfNeeded()
            context.saveGState()
            context.translateBy(x: frame.minX, y: view.isFlipped ? frame.minY : size.height - frame.maxY)
            if !content.isFlipped {
                context.translateBy(x: 0, y: frame.height)
                context.scaleBy(x: 1, y: -1)
            }
            top.render(in: context)
            context.restoreGState()
        }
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
            var widths: [CGFloat] = []
            for task in Tutorial.tasks {
                // The last step points at the space just made.
                if task.id == "switch" { _ = Library.shared.addSpace(name: "Work") }
                Tutorial.done = before
                GuidedTour.start(in: controller)
                #expect(Tutorial.current?.id == task.id)
                pump(1.0)
                let content = try #require(controller.window?.contentView)
                try save(content, "\(task.id)-\(dark ? "dark" : "light")")
                // Each step's card: one width, centered on the page, its ring clear of the sidebar's edges.
                let tour = try #require(GuidedTour.debugCurrent)
                let card = tour.debugCardFrame
                let page = root.convert(root.cardFrame, to: tour)
                widths.append(card.width)
                #expect(abs(card.midX - page.midX) <= 1, "\(task.id): card middle \(card.midX), page middle \(page.midX)")
                let sidebar = controller.sidebar.convert(controller.sidebar.bounds, to: tour)
                if let ring = tour.debugRing, ring.intersects(sidebar) {
                    let clear = min(ring.minX - sidebar.minX, sidebar.maxX - ring.maxX, ring.minY - sidebar.minY, sidebar.maxY - ring.maxY)
                    #expect(clear >= Tokens.Space.x1 - 0.5, "\(task.id): ring \(ring) only \(clear)pt in from the sidebar \(sidebar)")
                }
                print("TourShots \(task.id) card=\(card) page=\(page) ring=\(String(describing: tour.debugRing))")
                before.insert(task.id)
            }
            #expect(Set(widths).count == 1, "card widths \(widths)")
        }
    }

    /// The steps with what they open over the page (a Zigzag Mini, the space editor) and the last card, Start
    /// Browsing as it is and hovered, in a window of the owner's size.
    @Test func shotsWithWhatCoversTheCard() throws {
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
        let ids = Tutorial.tasks.map(\.id)
        for dark in [false, true] {
            Tutorial.restart()
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
            _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
            let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: area.minX, y: area.minY, width: 1470, height: 940))
            defer { controller.window?.close() }
            let window = try #require(controller.window)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let root = controller.root
            root.frame = NSRect(x: 0, y: 0, width: 1470, height: 940)
            root.layoutSubtreeIfNeeded()
            let content = try #require(window.contentView)
            let look = dark ? "dark" : "light"

            Tutorial.done = Set(ids.prefix(2))
            GuidedTour.start(in: controller)
            pump(1.0)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: manager.selectedTab, in: controller)
            let miniWindow = try #require(mini.window)
            miniWindow.appearance = window.appearance
            let page = window.convertToScreen(root.convert(root.cardFrame, to: nil))
            // A tall one, as after a resize: the card has to go beside it.
            miniWindow.setFrame(NSRect(x: page.midX - 450, y: page.minY + 10, width: 900, height: page.height - 20), display: false)
            miniWindow.alphaValue = 1
            pump(0.5)
            GuidedTour.debugCurrent?.debugTick()
            pump(0.3)
            try save(content, "peek-mini-\(look)", over: [miniWindow])
            miniWindow.close()
            pump(0.3)

            Tutorial.done = Set(ids.prefix(5))
            GuidedTour.start(in: controller)
            pump(1.0)
            SpaceEditorPanel.toggle(spaceID: manager.currentSpaceID, anchor: controller.sidebar.newSpaceAnchor, in: controller)
            pump(0.5)
            GuidedTour.debugCurrent?.debugTick()
            pump(0.3)
            try save(content, "space-editor-\(look)")
            SpaceEditorPanel.current?.close()
            pump(0.3)

            Tutorial.done = Set(ids.dropLast())
            GuidedTour.start(in: controller)
            pump(1.0)
            GuidedTour.debugCurrent?.skipShownStep()
            pump(1.0)
            let tour = try #require(GuidedTour.debugCurrent)
            tour.debugTick()
            try save(content, "end-\(look)")
            // The last card centered on the page, not the window.
            let shownPage = root.convert(root.cardFrame, to: tour)
            #expect(abs(tour.debugCardFrame.midX - shownPage.midX) <= 1, "end card \(tour.debugCardFrame), page \(shownPage)")
            tour.debugFinish.isHovered = true
            pump(0.1)
            try save(content, "end-hovered-\(look)")
            tour.debugFinish.isHovered = false
        }
    }
}
