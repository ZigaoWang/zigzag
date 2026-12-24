import Foundation
import Testing
@testable import Zigzag

/// The command bar's rows say each thing once (#135, #136): no open Settings tab under the Settings command, no grey
/// line repeating the title, and Zigzag Mini's recent list without pages that only failed to load.
struct CommandBarRankingTests {
    private final class FakeTab {
        let name: String
        let failed: Bool
        init(_ name: String, failed: Bool = false) { self.name = name; self.failed = failed }
    }

    @Test func settingsTabGivesWayToTheSettingsCommand() {
        let settings = URL(string: "zigzag://settings")!
        let history = URL(string: "zigzag://history")!
        #expect(CommandRanker.repeatsCommand(settings, offered: ["settings", "import"]))
        #expect(CommandRanker.repeatsCommand(history, offered: ["history"]))
        // Without the command among the rows, the open tab is the only way there: it stays.
        #expect(!CommandRanker.repeatsCommand(settings, offered: ["import"]))
        #expect(!CommandRanker.repeatsCommand(URL(string: "https://example.com/settings")!, offered: ["settings"]))
        #expect(!CommandRanker.repeatsCommand(nil, offered: ["settings"]))
    }

    @Test func detailThatRepeatsTheTitleIsLeftOut() {
        #expect(CommandRanker.detail("nosuchsite.example", under: "nosuchsite.example") == "")
        #expect(CommandRanker.detail("example.com", under: "www.example.com") == "")
        #expect(CommandRanker.detail("Example.com", under: "example.com") == "")
        #expect(CommandRanker.detail("example.com/news", under: "Example News") == "example.com/news")
        #expect(CommandRanker.detail("example.com/news", under: "example.com") == "example.com/news")
    }

    @Test func miniLeavesOutPagesThatFailedToLoad() {
        let tabs = [FakeTab("on"), FakeTab("a"), FakeTab("bad", failed: true), FakeTab("b"), FakeTab("cert", failed: true)]
        let mini = CommandRanker.recentChoices(tabs, selected: tabs[0], failed: \.failed, leavingOutFailed: true)
        #expect(mini.map(\.name) == ["a", "b"])
        // A browser window's ⌘T still lists them: switching back to retry one is a fair thing to want there.
        let bar = CommandRanker.recentChoices(tabs, selected: tabs[0], failed: \.failed, leavingOutFailed: false)
        #expect(bar.map(\.name) == ["a", "bad", "b", "cert"])
    }

    @Test func recentListStaysAtSix() {
        let tabs = (0..<10).map { FakeTab("\($0)") }
        #expect(CommandRanker.recentChoices(tabs, selected: nil, failed: \.failed, leavingOutFailed: true).count == 6)
        // The one you're on is left out of the six, as before.
        #expect(CommandRanker.recentChoices(tabs, selected: tabs[2], failed: \.failed, leavingOutFailed: false).map(\.name)
                == ["0", "1", "3", "4", "5"])
    }
}

/// Settings… found by a pane's word opens on that pane, not General.
@MainActor
struct CommandBarSettingsPaneTests {
    @Test func aWordForAPaneOpensThatPane() {
        #expect(CommandRanker.settingsPane(for: "privacy") == .privacy)
        #expect(CommandRanker.settingsPane(for: "shortcuts") == .shortcuts)
        #expect(CommandRanker.settingsPane(for: "ext") == .extensions)
        #expect(CommandRanker.settingsPane(for: "sidebar") == .sidebar)
        #expect(CommandRanker.settingsPane(for: "engine") == .search)
        #expect(CommandRanker.settingsPane(for: "settings privacy") == .privacy)
        #expect(CommandRanker.settingsPane(for: "settings") == nil)
        #expect(CommandRanker.settingsPane(for: "options") == nil)
        for word in ["privacy", "shortcuts", "extensions", "appearance", "downloads"] {
            #expect(CommandRanker.commands(for: word, context: CommandRanker.Context()).contains { $0.id == "settings" }, "\(word)")
        }
    }
}

/// Source selection for the command bar: every source defaults on, persists under one key, rides sync and backup,
/// and only removes its own rows when off.
@MainActor @Suite(.serialized)
struct CommandBarSourcesTests {
    @Test func missingKeyAndMissingFlagsMeanOn() throws {
        #expect(CommandBarSources.all == CommandBarSources())
        for source in CommandBarSource.allCases { #expect(CommandBarSources.all[source], "\(source)") }

        let partial = try JSONDecoder().decode(CommandBarSources.self, from: Data(#"{"history":false,"commands":false}"#.utf8))
        var expected = CommandBarSources()
        expected.history = false
        expected.commands = false
        #expect(partial == expected)
        for source in CommandBarSource.allCases where source != .history && source != .commands {
            #expect(partial[source], "\(source)")
        }

        let name = "CommandBarSourcesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        #expect(CommandBarSources.read(from: defaults) == CommandBarSources())
        defaults.set(["history": false, "pinnedTabs": false], forKey: CommandBarSources.defaultsKey)
        let read = CommandBarSources.read(from: defaults)
        #expect(!read.history && !read.pinnedTabs)
        #expect(read.openTabs && read.favorites && read.bookmarks && read.archivedTabs && read.commands)

        var custom = CommandBarSources()
        custom.favorites = false
        custom.archivedTabs = false
        custom.write(to: defaults)
        defaults.synchronize()
        let relaunched = try #require(UserDefaults(suiteName: name))
        #expect(CommandBarSources.read(from: relaunched) == custom)
    }

    @Test func syncAndBackupCarryTheFlags() throws {
        let key = CommandBarSources.defaultsKey
        #expect(SyncPreferences.owner(key) == (true, nil))
        #expect(SyncedPreferenceEffects.readWhenUsed.contains(key))
        #expect(ZigzagBackup.settingKeys.contains(key))

        var sources = CommandBarSources()
        sources.history = false
        sources.commands = false
        let value = SettingValue.dictionary(Dictionary(uniqueKeysWithValues: CommandBarSource.allCases.map {
            ($0.rawValue, .bool(sources[$0]))
        }))
        let cloud = FakeCloud()
        let a = FakeMac(cloud, Sample.library([Sample.space("Personal")], settings: [key: value]))
        a.sync()
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal")]))
        b.sync()
        #expect(b.library.settings[key] == value)

        let name = "CommandBarSourcesTests-backup-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        sources.write(to: defaults)
        let settings = ZigzagBackup.settings(from: defaults, profiles: [Profile.defaultID])
        #expect(settings.values[key] != nil)

        let targetName = name + "-in"
        let target = try #require(UserDefaults(suiteName: targetName))
        defer { target.removeScratchSuite(targetName) }
        #expect(ZigzagBackup.apply(settings, to: target, profiles: [Profile.defaultID]) == 1)
        #expect(CommandBarSources.read(from: target) == sources)
    }

    @Test func eachSourceFlagHidesOnlyItsOwnRows() async throws {
        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Command bar source rows")
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Command bar source rows", profile: profile.id)
        let bookmarkStore = BookmarkStore.shared
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            bookmarkStore.whenLoaded { done.resume() }
        }
        let bookmarksBefore = bookmarkStore.snapshot
        let manager = TabManager(spaceID: space.id)
        let archiveURL = URL(string: "https://settings-archive.example/page")!
        defer {
            manager.allTabs.forEach { $0.close() }
            manager.invalidate()
            TabArchive.shared.remove(url: archiveURL, inProfileOf: space.id)
            bookmarkStore.restore(bookmarksBefore)
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
        }

        _ = library.addFavorite(url: URL(string: "https://settings-favorite.example/page")!, title: "settings favorite", in: profile.id)
        _ = library.addBookmark(url: URL(string: "https://settings-pinned.example/page")!, title: "settings pinned", to: space.id)
        bookmarkStore.update(profile.id) { tree in
            tree.add(.page(URL(string: "https://settings-saved.example/page")!, title: "settings saved bookmark"), to: tree.other)
        }
        TabArchive.shared.add(ArchivedTab(url: archiveURL, title: "settings archived", spaceID: space.id, archivedAt: Date()))
        let tab = Tab(url: URL(string: "https://settings-opentab.example/page")!, title: "settings opentab", spaceID: space.id)
        manager.adopt([tab], in: space.id)
        let history = [HistoryEntry(url: URL(string: "https://settings-history.example/page")!, title: "settings history",
                                    visitCount: 1, lastVisit: Date())]
        let store = CommandBarSearchIndexStore.shared
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil)

        func rows(_ sources: CommandBarSources) -> [CommandResult] {
            CommandRanker.results(for: "settings", manager: manager, profile: profile, suggestions: [], history: history,
                                  editingCurrent: false, historyOnly: false, sources: sources)
        }
        let all = CommandBarSources.all
        let everything = rows(all)
        let expectedKinds: [(String, (CommandResult) -> Bool)] = [
            ("search", { $0.kind == .search("settings") }),
            ("command", { if case .action = $0.kind { true } else { false } }),
            ("open tab", { if case .switchTo = $0.kind { true } else { false } }),
            ("favorite", { if case .bookmark = $0.kind { $0.isFavorite } else { false } }),
            ("pinned", { if case .bookmark = $0.kind { !$0.isFavorite } else { false } }),
            ("saved bookmark", { if case .savedBookmark = $0.kind { true } else { false } }),
            ("archive", { $0.title == "settings archived" }),
            ("history", { $0.title == "settings history" })
        ]
        for (name, belongs) in expectedKinds {
            #expect(everything.contains(where: belongs), "\(name) row missing")
        }

        let cases: [(CommandBarSource, (CommandResult) -> Bool)] = [
            (.commands, { if case .action = $0.kind { true } else { false } }),
            (.openTabs, { if case .switchTo = $0.kind { true } else { false } }),
            (.favorites, { if case .bookmark = $0.kind { $0.isFavorite } else { false } }),
            (.pinnedTabs, { if case .bookmark = $0.kind { !$0.isFavorite } else { false } }),
            (.bookmarks, { if case .savedBookmark = $0.kind { true } else { false } }),
            (.archivedTabs, { $0.title == "settings archived" }),
            (.history, { $0.title == "settings history" })
        ]
        for (source, belongs) in cases {
            var off = CommandBarSources.all
            off[source] = false
            let got = rows(off)
            let want = everything.filter { !belongs($0) }
            #expect(got == want, "\(source.rawValue) removed more or less than its own rows")
        }

        var off = CommandBarSources.all
        for source in CommandBarSource.allCases { off[source] = false }
        #expect(rows(off).map(\.kind) == [.search("settings")])
        let address = CommandRanker.results(for: "example.com", manager: manager, profile: profile, suggestions: [], history: history,
                                            editingCurrent: false, historyOnly: false, sources: off)
        #expect(address.map(\.kind) == [.open(URL(string: "https://example.com")!, httpFallback: true)])

        let noTabs = CommandRanker.results(for: "", manager: manager, profile: profile, suggestions: [], history: history,
                                           editingCurrent: false, historyOnly: false, sources: off)
        #expect(noTabs.isEmpty, "all local sources off leaves the empty query blank")
        let allEmpty = CommandRanker.results(for: "", manager: manager, profile: profile, suggestions: [], history: history,
                                             editingCurrent: false, historyOnly: false, sources: all)
        #expect(!allEmpty.isEmpty, "open tabs on still offers recent tabs for an empty query")
    }

    @Test func flagsFilterTheIndexMemoAndSkipAllOffWork() async throws {
        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Command bar source index")
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Command bar source index", profile: profile.id)
        defer {
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
        }
        _ = library.addFavorite(url: URL(string: "https://favflag.example/favorite")!, title: "zqsource favorite", in: profile.id)
        _ = library.addBookmark(url: URL(string: "https://pinflag.example/pinned")!, title: "zqsource pinned", to: space.id)
        let store = CommandBarSearchIndexStore.shared
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil)

        let allRows = try #require(store.rows(for: "zqsource", profileID: profile.id, excluding: [],
                                              includeFavorites: true, includePinned: true))
        #expect(allRows.map(\.title) == ["zqsource favorite", "zqsource pinned"])
        let scans = store.debugSearchScans
        let onlyPinned = try #require(store.rows(for: "zqsource", profileID: profile.id, excluding: [],
                                                 includeFavorites: false, includePinned: true))
        #expect(onlyPinned.map(\.title) == ["zqsource pinned"])
        #expect(store.debugSearchScans == scans + 1, "changed flags do not reuse the other source's memo")
        _ = try #require(store.rows(for: "zqsource", profileID: profile.id, excluding: [],
                                    includeFavorites: false, includePinned: true))
        #expect(store.debugSearchScans == scans + 1, "same flags reuse the memo")
        let onlyFavorites = try #require(store.rows(for: "zqsource", profileID: profile.id, excluding: [],
                                                    includeFavorites: true, includePinned: false))
        #expect(onlyFavorites.map(\.title) == ["zqsource favorite"])

        let noSources = CommandBarSources.all.withAllOff()
        let scansBefore = store.debugSearchScans
        let lookupsBefore = store.debugHostLookups
        let none = CommandRanker.results(for: "zqsource", manager: nil, profile: profile, suggestions: [], history: [],
                                         editingCurrent: false, historyOnly: false, sources: noSources)
        #expect(none.map(\.kind) == [.search("zqsource")])
        #expect(CommandRanker.inlineCompletion(for: "favflag", manager: nil, profile: profile, history: [], sources: noSources) == nil)
        #expect(store.debugSearchScans == scansBefore, "all sources off skips the index scan")
        #expect(store.debugHostLookups == lookupsBefore, "all sources off skips the host index lookup")
    }

    @Test func inlineCompletionHonorsEachSourceFlag() async throws {
        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Command bar source completion")
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Command bar source completion", profile: profile.id)
        let manager = TabManager(spaceID: space.id)
        defer {
            manager.allTabs.forEach { $0.close() }
            manager.invalidate()
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
        }
        _ = library.addFavorite(url: URL(string: "https://favflag.example/page")!, title: "Favorite flag", in: profile.id)
        _ = library.addBookmark(url: URL(string: "https://pinflag.example/page")!, title: "Pinned flag", to: space.id)
        manager.adopt([Tab(url: URL(string: "https://openflag.example/page")!, title: "Open flag", spaceID: space.id)], in: space.id)
        let history: [(entry: HistoryEntry, score: Double)] = [
            (HistoryEntry(url: URL(string: "https://histflag.example/page")!, title: "History flag", visitCount: 5, lastVisit: Date()), 20)
        ]
        let store = CommandBarSearchIndexStore.shared
        if let task = store.prepare(profileID: profile.id) { await task.value }
        #expect(store.indexIfReady(for: profile.id) != nil)

        let all = CommandBarSources.all
        #expect(CommandRanker.inlineCompletion(for: "favflag", manager: manager, profile: profile, history: history, sources: all)?.url.host() == "favflag.example")
        #expect(CommandRanker.inlineCompletion(for: "pinflag", manager: manager, profile: profile, history: history, sources: all)?.url.host() == "pinflag.example")
        #expect(CommandRanker.inlineCompletion(for: "openflag", manager: manager, profile: profile, history: history, sources: all)?.url.host() == "openflag.example")
        #expect(CommandRanker.inlineCompletion(for: "histflag", manager: manager, profile: profile, history: history, sources: all)?.url.host() == "histflag.example")

        for (source, query) in [(CommandBarSource.favorites, "favflag"), (.pinnedTabs, "pinflag"),
                                (.openTabs, "openflag"), (.history, "histflag")] {
            var off = CommandBarSources.all
            off[source] = false
            #expect(CommandRanker.inlineCompletion(for: query, manager: manager, profile: profile, history: history, sources: off) == nil,
                    "\(source.rawValue) off should not complete from it")
        }
        let off = CommandBarSources.all.withAllOff()
        #expect(CommandRanker.inlineCompletion(for: "favflag", manager: manager, profile: profile, history: history, sources: off) == nil)
    }

    @Test func defaultSourceReadsLiveChangesWithoutRelaunch() {
        let previous = CommandBarSources.current
        defer { previous.write() }
        let library = Library.shared
        let before = library.snapshot
        let info = library.addProfile(name: "Command bar source live")
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Command bar source live", profile: profile.id)
        defer {
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            library.restore(before)
        }
        let bookmark = library.addBookmark(url: URL(string: "https://livesource.example/page")!, title: "zqlive pinned", to: space.id)
        let history = [HistoryEntry(url: URL(string: "https://livesource-history.example/page")!, title: "zqlive history",
                                    visitCount: 1, lastVisit: Date())]
        var all = CommandBarSources.all
        all.write()
        let withHistory = CommandRanker.results(for: "zqlive", manager: nil, profile: profile, suggestions: [], history: history,
                                                editingCurrent: false, historyOnly: false)
        #expect(withHistory.contains { if case .bookmark(bookmark?.id) = $0.kind { true } else { false } })
        #expect(withHistory.contains { if case .history = $0.kind { true } else { false } })

        all.history = false
        all.write()
        let withoutHistory = CommandRanker.results(for: "zqlive", manager: nil, profile: profile, suggestions: [], history: history,
                                                   editingCurrent: false, historyOnly: false)
        #expect(withoutHistory.contains { if case .bookmark(bookmark?.id) = $0.kind { true } else { false } })
        #expect(!withoutHistory.contains { if case .history = $0.kind { true } else { false } })

        all.pinnedTabs = false
        all.write()
        let withoutPinned = CommandRanker.results(for: "zqlive", manager: nil, profile: profile, suggestions: [], history: history,
                                                  editingCurrent: false, historyOnly: false)
        #expect(!withoutPinned.contains { if case .bookmark = $0.kind { true } else { false } })
    }

    @Test func searchHistoryStillSearchesHistoryWithHistoryOff() {
        var sources = CommandBarSources.all
        sources.history = false
        let entry = HistoryEntry(url: URL(string: "https://historymode.example/page")!, title: "zqhistorymode", visitCount: 1, lastVisit: Date())
        let profile = Profiles.shared.default
        let typed = CommandRanker.results(for: "zqhistorymode", manager: nil, profile: profile, suggestions: [], history: [entry],
                                          editingCurrent: false, historyOnly: true, sources: sources)
        #expect(typed.contains { $0.kind == .history(entry.url) })
        let recent = CommandRanker.results(for: "", manager: nil, profile: profile, suggestions: [], history: [entry],
                                           editingCurrent: false, historyOnly: true, sources: sources)
        #expect(recent.contains { $0.kind == .history(entry.url) })
        let nothing = CommandRanker.results(for: "zqhistorymode", manager: nil, profile: profile, suggestions: [], history: [],
                                            editingCurrent: false, historyOnly: true, sources: sources)
        #expect(nothing.contains { if case .search = $0.kind { true } else { false } })
    }
}

private extension CommandBarSources {
    func withAllOff() -> CommandBarSources {
        var copy = self
        for source in CommandBarSource.allCases { copy[source] = false }
        return copy
    }
}
