import Foundation

/// What's saved about a profile: who it is, and how it's shown.
nonisolated struct ProfileInfo: Codable, Identifiable, Equatable {
    var id: UUID
    /// Nil for the first profile until it's given a name: it's then shown as "Default", in your language.
    var name: String?
    /// The color of its tile. Nil: the one its place in the list gives it.
    var color: SpaceColor?
    /// Shown in place of the person in its tile: an SF Symbol's name, or an emoji. Nil: the person.
    var icon: String?
    var created: Date?
    /// `headlessRole` for the AI Apps profile, nil for yours; text so a later role still reads.
    var role: String?

    var isDefault: Bool { id == Profile.defaultID }
    /// The profile for AI apps in the background (Headless). Its name is Zigzag's.
    var isHeadless: Bool { role == Self.headlessRole }

    static let headlessRole = "headless"
}

/// The profiles there are, and which space is on which. Kept in a file of its own (Profiles.json), not in the
/// library: a Zigzag from before profiles rewrites the library without what it doesn't know, and would drop every
/// space's profile. It never writes this file, so going back to it and forward again loses nothing.
nonisolated struct ProfileDirectory: Codable, Equatable {
    /// The first profile, which holds what Zigzag kept before there were profiles. Always there, never removed.
    private(set) var first = ProfileInfo(id: Profile.defaultID)
    /// The profiles made since, in the order they're listed.
    private(set) var others: [ProfileInfo] = []
    /// The spaces that aren't on the first profile: a space's ID, and its profile's. A space not here is on the first.
    private(set) var spaces: [String: UUID] = [:]
    /// The favorites that aren't the first profile's: a favorite's ID, and its profile's. The favorites themselves
    /// stay in the library, all together, so a Zigzag from before profiles still shows and keeps every one.
    private(set) var favorites: [String: UUID] = [:]
    /// Profiles being removed: gone from every list, their data still to be erased. A removal that was interrupted
    /// is finished from here the next time Zigzag starts.
    private(set) var deleting: [ProfileInfo] = []

    init() {}

    /// A file that leaves something out (one written by hand, or by a later Zigzag that keeps more) still reads.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let saved = try values.decodeIfPresent(ProfileInfo.self, forKey: .first) {
            first.name = saved.name
            first.color = saved.color
            first.icon = saved.icon
            first.created = saved.created
        }
        // The first profile is listed once, as the first.
        others = (try values.decodeIfPresent([ProfileInfo].self, forKey: .others) ?? []).filter { !$0.isDefault }
        spaces = try values.decodeIfPresent([String: UUID].self, forKey: .spaces) ?? [:]
        favorites = try values.decodeIfPresent([String: UUID].self, forKey: .favorites) ?? [:]
        // Never the first profile: a file that named it here (damaged, or edited by hand) would have its
        // extensions and history erased at the next start.
        deleting = (try values.decodeIfPresent([ProfileInfo].self, forKey: .deleting) ?? []).filter { !$0.isDefault }
    }

    var all: [ProfileInfo] { [first] + others }

    func profile(_ id: UUID) -> ProfileInfo? { all.first { $0.id == id } }

    /// The AI Apps profile, if there's one.
    var headless: ProfileInfo? { others.first { $0.isHeadless } }

    /// The AI Apps profile, or a new one with a fresh ID.
    @discardableResult
    mutating func addHeadless(name: String, color: SpaceColor? = nil) -> ProfileInfo {
        if let headless { return headless }
        var info = ProfileInfo(id: UUID(), name: name, color: color, created: Date())
        info.role = ProfileInfo.headlessRole
        others.append(info)
        return info
    }

    /// Why a profile can't be removed now.
    enum RemovalBlock: Equatable {
        /// The first profile holds what Zigzag kept before there were profiles: it's never removed.
        case first
        /// It's in no list: there's nothing to remove.
        case unlisted
        /// Something is still writing into it (an import): removing it now would erase data that's being written.
        case inUse
    }

    /// Whether a profile may be removed, and if not, why. `inUse`: the profiles something is writing into.
    func removalBlock(_ id: UUID, inUse: Set<UUID> = []) -> RemovalBlock? {
        if id == Profile.defaultID { return .first }
        guard profile(id) != nil else { return .unlisted }
        return inUse.contains(id) ? .inUse : nil
    }

    /// The profile a space is on. A space whose profile is gone is on the first.
    func profileID(ofSpace space: UUID) -> UUID {
        guard let id = spaces[space.uuidString], others.contains(where: { $0.id == id }) else { return Profile.defaultID }
        return id
    }

    /// The profile a favorite belongs to. One whose profile is gone is the first's.
    func profileID(ofFavorite favorite: UUID) -> UUID {
        guard let id = favorites[favorite.uuidString], others.contains(where: { $0.id == id }) else { return Profile.defaultID }
        return id
    }

    /// The profile a page belongs in. A favorite's is the profile the favorite is kept in, whichever space it was
    /// opened from; any other page's is its space's. What a tab is built in, what the command bar counts as this
    /// profile's, and what an extension may see of your pinned pages all follow from it.
    func profileID(ofPageIn space: UUID, favorite: UUID? = nil) -> UUID {
        favorite.map(profileID(ofFavorite:)) ?? profileID(ofSpace: space)
    }

    @discardableResult
    mutating func add(name: String, color: SpaceColor? = nil, icon: String? = nil, id: UUID = UUID(), created: Date = Date()) -> ProfileInfo {
        let info = ProfileInfo(id: id, name: name, color: color, icon: icon, created: created)
        others.append(info)
        return info
    }

    mutating func update(_ id: UUID, name: String?, color: SpaceColor?, icon: String?) {
        if id == first.id {
            first.name = name
            first.color = color
            first.icon = icon
        } else if let index = others.firstIndex(where: { $0.id == id }) {
            // The AI Apps profile's name is Zigzag's: AI apps and the person find it by it.
            if !others[index].isHeadless { others[index].name = name }
            others[index].color = color
            others[index].icon = icon
        }
    }

    /// Moves a profile to `index` among the others; the first profile stays first.
    mutating func move(_ id: UUID, to index: Int) {
        guard let from = others.firstIndex(where: { $0.id == id }) else { return }
        let info = others.remove(at: from)
        others.insert(info, at: max(0, min(index, others.count)))
    }

    /// Gives every other profile without a color of its own the one its place gives it now, so a move changes none.
    mutating func keepColors(_ shown: [UUID: SpaceColor]) {
        for index in others.indices where others[index].color == nil { others[index].color = shown[others[index].id] }
    }

    /// Lists the profiles in `order` (iCloud's); ones it leaves out keep their places after them.
    mutating func arrange(_ order: [UUID]) {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        others = others.enumerated().sorted { a, b in
            (rank[a.element.id] ?? order.count + a.offset, a.offset) < (rank[b.element.id] ?? order.count + b.offset, b.offset)
        }.map(\.element)
    }

    mutating func assign(space: UUID, to profile: UUID) {
        spaces[space.uuidString] = profile == Profile.defaultID || !others.contains { $0.id == profile } ? nil : profile
    }

    /// A profile of its own for `space`, in one step from where a space is made or edited: named after the space
    /// (`taken` are the names shown already) and the space put on it.
    @discardableResult
    mutating func addOwn(for space: UUID, named name: String, taken: [String], color: SpaceColor? = nil) -> ProfileInfo {
        let info = add(name: Self.freshName(name, taken: taken), color: color)
        assign(space: space, to: info.id)
        return info
    }

    /// Puts a new space on `profile`, or with `ownProfile` (#291) on a new profile named after it, colored by
    /// `ownColor`. Returns the new profile, if any. `usedColors`: colors profiles have now.
    @discardableResult
    @MainActor mutating func place(newSpace space: SpaceInfo, on profile: UUID, ownProfile: Bool, usedColors: [SpaceColor]) -> ProfileInfo? {
        guard ownProfile else { assign(space: space.id, to: profile); return nil }
        return addOwn(for: space.id, named: space.name, taken: all.map(\.displayName), color: Self.ownColor(for: space.color, used: usedColors))
    }

    /// The space's color if a profile can have it and none does, else the next unused one.
    @MainActor static func ownColor(for spaceColor: SpaceColor, used: [SpaceColor]) -> SpaceColor {
        // Profiles keep the older colors: a palette color takes the nearest of them.
        let color = spaceColor.isNeutral ? spaceColor : spaceColor.nearestLegacy
        return color.isNeutral || used.contains(color) ? SpaceColor.legacyNext(unused: used) : color
    }

    /// `name`, or with a number after it when a profile is already called that, so two profiles never read alike.
    static func freshName(_ name: String, taken: [String]) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(base.lowercased()) else { return base }
        var n = 2
        while used.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    mutating func assign(favorite: UUID, to profile: UUID) {
        favorites[favorite.uuidString] = profile == Profile.defaultID || !others.contains { $0.id == profile } ? nil : profile
    }

    /// Takes a profile out of the list and notes that its data is still to be erased. Its spaces go to the first
    /// profile; they're returned. The first profile can't be removed.
    @discardableResult
    mutating func remove(_ id: UUID) -> [UUID] {
        guard let index = others.firstIndex(where: { $0.id == id }) else { return [] }
        deleting.append(others.remove(at: index))
        let moved = spaces.filter { $0.value == id }.keys
        for key in moved { spaces[key] = nil }
        favorites = favorites.filter { $0.value != id }
        return moved.compactMap(UUID.init(uuidString:))
    }

    /// Notes that what's on disk under an ID that's no profile's is to be erased, as a removed profile's is. Never
    /// the first profile's, nor one that's listed.
    mutating func markForErasing(_ id: UUID) {
        guard id != Profile.defaultID, profile(id) == nil, !deleting.contains(where: { $0.id == id }) else { return }
        deleting.append(ProfileInfo(id: id))
    }

    /// A removed profile's data is erased: nothing of it is left to finish.
    mutating func finishedDeleting(_ id: UUID) {
        deleting.removeAll { $0.id == id }
    }

    /// Which space is on which profile and which favorite is whose, to keep with an undo step.
    struct Assignments: Equatable {
        var spaces: [String: UUID] = [:]
        var favorites: [String: UUID] = [:]
        var isEmpty: Bool { spaces.isEmpty && favorites.isEmpty }
    }

    var assignments: Assignments { Assignments(spaces: spaces, favorites: favorites) }

    /// Puts back which space was on which profile, and which favorite was whose. A profile removed since isn't
    /// brought back: what was its is the first's.
    mutating func restore(assignments: Assignments) {
        spaces = assignments.spaces.filter { entry in others.contains { $0.id == entry.value } }
        favorites = assignments.favorites.filter { entry in others.contains { $0.id == entry.value } }
    }

    /// Forgets spaces and favorites that are gone. Not done as they go: undoing a removal brings one back to its
    /// profile.
    mutating func prune(keeping live: Set<UUID>, favorites liveFavorites: Set<UUID>) {
        spaces = spaces.filter { UUID(uuidString: $0.key).map(live.contains) ?? false }
        favorites = favorites.filter { UUID(uuidString: $0.key).map(liveFavorites.contains) ?? false }
    }

    /// Stores WebKit has on disk that belong to no profile here and aren't being removed. Never erased without
    /// asking: a Profiles.json put back from a backup, or set aside as unreadable, makes a profile in use look like one.
    func orphans(amongStores stores: [UUID]) -> [UUID] {
        let known = Set(others.map(\.id) + deleting.map(\.id) + [Profile.defaultID])
        var seen: Set<UUID> = []
        return stores.filter { !known.contains($0) && seen.insert($0).inserted }
    }
}

/// The choices a profile makes for itself that are kept in the preferences, each under a name of its own. The first
/// profile's is the plain name Zigzag has always used, so what was chosen before there were profiles is its.
nonisolated enum ProfileKey: String, CaseIterable {
    case extensionsPinned = "ExtensionsPinned"
    /// Sites with every extension off, per profile.
    case extensionsOffSites = "ExtensionsOffSites"
    case offersToSavePasswords = "PasswordsOfferToSave"
    case fillsPasswords = "PasswordsAutofill"
    /// Zigzag or iCloud Passwords (PasswordFiller); unset until chosen.
    case passwordFiller = "PasswordsFiller"
    /// Zigzag's saving and filling before iCloud or another password manager took over, restored when switching back.
    case passwordsBeforeICloud = "PasswordsBeforeICloud"
    /// The password manager extension chosen in Settings, by ID; unset until one is.
    case passwordManager = "PasswordsManager"
    /// What extensions set the browser's password saving to (PasswordSavingClaims), by ID.
    case passwordSavingClaims = "PasswordsSavingClaims"
    /// The one-time iCloud Passwords offer, after its extension was installed by hand, was shown.
    case iCloudPasswordsOffered = "PasswordsICloudOffered"
    /// Sites whose cookies clearing leaves alone (#334).
    case keptCookieSites = "CookiesKeptSites"
    /// Every other site's cookies are cleared as Zigzag quits.
    case clearsCookiesOnQuit = "CookiesClearOnQuit"
    /// Per-site third-party cookie choices, per profile. Stays on this Mac.
    case crossSiteCookieSites = "CrossSiteCookieSites"
    /// A site's kept permission answers, per profile (#802).
    case sitePermissions = "SitePermissions"
    /// The answers that aren't yes or no: a pop-up's destination, a handoff's choice, a screen picker's (#802).
    case sitePermissionActions = "SitePermissionActions"
    /// One-day grants: the action and its expiry, per profile (#1018).
    case sitePermissionTemporary = "SitePermissionTemporary"
    /// Certificates a site is always sent, per profile (#802).
    case clientCertificateChoices = "ClientCertificateChoices"
    /// Local servers whose certificate you chose to trust, per profile (#810).
    case trustedCertificates = "TrustedCertificates"
    /// The profile's proxy setting, Settings › Network (#996). Stays on this Mac.
    case proxy = "Proxy"
    /// The profile's Secure DNS, Settings › Network (#996). Stays on this Mac.
    case secureDNS = "SecureDNS"

    func name(in profile: UUID) -> String {
        profile == Profile.defaultID ? rawValue : "\(rawValue).\(profile.uuidString)"
    }

    /// What was chosen in a profile, for the ones that are a yes or no; nil until something is.
    func choice(in profile: UUID, defaults: UserDefaults = .standard) -> Bool? {
        defaults.object(forKey: name(in: profile)) as? Bool
    }

    /// A profile that's gone leaves none of them behind. Never the first profile's: they're Zigzag's own.
    static func forget(_ profile: UUID, in defaults: UserDefaults = .standard) {
        guard profile != Profile.defaultID else { return }
        for key in allCases { defaults.removeObject(forKey: key.name(in: profile)) }
    }
}
