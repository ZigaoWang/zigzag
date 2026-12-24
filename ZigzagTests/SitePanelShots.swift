import AppKit
import Testing
@testable import Zigzag

/// Site Controls, a drawn menu and the downloads panel, light and dark, with a hovered top button and last row:
/// pictures drawn from their layers to build/test-logs/shots, and their spacing measured. A wash that meets the
/// panel's edges sits the same distance from each, its corner concentric with the panel's; This Site's rows keep one
/// pitch, one left edge and one right edge.
@MainActor @Suite(.serialized)
struct SitePanelShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func save(_ view: NSView, _ name: String) throws {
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
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("\(name).png"))
    }

    private func host(_ dark: Bool, size: NSSize = NSSize(width: 800, height: 900)) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSView(frame: NSRect(origin: .zero, size: size))
        return window
    }

    private func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }

    /// The wash's distances to the panel's edges.
    private func insets(_ r: NSRect, in panel: NSRect) -> (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        (r.minY - panel.minY, r.minX - panel.minX, panel.maxY - r.maxY, panel.maxX - r.maxX)
    }

    private func close(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.5) -> Bool { abs(a - b) <= tolerance }

    @Test func siteControls() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        // A page that shows github.com without loading it.
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "GitHub", spaceID: space)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://github.com/")))
        var light: SitePanel?
        for dark in [false, true] {
            let window = host(dark)
            defer { window.close() }
            let panel = try #require(SitePanel.forTesting(tab: tab, controller: controller))
            defer { if dark { panel.close() } }
            window.contentView?.addSubview(panel)
            panel.frame.origin = NSPoint(x: 40, y: 20)
            panel.layoutSubtreeIfNeeded()
            pump()
            let look = dark ? "dark" : "light"
            panel.debugHover("more")
            try save(panel, "sitepanel-more-\(look)")
            panel.debugHover("last")
            try save(panel, "sitepanel-last-\(look)")
            panel.debugHover("none")
            if !dark { light = panel }
        }
        let panel = try #require(light)
        defer { panel.close() }
        try checkSiteControls(panel)
    }

    /// A square icon in a color, with a letter, standing in for an extension's.
    private func icon(_ hue: CGFloat, _ letter: String) -> NSImage {
        NSImage(size: NSSize(width: 32, height: 32), flipped: false) { r in
            NSColor(hue: hue, saturation: 0.7, brightness: 0.85, alpha: 1).setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7).fill()
            let text = NSAttributedString(string: letter, attributes: [.font: NSFont.boldSystemFont(ofSize: 17), .foregroundColor: NSColor.white])
            let size = text.size()
            text.draw(at: NSPoint(x: (r.width - size.width) / 2, y: (r.height - size.height) / 2))
            return true
        }
    }

    private func fakeExtensions(_ count: Int) -> [SiteExtensionsSection.Item] {
        (0..<count).map { i in
            .init(id: "ext\(i)", name: "Extension \(i)", label: "Extension \(i)", icon: icon(CGFloat(i) / CGFloat(count), String(UnicodeScalar(65 + i)!)),
                  badge: i == 2 ? "3" : "", needsAttention: false, access: i == count - 1 ? .blocked : .runs, run: { _ in }, menu: { nil })
        }
    }

    /// The first page in the cases people meet: a plain site, one in another language, one allowed notifications, one
    /// in compatibility mode, and three or eight extensions; light and dark.
    @Test func siteControlsCases() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        let suite = "zigzag-site-panel-shots-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = (SitePermissions.defaults, SiteBoosts.defaults)
        SitePermissions.defaults = defaults
        SiteBoosts.defaults = defaults
        let keptOpen = SiteExtensionsSection.chosenOpen
        defer {
            (SitePermissions.defaults, SiteBoosts.defaults) = before
            SitePanel.debugExtensionItems = nil
            SitePanel.debugPinned = []
            SiteExtensionsSection.chosenOpen = keptOpen
            defaults.removeScratchSuite(suite)
        }
        SiteExtensionsSection.chosenOpen = true
        let url = try #require(URL(string: "https://github.com/"))
        let cases = ["plain", "foreign", "notifications", "compatibility", "ext3", "ext8"]
        var log: [String: Any] = [:]
        for name in cases {
            let tab = Tab(url: try #require(URL(string: "about:blank")), title: "GitHub", spaceID: space)
            tab.ensureWebView()
            tab.debugShow(url)
            SitePanel.debugExtensionItems = fakeExtensions(name == "ext3" ? 3 : 8)
            SitePanel.debugPinned = ["ext0", "ext2"]
            tab.debugForeignLanguage(name == "foreign" ? Locale.Language(identifier: "ja") : nil)
            SitePermissions.setChoice(name == "notifications" ? .allow : .ask, for: .notifications, origin: "https://github.com", profile: Profile.defaultID)
            SiteCompatibility.set(name == "compatibility", for: url)
            for dark in [false, true] {
                let window = host(dark, size: NSSize(width: 800, height: 1100))
                defer { window.close() }
                let panel = try #require(SitePanel.forTesting(tab: tab, controller: controller))
                defer { panel.close() }
                window.contentView?.addSubview(panel)
                panel.frame.origin = NSPoint(x: 40, y: 20)
                panel.layoutSubtreeIfNeeded()
                pump()
                panel.debugHover("none")
                try save(panel, "sitepanel-\(name)-\(dark ? "dark" : "light")")
                if !dark { log[name] = ["height": panel.frame.height, "extensions": panel.extensionsSection?.debugGeometry ?? [:]] }
                // The pages things moved to: More for This Site, and Permissions.
                if name == "plain" || name == "notifications" {
                    let page = name == "plain" ? "morepage" : "permissions"
                    panel.debugPage(page)
                    panel.layoutSubtreeIfNeeded()
                    pump()
                    try save(panel, "sitepanel-\(name)-\(page)-\(dark ? "dark" : "light")")
                }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: log, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: Self.shots.appendingPathComponent("sitepanel-cases.json"))
    }

    /// Zapped Elements with three on it, and with eight, when the page scrolls: Restore All stands apart from the list, its
    /// words in view.
    @Test func zappedElements() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        let suite = "zigzag-site-panel-zaps-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SiteBoosts.defaults
        SiteBoosts.defaults = defaults
        defer {
            SiteBoosts.defaults = before
            defaults.removeScratchSuite(suite)
        }
        // Its web view has loaded nothing, so the site is the one the tab says it shows.
        let tab = Tab(url: nil, title: "GitHub", spaceID: space)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://github.com/")))
        let zaps = ["#signup-banner", "aside.sponsors", "div.footer-promo", "#cookie-note", "nav.breadcrumbs", "section.trending", "div.survey", "main > a.back-to-top"]
        for count in [3, 8] {
            SiteBoosts.set(SiteBoost(zaps: Array(zaps.prefix(count))), forSite: "github.com")
            for dark in [false, true] {
                let window = host(dark)
                defer { window.close() }
                let panel = try #require(SitePanel.forTesting(tab: tab, controller: controller))
                defer { panel.close() }
                window.contentView?.addSubview(panel)
                panel.frame.origin = NSPoint(x: 40, y: 20)
                panel.debugPage("zapped")
                panel.layoutSubtreeIfNeeded()
                pump()
                try save(panel, "sitepanel-zapped-\(count)-\(dark ? "dark" : "light")")
                let shown = PanelPolishShots.all(panel).filter { !$0.isHiddenOrHasHiddenAncestor }
                let rows = shown.compactMap { $0 as? PanelRow }
                try #require(rows.count == count)
                let restore = try #require(shown.compactMap { $0 as? PanelLinkRow }.first { $0.debugTitle == SitePanel.restoreAllTitle })
                let action = restore.convert(restore.bounds, to: panel), last = rows[count - 1].convert(rows[count - 1].bounds, to: panel)
                #expect(close(action.minY - last.maxY, SitePanelSizing.actionGap), "\(count): \(action), \(last)")
                #expect(action.maxY - restore.bottomSlack <= panel.bounds.maxY, "\(count): Restore All \(action) in \(panel.bounds)")
            }
        }
    }

    /// More for This Site on Slack with an older Safari: User agent says the newest Safari, with its line under the name (#715).
    @Test func userAgentOnSlack() throws {
        let suite = "zigzag-site-panel-ua-shots-\(UUID().uuidString)"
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
        for dark in [false, true] {
            let window = host(dark)
            defer { window.close() }
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            window.contentView?.addSubview(panel)
            panel.frame.origin = NSPoint(x: 40, y: 20)
            panel.debugPage("morepage")
            panel.layoutSubtreeIfNeeded()
            pump()
            panel.debugHover("none")
            try save(panel, "sitepanel-useragent-slack-\(dark ? "dark" : "light")")
            panel.debugRowMenu(SiteUserAgents.title)
            pump()
            if let menu = MenuPanel.current {
                try save(menu, "sitepanel-useragent-slack-menu-\(dark ? "dark" : "light")")
                menu.close(animated: false)
            }
        }
    }

    private func checkSiteControls(_ panel: SitePanel) throws {
        let g = panel.debugGeometry
        let bounds = try #require(g["panel"] as? NSRect)
        let radius = try #require(g["radius"] as? CGFloat)
        let pad = try #require(g["pad"] as? CGFloat)
        var log: [String: Any] = [:]

        // The last row's wash: as far from the bottom as from the sides, its corner the panel's less that.
        let washes = try #require(g["washes"] as? [[String: Any]])
        let last = try #require(washes.last)
        let lastFrame = try #require(last["frame"] as? NSRect), lastRadius = try #require(last["radius"] as? CGFloat)
        let li = insets(lastFrame, in: bounds)
        log["lastRow"] = ["left": li.left, "right": li.right, "bottom": li.bottom, "radius": lastRadius]
        #expect(close(li.bottom, li.left) && close(li.left, li.right), "last row insets \(li)")
        #expect(close(lastRadius + li.left, radius), "last row radius \(lastRadius) + \(li.left) vs \(radius)")
        // Every wash on the same side insets as the last.
        for wash in washes {
            let f = try #require(wash["frame"] as? NSRect)
            #expect(close(f.minX, lastFrame.minX) && close(f.maxX, lastFrame.maxX), "wash \(f)")
            #expect(close(try #require(wash["radius"] as? CGFloat), lastRadius))
        }

        // ⋯: as far from the top as from the right, concentric.
        let more = try #require(g["more"] as? NSRect), moreRadius = try #require(g["moreRadius"] as? CGFloat)
        let mi = insets(more, in: bounds)
        log["more"] = ["top": mi.top, "right": mi.right, "radius": moreRadius]
        #expect(close(mi.top, mi.right), "more insets \(mi)")
        #expect(close(moreRadius + mi.top, radius), "more radius \(moreRadius) + \(mi.top) vs \(radius)")

        // The header: the icon on the text column, on the name's caps' center line.
        let icon = try #require(g["icon"] as? NSRect), name = try #require(g["name"] as? NSRect)
        log["header"] = ["iconX": icon.minX, "iconMidY": icon.midY, "nameCapsMidY": name.midY, "moreMidY": more.midY]
        #expect(close(icon.minX, pad))
        #expect(close(icon.midY, name.midY, 1))
        #expect(close(more.midY, name.midY, 1))

        // The connection, a subtitle of the name: its caps a step under the name's baseline.
        let caps = try #require(g["connectionCaps"] as? NSRect)
        log["connection"] = ["capsTop": caps.minY, "nameBaseline": name.maxY, "lockX": (g["connectionLock"] as? NSRect)?.minX ?? 0, "nameX": name.minX]
        #expect(close(caps.minY - name.maxY, Tokens.Space.x2), "subtitle gap \(caps.minY - name.maxY)")

        // This Site: one pitch, caps-centered names, one left and one right edge.
        let rows = try #require(g["rows"] as? [[String: Any]])
        let heading = try #require(g["heading"] as? NSRect)
        let tiles = try #require(g["tiles"] as? NSRect)
        var rowLog: [[String: Any]] = []
        var pitches: Set<CGFloat> = []
        var previous: NSRect?
        var rights: [CGFloat] = []
        for row in rows {
            let frame = try #require(row["frame"] as? NSRect), caps = try #require(row["caps"] as? NSRect)
            let control = try #require(row["control"] as? NSRect)
            let right = (row["ink"] as? NSRect)?.maxX ?? control.maxX
            rights.append(right)
            rowLog.append(["y": frame.minY, "height": frame.height, "capsX": caps.minX, "textMidY": ((row["text"] as? NSRect)?.midY ?? 0) - frame.minY, "right": right])
            if let previous { pitches.insert((frame.minY - previous.minY).rounded()) }
            previous = frame
            #expect(close(caps.minX, pad), "row caps x \(caps.minX)")
            #expect(close(right, bounds.width - pad), "row right \(right)")
            #expect(close(control.midY, frame.midY, 0.5), "control centered")
            let text = try #require(row["text"] as? NSRect)
            #expect(close(text.midY, frame.midY, 0.5), "text centered \(text.midY - frame.minY) in \(frame.height)")
        }
        log["rows"] = rowLog
        #expect(pitches.count <= 1, "pitches \(pitches)")
        #expect(close(heading.minX, pad))
        // The heading sits nearer the rows it names than the section above.
        let first = try #require(rows.first)
        let firstFrame = try #require(first["frame"] as? NSRect)
        let below = firstFrame.minY - heading.maxY, above = heading.minY - tiles.maxY
        log["heading"] = ["above": above, "belowToRowTop": below, "belowToCaps": (try #require(first["caps"] as? NSRect)).minY - heading.maxY]
        #expect(below >= Tokens.Space.x1 - 0.5, "heading to first row \(below)")
        #expect(below < above, "heading \(below) vs section gap \(above)")

        // The stepper: −, the percentage and + evenly apart.
        if let stepper = rows.compactMap({ $0["ink"] as? NSRect }).first, let parts = panel.debugStepperParts {
            let left = parts[1].minX - parts[0].maxX, right = parts[2].minX - parts[1].maxX
            log["stepper"] = ["left": left, "right": right, "inkMaxX": stepper.maxX]
            #expect(close(left, right), "stepper gaps \(left) \(right)")
        }
        let data = try JSONSerialization.data(withJSONObject: log, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: Self.shots.appendingPathComponent("sitepanel-geometry.json"))
    }

    /// The connection line: its lock where the name's text starts, as tall as the words' caps and on their baseline;
    /// hovered, a chevron after the words on their caps' middle; no wash.
    private func checkConnection(_ panel: SitePanel, hovered: Bool) throws {
        let g = panel.debugGeometry
        let name = try #require(g["name"] as? NSRect)
        let lock = try #require(g["connectionLock"] as? NSRect), caps = try #require(g["connectionCaps"] as? NSRect)
        #expect(close(lock.minX, name.minX), "lock x \(lock.minX) vs name \(name.minX)")
        #expect(close(lock.maxY, caps.maxY), "lock bottom \(lock.maxY) vs baseline \(caps.maxY)")
        #expect(abs(lock.height - caps.height) <= 1, "lock \(lock.height) vs caps \(caps.height)")
        #expect(caps.minX - lock.maxX > 2 && caps.minX - lock.maxX < Tokens.Space.x2, "lock to words \(caps.minX - lock.maxX)")
        let chevron = g["connectionChevron"] as? NSRect
        #expect((chevron != nil) == hovered)
        if let chevron {
            #expect(close(chevron.midY, caps.midY), "chevron \(chevron.midY) vs caps \(caps.midY)")
            #expect(close(chevron.minX - caps.maxX, caps.minX - lock.maxX, 1), "chevron gap \(chevron.minX - caps.maxX)")
        }
        let washes = try #require(g["washes"] as? [[String: Any]])
        let line = try #require(g["connection"] as? NSRect)
        #expect(!washes.contains { ($0["frame"] as? NSRect) == line })
    }

    /// The connection line, secure (resting and hovered) and not secure, light and dark: lined up the same way, the
    /// warning in its color with the open lock.
    @Test func connectionLine() throws {
        let space = Library.shared.spaces[0].id
        // No web view: nothing on the page is known to be insecure, and WebKit has no certificate to give.
        let secure = Tab(url: try #require(URL(string: "about:blank")), title: "Google", spaceID: space)
        secure.debugShow(try #require(URL(string: "https://google.com/")))
        let plain = Tab(url: try #require(URL(string: "about:blank")), title: "Example", spaceID: space)
        plain.debugShow(try #require(URL(string: "http://example.com/")))
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (tab, name) in [(secure, "connection"), (plain, "notsecure")] {
                let window = host(dark)
                defer { window.close() }
                let panel = try #require(SitePanel.forTesting(tab: tab))
                defer { panel.close() }
                window.contentView?.addSubview(panel)
                panel.frame.origin = NSPoint(x: 40, y: 20)
                panel.layoutSubtreeIfNeeded()
                pump()
                try save(panel, "sitepanel-\(name)-\(look)")
                try checkConnection(panel, hovered: false)
                guard tab === secure else { continue }
                #expect(panel.debugState["connection"] as? String == "Secure connection >")
                panel.debugHover("connection")
                try save(panel, "sitepanel-\(name)-hover-\(look)")
                try checkConnection(panel, hovered: true)
                panel.debugHover("none")
            }
        }
    }

    @Test func menuLastItem() throws {
        for dark in [false, true] {
            let window = host(dark, size: NSSize(width: 800, height: 600))
            defer { window.close() }
            let anchor = NSView(frame: NSRect(x: 200, y: 400, width: 26, height: 26))
            window.contentView?.addSubview(anchor)
            let entries: [MenuPanel.Entry] = ["New Tab", "New Folder", "New Space"].map { .item(MenuPanel.Item(title: $0, symbol: "plus") {}) }
            let menu = try #require(MenuPanel.show(entries, from: anchor, placement: .below))
            defer { menu.close(animated: false) }
            menu.debugHighlight(entries.count - 1)
            pump()
            try save(menu, "menu-last-\(dark ? "dark" : "light")")
            let g = menu.debugGeometry
            let bounds = try #require(g["panel"] as? NSRect), radius = try #require(g["radius"] as? CGFloat)
            let pill = try #require(g["highlight"] as? NSRect), pillRadius = try #require(g["highlightRadius"] as? CGFloat)
            let i = insets(pill, in: bounds)
            #expect(close(i.bottom, i.left) && close(i.left, i.right), "menu insets \(i)")
            #expect(close(pillRadius + i.left, radius))
            menu.debugHighlight(0)
            pump()
            try save(menu, "menu-first-\(dark ? "dark" : "light")")
            let top = insets(try #require(menu.debugGeometry["highlight"] as? NSRect), in: bounds)
            #expect(close(top.top, i.left), "menu first item \(top)")
        }
    }

    @Test func downloadsPanel() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close() }
        panel.layoutSubtreeIfNeeded()
        let g = panel.debugGeometry(hover: true)
        pump()
        try save(panel, "downloads-last-light")
        let bounds = try #require(g["panel"] as? NSRect), radius = try #require(g["radius"] as? CGFloat)
        let last = insets(try #require(g["last"] as? NSRect), in: bounds), lastRadius = try #require(g["lastRadius"] as? CGFloat)
        #expect(close(last.bottom, last.left) && close(last.left, last.right), "downloads insets \(last)")
        #expect(close(lastRadius + last.left, radius))
        let more = insets(try #require(g["more"] as? NSRect), in: bounds), moreRadius = try #require(g["moreRadius"] as? CGFloat)
        #expect(close(more.top, more.right))
        #expect(close(moreRadius + more.top, radius))
        _ = panel.debugGeometry(hover: false)
    }
}
