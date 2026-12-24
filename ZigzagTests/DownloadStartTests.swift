import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A download link on a server slow to answer: the download shows the moment it's clicked, and a second click while
/// it's still starting doesn't save the file twice (#648).
@MainActor
@Suite(.serialized)
struct DownloadStartTests {
    nonisolated private static let page = """
    <!doctype html><title>page</title><body><script>
    function grab(path) {
      const a = document.createElement('a'); a.href = path; a.download = '';
      document.body.append(a); a.click(); a.remove();
    }
    </script>
    """

    /// Seconds the server waits before it answers a download.
    nonisolated private static let slowness = 2.0

    nonisolated private static func respond(method: String, path: String) -> LocalPageServer.Reply? {
        if path.hasPrefix("/slow/") {
            let name = String(path.dropFirst("/slow/".count))
            return LocalPageServer.Reply(headers: ["Content-Type": "application/octet-stream",
                                                   "Content-Disposition": "attachment; filename=\"\(name)\""],
                                         body: Data("file \(name)".utf8), delay: slowness)
        }
        return .html(page)
    }

    private final class Setup {
        let server: LocalPageServer
        let site: URL
        let folder: URL
        let host: WindowHost
        /// Each file's own name, so another suite's downloads are never counted.
        let name = "slow-\(UUID().uuidString.prefix(8)).bin"
        var announced: [(item: DownloadItem, at: Date)] = []
        /// Whether each was still waiting for its place when it was shown.
        var startingWhenShown: [Bool] = []
        /// Whether a window's list ever held this file's row.
        var listed = false
        private var token: SignalToken?
        private var changes: SignalToken?

        init(window: NSWindow? = nil) async throws {
            host = WindowHost(window: window)
            server = try LocalPageServer(DownloadStartTests.respond)
            site = try await server.start()
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadStart-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DownloadManager.folder = folder
            DownloadManager.asksWhereToSave = false
            token = DownloadManager.shared.started.observe { [weak self] item, _ in
                guard let self, item.sourceURL?.lastPathComponent == self.name else { return }
                self.announced.append((item, Date()))
                self.startingWhenShown.append(item.isStarting)
            }
            changes = DownloadManager.shared.changed.observe { [weak self] _ in
                guard let self else { return }
                if DownloadManager.shared.items(isPrivate: false).contains(where: { $0.sourceURL?.lastPathComponent == self.name }) { self.listed = true }
            }
        }

        var file: URL { URL(string: site.absoluteString + "/slow/" + name)! }

        func tab() async throws -> Tab {
            let tab = Tab(url: nil, spaceID: UUID())
            tab.host = host
            host.tabs.append(tab)
            tab.load(URL(string: site.absoluteString + "/page")!)
            let page = tab.ensureWebView()
            for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            #expect(page.title == "page")
            return tab
        }

        /// The same page in a pop-up window, closed by the caller.
        func popUp() async throws -> WKWebView {
            let page = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
            page.load(URLRequest(url: URL(string: site.absoluteString + "/page")!))
            for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            #expect(page.title == "page")
            return page
        }

        /// A click on the page's download link, as the person would make it.
        func click(in tab: Tab) async throws { try await click(in: tab.ensureWebView()) }

        func click(in page: WKWebView) async throws {
            _ = try await page.callAsyncJavaScript("grab(path)", arguments: ["path": "/slow/" + name], contentWorld: .page)
        }

        var rows: [DownloadItem] { DownloadManager.shared.items.filter { $0.sourceURL?.lastPathComponent == name } }

        var savedNames: [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        }

        func waitForFinished(_ count: Int, seconds: Double = 10) async throws {
            for _ in 0..<Int(seconds * 20) where rows.filter({ $0.state == .finished }).count < count {
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        func end() {
            token = nil
            changes = nil
            DownloadManager.debugAskWhere = nil
            DownloadManager.asksWhereToSave = false
            rows.forEach { DownloadManager.shared.remove($0) }
            host.tabs.forEach { $0.close() }
            server.stop()
            DownloadManager.folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// The server takes two seconds to answer; the download is listed and announced long before that.
    /// A download whose page is gone is private: no address kept, no Where From.
    @Test func aDownloadWithNoPageIsPrivate() {
        #expect(DownloadManager.isPrivate(page: nil))
        let shared = WKWebViewConfiguration()
        shared.websiteDataStore = .default()
        #expect(!DownloadManager.isPrivate(page: WKWebView(frame: .zero, configuration: shared)))
        let alone = WKWebViewConfiguration()
        alone.websiteDataStore = .nonPersistent()
        #expect(DownloadManager.isPrivate(page: WKWebView(frame: .zero, configuration: alone)))
    }

    @Test func aClickedDownloadShowsBeforeTheServerAnswers() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let tab = try await setup.tab()
        let clicked = Date()
        try await setup.click(in: tab)
        for _ in 0..<20 where setup.announced.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        let first = try #require(setup.announced.first, "not announced within a second")
        #expect(first.at.timeIntervalSince(clicked) < 1)
        #expect(first.item.isStarting)
        // Nothing has come yet: Cancel is the one choice, no Pause.
        #expect(!DownloadManager.shared.canPause(first.item))
        try await setup.waitForFinished(1)
        #expect(setup.savedNames == [setup.name])
        // Announced once, not again when its file was chosen.
        #expect(setup.announced.count == 1)
    }

    /// A second click while the first is still waiting on the server: one file, one row, and that row brought forward.
    @Test(arguments: [false, true]) func aSecondClickWhileStartingDoesNotDownloadTwice(popUp: Bool) async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let page: WKWebView = try await popUp ? setup.popUp() : setup.tab().ensureWebView()
        defer { if popUp { page.window?.close() } }
        var forward: [DownloadItem] = []
        let token = DownloadManager.shared.broughtForward.observe { item, _ in forward.append(item) }
        defer { token.cancel() }
        try await setup.click(in: page)
        try await Task.sleep(for: .milliseconds(500))
        try await setup.click(in: page)
        try await setup.waitForFinished(1)
        try await Task.sleep(for: .seconds(Self.slowness + 1))
        #expect(setup.savedNames == [setup.name])
        #expect(setup.rows.count == 1)
        #expect(forward.count == 1 && forward.first === setup.rows.first)
    }

    /// Clicked again once the first has its file: downloaded again under a name of its own, as Chrome does.
    @Test func aRepeatAfterTheFirstStartedDownloadsAgain() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let tab = try await setup.tab()
        try await setup.click(in: tab)
        try await setup.waitForFinished(1)
        try await setup.click(in: tab)
        try await setup.waitForFinished(2)
        let stem = (setup.name as NSString).deletingPathExtension
        #expect(setup.savedNames == ["\(stem) 2.bin", setup.name])
    }

    /// Ask Each Time: nothing is shown until a place is chosen in the save sheet, asked for on the window it was
    /// clicked in; then the download is shown once, with its place, as one without the sheet is.
    @Test func askEachTimeShowsTheDownloadOnceAPlaceIsChosenAndAsksOnItsWindow() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let setup = try await Setup(window: window)
        defer { setup.end() }
        DownloadManager.asksWhereToSave = true
        var asked: (name: String, window: NSWindow?, shownFirst: Bool)?
        let chosen = setup.folder.appendingPathComponent("chosen.bin")
        DownloadManager.debugAskWhere = { name, window in
            asked = (name, window, !setup.announced.isEmpty || setup.listed)
            return chosen
        }
        let tab = try await setup.tab()
        try await setup.click(in: tab)
        try await setup.waitForFinished(1)
        let question = try #require(asked)
        #expect(question.name == setup.name)
        #expect(question.window === window)
        #expect(!question.shownFirst)
        #expect(setup.announced.count == 1)
        #expect(setup.startingWhenShown == [false])
        #expect(setup.savedNames == ["chosen.bin"])
    }

    /// Ask Each Time's sheet cancelled: no row, no panel, no flight, no file, even with the bytes already coming.
    @Test func aCancelledSaveSheetLeavesNoTrace() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        DownloadManager.asksWhereToSave = true
        var asked = 0
        DownloadManager.debugAskWhere = { _, _ in
            asked += 1
            return nil
        }
        let tab = try await setup.tab()
        try await setup.click(in: tab)
        for _ in 0..<80 where asked == 0 { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(asked == 1)
        #expect(setup.announced.isEmpty)
        #expect(!setup.listed)
        #expect(setup.rows.isEmpty)
        #expect(setup.savedNames.isEmpty)
    }

    /// Clicked again while Ask Each Time's sheet is coming: one sheet, nothing shown, no second download.
    @Test func aSecondClickWhileTheSheetIsComingAsksOnce() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        DownloadManager.asksWhereToSave = true
        var asked = 0
        DownloadManager.debugAskWhere = { _, _ in
            asked += 1
            return nil
        }
        var forward: [DownloadItem] = []
        let token = DownloadManager.shared.broughtForward.observe { item, _ in forward.append(item) }
        defer { token.cancel() }
        let tab = try await setup.tab()
        try await setup.click(in: tab)
        try await Task.sleep(for: .milliseconds(500))
        try await setup.click(in: tab)
        try await Task.sleep(for: .seconds(Self.slowness + 1))
        #expect(asked == 1)
        #expect(forward.isEmpty)
        #expect(setup.announced.isEmpty)
        #expect(setup.rows.isEmpty)
    }

    /// A save sheet the test answers when it likes: the window it was asked on, and the answer to give.
    private final class HeldSheet {
        var window: NSWindow?
        var asked = false
        private var answer: CheckedContinuation<URL?, Never>?
        func ask(_ window: NSWindow?) async -> URL? {
            self.window = window
            asked = true
            return await withCheckedContinuation { answer = $0 }
        }
        func answer(_ url: URL?) {
            answer?.resume(returning: url)
            answer = nil
        }
        func waitUntilAsked() async throws {
            for _ in 0..<200 where !asked { try await Task.sleep(for: .milliseconds(50)) }
        }
    }

    /// A download link from another app opens Zigzag Mini, which holds only the download: with Ask Each Time it stays
    /// until the save sheet on it is answered, then closes, and the file is saved (#726).
    @Test func zigzagMiniStaysUntilItsSaveSheetIsAnswered() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        DownloadManager.asksWhereToSave = true
        let sheet = HeldSheet()
        DownloadManager.debugAskWhere = { _, window in await sheet.ask(window) }
        defer { sheet.answer(nil) }
        let mini = MiniWindowController.open(url: setup.file)
        let window = try #require(mini.window)
        defer { if window.isVisible { window.close() } }
        try await sheet.waitUntilAsked()
        try #require(sheet.asked, "the save sheet was never asked for")
        #expect(sheet.window === window)
        try await Task.sleep(for: .seconds(1))
        #expect(window.isVisible, "Zigzag Mini closed with its save sheet still up")
        #expect(MiniWindowController.all.contains { $0 === mini })
        sheet.answer(setup.folder.appendingPathComponent("chosen.bin"))
        try await setup.waitForFinished(1)
        #expect(setup.savedNames == ["chosen.bin"])
        for _ in 0..<60 where MiniWindowController.all.contains(where: { $0 === mini }) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!MiniWindowController.all.contains { $0 === mini }, "Zigzag Mini stayed after its sheet was answered")
    }

    /// The window closed while its save sheet is up: the download is cancelled as if Cancel were pressed, never left
    /// waiting for a place.
    @Test func aWindowClosedUnderItsSaveSheetCancelsTheDownload() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let setup = try await Setup(window: window)
        defer { setup.end() }
        DownloadManager.asksWhereToSave = true
        let sheet = HeldSheet()
        DownloadManager.debugAskWhere = { _, window in await sheet.ask(window) }
        defer { sheet.answer(nil) }
        let tab = try await setup.tab()
        try await setup.click(in: tab)
        try await sheet.waitUntilAsked()
        try #require(sheet.asked, "the save sheet was never asked for")
        #expect(sheet.window === window)
        #expect(setup.rows.count == 1)
        window.close()
        for _ in 0..<40 where !setup.rows.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(setup.rows.isEmpty, "the download still waits for a place")
        #expect(setup.announced.isEmpty)
        try await Task.sleep(for: .milliseconds(300))
        #expect(setup.savedNames.isEmpty)
    }

    /// The flight waits until the save sheet has slid away, so it never starts under the sheet.
    @Test func theFlightWaitsForTheSheetToGo() async {
        final class ClosingSheet: NSWindow {
            var visibleUntil = Date()
            override var isVisible: Bool { Date() < visibleUntil }
        }
        let sheet = ClosingSheet(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        sheet.visibleUntil = Date().addingTimeInterval(0.3)
        let asked = Date()
        await DownloadManager.untilClosed(sheet)
        #expect(Date().timeIntervalSince(asked) >= 0.4)
    }

    /// A panel that opened for a download goes when that download is taken away; one you opened yourself stays.
    @Test func aPanelOpenedForAGoneDownloadCloses() async throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        let anchor = controller.sidebar.downloadsAnchor

        let item = DownloadItem(filename: "gone.bin", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugAdd(item)
        DownloadsPanel.reveal(from: anchor, in: controller, closingAfter: item)
        #expect(DownloadsPanel.isOpen)
        DownloadManager.shared.remove(item)
        for _ in 0..<20 where DownloadsPanel.isOpen { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!DownloadsPanel.isOpen)

        DownloadsPanel.show(from: anchor, in: controller)
        #expect(DownloadsPanel.isOpen)
        let other = DownloadItem(filename: "other.bin", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugAdd(other)
        DownloadManager.shared.remove(other)
        try await Task.sleep(for: .milliseconds(500))
        #expect(DownloadsPanel.isOpen)
        DownloadsPanel.closeCurrent()
    }

    /// A download landing in the Downloads button opens the panel on it, with the window not key (as it may not be
    /// yet after Ask Each Time's sheet); one this window doesn't list opens nothing (#674).
    @Test func aLandingDownloadOpensThePanelOnIt() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        try closeLeftoverPanels(over: controller)
        #expect(controller.window?.isKeyWindow != true)

        let item = DownloadItem(filename: "landed.bin", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugAdd(item)
        defer { DownloadManager.shared.remove(item) }
        DownloadManager.shared.started.send((item, controller.window))
        #expect(DownloadsPanel.isOpen(in: controller.window))
        let panel = controller.root.overlay.subviews.compactMap { $0 as? DownloadsPanelView }.first { $0.superview != nil }
        #expect(panel?.debugRows.map(\.item).contains { $0 === item } == true)
        DownloadsPanel.closeCurrent()
        for _ in 0..<20 where DownloadsPanel.isOpen { try await Task.sleep(for: .milliseconds(50)) }

        let other = DownloadItem(filename: "private.bin", sourceURL: nil, isPrivate: true)
        DownloadManager.shared.debugAdd(other)
        defer { DownloadManager.shared.remove(other) }
        DownloadManager.shared.started.send((other, controller.window))
        #expect(!DownloadsPanel.isOpen)
    }

    /// A panel open in another window, or on its way out, gives way: the landing opens one in its own window (#674).
    @Test func aLandingOpensThePanelInItsOwnWindow() async throws {
        let space = Library.shared.spaces[0].id
        let first = TabManager(spaceID: space), second = TabManager(spaceID: space)
        defer { first.invalidate(); second.invalidate() }
        let a = BrowserWindowController(tabManager: first, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let b = BrowserWindowController(tabManager: second, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { a.window?.close(); b.window?.close() }
        a.root.layoutSubtreeIfNeeded()
        b.root.layoutSubtreeIfNeeded()
        let item = DownloadItem(filename: "here.bin", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugAdd(item)
        defer { DownloadManager.shared.remove(item) }

        DownloadsPanel.show(from: a.sidebar.downloadsAnchor, in: a)
        #expect(DownloadsPanel.isOpen(in: a.window))
        DownloadsPanel.reveal(from: b.sidebar.downloadsAnchor, in: b, closingAfter: item)
        #expect(DownloadsPanel.isOpen(in: b.window))

        // Leaving as the next one lands: a new one comes out rather than the one going away.
        DownloadsPanel.closeCurrent()
        DownloadsPanel.reveal(from: b.sidebar.downloadsAnchor, in: b, closingAfter: item)
        try await Task.sleep(for: .milliseconds(600))
        #expect(DownloadsPanel.isOpen(in: b.window))
        DownloadsPanel.closeCurrent()
    }

    // MARK: Temporary names

    nonisolated private static let partBody = Data(repeating: 7, count: 200_000)
    nonisolated private static let laterBody = Data(repeating: 8, count: 200_000)

    /// How much of a held download comes before it stops.
    nonisolated private static let heldBytes = 50_000

    /// Whether `/held/` and `/ranged/` downloads stop partway; a test lets them through to finish.
    nonisolated private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var holding = true, silent = false, unanswered = 0
        private var locked = false
        private var resumes = false
        var isHolding: Bool {
            get { lock.withLock { holding } }
            set { lock.withLock { holding = newValue } }
        }
        /// The server takes requests and never answers them.
        var isSilent: Bool {
            get { lock.withLock { silent } }
            set { lock.withLock { silent = newValue } }
        }
        /// How many it left without an answer.
        var ignored: Int { lock.withLock { unanswered } }
        func ignores() -> Bool {
            lock.withLock {
                if silent { unanswered += 1 }
                return silent
            }
        }
        /// Whether the server lets a download go on from its part.
        var isResumable: Bool {
            get { lock.withLock { resumes } }
            set { lock.withLock { resumes = newValue } }
        }
        /// The next request is told to sign in; the one after it is let in.
        func lockOnce() { lock.withLock { locked = true } }
        func turnsAway() -> Bool {
            lock.withLock {
                defer { locked = false }
                return locked
            }
        }
    }

    nonisolated private static func inParts(_ gate: Gate) -> @Sendable (String, String) -> LocalPageServer.Reply? {
        { _, path in
            if gate.turnsAway() {
                return LocalPageServer.Reply(status: "401 Unauthorized", headers: ["Content-Type": "text/html", "WWW-Authenticate": "Basic realm=\"Files\""],
                                             body: Data("sign in".utf8))
            }
            if gate.ignores() { return nil }
            if path == "/page" { return .html("<!doctype html><title>page</title>") }
            let name = (path as NSString).lastPathComponent
            var reply = LocalPageServer.Reply(headers: ["Content-Type": "application/octet-stream",
                                                        "Content-Disposition": "attachment; filename=\"\(name)\""],
                                              body: partBody)
            reply.resumable = gate.isResumable
            // What comes after the hold can be told from what came before it.
            if path.hasPrefix("/held/"), !gate.isHolding { reply.body = laterBody }
            let picksUp = path.hasPrefix("/ranged/")
            if picksUp { reply.headers.merge(["ETag": "\"one\"", "Accept-Ranges": "bytes"]) { $1 } }
            if picksUp || path.hasPrefix("/held/"), gate.isHolding {
                reply.sendsOnly = heldBytes
            } else if picksUp {
                // Only the rest, as for a download that goes on where it stopped.
                reply.status = "206 Partial Content"
                reply.headers["Content-Range"] = "bytes \(heldBytes)-\(partBody.count - 1)/\(partBody.count)"
                reply.body = partBody.dropFirst(heldBytes)
            }
            if path.hasPrefix("/paced/") { reply.pace = (bytes: 20_000, every: 0.3) }
            // Could go on from where it stopped, so WebKit leaves its part.
            if path.hasPrefix("/resumable/") {
                reply.headers["ETag"] = "\"one\""
                reply.headers["Accept-Ranges"] = "bytes"
                reply.sendsOnly = heldBytes
            }
            return reply
        }
    }

    /// A folder of its own as Save downloads to, and a server that sends files whole, a piece at a time, or stops partway.
    private final class Parts {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadParts-\(UUID().uuidString)", isDirectory: true)
        let gate = Gate()
        let server: LocalPageServer
        let site: URL
        let webView: WKWebView
        let name = "cut-\(UUID().uuidString.prefix(8)).dmg"

        /// `isPrivate`: downloads from a page on a store of its own, as a private window's, fetched again on a hidden page.
        /// `identity`: the server is on https, with a certificate no Mac trusts by itself.
        init(isPrivate: Bool = false, identity: SecIdentity? = nil) async throws {
            let configuration = WKWebViewConfiguration()
            if isPrivate { configuration.websiteDataStore = .nonPersistent() }
            webView = WKWebView(frame: .zero, configuration: configuration)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DownloadManager.folder = folder
            DownloadManager.asksWhereToSave = false
            server = try LocalPageServer(identity: identity, DownloadStartTests.inParts(gate))
            site = try await server.start()
        }

        var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
        var file: URL { folder.appendingPathComponent(name) }
        /// Its downloads, one started again included.
        var rows: [DownloadItem] { DownloadManager.shared.items.filter { $0.sourceURL?.lastPathComponent == name } }

        func request(_ kind: String) -> URLRequest { URLRequest(url: site.appendingPathComponent(kind + "/" + name)) }

        /// From a page of its own, or from `page` in `window`.
        func download(_ kind: String, on page: WKWebView? = nil, in window: NSWindow? = nil, profile: UUID? = nil) async -> DownloadItem {
            await withCheckedContinuation { done in
                (page ?? webView).startDownload(using: request(kind)) { download in
                    done.resume(returning: DownloadManager.shared.track(download, window: window, profile: profile))
                }
            }
        }

        /// The size of the file under its temporary name.
        var partSize: Int { (try? Data(contentsOf: file.appendingPathExtension("download")))?.count ?? 0 }

        /// Paused partway, on a server that lets it go on; what it asks for next is sent whole.
        func pausedDownload(window: NSWindow) async throws -> DownloadItem {
            let item = await download("held", in: window)
            try await wait { DownloadManager.shared.canPause(item) }
            DownloadManager.shared.pause(item)
            try await wait { DownloadManager.shared.debugHasResumeData(item) }
            try #require(DownloadManager.shared.debugHasResumeData(item))
            gate.isHolding = false
            return item
        }

        func wait(_ seconds: Double = 10, until done: () -> Bool) async throws {
            for _ in 0..<Int(seconds * 20) where !done() { try await Task.sleep(for: .milliseconds(50)) }
        }

        func end() {
            rows.forEach { DownloadManager.shared.remove($0) }
            server.stop()
            DownloadManager.folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// A download still coming in is saved under a temporary name, so a file cut off partway never looks finished;
    /// cancelled, nothing takes its own name, and Remove takes the part away.
    @Test func anUnfinishedDownloadHasATemporaryName() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let item = await parts.download("held")
        try await parts.wait { item.completedBytes > 0 && parts.names == [parts.name + ".download"] }
        #expect(parts.names == [parts.name + ".download"])
        #expect(item.filename == parts.name)
        #expect(item.destination?.lastPathComponent == parts.name)
        DownloadManager.shared.cancel(item)
        try await parts.wait { item.state == .cancelled }
        #expect(item.state == .cancelled)
        #expect(!parts.names.contains(parts.name))
        DownloadManager.shared.remove(item)
        #expect(parts.names.isEmpty)
    }

    /// Done: the file takes its own name, marked as downloaded with where it came from, and no temporary file is left.
    @Test func aFinishedDownloadTakesItsOwnNameAndMarks() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let item = await parts.download("whole")
        try await parts.wait { item.state == .finished }
        #expect(item.state == .finished)
        #expect(parts.names == [parts.name])
        #expect(item.destination?.lastPathComponent == parts.name)
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
        #expect(getxattr(parts.file.path, "com.apple.quarantine", nil, 0, 0, 0) > 0)
        let size = getxattr(parts.file.path, "com.apple.metadata:kMDItemWhereFroms", nil, 0, 0, 0)
        #expect(size > 0)
        var froms = Data(count: max(size, 0))
        _ = froms.withUnsafeMutableBytes { getxattr(parts.file.path, "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, size, 0, 0) }
        let list = try PropertyListSerialization.propertyList(from: froms, format: nil) as? [String]
        #expect(list?.contains { $0.hasSuffix("/whole/" + parts.name) } == true)
    }

    /// A temporary file left by a crash doesn't stop the same download: it comes in beside it and takes its own name.
    @Test func aLeftoverTemporaryFileIsLeftAlone() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let leftover = parts.folder.appendingPathComponent(parts.name + ".download")
        try Data("old".utf8).write(to: leftover)
        let item = await parts.download("whole")
        try await parts.wait { item.state == .finished }
        #expect(item.state == .finished)
        #expect(parts.names == [parts.name, parts.name + ".download"])
        #expect((try? Data(contentsOf: leftover)) == Data("old".utf8))
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
    }

    /// Paused, it waits under its temporary name; resumed, it finishes and takes its own name, whole.
    @Test func aPausedDownloadFinishesUnderItsOwnName() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let item = await parts.download("held")
        try await parts.wait { DownloadManager.shared.canPause(item) }
        DownloadManager.shared.pause(item)
        #expect(item.state == .paused)
        try await Task.sleep(for: .milliseconds(300))
        #expect(parts.names == [parts.name + ".download"])
        parts.gate.isHolding = false
        DownloadManager.shared.resume(item)
        try await parts.wait { item.state == .finished }
        #expect(item.state == .finished)
        #expect(parts.names == [parts.name])
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
    }

    /// Resume at once after Pause, before WebKit has said what it needs to go on: it still goes on where it stopped,
    /// so the server sends only the rest.
    @Test func resumeRightAfterPauseGoesOnWhereItStopped() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let manager = DownloadManager.shared
        let item = await parts.download("ranged")
        try await parts.wait { item.completedBytes == Self.heldBytes }
        #expect(item.completedBytes == Self.heldBytes)
        parts.gate.isHolding = false
        manager.pause(item)
        manager.resume(item)
        try await parts.wait { item.state == .finished }
        #expect(item.state == .finished)
        #expect(parts.names == [parts.name])
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
    }

    /// Quitting right after Pause and Resume keeps the download paused: started again behind the quit, it wouldn't be
    /// saved, and would be gone after the next launch.
    @Test func quittingRightAfterPauseAndResumeKeepsItPaused() async throws {
        let parts = try await Parts()
        let manager = DownloadManager.shared
        let item = await parts.download("ranged")
        defer {
            manager.items.filter { $0.sourceURL == item.sourceURL }.forEach(manager.remove)
            parts.end()
        }
        try await parts.wait { item.completedBytes == Self.heldBytes }
        manager.pause(item)
        manager.resume(item)
        manager.pauseAllForQuit {}
        try await parts.wait { item.resumeData != nil }
        #expect(item.resumeData != nil)
        #expect(item.state == .paused)
    }

    /// Cancel at once after Pause gives the download up, and a Resume before it: WebKit's late answer brings nothing
    /// back, and Try Again starts a new download rather than going on with a file that's gone.
    @Test func cancelRightAfterPauseGivesItUp() async throws {
        let parts = try await Parts()
        let manager = DownloadManager.shared
        let item = await parts.download("ranged")
        defer {
            manager.items.filter { $0.sourceURL == item.sourceURL }.forEach(manager.remove)
            parts.end()
        }
        try await parts.wait { item.completedBytes == Self.heldBytes }
        manager.pause(item)
        manager.resume(item)
        manager.cancel(item)
        #expect(item.state == .cancelled)
        try await Task.sleep(for: .milliseconds(300))
        #expect(item.state == .cancelled)
        #expect(parts.names.isEmpty)
        #expect(manager.retry(item))
        try await parts.wait { manager.items.contains { $0.sourceURL == item.sourceURL && $0 !== item && manager.canPause($0) } }
        #expect(!manager.items.contains { $0 === item })
        #expect(manager.items.contains { $0.sourceURL == item.sourceURL && manager.canPause($0) })
        #expect(parts.names == [parts.name + ".download"])
    }

    /// Resumed on a server that can't pick up partway, then canceled before it answers: Try Again is a download like
    /// any other, with its place, its Pause and its own name in the end.
    @Test func aRestartThatStoppedLeavesTryAgainItsOwnName() async throws {
        let parts = try await Parts()
        let manager = DownloadManager.shared
        let item = await parts.download("held")
        defer {
            manager.items.filter { $0.sourceURL == item.sourceURL }.forEach(manager.remove)
            parts.end()
        }
        try await parts.wait { manager.canPause(item) }
        manager.pause(item)
        try await Task.sleep(for: .milliseconds(300))
        parts.gate.isSilent = true
        manager.resume(item)
        try await parts.wait { parts.gate.ignored > 0 }
        #expect(parts.gate.ignored > 0)
        manager.cancel(item)
        try await parts.wait { item.state == .cancelled }
        #expect(item.state == .cancelled)

        parts.gate.isSilent = false
        #expect(manager.retry(item))
        try await parts.wait { manager.items.contains { $0.sourceURL == item.sourceURL && $0 !== item && manager.canPause($0) } }
        let again = try #require(manager.items.first { $0.sourceURL == item.sourceURL })
        #expect(again !== item)
        #expect(manager.canPause(again))
        #expect(parts.names == [parts.name + ".download"])
        manager.pause(again)
        try await Task.sleep(for: .milliseconds(300))
        parts.gate.isHolding = false
        manager.resume(again)
        try await parts.wait { again.state == .finished }
        #expect(again.state == .finished)
        #expect(again.destination?.lastPathComponent == parts.name)
        #expect(parts.names == [parts.name])
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
    }

    /// Two paused downloads of one address, both started over: each goes on into its own file.
    @Test func twoPausedDownloadsOfOneAddressKeepTheirFiles() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let manager = DownloadManager.shared
        let first = await parts.download("held")
        try await parts.wait { manager.canPause(first) }
        let second = await parts.download("held")
        try await parts.wait { manager.canPause(second) }
        let names = [first, second].map { $0.destination?.lastPathComponent }
        #expect(Set(names).count == 2)
        for item in [first, second] { manager.pause(item) }
        try await Task.sleep(for: .milliseconds(300))
        parts.gate.isHolding = false
        for item in [first, second] { manager.resume(item) }
        try await parts.wait { first.state == .finished && second.state == .finished }
        #expect(first.state == .finished && second.state == .finished)
        #expect([first, second].map { $0.destination?.lastPathComponent } == names)
        #expect(parts.names == names.compactMap { $0 }.sorted())
        for item in [first, second] {
            #expect(item.destination.flatMap { try? Data(contentsOf: $0) }?.count == Self.partBody.count)
        }
    }

    /// A download whose part is gone leaves its temporary name free, and a later one may take it: clearing or removing
    /// the first leaves the later one's part, which goes with its own row.
    @Test func aLaterDownloadKeepsThePartUnderANameAnEarlierOneHad() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadParts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let part = folder.appendingPathComponent("disk.dmg.download")
        try Data("part".utf8).write(to: part)
        func item(_ state: DownloadItem.State) -> DownloadItem {
            let item = DownloadItem(filename: "disk.dmg", sourceURL: URL(string: "https://example.com/disk.dmg"), isPrivate: false)
            manager.debugSetDestination(folder.appendingPathComponent("disk.dmg"), of: item)
            manager.debugSetPartial(part, of: item)
            manager.debugSetState(state, of: item)
            return item
        }
        let cleared = item(.cancelled), removed = item(.failed)
        try FileManager.default.removeItem(at: part)
        try Data("later".utf8).write(to: part)
        let later = item(.paused)
        manager.debugReplaceItems(with: [later, cleared, removed])
        manager.remove(removed)
        #expect(FileManager.default.fileExists(atPath: part.path))
        manager.clearFinished(isPrivate: false)
        #expect(manager.items.map(\.id) == [later.id])
        #expect(FileManager.default.fileExists(atPath: part.path))
        manager.remove(later)
        #expect(!FileManager.default.fileExists(atPath: part.path))
    }

    /// Canceled, its part taken away, and another app's file under the temporary name since: Remove leaves that one.
    @Test func removingACanceledDownloadLeavesAnotherAppsFile() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let item = await parts.download("held")
        try await parts.wait { item.completedBytes > 0 && parts.names == [parts.name + ".download"] }
        DownloadManager.shared.cancel(item)
        try await parts.wait { item.state == .cancelled }
        #expect(item.state == .cancelled)
        let part = parts.folder.appendingPathComponent(parts.name + ".download")
        try? FileManager.default.removeItem(at: part)
        try Data("theirs".utf8).write(to: part)
        DownloadManager.shared.remove(item)
        #expect((try? Data(contentsOf: part)) == Data("theirs".utf8))
    }

    /// A download that failed as its disk went away: once the disk is back, removing the row still takes its part.
    @Test func aPartOnADiskThatWentAwayGoesWithItsRow() async throws {
        let parts = try await Parts()
        let away = parts.folder.deletingLastPathComponent().appendingPathComponent(parts.folder.lastPathComponent + "-away", isDirectory: true)
        defer {
            parts.end()
            try? FileManager.default.removeItem(at: away)
        }
        let item = await parts.download("paced")
        try await parts.wait { item.completedBytes > 40_000 && parts.names == [parts.name + ".download"] }
        try FileManager.default.moveItem(at: parts.folder, to: away)
        parts.server.stop()
        try await parts.wait { item.state == .failed }
        #expect(item.state == .failed)
        try FileManager.default.moveItem(at: away, to: parts.folder)
        DownloadManager.shared.remove(item)
        #expect(parts.names.isEmpty)
    }

    /// Canceled as its last bytes came in, a download's file is whole: clearing or removing its row leaves the file.
    @Test func aFileThatCameInWholeOutlivesItsCanceledRow() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadParts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        func item(_ name: String) throws -> DownloadItem {
            let file = folder.appendingPathComponent(name)
            try Data("whole".utf8).write(to: file)
            let item = DownloadItem(filename: name, sourceURL: URL(string: "https://example.com/" + name), isPrivate: false)
            manager.debugSetDestination(file, of: item)
            manager.debugSetState(.cancelled, of: item)
            return item
        }
        let cleared = try item("cleared.zip"), removed = try item("removed.zip")
        manager.debugReplaceItems(with: [cleared, removed])
        manager.remove(removed)
        manager.clearFinished(isPrivate: false)
        #expect(manager.items.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["cleared.zip", "removed.zip"])
    }

    /// A server whose certificate you chose to trust sends its files too: a new download, and one paused and resumed on
    /// a page of its own. Before that it's turned down, as its page is.
    @Test func aServerYouTrustSendsItsFiles() async throws {
        let shown = try ClientCertificatesTests.identity()
        let parts = try await Parts(isPrivate: true, identity: shown.identity)
        defer { parts.end() }
        let refused = await parts.download("whole")
        try await parts.wait { refused.state == .failed }
        #expect(refused.state == .failed)
        #expect(parts.names.isEmpty)
        CertificateExceptions.allow("127.0.0.1", port: try #require(parts.site.port), certificate: SecCertificateCopyData(shown.certificate) as Data,
                                    in: parts.webView.configuration.websiteDataStore)
        let item = await parts.download("held")
        try await parts.wait { DownloadManager.shared.canPause(item) }
        try #require(DownloadManager.shared.canPause(item), "nothing came: \(item.failure ?? "\(item.state)")")
        DownloadManager.shared.pause(item)
        try await Task.sleep(for: .milliseconds(300))
        parts.gate.isHolding = false
        DownloadManager.shared.resume(item)
        try await parts.wait { item.state == .finished }
        #expect(item.state == .finished)
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
    }

    /// What an extension answers in the sign-in sheet's place, and how often it was asked. With `.none` the sheet asks.
    private final class SignIns {
        var answer = BridgeWebRequest.Answer.credentials(username: "me", password: "secret")
        var asked = 0
    }

    /// A window out of sight with the page of `parts` in it, on the server's own site.
    private func signingIn(_ parts: Parts, _ body: (NSWindow, SignIns) async throws -> Void) async throws {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = parts.webView
        window.orderBack(nil)
        defer { window.close() }
        parts.webView.loadHTMLString("<title>files</title>", baseURL: parts.site)
        try await parts.wait { parts.webView.title == "files" }
        let signIns = SignIns()
        AuthenticationPrompt.debugExtensions = {
            signIns.asked += 1
            return signIns.answer
        }
        defer { AuthenticationPrompt.debugExtensions = nil }
        try await body(window, signIns)
    }

    /// A file behind a sign-in asks for it, as its page would.
    @Test func aDownloadThatNeedsASignInAsks() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        try await signingIn(parts) { window, signIns in
            parts.gate.lockOnce()
            let item = await parts.download("whole", in: window)
            try await parts.wait { item.state == .finished }
            #expect(signIns.asked == 1)
            #expect(item.state == .finished)
            #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
        }
    }

    /// Canceled at the sign-in, nothing is saved: never the site's error page under the file's name.
    @Test func aDownloadCanceledAtItsSignInSavesNothing() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        try await signingIn(parts) { window, signIns in
            signIns.answer = .cancel
            parts.gate.lockOnce()
            let item = await parts.download("whole", in: window)
            try await parts.wait { item.state != .downloading }
            #expect(signIns.asked == 1)
            #expect(item.state == .cancelled)
            #expect(DownloadManager.shared.canRetry(item))
            try await Task.sleep(for: .milliseconds(300))
            #expect(item.state == .cancelled)
            #expect(parts.names.isEmpty)
        }
    }

    /// Resumed on a page that isn't the site's, it still asks, on the window it came from.
    @Test func aResumedDownloadThatNeedsASignInAsks() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        try await signingIn(parts) { window, signIns in
            let item = await parts.download("held", in: window)
            try await parts.wait { DownloadManager.shared.canPause(item) }
            DownloadManager.shared.pause(item)
            try await Task.sleep(for: .milliseconds(300))
            #expect(signIns.asked == 0)
            parts.gate.isHolding = false
            parts.gate.lockOnce()
            DownloadManager.shared.resume(item)
            try await parts.wait { item.state == .finished }
            #expect(signIns.asked == 1)
            #expect(item.state == .finished)
            #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
        }
    }

    /// Download Linked File on another site's page asks for the file's sign-in. A download that page starts by itself never
    /// does, and fails.
    @Test func aFileOnAnotherSiteAsksOnlyWhenYouChoseIt() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        try await signingIn(parts) { window, signIns in
            let host = WindowHost(window: window), tab = Tab(url: nil, spaceID: UUID())
            tab.host = host
            let page = tab.ensureWebView()
            window.contentView?.addSubview(page)
            defer {
                page.removeFromSuperview()
                tab.close()
            }
            page.loadHTMLString("<title>links</title>", baseURL: URL(string: "https://example.com/"))
            try await parts.wait { page.title == "links" && !page.isLoading }
            parts.gate.lockOnce()
            let started = await parts.download("whole", on: page, in: window)
            try await parts.wait { started.state != .downloading }
            #expect(started.state == .failed)
            #expect(started.failure == DownloadManager.reason(for: URLError(.userAuthenticationRequired)))
            #expect(signIns.asked == 0)
            #expect(parts.names.isEmpty)
            DownloadManager.shared.remove(started)
            parts.gate.lockOnce()
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                page.startDownload(using: parts.request("whole")) { download in
                    tab.webView(page, contextMenuDidCreate: download)
                    done.resume()
                }
            }
            let chosen = try #require(parts.rows.first)
            try await parts.wait { chosen.state != .downloading }
            #expect(chosen.state == .finished)
            #expect(signIns.asked == 1)
            #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
        }
    }

    /// Tried again on a hidden page, it asks in a window of its kind you can see, never one out of sight.
    @Test func aDownloadTriedAgainAsksInAWindowYouCanSee() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        let hidden = WindowManager.shared.newWindow(showCommandBar: false, isPrivate: true, placement: .behind)
        let seen = WindowManager.shared.newWindow(showCommandBar: false, isPrivate: true, placement: .behind)
        defer {
            hidden.window?.close()
            seen.window?.close()
        }
        hidden.window?.orderOut(nil)
        try await signingIn(parts) { window, signIns in
            signIns.answer = .cancel
            parts.gate.lockOnce()
            let item = await parts.download("whole", in: window)
            try await parts.wait { item.state != .downloading }
            #expect(item.state == .cancelled)
            signIns.answer = .none
            parts.gate.lockOnce()
            #expect(DownloadManager.shared.retry(item))
            try await parts.wait { PageDialogSheet.isShowing(in: seen.window) }
            #expect(PageDialogSheet.isShowing(in: seen.window))
            let again = try #require(parts.rows.first)
            #expect(DownloadManager.shared.debugHasHiddenPage(again))
            PageDialogSheet.debugCancel()
            try await parts.wait { again.state != .downloading }
            #expect(again.state == .cancelled)
            #expect(parts.names.isEmpty)
        }
    }

    /// Canceled at the sign-in of a resumed download, it's paused again with its part, and the next Resume goes on from
    /// there.
    @Test func aResumedDownloadCanceledAtItsSignInKeepsItsPart() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        parts.gate.isResumable = true
        try await signingIn(parts) { window, signIns in
            let item = try await parts.pausedDownload(window: window)
            let part = parts.partSize
            #expect(part > 0)
            signIns.answer = .cancel
            for _ in 0..<2 {
                parts.gate.lockOnce()
                DownloadManager.shared.resume(item)
                #expect(item.state == .downloading)
                try await parts.wait { item.state != .downloading }
                #expect(item.state == .paused)
                #expect(parts.partSize == part)
                #expect(DownloadManager.shared.debugHasResumeData(item))
            }
            #expect(signIns.asked == 2)
            DownloadManager.shared.resume(item)
            try await parts.wait { item.state != .downloading }
            #expect(item.state == .finished)
            #expect(try Data(contentsOf: parts.file) == Self.partBody.prefix(part) + Self.laterBody.dropFirst(part))
        }
    }

    /// Paused or canceled from its row while it asks, its sheet goes and its part stays.
    @Test(arguments: [false, true]) func aDownloadStoppedFromItsRowTakesItsSignInAlong(pausing: Bool) async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        parts.gate.isResumable = true
        try await signingIn(parts) { window, signIns in
            let item = try await parts.pausedDownload(window: window)
            let part = parts.partSize
            signIns.answer = .none
            parts.gate.lockOnce()
            DownloadManager.shared.resume(item)
            try await parts.wait { PageDialogSheet.isShowing(in: window) }
            #expect(PageDialogSheet.isShowing(in: window))
            if pausing { DownloadManager.shared.pause(item) } else { DownloadManager.shared.cancel(item) }
            #expect(!PageDialogSheet.isShowing(in: window), "still asking")
            try await parts.wait { DownloadManager.shared.debugHasResumeData(item) }
            #expect(item.state == (pausing ? .paused : .cancelled))
            #expect(DownloadManager.shared.debugHasResumeData(item))
            #expect(parts.partSize == part)
        }
    }

    /// An AI app's download asks nobody: it fails, and nothing is saved.
    @Test func anAIAppsDownloadNeverAsksToSignIn() async throws {
        let library = Library.shared
        let hadAIApps = library.directory.headless != nil
        _ = library.headlessSpace()
        let aiApps = try #require(library.directory.headless)
        defer {
            if !hadAIApps {
                _ = library.removeProfile(aiApps.id)
                library.finishedRemovingProfile(aiApps.id)
            }
        }
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        try await signingIn(parts) { window, signIns in
            parts.gate.lockOnce()
            let item = await parts.download("whole", in: window, profile: aiApps.id)
            #expect(item.isForAIApps)
            try await parts.wait { item.state != .downloading }
            #expect(item.state == .failed)
            #expect(item.failure == DownloadManager.reason(for: URLError(.userAuthenticationRequired)))
            #expect(item.destination == nil)
            #expect(signIns.asked == 0)
        }
    }

    /// The hidden page a download is fetched again on goes with it: given up on, removed or cleared.
    @Test func aHiddenPageGoesWithItsDownload() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        let manager = DownloadManager.shared
        func paused() async throws -> DownloadItem {
            let item = await parts.download("held")
            try await parts.wait { manager.canPause(item) }
            manager.pause(item)
            #expect(manager.webView(for: item) != nil)
            #expect(manager.debugHasHiddenPage(item))
            return item
        }
        let cancelled = try await paused()
        manager.cancel(cancelled)
        #expect(!manager.debugHasHiddenPage(cancelled))
        let removed = try await paused()
        manager.remove(removed)
        #expect(!manager.debugHasHiddenPage(removed))
        let cleared = try await paused()
        manager.debugSetState(.failed, of: cleared)
        manager.clearFinished(isPrivate: true)
        #expect(!manager.debugHasHiddenPage(cleared))
        #expect(!manager.items.contains { $0 === cleared })
    }

    private final class ClosedPage {
        weak var webView: WKWebView?
        init(_ webView: WKWebView) { self.webView = webView }
    }

    /// A download from the page of a private window, which closes once some of the file is here.
    private func downloadOutlivingItsPrivateWindow(_ parts: Parts) async throws -> (DownloadItem, ClosedPage) {
        let controller = WindowManager.shared.newWindow(url: parts.site.appendingPathComponent("page"), showCommandBar: false,
                                                        isPrivate: true, placement: .behind)
        defer { controller.window?.close() }
        try await parts.wait { controller.selectedWebView?.title == "page" }
        let page = try #require(controller.selectedWebView)
        let item = await parts.download("paced", on: page, in: controller.window)
        try await parts.wait { item.completedBytes > 0 }
        #expect(item.isPrivate)
        #expect(DownloadManager.shared.items(isPrivate: true).map(\.id) == [item.id])
        return (item, ClosedPage(page))
    }

    /// The last private window closed while its download comes in: a new private window neither lists it nor says it's
    /// done. With its page gone too, the file still comes in whole, and then it's off the list.
    @Test func aPrivateDownloadThatOutlivesItsWindowIsListedNowhere() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        DockProgress.shared.start()
        defer { DockProgress.shared.debugStop() }
        let (item, page) = try await downloadOutlivingItsPrivateWindow(parts)

        let window = WindowManager.shared.newWindow(showCommandBar: false, isPrivate: true, placement: .behind)
        defer { window.window?.close() }
        var shown = 0
        let finished = manager.finished.observe { if $0 === item { shown += 1 } }
        defer { finished.cancel() }
        #expect(item.state == .downloading)
        #expect(manager.items(isPrivate: true).isEmpty)
        #expect(manager.quittingDownloads.losing == 1)
        try await parts.wait { page.webView == nil }
        #expect(page.webView == nil, "the closed window's page is still held")
        try await parts.wait { item.state == .finished }
        #expect(item.state == .finished)
        #expect(shown == 0)
        #expect(!window.root.overlay.subviews.contains { $0 is ToastView })
        #expect(manager.items.isEmpty)
        #expect(parts.names == [parts.name])
        #expect((try? Data(contentsOf: parts.file))?.count == Self.partBody.count)
    }

    /// Tried again just as the last private window closes: the new attempt shows in no window and no private list.
    @Test func aPrivateDownloadTriedAgainAsItsWindowClosesIsListedNowhere() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let item = await parts.download("held")
        try await parts.wait { item.completedBytes > 0 }
        manager.cancel(item)
        try await parts.wait { item.state == .cancelled }
        #expect(item.state == .cancelled)
        parts.gate.isHolding = false

        var again: DownloadItem?, listed = false, shown = 0
        let changes = manager.changed.observe { _ in
            again = again ?? manager.items.first { $0 !== item }
            if !manager.items(isPrivate: true).isEmpty { listed = true }
        }
        let started = manager.started.observe { _ in shown += 1 }
        defer {
            changes.cancel()
            started.cancel()
        }
        #expect(manager.retry(item))
        manager.forgetPrivate()
        try await parts.wait { again != nil }
        #expect(again?.isPrivate == true)
        try await parts.wait(3) { manager.items.isEmpty }
        #expect(!listed)
        #expect(shown == 0)
    }

    /// Cut off instead: it's gone from the list, and so is its part.
    @Test func aPrivateDownloadThatFailsAfterItsWindowLeavesNoPart() async throws {
        let parts = try await Parts(isPrivate: true)
        defer { parts.end() }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let item = await parts.download("resumable")
        try await parts.wait { item.completedBytes > 0 && parts.names == [parts.name + ".download"] }
        manager.forgetPrivate()
        #expect(parts.names == [parts.name + ".download"])
        parts.server.stop()
        try await parts.wait { item.state == .failed }
        #expect(item.state == .failed)
        #expect(manager.items.isEmpty)
        #expect(parts.names.isEmpty)
    }

    /// A temporary name for a name at the file system's limit still fits.
    @Test func aTemporaryNameFitsTheLimit() {
        let folder = FileManager.default.temporaryDirectory
        let long = folder.appendingPathComponent(String(repeating: "a", count: 251) + ".bin")
        let partial = DownloadManager.partialFile(for: long)
        #expect(partial.lastPathComponent.utf8.count <= 255)
        #expect(partial.pathExtension == "download")
        #expect(partial.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path)
    }

    // MARK: Tried again

    /// A download listed alone, with nothing to go on from, so trying it again starts it over.
    private func listed(_ state: DownloadItem.State, from parts: Parts) -> DownloadItem {
        let item = DownloadItem(filename: parts.name, sourceURL: parts.site.appendingPathComponent("whole/" + parts.name), isPrivate: false)
        DownloadManager.shared.debugSetDestination(parts.folder.appendingPathComponent("gone.dmg"), of: item)
        DownloadManager.shared.debugSetState(state, of: item)
        DownloadManager.shared.debugReplaceItems(with: [item])
        return item
    }

    /// Download Again in the panel of the window opened second: that window shows the download, and its panel stays.
    @Test func downloadAgainShowsInTheWindowItWasClickedIn() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let parts = try await Parts()
        defer { parts.end() }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer {
            manager.items.forEach { manager.remove($0) }
            manager.debugReplaceItems(with: others)
        }
        let space = Library.shared.spaces[0].id
        let first = TabManager(spaceID: space), second = TabManager(spaceID: space)
        defer { first.invalidate(); second.invalidate() }
        let a = BrowserWindowController(tabManager: first, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let b = BrowserWindowController(tabManager: second, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { a.window?.close(); b.window?.close() }
        b.root.layoutSubtreeIfNeeded()
        try closeLeftoverPanels(over: b)
        let gone = listed(.finished, from: parts)
        var shown: [NSWindow?] = []
        let token = manager.started.observe { _, window in shown.append(window) }
        defer { token.cancel() }

        DownloadsPanel.show(from: b.sidebar.downloadsAnchor, in: b)
        defer { DownloadsPanel.closeCurrent() }
        let panel = try #require(b.root.overlay.subviews.compactMap { $0 as? DownloadsPanelView }.last)
        let row = try #require(panel.debugRows.first { $0.item === gone })
        row.onAction?()
        try await parts.wait { manager.items.contains { $0 !== gone && $0.state == .finished } }
        #expect(parts.names == [parts.name])
        #expect(shown.count == 1)
        #expect(shown.compactMap { $0 }.first === b.window)
        #expect(DownloadsPanel.isOpen(in: b.window))
        #expect(panel.superview != nil && !panel.dismissing)
    }

    /// Try Again in the edge sidebar's panel, which is in a window of its own: with Ask Each Time, the save sheet is on
    /// the browser window behind it.
    @Test func tryAgainInTheEdgeSidebarAsksOnTheBrowserWindow() async throws {
        let parts = try await Parts()
        defer { parts.end() }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let tabs = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { tabs.invalidate() }
        let controller = BrowserWindowController(tabManager: tabs, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try closeLeftoverPanels(over: controller)
        let edge = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        edge.isReleasedWhenClosed = false
        defer { edge.close() }
        let host = FlippedView(frame: NSRect(x: 0, y: 0, width: 300, height: 600))
        edge.contentView = host
        let button = NSView(frame: NSRect(x: 8, y: 560, width: 28, height: 28))
        host.addSubview(button)
        let failed = listed(.failed, from: parts)
        DownloadManager.asksWhereToSave = true
        var asked: [NSWindow?] = []
        DownloadManager.debugAskWhere = { _, window in
            asked.append(window)
            return nil
        }
        defer {
            DownloadManager.debugAskWhere = nil
            DownloadManager.asksWhereToSave = false
        }

        DownloadsPanel.show(from: button, in: controller, host: host, lane: host.bounds, receding: [])
        defer { DownloadsPanel.closeCurrent() }
        let panel = try #require(host.subviews.compactMap { $0 as? DownloadsPanelView }.last)
        let row = try #require(panel.debugRows.first { $0.item === failed })
        row.onAction?()
        try await parts.wait { !asked.isEmpty && manager.items.isEmpty }
        #expect(asked.count == 1)
        #expect(asked.compactMap { $0 }.first === controller.window)
        #expect(manager.items.isEmpty)
    }

    /// Try Again on the notice over the window opened second: that window shows the download.
    @Test func tryAgainOnTheNoticeShowsInItsWindow() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let parts = try await Parts()
        defer { parts.end() }
        let manager = DownloadManager.shared, windows = WindowManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer {
            manager.items.forEach { manager.remove($0) }
            manager.debugReplaceItems(with: others)
        }
        let space = Library.shared.spaces[0].id
        let first = windows.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        let second = windows.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        windows.debugTarget = second
        defer {
            windows.debugTarget = nil
            [first, second].forEach { $0.window?.close() }
            windows.forgetClosedForTesting()
        }
        try closeLeftoverPanels(over: second)
        DockProgress.shared.start()
        defer { DockProgress.shared.debugStop() }
        var shown: [NSWindow?] = []
        let token = manager.started.observe { _, window in shown.append(window) }
        defer { token.cancel(); DownloadsPanel.closeCurrent() }

        manager.debugChanged(listed(.failed, from: parts))
        let notice = try #require(second.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing })
        // It takes no click for its first half second.
        try await Task.sleep(for: .milliseconds(600))
        notice.actionButton.onClick?(NSEvent())
        try await parts.wait { manager.items.contains { $0.state == .finished } }
        #expect(parts.names == [parts.name])
        #expect(shown.count == 1)
        #expect(shown.compactMap { $0 }.first === second.window)
    }

    /// A download tried again in its own row says how it ended each time, once for each try.
    @Test func eachTrySaysHowItEnded() throws {
        let manager = DownloadManager.shared, windows = WindowManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let controller = windows.newWindow(spaceID: Library.shared.spaces[0].id, showCommandBar: false, placement: .behind)
        windows.debugTarget = controller
        defer {
            windows.debugTarget = nil
            controller.window?.close()
            windows.forgetClosedForTesting()
        }
        try closeLeftoverPanels(over: controller)
        DockProgress.shared.start()
        defer { DockProgress.shared.debugStop() }
        let item = DownloadItem(filename: "again.dmg", sourceURL: nil, isPrivate: false)
        manager.debugReplaceItems(with: [item])
        /// The notice that comes up as the download gets to `state`, if any.
        func said(at state: DownloadItem.State) -> String? {
            Toast.hide(in: controller)
            manager.debugSetState(state, of: item)
            manager.debugChanged(item)
            return controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing }?.label.stringValue
        }
        #expect(said(at: .failed) == "Couldn’t download again.dmg")
        #expect(said(at: .failed) == nil)
        #expect(said(at: .downloading) == nil)
        #expect(said(at: .failed) == "Couldn’t download again.dmg")
        #expect(said(at: .downloading) == nil)
        #expect(said(at: .finished) == "Downloaded again.dmg")
        #expect(said(at: .finished) == nil)
    }

    /// Pictures of the panel a landing opens, with the sidebar on the left, hidden and on the right, written to
    /// build/test-logs/shots for review.
    @Test func shotsOfTheLandingPanel() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let shots = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/test-logs/shots")
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        for layout in ["left", "hidden", "right"] {
            let manager = TabManager(spaceID: Library.shared.spaces[0].id)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            if layout == "hidden" { controller.root.setSidebarVisible(false, animated: false) }
            if layout == "right" { controller.root.setSidebarOnRight(true, animated: false) }
            controller.root.layoutSubtreeIfNeeded()
            try closeLeftoverPanels(over: controller)
            let item = DownloadItem(filename: "Shanghai Guide.pdf", sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugAdd(item)
            defer { DownloadManager.shared.remove(item) }
            DownloadManager.shared.started.send((item, controller.window))
            #expect(DownloadsPanel.isOpen(in: controller.window))
            try await Task.sleep(for: .milliseconds(400))
            let root = controller.root
            root.layoutSubtreeIfNeeded()
            let rep = try #require(root.bitmapImageRepForCachingDisplay(in: root.bounds))
            root.cacheDisplay(in: root.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: shots.appendingPathComponent("download-landing-\(layout).png"))
            DownloadsPanel.closeCurrent()
            for _ in 0..<20 where DownloadsPanel.isOpen { try await Task.sleep(for: .milliseconds(50)) }
        }
    }
}

/// A browser window for the tab, a real window that is never shown, or none.
@MainActor
private final class WindowHost: TabHost {
    var tabs: [Tab] = []
    let window: NSWindow?
    init(window: NSWindow?) { self.window = window }
    var hostWindow: NSWindow? { window }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) {}
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
             features: WKWindowFeatures) -> WKWebView? { nil }
    func tabDidRequestClose(_ tab: Tab) {}
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tab(_ tab: Tab, hoveringLink url: URL?) {}
    func tabWantsToBeShown(_ tab: Tab) {}
}
