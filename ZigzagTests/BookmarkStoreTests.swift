import AppKit
import Testing
import WebKit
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
        // A deleted profile's bookmarks may still be in it.
        #expect(await store.forget(UUID()) == false)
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

    /// A newer Zigzag's file, which isn't written over, may still have them: said, so the removal is tried again.
    @Test func aRemovalWaitsForANewerFile() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"version":2,"profiles":[]}"#.utf8).write(to: file)
        let store = BookmarkStore(file: file), profile = UUID()
        #expect(await store.forget(profile) == false)
        store.update(profile) { tree in tree.add(Self.page("page"), to: tree.bar) }
        #expect(await store.forget(profile) == false)
        let own = BookmarkStore(file: Self.temporaryFile(), read: false)
        #expect(await own.forget(profile))
    }

    // MARK: A profile deleted (#1057)

    /// The profiles the file has bookmarks for.
    private static func profilesSaved(in file: URL) throws -> Set<UUID> {
        let data = try Data(contentsOf: file)
        return Set(try #require(JSONStore.decode(BookmarkStore.Stored.self, from: data)).profiles.map(\.profile))
    }

    @Test func forgettingAProfileWaitsForTheReadAndLeavesTheOthers() async throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let work = UUID(), home = UUID()
        let first = BookmarkStore(file: file, read: false)
        for id in [work, home] { first.update(id) { tree in tree.add(Self.page("mail"), to: tree.bar) } }
        first.finishWriting()
        #expect(try Self.profilesSaved(in: file) == [work, home])
        // Asked before the file is read.
        let store = BookmarkStore(file: file)
        #expect(await store.forget(work))
        #expect(try Self.profilesSaved(in: file) == [home])
        #expect(store.search("mail", in: work).isEmpty && store.search("mail", in: home).count == 1)
        #expect(store.tree(home) == first.tree(home))
        // Asked again, there's nothing to do.
        #expect(await store.forget(work))
    }

    /// Deleted, or its data deleted once it's in no list.
    @Test func deletingAProfileDeletesItsBookmarks() async throws {
        await Self.loaded()
        let store = BookmarkStore.shared, library = Library.shared, before = store.snapshot
        defer { store.restore(before) }
        let work = library.addProfile(name: "Bookmarks to delete").id, unlisted = UUID(), home = UUID()
        for id in [work, unlisted, home] { store.update(id) { tree in tree.add(Self.page("mail"), to: tree.bar) } }
        store.finishWriting()
        #expect(try Self.profilesSaved(in: store.file).isSuperset(of: [work, unlisted, home]))
        // Removing a store before WebKit has started crashes in WebKit.
        _ = WKWebsiteDataStore.nonPersistent()
        #expect(await Profiles.shared.remove(work))
        await Profiles.shared.eraseOrphan(unlisted)
        let saved = try Self.profilesSaved(in: store.file)
        #expect(!saved.contains(work) && !saved.contains(unlisted) && saved.contains(home))
        #expect(store.snapshot[work] == nil && store.snapshot[unlisted] == nil)
        // Nothing is left for the next start.
        #expect(!library.directory.deleting.contains { $0.id == work || $0.id == unlisted })
    }

    @Test func aDeletionIsntDoneWhileItsBookmarksAreInTheFile() async throws {
        await Self.loaded()
        let store = BookmarkStore.shared, library = Library.shared, before = store.snapshot
        let gone = UUID()
        store.update(gone) { tree in tree.add(Self.page("mail"), to: tree.bar) }
        store.finishWriting()
        // Taken for a newer Zigzag's, it isn't written over.
        JSONStore.keepNewerFile(at: store.file)
        defer {
            // Read again, it's this Zigzag's.
            _ = JSONStore.loadVersioned(BookmarkStore.Stored.self, from: store.file)
            store.restore(before)
            store.finishWriting()
            library.finishedRemovingProfile(gone)
        }
        _ = WKWebsiteDataStore.nonPersistent()
        await Profiles.shared.eraseOrphan(gone)
        #expect(try Self.profilesSaved(in: store.file).contains(gone))
        // The next start finishes it.
        #expect(library.directory.deleting.contains { $0.id == gone })
    }

    @Test func redoBringsBackNothingOfADeletedProfile() async throws {
        await Self.loaded()
        let (controller, done) = Self.window()
        defer { done() }
        let store = BookmarkStore.shared, profile = UUID()
        controller.bookmarkChange(BrowserWindowController.addBookmarkName, profile: profile) { tree in tree.add(Self.page("first"), to: tree.bar) }
        controller.sidebarUndo.undo()
        #expect(store.tree(profile).allPages.isEmpty)
        _ = await store.forget(profile)
        controller.sidebarUndo.redo()
        #expect(store.snapshot[profile] == nil)
    }

    @Test func theDeleteSheetSaysBookmarksGo() throws {
        let library = Library.shared
        let profile = library.addProfile(name: "Bookmarks to delete").id
        defer {
            library.removeProfile(profile)
            library.finishedRemovingProfile(profile)
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = try #require(window.contentView)
        ProfileSheets.confirmDelete(profile, in: host)
        let sheet = try #require(host.subviews.compactMap { $0 as? FormSheet }.last)
        defer { sheet.close() }
        let words = sheet.selfAndDescendants(of: NSTextField.self).map(\.stringValue)
        #expect(words.contains { $0.hasPrefix("Its sign-ins, history, favorites, bookmarks and extensions are deleted") })
    }

    /// A file whose folders are twenty thousand deep → opens, lists and saves like any other (#941).
    @Test func aFolderChainTwentyThousandDeepOpensAndSaves() throws {
        let bar = UUID(), other = UUID(), depth = 20_000
        var chain = (0..<depth).map { BookmarkItem(title: "\($0)", children: []) }
        for f in 0..<depth - 1 { chain[f].children = [chain[f + 1].id] }
        let page = Self.page("deep")
        chain[depth - 1].children = [page.id]
        let list = [BookmarkItem(id: bar, title: "", children: [chain[0].id]), BookmarkItem(id: other, title: "", children: [])] + chain + [page]
        let started = Date()
        let tree = try JSONDecoder().decode(BookmarkTree.self, from: Self.file(bar: bar, other: other, list))
        #expect(tree.count == depth + 1)
        #expect(tree.allPages.map(\.id) == [page.id])
        #expect(tree.folders.count == depth + 2)
        #expect(tree.folders.map(\.depth).max() == depth)
        #expect(try JSONDecoder().decode(BookmarkTree.self, from: JSONEncoder().encode(tree)) == tree)
        #expect(Date().timeIntervalSince(started) < 5)
    }

    /// Reading, walking and writing with stacks give what the recursive walks gave, on files a crash or an older copy
    /// could leave: items in two folders, missing, roots inside folders and folders inside themselves (#941).
    @Test func stackWalksMatchTheRecursiveOnes() throws {
        var seed: UInt64 = 941
        func roll(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        for _ in 0..<300 {
            let bar = UUID(), other = UUID()
            var list = [BookmarkItem(id: bar, title: "", children: []), BookmarkItem(id: other, title: "", children: [])]
            for n in 0..<roll(roll(4) == 0 ? 150 : 25) {
                list.append(roll(3) == 0 ? Self.page("\(n)") : BookmarkItem(title: "\(n)", children: []))
            }
            if roll(4) == 0 { list.remove(at: roll(2)) }
            if list.count > 3, roll(3) == 0 { list.append(list[2 + roll(list.count - 2)]) }
            let ids = list.map(\.id) + [UUID()]
            for i in list.indices where list[i].children != nil {
                list[i].children = (0..<roll(5)).map { _ in
                    roll(3) == 0 && i + 1 < list.count ? list[i + 1].id : ids[roll(ids.count)]
                }
            }
            // Give saved dates distinct values so replacing one with today's date fails the comparison.
            for i in list.indices { list[i].added = Date(timeIntervalSince1970: 1_700_000_000 + Double(i)) }
            let tree = try JSONDecoder().decode(BookmarkTree.self, from: Self.file(bar: bar, other: other, list))
            var kept = Self.recursiveTidy(list, bar: bar, other: other)
            // The two walks can recreate a missing root on opposite sides of a second boundary.
            // Only that root has no timestamp in the file.
            for root in [bar, other] where !list.contains(where: { $0.id == root }) {
                let added = try #require(tree.items[root]?.added)
                #expect(added.timeIntervalSince1970 == added.timeIntervalSince1970.rounded(.down))
                kept[root]?.added = added
            }
            #expect(tree.items == kept)
            let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tree)) as! [String: Any]
            let order = (written["items"] as! [[String: Any]]).map { UUID(uuidString: $0["id"] as! String)! }
            #expect(order == Self.recursiveOrder(kept, roots: [bar, other]))
            #expect(tree.folders.map { "\($0.item.id) \($0.depth)" } == Self.recursiveFolders(kept, roots: [bar, other]))
            for root in [bar, other] { #expect(tree.pages(in: root).map(\.id) == Self.recursivePages(kept, in: root)) }
        }
    }

    private static func file(bar: UUID, other: UUID, _ list: [BookmarkItem]) throws -> Data {
        let items = try JSONSerialization.jsonObject(with: JSONEncoder().encode(list))
        return try JSONSerialization.data(withJSONObject: ["bar": bar.uuidString, "other": other.uuidString, "items": items])
    }

    /// `BookmarkTree`'s read tidy as it was before it used a stack (#941), word for word around its walk.
    private static func recursiveTidy(_ list: [BookmarkItem], bar: UUID, other: UUID) -> [UUID: BookmarkItem] {
        var items = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for root in [bar, other] where items[root]?.children == nil { items[root] = BookmarkItem(id: root, title: "", children: []) }
        func isRoot(_ id: UUID) -> Bool { id == bar || id == other }
        var parents: [UUID: UUID] = [:]
        var reached: Set<UUID> = []
        func walk(_ id: UUID) {
            guard reached.insert(id).inserted, let children = items[id]?.children else { return }
            var kept: [UUID] = []
            for child in children where items[child] != nil && !reached.contains(child) && parents[child] == nil && !isRoot(child) {
                parents[child] = id
                kept.append(child)
                walk(child)
            }
            items[id]?.children = kept
        }
        [bar, other].forEach(walk)
        for id in Array(items.keys) where !reached.contains(id) { items[id] = nil }
        return items
    }

    /// The order `BookmarkTree` wrote items in before it used a stack.
    private static func recursiveOrder(_ items: [UUID: BookmarkItem], roots: [UUID]) -> [UUID] {
        var list: [UUID] = []
        var seen: Set<UUID> = []
        func walk(_ id: UUID) {
            guard seen.insert(id).inserted, let item = items[id] else { return }
            list.append(item.id)
            item.children?.forEach(walk)
        }
        roots.forEach(walk)
        return list
    }

    /// `BookmarkTree.folders` before it used a stack.
    private static func recursiveFolders(_ items: [UUID: BookmarkItem], roots: [UUID]) -> [String] {
        var result: [String] = []
        var seen: Set<UUID> = []
        func walk(_ id: UUID, _ depth: Int) {
            guard seen.insert(id).inserted, let item = items[id], let children = item.children else { return }
            result.append("\(item.id) \(depth)")
            children.forEach { walk($0, depth + 1) }
        }
        roots.forEach { walk($0, 0) }
        return result
    }

    /// `BookmarkTree.pages(in:)` before it used a stack.
    private static func recursivePages(_ items: [UUID: BookmarkItem], in folder: UUID) -> [UUID] {
        var result: [UUID] = []
        var seen: Set<UUID> = []
        func walk(_ id: UUID) {
            guard seen.insert(id).inserted, let item = items[id] else { return }
            guard let children = item.children else { result.append(item.id); return }
            children.forEach(walk)
        }
        walk(folder)
        return result
    }
}
