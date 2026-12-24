import AppKit

/// The live open tabs of this Mac's everyday windows, for sync (#595): read into `SyncTabsHere`, and changed to match
/// one laid out from iCloud. Private windows are never read.
final class SyncTabsHost {
    static let shared = SyncTabsHost()

    /// A window's tabs changed (its session is saved soon): sync reads them again after a pause.
    let changed = Signal<Void>()

    /// Each tab as last read, and since when it's been so: a tab's date is when it changed here.
    private var known: [UUID: (print: String, at: Date)] = [:]
    /// Each space's order and splits as last read, and since when.
    private var orders: [UUID: (ids: [UUID], splits: Set<[UUID]>, at: Date)] = [:]

    /// The splits of these tabs, each by its tabs.
    private static func splits(_ splits: Set<[UUID]>, of ids: Set<UUID>) -> Set<[UUID]> {
        splits.filter { $0.allSatisfy(ids.contains) }
    }

    /// Tabs that came back with a session, and when that session was saved: each counts from then, so an old session
    /// can't beat a newer edit. Noted as the session is read, not from the file's date at launch, which a save soon
    /// after can move; a tab made again later (Reopen Last Session, a backup) is a change made now.
    private var restored: [UUID: Date] = [:]
    /// When the newest session restored was saved: the order its spaces came back in counts from then.
    private var sessionSaved: Date?

    func noteRestored(_ ids: Set<UUID>, saved: Date) {
        let saved = min(saved, Date())
        for id in ids where known[id] == nil { restored[id] = saved }
        sessionSaved = max(sessionSaved ?? saved, saved)
    }

    /// Now by iCloud's clock (`SyncSession.tabsNow`): what changes here is dated by it, so a Mac whose clock is off
    /// still takes closes made elsewhere and sends its own as coming after what it saw. Tests give their own.
    var clock: () -> Date = { Date() }

    /// How far iCloud's clock is from this Mac's. Under a second is the moment between reading the two, no difference.
    private func shift(at now: Date) -> TimeInterval {
        let off = now.timeIntervalSince(Date())
        return abs(off) < 1 ? 0 : off
    }

    /// Only web pages travel: a new tab, a file on this Mac or Zigzag's own pages stay here.
    static func syncs(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.absoluteString.count <= 8_000
    }

    /// The windows it reads and changes, and whether the saved ones are still to come up: the app's own; tests give theirs.
    var windows: () -> [TabManager] = { WindowManager.shared.controllers.map(\.tabManager) }
    var waiting: () -> Bool = { WindowManager.shared.sessionWaiting }

    private var managers: [TabManager] {
        windows().filter { !$0.isPrivate && !$0.isInvalidated }
    }

    /// One window for each list of tabs (windows sharing tabs show one).
    private var stores: [TabManager] {
        var seen: Set<ObjectIdentifier> = []
        return managers.filter { seen.insert(ObjectIdentifier($0.store)).inserted }
    }

    /// What makes a tab changed here. A page's own title isn't, once it has one: "(3) Inbox" or a countdown would
    /// send it every 30 seconds and outlast a close made on another Mac. Its title goes with its next change.
    private static func print(_ tab: SyncTab, space: UUID, titled: Bool) -> String {
        [tab.url.absoluteString, titled ? "titled" : "", tab.name ?? "", tab.parent?.uuidString ?? "", tab.group?.uuidString ?? "", space.uuidString].joined(separator: "\u{1F}")
    }

    /// A tab read, held loosely.
    private struct Held { weak var tab: Tab? }
    /// The tabs in the synced spaces' lists at the last read.
    private var listed: [UUID: Held] = [:]
    /// Tabs that left the list with their page still open (pinned, made a favorite, in Zigzag Mini), and when: closed
    /// for the other Macs, and never made again here from iCloud.
    private var departed: [UUID: (held: Held, at: Date)] = [:]
    /// Tabs another Mac moved, with that change's date and the tab's place: where such a page goes next on its own (a
    /// redirect, its title), until it's on screen, counts from then, so it isn't sent back as a change made here.
    private var movedBySync: [UUID: (at: Date, place: String)] = [:]

    /// What you change about a tab besides its page: its name and place.
    private static func place(_ tab: SyncTab, space: UUID) -> String {
        [tab.name ?? "", tab.parent?.uuidString ?? "", tab.group?.uuidString ?? "", space.uuidString].joined(separator: "\u{1F}")
    }

    /// A tab as sync carries it, dated now; nil for one that stays on this Mac, as one an AI app opened does.
    private static func entry(_ tab: Tab, now: Date) -> SyncTab? {
        guard tab.bookmarkID == nil, !tab.isFavorite, !tab.keepsToAIApps, syncs(tab.url), let url = tab.url else { return nil }
        return SyncTab(id: tab.id, url: url, title: tab.title.isEmpty ? tab.displayTitle : tab.title, name: tab.customTitle,
                       parent: tab.parentID, group: tab.groupID, modified: now)
    }

    /// The synced spaces' tabs across the windows, each space's in the order read.
    private func liveTabs(_ spaces: Set<UUID>, in stores: [TabManager], now: Date) -> [UUID: [(tab: Tab, entry: SyncTab)]] {
        var result: [UUID: [(tab: Tab, entry: SyncTab)]] = [:]
        for manager in stores {
            for (space, list) in manager.tabsBySpace where spaces.contains(space) {
                for tab in list { if let entry = Self.entry(tab, now: now) { result[space, default: []].append((tab, entry)) } }
            }
        }
        return result
    }

    /// Where this Mac keeps the tabs it archived (`setAside`); tests give their own.
    var defaults: UserDefaults = .standard
    static let setAsideKey = "SyncWithICloudOpenTabsSetAside"

    /// Tabs archived here (closed in a window still open, not by you), and when: they stay open on the other Macs, and
    /// aren't laid out here again unless changed elsewhere since. Kept as long as closes are.
    private var setAside: [UUID: Date] {
        get {
            let saved = defaults.dictionary(forKey: Self.setAsideKey) as? [String: Date] ?? [:]
            return Dictionary(saved.compactMap { key, date in UUID(uuidString: key).map { ($0, date) } }, uniquingKeysWith: { max($0, $1) })
        }
        set {
            let now = Date()
            let kept = newValue.filter { now.timeIntervalSince($0.value) < SyncOpenTabs.closesKept }
            defaults.set(Dictionary(uniqueKeysWithValues: kept.map { ($0.key.uuidString, $0.value) }), forKey: Self.setAsideKey)
        }
    }

    /// Tabs read before and out of every list now, in one of these windows: with their page still open, they left it,
    /// as a close does; closed without a close you made (archived), they're set aside. One whose window closed is
    /// neither.
    private func noteDepartures(_ stores: [TabManager], spaces: Set<UUID>, now: Date) {
        let read = Set(stores.map { ObjectIdentifier($0.store) })
        var inList: [UUID: Held] = [:]
        for manager in stores {
            for (space, list) in manager.tabsBySpace where spaces.contains(space) { for tab in list { inList[tab.id] = Held(tab: tab) } }
        }
        let closedByYou = Set(stores.flatMap { $0.closedTabRecords.filter { !$0.leftWithSpace }.map(\.id) + $0.store.closes.keys })
        let archivedHere = Set(stores.flatMap { $0.store.archived.keys })
        var archived: [UUID: Date] = [:]
        for (id, held) in listed where inList[id] == nil && departed[id] == nil {
            if held.tab == nil, closedByYou.contains(id) || archivedHere.contains(id) {
                // Gone already: its close or archive was noted as it left.
                known[id] = nil
                movedBySync[id] = nil
                if archivedHere.contains(id) { archived[id] = now }
                continue
            }
            guard let tab = held.tab, let store = tab.store, read.contains(ObjectIdentifier(store)) else { continue }
            known[id] = nil
            movedBySync[id] = nil
            if !tab.isClosed {
                departed[id] = (held, now)
            } else if !closedByYou.contains(id) {
                archived[id] = now
            }
        }
        if !archived.isEmpty { setAside = setAside.merging(archived) { max($0, $1) } }
        departed = departed.filter { $0.value.held.tab?.isClosed == false }
        listed = inList
    }

    private struct HeldStore { weak var store: TabStore? }
    /// The tab lists open when `windowsCameUp` last looked.
    private var lookedAt: [HeldStore] = []

    /// Whether every window that can be read came up since this last looked, or since none could be: iCloud's tabs
    /// are then laid out on them, the closed windows' too.
    func windowsCameUp() -> Bool {
        let now = waiting() ? [] : stores.map(\.store)
        let before = lookedAt.compactMap(\.store)
        lookedAt = now.map { HeldStore(store: $0) }
        return !now.isEmpty && !now.contains { store in before.contains { $0 === store } }
    }

    /// This Mac's open tabs, or nil while there are none to read (no window yet, or only Zigzag Mini).
    func read(_ contents: Library.Contents) -> SyncTabsHere? {
        let stores = stores
        guard !stores.isEmpty, !waiting() else { return nil }
        let now = clock()
        // This Mac's own dates (closes, its session) moved onto iCloud's clock.
        let shift = shift(at: now)
        let directory = contents.directory
        var here = SyncTabsHere()
        for space in contents.spaces where !SyncMapping.isLocalOnly(profile: directory.profileID(ofSpace: space.id), in: directory) {
            here.spaces[space.id] = []
        }
        for manager in managers {
            for tab in manager.allTabsShownNow { here.protected.insert(tab.id) }
        }
        let spaces = Set(here.spaces.keys)
        noteDepartures(stores, spaces: spaces, now: now)
        for (space, list) in liveTabs(spaces, in: stores, now: now) {
            for (tab, read) in list {
                var entry = read
                if tab.isPlayingAudio || tab.isInUse || tab.pageState?.hasTypedText == true { here.protected.insert(tab.id) }
                if here.protected.contains(tab.id) { movedBySync[tab.id] = nil }
                let print = Self.print(entry, space: space, titled: !tab.title.isEmpty)
                if let seen = known[tab.id], seen.print == print {
                    entry.modified = seen.at
                } else {
                    if let moved = movedBySync[tab.id], moved.place == Self.place(entry, space: space) {
                        // Gone on by itself since another Mac moved it.
                        entry.modified = moved.at
                    } else if let left = departed.removeValue(forKey: tab.id) {
                        // Back in the list: open again.
                        entry.modified = max(now, left.at.addingTimeInterval(0.001))
                    } else if known[tab.id] == nil, let saved = restored[tab.id] {
                        // One that came back with the session counts from when that was saved.
                        entry.modified = saved.addingTimeInterval(shift)
                    }
                    restored[tab.id] = nil
                    if entry.modified != movedBySync[tab.id]?.at { movedBySync[tab.id] = nil }
                    known[tab.id] = (print, entry.modified)
                }
                here.spaces[space, default: []].append(entry)
            }
        }
        let synced = Set(here.spaces.values.flatMap { $0.map(\.id) })
        for manager in stores {
            for (id, group) in manager.groups { here.groups[id] = group }
            here.splits += manager.splits.filter { $0.ids.allSatisfy(synced.contains) }
            for closed in manager.closedTabRecords where closed.bookmarkID == nil && !closed.leftWithSpace {
                let at = closed.closedAt.addingTimeInterval(shift)
                here.closed[closed.id] = max(here.closed[closed.id] ?? at, at)
            }
            for (id, date) in manager.store.closes {
                let at = date.addingTimeInterval(shift)
                here.closed[id] = max(here.closed[id] ?? at, at)
            }
        }
        for (id, left) in departed { here.closed[id] = max(here.closed[id] ?? left.at, left.at) }
        here.setAside = setAside
        // A space's layout changes when tabs that were there before swap places or are split differently, not when one
        // comes or goes.
        for (space, tabs) in here.spaces {
            let ids = tabs.map(\.id)
            let all = Set(here.splits.map(\.ids))
            let splits = Self.splits(all, of: Set(ids))
            if let seen = orders[space] {
                let before = Set(seen.ids), after = Set(ids), both = before.intersection(after)
                if seen.ids.filter(after.contains) != ids.filter(before.contains) || Self.splits(seen.splits, of: both) != Self.splits(all, of: both) {
                    orders[space] = (ids, splits, now)
                } else {
                    orders[space] = (ids, splits, seen.at)
                }
            } else {
                orders[space] = (ids, splits, sessionSaved.map { $0.addingTimeInterval(shift) } ?? now)
            }
            here.ordered[space] = orders[space]?.at
        }
        let used = Set(here.spaces.values.flatMap { $0.compactMap(\.group) })
        here.groups = here.groups.filter { used.contains($0.key) }
        return here
    }

    /// The live tabs changed to match `target`: tabs from other Macs come in asleep in the first window that can show
    /// their space, tabs closed elsewhere close (to Recently Closed), tabs that went elsewhere follow, and the order is
    /// the target's. What's on screen, playing or in a call isn't touched. What the windows show after counts as of the
    /// target's dates, so what couldn't be laid out as it is there (a page's own title, a tab in another window) isn't sent back
    /// as a change here.
    func write(_ target: SyncTabsHere, over before: SyncTabsHere) {
        let stores = stores
        guard let first = stores.first else { return }
        var live: [UUID: (tab: Tab, manager: TabManager)] = [:]
        for manager in stores { for tab in manager.tabsBySpace.values.flatMap({ $0 }) { live[tab.id] = (tab, manager) } }
        let wanted = Set(target.spaces.values.flatMap { $0.map(\.id) })
        let had = Set(before.spaces.values.flatMap { $0.map(\.id) })
        // Closed on another Mac.
        for manager in stores {
            let closing = manager.tabsBySpace.values.flatMap { $0 }.filter { had.contains($0.id) && !wanted.contains($0.id) && !before.protected.contains($0.id) }
            if !closing.isEmpty { manager.close(closing) }
        }
        var closedHere = departed.mapValues(\.at)
        let shift = shift(at: clock())
        for manager in stores {
            for closed in manager.closedTabRecords where !closed.leftWithSpace {
                let at = closed.closedAt.addingTimeInterval(shift)
                closedHere[closed.id] = max(closedHere[closed.id] ?? at, at)
            }
            for (id, date) in manager.store.closes {
                let at = date.addingTimeInterval(shift)
                closedHere[id] = max(closedHere[id] ?? at, at)
            }
        }
        // New ones go to the first window that can show the space: one kept to another profile can't.
        func window(for space: UUID) -> TabManager { stores.first { $0.mayShowSpace(space) } ?? first }
        func lay(_ tabs: [SyncTab], in space: UUID) {
            guard Library.shared.space(space) != nil else { return }
            let home = window(for: space)
            var placed: [Tab] = []
            var made: [(tab: Tab, parent: UUID?)] = []
            for entry in tabs {
                if let found = live[entry.id] {
                    let tab = found.tab, manager = found.manager
                    if !target.protected.contains(entry.id) {
                        if Self.syncs(tab.url), tab.url != entry.url || (!tab.isLoaded && tab.title != entry.title) {
                            if tab.isLoaded { tab.load(entry.url) } else { tab.moveUnloaded(to: entry.url, title: entry.title) }
                            movedBySync[tab.id] = (entry.modified, Self.place(entry, space: space))
                        }
                        if tab.customTitle != entry.name { tab.customTitle = entry.name }
                        tab.parentID = entry.parent
                        tab.groupID = entry.group
                    }
                    // Another window's tab moved to another space stays in its window.
                    if manager === home || tab.spaceID == space { placed.append(tab) } else { manager.arrangeSynced([tab], in: space) }
                } else if closedHere[entry.id].map({ entry.modified > $0 }) ?? true, home.mayShowSpace(space),
                          departed[entry.id] == nil, !stores.contains(where: { $0.tab(with: entry.id) != nil }),
                          target.setAside[entry.id].map({ entry.modified > $0 }) ?? true {
                    // Seen as it arrives: Archive tabs after counts from now, not from when it last changed elsewhere.
                    let tab = Tab(id: entry.id, url: entry.url, title: entry.title, spaceID: space, lastActivated: Date(), createdAt: entry.modified)
                    tab.isRestored = true
                    tab.customTitle = entry.name
                    tab.groupID = entry.group
                    made.append((tab, entry.parent))
                    live[entry.id] = (tab, home)
                    placed.append(tab)
                }
            }
            if !made.isEmpty {
                home.adopt(made.map(\.tab), in: space)
                if #available(macOS 15.4, *) { made.forEach { ExtensionCenter.tabOpened($0.tab) } }
            }
            // Each window has the groups of its own tabs: one renamed or folded elsewhere is in the window it's in here.
            for manager in stores {
                let used = Set(tabs.filter { live[$0.id]?.manager === manager }.compactMap(\.group))
                let changed = target.groups.values.filter { used.contains($0.id) && manager.group($0.id) != $0 }
                guard !changed.isEmpty else { continue }
                manager.restoreGroups(changed)
                if manager !== home { manager.structureChanged() }
            }
            let mine = placed.filter { live[$0.id]?.manager === home }
            home.arrangeSynced(mine, in: space)
            // Nested once in their places, so a tab under one already here isn't taken out of the tree on the way.
            if made.contains(where: { $0.parent != nil }) {
                for (tab, parent) in made { tab.parentID = parent }
                home.arrangeSynced(mine, in: space)
            }
        }
        // Every space is laid out before its window redraws, once.
        let homes = stores.filter { store in target.spaces.keys.contains { window(for: $0) === store } }
        Self.together(homes[...]) { for (space, tabs) in target.spaces { lay(tabs, in: space) } }
        // Splits: the target's that aren't up yet; this Mac's of synced tabs the target doesn't have, undone.
        let wantedSplits = Set(target.splits.map(SyncOpenTabs.splitKey))
        for manager in stores {
            for split in manager.splits where split.ids.allSatisfy(had.contains) && !wantedSplits.contains(SyncOpenTabs.splitKey(split)) {
                guard !split.ids.contains(where: target.protected.contains), let tab = split.ids.first.flatMap(manager.tab(with:)) else { continue }
                manager.unsplit(tab)
            }
        }
        let current = Set(stores.flatMap { $0.splits.map(SyncOpenTabs.splitKey) })
        for split in target.splits where !current.contains(SyncOpenTabs.splitKey(split)) {
            guard let manager = stores.first(where: { m in split.ids.allSatisfy { m.tab(with: $0) != nil } }) else { continue }
            manager.restoreSplits([split])
        }
        // What the windows show now is what was laid out, as of when it changed where it came from.
        let dates = Dictionary(target.spaces.values.flatMap { $0.map { ($0.id, $0.modified) } }, uniquingKeysWith: { a, _ in a })
        let shown = liveTabs(Set(target.spaces.keys), in: stores, now: Date())
        for (space, list) in shown {
            for (tab, entry) in list { if let at = dates[tab.id] { known[tab.id] = (Self.print(entry, space: space, titled: !tab.title.isEmpty), at) } }
            let ids = list.map(\.tab.id)
            if let at = target.ordered[space] { orders[space] = (ids, Self.splits(Set(stores.flatMap(\.splits).map(\.ids)), of: Set(ids)), at) }
        }
        for space in target.spaces.keys where shown[space] == nil { if let at = target.ordered[space] { orders[space] = ([], [], at) } }
    }

    /// Changes several windows' lists, each redrawn once at the end.
    private static func together(_ managers: ArraySlice<TabManager>, _ body: () -> Void) {
        guard let manager = managers.first else { body(); return }
        manager.together { together(managers.dropFirst(), body) }
    }
}
