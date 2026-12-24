import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Every dialog with a quiet choice at the start of its button row, light and dark, at rest and hovered: that choice's
/// fill sits as far in from the panel's edge as the main button's does from the other. Drawn from the window's layers,
/// never captured; written to build/test-logs/shots as `dialog-edge-<dialog>-<light|dark>-<rest|hover>.png`.
@MainActor @Suite(.serialized)
struct DialogButtonEdgeShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    /// The panel and a margin around it, drawn from `content`'s layers.
    private func save(_ panel: NSView, in content: NSView, _ name: String) throws {
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        let layer = try #require(content.layer)
        let scale: CGFloat = 2, size = content.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: scale, y: scale)
        if layer.contentsAreFlipped() || content.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        var frame = panel.convert(panel.bounds, to: content).insetBy(dx: -24, dy: -24)
        if !content.isFlipped { frame.origin.y = size.height - frame.maxY }
        frame = frame.intersection(content.bounds)
        let cut = NSRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        let image = try #require(rep.cgImage?.cropping(to: cut))
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("dialog-edge-\(name).png"))
    }

    /// Measures the row with a quiet choice in `content`, and saves it at rest and hovered.
    private func check(_ name: String, in content: NSView, dark: Bool) throws {
        content.layoutSubtreeIfNeeded()
        let row = try #require(all(content).compactMap { $0 as? DialogButtons }.first { $0.leading.contains { !$0.isHidden } }, "\(name): no row")
        let panel = try #require(row.superview)
        let quiet = try #require(row.leading.first { !$0.isHidden }, "\(name)")
        let main = try #require(row.trailing.last { !$0.isHidden }, "\(name)")
        #expect(quiet.alphaValue == 1, "\(name): the quiet choice stepped aside")
        let q = quiet.convert(quiet.bounds, to: panel), m = main.convert(main.bounds, to: panel)
        let left = q.minX, right = panel.bounds.width - m.maxX
        print("dialog-edge \(name) \(dark ? "dark" : "light"): quiet fill \(left)pt from the left edge, main \(right)pt from the right")
        #expect(abs(left - right) < 0.5, "\(name): quiet fill \(left)pt from the left, main \(right)pt from the right")
        #expect(left >= right - 0.5, "\(name): quiet fill closer to its edge than the main button")
        #expect(abs(q.minY - m.minY) < 0.5 && abs(q.height - m.height) < 0.5, "\(name): \(q) beside \(m)")
        // Pressed at its very edge.
        let edge = quiet.convert(NSPoint(x: 1, y: quiet.bounds.midY), to: row.superview)
        #expect(row.hitTest(edge) === quiet, "\(name): its edge isn't pressable")
        let look = dark ? "dark" : "light"
        try save(panel, in: content, "\(name)-\(look)-rest")
        quiet.isHovered = true
        try save(panel, in: content, "\(name)-\(look)-hover")
        quiet.isHovered = false
    }

    private func window(dark: Bool) -> (BrowserWindowController, NSView, () -> Void) {
        let (controller, done) = BookmarkStoreTests.window()
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        return (controller, controller.window!.contentView!, done)
    }

    @Test func whatsNew() throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { WhatsNewSheet.makeRoom(in: controller.window); done() }
            WhatsNewSheet.present(in: controller)
            pump(0.6)
            try check("whats-new", in: content, dark: dark)
        }
    }

    /// What's New on a beta after the first, with the new points on top.
    @Test func whatsNewOnABeta() throws {
        let since = WhatsNew.SinceBeta(title: "New in beta 9", sections: WhatsNew.sections.prefix(2).map {
            WhatsNew.Section(title: $0.title, items: Array($0.items.prefix(1)))
        })
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { WhatsNewSheet.makeRoom(in: controller.window); done() }
            WhatsNewSheet.present(in: controller, sinceBeta: since)
            pump(0.6)
            try check("whats-new-beta", in: content, dark: dark)
        }
    }

    @Test func savePassword() throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { SavePasswordPrompt.debugClose(); done() }
            _ = controller.tabManager.newTab(url: URL(string: "https://example.com")!, select: true)
            SavePasswordPrompt.debugPreview(in: controller)
            pump(0.6)
            // An off-screen window is never key, so the prompt waits hidden: shown here where it would come in.
            let prompt = try #require(all(content).first { $0 is SavePasswordPrompt })
            prompt.setFrameOrigin(NSPoint(x: 600, y: 120))
            prompt.isHidden = false
            try check("save-password", in: content, dark: dark)
        }
    }

    @Test func bookmarkAdded() async throws {
        await BookmarkStoreTests.loaded()
        for dark in [false, true] {
            let (controller, tab, done) = BookmarkEditorTests.window()
            defer { done() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
            controller.bookmarkPage(nil)
            pump(0.5)
            try check("bookmark", in: try #require(controller.window?.contentView), dark: dark)
            withExtendedLifetime(tab) {}
        }
    }

    @Test(arguments: ["block-dialogs", "saved-passwords"]) func pageDialog(_ kind: String) async throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { done() }
            let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            page.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            content.addSubview(page)
            let origin = try #require(Origin(URL(string: "https://example.com")))
            let login = Credential(id: UUID(), origin: origin, username: "student", title: "", notes: "", otpAuth: "", created: Date(), modified: Date())
            let saved = kind == "saved-passwords" ? PageDialogSheet.SavedLogins(logins: [login], origin: origin, fill: { _ in nil }) : nil
            let asking = Task { await PageDialogSheet.ask(in: controller.window!, title: "example.com says", message: "Hello", showsCancel: true,
                                                          offersBlock: kind == "block-dialogs", page: page, savedLogins: saved) }
            let deadline = Date().addingTimeInterval(2)
            while !page.subviews.contains(where: { $0 is PageDialogSheet }), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
            pump(0.5)
            try check(kind, in: content, dark: dark)
            PageDialogSheet.cancel(for: page)
            _ = await asking.value
            page.removeFromSuperview()
        }
    }
}

/// Dialogs and notes in a short or narrow pane or window keep their buttons inside it.
@MainActor @Suite(.serialized)
struct DialogFitTests {
    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private func expectInside(_ row: DialogButtons, _ host: NSView, _ name: String) {
        let buttons = (row.leading + row.trailing).filter { !$0.isHidden && $0.alphaValue > 0 }
        #expect(!buttons.isEmpty)
        for button in buttons {
            let f = button.convert(button.bounds, to: host)
            #expect(f.minX >= -0.5 && f.maxX <= host.bounds.width + 0.5 && f.minY >= -0.5 && f.maxY <= host.bounds.height + 0.5,
                    "\(name): \(button.title) \(f) outside \(host.bounds)")
        }
    }

    /// A long message in a short pane gives up lines; the stacked buttons stay in the pane.
    @Test func aPageDialogInAShortPane() async throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let content = try #require(controller.window?.contentView)
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 280))
        content.addSubview(page)
        let message = String(repeating: "A long message from the page that goes on and on. ", count: 12)
        let asking = Task { await PageDialogSheet.ask(in: controller.window!, title: "example.com says", message: message, showsCancel: true,
                                                      offersBlock: true, page: page, savedLogins: nil) }
        let deadline = Date().addingTimeInterval(2)
        while !page.subviews.contains(where: { $0 is PageDialogSheet }), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        pump(0.5)
        let sheet = try #require(page.subviews.first { $0 is PageDialogSheet })
        sheet.layoutSubtreeIfNeeded()
        let row = try #require(all(sheet).compactMap { $0 as? DialogButtons }.first)
        #expect(row.isStacked(in: row.bounds.width))
        expectInside(row, page, "page dialog")
        PageDialogSheet.cancel(for: page)
        _ = await asking.value
        page.removeFromSuperview()
    }

    /// In a narrow window the extension sheet is no wider than it, its buttons stacked when they can't sit in a row,
    /// and it hangs as far from the top as every other card there.
    @Test func anExtensionSheetInANarrowWindow() throws {
        let content = ExtensionSheet.Content(
            icon: nil, title: "Dark Reader", subtitle: "4.9.96",
            heading: "It will be able to",
            report: ExtensionReport(requesting: ["tabs", "storage"], patterns: ["<all_urls>"], id: "eimadpbcbfnmbkopoojfekhnkhdbieeh"),
            confirm: "Add Extension to This Profile Anyway", cancel: "Cancel")
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 320, height: 640), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = FlippedView(frame: NSRect(x: 0, y: 0, width: 320, height: 640))
        window.contentView = host
        defer { ExtensionSheet.debugCancel() }
        ExtensionSheet.present(content, over: host, onConfirm: {})
        pump(0.4)
        let sheet = try #require(host.subviews.first { $0 is ExtensionSheet })
        sheet.layoutSubtreeIfNeeded()
        #expect(sheet.frame.minX >= 0 && sheet.frame.maxX <= host.bounds.width, "\(sheet.frame)")
        #expect(sheet.frame.minY == Tokens.Space.x3, "\(sheet.frame)")
        let row = try #require(all(sheet).compactMap { $0 as? DialogButtons }.first)
        #expect(row.isStacked(in: row.bounds.width))
        expectInside(row, host, "extension sheet")
    }

    /// Zigzag Mini's first-link note in the shortest Mini window: its buttons stay inside it.
    @Test func theMiniLinksNoteInAShortWindow() throws {
        let size = Tokens.Metric.miniWindowMinSize
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let overlay = FlippedView(frame: NSRect(origin: .zero, size: size))
        window.contentView = overlay
        let note = MiniLinksNote(accent: Tokens.Color.accent)
        note.anchor = { NSRect(x: size.width - 60, y: 40, width: 40, height: 28) }
        note.show(over: overlay)
        defer { note.takeDown(instantly: true) }
        pump(0.4)
        note.layoutSubtreeIfNeeded()
        #expect(note.frame.maxY <= overlay.bounds.height, "\(note.frame)")
        let row = try #require(all(note).compactMap { $0 as? DialogButtons }.first)
        expectInside(row, overlay, "mini note")
    }
}

/// Every dialog on the shared button row, in the run's language (ZIGZAG_TEST_LANGUAGE, like de or ru), light and dark:
/// each button as wide as its words, none on another, all inside the panel's padding, none stepped aside. Written to
/// build/test-logs/shots as `rows-<dialog>-<language>-<light|dark>.png`.
@MainActor @Suite(.serialized)
struct ButtonRowShots {
    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    private var language: String { PseudoLocale.language ?? "en" }

    private func check(_ name: String, in content: NSView, dark: Bool, pad: CGFloat = Tokens.Dialog.padding) throws {
        content.layoutSubtreeIfNeeded()
        let row = try #require(all(content).compactMap { $0 as? DialogButtons }.first { !$0.isHiddenOrHasHiddenAncestor }, "\(name): no row")
        let panel = try #require(row.superview)
        panel.layoutSubtreeIfNeeded()
        row.layoutSubtreeIfNeeded()
        let buttons = (row.leading + row.trailing).filter { !$0.isHidden }.map { ($0, $0.convert($0.bounds, to: panel)) }
        for (button, f) in buttons {
            #expect(button.alphaValue == 1, "\(name): \(button.title) stepped aside")
            #expect(f.width >= button.fittingWidth - 0.5, "\(name): \(button.title) \(f.width) < \(button.fittingWidth)")
            #expect(f.minX >= pad - 0.5 && f.maxX <= panel.bounds.width - pad + 0.5, "\(name): \(button.title) \(f) in \(panel.bounds)")
            #expect(f.maxY <= panel.bounds.height - pad + 0.5, "\(name): \(button.title) \(f) past the foot of \(panel.bounds)")
            for label in all(button).compactMap({ $0 as? Label }) where !label.isHidden {
                #expect(label.frame.minX >= 0 && label.frame.maxX <= button.bounds.width, "\(name): \(label.stringValue) spills")
                let caps = label.capsSpan
                #expect(abs(label.frame.minY + (caps.top + caps.bottom) / 2 - button.bounds.height / 2) < 0.5, "\(name): \(label.stringValue) off center")
            }
        }
        for (i, a) in buttons.enumerated() { for b in buttons[(i + 1)...] {
            #expect(!a.1.intersects(b.1), "\(name): \(a.0.title) on \(b.0.title)")
        } }
        print("rows \(name) \(language): \(panel.bounds.width)pt wide, \(row.isStacked(in: row.bounds.width) ? "stacked" : "in a row")")
        try PanelPolishShots.savePNG(try PanelPolishShots.render(content), "rows-\(name)-\(language)-\(dark ? "dark" : "light")")
    }

    private func window(dark: Bool) -> (BrowserWindowController, NSView, () -> Void) {
        let (controller, done) = BookmarkStoreTests.window()
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        return (controller, controller.window!.contentView!, done)
    }

    @Test func savePassword() throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { SavePasswordPrompt.debugClose(); done() }
            _ = controller.tabManager.newTab(url: URL(string: "https://example.com")!, select: true)
            SavePasswordPrompt.debugPreview(in: controller)
            pump(0.6)
            // An off-screen window is never key, so the prompt waits hidden: shown here where it would come in.
            let prompt = try #require(all(content).first { $0 is SavePasswordPrompt })
            prompt.setFrameOrigin(NSPoint(x: 500, y: 120))
            prompt.isHidden = false
            try check("save-password", in: content, dark: dark)
            #expect(all(prompt).compactMap { $0 as? FilledField }.map(\.frame.height) == [Tokens.Metric.controlHeight])
        }
    }

    @Test func pageDialog() async throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { done() }
            let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            page.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            content.addSubview(page)
            let asking = Task { await PageDialogSheet.ask(in: controller.window!, title: "example.com", message: "Hello", showsCancel: true,
                                                          offersBlock: true, page: page, savedLogins: nil) }
            let deadline = Date().addingTimeInterval(2)
            while !page.subviews.contains(where: { $0 is PageDialogSheet }), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
            pump(0.5)
            try check("page-dialog", in: content, dark: dark)
            PageDialogSheet.cancel(for: page)
            _ = await asking.value
            page.removeFromSuperview()
        }
    }

    @Test func extensionSheet() throws {
        let content = ExtensionSheet.Content(
            icon: nil, title: "Dark Reader", subtitle: "4.9.96",
            heading: String(localized: "It will be able to", comment: "Heading over the list of what an extension can do, in the sheet that asks before adding it."),
            report: ExtensionReport(requesting: ["tabs", "storage"], patterns: ["<all_urls>"], id: "eimadpbcbfnmbkopoojfekhnkhdbieeh"),
            confirm: String(localized: "Add Extension", comment: "Button that adds the extension, in the sheet that asks first."),
            cancel: String(localized: "Cancel", comment: "Button that closes a sheet without doing anything."))
        for dark in [false, true] {
            let (controller, host, done) = window(dark: dark)
            defer { ExtensionSheet.debugCancel(); done() }
            ExtensionSheet.present(content, in: controller, onConfirm: {})
            pump(0.6)
            try check("extension", in: host, dark: dark)
        }
    }

    @Test func bookmark() async throws {
        await BookmarkStoreTests.loaded()
        for dark in [false, true] {
            let (controller, tab, done) = BookmarkEditorTests.window()
            defer { done() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
            controller.bookmarkPage(nil)
            pump(0.5)
            try check("bookmark", in: try #require(controller.window?.contentView), dark: dark)
            withExtendedLifetime(tab) {}
        }
    }

    @Test func whatsNew() throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { WhatsNewSheet.makeRoom(in: controller.window); done() }
            WhatsNewSheet.present(in: controller)
            pump(0.6)
            try check("whats-new", in: content, dark: dark, pad: Tokens.Space.x6)
        }
    }

    @Test func updateNote() throws {
        for dark in [false, true] {
            let (controller, content, done) = window(dark: dark)
            defer { WhatsNewOffer.close(in: controller); done() }
            WhatsNewOffer.show(in: controller)
            pump(0.6)
            try check("update-note", in: content, dark: dark)
        }
    }

    @Test func miniNote() throws {
        for dark in [false, true] {
            let (window, host) = PanelPolishShots.host(NSSize(width: 480, height: 300), dark: dark, margin: 0)
            defer { window.close() }
            let note = MiniLinksNote(accent: .controlAccentColor)
            note.anchor = { NSRect(x: 420, y: 8, width: 28, height: 28) }
            note.show(over: host)
            pump(0.6)
            try check("mini-note", in: host, dark: dark, pad: CardOverThePage.pad)
        }
    }
}
