import AppKit
import Testing
@testable import Zigzag

/// With one space a sideways swipe has nowhere to go: nothing in the sidebar moves (#1052).
@MainActor @Suite(.serialized)
struct OneSpaceSwipeTests {
    static func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    /// The sidebar as it is on screen this moment, its running animations included.
    private static func picture(_ sidebar: SidebarView) throws -> NSBitmapImageRep {
        CATransaction.flush()
        let layer = try #require(sidebar.layer), size = sidebar.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        (layer.presentation() ?? layer).render(in: context)
        return rep
    }

    /// How many pixels differ by more than rounding.
    private static func changed(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, in region: inout CGRect) -> Int {
        guard let p = a.bitmapData, let q = b.bitmapData, a.bytesPerRow == b.bytesPerRow,
              a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return .max }
        var count = 0
        for y in 0..<a.pixelsHigh {
            for x in 0..<a.pixelsWide {
                let i = y * a.bytesPerRow + x * 4
                if (0..<4).contains(where: { abs(Int(p[i + $0]) - Int(q[i + $0])) > 6 }) {
                    count += 1
                    region = region.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return count
    }

    /// Swipes both ways by trackpad and finger, let go slowly, by a flick and called off: each frame, and the frames
    /// after, are the sidebar at rest.
    static func expectStill(_ sidebar: SidebarView, _ form: Comment) async throws {
        let space = try #require(sidebar.currentSpaceID)
        try #require(sidebar.listedSpaces().map(\.id) == [space])
        let rest = try picture(sidebar)
        var region = CGRect.null
        var frames: [Int] = [], looks: [UUID?] = []
        let look = sidebar.onSwipeLook
        sidebar.onSwipeLook = { looks.append($0); look?($0, $1, $2) }
        defer { sidebar.onSwipeLook = look }
        func frame() async throws {
            try await Task.sleep(for: .milliseconds(8))
            frames.append(changed(rest, try picture(sidebar), in: &region))
        }
        for way in [-1.0, 1.0] {
            for end in [Int64(4), 8] {
                _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
                for _ in 0..<12 {
                    // Sideways movement is the swipe's still, so the list never drifts.
                    #expect(sidebar.handleSwipe(try #require(scroll(way * 14, phase: 2))), form)
                    try await frame()
                }
                _ = sidebar.handleSwipe(try #require(scroll(0, phase: end)))
                for _ in 0..<12 { try await frame() }
            }
            sidebar.touchSwipeBegan()
            for step in 0..<12 {
                sidebar.touchSwipeMoved(by: way * 14, at: ProcessInfo.processInfo.systemUptime + Double(step) * 0.008)
                try await frame()
            }
            sidebar.touchSwipeEnded(velocity: way * 900, cancelled: false)
            for _ in 0..<12 { try await frame() }
        }
        #expect(frames.allSatisfy { $0 == 0 }, "\(form): pixels changed in \(region) frame by frame \(frames)")
        #expect(looks.allSatisfy { $0 == nil }, form)
        #expect(sidebar.currentSpaceID == space && sidebar.debugShownPane == nil, form)
    }

    private func still(folded: Bool) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let before = Library.shared.snapshot
        let kept = BrowserRootView.defaults, name = "OneSpaceSwipeTests.\(UUID().uuidString)"
        BrowserRootView.defaults = UserDefaults(suiteName: name)!
        defer {
            BrowserRootView.defaults.removePersistentDomain(forName: name)
            BrowserRootView.defaults = kept
            Library.shared.restore(before)
        }
        let space = Library.shared.addSpace(name: "Only").id
        for page in ["Docs", "Notes"] { _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/one/\(page)")!, title: page, to: space) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        for title in ["Mail", "News", "Maps"] { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: title) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700), sidebarVisible: true, sidebarFolded: folded)
        defer { controller.window?.close() }
        controller.sidebar.listedSpaces = { [Library.shared.space(space)].compactMap { $0 } }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try #require(controller.root.isFolded == folded)
        try await Task.sleep(for: .seconds(1))
        try await Self.expectStill(controller.sidebar, folded ? "folded" : "open")
    }

    @Test func theOpenSidebarStaysStill() async throws { try await still(folded: false) }

    @Test func theFoldedSidebarStaysStill() async throws { try await still(folded: true) }
}
