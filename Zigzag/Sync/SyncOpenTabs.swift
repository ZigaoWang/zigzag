import Foundation

/// An open tab as sync carries it (#595): its page, what it's called, its place and nesting, and when it last
/// changed. Its history, form data and scroll position stay on its Mac.
struct SyncTab: Codable, Equatable {
    var id: UUID
    var url: URL
    var title: String
    /// A name you gave it.
    var name: String?
    /// Its place among the space's open tabs (`SyncOrder`); unused for a tab as this Mac reads it.
    var position: String = ""
    /// The tab it's nested under, and its tab group.
    var parent: UUID?
    var group: UUID?
    var modified: Date

    /// The same page, name and place in the tree, whenever each changed.
    func sameFields(as other: SyncTab) -> Bool {
        url == other.url && title == other.title && name == other.name && parent == other.parent && group == other.group
    }
}

/// One space's open tabs, `tabs.<space>`: every Mac's, put together. A tab goes only when a Mac closes it, noted here
/// with when, so a tab that's simply missing on a Mac (a session that didn't come back) is never taken as closed.
struct SyncOpenTabs: Codable {
    static let type = "OpenTabs"
    static let knownKeys: Set<String> = ["tabs", "closed", "groups", "splits", "ordered"]
    /// How long a close is remembered, and how many at most.
    static let closesKept: TimeInterval = 30 * 24 * 3600
    static let mostCloses = 1000

    var tabs: [SyncTab] = []
    /// Tabs closed on some Mac, by ID, and when.
    var closed: [UUID: Date] = [:]
    var groups: [TabGroup] = []
    var splits: [TabManager.SplitPair] = []
    /// When the order last changed, on whichever Mac.
    var ordered: Date = .distantPast

    private enum CodingKeys: String, CodingKey { case tabs, closed, groups, splits, ordered }

    init(tabs: [SyncTab] = [], closed: [UUID: Date] = [:], groups: [TabGroup] = [], splits: [TabManager.SplitPair] = [], ordered: Date = .distantPast) {
        self.tabs = tabs
        self.closed = closed
        self.groups = groups
        self.splits = splits
        self.ordered = ordered
    }

    private struct Lenient<T: Decodable>: Decodable {
        var value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One tab, group or split that can't be read leaves the rest.
        tabs = ((try? c.decodeIfPresent([Lenient<SyncTab>].self, forKey: .tabs)) ?? []).compactMap(\.value)
        let closed = (try? c.decodeIfPresent([String: Date].self, forKey: .closed)) ?? [:]
        self.closed = Dictionary(closed.compactMap { key, date in UUID(uuidString: key).map { ($0, date) } }, uniquingKeysWith: { max($0, $1) })
        groups = ((try? c.decodeIfPresent([Lenient<TabGroup>].self, forKey: .groups)) ?? []).compactMap(\.value)
        splits = ((try? c.decodeIfPresent([Lenient<TabManager.SplitPair>].self, forKey: .splits)) ?? []).compactMap(\.value)
        ordered = (try? c.decodeIfPresent(Date.self, forKey: .ordered)) ?? .distantPast
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(SyncOrder.sorted(tabs, key: \.position, id: \.id), forKey: .tabs)
        try c.encode(Dictionary(uniqueKeysWithValues: closed.map { ($0.key.uuidString, $0.value) }), forKey: .closed)
        try c.encode(groups.sorted { $0.id.uuidString < $1.id.uuidString }, forKey: .groups)
        try c.encode(splits, forKey: .splits)
        try c.encode(ordered, forKey: .ordered)
    }

    /// Whether a tab is still open, as these say: its last change came after any close of it.
    func isOpen(_ tab: SyncTab) -> Bool { closed[tab.id].map { tab.modified > $0 } ?? true }

    /// Two Macs' versions: every tab either has, each the later of the two; every close; the later order's places.
    static func merged(_ mine: SyncOpenTabs, _ theirs: SyncOpenTabs, ancestor: SyncOpenTabs?) -> SyncOpenTabs {
        var result = SyncOpenTabs()
        result.closed = mine.closed.merging(theirs.closed) { max($0, $1) }
        var tabs = Dictionary(theirs.tabs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for tab in mine.tabs where tabs[tab.id].map({ tab.modified > $0.modified }) ?? true { tabs[tab.id] = tab }
        result.tabs = Array(tabs.values).filter(result.isOpen)
        var groups = Dictionary(theirs.groups.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let mineWins = mine.ordered > theirs.ordered
        for group in mine.groups where groups[group.id] == nil || mineWins { groups[group.id] = group }
        result.groups = Array(groups.values)
        result.splits = SyncSession.merged(ancestor?.splits ?? [], mine.splits, theirs.splits, id: splitKey, mineWins: mineWins)
        result.ordered = max(mine.ordered, theirs.ordered)
        return result.tidied(now: max(mine.ordered, theirs.ordered, result.closed.values.max() ?? .distantPast))
    }

    static func splitKey(_ split: TabManager.SplitPair) -> String { split.ids.map(\.uuidString).joined(separator: " ") }

    /// Closes kept a while, splits of tabs it has, groups its tabs are in.
    func tidied(now: Date) -> SyncOpenTabs {
        var record = self
        var closes = closed.filter { now.timeIntervalSince($0.value) < Self.closesKept }
        if closes.count > Self.mostCloses {
            closes = Dictionary(uniqueKeysWithValues: closes.sorted { $0.value > $1.value }.prefix(Self.mostCloses).map { ($0.key, $0.value) })
        }
        record.closed = closes
        let ids = Set(tabs.map(\.id))
        var placed: Set<UUID> = []
        record.splits = splits.filter { split in
            guard split.ids.allSatisfy(ids.contains), placed.isDisjoint(with: split.ids) else { return false }
            placed.formUnion(split.ids)
            return true
        }
        let used = Set(tabs.compactMap(\.group))
        record.groups = groups.filter { used.contains($0.id) }
        return record
    }
}

/// This Mac's open tabs, as sync reads and lays them out.
struct SyncTabsHere: Equatable {
    /// Each synced space's open tabs, by this Mac's space ID, in their order across its everyday windows, each dated by
    /// when it last changed here.
    var spaces: [UUID: [SyncTab]] = [:]
    var groups: [UUID: TabGroup] = [:]
    var splits: [TabManager.SplitPair] = []
    /// Tabs closed here, with when (what Recently Closed holds).
    var closed: [UUID: Date] = [:]
    /// On screen, or playing sound: never closed or moved from another Mac.
    var protected: Set<UUID> = []
    /// When each space's order last changed here.
    var ordered: [UUID: Date] = [:]
    /// Archived here, with when: still open on the other Macs, and not laid out here again unless changed since.
    var setAside: [UUID: Date] = [:]

    static func == (a: SyncTabsHere, b: SyncTabsHere) -> Bool {
        a.spaces == b.spaces && a.groups == b.groups && a.splits == b.splits && a.closed == b.closed && a.protected == b.protected
            && a.ordered == b.ordered && a.setAside == b.setAside
    }

    /// The same tabs by other IDs (this Mac's to iCloud's, or back), the spaces as they are.
    func mapped(_ id: (UUID) -> UUID) -> SyncTabsHere {
        var result = self
        result.spaces = spaces.mapValues { tabs in tabs.map { tab in
            var tab = tab
            tab.id = id(tab.id)
            tab.parent = tab.parent.map(id)
            return tab
        } }
        result.splits = splits.map { split in
            var split = split
            split.left = id(split.left)
            split.right = id(split.right)
            split.more = split.more.map(id)
            return split
        }
        result.closed = Dictionary(closed.map { (id($0.key), $0.value) }, uniquingKeysWith: { max($0, $1) })
        result.protected = Set(protected.map(id))
        result.setAside = Dictionary(setAside.map { (id($0.key), $0.value) }, uniquingKeysWith: { max($0, $1) })
        return result
    }
}

extension SyncName {
    static func tabs(_ space: UUID) -> String { "tabs.\(space.uuidString)" }
}

extension SyncOpenTabs {
    /// `ids` with what only `others` has put after what it follows there.
    static func interleaved(_ ids: [UUID], with others: [UUID]) -> [UUID] {
        var result = ids
        var placed = Set(ids)
        var after: UUID?
        for id in others {
            if placed.contains(id) { after = id; continue }
            let at = after.flatMap { a in result.firstIndex(of: a) }.map { $0 + 1 } ?? 0
            result.insert(id, at: at)
            placed.insert(id)
            after = id
        }
        return result
    }

    // MARK: Tabs to records

    /// Each space's record from this Mac's tabs and the record as it was. Without tabs to read (open tabs off, no window
    /// yet), every record stays as it was. A space removed here takes its record with it.
    static func export(_ here: SyncTabsHere?, previous: [String: SyncItem], aliases: SyncAliases, now: Date, into items: inout [String: SyncItem]) {
        var records: [String: SyncOpenTabs] = [:]
        for (name, item) in previous { if case .openTabs(let record) = item.body { records[name] = record } }
        // A tab the first sync found open in iCloud too goes by iCloud's ID.
        guard var here = aliases.isEmpty ? here : here?.mapped(aliases.server) else {
            for name in records.keys { items[name] = previous[name] }
            return
        }
        // Every close, and each tab's latest version, in the spaces here.
        var closes: [UUID: Date] = [:]
        var latest: [UUID: (name: String, modified: Date)] = [:]
        for (name, record) in records {
            guard let server = SyncName.id(name), items[SyncName.space(server)] != nil else { continue }
            closes.merge(record.closed) { max($0, $1) }
            for tab in record.tabs where latest[tab.id].map({ tab.modified > $0.modified }) ?? true { latest[tab.id] = (name, tab.modified) }
        }
        // A tab closed or moved to another space on another Mac since, still here because it's on screen: not sent back.
        for (space, tabs) in here.spaces {
            let name = SyncName.tabs(aliases.server(space))
            here.spaces[space] = tabs.filter { tab in
                if let closedAt = closes[tab.id], closedAt >= tab.modified { return false }
                if let last = latest[tab.id], last.name != name, last.modified > tab.modified { return false }
                return true
            }
        }
        var spaceOf: [UUID: UUID] = [:]
        for (space, tabs) in here.spaces { for tab in tabs { spaceOf[tab.id] = space } }
        var names = Set(records.keys)
        for space in here.spaces.keys { names.insert(SyncName.tabs(aliases.server(space))) }
        for name in names {
            guard let server = SyncName.id(name) else { continue }
            let spaceRecord = SyncName.space(server)
            // The space removed here: its tabs go with it.
            if previous[spaceRecord] != nil, items[spaceRecord] == nil { continue }
            let space = aliases.local(server)
            guard let local = here.spaces[space], items[spaceRecord] != nil else {
                if records[name] != nil { items[name] = previous[name] }
                continue
            }
            let record = make(local, earlier: records[name], space: space, here: here, spaceOf: spaceOf, closes: closes, now: now)
            if records[name] == nil, record.tabs.isEmpty, record.closed.isEmpty { continue }
            items[name] = SyncItem(.openTabs(record), modified: previous[name]?.modified ?? now)
        }
    }

    private static func make(_ local: [SyncTab], earlier: SyncOpenTabs?, space: UUID, here: SyncTabsHere, spaceOf: [UUID: UUID],
                             closes: [UUID: Date], now: Date) -> SyncOpenTabs {
        let old = Dictionary((earlier?.tabs ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var record = SyncOpenTabs(closed: earlier?.closed ?? [:], ordered: earlier?.ordered ?? .distantPast)
        let ids = Set(local.map(\.id))
        var entries: [UUID: SyncTab] = [:]
        // What another Mac has that this one doesn't: kept, unless it was closed here or moved to another space here.
        for tab in earlier?.tabs ?? [] where !ids.contains(tab.id) && spaceOf[tab.id] == nil {
            let before = closes[tab.id]
            // One open again since an earlier close is closed only by a later one.
            if let closedAt = here.closed[tab.id].map({ min($0, now) }), before == nil || closedAt >= tab.modified {
                record.closed[tab.id] = max(before ?? closedAt, closedAt)
            } else {
                entries[tab.id] = tab
            }
        }
        // This Mac's: the later of its own and the record's, each tab on its own.
        for tab in local {
            var entry = tab
            entry.modified = min(tab.modified, now)
            if let e = old[tab.id], e.modified >= tab.modified { entry = e }
            // Nested there under a tab that isn't here yet: a change here doesn't take it out from under it.
            if entry.parent == nil, let parent = old[tab.id]?.parent, !ids.contains(parent) { entry.parent = parent }
            if let parent = entry.parent, !ids.contains(parent), entries[parent] == nil { entry.parent = nil }
            if let group = entry.group, here.groups[group] == nil, !(earlier?.groups.contains(where: { $0.id == group }) ?? false) { entry.group = nil }
            entries[tab.id] = entry
        }
        // The order: this Mac's if it changed here last, else the record's, with what only the other has in between.
        let recordOrder = SyncOrder.sorted(Array(old.values), key: \.position, id: \.id).map(\.id).filter { entries[$0] != nil }
        let localOrder = local.map(\.id).filter { entries[$0] != nil }
        let orderedHere = here.ordered[space] ?? .distantPast
        let localWins = earlier == nil || orderedHere > record.ordered
        let order = localWins ? interleaved(localOrder, with: recordOrder) : interleaved(recordOrder, with: localOrder)
        let keys = SyncOrder.keys(for: order, existing: old.compactMapValues { $0.position.isEmpty ? nil : $0.position })
        if localWins { record.ordered = max(record.ordered, min(orderedHere == .distantPast ? now : orderedHere, now)) }
        for id in order {
            guard var entry = entries[id] else { continue }
            entry.position = keys[id] ?? entry.position
            if let e = old[id], e.sameFields(as: entry), e.position != entry.position, e.modified == entry.modified { entry.modified = max(entry.modified, now) }
            if let e = old[id], e.sameFields(as: entry), e.position == entry.position { entry = e }
            record.tabs.append(entry)
        }
        record.groups = Array(here.groups.values) + (earlier?.groups ?? []).filter { here.groups[$0.id] == nil }
        // Splits are part of the layout: this Mac's if it changed the layout last, else the record's with this Mac's of
        // tabs the record doesn't have, so a split kept here for a tab on screen isn't sent back, nor one undone.
        let listed = Set(record.tabs.map(\.id))
        let mine = here.splits.filter { $0.ids.allSatisfy(ids.contains) }
        let theirs = (earlier?.splits ?? []).filter { $0.ids.allSatisfy(listed.contains) }
        if localWins {
            record.splits = mine + theirs.filter { !$0.ids.contains(where: ids.contains) }
        } else {
            record.splits = theirs + mine.filter { !$0.ids.contains(where: { old[$0] != nil }) }
        }
        return record.tidied(now: now)
    }

    // MARK: Records to tabs

    /// This Mac's open tabs with the records laid over them: tabs from other Macs added in their places, tabs closed
    /// elsewhere after their last change here gone, tabs changed elsewhere later changed here, and the records' order.
    /// A tab on screen or playing sound stays as it is. A tab only here stays where it is.
    static func lay(_ items: [String: SyncItem], onto here: SyncTabsHere, aliases: SyncAliases) -> SyncTabsHere {
        // A tab the first sync found open in iCloud too goes by iCloud's ID, and comes back as this Mac's.
        guard aliases.isEmpty else { return lay(items, onto: here.mapped(aliases.server), spaces: aliases).mapped(aliases.local) }
        return lay(items, onto: here, spaces: aliases)
    }

    private static func lay(_ items: [String: SyncItem], onto here: SyncTabsHere, spaces aliases: SyncAliases) -> SyncTabsHere {
        var entries: [UUID: (tab: SyncTab, space: UUID)] = [:]
        var closes: [UUID: Date] = [:]
        var records: [UUID: SyncOpenTabs] = [:]
        for (name, item) in items {
            guard case .openTabs(let record) = item.body, name.hasPrefix("tabs."), let server = SyncName.id(name) else { continue }
            let space = aliases.local(server)
            guard here.spaces[space] != nil else { continue }
            records[space] = record
            closes.merge(record.closed) { max($0, $1) }
            for tab in record.tabs where entries[tab.id].map({ tab.modified > $0.tab.modified }) ?? true { entries[tab.id] = (tab, space) }
        }
        guard !records.isEmpty else { return here }
        var result = here
        var lists: [UUID: [SyncTab]] = here.spaces.mapValues { _ in [] }
        var present: Set<UUID> = []
        for (space, tabs) in here.spaces {
            for tab in tabs {
                if here.protected.contains(tab.id) {
                    lists[space, default: []].append(tab)
                } else if let entry = entries[tab.id], entry.tab.modified > tab.modified, closes[tab.id].map({ entry.tab.modified > $0 }) ?? true {
                    var taken = entry.tab
                    taken.position = ""
                    lists[entry.space, default: []].append(taken)
                } else if let closedAt = closes[tab.id], closedAt >= tab.modified {
                    continue
                } else {
                    var kept = tab
                    // Laid out here before the tab it's nested under there: under it once that one is here too.
                    if kept.parent == nil, let entry = entries[tab.id], entry.space == space, let parent = entry.tab.parent,
                       entry.tab.modified >= tab.modified || !tabs.contains(where: { $0.id == parent }) {
                        kept.parent = parent
                    }
                    lists[space, default: []].append(kept)
                }
                present.insert(tab.id)
            }
        }
        // From other Macs: open there, and changed since it was last closed anywhere, here too.
        for (id, entry) in entries where !present.contains(id) && (here.closed[id].map { entry.tab.modified > $0 } ?? true)
            && (closes[id].map { entry.tab.modified > $0 } ?? true) && (here.setAside[id].map { entry.tab.modified > $0 } ?? true) {
            var tab = entry.tab
            tab.position = ""
            lists[entry.space, default: []].append(tab)
        }
        for (space, list) in lists {
            // From this space's record only: a tab still here on screen has its new place in the space it moved to.
            let positions = Dictionary((records[space]?.tabs ?? []).map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
            let byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let recordOrder = SyncOrder.sorted(list.filter { positions[$0.id] != nil }, key: { positions[$0.id] ?? "" }, id: \.id).map(\.id)
            // In the order the records give, what only this Mac has after the tab it follows here.
            let localOrder = (here.spaces[space] ?? []).map(\.id).filter { byID[$0] != nil }
            var order = interleaved(recordOrder, with: localOrder)
            order = interleaved(order, with: list.map(\.id))
            var tabs = order.compactMap { byID[$0] }
            let ids = Set(tabs.map(\.id))
            for i in tabs.indices { if let parent = tabs[i].parent, !ids.contains(parent) || parent == tabs[i].id { tabs[i].parent = nil } }
            result.spaces[space] = tabs
            if let record = records[space] {
                result.ordered[space] = record.ordered
                for group in record.groups { result.groups[group.id] = group }
            }
        }
        // Splits: the records', of tabs that are here; this Mac's of tabs the records don't have, or of one on screen.
        let all = Set(result.spaces.values.flatMap { $0.map(\.id) })
        let synced = Set(entries.keys)
        var splits = here.splits.filter { split in split.ids.allSatisfy(all.contains) && (split.ids.contains(where: here.protected.contains) || !split.ids.contains(where: synced.contains)) }
        var placed = Set(splits.flatMap(\.ids))
        for record in records.values {
            for split in record.splits where split.ids.allSatisfy(all.contains) && placed.isDisjoint(with: split.ids) && !split.ids.contains(where: here.protected.contains) {
                splits.append(split)
                placed.formUnion(split.ids)
            }
        }
        result.splits = splits
        return result
    }
}
