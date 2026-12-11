import AppKit
import Testing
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
                // Under the pointer: its row peeks out, with its ×.
                if let tile = controller.sidebar.list.row(for: tabs[1]) {
                    controller.sidebar.foldedPointer(at: tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil))
                    controller.sidebar.shownPeek?.row.layoutSubtreeIfNeeded()
                }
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
                // One rhythm down the column: a row's gap between tiles, a section's break (a hairline between)
                // from the buttons to the first tile and between sections.
                let listed = sidebar.list.subviews.compactMap { $0 as? SidebarRowView }.filter { !$0.isHidden && $0.frame.height > 0 }
                    .map { sidebar.convert($0.frame, from: sidebar.list) }.sorted { $0.minY < $1.minY }
                let column = favorites + listed
                let gaps = zip(column, column.dropFirst()).map { $1.minY - $0.maxY }
                #expect(gaps == [2, 2, Tokens.Sidebar.foldedBreak, 2, Tokens.Sidebar.foldedBreak, 2, 2, 2], "\(name): gaps \(gaps)")
                if sidebar.holdsAddress {
                    let buttons = [sidebar.sidebarButton] + sidebar.addressButtons
                    #expect(Set(zip(buttons, buttons.dropFirst()).map { $1.frame.minY - $0.frame.minY }) == [Tokens.Sidebar.button], "\(name): buttons")
                    #expect(column[0].minY - buttons[3].frame.maxY == Tokens.Sidebar.foldedBreak, "\(name): buttons to tiles")
                }
                // The space you're in on a tile like the others.
                let key = sidebar.convert(sidebar.foldedSpaceButton.bounds, from: sidebar.foldedSpaceButton)
                #expect(key.width == side && key.height == side && key.minX == Tokens.Sidebar.edge, "\(name): space key \(key)")
                // The page's card starts at the column's edge.
                let card = root.cardFrame
                if layout == "right" { #expect(card.maxX <= root.bounds.maxX - Tokens.Sidebar.foldedWidth, "\(name): card \(card)") }
                else { #expect(card.minX >= Tokens.Sidebar.foldedWidth, "\(name): card \(card)") }
                root.debugFullScreen = nil
            }
        }
    }

    /// The hover card out beside the column, left and right, light and dark: written as icons-card-<side>-<look>.
    @Test func hoverCardShots() async throws {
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
                let tile = try #require(controller.sidebar.list.row(for: tabs[1]))
                controller.sidebar.foldedPointer(at: tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil))
                let row = try #require(controller.sidebar.shownPeek?.row)
                controller.previews.debugRow = row
                row.hoverChanged?(true)
                try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay + 0.4))
                #expect(controller.previews.isShowing)
                let content = try #require(controller.window?.contentView)
                try save(try render(content), "card-\(onRight ? "right" : "left")-\(dark ? "dark" : "light")")
                controller.previews.hide()
                controller.previews.debugRow = nil
            }
        }
    }

    /// The space key's menu, light and dark, the space you're in checked, one space with an icon and one without:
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
        let tile = try #require(folders.sidebar.list.row(forFolder: folder.id))
        folders.sidebar.foldedPointer(at: tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil))
        let row = try #require(folders.sidebar.shownPeek?.row)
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

    /// Each kind of tile's peeking row under the full sidebar's own row for it, light and dark: icons-peeks-<look>.
    /// The full row on top, the folded column with the row peeking below it.
    @Test func peekShots() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsShots.peeks")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsShots.peeks"); BrowserRootView.defaults = kept }
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["addressBarPlace"] = "off"
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        let profile = Library.shared.profileID(ofSpace: space)
        FaviconStore.shared.remember(siteIcon("M", .systemBlue), for: URL(string: "http://mail.test/")!)
        FaviconStore.shared.remember(siteIcon("D", .systemIndigo), for: URL(string: "http://docs.test/")!)
        _ = Library.shared.addFavorite(url: URL(string: "http://mail.test/")!, title: "Mail", in: profile)
        let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://docs.test/")!, title: "Docs", to: space))
        let filed = try #require(Library.shared.addBookmark(url: URL(string: "http://read.test/")!, title: "Later", to: space))
        let folder = try #require(Library.shared.addFolder(named: "Reading", with: [filed.id], in: space))
        Library.shared.setFolderOpen(folder.id, false)
        for dark in [false, true] {
            let look = NSApp.appearance
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            defer { NSApp.appearance = look }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            func tab(_ title: String, _ icon: NSImage) -> Tab {
                let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: title)
                tab.debugUseFavicon(icon)
                return tab
            }
            let apple = tab("Apple", siteIcon("A", .darkGray)), github = tab("GitHub · Claude Code session in a long window title", siteIcon("G", .black))
            manager.makeSplit(apple, with: github)
            let group = [tab("Maps", siteIcon("P", .systemGreen)), tab("Music", siteIcon("M", .systemPink)), tab("Photos", siteIcon("F", .systemOrange))]
            manager.makeGroup(group, shape: TileShape(regions: [.left, .topRight, .bottomRight]))
            let long = tab("A page whose title runs on far longer than any sidebar row could ever show at once", siteIcon("L", .systemPurple))
            let playing = tab("Radio", siteIcon("R", .systemRed))
            playing.debugShowSound(playing: true, muted: false)
            let muted = tab("Video", siteIcon("V", .systemBrown))
            muted.debugShowSound(playing: true, muted: true)
            let parent = tab("Project", siteIcon("R", .systemTeal))
            let child = tab("Project notes", siteIcon("N", .systemYellow))
            manager.nest(child, deeper: true)
            manager.select(parent)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 900),
                                                     sidebarVisible: true, sidebarFolded: false)
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let root = controller.root, sidebar = controller.sidebar
            root.frame = NSRect(x: 0, y: 0, width: 1000, height: 900)
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            pump(0.4)
            let content = try #require(controller.window?.contentView)
            let kinds: [(String, () -> NSView?)] = [
                ("split", { sidebar.list.row(for: apple) }), ("group", { sidebar.list.row(for: group[0]) }),
                ("folder", { sidebar.list.row(forFolder: folder.id) }), ("pinned", { sidebar.list.row(forBookmark: pinned.id) }),
                ("favorite", { sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.first { $0.frame.width > 0 } }),
                ("nested", { sidebar.list.row(for: parent) }), ("long", { sidebar.list.row(for: long) }),
                ("playing", { sidebar.list.row(for: playing) }), ("muted", { sidebar.list.row(for: muted) }),
            ]
            // Titles too long for their place, each with its fade (a layer render leaves masks out, so it's read here).
            func cut(_ view: NSView) -> [String] {
                var found: [String] = []
                func walk(_ view: NSView) {
                    for sub in view.subviews where !sub.isHidden {
                        if let label = sub as? Label, label.bounds.width > 0, label.inkWidth > label.bounds.width - Label.inset * 2 + 0.5 {
                            found.append(label.stringValue + (label.layer?.mask == nil ? " (hard)" : ""))
                        }
                        walk(sub)
                    }
                }
                walk(view)
                return found.sorted()
            }
            var fullCuts: [String: [String]] = [:]
            let band: CGFloat = 44, wide = root.sidebarWidth + Tokens.Sidebar.foldedWidth + 24
            func crop(_ rep: NSBitmapImageRep, around y: CGFloat) -> CGImage? {
                let top = (content.bounds.height - y - band / 2) * 2
                return rep.cgImage?.cropping(to: CGRect(x: 0, y: top, width: wide * 2, height: band * 2))
            }
            // The full sidebar's rows, each as the pointer on it draws it.
            var full: [String: CGImage] = [:], fullWidths: [String: CGFloat] = [:]
            for (name, find) in kinds {
                guard let view = find() else { Issue.record("\(name): no row"); continue }
                (view as? SidebarRowView)?.isHovered = true
                view.layoutSubtreeIfNeeded()
                let at = view.convert(view.bounds, to: nil)
                fullWidths[name] = at.width
                fullCuts[name] = cut(view)
                #expect(!cut(view).contains { $0.hasSuffix("(hard)") }, "\(name): \(cut(view))")
                full[name] = crop(try render(content), around: at.midY)
                (view as? SidebarRowView)?.isHovered = false
            }
            root.setSidebarForm(.folded, animated: false)
            pump(0.4)
            root.layoutSubtreeIfNeeded()
            var folded: [String: CGImage] = [:]
            for (name, find) in kinds {
                guard let tile = find() else { Issue.record("\(name): no tile"); continue }
                let at = tile.convert(tile.bounds, to: nil)
                sidebar.foldedPointer(at: NSPoint(x: at.midX, y: at.midY))
                sidebar.shownPeek?.row.layoutSubtreeIfNeeded()
                pump(0.1)
                if let row = sidebar.shownPeek?.row {
                    let shown = row.convert(row.bounds, to: nil)
                    #expect(shown.width == fullWidths[name], "\(name): \(shown.width) against \(fullWidths[name] ?? 0)")
                    #expect(shown.minX >= sidebar.convert(sidebar.bounds, to: nil).maxX, "\(name): over the column")
                    #expect(cut(row) == fullCuts[name], "\(name): \(cut(row)) against \(fullCuts[name] ?? [])")
                    folded[name] = crop(try render(content), around: at.maxY - tile.bounds.width / 2)
                } else {
                    folded[name] = crop(try render(content), around: at.midY)
                }
                sidebar.hidePeek()
                sidebar.hideFoldedLabel()
            }
            // Pairs down the sheet: the full row, then its peek.
            let pairs = kinds.compactMap { name, _ in full[name].flatMap { a in folded[name].map { (a, $0) } } }
            let height = Int(band * 2) * pairs.count * 2 + 16 * pairs.count
            let sheet = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(wide * 2), pixelsHigh: height, bitsPerSample: 8,
                                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                      bytesPerRow: 0, bitsPerPixel: 0))
            let context = try #require(NSGraphicsContext(bitmapImageRep: sheet)).cgContext
            context.setFillColor(NSColor.gray.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: Int(wide * 2), height: height))
            var y = height
            for (a, b) in pairs {
                for image in [a, b] {
                    y -= image.height
                    context.draw(image, in: CGRect(x: 0, y: y, width: image.width, height: image.height))
                }
                y -= 16
            }
            try save(sheet, "peeks-\(dark ? "dark" : "light")")
        }
    }
}
