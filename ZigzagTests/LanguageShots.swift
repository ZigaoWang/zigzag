import AppKit
import Testing
@testable import Zigzag

/// Where LanguageShots writes, from ZIGZAG_LANGUAGE_SHOTS.
nonisolated private let languageShotsRoot: URL? = {
    guard let path = ProcessInfo.processInfo.environment["ZIGZAG_LANGUAGE_SHOTS"], !path.isEmpty else { return nil }
    return URL(fileURLWithPath: path)
}()

/// The same screens in the language of the run (ZIGZAG_TEST_LANGUAGE), drawn to ZIGZAG_LANGUAGE_SHOTS/<code>/ with one
/// set of file names for every language, beside each screen's words as text and any word cut off, for reading by eye.
/// Off unless ZIGZAG_LANGUAGE_SHOTS is set.
@MainActor @Suite(.serialized, .enabled(if: languageShotsRoot != nil))
struct LanguageShots {
    nonisolated static var root: URL? { languageShotsRoot }

    private static var folder: URL {
        let url = root!.appendingPathComponent(PseudoLocale.language ?? "en", isDirectory: true)
        try? FileManager.default.createDirectory(at: url.appendingPathComponent("text"), withIntermediateDirectories: true)
        return url
    }

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    /// The view drawn from its layer at 2x on a plain backdrop, its words to text/<name>.txt and what's cut off to
    /// cutoff/<name>.txt.
    private func shot(_ view: NSView, _ name: String, words under: NSView? = nil, cached: Bool = false) throws {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let size = view.bounds.size
        let scale: CGFloat = 2
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale))
        context.scaleBy(x: scale, y: scale)
        if !cached, let layer = view.layer {
            if layer.contentsAreFlipped() || view.isFlipped {
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
            }
            layer.render(in: context)
        } else {
            let cached = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: cached)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            cached.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
        }
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: Self.folder.appendingPathComponent(name + ".png"))
        let target = under ?? view
        func shown(_ v: NSView) -> Bool {
            var c: NSView? = v
            while let x = c, x !== target.superview { if x.isHidden || x.alphaValue == 0 { return false }; c = x.superview }
            return true
        }
        var words: [String] = []
        for v in Self.all(target) where shown(v) {
            if let field = v as? NSTextField, !field.stringValue.isEmpty { words.append((field.isEditable ? "[field] " : "") + field.stringValue) }
            if let field = v as? NSTextField, field.isEditable, !field.placeholderString.isNilOrEmpty { words.append("[placeholder] " + field.placeholderString!) }
            if let button = v as? NSButton, !button.title.isEmpty { words.append("[button] " + button.title) }
            if let tip = v.toolTip, !tip.isEmpty { words.append("[tooltip] " + tip) }
        }
        try words.joined(separator: "\n").write(to: Self.folder.appendingPathComponent("text/\(name).txt"), atomically: true, encoding: .utf8)
        let cut = PseudoLocalizedLayoutTests.cutOff(under: target, name, expectsWords: false) + Self.overlaps(under: target, shown: shown).map { "\(name): \($0)" }
        let cutFolder = Self.folder.appendingPathComponent("cutoff")
        try FileManager.default.createDirectory(at: cutFolder, withIntermediateDirectories: true)
        try cut.joined(separator: "\n").write(to: cutFolder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    }

    /// Words drawn into other words or into a control beside them, in target's coordinates.
    private static func overlaps(under target: NSView, shown: (NSView) -> Bool) -> [String] {
        let controls: [AnyClass] = [SlidingSwitch.self, IconButton.self, TextButton.self, ChoicePill.self, Checkbox.self, Toggle.self,
                                    DropdownButton.self, PillButton.self, TactileButton.self, TactileToggle.self, KeyCap.self, SplitPillButton.self]
        func isControl(_ v: NSView) -> Bool { controls.contains { v.isKind(of: $0) } || (v is NSControl && !(v is NSTextField)) }
        // Where a field's text is drawn, not its whole frame.
        func ink(_ field: NSTextField) -> NSRect {
            var r = field.bounds
            if let cell = field.cell {
                let oneLine = field.maximumNumberOfLines == 1 || field.usesSingleLineMode || !cell.wraps
                let size = cell.cellSize(forBounds: oneLine ? NSRect(x: 0, y: 0, width: 100_000, height: r.height) : NSRect(x: 0, y: 0, width: r.width, height: 100_000))
                let w = min(r.width, (field as? Label).map { $0.inkWidth + Label.inset * 2 } ?? size.width)
                let h = min(r.height, size.height)
                switch field.alignment {
                case .right: r.origin.x = r.maxX - w
                case .center: r.origin.x = r.midX - w / 2
                default: break
                }
                if !field.isFlipped { r.origin.y = r.maxY - h }
                r.size = NSSize(width: w, height: h)
            }
            return field.convert(r, to: target).insetBy(dx: Label.inset, dy: 2)
        }
        let views = all(target).filter(shown)
        let fields = views.compactMap { $0 as? NSTextField }.filter { !$0.stringValue.isEmpty && !$0.isEditable && !(($0 as? Label)?.fadesTail ?? false) }
        let others = views.filter(isControl)
        var found: [String] = []
        for (i, field) in fields.enumerated() {
            let a = ink(field)
            guard a.width > 0, a.height > 0 else { continue }
            for other in fields[(i + 1)...] where !other.isDescendant(of: field) && !field.isDescendant(of: other) {
                let b = ink(other)
                if a.intersects(b) { found.append("“\(field.stringValue)” runs into “\(other.stringValue)”") }
            }
            for control in others where !field.isDescendant(of: control) && !control.isDescendant(of: field) {
                let b = control.convert(control.bounds, to: target)
                if a.intersects(b) { found.append("“\(field.stringValue)” runs into a \(type(of: control))") }
            }
        }
        return found
    }

    private func controller(_ manager: TabManager, width: CGFloat = 1100, height: CGFloat = 720) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: width, height: height))
        controller.window?.appearance = NSAppearance(named: .aqua)
        controller.root.frame = NSRect(x: 0, y: 0, width: width, height: height)
        controller.root.layoutSubtreeIfNeeded()
        return controller
    }

    // MARK: - Settings

    @Test func settings() throws {
        for pane in SettingsPane.allCases {
            // Passwords only on the test vault, never the Mac's own.
            if pane == .passwords, !PasswordStore.isTestVault { continue }
            let width: CGFloat = 960
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: width, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: .aqua)
            let settings = SettingsView(pane: pane)
            settings.frame = NSRect(x: 0, y: 0, width: width, height: 900)
            window.contentView = settings
            settings.layoutSubtreeIfNeeded()
            settings.debugReadNow()
            pump([.extensions, .profiles, .privacy, .websiteData].contains(pane) ? 2.5 : 0.3)
            settings.layoutSubtreeIfNeeded()
            // Tall enough to show the whole pane.
            if let scroll = settings.debugScroll, let document = scroll.documentView {
                let height = max(900, document.frame.height + (settings.bounds.height - scroll.frame.height) + 40)
                window.setContentSize(NSSize(width: width, height: height))
                settings.frame = NSRect(x: 0, y: 0, width: width, height: height)
                settings.layoutSubtreeIfNeeded()
                pump(0.3)
                settings.layoutSubtreeIfNeeded()
            }
            try shot(settings, "settings-\(pane.rawValue)")
        }
    }

    /// Settings › Tabs › ⌃Tab switches to, its menu open (#746).
    @Test func controlTabMenu() throws {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 960, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        let settings = SettingsView(pane: .tabs)
        settings.frame = NSRect(x: 0, y: 0, width: 960, height: 900)
        window.contentView = settings
        settings.layoutSubtreeIfNeeded()
        settings.debugReadNow()
        pump(0.3)
        let menu = settings.debugControlTabOrder
        menu.scrollToVisible(menu.bounds)
        settings.layoutSubtreeIfNeeded()
        pump(0.3)
        menu.openMenu()
        pump(0.3)
        let panel = try #require(MenuPanel.current)
        try shot(panel, "settings-control-tab-menu")
        panel.close(animated: false)
    }

    // MARK: - Site Controls

    @Test func siteControls() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = controller(manager, width: 1000, height: 700)
        defer { controller.window?.close() }
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "GitHub", spaceID: space)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://github.com/")))
        for page in ["main", "morepage"] {
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 1100), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 1100))
            let panel = try #require(SitePanel.forTesting(tab: tab, controller: controller))
            defer { panel.close() }
            window.contentView?.addSubview(panel)
            panel.frame.origin = NSPoint(x: 40, y: 20)
            if page != "main" { panel.debugPage(page) }
            panel.layoutSubtreeIfNeeded()
            pump(0.3)
            panel.debugHover("none")
            try shot(panel, page == "main" ? "site-controls" : "site-controls-more")
        }
    }

    /// More for This Site on Slack, where User agent is Default (Safari 18.6) as on any site (#805).
    @Test func siteControlsOnSlack() throws {
        let suite = "zigzag-language-shots-ua-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = (SiteUserAgents.defaults, SiteUserAgents.installedSafari)
        SiteUserAgents.defaults = defaults
        SiteUserAgents.installedSafari = "18.6"
        defer {
            (SiteUserAgents.defaults, SiteUserAgents.installedSafari) = before
            defaults.removeScratchSuite(suite)
        }
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "Slack", spaceID: Library.shared.spaces[0].id)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://app.slack.com/client")))
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 900))
        let panel = try #require(SitePanel.forTesting(tab: tab))
        defer { panel.close() }
        window.contentView?.addSubview(panel)
        panel.frame.origin = NSPoint(x: 40, y: 20)
        panel.debugPage("morepage")
        panel.layoutSubtreeIfNeeded()
        pump(0.3)
        panel.debugHover("none")
        try shot(panel, "site-controls-slack")
        panel.debugRowMenu(SiteUserAgents.title)
        pump(0.3)
        if let menu = MenuPanel.current {
            try shot(menu, "site-controls-slack-user-agent-menu")
            menu.close(animated: false)
        }
    }

    // MARK: - Command bar, tab overview, downloads, space editor

    @Test func commandBar() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        for typed in ["settings", "split", "tab"] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = ["Quarterly planning notes", "Release checklist"].enumerated().map { i, title in
                Tab(url: URL(string: "https://example.com/tab/\(i)")!, title: title, spaceID: space)
            }
            manager.adopt(tabs, in: space)
            manager.select(tabs[0])
            let controller = controller(manager)
            defer { controller.window?.close() }
            controller.listNewTab()
            controller.commandBar.debugType(typed)
            pump(0.6)
            let panel = controller.commandBar.panelView
            panel.layoutSubtreeIfNeeded()
            let content = try #require(controller.window?.contentView)
            try shot(content, "command-bar-\(typed)", words: panel)
            controller.commandBar.dismiss()
        }
    }

    @Test func tabOverview() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        for i in 0..<5 { manager.select(manager.newTab(url: URL(string: "about:blank#\(i)"), spaceID: space)) }
        let controller = controller(manager)
        defer { controller.window?.close() }
        controller.desk.show()
        pump(1.0)
        let content = try #require(controller.window?.contentView)
        content.layoutSubtreeIfNeeded()
        // Its words only: the sidebar under it is out of sight.
        let desk = try #require(Self.all(content).first { $0 is DeskFrameView }?.superview)
        try shot(content, "tab-overview", words: desk)
        controller.desk.hide(openingTab: nil)
        pump(0.4)
    }

    @Test func downloadsPanel() throws {
        let space = Library.shared.spaces[0].id
        let files = FileManager.default.temporaryDirectory.appendingPathComponent("language-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: files) }
        var added: [DownloadItem] = []
        for (name, kb) in [("Quarterly report.pdf", 820), ("zigzag-0.10.1.dmg", 24_000), ("photo.jpg", 310)] {
            let file = files.appendingPathComponent(name)
            try Data(count: kb * 1024).write(to: file)
            let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugSetState(.finished, of: item)
            DownloadManager.shared.debugSetDestination(file, of: item)
            item.started = Date().addingTimeInterval(-600)
            DownloadManager.shared.debugInsert(item)
            added.append(item)
        }
        defer { added.forEach { DownloadManager.shared.debugRemove($0) } }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = controller(manager, width: 1000, height: 700)
        defer { controller.window?.close() }
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close() }
        pump(0.4)
        Self.all(panel).compactMap { $0 as? DownloadRowView }.first?.isHovered = true
        panel.layoutSubtreeIfNeeded()
        let holder = PanelPolishShots.frame(panel, dark: false)
        defer { holder.0.close() }
        try shot(holder.1, "downloads-panel", words: panel, cached: true)
    }

    @Test func spaceEditor() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = controller(manager, width: 1000, height: 900)
        defer { controller.window?.close() }
        let panel = SpaceEditorPanel(spaceID: space, controller: controller)
        let size = NSSize(width: SpaceEditorPanel.width, height: panel.contentHeight)
        let (window, host) = PanelPolishShots.host(size, dark: false)
        defer { window.close() }
        panel.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
        host.addSubview(panel)
        panel.layoutSubtreeIfNeeded()
        pump(0.2)
        try shot(host, "space-editor", words: panel)
    }

    // MARK: - Tour, quit

    @Test func tour() throws {
        let name = "LanguageShots.\(UUID().uuidString)"
        let saved = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: name)!
        defer {
            Tutorial.store.removeScratchSuite(name)
            Tutorial.store = saved
        }
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        Tutorial.restart()
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
        _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
        let controller = controller(manager)
        defer { controller.window?.close() }
        let content = try #require(controller.window?.contentView)
        var done: Set<String> = []
        for (i, task) in Tutorial.tasks.enumerated() {
            if task.id == "switch" { _ = Library.shared.addSpace(name: "Work") }
            Tutorial.done = done
            GuidedTour.start(in: controller)
            pump(1.0)
            let tour = try #require(GuidedTour.debugCurrent)
            try shot(content, "tour-step-\(i + 1)-\(task.id)", words: tour)
            done.insert(task.id)
        }
        // End the tour? from the first step.
        Tutorial.done = []
        GuidedTour.start(in: controller)
        pump(0.8)
        let tour = try #require(GuidedTour.debugCurrent)
        _ = (tour.debugEnd as? InteractiveView)?.accessibilityPerformPress()
        pump(0.6)
        #expect(tour.debugAsksToEnd)
        try shot(content, "tour-end-the-tour", words: tour)
        // The last card, after every step.
        Tutorial.done = Set(Tutorial.tasks.map(\.id).dropLast())
        GuidedTour.start(in: controller)
        pump(1.0)
        GuidedTour.debugCurrent?.skipShownStep()
        pump(1.0)
        let last = try #require(GuidedTour.debugCurrent)
        last.debugTick()
        try shot(content, "tour-last-card", words: last)
    }

    @Test func quitCard() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
        let controller = controller(manager)
        defer { controller.window?.close() }
        pump(0.4)
        let host = try #require(controller.window?.contentView)
        AppDelegate.askToQuit(in: host, downloading: 0) { _ in }
        pump(0.6)
        let sheet = try #require(host.subviews.last as? ConfirmSheet)
        try shot(host, "quit-card", words: sheet)
        AppDelegate.askToQuit(in: host, downloading: 2) { _ in }
        pump(0.6)
        if let downloading = host.subviews.last as? ConfirmSheet, downloading !== sheet {
            try shot(host, "quit-card-downloading", words: downloading)
        }
    }

    // MARK: - Mini player

    private static func video(playing: Bool) -> PageVideo {
        PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 640, height: 360), natural: CGSize(width: 1280, height: 720),
                  isPlaying: playing, time: 40, duration: 120)
    }

    @Test func miniPlayer() throws {
        // Floating, with the pointer on it.
        let size = MiniPlayerLayout.cardSize(aspect: 16.0 / 9, extent: 480, in: CGSize(width: 1400, height: 900))
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: size.width + 60, height: size.height + 60), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: size.width + 60, height: size.height + 60))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.white.cgColor
        window.contentView = content
        let card = MiniPlayerView(frame: NSRect(x: 30, y: 30, width: size.width, height: size.height))
        content.addSubview(card)
        card.siteName = "youtube.com"
        card.dockControl = .dock
        card.update(Self.video(playing: true))
        card.showsPicture = false
        card.debugHover(true)
        pump(0.2)
        try shot(content, "mini-player-floating")

        // Docked in the sidebar, with its row; then folded into a row offering Show Video.
        let space = Library.shared.spaces[0].id
        for folded in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
            let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Big Buck Bunny - YouTube")
            manager.select(first)
            let controller = controller(manager, width: 900, height: 760)
            defer { controller.window?.close() }
            pump(0.3)
            let sidebar = controller.sidebar, dock = sidebar.playerDock
            sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: folded ? .show : .undock))
            let docked = MiniPlayerView()
            docked.siteName = "youtube.com"
            docked.dockControl = .undock
            docked.update(Self.video(playing: true))
            docked.showsPicture = false
            dock.tab = playing
            dock.isFolded = folded
            dock.adopt(docked)
            sidebar.dockChanged(animated: false)
            sidebar.layoutSubtreeIfNeeded()
            if !folded { docked.debugHover(true) }
            pump(0.3)
            let row = try #require(sidebar.nowPlayingCards.first { $0.tab === playing && !$0.isLeaving })
            Tokens.Motion.settle(row)
            row.alphaValue = 1
            try shot(try #require(controller.window?.contentView), folded ? "mini-player-row-show-video" : "mini-player-docked", words: sidebar)
        }
    }

    // MARK: - Notices

    @Test func notices() throws {
        let (window, host) = PanelPolishShots.host(NSSize(width: 640, height: 60), dark: false, margin: 0)
        defer { window.close() }
        Toast.show(String(localized: "This site may need a newer browser", comment: "Notice over a page that turned Zigzag away because its user agent is old. Its button opens the user agent menu."),
                   symbol: "safari",
                   action: (String(localized: "Site Controls", comment: "Name of the button by the address that opens the site panel: its tooltip and VoiceOver name."), {}),
                   duration: 60, over: host, area: host.bounds, announces: false)
        pump(0.5)
        try shot(host, "notice-refusal")
        Toast.hide(over: host)
    }

    // MARK: - Menus

    /// The menu bar's menus, and the sidebar's tab and space menus, as text: menus can't be drawn in the test host.
    @Test func menus() throws {
        func dump(_ menu: NSMenu, depth: Int, into lines: inout [String]) {
            for item in menu.items {
                if item.isSeparatorItem { lines.append(String(repeating: "  ", count: depth) + "—"); continue }
                lines.append(String(repeating: "  ", count: depth) + item.title)
                if let sub = item.submenu { dump(sub, depth: depth + 1, into: &lines) }
            }
        }
        var lines: [String] = []
        for item in MainMenu.build().items {
            lines.append("# " + item.title + (item.submenu.map { " (" + $0.title + ")" } ?? ""))
            if let sub = item.submenu { dump(sub, depth: 1, into: &lines) }
        }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub"))
        let controller = controller(manager)
        defer { controller.window?.close() }
        if let tab = manager.selectedTab {
            lines.append("# sidebar tab menu")
            dump(SidebarMenus.tabMenu(for: tab, controller: controller), depth: 1, into: &lines)
        }
        lines.append("# sidebar space menu")
        dump(SidebarMenus.spaceMenu(for: manager.currentSpaceID, controller: controller), depth: 1, into: &lines)
        try lines.joined(separator: "\n").write(to: Self.folder.appendingPathComponent("menus.txt"), atomically: true, encoding: .utf8)
    }
}

private extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool { self?.isEmpty ?? true }
}
