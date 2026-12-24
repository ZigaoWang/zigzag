import AppKit
import Testing
@testable import Zigzag

/// Pictures of stopping an import: the Stop button while importing, the stop question with its three answers, and
/// the screen left by Keep What Came or Undo It, light and dark. Drawn in process, never captured from the screen;
/// written to build/test-logs/shots as `import-stop-<name>-<light|dark>.png`.
@MainActor @Suite(.serialized)
struct ImportStopShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func save(_ view: NSView, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        // Lets the layers draw first; saved straight away, a screen just set up came out blank.
        pump(0.3)
        view.displayIfNeeded()
        let layer = try #require(view.layer)
        let scale: CGFloat = 2, size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: scale, y: scale)
        // The window's ground, which a layer render leaves out: dark text would otherwise sit on nothing.
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            context.setFillColor((view.window?.backgroundColor ?? Tokens.Color.formBackground).cgColor)
        }
        context.fill(CGRect(origin: .zero, size: size))
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("import-stop-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// Made-up files named for browsers, so no run reads a real browser's folders.
    private static func sources() -> [ImportCoordinator.Source] {
        let folder = URL(fileURLWithPath: "/tmp/zigzag-import-stop-\(UUID().uuidString)")
        return [ImportCoordinator.fileSource(folder.appendingPathComponent("Chrome")),
                ImportCoordinator.fileSource(folder.appendingPathComponent("Safari"))]
    }

    private func summary(_ source: String, passwords: Int = 0, bookmarks: Int = 0) -> ImportCoordinator.Summary {
        var summary = ImportCoordinator.Summary(source: source)
        summary.passwords = passwords
        summary.bookmarks = bookmarks
        return summary
    }

    private func host(dark: Bool, detect: @escaping @MainActor () -> [ImportCoordinator.Source]) -> (NSWindow, ImportView) {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 560, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = Tokens.Color.formBackground
        let view = ImportView(presentation: .window, detect: detect)
        view.wantsLayer = true
        window.contentView = view
        return (window, view)
    }

    /// Importing: Stop sits where it can be pressed, then the question names what came and what is still at it, with
    /// Keep What Came, Undo It and Cancel as its answers. Cancel goes on importing.
    @Test func theStopButtonAndQuestion() throws {
        let sources = Self.sources()
        for dark in [false, true] {
            let (window, view) = host(dark: dark, detect: { sources })
            defer { window.close() }
            view.debugBeginImporting(summaries: [summary("Arc", passwords: 214, bookmarks: 86)], working: "Chrome", waiting: ["Safari"])
            #expect(view.debugStage == .importing)
            let importing = try #require(view.subviews.compactMap { $0 as? PillButton }.first { $0.title == String(localized: "Importing…", comment: "Main button in the Import window while importing.") })
            #expect(!importing.isEnabled)
            let stop = view.debugStopButton
            #expect(!stop.isHidden && stop.isEnabled)
            #expect(stop.title == String(localized: "Stop", comment: "Button in the Import window while importing: stops the import, asking first."))
            // With no line under the title, the list keeps the distance it has from one.
            let importingNow = ImportLayoutTests.laidOut(view, height: 640)
            let heading = try #require(importingNow.first { ($0 as? NSTextField)?.stringValue == view.debugTitleText })
            let list = try #require(importingNow.first { $0 is NSScrollView })
            #expect(abs(ImportLayoutTests.place(heading).minY - ImportLayoutTests.place(list).maxY - Tokens.Space.x6) < 0.5)
            let stopFrame = stop.convert(stop.bounds, to: view)
            #expect(stopFrame.minX >= -0.5 && stopFrame.maxX <= view.bounds.width + 0.5, "Stop \(stopFrame) outside \(view.bounds)")
            #expect(stopFrame.minY >= -0.5 && stopFrame.maxY <= view.bounds.height + 0.5, "Stop \(stopFrame) outside \(view.bounds)")
            try save(view, "stop-button", dark: dark)

            view.debugAskToStop()
            pump(0.6)
            let sheet = try #require(view.subviews.compactMap { $0 as? ConfirmSheet }.last)
            #expect(sheet.accessibilityLabel() == String(localized: "Stop importing?",
                                                          comment: "Title of the question in the Import window when Stop is pressed, or its window is closed while importing."))
            #expect(sheet.frame.size == view.bounds.size)
            let panel = try #require(sheet.subviews.first { $0 is FloatingPanelView })
            let buttons = Self.all(panel).compactMap { $0 as? PillButton }.filter { !$0.isHidden }
            #expect(Set(buttons.map(\.title)) == Set([
                String(localized: "Cancel", comment: "Button in a sheet that asks before doing something."),
                String(localized: "Keep What Came", comment: "Button in the Import window's stop question: stop and keep what has already come over."),
                String(localized: "Undo It", comment: "Button in the Import window's stop question: stop and take back what has already come over."),
            ]))
            for button in buttons { #expect(button.isEnabled) }
            try PanelPolishShots.expectWholeButtons(in: panel, name: "import stop \(dark ? "dark" : "light")")
            PanelPolishShots.expectCapsuleButtons(in: sheet)
            let words = Self.all(sheet).compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: "\n")
            #expect(words.contains("Arc") && words.contains("Chrome") && words.contains("Safari"))
            try save(view, "stop-sheet", dark: dark)
            sheet.debugCancel()
            pump(0.4)
            #expect(view.debugStage == .importing)
        }
    }

    /// Keep What Came leaves the summary on screen instead of closing over it.
    @Test func keepWhatCameLeavesTheSummary() async throws {
        let sources = Self.sources()
        for dark in [false, true] {
            let (window, view) = host(dark: dark, detect: { sources })
            defer { window.close() }
            let arc = summary("Arc", passwords: 214, bookmarks: 86)
            view.debugBeginImporting(summaries: [arc], working: "Chrome", waiting: ["Safari"])
            _ = ImportLayoutTests.laidOut(view, height: 640)
            #expect(view.stopBeforeClosing())
            pump(0.5)
            let sheet = try #require(view.subviews.compactMap { $0 as? ConfirmSheet }.last)
            sheet.debugConfirm()
            for _ in 0..<200 where view.debugStage != .done { try? await Task.sleep(for: .milliseconds(10)) }
            #expect(view.debugStage == .done)
            // Offscreen windows don't run the fade's completion, so take the sheet away as its fade would.
            view.subviews.compactMap { $0 as? ConfirmSheet }.forEach { $0.removeFromSuperview() }
            #expect(!view.subviews.contains { $0 is ConfirmSheet })
            #expect(view.debugTitleText == String(localized: "Import stopped", comment: "Title of the Import window when the import was stopped."))
            let came = [arc].filter(\.broughtAny).map(\.sentence).reduce("") { Words.sentences($0, $1) }
            let expected = Words.sentences(came, String(localized: "What came over before you stopped is in your sidebar. You can bring the rest over anytime from Settings.",
                                                           comment: "Import window when an import was stopped after some things came over."))
            #expect(view.debugSubtitleText == expected)
            #expect(view.debugPrimaryTitle == String(localized: "Done", comment: "Button that closes the Import window when the import is done."))
            #expect(view.debugStopButton.isHidden)
            let shown = ImportLayoutTests.laidOut(view, height: 640)
            ImportLayoutTests.expectNothingPiled(shown)
            try save(view, "kept", dark: dark)
        }
    }

    /// Undo It says what it took back, and either that nothing is left or what had changed and so stayed.
    @Test func undoItShowsWhatWasTakenBack() throws {
        let sources = Self.sources()
        for dark in [false, true] {
            let (window, view) = host(dark: dark, detect: { sources })
            defer { window.close() }
            view.debugBeginImporting(summaries: [summary("Arc", passwords: 214, bookmarks: 86)], working: "Chrome", waiting: ["Safari"])
            _ = ImportLayoutTests.laidOut(view, height: 640)
            var allBack = ImportUndo.Report()
            allBack.takenBack = [String(localized: "\(214) passwords", comment: "Item in a list of what a browser holds or what came over, in the Import window."),
                                 String(localized: "\(86) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.")]
            view.debugFinishStopped(allBack)
            #expect(view.debugStage == .done)
            #expect(view.debugTitleText == String(localized: "Import stopped", comment: "Title of the Import window when the import was stopped."))
            let took = Words.list(allBack.takenBack)
            let expected = Words.sentences(
                String(localized: "Took back \(took).", comment: "Import window after Undo It on a stopped import: what was taken back, like “Took back 214 passwords and 86 bookmarks.”"),
                String(localized: "Nothing from this import is left.", comment: "Import window after Undo It on a stopped import: everything it brought was taken back."))
            #expect(view.debugSubtitleText == expected)
            #expect(view.debugPrimaryTitle == String(localized: "Done", comment: "Button that closes the Import window when the import is done."))
            #expect(view.debugStopButton.isHidden)
            let shown = ImportLayoutTests.laidOut(view, height: 640)
            ImportLayoutTests.expectNothingPiled(shown)
            // Nothing sits under the words here, so Done is as close as it is under a list.
            let words = try #require(shown.first { ($0 as? NSTextField)?.stringValue == expected })
            let done = try #require(shown.first { ($0 as? PillButton)?.style == .prominent })
            #expect(abs(ImportLayoutTests.place(words).minY - ImportLayoutTests.place(done).maxY - Tokens.Space.x2 - Tokens.Space.x8) < 0.5)
            try save(view, "undone", dark: dark)

            var someStayed = ImportUndo.Report()
            someStayed.takenBack = [String(localized: "\(3) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.")]
            someStayed.stayed = [String(localized: "Some bookmarks changed while the import ran, so they stayed.",
                                             comment: "Import window after Undo It on a stopped import: some bookmarks it brought couldn't be taken back.")]
            view.debugBeginImporting(summaries: [summary("Arc", bookmarks: 4)], working: nil, waiting: [])
            view.debugFinishStopped(someStayed)
            #expect(view.debugStage == .done)
            #expect(view.debugSubtitleText.contains(someStayed.stayed[0]))
            _ = ImportLayoutTests.laidOut(view, height: 640)
            try save(view, "undone-some-stayed", dark: dark)
        }
    }
}
