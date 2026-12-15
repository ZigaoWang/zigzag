import Foundation
import Testing
@testable import Zigzag

/// Files a 0.9.5 Debug build wrote (Fixtures/zigzag-0.9.5): two spaces on two profiles, pinned tabs in a folder, a live
/// folder, a favorite, a split and history. This Zigzag reads each and writes it back with nothing an older one kept
/// left out or changed.
@MainActor @Suite struct UpgradeFixtureTests {
    private static let fixtures: URL = {
        let repo = ProcessInfo.processInfo.environment["ZZ_REPO"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return repo.appendingPathComponent("ZigzagTests/Fixtures/zigzag-0.9.5", isDirectory: true)
    }()

    /// A copy to read, as JSONStore sets aside a file it can't read and the fixture must stay.
    private func copy(_ name: String) throws -> URL {
        let folder = try FileManager.default.scratchFolder("UpgradeFixture")
        let url = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent(name), to: url)
        return url
    }

    private func json(_ data: Data) throws -> Any { try JSONSerialization.jsonObject(with: data) }

    /// Every key and value in `old` that isn't in `new`, by path. Keys `new` adds are fine; numbers may differ by
    /// rounding, as dates go through Date.
    private func dropped(_ old: Any, _ new: Any, at path: String = "") -> [String] {
        switch (old, new) {
        case let (old as [String: Any], new as [String: Any]):
            return old.flatMap { key, value in new[key].map { dropped(value, $0, at: "\(path).\(key)") } ?? ["\(path).\(key) is gone"] }
        case let (old as [Any], new as [Any]):
            guard old.count == new.count else { return ["\(path) had \(old.count), has \(new.count)"] }
            return zip(old, new).enumerated().flatMap { dropped($1.0, $1.1, at: "\(path)[\($0)]") }
        case let (old as NSNumber, new as NSNumber):
            return abs(old.doubleValue - new.doubleValue) < 0.001 ? [] : ["\(path) was \(old), is \(new)"]
        case let (old as String, new as String):
            return old == new ? [] : ["\(path) was \(old), is \(new)"]
        default:
            return "\(old)" == "\(new)" ? [] : ["\(path) was \(old), is \(new)"]
        }
    }

    @Test func theLibraryIsReadWhole() throws {
        let file = try copy("Library.json")
        let original = try json(Data(contentsOf: file))
        let stored = try #require(JSONStore.load(Library.Stored.self, from: file))
        #expect(stored.spaces.map(\.name) == ["Personal", "Second"])
        // What a launch does to the spaces it reads changes nothing a 0.9.5 space kept.
        #expect(stored.spaces.map(\.upgraded) == stored.spaces)
        let personal = stored.spaces[0]
        #expect(personal.bookmarks.count == 7)
        let folders = try #require(personal.folders)
        #expect(folders.map(\.name) == ["New Folder", "Local Feed"])
        #expect(folders[1].live?.items.count == 4)
        #expect(stored.favorites?.map(\.title) == ["Page 4"])
        let written = try json(#require(JSONStore.encode(stored)))
        #expect(dropped(original, written) == [])
    }

    @Test func theSessionIsReadWhole() throws {
        let file = try copy("Session.json")
        let original = try json(Data(contentsOf: file))
        let session = try #require(JSONStore.load(SessionState.self, from: file))
        #expect(session.windows.count == 1)
        #expect(session.windows[0].bookmarkTabs.count == 5)
        #expect(session.windows[0].splits?.count == 1)
        let written = try json(#require(JSONStore.encode(session)))
        #expect(dropped(original, written) == [])
    }

    @Test func profilesAndLiveFoldersAreReadWhole() throws {
        let profiles = try copy("Profiles.json")
        let original = try json(Data(contentsOf: profiles))
        let directory = try #require(JSONStore.load(ProfileDirectory.self, from: profiles))
        #expect(directory.all.compactMap(\.name).contains("Work"))
        #expect(dropped(original, try json(#require(JSONStore.encode(directory)))) == [])

        let live = try #require(JSONStore.load([UUID: LiveFolders.State].self, from: try copy("LiveFolders.json")))
        let state = try #require(live.values.first)
        #expect(state.unread == ["item1", "item2", "item3", "item4"])
        #expect(state.seen.count == 4)
        #expect(state.checked != nil)
    }

    @Test func historyIsReadWhole() throws {
        let store = HistoryStore(path: try copy("History.sqlite").path)
        let pages = store.recent(limit: 20).map(\.url.lastPathComponent)
        #expect(Set(pages) == Set((1...6).map { "p\($0).html" }))
    }
}

/// Files and settings 0.10.4, the last stable before 1.0, wrote through its own model code (Fixtures/zigzag-0.10.4):
/// spaces on two profiles, pins in nested folders, splits, favorites, a session of two windows with nested and grouped
/// tabs, archive, an installed site, history, an extension's state, session cookies and sessionStorage kept at quit,
/// and site settings. This Zigzag reads each as launch does and loses or changes nothing.
@MainActor @Suite struct UpgradeFrom0104Tests {
    private static let fixtures: URL = {
        let repo = ProcessInfo.processInfo.environment["ZZ_REPO"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return repo.appendingPathComponent("ZigzagTests/Fixtures/zigzag-0.10.4", isDirectory: true)
    }()

    private func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

    /// A copy of the whole folder, as launch may set aside or rewrite what it reads and the fixture must stay.
    private func copy() throws -> URL {
        let folder = try FileManager.default.scratchFolder("Upgrade0104").appendingPathComponent("data", isDirectory: true)
        try FileManager.default.copyItem(at: Self.fixtures, to: folder)
        return folder
    }

    private func json(_ url: URL) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: url)) }

    /// Every key and value in `old` that isn't in `new`, by path (as UpgradeFixtureTests.dropped).
    private func dropped(_ old: Any, _ new: Any, at path: String = "") -> [String] {
        switch (old, new) {
        case let (old as [String: Any], new as [String: Any]):
            return old.flatMap { key, value in new[key].map { dropped(value, $0, at: "\(path).\(key)") } ?? ["\(path).\(key) is gone"] }
        case let (old as [Any], new as [Any]):
            guard old.count == new.count else { return ["\(path) had \(old.count), has \(new.count)"] }
            return zip(old, new).enumerated().flatMap { dropped($1.0, $1.1, at: "\(path)[\($0)]") }
        case let (old as NSNumber, new as NSNumber):
            return abs(old.doubleValue - new.doubleValue) < 0.001 ? [] : ["\(path) was \(old), is \(new)"]
        default:
            return "\(old)" == "\(new)" ? [] : ["\(path) was \(old), is \(new)"]
        }
    }

    /// Read and written again by this Zigzag with nothing 0.10.4 kept left out.
    private func roundTrip<T: Codable>(_ type: T.Type, _ file: URL) throws {
        let value = try #require(JSONStore.load(type, from: file), "\(file.lastPathComponent) can't be read")
        let written = try JSONSerialization.jsonObject(with: #require(JSONStore.encode(value)))
        #expect(dropped(try json(file), written) == [], "\(file.lastPathComponent)")
    }

    @Test func spacesPinsFoldersAndFavoritesComeBack() throws {
        let data = try copy()
        let file = data.appendingPathComponent("Library.json")
        let original = try json(file)
        let stored = try #require(JSONStore.load(Library.Stored.self, from: file))
        let profiles = try #require(JSONStore.load(ProfileDirectory.self, from: data.appendingPathComponent("Profiles.json")))
        // What Library.init does with what it read.
        let spaces = Library.keepingDefaultColors(stored.spaces.map(\.upgraded))
        let (favorites, favoriteSplits) = Library.tidied(stored.favorites ?? [], splits: stored.favoriteSplits ?? [], directory: profiles)

        #expect(spaces.map(\.id) == [id(1), id(2)])
        #expect(spaces.map(\.name) == ["Personal", "Side Project ✨"])
        #expect(spaces.map(\.color) == [.slate, .coral])
        #expect(spaces.map(\.defaultColor) == [.slate, .fern])
        let side = spaces[1]
        #expect(side.hue == 0.42 && side.intensity == 0.7 && side.appearance == "dark" && side.grain == 0.3)
        #expect(side.hue2 == 0.8 && side.intensity2 == 0.5 && side.angle == 45 && side.icon == "leaf")
        #expect(side.bookmarks.map(\.title) == ["Repo"])
        let personal = spaces[0]
        #expect(personal.bookmarks.map(\.title) == ["Mail", "Docs", "Calendar", "Inner", "Left", "Right"])
        #expect(personal.bookmarks[1].icon == "doc.text")
        let folders = try #require(personal.folders)
        #expect(folders.map(\.name) == ["Work", "Nested"])
        #expect(folders[0].bookmarkIDs == [id(102), id(103)] && folders[0].icon == "🧰" && folders[0].isOpen)
        #expect(folders[1].parentID == id(201) && folders[1].bookmarkIDs == [id(104)] && !folders[1].isOpen)
        #expect(personal.pinnedSplits?.map(\.ids) == [[id(105), id(106)]])
        #expect(favorites.map(\.title) == ["News", "A", "B"])
        #expect(favoriteSplits.map(\.ids) == [[id(302), id(303)]])
        #expect(stored.siteRoutes?.rules.map(\.site) == ["github.com"])
        #expect(stored.siteRoutes?.rules.first?.spaceID == id(2))
        #expect(stored.searchEngine == .duckDuckGo)
        #expect(stored.importedFromArc == true)
        // Written back as launch writes it, nothing 0.10.4 kept is gone.
        var after = stored
        after.spaces = spaces
        #expect(dropped(original, try JSONSerialization.jsonObject(with: #require(JSONStore.encode(after)))) == [])
    }

    @Test func profilesKeepTheirSpacesAndFavorites() throws {
        let file = try copy().appendingPathComponent("Profiles.json")
        let directory = try #require(JSONStore.load(ProfileDirectory.self, from: file))
        #expect(directory.all.map(\.name) == [nil, "Work"])
        #expect(directory.profileID(ofSpace: id(2)) == id(501))
        #expect(directory.profileID(ofSpace: id(1)) == Profile.defaultID)
        #expect(directory.profileID(ofFavorite: id(301)) == id(501))
        #expect(dropped(try json(file), try JSONSerialization.jsonObject(with: #require(JSONStore.encode(directory)))) == [])
    }

    @Test func windowsAndTabsComeBack() throws {
        let file = try copy().appendingPathComponent("Session.json")
        let session = try #require(JSONStore.load(SessionState.self, from: file))
        #expect(session.windows.count == 2)
        let first = session.windows[0]
        #expect(first.frame == [100, 120, 1400, 900] && first.sidebarWidth == 260 && first.currentSpaceID == id(1))
        #expect(first.spaces.map { $0.tabs.map(\.title) } == [["Tab 1", "Tab 2", "Tab 3", "Tab 4", "Tab 5"], ["Tab 6", "Tab 7"]])
        #expect(first.spaces[0].tabs[1].parentID == id(601))
        #expect(first.spaces[0].tabs[2].groupID == id(701) && first.spaces[0].tabs[3].groupID == id(701))
        #expect(first.spaces[0].tabs[4].customTitle == "Renamed")
        #expect(first.spaces[0].selectedTabID == id(605))
        #expect(first.tabGroups?.map(\.name) == ["Trip"])
        #expect(first.bookmarkTabs.map(\.bookmarkID) == [id(101)])
        let split = try #require(first.splits?.first)
        #expect(split.ids == [id(606), id(607)] && split.ratio == 0.4 && split.vertical)
        #expect(session.windows[1].spaces.first?.tabs.map(\.url?.absoluteString) == ["https://site9.example.net/path?q=9"])
        #expect(session.windows[1].sidebarVisible == false)
        #expect(dropped(try json(file), try JSONSerialization.jsonObject(with: #require(JSONStore.encode(session)))) == [])
    }

    @Test func archiveAppsAndExtensionsComeBack() throws {
        let data = try copy()
        try roundTrip([ArchivedTab].self, data.appendingPathComponent("Archive.json"))
        try roundTrip([WebApp].self, data.appendingPathComponent("WebApps.json"))
        try roundTrip(ExtensionStore.Package.self, data.appendingPathComponent("ext-package.json"))
        try roundTrip(ExtensionInstalls.State.self, data.appendingPathComponent("ext-state.json"))
        let apps = try #require(JSONStore.load([WebApp].self, from: data.appendingPathComponent("WebApps.json")))
        #expect(apps.first?.name == "Mail App" && apps.first?.profileID == id(501) && apps.first?.hidesToolbar == true)
        let state = try #require(JSONStore.load(ExtensionInstalls.State.self, from: data.appendingPathComponent("ext-state.json")))
        #expect(state.enabled == false && state.grantedPermissions == ["storage", "tabs"] && state.siteAccess == .sites && state.allowsPrivate == true)
    }

    @Test func historyComesBack() throws {
        let store = HistoryStore(path: try copy().appendingPathComponent("History.sqlite").path)
        let pages = store.recent(limit: 20)
        #expect(Set(pages.map(\.title)) == Set((1...5).map { "History \($0)" }))
        #expect(pages.first { $0.title == "History 4" }?.visitCount == 4)
    }

    @Test func sessionCookiesAndStorageComeBack() throws {
        let data = try copy()
        let cookies = SessionCookies.read(SessionCookies.file(in: data))
        #expect(cookies.map(\.name) == ["sid", "cart"])
        #expect(cookies[0].value == "abc123" && cookies[0].domain == ".example.com" && cookies[0].secure && cookies[0].httpOnly && cookies[0].sameSite == "lax")
        let storage = SavedSessionStorage.read(SavedSessionStorage.file(in: data))
        #expect(storage.map(\.tab) == [id(605)])
        #expect(storage.first?.items == [["draft", "hello"], ["step", "2"]])
        #expect(storage.first?.origin == "https://site5.example.net")
    }

    @Test func settingsComeBackThroughLaunchsMigrations() throws {
        let data = try copy()
        let saved = try #require(NSDictionary(contentsOf: data.appendingPathComponent("defaults.plist")) as? [String: Any])
        let name = "UpgradeFrom0104-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        defaults.setPersistentDomain(saved, forName: name)
        // What 0.10.4 noted about itself as it ran.
        defaults.set("195", forKey: "LastRunBuild")
        defaults.set("0.10.4", forKey: "LastRunVersion")
        let (permissions, agents) = (SitePermissions.defaults, SiteUserAgents.defaults)
        SitePermissions.defaults = defaults
        SiteUserAgents.defaults = defaults
        defer { SitePermissions.defaults = permissions; SiteUserAgents.defaults = agents }

        // Launch, in AppDelegate.applicationWillFinishLaunching's order.
        UpdateBackup.backUpIfUpdated(build: "204", version: "1.0.0", defaults: defaults, root: data)
        SitePermissions.migrateHostOnlyAnswers(profile: Profile.defaultID)
        SitePermissions.migrateMediaAnswers(profile: Profile.defaultID)
        SitePermissions.migrateAnswersToActions(profile: Profile.defaultID)

        #expect(SitePermissions.choice(.camera, origin: "https://meet.example.com", profile: Profile.defaultID) == .allow)
        #expect(SitePermissions.choice(.notifications, origin: "https://spam.example.com", profile: Profile.defaultID) == .block)
        #expect(SitePermissions.choice(.popups, origin: "https://bank.example.com", profile: Profile.defaultID) == .allow)
        #expect(SitePermissions.choice(.location, origin: "https://maps.example.com", profile: Profile.defaultID) == .block)
        #expect(SiteUserAgents.all == ["example.com": .chrome, "legacy.example.org": .custom("Mozilla/5.0 Custom")])
        #expect(defaults.string(forKey: "ArchiveTabsAfter") == "week")
        // Every setting 0.10.4 kept is still there as it was.
        let now = defaults.persistentDomain(forName: name) ?? [:]
        #expect(dropped(saved, now) == [])
        // And the update made a backup of what 0.10.4 left, named for it.
        let backup = try #require(UpdateBackup.restorable(in: data))
        #expect(backup.lastPathComponent.hasSuffix(" 0.10.4"))
        for file in ["Library.json", "Profiles.json", "Session.json", "History.sqlite"] {
            #expect(FileManager.default.contentsEqual(atPath: backup.appendingPathComponent(file).path, andPath: Self.fixtures.appendingPathComponent(file).path), "\(file)")
        }
    }
}
