import AppKit
import Testing
@testable import Zigzag

/// The rules the four internal pages share when opened (#859): their addresses, normal-window requirement, one tab
/// per space (Settings one per window), and Settings' pane.
@MainActor
@Suite(.serialized)
struct InternalPageTests {
    private static let pages: [InternalPage] = [.history, .archive, .bookmarks, .settings(nil)]

    @Test func eachPageNamesItsAddressAndScheme() {
        for page in Self.pages {
            #expect(page.url.scheme == InternalPage.scheme)
            #expect(page.url.host() == page.host)
            #expect(page.matches(page.url))
            #expect(!page.matches(URL(string: "https://\(page.host).example.com/")))
            #expect(!page.matches(URL(string: "zigzag://elsewhere")))
        }
        #expect(InternalPage.history.url == HistoryPage.url)
        #expect(InternalPage.archive.url == ArchivePage.url)
        #expect(InternalPage.bookmarks.url == BookmarksPage.url)
        #expect(InternalPage.settings(nil).url == SettingsPage.url)
        #expect(InternalPage.settings(.privacy).url == SettingsPage.url(for: .privacy))
        #expect(InternalPage.settings(.privacy).matches(SettingsPage.url(for: .privacy)))
    }

    @Test func everyPageUsesTheSameWindowAndSingletonRules() {
        for page in Self.pages {
            #expect(page.requiresNormalWindow)
            #expect(page.singletonPolicy == .onePerWindow)
        }
        #expect(InternalPage.history.existingTabScope == .currentSpace)
        #expect(InternalPage.archive.existingTabScope == .currentSpace)
        #expect(InternalPage.bookmarks.existingTabScope == .currentSpace)
        #expect(InternalPage.settings(nil).existingTabScope == .allSpaces)
        #expect(InternalPage.history.reloadsExisting)
        #expect(InternalPage.archive.reloadsExisting)
        #expect(!InternalPage.bookmarks.reloadsExisting)
        #expect(!InternalPage.settings(nil).reloadsExisting)
        #expect(!InternalPage.settings(.privacy).reloadsExisting)
    }

    /// History, the Archive and Bookmarks are the space's own: one in another space stays there and this space gets its
    /// own (specs/bookmarks.md); Settings comes forward from wherever it is.
    @Test func onlySettingsIsReusedFromAnotherSpace() throws {
        let snapshot = Library.shared.snapshot
        defer { Library.shared.restore(snapshot) }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager
        let home = manager.currentSpaceID
        let other = Library.shared.addSpace(name: "Other", color: .ink).id
        for page in Self.pages {
            manager.switchToSpace(home)
            let existing = Tab(url: page.url, spaceID: other)
            manager.adopt([existing], in: other)
            let count = manager.allTabs.count
            let opened = page.open(in: controller)
            if case .settings = page {
                #expect(manager.allTabs.count == count)
                #expect(opened === existing)
                #expect(manager.currentSpaceID == other)
            } else {
                #expect(manager.allTabs.filter { page.matches($0.url) }.count == 2)
                #expect(opened !== existing && opened?.spaceID == home)
                #expect(manager.currentSpaceID == home)
                if let opened { manager.close(opened) }
            }
            manager.close(existing)
        }
    }

    @Test func openingWithNoneOpenCreatesOneTabAtThePagesAddress() throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        for page in Self.pages {
            _ = page.open(in: controller)
            #expect(controller.tabManager.allTabs.filter { page.matches($0.url) }.count == 1)
            #expect(controller.tabManager.selectedTab?.url == page.url)
        }
    }

    /// The space's color changes with History open, in front or in a space you've left: the page takes it at once, in
    /// light and in dark (#1057).
    @Test func anOpenPageTakesItsSpacesNewColor() async throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager, home = manager.currentSpaceID
        let tab = try #require(InternalPage.history.open(in: controller)), page = tab.ensureWebView()
        func mark() async -> String { await (try? page.evaluateJavaScript("getComputedStyle(document.documentElement).getPropertyValue('--mark').trim()") as? String) ?? "" }
        func becomes(_ test: (String) -> Bool) async -> String {
            for _ in 0..<200 {
                let now = await mark()
                if test(now) { return now }
                try? await Task.sleep(for: .milliseconds(25))
            }
            return await mark()
        }
        let first = await becomes { !$0.isEmpty }
        #expect(!first.isEmpty)
        // Neither is Zigzag's own blue, the wordmark's color in a sky or gray space.
        let colors: [SpaceColor] = [.fern, .coral].filter { $0 != Library.shared.space(home)?.color }
        Library.shared.setColor(try #require(colors.first), for: home)
        let second = await becomes { $0 != first }
        #expect(second != first)
        manager.switchToSpace(Library.shared.addSpace(name: "Other", color: .ink).id)
        Library.shared.setColor(.ink, for: home)
        #expect(await becomes { $0 != second } != second)
    }

    /// Nothing can load a source tab's text again, so the tab keeps it: through Reload, sleep, Duplicate and ⇧⌘T, until
    /// it goes to a real page.
    @Test func aSourceTabKeepsItsText() async throws {
        let server = try LocalPageServer { _, path in .html(path == "/next" ? "<title>Next</title><p>Next</p>" : "<title>Page</title><p id='mark'>Text</p>") }
        let site = try await server.start()
        defer { server.stop() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager
        func waits(_ test: () async throws -> Bool) async throws -> Bool {
            for _ in 0..<300 {
                if try await test() { return true }
                try await Task.sleep(for: .milliseconds(20))
            }
            return false
        }
        func shows(_ tab: Tab) async throws -> Bool {
            try await waits { (try? await tab.webView?.evaluateJavaScript("document.body.textContent") as? String)?.contains("<p id=\"mark\">Text</p>") == true }
        }
        let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.viewSource(_:)), keyEquivalent: "")
        let page = manager.newTab(url: site)
        #expect(try await waits { page.webView?.title == "Page" })
        #expect(controller.validateMenuItem(item))
        controller.viewSource(nil)
        #expect(try await waits { manager.selectedTab !== page })
        let source = try #require(manager.selectedTab)
        #expect(try await shows(source))
        #expect(!controller.validateMenuItem(item))

        _ = try await source.webView?.evaluateJavaScript("document.body.textContent = ''; 0")
        source.reload()
        #expect(try await shows(source))

        manager.select(page)
        source.suspend(chosen: true)
        #expect(try await waits { source.webView == nil })
        manager.select(source)
        #expect(try await shows(source))

        controller.duplicate(source)
        let copy = try #require(manager.selectedTab)
        #expect(copy !== source)
        #expect(try await shows(copy))

        manager.close(copy)
        let back = try #require(manager.reopenClosedTab(copy.id))
        #expect(try await shows(back))

        back.load(site.appending(path: "next"))
        #expect(try await waits { back.webView?.title == "Next" })
        #expect(back.writtenPage == nil)
    }

    @Test func aPrivateWindowSendsHistoryToANormalOne() throws {
        let (privateWindow, donePrivate) = BookmarkStoreTests.window(isPrivate: true)
        defer { donePrivate() }
        let normal = WindowManager.shared.newWindow(showCommandBar: false, placement: .behind)
        defer { normal.window?.close() }
        normal.window?.orderFront(nil)
        HistoryPage.open(in: privateWindow)
        #expect(HistoryPage.isHistory(normal.tabManager.selectedTab?.url))
        #expect(!privateWindow.tabManager.allTabs.contains { HistoryPage.isHistory($0.url) })
    }

    @Test func settingsKeepsTheAskedPaneWhenItReusesATabInAnotherSpace() async throws {
        let snapshot = Library.shared.snapshot
        defer { Library.shared.restore(snapshot) }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager
        let home = manager.currentSpaceID
        let other = Library.shared.addSpace(name: "Other", color: .ink).id
        manager.switchToSpace(home)
        let existing = Tab(url: SettingsPage.url(for: .general), spaceID: other)
        manager.adopt([existing], in: other)
        let opened = InternalPage.settings(.privacy).open(in: controller)
        #expect(opened === existing)
        #expect(manager.currentSpaceID == other)
        // Settings is drawn once its tab is shown; the pane asked for is the one it shows.
        controller.root.layoutSubtreeIfNeeded()
        let start = Date()
        while existing.settingsView?.pane != .privacy, Date().timeIntervalSince(start) < 10 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(SettingsPage.isSettings(existing.url))
        #expect(existing.settingsView?.pane == .privacy, "\(String(describing: existing.url))")
    }
}
