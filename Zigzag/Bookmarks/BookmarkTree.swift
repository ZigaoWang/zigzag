import Foundation

/// A bookmark, or a folder of them, in a profile's bookmarks (#630).
nonisolated struct BookmarkItem: Codable, Sendable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    /// Nil for a folder.
    var url: URL?
    /// A folder's bookmarks and folders, in order; nil for a bookmark.
    var children: [UUID]?
    /// In whole seconds, as the file keeps it.
    var added = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))

    var isFolder: Bool { children != nil }

    /// Its name, or its host while it has none; its address when that has no host.
    @MainActor var shownName: String {
        guard title.isEmpty, let url else { return title }
        return url.host().map { $0.withoutWWW } ?? CommandRanker.displayURL(url)
    }

    static func page(_ url: URL, title: String) -> BookmarkItem { BookmarkItem(title: title, url: url) }
    static func folder(_ name: String) -> BookmarkItem { BookmarkItem(title: name, children: []) }
}

/// A profile's bookmarks: two folders, the Bookmarks Bar and Other Bookmarks, and what's in them. A value: a copy is
/// what an undo puts back and what's written to disk.
nonisolated struct BookmarkTree: Codable, Sendable, Equatable {
    let bar: UUID
    let other: UUID
    /// Where the last bookmark made with Bookmark Page… went; nil until there's one.
    var lastFolder: UUID?
    private(set) var items: [UUID: BookmarkItem]
    /// Each item's folder.
    private var parents: [UUID: UUID] = [:]

    init() {
        let bar = BookmarkItem.folder(""), other = BookmarkItem.folder("")
        self.bar = bar.id
        self.other = other.id
        items = [bar.id: bar, other.id: other]
    }

    static func == (a: BookmarkTree, b: BookmarkTree) -> Bool {
        a.bar == b.bar && a.other == b.other && a.lastFolder == b.lastFolder && a.items == b.items
    }

    // MARK: Reading

    subscript(id: UUID) -> BookmarkItem? { items[id] }

    var roots: [UUID] { [bar, other] }
    func isRoot(_ id: UUID) -> Bool { id == bar || id == other }

    func children(of folder: UUID) -> [BookmarkItem] {
        (items[folder]?.children ?? []).compactMap { items[$0] }
    }

    func parent(of id: UUID) -> UUID? { parents[id] }

    /// The folders `id` is in, its own first, up to a root.
    func ancestors(of id: UUID) -> [UUID] {
        var result: [UUID] = [], at = parents[id]
        while let folder = at, !result.contains(folder) {
            result.append(folder)
            at = parents[folder]
        }
        return result
    }

    /// Whether `id` is `folder` or anywhere inside it.
    func isInside(_ id: UUID, _ folder: UUID) -> Bool { id == folder || ancestors(of: id).contains(folder) }

    /// Every bookmark in `folder` and the folders in it, in list order.
    func pages(in folder: UUID) -> [BookmarkItem] {
        var result: [BookmarkItem] = []
        walkPages(in: folder) { result.append($0); return true }
        return result
    }

    /// Hands every bookmark in `folder` and the folders in it to `body`, in list order, until it returns false;
    /// false when it stopped early.
    @discardableResult
    func walkPages(in folder: UUID, _ body: (BookmarkItem) -> Bool) -> Bool {
        var seen: Set<UUID> = []
        // A stack, not recursion: folders thousands deep would run out of stack (#941).
        var stack = [folder]
        while let id = stack.popLast() {
            guard seen.insert(id).inserted, let item = items[id] else { continue }
            guard let children = item.children else {
                if !body(item) { return false }
                continue
            }
            stack += children.reversed()
        }
        return true
    }

    /// Every bookmark, the Bookmarks Bar's first, in list order.
    var allPages: [BookmarkItem] { pages(in: bar) + pages(in: other) }

    /// Every folder with how deep it sits (the roots at 0), the Bookmarks Bar's tree first, in list order.
    var folders: [(item: BookmarkItem, depth: Int)] {
        var result: [(BookmarkItem, Int)] = []
        var seen: Set<UUID> = []
        var stack = roots.reversed().map { ($0, 0) }
        while let (id, depth) = stack.popLast() {
            guard seen.insert(id).inserted, let item = items[id], let children = item.children else { continue }
            result.append((item, depth))
            stack += children.reversed().map { ($0, depth + 1) }
        }
        return result
    }

    /// How many bookmarks and folders there are, the two roots aside.
    var count: Int { items.count - 2 }

    // MARK: Changing

    /// Puts `item` in `folder` at `index` (the end when nil or past it). Returns its id, or nil when `folder` isn't one.
    @discardableResult
    mutating func add(_ item: BookmarkItem, to folder: UUID, at index: Int? = nil) -> UUID? {
        guard items[folder]?.children != nil, items[item.id] == nil else { return nil }
        items[item.id] = item
        insert(item.id, into: folder, at: index)
        return item.id
    }

    private mutating func insert(_ id: UUID, into folder: UUID, at index: Int?) {
        var children = items[folder]?.children ?? []
        children.insert(id, at: min(max(0, index ?? children.count), children.count))
        items[folder]?.children = children
        parents[id] = folder
    }

    private mutating func detach(_ id: UUID) -> Int? {
        guard let folder = parents[id], let at = items[folder]?.children?.firstIndex(of: id) else { return nil }
        items[folder]?.children?.remove(at: at)
        parents[id] = nil
        return at
    }

    /// Moves `ids`, in the order given, to `folder` at `index` as the list was before the move: rows dragged down
    /// past their own place land where the line was. Roots never move, nor a folder into itself or one inside it.
    /// False when nothing could.
    @discardableResult
    mutating func move(_ ids: [UUID], to folder: UUID, at index: Int) -> Bool {
        guard items[folder]?.children != nil else { return false }
        var seen: Set<UUID> = []
        let moving = ids.filter { id in
            items[id] != nil && !isRoot(id) && !isInside(folder, id) && seen.insert(id).inserted
        }
        // Only the outermost of what's chosen moves: a folder brings what's in it.
        let outer = moving.filter { id in !ancestors(of: id).contains { seen.contains($0) } }
        guard !outer.isEmpty else { return false }
        let before = items[folder]?.children ?? []
        let shift = before.prefix(max(0, min(index, before.count))).filter { outer.contains($0) }.count
        for id in outer { _ = detach(id) }
        var at = max(0, index - shift)
        for id in outer {
            insert(id, into: folder, at: at)
            at += 1
        }
        return true
    }

    /// Takes out `ids` and everything in them. Roots stay.
    mutating func remove(_ ids: [UUID]) {
        for id in ids where !isRoot(id) && items[id] != nil {
            _ = detach(id)
            var stack = [id]
            while let next = stack.popLast() {
                stack += items[next]?.children ?? []
                items[next] = nil
                parents[next] = nil
            }
        }
        if let last = lastFolder, items[last] == nil { lastFolder = nil }
    }

    mutating func rename(_ id: UUID, to title: String) {
        guard !isRoot(id) else { return }
        items[id]?.title = title
    }

    mutating func setURL(_ id: UUID, to url: URL) {
        guard items[id]?.isFolder == false else { return }
        items[id]?.url = url
    }

    /// A folder named `name` directly in `folder`, made at its end if there's none.
    mutating func folder(named name: String, in folder: UUID) -> UUID {
        if let found = children(of: folder).first(where: { $0.isFolder && $0.title == name }) { return found.id }
        let made = BookmarkItem.folder(name)
        add(made, to: folder)
        return made.id
    }

    // MARK: Saving

    private enum Keys: String, CodingKey { case bar, other, lastFolder, items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        bar = try c.decode(UUID.self, forKey: .bar)
        other = try c.decode(UUID.self, forKey: .other)
        lastFolder = try c.decodeIfPresent(UUID.self, forKey: .lastFolder)
        let list = try c.decode([BookmarkItem].self, forKey: .items)
        items = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for root in [bar, other] where items[root]?.children == nil { items[root] = BookmarkItem(id: root, title: "", children: []) }
        tidy()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(bar, forKey: .bar)
        try c.encode(other, forKey: .other)
        try c.encodeIfPresent(lastFolder, forKey: .lastFolder)
        // In list order, so the same bookmarks always write the same file.
        var list: [BookmarkItem] = []
        var seen: Set<UUID> = []
        var stack = Array(roots.reversed())
        while let id = stack.popLast() {
            guard seen.insert(id).inserted, let item = items[id] else { continue }
            list.append(item)
            stack += (item.children ?? []).reversed()
        }
        try c.encode(list, forKey: .items)
    }

    /// Each item in one folder, once, and only what a root reaches: a file a crash or an older copy left odd reads
    /// as a tree.
    private mutating func tidy() {
        parents = [:]
        var reached: Set<UUID> = []
        // Folders as a stack, not by recursion: a chain thousands deep would run out of stack (#941).
        var stack: [(id: UUID, children: [UUID], next: Int, kept: [UUID])] = []
        for root in roots {
            if reached.insert(root).inserted, let children = items[root]?.children { stack.append((root, children, 0, [])) }
            while let top = stack.indices.last {
                guard stack[top].next < stack[top].children.count else {
                    let done = stack.removeLast()
                    items[done.id]?.children = done.kept
                    continue
                }
                let child = stack[top].children[stack[top].next]
                stack[top].next += 1
                guard items[child] != nil && !reached.contains(child) && parents[child] == nil && !isRoot(child) else { continue }
                parents[child] = stack[top].id
                stack[top].kept.append(child)
                if reached.insert(child).inserted, let children = items[child]?.children { stack.append((child, children, 0, [])) }
            }
        }
        for id in Array(items.keys) where !reached.contains(id) { items[id] = nil }
        if let last = lastFolder, items[last]?.isFolder != true { lastFolder = nil }
    }
}

/// Addresses compared as a page, not as text: http and https, "www.", a trailing slash and what's after # aside.
nonisolated enum BookmarkAddress {
    static func key(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        components.fragment = nil
        let scheme = components.scheme?.lowercased()
        components.scheme = scheme == "http" ? "https" : scheme
        if var host = components.host?.lowercased() {
            if host.hasPrefix("www.") { host.removeFirst(4) }
            components.host = host
        }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path
        return components.string ?? url.absoluteString
    }

    /// `key` with what's after #, since two bookmarks can differ only there (a web app's views).
    static func keyWithFragment(_ url: URL) -> String {
        guard let fragment = url.fragment(), !fragment.isEmpty else { return key(url) }
        return key(url) + "#" + fragment
    }

    /// Only web addresses are bookmarked: never Zigzag's own pages, files or scripts.
    static func canBookmark(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased(), scheme == "http" || scheme == "https", url?.host()?.isEmpty == false else { return false }
        return true
    }

    /// The address a page is bookmarked at: a web file's own, not its viewer's. Nil for a page that can't be bookmarked.
    static func bookmarked(_ page: URL?) -> URL? {
        let url = FilePages.source(of: page) ?? page
        return canBookmark(url) ? url : nil
    }
}
