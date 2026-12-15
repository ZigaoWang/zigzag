import AppKit
import Foundation
import Testing
@testable import Zigzag

/// File › Export Your Data…: the bookmarks file other browsers import, and the backup File › Import restores.
@MainActor struct ExportTests {
    private func page(_ path: String, _ title: String) -> Bookmark {
        Bookmark(url: URL(string: "https://example.com/\(path)")!, title: title)
    }

    /// A space with a page at the top, a folder holding a page and a subfolder, an empty folder and a split.
    private func sampleSpace(name: String = "Work") -> SpaceInfo {
        let top = page("top", "Top & <Best>"), inner = page("inner?a=1&b=\"2\"", "Inner"), deep = page("deep", "Deep")
        let left = page("left", "Left"), right = page("right", "Right")
        var space = SpaceInfo(name: name, color: .sky)
        space.bookmarks = [top, inner, deep, left, right]
        let outer = BookmarkFolder(name: "Docs \"&\" notes", bookmarkIDs: [inner.id])
        let sub = BookmarkFolder(name: "Sub", bookmarkIDs: [deep.id], parentID: outer.id)
        let empty = BookmarkFolder(name: "Empty")
        space.folders = [outer, sub, empty]
        space.pinnedSplits = [PinnedSplit(left: left.id, right: right.id)]
        return space
    }

    private func contents(_ spaces: [SpaceInfo], favorites: [Bookmark] = [], directory: ProfileDirectory = ProfileDirectory()) -> Library.Contents {
        Library.Contents(spaces: spaces, favorites: favorites, favoriteSplits: [], siteRoutes: [], directory: directory)
    }

    // MARK: Bookmarks file

    @Test func theBookmarksFileNestsAsTheSidebarAndReadsBackThroughTheImporter() {
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID)]
        backup.spaces = [sampleSpace(), SpaceInfo(name: "Nothing yet", color: .rose)]
        backup.favorites = [page("mail", "Mail")]
        let tree = BookmarksExport.tree(backup)
        let favorites = BookmarksExport.favoritesName
        #expect(tree.map(\.name) == [favorites, "Work", "Nothing yet"])
        // The empty folder sits at the top of its level; a split's pages follow one another.
        guard case .folder(_, let work) = tree[1] else { Issue.record("no Work folder"); return }
        #expect(work.map(\.name) == ["Empty", "Top & <Best>", "Docs \"&\" notes", "Left", "Right"])

        let html = BookmarksExport.html(tree)
        #expect(html.hasPrefix("<!DOCTYPE NETSCAPE-Bookmark-file-1>"))
        #expect(html.contains("Top &amp; &lt;Best&gt;"))
        #expect(html.contains("HREF=\"https://example.com/inner?a=1&amp;b=%222%22\"") || html.contains("HREF=\"https://example.com/inner?a=1&amp;b=&quot;2&quot;\""))
        #expect(!html.contains("<Best>"))
        let read = BookmarksHTML.bookmarks(in: html).map { ($0.folders + [$0.title]).joined(separator: " / ") }
        // Favorites stay a folder of their own, not folded away as a browser's own Favorites folder is.
        #expect(read == ["\(favorites) / Mail", "Work / Top & <Best>", "Work / Docs \"&\" notes / Inner", "Work / Docs \"&\" notes / Sub / Deep", "Work / Left", "Work / Right"])
        #expect(BookmarksHTML.bookmarks(in: html).first { $0.title == "Inner" }?.url.absoluteString.contains("a=1&b=") == true)
    }

    @Test func eachProfileIsAFolderWithItsOwnFavoritesAndSpaces() {
        var directory = ProfileDirectory()
        let work = directory.add(name: "Work")
        var backup = ZigzagBackup()
        backup.profiles = directory.all
        let home = SpaceInfo(name: "Home", color: .sky), office = SpaceInfo(name: "Office", color: .rose)
        backup.spaces = [home, office]
        backup.spaceProfiles = [office.id.uuidString: work.id]
        let mine = page("mine", "Mine"), theirs = page("theirs", "Theirs")
        backup.favorites = [mine, theirs]
        backup.favoriteProfiles = [theirs.id.uuidString: work.id]
        backup.openTabs = [ZigzagBackup.SpaceTabs(spaceID: office.id, rows: [[ZigzagBackup.Page(url: URL(string: "https://example.org/a")!, title: "A")]])]
        let tree = BookmarksExport.tree(backup)
        let favorites = BookmarksExport.favoritesName
        let openTabs = String(localized: "Open Tabs", comment: "Folder in an exported bookmarks file holding a space's open tabs, not pinned ones.")
        #expect(tree.map(\.name) == [ProfileInfo(id: Profile.defaultID).displayName, "Work"])
        #expect(tree[0].children.map(\.name) == [favorites, "Home"])
        #expect(tree[1].children.map(\.name) == [favorites, "Office"])
        #expect(tree[1].children[0].children.map(\.name) == ["Theirs"])
        #expect(tree[1].children[1].children.map(\.name) == [openTabs])
    }

    @Test func privateWindowsTabsAreLeftOut() {
        let space = UUID()
        let everyday = TabManager(spaceID: space), secret = TabManager(spaceID: space, isPrivate: true)
        defer { everyday.invalidate(); secret.invalidate() }
        let a = Tab(url: URL(string: "https://example.com/a")!, title: "A", spaceID: space)
        let b = Tab(url: URL(string: "https://example.com/b")!, title: "B", spaceID: space)
        everyday.adopt([a, b], in: space)
        everyday.makeSplit(a, with: b)
        secret.adopt([Tab(url: URL(string: "https://example.com/hidden")!, title: "Hidden", spaceID: space)], in: space)
        let open = ZigzagBackup.openTabs(of: [secret, everyday], spaces: [space])
        #expect(open.map { $0.rows.map { $0.map(\.title) } } == [[["A", "B"]]])
    }

    @Test func defaultNamesCarryTheDate() {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 11; parts.day = 24; parts.hour = 12
        let date = Calendar.current.date(from: parts)!
        #expect(DataExport.stamp(date) == "2026-11-24")
        #expect(DataExport.bookmarksName(date).hasSuffix("2026-11-24.html"))
        #expect(DataExport.backupName(date).hasSuffix("2026-11-24.zigzagbackup"))
        let folder = URL(fileURLWithPath: "/tmp/x")
        let taken: Set<String> = ["/tmp/x/a.html", "/tmp/x/a 2.html"]
        #expect(DataExport.unusedFile(named: "a.html", in: folder) { taken.contains($0.path) }.lastPathComponent == "a 3.html")
    }

    // MARK: Backup file

    @Test func aBackupReadsBackAsItWasWritten() throws {
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID)]
        backup.spaces = [sampleSpace()]
        backup.favorites = [page("mail", "Mail")]
        backup.pageIcons = ["x.png": Data([1, 2, 3])]
        backup.history = [ZigzagBackup.ProfileHistory(profile: Profile.defaultID, visits: [ZigzagBackup.Visit(url: URL(string: "https://example.com")!, title: "E", count: 3, lastVisit: Date(timeIntervalSince1970: 1_700_000_000))])]
        backup.settings = ZigzagBackup.Settings(searchEngine: .duckDuckGo, values: [
            "AskBeforeQuitting": .bool(true), "ArchiveTabsAfter": .string("week"), "FavoritesPerRow": .int(4), "DefaultZoom": .double(1.25),
            "SiteBoosts": .data(Data([9, 8])), "TranslateNever": .array([.string("fr")]), "ZoomLevels": .dictionary(["a.com": .double(1.5)]),
        ])
        let data = try backup.encoded()
        let read = try ZigzagBackup.decode(data).get()
        #expect(read.spaces == backup.spaces)
        #expect(read.favorites == backup.favorites)
        #expect(read.pageIcons == backup.pageIcons)
        #expect(read.history?.first?.visits == backup.history?.first?.visits)
        #expect(read.settings == backup.settings)
        #expect(read.version == ZigzagBackup.currentVersion)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"format\" : \"Zigzag Backup\""))
        #expect(!json.lowercased().contains("password\""))
    }

    /// A folder's place is in the backup and comes back on a new Mac; one already here keeps its own.
    @Test func aFoldersPlaceSurvivesABackupAndRestore() throws {
        let top = page("top", "Top")
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = [top]
        var last = BookmarkFolder(name: "Last")
        last.rank = 0.5
        space.folders = [last]
        var backup = ZigzagBackup()
        backup.spaces = [space]
        let read = try ZigzagBackup.decode(try backup.encoded()).get()
        #expect(read.spaces[0].folders?.first?.rank == 0.5)
        // A new Mac: the folder keeps the place it had, through the merge and the final tidy.
        let merge = read.merged(into: contents([]))
        let restored = try #require(merge.contents.spaces.first)
        #expect(restored.folders?.first?.rank == 0.5)
        let tidy = Library.tidied(restored.bookmarks, restored.folders ?? [])
        #expect(tidy.1.first?.rank == 0.5)
        // A library that already has the folder keeps its own place: the backup's counts other pages.
        var here = space
        here.folders?[0].rank = nil
        let merged = read.merged(into: contents([here]))
        #expect(merged.contents.spaces[0].folders?.first?.rank == nil)
    }

    @Test func aNewerOrForeignFileIsNotRead() throws {
        var newer = ZigzagBackup()
        newer.version = ZigzagBackup.currentVersion + 1
        #expect(ZigzagBackup.decode(try newer.encoded()).failure == .newer)
        #expect(ZigzagBackup.decode(Data("{\"spaces\": []}".utf8)).failure == .unreadable)
        #expect(ZigzagBackup.decode(Data("not json".utf8)).failure == .unreadable)
    }

    /// One malformed entry is skipped and counted, not allowed to reject the rest of the backup (#838).
    @Test func aDamagedBackupKeepsWhatCanBeRead() throws {
        let keep = page("keep", "Keep"), bad = page("bad", "Bad")
        var space = SpaceInfo(name: "Personal", color: .sky)
        space.bookmarks = [keep, bad]
        var badColor = SpaceInfo(name: "Work", color: .rose)
        badColor.bookmarks = [page("work", "Work")]
        var backup = ZigzagBackup()
        backup.spaces = [space, badColor]
        backup.favorites = [page("keepfav", "Keep Fav"), page("badfav", "Bad Fav"), page("number", "Number 42")]

        var object = try #require(try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
        var rawSpaces = try #require(object["spaces"] as? [[String: Any]])
        var rawBookmarks = try #require(rawSpaces[0]["bookmarks"] as? [[String: Any]])
        // A string URL decodes as a relative URL; a number fails to decode at all. Both are malformed here.
        rawBookmarks[1]["url"] = "/not-a-page"
        rawSpaces[0]["bookmarks"] = rawBookmarks
        rawSpaces[1]["color"] = "rainbow"
        object["spaces"] = rawSpaces
        var rawFavorites = try #require(object["favorites"] as? [[String: Any]])
        rawFavorites[1]["url"] = "javascript:alert(1)"
        rawFavorites[2]["url"] = 42
        object["favorites"] = rawFavorites
        let data = try JSONSerialization.data(withJSONObject: object)

        let read = try ZigzagBackup.decodeReporting(data).get()
        #expect(read.backup.spaces.map(\.name) == ["Personal", "Work"])
        #expect(read.backup.spaces[0].bookmarks.map(\.title) == ["Keep"])
        #expect(read.backup.spaces[1].color == .graphite)
        #expect(read.backup.favorites.map(\.title) == ["Keep Fav"])
        #expect(read.skippedEntries == 3)
        let merged = read.backup.merged(into: contents([]))
        #expect(merged.contents.spaces.flatMap(\.bookmarks).map(\.title) == ["Keep", "Work"])
    }

    /// A relative or non-web URL is left out even when the whole backup decodes, and open tabs and History keep only
    /// web addresses too (#838).
    @Test func aNonWebAddressIsLeftOutEvenWhenTheRestDecodes() throws {
        var space = sampleSpace()
        space.bookmarks.append(Bookmark(url: URL(string: "/relative")!, title: "Relative"))
        var backup = ZigzagBackup()
        backup.spaces = [space]
        backup.favorites = [Bookmark(url: URL(string: "javascript:alert(1)")!, title: "Script"),
                             Bookmark(url: URL(string: "/relative")!, title: "Relative")]
        backup.openTabs = [ZigzagBackup.SpaceTabs(spaceID: UUID(), rows: [
            [ZigzagBackup.Page(url: URL(string: "https://example.com/")!, title: "Page"),
             ZigzagBackup.Page(url: URL(string: "file:///etc/passwd")!, title: "File")],
            [ZigzagBackup.Page(url: URL(string: "/relative")!, title: "Relative")],
        ])]
        backup.history = [ZigzagBackup.ProfileHistory(profile: Profile.defaultID, visits: [
            ZigzagBackup.Visit(url: URL(string: "https://example.com/")!, title: "Page", count: 1, lastVisit: Date()),
            ZigzagBackup.Visit(url: URL(string: "about:blank")!, title: "Blank", count: 1, lastVisit: Date()),
        ])]

        let read = try ZigzagBackup.decodeReporting(try backup.encoded()).get()
        #expect(read.backup.spaces.first?.bookmarks.map(\.title) == space.bookmarks.dropLast().map(\.title))
        #expect(read.backup.favorites.isEmpty)
        #expect(read.backup.openTabs?.flatMap(\.rows).flatMap { $0 }.map(\.title) == ["Page"])
        #expect(read.backup.history?.flatMap(\.visits).map(\.title) == ["Page"])
        #expect(read.skippedEntries == 6)
    }

    /// A header with no sections is not a backup; a missing or null section is counted while the rest still reads.
    @Test func aBackupWithoutSectionsIsNotReadButAMissingOneIsCounted() throws {
        let headerOnly = Data("{\"format\": \"Zigzag Backup\", \"version\": 1}".utf8)
        #expect(ZigzagBackup.decode(headerOnly).failure == .unreadable)
        let headerAndStamp = Data("{\"format\": \"Zigzag Backup\", \"version\": 1, \"created\": \"2026-11-24T00:00:00Z\"}".utf8)
        #expect(ZigzagBackup.decode(headerAndStamp).failure == .unreadable)

        var backup = ZigzagBackup()
        backup.spaces = [sampleSpace()]
        backup.favorites = [page("mail", "Mail")]
        let sound = try ZigzagBackup.decodeReporting(try backup.encoded()).get()
        #expect(sound.skippedEntries == 0)

        let object = try #require(try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
        var absent = object
        absent.removeValue(forKey: "favorites")
        let readAbsent = try ZigzagBackup.decodeReporting(try JSONSerialization.data(withJSONObject: absent)).get()
        #expect(readAbsent.backup.spaces.map(\.name) == ["Work"])
        #expect(readAbsent.backup.favorites.isEmpty)
        #expect(readAbsent.skippedEntries == 1)

        var nulled = object
        nulled["favorites"] = NSNull()
        let readNull = try ZigzagBackup.decodeReporting(try JSONSerialization.data(withJSONObject: nulled)).get()
        #expect(readNull.backup.spaces.map(\.name) == ["Work"])
        #expect(readNull.backup.favorites.isEmpty)
        #expect(readNull.skippedEntries == 1)
    }

    /// Restoring says when entries were skipped, and says nothing of the sort for a sound backup (#838).
    @Test func aRestoreSaysWhenEntriesWereSkipped() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-backup-restore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }

        let soundFile = folder.appendingPathComponent("Sound.zigzagbackup")
        try ZigzagBackup().encoded().write(to: soundFile)
        let sound = await ZigzagBackup.restore(soundFile, settings: false)
        #expect(sound.notes.isEmpty)

        var backup = ZigzagBackup()
        backup.favorites = [page("keep", "Keep"), page("bad", "Bad")]
        var object = try #require(try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
        var rawFavorites = try #require(object["favorites"] as? [[String: Any]])
        rawFavorites[1]["url"] = 42
        object["favorites"] = rawFavorites
        let damagedFile = folder.appendingPathComponent("Damaged.zigzagbackup")
        try JSONSerialization.data(withJSONObject: object).write(to: damagedFile)
        let damaged = await ZigzagBackup.restore(damagedFile, settings: false)
        let skippedNote = String(localized: "Some entries in the backup couldn’t be read, so they were skipped.",
                                 comment: "Note in the Import window after restoring a Zigzag backup that had unreadable entries.")
        #expect(damaged.notes.contains(skippedNote))
    }

    @Test func settingsCarryPreferencesNeverSecretsOrCounters() throws {
        let name = "zigzag-export-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        let other = UUID(), gone = UUID()
        for (key, value) in [("AskBeforeQuitting", true as Any), ("SiteBoosts", Data([1])), ("CookiesKeptSites.\(other.uuidString)", ["a.com"]),
                             ("CookiesKeptSites.\(gone.uuidString)", ["b.com"]), ("AllowsAIApps", true), ("MCPPort", 8123),
                             ("AllowJavaScriptFromAppleEvents", true), ("TrustedCertificates", ["x"]), ("PasswordsManager", "id"),
                             ("LaunchCount", 40), ("TutorialDone", true), ("LastRunVersion", "0.9.4")] {
            defaults.set(value, forKey: key)
        }
        let settings = ZigzagBackup.settings(from: defaults, profiles: [Profile.defaultID, other])
        #expect(Set(settings.values.keys) == ["AskBeforeQuitting", "SiteBoosts", "CookiesKeptSites.\(other.uuidString)"])

        // A backup that names more than that only ever writes the carried ones, and only for profiles here.
        let target = try #require(UserDefaults(suiteName: name + "-in"))
        defer { target.removeScratchSuite(name + "-in") }
        let crafted = ZigzagBackup.Settings(values: ["AllowsAIApps": .bool(true), "MCPPort": .int(1), "ReduceMotion": .bool(true),
                                                     "CookiesKeptSites.\(gone.uuidString)": .array([.string("b.com")])])
        #expect(ZigzagBackup.apply(crafted, to: target, profiles: [Profile.defaultID]) == 1)
        #expect(target.bool(forKey: "ReduceMotion"))
        #expect(target.object(forKey: "AllowsAIApps") == nil)
        #expect(target.object(forKey: "MCPPort") == nil)
        #expect(target.object(forKey: "CookiesKeptSites.\(gone.uuidString)") == nil)
    }

    // MARK: Restoring

    @Test func restoringTwiceAddsNothingTheSecondTime() {
        let space = sampleSpace()
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID)]
        backup.spaces = [space]
        backup.favorites = [page("mail", "Mail")]
        let existing = SpaceInfo(name: "Mine", color: .rose)
        let first = backup.merged(into: contents([existing]))
        #expect(first.spaces == 1)
        #expect(first.pinned == 5)
        #expect(first.favorites == 1)
        #expect(first.contents.spaces.map(\.name) == ["Mine", "Work"])
        let work = first.contents.spaces[1]
        #expect(work.folders?.count == 3)
        #expect(work.pinnedSplits?.count == 1)
        #expect(BookmarksExport.pinned(work) == BookmarksExport.pinned(space))

        let second = backup.merged(into: first.contents)
        #expect(second.spaces == 0 && second.pinned == 0 && second.favorites == 0)
        #expect(second.contents.spaces.map { $0.bookmarks.count } == [0, 5])
        #expect(second.contents.spaces[1].folders?.count == 3)
        #expect(second.contents.favorites.count == 1)
    }

    @Test func pinsThatDifferOnlyAfterTheHashAreBothRestored() {
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = [page("app#inbox", "Inbox"), page("app#sent", "Sent")]
        var backup = ZigzagBackup()
        backup.spaces = [space]
        backup.favorites = [page("mail#one", "One"), page("mail#two", "Two")]
        var here = space
        here.bookmarks = [page("app#inbox", "Inbox")]
        let merge = backup.merged(into: contents([here]))
        #expect(merge.contents.spaces[0].bookmarks.map(\.title).sorted() == ["Inbox", "Sent"])
        #expect(merge.contents.favorites.map(\.title).sorted() == ["One", "Two"])
    }

    /// Pinned by hand since the backup: only what the space doesn't have comes over, into the folder it was in.
    @Test func aSpaceThatsStillHereGainsOnlyWhatItLacks() {
        var space = sampleSpace()
        var backup = ZigzagBackup()
        backup.spaces = [space]
        var here = space
        here.bookmarks.removeAll { $0.title == "Deep" }
        here.folders = here.folders.map { folders in folders.map { var f = $0; f.bookmarkIDs.removeAll { id in !here.bookmarks.contains { $0.id == id } }; return f } }
        here.bookmarks.append(page("new", "Mine"))
        let merge = backup.merged(into: contents([here]))
        #expect(merge.spaces == 0)
        #expect(merge.pinned == 1)
        let result = merge.contents.spaces[0]
        let sub = result.folders?.first { $0.name == "Sub" }
        #expect(sub.map { $0.bookmarkIDs.compactMap { id in result.bookmarks.first { $0.id == id }?.title } } == ["Deep"])
        #expect(result.bookmarks.map(\.title).contains("Mine"))
        space.bookmarks = []
        #expect(Set(result.bookmarks.map(\.url)).count == result.bookmarks.count)
    }

    /// On a new Mac the first space, unpinned and of the same name, takes the backup's place and look.
    @Test func aNewMacsFirstSpaceTakesTheBackupsLook() {
        var personal = SpaceInfo(name: "Personal", color: .sage)
        personal.icon = "star"
        var backup = ZigzagBackup()
        backup.spaces = [personal, sampleSpace()]
        let fresh = SpaceInfo(name: "Personal", color: .sky)
        let merge = backup.merged(into: contents([fresh]))
        #expect(merge.contents.spaces.map(\.name) == ["Personal", "Work"])
        #expect(merge.contents.spaces[0].id == fresh.id)
        #expect(merge.contents.spaces[0].color == .sage)
        #expect(merge.contents.spaces[0].icon == "star")
        #expect(merge.spaceIDs[personal.id] == fresh.id)
    }

    @Test func profilesComeBackWithTheirSpacesAndFavorites() {
        var source = ProfileDirectory()
        let work = source.add(name: "Work", color: .rose)
        let office = SpaceInfo(name: "Office", color: .sky)
        let theirs = page("theirs", "Theirs")
        var backup = ZigzagBackup()
        backup.profiles = source.all
        backup.spaces = [office]
        backup.spaceProfiles = [office.id.uuidString: work.id]
        backup.favorites = [theirs]
        backup.favoriteProfiles = [theirs.id.uuidString: work.id]
        // The same page is a favorite of the first profile here, which doesn't stop it being Work's.
        let merge = backup.merged(into: contents([SpaceInfo(name: "Home", color: .rose)], favorites: [page("theirs", "Mine")]))
        let directory = merge.contents.directory
        #expect(directory.profile(work.id)?.name == "Work")
        #expect(directory.profileID(ofSpace: office.id) == work.id)
        #expect(merge.favorites == 1)
        #expect(merge.contents.favorites.filter { directory.profileID(ofFavorite: $0.id) == work.id }.map(\.title) == ["Theirs"])
    }

    @Test func pagesWhoseIDsAreTakenGetNewOnes() {
        var backup = ZigzagBackup()
        let space = sampleSpace()
        backup.spaces = [space]
        // Another space here already uses one of its pages' IDs, at another address.
        var other = SpaceInfo(name: "Other", color: .rose)
        other.bookmarks = [Bookmark(id: space.bookmarks[0].id, url: URL(string: "https://example.net/")!, title: "Taken")]
        let merge = backup.merged(into: contents([other]))
        let ids = merge.contents.spaces.flatMap { $0.bookmarks.map(\.id) }
        #expect(Set(ids).count == ids.count)
        #expect(merge.contents.spaces[1].bookmarks.count == 5)
    }

    // MARK: Opened from Finder

    @Test func aBackupOpenedFromFinderGoesToTheImportWindowNeverATab() {
        #expect(AppDelegate.documentRoute(URL(fileURLWithPath: "/tmp/Zigzag Backup 2026-11-24.zigzagbackup")) == .restore)
        #expect(AppDelegate.documentRoute(URL(fileURLWithPath: "/tmp/old.ZIGZAGBACKUP")) == .restore)
        #expect(AppDelegate.documentRoute(URL(fileURLWithPath: "/tmp/page.html")) == .page)
        #expect(AppDelegate.documentRoute(URL(string: "https://example.com/a.zigzagbackup")!) == .page)
        #expect(AppDelegate.documentRoute(URL(string: "ftp://example.com/")!) == .ignore)
    }

    /// Opened from Finder, a backup is only asked about: nothing changes until the question is answered.
    @Test func aBackupOpenedFromFinderAsksBeforeRestoring() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var backup = ZigzagBackup()
        backup.spaces = [sampleSpace(name: "From Finder \(UUID().uuidString)")]
        let file = folder.appendingPathComponent("Test.zigzagbackup")
        try backup.encoded().write(to: file)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = ImportView(presentation: .window, detect: { [] })
        window.contentView = view
        view.offerBackup(file)
        #expect(view.subviews.contains { $0 is ConfirmSheet })
        #expect(view.stage == .choose)
        #expect(Library.shared.snapshot == before)
    }

    // MARK: Made off the main thread

    /// Making a backup doesn't need the main actor: the pictures' and History's contents are read and the whole file
    /// encoded on whatever task calls `prepared` (#839).
    @Test func aBackupIsMadeAndEncodedOffTheMainThread() async throws {
        var backup = ZigzagBackup()
        backup.spaces = [sampleSpace()]
        backup.history = [ZigzagBackup.ProfileHistory(profile: Profile.defaultID, visits: [
            ZigzagBackup.Visit(url: URL(string: "https://example.com/a")!, title: "A", count: 2, lastVisit: Date(timeIntervalSince1970: 1_700_000_000)),
        ])]
        let folder = FileManager.default.temporaryDirectory
        let draft = ZigzagBackup.Draft(backup: backup, iconFolder: folder, backgroundFolder: folder)
        let data = try await Task.detached(priority: .userInitiated) {
            try ZigzagBackup.prepared(draft, histories: [])
        }.value
        let read = try ZigzagBackup.decode(data).get()
        #expect(read.spaces == backup.spaces)
        #expect(read.history?.first?.visits == backup.history?.first?.visits)
    }

    /// History goes in the backup newest first, and stops at the limit it's given (#839).
    @Test func historyCarriesTheNewestPagesUpToTheLimit() {
        let store = HistoryStore(path: ":memory:")
        for visit in 0..<6 {
            store.recordVisit(url: URL(string: "https://example.com/\(visit)")!, title: "Page \(visit)",
                              at: Date().addingTimeInterval(Double(visit) * 60))
        }
        let visits = store.exportedVisits(limit: 3)
        #expect(visits.map { $0.url.lastPathComponent } == ["5", "4", "3"])
    }

    /// History is read a page at a time, and a cancelled read stops after the page it's on (#839).
    @Test func cancellingHistoryStopsAtThePage() {
        let store = HistoryStore(path: ":memory:")
        for visit in 0..<6 {
            store.recordVisit(url: URL(string: "https://example.com/\(visit)")!, title: "Page \(visit)",
                              at: Date().addingTimeInterval(Double(visit) * 60))
        }
        let pages = ExportCounter()
        let visits = store.exportedVisits(limit: 6, page: 2, progress: { _ in pages.value += 1 }, cancelled: { pages.value >= 1 })
        #expect(pages.value == 1)
        #expect(visits.map { $0.url.lastPathComponent } == ["5", "4"])
    }

    /// A name that tries to leave the folder is left out; the pictures that are there are carried (#839).
    @Test func picturesAreCarriedAndNamesOutOfTheFolderAreNot() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-export-pictures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(count: 40).write(to: folder.appendingPathComponent("first.png"))
        try Data(count: 400).write(to: folder.appendingPathComponent("big.png"))
        let pictures = ZigzagBackup.pictures(["first.png", "big.png", "../escape.png"], in: folder)
        #expect(pictures.keys.sorted() == ["big.png", "first.png"])
        #expect(pictures["first.png"]?.count == 40)
    }

    // MARK: Writing the files

    /// Both files go in or neither does: the first is taken back out when the second can't be put in place (#876).
    @Test func anExportThatFailsPartwayLeavesNoFilesBehind() throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmarks = folder.appendingPathComponent("Bookmarks.html"), backup = folder.appendingPathComponent("Backup.zigzagbackup")
        var placed = 0
        let failure = ExportWriter.write([(url: bookmarks, data: Data("bookmarks".utf8)), (url: backup, data: Data("backup".utf8))]) { staged, url in
            placed += 1
            if placed == 2 { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.moveItem(at: staged, to: url)
        }
        #expect(failure?.failed == "Backup.zigzagbackup")
        #expect(failure?.leftBehind.isEmpty == true)
        // Nothing says an export is here when it isn't, and the staging folder went too.
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(left.isEmpty)
    }

    /// When even taking the first file back out fails, the failure names it, so the message can (#876).
    @Test func anExportNamesFilesItCouldntTakeBack() throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmarks = folder.appendingPathComponent("Bookmarks.html"), backup = folder.appendingPathComponent("Backup.zigzagbackup")
        let failure = ExportWriter.write([(url: bookmarks, data: Data("bookmarks".utf8)), (url: backup, data: Data("backup".utf8))],
                                         place: { staged, url in
                                             if url.lastPathComponent == "Backup.zigzagbackup" { throw CocoaError(.fileWriteUnknown) }
                                             try FileManager.default.moveItem(at: staged, to: url)
                                         },
                                         remove: { _ in throw CocoaError(.fileWriteNoPermission) })
        #expect(failure?.failed == "Backup.zigzagbackup")
        #expect(failure?.leftBehind == ["Bookmarks.html"])
    }

    /// When both can be put in place, both are there under their names and the staging folder is gone.
    @Test func anExportWritesEveryFile() throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmarks = folder.appendingPathComponent("Bookmarks.html"), backup = folder.appendingPathComponent("Backup.zigzagbackup")
        let failure = ExportWriter.write([(url: bookmarks, data: Data("bookmarks".utf8)), (url: backup, data: Data("backup".utf8))])
        #expect(failure == nil)
        let bookmarksText = try String(contentsOf: bookmarks, encoding: .utf8)
        let backupText = try String(contentsOf: backup, encoding: .utf8)
        #expect(bookmarksText == "bookmarks")
        #expect(backupText == "backup")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(names == ["Backup.zigzagbackup", "Bookmarks.html"])
    }

    private func temporaryExportFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-export-write-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

/// A counter History's page callbacks write: Sendable, as those closures are, though a test calls them in turn.
private nonisolated final class ExportCounter: @unchecked Sendable {
    var value = 0
}

private extension BookmarksExport.Node {
    var name: String {
        switch self {
        case .page(let title, _): title
        case .folder(let name, _): name
        }
    }
    var children: [BookmarksExport.Node] {
        if case .folder(_, let children) = self { children } else { [] }
    }
}

private extension Result {
    var failure: Failure? { if case .failure(let error) = self { error } else { nil } }
}
