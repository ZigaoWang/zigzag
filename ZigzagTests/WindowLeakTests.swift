import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A closed window frees everything it held: its controller, window, views, tabs' manager and pages. Windows left alive
/// stay in `NSApp.windows`, which AppKit walks on every event, so later tests in the same process run slower.
@MainActor
@Suite(.serialized)
struct WindowLeakTests {
    /// A watched object, held weakly.
    final class Watched {
        let name: String
        weak var object: AnyObject?
        init(_ name: String, _ object: AnyObject?) { self.name = name; self.object = object }
    }

    nonisolated private static let page = "<title>Page</title><body style='background:#2f6d5a'><h1>page</h1><p>text to find</p>"

    /// Lets the main queue run a few turns deep.
    private func settle() async {
        for _ in 0..<3 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in DispatchQueue.main.async { done.resume() } }
        }
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func waitUntilLoaded(_ tab: Tab) async {
        _ = await until(15) { tab.webView != nil && tab.webView?.isLoading == false && tab.webView?.url != nil }
    }

    /// What a window holds, to watch after it closes.
    private func watch(_ controller: BrowserWindowController) -> [Watched] {
        var watched = [Watched("BrowserWindowController", controller), Watched("window", controller.window),
                       Watched("SidebarView", controller.sidebar), Watched("BrowserRootView", controller.root),
                       Watched("favorites grid", controller.sidebar.favorites), Watched("pinned grid", controller.sidebar.pinnedTiles),
                       Watched("TabManager", controller.tabManager)]
        for (i, tab) in controller.tabManager.allTabs.enumerated() { watched.append(Watched("WKWebView \(i)", tab.webView)) }
        return watched
    }

    /// Opens a window as ⌘N does with two local pages, lets `use` do something in it, closes it with `close`, and
    /// expects everything it held to be freed.
    private func expectFreed(_ what: String, close: Close,
                             use: (BrowserWindowController) async throws -> Void = { _ in }) async throws {
        let server = try LocalPageServer { _, _ in .html(Self.page) }
        defer { server.stop() }
        let address = try await server.start()
        let watched = try await openUseAndClose(address, close: close, use: use)
        try await expectGone(watched, what)
    }

    enum Close { case commandW, closeButton, shiftCommandW }

    private func openUseAndClose(_ address: URL, close: Close,
                                 use: (BrowserWindowController) async throws -> Void) async throws -> [Watched] {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        let controller = windows.newWindow(url: address.appendingPathComponent("one"), showCommandBar: false, placement: .behind)
        let second = controller.tabManager.newTab(url: address.appendingPathComponent("two"), select: true)
        for tab in controller.tabManager.allTabs { await waitUntilLoaded(tab) }
        #expect(second.webView != nil)
        try await use(controller)
        await settle()
        let watched = watch(controller)
        let window = try #require(controller.window)
        switch close {
        case .commandW:
            // ⌘W on each tab, then on the empty window.
            for _ in 0..<6 where window.isVisible { controller.closeTab(nil); await settle() }
        case .closeButton: window.standardWindowButton(.closeButton)?.performClick(nil)
        case .shiftCommandW: window.performClose(nil)
        }
        await settle()
        #expect(!window.isVisible)
        #expect(!windows.controllers.contains { $0 === controller })
        return watched
    }

    /// Waits for every watched object to go, and names those that stay.
    private func expectGone(_ watched: [Watched], _ what: String) async throws {
        let gone = await until(5) {
            autoreleasepool {}
            return watched.allSatisfy { $0.object == nil }
        }
        let left = watched.filter { $0.object != nil }.map(\.name)
        #expect(gone, "\(what): still alive after closing: \(left.joined(separator: ", "))")
    }

    // MARK: Closing

    @Test func commandWOnEveryTabFreesTheWindow() async throws {
        try await expectFreed("⌘W", close: .commandW)
    }

    @Test func theCloseButtonFreesTheWindow() async throws {
        try await expectFreed("close button", close: .closeButton)
    }

    @Test func shiftCommandWFreesTheWindow() async throws {
        try await expectFreed("⇧⌘W", close: .shiftCommandW)
    }

    // MARK: After using its parts

    @Test func aWindowLeftOpenAMoment() async throws {
        try await expectFreed("open a moment", close: .shiftCommandW) { _ in
            try await Task.sleep(for: .milliseconds(600))
        }
    }

    @Test func theTabOverview() async throws {
        try await expectFreed("tab overview", close: .shiftCommandW) { controller in
            controller.desk.show()
            try await Task.sleep(for: .milliseconds(600))
        }
    }

    @Test func siteControls() async throws {
        try await expectFreed("Site Controls", close: .shiftCommandW) { controller in
            SitePanel.toggle(in: controller, from: controller.sidebar.address)
            try await Task.sleep(for: .milliseconds(400))
            #expect(SitePanel.isOpen(in: controller.window))
        }
    }

    @Test func theSpaceEditor() async throws {
        try await expectFreed("space editor", close: .shiftCommandW) { controller in
            SpaceEditorPanel.toggle(spaceID: controller.tabManager.currentSpaceID, in: controller)
            try await Task.sleep(for: .milliseconds(400))
            #expect(SpaceEditorPanel.current != nil)
        }
    }

    @Test func theFindBar() async throws {
        try await expectFreed("find bar", close: .shiftCommandW) { controller in
            controller.showFindBar(nil)
            try await Task.sleep(for: .milliseconds(300))
            #expect(controller.findBar.isVisible)
        }
    }

    @Test func aSplitView() async throws {
        try await expectFreed("split view", close: .shiftCommandW) { controller in
            let tabs = controller.tabManager.allTabs
            controller.tabManager.makeSplit(tabs[0], with: tabs[1])
            try await Task.sleep(for: .milliseconds(400))
            #expect(controller.tabManager.split(for: tabs[0]) != nil)
        }
    }

    /// What ⌘Z would take back goes with the window.
    @Test func aPinnedTab() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try await expectFreed("a pinned tab", close: .shiftCommandW) { controller in
            controller.move(.tab(controller.tabManager.allTabs[0].id), to: .pinned)
            try await Task.sleep(for: .milliseconds(300))
            #expect(controller.sidebarUndo.canUndo)
        }
    }

    @Test func aZigzagMini() async throws {
        try await expectFreed("Zigzag Mini", close: .shiftCommandW) { controller in
            let tab = try #require(controller.tabManager.selectedTab)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: controller, by: .page)
            try await Task.sleep(for: .milliseconds(400))
            mini.window?.close()
            await settle()
        }
    }

    @Test func theEdgeSidebar() async throws {
        defer {
            EdgeSidebar.debugHoldsOpen = false
            EdgeSidebar.debugPointer = nil
        }
        try await expectFreed("edge sidebar", close: .shiftCommandW) { controller in
            EdgeSidebar.debugHoldsOpen = true
            EdgeSidebar.debugPointer = NSPoint(x: -100_000, y: -100_000)
            let visible = NSRect(x: 0, y: 0, width: 1440, height: 875)
            EdgeSidebar.shared.show(on: .init(frame: visible, visibleFrame: visible), for: controller)
            try await Task.sleep(for: .milliseconds(400))
            EdgeSidebar.shared.hide(animated: false)
            await settle()
        }
    }

    @Test(arguments: [true, false]) func theMiniPlayer(docked: Bool) async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach(defaults.removeObject)
        MiniPlayer.docks = docked
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        setenv("ZIGZAG_MINI_ANY", "1", 1)
        defer { unsetenv("ZIGZAG_MINI_ANY") }
        let watched = try await playAndClose()
        try await expectGone(watched, docked ? "docked mini player" : "floating mini player")
    }

    private func playAndClose() async throws -> [Watched] {
        let session = try await LongVideoSessionTests.Session()
        let other = session.manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
        session.manager.select(session.tab)
        #expect(await until(4) { PageVideos.shared.playing(in: session.webView, any: true) != nil })
        session.manager.select(other)
        let player = session.controller.miniPlayer
        #expect(await until(4) { player.holds(session.tab) && player.debugShowsLive })
        let watched = watch(session.controller) + [Watched("MiniPlayer", player)]
        session.close()
        await settle()
        return watched
    }
}
