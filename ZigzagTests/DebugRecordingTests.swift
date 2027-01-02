import AppKit
import Foundation
import os
import Testing
import WebKit
@testable import Zigzag

/// A deterministic deadline scheduler: holds scheduled work so a test can cancel, fire, or deliver a stale deadline.
nonisolated final class DebugTestDeadlineScheduler: DebugDeadlineScheduling, @unchecked Sendable {
    private nonisolated struct Scheduled: Sendable {
        let id: UUID
        let delay: TimeInterval
        let work: @Sendable () -> Void
        var cancelled = false
    }

    private let state = OSAllocatedUnfairLock(initialState: [Scheduled]())

    func schedule(after delay: TimeInterval, _ work: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        let id = UUID()
        state.withLock { tasks in
            tasks.append(Scheduled(id: id, delay: delay, work: work))
        }
        return { [state] in
            state.withLock { tasks in
                guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
                tasks[index].cancelled = true
            }
        }
    }

    /// Every schedule call's delay, in order, cancelled or not.
    var delays: [TimeInterval] { state.withLock { $0.map(\.delay) } }
    /// Deadlines still armed.
    var activeDelays: [TimeInterval] { state.withLock { tasks in tasks.filter { !$0.cancelled }.map(\.delay) } }
    var scheduledCount: Int { state.withLock { $0.count } }

    /// Runs the scheduled work at `index`; `ignoringCancel` simulates a deadline race that got through just after Stop.
    func fire(at index: Int, ignoringCancel: Bool = false) {
        let work: (@Sendable () -> Void)? = state.withLock { tasks in
            guard tasks.indices.contains(index) else { return nil }
            if !ignoringCancel {
                guard !tasks[index].cancelled else { return nil }
                tasks[index].cancelled = true
            }
            return tasks[index].work
        }
        work?()
    }
}

@MainActor
private final class DebugRecordingProbe {
    var starts = 0
    var startOnMain: [Bool] = []
    var stopCalls = 0
    var stopOnMain: [Bool] = []
    var discarded = 0
    var failed = 0

    func stopped(_ outcome: DebugRecording.Outcome) {
        stopCalls += 1
        stopOnMain.append(Thread.isMainThread)
        switch outcome {
        case .saved(let metadata): stopMetadata.append(metadata)
        case .discarded: discarded += 1
        case .failed: failed += 1
        }
    }
    var stopMetadata: [DebugRecording.Metadata] = []
}

/// A main-actor completion latch for `DebugRecording.stop(completion:)`.
@MainActor
private final class DebugCompletionProbe {
    private var continuation: CheckedContinuation<DebugRecording.Metadata?, Never>?
    private var finished = false
    private var result: DebugRecording.Metadata?

    var isFinished: Bool { finished }

    func finish(_ metadata: DebugRecording.Metadata?) {
        precondition(!finished)
        finished = true
        result = metadata
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: metadata)
        }
    }

    func wait() async -> DebugRecording.Metadata? {
        if finished { return result }
        return await withCheckedContinuation { continuation = $0 }
    }
}

@MainActor
private func makeDebugRecordingTestBase() -> URL {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-debug-recording-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    return base
}

private func removeDebugRecordingTestBase(_ base: URL) {
    try? FileManager.default.removeItem(at: base)
}

@MainActor
private func waitForDebugRecording(timeout: TimeInterval = 3, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !condition(), Date() < end {
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// The recorder's lifecycle: in-memory capture, early/automatic stop, cancellation, private storage and retention.
@MainActor
struct DebugRecordingTests {
    private func posixMode(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    }

    @Test(arguments: [false, true])
    func onePageStopRecordsOneTermination(isPrivate: Bool) async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let recording = DebugRecording(base: base)
        let tab = Tab(url: nil, spaceID: UUID())
        if isPrivate { tab.privateStore = .nonPersistent() }
        defer { tab.close() }
        let page = tab.ensureWebView()
        tab.debugShow(URL(string: "https://stopped.example/path")!)
        let unrelated = WKWebView(frame: .zero)
        try #require(recording.start())
        DebugRecording.$shared.withValue(recording) {
            tab.webViewWebContentProcessDidTerminate(unrelated)
            tab.webViewWebContentProcessDidTerminate(page)
        }
        let saved = try #require(await recording.stopAndWait())
        let trace = try String(contentsOf: saved.url, encoding: .utf8)
        let stops = trace.split(separator: "\n").filter { $0.contains("content process terminated") }
        #expect(stops.count == 1)
        #expect(!trace.contains("×"))
        #expect(trace.contains("site=stopped.example") == !isPrivate)
    }

    @Test func startRecordsInMemoryThenManualStopWritesAOwnerOnlyFile() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock(monotonic: 1000, wall: Date(timeIntervalSince1970: 1_700_000_000))
        let scheduler = DebugTestDeadlineScheduler()
        let probe = DebugRecordingProbe()
        let recording = DebugRecording(
            base: base, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: DispatchQueue(label: "test.debug-recording.manual"),
            onStart: { [probe] in
                probe.starts += 1
                probe.startOnMain.append(Thread.isMainThread)
            },
            onStop: { probe.stopped($0) })

        #expect(!recording.isRecording)
        #expect(!recording.stop())
        let nothing = await recording.stopAndWait()
        #expect(nothing == nil)
        recording.record(.action, "beforeStart")

        #expect(recording.start())
        #expect(recording.isRecording)
        #expect(!recording.start())
        #expect(scheduler.delays == [10])
        #expect(probe.starts == 1)
        #expect(probe.startOnMain == [true])
        #expect(recording.remaining() == 10)
        #expect(recording.remaining(at: 1004) == 6)
        #expect(recording.remaining(at: 1020) == 0)

        recording.record(.loadStarted, "loading https://example.com/secret?token=1 for sam@example.com",
                         site: "https://user:secret@Example.com/private?q=1")
        clock.advance(3.26)
        let metadata = try #require(await recording.stopAndWait())
        #expect(!recording.isRecording)
        #expect(probe.stopCalls == 1)
        #expect(probe.stopOnMain == [true])
        #expect(probe.discarded == 0)
        #expect(probe.stopMetadata == [metadata])
        #expect(abs(metadata.duration - 3.26) < 0.0001)
        #expect(metadata.date == clock.startWall)
        #expect(metadata.url.lastPathComponent == "debug-recording-1700000000000-3260.txt")
        #expect(metadata.url.deletingLastPathComponent().lastPathComponent == "Debug Recordings")
        let written = try Data(contentsOf: metadata.url)
        #expect(metadata.size == written.count)
        let text = try String(contentsOf: metadata.url, encoding: .utf8)
        #expect(text.hasPrefix("Zigzag debug recording\n"))
        #expect(text.contains("Format: 1\n"))
        #expect(text.contains("Stop: manual\n"))
        #expect(text.contains("Duration: 3.3 s\n"))
        #expect(text.contains("load started"))
        #expect(text.contains("site=example.com"))
        #expect(text.contains("loading https://example.com for (email)"))
        #expect(!text.contains("secret"))
        #expect(!text.contains("sam@example.com"))
        #expect(!text.contains("/private"))
        #expect(!text.contains("beforeStart"))

        #expect(try posixMode(metadata.url) == 0o600)
        let folder = metadata.url.deletingLastPathComponent()
        #expect(try posixMode(folder) == 0o700)
        #expect(scheduler.activeDelays.isEmpty)
        #expect(!recording.stop())
    }

    @Test func manualStopAfterTheConfiguredDurationClampsToTenSeconds() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock()
        let scheduler = DebugTestDeadlineScheduler()
        let recording = DebugRecording(
            base: base, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: DispatchQueue(label: "test.debug-recording.clamp"))
        #expect(recording.start())
        clock.advance(50)
        let metadata = try #require(await recording.stopAndWait())
        #expect(metadata.duration == 10)
        #expect(metadata.url.lastPathComponent.contains("-10000.txt"))
        let text = try String(contentsOf: metadata.url, encoding: .utf8)
        #expect(text.contains("Stop: manual"))
        #expect(text.contains("Duration: 10.0 s"))
        #expect(scheduler.activeDelays.isEmpty)
    }

    @Test func aLateTimerCannotExtendCapture() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock()
        let recording = DebugRecording(base: base, monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
                                       scheduler: DebugTestDeadlineScheduler())
        try #require(recording.start())
        clock.advance(9)
        recording.record(.loadStarted, site: "before.example")
        clock.advance(1)
        recording.record(.loadStarted, site: "at.example")
        clock.advance(1)
        recording.record(.loadStarted, site: "after.example")
        let saved = try #require(await recording.stopAndWait())
        let text = try String(contentsOf: saved.url, encoding: .utf8)
        #expect(text.contains("before.example"))
        #expect(!text.contains("at.example"))
        #expect(!text.contains("after.example"))
    }

    @Test func deadlineFiresOnItsOwnIDAndStaleDeadlinesAreIgnored() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock(monotonic: 500, wall: Date(timeIntervalSince1970: 1_700_000_000))
        let scheduler = DebugTestDeadlineScheduler()
        let probe = DebugRecordingProbe()
        let recording = DebugRecording(
            base: base, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: DispatchQueue(label: "test.debug-recording.deadline"),
            onStart: { [probe] in probe.starts += 1 },
            onStop: { probe.stopped($0) })

        #expect(recording.start())
        clock.advance(2)
        let first = try #require(await recording.stopAndWait())
        #expect(first.url.lastPathComponent == "debug-recording-1700000000000-2000.txt")
        #expect(scheduler.scheduledCount == 1)
        #expect(scheduler.activeDelays.isEmpty)
        #expect(probe.stopCalls == 1)

        // A second recording starts. A deadline race from the first arrives late and must not end the second.
        clock.advance(1)
        #expect(recording.start())
        #expect(scheduler.scheduledCount == 2)
        #expect(scheduler.activeDelays == [10])
        scheduler.fire(at: 0, ignoringCancel: true)
        #expect(recording.isRecording)
        #expect(probe.stopCalls == 1)
        #expect(scheduler.activeDelays == [10])

        // The second recording's own deadline ends it at its configured duration even though the clock ran on.
        clock.advance(20)
        scheduler.fire(at: 1)
        #expect(!recording.isRecording)
        #expect(await waitForDebugRecording { probe.stopCalls == 2 })
        #expect(probe.discarded == 0)
        #expect(probe.stopOnMain.last == true)
        let second = try #require(probe.stopMetadata.last)
        #expect(second.duration == 10)
        #expect(second.date == Date(timeIntervalSince1970: 1_700_000_003))
        #expect(second.url.lastPathComponent == "debug-recording-1700000003000-10000.txt")
        let text = try String(contentsOf: second.url, encoding: .utf8)
        #expect(text.contains("Stop: deadline"))
        #expect(text.contains("Duration: 10.0 s"))
        #expect(scheduler.activeDelays.isEmpty)
        let saved = DebugRecording.recordings(in: base, now: clock.wallNow)
        #expect(saved.count == 2)
        #expect(DebugRecording.latest(in: base, now: clock.wallNow)?.url.lastPathComponent == second.url.lastPathComponent)
    }

    @Test func cancelDiscardsTheTraceWithoutWritingOrFolderAccess() {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock()
        let scheduler = DebugTestDeadlineScheduler()
        let probe = DebugRecordingProbe()
        let recording = DebugRecording(
            base: base, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: DispatchQueue(label: "test.debug-recording.cancel"),
            onStart: { [probe] in probe.starts += 1 },
            onStop: { probe.stopped($0) })

        #expect(recording.start())
        recording.record(.action, "toggleSidebar")
        clock.advance(4)
        recording.cancel(notify: true)
        #expect(!recording.isRecording)
        #expect(recording.remaining() == 0)
        #expect(probe.stopCalls == 1)
        #expect(probe.discarded == 1)
        #expect(probe.stopOnMain == [true])
        #expect(scheduler.activeDelays.isEmpty)
        let folder = DebugRecording.folder(in: base)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(DebugRecording.recordings(in: base).isEmpty)
        #expect(!recording.stop())

        recording.cancel(notify: true)
        #expect(probe.stopCalls == 1)

        #expect(recording.start())
        recording.record(.action, "toggleSidebar")
        recording.cancel(notify: false)
        #expect(!recording.isRecording)
        #expect(probe.stopCalls == 1)
        #expect(scheduler.activeDelays.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func writeIsAtomicPrivateAndSuffixesNameCollisions() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let started = Date(timeIntervalSince1970: 1_700_000_000)
        let now = started.addingTimeInterval(3)
        let first = try DebugRecording.write(Data("first\n".utf8), folder: folder, startedWall: started, duration: 1.5, now: now)
        let second = try DebugRecording.write(Data("second\n".utf8), folder: folder, startedWall: started, duration: 1.5, now: now)
        let third = try DebugRecording.write(Data("third\n".utf8), folder: folder, startedWall: started, duration: 1.5, now: now)

        #expect(first.url.lastPathComponent == "debug-recording-1700000000000-1500.txt")
        #expect(second.url.lastPathComponent == "debug-recording-1700000000000-1500-2.txt")
        #expect(third.url.lastPathComponent == "debug-recording-1700000000000-1500-3.txt")
        #expect(Set([first.url, second.url, third.url]).count == 3)
        #expect(first.size == Data("first\n".utf8).count)
        #expect(first.duration == 1.5)
        #expect(first.date == started)
        let secondData = try Data(contentsOf: second.url)
        #expect(secondData == Data("second\n".utf8))
        for file in [first.url, second.url, third.url] {
            #expect(try posixMode(file) == 0o600)
        }
        #expect(try posixMode(folder) == 0o700)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(names) == ["debug-recording-1700000000000-1500.txt", "debug-recording-1700000000000-1500-2.txt",
                              "debug-recording-1700000000000-1500-3.txt"])
        #expect(names.allSatisfy { !$0.hasPrefix(".") && !$0.hasSuffix(".tmp") })

        // A missing folder fails cleanly and is not created by a write.
        let missing = base.appendingPathComponent("missing", isDirectory: true)
        var failed = false
        do {
            _ = try DebugRecording.write(Data("x".utf8), folder: missing, startedWall: started, duration: 1, now: now)
        } catch {
            failed = true
        }
        #expect(failed)
        #expect(!FileManager.default.fileExists(atPath: missing.path))

        // A read-only folder fails without leaving a hidden temp file.
        let readonly = base.appendingPathComponent("readonly", isDirectory: true)
        try FileManager.default.createDirectory(at: readonly, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: readonly.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: readonly.path) }
        var refused = false
        do {
            _ = try DebugRecording.write(Data("x".utf8), folder: readonly, startedWall: started, duration: 1, now: now)
        } catch {
            refused = true
        }
        #expect(refused)
        let leftover = try FileManager.default.contentsOfDirectory(atPath: readonly.path)
        #expect(leftover.isEmpty)
    }

    @Test func anExpiredRecordingIsOmittedEvenWithoutAnotherSave() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let saved = try DebugRecording.write(Data("trace".utf8), folder: folder, startedWall: start, duration: 10, now: start)
        let cutoff = start.addingTimeInterval(DebugRecording.keepFor)
        let latest = try #require(DebugRecording.latest(in: base, now: cutoff))
        #expect(latest.url.resolvingSymlinksInPath() == saved.url.resolvingSymlinksInPath())

        let later = cutoff.addingTimeInterval(1)
        #expect(DebugRecording.recordings(in: base, now: later).isEmpty)
        #expect(DebugRecording.latest(in: base, now: later) == nil)
        #expect(latest.canReveal(at: cutoff))
        #expect(!latest.canReveal(at: later))
    }

    @Test func savingRefusesALinkedRecordingFolderWithoutChangingItsTarget() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let fm = FileManager.default
        let target = base.appendingPathComponent("other", isDirectory: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        try fm.setAttributes([.posixPermissions: 0o750], ofItemAtPath: target.path)
        try fm.createSymbolicLink(at: DebugRecording.folder(in: base), withDestinationURL: target)

        let recording = DebugRecording(base: base)
        try #require(recording.start())
        #expect(await recording.stopAndWait() == nil)
        #expect(try posixMode(target) == 0o750)
        #expect(try fm.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    @Test func recordingCleanupAndFinderIgnoreFoldersAndLinks() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let fm = FileManager.default
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let saved = try DebugRecording.write(Data("trace".utf8), folder: folder, startedWall: now, duration: 10, now: now)
        let listed = try #require(DebugRecording.latest(in: base, now: now))
        try fm.removeItem(at: saved.url)
        #expect(!listed.canReveal(at: now))
        let target = base.appendingPathComponent("notes.txt")
        try Data("notes".utf8).write(to: target)
        try fm.createSymbolicLink(at: saved.url, withDestinationURL: target)
        #expect(!listed.canReveal(at: now))
        let directory = folder.appendingPathComponent("debug-recording-1800000000000-1.txt", isDirectory: true)
        let temp = folder.appendingPathComponent(".debug-recording-test.tmp", isDirectory: true)
        for url in [directory, temp] { try fm.createDirectory(at: url, withIntermediateDirectories: false) }
        #expect(DebugRecording.recordings(in: base, now: now).isEmpty)

        DebugRecording.prune(in: folder, now: now, keep: 0)
        for url in [saved.url, target, directory, temp] {
            #expect(fm.fileExists(atPath: url.path))
        }
    }

    @Test func clearingHistoryRemovesOverlappingRecordingsAndCancelsCapture() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let now = Date()
        func save(ago: TimeInterval) throws -> URL {
            try DebugRecording.write(Data("trace".utf8), folder: folder, startedWall: now.addingTimeInterval(-ago),
                                     duration: 10, now: now).url
        }
        let older = try save(ago: 80), overlapping = try save(ago: 65), newer = try save(ago: 20)
        let unrelated = folder.appendingPathComponent("notes.txt")
        try Data().write(to: unrelated)
        let scheduler = DebugTestDeadlineScheduler()
        let recording = DebugRecording(base: base, scheduler: scheduler)
        #expect(recording.start())
        recording.forget(since: now.addingTimeInterval(-60))
        scheduler.fire(at: 0, ignoringCancel: true)
        recording.finishWriting()
        #expect(!recording.isRecording)
        #expect(!FileManager.default.fileExists(atPath: overlapping.path))
        #expect(!FileManager.default.fileExists(atPath: newer.path))
        #expect(FileManager.default.fileExists(atPath: older.path))
        #expect(DebugRecording.recordings(in: base).count == 1)

        recording.forget(since: nil)
        recording.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: older.path))
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
    }

    @Test func clearAllRemovesRecordingsFromBeforeTheClockMovedBack() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let now = Date()
        let previous = try DebugRecording.write(Data("trace".utf8), folder: folder, startedWall: now,
                                                duration: 10, now: now.addingTimeInterval(10))
        let recording = DebugRecording(base: base, wall: { now.addingTimeInterval(-60) })
        recording.forget(since: nil)
        recording.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: previous.url.path))
        #expect(recording.latestForReport() == nil)
        try #require(recording.start())
        let fresh = try #require(await recording.stopAndWait())
        #expect(recording.latestForReport()?.url.resolvingSymlinksInPath() == fresh.url.resolvingSymlinksInPath())
    }

    @Test func clearingHistoryRetriesInterruptedSavesWithoutFollowingLinks() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let manager = FileManager.default
        func temporary() -> URL { folder.appendingPathComponent(".debug-recording-\(UUID().uuidString).tmp") }
        let partial = temporary(), link = temporary(), directory = temporary()
        let unrelated = folder.appendingPathComponent(".debug-recording-notes.tmp")
        try Data("partial".utf8).write(to: partial)
        try Data("keep".utf8).write(to: unrelated)
        try manager.createSymbolicLink(at: link, withDestinationURL: unrelated)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        try manager.setAttributes([.immutable: true], ofItemAtPath: partial.path)
        defer { try? manager.setAttributes([.immutable: false], ofItemAtPath: partial.path) }
        let recording = DebugRecording(base: base)
        recording.forget(since: nil)
        recording.finishWriting()
        #expect(manager.fileExists(atPath: partial.path))
        try manager.setAttributes([.immutable: false], ofItemAtPath: partial.path)
        // A new save must retry the failed removal even without launch pruning.
        try #require(recording.start())
        try #require(recording.stop())
        recording.finishWriting()
        #expect(!manager.fileExists(atPath: partial.path))
        #expect(manager.fileExists(atPath: unrelated.path))
        #expect(manager.fileExists(atPath: directory.path))
        #expect(try manager.destinationOfSymbolicLink(atPath: link.path) == unrelated.path)
    }

    @Test func pendingHistoryClearHidesRecordingsFromReportsAndFinder() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let now = Date()
        let queue = DispatchQueue(label: "test.debug-recording.pending-clear")
        let recording = DebugRecording(base: base, writeQueue: queue)
        let older = try DebugRecording.write(Data("older".utf8), folder: folder, startedWall: now.addingTimeInterval(-120),
                                             duration: 10, now: now)
        let recent = try DebugRecording.write(Data("new".utf8), folder: folder, startedWall: now.addingTimeInterval(-20),
                                              duration: 10, now: now)
        let shown = try #require(recording.latestForReport())
        #expect(shown.url.lastPathComponent == recent.url.lastPathComponent)
        #expect(recording.canShowInFinder(shown))

        queue.suspend()
        recording.forget(since: now.addingTimeInterval(-60))
        #expect(FileManager.default.fileExists(atPath: recent.url.path))
        #expect(recording.latestForReport() == nil)
        #expect(!recording.canShowInFinder(shown))
        queue.resume()
        recording.finishWriting()

        #expect(recording.latestForReport()?.url.lastPathComponent == older.url.lastPathComponent)
        #expect(recording.canShowInFinder(older))
        #expect(!recording.canShowInFinder(shown))
    }

    @Test func failedHistoryClearSurvivesRelaunchAndKeepsItsOriginalCutoff() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let now = Date()
        let manager = FileManager.default
        let older = try DebugRecording.write(Data("older".utf8), folder: folder, startedWall: now.addingTimeInterval(-120),
                                             duration: 10, now: now)
        let locked = try DebugRecording.write(Data("locked".utf8), folder: folder, startedWall: now.addingTimeInterval(-65),
                                              duration: 10, now: now)
        let unrelated = folder.appendingPathComponent("notes.txt")
        try Data().write(to: unrelated)
        try manager.setAttributes([.immutable: true], ofItemAtPath: locked.url.path)
        defer { try? manager.setAttributes([.immutable: false], ofItemAtPath: locked.url.path) }
        let recording = DebugRecording(base: base)
        recording.forget(since: now.addingTimeInterval(-60))
        recording.finishWriting()
        #expect(manager.fileExists(atPath: locked.url.path))
        #expect(recording.latestForReport() == nil)
        #expect(!recording.canShowInFinder(locked))

        let later = try DebugRecording.write(Data("later".utf8), folder: folder, startedWall: now.addingTimeInterval(60),
                                             duration: 10, now: now.addingTimeInterval(70))
        let restarted = DebugRecording(base: base, wall: { now.addingTimeInterval(120) })
        #expect(restarted.latestForReport() == nil)
        restarted.forget(since: now.addingTimeInterval(90))
        restarted.finishWriting()
        #expect(!restarted.canShowInFinder(locked))
        try manager.setAttributes([.immutable: false], ofItemAtPath: locked.url.path)
        restarted.pruneAtLaunch()
        restarted.finishWriting()
        #expect(!manager.fileExists(atPath: locked.url.path))
        #expect(manager.fileExists(atPath: unrelated.path))
        #expect(manager.fileExists(atPath: later.url.path))
        #expect(DebugRecording(base: base).canShowInFinder(older))
    }

    @Test func unreadableRecordingsFolderRetriesClearBeforeSavingAgain() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let manager = FileManager.default
        let now = Date()
        let previous = try DebugRecording.write(Data("trace".utf8), folder: folder, startedWall: now, duration: 10, now: now)
        try manager.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let recording = DebugRecording(base: base)
        recording.forget(since: nil)
        recording.finishWriting()
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let restarted = DebugRecording(base: base)
        #expect(manager.fileExists(atPath: previous.url.path))
        #expect(!restarted.canShowInFinder(previous))
        try #require(restarted.start())
        let fresh = try #require(await restarted.stopAndWait())
        #expect(!manager.fileExists(atPath: previous.url.path))
        #expect(restarted.canShowInFinder(fresh))
    }

    @Test func clearingHistoryInvalidatesQueuedSavesButAllowsFreshRecordings() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let queue = DispatchQueue(label: "test.debug-recording.clear")
        let probe = DebugRecordingProbe()
        let recording = DebugRecording(base: base, writeQueue: queue, onStop: { probe.stopped($0) })
        let saved = DebugCompletionProbe()
        try #require(recording.start())
        queue.suspend()
        let stopped = recording.stop { saved.finish($0) }
        recording.forget(since: nil)
        queue.resume()
        try #require(stopped)
        #expect(await saved.wait() == nil)
        #expect(probe.discarded == 1 && probe.failed == 0)
        recording.finishWriting()
        #expect(DebugRecording.recordings(in: base).isEmpty)

        try #require(recording.start())
        #expect(await recording.stopAndWait() != nil)
        #expect(DebugRecording.recordings(in: base).count == 1)
    }

    @Test func launchRemovesAnExpiredRecordingWithoutAnotherSave() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let clock = DebugTestClock()
        let saved = try DebugRecording.write(Data("trace".utf8), folder: folder, startedWall: clock.wallNow, duration: 10, now: clock.wallNow)
        clock.advance(DebugRecording.keepFor + 1)
        let queue = DispatchQueue(label: "test.debug-recording.launch")
        let recording = DebugRecording(base: base, wall: { clock.wallNow }, writeQueue: queue)
        recording.pruneAtLaunch()
        await withCheckedContinuation { done in queue.async { done.resume() } }
        #expect(!FileManager.default.fileExists(atPath: saved.url.path))
    }

    @Test func pruneKeepsTheNewestThreeWithinSevenDaysAndRemovesTemps() throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let folder = Paths.privateDirectory("Debug Recordings", in: base)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var urls: [Int: URL] = [:]
        for days in [1, 2, 3, 4, 5, 6, 8] {
            let date = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
            let metadata = try DebugRecording.write(Data("recording \(days) days\n".utf8), folder: folder,
                                                    startedWall: date, duration: Double(days), now: now)
            urls[days] = metadata.url
        }
        let temp = folder.appendingPathComponent(".debug-recording-\(UUID().uuidString).tmp")
        try Data("partial".utf8).write(to: temp)
        let stray = folder.appendingPathComponent("unrelated.txt")
        try Data("keep".utf8).write(to: stray)
        let malformed = folder.appendingPathComponent("debug-recording-x.txt")
        try Data("ignore".utf8).write(to: malformed)

        DebugRecording.prune(in: folder, now: now)

        for days in [1, 2, 3] {
            let url = try #require(urls[days])
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
        for days in [4, 5, 6, 8] {
            let url = try #require(urls[days])
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
        #expect(!FileManager.default.fileExists(atPath: temp.path))
        #expect(FileManager.default.fileExists(atPath: stray.path))
        #expect(FileManager.default.fileExists(atPath: malformed.path))

        let saved = DebugRecording.recordings(in: base, now: now)
        #expect(saved.map(\.date) == [1, 2, 3].map { now.addingTimeInterval(-Double($0) * 86400) })
        #expect(saved.map(\.duration) == [Double(1), Double(2), Double(3)])
        #expect(saved.first?.size == Data("recording 1 days\n".utf8).count)
        #expect(DebugRecording.latest(in: base, now: now)?.url == saved.first?.url)
        #expect(DebugRecording.recordings(in: base.appendingPathComponent("absent")).isEmpty)
        #expect(DebugRecording.latest(in: base.appendingPathComponent("absent")) == nil)
    }

    @Test func stopReturnsBeforeTheOffMainWriteAndCompletionRunsOnMain() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock()
        let scheduler = DebugTestDeadlineScheduler()
        let writeQueue = DispatchQueue(label: "test.debug-recording.offmain")
        writeQueue.suspend()
        let probe = DebugRecordingProbe()
        let completion = DebugCompletionProbe()
        let recording = DebugRecording(
            base: base, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: writeQueue,
            onStart: { [probe] in probe.starts += 1 },
            onStop: { probe.stopped($0) })
        #expect(recording.start())
        recording.record(.action, "toggleSidebar")
        clock.advance(1)
        let accepted = recording.stop { metadata in completion.finish(metadata) }
        #expect(accepted)
        #expect(!recording.isRecording)
        // The queue is suspended: if stop had written or touched disk on the caller, the folder or result would be here.
        #expect(!completion.isFinished)
        #expect(probe.stopCalls == 0)
        #expect(!FileManager.default.fileExists(atPath: DebugRecording.folder(in: base).path))

        writeQueue.resume()
        let metadata = try #require(await completion.wait())
        #expect(probe.stopCalls == 1)
        #expect(probe.stopOnMain == [true])
        #expect(probe.discarded == 0)
        #expect(probe.stopMetadata == [metadata])
        #expect(FileManager.default.fileExists(atPath: metadata.url.path))
        let text = try String(contentsOf: metadata.url, encoding: .utf8)
        #expect(text.contains("action"))
        #expect(text.contains("toggleSidebar"))
    }

    @Test func aFailingFolderReportsNilWithoutCrashing() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let blocker = base.appendingPathComponent("not-a-folder")
        try Data("occupied".utf8).write(to: blocker)
        let clock = DebugTestClock()
        let scheduler = DebugTestDeadlineScheduler()
        let probe = DebugRecordingProbe()
        let recording = DebugRecording(
            base: blocker, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: DispatchQueue(label: "test.debug-recording.failure"),
            onStart: { [probe] in probe.starts += 1 },
            onStop: { probe.stopped($0) })
        #expect(recording.start())
        recording.record(.action, "toggleSidebar")
        clock.advance(1)
        let metadata = await recording.stopAndWait()
        #expect(metadata == nil)
        #expect(!recording.isRecording)
        #expect(probe.stopCalls == 1)
        #expect(probe.failed == 1)
        #expect(probe.stopMetadata.isEmpty)
        #expect(probe.stopOnMain == [true])
        let original = try Data(contentsOf: blocker)
        #expect(original == Data("occupied".utf8))
        #expect(DebugRecording.recordings(in: blocker).isEmpty)
    }

    @Test func metadataFormatsDurationSizeAndFolder() {
        let base = URL(fileURLWithPath: "/tmp/zigzag-base", isDirectory: true)
        #expect(DebugRecording.folder(in: base).path == "/tmp/zigzag-base/Debug Recordings")
        #expect(DebugRecording.defaultDuration == 10)
        #expect(DebugRecording.maxRecordings == 3)
        #expect(DebugRecording.keepFor == 7 * 24 * 60 * 60)

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let url = URL(fileURLWithPath: "/tmp/recording.txt")
        let full = DebugRecording.Metadata(url: url, date: date, duration: 10, size: 2048)
        #expect(full.durationText == "10.0 s")
        #expect(full.sizeText == "2.0 KB")
        #expect(full.summary.hasSuffix(" · 10.0 s · 2.0 KB"))
        let small = DebugRecording.Metadata(url: url, date: date, duration: 0.5, size: 512)
        #expect(small.sizeText == "512 bytes")
        let large = DebugRecording.Metadata(url: url, date: date, duration: 1.25, size: 3 * 1024 * 1024)
        #expect(large.sizeText == "3.0 MB")
        #expect(large.durationText == "1.2 s" || large.durationText == "1.3 s")
    }
}

/// The HUD: countdown format, no-focus panel behavior, full-width layout, and one panel per display.
@MainActor
struct DebugRecordingHUDTests {
    @Test func countdownUsesAStableMonospacedClockFormat() {
        #expect(DebugRecordingHUDView.countdownText(for: 10) == "0:10")
        #expect(DebugRecordingHUDView.countdownText(for: 9.2) == "0:10")
        #expect(DebugRecordingHUDView.countdownText(for: 9.0) == "0:09")
        #expect(DebugRecordingHUDView.countdownText(for: 0.01) == "0:01")
        #expect(DebugRecordingHUDView.countdownText(for: 0) == "0:00")
        #expect(DebugRecordingHUDView.countdownText(for: -5) == "0:00")
        #expect(DebugRecordingHUDView.countdownText(for: 30) == "0:30")
        #expect(DebugRecordingHUDView.countdownText(for: 59.01) == "1:00")
        #expect(DebugRecordingHUDView.countdownText(for: 60) == "1:00")
        #expect(DebugRecordingHUDView.countdownText(for: 61.1) == "1:02")
    }

    @Test func viewShowsRecordingPrivacyCountdownAndAccessibleStop() {
        let view = DebugRecordingHUDView()
        #expect(view.titleLabel.stringValue == "Recording Zigzag diagnostics")
        #expect(view.privacyLabel.stringValue == "Don't enter passwords or sensitive data.")
        #expect(view.stopButton.title == "Stop")
        #expect(view.countdownLabel.stringValue == "0:10")
        #expect(view.countdownLabel.font?.isFixedPitch == true)
        #expect(view.accessibilityLabel() == "Debug recording")
        #expect(view.countdownLabel.accessibilityLabel() == "Time remaining")
        #expect(view.countdownLabel.accessibilityValue() == "0:10")
        #expect(view.stopButton.accessibilityLabel() == "Stop")

        view.updateCountdown(remaining: 7.2)
        #expect(view.countdownLabel.stringValue == "0:08")
        #expect(view.countdownLabel.accessibilityValue() == "0:08")
        view.updateCountdown(remaining: 0)
        #expect(view.countdownLabel.stringValue == "0:00")
    }

    @Test func stopButtonCallsTheHandler() {
        let view = DebugRecordingHUDView()
        var stopped = 0
        view.onStop = { stopped += 1 }
        #expect(view.stopButton.accessibilityPerformPress())
        #expect(stopped == 1)
    }

    @Test func naturalWidthFitsEveryRowWithoutTruncating() {
        let view = DebugRecordingHUDView()
        view.frame = NSRect(origin: .zero, size: NSSize(width: view.naturalWidth, height: view.fittingSize(maxWidth: .greatestFiniteMagnitude).height))
        view.layout()

        let titleRoom = view.titleLabel.bounds.width - Label.inset * 2
        let countdownRoom = view.countdownLabel.bounds.width - Label.inset * 2
        let privacyRoom = view.privacyLabel.bounds.width - Label.inset * 2
        #expect(titleRoom + 0.5 >= view.titleLabel.inkWidth, "title ink \(view.titleLabel.inkWidth) room \(titleRoom)")
        #expect(countdownRoom + 0.5 >= view.countdownLabel.inkWidth,
                "countdown ink \(view.countdownLabel.inkWidth) room \(countdownRoom)")
        #expect(privacyRoom + 0.5 >= view.privacyLabel.inkWidth,
                "privacy ink \(view.privacyLabel.inkWidth) room \(privacyRoom)")
        #expect(view.iconView.frame.minX == DebugRecordingHUDView.horizontalPadding)
        #expect(view.titleLabel.frame.minX >= DebugRecordingHUDView.horizontalPadding + DebugRecordingHUDView.iconSide
                + DebugRecordingHUDView.itemGap - Label.inset - 0.5)
        #expect(view.titleLabel.frame.maxX <= view.countdownLabel.frame.minX + 0.5)
        #expect(view.countdownLabel.frame.maxX <= view.stopButton.frame.minX + 0.5)
        #expect(view.stopButton.frame.maxX <= view.bounds.width - DebugRecordingHUDView.horizontalPadding + 0.5)
        #expect(view.privacyLabel.frame.minX <= DebugRecordingHUDView.horizontalPadding - Label.inset + 0.5)
        #expect(view.privacyLabel.frame.maxX <= view.bounds.width - DebugRecordingHUDView.horizontalPadding + Label.inset + 0.5)
    }

    @Test func clockAndRecordingDotStayAlignedWithoutMovingStop() throws {
        for dark in [false, true] {
            let view = DebugRecordingHUDView()
            let size = view.fittingSize(maxWidth: 1024)
            let (window, host) = PanelPolishShots.host(size, dark: dark)
            defer { window.close() }
            view.frame = NSRect(x: 24, y: 24, width: size.width, height: size.height)
            host.addSubview(view)
            host.layoutSubtreeIfNeeded()
            let button = view.stopButton.frame
            #expect(abs(button.midY - view.bounds.midY) <= 0.5)
            #expect(view.privacyLabel.frame.maxX < button.minX)
            for label in [view.titleLabel, view.countdownLabel] {
                let caps = label.capsSpan
                let center = label.frame.minY + (caps.top + caps.bottom) / 2
                #expect(abs(center - view.iconView.frame.midY) <= 1)
                #expect(label.frame.maxY < view.privacyLabel.frame.minY)
            }
            let clock = view.countdownLabel.frame
            view.updateCountdown(remaining: 8)
            view.layoutSubtreeIfNeeded()
            #expect(view.countdownLabel.frame == clock)
            #expect(view.stopButton.frame == button)
            if LanguageShots.root != nil {
                try PanelPolishShots.save(host, "recording", dark: dark)
            }
        }
    }

    @Test func narrowFittingSizeTruncatesInsteadOfOverlapping() {
        let view = DebugRecordingHUDView()
        view.titleLabel.stringValue = String(repeating: "a very long recording title ", count: 5)
        view.privacyLabel.stringValue = String(repeating: "Do not type anything secret here ", count: 5)
        let size = view.fittingSize(maxWidth: 320)
        #expect(size.width == 320)
        let expectedHeight = DebugRecordingHUDView.verticalPadding * 2 + view.rowHeight
            + DebugRecordingHUDView.rowGap + view.privacyLabel.lineHeight
        #expect(size.height == ceil(expectedHeight))
        #expect(view.fittingSize(maxWidth: 100).width == 100)
        #expect(view.fittingSize(maxWidth: 10_000).width == max(view.naturalWidth, DebugRecordingHUDView.minimumWidth))

        view.frame = NSRect(origin: .zero, size: size)
        view.layout()
        #expect(view.titleLabel.frame.width > 0)
        #expect(view.titleLabel.inkWidth > view.titleLabel.bounds.width - Label.inset * 2)
        #expect(view.titleLabel.frame.minX >= DebugRecordingHUDView.horizontalPadding + DebugRecordingHUDView.iconSide
                + DebugRecordingHUDView.itemGap - Label.inset - 0.5)
        #expect(view.titleLabel.frame.maxX <= view.countdownLabel.frame.minX + 0.5)
        #expect(view.countdownLabel.frame.minX >= DebugRecordingHUDView.horizontalPadding - 0.5)
        #expect(view.countdownLabel.frame.maxX <= view.stopButton.frame.minX + 0.5)
        #expect(view.stopButton.frame.minX >= DebugRecordingHUDView.horizontalPadding - 0.5)
        #expect(view.stopButton.frame.maxX <= view.bounds.width - DebugRecordingHUDView.horizontalPadding + 0.5)
        #expect(view.privacyLabel.frame.maxX <= view.bounds.width - DebugRecordingHUDView.horizontalPadding + Label.inset + 0.5)
        #expect(view.privacyLabel.inkWidth > view.privacyLabel.bounds.width - Label.inset * 2)
    }

    @Test func panelNeverTakesFocusAndJoinsEverySpaceAndFullScreen() {
        let panel = DebugRecordingHUDPanel()
        defer { panel.close() }
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.isFloatingPanel)
        #expect(panel.level == .statusBar)
        #expect(panel.hidesOnDeactivate == false)
        #expect(panel.canHide == false)
        #expect(panel.isMovable == false)
        #expect(panel.isExcludedFromWindowsMenu)
        #expect(panel.worksWhenModal)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.stationary))
        #expect(panel.collectionBehavior.contains(.ignoresCycle))
        #expect(!panel.ignoresMouseEvents)
    }

    @Test func panelFrameCentersAtTheTopAndClampsInsideTheDisplay() {
        let visible = NSRect(x: 1000, y: 200, width: 1200, height: 800)
        let frame = DebugRecordingHUD.panelFrame(in: visible, size: NSSize(width: 400, height: 80), margin: 12)
        #expect(frame == NSRect(x: 1400, y: 908, width: 400, height: 80))
        let huge = DebugRecordingHUD.panelFrame(in: visible, size: NSSize(width: 4000, height: 2000), margin: 12)
        #expect(huge == visible)
        let wide = DebugRecordingHUD.panelFrame(in: visible, size: NSSize(width: 1300, height: 80), margin: 12)
        #expect(wide.width == 1200)
        #expect(wide.minX == 1000)
        let tight = NSRect(x: 10, y: 20, width: 50, height: 40)
        let small = DebugRecordingHUD.panelFrame(in: tight, size: NSSize(width: 300, height: 70), margin: 12)
        #expect(small == tight)
    }

    @Test func theCountdownClosesBeforeASlowSaveFinishes() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let queue = DispatchQueue(label: "test.debug-recording.slow-save")
        let recording = DebugRecording(base: base, scheduler: DebugTestDeadlineScheduler(), writeQueue: queue)
        let hud = DebugRecordingHUD(recording: recording)
        defer { hud.hide() }
        try #require(recording.start())
        hud.show()
        let saved = DebugCompletionProbe()
        queue.suspend()
        let accepted = recording.stop { saved.finish($0) }
        hud.updateCountdown()
        #expect(!hud.isShown && hud.panels.isEmpty)
        #expect(!saved.isFinished)
        queue.resume()
        try #require(accepted)
        #expect(await saved.wait() != nil)
    }

    @Test func finishingAnEarlierSaveKeepsTheNewCountdownVisible() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let recording = DebugRecording(base: base, scheduler: DebugTestDeadlineScheduler())
        let hud = DebugRecordingHUD(recording: recording)
        defer { hud.hide() }
        let saved = DebugCompletionProbe()
        try #require(recording.start())
        hud.show()
        let accepted = recording.stop { metadata in
            hud.recordingFinished()
            saved.finish(metadata)
        }
        try #require(accepted)
        try #require(recording.start())
        hud.show()
        #expect(await saved.wait() != nil)
        #expect(hud.isShown)

        recording.cancel(notify: false)
        hud.recordingFinished()
        #expect(!hud.isShown)
    }

    @Test func hudShowsOnePanelPerDisplayAndUpdatesItsCountdown() async throws {
        let base = makeDebugRecordingTestBase()
        defer { removeDebugRecordingTestBase(base) }
        let clock = DebugTestClock(monotonic: 1000, wall: Date(timeIntervalSince1970: 1_700_000_000))
        let scheduler = DebugTestDeadlineScheduler()
        let recording = DebugRecording(
            base: base, duration: 10,
            monotonic: { clock.monotonicNow }, wall: { clock.wallNow },
            scheduler: scheduler, writeQueue: DispatchQueue(label: "test.debug-recording.hud"))
        let hud = DebugRecordingHUD(recording: recording, timerInterval: 60)
        defer { hud.hide() }

        #expect(!hud.isShown)
        #expect(hud.countdownText == nil)
        #expect(recording.start())
        hud.show()
        #expect(hud.isShown)

        let displayA = DebugRecordingHUD.Display(id: 111, visibleFrame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let displayB = DebugRecordingHUD.Display(id: 222, visibleFrame: NSRect(x: 1440, y: 0, width: 1280, height: 720))
        hud.sync(displays: [displayA, displayB])
        #expect(Set(hud.panels.keys) == [111, 222])
        let panelA = try #require(hud.panels[111])
        let panelB = try #require(hud.panels[222])
        #expect(panelA.level == .statusBar)
        #expect(panelA.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panelA.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panelB.level == .statusBar)
        #expect(panelA.frame == DebugRecordingHUD.panelFrame(in: displayA.visibleFrame, size: panelA.frame.size))
        #expect(panelB.frame == DebugRecordingHUD.panelFrame(in: displayB.visibleFrame, size: panelB.frame.size))
        #expect(abs(panelA.frame.midX - displayA.visibleFrame.midX) <= 1)
        #expect(abs(panelA.frame.maxY - (displayA.visibleFrame.maxY - DebugRecordingHUD.margin)) <= 0.5)
        #expect(displayA.visibleFrame.contains(panelA.frame))
        #expect(displayB.visibleFrame.contains(panelB.frame))
        #expect(!panelA.isKeyWindow && !panelA.isMainWindow)
        #expect(!panelB.isKeyWindow && !panelB.isMainWindow)
        let view = try #require(panelA.contentView as? DebugRecordingHUDView)
        #expect(view.countdownLabel.stringValue == "0:10")

        clock.advance(2.2)
        hud.updateCountdown()
        #expect(view.countdownLabel.stringValue == "0:08")
        #expect(hud.countdownText == "0:08")

        // A departed display's panel goes away; Space/full-screen refreshes keep the remaining display's panel.
        let oldB = panelB
        hud.sync(displays: [displayA])
        #expect(Set(hud.panels.keys) == [111])
        #expect(hud.panels[111] === panelA)
        #expect(!oldB.isVisible)

        hud.hide()
        #expect(!hud.isShown)
        #expect(hud.panels.isEmpty)
        #expect(hud.countdownText == nil)
    }
}

@MainActor
private final class DebugToastHost: NSView {
    override var isFlipped: Bool { true }
}

/// The saved-recording toast's two actions lay out beside each other and the close button, and its state resets.
@MainActor
struct DebugRecordingToastTests {
    @Test func primaryAndSecondaryActionsAndCloseButtonDoNotOverlap() throws {
        let host = DebugToastHost(frame: NSRect(x: 0, y: 0, width: 720, height: 320))
        defer { Toast.hide(over: host) }
        Toast.show("Debug recording saved", symbol: "waveform.path.ecg",
                   action: (title: "Show in Finder", run: {}),
                   secondaryAction: (title: "Report a Problem…", run: {}),
                   duration: 60, over: host, area: host.bounds)
        let toast = try #require(host.subviews.compactMap { $0 as? ToastView }.first)
        #expect(!toast.actionButton.isHidden)
        #expect(!toast.secondaryButton.isHidden)
        #expect(!toast.closeButton.isHidden)
        #expect(toast.actionButton.title == "Show in Finder")
        #expect(toast.secondaryButton.title == "Report a Problem…")
        toast.layout()
        #expect(toast.actionButton.frame.maxX <= toast.closeButton.frame.minX + 0.5)
        #expect(toast.secondaryButton.frame.maxX <= toast.actionButton.frame.minX + 0.5)
        #expect(toast.secondaryButton.frame.minX >= 0)
        #expect(toast.closeButton.frame.maxX <= toast.bounds.width + 0.5)
        #expect(toast.actionButton.frame.height == Tokens.Metric.toastButtonHeight)
        #expect(toast.secondaryButton.frame.height == Tokens.Metric.toastButtonHeight)
    }

    @Test func secondaryActionAloneShowsACloseButtonAndClearsWhenShownAgain() throws {
        let host = DebugToastHost(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        defer { Toast.hide(over: host) }
        Toast.show("Debug recording saved", symbol: "waveform.path.ecg",
                   secondaryAction: (title: "Report", run: {}),
                   duration: 60, over: host, area: host.bounds)
        let toast = try #require(host.subviews.compactMap { $0 as? ToastView }.first)
        #expect(toast.actionButton.isHidden)
        #expect(!toast.secondaryButton.isHidden)
        #expect(!toast.closeButton.isHidden)
        #expect(toast.secondaryButton.title == "Report")
        #expect(toast.closeButton.onClick != nil)

        Toast.show("Debug recording saved", symbol: "waveform.path.ecg",
                   action: (title: "Show in Finder", run: {}),
                   duration: 60, over: host, area: host.bounds)
        let same = try #require(host.subviews.compactMap { $0 as? ToastView }.first)
        #expect(same === toast)
        #expect(toast.secondaryButton.isHidden)
        #expect(toast.secondaryButton.onClick == nil)
        #expect(!toast.actionButton.isHidden)
        #expect(!toast.closeButton.isHidden)
    }

    @Test func toastActionsIgnoreTheFirstHalfSecond() {
        let shown = Date(timeIntervalSince1970: 100)
        #expect(!Toast.acceptsAction(shownAt: shown, now: shown.addingTimeInterval(0.4)))
        #expect(Toast.acceptsAction(shownAt: shown, now: shown.addingTimeInterval(0.6)))
    }
}
