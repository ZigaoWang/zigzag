import AppKit

/// Restoring a backup: merged into what's here, as importing Arc again is. Spaces are matched by ID, then by name in
/// the same profile; pages by address within their space, favorites within their profile, bookmarks within their folder.
/// Nothing here is removed or renamed, and the same backup restored twice adds nothing the second time.
extension ZigzagBackup {
    private var hasSidebarItems: Bool {
        !spaces.isEmpty || !favorites.isEmpty || !favoriteSplits.isEmpty || !siteRoutes.isEmpty
    }

    struct Merge {
        var contents: Library.Contents
        /// The backup's space and profile IDs, to the ones here.
        var spaceIDs: [UUID: UUID] = [:]
        var profileIDs: [UUID: UUID] = [:]
        var pinned = 0
        var favorites = 0
        var spaces = 0
    }

    /// `icons`: image icons as restored, old icon string to new; an image icon not in it is left off. `backgrounds`
    /// likewise for space pictures, by file name.
    func merged(into contents: Library.Contents, icons: [String: String] = [:], backgrounds: [String: String] = [:]) -> Merge {
        var merge = Merge(contents: contents)
        var directory = contents.directory

        for profile in profiles {
            if profile.isDefault || directory.profile(profile.id) != nil {
                merge.profileIDs[profile.id] = profile.id
            } else if profile.isHeadless {
                // AI Apps stays the hidden profile it is: the one here, or one made with its role.
                merge.profileIDs[profile.id] = directory.addHeadless(name: profile.name ?? profile.displayName, color: profile.color).id
            } else if directory.deleting.contains(where: { $0.id == profile.id }) {
                // Being erased here: what was on it goes to the first profile.
                merge.profileIDs[profile.id] = Profile.defaultID
            } else {
                let name = ProfileDirectory.freshName(profile.name ?? profile.displayName, taken: directory.all.map(\.displayName))
                directory.add(name: name, color: profile.color, icon: profile.icon, id: profile.id, created: profile.created ?? Date())
                merge.profileIDs[profile.id] = profile.id
            }
        }
        // A history-only restore still needs the profile mapping, but none of the sidebar indexes.
        guard hasSidebarItems else {
            merge.contents.directory = directory
            return merge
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
        func spaceName(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        // The first space by ID, and by profile and name, as a scan from the top finds them, from maps (#830).
        var spaceByID: [UUID: Int] = [:]
        var spacesByName: [Place: [Int]] = [:]
        for (i, here) in merge.contents.spaces.enumerated() {
            if spaceByID[here.id] == nil { spaceByID[here.id] = i }
            guard !backupSpaceIDs.contains(here.id) else { continue }
            spacesByName[Place(owner: directory.profileID(ofSpace: here.id), name: spaceName(here.name)), default: []].append(i)
        }
        var nameCursor: [Place: Int] = [:]
        func firstUnmatched(_ place: Place) -> Int? {
            guard let list = spacesByName[place] else { return nil }
            var at = nameCursor[place] ?? 0
            while at < list.count, matched.contains(merge.contents.spaces[list[at]].id) { at += 1 }
            nameCursor[place] = at
            return at < list.count ? list[at] : nil
        }
        for space in spaces {
            let profile = profileHere(spaceProfiles[space.id.uuidString])
            let index = spaceByID[space.id] ?? firstUnmatched(Place(owner: profile, name: spaceName(space.name)))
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
                merge.pinned += Self.mergePages(of: space, into: &here, pageIDs: &pageIDs, folderIDs: &folderIDs, icon: icon)
                merge.contents.spaces[index] = here
                merge.spaceIDs[space.id] = here.id
            } else {
                merge.pinned += Self.mergePages(of: space, into: &look, pageIDs: &pageIDs, folderIDs: &folderIDs, icon: icon)
                if spaceByID[look.id] == nil { spaceByID[look.id] = merge.contents.spaces.count }
                merge.contents.spaces.append(look)
                directory.assign(space: look.id, to: profile)
                merge.spaceIDs[space.id] = look.id
                // The AI Apps space is in none of your lists, so it isn't counted as one that came over.
                if directory.headless?.id != profile { merge.spaces += 1 }
            }
        }

        var routeIDs = Set(merge.contents.siteRoutes.map(\.id))
        var routeSites = Set(merge.contents.siteRoutes.map { RouteSite(site: $0.site, match: $0.match) })
        for route in siteRoutes {
            let site = RouteSite(site: route.site, match: route.match)
            guard let space = merge.spaceIDs[route.spaceID], !routeIDs.contains(route.id), !routeSites.contains(site) else { continue }
            var copy = route
            copy.spaceID = space
            merge.contents.siteRoutes.append(copy)
            routeIDs.insert(copy.id)
            routeSites.insert(site)
        }

        var knownFavorites = Dictionary(grouping: contents.favorites) { directory.profileID(ofFavorite: $0.id) }
            .mapValues { KnownPages($0, backup: favorites) }
        var favoriteIDs: [UUID: UUID] = [:]
        for favorite in favorites {
            let profile = profileHere(favoriteProfiles[favorite.id.uuidString])
            guard knownFavorites[profile, default: KnownPages([], backup: [])].add(favorite) else { continue }
            var copy = favorite
            copy.id = Self.fresh(favorite.id, in: &pageIDs)
            copy.icon = icon(favorite.icon)
            merge.contents.favorites.append(copy)
            directory.assign(favorite: copy.id, to: profile)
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

    /// A space's profile and name, or a folder's parent and name, with its source for a live one: a folder of yours
    /// and a live one, or two of other sources, are never the same folder.
    private struct Place: Hashable {
        var owner: UUID?
        var name: String
        var live: LiveSource? = nil

        init(owner: UUID?, name: String) {
            self.owner = owner
            self.name = name
        }

        init(_ folder: BookmarkFolder, in parent: UUID?) {
            self.init(owner: parent, name: folder.name)
            live = folder.live?.source
            // The feed found at its address, which a folder not fetched yet has none of.
            live?.feed = nil
        }
    }

    private struct RouteSite: Hashable {
        var site: String
        var match: SiteRoutes.Match
    }

    /// The pages a space or a profile's favorites have, by address. Empty tabs all share one, so they go by ID, and the
    /// ones here the backup doesn't know by how many.
    private struct KnownPages {
        private var keys: Set<String>
        private var emptyTabs: Set<UUID>
        private var otherEmptyTabs: Int

        init(_ pages: [Bookmark], backup: [Bookmark]) {
            keys = Set(pages.map { TabManager.pinnedKey($0.url) })
            let empty = Set(pages.filter { $0.url == Bookmark.emptyTab }.map(\.id))
            emptyTabs = empty.intersection(backup.map(\.id))
            otherEmptyTabs = empty.count - emptyTabs.count
        }

        /// Counts in a page of the backup's; false when it's already here.
        mutating func add(_ page: Bookmark) -> Bool {
            guard page.url == Bookmark.emptyTab else { return keys.insert(TabManager.pinnedKey(page.url)).inserted }
            guard !emptyTabs.contains(page.id) else { return false }
            guard otherEmptyTabs > 0 else { return true }
            otherEmptyTabs -= 1
            return false
        }
    }

    private static func fresh(_ id: UUID, in used: inout Set<UUID>) -> UUID {
        let new = used.contains(id) ? UUID() : id
        used.insert(new)
        return new
    }

    /// Adds `source`'s pinned pages that `here` doesn't have, with their folders and splits. Returns how many.
    private static func mergePages(of source: SpaceInfo, into here: inout SpaceInfo, pageIDs: inout Set<UUID>, folderIDs: inout Set<UUID>,
                                   icon: (String?) -> String?) -> Int {
        func feedPages(_ folders: [BookmarkFolder]?) -> Set<UUID> { Set((folders ?? []).filter { $0.live != nil }.flatMap(\.bookmarkIDs)) }
        let feedPagesHere = feedPages(here.folders), feedPagesThere = feedPages(source.folders)
        var folders = here.folders ?? []
        var folderMap: [UUID: UUID] = [:]
        // The first folder by ID, and by place, as a scan from the top finds them, from maps (#830).
        var folderByID: [UUID: Int] = [:]
        var folderByPlace: [Place: Int] = [:]
        for i in folders.indices {
            if folderByID[folders[i].id] == nil { folderByID[folders[i].id] = i }
            let place = Place(folders[i], in: folders[i].parentID)
            if folderByPlace[place] == nil { folderByPlace[place] = i }
        }
        let backupFolders = parentsFirst(source.folders ?? [])
        var homes: [Int] = []
        // A live folder still here keeps the pages its feed gave it last: the backup's older ones stay out.
        var outdated: Set<UUID> = []
        for folder in backupFolders {
            let parent = folder.parentID.flatMap { folderMap[$0] }
            let place = Place(folder, in: parent)
            let byID = folderByID[folder.id].flatMap { (folders[$0].live == nil) == (folder.live == nil) ? $0 : nil }
            if let same = byID ?? folderByPlace[place] {
                folderMap[folder.id] = folders[same].id
                if folder.live != nil { outdated.formUnion(folder.bookmarkIDs) }
                homes.append(same)
            } else {
                var copy = folder
                copy.id = fresh(folder.id, in: &folderIDs)
                copy.parentID = parent
                copy.bookmarkIDs = []
                copy.tucked = nil
                if folderByID[copy.id] == nil { folderByID[copy.id] = folders.count }
                if folderByPlace[place] == nil { folderByPlace[place] = folders.count }
                homes.append(folders.count)
                folders.append(copy)
                folderMap[folder.id] = copy.id
            }
        }

        // A page in a live folder is its feed's: the same address pinned beside it is a page of its own.
        var known = KnownPages(here.bookmarks.filter { !feedPagesHere.contains($0.id) }, backup: source.bookmarks)
        var added: [UUID: UUID] = [:]
        var list = here.bookmarks
        for page in source.bookmarks where feedPagesThere.contains(page.id) ? !outdated.contains(page.id) : known.add(page) {
            var copy = page
            copy.id = fresh(page.id, in: &pageIDs)
            copy.icon = icon(page.icon)
            list.append(copy)
            added[page.id] = copy.id
        }
        for (folder, home) in zip(backupFolders, homes) { folders[home].bookmarkIDs += folder.bookmarkIDs.compactMap { added[$0] } }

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

    /// Each folder after the one it's in; a folder in a loop goes at the top level. Level by level, each in the
    /// backup's order: a folder's level is one more than the shallowest folder with its parent's ID. Of folders
    /// sharing an ID, only those on the shallowest level are kept.
    private static func parentsFirst(_ folders: [BookmarkFolder]) -> [BookmarkFolder] {
        let ids = Set(folders.map(\.id))
        var children: [UUID: [Int]] = [:]
        for i in folders.indices {
            if let parent = folders[i].parentID, ids.contains(parent) { children[parent, default: []].append(i) }
        }
        var levels: [[Int]] = [folders.indices.filter { folders[$0].parentID.map { !ids.contains($0) } ?? true }]
        var placed = Set(levels[0])
        var reached: Set<UUID> = []
        while let level = levels.last, !level.isEmpty {
            var next: [Int] = []
            for i in level where reached.insert(folders[i].id).inserted {
                next += (children[folders[i].id] ?? []).filter { placed.insert($0).inserted }
            }
            levels.append(next.sorted())
        }
        var shallowest: [UUID: Int] = [:]
        for (depth, level) in levels.enumerated() {
            for i in level where shallowest[folders[i].id] == nil { shallowest[folders[i].id] = depth }
        }
        var result: [BookmarkFolder] = []
        for (depth, level) in levels.enumerated() {
            result += level.filter { shallowest[folders[$0].id] == depth }.map { folders[$0] }
        }
        for i in folders.indices where !placed.contains(i) && shallowest[folders[i].id] == nil {
            var folder = folders[i]
            folder.parentID = nil
            result.append(folder)
        }
        return result
    }

    // MARK: Restoring

    /// File › Import with a backup chosen: merges it in, opens its open tabs (they wait to load), adds its history and,
    /// with `settings`, puts in its settings. `undo`: the library and tabs it writes are recorded around the write and
    /// the restored window's tabs; its bookmarks and history are recorded as they are added. Cancelled, it finishes what
    /// it's writing and begins nothing more; the settings, which can't be taken back, come last.
    static func restore(_ url: URL, settings useSettings: Bool, undo: ImportUndo? = nil) async -> ImportCoordinator.Summary {
        var summary = ImportCoordinator.Summary(source: url.lastPathComponent)
        let backup: ZigzagBackup
        var skipped: Int
        switch await load(url) {
        case .success(let read): backup = read.backup; skipped = read.skippedEntries
        case .failure(.newer):
            summary.problems.append(ImportProblem(message: String(localized: "\(url.lastPathComponent) was made by a newer Zigzag. Update Zigzag, then import it again.",
                                                                  comment: "Problem in the Import window, for a Zigzag backup. The placeholder is the file's name."), fix: .none))
            return summary
        case .failure(.unreadable):
            summary.problems.append(ImportProblem(message: String(localized: "\(url.lastPathComponent) isn’t a Zigzag backup Zigzag can read.",
                                                                  comment: "Problem in the Import window, for a Zigzag backup. The placeholder is the file's name."), fix: .none))
            return summary
        case .failure(.tooLarge):
            summary.problems.append(ImportProblem(message: String(localized: "\(url.lastPathComponent) is too large for Zigzag to restore.",
                                                                  comment: "Problem in the Import window, for a file far larger than any Zigzag backup. The placeholder is the file's name."), fix: .none))
            return summary
        }

        let (icons, iconsSkipped) = await restoredIcons(backup.pageIcons)
        let (backgrounds, backgroundsSkipped) = await restoredBackgrounds(backup.backgrounds)
        skipped += iconsSkipped + backgroundsSkipped
        guard !Task.isCancelled else { return summary }
        let library = Library.shared
        let merge = backup.merged(into: library.contents, icons: icons, backgrounds: backgrounds)
        // Marked here, after the await above and just before the write: edits made while icons were restored are
        // the person's, not this import's.
        var mark: ImportUndo.Marks?
        library.importing(into: Profile.defaultID) {
            mark = undo?.mark()
            if backup.hasSidebarItems || merge.contents.directory != library.directory {
                library.replaceContents(merge.contents)
            }
        }
        summary.bookmarks = merge.pinned + merge.favorites
        summary.spaces = merge.spaces

        if let open = backup.openTabs {
            let rows = open.compactMap { space -> (space: UUID?, tabs: [ArcImporter.OpenTab])? in
                guard let here = merge.spaceIDs[space.spaceID] else { return nil }
                return (here, space.rows.map { ArcImporter.OpenTab(pages: $0.map { ArcImporter.OpenPage(url: $0.url, title: $0.title, customTitle: $0.customTitle) }) })
            }
            summary.tabs = ArcImporter.openInWindow(rows)
        }
        // Right after the restored window is opened: the library write and the tabs it opened are this import's.
        undo?.record(since: mark)
        // Held while their bookmarks and history are written, so none is removed meanwhile.
        let held = Set(merge.profileIDs.values).filter { Profiles.shared.hold($0) }
        defer { for id in held { Profiles.shared.done(id) } }
        for profile in backup.bookmarks ?? [] where !Task.isCancelled {
            let here = merge.profileIDs[profile.profile] ?? Profile.defaultID
            let added = await BookmarkExchange.restore(profile.tree, into: here)
            summary.bookmarks += added.count
            undo?.recordBookmarks(profile: here, added: added)
        }
        for profile in backup.history ?? [] where !Task.isCancelled {
            let here = merge.profileIDs[profile.profile] ?? Profile.defaultID
            let entries = await Task.detached(priority: .userInitiated) {
                profile.visits.map { ($0.url, $0.title, $0.count, $0.lastVisit) }
            }.value
            guard !Task.isCancelled else { break }
            let (result, changes) = await Profiles.shared.profile(here).history.importVisits(entries, limit: .max, recording: undo != nil)
            summary.addHistory(result)
            undo?.record(history: changes, in: here)
        }
        if useSettings, !Task.isCancelled, let settings = backup.settings {
            let defaults = UserDefaults.standard, profiles = library.profiles.map(\.id)
            func current(_ key: String) -> SettingValue? { defaults.object(forKey: key).flatMap(SettingValue.init) }
            let before: [String: SettingValue?] = Dictionary(uniqueKeysWithValues: settings.values.keys.map { ($0, current($0)) })
            let answers = SitePermissions.answers(in: profiles)
            let cookies = Dictionary(uniqueKeysWithValues: Set(profiles).map { ($0, SiteCookiePolicy.all(in: $0)) })
            apply(settings, to: defaults, profiles: Set(profiles), icons: icons)
            if let engine = settings.searchEngine, engine != .fromExtension { library.searchEngine = engine }
            if let language = settings.language, Bundle.main.localizations.contains(language) { AppLanguage.chosen = language }
            // Each one that changed takes effect as the same change made in Settings does: what sync carries too, then
            // what only a backup does.
            let changed = Set(before.filter { current($0.key) != $0.value }.keys)
            SyncedPreferenceEffects.apply(changed: changed, before: before)
            SitePermissions.answersReplaced(since: answers)
            for (id, previous) in cookies where changed.contains(ProfileKey.crossSiteCookieSites.name(in: id)) {
                SiteControl.crossSiteCookiesRestored(from: previous, in: id)
            }
            Updater.settingsRestored(changed)
            if changed.contains(PaneStrips.key) { NotificationCenter.default.post(name: PaneStrips.changed, object: nil) }
            if changed.contains(MiniChromeAutohide.key) { MiniWindowController.chromeAutohideChanged() }
            if changed.contains(MiniPlayer.docksKey) { NotificationCenter.default.post(name: MiniPlayer.docksChanged, object: nil) }
            if profiles.contains(where: { changed.contains(ProfileKey.keptCookieSites.name(in: $0)) }) { KeptCookies.changed.send() }
            for id in profiles where changed.contains(ProfileKey.clearsCookiesOnQuit.name(in: id)) { KeptCookies.clearingChanged.send(id) }
            undo?.record(settingsCame: true)
            summary.notes.append(String(localized: "Your settings came over too. Some take effect the next time Zigzag opens.",
                                        comment: "Note in the Import window after a Zigzag backup's settings were restored."))
        }
        if skipped > 0 {
            summary.notes.append(String(localized: "Some entries in the backup couldn’t be read, so they were skipped.",
                                        comment: "Note in the Import window after restoring a Zigzag backup that had unreadable entries."))
        }
        return summary
    }

    /// Image icons read again by the sandboxed picture helper alone; one already here as it was keeps its name. Also
    /// how many the helper wouldn't read.
    private static func restoredIcons(_ icons: [String: Data]) async -> (icons: [String: String], skipped: Int) {
        var result: [String: String] = [:], skipped = 0
        for (name, data) in icons {
            let old = PageImageIcon.prefix + name
            if PageImageIcon.isImage(old), (try? Data(contentsOf: PageImageIcon.folder.appendingPathComponent(name))) == data {
                result[old] = old
            } else if let new = try? await PageImageIcon.store(data, helperOnly: true) {
                result[old] = new
            } else {
                skipped += 1
            }
        }
        return (result, skipped)
    }

    /// Space pictures read by the sandboxed picture helper, never here, and kept as a chosen one is; one already here
    /// as it was keeps its name. Also how many the helper wouldn't read.
    private static func restoredBackgrounds(_ pictures: [String: Data]) async -> (backgrounds: [String: String], skipped: Int) {
        var result: [String: String] = [:], skipped = 0
        let screen = SpaceBackground.screenPixels
        for (name, data) in pictures {
            if !name.contains("/"), (try? Data(contentsOf: SpaceBackground.folder.appendingPathComponent(name))) == data { result[name] = name; continue }
            guard !name.contains("/"), let new = await SpaceBackground.store(data, for: UUID(), screen: screen) else { skipped += 1; continue }
            result[name] = new
        }
        return (result, skipped)
    }
}
