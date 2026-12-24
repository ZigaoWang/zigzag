import AppKit
import os
import Testing
import WebKit
@testable import Zigzag

/// Where a picked section shows in Zigzag Mini, and on what, as it opens and as its window is resized (#1046).
@MainActor @Suite(.serialized)
struct MiniSectionPlacementTests {
    private static let green = "background:#00ff00;"
    private static let words = String(repeating: "Some words that wrap here. ", count: 14)

    /// Opens `#s`, picked at `size` on a 1000 × 700 page, from a page of its own.
    private func withSection(style: String, around: String = "", inside: String = "", size: CGSize = CGSize(width: 300, height: 200),
                             _ body: (MiniWindowController) async throws -> Void) async throws {
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0}body{height:4000px}main{height:3000px}
        \(around) #s{\(style)}</style></head><body><main><div id="s">\(inside)</div></main></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("page.html")
        try html.write(to: file, atomically: true, encoding: .utf8)
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: true)
        defer { manager.invalidate() }
        let source = manager.newTab(url: nil, spaceID: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        let section = MiniSection(selector: "#s", size: size, viewport: CGSize(width: 1000, height: 700))
        let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
        defer {
            if let window = mini.window { KeepOnTop.set(false, for: window) }
            mini.window?.close()
        }
        try await body(mini)
    }

    private func isShown(_ mini: MiniWindowController) -> Bool {
        mini.root.card.sectionIsPlaced && mini.tab.webView?.alphaValue == 1
    }

    private func waitUntilShown(_ mini: MiniWindowController) async throws {
        for _ in 0..<500 where !(isShown(mini) && mini.sectionHasLoaded && !mini.tab.isLoading) {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(isShown(mini) && mini.sectionHasLoaded)
    }

    /// The page's colors at the window's corners and middle, as WebKit draws them there.
    private func colors(_ mini: MiniWindowController) async throws -> [NSColor] {
        let view = try #require(mini.tab.webView), holder = try #require(view.superview)
        let room = mini.root.card.bounds.size
        let area = WKSnapshotConfiguration()
        area.rect = CGRect(x: -holder.frame.minX, y: holder.frame.maxY - room.height, width: room.width, height: room.height)
        let data = try #require(try await view.takeSnapshot(configuration: area).tiffRepresentation)
        let picture = try #require(NSBitmapImageRep(data: data))
        return [(0.02, 0.02), (0.98, 0.02), (0.5, 0.5), (0.02, 0.98), (0.98, 0.98)].compactMap { x, y in
            picture.colorAt(x: Int(Double(picture.pixelsWide) * x), y: Int(Double(picture.pixelsHigh) * y))?.usingColorSpace(.sRGB)
        }
    }

    private func isGreen(_ color: NSColor) -> Bool {
        color.greenComponent > 0.9 && color.redComponent < 0.15 && color.blueComponent < 0.15
    }

    /// The element's box is where the crop has it, and fills the window.
    private func expectInPlace(_ mini: MiniWindowController, _ note: Comment) async throws {
        let view = try #require(mini.tab.webView)
        let crop = try #require(mini.root.card.sectionCrop)
        let box = try await view.evaluateJavaScript("(()=>{const r=document.querySelector('#s').getBoundingClientRect();return [r.left,r.top,r.width,r.height]})()") as? [Double] ?? []
        try #require(box.count == 4)
        #expect(abs(box[0] - crop.element.minX) < 1 && abs(box[1] - crop.element.minY) < 1, note)
        #expect(abs(box[2] - crop.element.width) < 1 && abs(box[3] - crop.element.height) < 1, note)
        let room = mini.root.card.bounds.size
        #expect(abs(box[2] * crop.scale - room.width) < 1.5 && abs(box[3] * crop.scale - room.height) < 1.5, note)
        for color in try await colors(mini) { #expect(isGreen(color), note) }
    }

    private func resize(_ mini: MiniWindowController, by dx: CGFloat) throws {
        let window = try #require(mini.window), old = window.frame
        let size = mini.windowWillResize(window, to: NSSize(width: old.width + dx, height: old.height))
        window.setFrame(NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    nonisolated private static let kinds = [
        "position:absolute;left:300px;top:1500px;width:300px;height:200px",
        "position:fixed;right:0;bottom:0;width:300px;height:200px",
        "position:sticky;top:20px;margin-left:700px;width:300px;height:200px",
        "margin:900px 0 0 200px;width:420px;font:17px/1.4 Georgia;color:#00ff00",
    ]

    /// Nothing shows until the section is in place, and from then on it stays there.
    @Test(arguments: kinds) func theFirstFrameShownIsInPlace(_ style: String) async throws {
        let wraps = style.contains("Georgia")
        try await withSection(style: Self.green + style, inside: wraps ? Self.words : "",
                              size: CGSize(width: wraps ? 420 : 300, height: wraps ? 190 : 200)) { mini in
            #expect(!mini.root.card.sectionIsPlaced)
            try await waitUntilShown(mini)
            let frame = mini.window?.frame, zoom = mini.tab.webView?.pageZoom
            try await expectInPlace(mini, "\(style)")
            var changes = 0
            for _ in 0..<100 {
                if mini.window?.frame != frame || mini.tab.webView?.pageZoom != zoom { changes += 1 }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(changes == 0, "\(style): changed after it showed")
            try await expectInPlace(mini, "\(style)")
        }
    }

    /// After a resize the window takes at most one new height for the text's new wrapping, then stays.
    @Test(arguments: kinds) func aResizeSettlesOnce(_ style: String) async throws {
        let wraps = style.contains("Georgia")
        try await withSection(style: Self.green + style, inside: wraps ? Self.words : "",
                              size: CGSize(width: wraps ? 420 : 300, height: wraps ? 190 : 200)) { mini in
            try await waitUntilShown(mini)
            for step in 0..<12 { try resize(mini, by: step < 8 ? 17 : -13) }
            var frames = [mini.window?.frame]
            for _ in 0..<150 {
                if mini.window?.frame != frames.last { frames.append(mini.window?.frame) }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(frames.count <= 3, "\(style): \(frames)")
            let settled = frames.count
            for _ in 0..<60 {
                if mini.window?.frame != frames.last { frames.append(mini.window?.frame) }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(frames.count == settled, "\(style): still changing, \(frames)")
            try await expectInPlace(mini, "\(style)")
        }
    }

    /// While the window's edge is dragged the section is enlarged as drawn, from its top left corner, and the page
    /// draws again once, as the drag ends.
    @Test func draggingTheEdgeDrawsThePageOnce() async throws {
        try await withSection(style: Self.green + Self.kinds[3], inside: Self.words, size: CGSize(width: 420, height: 190)) { mini in
            try await waitUntilShown(mini)
            let window = try #require(mini.window), view = try #require(mini.tab.webView)
            let zoom = view.pageZoom, width = window.frame.width
            mini.windowWillStartLiveResize(Notification(name: NSWindow.willStartLiveResizeNotification, object: window))
            for _ in 0..<8 {
                try resize(mini, by: 17)
                #expect(view.pageZoom == zoom)
                let clip = try #require(view.superview?.superview)
                #expect(abs(mini.root.card.sectionStretch - window.frame.width / width) < 0.01)
                // The section's top left corner stays in the window's.
                let layer = try #require(clip.layer), holder = try #require(view.superview?.layer)
                let crop = try #require(mini.root.card.sectionCrop)
                let corner = NSPoint(x: crop.element.minX * crop.scale, y: view.superview!.bounds.height - crop.element.minY * crop.scale)
                let shown = layer.convert(corner, from: holder)
                #expect(abs(shown.x) < 1 && abs(shown.y - clip.bounds.height) < 1, "\(shown) in \(clip.bounds)")
                try await Task.sleep(for: .milliseconds(20))
            }
            mini.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))
            #expect(mini.root.card.sectionStretch == 1)
            #expect(view.pageZoom > zoom)
            try await Task.sleep(for: .milliseconds(700))
            try await expectInPlace(mini, "after the drag")
        }
    }

    /// A see-through section stands on what its page has behind it: the nearest solid color, or a picture.
    @Test(arguments: ["body{background:#00ff00}", "main{background:#00ff00}", "body{background:#ff0000}main{background:rgb(0,255,0)}",
                      "html{background:#00ff00}", "body{background:linear-gradient(#00ff00,#00ff00)}",
                      "main{background:linear-gradient(#00ff00,#00ff00)}", "body{background:#00ff00}main{background:rgba(0,255,0,.5)}"])
    func aSeeThroughSectionKeepsItsPagesBackground(_ around: String) async throws {
        try await withSection(style: "margin:400px 0 0 200px;width:300px;height:200px", around: around) { mini in
            try await waitUntilShown(mini)
            for color in try await colors(mini) { #expect(isGreen(color), "\(around): \(color)") }
        }
    }

    /// An ordinary window's Mini showing part of a page from `server`.
    private func withServedSection(_ server: LocalPageServer, _ body: (MiniWindowController, URL) async throws -> Void) async throws {
        let url = try await server.start()
        let space = Library.shared.spaces[0].id, manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let source = manager.newTab(url: nil, spaceID: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        let section = MiniSection(selector: "#s", size: CGSize(width: 300, height: 200), viewport: CGSize(width: 1000, height: 700))
        let mini = MiniWindowController.open(section: section, from: url, in: controller, opener: source)
        defer { close(mini) }
        try await body(mini, url)
    }

    private func close(_ mini: MiniWindowController) {
        if let window = mini.window { KeepOnTop.set(false, for: window) }
        mini.window?.close()
    }

    nonisolated private static let served = "<!doctype html><style>body{margin:0;height:4000px}#s{margin:400px 0 0 200px;width:300px;height:200px;background:#00ff00}</style><div id='s'></div>"

    /// An update's restart brings a Mini back on the part of the page it showed, in the same frame and still on top.
    @Test func aSectionComesBackAfterAnUpdate() async throws {
        let server = try LocalPageServer { _, _ in .html(Self.served) }
        defer { server.stop() }
        try await withServedSection(server) { mini, _ in
            try await waitUntilShown(mini)
            let saved = try #require(mini.savedForRelaunch), frame = try #require(mini.window?.frame)
            #expect(saved.section?.selector == "#s")
            close(mini)
            let again = MiniWindowController.reopen(saved)
            defer { close(again) }
            #expect(again.section?.selector == "#s")
            let now = try #require(again.window?.frame)
            #expect(abs(now.width - frame.width) < 1 && abs(now.height - frame.height) < 1 && abs(now.maxY - frame.maxY) < 1, "\(now) \(frame)")
            #expect(again.window.map(KeepOnTop.isOn) == true)
            try await waitUntilShown(again)
            for color in try await colors(again) { #expect(isGreen(color), "\(color)") }
        }
    }

    /// Its page can't be loaded for a while: what went wrong shows whole at the Mini's own size, and the section comes
    /// back with the page.
    @Test func aSectionWaitsOutAPageThatCantBeLoaded() async throws {
        let down = OSAllocatedUnfairLock(initialState: false)
        let server = try LocalPageServer { _, _ in
            down.withLock { $0 } ? LocalPageServer.Reply(status: "502 Bad Gateway", body: Data()) : .html(Self.served)
        }
        defer { server.stop() }
        try await withServedSection(server) { mini, _ in
            try await waitUntilShown(mini)
            let size = try #require(mini.window?.frame.size)
            down.withLock { $0 = true }
            mini.tab.reload()
            for _ in 0..<300 where !mini.tab.showsErrorPage || mini.section != nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(mini.tab.showsErrorPage && mini.section == nil)
            #expect((mini.window?.frame.width ?? 0) >= Tokens.Metric.miniWindowMinSize.width)
            #expect(!mini.overlay.subviews.contains { ($0 as? ToastView)?.label.stringValue == MiniWindowController.sectionNotFound })
            // An update's restart meanwhile keeps it too, at the size it had.
            let saved = try #require(mini.savedForRelaunch)
            #expect(saved.section?.selector == "#s")
            #expect(abs(saved.frame[2] - size.width) < 1 && abs(saved.frame[3] - size.height) < 1, "\(saved.frame) \(size)")
            down.withLock { $0 = false }
            mini.tab.reload()
            for _ in 0..<300 where mini.section == nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(mini.section?.selector == "#s")
            let back = try #require(mini.window?.frame.size)
            #expect(abs(back.width - size.width) < 1 && abs(back.height - size.height) < 1, "\(back) \(size)")
            try await waitUntilShown(mini)
            for color in try await colors(mini) { #expect(isGreen(color), "\(color)") }
        }
    }

    /// The strip from 72 up, light and dark, in the folder TEST_RUNNER_ZIGZAG_MINI_SHOTS names.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZIGZAG_MINI_SHOTS"] != nil)) func picturesOfNarrowStrips() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ZIGZAG_MINI_SHOTS"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let shownLook = NSApp.appearance
            NSApp.appearance = NSAppearance(named: look)
            defer { NSApp.appearance = shownLook }
            for (width, height) in [(72, 720), (120, 720), (200, 720), (288, 720), (360, 260), (520, 300)] as [(CGFloat, CGFloat)] {
                let size = CGSize(width: width, height: height - Tokens.Metric.miniStripHeight)
                let ground = name == "dark" ? "#16181d" : "#ffffff"
                try await withSection(style: "background:\(ground);width:\(size.width)px;height:\(size.height)px",
                                      around: "html{color-scheme:\(name)}body{background:\(ground)}", size: size) { mini in
                    try await waitUntilShown(mini)
                    let window = try #require(mini.window)
                    window.appearance = NSAppearance(named: look)
                    window.minSize = .zero
                    for (kind, section) in [("section", true), ("ordinary", false)] where section || width >= 360 {
                        if !section { mini.showWholePage() }
                        mini.strip(section: section)
                        window.setFrame(NSRect(x: 200, y: 200, width: width, height: height), display: true)
                        mini.strip(section: section)
                        let view = try #require(window.contentView?.superview)
                        view.layoutSubtreeIfNeeded()
                        #expect(abs(window.frame.width - width) <= 24, "\(kind) \(width): \(window.frame)")
                        let top = NSRect(x: 0, y: view.isFlipped ? 0 : view.bounds.height - 34, width: view.bounds.width, height: 34)
                        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: top))
                        view.cacheDisplay(in: top, to: rep)
                        try rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("mini-\(kind)-\(Int(width))-\(name).png"))
                    }
                }
            }
        }
    }
}

private extension MiniWindowController {
    /// The strip with a long German Open in.
    func strip(section: Bool) {
        root.strip.openButton.show("In „Persönliche Projekte“ öffnen", keys: "⌘O")
        root.strip.layout()
    }
}
