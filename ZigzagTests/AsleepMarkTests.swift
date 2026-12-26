import Foundation
import Testing
@testable import Zigzag

/// What a sleeping tab says when you point at it: why it sleeps and about how much memory that gave back (#140).
@MainActor struct AsleepMarkTests {
    private let mb: UInt64 = 1 << 20

    @Test func aTabsShareIsTheProcessSplitOverItsTabs() {
        #expect(SleepMemory.share(footprint: 600 * mb, tabsSharing: 3) == 200 * mb)
        #expect(SleepMemory.share(footprint: 180 * mb, tabsSharing: 1) == 180 * mb)
        // Counted after it left the list, or not at all: still its own process's memory.
        #expect(SleepMemory.share(footprint: 180 * mb, tabsSharing: 0) == 180 * mb)
    }

    @Test func noFigureWhenTheProcessDidNotSay() {
        #expect(SleepMemory.share(footprint: nil, tabsSharing: 2) == nil)
        #expect(SleepMemory.share(footprint: 0, tabsSharing: 2) == nil)
    }

    @Test func sizesAreRoundedAsTheyAreOnlyAbout() {
        #expect(SleepMemory.formatted(180 * mb + 300_000) == "180 MB")
        #expect(SleepMemory.formatted(183 * mb + 700_000) == "184 MB")
        #expect(SleepMemory.formatted(12 * mb) == "12 MB")
        #expect(SleepMemory.formatted(200_000) == "1 MB")
        #expect(SleepMemory.formatted(1_210 * mb) == "1.2 GB")
    }

    @Test func theNoteSaysWhyAndWhatItFreed() {
        #expect(SleepMemory.note(.memory, freed: 180 * mb) == "Asleep to save memory. Freed about 180 MB.")
        #expect(SleepMemory.note(.energy, freed: 180 * mb) == "Asleep to save energy. Freed about 180 MB.")
    }

    @Test func withoutAFigureTheNoteOnlySaysWhy() {
        #expect(SleepMemory.note(.memory, freed: nil) == "Asleep to save memory.")
        #expect(SleepMemory.note(.energy, freed: nil) == "Asleep to save energy.")
    }

    @Test func aPreviewCountsEachPageOnceAndSamplesOnlyItsOwnProcesses() async {
        let views = (0..<4).map { _ in NSObject() }
        let pages = zip(views, [Int32(7), 7, 7, 8]).map { PreviewProcess(view: ObjectIdentifier($0), pid: $1) }
        let estimates = await PreviewProcess.estimates(for: [pages[0], pages[1]], among: Set(pages)) { pid in
            #expect(pid == 7)
            return 600 << 20
        }
        #expect(estimates == [pages[0]: "About 200 MB of memory", pages[1]: "About 200 MB of memory"])
        let unavailable = await PreviewProcess.estimates(for: [pages[0]], among: []) { _ in nil }
        #expect(unavailable.isEmpty)
    }

    @Test func anAwakeTabSaysNothing() {
        #expect(Tab(url: URL(string: "https://example.com"), spaceID: UUID()).asleepNote == nil)
    }
}
