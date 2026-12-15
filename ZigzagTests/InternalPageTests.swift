import AppKit
import Testing
@testable import Zigzag

/// The rules the four internal pages share when opened (#859): their addresses, normal-window requirement, one tab
/// per window across spaces, and Settings' pane.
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
            #expect(page.existingTabScope == .allSpaces)
        }
        #expect(InternalPage.history.reloadsExisting)
        #expect(InternalPage.archive.reloadsExisting)
        #expect(!InternalPage.bookmarks.reloadsExisting)
        #expect(!InternalPage.settings(nil).reloadsExisting)
        #expect(!InternalPage.settings(.privacy).reloadsExisting)
    }

    @Test func openingReusesAPageInAnotherSpace() throws {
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
            _ = page.open(in: controller)
            #expect(manager.allTabs.filter { page.matches($0.url) }.count == 1)
            #expect(manager.allTabs.count == count)
            #expect(manager.selectedTab === existing)
            #expect(manager.currentSpaceID == other)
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

    @Test func aPrivateWindowSendsHistoryToANormalOne() throws {
        let (normal, doneNormal) = BookmarkStoreTests.window()
        defer { doneNormal() }
        let (privateWindow, donePrivate) = BookmarkStoreTests.window(isPrivate: true)
        defer { donePrivate() }
        normal.window?.orderFront(nil)
        HistoryPage.open(in: privateWindow)
        #expect(!privateWindow.tabManager.allTabs.contains { HistoryPage.isHistory($0.url) })
    }

    @Test func settingsKeepsTheAskedPaneWhenItReusesATabInAnotherSpace() throws {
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
        #expect(SettingsPage.isSettings(existing.url))
        #expect(SettingsPage.pane(for: existing.url) == .privacy)
    }
}
