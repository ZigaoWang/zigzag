import AppKit
import Testing
@testable import Zigzag

/// Site Controls' This Site rows, the capture card, a switch and the command bar, light and dark, drawn from their
/// layers to build/test-logs/shots and measured; and the downloads panel, toasts and built-in pages moving on
/// Motion's roles.
@MainActor @Suite(.serialized)
struct PanelMotionShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    /// The view at 2x on a plain backdrop, saved as `motion-<name>.png`.
    @discardableResult
    private static func render(_ view: NSView, _ name: String, dark: Bool) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        let cached = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: cached)
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let full = NSRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2)
        NSColor(white: dark ? 0.16 : 0.9, alpha: 1).setFill()
        full.fill()
        cached.draw(in: full, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent("motion-\(name)-\(dark ? "dark" : "light").png"))
        return rep
    }

    /// A pixel's color at a point of the view (top-left origin, points).
    private static func pixel(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> NSColor {
        rep.colorAt(x: Int(x * 2), y: Int(y * 2))?.usingColorSpace(.deviceRGB) ?? .clear
    }

    private static func luminance(_ c: NSColor) -> CGFloat {
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    private static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// The first column from `x` on, in the rows `band` (points), whose ink stands apart from the column at `x`.
    private static func ink(_ rep: NSBitmapImageRep, from x: CGFloat, band: ClosedRange<CGFloat>, to end: CGFloat) -> CGFloat? {
        var px = Int(x * 2)
        while CGFloat(px) / 2 < end {
            for py in Int(band.lowerBound * 2)...Int(band.upperBound * 2) {
                guard let back = rep.colorAt(x: Int(x * 2), y: py)?.usingColorSpace(.deviceRGB),
                      let here = rep.colorAt(x: px, y: py)?.usingColorSpace(.deviceRGB) else { continue }
                if abs(luminance(here) - luminance(back)) > 0.2 { return CGFloat(px) / 2 }
            }
            px += 1
        }
        return nil
    }

    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private static func host(_ size: NSSize, dark: Bool) -> (NSWindow, NSView) {
        let content = FlippedHost(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = content
        return (window, content)
    }

    private static func pump(_ seconds: TimeInterval = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    // MARK: - Site Controls

    /// This Site's switches are one line, at the link rows' pitch; Dark page's quiet dropdown ends where the switches
    /// do and says Automatic; Get Extensions sits under its own Extensions heading.
    @Test func thisSiteRows() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "GitHub", spaceID: space)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://github.com/")))
        for dark in [false, true] {
            let (window, content) = Self.host(NSSize(width: 420, height: 760), dark: dark)
            defer { window.close() }
            let panel = try #require(SitePanel.forTesting(tab: tab, controller: controller))
            defer { panel.close() }
            content.addSubview(panel)
            panel.frame.origin = NSPoint(x: 40, y: 20)
            panel.layoutSubtreeIfNeeded()
            Self.pump()
            try Self.render(panel, "sitepanel", dark: dark)

            let rows = Self.all(panel).compactMap { $0 as? PanelRow }
            let switches = rows.filter { $0.debugControl is Toggle }
            #expect(!switches.isEmpty)
            for row in switches where (row.debugControl as? Toggle)?.isEnabled == true {
                #expect(row.debugNote == nil, "a switch's row says \(row.debugNote ?? "")")
                #expect(abs(row.frame.height - PanelRow.height) < 0.5)
            }
            let right = try #require(switches.first.map { $0.debugControl.convert($0.debugControl.bounds, to: panel).maxX })
            let darkRow = try #require(rows.first { $0.debugControl is DropdownButton })
            let dropdown = try #require(darkRow.debugControl as? DropdownButton)
            #expect(dropdown.look == .quiet)
            #expect(dropdown.accessibilityValue() as? String == SitePanel.title(of: .automatic))
            // Its chevron's box ends on the switches' right edge.
            let chevronEnd = dropdown.convert(dropdown.bounds, to: panel).maxX - DropdownButton.textInset
            #expect(abs(chevronEnd - right) < 0.5, "chevron \(chevronEnd) switch \(right)")
            // Get Extensions under a heading of its own, a section gap below the rows above.
            let section = try #require(Self.all(panel).compactMap { $0 as? SiteExtensionsSection }.first)
            #expect(section.items.isEmpty && section.hasHeading)
        }
    }

    // MARK: - Capture card

    private static func pagePicture(_ size: NSSize) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(calibratedRed: 0.15, green: 0.2, blue: 0.3, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: rect.height * 0.08).fill()
            NSColor(white: 0.85, alpha: 1).setFill()
            for i in 0..<30 { NSRect(x: rect.width * 0.08, y: rect.height * (0.12 + Double(i) * 0.03), width: rect.width * 0.84, height: rect.height * 0.01).fill() }
            return true
        }
    }

    /// At rest only the picture shows and its buttons take no clicks; under the pointer the controls fade in, the ×
    /// and Share white on dark discs inside its top corners in light and dark alike.
    @Test func captureCardControlsUnderThePointer() throws {
        for dark in [false, true] {
            let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
            let size = card.fittingSize
            let (window, content) = Self.host(NSSize(width: size.width + 48, height: size.height + 48), dark: dark)
            defer { window.close() }
            card.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            content.addSubview(card)
            card.layoutSubtreeIfNeeded()
            let close = card.debugCorners[0]
            let middle = card.convert(NSPoint(x: close.frame.midX, y: close.frame.midY), to: content)
            // A press on a hidden button goes to the picture beneath, to drag it.
            #expect(card.hitTest(middle).map { $0 is CaptureThumbnail } == true)
            card.debugHover()
            #expect(card.hitTest(middle).map { $0 is PictureButton } == true)
            let rep = try Self.render(card, "capture-card-hover", dark: dark)
            for button in card.debugCorners {
                let f = button.convert(button.bounds, to: card)
                #expect(card.bounds.insetBy(dx: Tokens.Space.x2 - 0.01, dy: Tokens.Space.x2 - 0.01).contains(f), "\(f)")
                let disc = Self.pixel(rep, f.minX + 4, f.midY)
                #expect(Self.luminance(disc) < 0.2, "disc \(disc)")
            }
            card.showControls(false, animated: false)
            #expect(card.hitTest(middle).map { $0 is CaptureThumbnail } == true)
        }
    }

    /// It comes and goes as the other floating cards do: grown out of its bottom-right corner, not slid in from the
    /// window's edge.
    @Test func captureCardAppearsLikeTheOtherCards() throws {
        let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
        let size = card.fittingSize
        let (window, content) = Self.host(NSSize(width: size.width + 48, height: size.height + 48), dark: false)
        defer { window.close() }
        card.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
        content.addSubview(card)
        card.debugAppear()
        #expect(card.growsFrom == CGPoint(x: 1, y: 1))
        #expect(card.slidesFromSide == nil && card.attachedEdge == nil && !card.slidesFromTop)
        #expect(card.alphaValue == 1)
    }

    /// Dragging the picture out never puts the card away: dropped or not, it stays, undimmed.
    @Test func captureCardStaysAfterADrop() throws {
        let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
        for dropped in [true, false] {
            card.debugDragEnded(dropped: dropped)
            #expect(!card.debugClosed, "dropped \(dropped)")
            #expect(card.debugPictureAlpha == 1)
        }
    }

    /// Only a rightward swipe can put it away: moved left, however fast, it goes back.
    @Test func captureCardSwipedLeftStays() throws {
        let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
        let size = card.fittingSize
        let (window, content) = Self.host(NSSize(width: size.width + 48, height: size.height + 48), dark: false)
        defer { window.close() }
        card.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
        content.addSubview(card)
        for (dx, speed) in [(CGFloat(-80), CGFloat(3000)), (-200, -3000), (-10, 900)] {
            card.debugSwipe(dx)
            card.debugEndSwipe(dx, speed: speed)
            #expect(!card.debugClosed, "\(dx) at \(speed)")
        }
        #expect(!CaptureGeometry.startsSwipe(dx: -30, dy: 0) && !CaptureGeometry.startsSwipe(dx: -6, dy: 2))
        #expect(!CaptureGeometry.startsSwipe(dx: 0, dy: -30) && !CaptureGeometry.startsSwipe(dx: 3, dy: 30))
        #expect(!CaptureGeometry.swipeDismisses(distance: -100, speed: 5000))
    }

    /// A tall capture is the picture's tallest, cut cleanly: its last row is the page's own, no fade.
    @Test func captureCardFullPageCutsCleanly() throws {
        for dark in [false, true] {
            let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 6000)), data: Data(), name: "Capture.png", note: nil)
            let size = card.fittingSize
            let (window, content) = Self.host(NSSize(width: size.width + 48, height: size.height + 48), dark: dark)
            defer { window.close() }
            card.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            content.addSubview(card)
            card.layoutSubtreeIfNeeded()
            let rep = try Self.render(card, "capture-card-full-page", dark: dark)
            #expect(card.bounds.height == Tokens.Metric.capturePreviewMaxImage)
            let p = card.bounds
            let foot = Self.pixel(rep, p.minX + 16, p.maxY - 2)
            let middle = Self.pixel(rep, p.minX + 16, p.height * 0.5)
            #expect(Self.contrast(foot, middle) < 1.02, "foot \(foot) middle \(middle)")
        }
    }

    // MARK: - Switch

    /// Off, in light, the track stands apart from the panel it sits on.
    @Test func offSwitchReadsInLight() throws {
        let (window, content) = Self.host(NSSize(width: 120, height: 60), dark: false)
        defer { window.close() }
        let panel = FloatingPanelView(frame: NSRect(x: 10, y: 10, width: 100, height: 40))
        content.addSubview(panel)
        let toggle = Toggle(isOn: false)
        panel.addSubview(toggle)
        toggle.frame = NSRect(origin: NSPoint(x: 20, y: 10), size: toggle.intrinsicContentSize)
        panel.layoutSubtreeIfNeeded()
        let rep = try Self.render(panel, "switch-off", dark: false)
        let f = toggle.frame
        // The track beside the knob, and the panel beside the switch.
        let track = Self.pixel(rep, f.maxX - 3, f.midY)
        let ground = Self.pixel(rep, f.maxX + 8, f.midY)
        #expect(Self.contrast(track, ground) >= 1.25, "track \(track) panel \(ground)")
    }

    // MARK: - Command bar

    /// What you type starts on the result titles' first letter.
    @Test func commandBarTextLinesUpWithTitles() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.layoutSubtreeIfNeeded()
            controller.listNewTab()
            controller.commandBar.debugType("settings")
            Self.pump(0.6)
            let panel = controller.commandBar.panelView
            panel.layoutSubtreeIfNeeded()
            let rep = try Self.render(panel, "command-bar", dark: dark)
            let views = Self.all(panel)
            let field = try #require(views.compactMap { $0 as? PlainTextField }.first)
            let row = try #require(views.compactMap { $0 as? CommandRowView }.first)
            let fieldBox = field.convert(field.bounds, to: panel), rowBox = row.convert(row.bounds, to: panel)
            let start = rowBox.minX + CommandRowView.titleX - 6
            let typed = try #require(Self.ink(rep, from: start, band: (fieldBox.minY + 4)...(fieldBox.maxY - 4), to: start + 40))
            let title = try #require(Self.ink(rep, from: start, band: (rowBox.minY + 8)...(rowBox.maxY - 8), to: start + 40))
            #expect(abs(typed - title) <= 1, "typed \(typed) title \(title)")
            controller.commandBar.dismiss()
        }
    }

    // MARK: - Motion

    /// A download arriving while the panel is open keeps the rows already there, and the panel grows over its button
    /// on the render server rather than in one frame; a gone one's row fades out before it leaves.
    @Test func downloadsPanelRowsFollowTheirDownloads() throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        // Only these two: downloads other suites left would fill the room the panel has to grow.
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        let first = DownloadItem(filename: "first.zip", sourceURL: nil, isPrivate: false)
        let second = DownloadItem(filename: "second.zip", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugAdd(first)
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close() }
        panel.layoutSubtreeIfNeeded()
        let firstRow = try #require(panel.debugRows.first { $0.item === first })
        let was = panel.frame
        DownloadManager.shared.debugAdd(second)
        #expect(panel.debugRows.first?.item === second)
        #expect(panel.debugRows.contains { $0 === firstRow })
        // Taller, its bottom still over the button.
        #expect(panel.frame.height > was.height && abs(panel.frame.maxY - was.maxY) < 0.5)
        let body = try #require(panel.subviews.first { $0 is ColorView })
        #expect(body.layer?.animation(forKey: "glideSize") != nil)
        DownloadManager.shared.remove(first)
        #expect(!panel.debugRows.contains { $0 === firstRow })
        #expect(firstRow.superview != nil && firstRow.layer?.animation(forKey: "presence.opacity") != nil)
    }

    /// Another message over a toast still up cross-fades in as the toast takes its width; a new number in the same
    /// message changes in place.
    @Test func aReplacedToastCrossFades() throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        let (window, content) = Self.host(NSSize(width: 800, height: 400), dark: false)
        defer { window.close() }
        let area = content.bounds
        Toast.show("Zoom 90%", over: content, area: area)
        let toast = try #require(content.subviews.compactMap { $0 as? ToastView }.first)
        Tokens.Motion.settle(toast)
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        #expect(toast.label.layer != nil)
        toast.label.layer?.removeAllAnimations()
        Toast.show("Zoom 80%", over: content, area: area)
        // Core Animation keeps a transition under its own key.
        #expect(toast.label.layer?.animation(forKey: kCATransition) == nil)
        Toast.show("Link Copied", symbol: "link", over: content, area: area)
        #expect(content.subviews.compactMap { $0 as? ToastView }.count == 1)
        #expect(toast.label.stringValue == "Link Copied" && !toast.dismissing)
        #expect(toast.label.layer?.animation(forKey: kCATransition) != nil)
        toast.removeFromSuperview()
    }

    /// The built-in pages run on Motion's clocks, and Zigzag's own Reduce motion reaches them.
    @Test func builtInPagesFollowReduceMotion() {
        Tokens.Motion.debugReduceMotion = false
        let theme = Brand.Theme.for(NSView())
        let moving = PageStyle.css(theme: theme)
        #expect(moving.contains("--motion-state: \(Int(Tokens.Motion.state * 1000))ms"))
        #expect(!moving.contains(".15s") && !moving.contains(".18s"))
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let still = PageStyle.css(theme: theme)
        // The reduce rules stand outside the media query too.
        #expect(still.components(separatedBy: "--motion-move: 0ms").count == 3)
    }
}

private final class FlippedHost: NSView {
    override var isFlipped: Bool { true }
}
