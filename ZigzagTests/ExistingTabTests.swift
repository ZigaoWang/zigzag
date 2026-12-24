import AppKit
import Testing
@testable import Zigzag

/// The open tab the command bar offers to switch to for an address (`TabManager.existingTab`), asked on every key.
@MainActor struct ExistingTabTests {
    private var space: UUID { Library.shared.spaces[0].id }

    private func manager(_ body: (TabManager) throws -> Void) rethrows {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        try body(manager)
    }

    @Test func anOpenTabIsFoundByItsAddress() throws {
        try manager { manager in
            let page = try #require(URL(string: "https://example.com/existing/found"))
            let other = try #require(URL(string: "https://example.com/existing/other"))
            let tab = manager.newTab(url: page, spaceID: space, select: false)
            #expect(manager.existingTab(for: page) === tab)
            // Asked again, as on the next key.
            #expect(manager.existingTab(for: page) === tab)
            #expect(manager.existingTab(for: try #require(URL(string: "http://www.EXAMPLE.com/existing/found/#top"))) === tab)
            #expect(manager.existingTab(for: other) == nil)
            manager.close(tab)
            #expect(manager.existingTab(for: page) == nil)
        }
    }

    /// A tab that went to another page is found by the new address only, after it was asked about at the old one.
    @Test func aTabIsFoundByTheAddressItMovedTo() throws {
        try manager { manager in
            let first = try #require(URL(string: "https://example.com/existing/first"))
            let second = try #require(URL(string: "https://example.com/existing/second"))
            let tab = manager.newTab(url: first, spaceID: space, select: false)
            #expect(manager.existingTab(for: first) === tab)
            tab.debugShow(second)
            #expect(manager.existingTab(for: first) == nil)
            #expect(manager.existingTab(for: second) === tab)
        }
    }

    /// A link to one part of an open page (a message in a web app, a section) goes to that part, never to a tab that's
    /// somewhere else in the page. Port 9 refuses at once, so nothing is fetched.
    @Test func aLinkGoesToThePartOfThePageItNames() throws {
        try manager { manager in
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { controller.window?.close() }
            let page = try #require(URL(string: "http://127.0.0.1:9/existing/mail"))
            let inbox = try #require(URL(string: "http://127.0.0.1:9/existing/mail#inbox"))
            let message = try #require(URL(string: "http://127.0.0.1:9/existing/mail#inbox/7"))
            let tab = manager.newTab(url: inbox, spaceID: space)
            let front = manager.newTab(url: try #require(URL(string: "http://127.0.0.1:9/existing/front")), spaceID: space)
            // No part named: the page's tab, wherever it is in it.
            controller.open(page)
            #expect(manager.selectedTab === tab)
            manager.select(front)
            controller.open(message)
            let opened = try #require(manager.selectedTab)
            #expect(opened !== tab && opened !== front && opened.url == message)
            #expect(tab.url == inbox)
            // Each part again: its own tab.
            controller.open(inbox)
            #expect(manager.selectedTab === tab)
            controller.open(message)
            #expect(manager.selectedTab === opened && manager.currentTabs.count == 3)
        }
    }
}
