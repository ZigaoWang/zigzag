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

    @discardableResult
    private func save(_ view: NSView, _ name: String, over: [NSWindow] = []) throws -> NSBitmapImageRep {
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
        return rep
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
            // On a smaller screen the guide centers on the part of the page you can see.
            let viewport = tour.convert(window.convertFromScreen(area), from: nil)
            let shownPage = root.convert(root.cardFrame, to: tour).intersection(viewport)
            try #require(!shownPage.isEmpty && !tour.debugFinish.isHidden)
            #expect(abs(tour.debugCardFrame.midX - shownPage.midX) <= 1, "end card \(tour.debugCardFrame), page \(shownPage)")
            tour.debugFinish.isHovered = true
            pump(0.1)
            try save(content, "end-hovered-\(look)")
            tour.debugFinish.isHovered = false
        }
    }

    /// Every step's card says which step it is, whole and clear of the words and buttons, in every language, in a
    /// 1100 pt window and at the smallest a window gets, light and dark; then × asks, End Tour before Keep Going, both
    /// as far in from the right as from the bottom. Drawn as count-<size>-<language>-<look> and end-<size>-<language>-<look>.
    @Test func everyStepShowsItsCountInEveryLanguage() throws {
        PseudoLocale.install()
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
        let languages = ["en", "de", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "zh-Hans", "zh-Hant"]
        for size in [NSSize(width: 1100, height: 720), Tokens.Metric.windowMinSize] {
            for language in languages { for dark in [false, true] {
                try PseudoLocale.$speaking.withValue(language) {
                    Tutorial.restart()
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
                    let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: size.width, height: size.height))
                    defer { controller.window?.close() }
                    controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    controller.root.frame = NSRect(origin: .zero, size: size)
                    controller.root.layoutSubtreeIfNeeded()
                    GuidedTour.start(in: controller)
                    pump(0.3)
                    let look = dark ? "dark" : "light"
                    let tour = try #require(GuidedTour.debugCurrent)
                    let content = try #require(controller.window?.contentView)
                    let steps = Tutorial.tasks.count
                    for (i, task) in Tutorial.tasks.enumerated() {
                        let count = String(localized: "Step \(i + 1) of \(steps)", bundle: .main)
                        tour.debugShowCard(keys: task.keys, title: task.title, note: task.note, count: count)
                        let shot = "\(Int(size.width)) \(language) \(task.id)"
                        let label = tour.debugStepCount, card = tour.debugCardView.bounds
                        #expect(!label.isHidden && label.stringValue == count, "\(shot) count hidden")
                        let ink = label.frame.insetBy(dx: Label.inset, dy: 0)
                        #expect(label.frame.width >= ceil(label.inkWidth) + Label.inset * 2 - 0.5, "\(shot) count cut \(label.frame.width) of \(label.inkWidth)")
                        #expect(ink.minX >= Tokens.Tour.inset - 0.5 && ink.maxX <= card.width - Tokens.Tour.inset + 0.5 && ink.minY >= 0 && ink.maxY <= card.height,
                                "\(shot) count \(ink) outside \(card)")
                        for other in tour.debugWords.map({ $0.frame.insetBy(dx: Label.inset, dy: 0) }) + [tour.debugSkip.frame, tour.debugEnd.frame] + tour.debugCaps.map(\.frame) {
                            #expect(!ink.intersects(other), "\(shot) count \(ink) runs into \(other)")
                        }
                        // Every word reads: on one line, or on as many as it takes, inside the card and clear of the row.
                        for words in tour.debugWords {
                            #expect(words.fitsOneLine(words.frame.width) || words.height(forWidth: words.frame.width) <= words.frame.height + 0.5,
                                    "\(shot) “\(words.stringValue)” cut \(words.frame)")
                            #expect(words.frame.maxX - Label.inset <= card.width - Tokens.Tour.inset + 0.5 && words.frame.maxY <= card.height, "\(shot) words \(words.frame) outside \(card)")
                            for control in [tour.debugSkip.frame, tour.debugEnd.frame] + tour.debugCaps.map(\.frame) {
                                #expect(!words.frame.insetBy(dx: Label.inset, dy: 0).intersects(control), "\(shot) “\(words.stringValue)” runs into \(control)")
                            }
                        }
                        // The keys drawn too: shown after a moment, as the guide shows them.
                        if i == 2 { pump(0.2); try save(content, "count-\(Int(size.width))-\(language)-\(look)") }
                    }
                    // × asks over the last step's card.
                    _ = (tour.debugEnd as? InteractiveView)?.accessibilityPerformPress()
                    pump(0.3)
                    let shot = "\(Int(size.width)) \(language) \(look) end"
                    #expect(tour.debugAsksToEnd, "\(shot) not asking")
                    #expect(tour.debugWords.first?.stringValue == String(localized: "End the tour?", bundle: .main)
                            && tour.debugEndTour.title == String(localized: "End Tour", bundle: .main), "\(shot) words not in \(language)")
                    let card = tour.debugCardView.bounds, p = Tokens.Tour.inset
                    let keep = tour.debugKeepGoing.frame, end = tour.debugEndTour.frame
                    // Side by side, End Tour then Keep Going; with no room, one above the other, Keep Going on top.
                    let side = end.maxX + Tokens.Tour.answerGap == keep.minX
                    #expect(side || keep.maxY + Tokens.Tour.answerGap == end.minY, "\(shot) End Tour \(end) Keep Going \(keep)")
                    let last = side ? keep : end
                    #expect(abs(card.width - last.maxX - p) <= 0.5 && abs(card.height - last.maxY - p) <= 0.5, "\(shot) answers \(last) in \(card)")
                    for button in [keep, end] {
                        #expect(button.minX >= p - 0.5 && button.maxX <= card.width - p + 0.5, "\(shot) \(button) outside \(card)")
                    }
                    if tour.debugRowTop == 0 { #expect(abs(keep.minY - p) <= 0.5, "\(shot) Keep Going top \(keep.minY)") }
                    if tour.debugRowTop > 0 { for words in tour.debugWords { #expect(words.frame.maxY <= min(keep.minY, end.minY), "\(shot) words over the answers") } }
                    for words in tour.debugWords {
                        // Stacked, at the inset; on the round-ended row, in by the curve.
                        let lead = tour.debugRowTop > 0 ? Tokens.Tour.stackLead : Tokens.Tour.wordsLead
                        #expect(words.frame.minX + Label.inset == lead, "\(shot) words at \(words.frame.minX)")
                        #expect(words.fitsOneLine(words.frame.width) || words.height(forWidth: words.frame.width) <= words.frame.height + 0.5,
                                "\(shot) “\(words.stringValue)” cut \(words.frame)")
                        for control in [keep, end] {
                            #expect(!words.frame.insetBy(dx: Label.inset, dy: 0).intersects(control), "\(shot) “\(words.stringValue)” runs into \(control)")
                        }
                    }
                    pump(0.2)
                    try save(content, "end-\(Int(size.width))-\(language)-\(look)")
                }
            } }
        }
    }

    /// A step's card measured on its pixels: with a note, without, done, a hint with Skip off, and in a narrow window,
    /// light and dark. One 12 pt inset round the keys and the ×, corners concentric with them, the × centered.
    @Test func stepCardMeasured() throws {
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
        typealias T = Tokens.Tour
        let p = T.inset
        for (size, narrow) in [(NSSize(width: 1100, height: 720), false), (NSSize(width: 640, height: 480), true)] {
            for dark in [false, true] {
                Tutorial.restart()
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: size.width, height: size.height))
                defer { controller.window?.close() }
                let window = try #require(controller.window)
                window.orderBack(nil)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(origin: .zero, size: size)
                controller.root.layoutSubtreeIfNeeded()
                GuidedTour.start(in: controller)
                pump(0.8)
                let tour = try #require(GuidedTour.debugCurrent)
                let content = try #require(window.contentView)
                let look = dark ? "dark" : "light"
                let cases: [(String, () -> Void)] = narrow
                    ? [("narrow", { tour.debugShowCard(keys: ["⌘", "D"], title: "Pin this page", note: "It stays at the top of the sidebar", count: "Step 2 of 7") })]
                    : [("note", { tour.debugShowCard(keys: ["⌘", "D"], title: "Pin this page", note: "It stays at the top of the sidebar", count: "Step 2 of 7") }),
                       ("no-note", { tour.debugShowCard(keys: ["⌘", "D"], title: "Pin this page", note: "", count: "Step 2 of 7") }),
                       ("hint", { tour.debugShowCard(keys: ["Tab"], title: "Press Tab", note: "To search YouTube from here", count: "Step 1 of 7", hint: true) }),
                       ("done", { tour.debugShowCard(keys: [], title: "Pinned", note: "It stays at the top of the sidebar", count: "", done: true) })]
                for (kind, show) in cases {
                    show()
                    pump(0.3)
                    // Each step replaces the keycaps. Commit their new layers before sampling the offscreen window.
                    window.layoutIfNeeded()
                    window.displayIfNeeded()
                    CATransaction.flush()
                    let shot = "card-\(kind)-\(look)"
                    let rep = try save(content, shot)
                    let card = tour.debugCardView
                    let W = card.bounds.width, H = card.bounds.height
                    // In a narrow window the card stacks: the count, title and note across it, the row under them.
                    let rise = tour.debugRowTop
                    #expect((rise > 0) == narrow, "\(shot) count above \(rise)")
                    #expect(H == T.controlSide + p * 2 + rise, "\(shot) height \(H)")
                    #expect(tour.debugCardRadius == p + T.controlSide / 2, "\(shot) radius \(tour.debugCardRadius)")
                    let inHost = card.convert(card.bounds, to: content)
                    let origin = NSPoint(x: inHost.minX, y: content.isFlipped ? inHost.minY : content.bounds.height - inHost.maxY)
                    func color(_ x: CGFloat, _ y: CGFloat) throws -> NSColor {
                        try #require(rep.colorAt(x: Int((origin.x + x) * 2), y: Int((origin.y + y) * 2))?.usingColorSpace(.deviceRGB))
                    }
                    // The inked box in `rect` (card points), against `ground`.
                    func box(_ rect: NSRect, _ ground: NSColor, _ threshold: CGFloat) throws -> NSRect {
                        let x0 = Int((origin.x + rect.minX) * 2), x1 = Int((origin.x + rect.maxX) * 2)
                        let y0 = Int((origin.y + rect.minY) * 2), y1 = Int((origin.y + rect.maxY) * 2)
                        var f: (Int, Int, Int, Int)?
                        for y in y0..<y1 { for x in x0..<x1 {
                            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                            let d = abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent) + abs(c.blueComponent - ground.blueComponent)
                            guard d > threshold else { continue }
                            f = f.map { (min($0.0, x), max($0.1, x), min($0.2, y), max($0.3, y)) } ?? (x, x, y, y)
                        } }
                        let found = try #require(f, "\(shot) nothing drawn in \(rect)")
                        return NSRect(x: CGFloat(found.0) / 2 - origin.x, y: CGFloat(found.2) / 2 - origin.y,
                                      width: CGFloat(found.1 - found.0 + 1) / 2, height: CGFloat(found.3 - found.2 + 1) / 2)
                    }
                    let ground = try color(p / 2, H / 2)
                    var lines = ["\(shot) card=\(card.frame)"]
                    // Keys (or the done mark) from the left, top and bottom.
                    let lead = kind == "done" ? [tour.debugCheck] : tour.debugCaps
                    if let first = lead.first, let last = lead.last {
                        let margin = kind == "done" ? (T.checkSide - T.checkInk) / 2 : 0
                        let span = first.frame.union(last.frame).insetBy(dx: margin, dy: margin)
                        let ink = try box(span.insetBy(dx: -2, dy: -2), ground, 0.06)   // inside the card's round corner
                        let gaps = (left: ink.minX, top: ink.minY, bottom: H - ink.maxY)
                        lines.append("lead \(ink) left \(gaps.left) top \(gaps.top) bottom \(gaps.bottom)")
                        if kind != "done" {
                            #expect(abs(gaps.left - p) <= 0.5 && abs(gaps.top - rise - p) <= 0.5 && abs(gaps.bottom - p) <= 0.5, "\(shot) keys \(gaps)")
                        } else {
                            #expect(abs(gaps.top - rise - gaps.bottom) <= 0.5 && abs(gaps.left - p) <= 1, "\(shot) check \(gaps)")
                        }
                        for cap in tour.debugCaps { #expect(cap.layer?.cornerRadius == T.controlRadius, "\(shot) key radius") }
                        // The words 12 from the keys.
                        let words = try #require(tour.debugWords.first)
                        if !narrow { #expect(abs(words.frame.minX + Label.inset - span.maxX - T.leadGap) <= 0.5, "\(shot) keys to words \(words.frame.minX + Label.inset - span.maxX)") }
                    }
                    // The × from the right, top and bottom, its ink centered in its circle.
                    let end = tour.debugEnd
                    let endBox = try box(end.frame.insetBy(dx: -2, dy: -2), ground, 0.06)
                    let endGaps = (right: W - endBox.maxX, top: endBox.minY, bottom: H - endBox.maxY)
                    #expect(abs(endGaps.right - p) <= 0.5 && abs(endGaps.top - rise - p) <= 0.5 && abs(endGaps.bottom - p) <= 0.5, "\(shot) × circle \(endGaps)")
                    #expect(end.frame.width == T.controlSide && end.layer?.cornerRadius == T.controlSide / 2, "\(shot) × \(end.frame)")
                    let fill = try color(end.frame.minX + 4, end.frame.midY)
                    let cross = try box(end.frame.insetBy(dx: 6, dy: 6), fill, 0.3)
                    let inner = (left: cross.minX - end.frame.minX, right: end.frame.maxX - cross.maxX, top: cross.minY - end.frame.minY, bottom: end.frame.maxY - cross.maxY)
                    #expect(abs(inner.left - inner.right) <= 0.5 && abs(inner.top - inner.bottom) <= 0.5, "\(shot) × ink \(inner)")
                    #expect(cross.width >= T.endGlyph - 1 && cross.width <= T.endGlyph + 0.5, "\(shot) × ink \(cross)")
                    lines.append("× square \(endBox) right \(endGaps.right) top \(endGaps.top) bottom \(endGaps.bottom); ink \(cross) gaps \(inner)")
                    // Skip: as tall as the ×, 6 to its left; the count 12 left of Skip, centered by its caps; the words 16 clear.
                    let skip = tour.debugSkip, count = tour.debugStepCount
                    if !skip.isHidden {
                        #expect(skip.frame.height == T.controlSide && skip.frame.minY == p + rise && skip.layer?.cornerRadius == T.controlSide / 2, "\(shot) Skip \(skip.frame)")
                        #expect(end.frame.minX - skip.frame.maxX == T.skipGap, "\(shot) Skip to × \(end.frame.minX - skip.frame.maxX)")
                        let skipBox = try box(skip.frame.insetBy(dx: -3, dy: -3), ground, 0.06)
                        lines.append("Skip \(skipBox) enabled \(skip.isEnabled)")
                        #expect(abs(skipBox.minY - rise - p) <= 0.5 && abs(H - skipBox.maxY - p) <= 0.5, "\(shot) Skip box \(skipBox)")
                    }
                    if narrow {
                        // Whole, at the words' left edge, 2 above the title, inside the card.
                        let words = try #require(tour.debugWords.first)
                        #expect(!count.isHidden, "\(shot) count hidden")
                        #expect(count.frame.minX == words.frame.minX && abs(words.frame.minY - count.frame.maxY - 2) <= 0.5, "\(shot) count \(count.frame) words \(words.frame)")
                        #expect(count.frame.width >= ceil(count.inkWidth) + Label.inset * 2 && count.frame.maxX - Label.inset <= W - p, "\(shot) count \(count.frame)")
                        let countBox = try box(count.frame.insetBy(dx: 0, dy: -2), ground, 0.06)
                        #expect(countBox.minY >= p - 4 && countBox.maxY < skip.frame.minY, "\(shot) count ink \(countBox)")
                        lines.append("count \(countBox)")
                    } else if !count.isHidden {
                        let caps = count.capsSpan
                        let mid = count.frame.minY + (caps.top + caps.bottom) / 2
                        #expect(abs(mid - H / 2) <= 0.5, "\(shot) count caps middle \(mid)")
                        let countRight = count.frame.minX + Label.inset + count.inkWidth
                        #expect(abs(skip.frame.minX - countRight - T.countGap) <= 1, "\(shot) count to Skip \(skip.frame.minX - countRight)")
                    }
                    let stop = !count.isHidden && !narrow ? count.frame.minX + Label.inset : !skip.isHidden ? skip.frame.minX : end.frame.minX
                    for words in tour.debugWords {
                        if narrow {
                            // Every word reads, left at the inset, above the row.
                            #expect(words.frame.minX + Label.inset == T.stackLead && words.frame.maxX - Label.inset <= W - p + 0.5, "\(shot) words \(words.frame)")
                            #expect(words.height(forWidth: words.frame.width) <= words.frame.height + 0.5, "\(shot) words cut \(words.frame)")
                            #expect(words.frame.maxY <= rise + p - Tokens.Tour.stackGap + 0.5, "\(shot) words into the row \(words.frame) row \(rise)")
                        } else {
                            #expect(stop - (words.frame.maxX - Label.inset) >= T.wordsGap - 0.5, "\(shot) words to the end \(stop - words.frame.maxX)")
                        }
                    }
                    if narrow {
                        let page = controller.root.convert(controller.root.cardFrame, to: tour)
                        #expect(card.frame.width <= page.width - Tokens.Space.x8 * 2 + 0.5 || card.frame.width == T.minCardWidth, "\(shot) \(card.frame) page \(page)")
                        lines.append("page \(page) count shown \(!count.isHidden)")
                    }
                    if kind == "note", let button = end as? InteractiveView {
                        // Hovered, the ×'s square lifts a step and its ink turns primary.
                        button.isHovered = true
                        tour.debugSkip.isHovered = true
                        pump(0.1)
                        let lit = try save(content, "card-hover-\(look)")
                        let x = Int((origin.x + end.frame.minX + 4) * 2), y = Int((origin.y + end.frame.midY) * 2)
                        let rest = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)), hover = try #require(lit.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                        #expect(hover.redComponent > rest.redComponent + 0.02, "\(shot) hover \(rest) → \(hover)")
                        button.isHovered = false
                        tour.debugSkip.isHovered = false
                    }
                    print("TourShots " + lines.joined(separator: " | "))
                }
            }
        }
    }

    /// The question × asks, measured on its pixels, light and dark, and in a narrow window: Keep Going and End Tour
    /// 12 from the top, bottom and right, 6 apart, the words from the inset and centered, the card as it was.
    @Test func endQuestionMeasured() throws {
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
        typealias T = Tokens.Tour
        let p = T.inset
        for (size, narrow) in [(NSSize(width: 1100, height: 720), false), (NSSize(width: 640, height: 480), true)] {
            for dark in [false, true] {
                Tutorial.restart()
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: size.width, height: size.height))
                defer { controller.window?.close() }
                // The answer monitor accepts keys only from the window showing the question.
                let window = try #require(controller.window)
                window.orderBack(nil)
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(origin: .zero, size: size)
                controller.root.layoutSubtreeIfNeeded()
                GuidedTour.start(in: controller)
                pump(0.8)
                let tour = try #require(GuidedTour.debugCurrent)
                let content = try #require(controller.window?.contentView)
                tour.debugShowCard(keys: ["⌘", "D"], title: "Pin this page", note: "It stays at the top of the sidebar", count: "Step 2 of 7")
                pump(0.3)
                let card = tour.debugCardView
                let stepFrame = card.frame
                _ = (tour.debugEnd as? InteractiveView)?.accessibilityPerformPress()
                pump(0.6)
                #expect(tour.debugAsksToEnd)
                let shot = "card-confirm-\(narrow ? "narrow-" : "")\(dark ? "dark" : "light")"
                let rep = try save(content, shot)
                let W = card.bounds.width, H = card.bounds.height
                // As wide as the step's card, its foot where the step's was; stacked, only as tall as its own words and answers.
                #expect(card.frame.width == stepFrame.width && card.frame.minX == stepFrame.minX && card.frame.maxY == stepFrame.maxY
                        && (narrow ? card.frame.height <= stepFrame.height : card.frame == stepFrame), "\(shot) card \(card.frame), step card \(stepFrame)")
                // In a narrow window the step card was stacked: so is the question, its words above, its answers below.
                let rise = tour.debugRowTop
                #expect((rise > 0) == narrow && H == T.controlSide + p * 2 + rise, "\(shot) height \(H) row \(rise)")
                let inHost = card.convert(card.bounds, to: content)
                let origin = NSPoint(x: inHost.minX, y: content.isFlipped ? inHost.minY : content.bounds.height - inHost.maxY)
                func color(_ x: CGFloat, _ y: CGFloat) throws -> NSColor {
                    try #require(rep.colorAt(x: Int((origin.x + x) * 2), y: Int((origin.y + y) * 2))?.usingColorSpace(.deviceRGB))
                }
                func box(_ rect: NSRect, _ ground: NSColor, _ threshold: CGFloat) throws -> NSRect {
                    let x0 = Int((origin.x + rect.minX) * 2), x1 = Int((origin.x + rect.maxX) * 2)
                    let y0 = Int((origin.y + rect.minY) * 2), y1 = Int((origin.y + rect.maxY) * 2)
                    var f: (Int, Int, Int, Int)?
                    for y in y0..<y1 { for x in x0..<x1 {
                        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                        let d = abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent) + abs(c.blueComponent - ground.blueComponent)
                        guard d > threshold else { continue }
                        f = f.map { (min($0.0, x), max($0.1, x), min($0.2, y), max($0.3, y)) } ?? (x, x, y, y)
                    } }
                    let found = try #require(f, "\(shot) nothing drawn in \(rect)")
                    return NSRect(x: CGFloat(found.0) / 2 - origin.x, y: CGFloat(found.2) / 2 - origin.y,
                                  width: CGFloat(found.1 - found.0 + 1) / 2, height: CGFloat(found.3 - found.2 + 1) / 2)
                }
                let ground = try color(p / 2, H / 2)
                let keep = tour.debugKeepGoing, end = tour.debugEndTour
                let keepBox = try box(keep.frame.insetBy(dx: -3, dy: -3), ground, 0.06)
                let endBox = try box(end.frame.insetBy(dx: -3, dy: -3), ground, 0.06)
                var lines = ["\(shot) card=\(card.frame) Keep Going \(keepBox) End Tour \(endBox)"]
                for (label, b) in [("Keep Going", keepBox), ("End Tour", endBox)] {
                    #expect(abs(b.minY - rise - p) <= 0.5 && abs(H - b.maxY - p) <= 0.5, "\(shot) \(label) top \(b.minY) bottom \(H - b.maxY)")
                }
                // End Tour, then Keep Going, the default, at the edge: as far in from the right as from the bottom.
                #expect(abs(W - keepBox.maxX - p) <= 0.5, "\(shot) Keep Going right \(W - keepBox.maxX)")
                #expect(abs(keepBox.minX - endBox.maxX - T.answerGap) <= 0.5, "\(shot) apart \(keepBox.minX - endBox.maxX)")
                lines.append("top \(keepBox.minY) bottom \(H - keepBox.maxY) right \(W - keepBox.maxX) apart \(keepBox.minX - endBox.maxX)")
                for button in [keep, end] {
                    #expect(button.frame.height == T.controlSide && button.layer?.cornerRadius == T.controlSide / 2, "\(shot) \(button.frame)")
                    // Never squeezed: the words give way first.
                    #expect(button.frame.width == button.fittingWidth, "\(shot) \(button.frame.width) of \(button.fittingWidth)")
                }
                // Keep Going in the space's deep accent, End Tour in Skip's soft fill.
                let accent = try #require(keep.resolved(Brand.Theme.for(keep).deepAccent).usingColorSpace(.deviceRGB))
                let keepFill = try color(keep.frame.minX + 3, keep.frame.midY)
                #expect(abs(keepFill.redComponent - accent.redComponent) + abs(keepFill.greenComponent - accent.greenComponent) + abs(keepFill.blueComponent - accent.blueComponent) < 0.1,
                        "\(shot) Keep Going \(keepFill) accent \(accent)")
                // The words: from the inset, their block centered, clear of Keep Going.
                let words = tour.debugWords
                #expect(words.count == 2)
                let top = try #require(words.first), under = try #require(words.last)
                let lead = narrow ? T.stackLead : T.wordsLead
                #expect(top.frame.minX + Label.inset == lead, "\(shot) words at \(top.frame.minX + Label.inset)")
                let block = (top: top.frame.minY, bottom: under.frame.maxY)
                // The words' ink starts at the lead, give or take a glyph's side: on the row as far in as Keep Going's word is
                // from the right. Read along the title's line from just inside the card's round corner.
                let r = tour.debugCardRadius, y0 = top.frame.minY + 2, y1 = top.frame.maxY - 2
                let dy = max(0, r - y0, y1 - (H - r))
                let curve = dy > 0 ? r - (r * r - min(dy, r) * min(dy, r)).squareRoot() : 0
                let from = ceil(curve) + 2
                let ink = try box(NSRect(x: from, y: y0, width: (narrow ? W : end.frame.minX) - from - 4, height: y1 - y0), ground, 0.2)
                #expect(abs(ink.minX - lead) <= 1.5, "\(shot) words ink left \(ink.minX)")
                let keepWord = keep.frame.maxX - (keep.padding ?? 0)
                if !narrow { #expect(abs((W - keepWord) - lead) <= 1, "\(shot) Keep Going's word from the right \(W - keepWord), words \(lead)") }
                lines.append("words ink \(ink) left \(ink.minX) top \(ink.minY) bottom \(H - ink.maxY) block \(block)")
                if narrow {
                    // Stacked: every word reads, wrapped above the answers, and the answers right under them, no gap.
                    for label in words {
                        #expect(label.height(forWidth: label.frame.width) <= label.frame.height + 0.5 && label.frame.maxY <= rise + p, "\(shot) \(label.frame)")
                    }
                    #expect(abs(under.frame.maxY + T.stackGap - (rise + p)) <= 0.5, "\(shot) words end \(under.frame.maxY), answers \(rise + p)")
                    // The title's ink corner as far from the card's top-left curve as the answers' ends are from the
                    // bottom-right one: the inset.
                    // Read from just inside the curve at the line box's top, where it comes farthest in.
                    let rise0 = max(0, r - top.frame.minY)
                    let fromTop = ceil(r - (r * r - rise0 * rise0).squareRoot()) + 3
                    let titleInk = try box(NSRect(x: fromTop, y: top.frame.minY, width: W - fromTop - 4, height: top.lineHeight), ground, 0.2)
                    let caps = top.frame.minY + top.capsSpan.top
                    #expect(abs(caps - T.stackLead) <= 0.5, "\(shot) title caps top \(caps)")
                    let toCurve = r - ((r - titleInk.minX) * (r - titleInk.minX) + (r - caps) * (r - caps)).squareRoot()
                    #expect(abs(toCurve - p) <= 0.5, "\(shot) title corner to the curve \(toCurve)")
                    lines.append("title ink \(titleInk) caps \(caps) to the curve \(toCurve)")
                } else {
                    #expect(abs(block.top - (H - block.bottom)) <= 0.5, "\(shot) words block \(block) in \(H)")
                    for label in words {
                        #expect(end.frame.minX - (label.frame.maxX - Label.inset) >= T.wordsGap - 0.5, "\(shot) words to End Tour")
                    }
                }
                print("TourShots " + lines.joined(separator: " | "))
                // Keep Going hovered lifts.
                keep.isHovered = true
                pump(0.1)
                if !narrow { try save(content, "card-confirm-hover-\(dark ? "dark" : "light")") }
                keep.isHovered = false
                // Esc and Return both answer Keep Going: no key ends the guide.
                for code: UInt16 in [53, 36] {
                    if !tour.debugAsksToEnd { _ = (tour.debugEnd as? InteractiveView)?.accessibilityPerformPress(); pump(0.3) }
                    #expect(tour.debugAsksToEnd, "\(shot) asks before key \(code)")
                    let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                            context: nil, characters: code == 53 ? "\u{1b}" : "\r", charactersIgnoringModifiers: code == 53 ? "\u{1b}" : "\r",
                                                            isARepeat: false, keyCode: code))
                    try #require(key.window === window)
                    NSApp.sendEvent(key)
                    pump(0.3)
                    #expect(!tour.debugAsksToEnd && GuidedTour.debugCurrent === tour && !tour.debugIsEnding, "\(shot) key \(code) kept going")
                }
                // Back on the step, the card glides back to the step's size.
                pump(0.6)
                #expect(card.frame == stepFrame, "\(shot) back to \(card.frame), step card \(stepFrame)")
            }
        }
    }
}
