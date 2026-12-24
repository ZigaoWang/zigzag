import Foundation
import Testing
@testable import Zigzag

/// A lock-protected thread probe for testing where the index build runs.
private nonisolated final class ThreadProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshotOnMainThreads: [Bool] = []
    private var buildOnMainThreads: [Bool] = []

    func recordSnapshot() {
        lock.lock()
        snapshotOnMainThreads.append(Thread.isMainThread)
        lock.unlock()
    }

    func recordBuild() {
        lock.lock()
        buildOnMainThreads.append(Thread.isMainThread)
        lock.unlock()
    }

    var snapshotMain: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return snapshotOnMainThreads
    }

    var buildMain: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return buildOnMainThreads
    }
}

private nonisolated final class SlowBuildFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func mark() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}

/// The command bar search index, query memo and host index keep the same rows and completion as the library scan.
@MainActor
struct CommandBarSearchIndexTests {
    private let library = Library.shared

    private func cleanup(_ profiles: [ProfileInfo], before: Library.Snapshot) {
        for profile in profiles {
            _ = library.removeProfile(profile.id)
            library.finishedRemovingProfile(profile.id)
        }
        library.restore(before)
    }

    /// Waits for the store's current index for a profile.
    private func waitForIndex(_ store: CommandBarSearchIndexStore = .shared, profile: Profile) async throws -> CommandBarSearchIndex {
        if let index = store.indexIfReady(for: profile.id) { return index }
        if let task = store.prepare(profileID: profile.id) { await task.value }
        return try #require(store.indexIfReady(for: profile.id))
    }

    private func pinnedRows(_ profile: Profile, query: String) -> [CommandBarPinnedReference.Row] {
        CommandBarPinnedReference.rows(query: query, favorites: library.favorites(in: profile.id),
                                       pinned: library.spaces(in: profile.id).flatMap(\.bookmarks))
    }

    @Test func commitBumpsGenerationAndRemoteApplySyncedReachesCommit() {
        let before = library.snapshot
        defer { library.restore(before) }

        let start = library.changeGeneration
        _ = library.addBookmark(url: URL(string: "https://generation.example/one")!, title: "Generation one",
                                to: library.spaces[0].id)
        let afterLocal = library.changeGeneration
        #expect(afterLocal > start)

        var remote = library.contents
        remote.spaces[0].name += " synced"
        library.applySynced(remote)
        #expect(library.changeGeneration > afterLocal)

        let afterSynced = library.changeGeneration
        library.applySynced(remote)
        #expect(library.changeGeneration == afterSynced)

        let removed = library.addProfile(name: "Generation removed")
        let beforeRemove = library.changeGeneration
        #expect(library.removeProfile(removed.id))
        library.finishedRemovingProfile(removed.id)
        #expect(library.changeGeneration > beforeRemove)
    }

    @Test func buildRunsSnapshotOnMainAndIndexingOffMain() async throws {
        let profileID = UUID()
        let snapshot = CommandBarSearchIndex.Snapshot(
            profileID: profileID,
            generation: library.changeGeneration,
            pages: [
                .init(id: UUID(), url: URL(string: "https://github.com/one")!, title: "GitHub One", isFavorite: true),
                .init(id: UUID(), url: URL(string: "https://example.com/news")!, title: "News", isFavorite: false)
            ])
        let probe = ThreadProbe()
        let store = CommandBarSearchIndexStore(
            snapshotProvider: { _ in
                probe.recordSnapshot()
                return snapshot
            },
            indexBuilder: { snapshot in
                probe.recordBuild()
                return CommandBarSearchIndex.build(snapshot)
            })
        let task = store.prepare(profileID: profileID)
        #expect(task != nil)
        await task?.value
        #expect(probe.snapshotMain == [true])
        #expect(probe.buildMain == [false])
        let index = try #require(store.indexIfReady(for: profileID))
        #expect(index.rows.map(\.title) == ["GitHub One", "News"])
        #expect(index.rows.map(\.isFavorite) == [true, false])
    }

    @Test func differentialRowsEqualTheReferenceForOneHundredQueries() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index differential")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index differential", profile: profile.id)
        _ = library.addFavorite(url: URL(string: "https://github.com/favorite")!, title: "Git Favorite — 書籤 🚀", in: profile.id)
        _ = library.appendBookmarks([
            (URL(string: "https://github.com/issues/1")!, "GitHub Issue Tracker"),
            (URL(string: "https://news.example.com/今日")!, "News — 新闻"),
            (URL(string: "https://example.com/会议/🚀?q=café")!, "会议记录 café"),
            (URL(string: "https://www.github.com/favorite/")!, "Git duplicate"),
            (URL(string: "https://docs.example.org/archive/notes")!, "Archive notes (docs)"),
            (URL(string: "https://zz.example/one")!, "zz rare")
        ], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let store = CommandBarSearchIndexStore.shared

        var queries = ["g", "git", "github", "GitHub", "git hub", "git hub favorite", "news", "zz", "zqzx", "qzxvnone",
                       "github issue", "a", "会议", "東京", "🚀", "café", "cafe", "—", "?", "!!!", "  git  ", " git",
                       "git ", "git  hub", "github.com", "issues", "example.com/会议", "書籤", "🚀 favorite",
                       "docs notes", "archive docs notes", "zz rare", "git\u{3000}favorite", "   ", ""]
        let words = ["git", "github", "hub", "news", "search", "会议", "東京", "🚀", "café", "archive", "notes",
                     "docs", "a", "zz", "issue", "pull", "request", "favorite", "http", "example", "com", "/", "?",
                     "—", "書籤", "cafe", "rare", "tracker"]
        var state: UInt64 = 0xC0FF_EE12_3456
        func next(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(upper))
        }
        while queries.count < 100 {
            let count = 1 + next(3)
            var parts = (0..<count).map { _ in words[next(words.count)] }
            if next(5) == 0 { parts[0] = parts[0].uppercased() }
            if next(6) == 0 { parts[0] = " " + parts[0] }
            if next(6) == 0 { parts[parts.count - 1] += " " }
            queries.append(parts.joined(separator: " "))
        }
        #expect(queries.count == 100)
        for query in queries {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            // An empty or whitespace-only query never reaches the bookmark scan.
            let expected = trimmed.isEmpty ? [] : pinnedRows(profile, query: trimmed)
            let actual = try #require(store.rows(for: query, profileID: profile.id, excluding: []))
                .map { CommandBarPinnedReference.Row(id: $0.id, title: $0.title, url: $0.url, isFavorite: $0.isFavorite) }
            #expect(actual == expected, "\(query.debugDescription)")
        }
    }

    /// The full-width space a Japanese or Chinese input method types separates words in every source.
    @Test func aFullWidthSpaceSeparatesWords() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index full-width space")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index full-width space", profile: profile.id)
        let pinned = library.appendBookmarks([(URL(string: "https://pinned.example/weather")!, "天気 東京")], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://open.example/weather")!, title: "東京の天気", spaceID: space.id)
        manager.adopt([tab], in: space.id)
        let query = "東京\u{3000}天気"
        let kinds = CommandRanker.results(for: query, manager: manager, profile: profile, suggestions: [], history: [],
                                          editingCurrent: false, historyOnly: false).map(\.kind)
        #expect(kinds.first == .search(query))
        #expect(kinds.contains(.switchTo(tab.id)) && kinds.contains(.bookmark(pinned[0].id)))

        let history = HistoryStore(path: ":memory:")
        history.recordVisit(url: URL(string: "https://visited.example/weather")!, title: "今日の天気 東京", at: Date(), count: 1)
        #expect(history.search(query).count == 1)
        #expect(await history.items(matching: query, from: nil, to: nil, limit: 10).count == 1)

        // Commands too, and a space with one in its name is still found by it.
        #expect(CommandRanker.settingsPane(for: "settings\u{3000}privacy") == .privacy)
        var context = CommandRanker.Context()
        context.spaces = [.init(id: UUID(), name: "仕事\u{3000}個人")]
        #expect(CommandRanker.commands(for: "仕事\u{3000}個人", context: context).contains { $0.id.hasPrefix("space:") })
    }

    @Test func decomposedTextAndPartialCharactersMatchAsTheScanDoes() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index characters")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index characters", profile: profile.id)
        _ = library.appendBookmarks([
            (URL(string: "https://one.example/a")!, "Cafe\u{301} decomposed"),
            (URL(string: "https://two.example/b")!, "Vie\u{323}\u{302}t Nam"),
            (URL(string: "https://three.example/c")!, "Flag \u{1F1FA}\u{1F1F8}"),
            (URL(string: "https://four.example/d")!, "Caf\u{E9} composed")
        ], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let store = CommandBarSearchIndexStore.shared
        for query in ["cafe", "caf\u{E9}", "cafe\u{301}", "vi\u{1EC7}t", "viet", "\u{1F1FA}", "\u{1F1FA}\u{1F1F8}", "flag", "e"] {
            let actual = try #require(store.rows(for: query, profileID: profile.id, excluding: []))
                .map { CommandBarPinnedReference.Row(id: $0.id, title: $0.title, url: $0.url, isFavorite: $0.isFavorite) }
            #expect(actual == pinnedRows(profile, query: query), "\(query.debugDescription)")
        }
    }

    @Test func integrationResultsUseIndexAndKeepFavoriteOrderAndThreeRowCap() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index order")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index order", profile: profile.id)
        let favorite = library.addFavorite(url: URL(string: "https://github.com/fav")!, title: "Git Favorites", in: profile.id)
        _ = library.appendBookmarks([
            (URL(string: "https://example.com/git/2")!, "Git Two"),
            (URL(string: "https://example.com/git/3")!, "Git Three"),
            (URL(string: "https://example.com/git/4")!, "Git Four")
        ], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let store = CommandBarSearchIndexStore.shared
        let scans = store.debugSearchScans
        let results = CommandRanker.results(for: "git", manager: nil, profile: profile, suggestions: [], history: [],
                                            editingCurrent: false, historyOnly: false)
        let rows = results.compactMap { result -> CommandBarPinnedReference.Row? in
            guard case .bookmark(let id) = result.kind, let bookmark = library.bookmark(id) else { return nil }
            return .init(id: id, title: bookmark.title, url: bookmark.url, isFavorite: result.isFavorite)
        }
        let expected = CommandBarPinnedReference.rows(query: "git", favorites: library.favorites(in: profile.id),
                                                       pinned: library.spaces(in: profile.id).flatMap(\.bookmarks))
        #expect(rows == expected)
        #expect(rows.map(\.id) == [favorite.id, expected[1].id, expected[2].id])
        #expect(rows.map(\.isFavorite) == [true, false, false])
        #expect(store.debugSearchScans > scans, "the ready index path ran the scan")
    }

    @Test func memoReusesScanAcrossRebuildsAndRerunsSeenDedupe() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index memo")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index memo", profile: profile.id)
        _ = library.appendBookmarks((0..<5).map {
            (URL(string: "https://memo.example/\($0)")!, "zqmemo page \($0)")
        }, to: space.id)
        _ = try await waitForIndex(profile: profile)
        let store = CommandBarSearchIndexStore.shared
        let scans = store.debugSearchScans
        let first = try #require(store.rows(for: "zqmemo", profileID: profile.id, excluding: []))
        #expect(first.map(\.title) == ["zqmemo page 0", "zqmemo page 1", "zqmemo page 2"])
        for _ in 0..<3 {
            let again = try #require(store.rows(for: "zqmemo", profileID: profile.id, excluding: []))
            #expect(again.map(\.title) == first.map(\.title))
        }
        #expect(store.debugSearchScans == scans + 1)
        let excluded = Set([TabManager.normalize(first[0].url)])
        let deduped = try #require(store.rows(for: "zqmemo", profileID: profile.id, excluding: excluded))
        #expect(deduped.map(\.title) == ["zqmemo page 1", "zqmemo page 2", "zqmemo page 3"])
        #expect(store.debugSearchScans == scans + 1, "the memo is reused and seen dedupe runs again")
    }

    @Test func memoRescansWhenFewerThanThreeRowsSurviveAmongTheFirstThirtyTwo() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index rescan")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index rescan", profile: profile.id)
        // The same normalized address so one seen key blocks all 32 top matches.
        var pages: [(url: URL, title: String)] = (0..<32).map { _ in
            (URL(string: "https://rescan.example/same")!, "rescanword same")
        }
        pages += (0..<8).map { (URL(string: "https://rescan.example/unique/\($0)")!, "rescanword unique \($0)") }
        _ = library.appendBookmarks(pages, to: space.id)
        _ = try await waitForIndex(profile: profile)
        let store = CommandBarSearchIndexStore.shared
        let scans = store.debugSearchScans
        let seen = Set([TabManager.normalize(URL(string: "https://rescan.example/same")!)])
        let rows = try #require(store.rows(for: "rescanword", profileID: profile.id, excluding: seen))
        #expect(rows.map(\.title) == ["rescanword unique 0", "rescanword unique 1", "rescanword unique 2"])
        #expect(store.debugSearchScans == scans + 2, "the capped scan and the full rescan each ran once")
    }

    @Test func openTabsDedupeBookmarkedRowsAndKeepTheThreeRowCap() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index open tabs")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index open tabs", profile: profile.id)
        let urls = (1...4).map { URL(string: "https://open.example/zqopendup/\($0)")! }
        _ = library.appendBookmarks(urls.enumerated().map { (index, url) in
            (url, "zqopendup pinned \(index + 1)")
        }, to: space.id)
        _ = try await waitForIndex(profile: profile)

        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tab = Tab(url: urls[0], title: "zqopendup open tab", spaceID: space.id)
        manager.adopt([tab], in: space.id)
        let results = CommandRanker.results(for: "zqopendup", manager: manager, profile: profile, suggestions: [], history: [],
                                            editingCurrent: false, historyOnly: false)
        let bookmarkTitles = results.compactMap { result -> String? in
            if case .bookmark = result.kind { return result.title }
            return nil
        }
        #expect(bookmarkTitles == ["zqopendup pinned 2", "zqopendup pinned 3", "zqopendup pinned 4"])
        #expect(results.contains { if case .switchTo(tab.id) = $0.kind { true } else { false } })
    }

    @Test func profilesKeepSeparateIndexes() async throws {
        let before = library.snapshot
        let infoA = library.addProfile(name: "Search index A")
        let infoB = library.addProfile(name: "Search index B")
        defer { cleanup([infoA, infoB], before: before) }
        let profileA = Profiles.shared.profile(infoA.id)
        let profileB = Profiles.shared.profile(infoB.id)
        let spaceA = library.addSpace(name: "Search index A", profile: profileA.id)
        let spaceB = library.addSpace(name: "Search index B", profile: profileB.id)
        _ = library.appendBookmarks([(URL(string: "https://a.example/one")!, "zqisoa only A")], to: spaceA.id)
        _ = library.appendBookmarks([(URL(string: "https://b.example/one")!, "zqisob only B")], to: spaceB.id)
        _ = library.addFavorite(url: URL(string: "https://a.example/fav")!, title: "zqisoa favorite A", in: profileA.id)
        _ = try await waitForIndex(profile: profileA)
        _ = try await waitForIndex(profile: profileB)
        let store = CommandBarSearchIndexStore.shared
        #expect(try #require(store.rows(for: "zqiso", profileID: profileA.id, excluding: [])).map(\.title)
                == ["zqisoa favorite A", "zqisoa only A"])
        #expect(try #require(store.rows(for: "zqiso", profileID: profileB.id, excluding: [])).map(\.title)
                == ["zqisob only B"])
        let resultsA = CommandRanker.results(for: "zqisob", manager: nil, profile: profileA, suggestions: [], history: [],
                                             editingCurrent: false, historyOnly: false)
        #expect(!resultsA.contains { if case .bookmark = $0.kind { true } else { false } })
    }

    @Test func mutationsInvalidateAndRebuildTheIndex() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index mutations")
        let otherInfo = library.addProfile(name: "Search index mutations other")
        defer { cleanup([info, otherInfo], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let otherProfile = Profiles.shared.profile(otherInfo.id)
        let space = library.addSpace(name: "Search index mutations", profile: profile.id)
        _ = library.appendBookmarks([(URL(string: "https://mutate.example/seed")!, "zqmutation seed")], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let store = CommandBarSearchIndexStore.shared

        // Pin.
        let pinned = try #require(library.addBookmark(url: URL(string: "https://pin.example/fresh")!, title: "zqpin fresh", to: space.id))
        _ = try await waitForIndex(profile: profile)
        #expect(try #require(store.rows(for: "zqpin", profileID: profile.id, excluding: [])).map(\.id) == [pinned.id])

        // Rename.
        library.updateBookmark(pinned.id, title: "zqrenamed page")
        _ = try await waitForIndex(profile: profile)
        #expect(try #require(store.rows(for: "zqrenamed", profileID: profile.id, excluding: [])).map(\.id) == [pinned.id])
        #expect(try #require(store.rows(for: "zqpin", profileID: profile.id, excluding: [])).isEmpty)

        // Favorite.
        library.makeFavorite(pinned.id, in: profile.id)
        _ = try await waitForIndex(profile: profile)
        let favoriteRow = try #require(store.rows(for: "zqrenamed", profileID: profile.id, excluding: [])?.first)
        #expect(favoriteRow.isFavorite)

        // Unpin/remove.
        library.removeBookmark(pinned.id)
        _ = try await waitForIndex(profile: profile)
        #expect(try #require(store.rows(for: "zqrenamed", profileID: profile.id, excluding: [])).isEmpty)

        // Move a space to another profile.
        let moving = library.addSpace(name: "Search index moving", profile: profile.id)
        _ = library.appendBookmarks([(URL(string: "https://move.example/one")!, "zqmove page")], to: moving.id)
        _ = try await waitForIndex(profile: profile)
        #expect(try #require(store.rows(for: "zqmove", profileID: profile.id, excluding: [])).count == 1)
        library.setProfile(otherProfile.id, forSpace: moving.id)
        _ = try await waitForIndex(profile: profile)
        _ = try await waitForIndex(profile: otherProfile)
        #expect(try #require(store.rows(for: "zqmove", profileID: profile.id, excluding: [])).isEmpty)
        #expect(try #require(store.rows(for: "zqmove", profileID: otherProfile.id, excluding: [])).count == 1)

        // Sync merge.
        var remote = library.contents
        let index = try #require(remote.spaces.firstIndex { $0.id == space.id })
        remote.spaces[index].bookmarks[0].title = "zqsync new"
        library.applySynced(remote)
        _ = try await waitForIndex(profile: profile)
        #expect(try #require(store.rows(for: "zqsync", profileID: profile.id, excluding: [])).count == 1)
        #expect(try #require(store.rows(for: "zqmutation", profileID: profile.id, excluding: [])).isEmpty)
    }

    private func legacyInlineCompletion(for text: String, manager: TabManager?, profile: Profile,
                                        history: [(entry: HistoryEntry, score: Double)]) -> InlineCompletion.Match? {
        guard let bare = CommandRanker.completionPrefix(for: text) else { return nil }
        var sites: [InlineCompletion.Site] = history.compactMap { entry, score in
            InlineCompletion.target(entry.url, wholePage: true).map { InlineCompletion.Site(url: $0, score: score) }
        }
        let kept = (manager?.allTabs ?? []).filter { $0.homeProfile === profile }.compactMap(\.url)
            + library.favorites(in: profile.id).map(\.url)
            + library.spaces(in: profile.id).flatMap(\.bookmarks).map(\.url)
        for url in kept where HistoryStore.normalizedHost(url).contains(bare) {
            if let site = InlineCompletion.target(url, wholePage: false) {
                sites.append(InlineCompletion.Site(url: site, score: 1))
            }
        }
        return InlineCompletion.best(for: text, among: InlineCompletion.merge(sites))
    }

    @Test func inlineCompletionMatchesLegacyWithHistoryOpenTabsAndKeptSites() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index completion")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index completion", profile: profile.id)
        _ = library.addFavorite(url: URL(string: "https://www.wikipedia.org/wiki/Swift")!, title: "Wikipedia", in: profile.id)
        _ = library.addFavorite(url: URL(string: "http://localhost:3000/app")!, title: "Local app", in: profile.id)
        _ = library.addFavorite(url: URL(string: "https://github.com/favorite")!, title: "GitHub favorite", in: profile.id)
        _ = library.appendBookmarks([
            (URL(string: "https://en.wikipedia.org/wiki/Other")!, "Wikipedia other"),
            (URL(string: "https://de.wikipedia.org/page")!, "Wikipedia German"),
            (URL(string: "https://news.ycombinator.com/item")!, "HN item"),
            (URL(string: "https://news.ycombinator.com/")!, "HN"),
            (URL(string: "https://gist.github.com/x")!, "Gist"),
            (URL(string: "https://github.com/zigzag/app")!, "Zigzag"),
            (URL(string: "https://docs.example.com/guide")!, "Docs"),
            (URL(string: "https://a.b.example.co.uk/path")!, "UK"),
            (URL(string: "https://staging.example.com:8080/app")!, "Staging"),
            (URL(string: "https://m.youtube.com")!, "YouTube"),
            (URL(string: "https://www.nytimes.com/")!, "Times"),
            (URL(string: "file:///tmp/local")!, "Local file"),
            (URL(string: "https://user@login.example.net/")!, "User info"),
            (URL(string: "http://%6Dixed.example.net/")!, "Encoded host"),
            (URL(string: "https://.dot.example.net/")!, "Leading dot")
        ], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        manager.adopt([
            Tab(url: URL(string: "https://news.ycombinator.com/newest")!, title: "Newest", spaceID: space.id),
            Tab(url: URL(string: "https://www.wikipedia.org/")!, title: "Wikipedia tab", spaceID: space.id),
            Tab(url: URL(string: "https://gitlab.com/")!, title: "GitLab", spaceID: space.id)
        ], in: space.id)
        let now = Date()
        let history: [(entry: HistoryEntry, score: Double)] = [
            (HistoryEntry(url: URL(string: "https://github.com/")!, title: "GitHub", visitCount: 20, lastVisit: now), 48),
            (HistoryEntry(url: URL(string: "https://gitlab.com/")!, title: "GitLab", visitCount: 12, lastVisit: now), 31),
            (HistoryEntry(url: URL(string: "https://news.ycombinator.com/")!, title: "HN", visitCount: 9, lastVisit: now), 24),
            (HistoryEntry(url: URL(string: "https://www.nytimes.com/")!, title: "Times", visitCount: 5, lastVisit: now), 19),
            (HistoryEntry(url: URL(string: "https://en.wikipedia.org/wiki/Swift")!, title: "Swift", visitCount: 4, lastVisit: now), 15),
            (HistoryEntry(url: URL(string: "https://stackoverflow.com/")!, title: "Stack Overflow", visitCount: 3, lastVisit: now), 12),
            (HistoryEntry(url: URL(string: "https://github.com/zigzag/app")!, title: "Zigzag", visitCount: 8, lastVisit: now), 9),
            (HistoryEntry(url: URL(string: "https://www.bbc.co.uk/")!, title: "BBC", visitCount: 2, lastVisit: now), 6)
        ]
        let texts = ["g", "gi", "git", "github", "gist", "news", "wiki", "www.wiki", "wikip", "pedia", "hub",
                     "local", "localhost", "localhost:3", "localhost:3000", "exa", "example.com:8", "co", "bb",
                     "you", "tim", "nosuch", "git hub", "", " ", "login", "mix", "dot", "exam"]
        let store = CommandBarSearchIndexStore.shared
        let beforeHostLookups = store.debugHostLookups
        for text in texts {
            let expected = legacyInlineCompletion(for: text, manager: manager, profile: profile, history: history)
            let actual = CommandRanker.inlineCompletion(for: text, manager: manager, profile: profile, history: history)
            #expect(actual == expected, "\(text.debugDescription)")
        }
        #expect(store.debugHostLookups > beforeHostLookups, "the ready host index path ran the lookup")
    }

    /// A host and the start of a port complete from pinned pages, open tabs and History.
    @Test func theStartOfAPortCompletes() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index ports")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index ports", profile: profile.id)
        _ = library.appendBookmarks([
            (URL(string: "http://localhost:3000/")!, "App"),
            (URL(string: "https://localhost:5173/app")!, "Secure app")
        ], to: space.id)
        _ = try await waitForIndex(profile: profile)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        manager.adopt([Tab(url: URL(string: "http://localhost:8443/")!, title: "Open", spaceID: space.id)], in: space.id)
        let store = HistoryStore(path: ":memory:")
        store.recordVisit(url: URL(string: "http://localhost:7000/")!, title: "Visited", at: Date(), count: 1)
        func completed(_ text: String) -> InlineCompletion.Match? {
            guard let bare = CommandRanker.completionPrefix(for: text) else { return nil }
            return CommandRanker.inlineCompletion(for: text, manager: manager, profile: profile, history: store.completionSites(for: bare), sources: .all)
        }
        #expect(completed("localhost:5")?.text == "localhost:5173")
        #expect(completed("localhost:5")?.url.absoluteString == "https://localhost:5173")
        #expect(completed("localhost:8")?.text == "localhost:8443")
        #expect(completed("localhost:7")?.text == "localhost:7000")
        #expect(completed("localhost:9") == nil && completed("local:5") == nil && completed("www.:5") == nil)
    }

    @Test func aStaleIndexServesQueriesWhileTheNextOneBuilds() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index stale serve")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index stale serve", profile: profile.id)
        let added = library.appendBookmarks([(URL(string: "https://stale.example/one")!, "zqstale old")], to: space.id)
        let slowRebuild = SlowBuildFlag()
        let store = CommandBarSearchIndexStore(
            snapshotProvider: { profileID in CommandBarSearchIndexStore.librarySnapshot(profileID: profileID) },
            indexBuilder: { snapshot in
                if slowRebuild.mark() > 1 { Thread.sleep(forTimeInterval: 0.05) }
                return CommandBarSearchIndex.build(snapshot)
            })
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil)

        var remote = library.contents
        let index = try #require(remote.spaces.firstIndex { $0.id == space.id })
        remote.spaces[index].bookmarks[0].title = "zqstale new"
        library.applySynced(remote)
        let stale = try #require(store.rows(for: "zqstale", profileID: profile.id, excluding: []))
        #expect(stale.map(\.id) == [added[0].id])
        #expect(stale.map(\.title) == ["zqstale old"])
        if let task = store.prepare(profileID: profile.id) { await task.value }
        let fresh = try #require(store.rows(for: "zqstale", profileID: profile.id, excluding: []))
        #expect(fresh.map(\.title) == ["zqstale new"])
    }

    @Test func aPageRemovedWhileTheIndexRebuildsIsNotOffered() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index stale removal")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index stale removal", profile: profile.id)
        let added = library.appendBookmarks([(URL(string: "https://gone.example/one")!, "zqgone page")], to: space.id)
        _ = try await waitForIndex(profile: profile)
        library.removeBookmark(added[0].id)
        // The last index still lists it until the next one lands.
        #expect(try #require(CommandBarSearchIndexStore.shared.rows(for: "zqgone", profileID: profile.id, excluding: [])).map(\.id) == [added[0].id])
        let results = CommandRanker.results(for: "zqgone", manager: nil, profile: profile, suggestions: [], history: [],
                                            editingCurrent: false, historyOnly: false)
        #expect(!results.contains { if case .bookmark = $0.kind { true } else { false } })
    }

    @Test func applySyncedRebuildsIndexOffTheMainThread() async throws {
        let before = library.snapshot
        let info = library.addProfile(name: "Search index sync rebuild")
        defer { cleanup([info], before: before) }
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Search index sync rebuild", profile: profile.id)
        _ = library.appendBookmarks([(URL(string: "https://sync.example/page")!, "zqsync old")], to: space.id)
        let probe = ThreadProbe()
        let store = CommandBarSearchIndexStore(
            snapshotProvider: { profileID in
                probe.recordSnapshot()
                return CommandBarSearchIndexStore.librarySnapshot(profileID: profileID)
            },
            indexBuilder: { snapshot in
                probe.recordBuild()
                return CommandBarSearchIndex.build(snapshot)
            })
        let firstTask = store.prepare(profileID: profile.id)
        await firstTask?.value
        let first = try #require(store.indexIfReady(for: profile.id))
        #expect(probe.snapshotMain == [true])
        #expect(probe.buildMain == [false])

        var remote = library.contents
        let index = try #require(remote.spaces.firstIndex { $0.id == space.id })
        remote.spaces[index].bookmarks[0].title = "zqsync new"
        library.applySynced(remote)
        let secondTask = store.prepare(profileID: profile.id)
        await secondTask?.value
        let second = try #require(store.indexIfReady(for: profile.id))
        #expect(second.generation > first.generation)
        #expect(probe.snapshotMain == [true, true])
        #expect(probe.buildMain == [false, false])
        let rows = try #require(store.rows(for: "zqsync", profileID: profile.id, excluding: []))
        #expect(rows.map(\.title) == ["zqsync new"])
    }
}
