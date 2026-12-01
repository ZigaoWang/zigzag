import Foundation
import Testing
@testable import Zigzag

/// `chrome.bookmarks` over the bookmarks library (#630): Chrome's tree, its ids and its changes.
@MainActor
struct BookmarksAPITests {
    private func call(_ fn: String, _ args: [Any] = [], _ tree: inout BookmarkTree) throws -> Any? {
        try BookmarksAPI.call(fn, args: args, in: &tree)
    }

    @Test func theTreeIsTheBarThenOtherBookmarks() throws {
        var tree = BookmarkTree()
        tree.add(.page(URL(string: "https://a.example.com/")!, title: "A"), to: tree.bar)
        let root = try #require((try call("getTree", [], &tree) as? [[String: Any]])?.first)
        let kids = try #require(root["children"] as? [[String: Any]])
        #expect(kids.map { $0["id"] as? String } == ["1", "2"])
        #expect(kids[0]["folderType"] as? String == "bookmarks-bar")
        #expect(kids[1]["folderType"] as? String == "other")
        #expect(kids[0]["title"] as? String == BookmarkStore.barName)
        #expect((kids[0]["children"] as? [[String: Any]])?.first?["url"] as? String == "https://a.example.com/")
    }

    @Test func createUpdateMoveAndRemoveChangeTheLibrary() throws {
        var tree = BookmarkTree()
        let folder = try #require(try call("create", [["parentId": "1", "title": "Work"]], &tree) as? [String: Any])
        let folderID = try #require(folder["id"] as? String)
        let page = try #require(try call("create", [["parentId": folderID, "title": "Docs", "url": "https://docs.example.com/"]], &tree) as? [String: Any])
        let pageID = try #require(page["id"] as? String)
        #expect(page["parentId"] as? String == folderID)
        // Without a parent: Other Bookmarks, as in Chrome.
        let loose = try #require(try call("create", [["title": "Loose", "url": "https://loose.example.com/"]], &tree) as? [String: Any])
        #expect(loose["parentId"] as? String == "2")
        _ = try call("update", [pageID, ["title": "Team docs"]], &tree)
        #expect(tree.allPages.contains { $0.title == "Team docs" })
        _ = try call("move", [pageID, ["parentId": "2", "index": 0]], &tree)
        #expect(tree.children(of: tree.other).first?.title == "Team docs")
        #expect(throws: BridgeError.self) { try self.call("remove", ["1"], &tree) }
        _ = try call("create", [["parentId": folderID, "url": "https://x.example.com/"]], &tree)
        #expect(throws: BridgeError.self) { try self.call("remove", [folderID], &tree) }
        _ = try call("removeTree", [folderID], &tree)
        #expect(tree.children(of: tree.bar).isEmpty)
        #expect(throws: BridgeError.self) { try self.call("create", [["url": "javascript:alert(1)"]], &tree) }
    }

    @Test func searchAndRecentReadTheLibrary() throws {
        var tree = BookmarkTree()
        tree.add(.page(URL(string: "https://swift.org/")!, title: "Swift"), to: tree.bar)
        tree.add(.page(URL(string: "https://rust-lang.org/")!, title: "Rust"), to: tree.other)
        #expect((try call("search", ["swift"], &tree) as? [[String: Any]])?.map { $0["title"] as? String } == ["Swift"])
        #expect((try call("search", [["url": "https://rust-lang.org/"]], &tree) as? [[String: Any]])?.count == 1)
        #expect((try call("getRecent", [5], &tree) as? [[String: Any]])?.count == 2)
    }

    @Test func aChangeIsSeenAsChromeWouldTellIt() {
        var tree = BookmarkTree()
        let before = BookmarksAPI.snapshot(tree)
        let page = BookmarkItem.page(URL(string: "https://a.example.com/")!, title: "A")
        tree.add(page, to: tree.bar)
        let after = BookmarksAPI.snapshot(tree)
        #expect(before[page.id.uuidString] == nil)
        #expect(after[page.id.uuidString]?.parentId == "1")
    }
}
