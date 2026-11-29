import AppKit
import Testing
@testable import Zigzag

/// Pictures of the sidebar and the bar above the page, light and dark, left and right, for review, and the address
/// field's geometry measured from them. Drawn from the window's layers, never captured; written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct SidebarPolishShots {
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

    private func save(_ rep: NSBitmapImageRep, _ name: String) throws {
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("sidebar-\(name).png"))
    }

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// Ink of a symbol button's glyph in the rendered window, in 2x pixels: columns and rows that differ from the
    /// button's own corner pixel.
    private func ink(in rep: NSBitmapImageRep, rect: NSRect, in content: NSView) -> (minX: Int, maxX: Int, minY: Int, maxY: Int)? {
        let top = content.isFlipped ? rect.minY : content.bounds.height - rect.maxY
        let x0 = Int(rect.minX * 2), x1 = Int(rect.maxX * 2), y0 = Int(top * 2), y1 = Int((top + rect.height) * 2)
        guard let ground = rep.colorAt(x: x0 + 1, y: y0 + 1)?.usingColorSpace(.deviceRGB) else { return nil }
        var box: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
        for y in y0..<y1 { for x in x0..<x1 {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            let d = abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent) + abs(c.blueComponent - ground.blueComponent)
            guard d > 0.25 else { continue }
            if let b = box { box = (min(b.minX, x), max(b.maxX, x), min(b.minY, y), max(b.maxY, y)) } else { box = (x, x, y, y) }
        } }
        return box
    }

    private func window(dark: Bool, manager: TabManager) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        controller.root.layoutSubtreeIfNeeded()
        return controller
    }

    @Test func shotsAndAddressGeometry() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let place = BrowserRootView.addressBarPlace, onRight = BrowserRootView.sidebarOnRight
        defer { BrowserRootView.addressBarPlace = place; BrowserRootView.sidebarOnRight = onRight }
        // No descenders, so the host's ink runs from its ascenders to its baseline.
        let site = try #require(URL(string: "https://hub.com/zigzag"))
        for layout in ["left", "right", "topbar", "floating"] {
            BrowserRootView.sidebarOnRight = layout == "right"
            BrowserRootView.addressBarPlace = layout == "topbar" ? .always : .off
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Hacker News")
                _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "A page with a long title that runs past the row's end")
                manager.select(first)
                let controller = window(dark: dark, manager: manager)
                defer { controller.window?.close() }
                if layout == "floating" {
                    controller.toggleBrowserSidebar(nil)
                    controller.root.holdReveal = true
                    controller.root.reveal(true)
                }
                pump(0.6)
                let address = controller.sidebar.address
                address.show(url: site, notSecure: false)
                address.setSaved(false, canSave: true)
                let bar = controller.root.topBar
                if layout == "topbar" { bar.showPage(url: site, notSecure: false); bar.showPin(true) }
                if let hovered = manager.currentTabs.dropFirst().first { (controller.sidebar.list.row(for: hovered) as? InteractiveView)?.isHovered = true }
                pump(0.6)
                let content = try #require(controller.window?.contentView)
                let rep = try render(content)
                let name = "\(layout)-\(dark ? "dark" : "light")"
                try save(rep, name)

                if layout == "topbar", let pin = bar.pin {
                    print("SidebarPolishShots \(name) pill=\(bar.pill.frame) star=\(pin.frame) controls=\(address.siteControlsButton.convert(address.siteControlsButton.bounds, to: bar))")
                    // The star at the pill's end, where its own Site Controls would be.
                    #expect(pin.frame.maxX > bar.pill.bounds.width - PaneAddressView.buttonSide, "\(name): star at \(pin.frame) in a pill \(bar.pill.frame.width) wide")
                }
                // The address's star and Site Controls, measured in the picture.
                guard !address.isHidden, address.window != nil, layout != "topbar" else { continue }
                let field = address.convert(address.bounds, to: content)
                let star = address.saveButton.convert(address.saveButton.bounds, to: content)
                let controls = address.siteControlsButton.convert(address.siteControlsButton.bounds, to: content)
                let label = address.convert(address.labelFrame, to: content)
                let starInk = try #require(ink(in: rep, rect: star.insetBy(dx: 1, dy: 1), in: content))
                let controlsInk = try #require(ink(in: rep, rect: controls.insetBy(dx: 1, dy: 1), in: content))
                let textInk = try #require(ink(in: rep, rect: label.intersection(field.insetBy(dx: 2, dy: 2)), in: content))
                let fieldLeft = Int(field.minX * 2), fieldRight = Int(field.maxX * 2)
                let starW = starInk.maxX - starInk.minX, controlsW = controlsInk.maxX - controlsInk.minX
                let gap = controlsInk.minX - starInk.maxX - 1, end = fieldRight - controlsInk.maxX - 1
                let lead = textInk.minX - fieldLeft
                let iconMid = Double(controlsInk.minY + controlsInk.maxY) / 2
                print("SidebarPolishShots \(name) starInk=\(starInk) controlsInk=\(controlsInk) textInk=\(textInk) gap=\(gap) end=\(end) lead=\(lead) iconMid=\(iconMid)")
                let textMid = Double(textInk.minY + textInk.maxY) / 2
                // Glyphs on the host's center line.
                #expect(abs(iconMid - textMid) <= 1.5, "\(name): icons' middle \(iconMid)px, host's \(textMid)px")
                // Both glyphs as wide, within a pixel: the star reads as big as Site Controls.
                #expect(abs(starW - controlsW) <= 2, "\(name): star \(starW)px wide, Site Controls \(controlsW)px")
                // Star to Site Controls as far as Site Controls to the field's end, and the text's inset the same.
                #expect(abs(gap - end) <= 2, "\(name): star↔controls \(gap)px, controls↔end \(end)px")
                #expect(abs(lead - end) <= 2, "\(name): text inset \(lead)px, icon inset \(end)px")
            }
        }
    }
}
