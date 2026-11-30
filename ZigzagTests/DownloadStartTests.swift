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
        private var token: SignalToken?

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

        /// A click on the page's download link, as the person would make it.
        func click(in tab: Tab) async throws {
            _ = try await tab.ensureWebView().callAsyncJavaScript("grab(path)", arguments: ["path": "/slow/" + name], contentWorld: .page)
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
    @Test func aSecondClickWhileStartingDoesNotDownloadTwice() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let tab = try await setup.tab()
        var forward: [DownloadItem] = []
        let token = DownloadManager.shared.broughtForward.observe { item, _ in forward.append(item) }
        defer { token.cancel() }
        try await setup.click(in: tab)
        try await Task.sleep(for: .milliseconds(500))
        try await setup.click(in: tab)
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

    /// Ask Each Time: the download is announced before the server answers, and the save sheet is asked for on the
    /// window it was clicked in.
    @Test func askEachTimeShowsTheDownloadFirstAndAsksOnItsWindow() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let setup = try await Setup(window: window)
        defer { setup.end() }
        DownloadManager.asksWhereToSave = true
        var asked: (name: String, window: NSWindow?, announcedFirst: Bool)?
        let chosen = setup.folder.appendingPathComponent("chosen.bin")
        DownloadManager.debugAskWhere = { name, window in
            asked = (name, window, !setup.announced.isEmpty)
            return chosen
        }
        let tab = try await setup.tab()
        try await setup.click(in: tab)
        try await setup.waitForFinished(1)
        let question = try #require(asked)
        #expect(question.name == setup.name)
        #expect(question.window === window)
        #expect(question.announcedFirst)
        #expect(setup.savedNames == ["chosen.bin"])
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
