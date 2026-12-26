import AppKit
import SQLite3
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

    @Test func chromeAccountAndLocalBookmarksShareTheBar() throws {
        let root = try ChromeProfilesImportTests.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = root.appendingPathComponent("Profile 1")
        try FileManager.default.copyItem(at: root.appendingPathComponent("Default/Bookmarks"),
                                         to: profile.appendingPathComponent("AccountBookmarks"))
        let browser = ChromeProfilesImportTests.chrome.only("Profile 1", named: "Work")
        let pages = ChromiumImporter.read(browser, [.bookmarks], in: root).bookmarks.map(BookmarkExchange.Incoming.init)
        var tree = BookmarkTree()
        #expect(BookmarkExchange.merge(pages, into: &tree) == 5)
        #expect(Self.titles(tree, in: tree.bar) == ["Recipes", "Trips", "Tracker", "Docs"])
        let trips = try #require(tree.children(of: tree.bar).first { $0.isFolder })
        #expect(Self.titles(tree, in: trips.id) == ["Map"])
        #expect(Self.titles(tree, in: tree.other) == ["Wiki"])
        #expect(BookmarkExchange.merge(pages, into: &tree) == 0)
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

    // MARK: Each browser's order, and bookmarks without a name

    /// The same bookmarks as each browser keeps them: in its bar a nameless page, a Work folder (a page, then a
    /// nameless one), then After; Other on its own elsewhere. Written out of order where the browser allows it.
    static let zero = URL(string: "https://zero.test/")!, nameless = URL(string: "https://nameless.test/page")!

    /// `pages` merged: the bar (or `root`) holds the nameless page, Work and After in that order, and the names
    /// that were empty stay empty.
    static func expectTheSourcesOrder(_ pages: [ImportBatch.Bookmark], barless: Bool = false) throws {
        var tree = BookmarkTree()
        BookmarkExchange.merge(pages.map(BookmarkExchange.Incoming.init), into: &tree)
        let root = barless ? tree.other : tree.bar
        let top = tree.children(of: root)
        #expect(top.map(\.title) == ["", "Work", "After"] + (barless ? ["Other"] : []))
        #expect(top.first?.url == zero)
        let work = try #require(top.first { $0.isFolder })
        #expect(titles(tree, in: work.id) == ["In Work", ""])
        #expect(tree.children(of: work.id).last?.url == nameless)
        if !barless { #expect(titles(tree, in: tree.other) == ["Other"]) }
    }

    /// Firefox and Zen: places.sqlite, each folder's order in moz_bookmarks.position, not by id or by folder.
    @Test func firefoxKeepsItsOrderAndBookmarksWithoutAName() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("places-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        var db: OpaquePointer?
        #expect(sqlite3_open(file.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, """
        CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT);
        CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, guid TEXT);
        INSERT INTO moz_places VALUES (1, 'https://zero.test/'), (2, 'https://work.test/'), (3, 'https://nameless.test/page'),
            (4, 'https://after.test/'), (5, 'https://other.test/'), (6, 'https://tagged.test/');
        INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 0, 0, '', 'root________');
        INSERT INTO moz_bookmarks VALUES (2, 2, NULL, 1, 0, 'menu', 'menu________');
        INSERT INTO moz_bookmarks VALUES (3, 2, NULL, 1, 1, 'toolbar', 'toolbar_____');
        INSERT INTO moz_bookmarks VALUES (4, 2, NULL, 1, 2, 'tags', 'tags________');
        INSERT INTO moz_bookmarks VALUES (5, 2, NULL, 1, 3, 'unfiled', 'unfiled_____');
        INSERT INTO moz_bookmarks VALUES (20, 1, 4, 3, 2, 'After', 'aaaaaaaaaaaa');
        INSERT INTO moz_bookmarks VALUES (21, 1, 3, 30, 1, NULL, 'bbbbbbbbbbbb');
        INSERT INTO moz_bookmarks VALUES (22, 1, 2, 30, 0, 'In Work', 'cccccccccccc');
        INSERT INTO moz_bookmarks VALUES (23, 1, 5, 5, 0, 'Other', 'dddddddddddd');
        INSERT INTO moz_bookmarks VALUES (30, 2, NULL, 3, 1, 'Work', 'eeeeeeeeeeee');
        INSERT INTO moz_bookmarks VALUES (31, 1, 1, 3, 0, '', 'ffffffffffff');
        INSERT INTO moz_bookmarks VALUES (40, 2, NULL, 4, 0, 'a-tag', 'gggggggggggg');
        INSERT INTO moz_bookmarks VALUES (41, 1, 6, 40, 0, '', 'hhhhhhhhhhhh');
        INSERT INTO moz_bookmarks VALUES (50, 3, NULL, 3, 3, '', 'iiiiiiiiiiii');
        """, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let pages = FirefoxImporter.bookmarks(at: file)
        // Tags are Firefox's labels on bookmarks, not bookmarks of their own; separators aren't pages.
        #expect(!pages.contains { $0.url.host() == "tagged.test" })
        #expect(pages.count == 5)
        try Self.expectTheSourcesOrder(pages)
    }

    /// Chrome and its kin: the Bookmarks file's children, in order, a name that's "" kept "".
    @Test func chromeKeepsItsOrderAndBookmarksWithoutAName() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Bookmarks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let json = #"""
        {"roots": {
          "bookmark_bar": {"type": "folder", "name": "Bookmarks bar", "children": [
            {"type": "url", "name": "", "url": "https://zero.test/"},
            {"type": "folder", "name": "Work", "children": [
              {"type": "url", "name": "In Work", "url": "https://work.test/"},
              {"type": "url", "url": "https://nameless.test/page"}]},
            {"type": "url", "name": "After", "url": "https://after.test/"}]},
          "other": {"type": "folder", "name": "Other bookmarks", "children": [
            {"type": "url", "name": "Other", "url": "https://other.test/"}]}
        }}
        """#
        try Data(json.utf8).write(to: file)
        try Self.expectTheSourcesOrder(ChromiumImporter.bookmarks(at: file))
    }

    /// Safari: Bookmarks.plist's Children, its Favorites as the bar, a title that's empty or missing kept empty.
    @Test func safariKeepsItsOrderAndBookmarksWithoutAName() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Bookmarks-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        func leaf(_ url: String, _ title: String?) -> [String: Any] {
            ["WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": url, "URIDictionary": title.map { ["title": $0] } ?? [:]]
        }
        func list(_ title: String, _ children: [[String: Any]]) -> [String: Any] {
            ["WebBookmarkType": "WebBookmarkTypeList", "Title": title, "Children": children]
        }
        let root = list("", [
            list("BookmarksBar", [leaf("https://zero.test/", ""),
                                  list("Work", [leaf("https://work.test/", "In Work"), leaf("https://nameless.test/page", nil)]),
                                  leaf("https://after.test/", "After")]),
            list("BookmarksMenu", [leaf("https://other.test/", "Other")]),
        ])
        try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0).write(to: file)
        try Self.expectTheSourcesOrder(SafariImporter.bookmarks(at: file))
    }

    /// Orion: favourites.plist, a dictionary in no order, each item's index its place in its folder.
    @Test func orionKeepsItsOrderAndBookmarksWithoutAName() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("favourites-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        func item(_ id: String, _ parent: String, _ index: Int, _ type: String, _ title: String, _ url: String? = nil, builtIn: Bool = false) -> (String, [String: Any]) {
            var entry: [String: Any] = ["id": id, "parentId": parent, "index": index, "type": type, "title": title]
            if let url { entry["url"] = url }
            if builtIn { entry["unmodifiable"] = "managed" }
            return (id, entry)
        }
        let items = Dictionary(uniqueKeysWithValues: [
            item("0", "0", 0, "folder", ""),
            item("2", "0", 0, "folder", "Bookmarks", builtIn: true),
            item("Z9", "2", 3, "bookmark", "Other", "https://other.test/"),
            item("A1", "2", 2, "bookmark", "After", "https://after.test/"),
            item("Z1", "2", 0, "bookmark", "", "https://zero.test/"),
            item("F1", "2", 1, "folder", "Work"),
            item("B2", "F1", 1, "bookmark", "", "https://nameless.test/page"),
            item("B1", "F1", 0, "bookmark", "In Work", "https://work.test/"),
        ])
        try PropertyListSerialization.data(fromPropertyList: items, format: .binary, options: 0).write(to: file)
        try Self.expectTheSourcesOrder(OrionImporter.bookmarks(at: file), barless: true)
    }

    /// An HTML bookmarks file: in the file's order, an empty link text kept empty.
    @Test func anHTMLFileKeepsItsOrderAndBookmarksWithoutAName() throws {
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <DL><p>
            <DT><H3 PERSONAL_TOOLBAR_FOLDER="true">Bookmarks bar</H3>
            <DL><p>
                <DT><A HREF="https://zero.test/"></A>
                <DT><H3>Work</H3>
                <DL><p>
                    <DT><A HREF="https://work.test/">In Work</A>
                    <DT><A HREF="https://nameless.test/page"></A>
                </DL><p>
                <DT><A HREF="https://after.test/">After</A>
            </DL><p>
            <DT><A HREF="https://other.test/">Other</A>
        </DL><p>
        """
        try Self.expectTheSourcesOrder(BookmarksHTML.bookmarks(in: html))
    }

    /// Export writes a bookmark without a name with an empty title, and it reads back without one.
    @Test func anExportKeepsBookmarksWithoutAName() {
        var tree = BookmarkTree()
        tree.add(.page(Self.zero, title: ""), to: tree.bar)
        let html = BookmarkExchange.html(tree, barName: BookmarkStore.barName)
        #expect(html.contains("<A HREF=\"https://zero.test/\" ADD_DATE="))
        #expect(html.contains("\"></A>"))
        #expect(BookmarksHTML.bookmarks(in: html).map(\.title) == [""])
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

    /// A web app's views differ only after the #: each comes in, once, and through Zigzag's own file too.
    @Test func bookmarksThatDifferOnlyAfterTheHashAllComeIn() {
        let pages = ["https://mail.example.com/u/0/#label/Work", "https://mail.example.com/u/0/#label/Home",
                     "https://mail.example.com/u/0/#label/Home%2FBills", "https://mail.example.com/u/0/"]
            .map { BookmarkExchange.Incoming(url: URL(string: $0)!, title: $0, folders: ["Mail"]) }
        var tree = BookmarkTree()
        #expect(BookmarkExchange.merge(pages, into: &tree) == 4)
        #expect(tree.allPages.map(\.url) == pages.map(\.url))
        // Again, one written a little differently: nothing twice.
        let again = pages + [.init(url: URL(string: "http://www.mail.example.com/u/0#label/Work")!, title: "Work again", folders: ["Mail"])]
        #expect(BookmarkExchange.merge(again, into: &tree) == 0)
        var back = BookmarkTree()
        BookmarkExchange.merge(BookmarksHTML.bookmarks(in: BookmarkExchange.html(tree, barName: BookmarkStore.barName)).map(BookmarkExchange.Incoming.init), into: &back)
        #expect(back.allPages.map(\.url) == pages.map(\.url))
    }

    /// Only web addresses come in (#882): a `javascript:` or `file:` record from a new importer makes no bookmark, and
    /// no folder that only it was in.
    @Test func onlyWebAddressesComeIn() {
        var tree = BookmarkTree()
        let pages: [BookmarkExchange.Incoming] = [
            .init(url: URL(string: "javascript:alert(document.cookie)")!, title: "Script", onBar: true),
            .init(url: URL(string: "file:///Users/me/notes.txt")!, title: "Notes"),
            .init(url: URL(string: "file:///Users/me/plans.html")!, title: "Plans", folders: ["Never Made"]),
            .init(url: URL(string: "https://kept.example.com/")!, title: "Kept"),
        ]
        #expect(BookmarkExchange.merge(pages, into: &tree) == 1)
        #expect(tree.allPages.map(\.title) == ["Kept"])
        #expect(tree.count == 1)
        #expect(tree.folders.count == 2)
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

    // MARK: Another profile (#995)

    /// Work with a page on its bar, Docs › Inner › Guide on its bar and Later in Other Bookmarks; Home with Work's bar
    /// page already on its own bar.
    static func twoProfiles() -> (work: ProfileInfo, home: ProfileInfo, done: () -> Void) {
        let library = Library.shared, store = BookmarkStore.shared
        let before = store.snapshot
        let work = library.addProfile(name: "Bookmarks from Work"), home = library.addProfile(name: "Bookmarks into Home")
        let mail = URL(string: "https://mail.example.com/")!
        var tree = BookmarkTree()
        tree.add(.page(mail, title: "Mail"), to: tree.bar)
        if let docs = tree.add(.folder("Docs"), to: tree.bar), let inner = tree.add(.folder("Inner"), to: docs) {
            tree.add(.page(URL(string: "https://guide.example.com/")!, title: "Guide"), to: inner)
        }
        tree.add(.page(URL(string: "https://later.example.com/")!, title: "Later"), to: tree.other)
        store.set(tree, for: work.id)
        var own = BookmarkTree()
        own.add(.page(mail, title: "Mail here"), to: own.bar)
        store.set(own, for: home.id)
        return (work, home, {
            store.restore(before)
            library.removeProfile(work.id); library.finishedRemovingProfile(work.id)
            library.removeProfile(home.id); library.finishedRemovingProfile(home.id)
        })
    }

    static func source(_ profile: ProfileInfo) throws -> ImportCoordinator.Source {
        try #require(ImportCoordinator.profileSources().first { $0.kind == .profile(profile.id) })
    }

    /// Only the bookmarks come, into their folders, nothing twice; the profile they come from stays as it was.
    @Test func anotherProfilesBookmarksComeOnceInTheirFolders() async throws {
        await BookmarkStoreTests.loaded()
        let (work, home, done) = Self.twoProfiles()
        defer { done() }
        let store = BookmarkStore.shared
        let workBefore = store.tree(work.id)
        let source = try Self.source(work)
        #expect(source.offers == [.bookmarks])
        let summary = await ImportCoordinator.run(source, [.passwords, .bookmarks, .history], into: Profiles.shared.profile(home.id))
        #expect(summary.bookmarks == 2 && summary.passwords == 0 && summary.history == 0)
        let tree = store.tree(home.id)
        #expect(Self.titles(tree, in: tree.bar) == ["Mail here", "Docs"])
        let docs = try #require(tree.children(of: tree.bar).first { $0.title == "Docs" })
        let inner = try #require(tree.children(of: docs.id).first)
        #expect(inner.title == "Inner" && Self.titles(tree, in: inner.id) == ["Guide"])
        #expect(Self.titles(tree, in: tree.other) == ["Later"])
        // Again: nothing twice.
        let again = await ImportCoordinator.run(source, [.bookmarks], into: Profiles.shared.profile(home.id))
        #expect(again.bookmarks == 0)
        #expect(store.tree(home.id).allPages.count == 3)
        #expect(store.tree(work.id) == workBefore)
    }

    /// Listed only with more than one of your profiles; AI Apps never is.
    @Test func profilesAreListedOnlyWithMoreThanOne() {
        var directory = ProfileDirectory()
        #expect(ImportCoordinator.profileSources(in: directory).isEmpty)
        directory.addHeadless(name: "AI Apps")
        #expect(ImportCoordinator.profileSources(in: directory).isEmpty)
        #expect(BookmarkExchange.otherProfiles(than: Profile.defaultID, in: directory).isEmpty)
        let work = directory.add(name: "Work")
        let listed = ImportCoordinator.profileSources(in: directory)
        #expect(listed.map(\.kind) == [.profile(Profile.defaultID), .profile(work.id)])
        #expect(listed.last?.name == "Zigzag (Work)")
        // Import Bookmarks… lists the others, not the one they go into.
        #expect(BookmarkExchange.otherProfiles(than: Profile.defaultID, in: directory).map(\.kind) == [.profile(work.id)])
    }

    /// The Import window lists every profile but the one chosen under Into.
    @Test func theProfileItGoesIntoIsNotListed() throws {
        let (work, home, done) = Self.twoProfiles()
        defer { done() }
        let view = ImportView(presentation: .window, detect: { ImportCoordinator.profileSources() })
        view.debugInto(home.id)
        #expect(view.debugListedSources.contains(try Self.source(work).name))
        #expect(!view.debugListedSources.contains(try Self.source(home).name))
        view.debugInto(work.id)
        #expect(!view.debugListedSources.contains(try Self.source(work).name))
        #expect(view.debugListedSources.contains(try Self.source(home).name))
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
        #expect(added.count == 10_000)
        #expect(longest < 0.1, "the main thread waited \(longest)s")
        // One ⌘Z takes the whole import back.
        controller.sidebarUndo.undo()
        #expect(!BookmarkStore.shared.tree(profile).allPages.contains { $0.title == "Imported page 1" })
    }

    /// Whether nothing is being written into the profile any more.
    private static func isDone(with profile: UUID) async -> Bool {
        for _ in 0..<250 {
            if !Profiles.shared.inUse.contains(profile) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Deleted while a browser or a file is still being read, the profile would have its bookmarks written back (#1057).
    @Test func theProfileItGoesIntoCantBeDeletedMeanwhile() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let library = Library.shared, work = library.addProfile(name: "Bookmarks into Work").id
        defer {
            library.removeProfile(work)
            library.finishedRemovingProfile(work)
        }
        controller.tabManager.switchToSpace(library.addSpace(name: "Bookmarks into Work", profile: work).id)
        #expect(controller.bookmarkProfile == work)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("bookmarks-\(UUID().uuidString).html")
        defer { try? FileManager.default.removeItem(at: file) }
        var tree = BookmarkTree()
        tree.add(.page(URL(string: "https://mail.example.com/")!, title: "Mail"), to: tree.bar)
        try Data(BookmarkExchange.html(tree, barName: BookmarkStore.barName).utf8).write(to: file)

        BookmarkExchange.run(BookmarkExchange.Source(name: "bookmarks.html", kind: .file(file)), in: controller)
        #expect(Profiles.shared.removalBlock(work) == .inUse)
        #expect(await Self.isDone(with: work))
        #expect(Profiles.shared.removalBlock(work) == nil)
        #expect(BookmarkStore.shared.tree(work).allPages.map(\.title) == ["Mail"])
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

    /// Folders of yours named like a browser's own come back as folders with their pages, never skipped or taken apart.
    @Test func foldersNamedLikeABrowsersReadBackAsFolders() {
        let names = ["Reading List", "Favorites", "Bookmarks Bar", "Bookmarks Menu", "Other Bookmarks", "阅读列表", "个人收藏"]
        var tree = BookmarkTree()
        for (n, name) in names.enumerated() {
            let folder = tree.folder(named: name, in: tree.other)
            tree.add(.page(URL(string: "https://example.com/\(n)")!, title: "In \(name)"), to: folder)
        }
        var back = BookmarkTree()
        BookmarkExchange.merge(BookmarksHTML.bookmarks(in: BookmarkExchange.html(tree, barName: BookmarkStore.barName)).map(BookmarkExchange.Incoming.init), into: &back)
        #expect(Self.titles(back, in: back.other) == names)
        #expect(back.children(of: back.other).map { Self.titles(back, in: $0.id) } == names.map { ["In \($0)"] })
        #expect(back.children(of: back.bar).isEmpty)
    }

    /// Export Bookmarks… written from a flat list, without recursion, is what the nested walk wrote, byte for byte up
    /// to a hundred levels in, and past that the same with its indents stopped at a hundred, on random trees (#961).
    @Test func theOutlineWritesWhatTheNestedWalkWrote() {
        var seed: UInt64 = 961
        func roll(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        for round in 0..<300 {
            var tree = BookmarkTree()
            var folders = tree.roots
            for n in 0..<roll(roll(4) == 0 ? 150 : 25) {
                let added = Date(timeIntervalSince1970: Double(roll(2_000_000_000)))
                let title = ["", "Tom & Jerry <3", "\"Q4\"\nnotes", "\(n)"][roll(4)]
                let item = switch roll(6) {
                case 0, 1: BookmarkItem(title: title, children: [], added: added)
                case 2: BookmarkItem(title: title, added: added)
                default: BookmarkItem(title: title, url: URL(string: "https://example.com/\(n)?a=1&b=2")!, added: added)
                }
                tree.add(item, to: folders[roll(folders.count)], at: roll(3) == 0 ? 0 : nil)
                if item.children != nil { folders.append(item.id) }
            }
            // A chain down from a root: within a hundred indents mostly, past it now and then.
            var at = tree.roots[roll(2)]
            for n in 0..<(round % 4 == 0 ? roll(round % 8 == 0 ? 130 : 96) : 0) {
                at = tree.folder(named: "\(n)", in: at)
                if roll(3) == 0 { tree.add(.page(URL(string: "https://example.com/deep\(n)")!, title: "D\(n)"), to: at) }
            }
            let new = BookmarkExchange.html(tree, barName: "Bar & <Co>"), old = Self.nestedHTML(tree, barName: "Bar & <Co>")
            #expect(new == Self.indentsStopped(old))
            if tree.folders.map(\.depth).max() ?? 0 <= 98 { #expect(new == old) }
        }
    }

    /// Bookmarks in folders twenty thousand deep export at once, every folder in the file.
    @Test func aChainTwentyThousandDeepExportsQuickly() {
        let depth = 20_000
        var tree = BookmarkTree()
        var at = tree.bar
        for n in 0..<depth { at = tree.folder(named: "\(n)", in: at) }
        tree.add(.page(URL(string: "https://example.com/deep")!, title: "Deep"), to: at)
        let started = Date()
        let html = BookmarkExchange.html(tree, barName: BookmarkStore.barName)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(html.components(separatedBy: "<DT><H3 ADD_DATE=").count == depth + 1)
        #expect(html.components(separatedBy: "</DL><p>").count == depth + 3)
        #expect(html.count < 100_000_000)
        #expect(BookmarksHTML.bookmarks(in: html).map(\.title) == ["Deep"])
    }

    /// The old file's lines with their indents cut to a hundred levels.
    private static func indentsStopped(_ html: String) -> String {
        html.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let spaces = line.prefix { $0 == " " }.count
            return spaces > 400 ? String(line.dropFirst(spaces - 400)) : String(line)
        }.joined(separator: "\n")
    }

    /// `BookmarkExchange.html` as it was before it wrote from a flat list (#961), word for word.
    private static func nestedHTML(_ tree: BookmarkTree, barName: String) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <!-- This is an automatically generated file.
             It will be read and overwritten.
             DO NOT EDIT! -->
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """
        func stamp(_ date: Date) -> String { String(Int(date.timeIntervalSince1970)) }
        func escape(_ text: String, quotes: Bool = false) -> String { BookmarkExchange.escape(text, quotes: quotes) }
        func write(_ items: [BookmarkItem], depth: Int) {
            let indent = String(repeating: "    ", count: depth)
            for item in items {
                if let url = item.url {
                    out += "\(indent)<DT><A HREF=\"\(escape(url.absoluteString, quotes: true))\" ADD_DATE=\"\(stamp(item.added))\">\(escape(item.title))</A>\n"
                } else {
                    out += "\(indent)<DT><H3 ADD_DATE=\"\(stamp(item.added))\">\(escape(item.title))</H3>\n\(indent)<DL><p>\n"
                    write(tree.children(of: item.id), depth: depth + 1)
                    out += "\(indent)</DL><p>\n"
                }
            }
        }
        out += "    <DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">\(escape(barName))</H3>\n    <DL><p>\n"
        write(tree.children(of: tree.bar), depth: 2)
        out += "    </DL><p>\n"
        write(tree.children(of: tree.other), depth: 1)
        return out + "</DL><p>\n"
    }
}
