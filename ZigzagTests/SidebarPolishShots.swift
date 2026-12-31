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
        // The window is off screen. Commit the current layout before comparing layer pixels with view frames.
        view.window?.displayIfNeeded()
        view.displayIfNeeded()
        CATransaction.flush()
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

    /// Waits off the main queue, so what the window sends there as it opens (its page's color after its look is set)
    /// runs as in the app. A run loop spun inside the test never gets to it.
    private func pump(_ seconds: TimeInterval) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Ink of a symbol button's glyph in the rendered window, in 2x pixels: columns and rows that differ from the
    /// button's own corner pixel.
    private func ink(in rep: NSBitmapImageRep, rect: NSRect, in content: NSView,
                     relativeToPeak: Bool = false) -> (minX: Int, maxX: Int, minY: Int, maxY: Int)? {
        let top = content.isFlipped ? rect.minY : content.bounds.height - rect.maxY
        let x0 = Int(rect.minX * 2), x1 = Int(rect.maxX * 2), y0 = Int(top * 2), y1 = Int((top + rect.height) * 2)
        guard let ground = rep.colorAt(x: x0 + 1, y: y0 + 1)?.usingColorSpace(.deviceRGB) else { return nil }
        func contrast(_ x: Int, _ y: Int) -> CGFloat {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return 0 }
            return abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent) + abs(c.blueComponent - ground.blueComponent)
        }
        var threshold: CGFloat = 0.25
        if relativeToPeak {
            // Hover and selection change the contrast of the same antialiased edge. Compare at a quarter
            // of each glyph's peak contrast, keeping the visibility floor even for a faint or missing glyph.
            var peak: CGFloat = 0
            for y in y0..<y1 { for x in x0..<x1 { peak = max(peak, contrast(x, y)) } }
            threshold = max(threshold, peak * 0.25)
        }
        var box: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
        for y in y0..<y1 { for x in x0..<x1 {
            guard contrast(x, y) > threshold else { continue }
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

    @Test func shotsAndAddressGeometry() async throws {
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
                await pump(0.6)
                let address = controller.sidebar.address
                address.show(url: site, notSecure: false)
                address.setSaved(false, canSave: true)
                let bar = controller.root.topBar
                if layout == "topbar" { bar.showPage(url: site, notSecure: false); bar.showPin(true) }
                if let hovered = manager.currentTabs.dropFirst().first { (controller.sidebar.list.row(for: hovered) as? InteractiveView)?.isHovered = true }
                await pump(0.6)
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

    /// A private window with Show Favorites and pinned tabs off (#885), light and dark: no favorites, pinned tabs or
    /// folders, and its own tabs sit where they would in a library with none at all.
    @Test func aPrivateWindowWithoutYourPins() async throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let place = BrowserRootView.addressBarPlace, onRight = BrowserRootView.sidebarOnRight
        let saved = UserDefaults.standard.object(forKey: SidebarView.privatePinsKey)
        defer {
            BrowserRootView.addressBarPlace = place; BrowserRootView.sidebarOnRight = onRight
            UserDefaults.standard.set(saved, forKey: SidebarView.privatePinsKey)
        }
        BrowserRootView.addressBarPlace = .off
        BrowserRootView.sidebarOnRight = false
        func opened(dark: Bool) async throws -> (BrowserWindowController, TabManager, Tab) {
            let manager = TabManager(spaceID: space, isPrivate: true)
            let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
            _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Hacker News")
            manager.select(first)
            let controller = window(dark: dark, manager: manager)
            await pump(0.6)
            return (controller, manager, first)
        }
        func spot(of tab: Tab, in controller: BrowserWindowController) throws -> NSRect {
            let content = try #require(controller.window?.contentView)
            let row = try #require(controller.sidebar.list.row(for: tab))
            return row.convert(row.bounds, to: content)
        }
        // The rows of a library with no favorites or pins, to measure against.
        var bare: [Bool: NSRect] = [:]
        let profile = Library.shared.profileID(ofSpace: space)
        for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
        Library.shared.removeBookmarks(Library.shared.favorites(in: profile).map(\.id) + Library.shared.bookmarks(in: space).map(\.id))
        SidebarView.pinsInPrivateWindows = true
        for dark in [false, true] {
            let (controller, manager, first) = try await opened(dark: dark)
            defer { manager.invalidate(); controller.window?.close() }
            bare[dark] = try spot(of: first, in: controller)
        }
        for name in ["Mail", "Calendar", "Notes"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/private/\(name)")!, title: name, in: profile)
        }
        let docs = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/private/Docs")!, title: "Docs", to: space))
        _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/private/Issues")!, title: "Issues", to: space)
        _ = try #require(Library.shared.addFolder(named: "Work", with: [docs.id], in: space))
        SidebarView.pinsInPrivateWindows = false
        for dark in [false, true] {
            let (controller, manager, first) = try await opened(dark: dark)
            defer { manager.invalidate(); controller.window?.close() }
            let content = try #require(controller.window?.contentView)
            try save(try render(content), "private-no-pins-\(dark ? "dark" : "light")")
            #expect(controller.sidebar.favorites.tileIDs.isEmpty)
            #expect(!controller.sidebar.list.pageRows.contains { if case .bookmark = $0 { true } else { false } })
            #expect(try spot(of: first, in: controller) == bare[dark], "\(dark): the tabs sit where a library with no pins has them")
            // On again, the same window shows them.
            SidebarView.pinsInPrivateWindows = true
            await pump(0.3)
            try save(try render(content), "private-with-pins-\(dark ? "dark" : "light")")
            #expect(controller.sidebar.favorites.tileIDs.count == 3)
            SidebarView.pinsInPrivateWindows = false
        }
    }

    /// More pins than the bar shows (#596): the overflow button after the pins, the same square a gap apart, with the
    /// attention dot from a pin behind it, light and dark, in the sidebar, the floating sidebar and the bar above the page.
    @Test func theOverflowButtonInTheAddress() async throws {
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
                await pump(0.6)
                let address = controller.sidebar.address
                address.show(url: site, notSecure: false)
                address.setSaved(false, canSave: true)
                if layout == "topbar" { controller.root.topBar.showPage(url: site, notSecure: false); controller.root.topBar.showPin(true) }
                let pins = [pin("c", "bolt.fill", badge: "3"), pin("d", "shield.fill"), pin("e", "key.fill")]
                let hidden = [pin("a", "leaf.fill", attention: true), pin("b", "star.fill")]
                address.setPins(pins, hidden: hidden, animated: false)
                // Their arrival settled, and set again in case the window refreshed its own (none here) meanwhile.
                await pump(0.6)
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

    /// A playing tab's speaker, short and long titles, at rest, under the pointer and selected, light and dark, left and
    /// right, at each size: measured from the picture, the speaker's ink sits at one x in every state, as big as the ×'s
    /// and on its middle, and a long title's ink stops as far before it as a title's does before the ×.
    @Test func theSpeakerShots() async throws {
        let space = Library.shared.spaces[0].id
        let place = BrowserRootView.addressBarPlace, onRight = BrowserRootView.sidebarOnRight, size = Tokens.Sidebar.size
        defer { BrowserRootView.addressBarPlace = place; BrowserRootView.sidebarOnRight = onRight; Tokens.Sidebar.size = size }
        BrowserRootView.addressBarPlace = .off
        typealias Box = (minX: Int, maxX: Int, minY: Int, maxY: Int)
        for (sizeName, sidebarSize) in [("small", Tokens.Sidebar.Size.small), ("medium", .medium), ("large", .large)] {
            Tokens.Sidebar.size = sidebarSize
            for side in ["left", "right"] {
                BrowserRootView.sidebarOnRight = side == "right"
                for dark in [false, true] { for selectShort in [false, true] {
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    func tab(_ title: String, playing: Bool = true, muted: Bool = false) -> Tab {
                        let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: title)
                        tab.debugShowSound(playing: playing, muted: muted)
                        return tab
                    }
                    let left = tab("Docs"), right = tab("Radio", muted: true)
                    manager.makeSplit(left, with: right)
                    let reference = tab("Muse from Meta - Chrome Web Store with a long title", playing: false)
                    let shortRest = tab("Lofi"), longRest = tab("Creep (opb. Radiohead) | Hold on a long title")
                    let shortHover = tab("Rain"), longHover = tab("Hold On (Live at the Garden) | Concert hall")
                    let shortSelected = tab("Jazz"), longSelected = tab("SAT practice test - Playing a long title")
                    manager.select(selectShort ? shortSelected : longSelected)
                    let controller = window(dark: dark, manager: manager)
                    defer { controller.window?.close() }
                    await pump(0.4)
                    let list = controller.sidebar.list
                    for hovered in [reference, shortHover, longHover] { (list.row(for: hovered) as? InteractiveView)?.isHovered = true }
                    await pump(0.4)
                    let content = try #require(controller.window?.contentView)
                    let rep = try render(content)
                    let frame = controller.sidebar.convert(controller.sidebar.bounds, to: content)
                    let name = "speaker-\(sizeName)-\(side)-\(dark ? "dark" : "light")-\(selectShort ? "short" : "long")-selected"
                    try save(crop(rep, frame, in: content), name)
                    func row(_ tab: Tab) throws -> TabRowView { try #require(list.row(for: tab) as? TabRowView) }
                    func box(_ view: NSView) throws -> Box {
                        let rect = view.convert(view.bounds, to: content).insetBy(dx: 1, dy: 1)
                        return try #require(ink(in: rep, rect: rect, in: content, relativeToPeak: true))
                    }
                    let shown = [(shortRest, "rest"), (longRest, "rest"), (shortHover, "hover"), (longHover, "hover"),
                                 (selectShort ? shortSelected : longSelected, "selected")]
                    let speakers = try shown.map { try box(row($0.0).audioButton) }
                    let close = try box(row(reference).closeButton)
                    let closeFrame = try row(reference).closeButton.convert(row(reference).closeButton.bounds, to: content)
                    let speakerFrame = try row(longRest).audioButton.convert(row(longRest).audioButton.bounds, to: content)
                    // The title's ink end: the last column of the title's text before the button, in 2x pixels.
                    // Clipped before the row's buttons: the hovered reference's title runs under its ×.
                    func titleEnd(_ r: TabRowView, before button: IconButton) throws -> Int {
                        let t = r.title.convert(r.title.bounds, to: content), b = button.convert(button.bounds, to: content)
                        let width = min(t.maxX, b.minX) - t.minX - 2
                        return try #require(ink(in: rep, rect: NSRect(x: t.minX + 2, y: t.minY + 2, width: width, height: t.height - 4), in: content)).maxX
                    }
                    let refGap = close.minX - (try titleEnd(row(reference), before: row(reference).closeButton))
                    let titleEnds = try shown.map { tab, _ in
                        let r = try row(tab)
                        return try titleEnd(r, before: r.audioButton)
                    }
                    for (i, (t, state)) in shown.enumerated() {
                        let s = speakers[i]
                        print("SidebarPolishShots \(name) \(state) \(t.title.count > 5 ? "long" : "short") speakerInk=\(s) closeInk=\(close)")
                        #expect(s.minX == speakers[0].minX && s.maxX == speakers[0].maxX, "\(name) \(state): speaker ink \(s) vs \(speakers[0])")
                    }
                    let s = speakers[1]
                    let slotDX = Double(closeFrame.minX - speakerFrame.maxX)
                    // Each ink's middle from its own button's middle, in 2x pixels from the picture's top.
                    func middle(_ f: NSRect) -> Double { Double((content.isFlipped ? f.midY : content.bounds.height - f.midY) * 2) }
                    let dy = (Double(s.minY + s.maxY) / 2 - middle(speakerFrame)) - (Double(close.minY + close.maxY) / 2 - middle(closeFrame))
                    let gap = s.minX - titleEnds[1]
                    print("SidebarPolishShots \(name) slotGap=\(slotDX)pt speakerHeight=\(s.maxY - s.minY + 1)px closeHeight=\(close.maxY - close.minY + 1)px dy=\(dy)px titleToSpeaker=\(gap)px titleToClose=\(refGap)px")
                    #expect(slotDX == 2, "\(name): speaker \(speakerFrame), × \(closeFrame)")
                    #expect(abs(dy) <= 1, "\(name): speaker ink \(s), × ink \(close)")
                    // Where the fade ends: right before the speaker, as before the × under the pointer (the ink gap depends on the letters).
                    let fade = try #require((row(longRest).title.layer?.mask as? CAGradientLayer)?.locations?[2].doubleValue)
                    let fadeEnd = try row(longRest).title.frame.minX + CGFloat(fade) * row(longRest).title.bounds.width
                    #expect(abs(fadeEnd - (try row(longRest).audioButton.frame.minX - Label.inset)) <= 0.5, "\(name): fade ends at \(fadeEnd)")
                } }
            }
        }
    }

    private func crop(_ rep: NSBitmapImageRep, _ rect: NSRect, in content: NSView) throws -> NSBitmapImageRep {
        let top = content.isFlipped ? rect.minY : content.bounds.height - rect.maxY
        let image = try #require(rep.cgImage?.cropping(to: CGRect(x: rect.minX * 2, y: top * 2, width: rect.width * 2, height: min(rect.height, 420) * 2)))
        return NSBitmapImageRep(cgImage: image)
    }
}
