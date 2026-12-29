import AppKit
import Testing
@testable import Zigzag

/// Many space swipes in a row in a busy window: what the window holds stays flat, and the last swipes cost no more
/// than the first.
@MainActor
@Suite(.serialized)
struct SpaceSwipeGrowthTests {
    /// What the window holds after a swipe has landed and settled.
    struct Census: CustomStringConvertible {
        var views = 0, hiddenViews = 0, layers = 0, animations = 0, pictures = 0, pictureBytes = 0
        var lists = 0, listRows = 0, hiddenRows = 0, windows = 0, timers = 0, observers = 0, notes = 0, footprint = 0
        var description: String {
            "views \(views) hidden \(hiddenViews) layers \(layers) anims \(animations) pics \(pictures)/\(pictureBytes / 1024)K lists \(lists) rows \(listRows) hiddenRows \(hiddenRows) windows \(windows) timers \(timers) rlObservers \(observers) notes \(notes) footprint \(footprint / 1_048_576)M"
        }
    }

    static func census(_ window: NSWindow) -> Census {
        var c = Census()
        var seenImages = Set<ObjectIdentifier>()
        func walk(_ layer: CALayer) {
            c.layers += 1
            c.animations += layer.animationKeys()?.count ?? 0
            if let contents = layer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
                let image = contents as! CGImage
                if seenImages.insert(ObjectIdentifier(image)).inserted {
                    c.pictures += 1
                    c.pictureBytes += image.bytesPerRow * image.height
                }
            }
            layer.sublayers?.forEach(walk)
        }
        func walk(_ view: NSView) {
            c.views += 1
            if view.isHidden { c.hiddenViews += 1 }
            if view is SidebarListView {
                c.lists += 1
                c.listRows += view.subviews.count
                c.hiddenRows += view.subviews.filter(\.isHidden).count
            }
            view.subviews.forEach(walk)
        }
        if let frame = window.contentView?.superview {
            walk(frame)
            if let layer = frame.layer { walk(layer) }
        }
        c.windows = NSApp.windows.count
        let loop = CFCopyDescription(CFRunLoopGetMain()) as String
        c.timers = loop.components(separatedBy: "<CFRunLoopTimer").count - 1
        c.observers = loop.components(separatedBy: "<CFRunLoopObserver").count - 1
        c.notes = NotificationCenter.default.debugDescription.split(separator: "\n").count
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        c.footprint = Int(info.phys_footprint)
        return c
    }

    /// The census once no page is loading or being pictured and the counts have held still for 0.3 s (at most 45 s: a
    /// page that can't be reached through a proxy gives up after 10 to 30 s and is pictured again), and how long that took.
    static func quietCensus(_ window: NSWindow, _ manager: TabManager, _ spaces: [UUID]) async throws -> (census: Census, waited: Double) {
        let began = CACurrentMediaTime()
        var last = census(window), held = 0
        while held < 3, CACurrentMediaTime() - began < 45 {
            try await Task.sleep(for: .milliseconds(100))
            let now = census(window)
            let same = now.views == last.views && now.layers == last.layers && now.pictures == last.pictures && now.pictureBytes == last.pictureBytes
            let working = spaces.contains { id in manager.tabs(in: id).contains { $0.isLoading || $0.isTakingPicture } }
            held = same && !working ? held + 1 : 0
            last = now
        }
        return (last, CACurrentMediaTime() - began)
    }

    private func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    /// Three spaces, one with 25 tabs and a split, two with pinned tiles, in a window on screen.
    final class Busy {
        let spaces: [UUID]
        let manager: TabManager
        let controller: BrowserWindowController
        let window: NSWindow
        private let tiles = SidebarView.pinnedTabsAsTiles

        init() throws {
            SidebarView.pinnedTabsAsTiles = true
            spaces = [("Work", SpaceColor.sky, 25, 4), ("Home", SpaceColor.ink, 10, 4), ("Read", SpaceColor.sage, 3, 0)].map { name, color, tabs, pins in
                let id = Library.shared.addSpace(name: name, color: color).id
                for p in 0..<pins { _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/pin\(p)")!, title: "Pin \(p)", to: id) }
                return id
            }
            manager = TabManager(spaceID: spaces[0])
            for (id, count) in zip(spaces, [25, 10, 3]) {
                let tabs = (0..<count).map { Tab(url: URL(string: "https://page-\($0).invalid/"), title: "Page \($0)", spaceID: id) }
                manager.adopt(tabs, in: id)
                manager.select(tabs[0])
                if id == spaces[0] { manager.makeSplit(tabs[0], with: tabs[1]) }
            }
            manager.switchToSpace(spaces[0])
            controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1200, height: 800))
            window = try #require(controller.window)
            window.orderFront(nil)
            window.contentView?.layoutSubtreeIfNeeded()
            let size = controller.root.card.frame.size
            for id in spaces { for tab in manager.tabs(in: id) { tab.debugUseSnapshot(SpaceSwipeShots.pagePicture(size)) } }
        }

        func close() {
            window.close()
            manager.invalidate()
            for id in spaces { Library.shared.removeSpace(id) }
            HoverHold.release()
            SidebarView.pinnedTabsAsTiles = tiles
        }
    }

    /// Fifty swipes across three spaces, one with 25 tabs and a split, two with pinned tiles.
    @Test func manySwipesHoldNothingMore() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let busy = try Busy()
        defer { busy.close() }
        let spaces = busy.spaces.map { ($0, 0, 0) }
        let manager = busy.manager, window = busy.window
        let sidebar = busy.controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        let clock = MainThreadTime()
        defer { clock.stop() }

        func swipe(_ direction: Double) async throws -> (p95: Double, most: Double, release: Double) {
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
            let width = Double(sidebar.bounds.width)
            var last = 0.0
            for i in 1...60 {
                let to = 0.7 * Double(i) / 60 * width * direction
                try send(-(to - last), phase: 2)
                last = to
                SpaceSwipeShots.spin(until: begun + Double(i) / 120)
            }
            try send(0, phase: 4)
            try await Task.sleep(for: .milliseconds(900))
            let moves = costs.dropFirst(4).dropLast().sorted()
            return (moves[Int(Double(moves.count) * 0.95)], moves.last ?? 0, costs.last ?? 0)
        }

        var lines: [String] = []
        var censuses: [Census] = []
        var costs: [(p95: Double, most: Double, release: Double)] = []
        let start = Self.census(window)
        lines.append("start: \(start)")
        let order = [1.0, 1, -1, -1]
        var at = 0
        for n in 0..<50 {
            let direction = order[n % 4]
            let cost = try await swipe(direction)
            at += Int(direction)
            #expect(manager.currentSpaceID == spaces[at].0, "swipe \(n) landed")
            // Every fifth, a switch by key there and back too.
            if n % 5 == 4 {
                manager.switchSpace(by: at == 2 ? -1 : 1)
                try await Task.sleep(for: .milliseconds(700))
                manager.switchSpace(by: at == 2 ? 1 : -1)
                try await Task.sleep(for: .milliseconds(700))
            }
            let (c, waited) = try await Self.quietCensus(window, manager, busy.spaces)
            censuses.append(c)
            costs.append(cost)
            lines.append(String(format: "swipe %2d: p95 %.2f most %.1f release %.1f ms, quiet after %.1f s; ", n, cost.p95, cost.most, cost.release, waited) + c.description)
        }
        let log = lines.joined(separator: "\n")
        print("SWIPE GROWTH\n" + log)
        let logs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs")
        try? log.write(to: logs.appendingPathComponent("swipe-growth.txt"), atomically: true, encoding: .utf8)
        // Same direction pattern, so compare swipe 10 with swipe 46 (both land on the same space).
        let early = censuses[10], late = censuses[46]
        #expect(late.views <= early.views + 4, "views \(early.views) → \(late.views)")
        #expect(late.layers <= early.layers + 8, "layers \(early.layers) → \(late.layers)")
        #expect(late.listRows <= early.listRows + 4, "rows \(early.listRows) → \(late.listRows)")
        #expect(late.pictures <= early.pictures + 1, "pictures \(early.pictures) → \(late.pictures)")
        // Run loop timers include short-lived work across the process. Compare both the floor
        // and peak over five landings on Home, with the same sequence of swipe directions.
        let earlyTimers = stride(from: 4, to: 14, by: 2).map { censuses[$0].timers }
        let lateTimers = stride(from: 40, to: 50, by: 2).map { censuses[$0].timers }
        #expect(lateTimers.min()! <= earlyTimers.min()! + 2, "timer floor: \(earlyTimers) → \(lateTimers)")
        #expect(lateTimers.max()! <= earlyTimers.max()! + 2, "timer peak: \(earlyTimers) → \(lateTimers)")
        #expect(late.observers <= early.observers + 2, "run loop observers \(early.observers) → \(late.observers)")
        #expect(late.notes <= early.notes + 4, "notification observers \(early.notes) → \(late.notes)")
        #expect(late.animations <= early.animations + 4, "animations \(early.animations) → \(late.animations)")
        let earlyCost = costs[4..<14].map(\.p95).sorted()[5], lateCost = costs[40..<50].map(\.p95).sorted()[5]
        #expect(lateCost < max(4, earlyCost * 1.5), "per move p95 \(earlyCost) → \(lateCost)")
    }

    /// Quick flicks in a fresh window, as fast fingers make them: every event's main-thread work and every frame the
    /// display link sees, from the fingers touching down through the settle.
    @Test func aQuickFlickKeepsEveryFrame() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let busy = try Busy()
        defer { busy.close() }
        let window = busy.window, sidebar = busy.controller.sidebar
        let logs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs")
        let ticks = SpaceSwipeShots.Ticks()
        let link = try #require(window.contentView).displayLink(target: ticks, selector: #selector(SpaceSwipeShots.Ticks.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        let clock = MainThreadTime()
        defer { clock.stop() }
        // A profile of this test process through one flick (ZZ_SAMPLE: its number), for what runs in the slow frames.
        let sampled = ProcessInfo.processInfo.environment["ZZ_SAMPLE"].flatMap(Int.init)
        var flicks = 0
        var lines: [String] = []
        // Moves of `share` of the sidebar in `events` events 8 ms apart, then the fingers lift; `rest` before it.
        func flick(_ name: String, direction: Double, share: Double = 0.5, events: Int = 6, rest: Double) async throws {
            if flicks == sampled {
                let sample = Process()
                sample.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
                sample.arguments = ["\(getpid())", "\(rest + 1.2)", "1", "-mayDie", "-file", logs.appendingPathComponent("flick-sample.txt").path]
                try? sample.run()
            }
            flicks += 1
            try await Task.sleep(for: .seconds(rest))
            var costs: [Double] = []
            func send(_ dx: Double, phase: Int64) throws {
                let event = try #require(scroll(dx, phase: phase))
                let start = clock.now
                _ = sidebar.handleSwipe(event)
                costs.append((clock.now - start) * 1000)
            }
            let began = CACurrentMediaTime()
            try send(0, phase: 1)
            let width = Double(sidebar.bounds.width)
            var last = 0.0
            for i in 1...events {
                try await Task.sleep(for: .milliseconds(8))
                let to = share * Double(i) / Double(events) * width * direction
                try send(-(to - last), phase: 2)
                last = to
            }
            try await Task.sleep(for: .milliseconds(8))
            let lifted = CACurrentMediaTime()
            try send(0, phase: 4)
            try await Task.sleep(for: .milliseconds(800))
            let ended = CACurrentMediaTime()
            func frames(_ from: CFTimeInterval, _ to: CFTimeInterval) -> String {
                // From the last frame before, so a frame held across the lift counts.
                let times = (ticks.times.last { $0 < from }.map { [$0] } ?? []) + ticks.times.filter { $0 >= from && $0 <= to }
                let gaps = zip(times, times.dropFirst()).map { (($1 - $0) * 1000, ($0 - began) * 1000) }
                let late = gaps.filter { $0.0 > ticks.frame * 1000 * 1.5 }
                return "\(gaps.count) frames, late " + late.map { String(format: "%.0f@%.0f", $0.0, $0.1) }.joined(separator: " ")
            }
            lines.append("\(name): events " + costs.map { String(format: "%.1f", $0) }.joined(separator: " ")
                         + " | moving " + frames(began, lifted) + " | landing " + frames(lifted, ended))
        }
        try await flick("cold", direction: 1, rest: 0.05)
        try await flick("rested", direction: -1, rest: 1.5)
        try await flick("rested", direction: 1, rest: 1.5)
        try await flick("in a row", direction: 1, rest: 0)
        try await flick("rested back", direction: -1, rest: 1.5)
        try await flick("slow then fast", direction: 1, share: 0.8, events: 12, rest: 1.5)
        // A tab opened a while before, as live pages open and close them: the list beside is out of date.
        for n in 0..<3 {
            let tab = Tab(url: URL(string: "https://opened-\(n).invalid/"), title: "Opened \(n)", spaceID: try #require(busy.manager.currentSpaceID))
            busy.manager.adopt([tab], in: tab.spaceID)
            try await Task.sleep(for: .seconds(1.5))
            try await flick("after a tab opened", direction: n % 2 == 0 ? -1 : 1, rest: 0)
        }
        let log = lines.joined(separator: "\n")
        print("FLICK\n" + log)
        try? log.write(to: logs.appendingPathComponent("swipe-flick.txt"), atomically: true, encoding: .utf8)
    }

    /// Back to a space with a split after a swipe away: both its pages were told they're coming back, so the lift's
    /// work doesn't wait a quarter second on the one beside the selected tab.
    @Test func backToASplitDoesNotWaitOnItsPages() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let busy = try Busy()
        defer { busy.close() }
        let sidebar = busy.controller.sidebar
        let clock = MainThreadTime()
        defer { clock.stop() }
        var marks: [Double] = []
        busy.controller.debugBeforeSpaceFlush = { marks.append(clock.now) }
        var lines: [String] = []
        var lifts: [Double] = []
        func flick(_ direction: Double) async throws {
            try await Task.sleep(for: .seconds(1.5))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            let width = Double(sidebar.bounds.width)
            var last = 0.0
            for i in 1...6 {
                try await Task.sleep(for: .milliseconds(8))
                let to = 0.5 * Double(i) / 6 * width * direction
                _ = sidebar.handleSwipe(try #require(scroll(-(to - last), phase: 2)))
                last = to
            }
            try await Task.sleep(for: .milliseconds(8))
            marks = []
            let start = clock.now
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
            let end = clock.now
            lifts.append((end - start) * 1000)
            let parts = [start] + marks + [end]
            lines.append(String(format: "lift %.1f ms, parts ", (end - start) * 1000)
                         + zip(parts, parts.dropFirst()).map { String(format: "%.1f", ($1 - $0) * 1000) }.joined(separator: " "))
            try await Task.sleep(for: .milliseconds(800))
        }
        for direction in [1.0, -1, 1, -1] { try await flick(direction) }
        let log = lines.joined(separator: "; ")
        print("SPLIT " + log)
        #expect(busy.manager.currentSpaceID == busy.spaces[0])
        // Each return to the split, a quarter second or more while its second page was moved in unannounced.
        #expect(lifts[1] < 150 && lifts[3] < 150, "\(log)")
    }

    /// Every frame of two landings, to and from a split, as the screen shows them: where each page and list is drawn and
    /// each control's ink, from the presentation layers, against the time since the fingers lifted. Written to
    /// build/test-logs/landing-frames-<ZZ_FRAMES>.txt, to compare one build's frames with another's.
    @Test func aLandingsFrames() async throws {
        guard !Tokens.Motion.reduceMotion, let name = ProcessInfo.processInfo.environment["ZZ_FRAMES"] else { return }
        let busy = try Busy()
        let favorites = ["One", "Two"].map { Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/fav/\($0)")!, title: $0, in: busy.manager.profile.id) }
        defer { Library.shared.removeBookmarks(favorites.map(\.id)); busy.close() }
        let window = busy.window, sidebar = busy.controller.sidebar, root = busy.controller.root
        var lines: [String] = []
        var lifted: CFTimeInterval = 0
        final class Frames: NSObject {
            var look: () -> Void = {}
            @objc func tick(_ link: CADisplayLink) { look() }
        }
        func color(_ value: Any?) -> String {
            guard let value, CFGetTypeID(value as CFTypeRef) == CGColor.typeID else { return "-" }
            let c = (value as! CGColor).converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)
            return (c?.components ?? []).map { String(format: "%.3f", $0) }.joined(separator: ",")
        }
        func look() {
            guard lifted > 0 else { return }
            let t = (CACurrentMediaTime() - lifted) * 1000
            guard t < 900 else { return }
            var parts: [String] = []
            for (label, layer) in root.debugPageLayers + sidebar.debugListLayers {
                let shown = layer.presentation() ?? layer
                let x = (shown.value(forKeyPath: "transform.translation.x") as? NSNumber)?.doubleValue ?? 0
                parts.append(String(format: "%@ x %.1f o %.3f f %.0f,%.0f%@", label, x, shown.opacity, layer.frame.minX, layer.frame.width, layer.isHidden ? " hidden" : ""))
            }
            for (label, layer) in sidebar.debugChromeInkLayers {
                let shown = layer.presentation() ?? layer
                var part = String(format: "%@ o %.3f%@ bg %@", label, shown.opacity, layer.isHidden ? " hidden" : "", color(shown.backgroundColor))
                if let shape = shown as? CAShapeLayer { part += " stroke " + color(shape.strokeColor) }
                if shown.borderWidth > 0 { part += String(format: " edge %.2f %@", shown.borderWidth, color(shown.borderColor)) }
                if shown.shadowOpacity > 0 { part += String(format: " shadow %.3f", shown.shadowOpacity) }
                parts.append(part)
            }
            lines.append(String(format: "%.1f | ", t) + parts.joined(separator: " | "))
        }
        let frames = Frames()
        frames.look = look
        // What the render server has once the lift has set things off, as the switch starts its work.
        var atSwitch: String?
        busy.controller.debugBeforeSpaceFlush = {
            guard atSwitch == nil else { return }
            let moving = root.debugPageLayers.filter { _, layer in
                !layer.isHidden && (layer.animation(forKey: "spaceSwipe")?.duration ?? .infinity) < Tokens.Motion.hold
            }.map(\.0)
            let inked = sidebar.debugChromeInkLayers.filter { _, layer in (layer.animationKeys() ?? []).contains { $0.hasPrefix("chromeLanding.") } }.count
            atSwitch = "pages moving \(moving), ink layers animated \(inked)"
        }
        let link = try #require(window.contentView).displayLink(target: frames, selector: #selector(Frames.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        // Events 8 ms apart on their own clock, so each run lands with the same speed.
        func event(_ dx: Double, phase: Int64, at time: UInt64) throws -> NSEvent {
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0))
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
            cg.timestamp = time
            return try #require(NSEvent(cgEvent: cg))
        }
        for (label, direction) in [("to Home", 1.0), ("back to the split", -1.0)] {
            try await Task.sleep(for: .seconds(1.5))
            let start = DispatchTime.now().uptimeNanoseconds
            _ = sidebar.handleSwipe(try event(0, phase: 1, at: start))
            let width = Double(sidebar.bounds.width)
            var last = 0.0
            for i in 1...6 {
                try await Task.sleep(for: .milliseconds(8))
                let to = 0.45 * Double(i) / 6 * width * direction
                _ = sidebar.handleSwipe(try event(-(to - last), phase: 2, at: start + UInt64(i) * 8_000_000))
                last = to
            }
            try await Task.sleep(for: .milliseconds(8))
            lines.append("# \(label)")
            lifted = CACurrentMediaTime()
            _ = sidebar.handleSwipe(try event(0, phase: 4, at: start + 7 * 8_000_000))
            lines.append(String(format: "# lift work %.1f ms; at the switch: %@", (CACurrentMediaTime() - lifted) * 1000, atSwitch ?? "-"))
            atSwitch = nil
            try await Task.sleep(for: .milliseconds(950))
            lifted = 0
        }
        #expect(busy.manager.currentSpaceID == busy.spaces[0])
        let logs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs")
        try lines.joined(separator: "\n").write(to: logs.appendingPathComponent("landing-frames-\(name).txt"), atomically: true, encoding: .utf8)
    }

    /// Letting go of a swipe from a split, before the switch does its work: its pages, the picture coming in and the
    /// one going out are already moving on the render server, and so is the controls' ink, so the switch's tens of
    /// milliseconds on the main thread hold nothing still (#649).
    @Test func theLiftSetsThePagesAndInkOffBeforeTheSwitch() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let busy = try Busy()
        defer { busy.close() }
        let sidebar = busy.controller.sidebar, root = busy.controller.root
        var moving: [String]?, inked = 0
        busy.controller.debugBeforeSpaceFlush = {
            guard moving == nil else { return }
            moving = root.debugPageLayers.filter { _, layer in
                !layer.isHidden && (layer.animation(forKey: "spaceSwipe")?.duration ?? .infinity) < Tokens.Motion.hold
            }.map(\.0)
            inked = sidebar.debugChromeInkLayers.filter { _, layer in (layer.animationKeys() ?? []).contains { $0.hasPrefix("chromeLanding.") } }.count
        }
        try await Task.sleep(for: .seconds(1.5))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        let width = Double(sidebar.bounds.width)
        for _ in 1...6 {
            try await Task.sleep(for: .milliseconds(8))
            _ = sidebar.handleSwipe(try #require(scroll(-0.45 * width / 6, phase: 2)))
        }
        try await Task.sleep(for: .milliseconds(8))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(busy.manager.currentSpaceID == busy.spaces[1])
        let pages = try #require(moving)
        #expect(Set(["incoming", "leaving", "pane 0", "pane 1"]).isSubset(of: pages), "\(pages)")
        #expect(inked > 0)
        try await Task.sleep(for: .milliseconds(800))
    }

    /// Landing early on a split, the page left stays out of sight under the split's picture until the switch, so it
    /// never shows between the panes; and nothing leaves a live page out of sight after: the switch, a new swipe, or
    /// a landing that runs out without one.
    @Test func thePageLeftNeverShowsBetweenASplitsPanes() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let busy = try Busy()
        defer { busy.close() }
        let sidebar = busy.controller.sidebar, root = busy.controller.root
        func flick(_ direction: Double) async throws {
            try await Task.sleep(for: .seconds(1.5))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            let width = Double(sidebar.bounds.width)
            for _ in 1...6 {
                try await Task.sleep(for: .milliseconds(8))
                _ = sidebar.handleSwipe(try #require(scroll(-0.5 * width / 6 * direction, phase: 2)))
            }
            try await Task.sleep(for: .milliseconds(8))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        }
        try await flick(1)
        #expect(busy.manager.currentSpaceID == busy.spaces[1])
        try await Task.sleep(for: .milliseconds(800))
        var held: Float?
        busy.controller.debugBeforeSpaceFlush = { if held == nil { held = root.debugLiveOpacity } }
        try await flick(-1)
        busy.controller.debugBeforeSpaceFlush = nil
        #expect(busy.manager.currentSpaceID == busy.spaces[0])
        #expect(held == 0, "the page left showed under the split's picture: \(String(describing: held))")
        #expect(root.debugLiveOpacity == 1)
        try await Task.sleep(for: .milliseconds(800))

        // Straight on the window: from Home, a lift toward the split before the switch, then what comes next.
        let work = try #require(Library.shared.space(busy.spaces[0])), home = try #require(Library.shared.space(busy.spaces[1]))
        busy.manager.switchToSpace(home.id)
        busy.window.contentView?.layoutSubtreeIfNeeded()
        let incoming = try #require(busy.manager.selectedTab(in: work.id)), pair = try #require(busy.manager.split(for: incoming))
        let split = (panes: pair.ids.compactMap { busy.manager.tab(with: $0) }, shape: pair.shape)
        func lift() {
            root.slidePages(share: 0.5, side: -1, incoming: incoming, split: split, of: work)
            root.landPages(side: -1, leaving: busy.manager.selectedTab, of: home, like: nil, arrived: incoming, early: true, arrivingEmpty: false)
        }
        // A new swipe over the landing.
        lift()
        #expect(root.debugLiveOpacity == 0)
        root.slidePages(share: 0.2, side: 1, incoming: nil, of: home)
        #expect(root.debugLiveOpacity == 1)
        root.restPages()
        try await Task.sleep(for: .milliseconds(800))
        // A landing that runs out with no switch.
        lift()
        #expect(root.debugLiveOpacity == 0)
        try await Task.sleep(for: .seconds(1.5))
        #expect(root.debugLiveOpacity == 1)
    }

    /// A landing works out its ink frame by frame without turning the favorites' icons for each: they turn once, at
    /// halfway, as before.
    @Test func aLandingTurnsTheFavoritesIconsOnce() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let busy = try Busy()
        let favorites = (0..<12).map { Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/fav/\($0)")!, title: "Fav \($0)", in: busy.manager.profile.id) }
        defer { Library.shared.removeBookmarks(favorites.map(\.id)); busy.close() }
        let sidebar = busy.controller.sidebar
        try await Task.sleep(for: .seconds(1.2))
        let before = sidebar.favorites.debugIconTurns
        #expect(before.count == 12)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        let width = Double(sidebar.bounds.width)
        for _ in 1...6 {
            try await Task.sleep(for: .milliseconds(8))
            _ = sidebar.handleSwipe(try #require(scroll(-0.4 * width / 6, phase: 2)))
        }
        try await Task.sleep(for: .milliseconds(8))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(busy.manager.currentSpaceID == busy.spaces[1])
        try await Task.sleep(for: .seconds(1.2))
        // Under halfway as the fingers lift: the one turn is the landing's, at halfway.
        for (was, now) in zip(before, sidebar.favorites.debugIconTurns) { #expect(now - was <= 1, "\(now - was) turns") }
    }
}
