import Foundation

/// What sync reads and writes: the library, the search engine and the preferences it carries.
struct SyncLibrary {
    var contents: Library.Contents
    var searchEngine: SearchEngine
    /// The carried preferences that are set, by key (`SyncPreferences`).
    var settings: [String: SettingValue]
    /// What this Mac syncs (`SyncChoices`), and the open tabs and extensions when those do.
    var choices = SyncChoices()
    var openTabs: SyncTabsHere? = nil
    var extensions: SyncExtensionsHere? = nil
}

/// This Mac's IDs for items the first sync matched with differently named ones in iCloud (a space by name, a page by
/// address). Local IDs stay as they are, so open tabs and website data keep finding their spaces and profiles.
nonisolated struct SyncAliases: Codable, Equatable, Sendable {
    /// Local ID to the ID in iCloud.
    private(set) var toServer: [UUID: UUID] = [:]
    private var toLocal: [UUID: UUID] = [:]

    private enum CodingKeys: String, CodingKey { case toServer }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        toServer = try c.decodeIfPresent([UUID: UUID].self, forKey: .toServer) ?? [:]
        toLocal = Dictionary(toServer.map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(toServer, forKey: .toServer)
    }

    mutating func link(local: UUID, server: UUID) {
        guard local != server else { return }
        toServer[local] = server
        toLocal[server] = local
    }

    func server(_ id: UUID) -> UUID { toServer[id] ?? id }
    func local(_ id: UUID) -> UUID { toLocal[id] ?? id }
    var isEmpty: Bool { toServer.isEmpty }
}

/// The preferences sync carries: choices about how Zigzag behaves, never ones about this Mac (window places and
/// sizes, folders, the update channel, counters, debug switches) or what lets other apps in.
enum SyncPreferences {
    static let keys: Set<String> = [
        // General
        "AskBeforeQuitting", "LaunchChoice", "DownloadsAskWhere", "FormsAutofill", "NewSpacesGetOwnProfile", "OpensExternalLinksInMini",
        "CaptureMode", "CardFinish",
        // Appearance and sidebar
        "borderlessPage", "addressBarPlace", "addressAbovePage", "sidebarOnRight", "sidebarDoubleClickNewTab", "LargeSpaceNames",
        "FavoritesPerRow", "PinnedTabsAsTiles", "ShortFloatingSidebar", "SidebarClosedForm", "ShowLinkAddressOnHover", "DefaultZoom", "ReduceMotion", "DarkPages",
        "DarkPagesPureBlack", "PDFDarkPictures", "EdgeSidebar", "EdgeSidebarOnlyOnItsSpace", "ShowBookmarksBar", BookmarksBar.iconsOnlyKey,
        TopBarView.sizeKey,
        "DockIconFollowsSpace", SidebarAppearance.key, SpaceHeaderView.shownKey, TabListOptions.labelKey, TabListOptions.newTabKey,
        AddressOptions.fullKey, AddressOptions.wideKey, AddressOptions.starKey, EmptyPageOptions.searchKey,
        // Tabs and windows
        "ControlTabOrder", TabNumbers.openOnlyKey, "VimKeys", "NestsOpenedLinks", "WindowsShareTabs", "ArchiveTabsAfter", "SleepsBusyTabs", "NewTabPlace", "NewTabPlaceOtherwise",
        "PictureInPictureFollowsTabs", "PictureInPictureWhenLeaving", "FullScreenFills", "SwipeBetweenPages", "OffersToPinWanderedPage",
        "InPageMini", "LinkPreviewPresentation", "LinkPreviewActivation.popover", "LinkPreviewActivation.inPageMini",
        "LinkPreviewActivation.standaloneMini", "ShortcutOverrides",
        // Search
        "SearchSuggestions", "CommandBarSources", "CustomSearchTemplate", "SiteSearches", "LearnedSiteSearches", "BuiltInSiteSearches", "pdfTwoPages",
        // Privacy
        "BlockAdsAndTrackers", "AdsAllowedSites", "ProtectsIPFromWebRTC", "JavaScriptAllowed", "JavaScriptOffSites",
        "CookieBanners", "CookieBannersHandledSites", "CookieBannersLeftSites", "PinsInPrivateWindows",
        // Translation and Reader
        "TranslateInto", "TranslateOffers", "TranslateAlways", "TranslateNever", "TranslateNeverSites",
        "ReaderFace", "ReaderSize", "ReaderTheme", "ReaderWidth",
        // Per site: zaps and compatibility mode (SiteBoosts), zoom, dark pages, user agents, icons. Never what a site may
        // use (camera, microphone, location, notifications, downloads) or scripts allowed where they're off: as in
        // Safari, a grant is made on the Mac it's for.
        "SiteBoosts", "ZoomLevels", "DarkPagesOnSites", "DarkPagesOffSites", "DarkPagesForcedSites",
        "UserAgentSites", "KeepAwakeSites", "FullScreenPageSites", "FullScreenScreenSites", "SiteIcons",
        // Developer
        "DeveloperTools", "DeveloperToolsInBar", "DeveloperPageSizes", "DevelopmentSites",
    ]

    /// Each profile's own choices, named with the profile's ID after a dot (`ProfileKey`). Not filling passwords, which
    /// follows the password app each Mac has, nor clearing cookies on quit, which would sign you out on another Mac.
    static let profileKeys: [ProfileKey] = [.extensionsOffSites]

    /// A preference bigger than this (a site's long styles, say) stays on this Mac: all of them share one record, and
    /// iCloud takes a record up to 1 MB.
    static let largestValue = 200_000

    static func isTooBig(_ value: SettingValue?) -> Bool {
        guard let value else { return false }
        return ((try? JSONEncoder().encode(value))?.count ?? 0) > largestValue
    }

    /// The search engine, kept in the library, travels as one more preference.
    static let searchEngineKey = "searchEngine"

    /// Whether sync carries `key`, and for which profile (nil: Zigzag's own, or the first profile's).
    static func owner(_ key: String) -> (carried: Bool, profile: UUID?) {
        if keys.contains(key) { return (true, nil) }
        for profileKey in profileKeys {
            if key == profileKey.rawValue { return (true, nil) }
            let prefix = profileKey.rawValue + "."
            if key.hasPrefix(prefix), let id = UUID(uuidString: String(key.dropFirst(prefix.count))) { return (true, id) }
        }
        return (false, nil)
    }

    /// `key` with its profile's ID swapped for `map`'s.
    static func renamed(_ key: String, _ map: (UUID) -> UUID) -> String {
        guard case let (true, profile?) = owner(key), let dot = key.lastIndex(of: ".") else { return key }
        return "\(key[..<dot]).\(map(profile).uuidString)"
    }

    /// The carried preferences set in `defaults`, for these profiles.
    static func read(from defaults: UserDefaults, profiles: Set<UUID>) -> [String: SettingValue] {
        var values: [String: SettingValue] = [:]
        for (key, object) in defaults.dictionaryRepresentation() {
            let owner = owner(key)
            guard owner.carried, owner.profile.map(profiles.contains) ?? true, let value = SettingValue(object) else { continue }
            values[key] = key == "SiteIcons" ? withoutImages(value) : value
        }
        return values
    }

    /// Writes what changed into `defaults`: nil sets a preference back to its default.
    static func write(_ changes: [String: SettingValue?], to defaults: UserDefaults) {
        for (key, value) in changes where owner(key).carried {
            if let value { defaults.set(value.object, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    /// Picture icons are files on this Mac: only symbols and emoji travel.
    static func withoutImages(_ value: SettingValue) -> SettingValue {
        guard case .dictionary(let sites) = value else { return value }
        return .dictionary(sites.filter { !isImage($0.value) })
    }

    /// Site icons from iCloud, with `current`'s pictures for the sites iCloud has no icon for.
    static func keepingImages(_ value: SettingValue?, of current: SettingValue?) -> SettingValue? {
        guard case .dictionary(let here)? = current else { return value }
        let images = here.filter { isImage($0.value) }
        guard !images.isEmpty else { return value }
        guard case .dictionary(let sites)? = value else { return .dictionary(images) }
        return .dictionary(sites.merging(images) { synced, _ in synced })
    }

    private static func isImage(_ icon: SettingValue) -> Bool {
        if case .string(let name) = icon { name.hasPrefix(PageImageIcon.prefix) } else { false }
    }
}

/// Turns the library into records and records back into the library.
enum SyncMapping {
    /// What isn't synced: the AI Apps profile, which runs on this Mac only, and its spaces and favorites.
    static func isLocalOnly(profile: UUID, in directory: ProfileDirectory) -> Bool { directory.profile(profile)?.isHeadless == true }

    /// A picture icon is a file on this Mac: it isn't sent, and one here stays when the record has none.
    static func sentIcon(_ icon: String?) -> String? { icon.flatMap { $0.hasPrefix(PageImageIcon.prefix) ? nil : $0 } }
    static func keptIcon(_ synced: String?, local: String?) -> String? { synced ?? local.flatMap { $0.hasPrefix(PageImageIcon.prefix) ? $0 : nil } }

    struct Export {
        var items: [String: SyncItem]
        /// Folders with no pages in them here now.
        var emptyFolders: Set<UUID>
        /// A folder that just got its first pages keeps the place it had: the library should be laid out again.
        var needsLayout = false
        /// Records that wait for their parent, kept as they were.
        var waiting: Set<String> = []
    }

    // MARK: Waiting for a parent

    /// Records that wait for their space, folder or profile before they're shown, since one fetch can bring a page
    /// before its space. One changed here whose parent is gone is shown where it can be, and sent from there; one whose
    /// parent this version can't read always waits, so nothing here rewrites it. `kept`: kept profiles' record names.
    /// `gone`: records known removed, which never arrive: what was filed into one meanwhile is shown where it can be,
    /// unless it's gone too (removed with it, its own removal still on its way).
    static func waiting(_ items: [String: SyncItem], unsent: Set<String>, kept: Set<String> = [], gone: Set<String> = []) -> Set<String> {
        var memo: [String: Bool] = [:]
        func parents(_ body: SyncBody) -> [String] {
            switch body {
            case .page(let p): [SyncName.space(p.space)] + (p.parent.map { [SyncName.folder($0)] } ?? [])
            case .folder(let f): [SyncName.space(f.space)] + (f.parent.map { [SyncName.folder($0)] } ?? [])
            case .space(let s): s.profile == Profile.defaultID ? [] : [SyncName.profile(s.profile)]
            case .favorite(let f): f.profile == Profile.defaultID ? [] : [SyncName.profile(f.profile)]
            default: []
            }
        }
        func waits(_ name: String) -> Bool {
            if let known = memo[name] { return known }
            guard items[name] != nil else { return false }
            func enter(_ name: String, _ item: SyncItem) -> (name: String, parents: [String], next: Int, space: UUID?, result: Bool) {
                // A loop reads as placed; apply untangles it.
                memo[name] = false
                let space: UUID? = switch item.body {
                case .page(let p): p.space
                case .folder(let f): f.space
                default: nil
                }
                return (name, parents(item.body).filter { !kept.contains($0) }, 0, space, false)
            }
            // A stack of records, not recursion: folders thousands deep would run out of stack (#941).
            var stack = [enter(name, items[name]!)]
            while let top = stack.indices.last {
                guard stack[top].next < stack[top].parents.count else {
                    let done = stack.removeLast()
                    memo[done.name] = done.result
                    if done.result, let up = stack.indices.last, !unsent.contains(stack[up].name) { stack[up].result = true }
                    continue
                }
                let parent = stack[top].parents[stack[top].next], name = stack[top].name
                stack[top].next += 1
                guard let record = items[parent] else {
                    if !unsent.contains(name), !gone.contains(parent) || gone.contains(name) { stack[top].result = true }
                    continue
                }
                if case .unknown = record.body { stack[top].result = true; continue }
                // Its folder there, but in another space: one of the two moved, and the other hasn't arrived yet.
                if case .folder(let folder) = record.body, let space = stack[top].space, folder.space != space, !unsent.contains(name) {
                    stack[top].result = true
                    continue
                }
                if let known = memo[parent] {
                    if known, !unsent.contains(name) { stack[top].result = true }
                } else {
                    stack.append(enter(parent, record))
                }
            }
            return memo[name] ?? false
        }
        return Set(items.keys.filter(waits))
    }

    /// Each folder's space: that of the outermost folder it's in. In a loop, the folder whose ID sorts first decides.
    static func folderSpaces(_ folders: [UUID: SyncFolder]) -> [UUID: UUID] {
        var spaces: [UUID: UUID] = [:]
        for start in folders.keys where spaces[start] == nil {
            var path: [UUID] = [], walked: Set<UUID> = [], at = start
            while spaces[at] == nil, walked.insert(at).inserted {
                path.append(at)
                if let parent = folders[at]?.parent, folders[parent] != nil { at = parent }
            }
            var space = spaces[at]
            // The outermost folder reads as a loop of one.
            if space == nil, let loop = path.firstIndex(of: at), let decides = path[loop...].min(by: { $0.uuidString < $1.uuidString }) {
                space = folders[decides]?.space
            }
            for id in path { spaces[id] = space }
        }
        return spaces
    }

    /// The pages and folders among `held` that wait only because their folder is in another space, as they'd be in that
    /// space. Each keeps its date, so its own move or a later edit still wins.
    static func strays(_ items: [String: SyncItem], held: Set<String>, unsent: Set<String>, kept: Set<String>, gone: Set<String>) -> [String: SyncItem] {
        var folders: [UUID: SyncFolder] = [:]
        for (name, item) in items where item.type == SyncBody.folderType {
            if case .folder(let folder) = item.body, let id = SyncName.id(name) { folders[id] = folder }
        }
        let spaces = folderSpaces(folders)
        var moved: [String: SyncItem] = [:]
        for name in held.subtracting(gone) {
            guard let item = items[name] else { continue }
            switch item.body {
            case .page(var page):
                guard let space = page.parent.flatMap({ spaces[$0] }), space != page.space else { continue }
                page.space = space
                moved[name] = SyncItem(.page(page), modified: item.modified)
            case .folder(var folder):
                guard let space = SyncName.id(name).flatMap({ spaces[$0] }), space != folder.space else { continue }
                folder.space = space
                moved[name] = SyncItem(.folder(folder), modified: item.modified)
            default:
                continue
            }
        }
        guard !moved.isEmpty else { return [:] }
        let still = waiting(items.merging(moved) { $1 }, unsent: unsent, kept: kept, gone: gone)
        return moved.filter { !still.contains($0.key) }
    }

    /// The folders among `held` with something of `unsent` in them, as they'd be in their outermost folder's space. Were
    /// they left waiting, what's unsent would show outside them and be sent from there.
    static func strayFolders(around unsent: Set<String>, in items: [String: SyncItem], held: Set<String>, kept: Set<String>, gone: Set<String>) -> [String: SyncItem] {
        guard !held.isEmpty else { return [:] }
        var around: Set<String> = []
        for name in unsent {
            var parent: UUID? = switch items[name]?.body {
            case .page(let page)?: page.parent
            case .folder(let folder)?: folder.parent
            default: nil
            }
            while let folder = parent.map(SyncName.folder), around.insert(folder).inserted {
                parent = if case .folder(let record)? = items[folder]?.body { record.parent } else { nil }
            }
        }
        around.formIntersection(held)
        return around.isEmpty ? [:] : strays(items, held: around, unsent: unsent, kept: kept, gone: gone)
    }

    // MARK: Library to records

    /// `kept`: profiles removed on another Mac and kept here. They and their favorites and settings aren't sent; their
    /// spaces are, on the profile iCloud has them on.
    static func export(_ library: SyncLibrary, previous: [String: SyncItem], aliases: SyncAliases, emptyBefore: Set<UUID> = [],
                       kept: Set<UUID> = [], unsent: Set<String> = [], gone: Set<String> = [], now: Date = Date(),
                       settingsChanged: [String: Date] = [:], settingsNow: Date? = nil) -> Export {
        // A preference's change counts from when it was made, never from the library file's date.
        func changed(_ key: String) -> Date { settingsChanged[SyncPreferences.renamed(key, aliases.local)] ?? settingsNow ?? now }
        let contents = library.contents
        let directory = contents.directory
        var items: [String: SyncItem] = [:]
        var positions: [String: String] = [:]
        for (name, item) in previous {
            switch item.body {
            case .space(let v): positions[name] = v.position
            case .profile(let v): positions[name] = v.position
            case .page(let v): positions[name] = v.position
            case .folder(let v): positions[name] = v.position
            case .favorite(let v): positions[name] = v.position
            case .unknown, .removals: items[name] = item
            default: break
            }
        }
        func put(_ name: String, _ body: SyncBody) { items[name] = SyncItem(body, modified: previous[name]?.modified ?? now) }
        func existing(_ ids: [UUID], _ name: (UUID) -> String) -> [UUID: String] {
            var result: [UUID: String] = [:]
            for id in ids { if let p = positions[name(aliases.server(id))] { result[id] = p } }
            return result
        }
        var export = Export(items: [:], emptyFolders: [])
        let held = waiting(previous, unsent: unsent, kept: Set(kept.map { SyncName.profile(aliases.server($0)) }), gone: gone)
        export.waiting = held
        /// Splits iCloud has whose pages (or favorites) haven't arrived here yet, or wait: kept as they are.
        func pendingSplits(_ earlier: [PinnedSplit]?, here: Set<UUID>, name: (UUID) -> String) -> [PinnedSplit] {
            (earlier ?? []).filter { split in
                split.ids.contains { id in
                    guard !here.contains(id) else { return false }
                    let record = name(id)
                    return previous[record] == nil || held.contains(record)
                }
            }
        }

        // Profiles
        let profiles = directory.all.filter { !$0.isHeadless && !kept.contains($0.id) }
        let profileKeys = SyncOrder.keys(for: profiles.map(\.id), existing: existing(profiles.map(\.id), SyncName.profile))
        let favoriteSplits = contents.favoriteSplits
        for profile in profiles {
            var splits = favoriteSplits.filter { directory.profileID(ofFavorite: $0.left) == profile.id }.compactMap { mapped($0, aliases.server) }
            let earlierSplits: [PinnedSplit]? = if case .profile(let v)? = previous[SyncName.profile(aliases.server(profile.id))]?.body { v.favoriteSplits } else { nil }
            splits += pendingSplits(earlierSplits, here: Set(contents.favorites.map { aliases.server($0.id) }), name: SyncName.favorite)
            put(SyncName.profile(aliases.server(profile.id)),
                .profile(SyncProfile(name: profile.name, color: profile.color, icon: profile.icon, position: profileKeys[profile.id] ?? "", favoriteSplits: splits)))
        }

        // Favorites, each profile's in its order
        for profile in profiles {
            let favorites = contents.favorites.filter { directory.profileID(ofFavorite: $0.id) == profile.id }
            let keys = SyncOrder.keys(for: favorites.map(\.id), existing: existing(favorites.map(\.id), SyncName.favorite))
            for favorite in favorites {
                put(SyncName.favorite(aliases.server(favorite.id)),
                    .favorite(SyncFavorite(url: favorite.url, title: favorite.title, icon: sentIcon(favorite.icon), profile: aliases.server(profile.id),
                                           position: keys[favorite.id] ?? "")))
            }
        }

        // Spaces, with their pinned pages and folders
        let spaces = contents.spaces.filter { !isLocalOnly(profile: directory.profileID(ofSpace: $0.id), in: directory) }
        let spaceKeys = SyncOrder.keys(for: spaces.map(\.id), existing: existing(spaces.map(\.id), SyncName.space))
        for space in spaces {
            let serverSpace = aliases.server(space.id)
            let folders = space.folders ?? []
            let livePages = Set(folders.filter { $0.live != nil }.flatMap(\.bookmarkIDs))
            let pageAt = Dictionary(space.bookmarks.indices.map { (space.bookmarks[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
            let folderAt = Dictionary(folders.indices.map { (folders[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
            for (parent, units) in levels(pages: space.bookmarks.map(\.id), folders: folders, live: livePages) {
                let order = units.map(\.id)
                var keyed = existing(units.filter { !$0.folder }.map(\.id), SyncName.page)
                keyed.merge(existing(units.filter(\.folder).map(\.id), SyncName.folder)) { a, _ in a }
                var fixed: Set<UUID> = []
                for unit in units where unit.folder && keyed[unit.id] != nil {
                    if unit.at < 0 { fixed.insert(unit.id) } else if emptyBefore.contains(unit.id) { fixed.insert(unit.id); export.needsLayout = true }
                }
                let keys = SyncOrder.keys(for: order, existing: keyed, fixed: fixed)
                let serverParent = parent.map(aliases.server)
                for unit in units {
                    let key = keys[unit.id] ?? ""
                    if unit.folder, let folder = folderAt[unit.id].map({ folders[$0] }) {
                        if unit.at < 0 { export.emptyFolders.insert(folder.id) }
                        let live = folder.live.map { SyncFolder.Live(source: $0.source, limit: $0.limit, namedByFeed: $0.namedByFeed) }
                        put(SyncName.folder(aliases.server(folder.id)),
                            .folder(SyncFolder(name: folder.name, icon: sentIcon(folder.icon), isOpen: folder.isOpen, space: serverSpace, parent: serverParent,
                                               position: key, live: live)))
                    } else if let page = pageAt[unit.id].map({ space.bookmarks[$0] }) {
                        put(SyncName.page(aliases.server(page.id)),
                            .page(SyncPage(url: page.url, title: page.title, icon: sentIcon(page.icon), space: serverSpace, parent: serverParent, position: key, tile: page.tile)))
                    }
                }
            }
            var splits = (space.pinnedSplits ?? []).filter { !$0.ids.contains(where: livePages.contains) }.compactMap { mapped($0, aliases.server) }
            let earlierSplits: [PinnedSplit]? = if case .space(let v)? = previous[SyncName.space(serverSpace)]?.body { v.splits } else { nil }
            splits += pendingSplits(earlierSplits, here: Set(space.bookmarks.map { aliases.server($0.id) }), name: SyncName.page)
            var look = space
            look.id = serverSpace
            look.icon = sentIcon(space.icon)
            var profile = aliases.server(directory.profileID(ofSpace: space.id))
            if kept.contains(directory.profileID(ofSpace: space.id)) {
                profile = if case .space(let v)? = previous[SyncName.space(serverSpace)]?.body { v.profile } else { Profile.defaultID }
            }
            put(SyncName.space(serverSpace),
                .space(SyncSpace(look: look, profile: profile, position: spaceKeys[space.id] ?? "", splits: splits)))
        }

        // Site rules for the synced spaces
        let synced = Set(spaces.map(\.id))
        var routes = contents.siteRoutes.filter { synced.contains($0.spaceID) }
        for i in routes.indices { routes[i].spaceID = aliases.server(routes[i].spaceID) }
        // Waiting records, and the rules for spaces not here yet, stay as they are.
        if case .rules(let earlier)? = previous[SyncName.rules]?.body {
            let here = Set(spaces.map { aliases.server($0.id) })
            for (i, route) in earlier.routes.rules.enumerated() where !here.contains(route.spaceID) && !routes.contains(where: { $0.id == route.id }) {
                let space = SyncName.space(route.spaceID)
                let readable = previous[space].map { if case .unknown = $0.body { false } else { true } } ?? false
                guard !readable || held.contains(space) else { continue }
                routes.insert(route, at: min(i, routes.count))
            }
        }
        put(SyncName.rules, .rules(SyncRules(routes: routes)))

        // Preferences, each with the date it was last seen to change
        let earlier: [String: SyncSettings.Entry] = if case .settings(let s)? = previous[SyncName.settings]?.body { s.values } else { [:] }
        var values: [String: SyncSettings.Entry] = [:]
        var current: [String: SettingValue] = [:]
        for (key, value) in library.settings {
            let owner = SyncPreferences.owner(key)
            guard owner.carried, !(owner.profile.map { isLocalOnly(profile: $0, in: directory) || kept.contains($0) } ?? false) else { continue }
            current[SyncPreferences.renamed(key, aliases.server)] = value
        }
        if library.searchEngine != .fromExtension { current[SyncPreferences.searchEngineKey] = .string(library.searchEngine.rawValue) }
        for (key, value) in current {
            // Too big to send: iCloud keeps what it has, and this Mac its own.
            if SyncPreferences.isTooBig(value) { if let entry = earlier[key] { values[key] = entry }; continue }
            // Pictures alone read as an empty list: the same as unset, not a change to send.
            if key == "SiteIcons", value == .dictionary([:]), earlier[key]?.value == nil { values[key] = earlier[key]; continue }
            values[key] = earlier[key].flatMap { $0.value == value ? $0 : nil } ?? .init(value: value, modified: changed(key))
        }
        // A preference set back to its default is sent as unset; the search engine chosen from an extension stays as it was.
        for (key, entry) in earlier where values[key] == nil {
            if key == SyncPreferences.searchEngineKey, library.searchEngine == .fromExtension { values[key] = entry; continue }
            // One this version doesn't know, or a profile's not here (yet), or a kept profile's: as iCloud has it.
            let owner = SyncPreferences.owner(SyncPreferences.renamed(key, aliases.local))
            if key != SyncPreferences.searchEngineKey, !owner.carried { values[key] = entry; continue }
            if let profile = owner.profile, kept.contains(profile) || directory.profile(profile) == nil { values[key] = entry; continue }
            values[key] = entry.value == nil ? entry : .init(value: nil, modified: changed(key))
        }
        let settingsModified = values.values.map(\.modified).max() ?? previous[SyncName.settings]?.modified ?? now
        items[SyncName.settings] = SyncItem(.settings(SyncSettings(values: values)), modified: settingsModified)

        for name in held where items[name] == nil { items[name] = previous[name] }
        SyncChoices.export(library, previous: previous, aliases: aliases, kept: kept, now: now, into: &items)
        export.items = items
        return export
    }

    typealias Unit = (at: Int, order: Int, id: UUID, folder: Bool)

    /// A space's pages and folders under each parent, the top level's first, then each folder's in the folders' order,
    /// sorted as they're sent: by where their first page comes, an empty folder at the top. Each parent with nothing
    /// under it is left out. Grouped once, so a library thousands of folders deep stays linear (#941).
    static func levels(pages ids: [UUID], folders: [BookmarkFolder], live: Set<UUID>) -> [(parent: UUID?, units: [Unit])] {
        let index = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var folderOf: [UUID: UUID] = [:]
        for folder in folders { for id in folder.bookmarkIDs where folderOf[id] == nil { folderOf[id] = folder.id } }
        var first = FolderFirstPages(folders, position: index)
        let known = Set(folders.map(\.id))
        let pagesUnder = Dictionary(grouping: ids.indices.filter { !live.contains(ids[$0]) }, by: { folderOf[ids[$0]] })
        let foldersUnder = Dictionary(grouping: folders.indices, by: { folders[$0].parentID.flatMap { known.contains($0) ? $0 : nil } })
        var result: [(parent: UUID?, units: [Unit])] = []
        for parent in [nil] + folders.map(\.id) as [UUID?] {
            var units: [Unit] = []
            for i in pagesUnder[parent] ?? [] { units.append((i, i, ids[i], false)) }
            for i in foldersUnder[parent] ?? [] { units.append((first(folders[i].id), ids.count + i, folders[i].id, true)) }
            guard !units.isEmpty else { continue }
            units.sort { ($0.at, $0.order) < ($1.at, $1.order) }
            result.append((parent, units))
        }
        return result
    }

    typealias Child = (key: String, id: UUID, folder: Bool)

    /// A folder inside its own subfolders goes to the top of its space: each folder in turn, in the tree's order, whose
    /// way up no longer reaches the top. In linear time, not a walk up per folder (#941).
    static func cutLoops(_ tree: inout [UUID?: [Child]]) {
        // Each folder's parent: the first list it's in.
        var parentOf: [UUID: UUID] = [:], listed: Set<UUID> = []
        for (parent, list) in tree { for unit in list where listed.insert(unit.id).inserted { parentOf[unit.id] = parent } }
        // The loop each folder's way up ends in (-1: it reaches the top), and the folders on a loop.
        var loopOf: [UUID: Int] = [:], onLoop: Set<UUID> = [], loops = 0
        var pathIndex: [UUID: Int] = [:]
        for start in parentOf.keys where loopOf[start] == nil {
            var path: [UUID] = [], at: UUID? = start
            while let f = at, loopOf[f] == nil, pathIndex[f] == nil { pathIndex[f] = path.count; path.append(f); at = parentOf[f] }
            var end = path.count, loop = -1
            if let f = at, let i = pathIndex[f] {
                loop = loops
                loops += 1
                end = i
                for g in path[i...] { onLoop.insert(g); loopOf[g] = loop }
            } else if let f = at {
                loop = loopOf[f] ?? -1
            }
            for g in path[..<end] { loopOf[g] = loop }
            for g in path { pathIndex[g] = nil }
        }
        // The folders right inside each one that leads into a loop without being on it.
        var inside: [UUID: [UUID]] = [:]
        for (f, p) in parentOf where (loopOf[p] ?? -1) >= 0 && !onLoop.contains(p) { inside[p, default: []].append(f) }
        // A loop stays until one of its folders moves; a folder leading into it, until it or one on its way up moves.
        var broken: Set<Int> = [], reachesTop: Set<UUID> = []
        for (parent, list) in tree where parent != nil {
            var moved: Set<UUID> = []
            for unit in list where unit.folder {
                guard let loop = loopOf[unit.id], loop >= 0, !broken.contains(loop), !reachesTop.contains(unit.id) else { continue }
                if onLoop.contains(unit.id) {
                    broken.insert(loop)
                } else {
                    var stack = [unit.id]
                    while let f = stack.popLast() { if reachesTop.insert(f).inserted { stack += inside[f] ?? [] } }
                }
                moved.insert(unit.id)
                tree[nil, default: []].append(unit)
            }
            if !moved.isEmpty { tree[parent]?.removeAll { moved.contains($0.id) } }
        }
    }

    /// A space's pages and folders from their records, each level in its synced order, a folder's pages in it.
    static func built(_ tree: [UUID?: [Child]], folders folderRecords: [UUID: SyncFolder], pages pageRecords: [UUID: SyncPage],
                      oldFolders: [UUID: BookmarkFolder], oldPages: [UUID: Bookmark], aliases: SyncAliases) -> (pages: [Bookmark], folders: [BookmarkFolder]) {
        var list: [Bookmark] = []
        var made: [BookmarkFolder] = []
        var madeAt: [UUID: Int] = [:]
        func sorted(_ parent: UUID?) -> [Child] { SyncOrder.sorted(tree[parent] ?? [], key: { $0.key }, id: { aliases.server($0.id) }) }
        // A stack of levels, not recursion: folders thousands deep would run out of stack (#941).
        var levels: [(parent: UUID?, units: [Child], next: Int)] = [(nil, sorted(nil), 0)]
        // A folder listed inside itself (two records with one ID) isn't walked again.
        var walking: Set<UUID> = []
        while let top = levels.indices.last {
            guard levels[top].next < levels[top].units.count else {
                if let done = levels.removeLast().parent { walking.remove(done) }
                continue
            }
            let unit = levels[top].units[levels[top].next], parent = levels[top].parent
            levels[top].next += 1
            if unit.folder, let record = folderRecords[unit.id] {
                let here = oldFolders[unit.id]
                var folder = BookmarkFolder(id: unit.id, name: record.name)
                folder.icon = keptIcon(record.icon, local: here?.icon)
                folder.isOpen = record.isOpen
                folder.parentID = parent
                folder.groupID = here?.groupID
                folder.tucked = !record.isOpen && here?.isOpen == false ? here?.tucked : nil
                // Its place comes from the synced order, just before the next page, so an empty folder keeps
                // it too. The place itself isn't synced: it counts this Mac's pages.
                folder.rank = Double(list.count) - 0.5 + Double(made.count + 1) * 0.000_001
                if madeAt[unit.id] == nil { madeAt[unit.id] = made.count }
                if let live = record.live {
                    let kept = here?.live.flatMap { $0.source == live.source ? $0.items : nil } ?? []
                    folder.live = LiveFolder(source: live.source, limit: live.limit, namedByFeed: live.namedByFeed, items: kept)
                    // Its fetched pages stay as they were here.
                    let own = here?.bookmarkIDs.compactMap { oldPages[$0] }.filter { id in kept.contains { $0.bookmarkID == id.id } } ?? []
                    list.append(contentsOf: own)
                    folder.bookmarkIDs = own.map(\.id)
                    made.append(folder)
                } else {
                    made.append(folder)
                    if walking.insert(unit.id).inserted { levels.append((unit.id, sorted(unit.id), 0)) }
                }
            } else if let record = pageRecords[unit.id] {
                list.append(Bookmark(id: unit.id, url: record.url, title: record.title, icon: keptIcon(record.icon, local: oldPages[unit.id]?.icon), tile: record.tile))
                if let parent, let f = madeAt[parent] { made[f].bookmarkIDs.append(unit.id) }
            }
        }
        return (list, made)
    }

    private static func mapped(_ split: PinnedSplit, _ map: (UUID) -> UUID) -> PinnedSplit? {
        split.layout.withPages(split.ids.map(map)).map(PinnedSplit.init(layout:))
    }

    // MARK: Records to library

    struct Applied {
        var library: SyncLibrary
        /// Folders shown in their outermost folder's space instead of waiting, since something not sent yet is in them.
        var followed: [String: SyncItem] = [:]
        /// Picture icons of the pages and folders that wait, by record name.
        var pictures: [String: String] = [:]
    }

    /// `kept`: profiles removed on another Mac and kept here, with their spaces, favorites and settings as they are.
    /// `pictures`: what an earlier `Applied` had, for the pages and folders that show again.
    static func apply(_ items: [String: SyncItem], onto library: SyncLibrary, aliases: SyncAliases, kept: Set<UUID> = [],
                      unsent: Set<String> = [], gone: Set<String> = [], pictures: [String: String] = [:]) -> Applied {
        let keptNames = Set(kept.map { SyncName.profile(aliases.server($0)) })
        var held = waiting(items, unsent: unsent, kept: keptNames, gone: gone)
        let followed = library.choices.spaces ? strayFolders(around: unsent, in: items, held: held, kept: keptNames, gone: gone) : [:]
        held.subtract(followed.keys)
        let items = items.merging(followed) { $1 }.filter { !held.contains($0.key) }
        var spaces: [(UUID, SyncSpace)] = [], profiles: [(UUID, SyncProfile)] = [], pages: [(UUID, SyncPage)] = []
        var folders: [(UUID, SyncFolder)] = [], favorites: [(UUID, SyncFavorite)] = []
        var rules: SyncRules?, settings: SyncSettings?
        for (name, item) in items {
            let id = SyncName.id(name).map(aliases.local)
            switch item.body {
            case .space(let v): if let id { spaces.append((id, v)) }
            case .profile(let v): if let id { profiles.append((id, v)) }
            case .page(let v): if let id { pages.append((id, v)) }
            case .folder(let v): if let id { folders.append((id, v)) }
            case .favorite(let v): if let id { favorites.append((id, v)) }
            case .rules(let v): rules = v
            case .settings(let v): settings = v
            case .unknown, .removals, .openTabs, .extensions: break
            }
        }
        let old = library.contents
        var result = Applied(library: library, followed: followed)
        var directory = old.directory

        // Profiles: the first one's name and color, the others in their order.
        let headless = directory.headless
        profiles = SyncOrder.sorted(profiles, key: { $0.1.position }, id: { aliases.server($0.0) })
        let deleting = Set(directory.deleting.map(\.id))
        var listed: Set<UUID> = [Profile.defaultID]
        for (id, profile) in profiles where id != headless?.id && !deleting.contains(id) {
            if directory.profile(id) == nil { directory.add(name: profile.name ?? "", color: profile.color, icon: profile.icon, id: id) }
            directory.update(id, name: profile.name, color: profile.color, icon: profile.icon)
            listed.insert(id)
        }
        // A profile iCloud doesn't have stays, after the others.
        directory.arrange(profiles.map(\.0).filter(listed.contains))
        func profileHere(_ id: UUID) -> UUID {
            let local = aliases.local(id)
            return directory.profile(local) != nil && local != headless?.id ? local : Profile.defaultID
        }

        // Spaces in their order, then the ones only this Mac has (the AI Apps profile's) after them.
        spaces = SyncOrder.sorted(spaces, key: { $0.1.position }, id: { aliases.server($0.0) })
        let byID = Dictionary(old.spaces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let localOnly = old.spaces.filter { isLocalOnly(profile: old.directory.profileID(ofSpace: $0.id), in: old.directory) }
        var newSpaces: [SpaceInfo] = []
        for (id, record) in spaces where !localOnly.contains(where: { $0.id == id }) {
            var space = record.look
            space.id = id
            if let here = byID[id] {
                space.backgroundImage = here.backgroundImage
                space.importedFrom = here.importedFrom
                space.icon = keptIcon(record.look.icon, local: here.icon)
            }
            space.bookmarks = []
            space.folders = nil
            space.pinnedSplits = nil
            space.routedSites = nil
            newSpaces.append(space)
            // A space on a kept profile stays on it, unless iCloud puts it on another profile of its own.
            let current = old.directory.profileID(ofSpace: id), target = profileHere(record.profile)
            directory.assign(space: id, to: kept.contains(current) && (target == Profile.defaultID || kept.contains(target)) ? current : target)
        }
        let syncedSpaceIDs = Set(newSpaces.map(\.id))
        // Where what lost its space goes: the first space.
        let fallbackSpace = newSpaces.first?.id

        // Pages and folders into their spaces; what's in a folder goes where the folder is.
        let oldPages = Dictionary(old.spaces.flatMap(\.bookmarks).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let oldFolders = Dictionary(old.spaces.flatMap { $0.folders ?? [] }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // What waits leaves the library, and iCloud doesn't have its picture icon.
        for name in held {
            guard let id = SyncName.id(name).map(aliases.local) else { continue }
            result.pictures[name] = keptIcon(nil, local: oldPages[id]?.icon ?? oldFolders[id]?.icon) ?? pictures[name]
        }
        func spaceHere(_ id: UUID) -> UUID? {
            let local = aliases.local(id)
            return syncedSpaceIDs.contains(local) ? local : fallbackSpace
        }
        let decided = folderSpaces(Dictionary(folders.map { (aliases.server($0.0), $0.1) }, uniquingKeysWith: { a, _ in a }))
        var folderSpace: [UUID: UUID] = [:]
        for (id, folder) in folders { if let s = spaceHere(decided[aliases.server(id)] ?? folder.space) { folderSpace[id] = s } }
        var children: [UUID: [UUID?: [Child]]] = [:]
        var folderRecords: [UUID: SyncFolder] = [:]
        for (id, var folder) in folders {
            guard let s = folderSpace[id] else { continue }
            if oldFolders[id] == nil { folder.icon = folder.icon ?? pictures[SyncName.folder(aliases.server(id))] }
            folderRecords[id] = folder
            var parent = folder.parent.map(aliases.local)
            if let p = parent, folderSpace[p] != s || p == id { parent = nil }
            children[s, default: [:]][parent, default: []].append((folder.position, id, true))
        }
        for s in children.keys { cutLoops(&children[s, default: [:]]) }
        var pageRecords: [UUID: SyncPage] = [:]
        for (id, var page) in pages {
            if oldPages[id] == nil { page.icon = page.icon ?? pictures[SyncName.page(aliases.server(id))] }
            var space = spaceHere(page.space), parent = page.parent.map(aliases.local)
            if let p = parent, let folder = folderRecords[p], folder.live == nil { space = folderSpace[p] } else { parent = nil }
            guard let s = space else { continue }
            pageRecords[id] = page
            children[s, default: [:]][parent, default: []].append((page.position, id, false))
        }

        let splits = spaces.map { (space: $0.0, list: $0.1.splits.compactMap { mapped($0, aliases.local) }) }
        for i in newSpaces.indices {
            let s = newSpaces[i].id
            let (list, made) = built(children[s] ?? [:], folders: folderRecords, pages: pageRecords, oldFolders: oldFolders, oldPages: oldPages, aliases: aliases)
            // Its own splits, then other spaces' whose pages went where their folder is; `tidied` leaves out the rest.
            let tidy = Library.tidied(list, made, splits.filter { $0.space == s }.flatMap { $0.list } + splits.filter { $0.space != s }.flatMap { $0.list })
            newSpaces[i].bookmarks = tidy.bookmarks
            newSpaces[i].folders = tidy.folders.isEmpty ? nil : tidy.folders
            newSpaces[i].pinnedSplits = tidy.splits.isEmpty ? nil : tidy.splits
        }
        var contents = old
        // No space in iCloud at all: nothing here is taken away.
        contents.spaces = newSpaces.isEmpty ? old.spaces : newSpaces + localOnly

        // Favorites, each profile's in its order; the AI Apps profile's stay.
        favorites = SyncOrder.sorted(favorites, key: { $0.1.position }, id: { aliases.server($0.0) })
        let oldFavorites = Dictionary(old.favorites.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var newFavorites: [Bookmark] = []
        for (id, record) in favorites {
            newFavorites.append(Bookmark(id: id, url: record.url, title: record.title, icon: keptIcon(record.icon, local: oldFavorites[id]?.icon)))
            directory.assign(favorite: id, to: profileHere(record.profile))
        }
        let keptFavorites = old.favorites.filter { favorite in
            let profile = old.directory.profileID(ofFavorite: favorite.id)
            return profile == headless?.id || kept.contains(profile)
        }
        contents.favorites = newFavorites + keptFavorites
        let keptIDs = Set(keptFavorites.map(\.id))
        contents.favoriteSplits = profiles.flatMap { $0.1.favoriteSplits.compactMap { mapped($0, aliases.local) } }
            + old.favoriteSplits.filter { $0.ids.allSatisfy(keptIDs.contains) }

        // Site rules for the synced spaces; the AI Apps spaces' stay.
        if let rules {
            let here = Set(contents.spaces.map(\.id))
            var routes = rules.routes.rules
            for i in routes.indices { routes[i].spaceID = aliases.local(routes[i].spaceID) }
            let localOnlyIDs = Set(localOnly.map(\.id))
            contents.siteRoutes = routes.filter { here.contains($0.spaceID) } + old.siteRoutes.filter { localOnlyIDs.contains($0.spaceID) }
        }
        contents.directory = directory
        result.library.contents = contents

        // Preferences
        if let settings {
            for (key, entry) in settings.values {
                if key == SyncPreferences.searchEngineKey {
                    if case .string(let raw)? = entry.value, let engine = SearchEngine(rawValue: raw), engine != .fromExtension,
                       library.searchEngine != .fromExtension {
                        result.library.searchEngine = engine
                    }
                    continue
                }
                let local = SyncPreferences.renamed(key, aliases.local)
                let owner = SyncPreferences.owner(local)
                guard owner.carried, !(owner.profile.map(kept.contains) ?? false), !SyncPreferences.isTooBig(library.settings[local]) else { continue }
                result.library.settings[local] = entry.value
            }
        }
        SyncChoices.apply(items, onto: &result.library, old: library, aliases: aliases, kept: kept)
        return result
    }
}
