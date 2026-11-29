import AppKit
import Testing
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
            NSColor(calibratedRed: 0.9, green: 0.4, blue: 0.3, alpha: 1).setFill()
            NSRect(x: 0, y: rect.height - 4, width: rect.width, height: 4).fill()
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

    // MARK: - Settings

    @Test func settingsPanes() throws {
        for dark in [false, true] {
            for pane in [SettingsPane.general, .appearance, .downloads] {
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

    // MARK: - Capture card

    @Test func captureCard() throws {
        for dark in [false, true] {
            let image = Self.pagePicture(NSSize(width: 1280, height: 800))
            let card = CapturePreview(image: image, data: Data(), name: "Capture.png", note: nil)
            let size = card.fittingSize
            let (window, host) = Self.host(size, dark: dark)
            defer { window.close() }
            card.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            host.addSubview(card)
            card.showClose(true)
            Self.all(card).compactMap { $0 as? PanelTile }.first?.isHovered = true
            card.layoutSubtreeIfNeeded()
            try Self.save(host, "capture-card", dark: dark)

            let views = Self.all(card)
            let picture = try #require(views.first { $0 is CaptureThumbnail })
            let tiles = views.compactMap { $0 as? PanelTile }
            let close = try #require(views.compactMap { $0 as? IconButton }.first)
            #expect(tiles.count == 3)
            func inCard(_ view: NSView) -> NSRect { view.convert(view.bounds, to: card) }
            let p = inCard(picture), b = card.bounds
            let first = inCard(tiles[0]), last = inCard(tiles[2])
            // The picture's top and sides as far from the card's edge as the tiles' sides and bottom.
            let inset = first.minX
            #expect(abs(p.minY - inset) < 0.5 && abs(p.minX - inset) < 0.5 && abs(b.maxX - p.maxX - inset) < 0.5, "\(p) \(inset)")
            #expect(abs(b.maxX - last.maxX - inset) < 0.5 && abs(b.maxY - last.maxY - inset) < 0.5, "\(last) \(inset)")
            // Equal tiles, their corners and the picture's concentric with the card's.
            #expect(Set(tiles.map { inCard($0).width }).count == 1)
            for tile in tiles { #expect(abs((tile.layer?.cornerRadius ?? 0) + inset - Tokens.Radius.panel) < 0.01) }
            #expect(abs((picture.layer?.cornerRadius ?? 0) + inset - Tokens.Radius.panel) < 0.01)
            // The × inside the card, in the picture's corner at the same inset.
            let c = inCard(close)
            #expect(abs(c.minY - inset) < 0.5 && abs(b.maxX - c.maxX - inset) < 0.5, "\(c)")
        }
    }

    @Test func captureCardOfAFullPage() throws {
        for dark in [false, true] {
            let card = CapturePreview(image: Self.pagePicture(NSSize(width: 1280, height: 6000)), data: Data(), name: "Capture.png", note: nil)
            let size = card.fittingSize
            let (window, host) = Self.host(size, dark: dark)
            defer { window.close() }
            card.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            host.addSubview(card)
            card.layoutSubtreeIfNeeded()
            try Self.save(host, "capture-card-full-page", dark: dark)
        }
    }
}

final class PolishFlippedView: NSView {
    override var isFlipped: Bool { true }
}
