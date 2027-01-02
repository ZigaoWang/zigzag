import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Tabs asleep as extensions see them, `tabs.discard`, and Firefox's values kept with a tab (#1043); a tab on the page
/// of an extension that isn't loaded; popups, and what a background asleep hears (#1057).
@MainActor @Suite(.serialized)
struct ExtensionTabStateTests {
    private static func manifest(_ permissions: [String], popup: String?, background: Bool, id: String) -> String {
        """
        {"manifest_version":3,"name":"Tab state probe","version":"1.0","permissions":[\(permissions.map { "\"\($0)\"" }.joined(separator: ","))],
         \(popup.map { #""action":{"default_popup":"\#($0)"},"# } ?? "")
         \(background ? #""background":{"service_worker":"bg.js"},"# : "")
         "browser_specific_settings":{"gecko":{"id":"\(id)@zigzag.test"}}}
        """
    }

    /// The extension's files. `counted.html` counts how often it was loaded; `slow.html` too, and takes a while to load.
    private static func write(_ package: URL, permissions: [String], popup: String?, background: String? = nil, id: String = "tab-state") throws {
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let count = "localStorage.loads = Number(localStorage.loads || 0) + 1;"
        var files = ["manifest.json": manifest(permissions, popup: popup, background: background != nil, id: id),
                     "page.html": "<!doctype html><title>page</title>",
                     "counted.html": "<!doctype html><title>counted</title><script src=count.js></script>",
                     "slow.html": "<!doctype html><title>slow</title><script src=slow.js></script>",
                     "count.js": count,
                     "slow.js": "\(count) const start = performance.now(); while (performance.now() - start < 1500);"]
        files["bg.js"] = background
        for (name, text) in files { try Data(text.utf8).write(to: package.appendingPathComponent(name)) }
    }

    /// A profile with one extension of `kind`, with a popup and a background or not, a window on it with four loaded
    /// tabs, and a page of the extension's.
    private func world(_ kind: ExtensionKind, permissions: [String] = ["tabs", "sessions", "storage"], popup: String? = nil, background: String? = nil,
                       packageScheme: String? = nil, prepare: (URL) throws -> Void = { _ in },
                       _ body: (WKWebView, TabManager, [Tab], WKWebExtensionContext, Profile) async throws -> Void) async throws {
        let server = try LocalPageServer { _, path in .html("<!doctype html><title>\(path)</title><p>\(path)</p>") }
        let site = try await server.start()
        defer { server.stop() }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-tab-state-\(UUID().uuidString)")
        let package = folder.appendingPathComponent("Probe", isDirectory: true)
        try Self.write(package, permissions: permissions, popup: popup, background: background)
        try prepare(package)
        ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
        ExtensionStore.forgetWhatWasRead()
        let before = Library.shared.snapshot
        let info = Library.shared.addProfile(name: "Tab state")
        let profile = Profiles.shared.profile(info.id)
        defer {
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            Library.shared.removeProfile(info.id)
            Library.shared.finishedRemovingProfile(info.id)
            Library.shared.restore(before)
            try? FileManager.default.removeItem(at: folder)
        }
        while !profile.extensions.finishedLoading { await Task.yield() }
        let id = ExtensionStore.unpackedID(for: package)
        _ = await ExtensionStore.loadUnpacked(package, in: profile)
        if packageScheme != nil {
            let destination = ExtensionStore.folder(for: id).appendingPathComponent("versions/1.0")
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: package, to: destination)
        }
        ExtensionStore.update(id) {
            $0.kind = kind.rawValue
            if let packageScheme {
                $0.unpackedPath = nil
                $0.pageScheme = packageScheme
            }
        }
        profile.extensions.unload(id)
        _ = await profile.extensions.load(id)
        let context = try #require(profile.extensions.context(for: id))

        let space = Library.shared.addSpace(name: "Tab state", profile: info.id).id
        let controller = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        controller.window?.setFrameOrigin(NSPoint(x: -6000, y: 200))
        let manager = controller.tabManager
        var tabs: [Tab] = []
        for name in ["a", "b", "c", "d"] {
            let tab = manager.newTab(url: site.appendingPathComponent(name), spaceID: space, select: true)
            tabs.append(tab)
            #expect(await until { tab.hasLoadedOnce && tab.webView?.isLoading == false })
        }
        let page = WKWebView(frame: .zero, configuration: try #require(context.webViewConfiguration))
        page.load(URLRequest(url: context.baseURL.appendingPathComponent("page.html")))
        #expect(await until { page.title == "page" && !page.isLoading })
        #expect(context.hasPermission(.tabs) == permissions.contains("tabs"), "granted \(context.grantedPermissions.keys.map(\.rawValue)), kept \(profile.installs.state(id)?.grantedPermissions ?? [])")
        #expect(tabs.first?.url(for: context) != nil)
        try await body(page, manager, tabs, context, profile)
    }

    private func until(_ seconds: Double = 15, _ met: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 50) {
            if met() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return met()
    }

    private func run(_ script: String, in page: WKWebView) async throws -> String {
        try await page.callAsyncJavaScript("try { return JSON.stringify(await (async () => { \(script) })()) ?? 'undefined'; } catch (e) { return 'failed: ' + e.message; }",
                                           in: nil, contentWorld: .page) as? String ?? "nothing"
    }

    private static let byPath = """
        const at = async (p) => {
          const all = await browser.tabs.query({}), found = all.find((t) => (t.url || '').endsWith(p));
          if (!found) throw new Error(`no tab at ${p} in ${JSON.stringify(all)}`);
          return found;
        };
        """

    @Test func aDiscardedTabSleepsAndSaysSo() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { page, manager, tabs, _, _ in
            #expect(try await run("return (await browser.tabs.query({ discarded: true })).length", in: page) == "0")
            #expect(try await run("return (await browser.tabs.query({ discarded: false })).length", in: page) == "4")
            let discarded = try await run("""
                \(Self.byPath)
                globalThis.heard = [];
                browser.tabs.onUpdated.addListener((id, change, tab) => { if (change.discarded !== undefined) heard.push([change.discarded, new URL(tab.url).pathname]); });
                const tab = await browser.tabs.discard((await at('/b')).id);
                return [new URL(tab.url).pathname, tab.discarded, heard];
                """, in: page)
            #expect(discarded == #"["/b",true,[[true,"/b"]]]"#)
            #expect(tabs[1].isAsleep && !tabs[0].isAsleep && !tabs[2].isAsleep)
            #expect(try await run("return (await browser.tabs.query({ discarded: true })).map((t) => new URL(t.url).pathname)", in: page) == #"["/b"]"#)

            // The tab on screen stays, and so does its answer.
            #expect(try await run("\(Self.byPath) const tab = await at('/d'); try { await browser.tabs.discard(tab.id); return 'slept'; } catch (e) { return e.message.replace(/\\d+/, 'N'); }", in: page)
                == #""Cannot discard tab with id: N.""#)
            #expect(!tabs[3].isSuspended)

            // Used last to first: a, then c, then the one on screen.
            #expect(try await run("""
                const all = (await browser.tabs.query({ discarded: false })).sort((x, y) => x.lastAccessed - y.lastAccessed);
                return [all.map((t) => new URL(t.url).pathname), all.every((t) => t.lastAccessed > 1e12 && t.lastAccessed <= Date.now() + 1000)];
                """, in: page) == #"[["/a","/c","/d"],true]"#)
        }
    }

    /// Auto Tab Discard asks for host access but not the tabs permission. Protecting a tab needs neither.
    @Test func anExtensionCanKeepOneTabOutOfAutomaticSleep() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, permissions: ["storage"]) { page, _, tabs, context, _ in
            let protected = try await run("""
                const tab = (await browser.tabs.query({}))[1];
                const heard = [];
                browser.tabs.onUpdated.addListener((id, change) => {
                  if (id === tab.id && change.autoDiscardable !== undefined) heard.push(change.autoDiscardable);
                });
                const result = await browser.tabs.update(tab.id, { autoDiscardable: false });
                await browser.tabs.update(tab.id, { autoDiscardable: false });
                const kept = await browser.tabs.query({ active: false, discarded: false, autoDiscardable: false });
                return [tab.autoDiscardable, result.autoDiscardable, !!result.url, kept.length, kept[0].id === tab.id, heard];
                """, in: page)
            #expect(protected == "[true,false,false,1,true,[false]]")
            #expect(tabs.map(\.autoDiscardable) == [true, false, true, true])

            // Another extension page has its own JavaScript world. It sees the same choice and can undo it.
            let other = WKWebView(frame: .zero, configuration: try #require(context.webViewConfiguration))
            other.load(URLRequest(url: context.baseURL.appendingPathComponent("page.html")))
            #expect(await until { other.title == "page" && !other.isLoading })
            let allowed = try await run("""
                const [tab] = await browser.tabs.query({ autoDiscardable: false });
                const current = await browser.tabs.get(tab.id);
                const changed = await new Promise(resolve => chrome.tabs.update(tab.id, { autoDiscardable: true }, resolve));
                return [current.autoDiscardable, changed.autoDiscardable, (await browser.tabs.query({ autoDiscardable: true })).length];
                """, in: other)
            #expect(allowed == "[false,true,4]")
            #expect(tabs[1].autoDiscardable)
        }
    }

    /// A worker gets the package overlay, while the extension page gets the document-start script.
    /// With only autoDiscardable in the update, WebKit receives an empty set of native changes.
    @Test func aWorkerCanUpdateOnlyAutoDiscardable() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, permissions: ["storage"], background: """
            chrome.runtime.onMessage.addListener((message, sender, reply) => {
              if (!message || message.protect === undefined) return;
              const id = message.protect;
              (async () => {
                const tab = await chrome.tabs.update(id, { autoDiscardable: false });
                return [tab.id === id, tab.autoDiscardable, tab.active];
              })().then(reply, error => reply(error.message));
              return true;
            });
            """) { page, manager, tabs, context, _ in
            try await context.loadBackgroundContent()
            let result = try await run("""
                const { id } = (await chrome.tabs.query({}))[1];
                const answer = await chrome.runtime.sendMessage({ protect: id });
                return [answer, (await chrome.tabs.get(id)).autoDiscardable];
                """, in: page)
            #expect(result == "[[true,false,false],false]")
            #expect(tabs.map(\.autoDiscardable) == [true, false, true, true])
            #expect(manager.selectedTab === tabs[3])
        }
    }

    /// Auto Tab Discard 0.7.8 (#1075) uses a module worker, host access without "tabs", and managed
    /// defaults passed to local storage before scheduling its alarm. Only the four local pages are accessible.
    @Test func aDiscardWorkerCanScheduleAndSuspendBackgroundPages() async throws {
        guard #available(macOS 15.4, *) else { return }
        let worker = """
            const ready = new Promise(resolve => {
              chrome.storage.managed.get({period: 600, mode: 'time-based'}, defaults => {
                chrome.storage.local.get(defaults, resolve);
              });
            }).then(async settings => {
              if (settings.mode !== 'time-based' || !settings.period) return false;
              await chrome.alarms.create('check', {periodInMinutes: settings.period / 180});
              return Boolean(await chrome.alarms.get('check'));
            });
            chrome.runtime.onMessage.addListener((message, sender, reply) => {
              if (message.cmd !== 'discard-window') return;
              (async () => {
                const scheduled = await ready;
                const tabs = await chrome.tabs.query({currentWindow: true, url: '*://*/*', active: false, discarded: false});
                const candidates = tabs.filter(t => t.autoDiscardable);
                await Promise.all(candidates.map(t => chrome.tabs.discard(t.id)));
                return [scheduled, tabs.length, candidates.length];
              })().then(reply, error => reply(error.message));
              return true;
            });
            """
        try await world(.chromium, permissions: ["storage", "alarms"], background: worker, prepare: { package in
            let url = package.appendingPathComponent("manifest.json")
            var manifest = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            manifest["host_permissions"] = ["http://127.0.0.1/*"]
            manifest["background"] = ["page": "background.html", "service_worker": "bg.js", "type": "module"]
            try JSONSerialization.data(withJSONObject: manifest).write(to: url)
            try Data(#"<script type="module" src="bg.js"></script>"#.utf8).write(to: package.appendingPathComponent("background.html"))
        }) { page, manager, tabs, context, _ in
            context.setPermissionStatus(.grantedExplicitly, for: try WKWebExtension.MatchPattern(string: "http://127.0.0.1/*"))
            try await context.loadBackgroundContent()
            let result = try await run("""
                const [first] = await chrome.tabs.query({active: false});
                await chrome.tabs.update(first.id, {autoDiscardable: false});
                return await chrome.runtime.sendMessage({cmd: 'discard-window'});
                """, in: page)
            #expect(result == "[true,3,2]")
            #expect(tabs.map(\.isAsleep) == [false, true, true, false])
            #expect(manager.selectedTab === tabs[3])
        }
    }

    @Test func automaticSleepProtectionStaysInTheSameProfileAndPrivateStore() {
        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Tab protection")
        defer {
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
        }
        let tab = Tab(url: nil, spaceID: library.spaces[0].id)
        tab.autoDiscardable = false
        tab.privateStore = .nonPersistent()
        #expect(tab.autoDiscardable)
        tab.autoDiscardable = false
        tab.settleProfile()
        #expect(!tab.autoDiscardable)
        tab.setSpace(library.addSpace(name: "Other", profile: info.id).id)
        #expect(tab.autoDiscardable)
    }

    @Test func aPendingDiscardRespectsChangesToThePage() throws {
        guard #available(macOS 15.4, *) else { return }
        let name = "PendingDiscard-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let saved = (KeepAwake.defaults, SitePermissions.defaults)
        KeepAwake.defaults = defaults
        SitePermissions.defaults = defaults
        defer {
            (KeepAwake.defaults, SitePermissions.defaults) = saved
            defaults.removeScratchSuite(name)
        }
        let tab = Tab(url: nil, spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        tab.debugShow(URL(string: "https://video.example.com/one")!)
        let automatic = BridgeTabState.discardEligibility(for: tab, automatic: true)
        let named = BridgeTabState.discardEligibility(for: tab, automatic: false)
        #expect(automatic(tab))
        tab.autoDiscardable = false
        #expect(!automatic(tab))
        #expect(named(tab))
        KeepAwake.set(true, for: tab.url)
        #expect(!named(tab))
        KeepAwake.set(false, for: tab.url)
        #expect(named(tab))
        tab.lastSeen += 1
        #expect(!named(tab))
        let beforeNavigation = BridgeTabState.discardEligibility(for: tab, automatic: false)
        #expect(beforeNavigation(tab))
        tab.debugShow(URL(string: "https://video.example.com/two")!)
        #expect(!beforeNavigation(tab))
        let beforePermission = BridgeTabState.discardEligibility(for: tab, automatic: false)
        #expect(beforePermission(tab))
        SitePermissions.setNotifications(true, origin: "https://video.example.com", profile: tab.profile.id)
        #expect(!beforePermission(tab))
    }

    @Test func aProtectedTabCanStillBeDiscardedByName() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { page, _, tabs, _, _ in
            let result = try await run("""
                \(Self.byPath)
                const tab = await at('/a');
                await browser.tabs.update(tab.id, { autoDiscardable: false });
                const picked = await browser.tabs.discard();
                const named = await browser.tabs.discard(tab.id);
                return [picked.id !== tab.id, named.discarded, named.autoDiscardable];
                """, in: page)
            #expect(result == "[true,true,false]")
            #expect(tabs[0].isAsleep)
        }
    }

    /// Heard in an extension page open in a tab, which WebKit sends tab events to.
    @Test func anExtensionHearsATabItPutToSleepWake() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { _, manager, tabs, context, _ in
            let open = manager.newTab(url: context.baseURL.appendingPathComponent("page.html"), spaceID: manager.currentSpaceID, select: true)
            #expect(await until { open.hasLoadedOnce && open.webView?.isLoading == false })
            let page = try #require(open.webView)
            let slept = try await run("""
                \(Self.byPath)
                globalThis.heard = [];
                globalThis.statuses = [];
                browser.tabs.onUpdated.addListener((id, change, tab) => {
                  if (change.status) statuses.push([id, change.status]);
                  if (change.discarded !== undefined) heard.push(change.discarded);
                });
                await browser.tabs.discard((await at('/b')).id);
                return heard;
                """, in: page)
            #expect(slept == "[true]")
            manager.select(tabs[1])
            #expect(await until { tabs[1].webView?.isLoading == false && tabs[1].hasLoadedOnce })
            var heard = ""
            for _ in 0..<100 where !heard.contains("false") {
                heard = try await run("return heard", in: page)
                try await Task.sleep(for: .milliseconds(30))
            }
            let statuses = try await run("return statuses", in: page)
            #expect(heard == "[true,false]", "statuses \(statuses)")
        }
    }

    /// Dragged to another place, with the tabs under it, or pinned: a tab manager's list keeps up (#1057).
    @Test func anExtensionHearsTabsMoveAndArePinned() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { _, manager, tabs, context, _ in
            let open = manager.newTab(url: context.baseURL.appendingPathComponent("page.html"), spaceID: manager.currentSpaceID, select: true)
            #expect(await until { open.hasLoadedOnce && open.webView?.isLoading == false })
            let page = try #require(open.webView)
            _ = try await run("""
                globalThis.names = Object.fromEntries((await browser.tabs.query({})).map((t) => [t.id, new URL(t.url).pathname]));
                globalThis.heard = [];
                browser.tabs.onMoved.addListener((id, { fromIndex, toIndex }) => heard.push([names[id], fromIndex, toIndex]));
                browser.tabs.onUpdated.addListener((id, change) => { if (change.pinned !== undefined) heard.push([names[id], change.pinned]); });
                """, in: page)
            func heard(_ count: Int) async throws -> String {
                var told = ""
                for _ in 0..<100 {
                    told = try await run("return heard.length >= \(count) ? heard.splice(0) : null", in: page)
                    if told != "null" { break }
                    try await Task.sleep(for: .milliseconds(30))
                }
                return told
            }
            let first = try #require(manager.tabsForExtensions.firstIndex { $0 === tabs[0] })
            manager.move(tabs[0], to: first + 3)
            let landed = try #require(manager.tabsForExtensions.firstIndex { $0 === tabs[0] })
            #expect(landed != first)
            #expect(try await heard(1) == #"[["/a",\#(first),\#(landed)]]"#)
            // Put back where it is: nothing moved, nothing to hear.
            manager.move(tabs[0], to: landed)
            tabs[1].bookmarkID = UUID()
            #expect(try await heard(1) == #"[["/b",true]]"#)
            tabs[1].bookmarkID = nil
            #expect(try await heard(1) == #"[["/b",false]]"#)
        }
    }

    /// A tab waiting for its extension to load shows the page once it has; one sent to a site meanwhile stays there (#1057).
    @Test func aTabWaitingForAnExtensionStaysWhereYouSendIt() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { _, _, tabs, context, profile in
            let id = context.uniqueIdentifier, address = context.baseURL.appendingPathComponent("page.html")
            let site = try #require(tabs[0].url)
            // On but not loaded, as just after launch.
            profile.extensions.unload(id)
            let sent = Tab(url: address, spaceID: tabs[0].spaceID)
            defer { sent.close() }
            #expect(!ErrorPage.isComing(in: sent.ensureWebView()))
            sent.load(site, by: .you)
            #expect(await until { sent.hasLoadedOnce && sent.webView?.isLoading == false })
            // Last, as it waits only 6 seconds.
            let waiting = Tab(url: address, spaceID: tabs[0].spaceID)
            defer { waiting.close() }
            #expect(!ErrorPage.isComing(in: waiting.ensureWebView()))
            _ = await profile.extensions.load(id)
            #expect(await until { waiting.webView?.title == "page" })
            #expect(waiting.url == address)
            #expect(sent.url == site && sent.webView?.url == site)
        }
    }

    @Test func thePageOfAnExtensionTurnedOffSaysSoAtOnce() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { _, _, tabs, context, profile in
            let address = context.baseURL.appendingPathComponent("page.html")
            profile.installs.setEnabled(context.uniqueIdentifier, false)
            let tab = Tab(url: address, spaceID: tabs[0].spaceID)
            defer { tab.close() }
            #expect(ErrorPage.isComing(in: tab.ensureWebView()))
        }
    }

    /// The tab in front changes with the space, by a switch or by going to a tab of another space: the extension hears
    /// each, once.
    @Test func anExtensionHearsTheTabYoureOnChangeWithTheSpace() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { _, manager, tabs, context, profile in
            let home = manager.currentSpaceID
            let other = Library.shared.addSpace(name: "Tab state 2", profile: profile.id).id
            let open = manager.newTab(url: context.baseURL.appendingPathComponent("page.html"), spaceID: other, select: true)
            #expect(await until { open.hasLoadedOnce && open.webView?.isLoading == false })
            #expect(manager.currentSpaceID == other)
            let page = try #require(open.webView)
            #expect(try await run("""
                \(Self.byPath)
                globalThis.d = (await at('/d')).id;
                globalThis.heard = [];
                browser.tabs.onActivated.addListener(({ tabId }) => heard.push(tabId === d ? 'd' : 'page'));
                return heard;
                """, in: page) == "[]")
            manager.switchToSpace(home)
            #expect(manager.selectedTab === tabs[3])
            manager.switchToSpace(other)
            manager.select(tabs[3])
            var heard = ""
            for _ in 0..<100 where heard != #"["d","page","d"]"# {
                heard = try await run("return heard", in: page)
                try await Task.sleep(for: .milliseconds(30))
            }
            #expect(heard == #"["d","page","d"]"#)
        }
    }

    /// WebKit leaves a tab's address and title empty on a site the extension can't reach, whatever it may see (#1043).
    @Test(arguments: [true, false])
    func theTabsPermissionTellsAddressesAndNothingElseDoes(allowed: Bool) async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.firefox, permissions: allowed ? ["tabs"] : ["storage"]) { page, manager, _, _, _ in
            let told = try await run("return (await browser.tabs.query({})).map((t) => [t.url && new URL(t.url).pathname, t.title, t.discarded])", in: page)
            let expected = allowed ? #"[["/a","/a",false],["/b","/b",false],["/c","/c",false],["/d","/d",false]]"# : #"[["","",false],["","",false],["","",false],["","",false]]"#
            #expect(told == expected)
            // The tabs that come with a window say the same.
            for windows in ["await browser.windows.getAll({ populate: true })", "[await browser.windows.get(id, { populate: true })]"] {
                let listed = try await run("""
                    const id = (await browser.tabs.query({}))[0].windowId;
                    return (\(windows)).find((w) => w.id === id).tabs.map((t) => [t.url && new URL(t.url).pathname, t.title, t.discarded]);
                    """, in: page)
                #expect(listed == expected, "\(windows)")
            }
            // A second window whose tabs read just the same: told apart by its size, as macOS may move both to one place.
            let second = WindowManager.shared.newWindow(spaceID: manager.currentSpaceID, showCommandBar: false, placement: .behind)
            defer { second.window?.close() }
            let frame = try #require(second.window?.frame)
            second.window?.setFrame(NSRect(x: -4000, y: 200, width: frame.width - 100, height: frame.height), display: false)
            for name in ["e", "f", "g", "h"] {
                _ = second.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/\(name)")!, spaceID: manager.currentSpaceID, select: true)
            }
            let both = try await run("return (await browser.tabs.query({})).map((t) => t.url && new URL(t.url).pathname).sort().join('')", in: page)
            #expect(both == (allowed ? #""/a/b/c/d/e/f/g/h""# : #""""#), "\(both)")
        }
    }

    @Test func aFirefoxPackageKeepsValuesWithATab() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.firefox) { page, _, tabs, context, profile in
            let answers = try await run("""
                \(Self.byPath)
                const a = (await at('/a')).id, b = (await at('/b')).id;
                const before = await browser.sessions.getTabValue(a, 'live');
                await browser.sessions.setTabValue(a, 'live', '1');
                await browser.sessions.setTabValue(b, 'live', { deep: [1, null] });
                await browser.sessions.removeTabValue(b, 'none');
                return [before === undefined, await browser.sessions.getTabValue(a, 'live'), await browser.sessions.getTabValue(b, 'live')];
                """, in: page)
            #expect(answers == #"[true,"1",{"deep":[1,null]}]"#)
            // Kept on disk with the tab's own ID, so it outlives the tab's place, its page and a relaunch.
            profile.extensions.bridge.release(context.uniqueIdentifier)
            tabs[0].suspend(because: "test", chosen: true)
            #expect(await until { tabs[0].isAsleep })
            #expect(try await run("\(Self.byPath) const id = (await at('/a')).id; const kept = await browser.sessions.getTabValue(id, 'live'); await browser.sessions.removeTabValue(id, 'live'); return [kept, await browser.sessions.getTabValue(id, 'live') === undefined];", in: page)
                == #"["1",true]"#)
        }
    }

    /// Chrome has no such calls, and an extension that looks for them must not find them.
    @Test func aChromePackageHasNoTabValues() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium) { page, _, _, _, _ in
            let kind = try await run("return typeof browser.sessions.getTabValue", in: page)
            #expect(kind == #""undefined""#)
        }
    }

    @Test func anEmptyPopupWaitsForItsFirstLayout() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, popup: "late.html", prepare: { folder in
            let html = "<!doctype html><style>body { margin: 0 }</style><body></body>"
            try Data(html.utf8).write(to: folder.appendingPathComponent("late.html"))
        }) { _, manager, tabs, context, profile in
            let controller = try #require(manager.host as? BrowserWindowController)
            let host = profile.extensions
            let button = try #require(host.actions(for: tabs[3]).first { $0.id == context.uniqueIdentifier })
            host.performAction(button, tab: tabs[3], in: controller)
            defer { host.closePopups(in: controller.window) }
            try #require(await until { host.isPopupShown(for: button.id) })
            let popover = try #require(host.lastAction?.popupPopover)
            let page = try #require(host.lastAction?.popupWebView)
            let window = try #require(page.window)
            #expect(window.alphaValue == 0)
            _ = try await page.evaluateJavaScript("""
                document.documentElement.style.width = '500px';
                document.body.style.height = '420px';
                document.body.textContent = 'Settings';
                """)
            #expect(await until { window.alphaValue == 1 && popover.contentSize == NSSize(width: 500, height: 420) })
        }
    }

    @Test func anExtensionPopupKeepsCoveredTabsFromPreviewing() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, popup: "page.html") { _, manager, tabs, context, profile in
            let controller = try #require(manager.host as? BrowserWindowController)
            let window = try #require(controller.window)
            let host = profile.extensions
            manager.select(tabs[0])
            controller.root.layoutSubtreeIfNeeded()
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.row(for: tabs[1]))
            let previews = controller.previews
            previews.debugRow = row
            defer { previews.hide(); previews.debugRow = nil }
            previews.hover(tabs[1], row: row, bookmark: nil)
            try #require(await until { previews.isShowing })

            let button = try #require(host.actions(for: tabs[0]).first { $0.id == context.uniqueIdentifier })
            host.performAction(button, tab: tabs[0], in: controller)
            try #require(await until { host.isPopupShown(for: button.id) })
            #expect(!previews.isShowing)
            previews.hover(tabs[1], row: row, bookmark: nil)
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
            #expect(!previews.isShowing)
            #expect(!previews.isTicking)

            host.closePopups(in: window)
            try #require(await until { !host.isPopupShown(for: button.id) })
            previews.hover(tabs[1], row: row, bookmark: nil)
            #expect(await until { previews.isShowing })
        }
    }

    /// A popup is about the tab it was opened on: another tab coming forward, by a key as by a click, closes it.
    @Test func anExtensionsPopupClosesAsAnotherTabComesForward() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, popup: "page.html") { _, manager, tabs, context, profile in
            let controller = try #require(manager.host as? BrowserWindowController)
            let host = profile.extensions
            manager.select(tabs[0])
            let button = try #require(host.actions(for: tabs[0]).first { $0.id == context.uniqueIdentifier })
            host.performAction(button, tab: tabs[0], in: controller)
            #expect(await until { host.isPopupShown(for: button.id) })
            manager.select(tabs[0])
            #expect(host.isPopupShown(for: button.id), "still on its tab")
            manager.select(tabs[1])
            #expect(await until { !host.isPopupShown(for: button.id) })
        }
    }

    /// WebKit shows a popup once its page has loaded: one still loading at the first look back isn't loaded again.
    @Test func aSlowPopupLoadsOnce() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, popup: "slow.html") { page, manager, tabs, context, profile in
            let controller = try #require(manager.host as? BrowserWindowController)
            let host = profile.extensions
            let button = try #require(host.actions(for: tabs[3]).first { $0.id == context.uniqueIdentifier })
            host.performAction(button, tab: tabs[3], in: controller)
            #expect(await until { host.isPopupShown(for: button.id) })
            #expect(try await run("return localStorage.loads", in: page) == #""1""#)
        }
    }

    @Test func reloadingAnExtensionGivesItsNewWorkerAFreshWake() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, background: "browser.runtime.onMessage.addListener(() => {});") { _, _, _, context, profile in
            let host = profile.extensions, id = context.uniqueIdentifier
            let now = Date()
            #expect(host.storms.wakeBackground(id, now: now))
            #expect(!host.storms.wakeBackground(id, now: now.addingTimeInterval(1)))
            host.unload(id, startingAgain: true)
            #expect(!host.storms.wakeBackground(id, now: now.addingTimeInterval(2)))
            let loaded = await host.loadAgain(id)
            let replacement = try #require(loaded)
            #expect(replacement !== context)
            #expect(host.storms.wakeBackground(id, now: now.addingTimeInterval(3)))
            #expect(!host.storms.wakeBackground(id, now: now.addingTimeInterval(4)))
        }
    }

    /// A password manager can show its popup long before its worker answers. A second load would
    /// disconnect the waiting popup and lose the reply.
    @Test func aShownPopupKeepsItsWorkerConnectionWhileWaiting() async throws {
        guard #available(macOS 15.4, *) else { return }
        let worker = """
        browser.runtime.onConnect.addListener(port => {
          if (port.name !== 'waiting-popup') return;
          port.onMessage.addListener(value => setTimeout(() => port.postMessage(value), 1500));
        });
        """
        let popup = """
        const load = localStorage.loads = String(Number(localStorage.loads || 0) + 1);
        const port = browser.runtime.connect({ name: 'waiting-popup' });
        port.onMessage.addListener(value => { localStorage.answered = value; });
        port.postMessage(load);
        """
        try await world(.chromium, popup: "counted.html", background: worker, prepare: { package in
            try Data(popup.utf8).write(to: package.appendingPathComponent("count.js"))
        }) { page, manager, tabs, context, profile in
            let controller = try #require(manager.host as? BrowserWindowController)
            let host = profile.extensions
            let button = try #require(host.actions(for: tabs[3]).first { $0.id == context.uniqueIdentifier })
            for attempt in 1...2 {
                host.performAction(button, tab: tabs[3], in: controller)
                try #require(await until { host.isPopupShown(for: button.id) })
                let result = try await run("""
                    for (let i = 0; i < 100 && Number(localStorage.answered || 0) < \(attempt); i++)
                      await new Promise(resolve => setTimeout(resolve, 50));
                    return [Number(localStorage.loads), Number(localStorage.answered)];
                    """, in: page)
                #expect(result == "[\(attempt),\(attempt)]")
                host.closePopups(in: controller.window)
                try #require(await until { !host.isPopupShown(for: button.id) })
            }
        }
    }

    /// Both the field script and the popup must match the running worker while an update waits for launch.
    @Test(arguments: [ExtensionOrigin.webKit, ExtensionOrigin.chrome])
    func aWorkerUpdateKeepsThePageAndPopupTogetherUntilRelaunch(scheme: String) async throws {
        guard #available(macOS 15.4, *) else { return }
        func writeVersion(_ version: String, to folder: URL) throws {
            try Self.write(folder, permissions: ["tabs", "storage"], popup: "counted.html")
            let url = folder.appendingPathComponent("manifest.json")
            var manifest = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            manifest["version"] = version
            manifest["background"] = ["service_worker": "worker/main.js", "type": "module"]
            let sites = ["http://127.0.0.1/*"]
            manifest["host_permissions"] = sites
            manifest["content_scripts"] = [["matches": sites, "js": ["field.js"], "run_at": "document_start"]]
            manifest["web_accessible_resources"] = [["matches": sites, "resources": ["inline-\(version).js"]]]
            try JSONSerialization.data(withJSONObject: manifest).write(to: url)
            let worker = folder.appendingPathComponent("worker")
            try FileManager.default.createDirectory(at: worker, withIntermediateDirectories: true)
            let script = """
            import { version } from './chunk-\(version).js';
            browser.runtime.onMessage.addListener((message, sender, reply) => {
              if (message === 'version') reply(version);
            });
            """
            try Data(script.utf8).write(to: worker.appendingPathComponent("main.js"))
            try Data("export const version = '\(version)';".utf8).write(to: worker.appendingPathComponent("chunk-\(version).js"))
            let request = "browser.runtime.sendMessage('version').then(v => "
            let field = """
            const loaded = import(browser.runtime.getURL('/inline-\(version).js'));
            const ready = new Promise(resolve => document.addEventListener('DOMContentLoaded', resolve, {once: true}));
            Promise.all([loaded, ready]).then(([mod]) => mod.check()).then(v => document.title = 'field-' + v)
              .catch(error => document.title = 'failed-' + error.message);
            """
            try Data(field.utf8).write(to: folder.appendingPathComponent("field.js"))
            let inline = "export const check = () => browser.runtime.sendMessage('version');"
            try Data(inline.utf8).write(to: folder.appendingPathComponent("inline-\(version).js"))
            try Data((request + "localStorage.answer = browser.runtime.getManifest().version + ':' + v);").utf8).write(to: folder.appendingPathComponent("count.js"))
        }
        try await world(.chromium, permissions: ["tabs", "storage"], packageScheme: scheme, prepare: { try writeVersion("1.0", to: $0) }) {
            _, manager, tabs, original, profile in
            let id = original.uniqueIdentifier
            let controller = try #require(manager.host as? BrowserWindowController)
            let host = profile.extensions
            let tab = tabs[3]
            let site = try #require(tab.webView)
            let version = "1.0"
            for afterDownload in [false, true] {
                if afterDownload {
                    let folder = ExtensionStore.folder(for: id).appendingPathComponent("download")
                    try writeVersion("2.0", to: folder)
                    let current = try #require(ExtensionStore.package(id))
                    let outcome = await ExtensionStore.finishUpdate((folder, "2.0"), for: id, replacing: current, inUse: false)
                    try #require(outcome == .nextLaunch)
                    #expect(ExtensionStore.package(id)?.nextLaunchVersion == "2.0")
                }
                let context = try #require(host.context(for: id))
                #expect(context.webExtension.version == version)
                #expect(context === original)
                context.setPermissionStatus(.grantedExplicitly, for: try WKWebExtension.MatchPattern(string: "http://127.0.0.1/*"))
                _ = try await site.evaluateJavaScript("document.title = 'waiting'")
                site.reload()
                _ = await until { site.title == "field-\(version)" || site.title?.hasPrefix("failed-") == true }
                #expect(site.title == "field-\(version)")
                let page = WKWebView(frame: .zero, configuration: try #require(context.webViewConfiguration))
                page.load(URLRequest(url: context.baseURL.appendingPathComponent("page.html")))
                try #require(await until { page.title == "page" && !page.isLoading })
                _ = try await page.evaluateJavaScript("localStorage.removeItem('answer')")
                let button = try #require(host.actions(for: tab).first { $0.id == id })
                host.performAction(button, tab: tab, in: controller)
                try #require(await until { host.isPopupShown(for: id) })
                let result = try await run("""
                    for (let i = 0; i < 100 && localStorage.answer !== '\(version):\(version)'; i++)
                      await new Promise(resolve => setTimeout(resolve, 50));
                    return localStorage.answer;
                    """, in: page)
                #expect(result == "\"\(version):\(version)\"")
                host.closePopups(in: controller.window)
                try #require(await until { !host.isPopupShown(for: id) })
            }
            host.unload(id)
            ExtensionStore.forgetWhatWasRead()
            ExtensionStore.activateWorkerUpdates()
            #expect(ExtensionStore.package(id)?.version == "2.0")
            #expect(ExtensionStore.package(id)?.nextLaunchVersion == nil)
            #expect(ExtensionStore.packageDirectory(for: id, version: "1.0") == nil)
        }
    }

    /// The look back at one button's press leaves its popup alone once another button was pressed.
    @Test func anotherExtensionsSlowPopupDoesntReopenTheFirst() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, popup: "counted.html") { page, manager, tabs, context, profile in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-tab-state-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try Self.write(folder, permissions: ["storage"], popup: "slow.html", id: "tab-state-slow")
            _ = await ExtensionStore.loadUnpacked(folder, in: profile)
            let controller = try #require(manager.host as? BrowserWindowController)
            let host = profile.extensions, slowID = ExtensionStore.unpackedID(for: folder)
            let first = try #require(host.actions(for: tabs[3]).first { $0.id == context.uniqueIdentifier })
            let slow = try #require(host.actions(for: tabs[3]).first { $0.id == slowID })
            host.performAction(first, tab: tabs[3], in: controller)
            #expect(await until { host.isPopupShown(for: first.id) })
            host.performAction(slow, tab: tabs[3], in: controller)
            #expect(await until { host.isPopupShown(for: slow.id) })
            #expect(await until { !host.isPopupShown(for: first.id) })
            #expect(try await run("return localStorage.loads", in: page) == #""1""#)
        }
    }

    @Test func aPopupIsAskedForAgainOnlyOnceItsPageHasLoaded() {
        // Nothing loading and nothing shown: WebKit's note that it's up is stale.
        var stale = PopupWait(press: 1, wasLoading: false)
        #expect(stale.delay == 0.8)
        let again = stale.look(isOver: false, isLoading: false)
        #expect(again == .askAgain)
        // Loading, then loaded: one more look for it to come up.
        var slow = PopupWait(press: 1, wasLoading: true)
        var looksAtSlow = [slow.look(isOver: false, isLoading: true), slow.look(isOver: false, isLoading: false)]
        var shown = slow
        let over = shown.look(isOver: true, isLoading: false)
        looksAtSlow.append(slow.look(isOver: false, isLoading: false))
        #expect(looksAtSlow == [.lookAgain, .lookAgain, .askAgain])
        #expect(over == .stop)
        // A page that never finishes is left alone, and not watched forever.
        var stuck = PopupWait(press: 1, wasLoading: true), looks = 1
        while stuck.look(isOver: false, isLoading: true) == .lookAgain, looks < 100 { looks += 1 }
        #expect(stuck.waited >= PopupWait.limit && looks < 30)
    }

    /// A background asleep is started for its notification's click and a download's change, and hears each once, in order.
    /// It isn't for one it stopped listening to.
    @Test func aBackgroundAsleepHearsItsNotificationsAndDownloads() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await world(.chromium, permissions: ["storage", "notifications", "downloads"], background: """
            let last = Promise.resolve();
            const note = (...what) => { last = last.then(async () => {
              const { heard } = await chrome.storage.local.get({ heard: [] });
              await chrome.storage.local.set({ heard: [...heard, what] });
            }); };
            chrome.notifications.onClicked.addListener((id) => note('clicked', id));
            chrome.notifications.onClosed.addListener(function once(id, byUser) {
              chrome.notifications.onClosed.removeListener(once);
              note('closed', id, byUser);
            });
            chrome.downloads.onChanged.addListener((delta) => note('download', delta.id));
            """) { page, _, _, context, profile in
            @MainActor func heard(_ expected: String) async throws -> String {
                var heard = ""
                for _ in 0..<300 where heard != expected {
                    heard = try await run("return (await browser.storage.local.get({ heard: [] })).heard", in: page)
                    try await Task.sleep(for: .milliseconds(30))
                }
                return heard
            }
            let bridge = profile.extensions.bridge, id = context.uniqueIdentifier
            let key = ExtensionNotificationKey(profile: profile.id, extensionID: id, id: "mail").string
            @MainActor func listens() -> Bool {
                ["notifications.onClicked", "notifications.onClosed", "downloads.onChanged"].allSatisfy { bridge.isListened($0, by: id) }
            }
            try await context.loadBackgroundContent()
            #expect(await until { listens() })
            var woken: [String] = []
            bridge.wake = { woken.append($0) }

            bridge.debugHangUp(id)
            BridgeNotifications.answered(key: key, dismissed: false)
            BridgeNotifications.answered(key: key, dismissed: true)
            bridge.emit("downloads.onChanged", [["id": 7]])
            #expect(woken == [id])
            var expected = #"["clicked","mail"],["closed","mail",true],["download",7]"#
            #expect(try await heard("[\(expected)]") == "[\(expected)]")

            // Awake, it hears the next at once, and nothing twice.
            bridge.emit("downloads.onChanged", [["id": 8]])
            expected += #",["download",8]"#
            #expect(try await heard("[\(expected)]") == "[\(expected)]")
            #expect(woken == [id])

            bridge.debugHangUp(id)
            BridgeNotifications.answered(key: key, dismissed: true)
            #expect(woken == [id])
        }
    }

    @Test func tabsAreFoundOnlyWhereItsClearWhichTheyAre() {
        guard #available(macOS 15.4, *) else { return }
        typealias State = BridgeTabState
        let first = [State.Seen(url: "https://a.example/", active: true, pinned: false), State.Seen(url: nil, active: false, pinned: false)]
        let second = [State.Seen(url: "https://a.example/", active: true, pinned: false), State.Seen(url: "https://b.example/", active: false, pinned: true)]
        func hint(_ window: Int, _ index: Int, _ url: String?, active: Bool = false, pinned: Bool = false) -> State.Hint {
            State.Hint(window: window, index: index, url: url, active: active, pinned: pinned)
        }
        func found(_ hints: [State.Hint?]) -> [String] {
            State.places(of: hints, in: [first, second]).map { $0.map { "\($0.window).\($0.index)" } ?? "-" }
        }
        #expect(found([hint(9, 0, "https://a.example/", active: true), hint(9, 1, nil)]) == ["0.0", "0.1"])
        #expect(found([hint(9, 1, "https://b.example/", pinned: true), nil]) == ["1.1", "-"])
        // Both windows show it: not a guess, unless the window's outline says which.
        let both = [hint(9, 0, "https://a.example/", active: true)]
        #expect(found(both) == ["-"])
        let near = State.Outline(left: 40, width: 900, height: 700), far = State.Outline(left: 1200, width: 900, height: 700)
        func placed(_ said: State.Outline, _ outlines: [State.Outline?]) -> String {
            State.places(of: both, in: [first, second], said: [9: said], outlines: outlines)[0].map { "\($0.window).\($0.index)" } ?? "-"
        }
        #expect(placed(far, [near, far]) == "1.0" && placed(near, [near, far]) == "0.0")
        #expect(placed(near, [near, near]) == "-" && placed(near, [nil, far]) == "-")
        #expect(found([hint(9, 5, nil), hint(8, 1, "https://c.example/", pinned: true)]) == ["-", "-"])
    }

    @Test func valuesStayWithinBounds() throws {
        guard #available(macOS 15.4, *) else { return }
        var values = BridgeTabState.Values()
        let ids = (0...BridgeTabState.Values.maxTabs).map { _ in UUID() }
        for id in ids { try values.set("1", for: "live", of: id) }
        #expect(values.tabs.count == BridgeTabState.Values.maxTabs)
        #expect(values[ids[0], "live"] == nil && values[ids[1], "live"] as? String == "1")
        #expect(throws: BridgeError.self) { try values.set(String(repeating: "x", count: BridgeTabState.Values.maxBytes), for: "big", of: ids[1]) }
        let read = BridgeTabState.Values(try #require(values.data))
        #expect(read[ids[1], "live"] as? String == "1" && read.tabs.count == values.tabs.count)
        try values.set(nil, for: "live", of: ids[1])
        #expect(!values.tabs.contains { $0.id == ids[1] })
    }
}
