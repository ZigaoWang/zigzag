import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of the sidebar folded to icons (#737), light and dark, left and right, under the bar above the page and in
/// full screen, for review, with the column's tiles measured from them. Drawn from the window's layers, never captured;
/// written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct SidebarIconsShots {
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
        try png.write(to: Self.shots.appendingPathComponent("icons-\(name).png"))
    }

    /// Out over the page with the pointer on it, which keeps it there; and back with the pointer gone.
    private func out(_ root: BrowserRootView) {
        root.debugEdgePointer(NSPoint(x: root.sidebarOnRight ? root.bounds.maxX - 20 : 20, y: root.bounds.midY))
        root.reveal(true)
    }
    private func back(_ root: BrowserRootView) {
        root.debugEdgePointer(NSPoint(x: root.bounds.midX, y: root.bounds.midY))
        root.reveal(false)
    }

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// A site's icon as sites draw them: a colored square with a letter.
    private func siteIcon(_ letter: String, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            let text = NSAttributedString(string: letter, attributes: [.font: NSFont.systemFont(ofSize: 20, weight: .bold), .foregroundColor: NSColor.white])
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
    }

    @Test func shotsAndTileGeometry() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots")!
        defer {
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
            BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots")
            BrowserRootView.defaults = kept
        }
        let profile = Library.shared.profileID(ofSpace: space)
        // Every page but Issues with an icon of its own; Issues has none and shows the globe, as its row does.
        let icons: [String: NSImage] = ["Mail": siteIcon("M", .systemBlue), "Calendar": siteIcon("C", .systemRed), "Notes": siteIcon("N", .systemYellow),
                                        "Docs": siteIcon("D", .systemIndigo)]
        for (name, image) in icons { FaviconStore.shared.remember(image, for: URL(string: "http://\(name.lowercased()).test/")!) }
        for name in ["Mail", "Calendar", "Notes"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://\(name.lowercased()).test/")!, title: name, in: profile)
        }
        for name in ["Docs", "Issues"] {
            _ = Library.shared.addBookmark(url: URL(string: "http://\(name.lowercased()).test/")!, title: name, to: space)
        }
        let tabIcons = [siteIcon("G", .black), siteIcon("Y", .systemOrange), siteIcon("D", .systemIndigo), siteIcon("W", .darkGray)]
        for layout in ["left", "right", "topbar", "fullscreen"] {
            var arguments = saved
            arguments["sidebarOnRight"] = layout == "right"
            arguments["addressBarPlace"] = layout == "topbar" ? "always" : "off"
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            // The space with an icon at the foot on the left and right; without one under the bar and in full screen.
            Library.shared.setIcon(layout == "left" || layout == "right" ? "🌿" : nil, forSpace: space)
            for dark in [false, true] {
                // Made in its look, as a real window is: turned dark after, the card keeps the ground it had.
                let look = NSApp.appearance
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                defer { NSApp.appearance = look }
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let tabs = ["GitHub", "Hacker News", "Docs", "Wikipedia"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
                for (tab, icon) in zip(tabs, tabIcons) { tab.debugUseFavicon(icon) }
                manager.makeSplit(tabs[2], with: tabs[3])
                manager.select(tabs[0])
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let root = controller.root
                root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
                root.debugFullScreen = layout == "fullscreen" ? true : nil
                root.setSidebarOnRight(layout == "right", animated: false)
                controller.placeAddress()
                root.showsTopBar = layout == "topbar"
                root.setSidebarForm(.folded, animated: false)
                pump(0.6)
                root.layoutSubtreeIfNeeded()
                controller.layoutTrafficLights()
                if layout == "fullscreen" { controller.sidebar.trafficLightsWidth = 0 }
                pump(0.3)
                let name = "\(layout)-\(dark ? "dark" : "light")"
                let content = try #require(controller.window?.contentView)
                try save(try render(content), name)

                let sidebar = controller.sidebar
                #expect(root.isFolded, "\(name)")
                #expect(sidebar.bounds.width == Tokens.Sidebar.foldedWidth, "\(name): column \(sidebar.bounds.width) wide")
                // Every tile square, as far from either side of the column, on one line down it.
                let side = Tokens.Sidebar.foldedTile
                let favorites = sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.filter { $0.frame.width > 0 }
                    .map { sidebar.convert($0.frame, from: sidebar.favorites) }
                let rows = [tabs[0], tabs[1]].compactMap { sidebar.list.row(for: $0) }.map { sidebar.convert($0.frame, from: sidebar.list) }
                #expect(favorites.count == 3, "\(name): \(favorites.count) favorites")
                for tile in favorites + rows {
                    #expect(tile.width == side && tile.height == side, "\(name): tile \(tile)")
                    #expect(tile.minX == Tokens.Sidebar.edge && sidebar.bounds.width - tile.maxX == Tokens.Sidebar.edge, "\(name): tile at \(tile.minX)")
                }
                // One rhythm down the column: the column's gap between tiles, a section's break (a hairline between)
                // between sections.
                let listed = sidebar.list.subviews.compactMap { $0 as? SidebarRowView }.filter { !$0.isHidden && $0.frame.height > 0 }
                    .map { sidebar.convert($0.frame, from: sidebar.list) }.sorted { $0.minY < $1.minY }
                let column = favorites + listed
                let gaps = zip(column, column.dropFirst()).map { $1.minY - $0.maxY }
                let g = Tokens.Sidebar.foldedGap
                #expect(gaps == [g, g, Tokens.Sidebar.foldedBreak, g, Tokens.Sidebar.foldedBreak, g, g, g], "\(name): gaps \(gaps)")
                if sidebar.holdsAddress {
                    // The tiles start under the lights, there or not.
                    let lights = sidebar.trafficLightCenterY - sidebar.trafficLightSide / 2 + sidebar.trafficLightsStack
                    #expect(column[0].minY - lights == Tokens.Sidebar.foldedHeadGap, "\(name): lights to tiles")
                }
                // The space you're in on a tile like the others.
                let key = sidebar.convert(sidebar.foldedSpaceButton.bounds, from: sidebar.foldedSpaceButton)
                #expect(key.width == side && key.height == side && key.minX == Tokens.Sidebar.edge, "\(name): space key \(key)")
                // The page's card starts at the column's edge.
                let card = root.cardFrame
                if layout == "right" { #expect(card.maxX <= root.bounds.maxX - Tokens.Sidebar.foldedWidth, "\(name): card \(card)") }
                else { #expect(card.minX >= Tokens.Sidebar.foldedWidth, "\(name): card \(card)") }
                // Keep the same tabs, favorites and split as the icon-only reference.
                for width: CGFloat in [80, 120, 212] {
                    root.restoreCompactWidth(width)
                    root.needsLayout = true
                    root.layoutSubtreeIfNeeded()
                    controller.layoutTrafficLights()
                    pump(0.1)
                    #expect(sidebar.showsCompactTitles && sidebar.bounds.width == width)
                    #expect(sidebar.list.compactTitles)
                    for tab in tabs.prefix(2) {
                        let row = try #require(sidebar.list.row(for: tab))
                        let frame = sidebar.convert(row.bounds, from: row)
                        #expect(frame.minX >= 0 && frame.maxX <= width && frame.width > side)
                    }
                    let windowImage = try render(content)
                    let crop = CGRect(x: layout == "right" ? content.bounds.width - width : 0, y: 0,
                                      width: width, height: content.bounds.height).applying(CGAffineTransform(scaleX: 2, y: 2))
                    let columnImage = try #require(windowImage.cgImage?.cropping(to: crop))
                    try save(NSBitmapImageRep(cgImage: columnImage), "compact-\(Int(width))-\(name)")
                }
                root.debugFullScreen = nil
            }
        }
    }

    /// The hover card beside the whole sidebar out over the column, left and right, light and dark: written as icons-card-<side>-<look>.
    @Test func hoverCardShots() async throws {
        // The simulated pointer hovers without dragging, even during a real click in another app.
        let pressed = SidebarView.pressedButtons
        SidebarView.pressedButtons = { 0 }
        defer { SidebarView.pressedButtons = pressed }
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.card")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.card"); BrowserRootView.defaults = kept }
        for onRight in [false, true] {
            for dark in [false, true] {
                let look = NSApp.appearance
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                defer { NSApp.appearance = look }
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let tabs = [("GitHub", siteIcon("G", .black)), ("Hacker News", siteIcon("Y", .systemOrange))].map { title, icon in
                    let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: title)
                    tab.debugUseFavicon(icon)
                    return tab
                }
                manager.select(tabs[0])
                // A running page gives the card its memory estimate where WebKit reports a process.
                tabs[1].ensureWebView()
                for _ in 0..<100 where tabs[1].webView?.isLoading == true {
                    try await Task.sleep(for: .milliseconds(20))
                }
                tabs[1].debugUseSnapshot(NSImage(size: NSSize(width: 960, height: 600), flipped: false) { rect in
                    NSColor(srgbRed: 0.96, green: 0.95, blue: 0.92, alpha: 1).setFill(); rect.fill()
                    NSColor.systemOrange.setFill(); NSRect(x: 0, y: rect.height - 40, width: rect.width, height: 40).fill()
                    return true
                })
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                         sidebarVisible: true, sidebarFolded: true)
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let root = controller.root
                root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
                root.setSidebarOnRight(onRight, animated: false)
                root.layoutSubtreeIfNeeded()
                controller.window?.orderFrontRegardless()
                // Out over the column, its row's card beside the whole sidebar.
                out(root)
                root.layoutSubtreeIfNeeded()
                let row = try #require(controller.sidebar.list.row(for: tabs[1]) as? TabRowView)
                controller.previews.debugRow = row
                row.hoverChanged?(true)
                try await until(3) { controller.previews.isShowing }
                try await Task.sleep(for: .milliseconds(400))
                #expect(controller.previews.isShowing)
                let content = try #require(controller.window?.contentView)
                try save(try render(content), "card-\(onRight ? "right" : "left")-\(dark ? "dark" : "light")")
                controller.previews.hide()
                controller.previews.debugRow = nil
                if !onRight {
                    let menu = SidebarMenus.itemMenu(for: .tab(tabs[0].id), controller: controller)
                    #expect(menu.items.contains { $0.title == SidebarMenus.suspendOthersTitle })
                    let panel = try #require(MenuPanel.show(menu: menu, from: controller.sidebar.foldedSpaceButton))
                    defer { panel.close(animated: false) }
                    pump(0.35)
                    try save(try render(panel), "suspend-\(dark ? "dark" : "light")")
                }
            }
        }
    }


    /// Splits of two, three and four pages, among the favorites and the tabs, at rest and widened, light and dark,
    /// left and right (#1010): icons-splits-<side>-<look>-<rest|widened>.
    @Test func splitShots() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.splits")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.splits"); BrowserRootView.defaults = kept }
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        for onRight in [false, true] {
            var arguments = saved
            arguments["addressBarPlace"] = "off"
            arguments["sidebarOnRight"] = onRight
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for dark in [false, true] {
                let look = NSApp.appearance
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                defer { NSApp.appearance = look }
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let colors: [NSColor] = [.black, .systemOrange, .darkGray, .systemGreen, .systemPink, .systemBlue, .systemRed, .systemTeal, .systemIndigo, .systemBrown]
                let titles = ["GitHub", "Hacker News", "Wikipedia", "Maps", "Music", "Mail", "Calendar", "Notes", "Docs", "Photos"]
                let tabs = zip(titles, colors).map { title, color in
                    let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: title)
                    tab.debugUseFavicon(siteIcon(String(title.prefix(1)), color))
                    return tab
                }
                // Two, three and four pages; the last tab alone and selected.
                manager.makeSplit(tabs[0], with: tabs[1])
                for (lead, more) in [(2, [3, 4]), (5, [6, 7, 8])] { for other in more { manager.makeSplit(tabs[lead], with: tabs[other]) } }
                manager.select(tabs[9])
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 760),
                                                         sidebarVisible: true, sidebarFolded: true)
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let root = controller.root
                root.frame = NSRect(x: 0, y: 0, width: 1000, height: 760)
                root.setSidebarOnRight(onRight, animated: false)
                controller.placeAddress()
                // Favorites that are splits of two, three and four, drawn as the grid draws them.
                let marks = (0..<9).map { Bookmark(url: URL(string: "https://example.com/split/\($0)")!, title: "Favorite \($0 + 1)") }
                controller.sidebar.favorites.reload(favorites: [(marks[0], partners: [marks[1]]), (marks[2], partners: [marks[3], marks[4]]),
                                                                 (marks[5], partners: [marks[6], marks[7], marks[8]])], selectedID: nil)
                let content = try #require(controller.window?.contentView?.superview)
                let name = "splits-\(onRight ? "right" : "left")-\(dark ? "dark" : "light")"
                for widened in [false, true] {
                    if widened { out(root) }
                    pump(0.6)
                    root.layoutSubtreeIfNeeded()
                    controller.sidebar.needsLayout = true
                    controller.sidebar.layoutSubtreeIfNeeded()
                    controller.layoutTrafficLights()
                    try save(try render(content), "\(name)-\(widened ? "widened" : "rest")")
                }
                back(root)
            }
        }
    }

    /// The space key's menu, light and dark, the space you're in in the accent, one space with an icon and one without:
    /// icons-menu-<look>.
    @Test func spaceMenuShots() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let home = Library.shared.spaces[0].id
        Library.shared.setIcon("flame", forSpace: home)
        let work = Library.shared.addSpace(name: "work", color: .ink)
        Library.shared.setIcon(nil, forSpace: work.id)
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.menu")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.menu"); BrowserRootView.defaults = kept }
        for dark in [false, true] {
            let look = NSApp.appearance
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            defer { NSApp.appearance = look }
            let manager = TabManager(spaceID: home)
            defer { manager.invalidate() }
            manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: home, title: "Mail"))
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                     sidebarVisible: true, sidebarFolded: true)
            defer { controller.window?.close() }
            controller.root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
            controller.root.layoutSubtreeIfNeeded()
            let menu = try #require(MenuPanel.show(controller.foldedSpaceMenu(), from: controller.sidebar.foldedSpaceButton))
            defer { menu.close(animated: false) }
            pump(0.4)
            menu.layoutSubtreeIfNeeded()
            try save(try render(menu), "menu-\(dark ? "dark" : "light")")
        }
    }

    /// The two menus for putting a group aside and restoring it (#1074).
    @Test func savedGroupMenus() throws {
        // Restoring a folded window sets the default for closing the sidebar in later windows.
        let kept = BrowserRootView.defaults, suite = "SidebarIconsShots.group.\(UUID().uuidString)"
        BrowserRootView.defaults = try #require(UserDefaults(suiteName: suite))
        defer { BrowserRootView.defaults.removePersistentDomain(forName: suite); BrowserRootView.defaults = kept }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let home = Library.shared.spaces[0].id
        _ = Library.shared.addSpace(name: "Work")
        for dark in [false, true] {
            let look = NSApp.appearance
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            defer { NSApp.appearance = look }
            let manager = TabManager(spaceID: home)
            defer { manager.invalidate() }
            let tabs = ["Mail", "Reading", "Notes"].map { Tab(url: URL(string: "about:blank"), title: $0, spaceID: home) }
            manager.adopt(tabs, in: home)
            manager.select(tabs[0])
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Research"))
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                     sidebarVisible: true, sidebarFolded: true)
            defer { controller.window?.close() }
            @MainActor func show(_ menu: NSMenu, _ name: String) throws {
                controller.root.layoutSubtreeIfNeeded()
                let panel = try #require(MenuPanel.show(menu: menu, from: controller.sidebar.foldedSpaceButton))
                defer { panel.close(animated: false) }
                pump(0.35)
                try save(try render(panel), "group-\(name)-\(dark ? "dark" : "light")")
            }
            try show(SidebarMenus.groupMenu(for: try #require(manager.group(group)), controller: controller), "save")
            controller.pinAndCloseGroup(group)
            let folder = try #require(Library.shared.folders(in: home).first { $0.groupID == group })
            try show(SidebarMenus.folderMenu(for: folder, controller: controller), "restore")
        }
    }

    /// More tiles than fit, scrolled halfway: icons-overflow.
    @Test func overflowShot() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.overflow")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.overflow"); BrowserRootView.defaults = kept }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let colors: [NSColor] = [.systemBlue, .systemRed, .systemGreen, .systemOrange, .systemPurple, .systemTeal]
        for i in 0..<36 {
            let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Tab \(i)")
            tab.debugUseFavicon(siteIcon(String(UnicodeScalar(65 + i % 26)!), colors[i % colors.count]))
        }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                 sidebarVisible: true, sidebarFolded: true)
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
        root.layoutSubtreeIfNeeded()
        pump(0.4)
        let scroll = try #require(controller.sidebar.list.enclosingScrollView)
        let reach = controller.sidebar.list.frame.height - scroll.contentView.bounds.height
        #expect(reach > 0)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: (reach / 2).rounded()))
        scroll.reflectScrolledClipView(scroll.contentView)
        controller.sidebar.layoutSubtreeIfNeeded()
        try save(try render(try #require(controller.window?.contentView)), "overflow")
    }

    /// Downloads open from the column, a folder's panel beside its peeking row, and the bookmarks bar with no bar above
    /// the page, folded left and right: icons-downloads, icons-folder, icons-bookmarks-<side>.
    @Test func panelShots() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.panels")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.panels"); BrowserRootView.defaults = kept }
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["addressBarPlace"] = "off"
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        let pins = try (0..<3).map { i in try #require(Library.shared.addBookmark(url: URL(string: "http://folder\(i).test/")!, title: "Page \(i)", to: space)) }
        let folder = try #require(Library.shared.addFolder(named: "Reading", with: pins.map(\.id), in: space))
        Library.shared.setFolderOpen(folder.id, false)
        for name in ["Mail", "Calendar"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://\(name.lowercased()).test/")!, title: name, in: Library.shared.profileID(ofSpace: space))
        }
        func make(onRight: Bool) -> BrowserWindowController {
            let manager = TabManager(spaceID: space)
            let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
            tab.debugUseFavicon(siteIcon("G", .black))
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                     sidebarVisible: true, sidebarFolded: true)
            controller.root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
            controller.root.setSidebarOnRight(onRight, animated: false)
            controller.placeAddress()
            controller.root.layoutSubtreeIfNeeded()
            return controller
        }
        let downloads = make(onRight: false)
        defer { downloads.tabManager.invalidate(); downloads.window?.close() }
        downloads.showDownloads(nil)
        pump(0.5)
        try save(try render(try #require(downloads.window?.contentView)), "downloads")
        DownloadsPanel.closeCurrent()

        let folders = make(onRight: false)
        defer { folders.folderPeek.hide(); folders.tabManager.invalidate(); folders.window?.close() }
        folders.root.reveal(true)
        folders.root.layoutSubtreeIfNeeded()
        let row = try #require(folders.sidebar.list.row(forFolder: folder.id))
        folders.folderPeek.debugPointer = .row
        folders.folderPeek.rested(on: folder.id, row: row)
        pump(0.5)
        try save(try render(try #require(folders.window?.contentView)), "folder")

        for onRight in [false, true] {
            let bar = make(onRight: onRight)
            defer { bar.tabManager.invalidate(); bar.window?.close() }
            bar.root.showsBookmarksBar = true
            bar.root.layoutSubtreeIfNeeded()
            pump(0.3)
            try save(try render(try #require(bar.window?.contentView)), "bookmarks-\(onRight ? "right" : "left")")
        }
    }

    /// A window as the forms' pictures have it: three favorites, a pinned page, five tabs with a split, the second
    /// selected, `width` wide, under `arguments` as launch arguments; `body` takes its pictures.
    private func stateWindow(dark: Bool, width: CGFloat = 1000, height: CGFloat = 640, arguments extra: [String: Any] = [:], color: SpaceColor? = nil,
                             _ body: (BrowserWindowController, (String) throws -> NSBitmapImageRep) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.states")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.states"); BrowserRootView.defaults = kept }
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["addressBarPlace"] = "off"
        for (key, value) in extra { arguments[key] = value }
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        let profile = Library.shared.profileID(ofSpace: space)
        Library.shared.setIcon("🌿", forSpace: space)
        if let color { Library.shared.setColor(color, for: space) }
        let icons: [String: NSImage] = ["Mail": siteIcon("M", .systemBlue), "Calendar": siteIcon("C", .systemRed), "Notes": siteIcon("N", .systemYellow),
                                        "Docs": siteIcon("D", .systemIndigo)]
        for (name, image) in icons { FaviconStore.shared.remember(image, for: URL(string: "http://\(name.lowercased()).test/")!) }
        for name in ["Mail", "Calendar", "Notes"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://\(name.lowercased()).test/")!, title: name, in: profile)
        }
        _ = Library.shared.addBookmark(url: URL(string: "http://docs.test/")!, title: "Docs", to: space)
        let look = NSApp.appearance
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { NSApp.appearance = look }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let titles = ["GitHub", "Hacker News", "Wikipedia", "Maps", "Music"]
        let colors: [NSColor] = [.black, .systemOrange, .darkGray, .systemGreen, .systemPink]
        let tabs = zip(titles, colors).map { title, color in
            let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: title)
            tab.debugUseFavicon(siteIcon(String(title.prefix(1)), color))
            return tab
        }
        manager.makeSplit(tabs[3], with: tabs[4])
        manager.select(tabs[1])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: width, height: height),
                                                 sidebarVisible: true, sidebarFolded: false)
        defer { controller.window?.close() }
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: width, height: height)
        if extra["sidebarOnRight"] as? Bool == true { root.setSidebarOnRight(true, animated: false) }
        controller.placeAddress()
        // The window's frame view, so the traffic lights are in the picture too.
        let content = try #require(controller.window?.contentView?.superview)
        try await body(controller) { name in
            // Laying out the lights shows the toggle again, which a frame held part of the way has faded.
            let toggle = controller.sidebar.sidebarButton, faded = toggle.alphaValue
            self.pump(0.6)
            root.layoutSubtreeIfNeeded()
            controller.layoutTrafficLights()
            toggle.alphaValue = faded
            let rep = try self.render(content)
            try self.save(rep, name)
            return rep
        }
    }

    /// Allow the backdrop and browser to stay together offscreen for this test only.
    private func allowOffscreenWindows() throws -> () -> Void {
        let method = try #require(class_getInstanceMethod(BrowserWindow.self, #selector(NSWindow.constrainFrameRect(_:to:))))
        let free: @convention(block) (NSWindow, NSRect, NSScreen?) -> NSRect = { _, frame, _ in frame }
        let replacement = imp_implementationWithBlock(free)
        let original = method_setImplementation(method, replacement)
        SpaceFrameView.debugGlassSeen = true
        return {
            SpaceFrameView.debugGlassSeen = false
            method_setImplementation(method, original)
            imp_removeBlock(replacement)
        }
    }

    /// Only the test process's own windows, front to back. No screen recording permission needed.
    static func picture(of windows: [NSWindow], options: CGWindowImageOption = []) throws -> NSBitmapImageRep {
        NSBitmapImageRep(cgImage: try picture(ids: windows.map(\.windowNumber), in: .null, options: options))
    }

    /// WindowServer takes screen points from the top left. Only the window numbers cross to the recording thread.
    nonisolated static func picture(ids numbers: [Int], in rect: CGRect, options: CGWindowImageOption = []) throws -> CGImage {
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"))
        let capture = unsafeBitCast(symbol, to: Capture.self)
        var ids = numbers.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let list = try #require(CFArrayCreate(nil, &ids, ids.count, nil))
        return try #require(capture(rect, list, options.rawValue)?.takeRetainedValue())
    }

    /// A virtual display can stop drawing animations outside its bounds. On a dedicated test
    /// display keep the pair in view. Elsewhere keep both windows off every screen.
    private func position(_ window: NSWindow, over backdrop: NSWindow) throws {
        let onScreen = ProcessInfo.processInfo.environment["ZZ_TEST_DISPLAY"] == "1"
        let screen = try #require(NSScreen.main).visibleFrame
        let origin = onScreen
            ? NSPoint(x: screen.midX - window.frame.width / 2, y: screen.midY - window.frame.height / 2)
            : NSPoint(x: (NSScreen.screens.map(\.frame.minX).min() ?? 0) - 3000, y: 200)
        window.setFrameOrigin(origin)
        backdrop.setFrameOrigin(NSPoint(x: origin.x - 40, y: origin.y - 40))
        for view in [window, backdrop] {
            try #require(NSScreen.screens.contains { $0.frame.intersects(view.frame) } == onScreen)
        }
    }

    /// Closed, loaded and selected (#1028) on solid spaces, on their glass, frosted and clear, over a black, a white and
    /// a busy window, light and dark, normal and with Increase Contrast, as composited: loaded parts from closed and
    /// sits nearer to it than to selected. Pictures: icons-loaded-<look>-<contrast>-<ground>-<folded|widened|open>.
    @Test(.enabled(if: StayBehind.showsWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1"))
    func loadedShots() async throws {
        let restore = try allowOffscreenWindows()
        let contrast = Tokens.Contrast.debugOverride
        defer { restore(); Tokens.Contrast.debugOverride = contrast }
        let colors: [(String, SpaceColor)] = [("azure", .azure), ("navy", .navy), ("coral", .coral), ("slate", .slate)]
        for dark in [false, true] {
            for high in [false, true] {
                Tokens.Contrast.debugOverride = high
                try await stateWindow(dark: dark, height: 760) { controller, _ in
                    let root = controller.root, sidebar = controller.sidebar, window = try #require(controller.window), manager = controller.tabManager
                    WindowManager.shared.debugController = controller
                    defer { WindowManager.shared.debugController = nil }
                    let home = Library.shared.spaces[0], profile = Library.shared.profileID(ofSpace: home.id)
                    let pair = ["Photos", "Drive"].map { Bookmark(url: URL(string: "http://\($0.lowercased()).test/")!, title: $0) }
                    FaviconStore.shared.remember(siteIcon("P", .systemPurple), for: pair[0].url)
                    FaviconStore.shared.remember(siteIcon("D", .systemTeal), for: pair[1].url)
                    Library.shared.addFavoriteSplit(pair, as: PinnedSplit(left: pair[0].id, right: pair[1].id), in: profile)
                    _ = Library.shared.addBookmark(url: URL(string: "http://issues.test/")!, title: "Issues", to: home.id)
                    // Mail stays closed; Calendar, the split and Docs are loaded; Notes is the page you're on.
                    let favorites = Library.shared.favoriteTiles(in: profile).map(\.0)
                    let docs = try #require(Library.shared.bookmarks(in: home.id).first { $0.title == "Docs" })
                    for page in [favorites[1], favorites[3], docs, favorites[2]] { manager.openBookmark(page) }
                    for tile in sidebar.favorites.subviews.compactMap({ $0 as? FavoriteTile }) { tile.alphaValue = 1 }
                    let backdrops: [(String, NSView)] = [("black", PlainBackdrop(.black)), ("white", PlainBackdrop(.white)), ("busy", BusyBackdrop())]
                    var grounds: [(name: String, look: SpaceInfo, behind: NSView)] = []
                    for (name, color) in colors {
                        var solid = home.withDefaultColors(color)
                        for (over, view) in backdrops { grounds.append(("\(name)-glass-\(over)", solid, view)) }
                        solid.translucency = nil
                        grounds.append(("\(name)-solid", solid, backdrops[0].1))
                    }
                    for liquid in [true, false] {
                        var clear = home.withDefaultColors(.snow)
                        clear.translucency = 1
                        clear.clearGlass = liquid
                        for (over, view) in backdrops { grounds.append(("\(liquid ? "clear" : "frosted")-\(over)", clear, view)) }
                    }
                    let behind = NSWindow(contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
                    behind.isReleasedWhenClosed = false
                    defer { behind.close() }
                    behind.contentView = backdrops[0].1
                    window.orderFront(nil)
                    behind.order(.below, relativeTo: window.windowNumber)
                    try position(window, over: behind)
                    for ground in grounds {
                        // Light or dark as the window takes it: a pale color like coral stays light at night.
                        if dark, ground.look.readableAppearance == "light" { continue }
                        Library.shared.setLook(ground.look)
                        behind.contentView = ground.behind
                        ground.behind.needsDisplay = true
                        let name = "\(dark ? "dark" : "light")-\(high ? "high" : "normal")-\(ground.name)"
                        for state in ["folded", "widened", "open"] {
                            root.setSidebarForm(state == "open" ? .full : .folded, animated: false)
                            if state == "widened" {
                                root.debugEdgePointer(NSPoint(x: 20, y: 700))
                                out(root)
                            }
                            root.layoutSubtreeIfNeeded()
                            StayBehind.reveal(behind)
                            StayBehind.reveal(window)
                            pump(0.5)
                            let rep = try Self.picture(of: [window, behind])
                            let scale = CGFloat(rep.pixelsWide) / behind.frame.width
                            /// The mean lightness (OKLab) of `rect`, in a view's own coordinates.
                            @MainActor func light(_ rect: NSRect, of view: NSView) -> Double {
                                let place = view.convert(rect, to: nil)
                                var sum = 0.0, count = 0.0
                                for x in stride(from: place.minX, to: place.maxX, by: 1) {
                                    for y in stride(from: place.minY, to: place.maxY, by: 1) {
                                        guard let c = rep.colorAt(x: Int((x + 40) * scale), y: Int((behind.frame.height - 40 - y) * scale))?.usingColorSpace(.sRGB) else { continue }
                                        sum += OKLab.lab(r: OKLab.decode(c.redComponent), g: OKLab.decode(c.greenComponent), b: OKLab.decode(c.blueComponent)).l
                                        count += 1
                                    }
                                }
                                return sum / max(count, 1) * 100
                            }
                            // Inside each tile, between its edge and its icon.
                            @MainActor func inside(_ view: NSView) -> Double { light(NSRect(x: 2, y: view.bounds.midY - 5, width: 3, height: 10), of: view) }
                            let tiles = try favorites.map { try #require(sidebar.tile(for: $0.id) as? FavoriteTile) }
                            try #require(tiles.map(\.isOpen) == [false, true, true, true] && tiles[2].isSelected)
                            let rows = try [docs.id, #require(Library.shared.bookmarks(in: home.id).first { $0.title == "Issues" }).id].map { try #require(sidebar.list.row(forBookmark: $0)) }
                            let closed = inside(tiles[0]), loaded = inside(tiles[1]), selected = inside(tiles[2]), split = inside(tiles[3])
                            let row = inside(rows[0]), flat = inside(rows[1])
                            print("ZZ: loaded \(name) \(state): tile closed \(String(format: "%.1f loaded %.1f split %.1f selected %.1f | row closed %.1f loaded %.1f", closed, loaded, split, selected, flat, row))")
                            let crop = CGRect(x: 40 * scale, y: 40 * scale, width: (state == "folded" ? root.columnFrame.width : root.sidebarWidth) * scale, height: 480 * scale)
                            if let cut = rep.cgImage?.cropping(to: crop) { try save(NSBitmapImageRep(cgImage: cut), "loaded-\(name)-\(state)") }
                            for (what, rest, shown) in [("tile", closed, loaded), ("split", closed, split), ("row", flat, row)] {
                                // Over a busy window the glass itself differs from one tile's place to the next.
                                if !ground.name.hasSuffix("busy") { #expect(abs(shown - rest) >= 1.5, "\(name) \(state) \(what): \(rest) \(shown)") }
                                #expect(abs(shown - rest) < abs(selected - shown), "\(name) \(state) \(what): \(rest) \(shown) \(selected)")
                            }
                            if state == "widened" { back(root) }
                        }
                        root.debugEdgePointer(nil)
                    }
                }
            }
        }
    }

    /// A window behind of one color.
    private final class PlainBackdrop: NSView {
        private let color: NSColor
        init(_ color: NSColor) { self.color = color; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func draw(_ dirtyRect: NSRect) { color.setFill(); bounds.fill() }
    }

    /// The open sidebar, the column and the column widened over the same busy window, as the window server composites
    /// them, glass and all: icons-glass-<look>-<glass>-<page>-<open|rest|widened>. Its windows show at their own
    /// strength and only they are in the picture.
    @Test(.enabled(if: StayBehind.showsWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1"))
    func glassShots() async throws {
        let restore = try allowOffscreenWindows()
        defer { restore() }
        for dark in [false, true] {
            for liquid in [true, false] {
                for borderless in [false, true] {
                    try await stateWindow(dark: dark, height: 900, arguments: ["borderlessPage": borderless]) { controller, _ in
                        let root = controller.root, window = try #require(controller.window)
                        var space = try #require(Library.shared.spaces.first)
                        space.translucency = 1
                        space.clearGlass = liquid
                        space.appearance = dark ? "dark" : "light"
                        Library.shared.setLook(space)
                        let behind = NSWindow(contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
                        behind.isReleasedWhenClosed = false
                        behind.contentView = BusyBackdrop()
                        defer { behind.close() }
                        window.orderFront(nil)
                        behind.order(.below, relativeTo: window.windowNumber)
                        try position(window, over: behind)
                        StayBehind.reveal(behind)
                        StayBehind.reveal(window)
                        let name = "\(dark ? "dark" : "light")-\(liquid ? "liquid" : "frosted")-\(borderless ? "borderless" : "framed")"
                        var open = (mean: 0.0, spread: 0.0)
                        for state in ["open", "rest", "widened"] {
                            root.setSidebarForm(state == "open" ? .full : .folded, animated: false)
                            pump(0.3)
                            if state == "widened" {
                                root.debugEdgePointer(NSPoint(x: 20, y: 500))
                                out(root)
                            }
                            pump(1)
                            StayBehind.reveal(window)
                            pump(0.2)
                            let rep = try Self.picture(of: [window, behind])
                            try save(rep, "icons-glass-\(name)-\(state)")
                            // The bare ground under the last row, clear of the edge.
                            let scale = CGFloat(rep.pixelsWide) / (window.frame.width + 80)
                            var lights: [Double] = []
                            for y in stride(from: 640, to: 780, by: 2) {
                                for x in stride(from: 70, to: 210, by: 2) {
                                    guard let c = rep.colorAt(x: Int((CGFloat(x) + 40) * scale), y: Int((CGFloat(y) + 40) * scale))?.usingColorSpace(.sRGB) else { continue }
                                    lights.append(0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent)
                                }
                            }
                            let mean = lights.reduce(0, +) / Double(max(lights.count, 1))
                            let spread = (lights.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(lights.count, 1))).squareRoot()
                            if state == "open" { open = (mean, spread) }
                            if state == "widened" { #expect(abs(mean - open.mean) < 0.01 && abs(spread - open.spread) < 0.005, "\(name): the open sidebar's ground") }
                            print("ZZ: glass \(name) \(state): \(rep.pixelsWide)x\(rep.pixelsHigh) mean \(String(format: "%.3f", mean)) spread \(String(format: "%.4f", spread)) glass \(root.glassFrame.width) covered \(root.glassIsCovered)")
                        }
                        root.debugEdgePointer(nil)
                    }
                }
            }
        }
    }

    /// Another app's window: dark, full of text.
    private final class BusyBackdrop: NSView {
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.setFill()
            bounds.fill()
            let colors: [NSColor] = [.white, .systemPink, .systemTeal, .systemGreen, .lightGray]
            for (i, y) in stride(from: CGFloat(10), to: bounds.height, by: 26).enumerated() {
                NSString(string: String(repeating: "Running tests and reading screenshots  ", count: 5))
                    .draw(at: NSPoint(x: 8 + CGFloat(i % 4) * 24, y: y), withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 14, weight: .medium), .foregroundColor: colors[i % colors.count]])
            }
        }
    }

    /// The sidebar's three forms, a tile's hover card and the whole sidebar out over the column or from the window's
    /// edge, light and dark (#1010): icons-state-<open|folded|folded-preview|folded-out|hidden|hidden-out>-<look>.
    @Test func stateShots() async throws {
        for dark in [false, true] {
            try await stateWindow(dark: dark) { controller, shot in
                let root = controller.root, look = dark ? "dark" : "light"
                _ = try shot("state-open-\(look)")
                root.setSidebarForm(.folded, animated: false)
                _ = try shot("state-folded-\(look)")
                out(root)
                _ = try shot("state-folded-out-\(look)")
                controller.sidebar.list.debugHover(true)
                pump(0.4)
                _ = try shot("state-folded-out-clear-\(look)")
                _ = controller.sidebar.list.debugClearHover(true)
                _ = try shot("state-folded-out-clear-hover-\(look)")
                _ = controller.sidebar.list.debugClearHover(false)
                // No pinned page: the hairline is the list's first row, right under the favorites.
                for pin in Library.shared.spaces[0].bookmarks { Library.shared.removeBookmark(pin.id) }
                pump(0.4)
                controller.sidebar.list.debugHover(true)
                pump(0.4)
                _ = try shot("state-folded-out-clear-unpinned-\(look)")
                _ = controller.sidebar.list.debugClearHover(true)
                _ = try shot("state-folded-out-clear-unpinned-hover-\(look)")
                _ = controller.sidebar.list.debugClearHover(false)
                controller.sidebar.list.debugHover(false)
                pump(0.4)
                #expect(root.isSidebarFloatingVisible && root.isFolded)
                // Where the column stands, on the window's own ground: no glass of its own.
                #expect(root.sidebarContainer.frame == NSRect(x: 0, y: 0, width: root.sidebarWidth, height: root.bounds.height))
                #expect(!root.sidebarContainer.isFloating)
                back(root)
                pump(0.4)
                root.setSidebarForm(.hidden, animated: false)
                _ = try shot("state-hidden-\(look)")
                out(root)
                _ = try shot("state-hidden-out-\(look)")
                back(root)
            }
        }
    }

    /// Folded at rest and out over the column under the settings that change the frame (#1010):
    /// icons-setting-<bar|right|tiles|coral-dark|narrow>-<folded|folded-out>.
    @Test func settingShots() async throws {
        let cases: [(name: String, dark: Bool, width: CGFloat, arguments: [String: Any], color: SpaceColor?)] = [
            ("bar", false, 1000, ["addressBarPlace": "always"], nil),
            ("right", false, 1000, ["sidebarOnRight": true], nil),
            ("tiles", false, 1000, [SidebarView.pinnedTilesKey: true], nil),
            ("coral-dark", true, 1000, [:], .coral),
            ("narrow", false, 640, [:], nil),
        ]
        for item in cases {
            try await stateWindow(dark: item.dark, width: item.width, arguments: item.arguments, color: item.color) { controller, shot in
                let root = controller.root
                root.setSidebarForm(.folded, animated: false)
                _ = try shot("setting-\(item.name)-folded")
                out(root)
                _ = try shot("setting-\(item.name)-folded-out")
                back(root)
            }
        }
    }

    /// New Split View's empty pane with the command bar in it (#1055), light and dark: the sidebar left, right, folded
    /// and hidden, the address bar above, a split of two there already, and a narrow window:
    /// icons-newsplit-<case>-<light|dark>.
    @Test func newSplitShots() async throws {
        let cases: [(name: String, width: CGFloat, form: BrowserRootView.SidebarForm, arguments: [String: Any], split: Bool)] = [
            ("left", 1240, .full, [:], false), ("right", 1240, .full, ["sidebarOnRight": true], false), ("folded", 1240, .folded, [:], false),
            ("bar", 1240, .full, ["addressBarPlace": "always"], false), ("bar-hidden", 1240, .hidden, ["addressBarPlace": "always"], false),
            ("split", 1240, .full, [:], true), ("narrow", 760, .full, [:], false),
        ]
        for dark in [false, true] {
            for item in cases {
                try await stateWindow(dark: dark, width: item.width, height: 760, arguments: item.arguments) { controller, shot in
                    let root = controller.root, manager = controller.tabManager
                    root.setSidebarForm(item.form, animated: false)
                    if item.split { manager.select(try #require(manager.currentTabs.first { manager.split(for: $0) != nil })) }
                    try await drawPage(in: controller, dark: dark)
                    controller.newSplitView(nil)
                    root.layoutSubtreeIfNeeded()
                    let bar = controller.commandBar.debugPanelFrame, pane = try #require(controller.commandBarPane)
                    #expect(abs(bar.midX - pane.midX) <= 1 && bar.minX >= pane.minX && bar.maxX <= pane.maxX, "\(item.name): \(bar) in \(pane)")
                    #expect(root.cardFrame.contains(bar), "\(item.name): \(bar) in \(root.cardFrame)")
                    // Drawn by WebKit out of process: the page's picture stands in for it.
                    try await Task.sleep(for: .milliseconds(400))
                    let web = try #require(manager.selectedTab?.webView), page = try await web.takeSnapshot(configuration: nil)
                    let stand = NSImageView(image: page)
                    stand.imageScaling = .scaleAxesIndependently
                    stand.frame = web.frame
                    web.superview?.addSubview(stand, positioned: .above, relativeTo: web)
                    _ = try shot("newsplit-\(item.name)-\(dark ? "dark" : "light")")
                    stand.removeFromSuperview()
                    controller.commandBar.dismiss()
                }
            }
        }
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async throws {
        let start = Date()
        while !condition(), Date().timeIntervalSince(start) < seconds { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }

    /// A real page, drawn, in the tab you're on: words from edge to edge, so what the sidebar cuts shows.
    private func drawPage(in controller: BrowserWindowController, dark: Bool) async throws {
        let tab = try #require(controller.tabManager.selectedTab), web = try #require(tab.webView)
        let words = String(repeating: "Hacker News shows what people who make things are reading today. ", count: 60)
        web.loadSimulatedRequest(URLRequest(url: URL(string: "https://news.test/")!), responseHTML: """
        <!doctype html><title>Hacker News</title><body style="margin:0;padding:16px 12px;font:15px/1.6 system-ui;\(dark ? "background:#17191d;color:#c9ccd2" : "background:#fff;color:#333")">\(words)
        """)
        try await until { !web.isLoading && tab.pageShows && tab.hasDrawnPage && !controller.root.card.showsFrame }
        tab.debugUseFavicon(siteIcon("H", .systemOrange))
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Zigzag's page for a certificate that can't be trusted, its Details open, in the tab you're on.
    private func certificatePage(in controller: BrowserWindowController) async throws {
        let tab = try #require(controller.tabManager.selectedTab), web = try #require(tab.webView)
        let url = try #require(URL(string: "https://expired.badssl.com/")), space = try #require(Library.shared.spaces.first)
        let html = ErrorPage.html(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), url: url, canGoBack: true,
                                  proceedLink: url, proxy: nil, style: ErrorPage.style(theme: Brand.Theme.of(space)), nonce: "shot")
        ErrorPage.expect(web.loadSimulatedRequest(URLRequest(url: url), responseHTML: html), in: web)
        try await until { !web.isLoading && tab.pageShows && tab.showsErrorDocument && controller.root.card.showsSurface }
        _ = try await web.evaluateJavaScript("document.getElementById('toggle').click()")
        tab.debugUseFavicon(siteIcon("H", .systemOrange))
        try await Task.sleep(for: .milliseconds(300))
    }

    /// The sidebar's side of the window at rest and widened: icons-<name>-<rest|widened>. The page is drawn by WebKit
    /// out of process, so its picture stands in for it in its card, under the sidebar's cut and edge as it is itself.
    private func restAndWidened(_ controller: BrowserWindowController, name: String, onRight: Bool, full: Bool, host: String) async throws {
        let root = controller.root, sidebar = controller.sidebar
        // Taken once: the page neither moves nor changes for the sidebar.
        let page = try await controller.tabManager.selectedTab?.webView?.takeSnapshot(configuration: nil)
        for widened in [false, true] {
            if widened { out(root) }
            pump(0.8)
            root.layoutSubtreeIfNeeded()
            controller.layoutTrafficLights()
            if full { sidebar.trafficLightsWidth = 0 }
            sidebar.address.show(url: URL(string: host), notSecure: false)
            sidebar.address.setSaved(false, canSave: true)
            sidebar.backButton.isEnabled = true
            sidebar.reloadButton.isEnabled = true
            sidebar.reloadButton.symbol = "arrow.clockwise"
            root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
            let tab = controller.tabManager.selectedTab
            if tab?.pageShows == true { tab?.debugUseFavicon(siteIcon("H", .systemOrange)) }
            var stand: NSImageView?
            if let page, let web = tab?.webView, let place = web.superview {
                let picture = NSImageView(image: page)
                picture.imageScaling = .scaleAxesIndependently
                picture.frame = web.frame
                place.addSubview(picture, positioned: .above, relativeTo: web)
                stand = picture
            }
            // In full screen the lights are gone from the window: its content alone.
            let content = try #require(controller.window?.contentView)
            let rep = try render(full ? content : try #require(content.superview))
            stand?.removeFromSuperview()
            let width = root.sidebarWidth + 60
            let crop = CGRect(x: onRight ? (root.bounds.width - width) * 2 : 0, y: 0, width: width * 2, height: root.bounds.height * 2)
            let cut = try #require(rep.cgImage?.cropping(to: crop))
            try save(NSBitmapImageRep(cgImage: cut), "\(name)-\(widened ? "widened" : "rest")")
        }
        back(root)
        pump(0.4)
    }

    /// The column's top at rest and widened beside a page that has drawn (#1010): icons-head-<case>-<rest|widened>.
    @Test func headShots() async throws {
        let cases: [(name: String, dark: Bool, arguments: [String: Any], color: SpaceColor?)] = [
            ("light", false, [:], nil), ("dark", true, [:], nil), ("right", false, ["sidebarOnRight": true], nil),
            ("fullscreen", false, [:], nil), ("fullscreen-right", true, ["sidebarOnRight": true], nil), ("coral", false, [:], .coral),
            ("split-favorite", false, [:], nil), ("no-favorites", false, [:], nil), ("tabs-only", false, [:], nil), ("long-host", false, [:], nil),
            ("narrow", false, [:], nil), ("bar", false, ["addressBarPlace": "always"], nil),
        ]
        for item in cases {
            try await stateWindow(dark: item.dark, arguments: item.arguments, color: item.color) { controller, _ in
                let root = controller.root, sidebar = controller.sidebar
                let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
                if item.name == "tabs-only" {
                    for pin in Library.shared.spaces[0].bookmarks { Library.shared.removeBookmark(pin.id) }
                }
                if item.name == "no-favorites" || item.name == "tabs-only" {
                    for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
                }
                if item.name == "split-favorite" {
                    let pair = ["Photos", "Drive"].map { Bookmark(url: URL(string: "http://\($0.lowercased()).test/")!, title: $0) }
                    FaviconStore.shared.remember(siteIcon("P", .systemPurple), for: pair[0].url)
                    FaviconStore.shared.remember(siteIcon("D", .systemTeal), for: pair[1].url)
                    Library.shared.addFavoriteSplit(pair, as: PinnedSplit(left: pair[0].id, right: pair[1].id), in: profile)
                    for tile in sidebar.favorites.subviews.compactMap({ $0 as? FavoriteTile }) { tile.alphaValue = 1 }
                }
                if item.name == "narrow" { root.sidebarWidth = Tokens.Metric.sidebarMinWidth }
                root.setSidebarForm(.folded, animated: false)
                try await drawPage(in: controller, dark: item.dark)
                try await restAndWidened(controller, name: "head-\(item.name)", onRight: item.arguments["sidebarOnRight"] != nil, full: item.name.hasPrefix("fullscreen"),
                                         host: item.name == "long-host" ? "https://a-very-long-subdomain.of-some-company.example-website.com/" : "https://google.com/")
                #expect(root.debugWidenedLine.debugPieces.isEmpty, "\(item.name): no line beside a page that has drawn")
            }
        }
    }

    /// The widened column's edge over the space's surface (#1010): the certificate page with Details open, its words
    /// running under the sidebar, a page still loading, the empty card, and a drawn page, which has none; light, dark,
    /// coral, on the right, and on clear glass over a busy window. As the window server composites them, shadow and glass
    /// and all, off every display: icons-edge-<look>-<page>-<rest|widened>.
    @Test(.enabled(if: StayBehind.showsWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1"))
    func edgeShots() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), restore = try allowOffscreenWindows()
        defer { restore() }
        let looks: [(name: String, dark: Bool, color: SpaceColor?, onRight: Bool, glass: Bool)] = [
            ("light", false, nil, false, false), ("dark", true, nil, false, false), ("coral", false, .coral, false, false),
            ("right", false, nil, true, false), ("glass-light", false, nil, false, true), ("glass-dark", true, nil, false, true),
        ]
        for look in looks {
            for page in ["error", "loading", "empty", "drawn"] {
                try await stateWindow(dark: look.dark, width: 720, arguments: look.onRight ? ["sidebarOnRight": true] : [:], color: look.color) { controller, _ in
                    let root = controller.root, sidebar = controller.sidebar, window = try #require(controller.window), manager = controller.tabManager
                    var space = try #require(Library.shared.spaces.first)
                    if page == "empty" { space = Library.shared.addSpace(name: "Empty", color: space.color) }
                    space.translucency = look.glass ? 1 : nil
                    space.clearGlass = look.glass
                    space.appearance = look.dark ? "dark" : "light"
                    Library.shared.setLook(space)
                    let behind = NSWindow(contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
                    behind.isReleasedWhenClosed = false
                    behind.contentView = BusyBackdrop()
                    defer { behind.close() }
                    window.orderFront(nil)
                    behind.order(.below, relativeTo: window.windowNumber)
                    let far = NSPoint(x: (NSScreen.screens.map(\.frame.minX).min() ?? 0) - 3000, y: 200)
                    window.setFrameOrigin(far)
                    behind.setFrameOrigin(NSPoint(x: far.x - 40, y: far.y - 40))
                    try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) && !$0.frame.intersects(behind.frame) })
                    StayBehind.reveal(behind)
                    StayBehind.reveal(window)
                    root.setSidebarForm(.folded, animated: false)
                    switch page {
                    case "error": try await certificatePage(in: controller)
                    case "drawn": try await drawPage(in: controller, dark: look.dark)
                    case "loading": _ = manager.newTab(url: address.appendingPathComponent("d0e8ff/never"), select: true)
                    default:
                        manager.switchToSpace(space.id)
                        try await until { root.isEmpty }
                    }
                    try await Task.sleep(for: .milliseconds(800))
                    if page == "empty" {
                        // Off every display WebKit lets the served mark go within a second: the native one, for the picture.
                        func hide(_ view: NSView) { if view is BlankPageView { view.isHidden = true } else { view.subviews.forEach(hide) } }
                        hide(root.card)
                        root.emptyHint.alphaValue = 1
                    }
                    try #require(root.card.showsFrame == (page == "empty"), "\(look.name) \(page)")
                    for widened in [false, true] {
                        if widened { out(root) }
                        pump(1)
                        sidebar.backButton.isEnabled = true
                        StayBehind.reveal(window)
                        pump(0.3)
                        #expect(root.debugWidenedLine.debugPieces.count == (widened && page == "empty" ? 1 : 0), "\(look.name) \(page)")
                        let rep = try Self.picture(of: [window, behind])
                        let scale = CGFloat(rep.pixelsWide) / (window.frame.width + 80)
                        let crop = CGRect(x: 40 * scale, y: 40 * scale, width: root.bounds.width * scale, height: root.bounds.height * scale)
                        try save(NSBitmapImageRep(cgImage: try #require(rep.cgImage?.cropping(to: crop))), "edge-\(look.name)-\(page)-\(widened ? "widened" : "rest")")
                    }
                    root.debugEdgePointer(nil)
                }
            }
        }
    }

    /// The card of a page with nothing to show yet beside the page loaded and the error page (#1029), as the window server
    /// composites them over a busy window, off every display: icons-load-<look>-<state>.
    @Test(.enabled(if: StayBehind.showsWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1"))
    func loadShots() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), restore = try allowOffscreenWindows()
        defer { restore(); LoadingCardView.debugName = nil }
        let looks: [(name: String, dark: Bool, color: SpaceColor, glass: Bool, arguments: [String: Any], states: [String])] = [
            ("glass-light", false, .slate, true, [:], ["soon", "named", "globe", "long", "error", "loaded", "widened", "widened-loaded", "split"]),
            ("glass-dark", true, .slate, true, [:], ["soon", "named", "globe", "long", "error", "loaded", "widened", "widened-loaded", "split"]),
            ("coral", false, .coral, false, [:], ["named", "error", "loaded"]), ("navy", true, .navy, false, [:], ["named", "error", "loaded"]),
            ("neutral-light", false, .snow, false, [:], ["named", "error", "loaded"]), ("neutral-dark", true, .graphite, false, [:], ["named", "error", "loaded"]),
            ("bar-light", false, .slate, true, ["addressBarPlace": "always"], ["named", "error", "loaded", "split"]),
            ("bar-dark", true, .azure, true, ["addressBarPlace": "always"], ["named", "error", "loaded"]),
        ]
        for look in looks {
            for state in look.states {
                try await stateWindow(dark: look.dark, width: 1000, arguments: look.arguments, color: look.color) { controller, _ in
                    let root = controller.root, window = try #require(controller.window), manager = controller.tabManager
                    var space = try #require(Library.shared.spaces.first)
                    space.translucency = look.glass ? 1 : nil
                    space.clearGlass = look.glass
                    space.appearance = look.dark ? "dark" : "light"
                    Library.shared.setLook(space)
                    let behind = NSWindow(contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
                    behind.isReleasedWhenClosed = false
                    behind.contentView = BusyBackdrop()
                    defer { behind.close() }
                    window.orderFront(nil)
                    behind.order(.below, relativeTo: window.windowNumber)
                    let far = NSPoint(x: (NSScreen.screens.map(\.frame.minX).min() ?? 0) - 3000, y: 200)
                    window.setFrameOrigin(far)
                    behind.setFrameOrigin(NSPoint(x: far.x - 40, y: far.y - 40))
                    try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) && !$0.frame.intersects(behind.frame) })
                    StayBehind.reveal(behind)
                    StayBehind.reveal(window)
                    LoadingCardView.debugName = "google.com"
                    if state.hasPrefix("widened") { root.setSidebarForm(.folded, animated: false) }
                    if state == "error" {
                        try await certificatePage(in: controller)
                    } else if state.hasSuffix("loaded") {
                        try await drawPage(in: controller, dark: look.dark)
                    } else {
                        let tab = manager.newTab(url: address.appendingPathComponent("d0e8ff/never"), select: true)
                        tab.debugUseFavicon(state == "globe" ? nil : siteIcon("G", .systemBlue))
                        if state == "split" {
                            let other = manager.newTab(url: address.appendingPathComponent("ffe0c0/never"), select: false)
                            other.debugUseFavicon(nil)
                            manager.makeSplit(tab, with: other)
                            manager.select(tab)
                        }
                        try await Task.sleep(for: .milliseconds(state == "soon" ? 200 : state == "long" ? 8600 : 1000))
                    }
                    if state.hasPrefix("widened") { out(root) }
                    if state != "soon" { pump(0.6) }
                    StayBehind.reveal(window)
                    if state != "soon" { pump(0.3) }
                    if let card = root.card.debugLoadingCard, !card.isHidden {
                        let all = root.card.debugLoadingCard.map { $0.convert($0.debugIconFrame.union($0.debugNameFrame), to: root) } ?? .zero
                        print("LOAD \(look.name) \(state): stage \(card.debugStage) block \(all) in \(root.card.frame) top \(root.card.pageTop)")
                    }
                    let rep = try Self.picture(of: [window, behind])
                    let scale = CGFloat(rep.pixelsWide) / (window.frame.width + 80)
                    let crop = CGRect(x: 40 * scale, y: 40 * scale, width: root.bounds.width * scale, height: root.bounds.height * scale)
                    try save(NSBitmapImageRep(cgImage: try #require(rep.cgImage?.cropping(to: crop))), "load-\(look.name)-\(state)")
                    root.debugEdgePointer(nil)
                }
            }
        }
    }

    /// The loading card in a small pane, in a window half way through a space swipe and as it lands, with Increase
    /// Contrast, and in Zigzag Mini (#1029): icons-load-<state>.
    @Test(.enabled(if: StayBehind.showsWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1"))
    func loadPlacesShots() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), restore = try allowOffscreenWindows()
        defer { restore(); LoadingCardView.debugName = nil; Tokens.Contrast.debugOverride = nil }
        let far = NSPoint(x: (NSScreen.screens.map(\.frame.minX).min() ?? 0) - 3000, y: 200)
        /// `window` over a busy one, off every display, as the window server composites them.
        func shoot(_ window: NSWindow, _ name: String) throws {
            let behind = NSWindow(contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
            behind.isReleasedWhenClosed = false
            behind.contentView = BusyBackdrop()
            defer { behind.close() }
            window.orderFront(nil)
            window.setFrameOrigin(far)
            behind.setFrameOrigin(NSPoint(x: far.x - 40, y: far.y - 40))
            behind.order(.below, relativeTo: window.windowNumber)
            try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) && !$0.frame.intersects(behind.frame) })
            StayBehind.reveal(behind)
            StayBehind.reveal(window)
            pump(0.9)
            let rep = try Self.picture(of: [window, behind]), scale = CGFloat(rep.pixelsWide) / (window.frame.width + 80)
            let crop = CGRect(x: 40 * scale, y: 40 * scale, width: window.frame.width * scale, height: window.frame.height * scale)
            try save(NSBitmapImageRep(cgImage: try #require(rep.cgImage?.cropping(to: crop))), "load-\(name)")
        }
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for state in ["small", "swipe", "contrast"] {
                Tokens.Contrast.debugOverride = state == "contrast" ? true : nil
                defer { Tokens.Contrast.debugOverride = nil }
                try await stateWindow(dark: dark, width: state == "small" ? 500 : 1000, color: state == "contrast" ? (dark ? .navy : .coral) : .slate) { controller, _ in
                    let root = controller.root, window = try #require(controller.window), manager = controller.tabManager
                    var space = try #require(Library.shared.spaces.first)
                    if state != "contrast" { (space.translucency, space.clearGlass) = (1, true) }
                    space.appearance = look
                    Library.shared.setLook(space)
                    LoadingCardView.debugName = "google.com"
                    let tab = manager.newTab(url: address.appendingPathComponent("d0e8ff/never"), select: state != "swipe")
                    tab.debugUseFavicon(siteIcon("G", .systemBlue))
                    switch state {
                    case "small":
                        let other = manager.newTab(url: address.appendingPathComponent("ffe0c0/never"), select: false)
                        other.debugUseFavicon(nil)
                        manager.makeSplit(tab, with: other)
                        manager.select(tab)
                        try await Task.sleep(for: .milliseconds(800))
                    case "swipe":
                        manager.select(tab)
                        try await Task.sleep(for: .milliseconds(800))
                        var work = Library.shared.addSpace(name: "Work", color: dark ? .azure : .coral)
                        work.appearance = look
                        Library.shared.setLook(work)
                        work = try #require(Library.shared.space(work.id))
                        let late = Tab(url: address.appendingPathComponent("ffe0c0/never"), title: "Late", spaceID: work.id)
                        late.debugUseFavicon(siteIcon("L", .systemOrange))
                        manager.adopt([late], in: work.id)
                        late.ensureWebView()
                        late.debugWaited(2)
                        root.slidePages(share: 0.5, side: -1, incoming: late, of: work)
                        try shoot(window, "swipe-mid-\(look)")
                        root.restPages()
                        manager.switchToSpace(work.id)
                        manager.select(late)
                        root.layoutSubtreeIfNeeded()
                        try shoot(window, "swipe-landed-\(look)")
                        return
                    default: try await Task.sleep(for: .milliseconds(800))
                    }
                    for card in root.paneCards where !card.isHidden {
                        if let said = card.debugLoadingCard { print("LOAD \(state) \(look): \(said.debugStage) \(said.debugWords) icon \(said.debugIconFrame) in \(said.bounds.size) top \(card.pageTop)") }
                    }
                    try shoot(window, "\(state)-\(look)")
                }
            }
            let kept = NSApp.appearance
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            defer { NSApp.appearance = kept }
            LoadingCardView.debugName = "google.com"
            let mini = MiniWindowController.open(url: address.appendingPathComponent("d0e8ff/never"))
            defer { mini.window?.close() }
            mini.tab.debugUseFavicon(siteIcon("G", .systemBlue))
            try await Task.sleep(for: .milliseconds(800))
            let said = try #require(mini.root.card.debugLoadingCard)
            print("LOAD mini \(look): \(said.debugStage) \(said.debugWords) icon \(said.debugIconFrame) in \(said.bounds.size)")
            try shoot(try #require(mini.window), "mini-\(look)")
        }
    }

    /// The way back frame by frame, at rest part of its time, light and dark and on the right (#1010):
    /// icons-tuck-<look>-<n>. Each name fades ahead of the edge, gone before it gets there, and the fills end round,
    /// an inset short of it.
    @Test func tuckStrips() async throws {
        let steps: [CGFloat] = [0, 0.05, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 1]
        for (look, dark, onRight) in [("light", false, false), ("dark", true, false), ("right", false, true)] {
            try await stateWindow(dark: dark, arguments: onRight ? ["sidebarOnRight": true] : [:]) { controller, shot in
                let root = controller.root, sidebar = controller.sidebar
                root.setSidebarForm(.folded, animated: false)
                _ = try shot("tuck-\(look)-rest")
                out(root)
                pump(0.6)
                let names = sidebar.debugWidenedParts.names, drawn = sidebar.debugNameExtents.map { root.convert($0.frame, from: sidebar) }
                try #require(!names.isEmpty && drawn.count == names.count)
                for (n, progress) in steps.enumerated() {
                    root.debugTuck(progress: progress)
                    _ = try shot("tuck-\(look)-\(n)")
                    let wide = onRight ? root.floatingFrame.minX : root.floatingFrame.maxX, column = onRight ? root.columnFrame.minX : root.columnFrame.maxX
                    let edge = wide + (column - wide) * Tokens.Motion.columnTuck.progress(at: progress)
                    for (name, frame) in zip(names, drawn) {
                        if onRight ? edge > frame.minX : edge < frame.maxX { #expect(name.alphaValue == 0, "\(look) \(progress): \(frame) cut at \(edge)") }
                    }
                    if progress >= SidebarView.nameFade { #expect(names.allSatisfy { $0.alphaValue == 0 }, "\(look) \(progress)") }
                }
                root.debugTuck(progress: nil)
                #expect(names.allSatisfy { $0.alphaValue > 0 } || names.contains { $0.alphaValue == 1 })
                back(root)
                pump(0.6)
            }
        }
    }

    /// The column's spacing (#1028), at rest and widened, light and dark, with a split favorite and a split tab:
    /// icons-spacing-<rest|widened>-<look>-crop, the column's side of the window. Every icon is a row's pitch from the
    /// next; the pitches are measured from the frames and printed.
    @Test func spacingShots() async throws {
        for dark in [false, true] {
            try await stateWindow(dark: dark, height: 760) { controller, shot in
                let root = controller.root, sidebar = controller.sidebar, look = dark ? "dark" : "light"
                let pair = ["Photos", "Drive"].map { Bookmark(url: URL(string: "http://\($0.lowercased()).test/")!, title: $0) }
                FaviconStore.shared.remember(siteIcon("P", .systemPurple), for: pair[0].url)
                FaviconStore.shared.remember(siteIcon("D", .systemTeal), for: pair[1].url)
                Library.shared.addFavoriteSplit(pair, as: PinnedSplit(left: pair[0].id, right: pair[1].id), in: Library.shared.profileID(ofSpace: Library.shared.spaces[0].id))
                // A tile added to a shown grid fades in on the main queue's next turn, which a test on that queue
                // never gives it: in sight now, as it is a moment later in the app.
                for tile in sidebar.favorites.subviews.compactMap({ $0 as? FavoriteTile }) { tile.alphaValue = 1 }
                root.setSidebarForm(.folded, animated: false)
                for widened in [false, true] {
                    if widened { out(root) }
                    let state = widened ? "widened" : "rest"
                    let rep = try shot("spacing-\(state)-\(look)")
                    let width = (widened ? root.sidebarWidth : root.columnFrame.width) + 24
                    if let cg = rep.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: width * 2, height: root.bounds.height * 2)) {
                        try save(NSBitmapImageRep(cgImage: cg), "spacing-\(state)-\(look)-crop")
                    }
                    let split = try #require(sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.first { $0.pageCount == 2 })
                    #expect(split.alphaValue == 1 && split.pageIcons.prefix(2).allSatisfy { !$0.isHidden && $0.image != nil }, "the split favorite draws its pages")
                    let icons = (sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.flatMap { tile in tile.pageIcons.prefix(tile.pageCount) }
                        + sidebar.list.subviews.compactMap { $0 as? TabRowView }.filter { !$0.isHidden }.flatMap { $0.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden } })
                        .map { $0.convert($0.bounds, to: nil).midY }.sorted(by: >)
                    print("SPACING \(state) \(look): icon pitches \(zip(icons, icons.dropFirst()).map { $0 - $1 })")
                }
                back(root)
                pump(0.4)
            }
        }
    }

    /// The widening frame by frame, its edge at rest part of the way, light and dark, over a plain page and a busy one
    /// (#1010): icons-strip-<page>-<look>-<n>. The surface never changes: the column's ground is the same pixel at
    /// rest, on every frame and widened, the widened sidebar's ground past the column is that same pixel as soon as the
    /// edge has passed, and no glass or other view is made, shown or hidden on the way.
    @Test func widenStrips() async throws {
        let steps: [CGFloat] = [0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1]
        for dark in [false, true] {
            for busy in [false, true] {
                // Tall enough for a clear line under the tiles, a row's pitch apart (#1028).
                try await stateWindow(dark: dark, height: 760) { controller, shot in
                    let root = controller.root, container = root.sidebarContainer
                    if busy {
                        // A page of hard stripes under the edge, so anything of it through the sidebar would show.
                        let stripes = NSView(frame: root.paneCards[0].bounds)
                        stripes.autoresizingMask = [.width, .height]
                        stripes.wantsLayer = true
                        stripes.layer?.backgroundColor = NSColor(patternImage: NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
                            NSColor.systemRed.setFill(); rect.fill()
                            NSColor.systemYellow.setFill(); NSRect(x: 0, y: 0, width: 12, height: 24).fill()
                            return true
                        }).cgColor
                        root.paneCards[0].addSubview(stripes)
                    }
                    let name = "strip-\(busy ? "busy" : "plain")-\(dark ? "dark" : "light")"
                    root.setSidebarForm(.folded, animated: false)
                    let rested = try shot("\(name)-rest")
                    let views = root.subviews.count
                    @MainActor func effects() -> [Bool] { container.debugEffectViews.map { $0.1.isHidden } + [container.isFloating] }
                    let glass = effects()
                    out(root)
                    pump(0.6)
                    // A clear line across the column and the widened sidebar: below the tiles, above the foot.
                    let y = Int((root.bounds.height - 150) * 2)
                    @MainActor func color(_ rep: NSBitmapImageRep, _ x: CGFloat) -> [Int] {
                        guard let c = rep.colorAt(x: Int(x * 2), y: y) else { return [] }
                        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 255).rounded()) }
                    }
                    let column = Tokens.Sidebar.foldedWidth, wide = root.sidebarWidth
                    let ground = color(rested, column / 2)
                    try #require(!ground.isEmpty)
                    /// The same ground: its grain apart, and as see-through.
                    func same(_ a: [Int], _ b: [Int]) -> Bool { a.count == 4 && b.count == 4 && zip(a, b).allSatisfy { abs($0 - $1) <= 6 } }
                    for (n, progress) in steps.enumerated() {
                        root.debugWiden(progress: progress)
                        let frame = try shot("\(name)-\(n)")
                        let edge = column + (wide - column) * progress
                        // The column's own ground: the very pixel it was at rest.
                        for x in stride(from: CGFloat(4), to: column - 2, by: 6) { #expect(color(frame, x) == color(rested, x), "\(name) \(progress) at \(x): \(color(frame, x)) \(color(rested, x))") }
                        // Past the column, up to the edge: the same ground, nothing of the page through it.
                        for x in stride(from: column + 4, to: edge - 14, by: 10) { #expect(same(color(frame, x), ground), "\(name) \(progress) at \(x): \(color(frame, x)) \(ground)") }
                        // Nothing made, shown or hidden for it.
                        #expect(root.subviews.count == views && effects() == glass, "\(name) \(progress)")
                    }
                    back(root)
                    pump(0.6)
                    let back = try shot("\(name)-back")
                    for x in stride(from: CGFloat(4), to: column - 2, by: 6) { #expect(color(back, x) == color(rested, x)) }
                    #expect(root.subviews.count == views && effects() == glass && root.paneCards[0].layer?.mask == nil)
                }
            }
        }
    }
}
