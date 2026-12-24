import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of Zigzag's floating panels and sheets, light and dark, with their margins measured: equal insets,
/// concentric corners, text centered by its capitals. Drawn from the views' layers, never captured from the screen;
/// written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct PanelPolishShots {
    static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    /// The view drawn at 2x on a plain backdrop, as `polish-<name>-<light|dark>.png`.
    static func save(_ view: NSView, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSColor(white: dark ? 0.16 : 0.9, alpha: 1).setFill()
        NSRect(origin: .zero, size: view.bounds.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: view.bounds.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        image.unlockFocus()
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent("polish-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// A flipped backdrop in a window of its own, `margin` around what goes in it.
    static func host(_ size: NSSize, dark: Bool, margin: CGFloat = 24) -> (NSWindow, NSView) {
        let host = PolishFlippedView(frame: NSRect(x: 0, y: 0, width: size.width + margin * 2, height: size.height + margin * 2))
        host.wantsLayer = true
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        return (window, host)
    }

    static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    /// The push buttons drawn with words, in every size.
    static func isTextButton(_ view: NSView) -> Bool {
        view is PillButton || view is TextButton || view is SplitPillButton.Segment || view is RestartPill
            || view is CaptureButton || view is ClearTabsButton || view is TactileButton || view is MiniOpenButton
            || (view as? MiniPlayerSiteButton)?.showsName == true
    }

    /// Every text button a shot shows is a capsule: its corners half its height.
    static func expectCapsuleButtons(in view: NSView, sourceLocation: SourceLocation = #_sourceLocation) {
        for button in all(view) where isTextButton(button) && !button.isHiddenOrHasHiddenAncestor && button.bounds.height > 0 {
            let radius = button.layer?.cornerRadius ?? 0
            #expect(abs(radius - button.bounds.height / 2) < 0.01, "\(type(of: button)) \(button.accessibilityLabel() ?? "") radius \(radius) height \(button.bounds.height)",
                    sourceLocation: sourceLocation)
        }
    }

    /// A page-like picture: a dark top bar, so a cut top shows, and blocks of color.
    static func pagePicture(_ size: NSSize) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(calibratedRed: 0.15, green: 0.2, blue: 0.3, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: rect.height * 0.08).fill()
            NSColor(calibratedRed: 0.3, green: 0.55, blue: 0.95, alpha: 1).setFill()
            NSRect(x: rect.width * 0.08, y: rect.height * 0.18, width: rect.width * 0.5, height: rect.height * 0.1).fill()
            NSColor(white: 0.85, alpha: 1).setFill()
            for i in 0..<5 { NSRect(x: rect.width * 0.08, y: rect.height * (0.36 + Double(i) * 0.1), width: rect.width * 0.84, height: rect.height * 0.04).fill() }
            return true
        }
    }

    static func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    // MARK: - Confirm sheet

    @Test func confirmSheet() throws {
        for dark in [false, true] {
            let (window, host) = Self.host(NSSize(width: 520, height: 300), dark: dark, margin: 0)
            defer { window.close() }
            ConfirmSheet.show(in: host, title: "Close 3 Tabs?", message: "The tabs in this group close. You can open them again from History.",
                              confirmTitle: "Close Tabs", destructive: true) { _ in }
            Self.pump(0.6)
            let sheet = try #require(host.subviews.last as? ConfirmSheet)
            let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
            try Self.save(host, "confirm-sheet", dark: dark)
            let buttons = Self.all(panel).compactMap { $0 as? PillButton }
            let pad = Tokens.Dialog.padding
            for button in buttons {
                let f = button.convert(button.bounds, to: panel)
                #expect(abs(panel.bounds.maxY - f.maxY - pad) < 0.5)
            }
            // The title's caps as far from the top as the buttons from the foot.
            let header = try #require(Self.all(panel).compactMap { $0 as? DialogHeader }.first)
            let title = header.title
            let font = try #require(title.font)
            let capsTop = title.convert(title.bounds, to: panel).minY + font.ascender - font.capHeight
            #expect(abs(capsTop - pad) < 0.5, "\(capsTop)")
            sheet.debugCancel()
            Self.pump(0.4)
        }
    }

    /// The sheet that goes back to the version before an update (#720), as `polish-go-back-<lang>-<light|dark>.png`:
    /// every button as wide as its words, a row when it fits the wide sheet, stacked full width when it doesn't.
    @Test func goBackSheet() throws {
        for language in ["en", "de", "zh-Hans", "ru"] {
            let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
            func word(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }
            let title = String(format: word("Go back to %@?"), "0.99.0")
            let message = String(format: word("Zigzag restarts in %@ with your spaces, tabs and history from before the update. What you have now is saved in a backup. Restore Data Only also adds back bookmarks missing since then."), "0.99.0")
            for dark in [false, true] {
                let (window, host) = Self.host(NSSize(width: 640, height: 440), dark: dark, margin: 0)
                defer { window.close() }
                ConfirmSheet.choose(in: host, title: title, message: message, confirmTitle: word("Go Back and Restart"),
                                    alternateTitle: word("Restore Data Only")) { _ in }
                Self.pump(0.6)
                let sheet = try #require(host.subviews.last as? ConfirmSheet)
                let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
                // Cancel in the shot's language too, as the app running in it would say.
                for button in Self.all(panel).compactMap({ $0 as? PillButton }) where button.title == "Cancel" { button.title = word("Cancel") }
                sheet.needsLayout = true
                sheet.layoutSubtreeIfNeeded()
                panel.needsLayout = true
                panel.layoutSubtreeIfNeeded()
                try Self.save(host, "go-back-\(language)", dark: dark)
                try Self.expectWholeButtons(in: panel, name: "\(language) \(dark)")
                sheet.debugCancel()
                Self.pump(0.4)
            }
        }
    }

    /// A dialog's buttons each show their words whole, inside the panel's padding, never on top of one another, the
    /// last one `padding` from the foot, their words centered by their caps.
    static func expectWholeButtons(in panel: NSView, name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let pad = Tokens.Dialog.padding
        let buttons = all(panel).compactMap { $0 as? PillButton }.filter { !$0.isHidden }.map { ($0, $0.convert($0.bounds, to: panel)) }
        for (button, f) in buttons {
            #expect(f.width >= button.fittingWidth, "\(name) \(button.title) \(f.width) < \(button.fittingWidth)", sourceLocation: sourceLocation)
            #expect(f.minX >= pad - 0.5 && f.maxX <= panel.bounds.width - pad + 0.5, "\(name) \(button.title) \(f)", sourceLocation: sourceLocation)
            for label in all(button).compactMap({ $0 as? Label }) where !label.isHidden {
                let caps = label.capsSpan
                let mid = label.frame.minY + (caps.top + caps.bottom) / 2
                #expect(abs(mid - button.bounds.height / 2) < 0.5, "\(name) \(label.stringValue) \(mid)", sourceLocation: sourceLocation)
                #expect(label.frame.minX >= 0 && label.frame.maxX <= button.bounds.width, "\(name) \(label.stringValue) spills", sourceLocation: sourceLocation)
            }
        }
        for (i, a) in buttons.enumerated() { for b in buttons[(i + 1)...] {
            #expect(!a.1.intersects(b.1), "\(name) \(a.0.title) overlaps \(b.0.title)", sourceLocation: sourceLocation)
        } }
        let foot = buttons.map(\.1.maxY).max() ?? 0
        #expect(abs(panel.bounds.maxY - foot - pad) < 0.5, "\(name) foot \(panel.bounds.maxY - foot)", sourceLocation: sourceLocation)
    }

    // MARK: - Form sheet

    @Test func downloadRuleSheet() throws {
        for dark in [false, true] {
            let (window, host) = Self.host(NSSize(width: 640, height: 560), dark: dark, margin: 0)
            defer { window.close() }
            DownloadRuleSheet.show(in: host, kind: .saveToFolder)
            Self.pump(0.6)
            let sheet = try #require(host.subviews.compactMap { $0 as? FormSheet }.last)
            sheet.layoutSubtreeIfNeeded()
            try Self.save(host, "download-rule-sheet", dark: dark)
            // A row's label starts where the title's ink does, and its caps sit on the middle of its control.
            let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
            let labels = Self.all(panel).compactMap { $0 as? NSTextField }.filter { $0.superview is FlippedView && !$0.isEditable && !$0.isHidden && !$0.stringValue.isEmpty }
            for label in labels {
                let f = label.convert(label.bounds, to: panel)
                #expect(abs(f.minX + Label.inset - Tokens.Dialog.padding) < 0.5, "\(label.stringValue) \(f)")
            }
            sheet.close()
            sheet.removeFromSuperview()
        }
    }

    // MARK: - Toasts

    @Test func toasts() throws {
        for dark in [false, true] {
            for (name, text, symbol, action, closes) in [
                ("toast-plain", "Link copied", nil, false, false),
                ("toast-icon", "Page pinned to Work", "pin", false, false),
                ("toast-action", "3 tabs closed", "xmark.square", true, false),
                ("toast-offer", "Translate this page from French?", "translate", true, true),
            ] as [(String, String, String?, Bool, Bool)] {
                let (window, host) = Self.host(NSSize(width: 520, height: 60), dark: dark, margin: 0)
                defer { window.close() }
                Toast.show(text, symbol: symbol, action: action ? (title: closes ? "Translate" : "Undo", run: {}) : nil, duration: 60, closes: closes,
                           over: host, area: host.bounds, announces: false)
                Self.pump(0.5)
                let toast = try #require(host.subviews.compactMap { $0 as? ToastView }.first)
                try Self.save(host, name, dark: dark)
                // Buttons inset from the capsule evenly: as far from its right end as from its top and bottom.
                let h = toast.bounds.height
                for button in [toast.actionButton, toast.closeButton] where !button.isHidden {
                    let f = button.frame
                    #expect(abs(f.minY - (h - f.maxY)) < 0.5, "\(name) \(f)")
                }
                let last: NSView = !toast.closeButton.isHidden ? toast.closeButton : toast.actionButton
                if !last.isHidden { #expect(abs(toast.bounds.maxX - last.frame.maxX - last.frame.minY) < 0.5, "\(name) \(last.frame)") }
                // The words' caps on the toast's middle.
                let caps = toast.label.capsSpan
                let mid = toast.label.frame.minY + (caps.top + caps.bottom) / 2
                #expect(abs(mid - h / 2) < 0.5, "\(name) \(mid)")
                Toast.hide(over: host)
            }
        }
    }

    /// A long notice in a narrow window keeps its whole sentence, its button under it where they'd be cut beside it, and a
    /// message its button brings up stays.
    @Test func aLongNoticeIsWhole() throws {
        let long = "Diese Website braucht vielleicht einen neueren Browser, oder Kompatibilität in den Website-Einstellungen"
        let (window, host) = Self.host(NSSize(width: 372, height: 140), dark: false, margin: 0)
        defer { window.close() }
        Toast.show(long, symbol: "exclamationmark.triangle", action: (title: "Website-Einstellungen", run: { [weak host] in
            if let host { Toast.show("Nothing to undo", over: host, area: host.bounds, announces: false) }
        }), duration: 60, closes: true, over: host, area: host.bounds, announces: false)
        Self.pump(0.7)
        let toast = try #require(host.subviews.compactMap { $0 as? ToastView }.first)
        try Self.save(host, "toast-long", dark: false)
        let whole = (long as NSString).boundingRect(with: NSSize(width: toast.label.frame.width - Label.inset * 2, height: 1000), options: .usesLineFragmentOrigin,
                                                    attributes: [.font: try #require(toast.label.font)]).height
        #expect(toast.label.frame.height >= floor(whole) && toast.label.frame.height > toast.label.lineHeight * 1.5, "\(toast.label.frame) \(whole)")
        #expect(toast.stacks && toast.actionButton.frame.minY >= toast.label.frame.maxY)
        #expect(toast.bounds.maxY - toast.actionButton.frame.maxY == toast.bounds.maxX - toast.actionButton.frame.maxX)
        #expect(toast.closeButton.frame.midY == toast.icon.frame.midY && toast.label.frame.maxX - Label.inset < toast.closeButton.frame.minX)
        #expect(toast.actionButton.accessibilityPerformPress())
        Self.pump(0.5)
        let after = try #require(host.subviews.compactMap { $0 as? ToastView }.first)
        #expect(after.label.stringValue == "Nothing to undo" && !after.dismissing)
        Toast.hide(over: host)
    }

    // MARK: - Settings

    @Test func settingsPanes() throws {
        for dark in [false, true] {
            for pane in [SettingsPane.general, .appearance, .sidebar, .downloads] {
                let settings = SettingsView(pane: pane)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = settings
                settings.layoutSubtreeIfNeeded()
                Self.pump(0.3)
                try Self.save(settings, "settings-\(pane)", dark: dark)
                // Every row's title and control inside the same left and right edges.
                let rows = Self.all(settings).compactMap { $0 as? FormRow }.filter { !$0.isHidden && $0.window != nil }
                #expect(!rows.isEmpty)
            }
        }
    }

    /// Every pane of Settings, light and dark, tall enough to show it whole: each row's leftmost and rightmost visible
    /// parts, in the window's terms, written beside the pictures so their edges can be compared pane to pane.
    @Test func everySettingsPane() throws {
        var edges: [String: [[String: CGFloat]]] = [:]
        for dark in [false, true] {
            // Not Passwords: the test host shares the Mac's keychain, and its logins are never pictured.
            for pane in SettingsPane.allCases where pane != .passwords {
                let settings = SettingsView(pane: pane)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 1600), styleMask: [.borderless], backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = settings
                settings.layoutSubtreeIfNeeded()
                // Lists read in the background (extensions, profiles, sites, what websites keep) settle first; off
                // screen nothing draws to start their reading, so it starts here.
                settings.debugReadNow()
                Self.pump([.extensions, .profiles, .privacy, .websiteData].contains(pane) ? 2.5 : 0.3)
                settings.layoutSubtreeIfNeeded()
                try Self.save(settings, "pane-\(pane.rawValue)", dark: dark)
                guard !dark else { continue }
                let rows = Self.all(settings).compactMap { $0 as? FormRow }.filter { !$0.isHidden && $0.window != nil && $0.visibleRect.height > 0 }
                edges[pane.rawValue] = rows.map { row in
                    let parts = row.subviews.filter { !$0.isHidden && $0.alphaValue > 0 && $0.frame.width > 0 }
                    let frame = row.convert(row.bounds, to: nil)
                    let left = parts.map { row.convert($0.frame, to: nil).minX }.min() ?? frame.minX
                    let right = parts.map { row.convert($0.frame, to: nil).maxX }.max() ?? frame.maxX
                    return ["rowMinX": frame.minX, "rowMaxX": frame.maxX, "left": left, "right": right, "height": frame.height]
                }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: edges, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: Self.shots.appendingPathComponent("pane-edges.json"))
    }

    // MARK: - Downloads panel

    @Test func downloadsPanel() throws {
        let space = Library.shared.spaces[0].id
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("polish-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var added: [DownloadItem] = []
        for (name, kb) in [("Quarterly report.pdf", 820), ("zigzag-0.10.1.dmg", 24_000), ("photo.jpg", 310)] {
            let file = folder.appendingPathComponent(name)
            try Data(count: kb * 1024).write(to: file)
            let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugSetState(.finished, of: item)
            DownloadManager.shared.debugSetDestination(file, of: item)
            item.started = Date().addingTimeInterval(-600)
            DownloadManager.shared.debugInsert(item)
            added.append(item)
        }
        defer { added.forEach { DownloadManager.shared.debugRemove($0) } }
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.layoutSubtreeIfNeeded()
            let panel = DownloadsPanelView(controller: controller)
            panel.show(from: controller.sidebar.downloadsAnchor)
            defer { panel.close() }
            Self.pump(0.4)
            let rows = Self.all(panel).compactMap { $0 as? DownloadRowView }
            rows.first?.isHovered = true
            panel.layoutSubtreeIfNeeded()
            let holder = Self.frame(panel, dark: dark)
            try Self.save(holder.1, "downloads-panel", dark: dark)
            holder.0.close()
            // Rows and the last row inset from the panel equally at the sides and the foot, their corners concentric.
            let b = panel.bounds
            let last = try #require(Self.all(panel).compactMap { $0 as? CardRow }.last)
            for row in rows + [last] {
                let f = row.convert(row.bounds, to: panel)
                let inset = f.minX
                #expect(abs(b.maxX - f.maxX - inset) < 0.5)
                #expect(abs((row.layer?.cornerRadius ?? 0) + inset - Tokens.Radius.panel) < 0.5, "\(row.layer?.cornerRadius ?? 0) \(inset)")
            }
            let lf = last.convert(last.bounds, to: panel)
            #expect(abs(b.maxY - lf.maxY - lf.minX) < 0.5, "\(lf)")
        }
    }

    /// The panel opened on one download and on twelve, light and dark, in its window beside the sidebar (#740).
    @Test func downloadsPanelOneAndTwelve() throws {
        let space = Library.shared.spaces[0].id
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        let coming = { (name: String) -> DownloadItem in
            let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugSetState(.downloading, of: item)
            DownloadManager.shared.debugSetProgress(185_400_000, of: 187_000_000, speed: 2_000_000, on: item)
            // Its file chosen, so the row shows its progress rather than Starting….
            DownloadManager.shared.debugSetDestination(FileManager.default.temporaryDirectory.appendingPathComponent(name), of: item)
            return item
        }
        for count in [1, 12] {
            let items = [coming("Installer-1.261210.dmg")] + (1..<count).map { coming("A long name for download number \($0) of the batch.zip") }
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 600))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.layoutSubtreeIfNeeded()
                DownloadManager.shared.debugReplaceItems(with: items)
                DownloadsPanel.reveal(from: controller.sidebar.downloadsAnchor, in: controller, closingAfter: items[0], arrival: .pop)
                defer { DownloadsPanel.closeCurrent() }
                Self.pump(0.4)
                let content = try #require(controller.window?.contentView)
                try Self.save(content, "downloads-\(count)", dark: dark)
            }
        }
    }

    /// A panel moved, as drawn, into a window of its own with a margin, to be pictured alone.
    static func frame(_ panel: NSView, dark: Bool) -> (NSWindow, NSView) {
        let (window, host) = host(panel.frame.size, dark: dark)
        let parent = panel.superview
        let origin = panel.frame.origin
        panel.removeFromSuperview()
        panel.frame.origin = NSPoint(x: 24, y: 24)
        host.addSubview(panel)
        host.layoutSubtreeIfNeeded()
        _ = (parent, origin)
        return (window, host)
    }

    // MARK: - Command bar

    @Test func commandBar() throws {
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
            let panel = try #require(controller.commandBar.panelView as? FloatingPanelView)
            panel.layoutSubtreeIfNeeded()
            let rows = Self.all(panel).compactMap { $0 as? CommandRowView }
            let b = panel.bounds
            for row in rows {
                let f = row.convert(row.bounds, to: panel)
                #expect(abs(b.maxX - f.maxX - f.minX) < 0.5)
                #expect(abs((row.layer?.cornerRadius ?? 0) + f.minX - Tokens.Radius.panel) < 0.5)
            }
            if let lastRow = rows.last {
                let f = lastRow.convert(lastRow.bounds, to: panel)
                #expect(abs(b.maxY - f.maxY - f.minX) < 0.5, "\(f) \(b)")
            }
            let content = try #require(controller.window?.contentView)
            try Self.save(content, "command-bar", dark: dark)
            controller.commandBar.dismiss()
        }
    }

    /// Result rows for open tabs with long titles, light and dark: each row's text ends before its trailing hint, and
    /// every row keeps the same insets and height.
    @Test func commandBarLongRows() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var geometry: [[String: CGFloat]] = []
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let titles = ["Quarterly planning notes for the design review with every team and the long agenda that follows it",
                          "Planning", "Release planning checklist — beta, release candidate and the phased stable rollout"]
            let tabs = titles.enumerated().map { i, title in Tab(url: URL(string: "https://example.com/planning/\(i)")!, title: title, spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.select(tabs[1])
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.layoutSubtreeIfNeeded()
            controller.listNewTab()
            controller.commandBar.debugType("planning")
            Self.pump(0.8)
            let panel = try #require(controller.commandBar.panelView as? FloatingPanelView)
            panel.layoutSubtreeIfNeeded()
            let rows = Self.all(panel).compactMap { $0 as? CommandRowView }
            #expect(rows.count >= 2)
            #expect(Set(rows.map { $0.frame.height }).count == 1, "rows of one height")
            for row in rows {
                let labels = Self.all(row).compactMap { $0 as? NSTextField }.filter { !$0.isHidden && !$0.stringValue.isEmpty }
                let sorted = labels.sorted { $0.frame.minX < $1.frame.minX }
                // No text runs into the text after it.
                for (a, b) in zip(sorted, sorted.dropFirst()) where abs(a.frame.midY - b.frame.midY) < 4 {
                    #expect(a.frame.maxX <= b.frame.minX + 0.5, "\(a.stringValue) runs into \(b.stringValue)")
                }
                if !dark {
                    let f = row.convert(row.bounds, to: panel)
                    geometry.append(["minX": f.minX, "maxX": f.maxX, "height": f.height,
                                     "textMaxX": sorted.map { row.convert($0.frame, to: panel).maxX }.max() ?? 0])
                }
            }
            let content = try #require(controller.window?.contentView)
            try Self.save(content, "command-bar-long", dark: dark)
            controller.commandBar.dismiss()
        }
        let data = try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: Self.shots.appendingPathComponent("command-bar-long.json"))
    }

    // MARK: - Space editor

    @Test func spaceEditor() throws {
        let space = Library.shared.spaces[0].id
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 900))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let panel = SpaceEditorPanel(spaceID: space, controller: controller)
            let size = NSSize(width: SpaceEditorPanel.width, height: panel.contentHeight)
            let (window, host) = Self.host(size, dark: dark)
            defer { window.close() }
            panel.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            host.addSubview(panel)
            panel.layoutSubtreeIfNeeded()
            Self.pump(0.2)
            try Self.save(host, "space-editor", dark: dark)
            let editor = try #require(Self.all(panel).first { $0 is SpaceLookEditor })
            func inPanel(_ view: NSView) -> NSRect { view.convert(view.bounds, to: panel) }
            let e = inPanel(editor)
            let pad = e.minX
            #expect(abs(panel.bounds.maxX - e.maxX - pad) < 0.5)
            // Every name's ink on the content's left edge, where the swatches and the name field start.
            let labels = Self.all(panel).compactMap { $0 as? Label }.filter { !$0.isHidden && !$0.stringValue.isEmpty && ($0.superview === editor || $0.textColor == Tokens.Color.textSecondary) }
            for label in labels where label.frame.minX < 10 || label.superview !== editor {
                let f = inPanel(label)
                if f.minX < pad + 10 { #expect(abs(f.minX + Label.inset - pad) < 0.5, "\(label.stringValue) \(f)") }
            }
            // Sliders and the swatch grid end on the same right edge; controls start on one line.
            let sliders = Self.all(editor).compactMap { $0 as? LookSlider }
            #expect(!sliders.isEmpty)
            #expect(Set(sliders.map { inPanel($0).minX }).count == 1)
            for slider in sliders { #expect(abs(inPanel(slider).maxX - e.maxX) < 0.5) }
            let swatches = Self.all(editor).compactMap { $0 as? LookSwatch }
            if let right = swatches.map({ inPanel($0).maxX }).max() { #expect(abs(right - e.maxX) < 0.5) }
            // The profile menu ends on that edge, and the panel's foot is as far below it as the top is above the name.
            let menu = try #require(Self.all(panel).compactMap { $0 as? DropdownButton }.last)
            let m = inPanel(menu)
            #expect(abs(m.maxX - e.maxX) < 0.5)
            #expect(abs(panel.bounds.maxY - m.maxY - pad) < 0.5, "\(m) \(panel.bounds)")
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
            Self.pump(1.0)
            let content = try #require(controller.window?.contentView)
            content.layoutSubtreeIfNeeded()
            try Self.save(content, "tab-overview", dark: dark)
            let cards = Self.all(content).compactMap { $0 as? TabThumbnailView }.filter { !$0.isHidden && $0.window != nil }
            #expect(cards.count >= 2)
            for card in cards {
                // The card's corner concentric with its picture's.
                let clip = card.imageClip
                #expect(abs((card.layer?.cornerRadius ?? 0) - (clip.layer?.cornerRadius ?? 0) - clip.frame.minX) < 0.5)
                // The title's caps on the middle of its strip.
                let title = card.title
                guard !title.isHidden, title.superview === card else { continue }
                let strip = card.isFlipped ? NSRect(x: 0, y: clip.frame.maxY, width: card.bounds.width, height: card.bounds.height - clip.frame.maxY)
                    : NSRect(x: 0, y: clip.frame.maxY, width: card.bounds.width, height: card.bounds.height - clip.frame.maxY)
                let caps = title.capsSpan
                let mid = card.isFlipped ? title.frame.minY + (caps.top + caps.bottom) / 2 : title.frame.maxY - (caps.top + caps.bottom) / 2
                #expect(abs(mid - strip.midY) < 0.5, "\(mid) \(strip)")
            }
            // Each space's name starts on its cards' pictures' edge.
            if let header = Self.all(content).compactMap({ $0 as? DeskHeaderView }).first(where: { !$0.isHidden }),
               let firstCard = cards.min(by: { $0.convert($0.bounds, to: content).minX < $1.convert($1.bounds, to: content).minX }) {
                let ink = header.label.convert(header.label.bounds, to: content).minX + Label.inset
                let picture = firstCard.imageClip.convert(firstCard.imageClip.bounds, to: content).minX
                #expect(abs(ink - picture) < 0.5, "\(ink) \(picture)")
            }
            // Equal gaps between neighbors in a row.
            let frames = cards.map { $0.convert($0.bounds, to: content) }.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
            var gaps: [CGFloat] = []
            for (a, b) in zip(frames, frames.dropFirst()) where abs(a.minY - b.minY) < 0.5 { gaps.append(b.minX - a.maxX) }
            #expect(Set(gaps.map { ($0 * 2).rounded() }).count <= 1, "\(gaps)")
            controller.desk.hide(openingTab: nil)
            Self.pump(0.4)
        }
    }

    // MARK: - Empty window

    @Test func emptyWindow() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Empty").id
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
            defer { controller.window?.close() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let root = controller.root
            root.layoutSubtreeIfNeeded()
            Self.pump(1.5)
            let content = try #require(controller.window?.contentView)
            try Self.save(content, "empty-window", dark: dark)
            #expect(root.isEmpty)
            // The wordmark in the middle of the page card, not of the window.
            let card = root.card.convert(root.card.bounds, to: root)
            let mark = root.emptyHint.convert(root.emptyHint.bounds, to: root)
            #expect(abs(mark.midX - card.midX) < 1 && abs(mark.midY - card.midY) < 1, "\(mark) \(card)")
            if let page = Self.all(root).first(where: { $0 is BlankPageView }) {
                let f = page.convert(page.bounds, to: root)
                #expect(abs(f.midX - card.midX) < 1 && abs(f.midY - card.midY) < 1, "\(f) \(card)")
            }
        }
    }

    /// The empty card on clear glass, frosted and solid: no ground, edge or shadow of its own, so it is the sidebar's surface.
    @Test func emptyWindowShowsTheSidebarsSurface() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let kinds: [(name: String, translucency: Double?, clearGlass: Bool?)] = [("clear", 0.6, nil), ("frosted", 0.6, false), ("solid", nil, nil)]
        for kind in kinds {
            var look = Library.shared.addSpace(name: kind.name, color: .slate)
            look.translucency = kind.translucency
            look.clearGlass = kind.clearGlass
            Library.shared.setLook(look)
            for dark in [false, true] {
                let manager = TabManager(spaceID: look.id)
                defer { manager.invalidate() }
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let root = controller.root
                root.layoutSubtreeIfNeeded()
                Self.pump(1.5)
                let content = try #require(controller.window?.contentView)
                try Self.save(content, "empty-window-\(kind.name)", dark: dark)
                #expect(root.isEmpty)
                #expect(root.card.showsFrame, "\(kind.name)")
                #expect((root.card.debugSurface.layer?.backgroundColor?.alpha ?? 1) == 0, "\(kind.name) card")
                #expect((root.emptyBackdrop.layer?.backgroundColor?.alpha ?? 1) == 0, "\(kind.name) backdrop")
                #expect(root.card.layer?.shadowOpacity == 0, "\(kind.name) shadow")
                // No edge either: no line between the sidebar and the empty page.
                #expect(root.card.look.edgeWidth == 0, "\(kind.name) edge")
                let space = try #require(Library.shared.space(look.id))
                #expect(root.emptyHint.onGlass == SpaceFrameView.frameColors(of: space, isPrivate: false).clear, "\(kind.name) ink")
                // The window's glass reaches under the card.
                #expect(root.glassFrame == root.bounds)
                // Drawn in the window, the card's corner and the sidebar's edge at the same height are the same color.
                let rep = try #require(root.bitmapImageRepForCachingDisplay(in: root.bounds))
                root.cacheDisplay(in: root.bounds, to: rep)
                let card = root.card.convert(root.card.bounds, to: root)
                let y = card.maxY - 40
                func pixel(_ x: CGFloat) -> NSColor? {
                    let scale = CGFloat(rep.pixelsWide) / root.bounds.width
                    let row = root.isFlipped ? y : root.bounds.height - y
                    return rep.colorAt(x: Int(x * scale), y: Int(row * scale))?.usingColorSpace(.sRGB)
                }
                let onCard = try #require(pixel(card.minX + 40)), onSidebar = try #require(pixel(4))
                let gap = max(abs(onCard.redComponent - onSidebar.redComponent), abs(onCard.greenComponent - onSidebar.greenComponent),
                              abs(onCard.blueComponent - onSidebar.blueComponent))
                #expect(gap < 0.03, "\(kind.name) \(dark ? "dark" : "light"): card \(onCard) sidebar \(onSidebar)")
            }
        }
    }

    // MARK: - History and Archive

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done?.resume(); done = nil }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { done?.resume(); done = nil }
    }

    @Test func historyAndArchiveHeaders() async throws {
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
                const r = (s) => { const e = document.querySelector(s); if (!e) return null; const b = e.getBoundingClientRect(); return [b.left, b.top, b.width, b.height]; };
                const kids = [...document.querySelectorAll('.page-header > .inner > *')].filter((e) => e.offsetParent);
                const lb = kids[kids.length - 1].getBoundingClientRect(); const lastButton = kids[kids.length - 1].querySelector('.button');
                const l = lastButton ? lastButton.getBoundingClientRect() : lb;
                return { inner: r('.page-header > .inner'), search: r('.search'), title: r('.page-title h1'), last: [l.left, l.top, l.width, l.height], width: document.documentElement.clientWidth, empty: document.body.classList.contains('none') };
                """
                let rects = try #require(try await webView.callAsyncJavaScript(read, contentWorld: .page) as? [String: Any])
                let inner = try #require(rects["inner"] as? [Double]), search = try #require(rects["search"] as? [Double])
                let title = try #require(rects["title"] as? [Double])
                let width = try #require(rects["width"] as? Double)
                let page = Tokens.Page.self
                // As tall as the native pages' header; the search a control tall, the gutter from the right edge.
                #expect(abs(inner[3] - Double(page.headerHeight)) < 0.5, "\(name) header \(inner)")
                #expect(abs(search[3] - Double(page.controlHeight)) < 0.5, "\(name) search \(search)")
                let side = width <= Double(page.narrowWidth) ? Double(page.narrowGutter) : Double(page.gutter)
                // The gutter, plus what's left either side of the widest the header runs, as the native pages center it.
                let gutter = side + max(0, (width - Double(page.maxWidth) - side * 2) / 2)
                // The title's ink at the gutter; the last control at the gutter from the right (an empty History has
                // no rows' × column to hold its Clear in over).
                #expect(abs(title[0] - gutter) < 0.5, "\(name) title \(title)")
                let last = try #require(rects["last"] as? [Double])
                // History with rows holds its Clear in over their × column (20px and the 10px gap).
                let heldIn = name == "history" && (rects["empty"] as? Bool) == false ? 30.0 : 0
                #expect(abs(width - (last[0] + last[2]) - gutter - heldIn) < 0.5, "\(name) right \(last) \(width)")
                // The title's capitals, 1px under its line's middle, on the search field's middle.
                #expect(abs((title[1] + Double(page.controlHeight) / 2 + 1) - (search[1] + search[3] / 2)) < 0.5, "\(name) title \(title) \(search)")
                let picture = try await webView.takeSnapshot(configuration: nil)
                let png = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
                try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
                try png.write(to: Self.shots.appendingPathComponent("polish-\(name)-\(dark ? "dark" : "light").png"))
            }
        }
    }

    // MARK: - Capture card

    /// Captures of each shape the card meets: a page, an upright element, a full page and a banner.
    static let captureShapes: [(String, NSSize)] = [
        ("landscape", NSSize(width: 1280, height: 800)), ("portrait", NSSize(width: 900, height: 1300)),
        ("full-page", NSSize(width: 1280, height: 6000)), ("banner", NSSize(width: 1400, height: 150)),
    ]

    /// The box of pixels in `rect` (card points) that stand apart from `ground` by more than `threshold`.
    static func inkBox(_ rep: NSBitmapImageRep, _ rect: NSRect, origin: NSPoint, ground: NSColor, threshold: CGFloat) -> NSRect? {
        let x0 = Int((origin.x + rect.minX) * 2), x1 = Int((origin.x + rect.maxX) * 2)
        let y0 = Int((origin.y + rect.minY) * 2), y1 = Int((origin.y + rect.maxY) * 2)
        var found: (Int, Int, Int, Int)?
        for y in max(y0, 0)..<min(y1, rep.pixelsHigh) { for x in max(x0, 0)..<min(x1, rep.pixelsWide) {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            let d = abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent) + abs(c.blueComponent - ground.blueComponent)
            guard d > threshold else { continue }
            if let f = found { found = (min(f.0, x), max(f.1, x), min(f.2, y), max(f.3, y)) } else { found = (x, x, y, y) }
        } }
        guard let f = found else { return nil }
        return NSRect(x: CGFloat(f.0) / 2 - origin.x, y: CGFloat(f.2) / 2 - origin.y, width: CGFloat(f.1 - f.0 + 1) / 2, height: CGFloat(f.3 - f.2 + 1) / 2)
    }

    /// A capture card on a plain page of its own, `margin` round it, drawn from its layers at 2x (shadows included).
    static func captureHost(_ card: CapturePreview, darkApp: Bool, darkPage: Bool, margin: CGFloat = 40) -> (NSWindow, NSView) {
        let size = card.fittingSize
        let host = PolishFlippedView(frame: NSRect(x: 0, y: 0, width: size.width + margin * 2, height: size.height + margin * 2))
        host.wantsLayer = true
        let window = NSWindow(contentRect: host.frame.offsetBy(dx: -6000, dy: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: darkApp ? .darkAqua : .aqua)
        window.contentView = host
        host.layer?.backgroundColor = NSColor(white: darkPage ? 0.1 : 0.96, alpha: 1).cgColor
        card.frame = NSRect(x: margin, y: margin, width: size.width, height: size.height)
        host.addSubview(card)
        card.layoutSubtreeIfNeeded()
        return (window, host)
    }

    static func savePNG(_ rep: NSBitmapImageRep, _ name: String) throws {
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent(name + ".png"))
    }

    /// Each shape at rest (Copied showing, as just after a capture) and under the pointer, light and dark, on a light
    /// and a dark page, as `polish-capture-card-<shape>-<rest|hover>-<light|dark>page-<light|dark>.png`: the picture
    /// is the card, at its own shape or a tall one's top; the corner buttons the inset in; the actions equal, stacked
    /// (side by side on a short one) and centered, their words centered by their caps.
    @Test func captureCard() throws {
        let inset = Tokens.Space.x2
        for (shape, imageSize) in Self.captureShapes {
            for dark in [false, true] {
                for darkPage in [false, true] {
                    for hover in [false, true] {
                        let name = "\(shape) \(hover ? "hover" : "rest") \(darkPage ? "dark page" : "light page") \(dark ? "dark" : "light")"
                        let card = CapturePreview(image: Self.pagePicture(imageSize), data: Data(), name: "Capture.png", note: nil)
                        let (window, host) = Self.captureHost(card, darkApp: dark, darkPage: darkPage)
                        defer { window.close() }
                        if hover { card.debugHover() } else { card.debugShowCopied() }
                        card.layoutSubtreeIfNeeded()
                        host.display()
                        Self.pump(0.2)
                        let rep = try Self.render(host)
                        try Self.savePNG(rep, "polish-capture-card-\(shape)-\(hover ? "hover" : "rest")-\(darkPage ? "dark" : "light")page-\(dark ? "dark" : "light")")
                        guard darkPage == dark else { continue }

                        let b = card.bounds
                        #expect(b.width == Tokens.Metric.capturePreviewWidth, "\(name) \(b)")
                        let natural = b.width / imageSize.width * imageSize.height
                        let expected = min(max(round(natural), Tokens.Metric.capturePreviewMinImage), Tokens.Metric.capturePreviewMaxImage)
                        #expect(b.height == expected, "\(name) \(b) \(natural)")
                        let picture = try #require(Self.all(card).first { $0 is CaptureThumbnail })
                        #expect(picture.convert(picture.bounds, to: card) == b)
                        #expect(picture.layer?.cornerRadius == CapturePreview.cornerRadius && picture.layer?.cornerCurve == .continuous)
                        let corners = card.debugCorners.map { $0.convert($0.bounds, to: card) }
                        #expect(corners[0].origin == NSPoint(x: inset, y: inset), "\(name) × \(corners[0])")
                        #expect(abs(b.maxX - corners[1].maxX - inset) < 0.01 && corners[1].minY == inset, "\(name) share \(corners[1])")
                        #expect(corners.allSatisfy { $0.width == Tokens.Metric.capturePictureButton && $0.height == Tokens.Metric.capturePictureButton })
                        let actions = card.debugActions.map { $0.convert($0.bounds, to: card) }
                        #expect(actions[0].width == actions[1].width && actions.allSatisfy { $0.height == Tokens.Metric.captureActionHeight }, "\(name) \(actions)")
                        let stacked = actions[1].minY > actions[0].minY
                        if stacked {
                            #expect(actions[1].minY - actions[0].maxY == inset && abs(actions[0].midX - b.midX) <= 0.5, "\(name) \(actions)")
                            #expect(abs((actions[0].minY - b.minY) - (b.maxY - actions[1].maxY)) <= 1, "\(name) block off center \(actions)")
                        } else {
                            #expect(actions[1].minX - actions[0].maxX == inset && abs((actions[0].minX + actions[1].maxX) / 2 - b.midX) <= 0.5, "\(name) \(actions)")
                        }
                        // Clear of the corner buttons.
                        #expect(actions.allSatisfy { $0.minY >= corners[0].maxY + inset }, "\(name) \(actions)")
                        let origin = card.frame.origin
                        if hover {
                            // Save's white words centered by their caps on its capsule.
                            let save = actions[1]
                            let fillAt = try #require(rep.colorAt(x: Int((origin.x + save.minX + 6) * 2), y: Int((origin.y + save.midY) * 2))?.usingColorSpace(.deviceRGB))
                            let words = try #require(Self.inkBox(rep, save.insetBy(dx: 8, dy: 3), origin: origin, ground: fillAt, threshold: 0.9), "\(name) Save")
                            let above = words.minY - save.minY, below = save.maxY - words.maxY
                            #expect(abs(above - below) <= 1, "\(name) Save caps \(above) above, \(below) below")
                            #expect(abs(words.midX - save.midX) <= 1, "\(name) Save \(words.midX) \(save.midX)")
                            // The × and Share centered on their discs, Share no more than half again as tall.
                            let marks = try corners.map { disc in
                                let ground = try #require(rep.colorAt(x: Int((origin.x + disc.minX + 4) * 2), y: Int((origin.y + disc.midY) * 2))?.usingColorSpace(.deviceRGB))
                                return try #require(Self.inkBox(rep, disc.insetBy(dx: 4, dy: 4), origin: origin, ground: ground, threshold: 0.9), "\(name) \(disc)")
                            }
                            for (mark, disc) in zip(marks, corners) {
                                #expect(abs(mark.midX - disc.midX) <= 0.5 && abs(mark.midY - disc.midY) <= 0.5, "\(name) \(mark) in \(disc)")
                            }
                            #expect(marks[1].height <= marks[0].height * 1.5, "\(name) × \(marks[0]) Share \(marks[1])")
                        } else {
                            // Copied on its capsule, the inset above the foot, centered.
                            let badge = card.debugBadge.convert(card.debugBadge.bounds, to: card)
                            #expect(abs(b.maxY - badge.maxY - inset) < 0.01 && abs(badge.midX - b.midX) <= 0.5, "\(name) \(badge)")
                        }
                    }
                }
            }
        }
    }

    /// A full page that could only be taken as it shows: its note on a dark band along the foot, Copied between the
    /// corner buttons, as `polish-capture-card-note-<light|dark>.png`; under the pointer just after Copy, on a page, a
    /// wide window and a strip, as `polish-capture-card-note-hover-<page|wide|short>-<light|dark>.png`. Nothing on the
    /// card meets anything else.
    @Test func captureCardWithANote() throws {
        let inset = Tokens.Space.x2
        let shapes = [("page", NSSize(width: 1280, height: 800)), ("wide", NSSize(width: 1280, height: 670)), ("short", NSSize(width: 1400, height: 500))]
        for (shape, imageSize) in shapes {
            for hover in [false, true] where hover || shape == "page" {
                for dark in [false, true] {
                    let name = "\(shape) \(hover ? "hover" : "rest") \(dark ? "dark" : "light")"
                    let card = CapturePreview(image: Self.pagePicture(imageSize), data: Data(), name: "Capture.png",
                                              note: "Only what’s on screen: this page scrolls inside itself")
                    let (window, host) = Self.captureHost(card, darkApp: dark, darkPage: dark)
                    defer { window.close() }
                    if hover { card.debugHover() }
                    card.debugShowCopied()
                    card.layoutSubtreeIfNeeded()
                    host.display()
                    Self.pump(0.2)
                    let rep = try Self.render(host)
                    try Self.savePNG(rep, "polish-capture-card-note-\(hover ? "hover-\(shape)-" : "")\(dark ? "dark" : "light")")
                    let band = try #require(Self.all(card).first { $0 is NoteBand }).frame
                    let badge = card.debugBadge.frame, corners = card.debugCorners.map(\.frame), actions = card.debugActions.map(\.frame)
                    #expect(band.maxY == card.bounds.maxY && band.width == card.bounds.width, "\(name) \(band)")
                    // Copied on the corner buttons' line, in the middle.
                    #expect(badge.minY == corners[0].minY && badge.height == corners[0].height, "\(name) \(badge) \(corners)")
                    #expect(abs(badge.midX - card.bounds.midX) <= 0.5 && corners.allSatisfy { !$0.insetBy(dx: -inset, dy: 0).intersects(badge) }, "\(name) \(badge)")
                    // The actions between that line and the note, as far from one as from the other.
                    let above = actions[0].minY - badge.maxY, below = band.minY - actions[1].maxY
                    #expect(above > 0 && below > 0 && abs(above - below) <= 1, "\(name) \(above) above, \(below) below")
                    // The note's white words read over the page's white.
                    let ground = try #require(rep.colorAt(x: Int((card.frame.minX + 6) * 2), y: Int((card.frame.minY + band.midY) * 2)))
                    #expect(Brand.contrast(.white, ground) >= 4.5, "\(name) \(ground)")
                }
            }
        }
    }

    /// Every language's Copy and Save fit their capsules with room each side; German and Russian saved under the
    /// pointer and at rest as `polish-capture-card-<de|ru>-<hover|rest>-<light|dark>.png`.
    @Test func captureCardTitlesFitInEveryLanguage() throws {
        for language in ["de", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "zh-Hans", "zh-Hant"] {
            let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
            let t = ["Copy", "Copied", "Save…", "Save"].map { bundle.localizedString(forKey: $0, value: nil, table: nil) }
            let width = CapturePreview.actionWidth(titles: [t[0], t[2], t[3]])
            let font = NSFont.systemFont(ofSize: Tokens.TypeSize.heading, weight: .medium)
            for title in [t[0], t[2], t[3]] {
                #expect(Label(title, font: font).inkWidth + Tokens.Space.x3 * 2 <= width, "\(language) \(title) in \(width)")
            }
            guard ["de", "ru"].contains(language) else { continue }
            for dark in [false, true] {
                for hover in [false, true] {
                    let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
                    card.debugRetitle(copy: t[0], copied: t[1], save: t[2])
                    let (window, host) = Self.captureHost(card, darkApp: dark, darkPage: dark)
                    defer { window.close() }
                    if hover { card.debugHover() } else { card.debugShowCopied() }
                    card.layoutSubtreeIfNeeded()
                    host.display()
                    Self.pump(0.2)
                    try Self.savePNG(try Self.render(host), "polish-capture-card-\(language)-\(hover ? "hover" : "rest")-\(dark ? "dark" : "light")")
                    let badge = card.debugBadge.convert(card.debugBadge.bounds, to: card)
                    #expect(badge.width < card.bounds.width - Tokens.Space.x8, "\(language) \(badge)")
                }
            }
        }
    }

    /// A busy page to set the card on: a header, a picture, columns of text and cards, light or dark.
    static func busyPage(_ size: NSSize, dark: Bool) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            NSColor(white: dark ? 0.07 : 1, alpha: 1).setFill()
            rect.fill()
            NSColor(white: dark ? 0.12 : 0.97, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: 56).fill()
            NSColor(calibratedRed: 0.95, green: 0.35, blue: 0.2, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 16, width: 24, height: 24), xRadius: 6, yRadius: 6).fill()
            let ink = NSColor(white: dark ? 0.85 : 0.15, alpha: 1), soft = NSColor(white: dark ? 0.35 : 0.75, alpha: 1)
            for (i, w) in [64, 72, 56, 80].enumerated() {
                soft.setFill()
                NSRect(x: 80 + CGFloat(i) * 96, y: 24, width: CGFloat(w), height: 8).fill()
            }
            let hero = NSRect(x: 32, y: 88, width: rect.width * 0.62, height: 260)
            NSGradient(colors: [NSColor(calibratedRed: 0.2, green: 0.45, blue: 0.9, alpha: 1), NSColor(calibratedRed: 0.55, green: 0.3, blue: 0.85, alpha: 1)])?
                .draw(in: NSBezierPath(roundedRect: hero, xRadius: 12, yRadius: 12), angle: 30)
            ink.setFill()
            NSRect(x: 32, y: 376, width: rect.width * 0.45, height: 18).fill()
            soft.setFill()
            for row in 0..<14 {
                let width = rect.width * (row % 4 == 3 ? 0.42 : 0.6)
                NSRect(x: 32, y: 412 + CGFloat(row) * 22, width: width, height: 9).fill()
            }
            for card in 0..<6 {
                let frame = NSRect(x: rect.width * 0.68, y: 88 + CGFloat(card) * 116, width: rect.width * 0.29, height: 100)
                NSColor(white: dark ? 0.13 : 0.95, alpha: 1).setFill()
                NSBezierPath(roundedRect: frame, xRadius: 10, yRadius: 10).fill()
                NSColor(calibratedHue: CGFloat(card) / 6, saturation: 0.5, brightness: dark ? 0.6 : 0.85, alpha: 1).setFill()
                NSBezierPath(roundedRect: NSRect(x: frame.minX + 12, y: frame.minY + 12, width: 76, height: 76), xRadius: 8, yRadius: 8).fill()
                soft.setFill()
                for line in 0..<3 { NSRect(x: frame.minX + 100, y: frame.minY + 20 + CGFloat(line) * 20, width: frame.width - 116 - CGFloat(line) * 30, height: 8).fill() }
            }
            return true
        }
    }

    /// A white page with a few lines of text on it.
    static func whitePage(_ size: NSSize) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(white: 0.85, alpha: 1).setFill()
            for row in 0..<10 { NSRect(x: 48, y: 96 + CGFloat(row) * 28, width: rect.width * (row % 3 == 2 ? 0.4 : 0.6), height: 10).fill() }
            return true
        }
    }

    /// The card where Capture leaves it, placed as Capture places it: the sidebar shown and hidden, the app light and
    /// dark, on a white page (and at rest on a busy dark one), at rest, under the pointer, with Copy pressed, and in a
    /// short window, as `polish-capture-card-window-<state>-<sidebar|nosidebar>-<white|dark>page-<light|dark>.png`.
    /// It sits inside the page card, a toast's inset from its right and bottom edges, clear of the window's.
    @Test func captureCardInTheWindow() throws {
        let space = Library.shared.spaces[0].id
        let cases: [(String, NSSize, CGFloat, Bool)] = [
            ("rest", NSSize(width: 900, height: 1300), 760, false), ("hover", NSSize(width: 1280, height: 800), 760, false),
            ("pressed", NSSize(width: 1280, height: 800), 760, false), ("short", NSSize(width: 1280, height: 6000), 300, false),
            ("rest", NSSize(width: 900, height: 1300), 760, true),
        ]
        for (state, imageSize, height, darkPage) in cases {
            for sidebar in [true, false] {
                for dark in [false, true] {
                    let name = "\(state) \(sidebar ? "sidebar" : "no sidebar") \(darkPage ? "dark page" : "white page") \(dark ? "dark" : "light")"
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Example")
                    let size = NSSize(width: 1100, height: height)
                    let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: size.width, height: size.height))
                    defer { controller.window?.close() }
                    controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    controller.root.frame = NSRect(origin: .zero, size: size)
                    if !sidebar { controller.toggleBrowserSidebar(nil) }
                    controller.root.layoutSubtreeIfNeeded()
                    Self.pump(0.4)
                    let page = controller.root.cardFrame
                    let site = NSImageView(frame: page)
                    site.imageScaling = .scaleAxesIndependently
                    site.image = darkPage ? Self.busyPage(page.size, dark: true) : Self.whitePage(page.size)
                    controller.root.overlay.addSubview(site)
                    let card = CapturePreview(image: Self.pagePicture(imageSize), data: Data(), name: "Capture.png", note: nil)
                    controller.root.overlay.addSubview(card)
                    card.frame = PageCapture.previewFrame(card, page: nil, card: page, tour: nil)
                    card.layoutSubtreeIfNeeded()
                    switch state {
                    case "hover": card.debugHover()
                    case "pressed":
                        card.debugHover()
                        card.debugActions[0].isPressed = true
                    default: card.debugShowCopied()
                    }
                    card.layoutSubtreeIfNeeded()
                    Self.pump(0.4)
                    let inset = Tokens.Space.x3
                    #expect(abs(page.maxX - card.frame.maxX - inset) < 0.01 && abs(page.maxY - card.frame.maxY - inset) < 0.01, "\(name) \(card.frame) in \(page)")
                    #expect(card.frame.minY >= page.minY + inset - 0.01, "\(name) \(card.frame) in \(page)")
                    #expect(controller.root.bounds.insetBy(dx: inset, dy: inset).contains(card.frame), "\(name) \(card.frame)")
                    #expect(card.radius == Tokens.Radius.panel && card.isElevated)
                    let host = try #require(controller.window?.contentView)
                    try Self.savePNG(try Self.render(host), "polish-capture-card-window-\(state)-\(sidebar ? "sidebar" : "nosidebar")-\(darkPage ? "dark" : "white")page-\(dark ? "dark" : "light")")
                }
            }
        }
    }

    /// With the getting-started card at the bottom of the page under its corner, the card sits above it; elsewhere it
    /// keeps its corner.
    @Test func captureCardSitsAboveTheTourCard() throws {
        let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
        let page = NSRect(x: 8, y: 52, width: 1000, height: 700)
        let tour = NSRect(x: 300, y: page.maxY - 32 - 80, width: 600, height: 80)
        let above = PageCapture.previewFrame(card, page: nil, card: page, tour: tour)
        #expect(abs(above.maxY - (tour.minY - Tokens.Space.x3)) < 0.01 && !above.intersects(tour), "\(above)")
        let aside = NSRect(x: 40, y: page.maxY - 32 - 80, width: 200, height: 80)
        let corner = PageCapture.previewFrame(card, page: nil, card: page, tour: aside)
        #expect(abs(corner.maxY - (page.maxY - Tokens.Space.x3)) < 0.01, "\(corner)")
        // A page wider than the card it's in (a pane's edge under the window's): kept inside the card.
        let wide = PageCapture.previewFrame(card, page: page.insetBy(dx: -20, dy: 0), card: page, tour: nil)
        #expect(abs(page.maxX - wide.maxX - Tokens.Space.x3) < 0.01, "\(wide)")
    }

    /// Copied centered by its capitals in its capsule, its checkmark on the same middle as the capitals.
    @Test func captureCardCopiedIsCentered() throws {
        for dark in [false, true] {
            let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 800)), data: Data(), name: "Capture.png", note: nil)
            let (window, host) = Self.captureHost(card, darkApp: dark, darkPage: dark)
            defer { window.close() }
            card.debugShowCopied()
            card.layoutSubtreeIfNeeded()
            host.display()
            Self.pump(0.2)
            let rep = try Self.render(host)
            let badge = card.debugBadge.convert(card.debugBadge.bounds, to: card)
            let origin = card.frame.origin
            let ground = try #require(rep.colorAt(x: Int((origin.x + badge.minX + 4) * 2), y: Int((origin.y + badge.midY) * 2))?.usingColorSpace(.deviceRGB))
            let parts = card.debugBadgeParts
            let check = try #require(Self.inkBox(rep, parts.check.offsetBy(dx: badge.minX, dy: badge.minY).insetBy(dx: -1, dy: -2), origin: origin, ground: ground, threshold: 1.2))
            // The capital C alone: the word's first few points.
            let word = parts.word.offsetBy(dx: badge.minX, dy: badge.minY)
            let capital = try #require(Self.inkBox(rep, NSRect(x: word.minX, y: badge.minY + 2, width: 7, height: badge.height - 4), origin: origin, ground: ground, threshold: 1.2))
            #expect(abs((capital.minY - badge.minY) - (badge.maxY - capital.maxY)) <= 0.5, "caps \(capital) in \(badge)")
            #expect(abs(check.midY - capital.midY) <= 0.5, "check \(check) caps \(capital)")
            // As much room before the checkmark as after the word.
            let after = try #require(Self.inkBox(rep, word.insetBy(dx: 0, dy: 2), origin: origin, ground: ground, threshold: 1.2))
            #expect(abs((check.minX - badge.minX) - (badge.maxX - after.maxX)) <= 1, "sides \(check.minX - badge.minX) \(badge.maxX - after.maxX)")
        }
    }

    // MARK: - Window corners

    /// A window's content drawn inside the window's own rounded shape, the top-right or bottom-left `crop` of it at
    /// 4x, as `polish-<name>-<light|dark>.png`.
    static func saveCorner(_ view: NSView, radius: CGFloat, crop: NSSize, topRight: Bool, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let size = view.bounds.size
        let scale: CGFloat = 4
        let out = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(crop.width * scale), pixelsHigh: Int(crop.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
        NSColor(white: dark ? 0.3 : 0.62, alpha: 1).setFill()
        NSRect(origin: .zero, size: crop).fill()
        // The window in the crop's unflipped terms, its top-right or bottom-left corner on the crop's.
        let origin = topRight ? NSPoint(x: crop.width - size.width, y: crop.height - size.height) : .zero
        let window = NSRect(origin: origin, size: size)
        NSBezierPath(roundedRect: window, xRadius: radius, yRadius: radius).addClip()
        rep.draw(in: window, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        let png = try #require(out.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent("polish-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// An installed app's window with Site Controls open: its button in the window's corner as far from the top as
    /// from the edge, its corner the window's radius less that; the panel's right edge on the button's, as far under
    /// the toolbar as the button is in from the edge.
    @Test func appWindowSiteControlsInTheCorner() throws {
        let space = Library.shared.spaces[0].id
        let tab = Tab(url: try #require(URL(string: "about:blank")), title: "GitHub", spaceID: space)
        tab.ensureWebView()
        tab.debugShow(try #require(URL(string: "https://github.com/")))
        for dark in [false, true] {
            let window = BrowserWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 640))
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let root = WebAppRootView()
            window.contentView = root
            root.layoutSubtreeIfNeeded()
            let host = TestPageHost(tab: tab, overlay: root.overlay, window: window)
            SitePanel.toggle(in: host, from: root.strip.site)
            defer { SitePanel.closeCurrent() }
            Self.pump(0.5)
            let panel = try #require(SitePanel.shown)
            let outer = PageCardView.attachedRadius(in: window)
            #expect(outer > 0)
            let site = root.strip.site
            let button = site.convert(site.bounds, to: root)
            let inset = root.bounds.maxX - button.maxX
            #expect(abs(button.minY - inset) < 0.5, "\(button)")
            // Concentric, or round where the window's curve is wider than the button allows.
            #expect(abs(site.radius - min(outer - inset, button.height / 2)) < 0.01)
            #expect(outer - inset - site.radius <= 1, "\(site.radius) \(outer) \(inset)")
            let p = panel.convert(panel.bounds, to: root)
            #expect(abs(p.maxX - button.maxX) < 0.5, "\(p) \(button)")
            #expect(abs(p.minY - root.strip.frame.maxY - inset) < 0.5, "\(p)")
            try Self.saveCorner(root, radius: outer, crop: NSSize(width: 360, height: 160), topRight: true, "app-site-controls", dark: dark)
        }
    }

    /// The link's address in the page's bottom-left corner: in a corner rounder than its ends, the corner's radius
    /// less the pill's in from both edges, so the two curves run together; `Space.x2` in where the corner is tighter.
    @Test func linkStatusRunsWithThePageCorner() throws {
        let own = Tokens.Metric.linkStatusHeight / 2
        #expect(LinkStatusController.inset(corner: 16) == 16 - own)
        #expect(LinkStatusController.inset(corner: Tokens.Radius.card) == Tokens.Space.x2)
        #expect(LinkStatusController.inset(corner: 0) == Tokens.Space.x2)
        #expect(LinkStatusController.inset(corner: 40) == Tokens.Space.x2)
        for dark in [false, true] {
            let window = BrowserWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 640))
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let root = WebAppRootView()
            window.contentView = root
            root.layoutSubtreeIfNeeded()
            let outer = PageCardView.attachedRadius(in: window)
            let status = LinkStatusController(overlay: root.overlay)
            status.show(try #require(URL(string: "https://example.com/a/link")), in: root.overlay.bounds, corner: outer)
            Self.pump(0.3)
            let pill = try #require(root.overlay.subviews.last)
            let f = pill.convert(pill.bounds, to: root)
            #expect(abs(root.bounds.maxY - f.maxY - f.minX) < 0.5, "\(f)")
            #expect(outer <= own || abs(own + f.minX - outer) < 0.5, "\(f) \(outer)")
            try Self.saveCorner(root, radius: outer, crop: NSSize(width: 260, height: 80), topRight: false, "link-status-corner", dark: dark)
        }
    }

    /// The page card and the floating sidebar, a card's inset in from the window, are the window's radius less that
    /// inset, as macOS draws the window here.
    @Test func framedCardsAreConcentricWithTheWindow() {
        let window = BrowserWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 640))
        defer { window.close() }
        let outer = PageCardView.attachedRadius(in: window)
        #expect(abs(outer - Tokens.Metric.cardInset - Tokens.Radius.card) < 0.01, "window radius \(outer)")
    }

    // MARK: - Quit sheet

    /// A browser window's layers drawn at 2x, as the window shows them.
    static func render(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        expectCapsuleButtons(in: view)
        let layer = try #require(view.layer)
        let size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: 2, y: 2)
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        return rep
    }

    /// The quit card cut from its picture with each measured margin and gap drawn on it in points, thin lines in the
    /// card's empty margins and every number outside the card, as `quit-measured-<light|dark>.png`.
    static func saveMeasured(_ rep: NSBitmapImageRep, card: NSRect, margins: [String: CGFloat], gaps: [String: CGFloat],
                             parts: (art: NSRect, title: NSRect, message: NSRect, cancel: NSRect, quit: NSRect), dark: Bool) throws {
        let pad: CGFloat = 56
        let size = NSSize(width: (card.width + pad * 2) * 2, height: (card.height + pad * 2) * 2)
        let image = NSImage(size: size, flipped: true) { _ in
            rep.draw(in: NSRect(x: -(card.minX - pad) * 2, y: -(card.minY - pad) * 2, width: CGFloat(rep.pixelsWide), height: CGFloat(rep.pixelsHigh)),
                     from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
            let ink = NSColor(srgbRed: 1, green: 0.1, blue: 0.55, alpha: 1)
            // A point on the card, in the picture's pixels.
            func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x + pad) * 2, y: (y + pad) * 2) }
            func stroke(_ points: [NSPoint], dashed: Bool = false) {
                let path = NSBezierPath()
                path.lineWidth = 1
                if dashed { path.setLineDash([3, 3], count: 2, phase: 0) }
                path.move(to: points[0])
                points.dropFirst().forEach { path.line(to: $0) }
                ink.setStroke()
                path.stroke()
            }
            func label(_ value: CGFloat, at spot: NSPoint, alignRight: Bool = false) {
                let text = NSAttributedString(string: String(format: "%.1f", value), attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold), .foregroundColor: ink])
                let s = text.size()
                text.draw(at: NSPoint(x: alignRight ? spot.x - s.width : spot.x, y: spot.y - s.height / 2))
            }
            /// A span from y0 to y1 drawn at x inside a margin, with ticks, and its number out past the card's edge.
            func vertical(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ value: CGFloat, guideTo: CGFloat?, right: Bool) {
                stroke([at(x, y0), at(x, y1)])
                for y in [y0, y1] { stroke([at(x - 3, y), at(x + 3, y)]) }
                if let guideTo { stroke([at(x, y0), at(guideTo, y0)], dashed: true); stroke([at(x, y1), at(guideTo, y1)], dashed: true) }
                let mid = (y0 + y1) / 2, edge: CGFloat = right ? card.width : 0
                stroke([at(x, mid), at(edge + (right ? 10 : -10), mid)], dashed: true)
                label(value, at: at(edge + (right ? 12 : -12), mid), alignRight: !right)
            }
            let p = parts, w = card.width, h = card.height
            let left: CGFloat = 10
            vertical(left, 0, p.art.minY, margins["top"] ?? 0, guideTo: p.art.minX, right: false)
            vertical(left, p.art.maxY, p.title.minY, gaps["art to title"] ?? 0, guideTo: p.title.minX - 4, right: false)
            vertical(left, p.title.maxY, p.message.minY, gaps["title to message"] ?? 0, guideTo: p.message.minX - 4, right: false)
            vertical(left, p.message.maxY, p.cancel.minY, gaps["message to buttons"] ?? 0, guideTo: p.cancel.minX, right: false)
            vertical(w - left, p.quit.maxY, h, margins["bottom"] ?? 0, guideTo: nil, right: true)
            // The side margins along the buttons' row, their numbers under the card.
            let rowY = (p.cancel.minY + p.cancel.maxY) / 2
            for (x0, x1, value) in [(CGFloat(0), p.cancel.minX, margins["left"] ?? 0), (p.quit.maxX, w, margins["right"] ?? 0)] {
                stroke([at(x0, rowY), at(x1, rowY)])
                for x in [x0, x1] { stroke([at(x, rowY - 3), at(x, rowY + 3)]) }
                let mid = (x0 + x1) / 2
                stroke([at(mid, rowY), at(mid, h + 10)], dashed: true)
                label(value, at: at(mid - 8, h + 20))
            }
            return true
        }
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try png.write(to: shots.appendingPathComponent("quit-measured-\(dark ? "dark" : "light").png"))
    }

    /// The quit sheet on a browser window over a split, as `quit-<layout>-<light|dark>.png`: wide and small, with the
    /// sidebar and without: the compact card, its margins measured.
    @Test func quitSheet() throws {
        let space = Library.shared.spaces[0].id
        for (layout, size, sidebar) in [("wide", NSSize(width: 1100, height: 720), true), ("no-sidebar", NSSize(width: 1100, height: 720), false),
                                        ("small", Tokens.Metric.windowMinSize, true)] {
            for dark in [false, true] {
                try Self.onQuitWindow(space: space, size: size, sidebar: sidebar, dark: dark) { host in
                    AppDelegate.askToQuit(in: host, pausing: 0) { _ in }
                    try Self.measureQuit(in: host, name: "\(layout) \(dark ? "dark" : "light")", file: "quit-\(layout)-\(dark ? "dark" : "light")",
                                         measured: layout == "wide" ? dark : nil, twoLines: true)
                }
            }
        }
        // Downloads that pause and one that can't, as `quit-wide-mixed.png`.
        try Self.onQuitWindow(space: space, size: NSSize(width: 1100, height: 720), sidebar: true, dark: false) { host in
            AppDelegate.askToQuit(in: host, pausing: 2, losing: 1) { _ in }
            try Self.measureQuit(in: host, name: "wide mixed", file: "quit-wide-mixed", measured: nil, twoLines: false)
        }
    }

    /// The quit card in German and Russian, with their longer messages, as `quit-<lang>-<which>.png`: the same margins,
    /// the words wrapped inside them.
    @Test func quitSheetTranslated() throws {
        let space = Library.shared.spaces[0].id
        let keeps = "Your tabs and spaces will be right here when you open it again."
        let fresh = "Your tabs and spaces are saved, and History › Reopen Last Session brings them back."
        let downloads = "%lld downloads are still in progress. They pause, and you can resume them from Downloads when you open Zigzag again."
        let cancelled = "%lld more downloads can’t be paused, so they will be canceled when you quit."
        for language in ["de", "ru"] {
            let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
            func word(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }
            for (which, message, dark) in [("keeps", word(keeps), false), ("fresh", word(fresh), true),
                                           ("downloads", String.localizedStringWithFormat(word(downloads), 2), false),
                                           ("mixed", Words.sentences(String.localizedStringWithFormat(word(downloads), 2), String.localizedStringWithFormat(word(cancelled), 1)), true)] {
                #expect(message != keeps && message != fresh, "\(language) \(which) not translated")
                try Self.onQuitWindow(space: space, size: NSSize(width: 1100, height: 720), sidebar: true, dark: dark) { host in
                    ConfirmSheet.show(in: host, title: word("Quit Zigzag?"), message: message, confirmTitle: word("Quit"),
                                      picture: NSApp.applicationIconImage) { _ in }
                    try Self.measureQuit(in: host, name: "\(language) \(which)", file: "quit-\(language)-\(which)", measured: nil, twoLines: false)
                }
            }
        }
    }

    private static func onQuitWindow(space: UUID, size: NSSize, sidebar: Bool, dark: Bool, _ body: (NSView) throws -> Void) throws {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
        let second = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Hacker News")
        manager.makeSplit(first, with: second)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: size.width, height: size.height))
        defer { controller.window?.close() }
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.root.frame = NSRect(origin: .zero, size: size)
        if !sidebar { controller.toggleBrowserSidebar(nil) }
        controller.root.layoutSubtreeIfNeeded()
        Self.pump(0.4)
        let host = try #require(controller.window?.contentView)
        try body(host)
    }

    /// Measures the compact card up in `host` on its pixels, saves it as `file`.png (and the annotated copy when
    /// `measured` says light or dark), then cancels it.
    private static func measureQuit(in host: NSView, name: String, file: String, measured: Bool?, twoLines: Bool) throws {
        Self.pump(0.6)
        let sheet = try #require(host.subviews.last as? ConfirmSheet)
        let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
        let rep = try Self.render(host)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("\(file).png"))
        let inset = Tokens.Dialog.compactInset
        let card = try #require(panel as? FloatingPanelView)
        let (icon, title, message) = try #require(sheet.debugCompact)
        let W = panel.bounds.width, H = panel.bounds.height
        // Corners concentric with the capsule buttons' ends: 20 + 15.
        #expect(card.radius == 35 && card.radius == inset + Tokens.Dialog.compactButtonHeight / 2, "\(name) radius \(card.radius)")
        #expect(panel.frame.width == min(300, host.bounds.width - Tokens.Space.x6 * 2), "\(name) \(panel.frame)")
        let buttons = Self.all(panel).compactMap { $0 as? PillButton }.filter { !$0.isHidden }.map { ($0, $0.convert($0.bounds, to: panel)) }
            .sorted { $0.1.minX < $1.1.minX }
        #expect(buttons.count == 2, "\(name)")
        #expect(Set(buttons.map(\.1.width)).count == 1, "\(name) \(buttons.map(\.1))")
        // No ring on either, capsules 30 tall; the default in the deep accent with white words, light or dark.
        for (button, frame) in buttons {
            #expect(button.layer?.borderWidth == 0, "\(name) \(button.title) ring")
            #expect(button.layer?.cornerRadius == 15, "\(name) \(button.title) radius")
            #expect(frame.height == 30, "\(name) \(button.title) height \(frame.height)")
            #expect(button.font?.pointSize == 13 && button.font == Tokens.Dialog.compactTextFont(.medium), "\(name) \(button.title) font")
        }
        #expect(title.font?.pointSize == 17 && title.font == Tokens.Dialog.compactTitleFont(), "\(name) title font")
        #expect(message.font?.pointSize == 13 && message.font == Tokens.Dialog.compactTextFont(), "\(name) message font")
        if let quit = buttons.last?.0, let ink = quit.debugInk?.usingColorSpace(.sRGB) {
            #expect(ink.redComponent > 0.95 && ink.greenComponent > 0.95 && ink.blueComponent > 0.95, "\(name) Quit ink \(ink)")
        }
        // Each button's words centered by their caps.
        for (button, _) in buttons {
            for label in Self.all(button).compactMap({ $0 as? Label }) where !label.isHidden {
                let caps = label.capsSpan
                let mid = label.frame.minY + (caps.top + caps.bottom) / 2
                #expect(abs(mid - button.bounds.height / 2) < 0.5, "\(name) \(label.stringValue) \(mid)")
            }
        }
        // Everything below is measured on the picture's pixels, in points from the card's top-left corner.
        let panelInHost = panel.convert(panel.bounds, to: host)
        let origin = NSPoint(x: panelInHost.minX, y: host.isFlipped ? panelInHost.minY : host.bounds.height - panelInHost.maxY)
        let ground = try #require(rep.colorAt(x: Int((origin.x + 8) * 2), y: Int((origin.y + H / 2) * 2))?.usingColorSpace(.deviceRGB))
        func scan(_ rect: NSRect, _ threshold: CGFloat) -> NSRect? {
            let x0 = Int((origin.x + rect.minX) * 2), x1 = Int((origin.x + rect.maxX) * 2)
            let y0 = Int((origin.y + rect.minY) * 2), y1 = Int((origin.y + rect.maxY) * 2)
            var found: (Int, Int, Int, Int)?
            for y in y0..<y1 { for x in x0..<x1 {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let d = abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent) + abs(c.blueComponent - ground.blueComponent)
                guard d > threshold else { continue }
                if let f = found { found = (min(f.0, x), max(f.1, x), min(f.2, y), max(f.3, y)) } else { found = (x, x, y, y) }
            } }
            guard let f = found else { return nil }
            return NSRect(x: CGFloat(f.0) / 2 - origin.x, y: CGFloat(f.2) / 2 - origin.y, width: CGFloat(f.1 - f.0 + 1) / 2, height: CGFloat(f.3 - f.2 + 1) / 2)
        }
        func box(_ rect: NSRect, _ threshold: CGFloat) throws -> NSRect { try #require(scan(rect, threshold), "\(name) nothing drawn in \(rect)") }
        // The icon's art by its own pixels: its blue, not the gray shadow macOS draws round it on a light card, nor the
        // card, which in dark mode is near the art's dark navy.
        let art = try #require({ () -> NSRect? in
            let r = icon.convert(icon.bounds, to: panel).insetBy(dx: -2, dy: -2)
            var found: (Int, Int, Int, Int)?
            for y in Int((origin.y + r.minY) * 2)..<Int((origin.y + r.maxY) * 2) { for x in Int((origin.x + r.minX) * 2)..<Int((origin.x + r.maxX) * 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.blueComponent - c.redComponent > 0.1 else { continue }
                if let f = found { found = (min(f.0, x), max(f.1, x), min(f.2, y), max(f.3, y)) } else { found = (x, x, y, y) }
            } }
            return found.map { NSRect(x: CGFloat($0.0) / 2 - origin.x, y: CGFloat($0.2) / 2 - origin.y, width: CGFloat($0.1 - $0.0 + 1) / 2, height: CGFloat($0.3 - $0.2 + 1) / 2) }
        }(), "\(name) no icon art")
        #expect(abs(art.height - 48) <= 0.5, "\(name) icon art \(art)")
        #expect(abs(art.width - 48) <= 0.5, "\(name) icon art \(art)")
        // The title and message frames overlap, so the text is read as rows: the first run of inked rows is the
        // title, the rest the message.
        let text = title.convert(title.bounds, to: panel).union(message.convert(message.bounds, to: panel))
        var runs: [NSRect] = []
        var y = text.minY
        while y < text.maxY {
            if let row = scan(NSRect(x: text.minX, y: y, width: text.width, height: 0.5), 0.25) {
                if let last = runs.last, abs(last.maxY - row.minY) < 0.01 { runs[runs.count - 1] = last.union(row) } else { runs.append(row) }
            }
            y += 0.5
        }
        let words = try #require(runs.first, "\(name) no title")
        let rest = Array(runs.dropFirst())
        let lines = try #require(rest.first.map { first in rest.reduce(first) { $0.union($1) } }, "\(name) no message")
        let cancelBox = try box(try #require(buttons.first).1.insetBy(dx: -2, dy: -2), 0.06)
        let quitBox = try box(try #require(buttons.last).1.insetBy(dx: -2, dy: -2), 0.3)
        #expect(abs(cancelBox.height - 30) <= 0.5 && abs(quitBox.height - 30) <= 0.5, "\(name) buttons \(cancelBox) \(quitBox)")
        #expect(abs(quitBox.minX - cancelBox.maxX - 10) <= 0.5, "\(name) button gap \(quitBox.minX - cancelBox.maxX)")
        // One margin all round: the icon's art to the top, the buttons to the sides and the foot.
        let margins = ["top": art.minY, "left": cancelBox.minX, "right": W - quitBox.maxX, "bottom": H - max(cancelBox.maxY, quitBox.maxY)]
        for (side, m) in margins { #expect(abs(m - 20) <= 0.5, "\(name) \(side) margin \(m)") }
        #expect(abs(art.midX - W / 2) <= 0.5, "\(name) icon middle \(art.midX)")
        // The words inside that margin, centered.
        for text in [words, lines] {
            #expect(text.minX >= inset && W - text.maxX >= inset, "\(name) text \(text)")
            #expect(abs(text.midX - W / 2) <= 1, "\(name) text middle \(text.midX)")
        }
        let gaps = ["art to title": words.minY - art.maxY, "title to message": lines.minY - words.maxY,
                    "message to buttons": min(cancelBox.minY, quitBox.minY) - lines.maxY]
        #expect(abs(gaps["art to title", default: 0] - 14) <= 0.5, "\(name) \(gaps)")
        #expect(abs(gaps["title to message", default: 0] - 4) <= 0.5, "\(name) \(gaps)")
        #expect(abs(gaps["message to buttons", default: 0] - 20) <= 0.5, "\(name) \(gaps)")
        // The message's secondary ink at least 4.5:1 on the card.
        var ink = NSColor.black
        panel.effectiveAppearance.performAsCurrentDrawingAppearance { ink = message.textColor?.usingColorSpace(.deviceRGB) ?? .black }
        func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGFloat {
            func lin(_ c: CGFloat) -> CGFloat { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }
        let a = ink.alphaComponent
        let inkLight = luminance(ink.redComponent * a + ground.redComponent * (1 - a), ink.greenComponent * a + ground.greenComponent * (1 - a),
                             ink.blueComponent * a + ground.blueComponent * (1 - a))
        let groundLight = luminance(ground.redComponent, ground.greenComponent, ground.blueComponent)
        let contrast = (max(inkLight, groundLight) + 0.05) / (min(inkLight, groundLight) + 0.05)
        #expect(contrast >= 4.5, "\(name) message contrast \(contrast)")
        let written = message.stringValue.components(separatedBy: "\n")
        if twoLines {
            // Two lines near-equal, neither a lone word.
            #expect(written.count == 2 && written.allSatisfy { $0.split(separator: " ").count > 1 }, "\(name) \(written)")
            let messageFont = try #require(message.font)
            let widths = written.map { ($0 as NSString).size(withAttributes: [.font: messageFont]).width }
            #expect((widths.max() ?? 0) - (widths.min() ?? 0) < 40, "\(name) line widths \(widths)")
        }
        print("PanelPolishShots quit \(name) contrast=\(contrast) panel=\(panel.frame) radius=\(card.radius) art=\(art) margins=\(margins) gaps=\(gaps) buttons=\(cancelBox) \(quitBox) lines=\(written) messageHeight=\(lines.height)")
        if let dark = measured {
            try Self.saveMeasured(rep, card: NSRect(origin: origin, size: panel.bounds.size), margins: margins, gaps: gaps,
                                  parts: (art, words, lines, cancelBox, quitBox), dark: dark)
        }
        sheet.debugCancel()
        Self.pump(0.4)
    }
}

/// A page's window for Site Controls, as an installed app's or Zigzag Mini's is.
@MainActor final class TestPageHost: SitePanelPageHost {
    let tab: Tab
    let overlay: PassthroughView
    weak var window: NSWindow?
    init(tab: Tab, overlay: PassthroughView, window: NSWindow) {
        self.tab = tab
        self.overlay = overlay
        self.window = window
    }
    var listsExtensions: Bool { false }
    func copyPageURL(_ sender: Any?) {}
    func confirmClear(_ kind: WebsiteData.Kind, of tab: Tab) {}
}

final class PolishFlippedView: NSView {
    override var isFlipped: Bool { true }
}
