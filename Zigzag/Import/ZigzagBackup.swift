import AppKit
import UniformTypeIdentifiers

/// A Zigzag backup (File › Export Your Data…): one JSON file with spaces, pinned tabs, folders, splits, favorites,
/// bookmarks, profiles, site rules, and optionally open tabs, history and settings. Restored from File › Import, merged
/// into what's here without making copies. Never passwords, cookies or sign-ins.
struct ZigzagBackup {
    nonisolated static let formatName = "Zigzag Backup"
    nonisolated static let currentVersion = 1
    static let fileExtension = "zigzagbackup"
    static let contentType = UTType(exportedAs: "wang.zigao.zigzag.backup", conformingTo: .json)

    /// The most visits one profile's History carries: the newest ones, as many as a backup always took.
    nonisolated static let historyLimit = 5_000_000
    /// How many visits a backup is read a page at a time, so it can show progress and stop when cancelled.
    nonisolated static let historyPage = 20_000
    /// The largest file read as a backup: 2 GiB holds a profile's History at `historyLimit` (about 360 bytes a visit).
    nonisolated static let maxFileSize = 2 << 30

    var format = Self.formatName
    var version = Self.currentVersion
    var created = Date()
    var appVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var profiles: [ProfileInfo] = []
    var spaces: [SpaceInfo] = []
    /// Space ID to profile ID, for spaces not on the first profile.
    var spaceProfiles: [String: UUID] = [:]
    var favorites: [Bookmark] = []
    /// Favorite ID to profile ID, for favorites not the first profile's.
    var favoriteProfiles: [String: UUID] = [:]
    var favoriteSplits: [PinnedSplit] = []
    var siteRoutes: [SiteRoutes.Route] = []
    /// Image icons (`image:` names) and space pictures, by the name they're kept under.
    var pageIcons: [String: Data] = [:]
    var backgrounds: [String: Data] = [:]
    /// Each profile's bookmarks, of those that have any; nil in a backup from before they were carried.
    var bookmarks: [BookmarkStore.Stored.Profile]? = nil

    var openTabs: [SpaceTabs]? = nil
    var history: [ProfileHistory]? = nil
    var settings: Settings? = nil

    /// An empty backup, made anywhere: the damaged-file reader builds one off the main actor.
    nonisolated init() {}

    // The parts a backup is read and written off the main actor carry, so a long History is encoded there, never on the
    // window's thread (#839): what's saved is a value, not the library.
    nonisolated struct Page: Codable, Equatable {
        var url: URL
        var title: String
        var customTitle: String? = nil
    }

    /// One space's open tabs, top to bottom: each row a page, or a split's pages.
    nonisolated struct SpaceTabs: Codable, Equatable {
        var spaceID: UUID
        var rows: [[Page]]
    }

    nonisolated struct Visit: Codable, Equatable {
        var url: URL
        var title: String
        var count: Int
        var lastVisit: Date
    }

    nonisolated struct ProfileHistory: Codable {
        var profile: UUID
        var visits: [Visit]
    }

    nonisolated struct Settings: Codable, Equatable {
        var searchEngine: SearchEngine?
        var language: String?
        var values: [String: SettingValue] = [:]
    }

    nonisolated enum ReadError: Error, Equatable { case unreadable, newer, tooLarge }

    // MARK: Reading and writing

    static func isBackup(_ url: URL) -> Bool { url.pathExtension.lowercased() == fileExtension }

    /// Encodes the backup as JSON anywhere: `prepared` calls it on a task of its own, so a long History doesn't hold
    /// up the window (#839).
    nonisolated func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    nonisolated struct Decoded: Sendable {
        var backup: ZigzagBackup
        /// How many entries were malformed and left out, or sections unreadable, instead of rejecting the whole file
        /// (#838). Fields reset to their defaults, and a backup's own metadata, are repaired silently and not counted.
        var skippedEntries = 0
    }

    nonisolated static func decode(_ data: Data) -> Result<ZigzagBackup, ReadError> {
        decodeReporting(data).map(\.backup)
    }

    nonisolated static func decodeReporting(_ data: Data) -> Result<Decoded, ReadError> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? decoder.decode(Header.self, from: data), header.format == formatName else { return .failure(.unreadable) }
        guard header.version <= currentVersion else { return .failure(.newer) }
        // A sound backup reads in one go, without touching every entry.
        if var backup = try? decoder.decode(ZigzagBackup.self, from: data) {
            let skipped = backup.removeUnusableAddresses() + backup.removePicturesPastLimits()
            return .success(Decoded(backup: backup, skippedEntries: skipped))
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failure(.unreadable) }
        var reader = TolerantBackupReader(decoder: decoder)
        guard var backup = reader.read(object, format: header.format, version: header.version) else { return .failure(.unreadable) }
        let skipped = backup.removeUnusableAddresses() + backup.removePicturesPastLimits()
        return .success(Decoded(backup: backup, skippedEntries: reader.skipped + skipped))
    }

    /// Far more than any library holds: one icon per page given a picture, one background per space.
    nonisolated static let maxPageIcons = 5_000
    nonisolated static let maxBackgrounds = 500

    /// Leaves out pictures past the counts above, or larger than Zigzag reads: an icon over a picked one's limit, a
    /// background over the picture helper's (#823). Each is counted.
    nonisolated private mutating func removePicturesPastLimits() -> Int {
        func kept(_ pictures: [String: Data], count: Int, bytes: Int) -> [String: Data] {
            let fitting = pictures.filter { $0.value.count <= bytes }.sorted { $0.key < $1.key }.prefix(count)
            return Dictionary(uniqueKeysWithValues: fitting.map { ($0.key, $0.value) })
        }
        let before = pageIcons.count + backgrounds.count
        pageIcons = kept(pageIcons, count: Self.maxPageIcons, bytes: PageImageIcon.maxBytes)
        backgrounds = kept(backgrounds, count: Self.maxBackgrounds, bytes: PictureLimits.large.maxInputBytes)
        return before - pageIcons.count - backgrounds.count
    }

    /// Whether a pinned page or favorite can have this address: a web page, or what else a tab shows
    /// (Zigzag's own pages, an empty tab, a file), never a relative address or a script.
    nonisolated private static func canPin(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return BookmarkAddress.canBookmark(url) || !["http", "https", "javascript"].contains(scheme)
    }

    /// A `URL` decodes from any string, relative ones included. Pinned pages and favorites keep what `canPin` allows,
    /// open tabs and History web pages, as `BookmarkAddress.canBookmark` has it, and bookmarks those and the files an
    /// extension can bookmark; the rest is left out and counted (#838).
    nonisolated private mutating func removeUnusableAddresses() -> Int {
        var dropped = 0
        for index in spaces.indices {
            let before = spaces[index].bookmarks.count
            spaces[index].bookmarks.removeAll { !Self.canPin($0.url) }
            dropped += before - spaces[index].bookmarks.count
        }
        let favoritesBefore = favorites.count
        favorites.removeAll { !Self.canPin($0.url) }
        dropped += favoritesBefore - favorites.count
        for index in (bookmarks ?? []).indices {
            let unusable = (bookmarks?[index].tree.allPages ?? []).filter { page in
                page.url.map { !BookmarkAddress.canBookmark($0) && !$0.isFileURL } ?? false
            }.map(\.id)
            bookmarks?[index].tree.remove(unusable)
            dropped += unusable.count
        }
        if let openTabs {
            self.openTabs = openTabs.compactMap { space in
                var rows: [[Page]] = []
                for row in space.rows {
                    let pages = row.filter { BookmarkAddress.canBookmark($0.url) }
                    dropped += row.count - pages.count
                    if !pages.isEmpty { rows.append(pages) }
                }
                return rows.isEmpty ? nil : SpaceTabs(spaceID: space.spaceID, rows: rows)
            }
        }
        if let history {
            self.history = history.compactMap { profile in
                let visits = profile.visits.filter { BookmarkAddress.canBookmark($0.url) }
                dropped += profile.visits.count - visits.count
                return visits.isEmpty ? nil : ProfileHistory(profile: profile.profile, visits: visits)
            }
        }
        return dropped
    }

    nonisolated static func read(_ url: URL) -> Result<ZigzagBackup, ReadError> {
        readReporting(url).map(\.backup)
    }

    /// Reads and decodes the file where it's called; the Import window calls `load`, which does it off the main actor.
    nonisolated static func readReporting(_ url: URL, maxSize: Int = maxFileSize) -> Result<Decoded, ReadError> {
        let file = url.resolvingSymlinksInPath()
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else {
            return .failure(.unreadable)
        }
        // Sized before reading, so a huge file is never loaded; checked again in case it grew.
        guard (values.fileSize ?? 0) <= maxSize else { return .failure(.tooLarge) }
        guard let data = try? Data(contentsOf: file) else { return .failure(.unreadable) }
        guard data.count <= maxSize else { return .failure(.tooLarge) }
        return decodeReporting(data)
    }

    /// `readReporting` on a task of its own, so a large backup never holds up the window (#830).
    static func load(_ url: URL) async -> Result<Decoded, ReadError> {
        await Task.detached(priority: .userInitiated) { readReporting(url) }.value
    }

    /// Reading a damaged backup entry by entry: what is sound is kept, and malformed entries are counted and left
    /// out instead of failing the whole file (#838).
    nonisolated private struct TolerantBackupReader {
        let decoder: JSONDecoder
        var skipped = 0

        /// Sections `encoded()` always writes. Missing or null ones count as skipped; optional bookmarks, open tabs,
        /// History and settings may be left out and do not. A header with no section key at all is not a backup.
        private static let requiredSections = ["profiles", "spaces", "spaceProfiles", "favorites", "favoriteProfiles",
                                               "favoriteSplits", "siteRoutes", "pageIcons", "backgrounds"]
        private static let contentSections = Set(requiredSections + ["bookmarks", "openTabs", "history", "settings"])

        func decodeValue<T: Decodable>(_ type: T.Type, from object: Any?) -> T? {
            guard let object, !(object is NSNull) else { return nil }
            return Self.decode(type, from: object, decoder: decoder)
        }

        private static func decode<T: Decodable>(_ type: T.Type, from object: Any, decoder: JSONDecoder) -> T? {
            guard JSONSerialization.isValidJSONObject(object) || object is String || object is NSNumber else { return nil }
            guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]) else { return nil }
            return try? decoder.decode(type, from: data)
        }

        mutating func array<T: Decodable>(_ type: T.Type, from raw: Any?, sanitize: ((inout [String: Any]) -> Int)? = nil) -> [T] {
            guard let raw, !(raw is NSNull) else { return [] }
            guard let values = raw as? [Any] else { skipped += 1; return [] }
            if let all = decodeValue([T].self, from: values) { return all }
            var result: [T] = []
            for item in values {
                if let value = decodeValue(T.self, from: item) { result.append(value); continue }
                if var dict = item as? [String: Any], let sanitize {
                    let removed = sanitize(&dict)
                    if let value = decodeValue(T.self, from: dict) {
                        result.append(value); skipped += removed; continue
                    }
                }
                skipped += 1
            }
            return result
        }

        mutating func dictionary<T: Decodable>(_ type: T.Type, from raw: Any?) -> [String: T] {
            guard let raw, !(raw is NSNull) else { return [:] }
            guard let dict = raw as? [String: Any] else { skipped += 1; return [:] }
            var result: [String: T] = [:]
            for (key, value) in dict {
                if let decoded = decodeValue(T.self, from: value) { result[key] = decoded } else { skipped += 1 }
            }
            return result
        }

        private static func isMissing(_ value: Any?) -> Bool {
            guard let value else { return true }
            return value is NSNull
        }

        mutating func read(_ object: [String: Any], format: String, version: Int) -> ZigzagBackup? {
            guard object.keys.contains(where: { Self.contentSections.contains($0) }) else { return nil }
            for key in Self.requiredSections where Self.isMissing(object[key]) { skipped += 1 }
            var backup = ZigzagBackup()
            backup.format = format
            backup.version = version
            // Stamps and the app version are metadata, not entries: unreadable ones take defaults without a count.
            backup.created = decodeValue(Date.self, from: object["created"]) ?? Date()
            backup.appVersion = object["appVersion"] as? String
            let decoder = self.decoder
            backup.profiles = array(ProfileInfo.self, from: object["profiles"]) { Self.sanitizeProfile(&$0, decoder: decoder) }
            backup.spaces = array(SpaceInfo.self, from: object["spaces"]) { Self.sanitizeSpace(&$0, decoder: decoder) }
            backup.spaceProfiles = dictionary(UUID.self, from: object["spaceProfiles"])
            backup.favorites = array(Bookmark.self, from: object["favorites"])
            backup.favoriteProfiles = dictionary(UUID.self, from: object["favoriteProfiles"])
            backup.favoriteSplits = array(PinnedSplit.self, from: object["favoriteSplits"])
            backup.siteRoutes = array(SiteRoutes.Route.self, from: object["siteRoutes"]) { Self.sanitizeRoute(&$0) }
            backup.pageIcons = dictionary(Data.self, from: object["pageIcons"])
            backup.backgrounds = dictionary(Data.self, from: object["backgrounds"])
            if !Self.isMissing(object["bookmarks"]) {
                backup.bookmarks = array(BookmarkStore.Stored.Profile.self, from: object["bookmarks"]) { Self.sanitizeBookmarks(&$0, decoder: decoder) }
            }
            backup.openTabs = readOpenTabs(from: object["openTabs"])
            backup.history = readHistory(from: object["history"])
            backup.settings = readSettings(from: object["settings"])
            return backup
        }

        private mutating func readOpenTabs(from raw: Any?) -> [SpaceTabs]? {
            guard let raw, !(raw is NSNull) else { return nil }
            guard let values = raw as? [Any] else { skipped += 1; return [] }
            if let all = decodeValue([SpaceTabs].self, from: values) { return all }
            var result: [SpaceTabs] = []
            for item in values {
                guard let dict = item as? [String: Any], let spaceID = decodeValue(UUID.self, from: dict["spaceID"]) else { skipped += 1; continue }
                guard let rawRows = dict["rows"] as? [Any] else { skipped += 1; continue }
                var rows: [[Page]] = []
                for row in rawRows {
                    guard let rawPages = row as? [Any] else { skipped += 1; continue }
                    var pages: [Page] = []
                    if let all = decodeValue([Page].self, from: rawPages) { pages = all } else {
                        for page in rawPages {
                            if let value = decodeValue(Page.self, from: page) { pages.append(value) } else { skipped += 1 }
                        }
                    }
                    if !pages.isEmpty { rows.append(pages) }
                }
                result.append(SpaceTabs(spaceID: spaceID, rows: rows))
            }
            return result
        }

        private mutating func readHistory(from raw: Any?) -> [ProfileHistory]? {
            guard let raw, !(raw is NSNull) else { return nil }
            guard let values = raw as? [Any] else { skipped += 1; return [] }
            if let all = decodeValue([ProfileHistory].self, from: values) { return all }
            var result: [ProfileHistory] = []
            for item in values {
                if let whole = decodeValue(ProfileHistory.self, from: item) {
                    result.append(whole)
                    continue
                }
                guard let dict = item as? [String: Any], let profile = decodeValue(UUID.self, from: dict["profile"]) else { skipped += 1; continue }
                guard let rawVisits = dict["visits"] as? [Any] else { skipped += 1; continue }
                var visits: [Visit] = []
                if let all = decodeValue([Visit].self, from: rawVisits) { visits = all } else {
                    for visit in rawVisits {
                        if let value = decodeValue(Visit.self, from: visit) { visits.append(value) } else { skipped += 1 }
                    }
                }
                result.append(ProfileHistory(profile: profile, visits: visits))
            }
            return result
        }

        private mutating func readSettings(from raw: Any?) -> Settings? {
            guard let raw, !(raw is NSNull) else { return nil }
            if let settings = decodeValue(Settings.self, from: raw) { return settings }
            guard var dict = raw as? [String: Any] else { skipped += 1; return nil }
            var removed = 0
            // An unknown string engine or language reads as SearchEngine/optional tolerant decoders allow; only a
            // non-string value is reset, and the settings entry stays, so neither counts as a skipped entry.
            if let engine = dict["searchEngine"] {
                if engine is NSNull { dict.removeValue(forKey: "searchEngine") }
                else if !(engine is String) { dict.removeValue(forKey: "searchEngine") }
            }
            if let language = dict["language"] {
                if language is NSNull { dict.removeValue(forKey: "language") }
                else if !(language is String) { dict.removeValue(forKey: "language") }
            }
            // Bad preference values are dropped and counted; a missing or null map becomes the empty default.
            if let values = dict["values"] {
                if values is NSNull { dict["values"] = [String: Any]() }
                else if let entries = values as? [String: Any] {
                    var good: [String: Any] = [:]
                    for (key, value) in entries {
                        if Self.decode(SettingValue.self, from: value, decoder: decoder) != nil { good[key] = value } else { removed += 1 }
                    }
                    dict["values"] = good
                } else { dict["values"] = [String: Any](); removed += 1 }
            } else {
                dict["values"] = [String: Any]()
            }
            let settings = Self.decode(Settings.self, from: dict, decoder: decoder)
            if settings == nil { skipped += 1; return nil }
            skipped += removed
            return settings
        }

        /// Resets a profile's unreadable fields to defaults and keeps the profile, so it counts no skipped entry; an
        /// unknown color string is already read as graphite by `SpaceColor`.
        private static func sanitizeProfile(_ dict: inout [String: Any], decoder: JSONDecoder) -> Int {
            if let color = dict["color"] {
                if color is NSNull { dict.removeValue(forKey: "color") }
                else if !(color is String) { dict.removeValue(forKey: "color") }
            }
            if let icon = dict["icon"], !(icon is String) { dict.removeValue(forKey: "icon") }
            if let created = dict["created"] {
                if created is NSNull { dict.removeValue(forKey: "created") }
                else if Self.decode(Date.self, from: created, decoder: decoder) == nil { dict.removeValue(forKey: "created") }
            }
            return 0
        }

        private static func sanitizeSpace(_ dict: inout [String: Any], decoder: JSONDecoder) -> Int {
            var removed = 0
            removed += filterArray(Bookmark.self, in: &dict, key: "bookmarks", decoder: decoder)
            removed += filterArray(BookmarkFolder.self, in: &dict, key: "folders", decoder: decoder)
            removed += filterArray(PinnedSplit.self, in: &dict, key: "pinnedSplits", decoder: decoder)
            return removed
        }

        private static func sanitizeBookmarks(_ dict: inout [String: Any], decoder: JSONDecoder) -> Int {
            guard var tree = dict["tree"] as? [String: Any] else { return 0 }
            let removed = filterArray(BookmarkItem.self, in: &tree, key: "items", decoder: decoder)
            dict["tree"] = tree
            return removed
        }

        private static func filterArray<T: Decodable>(_ type: T.Type, in dict: inout [String: Any], key: String, decoder: JSONDecoder) -> Int {
            guard let value = dict[key] else { return 0 }
            if value is NSNull { dict.removeValue(forKey: key); return 0 }
            guard let items = value as? [Any] else { dict.removeValue(forKey: key); return 1 }
            var good: [Any] = []
            var removed = 0
            for item in items {
                if Self.decode(T.self, from: item, decoder: decoder) != nil { good.append(item) } else { removed += 1 }
            }
            dict[key] = good
            return removed
        }

        /// Resets an unknown or missing match to the rule's own default and keeps the rule, so it counts no skipped
        /// entry.
        private static func sanitizeRoute(_ dict: inout [String: Any]) -> Int {
            if let match = dict["match"] {
                if (match as? String).flatMap(SiteRoutes.Match.init(rawValue:)) == nil {
                    dict["match"] = SiteRoutes.Match.domain.rawValue
                }
            } else {
                dict["match"] = SiteRoutes.Match.domain.rawValue
            }
            return 0
        }
    }

    // MARK: Making one

    /// What a backup is made of here, read on the main actor: the library, bookmarks, settings and tabs, and only the
    /// *names* of the pictures and the profiles whose History it carries. `prepared` reads those and encodes it off the
    /// main actor, so what makes exporting a long History slow never holds up the window (#839).
    nonisolated struct Draft: Sendable {
        var backup: ZigzagBackup
        /// Image icon names, as `PageImageIcon.name(of:)` gives them.
        var icons: [String] = []
        /// Space background file names.
        var backgrounds: [String] = []
        /// Profiles whose History the backup carries, in the order it carries them.
        var profiles: [UUID] = []
        var iconFolder: URL
        var backgroundFolder: URL
    }

    /// How making a backup is getting on, for the notice over the page.
    nonisolated enum Stage: Sendable, Equatable {
        /// Reading History: this many visits so far.
        case history(visits: Int)
        /// Encoding the backup as JSON.
        case encoding
    }

    /// Everything a backup is made of that can be read at once: the library, bookmarks, settings, open tabs, and the
    /// names of the pictures it carries. `pagesOnly` leaves out bookmarks, settings and pictures entirely, for the
    /// bookmarks file.
    static func draft(library: Library = .shared, managers: [TabManager], openTabs: Bool, history: Bool, pagesOnly: Bool = false,
                      defaults: UserDefaults = .standard, iconFolder: URL = PageImageIcon.folder,
                      backgroundFolder: URL = SpaceBackground.folder) -> Draft {
        var backup = ZigzagBackup()
        let contents = library.contents
        backup.profiles = contents.directory.all
        backup.spaces = contents.spaces
        for space in contents.spaces where contents.directory.profileID(ofSpace: space.id) != Profile.defaultID {
            backup.spaceProfiles[space.id.uuidString] = contents.directory.profileID(ofSpace: space.id)
        }
        backup.favorites = contents.favorites
        for favorite in contents.favorites where contents.directory.profileID(ofFavorite: favorite.id) != Profile.defaultID {
            backup.favoriteProfiles[favorite.id.uuidString] = contents.directory.profileID(ofFavorite: favorite.id)
        }
        backup.favoriteSplits = contents.favoriteSplits
        backup.siteRoutes = contents.siteRoutes
        if openTabs { backup.openTabs = Self.openTabs(of: managers, spaces: contents.spaces.map(\.id)) }
        var draft = Draft(backup: backup, iconFolder: iconFolder, backgroundFolder: backgroundFolder)
        guard !pagesOnly else { return draft }

        backup.bookmarks = contents.directory.all.map { BookmarkStore.Stored.Profile(profile: $0.id, tree: BookmarkStore.shared.tree($0.id)) }
            .filter { $0.tree.count > 0 }
        var icons = contents.favorites.compactMap(\.icon) + contents.spaces.flatMap { $0.bookmarks.compactMap(\.icon) + [$0.icon].compactMap { $0 } }
        backup.settings = settings(from: defaults, profiles: Set(contents.directory.all.map(\.id)))
        backup.settings?.searchEngine = library.searchEngine
        backup.settings?.language = AppLanguage.chosen
        if case .dictionary(let sites)? = backup.settings?.values["SiteIcons"] {
            icons += sites.values.compactMap { if case .string(let icon) = $0 { icon } else { nil } }
        }
        var seen: Set<String> = []
        for icon in icons {
            guard let name = PageImageIcon.name(of: icon), seen.insert(name).inserted else { continue }
            draft.icons.append(name)
        }
        var backgrounds: Set<String> = []
        for name in contents.spaces.compactMap(\.backgroundImage) where backgrounds.insert(name).inserted {
            guard !name.contains("/") else { continue }
            draft.backgrounds.append(name)
        }
        if history {
            backup.history = []
            draft.profiles = contents.directory.all.map(\.id)
        }
        draft.backup = backup
        return draft
    }

    /// What's here now, pictures and History and all, read where it's called. Tests and the backup kept before a
    /// sync use it; exporting reads `draft` and then `prepared`, off the main actor (#839).
    static func make(library: Library = .shared, managers: [TabManager], openTabs: Bool, history: Bool, pagesOnly: Bool = false, defaults: UserDefaults = .standard,
                     iconFolder: URL = PageImageIcon.folder, backgroundFolder: URL = SpaceBackground.folder) -> ZigzagBackup {
        var made = ZigzagBackup.draft(library: library, managers: managers, openTabs: openTabs, history: history, pagesOnly: pagesOnly,
                                     defaults: defaults, iconFolder: iconFolder, backgroundFolder: backgroundFolder)
        guard !pagesOnly else { return made.backup }
        made.backup.pageIcons = pictures(made.icons, in: iconFolder)
        made.backup.backgrounds = pictures(made.backgrounds, in: backgroundFolder)
        if history {
            made.backup.history = made.profiles.map { profile in
                let visits = Profiles.shared.profile(profile).history.page(limit: Self.historyLimit)
                return ProfileHistory(profile: profile, visits: visits.map { Visit(url: $0.url, title: $0.title, count: $0.visitCount, lastVisit: $0.lastVisit) })
            }.filter { !$0.visits.isEmpty }
        }
        return made.backup
    }

    /// Reads the draft's pictures and History and encodes the backup: what takes seconds on a long History happens here,
    /// on whatever task calls it, reporting `progress` and stopping with `CancellationError` when that task is cancelled.
    nonisolated static func prepared(_ draft: Draft, histories: [HistoryStore],
                                     progress: @Sendable (Stage) -> Void = { _ in }) throws -> Data {
        var backup = draft.backup
        backup.pageIcons = pictures(draft.icons, in: draft.iconFolder)
        backup.backgrounds = pictures(draft.backgrounds, in: draft.backgroundFolder)
        // History went in as an empty list, to be filled here, so an empty one stays `[]` as it always was.
        if !draft.profiles.isEmpty {
            backup.history = draft.profiles.compactMap { profile -> ProfileHistory? in
                guard let store = histories.first(where: { $0.profile == profile }) else { return nil }
                let visits = store.exportedVisits(limit: Self.historyLimit, page: Self.historyPage,
                                                  progress: { progress(.history(visits: $0)) })
                guard !visits.isEmpty else { return nil }
                return ProfileHistory(profile: profile, visits: visits.map { Visit(url: $0.url, title: $0.title, count: $0.visitCount, lastVisit: $0.lastVisit) })
            }
        }
        try Task.checkCancellation()
        progress(.encoding)
        return try backup.encoded()
    }

    /// The pictures named, read from `folder`; a name that tries to leave it, or a file that can't be read, is left out.
    nonisolated static func pictures(_ names: [String], in folder: URL) -> [String: Data] {
        var pictures: [String: Data] = [:]
        for name in names {
            guard !name.contains("/"), name != ".", name != ".." else { continue }
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { continue }
            pictures[name] = data
        }
        return pictures
    }

    /// Every everyday window's open tabs (not pinned pages or favorites), each space's in order, split pages in one row.
    /// Windows sharing tabs are read once; private windows never.
    static func openTabs(of managers: [TabManager], spaces: [UUID]) -> [SpaceTabs] {
        var seen: Set<ObjectIdentifier> = []
        let windows = managers.filter { !$0.isPrivate && seen.insert(ObjectIdentifier($0.store)).inserted }
        var result: [SpaceTabs] = []
        for spaceID in spaces {
            var rows: [[Page]] = []
            var placed: Set<UUID> = []
            for manager in windows {
                let tabs = manager.tabs(in: spaceID)
                let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for tab in tabs where !placed.contains(tab.id) && !tab.isPrivate {
                    let group = manager.splits.first { $0.contains(tab.id) }.map { $0.ids.compactMap { byID[$0] } } ?? [tab]
                    placed.formUnion(group.map(\.id))
                    let pages = group.compactMap { tab -> Page? in
                        guard let url = tab.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
                        return Page(url: url, title: tab.title, customTitle: tab.customTitle)
                    }
                    if !pages.isEmpty { rows.append(pages) }
                }
            }
            if !rows.isEmpty { result.append(SpaceTabs(spaceID: spaceID, rows: rows)) }
        }
        return result
    }

    // MARK: Settings

    /// Preferences a backup carries: choices made in Settings and per site. Never passwords, sign-ins, keys or
    /// anything that lets other apps in (AI apps, AppleScript, trusted certificates), and never counters or one-time
    /// notes. Per-profile ones (`ProfileKey`) carry the profile's ID after a dot.
    static let settingKeys: Set<String> = [
        // General
        "AskBeforeQuitting", "LaunchChoice", "DownloadsAskWhere", "BetaUpdates", "SUAutomaticallyUpdate", "FormsAutofill",
        "NewSpacesGetOwnProfile", "OpensExternalLinksInMini", "CaptureMode", "CardFinish",
        // Look
        "borderlessPage", "addressBarPlace", "addressAbovePage", "sidebarOnRight", "sidebarDoubleClickNewTab", "SidebarSize", "SidebarSizePercent",
        "LargeSpaceNames", "FavoritesPerRow", "PinnedTabsAsTiles", "ShortFloatingSidebar", "SidebarClosedForm", "ShowBookmarksBar", "ShowLinkAddressOnHover", "DefaultZoom", "ReduceMotion",
        "DarkPages", "DarkPagesPureBlack", "PDFDarkPictures", "EdgeSidebar", "EdgeSidebarOnlyOnItsSpace", "DockIconFollowsSpace",
        SpaceHeaderView.shownKey, TabListOptions.labelKey, TabListOptions.newTabKey, AddressOptions.fullKey, AddressOptions.wideKey, AddressOptions.starKey,
        EmptyPageOptions.searchKey,
        // Tabs and windows
        TabSleep.afterKey, WheelGlide.key, TouchPinch.key, PaneStrips.key, MiniChromeAutohide.key, MiniPlayer.docksKey,
        "ControlTabOrder", "VimKeys", "NestsOpenedLinks", "WindowsShareTabs", "ArchiveTabsAfter", "SleepsBusyTabs", "NewTabPlace", "NewTabPlaceOtherwise",
        "PictureInPictureFollowsTabs", "PictureInPictureWhenLeaving", "FullScreenFills", "SwipeBetweenPages", "OffersToPinWanderedPage",
        "CommandBarPosition", "InPageMini", "LinkPreviewPresentation", "LinkPreviewActivation.popover", "LinkPreviewActivation.inPageMini",
        "LinkPreviewActivation.standaloneMini", "ShortcutOverrides", "SearchSuggestions", "CommandBarSources", "CustomSearchTemplate", "SiteSearches", "LearnedSiteSearches", "BuiltInSiteSearches", "pdfTwoPages",
        // Privacy
        "BlockAdsAndTrackers", "AdsAllowedSites", "ProtectsIPFromWebRTC", "JavaScriptAllowed", "JavaScriptOnSites", "JavaScriptOffSites",
        "CookieBanners", "CookieBannersHandledSites", "CookieBannersLeftSites", "SiteAsksBeforeDownloads", "PinsInPrivateWindows",
        // Translation and Reader
        "TranslateInto", "TranslateOffers", "TranslateAlways", "TranslateNever", "TranslateNeverSites",
        "ReaderFace", "ReaderSize", "ReaderTheme", "ReaderWidth",
        // Per site
        "SiteBoosts", "ZoomLevels", "DarkPagesOnSites", "DarkPagesOffSites", "DarkPagesForcedSites", "SitePermissions", "SitePermissionActions",
        "SitePermissionTemporary",
        "UserAgentSites", "KeepAwakeSites", "FullScreenPageSites", "FullScreenScreenSites", "SiteIcons",
        // Developer
        "DeveloperTools", "DeveloperToolsInBar", "DeveloperPageSizes", "DevelopmentSites",
    ]

    /// Per-profile choices a backup carries.
    static let profileSettingKeys: Set<ProfileKey> = [.extensionsOffSites, .sitePermissions, .sitePermissionActions, .sitePermissionTemporary, .offersToSavePasswords, .fillsPasswords, .keptCookieSites, .clearsCookiesOnQuit]

    /// Whether `key` is a setting a backup carries, and whose: nil for Zigzag's own, a profile's ID for a profile's.
    static func settingOwner(_ key: String) -> (carried: Bool, profile: UUID?) {
        if settingKeys.contains(key) { return (true, nil) }
        for profileKey in profileSettingKeys {
            if key == profileKey.rawValue { return (true, nil) }
            let prefix = profileKey.rawValue + "."
            if key.hasPrefix(prefix), let id = UUID(uuidString: String(key.dropFirst(prefix.count))) { return (true, id) }
        }
        return (false, nil)
    }

    /// The carried settings set in `defaults`, of these profiles.
    static func settings(from defaults: UserDefaults, profiles: Set<UUID>) -> Settings {
        var values: [String: SettingValue] = [:]
        for (key, value) in defaults.dictionaryRepresentation() {
            let owner = settingOwner(key)
            guard owner.carried, owner.profile.map(profiles.contains) ?? true, let setting = SettingValue(value) else { continue }
            values[key] = setting
        }
        return Settings(values: values)
    }

    /// Writes the carried settings into `defaults`; ones for a profile that isn't here are left out. Returns how many.
    @discardableResult
    static func apply(_ settings: Settings, to defaults: UserDefaults, profiles: Set<UUID>, icons: [String: String] = [:]) -> Int {
        var count = 0
        var appliedTemporary = false
        let temporaryKey = ProfileKey.sitePermissionTemporary.rawValue
        for (key, value) in settings.values {
            let owner = settingOwner(key)
            guard owner.carried, owner.profile.map(profiles.contains) ?? true else { continue }
            var value = value
            if key == "SiteIcons", case .dictionary(let sites) = value { value = .dictionary(remapped(sites, icons: icons)) }
            defaults.set(value.object, forKey: key)
            if key == temporaryKey || key.hasPrefix(temporaryKey + ".") { appliedTemporary = true }
            count += 1
        }
        if appliedTemporary { SitePermissions.rescheduleTemporaryExpiry() }
        return count
    }

    /// Site icons with their image icons renamed as restored; ones that didn't come back are left out.
    private static func remapped(_ sites: [String: SettingValue], icons: [String: String]) -> [String: SettingValue] {
        sites.compactMapValues { value in
            guard case .string(let icon) = value, PageImageIcon.isImage(icon) else { return value }
            return icons[icon].map(SettingValue.string)
        }
    }

    /// Whether the backup's settings differ from these.
    func settingsDiffer(from defaults: UserDefaults, searchEngine: SearchEngine) -> Bool {
        guard let settings, !settings.values.isEmpty || settings.searchEngine != nil else { return false }
        if let engine = settings.searchEngine, engine != searchEngine { return true }
        return settings.values.contains { key, value in defaults.object(forKey: key).flatMap(SettingValue.init) != value }
    }
}

/// Written and read anywhere (a backup is a value), so a long History is encoded and decoded off the main actor (#839,
/// #830); what it names is merged into the library on the main actor.
nonisolated extension ZigzagBackup: Encodable {}
nonisolated extension ZigzagBackup: Decodable {}

/// A preference value as JSON: what `UserDefaults` holds. Data and dates are tagged, the rest is plain JSON.
nonisolated indirect enum SettingValue: Codable, Equatable, Sendable {
    case bool(Bool), int(Int), double(Double), string(String), data(Data), date(Date)
    case array([SettingValue]), dictionary([String: SettingValue])

    init?(_ object: Any) {
        switch object {
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { self = .bool(number.boolValue) }
            // JSON has no 2.0, only 2: a whole number is an Int before and after it.
            else if CFNumberIsFloatType(number) { self = Int(exactly: number.doubleValue).map(Self.int) ?? .double(number.doubleValue) }
            else { self = .int(number.intValue) }
        case let string as String: self = .string(string)
        case let data as Data: self = .data(data)
        case let date as Date: self = .date(date)
        case let array as [Any]:
            let values = array.compactMap(SettingValue.init)
            guard values.count == array.count else { return nil }
            self = .array(values)
        case let dictionary as [String: Any]:
            let values = dictionary.compactMapValues(SettingValue.init)
            guard values.count == dictionary.count else { return nil }
            self = .dictionary(values)
        default: return nil
        }
    }

    var object: Any {
        switch self {
        case .bool(let value): value
        case .int(let value): value
        case .double(let value): value
        case .string(let value): value
        case .data(let value): value
        case .date(let value): value
        case .array(let values): values.map(\.object)
        case .dictionary(let values): values.mapValues(\.object)
        }
    }

    private enum Tag: String, CodingKey { case data = "$data", date = "$date" }

    init(from decoder: Decoder) throws {
        if let tagged = try? decoder.container(keyedBy: Tag.self), tagged.allKeys.count == 1 {
            if let data = try? tagged.decode(Data.self, forKey: .data) { self = .data(data); return }
            if let date = try? tagged.decode(Date.self, forKey: .date) { self = .date(date); return }
        }
        let single = try decoder.singleValueContainer()
        if let value = try? single.decode(Bool.self) { self = .bool(value) }
        else if let value = try? single.decode(Int.self) { self = .int(value) }
        else if let value = try? single.decode(Double.self) { self = .double(value) }
        else if let value = try? single.decode(String.self) { self = .string(value) }
        else if let value = try? single.decode([SettingValue].self) { self = .array(value) }
        else { self = .dictionary(try single.decode([String: SettingValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .data(let value):
            var c = encoder.container(keyedBy: Tag.self)
            try c.encode(value, forKey: .data)
        case .date(let value):
            var c = encoder.container(keyedBy: Tag.self)
            try c.encode(value, forKey: .date)
        default:
            var c = encoder.singleValueContainer()
            switch self {
            case .bool(let value): try c.encode(value)
            case .int(let value): try c.encode(value)
            case .double(let value): try c.encode(value)
            case .string(let value): try c.encode(value)
            case .array(let values): try c.encode(values)
            case .dictionary(let values): try c.encode(values)
            case .data, .date: break
            }
        }
    }
}
