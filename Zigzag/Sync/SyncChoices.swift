import Foundation

/// What this Mac syncs: Settings › General › Sync with iCloud › What syncs (#595). This Mac's own, never synced. What
/// always synced starts on; open tabs and extensions start off, so nobody's sync changes until they turn them on.
struct SyncChoices: Equatable {
    var spaces = true
    var favorites = true
    var settings = true
    var openTabs = false
    var extensions = false

    enum Kind: String, CaseIterable {
        case spaces, favorites, settings, openTabs, extensions

        /// Where this Mac keeps the switch.
        var key: String {
            switch self {
            case .spaces: "SyncWithICloudSpaces"
            case .favorites: "SyncWithICloudFavorites"
            case .settings: "SyncWithICloudSettings"
            case .openTabs: "SyncWithICloudOpenTabs"
            case .extensions: "SyncWithICloudExtensions"
            }
        }

        var standard: Bool { SyncChoices()[self] }
    }

    subscript(kind: Kind) -> Bool {
        get {
            switch kind {
            case .spaces: spaces
            case .favorites: favorites
            case .settings: settings
            case .openTabs: openTabs
            case .extensions: extensions
            }
        }
        set {
            switch kind {
            case .spaces: spaces = newValue
            case .favorites: favorites = newValue
            case .settings: settings = newValue
            case .openTabs: openTabs = newValue
            case .extensions: extensions = newValue
            }
        }
    }

    /// A tab list belongs to a space: open tabs sync only with spaces.
    var syncsOpenTabs: Bool { openTabs && spaces }
    /// Profiles travel with spaces or favorites.
    var syncsProfiles: Bool { spaces || favorites }

    static func read(from defaults: UserDefaults = .standard) -> SyncChoices {
        var choices = SyncChoices()
        for kind in Kind.allCases { choices[kind] = defaults.object(forKey: kind.key) as? Bool ?? kind.standard }
        return choices
    }

    static func write(_ kind: Kind, _ on: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: kind.key)
    }

    // MARK: Into the records

    /// After the library's records are made: the open tabs and extensions, and each kind turned off as iCloud has it,
    /// so nothing of it goes up from here and nothing of it is removed.
    static func export(_ library: SyncLibrary, previous: [String: SyncItem], aliases: SyncAliases, kept: Set<UUID>, now: Date,
                       into items: inout [String: SyncItem]) {
        let choices = library.choices
        SyncOpenTabs.export(choices.syncsOpenTabs ? library.openTabs : nil, previous: previous, aliases: aliases, now: now, into: &items)
        SyncExtensions.export(choices.extensions ? library.extensions : nil, previous: previous, aliases: aliases, kept: kept, now: now, into: &items)
        func asBefore(_ belongs: (String) -> Bool) {
            for name in items.keys where belongs(name) { items[name] = nil }
            for (name, item) in previous where belongs(name) { items[name] = item }
        }
        func prefixed(_ kinds: [String]) -> (String) -> Bool { { name in kinds.contains(String(name.prefix { $0 != "." })) } }
        if !choices.spaces { asBefore { prefixed(["space", "page", "folder"])($0) || $0 == SyncName.rules } }
        if !choices.favorites { asBefore(prefixed(["favorite"])) }
        if !choices.settings { asBefore { $0 == SyncName.settings } }
        if !choices.syncsProfiles {
            asBefore(prefixed(["profile"]))
        } else if !choices.favorites {
            // A profile's favorites' splits are favorites: as iCloud has them.
            for (name, item) in items where name.hasPrefix("profile.") {
                guard case .profile(var profile) = item.body else { continue }
                profile.favoriteSplits = if case .profile(let earlier)? = previous[name]?.body { earlier.favoriteSplits } else { [] }
                items[name] = SyncItem(.profile(profile), modified: item.modified)
            }
        }
    }

    // MARK: Into the library

    /// After the records are laid out: each kind turned off stays as it is here, and the open tabs and extensions are
    /// laid over this Mac's.
    static func apply(_ items: [String: SyncItem], onto library: inout SyncLibrary, old: SyncLibrary, aliases: SyncAliases, kept: Set<UUID>) {
        let choices = old.choices
        var contents = library.contents
        let before = old.contents
        if !choices.spaces {
            contents.spaces = before.spaces
            contents.siteRoutes = before.siteRoutes
        }
        if !choices.favorites {
            contents.favorites = before.favorites
            contents.favoriteSplits = before.favoriteSplits
        }
        if !choices.syncsProfiles {
            contents.directory = before.directory
        } else if !choices.spaces || !choices.favorites {
            var assignments = contents.directory.assignments
            if !choices.spaces { assignments.spaces = before.directory.assignments.spaces }
            if !choices.favorites { assignments.favorites = before.directory.assignments.favorites }
            contents.directory.restore(assignments: assignments)
        }
        library.contents = contents
        if !choices.settings {
            library.settings = old.settings
            library.searchEngine = old.searchEngine
        }
        // Off, they stay as they are here.
        // A space that came with these records brings its tabs at once.
        let tabs = old.openTabs.map { tabs in
            var tabs = tabs
            for space in contents.spaces where tabs.spaces[space.id] == nil
                && !SyncMapping.isLocalOnly(profile: contents.directory.profileID(ofSpace: space.id), in: contents.directory) {
                tabs.spaces[space.id] = []
            }
            return tabs
        }
        library.openTabs = choices.syncsOpenTabs ? tabs.map { SyncOpenTabs.lay(items, onto: $0, aliases: aliases) } : old.openTabs
        library.extensions = choices.extensions
            ? old.extensions.map { SyncExtensions.lay(items, onto: $0, aliases: aliases, kept: kept, directory: contents.directory) } : old.extensions
    }
}

extension SyncSession {
    /// A kind turned on again under What syncs: merged as a first sync is. Nothing is removed, what's in both takes
    /// iCloud's version and what's only here is added, except what another Mac removed meanwhile, which goes here too.
    /// The open tabs and extensions are unions already: laid out, they bring in what's new.
    func kindTurnedOn() {
        guard !isClosed, state.merged else { return }
        let shown = state.base.filter { !state.heldNames.contains($0.key) }
        let merge = SyncMerge.merge(local: host.read(), server: shown, previous: state.aliases, now: editedNow())
        var items = merge.items
        for name in items.keys where shown[name] == nil {
            guard let id = SyncName.id(name) else { continue }
            // Under the ID it was matched to: what's gone from iCloud has no match in this merge.
            let serverName = "\(name.prefix { $0 != "." }).\(state.aliases.server(id).uuidString)"
            if state.removed[serverName] != nil || state.removed[name] != nil { items[name] = nil }
        }
        let matches = merge.matches(keeping: state.aliases)
        updateState { $0.aliases = matches }
        let onlyHere = Set(items.keys).subtracting(shown.keys)
        write(SyncMapping.apply(items, onto: host.read(), aliases: state.aliases, kept: state.keptProfiles, unsent: state.unsent.union(onlyHere), gone: gone,
                                pictures: state.waitingPictures))
        localChanged()
    }

    /// The open tabs and extensions laid out again from what's known (a window came up, a kind turned on).
    func layOutAgain() {
        guard !isClosed, state.merged else { return }
        layOut()
    }
}
