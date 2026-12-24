import AppKit
import Foundation
import SQLite3
import Testing
import WebKit
@testable import Zigzag

/// Lets the main queue run what was put on it for `seconds`.
@MainActor private func settle(_ seconds: Double = 0.05) async {
    try? await Task.sleep(for: .seconds(seconds))
}

/// Work that came in bursts on the main thread (#89) runs once for the burst.
@MainActor struct CoalescerTests {
    @Test func aBurstRunsOnceAtTheNextTurn() async {
        let coalescer = Coalescer()
        var runs = 0
        for _ in 0..<200 { coalescer.schedule { runs += 1 } }
        #expect(runs == 0)
        #expect(coalescer.isPending)
        await settle()
        #expect(runs == 1)
        #expect(!coalescer.isPending)
    }

    @Test func aDelayedBurstRunsOnceAfterTheDelay() async {
        let coalescer = Coalescer()
        var runs = 0
        for _ in 0..<100 { coalescer.schedule(after: 0.1) { runs += 1 } }
        await settle(0.03)
        #expect(runs == 0)
        await settle(0.2)
        #expect(runs == 1)
    }

    @Test func askingForSoonerBringsItForward() async {
        let coalescer = Coalescer()
        var runs = 0
        coalescer.schedule(after: 5) { runs += 1 }
        coalescer.schedule { runs += 1 }
        await settle()
        #expect(runs == 1)
        // The later one was folded in, not left to run again.
        #expect(!coalescer.isPending)
    }

    @Test func aBurstThatNeverStopsStillRuns() async {
        let coalescer = Coalescer()
        var runs = 0
        let start = Date()
        while Date().timeIntervalSince(start) < 0.35 {
            coalescer.schedule(after: 0.1) { runs += 1 }
            await settle(0.01)
        }
        // A Debouncer would still be waiting for a pause.
        #expect(runs >= 1)
    }

    @Test func cancelledNeverRuns() async {
        let coalescer = Coalescer()
        var runs = 0
        coalescer.schedule { runs += 1 }
        coalescer.cancel()
        await settle()
        #expect(runs == 0)
    }

    @available(macOS 15.4, *)
    @Test func aButtonUpdateConcernsOnlyTheTabShownOrEveryTab() {
        let shown = NSObject(), other = NSObject()
        #expect(ExtensionCenter.update(for: nil, concerns: shown))
        #expect(ExtensionCenter.update(for: shown, concerns: shown))
        #expect(!ExtensionCenter.update(for: other, concerns: shown))
        #expect(!ExtensionCenter.update(for: other, concerns: nil))
    }

    @available(macOS 15.4, *)
    @Test func manyChangesInOneTurnAreSaidOnce() async {
        var heard = 0
        let token = ExtensionCenter.changed.observe { heard += 1 }
        for _ in 0..<50 { ExtensionCenter.noteChanged() }
        #expect(heard == 0)
        await settle()
        #expect(heard == 1)
        token.cancel()
    }
}

/// What extensions' files say is read once and kept until Zigzag changes them (#89): every web view made and every
/// sign-in field focused asked again, a dozen file reads each.
@MainActor struct ExtensionReadCacheTests {
    private let packageKeys = ["version", "pendingVersion", "unpackedPath"]
    private let stateKeys = ["enabled", "grantedPermissions", "grantedMatchPatterns", "siteAccess", "accessSites"]

    private func file() throws -> URL {
        try FileManager.default.scratchFolder("zigzag-cache").appendingPathComponent("state.json")
    }

    @Test func askingAgainReadsNothing() throws {
        let file = try file()
        ExtensionStore.write(ExtensionInstalls.State(enabled: true), keys: stateKeys, to: file)
        let before = ExtensionStore.reads
        for _ in 0..<100 { #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file)?.enabled == true) }
        #expect(ExtensionStore.reads == before + 1)
    }

    @Test func aMissingFileIsRememberedAsMissing() throws {
        let file = try file()
        let before = ExtensionStore.reads
        for _ in 0..<10 { #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file) == nil) }
        #expect(ExtensionStore.reads == before + 1)
    }

    @Test func eachKindOfRecordInOneFileIsItsOwn() throws {
        let file = try file()
        ExtensionStore.write(ExtensionStore.Package(version: "1.0"), keys: packageKeys, to: file)
        ExtensionStore.write(ExtensionInstalls.State(enabled: false), keys: stateKeys, to: file)
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.version == "1.0")
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file)?.enabled == false)
    }

    @Test func aWriteIsSeenAtOnce() throws {
        let file = try file()
        ExtensionStore.write(ExtensionInstalls.State(enabled: true), keys: stateKeys, to: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file)?.enabled == true)
        ExtensionStore.write(ExtensionInstalls.State(enabled: false), keys: stateKeys, to: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file)?.enabled == false)
    }

    @Test func removingIsSeenAtOnce() throws {
        let file = try file()
        ExtensionStore.write(ExtensionStore.Package(version: "1.0"), keys: packageKeys, to: file)
        ExtensionStore.write(ExtensionInstalls.State(), keys: stateKeys, to: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file) != nil)
        ExtensionStore.remove(keys: stateKeys, from: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file) == nil)
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.version == "1.0")
    }

    @Test func aChangeMadeElsewhereIsReadOnceForgotten() throws {
        let file = try file()
        ExtensionStore.write(ExtensionStore.Package(version: "1.0"), keys: packageKeys, to: file)
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.version == "1.0")
        try Data(#"{"version":"2.0"}"#.utf8).write(to: file)
        // Coming to the front, or Zigzag removing a folder, forgets what was read.
        ExtensionStore.forgetWhatWasRead()
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.version == "2.0")
    }

    /// A folder or a rebuilt .crx can ask for more under the version it had.
    @Test func whatAnExtensionAsksForIsReadAgainUnderTheSameVersion() throws {
        let folder = try FileManager.default.scratchFolder("zigzag-asks"), id = "asks-for-more-test"
        ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
        ExtensionStore.forgetWhatWasRead()
        defer {
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
        }
        let manifest = folder.appendingPathComponent("manifest.json")
        func write(_ permissions: String) throws {
            try Data(#"{"manifest_version":3,"name":"Asks","version":"1.0",\#(permissions)}"#.utf8).write(to: manifest)
            ExtensionStore.forgetWhatWasRead()
        }
        try write(#""permissions":["storage"]"#)
        ExtensionStore.save(ExtensionStore.Package(version: "1.0", unpackedPath: folder.path), for: id)
        #expect(ExtensionStore.declaredPermissions(id).required == ["storage"])
        try write(#""permissions":["storage","history"],"optional_permissions":["tabs"]"#)
        #expect(ExtensionStore.declaredPermissions(id).required == ["storage", "history"])
        #expect(ExtensionStore.declaredPermissions(id).optional == ["tabs"])
        // Its folder is being rebuilt: what it asked for before.
        try FileManager.default.removeItem(at: manifest)
        ExtensionStore.forgetWhatWasRead()
        #expect(ExtensionStore.declaredPermissions(id).required == ["storage", "history"])
    }

    @Test func anAnswerWorkedOutIsKeptUntilTheFilesChange() throws {
        var remembered = Remembered<Int>()
        var made = 0
        let generation = ExtensionStore.generation
        for _ in 0..<5 { _ = remembered.value(at: generation) { made += 1; return made } }
        #expect(made == 1)
        let file = try file()
        ExtensionStore.write(ExtensionInstalls.State(), keys: stateKeys, to: file)
        #expect(ExtensionStore.generation != generation)
        #expect(remembered.value(at: ExtensionStore.generation) { made += 1; return made } == 2)
    }
}

/// Tabs going to sleep together go a few at a time, in the order they were chosen (#89).
@MainActor struct StagedSleepTests {
    @Test func nothingRunsInsideTheCaller() {
        let queue = StagedQueue<Int>(perStep: 2, interval: 0.1)
        var ran: [Int] = []
        for i in 0..<5 { queue.add(i) { ran.append(i) } }
        #expect(ran.isEmpty)
        #expect(queue.pending == [0, 1, 2, 3, 4])
    }

    @Test func twoAtATimeInOrder() async {
        let queue = StagedQueue<Int>(perStep: 2, interval: 0.4)
        var ran: [Int] = []
        for i in 0..<7 { queue.add(i) { ran.append(i) } }
        await settle(0.1)
        #expect(ran == [0, 1])
        await settle(1.5)
        #expect(ran == Array(0..<7))
        #expect(queue.pending.isEmpty)
    }

    @Test func addedAgainKeepsItsPlaceAndRunsOnceWithTheNewerWork() async {
        let queue = StagedQueue<String>(perStep: 1, interval: 0.02)
        var ran: [String] = []
        queue.add("a") { ran.append("a1") }
        queue.add("b") { ran.append("b") }
        queue.add("a") { ran.append("a2") }
        #expect(queue.pending == ["a", "b"])
        await settle(0.2)
        #expect(ran == ["a2", "b"])
    }

    @Test func removedNeverRuns() async {
        let queue = StagedQueue<Int>(perStep: 2, interval: 0.02)
        var ran: [Int] = []
        for i in 0..<3 { queue.add(i) { ran.append(i) } }
        queue.remove(1)
        await settle(0.2)
        #expect(ran == [0, 2])
    }

    @Test func aRepeatedWarningLooksAgainOnlyAfterAWhileOrWhenMemoryGetsShorter() {
        let now = Date()
        #expect(TabSleep.looksAgain(at: now, lastLook: nil, lastLevel: .normal, level: .low))
        #expect(!TabSleep.looksAgain(at: now, lastLook: now.addingTimeInterval(-5), lastLevel: .low, level: .low))
        #expect(TabSleep.looksAgain(at: now, lastLook: now.addingTimeInterval(-5), lastLevel: .low, level: .critical))
        #expect(!TabSleep.looksAgain(at: now, lastLook: now.addingTimeInterval(-5), lastLevel: .critical, level: .critical))
        #expect(TabSleep.looksAgain(at: now, lastLook: now.addingTimeInterval(-31), lastLevel: .critical, level: .low))
    }

    @Test func cleaningTextStillCutsAddressesAndEmails() {
        let text = "Failed https://example.com/reset?token=abc for me@example.org"
        #expect(Diagnostics.clean(text) == "Failed example.com for (email)")
        // Made once, used many times: a thousand notes take no time to speak of.
        let start = Date()
        for _ in 0..<1000 { _ = Diagnostics.clean(text) }
        #expect(Date().timeIntervalSince(start) < 1)
    }
}

/// The session is written off the main thread, and only when it says something new (#89).
struct SessionSaveTests {
    private func file() throws -> URL {
        try FileManager.default.scratchFolder("zigzag-session").appendingPathComponent("Session.json")
    }

    private func state(_ url: String, title: String = "Page") -> SessionState {
        let tab = SessionState.TabState(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, url: URL(string: url), title: title,
                                        lastActivated: Date(timeIntervalSince1970: 100), createdAt: Date(timeIntervalSince1970: 50))
        let space = SessionState.SpaceTabs(spaceID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, tabs: [tab], selectedTabID: tab.id)
        let window = SessionState.WindowState(frame: [0, 0, 800, 600], sidebarVisible: true, sidebarWidth: 240,
                                              currentSpaceID: space.spaceID, spaces: [space], bookmarkTabs: [])
        return SessionState(windows: [window])
    }

    @Test func theSameSessionIsWrittenOnce() throws {
        let file = try file(), writer = SessionFileWriter()
        #expect(writer.write(state("https://example.com/a"), to: file))
        #expect(!writer.write(state("https://example.com/a"), to: file))
        #expect(JSONStore.load(SessionState.self, from: file)?.windows.first?.spaces.first?.tabs.first?.url?.absoluteString == "https://example.com/a")
    }

    @Test func aChangedSessionIsWritten() throws {
        let file = try file(), writer = SessionFileWriter()
        writer.write(state("https://example.com/a"), to: file)
        #expect(writer.write(state("https://example.com/b"), to: file))
        #expect(writer.write(state("https://example.com/b", title: "Renamed"), to: file))
        #expect(JSONStore.load(SessionState.self, from: file)?.windows.first?.spaces.first?.tabs.first?.title == "Renamed")
    }

    @Test func aWriteThatFailedIsTriedAgain() throws {
        let writer = SessionFileWriter()
        let nowhere = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/Session.json")
        #expect(!writer.write(state("https://example.com/a"), to: nowhere))
        let file = try file()
        #expect(writer.write(state("https://example.com/a"), to: file))
    }

    @Test func writtenOffTheMainThreadInOrder() async throws {
        let file = try file(), writer = SessionFileWriter()
        let queue = DispatchQueue(label: "test.session")
        for i in 0..<20 {
            let next = state("https://example.com/\(i)")
            queue.async { writer.write(next, to: file) }
        }
        await withCheckedContinuation { done in queue.async { done.resume() } }
        #expect(JSONStore.load(SessionState.self, from: file)?.windows.first?.spaces.first?.tabs.first?.url?.absoluteString == "https://example.com/19")
    }
}

/// A site learned dark puts new scripts only into the pages going to that site (#89).
struct DarkPagesReinstallTests {
    @Test func onlyThePageGoingToASiteThatChangedGetsANewScript() {
        let given: Set<String> = ["dark.test"]
        // Some other site was learned: nothing the page going to example.com reads has changed.
        #expect(!DarkPages.siteChanged("example.com", given: given, now: ["dark.test", "other.test"]))
        // Its own site joined, or left, the list.
        #expect(DarkPages.siteChanged("other.test", given: given, now: ["dark.test", "other.test"]))
        #expect(DarkPages.siteChanged("dark.test", given: given, now: []))
        #expect(!DarkPages.siteChanged("dark.test", given: given, now: given))
        // A page with no site (a blank page) reads none of it.
        #expect(!DarkPages.siteChanged(nil, given: given, now: []))
    }
}

/// History is written on a queue of its own, in order, and read after what was written before (#89).
@MainActor struct HistoryQueueTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-queue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func whatWasJustRecordedIsFound() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        for i in 0..<50 { store.recordVisit(url: URL(string: "https://example.com/\(i)")!, title: "Page \(i)") }
        store.updateTitle("Renamed", for: URL(string: "https://example.com/7")!)
        #expect(store.search("example", limit: 100).count == 50)
        #expect(store.item(for: URL(string: "https://example.com/7")!)?.entry.title == "Renamed")
    }

    @Test func clearingComesAfterTheVisitsBeforeIt() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        for i in 0..<20 { store.recordVisit(url: URL(string: "https://example.com/\(i)")!, title: nil) }
        let removal = store.remove()
        // Every visit recorded before it went with it: none lands after and stays.
        #expect(removal.visits.count == 20)
        #expect(store.recent(limit: 50).isEmpty)
        store.recordVisit(url: URL(string: "https://example.com/after")!, title: nil)
        #expect(store.recent(limit: 50).map(\.url.absoluteString) == ["https://example.com/after"])
    }

    @Test func aVisitDoesntWaitForAnotherConnectionsLock() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("History.sqlite").path
        let store = HistoryStore(path: path)
        _ = store.recent()
        // Another Zigzag (an update relaunching) holding the file: the main thread used to wait up to two seconds.
        var other: OpaquePointer?
        #expect(sqlite3_open(path, &other) == SQLITE_OK)
        #expect(sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
        let started = Date()
        for i in 0..<5 { store.recordVisit(url: URL(string: "https://example.com/\(i)")!, title: nil) }
        let took = Date().timeIntervalSince(started)
        #expect(took < 0.05, "recording took \(Int(took * 1000)) ms")
        sqlite3_exec(other, "COMMIT", nil, nil, nil)
        sqlite3_close(other)
        #expect(store.recent(limit: 10).count == 5)
    }

    @Test func anExtensionHearsOfAVisitOnceItCanBeLookedUp() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        var found: [String] = []
        store.onVisit = { url in if store.item(for: url) != nil { found.append(url.absoluteString) } }
        store.recordVisit(url: URL(string: "https://example.com/heard")!, title: "Heard")
        #expect(found.isEmpty)
        // Waits for the write to land, which can take a moment under load.
        for _ in 0..<40 where found.isEmpty { await settle(0.05) }
        #expect(found == ["https://example.com/heard"])
        store.onVisit = nil
    }

    @Test func aSearchOffTheMainThreadFindsWhatWasJustRecorded() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        for i in 0..<10 { store.recordVisit(url: URL(string: "https://example.com/\(i)")!, title: nil) }
        #expect(await store.search("example", limit: 20, asker: 1) { $0.count } == 10)
    }
}

/// An extension listing tabs asks each one's place: worked out once for all of them (#89).
@MainActor struct ExtensionTabPlaceTests {
    @Test func eachPlaceIsWhereFirstIndexFindsIt() {
        let a = NSObject(), b = NSObject(), c = NSObject()
        let list = [a, b, a, c]
        let places = TabManager.places(list)
        for item in [a, b, c] { #expect(places[ObjectIdentifier(item)] == list.firstIndex { $0 === item }) }
        #expect(places[ObjectIdentifier(NSObject())] == nil)
    }

    @Test func aLongListIsGoneThroughOnce() {
        let list = (0..<5000).map { _ in NSObject() }
        let started = Date()
        let places = TabManager.places(list)
        #expect(places.count == 5000)
        #expect(places[ObjectIdentifier(list[4999])] == 4999)
        #expect(Date().timeIntervalSince(started) < 0.5)
    }
}

/// What Zigzag did on the main thread as it opened, done off it (#89).
@MainActor struct LaunchWorkTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-launch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func serviceWorkersAreForgottenOffTheMainThreadBeforeAStoreIsMade() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let workers = root.appendingPathComponent("partition/origin/ServiceWorkers", isDirectory: true)
        try FileManager.default.createDirectory(at: workers, withIntermediateDirectories: true)
        let file = workers.appendingPathComponent("ServiceWorkerRegistrations-8.sqlite3")
        var db: OpaquePointer?
        sqlite3_open(file.path, &db)
        sqlite3_exec(db, "CREATE TABLE Records(key TEXT, scriptURL TEXT)", nil, nil, nil)
        sqlite3_exec(db, "INSERT INTO Records VALUES('0', 'webkit-extension://abc/zigzag-entry.js'), ('1', 'https://example.com/sw.js')", nil, nil, nil)
        sqlite3_close(db)

        ExtensionStore.forgetServiceWorkerRegistrationsInBackground(in: [root])
        // What a store being made waits for.
        ExtensionStore.waitForServiceWorkersForgotten()

        sqlite3_open(file.path, &db)
        var statement: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT scriptURL FROM Records", -1, &statement, nil)
        var left: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW { left.append(String(cString: sqlite3_column_text(statement, 0))) }
        sqlite3_finalize(statement)
        sqlite3_close(db)
        #expect(left == ["https://example.com/sw.js"])
    }

    @Test func nothingToWaitForOnceDone() {
        let started = Date()
        ExtensionStore.waitForServiceWorkersForgotten()
        #expect(Date().timeIntervalSince(started) < 0.5)
    }

    private func jpeg(_ draw: (CGContext) -> Void, to url: URL) {
        let context = CGContext(data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(context)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
    }

    @Test func aPictureOnDiskIsToldBlankOrNotWithoutTheMainThread() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let blank = root.appendingPathComponent("blank.jpg"), page = root.appendingPathComponent("page.jpg")
        jpeg({ $0.setFillColor(gray: 1, alpha: 1); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 120)) }, to: blank)
        jpeg({ context in
            context.setFillColor(gray: 1, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
            context.setFillColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1)
            for i in 0..<10 { context.fill(CGRect(x: i * 20, y: 0, width: 10, height: 120)) }
        }, to: page)
        #expect(SnapshotStore.blankness(ofFile: blank) == true)
        #expect(SnapshotStore.blankness(ofFile: page) == false)
        #expect(SnapshotStore.blankness(ofFile: root.appendingPathComponent("none.jpg")) == nil)
    }

    @Test func scriptsAreFilledTheSameOffTheMainThread() {
        let fills = ExtensionStore.Fills(language: "/*fill*/", webLocks: "/*locks*/", webLocksMark: "zigzag.webLocks")
        #expect(ExtensionStore.filled("'use strict';Symbol.dispose", with: fills) == "'use strict';/*fill*/Symbol.dispose")
        #expect(ExtensionStore.filled("navigator.locks.query()", with: fills) == "\n/*locks*/\n\nnavigator.locks.query()")
        #expect(ExtensionStore.filled("const a = 1;", with: fills) == nil)
    }
}

/// A site's icon is decoded, drawn to its square and looked at off the main thread (#89).
struct FaviconDecodeTests {
    private func png(width: Int, _ color: CGColor?) -> Data {
        let context = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if let color { context.setFillColor(color); context.fill(CGRect(x: 0, y: 0, width: width, height: width)) }
        let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
        return rep.representation(using: .png, properties: [:])!
    }

    @Test func anIconIsReadOffTheMainThread() async {
        let data = png(width: 64, CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        let read = await FaviconStore.decode(data, side: 16)
        #expect(read?.blank == false)
        #expect(read?.normalized.size == NSSize(width: 16, height: 16))
        #expect(read?.normalized.representations.first?.pixelsWide == 64)
    }

    @Test func anIconThatDrawsNothingIsBlank() async {
        let data = png(width: 32, nil)
        #expect(await FaviconStore.decode(data, side: 16)?.blank == true)
    }

    @Test func whatIsntAPictureIsNoIcon() async {
        #expect(await FaviconStore.decode(Data("<html>not found</html>".utf8), side: 16) == nil)
    }
}

/// The smaller things (#89).
@MainActor struct SmallStallTests {
    @Test func aLibraryChangeHeardByManyWindowsRedrawsTheThemeOnce() async {
        var heard = 0
        let token = Brand.themeChanged.observe { heard += 1 }
        // Five windows, each hearing of one change.
        for _ in 0..<5 { Brand.libraryChanged() }
        #expect(heard == 0)
        await settle()
        #expect(heard == 1)
        token.cancel()
    }

    @Test func thePasskeyScriptIsKnownByItsFirstLineOnly() {
        let big = WKUserScript(source: "/* other */" + String(repeating: "// zigzag passkeys\n", count: 50_000),
                               injectionTime: .atDocumentStart, forMainFrameOnly: false)
        #expect(!Passkeys.isOurs(big))
        #expect(Passkeys.isOurs(WKUserScript(source: "/* zigzag passkeys */\n1", injectionTime: .atDocumentStart, forMainFrameOnly: false)))
    }
}

/// What runs most often reads nothing from the disk on the main thread and does a bounded amount of work (#651).
@MainActor @Suite(.serialized) struct HotPathTests {
    /// A window over its own manager with `count` tabs at an address nothing answers, the first selected.
    private func inWindow(_ count: Int, _ body: (BrowserWindowController, [Tab]) async throws -> Void) async rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<count).map { Tab(url: URL(string: "http://127.0.0.1:9/hot/\($0)"), title: "Page \($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 700))
        defer { controller.window?.close() }
        await settle(0.2)
        try await body(controller, tabs)
    }

    @Test func typingThirtyLettersInTheCommandBarReadsNoDisk() async {
        await inWindow(3) { controller, _ in
            let bar = controller.commandBar
            let text = "zigzag hot path typing test ab"
            #expect(text.count == 30)
            @MainActor func type() { for i in 1...text.count { bar.debugType(String(text.prefix(i))) } }
            bar.show(mode: .newTab)
            // Once first, so each site's icon has been looked for.
            type()
            await settle(0.3)
            bar.debugType("")
            let before = DiskWatch.count
            let started = Date()
            type()
            let took = Date().timeIntervalSince(started)
            #expect(DiskWatch.count == before)
            #expect(took < 1.5, "30 letters took \(Int(took * 1000)) ms")
            bar.dismiss()
        }
    }

    @Test func switchingTenTabsReadsNoDisk() async {
        await inWindow(10) { controller, tabs in
            let manager = controller.tabManager
            // Each page made once first.
            for tab in tabs { manager.select(tab) }
            await settle(0.3)
            manager.select(tabs[0])
            let before = DiskWatch.count
            let started = Date()
            for tab in tabs.dropFirst() { manager.select(tab) }
            let took = Date().timeIntervalSince(started)
            #expect(manager.selectedTab === tabs[9])
            #expect(DiskWatch.count == before)
            #expect(took < 1.5, "10 switches took \(Int(took * 1000)) ms")
        }
    }

    @Test func aTitleChangeAmongAHundredTabsRebuildsNothing() async {
        await inWindow(100) { controller, tabs in
            let list = controller.sidebar.list
            list.reload(animated: false)
            let reloads = list.debugReloads
            let before = DiskWatch.count
            // An unloaded tab renamed, as one from another Mac is.
            tabs[50].moveUnloaded(to: tabs[50].url!, title: "Renamed")
            tabs[99].moveUnloaded(to: tabs[99].url!, title: "Renamed too")
            #expect(list.debugReloads == reloads)
            #expect(DiskWatch.count == before)
            // A whole reload makes views only for the rows near sight, and reads nothing.
            let started = Date()
            list.reload(animated: false)
            let took = Date().timeIntervalSince(started)
            #expect(list.debugRowViews < 60)
            #expect(DiskWatch.count == before)
            #expect(took < 0.5, "reloading 100 rows took \(Int(took * 1000)) ms")
        }
    }

    @Test func aSmallChangeIsSavedOnceAndOffTheMainThread() async throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before); library.saveNow() }
        let space = library.spaces[0].id
        let writes = library.debugWrites
        let touched = DiskWatch.count
        // A burst of small changes, and the session told of each.
        for i in 0..<20 {
            library.renameSpace(space, to: "Hot path \(i)")
            WindowManager.shared.scheduleSave()
        }
        #expect(DiskWatch.count == touched)
        #expect(library.debugWrites == writes)
        for _ in 0..<100 where library.debugWrites == writes { await settle(0.05) }
        #expect(library.debugWrites == writes + 1)
        library.finishWriting()
        let saved = try String(contentsOf: Paths.library, encoding: .utf8)
        #expect(saved.contains("Hot path 19"))
    }

    @Test func aClosedTabsPictureGoesOffTheMainThread() {
        let id = UUID()
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.systemBlue.setFill(); rect.fill(); return true
        }
        SnapshotStore.save(image, for: id)
        SnapshotStore.finishWriting()
        #expect(FileManager.default.fileExists(atPath: SnapshotStore.file(id).path))
        let before = DiskWatch.count
        SnapshotStore.remove(id)
        #expect(DiskWatch.count == before)
        SnapshotStore.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: SnapshotStore.file(id).path))
    }

    @Test func historyWithNothingTypedIsReadOffTheMainThread() async {
        await inWindow(1) { controller, _ in
            let bar = controller.commandBar
            let before = DiskWatch.count
            bar.show(mode: .history)
            #expect(DiskWatch.count == before)
            // The recent pages, or the note that there are none, once read.
            for _ in 0..<100 where (bar.debugState["rows"] as? [[String: Any]])?.isEmpty != false { await settle(0.02) }
            #expect((bar.debugState["rows"] as? [[String: Any]])?.isEmpty == false)
            bar.dismiss()
        }
    }

    @Test func aNewTabLooksForNoPictureOnDisk() {
        let space = Library.shared.spaces[0].id
        // The folder listed once, as at launch.
        _ = SnapshotStore.load(UUID())
        let before = DiskWatch.count
        let tabs = (0..<20).map { _ in Tab(url: nil, spaceID: space) }
        #expect(DiskWatch.count == before)
        #expect(tabs.allSatisfy { $0.snapshot == nil })
    }

    @Test func restoringFiftyTabsReadsTheirFilesOffTheMainThread() throws {
        let space = Library.shared.spaces[0].id
        let ids = (0..<50).map { _ in UUID() }
        let history = { (i: Int) in Data("back and forward \(i)".utf8) }
        defer {
            for id in ids {
                try? FileManager.default.removeItem(at: Paths.tabState.appendingPathComponent(id.uuidString))
                try? FileManager.default.removeItem(at: SnapshotStore.file(id))
            }
        }
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let picture = context.makeImage()!
        for (i, id) in ids.enumerated() {
            try history(i).write(to: Paths.tabState.appendingPathComponent(id.uuidString))
            guard i % 2 == 0 else { continue }
            let destination = CGImageDestinationCreateWithURL(SnapshotStore.file(id) as CFURL, "public.jpeg" as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, picture, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
        let states = ids.enumerated().map { i, id in
            SessionState.TabState(id: id, url: URL(string: "http://restore\(i % 5).invalid/page/\(i)"), title: "Restored \(i)",
                                  lastActivated: Date(timeIntervalSince1970: 100), createdAt: Date(timeIntervalSince1970: 50))
        }
        let window = SessionState.WindowState(frame: [0, 0, 800, 600], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
                                              spaces: [SessionState.SpaceTabs(spaceID: space, tabs: states, selectedTabID: nil)], bookmarkTabs: [])
        let before = DiskWatch.count
        let (manager, restored) = WindowManager.shared.restoredTabs(window)
        defer { manager.invalidate() }
        #expect(DiskWatch.count == before)
        let tabs = manager.tabs(in: space).filter { restored.contains($0.id) }
        // In the saved order, each with its own back/forward list and picture.
        #expect(tabs.map(\.id) == ids)
        for (i, tab) in tabs.enumerated() where tab.webView == nil {
            #expect(tab.interactionStateForSaving == history(i))
            #expect((tab.snapshot != nil) == (i % 2 == 0))
        }
    }

    @Test func aRestoredBackAndForwardListIsTakenAsSaved() throws {
        // The first save after launch wrote every tab's list back, unchanged; only a list read from its file is skipped.
        let space = Library.shared.spaces[0].id
        let fromFile = UUID(), given = UUID()
        let list = Data("back and forward".utf8)
        let file = Paths.tabState.appendingPathComponent(fromFile.uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try FileManager.default.createDirectory(at: Paths.tabState, withIntermediateDirectories: true)
        try list.write(to: file)
        let states = [fromFile, given].map {
            SessionState.TabState(id: $0, url: URL(string: "http://restore.invalid/\($0.uuidString)"), title: "Restored",
                                  lastActivated: Date(timeIntervalSince1970: 100), createdAt: Date(timeIntervalSince1970: 50))
        }
        let window = SessionState.WindowState(frame: [0, 0, 800, 600], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
                                              spaces: [SessionState.SpaceTabs(spaceID: space, tabs: states, selectedTabID: nil)], bookmarkTabs: [])
        let (manager, _) = WindowManager.shared.restoredTabs(window, history: [given: Data("kept in memory".utf8)])
        defer { manager.invalidate() }
        #expect(WindowManager.shared.tabStates.saved[fromFile] == list)
        // A closed window's list, kept only in memory, has no file yet: it's still written.
        #expect(WindowManager.shared.tabStates.saved[given] == nil)
    }

    @Test func aPinnedPageWithoutAnIconAsksTheDiskOnce() {
        let url = URL(string: "http://127.0.0.1:9/no-icon-\(UUID().uuidString.prefix(8))")!
        _ = FaviconStore.shared.cachedIcon(for: url)
        let before = DiskWatch.count
        for _ in 0..<20 { FaviconStore.shared.prefetch(for: url) }
        #expect(DiskWatch.count == before)
    }
}

@MainActor struct DownloadListSaveTests {
    /// A finished download writes the downloads list off the main thread: a paused one's resume data can be megabytes.
    @Test func aFinishedDownloadWritesItsListOffTheMainThread() {
        let downloads = DownloadManager.shared
        let item = DownloadItem(filename: "list-save.bin", sourceURL: nil, isPrivate: false)
        downloads.debugSetDestination(FileManager.default.temporaryDirectory.appendingPathComponent("list-save.bin"), of: item)
        downloads.debugSetState(.finished, of: item)
        defer { downloads.debugRemove(item) }
        let before = DiskWatch.count
        downloads.debugAdd(item)
        #expect(DiskWatch.count == before)
    }
}
