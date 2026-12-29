import Foundation
import SQLite3

nonisolated struct HistoryEntry: Sendable {
    let url: URL
    let title: String
    let visitCount: Int
    let lastVisit: Date
}

/// What importing history changed: pages new to History, pages left out because one import was over its cap, and
/// whether it failed and rolled back instead of changing anything.
nonisolated struct HistoryImport: Equatable, Sendable {
    let imported: Int
    let skipped: Int
    let failed: Bool

    init(imported: Int = 0, skipped: Int = 0, failed: Bool = false) {
        self.imported = imported
        self.skipped = skipped
        self.failed = failed
    }
}

/// One page's visit as History held it, for taking an import back.
nonisolated struct ImportedRow: Sendable, Equatable {
    var title: String
    var count: Int
    var lastVisit: Date
}

/// A page an import changed, as it was before and after: what Undo It puts back.
nonisolated struct ImportedVisit: Sendable {
    var url: URL
    var before: ImportedRow?
    var after: ImportedRow?
}

/// What taking pages out of History took with them, kept so ⌘Z can put it all back (`HistoryStore.restore`).
struct HistoryRemoval {
    let visits: [HistoryEntry]
    let archive: [ArchivedTab]
    let pdfPlaces: [String: Any]
    /// The sites' icons, set aside rather than deleted; gone for good when Zigzag next starts.
    let icons: URL?
    /// The profile whose history it was taken from.
    var profile = Profile.defaultID
    /// Set when History's file was only in memory: the removal takes the file's own pages once it opens.
    var fromFile: HistoryDatabase.Taken?
    var isEmpty: Bool { visits.isEmpty && archive.isEmpty && fromFile == nil }
}

/// Every page visited in one profile, kept locally in SQLite. Used by the command bar. Each profile has its own
/// (`Profile.history`): what you visit in one is never suggested in another.
///
/// Its connection lives on a queue of its own (`HistoryDatabase`): a visit or a title is written there without the
/// main thread waiting, which it did for every page visited, up to the two seconds SQLite waits for a lock another
/// Zigzag or an update backup holds (#89). Reads wait there for the writes before them, so what was just recorded is
/// always found.
final class HistoryStore {
    /// The profile it's the history of.
    let profile: UUID
    /// Its file's place under Zigzag's data folder, which is also its place in each update backup.
    private var backupPath: String { profile == Profile.defaultID ? "History.sqlite" : "Profiles/\(profile.uuidString)/History.sqlite" }
    /// Whether an archived tab is this profile's: it was in one of its spaces.
    private var isOurs: (ArchivedTab) -> Bool {
        let profile = profile
        return { Library.shared.profileID(ofSpace: $0.spaceID) == profile }
    }

    private let database: HistoryDatabase
    /// Where the History page's searches run; nil for a store in memory, which no second connection can see.
    private let reader: HistoryReader?

    /// Every store opened since Zigzag started, to finish their writes as it quits.
    private static let opened = NSHashTable<HistoryStore>.weakObjects()
    /// Posted once when a history file stays unavailable past its first background retry, so the app can say so.
    nonisolated static let historyOnlyInMemory = Notification.Name("ZigzagHistoryOnlyInMemory")

    /// Profiles open theirs; tests open their own, ":memory:", so they never see your history.
    init(path: String, profile: UUID = Profile.defaultID,
         busyWaits: [TimeInterval] = [0.25, 0.5, 1], busyTimeout: Int32 = 2000,
         retryWaits: [TimeInterval] = [2, 4, 8, 16, 30], retriesBeforeNotice: Int = 1) {
        self.profile = profile
        reader = path == ":memory:" ? nil : HistoryReader(path: path)
        database = HistoryDatabase(path: path, busyWaits: busyWaits, busyTimeout: busyTimeout,
                                   retryWaits: retryWaits, retriesBeforeNotice: retriesBeforeNotice)
        Self.opened.add(self)
    }

    /// Waits for what's still being written, in every store: for quitting, so nothing recorded or cleared is cut short.
    static func finishWriting() {
        for store in opened.allObjects { store.database.finishWriting() }
        backupCleaning.sync {}
        DebugRecording.shared.finishWriting()
    }

    nonisolated static func shouldRecord(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host() != nil
    }

    func recordVisit(url: URL, title: String?, at date: Date = Date(), count: Int = 1) {
        guard Self.shouldRecord(url) else { return }
        let address = url.absoluteString, host = Self.normalizedHost(url), title = title ?? "", count = Int32(count)
        let when = date.timeIntervalSince1970
        database.writeVisit(url: address, host: host, title: title, count: count, when: when) { [weak self] in
            // Once it's in: whoever hears of it can look it up.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onVisit?(url) }
            }
        }
    }

    /// Told of each page recorded, for extensions listening to `history.onVisited` (ExtensionBridge).
    var onVisit: ((URL) -> Void)?
    /// Told of pages taken out (nil: all of them), for `history.onVisitRemoved`.
    var onRemove: (([URL]?) -> Void)?

    func updateTitle(_ title: String, for url: URL) {
        guard Self.shouldRecord(url) else { return }
        database.writeTitle(title, for: url.absoluteString)
    }

    /// Bulk import inside one transaction, with one statement. A page already here keeps the larger count, not
    /// the sum: importing the same browser again never doubles its visits. Returns how many pages are new here,
    /// how many valid pages were left out by the cap, and whether it failed and rolled back instead of changing
    /// anything. `limit`: tests pass a small one. `whileInMemory`: ⌘Z putting pages back (`restore`).
    @discardableResult
    func importVisits(_ entries: [(URL, String, Int, Date)], limit: Int = HistoryDatabase.maximumImportRows, whileInMemory: Bool = false) -> HistoryImport {
        database.sync { db in importVisits(entries, limit: limit, whileInMemory: whileInMemory, into: db) }
    }

    /// `importVisits`' work, on the history's queue.
    nonisolated private func importVisits(_ entries: [(URL, String, Int, Date)], limit: Int, whileInMemory: Bool, into db: OpaquePointer?) -> HistoryImport {
        // Pages only in memory are dropped when the real file opens, so an import there would say it worked and
        // then vanish: say it failed, and let the Import window offer trying again once History's file is free.
        guard whileInMemory || !database.isOnlyInMemory else { return HistoryImport(failed: true) }
        let cap = max(0, limit)
        // Over the cap the newest pages come in, whichever of the browser's profiles they were in.
        let isOver = entries.count > cap
        let entries = isOver ? entries.sorted { $0.3 > $1.3 } : entries
        var rows: [HistoryDatabase.ImportRow] = []
        rows.reserveCapacity(min(entries.count, cap))
        var places: [String: Int] = [:], leftOut = Set<String>()
        var skipped = 0
        for (url, title, count, date) in entries {
            guard Self.shouldRecord(url) else { continue }
            let address = url.absoluteString, count = Int32(clamping: max(1, count))
            if isOver {
                // A page several of the profiles have takes one place, with the largest count.
                if let place = places[address] {
                    rows[place].count = max(rows[place].count, count)
                    if rows[place].title.isEmpty { rows[place].title = title }
                    continue
                }
                guard rows.count < cap else { skipped += leftOut.insert(address).inserted ? 1 : 0; continue }
                places[address] = rows.count
            }
            rows.append((url: address, host: Self.normalizedHost(url), title: title, count: count, when: date.timeIntervalSince1970))
        }
        let result = HistoryDatabase.importRows(rows, into: db)
        return HistoryImport(imported: result.imported, skipped: result.skipped + skipped, failed: result.failed)
    }

    /// `importVisits` off the main thread. `recording` keeps each page it changed as it was before and after, so a
    /// stopped import can put them back (`undoImport`). Only an import that may be stopped pays for the two readings
    /// around it; the import itself keeps its cap, rollback and in-memory rules.
    func importVisits(_ entries: [(URL, String, Int, Date)], limit: Int = HistoryDatabase.maximumImportRows,
                      recording: Bool) async -> (result: HistoryImport, changes: [ImportedVisit]) {
        // One turn on the queue, so a visit written meanwhile is never taken for the import's.
        await database.read { [self] db in
            let urls = recording ? entries.filter { Self.shouldRecord($0.0) }.map { $0.0.absoluteString } : []
            let before = Self.visitRows(urls, in: db)
            let result = importVisits(entries, limit: limit, whileInMemory: false, into: db)
            let after = Self.visitRows(urls, in: db)
            var changes: [ImportedVisit] = []
            var seen = Set<String>()
            for url in urls where seen.insert(url).inserted {
                guard before[url] != after[url], let address = URL(string: url) else { continue }
                changes.append(ImportedVisit(url: address, before: before[url], after: after[url]))
            }
            return (result, changes)
        }
    }

    /// Puts back what a recorded import changed, off the main thread, where the page is still as the import left it. A
    /// page visited again since keeps what was added to it, and counts as skipped.
    @discardableResult
    func undoImport(_ visits: [ImportedVisit]) async -> (restored: Int, skipped: Int) {
        guard !visits.isEmpty else { return (0, 0) }
        let (restored, skipped, removed) = await database.read { db -> (Int, Int, [URL]) in
            var restored = 0, skipped = 0
            var removed: [URL] = []
            var select: OpaquePointer?, update: OpaquePointer?, delete: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT title, visit_count, last_visit FROM visits WHERE url = ?1", -1, &select, nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db, "UPDATE visits SET title = ?1, visit_count = ?2, last_visit = ?3 WHERE url = ?4", -1, &update, nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db, "DELETE FROM visits WHERE url = ?1", -1, &delete, nil) == SQLITE_OK,
                  let select, let update, let delete else { return (0, visits.count, []) }
            defer {
                sqlite3_finalize(select); sqlite3_finalize(update); sqlite3_finalize(delete)
            }
            HistoryDatabase.exec(db, "BEGIN")
            defer { HistoryDatabase.exec(db, "COMMIT") }
            for visit in visits {
                let url = visit.url.absoluteString
                sqlite3_reset(select)
                HistoryDatabase.bind(select, 1, url)
                guard sqlite3_step(select) == SQLITE_ROW else { skipped += 1; continue }
                let current = ImportedRow(title: sqlite3_column_text(select, 0).map { String(cString: $0) } ?? "",
                                          count: Int(sqlite3_column_int(select, 1)),
                                          lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(select, 2)))
                guard current == visit.after else { skipped += 1; continue }
                if let before = visit.before {
                    sqlite3_reset(update)
                    HistoryDatabase.bind(update, 1, before.title)
                    sqlite3_bind_int(update, 2, Int32(clamping: before.count))
                    sqlite3_bind_double(update, 3, before.lastVisit.timeIntervalSince1970)
                    HistoryDatabase.bind(update, 4, url)
                    guard sqlite3_step(update) == SQLITE_DONE else { skipped += 1; continue }
                } else {
                    sqlite3_reset(delete)
                    HistoryDatabase.bind(delete, 1, url)
                    guard sqlite3_step(delete) == SQLITE_DONE else { skipped += 1; continue }
                    removed.append(visit.url)
                }
                restored += 1
            }
            return (restored, skipped, removed)
        }
        if !removed.isEmpty { onRemove?(removed) }
        return (restored, skipped)
    }

    /// The rows `urls` have now, by address. On the history's queue.
    nonisolated private static func visitRows(_ urls: [String], in db: OpaquePointer?) -> [String: ImportedRow] {
        guard !urls.isEmpty else { return [:] }
        var found: [String: ImportedRow] = [:]
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT title, visit_count, last_visit FROM visits WHERE url = ?1", -1, &statement, nil) == SQLITE_OK,
              let statement else { return found }
        defer { sqlite3_finalize(statement) }
        for url in Set(urls) {
            sqlite3_reset(statement)
            HistoryDatabase.bind(statement, 1, url)
            guard sqlite3_step(statement) == SQLITE_ROW else { continue }
            found[url] = ImportedRow(title: sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? "",
                                     count: Int(sqlite3_column_int(statement, 1)),
                                     lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)))
        }
        return found
    }

    /// Takes everything visited out of History, or everything since `date`. Archived tabs go with it (they're pages
    /// you visited, and the address bar suggests them), and so do where you were in PDFs and the icons saved for those
    /// sites. All of it comes back as `HistoryRemoval`, so ⌘Z can put it back.
    func remove(since date: Date? = nil) -> HistoryRemoval {
        let since = date?.timeIntervalSince1970
        let (visits, fromFile) = database.take(since.map(HistoryDatabase.Pages.since) ?? .all)
        // The log the deleted rows passed through goes too, and the copies kept from before each update: cleared
        // means cleared there as well. Both after the rows are gone, off the main thread; quitting waits for them.
        database.write { db in HistoryDatabase.exec(db, "PRAGMA wal_checkpoint(TRUNCATE)") }
        scrubBackups(since.map { "DELETE FROM visits WHERE last_visit >= \($0)" } ?? "DELETE FROM visits")
        // What went wrong lately names its sites too. That, where you were in PDFs and the sites' icons aren't
        // kept by profile, so with several profiles they go for all: cleared never leaves a trace behind. An icon stays
        // where a site still has a page, here or in another profile.
        Diagnostics.forget(since: date)
        ProblemReport.forget(since: date)
        DebugRecording.shared.forget(since: date)
        // Dark pages' sites seen dark are a list of sites visited in the profile, so they go too.
        DarkSeen.forget(scope: DarkSeen.scope(ofProfile: profile), since: date)
        // So are the sites held near 60 fps.
        FramePacing.forget(since: date)
        onRemove?(date == nil ? nil : visits.map(\.url))
        return HistoryRemoval(visits: visits, archive: TabArchive.shared.take(since: date, where: isOurs),
                              pdfPlaces: PDFViewerView.takePlaces(since: date), icons: FaviconStore.shared.setAsideVisited(since: date, leaving: [self] + others), profile: profile,
                              fromFile: fromFile)
    }

    /// The other profiles' histories, of those that have one.
    private var others: [HistoryStore] {
        Profiles.shared.all.filter {
            $0.id != profile && !$0.isHeadless && FileManager.default.fileExists(atPath: $0.folder.appendingPathComponent("History.sqlite").path)
        }.map(\.history)
    }

    /// The icon files among `icons` (`FaviconStore`) of sites with a page in this history.
    func sitesLeft(among icons: [String]) -> Set<String> {
        database.sync { Self.sitesLeft(among: icons, in: $0) }
    }

    nonisolated private static func sitesLeft(among icons: [String], in db: OpaquePointer?) -> Set<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT url FROM visits WHERE host = ?1", -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        return Set(icons.filter { icon in
            FaviconStore.hosts(ofIcon: icon).contains { host in
                sqlite3_reset(statement)
                HistoryDatabase.bind(statement, 1, host)
                while sqlite3_step(statement) == SQLITE_ROW {
                    guard let text = sqlite3_column_text(statement, 0), let page = URL(string: String(cString: text)) else { continue }
                    if FaviconStore.isIcon(icon, of: page) { return true }
                }
                return false
            }
        })
    }

    /// Update backups are cleaned on a queue of their own, so History never waits for it.
    static let backupCleaning = DispatchQueue(label: "app.zigzag.history.backups", qos: .utility)

    /// Runs a removal on this history in every update backup too.
    private func scrubBackups(_ sql: String) {
        let files = UpdateBackup.all().map { $0.appendingPathComponent(backupPath) }
        Self.backupCleaning.async { HistoryDatabase.scrub(files, sql) }
    }

    /// Takes these pages out of History, and their archived tabs with them.
    func remove(_ urls: [URL]) -> HistoryRemoval {
        removal(of: urls, database.take(.addresses(urls.map(\.absoluteString))))
    }

    /// The rest of a removal by address, once History's own rows are out.
    private func removal(of urls: [URL], _ taken: (visits: [HistoryEntry], fromFile: HistoryDatabase.Taken?)) -> HistoryRemoval {
        let quoted = urls.map { "'" + $0.absoluteString.replacingOccurrences(of: "'", with: "''") + "'" }.joined(separator: ",")
        if !urls.isEmpty { scrubBackups("DELETE FROM visits WHERE url IN (\(quoted))") }
        if !taken.visits.isEmpty { onRemove?(taken.visits.map(\.url)) }
        return HistoryRemoval(visits: taken.visits, archive: TabArchive.shared.take(urls, where: isOurs), pdfPlaces: [:], icons: nil, profile: profile,
                              fromFile: taken.fromFile)
    }

    /// Takes every page on one site out of History, with or without "www.".
    func remove(host: String) -> HistoryRemoval {
        let site = host.lowercased().withoutWWW
        // By host in one statement, here and in the backups: a site with thousands of pages is one delete, not one per
        // page and a backup statement listing every address.
        let (visits, fromFile) = database.take(.site(site))
        let urls = visits.map(\.url)
        // Memory alone doesn't say whether the file and its backups have pages on it.
        if !urls.isEmpty || fromFile != nil {
            scrubBackups("DELETE FROM visits WHERE host = '\(site.replacingOccurrences(of: "'", with: "''"))'")
        }
        if !urls.isEmpty { onRemove?(urls) }
        return HistoryRemoval(visits: visits, archive: TabArchive.shared.take(urls, where: isOurs), pdfPlaces: [:], icons: nil, profile: profile,
                              fromFile: fromFile)
    }

    /// Puts back what a removal took, as it was: all of it, never stopping at an import's cap.
    func restore(_ removal: HistoryRemoval) {
        // What came out of the file has this session's pages in it too.
        let visits = removal.fromFile.flatMap(database.putBack) ?? removal.visits
        importVisits(visits.map { ($0.url, $0.title, $0.visitCount, $0.lastVisit) }, limit: .max, whileInMemory: true)
        TabArchive.shared.putBack(removal.archive)
        PDFViewerView.putBackPlaces(removal.pdfPlaces)
        if let icons = removal.icons { FaviconStore.shared.putBack(icons) }
    }

    /// Newest first, for the History page; `after` goes on from the last row had, by its time and then its address, as
    /// pages can share a time.
    func page(after: (when: Double, url: String)? = nil, limit: Int = 300) -> [HistoryEntry] {
        database.sync { Self.page(after: after, limit: limit, in: $0) }
    }

    /// `page`, read off the main thread.
    func pages(after: (when: Double, url: String)?, limit: Int) async -> [HistoryEntry] {
        await database.read { Self.page(after: after, limit: limit, in: $0) }
    }

    nonisolated private static func page(after: (when: Double, url: String)?, limit: Int, in db: OpaquePointer?) -> [HistoryEntry] {
        HistoryDatabase.query(db, """
        SELECT url, title, visit_count, last_visit FROM visits WHERE (last_visit, url) < (?1, ?2)
        ORDER BY last_visit DESC, url DESC LIMIT \(limit)
        """) {
            sqlite3_bind_double($0, 1, after?.when ?? .greatestFiniteMagnitude)
            HistoryDatabase.bind($0, 2, after?.url ?? "")
        }
    }

    /// The newest visits, for a backup, read on History's own queue a page at a time: call it off the main actor.
    /// `progress` hears how many are carried so far, and `cancelled` is asked after each page, so a long History can be
    /// stopped between pages. Never more than `limit`; newest first.
    nonisolated func exportedVisits(limit: Int, page: Int = 20_000, progress: @Sendable (Int) -> Void = { _ in },
                                    cancelled: @Sendable () -> Bool = { Task.isCancelled }) -> [HistoryEntry] {
        guard limit > 0, page > 0 else { return [] }
        var carried: [HistoryEntry] = []
        // The last row of the page before: the next page continues strictly after it, newest first.
        var after: (when: Double, url: String)? = nil
        while carried.count < limit {
            let count = min(page, limit - carried.count)
            let batch = database.sync { db in Self.visitPage(db, after: after, limit: count) }
            after = batch.after
            guard batch.rows > 0 else { return carried }
            carried += batch.entries
            progress(carried.count)
            if cancelled() || batch.rows < count { return carried }
        }
        return carried
    }

    /// One page of visits, newest first, strictly after `after` (a `last_visit` and its address): the visits, the last
    /// row read, and how many rows the file returned.
    nonisolated private static func visitPage(_ db: OpaquePointer?, after: (when: Double, url: String)?,
                                              limit: Int) -> (entries: [HistoryEntry], after: (when: Double, url: String)?, rows: Int) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, """
        SELECT url, title, visit_count, last_visit FROM visits
        WHERE last_visit < ?1 OR (last_visit = ?1 AND url < ?2)
        ORDER BY last_visit DESC, url DESC LIMIT ?3
        """, -1, &statement, nil) == SQLITE_OK, let statement else { return ([], nil, 0) }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, after?.when ?? .greatestFiniteMagnitude)
        HistoryDatabase.bind(statement, 2, after?.url ?? "")
        sqlite3_bind_int(statement, 3, Int32(clamping: limit))
        var entries: [HistoryEntry] = [], rows = 0
        var last: (when: Double, url: String)? = nil
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let cURL = sqlite3_column_text(statement, 0) else { continue }
            let address = String(cString: cURL)
            rows += 1
            last = (sqlite3_column_double(statement, 3), address)
            guard let url = URL(string: address) else { continue }
            let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            entries.append(HistoryEntry(url: url, title: title, visitCount: Int(sqlite3_column_int(statement, 2)),
                                        lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))))
        }
        return (entries, last, rows)
    }

    /// A visit's History title: the page title; for local files and web PDFs (which have none), the file name; else
    /// the site.
    nonisolated static func shownTitle(_ title: String, url: URL) -> String {
        if !title.isEmpty { return title }
        return fileName(of: url) ?? url.host() ?? url.absoluteString
    }

    /// For local files and web PDFs; nil otherwise.
    nonisolated static func fileName(of url: URL) -> String? {
        guard url.isFileURL || url.pathExtension.lowercased() == "pdf" else { return nil }
        let name = url.lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }

    /// A web PDF's name: the server's (`Content-Disposition` filename, `suggested`), else the address's file name
    /// (`fileName(of:)`), else the site. A PDF at /download?id=5 is never called "download".
    nonisolated static func pdfName(of url: URL, suggested: String?) -> String {
        if let suggested = suggested?.trimmingCharacters(in: .whitespacesAndNewlines), !suggested.isEmpty { return suggested }
        return fileName(of: url) ?? url.host() ?? ""
    }

    nonisolated static func suggestedName(of response: URLResponse) -> String? {
        guard let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition"),
              disposition.range(of: "filename", options: .caseInsensitive) != nil else { return nil }
        return response.suggestedFilename
    }

    nonisolated static func normalizedHost(_ url: URL) -> String {
        SiteIdentity(url: url)?.exactHost.withoutWWW ?? ""
    }

    /// The words typed, split at any space (a full-width one too).
    nonisolated static func words(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Ranked matches: every word must appear in the URL or title.
    func search(_ query: String, limit: Int = 12) -> [HistoryEntry] {
        let words = Self.words(query)
        return database.sync { Self.runSearch(words, limit: limit, in: $0) }
    }

    /// The same search, off the main thread, for the History page and the command bar: typing there never waits on
    /// reading every visit, however big History grows. `then` shapes the answer there too. Nil when a newer search
    /// from the same `asker` took over: it's stopped where it was, as its answer would only be dropped.
    func search<T: Sendable>(_ query: String, limit: Int, asker: Int, then: @escaping @Sendable ([HistoryEntry]) -> T) async -> T? {
        guard let reader else { return then(search(query, limit: limit)) }
        // Claim the ticket now: two reads close together can return from the wait below in either order, and the
        // later one taking an older ticket would be dropped as superseded with no answer.
        let ticket = reader.claim(asker)
        // What was recorded just before is in by then.
        let words = Self.words(query)
        guard await database.written() else { return await database.read { then(Self.runSearch(words, limit: limit, in: $0)) } }
        return await reader.search(words, limit: limit, asker: asker, ticket: ticket, then: then)
    }

    /// The History page's search (`HistorySearch`), off the main thread. Nil when a newer one from `asker` took over.
    func pageSearch<T: Sendable>(_ query: String, asker: Int, then: @escaping @Sendable ([HistoryEntry]) -> T) async -> T? {
        let words = HistorySearch.words(query)
        guard let reader else { return then(database.sync { HistorySearch.find(words, in: HistorySearch.rows(in: $0)) }) }
        let ticket = reader.claim(asker)
        guard await database.written() else { return await database.read { then(HistorySearch.find(words, in: HistorySearch.rows(in: $0))) } }
        return await reader.pageSearch(words, asker: asker, ticket: ticket, then: then)
    }

    nonisolated fileprivate static func runSearch(_ words: [String], limit: Int, in db: OpaquePointer?) -> [HistoryEntry] {
        guard !words.isEmpty else { return [] }
        let (clauses, patterns) = likes(words, from: 1), clause = clauses.joined(separator: " AND ")
        let sql = "SELECT url, title, visit_count, last_visit FROM visits WHERE \(clause) ORDER BY visit_count * 1.0 / (1 + (strftime('%s','now') - last_visit) / 604800.0) DESC LIMIT \(limit * 3)"
        return HistoryDatabase.query(db, sql) { statement in
            for (i, pattern) in patterns.enumerated() { HistoryDatabase.bind(statement, Int32(i + 1), pattern) }
        }
    }

    /// A condition for each word, in the address or the title, and what its parameters hold, numbered from `first`.
    /// SQLite's LIKE ignores case only in ASCII, so a word with other letters looks for its capitals in titles as well.
    nonisolated static func likes(_ words: [String], from first: Int) -> (clauses: [String], patterns: [String]) {
        var clauses: [String] = [], patterns: [String] = []
        for word in words {
            var forms = [word]
            if !word.utf8.allSatisfy({ $0 < 0x80 }) {
                for form in [word.prefix(1).uppercased() + word.dropFirst(), word.uppercased()] where !forms.contains(form) { forms.append(form) }
            }
            let number = first + patterns.count
            let titles = forms.indices.map { "title LIKE ?\(number + $0) ESCAPE '\\'" }.joined(separator: " OR ")
            clauses.append("(url LIKE ?\(number) ESCAPE '\\' OR \(titles))")
            patterns += forms.map { "%\(HistoryDatabase.escapeLike($0))%" }
        }
        return (clauses, patterns)
    }

    /// Sites whose host starts with the typed text, for inline completion: the most used first, each with the page
    /// you visit most there and a score that weighs visits by how recent they are, as `search` does. With
    /// `afterSubdomain`, hosts where it starts a later label instead ("wiki" in en.wikipedia.org); that can't use the
    /// index, so it's only asked when no host starts with it.
    func completionSites(for prefix: String, afterSubdomain: Bool = false, limit: Int = 8) -> [(entry: HistoryEntry, score: Double)] {
        database.sync { Self.runCompletionSites(prefix, afterSubdomain: afterSubdomain, limit: limit, in: $0) }
    }

    /// The command bar's inline completion, off the main thread: hosts starting with the text, or failing that hosts
    /// where it starts a later label. Nil when a newer lookup from the same `asker` took over.
    func completionSites(for prefix: String, asker: Int) async -> [(entry: HistoryEntry, score: Double)]? {
        let lookup: @Sendable (OpaquePointer?) -> [(entry: HistoryEntry, score: Double)] = { db in
            let found = Self.runCompletionSites(prefix, afterSubdomain: false, limit: 8, in: db)
            return found.isEmpty ? Self.runCompletionSites(prefix, afterSubdomain: true, limit: 8, in: db) : found
        }
        guard let reader else { return database.sync { lookup($0) } }
        let ticket = reader.claim(asker)
        guard await database.written() else { return await database.read(lookup) }
        return await reader.read(asker: asker, ticket: ticket, lookup) { $0 }
    }

    nonisolated fileprivate static func runCompletionSites(_ prefix: String, afterSubdomain: Bool, limit: Int,
                                                           in db: OpaquePointer?) -> [(entry: HistoryEntry, score: Double)] {
        let transient = HistoryDatabase.transient
        let lower = prefix.lowercased()
        let match = afterSubdomain ? "host LIKE ?3 ESCAPE '\\'" : "host >= ?1 AND host < ?2"
        var statement: OpaquePointer?
        guard !lower.isEmpty, !lower.contains(" "), sqlite3_prepare_v2(db, """
        SELECT url, title, visit_count, last_visit, score FROM (
            SELECT url, title, visit_count, last_visit,
                SUM(visit_count) OVER site * 1.0 / (1 + (strftime('%s','now') - MAX(last_visit) OVER site) / 604800.0) AS score,
                ROW_NUMBER() OVER (PARTITION BY origin ORDER BY visit_count DESC, last_visit DESC) AS rank
            FROM (
                -- One site per host and port, with or without "www.": localhost:3000 and localhost:8080 are two.
                SELECT url, title, visit_count, last_visit,
                    CASE WHEN authority LIKE 'www.%' THEN substr(authority, 5) ELSE authority END AS origin
                FROM (
                    SELECT url, title, visit_count, last_visit, lower(substr(rest, 1, instr(rest || '/', '/') - 1)) AS authority
                    FROM (SELECT *, substr(url, instr(url, '://') + 3) AS rest FROM visits WHERE \(match))
                )
            )
            WINDOW site AS (PARTITION BY origin)
        ) WHERE rank = 1 ORDER BY score DESC LIMIT \(limit)
        """, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        // Hosts are stored lowercase, so a plain range finds the prefix through the index instead of a full scan.
        sqlite3_bind_text(statement, 1, lower, -1, transient)
        sqlite3_bind_text(statement, 2, lower + "\u{10FFFF}", -1, transient)
        sqlite3_bind_text(statement, 3, "%.\(HistoryDatabase.escapeLike(lower))%", -1, transient)
        var results: [(HistoryEntry, Double)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let cURL = sqlite3_column_text(statement, 0), let url = URL(string: String(cString: cURL)) else { continue }
            let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            results.append((HistoryEntry(url: url, title: title, visitCount: Int(sqlite3_column_int(statement, 2)),
                                         lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))),
                            sqlite3_column_double(statement, 4)))
        }
        return results
    }

    /// The most `items` gives.
    nonisolated static let mostItems = 10_000

    /// Pages for an extension's `history.search`: the text in the address or title (every word, or anything when
    /// empty), last visited in the range, newest first, each with its row's number as a stable ID. Read off the main
    /// thread: it can go through every page.
    func items(matching text: String, from start: Date?, to end: Date?, limit: Int) async -> [(id: Int64, entry: HistoryEntry)] {
        let words = Self.words(text)
        var clauses = ["last_visit >= ?1", "last_visit <= ?2"]
        let (matching, patterns) = Self.likes(words, from: 3)
        clauses += matching
        let sql = "SELECT rowid, url, title, visit_count, last_visit FROM visits WHERE \(clauses.joined(separator: " AND ")) ORDER BY last_visit DESC LIMIT \(max(1, min(limit, Self.mostItems)))"
        let from = (start ?? .distantPast).timeIntervalSince1970, to = (end ?? .distantFuture).timeIntervalSince1970
        return await database.read { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, from)
            sqlite3_bind_double(statement, 2, to)
            for (i, pattern) in patterns.enumerated() { HistoryDatabase.bind(statement, Int32(i + 3), pattern) }
            var results: [(Int64, HistoryEntry)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let cURL = sqlite3_column_text(statement, 1), let url = URL(string: String(cString: cURL)) else { continue }
                let title = sqlite3_column_text(statement, 2).map { String(cString: $0) } ?? ""
                results.append((sqlite3_column_int64(statement, 0), HistoryEntry(url: url, title: title, visitCount: Int(sqlite3_column_int(statement, 3)),
                                                                                   lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4)))))
            }
            return results
        }
    }

    /// One page by its address, with its ID, for `history.getVisits` and `onVisited`.
    func item(for url: URL) -> (id: Int64, entry: HistoryEntry)? {
        let address = url.absoluteString
        return database.sync { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT rowid, url, title, visit_count, last_visit FROM visits WHERE url = ?1", -1, &statement, nil) == SQLITE_OK,
                  let statement else { return nil }
            defer { sqlite3_finalize(statement) }
            HistoryDatabase.bind(statement, 1, address)
            guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
            let title = sqlite3_column_text(statement, 2).map { String(cString: $0) } ?? ""
            return (sqlite3_column_int64(statement, 0), HistoryEntry(url: url, title: title, visitCount: Int(sqlite3_column_int(statement, 3)),
                                                                    lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4))))
        }
    }

    /// The pages visited most, weighed by how recent, for `topSites.get`. Every page is scored, so off the main thread.
    func mostVisited(limit: Int) async -> [HistoryEntry] {
        await database.read { HistoryDatabase.query($0, "SELECT url, title, visit_count, last_visit FROM visits ORDER BY visit_count * 1.0 / (1 + (strftime('%s','now') - last_visit) / 604800.0) DESC LIMIT \(limit)") { _ in } }
    }

    /// Takes out what was last visited between two times, for `history.deleteRange`.
    func remove(from start: Date, to end: Date) -> HistoryRemoval {
        let from = start.timeIntervalSince1970, to = end.timeIntervalSince1970
        let taken = database.take(.between(from, to))
        // Memory alone doesn't say which of the file's pages are in the range, so the backups go by the range too.
        if taken.fromFile != nil { scrubBackups("DELETE FROM visits WHERE last_visit >= \(from) AND last_visit <= \(to)") }
        return removal(of: taken.visits.map(\.url), taken)
    }

    /// Pages last visited since `start`, newest first, read off the main thread: for the History menu.
    func pages(since start: Date, limit: Int) async -> [HistoryEntry] {
        let since = start.timeIntervalSince1970
        return await database.read { db in
            HistoryDatabase.query(db, "SELECT url, title, visit_count, last_visit FROM visits WHERE last_visit >= ?1 ORDER BY last_visit DESC LIMIT \(limit)") {
                sqlite3_bind_double($0, 1, since)
            }
        }
    }

    /// `recent`, read off the main thread.
    func recentPages(limit: Int = 8) async -> [HistoryEntry] {
        await database.read { HistoryDatabase.query($0, "SELECT url, title, visit_count, last_visit FROM visits ORDER BY last_visit DESC LIMIT \(limit)") { _ in } }
    }

    func recent(limit: Int = 8) -> [HistoryEntry] {
        database.sync { HistoryDatabase.query($0, "SELECT url, title, visit_count, last_visit FROM visits ORDER BY last_visit DESC LIMIT \(limit)") { _ in } }
    }
}

/// History's own connection, and the one queue it's used on, in order: writes are sent there and the main thread goes
/// on; reads wait there for the writes before them. Opening the file (and taking out a year's old visits) happens
/// there too, so a profile's history opening for the first time never holds anything up.
nonisolated final class HistoryDatabase: @unchecked Sendable {
    typealias ImportRow = (url: String, host: String, title: String, count: Int32, when: Double)
    /// More pages than this in one import are left out, and counted as skipped, so a huge history can't take all
    /// the memory or grow the file without bound in one go.
    static let maximumImportRows = 100_000

    private let queue = DispatchQueue(label: "app.zigzag.history", qos: .utility)
    // Only touched on `queue`.
    private var db: OpaquePointer?
    private let path: String

    /// Waits between tries while another connection holds the file; tests pass shorter ones.
    private let busyWaits: [TimeInterval]
    private let busyTimeout: Int32
    /// Waits between tries once the file is only in memory; the last wait repeats.
    private let retryWaits: [TimeInterval]
    /// Background tries that have to fail before saying once that History is only in memory.
    private let retriesBeforeNotice: Int
    private let retries = DispatchQueue(label: "app.zigzag.history.retry", qos: .utility)

    // Only touched on `queue`.
    private var fallback = false
    private var pending: [PendingWrite] = []
    private var retryScheduled = false
    private var retryAttempts = 0
    private var toldUser = false

    /// What was done while the file was only in memory, in order, to do again on the file once it opens.
    private enum PendingWrite {
        case visit(url: String, host: String, title: String, count: Int32, when: Double)
        case title(String, url: String)
        case removed(Pages, Taken)
        case putBack(Taken)

        var isRemoval: Bool { if case .removed = self { true } else { false } }
    }

    /// Which pages a removal takes.
    enum Pages: Sendable {
        case all, since(Double), between(Double, Double), addresses([String]), site(String)

        /// Each a condition on a row (nil: every row) and what it's bound to.
        fileprivate var conditions: [(sql: String?, bind: (OpaquePointer) -> Void)] {
            switch self {
            case .all: [(nil, { _ in })]
            case .since(let start): [("last_visit >= ?1", { sqlite3_bind_double($0, 1, start) })]
            case .between(let start, let end): [("last_visit >= ?1 AND last_visit <= ?2", { sqlite3_bind_double($0, 1, start); sqlite3_bind_double($0, 2, end) })]
            case .addresses(let urls): urls.map { url in ("url = ?1", { HistoryDatabase.bind($0, 1, url) }) }
            case .site(let host): [("host = ?1", { HistoryDatabase.bind($0, 1, host) })]
            }
        }
    }

    /// What a removal made while the file was only in memory took from it once it opened, for ⌘Z.
    final class Taken: @unchecked Sendable {
        // Only touched on `queue`.
        fileprivate var visits: [HistoryEntry] = []
    }

    init(path: String, busyWaits: [TimeInterval] = [0.25, 0.5, 1], busyTimeout: Int32 = 2000,
         retryWaits: [TimeInterval] = [2, 4, 8, 16, 30], retriesBeforeNotice: Int = 1) {
        self.path = path
        self.busyWaits = busyWaits
        self.busyTimeout = busyTimeout
        self.retryWaits = retryWaits
        self.retriesBeforeNotice = retriesBeforeNotice
        queue.async { self.open() }
    }

    deinit { Self.close(db) }

    /// Whether the file is still closed and every page is only in memory. Read on `queue`.
    var isOnlyInMemory: Bool { fallback }

    /// Whether pages taken out while the file is only in memory are still in it. Read on `queue`.
    private var hasRemovalsWaiting: Bool { pending.contains(where: \.isRemoval) }

    /// Takes pages out, giving back what they were. While the file is only in memory they go from it when it opens,
    /// and `fromFile` has them then.
    func take(_ pages: Pages) -> (visits: [HistoryEntry], fromFile: Taken?) {
        sync { db in
            let visits = Self.take(pages, from: db).visits
            guard fallback else { return (visits, nil) }
            let taken = Taken()
            pending.append(.removed(pages, taken))
            return (visits, taken)
        }
    }

    /// ⌘Z on a removal made while the file was only in memory: the pages it took from the file, or nil while the file
    /// is still closed, which gets them back when it opens.
    func putBack(_ taken: Taken) -> [HistoryEntry]? {
        sync { _ in
            guard fallback else { return taken.visits }
            pending.append(.putBack(taken))
            return nil
        }
    }

    /// Done on the queue, in order, without waiting for it.
    func write(_ work: @escaping @Sendable (OpaquePointer?) -> Void) {
        queue.async { work(self.db) }
    }

    /// A visit, written on the queue. While the file is only in memory it's kept too, to write once the file opens.
    func writeVisit(url: String, host: String, title: String, count: Int32, when: Double, then: @escaping @Sendable () -> Void) {
        queue.async {
            if self.fallback {
                self.pending.append(.visit(url: url, host: host, title: title, count: count, when: when))
            }
            Self.insertVisit(self.db, url: url, host: host, title: title, count: count, when: when)
            then()
        }
    }

    /// A page's new title, kept with the visits while the file is only in memory.
    func writeTitle(_ title: String, for url: String) {
        queue.async {
            if self.fallback { self.pending.append(.title(title, url: url)) }
            Self.updateTitle(self.db, title: title, url: url)
        }
    }

    /// Done on the queue, after what's already there, waiting for the answer.
    func sync<T>(_ work: (OpaquePointer?) -> T) -> T {
        DiskWatch.note()
        return queue.sync { work(db) }
    }

    /// Done on the queue, after what's already there, without the caller's thread waiting.
    func read<T: Sendable>(_ work: @escaping @Sendable (OpaquePointer?) -> T) async -> T {
        // Something on screen waits for it, so it doesn't run at the queue's own low priority.
        await withCheckedContinuation { (done: CheckedContinuation<T, Never>) in
            queue.async(qos: .userInitiated, flags: .enforceQoS) { done.resume(returning: work(self.db)) }
        }
    }

    /// Once everything sent before has been done. False while the file still has pages taken out of History: only the
    /// connection in memory answers without them.
    func written() async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in queue.async { done.resume(returning: !self.hasRemovalsWaiting) } }
    }

    /// Waits for everything sent so far. For quitting: a file that still has pages taken out of History is tried once more.
    func finishWriting() {
        queue.sync {
            guard hasRemovalsWaiting else { return }
            let (candidate, result) = Self.openFile(path, busyTimeout: min(busyTimeout, 500))
            retryFinished(candidate, result)
        }
    }

    /// Opens the file. A damaged one (a disk error, a half-copied restore) would leave history off for good, silently:
    /// it's set aside, named for when, and history starts afresh. A file that's only busy, or can't be opened for
    /// another reason, is kept as it is: this session's history stays in memory while the file is tried again in the
    /// background, and pages visited meanwhile are written once it opens.
    private func open() {
        guard path != ":memory:" else {
            let (memory, result) = Self.openFile(path, busyTimeout: busyTimeout)
            db = result == SQLITE_OK ? memory : nil
            if result != SQLITE_OK { Self.close(memory) }
            return
        }
        var (opened, result) = Self.openFile(path, busyTimeout: busyTimeout)
        for wait in busyWaits where Self.isBusy(result) {
            Self.close(opened)
            opened = nil
            Thread.sleep(forTimeInterval: wait)
            (opened, result) = Self.openFile(path, busyTimeout: busyTimeout)
        }
        if result == SQLITE_OK, let opened {
            db = opened
            return
        }
        Self.close(opened)
        if Self.isDamaged(result) {
            setAsideDamaged()
            let (fresh, freshResult) = Self.openFile(path, busyTimeout: busyTimeout)
            if freshResult == SQLITE_OK, let fresh {
                db = fresh
                return
            }
            Self.close(fresh)
            result = freshResult
        } else {
            Diagnostics.note("History could not be opened (\(result)); kept in memory for now")
        }
        let (memory, memoryResult) = Self.openFile(":memory:", busyTimeout: busyTimeout)
        db = memoryResult == SQLITE_OK ? memory : nil
        if memoryResult != SQLITE_OK { Self.close(memory) }
        fallback = true
        scheduleRetry()
    }

    /// Keeps trying the file in the background while visits go to memory, and writes them once it opens.
    private func scheduleRetry() {
        guard fallback, !retryScheduled, !retryWaits.isEmpty else { return }
        retryScheduled = true
        let wait = retryWaits[min(retryAttempts, retryWaits.count - 1)]
        retries.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            let (candidate, result) = Self.openFile(self.path, busyTimeout: self.busyTimeout)
            self.queue.async { self.retryFinished(candidate, result) }
        }
    }

    private func retryFinished(_ candidate: OpaquePointer?, _ result: Int32) {
        retryScheduled = false
        guard fallback else { Self.close(candidate); return }
        if result == SQLITE_OK, let candidate {
            adopt(candidate)
            return
        }
        Self.close(candidate)
        if Self.isDamaged(result) {
            setAsideDamaged()
            let (fresh, freshResult) = Self.openFile(path, busyTimeout: busyTimeout)
            if freshResult == SQLITE_OK, let fresh {
                adopt(fresh)
                return
            }
            Self.close(fresh)
        }
        retryFailed()
    }

    /// Opens the file and does what was done meanwhile on it; if that can't be done, stays in memory.
    private func adopt(_ candidate: OpaquePointer) {
        guard applyPending(to: candidate) else {
            Self.close(candidate)
            retryFailed()
            return
        }
        closeFile()
        db = candidate
        fallback = false
        // As after any clearing, the log the deleted rows passed through goes too.
        if hasRemovalsWaiting { Self.exec(db, "PRAGMA wal_checkpoint(TRUNCATE)") }
        pending.removeAll()
        retryAttempts = 0
    }

    private func applyPending(to db: OpaquePointer) -> Bool {
        guard !pending.isEmpty else { return true }
        // The lock is taken up front: SQLite waits for it here, but not once a removal has started by reading.
        guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return false }
        for write in pending {
            let done: Bool
            switch write {
            case .visit(let url, let host, let title, let count, let when):
                done = Self.insertVisit(db, url: url, host: host, title: title, count: count, when: when)
            case .title(let title, let url):
                done = Self.updateTitle(db, title: title, url: url)
            case .removed(let pages, let taken):
                let (visits, removed) = Self.take(pages, from: db)
                taken.visits = visits
                done = removed
            case .putBack(let taken):
                done = Self.insert(taken.visits.map { visit in
                    (url: visit.url.absoluteString, host: HistoryStore.normalizedHost(visit.url), title: visit.title,
                     count: Int32(clamping: visit.visitCount), when: visit.lastVisit.timeIntervalSince1970)
                }, into: db)
            }
            guard done else {
                Self.exec(db, "ROLLBACK")
                return false
            }
        }
        guard sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else {
            Self.exec(db, "ROLLBACK")
            return false
        }
        return true
    }

    private func retryFailed() {
        retryAttempts += 1
        if !toldUser, retryAttempts >= retriesBeforeNotice {
            toldUser = true
            DispatchQueue.main.async { NotificationCenter.default.post(name: HistoryStore.historyOnlyInMemory, object: nil) }
        }
        scheduleRetry()
    }

    private func setAsideDamaged() {
        let stamp = Int(Date().timeIntervalSince1970)
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.moveItem(atPath: path + suffix, toPath: "\(path).damaged-\(stamp)\(suffix)")
        }
        Diagnostics.note("History was damaged and started afresh")
    }

    static func isBusy(_ code: Int32) -> Bool { code & 0xFF == SQLITE_BUSY || code & 0xFF == SQLITE_LOCKED }
    static func isDamaged(_ code: Int32) -> Bool { code & 0xFF == SQLITE_CORRUPT || code & 0xFF == SQLITE_NOTADB }

    private static func close(_ pointer: OpaquePointer?) {
        if let pointer { sqlite3_close(pointer) }
    }

    private func closeFile() {
        Self.close(db)
        db = nil
    }

    /// Opens the file and makes sure it holds History's table; SQLITE_OK, or the code it failed with. The
    /// connection is its own, so a background retry can try without disturbing the one in memory.
    private static func openFile(_ path: String, busyTimeout: Int32) -> (OpaquePointer?, Int32) {
        var opened: OpaquePointer?
        let result = sqlite3_open(path, &opened)
        guard result == SQLITE_OK, let opened else {
            close(opened)
            return (nil, result)
        }
        // Another Zigzag writing (an update relaunching) waits its turn instead of losing the visit.
        sqlite3_busy_timeout(opened, busyTimeout)
        exec(opened, "PRAGMA journal_mode=WAL")
        // With WAL this is still safe across a crash, without a full disk sync on every page visited.
        exec(opened, "PRAGMA synchronous=NORMAL")
        // What's cleared is overwritten, not just unlinked, so a cleared page can't be read back out of the file.
        exec(opened, "PRAGMA secure_delete=ON")
        let created = sqlite3_exec(opened, """
        CREATE TABLE IF NOT EXISTS visits (
            url TEXT PRIMARY KEY,
            host TEXT NOT NULL,
            title TEXT NOT NULL DEFAULT '',
            visit_count INTEGER NOT NULL DEFAULT 1,
            last_visit REAL NOT NULL
        )
        """, nil, nil, nil)
        guard created == SQLITE_OK else {
            close(opened)
            return (nil, created)
        }
        let readable = sqlite3_exec(opened, "SELECT 1 FROM visits LIMIT 1", nil, nil, nil)
        guard readable == SQLITE_OK else {
            close(opened)
            return (nil, readable)
        }
        exec(opened, "CREATE INDEX IF NOT EXISTS visits_last ON visits(last_visit DESC)")
        exec(opened, "CREATE INDEX IF NOT EXISTS visits_host ON visits(host)")
        // A year of history is plenty to search; older single visits go, so typing stays quick as it grows.
        exec(opened, "DELETE FROM visits WHERE last_visit < strftime('%s','now') - 31536000 AND visit_count <= 1")
        return (opened, SQLITE_OK)
    }

    // MARK: Statements, on the queue

    static var transient: sqlite3_destructor_type { unsafeBitCast(-1, to: sqlite3_destructor_type.self) }

    static func exec(_ db: OpaquePointer?, _ sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    static func bind(_ statement: OpaquePointer, _ index: Int32, _ text: String) {
        sqlite3_bind_text(statement, index, text, -1, transient)
    }

    static func escapeLike(_ word: String) -> String {
        word.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
    }

    /// Runs a statement that returns no rows; false when it couldn't be prepared or stepped to its end.
    @discardableResult
    static func run(_ db: OpaquePointer?, _ sql: String, bind: (OpaquePointer) -> Void) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        return sqlite3_step(statement) == SQLITE_DONE
    }

    /// One page's visit, added to its count as a page visited now does.
    @discardableResult
    private static func insertVisit(_ db: OpaquePointer?, url: String, host: String, title: String, count: Int32, when: Double) -> Bool {
        run(db, """
        INSERT INTO visits (url, host, title, visit_count, last_visit) VALUES (?1, ?2, ?3, ?4, ?5)
        ON CONFLICT(url) DO UPDATE SET visit_count = visit_count + ?4,
            last_visit = MAX(last_visit, ?5),
            title = CASE WHEN ?3 = '' THEN title ELSE ?3 END
        """) { statement in
            bind(statement, 1, url)
            bind(statement, 2, host)
            bind(statement, 3, title)
            sqlite3_bind_int(statement, 4, count)
            sqlite3_bind_double(statement, 5, when)
        }
    }

    @discardableResult
    private static func updateTitle(_ db: OpaquePointer?, title: String, url: String) -> Bool {
        run(db, "UPDATE visits SET title = ?1 WHERE url = ?2") { statement in
            bind(statement, 1, title)
            bind(statement, 2, url)
        }
    }

    /// The visits a statement returns, as url, title, visit_count, last_visit.
    static func query(_ db: OpaquePointer?, _ sql: String, bind: (OpaquePointer) -> Void) -> [HistoryEntry] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        return collect(statement)
    }

    static func select(_ db: OpaquePointer?, _ condition: String?, bind: (OpaquePointer) -> Void) -> [HistoryEntry] {
        query(db, "SELECT url, title, visit_count, last_visit FROM visits" + (condition.map { " WHERE " + $0 } ?? ""), bind: bind)
    }

    /// Takes pages out: what they were, and whether every one could be deleted.
    private static func take(_ pages: Pages, from db: OpaquePointer?) -> (visits: [HistoryEntry], done: Bool) {
        var visits: [HistoryEntry] = [], done = true
        for condition in pages.conditions {
            visits += select(db, condition.sql, bind: condition.bind)
            if !run(db, "DELETE FROM visits" + (condition.sql.map { " WHERE " + $0 } ?? ""), bind: condition.bind) { done = false }
        }
        return (visits, done)
    }

    /// An imported page: one already here keeps the larger count, not the sum.
    private static let importStatement = """
    INSERT INTO visits (url, host, title, visit_count, last_visit) VALUES (?1, ?2, ?3, ?4, ?5)
    ON CONFLICT(url) DO UPDATE SET visit_count = MAX(visit_count, ?4),
        last_visit = MAX(last_visit, ?5),
        title = CASE WHEN ?3 = '' THEN title ELSE ?3 END
    """

    /// Every page in one transaction, or none of them: a step or commit that fails rolls the whole batch back and
    /// reports zero imported, so a summary never says more came over than the file holds.
    static func importRows(_ rows: [ImportRow], into db: OpaquePointer?) -> HistoryImport {
        guard !rows.isEmpty else { return HistoryImport() }
        guard sqlite3_exec(db, "BEGIN", nil, nil, nil) == SQLITE_OK else {
            return HistoryImport(failed: true)
        }
        let before = pageCount(db)
        guard insert(rows, into: db), sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else {
            return rollbackImport(db)
        }
        return HistoryImport(imported: max(0, pageCount(db) - before))
    }

    /// Every row with one statement; false at the first that can't be written.
    private static func insert(_ rows: [ImportRow], into db: OpaquePointer?) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, importStatement, -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        for row in rows {
            guard sqlite3_reset(statement) == SQLITE_OK else { return false }
            bind(statement, 1, row.url)
            bind(statement, 2, row.host)
            bind(statement, 3, row.title)
            sqlite3_bind_int(statement, 4, row.count)
            sqlite3_bind_double(statement, 5, row.when)
            guard sqlite3_step(statement) == SQLITE_DONE else { return false }
        }
        return true
    }

    private static func rollbackImport(_ db: OpaquePointer?) -> HistoryImport {
        sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
        return HistoryImport(failed: true)
    }

    private static func pageCount(_ db: OpaquePointer?) -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT count(*) FROM visits", -1, &statement, nil) == SQLITE_OK, let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    /// Runs a removal on the history in every update backup too, erasing it there as here.
    static func scrub(_ files: [URL], _ sql: String) {
        for file in files {
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            var copy: OpaquePointer?
            guard sqlite3_open_v2(file.path, &copy, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { sqlite3_close(copy); continue }
            sqlite3_exec(copy, "PRAGMA secure_delete=ON", nil, nil, nil)
            sqlite3_exec(copy, sql, nil, nil, nil)
            sqlite3_exec(copy, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil)
            sqlite3_close(copy)
        }
    }

    static func collect(_ statement: OpaquePointer) -> [HistoryEntry] {
        var results: [HistoryEntry] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let cURL = sqlite3_column_text(statement, 0), let url = URL(string: String(cString: cURL)) else { continue }
            let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            results.append(HistoryEntry(url: url, title: title,
                                        visitCount: Int(sqlite3_column_int(statement, 2)),
                                        lastVisit: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))))
        }
        return results
    }
}

/// History's searches for the History page and the command bar, on a connection of their own and a queue of their own. The file is in WAL
/// mode, so reading here never waits on a visit being written (HistoryDatabase), nor holds one up.
nonisolated final class HistoryReader: @unchecked Sendable {
    private let path: String
    private let queue = DispatchQueue(label: "app.zigzag.history.search", qos: .userInitiated)
    // Only touched on `queue`.
    private var db: OpaquePointer?
    // Under `lock`: the newest search each asker (a History tab, a command bar) has made, and which one is running now.
    private let lock = NSLock()
    private var newest: [Int: Int] = [:]
    private var running: (asker: Int, ticket: Int)?
    private var tickets = 0

    init(path: String) { self.path = path }

    deinit { sqlite3_close(db) }

    func search<T: Sendable>(_ words: [String], limit: Int, asker: Int, ticket: Int? = nil, then: @escaping @Sendable ([HistoryEntry]) -> T) async -> T? {
        await read(asker: asker, ticket: ticket, { HistoryStore.runSearch(words, limit: limit, in: $0) }, then: then)
    }

    /// Every page, folded for the History page's search, kept while the file is unchanged. Only touched on `queue`.
    private var searchRows: (version: Int64, rows: [HistorySearch.Row])?

    func pageSearch<T: Sendable>(_ words: [[UInt8]], asker: Int, ticket: Int? = nil, then: @escaping @Sendable ([HistoryEntry]) -> T) async -> T? {
        await read(asker: asker, ticket: ticket, { db in HistorySearch.find(words, in: self.rows(db)) }, then: then)
    }

    /// Read again only after another connection changed the file; never kept when a newer search cut it short.
    private func rows(_ db: OpaquePointer?) -> [HistorySearch.Row] {
        let version = HistorySearch.version(of: db)
        if let searchRows, searchRows.version == version, version >= 0 { return searchRows.rows }
        let rows = HistorySearch.rows(in: db)
        searchRows = sqlite3_errcode(db) == SQLITE_INTERRUPT ? nil : (version, rows)
        return rows
    }

    /// Claims the newest ticket for `asker` and cancels its previous read, whose answer would be dropped anyway.
    func claim(_ asker: Int) -> Int {
        lock.withLock {
            tickets += 1
            newest[asker] = tickets
            if let running, running.asker == asker { sqlite3_interrupt(db) }
            return tickets
        }
    }

    /// Runs `lookup` on this connection (nil when the file can't be opened), then `then` with its result. `ticket`:
    /// claimed at ask time, else claimed now.
    func read<R, T: Sendable>(asker: Int, ticket: Int? = nil, _ lookup: @escaping @Sendable (OpaquePointer?) -> R, then: @escaping @Sendable (R) -> T) async -> T? {
        let ticket = ticket ?? claim(asker)
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.run(lookup, asker: asker, ticket: ticket, then: then))
            }
        }
    }

    private func run<R, T>(_ lookup: (OpaquePointer?) -> R, asker: Int, ticket: Int, then: (R) -> T) -> T? {
        // Typed over before it started: never run at all.
        guard isNewest(asker, ticket) else { return nil }
        if db == nil {
            var opened: OpaquePointer?
            if sqlite3_open_v2(path, &opened, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
                sqlite3_busy_timeout(opened, 2000)
                lock.withLock { db = opened }
            } else {
                sqlite3_close(opened)
            }
        }
        lock.withLock { running = (asker, ticket) }
        let found = lookup(db)
        lock.withLock { running = nil }
        guard isNewest(asker, ticket) else { return nil }
        let shaped = then(found)
        return isNewest(asker, ticket) ? shaped : nil
    }

    private func isNewest(_ asker: Int, _ ticket: Int) -> Bool { lock.withLock { newest[asker] == ticket } }
}

extension String {
    /// A host without its leading "www.", as Zigzag shows and compares sites.
    nonisolated var withoutWWW: String { hasPrefix("www.") ? String(dropFirst(4)) : self }
}
