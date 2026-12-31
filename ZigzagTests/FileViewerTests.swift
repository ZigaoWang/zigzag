import AppKit
import Foundation
import os
import Testing
import UniformTypeIdentifiers
import WebKit
@testable import Zigzag

/// Files in a tab (#566): Office and Apple documents in Quick Look, folders as a list, and text, code, JSON and CSV
/// files: what the HTML holds, what it leaves out, and the page in a real tab.
@MainActor
struct FileViewerTests {
    /// ⌘O offers every kind of file a tab can show.
    @Test func openFileOffersEveryKindATabShows() {
        for name in ["html", "xhtml", "pdf", "png", "svg", "webarchive", "md", "txt", "log", "json", "jsonl", "geojson", "csv", "tsv", "docx", "xlsx", "pptx",
                     "pages", "numbers", "key", "rtf", "yaml", "toml", "go", "rs", "swift", "py", "mp4", "mp3"] {
            let type = UTType(filenameExtension: name)
            #expect(type.map { type in FilePages.openableTypes.contains { type.conforms(to: $0) } } == true, "\(name): \(String(describing: type))")
        }
        #expect(!FilePages.openableTypes.contains { UTType.zip.conforms(to: $0) || UTType.application.conforms(to: $0) })
    }

    private let fileBase = URL(fileURLWithPath: "/tmp/notes/main.swift")

    /// The lines, without their numbers.
    private func lines(_ text: String, _ language: CodeHTML.Language?) -> String {
        var out: [UInt8] = []
        CodeHTML.lines(text, language: language, into: &out)
        return String(decoding: out, as: UTF8.self).replacingOccurrences(of: #" data-n="\d+"( style="--i:\d+")?"#, with: "", options: .regularExpression)
    }

    private func page(_ text: String, _ kind: FilePage.Kind, name: String) -> String {
        FilePage.html(for: text, kind: kind, source: URL(fileURLWithPath: "/tmp/notes/" + name), access: nil,
                      labels: .current, style: "", language: "en")
    }

    // MARK: Quick Look

    @Test func aDocxAndXlsxOnYourMacOpenInQuickLook() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let docx = folder.appendingPathComponent("Report.docx")
        try wordDocument().write(to: docx)
        let xlsx = folder.appendingPathComponent("Budget.xlsx")
        try spreadsheet(in: folder).write(to: xlsx)
        for file in [docx, xlsx] {
            let tab = Tab(url: nil, spaceID: UUID())
            defer { tab.close() }
            tab.load(file)
            let viewer = try await previewing(in: tab)
            #expect(viewer.source == file)
            #expect((viewer.preview?.previewItem as? NSURL) as URL? == file)
            #expect(QuickLookPage.source(of: tab.url) == file)
            #expect(tab.shownURL == file)
            #expect(AddressView.name(of: tab.url) == file.lastPathComponent)
            #expect(viewer.data == nil)
            let page = tab.ensureWebView()
            for _ in 0..<100 where page.isLoading || page.title != file.lastPathComponent { try await Task.sleep(for: .milliseconds(50)) }
            #expect(page.title == file.lastPathComponent, "\(String(describing: page.title)) \(String(describing: page.url))")
            #expect(try await page.evaluateJavaScript("document.scripts.length", in: nil, contentWorld: .defaultClient) as? Int == 0)
            #if DEBUG
            #expect(viewer.debugTitles.first == file.lastPathComponent)
            #expect(viewer.debugTitles.contains(String(localized: "Show in Finder", comment: "Button at the top of an Office or Apple document shown in a tab, for a file on the Mac.")))
            #endif
        }
    }

    @Test func officeDocumentsNeverHoldUpTheApp() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pptx = folder.appendingPathComponent("Plan.pptx")
        try Self.presentation(in: folder).write(to: pptx)
        let docx = folder.appendingPathComponent("Report.docx")
        try wordDocument().write(to: docx)
        let xlsx = folder.appendingPathComponent("Budget.xlsx")
        try spreadsheet(in: folder).write(to: xlsx)
        let linked = folder.appendingPathComponent("Linked.docx")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: docx)
        let broken = folder.appendingPathComponent("Broken.pptx")
        try Data("not a deck".utf8).write(to: broken)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 640), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.orderFrontRegardless()
        for file in [pptx, docx, xlsx, linked, broken] {
            let viewer = QuickLookViewerView(source: file, name: file.lastPathComponent, isPrivate: true)
            viewer.frame = NSRect(x: 0, y: 0, width: 900, height: 640)
            window.contentView = viewer
            defer { viewer.close() }
            let watch = MainThreadWatch()
            watch.start()
            let start = ContinuousClock.now
            viewer.load(from: WKWebView())
            // A preview or the message within a few seconds.
            var shown: String?
            while ContinuousClock.now - start < .seconds(8) {
                try await Task.sleep(for: .milliseconds(50))
                shown = viewer.preview.flatMap(DocumentPreview.displayBundleID(of:))
                if viewer.showsMessage || (shown != nil && shown != DocumentPreview.generic) { break }
            }
            try await Task.sleep(for: .seconds(1))
            let worst = await watch.stop()
            #expect(worst < 0.25, "\(file.lastPathComponent): main thread held \(Int(worst * 1000)) ms")
            if file == broken {
                for _ in 0..<100 where !viewer.showsMessage { try await Task.sleep(for: .milliseconds(50)) }
                #expect(viewer.showsMessage && viewer.preview == nil)
                continue
            }
            #expect(!viewer.showsMessage, "\(file.lastPathComponent)")
            #expect(shown != nil && shown != DocumentPreview.generic, "\(file.lastPathComponent): \(String(describing: shown))")
            // Slides draw in Quick Look's process, never with a WebKit 1 view in this one.
            let legacy: AnyClass? = NSClassFromString("WebView")
            #expect(!Self.contains(viewer) { legacy.map($0.isKind(of:)) == true }, "\(file.lastPathComponent)")
            if file == pptx { #expect(shown == DocumentPreview.legacyWeb) }
        }
    }

    private static func contains(_ view: NSView, where test: (NSView) -> Bool) -> Bool {
        test(view) || view.subviews.contains { contains($0, where: test) }
    }

    @Test func aWebDocumentDownloadsThenPreviews() async throws {
        let document = try wordDocument()
        let server = try LocalPageServer { _, path in
            switch path {
            case "/files/report.docx":
                return .init(headers: ["Content-Type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"], body: document)
            case "/get?id=7":
                return .init(headers: ["Content-Type": "application/octet-stream", "Content-Disposition": "inline; filename=\"Minutes.docx\""], body: document)
            default:
                return .init(status: "404 Not Found", body: Data())
            }
        }
        let site = try await server.start()
        defer { server.stop() }
        for (path, name) in [("/files/report.docx", "report.docx"), ("/get?id=7", "Minutes.docx")] {
            let address = URL(string: site.absoluteString + path)!
            let tab = Tab(url: nil, spaceID: UUID())
            defer { tab.close() }
            tab.load(address)
            let viewer = try await previewing(in: tab)
            #expect(viewer.source == address)
            #expect(tab.shownURL == address)
            // Held on disk, not in memory too; Download saves the bytes as they came.
            #expect(viewer.data == nil)
            #expect(await viewer.debugDownloadBytes() == document)
            let copy = try #require(viewer.file)
            #expect(copy.lastPathComponent == name)
            #expect(copy.path.hasPrefix(DocumentCopies.shared.folder.path))
            #expect(try Data(contentsOf: copy) == document)
            // Marked as from the web, as a download is.
            #expect((try copy.resourceValues(forKeys: [.quarantinePropertiesKey])).quarantineProperties != nil)
            #expect((viewer.preview?.previewItem as? NSURL) as URL? == copy)
            // Its copy goes with the viewer.
            tab.load(URL(string: site.absoluteString + "/other")!)
            for _ in 0..<100 where tab.quickLookViewer != nil { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.quickLookViewer == nil)
            #expect(!FileManager.default.fileExists(atPath: copy.path))
        }
    }

    /// A private window's copies are in a folder every launch empties; none is left when Zigzag quits.
    @Test func webDocumentsLeaveNoCopyBehind() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        let copies = DocumentCopies(folder: folder.appendingPathComponent("Any", isDirectory: true), privateFolder: folder.appendingPathComponent("Private", isDirectory: true))
        let bytes = Data("words".utf8)
        func age(_ copy: URL) throws {
            try FileManager.default.setAttributes([.creationDate: Date().addingTimeInterval(-2 * 86_400)], ofItemAtPath: copy.deletingLastPathComponent().path)
        }
        let shown = try #require(copies.write(bytes, named: "a.docx", isPrivate: false))
        // Open for two days, it stays as other documents come and go.
        try age(shown)
        let secret = try #require(copies.write(bytes, named: "b.docx", isPrivate: true))
        let left = try #require(copies.write(bytes, named: "c.docx", isPrivate: true))
        #expect(shown.path.hasPrefix(copies.folder.path) && secret.path.hasPrefix(copies.privateFolder.path))
        #expect(try Data(contentsOf: secret) == bytes)
        #expect(try FileManager.default.attributesOfItem(atPath: copies.privateFolder.path)[.posixPermissions] as? Int == 0o700)
        // A tab leaves one, then Zigzag quits.
        copies.remove(left)
        #expect(!there(left.deletingLastPathComponent()) && there(shown) && there(secret))
        copies.removeAll()
        #expect(!there(shown.deletingLastPathComponent()) && !there(secret.deletingLastPathComponent()))
        // Left by a crash: the private one goes at launch, another only once it's a day old.
        let crashed = DocumentCopies(folder: copies.folder, privateFolder: copies.privateFolder)
        let fresh = try #require(crashed.write(bytes, named: "d.docx", isPrivate: false))
        let old = try #require(crashed.write(bytes, named: "e.docx", isPrivate: false))
        let hidden = try #require(crashed.write(bytes, named: "f.docx", isPrivate: true))
        try age(old)
        copies.cleanUpAtLaunch()
        #expect(there(fresh) && !there(old) && !there(hidden))

        // A private tab's document goes to the private folder, and with the tab.
        let document = try wordDocument()
        let server = try LocalPageServer { _, _ in
            .init(headers: ["Content-Type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"], body: document)
        }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: nil, spaceID: UUID())
        tab.privateStore = .nonPersistent()
        defer { tab.close() }
        tab.load(site.appendingPathComponent("statement.docx"))
        let viewer = try await previewing(in: tab)
        let copy = try #require(viewer.file)
        #expect(copy.path.hasPrefix(DocumentCopies.shared.privateFolder.path))
        tab.close()
        #expect(!there(copy))
    }

    /// Reload, and going to the same document again, read it from disk once more, at the zoom it had.
    @Test func aReloadShowsADocumentAsItIsNow() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Report.docx")
        try wordDocument().write(to: file)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(file)
        var viewer = try await previewing(in: tab)
        viewer.setZoom(1.5)
        let ways: [(String, @MainActor () -> Void)] = [("Reload", { tab.reload() }), ("Reload from origin", { tab.reloadFromOrigin() }), ("Opened again", { tab.load(file) })]
        for (name, again) in ways {
            try wordDocument(name).write(to: file)
            again()
            let next = try await previewing(in: tab)
            #expect(next !== viewer, "\(name)")
            #expect(viewer.preview == nil && viewer.file == nil, "\(name)")
            #expect(next.file == file && next.zoom == 1.5, "\(name)")
            #expect(tab.shownURL == file, "\(name)")
            viewer = next
        }
        // Read once for each: its page arriving under it changes nothing.
        let page = tab.ensureWebView()
        for _ in 0..<100 where page.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        #expect(tab.quickLookViewer === viewer)
    }

    @Test func aReloadFetchesAWebDocumentAgain() async throws {
        nonisolated final class Count: @unchecked Sendable { var asked = 0 }
        let count = Count()
        let document = try wordDocument()
        let server = try LocalPageServer { _, path in
            guard path == "/report.docx" else { return .init(status: "404 Not Found", body: Data()) }
            count.asked += 1
            // WebKit's request gets the document; the viewer's own fetch fails the first time.
            if count.asked == 2 { return .init(status: "503 Service Unavailable", body: Data()) }
            return .init(headers: ["Content-Type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"], body: document)
        }
        let site = try await server.start()
        defer { server.stop() }
        let address = site.appendingPathComponent("report.docx")
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        // Its web view first, so WebKit asks for the address once.
        tab.ensureWebView()
        tab.load(address)
        for _ in 0..<200 where tab.quickLookViewer?.showsMessage != true { try await Task.sleep(for: .milliseconds(50)) }
        #expect(tab.quickLookViewer?.showsMessage == true)
        #expect(count.asked == 2)
        tab.reload()
        let viewer = try await previewing(in: tab)
        #expect(!viewer.showsMessage)
        #expect(await viewer.debugDownloadBytes() == document)
        #expect(tab.shownURL == address)
        #expect(count.asked == 3)
    }

    /// Signed out since, or the document gone from its site: Reload shows the page it sends, in a tab a page opened too.
    @Test func aReloadShowsWhatTheSiteSendsInPlaceOfADocument() async throws {
        let document = try wordDocument()
        // The status the document is answered with.
        let status = OSAllocatedUnfairLock(initialState: "200 OK")
        // How often the picky address was asked: it sends WebKit the document and the viewer a page.
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let word = ["Content-Type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"]
        let server = try LocalPageServer { _, path in
            switch path {
            case "/report.docx":
                switch status.withLock({ $0 }) {
                case "200 OK": return .init(headers: word, body: document)
                case "302 Found": return .init(status: "302 Found", headers: ["Location": "/signin"])
                case let error: return .init(status: error, body: Data("<title>Gone</title>".utf8))
                }
            case "/signin": return .html("<title>Sign in</title>")
            case "/picky.docx":
                let turn = asked.withLock { $0 += 1; return $0 }
                return [1, 4].contains(turn) ? .init(headers: word, body: document) : .html("<title>Sign in</title>")
            default: return .init(status: "404 Not Found", body: Data())
            }
        }
        let site = try await server.start()
        defer { server.stop() }
        let opener = Tab(url: nil, spaceID: UUID())
        defer { opener.close() }
        for (byPage, later, title, path) in [(false, "302 Found", "Sign in", "signin"), (true, "302 Found", "Sign in", "signin"), (false, "410 Gone", "Gone", "report.docx")] {
            let tab = Tab(url: nil, spaceID: UUID(), configuration: byPage ? opener.ensureWebView().configuration : nil)
            defer { tab.close() }
            // Its web view first, so WebKit asks for each address once.
            let page = tab.ensureWebView()
            status.withLock { $0 = "200 OK" }
            tab.load(site.appendingPathComponent("report.docx"))
            let viewer = try await previewing(in: tab)
            let copy = try #require(viewer.file)
            status.withLock { $0 = later }
            tab.reload()
            for _ in 0..<200 where page.isLoading || page.title != title || tab.quickLookViewer != nil { try await Task.sleep(for: .milliseconds(50)) }
            #expect(page.title == title, "\(byPage)")
            #expect(tab.quickLookViewer == nil && tab.shownURL == site.appendingPathComponent(path), "\(byPage) \(later)")
            #expect(!FileManager.default.fileExists(atPath: copy.path))

            // A page sent to the viewer isn't taken as the document, and Reload asks for it only once more.
            asked.withLock { $0 = 0 }
            let picky = site.appendingPathComponent("picky.docx")
            tab.load(picky)
            for _ in 0..<200 where tab.quickLookViewer?.showsMessage != true { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.quickLookViewer?.showsMessage == true && tab.quickLookViewer?.file == nil, "\(byPage)")
            #expect(asked.withLock({ $0 }) == 2, "\(byPage)")
            tab.reload()
            for _ in 0..<200 where asked.withLock({ $0 }) < 5 || tab.quickLookViewer?.showsMessage != true { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .milliseconds(500))
            let state = "\(byPage): \(tab.shownURL?.path ?? "-"), page \(page.url?.path ?? "-") \(page.title ?? "-") loading \(page.isLoading), viewer \(tab.quickLookViewer != nil) \(tab.quickLookViewer?.file?.lastPathComponent ?? "-")"
            #expect(tab.quickLookViewer?.showsMessage == true && tab.shownURL == picky, "\(state)")
            #expect(asked.withLock({ $0 }) == 5, "\(state)")
        }
    }

    @Test func responsesThatOpenInQuickLook() {
        func http(_ path: String, _ mime: String, status: Int = 200, headers: [String: String] = [:]) -> URLResponse {
            HTTPURLResponse(url: URL(string: "https://example.com" + path)!, statusCode: status, httpVersion: "HTTP/1.1",
                            headerFields: ["Content-Type": mime].merging(headers) { $1 })!
        }
        let docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        #expect(QuickLookPage.shows(http("/a/Report.docx", docx), isGet: true) == "Report.docx")
        #expect(QuickLookPage.shows(http("/download", docx), isGet: true) == "download.docx")
        #expect(QuickLookPage.shows(http("/sheet.xlsx", "application/octet-stream"), isGet: true) == "sheet.xlsx")
        #expect(QuickLookPage.shows(http("/talk.key", "application/x-iwork-keynote-sffkey"), isGet: true) == "talk.key")
        #expect(QuickLookPage.shows(http("/notes.rtf", "text/rtf"), isGet: true) == "notes.rtf")
        #expect(QuickLookPage.shows(http("/f", "application/octet-stream", headers: ["Content-Disposition": "inline; filename=Plan.pptx"]), isGet: true) == "Plan.pptx")
        // An attachment you asked to download still downloads; so does a form's reply, an error, or anything else.
        #expect(QuickLookPage.shows(http("/Report.docx", docx, headers: ["Content-Disposition": "attachment; filename=Report.docx"]), isGet: true) == nil)
        #expect(QuickLookPage.shows(http("/Report.docx", docx), isGet: false) == nil)
        #expect(QuickLookPage.shows(http("/Report.docx", docx, status: 404), isGet: true) == nil)
        #expect(QuickLookPage.shows(http("/app.zip", "application/zip"), isGet: true) == nil)
        #expect(QuickLookPage.shows(http("/page.html", "text/html"), isGet: true) == nil)
        let big = HTTPURLResponse(url: URL(string: "https://example.com/big.docx")!, statusCode: 200, httpVersion: "HTTP/1.1",
                                  headerFields: ["Content-Type": docx, "Content-Length": String(QuickLookPage.maxBytes + 1)])!
        #expect(QuickLookPage.shows(big, isGet: true) == nil)
        #expect(QuickLookPage.isWebPage(type: "text/html") && QuickLookPage.isWebPage(type: "application/xhtml+xml"))
        #expect(!QuickLookPage.isWebPage(type: docx) && !QuickLookPage.isWebPage(type: "application/octet-stream") && !QuickLookPage.isWebPage(type: nil))
        // On your Mac, by name.
        #expect(QuickLookPage.showsFile(URL(fileURLWithPath: "/tmp/a.PAGES")))
        #expect(QuickLookPage.showsFile(URL(fileURLWithPath: "/tmp/a.numbers", isDirectory: true)))
        #expect(!QuickLookPage.showsFile(URL(fileURLWithPath: "/tmp/a.html")))
        #expect(!QuickLookPage.showsFile(URL(string: "https://example.com/a.docx")!))
        // The address names the file, and nothing but a file or the web.
        let page = QuickLookPage.address(for: URL(string: "https://example.com/a%20b/x.docx?token=1&y=2")!, name: "x.docx")
        #expect(QuickLookPage.source(of: page) == URL(string: "https://example.com/a%20b/x.docx?token=1&y=2")!)
        #expect(QuickLookPage.name(of: page) == "x.docx")
        #expect(QuickLookPage.source(of: URL(string: "zigzag://quicklook?url=javascript:alert(1)")!) == nil)
        #expect(!QuickLookPage.name(of: QuickLookPage.address(for: URL(string: "https://example.com/x.docx")!, name: "../../evil.docx")).contains("/"))
        // Its blank page sends the tab nowhere.
        #expect(!FilePages.mayLink(fromHost: QuickLookPage.host, current: page, to: URL(string: "zigzag://settings")!))
    }

    // MARK: Folders

    @Test func aFolderListsSortsAndOpens() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(repeating: 65, count: 3000).write(to: folder.appendingPathComponent("b.txt"))
        try Data(repeating: 65, count: 10).write(to: folder.appendingPathComponent("a.txt"))
        try Data("x".utf8).write(to: folder.appendingPathComponent(".secret"))
        try wordDocument().write(to: folder.appendingPathComponent("c.docx"))
        try Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18)).write(to: folder.appendingPathComponent("d.zip"))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sub", isDirectory: true), withIntermediateDirectories: false)
        try Data("# In sub".utf8).write(to: folder.appendingPathComponent("Sub/inner.md"))

        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(folder)
        let page = try await listing(in: tab, folder: folder)
        #expect(tab.shownURL == FolderPage.asFolder(folder))
        #expect(try await ask(page, "document.scripts.length") as? Int == 0)
        #expect(try await names(page) == ["a.txt", "b.txt", "c.docx", "d.zip", "Sub"])
        #expect(try await ask(page, "document.title") as? String == folder.lastPathComponent)

        // Size: largest first, the folder, which has none, last.
        _ = try await ask(page, "document.querySelector('.head a.size').click()")
        try await waitFor(tab) { FolderPage.choice(of: $0).sort == .size }
        _ = try await listing(in: tab, folder: folder)
        let files = ["a.txt", "b.txt", "c.docx", "d.zip"]
        let size = { (name: String) in (try? folder.appendingPathComponent(name).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        #expect(try await names(page) == files.sorted { size($0) > size($1) } + ["Sub"])
        #expect(try await ask(page, "document.querySelector('.head a.sorted').getAttribute('aria-sort')") as? String == "descending")
        // Name again, then turned around.
        _ = try await ask(page, "document.querySelector('.head a.name').click()")
        try await waitFor(tab) { FolderPage.choice(of: $0).sort == .name }
        _ = try await listing(in: tab, folder: folder)
        _ = try await ask(page, "document.querySelector('.head a.name').click()")
        try await waitFor(tab) { FolderPage.choice(of: $0).descending }
        _ = try await listing(in: tab, folder: folder)
        #expect(try await names(page) == ["Sub", "d.zip", "c.docx", "b.txt", "a.txt"])

        // Hidden files show with the toggle.
        _ = try await ask(page, "document.querySelector('.page-header a.button:last-child').click()")
        try await waitFor(tab) { FolderPage.choice(of: $0).hidden }
        _ = try await listing(in: tab, folder: folder)
        #expect(try await names(page).contains(".secret"))

        // A folder opens its list; a document opens in Quick Look; a file a tab doesn't show opens in Quick Look too.
        _ = try await ask(page, "[...document.querySelectorAll('.row')].find(r => r.textContent.includes('Sub')).click()")
        _ = try await listing(in: tab, folder: folder.appendingPathComponent("Sub", isDirectory: true))
        #expect(try await names(page) == ["inner.md"])
        tab.goBack()
        _ = try await listing(in: tab, folder: folder)
        _ = try await ask(page, "[...document.querySelectorAll('.row')].find(r => r.textContent.includes('c.docx')).click()")
        let document = try await previewing(in: tab)
        #expect(document.source.resolvingSymlinksInPath() == folder.appendingPathComponent("c.docx").resolvingSymlinksInPath())
        tab.goBack()
        _ = try await listing(in: tab, folder: folder)
        _ = try await ask(page, "[...document.querySelectorAll('.row')].find(r => r.textContent.includes('d.zip')).click()")
        let archive = try await previewing(in: tab)
        #expect(archive.source.resolvingSymlinksInPath() == folder.appendingPathComponent("d.zip").resolvingSymlinksInPath())
    }

    /// ⌘-click on a row opens it in a tab of its own: a file by its address, a folder's list and a file nothing in a
    /// tab shows by Zigzag's. A column's heading still sorts the list (#1057).
    @Test func aCommandClickInAFolderOpensATab() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("a".utf8).write(to: folder.appendingPathComponent("a.txt"))
        try Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18)).write(to: folder.appendingPathComponent("d.zip"))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sub", isDirectory: true), withIntermediateDirectories: false)
        let host = LinkRecordingHost()
        let tab = Tab(url: nil, spaceID: UUID())
        tab.host = host
        defer { tab.close() }
        tab.load(folder)
        let page = try await listing(in: tab, folder: folder)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        page.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        window.contentView?.addSubview(page)
        for _ in 0..<100 where try await ask(page, "innerWidth") as? Int != 900 { try await Task.sleep(for: .milliseconds(50)) }

        func click(_ element: String, _ flags: NSEvent.ModifierFlags) async throws {
            let found = try await ask(page, "(() => { const r = \(element).getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()")
            let middle = try #require(found as? [Double])
            window.makeFirstResponder(page)
            let point = page.convert(NSPoint(x: middle[0], y: page.isFlipped ? middle[1] : page.bounds.height - middle[1]), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                if type == .leftMouseDown { page.mouseDown(with: event) } else { page.mouseUp(with: event) }
            }
        }
        let rows: [(String, NSEvent.ModifierFlags)] = [("a.txt", .command), ("d.zip", .command), ("Sub", [.command, .shift])]
        for (row, flags) in rows {
            let opened = host.opened.count
            try await click("[...document.querySelectorAll('.row')].find(r => r.textContent.includes('\(row)'))", flags)
            for _ in 0..<100 where host.opened.count == opened { try await Task.sleep(for: .milliseconds(50)) }
        }
        try #require(host.opened.count == 3)
        #expect(host.opened.map(\.disposition) == [.backgroundTab, .backgroundTab, .foregroundTab])
        #expect(host.opened.map(\.sender) == [.page, .zigzag, .zigzag])
        #expect(host.opened[0].url.lastPathComponent == "a.txt" && host.opened[0].url.isFileURL)
        #expect(QuickLookPage.source(of: host.opened[1].url)?.lastPathComponent == "d.zip")
        #expect(FolderPage.source(of: host.opened[2].url)?.lastPathComponent == "Sub")
        // The list stays where it was.
        #expect(FolderPage.source(of: page.url)?.standardizedFileURL == FolderPage.asFolder(folder).standardizedFileURL && !page.isLoading)
        try await click("document.querySelector('.head a.size')", .command)
        try await waitFor(tab) { FolderPage.choice(of: $0).sort == .size }
        #expect(host.opened.count == 3)
    }

    /// With the sidebar hidden, a folder opened behind from a list shows its row for a moment, as a site's link does; a
    /// tab Zigzag opens itself shows none (#1057).
    @Test func aFolderOpenedBehindShowsItsRowWithTheSidebarHidden() throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let list = manager.newTab(url: FolderPage.address(for: folder))
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.sidebarVisible = false
        controller.open(FolderPage.address(for: sub), disposition: .backgroundTab)
        #expect(!controller.newTabNote.isShowing)
        controller.tab(list, openURL: FolderPage.address(for: sub), disposition: .backgroundTab, by: .zigzag)
        #expect(controller.newTabNote.isShowing)
        #expect(manager.selectedTab === list)
    }

    /// A link to a folder or file elsewhere shows as what it points to, under its own name, and opens as that does.
    @Test func linksInAFolderOpenWhatTheyPointTo() async throws {
        let folder = try scratch(), elsewhere = try scratch()
        defer { for made in [folder, elsewhere] { try? FileManager.default.removeItem(at: made) } }
        let notes = elsewhere.appendingPathComponent("notes.txt")
        try Data("shared notes".utf8).write(to: notes)
        let deeper = elsewhere.appendingPathComponent("Deeper", isDirectory: true)
        try FileManager.default.createDirectory(at: deeper, withIntermediateDirectories: false)
        try Data("# In deeper".utf8).write(to: deeper.appendingPathComponent("inner.md"))
        let archive = elsewhere.appendingPathComponent("files.zip")
        try Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18)).write(to: archive)
        let project = folder.appendingPathComponent("Project"), shared = folder.appendingPathComponent("Shared")
        try FileManager.default.createSymbolicLink(at: project, withDestinationURL: elsewhere)
        try FileManager.default.createSymbolicLink(at: shared, withDestinationURL: notes)
        let packed = folder.appendingPathComponent("Packed")
        try FileManager.default.createSymbolicLink(at: packed, withDestinationURL: archive)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Gone"), withDestinationURL: elsewhere.appendingPathComponent("nothing"))

        let real = try #require(FolderPage.entries(of: elsewhere, hidden: false))
        let entries = try #require(FolderPage.entries(of: folder, hidden: false))
        func entry(_ name: String, in list: [FolderPage.Entry]) throws -> FolderPage.Entry { try #require(list.first { $0.name == name }) }
        let linkedFolder = try entry("Project", in: entries), linkedFile = try entry("Shared", in: entries), gone = try entry("Gone", in: entries)
        let realFolder = try entry("Deeper", in: real), realFile = try entry("notes.txt", in: real)
        #expect(linkedFolder.isFolder && linkedFolder.size == nil && linkedFolder.kind == realFolder.kind)
        #expect(linkedFile.kind == realFile.kind && linkedFile.size == 12 && linkedFile.opensInTab && !linkedFile.isFolder)
        #expect(linkedFile.url.standardizedFileURL.path == shared.standardizedFileURL.path)
        let linkedArchive = try entry("Packed", in: entries), realArchive = try entry("files.zip", in: real)
        #expect(linkedArchive.kind == realArchive.kind && linkedArchive.size == 22 && !linkedArchive.opensInTab)
        #expect(!gone.isFolder && !gone.opensInTab)
        #expect(FolderPage.lists(project) && !FolderPage.lists(shared) && !FolderPage.lists(gone.url))
        // The startup disk's own links.
        #expect(FolderPage.lists(URL(fileURLWithPath: "/tmp", isDirectory: false)))
        #expect(FolderPage.entries(of: URL(fileURLWithPath: "/etc", isDirectory: true), hidden: false)?.contains { $0.url.path == "/etc/hosts" } == true)

        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        func click(_ name: String, on page: WKWebView) async throws {
            _ = try await ask(page, "[...document.querySelectorAll('.row')].find(r => r.textContent.includes('\(name)')).click()")
        }
        tab.load(folder)
        let page = try await listing(in: tab, folder: folder)
        try await click("Project", on: page)
        _ = try await listing(in: tab, folder: project)
        #expect(try await names(page) == ["Deeper", "files.zip", "notes.txt"])
        // A folder and a file past the link open too, at the address you came by.
        try await click("Deeper", on: page)
        _ = try await listing(in: tab, folder: project.appendingPathComponent("Deeper", isDirectory: true))
        #expect(try await names(page) == ["inner.md"])
        tab.goBack()
        _ = try await listing(in: tab, folder: project)
        try await click("notes.txt", on: page)
        #expect(try await body(of: tab, contains: "shared notes"))
        #expect(tab.shownURL?.standardizedFileURL.path == project.appendingPathComponent("notes.txt").standardizedFileURL.path)
        tab.load(folder)
        _ = try await listing(in: tab, folder: folder)
        try await click("Shared", on: page)
        #expect(try await body(of: tab, contains: "shared notes"))
        #expect(tab.shownURL?.standardizedFileURL.path == notes.standardizedFileURL.path)
        // A file only Quick Look shows: it's given the file itself, under the link's name.
        tab.load(folder)
        _ = try await listing(in: tab, folder: folder)
        try await click("Packed", on: page)
        let viewer = try await previewing(in: tab)
        #expect(viewer.name == "Packed" && viewer.source.standardizedFileURL.path == packed.standardizedFileURL.path)
        #expect(viewer.file?.standardizedFileURL.path == archive.standardizedFileURL.path)
    }

    /// A request for an icon, keeping what it's answered.
    @MainActor private final class IconRequest: NSObject, WKURLSchemeTask {
        let request: URLRequest
        var data = Data()
        var failed = false
        init(_ url: URL, page: URL) {
            var request = URLRequest(url: url)
            request.mainDocumentURL = page
            self.request = request
        }
        func didReceive(_ response: URLResponse) {}
        func didReceive(_ data: Data) { self.data.append(data) }
        func didFinish() {}
        func didFailWithError(_ error: any Error) { failed = true }
    }

    @Test func aFullIconCacheMakesRoomForOneInsteadOfEmptying() {
        let kept = FolderPage.icons
        defer { FolderPage.icons = kept }
        FolderPage.icons = Dictionary(uniqueKeysWithValues: (0...400).map { ("test.kind.\($0)", Data([1])) })
        let page = FolderPage.address(for: URL(fileURLWithPath: "/tmp/notes", isDirectory: true))
        let request = IconRequest(URL(string: "\(FilePage.scheme)://\(FolderPage.iconHost)?type=public.plain-text")!, page: page)
        FolderPage.serveIcon(request)
        #expect(!request.failed && !request.data.isEmpty)
        #expect(FolderPage.icons["public.plain-text"] == request.data)
        #expect(FolderPage.icons.count == 401)
    }

    @Test func anAppBehindALinkHasItsIcon() throws {
        let kept = FolderPage.icons
        defer { FolderPage.icons = kept }
        let folder = try scratch(), elsewhere = try scratch()
        defer { for made in [folder, elsewhere] { try? FileManager.default.removeItem(at: made) } }
        let app = elsewhere.appendingPathComponent("Notes.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents", isDirectory: true), withIntermediateDirectories: true)
        try Data().write(to: app.appendingPathComponent("Contents/Info.plist"))
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Notes.app"), withDestinationURL: app)
        let entry = try #require(FolderPage.entries(of: folder, hidden: false)?.first)
        #expect(entry.isApp && !entry.isFolder)
        let request = IconRequest(URL(string: "\(FilePage.scheme)://\(FolderPage.iconHost)?app=\(entry.url.absoluteString)")!, page: FolderPage.address(for: folder))
        FolderPage.serveIcon(request)
        #expect(!request.failed && !request.data.isEmpty)
    }

    @Test func anIconCacheForgetsTheLeastRecentlyServedAndAnAppsOldIcon() throws {
        var cache = FolderPage.IconCache(limit: 2)
        cache.keep(Data([1]), for: "public.plain-text")
        cache.keep(Data([2]), for: "public.png")
        #expect(cache.icon(for: "public.plain-text") == Data([1]))
        cache.keep(Data([3]), for: "public.data")
        #expect(cache.icon(for: "public.png") == nil)
        #expect(cache.icon(for: "public.plain-text") == Data([1]))
        #expect(cache.icon(for: "public.data") == Data([3]))

        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("Notes.app", isDirectory: true)
        let plist = app.appendingPathComponent("Contents/Info.plist")
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: plist)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: plist.path)
        let before = FolderPage.appIconKey(app)
        cache.keep(Data([4]), for: before)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2_000_000)], ofItemAtPath: plist.path)
        let updated = FolderPage.appIconKey(app)
        #expect(updated != before)
        #expect(cache.icon(for: updated) == nil)
    }

    @Test func aFolderPageSendsItsTabOnlyToItselfOrItsFiles() {
        let folder = URL(fileURLWithPath: "/tmp/notes", isDirectory: true)
        let page = FolderPage.address(for: folder)
        #expect(FolderPage.source(of: page) == folder)
        #expect(FolderPage.source(of: FolderPage.address(for: URL(fileURLWithPath: "/tmp/notes"))) == folder)
        #expect(FolderPage.source(of: URL(string: "zigzag://folder?url=https://example.com/")!) == nil)
        let sorted = FolderPage.address(for: folder, .init(sort: .date, descending: true, hidden: true))
        #expect(FolderPage.choice(of: sorted) == .init(sort: .date, descending: true, hidden: true))
        #expect(FilePages.mayLink(fromHost: FolderPage.host, current: page, to: sorted))
        #expect(FilePages.mayLink(fromHost: FolderPage.host, current: page, to: QuickLookPage.address(for: folder.appendingPathComponent("a.zip"))))
        #expect(!FilePages.mayLink(fromHost: FolderPage.host, current: page, to: QuickLookPage.address(for: URL(fileURLWithPath: "/etc/a.zip"))))
        #expect(!FilePages.mayLink(fromHost: FolderPage.host, current: page, to: FolderPage.address(for: URL(fileURLWithPath: "/etc"))))
        #expect(!FilePages.mayLink(fromHost: FolderPage.host, current: page, to: URL(string: "zigzag://settings")!))
        // Its folders and the one it's in; a file in it, never one elsewhere.
        #expect(FilePages.mayLink(fromHost: FolderPage.host, current: page, to: FolderPage.address(for: URL(fileURLWithPath: "/tmp/notes/sub"))))
        #expect(FilePages.mayLink(fromHost: FolderPage.host, current: page, to: FolderPage.address(for: URL(fileURLWithPath: "/tmp"))))
        let opening = FolderPage.address(for: folder, opening: URL(fileURLWithPath: "/tmp/notes/a.txt"))
        #expect(FolderPage.opening(opening) == URL(fileURLWithPath: "/tmp/notes/a.txt"))
        #expect(FilePages.mayLink(fromHost: FolderPage.host, current: page, to: opening))
        let escaping = FolderPage.address(for: folder, opening: URL(fileURLWithPath: "/etc/hosts"))
        #expect(FolderPage.opening(escaping) == nil)
        #expect(!FilePages.mayLink(fromHost: FolderPage.host, current: page, to: escaping))
        #expect(FolderPage.opening(FolderPage.address(for: folder, opening: URL(fileURLWithPath: "/tmp/notes/sub/deeper.txt"))) == nil)
        // What ⌘-click opens in a tab: a file, another folder, a Quick Look page; never the list in another order.
        #expect(FolderPage.opensApart(opening, from: page) == URL(fileURLWithPath: "/tmp/notes/a.txt"))
        for link in [FolderPage.address(for: URL(fileURLWithPath: "/tmp/notes/sub")), FolderPage.address(for: URL(fileURLWithPath: "/tmp")),
                     QuickLookPage.address(for: folder.appendingPathComponent("a.zip"))] {
            #expect(FolderPage.opensApart(link, from: page) == link)
        }
        #expect(FolderPage.opensApart(sorted, from: page) == nil)
        #expect(FolderPage.opensApart(opening, from: HistoryPage.url) == nil)
        #expect(FilePages.mayLink(fromHost: "history", current: HistoryPage.url, to: URL(string: "zigzag://settings")!))
        #expect(AddressView.name(of: page) == "notes")
        #expect(Tab.route(forPageLink: URL(fileURLWithPath: "/tmp/notes/a.txt"), from: page) == .load)
    }

    // MARK: Pictures

    /// With TEST_RUNNER_ZIGZAG_FILE_VIEWER_SHOTS set to a folder: the viewers in windows of their own, their numbers
    /// in windows.txt, held until a file named done appears, so they can be pictured from outside.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZIGZAG_FILE_VIEWER_SHOTS"] != nil))
    func viewersForPictures() async throws {
        let shots = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ZIGZAG_FILE_VIEWER_SHOTS"]!)
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        let capture = StayBehind.showsWindows && ProcessInfo.processInfo.environment["ZZ_TEST_DISPLAY"] == "1"
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let docs = folder.appendingPathComponent("Course Notes", isDirectory: true)
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("Week 1", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("Week 2", isDirectory: true), withIntermediateDirectories: true)
        try wordDocument().write(to: docs.appendingPathComponent("Syllabus.docx"))
        try spreadsheet(in: folder).write(to: docs.appendingPathComponent("Grades.xlsx"))
        try Data("# Reading list\n".utf8).write(to: docs.appendingPathComponent("Reading list.md"))
        try Data(repeating: 65, count: 48_000).write(to: docs.appendingPathComponent("Lecture 3.txt"))
        try MarkdownPageTests.pngData.write(to: docs.appendingPathComponent("Diagram.png"))
        try Data("x".utf8).write(to: docs.appendingPathComponent(".DS_Store"))

        var windows: [NSWindow] = []
        var tabs: [Tab] = []
        defer {
            windows.forEach { $0.close() }
            tabs.forEach { $0.close() }
        }
        func show(_ view: NSView, _ size: NSSize, dark: Bool) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80 + windows.count * 30, y: 80), size: size),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            view.frame = NSRect(origin: .zero, size: size)
            view.autoresizingMask = [.width, .height]
            window.contentView = NSView(frame: NSRect(origin: .zero, size: size))
            window.contentView?.addSubview(view)
            window.orderFrontRegardless()
            if capture { StayBehind.reveal(window) }
            windows.append(window)
            return window
        }
        for (file, size, dark) in [(docs.appendingPathComponent("Syllabus.docx"), NSSize(width: 900, height: 640), false),
                                   (docs.appendingPathComponent("Grades.xlsx"), NSSize(width: 520, height: 640), true)] {
            let tab = Tab(url: nil, spaceID: UUID())
            tabs.append(tab)
            tab.load(file)
            let viewer = try await previewing(in: tab)
            _ = show(viewer, size, dark: dark)
        }
        for (size, dark) in [(NSSize(width: 900, height: 560), false), (NSSize(width: 900, height: 560), true), (NSSize(width: 460, height: 560), false)] {
            let tab = Tab(url: nil, spaceID: UUID())
            tabs.append(tab)
            let page = tab.ensureWebView()
            _ = show(page, size, dark: dark)
            tab.load(docs)
            _ = try await listing(in: tab, folder: docs)
        }
        try await Task.sleep(for: .seconds(2))
        if capture {
            for (index, window) in windows.enumerated() {
                let image = try SidebarIconsShots.picture(of: [window], options: .boundsIgnoreFraming)
                let data = try #require(image.representation(using: .png, properties: [:]))
                try data.write(to: shots.appendingPathComponent("viewer-\(index).png"))
            }
            return
        }
        try windows.map { String($0.windowNumber) }.joined(separator: "\n").write(to: shots.appendingPathComponent("windows.txt"), atomically: true, encoding: .utf8)
        let done = shots.appendingPathComponent("done")
        for _ in 0..<1200 where !FileManager.default.fileExists(atPath: done.path) { try await Task.sleep(for: .milliseconds(100)) }
    }

    // MARK: Text and code

    @Test func codeShowsAsNumberedLinesWithLightColors() {
        let swift = lines("""
        // A comment
        let name = "Zig\\"zag" /* one
        two */ return 42
        """, Languages.swift)
        #expect(swift.hasPrefix(#"<span class="l"><span class="c">// A comment</span>"#))
        #expect(swift.contains(#"<span class="k">let</span> name = <span class="s">&quot;Zig\&quot;zag&quot;</span>"#))
        // A comment over two lines is closed at the first line's end and opened again on the next.
        #expect(swift.contains(#"<span class="c">/* one</span>"# + "\n</span><span class=\"l\"><span class=\"c\">two */</span> <span class=\"k\">return</span> <span class=\"n\">42</span></span>"))
        #expect(swift.components(separatedBy: #"<span class="l">"#).count == 4)
        var numbered: [UInt8] = []
        #expect(CodeHTML.lines(String(repeating: "\n", count: 11), language: nil, into: &numbered) == 11)
        #expect(String(decoding: numbered, as: UTF8.self).hasSuffix(#"<span class="l" data-n="10">"# + "\n</span>" + #"<span class="l" data-n="11">"# + "\n</span>"))

        let python = lines("def f():\n    '''doc\n    string'''\n    return 0x1F  # done\n", Languages.python)
        #expect(python.contains(#"<span class="k">def</span> f():"#))
        #expect(python.contains(#"<span class="s">    string&#39;&#39;&#39;</span>"#))
        #expect(python.contains(#"<span class="n">0x1F</span>  <span class="c"># done</span>"#))
        // A last line end makes no empty line after it.
        #expect(python.components(separatedBy: #"<span class="l">"#).count == 5)

        let diff = lines("--- a/x\n+++ b/x\n@@ -1 +1 @@\n-old\r\n+new", Languages.diff)
        #expect(diff.contains(#"<span class="d">-old</span>"#))
        #expect(diff.contains(#"<span class="i">+new</span></span>"#))
        #expect(diff.contains(#"<span class="c">+++ b/x</span>"#))

        // Words with other letters in them, and plain text, have no colors.
        #expect(lines("éif ifé", Languages.swift) == "<span class=\"l\">éif ifé</span>")
        #expect(lines("if (a) { return 1 }\n", nil) == "<span class=\"l\">if (a) { return 1 }\n</span>")
        #expect(lines("SELECT * from t", Languages.sql).contains(#"<span class="k">SELECT</span> * <span class="k">from</span>"#))
    }

    @Test func languagesComeFromTheFilesName() {
        func name(_ file: String) -> String? { CodeHTML.language(for: URL(fileURLWithPath: "/tmp/" + file))?.name }
        #expect(name("App.swift") == "swift")
        #expect(name("index.TSX") == "javascript")
        #expect(name("main.py") == "python")
        #expect(name("Makefile") == "make")
        #expect(name("Dockerfile") == "dockerfile")
        #expect(name(".zshrc") == "shell")
        #expect(name("fix.patch") == "diff")
        #expect(name("notes.txt") == nil)
        #expect(name("LICENSE") == nil)
        for file in ["notes.txt", "server.log", "LICENSE", "App.swift", "Makefile", ".gitignore", "config.yaml"] {
            #expect(FilePage.kind(ofName: URL(fileURLWithPath: "/tmp/" + file)) == .text, "\(file)")
        }
        #expect(FilePage.kind(ofName: URL(fileURLWithPath: "/tmp/data.json")) == .json)
        #expect(FilePage.kind(ofName: URL(fileURLWithPath: "/tmp/events.ndjson")) == .json)
        #expect(FilePage.kind(ofName: URL(fileURLWithPath: "/tmp/table.TSV")) == .csv)
        #expect(FilePage.kind(ofName: URL(fileURLWithPath: "/tmp/README.md")) == .markdown)
        for file in ["page.html", "image.png", "doc.pdf", "feed.xml", "picture.svg", "archive", "app.dmg"] {
            #expect(FilePage.kind(ofName: URL(fileURLWithPath: "/tmp/" + file)) == nil, "\(file)")
        }
    }

    // MARK: Escaping and scripts

    @Test func nothingInAFileBecomesMarkupOrRuns() throws {
        let attack = #"</span></div><script>alert(1)</script><img src=x onerror=alert(1)>"' &amp;"#
        let text = page("let a = \"\(attack)\" // \(attack)\n/* \(attack) */\n\(attack)", .text, name: "a.swift")
        let json = page(#"{"\#(attack.replacingOccurrences(of: "\"", with: "\\\""))": ["\#(attack.replacingOccurrences(of: "\"", with: "\\\""))", "javascript:alert(1)", "https://example.com/\"><script>"]}"#,
                        .json, name: "a.json")
        let csv = page("\"\(attack.replacingOccurrences(of: "\"", with: "\"\""))\",b\n<script>alert(1)</script>,\"x\"\"<b>\"\"\"\n", .csv, name: "a.csv")
        let broken = page("{\"a\": <script>alert(1)</script>", .json, name: "b.json")
        for (name, html) in [("text", text), ("json", json), ("csv", csv), ("broken", broken)] {
            for unsafe in ["<script", "<img", "onerror=alert(1)>", "href=\"javascript", "</div><script"] {
                #expect(!html.contains(unsafe), "\(name): \(unsafe)")
            }
            #expect(html.contains(#"<meta http-equiv="Content-Security-Policy" content="default-src 'none';"#), "\(name)")
            #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"), "\(name)")
        }
        // A string that's a web address is a link; anything else, or one with a quote in it, isn't.
        #expect(!json.contains(#"href="https://example.com/"#))
        let links = page(#"["https://example.com/a?b=1&c=2", "http://x.org", "ftp://x.org/f", "https://"]"#, .json, name: "l.json")
        #expect(links.contains(#"<a class="s" href="https://example.com/a?b=1&amp;c=2">&quot;https://example.com/a?b=1&amp;c=2&quot;</a>"#))
        #expect(links.contains(#"href="http://x.org""#))
        #expect(!links.contains(#"href="ftp:"#))
        #expect(try JSONHTML.render(#"["https://example.com/a?b=1&c=2", "http://x.org", "ftp://x.org/f", "https://"]"#).components(separatedBy: "<a ").count == 3)
        #expect(csv.contains(#"<td>x&quot;&lt;b&gt;&quot;</td>"#))
    }

    @Test func viewerPagesLinkOnlyWithinThemselves() {
        let source = URL(string: "https://example.com/src/app.js")!
        let page = FilePage.address(for: source, kind: .text)
        #expect(page.host() == "text")
        #expect(FilePage.kind(of: page) == .text)
        #expect(FilePage.source(of: page) == source)
        let noWrap = URL(string: page.absoluteString + "#" + FilePage.noWrapAnchor)!
        let raw = URL(string: page.absoluteString + "#" + FilePage.sourceAnchor)!
        #expect(FilePage.source(of: noWrap) == source)
        #expect(FilePage.source(of: raw) == source)
        #expect(FilePage.mayLink(fromHost: "text", current: page, to: noWrap))
        #expect(FilePage.mayLink(fromHost: "json", current: FilePage.address(for: source, kind: .json), to: FilePage.address(for: source, kind: .json)))
        #expect(!FilePage.mayLink(fromHost: "text", current: page, to: FilePage.address(for: source, kind: .markdown)))
        #expect(!FilePage.mayLink(fromHost: "csv", current: FilePage.address(for: source, kind: .csv), to: URL(string: "zigzag://settings")!))
        #expect(!FilePage.mayLink(fromHost: "text", current: page, to: FilePage.address(for: URL(string: "https://example.com/other.js")!, kind: .text)))
        #expect(FilePage.source(of: URL(string: "zigzag://json?url=javascript:alert(1)")!) == nil)
        #expect(AddressView.name(of: page) == "example.com")
        #expect(AddressView.name(of: FilePage.address(for: fileBase, kind: .text)) == "main.swift")
    }

    // MARK: JSON

    @Test func jsonShowsAsATreeThatFolds() throws {
        let tree = try JSONHTML.render(#"{"b": 1.50, "a": [true, null, -2e3], "empty": {}, "list": [], "s": "é\n"}"#)
        // Keys in the file's order, numbers and strings as written.
        #expect(tree.hasPrefix(#"<details class="om"#) == false)
        #expect(tree.hasPrefix(#"<details class="o " open><summary>{</summary><div class="c">"#))
        #expect(tree.contains(#"<div class="e"><span class="key">&quot;b&quot;</span>: <span class="n">1.50</span>,</div>"#))
        #expect(tree.contains(#"<details class="am" open><summary><span class="key">&quot;a&quot;</span>: [</summary>"#))
        #expect(tree.contains(#"<span class="k">null</span>,</div>"#))
        #expect(tree.contains(#"<span class="n">-2e3</span></div>"#))
        #expect(tree.contains(#"</div>],</details>"#))
        #expect(tree.contains(#"<span class="key">&quot;empty&quot;</span>: <span class="p">{}</span>,"#))
        #expect(tree.contains(#"<span class="s">&quot;é\n&quot;</span></div>"#))
        #expect(tree.hasSuffix("</div>}</details>\n"))
        // Deeper than asked, folded.
        let folded = try JSONHTML.render(#"{"a": {"b": {"c": 1}}}"#, openDepth: 1)
        #expect(folded.hasPrefix(#"<details class="o " open>"#))
        #expect(folded.contains(#"<details class="o "><summary><span class="key">&quot;a&quot;</span>"#))
        // JSON Lines: one value after another.
        #expect(try JSONHTML.render("{\"a\": 1}\n{\"a\": 2}\n").components(separatedBy: "<details").count == 3)
        // Nested past any stack.
        let deep = String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000)
        #expect(try JSONHTML.render(deep).components(separatedBy: "<details").count == 100_000)
    }

    @Test func jsonThatIsntValidSaysWhereAndShowsAsText() {
        func line(_ text: String) -> Int? {
            do { _ = try JSONHTML.render(text); return nil } catch { return error.line }
        }
        #expect(line("{\n  \"a\": 1,\n  \"b\": \n}") == 4)
        #expect(line("[1, 2,]") == 1)
        #expect(line("{\"a\" 1}") == 1)
        #expect(line("[01]") == 1)
        #expect(line("[1 2]") == 1)
        #expect(line("\"tab\tinside\"") == 1)
        #expect(line("[truex]") == 1)
        #expect(line("") == 1)
        #expect(line("{\"a\": [1, {\"b\": 2}]}") == nil)
        let html = page("{\n\"a\": nope\n}", .json, name: "bad.json")
        #expect(html.contains(#"<p class="note">Line 2 isn’t valid JSON, so the file shows as text.</p>"#))
        #expect(html.contains(#"<div class="lines""#))
    }

    // MARK: CSV

    @Test func csvFieldsAreReadAsSpreadsheetsWriteThem() {
        let rows = CSVHTML.rows("name,notes,price\r\n\"Smith, J\",\"said \"\"hi\"\"\nthen left\",9.50\nlast,,\n", separator: 0x2C).rows
        #expect(rows == [["name", "notes", "price"], ["Smith, J", "said \"hi\"\nthen left", "9.50"], ["last", "", ""]])
        #expect(CSVHTML.separator(for: "a;b;c\n1;2;3", tabs: false) == 0x3B)
        #expect(CSVHTML.separator(for: "\"a,b\";c;d\n", tabs: false) == 0x3B)
        #expect(CSVHTML.separator(for: "a\tb\n", tabs: false) == 0x09)
        #expect(CSVHTML.separator(for: "a,b;c\n", tabs: true) == 0x09)
        #expect(CSVHTML.separator(for: "one column\n", tabs: false) == 0x2C)

        let table = CSVHTML.render("city,people\nOslo,709000\n\"Zürich\",\"1,234\"\nshort\n", tabs: false)
        #expect(table.rows == 3 && table.shown == 3)
        #expect(table.table.contains(#"<thead><tr><th class="r"></th><th>city</th><th class="n">people</th></tr></thead>"#))
        #expect(table.table.contains(#"<tr><td class="r">1</td><td>Oslo</td><td class="n">709000</td></tr>"#))
        #expect(table.table.contains(#"<td>Zürich</td><td class="n">1,234</td>"#))
        // A short row is filled out to the header's width.
        #expect(table.table.contains(#"<tr><td class="r">3</td><td>short</td><td></td></tr>"#))
        // A heading goes right only over nothing but numbers.
        #expect(CSVHTML.render("size,note\n12,\nlarge,\n", tabs: false).table.contains("<th>size</th><th>note</th>"))
        for figure in ["12", "-3.5", "1,234.50", "40%", "$9.99", "+1"] { #expect(CSVHTML.isNumber(figure), "\(figure)") }
        for word in ["2024-01-02", "v2", "", "-", "%", "1-2"] { #expect(!CSVHTML.isNumber(word), "\(word)") }
    }

    @Test func aLongCSVShowsItsFirstRowsAndRawHasThemAll() {
        let text = "n\n" + (1...12).map(String.init).joined(separator: "\n")
        let table = CSVHTML.render(text, tabs: false, maxRows: 10)
        #expect(table.rows == 12 && table.shown == 10)
        #expect(table.table.contains(#"<td class="r">10</td>"#) && !table.table.contains(#"<td class="r">11</td>"#))
        var long = "n\n"
        for i in 0..<(CSVHTML.maxRows + 5) { long += "\(i)\n" }
        let html = page(long, .csv, name: "long.csv")
        #expect(["The first 10000 of 10005 rows.", "The first 10,000 of 10,005 rows."].contains { html.contains($0 + " Raw shows them all.") })
        #expect(html.contains("\n10004\n</pre>"))
    }

    /// One very wide row doesn't make every other row as wide: the table stops at `maxColumns` and the page says so.
    @Test func aWideCSVShowsItsFirstColumnsAndRawHasThemAll() {
        let wide = String(repeating: ",", count: 100_000) + "\n" + String(repeating: "a\n", count: 1_000)
        let table = CSVHTML.render(wide, tabs: false)
        #expect(table.shown == 1_000 && table.columns == 100_001 && table.shownColumns == CSVHTML.maxColumns)
        #expect(table.table.components(separatedBy: "<th>").count - 1 == CSVHTML.maxColumns)
        #expect(table.table.utf8.count < 12_000_000)
        let html = page(wide, .csv, name: "wide.csv")
        #expect(html.components(separatedBy: #"<p class="note">"#).count - 1 == 1)
        // A table within the limit has every column and no note.
        let narrow = CSVHTML.render("a,b,c\n1,2,3\n", tabs: false)
        #expect(narrow.columns == 3 && narrow.shownColumns == 3)
        #expect(!page("a,b,c\n1,2,3\n", .csv, name: "narrow.csv").contains(#"<p class="note">"#))
    }



    /// A site's service worker answers with its page as plain text, as it may waking from sleep (#748): the site itself
    /// sends HTML, so the tab shows the page, never its HTML in the text viewer; a tab kept at the viewer's address too.
    @Test func aPageAServiceWorkerSendsAsTextShowsAsAPage() async throws {
        let html = "<!doctype html><html lang=\"en\"><head><title>Teams</title></head><body>signed in</body></html>"
        // The worker's first answer is the page as text, a Response made from a string; then it fetches as usual.
        let worker = """
        self.addEventListener('install', () => self.skipWaiting());
        self.addEventListener('activate', (e) => e.waitUntil(clients.claim()));
        self.addEventListener('fetch', (e) => {
          if (e.request.mode !== 'navigate' || new URL(e.request.url).pathname !== '/app') return;
          e.respondWith(caches.open('748').then((c) => c.match('/answered').then((m) => m ? fetch(e.request)
            : c.put('/answered', new Response('1')).then(() => new Response(\(String(reflecting: html)))))));
        });
        """
        // Later the site sends a real text file at the page's address.
        let sendsText = OSAllocatedUnfairLock(initialState: false)
        let server = try LocalPageServer { _, path in
            switch path {
            case "/app" where sendsText.withLock({ $0 }): return .init(headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data("notes".utf8))
            case "/": return .html("<script>navigator.serviceWorker.register('/sw.js').then(() => navigator.serviceWorker.ready).then(() => { document.title = 'ready' })</script>")
            case "/sw.js": return .init(headers: ["Content-Type": "text/javascript"], body: Data(worker.utf8))
            case "/app", "/kept": return .init(headers: ["Content-Type": "text/html; charset=utf-8"], body: Data(html.utf8))
            default: return .init(status: "404 Not Found", body: Data())
            }
        }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        let page = tab.ensureWebView()
        tab.load(site)
        for _ in 0..<200 where page.title != "ready" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "ready")

        let app = site.appendingPathComponent("app")
        tab.load(app)
        for _ in 0..<200 where page.isLoading || page.title != "Teams" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "Teams")
        #expect(page.url == app)
        #expect(FilePage.kind(of: tab.url) == nil)

        // A tab that comes back at the viewer's address, restored or woken: the page.
        let kept = site.appendingPathComponent("kept")
        tab.load(FilePage.address(for: kept, kind: .text))
        // WebKit can publish the restored title after the URL and loading state.
        for _ in 0..<200 where page.isLoading || page.url != kept || page.title != "Teams" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.url == kept)
        #expect(page.title == "Teams")

        // Typed again once it's a real text file there, it opens in the viewer.
        sendsText.withLock { $0 = true }
        tab.load(app, by: .you)
        for _ in 0..<200 where page.isLoading || FilePage.kind(of: tab.url) != .text { try await Task.sleep(for: .milliseconds(50)) }
        #expect(FilePage.kind(of: tab.url) == .text)
        #expect(FilePage.source(of: tab.url)?.withoutFragment == app)

        // What the viewer's fetch tells apart: HTML is a page, a text file sent as text stays the viewer's.
        let doc = Data(html.utf8)
        #expect(FilePage.isWebPage(type: "text/html", data: doc, at: app))
        #expect(FilePage.isWebPage(type: nil, data: Data("\u{FEFF}\n  <HTML>".utf8), at: app))
        #expect(FilePage.isWebPage(type: "application/octet-stream", data: doc, at: app))
        #expect(!FilePage.isWebPage(type: "text/plain", data: doc, at: site.appendingPathComponent("index.html")))
        #expect(!FilePage.isWebPage(type: nil, data: Data("<htmlish> notes".utf8), at: app))
        #expect(!FilePage.isWebPage(type: "application/json", data: Data("{}".utf8), at: app))
    }

    // MARK: Which responses

    @Test func whichResponsesOpenInAViewer() throws {
        func http(_ path: String, _ mime: String, status: Int = 200, headers: [String: String] = [:]) -> URLResponse {
            HTTPURLResponse(url: URL(string: "https://example.com" + path)!, statusCode: status, httpVersion: "HTTP/1.1",
                            headerFields: ["Content-Type": mime].merging(headers) { $1 })!
        }
        func kind(_ response: URLResponse, isGet: Bool = true) -> FilePage.Kind? { FilePage.kind(for: response, isGet: isGet) }
        #expect(kind(http("/robots.txt", "text/plain; charset=utf-8")) == .text)
        #expect(kind(http("/raw/main/App.swift", "text/plain")) == .text)
        #expect(kind(http("/app.js", "text/javascript")) == .text)
        #expect(kind(http("/style.css", "text/css")) == .text)
        #expect(kind(http("/script.py", "text/x-python")) == .text)
        #expect(kind(http("/api/items", "application/json")) == .json)
        #expect(kind(http("/data.json", "text/plain")) == .json)
        #expect(kind(http("/map", "application/geo+json")) == .json)
        #expect(kind(http("/export", "text/csv")) == .csv)
        #expect(kind(http("/sheet.tsv", "text/plain")) == .csv)
        #expect(kind(http("/README.md", "text/plain")) == .markdown)
        for mime in ["text/html", "application/xml", "text/xml", "image/svg+xml", "application/pdf", "application/octet-stream", "text/x-component"] {
            #expect(kind(http("/file.txt", mime)) == nil, "\(mime)")
        }
        // Downloads stay downloads, and only a whole, successful, fetched-again-safe reply is shown.
        #expect(kind(http("/export.csv", "text/csv", headers: ["Content-Disposition": "attachment; filename=export.csv"])) == nil)
        #expect(kind(http("/data.json", "application/json", headers: ["Content-Disposition": "Attachment"])) == nil)
        #expect(kind(http("/data.json", "application/json", status: 404)) == nil)
        #expect(kind(http("/data.json", "application/json"), isGet: false) == nil)
        #expect(kind(http("/data.json", "application/json", headers: ["Content-Length": String(FilePage.maxBytes + 1)])) == nil)

        // On this Mac: by name, if it reads as text.
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        func file(_ name: String, _ data: Data) throws -> URLResponse {
            let url = folder.appendingPathComponent(name)
            try data.write(to: url)
            return URLResponse(url: url, mimeType: nil, expectedContentLength: data.count, textEncodingName: nil)
        }
        #expect(kind(try file("App.swift", Data("let a = 1".utf8))) == .text)
        #expect(kind(try file("Makefile", Data("all:\n\tmake".utf8))) == .text)
        #expect(kind(try file("data.json", Data("{}".utf8))) == .json)
        #expect(kind(try file("table.csv", Data("a,b".utf8))) == .csv)
        #expect(kind(try file("utf16.txt", Data([0xFF, 0xFE, 0x68, 0x00, 0x69, 0x00]))) == .text)
        // A video named .ts, a binary log: as without the viewer.
        #expect(kind(try file("clip.ts", Data([0x47, 0x40, 0x00, 0x10, 0x00, 0x00]))) == nil)
        #expect(kind(try file("dump.log", Data([0x01, 0x00, 0x02]))) == nil)
        #expect(FilePage.text(of: Data([0xFF, 0xFE, 0x68, 0x00, 0x69, 0x00])) == "hi")
        // Sent as plain text under a name the viewer doesn't know: as text. HTML and XML: as without the viewer.
        func typed(_ name: String, _ mime: String) throws -> URLResponse {
            let url = folder.appendingPathComponent(name)
            try Data("a".utf8).write(to: url)
            return URLResponse(url: url, mimeType: mime, expectedContentLength: 1, textEncodingName: nil)
        }
        #expect(kind(try typed("notes.strange", "text/plain")) == .text)
        #expect(kind(try typed("notes.strange", "application/octet-stream")) == nil)
        #expect(kind(try typed("page.html", "text/html")) == nil)
        #expect(kind(try typed("feed.xml", "text/xml")) == nil)
    }

    // MARK: Encoding

    private let wide = "简体中文 → 繁體中文, 日本語"

    @Test func theEncodingIsTheMarkElseUTF8ElseLatin1() {
        let markdown = "# \(wide)"
        #expect(FilePage.text(of: Data(markdown.utf8)) == markdown)
        #expect(FilePage.text(of: Data([0xEF, 0xBB, 0xBF]) + Data(markdown.utf8)) == markdown)
        #expect(FilePage.text(of: Data([0xFF, 0xFE]) + markdown.data(using: .utf16LittleEndian)!) == markdown)
        #expect(FilePage.text(of: Data([0xFE, 0xFF]) + markdown.data(using: .utf16BigEndian)!) == markdown)
        #expect(FilePage.text(of: "# Café".data(using: .isoLatin1)!) == "# Café")
    }

    /// A web reply that names its charset (gbk, Shift_JIS) is read in it, as WebKit would.
    @Test func aWebTextFileIsReadInTheCharsetItNames() async throws {
        let notes = "中文笔记：第一周", log = "日本語のログ"
        let gbk = try #require(FilePage.encoding(named: "gbk")), sjis = try #require(FilePage.encoding(named: "Shift_JIS"))
        let gbkBytes = try #require(notes.data(using: gbk)), sjisBytes = try #require(log.data(using: sjis))
        #expect(FilePage.text(of: gbkBytes, encoding: "gbk") == notes)
        #expect(FilePage.text(of: sjisBytes, encoding: "Shift_JIS") == log)
        #expect(FilePage.text(of: Data(notes.utf8), encoding: "utf-8") == notes)
        #expect(FilePage.text(of: Data(notes.utf8), encoding: "no-such-charset") == notes)
        let server = try LocalPageServer { _, path in
            path == "/notes.txt" ? .init(headers: ["Content-Type": "text/plain; charset=gbk"], body: gbkBytes) : .init(status: "404 Not Found", body: Data())
        }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(site.appendingPathComponent("notes.txt"))
        _ = try await shown(in: tab, kind: .text, title: "notes.txt")
        #expect(try await body(of: tab, contains: notes))
    }

    @Test func localTextFilesShowAsUTF8ByTheirMarkOrAsLatin1() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files: [(String, Data, String)] = [
            ("README.md", Data("# \(wide)\n".utf8), wide),
            ("notes.txt", Data("\(wide)\n".utf8), wide),
            ("wide.txt", Data([0xFF, 0xFE]) + wide.data(using: .utf16LittleEndian)!, wide),
            ("old.txt", "Café crème, déjà vu".data(using: .isoLatin1)!, "Café crème, déjà vu"),
        ]
        for (name, data, text) in files {
            let file = folder.appendingPathComponent(name)
            try data.write(to: file)
            let tab = Tab(url: nil, spaceID: UUID())
            defer { tab.close() }
            tab.load(file)
            #expect(try await body(of: tab, contains: text), "\(name)")
            #expect(tab.shownURL == file, "\(name)")
        }
    }

    @Test func aReloadShowsTheTextFileAsItIsNow() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("log.txt")
        try Data("first → 一".utf8).write(to: file)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(file)
        #expect(try await body(of: tab, contains: "first → 一"))
        try Data("second → 二".utf8).write(to: file)
        tab.reload()
        #expect(try await body(of: tab, contains: "second → 二"))
        #expect(tab.shownURL == file)
        #expect(tab.webView?.canGoBack == false)
    }

    @Test func backAndForwardShowTextFilesAsUTF8Again() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("first.txt"), second = folder.appendingPathComponent("second.log")
        try Data("一 → first".utf8).write(to: first)
        try Data("二 → second".utf8).write(to: second)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(first)
        #expect(try await body(of: tab, contains: "一 → first"))
        tab.load(second)
        #expect(try await body(of: tab, contains: "二 → second"))
        tab.goBack()
        #expect(try await body(of: tab, contains: "一 → first"))
        #expect(tab.shownURL == first)
        tab.goForward()
        #expect(try await body(of: tab, contains: "二 → second"))
        #expect(tab.shownURL == second)
    }

    /// The viewer's own fetch turned away (a sign-in it can't send): the file opens as it would without the viewer,
    /// never an error page.
    @Test func aFileTheViewerCantGetOpensWithoutIt() async throws {
        nonisolated final class Count: @unchecked Sendable { var notes = 0 }
        let count = Count()
        let server = try LocalPageServer { _, path in
            guard path == "/notes.txt" else { return .init(status: "404 Not Found", body: Data()) }
            count.notes += 1
            // WebKit's request gets the file; the viewer's own fetch is turned away.
            if count.notes == 2 { return .init(status: "403 Forbidden", body: Data()) }
            return .init(headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data("notes \(wide)".utf8))
        }
        let site = try await server.start()
        defer { server.stop() }
        let notes = site.appendingPathComponent("notes.txt")
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(notes)
        #expect(try await body(of: tab, contains: "notes \(wide)"))
        #expect(tab.webView?.url == notes)
        #expect(FilePage.kind(of: tab.webView?.url) == nil)
    }

    // MARK: In a tab

    @Test func aCodeFileOpensWithNumbersWrapAndRaw() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("main.swift")
        let long = String(repeating: "word ", count: 120)
        let text = "import Foundation\n\n// \(long)\nlet greeting = \"<script>document.title = 'ran'</script>\"\nprint(greeting)\n"
        try text.write(to: file, atomically: true, encoding: .utf8)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(file)
        let page = try await shown(in: tab, kind: .text, title: "main.swift")
        #expect(tab.shownURL == file)
        #expect(try await ask(page, "document.scripts.length") as? Int == 0)
        #expect(try await ask(page, "document.querySelectorAll('.lines .l').length") as? Int == 5)
        #expect(try await ask(page, "document.querySelector('.lines .k').textContent") as? String == "import")
        // What you select and copy is the file's text: no line numbers, no doubled line ends.
        #expect(try await ask(page, "document.querySelector('.lines').innerText") as? String == text)
        let wrapping = "getComputedStyle(document.querySelectorAll('.lines .l')[2]).whiteSpace"
        let visible = "[getComputedStyle(document.querySelector('article')).display, getComputedStyle(document.querySelector('pre.source')).display]"
        #expect(try await ask(page, wrapping) as? String == "pre-wrap")
        // Wrap off: lines run on. Kept through a reload, and Back turns it on again.
        _ = try await ask(page, "document.querySelector('.wrap .on').click()")
        for _ in 0..<40 where tab.url?.fragment != FilePage.noWrapAnchor { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await ask(page, wrapping) as? String == "pre")
        #expect(try await ask(page, "getComputedStyle(document.querySelector('.wrap .off')).display") as? String == "block")
        tab.reload()
        try await Task.sleep(for: .milliseconds(300))
        for _ in 0..<100 where page.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await ask(page, wrapping) as? String == "pre")
        // Raw: the file as it is.
        _ = try await ask(page, "document.querySelector('.view .code').click()")
        for _ in 0..<40 where tab.url?.fragment != FilePage.sourceAnchor { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await ask(page, visible) as? [String] == ["none", "block"])
        #expect(try await ask(page, "document.querySelector('pre.source').textContent") as? String == text)
        tab.goBack()
        for _ in 0..<40 where tab.url?.fragment != FilePage.noWrapAnchor { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await ask(page, visible) as? [String] == ["block", "none"])
        #expect(try await ask(page, wrapping) as? String == "pre")
        tab.goBack()
        for _ in 0..<40 where tab.url?.fragment != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await ask(page, wrapping) as? String == "pre-wrap")
        #expect(page.title == "main.swift")
    }

    @Test func wrapStaysAsYouLeftItThroughRawAndPreview() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("server.log")
        try Data((String(repeating: "word ", count: 120) + "\n").utf8).write(to: file)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(file)
        let page = try await shown(in: tab, kind: .text, title: "server.log")
        let header = try #require(tab.fileHeader)
        let wrapping = "getComputedStyle(document.querySelector('.lines .l')).whiteSpace"
        func goes(to fragment: String) async throws {
            for _ in 0..<100 where (tab.url?.fragment ?? "") != fragment { try await Task.sleep(for: .milliseconds(50)) }
            #expect((tab.url?.fragment ?? "") == fragment)
            // The address is told as Back is pressed, before the page has gone there: the next step waits for the page.
            let hash = fragment.isEmpty ? "" : "#" + fragment
            for _ in 0..<100 {
                if try await ask(page, "location.hash") as? String == hash { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            Issue.record("the page didn't get to \(hash)")
        }
        // Wrap off, Raw, Preview: still off, and Back goes through each.
        header.onWrap?(false)
        try await goes(to: FilePage.noWrapAnchor)
        header.onRaw?(true)
        try await goes(to: FilePage.sourceAnchor)
        header.onRaw?(false)
        try await goes(to: FilePage.noWrapAnchor)
        #expect(header.wrapBox?.isOn == false && header.viewSwitch?.selectedIndex == 0)
        #expect(try await ask(page, wrapping) as? String == "pre")
        tab.goBack()
        try await goes(to: FilePage.sourceAnchor)
        tab.goBack()
        try await goes(to: FilePage.noWrapAnchor)
        // Wrap on: still on.
        header.onWrap?(true)
        try await goes(to: "")
        header.onRaw?(true)
        try await goes(to: FilePage.sourceAnchor)
        header.onRaw?(false)
        try await goes(to: "")
        #expect(header.wrapBox?.isOn == true)
        #expect(try await ask(page, wrapping) as? String == "pre-wrap")
    }

    @Test func jsonAndCSVFromALocalServerOpenInTheirViewers() async throws {
        let json = #"{"name": "Zigzag", "tags": ["browser", "mac"], "site": "https://zigzagbrowser.com", "n": 1.0}"#
        let server = try LocalPageServer { _, path in
            switch path {
            case "/api/app": return .init(headers: ["Content-Type": "application/json"], body: Data(json.utf8))
            case "/data/cities.csv": return .init(headers: ["Content-Type": "text/csv"], body: Data("city,people\nOslo,709000\n\"Zürich, CH\",421000\n".utf8))
            default: return .init(status: "404 Not Found", body: Data())
            }
        }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }

        let api = site.appendingPathComponent("api/app")
        tab.load(api)
        let page = try await shown(in: tab, kind: .json, title: "app")
        #expect(FilePage.source(of: tab.url) == api)
        #expect(try await ask(page, "document.scripts.length") as? Int == 0)
        #expect(try await ask(page, "document.querySelectorAll('.tree details[open]').length") as? Int == 2)
        #expect(try await ask(page, "document.querySelector('.tree a').href") as? String == "https://zigzagbrowser.com/")
        // The tree's text is the JSON: copied, it reads back as the same value, keys in order and numbers as written.
        let copied = try await ask(page, "document.querySelector('.tree').innerText") as? String ?? ""
        #expect(copied.contains("\"n\": 1.0"))
        #expect(try await ask(page, "JSON.stringify(JSON.parse(document.querySelector('.tree').innerText))") as? String
                == "{\"name\":\"Zigzag\",\"tags\":[\"browser\",\"mac\"],\"site\":\"https://zigzagbrowser.com\",\"n\":1}")
        // Folding: a closed array shows its brackets with the rest left out.
        _ = try await ask(page, "document.querySelectorAll('.tree details')[1].open = false")
        #expect(try await ask(page, "getComputedStyle(document.querySelectorAll('.tree summary')[1], '::after').content") as? String == "\"…],\"")

        let csv = site.appendingPathComponent("data/cities.csv")
        tab.load(csv)
        let table = try await shown(in: tab, kind: .csv, title: "cities.csv")
        #expect(try await ask(table, "document.querySelectorAll('.grid tbody tr').length") as? Int == 2)
        #expect(try await ask(table, "document.querySelectorAll('.grid tbody td')[4].textContent") as? String == "Zürich, CH")
        #expect(try await ask(table, "getComputedStyle(document.querySelector('.grid thead th')).position") as? String == "sticky")
        // Back goes to the JSON, still in its viewer.
        tab.goBack()
        for _ in 0..<100 where FilePage.kind(of: tab.url) != .json || table.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        #expect(FilePage.source(of: tab.url) == api)
    }

    // MARK: Big files

    @Test func bigFilesRenderQuicklyAndOffTheMainThread() async throws {
        var code = ""
        var n = 0
        while code.utf8.count < 5_000_000 {
            n += 1
            code += "func f\(n)(x: Int) -> String { // note \(n)\n    let s = \"value <\\(x)>\" /* inline */\n    return s + \"\(n)\"\n}\n\n"
        }
        var json = "["
        var csv = "id,name,score,notes\n"
        for i in 0..<60_000 {
            json += (i == 0 ? "" : ",") + #"{"id": \#(i), "name": "item \#(i)", "tags": ["a", "b"], "score": \#(Double(i) / 3), "ok": true}"#
            csv += "\(i),\"item \(i)\",\(i * 3),\"a, b and \"\"c\"\"\"\n"
        }
        json += "]"
        for (text, kind, name) in [(code, FilePage.Kind.text, "big.swift"), (json, .json, "big.json"), (csv, .csv, "big.csv")] {
            let start = Date()
            let html = page(text, kind, name: name)
            let seconds = Date().timeIntervalSince(start)
            #expect(html.count > text.count)
            #expect(seconds < 4, "\(name): \(seconds)s")
        }

        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        for (text, name) in [(code, "big.swift"), (json, "big.json"), (csv, "big.csv"), ("let a = 1\n", "small.swift")] {
            try text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        // WebKit's first page in this process (its GPU process, the fonts, the screen) is set up before the timing,
        // as it is at launch: only the big files are timed.
        let first = Tab(url: nil, spaceID: UUID())
        defer { first.close() }
        first.load(folder.appendingPathComponent("small.swift"))
        _ = try await shown(in: first, kind: .text, title: "small.swift")
        // The longest the main thread goes without a turn while each file is read and set: its own time, busy or
        // blocked, not time other processes on a busy Mac took its CPU.
        let watch = MainThreadWatch()
        let limit = 0.5
        watch.start(diagnoseAfter: limit)
        do {
            for (kind, name) in [(FilePage.Kind.text, "big.swift"), (.json, "big.json"), (.csv, "big.csv")] {
                let tab = Tab(url: nil, spaceID: UUID())
                defer { tab.close() }
                tab.load(folder.appendingPathComponent(name))
                let page = try await shown(in: tab, kind: kind, title: name, seconds: 30)
                if kind == .text { #expect(try await ask(page, "document.querySelectorAll('.lines .l').length") as? Int == n * 5) }
            }
        } catch {
            _ = await watch.stop()
            throw error
        }
        let longest = await watch.stop()
        #expect(longest < limit, "the main thread was held \(Int(longest * 1000)) ms\n\(watch.longestWaitStack)")
    }

    // MARK: Helpers

    /// The tab's page once the viewer of `kind` shows it with `title`.
    private func shown(in tab: Tab, kind: FilePage.Kind, title: String, seconds: Double = 10) async throws -> WKWebView {
        let page = tab.ensureWebView()
        for _ in 0..<Int(seconds * 20) where page.isLoading || page.title != title || FilePage.kind(of: page.url) != kind {
            try await Task.sleep(for: .milliseconds(50))
        }
        // A failed load can leave WebKit unable to answer the caller's JavaScript query.
        try #require(page.title == title)
        try #require(FilePage.kind(of: page.url) == kind)
        return page
    }

    /// The tab's Quick Look viewer once it shows its file.
    private func previewing(in tab: Tab, seconds: Double = 15) async throws -> QuickLookViewerView {
        for _ in 0..<Int(seconds * 20) where tab.quickLookViewer?.preview == nil { try await Task.sleep(for: .milliseconds(50)) }
        return try #require(tab.quickLookViewer.flatMap { $0.preview != nil ? $0 : nil })
    }

    /// The tab's page once it lists `folder`.
    private func listing(in tab: Tab, folder: URL) async throws -> WKWebView {
        let page = tab.ensureWebView()
        let wanted = FolderPage.asFolder(folder).standardizedFileURL
        for _ in 0..<200 where page.isLoading || FolderPage.source(of: page.url)?.standardizedFileURL != wanted {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(FolderPage.source(of: page.url)?.standardizedFileURL == wanted, "\(String(describing: page.url)) \(String(describing: tab.url))")
        return page
    }

    /// Whether the tab's page, once loaded, shows `text`.
    private func body(of tab: Tab, contains text: String) async throws -> Bool {
        let page = tab.ensureWebView()
        for _ in 0..<200 {
            let shown = try? await ask(page, "document.body ? document.body.innerText : ''") as? String
            if !page.isLoading, shown?.contains(text) == true { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func waitFor(_ tab: Tab, _ condition: (URL?) -> Bool) async throws {
        for _ in 0..<100 where !condition(tab.ensureWebView().url) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition(tab.ensureWebView().url))
    }

    private func names(_ page: WKWebView) async throws -> [String] {
        try await ask(page, "[...document.querySelectorAll('.row .name span')].map(s => s.textContent)") as? [String] ?? []
    }

    private func ask(_ page: WKWebView, _ script: String) async throws -> Any? {
        try await page.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient)
    }

    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FileViewers-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.resolvingSymlinksInPath()
    }

    /// A Word document, written by macOS's own converter.
    private func wordDocument(_ words: String = "Quarterly report\n\nEverything is on track.") throws -> Data {
        let text = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 14)])
        return try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
    }

    /// The smallest Excel workbook: one sheet, two cells, zipped as Excel does.
    private func spreadsheet(in folder: URL) throws -> Data {
        let files: [String: String] = [
            "[Content_Types].xml": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>"#,
            "_rels/.rels": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#,
            "xl/workbook.xml": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Budget" sheetId="1" r:id="rId1"/></sheets></workbook>"#,
            "xl/_rels/workbook.xml.rels": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>"#,
            "xl/worksheets/sheet1.xml": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Rent</t></is></c><c r="B1"><v>1200</v></c></row></sheetData></worksheet>"#,
        ]
        return try Self.zipped(files, in: folder)
    }

    /// The smallest PowerPoint deck: one slide with a title, zipped as PowerPoint does.
    static func presentation(in folder: URL, title: String = "Quarterly plan") throws -> Data {
        let ns = #"xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main""#
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
        func rels(_ items: [(String, String)]) -> String {
            head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
                + items.enumerated().map { #"<Relationship Id="rId\#($0.offset + 1)" Type="\#(rel)/\#($0.element.0)" Target="\#($0.element.1)"/>"# }.joined() + "</Relationships>"
        }
        func tree(_ shapes: String) -> String {
            #"<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>"# + shapes + "</p:spTree></p:cSld>"
        }
        let type = "application/vnd.openxmlformats-officedocument"
        let shape = #"<p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="457200" y="1800000"/><a:ext cx="8229600" cy="1200000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US" sz="4400"/><a:t>\#(title)</a:t></a:r></a:p></p:txBody></p:sp>"#
        let colors = [("dk1", "000000"), ("lt1", "FFFFFF"), ("dk2", "1F497D"), ("lt2", "EEECE1"), ("accent1", "4F81BD"), ("accent2", "C0504D"), ("accent3", "9BBB59"),
                      ("accent4", "8064A2"), ("accent5", "4BACC6"), ("accent6", "F79646"), ("hlink", "0000FF"), ("folHlink", "800080")]
            .map { #"<a:\#($0.0)><a:srgbClr val="\#($0.1)"/></a:\#($0.0)>"# }.joined()
        let font = #"<a:latin typeface="Helvetica"/><a:ea typeface=""/><a:cs typeface=""/>"#
        let fill = #"<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>"#
        let line = #"<a:ln w="9525">\#(fill)</a:ln>"#
        let theme = head + #"<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="T"><a:themeElements><a:clrScheme name="T">\#(colors)</a:clrScheme><a:fontScheme name="T"><a:majorFont>\#(font)</a:majorFont><a:minorFont>\#(font)</a:minorFont></a:fontScheme><a:fmtScheme name="T"><a:fillStyleLst>\#(fill)\#(fill)\#(fill)</a:fillStyleLst><a:lnStyleLst>\#(line)\#(line)\#(line)</a:lnStyleLst><a:effectStyleLst>\#(String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3))</a:effectStyleLst><a:bgFillStyleLst>\#(fill)\#(fill)\#(fill)</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"#
        let colorMap = #"<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>"#
        let files: [String: String] = [
            "[Content_Types].xml": head + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/ppt/presentation.xml" ContentType="\#(type).presentationml.presentation.main+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="\#(type).presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="\#(type).presentationml.slideLayout+xml"/><Override PartName="/ppt/slides/slide1.xml" ContentType="\#(type).presentationml.slide+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="\#(type).theme+xml"/></Types>"#,
            "_rels/.rels": rels([("officeDocument", "ppt/presentation.xml")]),
            "ppt/presentation.xml": head + #"<p:presentation \#(ns)><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst><p:sldSz cx="9144000" cy="5143500"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>"#,
            "ppt/_rels/presentation.xml.rels": rels([("slideMaster", "slideMasters/slideMaster1.xml"), ("slide", "slides/slide1.xml"), ("theme", "theme/theme1.xml")]),
            "ppt/slideMasters/slideMaster1.xml": head + #"<p:sldMaster \#(ns)>\#(tree(""))\#(colorMap)<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>"#,
            "ppt/slideMasters/_rels/slideMaster1.xml.rels": rels([("slideLayout", "../slideLayouts/slideLayout1.xml"), ("theme", "../theme/theme1.xml")]),
            "ppt/slideLayouts/slideLayout1.xml": head + #"<p:sldLayout \#(ns) type="blank">\#(tree(""))<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"#,
            "ppt/slideLayouts/_rels/slideLayout1.xml.rels": rels([("slideMaster", "../slideMasters/slideMaster1.xml")]),
            "ppt/slides/slide1.xml": head + #"<p:sld \#(ns)>\#(tree(shape))<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"#,
            "ppt/slides/_rels/slide1.xml.rels": rels([("slideLayout", "../slideLayouts/slideLayout1.xml")]),
            "ppt/theme/theme1.xml": theme,
        ]
        return try zipped(files, in: folder)
    }

    /// The parts zipped as Office does, with `[Content_Types].xml` first.
    private static func zipped(_ files: [String: String], in folder: URL) throws -> Data {
        let parts = folder.appendingPathComponent("parts-\(UUID().uuidString)", isDirectory: true)
        for (path, text) in files {
            let file = parts.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let zipped = folder.appendingPathComponent("parts-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: parts); try? FileManager.default.removeItem(at: zipped) }
        let tops = Set(files.keys.map { String($0.split(separator: "/")[0]) }).subtracting(["[Content_Types].xml"]).sorted()
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = parts
        zip.arguments = ["-X", "-q", "-r", zipped.path, "[Content_Types].xml"] + tops
        try zip.run()
        zip.waitUntilExit()
        return try Data(contentsOf: zipped)
    }
}
