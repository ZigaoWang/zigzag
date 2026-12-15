import AppKit
import Testing
@testable import Zigzag

/// Bookmarks as kept (#630): where new ones go, moving and undoing, saving, searching and each profile's own.
@MainActor @Suite(.serialized)
struct BookmarkStoreTests {
    static func page(_ path: String, _ title: String? = nil) -> BookmarkItem {
        .page(URL(string: "https://example.com/\(path)")!, title: title ?? path)
    }

    /// A browser window over the first space, its bookmarks put back afterwards.
    static func window(isPrivate: Bool = false) -> (BrowserWindowController, () -> Void) {
        let before = BookmarkStore.shared.snapshot, library = Library.shared.snapshot
        let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: isPrivate)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        return (controller, {
            controller.window?.close()
            manager.invalidate()
            BookmarkStore.shared.restore(before)
            // Pins made along the way go too.
            Library.shared.restore(library)
        })
    }

    static func loaded() async {
        await withCheckedContinuation { done in BookmarkStore.shared.whenLoaded { done.resume() } }
    }

    static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-bookmarks-\(UUID().uuidString).json")
    }

    @Test func aNewBookmarkGoesWhereTheLastOneWent() async throws {
        await Self.loaded()
        let store = BookmarkStore.shared
        let profile = UUID()
        defer { store.restore(store.snapshot.filter { $0.key != profile }) }
        // At first: the bar while it's shown, else Other Bookmarks.
        let tree = store.tree(profile)
        #expect(store.newBookmarkFolder(in: profile, barShown: true) == tree.bar)
        #expect(store.newBookmarkFolder(in: profile, barShown: false) == tree.other)
        var made: UUID?
        store.update(profile) { tree in
            made = tree.folder(named: "Work", in: tree.other)
            tree.lastFolder = made
        }
        #expect(store.newBookmarkFolder(in: profile, barShown: true) == made)
        // That folder gone: back to the first rule.
        store.update(profile) { tree in tree.remove([made!]) }
        #expect(store.newBookmarkFolder(in: profile, barShown: false) == store.tree(profile).other)
    }

    @Test func movingKeepsTheirOrderAndUndoes() async throws {
        await Self.loaded()
        let (controller, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        let pages = (0..<5).map { Self.page("\($0)") }
        BookmarkStore.shared.update(profile) { tree in pages.forEach { tree.add($0, to: tree.bar) } }
        let bar = BookmarkStore.shared.tree(profile).bar
        func order() -> [String] { BookmarkStore.shared.tree(profile).children(of: bar).filter { !$0.isFolder }.map(\.title) }
        #expect(order().suffix(5) == ["0", "1", "2", "3", "4"])
        // Two rows carried down past their place land where the line was, in their order.
        let count = BookmarkStore.shared.tree(profile).children(of: bar).count
        controller.moveBookmarks([pages[0].id, pages[2].id], to: bar, at: count)
        #expect(order().suffix(5) == ["1", "3", "4", "0", "2"])
        controller.sidebarUndo.undo()
        #expect(order().suffix(5) == ["0", "1", "2", "3", "4"])
        controller.sidebarUndo.redo()
        #expect(order().suffix(5) == ["1", "3", "4", "0", "2"])
    }

    @Test func aFolderNeverGoesIntoItself() {
        var tree = BookmarkTree()
        let outer = tree.folder(named: "Outer", in: tree.other)
        let inner = tree.folder(named: "Inner", in: outer)
        let intoInner = tree.move([outer], to: inner, at: 0)
        let intoItself = tree.move([outer], to: outer, at: 0)
        let root = tree.move([tree.bar], to: outer, at: 0)
        #expect(!intoInner && !intoItself && !root)
        #expect(tree.parent(of: inner) == outer)
        // A folder chosen with something in it moves once, bringing it along.
        let page = Self.page("a")
        tree.add(page, to: inner)
        let moved = tree.move([inner, page.id], to: tree.bar, at: 0)
        #expect(moved)
        #expect(tree.children(of: tree.bar).map(\.id) == [inner])
        #expect(tree.parent(of: page.id) == inner)
    }

    @Test func theCommandBarFindsBookmarks() async throws {
        await Self.loaded()
        let store = BookmarkStore.shared
        let profile = Profiles.shared.default
        let before = store.snapshot
        defer { store.restore(before) }
        store.update(profile.id) { tree in
            for i in 0..<6 { tree.add(.page(URL(string: "https://recipes.example.org/cake-\(i)")!, title: "Lemon Cake \(i)"), to: tree.other) }
        }
        let results = CommandRanker.results(for: "lemon cake", manager: nil, profile: profile, suggestions: [], history: [], editingCurrent: false, historyOnly: false)
        let found = results.filter { if case .savedBookmark = $0.kind { true } else { false } }
        #expect(found.count == 3)
        #expect(found.first?.actionLabel == String(localized: "Open Bookmark", comment: "Action label at the right of the selected command bar result, saying what Return does: opens the bookmark."))
    }

    /// A bookmark without a name is found by its address and named by its host (#630).
    @Test func theCommandBarNamesABookmarkWithoutANameByItsHost() async throws {
        await Self.loaded()
        let store = BookmarkStore.shared
        let profile = Profiles.shared.default
        let before = store.snapshot
        defer { store.restore(before) }
        store.update(profile.id) { tree in tree.add(.page(URL(string: "https://www.lemonade.example.org/stand")!, title: ""), to: tree.other) }
        let results = CommandRanker.results(for: "lemonade", manager: nil, profile: profile, suggestions: [], history: [], editingCurrent: false, historyOnly: false)
        let found = try #require(results.first { if case .savedBookmark = $0.kind { true } else { false } })
        #expect(found.title == "lemonade.example.org")
        #expect(found.detail == "lemonade.example.org/stand")
    }

    @Test func theCommandBarOffersTheCommands() {
        var context = CommandRanker.Context()
        context.hasPage = true
        context.canBookmark = true
        #expect(CommandRanker.contextActions(context).contains { $0.id == "bookmark-page" && $0.title == BrowserWindowController.bookmarkPageTitle })
        context.canBookmark = false
        #expect(!CommandRanker.contextActions(context).contains { $0.id == "bookmark-page" })
        #expect(CommandRanker.actions.contains { $0.id == "bookmarks" && $0.title == BookmarksPage.showTitle })
        #expect(CommandRanker.commands(for: "bookmarks", context: CommandRanker.Context()).contains { $0.id == "bookmarks" })
    }

    @Test func writesAreWholeAndOffTheMainThread() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = BookmarkStore(file: file, read: false)
        let profile = UUID()
        let main = DiskWatch.count
        store.update(profile) { tree in for i in 0..<2000 { tree.add(Self.page("\(i)"), to: tree.bar) } }
        store.finishWriting()
        // Encoded and written on the store's own queue, never here.
        #expect(DiskWatch.count == main)
        let read = BookmarkStore(file: file)
        await withCheckedContinuation { done in read.whenLoaded { done.resume() } }
        #expect(read.tree(profile) == store.tree(profile))
        #expect(read.tree(profile).children(of: read.tree(profile).bar).count == 2000)
        // Written atomically: never a partial file beside it.
        let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        #expect(!names.contains { $0.hasPrefix(file.lastPathComponent) && $0 != file.lastPathComponent })
    }

    @Test func anUnreadableFileIsSetAside() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("{ not bookmarks".utf8).write(to: file)
        let store = BookmarkStore(file: file)
        await withCheckedContinuation { done in store.whenLoaded { done.resume() } }
        #expect(store.tree(UUID()).count == 0)
        #expect(store.fileStatus == .setAside)
        let folder = file.deletingLastPathComponent()
        let stem = file.deletingPathExtension().lastPathComponent
        let aside = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(stem + ".unreadable-") }
        #expect(aside.count == 1)
        aside.forEach { try? FileManager.default.removeItem(at: folder.appendingPathComponent($0)) }
    }

    @Test func aNewerFileIsLeftAsItIs() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let future = Data(#"{"version":2,"profiles":[],"later":"kept"}"#.utf8)
        try future.write(to: file)
        let store = BookmarkStore(file: file)
        await withCheckedContinuation { done in store.whenLoaded { done.resume() } }
        #expect(store.fileStatus == .newer)
        #expect(store.tree(UUID()).count == 0)
        // A change is worked out, but never written over the newer file.
        store.update(UUID()) { tree in tree.add(Self.page("kept"), to: tree.bar) }
        store.finishWriting()
        #expect(try Data(contentsOf: file) == future)
    }

    @Test func aChangeBeforeTheReadWaitsForIt() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let profile = UUID()
        let first = BookmarkStore(file: file, read: false)
        first.update(profile) { tree in tree.add(Self.page("kept"), to: tree.bar) }
        first.finishWriting()
        // Asked before the read is done: it lands on what was read, losing nothing.
        let store = BookmarkStore(file: file)
        store.update(profile) { tree in tree.add(Self.page("new"), to: tree.bar) }
        await withCheckedContinuation { done in store.whenLoaded { done.resume() } }
        let tree = store.tree(profile)
        #expect(tree.children(of: tree.bar).map(\.title) == ["kept", "new"])
    }

    @Test func tenThousandBookmarksAnswerQuickly() async throws {
        let store = BookmarkStore(file: Self.temporaryFile(), read: false)
        let profile = UUID()
        store.update(profile) { tree in
            for f in 0..<100 {
                let folder = tree.folder(named: "Folder \(f)", in: f % 2 == 0 ? tree.bar : tree.other)
                for i in 0..<100 { tree.add(.page(URL(string: "https://site\(f).example.com/page/\(i)")!, title: "Page \(i) of folder \(f) café"), to: folder) }
            }
        }
        #expect(store.tree(profile).allPages.count == 10_000)
        _ = store.search("warm", in: profile)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for word in ["cafe", "page 42", "site7", "folder 99 page 1"] { _ = store.search(word, in: profile) }
        }
        #expect(elapsed < .milliseconds(200), "four searches took \(elapsed)")
        let lookup = clock.measure { _ = store.bookmarks(of: URL(string: "https://site3.example.com/page/7")!, in: profile) }
        #expect(lookup < .milliseconds(60), "a lookup took \(lookup)")
    }

    @Test func aSearchStopsAtItsLimitInListOrder() async throws {
        let store = BookmarkStore(file: Self.temporaryFile(), read: false)
        let profile = UUID()
        store.update(profile) { tree in
            let folder = tree.folder(named: "Nested", in: tree.bar)
            tree.add(Self.page("match a"), to: tree.bar)
            tree.add(Self.page("match b"), to: folder)
            tree.add(Self.page("other"), to: folder)
            tree.add(Self.page("match c"), to: tree.other)
            tree.add(Self.page("match d"), to: tree.other)
        }
        let tree = store.tree(profile)
        let every = tree.allPages.filter { $0.title.hasPrefix("match") }.map(\.title)
        // The same pages in the same order as a filter of every page, cut at the limit, across both roots.
        for limit in 1...5 { #expect(store.search("match", in: profile, limit: limit).map(\.title) == Array(every.prefix(limit))) }
        // The walk stops as soon as it's told to.
        var handed = 0
        #expect(!tree.walkPages(in: tree.bar) { _ in handed += 1; return handed < 2 })
        #expect(handed == 2)
        #expect(tree.walkPages(in: tree.other) { _ in true })
    }

    @Test func eachProfileKeepsItsOwn() async throws {
        let store = BookmarkStore(file: Self.temporaryFile(), read: false)
        let work = UUID(), home = UUID()
        store.update(work) { tree in tree.add(Self.page("work"), to: tree.bar) }
        #expect(store.tree(work).allPages.map(\.title) == ["work"])
        #expect(store.tree(home).allPages.isEmpty)
        #expect(store.search("work", in: home).isEmpty)
        #expect(store.search("work", in: work).count == 1)
    }
}
