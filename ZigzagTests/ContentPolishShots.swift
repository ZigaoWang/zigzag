import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of the capsule buttons, the tab overview, History and the Archive, download rows and the Markdown viewer,
/// light and dark, with what they share measured. Drawn in process, never captured from the screen; written to
/// build/test-logs/shots as `content-<name>-<light|dark>.png`.
@MainActor @Suite(.serialized)
struct ContentPolishShots {
    private final class Flipped: NSView { override var isFlipped: Bool { true } }

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done?.resume(); done = nil }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { done?.resume(); done = nil }
    }

    static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    static func write(_ png: Data, _ name: String, dark: Bool) throws {
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent("content-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// The view drawn at `scale` over a plain backdrop.
    static func save(_ view: NSView, _ name: String, dark: Bool, scale: CGFloat = 2) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let size = view.bounds.size
        let out = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        out.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSColor(white: dark ? 0.16 : 0.9, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        rep.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
        NSGraphicsContext.restoreGraphicsState()
        try write(try #require(out.representation(using: .png, properties: [:])), name, dark: dark)
    }

    static func host(_ size: NSSize, dark: Bool) -> (NSWindow, NSView) {
        let host = Flipped(frame: NSRect(origin: .zero, size: size))
        host.wantsLayer = true
        host.layer?.backgroundColor = (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.96, alpha: 1)).cgColor
        // Off screen, but on, so its layers are built and drawn as in a real window.
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        return (window, host)
    }

    static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    static func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    // MARK: - Capsule buttons

    /// A capsule's edge and its shadow are one round shape at the ends, at any height it's given, even a frame set
    /// without a layout pass (a toast's action).
    @Test func capsuleEdgeAndShadowShareTheirEnds() throws {
        for dark in [false, true] {
            let (window, host) = Self.host(NSSize(width: 360, height: 80), dark: dark)
            defer { window.close() }
            let plain = PillButton(title: "Show in Finder", style: .plain)
            let undo = PillButton(title: "Undo", style: .plain)
            let quiet = PillButton(title: "Close 4 Duplicates", style: .quiet)
            [plain, undo, quiet].forEach { host.addSubview($0) }
            plain.frame = NSRect(x: 16, y: 16, width: plain.fittingWidth, height: Tokens.Page.controlHeight)
            host.layoutSubtreeIfNeeded()
            // Sized by hand, as the toast does, after it was laid out at another size.
            undo.frame = NSRect(x: 16, y: 16, width: 40, height: Tokens.Page.controlHeight)
            host.layoutSubtreeIfNeeded()
            undo.frame = NSRect(x: plain.frame.maxX + 16, y: 18, width: undo.fittingWidth, height: Tokens.Metric.toastButtonHeight)
            quiet.frame = NSRect(x: 16, y: 52, width: quiet.fittingWidth, height: Tokens.Page.controlHeight)
            for button in [plain, undo] {
                let layer = try #require(button.layer)
                #expect(abs(layer.cornerRadius - button.bounds.height / 2) < 0.01, "\(button.title) \(layer.cornerRadius) \(button.bounds)")
                #expect(layer.cornerCurve == .circular, "\(button.title)")
                let shadow = try #require(layer.shadowPath)
                #expect(shadow.boundingBoxOfPath.equalTo(button.bounds), "\(button.title) \(shadow.boundingBoxOfPath) \(button.bounds)")
            }
            try Self.save(host, "capsules", dark: dark, scale: 4)
        }
    }

    // MARK: - Tab overview

    @Test func tabOverview() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            for i in 0..<5 { manager.select(manager.newTab(url: URL(string: "about:blank#\(i)"), spaceID: space)) }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.layoutSubtreeIfNeeded()
            controller.desk.show()
            Self.pump(1.2)
            let content = try #require(controller.window?.contentView)
            content.layoutSubtreeIfNeeded()
            try Self.save(content, "tab-overview", dark: dark)
            let cards = Self.all(content).compactMap { $0 as? TabThumbnailView }.filter { !$0.isHidden && $0.window != nil }
            #expect(cards.count == 5)
            #if DEBUG
            for card in cards {
                // One mark on the current card: its fill, never the focus ring too.
                if card.isCurrent {
                    #expect(!card.debugRingShown, "the current card shows its fill and a ring")
                }
                // A blank page shows the space's wash with its icon, the current one too; its title isn't said twice.
                #expect(card.debugShowsPlaceholder, "\(card.title.stringValue) shows a blank picture")
                #expect(!card.debugShowsSiteName, "\(card.title.stringValue) says its title twice")
            }
            #endif
            for card in cards {
                // The icon and title share the picture's middle, as far apart as in a sidebar row.
                let start = card.title.frame.minX + Label.inset, end = start + card.title.inkWidth
                #expect(abs(start - card.icon.frame.maxX - Tokens.Space.x2) < 0.01)
                #expect(abs((card.icon.frame.minX + end) / 2 - card.imageClip.frame.midX) < 0.5, "\(card.icon.frame) \(end) \(card.imageClip.frame)")
            }
            // The search's capsule: round ends, so its focus ring runs unbroken.
            for field in Self.all(content).compactMap({ $0 as? FilledField }) where field.isPill && field.window != nil {
                #expect(field.layer?.cornerCurve == .circular)
            }
            if let header = Self.all(content).compactMap({ $0 as? DeskHeaderView }).first(where: { !$0.isHidden }) {
                // Close Duplicates reads as a button: the edged look, not words that light up under the pointer.
                #expect(header.duplicatesButton.style == .plain)
                #expect(header.duplicatesButton.frame.minX - header.count.frame.maxX == Tokens.Space.x3)
            }
            controller.desk.hide(openingTab: nil)
            Self.pump(0.4)
        }
    }

    // MARK: - Tab overview close button

    /// A page picture: a light or dark page with lines of text, or a busy one of colored stripes.
    private static func page(_ kind: Int) -> NSImage {
        NSImage(size: NSSize(width: 1280, height: 800), flipped: true) { rect in
            let ground: NSColor = kind == 0 ? .white : kind == 1 ? NSColor(white: 0.07, alpha: 1) : .systemTeal
            ground.setFill()
            rect.fill()
            if kind == 2 {
                for (i, color) in [NSColor.systemOrange, .systemYellow, .systemPurple, .white, .black].enumerated() {
                    color.setFill()
                    NSRect(x: CGFloat(i) * 260 + 300, y: 0, width: 130, height: 800).fill()
                }
            } else {
                (kind == 0 ? NSColor(white: 0.25, alpha: 1) : NSColor(white: 0.85, alpha: 1)).setFill()
                for row in 0..<12 { NSRect(x: 80, y: 60 + CGFloat(row) * 56, width: row % 3 == 0 ? 700 : 1100, height: 18).fill() }
            }
            return true
        }
    }

    /// The disc's and the ×'s ink boxes in a close button's own pixels, and the ring's two outer pixels at its left, right,
    /// top and bottom, read across its middle.
    private static func measureClose(_ close: CardCloseButton) throws -> (scale: Int, disc: NSRect, ink: NSRect, ring: [String]) {
        close.layoutSubtreeIfNeeded()
        try #require(!close.isHidden, "The close button must still be visible when captured")
        let rep = try #require(close.bitmapImageRepForCachingDisplay(in: close.bounds))
        close.cacheDisplay(in: close.bounds, to: rep)
        let w = rep.pixelsWide, h = rep.pixelsHigh
        try #require(close.bounds.width >= 1 && CGFloat(w) >= close.bounds.width)
        let scale = w / Int(close.bounds.width)
        func px(_ x: Int, _ y: Int) -> (l: Int, a: Int) {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else {
                Issue.record("Unreadable close button pixel at (\(x), \(y))")
                return (0, 0)
            }
            return (Int((c.redComponent * 0.3 + c.greenComponent * 0.59 + c.blueComponent * 0.11) * 255), Int(c.alphaComponent * 255))
        }
        // The disc: pixels at least half opaque; the shadow never is.
        var disc = (x0: w, y0: h, x1: -1, y1: -1)
        for y in 0..<h { for x in 0..<w where px(x, y).a >= 128 { disc = (min(disc.x0, x), min(disc.y0, y), max(disc.x1, x), max(disc.y1, y)) } }
        // An empty capture leaves the bounds inverted. Fail the measurement before sampling outside the bitmap.
        let ringRoom = 3 * scale
        try #require(disc.x1 - disc.x0 >= 2 * ringRoom && disc.y1 - disc.y0 >= 2 * ringRoom, "Missing or incomplete close button disc")
        let midX = (disc.x0 + disc.x1) / 2, midY = (disc.y0 + disc.y1) / 2
        // The fill beside the ×, and its ink where the strokes cross.
        let fill = px(disc.x0 + 5 * scale, midY), center = px(midX, midY)
        // The ink: inside the ring, pixels at least half way from the fill to the ink.
        var ink = (x0: w, y0: h, x1: -1, y1: -1)
        try #require(center.l != fill.l, "Missing close glyph")
        for y in (disc.y0 + ringRoom)...(disc.y1 - ringRoom) {
            for x in (disc.x0 + ringRoom)...(disc.x1 - ringRoom) where abs(px(x, y).l - fill.l) * 2 >= abs(center.l - fill.l) {
                ink = (min(ink.x0, x), min(ink.y0, y), max(ink.x1, x), max(ink.y1, y))
            }
        }
        // Each side's two outer pixels, as opacity/lightness: the same on all four when the ring sits evenly.
        func side(_ a: (Int, Int), _ b: (Int, Int)) -> String { "\(px(a.0, a.1).a)/\(px(a.0, a.1).l) \(px(b.0, b.1).a)/\(px(b.0, b.1).l)" }
        let ring = [side((disc.x0, midY), (disc.x0 + 1, midY)), side((disc.x1, midY), (disc.x1 - 1, midY)),
                    side((midX, disc.y0), (midX, disc.y0 + 1)), side((midX, disc.y1), (midX, disc.y1 - 1))]
        func box(_ b: (x0: Int, y0: Int, x1: Int, y1: Int)) -> NSRect { NSRect(x: b.x0, y: b.y0, width: b.x1 - b.x0 + 1, height: b.y1 - b.y0 + 1) }
        return (scale, box(disc), box(ink), ring)
    }

    /// The × on overview cards at the smallest and largest card widths, over a light, a dark and a busy page: the card
    /// under the pointer, the × under it and pressed, a keyboard-focused card and the current one.
    @Test func tabOverviewClose() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<3).map { i in
            let tab = manager.newTab(url: URL(string: "about:blank#\(i)"), spaceID: space)
            tab.debugUseSnapshot(Self.page(i))
            return tab
        }
        var lines: [String] = []
        for dark in [false, true] {
            for width in [Tokens.Metric.deskCardWidth, Tokens.Metric.deskCardMaxWidth] {
                let inset = Tokens.Space.x1
                let height = round((width - inset * 2) * 0.625) + TabThumbnailView.titleHeight + inset
                let states = ["card-hover", "close-hover", "close-pressed", "focused", "current"]
                let gap: CGFloat = 16
                let size = NSSize(width: CGFloat(states.count) * (width + gap) + gap, height: CGFloat(tabs.count) * (height + gap) + gap)
                let (window, host) = Self.host(size, dark: dark)
                defer { window.close() }
                var hoverStates: [(TabThumbnailView, InteractiveView, String)] = []
                for (row, tab) in tabs.enumerated() {
                    for (col, state) in states.enumerated() {
                        let card = TabThumbnailView()
                        card.inset = inset
                        card.showsRing = true
                        card.onClose = {}
                        card.configure(tab)
                        card.frame = NSRect(x: gap + CGFloat(col) * (width + gap), y: gap + CGFloat(row) * (height + gap), width: width, height: height)
                        host.addSubview(card)
                        card.layoutSubtreeIfNeeded()
                        card.isFocused = state == "focused"
                        card.isCurrent = state == "current"
                        let close = try #require(Self.all(card).compactMap { $0 as? InteractiveView }.first { $0.accessibilityLabel() == "Close Tab" })
                        hoverStates.append((card, close, state))
                        #expect(close.accessibilityRole() == .button)
                        #if DEBUG
                        // The keyboard's ring goes round the whole card, name included, on its corners.
                        #expect(card.debugRingShown == (state == "focused"))
                        #expect(card.debugRing.frame == card.bounds && card.debugRing.radius == card.layer?.cornerRadius, "\(card.debugRing) \(card.bounds)")
                        #endif
                        if row == 0, col == 0 {
                            let target = close.convert(close.bounds, to: card)
                            let picture = card.imageClip.frame
                            lines.append("\(dark ? "dark" : "light") \(Int(width)): target \(target) picture \(picture) inset right \(picture.maxX - target.maxX) top \(target.minY - picture.minY)")
                            #expect(target.width >= 24 && target.height >= 24, "the ×'s target is at least 24pt")
                            #expect(picture.contains(target), "the ×'s target stays on the picture")
                        }
                    }
                }
                Self.pump(0.3)
                // The run loop can refresh hover from the real pointer outside this offscreen window.
                // Set the pictured states immediately before capturing them.
                for (card, close, state) in hoverStates {
                    card.isHovered = true
                    #expect(!close.isHidden, "the × shows on a hovered card")
                    close.isHovered = state == "close-hover" || state == "close-pressed"
                    close.isPressed = state == "close-pressed"
                    close.layoutSubtreeIfNeeded()
                }
                try Self.save(host, "overview-close-\(Int(width))", dark: dark)
                #if DEBUG
                // The resting × on the first card, measured in its own pixels and against the picture's corner.
                let card = try #require(host.subviews.compactMap { $0 as? TabThumbnailView }.first)
                let close = try #require(Self.all(card).compactMap { $0 as? CardCloseButton }.first)
                let m = try Self.measureClose(close)
                let mode = dark ? "dark" : "light"
                lines.append("\(mode) \(Int(width)) @\(m.scale)x: disc box \(m.disc) ink box \(m.ink) gaps left \(m.ink.minX - m.disc.minX) right \(m.disc.maxX - m.ink.maxX) top \(m.ink.minY - m.disc.minY) bottom \(m.disc.maxY - m.ink.maxY) px; ring left/right/top/bottom \(m.ring)")
                #expect(abs((m.ink.minX - m.disc.minX) - (m.disc.maxX - m.ink.maxX)) <= 0.5, "\(mode) \(width): the × is off center sideways")
                #expect(abs((m.ink.minY - m.disc.minY) - (m.disc.maxY - m.ink.maxY)) <= 0.5, "\(mode) \(width): the × is off center up and down")
                #expect(Set(m.ring).count == 1, "\(mode) \(width): the ring is uneven \(m.ring)")
                let disc = close.convert(close.debugDiscFrame, to: card), picture = card.imageClip.frame
                let radius = Tokens.Radius.thumbnail
                let top = disc.minY - picture.minY, right = picture.maxX - disc.maxX
                // Along the diagonal: from the disc's center to the corner's curve, less the disc's radius.
                let arc = NSPoint(x: picture.maxX - radius, y: picture.minY + radius)
                let curve = hypot(disc.midX - arc.x, disc.midY - arc.y) + radius - disc.width / 2
                lines.append("\(mode) \(Int(width)): disc \(disc.width)pt, edge gaps top \(top) right \(right)pt, gap to the corner's curve \(String(format: "%.2f", curve))pt, corner radius \(radius)")
                #expect(top == right, "the disc sits on the corner's diagonal")
                #endif
            }
        }
        try lines.joined(separator: "\n").write(to: Self.shots.appendingPathComponent("overview-close.txt"), atomically: true, encoding: .utf8)
    }

    // MARK: - History and Archive

    @Test func historyAndArchiveEndOnTheGutter() async throws {
        for (name, url) in [("history", HistoryPage.url), ("archive", ArchivePage.url)] {
            for dark in [false, true] {
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .nonPersistent()
                HistoryPage.attach(to: configuration)
                let size = NSRect(x: 0, y: 0, width: 960, height: 560)
                let webView = WKWebView(frame: size, configuration: configuration)
                let window = NSWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = webView
                let loading = Loading()
                webView.navigationDelegate = loading
                await withCheckedContinuation { done in
                    loading.done = done
                    webView.load(URLRequest(url: url))
                }
                withExtendedLifetime(loading) {}
                try await Task.sleep(for: .milliseconds(600))
                let read = """
                const kids = [...document.querySelectorAll('.page-header > .inner > *')].filter((e) => e.offsetParent);
                const last = kids[kids.length - 1]; const button = last.querySelector('.button') || last;
                const l = button.getBoundingClientRect();
                const rows = document.querySelectorAll('#list .row, #list > *').length;
                const text = document.getElementById('emptyText');
                const t = text && text.offsetParent ? text.getBoundingClientRect() : null;
                const lh = text ? parseFloat(getComputedStyle(text).lineHeight) : 0;
                let lines = [];
                if (t) { const range = document.createRange(); range.selectNodeContents(text);
                  const rows = {}; for (const c of range.getClientRects()) { const k = Math.round(c.top); rows[k] = (rows[k] || 0) + c.width; }
                  lines = Object.values(rows); }
                const clear = document.getElementById('clearButton');
                return { right: l.left + l.width, width: document.documentElement.clientWidth, rows, emptyHeight: t ? t.height : 0, line: lh, lines,
                         clearOff: clear ? clear.disabled || clear.hidden : true };
                """
                let r = try #require(try await webView.callAsyncJavaScript(read, contentWorld: .page) as? [String: Any])
                let width = try #require(r["width"] as? Double), right = try #require(r["right"] as? Double)
                let rows = r["rows"] as? Int ?? 0
                let page = Tokens.Page.self
                let side = width <= Double(page.narrowWidth) ? Double(page.narrowGutter) : Double(page.gutter)
                let gutter = side + max(0, (width - Double(page.maxWidth) - side * 2) / 2)
                // With no rows, the last control ends on the gutter, as the Archive's search does; with rows,
                // History's Clear ends on their times, past the × column.
                let held = name == "history" && rows > 0 ? 30.0 : 0
                #expect(abs(width - right - gutter - held) < 0.5, "\(name) right \(right) of \(width), rows \(rows)")
                // An empty page has nothing to clear, so its Clear can't be pressed.
                if rows == 0 { #expect(r["clearOff"] as? Bool == true, "\(name) offers Clear with nothing in it") }
                // An empty page's words in at most two even lines.
                if let height = r["emptyHeight"] as? Double, let line = r["line"] as? Double, height > 0 {
                    #expect(height < line * 2.5, "\(name) empty text \(height) for a \(line) line")
                    if let lines = r["lines"] as? [Double], lines.count == 2 { #expect(abs(lines[0] - lines[1]) < 80, "\(name) lines \(lines)") }
                }
                let picture = try await webView.takeSnapshot(configuration: nil)
                let png = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
                try Self.write(png, name, dark: dark)
            }
        }
    }

    // MARK: - Download rows

    @Test func downloadRows() throws {
        for dark in [false, true] {
            let height = Tokens.Space.x12 + Tokens.Space.x2
            let (window, host) = Self.host(NSSize(width: 332, height: (height + 8) * 4 + 8), dark: dark)
            defer { window.close() }
            var rows: [DownloadRowView] = []
            for (i, (hovered, promised)) in [(true, false), (false, true), (false, false)].enumerated() {
                let item = DownloadItem(filename: i == 2 ? "empty.txt" : "Annual Report 2026.pdf", sourceURL: URL(string: "https://example.com/report.pdf"), isPrivate: false)
                if i == 2 {
                    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("ContentPolishShots-\(UUID().uuidString)-empty.txt")
                    try Data().write(to: empty)
                    DownloadManager.shared.debugSetState(.finished, of: item)
                    DownloadManager.shared.debugSetDestination(empty, of: item)
                    item.started = Date().addingTimeInterval(-3600)
                } else {
                    DownloadManager.shared.debugSetState(.downloading, of: item)
                    // Under way: its file chosen and bytes coming, so it can pause.
                    DownloadManager.shared.debugSetDestination(FileManager.default.temporaryDirectory.appendingPathComponent("ContentPolishShots-\(UUID().uuidString).pdf"), of: item)
                    DownloadManager.shared.debugSetProgress(14_200_000, of: 38_500_000, speed: 2_400_000, on: item)
                    DownloadManager.shared.debugPromiseOpen(promised, on: item)
                }
                let row = DownloadRowView(frame: NSRect(x: 8, y: 8 + CGFloat(i) * (height + 8), width: 316, height: height))
                host.addSubview(row)
                row.configure(item)
                row.isHovered = hovered
                row.layoutSubtreeIfNeeded()
                rows.append(row)
            }
            let canceled = DownloadItem(filename: "Budget.numbers", sourceURL: URL(string: "https://example.com/budget.numbers"), isPrivate: false)
            DownloadManager.shared.debugSetState(.cancelled, of: canceled)
            let canceledRow = DownloadRowView(frame: NSRect(x: 8, y: 8 + 3 * (height + 8), width: 316, height: height))
            host.addSubview(canceledRow)
            canceledRow.configure(canceled)
            #if DEBUG
            // The glyph saying a click opens the file is a mark, not a third button: nothing to press, no fill.
            for row in rows.prefix(2) {
                let controls = Self.all(row).filter { $0 !== row && !$0.isHidden && $0 is InteractiveView }
                #expect(controls.count == 2, "\(controls.map { type(of: $0) })")
                #expect(row.debugPromiseShown)
            }
            // Still starting, nothing come yet: Cancel alone.
            let starting = DownloadItem(filename: "Starting.pdf", sourceURL: URL(string: "https://example.com/starting.pdf"), isPrivate: false)
            DownloadManager.shared.debugSetState(.downloading, of: starting)
            let startingRow = DownloadRowView(frame: NSRect(x: 8, y: 8, width: 316, height: height))
            startingRow.configure(starting)
            startingRow.layoutSubtreeIfNeeded()
            #expect(starting.isStarting)
            #expect(Self.all(startingRow).filter { $0 !== startingRow && !$0.isHidden && $0 is InteractiveView }.count == 1)
            // An empty file says its size in numbers, as Finder does.
            #expect(rows[2].debugStatus.hasPrefix("0 bytes"), "\(rows[2].debugStatus)")
            #endif
            try Self.save(host, "download-rows", dark: dark)
        }
    }

    // MARK: - Markdown

    @Test func markdownTablesAndTasks() async throws {
        let text = """
        # Notes

        - Files open in a tab with one bar
        - [x] Code in Xcode's colors
        - [ ] Tables like Numbers

        | Format | Viewer |
        | --- | --- |
        | Word | Quick Look |
        | Swift | Code |
        | CSV | Table |

        """
        for dark in [false, true] {
            let size = NSRect(x: 0, y: 0, width: 720, height: 420)
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let webView = WKWebView(frame: size, configuration: configuration)
            let window = NSWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            webView.appearance = window.appearance
            window.contentView = webView
            // The page's style as the viewer serves it: the window's colors, then the viewer's own.
            let style = PageStyle.variables(theme: HistoryPage.theme(for: webView)) + FilePage.css
            let html = FilePage.html(for: text, source: URL(fileURLWithPath: "/tmp/notes/README.md"), access: nil,
                                     labels: .current, style: style, language: "en")
            let loading = Loading()
            webView.navigationDelegate = loading
            await withCheckedContinuation { done in
                loading.done = done
                webView.loadHTMLString(html, baseURL: nil)
            }
            withExtendedLifetime(loading) {}
            try await Task.sleep(for: .milliseconds(300))
            let read = """
            const starts = [...document.querySelectorAll('article li')].map((li) => {
              const walker = document.createTreeWalker(li, NodeFilter.SHOW_TEXT); let t;
              while ((t = walker.nextNode())) { const i = t.textContent.search(/\\S/); if (i >= 0) { const r = document.createRange(); r.setStart(t, i); r.setEnd(t, i + 1); return r.getBoundingClientRect().left; } }
              return null; });
            const box = document.querySelector('li.task input').getBoundingClientRect();
            const open = getComputedStyle(document.querySelector('li.task input:not(:checked)'));
            const openBox = document.querySelector('li.task input:not(:checked)').getBoundingClientRect();
            const done = document.querySelector('li.task input:checked'), probe = document.createElement('i');
            probe.style.color = 'var(--accent)'; probe.style.backgroundColor = 'var(--on-accent)'; document.body.append(probe);
            const accent = getComputedStyle(probe), check = getComputedStyle(done, '::after');
            const task = { fill: getComputedStyle(done).backgroundColor === accent.color, mark: check.backgroundColor === accent.backgroundColor, side: check.width };
            probe.remove();
            const td = getComputedStyle(document.querySelector('article td'));
            const th = getComputedStyle(document.querySelector('article th'));
            return { starts, task, box: [box.width, box.height], tdSide: td.borderLeftWidth, thBottom: th.borderBottomWidth, thShadow: th.boxShadow,
                     tdPadding: td.padding, tdFont: td.fontSize + '/' + td.lineHeight,
                     open: [open.borderTopWidth, open.borderTopColor, open.backgroundColor, open.display, open.visibility].join(' '), openBox: [openBox.left, openBox.top, openBox.width] };
            """
            let r = try #require(try await webView.callAsyncJavaScript(read, contentWorld: .page) as? [String: Any])
            let starts = (r["starts"] as? [Any])?.compactMap { $0 as? Double } ?? []
            // Bullet and task items' words start on one edge.
            #expect(starts.count == 3 && Set(starts.map { ($0 * 2).rounded() }).count == 1, "\(starts)")
            // The checkbox is the app's: 14pt square.
            let box = r["box"] as? [Double] ?? []
            #expect(box == [Double(Checkbox.side), Double(Checkbox.side)], "\(box)")
            // Ticked, it wears the space's accent, its check in the accent's own ink.
            let task = r["task"] as? [String: Any] ?? [:]
            #expect(task["fill"] as? Bool == true && task["mark"] as? Bool == true && task["side"] as? String == "\(Int(Checkbox.side))px", "\(task)")
            // Tables as the CSV grid: no cell borders, a rule under the header, the grid's padding and type.
            #expect(r["tdSide"] as? String == "0px", "\(String(describing: r["tdSide"]))")
            #expect((r["thShadow"] as? String)?.contains("inset") == true, "\(String(describing: r["thShadow"]))")
            // An open box has its hairline edge.
            #expect((r["open"] as? String)?.hasPrefix("1px") == true, "\(String(describing: r["open"]))")
            #expect(r["tdPadding"] as? String == "4px 12px", "\(String(describing: r["tdPadding"]))")
            #expect(r["tdFont"] as? String == "13px/20px", "\(String(describing: r["tdFont"]))")
            let picture = try await webView.takeSnapshot(configuration: nil)
            let png = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
            try Self.write(png, "markdown", dark: dark)
        }
    }
}
