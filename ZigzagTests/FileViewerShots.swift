import AppKit
import PDFKit
import QuickLookUI
import Testing
import WebKit
@testable import Zigzag

/// Each file viewer in a browser window, light and dark: one bar at the same height and insets for every format,
/// the page or document filling the room under it. Drawn in process (the window's layers, WebKit's own snapshot),
/// never captured from the screen; written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct FileViewerShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private static let size = NSSize(width: 1100, height: 720)

    /// What each format's bar measured, to hold them all to the first.
    private struct Bar: Equatable {
        let height: CGFloat, iconX: CGFloat, iconY: CGFloat, titleY: CGFloat, controlsY: [CGFloat], rightGap: CGFloat
    }

    @Test func everyFormatHasOneBarAndFillsTheTab() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FileViewerShots-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try Self.fixtures(in: folder)
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }

        var bars: [String: Bar] = [:]
        for dark in [false, true] {
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(origin: NSPoint(x: -6000, y: 200), size: Self.size))
            defer { controller.window?.close() }
            let window = try #require(controller.window)
            // The app's look, as Zigzag's Appearance setting sets it: pages and the window follow it.
            let saved = NSApp.appearance
            defer { NSApp.appearance = saved }
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.orderFrontRegardless()
            controller.root.layoutSubtreeIfNeeded()
            // The blank first page done, so it never lands over the first file.
            let first = tab.ensureWebView()
            for _ in 0..<100 where first.isLoading || first.url == nil { try await Task.sleep(for: .milliseconds(50)) }
            pump(0.3)

            for (name, file) in files {
                tab.load(file)
                let header: FileHeaderView
                var page: NSView
                if QuickLookPage.showsFile(file) {
                    let viewer = try await previewing(in: tab)
                    #if DEBUG
                    header = viewer.debugHeader
                    #else
                    return
                    #endif
                    page = try #require(viewer.preview)
                    pump(1.5)
                } else {
                    let web = try await shown(in: tab, file: file)
                    header = try #require(tab.fileHeader)
                    page = web
                    pump(0.3)
                }
                controller.root.layoutSubtreeIfNeeded()
                #expect(header.window === window, "\(name)")
                let bar = header.convert(header.bounds, to: nil)
                let room = page.convert(page.bounds, to: nil)
                // The page or document takes the whole room under the bar, as wide as it, and nothing under it.
                #expect(abs(room.maxY - bar.minY) < 0.5, "\(name): \(room) under \(bar)")
                #expect(abs(room.minX - bar.minX) < 0.5 && abs(room.width - bar.width) < 0.5, "\(name): \(room) under \(bar)")
                #expect(room.height > 300, "\(name)")
                if let preview = page as? QLPreviewView {
                    #expect(preview.previewItem != nil)
                    // Quick Look's own view fills it, nothing of its own laid out narrower or past it.
                    for sub in preview.subviews where !sub.isHidden {
                        let r = sub.convert(sub.bounds, to: nil)
                        #expect(r.minX >= room.minX - 0.5 && r.maxX <= room.maxX + 0.5, "\(name): \(type(of: sub)) \(r) in \(room)")
                    }
                }
                #if DEBUG
                let right = header.debugControls.filter { !$0.isHidden }.map(\.frame.maxX).max() ?? header.bounds.width - FileHeaderView.inset
                bars[name] = Bar(height: header.bounds.height, iconX: header.debugIconFrame.minX, iconY: header.debugIconFrame.minY,
                                 titleY: header.debugTitleFrame.minY, controlsY: Set(header.debugControls.map(\.frame.minY)).sorted(),
                                 rightGap: header.bounds.width - right)
                #expect(header.debugTitles.first == file.lastPathComponent)
                for control in header.debugControls {
                    #expect(control.frame.height == Tokens.Page.controlHeight, "\(name)")
                    #expect(control.frame.minX >= header.debugTitleFrame.maxX, "\(name): \(control.frame) after \(header.debugTitleFrame)")
                }
                #endif
                if let web = page as? WKWebView, FilePage.kind(of: web.url) != .markdown {
                    // Code, trees and tables start at the bar's own inset.
                    let left = try await web.evaluateJavaScript("document.querySelector('main > article > *').getBoundingClientRect().left") as? Double
                    #expect(left.map { abs($0 - Double(FileHeaderView.inset)) < 1 } == true, "\(name): \(String(describing: left))")
                }
                try await save(window: window, page: page as? WKWebView, "fileviewer-\(name)-\(dark ? "dark" : "light")")
            }

            // The code file: wrapped rows hang under their line's start, and the bar's switches go to the page's.
            tab.load(files.first { $0.0 == "swift" }!.1)
            let web = try await shown(in: tab, file: files.first { $0.0 == "swift" }!.1)
            let rows = try await web.evaluateJavaScript("""
            (() => { const line = [...document.querySelectorAll('.lines .l')].find(l => l.style.getPropertyValue('--i') === '8');
              const all = document.createRange(); all.selectNodeContents(line);
              const rects = [...all.getClientRects()].filter(r => r.width > 0);
              const walker = document.createTreeWalker(line, NodeFilter.SHOW_TEXT); let t, first = null;
              while ((t = walker.nextNode())) {
                const i = t.textContent.search(/\\S/);
                if (i >= 0) { const start = document.createRange(); start.setStart(t, i); start.setEnd(t, i + 1); first = start.getBoundingClientRect().left; break; }
              }
              return [first, ...rects.map(r => r.left)]; })()
            """) as? [Double] ?? []
            #expect(rows.count >= 3, "\(rows)")
            if rows.count >= 3 {
                // Its first row starts at the indent's spaces; the next ones under its first word.
                #expect(rows.dropFirst(2).allSatisfy { abs($0 - rows[0]) < 1 }, "\(rows)")
            }
            let header = try #require(tab.fileHeader)
            header.onWrap?(false)
            for _ in 0..<40 where tab.url?.fragment != FilePage.noWrapAnchor { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.url?.fragment == FilePage.noWrapAnchor)
            #expect(try await web.evaluateJavaScript("getComputedStyle(document.querySelectorAll('.lines .l')[2]).whiteSpace") as? String == "pre")
            #expect(header.wrapBox?.isOn == false)
            header.onRaw?(true)
            for _ in 0..<40 where tab.url?.fragment != FilePage.sourceAnchor { try await Task.sleep(for: .milliseconds(50)) }
            #expect(header.viewSwitch?.selectedIndex == 1)
            #expect(header.wrapBox?.isHidden == true)
            tab.goBack()
            for _ in 0..<40 where tab.url?.fragment != FilePage.noWrapAnchor { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.url?.fragment == FilePage.noWrapAnchor, "\(String(describing: tab.url)) \(String(describing: web.url))")
            #expect(tab.fileHeader === header)
            #expect(header.viewSwitch?.selectedIndex == 0)
            #expect(header.wrapBox?.isHidden == false)
        }
        // One bar: the same height, insets and line for every format.
        let first = try #require(bars["docx"])
        #expect(first.height == FileHeaderView.height)
        for (name, bar) in bars {
            #expect(bar.height == first.height && bar.iconX == first.iconX && bar.iconY == first.iconY && bar.titleY == first.titleY, "\(name): \(bar) vs \(first)")
            #expect(bar.controlsY.count <= 1 && bar.controlsY == first.controlsY, "\(name): \(bar.controlsY)")
            #expect(abs(bar.rightGap - FileHeaderView.inset) < 0.5, "\(name): \(bar.rightGap)")
        }
        #expect(first.iconX == FileHeaderView.inset)
    }

    // MARK: Zoom

    @Test func aRestoredZoomCanResetBeforeQuickLookCreatesItsView() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Reading.docx")
        let viewer = QuickLookViewerView(source: file, name: file.lastPathComponent, isPrivate: true)
        defer { viewer.close() }
        #expect(!viewer.canResetZoom)
        viewer.setZoom(0.67)
        #expect(!viewer.zooms)
        #expect(viewer.canResetZoom)
        var saved: CGFloat?
        viewer.onZoom = { saved = $0 }
        viewer.setZoom(1)
        #expect(saved == 1)
        #expect(!viewer.canResetZoom)
    }

    /// A browser window off screen with `tab` in front, light or dark.
    private func window(dark: Bool) async throws -> (BrowserWindowController, Tab, TabManager) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(origin: NSPoint(x: -6000, y: 200), size: Self.size))
        let window = try #require(controller.window)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.orderFrontRegardless()
        controller.root.layoutSubtreeIfNeeded()
        // The blank first page done, so it never lands over the file.
        let first = tab.ensureWebView()
        for _ in 0..<100 where first.isLoading || first.url == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .seconds(0.3))
        return (controller, tab, manager)
    }

    /// Quick Look's page for an Office document, loaded and zoomed.
    private func zoomedPage(_ viewer: QuickLookViewerView) async throws -> WKWebView {
        #if DEBUG
        for _ in 0..<300 where viewer.debugZoomWeb == nil || viewer.debugZoomWeb?.isLoading == true { try await Task.sleep(for: .milliseconds(50)) }
        let web = try #require(viewer.debugZoomWeb)
        try await Task.sleep(for: .seconds(0.6))
        return web
        #else
        throw CancellationError()
        #endif
    }

    /// The page's width against its content's, in CSS pixels: nothing past the right edge when they match.
    private func widths(_ web: WKWebView) async throws -> (shown: Double, content: Double) {
        let both = try await web.evaluateJavaScript("[innerWidth, document.documentElement.scrollWidth]") as? [Double] ?? []
        return (both.first ?? 0, both.last ?? .infinity)
    }

    @Test func aWordDocumentFitsItsWidthAndZoomsAsAPage() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let docx = try #require(try Self.fixtures(in: folder).first { $0.0 == "docx" }?.1)
        let other = folder.appendingPathComponent("notes.txt")
        try "notes\n".write(to: other, atomically: true, encoding: .utf8)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before); ZoomLevels.forget(host: "text") }
        for dark in [false, true] {
            let (controller, tab, manager) = try await window(dark: dark)
            defer { controller.window?.close(); manager.invalidate() }
            tab.load(docx)
            let viewer = try await previewing(in: tab)
            let web = try await zoomedPage(viewer)
            let column = try #require(web.superview)
            #expect(viewer.zooms, "\(type(of: column)) \(String(describing: column.value(forKey: "scale"))) \(web.pageZoom)")
            // Opened fitting the width: the page as wide as the room less the PDF viewer's margins, nothing cut off.
            #expect(viewer.zoom == 1)
            #expect(abs(web.frame.width - (column.bounds.width - PDFLayout.margin * 2)) < 1, "\(web.frame) in \(column.bounds)")
            var across = try await widths(web)
            #expect(across.content <= across.shown + 1, "\(across)")
            let fit = web.pageZoom
            // ⌘+ and ⌘− go through a page's zoom levels, WebKit laying the page out again at each.
            controller.zoomIn(nil)
            #expect(viewer.zoom == ZoomLevels.step(1, by: 1))
            #expect(abs(web.pageZoom - fit * viewer.zoom) < 0.001)
            controller.zoomOut(nil)
            controller.zoomOut(nil)
            #expect(viewer.zoom == ZoomLevels.step(1, by: -1))
            try await Task.sleep(for: .seconds(0.4))
            #expect(web.frame.width < column.bounds.width - PDFLayout.margin * 2)
            // A pinch goes no further than a page's zoom does.
            viewer.setZoom(40)
            #expect(viewer.zoom == ZoomLevels.steps.last)
            viewer.setZoom(0.01)
            #expect(viewer.zoom == ZoomLevels.steps.first)
            #expect(web.allowsMagnification == false)
            controller.zoomIn(nil)
            let kept = viewer.zoom
            // The tab keeps it through Back and Forward.
            tab.load(other)
            _ = try await shown(in: tab, file: other)
            #expect(tab.quickLookViewer == nil)
            tab.goBack()
            let again = try await previewing(in: tab)
            #expect(again !== viewer)
            #expect(again.zoom == kept)
            // ⌘0: fitting the width again; a narrower window still shows the whole page across.
            let reset = NSMenuItem(title: "", action: #selector(BrowserWindowController.actualSize(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(reset))
            controller.actualSize(nil)
            #expect(again.zoom == 1)
            let page = try await zoomedPage(again)
            #expect(again.zoom == 1)
            let window = try #require(controller.window)
            window.setContentSize(NSSize(width: 560, height: Self.size.height))
            controller.root.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(0.6))
            let room = try #require(page.superview)
            #expect(page.frame.minX >= 0 && page.frame.maxX <= room.bounds.width + 0.5, "\(page.frame) in \(room.bounds)")
            across = try await widths(page)
            #expect(across.content <= across.shown + 1, "\(across)")
            try await save(window: window, page: nil, "fileviewer-docx-zoomed-\(dark ? "dark" : "light")")
        }
    }

    @Test func richTextZoomsInItsOwnViewWithThinScrollBars() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let rtf = folder.appendingPathComponent("Letter.rtf")
        let text = NSAttributedString(string: String(repeating: "A letter long enough to scroll, with words that wrap at the window's edge. ", count: 200),
                                      attributes: [.font: NSFont.systemFont(ofSize: 13)])
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: rtf)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, tab, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        tab.load(rtf)
        let viewer = try await previewing(in: tab)
        #if DEBUG
        for _ in 0..<200 where viewer.debugZoomScroll == nil { try await Task.sleep(for: .milliseconds(50)) }
        // Quick Look and AppKit settle its scroll bars; the viewer's own checks run meanwhile.
        try await Task.sleep(for: .seconds(2.5))
        let scroll = try #require(viewer.debugZoomScroll)
        // Thin scroll bars shown while scrolling, as System Settings has them, never Quick Look's thick ones.
        #expect(scroll.scrollerStyle == QuickLookViewerView.scrollerStyle)
        if UserDefaults.standard.string(forKey: "AppleShowScrollBars") != "Always" { #expect(scroll.scrollerStyle == .overlay) }
        controller.zoomIn(nil)
        controller.zoomIn(nil)
        try await Task.sleep(for: .seconds(0.3))
        #expect(viewer.zoom == ZoomLevels.step(ZoomLevels.step(1, by: 1), by: 1))
        #expect(abs(scroll.magnification - viewer.zoom) < 0.001)
        // Drawn larger in its own view: the room shows less of the text, from where it was.
        #expect(scroll.contentView.bounds.width < scroll.frame.width - 1)
        #expect(scroll.contentView.bounds.minY < 1)
        controller.actualSize(nil)
        #expect(scroll.magnification == 1)
        #endif
    }

    private static func redraw(_ view: NSView) {
        view.needsDisplay = true
        for each in view.subviews { redraw(each) }
    }

    /// Print…, Export as PDF… and Find take the document you see, never the empty page under it.
    @Test func aDocumentPrintsAndIsSearchedAsItShows() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let docx = try #require(try Self.fixtures(in: folder).first { $0.0 == "docx" }?.1)
        let rtf = folder.appendingPathComponent("Letter.rtf")
        let words = "Everything is on track for the launch."
        let text = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 13)])
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: rtf)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, tab, manager) = try await window(dark: true)
        defer { controller.window?.close(); manager.invalidate() }
        let window = try #require(controller.window)
        func lit(_ action: Selector) -> Bool { controller.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: "")) }
        for file in [docx, rtf] {
            let isPage = file == docx
            tab.load(file)
            let viewer = try await previewing(in: tab)
            for _ in 0..<300 where viewer.printedView == nil || viewer.searchedPage?.isLoading == true { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .seconds(0.6))
            #expect(lit(#selector(BrowserWindowController.printPage(_:))), "\(file.lastPathComponent)")
            #expect(lit(#selector(BrowserWindowController.exportAsPDF(_:))), "\(file.lastPathComponent)")
            // Rich text is a text view, which the find bar can't search.
            #expect(lit(#selector(BrowserWindowController.showFindBar(_:))) == isPage)
            #expect((controller.findableWebView != nil) == isPage)
            let pdf = folder.appendingPathComponent(file.lastPathComponent + ".pdf")
            let operation = try #require(PagePrinting.operation(for: tab, info: PagePrinting.savingInfo(to: pdf)))
            operation.showsPrintPanel = false
            operation.showsProgressPanel = false
            var worked: Bool?
            PagePrinting.run(operation, for: window) { worked = $0 }
            // WebKit prints on a thread of its own and draws the page's window from there when it needs drawing, asking
            // the views around the page as it does.
            for _ in 0..<2000 where worked == nil {
                Self.redraw(controller.root)
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(worked == true, "\(file.lastPathComponent)")
            let saved = (PDFDocument(url: pdf)?.string ?? "").components(separatedBy: .whitespacesAndNewlines).joined(separator: " ")
            #expect(saved.contains("track for the launch"), "\(file.lastPathComponent): \(saved.prefix(200))")
            guard isPage else { continue }
            controller.findBar.show(query: "testers")
            for _ in 0..<100 where controller.findBar.debugCount.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            #expect(controller.findBar.debugCount.contains("12"), "\(controller.findBar.debugCount)")
            controller.findBar.hide()
        }
    }

    @Test func aPresentationShowsInQuickLooksOwnProcess() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pptx = folder.appendingPathComponent("Plan.pptx")
        try FileViewerTests.presentation(in: folder).write(to: pptx)
        for dark in [false, true] {
            let (controller, tab, manager) = try await window(dark: dark)
            defer { controller.window?.close(); manager.invalidate() }
            let window = try #require(controller.window)
            tab.load(pptx)
            let viewer = try await previewing(in: tab)
            let preview = try #require(viewer.preview)
            // Quick Look may start with its generic file icon before choosing the presentation renderer.
            for _ in 0..<100 where DocumentPreview.displayBundleID(of: preview) != DocumentPreview.legacyWeb {
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(DocumentPreview.displayBundleID(of: preview) == DocumentPreview.legacyWeb)
            pump(1.5)
            // Its own pinch, as any document Quick Look draws apart.
            #expect(!viewer.zooms)
            // Nothing here to print or search: the items are gray, and never save an empty page.
            for action in [#selector(BrowserWindowController.printPage(_:)), #selector(BrowserWindowController.exportAsPDF(_:)),
                           #selector(BrowserWindowController.showFindBar(_:))] {
                #expect(!controller.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: "")), "\(action)")
            }
            #expect(PagePrinting.operation(for: tab, info: PagePrinting.info()) == nil)
            #expect(!viewer.showsMessage)
            try await save(window: window, page: nil, "fileviewer-pptx-\(dark ? "dark" : "light")")
        }
    }

    @Test func aDocumentQuickLookDrawsApartTakesItsOwnPinch() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        // A PDF, which Quick Look draws in a process of its own, as it can any document.
        let file = folder.appendingPathComponent("Paper.pdf")
        try SafePDFTests.pdf(pages: 1).write(to: file)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let viewer = QuickLookViewerView(source: file, name: file.lastPathComponent, isPrivate: true)
        viewer.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        window.contentView = viewer
        window.orderFrontRegardless()
        defer { viewer.close() }
        viewer.load(from: WKWebView())
        for _ in 0..<200 where viewer.preview == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(viewer.preview != nil)
        try await Task.sleep(for: .seconds(1.5))
        #expect(!viewer.zooms)
        viewer.setZoom(2)
        #expect(!viewer.zooms)
    }

    @Test func codeMarkdownAndPDFsZoomAsAPageDoes() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let code = folder.appendingPathComponent("short.swift")
        try "let a = 1\nlet b = 2\n".write(to: code, atomically: true, encoding: .utf8)
        let markdown = folder.appendingPathComponent("short.md")
        try "# Notes\n\nA short line.\n".write(to: markdown, atomically: true, encoding: .utf8)
        let pdf = folder.appendingPathComponent("Paper.pdf")
        try SafePDFTests.pdf(pages: 2).write(to: pdf)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before); ZoomLevels.forget(host: "text"); ZoomLevels.forget(host: "markdown") }
        let (controller, tab, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        for file in [code, markdown] {
            tab.load(file)
            let web = try await shown(in: tab, file: file)
            try await Task.sleep(for: .seconds(0.3))
            let small = try await ink(web)
            // ⌘+ twice: the page's own zoom, its text drawn larger and sharp.
            controller.zoomIn(nil)
            controller.zoomIn(nil)
            let zoom = ZoomLevels.step(ZoomLevels.step(ZoomLevels.defaultZoom, by: 1), by: 1)
            #expect(web.pageZoom == zoom, "\(file.lastPathComponent)")
            try await Task.sleep(for: .seconds(0.4))
            let large = try await ink(web)
            #expect(large.height > small.height * 1.1 && large.width > small.width * 1.1, "\(file.lastPathComponent): \(small) \(large)")
            controller.actualSize(nil)
            #expect(web.pageZoom == ZoomLevels.defaultZoom)
        }
        // The PDF viewer: ⌘+ zooms its pages, ⌘0 fits them to the width again, as they opened.
        tab.load(pdf)
        for _ in 0..<200 where tab.pdfViewer?.document == nil { try await Task.sleep(for: .milliseconds(50)) }
        let viewer = try #require(tab.pdfViewer)
        try await Task.sleep(for: .seconds(0.4))
        let fit = viewer.pdfView.scale
        #expect(viewer.pdfView.autoScales)
        controller.zoomIn(nil)
        #expect(viewer.pdfView.scale > fit && !viewer.pdfView.autoScales)
        controller.actualSize(nil)
        #expect(viewer.pdfView.autoScales && abs(viewer.pdfView.scale - fit) < 0.001)
    }

    /// Dark pages in a light window: the card and the pane's strip take the dark around the pages, so the PDF's title
    /// over it is drawn light, never dark on dark.
    @Test func aPDFsDarkPagesGiveTheCardTheirDark() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("Syllabus.pdf")
        try SafePDFTests.pdf(pages: 1).write(to: pdf)
        let (controller, tab, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        tab.load(pdf)
        for _ in 0..<200 where tab.pdfViewer?.document == nil { try await Task.sleep(for: .milliseconds(50)) }
        let viewer = try #require(tab.pdfViewer)
        if viewer.darkGround != nil { viewer.debug("dark") }
        #expect(tab.pageColor == nil)
        #expect(!viewer.debugBarIsDark)
        try await Task.sleep(for: .seconds(0.5))
        try await save(window: try #require(controller.window), page: nil, "pdf-light-pages")
        viewer.debug("dark")
        let ground = try #require(tab.pageColor)
        #expect(DarkPages.isDark(ground))
        // The bar over dark pages is dark, as in a dark window.
        #expect(viewer.debugBarIsDark)
        try await Task.sleep(for: .seconds(0.5))
        try await save(window: try #require(controller.window), page: nil, "pdf-dark-pages-light-window")
        viewer.debug("dark")
        #expect(tab.pageColor == nil)
        #expect(!viewer.debugBarIsDark)
    }

    /// The PDF bar: one margin all round and between its buttons, each round so a lit one is concentric with the
    /// capsule's ends and never touches the next.
    @Test func thePDFBarsButtonsSitEvenly() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("Paper.pdf")
        try SafePDFTests.pdf(pages: 12).write(to: pdf)
        let (controller, tab, manager) = try await window(dark: true)
        defer { controller.window?.close(); manager.invalidate() }
        tab.load(pdf)
        for _ in 0..<200 where tab.pdfViewer?.document == nil { try await Task.sleep(for: .milliseconds(50)) }
        let viewer = try #require(tab.pdfViewer)
        try await Task.sleep(for: .seconds(0.6))
        let (bounds, items) = viewer.debugBar
        let inset = items[0].frame.minX
        #expect(inset > 0)
        for item in items {
            #expect(item.frame.minY == inset && bounds.height - item.frame.maxY == inset, "\(item.frame)")
            #expect(item.radius == item.frame.height / 2, "\(item)")
        }
        for (a, b) in zip(items, items.dropFirst()) { #expect(b.frame.minX - a.frame.maxX == inset, "\(a.frame) \(b.frame)") }
        #expect(bounds.width - items[items.count - 1].frame.maxX == inset)
        // The first page opens from the document's top, and stays there as the pages change size.
        let clip = viewer.pdfView.scrollView.contentView
        #expect(clip.bounds.minY == 0)
        viewer.debug("dark")
        viewer.debug("twoup")
        #expect(clip.bounds.minY == 0)
        try await Task.sleep(for: .seconds(0.5))
        try await save(window: try #require(controller.window), page: nil, "pdf-bar-lit-dark")
        viewer.debug("twoup")
        #expect(clip.bounds.minY == 0)
    }

    /// A PDF on your Mac: the file viewers' bar with Open in its app and Show in Finder, no Download; one from the web keeps it.
    @Test func aPDFOnYourMacHasOpenAndShowInFinderNotDownload() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("Syllabus.pdf")
        try SafePDFTests.pdf(pages: 3).write(to: pdf)
        let (controller, tab, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        tab.load(pdf)
        for _ in 0..<200 where tab.pdfViewer?.document == nil { try await Task.sleep(for: .milliseconds(50)) }
        let viewer = try #require(tab.pdfViewer)
        try await Task.sleep(for: .seconds(0.6))
        #expect(!viewer.debugHasDownload)
        let header = try #require(viewer.debugHeader)
        #expect(header.openButton?.image != nil)
        #expect(header.placeButton?.title == String(localized: "Show in Finder", comment: "Button at the top of an Office or Apple document shown in a tab, for a file on the Mac."))
        // The bar across the top, the pages right under it.
        #expect(header.frame.minY == 0 && header.frame.width == viewer.bounds.width && header.frame.height == FileHeaderView.height)
        #expect(viewer.pdfView.frame.minY == header.frame.maxY && viewer.pdfView.frame.maxY == viewer.bounds.height)
        try await save(window: try #require(controller.window), page: nil, "pdf-on-your-mac")

        let web = PDFViewerView(url: try #require(URL(string: "https://example.com/Syllabus.pdf")), isPrivate: true)
        #expect(web.debugHasDownload && web.debugHeader == nil)
        #expect(web.debugBar.items.count == viewer.debugBar.items.count + 1)
    }

    /// A toast and the find bar leave a file's bar clear: they sit under it, and back at the top on a page without one.
    @Test func aToastAndTheFindBarSitUnderTheFilesBar() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let code = folder.appendingPathComponent("Greeting.swift"), pdf = folder.appendingPathComponent("Paper.pdf")
        try Data("let greeting = \"Hello\"\n".utf8).write(to: code)
        try SafePDFTests.pdf(pages: 2).write(to: pdf)
        let (controller, tab, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        Toast.show("Copied", duration: 30, in: controller)
        defer { Toast.hide(in: controller) }
        func toast() -> ToastView? { controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing } }
        let top = try #require(toast()).frame.minY
        #expect(controller.findBarHeaderHeight == 0)

        tab.load(code)
        _ = try await shown(in: tab, file: code)
        #expect(tab.fileHeader != nil)
        #expect(try #require(toast()).frame.minY - top == FileHeaderView.height)
        #expect(controller.findBarHeaderHeight == FileHeaderView.height)

        tab.load(pdf)
        for _ in 0..<200 where tab.pdfViewer?.document == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(tab.pdfViewer != nil && tab.fileHeader == nil)
        #expect(try #require(toast()).frame.minY - top == FileHeaderView.height)
        #expect(controller.findBarHeaderHeight == FileHeaderView.height)

        manager.newTab(url: URL(string: "about:blank"), select: true)
        for _ in 0..<40 where controller.findBarHeaderHeight != 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try #require(toast()).frame.minY == top)
        #expect(controller.findBarHeaderHeight == 0)
    }

    /// In a split the file's bar is under its pane's strip: a toast, a question and the find bar are under both, and a
    /// toast stays under them with the pane enlarged.
    @Test func inASplitTheySitUnderTheStripAndTheFilesBar() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let code = folder.appendingPathComponent("Greeting.swift")
        try Data("let greeting = \"Hello\"\n".utf8).write(to: code)
        let (controller, tab, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        tab.load(code)
        _ = try await shown(in: tab, file: code)
        let bar = try #require(tab.fileHeader), root = controller.root, overlay = root.overlay
        manager.makeSplit(tab, with: manager.newTab(url: URL(string: "about:blank"), select: false))
        manager.select(tab)
        root.layoutSubtreeIfNeeded()
        #expect(root.tiles != nil)
        Toast.show("Copied", duration: 30, in: controller)
        defer { Toast.hide(in: controller) }
        let toast = try #require(overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing })
        func barEnd() -> CGFloat { bar.convert(bar.bounds, to: overlay).maxY }
        func gap() -> CGFloat { toast.frame.minY - barEnd() }
        #expect(abs(gap() - Tokens.Space.x3) < 0.5, "\(toast.frame) \(barEnd())")
        let room = barEnd() - controller.focusedPaneFrame.minY
        #expect(abs(controller.promptTopRoom(for: tab) - room) < 0.5)
        #expect(abs(controller.findBarHeaderHeight - room) < 0.5)

        controller.toggleZoom(tab)
        let zoomed = try #require(root.zoomedPane), card = root.paneCards[zoomed]
        for _ in 0..<60 where card.frame != root.zoomFrame || abs(gap() - Tokens.Space.x3) > 0.5 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(card.frame == root.zoomFrame)
        #expect(abs(gap() - Tokens.Space.x3) < 0.5, "\(toast.frame) \(barEnd())")
    }

    /// What Translate Page says over a file in Zigzag Mini, which can stay up a while, is under the file's bar too.
    @Test func translatingAFileInZigzagMiniSpeaksUnderItsBar() async throws {
        let folder = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        // Nothing but code, which is never translated: it says so, whatever this Mac's language.
        let notes = folder.appendingPathComponent("Notes.md")
        try Data("```\nlet a = 1\n```\n".utf8).write(to: notes)
        let (controller, _, manager) = try await window(dark: false)
        defer { controller.window?.close(); manager.invalidate() }
        let mini = MiniWindowController.open(url: notes)
        defer { mini.window?.close() }
        _ = try await shown(in: mini.tab, file: notes)
        controller.translatePage(tab: mini.tab)
        func toast() -> ToastView? { mini.overlay.subviews.compactMap { $0 as? ToastView }.first }
        for _ in 0..<250 where toast() == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(try #require(toast()).frame.minY == FileHeaderView.height + Tokens.Space.x3)
    }

    /// The size of the page's dark ink in WebKit's own picture of it, in points.
    private func ink(_ web: WKWebView) async throws -> CGSize {
        let picture = try await web.takeSnapshot(configuration: nil)
        let rep = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        var minX = Int.max, maxX = 0, minY = Int.max, maxY = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.brightnessComponent < 0.6, color.alphaComponent > 0.5 else { continue }
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let scale = CGFloat(rep.pixelsWide) / max(picture.size.width, 1)
        return maxX >= minX ? CGSize(width: CGFloat(maxX - minX) / scale, height: CGFloat(maxY - minY) / scale) : .zero
    }

    private static func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FileViewerShots-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func aFileTabWearsItsFilesIcon() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FileViewerShots-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("Paper.pdf")
        try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: pdf)
        let swift = folder.appendingPathComponent("main.swift")
        try Data("let a = 1\n".utf8).write(to: swift)
        let docx = folder.appendingPathComponent("Plan.docx")
        try Data().write(to: docx)
        for url in [pdf, FilePage.address(for: swift, kind: .text), QuickLookPage.address(for: docx), FolderPage.address(for: folder)] {
            let icon = try #require(FaviconStore.shared.cachedIcon(for: url), "\(url)")
            // In its own colors: a document's icon from Finder, never a symbol the sidebar inks.
            #expect(!icon.isTemplate, "\(url)")
            #expect(IconChoice.isPageIcon(icon), "\(url)")
        }
    }

    // MARK: Fixtures

    private static func fixtures(in folder: URL) throws -> [(String, URL)] {
        let docx = folder.appendingPathComponent("Plan.docx")
        let doc = NSMutableAttributedString(string: "Quarterly plan\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 24)])
        doc.append(NSAttributedString(string: String(repeating: "Everything is on track for the launch, with the beta out to testers and the notes in review. ", count: 12) + "\n",
                                      attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        try doc.data(from: NSRange(location: 0, length: doc.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: docx)

        let swift = folder.appendingPathComponent("main.swift")
        try """
        import Foundation

        /// A greeting, said once.
        struct Greeter {
            let name: String

            func greet(times: Int = 3) -> String {
                // \(String(repeating: "a comment long enough to wrap onto the next row of the window ", count: 4))
                let words = ["hello", "there", "\(String(repeating: "a long string that also runs well past the right edge ", count: 3))"]
                return words.joined(separator: " ") + " \\(name) " + String(times * 42)
            }
        }

        print(Greeter(name: "Zigzag").greet())

        """.write(to: swift, atomically: true, encoding: .utf8)

        let markdown = folder.appendingPathComponent("README.md")
        try """
        # Release notes

        A browser for the Mac, **calm** and quick. See [the site](https://zigzagbrowser.com).

        ## What changed

        - Files open in a tab with one bar
        - [x] Code in Xcode's colors
        - [ ] Tables like Numbers

        | Format | Viewer |
        | --- | --- |
        | Word | Quick Look |
        | Swift | Code |

        ```swift
        let a = 1
        ```

        > Quoted text, set off at the left.

        """.write(to: markdown, atomically: true, encoding: .utf8)

        let json = folder.appendingPathComponent("data.json")
        try #"{"name": "Zigzag", "version": 1.0, "beta": true, "tags": ["browser", "mac"], "site": "https://zigzagbrowser.com", "owner": {"city": "Shanghai", "since": 2024, "notes": null}}"#
            .write(to: json, atomically: true, encoding: .utf8)

        let csv = folder.appendingPathComponent("cities.csv")
        try "city,country,people,area\nOslo,Norway,709000,454\n\"Zürich, CH\",Switzerland,421000,88\nLyon,France,522000,48\nPorto,Portugal,232000,41\nGhent,Belgium,263000,156\n"
            .write(to: csv, atomically: true, encoding: .utf8)
        return [("docx", docx), ("swift", swift), ("markdown", markdown), ("json", json), ("csv", csv)]
    }

    // MARK: Helpers

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func shown(in tab: Tab, file: URL) async throws -> WKWebView {
        let page = tab.ensureWebView()
        for _ in 0..<200 where page.isLoading || FilePage.source(of: page.url)?.withoutFragment != file || tab.fileHeader == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(FilePage.source(of: page.url)?.withoutFragment == file)
        return page
    }

    private func previewing(in tab: Tab) async throws -> QuickLookViewerView {
        for _ in 0..<300 where tab.quickLookViewer?.preview == nil || tab.quickLookViewer?.window == nil { try await Task.sleep(for: .milliseconds(50)) }
        return try #require(tab.quickLookViewer.flatMap { $0.preview != nil ? $0 : nil },
                            "\(String(describing: tab.url)) \(String(describing: tab.quickLookViewer)) \(String(describing: tab.quickLookViewer?.window))")
    }

    /// The window's layers, with WebKit's own picture of the page drawn where the page is.
    private func save(window: NSWindow, page: WKWebView?, _ name: String) async throws {
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        let layer = try #require(content.layer)
        let scale: CGFloat = 2
        let size = content.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let graphics = try #require(NSGraphicsContext(bitmapImageRep: rep))
        let context = graphics.cgContext
        context.scaleBy(x: scale, y: scale)
        context.saveGState()
        if layer.contentsAreFlipped() || content.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        context.restoreGState()
        if let page, let picture = try? await page.takeSnapshot(configuration: nil) {
            let frame = page.convert(page.bounds, to: content)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            let flippedFrame = content.isFlipped ? NSRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height) : frame
            picture.draw(in: flippedFrame)
            NSGraphicsContext.restoreGraphicsState()
        }
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("\(name).png"))
    }
}
