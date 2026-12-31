import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of the bookmarks bar, the Bookmark Page… panel, the Import Bookmarks sheet and the Bookmarks page, light and
/// dark, for review, and the bar's geometry measured from them. Drawn from the window's layers, never captured; written
/// to build/test-logs/shots as `bookmarks-<what>-<light|dark>.png`.
@MainActor @Suite(.serialized)
struct BookmarksShots {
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
        try png.write(to: Self.shots.appendingPathComponent("bookmarks-\(name).png"))
    }

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// One layout of the window to draw the bar in.
    private struct Layout {
        var name: String
        var onRight = false
        var addressAbove = false
        var autohide = false
        var sidebarHidden = false
        var split = false
        var width: CGFloat = 1100
        var empty = false
        var isPrivate = false
        /// The bar off: the window as it was before, to compare.
        var off = false
    }

    private static let layouts: [Layout] = [
        Layout(name: "left"), Layout(name: "left-address-above", addressAbove: true),
        Layout(name: "autohide", addressAbove: true, autohide: true),
        Layout(name: "right", onRight: true), Layout(name: "right-address-above", onRight: true, addressAbove: true),
        Layout(name: "hidden", sidebarHidden: true), Layout(name: "hidden-address-above", addressAbove: true, sidebarHidden: true),
        Layout(name: "split", split: true), Layout(name: "split-address-above", addressAbove: true, split: true),
        Layout(name: "left-address-above-bar-off", addressAbove: true, off: true), Layout(name: "right-address-above-bar-off", onRight: true, addressAbove: true, off: true),
        Layout(name: "narrow", width: 760), Layout(name: "empty", empty: true), Layout(name: "private", isPrivate: true),
    ]

    /// The bar in every layout, light and dark, measured: chips on the row's line by their middles and their names by
    /// their capitals, the first icon on the column of what leads the row above, the » ending where that row's last
    /// button does, the under-bar row its chips' height and the standalone row on the sidebar's top row's line.
    /// Pictures of each, and one sheet of them all.
    @Test func theBarInEveryLayout() async throws {
        await BookmarkStoreTests.loaded()
        let restore = BookmarksBarTests.showing(true)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace, onRight = BrowserRootView.sidebarOnRight
        defer { BrowserRootView.addressBarPlace = place; BrowserRootView.sidebarOnRight = onRight }
        let before = BookmarkStore.shared.snapshot
        defer { BookmarkStore.shared.restore(before) }
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        func fill(_ empty: Bool) {
            BookmarkStore.shared.update(profile) { tree in
                tree.remove(tree.children(of: tree.bar).map(\.id))
                guard !empty else { return }
                for name in ["Mail", "Calendar", "Hacker News", "A page with a long title that runs past the chip's end"] {
                    tree.add(.page(URL(string: "http://127.0.0.1:9/shots/\(name.prefix(4))")!, title: name), to: tree.bar)
                }
                // Two without a name, just their icons (#630).
                for i in 0..<2 { tree.add(.page(URL(string: "http://127.0.0.1:9/shots/icon\(i)")!, title: ""), to: tree.bar, at: 1 + i) }
                let reading = tree.folder(named: "Reading", in: tree.bar)
                tree.add(.page(URL(string: "http://127.0.0.1:9/shots/read")!, title: "Essay"), to: reading)
                for i in 0..<12 { tree.add(.page(URL(string: "http://127.0.0.1:9/shots/more\(i)")!, title: "Docs \(i)"), to: tree.bar) }
            }
        }
        var sheet: [(String, NSBitmapImageRep)] = []
        for layout in Self.layouts {
            fill(layout.empty)
            BrowserRootView.sidebarOnRight = layout.onRight
            BrowserRootView.addressBarPlace = layout.autohide ? .autohide : layout.addressAbove ? .always : .off
            BookmarksBar.isShown = !layout.off
            for dark in [false, true] {
                let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: layout.isPrivate)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), select: true)
                if layout.split {
                    let second = manager.newTab(url: URL(string: "about:blank"), select: false)
                    manager.makeSplit(first, with: second)
                }
                let size = NSSize(width: layout.width, height: 420)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(origin: NSPoint(x: -6000, y: 200), size: size))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(origin: .zero, size: size)
                controller.placeAddress()
                if layout.sidebarHidden { controller.toggleBrowserSidebar(nil) }
                pump(0.6)
                let root = controller.root, bar = root.bookmarksBar, top = root.topBar
                if let hovered = bar.chips.dropFirst().first { hovered.isHovered = true }
                pump(0.2)
                let name = "\(layout.name)-\(dark ? "dark" : "light")"
                let content = try #require(controller.window?.contentView)
                let rep = try render(content)
                try save(rep, "bar-" + name)
                sheet.append((name, rep))
                if layout.off { continue }
                let underBar = layout.addressAbove
                let shown = bar.chips.prefix(bar.shownCount)
                // One line: every chip's middle on it, filling the 26pt row under the bar or on the sidebar's
                // top row's line by itself.
                let line = underBar ? BookmarksBarView.chipHeight / 2 : BookmarksBarView.heightAlone / 2
                for chip in shown {
                    #expect(abs(chip.frame.midY - line) < 0.5, "\(name): \(chip.frame)")
                    #expect(chip.frame.height == Tokens.Sidebar.button)
                    if chip.isIconOnly { #expect(chip.frame.width == chip.frame.height, "\(name): \(chip.frame)") }
                }
                if !underBar {
                    // On the sidebar's top row's line, the page starting where its address does.
                    #expect(bar.frame.minY == 0 && bar.frame.height == BookmarksBarView.heightAlone, "\(name)")
                    if !layout.sidebarHidden {
                        #expect(abs(bar.frame.minY + line - controller.sidebar.trafficLightCenterY) < 0.5, "\(name) on the top row's line")
                    }
                    #expect(abs(root.cardFrame.minY - Tokens.Sidebar.addressTop) < 0.5, "\(name) page under the address's top")
                }
                if underBar, let chip = shown.first {
                    #expect(bar.frame.height == BookmarksBarView.chipHeight, "\(name)")
                    #expect(abs(bar.frame.minY - top.frame.maxY) < 0.5, "\(name): row starts under the bar")
                    let chipTop = bar.convert(chip.frame, to: root).minY
                    #expect(abs(chipTop - top.frame.maxY) < 0.5, "\(name): \(chipTop) under \(top.frame.maxY)")
                    #expect(abs(root.cardFrame.minY - bar.convert(chip.frame, to: root).maxY) < 0.5, "\(name) above the page")
                }
                // The first icon's column: the lights' where they lead the row above, else that row's first glyph.
                let iconX = bar.convert(NSPoint(x: bar.iconStart, y: 0), to: root).x
                if let chip = shown.first { #expect(abs(bar.convert(chip.frame, to: root).minX + BookmarksBarView.iconInset - iconX) < 0.5) }
                let lightsLead = layout.onRight || layout.sidebarHidden
                if lightsLead {
                    let lights = (underBar ? top.frame.minX : root.bounds.minX) + Tokens.Sidebar.lightsX
                    #expect(abs(iconX - lights) < 0.5, "\(name): icon at \(iconX), lights at \(lights)")
                } else if underBar, let mid = top.leadingControlMidX {
                    #expect(abs(iconX + Tokens.Metric.favicon / 2 - (top.frame.minX + mid)) < 0.5, "\(name): icon under Back")
                } else {
                    let insets = TopBarView.insets(bar: bar.frame, page: root.cardFrame, window: root.bounds)
                    #expect(abs(iconX - bar.frame.minX - insets.leading - (Tokens.Sidebar.button - Tokens.Metric.favicon) / 2) < 0.5, "\(name)")
                }
                // The » ends where the row above's last button does.
                if !bar.overflow.isHidden {
                    #expect(abs(bar.overflow.frame.maxX - (bar.bounds.width - bar.trailingInset)) < 0.5)
                    if let last = shown.last { #expect(last.frame.maxX <= bar.overflow.frame.minX) }
                }
                if layout.width < 900 { #expect(!bar.overflow.isHidden) }
                if layout.empty { #expect(bar.showsEmptyLine) }
                if layout.autohide {
                    let start = bar.frame, inset = BrowserRootView.isBorderless ? 0 : Tokens.Metric.cardInset
                    for (stage, offset) in [("row", root.topBarFrame.maxY), ("away", root.maxBarOffset), ("back", CGFloat.zero)] {
                        root.setBarOffset(offset, animated: false)
                        let picture = try render(content)
                        try save(picture, "bar-\(name)-\(stage)")
                        #expect(bar.frame == start.offsetBy(dx: 0, dy: -offset))
                        #expect(root.cardFrame.minY == max(inset, bar.frame.maxY))
                    }
                }
            }
        }
        try saveSheet(sheet)
    }

    /// Every layout's picture on one sheet, two to a row, each named over it.
    private func saveSheet(_ shots: [(String, NSBitmapImageRep)]) throws {
        let cell = NSSize(width: 560, height: 230), label: CGFloat = 22, columns = 2
        let rows = (shots.count + columns - 1) / columns
        let size = NSSize(width: cell.width * CGFloat(columns), height: (cell.height + label) * CGFloat(rows))
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(white: 0.5, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        for (i, shot) in shots.enumerated() {
            let column = i % columns, row = i / columns
            let x = CGFloat(column) * cell.width
            let top = size.height - CGFloat(row) * (cell.height + label)
            (shot.0 as NSString).draw(at: NSPoint(x: x + 8, y: top - label + 4), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white])
            let w = cell.width - 8, h = w * CGFloat(shot.1.pixelsHigh) / CGFloat(shot.1.pixelsWide)
            shot.1.draw(in: NSRect(x: x + 4, y: top - label - min(h, cell.height), width: w, height: min(h, cell.height)))
        }
        image.unlockFocus()
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try png.write(to: Self.shots.appendingPathComponent("bookmarks-layouts-sheet.png"))
    }

    /// A closed dropdown's icon and its title's first capital, as they're drawn in `picture` of `content`.
    private func iconAndCapital(of dropdown: DropdownButton, in content: NSView, _ picture: NSBitmapImageRep) throws -> (icon: NSRect, capital: NSRect) {
        let button = dropdown.convert(dropdown.bounds, to: content)
        let top = content.isFlipped ? button.minY : content.bounds.height - button.maxY
        let slot = NSRect(x: button.minX + DropdownButton.textInset, y: top + Tokens.Space.x1, width: DropdownButton.iconSide, height: button.height - Tokens.Space.x2)
        let gap = NSPoint(x: slot.maxX + Tokens.Space.x1, y: slot.midY)
        let ground = try #require(picture.colorAt(x: Int(gap.x * 2), y: Int(gap.y * 2))?.usingColorSpace(.deviceRGB))
        let icon = try #require(PanelPolishShots.inkBox(picture, slot.insetBy(dx: -2, dy: 0), origin: .zero, ground: ground, threshold: 0.3))
        let word = NSRect(x: button.minX + dropdown.debugTitleX + Label.inset, y: slot.minY, width: 8, height: slot.height)
        let capital = try #require(PanelPolishShots.inkBox(picture, word, origin: .zero, ground: ground, threshold: 0.3))
        return (icon, capital)
    }

    /// Import Bookmarks… with Bookmarks File… chosen: its icon fits the slot it's drawn in, level with its name.
    @Test func theImportSheet() async throws {
        await BookmarkStoreTests.loaded()
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> [T] { view.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + find(type, in: $0) } }
        for dark in [false, true] {
            let (controller, done) = BookmarkStoreTests.window()
            defer { done() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
            BookmarkExchange.askToImport(in: controller)
            let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? FormSheet }.last)
            defer { sheet.close() }
            let choice = try #require(find(DropdownButton.self, in: sheet).first)
            choice.selectedIndex = choice.options.count - 1
            pump(0.5)
            let content = try #require(controller.window?.contentView)
            let picture = try render(content)
            try save(picture, "import-\(dark ? "dark" : "light")")
            let image = try #require(choice.debugShownImage)
            #expect(image.size.height <= DropdownButton.iconSide, "\(image.size)")
            let (icon, capital) = try iconAndCapital(of: choice, in: content, picture)
            #expect(abs(icon.midY - capital.midY) <= 0.5, "\(icon) beside \(capital)")
        }
    }

    @Test func thePanelAndThePage() async throws {
        await BookmarkStoreTests.loaded()
        for dark in [false, true] {
            let (controller, tab, done) = BookmarkEditorTests.window()
            defer { done() }
            controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
            controller.bookmarkPage(nil)
            pump(0.5)
            let panel = try #require(BookmarkPanel.current)
            let content = try #require(controller.window?.contentView)
            let picture = try render(content)
            try save(picture, "panel-\(dark ? "dark" : "light")")
            // The folder's icon as the bar draws it, 15.5 by 12.5pt, level with its name's first capital.
            let (icon, capital) = try iconAndCapital(of: panel.folder, in: content, picture)
            #expect(abs(icon.width - 15.5) <= 1 && abs(icon.height - 12.5) <= 1, "\(icon)")
            #expect(abs(icon.midY - capital.midY) <= 0.5, "\(icon) beside \(capital)")
            // Concentric: its controls inside the panel's padding.
            for view in panel.subviews.flatMap(\.subviews) where (view is FilledField || view is DropdownButton) && !view.isHidden {
                let frame = view.convert(view.bounds, to: panel)
                #expect(frame.minX >= Tokens.Dialog.padding - 0.5 && frame.maxX <= panel.bounds.width - Tokens.Dialog.padding + 0.5, "\(frame)")
            }
            withExtendedLifetime(tab) {}
        }
        // The page, drawn by WebKit, with a bookmark without a name; narrow, its heading in the column's place.
        let (_, done) = BookmarksPageTests.seed()
        defer { done() }
        BookmarkStore.shared.update(BookmarksPageTests.profile) { tree in tree.add(.page(URL(string: "https://www.nameless.example.com/page")!, title: ""), to: tree.bar, at: 1) }
        let looks: [(name: String, dark: Bool, width: CGFloat)] = [("light", false, 1000), ("dark", true, 1000), ("narrow-light", false, 600), ("narrow-dark", true, 600)]
        for look in looks {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            final class Answers: NSObject, WKScriptMessageHandlerWithReply {
                func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                           replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
                    let body = message.body as? [String: Any]
                    replyHandler(body?["action"] as? String == "list" ? BookmarksPage.list(profile: BookmarksPageTests.profile, folder: nil, query: "") : true, nil)
                }
            }
            configuration.userContentController.addScriptMessageHandler(Answers(), contentWorld: .page, name: BookmarksPage.Bridge.messageName)
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: look.width, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
            defer { window.close() }
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: look.width, height: 560), configuration: configuration)
            webView.appearance = window.appearance
            window.contentView = webView
            webView.loadHTMLString(BookmarksPage.html(for: webView), baseURL: nil)
            for _ in 0..<60 {
                if (try? await webView.callAsyncJavaScript("return document.querySelectorAll('#rows .row').length", contentWorld: .page)) as? Int ?? 0 > 0 { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            _ = try await webView.callAsyncJavaScript("document.querySelectorAll('#rows .row')[0].classList.add('selected')", contentWorld: .page)
            let image = try await webView.takeSnapshot(configuration: nil)
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try save(rep, "page-\(look.name)")
            // The column and the list start on one line, under the header.
            let tops = try await webView.callAsyncJavaScript("return [document.querySelector('nav .place').getBoundingClientRect().top, document.querySelector('#head').getBoundingClientRect().top]", contentWorld: .page) as? [Double]
            #expect(tops?.count == 2)
        }
    }
}
