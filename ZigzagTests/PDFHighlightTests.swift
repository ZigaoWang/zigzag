import AppKit
import PDFKit
import Testing
import WebKit
@testable import Zigzag

/// Highlights and notes in Zigzag's PDF viewer: written into the PDF by the sandboxed helper as standard annotations
/// (PDFKit reads them back here, in the tests only), saved into a PDF on your Mac with each change and taken back by
/// ⌘Z, and kept only until closing for a PDF from the web, which asks first.
@MainActor @Suite(.serialized) struct PDFHighlightTests {
    /// The first line of `SafePDFTests.pdf`'s page, "Hello world 1", in the page's shown points.
    static let firstLine = CGRect(x: 40, y: 80, width: 110, height: 24)

    private static func file(_ data: Data = SafePDFTests.pdf(pages: 2)) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PDFHighlightTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Syllabus.pdf")
        try data.write(to: file)
        return file
    }

    /// A window whose undo is the browser window's kind (`WindowUndoManager`).
    private final class UndoHost: NSObject, NSWindowDelegate {
        let undo = WindowUndoManager()
        func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undo }
    }

    /// The viewer on `url`, its PDF opened by the helper, in a window of its own.
    private static func viewer(_ url: URL, data: Data) async throws -> (PDFViewerView, NSWindow, UndoHost) {
        let host = UndoHost()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = host
        let viewer = PDFViewerView(url: url, isPrivate: true)
        viewer.frame = window.contentLayoutRect
        window.contentView = viewer
        let (document, info) = try #require(await PDFViewerView.open(data, from: url))
        viewer.show(document, info: info)
        return (viewer, window, host)
    }

    private static func annotations(in data: Data) throws -> [PDFAnnotation] {
        let document = try #require(PDFDocument(data: data))
        return (0..<document.pageCount).flatMap { document.page(at: $0)?.annotations.filter { $0.type == "Highlight" } ?? [] }
    }

    /// Selects the first `length` characters of page `page` and highlights them.
    private static func highlight(_ viewer: PDFViewerView, page: Int = 0, length: Int = 5) async {
        viewer.pdfView.select(page: page, range: NSRange(location: 0, length: length))
        await viewer.highlightSelection(nil)?.value
    }

    /// One step of the undo menu, as one click's changes are.
    private static func step(_ undo: UndoManager, _ change: () async -> Void) async {
        undo.beginUndoGrouping()
        await change()
        undo.endUndoGrouping()
    }

    // MARK: Into the file

    /// The helper writes highlights as standard annotations, with their color and note, keeps the file's own as
    /// they were, and lists them when the PDF opens again. Its pages come without them: Zigzag draws them itself.
    @Test func highlightsAreSavedIntoThePDFAndComeBack() async throws {
        let document = SafePDF(data: SafePDFTests.pdf(pages: 2))
        let info = try #require(await document.open())
        #expect(info.highlights.isEmpty && info.allowsCommenting)
        let yellow = PDFHighlightColor(red: 1, green: 0.83, blue: 0.23)
        let saved = try #require(await document.save([PDFHighlight(page: 1, lines: [Self.firstLine], color: yellow, note: "Revise for the quiz")]))
        let written = try Self.annotations(in: saved)
        #expect(written.count == 1)
        #expect(written.first?.contents == "Revise for the quiz")
        #expect(written.first?.quadrilateralPoints?.count == 4)
        let color = try #require(written.first?.color.usingColorSpace(.sRGB))
        #expect(abs(color.redComponent - 1) < 0.01 && abs(color.greenComponent - 0.83) < 0.01 && abs(color.blueComponent - 0.23) < 0.01)

        // Opened again: the highlight, where it was, with its note; the page drawn without it.
        let again = SafePDF(data: saved)
        let reopened = try #require(await again.open())
        let found = try #require(reopened.highlights.first)
        #expect(reopened.highlights.count == 1)
        #expect(found.page == 1 && found.note == "Revise for the quiz" && found.original == 0)
        #expect(found.color == yellow || abs(found.color.green - 0.83) < 0.01)
        let line = try #require(found.lines.first)
        #expect(abs(line.minX - Self.firstLine.minX) < 0.5 && abs(line.minY - Self.firstLine.minY) < 0.5 && abs(line.width - Self.firstLine.width) < 0.5)
        // One over an empty part of the page: drawn by the helper, the page there is still blank paper.
        let blank = CGRect(x: 160, y: 150, width: 100, height: 20)
        let drawn = SafePDF(data: try #require(await again.save([found, PDFHighlight(page: 1, lines: [blank], color: yellow)])))
        #expect(try #require(await drawn.open()).highlights.count == 2)
        let tile = try #require(await drawn.render(page: 1, rect: blank, scale: 1, dark: false))
        #expect(SafePDFTests.pixel(tile, x: 50, y: 10).allSatisfy { $0 > 245 })

        // Its own highlight recolored with its note changed, and one more: both there, the first still the file's.
        var own = found
        own.color = PDFHighlightColor(PDFHighlightColor.Choice.green)
        own.note = "Done"
        let more = try #require(await again.save([own, PDFHighlight(page: 0, lines: [Self.firstLine], color: yellow)]))
        let both = try Self.annotations(in: more)
        #expect(both.count == 2)
        #expect(Set(both.compactMap(\.contents)) == ["Done"])
        // Taken away, it's gone from the file.
        #expect(try Self.annotations(in: try #require(await again.save([]))).isEmpty)
    }

    /// What the helper sends back to be written is checked first: a PDF's bytes, within the limit, or nothing.
    @Test func whatTheHelperWritesIsCheckedFirst() {
        #expect(RemotePDFData(Data("%PDF-1.7\n".utf8)).isWellFormed)
        #expect(!RemotePDFData(Data("<html>".utf8)).isWellFormed)
        #expect(!RemotePDFData(Data()).isWellFormed)
        let line = [CGRect(x: 0, y: 0, width: 10, height: 10)]
        #expect(RemoteHighlight(page: 0, lines: line, red: 1, green: 1, blue: 0, note: "", original: -1).isWellFormed(pages: 1))
        #expect(!RemoteHighlight(page: 1, lines: line, red: 1, green: 1, blue: 0, note: "", original: -1).isWellFormed(pages: 1))
        #expect(!RemoteHighlight(page: 0, lines: [], red: 1, green: 1, blue: 0, note: "", original: -1).isWellFormed(pages: 1))
        #expect(!RemoteHighlight(page: 0, lines: [CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)], red: 1, green: 1, blue: 0, note: "", original: -1).isWellFormed(pages: 1))
        #expect(!RemoteHighlight(page: 0, lines: line, red: 2, green: 1, blue: 0, note: "", original: -1).isWellFormed(pages: 1))
        #expect(!RemoteHighlight(page: 0, lines: line, red: 1, green: 1, blue: 0, note: String(repeating: "a", count: PDFLimits.maxNote + 1), original: -1).isWellFormed(pages: 1))
    }

    // MARK: A PDF on your Mac

    /// Highlight, note and color each go into the file as they're made; ⌘Z takes them back one at a time, and the
    /// file follows; opened again, the PDF has them.
    @Test func aLocalPDFTakesEachChangeAndUndoTakesItBack() async throws {
        let url = try Self.file()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let (viewer, window, host) = try await Self.viewer(url, data: try Data(contentsOf: url))
        defer { window.close() }
        let picked = PDFHighlightColor.current
        defer { PDFHighlightColor.current = picked }
        #expect(viewer.savesIntoFile)
        // Each change its own step, as each click is; a test has no events to group them by.
        host.undo.groupsByEvent = false

        await Self.step(host.undo) { await Self.highlight(viewer) }
        await viewer.saved()
        // Written off the main thread, so a big PDF doesn't hold up the window.
        #expect(PDFViewerView.debugWroteOnMain == false)
        let id = try #require(viewer.highlights.first?.id)
        let color = try #require(viewer.highlights.first?.color)
        #expect(color == PDFHighlightColor(picked))
        #expect(viewer.highlights.count == 1)
        #expect(try Self.annotations(in: Data(contentsOf: url)).count == 1)
        #expect(!viewer.pdfView.hasSelection)

        await Self.step(host.undo) { viewer.setNote("Week 3 reading", for: id) }
        await viewer.saved()
        #expect(try Self.annotations(in: Data(contentsOf: url)).first?.contents == "Week 3 reading")
        await Self.step(host.undo) { viewer.recolor(id, picked == .blue ? .green : .blue) }
        await viewer.saved()
        #expect(!viewer.hasUnsavedHighlights)

        // ⌘Z: the color, then the note, then the highlight; ⇧⌘Z brings the highlight back.
        #expect(host.undo.undoActionName == String(localized: "Change Highlight Color", comment: "Undo action name, shown in the Edit menu as Undo Change Highlight Color."))
        host.undo.undo()
        await viewer.saved()
        #expect(viewer.highlights.first?.color == color)
        host.undo.undo()
        await viewer.saved()
        #expect(viewer.highlights.first?.note == "")
        #expect(try Self.annotations(in: Data(contentsOf: url)).first?.contents == nil)
        host.undo.undo()
        await viewer.saved()
        #expect(viewer.highlights.isEmpty)
        #expect(try Self.annotations(in: Data(contentsOf: url)).isEmpty)
        host.undo.redo()
        await viewer.saved()
        #expect(viewer.highlights.count == 1)
        #expect(try Self.annotations(in: Data(contentsOf: url)).count == 1)

        // Opened again, the highlight is there; and Preview's reader finds it in the file.
        let reopened = try #require(await SafePDF(data: Data(contentsOf: url)).open())
        #expect(reopened.highlights.count == 1)
        // The viewer gone, its steps leave the undo menu.
        viewer.leave()
        #expect(!host.undo.canUndo)
    }

    /// Delete takes the picked highlight away, as Remove Highlight does.
    @Test func aPickedHighlightGoesWithDelete() async throws {
        let url = try Self.file()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let (viewer, window, _) = try await Self.viewer(url, data: try Data(contentsOf: url))
        defer { window.close() }
        await Self.highlight(viewer)
        await viewer.saved()
        viewer.pdfView.selectedHighlight = viewer.highlights.first?.id
        let delete = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: "\u{8}", charactersIgnoringModifiers: "\u{8}", isARepeat: false, keyCode: 51))
        viewer.pdfView.keyDown(with: delete)
        await viewer.saved()
        #expect(viewer.highlights.isEmpty)
        #expect(try Self.annotations(in: Data(contentsOf: url)).isEmpty)
    }

    /// With nothing selected, the highlighter stays on: what you select next becomes a highlight. Esc turns it off.
    @Test func theHighlighterHighlightsWhatYouSelectNext() async throws {
        let url = try Self.file()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let (viewer, window, _) = try await Self.viewer(url, data: try Data(contentsOf: url))
        defer { window.close() }
        viewer.highlightClicked()
        #expect(viewer.isHighlighting && viewer.pdfView.highlightsSelections)
        viewer.pdfView.onEscape?()
        #expect(!viewer.isHighlighting && !viewer.pdfView.highlightsSelections)
        // A color picked with text selected highlights it in that color.
        viewer.pdfView.select(page: 0, range: NSRange(location: 0, length: 5))
        let before = PDFHighlightColor.current
        defer { PDFHighlightColor.current = before }
        viewer.pick(.green)
        let end = Date().addingTimeInterval(5)
        while viewer.highlights.isEmpty, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(viewer.highlights.first?.color.choice == .green)
        await viewer.saved()
    }

    // MARK: A PDF from the web

    /// A web PDF's highlights are only in memory: closing its tab asks first, and closes once they're let go.
    @Test func aWebPDFAsksBeforeItsHighlightsGo() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let web = URL(string: "https://example.com/syllabus.pdf")!
        let tabs = [Tab(url: web, title: "Syllabus", spaceID: space), Tab(url: URL(string: "https://example.com/")!, title: "Revision", spaceID: space)]
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }

        let (viewer, window, _) = try await Self.viewer(web, data: SafePDFTests.pdf(pages: 1))
        defer { window.close() }
        #expect(!viewer.savesIntoFile)
        await Self.highlight(viewer)
        #expect(viewer.hasUnsavedHighlights)
        tabs[0].setPDFViewer(viewer)

        controller.closeWithUndo(tabs[0])
        #expect(manager.tab(with: tabs[0].id) != nil)
        #expect(controller.root.overlay.subviews.contains { $0 is ConfirmSheet })
        controller.root.overlay.subviews.filter { $0 is ConfirmSheet }.forEach { $0.removeFromSuperview() }

        // Let go (Close Without Saving): it closes, and asks nothing.
        viewer.discardUnsavedHighlights()
        #expect(!viewer.hasUnsavedHighlights)
        controller.closeWithUndo(tabs[0])
        #expect(manager.tab(with: tabs[0].id) == nil)
        #expect(!controller.root.overlay.subviews.contains { $0 is ConfirmSheet })
    }

    /// Closing other tabs, a window or putting a tab to sleep keeps or asks about a web PDF's highlights as ⌘W does:
    /// each PDF asks in turn, Cancel closes nothing, and the tab you were on is shown again once they close.
    @Test func everyWayAWebPDFClosesAsksFirst() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = URL(string: "https://example.com/syllabus.pdf")!, second = URL(string: "https://example.com/reading.pdf")!
        let tabs = [Tab(url: first, title: "Syllabus", spaceID: space), Tab(url: second, title: "Reading", spaceID: space),
                    Tab(url: URL(string: "https://example.com/")!, title: "Revision", spaceID: space)]
        manager.adopt(tabs, in: space)
        manager.select(tabs[2])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        var windows: [NSWindow] = []
        defer { windows.forEach { $0.close() } }
        for (tab, url) in zip(tabs, [first, second]) {
            let (viewer, window, _) = try await Self.viewer(url, data: SafePDFTests.pdf(pages: 1))
            windows.append(window)
            await Self.highlight(viewer)
            tab.setPDFViewer(viewer)
        }
        func sheets() -> [ConfirmSheet] { controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet } }
        func answer(_ pick: (ConfirmSheet) -> Void) throws {
            let sheet = try #require(sheets().last)
            sheets().forEach { $0.removeFromSuperview() }
            pick(sheet)
        }
        func open(_ tab: Tab) -> Bool { manager.tab(with: tab.id) === tab }

        // Sleep keeps them: the tab stays awake.
        #expect(tabs[0].hasUnsavedPDFHighlights && tabs[0].staysAwake == .highlights)

        // Close Other Tabs: the first PDF asks, then the second; Cancel there closes neither.
        controller.closeManyWithUndo(Array(tabs[0...1]))
        #expect(sheets().count == 1 && open(tabs[0]) && open(tabs[1]))
        try answer { $0.debugAlternate() }
        #expect(!tabs[0].hasUnsavedPDFHighlights)
        #expect(sheets().count == 1 && open(tabs[0]) && open(tabs[1]))
        try answer { $0.debugCancel() }
        #expect(open(tabs[0]) && open(tabs[1]) && tabs[1].hasUnsavedPDFHighlights)

        // Closing the window asks too, and doesn't close it until they're let go.
        let window = try #require(controller.window)
        #expect(!controller.windowShouldClose(window))
        #expect(sheets().count == 1)
        try answer { $0.debugCancel() }
        #expect(!controller.windowClosed)

        // Asked again, let go: both close, and the tab you were on is in front again.
        manager.select(tabs[2])
        controller.closeManyWithUndo(Array(tabs[0...1]))
        try answer { $0.debugAlternate() }
        #expect(!open(tabs[0]) && !open(tabs[1]))
        #expect(manager.selectedTab === tabs[2])
        #expect(controller.windowShouldClose(window))
    }

    // MARK: Pictures

    /// With ZIGZAG_PDF_SHOTS set to a folder, pictures of the viewer with highlights, a note and its panel, light and
    /// dark, for the pull request.
    @Test func pictures() async throws {
        guard let folder = ProcessInfo.processInfo.environment["ZIGZAG_PDF_SHOTS"] else { return }
        let url = try Self.file(Self.syllabus())
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let picked = PDFHighlightColor.current
        defer { PDFHighlightColor.current = picked }
        for dark in [false, true] {
            let (viewer, window, _) = try await Self.viewer(url, data: try Data(contentsOf: url))
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setFrame(NSRect(x: 0, y: 0, width: 760, height: 620), display: false)
            viewer.frame = window.contentLayoutRect
            if dark {
                viewer.debug("dark")
                viewer.pdfView.selectedHighlight = viewer.highlights.last?.id
            } else {
                for (index, (line, color)) in [(2, PDFHighlightColor.Choice.yellow), (5, .green), (8, .blue)].enumerated() {
                    try await Self.selectLine(line, in: viewer)
                    viewer.pick(color)
                    let end = Date().addingTimeInterval(5)
                    while viewer.highlights.count <= index, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
                    await viewer.saved()
                }
                #expect(viewer.highlights.count == 3)
                if let first = viewer.highlights.first { viewer.setNote("Learn these three for the midterm.", for: first.id) }
                await viewer.saved()
            }
            viewer.layoutSubtreeIfNeeded()
            await withCheckedContinuation { done in viewer.pdfView.whenShown { done.resume() } }
            try await Task.sleep(for: .milliseconds(400))
            try Self.picture(of: viewer, to: URL(fileURLWithPath: folder).appendingPathComponent(dark ? "pdf-highlights-dark.png" : "pdf-highlights.png"))
            if !dark, let id = viewer.highlights.first?.id {
                viewer.openNote(id)
                try await Task.sleep(for: .milliseconds(500))
                try Self.picture(of: viewer, to: URL(fileURLWithPath: folder).appendingPathComponent("pdf-note.png"))
                PDFNotePanel.shown?.close()
            }
            viewer.leave()
            window.close()
        }
    }

    /// Selects line `index` of the first page's text.
    private static func selectLine(_ index: Int, in viewer: PDFViewerView) async throws {
        let text = try #require(await viewer.document?.text(page: 0))
        let lines = (text.string as String).components(separatedBy: "\n")
        let start = lines.prefix(index).reduce(0) { $0 + ($1 as NSString).length + 1 }
        viewer.pdfView.select(page: 0, range: NSRange(location: start, length: (lines[index] as NSString).length))
    }

    private static func picture(of view: NSView, to file: URL) throws {
        let backing: CGFloat = 2
        let width = Int(view.bounds.width * backing), height = Int(view.bounds.height * backing)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: backing, y: backing)
        // The views are flipped: the picture the right way up.
        context.translateBy(x: 0, y: view.bounds.height)
        context.scaleBy(x: 1, y: -1)
        view.effectiveAppearance.performAsCurrentDrawingAppearance { view.layer?.render(in: context) }
        let image = try #require(context.makeImage())
        let rep = NSBitmapImageRep(cgImage: image)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    /// A syllabus page: a title and lines of text, as a course's might be.
    static func syllabus() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        let lines: [(String, CGFloat, Bool)] = [
            ("Biology 101: Syllabus", 22, true),
            ("Week 1: Cells and their parts", 14, true),
            ("The cell membrane controls what enters and leaves the cell.", 12, false),
            ("Mitochondria release energy from food through respiration.", 12, false),
            ("Week 2: Genetics", 14, true),
            ("DNA carries the instructions for making proteins.", 12, false),
            ("Genes come in pairs, one from each parent.", 12, false),
            ("Week 3: Ecology", 14, true),
            ("Energy flows from producers to consumers in a food chain.", 12, false),
            ("Read chapters 4 and 5 before the lab on Thursday.", 12, false),
        ]
        var y: CGFloat = 720
        for (text, size, bold) in lines {
            let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            context.textPosition = CGPoint(x: 72, y: y)
            CTLineDraw(line, context)
            y -= size * 2.2
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
