import Foundation
import Network
import Testing
import WebKit
@testable import Zigzag

/// Web pages see no `browser` and no `chrome.runtime`, as in Chrome and Safari, unless an extension lists the site (#551).
@MainActor
struct PageBrowserGlobalTests {
    private static let probe = """
    const frame = frames[0];
    const made = document.body.appendChild(document.createElement('iframe')).contentWindow;
    return [typeof window.browser, typeof (window.chrome && window.chrome.runtime), window.chrome ? Object.keys(window.chrome.runtime).sort().join(',') : '',
            typeof frame.browser, typeof made.browser].join(' ');
    """

    /// `'browser' in window` for the page's first script, now, and the same in its frame.
    private static let named = """
    return [window.early, 'browser' in window, frames[0].early, 'browser' in frames[0]].join(' ');
    """

    @Test func anOrdinaryPageHasNoBrowserWithNoExtensions() async throws {
        let server = try PageTestServer()
        let site = try await server.start()
        defer { server.listener.cancel() }
        let page = try await open(site, controller: WKWebExtensionController(configuration: .nonPersistent()), patterns: [:])
        #expect(try await page.callAsyncJavaScript(Self.probe, contentWorld: .page) as? String == "undefined undefined  undefined undefined")
        #expect(try await page.callAsyncJavaScript(Self.named, contentWorld: .page) as? String == "false false false false")
    }

    @Test func aTabsPageHasNoBrowser() async throws {
        let server = try PageTestServer()
        let site = try await server.start()
        defer { server.listener.cancel() }
        let tab = Tab(url: site, spaceID: UUID())
        defer { tab.close() }
        let page = tab.ensureWebView()
        if page.url == nil { page.load(URLRequest(url: site)) }
        for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        // A tab's page starts more worlds after it starts, and WebKit sets `browser` again for each.
        #expect(try await page.callAsyncJavaScript(Self.probe, contentWorld: .page) as? String == "undefined undefined  undefined undefined")
        // No name at all, as in Chrome and Safari: not for the page's first script, nor later, in a frame too.
        #expect(try await page.callAsyncJavaScript(Self.named, contentWorld: .page) as? String == "false false false false")
        // A page's own global of that name still works.
        #expect(try await page.callAsyncJavaScript("window.browser = { mine: 1 }; return window.browser.mine", contentWorld: .page) as? Int == 1)
    }

    @Test func onlyAListedSiteGetsChromesMessagingAndContentScriptsKeepTheirs() async throws {
        let server = try PageTestServer()
        let site = try await server.start()
        defer { server.listener.cancel() }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"""
            {"manifest_version":3,"name":"Listed","description":"Listed","version":"1.0","host_permissions":["<all_urls>"],
             "externally_connectable":{"matches":["http://127.0.0.1/*"]},
             "content_scripts":[{"matches":["<all_urls>"],"js":["cs.js"],"run_at":"document_start","all_frames":true}]}
            """#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("document.documentElement.dataset.cs = typeof browser.runtime.getURL + ' ' + typeof browser.i18n;".utf8)
            .write(to: folder.appendingPathComponent("cs.js"))
        try Data("<!doctype html><title>page</title>".utf8).write(to: folder.appendingPathComponent("page.html"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        let controller = WKWebExtensionController(configuration: .nonPersistent())
        let context = WKWebExtensionContext(for: ext)
        context.setPermissionStatus(.grantedExplicitly, for: .allURLs())
        try controller.load(context)
        defer { try? controller.unload(context) }
        let patterns = [context.uniqueIdentifier: ["http://127.0.0.1/*"]]

        // The listed site: Chrome's sendMessage and connect, and WebKit's own browser.runtime as in Safari.
        let listed = try await open(site, controller: controller, patterns: patterns)
        // A frame the page makes is about:blank, which no extension lists.
        #expect(try await listed.callAsyncJavaScript(Self.probe, contentWorld: .page) as? String
                == "object object connect,lastError,sendMessage object undefined")
        #expect(try await listed.evaluateJavaScript("document.documentElement.dataset.cs") as? String == "function object")
        // Another site: nothing, while the content script there keeps its whole API.
        let other = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
        let unlisted = try await open(other, controller: controller, patterns: patterns)
        #expect(try await unlisted.callAsyncJavaScript(Self.probe, contentWorld: .page) as? String == "undefined undefined  undefined undefined")
        #expect(try await unlisted.evaluateJavaScript("document.documentElement.dataset.cs") as? String == "function object")

        // The extension's own page keeps everything.
        let configuration = try #require(context.webViewConfiguration)
        configuration.userContentController.addUserScript(PageScripts.chromeRuntime(matching: patterns))
        let own = WKWebView(frame: .zero, configuration: configuration)
        own.load(URLRequest(url: context.baseURL.appendingPathComponent("page.html")))
        for _ in 0..<100 where own.isLoading || own.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await own.evaluateJavaScript("typeof browser.runtime.getURL + ' ' + typeof browser.i18n") as? String == "function object")
    }

    @Test func aSharedSetKeepsOneCopyNamingTheCurrentSites() {
        let controller = WKUserContentController()
        let before = PageScripts.chromeRuntime(matching: [:])
        PageScripts.replaceChromeRuntime(with: before, in: controller)
        PageScripts.replaceChromeRuntime(with: before, in: controller)
        #expect(controller.userScripts.count == 1)
        let after = PageScripts.chromeRuntime(matching: ["abcdefghijklmnopabcdefghijklmnop": ["https://claude.ai/*"]])
        PageScripts.replaceChromeRuntime(with: after, in: controller)
        #expect(controller.userScripts.map(\.source) == [after.source])
    }

    private func open(_ url: URL, controller: WKWebExtensionController, patterns: [String: [String]]) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = WKUserContentController()
        configuration.webExtensionController = controller
        PageScripts.replaceChromeRuntime(with: PageScripts.chromeRuntime(matching: patterns), in: configuration.userContentController)
        let page = WKWebView(frame: .zero, configuration: configuration)
        page.load(URLRequest(url: url))
        for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "page")
        return page
    }
}

/// Serves a page with a frame on 127.0.0.1.
nonisolated private final class PageTestServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.page-browser")

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let queue = queue
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let path = request.components(separatedBy: " ").dropFirst().first ?? "/"
                // The first script of each notes whether it could see a `browser` before anything else ran.
                let early = "<script>window.early = 'browser' in window</script>"
                let body = Data((path == "/frame" ? "<!doctype html>\(early)<title>frame</title>" : "<!doctype html>\(early)<title>page</title><body><iframe src=\"/frame\"></iframe>").utf8)
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
}

/// Nothing a page's own script finds on `window` names Zigzag: Zigzag's page scripts keep what they share out of the
/// page's reach, so a site can't tell Zigzag apart by it (#591).
@MainActor
struct PageZigzagNamesTests {
    /// Every name and symbol the page's window has of its own.
    private static let names = "return [...Object.getOwnPropertyNames(window), ...Object.getOwnPropertySymbols(window).map(String)].sort()"

    @Test func aTabsPageFindsNoZigzagNamesOnWindow() async throws {
        let server = try LocalPageServer { _, _ in
            .init(headers: ["Content-Type": "text/html"], body: Data("<!doctype html><title>page</title><p>Some words</p><input type=password><video></video>".utf8))
        }
        let site = try await server.start()
        defer { server.stop() }
        let bare = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
        bare.load(URLRequest(url: site))
        for _ in 0..<100 where bare.isLoading || bare.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(site)
        let page = tab.ensureWebView()
        for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "page")
        // What Zigzag does in a page later: mute it, find in it.
        tab.setMuted(true)
        _ = await FindMarks.mark("words", in: page)
        try await Task.sleep(for: .milliseconds(500))
        let own = Set(try await page.callAsyncJavaScript(Self.names, contentWorld: .page) as? [String] ?? [])
        let plain = Set(try await bare.callAsyncJavaScript(Self.names, contentWorld: .page) as? [String] ?? [])
        #expect(!own.isEmpty && !plain.isEmpty)
        let added = own.subtracting(plain)
        #expect(added.filter { $0.localizedCaseInsensitiveContains("zigzag") }.isEmpty, "\(added.sorted())")
    }

    private final class Ignored: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}
    }

    /// The scripts only some pages get, loopback calls and passkeys, leave no name either, and Zigzag still reaches them.
    @Test func theLoopbackAndPasskeyScriptsLeaveNoNamesAndStillAnswer() async throws {
        let site = "https://names.test"
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = configuration.userContentController
        controller.add(Ignored(), contentWorld: .page, name: LocalReceiverShim.name)
        controller.addUserScript(WKUserScript(source: LocalReceiverShim.source(for: site), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        controller.addUserScript(Passkeys.requests)
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        page.loadHTMLString("<title>page</title>", baseURL: URL(string: site + "/"))
        for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        let names = try await page.callAsyncJavaScript(Self.names, contentWorld: .page) as? [String] ?? []
        #expect(names.filter { $0.localizedCaseInsensitiveContains("zigzag") }.isEmpty, "\(names)")
        let found = "return [typeof \(PageCalls.find("localReceivers")), typeof \(PageCalls.find("passkeys"))].join(' ')"
        #expect(try await page.callAsyncJavaScript(found, contentWorld: .page) as? String == "function object")
    }

    /// What a page asks with `name in window.webkit.messageHandlers`: not one of the names Zigzag's page-world
    /// handlers used to have, and the names they have now are still there (#804).
    @Test func aTabsPageFindsNoOldZigzagHandlerNames() async throws {
        let server = try LocalPageServer { _, _ in
            .init(headers: ["Content-Type": "text/html"], body: Data("<!doctype html><title>page</title>".utf8))
        }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(site)
        let page = tab.ensureWebView()
        for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "page")
        let old = ["zigzagPageError", "zigzagPageErrorCount", "zigzagExtensionError", "zigzagOpenPopup", "zigzagWebStore",
                   "zigzagPasskeyRequests", "zigzagNotification", "zigzagMediaSession", "zigzagCaptureSound", "zigzagWebRTC",
                   "zigzagFullScreen", "zigzagHistory", "zigzagArchive", "zigzagBookmarks"]
        // The handlers every page's configuration makes, before anything else is turned on for it.
        let now = [PageErrors.messageName, ExtensionPageErrors.messageName, FramedExtensionPopups.messageName,
                   WebStoreButton.messageName, MediaSessionActions.messageName, CaptureSound.messageName,
                   HistoryPage.Bridge.messageName, ArchivePage.Bridge.messageName, BookmarksPage.Bridge.messageName]
        let probe = """
        const h = window.webkit.messageHandlers;
        return [\(Self.list(old)).filter((n) => n in h), \(Self.list(now)).filter((n) => !(n in h))].map((a) => a.join(',')).join('|');
        """
        #expect(try await page.callAsyncJavaScript(probe, contentWorld: .page) as? String == "|")
    }

    /// A page listening for the names the notification answers used to go by hears nothing, asking for them or not.
    @Test func aTabsPageHearsNoOldNotificationEvents() async throws {
        let html = """
        <!doctype html><title>page</title><script>
        window.heard = [];
        for (const state of ['granted', 'denied', 'default']) addEventListener('zigzag-notification-' + state, () => heard.push(state));
        dispatchEvent(new Event('zigzag-notification-ask'));
        </script>
        """
        let server = try LocalPageServer { _, _ in .init(headers: ["Content-Type": "text/html"], body: Data(html.utf8)) }
        let site = try await server.start()
        defer { server.stop() }
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(site)
        let page = tab.ensureWebView()
        for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "page")
        #expect(try await page.callAsyncJavaScript("return heard.join()", contentWorld: .page) as? String == "")
    }

    /// Each page-world handler has a name of its own, made at random, and nothing in it says Zigzag (#804).
    @Test func handlerNamesAreRandomAndDistinct() {
        let names = [PageErrors.messageName, PageErrors.countName, ExtensionPageErrors.messageName,
                     FramedExtensionPopups.messageName, WebStoreButton.messageName, Passkeys.messageName,
                     WebNotifications.messageName, MediaSessionActions.messageName, CaptureSound.messageName,
                     WebRTCProtection.messageName, PageFullScreen.messageName, LocalReceiverShim.name,
                     HistoryPage.Bridge.messageName, ArchivePage.Bridge.messageName, BookmarksPage.Bridge.messageName]
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { !$0.localizedCaseInsensitiveContains("zigzag") })
        #expect(names.allSatisfy { $0.range(of: "^_[0-9a-f]{16}$", options: .regularExpression) != nil }, "\(names)")
        #expect(PageBridgeName.random() != PageBridgeName.random())
    }

    /// Every script that posts to one of those handlers carries the name it has now, so the bridge still answers.
    @Test func scriptsCarryTheirHandlerNames() {
        #expect(PageErrors.script.source.contains("messageHandlers.\(PageErrors.messageName)"))
        #expect(PageErrors.script.source.contains("messageHandlers.\(PageErrors.countName)"))
        #expect(ExtensionPageErrors.script.source.contains("messageHandlers.\(ExtensionPageErrors.messageName)"))
        #expect(ExtensionBridgeScript.differences.contains("messageHandlers.\(FramedExtensionPopups.messageName)"))
        #expect(WebStoreButton.source.contains("messageHandlers.\(WebStoreButton.messageName)"))
        #expect(PageFullScreen.source().contains("messageHandlers.\(PageFullScreen.messageName)"))
        #expect(WebNotifications.pageSource(alwaysDenies: false).contains("messageHandlers.\(WebNotifications.messageName)"))
        #expect(MediaSessionActions.script.source.contains("messageHandlers.\(MediaSessionActions.messageName)"))
        #expect(CaptureSound.script.source.contains("messageHandlers.\(CaptureSound.messageName)"))
        #expect(Passkeys.requests.source.contains("messageHandlers.\(Passkeys.messageName)"))
        #expect(LocalReceiverShim.source(for: "https://names.test").contains("messageHandlers.\(LocalReceiverShim.name)"))
    }

    /// Names as a JavaScript array of strings.
    private static func list(_ names: [String]) -> String { "[" + names.map { "'\($0)'" }.joined(separator: ",") + "]" }
}
