import AppKit
import Testing
@testable import Zigzag

/// Pictures of the form sheets, Settings › Downloads and the space editor, light and dark, with their layout measured:
/// rows inside the sheet's visible width, one leading edge for controls, switches at their own size. Drawn in-process
/// into build/test-logs/shots as `sheets-<name>-<light|dark>.png`.
@MainActor @Suite(.serialized) struct SheetPolishShots {
    private final class Flipped: NSView {
        override var isFlipped: Bool { true }
    }

    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private static func save(_ view: NSView, _ rect: NSRect, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.lockFocus()
        NSColor(white: dark ? 0.12 : 0.92, alpha: 1).setFill()
        NSRect(origin: .zero, size: rect.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: rect.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        image.unlockFocus()
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent("sheets-\(name)-\(dark ? "dark" : "light").png"))
    }

    private static func window(_ size: NSSize, dark: Bool) -> (NSWindow, Flipped) {
        let host = Flipped(frame: NSRect(origin: .zero, size: size))
        host.wantsLayer = true
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        return (window, host)
    }

    private static func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    // MARK: - Download rule sheets

    /// Opens the sheet, saves it, and checks its rows against the scroll view they sit in.
    private func checkSheet(_ name: String, kind: DownloadRuleAction.Kind, rule: DownloadRule?, height: CGFloat = 900,
                            extra: (FormSheet, NSView) throws -> Void = { _, _ in }) throws {
        for dark in [false, true] {
            let (window, host) = Self.window(NSSize(width: 900, height: height), dark: dark)
            defer { window.close() }
            DownloadRuleSheet.show(in: host, kind: kind, rule: rule)
            let sheet = try #require(host.subviews.compactMap { $0 as? FormSheet }.last)
            defer { sheet.close(); sheet.removeFromSuperview() }
            sheet.layoutSubtreeIfNeeded()
            let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
            try Self.save(sheet, panel.frame.insetBy(dx: -24, dy: -24).intersection(sheet.bounds), name, dark: dark)
            let scroll = try #require(Self.all(panel).compactMap { $0 as? NSScrollView }.first)
            let content = try #require(scroll.documentView)
            // Rows end inside what the clip view shows, whatever the scroller takes.
            let scrolls = content.frame.height > scroll.frame.height + 0.5
            let shown = !scrolls ? scroll.frame.width : min(scroll.contentView.bounds.width, FormSheet.clipWidth(inner: scroll.frame.width, height: scroll.frame.height, style: scroll.scrollerStyle))
            let room = shown + content.bounds.minX
            let rows = content.subviews.filter { !$0.isHidden && !($0 is Label) }
            for row in rows { #expect(row.frame.maxX <= room + 0.5, "\(name): \(row) \(row.frame) past \(room)") }
            // A switch is its own size wherever it is.
            for toggle in Self.all(content).compactMap({ $0 as? Toggle }) where !toggle.isHidden {
                #expect(toggle.frame.size == Tokens.Metric.toggleSize, "\(name): \(toggle.frame)")
            }
            // Every control beside a label starts on one edge, past the widest label; switches sit at the end, their
            // labels apart from that column.
            let labels = content.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden }
            // Labels' first letters on the message's edge.
            for label in labels { #expect(label.frame.minX == -Label.inset, "\(name): \(label.stringValue)") }
            let toggles = rows.filter { $0 is Toggle }
            let columnLabels = labels.filter { label in !toggles.contains { abs($0.frame.midY - label.frame.midY) < $0.frame.height } }
            for label in labels where !columnLabels.contains(label) {
                #expect(label.inkWidth <= label.frame.width - Label.inset, "\(name): \(label.stringValue) cut beside its switch")
            }
            if let widest = columnLabels.map({ $0.frame.minX + $0.inkWidth + Label.inset }).max() {
                let beside = rows.filter { row in
                    !(row is Toggle) && labels.contains { abs($0.frame.midY - row.frame.midY) < row.frame.height / 2 && $0.frame.minY >= row.frame.minY - 1 }
                }
                let edges = Set(beside.map { $0.frame.minX.rounded() })
                #expect(edges.count <= 1, "\(name): controls start at \(edges.sorted())")
                if let edge = edges.first { #expect(edge >= widest) }
            }
            try extra(sheet, content)
        }
    }

    private func visibleText(_ content: NSView) -> [String] {
        Self.all(content).filter { !$0.isHiddenOrHasHiddenAncestor }.compactMap { ($0 as? NSTextField)?.stringValue }
    }

    @Test func theFileTypeSheetAsksOnlyWhatApplies() throws {
        let folder = FileManager.default.temporaryDirectory.path
        var save = DownloadRule(name: "PDFs", match: .fileType, pattern: "pdf", action: DownloadRuleAction(kind: .saveToFolder))
        save.action.folderPath = folder
        try checkSheet("save-rule", kind: .saveToFolder, rule: save) { _, content in
            let text = visibleText(content)
            // Save has no private-window switch and nothing that takes tokens.
            #expect(!text.contains { $0.hasPrefix("Tokens:") })
            #expect(!text.contains(String(localized: "Allow in private windows", comment: "Label of the switch in a download rule's sheet that lets the rule run in private windows.")))
            #expect(!text.contains { $0.contains(".mobileconfig") })
        }
        var open = DownloadRule(name: "PDFs", match: .fileType, pattern: "pdf", action: DownloadRuleAction(kind: .openFile))
        open.action.openPlace = .custom
        open.action.folderPath = folder
        try checkSheet("open-rule-custom", kind: .openFile, rule: open) { _, content in
            let text = visibleText(content)
            #expect(!text.contains { $0.hasPrefix("Tokens:") })
            #expect(text.contains { $0.contains(".mobileconfig") })
        }
    }

    @Test func aTallSheetKeepsItsRowsInView() throws {
        var action = DownloadRuleAction(kind: .jsonRPC)
        action.rpcEndpoint = "http://127.0.0.1:6800/jsonrpc"
        action.rpcMethod = "aria2.addTorrent"
        let rule = DownloadRule(name: "Torrents", match: .fileType, pattern: "torrent", action: action, handoffType: .file)
        try checkSheet("handoff-rule", kind: .jsonRPC, rule: rule, height: 760) { _, content in
            // A tall field's label lines up with its first line, not its middle.
            let field = try #require(content.subviews.first { $0 is MultilineField })
            let label = try #require(content.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden && $0.frame.maxX <= field.frame.minX }
                .min { abs($0.frame.minY - field.frame.minY) < abs($1.frame.minY - field.frame.minY) })
            #expect(abs(label.frame.minY - (field.frame.minY + label.centeredY(in: Tokens.Metric.controlHeight))) < 0.5, "\(label.frame) \(field.frame)")
        }
    }

    // MARK: - Settings › Downloads

    @Test func downloadsSettingsWithAndWithoutRules() throws {
        let store = DownloadRulesStore.shared
        let testTitle = String(localized: "Test an address", comment: "A setting in Settings › Downloads: a field to type an address and see which rule takes it.")
        for dark in [false, true] {
            for withRule in [false, true] {
                var added: UUID?
                if withRule {
                    var action = DownloadRuleAction(kind: .openURL)
                    action.urlTemplate = "mpv://{encoded_link}"
                    let rule = DownloadRule(name: "Videos", match: .contains, pattern: "example.com/videos/", action: action)
                    store.add(rule)
                    added = rule.id
                }
                defer { if let added { store.remove(id: added) } }
                let settings = SettingsView(pane: .downloads)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = settings
                settings.layoutSubtreeIfNeeded()
                Self.pump(0.3)
                try Self.save(settings, settings.bounds, withRule ? "settings-downloads-rule" : "settings-downloads", dark: dark)
                let rows = Self.all(settings).compactMap { $0 as? FormRow }.filter { !$0.isHiddenOrHasHiddenAncestor && $0.window != nil }
                let test = rows.first { $0.debugTitle == testTitle }
                guard store.rules.isEmpty || withRule else { continue }
                if withRule {
                    // The test row says what it's for until something is typed.
                    let row = try #require(test)
                    #expect(!row.debugDetail.stringValue.isEmpty)
                } else {
                    // Nothing to test, so no test row; empty lists say so in one quiet line.
                    #expect(test == nil)
                    let empties = rows.filter { $0.isEmptyState && !$0.debugTitle.isEmpty && $0.debugDetail.stringValue.isEmpty }
                    #expect(empties.count == 2)
                }
            }
        }
    }

    /// Rule rows end their controls where other rows do, Delete before the switch; the order note sits under the
    /// list as Your Spaces' does, only with two rules or more.
    @Test func downloadRuleRowsAndOrderNote() throws {
        let store = DownloadRulesStore.shared
        for dark in [false, true] {
            for count in [1, 2] {
                var added: [UUID] = []
                for i in 0..<count {
                    var action = DownloadRuleAction(kind: .openURL)
                    action.urlTemplate = "mpv://{encoded_link}"
                    let rule = DownloadRule(name: "Videos \(i)", match: .contains, pattern: "example.com/videos/\(i)", action: action)
                    store.add(rule)
                    added.append(rule.id)
                }
                defer { added.forEach { store.remove(id: $0) } }
                let settings = SettingsView(pane: .downloads)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = settings
                settings.layoutSubtreeIfNeeded()
                Self.pump(0.3)
                try Self.save(settings, settings.bounds, "settings-downloads-rules-\(count)", dark: dark)
                let testTitle = String(localized: "Test an address", comment: "A setting in Settings › Downloads: a field to type an address and see which rule takes it.")
                let plain = try #require(Self.all(settings).compactMap { $0 as? FormRow }.first { $0.debugTitle == testTitle })
                let edge = plain.control.convert(plain.control.bounds, to: settings).maxX
                let boxes = settings.debugRuleBoxes
                #expect(boxes.count == count)
                for box in boxes {
                    let stack = try #require(box.headerRow.control as? NSStackView)
                    let views = stack.arrangedSubviews
                    let toggle = try #require(views.first { $0 is Toggle })
                    // Delete first, so the hidden trash leaves no gap at the end.
                    #expect(views.firstIndex { $0 === toggle } == 1, "\(views)")
                    let last = try #require(views.last).convert(try #require(views.last).bounds, to: settings).maxX
                    #expect(abs(last - edge) < 0.5, "rule controls end at \(last), other rows at \(edge)")
                }
                let group = try #require(boxes.first?.superview)
                let page = try #require(group.superview)
                let groupFrame = group.frame
                let rowTitles = Self.all(group).compactMap { ($0 as? FormRow)?.debugTitle }
                #expect(!rowTitles.contains { $0.hasPrefix("Rules run from the top") })
                let notes = Self.all(settings).compactMap { $0 as? NSTextField }
                    .filter { $0.stringValue == SettingsView.downloadRulesOrderNote && !$0.isHiddenOrHasHiddenAncestor && $0.superview != nil }
                if count < 2 {
                    #expect(notes.isEmpty)
                } else {
                    let note = try #require(notes.first)
                    let frame = note.convert(note.bounds, to: page)
                    #expect(page.isFlipped)
                    // Under the list, its first letter on the rows' text edge, as other notes under a list.
                    #expect(frame.minY >= groupFrame.maxY, "note \(frame) inside the list \(groupFrame)")
                    #expect(abs(frame.minX + Label.inset - (groupFrame.minX + Tokens.Page.groupPad)) < 0.5, "note at \(frame.minX), list at \(groupFrame.minX)")
                }
            }
        }
    }

    // MARK: - Space editor

    @Test func spaceEditor() throws {
        let space = try #require(Library.shared.spaces.first).id
        for dark in [false, true] {
            let panel = SpaceEditorPanel(spaceID: space, controller: nil)
            let size = NSSize(width: SpaceEditorPanel.width, height: panel.contentHeight)
            let (window, host) = Self.window(NSSize(width: size.width + 48, height: size.height + 48), dark: dark)
            defer { window.close() }
            panel.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            host.addSubview(panel)
            panel.layoutSubtreeIfNeeded()
            Self.pump(0.2)
            try Self.save(host, host.bounds, "space-editor", dark: dark)
            let editor = try #require(Self.all(panel).compactMap { $0 as? SpaceLookEditor }.first)
            // One circle size for "click to choose": the second color's slot and the background.
            let slot = try #require(Self.all(editor).compactMap { $0 as? AddColorSlot }.first)
            #expect(editor.backgroundSwatch.frame.size == slot.frame.size)
            // Labels before controls look as they do in form sheets.
            for label in Self.all(panel).compactMap({ $0 as? Label }) where label.superview === editor {
                #expect(label.textColor == Tokens.Color.textPrimary && label.font == Tokens.Font.body(), "\(label.stringValue)")
            }
        }
    }

    // MARK: - Pill buttons

    @Test func pillButtonsAreTrueCapsules() throws {
        for dark in [false, true] {
            let (window, host) = Self.window(NSSize(width: 260, height: 64), dark: dark)
            defer { window.close() }
            let cancel = PillButton(title: "Cancel")
            let save = PillButton(title: "Save", style: .prominent)
            cancel.frame = NSRect(x: 16, y: 16, width: cancel.intrinsicContentSize.width, height: cancel.intrinsicContentSize.height)
            save.frame = NSRect(x: cancel.frame.maxX + 8, y: 16, width: save.intrinsicContentSize.width, height: save.intrinsicContentSize.height)
            host.addSubview(cancel)
            host.addSubview(save)
            host.layoutSubtreeIfNeeded()
            try Self.save(host, host.bounds, "pills", dark: dark)
            // A capsule's ends are half circles; a continuous curve can't fit and leaves flat sides.
            for button in [cancel, save] { #expect(button.layer?.cornerCurve == .circular) }
        }
    }
}
