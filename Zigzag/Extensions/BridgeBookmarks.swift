import Foundation

/// `chrome.bookmarks`, over the profile's bookmarks (#630), as Chrome keeps them: under the root, the Bookmarks Bar
/// (id "1") and Other Bookmarks (id "2"), each with its bookmarks and folders. Every other id is the item's own, so
/// it stays the same across launches. Changes go through `BookmarkStore`, so every window and the Bookmarks page
/// show them at once.
@available(macOS 15.4, *)
@MainActor
final class BridgeBookmarks: BridgeNamespace {
    static let name = "bookmarks"
    static let permission = "bookmarks"
    /// The extensions it answers: one profile's.
    weak var host: ExtensionHost?
    private var store: BookmarkStore { .shared }
    /// Kept, so a call after shutdown still reads only this profile's tree.
    private let profile: UUID
    init(host: ExtensionHost) { self.host = host; profile = host.profileID }
    /// The tree as last told to listening extensions, to work out what changed.
    private var lastSeen: [String: BookmarksAPI.Placed]?
    private var watching: SignalToken?
    private var watchingImports: SignalToken?

    func call(_ fn: String, args: [Any], extensionID: String) async throws -> Any? {
        _ = try liveHost()
        await withCheckedContinuation { done in store.whenLoaded { done.resume() } }
        var tree = store.tree(profile)
        let before = tree
        defer { if tree != before { store.set(tree, for: profile) } }
        return try BookmarksAPI.call(fn, args: args, in: &tree)
    }

    // MARK: Events

    func startEvents() {
        guard watching == nil else { return }
        lastSeen = BookmarksAPI.snapshot(store.tree(profile))
        watching = store.changed.observe { [weak self] changed in
            guard let self, changed == nil || changed == self.profile else { return }
            self.announceChanges()
        }
        watchingImports = store.importing.observe { [weak self] change in
            guard let self, change.profile == self.profile else { return }
            // Changes made before it belong outside it; its own onCreated events land between the two.
            self.announceChanges()
            self.host?.bridge.emit(change.started ? "bookmarks.onImportBegan" : "bookmarks.onImportEnded", [])
        }
    }

    func shutDown() {
        watching = nil
        watchingImports = nil
        host = nil
    }

    /// The bookmarks changed: work out what, and tell listening extensions as Chrome would.
    private func announceChanges() {
        guard let before = lastSeen, let host else { return }
        let tree = store.tree(profile)
        let after = BookmarksAPI.snapshot(tree)
        lastSeen = after
        let bridge = host.bridge
        guard ["bookmarks.onCreated", "bookmarks.onRemoved", "bookmarks.onChanged", "bookmarks.onMoved", "bookmarks.onChildrenReordered"]
            .contains(where: { bridge.isListened($0) }) else { return }
        for id in after.keys.sorted() where before[id] == nil {
            bridge.emit("bookmarks.onCreated", [id, BookmarksAPI.node(id, in: tree, depth: 0, index: after[id]?.index)])
        }
        for (id, was) in before where after[id] == nil {
            var gone: [String: Any] = ["id": id, "title": was.title, "parentId": was.parentId, "index": was.index]
            if let url = was.url { gone["url"] = url }
            bridge.emit("bookmarks.onRemoved", [id, ["parentId": was.parentId, "index": was.index, "node": gone] as [String: Any]])
        }
        // A node moved when its parent changed, or its place among the siblings that were there both times did:
        // one page added or removed doesn't count as moving everything after it.
        let common = Set(before.keys).intersection(after.keys)
        let beforeOrder = Self.childOrder(before), afterOrder = Self.childOrder(after)
        let wasAt = Self.positions(beforeOrder, keeping: common), nowAt = Self.positions(afterOrder, keeping: common)
        for id in common {
            guard let was = before[id], let now = after[id] else { continue }
            if was.title != now.title || was.url != now.url {
                var change: [String: Any] = ["title": now.title]
                if let url = now.url { change["url"] = url }
                bridge.emit("bookmarks.onChanged", [id, change])
            }
            let moved = was.parentId != now.parentId
                || wasAt[id] != nowAt[id]
            if moved {
                bridge.emit("bookmarks.onMoved", [id, ["parentId": now.parentId, "index": now.index, "oldParentId": was.parentId, "oldIndex": was.index] as [String: Any]])
            }
        }
        for (parent, childIds) in Self.reordered(before: beforeOrder, after: afterOrder) {
            bridge.emit("bookmarks.onChildrenReordered", [parent, ["childIds": childIds] as [String: Any]])
        }
    }

    /// Each folder's children in order.
    private static func childOrder(_ tree: [String: BookmarksAPI.Placed]) -> [String: [String]] {
        Dictionary(grouping: tree, by: \.value.parentId).mapValues { $0.sorted { $0.value.index < $1.value.index }.map(\.key) }
    }

    /// Each kept node's place among its kept siblings, so comparing two moments is one lookup per node.
    static func positions(_ order: [String: [String]], keeping: Set<String>) -> [String: Int] {
        var at: [String: Int] = [:]
        for children in order.values {
            for (index, id) in children.filter(keeping.contains).enumerated() { at[id] = index }
        }
        return at
    }

    /// Folders whose children are the same but reordered beyond what one move explains, as a sort does; their onMoved
    /// events still fire. A single move is onMoved alone, as in Chrome.
    static func reordered(before: [String: [String]], after: [String: [String]]) -> [(parent: String, childIds: [String])] {
        after.keys.sorted().compactMap { parent in
            guard let was = before[parent], let now = after[parent], was != now, Set(was) == Set(now), was.count == now.count,
                  !isOneMove(was, now) else { return nil }
            return (parent, now)
        }
    }

    /// Whether taking one child out and putting it back elsewhere turns `was` into `now`.
    static func isOneMove(_ was: [String], _ now: [String]) -> Bool {
        was.indices.contains { index in
            var rest = was
            let moved = rest.remove(at: index)
            return rest == now.filter { $0 != moved }
        }
    }
}

/// Chrome's bookmarks API over a profile's `BookmarkTree`: its ids, nodes, searches and changes, as Chrome answers.
@MainActor
enum BookmarksAPI {
    static let root = "0", bar = "1", other = "2"

    /// A node's place and content, for comparing one moment with the next.
    struct Placed: Equatable {
        let parentId: String
        let index: Int
        let title: String
        let url: String?
    }

    static func call(_ fn: String, args: [Any], in tree: inout BookmarkTree) throws -> Any? {
        switch fn {
        case "getTree": return [node(root, in: tree, depth: .max)]
        case "getSubTree":
            guard let id = args.string(0), exists(id, in: tree) else { throw BridgeError("Can't find bookmark") }
            return [node(id, in: tree, depth: .max)]
        case "get":
            let ids = (args.first as? [String]) ?? args.string(0).map { [$0] } ?? []
            guard ids.allSatisfy({ exists($0, in: tree) }) else { throw BridgeError("Can't find bookmark") }
            return nodes(ids, in: tree)
        case "getChildren":
            guard let id = args.string(0), exists(id, in: tree) else { throw BridgeError("Can't find bookmark") }
            return children(of: id, in: tree).enumerated().map { node($1, in: tree, depth: 0, index: $0) }
        case "getRecent":
            let count = max(1, Int(saturating: args.number(0) ?? 10))
            return nodes(tree.allPages.sorted { $0.added > $1.added }.prefix(count).map(\.id.uuidString), in: tree)
        case "search":
            return nodes(search(args.first, in: tree), in: tree)
        case "create":
            return node(try create(args.object(0), in: &tree), in: tree, depth: 0)
        case "update":
            guard let id = args.string(0) else { throw BridgeError("Can't find bookmark") }
            try update(id, args.object(1), in: &tree)
            return node(id, in: tree, depth: 0)
        case "move":
            guard let id = args.string(0) else { throw BridgeError("Can't find bookmark") }
            try move(id, args.object(1), in: &tree)
            return node(id, in: tree, depth: 0)
        case "remove", "removeTree":
            guard let id = args.string(0) else { throw BridgeError("Can't find bookmark") }
            try remove(id, tree: fn == "removeTree", in: &tree)
            return nil
        default:
            throw BridgeError.unsupported("bookmarks", fn)
        }
    }

    // MARK: Ids

    static func id(of item: UUID, in tree: BookmarkTree) -> String {
        item == tree.bar ? bar : item == tree.other ? other : item.uuidString
    }

    static func item(_ id: String, in tree: BookmarkTree) -> UUID? {
        switch id {
        case bar: return tree.bar
        case other: return tree.other
        default: return UUID(uuidString: id).flatMap { tree[$0] != nil ? $0 : nil }
        }
    }

    static func exists(_ id: String, in tree: BookmarkTree) -> Bool { id == root || item(id, in: tree) != nil }

    static func children(of id: String, in tree: BookmarkTree) -> [String] {
        if id == root { return [bar, other] }
        guard let folder = item(id, in: tree) else { return [] }
        return tree.children(of: folder).map { $0.id.uuidString }
    }

    static func parent(of id: String, in tree: BookmarkTree) -> String? {
        if id == root { return nil }
        if id == bar || id == other { return root }
        return item(id, in: tree).flatMap { tree.parent(of: $0) }.map { self.id(of: $0, in: tree) }
    }

    /// Nodes found here and there, without their children. Each folder they're in is numbered once, however many of
    /// them it holds.
    private static func nodes(_ ids: [String], in tree: BookmarkTree) -> [[String: Any]] {
        var places: [String: [String: Int]] = [:]
        return ids.map { id in
            guard let parent = parent(of: id, in: tree) else { return node(id, in: tree, depth: 0) }
            if places[parent] == nil {
                places[parent] = Dictionary(children(of: parent, in: tree).enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            }
            return node(id, in: tree, depth: 0, index: places[parent]?[id])
        }
    }

    /// `index`: its place in its folder when the caller is already going through that folder. Looking it up reads the
    /// whole folder.
    static func node(_ id: String, in tree: BookmarkTree, depth: Int, index: Int? = nil) -> [String: Any] {
        let found = item(id, in: tree).flatMap { tree[$0] }
        let title = id == root ? "" : found.map { BookmarkStore.name(of: $0.id, in: tree) } ?? ""
        var node: [String: Any] = ["id": id, "title": title, "syncing": false]
        if let parent = parent(of: id, in: tree) {
            node["parentId"] = parent
            node["index"] = index ?? children(of: parent, in: tree).firstIndex(of: id) ?? 0
        }
        if let found { node["dateAdded"] = found.added.timeIntervalSince1970 * 1000 }
        if let url = found?.url {
            node["url"] = url.absoluteString
        } else {
            if id == bar { node["folderType"] = "bookmarks-bar" }
            if id == other { node["folderType"] = "other" }
            if depth > 0 { node["children"] = children(of: id, in: tree).enumerated().map { self.node($1, in: tree, depth: depth - 1, index: $0) } }
        }
        return node
    }

    /// `search("text")` matches title or address, every word; `search({ query, url, title })` as Chrome does.
    static func search(_ query: Any?, in tree: BookmarkTree) -> [String] {
        let pages = tree.allPages
        func words(_ text: String) -> [String] { text.lowercased().split(separator: " ").map(String.init) }
        func matches(_ page: BookmarkItem, _ words: [String]) -> Bool {
            words.allSatisfy { page.title.lowercased().contains($0) || (page.url?.absoluteString.lowercased().contains($0) ?? false) }
        }
        if let text = query as? String {
            let typed = words(text)
            guard !typed.isEmpty else { return [] }
            return pages.filter { matches($0, typed) }.map(\.id.uuidString)
        }
        let options = query as? [String: Any] ?? [:]
        return pages.filter { page in
            if let url = options.string("url"), page.url?.absoluteString != url { return false }
            if let title = options.string("title"), page.title != title { return false }
            if let text = options.string("query"), !text.isEmpty { return matches(page, words(text)) }
            return true
        }.map(\.id.uuidString)
    }

    // MARK: Changing

    private static func address(_ text: String) throws -> URL {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else {
            throw BridgeError("Bookmarks hold web addresses")
        }
        return url
    }

    /// A page or folder, in Other Bookmarks unless a parent is given.
    static func create(_ details: [String: Any], in tree: inout BookmarkTree) throws -> String {
        let parentID = details.string("parentId") ?? other
        guard parentID != root, let folder = item(parentID, in: tree), tree[folder]?.isFolder == true else { throw BridgeError("Can't find parent bookmark node") }
        let title = details.string("title") ?? ""
        let index = details.number("index").map { max(0, Int(saturating: $0)) }
        let made: BookmarkItem
        if let text = details.string("url") {
            let url = try address(text)
            made = .page(url, title: title.isEmpty ? (url.host() ?? text) : title)
        } else {
            made = .folder(title.isEmpty ? String(localized: "New Folder", comment: "Name of a folder an extension makes without giving it one.") : title)
        }
        tree.add(made, to: folder, at: index)
        return made.id.uuidString
    }

    static func update(_ id: String, _ changes: [String: Any], in tree: inout BookmarkTree) throws {
        guard let uuid = item(id, in: tree), !tree.isRoot(uuid) else { throw BridgeError("Can't modify the root bookmark folders") }
        if let title = changes.string("title") { tree.rename(uuid, to: title) }
        if let text = changes.string("url") {
            guard tree[uuid]?.isFolder == false else { throw BridgeError("Folders have no address") }
            tree.setURL(uuid, to: try address(text))
        }
    }

    static func move(_ id: String, _ destination: [String: Any], in tree: inout BookmarkTree) throws {
        guard let uuid = item(id, in: tree), !tree.isRoot(uuid) else { throw BridgeError("Can't modify the root bookmark folders") }
        let target = destination.string("parentId").flatMap { item($0, in: tree) } ?? tree.parent(of: uuid)
        guard let target, tree[target]?.isFolder == true else { throw BridgeError("Can't find parent bookmark node") }
        let count = tree.children(of: target).count
        // As Chrome reads it: a place among the siblings before the move.
        let index = destination.number("index").map { min(max(0, Int(saturating: $0)), count) } ?? count
        guard tree.move([uuid], to: target, at: index) else { throw BridgeError("Can't move a folder there") }
    }

    static func remove(_ id: String, tree whole: Bool, in tree: inout BookmarkTree) throws {
        guard let uuid = item(id, in: tree), !tree.isRoot(uuid) else { throw BridgeError("Can't remove the root bookmark folders") }
        if !whole, tree[uuid]?.isFolder == true, !tree.children(of: uuid).isEmpty { throw BridgeError("Can't remove non-empty folder (use recursive to remove a tree)") }
        tree.remove([uuid])
    }

    // MARK: Comparing

    static func snapshot(_ tree: BookmarkTree) -> [String: Placed] {
        var all: [String: Placed] = [:]
        var queue = [root]
        while let id = queue.popLast() {
            for (index, kid) in children(of: id, in: tree).enumerated() {
                let found = item(kid, in: tree).flatMap { tree[$0] }
                all[kid] = Placed(parentId: id, index: index, title: found.map { BookmarkStore.name(of: $0.id, in: tree) } ?? "", url: found?.url?.absoluteString)
                queue.append(kid)
            }
        }
        return all
    }
}
