import Foundation

/// An extension a profile has, as sync carries it (#595): where it comes from, its name, whether it's on, and when
/// that last changed. Never its settings or data.
struct SyncExtension: Codable, Equatable {
    /// Its ID in Zigzag: the Chrome Web Store's, or the one Zigzag gave a Firefox package.
    var id: String
    /// "chromium" or "firefox" (`ExtensionKind`).
    var kind: String
    /// A Firefox package's own ID, which names it on addons.mozilla.org.
    var firefoxID: String?
    var name: String
    var enabled: Bool
    var profile: UUID
    /// Removed from every Mac, by a Mac that asked.
    var removed: Bool?
    var modified: Date

    var isRemoved: Bool { removed == true }

    static func key(profile: UUID, id: String) -> String { "\(profile.uuidString) \(id)" }
    var key: String { Self.key(profile: profile, id: id) }

    /// Its page in its store, where it's installed with the usual review: nil for one no store has.
    var storePage: URL? {
        if kind == ExtensionKind.firefox.rawValue {
            guard let firefoxID, !firefoxID.isEmpty,
                  let name = firefoxID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) else { return nil }
            return URL(string: "https://addons.mozilla.org/firefox/addon/\(name)/")
        }
        guard ExtensionStore.isExtensionID(id) else { return nil }
        return URL(string: "https://chromewebstore.google.com/detail/\(id)")
    }

    /// The same extension, on or off alike. Its name isn't compared: each Mac reads it in its own language.
    func sameFields(as other: SyncExtension) -> Bool {
        id == other.id && kind == other.kind && firefoxID == other.firefoxID && enabled == other.enabled
            && profile == other.profile && isRemoved == other.isRemoved
    }
}

/// Every profile's extensions, one record (`extensions`), each entry by profile and ID.
struct SyncExtensions: Codable {
    static let type = "Extensions"
    static let knownKeys: Set<String> = ["entries"]
    /// How long a removal is remembered.
    static let removalsKept: TimeInterval = 30 * 24 * 3600

    var entries: [String: SyncExtension] = [:]

    private enum CodingKeys: String, CodingKey { case entries }

    init(entries: [String: SyncExtension] = [:]) { self.entries = entries }

    private struct Lenient: Decodable {
        var value: SyncExtension?
        init(from decoder: Decoder) throws { value = try? SyncExtension(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = ((try? c.decodeIfPresent([String: Lenient].self, forKey: .entries)) ?? [:]).compactMapValues(\.value)
    }

    /// Entry by entry, the later.
    static func merged(_ mine: SyncExtensions, _ theirs: SyncExtensions) -> SyncExtensions {
        SyncExtensions(entries: theirs.entries.merging(mine.entries) { t, m in m.modified > t.modified ? m : t })
    }
}

/// This Mac's extensions, as sync reads them and lays them out.
struct SyncExtensionsHere: Equatable {
    /// What each profile here has, by `SyncExtension.key` with this Mac's profile IDs. Loaded from a folder, bundled
    /// in an app or installed from a file isn't listed: its files are on this Mac.
    var installed: [String: SyncExtension] = [:]
    /// Removed here with Remove from All Macs, and when.
    var removedEverywhere: [String: Date] = [:]
    /// Offered here once already, or removed from this Mac only: never offered here again.
    var asked: Set<String> = []
    /// Installed here from a folder or a file, by key: never listed, and never offered here either.
    var local: Set<String> = []
    /// Laid out: what other Macs have that this one doesn't, to offer.
    var offers: [SyncExtension] = []
}

extension SyncExtensions {
    // MARK: Extensions to the record

    /// The record from this Mac's extensions and the record as it was. An extension missing here is never taken off:
    /// only Remove from All Macs removes one. Without extensions to read (off), the record stays as it was.
    static func export(_ here: SyncExtensionsHere?, previous: [String: SyncItem], aliases: SyncAliases, kept: Set<UUID>, now: Date,
                       into items: inout [String: SyncItem]) {
        let earlier: SyncExtensions? = if case .extensions(let e)? = previous[SyncName.extensions]?.body { e } else { nil }
        guard let here else {
            if let item = previous[SyncName.extensions] { items[SyncName.extensions] = item }
            return
        }
        var entries = earlier?.entries ?? [:]
        for ext in here.installed.values where !kept.contains(ext.profile) {
            var entry = ext
            entry.profile = aliases.server(ext.profile)
            entry.removed = nil
            if let e = entries[entry.key], e.sameFields(as: entry) { continue }
            entry.modified = now
            entries[entry.key] = entry
        }
        for (key, date) in here.removedEverywhere {
            guard let space = key.firstIndex(of: " "), let profile = UUID(uuidString: String(key[..<space])), !kept.contains(profile) else { continue }
            let serverKey = SyncExtension.key(profile: aliases.server(profile), id: String(key[key.index(after: space)...]))
            guard var e = entries[serverKey], !e.isRemoved, e.modified < date, here.installed[key] == nil else { continue }
            e.removed = true
            e.modified = min(date, now)
            entries[serverKey] = e
        }
        entries = entries.filter { !$0.value.isRemoved || now.timeIntervalSince($0.value.modified) < removalsKept }
        if earlier == nil, entries.isEmpty { return }
        items[SyncName.extensions] = SyncItem(.extensions(SyncExtensions(entries: entries)), modified: previous[SyncName.extensions]?.modified ?? now)
    }

    // MARK: The record to extensions

    /// This Mac's extensions with the record laid over them: on or off as the record has it, removed where a Mac
    /// removed it from all, and what this Mac doesn't have offered, once. Profiles that don't sync are left alone.
    static func lay(_ items: [String: SyncItem], onto here: SyncExtensionsHere, aliases: SyncAliases, kept: Set<UUID>,
                    directory: ProfileDirectory) -> SyncExtensionsHere {
        guard case .extensions(let record)? = items[SyncName.extensions]?.body else { return here }
        var result = here
        result.offers = []
        for entry in record.entries.values.sorted(by: { ($0.name, $0.key) < ($1.name, $1.key) }) {
            let profile = aliases.local(entry.profile)
            guard let info = directory.profile(profile), !info.isHeadless, !kept.contains(profile) else { continue }
            let key = SyncExtension.key(profile: profile, id: entry.id)
            if var mine = here.installed[key] {
                if entry.isRemoved {
                    result.installed[key] = nil
                } else if mine.enabled != entry.enabled {
                    mine.enabled = entry.enabled
                    result.installed[key] = mine
                }
            } else if !entry.isRemoved, !here.asked.contains(key), !here.local.contains(key), here.removedEverywhere[key] == nil, entry.storePage != nil {
                var offer = entry
                offer.profile = profile
                result.offers.append(offer)
            }
        }
        return result
    }
}

extension SyncName {
    static let extensions = "extensions"
}
