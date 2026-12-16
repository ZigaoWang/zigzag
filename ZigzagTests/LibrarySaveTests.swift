import Foundation
import Testing
@testable import Zigzag

/// The library saves on its own queue: the main thread only takes the snapshot and schedules the write.
@MainActor
struct LibrarySaveTests {
    @Test func savingALargeLibraryDoesNotBlockTheMainThread() throws {
        let library = Library.shared
        let before = library.snapshot
        let marker = "Large save \(UUID().uuidString)"
        let info = library.addProfile(name: marker)
        defer {
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
            library.saveNow()
            library.finishWriting()
        }
        let space = library.addSpace(name: marker, profile: info.id)
        let pages = CommandBarPinnedBench.generatedPages(count: CommandBarPinnedBench.pageCount)
        #expect(library.appendBookmarks(pages, to: space.id).count == pages.count)
        library.saveNow()
        library.finishWriting()

        let started = DispatchTime.now().uptimeNanoseconds
        library.saveNow()
        let took = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        library.finishWriting()
        // A time budget only on a quiet machine, as the other benches.
        let environment = ProcessInfo.processInfo.environment
        if environment["TEST_RUNNER_ZIGZAG_SYNC_BENCH"] == "1" || environment["ZIGZAG_SYNC_BENCH"] == "1" {
            #expect(took < 8, "saveNow blocked the main thread for \(took) ms")
        }
        #expect(try String(contentsOf: Paths.library, encoding: .utf8).contains(marker))
    }

    @Test func flushWritesTheLatestQueuedSaveBeforeReturning() throws {
        let library = Library.shared
        let before = library.snapshot
        defer {
            library.restore(before)
            library.flush()
        }
        let space = library.spaces[0].id
        let first = "First queued \(UUID().uuidString)"
        let latest = "Latest queued \(UUID().uuidString)"
        library.renameSpace(space, to: first)
        library.saveNow()
        library.renameSpace(space, to: latest)
        library.saveNow()
        library.flush()
        let saved = try String(contentsOf: Paths.library, encoding: .utf8)
        #expect(saved.contains(latest))
        #expect(!saved.contains(first))
    }
}
