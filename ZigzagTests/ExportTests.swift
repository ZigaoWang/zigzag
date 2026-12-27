import AppKit
import Foundation
import Testing
import os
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

    /// A space named like a browser's own folder comes back as a folder with its pages.
    @Test func aSpaceNamedReadingListReadsBackAsItsFolder() {
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID)]
        backup.spaces = ["Reading List", "Favorites"].map { sampleSpace(name: $0) }
        let read = BookmarksHTML.bookmarks(in: BookmarksExport.html(BookmarksExport.tree(backup)))
        #expect(read.compactMap(\.folders.first) == Array(repeating: "Reading List", count: 5) + Array(repeating: "Favorites", count: 5))
        #expect(read.allSatisfy { !$0.onBar })
    }

    /// Only web pages go in the file: Zigzag's own pages and a kept new tab, pinned, a favorite or open, are left out,
    /// and a Favorites or Open Tabs folder with nothing else in it isn't written.
    @Test func theBookmarksFileLeavesOutWhatIsntAWebPage() {
        func own(_ address: String, _ title: String) -> Bookmark { Bookmark(url: URL(string: address)!, title: title) }
        var space = SpaceInfo(name: "Work", color: .sky)
        let filed = own("zigzag://history", "History")
        space.bookmarks = [page("top", "Top"), own("zigzag://settings", "Settings"), own(Bookmark.emptyTab.absoluteString, "New Tab"), filed,
                           own("http://example.com/plain", "Plain")]
        space.folders = [BookmarkFolder(name: "Zigzag pages", bookmarkIDs: [filed.id])]
        var other = SpaceInfo(name: "Home", color: .rose)
        other.bookmarks = [page("home", "Home Page")]
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID)]
        backup.spaces = [space, other]
        backup.favorites = [own("about:blank", "New Tab"), own("zigzag://settings", "Settings")]
        backup.openTabs = [
            ZigzagBackup.SpaceTabs(spaceID: space.id, rows: [[ZigzagBackup.Page(url: URL(string: "zigzag://history")!, title: "History")]]),
            ZigzagBackup.SpaceTabs(spaceID: other.id, rows: [[ZigzagBackup.Page(url: URL(string: "about:blank")!, title: "Blank"),
                                                               ZigzagBackup.Page(url: URL(string: "https://example.com/open")!, title: "Open")]]),
        ]
        let html = BookmarksExport.html(BookmarksExport.tree(backup))
        let read = BookmarksHTML.bookmarks(in: html).map { ($0.folders + [$0.title]).joined(separator: " / ") }
        #expect(read == ["Work / Top", "Work / Plain", "Home / Home Page", "Home / Open Tabs / Open"])
        #expect(!html.contains("zigzag:") && !html.contains("about:"))
        #expect(!html.contains(BookmarksExport.favoritesName))
        // A folder keeps its place though nothing in it is written.
        #expect(html.contains("Zigzag pages"))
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

    /// The bookmarks file made from a flat outline, without recursion, is what the nested walk made, byte for byte, on
    /// random libraries with deep chains, loops, doubled ids, profiles, favorites and open tabs (#941).
    @Test func theOutlineWritesWhatTheNestedWalkWrote() {
        var seed: UInt64 = 941
        func roll(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        for _ in 0..<300 {
            var directory = ProfileDirectory()
            var backup = ZigzagBackup()
            let others = (0..<roll(3)).map { _ in directory.add(name: "P") }
            backup.profiles = roll(4) == 0 ? [] : directory.all
            let profiles = [Profile.defaultID, UUID()] + others.map(\.id)
            for s in 0..<roll(4) {
                var pages = (0..<roll(20)).map { page("\(s)/\($0)", roll(5) == 0 ? "" : "<\($0)> & \"t\"") }
                for _ in 0..<roll(2) where !pages.isEmpty { pages.append(pages[roll(pages.count)]) }
                let count = roll(4) == 0 ? 30 + roll(90) : roll(12)
                var folders = (0..<count).map { n in
                    BookmarkFolder(name: "F\(n) & <x>", bookmarkIDs: (0..<roll(4)).map { _ in pages.isEmpty || roll(6) == 0 ? UUID() : pages[roll(pages.count)].id })
                }
                for _ in 0..<roll(3) where folders.count > 1 { folders[roll(folders.count)].id = folders[roll(folders.count)].id }
                for f in folders.indices {
                    switch roll(10) {
                    case 0: folders[f].parentID = nil
                    case 1: folders[f].parentID = UUID()
                    case 2, 3: folders[f].parentID = folders[roll(folders.count)].id
                    default: folders[f].parentID = f > 0 ? folders[f - 1].id : nil
                    }
                }
                var space = SpaceInfo(name: "S\(s)", color: .sky)
                space.bookmarks = pages
                space.folders = folders
                if pages.count > 1, roll(3) == 0 { space.pinnedSplits = [PinnedSplit(left: pages[0].id, right: pages[1].id)] }
                backup.spaces.append(space)
                backup.spaceProfiles[space.id.uuidString] = profiles[roll(profiles.count)]
                if roll(3) == 0 {
                    let rows = (0..<roll(3)).map { _ in [ZigzagBackup.Page(url: URL(string: "https://example.org/\(roll(9))")!, title: "T", customTitle: roll(2) == 0 ? "C" : nil)] }
                    backup.openTabs = (backup.openTabs ?? []) + [ZigzagBackup.SpaceTabs(spaceID: space.id, rows: rows)]
                }
            }
            backup.favorites = (0..<roll(4)).map { page("fav\($0)", "Fav") }
            for favorite in backup.favorites { backup.favoriteProfiles[favorite.id.uuidString] = profiles[roll(profiles.count)] }
            let old = Self.recursiveTree(backup)
            #expect(BookmarksExport.tree(backup) == old)
            #expect(BookmarksExport.html(BookmarksExport.outline(backup)) == Self.recursiveHTML(old))
            #expect(BookmarksExport.html(old) == Self.recursiveHTML(old))
            for space in backup.spaces { #expect(BookmarksExport.pinned(space) == Self.recursivePinned(space)) }
        }
    }

    /// Pinned folders twenty thousand deep make a bookmarks file at once, every folder in it.
    @Test func aChainTwentyThousandDeepExportsQuickly() {
        let depth = 20_000
        let deep = page("deep", "Deep")
        var chain = (0..<depth).map { BookmarkFolder(name: "\($0)") }
        for f in 1..<depth { chain[f].parentID = chain[f - 1].id }
        chain[depth - 1].bookmarkIDs = [deep.id]
        var space = SpaceInfo(name: "Deep", color: .sky)
        space.bookmarks = [deep]
        space.folders = chain
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID)]
        backup.spaces = [space]
        let started = Date()
        let outline = BookmarksExport.outline(backup)
        let html = BookmarksExport.html(outline)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(outline.count == depth + 2)
        #expect(outline.last?.depth == depth + 1)
        #expect(html.components(separatedBy: "<DT><H3>").count == depth + 2)
        #expect(html.count < 100_000_000)
    }

    /// `BookmarksExport`'s tree, pinned levels and file as they were before they went through a flat outline (#941),
    /// word for word but for the names.
    private static func recursiveTree(_ backup: ZigzagBackup) -> [BookmarksExport.Node] {
        let open = Dictionary((backup.openTabs ?? []).map { ($0.spaceID, $0.rows.flatMap { $0 }) }, uniquingKeysWith: { a, _ in a })
        func profile(ofSpace id: UUID) -> UUID { backup.spaceProfiles[id.uuidString] ?? Profile.defaultID }
        func profile(ofFavorite id: UUID) -> UUID { backup.favoriteProfiles[id.uuidString] ?? Profile.defaultID }
        let profiles = backup.profiles.isEmpty ? [ProfileInfo(id: Profile.defaultID)] : backup.profiles
        let known = Set(profiles.map(\.id))
        func contents(of id: UUID) -> [BookmarksExport.Node] {
            var nodes: [BookmarksExport.Node] = []
            let favorites = backup.favorites.filter { mark in
                let owner = profile(ofFavorite: mark.id)
                return owner == id || (id == Profile.defaultID && !known.contains(owner))
            }
            if !favorites.isEmpty {
                nodes.append(.folder(name: BookmarksExport.favoritesName, children: favorites.map { .page(title: $0.title, url: $0.url) }))
            }
            for space in backup.spaces {
                let owner = profile(ofSpace: space.id)
                guard owner == id || (id == Profile.defaultID && !known.contains(owner)) else { continue }
                var children = recursivePinned(space)
                if let tabs = open[space.id], !tabs.isEmpty {
                    children.append(.folder(name: String(localized: "Open Tabs", comment: "Folder in an exported bookmarks file holding a space's open tabs, not pinned ones."),
                                            children: tabs.map { .page(title: $0.customTitle ?? $0.title, url: $0.url) }))
                }
                nodes.append(.folder(name: space.name, children: children))
            }
            return nodes
        }
        guard profiles.count > 1 else { return contents(of: Profile.defaultID) }
        return profiles.map { .folder(name: $0.displayName, children: contents(of: $0.id)) }
    }

    /// A space's pinned pages and folders as the sidebar shows them: each level in the order its first page comes, an
    /// empty folder at the top of where it sits.
    private static func recursivePinned(_ space: SpaceInfo) -> [BookmarksExport.Node] {
        let tidy = Library.tidied(space.bookmarks, space.folders ?? [], space.pinnedSplits ?? [])
        let pages = tidy.bookmarks, folders = tidy.folders
        let position = Dictionary(pages.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var folderOf: [UUID: UUID] = [:]
        for folder in folders { for id in folder.bookmarkIDs { folderOf[id] = folder.id } }
        var firstAt: [UUID: Int] = [:]
        func first(_ id: UUID) -> Int {
            if let known = firstAt[id] { return known }
            firstAt[id] = -1
            let own = folders.first { $0.id == id }?.bookmarkIDs.compactMap { position[$0] } ?? []
            let inner = folders.children(of: id).map { first($0.id) }.filter { $0 >= 0 }
            let at = (own + inner).min() ?? -1
            firstAt[id] = at
            return at
        }
        var emitted: Set<UUID> = []
        func level(_ parent: UUID?) -> [BookmarksExport.Node] {
            var units: [(at: Int, order: Int, node: () -> BookmarksExport.Node?)] = []
            for (i, page) in pages.enumerated() where folderOf[page.id] == parent {
                units.append((i, i, { .page(title: page.title, url: page.url) }))
            }
            for (i, folder) in folders.enumerated() where folder.parentID == parent {
                units.append((first(folder.id), pages.count + i, {
                    guard emitted.insert(folder.id).inserted else { return nil }
                    return .folder(name: folder.name, children: level(folder.id))
                }))
            }
            return units.sorted { ($0.at, $0.order) < ($1.at, $1.order) }.compactMap { $0.node() }
        }
        return level(nil)
    }

    private static func recursiveHTML(_ nodes: [BookmarksExport.Node]) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <!-- This is an automatically generated file.
             It will be read and overwritten.
             DO NOT EDIT! -->
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """
        func write(_ nodes: [BookmarksExport.Node], depth: Int) {
            let indent = String(repeating: "    ", count: depth)
            for node in nodes {
                switch node {
                case .page(let title, let url):
                    out += "\(indent)<DT><A HREF=\"\(BookmarksExport.escape(url.absoluteString, quotes: true))\">\(BookmarksExport.escape(title.isEmpty ? url.absoluteString : title))</A>\n"
                case .folder(let name, let children):
                    out += "\(indent)<DT><H3>\(BookmarksExport.escape(name))</H3>\n\(indent)<DL><p>\n"
                    write(children, depth: depth + 1)
                    out += "\(indent)</DL><p>\n"
                }
            }
        }
        write(nodes, depth: 1)
        return out + "</DL><p>\n"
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

    /// Settings, History, new tabs, a file and an extension's page come back pinned and as favorites, in the split and
    /// folder they were in, and a sound backup says nothing was skipped.
    @Test func everyPinAndFavoriteComesBack() throws {
        func own(_ address: String, _ title: String) -> Bookmark { Bookmark(url: URL(string: address)!, title: title) }
        let settings = own("zigzag://settings", "Settings"), file = own("file:///tmp/notes.pdf", "Notes")
        let first = own("about:blank", "New Tab"), second = own("about:blank", "New Tab"), beside = page("beside", "Beside")
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = [settings, first, second, beside, file, own("webkit-extension://abc/page.html", "Extension")]
        space.folders = [BookmarkFolder(name: "Files", bookmarkIDs: [file.id])]
        space.pinnedSplits = [PinnedSplit(left: second.id, right: beside.id)]
        var backup = ZigzagBackup()
        backup.spaces = [space]
        backup.favorites = [own("zigzag://history", "History"), own("about:blank", "New Tab"), own("about:blank", "New Tab")]
        let read = try ZigzagBackup.decodeReporting(try backup.encoded()).get()
        #expect(read.skippedEntries == 0)
        let merge = read.backup.merged(into: contents([]))
        let restored = try #require(merge.contents.spaces.first)
        #expect(restored.bookmarks.map(\.url) == space.bookmarks.map(\.url))
        #expect(restored.folders?.first?.bookmarkIDs == [file.id])
        #expect(restored.pinnedSplits?.first?.ids == [second.id, beside.id])
        #expect(merge.contents.favorites.map(\.url) == backup.favorites.map(\.url))
        // Again: nothing twice.
        let again = read.backup.merged(into: merge.contents)
        #expect(again.pinned == 0 && again.favorites == 0)
    }

    /// Of several new tabs, the ones gone since the backup come back, in the folder or split they were in, and the ones
    /// still here aren't doubled. On another Mac, where none has the backup's ID, they're told apart by how many.
    @Test func theNewTabsThatAreGoneComeBack() {
        func newTab(_ icon: String? = nil) -> Bookmark { Bookmark(url: Bookmark.emptyTab, title: "New Tab", icon: icon) }
        let inside = newTab(), loose = newTab(), paired = newTab(), beside = page("beside", "Beside")
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = [inside, loose, paired, beside]
        space.folders = [BookmarkFolder(name: "Drafts", bookmarkIDs: [inside.id])]
        space.pinnedSplits = [PinnedSplit(left: paired.id, right: beside.id)]
        var backup = ZigzagBackup()
        backup.spaces = [space]
        backup.favorites = [newTab("star"), newTab("leaf")]

        // Drafts, the split and the first favorite were deleted; the loose new tab and the second favorite are here.
        var here = space
        here.bookmarks = [loose]
        here.folders = nil
        here.pinnedSplits = nil
        var library = contents([here])
        library.favorites = [backup.favorites[1]]
        let merge = backup.merged(into: library)
        let restored = merge.contents.spaces[0]
        #expect(restored.bookmarks.map(\.id) == [loose.id, inside.id, paired.id, beside.id])
        #expect(restored.folders?.map(\.bookmarkIDs) == [[inside.id]])
        #expect(restored.pinnedSplits?.map(\.ids) == [[paired.id, beside.id]])
        #expect(Set(merge.contents.favorites.map(\.id)) == Set(backup.favorites.map(\.id)))
        #expect(merge.contents.favorites.count == 2)

        // Three other new tabs here: the backup's are taken as those.
        here.bookmarks = [newTab(), newTab(), newTab(), beside]
        library.spaces = [here]
        #expect(backup.merged(into: library).pinned == 0)
        here.bookmarks.removeFirst()
        library.spaces = [here]
        #expect(backup.merged(into: library).pinned == 1)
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

    /// A picture encoded as `type` (a UTI), `width` by `height`, one solid color.
    private static func picture(_ type: String, width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// Backup pictures are read by the sandboxed picture helper: one it won't read (a HEIC or ICNS, a broken JPEG) is
    /// left out and counted, and the rest come back as they were (#823).
    @Test func aPictureTheHelperCantReadIsSkippedAndCounted() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-backup-pictures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }

        let names = ["good", "heic", "broken"].map { _ in "\(UUID().uuidString)-1234abcd.jpg" }
        var backup = ZigzagBackup()
        backup.spaces = zip(["Good", "HEIC", "Broken"], names).map { name, picture in
            var space = SpaceInfo(name: "\(name) \(UUID().uuidString)", color: .sky)
            space.backgroundImage = picture
            return space
        }
        backup.backgrounds = [names[0]: try Self.picture("public.jpeg", width: 400, height: 200),
                              names[1]: try Self.picture("public.heic", width: 400, height: 200),
                              names[2]: Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 0x41, count: 500)]
        let goodIcon = UUID().uuidString + ".png", icnsIcon = UUID().uuidString + ".png"
        backup.pageIcons = [goodIcon: try Self.picture("public.png", width: 128, height: 128),
                            icnsIcon: try Self.picture("com.apple.icns", width: 128, height: 128)]
        var good = page("good-icon", "Good Icon"), icns = page("icns-icon", "ICNS Icon")
        good.icon = PageImageIcon.prefix + goodIcon
        icns.icon = PageImageIcon.prefix + icnsIcon
        backup.favorites = [good, icns]
        let file = folder.appendingPathComponent("Pictures.zigzagbackup")
        try backup.encoded().write(to: file)

        let summary = await ZigzagBackup.restore(file, settings: false)
        #expect(summary.notes.contains(String(localized: "Some entries in the backup couldn’t be read, so they were skipped.",
                                              comment: "Note in the Import window after restoring a Zigzag backup that had unreadable entries.")))
        let spaces = Library.shared.contents.spaces
        let restored = try #require(spaces.first { $0.name == backup.spaces[0].name }?.backgroundImage)
        defer { SpaceBackground.remove(restored) }
        let image = try #require(SpaceBackground.load(restored))
        #expect(image.width == 400 && image.height == 200)
        #expect(spaces.first { $0.name == backup.spaces[1].name }?.backgroundImage == nil)
        #expect(spaces.first { $0.name == backup.spaces[2].name }?.backgroundImage == nil)
        let favorites = Library.shared.contents.favorites
        let icon = try #require(favorites.first { $0.title == "Good Icon" }?.icon)
        #expect(PageImageIcon.image(icon, points: 16) != nil)
        #expect(favorites.first { $0.title == "ICNS Icon" }?.icon == nil)
    }

    /// Pictures past the count or size limits are left out as the backup is read, each counted (#823).
    @Test func picturesPastTheLimitsAreLeftOutAndCounted() throws {
        var backup = ZigzagBackup()
        for index in 0...ZigzagBackup.maxPageIcons { backup.pageIcons[String(format: "%05d.png", index)] = Data([1]) }
        backup.pageIcons["big.png"] = Data(count: PageImageIcon.maxBytes + 1)
        backup.backgrounds = ["fine.jpg": Data([1]), "big.jpg": Data(count: PictureLimits.large.maxInputBytes + 1)]
        let read = try ZigzagBackup.decodeReporting(try backup.encoded()).get()
        #expect(read.backup.pageIcons.count == ZigzagBackup.maxPageIcons)
        #expect(read.backup.pageIcons["big.png"] == nil)
        #expect(read.backup.backgrounds.keys.sorted() == ["fine.jpg"])
        #expect(read.skippedEntries == 3)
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

        // Each of these has a row in Settings, and was once left out.
        for key in ["TabSleepAfter", "SmoothWheelScrolling", "PinchShowsAllTabs", "ShowsPaneStrips", "MiniAutohideChrome", "MiniPlayerDocked"] {
            #expect(ZigzagBackup.settingOwner(key).carried, "\(key)")
        }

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

    /// A live folder still here keeps the pages its feed gave it last, not the ones it had in the backup; one that isn't
    /// here comes back with its own.
    @Test func aLiveFolderStillHereKeepsItsFeedsPages() throws {
        func live(_ entries: [Bookmark], id: UUID = UUID(), _ address: String = "https://example.com/feed") -> BookmarkFolder {
            var folder = BookmarkFolder(id: id, name: "News", bookmarkIDs: entries.map(\.id))
            folder.live = LiveFolder(source: .feed(URL(string: address)!), items: entries.map { LiveItem(key: $0.title, url: $0.url, title: $0.title, bookmarkID: $0.id) })
            return folder
        }
        let old = [page("old1", "Old 1"), page("shared", "Shared")], new = [page("new", "New"), page("shared", "Shared")]
        let kept = page("shared", "Shared, pinned by hand")
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = old + [kept]
        let folder = live(old)
        space.folders = [folder]
        var backup = ZigzagBackup()
        backup.spaces = [space]

        var here = space
        here.bookmarks = new
        // The same folder, and one made again for the same feed.
        for id in [folder.id, UUID()] {
            here.folders = [live(new, id: id)]
            let merge = backup.merged(into: contents([here]))
            let result = merge.contents.spaces[0]
            #expect(result.folders == here.folders)
            // Only the page pinned by hand comes, though the feed has it too.
            #expect(result.bookmarks.map(\.title) == ["New", "Shared", kept.title])
            #expect(backup.merged(into: merge.contents).pinned == 0)
        }

        // Another feed's folder of the same name, or a new Mac: it comes back as it was.
        here.folders = [live(new, "https://example.net/feed")]
        for existing in [[here], []] {
            let result = try #require(backup.merged(into: contents(existing)).contents.spaces.first)
            #expect(result.folders?.last == folder)
            #expect(result.bookmarks.map(\.id).suffix(3) == space.bookmarks.map(\.id).suffix(3))
        }
    }

    /// A folder of yours named like a live one here is a folder of its own: its pages never go into the live one.
    @Test func aFolderNamedLikeALiveOneComesBackApart() throws {
        let inside = page("inside", "Inside"), entry = page("entry", "Entry")
        var space = SpaceInfo(name: "Work", color: .sky)
        space.bookmarks = [inside]
        space.folders = [BookmarkFolder(name: "News", bookmarkIDs: [inside.id])]
        var backup = ZigzagBackup()
        backup.spaces = [space]
        var here = space
        here.bookmarks = [entry]
        var live = BookmarkFolder(name: "News", bookmarkIDs: [entry.id])
        live.live = LiveFolder(source: .feed(URL(string: "https://example.com/feed")!),
                               items: [LiveItem(key: "entry", url: entry.url, title: entry.title, bookmarkID: entry.id)])
        here.folders = [live]
        let result = backup.merged(into: contents([here])).contents.spaces[0]
        #expect(result.folders?.map(\.bookmarkIDs) == [[entry.id], [inside.id]])
        #expect(result.folders?.first == live)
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

    @Test func aProfilesIconComesBackFromABackup() throws {
        var source = ProfileDirectory()
        let work = source.add(name: "Work", color: .rose, icon: "briefcase.fill")
        let play = source.add(name: "Play", color: .sky)
        var backup = ZigzagBackup()
        backup.profiles = source.all
        var object = try #require(try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
        // One that isn't text, from a damaged file, is read as none.
        var profiles = try #require(object["profiles"] as? [[String: Any]])
        profiles[2]["icon"] = 42
        object["profiles"] = profiles
        let read = try ZigzagBackup.decode(JSONSerialization.data(withJSONObject: object)).get()
        #expect(read.profiles.map(\.icon) == [nil, "briefcase.fill", nil])
        let merge = read.merged(into: contents([SpaceInfo(name: "Home", color: .rose)]))
        #expect(merge.contents.directory.profile(work.id)?.icon == "briefcase.fill")
        #expect(merge.contents.directory.profile(play.id).map { $0.icon == nil } == true)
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

    /// A backup's settings show in windows already open, and one that's the same as here does nothing.
    @Test func restoredSettingsTakeEffectAtOnce() async throws {
        let folder = try temporaryExportFolder()
        let (controller, done) = BookmarkStoreTests.window()
        let keys = ["sidebarOnRight", "borderlessPage", "CookiesKeptSites", "SUAutomaticallyUpdate"]
        let saved = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        defer {
            for (key, value) in saved { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
            NotificationCenter.default.post(name: BrowserRootView.sidebarSideChanged, object: nil)
            done()
            try? FileManager.default.removeItem(at: folder)
        }
        UserDefaults.standard.set(true, forKey: "borderlessPage")
        let borderless = ExportCounter()
        let observer = NotificationCenter.default.addObserver(forName: BrowserRootView.borderlessChanged, object: nil, queue: nil) { _ in borderless.value += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        // What a backup carries and sync doesn't is told too.
        var told: Set<String> = []
        let tokens = [KeptCookies.changed.observe { told.insert("kept cookies") }, Updater.changed.observe { told.insert("updates") }]
        defer { tokens.forEach { $0.cancel() } }
        let onRight = controller.root.sidebarOnRight
        var backup = ZigzagBackup()
        backup.settings = ZigzagBackup.Settings(values: ["sidebarOnRight": .bool(!onRight), "borderlessPage": .bool(true),
                                                         "CookiesKeptSites": .array([.string("kept-\(UUID().uuidString.lowercased()).example")]),
                                                         "SUAutomaticallyUpdate": .bool(!Updater.installsAutomatically)])
        let file = folder.appendingPathComponent("Settings.zigzagbackup")
        try backup.encoded().write(to: file)
        _ = await ZigzagBackup.restore(file, settings: true)
        #expect(controller.root.sidebarOnRight == !onRight)
        #expect(borderless.value == 0)
        #expect(told == ["kept cookies", "updates"])
    }

    // MARK: Bookmarks

    /// Docs with two addresses that differ only after the #, the first without a name, and an empty folder; News on the
    /// bar, and Later in Other Bookmarks.
    private func bookmarks() -> BookmarkTree {
        var tree = BookmarkTree()
        let docs = BookmarkItem.folder("Docs")
        tree.add(docs, to: tree.bar)
        var inbox = BookmarkStoreTests.page("app#inbox", "")
        inbox.added = Date(timeIntervalSince1970: 1_600_000_000)
        tree.add(inbox, to: docs.id)
        tree.add(BookmarkStoreTests.page("app#sent", "Sent"), to: docs.id)
        tree.add(.folder("Empty"), to: docs.id)
        tree.add(BookmarkStoreTests.page("news", "News"), to: tree.bar)
        tree.add(BookmarkStoreTests.page("later", "Later"), to: tree.other)
        return tree
    }

    /// Everything in a profile's bookmarks but the two folders' own IDs: names, addresses, dates and places, in order.
    private func listed(_ tree: BookmarkTree) -> [String] {
        func lines(_ folder: UUID, _ depth: Int) -> [String] {
            tree.children(of: folder).flatMap { item in
                ["\(depth) \(item.title) \(item.url?.absoluteString ?? "folder") \(Int(item.added.timeIntervalSince1970))"] + lines(item.id, depth + 1)
            }
        }
        return lines(tree.bar, 0) + ["Other"] + lines(tree.other, 0)
    }

    /// A profile of its own, and a backup file with the bookmarks above in it, and what `add` puts there.
    private func bookmarksBackup(_ add: (inout ZigzagBackup, UUID) -> Void = { _, _ in }) async throws -> (file: URL, profile: UUID, tree: BookmarkTree, done: () -> Void) {
        await BookmarkStoreTests.loaded()
        let folder = try temporaryExportFolder(), library = Library.shared, store = BookmarkStore.shared
        let before = store.snapshot
        let work = library.addProfile(name: "Bookmarks from a backup")
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID), work]
        let tree = bookmarks()
        backup.bookmarks = [BookmarkStore.Stored.Profile(profile: work.id, tree: tree)]
        add(&backup, work.id)
        let file = folder.appendingPathComponent("Bookmarks.zigzagbackup")
        try backup.encoded().write(to: file)
        return (file, work.id, tree, {
            try? FileManager.default.removeItem(at: folder)
            store.restore(before)
            library.removeProfile(work.id)
            library.finishedRemovingProfile(work.id)
        })
    }

    @Test func aBackupCarriesEachProfilesBookmarks() async throws {
        await BookmarkStoreTests.loaded()
        let library = Library.shared, store = BookmarkStore.shared
        let before = store.snapshot
        let work = library.addProfile(name: "Bookmarks in a backup"), none = library.addProfile(name: "No bookmarks")
        defer {
            store.restore(before)
            for profile in [work, none] { library.removeProfile(profile.id); library.finishedRemovingProfile(profile.id) }
        }
        let tree = bookmarks()
        store.set(tree, for: work.id)
        let made = try await DataExport.files(DataExport.Choice(bookmarks: false, backup: true), managers: [])
        let data = try #require(made.backup)
        let carried = try ZigzagBackup.decode(data).get().bookmarks
        #expect(carried?.first { $0.profile == work.id }?.tree == tree)
        #expect(carried?.contains { $0.profile == none.id } == false)
    }

    /// One bookmark that can't be read is skipped and counted, and the rest of the folders still come.
    @Test func aDamagedBookmarkIsLeftOutOfABackup() throws {
        var backup = ZigzagBackup()
        backup.bookmarks = [BookmarkStore.Stored.Profile(profile: Profile.defaultID, tree: bookmarks())]
        #expect(try ZigzagBackup.decodeReporting(try backup.encoded()).get().skippedEntries == 0)
        var object = try #require(try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
        var profiles = try #require(object["bookmarks"] as? [[String: Any]])
        var tree = try #require(profiles[0]["tree"] as? [String: Any])
        var items = try #require(tree["items"] as? [[String: Any]])
        let news = try #require(items.firstIndex { $0["title"] as? String == "News" }), sent = try #require(items.firstIndex { $0["title"] as? String == "Sent" })
        items[news]["url"] = 42
        items[sent]["url"] = "javascript:alert(1)"
        tree["items"] = items
        profiles[0]["tree"] = tree
        object["bookmarks"] = profiles
        let read = try ZigzagBackup.decodeReporting(try JSONSerialization.data(withJSONObject: object)).get()
        let kept = try #require(read.backup.bookmarks?.first?.tree)
        #expect(kept.allPages.map(\.title) == ["", "Later"])
        #expect(kept.folders.map(\.item.title) == ["", "Docs", "Empty", ""])
        #expect(read.skippedEntries == 2)
    }

    /// A backup's bookmarks are what a bookmark here can be: a web page, or a file an extension bookmarked.
    @Test func aBackupsBookmarksAreWebPagesAndFiles() throws {
        var tree = bookmarks()
        for address in ["zigzag://settings", "data:text/html,hi", "about:blank", "file:///tmp/notes.pdf"] {
            tree.add(BookmarkItem(title: address, url: try #require(URL(string: address))), to: tree.other)
        }
        var backup = ZigzagBackup()
        backup.bookmarks = [BookmarkStore.Stored.Profile(profile: Profile.defaultID, tree: tree)]
        let read = try ZigzagBackup.decodeReporting(try backup.encoded()).get()
        #expect(read.backup.bookmarks?.first?.tree.allPages.compactMap { $0.url?.scheme } == ["https", "https", "https", "https", "file"])
        #expect(read.skippedEntries == 3)
    }

    @Test func restoringBringsBookmarksBackOnce() async throws {
        let (file, profile, tree, done) = try await bookmarksBackup()
        defer { done() }
        let store = BookmarkStore.shared
        #expect(await ZigzagBackup.restore(file, settings: false).bookmarks == 4)
        #expect(listed(store.tree(profile)) == listed(tree))
        let first = store.tree(profile)
        #expect(await ZigzagBackup.restore(file, settings: false).bookmarks == 0)
        #expect(store.tree(profile) == first)
        // Since: News deleted, Docs renamed, Later moved to the bar. Only News is missing.
        func id(_ title: String) throws -> UUID { try #require(first.items.values.first { $0.title == title }?.id) }
        var changed = first
        changed.remove([try id("News")])
        changed.rename(try id("Docs"), to: "Papers")
        changed.move([try id("Later")], to: changed.bar, at: 0)
        store.set(changed, for: profile)
        #expect(await ZigzagBackup.restore(file, settings: false).bookmarks == 1)
        #expect(BookmarkImportTests.titles(store.tree(profile), in: first.bar) == ["Later", "Papers", "News"])
        #expect(store.tree(profile).count == first.count)
    }

    @Test func restoredBookmarksAreTakenBackByUndoIt() async throws {
        let (file, profile, _, done) = try await bookmarksBackup()
        defer { done() }
        let store = BookmarkStore.shared
        var mine = store.tree(profile)
        mine.add(BookmarkStoreTests.page("mine", "Mine"), to: mine.bar)
        store.set(mine, for: profile)
        let undo = ImportUndo()
        #expect(await ZigzagBackup.restore(file, settings: false, undo: undo).bookmarks == 4)
        let report = await undo.undo()
        #expect(report.takenBack.contains { $0.contains("4") })
        #expect(store.tree(profile) == mine)
    }

    /// Bookmarks that change all through the merge, as a sync's do, never keep the backup's out.
    @Test func bookmarksThatKeepChangingLetTheBackupsIn() async throws {
        let (file, profile, _, done) = try await bookmarksBackup()
        defer { done() }
        let store = BookmarkStore.shared, mine = BookmarkStoreTests.page("mine", "Mine")
        store.update(profile) { $0.add(mine, to: $0.other) }
        // One change waits on the main thread at every moment of the restore, so each merge finds the tree changed.
        let changing = Task { () -> Int in
            var changes = 0
            while !Task.isCancelled {
                changes += 1
                store.update(profile) { $0.rename(mine.id, to: "Mine \(changes)") }
                await Task.yield()
            }
            return changes
        }
        let summary = await ZigzagBackup.restore(file, settings: false)
        changing.cancel()
        let changes = await changing.value
        #expect(summary.bookmarks == 4)
        #expect(store.tree(profile)[mine.id]?.title == "Mine \(changes)")
        #expect(store.tree(profile).allPages.count == 5)
    }

    /// Stopped as its bookmarks land: the History after them doesn't come and your settings stay, and Undo It takes the
    /// bookmarks back.
    @Test func aStoppedRestoreLeavesYourSettingsAlone() async throws {
        let key = "sidebarDoubleClickNewTab", saved = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(false, forKey: key)
        defer { if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        let (file, profile, _, done) = try await bookmarksBackup { backup, profile in
            backup.history = [ZigzagBackup.ProfileHistory(profile: profile, visits: [
                ZigzagBackup.Visit(url: URL(string: "https://example.com/visited")!, title: "Visited", count: 1, lastVisit: Date()),
            ])]
            backup.settings = ZigzagBackup.Settings(values: [key: .bool(true)])
        }
        defer { done() }
        let store = BookmarkStore.shared, before = store.tree(profile)
        let undo = ImportUndo()
        var restoring: Task<ImportCoordinator.Summary, Never>?
        let token = store.changed.observe { if $0 == profile { restoring?.cancel() } }
        restoring = Task { await ZigzagBackup.restore(file, settings: true, undo: undo) }
        let summary = await restoring?.value
        token.cancel()
        #expect(summary?.bookmarks == 4)
        #expect(summary?.history == 0)
        #expect(Profiles.shared.profile(profile).history.recent(limit: 1).isEmpty)
        #expect(UserDefaults.standard.bool(forKey: key) == false)
        let report = await undo.undo()
        #expect(report.stayed.isEmpty)
        #expect(store.tree(profile) == before)
    }

    /// On a new Mac no ID matches: a folder goes into the one of its name in the same place, and an ID in use for
    /// something else is replaced.
    @Test func aBackupsFolderGoesIntoTheOneOfItsName() throws {
        let tree = bookmarks()
        var here = BookmarkTree()
        let docs = BookmarkItem.folder("Docs")
        here.add(docs, to: here.bar)
        here.add(BookmarkStoreTests.page("app#sent", "Sent here"), to: docs.id)
        let news = try #require(tree.allPages.first { $0.title == "News" })
        here.add(BookmarkItem(id: news.id, title: "Mine", children: []), to: here.other)
        let added = BookmarkExchange.mergeAdded(tree, into: &here)
        #expect(added.pages.count == 3 && added.folders.count == 1)
        #expect(BookmarkImportTests.titles(here, in: here.bar) == ["Docs", "News"])
        #expect(BookmarkImportTests.titles(here, in: docs.id) == ["Sent here", "", "Empty"])
        #expect(BookmarkImportTests.titles(here, in: here.other) == ["Mine", "Later"])
        #expect(here[news.id]?.isFolder == true)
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
    @Test func aBackupOpenedFromFinderAsksBeforeRestoring() async throws {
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
        await view.offerBackup(file)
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

    /// What's waiting on the main thread runs before the files are written, and the window says so when they are.
    @Test func theWindowAnswersWhileAnExportIsWritten() async throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = Self.window()
        defer { controller.window?.close() }
        let file = folder.appendingPathComponent("Backup.zigzagbackup")
        let answered = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.main.async { answered.withLock { $0 = true } }
        await DataExport.write([(file, Data("backup".utf8))], in: controller)
        #expect(answered.withLock { $0 })
        #expect(try String(contentsOf: file, encoding: .utf8) == "backup")
        #expect(Self.toast(in: controller) == "Your data is exported")
    }

    /// The window an export was started from closed before its files were in: the front one says how it went.
    @Test func theFrontWindowSaysHowAnExportWentOnceItsOwnIsClosed() async throws {
        let folder = try temporaryExportFolder()
        let front = Self.window(), closed = Self.window()
        WindowManager.shared.debugTarget = front
        defer {
            WindowManager.shared.debugTarget = nil
            front.window?.close()
            try? FileManager.default.removeItem(at: folder)
        }
        closed.window?.close()
        await DataExport.write([(folder.appendingPathComponent("Gone/Backup.zigzagbackup"), Data("backup".utf8))], in: closed)
        #expect(Self.toast(in: front) == "Couldn’t save the export. Try another folder.")
        await DataExport.write([(folder.appendingPathComponent("Backup.zigzagbackup"), Data("backup".utf8))], in: closed)
        #expect(Self.toast(in: front) == "Your data is exported")
    }

    /// Quitting waits for an export that's still being written.
    @Test func anExportBeingWrittenIsWaitedForWhenQuitting() async throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = (0..<3).map { (url: folder.appendingPathComponent("\($0).zigzagbackup"), data: Data(count: 8 << 20)) }
        async let written = ExportWriter.writeInBackground(files)
        while (try FileManager.default.contentsOfDirectory(atPath: folder.path)).isEmpty { await Task.yield() }
        ExportWriter.finishWriting()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == files.map(\.url.lastPathComponent))
        let failure = await written
        #expect(failure == nil)
    }

    // MARK: Large backups (#830)

    @Test func aBackupTooLargeOrNotAFileIsNotRead() throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Big.zigzagbackup")
        try ZigzagBackup().encoded().write(to: file)
        let size = try #require(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(ZigzagBackup.readReporting(file, maxSize: size - 1).failure == .tooLarge)
        #expect((try? ZigzagBackup.readReporting(file, maxSize: size).get()) != nil)
        #expect(ZigzagBackup.maxFileSize == 2 << 30)
        // A link to something that isn't a file is never read from.
        let device = folder.appendingPathComponent("Zero.zigzagbackup")
        try FileManager.default.createSymbolicLink(at: device, withDestinationURL: URL(fileURLWithPath: "/dev/zero"))
        #expect(ZigzagBackup.readReporting(device).failure == .unreadable)
        #expect(ZigzagBackup.readReporting(folder).failure == .unreadable)
    }

    @Test func aBackupIsReadOffTheMainThread() async throws {
        let folder = try temporaryExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var backup = ZigzagBackup()
        backup.spaces = [sampleSpace()]
        let file = folder.appendingPathComponent("Off.zigzagbackup")
        try backup.encoded().write(to: file)
        let read = await Task.detached(priority: .userInitiated) { readOnThisThread(file) }.value
        #expect(!read.onMain)
        #expect(try read.result.get().backup.spaces == backup.spaces)
        #expect(try await ZigzagBackup.load(file).get().backup.spaces == backup.spaces)
    }

    @Test func restoringHistoryOnlyUpdatesTheLibraryForANewProfile() async throws {
        let folder = try temporaryExportFolder()
        let library = Library.shared
        let work = ProfileInfo(id: UUID(), name: "Restored History", created: Date())
        var changes = 0
        let token = library.changed.observe { changes += 1 }
        defer {
            token.cancel()
            try? FileManager.default.removeItem(at: folder)
            library.removeProfile(work.id)
            library.finishedRemovingProfile(work.id)
        }
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID), work]
        let file = folder.appendingPathComponent("History.zigzagbackup")
        for path in ["first", "second"] {
            let url = try #require(URL(string: "https://example.com/\(path)"))
            let visit = ZigzagBackup.Visit(url: url, title: path, count: 1, lastVisit: Date())
            backup.history = [ZigzagBackup.ProfileHistory(profile: work.id, visits: [visit])]
            try backup.encoded().write(to: file)
            changes = 0
            let summary = await ZigzagBackup.restore(file, settings: false)
            #expect(summary.history == 1)
            #expect(changes == (path == "first" ? 1 : 0))
            try #require(library.directory.profile(work.id) != nil)
            #expect(Profiles.shared.profile(work.id).history.recent(limit: 2).contains { $0.url == url })
        }
    }

    /// Years of History in a backup are written while the window keeps answering, and Undo It still takes them back.
    @Test func aLongHistoryIsRestoredWithoutStoppingTheWindow() async throws {
        let folder = try temporaryExportFolder()
        let library = Library.shared
        let work = library.addProfile(name: "History from a backup")
        defer {
            try? FileManager.default.removeItem(at: folder)
            library.removeProfile(work.id)
            library.finishedRemovingProfile(work.id)
        }
        let history = Profiles.shared.profile(work.id).history
        #expect(history.recent(limit: 1).isEmpty)
        let file = folder.appendingPathComponent("Long.zigzagbackup")
        // Let the window handle pending work while the sample file is made, before timing the restore.
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID), work]
        let visits = await Task.detached(priority: .userInitiated) {
            let now = Date()
            return (0..<30_000).map {
                ZigzagBackup.Visit(url: URL(string: "https://site\($0 % 300).example/page/\($0)")!, title: "Page \($0)", count: 1, lastVisit: now.addingTimeInterval(-Double($0)))
            }
        }.value
        backup.history = [ZigzagBackup.ProfileHistory(profile: work.id, visits: visits)]
        try await Task.detached(priority: .userInitiated) { [backup] in
            try backup.encoded().write(to: file)
        }.value
        let undo = ImportUndo()
        let watch = MainThreadWatch()
        let limit = 0.25
        watch.start(diagnoseAfter: limit)
        let summary = await ZigzagBackup.restore(file, settings: false, undo: undo)
        let longest = await watch.stop()
        #expect(summary.history == 30_000)
        #expect(longest < limit, "the main thread waited \(longest)s\n\(watch.longestWaitStack)")
        #expect(history.recent(limit: 1).first?.title == "Page 0")
        let report = await undo.undo()
        #expect(report.takenBack.contains { $0.contains("history") })
        #expect(history.recent(limit: 1).isEmpty)
    }

    /// The merge made linear gives what the one before did, on backups with every case it handles.
    @Test func theMergeGivesWhatItAlwaysHas() throws {
        var random = SeededGenerator(seed: 830)
        for _ in 0..<200 {
            let (backup, here, icons, backgrounds) = variedRestore(&random)
            let new = backup.merged(into: here, icons: icons, backgrounds: backgrounds)
            let old = backup.legacyMerged(into: here, icons: icons, backgrounds: backgrounds)
            let known = try uuids(in: backup, here)
            #expect(try canonical(new, known: known) == canonical(old, known: known))
        }
    }

    @Test func twentyThousandFoldersMergeQuickly() {
        var space = SpaceInfo(name: "Deep", color: .sky)
        space.bookmarks = (0..<50).map { page("deep\($0)", "Deep \($0)") }
        // 200 chains 100 deep, listed deepest first: the order the old merge took longest on.
        var folders: [BookmarkFolder] = []
        for chain in 0..<200 {
            var parent: UUID? = nil
            for depth in 0..<100 {
                var folder = BookmarkFolder(name: "Folder \(chain).\(depth)", parentID: parent)
                if depth == 99, chain < space.bookmarks.count { folder.bookmarkIDs = [space.bookmarks[chain].id] }
                folders.append(folder)
                parent = folder.id
            }
        }
        space.folders = folders.reversed()
        var backup = ZigzagBackup()
        backup.spaces = [space]
        backup.siteRoutes = (0..<20_000).map { SiteRoutes.Route(site: "site\($0).example", spaceID: space.id) }
        let clock = ContinuousClock()
        var merge: ZigzagBackup.Merge?
        let first = clock.measure { merge = backup.merged(into: contents([])) }
        guard let merge else { return }
        #expect(merge.contents.spaces.first?.folders?.count == 20_000)
        #expect(merge.contents.siteRoutes.count == 20_000)
        // Restored again: every folder is found where it is, nothing is added.
        var again: ZigzagBackup.Merge?
        let second = clock.measure { again = backup.merged(into: merge.contents) }
        #expect(again?.contents.spaces.first?.folders?.count == 20_000)
        #expect(again?.contents.siteRoutes.count == 20_000)
        #expect(first < .seconds(10))
        #expect(second < .seconds(10))
    }

    /// A backup and a library with shared and clashing spaces, folders (loops and missing parents too), pages,
    /// favorites, splits, profiles and site rules.
    private func variedRestore(_ random: inout SeededGenerator) -> (ZigzagBackup, Library.Contents, [String: String], [String: String]) {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let names = ["Work", "work ", "Home", "Play", "Read"]
        let icons = [nil, "star", "image:kept.png", "image:gone.png"]
        func pick<T>(_ items: [T]) -> T { items[Int.random(in: 0..<items.count, using: &random)] }
        func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &random) < percent }
        func address() -> URL { URL(string: "https://example.com/p\(Int.random(in: 0..<12, using: &random))" + (chance(20) ? "#a" : ""))! }
        var pool: [UUID] = (0..<8).map { _ in UUID() }

        func makeSpace(_ id: UUID? = nil) -> SpaceInfo {
            var space = SpaceInfo(id: id ?? UUID(), name: pick(names), color: pick([.sky, .rose, .sage]))
            space.icon = pick(icons)
            space.backgroundImage = chance(30) ? pick(["bg.jpg", "gone.jpg"]) : nil
            space.bookmarks = (0..<Int.random(in: 0..<6, using: &random)).map { _ in
                Bookmark(id: chance(20) ? pick(pool) : UUID(), url: address(), title: "Page", icon: pick(icons))
            }
            var folders: [BookmarkFolder] = []
            for _ in 0..<Int.random(in: 0..<7, using: &random) {
                var folder = BookmarkFolder(id: chance(25) ? pick(pool) : UUID(), name: pick(["A", "B", "C"]))
                folder.bookmarkIDs = space.bookmarks.filter { _ in chance(30) }.map(\.id)
                folder.tucked = chance(20) ? [UUID()] : nil
                folders.append(folder)
            }
            for i in folders.indices where chance(70) {
                folders[i].parentID = chance(85) && !folders.isEmpty ? pick(folders).id : pick(pool)
            }
            space.folders = folders.isEmpty && chance(50) ? nil : folders
            if space.bookmarks.count >= 2, chance(50) {
                space.pinnedSplits = [PinnedSplit(left: space.bookmarks[0].id, right: space.bookmarks[1].id)]
            }
            return space
        }

        var directory = ProfileDirectory()
        let other = directory.add(name: "Personal", color: .rose, created: date)
        let gone = directory.add(name: "Gone", created: date)
        directory.remove(gone.id)
        let fresh = ProfileInfo(id: UUID(), name: "Personal", color: .sage, created: date)
        let profileIDs = [Profile.defaultID, other.id, gone.id, fresh.id]

        var hereSpaces = (0..<Int.random(in: 0..<4, using: &random)).map { _ in makeSpace() }
        for space in hereSpaces where chance(40) { directory.assign(space: space.id, to: other.id) }
        var backup = ZigzagBackup()
        backup.profiles = [ProfileInfo(id: Profile.defaultID), other, ProfileInfo(id: gone.id, name: "Gone", created: date), fresh]
        backup.spaces = (0..<Int.random(in: 1..<5, using: &random)).map { _ in
            makeSpace(chance(25) && !hereSpaces.isEmpty ? pick(hereSpaces).id : nil)
        }
        if chance(20), let first = backup.spaces.first { backup.spaces.append(makeSpace(first.id)) }
        if chance(30) { hereSpaces.append(SpaceInfo(name: pick(names), color: .sky)) }
        for space in backup.spaces where chance(50) { backup.spaceProfiles[space.id.uuidString] = pick(profileIDs) }
        pool += backup.spaces.flatMap { $0.bookmarks.map(\.id) }

        var hereFavorites: [Bookmark] = []
        for _ in 0..<Int.random(in: 0..<4, using: &random) {
            let favorite = Bookmark(id: chance(30) ? pick(pool) : UUID(), url: address(), title: "Here")
            hereFavorites.append(favorite)
            if chance(40) { directory.assign(favorite: favorite.id, to: other.id) }
        }
        backup.favorites = (0..<Int.random(in: 0..<6, using: &random)).map { _ in
            Bookmark(id: chance(30) ? pick(pool) : UUID(), url: address(), title: "Favorite", icon: pick(icons))
        }
        for favorite in backup.favorites where chance(50) { backup.favoriteProfiles[favorite.id.uuidString] = pick(profileIDs) }
        if backup.favorites.count >= 2 {
            backup.favoriteSplits = [PinnedSplit(left: backup.favorites[0].id, right: backup.favorites[1].id)]
        }

        let spaceIDs = backup.spaces.map(\.id) + [UUID()]
        let hereRoutes = (0..<Int.random(in: 0..<4, using: &random)).map { _ in
            SiteRoutes.Route(match: pick([.host, .domain, .path]), site: "site\(Int.random(in: 0..<5, using: &random)).example",
                             spaceID: hereSpaces.first?.id ?? UUID())
        }
        backup.siteRoutes = (0..<Int.random(in: 0..<6, using: &random)).map { _ in
            SiteRoutes.Route(id: chance(20) && !hereRoutes.isEmpty ? pick(hereRoutes).id : UUID(), match: pick([.host, .domain, .path]),
                             site: "site\(Int.random(in: 0..<5, using: &random)).example", spaceID: pick(spaceIDs))
        }
        let here = Library.Contents(spaces: hereSpaces, favorites: hereFavorites, favoriteSplits: [], siteRoutes: hereRoutes, directory: directory)
        return (backup, here, ["image:kept.png": "image:kept-2.png"], ["bg.jpg": "bg-2.jpg"])
    }

    /// Every ID the inputs name, so the ones a merge makes up can be told apart.
    private func uuids(in backup: ZigzagBackup, _ here: Library.Contents) throws -> Set<String> {
        let text = String(decoding: try backup.encoded(), as: UTF8.self)
            + String(decoding: try JSONEncoder().encode(MergeOutput(here)), as: UTF8.self)
        let pattern = try NSRegularExpression(pattern: "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}")
        return Set(pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } })
    }

    /// The merge as sorted JSON, with IDs it made up named by where they first appear.
    private func canonical(_ merge: ZigzagBackup.Merge, known: Set<String>) throws -> String {
        var names: [String: String] = [:]
        func note(_ id: UUID) {
            if !known.contains(id.uuidString), names[id.uuidString] == nil { names[id.uuidString] = "new-\(names.count)" }
        }
        for space in merge.contents.spaces {
            note(space.id)
            space.bookmarks.forEach { note($0.id) }
            (space.folders ?? []).forEach { note($0.id) }
        }
        merge.contents.favorites.forEach { note($0.id) }
        var output = MergeOutput(merge.contents)
        output.spaceIDs = merge.spaceIDs.map { [$0.key.uuidString, $0.value.uuidString] }.sorted { $0[0] < $1[0] }
        output.profileIDs = merge.profileIDs.map { [$0.key.uuidString, $0.value.uuidString] }.sorted { $0[0] < $1[0] }
        output.counts = [merge.pinned, merge.favorites, merge.spaces]
        var text = String(decoding: try JSONEncoder().encode(output), as: UTF8.self)
        for (id, name) in names { text = text.replacingOccurrences(of: id, with: name) }
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8))
        return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
    }

    /// A browser window of Zigzag's own, out of sight.
    private static func window() -> BrowserWindowController {
        let controller = WindowManager.shared.newWindow(spaceID: Library.shared.spaces[0].id, showCommandBar: false, placement: .behind)
        controller.window?.setFrameOrigin(NSPoint(x: -6000, y: 200))
        return controller
    }

    /// What the window's toast says, if one is up.
    private static func toast(in controller: BrowserWindowController) -> String? {
        controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing }?.label.stringValue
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

/// Reads a backup where it's called, and says whether that was the main thread.
private nonisolated func readOnThisThread(_ file: URL) -> (onMain: Bool, result: Result<ZigzagBackup.Decoded, ZigzagBackup.ReadError>) {
    (Thread.isMainThread, ZigzagBackup.readReporting(file))
}

private struct MergeOutput: Encodable {
    var spaces: [SpaceInfo]
    var favorites: [Bookmark]
    var favoriteSplits: [PinnedSplit]
    var siteRoutes: [SiteRoutes.Route]
    var directory: ProfileDirectory
    var spaceIDs: [[String]] = []
    var profileIDs: [[String]] = []
    var counts: [Int] = []

    init(_ contents: Library.Contents) {
        spaces = contents.spaces
        favorites = contents.favorites
        favoriteSplits = contents.favoriteSplits
        siteRoutes = contents.siteRoutes
        directory = contents.directory
    }
}

/// SplitMix64, so the varied backups are the same on every run.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The restore merge as it was before #830, kept to check the linear one gives the same result.
private extension ZigzagBackup {
    func legacyMerged(into contents: Library.Contents, icons: [String: String] = [:], backgrounds: [String: String] = [:]) -> Merge {
        var merge = Merge(contents: contents)
        var directory = contents.directory

        for profile in profiles {
            if profile.isDefault || directory.profile(profile.id) != nil {
                merge.profileIDs[profile.id] = profile.id
            } else if directory.deleting.contains(where: { $0.id == profile.id }) {
                // Being erased here: what was on it goes to the first profile.
                merge.profileIDs[profile.id] = Profile.defaultID
            } else {
                let name = ProfileDirectory.freshName(profile.name ?? profile.displayName, taken: directory.all.map(\.displayName))
                directory.add(name: name, color: profile.color, id: profile.id, created: profile.created ?? Date())
                merge.profileIDs[profile.id] = profile.id
            }
        }
        func profileHere(_ id: UUID?) -> UUID { id.flatMap { merge.profileIDs[$0] } ?? Profile.defaultID }

        var pageIDs = Set(contents.favorites.map(\.id) + contents.spaces.flatMap { $0.bookmarks.map(\.id) })
        var folderIDs = Set(contents.spaces.flatMap { ($0.folders ?? []).map(\.id) })
        func icon(_ icon: String?) -> String? {
            guard let icon, PageImageIcon.isImage(icon) else { return icon }
            return icons[icon]
        }

        let backupSpaceIDs = Set(spaces.map(\.id))
        var matched: Set<UUID> = []
        for space in spaces {
            let profile = profileHere(spaceProfiles[space.id.uuidString])
            let name = space.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let index = merge.contents.spaces.firstIndex { $0.id == space.id } ?? merge.contents.spaces.firstIndex {
                !matched.contains($0.id) && !backupSpaceIDs.contains($0.id) && directory.profileID(ofSpace: $0.id) == profile
                    && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == name
            }
            var look = space
            look.bookmarks = []
            look.folders = nil
            look.pinnedSplits = nil
            look.icon = icon(space.icon)
            look.backgroundImage = space.backgroundImage.flatMap { backgrounds[$0] }
            if let index {
                var here = merge.contents.spaces[index]
                matched.insert(here.id)
                // A space of that name with nothing pinned yet (a new Mac's first) takes the backup's look too.
                if here.id != space.id, here.bookmarks.isEmpty, (here.folders ?? []).isEmpty {
                    look.id = here.id
                    here = look
                }
                merge.pinned += Self.legacyMergePages(of: space, into: &here, pageIDs: &pageIDs, folderIDs: &folderIDs, icon: icon)
                merge.contents.spaces[index] = here
                merge.spaceIDs[space.id] = here.id
            } else {
                merge.pinned += Self.legacyMergePages(of: space, into: &look, pageIDs: &pageIDs, folderIDs: &folderIDs, icon: icon)
                merge.contents.spaces.append(look)
                directory.assign(space: look.id, to: profile)
                merge.spaceIDs[space.id] = look.id
                merge.spaces += 1
            }
        }

        for route in siteRoutes {
            guard let space = merge.spaceIDs[route.spaceID],
                  !merge.contents.siteRoutes.contains(where: { $0.id == route.id || ($0.site == route.site && $0.match == route.match) }) else { continue }
            var copy = route
            copy.spaceID = space
            merge.contents.siteRoutes.append(copy)
        }

        var knownFavorites: [UUID: Set<String>] = [:]
        for favorite in contents.favorites { knownFavorites[directory.profileID(ofFavorite: favorite.id), default: []].insert(TabManager.pinnedKey(favorite.url)) }
        var favoriteIDs: [UUID: UUID] = [:]
        for favorite in favorites {
            let profile = profileHere(favoriteProfiles[favorite.id.uuidString])
            let key = TabManager.pinnedKey(favorite.url)
            guard knownFavorites[profile]?.contains(key) != true else { continue }
            var copy = favorite
            copy.id = Self.legacyFresh(favorite.id, in: &pageIDs)
            copy.icon = icon(favorite.icon)
            merge.contents.favorites.append(copy)
            directory.assign(favorite: copy.id, to: profile)
            knownFavorites[profile, default: []].insert(key)
            favoriteIDs[favorite.id] = copy.id
            merge.favorites += 1
        }
        for split in favoriteSplits {
            let ids = split.ids.compactMap { favoriteIDs[$0] }
            guard ids.count == split.ids.count, let pair = split.pair(of: ids) else { continue }
            merge.contents.favoriteSplits.append(PinnedSplit(layout: pair))
        }
        merge.contents.directory = directory
        return merge
    }

    static func legacyFresh(_ id: UUID, in used: inout Set<UUID>) -> UUID {
        let new = used.contains(id) ? UUID() : id
        used.insert(new)
        return new
    }

    static func legacyMergePages(of source: SpaceInfo, into here: inout SpaceInfo, pageIDs: inout Set<UUID>, folderIDs: inout Set<UUID>,
                                   icon: (String?) -> String?) -> Int {
        var known = Set(here.bookmarks.map { TabManager.pinnedKey($0.url) })
        var added: [UUID: UUID] = [:]
        var list = here.bookmarks
        for page in source.bookmarks where known.insert(TabManager.pinnedKey(page.url)).inserted {
            var copy = page
            copy.id = legacyFresh(page.id, in: &pageIDs)
            copy.icon = icon(page.icon)
            list.append(copy)
            added[page.id] = copy.id
        }

        var folders = here.folders ?? []
        var folderMap: [UUID: UUID] = [:]
        for folder in legacyParentsFirst(source.folders ?? []) {
            let parent = folder.parentID.flatMap { folderMap[$0] }
            let pages = folder.bookmarkIDs.compactMap { added[$0] }
            if let same = folders.firstIndex(where: { $0.id == folder.id }) ?? folders.firstIndex(where: { $0.parentID == parent && $0.name == folder.name }) {
                folderMap[folder.id] = folders[same].id
                folders[same].bookmarkIDs += pages
            } else {
                var copy = folder
                copy.id = legacyFresh(folder.id, in: &folderIDs)
                copy.parentID = parent
                copy.bookmarkIDs = pages
                copy.tucked = nil
                folders.append(copy)
                folderMap[folder.id] = copy.id
            }
        }

        var splits = here.pinnedSplits ?? []
        for split in source.pinnedSplits ?? [] {
            let ids = split.ids.compactMap { added[$0] }
            guard ids.count == split.ids.count, let pair = split.pair(of: ids) else { continue }
            splits.append(PinnedSplit(layout: pair))
        }
        let tidy = Library.tidied(list, folders, splits)
        here.bookmarks = tidy.bookmarks
        here.folders = tidy.folders.isEmpty && here.folders == nil ? nil : tidy.folders
        here.pinnedSplits = tidy.splits.isEmpty ? nil : tidy.splits
        return added.count
    }

    static func legacyParentsFirst(_ folders: [BookmarkFolder]) -> [BookmarkFolder] {
        let ids = Set(folders.map(\.id))
        var result: [BookmarkFolder] = [], done: Set<UUID> = []
        var rest = folders
        while !rest.isEmpty {
            let ready = rest.filter { folder in folder.parentID.map { !ids.contains($0) || done.contains($0) } ?? true }
            guard !ready.isEmpty else {
                result += rest.map { var folder = $0; folder.parentID = nil; return folder }
                break
            }
            result += ready
            done.formUnion(ready.map(\.id))
            rest.removeAll { done.contains($0.id) }
        }
        return result
    }
}
