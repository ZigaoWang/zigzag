import AppKit

/// Every profile's bookmarks (#630), in Bookmarks.json. Read off the main thread at launch; a change waits for that
/// read. Written a moment after a change, whole and atomically, on a queue of its own, so a crash leaves the last
/// good file and the main thread never waits on the disk.
@MainActor
final class BookmarkStore {
    static let shared = BookmarkStore(file: Paths.file("Bookmarks.json"))

    nonisolated struct Stored: Codable, Sendable, VersionedStoreFile {
        static let currentVersion = 1
        var version = 1
        var profiles: [Profile]

        nonisolated struct Profile: Codable, Sendable {
            var profile: UUID
            var tree: BookmarkTree
        }
    }

    /// A bookmark's words as a search reads them, folded once, with its address as compared.
    nonisolated struct Entry: Sendable {
        let title: String
        let url: URL
        let text: [UInt8]
        let key: String

        init(_ item: BookmarkItem) {
            let url = item.url ?? URL(fileURLWithPath: "/")
            title = item.title
            self.url = url
            text = Array((HistorySearch.fold(item.title) + "\n" + HistorySearch.fold(HistorySearch.address(url))).utf8)
            key = BookmarkAddress.key(url)
        }

        func describes(_ item: BookmarkItem) -> Bool { item.title == title && item.url == url }
    }

    let file: URL
    private(set) var isLoaded = false
    /// What the file was when it was read: unreadable and set aside, a newer Zigzag's and left as it is, or read.
    private(set) var fileStatus = JSONStore.Status.ok
    private var trees: [UUID: BookmarkTree] = [:]
    /// Search words for each bookmark, made off the main thread for what was read or imported, here for the odd one.
    private var entries: [UUID: Entry] = [:]
    private var waiting: [() -> Void] = []
    /// Sent with the profile whose bookmarks changed; nil once everything was read.
    let changed = Signal<UUID?>()
    /// An import into a profile's bookmarks starting and ending, for extensions' onImportBegan and onImportEnded.
    let importing = Signal<(started: Bool, profile: UUID)>()
    private let writer = DispatchQueue(label: "app.zigzag.bookmarks", qos: .userInitiated)
    private let saveDebouncer = Debouncer(delay: 0.5, maxWait: 3)
    #if DEBUG
    private(set) var debugWrites = 0
    #endif

    init(file: URL, read: Bool = true) {
        self.file = file
        guard read else { finishLoading(nil, [:]); return }
        Task.detached(priority: .userInitiated) { [file] in
            let read = FileManager.default.fileExists(atPath: file.path) ? JSONStore.loadVersioned(Stored.self, from: file)
                                                                         : (value: Stored?.none, status: JSONStore.Status.ok)
            var entries: [UUID: Entry] = [:]
            for profile in read.value?.profiles ?? [] {
                for page in profile.tree.allPages { entries[page.id] = Entry(page) }
            }
            await MainActor.run { [entries] in self.finishLoading(read.value, entries, status: read.status) }
        }
    }

    private func finishLoading(_ stored: Stored?, _ read: [UUID: Entry], status: JSONStore.Status = .ok) {
        fileStatus = status
        for profile in stored?.profiles ?? [] { trees[profile.profile] = profile.tree }
        entries = read
        isLoaded = true
        let queued = waiting
        waiting = []
        queued.forEach { $0() }
        changed.send(nil)
    }

    /// Runs `body` once the bookmarks are read: at once if they are.
    func whenLoaded(_ body: @escaping () -> Void) {
        if isLoaded { body() } else { waiting.append(body) }
    }

    // MARK: Reading

    /// A profile's bookmarks; empty until read, and for a profile with none yet.
    func tree(_ profile: UUID) -> BookmarkTree { trees[profile] ?? Self.empty(profile) }

    /// The same empty tree for a profile until it has bookmarks, so its folders keep their ids before the first one.
    private static var emptyTrees: [UUID: BookmarkTree] = [:]
    private static func empty(_ profile: UUID) -> BookmarkTree {
        if let tree = emptyTrees[profile] { return tree }
        let tree = BookmarkTree()
        emptyTrees[profile] = tree
        return tree
    }

    private func entry(_ item: BookmarkItem) -> Entry {
        if let known = entries[item.id], known.describes(item) { return known }
        let made = Entry(item)
        entries[item.id] = made
        return made
    }

    /// Bookmarks with every word of `query` in their name or address, in list order, at most `limit`.
    func search(_ query: String, in profile: UUID, limit: Int = 1000) -> [BookmarkItem] {
        let words = HistorySearch.words(query)
        guard !words.isEmpty else { return [] }
        var found: [BookmarkItem] = []
        let pages = tree(profile)
        // Walked in place, not copied out whole: the command bar asks on every letter.
        for root in [pages.bar, pages.other] {
            let more = pages.walkPages(in: root) { page in
                if HistorySearch.matches(words, entry(page).text) { found.append(page) }
                return found.count < limit
            }
            if !more { break }
        }
        return found
    }

    /// The bookmarks of this page, newest first.
    func bookmarks(of url: URL, in profile: UUID) -> [BookmarkItem] {
        let key = BookmarkAddress.key(url)
        return tree(profile).allPages.filter { entry($0).key == key }.sorted { $0.added > $1.added }
    }

    // MARK: Changing

    /// Changes a profile's bookmarks; once they're read, if they aren't yet. Saved a moment later.
    func update(_ profile: UUID, _ body: @escaping (inout BookmarkTree) -> Void) {
        whenLoaded { [self] in
            var tree = tree(profile)
            body(&tree)
            set(tree, for: profile)
        }
    }

    /// Puts a profile's bookmarks as `tree` has them: an undo, or a change worked out elsewhere.
    func set(_ tree: BookmarkTree, for profile: UUID, entries made: [UUID: Entry] = [:]) {
        guard trees[profile] != tree else { return }
        trees[profile] = tree
        // On the first import, keep the index already built off the main thread.
        if entries.isEmpty { entries = made }
        else { entries.merge(made) { _, new in new } }
        save()
        changed.send(profile)
    }

    /// Takes a deleted profile's bookmarks out, once they're read. True when the file has none of them any more; false
    /// when it couldn't be written (a newer Zigzag's, or the disk is full).
    func forget(_ profile: UUID) async -> Bool {
        await withCheckedContinuation { done in whenLoaded { done.resume() } }
        // A redo of its first bookmark no longer matches, so it can't write that back.
        Self.emptyTrees[profile] = nil
        guard let tree = trees.removeValue(forKey: profile) else { return fileStatus != .newer }
        for page in tree.allPages { entries[page.id] = nil }
        changed.send(profile)
        return await withCheckedContinuation { done in write(waiting: false) { done.resume(returning: $0) } }
    }

    func save() {
        saveDebouncer.call { [self] in write(waiting: false) }
    }

    /// Writes what's waiting and waits for it: at quit.
    func finishWriting() {
        if isLoaded { write(waiting: true) } else { writer.sync {} }
    }

    private var stored: Stored {
        Stored(profiles: trees.keys.sorted { $0.uuidString < $1.uuidString }.map { Stored.Profile(profile: $0, tree: trees[$0]!) })
    }

    /// `done` hears, on the writer's queue, whether it was written.
    private func write(waiting: Bool, done: (@Sendable (Bool) -> Void)? = nil) {
        saveDebouncer.cancel()
        guard isLoaded else { return }
        #if DEBUG
        debugWrites += 1
        #endif
        let stored = self.stored, file = self.file
        // Encoded on the writer's queue too: ten thousand bookmarks are a few milliseconds the main thread keeps.
        writer.async {
            let saved = JSONStore.saveVersioned(stored, to: file)
            done?(saved)
        }
        if waiting { writer.sync {} }
    }

    /// Waits for the writes already queued.
    func waitForWrites() { writer.sync {} }

    /// Every profile's bookmarks as they are.
    var snapshot: [UUID: BookmarkTree] { trees }

    #if DEBUG
    /// For a test to put back what `snapshot` gave.
    func restore(_ snapshot: [UUID: BookmarkTree]) {
        let profiles = Set(trees.keys).union(snapshot.keys)
        trees = snapshot
        profiles.forEach { changed.send($0) }
    }
    #endif
}

// MARK: Where new bookmarks go

extension BookmarkStore {
    /// Where Bookmark Page… puts a page: the folder the last one went in, or at first the Bookmarks Bar while it's shown and
    /// Other Bookmarks while it isn't.
    func newBookmarkFolder(in profile: UUID, barShown: Bool = BookmarksBar.isShown) -> UUID {
        let tree = tree(profile)
        if let last = tree.lastFolder, tree[last]?.isFolder == true { return last }
        return barShown ? tree.bar : tree.other
    }

    /// The name a root folder is shown by.
    static func name(of id: UUID, in tree: BookmarkTree) -> String {
        if id == tree.bar { return barName }
        if id == tree.other { return otherName }
        return tree[id]?.title ?? ""
    }

    static var barName: String { String(localized: "Bookmarks Bar", comment: "The folder of bookmarks shown in the bookmarks bar, as Chrome names it; also its place in folder menus.") }
    static var otherName: String { String(localized: "Other Bookmarks", comment: "The folder of bookmarks that aren't in the bookmarks bar, as Chrome names it.") }
    static var newFolderName: String { String(localized: "New Folder", comment: "Name of a bookmarks folder just made, ready to be renamed.") }
}
