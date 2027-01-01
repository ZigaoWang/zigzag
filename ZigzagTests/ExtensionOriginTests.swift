import CryptoKit
import Foundation
import JavaScriptCore
import Testing
import WebKit
@testable import Zigzag

/// Chrome extensions added now are at chrome-extension://<id>/, as in Chrome; those from before stay at
/// webkit-extension://<id>/ with what they stored (#668). Everything an extension does works at either address.
@MainActor
@Suite(.serialized)
struct ExtensionOriginTests {
    /// A store and a profile of the test's own, and a site on this Mac.
    private final class Workspace {
        let folder: URL
        let profile = Profile(id: UUID())
        let server: LocalPageServer
        private(set) var site: URL!
        /// The extension the site's frame-ancestors names, as muse.ai names Muse.
        private let named = Named()
        var framedBy: String {
            get { named.id }
            set { named.id = newValue }
        }

        private nonisolated final class Named: @unchecked Sendable {
            private let lock = NSLock()
            private var value = ""
            var id: String {
                get { lock.withLock { value } }
                set { lock.withLock { value = newValue } }
            }
        }

        init() async throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-ext-origin-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("Extensions"), withIntermediateDirectories: true)
            ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
            ExtensionStore.forgetWhatWasRead()
            let named = named
            server = try LocalPageServer { _, path in
                if path == "/external/start" {
                    return .html("""
                        <!doctype html><script>
                        (async () => {
                          try {
                            const answer = await chrome.runtime.sendMessage('\(named.id)', { ping: 'first frame' });
                            parent.postMessage(answer?.pong || 'missing reply', '*');
                          } catch (error) {
                            parent.postMessage('failed: ' + error.message, '*');
                          }
                        })();
                        </script>
                        """)
                }
                if path == "/external/port" {
                    return .html("""
                        <!doctype html><script>
                        try {
                          const port = chrome.runtime.connect('\(named.id)', { name: 'panel' });
                          const disconnected = () => {
                            parent.postMessage('failed: ' + (chrome.runtime.lastError?.message || 'port disconnected'), '*');
                          };
                          port.onDisconnect.addListener(disconnected);
                          port.onMessage.addListener(answer => {
                            port.onDisconnect.removeListener(disconnected);
                            parent.postMessage(answer?.pong || 'missing reply', '*');
                            port.disconnect();
                          });
                          port.postMessage({ ping: 'first port message' });
                        } catch (error) {
                          parent.postMessage('failed: ' + error.message, '*');
                        }
                        </script>
                        """)
                }
                if path == "/external/check" || path == "/unlisted" {
                    return .html("""
                        <!doctype html><script>
                        parent.postMessage([typeof window.chrome?.runtime?.connect,
                                            typeof window.chrome?.runtime?.sendMessage,
                                            typeof window.chrome?.runtime?.getURL], '*');
                        </script>
                        """)
                }
                if path.hasPrefix("/muse") || path == "/external/ready" {
                    let origin = "chrome-extension://\(named.id)"
                    var reply = LocalPageServer.Reply.html(path == "/external/ready" ? """
                        <!doctype html><script>
                        addEventListener('message', event => {
                          if (event.source !== parent || event.origin !== '\(origin)' || event.data !== 'ack') return;
                          parent.postMessage('confirmed', '\(origin)');
                        });
                        parent.postMessage({ type: 'panel.ready' }, '\(origin)');
                        </script>
                        """ : """
                        <!doctype html><title>muse</title>
                        <script>parent.postMessage({ muse: String(location.ancestorOrigins[0]) }, '*');</script>
                        """)
                    reply.headers["X-Frame-Options"] = "SAMEORIGIN"
                    reply.headers["Content-Security-Policy"] = "frame-ancestors \(origin)"
                    return reply
                }
                return .html("<!doctype html><title>site</title><p>site</p>")
            }
            site = try await server.start()
            while !profile.extensions.finishedLoading { await Task.yield() }
        }

        func cleanUp() {
            server.stop()
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }

        /// The probe extension in a folder of its own, added as Install from Folder does. `legacy`: then moved to
        /// WebKit's address, as an install from before #668 is.
        func addProbe(legacy: Bool, firstFrame: String? = nil) async throws -> WKWebExtensionContext {
            let probe = folder.appendingPathComponent("probe-\(UUID().uuidString.prefix(6))", isDirectory: true)
            try FileManager.default.createDirectory(at: probe, withIntermediateDirectories: true)
            var files = ExtensionOriginTests.probeFiles
            if let firstFrame {
                files["bg.js"] = """
                    chrome.runtime.onMessageExternal.addListener((message, sender, reply) => {
                      reply({ pong: 'received ' + message.ping });
                    });
                    chrome.runtime.onConnectExternal.addListener(port => {
                      if (port.name !== 'panel') return;
                      port.onMessage.addListener(message => port.postMessage({ pong: 'received ' + message.ping }));
                    });
                    """
                files["page.html"] = """
                    <!doctype html><title>waiting</title><script src="page.js"></script>
                    <iframe src="\(site.appendingPathComponent(firstFrame).absoluteString)"></iframe>
                    """
                files["page.js"] = """
                    addEventListener('message', event => {
                      if (event.source === frames[0]) document.title = event.data;
                    });
                    """
            }
            for (name, text) in files { try Data(text.utf8).write(to: probe.appendingPathComponent(name)) }
            let id = ExtensionStore.unpackedID(for: probe)
            framedBy = id
            _ = await ExtensionStore.loadUnpacked(probe, in: profile)
            if legacy {
                ExtensionStore.update(id) { $0.pageScheme = nil }
                profile.extensions.unload(id)
                _ = await profile.extensions.load(id)
            }
            return try #require(profile.extensions.context(for: id))
        }

        /// An extension's page, in its own configuration, as a tab, popup or side panel shows it.
        func open(_ path: String, of context: WKWebExtensionContext) async throws -> WKWebView {
            let page = WKWebView(frame: .zero, configuration: try #require(context.webViewConfiguration))
            page.load(URLRequest(url: context.baseURL.appendingPathComponent(path)))
            for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            #expect(page.title == "page")
            return page
        }

        /// The site, in a page set up as a tab's.
        func openSite() async throws -> WKWebView {
            let page = WKWebView(frame: .zero, configuration: WebKitSetup.makeConfiguration(for: profile))
            page.load(URLRequest(url: site.appendingPathComponent("site")))
            for _ in 0..<100 where page.isLoading || page.title != "site" { try await Task.sleep(for: .milliseconds(50)) }
            return page
        }
    }

    private static let probeFiles: [String: String] = [
        "manifest.json": """
            {"manifest_version":3,"name":"Origin probe","version":"1.0","permissions":["storage"],
             "host_permissions":["http://127.0.0.1/*"],
             "externally_connectable":{"matches":["http://127.0.0.1/external/*"]},
             "background":{"service_worker":"bg.js"},
             "content_scripts":[{"matches":["http://127.0.0.1/*"],"js":["cs.js"],"run_at":"document_end"}],
             "web_accessible_resources":[{"resources":["war.html","war.js"],"matches":["http://127.0.0.1/*"]}]}
            """,
        "bg.js": """
            chrome.runtime.onMessage.addListener((message, sender, reply) => {
              if (!message || !message.who) return;
              reply({ url: sender.url || '', origin: sender.origin || '', own: chrome.runtime.getURL('page.html') });
            });
            """,
        "cs.js": """
            document.documentElement.dataset.base = chrome.runtime.getURL('');
            document.documentElement.dataset.answer = typeof chrome.runtime.sendMessage;
            """,
        "page.html": "<!doctype html><meta charset=utf-8><title>page</title><script src=page.js></script>",
        "page.js": "if (parent !== window) parent.postMessage({ page: location.href }, '*');",
        "war.html": "<!doctype html><meta charset=utf-8><title>war</title><script src=war.js></script>",
        "war.js": "parent.postMessage({ war: location.origin }, '*');",
    ]

    /// Messages a page's frames post to it within a few seconds, after `start` runs.
    private static func heard(in page: WKWebView, after start: String) async throws -> [String] {
        let script = """
            const heard = [];
            addEventListener('message', (event) => heard.push(JSON.stringify(event.data)));
            \(start)
            await new Promise((done) => setTimeout(done, 3000));
            return heard.join('|');
            """
        let answer = try await page.callAsyncJavaScript(script, contentWorld: .page) as? String ?? ""
        return answer.isEmpty ? [] : answer.components(separatedBy: "|")
    }

    /// Every place that tells an extension's page from a site's takes both addresses, and nothing else.
    @Test func everyCheckTakesEitherAddress() throws {
        let id = "jnakhhjmpmoohbjgfccbccfoifnmbdjd"
        for scheme in ["chrome-extension", "webkit-extension"] {
            let page = try #require(URL(string: "\(scheme)://\(id)/panel.html"))
            #expect(ExtensionOrigin.isExtensionURL(page))
            #expect(Tab.isExtensionPage(page))
            #expect(Tab.route(forPageLink: page, from: URL(string: "https://example.com/")) == .refuse)
            #expect(!ExternalLinks.isExternal(page))
            #expect(ErrorPage.kind(of: NSError(domain: NSURLErrorDomain, code: NSURLErrorResourceUnavailable), url: page) == .extensionGone)
            #expect(ErrorPage.siteName(for: page) == nil)
            #expect(MCPSafety.refusal(url: page, isPrivate: false) == .extensionPage)
            #expect(BridgeDownloads.blobOwner(try #require(URL(string: "blob:\(scheme)://\(id)/1234"))) == id)
            let tampermonkey = try #require(URL(string: "\(scheme)://\(ExtensionShims.tampermonkeyID)/ask.html"))
            let violentmonkey = try #require(URL(string: "\(scheme)://\(ExtensionShims.violentmonkeyID)/confirm/index.html"))
            #expect(ExtensionShims.leavesInstallToTampermonkey(ExtensionShims.violentmonkeyID, loading: violentmonkey, tabURL: tampermonkey, tampermonkeyOn: true))
        }
        for other in ["https://example.com/", "moz-extension://\(id)/a.html", "safari-web-extension://\(id)/a.html", "chrome://extensions/", "about:blank"] {
            #expect(!ExtensionOrigin.isExtensionURL(URL(string: other)), "\(other)")
            #expect(BridgeDownloads.blobOwner(try #require(URL(string: "blob:\(other)"))) == nil, "\(other)")
        }
        // In page scripts: only an extension's own page passes.
        let context = try #require(JSContext())
        for (proto, passes) in [("chrome-extension:", true), ("webkit-extension:", true), ("https:", false), ("moz-extension:", false)] {
            context.evaluateScript("var location = { protocol: '\(proto)' };")
            #expect(context.evaluateScript(ExtensionOrigin.pageCheck)?.toBool() == passes, "\(proto)")
        }
    }

    @Test func aNewChromeExtensionIsAtChromesAddressAndOneFromBeforeKeepsWebKits() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let added = try await work.addProbe(legacy: false)
        #expect(added.baseURL.absoluteString == "chrome-extension://\(added.uniqueIdentifier)/")
        #expect(ExtensionStore.package(added.uniqueIdentifier)?.pageScheme == "chrome-extension")
        let before = try await work.addProbe(legacy: true)
        #expect(before.baseURL.absoluteString == "webkit-extension://\(before.uniqueIdentifier)/")
        // Either address, typed or from an extension, opens the page where its extension is.
        for context in [added, before] {
            let id = context.uniqueIdentifier
            for scheme in ["chrome-extension", "webkit-extension"] {
                let url = try #require(URL(string: "\(scheme)://\(id)/page.html?x=1"))
                #expect(Tab.extensionPageAddress(url).absoluteString == "\(context.baseURL.absoluteString)page.html?x=1")
            }
        }
    }

    @Test(arguments: [false, true])
    func pagesMessagingAndContentScriptsWorkAtEitherAddress(legacy: Bool) async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let context = try await work.addProbe(legacy: legacy)
        let base = context.baseURL.absoluteString
        #expect(base.hasPrefix(legacy ? "webkit-extension://" : "chrome-extension://"))
        let page = try await work.open("page.html", of: context)
        // Its own page: its origin and getURL are the extension's address, with Zigzag's layer on it.
        let own = try await page.callAsyncJavaScript("return [location.origin, chrome.runtime.getURL('a.html'), typeof chrome.runtime.sendMessage].join(' ')",
                                                     contentWorld: .page) as? String
        #expect(own == "\(base.dropLast()) \(base)a.html function")
        // The page to its background: the sender is the page, at its own address.
        // Asked again until its background has started.
        var answer: String?
        for _ in 0..<50 {
            answer = try await page.callAsyncJavaScript("return JSON.stringify((await chrome.runtime.sendMessage({ who: 'page' })) || null)", contentWorld: .page) as? String
            if answer != nil, answer != "null" { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let sent = try JSONSerialization.jsonObject(with: Data((answer ?? "{}").utf8), options: .fragmentsAllowed) as? [String: String]
        #expect(sent?["url"] == "\(base)page.html")
        #expect(sent?["own"] == "\(base)page.html")
        if let origin = sent?["origin"], !origin.isEmpty { #expect(origin == String(base.dropLast())) }
        // A content script on a site: runs, with the extension's address and its messaging. (Messages from it
        // need a tab Zigzag knows, which a bare page isn't.)
        let site = try await work.openSite()
        for _ in 0..<100 where (try? await site.evaluateJavaScript("document.documentElement.dataset.answer")) as? String == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(try await site.evaluateJavaScript("document.documentElement.dataset.base") as? String == base)
        #expect(try await site.evaluateJavaScript("document.documentElement.dataset.answer") as? String == "function")
    }

    @Test(arguments: [false, true])
    func aSiteFramesOnlyWebAccessibleResourcesAtEitherAddress(legacy: Bool) async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let context = try await work.addProbe(legacy: legacy)
        let base = context.baseURL.absoluteString
        let site = try await work.openSite()
        let heard = try await Self.heard(in: site, after: """
            for (const name of ['war.html', 'page.html']) {
              const frame = document.createElement('iframe');
              frame.src = '\(base)' + name;
              document.body.appendChild(frame);
            }
            """)
        // The resource it lists for the site shows; its other pages stay its own.
        #expect(heard == [#"{"war":"\#(base.dropLast())"}"#])
        // And the site can't take a tab to its page.
        #expect(Tab.route(forPageLink: context.baseURL.appending(path: "page.html"), from: work.site) == .refuse)
    }

    /// Meta's Muse: its side panel frames muse.ai, which allows only chrome-extension://<id> as its ancestor.
    @Test(arguments: [false, true])
    func aSiteThatAllowsOnlyChromesExtensionLoadsInItsPagesAtChromesAddress(legacy: Bool) async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let context = try await work.addProbe(legacy: legacy)
        let panel = try await work.open("page.html", of: context)
        let heard = try await Self.heard(in: panel, after: """
            const frame = document.createElement('iframe');
            frame.src = '\(work.site.absoluteString)/muse';
            document.body.appendChild(frame);
            """)
        if legacy {
            // At WebKit's address, the site refuses the frame, as it did before.
            #expect(heard.isEmpty)
        } else {
            #expect(heard == [#"{"muse":"chrome-extension://\#(context.uniqueIdentifier)"}"#])
        }
    }

    @available(macOS 15.4, *)
    private func withPanel(firstFrame: String? = nil, isPrivate: Bool = false, _ body: (WKWebView, Workspace, WKWebExtensionContext, ExtensionSidePanelView) async throws -> Void) async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let context = try await work.addProbe(legacy: false, firstFrame: firstFrame)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        if isPrivate { context.hasAccessToPrivateData = true }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: isPrivate)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1200, height: 700))
        defer { controller.window?.close() }
        let bridge = work.profile.extensions.bridge.sidePanel
        _ = try await bridge.call("setOptions", args: [["path": "page.html"]], extensionID: context.uniqueIdentifier)
        try #require(bridge.open(context.uniqueIdentifier, in: controller))
        let panel = try #require(controller.root.sidePanel.webView)
        if firstFrame != nil {
            try #require(bridge.open(context.uniqueIdentifier, in: controller))
            try #require(controller.root.sidePanel.webView === panel)
        }
        try await body(panel, work, context, controller.root.sidePanel)
    }

    @Test func privatePanelDoesNotRegisterANonprivateSender() async throws {
        try await withPanel(isPrivate: true) { view, _, owner, _ in
            let tabs = owner.openTabs.compactMap { $0 as? any WKWebExtensionTab }
            #expect(!tabs.contains { $0.webView?(for: owner) === view })
        }
    }

    @Test func panelSenderIsOnlyVisibleToItsOwnerAndLeavesWithThePanel() async throws {
        try await withPanel { view, work, owner, panel in
            let other = try await work.addProbe(legacy: false)
            let senders = owner.openTabs.compactMap { $0 as? any WKWebExtensionTab }.filter { $0.webView?(for: owner) === view }
            try #require(senders.count == 1)
            let sender = senders[0]
            #expect(sender.webView?(for: other) == nil)
            #expect(!other.openTabs.contains { ($0 as AnyObject) === sender })
            panel.clear()
            #expect(!owner.openTabs.contains { ($0 as AnyObject) === sender })
        }
    }

    /// The first inline script sends before the panel finishes loading, without a retry or a warm-up message (#668).
    @Test(arguments: ["external/start", "external/port"])
    func firstSidePanelFrameReceivesAnExternalReply(path: String) async throws {
        guard #available(macOS 15.4, *) else { return }
        try await withPanel(firstFrame: path) { panel, _, _, _ in
            for _ in 0..<200 {
                if let title = panel.title, title.hasPrefix("received ") || title.hasPrefix("failed: ") || title == "missing reply" { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(panel.title == (path == "external/port" ? "received first port message" : "received first frame"))
        }
    }

    /// Muse keeps its frame inert until it hears panel.ready from that frame and origin (#668).
    /// This tests a site that permits the extension to frame it, without relying on a signed-in account.
    @Test func sidePanelExchangesMessagesWithAnInertFrameAtExactOrigins() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await withPanel { panel, work, _, _ in
            for _ in 0..<100 where panel.isLoading || panel.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            try #require(panel.title == "page")
            let confirmed = try await panel.callAsyncJavaScript("""
                const frame = document.createElement('iframe');
                frame.inert = true;
                frame.src = new URL('/external/ready', '\(work.site.absoluteString)');
                const origin = new URL(frame.src).origin;
                return await new Promise(resolve => {
                  function heard(event) {
                    if (event.source !== frame.contentWindow || event.origin !== origin) return;
                    if (event.data?.type === 'panel.ready') {
                      frame.inert = false;
                      frame.contentWindow.postMessage('ack', origin);
                    } else if (!frame.inert && event.data === 'confirmed') {
                      clearTimeout(timer);
                      resolve(true);
                    }
                  }
                  const timer = setTimeout(() => resolve(false), 3000);
                  addEventListener('message', heard);
                  document.body.appendChild(frame);
                });
                """, contentWorld: .page) as? Bool
            #expect(confirmed == true)
        }
    }

    /// A side panel can embed a site that talks to its extension through Chrome's external messaging API (#668).
    @Test func onlyListedSidePanelFramesGetChromeMessaging() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await withPanel { panel, work, _, _ in
            for _ in 0..<100 where panel.isLoading || panel.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            try #require(panel.title == "page")
            let answer = try await panel.callAsyncJavaScript("""
                async function check(path) {
                  const frame = document.createElement('iframe');
                  const result = new Promise(resolve => {
                    function heard(event) {
                      if (event.source !== frame.contentWindow) return;
                      removeEventListener('message', heard);
                      resolve(event.data.join(' '));
                    }
                    addEventListener('message', heard);
                    setTimeout(() => resolve('timeout'), 3000);
                  });
                  frame.src = new URL(path, '\(work.site.absoluteString)');
                  document.body.appendChild(frame);
                  return await result;
                }
                return [typeof chrome.runtime.getURL, await check('/external/check'), await check('/unlisted')];
                """, contentWorld: .page) as? [String]
            #expect(answer == ["function", "function function undefined", "undefined undefined undefined"])
        }
    }

    // MARK: Installs and updates

    private static let developer = P256.Signing.PrivateKey()

    /// A .crx of the probe at `version`, signed by the test developer.
    private static func crx(_ version: String) throws -> Data {
        var manifest = try #require(try JSONSerialization.jsonObject(with: Data(probeFiles["manifest.json"]!.utf8)) as? [String: Any])
        manifest["version"] = version
        let files = probeFiles.filter { $0.key != "manifest.json" }.mapValues { Data($0.utf8) }
        return try CRXPackageTests.signed(by: developer, publisher: nil, archive: try XPIArchive.xpi(manifest, files: files)).data
    }

    @available(macOS 15.4, *)
    private static func install(_ version: String, in profile: Profile) async throws -> WKWebExtensionContext {
        guard case .success(let prepared) = await ExtensionStore.prepareInstallCRX(data: try crx(version)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard case .success = await ExtensionStore.finishInstall(prepared, in: profile) else { throw CocoaError(.fileWriteUnknown) }
        profile.extensions.unload(prepared.id)
        return try #require(await profile.extensions.load(prepared.id))
    }

    /// What its page stored, in localStorage and chrome.storage.local.
    private static func stored(in page: WKWebView) async throws -> String {
        try await page.callAsyncJavaScript("""
            const { k } = await chrome.storage.local.get('k');
            return (localStorage.getItem('k') || '-') + ' ' + (k || '-');
            """, contentWorld: .page) as? String ?? ""
    }

    @Test func anUpdateKeepsTheAddressAndWhatWasStoredAndAReinstallStartsAtChromesAddress() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        // A file installs at Chrome's address.
        var context = try await Self.install("1.0", in: work.profile)
        let id = context.uniqueIdentifier
        #expect(context.baseURL.scheme == "chrome-extension")
        // An install from before #668, with things stored at WebKit's address.
        ExtensionStore.update(id) { $0.pageScheme = nil }
        work.profile.extensions.unload(id)
        context = try #require(await work.profile.extensions.load(id))
        #expect(context.baseURL.scheme == "webkit-extension")
        var page = try await work.open("page.html", of: context)
        _ = try await page.callAsyncJavaScript("localStorage.setItem('k', 'kept'); await chrome.storage.local.set({ k: 'kept' })", contentWorld: .page)
        #expect(try await Self.stored(in: page) == "kept kept")

        // Its update stays where it was, with what it stored.
        context = try await Self.install("1.1", in: work.profile)
        #expect(context.baseURL.scheme == "webkit-extension")
        #expect(ExtensionStore.package(id)?.version == "1.1")
        page = try await work.open("page.html", of: context)
        #expect(try await Self.stored(in: page) == "kept kept")

        // Removed and added again, it starts afresh at Chrome's address, as a reinstall does in Chrome.
        ExtensionStore.uninstall(id, from: work.profile)
        #expect(ExtensionStore.package(id) == nil)
        await work.profile.extensions.websiteDataRemoval?.value
        context = try await Self.install("1.1", in: work.profile)
        #expect(context.baseURL.scheme == "chrome-extension")
        page = try await work.open("page.html", of: context)
        // What it kept is gone with it, its localStorage too.
        #expect(try await Self.stored(in: page) == "- -")
    }



    // MARK: Removing

    /// What its page kept in localStorage, IndexedDB and chrome.storage.local, "- - -" when nothing.
    private static func kept(in page: WKWebView) async throws -> String {
        try await page.callAsyncJavaScript("""
            const { k } = await chrome.storage.local.get('k');
            const names = (await indexedDB.databases()).map((db) => db.name);
            let value = '-';
            if (names.includes('db')) {
                value = await new Promise((done) => {
                    const open = indexedDB.open('db');
                    open.onsuccess = () => {
                        const read = open.result.transaction('s').objectStore('s').get('k');
                        read.onsuccess = () => { done(read.result || '-'); open.result.close(); };
                        read.onerror = () => done('-');
                    };
                    open.onerror = () => done('-');
                });
            }
            return (localStorage.getItem('k') || '-') + ' ' + value + ' ' + (k || '-');
            """, contentWorld: .page) as? String ?? ""
    }

    /// Has its page keep `value` in all three.
    private static func keep(_ value: String, in page: WKWebView) async throws {
        _ = try await page.callAsyncJavaScript("""
            localStorage.setItem('k', value);
            await chrome.storage.local.set({ k: value });
            await new Promise((done, fail) => {
                const open = indexedDB.open('db', 1);
                open.onupgradeneeded = () => open.result.createObjectStore('s');
                open.onsuccess = () => {
                    const write = open.result.transaction('s', 'readwrite');
                    write.objectStore('s').put(value, 'k');
                    write.oncomplete = () => { open.result.close(); done(); };
                    write.onerror = fail;
                };
                open.onerror = fail;
            });
            """, arguments: ["value": value], contentWorld: .page)
        #expect(try await kept(in: page) == "\(value) \(value) \(value)")
    }

    @Test(arguments: [false, true])
    func removingAnExtensionRemovesWhatItsPagesStored(legacy: Bool) async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        var context = try await Self.install("1.0", in: work.profile)
        let id = context.uniqueIdentifier
        if legacy {
            ExtensionStore.update(id) { $0.pageScheme = nil }
            work.profile.extensions.unload(id)
            context = try #require(await work.profile.extensions.load(id))
            #expect(context.baseURL.scheme == "webkit-extension")
        }
        do {
            // Its page closes with it, as WebKit closes an extension's tabs when it's removed.
            let page = try await work.open("page.html", of: context)
            try await Self.keep("kept", in: page)
        }

        ExtensionStore.uninstall(id, from: work.profile)
        await work.profile.extensions.websiteDataRemoval?.value
        // Nothing of it is left in the store's list either.
        let records = await work.profile.store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        #expect(!records.contains { $0.displayName.contains(id) || $0.displayName.contains("invalid") })

        // Added again, it starts afresh, at either address.
        context = try await Self.install("1.0", in: work.profile)
        var page = try await work.open("page.html", of: context)
        let atChromes = try await Self.kept(in: page)
        #expect(atChromes == "- - -")
        ExtensionStore.update(id) { $0.pageScheme = nil }
        work.profile.extensions.unload(id)
        context = try #require(await work.profile.extensions.load(id))
        page = try await work.open("page.html", of: context)
        let atWebKits = try await Self.kept(in: page)
        #expect(atWebKits == "- - -")
    }

    @Test func anUpdateTurningOffOrAnotherProfileKeepsWhatItsPagesStored() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        let other = Profile(id: UUID())
        defer {
            for id in other.installs.installedIDs { other.extensions.unload(id) }
            try? FileManager.default.removeItem(at: other.folder)
            work.cleanUp()
        }
        while !other.extensions.finishedLoading { await Task.yield() }
        var context = try await Self.install("1.0", in: work.profile)
        let id = context.uniqueIdentifier
        try await Self.keep("mine", in: try await work.open("page.html", of: context))
        let theirs = try await Self.install("1.0", in: other)
        try await Self.keep("theirs", in: try await work.open("page.html", of: theirs))

        // An update keeps it.
        context = try await Self.install("1.1", in: work.profile)
        #expect(ExtensionStore.package(id)?.version == "1.1")
        #expect(try await Self.kept(in: try await work.open("page.html", of: context)) == "mine mine mine")

        // Turned off and on again, it's kept.
        work.profile.installs.setEnabled(id, false)
        #expect(work.profile.extensions.context(for: id) == nil)
        work.profile.installs.setEnabled(id, true)
        context = try #require(await work.profile.extensions.load(id))
        #expect(try await Self.kept(in: try await work.open("page.html", of: context)) == "mine mine mine")

        // Removed from one profile, the other's copy keeps what it stored.
        ExtensionStore.uninstall(id, from: work.profile)
        await work.profile.extensions.websiteDataRemoval?.value
        let still = try #require(await other.extensions.load(id))
        #expect(try await Self.kept(in: try await work.open("page.html", of: still)) == "theirs theirs theirs")
    }

    @Test func firefoxAddOnsStayAtWebKitsAddress() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let manifest: [String: Any] = ["manifest_version": 3, "name": "Fox", "version": "1.0",
                                       "browser_specific_settings": ["gecko": ["id": "fox@example.com"]]]
        guard case .success(let prepared) = await ExtensionStore.prepareInstallXPI(data: try XPIArchive.xpi(manifest)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard case .success = await ExtensionStore.finishInstall(prepared, in: work.profile) else { throw CocoaError(.fileWriteUnknown) }
        #expect(ExtensionStore.package(prepared.id)?.pageScheme == nil)
        let context = try #require(await work.profile.extensions.load(prepared.id))
        #expect(context.baseURL.scheme == "webkit-extension")
    }

    /// A folder's manifest "key" names it as in Chrome; one loaded before by its path keeps that ID.
    @Test func aFolderWithAKeyTakesChromesIDUnlessLoadedBefore() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let key = P256.Signing.PrivateKey().publicKey.derRepresentation
        let expected = CRXPackage.extensionID(Array(SHA256.hash(data: key).prefix(16)))
        func folder(_ name: String) throws -> URL {
            let url = work.folder.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(#"{"manifest_version":3,"name":"Keyed","version":"1.0"}"#.utf8).write(to: url.appendingPathComponent("manifest.json"))
            return url
        }
        // Loaded before the key was read: its path's ID, kept.
        let old = try folder("old")
        let byPath = ExtensionStore.unpackedID(for: old)
        _ = await ExtensionStore.loadUnpacked(old, in: work.profile)
        try Data(#"{"manifest_version":3,"name":"Keyed","version":"1.0","key":"\#(key.base64EncodedString())"}"#.utf8)
            .write(to: old.appendingPathComponent("manifest.json"))
        #expect(ExtensionStore.unpackedID(for: old) == byPath)
        // A new folder with the key: Chrome's ID for it, at Chrome's address.
        let new = try folder("new")
        try Data(#"{"manifest_version":3,"name":"Keyed","version":"1.0","key":"\#(key.base64EncodedString())"}"#.utf8)
            .write(to: new.appendingPathComponent("manifest.json"))
        #expect(ExtensionStore.unpackedID(for: new) == expected)
        _ = await ExtensionStore.loadUnpacked(new, in: work.profile)
        #expect(ExtensionStore.unpackedID(for: new) == expected)
        #expect(work.profile.extensions.context(for: expected)?.baseURL.absoluteString == "chrome-extension://\(expected)/")
        // Another folder with the same key keeps its own path's ID.
        let other = try folder("other")
        try Data(#"{"manifest_version":3,"name":"Keyed","version":"1.0","key":"\#(key.base64EncodedString())"}"#.utf8)
            .write(to: other.appendingPathComponent("manifest.json"))
        #expect(ExtensionStore.unpackedID(for: other) != expected)
    }
}
