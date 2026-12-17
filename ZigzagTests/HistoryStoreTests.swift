import Foundation
import SQLite3
import Testing
import os
@testable import Zigzag

/// History's own file: a damaged one is set aside and history goes on, rather than quietly stopping for good.
@MainActor @Suite(.serialized)
struct HistoryStoreTests {
    @Test func aSiteIsNamedWithoutItsWWW() {
        #expect("www.example.com".withoutWWW == "example.com")
        #expect("example.com".withoutWWW == "example.com")
        #expect("www2.example.com".withoutWWW == "www2.example.com")
        #expect("wwwexample.com".withoutWWW == "wwwexample.com")
        #expect(HistoryStore.normalizedHost(URL(string: "https://WWW.Example.com/a")!) == "example.com")
    }

    @Test func aPDFIsListedByItsFileName() throws {
        // Untitled web PDFs are named by filename in History, not the site.
        let pdf = try #require(URL(string: "https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf"))
        #expect(HistoryStore.shownTitle("", url: pdf) == "dummy.pdf")
        let spaced = try #require(URL(string: "https://example.com/files/Shanghai%20Guide.PDF"))
        #expect(HistoryStore.shownTitle("", url: spaced) == "Shanghai Guide.PDF")
        #expect(HistoryStore.shownTitle("", url: URL(fileURLWithPath: "/Users/me/notes.html")) == "notes.html")
        // A real title wins; with neither, the site.
        #expect(HistoryStore.shownTitle("Dummy PDF file", url: pdf) == "Dummy PDF file")
        #expect(HistoryStore.shownTitle("", url: try #require(URL(string: "https://www.w3.org/"))) == "www.w3.org")
        #expect(HistoryStore.fileName(of: try #require(URL(string: "https://example.com/about"))) == nil)
    }

    /// A PDF without a .pdf path uses the server's filename, else the site, in tabs and History; never "download".
    @Test func aPDFIsNamedByWhatItCameWith() throws {
        let download = try #require(URL(string: "https://example.com/download?id=5"))
        func response(_ disposition: String?) -> HTTPURLResponse? {
            HTTPURLResponse(url: download, statusCode: 200, httpVersion: "HTTP/1.1",
                            headerFields: ["Content-Type": "application/pdf"].merging(disposition.map { ["Content-Disposition": $0] } ?? [:]) { $1 })
        }
        let named = try #require(response("inline; filename=\"Quarterly Report.pdf\""))
        #expect(HistoryStore.suggestedName(of: named) == "Quarterly Report.pdf")
        #expect(HistoryStore.pdfName(of: download, suggested: HistoryStore.suggestedName(of: named)) == "Quarterly Report.pdf")
        // No filename given: the site, not the last path component.
        let bare = try #require(response(nil))
        #expect(HistoryStore.suggestedName(of: bare) == nil)
        #expect(HistoryStore.pdfName(of: download, suggested: nil) == "example.com")
        #expect(HistoryStore.suggestedName(of: try #require(response("inline"))) == nil)
        // A .pdf path keeps its name when the server gives none.
        let file = try #require(URL(string: "https://example.com/files/Shanghai%20Guide.pdf"))
        #expect(HistoryStore.pdfName(of: file, suggested: nil) == "Shanghai Guide.pdf")
        #expect(HistoryStore.pdfName(of: file, suggested: "guide-2026.pdf") == "guide-2026.pdf")
    }

    @Test func startsAfreshFromADamagedFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite")
        try Data(repeating: 0x5A, count: 8192).write(to: file)

        let store = HistoryStore(path: file.path)
        store.recordVisit(url: URL(string: "https://example.com/")!, title: "Example", at: Date(), count: 1)
        #expect(store.search("example").count == 1)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.hasPrefix("History.sqlite.damaged-") })
    }

    /// A file another connection holds locked: History waits, then runs in memory for the session, never setting it aside.
    @Test func aBusyFileIsKeptNotSetAside() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite").path
        let holder = try Self.lockedConnection(file, keeping: "https://kept.example/")
        defer { sqlite3_close(holder) }

        let database = HistoryDatabase(path: file, busyWaits: [0.01, 0.01], busyTimeout: 20)
        database.write { db in HistoryDatabase.run(db, "INSERT INTO visits (url, host, last_visit) VALUES ('https://new.example/', 'new.example', strftime('%s','now'))") { _ in } }
        #expect(database.sync { HistoryDatabase.select($0, nil) { _ in } }.map(\.url.absoluteString) == ["https://new.example/"])

        sqlite3_exec(holder, "COMMIT", nil, nil, nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!names.contains { $0.contains("damaged") })
        let reopened = HistoryDatabase(path: file)
        #expect(reopened.sync { HistoryDatabase.select($0, nil) { _ in } }.map(\.url.absoluteString) == ["https://kept.example/"])
    }

    /// A lock let go while History waits: it opens the file itself.
    @Test func aFileLetGoWhileWaitingOpens() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite").path
        let holder = try Self.lockedConnection(file, keeping: "https://kept.example/")
        defer { sqlite3_close(holder) }

        let database = HistoryDatabase(path: file, busyWaits: Array(repeating: 0.05, count: 200), busyTimeout: 20)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { sqlite3_exec(holder, "COMMIT", nil, nil, nil) }
        #expect(database.sync { HistoryDatabase.select($0, nil) { _ in } }.map(\.url.absoluteString) == ["https://kept.example/"])
        #expect(HistoryDatabase.isBusy(SQLITE_BUSY) && HistoryDatabase.isBusy(SQLITE_LOCKED) && !HistoryDatabase.isDamaged(SQLITE_BUSY))
        #expect(HistoryDatabase.isDamaged(SQLITE_NOTADB) && HistoryDatabase.isDamaged(SQLITE_CORRUPT) && !HistoryDatabase.isDamaged(SQLITE_CANTOPEN))
    }

    /// A second connection that's written a visit and holds the file locked, readers too, until COMMIT.
    private static func lockedConnection(_ file: String, keeping url: String) throws -> OpaquePointer? {
        var holder: OpaquePointer?
        try #require(sqlite3_open(file, &holder) == SQLITE_OK)
        try #require(sqlite3_exec(holder, "CREATE TABLE visits (url TEXT PRIMARY KEY, host TEXT NOT NULL, title TEXT NOT NULL DEFAULT '', visit_count INTEGER NOT NULL DEFAULT 1, last_visit REAL NOT NULL)", nil, nil, nil) == SQLITE_OK)
        try #require(sqlite3_exec(holder, "INSERT INTO visits (url, host, last_visit) VALUES ('\(url)', 'kept.example', \(Date().timeIntervalSince1970))", nil, nil, nil) == SQLITE_OK)
        try #require(sqlite3_exec(holder, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)
        return holder
    }

    /// URL changes without a load (pushState) are kept in History but don't count as visits.
    @Test func anAddressAPageChangesItselfIsNoVisit() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        #expect(Tab.visitCount(countsVisit: true) == 1)
        #expect(Tab.visitCount(countsVisit: false) == 0)
        store.recordVisit(url: URL(string: "https://bank.example/")!, title: "Bank", at: Date(), count: Tab.visitCount(countsVisit: true))
        store.recordVisit(url: URL(string: "https://bank.example/")!, title: "Bank", at: Date(), count: Tab.visitCount(countsVisit: true))
        for n in 0..<50 {
            let pushed = URL(string: "https://bankk.example/\(n % 2)")!
            store.recordVisit(url: pushed, title: "Bank", at: Date(), count: Tab.visitCount(countsVisit: n == 0))
        }
        let found = store.search("bank")
        #expect(found.first?.url.host() == "bank.example")
        #expect(found.first { $0.url.host() == "bankk.example" && $0.url.path == "/1" }?.visitCount == 0)
    }

    /// Each profile's history is a file of its own: what's visited in one isn't found in, or removed from, another.
    @Test func twoProfilesHistoriesStayApart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let work = UUID()
        let first = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        let second = HistoryStore(path: folder.appendingPathComponent("Work.sqlite").path, profile: work)
        let shared = URL(string: "https://example.com/both")!
        first.recordVisit(url: shared, title: "Both", at: Date(), count: 1)
        first.recordVisit(url: URL(string: "https://example.com/home")!, title: "Home", at: Date(), count: 1)
        second.recordVisit(url: shared, title: "Both", at: Date(), count: 1)
        second.recordVisit(url: URL(string: "https://example.com/office")!, title: "Office", at: Date(), count: 1)

        #expect(first.search("office").isEmpty && second.search("home").isEmpty)
        #expect(first.completionSites(for: "example").count == 1)

        let removal = second.remove([shared])
        #expect(removal.profile == work && removal.visits.map(\.url) == [shared])
        #expect(first.search("both").count == 1 && second.search("both").isEmpty)
        second.restore(removal)
        #expect(second.search("both").count == 1)
    }

    /// The History page searches off the main thread: the same answer as the command bar's search, and a search the
    /// same tab typed over answers nothing, while another tab's goes on.
    @Test func searchesOffTheMainThreadAndTheNewestWins() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite")
        let store = HistoryStore(path: file.path)
        store.recordVisit(url: URL(string: "https://example.com/a")!, title: "上海 天气", at: Date(), count: 3)
        store.recordVisit(url: URL(string: "https://example.com/b")!, title: "Example B", at: Date(), count: 1)
        store.recordVisit(url: URL(string: "https://other.org/")!, title: "Other", at: Date(), count: 1)

        let urls = await store.search("Example", limit: 10, asker: 1) { $0.map(\.url) }
        #expect(urls == store.search("Example", limit: 10).map(\.url))
        #expect(await store.search("上海", limit: 10, asker: 1) { $0.count } == 1)
        #expect(await store.pageSearch("上海", asker: 1) { $0.count } == 1)
        #expect(await store.pageSearch("example", asker: 1) { Set($0.map(\.url)) } == urls.map(Set.init))

        let reader = HistoryReader(path: file.path)
        let started = DispatchSemaphore(value: 0), proceed = DispatchSemaphore(value: 0)
        let first = Task.detached {
            await reader.search(["example"], limit: 10, asker: 1) { found in started.signal(); proceed.wait(); return found.count }
        }
        await Task.detached { wait(for: started) }.value
        let second = Task.detached { await reader.search(["example"], limit: 10, asker: 1) { $0.count } }
        let otherTab = Task.detached { await reader.search(["other"], limit: 10, asker: 2) { $0.count } }
        try await Task.sleep(for: .milliseconds(200))
        proceed.signal()
        #expect(await first.value == nil)
        #expect(await second.value == 2)
        #expect(await otherTab.value == 1)
    }

    /// A page that can't be saved partway through an import rolls the whole import back, so nothing is claimed.
    @Test func anImportThatFailsPartwayChangesNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite")
        try Self.makeTable(at: file.path, trigger: """
        CREATE TRIGGER refuse_bad BEFORE INSERT ON visits WHEN NEW.url = 'https://bad.example/'
        BEGIN SELECT RAISE(ABORT, 'refused'); END
        """)

        let store = HistoryStore(path: file.path)
        let now = Date()
        let result = store.importVisits([(URL(string: "https://good.example/")!, "Good", 1, now),
                                         (URL(string: "https://bad.example/")!, "Bad", 1, now),
                                         (URL(string: "https://later.example/")!, "Later", 1, now)])
        #expect(result.failed)
        #expect(result.imported == 0)
        #expect(store.recent(limit: 10).isEmpty)
        #expect(try Self.rows(at: file.path).isEmpty)
    }

    /// A commit that fails is rolled back too, not counted as pages brought over.
    @Test func anImportWhoseCommitFailsChangesNothing() throws {
        var db: OpaquePointer?
        try #require(sqlite3_open(":memory:", &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try #require(sqlite3_exec(db, """
        CREATE TABLE visits (
            url TEXT PRIMARY KEY,
            host TEXT NOT NULL,
            title TEXT NOT NULL DEFAULT '',
            visit_count INTEGER NOT NULL DEFAULT 1,
            last_visit REAL NOT NULL
        )
        """, nil, nil, nil) == SQLITE_OK)
        sqlite3_commit_hook(db, refuseCommit, nil)
        let result = HistoryDatabase.importRows([(url: "https://example.com/", host: "example.com", title: "Example", count: 1, when: 0)],
                                                into: db)
        #expect(result.failed)
        #expect(result.imported == 0)
        #expect(HistoryDatabase.select(db, nil) { _ in }.isEmpty)
    }

    /// One import takes only so many pages, and says how many it left out.
    @Test func anImportOverItsCapReportsWhatItLeftOut() {
        let store = HistoryStore(path: ":memory:")
        let visits = (0..<5).map { (URL(string: "https://example.com/\($0)")!, "Page \($0)", 1, Date()) }
        let result = store.importVisits(visits, limit: 3)
        #expect(!result.failed)
        #expect(result.imported == 3)
        #expect(result.skipped == 2)
        #expect(store.recent(limit: 10).count == 3)
    }

    /// While History's file is busy, an import says it failed instead of counting pages that would be dropped when it opens.
    @Test func anImportWhileTheFileIsBusySaysItFailed() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite").path
        let holder = try Self.lockedConnection(file, keeping: "https://kept.example/")
        defer { sqlite3_close(holder) }

        // A retry far off, so the file stays busy for the whole test.
        let store = HistoryStore(path: file, busyWaits: [0.01], busyTimeout: 20, retryWaits: [30])
        let result = store.importVisits([(URL(string: "https://example.com/")!, "Example", 1, Date())])
        #expect(result.failed)
        #expect(result.imported == 0)
        #expect(store.recent(limit: 10).isEmpty)
    }

    /// Pages visited while the file is busy are written once it opens, with the history already there left as it was.
    @Test func pagesVisitedWhileTheFileIsBusyAreSavedWhenItOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite").path
        var holder: OpaquePointer? = try Self.lockedConnection(file, keeping: "https://kept.example/")
        defer { if let holder { sqlite3_close(holder) } }
        let notices = OSAllocatedUnfairLock(initialState: 0)
        let token = NotificationCenter.default.addObserver(forName: HistoryStore.historyOnlyInMemory, object: nil, queue: nil) { _ in
            notices.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        // A high notice threshold: this test is about the pages, not the notice, even if a retry runs before the lock
        // is let go on a busy machine.
        let store = HistoryStore(path: file, busyWaits: [0.01], busyTimeout: 20, retryWaits: [0.3, 0.05, 0.05],
                                 retriesBeforeNotice: 100)
        #expect(store.recent(limit: 10).isEmpty)
        let new = URL(string: "https://new.example/")!
        store.recordVisit(url: new, title: "New", at: Date(), count: 1)
        store.updateTitle("New title", for: new)
        #expect(store.recent(limit: 10).map(\.url) == [new])

        #expect(sqlite3_exec(holder, "COMMIT", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(holder)
        holder = nil
        var stored: [(url: String, title: String, count: Int)] = []
        func saved() -> Bool { stored.contains { $0.url == new.absoluteString && $0.title == "New title" } }
        for _ in 0..<100 where !saved() {
            try await Task.sleep(for: .milliseconds(25))
            stored = (try? Self.rows(at: file)) ?? []
        }
        #expect(stored.map(\.url).sorted() == ["https://kept.example/", new.absoluteString].sorted())
        #expect(stored.first { $0.url == new.absoluteString }?.title == "New title")
        #expect(notices.withLock { $0 } == 0)
    }

    /// A page taken out while the file is busy isn't written to it when it opens; one put back with ⌘Z is.
    @Test func pagesTakenOutWhileTheFileIsBusyStayOut() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite").path
        var holder: OpaquePointer? = try Self.lockedConnection(file, keeping: "https://kept.example/")
        defer { if let holder { sqlite3_close(holder) } }

        let store = HistoryStore(path: file, busyWaits: [0.01], busyTimeout: 20, retryWaits: [0.3, 0.05, 0.05],
                                 retriesBeforeNotice: 100)
        let gone = URL(string: "https://gone.example/")!, site = URL(string: "https://site.example/a")!
        let back = URL(string: "https://back.example/")!, stays = URL(string: "https://stays.example/")!
        for url in [gone, site, back, stays] { store.recordVisit(url: url, title: "Page", at: Date(), count: 1) }
        _ = store.remove([gone])
        _ = store.remove(host: "site.example")
        store.restore(store.remove([back]))
        #expect(Set(store.recent(limit: 10).map(\.url)) == [back, stays])

        #expect(sqlite3_exec(holder, "COMMIT", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(holder)
        holder = nil
        var stored: [String] = []
        for _ in 0..<100 where !stored.contains(stays.absoluteString) {
            try await Task.sleep(for: .milliseconds(25))
            stored = ((try? Self.rows(at: file)) ?? []).map(\.url)
        }
        #expect(Set(stored) == ["https://kept.example/", back.absoluteString, stays.absoluteString])
    }

    /// A file still busy after its first background retry is tried again, and says once that pages are only in memory.
    @Test func whenTheFileStaysBusyTheAppIsToldOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("History.sqlite").path
        let holder = try Self.lockedConnection(file, keeping: "https://kept.example/")
        defer { sqlite3_close(holder) }
        let notices = OSAllocatedUnfairLock(initialState: 0)
        let token = NotificationCenter.default.addObserver(forName: HistoryStore.historyOnlyInMemory, object: nil, queue: nil) { _ in
            notices.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let store = HistoryStore(path: file, busyWaits: [0.01], busyTimeout: 20, retryWaits: [0.02, 0.02, 0.02, 0.02])
        #expect(store.recent(limit: 10).isEmpty)
        for _ in 0..<100 where notices.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(notices.withLock { $0 } == 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.recent(limit: 10).isEmpty)
        #expect(notices.withLock { $0 } == 1)
    }

    /// A table to test imports against, and a trigger to make one page fail.
    private static func makeTable(at path: String, trigger: String) throws {
        var db: OpaquePointer?
        try #require(sqlite3_open(path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try #require(sqlite3_exec(db, """
        CREATE TABLE visits (
            url TEXT PRIMARY KEY,
            host TEXT NOT NULL,
            title TEXT NOT NULL DEFAULT '',
            visit_count INTEGER NOT NULL DEFAULT 1,
            last_visit REAL NOT NULL
        )
        """, nil, nil, nil) == SQLITE_OK)
        try #require(sqlite3_exec(db, trigger, nil, nil, nil) == SQLITE_OK)
    }

    /// What the file itself holds, read past the store's own connection.
    private static func rows(at path: String) throws -> [(url: String, title: String, count: Int)] {
        var db: OpaquePointer?
        try #require(sqlite3_open(path, &db) == SQLITE_OK)
        // The store writes from its own queue while the tests poll; wait for that write instead of failing the read.
        sqlite3_busy_timeout(db, 5000)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        try #require(sqlite3_prepare_v2(db, "SELECT url, title, visit_count FROM visits ORDER BY url", -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        var rows: [(url: String, title: String, count: Int)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let url = sqlite3_column_text(statement, 0) else { continue }
            let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            rows.append((String(cString: url), title, Int(sqlite3_column_int(statement, 2))))
        }
        return rows
    }
}

/// A commit that always fails, for an import's rollback.
nonisolated private func refuseCommit(_ context: UnsafeMutableRawPointer?) -> Int32 { 1 }

/// Waits on a semaphore from a plain function: async code may not.
nonisolated private func wait(for semaphore: DispatchSemaphore) { semaphore.wait() }
