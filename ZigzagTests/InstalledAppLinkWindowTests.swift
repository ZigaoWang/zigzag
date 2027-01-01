import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Clicked links that open in an installed app's window (#1116): an open window comes forward at the link, and a new
/// one starts at the link left pending for its launch, even straight after the app's previous window closed.
@MainActor
@Suite(.serialized)
struct InstalledAppLinkWindowTests {
    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func scratch() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("InstalledAppLinkWindowTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func withDefaults(_ body: () async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let siteSuite = "zigzag-installed-window-site-\(UUID().uuidString)"
            let linksSuite = "zigzag-installed-window-links-\(UUID().uuidString)"
            let site = try #require(UserDefaults(suiteName: siteSuite))
            let links = try #require(UserDefaults(suiteName: linksSuite))
            let oldSite = SitePermissions.defaults, oldLinks = InstalledAppLinks.defaults
            SitePermissions.defaults = site
            InstalledAppLinks.defaults = links
            defer {
                SitePermissions.defaults = oldSite
                InstalledAppLinks.defaults = oldLinks
                site.removeScratchSuite(siteSuite)
                links.removeScratchSuite(linksSuite)
            }
            try await body()
        }
    }

    /// An app installed from `url`, with a bundle the store recognizes and a launcher stand-in. The caller removes it.
    private func installed(at url: URL, in folder: URL, name: String = "Example") throws -> WebApp {
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        let host = try #require(Bundle.main.bundleIdentifier)
        let app = WebApp(id: WebApps.makeID(url: url, profileID: profile), name: name, url: url, profileID: profile, spaceID: space,
                         bundlePath: folder.appendingPathComponent("\(name).app").path, created: Date())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let launcher = folder.appendingPathComponent("launcher")
        try Data(contentsOf: URL(fileURLWithPath: "/usr/bin/true")).write(to: launcher)
        let icon = try #require(WebAppIcon.render(nil, name: name).flatMap(WebAppIcon.icns(from:)))
        let spec = WebAppBundle.Spec(id: app.id, name: app.name, url: url, host: host, hostPath: Bundle.main.bundlePath, hostTeam: nil,
                                     launcher: launcher, icns: icon, missingHostMessage: "Gone")
        try WebAppBundle.write(spec, to: URL(fileURLWithPath: app.bundlePath, isDirectory: true))
        WebAppStore.shared.save(app)
        return app
    }

    private func cleanUp(_ app: WebApp) {
        WebAppStore.shared.remove(app.id)
        for controller in WebAppWindowController.all where controller.app.id == app.id { controller.window?.close() }
        WebAppWindowController.forgetPendingOpenForTesting()
    }

    @Test func anOpenAppWindowComesForwardAndLoadsTheClickedLinkWithoutAskingAgain() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in
                LocalPageServer.Reply.html("<!doctype html><title>\(path == "/" ? "home" : path)</title>")
            }
            let site = try await server.start()
            defer { server.stop() }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local, in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }

            WebAppWindowController.show(app)
            let controller = try #require(WebAppWindowController.controller(for: app.id))
            #expect(await until { controller.tab.webView?.title == "home" && controller.tab.webView?.isLoading == false })
            controller.window?.orderOut(nil)
            #expect(controller.window?.isVisible == false)

            let target = local.appendingPathComponent("clicked")
            let origin = try #require(SiteOrigin.of(target))
            SitePermissions.setChoice(.allow, for: .installedApp, origin: origin, profile: app.profileID)
            let outcome = await InstalledAppLinks.route(for: app, target: target, source: nil, tab: controller.tab, host: controller, profile: app.profileID)
            #expect(outcome == .open)
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 0)

            InstalledAppLinks.open(app, at: target)
            #expect(controller.window?.isVisible == true)
            #expect(await until { controller.tab.webView?.title == "/clicked" && controller.tab.webView?.isLoading == false })
            #expect(WebAppWindowController.controller(for: app.id) === controller)
            #expect(WebAppWindowController.all.filter { $0.app.id == app.id }.count == 1)
            #expect(!PermissionPrompt.isShowing(in: controller))
        }
    }

    @Test func aPendingLinkStartsANewWindowAtTheClickedLinkEvenAfterTheAppClosed() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in
                LocalPageServer.Reply.html("<!doctype html><title>\(path == "/" ? "home" : path)</title>")
            }
            let site = try await server.start()
            defer { server.stop() }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local, in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }

            WebAppWindowController.show(app)
            let first = try #require(WebAppWindowController.controller(for: app.id))
            #expect(await until { first.tab.webView?.title == "home" && first.tab.webView?.isLoading == false })
            first.window?.close()
            #expect(WebAppWindowController.controller(for: app.id) == nil)

            let target = local.appendingPathComponent("clicked")
            // Pending links expire, and a failed link clears only its own matching entry.
            WebAppWindowController.expectOpen(target, for: "expired")
            #expect(WebAppWindowController.takePendingOpen(for: "expired", now: Date().addingTimeInterval(16)) == nil)
            #expect(WebAppWindowController.debugPendingOpenURL(for: "expired") == nil)
            WebAppWindowController.expectOpen(target, for: app.id)
            WebAppWindowController.discardPendingOpen(local, for: app.id)
            #expect(WebAppWindowController.debugPendingOpenURL(for: app.id) == target)
            WebAppWindowController.discardPendingOpen(target, for: app.id)
            #expect(WebAppWindowController.debugPendingOpenURL(for: app.id) == nil)

            // Straight after the window closed, a link opens a new window at the link, not the leftover small app's home.
            InstalledAppLinks.open(app, at: target)
            let second = try #require(WebAppWindowController.controller(for: app.id))
            #expect(second !== first)
            #expect(second.window?.isVisible == true)
            #expect(await until { second.tab.webView?.title == "/clicked" && second.tab.webView?.isLoading == false })
            #expect(second.tab.url?.path == "/clicked")
            #expect(WebAppWindowController.debugPendingOpenURL(for: app.id) == nil)
        }
    }

    @Test func aStaleLauncherMessageLeavesAPendingLinkForTheNewLauncher() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in
                LocalPageServer.Reply.html("<!doctype html><title>\(path == "/" ? "home" : path)</title>")
            }
            let site = try await server.start()
            defer { server.stop() }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local, in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer {
                cleanUp(app)
                WebAppWindowController.debugSetClosedLaunchers(nil, for: app.id)
            }
            let target = local.appendingPathComponent("clicked")
            WebAppWindowController.debugSetClosedLaunchers([501], for: app.id)
            WebAppWindowController.expectOpen(target, for: app.id)

            // The small app that just went asks once more as it goes: its message doesn't use up the link.
            WebAppWindowController.show(app, from: 501)
            #expect(WebAppWindowController.controller(for: app.id) == nil)
            #expect(WebAppWindowController.debugPendingOpenURL(for: app.id) == target)

            // The new small app's message opens the window at the clicked link.
            WebAppWindowController.show(app, from: 777)
            let controller = try #require(WebAppWindowController.controller(for: app.id))
            #expect(await until { controller.tab.webView?.title == "/clicked" && controller.tab.webView?.isLoading == false })
            #expect(controller.tab.url?.path == "/clicked")
            #expect(WebAppWindowController.debugPendingOpenURL(for: app.id) == nil)
        }
    }

    @Test func aControllerOpenedDuringLaunchWaitStillLoadsTheClickedLink() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in
                LocalPageServer.Reply.html("<!doctype html><title>\(path == "/" ? "home" : path)</title>")
            }
            let site = try await server.start()
            defer { server.stop() }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local, in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }
            let target = local.appendingPathComponent("clicked")

            let running = WebAppInstaller.isLauncherRunning
            defer { WebAppInstaller.isLauncherRunning = running }
            WebAppInstaller.isLauncherRunning = { id in WebAppWindowController.controller(for: id) == nil }

            WebAppInstaller.launch(app, opening: target)
            #expect(WebAppWindowController.controller(for: app.id) == nil)
            // The window appears while launch waits for the previous small app to end.
            WebAppWindowController.show(app)
            let controller = try #require(WebAppWindowController.controller(for: app.id))
            #expect(await until { controller.tab.webView?.title == "/clicked" && controller.tab.webView?.isLoading == false })
            #expect(WebAppWindowController.controller(for: app.id) === controller)
            #expect(WebAppWindowController.all.filter { $0.app.id == app.id }.count == 1)
            #expect(WebAppWindowController.debugPendingOpenURL(for: app.id) == nil)
        }
    }

    // MARK: Browser clicks

    /// WebKit's own Open Link in New Window: the page asks for a new web view, which WebKit doesn't count as clicked.
    final class MenuLink: NSObject {
        let page: BrowserWebView, link: URL
        init(page: BrowserWebView, link: URL) {
            self.page = page
            self.link = link
        }
        @objc func choose() { page.runOwnScript("window.open('\(link.absoluteString)'); 1") }
    }

    private func browser(source: URL, in space: UUID, isPrivate: Bool = false) async throws -> (BrowserWindowController, Tab, BrowserWebView) {
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        let tab = Tab(url: nil, spaceID: space)
        if isPrivate { tab.privateStore = WKWebsiteDataStore.nonPersistent() }
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        _ = tab.load(source)
        let page = tab.ensureWebView()
        #expect(await until { !page.isLoading && page.title == "source" && page.window === controller.window && !page.bounds.isEmpty })
        return (controller, tab, page)
    }

    private func addLink(_ id: String, to url: URL, target: String? = nil, in page: BrowserWebView) async throws {
        let targetPart = target.map { " a.target = '\($0)';" } ?? ""
        let script = "(() => { const a = document.createElement('a'); a.id = '\(id)'; a.href = '\(url.absoluteString)';\(targetPart) a.textContent = '\(id)'; a.style.display = 'block'; a.style.padding = '20px'; document.body.append(a); return 1 })()"
        _ = try await page.evaluateJavaScript(script)
    }

    /// A real left click on the link named `id`, as WebKit needs one to count the navigation as yours.
    private func click(_ id: String, in page: BrowserWebView, modifiers: NSEvent.ModifierFlags = []) async throws {
        let rect = try #require(try await page.callAsyncJavaScript(
            "const r = document.getElementById(linkId).getBoundingClientRect(); return [r.left, r.top, r.width, r.height]",
            arguments: ["linkId": id], in: nil, contentWorld: .page) as? [Double])
        let window = try #require(page.window)
        window.makeFirstResponder(page)
        let point = page.convert(NSPoint(x: rect[0] + rect[2] / 2,
                                         y: page.isFlipped ? rect[1] + rect[3] / 2 : page.bounds.height - rect[1] - rect[3] / 2), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { page.mouseDown(with: event) } else { page.mouseUp(with: event) }
        }
        PageInput.notePress(in: page)
    }

    nonisolated private static func reply(_ path: String) -> LocalPageServer.Reply {
        LocalPageServer.Reply.html("<!doctype html><title>\(path == "/" ? "source" : path)</title>")
    }

    @Test func aPlainBrowserClickOpensAnInstalledAppAtTheClickedLink() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in Self.reply(path) }
            let site = try await server.start()
            defer { server.stop() }
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local.appendingPathComponent("app"), in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }
            InstalledAppLinks.isEnabled = true
            let destination = local.appendingPathComponent("app/opened")
            let (controller, tab, page) = try await browser(source: site, in: Library.shared.spaces[0].id)
            defer {
                controller.window?.close()
                controller.tabManager.invalidate()
            }
            try await addLink("link", to: destination, in: page)
            try await click("link", in: page)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(PermissionPrompt.debugShowing(in: controller)?.hasPrefix("Open in Example?") == true)
            #expect(PermissionPrompt.debugFinish(PermissionAnswer(action: "allow", remember: false, scope: .page), in: controller)?.action == "allow")
            #expect(await until { WebAppWindowController.controller(for: app.id) != nil })
            let opened = try #require(WebAppWindowController.controller(for: app.id))
            #expect(await until { opened.tab.webView?.url?.path == "/app/opened" && opened.tab.webView?.title == "/app/opened" })
            #expect(opened.tab.url?.path == "/app/opened")
            #expect(tab.url?.path == "/")
            #expect(page.title == "source")
            #expect(controller.tabManager.allTabs.count == 1)
            #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 0 })
        }
    }

    @Test func denyLoadsInTheBrowserAndDismissCancelsTheClick() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in Self.reply(path) }
            let site = try await server.start()
            defer { server.stop() }
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local.appendingPathComponent("app"), in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }
            InstalledAppLinks.isEnabled = true
            let destination = local.appendingPathComponent("app/opened")
            let origin = try #require(SiteOrigin.of(destination))
            let (controller, tab, page) = try await browser(source: site, in: Library.shared.spaces[0].id)
            defer {
                controller.window?.close()
                controller.tabManager.invalidate()
            }
            try await addLink("link", to: destination, in: page)
            try await click("link", in: page)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            // Deny for this time loads the link in the browser and keeps nothing for the site.
            #expect(PermissionPrompt.debugSelectScope(.page, in: controller))
            #expect(PermissionPrompt.debugPress("Don’t Allow", in: controller)?.action == "deny")
            #expect(await until { tab.url?.path == "/app/opened" && tab.webView?.title == "/app/opened" })
            #expect(WebAppWindowController.controller(for: app.id) == nil)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: app.profileID) == nil)
            #expect(tab.permissionAnswers.action(key: origin, kind: PermissionSubject.installedApp) == "deny")

            // A fresh page asks again; putting the question off cancels the click and leaves the page as it was.
            let second = controller.tabManager.newTab(url: site, select: true)
            let secondPage = second.ensureWebView()
            #expect(await until { !secondPage.isLoading && secondPage.title == "source" })
            try await addLink("link", to: destination, in: secondPage)
            try await click("link", in: secondPage)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(PermissionPrompt.debugFinish(nil, in: controller) == nil)
            try await Task.sleep(for: .milliseconds(150))
            #expect(second.url?.path == "/")
            #expect(secondPage.title == "source")
            #expect(WebAppWindowController.controller(for: app.id) == nil)
            #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 0 })
        }
    }

    @Test func commandClickAndPrivateWindowLinksStayInTheBrowserWithoutAsking() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in Self.reply(path) }
            let site = try await server.start()
            defer { server.stop() }
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local.appendingPathComponent("app"), in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }
            InstalledAppLinks.isEnabled = true
            let destination = local.appendingPathComponent("app/opened")
            let origin = try #require(SiteOrigin.of(destination))
            let space = Library.shared.spaces[0].id

            // Command-click opens a tab in the browser, not the app, and asks nothing.
            let (controller, tab, page) = try await browser(source: site, in: space)
            defer {
                controller.window?.close()
                controller.tabManager.invalidate()
            }
            try await addLink("link", to: destination, in: page)
            try await click("link", in: page, modifiers: [.command])
            #expect(await until { controller.tabManager.allTabs.count == 2 })
            #expect(await until {
                controller.tabManager.allTabs.contains { $0.webView?.url?.path == "/app/opened" && $0.webView?.title == "/app/opened" }
            })
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 0)
            #expect(WebAppWindowController.controller(for: app.id) == nil)
            #expect(tab.url?.path == "/")

            // A plain click in a private window loads in the browser, not the app, and asks nothing.
            let (privateController, privateTab, privatePage) = try await browser(source: site, in: space, isPrivate: true)
            defer {
                privateController.window?.close()
                privateController.tabManager.invalidate()
            }
            try await addLink("link", to: destination, in: privatePage)
            try await click("link", in: privatePage)
            #expect(await until { privateTab.url?.path == "/app/opened" && privatePage.title == "/app/opened" })
            #expect(!PermissionPrompt.isShowing(in: privateController))
            #expect(PermissionPrompt.questionsWaiting(in: privateController) == 0)
            #expect(WebAppWindowController.controller(for: app.id) == nil)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: app.profileID) == nil)
        }
    }

    @Test func settingsOffKeepsTheLinkInTheBrowserWithoutAsking() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in Self.reply(path) }
            let site = try await server.start()
            defer { server.stop() }
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local.appendingPathComponent("app"), in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }
            #expect(!InstalledAppLinks.isEnabled)
            let destination = local.appendingPathComponent("app/opened")
            let (controller, tab, page) = try await browser(source: site, in: Library.shared.spaces[0].id)
            defer {
                controller.window?.close()
                controller.tabManager.invalidate()
            }
            try await addLink("link", to: destination, in: page)
            try await click("link", in: page)
            #expect(await until { tab.url?.path == "/app/opened" && page.title == "/app/opened" })
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 0)
            #expect(WebAppWindowController.controller(for: app.id) == nil)
        }
    }

    @Test func targetBlankAndContextMenuNewTabStayInTheBrowserWithoutAsking() async throws {
        try await withDefaults {
            let server = try LocalPageServer { _, path in Self.reply(path) }
            let site = try await server.start()
            defer { server.stop() }
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let local = try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
            let dir = scratch()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try installed(at: local.appendingPathComponent("app"), in: dir.appendingPathComponent("Apps", isDirectory: true))
            defer { cleanUp(app) }
            InstalledAppLinks.isEnabled = true
            let destination = local.appendingPathComponent("app/opened")
            let (controller, tab, page) = try await browser(source: site, in: Library.shared.spaces[0].id)
            defer {
                controller.window?.close()
                controller.tabManager.invalidate()
            }

            // A link that opens a new tab stays in the browser, with no question and no app.
            try await addLink("blank", to: destination, target: "_blank", in: page)
            try await click("blank", in: page)
            #expect(await until { controller.tabManager.allTabs.count == 2 })
            #expect(await until {
                controller.tabManager.allTabs.contains { $0.webView?.url?.path == "/app/opened" && $0.webView?.title == "/app/opened" }
            })
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 0)
            #expect(WebAppWindowController.controller(for: app.id) == nil)

            // Open Link in New Tab from the link's menu is a menu disposition, not a plain click.
            controller.tabManager.select(tab)
            try await addLink("menu", to: destination, in: page)
            let choice = MenuLink(page: page, link: destination)
            let original = NSMenuItem(title: "Open Link in New Tab", action: #selector(MenuLink.choose), keyEquivalent: "")
            original.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierOpenLinkInNewWindow")
            original.target = choice
            let menu = NSMenu()
            menu.addItem(original)
            let press = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: page.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                        clickCount: 1, pressure: 1))
            page.willOpenMenu(menu, with: press)
            let item = try #require(menu.items.first { $0.title == "Open Link in New Tab" })
            let action = try #require(item.action)
            withExtendedLifetime(choice) { _ = NSApp.sendAction(action, to: item.target, from: item) }
            #expect(await until { controller.tabManager.allTabs.count == 3 })
            #expect(await until {
                controller.tabManager.allTabs.filter { $0.webView?.url?.path == "/app/opened" }.count == 2
            })
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 0)
            #expect(WebAppWindowController.controller(for: app.id) == nil)
        }
    }
}
