import Foundation

/// The first sync on a Mac that already has a library: a merge, never a replace. Items match by ID first, then a
/// space by name in the same profile, a folder by name and a pinned page by address in the same place, a favorite by
/// address in the same profile, a profile by name. What matched takes iCloud's version; what's only here is added
/// next to where it sits here. Nothing here is ever dropped.
enum SyncMerge {
    struct Result {
        var aliases: SyncAliases
        /// iCloud's records with this Mac's own added.
        var items: [String: SyncItem]
        /// How many of this Mac's items iCloud didn't have.
        var added: Int
        /// This Mac's items it went through, by their IDs here: all but those of kinds that are off.
        var seen: Set<UUID> = []

        /// The matches made, with the `earlier` ones of items it didn't go through: a kind that's off is still matched
        /// when it's turned on again.
        func matches(keeping earlier: SyncAliases) -> SyncAliases {
            var kept = aliases
            for (local, server) in earlier.toServer where !seen.contains(local) && !seen.contains(server) && kept.local(server) == server {
                kept.link(local: local, server: server)
            }
            return kept
        }
    }

    private struct Node {
        var name: String
        var id: UUID
        var body: SyncBody
        var position: String
    }

    /// `previous`: the matches an earlier first sync made (sync turned off and on, iCloud's copy reset), tried first.
    static func merge(local library: SyncLibrary, server: [String: SyncItem], previous: SyncAliases = SyncAliases(), now: Date = Date()) -> Result {
        let local = SyncMapping.export(library, previous: [:], aliases: SyncAliases(), now: now).items
        var aliases = SyncAliases()
        var items = server
        var added = 0
        let serverNodes = nodes(server)
        let localNodes = nodes(local)
        let serverNames = Set(server.keys)
        var matched: Set<String> = []
        var serverTaken: Set<String> = []

        func link(_ node: Node, to serverName: String) {
            matched.insert(node.name)
            serverTaken.insert(serverName)
            if let serverID = SyncName.id(serverName) { aliases.link(local: node.id, server: serverID) }
        }
        // Every item iCloud has under the same ID first, so no other item's match can take its record (#962).
        for node in localNodes where serverNames.contains(node.name) { link(node, to: node.name) }
        func byID(_ node: Node) -> Bool {
            if matched.contains(node.name) { return true }
            let earlier = previous.server(node.id)
            guard earlier != node.id else { return false }
            let name = "\(node.name.prefix { $0 != "." }).\(earlier.uuidString)"
            guard serverNames.contains(name), !serverTaken.contains(name) else { return false }
            link(node, to: name)
            return true
        }
        func normalized(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        // Profiles: by ID, then by name.
        for node in localNodes.filter({ if case .profile = $0.body { true } else { false } }) {
            guard !byID(node), case .profile(let mine) = node.body else { continue }
            let name = normalized(mine.name ?? "")
            if !name.isEmpty, let other = serverNodes.first(where: { n in
                guard !serverTaken.contains(n.name), case .profile(let theirs) = n.body else { return false }
                return normalized(theirs.name ?? "") == name
            }) { link(node, to: other.name) }
        }
        // Spaces: by ID, then by name on the same profile.
        for node in localNodes.filter({ if case .space = $0.body { true } else { false } }) {
            guard !byID(node), case .space(let mine) = node.body else { continue }
            let name = normalized(mine.look.name), profile = aliases.server(mine.profile)
            if let other = serverNodes.first(where: { n in
                guard !serverTaken.contains(n.name), case .space(let theirs) = n.body else { return false }
                return theirs.profile == profile && normalized(theirs.look.name) == name
            }) { link(node, to: other.name) }
        }
        // Folders, outer ones first: by ID, then by name in the same place.
        var folders = localNodes.filter { if case .folder = $0.body { true } else { false } }
        let folderParent = Dictionary(folders.map { n -> (UUID, UUID?) in
            if case .folder(let f) = n.body { (n.id, f.parent) } else { (n.id, nil) }
        }, uniquingKeysWith: { a, _ in a })
        // Depths worked out once, not walked up for each comparison (#961).
        let depths = FolderDepths.of(folderParent)
        folders.sort { (depths[$0.id] ?? 0) < (depths[$1.id] ?? 0) }
        // iCloud's folders by place and name, in record order; `next` skips the ones already taken.
        struct Place: Hashable { var space: UUID, parent: UUID?, name: String, live: Bool }
        var serverFolders: [Place: (names: [String], next: Int)] = [:]
        for n in serverNodes {
            guard case .folder(let theirs) = n.body else { continue }
            serverFolders[Place(space: theirs.space, parent: theirs.parent, name: normalized(theirs.name), live: theirs.live != nil), default: ([], 0)].names.append(n.name)
        }
        for node in folders {
            guard !byID(node), case .folder(let mine) = node.body else { continue }
            let place = Place(space: aliases.server(mine.space), parent: mine.parent.map(aliases.server), name: normalized(mine.name), live: mine.live != nil)
            guard var found = serverFolders[place] else { continue }
            while found.next < found.names.count, serverTaken.contains(found.names[found.next]) { found.next += 1 }
            serverFolders[place] = found
            if found.next < found.names.count { link(node, to: found.names[found.next]) }
        }
        // Pinned pages: by ID, then by address in the same space and folder. Looked up by place, for big libraries.
        var serverPages: [String: [String]] = [:], serverFavorites: [String: [String]] = [:]
        for n in serverNodes {
            if case .page(let p) = n.body { serverPages["\(p.space) \(p.parent?.uuidString ?? "") \(TabManager.pinnedKey(p.url))", default: []].append(n.name) }
            if case .favorite(let f) = n.body { serverFavorites["\(f.profile) \(TabManager.pinnedKey(f.url))", default: []].append(n.name) }
        }
        for node in localNodes.filter({ if case .page = $0.body { true } else { false } }) {
            guard !byID(node), case .page(let mine) = node.body else { continue }
            let key = "\(aliases.server(mine.space)) \(mine.parent.map(aliases.server)?.uuidString ?? "") \(TabManager.pinnedKey(mine.url))"
            if let other = serverPages[key]?.first(where: { !serverTaken.contains($0) }) { link(node, to: other) }
        }
        // Favorites: by ID, then by address in the same profile.
        for node in localNodes.filter({ if case .favorite = $0.body { true } else { false } }) {
            guard !byID(node), case .favorite(let mine) = node.body else { continue }
            let key = "\(aliases.server(mine.profile)) \(TabManager.pinnedKey(mine.url))"
            if let other = serverFavorites[key]?.first(where: { !serverTaken.contains($0) }) { link(node, to: other) }
        }

        // Open tabs: by ID, then the same page open in the same space, so a page both Macs had open is one tab.
        if let here = library.openTabs, library.choices.syncsOpenTabs {
            var inICloud: Set<UUID> = [], open: Set<UUID> = []
            var byPage: [String: [UUID]] = [:]
            for (name, item) in server.sorted(by: { $0.key < $1.key }) {
                guard case .openTabs(let record) = item.body, name.hasPrefix("tabs."), let space = SyncName.id(name) else { continue }
                inICloud.formUnion(record.closed.keys)
                for tab in SyncOrder.sorted(record.tabs, key: \.position, id: \.id) {
                    inICloud.insert(tab.id)
                    open.insert(tab.id)
                    byPage["\(space) \(TabManager.pinnedKey(tab.url))", default: []].append(tab.id)
                }
            }
            let mine = Set(here.spaces.values.flatMap { $0.map(\.id) })
            var taken: Set<UUID> = []
            for (space, tabs) in here.spaces.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
                for tab in tabs where !inICloud.contains(tab.id) {
                    let earlier = previous.server(tab.id)
                    let other = earlier != tab.id && open.contains(earlier) && !taken.contains(earlier) ? earlier
                        : byPage["\(aliases.server(space)) \(TabManager.pinnedKey(tab.url))"]?.first { !taken.contains($0) && !mine.contains($0) }
                    guard let other else { continue }
                    taken.insert(other)
                    aliases.link(local: tab.id, server: other)
                }
            }
        }

        // What's only here joins iCloud's lists next to the item it follows here.
        func group(_ body: SyncBody, server isServer: Bool) -> String? {
            let map: (UUID) -> UUID = { isServer ? $0 : aliases.server($0) }
            switch body {
            case .profile: return "profiles"
            case .space: return "spaces"
            case .favorite(let f): return "favorites \(map(f.profile))"
            case .page(let p): return "tree \(map(p.space)) \(p.parent.map(map)?.uuidString ?? "")"
            case .folder(let f): return "tree \(map(f.space)) \(f.parent.map(map)?.uuidString ?? "")"
            default: return nil
            }
        }
        var serverGroups: [String: [Node]] = [:]
        for node in serverNodes { if let g = group(node.body, server: true) { serverGroups[g, default: []].append(node) } }
        var localGroups: [String: [Node]] = [:]
        for node in localNodes { if let g = group(node.body, server: false) { localGroups[g, default: []].append(node) } }
        // Groups in name order, so no write depends on dictionary order.
        for (g, mine) in localGroups.sorted(by: { $0.key < $1.key }) {
            let theirs = SyncOrder.sorted(serverGroups[g] ?? [], key: \.position, id: \.id)
            guard mine.contains(where: { !matched.contains($0.name) }) else { continue }
            var order = theirs.map(\.name)
            var cursor = 0
            for node in SyncOrder.sorted(mine, key: \.position, id: \.id) {
                if matched.contains(node.name) {
                    let serverName = name(of: node, aliases)
                    if let at = order.firstIndex(of: serverName) { cursor = max(cursor, at + 1) }
                    continue
                }
                order.insert(node.name, at: min(cursor, order.count))
                cursor += 1
            }
            // One ID per name, so `keys` can keep iCloud's places.
            var idOf: [String: UUID] = [:]
            for name in order { idOf[name] = SyncName.id(name) ?? UUID() }
            var existing: [UUID: String] = [:]
            for node in theirs { if let id = idOf[node.name] { existing[id] = node.position } }
            let keys = SyncOrder.keys(for: order.compactMap { idOf[$0] }, existing: existing)
            for node in mine where !matched.contains(node.name) {
                guard let id = idOf[node.name], let key = keys[id] else { continue }
                items[node.name] = SyncItem(rewritten(node.body, position: key, aliases: aliases), modified: now)
                added += 1
            }
            // iCloud's own may have new places too, where an item went between two of them.
            for node in theirs {
                guard let id = idOf[node.name], let key = keys[id], key != node.position, let item = server[node.name] else { continue }
                items[node.name] = SyncItem(rewritten(node.body, position: key, aliases: SyncAliases()), modified: item.modified)
            }
        }

        // Splits and favorites kept side by side, in the spaces and profiles both have: iCloud's, then this Mac's whose
        // pages are in none of those.
        func splits(_ mine: [PinnedSplit], joining theirs: [PinnedSplit]) -> [PinnedSplit] {
            var taken = Set(theirs.flatMap(\.ids)), joined = theirs
            for split in mine {
                guard let split = split.layout.withPages(split.ids.map(aliases.server)).map(PinnedSplit.init(layout:)), taken.isDisjoint(with: split.ids) else { continue }
                taken.formUnion(split.ids)
                joined.append(split)
            }
            return joined
        }
        for node in localNodes where matched.contains(node.name) {
            let name = name(of: node, aliases)
            switch (node.body, items[name]?.body) {
            case (.space(let mine), .space(var theirs)?):
                let all = splits(mine.splits, joining: theirs.splits)
                guard all.count > theirs.splits.count else { continue }
                theirs.splits = all
                items[name] = SyncItem(.space(theirs), modified: now)
            case (.profile(let mine), .profile(var theirs)?):
                let all = splits(mine.favoriteSplits, joining: theirs.favoriteSplits)
                guard all.count > theirs.favoriteSplits.count else { continue }
                theirs.favoriteSplits = all
                items[name] = SyncItem(.profile(theirs), modified: now)
            default: continue
            }
        }

        // Site rules: iCloud's, then this Mac's for sites iCloud has no rule for.
        if case .rules(let mine)? = local[SyncName.rules]?.body {
            let theirs: [SiteRoutes.Route] = if case .rules(let r)? = server[SyncName.rules]?.body { r.routes.rules } else { [] }
            var routes = theirs
            for var route in mine.routes.rules where !theirs.contains(where: { $0.id == route.id || ($0.site == route.site && $0.match == route.match) }) {
                route.spaceID = aliases.server(route.spaceID)
                routes.append(route)
            }
            if routes.count != theirs.count || server[SyncName.rules] == nil {
                items[SyncName.rules] = SyncItem(.rules(SyncRules(routes: routes)), modified: now)
            }
        }
        // Preferences: iCloud's where it has one, this Mac's for the rest.
        if case .settings(let mine)? = local[SyncName.settings]?.body {
            let theirs: [String: SyncSettings.Entry] = if case .settings(let s)? = server[SyncName.settings]?.body { s.values } else { [:] }
            var values = theirs
            for (key, entry) in mine.values where entry.value != nil {
                let named = SyncPreferences.renamed(key, aliases.server)
                if values[named] == nil { values[named] = entry }
            }
            if values != theirs || server[SyncName.settings] == nil {
                items[SyncName.settings] = SyncItem(.settings(SyncSettings(values: values)), modified: now)
            }
        }
        var seen = Set(localNodes.map(\.id))
        if library.choices.syncsOpenTabs, let here = library.openTabs { seen.formUnion(here.spaces.values.flatMap { $0.map(\.id) }) }
        return Result(aliases: aliases, items: items, added: added, seen: seen)
    }

    /// The record name an item has in iCloud.
    private static func name(of node: Node, _ aliases: SyncAliases) -> String {
        let id = aliases.server(node.id)
        return switch node.body {
        case .space: SyncName.space(id)
        case .profile: SyncName.profile(id)
        case .page: SyncName.page(id)
        case .folder: SyncName.folder(id)
        case .favorite: SyncName.favorite(id)
        default: node.name
        }
    }

    private static func nodes(_ items: [String: SyncItem]) -> [Node] {
        items.compactMap { name, item in
            guard let id = SyncName.id(name) else { return nil }
            let body = item.body
            let position: String
            switch body {
            case .space(let v): position = v.position
            case .profile(let v): position = v.position
            case .page(let v): position = v.position
            case .folder(let v): position = v.position
            case .favorite(let v): position = v.position
            default: return nil
            }
            return Node(name: name, id: id, body: body, position: position)
        }.sorted { $0.name < $1.name }
    }

    /// The item as iCloud will have it: its place, and its space, folder and profile by their iCloud IDs.
    private static func rewritten(_ body: SyncBody, position: String, aliases: SyncAliases) -> SyncBody {
        let map = aliases.server
        switch body {
        case .space(var v):
            v.position = position
            v.profile = map(v.profile)
            v.splits = v.splits.compactMap { split in split.layout.withPages(split.ids.map(map)).map(PinnedSplit.init(layout:)) }
            return .space(v)
        case .profile(var v):
            v.position = position
            v.favoriteSplits = v.favoriteSplits.compactMap { split in split.layout.withPages(split.ids.map(map)).map(PinnedSplit.init(layout:)) }
            return .profile(v)
        case .page(var v):
            v.position = position
            v.space = map(v.space)
            v.parent = v.parent.map(map)
            return .page(v)
        case .folder(var v):
            v.position = position
            v.space = map(v.space)
            v.parent = v.parent.map(map)
            return .folder(v)
        case .favorite(var v):
            v.position = position
            v.profile = map(v.profile)
            return .favorite(v)
        default:
            return body
        }
    }
}
