import Foundation

/// File › Export Your Data…'s bookmarks file: the Netscape bookmarks HTML every browser imports. One folder per space,
/// in the sidebar's order, holding its pinned pages and folders as the sidebar nests them (a split's pages one after
/// another) and, when asked, its open tabs. Favorites, which every space of a profile shares, are a folder of their own.
/// With more than one profile of yours, each is a folder around its favorites and spaces.
enum BookmarksExport {
    indirect enum Node: Equatable {
        case page(title: String, url: URL)
        case folder(name: String, children: [Node])
    }

    /// Not plain "Favorites": at the top of a file, an importer can take that for a browser's own folder.
    static var favoritesName: String {
        String(localized: "Zigzag Favorites", comment: "Folder in an exported bookmarks file holding the favorites. Zigzag is a name.")
    }

    /// The file as a list: each page or folder with how many folders it's inside, a folder's contents right after it.
    /// Flat, so folders thousands deep are made and written without recursion (#941).
    typealias Outline = [(depth: Int, entry: Entry)]

    enum Entry: Equatable {
        case page(title: String, url: URL)
        case folder(name: String)
    }

    static func tree(_ backup: ZigzagBackup) -> [Node] { nodes(outline(backup)) }

    /// Whether a page goes in the file: a web page. Other browsers can't open Zigzag's own pages or a kept new tab.
    static func exports(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") }

    static func outline(_ backup: ZigzagBackup) -> Outline {
        let open = Dictionary((backup.openTabs ?? []).map { ($0.spaceID, $0.rows.flatMap { $0 }) }, uniquingKeysWith: { a, _ in a })
        func profile(ofSpace id: UUID) -> UUID { backup.spaceProfiles[id.uuidString] ?? Profile.defaultID }
        func profile(ofFavorite id: UUID) -> UUID { backup.favoriteProfiles[id.uuidString] ?? Profile.defaultID }
        let profiles = backup.profiles.isEmpty ? [ProfileInfo(id: Profile.defaultID)] : backup.profiles
        let known = Set(profiles.map(\.id))
        var result: Outline = []
        func contents(of id: UUID, depth: Int) {
            let favorites = backup.favorites.filter { mark in
                let owner = profile(ofFavorite: mark.id)
                return exports(mark.url) && (owner == id || (id == Profile.defaultID && !known.contains(owner)))
            }
            if !favorites.isEmpty {
                result.append((depth, .folder(name: favoritesName)))
                result += favorites.map { (depth + 1, .page(title: $0.title, url: $0.url)) }
            }
            for space in backup.spaces {
                let owner = profile(ofSpace: space.id)
                guard owner == id || (id == Profile.defaultID && !known.contains(owner)) else { continue }
                result.append((depth, .folder(name: space.name)))
                result += pinnedOutline(space).map { (depth + 1 + $0.depth, $0.entry) }
                if let tabs = open[space.id]?.filter({ exports($0.url) }), !tabs.isEmpty {
                    result.append((depth + 1, .folder(name: String(localized: "Open Tabs", comment: "Folder in an exported bookmarks file holding a space's open tabs, not pinned ones."))))
                    result += tabs.map { (depth + 2, .page(title: $0.customTitle ?? $0.title, url: $0.url)) }
                }
            }
        }
        // AI Apps isn't one of yours: its space is in none of your lists.
        let yours = profiles.filter { !$0.isHeadless }
        guard yours.count > 1 else {
            contents(of: Profile.defaultID, depth: 0)
            return result
        }
        for profile in yours {
            result.append((0, .folder(name: profile.displayName)))
            contents(of: profile.id, depth: 1)
        }
        return result
    }

    /// A space's pinned pages and folders as the sidebar shows them: each level in the order its first page comes, an
    /// empty folder at the top of where it sits.
    static func pinned(_ space: SpaceInfo) -> [Node] { nodes(pinnedOutline(space)) }

    static func pinnedOutline(_ space: SpaceInfo) -> Outline {
        let tidy = Library.tidied(space.bookmarks, space.folders ?? [], space.pinnedSplits ?? [])
        let pages = tidy.bookmarks, folders = tidy.folders
        let position = Dictionary(pages.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var folderOf: [UUID: UUID] = [:]
        for folder in folders { for id in folder.bookmarkIDs { folderOf[id] = folder.id } }
        var first = FolderFirstPages(folders, position: position)
        let pagesIn = Dictionary(grouping: pages.indices, by: { folderOf[pages[$0].id] })
        let childrenOf = Dictionary(grouping: folders.indices, by: { folders[$0].parentID })
        func units(_ parent: UUID?) -> [(at: Int, order: Int, page: Int?, folder: Int?)] {
            var units: [(at: Int, order: Int, page: Int?, folder: Int?)] = []
            for i in pagesIn[parent] ?? [] { units.append((i, i, i, nil)) }
            for i in childrenOf[parent] ?? [] { units.append((first(folders[i].id), pages.count + i, nil, i)) }
            return units.sorted { ($0.at, $0.order) < ($1.at, $1.order) }
        }
        var result: Outline = []
        var emitted: Set<UUID> = []
        var levels = [(units: units(nil), next: 0)]
        while let top = levels.indices.last {
            guard levels[top].next < levels[top].units.count else { levels.removeLast(); continue }
            let unit = levels[top].units[levels[top].next]
            levels[top].next += 1
            if let i = unit.page, exports(pages[i].url) { result.append((top, .page(title: pages[i].title, url: pages[i].url))) }
            if let i = unit.folder, emitted.insert(folders[i].id).inserted {
                result.append((top, .folder(name: folders[i].name)))
                levels.append((units(folders[i].id), 0))
            }
        }
        return result
    }

    /// The nested nodes an outline lists.
    static func nodes(_ outline: Outline) -> [Node] {
        var levels: [(name: String, children: [Node])] = [("", [])]
        func close() {
            let done = levels.removeLast()
            levels[levels.count - 1].children.append(.folder(name: done.name, children: done.children))
        }
        for (depth, entry) in outline {
            while levels.count > depth + 1 { close() }
            switch entry {
            case .page(let title, let url): levels[levels.count - 1].children.append(.page(title: title, url: url))
            case .folder(let name): levels.append((name, []))
            }
        }
        while levels.count > 1 { close() }
        return levels[0].children
    }

    /// The outline of nested nodes.
    static func outline(_ nodes: [Node]) -> Outline {
        var result: Outline = []
        var levels = [(nodes: nodes, next: 0)]
        while let top = levels.indices.last {
            guard levels[top].next < levels[top].nodes.count else { levels.removeLast(); continue }
            let node = levels[top].nodes[levels[top].next]
            levels[top].next += 1
            switch node {
            case .page(let title, let url): result.append((top, .page(title: title, url: url)))
            case .folder(let name, let children):
                result.append((top, .folder(name: name)))
                levels.append((children, 0))
            }
        }
        return result
    }

    static func html(_ nodes: [Node]) -> String { html(outline(nodes)) }

    static func html(_ outline: Outline) -> String {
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
        // Indents stop growing at a hundred levels: thousands deep, they'd make a file of gigabytes (#941).
        func indent(_ depth: Int) -> String { String(repeating: "    ", count: min(depth, 100)) }
        var open = 0
        for (depth, entry) in outline {
            while open > depth { out += "\(indent(open))</DL><p>\n"; open -= 1 }
            let pad = indent(depth + 1)
            switch entry {
            case .page(let title, let url):
                out += "\(pad)<DT><A HREF=\"\(escape(url.absoluteString, quotes: true))\">\(escape(title.isEmpty ? url.absoluteString : title))</A>\n"
            case .folder(let name):
                out += "\(pad)<DT><H3>\(escape(name))</H3>\n\(pad)<DL><p>\n"
                open += 1
            }
        }
        while open > 0 { out += "\(indent(open))</DL><p>\n"; open -= 1 }
        return out + "</DL><p>\n"
    }

    /// Text for HTML: `&`, `<` and `>`, and in an attribute `"` too.
    static func escape(_ text: String, quotes: Bool = false) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"" where quotes: result += "&quot;"
            case "\n", "\r": result += " "
            default: result.append(character)
            }
        }
        return result
    }
}
