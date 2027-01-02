import AppKit
import WebKit
import os

/// A site as permissions know it: its origin, scheme://host[:port], the way the web itself tells sites apart.
/// http://localhost:62699 and http://localhost:62700 are two sites, and so are http:// and https:// of one host,
/// so an answer given to one never carries over to the other. The host is lowercased (an IPv6 one in brackets), and
/// the port left out only when it's the scheme's own (443 for https, 80 for http). Pages without a host (file:,
/// data:, about:) have no origin to keep an answer under: they're asked every time.
enum SiteOrigin {
    nonisolated static func make(scheme: String, host: String, port: Int?) -> String? {
        SiteIdentity(scheme: scheme, host: host, port: port)?.origin
    }

    /// The origin of a page's address. A blob: address belongs to the page that made it.
    nonisolated static func of(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "blob" {
            return URL(string: String(url.absoluteString.dropFirst("blob:".count))).flatMap { $0.scheme?.lowercased() == "blob" ? nil : of($0) }
        }
        return SiteIdentity(url: url)?.origin
    }

    /// The origin WebKit says asked: the frame's own, which for a frame from elsewhere isn't the page's. WebKit
    /// gives port 0 for the scheme's own.
    static func of(_ origin: WKSecurityOrigin) -> String? {
        make(scheme: origin.protocol, host: origin.host, port: origin.port == 0 ? nil : origin.port)
    }

    /// How a site is named to you: its host for https on its own port, as always, and otherwise with whatever
    /// sets it apart, so two sites never read the same ("localhost:8443", "http://localhost:62700").
    static func label(_ origin: String) -> String {
        origin.hasPrefix("https://") ? String(origin.dropFirst("https://".count)) : origin
    }

    /// The origin a label from `label(_:)` stands for.
    static func origin(fromLabel label: String) -> String {
        label.contains("://") ? label : "https://" + label
    }
}

/// One-time answers, kept for the asking tab's page until it navigates or reloads (Ask, as in Safari). Allow and
/// Block are kept per site. Stored as action ids, since some questions have more than yes or no (a handoff's
/// "browser" or "handOff").
struct PagePermissionAnswers {
    private var answers: [String: String] = [:]

    /// `key` is what the answer is for (`SitePermissions.answerKey`), `kind` what was asked ("camera", "location"…).
    mutating func note(_ allowed: Bool, key: String, kind: String) { note(allowed ? "allow" : "deny", key: key, kind: kind) }

    /// Records an answer. `key` is from `SitePermissions.answerKey`, `kind` is "camera", "location", "handoff:<rule
    /// UUID>"…
    mutating func note(_ action: String, key: String, kind: String) { answers["\(key)|\(kind)"] = action }

    /// A combined camera-and-microphone answer from before the split counts as neither.
    func answer(key: String, kind: String) -> Bool? { answers["\(key)|\(kind)"].map { $0 == "allow" } }

    /// The raw action id.
    func action(key: String, kind: String) -> String? { answers["\(key)|\(kind)"] }

    mutating func forget() { answers = [:] }

    /// Forgets the answers for `kind` on `site`'s page, its own and those of frames from elsewhere on it.
    mutating func forget(_ kind: String, on site: String) {
        answers = answers.filter { key, _ in
            key != "\(site)|\(kind)" && !(key.hasPrefix(site + "|embed:") && key.hasSuffix("|" + kind))
        }
    }

    /// Forgets the exact answer for `kind` under `key`, leaving the host page and other embedded frames alone.
    mutating func forget(kind: String, key: String) {
        answers["\(key)|\(kind)"] = nil
    }

    var isEmpty: Bool { answers.isEmpty }
}

/// Per-origin permission answers (see `SiteOrigin`), stored as an action id under "origin|subject" for the profile
/// whose page asked (#802). One-time answers live in `PagePermissionAnswers`.
///
/// A site that isn't remembered answers per page load, so the page that is open now holds a grant the site's kept
/// answer doesn't: `LivePermissions` is what takes such a grant away without a reload.
enum SitePermissions {
    /// Bool-only store, so older builds can still read it and won't wipe it on write. The first profile's key is the
    /// plain name Zigzag has always used, so what was kept before profiles had permissions stays with it.
    private static func key(in profile: UUID) -> String { ProfileKey.sitePermissions.name(in: profile) }
    /// Non-Bool answers (pop-up destination, handoff choice, screen picker), kept apart so old builds never read a
    /// string as a Bool.
    private static func actionsKey(in profile: UUID) -> String { ProfileKey.sitePermissionActions.name(in: profile) }
    /// One-day grants, kept apart so older builds ignore them and never read one as a permanent Allow.
    private static func temporaryKey(in profile: UUID) -> String { ProfileKey.sitePermissionTemporary.name(in: profile) }
    /// Where the answers are kept; tests use their own.
    static var defaults: UserDefaults = .standard
    /// The current time; tests inject a fixed clock.
    static var now: () -> Date = Date.init
    /// How long a one-day grant lasts.
    static let temporaryLifetime: TimeInterval = 24 * 60 * 60
    /// A site's kept answer changed, from Site Controls, a question or Settings.
    static let changed = Signal<Void>()
    /// The same change, saying what and where, for the open pages a change has to reach at once (#545). Sent after
    /// every write that can change what a page is allowed: a kept choice, a forgotten one, or a site reset.
    static let choiceChanged = Signal<(SitePermission, String)>()
    /// A temporary grant ended by expiry, revoke or removal: its permission, exact key origin, and profile. Sent once
    /// per removed grant with no permanent answer left for that exact key.
    static let temporaryEnded = Signal<(SitePermission, String, UUID)>()

    /// Each profile's store as read once for a pass over every tab (`reading`), instead of again for each.
    private static var held: [UUID: [String: String]]?
    /// Temporary grants read once for a pass over every tab, like `held`.
    private static var heldTemporary: [UUID: [String: TemporaryGrant]]?

    /// Runs `body` with each profile's store read once, for a pass that asks about every tab: with hundreds of tabs
    /// and answers, reading it for each one took the main thread tens of milliseconds.
    static func reading<Result>(_ body: () -> Result) -> Result {
        guard held == nil else { return body() }
        held = [:]
        heldTemporary = [:]
        defer {
            held = nil
            heldTemporary = nil
        }
        return body()
    }

    /// Bumped by every defaults write in this process (from any thread), so the merged store is rebuilt only after one.
    private nonisolated static let generation = OSAllocatedUnfairLock(initialState: 0)
    private static let generationWatch = NotificationCenter.default.addObserver(
        forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in SitePermissions.generation.withLock { $0 += 1 } }
    /// Each profile's merged store as last read, for the defaults and generation it was read at.
    private static var cached: [UUID: (defaults: UserDefaults, generation: Int, store: [String: String])] = [:]
    private static var cachedTemporary: [UUID: (defaults: UserDefaults, generation: Int, store: [String: TemporaryGrant])] = [:]

    private static func stored(in profile: UUID) -> [String: String] {
        if let held, let store = held[profile] { return store }
        _ = generationWatch
        // Read before the defaults, so a write landing in between makes the next read start over.
        let now = generation.withLock { $0 }
        if let cached = cached[profile], cached.defaults === defaults, cached.generation == now {
            held?[profile] = cached.store
            return cached.store
        }
        var actions: [String: String] = [:]
        // Also reads a mixed store from builds that wrote actions beside Bools; the next write splits it.
        for (entry, value) in defaults.dictionary(forKey: key(in: profile)) ?? [:] {
            if let action = value as? String { actions[entry] = action }
            else if let allowed = value as? Bool { actions[entry] = allowed ? legacyYes(forKey: entry) : "deny" }
        }
        for (entry, value) in defaults.dictionary(forKey: actionsKey(in: profile)) ?? [:] {
            if let action = value as? String { actions[entry] = action }
        }
        cached[profile] = (defaults, now, actions)
        held?[profile] = actions
        return actions
    }

    private static func setStored(_ store: [String: String], in profile: UUID) {
        writeStored(store, in: profile)
        changed.send()
    }

    /// Writes the permanent store without sending `changed`, for callers that make several writes at once.
    private static func writeStored(_ store: [String: String], in profile: UUID) {
        held?[profile] = store
        cached[profile] = nil
        // Yes/no goes in the Bool store, everything else in the actions store. Rebuilding both on every write
        // moves stray actions out and leaves out keys that changed kind.
        var simple: [String: Bool] = [:]
        var rich: [String: String] = [:]
        for (entry, action) in store {
            switch action {
            case "allow": simple[entry] = true
            case "deny": simple[entry] = false
            case "automatic" where entry.hasSuffix("|" + PermissionSubject.popups): simple[entry] = true
            default: rich[entry] = action
            }
        }
        defaults.set(simple, forKey: key(in: profile))
        if rich.isEmpty { defaults.removeObject(forKey: actionsKey(in: profile)) }
        else { defaults.set(rich, forKey: actionsKey(in: profile)) }
    }

    /// Splits a temporary key at its last bar, so an embedded origin's `|embed:` stays in the origin.
    private static func splitTemporaryKey(_ key: String) -> (origin: String, subject: String)? {
        guard let bar = key.lastIndex(of: "|") else { return nil }
        let origin = String(key[..<bar]), subject = String(key[key.index(after: bar)...])
        guard !origin.isEmpty, !subject.isEmpty else { return nil }
        return (origin, subject)
    }

    private static func validTemporaryAction(_ action: String, for permission: SitePermission) -> Bool {
        permission == .screen ? action == "allow" || action == "screen" : action == "allow"
    }

    /// Parses a profile's temporary store, ignoring malformed entries and unsupported permissions.
    private static func parseTemporaryStore(_ raw: [String: Any]) -> [String: TemporaryGrant] {
        var grants: [String: TemporaryGrant] = [:]
        for (entry, value) in raw {
            guard let dictionary = value as? [String: Any],
                  let grant = TemporaryGrant(dictionary: dictionary),
                  let (origin, subject) = splitTemporaryKey(entry),
                  let permission = SitePermission(rawValue: subject), permission.supportsOneDay,
                  validTemporaryAction(grant.action, for: permission) else { continue }
            grants[entry] = grant
        }
        return grants
    }

    private static func temporaryStored(in profile: UUID) -> [String: TemporaryGrant] {
        if let heldTemporary, let store = heldTemporary[profile] { return store }
        _ = generationWatch
        // Read before the defaults, so a write landing in between makes the next read start over.
        let now = generation.withLock { $0 }
        if let cached = cachedTemporary[profile], cached.defaults === defaults, cached.generation == now {
            heldTemporary?[profile] = cached.store
            return cached.store
        }
        let store = parseTemporaryStore(defaults.dictionary(forKey: temporaryKey(in: profile)) ?? [:])
        cachedTemporary[profile] = (defaults, now, store)
        heldTemporary?[profile] = store
        return store
    }

    private static func writeTemporaryStore(_ store: [String: TemporaryGrant], in profile: UUID) {
        heldTemporary?[profile] = store
        cachedTemporary[profile] = nil
        if store.isEmpty { defaults.removeObject(forKey: temporaryKey(in: profile)) }
        else { defaults.set(store.mapValues(\.dictionary), forKey: temporaryKey(in: profile)) }
    }

    private static func setTemporaryStored(_ store: [String: TemporaryGrant], in profile: UUID,
                                           notify: Bool = true, reschedule: Bool = true, now: Date? = nil) {
        writeTemporaryStore(store, in: profile)
        if reschedule { rescheduleTemporaryExpiry(now: now) }
        if notify { changed.send() }
    }

    /// Profiles with a temporary store key, from the keys themselves, so a removed profile's leftovers are found too.
    private static func temporaryProfiles() -> Set<UUID> {
        let family = ProfileKey.sitePermissionTemporary.rawValue
        return Set(defaults.dictionaryRepresentation().keys.compactMap { name -> UUID? in
            if name == family { return Profile.defaultID }
            let prefix = family + "."
            if name.hasPrefix(prefix) { return UUID(uuidString: String(name.dropFirst(prefix.count))) }
            return nil
        })
    }

    /// AI Apps/headless profiles ignore kept answers (`kept`), so temporary grants are ignored for them too.
    private static func ignoresTemporary(_ profile: UUID) -> Bool {
        Profiles.shared.profile(profile).getsYourData == false
    }

    // MARK: One-day grants

    private static func hasPermanentAnswer(forTempKey key: String, profile: UUID) -> Bool {
        guard let (origin, subject) = splitTemporaryKey(key) else { return false }
        return stored(in: profile)["\(origin)|\(subject)"] != nil
    }

    // A removed grant can still be in use if its timer was due but hadn't fired.
    private static func temporaryEndSignals(for keys: [String], profile: UUID) -> [(SitePermission, String, UUID)] {
        guard !keys.isEmpty, !ignoresTemporary(profile) else { return [] }
        return keys.sorted().compactMap { key in
            guard !hasPermanentAnswer(forTempKey: key, profile: profile),
                  let (origin, subject) = splitTemporaryKey(key),
                  let permission = SitePermission(rawValue: subject), permission.supportsOneDay else { return nil }
            return (permission, origin, profile)
        }
    }

    /// The active temporary grant keys for `permission` on a site's page, its own and embedded frames' keys.
    static func temporaryKeys(for permission: SitePermission, on origin: String, profile: UUID,
                              includeExpired: Bool = false, now: Date? = nil) -> [String] {
        guard permission.supportsOneDay, !ignoresTemporary(profile) else { return [] }
        let at = now ?? SitePermissions.now()
        let store = temporaryStored(in: profile)
        let kinds = Set(permission.kinds)
        return store.keys.filter { key in
            guard let (originKey, subject) = splitTemporaryKey(key), kinds.contains(subject),
                  originKey == origin || originKey.hasPrefix(origin + "|embed:"),
                  let grant = store[key] else { return false }
            return includeExpired || grant.isActive(at: at)
        }.sorted()
    }

    /// The earliest-expiring active temporary grant for `permission` on a site's page, site and embedded keys included.
    static func temporaryGrant(for permission: SitePermission, origin: String, profile: UUID, now: Date? = nil) -> TemporaryGrant? {
        firstTemporaryGrant(for: permission, origin: origin, profile: profile, now: now)?.grant
    }

    private static func firstTemporaryGrant(for permission: SitePermission, origin: String, profile: UUID,
                                            now: Date?) -> (origin: String, grant: TemporaryGrant)? {
        let keys = temporaryKeys(for: permission, on: origin, profile: profile, now: now)
        guard !keys.isEmpty else { return nil }
        let permanent = stored(in: profile)
        let store = temporaryStored(in: profile)
        return keys.compactMap { key -> (origin: String, grant: TemporaryGrant)? in
            guard permanent[key] == nil, let grant = store[key], let (site, _) = splitTemporaryKey(key) else { return nil }
            return (site, grant)
        }.min { $0.grant.expiresAt < $1.grant.expiresAt }
    }

    /// A permanent answer and another frame's one-day grant can share a row. Name the site whose grant expires.
    static func temporaryStatus(for permission: SitePermission, origin: String, profile: UUID, choice: PermissionRowChoice) -> String? {
        guard let first = firstTemporaryGrant(for: permission, origin: origin, profile: profile, now: nil) else { return nil }
        let status = expiryText(first.grant.expiresAt)
        guard choice != .oneDay else { return status }
        let site = first.origin.components(separatedBy: "|embed:").last ?? first.origin
        return "\(SiteOrigin.label(site)) · \(status)"
    }

    /// The active temporary grant's action for this exact key, or nil when none or the profile ignores it.
    static func temporaryAction(_ subject: String, origin: String, profile: UUID, now: Date? = nil) -> String? {
        guard !ignoresTemporary(profile),
              let permission = SitePermission(rawValue: subject), permission.supportsOneDay else { return nil }
        let at = now ?? SitePermissions.now()
        let key = "\(origin)|\(subject)"
        guard let grant = temporaryStored(in: profile)[key], grant.isActive(at: at) else { return nil }
        return grant.action
    }

    /// The permanent answer if one exists for this exact key, else an active temporary grant's action.
    static func effectiveAction(_ subject: String, origin: String, profile: UUID, now: Date? = nil) -> String? {
        if let permanent = action(subject, origin: origin, profile: profile) { return permanent }
        return temporaryAction(subject, origin: origin, profile: profile, now: now)
    }

    /// A choice can arrive after the deadline but before the timer fires. End due grants before
    /// reusing their keys so a new answer can't inherit an expired capture mode or embedded site.
    private static func expireBeforeGranting(in profile: UUID, at date: Date) {
        if temporaryStored(in: profile).values.contains(where: { !$0.isActive(at: date) }) {
            expireTemporaryGrants(now: date)
        }
    }

    /// Stores a temporary grant for this exact asking key. Refuses unsupported kinds, AI Apps profiles and a kept
    /// answer for the same key; a recheck keeps an active grant's expiry.
    @discardableResult
    static func rememberTemporary(_ action: String, subject: String, origin: String, profile: UUID, now: Date? = nil) -> Bool {
        guard let permission = SitePermission(rawValue: subject), permission.supportsOneDay,
              validTemporaryAction(action, for: permission), !ignoresTemporary(profile) else { return false }
        let at = now ?? SitePermissions.now()
        expireBeforeGranting(in: profile, at: at)
        let key = "\(origin)|\(subject)"
        guard !hasPermanentAnswer(forTempKey: key, profile: profile) else { return false }
        var store = temporaryStored(in: profile)
        let expiry: Date
        if let existing = store[key], existing.isActive(at: at) { expiry = existing.expiresAt }
        else { expiry = at.addingTimeInterval(temporaryLifetime) }
        store[key] = TemporaryGrant(action: action, expiresAt: expiry)
        setTemporaryStored(store, in: profile, notify: false, reschedule: true, now: at)
        changed.send()
        if !origin.contains("|embed:") { choiceChanged.send((permission, origin)) }
        return true
    }

    /// Explicitly gives `permission` a one-day grant from Site Controls or Settings. Clears the permission's kept
    /// answers over the site and embedded set and keeps each target key's active expiry and action.
    static func setTemporaryGrant(for permission: SitePermission, origin: String, profile: UUID, action: String? = nil,
                                  now: Date? = nil) {
        guard permission.supportsOneDay, !ignoresTemporary(profile) else { return }
        let at = now ?? SitePermissions.now()
        expireBeforeGranting(in: profile, at: at)
        let previous = temporaryStored(in: profile)
        var permanent = stored(in: profile)
        let permanentKeys = keys(for: permission, on: origin, profile: profile)
        let oldKeys = temporaryKeys(for: permission, on: origin, profile: profile, includeExpired: true, now: at)
        var targets: Set<String> = [origin]
        for key in permanentKeys + oldKeys {
            if let (originKey, _) = splitTemporaryKey(key), originKey.hasPrefix(origin + "|embed:") {
                targets.insert(originKey)
            }
        }
        for key in permanentKeys { permanent[key] = nil }
        var store = previous
        for key in oldKeys { store[key] = nil }
        for target in targets.sorted() {
            let key = "\(target)|\(permission.primaryKind)"
            let old = previous[key]
            let expiry = old?.isActive(at: at) == true ? old!.expiresAt : at.addingTimeInterval(temporaryLifetime)
            let wanted = action ?? old?.action ?? "allow"
            let resolved = validTemporaryAction(wanted, for: permission) ? wanted : "allow"
            store[key] = TemporaryGrant(action: resolved, expiresAt: expiry)
        }
        writeStored(permanent, in: profile)
        writeTemporaryStore(store, in: profile)
        changed.send()
        choiceChanged.send((permission, origin))
        rescheduleTemporaryExpiry(now: at)
    }

    /// Revokes every one-day grant for `permission` on the site's page, site and embedded keys included.
    static func revokeTemporaryGrant(for permission: SitePermission, origin: String, profile: UUID, now: Date? = nil) {
        let at = now ?? SitePermissions.now()
        let previous = temporaryStored(in: profile)
        let removed = temporaryKeys(for: permission, on: origin, profile: profile, includeExpired: true, now: at)
        guard !removed.isEmpty else { return }
        var store = previous
        for key in removed { store[key] = nil }
        writeTemporaryStore(store, in: profile)
        changed.send()
        rescheduleTemporaryExpiry(now: at)
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
    }

    /// Removes expired and malformed temporary grants everywhere, then tells the pages whose active grant has no kept
    /// answer for that exact key.
    static func expireTemporaryGrants(now: Date? = nil) {
        let at = now ?? SitePermissions.now()
        var changedAny = false
        var expired: [(profile: UUID, keys: [String])] = []
        for profile in temporaryProfiles().sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let raw = defaults.dictionary(forKey: temporaryKey(in: profile)) else { continue }
            let parsed = parseTemporaryStore(raw)
            let remaining = parsed.filter { $0.value.isActive(at: at) }
            let removed = parsed.keys.filter { remaining[$0] == nil }
            if !removed.isEmpty { expired.append((profile, removed)) }
            if Set(raw.keys) != Set(remaining.keys) {
                writeTemporaryStore(remaining, in: profile)
                changedAny = true
            }
        }
        if changedAny { changed.send() }
        scheduleTemporaryExpiry(now: at)
        for (profile, keys) in expired {
            for signal in temporaryEndSignals(for: keys, profile: profile) {
                temporaryEnded.send(signal)
            }
        }
    }

    /// The earliest active temporary expiry across every profile, if any.
    static func nextTemporaryExpiry(now: Date? = nil) -> Date? {
        let at = now ?? SitePermissions.now()
        var earliest: Date?
        for profile in temporaryProfiles() {
            for grant in temporaryStored(in: profile).values where grant.isActive(at: at) {
                if earliest == nil || grant.expiresAt < earliest! { earliest = grant.expiresAt }
            }
        }
        return earliest
    }

    /// One timer for the earliest active grant anywhere; rescheduled after every temporary change and on wake.
    static var temporaryExpiryScheduler: (Date, TimeInterval) -> (() -> Void) = { date, tolerance in
        let timer = Timer(fire: date, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { SitePermissions.expireTemporaryGrants() }
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    private static var temporaryExpiryStarted = false
    private static var temporaryExpiryCancel: (() -> Void)?
    private static var temporaryExpiryObservers: [NSObjectProtocol] = []

    static func startTemporaryGrantExpiry() {
        defer { expireTemporaryGrants() }
        guard !temporaryExpiryStarted else { return }
        temporaryExpiryStarted = true
        temporaryExpiryObservers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SitePermissions.handleTemporaryExpiryWakeOrClockChange() }
            },
            NotificationCenter.default.addObserver(forName: Notification.Name.NSSystemClockDidChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SitePermissions.handleTemporaryExpiryWakeOrClockChange() }
            },
        ]
    }

    /// Waking or the system clock changing: expire what came due (which reschedules) so cuts aren't delayed.
    static func handleTemporaryExpiryWakeOrClockChange() {
        expireTemporaryGrants()
    }

    /// Reschedules the one timer after a temporary change or on wake. A grant that has already come due is expired
    /// first, so editing another site on the same turn can't drop the first site's cutoff or its end signal.
    static func rescheduleTemporaryExpiry(now: Date? = nil) {
        let at = now ?? SitePermissions.now()
        if temporaryExpiryStarted, hasDueTemporaryGrant(at: at) {
            expireTemporaryGrants(now: at)
            return
        }
        scheduleTemporaryExpiry(now: at)
    }

    /// Whether any stored temporary grant is at or past its cutoff.
    private static func hasDueTemporaryGrant(at now: Date) -> Bool {
        temporaryProfiles().contains { profile in
            temporaryStored(in: profile).values.contains { !$0.isActive(at: now) }
        }
    }

    /// Replaces the timer for the earliest still-active grant after any due grants have been removed.
    private static func scheduleTemporaryExpiry(now: Date) {
        temporaryExpiryCancel?()
        temporaryExpiryCancel = nil
        guard temporaryExpiryStarted, let next = nextTemporaryExpiry(now: now) else { return }
        let interval = max(0, next.timeIntervalSince(now))
        let tolerance = min(0.5, max(0.05, interval * 0.1))
        temporaryExpiryCancel = temporaryExpiryScheduler(next, tolerance)
    }

    static func rowChoice(_ permission: SitePermission, origin: String, profile: UUID, now: Date? = nil) -> PermissionRowChoice {
        if permission == .webRTC { return PermissionRowChoice(choice: WebRTCProtection.choice(origin: origin, in: nil, profile: profile)) }
        let permanent = keys(for: permission, on: origin, profile: profile)
        if !permanent.isEmpty {
            let store = stored(in: profile)
            return PermissionRowChoice(choice: PermissionChoice(answers: permanent.compactMap { allowed(store[$0]) }))
        }
        if !temporaryKeys(for: permission, on: origin, profile: profile, now: now).isEmpty { return .oneDay }
        return .ask
    }

    static func setRowChoice(_ choice: PermissionRowChoice, for permission: SitePermission, origin: String, profile: UUID,
                             isPrivate: Bool = false, now: Date? = nil) {
        if choice == .oneDay {
            guard permission.supportsOneDay, !isPrivate, !ignoresTemporary(profile) else { return }
            setTemporaryGrant(for: permission, origin: origin, profile: profile, now: now)
            return
        }
        // The menu may still be open when a grant is made in another window.
        if isPrivate, temporaryGrant(for: permission, origin: origin, profile: profile, now: now) != nil { return }
        guard let permissionChoice = choice.permissionChoice else { return }
        setChoice(permissionChoice, for: permission, origin: origin, profile: profile, now: now)
    }

    /// One localized status string, used alone under a row or detail; the dropdown supplies `For One Day`.
    static func expiryText(_ date: Date, now: Date? = nil) -> String {
        let formatted = date.formatted(date: .abbreviated, time: .shortened)
        return String(localized: "Allowed until \(formatted)", comment: "Status under a site permission in Site Controls or Settings: the permission is allowed until the date and time shown.")
    }

    /// Camera and microphone are separate permissions, asked in this order.
    static func mediaTypes(for type: WKMediaCaptureType) -> [WKMediaCaptureType] {
        switch type {
        case .camera: [.camera]
        case .microphone: [.microphone]
        default: [.camera, .microphone]
        }
    }

    /// A legacy `true` maps to the subject's yes: "automatic" for pop-ups (their answers are destinations or "deny"),
    /// "allow" otherwise.
    private static func legacyYes(forKey key: String) -> String {
        key.hasSuffix("|" + PermissionSubject.popups) ? "automatic" : "allow"
    }

    /// Set once the answers kept before they were per profile were given to every profile there was then.
    private static let sharedOldAnswersKey = "SitePermissionsPerProfile"

    /// Answers kept before this were every profile's, so each profile there is now gets a copy once and nobody is
    /// asked again (#802). A profile made later starts with none. Runs at launch, before the other migrations.
    static func shareOldAnswers(with profiles: [UUID]) {
        guard !defaults.bool(forKey: sharedOldAnswersKey) else { return }
        defaults.set(true, forKey: sharedOldAnswersKey)
        let old = defaults.dictionary(forKey: key(in: Profile.defaultID))
        let oldActions = defaults.dictionary(forKey: actionsKey(in: Profile.defaultID))
        guard old?.isEmpty == false || oldActions?.isEmpty == false else { return }
        for id in profiles where id != Profile.defaultID {
            let simple = key(in: id), rich = actionsKey(in: id)
            guard defaults.object(forKey: simple) == nil, defaults.object(forKey: rich) == nil else { continue }
            if let old, !old.isEmpty { defaults.set(old, forKey: simple) }
            if let oldActions, !oldActions.isEmpty { defaults.set(oldActions, forKey: rich) }
            cached[id] = nil
        }
    }

    /// Converts old Bool answers and the combined camera-and-microphone key. Idempotent; runs at launch for each
    /// profile.
    static func migrateAnswersToActions(profile: UUID) {
        var now = stored(in: profile)
        for key in now.keys where key.hasSuffix("|cameraAndMicrophone") {
            let origin = String(key.dropLast("|cameraAndMicrophone".count))
            let action = now[key]
            for kind in ["camera", "microphone"] where now["\(origin)|\(kind)"] == nil {
                now["\(origin)|\(kind)"] = action
            }
            now[key] = nil
        }
        setStored(now, in: profile)
    }
    static func action(_ subject: String, origin: String, profile: UUID) -> String? {
        let now = stored(in: profile)
        if subject.hasPrefix("app:"), now["\(origin)|\(PermissionSubject.apps)"] == "deny" { return "deny" }
        return now["\(origin)|\(subject)"]
    }

    static func remember(_ action: String?, subject: String, origin: String, profile: UUID) {
        let at = SitePermissions.now()
        var now = stored(in: profile)
        now["\(origin)|\(subject)"] = action
        writeStored(now, in: profile)
        var removed: [String] = []
        var beforeTemp: [String: TemporaryGrant] = [:]
        if let permission = SitePermission(rawValue: subject), permission.supportsOneDay {
            beforeTemp = temporaryStored(in: profile)
            removed = temporaryKeys(for: permission, on: origin, profile: profile, includeExpired: true, now: at)
            if !removed.isEmpty {
                var temp = beforeTemp
                for key in removed { temp[key] = nil }
                writeTemporaryStore(temp, in: profile)
                rescheduleTemporaryExpiry(now: at)
            }
        }
        changed.send()
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
    }

    /// Questions whose Remember starts checked, as in Chrome, which keeps these answers for the site.
    static func remembersByDefault(_ subject: String) -> Bool {
        [PermissionSubject.notifications, PermissionSubject.location,
         PermissionSubject.media(.camera), PermissionSubject.media(.microphone)].contains(subject)
    }

    /// Records an answer: "Always" is kept for the site, anything else (and anything in a private window) for `tab`'s
    /// page only, unless `keepsPageAnswer` is false. Returns whether `action` allows.
    @discardableResult
    static func rememberAnswer(_ answer: PermissionAnswer, subject: String, origin: String, pageSubject: String? = nil,
                               tab: Tab?, isPrivate: Bool, profile: UUID, keepsPageAnswer: Bool = true) -> Bool {
        // Don't trust callers to pass privacy; check the tab too.
        let keepsNothing = isPrivate || (tab?.isPrivate ?? false)
        let scope = keepsNothing ? .page : (answer.scope ?? (answer.remember ? .site : .page))
        // Another window can save an answer while this question is visible. A stale Allow must
        // neither start capture nor leave a page answer that comes back when the block is removed.
        if let permission = SitePermission(rawValue: subject), permission.supportsOneDay,
           !ignoresTemporary(profile), let saved = kept(action(subject, origin: origin, profile: profile), for: tab) {
            guard answer.action != "deny" else { return false }
            if permission == .screen { return DisplayCaptureChoice(action: saved) == DisplayCaptureChoice(answer) }
            return saved == "allow"
        }
        if scope == .site, !keepsNothing {
            remember(answer.action, subject: subject, origin: origin, profile: profile)
            // The site's other open pages hear it, as from Site Controls. An embedded frame's own answer ends nothing
            // live: the cut is the whole page's, and would end the page's own call.
            if !origin.contains("|embed:"), let permission = permission(of: subject) {
                choiceChanged.send((permission, origin))
            }
        } else if scope == .oneDay, !keepsNothing, answer.action != "deny",
                  let permission = SitePermission(rawValue: subject), permission.supportsOneDay,
                  !ignoresTemporary(profile),
                  rememberTemporary(answer.action, subject: subject, origin: origin, profile: profile) {
            // Kept as a temporary grant; the grant's expiry clears the page answers when it lapses.
        } else if let tab, keepsPageAnswer {
            tab.permissionAnswers.note(answer.action, key: origin, kind: pageSubject ?? subject)
        }
        // Allowed: say where to take it back (#545). Blocking needs no note; the page simply doesn't get it.
        if answer.action != "deny" {
            PermissionToast.show(subject, remembered: scope == .site && !keepsNothing, temporary: scope == .oneDay && !keepsNothing,
                                 origin: origin, tab: tab)
        }
        return answer.action != "deny"
    }

    static func actions(origin: String, profile: UUID) -> [String: String] {
        var found: [String: String] = [:]
        for (key, action) in stored(in: profile) where key.hasPrefix(origin + "|") {
            found[String(key.dropFirst(origin.count + 1))] = action
        }
        return found
    }

    /// Origins with an answer under `prefix` (e.g. "handoff:<rule UUID>"), sorted.
    static func sites(prefix: String, profile: UUID) -> [String] { decisions(prefix: prefix, profile: profile).map(\.origin) }

    /// The same origins with their actions, sorted. Only place the key is split.
    static func decisions(prefix: String, profile: UUID) -> [(origin: String, action: String)] {
        stored(in: profile).compactMap { key, action in
            let parts = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[1].hasPrefix(prefix) else { return nil }
            return (String(parts[0]), action)
        }.sorted { $0.origin < $1.origin }
    }

    /// Forgets every answer under `prefix` in every profile: a download rule's answers go with the rule, whichever
    /// profile gave them (#802). The profiles come from the keys themselves, so one removed without its cleanup is
    /// found too.
    static func forgetAnswers(prefix: String) {
        let families = [ProfileKey.sitePermissions.rawValue, ProfileKey.sitePermissionActions.rawValue]
        let profiles = Set(defaults.dictionaryRepresentation().keys.compactMap { name -> UUID? in
            for family in families {
                if name == family { return Profile.defaultID }
                let start = family + "."
                if name.hasPrefix(start) { return UUID(uuidString: String(name.dropFirst(start.count))) }
            }
            return nil
        })
        for profile in profiles {
            var now = stored(in: profile)
            for (key, _) in now where key.split(separator: "|", maxSplits: 1).last.map(String.init)?.hasPrefix(prefix) == true {
                now[key] = nil
            }
            setStored(now, in: profile)
        }
    }

    private static func allowed(_ action: String?) -> Bool? { action.map { $0 != "deny" } }
    static func kind(_ type: WKMediaCaptureType) -> String {
        switch type {
        case .camera: "camera"
        case .microphone: "microphone"
        default: "cameraAndMicrophone"
        }
    }

    /// Answers kept before were under the host alone, so one given to http://localhost:62699 also let in
    /// http://localhost:62700 and https://localhost. Which origin was actually asked can't be known now, so every
    /// Allow (camera, microphone, location, notifications, pop-ups, apps to open) is dropped and the site asks
    /// again. A Don't Allow can't let anything in, so it's kept, for https on the host's own port only: that's the
    /// site it almost always was, and any other just asks. Runs at launch; a key with no "://" is an old one, so
    /// running again finds nothing to do. Nothing but this one entry is touched.
    static func migrateHostOnlyAnswers(profile: UUID) {
        let before = stored(in: profile)
        guard before.keys.contains(where: { !$0.contains("://") }) else { return }
        var after: [String: String] = [:]
        for (k, v) in before where k.contains("://") { after[k] = v }
        let denials: Set<String> = ["camera", "microphone", "cameraAndMicrophone", "location", "notifications"]
        for (k, v) in before where !k.contains("://") && v == "deny" {
            let parts = k.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, denials.contains(parts[1]),
                  let origin = SiteOrigin.make(scheme: "https", host: parts[0], port: nil) else { continue }
            let migrated = "\(origin)|\(parts[1])"
            if after[migrated] == nil { after[migrated] = "deny" }
        }
        setStored(after, in: profile)
    }

    /// Splits a combined camera-and-microphone answer into one per kind; a kind's own answer wins. Runs after
    /// `migrateHostOnlyAnswers`.
    static func migrateMediaAnswers(profile: UUID) {
        var now = stored(in: profile)
        let legacy = now.keys.filter { $0.hasSuffix("|cameraAndMicrophone") }
        guard !legacy.isEmpty else { return }
        for key in legacy {
            let origin = String(key.dropLast("|cameraAndMicrophone".count))
            let action = now[key]
            for kind in ["camera", "microphone"] where now["\(origin)|\(kind)"] == nil {
                now["\(origin)|\(kind)"] = action
            }
            now[key] = nil
        }
        setStored(now, in: profile)
    }

    /// What an answer is kept under. A frame from the page's own origin asks as the page. One from elsewhere (a call
    /// embedded with allow="camera") asks as itself on that page only, kept under "page|embed:frame", so an answer
    /// it got on one site never lets it in on another, nor one the frame's own site got. With no page origin to keep
    /// that under (a file: page), nil: asked every time.
    static func answerKey(frame: String?, page: String?) -> String? {
        guard let frame, let page else { return nil }
        return frame == page ? frame : "\(page)|embed:\(frame)"
    }

    /// The page's origin for a question from `tab`'s page. Without a tab to say, the frame is taken as the page.
    private static func page(of tab: Tab?, frame: String?) -> String? {
        guard let tab else { return frame }
        return SiteOrigin.of(tab.url)
    }

    /// How a question names who asks: the site, or for an embedded frame, it and the page it's on.
    static func askerName(frame: String?, page: String?) -> String {
        guard let frame, frame != page else { return askerName(frame) }
        guard let page else {
            return String(localized: "Embedded content from \(SiteOrigin.label(frame))", comment: "Who asks, in a site's permission question, for a frame from another site on a page with no site. The placeholder is the frame's site.")
        }
        return String(localized: "Embedded content from \(SiteOrigin.label(frame)) on \(SiteOrigin.label(page))", comment: "Who asks, in a site's permission question, for a frame from another site: the frame's site, then the page's site it's on.")
    }

    private static func action(for allowed: Bool?) -> String? { allowed.map { $0 ? "allow" : "deny" } }

    /// A site's kept answer wins over an active one-day grant, which wins over a page's one-time answer.
    static func knownAnswer(site: Bool?, page: Bool?, temporary: Bool = false) -> PermissionAnswer? {
        if let site { return PermissionAnswer(action: site ? "allow" : "deny", remember: true, scope: .site) }
        if temporary { return PermissionAnswer(action: "allow", remember: false, scope: .oneDay) }
        return page.map { PermissionAnswer(action: $0 ? "allow" : "deny", remember: false, scope: .page) }
    }

    /// The keys for these kinds on a site's own page: its own answers and those of frames from elsewhere on it.
    private static func keys(_ kinds: [String], on origin: String, profile: UUID) -> [String] {
        let suffixes = kinds.map { "|" + $0 }
        return stored(in: profile).keys.filter { k in
            kinds.contains { k == "\(origin)|\($0)" } || (k.hasPrefix(origin + "|embed:") && suffixes.contains { k.hasSuffix($0) })
        }
    }

    /// Camera and microphone answers given on a site's page: its own, and those of frames from elsewhere on it.
    static func mediaDecisions(origin: String, profile: UUID) -> [Bool] {
        let at = SitePermissions.now()
        let store = stored(in: profile)
        let temp = ignoresTemporary(profile) ? [:] : temporaryStored(in: profile).filter { $0.value.isActive(at: at) }
        let kinds = ["camera", "microphone"]
        let permanent = Set(keys(kinds, on: origin, profile: profile))
        let temporary = Set(temp.keys.filter { key in
            guard let (originKey, subject) = splitTemporaryKey(key), kinds.contains(subject) else { return false }
            return originKey == origin || originKey.hasPrefix(origin + "|embed:")
        })
        return permanent.union(temporary).sorted().compactMap { key in
            if let action = store[key] { return allowed(action) }
            return temp[key] != nil ? true : nil
        }
    }

    /// Location answers given on a site's page, its frames' included.
    static func locationDecisions(origin: String, profile: UUID) -> [Bool] {
        let at = SitePermissions.now()
        let store = stored(in: profile)
        let temp = ignoresTemporary(profile) ? [:] : temporaryStored(in: profile).filter { $0.value.isActive(at: at) }
        let kinds = ["location"]
        let permanent = Set(keys(kinds, on: origin, profile: profile))
        let temporary = Set(temp.keys.filter { key in
            guard let (originKey, subject) = splitTemporaryKey(key), kinds.contains(subject) else { return false }
            return originKey == origin || originKey.hasPrefix(origin + "|embed:")
        })
        return permanent.union(temporary).sorted().compactMap { key in
            if let action = store[key] { return allowed(action) }
            return temp[key] != nil ? true : nil
        }
    }

    /// A combined camera-and-microphone request is answered only when both are kept; a no in either is a no.
    /// A site's kept answer about the camera or microphone, ignoring temporary grants.
    static func permanentDecision(origin: String, type: WKMediaCaptureType, profile: UUID) -> Bool? {
        let now = stored(in: profile)
        let types = mediaTypes(for: type)
        let answers = types.compactMap { allowed(now["\(origin)|\(kind($0))"]) }
        guard answers.count == types.count else { return nil }
        return answers.allSatisfy { $0 }
    }

    /// A site's kept screen-sharing action, ignoring temporary grants.
    static func permanentScreenAction(origin: String, profile: UUID) -> String? {
        action(PermissionSubject.screen, origin: origin, profile: profile)
    }

    /// A site's kept answer about the camera or microphone, ignoring temporary grants.
    static func decision(origin: String, type: WKMediaCaptureType, profile: UUID) -> Bool? {
        let types = mediaTypes(for: type)
        let store = stored(in: profile)
        let at = SitePermissions.now()
        let temporary = ignoresTemporary(profile) ? [:] : temporaryStored(in: profile)
        let answers = types.compactMap { type -> Bool? in
            let kind = kind(type)
            if let action = store["\(origin)|\(kind)"] { return allowed(action) }
            if let grant = temporary["\(origin)|\(kind)"], grant.isActive(at: at) { return true }
            return nil
        }
        guard answers.count == types.count else { return nil }
        return answers.allSatisfy { $0 }
    }

    static func remember(_ allowed: Bool, origin: String, type: WKMediaCaptureType, profile: UUID) {
        let at = SitePermissions.now()
        var now = stored(in: profile)
        for type in mediaTypes(for: type) { now["\(origin)|\(kind(type))"] = action(for: allowed) }
        writeStored(now, in: profile)
        let beforeTemp = temporaryStored(in: profile)
        let removed = Set(mediaTypes(for: type).flatMap { type in
            SitePermission(rawValue: kind(type)).map {
                temporaryKeys(for: $0, on: origin, profile: profile, includeExpired: true, now: at)
            } ?? []
        }).sorted()
        if !removed.isEmpty {
            var temp = beforeTemp
            for key in removed { temp[key] = nil }
            writeTemporaryStore(temp, in: profile)
            rescheduleTemporaryExpiry(now: at)
        }
        changed.send()
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
    }

    /// Every remembered answer for one site: kind ("camera", "location", "notifications"…) to allowed or not.
    static func choices(origin: String, profile: UUID) -> [String: Bool] {
        var found: [String: Bool] = [:]
        for (key, action) in actions(origin: origin, profile: profile) { found[key] = allowed(action) }
        return found
    }

    /// Forgets everything about a site, notifications included.
    static func forgetEverything(origin: String, profile: UUID) {
        let at = SitePermissions.now()
        var now = stored(in: profile)
        for k in now.keys where k.hasPrefix(origin + "|") { now[k] = nil }
        writeStored(now, in: profile)
        let beforeTemp = temporaryStored(in: profile)
        let removed = beforeTemp.keys.filter { $0.hasPrefix(origin + "|") }.sorted()
        if !removed.isEmpty {
            var temp = beforeTemp
            for k in removed { temp[k] = nil }
            writeTemporaryStore(temp, in: profile)
            rescheduleTemporaryExpiry(now: at)
        }
        asked[profile] = asked[profile]?.filter { !$0.hasPrefix(origin + "|") }
        changed.send()
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
        tellPages(of: origin)
    }

    /// Nothing is kept for the site now: every open page of it loses what that kept away.
    private static func tellPages(of origin: String) {
        for permission in SitePermission.allCases { choiceChanged.send((permission, origin)) }
    }

    /// Whose row an answer is on: its own kind's, or Open apps for one app's ("app:zoommtg").
    private static func permission(of subject: String) -> SitePermission? {
        SitePermission(rawValue: subject) ?? (subject.hasPrefix("app:") ? .apps : nil)
    }

    struct SavedAnswers {
        let permanent: [String: String]
        let temporary: [String: TemporaryGrant]
    }

    static func answers(in profiles: [UUID]) -> [UUID: SavedAnswers] {
        Dictionary(uniqueKeysWithValues: Set(profiles).map { profile in
            (profile, SavedAnswers(permanent: stored(in: profile), temporary: temporaryStored(in: profile)))
        })
    }

    /// Changes from a backup reach open pages as if made in Settings.
    static func answersReplaced(since before: [UUID: SavedAnswers]) {
        let at = now()
        var changes: [(permission: SitePermission, origin: String, profile: UUID)] = []
        var ended: [(SitePermission, String, UUID)] = []
        var temporaryChanged = false, permanentChanged = false
        for (profile, old) in before {
            cached[profile] = nil
            cachedTemporary[profile] = nil
            let permanent = stored(in: profile)
            let temporary = temporaryStored(in: profile)
            var keys: Set<String> = Set(old.permanent.keys).union(permanent.keys).filter { old.permanent[$0] != permanent[$0] }
            if !keys.isEmpty { permanentChanged = true }
            if old.temporary != temporary, !ignoresTemporary(profile) {
                temporaryChanged = true
                let removed = old.temporary.keys.filter { temporary[$0] == nil }
                ended += temporaryEndSignals(for: removed, profile: profile)
                for (key, grant) in temporary where grant.isActive(at: at) && permanent[key] == nil {
                    if old.temporary[key]?.isActive(at: at) != true { keys.insert(key) }
                }
            }
            var seen: Set<String> = []
            for key in keys {
                let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
                guard parts.count == 2, let permission = permission(of: parts[1]),
                      seen.insert("\(parts[0])|\(permission.rawValue)").inserted else { continue }
                changes.append((permission, parts[0], profile))
            }
        }
        guard permanentChanged || temporaryChanged else { return }
        if temporaryChanged { rescheduleTemporaryExpiry(now: at) }
        changed.send()
        for change in changes { tellChange(change.permission, origin: change.origin, profile: change.profile) }
        for signal in ended { temporaryEnded.send(signal) }
    }

    /// Sites (origins) with a remembered choice of any kind, or an active one-day grant.
    static func sites(profile: UUID) -> Set<String> {
        let at = SitePermissions.now()
        var origins = Set(stored(in: profile).keys.compactMap { $0.split(separator: "|").first.map(String.init) })
        if !ignoresTemporary(profile) {
            for (key, grant) in temporaryStored(in: profile) where grant.isActive(at: at) {
                if let origin = key.split(separator: "|").first { origins.insert(String(origin)) }
            }
        }
        return origins
    }

    static func forgetAll(profile: UUID) {
        let at = SitePermissions.now()
        let origins = sites(profile: profile)
        let beforeTemp = temporaryStored(in: profile)
        let removed = beforeTemp.keys.sorted()
        defaults.removeObject(forKey: key(in: profile))
        defaults.removeObject(forKey: actionsKey(in: profile))
        defaults.removeObject(forKey: temporaryKey(in: profile))
        cached[profile] = nil
        cachedTemporary[profile] = nil
        held?[profile] = nil
        heldTemporary?[profile] = nil
        asked[profile] = nil
        if !removed.isEmpty { rescheduleTemporaryExpiry(now: at) }
        changed.send()
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
        origins.forEach(tellPages)
    }

    /// A site's kept location answer, ignoring temporary grants.
    static func permanentLocation(origin: String, profile: UUID) -> Bool? {
        allowed(action(PermissionSubject.location, origin: origin, profile: profile))
    }

    /// A site's answer about your location, if it ever asked.
    static func location(origin: String, profile: UUID) -> Bool? {
        allowed(effectiveAction(PermissionSubject.location, origin: origin, profile: profile))
    }

    /// Frames from elsewhere on the site's page forget theirs too.
    static func forgetLocation(origin: String, profile: UUID) {
        let at = SitePermissions.now()
        var now = stored(in: profile)
        for k in keys(["location"], on: origin, profile: profile) { now[k] = nil }
        writeStored(now, in: profile)
        let beforeTemp = temporaryStored(in: profile)
        let removed = temporaryKeys(for: .location, on: origin, profile: profile, includeExpired: true, now: at)
        if !removed.isEmpty {
            var temp = beforeTemp
            for key in removed { temp[key] = nil }
            writeTemporaryStore(temp, in: profile)
            rescheduleTemporaryExpiry(now: at)
        }
        changed.send()
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
        choiceChanged.send((.location, origin))
    }

    /// "Ask again" for the camera and microphone only: location, notifications and apps to open each have their own
    /// row, and stay as they are. Frames from elsewhere on the site's page forget theirs too.
    static func forget(origin: String, profile: UUID) {
        let at = SitePermissions.now()
        var now = stored(in: profile)
        for k in keys(["camera", "microphone", "cameraAndMicrophone"], on: origin, profile: profile) { now[k] = nil }
        writeStored(now, in: profile)
        let beforeTemp = temporaryStored(in: profile)
        let removed = Set(
            temporaryKeys(for: .camera, on: origin, profile: profile, includeExpired: true, now: at)
            + temporaryKeys(for: .microphone, on: origin, profile: profile, includeExpired: true, now: at)
        ).sorted()
        if !removed.isEmpty {
            var temp = beforeTemp
            for key in removed { temp[key] = nil }
            writeTemporaryStore(temp, in: profile)
            rescheduleTemporaryExpiry(now: at)
        }
        changed.send()
        for signal in temporaryEndSignals(for: removed, profile: profile) {
            temporaryEnded.send(signal)
        }
        choiceChanged.send((.camera, origin))
        choiceChanged.send((.microphone, origin))
    }

    /// A site's kept notifications answer, ignoring temporary grants.
    static func permanentNotifications(origin: String, profile: UUID) -> Bool? {
        allowed(action(PermissionSubject.notifications, origin: origin, profile: profile))
    }

    /// Notifications: nil until the site has asked and you've answered.
    static func notifications(origin: String, profile: UUID) -> Bool? {
        allowed(effectiveAction(PermissionSubject.notifications, origin: origin, profile: profile))
    }

    static func setNotifications(_ allowed: Bool?, origin: String, profile: UUID) {
        remember(action(for: allowed), subject: PermissionSubject.notifications, origin: origin, profile: profile)
    }

    /// Default for asking before a site's first download. Off, as in Chrome, Arc and Edge.
    static let asksBeforeDownloadsByDefault = false

    static var asksBeforeDownloads: Bool {
        get { defaults.object(forKey: "SiteAsksBeforeDownloads") as? Bool ?? asksBeforeDownloadsByDefault }
        set { defaults.set(newValue, forKey: "SiteAsksBeforeDownloads") }
    }

    /// Whether a page with no site (about:blank, data:) may download. Local files always may; with asking on there is
    /// no site to ask about, so no.
    static func pageWithoutSiteMayDownload(isFile: Bool) -> Bool {
        isFile || !asksBeforeDownloads
    }

    /// Site's Allow or Block, else the page's one-time answer, else nil.
    static func downloads(origin: String, tab: Tab? = nil, profile: UUID) -> Bool? {
        allowed(action(PermissionSubject.downloads, origin: origin, profile: profile))
            ?? tab?.permissionAnswers.answer(key: origin, kind: PermissionSubject.downloads)
    }

    /// Whether a site's own scripts may talk to a program listening on this Mac. There is no question to ask: the
    /// answer is the switch in Site Controls, and it counts only while the master setting is on (`LocalReceivers`).
    static func localReceivers(origin: String, profile: UUID) -> Bool {
        action(PermissionSubject.localReceivers, origin: origin, profile: profile) == "allow"
    }

    /// Turns that on or off for one origin. Off forgets the answer, so the site is back where it started rather than
    /// carrying a block.
    static func setLocalReceivers(_ allowed: Bool, origin: String, profile: UUID) {
        remember(allowed ? "allow" : nil, subject: PermissionSubject.localReceivers, origin: origin, profile: profile)
    }

    /// Allows one download from a blocked notice, for the page only. A site Block still wins, so each further file
    /// needs its own click.
    static func allowThisDownload(origin: String, tab: Tab?) {
        tab?.permissionAnswers.note("allow", key: origin, kind: PermissionSubject.downloads)
    }

    /// Whether this site may download, asking on its first one. Put off or no window means refused. With asking off
    /// in Settings, unanswered sites download freely; a kept Block still refuses. `asking` is false for page-started
    /// downloads, which never get a question. `frameSites`: for a frame's file, the frame's own sites, whose Block
    /// refuses it too; the question names the page's site, as in Safari and Chrome.
    static func downloadsAllowed(origin: String, frameSites: [String] = [], window: NSWindow?, isPrivate: Bool, tab: Tab? = nil,
                                 asking: Bool = true, profile: UUID) async -> Bool {
        if frameSites.contains(where: { $0 != origin && downloads(origin: $0, tab: tab, profile: profile) == false }) { return false }
        if let known = downloads(origin: origin, tab: tab, profile: profile) { return known }
        guard asking else { return true }
        // Asking off: same as before sites were asked. A kept Block above still wins.
        guard asksBeforeDownloads else { return true }
        noteAsked(.downloads, origin: origin, isPrivate: isPrivate, profile: profile)
        guard let controller = WindowManager.shared.promptHost(for: window) else { return false }
        let answer = await PermissionPrompt.ask(host: askerName(origin), origin: origin, what: "files",
                                                symbol: "arrow.down.circle", in: controller, tab: tab,
                                                title: String(localized: "Allow downloads from this site", comment: "A site's permission question, without its question mark. The site is sending a file."),
                                                actions: [.deny, .allow], canRemember: true,
                                                answered: {
                                                    knownAnswer(site: downloads(origin: origin, profile: profile),
                                                                page: tab?.permissionAnswers.answer(key: origin, kind: PermissionSubject.downloads))
                                                })
        guard let answer else { return false }
        return rememberAnswer(answer, subject: PermissionSubject.downloads, origin: origin, tab: tab, isPrivate: isPrivate,
                              profile: profile)
    }

    /// Whether a site may open links for another app (zoommtg:, itms-apps:): Allow or Block kept for the site, chosen
    /// in Site Controls or Settings, comes first; else yes for an app it was told Always Open to on its question;
    /// else nil, asked each time.
    static func appDecision(origin: String, scheme: String, profile: UUID) -> Bool? {
        let now = stored(in: profile)
        if let site = now["\(origin)|\(PermissionSubject.apps)"] { return allowed(site) }
        return allowed(now["\(origin)|\(PermissionSubject.app(scheme))"])
    }

    static func opensApp(origin: String, scheme: String, profile: UUID) -> Bool {
        appDecision(origin: origin, scheme: scheme, profile: profile) == true
    }

    /// Always Open on a site's question: that one app, for that site.
    static func allowOpeningApp(origin: String, scheme: String, profile: UUID) {
        remember("allow", subject: PermissionSubject.app(scheme), origin: origin, profile: profile)
    }

    /// Pop-ups are blocked unless Always Allow was chosen. The yes is kept as "automatic" (normal pop-up routing),
    /// not "allow".
    static func popups(origin: String, profile: UUID) -> Bool {
        allowed(action(PermissionSubject.popups, origin: origin, profile: profile)) == true
    }

    static func setPopups(_ allowed: Bool?, origin: String, profile: UUID) {
        remember(allowed.map { $0 ? "automatic" : "deny" }, subject: PermissionSubject.popups, origin: origin, profile: profile)
    }

    /// `WebRTCProtection`: the site's Allow or Block, nil to follow the setting.
    static func webRTC(origin: String, profile: UUID) -> Bool? { allowed(stored(in: profile)["\(origin)|webRTC"]) }

    /// Every site's notification choice by origin, for the page script: it knows the answer before the page asks.
    static func notificationDecisions(profile: UUID) -> [String: Bool] {
        let at = SitePermissions.now()
        let store = stored(in: profile)
        var keys = Set(store.keys.filter { $0.hasSuffix("|notifications") })
        let temp = ignoresTemporary(profile) ? [:] : temporaryStored(in: profile).filter { $0.value.isActive(at: at) }
        for key in temp.keys {
            if let (_, subject) = splitTemporaryKey(key), subject == PermissionSubject.notifications { keys.insert(key) }
        }
        var out: [String: Bool] = [:]
        for key in keys {
            if let action = store[key] { out[String(key.dropLast("|notifications".count))] = allowed(action) }
            else if temp[key] != nil { out[String(key.dropLast("|notifications".count))] = true }
        }
        return out
    }

    // MARK: Site Controls' rows

    /// Sites that asked for something this session, answered or not ("origin|kind"), so Site Controls shows the row
    /// even when the question went by unanswered, one set per profile (#802). Never a private window's: it remembers
    /// nothing about a site.
    private static var asked: [UUID: Set<String>] = [:]

    /// The site at `origin` asked for `permission`: its row shows in Site Controls from now on, this session.
    static func noteAsked(_ permission: SitePermission, origin: String?, isPrivate: Bool, profile: UUID) {
        guard let origin, !isPrivate else { return }
        asked[profile, default: []].insert("\(origin)|\(permission.rawValue)")
    }

    static func hasAsked(_ permission: SitePermission, origin: String, profile: UUID) -> Bool {
        asked[profile]?.contains("\(origin)|\(permission.rawValue)") == true
    }

    /// A site's permissions in Settings › Privacy › Sites: the ones with an answer kept, and those the editor was
    /// just changed to. A permission a site never asked for has nothing to show.
    static func rows(origin: String, recentlyChanged: Set<String>, profile: UUID) -> [SitePermission] {
        SitePermission.allCases.filter {
            hasDecision($0, origin: origin, profile: profile) || recentlyChanged.contains("\(origin)|\($0.rawValue)")
        }
    }


    /// The answers a permission is kept under on a site's page: its own, and those of frames from elsewhere on it.
    /// Apps to open also count the one app a site was told Always Open to ("origin|app:zoommtg").
    private static func keys(for permission: SitePermission, on origin: String, profile: UUID) -> [String] {
        let own = keys(permission.kinds, on: origin, profile: profile)
        guard permission == .apps else { return own }
        return own + stored(in: profile).keys.filter { $0.hasPrefix(origin + "|app:") }
    }

    /// Whether anything is kept for `permission` on the site's page, including an active one-day grant.
    static func hasDecision(_ permission: SitePermission, origin: String, profile: UUID) -> Bool {
        !keys(for: permission, on: origin, profile: profile).isEmpty
            || !temporaryKeys(for: permission, on: origin, profile: profile).isEmpty
    }

    /// Site Controls state: Ask with nothing kept, Allow when every kept answer is yes, else Block. WebRTC reads its
    /// own kept answer, and Ask when the protection is on with nothing kept.
    static func choice(_ permission: SitePermission, origin: String, profile: UUID) -> PermissionChoice {
        if permission == .webRTC { return WebRTCProtection.choice(origin: origin, in: nil, profile: profile) }
        let at = SitePermissions.now()
        let store = stored(in: profile)
        let permanent = Set(keys(for: permission, on: origin, profile: profile))
        let temp = ignoresTemporary(profile) ? [:] : temporaryStored(in: profile).filter { $0.value.isActive(at: at) }
        let kinds = Set(permission.kinds)
        let temporary = Set(temp.keys.filter { key in
            guard let (originKey, subject) = splitTemporaryKey(key), kinds.contains(subject) else { return false }
            return originKey == origin || originKey.hasPrefix(origin + "|embed:")
        })
        return PermissionChoice(answers: permanent.union(temporary).sorted().compactMap { key in
            if let action = store[key] { return allowed(action) }
            return temp[key] != nil ? true : nil
        })
    }

    /// Ask forgets every answer kept for it on the site's page, its frames' too. Allow or Block is kept for the site,
    /// for both camera and microphone at once, and for every frame from elsewhere that answered there before.
    static func setChoice(_ choice: PermissionChoice, for permission: SitePermission, origin: String, profile: UUID,
                          now: Date? = nil) {
        let at = now ?? SitePermissions.now()
        if choice != .ask { expireBeforeGranting(in: profile, at: at) }
        let previousTemp = temporaryStored(in: profile)
        let oldTempKeys = temporaryKeys(for: permission, on: origin, profile: profile, includeExpired: true, now: at)
        var store = stored(in: profile)
        let existing = keys(for: permission, on: origin, profile: profile)
        var embeddedOrigins = Set<String>()
        for k in existing where k.hasPrefix(origin + "|embed:") {
            if let (originKey, _) = splitTemporaryKey(k), originKey.contains("|embed:") { embeddedOrigins.insert(originKey) }
        }
        for k in oldTempKeys {
            if let (originKey, _) = splitTemporaryKey(k), originKey.contains("|embed:") { embeddedOrigins.insert(originKey) }
        }
        for k in existing { store[k] = nil }
        if let allowed = choice.allowed {
            let permanentAction = allowed && permission == .popups ? "automatic" : action(for: allowed)
            // Frames from elsewhere keep a key of their own; the site's own answer is one key for the permission.
            for embedded in embeddedOrigins { store["\(embedded)|\(permission.primaryKind)"] = permanentAction }
            store["\(origin)|\(permission.primaryKind)"] = permanentAction
        }
        writeStored(store, in: profile)
        var temp = previousTemp
        for k in oldTempKeys { temp[k] = nil }
        if Set(temp.keys) != Set(previousTemp.keys) { writeTemporaryStore(temp, in: profile) }
        let removed = oldTempKeys.sorted()
        let signals = temporaryEndSignals(for: removed, profile: profile)
        changed.send()
        if !removed.isEmpty { rescheduleTemporaryExpiry(now: at) }
        if choice == .ask, permission == .webRTC { WebRTCProtection.forgetPutAway(origin: origin) }
        if choice == .ask, permission == .notifications { WebNotifications.shared.forgetPutOff(origin: origin) }
        tellChange(permission, origin: origin, profile: profile)
        for signal in signals { temporaryEnded.send(signal) }
    }

    /// A site's choice changed: its notifications go unless they're allowed, its apps are asked about again, and its
    /// open pages feel it, not just the next one (#545).
    private static func tellChange(_ permission: SitePermission, origin: String, profile: UUID) {
        if permission == .notifications, notifications(origin: origin, profile: profile) != true {
            WebNotifications.shared.removeAll(origin: origin, profile: profile)
        }
        if permission == .apps { ExternalLinks.forgetAnswers(origin: origin) }
        choiceChanged.send((permission, origin))
    }

    /// Rows Site Controls shows for a site: anything asked this session or kept. No notifications or pop-ups in
    /// private windows. WebRTC always shows while protection is on (so calls can be allowed up front), unless WebKit
    /// has no switch for it.
    static func shown(origin: String, isPrivate: Bool, profile: UUID) -> [SitePermission] {
        SitePermission.allCases.filter { permission in
            if isPrivate, !permission.inPrivate { return false }
            if permission == .webRTC {
                guard WebRTCProtection.isAvailable else { return false }
                if WebRTCProtection.isOn { return true }
            }
            return hasDecision(permission, origin: origin, profile: profile) || hasAsked(permission, origin: origin, profile: profile)
        }
    }

    /// Whether the site has its own answer for `permission` (kept, or asked this session) rather than following the
    /// setting. `here` is a private tab's WebRTC choice.
    static func isOwn(_ permission: SitePermission, origin: String, here: Bool? = nil, profile: UUID) -> Bool {
        hasDecision(permission, origin: origin, profile: profile) || hasAsked(permission, origin: origin, profile: profile)
            || (permission == .webRTC && here != nil)
    }

    /// Reset Permissions: the site back to how it started, as if it never asked. Every answer kept for it goes (its
    /// frames' and apps to open included), and its rows with them.
    /// The page an answer key is for: the key itself, or the page an embedded frame's key names.
    static func pageOrigin(ofKey key: String) -> String {
        key.components(separatedBy: "|embed:").first ?? key
    }

    /// `tabs`: the open tabs whose own answers for the site go too.
    static func reset(origin: String, profile: UUID, tabs: @autoclosure () -> [Tab] = LivePermissions.openTabs) {
        // Only this profile's tabs lose their own answer: another profile's page is its own (#802).
        LivePermissions.forgetTabAnswers(origin: origin, in: tabs().filter { $0.profile.id == profile })
        forgetEverything(origin: origin, profile: profile)
        WebNotifications.shared.removeAll(origin: origin, profile: profile)
        ExternalLinks.forgetAnswers(origin: origin)
        WebRTCProtection.forgetPutAway(origin: origin)
        WebNotifications.shared.forgetPutOff(origin: origin)
    }

    #if DEBUG
    /// For tests: forgets which sites asked this session.
    static func forgetAsked() { asked = [:] }
    #endif

    /// What a question names the site as: its label, or "This page" for one with no origin.
    static func askerName(_ origin: String?) -> String {
        origin.map(SiteOrigin.label) ?? String(localized: "This page", comment: "Stands for the site in a question when the page has no host.")
    }

    /// The site's notification answer on `tab`'s page: Allow or Block kept for the site, else the answer given on
    /// this page.
    static func notifications(origin: String, tab: Tab?, profile: UUID) -> Bool? {
        kept(notifications(origin: origin, profile: profile), for: tab)
            ?? tab?.permissionAnswers.answer(key: origin, kind: "notifications")
    }

    /// What you kept for a site; none for AI apps' pages, which are asked and so refused.
    static func kept<Answer>(_ answer: @autoclosure () -> Answer?, for tab: Tab?) -> Answer? {
        tab?.profile.getsYourData == false ? nil : answer()
    }

    /// Asked like the camera, with This time, For One Day or Always on this site to start. A private window never shows
    /// them anyway.
    static func requestNotifications(origin: String, window: NSWindow?, isPrivate: Bool, tab: Tab? = nil,
                                     profile: UUID) async -> Bool? {
        if let known = notifications(origin: origin, tab: tab, profile: profile) { return known }
        guard let controller = WindowManager.shared.promptHost(for: window) else { tab?.noteUnanswered(.permission, "notifications"); return nil }
        let answer = await PermissionPrompt.ask(host: askerName(origin), origin: origin, answerKey: origin, what: "notifications", symbol: "bell.fill", in: controller, tab: tab,
                                                title: String(localized: "Show notifications", comment: "A site's permission question, without its question mark. The site wants to show notifications."),
                                                actions: [.deny, .allow], canRemember: true,
                                                remembersByDefault: remembersByDefault(PermissionSubject.notifications),
                                                scopes: [.page, .oneDay, .site], defaultScope: .site,
                                                answered: {
                                                    knownAnswer(site: kept(permanentNotifications(origin: origin, profile: profile), for: tab),
                                                                page: tab?.permissionAnswers.answer(key: origin, kind: "notifications"),
                                                                temporary: kept(temporaryAction(PermissionSubject.notifications, origin: origin, profile: profile), for: tab) != nil)
                                                })
        guard let answer else { return nil }
        return rememberAnswer(answer, subject: PermissionSubject.notifications, origin: origin, tab: tab, isPrivate: isPrivate,
                              profile: profile)
    }

    /// The location answer for `key` on `tab`'s page: Allow or Block kept, else the answer given on this page.
    private static func location(key: String, tab: Tab?, profile: UUID) -> Bool? {
        kept(location(origin: key, profile: profile), for: tab) ?? tab?.permissionAnswers.answer(key: key, kind: "location")
    }

    /// The camera or microphone answer for `key` on `tab`'s page: Allow or Block kept, else the answer given on
    /// this page.
    private static func decision(key: String, type: WKMediaCaptureType, tab: Tab?, profile: UUID) -> Bool? {
        kept(decision(origin: key, type: type, profile: profile), for: tab)
            ?? tab?.permissionAnswers.answer(key: key, kind: kind(type))
    }

    /// What a page that checks before it asks (`navigator.permissions.query`) is told: the answer it would get, or that
    /// you'd be asked. It asks nothing, and doesn't count as asking. WebKit says which page asks, not which frame.
    static func state(of name: String, origin: String?, page: String?, tab: Tab?, profile: UUID) -> WKPermissionDecision {
        guard let origin, origin == page else { return .prompt }
        let known: Bool? = switch name {
        case "camera": decision(key: origin, type: .camera, tab: tab, profile: profile)
        case "microphone": decision(key: origin, type: .microphone, tab: tab, profile: profile)
        case "geolocation": location(key: origin, tab: tab, profile: profile)
        // As `Notification.permission` says on the same page; a pop-up's shows none.
        case "notifications": tab.flatMap { WebNotifications.alwaysDenies($0) ? false : notifications(origin: origin, tab: $0, profile: profile) }
        default: nil
        }
        return known.map { $0 ? .grant : .deny } ?? .prompt
    }

    /// Location, asked the same way as the camera. A page with no origin to keep it under (file:) is asked every time.
    /// `pageSite`: the page's site when it has no tab (a pop-up's own page).
    static func requestLocation(origin securityOrigin: WKSecurityOrigin, window: NSWindow?, isPrivate: Bool, tab: Tab? = nil,
                                pageSite: String? = nil, profile: UUID) async -> WKPermissionDecision {
        let frame = SiteOrigin.of(securityOrigin), page = pageSite ?? page(of: tab, frame: frame)
        let key = answerKey(frame: frame, page: page)
        if let key, let known = location(key: key, tab: tab, profile: profile) { return known ? .grant : .deny }
        noteAsked(.location, origin: page, isPrivate: isPrivate, profile: profile)
        guard let controller = WindowManager.shared.promptHost(for: window) else { tab?.noteUnanswered(.permission, "location"); return .deny }
        let answer = await PermissionPrompt.ask(host: askerName(frame: frame, page: page), origin: page, answerKey: key, what: "your location",
                                                symbol: "location.fill", in: controller, tab: tab,
                                                title: String(localized: "Use your location", comment: "A site's permission question, without its question mark."),
                                                actions: [.deny, .allow], canRemember: key != nil,
                                                remembersByDefault: remembersByDefault(PermissionSubject.location),
                                                scopes: key != nil ? [.page, .oneDay, .site] : nil, defaultScope: .site,
                                                answered: {
                                                    key.flatMap { key in
                                                        knownAnswer(site: kept(permanentLocation(origin: key, profile: profile), for: tab),
                                                                    page: tab?.permissionAnswers.answer(key: key, kind: "location"),
                                                                    temporary: kept(temporaryAction(PermissionSubject.location, origin: key, profile: profile), for: tab) != nil)
                                                    }
                                                })
        guard let answer else { return .deny }
        guard let key else { return answer.action == "deny" ? .deny : .grant }
        return rememberAnswer(answer, subject: PermissionSubject.location, origin: key, tab: tab, isPrivate: isPrivate,
                              profile: profile) ? .grant : .deny
    }

    static func request(origin securityOrigin: WKSecurityOrigin, type: WKMediaCaptureType, window: NSWindow?, isPrivate: Bool,
                        tab: Tab? = nil, pageSite: String? = nil, profile: UUID) async -> WKPermissionDecision {
        let decision = await decide(frame: SiteOrigin.of(securityOrigin), type: type, window: window, isPrivate: isPrivate, tab: tab,
                                    pageSite: pageSite, profile: profile)
        // Who was given it, for the capture menu's Always Allow.
        let frame = SiteOrigin.of(securityOrigin)
        if decision == .grant, let tab, let key = answerKey(frame: frame, page: page(of: tab, frame: frame)) {
            for type in mediaTypes(for: type) { tab.captureKeys[PermissionSubject.media(type)] = key }
        }
        return decision
    }

    static func decide(frame: String?, type: WKMediaCaptureType, window: NSWindow?, isPrivate: Bool,
                       tab: Tab?, pageSite: String? = nil, profile: UUID) async -> WKPermissionDecision {
        let page = pageSite ?? page(of: tab, frame: frame)
        let key = answerKey(frame: frame, page: page)
        let types = mediaTypes(for: type)
        // Every kind already answered: no question.
        if let key, types.allSatisfy({ decision(key: key, type: $0, tab: tab, profile: profile) != nil }) {
            return types.allSatisfy { decision(key: key, type: $0, tab: tab, profile: profile) == true } ? .grant : .deny
        }
        guard let controller = WindowManager.shared.promptHost(for: window) else {
            // Nowhere to ask (a sign-in popup): deny without keeping it, but note the ask so Site Controls shows a
            // row.
            for type in types where key.flatMap({ decision(key: $0, type: type, tab: tab, profile: profile) }) == nil {
                noteAsked(type == .microphone ? .microphone : .camera, origin: page, isPrivate: isPrivate, profile: profile)
            }
            // A page with no one there says so to the AI app using it.
            tab?.noteUnanswered(.permission, type == .camera ? "camera" : type == .microphone ? "microphone" : "camera and microphone")
            return .deny
        }
        // A no for either kind already settles it; don't ask about the other.
        if let key, types.contains(where: { decision(key: key, type: $0, tab: tab, profile: profile) == false }) { return .deny }
        func existingAnswer(for type: WKMediaCaptureType) -> PermissionAnswer? {
            guard let key else { return nil }
            return knownAnswer(site: kept(permanentDecision(origin: key, type: type, profile: profile), for: tab),
                               page: tab?.permissionAnswers.answer(key: key, kind: kind(type)),
                               temporary: kept(temporaryAction(PermissionSubject.media(type), origin: key, profile: profile), for: tab) != nil)
        }

        var needsCameraGrant = false
        for type in types {
            if let known = existingAnswer(for: type) {
                guard known.action != "deny" else { return .deny }
                if type == .camera { needsCameraGrant = known.scope != .page }
                continue
            }
            noteAsked(type == .microphone ? .microphone : .camera, origin: page, isPrivate: isPrivate, profile: profile)
            let what: String, title: String
            switch type {
            case .camera: (what, title) = ("your camera", String(localized: "Use your camera", comment: "A site's permission question, without its question mark."))
            case .microphone: (what, title) = ("your microphone", String(localized: "Use your microphone", comment: "A site's permission question, without its question mark."))
            // A combined request is asked as the two questions above.
            case .cameraAndMicrophone: continue
            @unknown default: continue
            }
            // Asked in turn like any other question (`PageQuestions`).
            let answer = await PermissionPrompt.ask(host: askerName(frame: frame, page: page), origin: page, answerKey: key, what: what,
                                                    symbol: type == .microphone ? "mic.fill" : "video.fill", in: controller, tab: tab, title: title,
                                                    actions: [.deny, .allow], canRemember: key != nil,
                                                    remembersByDefault: remembersByDefault(PermissionSubject.media(type)),
                                                    scopes: key != nil ? [.page, .oneDay, .site] : nil, defaultScope: .site,
                                                    answered: { existingAnswer(for: type) })
            // Esc or a closed window means "not now".
            guard let answer else { return .deny }
            let isAllowed = key.map {
                rememberAnswer(answer, subject: PermissionSubject.media(type), origin: $0, tab: tab, isPrivate: isPrivate,
                               profile: profile)
            } ?? (answer.action != "deny")
            if !isAllowed { return .deny }
            if type == .camera {
                needsCameraGrant = !isPrivate && tab?.isPrivate != true && (answer.scope == .oneDay || answer.scope == .site)
            }
        }
        // A camera grant can expire or be revoked while the microphone question waits. A pop-up's
        // “This time” answer, on the other hand, is for this request and has no stored grant to check.
        if type == .cameraAndMicrophone, needsCameraGrant, let key,
           decision(origin: key, type: .camera, profile: profile) != true { return .deny }
        return .grant
    }

    /// Screen sharing (getDisplayMedia), offered as in Safari: Don't Allow, Share Screen…, Share Window…. Either
    /// share goes through macOS's ScreenCaptureKit picker, so a kept answer never captures without macOS asking.
    /// "Always" keeps the answer (a no too) for the site, "This time" for the page.
    static func requestDisplayCapture(origin securityOrigin: WKSecurityOrigin, window: NSWindow?, tab: Tab?,
                                      isPrivate inPrivate: Bool = false, pageSite: String? = nil,
                                      profile: UUID) async -> DisplayCaptureChoice {
        let frame = SiteOrigin.of(securityOrigin)
        return await displayCapture(frame: frame, page: pageSite ?? page(of: tab, frame: frame), window: window,
                                    tab: tab, isPrivate: inPrivate, profile: profile)
    }

    private static func displayCapture(frame: String?, page: String?, window: NSWindow?, tab: Tab?,
                                       isPrivate inPrivate: Bool, profile: UUID,
                                       allowDelay: TimeInterval = 0.5) async -> DisplayCaptureChoice {
        // Same key as other questions: the page's site, or a cross-site frame scoped to that page.
        let key = answerKey(frame: frame, page: page)
        let isPrivate = inPrivate || tab?.isPrivate == true
        guard let controller = WindowManager.shared.promptHost(for: window) else {
            noteAsked(.screen, origin: page, isPrivate: isPrivate, profile: profile)
            tab?.noteUnanswered(.permission, "screen sharing")
            return .deny
        }
        if let key, let kept = screenAnswer(key: key, tab: tab, profile: profile) {
            return DisplayCaptureChoice(kept)
        }
        noteAsked(.screen, origin: page, isPrivate: isPrivate, profile: profile)
        // Only a secure top-level page keeps an answer; a cross-site frame may only answer this time.
        let canRemember = key != nil && frame == page && page?.hasPrefix("https://") == true
        let answer = await PermissionPrompt.ask(host: askerName(frame: frame, page: page), origin: page, answerKey: key, what: "your screen", symbol: "rectangle.on.rectangle",
                                                in: controller, tab: tab, title: DisplayCaptureChoice.title,
                                                actions: DisplayCaptureChoice.actions, canRemember: canRemember,
                                                allowDelay: allowDelay,
                                                scopes: canRemember ? [.page, .oneDay, .site] : nil, defaultScope: .page,
                                                answered: {
                                                    key.flatMap { screenAnswer(key: $0, tab: tab, profile: profile) }
                                                })
        guard let answer else { return .deny }
        let choice = DisplayCaptureChoice(answer)
        if let key {
            let scope: PermissionScope = (isPrivate || !canRemember) ? .page : (answer.scope ?? (answer.remember ? .site : .page))
            let response = PermissionAnswer(action: choice.action, remember: scope == .site,
                                            scopeIndex: answer.scopeIndex, choice: answer.choice, scope: scope)
            guard rememberAnswer(response, subject: PermissionSubject.screen, origin: key, tab: tab,
                                 isPrivate: isPrivate, profile: profile) else { return .deny }
        }
        return choice
    }

    #if DEBUG
    static func debugRequestDisplayCapture(frame: String?, page: String? = nil, window: NSWindow?, tab: Tab?,
                                           isPrivate: Bool = false, pageSite: String? = nil,
                                           profile: UUID, allowDelay: TimeInterval = 0.5) async -> DisplayCaptureChoice {
        await displayCapture(frame: frame, page: pageSite ?? page, window: window, tab: tab, isPrivate: isPrivate,
                             profile: profile, allowDelay: allowDelay)
    }
    #endif

    /// The site's kept choice, then an active one-day grant, then the page's.
    private static func screenAnswer(key: String, tab: Tab?, profile: UUID) -> PermissionAnswer? {
        if let site = kept(DisplayCaptureChoice(action: permanentScreenAction(origin: key, profile: profile)), for: tab) {
            return PermissionAnswer(action: site.action, remember: true, scope: .site)
        }
        if let temporary = kept(temporaryAction(PermissionSubject.screen, origin: key, profile: profile), for: tab),
           let action = DisplayCaptureChoice(action: temporary) {
            return PermissionAnswer(action: action.action, remember: false, scope: .oneDay)
        }
        if let page = tab?.permissionAnswers.action(key: key, kind: PermissionSubject.screen),
           let kept = DisplayCaptureChoice(action: page) {
            return PermissionAnswer(action: kept.action, remember: false, scope: .page)
        }
        return nil
    }
}

/// How a screen-sharing question is answered, as WebKit takes it (`WKDisplayCapturePermissionDecision` in
/// WKUIDelegatePrivate.h): no, macOS's picker for a display, or its picker for a window. WebKit has no answer for one
/// picker with both, short of asking nothing first.
enum DisplayCaptureChoice: Int, CaseIterable {
    case deny = 0, screen = 1, window = 2

    /// Allow is the filled button (Share Window…).
    init(_ answer: PermissionAnswer?) {
        switch answer?.action {
        case "allow": self = .window
        case "screen": self = .screen
        default: self = .deny
        }
    }

    /// "allow" means Share Window…, matching the filled button.
    var action: String {
        switch self {
        case .deny: "deny"
        case .screen: "screen"
        case .window: "allow"
        }
    }

    init?(action: String?) {
        switch action {
        case "deny": self = .deny
        case "screen": self = .screen
        case "allow", "window": self = .window
        default: return nil
        }
    }

    static var title: String { String(localized: "Share your screen", comment: "Title of the prompt when a site asks to share the screen.") }

    /// As Safari offers them.
    static var actions: [PermissionAction] {
        [.deny,
         .alternate("screen", screen.buttonTitle),
         PermissionAction(id: "allow", title: window.buttonTitle, isDeny: false, isProminent: true)]
    }

    var buttonTitle: String {
        switch self {
        case .deny: String(localized: "Don’t Allow", comment: "Button on a site's permission question.")
        case .screen: String(localized: "Share Screen…", comment: "Button on a site's question to share the screen: macOS's picker comes up to choose a display.")
        case .window: String(localized: "Share Window…", comment: "Button on a site's question to share the screen: macOS's picker comes up to choose a window.")
        }
    }
}

/// A one-day permission grant: the chosen action and when it lapses.
struct TemporaryGrant: Equatable {
    let action: String
    let expiresAt: Date

    func isActive(at now: Date) -> Bool { expiresAt > now }

    init(action: String, expiresAt: Date) {
        self.action = action
        self.expiresAt = expiresAt
    }

    /// Reads a stored grant. `expiresAt` accepts NSNumber (not a Bool), Int or Double, finite and positive.
    init?(dictionary: [String: Any]) {
        guard let action = dictionary["action"] as? String, !action.isEmpty else { return nil }
        guard let raw = dictionary["expiresAt"], !(raw is Bool) else { return nil }
        let seconds: Double
        if let number = raw as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            seconds = number.doubleValue
        } else if let value = raw as? Int {
            seconds = Double(value)
        } else if let value = raw as? Double {
            seconds = value
        } else {
            return nil
        }
        guard seconds.isFinite, seconds > 0 else { return nil }
        self.init(action: action, expiresAt: Date(timeIntervalSince1970: seconds))
    }

    var dictionary: [String: Any] { ["action": action, "expiresAt": expiresAt.timeIntervalSince1970] }
}

/// A choice in a permission's Site Controls or Settings dropdown, including the one-day grant.
enum PermissionRowChoice: Equatable {
    case ask, oneDay, allow, block

    init(choice: PermissionChoice) {
        switch choice {
        case .ask: self = .ask
        case .allow: self = .allow
        case .block: self = .block
        }
    }

    var permissionChoice: PermissionChoice? {
        switch self {
        case .ask: .ask
        case .oneDay: nil
        case .allow: .allow
        case .block: .block
        }
    }

    var title: String {
        switch self {
        case .ask: PermissionChoice.ask.title
        case .oneDay: String(localized: "For One Day", comment: "Duration choice on a site's permission question: the answer holds for this site for 24 hours, then asks again.")
        case .allow: PermissionChoice.allow.title
        case .block: PermissionChoice.block.title
        }
    }
}

/// Site Controls rows. Camera and microphone are separate.
enum SitePermission: String, CaseIterable {
    case camera, microphone, location, notifications, popups, downloads, apps, installedApp, webRTC, screen
    /// The kinds of answer kept for it.
    var kinds: [String] {
        switch self {
        case .camera: ["camera"]
        case .microphone: ["microphone"]
        case .location: ["location"]
        case .notifications: ["notifications"]
        case .popups: ["popups"]
        case .downloads: ["downloads"]
        case .apps: ["apps"]
        case .installedApp: ["installedApp"]
        case .webRTC: ["webRTC"]
        case .screen: ["screen"]
        }
    }

    /// WebRTC can't be asked about (a page has it at load or not), so only Allow or Block.
    /// WebRTC with the protection off has no Ask: every site has it then, so Ask would read back as Allow.
    @MainActor var choices: [PermissionChoice] {
        self == .webRTC && !WebRTCProtection.isOn ? [.allow, .block] : PermissionChoice.allCases
    }

    /// The one kind a choice made in Site Controls is kept as.
    var primaryKind: String { rawValue }

    /// Allowed in private windows (nothing kept). WebRTC there follows the setting, per tab.
    var inPrivate: Bool { self == .camera || self == .microphone || self == .location || self == .apps || self == .downloads || self == .webRTC || self == .screen }

    var title: String {
        switch self {
        case .camera: String(localized: "Camera", comment: "Row in the site panel's This Site group.")
        case .microphone: String(localized: "Microphone", comment: "Row in the site panel's This Site group.")
        case .location: String(localized: "Location", comment: "Row in the site panel's This Site group.")
        case .notifications: String(localized: "Notifications", comment: "Row in the site panel's This Site group.")
        case .popups: String(localized: "Pop-ups", comment: "Row in the site panel's This Site group.")
        case .downloads: String(localized: "Downloads", comment: "Row in the site panel's This Site group: whether the site may save files.")
        case .apps: String(localized: "Open apps", comment: "Row in the site panel's This Site group: whether the site's links may open apps on this Mac, like Zoom or the App Store.")
        case .installedApp: String(localized: "Open in installed app", comment: "Row in the site panel's This Site group and Settings › Privacy: whether links to the site open in its installed app.")
        case .webRTC: String(localized: "WebRTC", comment: "Row in the site panel's This Site group: whether the site may use WebRTC, which calls need, and which can show sites your real IP address. A name: keep it as it is.")
        case .screen: String(localized: "Screen sharing", comment: "Row in the site panel's This Site group: whether the site may share the screen. macOS still asks which window or display.")
        }
    }
}

extension SitePermission {
    /// The permissions that can be granted for one day, then ask again.
    var supportsOneDay: Bool {
        self == .camera || self == .microphone || self == .location || self == .notifications || self == .screen
    }

    /// The choices a permission row offers; private windows never offer a one-day grant.
    func rowChoices(isPrivate: Bool = false) -> [PermissionRowChoice] {
        supportsOneDay && !isPrivate ? [.ask, .oneDay, .allow, .block] : [.ask, .allow, .block]
    }
}

/// A site's answer for one permission, as Site Controls' dropdown offers it: ask each time (nothing kept), allow, or
/// block.
enum PermissionChoice: CaseIterable {
    case ask, allow, block

    /// From the answers kept: none is Ask, all yes is Allow, and any no is Block.
    init(answers: [Bool]) {
        self = answers.isEmpty ? .ask : answers.allSatisfy { $0 } ? .allow : .block
    }

    /// What's kept for it: nothing for Ask.
    var allowed: Bool? {
        switch self {
        case .ask: nil
        case .allow: true
        case .block: false
        }
    }

    /// A site's permissions in a few words, for the Permissions row: "2 allowed", "1 blocked", "2 allowed, 1 blocked",
    /// or Ask when nothing's decided.
    static func summary(_ choices: [PermissionChoice]) -> String {
        let allowed = choices.filter { $0 == .allow }.count, blocked = choices.filter { $0 == .block }.count
        let allowedText = String(localized: "\(allowed) allowed", comment: "On the Permissions row of the site panel: how many permissions the site has been allowed.")
        let blockedText = String(localized: "\(blocked) blocked", comment: "On the Permissions row of the site panel: how many permissions the site has been blocked from.")
        switch (allowed > 0, blocked > 0) {
        case (true, true): return String(localized: "\(allowedText), \(blockedText)", comment: "On the Permissions row of the site panel: how many allowed, then how many blocked, like “2 allowed, 1 blocked”.")
        case (true, false): return allowedText
        case (false, true): return blockedText
        case (false, false): return PermissionChoice.ask.title
        }
    }

    /// The summary for a narrow panel: how many are decided, either way ("2 set"), or Ask.
    static func shortSummary(_ choices: [PermissionChoice]) -> String {
        let decided = choices.filter { $0 != .ask }.count
        return decided == 0 ? PermissionChoice.ask.title
            : String(localized: "\(decided) set", comment: "On the Permissions row of a narrow site panel: how many permissions have an answer, allowed or blocked.")
    }

    var title: String {
        switch self {
        case .ask: String(localized: "Ask", comment: "A choice in a permission's dropdown in Site Controls: the site asks each time.")
        case .allow: String(localized: "Allow", comment: "A choice in a permission's dropdown in Site Controls: the site may use it.")
        case .block: String(localized: "Block", comment: "A choice in a permission's dropdown in Site Controls: the site may not use it, and isn't asked about.")
        }
    }
}

/// Ends a question whose subject is gone (a held pop-up the page closed). A queued question never shows; one on
/// screen goes as if Esc was pressed.
@MainActor
final class QuestionCancellation {
    private(set) var isCancelled = false
    let changed = Signal<Void>()

    func cancel() {
        guard !isCancelled else { return }
        isCancelled = true
        changed.send()
    }
}

/// "Use your location?", at the top of the page that asked, sliding down from its top edge: the question, the site
/// under it, a Remember checkbox under that, and the answers at the trailing edge, the filled one last. The answer
/// holds for the page that asked unless Remember is checked; Allow or Block for good is also chosen in the site panel
/// or Settings › Privacy. Not answering is easy: the close button (or Cancel, where the question has one), Esc, or a
/// click anywhere else puts it off ("not now"), and so does the tab going to another site. One question at a time per
/// window. It belongs to the tab that asked: it steps aside while another tab is in front and comes back with that
/// tab.
final class PermissionPrompt: FloatingPanelView {
    /// The app's own icon when it's an app that would open, else the request's symbol.
    private let picture = NSImageView()
    private var hasAppIcon = false
    private let request = Label("", font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
    private let asker = Label("", font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    /// The words under the question in place of the site (the files to upload), for VoiceOver to read after it.
    private var detail: String?
    /// Keeps the answer for the site; hidden where nothing can be kept.
    private let remember = Checkbox()
    private var remembers = false
    /// How long the answer holds when a question offers This time, For One Day or Always on this site.
    private let scopePicker = DropdownButton()
    private var scopeOptions: [PermissionScope] = []
    private var offersScopes = false
    private var selectedScope: PermissionScope {
        scopeOptions.indices.contains(scopePicker.selectedIndex) ? scopeOptions[scopePicker.selectedIndex] : .page
    }
    private let closeButton = IconButton(symbol: "xmark", toolTip: String(localized: "Not Now", comment: "Tooltip of the × on a site's permission question."))
    /// Only for a caller's own durations (a download rule's): one dropdown under the question.
    private let duration = DropdownButton()
    /// The pick-only dropdown (where a web address opens).
    private let answerMenu = DropdownButton()
    /// Answers of one kind (where a pop-up opens) as the filled answer: the shown one in one click, the rest from its
    /// chevron's menu.
    private let answerSplit = SplitPillButton()
    private var menuChoices: [PermissionAction] = []
    /// Whether the dropdown only picks (where a web address opens) instead of answering.
    private var hasChooser = false
    /// The site that asked: when the tab goes elsewhere, the question no longer applies.
    private var askingHost = ""
    /// The origin that asked, when there is one: the question goes once the tab is on another origin, even one
    /// on the same host.
    private var askingOrigin: String?
    /// When it came up. Allow takes no click for the first half second, so a page can't ask just as you click
    /// (a "click fast" game) and catch that click on Allow; nor does a click outside put it off that soon.
    var shownAt = Date.distantFuture
    var acceptsAllow: Bool { Date().timeIntervalSince(shownAt) > allowDelay }
    /// How long Allow takes no click; an AI app's question waits a second, as its others do.
    private var allowDelay: TimeInterval = 0.5
    /// No filled answer, and Return answers nothing: for an AI app's question, neither answer is the default.
    private var hasDefault = true
    private var urlToken: SignalToken?
    private var clickMonitor: Any?
    /// Deny first, alternatives in the middle, the prominent answer last.
    private var buttons: [(button: InteractiveView, width: CGFloat)] = []
    private var answer: ((PermissionAnswer?) -> Void)?
    private var monitor: Any?
    /// The tab whose page asked, and the window it's in.
    private weak var askingTab: Tab?
    /// Checked again just before showing, in case the page was answered while this waited.
    var recheck: (() -> PermissionAnswer?)?
    /// Asked with the command bar open: it comes up once the bar has closed (`PageQuestions.barClosed`).
    var waitsForBar = false
    private weak var controller: PromptHost?
    private var tabsToken: SignalToken?
    private var waitingToken: SignalToken?
    var cancelToken: SignalToken?
    /// Count of other waiting questions, hidden when there are none.
    private let moreWaiting = Label("", font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    private var questionsWaiting = 1

    /// Other questions in this window, or nil when this is the only one.
    static func waitingBehind(questionsWaiting: Int) -> Int? {
        questionsWaiting > 1 ? questionsWaiting - 1 : nil
    }

    /// "Other" rather than "behind": each pane of a split can show a card.
    static func waitingLine(questionsWaiting: Int) -> String? {
        guard let behind = waitingBehind(questionsWaiting: questionsWaiting) else { return nil }
        return String(localized: "Other questions in this window: \(behind)", comment: "A line on a site's permission question when another question is also about in the same window, on this page or another pane of a split.")
    }

    /// The question on screen in each window, so it can follow the sidebar.
    private static var shown: [ObjectIdentifier: PermissionPrompt] = [:]
    /// Questions in flight by page and request, so a repeat waits for the first answer.
    private static var inFlight: [String: (id: UUID, task: Task<PermissionAnswer?, Never>)] = [:]
    /// Unanswered questions per window. One shows at a time (see `ask`), and the card shows the count.
    private static var waiting: [ObjectIdentifier: Int] = [:]
    static let waitingChanged = Signal<Void>()

    /// Includes the one on screen.
    static func questionsWaiting(in controller: PromptHost) -> Int { waiting[ObjectIdentifier(controller)] ?? 0 }

    private static func setWaiting(_ count: Int, in controller: PromptHost) {
        let key = ObjectIdentifier(controller)
        if count > 0 { waiting[key] = count } else { waiting[key] = nil }
        waitingChanged.send()
    }

    /// A question is on screen in this window.
    static func isShowing(in controller: PromptHost) -> Bool {
        guard let prompt = shown[ObjectIdentifier(controller)] else { return false }
        return prompt.superview != nil && !prompt.isHidden
    }

    /// Puts the window's question back under the address after the sidebar or the window changed. It never jumps:
    /// riding a sidebar slide (`slide` is its duration, `timing` its curve) it moves with the sidebar, on the same curve; going between
    /// the address and the top of the page, it glides there.
    static func reposition(in controller: PromptHost, slide: TimeInterval? = nil, timing: CAMediaTimingFunction = Tokens.Motion.drawer) {
        guard let prompt = shown[ObjectIdentifier(controller)], prompt.superview != nil, !prompt.isHidden else { return }
        prompt.rePlace(slide: slide, timing: timing) { prompt.place(in: controller) }
    }

    /// Deny first, alternatives in order, the main affirmative last.
    static func actions(for actions: [PermissionAction]) -> [PermissionAction] {
        let ordered = actions.filter(\.isDeny) + actions.filter { !$0.isDeny && !$0.isProminent } + actions.filter { !$0.isDeny && $0.isProminent }
        return ordered.enumerated().map { index, action in
            PermissionAction(id: action.id, title: action.title, isDeny: action.isDeny,
                             isProminent: !action.isDeny && index == ordered.count - 1)
        }
    }

    /// `host` names the site in the question; `origin` is the site it's for (`SiteOrigin`); `answerKey` is the
    /// frame-and-page key from `SitePermissions.answerKey`, or a caller's own: only asks with the same one share a
    /// card. `answered` is checked when it's this question's turn. `onAnswer` hears the card's answer before the next
    /// one's turn, so what it keeps can answer that one too.
    /// `tab` defaults to the front tab. `menu`: answers of one kind as a dropdown that answers (and acts as the
    /// filled answer). `chooser`: a dropdown that only picks, returned as `choice`, with no duration. The Remember
    /// checkbox (`rememberTitle`, else "Remember for this site") shows only when `canRemember`, checked to start when
    /// `remembersByDefault`. `detail` replaces the site line with a sentence. `showsEveryLine`: the question isn't cut
    /// to two lines, and `detail` is a list, each line shown, a long one cut in its middle. A `.cancel` action takes the
    /// close button's place. Nil means Not Now.
    static func ask(host: String, origin: String? = nil, answerKey: String? = nil, what: String, symbol: String, icon: NSImage? = nil,
                    in controller: PromptHost, tab: Tab? = nil, title: String? = nil,
                    actions: [PermissionAction] = [.deny, .allow], menu: [PermissionAction] = [],
                    chooser: [PermissionAction] = [],
                    durations: [String]? = nil,
                    canRemember: Bool = true, remembersByDefault: Bool = false, rememberTitle: String? = nil, detail: String? = nil,
                    showsEveryLine: Bool = false, cancellation: QuestionCancellation? = nil, hasDefault: Bool = true, allowDelay: TimeInterval = 0.5,
                    scopes: [PermissionScope]? = nil, defaultScope: PermissionScope = .page,
                    answered: @escaping () -> PermissionAnswer? = { nil },
                    onAnswer: @escaping (PermissionAnswer) -> Void = { _ in }) async -> PermissionAnswer? {
        let remembers = canRemember && !controller.promptIsPrivate
        if let known = answered() {
            let scope = Self.resolvedScope(known.scope, remember: known.remember, scopes: scopes, remembers: remembers)
            return PermissionAnswer(action: known.action, remember: scope == .site, scopeIndex: known.scopeIndex,
                                    choice: known.choice, scope: scope)
        }
        let request = title ?? String(localized: "Use \(what)", comment: "A site's permission question, without its question mark. Only for a request no caller words itself; the placeholder is in English.")
        let asking = tab ?? controller.promptFrontTab
        // The same question while its card is up waits for that answer. Only for the same tab, frame and privacy.
        let sharedKey = Self.questionKey(origin: origin, answerKey: answerKey, tabID: asking?.id,
                                         isPrivate: tab?.isPrivate ?? controller.promptIsPrivate,
                                         window: ObjectIdentifier(controller), request: request)
        if let before = inFlight[sharedKey] {
            let known = await before.task.value
            guard cancellation?.isCancelled != true else { return nil }
            return known.map {
                let scope = Self.resolvedScope($0.scope, remember: $0.remember, scopes: scopes, remembers: remembers)
                return PermissionAnswer(action: $0.action, remember: scope == .site, scopeIndex: $0.scopeIndex,
                                        choice: $0.choice, scope: scope)
            }
        }
        // Counts as waiting from the moment it's asked, so the tab marker and the card's count include it. Cards take
        // turns in `PageQuestions`.
        let token = UUID()
        let task = Task<PermissionAnswer?, Never> { @MainActor in
            let questionID = UUID()
            if let asking {
                PendingQuestions.enqueue(.init(id: questionID, tabID: asking.id, origin: origin, title: request))
            }
            setWaiting(questionsWaiting(in: controller) + 1, in: controller)
            let answer = await show(host: host, request: request,
                                  symbol: symbol, icon: icon, actions: actions, menu: menu, chooser: chooser,
                                  canRemember: remembers, remembersByDefault: remembersByDefault, rememberTitle: rememberTitle, detail: detail,
                                  showsEveryLine: showsEveryLine, durations: durations, scopes: scopes, defaultScope: defaultScope,
                                  origin: origin, in: controller, tab: tab, cancellation: cancellation,
                                  hasDefault: hasDefault, allowDelay: allowDelay, answered: answered, onAnswer: onAnswer)
            PendingQuestions.answer(questionID)
            setWaiting(max(0, questionsWaiting(in: controller) - 1), in: controller)
            return answer
        }
        inFlight[sharedKey] = (token, task)
        let answer = await task.value
        if inFlight[sharedKey]?.id == token { inFlight[sharedKey] = nil }
        let said = if let answer {
            answer.action == "deny" ? "not allowed" : answer.remember ? "always allowed" : answer.action == "allow" ? "allowed" : "allowed the other way"
        } else { "put off" }
        Diagnostics.note("Asked: \(title ?? "Use \(what)")", site: host, said, isPrivate: controller.promptIsPrivate)
        return answer
    }

    /// Same window, tab, answer key and privacy make the same question; the request last, so different questions from
    /// one frame still stack.
    static func questionKey(origin: String?, answerKey: String?, tabID: UUID?, isPrivate: Bool,
                            window: ObjectIdentifier, request: String) -> String {
        "\(window)|\(tabID?.uuidString ?? "no tab")|\(isPrivate ? "private" : "shared")|\(answerKey ?? origin ?? "no site")|\(request)"
    }

    private static func show(host: String, request: String, symbol: String, icon: NSImage?, actions: [PermissionAction],
                             menu: [PermissionAction], chooser: [PermissionAction], canRemember: Bool, remembersByDefault: Bool = false,
                             rememberTitle: String?, detail: String?, showsEveryLine: Bool,
                             durations: [String]? = nil, scopes: [PermissionScope]? = nil, defaultScope: PermissionScope = .page,
                             origin: String?, in controller: PromptHost, tab: Tab?,
                             cancellation: QuestionCancellation? = nil, hasDefault: Bool = true, allowDelay: TimeInterval = 0.5,
                             answered: @escaping () -> PermissionAnswer? = { nil },
                             onAnswer: @escaping (PermissionAnswer) -> Void) async -> PermissionAnswer? {
        // The held pop-up is gone.
        guard cancellation?.isCancelled != true else { return nil }
        // Never under What's New, where it couldn't be seen: it waits until the notes close.
        await withCheckedContinuation { continuation in
            WhatsNewSheet.afterClosing(in: controller.window) { continuation.resume() }
        }
        guard cancellation?.isCancelled != true else { return nil }
        // Only a closed window gives up. A hidden, minimized or other-Space window keeps the card for when it comes
        // back.
        guard controller.window != nil else { return nil }
        // The asking tab closed while an earlier question waited.
        if let tab, tab.isClosed { return nil }
        let asking = tab ?? controller.promptFrontTab
        // In the space's own color, like every other button in the window.
        let accent = controller.promptAccent
        return await withCheckedContinuation { continuation in
            let prompt = PermissionPrompt(frame: .zero)
            prompt.cancelToken = cancellation?.changed.observe { [weak prompt] in prompt?.finish(nil) }
            prompt.request.stringValue = String(localized: "\(request)?", comment: "A site's permission question: the request, then a question mark, like “Use your camera?”.")
            prompt.detail = detail
            prompt.asker.stringValue = detail ?? host.withoutWWW
            if detail != nil {
                // A sentence wraps; a bare host and a list's lines keep their ends.
                prompt.asker.lineBreakMode = showsEveryLine ? .byTruncatingMiddle : .byWordWrapping
                prompt.asker.usesSingleLineMode = false
                prompt.asker.maximumNumberOfLines = showsEveryLine ? 0 : 2
            }
            if showsEveryLine { prompt.request.maximumNumberOfLines = 0 }
            prompt.askingHost = host
            prompt.askingOrigin = origin
            if let icon {
                prompt.picture.image = icon
                prompt.hasAppIcon = true
            } else {
                // A thin line drawing of what's asked for, in the text's own ink, with nothing behind it: the same
                // glyphs as the rest of the app, not a filled badge.
                let line = symbol.replacingOccurrences(of: ".fill", with: "")
                prompt.picture.image = Tokens.Symbol.image(line, size: Tokens.TypeSize.heading)
                prompt.picture.imageScaling = .scaleNone
                prompt.picture.contentTintColor = Tokens.Color.textPrimary
            }
            prompt.remembers = canRemember && durations == nil
            if canRemember, let scopes, !scopes.isEmpty, durations == nil {
                prompt.scopeOptions = scopes
                prompt.offersScopes = true
                prompt.scopePicker.options = scopes.map { DropdownButton.Option(title: $0.title) }
                prompt.scopePicker.selectedIndex = scopes.firstIndex(of: defaultScope) ?? 0
                prompt.scopePicker.isHidden = false
            } else {
                prompt.scopeOptions = []
                prompt.offersScopes = false
                prompt.scopePicker.isHidden = true
            }
            prompt.remember.isHidden = !prompt.remembers || prompt.offersScopes
            prompt.remember.isOn = prompt.remembers && remembersByDefault
            prompt.remember.title = rememberTitle ?? String(localized: "Remember for this site", comment: "Checkbox on a site's permission question: keeps the answer for the site instead of only this page.")
            prompt.remember.tint = accent
            if let durations {
                prompt.duration.options = durations.map { DropdownButton.Option(title: $0) }
                prompt.duration.selectedIndex = 0
                prompt.duration.isHidden = false
            }
            prompt.hasDefault = hasDefault
            prompt.allowDelay = allowDelay
            let ordered = Self.actions(for: actions).map { action in
                hasDefault ? action : PermissionAction(id: action.id, title: action.title, isDeny: action.isDeny, isProminent: false)
            }
            // Cancel says what the close button would.
            prompt.closeButton.isHidden = ordered.contains(where: \.isCancel)
            let row = ordered.map { action -> PillButton in
                let button = PillButton(title: action.title, style: action.isProminent ? .prominent : .plain)
                if action.isProminent { button.tint = accent }
                button.onClick = { [weak prompt] _ in _ = prompt?.press(action) }
                return button
            }
            prompt.orderedActions = ordered
            for button in row { prompt.addSubview(button) }
            prompt.addSubview(prompt.moreWaiting)
            prompt.buttons = row.map { ($0 as InteractiveView, max($0.fittingWidth, Tokens.Dialog.minButtonWidth)) }
            // Split button that answers (where a pop-up opens); acts as the filled answer.
            if !menu.isEmpty {
                prompt.menuChoices = menu
                prompt.answerSplit.choices = menu.map(\.title)
                prompt.answerSplit.tint = accent
                prompt.answerSplit.accepts = { [weak prompt] in prompt?.acceptsAllow ?? false }
                prompt.answerSplit.onChoose = { [weak prompt] index in
                    guard let prompt, let answer = Self.menuAnswer(menu, index: index, accepts: prompt.acceptsAllow,
                                                                   remember: prompt.remembers && prompt.remember.isOn,
                                                                   scopeIndex: prompt.duration.isHidden ? 0 : prompt.duration.selectedIndex)
                    else { return }
                    prompt.finish(answer)
                }
                prompt.addSubview(prompt.answerSplit)
            }
            // Dropdown that only picks (where a web address opens), under the text. `chosenChoice` is read when a button
            // is pressed.
            if !chooser.isEmpty {
                prompt.hasChooser = true
                prompt.menuChoices = chooser
                prompt.answerMenu.options = chooser.map { DropdownButton.Option(title: $0.title) }
                prompt.addSubview(prompt.answerMenu)
            }
            prompt.setAccessibilityLabel(String(localized: "\(host): \(request)?", comment: "VoiceOver label of a site's permission question: the site, then its request, like “zoom.us: Use your camera?”."))
            prompt.answer = { response in
                if let response { onAnswer(response) }
                continuation.resume(returning: response)
            }
            prompt.askingTab = asking
            prompt.recheck = answered
            prompt.controller = controller
            // Kept current so the card shows how many wait behind it.
            prompt.questionsWaiting = Self.questionsWaiting(in: controller)
            prompt.waitingToken = Self.waitingChanged.observe { [weak prompt] in prompt?.refreshWaiting() }
            controller.promptOverlay.addSubview(prompt)
            prompt.isHidden = true
            prompt.tabsToken = controller.observePromptTabs { [weak prompt] in prompt?.followTab() }
            // The tab went to another site: this question was that site's, so it's put off.
            prompt.urlToken = asking?.changed.observe { [weak prompt, weak asking] change in
                // Follows the page's light or dark look.
                if [.themeColor, .darkPage, .pdf, .settings, .webView].contains(change) { prompt?.matchPage() }
                guard change == .url, let prompt, let url = asking?.url else { return }
                if let origin = prompt.askingOrigin {
                    if SiteOrigin.of(url) != origin { prompt.finish(nil) }
                } else if let now = url.host(), now != prompt.askingHost {
                    prompt.finish(nil)
                }
            }
            prompt.clickMonitor = TouchPress.addMonitor(matching: [.leftMouseDown, .rightMouseDown]) { [weak prompt] event in
                prompt?.clicked(event)
                return event
            }
            prompt.monitor = EventMonitors.add(matching: .keyDown) { [weak prompt] event in
                guard let prompt else { return event }
                return prompt.handle(event)
            }
            if cancellation?.isCancelled == true { prompt.finish(nil); return }
            // Last, once it listens: a tab already gone puts it off here, and that takes down what was just set up.
            prompt.followTab()
        }
    }

    /// Updates the waiting count and the card's height.
    private func refreshWaiting() {
        guard let controller else { return }
        questionsWaiting = Self.questionsWaiting(in: controller)
        guard superview != nil, !isHidden else { return }
        place(in: controller)
        needsLayout = true
    }

    /// Shown while the asking tab is in front (either split side), hidden otherwise, "not now" once the tab closes or
    /// moves window. Waits behind Save password? (`PageQuestions`), and until the command bar closes.
    func followTab() {
        guard answer != nil, let controller else { return }
        guard let tab = askingTab, !tab.isClosed, controller.promptHolds(tab) else { finish(nil); return }
        let inFront = controller.promptShows(tab)
        if inFront, isHidden {
            if let known = recheck?() { finish(known); return }
            if controller.promptIsCovered { waitsForBar = true }
            guard !waitsForBar else { return }
            // Placed hidden so a card over another split pane doesn't block it (`PageQuestions`).
            place(in: controller)
            guard PageQuestions.mayShow(self, in: controller.promptOverlay) else { return }
            controller.clearForPrompt()
            isHidden = false
            // For `isShowing` and the debug bridge.
            Self.shown[ObjectIdentifier(controller)] = self
            slideIn()
            PageQuestions.cameUp(in: controller)
        } else if !inFront, !isHidden {
            isHidden = true
            PageQuestions.turnFreed(in: controller)
        }
    }

    /// Always on the page that asked, at the top in the middle (over the pane that asked, in a split): the same
    /// place whether the sidebar is out or not, so it never moves away from the page it belongs to. With less room under
    /// it than it needs (a lower pane, a low window), it moves up until its answers are in the window.
    private func place(in controller: PromptHost) {
        matchPage()
        surfaceTint = nil
        tintStrength = nil
        isElevated = true
        radius = Tokens.Radius.panel
        let area = askingTab.flatMap { controller.pageFrame(showing: $0) } ?? controller.focusedPaneFrame
        let measured = answersWidth + Self.pad * 2
        let width = CardOverThePage.width(measured: measured, in: area)
        let height = height(for: width), room = controller.promptOverlay.bounds.insetBy(dx: 0, dy: Tokens.Space.x3)
        let top = area.minY + controller.promptTopRoom(for: askingTab) + Tokens.Space.x3
        frame = NSRect(x: round(area.midX - width / 2), y: min(top, max(room.minY, room.maxY - height)), width: width, height: height)
    }

    /// Matches the page's light or dark look, like `PageBar.inkAppearance` (#300): the page's color, else its web
    /// view's appearance, else nil for the window's.
    static func look(pageColor: NSColor?, pageLook: NSAppearance.Name?) -> NSAppearance.Name? {
        PageBar.inkAppearance(on: pageColor) ?? pageLook.map { NSAppearance(named: $0)?.isDark == true ? .darkAqua : .aqua }
    }

    private func matchPage() {
        let name = Self.look(pageColor: askingTab?.pageColor, pageLook: askingTab?.webView?.appearance?.name)
        if appearance?.name != name { appearance = name.flatMap(NSAppearance.init(named:)) }
    }

    /// In from above the page's top edge, eased to a stop, as every notice comes (`slidesFromTop`): something new
    /// arriving, seen now and then, not a key. It never fades up out of the page.
    private func slideIn() {
        // Said once, not each time its tab comes back.
        if shownAt == .distantFuture { Announcement.post(Words.sentences(accessibilityLabel() ?? "", detail), priority: .high) }
        shownAt = Date()
        slidesFromTop = true
        present()
    }

    /// Back up the way it came, then gone.
    private func slideOut() {
        dismiss()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // A long host loses its middle, not its end: the part that says whose site it is stays.
        asker.lineBreakMode = .byTruncatingMiddle
        request.lineBreakMode = .byWordWrapping
        request.usesSingleLineMode = false
        request.maximumNumberOfLines = 2
        closeButton.onClick = { [weak self] _ in self?.finish(nil) }
        scopePicker.isHidden = true
        scopePicker.menuTakesOwnLook = true
        scopePicker.setAccessibilityLabel(String(localized: "Allow for", comment: "VoiceOver label of the duration choice on a site's permission question: how long the answer holds."))
        duration.isHidden = true
        duration.menuTakesOwnLook = true
        answerMenu.menuTakesOwnLook = true
        answerSplit.menuTakesOwnLook = true
        [picture, request, asker, closeButton, remember, scopePicker, duration].forEach { addSubview($0) }
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Takes the keyboard from a click inside it, so Return and Tab are its own.
    override var acceptsFirstResponder: Bool { answer != nil }

    /// The card or one of its controls has the keyboard.
    private var hasFocus: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === self || responder.isDescendant(of: self)
    }

    /// The answers in order, `buttons` beside them.
    private var orderedActions: [PermissionAction] = []

    /// What a button's press answers: nil for Cancel (put off), else the action, kept for the site only when Remember
    /// is shown and checked.
    static func answer(for action: PermissionAction, rememberChecked: Bool, canRemember: Bool,
                       scopeIndex: Int = 0, choice: String? = nil) -> PermissionAnswer? {
        guard !action.isCancel else { return nil }
        let scope: PermissionScope = canRemember && rememberChecked ? .site : .page
        return PermissionAnswer(action: action.id, remember: canRemember && rememberChecked, scopeIndex: scopeIndex,
                                choice: choice, scope: scope)
    }

    /// What a button's press answers when the question offers This time, For One Day or Always on this site; nowhere
    /// the site can't remember, the answer is only for this page.
    static func answer(for action: PermissionAction, scope: PermissionScope, canRemember: Bool,
                       scopeIndex: Int = 0, choice: String? = nil) -> PermissionAnswer? {
        guard !action.isCancel else { return nil }
        let resolved: PermissionScope = canRemember ? scope : .page
        return PermissionAnswer(action: action.id, remember: resolved == .site, scopeIndex: scopeIndex,
                                choice: choice, scope: resolved)
    }

    /// Keeps an answer's scope when the prompt still offers it and can remember; clamps private/unrememberable
    /// answers to this page and preserves Remember-based unsupported prompts.
    static func resolvedScope(_ scope: PermissionScope?, remember: Bool, scopes: [PermissionScope]?,
                              remembers: Bool) -> PermissionScope {
        guard remembers else { return .page }
        guard let scopes else { return scope == .site || remember ? .site : .page }
        if let scope, scopes.contains(scope) { return scope }
        return remember && scopes.contains(.site) ? .site : .page
    }

    enum KeyAction: Equatable {
        case cancel, primary, pass
        /// Tab or Shift-Tab between its controls.
        case next(back: Bool)
    }

    /// Esc always cancels. Return or Enter press the filled answer (or the one Tab reached), and Tab moves, only while
    /// the card has the keyboard: a question that comes up while you type never takes your Return.
    static func keyAction(keyCode: UInt16, modified: Bool, focused: Bool, shift: Bool = false) -> KeyAction {
        if keyCode == 53 { return .cancel }
        guard focused, !modified else { return .pass }
        switch keyCode {
        case 36, 76: return .primary
        case 48: return .next(back: shift)
        default: return .pass
        }
    }

    /// A click while the card is up: anywhere outside it and the address it hangs from puts it off too.
    func clicked(_ event: NSEvent) {
        guard !isHidden, let window, event.window === window else { return }
        // The command bar over it has its own clicks.
        if controller?.promptIsCovered == true { return }
        // The card's dropdown menu draws past the card; clicks on it aren't clicks away.
        if let menu = MenuPanel.current, menu.window === window, menu.bounds.contains(menu.convert(event.locationInWindow, from: nil)) { return }
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else {
            let onAddress = controller?.promptAnchor.map { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false
            // Nor does the second of a double-click whose first brought it up, or an answer to the other pane's question.
            if !onAddress, acceptsAllow, !isOnAnotherQuestion(event) { finish(nil) }
            return
        }
        // A click in the card gives it the keyboard, so Return answers.
        guard !hasFocus else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.answer != nil, !self.hasFocus else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    private func isOnAnotherQuestion(_ event: NSEvent) -> Bool {
        guard let overlay = controller?.promptOverlay else { return false }
        let spot = NSRect(origin: overlay.convert(event.locationInWindow, from: nil), size: NSSize(width: 1, height: 1))
        return PageQuestions.showing(in: overlay, except: self, over: spot) != nil
    }

    /// A key while the card is up.
    func handle(_ event: NSEvent) -> NSEvent? {
        guard !isHidden, event.window === window else { return event }
        // Under notes or the command bar opened after it, or a menu, the card's dropdown's too, the keys are theirs.
        if WhatsNewSheet.isShowing(in: window) || controller?.promptIsCovered == true || MenuPanel.isOpen(in: window) { return event }
        let modified = !event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        switch Self.keyAction(keyCode: event.keyCode, modified: modified, focused: hasFocus, shift: event.modifierFlags.contains(.shift)) {
        case .cancel: finish(nil); return nil
        case .primary:
            // An answer Tab reached takes Return itself.
            guard hasDefault, !answers.contains(where: \.hasKeyboardFocus) else { return event }
            pressPrimary(); return nil
        case .next(let back): moveFocus(back: back); return nil
        case .pass: return event
        }
    }

    private func normalizedAnswer(_ answer: PermissionAnswer) -> PermissionAnswer {
        let scope = Self.resolvedScope(answer.scope, remember: answer.remember,
                                       scopes: offersScopes ? scopeOptions : nil, remembers: remembers)
        return PermissionAnswer(action: answer.action, remember: scope == .site, scopeIndex: answer.scopeIndex,
                                choice: answer.choice, scope: scope)
    }

    @discardableResult
    private func press(_ action: PermissionAction) -> PermissionAnswer? {
        guard action.isDeny || acceptsAllow else { return nil }
        let scopeIndex = duration.isHidden ? 0 : duration.selectedIndex
        let answer: PermissionAnswer?
        if offersScopes {
            answer = Self.answer(for: action, scope: selectedScope, canRemember: remembers,
                                 scopeIndex: scopeIndex, choice: chosenChoice)
        } else {
            answer = Self.answer(for: action, rememberChecked: remember.isOn, canRemember: remembers,
                                 scopeIndex: scopeIndex, choice: chosenChoice)
        }
        finish(answer)
        return answer.map(normalizedAnswer)
    }

    /// What choice `index` of the answering split says: nil in the first half second or for no such choice.
    static func menuAnswer(_ choices: [PermissionAction], index: Int, accepts: Bool, remember: Bool, scopeIndex: Int) -> PermissionAnswer? {
        guard accepts, choices.indices.contains(index) else { return nil }
        return PermissionAnswer(action: choices[index].id, remember: remember, scopeIndex: scopeIndex)
    }

    /// Return: the filled answer, after its first half second like a click.
    private func pressPrimary() {
        guard hasDefault else { return }
        if answersMenu { answerSplit.chooseShown(); return }
        if let index = orderedActions.lastIndex(where: \.isProminent) {
            _ = press(orderedActions[index])
        }
    }

    /// The answers, the split's two parts last.
    private var answers: [InteractiveView] { buttons.map(\.button) + (answersMenu ? [answerSplit.main, answerSplit.more] : []) }

    /// Tab order: Remember, the duration, the answers, the menu that only picks.
    private var focusable: [InteractiveView] {
        ([remember, scopePicker, duration] + answers + (hasChooser ? [answerMenu] : [])).filter { !$0.isHidden && $0.isDescendant(of: self) }
    }

    private func moveFocus(back: Bool) {
        let views = focusable
        guard !views.isEmpty, let window else { return }
        let current = views.firstIndex { window.firstResponder === $0 }
        let next = current.map { (back ? $0 - 1 + views.count : $0 + 1) % views.count } ?? (back ? views.count - 1 : 0)
        window.makeFirstResponder(views[next])
    }

    /// The pick-only dropdown's entry; nil when there isn't one.
    private var chosenChoice: String? {
        guard hasChooser, !menuChoices.isEmpty else { return nil }
        return menuChoices[min(max(0, answerMenu.selectedIndex), menuChoices.count - 1)].id
    }

    private func finish(_ choice: PermissionAnswer?) {
        // A private or one-time question never returns Always, debug answers included.
        let choice = choice.map(normalizedAnswer)
        // The keyboard goes back to the page.
        if hasFocus, let window { window.makeFirstResponder(askingTab?.webView ?? controller?.promptFrontTab?.webView) }
        stopListening()
        let answer = self.answer
        self.answer = nil
        answer?(choice)
        slideOut()
        if let controller { PageQuestions.turnFreed(in: controller) }
    }

    /// Taken away without an answer (its window closed): the page hears "not now" rather than waiting forever.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, answer != nil {
            stopListening()
            let answer = self.answer
            self.answer = nil
            answer?(nil)
        }
    }

    private func stopListening() {
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        if let clickMonitor { TouchPress.removeMonitor(clickMonitor) }
        clickMonitor = nil
        tabsToken = nil
        urlToken = nil
        cancelToken = nil
        if let controller, Self.shown[ObjectIdentifier(controller)] === self {
            // Point at whichever card is still up, if any.
            Self.shown[ObjectIdentifier(controller)] = controller.promptOverlay.subviews
                .compactMap { $0 as? PermissionPrompt }
                .first { !$0.isHidden && !$0.dismissing && $0 !== self }
        }
    }

    #if DEBUG
    /// Debug bridge: answers the showing question like its buttons. Allow still waits out its first half second. Nil
    /// puts it off.
    static func debugAnswer(_ answer: PermissionAnswer?, in host: PromptHost) {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden else { return }
        if let answer, answer.action != "deny", !prompt.acceptsAllow { return }
        prompt.finish(answer)
    }

    /// The question showing in `host`, as its words read.
    static func debugShowing(in host: PromptHost) -> String? {
        guard let prompt = shown[ObjectIdentifier(host)], prompt.superview != nil, !prompt.isHidden else { return nil }
        return prompt.request.stringValue + " " + prompt.asker.stringValue
    }

    /// The answers on the question showing in `host`, left to right.
    static func debugButtons(in host: PromptHost) -> [String] {
        guard let prompt = shown[ObjectIdentifier(host)], prompt.superview != nil, !prompt.isHidden else { return [] }
        return prompt.buttons.compactMap { ($0.button as? PillButton)?.title }
    }

    /// Debug bridge: checks or clears Remember, as a click would.
    static func debugRemember(_ on: Bool, in host: PromptHost) {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden, !prompt.remember.isHidden else { return }
        prompt.remember.isOn = on
    }

    /// Debug bridge: the scope dropdown's choices.
    static func debugScopeTitles(in host: PromptHost) -> [String] {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden, prompt.offersScopes else { return [] }
        return prompt.scopeOptions.map(\.title)
    }

    /// Debug bridge: the selected scope.
    static func debugSelectedScope(in host: PromptHost) -> PermissionScope? {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden, prompt.offersScopes else { return nil }
        return prompt.selectedScope
    }

    /// Debug bridge: selects a scope, as the menu would.
    @discardableResult
    static func debugSelectScope(_ scope: PermissionScope, in host: PromptHost) -> Bool {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden, prompt.offersScopes,
              let index = prompt.scopeOptions.firstIndex(of: scope) else { return false }
        prompt.scopePicker.selectedIndex = index
        return true
    }

    /// Debug bridge: whether the scope dropdown is hidden.
    static func debugScopeHidden(in host: PromptHost) -> Bool {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden else { return true }
        return !prompt.offersScopes || prompt.scopePicker.isHidden
    }

    /// Debug bridge: whether Remember is shown.
    static func debugRememberVisible(in host: PromptHost) -> Bool {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden else { return false }
        return !prompt.remember.isHidden
    }

    /// Debug bridge: presses the matching answer, as a click would.
    @discardableResult
    static func debugPress(_ title: String, in host: PromptHost) -> PermissionAnswer? {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden,
              let action = prompt.orderedActions.first(where: { $0.title == title || $0.id == title }) else { return nil }
        return prompt.press(action)
    }

    /// Debug bridge: finishes with a prepared answer (or nil to put it off).
    @discardableResult
    static func debugFinish(_ answer: PermissionAnswer?, in host: PromptHost) -> PermissionAnswer? {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden else { return nil }
        let normalized = answer.map(prompt.normalizedAnswer)
        prompt.finish(normalized)
        return normalized
    }

    /// Debug bridge: a key as the card's key monitor takes it (`focused`: as after a click in it).
    static func debugKey(_ keyCode: UInt16, focused: Bool, in host: PromptHost) {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden else { return }
        if focused { prompt.window?.makeFirstResponder(prompt) }
        switch keyAction(keyCode: keyCode, modified: false, focused: prompt.hasFocus) {
        case .cancel: prompt.finish(nil)
        case .primary: prompt.pressPrimary()
        case .next(let back): prompt.moveFocus(back: back)
        case .pass: break
        }
    }

    /// The card's frame and its parts', in the card's own flipped coordinates.
    static func debugFrames(in host: PromptHost) -> [String: String] {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden else { return [:] }
        var out = ["card": NSStringFromRect(prompt.frame), "remember": NSStringFromRect(prompt.remember.frame),
                   "scope": prompt.scopePicker.isHidden ? "hidden" : NSStringFromRect(prompt.scopePicker.frame),
                   "close": prompt.closeButton.isHidden ? "hidden" : NSStringFromRect(prompt.closeButton.frame),
                   "title": NSStringFromRect(prompt.request.frame), "detail": NSStringFromRect(prompt.asker.frame)]
        for (i, b) in prompt.buttons.enumerated() { out["button\(i)"] = NSStringFromRect(b.button.frame) }
        if prompt.answersMenu { out["answer"] = NSStringFromRect(prompt.answerSplit.pillFrame) }
        return out
    }

    /// Debug bridge: the answering split's chevron, as a click on it.
    static func debugOpenAnswerMenu(in host: PromptHost) {
        guard let prompt = shown[ObjectIdentifier(host)], !prompt.isHidden, prompt.answersMenu else { return }
        prompt.answerSplit.openMenu()
    }
    #endif

    private static let pad = CardOverThePage.pad
    private static let iconSide = CardOverThePage.iconSide
    private static let buttonHeight = DialogButtons.height
    private static let buttonGap = Tokens.Dialog.buttonGap
    /// Text to the Remember row.
    private static let optionGap = Tokens.Space.x3
    /// What's above to the answers.
    private static let answersGap = Tokens.Space.x4

    private var textX: CGFloat { Self.pad + (hasAppIcon ? Self.iconSide : CardOverThePage.symbolSide) + Tokens.Space.x3 }
    /// Room kept at the right of the text for the close button; none when Cancel stands in for it.
    private var closeRoom: CGFloat { closeButton.isHidden ? 0 : Tokens.Metric.iconButton }
    private func textWidth(for width: CGFloat) -> CGFloat { width - textX - Self.pad - closeRoom }

    private func wrappedHeight(_ label: Label, width: CGFloat) -> CGFloat {
        guard label.maximumNumberOfLines != 1 else { return label.lineHeight }
        let limit: CGFloat = label.maximumNumberOfLines == 0 ? 10_000 : 200
        return ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width + Label.inset * 2, height: limit)).height ?? label.lineHeight)
    }

    private func textHeight(for width: CGFloat) -> CGFloat {
        wrappedHeight(request, width: textWidth(for: width)) + 2 + wrappedHeight(asker, width: textWidth(for: width))
    }

    /// Under the text, at its edge: Remember, or the scope, pick-only dropdown and the caller's durations.
    private var pickers: [InteractiveView] {
        [hasChooser ? answerMenu : nil, scopePicker.isHidden ? nil : scopePicker,
         duration.isHidden ? nil : duration].compactMap { $0 }
    }

    private func optionWidth(for width: CGFloat) -> CGFloat { width - textX - Self.pad }

    private var pickersWidth: CGFloat {
        pickers.reduce(0) { $0 + $1.intrinsicContentSize.width } + Self.buttonGap * CGFloat(max(0, pickers.count - 1))
    }

    private func optionHeight(for width: CGFloat) -> CGFloat {
        if !remember.isHidden { return Self.optionGap + remember.height(for: optionWidth(for: width)) }
        guard !pickers.isEmpty else { return 0 }
        let rows = pickersWidth <= optionWidth(for: width) ? 1 : CGFloat(pickers.count)
        return Self.optionGap + rows * Tokens.Page.controlHeight + (rows - 1) * Self.buttonGap
    }

    private var answersMenu: Bool { !menuChoices.isEmpty && !hasChooser }

    /// The answers left to right at the widths `layout` gives them: the buttons, then the dropdown that answers.
    private func answerViews(_ layout: AnswerLayout) -> [(view: NSView, width: CGFloat)] {
        let shared = buttons.map(\.width).max() ?? 0
        return buttons.map { ($0.button as NSView, layout == .shared ? shared : $0.width) }
            + (answersMenu ? [(answerSplit as NSView, answerSplit.intrinsicContentSize.width)] : [])
    }

    enum AnswerLayout: Equatable {
        /// Side by side at one width, as a Mac dialog sets its answers, at the trailing edge.
        case shared
        /// Side by side at their own widths, when one width doesn't fit.
        case own
        /// One per row, full width, the filled one on top, as a narrow Mac alert stacks them.
        case stacked
    }

    /// One width when that fits, their own widths when those fit, else stacked: never a clipped title. `widths` are
    /// the buttons' own; `menu` is the answering dropdown's, which keeps its width.
    static func answerLayout(widths: [CGFloat], menu: CGFloat? = nil, available: CGFloat, gap: CGFloat) -> AnswerLayout {
        let count = CGFloat(widths.count + (menu == nil ? 0 : 1))
        guard count > 1 else { return .shared }
        let rest = gap * (count - 1) + (menu ?? 0)
        if CGFloat(widths.count) * (widths.max() ?? 0) + rest <= available { return .shared }
        return widths.reduce(0, +) + rest <= available ? .own : .stacked
    }

    private func answersLayout(for width: CGFloat) -> AnswerLayout {
        Self.answerLayout(widths: buttons.map(\.width), menu: answersMenu ? answerSplit.intrinsicContentSize.width : nil,
                          available: width - Self.pad * 2, gap: Self.buttonGap)
    }

    private func answersHeight(for width: CGFloat) -> CGFloat {
        guard answersLayout(for: width) == .stacked else { return Self.buttonHeight }
        let count = CGFloat(buttons.count + (answersMenu ? 1 : 0))
        return count * Self.buttonHeight + (count - 1) * Self.buttonGap
    }

    /// The width it asks for: the answers side by side, or the Remember row on one line.
    private var answersWidth: CGFloat {
        let views = answerViews(.shared)
        let answers = views.reduce(0) { $0 + $1.width } + Self.buttonGap * CGFloat(max(0, views.count - 1))
        let option = remember.isHidden ? pickersWidth : remember.fittingWidth
        return max(answers, textX - Self.pad + option)
    }

    private func height(for width: CGFloat) -> CGFloat {
        let header = Self.pad + max(Self.iconSide, textHeight(for: width))
        let waiting = Self.waitingLine(questionsWaiting: questionsWaiting) == nil ? 0
                                                                                 : moreWaiting.lineHeight + Tokens.Space.x2
        return header + optionHeight(for: width) + Self.answersGap + answersHeight(for: width) + waiting + Self.pad
    }

    /// The split button's frame reaches past its pill, for a finger.
    private func place(_ view: NSView, _ rect: NSRect) {
        if let split = view as? SplitPillButton { split.pillFrame = rect } else { view.frame = rect }
    }

    /// Centered beside the text; over a list, on the question's first line by its caps, as on the sign-in card.
    private func symbolMiddle(top: CGFloat, header: CGFloat) -> CGFloat {
        guard asker.maximumNumberOfLines == 0 else { return Self.pad + header / 2 }
        let caps = request.capsSpan
        return (top + (caps.top + caps.bottom) / 2).rounded()
    }

    private func layoutContent() {
        let pad = Self.pad, w = bounds.width
        let textWidth = textWidth(for: w)
        let th = textHeight(for: w)
        let cs = closeButton.frame.size
        closeButton.frame.origin = NSPoint(x: w - Tokens.Space.x2 - cs.width, y: Tokens.Space.x2)
        let header = max(Self.iconSide, th)
        let top = pad + (header - th) / 2
        picture.frame = hasAppIcon ? NSRect(x: pad, y: pad + (header - Self.iconSide) / 2, width: Self.iconSide, height: Self.iconSide)
            : CardOverThePage.symbolFrame(midY: symbolMiddle(top: top, header: header))
        request.frame = NSRect(x: textX - Label.inset, y: top, width: textWidth + Label.inset * 2, height: wrappedHeight(request, width: textWidth))
        asker.frame = NSRect(x: textX - Label.inset, y: request.frame.maxY + 2, width: textWidth + Label.inset * 2, height: wrappedHeight(asker, width: textWidth))
        var y = pad + header
        let optionWidth = optionWidth(for: w)
        if !remember.isHidden {
            y += Self.optionGap
            let h = remember.height(for: optionWidth)
            remember.frame = NSRect(x: textX, y: y, width: min(optionWidth, remember.fittingWidth), height: h)
            y += h
        } else if !pickers.isEmpty {
            y += Self.optionGap
            let oneRow = pickersWidth <= optionWidth
            var x = textX
            for (i, picker) in pickers.enumerated() {
                let size = picker.intrinsicContentSize
                if !oneRow, i > 0 { x = textX; y += Tokens.Page.controlHeight + Self.buttonGap }
                picker.frame = NSRect(x: x, y: y, width: min(size.width, optionWidth), height: Tokens.Page.controlHeight)
                x += size.width + Self.buttonGap
            }
            y += Tokens.Page.controlHeight
        }
        y += Self.answersGap
        let available = w - pad * 2
        let layout = answersLayout(for: w)
        let views = answerViews(layout)
        switch layout {
        case .shared, .own:
            var x = w - pad
            for (view, width) in views.reversed() {
                // A lone answer wider than the card takes the row.
                let bw = min(width, available)
                x -= bw
                place(view, NSRect(x: x, y: y, width: bw, height: Self.buttonHeight))
                x -= Self.buttonGap
            }
        case .stacked:
            var row = y
            for (view, _) in views.reversed() {
                place(view, NSRect(x: pad, y: row, width: available, height: Self.buttonHeight))
                row += Self.buttonHeight + Self.buttonGap
            }
        }
        y += answersHeight(for: w)
        let waiting = Self.waitingLine(questionsWaiting: questionsWaiting)
        moreWaiting.isHidden = waiting == nil
        if let waiting {
            moreWaiting.stringValue = waiting
            moreWaiting.frame = NSRect(x: pad, y: y + Tokens.Space.x2, width: available, height: moreWaiting.lineHeight)
        }
    }
}
