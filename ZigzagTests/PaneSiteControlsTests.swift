import AppKit
import Testing
@testable import Zigzag

/// Site Controls in a split is about one pane's page: the pane whose strip it opened from, or the pane you're in from
/// the sidebar, never the group's first (#160).
@MainActor struct PaneSiteControlsTests {
    private func group(_ count: Int) -> (TabManager, [Tab])? {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<count).map { _ in manager.newTab(url: nil, spaceID: space, select: false) }
        let shape = count == 2 ? TileShape(regions: [.left, .right]) : TileShape(regions: [.left, .topRight, .bottomRight])
        guard let pair = TabManager.SplitPair(ids: tabs.map(\.id), shape: shape) else { return nil }
        manager.restoreSplit(pair)
        manager.select(tabs[0])
        return (manager, tabs)
    }

    @Test func fromAPaneItIsThatPanesPage() {
        for count in [2, 3] {
            guard let (manager, tabs) = group(count) else { Issue.record("no group"); return }
            defer { tabs.forEach { $0.close() }; manager.invalidate() }
            for (i, tab) in tabs.enumerated().reversed() {
                #expect(manager.siteControlsTab(from: tab) === tab, "pane \(i) of \(count)")
                // That pane is the one you're in now, as a click in it makes it.
                #expect(manager.selectedTab === tab)
                #expect(manager.split(for: tab) != nil)
            }
        }
    }

    @Test func fromTheSidebarItIsThePaneYouAreIn() {
        guard let (manager, tabs) = group(3) else { Issue.record("no group"); return }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        manager.select(tabs[2])
        #expect(manager.siteControlsTab() === tabs[2])
        manager.select(tabs[1])
        #expect(manager.siteControlsTab() === tabs[1])
        #expect(manager.siteControlsTab() !== tabs[0])
    }

    @Test func aClosedPaneChangesNothing() {
        guard let (manager, tabs) = group(3) else { Issue.record("no group"); return }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        manager.select(tabs[1])
        tabs[2].close()
        #expect(manager.siteControlsTab(from: tabs[2]) === tabs[1])
    }

    /// The page in the pane you're not in turns Zigzag away as too old: its notice opens that page's panel, not the one
    /// for the pane you're in, and with a panel already open it still opens it.
    @Test func aPagesNoticeOpensItsOwnControls() async throws {
        let server = try LocalPageServer { _, path in
            guard path == "/old" else { return .html("<!doctype html><title>page</title>") }
            var refusal = LocalPageServer.Reply.html("<!doctype html><title>old</title>Your browser is not supported.")
            refusal.status = "403 Forbidden"
            return refusal
        }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let here = Tab(url: site, spaceID: space), refused = Tab(url: site.appendingPathComponent("old"), spaceID: space)
        manager.adopt([here, refused], in: space)
        manager.makeSplit(here, with: refused)
        manager.select(here)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer {
            SitePanel.closeCurrent()
            controller.window?.close()
        }
        func notice() -> ToastView? { controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing } }
        #expect(await until { notice()?.actionButton.isHidden == false })
        #expect(manager.selectedTab === here)
        // Its button takes nothing in the notice's first half second.
        #expect(await until {
            notice()?.actionButton.onClick?(NSEvent())
            return SitePanel.isOpen(in: controller.window)
        })
        #expect(SitePanel.shown?.describes(refused) == true)
        #expect(manager.selectedTab === refused)

        controller.showSiteControls(about: here)
        #expect(SitePanel.isOpen(in: controller.window))
        #expect(SitePanel.shown?.describes(here) == true)
        #expect(manager.selectedTab === here)

        // Made shorter and narrower under it, the window keeps all of it in reach.
        let panel = try #require(SitePanel.shown), window = try #require(controller.window)
        window.setFrame(NSRect(x: 100, y: 100, width: 700, height: 420), display: false)
        window.layoutIfNeeded()
        let room = controller.root.overlay.bounds
        #expect(panel.frame.maxX <= room.maxX && panel.frame.maxY <= room.maxY, "\(panel.frame) in \(room)")
    }

    private func until(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<250 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    // MARK: The strip

    @Test func theButtonSitsInTheAddressWhileThereIsRoom() {
        #expect(PaneAddressView.showsButton(width: 200, fitting: 300, hasText: true))
        // Cut to a few letters: it goes into ⋯, leaving the address its room.
        #expect(!PaneAddressView.showsButton(width: 80, fitting: 300, hasText: true))
        #expect(!PaneAddressView.showsButton(width: 200, fitting: 300, hasText: false))
        // An address shown whole always has room for it.
        let address = PaneAddressView()
        address.text = "example.com"
        #expect(PaneAddressView.showsButton(width: address.fittingWidth, fitting: address.fittingWidth, hasText: true))
    }

    @Test func aNarrowStripMovesItIntoMore() {
        let header = PaneHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: PaneHeaderView.height))
        let space = Library.shared.spaces[0].id
        let tab = Tab(url: URL(string: "https://example.com/some/long/path/to/a/page")!, spaceID: space)
        header.show(tab)
        header.layoutSubtreeIfNeeded()
        header.address.layoutSubtreeIfNeeded()
        #expect(header.address.showsSiteControls)
        header.frame.size.width = 120
        header.layoutSubtreeIfNeeded()
        header.address.layoutSubtreeIfNeeded()
        #expect(!header.address.showsSiteControls)
        #expect(!header.more.isHidden)
    }
}
