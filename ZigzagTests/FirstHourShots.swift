import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of what a new Mac's first hour shows: error pages, the find bar and Report a Problem, light and dark,
/// sidebar left, right and hidden, with their layout measured. Drawn in process, never captured from the screen;
/// written to build/test-logs/shots as `first-<name>.png`.
@MainActor @Suite(.serialized)
struct FirstHourShots {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done?.resume(); done = nil }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { done?.resume(); done = nil }
    }

    static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    static func write(_ image: NSImage, _ name: String, dark: Bool) throws {
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try png.write(to: shots.appendingPathComponent("first-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// An error page's HTML loaded in a window of `size`, then measured and drawn.
    private func errorPage(_ error: NSError, _ name: String, canGoBack: Bool = true, proceed: Bool = false, size: NSSize = NSSize(width: 900, height: 600)) async throws {
        let url = try #require(URL(string: "https://example.com/some/page"))
        for dark in [false, true] {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let frame = NSRect(origin: .zero, size: size)
            let webView = WKWebView(frame: frame, configuration: configuration)
            let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = webView
            let theme = Brand.Theme.for(webView)
            let html = ErrorPage.html(error: error, url: url, canGoBack: canGoBack, proceedLink: proceed ? URL(string: "https://example.com/") : nil,
                                      style: PageStyle.css(theme: theme), nonce: "shot")
            let loading = Loading()
            webView.navigationDelegate = loading
            await withCheckedContinuation { done in
                loading.done = done
                webView.loadHTMLString(html, baseURL: nil)
            }
            withExtendedLifetime(loading) {}
            try await Task.sleep(for: .milliseconds(400))
            // The buttons share one height and sit on one line; nothing runs off the page's side.
            let read = """
            const buttons = [...document.querySelectorAll('.actions [data-action]')].map((e) => e.getBoundingClientRect());
            const wide = [...document.querySelectorAll('body *')].filter((e) => e.offsetParent && e.getBoundingClientRect().right > document.documentElement.clientWidth + 0.5).length;
            return { heights: buttons.map((b) => b.height), tops: buttons.map((b) => b.top), wide };
            """
            let r = try #require(try await webView.callAsyncJavaScript(read, contentWorld: .page) as? [String: Any])
            let heights = r["heights"] as? [Double] ?? [], tops = r["tops"] as? [Double] ?? []
            #expect(Set(heights.map { $0.rounded() }).count <= 1, "\(name) button heights \(heights)")
            #expect(Set(tops.map { $0.rounded() }).count <= 1, "\(name) button tops \(tops)")
            #expect((r["wide"] as? Int ?? 0) == 0, "\(name) has something wider than the page")
            let picture = try await webView.takeSnapshot(configuration: nil)
            try Self.write(picture, "error-\(name)", dark: dark)
        }
    }

    @Test func errorPages() async throws {
        try await errorPage(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet), "offline", canGoBack: false)
        try await errorPage(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost), "not-found")
        try await errorPage(NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), "certificate", proceed: true)
        try await errorPage(NSError(domain: ErrorPage.crashDomain, code: 1), "crashed")
        // A narrow window: the same page, stacked.
        try await errorPage(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut), "timed-out-narrow", size: NSSize(width: 420, height: 560))
    }

    // MARK: - In a window

    private static func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// The window's layers drawn at 2x.
    private func save(_ view: NSView, _ name: String) throws {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let layer = try #require(view.layer)
        let scale: CGFloat = 2, size = view.bounds.size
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
        try png.write(to: Self.shots.appendingPathComponent("first-\(name).png"))
    }

    /// A window off screen with one page, for each look and sidebar place.
    private func eachLayout(_ body: (BrowserWindowController, Tab, String) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("first-hour-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("page.html")
        try "<title>Recipes</title><h1>Recipes</h1><p>Apple pie, pear tart and apple crumble.</p>".write(to: url, atomically: true, encoding: .utf8)
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        for dark in [false, true] {
            for place in ["left", "right", "hidden"] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let tab = Tab(url: url, title: "Recipes", spaceID: space)
                manager.adopt([tab], in: space)
                manager.select(tab)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
                defer {
                    controller.root.setSidebarOnRight(false, animated: false)
                    controller.root.setSidebarVisible(true, animated: false)
                    controller.window?.close()
                }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.setSidebarOnRight(place == "right", animated: false)
                controller.root.setSidebarVisible(place != "hidden", animated: false)
                controller.root.layoutSubtreeIfNeeded()
                _ = await until { tab.webView?.url == url && tab.webView?.isLoading == false }
                try await body(controller, tab, "\(place)-\(dark ? "dark" : "light")")
            }
        }
    }

    /// The find bar with matches and with none: with nothing found, its arrows are dimmed, since they have
    /// nowhere to go.
    @Test func findBar() async throws {
        try await eachLayout { controller, _, name in
            controller.showFindBar(nil)
            let editor = try #require(controller.window?.firstResponder as? NSTextView)
            #expect(!controller.findBar.debugArrowsEnabled, "arrows with nothing typed")
            editor.insertText("apple", replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(await until { controller.findBar.debugCount.contains("2") }, "\(controller.findBar.debugCount)")
            #expect(controller.findBar.debugArrowsEnabled)
            Self.pump(0.4)
            try save(controller.root, "find-\(name)")
            editor.insertText("zz", replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(await until { !controller.findBar.debugArrowsEnabled }, "\(controller.findBar.debugCount)")
            try save(controller.root, "find-none-\(name)")
            controller.showFindBar(nil)
            Self.pump(0.3)
        }
    }

    /// Report a Problem's sheet, over the page wherever the sidebar is.
    @Test func reportSheet() async throws {
        try await eachLayout { controller, _, name in
            ProblemReport.show(in: controller)
            Self.pump(0.6)
            try save(controller.root, "report-\(name)")
            if let sheet = controller.root.overlay.subviews.compactMap({ $0 as? FormSheet }).last { sheet.debugAnswer(false) }
            Self.pump(0.4)
        }
    }

    /// The sheet that asks before adding an extension, over the page wherever the sidebar is: its buttons on the
    /// panel's padding, the quiet one inside it.
    @Test func extensionSheet() async throws {
        let content = ExtensionSheet.Content(
            icon: nil, title: "Add Dark Reader?", subtitle: "Chrome extension, version 4.9.96",
            heading: String(localized: "It will be able to", comment: "Heading over the list of what an extension can do, in the sheet that asks before adding it."),
            report: ExtensionReport(requesting: ["tabs", "storage", "contextMenus"], patterns: ["<all_urls>"], id: "eimadpbcbfnmbkopoojfekhnkhdbieeh"),
            confirm: String(localized: "Add Extension", comment: "Button that adds the extension, in the sheet that asks first."),
            cancel: String(localized: "Cancel", comment: "Button that closes a sheet without doing anything."))
        try await eachLayout { controller, _, name in
            let sheet = ExtensionSheet.present(content, in: controller, onConfirm: {})
            Self.pump(0.6)
            try save(controller.root, "extension-sheet-\(name)")
            let pad = Tokens.Dialog.padding
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            for button in all(sheet).compactMap({ $0 as? PillButton }) where !button.isHidden && button.style != .quiet {
                let f = button.convert(button.bounds, to: sheet)
                #expect(abs(sheet.bounds.maxY - f.maxY - pad) < 0.5 || abs(f.minY - pad) < 0.5, "\(name) button \(f) in \(sheet.bounds)")
                #expect(f.maxX <= sheet.bounds.maxX - pad + 0.5, "\(name) button \(f) past the padding")
            }
            // Wherever the sidebar is, the sheet sits over the page, not the sidebar.
            let card = controller.root.convert(controller.root.cardFrame, to: sheet.superview)
            #expect(card.contains(NSPoint(x: sheet.frame.midX, y: sheet.frame.midY)), "\(name) sheet \(sheet.frame) off the page \(card)")
            ExtensionSheet.debugCancel()
            Self.pump(0.4)
        }
    }

    /// The Import window with a few browsers to bring from, and with none.
    @Test func importWindow() throws {
        for dark in [false, true] {
            for (kind, sources) in [("some", ImportLayoutTests.files(3)), ("none", [])] {
                let view = ImportView(presentation: .window, detect: { sources })
                let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 560, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.backgroundColor = Tokens.Color.formBackground
                view.wantsLayer = true
                window.contentView = view
                let shown = ImportLayoutTests.laidOut(view, height: 640)
                ImportLayoutTests.expectNothingPiled(shown)
                if !sources.isEmpty {
                    // Each browser's icon on the title's edge, the window's one leading margin.
                    let title = try #require(shown.compactMap { $0 as? Label }.min { $0.frame.minY < $1.frame.minY })
                    let edge = ImportLayoutTests.place(title).minX
                    let rows = PanelPolishShots.all(view).filter { String(describing: type(of: $0)) == "SourceRow" && !$0.isHidden }
                    #expect(rows.count == sources.count)
                    for row in rows {
                        let icon = try #require(row.subviews.compactMap { $0 as? NSImageView }.min { $0.frame.minX < $1.frame.minX })
                        let x = ImportLayoutTests.place(icon).minX
                        #expect(abs(x - edge) < 0.5, "icon at \(x), title at \(edge)")
                    }
                    // Choose File…'s words start under the choices', where every label's words start.
                    let file = try #require(shown.compactMap { $0 as? PillButton }.first { $0.style == .quiet })
                    let words = ImportLayoutTests.place(file).minX + file.textInset
                    #expect(abs(words - edge - Label.inset) < 0.5, "Choose File… starts at \(words), the choices at \(edge + Label.inset)")
                }
                Self.pump(0.3)
                try save(view, "import-\(kind)-\(dark ? "dark" : "light")")
            }
        }
    }

    /// The welcome window's hello and every step, light and dark, at its own size.
    @Test func welcomeSteps() throws {
        // Files of its own to bring from, so no run reads a real browser's folders.
        let detect = OnboardingView.detectSources
        defer { OnboardingView.detectSources = detect }
        OnboardingView.detectSources = { ImportLayoutTests.files(2) }
        for dark in [false, true] {
            let size = NSSize(width: 1000, height: 660)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.backgroundColor = Tokens.Color.formBackground
            let view = OnboardingView(frame: NSRect(origin: .zero, size: size))
            window.contentView = view
            for step in OnboardingView.Step.allCases {
                view.show(step, animated: false)
                // One browser checked, one not: both boxes read on the card in light and dark.
                if step == .bring { view.debugChoose("zigzag-layout-0.csv", on: true) }
                Self.pump(step == .hello ? 1.6 : 0.6)
                try save(view, "welcome-\(step)-\(dark ? "dark" : "light")")
                if step == .bring {
                    // The line under each browser's name says something from the start, counted or not.
                    let rows = PanelPolishShots.all(view).filter { String(describing: type(of: $0)) == "BrowserRow" }
                    #expect(rows.count == 2)
                    for row in rows {
                        let lines = row.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden }
                        #expect(lines.count == 2 && lines.allSatisfy { !$0.stringValue.isEmpty })
                    }
                    // The line between them stops as far from the end as the rows' own marks and buttons.
                    let first = try #require(rows.first)
                    let line = try #require(first.superview?.subviews.first { $0 is ColorView })
                    #expect(line.frame.maxX == first.frame.maxX - Tokens.Space.x4)
                }
            }
        }
    }

    /// No other browser on this Mac: the import step says so and what can still come over, with a button for a file,
    /// all inside the card. A chosen file takes the note's place.
    @Test func welcomeWithNoBrowsers() throws {
        let detect = OnboardingView.detectSources
        defer { OnboardingView.detectSources = detect }
        OnboardingView.detectSources = { [] }
        for dark in [false, true] {
            let size = NSSize(width: 1000, height: 660)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let view = OnboardingView(frame: NSRect(origin: .zero, size: size))
            window.contentView = view
            view.show(.bring, animated: false)
            Self.pump(0.4)
            let title = String(localized: "Choose File…", comment: "Button in the Import window: choose a passwords export or Safari export file.")
            func shown() -> PillButton? { PanelPolishShots.all(view).compactMap { $0 as? PillButton }.first { $0.title == title && !$0.isHidden } }
            func says(_ words: String) -> Bool { PanelPolishShots.all(view).contains { ($0 as? NSTextField)?.stringValue == words && !$0.isHidden } }
            let button = try #require(shown())
            #expect(button.style == .plain)
            #expect(says(ImportEmptyState.headingText) && says(ImportEmptyState.noteText))
            let card = try #require(button.superview?.superview)
            let box = card.convert(card.bounds, to: view), frame = button.convert(button.bounds, to: view)
            #expect(box.contains(frame), "the button \(frame) runs out of its card \(box)")
            try save(view, "welcome-bring-none-\(dark ? "dark" : "light")")
            // Measured in the picture: as much room above the heading as below the button, and one leading edge.
            let url = Self.shots.appendingPathComponent("first-welcome-bring-none-\(dark ? "dark" : "light").png")
            let rep = try #require(NSBitmapImageRep(data: try Data(contentsOf: url)))
            let s: CGFloat = 2
            let (x0, x1) = (Int((box.minX + 12) * s), Int((box.maxX - 12) * s))
            let (y0, y1) = (Int((box.minY + 12) * s), Int((box.maxY - 12) * s))
            let paper = try #require(rep.colorAt(x: x0, y: y0))
            func ink(_ x: Int, _ y: Int) -> Bool {
                guard let c = rep.colorAt(x: x, y: y) else { return false }
                return abs(c.brightnessComponent - paper.brightnessComponent) > 0.25
            }
            let rows = (y0..<y1).filter { y in (x0..<x1).contains { ink($0, y) } }
            let top = try #require(rows.first)
            let above = CGFloat(top) / s - box.minY, below = box.maxY - frame.maxY
            #expect(abs(above - below) <= 2, "\(dark ? "dark" : "light"): \(above) above the words, \(below) below the button")
            // The heading's first ink, in its own band of rows.
            let gap = try #require(zip(rows, rows.dropFirst()).first { $1 - $0 > 4 })
            let left = try #require((x0..<x1).first { x in (top...gap.0).contains { ink(x, $0) } })
            #expect(abs(CGFloat(left) / s - frame.minX) <= 2, "the heading starts at \(CGFloat(left) / s), the button at \(frame.minX)")

            view.debugBring(URL(fileURLWithPath: "/tmp/zigzag-passwords.csv"))
            Self.pump(0.3)
            #expect(button.isHidden && !says(ImportEmptyState.headingText) && !says(ImportEmptyState.noteText))
            #expect(shown() != nil, "nothing to choose another file with")
            // The line under its name says what's happening, then how it went.
            #expect(says(String(localized: "Bringing it over…", comment: "Under a browser's name in the Import window while importing from it.")))
            try save(view, "welcome-bring-file-\(dark ? "dark" : "light")")
            var failed = ImportCoordinator.Summary(source: "zigzag-passwords.csv")
            failed.problems = [ImportProblem(message: "It couldn’t be read.", fix: .none)]
            view.debugBring(URL(fileURLWithPath: "/tmp/zigzag-passwords.csv"), summary: failed)
            #expect(says(failed.sentence))
            Self.pump(0.3)
            try save(view, "welcome-bring-file-failed-\(dark ? "dark" : "light")")
        }
    }

    /// Zigzag Mini over a page, light and dark: its strip's buttons sit evenly, the page under it.
    @Test func zigzagMini() async throws {
        try await eachLayout { controller, tab, name in
            guard name.hasPrefix("left") else { return }
            let url = try #require(tab.url)
            let mini = MiniWindowController.open(fromPage: url, configuration: nil, opener: tab, in: controller)
            let window = try #require(mini.window)
            defer { window.close() }
            window.appearance = controller.window?.appearance
            window.setFrame(NSRect(x: -6000, y: 1200, width: 520, height: 420), display: false)
            window.alphaValue = 1
            _ = await until { mini.tab.webView?.isLoading == false && mini.tab.webView?.url != nil }
            Self.pump(0.6)
            let content = try #require(window.contentView)
            let look = name.replacingOccurrences(of: "left-", with: "")
            try save(content, "mini-\(look)")
            // Wide enough for the whole site once Open in's shortcut gives way.
            window.setFrame(NSRect(x: -6000, y: 1200, width: 580, height: 420), display: false)
            Self.pump(0.2)
            try save(content, "mini-580-\(look)")

            mini.setChromePresentation(.overlay)
            mini.debugPointerMoved(NSPoint(x: 100, y: 20))
            try await Task.sleep(for: .milliseconds(400))
            #expect(!mini.root.chromeRevealed)
            try save(content, "mini-hidden-\(look)")
            mini.debugPointerMoved(NSPoint(x: 100, y: 2))
            try await Task.sleep(for: .milliseconds(600))
            #expect(mini.root.chromeRevealed)
            try save(content, "mini-revealed-\(look)")
        }
    }
}

