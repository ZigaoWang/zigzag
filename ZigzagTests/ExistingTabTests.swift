import Foundation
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
}
