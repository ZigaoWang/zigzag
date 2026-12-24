import AppKit
import Testing
@testable import Zigzag

/// A folder's stored place on the page line: pinning, unpinning, removing, importing and a live folder's refresh all
/// shift the pages around it, and the folder must keep the row the drop gave it.
@MainActor
struct FolderRankTests {
    /// A new space with pages A to E and a folder F holding D, put between B and C as a drop would. The library is
    /// restored after.
    private func inSpace(_ body: (UUID, [String: UUID], UUID) throws -> Void) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Rank \(UUID().uuidString)").id
        var ids: [String: UUID] = [:]
        for title in ["A", "B", "C", "D", "E"] {
            ids[title] = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/rank/\(title)")!,
                                                                title: title, to: space)).id
        }
        let folder = try #require(Library.shared.addFolder(named: "F", with: [ids["D"]!], in: space))
        // Dropped between B and C, as a drag does: the folder gets a place on the page line.
        let drop = SidebarDrop(section: .bookmarks, index: 2, folder: nil,
                               place: .gap(above: .bookmark(ids["B"]!), below: .bookmark(ids["C"]!), depth: 0))
        #expect(Library.shared.movePinned(.folder(folder.id), to: drop, in: space))
        try body(space, ids, folder.id)
    }

    /// The rows the sidebar draws, a folder's name in brackets.
    private func rows(_ space: UUID) -> [String] {
        guard let info = Library.shared.space(space) else { return [] }
        let shown = SidebarListView.pinnedRows(bookmarks: info.bookmarks.map(\.id), folders: info.folders ?? [],
                                               riders: [], current: nil, isOpen: { _ in false })
        let pages = Dictionary(info.bookmarks.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let folders = Dictionary((info.folders ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return shown.rows.map { item in
            switch item {
            case .folder(let id): return "[\(folders[id] ?? "?")]"
            case .bookmark(let id): return pages[id] ?? "?"
            default: return "?"
            }
        }
    }

    /// F still sits between B and C, with D under the folder.
    private func expectTheSameRow(_ space: UUID) throws {
        let rows = rows(space)
        let at = try #require(rows.firstIndex(of: "[F]"), "\(rows)")
        #expect(rows[at - 1] == "B", "\(rows)")
        #expect(rows[at + 1] == "D", "\(rows)")
        #expect(rows[at + 2] == "C", "\(rows)")
    }

    @Test func pinningAPageAboveAndBelowKeepsAFolderOnItsRow() throws {
        try inSpace { space, _, _ in
            try expectTheSameRow(space)
            // A page pinned above pushes every place down one, so the folder stays between the same pages.
            _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/rank/above")!, title: "Above", to: space, at: 0)
            try expectTheSameRow(space)
            #expect(rows(space).first == "Above")
            // A page pinned below leaves the places above it alone.
            _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/rank/below")!, title: "Below", to: space)
            try expectTheSameRow(space)
            #expect(rows(space).last == "Below")
        }
    }

    @Test func unpinningAPageAboveKeepsAFolderOnItsRow() throws {
        try inSpace { space, ids, _ in
            Library.shared.removeBookmark(try #require(ids["A"]))
            #expect(rows(space).first == "B")
            try expectTheSameRow(space)
        }
    }

    @Test func closingAPageAboveKeepsAFolderOnItsRow() throws {
        try inSpace { space, ids, folder in
            // The page leaves Pinned, as closing a pinned page's row does before it unloads.
            let rank = try #require(Library.shared.folder(folder)?.rank)
            Library.shared.detachBookmark(try #require(ids["A"]))
            #expect(Library.shared.folder(folder)?.rank == rank - 1)
            try expectTheSameRow(space)
        }
    }

    @Test func importingPagesBelowKeepsAFolderAtTheEnd() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        // Three pages and an empty folder with a place after the last of them and before the next one.
        var space = SpaceInfo(name: "Rank import \(UUID().uuidString)", color: .sky)
        space.bookmarks = ["A", "B", "C"].map { title in
            Bookmark(url: URL(string: "http://127.0.0.1:9/rank/\(title)")!, title: title)
        }
        var last = BookmarkFolder(name: "Last")
        last.rank = 3.5
        space.folders = [last]
        var contents = Library.shared.contents
        contents.spaces = [space]
        Library.shared.replaceContents(contents)
        #expect(rows(space.id) == ["A", "B", "C", "[Last]"], "\(rows(space.id))")
        // The import adds pages at the end, above the folder: its place moves past them.
        Library.shared.appendBookmarks([(URL(string: "http://127.0.0.1:9/rank/1")!, "1"),
                                        (URL(string: "http://127.0.0.1:9/rank/2")!, "2")], to: space.id)
        #expect(rows(space.id) == ["A", "B", "C", "1", "2", "[Last]"], "\(rows(space.id))")
    }

    /// A space with A, folders G and H, B, folder F holding C, and D, every folder at a place of its own. G's and H's
    /// are numbers that adding and taking 1 rounds. The library is restored after.
    private func inPlacedSpace(_ body: (UUID, [String: UUID]) throws -> Void) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var space = SpaceInfo(name: "Rank undo \(UUID().uuidString)", color: .sky)
        space.bookmarks = ["A", "B", "C", "D"].map { title in
            Bookmark(url: URL(string: "http://127.0.0.1:9/rank/\(title)")!, title: title)
        }
        space.folders = [("G", 1.0 / 3), ("H", 2.0 / 3), ("F", 1.5)].map { name, rank in
            var folder = BookmarkFolder(name: name)
            folder.rank = rank
            return folder
        }
        space.folders?[2].bookmarkIDs = [space.bookmarks[2].id]
        var contents = Library.shared.contents
        contents.spaces = [space]
        Library.shared.replaceContents(contents)
        try #require(rows(space.id) == ["A", "[G]", "[H]", "B", "[F]", "C", "D"], "\(rows(space.id))")
        try body(space.id, Dictionary(space.bookmarks.map { ($0.title, $0.id) }, uniquingKeysWith: { a, _ in a }))
    }

    /// ⌘Z after removing pinned pages: the pages and every folder are on the rows they had, the library as it was, so
    /// the step before undoes too.
    @Test(arguments: [["A"], ["B"], ["C"], ["D"], ["A", "B"], ["A", "C", "D"], ["A", "B", "C", "D"]])
    func pagesPutBackLeaveEveryFolderOnItsRow(_ removed: [String]) throws {
        try inPlacedSpace { space, ids in
            let before = Library.shared.snapshot, was = rows(space)
            Library.shared.removeBookmarks(try removed.map { try #require(ids[$0]) })
            try #require(Library.shared.snapshot != before)
            Library.shared.putBack(before, removedBy: Library.shared.snapshot)
            #expect(rows(space) == was, "\(rows(space))")
            #expect(Library.shared.snapshot == before)
        }
    }

    /// A page pinned at the top since stays there, and the one put back is still on its side of each folder.
    @Test func aPagePutBackAfterAnotherWasPinnedKeepsItsSideOfAFolder() throws {
        try inPlacedSpace { space, ids in
            let before = Library.shared.snapshot
            Library.shared.removeBookmark(try #require(ids["B"]))
            let after = Library.shared.snapshot
            _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/rank/above")!, title: "Above", to: space, at: 0)
            Library.shared.putBack(before, removedBy: after)
            #expect(rows(space) == ["Above", "A", "[G]", "[H]", "B", "[F]", "C", "D"], "\(rows(space))")
        }
    }

    /// ⌘Z after Delete Live Folder: its pages come back above F, and F stays on its row.
    @Test func aLiveFolderPutBackKeepsOtherFoldersOnTheirRow() throws {
        try inSpace { space, _, _ in
            let live = try #require(Library.shared.addLiveFolder(named: "Feed", source: .feed(URL(string: "https://example.com/feed")!),
                                                                 limit: 10, namedByFeed: false, in: space))
            Library.shared.setLiveItems(["l1", "l2", "l3"].map { key in
                LiveItem(key: key, url: URL(string: "https://example.com/\(key)")!, title: key.uppercased(), bookmarkID: UUID())
            }, ofFolder: live.id)
            let before = Library.shared.snapshot, was = rows(space)
            try expectTheSameRow(space)
            Library.shared.removeFolder(live.id)
            try expectTheSameRow(space)
            Library.shared.putBack(before, removedBy: Library.shared.snapshot)
            #expect(rows(space) == was, "\(rows(space))")
            #expect(Library.shared.snapshot == before)
        }
    }

    /// An empty folder dropped at the gap above R6, inside Reading, lands between R5 and R6. The place transaction
    /// sets its rank on the page line, and the row after it is still R6.
    @Test func anEmptyFolderDroppedBelowR5LandsBetweenR5AndR6() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Drop \(UUID().uuidString)").id
        var ids: [String: UUID] = [:]
        for i in 1...8 {
            ids["R\(i)"] = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/drop/r\(i)")!,
                                                                    title: "R\(i)", to: space)).id
        }
        let reading = try #require(Library.shared.addFolder(named: "Reading", with: (1...8).map { ids["R\($0)"]! }, in: space))
        let empty = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space))
        let drop = SidebarDrop(section: .bookmarks, index: 5, folder: reading.id,
                               place: .gap(above: .bookmark(ids["R5"]!), below: .bookmark(ids["R6"]!), depth: 1))
        #expect(Library.shared.movePinned(.folder(empty.id), to: drop, in: space))
        #expect(rows(space) == ["[Reading]", "R1", "R2", "R3", "R4", "R5", "[New Folder]", "R6", "R7", "R8"], "\(rows(space))")
    }

    /// The same drop with the empty folder inside Work, as the manual test has it. The old parent must not change
    /// where the place transaction puts the row.
    @Test func anEmptyFolderInsideWorkDroppedBelowR5LandsBetweenR5AndR6() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Drop inside \(UUID().uuidString)").id
        var ids: [String: UUID] = [:]
        for title in ["A", "B", "C", "D", "E", "F"] {
            ids[title] = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/drop2/\(title)")!,
                                                                  title: title, to: space)).id
        }
        for i in 1...12 {
            ids["R\(i)"] = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/drop2/r\(i)")!,
                                                                    title: "R\(i)", to: space)).id
        }
        let work = try #require(Library.shared.addFolder(named: "Work", with: [ids["A"]!, ids["E"]!], in: space))
        _ = try #require(Library.shared.addFolder(named: "Docs", with: [ids["B"]!, ids["C"]!], in: space, parent: work.id))
        _ = try #require(Library.shared.addFolder(named: "Old", with: [ids["D"]!], in: space, parent: work.id))
        let reading = try #require(Library.shared.addFolder(named: "Reading", with: (1...12).map { ids["R\($0)"]! }, in: space))
        let empty = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space, parent: work.id))
        let drop = SidebarDrop(section: .bookmarks, index: 11, folder: reading.id,
                               place: .gap(above: .bookmark(ids["R5"]!), below: .bookmark(ids["R6"]!), depth: 1))
        #expect(Library.shared.movePinned(.folder(empty.id), to: drop, in: space))
        let rows = rows(space)
        let at = try #require(rows.firstIndex(of: "[New Folder]"), "\(rows)")
        #expect(rows[at - 1] == "R5", "\(rows)")
        #expect(rows[at + 1] == "R6", "\(rows)")
    }

    @Test func aLiveFoldersRefreshKeepsOtherFoldersOnTheirRow() throws {
        try inSpace { space, _, _ in
            // A live folder at the top of the pins: its pages are put in at the top, above F.
            let live = try #require(Library.shared.addLiveFolder(named: "Feed",
                                                                 source: .feed(URL(string: "https://example.com/feed")!),
                                                                 limit: 10, namedByFeed: false, in: space))
            func items(_ keys: [String]) -> [LiveItem] {
                keys.map { LiveItem(key: $0, url: URL(string: "https://example.com/\($0)")!, title: $0.uppercased(), bookmarkID: UUID()) }
            }
            Library.shared.setLiveItems(items(["l1", "l2"]), ofFolder: live.id)
            // Two pages went in above F's pages: its place moved with them.
            let at = try #require(rows(space).firstIndex(of: "[F]"), "\(rows(space))")
            #expect(rows(space)[at + 1] == "D")
            #expect(rows(space)[at + 2] == "C")
            #expect(rows(space).prefix(3) == ["[Feed]", "L1", "L2"])
            Library.shared.setLiveItems(items(["l1", "l2", "l3"]), ofFolder: live.id)
            let more = try #require(rows(space).firstIndex(of: "[F]"), "\(rows(space))")
            #expect(rows(space)[more + 1] == "D")
            #expect(rows(space)[more + 2] == "C")
            Library.shared.setLiveItems(items(["l1"]), ofFolder: live.id)
            let fewer = try #require(rows(space).firstIndex(of: "[F]"), "\(rows(space))")
            #expect(rows(space)[fewer + 1] == "D")
            #expect(rows(space)[fewer + 2] == "C")
        }
    }
}
