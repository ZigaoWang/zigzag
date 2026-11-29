import AppKit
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
            #expect(header.wrapSwitch?.selectedIndex == -1)
            header.onRaw?(true)
            for _ in 0..<40 where tab.url?.fragment != FilePage.sourceAnchor { try await Task.sleep(for: .milliseconds(50)) }
            #expect(header.viewSwitch?.selectedIndex == 1)
            #expect(header.wrapSwitch?.isHidden == true)
            tab.goBack()
            for _ in 0..<40 where tab.url?.fragment != FilePage.noWrapAnchor { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.url?.fragment == FilePage.noWrapAnchor, "\(String(describing: tab.url)) \(String(describing: web.url))")
            #expect(tab.fileHeader === header)
            #expect(header.viewSwitch?.selectedIndex == 0)
            #expect(header.wrapSwitch?.isHidden == false)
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
