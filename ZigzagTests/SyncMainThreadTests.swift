import Foundation
import Testing
@testable import Zigzag

/// A test host for a simulated merge into `Library.shared`: no iCloud, no CloudKit container.
@MainActor
final class LibraryTestSyncHost: SyncHost {
    func read() -> SyncLibrary {
        let library = Library.shared
        return SyncLibrary(contents: library.contents, searchEngine: library.searchEngine, settings: [:])
    }

    func write(_ library: SyncLibrary) {
        Library.shared.applySynced(library.contents)
    }
}

private nonisolated final class SyncIndexThreadProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [Bool] = []
    private var builds: [Bool] = []
    private var durations: [Double] = []

    func recordSnapshot() {
        lock.lock()
        snapshots.append(Thread.isMainThread)
        lock.unlock()
    }

    func recordBuild() -> UInt64 {
        lock.lock()
        builds.append(Thread.isMainThread)
        lock.unlock()
        return DispatchTime.now().uptimeNanoseconds
    }

    func recordBuildEnd(_ started: UInt64) {
        let ms = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        lock.lock()
        durations.append(ms)
        lock.unlock()
    }

    var snapshotMain: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return snapshots
    }

    var buildMain: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return builds
    }

    var buildDurations: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return durations
    }
}

/// Phase 4 measurements: sync merge, library save, index rebuild and typing while a merge lands on a 21,151-page
/// library, through the sync test host and `SyncSession`. No iCloud account is used.
@MainActor
struct SyncMainThreadTests {
    private let runs = 20

    private func stats(_ samples: [Double]) -> (p50: Double, p95: Double, max: Double) {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return (0, 0, 0) }
        func percentile(_ p: Double) -> Double {
            let index = min(sorted.count - 1, max(0, Int((p * Double(sorted.count)).rounded(.up)) - 1))
            return sorted[index]
        }
        return (percentile(0.5), percentile(0.95), sorted[sorted.count - 1])
    }

    private func report(_ operation: String, _ samples: [Double], note: String = "-") {
        let s = stats(samples)
        print(String(format: "cbsyncmeasure op=%@ runs=%d p50_ms=%.3f p95_ms=%.3f max_ms=%.3f note=%@",
                     operation, samples.count, s.p50, s.p95, s.max, note))
    }

    @Test func measureSyncMergeSaveAndTyping() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["TEST_RUNNER_ZIGZAG_SYNC_BENCH"] == "1" || environment["ZIGZAG_SYNC_BENCH"] == "1" else { return }
        #expect(!CloudKitCloud().isEntitled, "the test host never reaches the user's iCloud")

        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Sync measure")
        defer {
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
            library.saveNow()
            library.finishWriting()
        }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Sync measure", profile: profile.id)
        let pages = CommandBarPinnedBench.generatedPages(count: CommandBarPinnedBench.pageCount)
        let added = library.appendBookmarks(pages, to: space.id)
        #expect(added.count == pages.count)
        library.saveNow()
        library.finishWriting()

        func remote(_ marker: String) -> SyncLibrary {
            var synced = SyncLibrary(contents: library.contents, searchEngine: library.searchEngine, settings: [:])
            guard let index = synced.contents.spaces.firstIndex(where: { $0.id == space.id }) else { return synced }
            synced.contents.spaces[index].bookmarks[0].title = "zqsync merge \(marker)"
            return synced
        }

        let session = SyncSession(host: LibraryTestSyncHost(), state: SyncState())

        // Validation: a remote change reaches applySynced, bumps changeGeneration, and the index rebuilds off main.
        let probe = SyncIndexThreadProbe()
        let store = CommandBarSearchIndexStore(
            snapshotProvider: { profileID in
                probe.recordSnapshot()
                return CommandBarSearchIndexStore.librarySnapshot(profileID: profileID)
            },
            indexBuilder: { snapshot in
                let started = probe.recordBuild()
                let index = CommandBarSearchIndex.build(snapshot)
                probe.recordBuildEnd(started)
                return index
            })
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil)
        var generation = library.changeGeneration
        session.write(remote("validation"))
        #expect(library.changeGeneration > generation)
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id)?.generation == library.changeGeneration)
        #expect(probe.snapshotMain.allSatisfy { $0 })
        #expect(probe.buildMain.allSatisfy { !$0 })
        print("cbsyncmeasure validation pages=\(added.count) snapshotMain=\(probe.snapshotMain) buildMain=\(probe.buildMain)")

        // 1. applySynced and merge-to-ready, 20 runs.
        library.saveNow()
        library.finishWriting()
        var applySamples: [Double] = []
        var mergeReadySamples: [Double] = []
        let beforeBuildCount = probe.buildDurations.count
        for i in 0..<runs {
            library.saveNow()
            library.finishWriting()
            generation = library.changeGeneration
            let synced = remote("run \(i)")
            let started = DispatchTime.now().uptimeNanoseconds
            session.write(synced)
            let applied = DispatchTime.now().uptimeNanoseconds
            #expect(library.changeGeneration > generation)
            if let task = store.prepare(profileID: profile.id) { await task.value }
            let ready = DispatchTime.now().uptimeNanoseconds
            #expect(store.indexIfReady(for: profile.id) != nil)
            applySamples.append(Double(applied - started) / 1_000_000)
            mergeReadySamples.append(Double(ready - started) / 1_000_000)
        }
        let rebuildDurations = Array(probe.buildDurations.dropFirst(beforeBuildCount))
        report("applySynced", applySamples, note: "main thread 21151 pages")
        report("mergeToIndexReady", mergeReadySamples, note: "applySynced + index rebuild")
        report("indexBuildAfterMerge", rebuildDurations, note: "detached utility queue")
        #expect(probe.snapshotMain.allSatisfy { $0 })
        #expect(probe.buildMain.allSatisfy { !$0 })

        // 2. saveNow on the main thread, 20 runs.
        var saveSamples: [Double] = []
        for _ in 0..<runs {
            let started = DispatchTime.now().uptimeNanoseconds
            library.saveNow()
            let ended = DispatchTime.now().uptimeNanoseconds
            saveSamples.append(Double(ended - started) / 1_000_000)
        }
        report("saveNow", saveSamples, note: "encode and flush 21151 pages")

        // 3. Typing burst while the merge lands, 20 trials.
        let shared = CommandBarSearchIndexStore.shared
        let queries = ["g", "git", "github", "news", "zz", "zqzx", "qzxvnone", "github issue"]
        func keystroke(_ query: String) -> Int {
            shared.clearMemo()
            var sink = 0
            sink &+= CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile,
                                                    history: CommandBarPinnedBench.historySites, sources: .all) == nil ? 0 : 1
            for _ in 0..<4 {
                sink &+= CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                               editingCurrent: false, historyOnly: false, sources: .all).count
            }
            return sink
        }
        if let task = shared.prepare(profileID: profile.id) { await task.value }
        _ = keystroke(queries[0])
        var typing: [Double] = []
        var merging: [Double] = []
        for trial in 0..<runs {
            library.saveNow()
            library.finishWriting()
            if let task = shared.prepare(profileID: profile.id) { await task.value }
            let synced = remote("typing \(trial)")
            for (index, query) in queries.enumerated() {
                if index == 3 {
                    let started = DispatchTime.now().uptimeNanoseconds
                    session.write(synced)
                    let ended = DispatchTime.now().uptimeNanoseconds
                    merging.append(Double(ended - started) / 1_000_000)
                    try await Task.sleep(for: .milliseconds(16))
                }
                let started = DispatchTime.now().uptimeNanoseconds
                _ = keystroke(query)
                let ended = DispatchTime.now().uptimeNanoseconds
                typing.append(Double(ended - started) / 1_000_000)
                if index != 3 { try await Task.sleep(for: .milliseconds(16)) }
            }
            if let task = shared.prepare(profileID: profile.id) { await task.value }
            #expect(shared.indexIfReady(for: profile.id) != nil)
        }
        report("typingKeystroke", typing, note: "16ms frame-spaced burst, inlineCompletion + 4 currentResults rebuilds")
        report("typingMerge", merging, note: "applySynced during 16ms frame-spaced typing burst")
    }
}
