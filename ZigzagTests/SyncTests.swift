import AppKit
import CloudKit
import Foundation
import Testing
@testable import Zigzag

// MARK: - A stand-in for iCloud, and Macs that sync with it

/// The private database's zone as CloudKit keeps it: each record with a change tag, saves that name a stale tag
/// refused, and a change log each Mac reads from where it left off.
@MainActor final class FakeCloud {
    struct Stored { var type: String; var payload: Data; var modified: Date; var tag: Int; var server: Date }
    private(set) var records: [String: Stored] = [:]
    private var log: [String] = []
    private var tags = 0
    /// iCloud's own clock: when it last saved something. It only goes forward.
    private var lastSave = Date(timeIntervalSince1970: 1_800_000_000)

    func remote(_ name: String) -> SyncRemote? {
        records[name].map { SyncRemote(name: name, type: $0.type, payload: $0.payload, modified: $0.modified, systemFields: Data(String($0.tag).utf8),
                                       serverModified: $0.server) }
    }

    enum Saved { case saved(SyncRemote), failed(SyncSaveFailure) }

    /// iCloud's copy reset (its encryption keys): the zone is there, empty.
    func reset() { records = [:] }

    /// The zone was removed: Remove from iCloud on another Mac (`.deleted`), or its keys reset (`.encryptedDataReset`).
    func removeZone(reason: CKDatabase.DatabaseChange.Deletion.Reason = .deleted) {
        records = [:]
        zoneRemoved = true
        deletion = reason
    }
    /// Why the zone went, as the database's changes say.
    private(set) var deletion: CKDatabase.DatabaseChange.Deletion.Reason?
    private(set) var zoneRemoved = false
    /// Record types the schema doesn't have, as a new kind not yet deployed to production.
    var missingTypes: Set<String> = []
    /// No room for another change; what's there can still be read.
    var isFull = false

    /// The zone made again, by the first sync after a reset.
    func makeZoneAgain() {
        zoneRemoved = false
        deletion = nil
    }

    /// `at`: the time it really is, as iCloud's clock has it; without one, the record's own date.
    @discardableResult
    func save(_ upload: SyncUpload, at: Date? = nil) -> Saved {
        if zoneRemoved { return .failed(.zoneMissing) }
        if missingTypes.contains(upload.type) { return .failed(.typeMissing) }
        let tag = upload.systemFields.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
        if let current = records[upload.name] {
            if tag != current.tag, let server = remote(upload.name) { return .failed(.conflict(server)) }
        } else if tag != nil {
            return .failed(.gone)
        }
        tags += 1
        lastSave = max(lastSave.addingTimeInterval(0.001), at ?? upload.modified)
        records[upload.name] = Stored(type: upload.type, payload: upload.payload, modified: upload.modified, tag: tags, server: lastSave)
        log.append(upload.name)
        return .saved(remote(upload.name)!)
    }

    /// Whether it was there.
    @discardableResult
    func delete(_ name: String) -> Bool {
        let was = records.removeValue(forKey: name) != nil
        log.append(name)
        return was
    }

    /// What changed since `token`: the records as they are now, and the names removed.
    func changes(since token: Int) -> (records: [SyncRemote], deleted: [String], token: Int) {
        let names = Set(log.dropFirst(token))
        return (names.compactMap(remote), names.filter { records[$0] == nil }, log.count)
    }
}

/// A library in memory, as a Mac's.
@MainActor final class MemoryHost: SyncHost {
    var library: SyncLibrary
    var libraryStamp: Date?
    var settingTimes: [String: Date] = [:]
    init(_ library: SyncLibrary) { self.library = library }
    func read() -> SyncLibrary { library }
    func write(_ library: SyncLibrary) {
        var library = library
        for i in library.contents.spaces.indices {
            let space = library.contents.spaces[i]
            let tidy = Library.tidied(space.bookmarks, space.folders ?? [], space.pinnedSplits ?? [])
            library.contents.spaces[i].bookmarks = tidy.bookmarks
            library.contents.spaces[i].folders = space.folders == nil && tidy.folders.isEmpty ? nil : tidy.folders
            library.contents.spaces[i].pinnedSplits = tidy.splits.isEmpty ? nil : tidy.splits
        }
        self.library = library
    }
}

/// One Mac: its library, its sync, and its link to the cloud, which can be cut.
@MainActor final class FakeMac: SyncServer, SyncTransport {
    let host: MemoryHost
    let session: SyncSession
    let cloud: FakeCloud
    var online = true
    /// Syncs that fail before one gets through, as iCloud refusing them (HTTP 500).
    var failing = 0
    /// A push said something changed: only then does a fetch of what's pending ask the server.
    var pushed = false
    /// The zone isn't in iCloud.
    var zoneMissing = false
    /// How far it has read, kept in the state as Zigzag keeps its own zone token.
    private var token: Int {
        get { session.state.zoneToken.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0 }
        set { session.updateState { $0.zoneToken = Data(String(newValue).utf8) } }
    }
    private(set) var saves: [String] = []
    private(set) var deletes: [String] = []
    private(set) var sent = 0
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    /// How far ahead of the real time this Mac's clock runs.
    var skew: TimeInterval = 0

    init(_ cloud: FakeCloud, _ library: SyncLibrary, clock: Date = Date(timeIntervalSince1970: 1_800_000_000), state: SyncState = SyncState()) {
        self.cloud = cloud
        host = MemoryHost(library)
        session = SyncSession(host: host, state: state)
        self.clock = clock
        session.server = self
        session.now = { [unowned self] in self.clock }
    }

    /// The engine an `ICloudSync` under test connects with, for its own session, on the real clock.
    init(_ cloud: FakeCloud, engineFor session: SyncSession, host: MemoryHost) {
        self.cloud = cloud
        self.host = host
        self.session = session
        realTime = true
    }
    private var realTime = false
    /// The sync this engine works for, told what CKSyncEngine would tell it.
    weak var owner: ICloudSync?
    /// Asking the database why the zone is gone fails this many times, as offline.
    var whyFails = 0

    var library: SyncLibrary {
        get { host.library }
        set { host.library = newValue }
    }

    func queue(saves new: [String], deletes gone: [String]) {
        saves.removeAll { gone.contains($0) }
        deletes.removeAll { new.contains($0) }
        for name in new where !saves.contains(name) { saves.append(name) }
        for name in gone where !deletes.contains(name) { deletes.append(name) }
    }

    /// A change made here, a second after the last.
    func edit(_ change: (inout SyncLibrary) -> Void) {
        clock += 1
        change(&host.library)
        session.localChanged()
    }

    /// Fetches, then sends, until nothing's left to send, as CKSyncEngine does.
    func sync() {
        guard online else { return }
        clock += 1
        for _ in 0..<6 {
            fetch()
            if saves.isEmpty && deletes.isEmpty { return }
            send()
        }
    }

    /// A sync once the wait for the rest of a folder's move is over.
    func syncLater() {
        clock += SyncSession.folderMoveWait
        sync()
    }

    /// A sync that throws while iCloud refuses it.
    func trySync() throws {
        if failing > 0 {
            failing -= 1
            throw CKError(.serverRejectedRequest)
        }
        sync()
    }

    /// As CKSyncEngine: the records arrive, and once merged the fetch settles them itself.
    func fetchChanges(_ scope: SyncFetchScope) async throws {
        if failing > 0 {
            failing -= 1
            throw CKError(.serverRejectedRequest)
        }
        guard scope == .zone || pushed else { return }
        pushed = false
        if zoneMissing || cloud.zoneRemoved { throw CKError(.zoneNotFound) }
        if session.state.merged { owner?.engineFetches() }
        read()
        if session.state.merged {
            session.fetchFinished()
            owner?.engineFetched(answered: true)
        }
    }

    /// A fetch CKSyncEngine starts on its own that iCloud never answers: it only says that it ended.
    func fetchUnanswered() {
        owner?.engineFetches()
        session.fetchFinished(zoneRead: false, answered: false)
        owner?.engineFetched(answered: false)
    }

    func sendChanges() async throws {
        zoneMissing = false
        send()
    }

    func fetch() {
        read()
        session.fetchFinished()
    }

    /// As CloudKit: read from the start, it lists what's there and no removals.
    private func read() {
        let changes = cloud.changes(since: token)
        let all = token == 0
        token = changes.token
        session.fetched(changes.records, deleted: all ? [] : changes.deleted)
        if all { session.readAll(Set(changes.records.map(\.name)), startedAt: clock) }
    }

    /// Only the first `count` changes go up, saves before removals, as the first of several batches; the rest wait.
    func send(first count: Int) {
        let laterSaves = Array(saves.dropFirst(count)), laterDeletes = Array(deletes.dropFirst(max(0, count - saves.count)))
        saves.removeLast(laterSaves.count)
        deletes.removeLast(laterDeletes.count)
        send()
        queue(saves: laterSaves, deletes: laterDeletes)
    }

    func send() {
        let names = saves, gone = deletes
        let sentAt = realTime ? Date() : clock
        saves = []
        deletes = []
        if cloud.isFull, !names.isEmpty {
            // Two batches, each refused.
            owner?.noteSend(saved: [], refused: Dictionary(uniqueKeysWithValues: names.map { ($0, CKError.Code.quotaExceeded.rawValue) }))
            owner?.iCloudFull()
            owner?.iCloudFull()
            return
        }
        var saved: [SyncRemote] = [], newer: [SyncRemote] = []
        for name in names {
            guard let upload = session.upload(name) else { continue }
            sent += 1
            switch cloud.save(upload, at: realTime ? Date() : clock - skew) {
            case .saved(let record): saved.append(record)
            // The claim goes up alone, before the rest.
            case .failed(.conflict(let record)) where name != SyncName.claim: newer.append(record)
            case .failed(let failure): session.saveFailed(name, failure)
            }
        }
        session.saved(saved, sentAt: sentAt)
        var removed: [String] = []
        for name in gone where session.sendsRemoval(of: name) {
            if cloud.delete(name) { removed.append(name) } else { session.deleteFailed(name, .gone) }
        }
        session.deleted(removed)
        session.savesConflicted(newer)
    }
}

/// As CKSyncEngine for an `ICloudSync` under test: a first sync makes the zone, as its saveZone does.
extension FakeMac: SyncEngine {
    var serialization: Data? { nil }
    func start() { if !session.state.merged { cloud.makeZoneAgain() } }
    func stop() {}
    func zoneDeletion() async throws -> CKDatabase.DatabaseChange.Deletion.Reason? {
        if whyFails > 0 {
            whyFails -= 1
            throw CKError(.networkUnavailable)
        }
        return cloud.deletion
    }
}

/// iCloud for an `ICloudSync` under test: an account signed in, its private database, and the engines it made.
@MainActor final class FakeICloud: SyncCloud {
    /// Each account's private database.
    var clouds: [String: FakeCloud]
    var account: String
    var status: CKAccountStatus = .available
    let host: MemoryHost
    private(set) var engines: [FakeMac] = []

    init(_ cloud: FakeCloud, account: String = "_abc", library: SyncLibrary) {
        clouds = [account: cloud]
        self.account = account
        host = MemoryHost(library)
    }

    var cloud: FakeCloud {
        if let cloud = clouds[account] { return cloud }
        let cloud = FakeCloud()
        clouds[account] = cloud
        return cloud
    }

    var isEntitled: Bool { true }
    /// What happens while iCloud is asked about the account.
    var whileAsked: (() throws -> Void)?
    func accountStatus() async throws -> CKAccountStatus {
        try whileAsked?()
        return status
    }
    func userRecordName() async throws -> String { account }

    func engine(for session: SyncSession, owner: ICloudSync) -> SyncEngine {
        let engine = FakeMac(cloud, engineFor: session, host: host)
        engine.owner = owner
        engines.append(engine)
        return engine
    }

    /// What iCloud answers instead of removing the zone.
    var removeError: Error?
    func removeZone() async throws {
        if let removeError { throw removeError }
        cloud.removeZone(reason: .deleted)
    }
    func receivePushes(_ on: Bool) {}
}

// MARK: - Libraries to sync

@MainActor enum Sample {
    static func page(_ path: String, _ title: String? = nil) -> Bookmark {
        Bookmark(url: URL(string: "https://example.com/\(path)")!, title: title ?? path)
    }

    static func library(_ spaces: [SpaceInfo], favorites: [Bookmark] = [], directory: ProfileDirectory = ProfileDirectory(), settings: [String: SettingValue] = [:]) -> SyncLibrary {
        SyncLibrary(contents: Library.Contents(spaces: spaces, favorites: favorites, favoriteSplits: [], siteRoutes: [], directory: directory),
                    searchEngine: .google, settings: settings)
    }

    static func space(_ name: String, _ pages: [Bookmark] = [], folders: [BookmarkFolder]? = nil) -> SpaceInfo {
        var space = SpaceInfo(name: name, color: .sky)
        space.bookmarks = pages
        space.folders = folders
        return space
    }
}

extension SyncLibrary {
    func space(named name: String) -> SpaceInfo? { contents.spaces.first { $0.name == name } }
    var spaceNames: [String] { contents.spaces.map(\.name) }
    func titles(in name: String) -> [String] { space(named: name)?.bookmarks.map(\.title) ?? [] }
    func urls(in name: String) -> [String] { space(named: name)?.bookmarks.map(\.url.lastPathComponent) ?? [] }

    mutating func editSpace(_ name: String, _ change: (inout SpaceInfo) -> Void) {
        guard let i = contents.spaces.firstIndex(where: { $0.name == name }) else { return }
        change(&contents.spaces[i])
    }

    /// What's in a folder, and in the folders inside it.
    func titles(inFolder name: String, of space: String) -> Set<String> {
        guard let space = self.space(named: space), let folders = space.folders, let folder = folders.first(where: { $0.name == name }) else { return [] }
        let pages = folders.pages(in: folder.id)
        return Set(space.bookmarks.filter { pages.contains($0.id) }.map(\.title))
    }

    mutating func pin(_ page: Bookmark, inFolder name: String, of space: String) {
        editSpace(space) { space in
            guard let i = space.folders?.firstIndex(where: { $0.name == name }) else { return }
            space.folders?[i].bookmarkIDs.append(page.id)
            space.bookmarks.append(page)
        }
    }

    /// Moves a folder, with all that's in it, below another space's pinned tabs.
    mutating func moveFolder(_ name: String, from old: String, to new: String) {
        guard let space = self.space(named: old), let folders = space.folders, let id = folders.first(where: { $0.name == name })?.id else { return }
        let moved = Set(folders.descendants(of: id) + [id]), pages = folders.pages(in: id)
        editSpace(old) { space in
            space.folders?.removeAll { moved.contains($0.id) }
            space.bookmarks.removeAll { pages.contains($0.id) }
        }
        editSpace(new) { other in
            other.folders = (other.folders ?? []) + folders.filter { moved.contains($0.id) }.map { folder in
                var folder = folder
                if folder.id == id { folder.parentID = nil }
                return folder
            }
            other.bookmarks += space.bookmarks.filter { pages.contains($0.id) }
        }
    }
}

// MARK: - Tests

/// Sync with iCloud (#459): the records, their order, the first sync's merge, and two Macs editing at once, through
/// an iCloud stand-in. specs/sync.md.
@MainActor struct SyncTests {
    // MARK: Records

    /// A full read where one record failed to come back takes nothing as removed.
    @Test func aFullReadWithAFailedRecordRemovesNothing() {
        let read = CloudEngine.fullRead([], adding: [.success("a"), .success("b")])
        #expect(read == ["a", "b"])
        #expect(CloudEngine.fullRead(read, adding: [.success("c"), .failure(CKError(.networkFailure))]) == nil)
        #expect(CloudEngine.fullRead(nil, adding: [.success("d")]) == nil)
    }

    @Test func everyKindReadsBackAsItWasWritten() {
        var look = SpaceInfo(name: "Work", color: .rose)
        look.icon = "briefcase"
        look.hue = 0.3
        look.glass = true
        let space = SyncSpace(look: look, profile: Profile.defaultID, position: "i", splits: [PinnedSplit(left: UUID(), right: UUID())])
        let source = LiveSource.feed(URL(string: "https://example.com/feed")!)
        let bodies: [SyncBody] = [
            .space(space),
            .profile(SyncProfile(name: "Home", color: .sage, position: "a", favoriteSplits: [])),
            .page(SyncPage(url: URL(string: "https://example.com/a")!, title: "A", icon: "🙂", space: UUID(), parent: UUID(), position: "b")),
            .folder(SyncFolder(name: "Docs", icon: nil, isOpen: false, space: UUID(), parent: nil, position: "c", live: .init(source: source, limit: 10, namedByFeed: true))),
            .favorite(SyncFavorite(url: URL(string: "https://mail.example.com")!, title: "Mail", icon: nil, profile: Profile.defaultID, position: "d")),
            .rules(SyncRules(routes: [SiteRoutes.Route(site: "example.com", spaceID: UUID())])),
            .settings(SyncSettings(values: ["ReaderSize": .init(value: .int(18), modified: Date(timeIntervalSince1970: 100)),
                                            "DarkPages": .init(value: nil, modified: Date(timeIntervalSince1970: 200))])),
        ]
        for body in bodies {
            let item = SyncItem(body, modified: Date(timeIntervalSince1970: 5))
            let read = SyncItem(item.body, modified: item.modified)
            #expect(read == item, "\(body.recordType) changed on the way back")
            if case .unknown = item.body { Issue.record("\(body.recordType) didn't read back") }
        }
        guard case .space(let back) = SyncItem(.space(space), modified: Date()).body else { Issue.record("no space"); return }
        #expect(back.look.name == "Work" && back.look.icon == "briefcase" && back.look.glass == true && back.splits.count == 1)
        // What only this Mac has stays out of the record.
        var local = look
        local.backgroundImage = "picture.heic"
        local.importedFrom = "arc:1"
        local.bookmarks = [Sample.page("a")]
        let stripped = SyncSpace(look: local, profile: Profile.defaultID, position: "a", splits: [])
        #expect(stripped.look.backgroundImage == nil && stripped.look.importedFrom == nil && stripped.look.bookmarks.isEmpty)
    }

    @Test func olderAndNewerRecordsStillRead() {
        // Fields left out read as their defaults; fields a newer Zigzag added are ignored.
        let page = SyncBody.decode(type: SyncBody.pageType, payload: Data(#"{"url":"https://example.com/a","space":"\#(UUID().uuidString)","future":{"x":1}}"#.utf8))
        guard case .page(let p) = page else { Issue.record("page didn't read"); return }
        #expect(p.title == "" && p.parent == nil && p.position == "")
        let profile = SyncBody.decode(type: SyncBody.profileType, payload: Data(#"{"name":"Work","color":"ultraviolet"}"#.utf8))
        guard case .profile(let pr) = profile else { Issue.record("profile didn't read"); return }
        #expect(pr.name == "Work" && pr.color == nil)
        let folder = SyncBody.decode(type: SyncBody.folderType, payload: Data(#"{"name":"F","space":"\#(UUID().uuidString)","live":{"source":{"gitHub":"someday"}}}"#.utf8))
        guard case .folder(let f) = folder else { Issue.record("folder didn't read"); return }
        #expect(f.isOpen && f.live != nil)
        let settings = SyncBody.decode(type: SyncBody.settingsType, payload: Data(#"{"values":{"A":{"value":true,"modified":1},"B":"broken"}}"#.utf8))
        guard case .settings(let s) = settings else { Issue.record("settings didn't read"); return }
        #expect(s.values.keys.sorted() == ["A"])
        // A kind only a newer Zigzag knows is kept as it came, and a damaged record too.
        #expect({ if case .unknown = SyncBody.decode(type: "Reminder", payload: Data("{}".utf8)) { true } else { false } }())
        #expect({ if case .unknown = SyncBody.decode(type: SyncBody.pageType, payload: Data("{".utf8)) { true } else { false } }())
    }

    /// A folder's place isn't sent: it counts this Mac's pages. Applied, it comes from the synced order, which keeps an
    /// empty folder at the top of where it sits.
    @Test func aFoldersPlaceComesFromTheSyncedOrder() throws {
        let one = Sample.page("one", "One"), two = Sample.page("two", "Two")
        var folder = BookmarkFolder(name: "Empty")
        folder.rank = 0.5
        let library = Sample.library([Sample.space("Home", [one, two], folders: [folder])])
        let export = SyncMapping.export(library, previous: [:], aliases: SyncAliases())
        #expect(!SyncBody.knownKeys(of: SyncBody.folderType).contains("rank"))
        let applied = SyncMapping.apply(export.items, onto: Sample.library([Sample.space("Home")]), aliases: SyncAliases()).library
        let space = try #require(applied.space(named: "Home"))
        #expect(space.bookmarks.map(\.title) == ["One", "Two"])
        let rank = try #require(space.folders?.first?.rank)
        #expect(rank < 0, "\(rank)")
    }

    @Test func aNewerZigzagsFieldsSurviveAnEditHere() {
        let server = Data(#"{"url":"https://example.com/old","title":"Old","space":"\#(UUID().uuidString)","position":"a","future":"kept","icon":"star"}"#.utf8)
        let mine = SyncBody.page(SyncPage(url: URL(string: "https://example.com/new")!, title: "New", icon: nil, space: UUID(), parent: nil, position: "b")).encoded()
        let sent = (try? JSONSerialization.jsonObject(with: SyncBody.overlay(mine, on: server, type: SyncBody.pageType))) as? [String: Any]
        #expect(sent?["future"] as? String == "kept")
        #expect(sent?["title"] as? String == "New")
        // A field this version cleared stays cleared.
        #expect(sent?["icon"] == nil)
    }

    @Test func aSpaceRecordKnowsEveryKeyASpaceWrites() throws {
        var look = SpaceInfo(name: "All", color: .rose, defaultColor: .sky)
        look.hue = 1; look.intensity = 1; look.appearance = "dark"; look.grain = 1; look.hue2 = 1; look.intensity2 = 1; look.angle = 1
        look.glass = true; look.brightness = 1; look.brightness2 = 1; look.dayDepth = 1; look.nightDepth = 1; look.tint = 1; look.tint2 = 1
        look.translucency = 1; look.clearGlass = true; look.clearTint = true; look.texture = "paper"; look.icon = "star"
        let json = try #require(try JSONSerialization.jsonObject(with: SyncBody.space(SyncSpace(look: look, profile: UUID(), position: "a", splits: [])).encoded()) as? [String: Any])
        #expect(Set(json.keys).isSubset(of: SyncSpace.knownKeys), "\(Set(json.keys).subtracting(SyncSpace.knownKeys))")
    }

    // MARK: Order

    @Test func placesSortBetweenTheirNeighbors() {
        let a = SyncOrder.between(nil, nil)
        let b = SyncOrder.between(a, nil)
        let c = SyncOrder.between(a, b)
        let d = SyncOrder.between(nil, a)
        #expect(d < a && a < c && c < b)
        var last: String? = nil
        for _ in 0..<1000 { let next = SyncOrder.between(last, nil); #expect(last.map { $0 < next } ?? true); last = next }
        var low = "a", high = "b"
        for _ in 0..<200 { let mid = SyncOrder.between(low, high); #expect(low < mid && mid < high); high = mid }
        low = SyncOrder.between(nil, high)
        #expect(low < high)
    }

    @Test func aMoveChangesOnlyThePlaceOfWhatMoved() {
        let ids = (0..<20).map { _ in UUID() }
        let first = SyncOrder.keys(for: ids, existing: [:])
        #expect(ids.map { first[$0]! } == ids.map { first[$0]! }.sorted())
        var moved = ids
        moved.insert(moved.remove(at: 15), at: 2)
        let second = SyncOrder.keys(for: moved, existing: first)
        #expect(moved.map { second[$0]! } == moved.map { second[$0]! }.sorted())
        #expect(moved.filter { first[$0] != second[$0] } == [ids[15]])
        // A thousand pages added one after another keep short places.
        var many: [UUID] = [], keys: [UUID: String] = [:]
        for _ in 0..<1000 { many.append(UUID()); keys = SyncOrder.keys(for: many, existing: keys) }
        #expect(keys.values.allSatisfy { $0.count <= SyncOrder.longest })
        #expect(many.map { keys[$0]! } == many.map { keys[$0]! }.sorted())
        // Pages added again and again at one spot renumber only around it, never the whole list.
        let original = (0..<100).map { _ in UUID() }
        var list = original
        var places = SyncOrder.keys(for: list, existing: [:])
        let start = places
        for _ in 0..<300 { list.insert(UUID(), at: 51); places = SyncOrder.keys(for: list, existing: places) }
        #expect(list.map { places[$0]! } == list.map { places[$0]! }.sorted())
        #expect(places.values.allSatisfy { $0.count <= SyncOrder.longest })
        let far = original.prefix(20) + original.suffix(20)
        #expect(far.allSatisfy { places[$0] == start[$0] }, "\(far.filter { places[$0] != start[$0] }.count) far from the spot renumbered")
    }

    // MARK: The first sync

    @Test func aSecondMacsFirstSpaceIsMatchedByNameNotCopied() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("news"), Sample.page("mail")])]))
        a.sync()
        #expect(cloud.records.count > 0)
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal")]))
        b.sync()
        #expect(b.library.spaceNames == ["Personal"])
        #expect(b.library.urls(in: "Personal") == ["news", "mail"])
        // B's space keeps its own ID here: open tabs still find it.
        let bID = b.library.contents.spaces[0].id
        #expect(bID != a.library.contents.spaces[0].id)
        a.sync()
        #expect(a.library.spaceNames == ["Personal"])
    }

    /// Pages side by side here stay so when sync is turned on, in a space and among favorites that iCloud also has,
    /// unless iCloud has one of them beside another page.
    @Test func turningSyncOnKeepsPagesSideBySide() throws {
        let cloud = FakeCloud()
        let theirs = ["x", "y", "z"].map { Sample.page($0) }
        var there = Sample.library([Sample.space("Personal", theirs)], favorites: [Sample.page("mail"), Sample.page("news")])
        there.contents.spaces[0].pinnedSplits = [PinnedSplit(left: theirs[1].id, right: theirs[2].id)]
        let a = FakeMac(cloud, there)
        a.sync()
        let mine = ["x", "y", "one", "two"].map { Sample.page($0) }, favorites = [Sample.page("mail"), Sample.page("news")]
        var here = Sample.library([Sample.space("Personal", mine)], favorites: favorites)
        here.contents.spaces[0].pinnedSplits = [PinnedSplit(left: mine[0].id, right: mine[1].id), PinnedSplit(left: mine[2].id, right: mine[3].id)]
        here.contents.favoriteSplits = [PinnedSplit(left: favorites[0].id, right: favorites[1].id)]
        let b = FakeMac(cloud, here, clock: a.clock)
        b.sync(); a.sync(); b.sync()
        for mac in [a, b] {
            let space = try #require(mac.library.space(named: "Personal"))
            func titles(_ splits: [PinnedSplit], _ pages: [Bookmark]) -> Set<[String]> {
                Set(splits.map { $0.ids.compactMap { id in pages.first { $0.id == id }?.title } })
            }
            #expect(titles(space.pinnedSplits ?? [], space.bookmarks) == [["y", "z"], ["one", "two"]])
            #expect(titles(mac.library.contents.favoriteSplits, mac.library.contents.favorites) == [["mail", "news"]])
            #expect(space.bookmarks.count == 5)
        }
    }

    @Test func theFirstSyncMergesDuplicatesByNameAndAddress() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Work", [Sample.page("docs", "Docs A"), Sample.page("only-a")]), Sample.space("Home", [Sample.page("cook")])]))
        a.sync()
        let b = FakeMac(cloud, Sample.library([Sample.space("work ", [Sample.page("docs", "Docs B"), Sample.page("only-b")]), Sample.space("Play", [Sample.page("game")])]))
        b.sync()
        a.sync()
        b.sync()
        for mac in [a, b] {
            #expect(Set(mac.library.spaceNames) == ["Work", "Home", "Play"], "\(mac.library.spaceNames)")
            let work = mac.library.contents.spaces.first { $0.name.lowercased().hasPrefix("work") }
            #expect(work?.bookmarks.map(\.url.lastPathComponent).sorted() == ["docs", "only-a", "only-b"])
            // The page both had is one page, as iCloud had it.
            #expect(work?.bookmarks.first { $0.url.lastPathComponent == "docs" }?.title == "Docs A")
        }
        #expect(a.library.spaceNames == b.library.spaceNames)
        #expect(a.library.urls(in: "Work") == b.library.urls(in: "Work"))
    }

    @Test func pinsThatDifferOnlyAfterTheHashStayTwo() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("app#inbox")])], favorites: [Sample.page("mail#one")]))
        a.sync()
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("app#sent"), Sample.page("app#inbox")])], favorites: [Sample.page("mail#two")]))
        b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.space(named: "Personal")?.bookmarks.map { $0.url.fragment ?? "" }.sorted() == ["inbox", "sent"])
            #expect(mac.library.contents.favorites.map { $0.url.fragment ?? "" }.sorted() == ["one", "two"])
        }
    }

    @Test func twoMacsTurningSyncOnAtOnceMakeNoCopies() {
        // Whichever Mac's IDs sort first.
        for _ in 0..<12 { twoFirstSyncsAtOnce() }
    }

    private func twoFirstSyncsAtOnce() {
        let cloud = FakeCloud()
        var one = ProfileDirectory(), two = ProfileDirectory()
        _ = one.add(name: "Work")
        _ = two.add(name: "Work")
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])], favorites: [Sample.page("mail")], directory: one))
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("y"), Sample.page("z")])], favorites: [Sample.page("mail")], directory: two))
        // Both read an empty iCloud before either sends.
        a.fetch(); b.fetch()
        a.send(); b.send()
        for _ in 0..<3 { a.sync(); b.sync() }
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.spaceNames == ["Personal"], "\(n)")
            #expect(mac.library.urls(in: "Personal").sorted() == ["x", "y", "z"])
            #expect(mac.library.contents.favorites.count == 1)
            #expect(mac.library.contents.directory.all.filter { $0.name == "Work" }.count == 1, "\(n)")
        }
        #expect(cloud.records.keys.filter { $0.hasPrefix("space.") }.count == 1)
        #expect(cloud.records.keys.filter { $0.hasPrefix("page.") }.count == 3)
        #expect(cloud.records.keys.filter { $0.hasPrefix("profile.") }.count == 2)
        let sent = a.sent + b.sent
        a.sync(); b.sync()
        #expect(a.sent + b.sent == sent)
    }

    @Test func theFirstSyncNeverRemovesWhatIsOnlyHere() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        a.sync()
        let folder = BookmarkFolder(name: "Mine")
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("b1"), Sample.page("b2")], folders: [folder]), Sample.space("Extra")],
                                             favorites: [Sample.page("fav")]))
        b.sync()
        #expect(b.library.urls(in: "Personal").sorted() == ["a", "b1", "b2"])
        #expect(b.library.space(named: "Personal")?.folders?.map(\.name) == ["Mine"])
        #expect(b.library.spaceNames.contains("Extra"))
        #expect(b.library.contents.favorites.map(\.url.lastPathComponent) == ["fav"])
        a.sync()
        #expect(a.library.urls(in: "Personal").sorted() == ["a", "b1", "b2"])
        #expect(a.library.contents.favorites.map(\.url.lastPathComponent) == ["fav"])
    }

    @Test func turningSyncOffRenamingAndOnAgainAddsNoCopy() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        // B's space matched A's by name; sync turns off on B, the space is renamed, and sync turns on again.
        let off = try saved(ICloudSync.stateTurningOff(b.session.state))
        #expect(off.account == nil && off.engine == nil && off.zoneToken == nil)
        var library = b.library
        library.editSpace("Personal") { $0.name = "Home" }
        let again = FakeMac(cloud, library, clock: b.clock + 10, state: ICloudSync.stateTurningOn(saved: off))
        again.session.checkAfterLaunch()
        again.sync(); a.sync()
        #expect(again.library.spaceNames == ["Home"] && again.library.urls(in: "Personal").isEmpty && again.library.urls(in: "Home") == ["a"])
        #expect(a.library.spaceNames == ["Home"])
        #expect(cloud.records.keys.filter { $0.hasPrefix("space.") }.count == 1)
    }

    @Test func turningSyncOnAgainKeepsWhatChangedOnEachSideWhileOff() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b"), Sample.page("c"), Sample.page("d")])]))
        let off = try saved(ICloudSync.stateTurningOff(b.session.state))
        // While B is off: B retitles a and removes c; A retitles b, removes d and pins e.
        var library = b.library
        library.editSpace("Personal") { s in
            s.bookmarks[0].title = "retitled while off"
            s.bookmarks.removeAll { $0.url.lastPathComponent == "c" }
        }
        a.edit { $0.editSpace("Personal") { s in
            s.bookmarks[1].title = "retitled in iCloud"
            s.bookmarks.removeAll { $0.url.lastPathComponent == "d" }
            s.bookmarks.append(Sample.page("e"))
        } }
        a.sync()
        let again = FakeMac(cloud, library, clock: b.clock + 86400, state: ICloudSync.stateTurningOn(saved: off))
        again.session.checkAfterLaunch()
        again.sync(); a.sync()
        for mac in [again, a] {
            #expect(mac.library.titles(in: "Personal") == ["retitled while off", "retitled in iCloud", "e"], "\(mac.library.titles(in: "Personal"))")
        }
    }

    @Test func turningSyncOnAgainAfterRemoveFromICloudMergesAfresh() {
        let (_, _, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let off = ICloudSync.stateTurningOff(b.session.state, keepingLibrary: false)
        #expect(!off.merged && off.base.isEmpty && !off.aliases.isEmpty)
    }

    @Test func aResetWhileAnotherMacWasOfflineAddsNoCopies() {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        // B goes offline and renames its space; iCloud's copy is reset meanwhile and A sends its library again.
        b.online = false
        b.edit { $0.editSpace("Personal") { $0.name = "Home" } }
        cloud.reset()
        a.session.startOver()
        a.sync()
        b.online = true
        b.session.startOver()
        b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.contents.spaces.count == 1)
            #expect(mac.library.contents.spaces[0].bookmarks.map(\.url.lastPathComponent) == ["a", "b"])
        }
        #expect(cloud.records.keys.filter { $0.hasPrefix("space.") || $0.hasPrefix("page.") }.count == 3)
    }

    @Test func aPageOnlyHereStaysInItsFolderAtAFirstSync() {
        let page = Sample.page("f")
        let (_, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: [page.id])], [page]))
        // B pins a page in the folder, offline; A moves the folder to another space, and B syncs from the start.
        b.edit { $0.pin(Sample.page("mine"), inFolder: "F", of: "One") }
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        a.sync()
        b.session.startOver()
        b.sync(); a.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f", "mine"], "\(n)")
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
        }
    }

    @Test func aPageOnlyHereStaysInAFolderThatWaitsAtAFirstSync() throws {
        let deep = Sample.page("i"), folder = BookmarkFolder(name: "F")
        let inner = BookmarkFolder(name: "Inner", bookmarkIDs: [deep.id], parentID: folder.id)
        let (cloud, a, b) = twoMacs(oneAndTwo([folder, inner], [deep]))
        let one = try #require(a.library.space(named: "One")?.id)
        b.edit { $0.pin(Sample.page("mine"), inFolder: "Inner", of: "One") }
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        a.sync()
        try leaveBehind(SyncName.folder(inner.id), in: one, cloud)
        try leaveBehind(SyncName.page(deep.id), in: one, cloud)
        b.session.startOver()
        b.sync()
        #expect(b.library.titles(inFolder: "Inner", of: "Two") == ["mine"])
        b.syncLater(); a.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "Inner", of: "Two") == ["i", "mine"], "\(n)")
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
        }
    }

    @Test func aLibraryThatCouldntBeReadIsFilledFromICloudNotEmptiedInto() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a")]), Sample.space("Work", [Sample.page("b")])], favorites: [Sample.page("fav")]))
        a.sync()
        let records = cloud.records.count
        // Zigzag starts again with a new library (the file couldn't be read): what sync kept is put aside, and it merges again.
        let state = ICloudSync.stateAtLaunch(saved: a.session.state, libraryWasRead: false)
        #expect(!state.merged && state.base.isEmpty && state.engine == nil && state.account == a.session.state.account)
        let again = FakeMac(cloud, Sample.library([Sample.space("Personal")]), clock: a.clock, state: state)
        again.sync()
        #expect(cloud.records.count == records)
        #expect(again.library.spaceNames == ["Personal", "Work"])
        #expect(again.library.urls(in: "Work") == ["b"])
        #expect(again.library.contents.favorites.map(\.url.lastPathComponent) == ["fav"])
        // Read as usual, it carries on.
        #expect(ICloudSync.stateAtLaunch(saved: a.session.state, libraryWasRead: true).merged)
    }

    @Test func aFirstSyncCutShortReadsICloudAgainFromTheStart() {
        var state = SyncState()
        state.engine = Data("token".utf8)
        state.account = "_abc"
        let next = ICloudSync.stateAtLaunch(saved: state, libraryWasRead: true)
        #expect(next.engine == nil && next.account == "_abc")
        state.merged = true
        #expect(ICloudSync.stateAtLaunch(saved: state, libraryWasRead: true).engine == state.engine)
    }

    @Test func turningSyncOnAgainAddsNothingTwice() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        a.sync()
        let count = cloud.records.count
        // Off and on again (or iCloud's copy reset): merged once more, as on a first sync.
        a.session.startOver()
        a.sync()
        #expect(cloud.records.count == count)
        #expect(a.library.urls(in: "Personal") == ["a", "b"])
    }

    // MARK: Two Macs at once

    private func twoMacs(_ library: SyncLibrary) -> (FakeCloud, FakeMac, FakeMac) {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, library)
        a.sync()
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal")]), clock: a.clock)
        b.sync()
        a.sync()
        return (cloud, a, b)
    }

    @Test func editsToDifferentThingsBothArrive() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        a.edit { $0.editSpace("Personal") { $0.name = "Mine" } }
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("c")) } }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.spaceNames == ["Mine"])
            #expect(mac.library.urls(in: "Mine") == ["a", "b", "c"])
        }
    }

    @Test func theLastEditToOnePageWins() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "From A" } }
        b.clock = a.clock + 10
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "From B" } }
        // A sends first; B's save meets A's newer tag, and B's later edit wins.
        a.sync(); b.sync(); a.sync()
        #expect(a.library.titles(in: "Personal") == ["From B"])
        #expect(b.library.titles(in: "Personal") == ["From B"])
        // An older edit loses, whoever sends last.
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "Older" } }
        a.clock = b.clock + 10
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "Newer" } }
        b.sync(); a.sync(); b.sync()
        #expect(a.library.titles(in: "Personal") == ["Newer"])
        #expect(b.library.titles(in: "Personal") == ["Newer"])
    }

    @Test func aMacWhoseClockRunsAheadDoesntWinALaterEdit() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        // B's clock runs an hour fast. B renames the page, then A renames it a minute later.
        b.skew = 3600
        b.clock = a.clock + 3600
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "From B" } }
        b.sync()
        a.clock = b.clock - 3600 + 60
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "From A, later" } }
        a.sync(); b.sync(); a.sync()
        #expect(a.library.titles(in: "Personal") == ["From A, later"])
        #expect(b.library.titles(in: "Personal") == ["From A, later"])
        // B edits offline; A edits a minute later and sends first. B's own clock doesn't make its earlier edit win.
        b.online = false
        b.clock += 120
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "B, offline" } }
        a.clock = b.clock - 3600 + 60
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "A, a minute after" } }
        a.sync()
        b.online = true
        b.sync(); a.sync()
        #expect(a.library.titles(in: "Personal") == ["A, a minute after"])
        #expect(b.library.titles(in: "Personal") == ["A, a minute after"])
        // A later edit on B still wins.
        b.clock = a.clock + 3600 + 60
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "B, later still" } }
        b.sync(); a.sync()
        #expect(a.library.titles(in: "Personal") == ["B, later still"])
        // Preferences the same way, key by key.
        b.clock += 60
        b.edit { $0.settings["ReaderSize"] = .int(14) }
        b.sync()
        a.clock = b.clock - 3600 + 60
        a.edit { $0.settings["ReaderSize"] = .int(22) }
        a.sync(); b.sync(); a.sync()
        #expect(a.library.settings["ReaderSize"] == .int(22))
        #expect(b.library.settings["ReaderSize"] == .int(22))
    }

    @Test func aStallAfterASaveIsntTakenForAFastClock() throws {
        let (cloud, a, _) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        // A's send goes up, then the Mac sleeps 8 hours before it hears back.
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "before the lid closed" } }
        let sentAt = a.clock
        let page = try #require(pageName(a, "a"))
        guard let upload = a.session.upload(page), case .saved(let record) = cloud.save(upload, at: sentAt) else { Issue.record("not saved"); return }
        a.clock += 8 * 3600
        a.session.saved([record], sentAt: sentAt)
        #expect(a.session.state.clockAhead == nil)
        // Its next edit is dated as it was made.
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "after waking" } }
        #expect(a.session.state.base[page]?.modified == a.clock)
        // A clock that really runs an hour ahead is still found, from when the send started.
        a.clock += 60
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "an hour ahead" } }
        let ahead = a.clock
        guard let again = a.session.upload(page), case .saved(let fast) = cloud.save(again, at: ahead - 3600) else { Issue.record("not saved"); return }
        a.session.saved([fast], sentAt: ahead)
        #expect(a.session.state.clockAhead.map { abs($0 - 3600) < 1 } == true)
        // One that would be months ahead is no guide, and a correction never dates an edit before iCloud's last save.
        a.session.updateState { $0.clockAhead = 90 * 86400 }
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "months ahead" } }
        #expect(a.session.state.base[page]?.modified == a.clock)
        a.session.updateState { $0.clockAhead = 10 * 3600 }
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "corrected too far" } }
        #expect(a.session.state.base[page]?.modified == fast.serverModified)
    }

    @Test func aMoveAndAnInsertAtOnceBothKeepTheirPlaces() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", ["1", "2", "3", "4", "5"].map { Sample.page($0) })]))
        // A drags 5 to the top; B pins a new page between 2 and 3.
        a.edit { $0.editSpace("Personal") { $0.bookmarks.insert($0.bookmarks.removeLast(), at: 0) } }
        b.edit { $0.editSpace("Personal") { $0.bookmarks.insert(Sample.page("new"), at: 2) } }
        a.sync(); b.sync(); a.sync()
        #expect(a.library.urls(in: "Personal") == ["5", "1", "2", "new", "3", "4"])
        #expect(b.library.urls(in: "Personal") == a.library.urls(in: "Personal"))
    }

    @Test func editsMadeOfflineArriveWhenBackOnline() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        b.online = false
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("offline 1")) } }
        b.edit { $0.editSpace("Personal") { $0.icon = "airplane" } }
        b.edit { $0.contents.spaces.append(Sample.space("Trip", [Sample.page("hotel")])) }
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("online")) } }
        a.sync()
        b.sync()
        #expect(a.library.urls(in: "Personal") == ["a", "online"])
        b.online = true
        b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.urls(in: "Personal").sorted() == ["a", "offline 1", "online"])
            #expect(mac.library.space(named: "Personal")?.icon == "airplane")
            #expect(mac.library.urls(in: "Trip") == ["hotel"])
        }
    }

    @Test func aPageAddedToAFolderRemovedElsewhereMovesToTheTopOfItsSpace() {
        let folder = BookmarkFolder(name: "Docs", bookmarkIDs: [])
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")], folders: [folder])]))
        let folderHere = b.library.space(named: "Personal")?.folders?.first?.id
        #expect(folderHere != nil)
        // A removes the folder; B files a new page into it.
        a.edit { $0.editSpace("Personal") { $0.folders = [] } }
        b.edit { lib in
            lib.editSpace("Personal") { space in
                let page = Sample.page("filed")
                space.bookmarks.append(page)
                space.folders?[0].bookmarkIDs = [page.id]
            }
        }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.urls(in: "Personal").contains("filed"), "\(mac.library.urls(in: "Personal"))")
            #expect(mac.library.space(named: "Personal")?.folders?.isEmpty ?? true)
        }
    }

    /// Removed while sync was off: turned on, it reads all of iCloud again, and the page doesn't come back.
    @Test func aPageRemovedWhileSyncWasOffStaysRemoved() {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])]))
        a.session.server = nil
        a.edit { $0.editSpace("Personal") { $0.bookmarks.removeAll { $0.title == "x" } } }
        a.session.updateState { $0.zoneToken = nil }
        a.session.server = a
        a.fetch()
        #expect(a.library.urls(in: "Personal") == ["y"], "it never shows again here")
        a.session.requeue()
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] { #expect(mac.library.urls(in: "Personal") == ["y"]) }
        #expect(cloud.records.keys.filter { $0.hasPrefix("page.") }.count == 1)
    }

    /// Removed on a Mac that's offline and edited on another: the later one counts, on both, whichever syncs first.
    @Test(arguments: [true, false]) func aRemovalMadeOfflineMeetsAnEdit(editLater: Bool) {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])]))
        a.online = false
        if editLater { b.clock = a.clock + 60 } else { a.clock = b.clock + 60 }
        a.edit { $0.editSpace("Personal") { $0.bookmarks.removeAll { $0.title == "x" } } }
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "renamed" } }
        b.sync()
        a.online = true
        a.clock = max(a.clock, b.clock)
        a.fetch()
        #expect(a.library.urls(in: "Personal") == (editLater ? ["x", "y"] : ["y"]))
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.contents.spaces[0].bookmarks.map(\.title) == (editLater ? ["renamed", "y"] : ["y"]))
        }
    }

    @Test func aPageEditedHereComesBackWhenRemovedElsewhere() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        a.edit { $0.editSpace("Personal") { $0.bookmarks.removeAll { $0.url.lastPathComponent == "b" } } }
        b.edit { $0.editSpace("Personal") { if let i = $0.bookmarks.firstIndex(where: { $0.url.lastPathComponent == "b" }) { $0.bookmarks[i].title = "Renamed" } } }
        a.sync(); b.sync(); a.sync()
        #expect(a.library.titles(in: "Personal") == ["a", "Renamed"])
        #expect(b.library.titles(in: "Personal") == ["a", "Renamed"])
    }

    @Test func removalsReachTheOtherMac() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")]), Sample.space("Old", [Sample.page("x")])],
                                                favorites: [Sample.page("fav")]))
        a.edit { lib in
            lib.editSpace("Personal") { $0.bookmarks.removeFirst() }
            lib.contents.spaces.removeAll { $0.name == "Old" }
            lib.contents.favorites = []
        }
        a.sync(); b.sync()
        #expect(b.library.urls(in: "Personal") == ["b"])
        #expect(b.library.spaceNames == ["Personal"])
        #expect(b.library.contents.favorites.isEmpty)
    }

    @Test func aSpaceRemovedElsewhereKeepsAPageJustPinnedInIt() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")]), Sample.space("Old")]))
        a.edit { $0.contents.spaces.removeAll { $0.name == "Old" } }
        b.edit { $0.editSpace("Old") { $0.bookmarks.append(Sample.page("rescued")) } }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.spaceNames == ["Personal"])
            #expect(mac.library.urls(in: "Personal").sorted() == ["a", "rescued"])
        }
    }

    @Test func aPinSentBeforeItsRemovedFolderOrSpaceIsReadStaysInSight() {
        let folder = BookmarkFolder(name: "Docs", bookmarkIDs: [])
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")], folders: [folder]), Sample.space("Old")]))
        // A removes the folder and a space; B files a page into each and sends them before it reads either removal.
        a.edit { lib in
            lib.editSpace("Personal") { $0.folders = [] }
            lib.contents.spaces.removeAll { $0.name == "Old" }
        }
        a.sync()
        b.edit { lib in
            lib.editSpace("Personal") { space in
                let page = Sample.page("filed")
                space.bookmarks.append(page)
                space.folders?[0].bookmarkIDs = [page.id]
            }
            lib.editSpace("Old") { $0.bookmarks.append(Sample.page("rescued")) }
        }
        b.send()
        b.sync(); a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.spaceNames == ["Personal"])
            #expect(mac.library.urls(in: "Personal").sorted() == ["a", "filed", "rescued"], "\(mac.library.urls(in: "Personal"))")
        }
    }

    @Test func aSpaceOrFolderRemovedWithItsPinsInTwoBatchesBringsNoneBack() {
        let filed = Sample.page("filed"), folder = BookmarkFolder(name: "Docs", bookmarkIDs: [filed.id])
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), filed], folders: [folder]),
                                                Sample.space("Old", [Sample.page("o1"), Sample.page("o2")])]))
        // A removes a space with its pins and a folder with its page; B reads the first batch before the rest is sent.
        a.edit { lib in
            lib.contents.spaces.removeAll { $0.name == "Old" }
            lib.editSpace("Personal") { space in
                space.folders = []
                space.bookmarks.removeAll { $0.id == filed.id }
            }
        }
        a.send(first: 3)
        // B reads it a little later: what's on its way out waits for its removal, never shown and sent from elsewhere.
        b.clock = a.clock + 5
        b.sync()
        #expect(b.library.urls(in: "Personal") == ["a"], "\(b.library.urls(in: "Personal"))")
        a.clock = b.clock + 5
        a.sync()
        b.sync(); a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.spaceNames == ["Personal"])
            #expect(mac.library.urls(in: "Personal") == ["a"], "\(mac.library.urls(in: "Personal"))")
        }
    }

    @Test func foldersNestingIconsAndFoldStateSync() {
        let inner = Sample.page("inner"), deep = Sample.page("deep")
        let outer = BookmarkFolder(name: "Outer", bookmarkIDs: [inner.id], icon: "📚")
        let sub = BookmarkFolder(name: "Sub", bookmarkIDs: [deep.id], parentID: outer.id)
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("top"), inner, deep], folders: [outer, sub])]))
        let folders = b.library.space(named: "Personal")?.folders ?? []
        #expect(folders.map(\.name).sorted() == ["Outer", "Sub"])
        let outerHere = folders.first { $0.name == "Outer" }
        #expect(outerHere?.icon == "📚")
        #expect(folders.first { $0.name == "Sub" }?.parentID == outerHere?.id)
        #expect(b.library.urls(in: "Personal") == ["top", "inner", "deep"])
        a.edit { $0.editSpace("Personal") { space in if let i = space.folders?.firstIndex(where: { $0.name == "Outer" }) { space.folders?[i].isOpen = false } } }
        a.sync(); b.sync()
        #expect(b.library.space(named: "Personal")?.folders?.first { $0.name == "Outer" }?.isOpen == false)
    }

    @Test func aPinnedSplitStaysASplit() {
        let left = Sample.page("left"), right = Sample.page("right")
        var space = Sample.space("Personal", [Sample.page("a"), left, right])
        space.pinnedSplits = [PinnedSplit(left: left.id, right: right.id)]
        let (_, _, b) = twoMacs(Sample.library([space]))
        let here = b.library.space(named: "Personal")
        let ids = here?.bookmarks.map(\.id) ?? []
        #expect(here?.pinnedSplits?.first?.ids == ids.suffix(2).map { $0 })
        #expect(b.library.urls(in: "Personal") == ["a", "left", "right"])
    }

    @Test func aPinsTileOrRowChoiceSyncs() {
        var tile = Sample.page("tile"), row = Sample.page("row")
        tile.tile = true
        row.tile = false
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), tile, row])]))
        #expect(b.library.space(named: "Personal")?.bookmarks.map(\.tile) == [nil, true, false])
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].tile = true } }
        a.sync(); b.sync()
        #expect(b.library.space(named: "Personal")?.bookmarks.map(\.tile) == [true, true, false])
        // A pin never set sends no field, so older records stay as they were.
        let plain = SyncBody.page(SyncPage(url: URL(string: "https://example.com/a")!, title: "A", icon: nil, space: UUID(), parent: nil, position: "a")).encoded()
        #expect(!String(decoding: plain, as: UTF8.self).contains("tile"))
    }

    @Test func aLiveFolderSyncsItsSourceNotItsPages() {
        let fetched = Sample.page("story")
        var folder = BookmarkFolder(name: "News", bookmarkIDs: [fetched.id])
        folder.live = LiveFolder(source: .feed(URL(string: "https://example.com/feed")!), limit: 10, namedByFeed: false,
                                 items: [LiveItem(key: "1", url: fetched.url, title: fetched.title, bookmarkID: fetched.id)])
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), fetched], folders: [folder])]))
        #expect(!cloud.records.keys.contains(SyncName.page(fetched.id)))
        let there = b.library.space(named: "Personal")?.folders?.first
        #expect(there?.live?.source.address?.absoluteString == "https://example.com/feed")
        #expect(there?.live?.limit == 10)
        #expect(there?.live?.items.isEmpty == true)
        #expect(b.library.urls(in: "Personal") == ["a"])
        // A changes its count; A's own fetched pages stay.
        a.edit { $0.editSpace("Personal") { $0.folders?[0].live?.limit = 25 } }
        a.sync(); b.sync()
        #expect(b.library.space(named: "Personal")?.folders?.first?.live?.limit == 25)
        #expect(a.library.urls(in: "Personal") == ["a", "story"])
    }

    @Test func profilesAndTheirFavoritesSync() {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        let office = Sample.space("Office", [Sample.page("jira")])
        directory.assign(space: office.id, to: work.id)
        let mail = Sample.page("mail"), chat = Sample.page("chat")
        directory.assign(favorite: chat.id, to: work.id)
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal"), office], favorites: [mail, chat], directory: directory))
        let dir = b.library.contents.directory
        #expect(dir.all.map(\.displayName) == ["Default", "Work"])
        let officeHere = b.library.space(named: "Office")
        #expect(officeHere.map { dir.profileID(ofSpace: $0.id) } == work.id)
        #expect(b.library.contents.favorites.filter { dir.profileID(ofFavorite: $0.id) == work.id }.map(\.url.lastPathComponent) == ["chat"])
    }

    @Test func aProfileRemovedOnAnotherMacStaysHereWithItsSpaces() {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        let office = Sample.space("Office", [Sample.page("jira")])
        directory.assign(space: office.id, to: work.id)
        let chat = Sample.page("chat")
        directory.assign(favorite: chat.id, to: work.id)
        let offSites = "\(ProfileKey.extensionsOffSites.rawValue).\(work.id.uuidString)"
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal"), office], favorites: [chat], directory: directory,
                                                   settings: [offSites: .array([.string("example.com")])]))
        #expect(b.library.settings[offSites] == .array([.string("example.com")]))
        // Removed on A as Profiles removes one: its spaces go to the first profile, its favorites and its own settings go.
        a.edit { lib in
            var d = lib.contents.directory
            d.remove(work.id)
            lib.contents.directory = d
            lib.contents.favorites.removeAll { $0.id == chat.id }
            lib.settings[offSites] = nil
        }
        a.sync(); b.sync(); a.sync(); b.sync()
        // B keeps the profile, its space on it, its favorite and its settings.
        let dir = b.library.contents.directory
        #expect(dir.profile(work.id) != nil)
        #expect(b.library.space(named: "Office").map { dir.profileID(ofSpace: $0.id) } == work.id)
        #expect(b.library.contents.favorites.map(\.id) == [chat.id])
        #expect(dir.profileID(ofFavorite: chat.id) == work.id)
        #expect(b.library.settings[offSites] == .array([.string("example.com")]))
        // The space still syncs; the profile isn't sent back to A, and nothing goes back and forth.
        #expect(b.library.titles(in: "Office") == ["jira"])
        #expect(a.library.contents.directory.profile(work.id) == nil)
        #expect(cloud.records[SyncName.profile(work.id)] == nil)
        #expect(cloud.records[SyncName.space(office.id)] != nil)
        let sentA = a.sent, sentB = b.sent
        a.sync(); b.sync(); b.session.localChanged(); b.sync(); a.sync()
        #expect(a.sent == sentA && b.sent == sentB)
        a.edit { $0.editSpace("Office") { $0.bookmarks.append(Sample.page("wiki")) } }
        a.sync(); b.sync()
        #expect(b.library.titles(in: "Office") == ["jira", "wiki"])
        #expect(b.library.space(named: "Office").map { b.library.contents.directory.profileID(ofSpace: $0.id) } == work.id)
    }

    @Test func aProfilesFavoritesRemovedBeforeItStayWithItHere() throws {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        let chat = Sample.page("chat")
        directory.assign(favorite: chat.id, to: work.id)
        let offSites = "\(ProfileKey.extensionsOffSites.rawValue).\(work.id.uuidString)"
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal")], favorites: [chat], directory: directory,
                                                   settings: [offSites: .array([.string("example.com")])]))
        a.edit { lib in
            var d = lib.contents.directory
            d.remove(work.id)
            lib.contents.directory = d
            lib.contents.favorites.removeAll { $0.id == chat.id }
            lib.settings[offSites] = nil
        }
        a.sync()
        // B reads the favorite's removal and the settings first, and the profile's removal in a later fetch.
        let all = cloud.changes(since: 0)
        let profile = SyncName.profile(work.id)
        b.session.fetched(all.records, deleted: all.deleted.filter { $0 != profile })
        b.session.fetchFinished()
        #expect(b.library.contents.favorites.isEmpty)
        b.session.fetched([], deleted: [profile])
        b.session.fetchFinished()
        let dir = b.library.contents.directory
        #expect(dir.profile(work.id) != nil)
        #expect(b.library.contents.favorites.map(\.id) == [chat.id])
        #expect(dir.profileID(ofFavorite: chat.id) == work.id)
        #expect(b.library.settings[offSites] == .array([.string("example.com")]))
        let sent = b.sent
        b.sync(); a.sync()
        #expect(b.sent == sent && cloud.records[SyncName.favorite(chat.id)] == nil)
    }

    @Test func aSecondMacsProfileOfTheSameNameIsTheSameProfile() {
        var one = ProfileDirectory()
        let workA = one.add(name: "Work")
        var two = ProfileDirectory()
        let workB = two.add(name: "Work")
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal")], directory: one))
        a.sync()
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal")], directory: two))
        b.sync()
        // B's profile keeps its ID (its website data is under it) and is iCloud's Work.
        #expect(b.library.contents.directory.all.map(\.id) == [Profile.defaultID, workB.id])
        #expect(cloud.records.keys.filter { $0.hasPrefix("profile.") }.sorted() == [SyncName.profile(Profile.defaultID), SyncName.profile(workA.id)].sorted())
    }

    @Test func aProfilesOrderAndIconSync() throws {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work", icon: "briefcase.fill")
        let play = directory.add(name: "Play")
        directory.update(Profile.defaultID, name: nil, color: nil, icon: "🏠")
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal")], directory: directory))
        var dir = b.library.contents.directory
        #expect(dir.all.map(\.id) == [Profile.defaultID, work.id, play.id])
        #expect(dir.all.map(\.icon) == ["🏠", "briefcase.fill", nil])
        // Moved and given an icon on A; Work's taken away.
        a.edit { lib in
            var d = lib.contents.directory
            d.move(play.id, to: 0)
            d.update(play.id, name: "Play", color: nil, icon: "gamecontroller.fill")
            d.update(work.id, name: "Work", color: nil, icon: nil)
            lib.contents.directory = d
        }
        a.sync(); b.sync()
        dir = b.library.contents.directory
        #expect(dir.all.map(\.id) == [Profile.defaultID, play.id, work.id])
        #expect(dir.all.map(\.icon) == ["🏠", "gamecontroller.fill", nil])
        // A record from before profiles had icons reads with none.
        let old = try JSONDecoder().decode(SyncProfile.self, from: Data(#"{"name":"Home","color":"sage","position":"a"}"#.utf8))
        #expect(old.icon == nil && old.name == "Home" && old.color == .sage)
    }

    // MARK: Preferences

    @Test func siteRulesAndSplitsEditedOnTwoMacsKeepBoth() throws {
        let one = Sample.page("one"), two = Sample.page("two"), three = Sample.page("three")
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [one, two, three])]))
        let space = try #require(a.library.contents.spaces.first?.id)
        let old = SiteRoutes.Route(site: "old.com", spaceID: space)
        a.edit { $0.contents.siteRoutes = [old] }
        a.sync(); b.sync()
        // At once: A adds a rule and renames the space, B adds another rule, removes the old one and pins a split.
        a.edit { $0.contents.siteRoutes.append(SiteRoutes.Route(site: "a.com", spaceID: space)); $0.editSpace("Personal") { $0.name = "Home" } }
        b.edit { lib in
            lib.contents.siteRoutes = [SiteRoutes.Route(site: "b.com", spaceID: lib.contents.spaces[0].id)]
            lib.editSpace("Personal") { s in
                let ids = s.bookmarks.map(\.id)
                s.pinnedSplits = [PinnedSplit(left: ids[1], right: ids[2])]
            }
        }
        b.sync(); a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(Set(mac.library.contents.siteRoutes.map(\.site)) == ["a.com", "b.com"], "\(mac.library.contents.siteRoutes.map(\.site))")
            #expect(mac.library.spaceNames == ["Home"])
            #expect(mac.library.contents.spaces[0].pinnedSplits?.count == 1)
        }
    }

    @Test func preferencesMeetKeyByKey() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal")], settings: ["ReaderSize": .int(16)]))
        #expect(b.library.settings["ReaderSize"] == .int(16))
        a.edit { $0.settings["ReaderSize"] = .int(20) }
        b.edit { $0.settings["DarkPages"] = .string("on"); $0.searchEngine = .duckDuckGo }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.settings["ReaderSize"] == .int(20))
            #expect(mac.library.settings["DarkPages"] == .string("on"))
            #expect(mac.library.searchEngine == .duckDuckGo)
        }
        // Set back to its default on one Mac, it's unset on the other.
        a.edit { $0.settings["DarkPages"] = nil }
        a.sync(); b.sync()
        #expect(b.library.settings["DarkPages"] == nil)
    }

    @Test func onlyPreferencesTravelNeverWhatIsAboutThisMac() {
        let suite = "SyncTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removeScratchSuite(suite) }
        for (key, value) in ["ReaderSize": 18, "DownloadFolder": "/Users/me/Downloads", "BetaUpdates": true, "SUAutomaticallyUpdate": false,
                             "MiniWindowSize": "{300, 200}", "SidebarWidth": 260, "LaunchCount": 9, "DebugNoAutoplay": true, "MCPPort": 8000,
                             "AllowsAIApps": true, "TrustedCertificates": ["a": "b"], "SyncWithICloud": true, "AppleLanguages": ["de"]] as [String: Any] {
            defaults.set(value, forKey: key)
        }
        defaults.set(["example.com": "🙂", "other.com": "image:abc.png"], forKey: "SiteIcons")
        let read = SyncPreferences.read(from: defaults, profiles: [Profile.defaultID])
        #expect(read.keys.sorted() == ["ReaderSize", "SiteIcons"])
        #expect(read["SiteIcons"] == .dictionary(["example.com": .string("🙂")]))
        #expect(SyncPreferences.keys.isDisjoint(with: ["DownloadFolder", "BetaUpdates", "SUAutomaticallyUpdate", "SidebarWidth", "SidebarSize",
                                                       "CommandBarPosition", "MiniWindowSize", "MiniPlayerPlace", "SyncWithICloud", "MCPPort"]))
        // A profile's own choice travels under its profile.
        let work = UUID()
        #expect(SyncPreferences.owner("ExtensionsOffSites.\(work.uuidString)") == (true, work))
        #expect(SyncPreferences.owner("PasswordsManager").carried == false)
    }

    @Test func aSyncedPreferenceTakesEffectAsAChangeHereDoes() throws {
        // Every carried preference is either read where it's used or has its setter's effect done on a synced write.
        let carried = SyncPreferences.keys.union(SyncPreferences.profileKeys.map(\.rawValue))
        let listed = SyncedPreferenceEffects.readWhenUsed.union(SyncedPreferenceEffects.keysWithEffects)
        #expect(listed == carried, "\(carried.symmetricDifference(listed).sorted())")
        #expect(SyncedPreferenceEffects.readWhenUsed.isDisjoint(with: SyncedPreferenceEffects.keysWithEffects))
        // Through the write sync uses, as another Mac's change arrives.
        let keys = ["SiteBoosts", "borderlessPage", "DarkPagesOnSites", "FullScreenFills", "TranslateNeverSites", "DevelopmentSites", "BlockAdsAndTrackers"]
        let saved = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        defer { for (key, value) in saved { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } } }
        var seen: [String: Int] = [:]
        let tokens = [SiteCompatibility.changed.observe { seen["compatibility", default: 0] += 1 },
                      ContentBlocker.changed.observe { seen["blocker", default: 0] += 1 },
                      DarkPages.changed.observe { seen["dark", default: 0] += 1 },
                      PageFullScreen.changed.observe { seen["full screen", default: 0] += 1 },
                      PageTranslator.choicesChanged.observe { seen["translate", default: 0] += 1 },
                      DeveloperTools.changed.observe { seen["developer", default: 0] += 1 }]
        let observer = NotificationCenter.default.addObserver(forName: BrowserRootView.borderlessChanged, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { seen["borderless", default: 0] += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer); _ = tokens }
        let site = "sync-effects.example"
        let boosts = SettingValue.data(try JSONEncoder().encode([site: SiteBoost(compatible: true)]))
        let changes: [String: SettingValue?] = ["SiteBoosts": boosts, "borderlessPage": .bool(false), "DarkPagesOnSites": .array([.string(site)]),
                                                "FullScreenFills": .string("window"), "TranslateNeverSites": .array([.string(site)]),
                                                "DevelopmentSites": .array([.string(site)]), "BlockAdsAndTrackers": .bool(false)]
        AppSyncHost.writePreferences(changes)
        #expect(SiteCompatibility.isOn(site: site))
        for effect in ["compatibility", "blocker", "dark", "full screen", "translate", "developer", "borderless"] {
            #expect(seen[effect] == 1, "\(effect): \(seen[effect] ?? 0)")
        }
        // The same values again change nothing, and do nothing.
        AppSyncHost.writePreferences(changes)
        #expect(seen.values.allSatisfy { $0 == 1 }, "\(seen)")
    }

    @Test func picturesSetAsSiteIconsStayWhenAnotherMacChangesItsIcons() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "SiteIcons")
        defer { if let saved { defaults.set(saved, forKey: "SiteIcons") } else { defaults.removeObject(forKey: "SiteIcons") } }
        var icons: [String: String]? { defaults.dictionary(forKey: "SiteIcons") as? [String: String] }
        let picture = "image:\(UUID().uuidString).png"
        defaults.set(["photo.example": picture, "both.example": picture, "emoji.example": "🙂"], forKey: "SiteIcons")
        // Another Mac's icons arrive: its own for the same site wins, the picture it knows nothing of stays.
        let theirs = SettingValue.dictionary(["both.example": .string("⭐️"), "new.example": .string("🚀")])
        AppSyncHost.writePreferences(["SiteIcons": theirs])
        #expect(icons == ["photo.example": picture, "both.example": "⭐️", "new.example": "🚀"])
        // What's sent from here is what arrived, so nothing goes back.
        #expect(SyncPreferences.read(from: defaults, profiles: [])["SiteIcons"] == theirs)
        // Every icon reset there: the picture still stays.
        AppSyncHost.writePreferences(["SiteIcons": nil])
        #expect(icons == ["photo.example": picture])
        // With no pictures here, a reset leaves nothing set.
        defaults.set(["emoji.example": "🙂"], forKey: "SiteIcons")
        AppSyncHost.writePreferences(["SiteIcons": nil])
        #expect(defaults.object(forKey: "SiteIcons") == nil)
    }

    @Test func aWholeZoomIsntSentAgainNorUndoesAnotherMacsZoom() throws {
        let suite = "SyncTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        // As each Mac reads the zooms it saved.
        func zooms(_ levels: [String: Double]) -> SettingValue? {
            defaults.set(levels, forKey: "ZoomLevels")
            return SyncPreferences.read(from: defaults, profiles: [])["ZoomLevels"]
        }
        let one = try #require(zooms(["news.example": 2]))
        #expect(try JSONDecoder().decode(SettingValue.self, from: JSONEncoder().encode(one)) == one)
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal")]))
        a.edit { $0.settings["ZoomLevels"] = one }
        // Its own save comes back, and nothing changed since.
        a.sync(); b.sync(); a.sync()
        let sent = a.sent
        a.clock += 10
        a.session.localChanged()
        a.sync()
        #expect(a.sent == sent)
        // B's zoom arrives after more changes on A, and stays on both.
        let both = try #require(zooms(["news.example": 2, "docs.example": 1.5]))
        b.clock = a.clock
        b.edit { $0.settings["ZoomLevels"] = both }
        b.sync()
        a.clock = b.clock + 10
        a.edit { $0.settings["ReaderSize"] = .int(20) }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] { #expect(mac.library.settings["ZoomLevels"] == both) }
        // Zigzag reads a whole zoom from another Mac as its own.
        defaults.set(both.object, forKey: "ZoomLevels")
        #expect(defaults.dictionary(forKey: "ZoomLevels") as? [String: Double] == ["news.example": 2, "docs.example": 1.5])
        #expect(settledSettings(a, b))
    }

    /// A Mac's pictures alone read as an empty list, which mustn't undo an icon another Mac set.
    @Test func aMacWithOnlyPicturesSendsNoSiteIcons() {
        let icon = SettingValue.dictionary(["new.example": .string("🚀")])
        // Never set in iCloud, or set and then reset.
        for reset in [false, true] {
            let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal")], settings: reset ? ["SiteIcons": .dictionary(["old.example": .string("🙂")])] : [:]))
            if reset {
                b.edit { $0.settings["SiteIcons"] = nil }
                b.sync(); a.sync()
            }
            #expect(a.library.settings["SiteIcons"] == nil)
            b.edit { $0.settings["SiteIcons"] = icon }
            a.clock = b.clock + 10
            let sent = a.sent
            a.edit { $0.settings["SiteIcons"] = .dictionary([:]) }
            a.sync(); b.sync(); a.sync()
            #expect(a.sent == sent, "reset: \(reset)")
            #expect(a.library.settings["SiteIcons"] == icon && b.library.settings["SiteIcons"] == icon, "reset: \(reset)")
        }
    }

    @Test func permissionsPasswordFillingAndCookieClearingStayOnEachMac() {
        let work = UUID()
        for key in ["SitePermissions", "SitePermissionActions", "SiteAsksBeforeDownloads", "JavaScriptOnSites",
                    "SitePermissions.\(work.uuidString)", "SitePermissionActions.\(work.uuidString)",
                    "ClientCertificateChoices.\(work.uuidString)",
                    "PasswordsAutofill.\(work.uuidString)", "PasswordsOfferToSave.\(work.uuidString)",
                    "CookiesClearOnQuit.\(work.uuidString)", "CookiesKeptSites.\(work.uuidString)", "CookiesClearOnQuit"] {
            #expect(!SyncPreferences.owner(key).carried, "\(key)")
        }
        // Blocking scripts on a site still travels; allowing them where they're off doesn't.
        #expect(SyncPreferences.owner("JavaScriptOffSites").carried)
    }

    /// A profile's proxy is about this Mac's network (#996): it stays here, and its sign-in never leaves the Keychain.
    @Test func aProfilesProxyStaysOnEachMac() throws {
        let work = UUID()
        for key in [ProfileKey.proxy.rawValue, ProfileKey.proxy.name(in: work), ProfileKey.secureDNS.rawValue, ProfileKey.secureDNS.name(in: work)] {
            #expect(!SyncPreferences.owner(key).carried, "\(key)")
            #expect(!ZigzagBackup.settingOwner(key).carried, "\(key)")
        }
        // Not even in a backup made from settings that hold one.
        let suite = "SyncTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        defaults.set(Data(#"{"mode":"manual","kind":"http","host":"127.0.0.1","port":7890,"bypass":[]}"#.utf8), forKey: ProfileKey.proxy.name(in: work))
        defaults.set(Data(#"{"mode":"custom","custom":"https://dns.example/dns-query"}"#.utf8), forKey: ProfileKey.secureDNS.name(in: work))
        defaults.set(true, forKey: "AskBeforeQuitting")
        #expect(SyncPreferences.read(from: defaults, profiles: [Profile.defaultID, work]).keys.sorted() == ["AskBeforeQuitting"])
        #expect(Set(ZigzagBackup.settings(from: defaults, profiles: [Profile.defaultID, work]).values.keys) == ["AskBeforeQuitting"])
        // The sign-in is in the Keychain (the test vault here), never in the settings; a removed profile's goes.
        ProxySignIns.set(ProxySignIns.SignIn(username: "me", password: "secret"), for: work)
        #expect(!defaults.dictionaryRepresentation().values.contains { "\($0)".contains("secret") })
        defaults.set(Data(), forKey: ProfileKey.proxy.name(in: work))
        ProfileKey.forget(work, in: defaults)
        #expect(defaults.object(forKey: ProfileKey.proxy.name(in: work)) == nil)
        ProxySignIns.set(nil, for: work)
        #expect(ProxySignIns.signIn(for: work) == nil)
    }

    @Test func theNewestAppearanceChoicesTravel() {
        for key in [SidebarView.pinnedTilesKey, "ShortFloatingSidebar", "ShowLinkAddressOnHover"] { #expect(SyncPreferences.owner(key).carried, "\(key)") }
    }

    // MARK: Account and settling

    @Test func aFailedCheckOfWhyTheZoneIsGoneLeavesSyncOn() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        // The zone is gone, and asking the database why fails (offline): no answer, so nothing is decided.
        cloud.removeZone(reason: .deleted)
        try #require(fake.engines.last).whyFails = 1
        await sync.catchUp()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(sync.isOn && sync.hasCopy && sync.status == .offline, "\(sync.status)")
        #expect(sync.retry.isWaiting)
        #expect(fake.host.library.urls(in: "Personal") == ["a"])
        // Asked again, it gets its answer: removed, so sync turns off here.
        await sync.catchUp()
        #expect(await settled { !sync.isOn }, "\(sync.status)")
        #expect(sync.status == .removedElsewhere)
    }

    /// CloudEngine's own question: the deletion the database's changes bring while it asks is the answer, not acted on.
    @Test func whyTheZoneIsGoneIsTheDeletionTheDatabaseBrings() async throws {
        let watch = SyncZoneDeletionWatch()
        // Not asking: acted on at once.
        #expect(!watch.noted(.deleted))
        var noted: Bool?
        #expect(try await watch.ask { noted = watch.noted(.encryptedDataReset) } == .encryptedDataReset)
        #expect(noted == true && !watch.isAsking)
        // Nothing brought: removed, as a definite answer.
        #expect(try await watch.ask {} == nil)
        // The fetch failed: no answer, unless the deletion came first.
        await #expect(throws: CKError.self) { try await watch.ask { throw CKError(.networkUnavailable) } }
        #expect(try await watch.ask { _ = watch.noted(.purged); throw CKError(.networkUnavailable) } == .purged)
        #expect(!watch.isAsking && !watch.noted(.deleted))
    }

    @Test func anotherAccountIsNeverSyncedWithoutAsking() async {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, account: "_abc", library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        // Signed in to another account: sync stops and says so, and nothing goes to that account.
        fake.account = "_xyz"
        sync.accountChanged()
        #expect(await settled { sync.status == .otherAccount }, "\(sync.status)")
        fake.host.library.editSpace("Personal") { $0.bookmarks.append(Sample.page("after")) }
        await sync.catchUp()
        try? await Task.sleep(for: .milliseconds(1200))
        #expect(fake.cloud.records.isEmpty && sync.isOn && sync.status == .otherAccount)
        #expect(pages(cloud) == ["a"])
        // Only once turned off and on again, as asked, it merges with that account.
        sync.turnOff()
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        #expect(pages(fake.cloud) == ["a", "after"])
        #expect(pages(cloud) == ["a"])
        #expect(ICloudSync.mayUse(account: "_abc", saved: nil))
        #expect(ICloudSync.mayUse(account: "_abc", saved: "_abc"))
        #expect(!ICloudSync.mayUse(account: "_xyz", saved: "_abc"))
    }

    @Test func aStateFileThatCouldntBeReadStillKnowsTheAccount() {
        // State.json unreadable: read as a fresh state, with the account kept beside it.
        let state = ICloudSync.stateAtLaunch(saved: SyncState(), libraryWasRead: true, account: "_abc")
        #expect(state.account == "_abc")
        #expect(!ICloudSync.mayUse(account: "_xyz", saved: state.account))
        #expect(ICloudSync.stateAtLaunch(saved: SyncState(), libraryWasRead: false, account: "_abc").account == "_abc")
    }

    @Test func onceSettledNothingMoreIsSent() {
        let inner = Sample.page("inner")
        let folder = BookmarkFolder(name: "F", bookmarkIDs: [inner.id])
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), inner], folders: [folder, BookmarkFolder(name: "Empty")])],
                                                favorites: [Sample.page("fav")], settings: ["ReaderSize": .int(16)]))
        b.sync(); a.sync()
        let sentA = a.sent, sentB = b.sent
        a.sync(); b.sync(); a.sync(); b.sync()
        a.session.localChanged(); b.session.localChanged()
        a.sync(); b.sync()
        #expect(a.sent == sentA && b.sent == sentB)
    }

    @Test func aKindOnlyANewerZigzagKnowsIsLeftAlone() {
        let cloud = FakeCloud()
        cloud.save(SyncUpload(name: "reminder.1", type: "Reminder", payload: Data(#"{"x":1}"#.utf8), modified: Date(), systemFields: nil))
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        a.sync()
        a.edit { $0.editSpace("Personal") { $0.bookmarks = [] } }
        a.sync()
        #expect(cloud.records["reminder.1"] != nil)
    }

    // MARK: Settings

    @Test func theStatusLineSaysWhatSyncIsDoing() {
        let now = Date()
        #expect(SyncSettingsRows.describe(.off, hasCopy: false, now: now).text.isEmpty)
        #expect(SyncSettingsRows.describe(.off, hasCopy: true, now: now).action != nil)
        #expect(SyncSettingsRows.describe(.synced(now.addingTimeInterval(-10)), hasCopy: true, now: now).text
                == String(localized: "Last synced just now", comment: "Status under Sync with iCloud in Settings › General: the last sync was less than a minute ago."))
        #expect(SyncSettingsRows.describe(.synced(now.addingTimeInterval(-120)), hasCopy: true, now: now).text.contains("2"))
        // Older than a day: the date and time it last synced.
        let old = now.addingTimeInterval(-3 * 86400)
        #expect(SyncSettingsRows.describe(.synced(old), hasCopy: true, now: now).text.contains(old.formatted(Date.FormatStyle(locale: Words.locale).day())))
        let signedOut = SyncSettingsRows.describe(.notSignedIn, hasCopy: true, now: now)
        #expect(signedOut.action == String(localized: "Open System Settings", comment: "Button beside “Not signed in to iCloud” in Settings › General: opens Apple Account in System Settings."))
        #expect(!SyncSettingsRows.describe(.full, hasCopy: true, now: now).text.isEmpty)
        // Off by default, with nothing under it.
        let settings = SettingsView(pane: .general)
        #expect(!settings.syncRows.toggle.isOn)
        #expect(!settings.syncRows.statusRow.isAvailable)
    }

    private func makeLine(_ waits: Waits) -> SyncStatusLine {
        let line = SyncStatusLine()
        line.schedule = { [waits] delay, work in
            waits.delays.append(delay)
            waits.pending = work
            return { [weak waits] in waits?.pending = nil }
        }
        return line
    }

    @Test func aQuickCatchUpDoesntSaySyncing() {
        let waits = Waits()
        let line = makeLine(waits)
        var changes = 0
        let before = Date(timeIntervalSince1970: 1_800_000_000), after = before + 30
        line.update(.synced(before), lastSynced: before)
        line.onChange = { changes += 1 }
        line.update(.syncing, lastSynced: before)
        #expect(line.status == .synced(before))
        line.update(.synced(after), lastSynced: after)
        #expect(line.status == .synced(after))
        #expect(waits.pending == nil && changes == 1)
        // At launch, the last sync shows while the first catch-up runs.
        let launched = makeLine(Waits())
        launched.update(.syncing, lastSynced: before)
        #expect(launched.status == .synced(before))
    }

    @Test func aSlowCatchUpAndTheFirstSyncSaySyncing() {
        let waits = Waits()
        let line = makeLine(waits)
        let before = Date(timeIntervalSince1970: 1_800_000_000)
        line.update(.synced(before), lastSynced: before)
        line.update(.syncing, lastSynced: before)
        #expect(waits.delays == [SyncStatusLine.delay] && SyncStatusLine.delay == 1.5)
        waits.runAll()
        #expect(line.status == .syncing)
        // The first sync, or turned on again: Syncing… at once.
        let first = makeLine(Waits())
        first.update(.syncing, lastSynced: nil)
        #expect(first.status == .syncing)
    }

    @Test func lastSyncedMovesAfterAnEmptyFetch() async throws {
        let (_, a, _) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let before = try #require(a.session.state.lastSynced)
        a.clock += 300
        try await ICloudSync.catchUp(a.session, through: a)
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
        #expect(a.session.state.lastSynced == a.clock)
        #expect(ICloudSync.status(.synced(before), lastSynced: a.session.state.lastSynced) == .synced(a.clock))
        // Kept in the state, so it's there after a relaunch.
        let relaunched = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(a.session.state))
        #expect(relaunched.lastSynced == a.clock)
    }

    @Test func errorsWinOverLastSynced() {
        let waits = Waits()
        let line = makeLine(waits)
        let before = Date(timeIntervalSince1970: 1_800_000_000)
        line.update(.synced(before), lastSynced: before)
        line.update(.offline, lastSynced: before)
        #expect(line.status == .offline)
        // A quick retry keeps saying so.
        line.update(.syncing, lastSynced: before)
        #expect(line.status == .offline)
        #expect(ICloudSync.status(.offline, lastSynced: before + 60) == .offline)
        let lastSynced = SyncSettingsRows.describe(.synced(before), hasCopy: true).text
        for status: ICloudSync.Status in [.offline, .notSignedIn, .otherAccount, .full, .failed("x"), .removalsHeld([.page: 2], .synced(before))] {
            #expect(SyncSettingsRows.describe(status, hasCopy: true).text != lastSynced)
        }
    }

    @Test func anUnrelatedDefaultsChangeSendsNothing() throws {
        let (_, a, _) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let defaults = try #require(UserDefaults(suiteName: "SyncTests.unrelated"))
        defer { defaults.removeScratchSuite("SyncTests.unrelated") }
        var carried = SyncPreferences.read(from: defaults, profiles: [])
        defaults.set("{{0, 0}, {800, 600}}", forKey: "NSWindow Frame main")
        #expect(!ICloudSync.carriedPreferencesChanged(&carried, now: SyncPreferences.read(from: defaults, profiles: [])))
        a.session.localChanged()
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
        defaults.set(true, forKey: "ReduceMotion")
        #expect(ICloudSync.carriedPreferencesChanged(&carried, now: SyncPreferences.read(from: defaults, profiles: [])))
    }

    @Test func aBackupIsSavedBeforeTheFirstSync() throws {
        let url = try #require(ICloudSync.shared.backUp())
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(url.deletingLastPathComponent().lastPathComponent == "Backups")
        guard case .success(let backup) = ZigzagBackup.read(url) else { Issue.record("the backup doesn't read"); return }
        #expect(backup.spaces.map(\.id) == Library.shared.spaces.map(\.id))
        // Every preference sync carries is in it.
        #expect(SyncPreferences.keys.isSubset(of: ZigzagBackup.settingKeys), "\(SyncPreferences.keys.subtracting(ZigzagBackup.settingKeys).sorted())")
        #expect(Set(SyncPreferences.profileKeys).isSubset(of: ZigzagBackup.profileSettingKeys))
    }

    @Test func withoutABackupSyncStaysOff() {
        let sync = ICloudSync.shared
        guard !sync.isOn else { return }
        defer { if sync.isOn { sync.turnOff() } }
        sync.turnOn(backingUp: { nil })
        #expect(!sync.isOn)
        #expect(sync.status == .backupFailed)
        #expect(!SyncSettingsRows.describe(.backupFailed, hasCopy: false).text.isEmpty)
    }

    /// With TEST_RUNNER_ZIGZAG_SYNC_SHOTS set to a folder: pictures of the row in each status and of its sheets.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZIGZAG_SYNC_SHOTS"] != nil)) func picturesOfTheRowAndItsSheets() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ZIGZAG_SYNC_SHOTS"]!)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ view: NSView, _ rect: NSRect, _ name: String) {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
            view.cacheDisplay(in: rect, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        }
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            defer { window.close() }
            let settings = SettingsView(pane: .general)
            settings.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
            window.contentView?.addSubview(settings)
            let tooBig = SyncSettingsRows.everyTooBig.map { ($0.name, ICloudSync.Status.synced(Date()), true, true, $0.tooBig, Set<String>()) }
            let notYet = SyncSettingsRows.everyNotYet.map { ($0.name, ICloudSync.Status.synced(Date()), true, true, SyncTooBig(), $0.types) }
            for (name, status, isOn, hasCopy, big, types) in SyncSettingsRows.everyStatus.map({ ($0.name, $0.status, $0.isOn, $0.hasCopy, SyncTooBig(), Set<String>()) }) + tooBig + notYet {
                settings.syncRows.show(status, isOn: isOn, hasCopy: hasCopy, tooBig: big, notYet: types)
                settings.needsLayout = true
                settings.layoutSubtreeIfNeeded()
                let rows = settings.syncRows
                var rect = rows.row.convert(rows.row.bounds, to: settings)
                if !rows.statusRow.isHidden { rect = rect.union(rows.statusRow.convert(rows.statusRow.bounds, to: settings)) }
                save(settings, rect.insetBy(dx: -24, dy: -20).intersection(settings.bounds), "row-\(look)-\(name.replacingOccurrences(of: " ", with: "-"))")
            }
            let rows = settings.syncRows
            rows.openDetails()
            for (name, details) in [("details", SyncDetails(lastSynced: Date(), inICloud: [.space: 4, .page: 120, .folder: 6, .favorite: 9, .profile: 2])),
                                    ("details-waiting", SyncDetails(lastSynced: Date().addingTimeInterval(-90), inICloud: [.space: 1, .page: 3, .profile: 1],
                                                                    waiting: 3, refused: 1, tooBig: SyncTooBig(kinds: [.page: 1])))] {
                rows.show(.synced(details.lastSynced), isOn: true, hasCopy: true, tooBig: details.tooBig, details: details)
                settings.needsLayout = true
                settings.layoutSubtreeIfNeeded()
                let rect = rows.row.convert(rows.row.bounds, to: settings).union(rows.detailsRow.convert(rows.detailsRow.bounds, to: settings))
                save(settings, rect.insetBy(dx: -24, dy: -20).intersection(settings.bounds), "row-\(look)-\(name)")
            }
            settings.syncRows.show(.off, isOn: false, hasCopy: false)
            settings.needsLayout = true
            settings.layoutSubtreeIfNeeded()
            save(settings, settings.bounds, "general-\(look)")
            guard let host = window.contentView else { continue }
            for (name, sheet) in SyncSettingsRows.sheets {
                ConfirmSheet.show(in: host, title: sheet.title, message: sheet.message, confirmTitle: sheet.confirm, destructive: name == "remove") { _ in }
                for shown in host.subviews.compactMap({ $0 as? ConfirmSheet }) {
                    shown.alphaValue = 1
                    shown.layoutSubtreeIfNeeded()
                    save(host, host.bounds, "sheet-\(look)-\(name.replacingOccurrences(of: " ", with: "-"))")
                    shown.removeFromSuperview()
                }
            }
        }
    }

    @Test func aPreferenceTooBigForICloudStaysOnThisMac() {
        let big = SettingValue.data(Data(repeating: 65, count: 300_000))
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal")], settings: ["SiteBoosts": big, "ReaderSize": .int(18)]))
        a.sync()
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal")], settings: ["SiteBoosts": .data(Data("small".utf8))]), clock: a.clock)
        b.sync(); a.sync(); b.sync()
        // The rest of the settings travel; each Mac keeps its own styles.
        #expect(b.library.settings["ReaderSize"] == .int(18))
        #expect(a.library.settings["SiteBoosts"] == big)
        #expect(b.library.settings["SiteBoosts"] == .data(Data("small".utf8)))
        #expect((cloud.records[SyncName.settings]?.payload.count ?? 0) < SyncSession.largestPayload)
        let sentA = a.sent, sentB = b.sent
        a.session.localChanged(); b.session.localChanged()
        a.sync(); b.sync(); a.sync()
        #expect(a.sent == sentA && b.sent == sentB)
    }

    /// Preferences of about this many bytes in the record, named by `tag`.
    private func sized(_ bytes: Int, _ tag: String) -> SettingValue {
        let one = "\(tag)-0000-with-a-long-name.example.com".utf8.count + 3
        return .array((0..<(bytes / one)).map { .string("\(tag)-\(String(format: "%04d", $0))-with-a-long-name.example.com") })
    }

    /// Settled: syncing again and again sends nothing more from either Mac.
    private func settledSettings(_ a: FakeMac, _ b: FakeMac) -> Bool {
        let sentA = a.sent, sentB = b.sent
        for _ in 0..<3 { a.sync(); b.sync() }
        return a.sent == sentA && b.sent == sentB
    }

    private func settingsRecord(_ cloud: FakeCloud) -> SyncSettings? {
        guard case .settings(let settings)? = cloud.remote(SyncName.settings).map({ SyncBody.decode(type: $0.type, payload: $0.payload) }) else { return nil }
        return settings
    }

    /// Five site lists of about 190 KB each: each under what a value may be, together over what a record holds.
    private func overTheLimit(_ tag: String, _ keys: [String] = ["DarkPagesOnSites", "DarkPagesOffSites", "CookieBannersHandledSites", "TranslateNeverSites", "UserAgentSites"]) -> [String: SettingValue] {
        Dictionary(uniqueKeysWithValues: keys.map { ($0, sized(190_000, tag + $0)) })
    }

    @Test func settingsOverTheLimitArentSentAndPinsStillSync() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])],
                                                   settings: ["ReaderSize": .int(16), "ReaderTheme": .string("sepia")]))
        let big = overTheLimit("a-")
        for value in big.values { #expect(!SyncPreferences.isTooBig(value)) }
        let before = try #require(cloud.records[SyncName.settings]).tag
        // A's preferences go over what one record holds: the record isn't sent, and Settings says so.
        a.edit { $0.settings.merge(big) { $1 } }
        a.sync(); b.sync()
        #expect(cloud.records[SyncName.settings]?.tag == before)
        #expect(a.session.tooBig.settings && b.session.tooBig.isEmpty)
        let line = SyncSettingsRows.describe(.synced(a.clock), hasCopy: true, tooBig: a.session.tooBig).detail
        #expect(line == String(localized: "Settings are too big to sync from this Mac. Pins and spaces still sync.",
                               comment: "Under “Last synced” in Settings › General › Sync with iCloud, when this Mac's preferences together are more than an iCloud record holds (styles or icons for thousands of sites, say), so they aren't sent; pinned tabs, spaces, folders and favorites still sync, and other Macs' settings still arrive."))
        // Nothing is unset anywhere, and B keeps its values.
        #expect(settingsRecord(cloud)?.values.values.allSatisfy { $0.value != nil } == true)
        #expect(b.library.settings["ReaderSize"] == .int(16) && b.library.settings["ReaderTheme"] == .string("sepia"))
        // Pins still sync, and B's changes still arrive here: a new value, and one set back to its default.
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("pinned while over")) } }
        b.edit { $0.settings["ReaderSize"] = .int(20); $0.settings["ReaderTheme"] = nil }
        a.sync(); b.sync(); a.sync()
        #expect(b.library.urls(in: "Personal") == ["a", "pinned while over"])
        #expect(a.library.settings["ReaderSize"] == .int(20) && a.library.settings["ReaderTheme"] == nil)
        for (key, value) in big { #expect(a.library.settings[key] == value, "\(key)") }
        #expect(settledSettings(a, b))
        // Once it fits again, the next change syncs as usual, and nothing older goes over B's newer edits.
        a.edit { for key in big.keys { $0.settings[key] = nil } }
        a.edit { $0.settings["ReaderWidth"] = .int(3) }
        a.sync(); b.sync(); a.sync()
        #expect(!a.session.tooBig.settings)
        for mac in [a, b] {
            #expect(mac.library.settings["ReaderWidth"] == .int(3))
            #expect(mac.library.settings["ReaderSize"] == .int(20) && mac.library.settings["ReaderTheme"] == nil)
        }
        #expect(settledSettings(a, b))
    }

    /// Two Macs offline, each adding its own, then meeting: together over what one record holds.
    @Test func twoMacsOverTheLimitTogetherLoseNothing() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal")], settings: ["ReaderSize": .int(16)]))
        let ofA = overTheLimit("a-", ["DarkPagesOnSites", "DarkPagesOffSites"]).merging(["CookieBannersHandledSites": sized(80_000, "a-banners")]) { $1 }
        let ofB = overTheLimit("b-", ["AdsAllowedSites", "CookieBannersLeftSites"]).merging(["KeepAwakeSites": sized(80_000, "b-awake")]) { $1 }
        a.online = false
        b.online = false
        a.edit { $0.settings.merge(ofA) { $1 } }
        b.edit { $0.settings.merge(ofB) { $1 } }
        a.online = true
        b.online = true
        for _ in 0..<3 { a.sync(); b.sync() }
        // A's went up; B's, together with them, don't fit, and B says so. No Mac loses a value of its own.
        #expect((cloud.records[SyncName.settings]?.payload.count ?? 0) <= SyncSession.largestPayload)
        #expect(b.session.tooBig.settings)
        for (key, value) in ofA { #expect(a.library.settings[key] == value && b.library.settings[key] == value, "\(key)") }
        for (key, value) in ofB { #expect(b.library.settings[key] == value, "\(key)") }
        #expect(settingsRecord(cloud)?.values.values.allSatisfy { $0.value != nil } == true)
        // A's later changes still reach B.
        a.edit { $0.settings["ReaderSize"] = .int(22) }
        a.sync(); b.sync()
        #expect(b.library.settings["ReaderSize"] == .int(22))
        #expect(settledSettings(a, b))
    }

    /// A Mac over the limit with its own values still takes another Mac's smaller one.
    @Test func aSmallerValueFromAnotherMacIsTakenWhileOverTheLimit() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal")], settings: ["DarkPagesOnSites": sized(185_000, "dark")]))
        b.edit { $0.settings.merge(overTheLimit("b-", ["AdsAllowedSites", "CookieBannersLeftSites", "KeepAwakeSites", "JavaScriptOffSites"])) { $1 } }
        b.sync(); a.sync()
        #expect(b.session.tooBig.settings)
        let smaller = sized(67_000, "dark")
        a.edit { $0.settings["DarkPagesOnSites"] = smaller }
        a.sync(); b.sync(); a.sync(); b.sync()
        #expect(b.library.settings["DarkPagesOnSites"] == smaller && a.library.settings["DarkPagesOnSites"] == smaller)
        #expect(settledSettings(a, b))
    }

    @Test func aRemovalsRecordTooBigIsntSentAndRemovalsStillArrive() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        // Thousands removed lately, more notes than one record holds.
        let old = Dictionary(uniqueKeysWithValues: (0..<20_000).map { (SyncName.page(UUID()), a.clock - Double(20_000 - $0)) })
        a.session.updateState { $0.base[SyncName.removals] = SyncItem(.removals(SyncRemovals(names: old)), modified: a.clock) }
        a.edit { $0.editSpace("Personal") { $0.bookmarks.removeAll { $0.url.lastPathComponent == "b" } } }
        a.sync(); b.sync()
        #expect((cloud.records[SyncName.removals]?.payload.count ?? 0) <= SyncSession.largestPayload)
        #expect(a.session.tooBig.other && !a.session.tooBig.settings)
        #expect(!SyncSettingsRows.describe(.synced(a.clock), hasCopy: true, tooBig: a.session.tooBig).detail.isEmpty)
        // The removal itself still reaches B, and pins keep syncing.
        #expect(b.library.urls(in: "Personal") == ["a"])
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("c")) } }
        a.sync(); b.sync()
        #expect(b.library.urls(in: "Personal") == ["a", "c"])
    }

    @Test func aRecordTooBigForICloudIsntSentAndStaysHere() {
        let huge = Bookmark(url: URL(string: "data:text/plain," + String(repeating: "a", count: 1_000_000))!, title: "Huge")
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a"), huge])]))
        a.sync()
        #expect(cloud.records[SyncName.page(huge.id)] == nil)
        #expect(cloud.records.keys.contains(where: { $0.hasPrefix("page.") }))
        let sent = a.sent
        a.sync(); a.session.localChanged(); a.sync()
        #expect(a.sent == sent)
        #expect(a.library.titles(in: "Personal") == ["a", "Huge"])
        // Said under the switch.
        #expect(a.session.tooBig.kinds == [.page: 1])
        #expect(!SyncSettingsRows.describe(.synced(a.clock), hasCopy: true, tooBig: a.session.tooBig).detail.isEmpty)
    }

    @Test func theStateIsWrittenOffTheMainThreadInOrder() throws {
        let pages = (0..<3000).map { Sample.page("p\($0)", "A pinned page with a title about this long \($0)") }
        let (_, _, b) = twoMacs(Sample.library([Sample.space("Personal", pages)]))
        // iCloud's own fields for each record, about as big as CloudKit's.
        b.session.updateState { s in for name in s.systemFields.keys { s.systemFields[name] = Data((0..<550).map { UInt8($0 % 251) }) } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SyncTests-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SyncStateFile(url: url)
        // The main thread only hands a copy over.
        var slowest: TimeInterval = 0
        for i in 1...5 {
            b.session.updateState { $0.fetches = i }
            let start = Date()
            file.save(b.session.state)
            slowest = max(slowest, Date().timeIntervalSince(start))
        }
        #expect(slowest < 0.003, "\(Int(slowest * 1000)) ms on the main thread")
        // In order, none lost: the last asked for is what's there, and one written now lands after those before it.
        #expect(file.load()?.fetches == 5)
        b.session.updateState { $0.fetches = 9 }
        file.save(b.session.state)
        var off = b.session.state
        off.fetches = 10
        #expect(file.saveNow(off))
        let read = try #require(file.load())
        #expect(read.fetches == 10 && read.base.count == b.session.state.base.count)
    }

    @Test func aThousandPinnedPagesSyncQuickly() {
        let pages = (0..<1000).map { Sample.page("p\($0)") }
        // CPU time on this thread, where both syncs run, so other processes sharing the Mac don't count.
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", pages)]))
        #expect(b.library.space(named: "Personal")?.bookmarks.count == 1000)
        let firstSync = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
        let sent = a.sent
        let edited = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        a.edit { $0.editSpace("Personal") { $0.bookmarks[500].title = "Changed" } }
        a.sync()
        // One edit sends one record.
        #expect(a.sent == sent + 1)
        b.sync()
        #expect(b.library.space(named: "Personal")?.bookmarks[500].title == "Changed")
        // Debug build, both Macs in one process: an edit's round trip in well under a second, both first syncs in a few.
        let roundTrip = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - edited) / 1e9
        // Timing limits hold on our Macs; GitHub's runners are slower (ZIGZAG_CI).
        if ProcessInfo.processInfo.environment["ZIGZAG_CI"] == nil {
            #expect(roundTrip < 0.5, "\(Int(roundTrip * 1000)) ms")
            #expect(firstSync < 2, "\(Int(firstSync * 1000)) ms")
        }
    }

    // MARK: Many removals at once

    private func manyPages() -> (FakeCloud, FakeMac, FakeMac) {
        twoMacs(Sample.library([Sample.space("Personal", (0..<40).map { Sample.page("p\($0)") })]))
    }

    /// Zigzag launched with `library` in Library.json.
    private func relaunch(_ mac: FakeMac, with library: SyncLibrary) {
        mac.library = library
        mac.session.checkAfterLaunch()
    }

    @Test func aLibraryPutBackFromAnOldCopyIsntSentAsRemovals() {
        let (cloud, a, b) = manyPages()
        let records = cloud.records.count
        // An old Library.json put back: 35 of 40 pages gone at once.
        var old = a.library
        old.editSpace("Personal") { $0.bookmarks.removeLast(35) }
        relaunch(a, with: old)
        #expect(a.session.state.heldRemovals == 35)
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
        let shown = SyncSettingsRows.describe(.removalsHeld([.page: 35], .offline), hasCopy: true)
        #expect(shown.second != nil && shown.text.contains("35"))
        #expect(shown.detail.contains(SyncSettingsRows.describe(.offline, hasCopy: true).text))
        #expect(SyncSettingsRows.removeEverywhereSheet([.page: 35]).title.contains("35"))
        // A page pinned since goes up at once; the removals don't.
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("new")) } }
        a.sync(); b.sync()
        #expect(cloud.records.count == records + 1)
        #expect(b.library.urls(in: "Personal").count == 41)
        // Restore: iCloud's pages come back.
        a.session.bringBackHeld()
        a.sync(); b.sync()
        #expect(a.session.state.heldRemovals == nil)
        #expect(a.library.urls(in: "Personal").count == 41 && a.library.urls(in: "Personal").contains("new"))
        #expect(b.library.urls(in: "Personal").count == 41)
    }

    @Test func manyRemovalsSentWhenAsked() {
        let (_, a, b) = manyPages()
        var old = a.library
        old.editSpace("Personal") { $0.bookmarks.removeLast(35) }
        relaunch(a, with: old)
        a.session.sendHeld()
        a.sync(); b.sync()
        #expect(b.library.urls(in: "Personal").count == 5)
        #expect(a.library.urls(in: "Personal").count == 5)
    }

    @Test func restoringAnOldCopyTakesICloudsVersionOfEverythingElse() {
        let (_, a, b) = manyPages()
        let old = a.library
        // Since then: p1 renamed and p2 removed by hand, on B.
        b.edit { $0.editSpace("Personal") { $0.bookmarks[1].title = "Renamed"; $0.bookmarks.remove(at: 2) } }
        b.sync(); a.sync()
        // A's Library.json put back from the old copy, with 35 of its pages lost too.
        var rolled = old
        rolled.editSpace("Personal") { $0.bookmarks.removeLast(35) }
        a.clock += 100
        relaunch(a, with: rolled)
        #expect(a.session.state.heldRemovals != nil)
        a.session.bringBackHeld()
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] {
            #expect(mac.library.titles(in: "Personal")[1] == "Renamed", "stale title sent")
            #expect(!mac.library.urls(in: "Personal").contains("p2"), "deleted pin resurrected")
            #expect(mac.library.urls(in: "Personal").count == 39)
        }
    }

    @Test func removingASpaceAndItsPinsByHandIsSentAtOnce() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", (0..<20).map { Sample.page("p\($0)") }),
                                                Sample.space("Work", (0..<15).map { Sample.page("w\($0)") })]))
        a.edit { $0.contents.spaces.removeAll { $0.name == "Work" } }
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "edited later" } }
        a.sync(); b.sync()
        #expect(a.session.state.heldRemovals == nil)
        #expect(b.library.spaceNames == ["Personal"])
        #expect(b.library.titles(in: "Personal").first == "edited later")
    }

    @Test func anEditWhileRemovalsAreHeldKeepsItsOwnTime() {
        let (_, a, b) = manyPages()
        var old = a.library
        old.editSpace("Personal") { $0.bookmarks.removeLast(35) }
        relaunch(a, with: old)
        #expect(a.session.state.heldRemovals != nil)
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "older, from A" } }
        b.clock = a.clock + 60
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "newer, from B" } }
        b.sync()
        a.clock = b.clock + 3600
        a.sync()
        a.session.sendHeld()
        a.sync(); b.sync()
        #expect(b.library.titles(in: "Personal").first == "newer, from B")
        #expect(a.library.titles(in: "Personal").first == "newer, from B")
    }

    @Test func aLibraryOlderThanTheOneLastSyncedSendsNothing() {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        let old = a.library
        a.host.libraryStamp = Date(timeIntervalSince1970: 1_000)
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "Since" } }
        a.host.libraryStamp = Date(timeIntervalSince1970: 2_000)
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("c")) } }
        a.sync(); b.sync()
        let records = cloud.records
        // Library.json put back from a copy saved before the last sync: one pin fewer, an old title.
        a.host.libraryStamp = Date(timeIntervalSince1970: 1_500)
        var told = false
        a.session.onTookICloud = { told = true }
        relaunch(a, with: old)
        #expect(told)
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
        a.sync(); b.sync()
        #expect(cloud.records.mapValues(\.tag) == records.mapValues(\.tag))
        #expect(a.library.titles(in: "Personal") == ["Since", "b", "c"])
    }

    @Test func anOlderLibraryIsBackedUpBeforeICloudsVersionIsLaidOut() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        let old = a.library
        a.host.libraryStamp = Date(timeIntervalSince1970: 2_000)
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "Since" } }
        a.sync(); b.sync()
        // Library.json put back from an older copy: what it holds is backed up before iCloud's version is laid out.
        a.host.libraryStamp = Date(timeIntervalSince1970: 1_500)
        var backedUp: [String]?
        a.session.onTakingICloud = { backedUp = a.library.titles(in: "Personal") }
        relaunch(a, with: old)
        #expect(backedUp == ["a", "b"])
        #expect(a.library.titles(in: "Personal") == ["Since", "b"])
        // Nothing to bring up to date: no backup.
        backedUp = nil
        relaunch(a, with: a.library)
        #expect(backedUp == nil)
        // The toast says it plainly, and where the older copy is when there's one.
        let backup = URL(fileURLWithPath: "/tmp/Zigzag Backup.zigzag")
        #expect(ICloudSync.tookICloudToast(backup: backup).action != nil)
        #expect(ICloudSync.tookICloudToast(backup: nil).action == nil)
        #expect(ICloudSync.tookICloudToast(backup: backup).text != ICloudSync.tookICloudToast(backup: nil).text)
        #expect(!ICloudSync.tookICloudToast(backup: nil).text.contains("put back"))
    }

    @Test func aMissingProfilesFileIsUnreadableNotEveryProfileRemoved() {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        let (_, a, _) = twoMacs(Sample.library([Sample.space("Personal")], directory: directory))
        #expect(a.session.state.base[SyncName.profile(work.id)] != nil)
        #expect(!ICloudSync.libraryWasRead(true, profilesFile: false, saved: a.session.state))
        #expect(ICloudSync.libraryWasRead(true, profilesFile: true, saved: a.session.state))
        // One profile only: there was never a file.
        let (_, single, _) = twoMacs(Sample.library([Sample.space("Personal")]))
        #expect(ICloudSync.libraryWasRead(true, profilesFile: false, saved: single.session.state))
    }

    // MARK: Out of order

    @Test func aPageArrivingBeforeItsSpaceWaitsForIt() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        b.edit { $0.contents.spaces.append(Sample.space("New", [Sample.page("n")])) }
        // Parents go first.
        #expect(b.saves.map { $0.prefix { $0 != "." } } == ["space", "page"])
        b.sync()
        let page = try #require(cloud.records.keys.first { name in
            name.hasPrefix("page.") && cloud.remote(name).map { String(decoding: $0.payload, as: UTF8.self).contains("/n") } == true
        })
        let before = cloud.records[page]?.payload
        // A reads the page before its space.
        a.session.fetched([try #require(cloud.remote(page))], deleted: [])
        a.session.fetchFinished()
        #expect(a.library.spaceNames == ["Personal"] && a.library.urls(in: "Personal") == ["a"])
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
        a.sync()
        #expect(a.library.spaceNames == ["Personal", "New"] && a.library.urls(in: "New") == ["n"])
        #expect(cloud.records[page]?.payload == before)
    }

    @Test func whatsInsideARecordANewerZigzagWroteIsLeftAlone() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let space = try #require(a.library.contents.spaces.first?.id)
        let folder = UUID(), page = UUID()
        // A folder this version can't read, and a page in it.
        cloud.save(SyncUpload(name: SyncName.folder(folder), type: SyncBody.folderType, payload: Data(#"{"name":"New","space":7}"#.utf8), modified: Date(), systemFields: nil))
        let inside = SyncBody.page(SyncPage(url: URL(string: "https://example.com/inside")!, title: "Inside", icon: nil, space: space, parent: folder, position: "n")).encoded()
        cloud.save(SyncUpload(name: SyncName.page(page), type: SyncBody.pageType, payload: inside, modified: Date(), systemFields: nil))
        let sent = a.sent + b.sent
        a.sync(); b.sync(); a.session.localChanged(); a.sync()
        #expect(a.library.urls(in: "Personal") == ["a"])
        #expect(cloud.records[SyncName.page(page)]?.payload == inside)
        #expect(a.sent + b.sent == sent)
    }

    @Test func preferencesThisVersionDoesntKnowAreKeptAsTheyAre() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal")], settings: ["ReaderSize": .int(16)]))
        let future = SyncSettings.Entry(value: .string("on"), modified: Date(timeIntervalSince1970: 1_700_000_000))
        let elsewhere = "\(ProfileKey.extensionsOffSites.rawValue).\(UUID().uuidString)"
        guard case .settings(var settings) = SyncBody.decode(type: SyncBody.settingsType, payload: try #require(cloud.records[SyncName.settings]).payload) else {
            Issue.record("no settings"); return
        }
        settings.values["FutureSetting"] = future
        settings.values[elsewhere] = future
        let tag = try #require(cloud.remote(SyncName.settings)).systemFields
        cloud.save(SyncUpload(name: SyncName.settings, type: SyncBody.settingsType, payload: SyncBody.settings(settings).encoded(), modified: Date(), systemFields: tag))
        a.sync()
        a.edit { $0.settings["ReaderSize"] = .int(20) }
        a.sync()
        guard case .settings(let after) = SyncBody.decode(type: SyncBody.settingsType, payload: try #require(cloud.records[SyncName.settings]).payload) else {
            Issue.record("no settings"); return
        }
        #expect(after.values["ReaderSize"]?.value == .int(20))
        #expect(after.values["FutureSetting"] == future)
        #expect(after.values[elsewhere] == future)
    }

    // MARK: Connecting

    /// The state as State.json keeps it.
    private func saved(_ state: SyncState) throws -> SyncState {
        try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state))
    }

    @Test func whatAFetchBroughtBeforeAQuitArrivesAfterIt() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("new")) } }
        b.sync()
        // A's fetch brings B's page and the server's token is saved, then Zigzag quits before the fetch ends.
        let changes = cloud.changes(since: 0)
        a.session.fetched(changes.records, deleted: changes.deleted)
        let relaunched = FakeMac(cloud, a.library, clock: b.clock, state: try saved(a.session.state))
        relaunched.session.fetchFinished()
        #expect(relaunched.library.urls(in: "Personal") == ["a", "new"])
    }


    @Test func aMacStartedAfterItsFirstSyncFetchesWhatChangedWhileItWasAway() async throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        // A quits; B pins a page meanwhile.
        let saved = a.session.state
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("new")) } }
        b.sync()
        #expect(saved.merged && cloud.records.count > saved.serverPayloads.count)
        let relaunched = FakeMac(cloud, a.library, clock: b.clock, state: saved)
        try await ICloudSync.catchUp(relaunched.session, through: relaunched)
        #expect(relaunched.library.urls(in: "Personal") == ["a", "new"])
        #expect(relaunched.session.state.serverPayloads.count == cloud.records.count)
    }

    @Test func aFirstConnectionMergesThenSends() async throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        var first: Bool?
        try await ICloudSync.catchUp(a.session, through: a, fetched: { first = $0 })
        #expect(first == true)
        #expect(a.session.state.merged)
        #expect(!cloud.records.isEmpty && a.saves.isEmpty)
    }

    @Test func editsMadeBeforeConnectingAreSentOnceConnected() async throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        // Offline at launch, or before connecting: no server to queue for.
        a.session.server = nil
        a.edit { $0.editSpace("Personal") { $0.bookmarks.removeFirst(); $0.bookmarks.append(Sample.page("c")) } }
        a.session.server = a
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
        try await ICloudSync.catchUp(a.session, through: a)
        b.sync()
        #expect(b.library.urls(in: "Personal") == ["b", "c"])
        #expect(cloud.records.count == a.session.state.base.count)
    }

    @Test func aRemovalOfWhatsAlreadyGoneIsntAskedAgain() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        let page = try #require(a.session.state.base.keys.first { $0.hasPrefix("page.") && a.session.state.base[$0].map { String(decoding: $0.payload, as: UTF8.self).contains("/b") } == true })
        // Both remove it; B's removal reaches iCloud first.
        b.online = false
        a.edit { $0.editSpace("Personal") { $0.bookmarks.removeAll { $0.url.lastPathComponent == "b" } } }
        b.edit { $0.editSpace("Personal") { $0.bookmarks.removeAll { $0.url.lastPathComponent == "b" } } }
        a.sync()
        b.online = true
        b.send()
        #expect(b.session.state.serverPayloads[page] == nil)
        b.session.requeue()
        #expect(b.deletes.isEmpty)
        #expect(cloud.records[page] == nil)
    }

    @Test func aConflictWithoutTheServersVersionIsFetchedThenSentAgain() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let page = try #require(a.session.state.base.keys.first { $0.hasPrefix("page.") })
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "B" } }
        b.sync()
        a.clock += 10
        a.edit { $0.contents.spaces[0].bookmarks[0].title = "A" }
        var fetched = false
        a.session.onNeedsFetch = { fetched = true }
        // iCloud refuses A's save as stale, without sending its own version.
        a.session.saveFailed(page, .conflictUnread)
        #expect(fetched && a.session.state.unsent.contains(page))
        a.fetch()
        a.session.requeue()
        a.send()
        b.sync()
        #expect(cloud.remote(page).map { String(decoding: $0.payload, as: UTF8.self).contains("\"title\":\"A\"") } == true)
        #expect(b.library.titles(in: "Personal") == ["A"])
    }

    @Test func theConflictsOfOneSendSettleTogether() {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", ["a", "b", "c"].map { Sample.page($0) })]))
        func rename(_ mac: FakeMac, _ name: String) {
            mac.edit { $0.editSpace("Personal") { space in for i in space.bookmarks.indices { space.bookmarks[i].title = name } } }
        }
        // Both rename every pin, B later, and B sends before it reads A's.
        rename(a, "A")
        b.clock = a.clock + 5
        rename(b, "B")
        a.sync()
        let settled = b.session.state.fetches
        b.send()
        #expect(b.session.state.fetches == settled + 1)
        b.sync(); a.sync()
        for mac in [a, b] { #expect(mac.library.titles(in: "Personal") == ["B", "B", "B"]) }
    }

    @Test func aRecordFetchedTwiceOrLateChangesNothing() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let old = try #require(cloud.remote(cloud.records.keys.first { $0.hasPrefix("page.") }!))
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "Renamed" } }
        b.sync()
        let new = try #require(cloud.remote(old.name))
        // The same record twice, then the older copy from a fetch that crossed this one.
        for record in [new, new, old] {
            a.session.fetched([record], deleted: [])
            a.session.fetchFinished()
        }
        #expect(a.library.titles(in: "Personal") == ["Renamed"])
        #expect(a.session.state.unsent.isEmpty && a.saves.isEmpty)
        let sent = a.sent
        a.sync()
        #expect(a.sent == sent)
    }

    @Test func aSaveFindingTheZoneGoneNeverMakesItAgain() {
        let (cloud, a, _) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        var removed = false
        a.session.onZoneGone = { removed = true }
        cloud.removeZone()
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("b")) } }
        a.sync()
        #expect(removed)
        #expect(a.saves.isEmpty && cloud.records.isEmpty)
    }

    @Test func aResetASaveFindsFirstIsMergedAgainNotTurnedOff() async throws {
        // Gone by the user's hand (iCloud's data deleted in System Settings): removed. Gone while off here: merged afresh.
        // Otherwise a reset and a removal elsewhere both leave the zone not found, and the database's changes say which.
        #expect(ICloudSync.zoneGone(userDeleted: true, resumed: false) == .removed)
        #expect(ICloudSync.zoneGone(userDeleted: false, resumed: true) == .reset)
        #expect(ICloudSync.zoneGone(userDeleted: false, resumed: false) == .askWhy)
        #expect(ICloudSync.isReset(.encryptedDataReset))
        #expect(!ICloudSync.isReset(.deleted) && !ICloudSync.isReset(.purged) && !ICloudSync.isReset(nil))
        for (reason, isReset) in [(CKDatabase.DatabaseChange.Deletion.Reason.encryptedDataReset, true), (.deleted, false)] {
            let cloud = FakeCloud()
            let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
            let (sync, done) = makeSync(fake)
            defer { done() }
            sync.turnOn()
            #expect(await settled { isSynced(sync) })
            // The zone goes, and this Mac's next save finds it gone before any fetch does.
            cloud.removeZone(reason: reason)
            let engine = try #require(fake.engines.last)
            fake.host.library.editSpace("Personal") { $0.bookmarks.append(Sample.page("c")) }
            engine.session.localChanged()
            engine.send()
            if isReset {
                // A reset: merged again as a first sync, sync still on, nothing twice, nothing lost.
                #expect(await settled { pages(cloud) == ["a", "b", "c"] }, "\(sync.status) \(pages(cloud))")
                #expect(sync.isOn && fake.engines.count == 2)
                #expect(cloud.records.values.filter { $0.type == SyncBody.spaceType }.count == 1)
            } else {
                // Removed elsewhere: sync turns off here and says so, keeping everything, and the zone isn't made again.
                #expect(await settled { !sync.isOn }, "\(sync.status)")
                #expect(sync.status == .removedElsewhere && cloud.zoneRemoved && cloud.records.isEmpty)
            }
            #expect(fake.host.library.urls(in: "Personal") == ["a", "b", "c"])
        }
    }

    @Test func aFirstSyncIntoAnICloudWithoutTheZoneMergesWithNothing() async throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        a.zoneMissing = true
        try await ICloudSync.catchUp(a.session, through: a)
        #expect(a.session.state.merged)
        #expect(!cloud.records.isEmpty)
    }

    @Test func aZoneRemovedAfterTheFirstSyncIsRemovedElsewhereNotTriedAgain() async {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        // Removed from iCloud on another Mac: the next catch-up finds the zone gone, and the database says it was removed.
        cloud.removeZone(reason: .deleted)
        await sync.catchUp()
        #expect(await settled { !sync.isOn }, "\(sync.status)")
        #expect(sync.status == .removedElsewhere && !sync.hasCopy)
        // Not tried again, and never made again; everything here stays.
        #expect(!sync.retry.isWaiting && sync.retry.failures == 0)
        #expect(cloud.zoneRemoved && cloud.records.isEmpty)
        #expect(fake.host.library.urls(in: "Personal") == ["a"])
        // iCloud's copy reset instead, found the same way: merged again as a first sync, and sync stays on.
        let resetCloud = FakeCloud()
        let resetFake = FakeICloud(resetCloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (reset, resetDone) = makeSync(resetFake)
        defer { resetDone() }
        reset.turnOn()
        #expect(await settled { isSynced(reset) })
        resetCloud.removeZone(reason: .encryptedDataReset)
        await reset.catchUp()
        #expect(await settled { !resetCloud.zoneRemoved && pages(resetCloud) == ["a"] }, "\(reset.status)")
        #expect(reset.isOn && resetFake.host.library.urls(in: "Personal") == ["a"])
        let gone = CKError(.zoneNotFound)
        #expect(ICloudSync.isZoneGone(gone) && ICloudSync.isZoneGone(CKError(.userDeletedZone)))
        #expect(ICloudSync.isZoneGone(CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [ICloudSync.zoneID: gone]])))
        #expect(!ICloudSync.isZoneGone(CKError(.serverRejectedRequest)))
        // Handled as removed from iCloud, never as an error to wait out.
        #expect(!SyncRetry.isPermanent(gone))
    }

    @Test func onlyZigzagsOwnPushesFromICloudFetch() {
        let push: [String: Any] = ["aps": ["content-available": 1],
                                   "ck": ["ce": 2, "cid": ICloudSync.containerID, "nid": "1", "met": ["dbs": 1, "sid": "s"]]]
        #expect(ICloudSync.isOurPush(push))
        var other = push
        other["ck"] = ["ce": 2, "cid": "iCloud.example.other", "nid": "1", "met": ["dbs": 1, "sid": "s"]]
        #expect(!ICloudSync.isOurPush(other))
        #expect(!ICloudSync.isOurPush(["aps": ["alert": "Hi"]]))
    }

    // MARK: Trying again

    /// A retry whose waits are noted and run by hand.
    private final class Waits {
        var delays: [TimeInterval] = []
        var pending: (() -> Void)?
        func runAll() { while let work = pending { pending = nil; work() } }
    }

    private func makeRetry(_ waits: Waits) -> SyncRetry {
        let retry = SyncRetry()
        retry.jitter = { 1 }
        retry.schedule = { [waits] delay, work in
            waits.delays.append(delay)
            waits.pending = work
            return { [weak waits] in waits?.pending = nil }
        }
        return retry
    }

    @Test func aFirstSyncICloudRefusesIsTriedAgainUntilItGoesThrough() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        a.failing = 4
        let waits = Waits()
        let retry = makeRetry(waits)
        retry.onRetry = {
            do { try a.trySync(); retry.succeeded() } catch { retry.failed(error) }
        }
        retry.onRetry?()
        #expect(!a.session.state.merged)
        #expect(retry.isWaiting)
        waits.runAll()
        #expect(waits.delays == [30, 60, 120, 240])
        #expect(a.session.state.merged)
        #expect(!cloud.records.isEmpty)
        #expect(retry.failures == 0 && !retry.isWaiting)
    }

    @Test func theWaitDoublesUpToHalfAnHourAndIsNeverSoonerThanICloudAsks() {
        #expect((1...8).map { SyncRetry.delay(afterFailures: $0) } == [30, 60, 120, 240, 480, 960, 1800, 1800])
        #expect(SyncRetry.delay(afterFailures: 1000) == 1800)
        #expect(SyncRetry.delay(afterFailures: 1, jitter: 0.8) == 24)
        #expect(SyncRetry.delay(afterFailures: 1, retryAfter: 300) == 300)
        #expect(SyncRetry.delay(afterFailures: 7, retryAfter: 300) == 1800)
        let waits = Waits()
        let retry = makeRetry(waits)
        retry.failed(CKError(.requestRateLimited, userInfo: [CKErrorRetryAfterKey: NSNumber(value: 600.0)]))
        #expect(waits.delays == [600])
    }

    @Test func iCloudRefusingOrLosingARequestShowsItTriesAgain() {
        for code in [CKError.Code.serverRejectedRequest, .internalError, .serverResponseLost, .networkFailure, .serviceUnavailable] {
            #expect(ICloudSync.status(for: CKError(code)) == .offline)
            #expect(!SyncRetry.isPermanent(CKError(code)))
        }
        #expect(SyncSettingsRows.describe(.offline, hasCopy: true).text
                == String(localized: "Can’t reach iCloud. Zigzag tries again.", comment: "Status under Sync with iCloud in Settings › General: no connection, or iCloud is busy."))
    }

    @Test func anErrorWaitingWontFixWaitsForTheAccountOrNetwork() {
        let waits = Waits()
        let retry = makeRetry(waits)
        for code in [CKError.Code.notAuthenticated, .managedAccountRestricted, .incompatibleVersion, .badContainer] {
            #expect(SyncRetry.isPermanent(CKError(code)))
            #expect(retry.failed(CKError(code)) == nil)
            #expect(!retry.isWaiting && retry.isStopped)
        }
        #expect(waits.delays.isEmpty)
        #expect(ICloudSync.status(for: CKError(.notAuthenticated)) == .notSignedIn)
        #expect(ICloudSync.status(for: CKError(.quotaExceeded)) == .full)
        #expect(ICloudSync.status(for: CKError(.managedAccountRestricted)) == .restricted)
        // The network coming back tries once more.
        retry.soon()
        #expect(waits.delays == [0])
    }

    @Test func aFullICloudIsTriedAgainWithTheUsualWaits() {
        let waits = Waits()
        let retry = makeRetry(waits)
        #expect(!SyncRetry.isPermanent(CKError(.quotaExceeded)))
        retry.failed(CKError(.quotaExceeded))
        retry.failed(CKError(.quotaExceeded))
        #expect(waits.delays == [30, 60])
        #expect(ICloudSync.status(for: CKError(.quotaExceeded)) == .full)
    }

    /// A save refused for a full iCloud arrives inside a partial failure: it says iCloud is full, not unreachable.
    @Test func aFullICloudInsideAPartialFailureSaysFull() {
        func partial(_ code: CKError.Code) -> CKError {
            CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [CKRecord.ID(recordName: "claim"): CKError(code)]])
        }
        #expect(ICloudSync.status(for: partial(.quotaExceeded)) == .full)
        #expect(ICloudSync.status(for: partial(.notAuthenticated)) == .notSignedIn)
        #expect(ICloudSync.status(for: partial(.serverRecordChanged)) == nil)
    }

    @Test func theNetworkComingBackTriesAtOnceButNotInALoop() {
        let waits = Waits()
        let retry = makeRetry(waits)
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
    /// How far ahead of the real time this Mac's clock runs.
    var skew: TimeInterval = 0
        retry.now = { clock }
        var tries = 0
        retry.onRetry = { tries += 1; retry.failed(CKError(.networkUnavailable)) }
        // Nothing failed: nothing to try.
        retry.soon()
        #expect(waits.delays.isEmpty)
        retry.failed(CKError(.networkUnavailable))
        retry.failed(CKError(.networkUnavailable))
        #expect(waits.delays == [30, 60])
        retry.soon()
        #expect(waits.delays.last == 0)
        waits.pending?()
        #expect(tries == 1)
        // The waits go on from where they were.
        #expect(waits.delays.last == 120)
        // Back again two seconds after a try: the rest of the five seconds first.
        clock += 2
        retry.soon()
        #expect(waits.delays.last == 3)
        retry.reset()
        #expect(!retry.isWaiting && retry.failures == 0)
        retry.soon()
        #expect(waits.delays.last == 3)
    }

    @Test func turningSyncOffStopsTryingAgain() {
        let sync = ICloudSync.shared
        guard !sync.isOn else { return }
        sync.retry.failed(CKError(.networkUnavailable))
        #expect(sync.retry.isWaiting)
        sync.turnOff()
        #expect(!sync.retry.isWaiting && sync.retry.failures == 0)
    }
}

// MARK: - Found in review

extension SyncTests {
    /// A favorite split's pages can arrive unchanged while its ratio, direction or tile lines did: `applySynced` has to
    /// tell, or the other Mac's layout is never applied and this Mac's is sent back.
    @Test func aSyncedFavoriteSplitsLayoutIsApplied() throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }

        let left = Sample.page("left"), right = Sample.page("right")
        let groupPages = (0..<4).map { Sample.page("group\($0)") }
        let groupShape = TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight], column: 0.3, row: 0.7)
        let groupPair = try #require(TabManager.SplitPair(ids: groupPages.map(\.id), shape: groupShape))
        let group = try #require(PinnedSplit(groupPages.map(\.id), as: groupPair))
        var contents = library.contents
        contents.favorites = [left, right] + groupPages
        contents.favoriteSplits = [PinnedSplit(left: left.id, right: right.id), group]
        library.replaceContents(contents)

        // The same pages in the same order, with the other Mac's lines and direction.
        var synced = library.contents
        synced.favoriteSplits[0].ratio = 0.32
        synced.favoriteSplits[0].vertical = true
        var movedShape = groupShape
        movedShape.columnShares = [0.4, 0.6]
        movedShape.normalize()
        let movedPair = try #require(TabManager.SplitPair(ids: groupPages.map(\.id), shape: movedShape))
        synced.favoriteSplits[1] = try #require(PinnedSplit(groupPages.map(\.id), as: movedPair))

        library.applySynced(synced)
        let here = library.favoriteSplits
        #expect(here[0].ids == [left.id, right.id] && here[0].ratio == 0.32 && here[0].vertical)
        #expect(here[1].ids == group.ids && here[1].shares == [0.4, 0.6, 0.7, 0.7])

        // What's already here again is no change: nothing is saved or announced to send.
        var told = 0
        let token = library.changed.observe { told += 1 }
        defer { token.cancel() }
        library.applySynced(library.contents)
        #expect(told == 0)
    }

    /// A split inside a space can arrive with the same pages while its ratio, direction or tile lines changed:
    /// `applySynced` has to tell, or the other Mac's layout is never applied and this Mac's is sent back.
    @Test func aSyncedSpaceSplitsLayoutIsApplied() throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }

        let left = Sample.page("left"), right = Sample.page("right")
        let groupPages = (0..<4).map { Sample.page("group\($0)") }
        let groupShape = TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight], column: 0.3, row: 0.7)
        let groupPair = try #require(TabManager.SplitPair(ids: groupPages.map(\.id), shape: groupShape))
        let group = try #require(PinnedSplit(groupPages.map(\.id), as: groupPair))
        var space = Sample.space("Personal", [left, right] + groupPages)
        space.pinnedSplits = [PinnedSplit(left: left.id, right: right.id), group]
        var contents = library.contents
        contents.spaces = [space]
        library.replaceContents(contents)

        // The same pages in the same order, with the other Mac's lines and direction.
        var movedSplit = PinnedSplit(left: left.id, right: right.id)
        movedSplit.ratio = 0.32
        movedSplit.vertical = true
        var movedShape = groupShape
        movedShape.columnShares = [0.4, 0.6]
        movedShape.normalize()
        let movedPair = try #require(TabManager.SplitPair(ids: groupPages.map(\.id), shape: movedShape))
        var synced = library.contents
        synced.spaces[0].pinnedSplits = [movedSplit, try #require(PinnedSplit(groupPages.map(\.id), as: movedPair))]

        library.applySynced(synced)
        let here = try #require(library.spaces.first { $0.name == "Personal" }?.pinnedSplits)
        #expect(here[0].ids == [left.id, right.id] && here[0].ratio == 0.32 && here[0].vertical)
        #expect(here[1].ids == group.ids && here[1].shares == [0.4, 0.6, 0.7, 0.7])

        // What's already here again is no change: nothing is saved or announced to send.
        var told = 0
        let token = library.changed.observe { told += 1 }
        defer { token.cancel() }
        library.applySynced(library.contents)
        #expect(told == 0)
    }

    @Test func aFetchStillOnItsWayWhenSyncIsTurnedOffChangesNothing() {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("new")) } }
        b.sync()
        // Sync turned off on A while its fetch is out.
        a.session.close()
        let changes = cloud.changes(since: 0)
        a.session.fetched(changes.records, deleted: changes.deleted)
        a.session.fetchFinished()
        a.session.localChanged()
        #expect(a.library.urls(in: "Personal") == ["a"])
        #expect(a.saves.isEmpty && a.deletes.isEmpty)
    }

    private func pageName(_ mac: FakeMac, _ path: String) -> String? {
        mac.session.state.base.keys.first { $0.hasPrefix("page.") && mac.session.state.base[$0].map { String(decoding: $0.payload, as: UTF8.self).contains("/\(path)\"") } == true }
    }

    @Test func aLateRemovalFromAFetchThatCrossedANewerOneIsIgnored() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        let name = try #require(pageName(a, "b"))
        let start = cloud.changes(since: 0).token
        let kept = b.library.space(named: "Personal")!.bookmarks[1]
        // B removes the pin and puts it back (undo).
        b.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 1) } }
        b.sync()
        let deletion = cloud.changes(since: start)
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(kept) } }
        b.sync()
        // A fetch that started earlier brings the removal after A's own fetch brought the pin back.
        let earlier = a.clock
        a.clock += 5
        a.fetch()
        a.session.fetched([], deleted: deletion.deleted, startedAt: earlier)
        a.session.fetchFinished()
        a.sync()
        #expect(a.library.urls(in: "Personal") == ["a", "b"])
        #expect(cloud.records[name] != nil)
    }

    @Test func aFolderMovedToAnotherSpaceAndReadInPartsKeepsItsPages() throws {
        var folder = BookmarkFolder(name: "F")
        let f1 = Sample.page("f1"), f2 = Sample.page("f2")
        folder.bookmarkIDs = [f1.id, f2.id]
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("One", [Sample.page("o"), f1, f2], folders: [folder]), Sample.space("Two", [Sample.page("t")])]))
        #expect(b.library.space(named: "One")?.folders?.count == 1)
        let before = cloud.changes(since: 0).token
        a.edit { lib in
            var moved = lib.space(named: "One")!.folders![0]
            let pages = lib.space(named: "One")!.bookmarks.filter { moved.bookmarkIDs.contains($0.id) }
            lib.editSpace("One") { $0.folders = []; $0.bookmarks.removeAll { moved.bookmarkIDs.contains($0.id) } }
            moved.parentID = nil
            lib.editSpace("Two") { $0.folders = [moved]; $0.bookmarks.append(contentsOf: pages) }
        }
        a.sync()
        let changes = cloud.changes(since: before)
        // B reads the folder first, its pages in a later fetch.
        b.clock = a.clock + 5
        b.session.fetched(changes.records.filter { $0.name.hasPrefix("folder.") }, deleted: [])
        b.session.fetchFinished()
        b.clock += 1
        b.session.fetched(changes.records.filter { !$0.name.hasPrefix("folder.") }, deleted: changes.deleted)
        b.session.fetchFinished()
        b.sync(); a.sync(); b.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.urls(in: "One") == ["o"], "\(n): pages left behind in the old space")
            #expect(mac.library.space(named: "Two")?.folders?.first?.bookmarkIDs.count == 2, "\(n)")
        }
    }

    /// Two spaces with a pinned tab each, and folders in the first.
    private func oneAndTwo(_ folders: [BookmarkFolder], _ pages: [Bookmark]) -> SyncLibrary {
        Sample.library([Sample.space("One", [Sample.page("o")] + pages, folders: folders), Sample.space("Two", [Sample.page("t")])])
    }

    @Test func aFolderMovedToAnotherSpaceAndReadAfterItsPagesKeepsThem() {
        let page = Sample.page("f")
        let (cloud, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: [page.id])], [page]))
        let before = cloud.changes(since: 0).token
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        a.sync()
        let changes = cloud.changes(since: before)
        // B reads the page, and the folder doesn't come for a minute.
        b.clock = a.clock + 5
        b.session.fetched(changes.records.filter { !$0.name.hasPrefix("folder.") }, deleted: changes.deleted)
        b.session.fetchFinished()
        b.clock += SyncSession.folderMoveWait
        b.session.fetchFinished()
        b.clock += 1
        b.session.fetched(changes.records.filter { $0.name.hasPrefix("folder.") }, deleted: [])
        b.session.fetchFinished()
        b.sync(); a.sync(); b.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f"], "\(n)")
        }
    }

    @Test func aFoldersMoveStillArrivingIsntPutRightHalfway() throws {
        let pages = ["f1", "f2", "f3"].map { Sample.page($0) }
        let (cloud, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: pages.map(\.id))], pages))
        let before = cloud.changes(since: 0).token
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        a.sync()
        let changes = cloud.changes(since: before).records
        // The page already in Two may get a new place too: it comes with the folder.
        let names = Set(pages.map { SyncName.page($0.id) }), moved = changes.filter { names.contains($0.name) }
        try #require(moved.count == 3)
        // B reads the folder, then a page of it each minute; each catch-up ends two fetches, one right after the other.
        b.clock = a.clock + 5
        for part in [changes.filter { !names.contains($0.name) }, [moved[0]], [moved[1]]] {
            b.session.fetched(part, deleted: [])
            b.session.fetchFinished()
            b.session.fetchFinished()
            #expect(b.saves.isEmpty, "\(b.saves)")
            b.clock += SyncSession.folderMoveWait
        }
        // A fetch that couldn't read the zone says nothing about the last page.
        b.session.fetchFinished(zoneRead: false)
        #expect(b.saves.isEmpty, "\(b.saves)")
        b.session.fetched([moved[2]], deleted: [])
        b.session.fetchFinished()
        #expect(b.saves.isEmpty, "\(b.saves)")
        #expect(b.library.titles(inFolder: "F", of: "Two") == ["f1", "f2", "f3"])
    }

    @Test func aPagePinnedInAFolderWhileAnotherMacMovesItGoesWithIt() {
        let page = Sample.page("f"), deep = Sample.page("i")
        let folder = BookmarkFolder(name: "F", bookmarkIDs: [page.id])
        let inner = BookmarkFolder(name: "Inner", bookmarkIDs: [deep.id], parentID: folder.id)
        let (_, a, b) = twoMacs(oneAndTwo([folder, inner], [page, deep]))
        // A moves the folder; before that arrives, B pins a page in it, one in the folder inside it, and makes another there.
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.edit { $0.pin(Sample.page("new"), inFolder: "F", of: "One") }
        b.edit { $0.pin(Sample.page("deeper"), inFolder: "Inner", of: "One") }
        b.edit { $0.editSpace("One") { $0.folders?.append(BookmarkFolder(name: "Made", parentID: folder.id)) } }
        b.edit { $0.pin(Sample.page("made"), inFolder: "Made", of: "One") }
        b.sync(); a.sync(); b.sync(); a.syncLater(); b.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f", "i", "new", "deeper", "made"], "\(n)")
            #expect(mac.library.titles(inFolder: "Inner", of: "Two") == ["i", "deeper"], "\(n)")
            #expect(mac.library.titles(inFolder: "Made", of: "Two") == ["made"], "\(n)")
        }
        // And that's the end of it: neither has more to send.
        let sent = a.sent + b.sent
        a.sync(); b.sync(); a.sync()
        #expect(a.sent + b.sent == sent)
    }

    @Test func aFolderChangedWhileItsPageWaitsWithItKeepsThePage() {
        let page = Sample.page("f"), folder = BookmarkFolder(name: "F", bookmarkIDs: [page.id])
        let (_, a, b) = twoMacs(oneAndTwo([folder], [page]))
        // A moves the folder; before that arrives, B makes a folder in it with a page.
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.edit { $0.editSpace("One") { $0.folders?.append(BookmarkFolder(name: "Made", parentID: folder.id)) } }
        b.edit { $0.pin(Sample.page("made"), inFolder: "Made", of: "One") }
        b.sync()
        a.fetch()
        // While both wait on A, B folds the new folder: only the page is as A last saw it.
        b.edit { $0.editSpace("One") { space in if let i = space.folders?.firstIndex(where: { $0.name == "Made" }) { space.folders?[i].isOpen = false } } }
        b.send()
        a.clock += SyncSession.folderMoveWait
        a.fetch()
        a.syncLater(); b.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "Made", of: "Two") == ["made"], "\(n)")
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f", "made"], "\(n)")
            #expect(mac.library.space(named: "Two")?.folders?.first { $0.name == "Made" }?.isOpen == false, "\(n)")
        }
    }

    /// `pagesFirst`: iCloud took the moved page before it refused the folder.
    @Test(arguments: [false, true]) func aFolderFoldedAfterAnotherMacMovedItKeepsItsPages(pagesFirst: Bool) throws {
        let page = Sample.page("f"), folder = BookmarkFolder(name: "F", bookmarkIDs: [page.id])
        let (cloud, a, b) = twoMacs(oneAndTwo([folder], [page]))
        // A moves the folder; B folds it later, before that arrives, so B's version of the folder wins.
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.clock = a.clock + 5
        b.edit { $0.editSpace("One") { $0.folders?[0].isOpen = false } }
        b.sync()
        a.clock = b.clock + 5
        if pagesFirst {
            let folderName = SyncName.folder(folder.id)
            let moved = try #require(a.session.upload(SyncName.page(page.id))), refused = try #require(a.session.upload(folderName))
            if case .saved(let record) = cloud.save(moved) { a.session.saved([record]) } else { Issue.record("the page wasn't saved") }
            if case .failed(let failure) = cloud.save(refused) { a.session.saveFailed(folderName, failure) } else { Issue.record("the folder was saved") }
        }
        a.sync(); b.sync(); a.syncLater(); b.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "One") == ["f"], "\(n)")
            #expect(mac.library.space(named: "One")?.folders?.first?.isOpen == false, "\(n)")
            #expect(mac.library.urls(in: "Two") == ["t"], "\(n)")
        }
    }

    @Test func aFolderInsideAMovedOneFoldedLaterKeepsItsPages() {
        let deep = Sample.page("i"), folder = BookmarkFolder(name: "F")
        let inner = BookmarkFolder(name: "Inner", bookmarkIDs: [deep.id], parentID: folder.id)
        let (_, a, b) = twoMacs(oneAndTwo([folder, inner], [deep]))
        // A moves the outer folder; B folds the inner one later, before that arrives, so its version says the old space.
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.clock = a.clock + 5
        b.edit { $0.editSpace("One") { space in if let i = space.folders?.firstIndex(where: { $0.name == "Inner" }) { space.folders?[i].isOpen = false } } }
        b.sync(); a.sync(); b.sync(); a.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "Inner", of: "Two") == ["i"], "\(n)")
            #expect(mac.library.space(named: "Two")?.folders?.first { $0.name == "Inner" }?.isOpen == false, "\(n)")
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
        }
    }

    /// The names of the pages side by side in a space, split by split.
    private func splits(_ mac: FakeMac, in name: String) -> [[String]] {
        guard let space = mac.library.space(named: name) else { return [] }
        return (space.pinnedSplits ?? []).map { split in split.ids.compactMap { id in space.bookmarks.first { $0.id == id }?.title } }
    }

    /// `sent`: B's split is in iCloud before B reads the move.
    @Test(arguments: [false, true]) func aSplitPinnedInAFolderWhileAnotherMacMovesItStaysASplit(sent: Bool) {
        let page = Sample.page("f"), left = Sample.page("left"), right = Sample.page("right")
        let (_, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: [page.id])], [page]))
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.edit { lib in
            lib.pin(left, inFolder: "F", of: "One")
            lib.pin(right, inFolder: "F", of: "One")
            lib.editSpace("One") { $0.pinnedSplits = [PinnedSplit(left: left.id, right: right.id)] }
        }
        if sent { b.sync() }
        a.sync(); b.sync(); a.syncLater(); b.sync(); a.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f", "left", "right"], "\(n)")
            #expect(splits(mac, in: "Two") == [["left", "right"]], "\(n)")
            #expect(splits(mac, in: "One").isEmpty, "\(n)")
        }
    }

    /// `pagesFirst`: iCloud took the moved pages before it refused the folder.
    @Test(arguments: [false, true]) func aSplitInAFolderFoldedAfterAnotherMacMovedItStaysASplit(pagesFirst: Bool) {
        let left = Sample.page("left"), right = Sample.page("right")
        let folder = BookmarkFolder(name: "F", bookmarkIDs: [left.id, right.id])
        var library = oneAndTwo([folder], [left, right])
        library.editSpace("One") { $0.pinnedSplits = [PinnedSplit(left: left.id, right: right.id)] }
        let (cloud, a, b) = twoMacs(library)
        // A moves the folder with its split; B folds the folder later, before that arrives.
        a.edit { lib in
            lib.moveFolder("F", from: "One", to: "Two")
            lib.editSpace("One") { $0.pinnedSplits = nil }
            lib.editSpace("Two") { $0.pinnedSplits = [PinnedSplit(left: left.id, right: right.id)] }
        }
        b.clock = a.clock + 5
        b.edit { $0.editSpace("One") { $0.folders?[0].isOpen = false } }
        b.sync()
        a.clock = b.clock + 5
        if pagesFirst { a.send() }
        a.sync(); b.sync(); a.syncLater(); b.sync(); a.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "One") == ["left", "right"], "\(n)")
            #expect(splits(mac, in: "One") == [["left", "right"]], "\(n)")
            #expect(splits(mac, in: "Two").isEmpty, "\(n)")
        }
        let kept = cloud.records.values.filter { $0.type == SyncBody.spaceType }.flatMap { record in
            if case .space(let space) = SyncBody.decode(type: record.type, payload: record.payload) { space.splits } else { [PinnedSplit]() }
        }
        #expect(kept.count == 1)
    }

    /// Two Macs with a folder in Two, and its page as an earlier Zigzag left it in iCloud: in One, where the folder was.
    private func twoMacsWithAPageLeftBehind() throws -> (FakeMac, FakeMac) {
        let page = Sample.page("f"), name = SyncName.page(page.id)
        let (cloud, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: [page.id])], [page]))
        let one = try #require(a.library.space(named: "One")?.id)
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        a.sync(); b.sync()
        try leaveBehind(name, in: one, cloud)
        return (a, b)
    }

    /// Puts a page or folder back in `space` in iCloud, as an earlier Zigzag left it when its folder moved elsewhere.
    private func leaveBehind(_ name: String, in space: UUID, _ cloud: FakeCloud) throws {
        let stored = try #require(cloud.remote(name))
        let left: SyncBody
        switch SyncBody.decode(type: stored.type, payload: stored.payload) {
        case .page(var page):
            page.space = space
            left = .page(page)
        case .folder(var folder):
            folder.space = space
            left = .folder(folder)
        default:
            Issue.record("neither a page nor a folder")
            return
        }
        cloud.save(SyncUpload(name: name, type: stored.type, payload: SyncItem(left, modified: stored.modified).payload, modified: stored.modified,
                              systemFields: stored.systemFields))
    }

    @Test func aMacWithSpacesOffLeavesAPageItsFolderLeftBehind() throws {
        let (_, b) = try twoMacsWithAPageLeftBehind()
        b.library.choices.spaces = false
        let sent = b.sent
        for _ in 0..<3 { b.syncLater() }
        #expect(b.sent == sent)
    }

    @Test func aPageLeftHiddenByItsFoldersMoveComesBackInIt() throws {
        let (a, b) = try twoMacsWithAPageLeftBehind()
        // The rest of a move may still be on its way: nothing is sent for a minute, and then another fetch is asked for.
        let sent = a.sent
        var asked = 0
        a.session.onNeedsLaterFetch = { asked += 1 }
        a.sync()
        a.clock += SyncSession.folderMoveWait - 5
        a.sync()
        #expect(a.sent == sent && asked == 2)
        a.syncLater(); b.sync()
        #expect(asked == 2)
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f"], "\(n)")
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
        }
    }

    @Test func aPagesOwnMoveWinsOverFollowingItsFolder() {
        let page = Sample.page("f")
        let (_, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: [page.id])], [page]))
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.edit { $0.pin(Sample.page("new"), inFolder: "F", of: "One") }
        b.sync()
        // B takes the page out of the folder, and A puts it in the folder's new space before that arrives.
        b.edit { $0.editSpace("One") { $0.folders?[0].bookmarkIDs.removeLast() } }
        a.clock = b.clock + 10
        a.sync(); a.syncLater()
        #expect(a.library.titles(inFolder: "F", of: "Two") == ["f", "new"])
        b.sync(); a.sync(); b.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f"], "\(n)")
            #expect(Set(mac.library.urls(in: "One")) == ["o", "new"], "\(n)")
        }
    }

    /// `folderRemoved`: the folder is removed there with the page it shows, not moved back.
    @Test(arguments: [false, true]) func aPageWaitingForAFolderThatIsMovedBackOrRemovedStays(folderRemoved: Bool) {
        let page = Sample.page("f")
        let (cloud, a, b) = twoMacs(oneAndTwo([BookmarkFolder(name: "F", bookmarkIDs: [page.id])], [page]))
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.edit { $0.pin(Sample.page("new"), inFolder: "F", of: "One") }
        // A sends the folder and its page, then reads B's new page, which waits; then A changes the folder again.
        a.send()
        b.send()
        a.fetch()
        #expect(a.library.titles(inFolder: "F", of: "Two") == ["f"])
        if folderRemoved {
            a.edit { $0.editSpace("Two") { $0.folders = []; $0.bookmarks.removeAll { $0.id == page.id } } }
        } else {
            a.edit { $0.moveFolder("F", from: "Two", to: "One") }
        }
        a.edit { $0.editSpace("Two") { $0.icon = "star" } }
        a.sync(); b.sync(); a.sync(); b.sync()
        #expect(cloud.records.values.filter { $0.type == SyncBody.pageType }.count == (folderRemoved ? 3 : 4))
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(Set(mac.library.urls(in: "One")) == (folderRemoved ? ["o", "new"] : ["o", "f", "new"]), "\(n)")
            #expect(mac.library.titles(inFolder: "F", of: "One") == (folderRemoved ? [] : ["f", "new"]), "\(n)")
        }
    }

    @Test func aPictureIconStaysOnAPageAndAFolderThatWaited() throws {
        let page = Sample.page("f"), folder = BookmarkFolder(name: "F", bookmarkIDs: [page.id])
        let (cloud, a, b) = twoMacs(oneAndTwo([folder, BookmarkFolder(name: "Inner", parentID: folder.id)], [page]))
        let picture = "image:\(UUID().uuidString).png", folderPicture = "image:\(UUID().uuidString).png"
        b.edit { $0.editSpace("One") { space in
            if let i = space.bookmarks.firstIndex(where: { $0.title == "f" }) { space.bookmarks[i].icon = picture }
            if let i = space.folders?.firstIndex(where: { $0.name == "Inner" }) { space.folders?[i].icon = folderPicture }
        } }
        // A moves the folder; B then renames the page and folds the folder inside, before that arrives.
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        b.clock = a.clock + 5
        b.edit { $0.editSpace("One") { space in
            if let i = space.bookmarks.firstIndex(where: { $0.title == "f" }) { space.bookmarks[i].title = "renamed" }
            if let i = space.folders?.firstIndex(where: { $0.name == "Inner" }) { space.folders?[i].isOpen = false }
        } }
        b.sync()
        a.clock = b.clock
        a.sync(); b.sync()
        #expect(b.library.space(named: "Two")?.folders?.map(\.name) == ["F"] && b.library.titles(inFolder: "F", of: "Two").isEmpty)
        // Zigzag quits on B while they wait.
        let again = FakeMac(cloud, b.library, clock: b.clock, state: try saved(b.session.state))
        a.syncLater(); again.sync()
        let two = again.library.space(named: "Two")
        #expect(again.library.titles(inFolder: "F", of: "Two") == ["renamed"])
        #expect(two?.bookmarks.first { $0.title == "renamed" }?.icon == picture)
        #expect(two?.folders?.first { $0.name == "Inner" }?.icon == folderPicture)
        #expect(again.session.state.waitingPictures.isEmpty)
        #expect(a.library.space(named: "Two")?.bookmarks.allSatisfy { $0.icon == nil } == true)
    }

    @Test func aFoldersSpaceIsItsOutermostFoldersAndALoopHasOne() {
        let ids = (0..<4).map { _ in UUID() }.sorted { $0.uuidString < $1.uuidString }
        let one = UUID(), two = UUID()
        func folder(_ space: UUID, in parent: UUID?) -> SyncFolder {
            SyncFolder(name: "", icon: nil, isOpen: true, space: space, parent: parent, position: "", live: nil)
        }
        #expect(SyncMapping.folderSpaces([ids[0]: folder(one, in: ids[1]), ids[1]: folder(one, in: ids[2]), ids[2]: folder(two, in: nil)])
            == [ids[0]: two, ids[1]: two, ids[2]: two])
        // Two folders each inside the other, and one inside them.
        #expect(SyncMapping.folderSpaces([ids[1]: folder(one, in: ids[2]), ids[2]: folder(two, in: ids[1]), ids[0]: folder(two, in: ids[2])])
            == [ids[0]: one, ids[1]: one, ids[2]: one])
        // Its folder isn't here: its own space.
        #expect(SyncMapping.folderSpaces([ids[0]: folder(one, in: ids[3])]) == [ids[0]: one])
    }

    @Test func aSplitReadBeforeItsPagesIsKept() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let before = cloud.changes(since: 0).token
        let left = Sample.page("left"), right = Sample.page("right")
        a.edit { $0.editSpace("Personal") { $0.bookmarks += [left, right]; $0.pinnedSplits = [PinnedSplit(left: left.id, right: right.id)] } }
        a.sync()
        let changes = cloud.changes(since: before)
        // B reads the space, with its new split, before the split's two pages.
        b.clock = a.clock + 5
        b.session.fetched(changes.records.filter { $0.name.hasPrefix("space.") }, deleted: [])
        b.session.fetchFinished()
        b.session.fetched(changes.records.filter { !$0.name.hasPrefix("space.") }, deleted: [])
        b.session.fetchFinished()
        b.sync(); a.sync(); b.sync()
        #expect(a.library.space(named: "Personal")?.pinnedSplits?.count == 1, "split lost on A")
        #expect(b.library.space(named: "Personal")?.pinnedSplits?.count == 1, "split lost on B")
    }

    @Test func aProfileRemovedElsewhereAndReadInPartsKeepsItsSpace() throws {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        let office = Sample.space("Office", [Sample.page("jira")])
        directory.assign(space: office.id, to: work.id)
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal"), office], directory: directory))
        let before = cloud.changes(since: 0).token
        a.edit { lib in var d = lib.contents.directory; d.remove(work.id); lib.contents.directory = d }
        a.sync()
        let changes = cloud.changes(since: before)
        // B reads the space's move to the first profile, then the profile's removal.
        b.session.fetched(changes.records, deleted: [])
        b.session.fetchFinished()
        b.session.fetched([], deleted: changes.deleted)
        b.session.fetchFinished()
        b.sync()
        let dir = b.library.contents.directory
        #expect(dir.profile(work.id) != nil)
        #expect(b.library.space(named: "Office").map { dir.profileID(ofSpace: $0.id) } == work.id)
    }

    @Test func aFavoriteRemovedOnPurposeDoesntComeBackWithItsProfileLater() {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        let chat = Sample.page("chat"), mail = Sample.page("mail")
        directory.assign(favorite: chat.id, to: work.id)
        directory.assign(favorite: mail.id, to: work.id)
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal")], favorites: [chat, mail], directory: directory))
        // The favorite removed on purpose, and synced; days later the profile.
        a.edit { $0.contents.favorites.removeAll { $0.id == chat.id } }
        a.sync(); b.sync()
        a.edit { $0.editSpace("Personal") { $0.name = "Home" } }
        a.sync(); b.sync()
        a.edit { lib in
            var d = lib.contents.directory
            d.remove(work.id)
            lib.contents.directory = d
            lib.contents.favorites.removeAll { $0.id == mail.id }
        }
        a.sync(); b.sync()
        #expect(b.library.contents.directory.profile(work.id) != nil)
        #expect(b.library.contents.favorites.map(\.id) == [mail.id])
    }

    @Test func twoFirstSyncsAtOnceAgreeHoweverLateOneReads() {
        var diverged = 0
        for _ in 0..<12 {
            let cloud = FakeCloud()
            let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x")])]))
            let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("y")])]))
            a.fetch(); b.fetch()
            a.send(); b.send()
            a.sync()
            // B reads A's copies only hours later.
            b.clock += 7200
            b.sync(); a.sync(); b.sync(); a.sync()
            b.edit { $0.contents.spaces[$0.contents.spaces.count - 1].bookmarks.append(Sample.page("later")) }
            b.sync(); a.sync()
            let aURLs = a.library.contents.spaces.flatMap(\.bookmarks).map(\.url.lastPathComponent).sorted()
            let bURLs = b.library.contents.spaces.flatMap(\.bookmarks).map(\.url.lastPathComponent).sorted()
            if aURLs != bURLs || a.library.spaceNames != b.library.spaceNames || a.library.spaceNames != ["Personal"] || aURLs != ["later", "x", "y"] {
                diverged += 1
            }
        }
        #expect(diverged == 0, "\(diverged) of 12 diverged")
    }

    @Test func aSecondMacJoiningNormallyKeepsItsOwnDuplicatePins() {
        var bad = 0
        for _ in 0..<12 {
            let cloud = FakeCloud()
            let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x", "mine")])]))
            a.sync()
            // B joins minutes later with two pins of one address (two accounts on one site).
            let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x", "account 1"), Sample.page("x", "account 2")])]), clock: a.clock + 300)
            b.sync()
            a.clock += 300
            a.sync(); b.sync(); a.sync(); b.sync()
            if a.library.titles(in: "Personal").count != 2 || b.library.titles(in: "Personal").count != 2 { bad += 1 }
        }
        #expect(bad == 0, "\(bad) of 12 lost a pin or diverged")
    }

    @Test func aRemovalAfterThisMacsOwnSaveIsntTakenForStale() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        let staleStart = a.clock
        a.clock += 60
        a.edit { $0.editSpace("Personal") { $0.bookmarks[1].title = "edited on A" } }
        a.sync(); b.sync()
        let before = cloud.changes(since: 0).token
        b.clock = a.clock + 3600
        b.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 1) } }
        b.sync()
        let removal = cloud.changes(since: before)
        // A fetch that started before A's own save brings B's later removal.
        a.clock = b.clock + 10
        a.session.fetched([], deleted: removal.deleted, startedAt: staleStart)
        a.session.fetchFinished()
        #expect(a.library.urls(in: "Personal") == ["a"])
    }

    @Test func aClockOnceAheadDoesntMakeLaterLaunchesRollbacks() throws {
        let (cloud, a, _) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        // The clock a day ahead once, then set right.
        a.host.libraryStamp = a.clock.addingTimeInterval(86400)
        a.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "while ahead" } }
        a.host.libraryStamp = a.clock
        a.clock += 1
        a.library.editSpace("Personal") { $0.bookmarks.append(Sample.page("just before quit")) }
        a.host.libraryStamp = a.clock
        let again = FakeMac(cloud, a.library, clock: a.clock + 60, state: try saved(a.session.state))
        again.host.libraryStamp = a.clock
        again.session.checkAfterLaunch()
        again.sync()
        #expect(again.library.urls(in: "Personal") == ["a", "just before quit"])
    }

    @Test func anEditFoundAtLaunchCountsFromWhenItWasMade() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        // Edited on A, and Zigzag quit before sync read it; Library.json saved then.
        a.clock += 1
        a.library.editSpace("Personal") { $0.bookmarks[0].title = "A, Monday" }
        let monday = a.clock
        let quit = try saved(a.session.state)
        b.clock = a.clock + 3600
        b.edit { $0.editSpace("Personal") { $0.bookmarks[0].title = "B, Tuesday" } }
        b.sync()
        let again = FakeMac(cloud, a.library, clock: b.clock + 86400, state: quit)
        again.host.libraryStamp = monday
        again.session.checkAfterLaunch()
        again.sync(); b.sync()
        #expect(again.library.titles(in: "Personal") == ["B, Tuesday"])
        #expect(b.library.titles(in: "Personal") == ["B, Tuesday"])
    }

    @Test func turningOnAfterTidyingUpWhileOffKeepsNewPinsAndRenames() throws {
        let (cloud, a, b) = manyPages()
        let off = try saved(ICloudSync.stateTurningOff(b.session.state))
        // While off: 15 of 40 pins removed, one renamed, two new ones pinned.
        var library = b.library
        library.editSpace("Personal") { s in
            s.bookmarks.removeLast(15)
            s.bookmarks[0].title = "renamed while off"
            s.bookmarks.append(contentsOf: [Sample.page("new 1"), Sample.page("new 2")])
        }
        let again = FakeMac(cloud, library, clock: b.clock + 86400, state: ICloudSync.stateTurningOn(saved: off))
        again.session.checkAfterLaunch()
        #expect(again.session.state.heldRemovals == 15)
        again.sync(); a.sync()
        let urls = again.library.urls(in: "Personal")
        #expect(urls.contains("new 1") && urls.contains("new 2"))
        #expect(again.library.titles(in: "Personal").first == "renamed while off")
        #expect(a.library.urls(in: "Personal").contains("new 1"))
        #expect(a.library.urls(in: "Personal").count == 42)
    }

    @Test func aHeldLaunchKeepsAPinPinnedJustBeforeQuit() throws {
        let (cloud, a, b) = manyPages()
        // A pin removed elsewhere since, still in an old copy.
        let gone = a.library.space(named: "Personal")!.bookmarks[3]
        b.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 3) } }
        b.sync(); a.sync()
        a.clock += 1
        a.library.editSpace("Personal") { s in
            s.bookmarks.removeLast(15)
            s.bookmarks.append(Sample.page("pinned last"))
            s.bookmarks.insert(gone, at: 3)
        }
        let again = FakeMac(cloud, a.library, clock: a.clock + 60, state: try saved(a.session.state))
        again.session.checkAfterLaunch()
        #expect(again.session.state.heldRemovals == 15)
        let urls = again.library.urls(in: "Personal")
        #expect(urls.contains("pinned last"))
        #expect(!urls.contains(gone.url.lastPathComponent))
        again.sync(); b.sync()
        #expect(b.library.urls(in: "Personal").contains("pinned last"))
        #expect(!b.library.urls(in: "Personal").contains(gone.url.lastPathComponent))
    }

    @Test func endingBeforeLibraryJsonIsSavedDoesntRemoveWhatJustArrived() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let onDisk = a.library
        let saved0 = a.clock
        b.edit { $0.editSpace("Personal") { $0.bookmarks.append(contentsOf: [Sample.page("n1"), Sample.page("n2"), Sample.page("n3")]) } }
        b.sync()
        a.clock += 10
        a.sync()
        #expect(a.library.urls(in: "Personal").count == 4)
        // Zigzag ended after State.json was saved, before Library.json was.
        let again = FakeMac(cloud, onDisk, clock: a.clock + 60, state: try saved(a.session.state))
        again.host.libraryStamp = saved0
        again.session.checkAfterLaunch()
        again.sync(); b.sync()
        #expect(b.library.urls(in: "Personal").count == 4)
        #expect(again.library.urls(in: "Personal").count == 4)
    }

    @Test func aMacRestoredFromABackupDoesntBringBackAPinRemovedSince() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        // A backup made while A was offline with an edit not yet sent.
        a.online = false
        a.edit { $0.editSpace("Personal") { $0.bookmarks[1].title = "edited offline" } }
        let backupState = try saved(a.session.state), backupLibrary = a.library
        a.online = true
        a.sync(); b.sync()
        // The page removed by hand a day later.
        a.clock += 86400
        a.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 1) } }
        a.sync(); b.sync()
        #expect(b.library.urls(in: "Personal") == ["a"])
        // The disk died; A comes back from the backup.
        let restored = FakeMac(cloud, backupLibrary, clock: a.clock + 86400, state: backupState)
        restored.session.checkAfterLaunch()
        restored.session.requeue()
        restored.sync(); b.sync()
        #expect(restored.library.urls(in: "Personal") == ["a"])
        #expect(b.library.urls(in: "Personal") == ["a"])
    }

    @Test func aSecondMacWaitsForTheFirstMacsClaimToBeComplete() throws {
        let cloud = FakeCloud()
        let pages = (0..<20).map { "p\($0)" }
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", pages.map { Sample.page($0) })]))
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", pages.map { Sample.page($0) })]))
        // Both find iCloud empty; A's claim is saved first, and B's refused.
        a.fetch(); b.fetch()
        #expect(a.saves == [SyncName.claim] && b.saves == [SyncName.claim])
        a.send(); b.send()
        #expect(a.session.state.merged && !b.session.state.merged)
        // A's library goes up in parts; B reads the first part and waits.
        let first = a.saves.filter { $0.hasPrefix("space.") } + a.saves.filter { $0.hasPrefix("page.") }.prefix(5)
        for name in first { if let up = a.session.upload(name) { cloud.save(up) } }
        b.sync()
        #expect(!b.session.state.merged)
        for _ in 0..<4 { a.sync(); b.sync() }
        #expect(b.session.state.merged)
        #expect(a.library.urls(in: "Personal").count == 20 && b.library.urls(in: "Personal").count == 20)
        #expect(cloud.records.keys.filter { $0.hasPrefix("page.") }.count == 20)
        #expect(cloud.records.keys.filter { $0.hasPrefix("space.") }.count == 1)
    }

    @Test func aFirstMacQuittingHalfwayLosesNothing() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])]))
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("z")])]))
        a.fetch(); b.fetch()
        a.send(); b.send()
        // A sends its space, then quits for a long while.
        for name in a.saves where name.hasPrefix("space.") { if let up = a.session.upload(name) { cloud.save(up) } }
        b.sync()
        #expect(!b.session.state.merged)
        b.clock += SyncSession.claimTimeout + 1
        b.sync()
        #expect(b.session.state.merged)
        for _ in 0..<3 { a.sync(); b.sync() }
        for mac in [a, b] {
            #expect(mac.library.spaceNames == ["Personal"])
            // Nothing lost; x may be there twice, as each Mac's.
            #expect(Set(mac.library.urls(in: "Personal")) == ["x", "y", "z"])
        }
        #expect(a.library.urls(in: "Personal").sorted() == b.library.urls(in: "Personal").sorted())
    }

    @Test func aPinSentDuringTheFullReadAfterTurningOnIsntTakenAsRemoved() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let off = try saved(ICloudSync.stateTurningOff(b.session.state))
        var library = b.library
        library.editSpace("Personal") { $0.bookmarks.append(Sample.page("pinned while off")) }
        let again = FakeMac(cloud, library, clock: b.clock + 3600, state: ICloudSync.stateTurningOn(saved: off))
        again.session.checkAfterLaunch()
        again.session.requeue()
        // The full read lists the zone in pages; this Mac's pin goes up between them.
        let started = again.clock
        let snapshot = cloud.changes(since: 0)
        again.session.fetched(snapshot.records, deleted: [], startedAt: started)
        again.session.updateState { $0.zoneToken = Data(String(snapshot.token).utf8) }
        again.clock += 1
        again.send()
        again.session.readAll(Set(snapshot.records.map(\.name)), startedAt: started)
        again.session.fetchFinished()
        // Right after the read, not only once a later fetch brought it back.
        #expect(again.library.urls(in: "Personal") == ["a", "pinned while off"])
        again.sync(); a.sync()
        #expect(again.library.urls(in: "Personal") == ["a", "pinned while off"])
        #expect(a.library.urls(in: "Personal") == ["a", "pinned while off"])
    }

    @Test func aLaterJoinerAfterARemovalMergesAtOnce() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", (0..<20).map { Sample.page("p\($0)") })]))
        a.sync()
        a.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 3) } }
        a.sync()
        let c = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("c-only")])]), clock: a.clock + 86400 * 14)
        c.sync()
        #expect(c.session.state.merged)
        #expect(c.library.urls(in: "Personal").count == 20)
        // The claim stays, complete, A's.
        let claim = try #require(cloud.records[SyncName.claim])
        #expect(try SyncBody.decoder().decode(SyncSession.SyncClaim.self, from: claim.payload).complete)
    }

    @Test func aLaterJoinerKeepsItsOwnDuplicatePin() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", (0..<5).map { Sample.page("p\($0)") })]))
        a.sync()
        a.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 3) } }
        a.sync()
        let c = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("p0"), Sample.page("p0"), Sample.page("c-only")])]), clock: a.clock + 86400)
        c.sync()
        #expect(c.session.state.merged)
        c.clock += SyncSession.claimTimeout + 1
        c.sync()
        for _ in 0..<3 { a.sync(); c.sync() }
        #expect(c.library.urls(in: "Personal").filter { $0 == "p0" }.count == 2)
        #expect(a.library.urls(in: "Personal").filter { $0 == "p0" }.count == 2)
    }

    @Test func aLaterJoinerWithoutARemovalKeepsItsDuplicatePin() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", (0..<5).map { Sample.page("p\($0)") })]))
        a.sync()
        let c = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("p0"), Sample.page("p0"), Sample.page("c-only")])]), clock: a.clock + 86400)
        c.sync()
        for _ in 0..<3 { a.sync(); c.sync() }
        #expect(c.session.state.merged && c.library.urls(in: "Personal").filter { $0 == "p0" }.count == 2)
    }

    @Test func aPinMovedSinceTheFirstSyncIsntMatchedWhereItWas() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("news"), Sample.page("gone")]), Sample.space("Work")]))
        a.sync()
        a.edit { lib in
            let news = lib.space(named: "Personal")!.bookmarks[0]
            lib.editSpace("Personal") { $0.bookmarks = [] }
            lib.editSpace("Work") { $0.bookmarks = [news] }
        }
        a.sync()
        let c = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("news")]), Sample.space("Work")]), clock: a.clock + 86400)
        c.sync()
        c.clock += SyncSession.claimTimeout + 1
        c.sync()
        for _ in 0..<3 { a.sync(); c.sync() }
        for mac in [a, c] {
            #expect(mac.library.urls(in: "Work") == ["news"] && mac.library.urls(in: "Personal") == ["news"])
        }
    }

    @Test func aPreferenceChangedWhileOffCountsFromWhenItChanged() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal")], settings: ["ReaderSize": .int(16), "DarkPages": .bool(false)]))
        let libSaved = b.clock
        let off = try saved(ICloudSync.stateTurningOff(b.session.state))
        // A changes both an hour later.
        a.clock = libSaved + 3600
        a.edit { $0.settings["ReaderSize"] = .int(20); $0.settings["DarkPages"] = .bool(true) }
        a.sync()
        // B, off, changed ReaderSize two hours later, and DarkPages half an hour after it was saved; Library.json not saved since.
        var library = b.library
        library.settings["ReaderSize"] = .int(24)
        library.settings["DarkPages"] = .bool(false)
        let again = FakeMac(cloud, library, clock: libSaved + 7200 + 60, state: ICloudSync.stateTurningOn(saved: off))
        again.host.libraryStamp = libSaved
        again.host.settingTimes = ["ReaderSize": libSaved + 7200, "DarkPages": libSaved + 1800]
        again.session.checkAfterLaunch()
        again.sync(); a.sync()
        for mac in [again, a] {
            #expect(mac.library.settings["ReaderSize"] == .int(24))
            #expect(mac.library.settings["DarkPages"] == .bool(true))
        }
        // Without a time noted, it counts from now, never from the library file's date.
        let (cloud2, c, d) = twoMacs(Sample.library([Sample.space("Personal")], settings: ["ReaderSize": .int(16)]))
        let saved2 = d.clock
        let off2 = try saved(ICloudSync.stateTurningOff(d.session.state))
        c.clock = saved2 + 3600
        c.edit { $0.settings["ReaderSize"] = .int(20) }
        c.sync()
        var library2 = d.library
        library2.settings["ReaderSize"] = .int(24)
        let again2 = FakeMac(cloud2, library2, clock: saved2 + 7200, state: ICloudSync.stateTurningOn(saved: off2))
        again2.host.libraryStamp = saved2
        again2.session.checkAfterLaunch()
        again2.sync(); c.sync()
        #expect(c.library.settings["ReaderSize"] == .int(24))
    }

    @Test func anUndoneUnpinSurvivesAHeldLaunch() throws {
        let (cloud, a, _) = manyPages()
        let x = a.library.space(named: "Personal")!.bookmarks[0]
        a.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 0) } }
        a.sync()
        // Undo puts it back (same ID), and an old copy lost 15 others, before sync read it; Library.json saved then.
        a.clock += 1
        a.library.editSpace("Personal") { s in s.bookmarks.insert(x, at: 0); s.bookmarks.removeLast(15) }
        let again = FakeMac(cloud, a.library, clock: a.clock + 60, state: try saved(a.session.state))
        again.host.libraryStamp = a.clock
        again.session.checkAfterLaunch()
        #expect(again.session.state.heldRemovals == 15)
        #expect(again.library.urls(in: "Personal").contains(x.url.lastPathComponent))
        again.sync()
        #expect(cloud.records[SyncName.page(x.id)] != nil)
        // Read as a re-add, it leaves the removed list.
        #expect(again.session.state.removed[SyncName.page(x.id)] == nil)
    }

    @Test func afterASendTheLineSaysLastSyncedWhateverIsHeld() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ICloudSync.status(afterSending: .syncing, merged: true, lastSynced: date) == .synced(date))
        #expect(ICloudSync.status(afterSending: .offline, merged: true, lastSynced: date) == .offline)
        #expect(ICloudSync.status(afterSending: .syncing, merged: false, lastSynced: date) == .syncing)
    }

    @Test func aRestoredMacSendingBeforeAnyFetchDoesntBringBackARemovedPin() throws {
        let (cloud, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        a.online = false
        a.edit { $0.editSpace("Personal") { $0.bookmarks[1].title = "edited offline" } }
        let backupState = try saved(a.session.state), backupLibrary = a.library
        let page = try #require(pageName(a, "b"))
        a.online = true
        a.sync(); b.sync()
        a.clock += 86400
        a.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 1) } }
        a.sync(); b.sync()
        // The restored Mac's engine sends its old edit, twice, before any fetch.
        let restored = FakeMac(cloud, backupLibrary, clock: a.clock + 86400, state: backupState)
        var asked = false
        restored.session.onNeedsFetch = { asked = true }
        restored.session.checkAfterLaunch()
        restored.session.requeue()
        restored.send()
        restored.session.requeue()
        restored.send()
        #expect(asked)
        #expect(cloud.records[page] == nil)
        restored.sync(); b.sync()
        #expect(restored.library.urls(in: "Personal") == ["a"])
        #expect(b.library.urls(in: "Personal") == ["a"])
        #expect(cloud.records[page] == nil)
    }

    @Test func aRemovalFromAMacWhoseClockRunsFastDoesntBeatALaterEdit() throws {
        let (_, a, b) = twoMacs(Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        b.clock = a.clock + 86400
        b.skew = 86400
        b.edit { $0.editSpace("Personal") { $0.bookmarks.remove(at: 1) } }
        a.clock += 60
        a.edit { $0.editSpace("Personal") { $0.bookmarks[1].title = "edited after" } }
        b.sync(); a.sync(); b.sync()
        #expect(a.library.titles(in: "Personal").contains("edited after"))
        #expect(b.library.titles(in: "Personal").contains("edited after"))
    }
}

// MARK: - The claim, stalled or taken over

extension SyncTests {
    private func claim(_ cloud: FakeCloud) -> SyncSession.SyncClaim? {
        cloud.records[SyncName.claim].flatMap { try? SyncBody.decoder().decode(SyncSession.SyncClaim.self, from: $0.payload) }
    }
    private func describe(_ n: String, _ m: FakeMac) -> String {
        "\(n): spaces \(m.library.spaceNames) personal \(m.library.contents.spaces.filter { $0.name == "Personal" }.map { $0.bookmarks.map(\.url.lastPathComponent) }) work \(m.library.contents.directory.all.filter { $0.name == "Work" }.count) favs \(m.library.contents.favorites.count) merged \(m.session.state.merged)"
    }

    /// The first Mac claims, then sleeps over 30 minutes before sending its library; the other takes the claim over.
    @Test func aStalledFirstMacsClaimIsTakenOverWithoutCopies() {
        let cloud = FakeCloud()
        var one = ProfileDirectory(), two = ProfileDirectory()
        _ = one.add(name: "Work"); _ = two.add(name: "Work")
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])], favorites: [Sample.page("mail")], directory: one))
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("z")])], favorites: [Sample.page("mail")], directory: two))
        a.fetch(); b.fetch()
        // Only A's claim goes up; A's library stays queued (lid closed).
        if let up = a.session.upload(SyncName.claim) { if case .saved(let r) = cloud.save(up) { a.session.saved([r]) } }
        b.send()
        b.clock += SyncSession.claimTimeout + 1
        b.sync()
        a.clock = b.clock
        for _ in 0..<4 { a.sync(); b.sync() }
        #expect(a.library.spaceNames == ["Personal"], "\(describe("a", a))")
        #expect(cloud.records.keys.filter { $0.hasPrefix("space.") }.count == 1)
        #expect(b.library.spaceNames == ["Personal"] && Set(a.library.urls(in: "Personal")) == ["x", "y", "z"])
        #expect(a.library.urls(in: "Personal").sorted() == b.library.urls(in: "Personal").sorted())
        #expect(claim(cloud)?.complete == true)
    }

    /// An old incomplete claim (a Mac that claimed and turned off), then two Macs at once.
    @Test func anOldIncompleteClaimStillKeepsTwoAtOnceApart() {
        let cloud = FakeCloud()
        let z = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x")])]))
        z.fetch()
        if let up = z.session.upload(SyncName.claim) { cloud.save(up) }
        let later = z.clock + 3600
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])]), clock: later)
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("y"), Sample.page("z")])]), clock: later)
        a.fetch(); b.fetch()
        a.send(); b.send()
        for _ in 0..<3 { a.sync(); b.sync() }
        #expect(a.library.spaceNames == ["Personal"], "\(describe("a", a))")
    }

    /// The first Mac turned off and on halfway through its first sync.
    @Test func aFirstMacTurnedOffAndOnHalfwayCompletesItsClaim() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", (0..<10).map { Sample.page("p\($0)") })]))
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("p0"), Sample.page("b")])]))
        a.fetch(); b.fetch(); a.send(); b.send()
        #expect(a.session.state.merged && a.session.state.claimed)
        for name in a.saves.filter({ $0.hasPrefix("space.") }) { if let up = a.session.upload(name) { cloud.save(up) } }
        let off = try saved(ICloudSync.stateTurningOff(a.session.state))
        let again = FakeMac(cloud, a.library, clock: a.clock + 60, state: ICloudSync.stateTurningOn(saved: off))
        again.session.checkAfterLaunch(); again.session.requeue()
        for _ in 0..<4 { again.sync() }
        b.clock = again.clock
        b.sync()
        #expect(claim(cloud)?.complete == true)
        #expect(b.session.state.merged)
    }

    /// The claim saved, and Zigzag quit before noting it.
    @Test func aClaimSavedJustBeforeAQuitIsCarriedOn() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", (0..<5).map { Sample.page("p\($0)") })]))
        a.fetch()
        if let up = a.session.upload(SyncName.claim) { cloud.save(up) }
        let state = ICloudSync.stateAtLaunch(saved: try saved(a.session.state), libraryWasRead: true)
        let again = FakeMac(cloud, a.library, clock: a.clock + 10, state: state)
        again.session.requeue()
        for _ in 0..<4 { again.sync() }
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("b")])]), clock: again.clock + 60)
        b.sync()
        #expect(claim(cloud)?.complete == true)
        #expect(b.session.state.merged)
    }

    /// The first Mac's State.json lost halfway through its first sync.
    @Test func aFirstMacThatLostItsStateConverges() throws {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", (0..<5).map { Sample.page("p\($0)") })]))
        a.fetch(); a.send()
        for name in a.saves.filter({ $0.hasPrefix("space.") }) + a.saves.filter({ $0.hasPrefix("page.") }).prefix(2) { if let up = a.session.upload(name) { cloud.save(up) } }
        let again = FakeMac(cloud, a.library, clock: a.clock + 10)
        again.sync()
        let waited = !again.session.state.merged
        again.clock += SyncSession.claimTimeout + 1
        for _ in 0..<3 { again.sync() }
        #expect(again.library.urls(in: "Personal").count == 5)
        #expect(cloud.records.keys.filter { $0.hasPrefix("page.") }.count == 5)
        #expect(claim(cloud)?.complete == true)
    }

    /// Three Macs at once.
    @Test func threeMacsAtOnceMakeNoCopies() {
        let cloud = FakeCloud()
        let macs = ["a", "b", "c"].map { n in FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page(n)])])) }
        for m in macs { m.fetch() }
        for m in macs { m.send() }
        for _ in 0..<3 { for m in macs { m.sync() } }
        for m in macs { m.clock += 60 }
        for _ in 0..<3 { for m in macs { m.sync() } }
        for m in macs { #expect(m.library.urls(in: "Personal").sorted() == ["a", "b", "c", "x"]) }
    }

    /// A waiting Mac whose clock runs 31 minutes ahead, while the first Mac's library is still going up.
    @Test func aWaitingMacWhoseClockRunsAheadStillWaits() {
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("y")])]))
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("x"), Sample.page("z")])]), clock: Date(timeIntervalSince1970: 1_800_000_000 + SyncSession.claimTimeout + 60))
        b.skew = SyncSession.claimTimeout + 60
        a.fetch(); b.fetch()
        if let up = a.session.upload(SyncName.claim) { if case .saved(let r) = cloud.save(up) { a.session.saved([r]) } }
        b.send()
        b.sync()
        for _ in 0..<3 { a.sync(); b.sync() }
        #expect(a.library.spaceNames == ["Personal"])
    }
}

// MARK: - Zigzag's own sync, on a stand-in for iCloud

extension SyncTests {
    /// An `ICloudSync` on `fake`, with settings and a State.json of its own (`state`, if it synced before); `done` turns
    /// it off and clears them. `host`: the library it syncs, `fake`'s unless given.
    private func makeSync(_ fake: FakeICloud, host: SyncHost? = nil, state: SyncState? = nil) -> (sync: ICloudSync, done: () -> Void) {
        let suite = "SyncTests.icloud.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("SyncTests-\(UUID().uuidString).json")
        if let state { SyncStateFile(url: file).saveNow(state) }
        let sync = ICloudSync(cloud: fake, host: host ?? fake.host, defaults: defaults, stateFile: file)
        sync.backUpFirst = { file }
        return (sync, {
            if sync.isOn { sync.turnOff() }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: file)
        })
    }

    /// Waits, a little at a time, for what `ICloudSync` does in its own tasks.
    private func settled(_ done: () -> Bool) async -> Bool {
        for _ in 0..<300 {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return done()
    }

    private func isSynced(_ sync: ICloudSync) -> Bool { if case .synced = sync.status { true } else { false } }

    private func pages(_ cloud: FakeCloud) -> [String] {
        cloud.records.values.filter { $0.type == SyncBody.pageType }.compactMap { record in
            if case .page(let page) = SyncBody.decode(type: record.type, payload: record.payload) { page.url.lastPathComponent } else { nil }
        }.sorted()
    }

    @Test func aPageThatShowsOnlyAsZigzagQuitsIsSavedInTheLibrary() throws {
        let library = Library.shared, before = library.snapshot
        defer { library.restore(before); library.flush() }
        // iCloud has a page in the folder that's still in One, where the folder was: it waits.
        let page = Sample.page("f"), waits = Sample.page("waits", "Waits \(UUID().uuidString)")
        let folder = BookmarkFolder(name: "F", bookmarkIDs: [page.id])
        let one = Sample.space("One", [Sample.page("o")]), two = Sample.space("Two", [Sample.page("t"), page], folders: [folder])
        var contents = library.contents
        contents.spaces += [one, two]
        library.replaceContents(contents)
        var state = SyncState()
        state.merged = true
        state.base = SyncMapping.export(AppSyncHost().read(), previous: [:], aliases: SyncAliases()).items
        state.base[SyncName.page(waits.id)] = SyncItem(.page(SyncPage(url: waits.url, title: waits.title, icon: nil, space: one.id, parent: folder.id, position: "i")),
                                                       modified: Date())
        let (sync, done) = makeSync(FakeICloud(FakeCloud(), library: Sample.library([])), host: AppSyncHost(), state: state)
        defer { done() }
        sync.turnOn()
        // The folder is removed here, and Zigzag quits before sync has looked.
        contents = library.contents
        if let i = contents.spaces.firstIndex(where: { $0.id == two.id }) {
            contents.spaces[i].folders = nil
            contents.spaces[i].bookmarks.removeAll { $0.id == page.id }
        }
        library.replaceContents(contents)
        #expect(library.bookmark(waits.id) == nil)
        sync.saveNow()
        #expect(library.spaceID(ofBookmark: waits.id) == one.id)
        #expect(try String(contentsOf: Paths.library, encoding: .utf8).contains(waits.title))
    }

    /// A Mac already syncing, and one that turns sync on from Settings.
    @Test func turningSyncOnAsksFirstThenBacksUpAndMerges() async throws {
        // The test host's own sync never reaches a real iCloud account.
        #expect(!CloudKitCloud().isEntitled)
        let cloud = FakeCloud()
        let other = FakeMac(cloud, Sample.library([Sample.space("Personal", [Sample.page("from iCloud")])]))
        other.sync()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("here")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let rows = SyncSettingsRows(sync: sync)
        window.contentView?.addSubview(rows.row)
        func sheet() -> ConfirmSheet? { window.contentView?.subviews.compactMap { $0 as? ConfirmSheet }.last }
        // Turned on, it asks first; Cancel leaves it off, and nothing touches iCloud.
        rows.toggle.isOn = true
        rows.toggle.onChange?(true)
        try #require(sheet()).debugCancel()
        #expect(!sync.isOn && !rows.toggle.isOn && sync.status == .off)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(fake.engines.isEmpty && pages(cloud) == ["from iCloud"])
        // Continue: the backup is saved before anything goes to iCloud, then the first sync merges.
        var cloudAtBackup: [String]?
        sync.backUpFirst = { cloudAtBackup = self.pages(cloud); return URL(fileURLWithPath: "/tmp/backup.zigzag") }
        rows.toggle.isOn = true
        rows.toggle.onChange?(true)
        try #require(sheet()).debugConfirm()
        #expect(sync.isOn && rows.toggle.isOn)
        #expect(cloudAtBackup == ["from iCloud"])
        #expect(await settled { isSynced(sync) }, "\(sync.status)")
        #expect(fake.host.library.urls(in: "Personal").sorted() == ["from iCloud", "here"])
        #expect(pages(cloud) == ["from iCloud", "here"])
        #expect(sync.hasCopy)
        other.sync()
        #expect(other.library.urls(in: "Personal").sorted() == ["from iCloud", "here"])
        // Without the backup it stays off, and says so.
        sync.turnOff()
        sync.backUpFirst = { nil }
        sync.turnOn()
        #expect(!sync.isOn && sync.status == .backupFailed)
    }

    @Test func turningSyncOffKeepsEverythingHereAndICloudsCopy() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        let records = cloud.records.mapValues(\.tag)
        let library = fake.host.library
        sync.turnOff()
        #expect(!sync.isOn && sync.status == .off && sync.hasCopy)
        // Changes here while off go nowhere.
        fake.host.library.editSpace("Personal") { $0.bookmarks.append(Sample.page("while off")) }
        try? await Task.sleep(for: .milliseconds(1200))
        #expect(cloud.records.mapValues(\.tag) == records)
        #expect(fake.host.library.urls(in: "Personal") == library.urls(in: "Personal") + ["while off"])
        // On again, it keeps what changed here and adds nothing twice.
        sync.turnOn()
        #expect(sync.isOn)
        #expect(await settled { pages(cloud).count == 3 })
        #expect(pages(cloud) == ["a", "b", "while off"])
    }

    /// Remove from iCloud on one Mac: iCloud's copy goes for every Mac, and the other Mac turns sync off too.
    @Test func syncDetailsSayWhatsInICloudWhatWaitsAndSyncNowFetches() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a"), Sample.page("b")])], favorites: [Sample.page("fav")]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        #expect(sync.details == SyncDetails())
        sync.turnOn()
        #expect(await settled { isSynced(sync) && sync.details.waiting == 0 })
        let details = sync.details
        #expect(details.inICloud == [.space: 1, .page: 2, .favorite: 1, .profile: 1])
        #expect(details.lastSynced != nil && details.refused == 0)
        let shown = SyncSettingsRows.describe(details)
        #expect(shown.title.contains(SyncKind.list(details.inICloud)))
        #expect(shown.detail.split(separator: "\n").count == 2)
        // Another Mac pins a page; Sync Now brings it here without a push.
        let other = FakeMac(cloud, Sample.library([Sample.space("Personal")]))
        other.sync()
        other.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("from the other Mac")) } }
        other.sync()
        sync.syncNow()
        #expect(await settled { fake.host.library.urls(in: "Personal").contains("from the other Mac") })
        #expect(await settled { sync.details.inICloud[.page] == 3 })
        #expect(SyncSettingsRows.describe(SyncDetails(waiting: 2, refused: 1)).detail.split(separator: "\n").count == 2)
    }

    /// iCloud's schema without the OpenTabs type yet (#646): the rest syncs, Settings says so plainly instead of iCloud's
    /// error, the log notes it once, and open tabs are tried again after a growing wait, going up once the type is there.
    @Test func aKindICloudDoesntHaveYetWaitsWhileTheRestSyncs() async throws {
        let cloud = FakeCloud()
        cloud.missingTypes = [SyncOpenTabs.type]
        var library = Sample.library([Sample.space("Personal", [Sample.page("a")])])
        library.choices.openTabs = true
        let space = library.contents.spaces[0].id
        library.openTabs = SyncTabsHere(spaces: [space: [SyncTab(id: UUID(), url: URL(string: "https://example.com/tab")!, title: "tab", modified: Date())]],
                                        ordered: [space: Date()])
        let fake = FakeICloud(cloud, library: library)
        let (sync, done) = makeSync(fake)
        defer { done() }
        var retries: [(delay: TimeInterval, run: @MainActor () -> Void)] = []
        sync.scheduleTypeRetry = { delay, work in retries.append((delay, work)); return {} }
        func noted() -> Int { sync.log.all.filter { $0.event.contains("not in iCloud's schema yet") }.count }
        func tabsInICloud() -> Bool { cloud.records.values.contains { $0.type == SyncOpenTabs.type } }
        sync.turnOn()
        #expect(await settled { isSynced(sync) && sync.missingTypes[SyncOpenTabs.type] != nil }, "\(sync.status)")
        #expect(pages(cloud) == ["a"] && !tabsInICloud())
        let line = SyncSettingsRows.describe(sync.status, hasCopy: true, notYet: Set(sync.missingTypes.keys))
        #expect(line.detail == SyncSettingsRows.describe(notYet: [SyncOpenTabs.type]))
        #expect(sync.details.refused == 0 && sync.details.waiting == 0)
        #expect(retries.map(\.delay) == [600] && noted() == 1)
        // Syncing again before the wait is over doesn't ask iCloud for open tabs again; the rest still goes up.
        let engine = try #require(fake.engines.last)
        let sentBefore = engine.sent
        sync.syncNow()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(engine.sent == sentBefore && retries.count == 1 && noted() == 1)
        // Still missing when tried again: a longer wait, nothing noted twice.
        retries[0].run()
        #expect(await settled { retries.count == 2 })
        #expect(retries[1].delay == 1200 && noted() == 1 && isSynced(sync))
        // The type deployed: open tabs go up on their own and the line says nothing more.
        cloud.missingTypes = []
        retries[1].run()
        #expect(await settled { tabsInICloud() && sync.missingTypes.isEmpty })
        #expect(SyncSettingsRows.describe(sync.status, hasCopy: true, notYet: Set(sync.missingTypes.keys)).detail.isEmpty)
        #expect(ICloudSync.typeRetryDelay(afterFailures: 20) == 6 * 3600)
    }

    @Test func iCloudsMissingTypeErrorIsToldApart() {
        let missing = CKError(.invalidArguments, userInfo: [NSLocalizedDescriptionKey: "Error saving record to server: Cannot create new type OpenTabs in production schema"])
        #expect(ICloudSync.isTypeMissing(missing))
        #expect(!ICloudSync.isTypeMissing(CKError(.invalidArguments)))
        #expect(!ICloudSync.isTypeMissing(CKError(.quotaExceeded, userInfo: [NSLocalizedDescriptionKey: "Cannot create new type"])))
    }

    @Test func theSyncLogKeepsTwoHundredStepsByKindNeverAddresses() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("secret-path", "Secret Title")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        let report = sync.report
        #expect(report.contains("Sync log, latest last"))
        #expect(report.contains("turned on") && report.contains("saved: ") && report.contains("1 page"))
        #expect(!report.contains("secret-path") && !report.contains("Secret Title") && !report.contains("example.com"))
        // Record IDs aren't kept either, only kinds.
        #expect(!sync.log.all.contains { entry in entry.event.contains("page.") || (entry.kinds ?? [:]).keys.contains { $0.contains(".") } })
        // The last 200, and they outlast a relaunch.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("SyncLog-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let log = SyncLog(url: file)
        for i in 0..<250 { log.note("step \(i)", ["page.\(UUID().uuidString)", "settings"]) }
        log.saveNow()
        let again = SyncLog(url: file)
        #expect(again.all.count == SyncLog.keep)
        #expect(again.all.first?.event == "step 50" && again.all.last?.kinds == ["page": 1, "settings": 1])
        #expect(again.lines.last?.hasSuffix("step 249: 1 page, 1 settings") == true)
    }

    @Test func theSyncLogLeavesOutRoutineSyncingAndSynced() {
        #expect(ICloudSync.statusToLog(.syncing, after: "synced") == nil)
        #expect(ICloudSync.statusToLog(.synced(nil), after: "synced") == nil)
        #expect(ICloudSync.statusToLog(.offline, after: "synced") == "can't reach iCloud")
        #expect(ICloudSync.statusToLog(.synced(nil), after: "can't reach iCloud") == "synced")
        #expect(ICloudSync.statusToLog(.synced(nil), after: nil) == "synced")
    }

    @Test func removeFromICloudRemovesItForEveryMacAndBothKeepTheirOwn() async throws {
        let cloud = FakeCloud()
        let fakeA = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let fakeB = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("b")])]))
        let (a, doneA) = makeSync(fakeA), (b, doneB) = makeSync(fakeB)
        defer { doneA(); doneB() }
        a.turnOn()
        #expect(await settled { isSynced(a) })
        b.turnOn()
        #expect(await settled { isSynced(b) })
        await a.catchUp()
        #expect(fakeA.host.library.urls(in: "Personal").sorted() == ["a", "b"])
        #expect(await a.removeFromICloud())
        #expect(cloud.records.isEmpty && cloud.zoneRemoved)
        #expect(!a.isOn && !a.hasCopy && a.status == .off)
        #expect(fakeA.host.library.urls(in: "Personal").sorted() == ["a", "b"])
        // The other Mac finds it gone at its next catch-up: sync turns off there and says so; it keeps everything.
        await b.catchUp()
        #expect(await settled { !b.isOn }, "\(b.status)")
        #expect(b.status == .removedElsewhere && !b.hasCopy)
        #expect(fakeB.host.library.urls(in: "Personal").sorted() == ["a", "b"])
        // Nothing made the zone again.
        #expect(cloud.records.isEmpty && cloud.zoneRemoved)
        // Turned on again here, it merges afresh as a first sync, nothing twice.
        a.turnOn()
        #expect(await settled { isSynced(a) && !cloud.records.isEmpty })
        #expect(pages(cloud) == ["a", "b"])
    }

    /// A full iCloud can still be read, so each try reads and is then refused: the waits double all the same, and the
    /// line keeps saying it's full until what waited has gone up.
    @Test func aFullICloudWaitsLongerEachTimeAndSaysSoUntilThereIsRoom() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        let waits = Waits()
        sync.retry.jitter = { 1 }
        sync.retry.schedule = { [waits] delay, work in
            waits.delays.append(delay)
            waits.pending = work
            return { [weak waits] in waits?.pending = nil }
        }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        #expect(waits.delays.isEmpty)

        cloud.isFull = true
        let engine = try #require(fake.engines.last)
        fake.host.library.editSpace("Personal") { $0.bookmarks.append(Sample.page("b")) }
        engine.session.localChanged()
        for _ in 0..<3 {
            await sync.catchUp()
            #expect(sync.status == .full)
        }
        #expect(waits.delays == [30, 60, 120])
        #expect(sync.details.refused == 1 && sync.details.waiting == 1)

        // Taken back here, it's no longer refused.
        fake.host.library.editSpace("Personal") { $0.bookmarks.removeLast() }
        engine.session.localChanged()
        #expect(sync.details.refused == 0)
        fake.host.library.editSpace("Personal") { $0.bookmarks.append(Sample.page("c")) }
        engine.session.localChanged()

        // Room made: the next try goes through, and only then is it synced.
        cloud.isFull = false
        await sync.catchUp()
        #expect(isSynced(sync), "\(sync.status)")
        #expect(pages(cloud) == ["a", "c"])
        #expect(!sync.retry.isWaiting && sync.retry.failures == 0)
    }

    /// CKSyncEngine says a fetch ended whether iCloud answered or not: one it didn't isn't a sync, and leaves what was
    /// said before.
    @Test func aFetchICloudNeverAnswersIsntASync() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        let engine = try #require(fake.engines.last), last = sync.details.lastSynced
        #expect(last != nil)
        engine.fetchUnanswered()
        #expect(sync.status == .synced(last) && sync.details.lastSynced == last)
        engine.failing = 1
        await sync.catchUp()
        #expect(sync.status == .offline)
        engine.fetchUnanswered()
        #expect(sync.status == .offline && sync.details.lastSynced == last)
        #expect(sync.retry.failures == 1 && sync.retry.isWaiting)
        await sync.catchUp()
        #expect(isSynced(sync) && !sync.retry.isWaiting)
        #expect(sync.details.lastSynced != last)
    }

    /// Turned off while iCloud is still being asked about the account: its answer, or its failure, says nothing any more.
    @Test func turningSyncOffWhileItConnectsLeavesNothingBehind() async throws {
        for answer in [CKAccountStatus.noAccount, .couldNotDetermine, nil] {
            let fake = FakeICloud(FakeCloud(), library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
            let (sync, done) = makeSync(fake)
            defer { done() }
            var asked = false
            fake.whileAsked = {
                sync.turnOff()
                asked = true
                if answer == nil { throw CKError(.networkUnavailable) }
            }
            if let answer { fake.status = answer }
            sync.turnOn()
            #expect(await settled { asked })
            try await Task.sleep(for: .milliseconds(50))
            #expect(!sync.isOn && sync.status == .off, "\(sync.status)")
            #expect(!sync.retry.isWaiting)
        }
    }

    /// iCloud busy or out of reach: the library is still there, so sync and its Remove from iCloud… button stay as
    /// they were, on or off. One already gone counts as removed.
    @Test func aRemovalICloudRefusesLeavesSyncAsItWas() async throws {
        let cloud = FakeCloud()
        let fake = FakeICloud(cloud, library: Sample.library([Sample.space("Personal", [Sample.page("a")])]))
        let (sync, done) = makeSync(fake)
        defer { done() }
        sync.turnOn()
        #expect(await settled { isSynced(sync) })
        fake.removeError = CKError(.zoneBusy)
        #expect(!(await sync.removeFromICloud()))
        #expect(sync.isOn && sync.hasCopy && !cloud.records.isEmpty)
        #expect(await settled { isSynced(sync) }, "\(sync.status)")

        sync.turnOff()
        fake.removeError = CKError(.networkUnavailable)
        #expect(!(await sync.removeFromICloud()))
        #expect(!sync.isOn && sync.hasCopy && sync.status == .off)
        #expect(SyncSettingsRows.describe(sync.status, hasCopy: sync.hasCopy).action != nil)

        fake.removeError = CKError(.userDeletedZone)
        #expect(await sync.removeFromICloud())
        #expect(!sync.hasCopy)
        #expect(ICloudSync.notRemovedText(CKError(.notAuthenticated)) != ICloudSync.notRemovedText(CKError(.zoneBusy)))
    }
}

// MARK: - Folders thousands deep (#941)

/// Sync's folder walks without recursion and in linear time give what the old ones gave, on random libraries with deep
/// chains, loops, missing parents and doubled ids, and a chain twenty thousand deep goes through quickly (#941).
extension SyncTests {
    private struct Roll {
        var seed: UInt64
        mutating func callAsFunction(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
    }

    /// Ids in a chain mostly, some parents gone, some loops, some the folder itself.
    private static func parents(_ ids: [UUID], _ roll: inout Roll) -> [UUID?] {
        ids.indices.map { i in
            switch roll(12) {
            case 0: nil
            case 1: UUID()
            case 2: ids[i]
            case 3, 4: ids[roll(ids.count)]
            default: i > 0 ? ids[i - 1] : nil
            }
        }
    }

    @Test func waitingWithAStackMatchesTheRecursiveOne() {
        var roll = Roll(seed: 941)
        for _ in 0..<300 {
            let spaces = (0..<1 + roll(3)).map { _ in UUID() }, profile = UUID()
            let folders = (0..<(roll(4) == 0 ? 40 + roll(120) : roll(12))).map { _ in UUID() }
            let parents = Self.parents(folders, &roll)
            var items: [String: SyncItem] = [:]
            let date = Date(timeIntervalSince1970: 1_800_000_000)
            for space in spaces where roll(5) > 0 {
                let look = SpaceInfo(name: "S", color: .sky)
                items[SyncName.space(space)] = SyncItem(.space(SyncSpace(look: look, profile: roll(3) == 0 ? profile : Profile.defaultID, position: "i", splits: [])), modified: date)
            }
            if roll(2) == 0 { items[SyncName.profile(profile)] = SyncItem(.profile(SyncProfile(name: "P", color: nil, position: "i", favoriteSplits: [])), modified: date) }
            for (i, id) in folders.enumerated() {
                if roll(15) == 0 { items[SyncName.folder(id)] = SyncItem(type: "Newer", payload: Data("{}".utf8), modified: date); continue }
                let space = roll(10) == 0 ? UUID() : spaces[roll(spaces.count)]
                items[SyncName.folder(id)] = SyncItem(.folder(SyncFolder(name: "F", icon: nil, isOpen: true, space: space, parent: parents[i], position: "i", live: nil)), modified: date)
            }
            for _ in 0..<roll(10) {
                let parent = folders.isEmpty || roll(4) == 0 ? nil : folders[roll(folders.count)]
                items[SyncName.page(UUID())] = SyncItem(.page(SyncPage(url: URL(string: "https://example.com")!, title: "P", icon: nil, space: spaces[roll(spaces.count)],
                                                                       parent: parent, position: "i")), modified: date)
            }
            let names = Array(items.keys) + folders.map(SyncName.folder) + spaces.map(SyncName.space) + [SyncName.profile(profile)]
            func some() -> Set<String> { Set((0..<roll(6)).map { _ in names[roll(names.count)] }) }
            let unsent = some(), kept = some(), gone = some()
            #expect(SyncMapping.waiting(items, unsent: unsent, kept: kept, gone: gone) == Self.recursiveWaiting(items, unsent: unsent, kept: kept, gone: gone))
        }
    }

    @Test func groupedLevelsMatchTheSearchedOnes() {
        var roll = Roll(seed: 9410)
        for _ in 0..<300 {
            var pages = (0..<roll(30)).map { _ in UUID() }
            for _ in 0..<roll(3) where !pages.isEmpty { pages.append(pages[roll(pages.count)]) }
            var ids = (0..<(roll(4) == 0 ? 40 + roll(120) : roll(14))).map { _ in UUID() }
            for _ in 0..<roll(3) where ids.count > 1 { ids[roll(ids.count)] = ids[roll(ids.count)] }
            let parents = Self.parents(ids, &roll)
            let folders = ids.indices.map { i in
                BookmarkFolder(id: ids[i], name: "\(i)", bookmarkIDs: (0..<roll(4)).compactMap { _ in pages.isEmpty || roll(6) == 0 ? UUID() : pages[roll(pages.count)] },
                               parentID: parents[i])
            }
            let live = Set(pages.filter { _ in roll(8) == 0 })
            let new = SyncMapping.levels(pages: pages, folders: folders, live: live), old = Self.searchedLevels(pages: pages, folders: folders, live: live)
            #expect(new.map(\.parent) == old.map(\.parent))
            #expect(new.map { $0.units.map { "\($0.at) \($0.order) \($0.id) \($0.folder)" } } == old.map { $0.units.map { "\($0.at) \($0.order) \($0.id) \($0.folder)" } })
        }
    }

    @Test func linearLoopCutMatchesTheWalkUpEachTime() {
        var roll = Roll(seed: 94100)
        for _ in 0..<300 {
            let ids = (0..<(roll(4) == 0 ? 40 + roll(160) : 1 + roll(14))).map { _ in UUID() }
            let parents = Self.parents(ids, &roll)
            var tree: [UUID?: [SyncMapping.Child]] = [:]
            for (i, id) in ids.enumerated() {
                let parent = parents[i].flatMap { p in ids.contains(p) && p != id ? p : nil }
                tree[parent, default: []].append((String(roll(5)), id, true))
            }
            var new = tree, old = [UUID(): tree]
            SyncMapping.cutLoops(&new)
            Self.walkedCutLoops(&old)
            let before = old.values.first!
            #expect(Set(new.keys) == Set(before.keys))
            for (parent, list) in new { #expect(list.map { "\($0.key) \($0.id)" } == before[parent]?.map { "\($0.key) \($0.id)" }) }
        }
    }

    @Test func builtWithAStackMatchesTheRecursiveBuild() {
        var roll = Roll(seed: 941_000)
        for _ in 0..<300 {
            let ids = (0..<(roll(4) == 0 ? 40 + roll(120) : roll(14))).map { _ in UUID() }
            let parents = Self.parents(ids, &roll)
            var tree: [UUID?: [SyncMapping.Child]] = [:]
            var folderRecords: [UUID: SyncFolder] = [:], pageRecords: [UUID: SyncPage] = [:]
            var oldFolders: [UUID: BookmarkFolder] = [:], oldPages: [UUID: Bookmark] = [:]
            let source = LiveSource.feed(URL(string: "https://example.com/feed")!)
            for (i, id) in ids.enumerated() {
                let parent = parents[i].flatMap { p in ids.contains(p) && p != id ? p : nil }
                tree[parent, default: []].append((String(roll(4)), id, true))
                let isLive = roll(8) == 0
                folderRecords[id] = SyncFolder(name: "\(i)", icon: roll(3) == 0 ? "star" : nil, isOpen: roll(2) == 0, space: UUID(), parent: parent, position: "",
                                               live: isLive ? SyncFolder.Live(source: source, limit: 10, namedByFeed: false) : nil)
                if roll(2) == 0 {
                    var here = BookmarkFolder(id: id, name: "old", isOpen: roll(2) == 0)
                    here.icon = roll(2) == 0 ? "\(PageImageIcon.prefix)x" : nil
                    here.tucked = roll(2) == 0 ? [UUID()] : nil
                    if isLive {
                        let kept = Bookmark(url: URL(string: "https://example.com/kept\(i)")!, title: "K")
                        oldPages[kept.id] = kept
                        here.bookmarkIDs = [kept.id, UUID()]
                        here.live = LiveFolder(source: roll(3) == 0 ? .feed(URL(string: "https://example.org")!) : source,
                                               items: [LiveItem(key: "k", url: kept.url, title: "K", bookmarkID: kept.id)])
                    }
                    oldFolders[id] = here
                }
            }
            var cut = [UUID(): tree]
            Self.walkedCutLoops(&cut)
            tree = cut.values.first!
            for p in 0..<roll(30) {
                let id = UUID(), parent = ids.isEmpty || roll(4) == 0 ? nil : ids[roll(ids.count)]
                tree[parent, default: []].append((String(roll(4)), id, false))
                pageRecords[id] = SyncPage(url: URL(string: "https://example.com/\(p)")!, title: "\(p)", icon: nil, space: UUID(), parent: parent, position: "", tile: roll(3) == 0 ? true : nil)
                if roll(3) == 0 { oldPages[id] = Bookmark(id: id, url: pageRecords[id]!.url, title: "old", icon: "\(PageImageIcon.prefix)y") }
            }
            let new = SyncMapping.built(tree, folders: folderRecords, pages: pageRecords, oldFolders: oldFolders, oldPages: oldPages, aliases: SyncAliases())
            let old = Self.recursiveBuilt(tree, folders: folderRecords, pages: pageRecords, oldFolders: oldFolders, oldPages: oldPages, aliases: SyncAliases())
            #expect(new.pages == old.pages)
            #expect(new.folders == old.folders)
        }
    }

    /// Pinned folders twenty thousand deep go to iCloud and come back nested as they were, at once.
    @Test func aChainTwentyThousandDeepSyncsQuickly() {
        let depth = 20_000
        var chain = (0..<depth).map { BookmarkFolder(name: "\($0)") }
        for f in 1..<depth { chain[f].parentID = chain[f - 1].id }
        let page = Sample.page("deep")
        chain[depth - 1].bookmarkIDs = [page.id]
        let library = Sample.library([Sample.space("Deep", [page], folders: chain)])
        let started = Date()
        let export = SyncMapping.export(library, previous: [:], aliases: SyncAliases())
        let applied = SyncMapping.apply(export.items, onto: Sample.library([Sample.space("Home")]), aliases: SyncAliases()).library
        #expect(Date().timeIntervalSince(started) < 20)
        let folders = applied.space(named: "Deep")?.folders ?? []
        #expect(folders.count == depth)
        #expect(folders.filter { $0.parentID != nil }.count == depth - 1)
        #expect(applied.titles(in: "Deep") == ["deep"])
    }

    /// `SyncMapping.waiting` as it was before it walked parents with a stack (#941), word for word.
    private static func recursiveWaiting(_ items: [String: SyncItem], unsent: Set<String>, kept: Set<String> = [], gone: Set<String> = []) -> Set<String> {
        var memo: [String: Bool] = [:]
        func parents(_ body: SyncBody) -> [String] {
            switch body {
            case .page(let p): [SyncName.space(p.space)] + (p.parent.map { [SyncName.folder($0)] } ?? [])
            case .folder(let f): [SyncName.space(f.space)] + (f.parent.map { [SyncName.folder($0)] } ?? [])
            case .space(let s): s.profile == Profile.defaultID ? [] : [SyncName.profile(s.profile)]
            case .favorite(let f): f.profile == Profile.defaultID ? [] : [SyncName.profile(f.profile)]
            default: []
            }
        }
        func waits(_ name: String) -> Bool {
            if let known = memo[name] { return known }
            guard let item = items[name] else { return false }
            // A loop reads as placed; apply untangles it.
            memo[name] = false
            var result = false
            let space: UUID? = switch item.body {
            case .page(let p): p.space
            case .folder(let f): f.space
            default: nil
            }
            for parent in parents(item.body) where !kept.contains(parent) {
                guard let record = items[parent] else {
                    if !unsent.contains(name), !gone.contains(parent) || gone.contains(name) { result = true }
                    continue
                }
                if case .unknown = record.body { result = true; continue }
                // Its folder there, but in another space: one of the two moved, and the other hasn't arrived yet.
                if case .folder(let folder) = record.body, let space, folder.space != space, !unsent.contains(name) { result = true; continue }
                if waits(parent), !unsent.contains(name) { result = true }
            }
            memo[name] = result
            return result
        }
        return Set(items.keys.filter(waits))
    }

    /// Export's levels as they were worked out before they were grouped (#941), word for word but for the records.
    private static func searchedLevels(pages ids: [UUID], folders: [BookmarkFolder], live livePages: Set<UUID>) -> [(parent: UUID?, units: [SyncMapping.Unit])] {
        var result: [(parent: UUID?, units: [SyncMapping.Unit])] = []
        let index = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var folderOf: [UUID: UUID] = [:]
        for folder in folders { for id in folder.bookmarkIDs where folderOf[id] == nil { folderOf[id] = folder.id } }
        var firstAt: [UUID: Int] = [:]
        func first(_ id: UUID) -> Int {
            if let known = firstAt[id] { return known }
            firstAt[id] = -1
            let own = folders.first { $0.id == id }?.bookmarkIDs.compactMap { index[$0] } ?? []
            let inner = folders.children(of: id).map { first($0.id) }.filter { $0 >= 0 }
            let at = (own + inner).min() ?? -1
            firstAt[id] = at
            return at
        }
        let known = Set(folders.map(\.id))
        for parent in [nil] + folders.map(\.id) as [UUID?] {
            var units: [(at: Int, order: Int, id: UUID, folder: Bool)] = []
            for (i, id) in ids.enumerated() where folderOf[id] == parent && !livePages.contains(id) { units.append((i, i, id, false)) }
            for (i, folder) in folders.enumerated() where (folder.parentID.flatMap { known.contains($0) ? $0 : nil }) == parent {
                units.append((first(folder.id), ids.count + i, folder.id, true))
            }
            guard !units.isEmpty else { continue }
            units.sort { ($0.at, $0.order) < ($1.at, $1.order) }
            result.append((parent, units))
        }
        return result
    }

    /// Apply's loop check as it was before it ran in linear time (#941), word for word.
    private static func walkedCutLoops(_ children: inout [UUID: [UUID?: [SyncMapping.Child]]]) {
        // A folder inside its own subfolders goes to the top of its space.
        func loops(_ id: UUID, in s: UUID) -> Bool {
            var seen: Set<UUID> = [id], current = id
            while let p = parentOf(current, in: s) { if !seen.insert(p).inserted { return true }; current = p }
            return false
        }
        func parentOf(_ id: UUID, in s: UUID) -> UUID? {
            children[s]?.first { $0.value.contains { $0.id == id } }?.key ?? nil
        }
        for s in children.keys {
            for (parent, list) in children[s] ?? [:] where parent != nil {
                for unit in list where unit.folder && loops(unit.id, in: s) {
                    children[s]?[parent]?.removeAll { $0.id == unit.id }
                    children[s]?[nil, default: []].append(unit)
                }
            }
        }
    }

    /// Apply's build of a space as it was before it walked levels with a stack (#941), word for word.
    private static func recursiveBuilt(_ tree: [UUID?: [SyncMapping.Child]], folders folderRecords: [UUID: SyncFolder], pages pageRecords: [UUID: SyncPage],
                                       oldFolders: [UUID: BookmarkFolder], oldPages: [UUID: Bookmark], aliases: SyncAliases) -> (pages: [Bookmark], folders: [BookmarkFolder]) {
        func keptIcon(_ synced: String?, local: String?) -> String? { SyncMapping.keptIcon(synced, local: local) }
        var list: [Bookmark] = []
        var made: [BookmarkFolder] = []
        func emit(_ parent: UUID?) {
            for unit in SyncOrder.sorted(tree[parent] ?? [], key: { $0.key }, id: { aliases.server($0.id) }) {
                if unit.folder, let record = folderRecords[unit.id] {
                    let here = oldFolders[unit.id]
                    var folder = BookmarkFolder(id: unit.id, name: record.name)
                    folder.icon = keptIcon(record.icon, local: here?.icon)
                    folder.isOpen = record.isOpen
                    folder.parentID = parent
                    folder.groupID = here?.groupID
                    folder.tucked = !record.isOpen && here?.isOpen == false ? here?.tucked : nil
                    // Its place comes from the synced order, just before the next page, so an empty folder keeps
                    // it too. The place itself isn't synced: it counts this Mac's pages.
                    folder.rank = Double(list.count) - 0.5 + Double(made.count + 1) * 0.000_001
                    if let live = record.live {
                        let kept = here?.live.flatMap { $0.source == live.source ? $0.items : nil } ?? []
                        folder.live = LiveFolder(source: live.source, limit: live.limit, namedByFeed: live.namedByFeed, items: kept)
                        // Its fetched pages stay as they were here.
                        let own = here?.bookmarkIDs.compactMap { oldPages[$0] }.filter { id in kept.contains { $0.bookmarkID == id.id } } ?? []
                        list.append(contentsOf: own)
                        folder.bookmarkIDs = own.map(\.id)
                        made.append(folder)
                    } else {
                        made.append(folder)
                        emit(unit.id)
                    }
                } else if let record = pageRecords[unit.id] {
                    list.append(Bookmark(id: unit.id, url: record.url, title: record.title, icon: keptIcon(record.icon, local: oldPages[unit.id]?.icon), tile: record.tile))
                    if let parent, let f = made.firstIndex(where: { $0.id == parent }) { made[f].bookmarkIDs.append(unit.id) }
                }
            }
        }
        emit(nil)
        return (list, made)
    }
}

// MARK: - The first sync with folders thousands deep (#961)

/// The first sync's merge, with folder depths worked out once and iCloud's folders looked up by place, gives what the
/// walk and search per folder gave, on random libraries with deep chains, loops, missing parents, doubled ids, names
/// alike and several spaces, and a chain twenty thousand deep merges quickly (#961).
extension SyncTests {
    @Test func depthsWorkedOutOnceMatchTheWalkUp() {
        var roll = Roll(seed: 961)
        for _ in 0..<300 {
            var ids = (0..<(roll(4) == 0 ? 40 + roll(160) : 1 + roll(14))).map { _ in UUID() }
            for _ in 0..<roll(3) where ids.count > 1 { ids[roll(ids.count)] = ids[roll(ids.count)] }
            let parents = Self.parents(ids, &roll)
            let parentOf = Dictionary(ids.indices.map { (ids[$0], parents[$0]) }, uniquingKeysWith: { a, _ in a })
            let depths = FolderDepths.of(parentOf)
            let asked = ids + parents.compactMap { $0 } + [UUID()]
            for id in asked { #expect((depths[id] ?? 0) == Self.walkedDepth(parentOf, id)) }
        }
    }

    @Test func theFirstMergeMatchesTheWalkedOne() {
        var roll = Roll(seed: 9_610)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var clashed = 0
        for round in 0..<300 {
            let spaces = (0..<4).map { _ in UUID() }, folders = (0..<200).map { _ in UUID() }, pages = (0..<30).map { _ in UUID() }
            let mine = Self.randomLibrary(&roll, spaces: spaces, folders: folders, pages: pages)
            var server = SyncMapping.export(Self.randomLibrary(&roll, spaces: spaces, folders: folders, pages: pages), previous: [:], aliases: SyncAliases(), now: now).items
            // Folders alike in one place, to match by name in turn.
            let serverSpaces = server.keys.filter { $0.hasPrefix("space.") }.compactMap(SyncName.id)
            let serverFolders = server.keys.filter { $0.hasPrefix("folder.") }.compactMap(SyncName.id)
            for _ in 0..<(round % 3 == 0 ? roll(40) : 0) where !serverSpaces.isEmpty {
                let parent = serverFolders.isEmpty || roll(3) == 0 ? nil : serverFolders[roll(serverFolders.count)]
                let folder = SyncFolder(name: ["F", "f ", "G"][roll(3)], icon: nil, isOpen: true, space: serverSpaces[roll(serverSpaces.count)], parent: parent,
                                        position: String(roll(5)), live: nil)
                server[SyncName.folder(UUID())] = SyncItem(.folder(folder), modified: now)
            }
            var previous = SyncAliases()
            for _ in 0..<roll(4) { previous.link(local: folders[roll(folders.count)], server: roll(2) == 0 ? folders[roll(folders.count)] : UUID()) }
            let new = SyncMerge.merge(local: mine, server: server, previous: previous, now: now)
            // The merge from before #961, which #961's own comparison held equal to the one #962 changed.
            let old = WalkedSyncMerge.merge(local: mine, server: server, previous: previous, now: now)
            // The clash (#962): a record iCloud has under this Mac's own ID went to another item's match. The new
            // merge keeps it for that item; every other merge comes out exactly as before.
            let local = SyncMapping.export(mine, previous: [:], aliases: SyncAliases(), now: now).items.keys
            let sameID = local.compactMap { name in server[name] == nil ? nil : SyncName.id(name) }
            if sameID.contains(where: { old.aliases.local($0) != $0 || old.aliases.server($0) != $0 }) {
                clashed += 1
                for id in sameID { #expect(new.aliases.server(id) == id && new.aliases.local(id) == id) }
                // Nothing of iCloud's is dropped, each item here has a record of its own, and the new ones are counted.
                #expect(Set(server.keys).isSubset(of: new.items.keys))
                let targets: [String] = local.compactMap { name in
                    let kind = String(name.prefix { $0 != "." })
                    guard ["profile", "space", "folder", "page", "favorite"].contains(kind), let id = SyncName.id(name) else { return nil }
                    return "\(kind).\(new.aliases.server(id).uuidString)"
                }
                #expect(targets.allSatisfy { new.items[$0] != nil })
                #expect(Set(targets).count == targets.count)
                #expect(new.added == targets.filter { server[$0] == nil }.count)
                continue
            }
            #expect(new.aliases == old.aliases)
            #expect(new.added == old.added)
            let differing = Set(new.items.keys).union(old.items.keys).filter { new.items[$0] != old.items[$0] }
            #expect(differing.isEmpty, "\(round) \(differing.sorted())")
        }
        // Both kinds of round come up.
        #expect(clashed > 0 && clashed * 4 < 300)
    }

    /// A folder iCloud has under its own ID keeps that record when another folder here has its name and place, or had
    /// it matched before, and the merge comes out the same whatever order it reads in (#962).
    @Test func aFolderWithTheSameIDKeepsItsRecordWhateverTheOrder() {
        var roll = Roll(seed: 962)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var clashedBefore = 0
        for round in 0..<64 {
            let spaceID = UUID(), shared = UUID(), outer = UUID()
            let nested = round % 2 == 0, byEarlier = round % 4 >= 2
            // Here: a folder only here with the shared folder's name, or matched to it before, and the shared one renamed.
            let fresh = BookmarkFolder(name: byEarlier ? "Notes" : "Work")
            var here = Sample.space("Home", folders: [fresh, BookmarkFolder(id: outer, name: "Outer"),
                                                      BookmarkFolder(id: shared, name: "Reading", parentID: nested ? outer : nil)])
            here.id = spaceID
            var there = Sample.space("Home", folders: [BookmarkFolder(id: outer, name: "Outer"), BookmarkFolder(id: shared, name: "Work")])
            there.id = spaceID
            let server = SyncMapping.export(Sample.library([there]), previous: [:], aliases: SyncAliases(), now: now).items
            var previous = SyncAliases()
            if byEarlier { previous.link(local: fresh.id, server: shared) }
            let mine = Sample.library([here])
            if WalkedSyncMerge.merge(local: mine, server: server, previous: previous, now: now).aliases.server(fresh.id) == shared { clashedBefore += 1 }

            var first: SyncMerge.Result?
            for _ in 0..<8 {
                // iCloud's records in another order, into a table of another size.
                var records = Array(server)
                for k in records.indices.reversed() { records.swapAt(k, roll(k + 1)) }
                var shuffled: [String: SyncItem] = [:]
                shuffled.reserveCapacity(roll(64))
                for (name, item) in records { shuffled[name] = item }
                let merged = SyncMerge.merge(local: mine, server: shuffled, previous: previous, now: now)
                #expect(merged.aliases.server(shared) == shared)
                #expect(merged.aliases.server(fresh.id) == fresh.id)
                #expect(merged.added == 1)
                // iCloud's shared folder as iCloud has it, and the new one as it is here, both at the top of Home.
                guard case .folder(let kept)? = merged.items[SyncName.folder(shared)]?.body,
                      case .folder(let added)? = merged.items[SyncName.folder(fresh.id)]?.body else {
                    Issue.record("\(round): a folder is missing")
                    continue
                }
                #expect(kept.name == "Work" && kept.parent == nil && kept.space == spaceID)
                #expect(added.name == fresh.name && added.parent == nil && added.space == spaceID)
                if let first {
                    #expect(merged.items == first.items && merged.aliases == first.aliases, "\(round)")
                } else {
                    first = merged
                }
            }
        }
        // The old merge gave the shared record away in these.
        #expect(clashedBefore > 0)
    }

    /// A Mac with pinned folders twenty thousand deep turns sync on next to a copy of them in iCloud, at once.
    @Test func aChainTwentyThousandDeepMergesQuickly() {
        let depth = 20_000
        var chain = (0..<depth).map { BookmarkFolder(name: "\($0)") }
        for f in 1..<depth { chain[f].parentID = chain[f - 1].id }
        let page = Sample.page("deep")
        chain[depth - 1].bookmarkIDs = [page.id]
        let mine = Sample.library([Sample.space("Deep", [page], folders: chain)])
        var twins = chain.map { folder in var twin = folder; twin.id = UUID(); return twin }
        for f in 1..<depth { twins[f].parentID = twins[f - 1].id }
        let server = SyncMapping.export(Sample.library([Sample.space("Deep", [page], folders: twins)]), previous: [:], aliases: SyncAliases()).items
        let started = Date()
        let merged = SyncMerge.merge(local: mine, server: server)
        #expect(Date().timeIntervalSince(started) < 20)
        // Every folder found its twin by name in the same place, so nothing is new.
        #expect(merged.added == 0)
        #expect(merged.aliases.server(chain[depth - 1].id) == twins[depth - 1].id)
    }

    /// Spaces, folders and pages with ids and names from small pools, so some match by id, some by name and some not.
    private static func randomLibrary(_ roll: inout Roll, spaces spaceIDs: [UUID], folders folderIDs: [UUID], pages pageIDs: [UUID]) -> SyncLibrary {
        var spaces: [SpaceInfo] = []
        for _ in 0..<1 + roll(3) {
            var space = Sample.space(["Work", "work ", "Home", "Play"][roll(4)])
            if roll(3) > 0 { space.id = spaceIDs[roll(spaceIDs.count)] }
            if spaces.contains(where: { $0.id == space.id }) { continue }
            space.bookmarks = (0..<roll(8)).map { _ in
                var page = Sample.page(["a", "b", "c"][roll(3)])
                if roll(2) == 0 { page.id = pageIDs[roll(pageIDs.count)] }
                return page
            }
            var ids = (0..<(roll(4) == 0 ? 40 + roll(120) : roll(12))).map { _ in roll(3) == 0 ? UUID() : folderIDs[roll(folderIDs.count)] }
            for _ in 0..<roll(3) where ids.count > 1 { ids[roll(ids.count)] = ids[roll(ids.count)] }
            let parents = Self.parents(ids, &roll)
            space.folders = ids.indices.map { i in
                var folder = BookmarkFolder(id: ids[i], name: ["F", "f ", "G"][roll(3)], parentID: parents[i])
                folder.bookmarkIDs = space.bookmarks.isEmpty || roll(2) == 0 ? [] : [space.bookmarks[roll(space.bookmarks.count)].id]
                folder.isOpen = roll(2) == 0
                if roll(10) == 0 { folder.live = LiveFolder(source: .feed(URL(string: "https://example.com/feed")!)) }
                return folder
            }
            spaces.append(space)
        }
        let favorites = (0..<roll(4)).map { _ in Sample.page(["m", "n"][roll(2)]) }
        var directory = ProfileDirectory()
        for _ in 0..<roll(3) { _ = directory.add(name: ["Work", " work", "Home"][roll(3)], created: Date(timeIntervalSince1970: 0)) }
        return Sample.library(spaces, favorites: favorites, directory: directory)
    }

    /// `SyncMerge`'s depth walk as it was, word for word but for its map.
    private static func walkedDepth(_ folderParent: [UUID: UUID?], _ id: UUID) -> Int {
        var d = 0, seen: Set<UUID> = [id], current = id
        while let p = folderParent[current] ?? nil, seen.insert(p).inserted { d += 1; current = p }
        return d
    }
}

/// `SyncMerge` as it was before it worked folder depths out once and looked iCloud's folders up by place (#961), word
/// for word.
private enum WalkedSyncMerge {
    struct Result {
        var aliases: SyncAliases
        /// iCloud's records with this Mac's own added.
        var items: [String: SyncItem]
        /// How many of this Mac's items iCloud didn't have.
        var added: Int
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
        func byID(_ node: Node) -> Bool {
            if serverNames.contains(node.name), !serverTaken.contains(node.name) {
                link(node, to: node.name)
                return true
            }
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
        func depth(_ id: UUID) -> Int {
            var d = 0, seen: Set<UUID> = [id], current = id
            while let p = folderParent[current] ?? nil, seen.insert(p).inserted { d += 1; current = p }
            return d
        }
        folders.sort { depth($0.id) < depth($1.id) }
        for node in folders {
            guard !byID(node), case .folder(let mine) = node.body else { continue }
            let name = normalized(mine.name), space = aliases.server(mine.space), parent = mine.parent.map(aliases.server)
            if let other = serverNodes.first(where: { n in
                guard !serverTaken.contains(n.name), case .folder(let theirs) = n.body else { return false }
                return theirs.space == space && theirs.parent == parent && normalized(theirs.name) == name && (theirs.live == nil) == (mine.live == nil)
            }) { link(node, to: other.name) }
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
        for (g, mine) in localGroups {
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
        return Result(aliases: aliases, items: items, added: added)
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
