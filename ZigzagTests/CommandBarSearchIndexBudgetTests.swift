import Foundation
import Testing
@testable import Zigzag

/// The 21k pinned-page command bar search budget after the index, query memo and host index.
/// Timing thresholds fail on a loaded machine, so it runs only with the bench, as `CommandBarPinnedBench` does.
@MainActor
struct CommandBarSearchIndexBudgetTests {
    private nonisolated static let enabled = ProcessInfo.processInfo.environment["TEST_RUNNER_ZIGZAG_COMMAND_BAR_BENCH"] == "1"
        || ProcessInfo.processInfo.environment["ZIGZAG_COMMAND_BAR_BENCH"] == "1"

    private static let runs = 20
    private static let warmup = 2

    private static func measure(warmup: Int = warmup, runs: Int = runs, _ body: () -> Int) -> [Double] {
        var sink = 0
        for _ in 0..<warmup { sink &+= body() }
        var samples: [Double] = []
        samples.reserveCapacity(runs)
        for _ in 0..<runs {
            let start = DispatchTime.now().uptimeNanoseconds
            sink &+= body()
            let end = DispatchTime.now().uptimeNanoseconds
            samples.append(Double(end - start) / 1_000_000)
        }
        withExtendedLifetime(sink) {}
        return samples
    }

    private static func p95(_ samples: [Double]) -> Double {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return 0 }
        let index = min(sorted.count - 1, max(0, Int((0.95 * Double(sorted.count)).rounded(.up)) - 1))
        return sorted[index]
    }

    @Test(.enabled(if: enabled)) func twentyOneThousandPagesStayWithinBudget() async throws {
        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Search index budget")
        defer {
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
        }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index budget", profile: profile.id)
        let pages = CommandBarPinnedBench.generatedPages(count: CommandBarPinnedBench.pageCount)
        _ = library.appendBookmarks(pages, to: space.id)
        let store = CommandBarSearchIndexStore.shared
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil, "the 21k index built")

        var worstResults = 0.0, worstInline = 0.0, worstKeystroke = 0.0
        for query in CommandBarPinnedBench.queries {
            let results = Self.measure {
                store.clearMemo()
                return CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                             editingCurrent: false, historyOnly: false, sources: .all).count
            }
            let inline = Self.measure {
                CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: CommandBarPinnedBench.historySites, sources: .all) == nil ? 0 : 1
            }
            let keystroke = Self.measure {
                store.clearMemo()
                var sink = 0
                sink &+= CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: CommandBarPinnedBench.historySites, sources: .all) == nil ? 0 : 1
                for _ in 0..<4 {
                    sink &+= CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                                   editingCurrent: false, historyOnly: false, sources: .all).count
                }
                return sink
            }
            let r = Self.p95(results), i = Self.p95(inline), k = Self.p95(keystroke)
            worstResults = max(worstResults, r)
            worstInline = max(worstInline, i)
            worstKeystroke = max(worstKeystroke, k)
            print(String(format: "cbindexbudget query=\"%@\" results_p95_ms=%.3f inline_p95_ms=%.3f keystroke4_p95_ms=%.3f",
                         query, r, i, k))
            #expect(r < 5, "results p95 \(r) ms for \(query)")
            #expect(i < 1, "inline completion p95 \(i) ms for \(query)")
            #expect(k < 8, "keystroke p95 \(k) ms for \(query)")
        }
        print(String(format: "cbindexbudget worst results_p95_ms=%.3f inline_p95_ms=%.3f keystroke4_p95_ms=%.3f",
                     worstResults, worstInline, worstKeystroke))

        var allOff = CommandBarSources.all
        for source in CommandBarSource.allCases { allOff[source] = false }
        let scansBefore = store.debugSearchScans
        let lookupsBefore = store.debugHostLookups
        var worstOffResults = 0.0, worstOffKeystroke = 0.0
        for query in CommandBarPinnedBench.queries {
            let results = Self.measure {
                store.clearMemo()
                return CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                             editingCurrent: false, historyOnly: false, sources: allOff).count
            }
            let inline = Self.measure {
                CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: CommandBarPinnedBench.historySites, sources: allOff) == nil ? 0 : 1
            }
            let keystroke = Self.measure {
                store.clearMemo()
                var sink = 0
                sink &+= CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: CommandBarPinnedBench.historySites, sources: allOff) == nil ? 0 : 1
                for _ in 0..<4 {
                    sink &+= CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                                   editingCurrent: false, historyOnly: false, sources: allOff).count
                }
                return sink
            }
            let r = Self.p95(results), i = Self.p95(inline), k = Self.p95(keystroke)
            worstOffResults = max(worstOffResults, r)
            worstOffKeystroke = max(worstOffKeystroke, k)
            print(String(format: "cbindexbudget source=allOff query=\"%@\" results_p95_ms=%.3f inline_p95_ms=%.3f keystroke4_p95_ms=%.3f",
                         query, r, i, k))
            #expect(r < 5, "all-off results p95 \(r) ms for \(query)")
            #expect(i < 1, "all-off inline completion p95 \(i) ms for \(query)")
            #expect(k < 8, "all-off keystroke p95 \(k) ms for \(query)")
        }
        #expect(store.debugSearchScans == scansBefore, "all-off does not scan the index")
        #expect(store.debugHostLookups == lookupsBefore, "all-off does not look up kept hosts")
        print(String(format: "cbindexbudget source=allOff worst results_p95_ms=%.3f keystroke4_p95_ms=%.3f",
                     worstOffResults, worstOffKeystroke))
    }
}
