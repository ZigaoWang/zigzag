import Foundation
import Testing
@testable import Zigzag

/// The pinned-page search rule as Phase 1 shipped: lowercase the title and address joined by a space, require every
/// word to appear, walk favorites first then pinned pages in library order, dedupe by normalized URL, and stop at 3.
/// Kept in the tests as the oracle for the Phase 2 index.
@MainActor
struct CommandBarPinnedReference {
    struct Row: Equatable {
        let id: UUID
        let title: String
        let url: URL
        let isFavorite: Bool
    }

    static func words(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func matches(_ words: [String], title: String, url: URL) -> Bool {
        let haystack = (title + " " + url.absoluteString).lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }

    static func rows(query: String, favorites: [Bookmark], pinned: [Bookmark],
                     excluding: Set<String> = [], limit: Int = 3) -> [Row] {
        let words = Self.words(query)
        let favoriteIDs = Set(favorites.map(\.id))
        var seen = excluding
        var found: [Row] = []
        for bookmark in favorites + pinned where found.count < limit {
            guard Self.matches(words, title: bookmark.title, url: bookmark.url) else { continue }
            guard seen.insert(TabManager.normalize(bookmark.url)).inserted else { continue }
            found.append(Row(id: bookmark.id, title: bookmark.title, url: bookmark.url, isFavorite: favoriteIDs.contains(bookmark.id)))
        }
        return found
    }

    /// The pinned and favorite rows `CommandRanker.results` shows for `query`, in its order.
    static func rankerRows(query: String, profile: Profile) -> [Row] {
        CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                              editingCurrent: false, historyOnly: false, sources: .all).compactMap { result in
            guard case .bookmark(let id) = result.kind, let bookmark = Library.shared.bookmark(id) else { return nil }
            return Row(id: id, title: bookmark.title, url: bookmark.url, isFavorite: result.isFavorite)
        }
    }

    /// What the reference picks for `query` from the profile's favorites and pinned pages now.
    static func expectedRows(query: String, profile: Profile) -> [Row] {
        rows(query: query, favorites: Library.shared.favorites(in: profile.id),
             pinned: Library.shared.spaces(in: profile.id).flatMap(\.bookmarks))
    }
}

@MainActor
struct CommandBarPinnedReferenceTests {
    private func page(_ title: String, _ url: String) -> Bookmark {
        Bookmark(url: URL(string: url)!, title: title)
    }

    @Test func everyWordMustMatchTitleOrURL() {
        let url = URL(string: "https://github.com")!
        #expect(CommandBarPinnedReference.matches(["git", "hub"], title: "GitHub", url: url))
        #expect(!CommandBarPinnedReference.matches(["git", "news"], title: "GitHub", url: url))
        #expect(CommandBarPinnedReference.matches(["git"], title: "GitHub", url: URL(string: "https://example.com")!))
    }

    @Test func favoritesComeFirstThenPinnedInOrderWithCapAndDedupe() {
        let favorite = page("Git Favorites", "https://github.com/one")
        let duplicatePinned = page("Git duplicate", "https://www.github.com/one/")
        let pinned = [page("Git Two", "https://example.com/2"), page("Git Three", "https://example.com/3"), page("Git Four", "https://example.com/4")]
        let rows = CommandBarPinnedReference.rows(query: "git", favorites: [favorite], pinned: [duplicatePinned] + pinned)
        #expect(rows.map(\.title) == ["Git Favorites", "Git Two", "Git Three"])
        #expect(rows.map(\.isFavorite) == [true, false, false])
    }

    @Test func referenceAgreesWithCommandRankerForPinnedRows() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let profile = Profiles.shared.default
        _ = Library.shared.addFavorite(url: URL(string: "https://git.example/fav")!, title: "Git Favorite", in: profile.id)
        let space = Library.shared.addSpace(name: "Reference bench")
        let pages = [
            Bookmark(url: URL(string: "https://github.com/one")!, title: "GitHub One"),
            Bookmark(url: URL(string: "https://github.com/two")!, title: "GitHub Two"),
            Bookmark(url: URL(string: "https://github.com/three")!, title: "GitHub Three"),
            Bookmark(url: URL(string: "https://example.com/news")!, title: "News")
        ]
        _ = Library.shared.appendBookmarks(pages.map { ($0.url, $0.title) }, to: space.id)
        for query in ["g", "git", "github", "news", "zz", "git hub", "GitHub"] {
            #expect(CommandBarPinnedReference.rankerRows(query: query, profile: profile)
                    == CommandBarPinnedReference.expectedRows(query: query, profile: profile), "\(query)")
        }
    }

    @Test func referenceAgreesWithCommandRankerOnGeneratedPages() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let profile = Profiles.shared.default
        let space = Library.shared.addSpace(name: "Reference bench")
        _ = Library.shared.appendBookmarks(CommandBarPinnedBench.generatedPages(count: 2_000), to: space.id)
        for query in CommandBarPinnedBench.queries {
            let expected = CommandBarPinnedReference.expectedRows(query: query, profile: profile)
            #expect(CommandBarPinnedReference.rankerRows(query: query, profile: profile) == expected, "\(query)")
        }
    }
}

/// A recorded measurement of the pinned-page command bar path: a generated 21,151-page library and, when
/// `TEST_RUNNER_ZIGZAG_BENCH_BOOKMARKS` names it, a bookmarks HTML file. It only runs when asked:
///
///     TEST_RUNNER_ZIGZAG_TEST_VAULT=memory TEST_RUNNER_ZIGZAG_COMMAND_BAR_BENCH=1 xcodebuild test \
///       -project Zigzag.xcodeproj -scheme Zigzag -derivedDataPath build/dd \
///       -only-testing:ZigzagTests/CommandBarPinnedBench
@MainActor
struct CommandBarPinnedBench {
    static let pageCount = 21_151
    static let queries = ["g", "git", "github", "news", "zz", "zqzx", "qzxvnone", "github issue"]
    static let runs = 20
    static let warmup = 2

    @Test func measureGeneratedAndRealBookmarks() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["TEST_RUNNER_ZIGZAG_COMMAND_BAR_BENCH"] == "1" || environment["ZIGZAG_COMMAND_BAR_BENCH"] == "1" else { return }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }

        try await Self.measureDataset("generated", pages: Self.generatedPages(count: Self.pageCount), before: before)

        if let path = environment["TEST_RUNNER_ZIGZAG_BENCH_BOOKMARKS"] ?? environment["ZIGZAG_BENCH_BOOKMARKS"], !path.isEmpty {
            let batch = BookmarksHTML.read(URL(fileURLWithPath: path))
            let pages = batch.bookmarks.map { (url: $0.url, title: $0.title) }
            #expect(!pages.isEmpty, "no bookmarks read from \(path)")
            try await Self.measureDataset("real", pages: pages, before: before)
        }
    }

    // MARK: Measuring

    private static func measureDataset(_ name: String, pages: [(url: URL, title: String)], before: Library.Snapshot) async throws {
        Library.shared.restore(before)
        let profile = Profiles.shared.default
        let space = Library.shared.addSpace(name: "Command Bar Bench \(name)")
        let added = Library.shared.appendBookmarks(pages, to: space.id)
        #expect(added.count == pages.count)
        defer { Library.shared.restore(before) }

        let count = added.count
        for query in Self.queries {
            #expect(CommandBarPinnedReference.rankerRows(query: query, profile: profile)
                    == CommandBarPinnedReference.expectedRows(query: query, profile: profile), "\(name) \(query)")
        }
        let buildStart = DispatchTime.now().uptimeNanoseconds
        let buildStore = CommandBarSearchIndexStore()
        let buildTask = buildStore.prepare(profileID: profile.id)
        await buildTask?.value
        let buildMS = Double(DispatchTime.now().uptimeNanoseconds - buildStart) / 1_000_000
        report(dataset: name, pages: count, operation: "indexBuild", query: "-", samples: [buildMS])
        let store = CommandBarSearchIndexStore.shared
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil)

        let libraryScan = measure {
            let all = Library.shared.allBookmarks
            let mine = all.filter { Library.shared.profileID(ofSpace: $0.1.id) == profile.id }
            let mapped = mine.map(\.0)
            return mapped.count
        }
        report(dataset: name, pages: count, operation: "allBookmarks", query: "-", samples: libraryScan)

        var resultsAll: [Double] = []
        var inlineAll: [Double] = []
        var keystrokeAll: [Double] = []
        for query in Self.queries {
            let results = measure {
                store.clearMemo()
                return CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                             editingCurrent: false, historyOnly: false, sources: .all).count
            }
            resultsAll += results
            report(dataset: name, pages: count, operation: "results", query: query, samples: results)

            let inline = measure {
                CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: Self.historySites, sources: .all) == nil ? 0 : 1
            }
            inlineAll += inline
            report(dataset: name, pages: count, operation: "inlineCompletion", query: query, samples: inline)

            let keystroke = measure {
                store.clearMemo()
                var sink = 0
                sink &+= CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: Self.historySites, sources: .all) == nil ? 0 : 1
                for _ in 0..<4 {
                    sink &+= CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                                   editingCurrent: false, historyOnly: false, sources: .all).count
                }
                return sink
            }
            keystrokeAll += keystroke
            report(dataset: name, pages: count, operation: "keystroke4", query: query, samples: keystroke)
        }
        report(dataset: name, pages: count, operation: "results", query: "*", samples: resultsAll)
        report(dataset: name, pages: count, operation: "inlineCompletion", query: "*", samples: inlineAll)
        report(dataset: name, pages: count, operation: "keystroke4", query: "*", samples: keystrokeAll)

        let configurations: [(String, CommandBarSources)] = CommandBarSource.allCases.map { source in
            var off = CommandBarSources.all
            off[source] = false
            return ("\(source.rawValue)Off", off)
        } + [("allOff", {
            var off = CommandBarSources.all
            for source in CommandBarSource.allCases { off[source] = false }
            return off
        }())]
        for (label, sources) in configurations {
            var resultsSamples: [Double] = []
            var inlineSamples: [Double] = []
            var keystrokeSamples: [Double] = []
            for query in Self.queries {
                resultsSamples += measure {
                    store.clearMemo()
                    return CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                                 editingCurrent: false, historyOnly: false, sources: sources).count
                }
                inlineSamples += measure {
                    CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: Self.historySites, sources: sources) == nil ? 0 : 1
                }
                keystrokeSamples += measure {
                    store.clearMemo()
                    var sink = 0
                    sink &+= CommandRanker.inlineCompletion(for: query, manager: nil, profile: profile, history: Self.historySites, sources: sources) == nil ? 0 : 1
                    for _ in 0..<4 {
                        sink &+= CommandRanker.results(for: query, manager: nil, profile: profile, suggestions: [], history: [],
                                                       editingCurrent: false, historyOnly: false, sources: sources).count
                    }
                    return sink
                }
            }
            reportSources(dataset: name, pages: count, source: label, operation: "results", samples: resultsSamples)
            reportSources(dataset: name, pages: count, source: label, operation: "inlineCompletion", samples: inlineSamples)
            reportSources(dataset: name, pages: count, source: label, operation: "keystroke4", samples: keystrokeSamples)
        }
    }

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

    private static func stats(_ samples: [Double]) -> (p50: Double, p95: Double, max: Double) {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return (0, 0, 0) }
        func percentile(_ p: Double) -> Double {
            let index = min(sorted.count - 1, max(0, Int((p * Double(sorted.count)).rounded(.up)) - 1))
            return sorted[index]
        }
        return (percentile(0.5), percentile(0.95), sorted[sorted.count - 1])
    }

    private static func report(dataset: String, pages: Int, operation: String, query: String, samples: [Double]) {
        let s = stats(samples)
        print(String(format: "cbpinnedbench dataset=%@ pages=%d op=%@ query=\"%@\" runs=%d p50_ms=%.3f p95_ms=%.3f max_ms=%.3f",
                     dataset, pages, operation, query, samples.count, s.p50, s.p95, s.max))
    }

    private static func reportSources(dataset: String, pages: Int, source: String, operation: String, samples: [Double]) {
        let s = stats(samples)
        print(String(format: "cbpinnedsources dataset=%@ pages=%d source=%@ op=%@ query=\"*\" runs=%d p50_ms=%.3f p95_ms=%.3f max_ms=%.3f",
                     dataset, pages, source, operation, samples.count, s.p50, s.p95, s.max))
    }

    // MARK: Data

    private struct Generator {
        var state: UInt64
        mutating func next(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(upper))
        }
    }

    /// 21,151 pages with the mix of English titles, common sites, and repeated topics an imported Firefox bookmarks
    /// file has, including two rare `zz` matches and no `zqzx`/`qzxvnone` matches so the rare-query path scans all pages.
    static func generatedPages(count: Int = pageCount) -> [(url: URL, title: String)] {
        let sites = [
            "github.com", "news.ycombinator.com", "stackoverflow.com", "en.wikipedia.org", "www.nytimes.com",
            "www.bbc.co.uk", "www.reddit.com", "www.youtube.com", "medium.com", "arxiv.org", "www.apple.com",
            "docs.swift.org", "www.theguardian.com", "www.wsj.com", "www.zhihu.com", "www.bilibili.com",
            "www.qq.com", "www.sina.com.cn", "developer.apple.com"
        ]
        let titles = [
            "GitHub repository", "GitHub issue", "GitHub pull request", "GitHub Actions workflow", "GitHub documentation",
            "World news", "Breaking news", "Tech news", "Newsletter archive", "Swift documentation", "Swift package guide",
            "Design notes", "Travel guide", "Recipe collection", "Stack Overflow answer", "Wikipedia article",
            "Release notes", "Video", "Music", "Photo gallery", "Finance report", "Market update", "Weather forecast",
            "Tutorial", "Paper", "Bookmark"
        ]
        let paths = ["github", "issues", "pulls", "news", "world", "tech", "docs", "guide", "notes", "video", "music",
                     "photos", "archive", "article", "wiki", "page", "tutorial", "recipe"]
        var rng = Generator(state: 0x5EED_1234_ABCD_9876)
        var pages: [(url: URL, title: String)] = []
        pages.reserveCapacity(count)
        for i in 0..<count {
            let site = sites[rng.next(sites.count)]
            var title = titles[rng.next(titles.count)]
            if rng.next(7) == 0 { title += " — " + paths[rng.next(paths.count)] }
            if i == 17 || i == 9_842 { title += " zz" }
            let path = paths[rng.next(paths.count)]
            guard let url = URL(string: "https://\(site)/\(path)/\(rng.next(100_000))/\(i)") else { continue }
            pages.append((url, title))
        }
        return pages
    }

    static let historySites: [(entry: HistoryEntry, score: Double)] = {
        let rows = [
            ("https://github.com/", "GitHub", 48.0),
            ("https://gitlab.com/", "GitLab", 31.0),
            ("https://news.ycombinator.com/", "Hacker News", 24.0),
            ("https://www.nytimes.com/", "The New York Times", 19.0),
            ("https://developer.apple.com/", "Apple Developer", 15.0),
            ("https://stackoverflow.com/", "Stack Overflow", 12.0),
            ("https://en.wikipedia.org/", "Wikipedia", 9.0),
            ("https://www.bbc.co.uk/", "BBC", 6.0)
        ]
        let now = Date()
        return rows.enumerated().map { i, row in
            (HistoryEntry(url: URL(string: row.0)!, title: row.1, visitCount: 20 - i,
                          lastVisit: now.addingTimeInterval(-Double(i) * 3600)), row.2)
        }
    }()
}
