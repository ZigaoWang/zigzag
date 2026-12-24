import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A PDF in Zigzag Mini or an installed app's window gets Zigzag's PDF viewer, as in a tab, by every way it gets
/// there (#901); find, zoom and ⌘0 go to the viewer.
@MainActor @Suite(.serialized)
struct MiniPDFTests {
    /// A server with a PDF at /paper.pdf, the same one inline at an address without a file name, a document at /notes.rtf,
    /// and a page linking to the PDF.
    private final class Site {
        let server: LocalPageServer
        let base: URL
        init() async throws {
            let pdf = SafePDFTests.pdf(pages: 3)
            server = try LocalPageServer { _, path in
                switch path {
                case "/paper.pdf":
                    return LocalPageServer.Reply(headers: ["Content-Type": "application/pdf"], body: pdf)
                case "/report":
                    return LocalPageServer.Reply(headers: ["Content-Type": "application/pdf", "Content-Disposition": "inline; filename=\"Report.pdf\""], body: pdf)
                case "/notes.rtf":
                    return LocalPageServer.Reply(headers: ["Content-Type": "text/rtf"], body: Data("{\\rtf1\\ansi Notes}".utf8))
                default:
                    return .html("<a id=\"paper\" href=\"/paper.pdf\">Paper</a>")
                }
            }
            base = try await server.start()
        }
        func url(_ path: String) -> URL { base.appendingPathComponent(path) }
    }

    private func viewer(in tab: Tab) async throws -> PDFViewerView {
        for _ in 0..<200 where tab.pdfViewer?.document == nil { try await Task.sleep(for: .milliseconds(50)) }
        return try #require(tab.pdfViewer, "WebKit's viewer showed the PDF, not Zigzag's")
    }

    /// Zigzag's viewer is in the Mini's own window, and its find, zoom and ⌘0 go to it.
    private func expectViewer(in mini: MiniWindowController) async throws {
        let viewer = try await viewer(in: mini.tab)
        #expect(viewer.document != nil)
        #expect(viewer.window === mini.window)
        #expect(mini.findablePDF === viewer)
        try await Task.sleep(for: .seconds(0.3))
        let fit = viewer.pdfView.scale
        mini.zoomIn(nil)
        #expect(viewer.pdfView.scale > fit && !viewer.pdfView.autoScales)
        mini.actualSize(nil)
        #expect(viewer.pdfView.autoScales)
    }

    private func withLibrary(_ body: () async throws -> Void) async rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try await body()
    }

    @Test func aPDFOpenedInZigzagMini() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let mini = MiniWindowController.open(url: site.url("paper.pdf"))
            defer { mini.window?.close() }
            try await expectViewer(in: mini)
            #expect(mini.findBarHeaderHeight == 0 && mini.promptToastPlace.area.minY == 0)
        }
    }

    @Test func aPDFGoneToInsideZigzagMini() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let mini = MiniWindowController.open(url: site.url("page"))
            defer { mini.window?.close() }
            for _ in 0..<200 where mini.tab.webView?.isLoading != false || mini.tab.url?.path != "/page" { try await Task.sleep(for: .milliseconds(50)) }
            mini.tab.load(site.url("paper.pdf"))
            try await expectViewer(in: mini)
        }
    }

    @Test func aPDFLinkClickedInZigzagMini() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let mini = MiniWindowController.open(url: site.url("page"))
            defer { mini.window?.close() }
            let webView = try #require(mini.tab.webView)
            for _ in 0..<200 where webView.isLoading || webView.url?.path != "/page" { try await Task.sleep(for: .milliseconds(50)) }
            _ = try await webView.evaluateJavaScript("document.getElementById('paper').click()")
            try await expectViewer(in: mini)
            #expect(mini.tab.url?.path == "/paper.pdf")
        }
    }

    @Test func aPDFSentInlineWithoutAFileNameInZigzagMini() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let mini = MiniWindowController.open(url: site.url("report"))
            defer { mini.window?.close() }
            try await expectViewer(in: mini)
            #expect(mini.tab.title == "Report.pdf" || mini.tab.title == "Zigzag Test")
        }
    }

    /// Downloads go to a folder of the test's own, never Downloads.
    private func withDownloadsFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MiniPDFTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let before = (folder: DownloadManager.folder, asks: DownloadManager.asksWhereToSave)
        DownloadManager.folder = folder
        DownloadManager.asksWhereToSave = false
        defer {
            DownloadManager.folder = before.folder
            DownloadManager.asksWhereToSave = before.asks
            try? FileManager.default.removeItem(at: folder)
        }
        try await body(folder)
    }

    /// Download calls a PDF what its server does, also after Back brings it back.
    @Test func aDownloadedPDFKeepsItsServersName() async throws {
        let bare = try #require(URL(string: "https://example.com/download?id=5"))
        #expect(PDFViewerView.fileName(of: bare, serverName: "Invoice 1042.pdf") == "Invoice 1042.pdf")
        #expect(PDFViewerView.fileName(of: bare, serverName: "Invoice 1042") == "Invoice 1042.pdf")
        #expect(PDFViewerView.fileName(of: bare, serverName: nil) == "Document.pdf")
        let named = try #require(URL(string: "https://example.com/files/Guide.PDF?v=2"))
        #expect(PDFViewerView.fileName(of: named, serverName: " ") == "Guide.PDF")
        #expect(PDFViewerView.fileName(of: named, serverName: "Shanghai Guide.pdf") == "Shanghai Guide.pdf")
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let mini = MiniWindowController.open(url: site.url("report"))
            defer { mini.window?.close() }
            let first = try await viewer(in: mini.tab)
            mini.tab.load(site.url("page"))
            for _ in 0..<200 where mini.tab.pdfViewer != nil || mini.tab.webView?.isLoading != false { try await Task.sleep(for: .milliseconds(50)) }
            mini.tab.goBack()
            let back = try await viewer(in: mini.tab)
            #expect(back !== first)
            try await withDownloadsFolder { folder in
                back.save()
                let file = folder.appendingPathComponent("Report.pdf")
                for _ in 0..<100 where !FileManager.default.fileExists(atPath: file.path) { try await Task.sleep(for: .milliseconds(50)) }
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") } == ["Report.pdf"])
            }
        }
    }

    /// A PDF or document that can't be saved says so in Zigzag Mini, as it does in a tab.
    @Test func aFileThatCantBeSavedSaysSoInZigzagMini() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let mini = MiniWindowController.open(url: site.url("paper.pdf"))
            defer { mini.window?.close() }
            let viewer = try await viewer(in: mini.tab)
            try await withDownloadsFolder { folder in
                try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
                defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
                @MainActor func said() -> String { mini.overlay.subviews.compactMap { $0 as? ToastView }.first?.label.stringValue ?? "" }
                viewer.save()
                for _ in 0..<100 where said().isEmpty { try await Task.sleep(for: .milliseconds(50)) }
                #expect(said().hasPrefix("Couldn’t download the PDF"), "\(said())")
                mini.tab.load(site.url("notes.rtf"))
                // On screen too: with no window yet there's nowhere to say it.
                for _ in 0..<200 where mini.tab.quickLookViewer?.file == nil || mini.tab.quickLookViewer?.window == nil { try await Task.sleep(for: .milliseconds(50)) }
                try #require(mini.tab.quickLookViewer).download()
                for _ in 0..<100 where !said().contains("document") { try await Task.sleep(for: .milliseconds(50)) }
                #expect(said().hasPrefix("Couldn’t download the document"), "\(said())")
            }
        }
    }

    @Test func aPDFOnYourMacInZigzagMini() async throws {
        try await withLibrary {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MiniPDFTests-\(UUID().uuidString)", isDirectory: true)
                .resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("Paper.pdf")
            try SafePDFTests.pdf(pages: 2).write(to: file)
            let mini = MiniWindowController.open(url: file)
            defer { mini.window?.close() }
            try await expectViewer(in: mini)
            // The find bar and messages sit under the file's bar.
            #expect(mini.findBarHeaderHeight == FileHeaderView.height)
            #expect(mini.promptToastPlace.area.minY == FileHeaderView.height)
        }
    }

    /// ⇧-click or Open Link in Zigzag Mini, docked over the browser window's page.
    @Test func aPDFInZigzagMiniOverThePage() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
            manager.select(tab)
            let browser = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
            defer { browser.window?.close() }
            browser.window?.layoutIfNeeded()
            let mini = MiniWindowController.open(fromPage: site.url("paper.pdf"), configuration: nil, opener: tab, in: browser, by: .page, dockedIn: browser)
            defer { _ = mini.closeInPage(animated: false) }
            #expect(mini.isDockedInPage)
            try await expectViewer(in: mini)
        }
    }

    /// A tab showing a PDF moved into Zigzag Mini keeps the viewer, and a Mini's PDF moved into a window keeps it too.
    @Test func aPDFKeepsTheViewerMovingBetweenATabAndZigzagMini() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: site.url("paper.pdf"), spaceID: space)
            manager.select(tab)
            let browser = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
            defer { browser.window?.close() }
            browser.window?.layoutIfNeeded()
            let shown = try await viewer(in: tab)
            #expect(manager.release(tab) != nil)
            let mini = MiniWindowController.open(moving: tab, from: browser.window)
            defer { if mini.window?.isVisible == true { mini.window?.close() } }
            try await expectViewer(in: mini)
            #expect(mini.tab.pdfViewer === shown)
        }
    }

    /// In an installed app's window, a message that's up as a file opens moves under the file's bar.
    @Test func aMessageInAnInstalledAppMovesUnderAFilesBar() async throws {
        try await withLibrary {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MiniPDFTests-\(UUID().uuidString)", isDirectory: true)
                .resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("Paper.pdf")
            try SafePDFTests.pdf(pages: 2).write(to: file)
            let space = Library.shared.spaces[0].id
            let app = WebApp(id: "0000filebar1057", name: "Paper", url: file, profileID: Library.shared.profileID(ofSpace: space), spaceID: space,
                             bundlePath: "/nonexistent/Paper.app", created: Date())
            WebAppWindowController.show(app)
            let controller = try #require(WebAppWindowController.controller(for: app.id))
            defer { controller.window?.close() }
            Toast.show("Copied", duration: 30, over: controller.overlay, area: controller.promptToastPlace.area)
            defer { Toast.hide(over: controller.overlay) }
            let toast = try #require(controller.overlay.subviews.compactMap { $0 as? ToastView }.first)
            #expect(toast.frame.minY == Tokens.Space.x3)
            _ = try await viewer(in: controller.tab)
            #expect(toast.frame.minY == FileHeaderView.height + Tokens.Space.x3)
        }
    }

    /// A tab host that notes where links open.
    private final class LinkHost: TabHost {
        var opened: [OpenDisposition] = []
        var routed = 0
        var miniInPage = false
        var hostWindow: NSWindow? { nil }
        func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) { opened.append(disposition) }
        func tab(_ tab: Tab, openInPageMini url: URL, configuration: WKWebViewConfiguration?, by sender: Tab.LoadSender) -> Bool { miniInPage }
        func tab(_ tab: Tab, routesLink url: URL, arrival: SiteRoutes.Arrival, inBackground: Bool, by sender: Tab.LoadSender) -> Bool { routed += 1; return false }
        func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, features: WKWindowFeatures) -> WKWebView? { nil }
        func tabDidRequestClose(_ tab: Tab) {}
        func tabWantsToReturnToOpener(_ tab: Tab) {}
        func tab(_ tab: Tab, hoveringLink url: URL?) {}
        func tabWantsToBeShown(_ tab: Tab) {}
    }

    /// ⌘, ⇧ and the middle button on a PDF's web link open it where they do on a page; a plain click stays in the tab.
    @Test func aPDFsLinksOpenWhereAPagesDo() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("MiniPDFTests-\(UUID().uuidString).pdf").resolvingSymlinksInPath()
            try SafePDFTests.pdf(link: site.url("page")).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let host = LinkHost()
            let tab = Tab(url: file, spaceID: Library.shared.spaces[0].id)
            tab.host = host
            defer { tab.close() }
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            window.contentView = card
            card.show(tab.ensureWebView())
            window.layoutIfNeeded()
            let pages = try await viewer(in: tab).pdfView
            let canvas = try #require(pages.scrollView.documentView)
            @MainActor func click(_ flags: NSEvent.ModifierFlags = [], middle: Bool = false) throws {
                // The link's middle: 90 points into page 1 and 92 down it.
                let point = canvas.convert(NSPoint(x: canvas.bounds.midX + (90 - 150) * pages.scale, y: PDFLayout.margin + 92 * pages.scale), to: nil)
                for down in [true, false] {
                    let type: NSEvent.EventType = middle ? (down ? .otherMouseDown : .otherMouseUp) : (down ? .leftMouseDown : .leftMouseUp)
                    let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: down ? 1 : 0))
                    if middle {
                        let cg = try #require(event.cgEvent)
                        cg.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                        let press = try #require(NSEvent(cgEvent: cg))
                        if down { canvas.otherMouseDown(with: press) } else { canvas.otherMouseUp(with: press) }
                    } else if down { canvas.mouseDown(with: event) } else { canvas.mouseUp(with: event) }
                }
            }
            // The page's links come with its text, a moment after its picture.
            for _ in 0..<100 where host.opened.isEmpty { try click(.command); try await Task.sleep(for: .milliseconds(50)) }
            try click([.command, .shift])
            try click(middle: true)
            #expect(host.opened == [.backgroundTab, .foregroundTab, .backgroundTab])
            // Each was offered to the site routes first, as a page's new-tab link is.
            #expect(host.routed == 3)
            try click(.shift)
            #expect(host.opened.last == .mini && host.opened.count == 4)
            host.miniInPage = true
            try click(.shift)
            #expect(host.opened.count == 4 && host.routed == 3)
            #expect(tab.pdfViewer?.pdfView === pages)
            try click()
            for _ in 0..<200 where tab.webView?.url?.path != "/page" { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.webView?.url?.path == "/page" && host.opened.count == 4)
        }
    }

    /// A link to a page of a PDF opens it there, past the end on the last page, and so do Back and Forward between two
    /// of them; Reload, and Back from another page, keep the page you left.
    @Test func aLinkToAPageOfAPDFOpensThere() async throws {
        let named: [(String, Int?)] = [("#page=42", 41), ("#zoom=100&page=3", 2), ("#Page=2&view=Fit", 1), ("#page=0", 0),
                                       ("#page=\(Int.min)", 0), ("#page=two", nil), ("#chapter2", nil), ("", nil)]
        for (fragment, page) in named {
            #expect(PDFViewerView.page(namedIn: try #require(URL(string: "https://example.com/report.pdf" + fragment))) == page, "\(fragment)")
        }
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let paper = site.url("paper.pdf").absoluteString
            func address(_ page: Int) throws -> URL { try #require(URL(string: "\(paper)#page=\(page)")) }
            let tab = Tab(url: try address(2), spaceID: Library.shared.spaces[0].id)
            defer { tab.close() }
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            window.contentView = card
            card.show(tab.ensureWebView())
            window.layoutIfNeeded()
            /// The viewer that took `old`'s place, with its PDF.
            @MainActor func next(after old: PDFViewerView) async throws -> PDFViewerView {
                for _ in 0..<200 where tab.pdfViewer === old || tab.pdfViewer == nil { try await Task.sleep(for: .milliseconds(50)) }
                return try await viewer(in: tab)
            }
            let first = try await viewer(in: tab)
            #expect(first.pdfView.currentPage == 1)
            first.pdfView.go(toPage: 2, y: nil, animated: false)
            /// The PDF's one saved place, written a moment after each move.
            func kept() -> Int? { (UserDefaults.standard.dictionary(forKey: "pdfPlaces")?[paper] as? [Any])?.first as? Int }
            @MainActor func keeps(_ page: Int) async throws {
                for _ in 0..<60 where kept() != page { try await Task.sleep(for: .milliseconds(50)) }
                #expect(kept() == page)
            }
            try await keeps(2)
            tab.reload()
            let reloaded = try await next(after: first)
            #expect(reloaded.pdfView.currentPage == 2)
            tab.load(try address(1))
            let gone = try await next(after: reloaded)
            #expect(gone.pdfView.currentPage == 0)
            try await keeps(0)
            tab.load(try address(99))
            let last = try await next(after: gone)
            #expect(last.pdfView.currentPage == 2)
            try await keeps(2)
            tab.goBack()
            let back = try await next(after: last)
            #expect(back.url.fragment == "page=1" && back.pdfView.currentPage == 0)
            try await keeps(0)
            tab.goForward()
            let forward = try await next(after: back)
            #expect(forward.pdfView.currentPage == 2)
            // The same after a Reload, when the saved place is still the other page's.
            try await keeps(2)
            tab.reload()
            let again = try await next(after: forward)
            #expect(again.pdfView.currentPage == 2)
            tab.goBack()
            let backAgain = try await next(after: again)
            #expect(backAgain.url.fragment == "page=1" && backAgain.pdfView.currentPage == 0)
            // Back from another page: where you were, not the page the address names.
            backAgain.pdfView.go(toPage: 1, y: nil, animated: false)
            try await keeps(1)
            tab.load(site.url("page"))
            for _ in 0..<200 where tab.pdfViewer != nil || tab.webView?.isLoading != false { try await Task.sleep(for: .milliseconds(50)) }
            tab.goBack()
            #expect(try await next(after: backAgain).pdfView.currentPage == 1)
        }
    }

    /// An installed app's page is outside a tab list too, and gets the viewer all the same.
    @Test func aPDFInAnInstalledAppsPage() async throws {
        try await withLibrary {
            let site = try await Site()
            defer { site.server.stop() }
            let tab = Tab(url: site.url("paper.pdf"), spaceID: Library.shared.spaces[0].id)
            tab.isOutsideTabList = true
            tab.keepsSite = true
            defer { tab.close() }
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            window.contentView = card
            card.show(tab.ensureWebView())
            let viewer = try await viewer(in: tab)
            #expect(viewer.superview != nil && viewer.window === window)
            #expect(tab.zoomPDF(1) && !viewer.pdfView.autoScales)
            #expect(tab.zoomPDF(0) && viewer.pdfView.autoScales)
        }
    }
}
