import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Every web view shares one process pool. WebKit makes a new pool for a configuration left without one, and each
/// pool registers a system power observer, a blocking call on the main thread that slowed every new tab (#653).
@MainActor @Suite(.serialized) struct ProcessPoolTests {
    /// The process pools alive in this process, as WebKit counts them.
    static func livePools() -> Int {
        let pool = NSClassFromString("WKProcessPool") as AnyObject
        return (pool.perform(NSSelectorFromString("_allProcessPoolsForTesting"))?.takeUnretainedValue() as? NSArray)?.count ?? -1
    }

    /// This process's registrations with macOS power management, one per pool's power observer.
    static func powerRegistrations() -> Int {
        let ioreg = Process(), pipe = Pipe()
        ioreg.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        ioreg.arguments = ["-r", "-c", "RootDomainUserClient"]
        ioreg.standardOutput = pipe
        guard (try? ioreg.run()) != nil else { return -1 }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ioreg.waitUntilExit()
        let mine = "\"pid \(ProcessInfo.processInfo.processIdentifier),"
        return output.split(separator: "\n").filter { $0.contains("IOUserClientCreator") && $0.contains(mine) }.count
    }

    private static func pool(of webView: WKWebView) -> AnyObject? {
        webView.configuration.value(forKey: "processPool") as AnyObject?
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// Opens a page's window.open into a tab, as the browser window does with the configuration WebKit hands over.
    private final class Opener: NSObject, WKUIDelegate {
        let spaceID: UUID
        var opened: Tab?
        init(spaceID: UUID) { self.spaceID = spaceID }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            let tab = Tab(url: nil, spaceID: spaceID, configuration: configuration)
            opened = tab
            return tab.ensureWebView()
        }
    }

    /// Ordinary, reopened, private, pop-up, second-profile and extension tabs all use the one pool, and the location
    /// source is on it.
    @Test func everyKindOfTabSharesOnePool() async throws {
        let shared = try #require(WebKitSetup.processPool)
        let pools = Self.livePools()
        // Counted from here: a test before this one may have given its own pool the source.
        let attached = PageLocation.attachedPools - (PageLocation.hasSource(shared) ? 1 : 0)
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        var tabs = (0..<17).map { _ in Tab(url: nil, spaceID: space) }
        let privateTab = Tab(url: nil, spaceID: space)
        privateTab.privateStore = .nonPersistent()
        tabs.append(privateTab)
        manager.adopt(tabs, in: space)
        for tab in tabs { manager.select(tab) }
        var views = tabs.compactMap(\.webView) as [WKWebView]
        #expect(views.count == tabs.count)

        // ⇧⌘T: the reopened tab's new web view.
        let closed = tabs[3]
        manager.close(closed)
        let reopened = try #require(manager.reopenClosedTab(closed.id))
        manager.select(reopened)
        views.append(try #require(reopened.webView))

        // A page's window.open.
        let opener = Opener(spaceID: space)
        let page = try #require(tabs[0].webView)
        page.configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        page.uiDelegate = opener
        _ = try? await page.evaluateJavaScript("window.open('about:blank'); 1")
        #expect(await until { opener.opened?.webView != nil })
        views.append(try #require(opener.opened?.webView))

        // A second profile's page, and an extension's own page.
        let profile = Profile(id: UUID())
        defer { try? FileManager.default.removeItem(at: profile.folder) }
        views.append(WKWebView(frame: .zero, configuration: WebKitSetup.makeConfiguration(for: profile)))
        if #available(macOS 15.4, *) {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pool-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            try Data(#"{"manifest_version":3,"name":"Pool","version":"1.0"}"#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
            let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
            try profile.extensions.controller.load(context)
            defer { try? profile.extensions.controller.unload(context) }
            views.append(WKWebView(frame: .zero, configuration: try #require(context.webViewConfiguration)))
        }

        #expect(views.count >= 20)
        for view in views { #expect(Self.pool(of: view) === shared) }
        #expect(Self.livePools() <= max(pools, 1))
        #expect(PageLocation.hasSource(shared))
        #expect(PageLocation.attachedPools == attached + 1)
        for tab in tabs where tab !== closed { manager.close(tab) }
        manager.close(reopened)
    }

    /// Opening and closing 50 tabs leaves the pools and power registrations as they were, and no tab waits on one.
    @Test func fiftyTabsLeaveNoPoolsOrPowerRegistrations() {
        _ = WebKitSetup.processPool
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        // One warm-up tab, so WebKit's own first-use work isn't counted against the rest.
        let warm = Tab(url: nil, spaceID: space)
        manager.adopt([warm], in: space)
        manager.select(warm)
        let pools = Self.livePools(), registrations = Self.powerRegistrations()
        var slowest: TimeInterval = 0
        for _ in 0..<50 {
            let tab = Tab(url: nil, spaceID: space)
            manager.adopt([tab], in: space)
            let start = Date()
            manager.select(tab)
            slowest = max(slowest, Date().timeIntervalSince(start))
            #expect(tab.webView != nil)
            manager.close(tab)
        }
        manager.close(warm)
        #expect(Self.livePools() <= pools)
        #expect(Self.powerRegistrations() <= registrations)
        #expect(slowest < 1, "a new tab held the main thread for \(slowest)s")
    }
}
