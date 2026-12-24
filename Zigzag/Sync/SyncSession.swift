import Foundation

/// Where sync reads and writes the library: Zigzag's own, or a test's.
protocol SyncHost: AnyObject {
    func read() -> SyncLibrary
    func write(_ library: SyncLibrary)
    /// When the library's file was last written, if it has one.
    var libraryStamp: Date? { get }
    /// When each carried preference last changed while sync wasn't reading them (off), by key.
    var settingTimes: [String: Date] { get }
    /// True while it writes what came from iCloud, so the change that causes isn't read as one made here.
    var isWriting: Bool { get }
}

extension SyncHost {
    var libraryStamp: Date? { nil }
    var settingTimes: [String: Date] { [:] }
    var isWriting: Bool { false }
}

/// The server's side: CKSyncEngine, or a test's stand-in for iCloud.
protocol SyncServer: AnyObject {
    /// Records to send, by name, when the server next sends.
    func queue(saves: [String], deletes: [String])
}

/// Fetching and sending, as CKSyncEngine does: what a fetch brings arrives through the session, and once the first
/// sync has merged, the fetch settles it itself.
protocol SyncTransport: AnyObject {
    func fetchChanges(_ scope: SyncFetchScope) async throws
    func sendChanges() async throws
}

enum SyncFetchScope {
    /// Only what a push said changed.
    case pending
    /// The zone's changes since the last fetch, asked of the server whether or not a push came.
    case zone
}

/// A record as the server has it.
nonisolated struct SyncRemote: Codable, Sendable {
    var name: String
    var type: String
    /// Its fields as the server holds them, a newer Zigzag's included.
    var payload: Data
    var modified: Date
    /// The server's own fields (its change tag), handed back with the next save so a stale one is caught.
    var systemFields: Data?
    /// When the server last saved it, so an older copy arriving late is told apart.
    var serverModified: Date? = nil
}

/// A record ready to send.
struct SyncUpload {
    var name: String
    var type: String
    var payload: Data
    var modified: Date
    var systemFields: Data?
}

/// What isn't sent because its record is too big for iCloud: it stays as it is on this Mac, nothing is sent as unset
/// or removed because of it, and the line under the switch says so.
struct SyncTooBig: Equatable {
    /// The preferences' record.
    var settings = false
    /// Records of pinned tabs, folders, spaces or favorites, how many of each kind.
    var kinds: [SyncKind: Int] = [:]
    /// Another record that isn't one item (the site rules, the removals).
    var other = false
    var isEmpty: Bool { !settings && kinds.isEmpty && !other }
}

/// Why the server didn't take a save.
enum SyncSaveFailure {
    /// Another Mac changed it first: here's its version.
    case conflict(SyncRemote)
    /// Another Mac changed it first, without its version: it's fetched, then merged and sent again.
    case conflictUnread
    /// It was removed from the server since.
    case gone
    /// The zone isn't there (removed, or never made).
    case zoneMissing
    /// iCloud's schema doesn't have its record type yet (a new kind not yet deployed to production).
    case typeMissing
}

/// A favorite or a preference of a profile removed on another Mac, or a space moved off it, read just before the
/// profile's own removal: kept for that fetch and the next only, so one removed on purpose never comes back later.
nonisolated struct SyncLeftover: Codable, Sendable {
    /// The fetch it came in (`SyncState.fetches`).
    var fetch: Int
    var favorite: SyncItem?
    var value: SettingValue?
    /// The profile a space was on, by its iCloud ID.
    var profile: UUID?
}

/// Why the server didn't take a removal.
enum SyncDeleteFailure {
    /// It wasn't there any more.
    case gone
    /// The zone isn't there.
    case zoneMissing
}

/// What sync keeps between launches, beside the server's own state.
nonisolated struct SyncState: Codable, Sendable {
    /// The records as this Mac and iCloud last agreed on them, with what this Mac changed since on top.
    var base: [String: SyncItem] = [:]
    /// Each record's fields as the server last had them, a newer Zigzag's included.
    var serverPayloads: [String: Data] = [:]
    var systemFields: [String: Data] = [:]
    /// Records changed here that the server hasn't confirmed.
    var unsent: Set<String> = []
    var aliases = SyncAliases()
    var emptyFolders: Set<UUID> = []
    /// The first sync's merge is done.
    var merged = false
    /// The iCloud account it syncs with (its user record's name).
    var account: String?
    var lastSynced: Date?
    /// CKSyncEngine's own state.
    var engine: Data?
    /// Profiles removed on another Mac: they stay here, with their spaces, favorites and data, as this Mac's own.
    var keptProfiles: Set<UUID> = []
    /// What a fetch brought that isn't in the library yet, saved with the server's token so a quit can't lose it.
    var incoming: [String: SyncRemote] = [:]
    var incomingRemoved: Set<String> = []
    /// When the server last saved each record, as this Mac last had it.
    var serverDates: [String: Date] = [:]
    /// When the fetch that brought each record's newest save started, so a removal from a fetch that started before
    /// it (two fetches crossing) is told apart.
    var savedSeen: [String: Date] = [:]
    /// Favorites (by record name) and preferences (by key) of another profile removed elsewhere lately: when the
    /// profile's own removal follows, they come back with it.
    var leftovers: [String: SyncLeftover] = [:]
    /// Fetches settled so far.
    var fetches = 0
    /// Records removed, here or elsewhere, and when this Mac learned it: an old copy's pin is told from a new one.
    var removed: [String: Date] = [:]
    /// Removals found at launch, many at once, that wait to be confirmed or brought back: not shown, not sent.
    var heldNames: Set<String> = []
    var heldRemovals: Int? { heldNames.isEmpty ? nil : heldNames.count }
    /// Library.json's own date when sync last read it, so one put back from an older copy is told apart.
    var libraryStamp: Date?
    /// When sync last wrote into the library.
    var wroteLibrary: Date?
    /// While off: the account the kept state was synced with.
    var resumeAccount: String?
    /// Turned on again with what was kept while off, until the first catch-up.
    var resumed = false
    /// This Mac's own ID in a first-sync claim (`SyncSession.SyncClaim`).
    var device: UUID?
    /// This Mac's claim was saved: once its library has all gone up, the claim is marked complete.
    var claimed = false
    /// When this Mac first saw another Mac's incomplete claim.
    var claimSeen: Date?
    /// Saves that found their record gone, waiting for a fetch of iCloud's removals before they're decided.
    var goneAsked: Set<String> = []
    var goneRead: Set<String> = []
    /// How far Zigzag's own fetch of the zone has read, beside CKSyncEngine's.
    var zoneToken: Data?
    /// How far this Mac's clock ran ahead of iCloud's at its last save, when that was more than a minute.
    var clockAhead: TimeInterval?
    /// The newest save iCloud's clock dated, of this Mac's or another's: it's never later than now.
    var lastServerSave: Date?
    /// Picture icons of pages and folders not shown while they wait for their folder or space, by record name.
    var waitingPictures: [String: String] = [:]

    private enum CodingKeys: String, CodingKey {
        case base, serverPayloads, systemFields, unsent, aliases, emptyFolders, merged, account, lastSynced, engine, keptProfiles
        case incoming, incomingRemoved, serverDates, zoneToken, leftovers, removed, heldNames, libraryStamp, wroteLibrary, resumeAccount, resumed, device, claimed, claimSeen, goneAsked, savedSeen, fetches
        case clockAhead, lastServerSave, waitingPictures
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        base = try c.decodeIfPresent([String: SyncItem].self, forKey: .base) ?? [:]
        serverPayloads = try c.decodeIfPresent([String: Data].self, forKey: .serverPayloads) ?? [:]
        systemFields = try c.decodeIfPresent([String: Data].self, forKey: .systemFields) ?? [:]
        unsent = try c.decodeIfPresent(Set<String>.self, forKey: .unsent) ?? []
        aliases = try c.decodeIfPresent(SyncAliases.self, forKey: .aliases) ?? SyncAliases()
        emptyFolders = try c.decodeIfPresent(Set<UUID>.self, forKey: .emptyFolders) ?? []
        merged = try c.decodeIfPresent(Bool.self, forKey: .merged) ?? false
        account = try c.decodeIfPresent(String.self, forKey: .account)
        lastSynced = try c.decodeIfPresent(Date.self, forKey: .lastSynced)
        engine = try c.decodeIfPresent(Data.self, forKey: .engine)
        keptProfiles = try c.decodeIfPresent(Set<UUID>.self, forKey: .keptProfiles) ?? []
        incoming = try c.decodeIfPresent([String: SyncRemote].self, forKey: .incoming) ?? [:]
        incomingRemoved = try c.decodeIfPresent(Set<String>.self, forKey: .incomingRemoved) ?? []
        serverDates = try c.decodeIfPresent([String: Date].self, forKey: .serverDates) ?? [:]
        zoneToken = try c.decodeIfPresent(Data.self, forKey: .zoneToken)
        leftovers = try c.decodeIfPresent([String: SyncLeftover].self, forKey: .leftovers) ?? [:]
        heldNames = try c.decodeIfPresent(Set<String>.self, forKey: .heldNames) ?? []
        removed = try c.decodeIfPresent([String: Date].self, forKey: .removed) ?? [:]
        libraryStamp = try c.decodeIfPresent(Date.self, forKey: .libraryStamp)
        wroteLibrary = try c.decodeIfPresent(Date.self, forKey: .wroteLibrary)
        resumeAccount = try c.decodeIfPresent(String.self, forKey: .resumeAccount)
        resumed = try c.decodeIfPresent(Bool.self, forKey: .resumed) ?? false
        device = try c.decodeIfPresent(UUID.self, forKey: .device)
        claimed = try c.decodeIfPresent(Bool.self, forKey: .claimed) ?? false
        claimSeen = try c.decodeIfPresent(Date.self, forKey: .claimSeen)
        goneAsked = try c.decodeIfPresent(Set<String>.self, forKey: .goneAsked) ?? []
        savedSeen = try c.decodeIfPresent([String: Date].self, forKey: .savedSeen) ?? [:]
        fetches = try c.decodeIfPresent(Int.self, forKey: .fetches) ?? 0
        clockAhead = try c.decodeIfPresent(TimeInterval.self, forKey: .clockAhead)
        lastServerSave = try c.decodeIfPresent(Date.self, forKey: .lastServerSave)
        waitingPictures = try c.decodeIfPresent([String: String].self, forKey: .waitingPictures) ?? [:]
        leftovers = leftovers.filter { $0.value.fetch >= fetches - 1 }
    }
}

/// The sync itself, apart from CloudKit: what changed here goes up, what changed elsewhere comes down, and the two
/// meet without losing either. Last writer wins per record, by its date; preferences per key.
final class SyncSession {
    private(set) var state: SyncState
    let host: SyncHost
    weak var server: SyncServer?
    var now: () -> Date = Date.init
    /// Called whenever `state` changed and should be saved.
    var onChange: (() -> Void)?
    /// Called when removals are held, or no longer are.
    var onHeld: (() -> Void)?
    /// Called when a Library.json older than what was last synced was laid out from iCloud again, and that changed it.
    var onTookICloud: (() -> Void)?
    /// Called just before iCloud's version is laid out over what's here, when that changes something: a backup first.
    var onTakingICloud: (() -> Void)?
    /// Called when a save or a removal finds the zone gone after the first sync: removed from iCloud on another Mac,
    /// or iCloud's copy reset. Never made again from here meanwhile.
    var onZoneGone: (() -> Void)?
    /// Called when the server's version of something is needed before it can be sent again.
    var onNeedsFetch: (() -> Void)?
    /// Called when a fetch is needed once `folderMoveWait` is over.
    var onNeedsLaterFetch: (() -> Void)?
    /// Called while the first sync waits for another Mac's to finish going up: read again on the retry schedule.
    var onWaiting: (() -> Void)?
    /// Called when sync starts over here as a first sync (this Mac's claim was taken over).
    var onStartedOver: (() -> Void)?
    /// What stays on this Mac because it's too big for iCloud.
    var tooBig: SyncTooBig {
        SyncTooBig(settings: tooBigNames.contains(SyncName.settings), kinds: SyncKind.count(tooBigNames),
                   other: tooBigNames.contains { $0 != SyncName.settings && SyncKind(rawValue: String($0.prefix { $0 != "." })) == nil })
    }
    private(set) var tooBigNames: Set<String> = [] {
        didSet {
            guard tooBigNames != oldValue else { return }
            let new = tooBigNames.subtracting(oldValue)
            if !new.isEmpty { onEvent?("too big for iCloud, kept here", Array(new)) }
            onTooBig?()
            // The last of the first sync, and it can't go up: that sync is done.
            if !new.isEmpty, leftToSend.isEmpty { renewClaim() }
        }
    }
    /// Called when what's too big for iCloud changed.
    var onTooBig: (() -> Void)?
    /// Record types iCloud's schema doesn't have yet: their records wait here unsent until they're tried again.
    var heldTypes: Set<String> = []
    /// Called when a save found its record type missing from iCloud's schema, with that type.
    var onTypeMissing: ((String) -> Void)?
    /// Called when records went up, with their types.
    var onTypesSaved: ((Set<String>) -> Void)?
    /// Unsent records of a held type.
    var heldNames: Set<String> { state.unsent.filter { state.base[$0].map { heldTypes.contains($0.type) } ?? false } }
    /// Called with each step sync takes and the records it touched, for the sync log: names only, never contents.
    var onEvent: ((String, [String]) -> Void)?
    /// True while it writes into the library, so the change that causes isn't read as one made here.
    private(set) var isApplying = false
    /// Sync turned off or started again: a fetch still on its way changes nothing.
    private(set) var isClosed = false

    func close() {
        isClosed = true
        server = nil
    }

    /// What the server sent since the last settle: a record, or nil for one removed.
    private var incoming: [String: SyncRemote?] {
        var all: [String: SyncRemote?] = state.incoming.mapValues { .some($0) }
        for name in state.incomingRemoved { all[name] = .some(nil) }
        return all
    }

    private func arrive(_ name: String, _ record: SyncRemote?) {
        if let record {
            state.incoming[name] = record
            state.incomingRemoved.remove(name)
        } else {
            state.incoming[name] = nil
            state.incomingRemoved.insert(name)
        }
    }

    private func clearIncoming() {
        state.incoming = [:]
        state.incomingRemoved = []
    }

    init(host: SyncHost, state: SyncState = SyncState()) {
        self.host = host
        self.state = state
    }

    func updateState(_ change: (inout SyncState) -> Void) {
        change(&state)
        onChange?()
    }

    // MARK: Whose clock

    /// The later edit wins, by when each was made. A Mac's clock can be set wrong, so an edit is never dated after
    /// iCloud saved it (`clamped`), and this Mac's own edits count from iCloud's clock when its own runs more than
    /// `clockSlack` ahead of it, as its last save showed (`state.clockAhead`).
    static let clockSlack: TimeInterval = 60

    /// Further ahead than this is no clock set wrong but a measure gone wrong: no guide.
    static let clockAheadMost: TimeInterval = 30 * 24 * 3600

    /// When something done here at `date`, by this Mac's clock, was done by iCloud's.
    func edited(_ date: Date) -> Date {
        guard let ahead = state.clockAhead, ahead <= Self.clockAheadMost else { return date }
        return date.addingTimeInterval(-ahead)
    }

    /// Now, by iCloud's clock: corrected, never before iCloud's newest save known here.
    func editedNow() -> Date {
        let now = now(), corrected = edited(now)
        guard corrected != now, let floor = state.lastServerSave else { return corrected }
        return min(now, max(corrected, floor))
    }

    /// Now for the open tabs, which weigh a close against a change tab by tab: by iCloud's clock, and never before
    /// iCloud's newest save known here, so what's done here after seeing another Mac's change, on a clock running
    /// behind, still comes after it.
    func tabsNow() -> Date {
        let now = editedNow()
        guard let floor = state.lastServerSave, floor > now, floor.timeIntervalSince(now) <= Self.clockAheadMost else { return now }
        return floor
    }

    /// A record as another Mac dated it, its date (and its preferences', removal notes', open tabs' and extensions')
    /// never after iCloud saved it: an edit can't be made after it went up, so a later one is a clock running ahead.
    static func clamped(_ item: SyncItem, savedAt server: Date?) -> SyncItem {
        guard let server else { return item }
        var item = item
        item.modified = min(item.modified, server)
        switch item.body {
        case .settings(var settings) where settings.values.values.contains(where: { $0.modified > server }):
            settings.values = settings.values.mapValues { entry in var entry = entry; entry.modified = min(entry.modified, server); return entry }
            item = SyncItem(.settings(settings), modified: item.modified)
        case .removals(var removals) where removals.names.values.contains(where: { $0 > server }):
            removals.names = removals.names.mapValues { min($0, server) }
            item = SyncItem(.removals(removals), modified: item.modified)
        case .openTabs(var tabs) where tabs.ordered > server || tabs.tabs.contains(where: { $0.modified > server }) || tabs.closed.values.contains(where: { $0 > server }):
            tabs.tabs = tabs.tabs.map { tab in var tab = tab; tab.modified = min(tab.modified, server); return tab }
            tabs.closed = tabs.closed.mapValues { min($0, server) }
            tabs.ordered = min(tabs.ordered, server)
            item = SyncItem(.openTabs(tabs), modified: item.modified)
        case .extensions(var list) where list.entries.values.contains(where: { $0.modified > server }):
            list.entries = list.entries.mapValues { entry in var entry = entry; entry.modified = min(entry.modified, server); return entry }
            item = SyncItem(.extensions(list), modified: item.modified)
        default:
            break
        }
        return item
    }

    // MARK: Changes here

    /// Reads the library and queues what changed since. What's changed here by hand is always sent: only the first
    /// look after launch (`checkAfterLaunch`) can tell a library put back from a copy.
    /// `stamp`: when what changed was changed, if not now.
    func localChanged(stamp: Date? = nil) {
        guard !isClosed, state.merged, !isApplying else { return }
        let library = host.read()
        let export = SyncMapping.export(library, previous: state.base, aliases: state.aliases, emptyBefore: state.emptyFolders,
                                        kept: state.keptProfiles, unsent: state.unsent, gone: gone, now: (stamp.map(edited) ?? editedNow()),
                                        settingsChanged: host.settingTimes.mapValues(edited), settingsNow: editedNow())
        state.emptyFolders = export.emptyFolders
        waiting = export.waiting
        let changes = diff(export.items, deletes: true, stamp: stamp)
        if !changes.saves.isEmpty { onEvent?("changed here", changes.saves) }
        if !changes.deletes.isEmpty { onEvent?("removed here", changes.deletes) }
        queue(changes)
        // The file's own date as it is now; one ahead of the clock (a clock set wrong) is no guide.
        if let stamp = host.libraryStamp, stamp <= now().addingTimeInterval(60) { state.libraryStamp = stamp }
        onChange?()
        // What waited for a folder moved back or removed here shows now, or the next look would take it for removed.
        let waited = waiting
        if !waited.isEmpty, !changes.saves.isEmpty || !changes.deletes.isEmpty {
            waiting = SyncMapping.waiting(state.base, unsent: state.unsent, kept: keptNames, gone: gone)
        }
        if export.needsLayout || !waited.isSubset(of: waiting) { layOut() }
    }

    /// The records of the profiles removed elsewhere and kept here.
    private var keptNames: Set<String> { Set(state.keptProfiles.map { SyncName.profile(state.aliases.server($0)) }) }

    /// At launch and when sync is turned on, before anything here is sent: a Library.json older than the one last
    /// synced (put back from Time Machine or a copy) takes iCloud's version of everything, and nothing is sent. Many
    /// things gone at once are held: everything else takes iCloud's version, and the removals wait to be confirmed
    /// (Remove Everywhere) or brought back (Restore). Edits made after it go up as usual.
    func checkAfterLaunch() {
        guard !isClosed, state.merged, !isApplying else { return }
        // What changed since the last sync was changed when Library.json was last saved, never later than now.
        let changedAt = host.libraryStamp.map { min($0, now()) }
        // Older than the file sync last read, or than sync's last write into it (Zigzag ended before saving it).
        func older(than date: Date?) -> Bool {
            guard let date, date <= now().addingTimeInterval(60), let stamp = host.libraryStamp else { return false }
            return stamp < date.addingTimeInterval(-1)
        }
        if older(than: state.libraryStamp) || older(than: state.wroteLibrary) {
            if takeICloudKeepingNew(stamp: changedAt) { onTookICloud?() }
            return
        }
        let export = SyncMapping.export(host.read(), previous: state.base, aliases: state.aliases, emptyBefore: state.emptyFolders,
                                        kept: state.keptProfiles, unsent: state.unsent, gone: gone, now: (changedAt.map(edited) ?? editedNow()),
                                        settingsChanged: host.settingTimes.mapValues(edited), settingsNow: editedNow())
        if let gone = Self.manyRemovals(from: state.base, to: export.items, unsent: state.unsent) {
            state.heldNames.formUnion(gone)
            onEvent?("many removed at once, held", Array(gone))
            // Turned on after tidying up while off, the rest is this Mac's own: sent. At a launch, it may be an old
            // copy's: iCloud's version, but what's new here stays.
            if state.resumed { localChanged(stamp: changedAt) } else { takeICloudKeepingNew(stamp: changedAt) }
            onHeld?()
            return
        }
        localChanged(stamp: changedAt)
    }

    /// iCloud's version of everything this Mac and iCloud both have, laid out here; what's only here is sent, unless
    /// it's something removed since (an old copy's), which goes.
    /// Returns whether that changed anything here.
    @discardableResult
    private func takeICloudKeepingNew(stamp: Date?) -> Bool {
        let export = SyncMapping.export(host.read(), previous: state.base, aliases: state.aliases, emptyBefore: state.emptyFolders,
                                        kept: state.keptProfiles, unsent: state.unsent, gone: gone, now: (stamp.map(edited) ?? editedNow()),
                                        settingsChanged: host.settingTimes.mapValues(edited), settingsNow: editedNow())
        // Removed since, unless Library.json was saved after the removal (an unpin undone), so it's back on purpose.
        let saved = host.libraryStamp
        let new = export.items.filter { name, _ in
            guard state.base[name] == nil, SyncName.id(name) != nil else { return false }
            guard let removed = state.removed[name] else { return true }
            return saved.map { $0 > removed } ?? false
        }
        let shown = state.base.filter { !state.heldNames.contains($0.key) && SyncName.id($0.key) != nil }
        let differs = export.items.contains { name, item in new[name] == nil && SyncName.id(name) != nil && shown[name].map { !$0.sameContent(as: item) } ?? true }
            || shown.keys.contains { export.items[$0] == nil }
        if differs { onTakingICloud?(); onEvent?("an older library here took iCloud's version", []) }
        queue(diff(new, deletes: false, stamp: stamp))
        layOut()
        return differs
    }

    /// More than 10 of one kind, and more than a quarter of them, gone at once: a library file replaced or rolled
    /// back rather than things removed by hand. Returns everything gone.
    static func manyRemovals(from base: [String: SyncItem], to items: [String: SyncItem], unsent: Set<String> = []) -> Set<String>? {
        var total: [Substring: Int] = [:], gone: [Substring: Int] = [:]
        var names: Set<String> = []
        for (name, item) in base where SyncName.id(name) != nil {
            if case .unknown = item.body { continue }
            let kind = name.prefix { $0 != "." }
            total[kind, default: 0] += 1
            if items[name] == nil, !unsent.contains(name) { gone[kind, default: 0] += 1; names.insert(name) }
        }
        let many = gone.filter { kind, count in count > 10 && Double(count) > Double(total[kind] ?? 0) * 0.25 }
        return many.isEmpty ? nil : names
    }

    /// Held removals brought back, as iCloud has them.
    func bringBackHeld() {
        guard !isClosed, !state.heldNames.isEmpty else { return }
        onEvent?("held removals restored", Array(state.heldNames))
        state.heldNames = []
        layOut()
        onHeld?()
    }

    /// Held removals sent: removed from iCloud, and so from every Mac.
    func sendHeld() {
        guard !isClosed, !state.heldNames.isEmpty else { return }
        let names = state.heldNames.filter { state.base[$0] != nil }
        onEvent?("held removals sent", Array(names))
        state.heldNames = []
        for name in names {
            state.base[name] = nil
            state.unsent.remove(name)
            state.removed[name] = now()
        }
        let noted = noteRemovals(Array(names), at: editedNow())
        queue((noted.map { [$0] } ?? [], Array(names)))
        layOut()
        onHeld?()
    }

    /// Everything the server hasn't confirmed, from the state rather than the server's own queue: edits made while
    /// there was no server (offline, before connecting) and what a quit before the server saved its queue lost.
    func requeue() {
        guard !isClosed else { return }
        let deletes = state.serverPayloads.keys.filter { state.base[$0] == nil }
        queue((Array(state.unsent.subtracting(state.goneAsked)), deletes))
    }

    /// Whether a removal waiting to go up still stands: not once an edit made later on another Mac brought the item back.
    func sendsRemoval(of name: String) -> Bool { state.base[name] == nil }

    private func queue(_ changes: (saves: [String], deletes: [String])) {
        guard !changes.saves.isEmpty || !changes.deletes.isEmpty else { return }
        server?.queue(saves: SyncName.ordered(changes.saves), deletes: SyncName.ordered(changes.deletes))
    }

    private func diff(_ exported: [String: SyncItem], deletes allowDeletes: Bool, stamp: Date? = nil) -> (saves: [String], deletes: [String]) {
        var items = exported
        var saves: [String] = [], deletes: [String] = []
        let dated = stamp.map(edited) ?? editedNow()
        let stamp = stamp ?? now()
        // The removals record isn't the library's: kept as it is, and added to below.
        if let removals = state.base[SyncName.removals] { items[SyncName.removals] = removals }
        for (name, var item) in items {
            if let old = state.base[name], old.sameContent(as: item) { continue }
            if item.type != SyncBody.settingsType { item.modified = dated }
            // Back here (an unpin undone): no longer removed.
            state.removed[name] = nil
            state.base[name] = item
            state.unsent.insert(name)
            saves.append(name)
        }
        if allowDeletes {
            for (name, item) in state.base where items[name] == nil && !state.heldNames.contains(name) {
                // A kind only a newer Zigzag reads is left as it is.
                if case .unknown = item.body { continue }
                state.base[name] = nil
                state.unsent.remove(name)
                deletes.append(name)
                state.removed[name] = stamp
            }
            if !deletes.isEmpty, let name = noteRemovals(deletes, at: dated) { saves.append(name) }
        }
        return (saves, deletes)
    }

    /// Removals sent from here go in the removals record too, with when. Returns its name when it changed.
    private func noteRemovals(_ names: [String], at date: Date) -> String? {
        var removals: [String: Date] = if case .removals(let r)? = state.base[SyncName.removals]?.body { r.names } else { [:] }
        for name in names where SyncName.id(name) != nil { removals[name] = max(removals[name] ?? date, date) }
        removals = removals.filter { editedNow().timeIntervalSince($0.value) < SyncRemovals.kept }
        state.base[SyncName.removals] = SyncItem(.removals(SyncRemovals(names: removals)), modified: editedNow())
        state.unsent.insert(SyncName.removals)
        return SyncName.removals
    }

    /// When `name` was removed on some Mac, as the removals record has it.
    private func removedAt(_ name: String) -> Date? {
        // One dated ahead of this Mac's clock came from a Mac whose clock runs fast: no guide.
        if case .removals(let r)? = state.base[SyncName.removals]?.body, let at = r.names[name], at <= editedNow().addingTimeInterval(Self.clockSlack) { return at }
        return nil
    }

    /// Records known removed, here or on another Mac: what was filed into one meanwhile doesn't wait for it. Also
    /// those still here that another Mac removed after their last edit, whose removal is on its way: they wait for it.
    var gone: Set<String> {
        let notes: [String: Date] = if case .removals(let r)? = state.base[SyncName.removals]?.body { r.names } else { [:] }
        var names = Set(state.removed.keys).union(notes.keys).subtracting(state.base.keys)
        for (name, at) in notes { if let item = state.base[name], item.modified < at { names.insert(name) } }
        return names
    }

    /// Into the library, noting when, so a Library.json that didn't get it (Zigzag ended before saving) is told apart.
    func write(_ library: SyncLibrary) {
        isApplying = true
        host.write(library)
        isApplying = false
        state.wroteLibrary = now()
    }

    /// What was laid out from the records, into the library.
    func write(_ applied: SyncMapping.Applied) {
        follow(applied.followed)
        state.waitingPictures = applied.pictures
        write(applied.library)
    }

    /// The library laid out from the records, then read back: what that changed (a page whose folder is gone, now
    /// at the top of its space) goes up too.
    func layOut() {
        write(SyncMapping.apply(state.base.filter { !state.heldNames.contains($0.key) }, onto: host.read(), aliases: state.aliases,
                                kept: state.keptProfiles, unsent: state.unsent, gone: gone, pictures: state.waitingPictures))
        localChanged()
    }

    // MARK: Changes from the server

    /// `startedAt`: when the fetch that brought these started.
    func fetched(_ records: [SyncRemote], deleted: [String], startedAt: Date? = nil) {
        guard !isClosed else { return }
        let started = startedAt ?? now()
        for record in records {
            // Only a save newer than the one known here: this Mac's own, read back, isn't one.
            let newer = record.serverModified.map { date in state.serverDates[record.name].map { date > $0 } ?? true } ?? true
            if newer { state.savedSeen[record.name] = max(state.savedSeen[record.name] ?? .distantPast, started) }
            arrive(record.name, record)
        }
        // A removal from a fetch that started before one that brought a newer save is stale.
        for name in deleted where !(state.savedSeen[name].map { $0 > started } ?? false) { arrive(name, nil) }
        if !records.isEmpty { onEvent?("fetched", records.map(\.name)) }
        if !deleted.isEmpty { onEvent?("fetched removals", deleted) }
        if !records.isEmpty || !deleted.isEmpty { onChange?() }
    }

    /// A read of the whole zone is done: what iCloud had and doesn't any more was removed there. What this Mac saved
    /// after the read started (`startedAt`) may be missing from pages read before it went up, so it isn't.
    func readAll(_ names: Set<String>, startedAt: Date) {
        guard !isClosed, state.merged else { return }
        for name in state.serverPayloads.keys where !names.contains(name) && state.incoming[name] == nil {
            if let saved = ownSaves[name], saved >= startedAt { continue }
            onEvent?("gone from iCloud's full read", [name])
            arrive(name, nil)
        }
    }

    /// When this Mac's own saves went through, by record name, this launch.
    private var ownSaves: [String: Date] = [:]

    /// A fetch is done: the first sync merges, later ones settle what came. `zoneRead`: it read all there is, so what
    /// didn't come isn't in iCloud yet. `answered`: iCloud answered it, so this Mac is synced as of now.
    func fetchFinished(zoneRead: Bool = true, answered: Bool = true) {
        guard !isClosed else { return }
        if !state.merged {
            firstSyncOrWait()
        } else {
            settle()
            // Saves that found their record gone, now that iCloud's removals are read.
            for name in state.goneAsked where state.unsent.contains(name) {
                state.goneRead.insert(name)
                decideGone(name)
            }
            state.goneAsked = []
            if zoneRead { followFolders() }
        }
        if answered { state.lastSynced = now() }
        onChange?()
    }

    /// What waited for its parent when the library was last read (`SyncMapping.waiting`).
    private var waiting: Set<String> = []
    /// Pages and folders in another space than their folder once the last fetch was done, as they'd be in its space.
    private var strays: [String: SyncItem] = [:]
    /// Since when `strays` has been the same.
    private var straysSince = Date.distantPast

    /// How long pages wait for the rest of their folder's move, with no more of it arriving.
    static let folderMoveWait: TimeInterval = 60

    /// A page or folder whose folder is in another space waits for the rest of a move read halfway. Still so a minute
    /// later, it was pinned or changed there while the folder moved elsewhere: it goes where its folder is.
    private func followFolders() {
        guard !waiting.isEmpty, host.read().choices.spaces else { strays = [:]; return }
        // What changed here first, so laying out doesn't undo it.
        localChanged()
        let found = SyncMapping.strays(state.base.filter { !state.heldNames.contains($0.key) }, held: waiting, unsent: state.unsent,
                                       kept: keptNames, gone: gone)
        // All together: a page put right without the folder it's in would fall out of it. The clock may have been set back.
        let now = now()
        if found != strays || now < straysSince { (strays, straysSince) = (found, now) }
        guard !strays.isEmpty else { return }
        guard now.timeIntervalSince(straysSince) >= Self.folderMoveWait else { onNeedsLaterFetch?(); return }
        strays = [:]
        follow(found)
        layOut()
    }

    /// Pages and folders put in their folder's space, each with its own date, and sent.
    private func follow(_ moved: [String: SyncItem]) {
        guard !moved.isEmpty else { return }
        onEvent?("moved after their folder", Array(moved.keys))
        state.base.merge(moved) { $1 }
        state.unsent.formUnion(moved.keys)
        queue((Array(moved.keys), []))
    }

    private func settle() {
        guard !state.incoming.isEmpty || !state.incomingRemoved.isEmpty else { return }
        // What changed here first, so it isn't taken for something the server undid.
        localChanged()
        let arrived = incoming
        clearIncoming()
        var changed = false
        var resend: [String] = []
        var profilesGone: Set<UUID> = []
        let stamp = now()
        state.fetches += 1
        let fetch = state.fetches
        state.leftovers = state.leftovers.filter { $0.value.fetch >= fetch - 1 }
        state.savedSeen = state.savedSeen.filter { stamp.timeIntervalSince($0.value) < 24 * 3600 }
        state.removed = state.removed.filter { stamp.timeIntervalSince($0.value) < 180 * 24 * 3600 }
        // Records first, then removals.
        for case let (name, record?) in arrived {
            // A space moved off another profile to the first one: that profile's removal may be next.
            if case .space(let old)? = state.base[name]?.body, old.profile != Profile.defaultID,
               case .space(let new) = SyncBody.decode(type: record.type, payload: record.payload), new.profile == Profile.defaultID {
                state.leftovers["space:" + name] = SyncLeftover(fetch: fetch, profile: old.profile)
            }
            let outcome = take(record)
            changed = changed || outcome.changed
            if outcome.resend { resend.append(name) }
        }
        for (name, record) in arrived where record == nil {
            state.systemFields[name] = nil
            state.serverPayloads[name] = nil
            state.serverDates[name] = nil
            // Changed here since: it comes back rather than vanish, unless the removal came after the change (an
            // edit from a Mac restored from a backup).
            if state.unsent.contains(name) {
                if let at = removedAt(name), let edit = state.base[name]?.modified, at > edit {
                    state.unsent.remove(name)
                } else {
                    resend.append(name)
                    continue
                }
            }
            state.heldNames.remove(name)
            if state.base[name] != nil { state.removed[name] = stamp }
            if let item = state.base.removeValue(forKey: name) {
                // A profile removed elsewhere stays here, never its data erased: it's this Mac's own from now on.
                if name.hasPrefix("profile."), let id = SyncName.id(name).map(state.aliases.local), id != Profile.defaultID {
                    state.keptProfiles.insert(id)
                    profilesGone.insert(id)
                }
                // Another profile's favorite: kept a while, in case its profile's removal comes next.
                if case .favorite(let favorite) = item.body, favorite.profile != Profile.defaultID {
                    state.leftovers[name] = SyncLeftover(fetch: fetch, favorite: item)
                }
                changed = true
            }
        }
        if !resend.isEmpty { onEvent?("kept this Mac's newer version", resend) }
        queue((resend, []))
        guard changed else { return }
        let before = host.read().settings
        layOut()
        // Another profile's preferences unset from elsewhere: kept a while too.
        let after = host.read().settings
        for (key, value) in before where after[key] == nil {
            if let profile = SyncPreferences.owner(key).profile, profile != Profile.defaultID {
                state.leftovers["setting:" + key] = SyncLeftover(fetch: fetch, value: value)
            }
        }
        if !profilesGone.isEmpty { bringBack(profilesGone) }
    }

    /// A profile removed elsewhere stays here with what was removed from it just before.
    private func bringBack(_ profiles: Set<UUID>) {
        var library = host.read()
        var directory = library.contents.directory
        var brought = false
        for (name, leftover) in state.leftovers {
            if case .favorite(let favorite)? = leftover.favorite?.body, profiles.contains(state.aliases.local(favorite.profile)),
               let id = SyncName.id(name).map(state.aliases.local), !library.contents.favorites.contains(where: { $0.id == id }) {
                library.contents.favorites.append(Bookmark(id: id, url: favorite.url, title: favorite.title, icon: favorite.icon))
                directory.assign(favorite: id, to: state.aliases.local(favorite.profile))
            } else if name.hasPrefix("space:"), let profile = leftover.profile.map(state.aliases.local), profiles.contains(profile),
                      let id = SyncName.id(String(name.dropFirst("space:".count))).map(state.aliases.local),
                      library.contents.spaces.contains(where: { $0.id == id }) {
                directory.assign(space: id, to: profile)
            } else if name.hasPrefix("setting:"), let value = leftover.value {
                let key = String(name.dropFirst("setting:".count))
                guard let profile = SyncPreferences.owner(key).profile, profiles.contains(profile), library.settings[key] == nil else { continue }
                library.settings[key] = value
            } else {
                continue
            }
            state.leftovers[name] = nil
            brought = true
        }
        guard brought else { return }
        library.contents.directory = directory
        write(library)
    }

    /// The server's version of a record meets this Mac's. Returns whether the library changes, and whether this
    /// Mac's version still has to go up.
    private func take(_ record: SyncRemote) -> (changed: Bool, resend: Bool) {
        // An older copy than the one here (two fetches crossing): nothing to do.
        if let date = record.serverModified, let known = state.serverDates[record.name], date < known { return (false, false) }
        if let date = record.serverModified {
            state.serverDates[record.name] = date
            state.lastServerSave = max(state.lastServerSave ?? date, date)
        }
        // What both Macs started from, for merging the rules and splits entry by entry.
        let ancestor = state.serverPayloads[record.name].map { SyncItem(type: record.type, payload: $0, modified: .distantPast) }
        state.systemFields[record.name] = record.systemFields
        state.serverPayloads[record.name] = record.payload
        let theirs = Self.clamped(SyncItem(SyncBody.decode(type: record.type, payload: record.payload), modified: record.modified), savedAt: record.serverModified)
        guard let mine = state.base[record.name] else {
            // Removed here since that edit, and iCloud hasn't heard (sync was off, or this Mac offline): it stays
            // removed, and the removal goes up.
            if ancestor != nil, SyncName.id(record.name) != nil, let at = removedAt(record.name) ?? state.removed[record.name], at > theirs.modified {
                queue(([], [record.name]))
                return (false, false)
            }
            state.removed[record.name] = nil
            state.base[record.name] = theirs
            return (true, false)
        }
        guard state.unsent.contains(record.name) else {
            state.base[record.name] = theirs
            return (!mine.sameContent(as: theirs), false)
        }
        let resolved = Self.resolve(mine, theirs, ancestor: ancestor)
        if resolved.sameContent(as: theirs) {
            state.base[record.name] = theirs
            state.unsent.remove(record.name)
            return (!mine.sameContent(as: theirs), false)
        }
        state.base[record.name] = resolved
        return (!mine.sameContent(as: resolved), true)
    }

    /// Last writer wins, by date; a tie goes to the server's. Preferences meet key by key.
    /// The site rules meet rule by rule, and a space's or profile's splits split by split, against what both started
    /// from (`ancestor`), so an edit on each Mac keeps both.
    static func resolve(_ mine: SyncItem, _ theirs: SyncItem, ancestor: SyncItem? = nil) -> SyncItem {
        let modified = max(mine.modified, theirs.modified)
        let mineWins = mine.modified > theirs.modified
        switch (mine.body, theirs.body, ancestor?.body) {
        case (.settings(let a), .settings(let b), _):
            return SyncItem(.settings(SyncSettings(values: SyncSettings.merged(b.values, a.values))), modified: modified)
        case (.removals(let a), .removals(let b), _):
            return SyncItem(.removals(SyncRemovals(names: a.names.merging(b.names) { max($0, $1) })), modified: modified)
        case (.rules(let m), .rules(let t), let base):
            let a: [SiteRoutes.Route] = if case .rules(let r)? = base { r.routes.rules } else { [] }
            var routes = t.routes
            routes.rules = merged(a, m.routes.rules, t.routes.rules, id: { $0.id.uuidString }, mineWins: mineWins)
            var rules = t
            rules.routes = routes
            return SyncItem(.rules(rules), modified: modified)
        case (.space(let m), .space(let t), let base):
            var winner = mineWins ? m : t
            let a: [PinnedSplit] = if case .space(let s)? = base { s.splits } else { [] }
            winner.splits = merged(a, m.splits, t.splits, id: splitKey, mineWins: mineWins)
            return SyncItem(.space(winner), modified: modified)
        case (.openTabs(let m), .openTabs(let t), let base):
            let a: SyncOpenTabs? = if case .openTabs(let a)? = base { a } else { nil }
            return SyncItem(.openTabs(SyncOpenTabs.merged(m, t, ancestor: a)), modified: modified)
        case (.extensions(let m), .extensions(let t), _):
            return SyncItem(.extensions(SyncExtensions.merged(m, t)), modified: modified)
        case (.profile(let m), .profile(let t), let base):
            var winner = mineWins ? m : t
            let a: [PinnedSplit] = if case .profile(let p)? = base { p.favoriteSplits } else { [] }
            winner.favoriteSplits = merged(a, m.favoriteSplits, t.favoriteSplits, id: splitKey, mineWins: mineWins)
            return SyncItem(.profile(winner), modified: modified)
        default:
            return mineWins ? mine : theirs
        }
    }

    private static func splitKey(_ split: PinnedSplit) -> String { split.ids.map(\.uuidString).joined(separator: " ") }

    /// A three-way merge of lists by `id`: what only one side changed takes that side's, what both changed the later
    /// side's; theirs keep their order, and what only mine has goes after what it follows in mine.
    static func merged<T: Encodable>(_ ancestor: [T], _ mine: [T], _ theirs: [T], id: (T) -> String, mineWins: Bool) -> [T] {
        func index(_ list: [T]) -> [String: T] { Dictionary(list.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a }) }
        let a = index(ancestor), m = index(mine), t = index(theirs)
        let encoder = SyncBody.encoder()
        func same(_ x: T?, _ y: T?) -> Bool {
            switch (x, y) {
            case (nil, nil): true
            case let (x?, y?): (try? encoder.encode(x)) == (try? encoder.encode(y))
            default: false
            }
        }
        func chosen(_ key: String) -> T? {
            if same(m[key], a[key]) { return t[key] }
            if same(t[key], a[key]) { return m[key] }
            return mineWins ? m[key] : t[key]
        }
        var result = theirs.compactMap { chosen(id($0)) }
        var placed = Set(result.map(id))
        var after: String?
        for item in mine {
            let key = id(item)
            if placed.contains(key) { after = key; continue }
            guard let value = chosen(key) else { continue }
            let at = after.flatMap { k in result.firstIndex { id($0) == k } }.map { $0 + 1 } ?? 0
            result.insert(value, at: at)
            placed.insert(key)
            after = key
        }
        return result
    }

    // MARK: The first sync

    /// The first sync into an empty iCloud claims it: one record ("claim"), saved only if no other Mac's is there, so
    /// two Macs turned on at once can't both send their library as the first. The Mac whose claim is saved sends its
    /// library, then marks the claim complete. Another reads the claim and waits for that, then merges as any Mac
    /// joining a library does. A claim left incomplete for `claimTimeout` (that Mac quit or went offline halfway) is
    /// waited for no longer: what's there is merged, and what comes later arrives as usual.
    struct SyncClaim: Codable {
        var device: UUID
        var complete: Bool
        var format = 1
    }

    static let claimType = "Claim"
    static let claimTimeout: TimeInterval = 30 * 60

    private static func claimItem(_ claim: SyncClaim) -> SyncItem {
        SyncItem(type: claimType, payload: (try? SyncBody.encoder().encode(claim)) ?? Data("{}".utf8), modified: Date())
    }

    /// The first fetch is done: merge, wait for another Mac's first sync, or claim an empty iCloud.
    private func firstSyncOrWait() {
        let device = state.device ?? UUID()
        state.device = device
        if let record = state.incoming[SyncName.claim], let claim = try? SyncBody.decoder().decode(SyncClaim.self, from: record.payload) {
            if claim.device == device || claim.complete {
                mergeFirst()
                return
            }
            // Another Mac's first sync is going up. Its claim is renewed as each part goes up; one not renewed for
            // `claimTimeout`, counted from when iCloud last saved it or this Mac first saw it, whichever is later (a
            // clock set wrong can't cut it short), is taken over: this Mac sends as the first, if no other took it.
            let seen = state.claimSeen ?? now()
            state.claimSeen = seen
            let renewed = max(record.serverModified ?? seen, seen)
            if now().timeIntervalSince(renewed) >= Self.claimTimeout {
                state.systemFields[SyncName.claim] = record.systemFields
                state.base[SyncName.claim] = Self.claimItem(SyncClaim(device: device, complete: false))
                state.unsent.insert(SyncName.claim)
                queue(([SyncName.claim], []))
            } else {
                onWaiting?()
            }
            onChange?()
            return
        }
        // iCloud has a library (and no claim): merged as usual.
        guard !state.incoming.keys.contains(where: { SyncName.id($0) != nil }) else { mergeFirst(); return }
        guard state.base[SyncName.claim] == nil else { return }
        state.base[SyncName.claim] = Self.claimItem(SyncClaim(device: device, complete: false))
        state.unsent.insert(SyncName.claim)
        queue(([SyncName.claim], []))
        onChange?()
    }

    /// What this Mac's first sync still has to send: not the claim, a type iCloud doesn't know yet, or what's too big.
    private var leftToSend: Set<String> { state.unsent.subtracting([SyncName.claim]).subtracting(heldNames).subtracting(tooBigNames) }

    /// After a part of this Mac's first sync went up: the claim is renewed before the next part, or, all gone up,
    /// marked complete.
    private func renewClaim() {
        guard state.claimed, state.merged, let device = state.device else { return }
        let done = leftToSend.isEmpty
        if done { state.claimed = false }
        state.base[SyncName.claim] = Self.claimItem(SyncClaim(device: device, complete: done))
        state.unsent.insert(SyncName.claim)
        queue(([SyncName.claim], []))
    }

    /// Whether the next part of what goes up is the claim alone: while this Mac's first sync goes up, each part waits
    /// for the claim to be renewed, so one taken over by another Mac stops it before more goes up.
    var claimFirst: Bool { state.claimed && state.unsent.contains(SyncName.claim) }

    /// Another Mac took the claim over while this one's first sync was stalled: what hasn't gone up isn't sent, and
    /// this Mac merges with what's there as a Mac joining does, once that Mac's first sync is done. What went up stays.
    private func lostClaim() {
        startOver()
        onStartedOver?()
    }

    /// The first sync on this Mac: iCloud's records and the library here put together, nothing removed.
    private func mergeFirst() {
        let claim = state.base[SyncName.claim]
        var server: [String: SyncItem] = [:]
        for case let (name, record?) in incoming {
            if let date = record.serverModified { state.serverDates[name] = date }
            state.systemFields[name] = record.systemFields
            state.serverPayloads[name] = record.payload
            server[name] = Self.clamped(SyncItem(SyncBody.decode(type: record.type, payload: record.payload), modified: record.modified), savedAt: record.serverModified)
        }
        clearIncoming()
        let merge = SyncMerge.merge(local: host.read(), server: server, previous: state.aliases, now: editedNow())
        state.aliases = merge.matches(keeping: state.aliases)
        state.base = server
        if server[SyncName.claim] == nil, let claim { state.base[SyncName.claim] = claim }
        // This Mac's own claim, saved before it could note that (a quit): its first sync carries on.
        if let record = server[SyncName.claim], let own = try? SyncBody.decoder().decode(SyncClaim.self, from: record.payload),
           own.device == state.device, !own.complete {
            state.claimed = true
        }
        state.claimSeen = nil
        state.merged = true
        let onlyHere = Set(merge.items.keys).subtracting(server.keys)
        onEvent?("first sync merged, added from here", Array(onlyHere))
        write(SyncMapping.apply(merge.items, onto: host.read(), aliases: state.aliases, unsent: onlyHere))
        let export = SyncMapping.export(host.read(), previous: state.base, aliases: state.aliases, now: editedNow())
        state.emptyFolders = export.emptyFolders
        waiting = export.waiting
        // Nothing in iCloud is removed because this Mac lacks it.
        queue(diff(export.items, deletes: false))
    }

    // MARK: Sending

    /// iCloud takes a record up to 1 MB, its own fields included.
    static let largestPayload = 900_000

    /// The record to send for `name`, or nil when there's nothing to send (it was removed here since), or it's too big
    /// for iCloud: it isn't sent, never trimmed, stays as it is on this Mac, and goes up with the first change once it
    /// fits again; what else changed keeps syncing.
    func upload(_ name: String) -> SyncUpload? {
        guard let item = state.base[name] else { tooBigNames.remove(name); return nil }
        if case .unknown = item.body, item.type != Self.claimType { return nil }
        if heldTypes.contains(item.type) { return nil }
        let payload = SyncBody.overlay(item.payload, on: state.serverPayloads[name], type: item.type)
        guard payload.count <= Self.largestPayload else { tooBigNames.insert(name); return nil }
        tooBigNames.remove(name)
        return SyncUpload(name: name, type: item.type, payload: payload, modified: item.modified, systemFields: state.systemFields[name])
    }

    func saved(_ records: [SyncRemote], sentAt: Date? = nil) {
        guard !isClosed else { return }
        if !records.isEmpty { onEvent?("saved", records.map(\.name)) }
        // How far this Mac's clock runs ahead of iCloud's, at least: the send started (`sentAt`, by this clock) before
        // iCloud saved it, so a slow answer or a Mac asleep before it heard back can only make it look less ahead.
        if let sentAt, let first = records.compactMap(\.serverModified).min() {
            let ahead = sentAt.timeIntervalSince(first)
            if ahead <= Self.clockAheadMost { state.clockAhead = ahead > Self.clockSlack ? ahead : nil }
        }
        if let newest = records.compactMap(\.serverModified).max() { state.lastServerSave = max(state.lastServerSave ?? newest, newest) }
        for record in records {
            ownSaves[record.name] = now()
            state.systemFields[record.name] = record.systemFields
            state.serverPayloads[record.name] = record.payload
            if let date = record.serverModified { state.serverDates[record.name] = date }
            if let item = state.base[record.name], item.modified == record.modified { state.unsent.remove(record.name) }
        }
        state.lastSynced = now()
        if !records.isEmpty { onTypesSaved?(Set(records.map(\.type))) }
        onChange?()
        // This Mac's claim saved: it's the first; its library goes up, renewing the claim between parts, then the claim
        // says it's complete.
        if !state.merged, records.contains(where: { $0.name == SyncName.claim }) {
            state.claimed = true
            // Renewed before the first part goes up, so it's queued first.
            state.unsent.insert(SyncName.claim)
            queue(([SyncName.claim], []))
            mergeFirst()
            if leftToSend.isEmpty { renewClaim() }
            return
        }
        if records.contains(where: { $0.name != SyncName.claim }) { renewClaim() }
    }

    func deleteFailed(_ name: String, _ failure: SyncDeleteFailure) {
        onEvent?(failure == .gone ? "removal found it already gone" : "removal found the zone gone", [name])
        switch failure {
        case .gone:
            deleted([name])
        case .zoneMissing:
            if state.merged { onZoneGone?() } else { deleted([name]) }
        }
    }

    /// A save that found the record gone, once iCloud's removals have been read: removed after it changed here (a Mac
    /// restored from a backup), the removal wins; removed while it changed here, the change wins and it comes back.
    private func decideGone(_ name: String) {
        state.goneAsked.remove(name)
        state.goneRead.remove(name)
        if let at = removedAt(name), let edit = state.base[name]?.modified, at > edit {
            state.base[name] = nil
            state.unsent.remove(name)
            state.systemFields[name] = nil
            state.serverPayloads[name] = nil
            layOut()
            return
        }
        state.systemFields[name] = nil
        state.serverPayloads[name] = nil
        if state.base[name] != nil { state.unsent.insert(name); queue(([name], [])) }
    }

    func deleted(_ names: [String]) {
        guard !isClosed else { return }
        if !names.isEmpty { onEvent?("removed from iCloud", names) }
        for name in names where state.base[name] == nil {
            state.systemFields[name] = nil
            state.serverPayloads[name] = nil
            state.serverDates[name] = nil
        }
        onChange?()
    }

    /// Records another Mac changed first, as iCloud has them: all of one send's at once, since settling reads and lays
    /// out the whole library.
    func savesConflicted(_ records: [SyncRemote]) {
        guard !isClosed, !records.isEmpty else { return }
        onEvent?("save met a newer version", records.map(\.name))
        let claim = records.contains { $0.name == SyncName.claim }
        if claim, state.merged, state.claimed {
            lostClaim()
            return
        }
        for record in records { arrive(record.name, record) }
        if state.merged {
            settle()
        } else if claim {
            // Another Mac claimed it first: this one waits for it, reading everything again.
            state.base[SyncName.claim] = nil
            state.unsent.remove(SyncName.claim)
            onWaiting?()
        }
        onChange?()
    }

    func saveFailed(_ name: String, _ failure: SyncSaveFailure) {
        guard !isClosed else { return }
        let why = switch failure {
        case .conflictUnread: "save met a newer version, fetching it"
        case .gone: "save found it removed"
        case .zoneMissing: "save found the zone gone"
        case .conflict, .typeMissing: ""
        }
        // A missing type is noted once, by its owner, and a conflict by `savesConflicted`.
        if !why.isEmpty { onEvent?(why, [name]) }
        switch failure {
        case .typeMissing:
            // Stays unsent, and goes up once iCloud has the type.
            guard let type = state.base[name]?.type else { break }
            state.unsent.insert(name)
            onTypeMissing?(type)
        case .conflict(let record):
            savesConflicted([record])
            return
        case .conflictUnread:
            // Stays unsent, so it goes up again once the fetch has merged it.
            if state.base[name] != nil { state.unsent.insert(name) }
            onNeedsFetch?()
        case .gone:
            // When it was removed isn't known here yet: read iCloud's removals first, then decide.
            guard removedAt(name) != nil || state.goneRead.contains(name) else {
                state.goneAsked.insert(name)
                onNeedsFetch?()
                break
            }
            decideGone(name)
        case .zoneMissing:
            // After the first sync it was removed or reset, never made again from here.
            if state.merged { onZoneGone?(); return }
            state.systemFields = [:]
            state.unsent.formUnion(state.base.keys)
            queue((Array(state.base.keys), []))
        }
        onChange?()
    }

    /// Everything here goes up again from scratch (iCloud's copy was reset): merged again on the next fetch.
    func startOver() {
        onEvent?("started over as a first sync", [])
        let account = state.account, aliases = state.aliases, device = state.device, seen = state.claimSeen
        state = SyncState()
        state.account = account
        state.aliases = aliases
        state.device = device
        state.claimSeen = seen
        clearIncoming()
        onChange?()
    }
}
