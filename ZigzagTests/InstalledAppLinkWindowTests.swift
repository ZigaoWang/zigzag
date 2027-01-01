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
}
