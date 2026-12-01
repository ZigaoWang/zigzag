import AppKit
import Testing
@testable import Zigzag

/// Bookmarks brought in from other browsers and files, and out as a file (#630).
@MainActor @Suite(.serialized)
struct BookmarkImportTests {
    static func titles(_ tree: BookmarkTree, in folder: UUID) -> [String] { tree.children(of: folder).map(\.title) }

    @Test func theChoicesAreTheBrowsersThenAFile() {
        // Every browser the Import window finds with bookmarks, by its name.
        let sources = BookmarkExchange.sources()
        let found = ImportCoordinator.detectedSources().filter { $0.offers.contains(.bookmarks) }
        #expect(sources.map(\.name) == found.map(\.name))
    }

    @Test func aBrowsersBarComesToTheBarAndTheRestToOther() throws {
        let root = try ChromeProfilesImportTests.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let browser = ChromeProfilesImportTests.chrome.only("Default", named: "Personal")
        let pages = ChromiumImporter.read(browser, [.bookmarks], in: root).bookmarks.map(BookmarkExchange.Incoming.init)
        #expect(pages.allSatisfy { $0.onBar })
        var tree = BookmarkTree()
        let added = BookmarkExchange.merge(pages + [.init(url: URL(string: "https://elsewhere.example.com/")!, title: "Elsewhere", folders: ["Later"])], into: &tree)
        #expect(added == pages.count + 1)
        #expect(Self.titles(tree, in: tree.bar) == ["Recipes", "Trips"])
        let trips = try #require(tree.children(of: tree.bar).first { $0.title == "Trips" })
        #expect(Self.titles(tree, in: trips.id) == ["Map"])
        let later = try #require(tree.children(of: tree.other).first)
        #expect(later.title == "Later" && Self.titles(tree, in: later.id) == ["Elsewhere"])
    }

    @Test func importingAgainAddsNothingTwice() {
        let pages: [BookmarkExchange.Incoming] = [
            .init(url: URL(string: "https://a.example.com/")!, title: "A", onBar: true),
            .init(url: URL(string: "https://b.example.com/x")!, title: "B", folders: ["Work"]),
        ]
        var tree = BookmarkTree()
        #expect(BookmarkExchange.merge(pages, into: &tree) == 2)
        // The same pages again, one written a little differently: nothing comes.
        let again = pages + [.init(url: URL(string: "http://www.a.example.com")!, title: "A again", onBar: true)]
        #expect(BookmarkExchange.merge(again, into: &tree) == 0)
        #expect(tree.allPages.count == 2)
        #expect(tree.folders.count == 3)
    }

    @Test func arcsSpacesComeAsFolders() throws {
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = [Bookmark(url: URL(string: "https://docs.example.com/")!, title: "Docs"),
                           Bookmark(url: URL(string: "https://mail.example.com/")!, title: "Mail")]
        space.folders = [BookmarkFolder(name: "Team", bookmarkIDs: [space.bookmarks[1].id])]
        var sidebar = ArcImporter.Sidebar()
        sidebar.spaces = [space]
        sidebar.favorites = [Bookmark(url: URL(string: "https://news.example.com/")!, title: "News")]
        let pages = BookmarkExchange.arcPages(sidebar)
        var tree = BookmarkTree()
        BookmarkExchange.merge(pages, into: &tree)
        let names = Self.titles(tree, in: tree.other)
        #expect(names.count == 2 && names.contains("Work"))
        let work = try #require(tree.children(of: tree.other).first { $0.title == "Work" })
        #expect(tree.pages(in: work.id).map(\.title) == ["Docs", "Mail"])
        #expect(tree.children(of: work.id).contains { $0.isFolder && $0.title == "Team" })
        #expect(tree.allPages.contains { $0.title == "News" })
    }

    @Test func anHTMLFilesToolbarComesToTheBar() throws {
        let pages = BookmarksHTML.read(try BookmarksHTMLTests.fixture("firefox-bookmarks")).bookmarks.map(BookmarkExchange.Incoming.init)
        #expect(pages.contains { $0.onBar })
        #expect(pages.contains { !$0.onBar })
        var tree = BookmarkTree()
        BookmarkExchange.merge(pages, into: &tree)
        #expect(tree.pages(in: tree.bar).count == pages.filter { $0.onBar }.count)
        #expect(tree.children(of: tree.bar).contains { $0.isFolder && $0.title == "Work" })
    }

    /// File › Import from Another Browser…: a browser's or a file's bookmarks come into Bookmarks, never as a space.
    @Test func theImportWindowBringsBookmarksIntoBookmarks() async throws {
        await BookmarkStoreTests.loaded()
        let store = BookmarkStore.shared
        let before = store.snapshot, spaces = Library.shared.snapshot
        defer { store.restore(before); Library.shared.restore(spaces) }
        let profile = Profiles.shared.default
        let file = try BookmarksHTMLTests.fixture("firefox-bookmarks")
        let count = BookmarksHTML.read(file).bookmarks.count
        let spaceCount = Library.shared.spaces.count
        let summary = await ImportCoordinator.run(ImportCoordinator.fileSource(file), [.bookmarks], into: profile)
        #expect(summary.bookmarks == count)
        #expect(summary.spaces == 0)
        #expect(Library.shared.spaces.count == spaceCount)
        let tree = store.tree(profile.id)
        #expect(tree.children(of: tree.bar).contains { $0.isFolder && $0.title == "Work" })
        #expect(!tree.pages(in: tree.other).isEmpty)
        // Again: nothing twice.
        let again = await ImportCoordinator.run(ImportCoordinator.fileSource(file), [.bookmarks], into: profile)
        #expect(again.bookmarks == 0)
    }

    /// Arc's sidebar reads the same parsed off the main thread as from its file.
    @Test func arcsSidebarReadsTheSameParsedElsewhere() throws {
        let json = #"{"sidebar": {"containers": [{"global": {}}, {"spaces": [], "items": []}]}}"#
        let data = Data(json.utf8)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(try ArcImporter.readSidebar(data).spaces.count == ArcImporter.readSidebar(root: root).spaces.count)
    }

    @Test func tenThousandBookmarksNeverStallTheWindow() async throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        await BookmarkStoreTests.loaded()
        let pages = (0..<10_000).map { i in
            BookmarkExchange.Incoming(url: URL(string: "https://site\(i % 400).example.com/page/\(i)")!, title: "Imported page \(i)",
                                      folders: ["Folder \(i % 50)", "Inner \(i % 7)"], onBar: i % 10 == 0)
        }
        let profile = controller.bookmarkProfile
        let watch = MainThreadWatch()
        watch.start()
        let added = await BookmarkExchange.importPages(pages, into: profile, in: controller)
        controller.root.layoutSubtreeIfNeeded()
        _ = BookmarkStore.shared.search("page 9999", in: profile)
        let longest = await watch.stop()
        #expect(added == 10_000)
        #expect(longest < 0.1, "the main thread waited \(longest)s")
        // One ⌘Z takes the whole import back.
        controller.sidebarUndo.undo()
        #expect(!BookmarkStore.shared.tree(profile).allPages.contains { $0.title == "Imported page 1" })
    }

    @Test func anExportReadsBackAsItWas() throws {
        var tree = BookmarkTree()
        tree.add(.page(URL(string: "https://a.example.com/?q=1&b=2")!, title: "Tom & Jerry <3"), to: tree.bar)
        let work = tree.folder(named: "Work \"Q4\"", in: tree.bar)
        tree.add(.page(URL(string: "https://b.example.com/")!, title: "B"), to: work)
        tree.add(.page(URL(string: "https://c.example.com/")!, title: "C"), to: tree.other)
        let html = BookmarkExchange.html(tree, barName: BookmarkStore.barName)
        #expect(html.contains("PERSONAL_TOOLBAR_FOLDER=\"true\""))
        var back = BookmarkTree()
        BookmarkExchange.merge(BookmarksHTML.bookmarks(in: html).map(BookmarkExchange.Incoming.init), into: &back)
        #expect(Self.titles(back, in: back.bar) == ["Tom & Jerry <3", "Work \"Q4\""])
        #expect(back.allPages.map(\.url) == tree.allPages.map(\.url))
        #expect(Self.titles(back, in: back.other) == ["C"])
    }
}
