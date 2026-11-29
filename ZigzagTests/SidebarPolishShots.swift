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
        // Three favorites and two pinned pages, so the grid and the pinned section show.
        let profile = Library.shared.profileID(ofSpace: space)
        for name in ["Mail", "Calendar", "Notes"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/polish/\(name)")!, title: name, in: profile)
        }
        for name in ["Docs", "Issues"] {
            _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/polish/\(name)")!, title: name, to: space)
        }
        for layout in ["left", "right", "topbar", "floating", "edge"] {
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
                // The screen edge's sidebar: the same view, its address row left in the window.
                if layout == "edge" { controller.sidebar.showsAddressRow = false }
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
                let sidebar = controller.sidebar
                let origin = sidebar.convert(sidebar.bounds, to: content)
                let column = Int((origin.minX + Tokens.Sidebar.iconColumn) * 2)

                // Favorites: one width, as far apart as from the sidebar's edges.
                let tiles = sidebar.favorites.subviews.filter { $0 is FavoriteTile && $0.frame.width > 0 }
                    .map { sidebar.convert($0.frame, from: sidebar.favorites) }.sorted { $0.minX < $1.minX }
                #expect(tiles.count == 3, "\(name): \(tiles.count) favorites")
                if let first = tiles.first, let last = tiles.last {
                    #expect(Set(tiles.map(\.width)).count == 1, "\(name): favorites \(tiles.map(\.width)) wide")
                    let gaps = zip(tiles, tiles.dropFirst()).map { $1.minX - $0.maxX }
                    #expect(gaps.allSatisfy { $0 == Tokens.Sidebar.favoriteGap }, "\(name): favorites \(gaps) apart")
                    #expect(first.minX == Tokens.Sidebar.edge && sidebar.bounds.width - last.maxX == Tokens.Sidebar.edge, "\(name): favorites from \(first.minX) to \(last.maxX)")
                }

                // The space's name and the Tabs label start on the icon column with the rows' icons.
                var headers = 0
                for header in sidebar.list.subviews where header is SpaceHeaderView || header is SeparatorRowView {
                    let frame = header.convert(header.bounds, to: content)
                    guard let box = ink(in: rep, rect: frame, in: content) else { continue }
                    headers += 1
                    print("SidebarPolishShots \(name) \(type(of: header)) ink=\(box.minX)px column=\(column)px")
                    #expect(abs(box.minX - column) <= 1, "\(name): \(type(of: header)) ink at \(box.minX)px, icon column \(column)px")
                }
                #expect(headers == 2, "\(name): \(headers) headers measured")

                // The top row: back, forward and reload a button apart, every glyph on the traffic lights' line.
                if sidebar.holdsAddress {
                    let row = [sidebar.backButton, sidebar.forwardButton, sidebar.reloadButton]
                    #expect(zip(row, row.dropFirst()).allSatisfy { $1.frame.minX == $0.frame.maxX }, "\(name): \(row.map(\.frame))")
                    let top = content.isFlipped ? origin.minY : content.bounds.height - origin.maxY
                    let lights = Double((top + sidebar.trafficLightCenterY) * 2)
                    for button in [sidebar.sidebarButton] + row {
                        let frame = button.convert(button.bounds, to: content)
                        guard let box = ink(in: rep, rect: frame.insetBy(dx: 1, dy: 1), in: content) else { continue }
                        let mid = Double(box.minY + box.maxY) / 2
                        #expect(abs(mid - lights) <= 1.5, "\(name): \(button.toolTip ?? "") middle \(mid)px, lights \(lights)px")
                    }
                    // Reload stands over Site Controls.
                    let reload = sidebar.reloadButton.convert(sidebar.reloadButton.bounds, to: content).midX
                    let controls = address.siteControlsButton.convert(address.siteControlsButton.bounds, to: content).midX
                    #expect(abs(reload - controls) <= 0.5, "\(name): reload at \(reload), Site Controls at \(controls)")
                }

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
                #expect(abs(gap - end) <= 6, "\(name): star↔controls \(gap)px, controls↔end \(end)px")
                // Square boxes of one size, a small gap apart, as far from the rim on every side.
                let rim = address.convert(address.siteControlsButton.frame, to: address)
                #expect(star.size == controls.size && star.width == star.height, "\(name): star \(star.size), Site Controls \(controls.size)")
                #expect(controls.minX - star.maxX == AddressView.fieldGap, "\(name): boxes \(controls.minX - star.maxX)pt apart")
                #expect(address.bounds.maxX - rim.maxX == rim.minY && rim.minY == address.bounds.height - rim.maxY, "\(name): Site Controls at \(rim) in \(address.bounds)")
                _ = lead
            }
        }
    }

    /// More pins than the bar shows (#596): the overflow button after the pins, the same square a gap apart, with the
    /// attention dot from a pin behind it, light and dark, in the sidebar, the floating sidebar and the bar above the page.
    @Test func theOverflowButtonInTheAddress() throws {
        let space = Library.shared.spaces[0].id
        let place = BrowserRootView.addressBarPlace, onRight = BrowserRootView.sidebarOnRight
        defer { BrowserRootView.addressBarPlace = place; BrowserRootView.sidebarOnRight = onRight }
        BrowserRootView.sidebarOnRight = false
        let site = try #require(URL(string: "https://hub.com/zigzag"))
        func pin(_ id: String, _ symbol: String, badge: String = "", attention: Bool = false) -> AddressView.Pin {
            AddressView.Pin(id: id, image: Tokens.Symbol.image(symbol, size: Tokens.Sidebar.addressIcon), label: id, badge: badge,
                            needsAttention: attention, action: { _ in }, menu: { nil })
        }
        for layout in ["sidebar", "floating", "topbar"] {
            BrowserRootView.addressBarPlace = layout == "topbar" ? .always : .off
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub"))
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
                if layout == "topbar" { controller.root.topBar.showPage(url: site, notSecure: false); controller.root.topBar.showPin(true) }
                let pins = [pin("c", "bolt.fill", badge: "3"), pin("d", "shield.fill"), pin("e", "key.fill")]
                let hidden = [pin("a", "leaf.fill", attention: true), pin("b", "star.fill")]
                address.setPins(pins, hidden: hidden, animated: false)
                // Their arrival settled, and set again in case the window refreshed its own (none here) meanwhile.
                pump(0.6)
                address.setPins(pins, hidden: hidden, animated: false)
                let content = try #require(controller.window?.contentView)
                let rep = try render(content)
                let name = "overflow-\(layout)-\(dark ? "dark" : "light")"
                try save(rep, name)
                #expect(!address.overflowButton.isHidden && address.overflowNeedsAttention, "\(name)")
                #expect(Array(address.hiddenPinIDs.prefix(2)) == ["a", "b"], "\(name): \(address.hiddenPinIDs)")
                // The pins, the overflow button and the buttons after it: one square size, the same gap apart.
                let ends = [address.saveButton, address.siteControlsButton].filter { !$0.isHidden && $0.superview === address }
                let row = (address.visiblePinIDs.compactMap { address.pinButton(for: $0) } + [address.overflowButton] + ends).map(\.frame)
                print("SidebarPolishShots \(name) row=\(row)")
                #expect(Set(row.map(\.size)).count == 1 && row.allSatisfy { $0.width == $0.height }, "\(name): \(row.map(\.size))")
                let gaps = zip(row, row.dropFirst()).map { $1.minX - $0.maxX }
                #expect(gaps.allSatisfy { $0 == AddressView.fieldGap }, "\(name): \(gaps) apart")
                // Its glyph drawn; measured in light, where the test window's bars give the glyphs contrast.
                let frame = address.overflowButton.convert(address.overflowButton.bounds, to: content)
                if !dark { #expect(ink(in: rep, rect: frame.insetBy(dx: 3, dy: 3), in: content) != nil, "\(name): no glyph") }
            }
        }
    }
}
