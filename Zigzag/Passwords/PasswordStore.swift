import AppKit
import LocalAuthentication
import Security

/// Where a password belongs: the exact scheme, host and port it was saved on. Autofill only ever offers a
/// password on the same origin.
nonisolated struct Origin: Hashable, Sendable, CustomStringConvertible {
    let scheme: String
    let host: String
    let port: Int?

    init?(_ url: URL?) {
        guard let identity = SiteIdentity(url: url), let scheme = identity.scheme,
              scheme == "https" || scheme == "http" else { return nil }
        self.scheme = scheme
        self.host = identity.exactHost
        // The default port is the same origin as no port.
        let port = identity.port
        self.port = (port == 443 && scheme == "https") || (port == 80 && scheme == "http") ? nil : port
    }

    init(scheme: String, host: String, port: Int?) {
        self.scheme = scheme
        self.host = host
        self.port = port
    }

    var description: String { port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)" }
    /// What a person calls the site: "github.com".
    var displayName: String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
    var url: URL? { URL(string: description) }
    /// Whether a login saved here may fill on `page`: the same origin; an old http login on the same site's
    /// secure page (never the other way round); or another part of the same site on a secure page, as Safari and
    /// Chrome offer (saved on www.netflix.com, signing in on netflix.com), judged by the Public Suffix List so
    /// alice.github.io never gets bob.github.io's password.
    func fills(on page: Origin) -> Bool {
        if self == page { return true }
        guard page.scheme == "https", scheme == "https" || scheme == "http", port == nil, page.port == nil else { return false }
        if host == page.host { return true }
        guard let site = SiteIdentity(host: host)?.registrableDomain,
              let other = SiteIdentity(host: page.host)?.registrableDomain else { return false }
        return site == other
    }

    /// The exact same origin, which a menu lists before other parts of the site.
    func isExact(for page: Origin) -> Bool { self == page }
}

/// One saved login. The password stays in the Keychain until it's needed for filling, revealing or copying.
nonisolated struct Credential: Identifiable, Hashable, Sendable {
    let id: UUID
    var origin: Origin
    var username: String
    var title: String
    var notes: String
    var otpAuth: String
    var created: Date
    var modified: Date
    var lastUsed: Date?
    /// A strong password from Use Strong Password that the site hasn't been seen to take yet. It's kept as a login of
    /// its own, never over the account's saved one, and the Passwords window calls it a generated password.
    var isPendingGenerated = false
    /// The account a pending generated password is for, from the form it was filled into, when it had a username.
    var generatedFor = ""

    static func == (a: Credential, b: Credential) -> Bool { a.id == b.id && a.modified == b.modified }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// What a list shows in place of the username: the username, "No username", or, for a strong password the site
    /// hasn't taken yet, that it's a generated password (and for whom, when the form said).
    var shownUsername: String {
        if isPendingGenerated {
            return generatedFor.isEmpty
                ? String(localized: "Generated password", comment: "In place of a username, for a strong password Zigzag made that the site hasn't accepted yet.")
                : String(localized: "Generated password for \(generatedFor)", comment: "In place of a username, for a strong password Zigzag made that the site hasn't accepted yet. The placeholder is the account's username, like sam@example.com.")
        }
        return username.isEmpty ? String(localized: "No username", comment: "Shown in place of a login's username when it has none.") : username
    }
}

/// The only code that touches saved passwords. Each login is an internet-password item in Zigzag's own
/// group of the data protection keychain, synced through iCloud Keychain unless the person turns that off.
/// Listing reads only the details (site, username, dates); the password is read one at a time, on demand.
actor PasswordStore {
    static let shared: PasswordStore = {
        #if DEBUG
        // A debug copy started with its own label keeps a vault of its own, never syncing, so its Passwords window
        // can be looked at (and captured) with test logins only, never the person's.
        if let label = testVaultLabel { return PasswordStore(label: label, synchronizable: false) }
        #endif
        return PasswordStore()
    }()

    /// Debug builds only: the label from `ZIGZAG_TEST_VAULT`, when this copy runs on a test vault.
    nonisolated static var testVaultLabel: String? {
        #if DEBUG
        let label = ProcessInfo.processInfo.environment["ZIGZAG_TEST_VAULT"] ?? ""
        return label.isEmpty || label == "Zigzag" ? nil : "Zigzag Test " + label
        #else
        return nil
        #endif
    }

    /// Whether this copy shows a test vault rather than the person's passwords.
    nonisolated static var isTestVault: Bool { testVaultLabel != nil }

    /// The entitlement's group, as the build signed it (the team's prefix comes first); Zigzag's own as a fallback.
    static let accessGroup: String = {
        let group = Bundle.main.object(forInfoDictionaryKey: "ZigzagKeychainGroup") as? String ?? ""
        return group.hasSuffix(".app.zigzag.passwords") ? group : "432GL3WKY2.app.zigzag.passwords"
    }()
    /// "Never save for this site" choices, kept with the passwords so they sync too.
    private static let neverService = "app.zigzag.never-save"

    /// Tests use their own label so they never see or touch the person's passwords.
    private let label: String
    private let synchronizable: Bool

    init(label: String = "Zigzag", synchronizable: Bool = UserDefaults.standard.object(forKey: "PasswordsSyncWithICloud") as? Bool ?? true) {
        self.label = label
        self.synchronizable = synchronizable
        #if DEBUG
        if label == Self.memoryLabel { memory = [:] }
        #endif
    }

    #if DEBUG
    /// Debug builds only, `ZIGZAG_TEST_VAULT=memory`: a vault held in memory for this run, for a copy that can't
    /// reach the keychain (an ad-hoc signed one) to show its Passwords window with test logins. It never reads or
    /// writes the keychain, and it's gone when the app quits.
    private static let memoryLabel = "Zigzag Test memory"
    private var memory: [UUID: (credential: Credential, password: SecretString)]?
    private var memoryNever: Set<Origin> = []

    /// The memory vault turns down what the keychain would: a second login under one site, username and path.
    private func checkMemoryKey(of credential: Credential) throws {
        let path = Self.path(of: credential)
        let taken = memory?.values.contains {
            $0.credential.id != credential.id && $0.credential.origin == credential.origin
                && $0.credential.username == credential.username && Self.path(of: $0.credential) == path
        } ?? false
        if taken { throw Failure.keychain(errSecDuplicateItem) }
    }
    #endif

    /// A pending generated password has no username, so its ID is its path: the keychain keys an item by server,
    /// account and path, and without one a second pending password on a site is refused as a duplicate.
    private static func path(of credential: Credential) -> String { credential.isPendingGenerated ? credential.id.uuidString : "" }

    enum Failure: Error { case keychain(OSStatus), notFound }

    /// Fires on the main thread when saved passwords change.
    nonisolated static let didChange = Notification.Name("ZigzagPasswordsDidChange")

    // MARK: Reading

    /// Every saved login's details, newest first. No passwords.
    func all() throws -> [Credential] {
        #if DEBUG
        if let memory { return memory.values.map(\.credential).sorted { $0.modified > $1.modified } }
        #endif
        var query = baseQuery()
        query[kSecMatchLimit] = kSecMatchLimitAll
        query[kSecReturnAttributes] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = result as? [[CFString: Any]] else { throw Failure.keychain(status) }
        return items.compactMap(Self.credential(from:)).sorted { $0.modified > $1.modified }
    }

    /// Logins saved for exactly this origin.
    func credentials(for origin: Origin) throws -> [Credential] {
        try all().filter { $0.origin == origin }
    }

    /// The password of one login.
    func password(for id: UUID) throws -> SecretString {
        #if DEBUG
        if let memory { guard let entry = memory[id] else { throw Failure.notFound }; return entry.password }
        #endif
        var query = try itemQuery(for: id)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { throw status == errSecItemNotFound ? Failure.notFound : Failure.keychain(status) }
        return SecretString(data: data)
    }

    // MARK: Writing

    /// Saves a login, or updates the password of the one already saved for this origin and username. With
    /// `replacingExisting` false it's always a new login.
    @discardableResult
    func save(origin: Origin, username: String, password: SecretString, title: String? = nil, notes: String = "", otpAuth: String = "",
              created: Date = Date(), replacingExisting: Bool = true) throws -> Credential {
        try save(origin: origin, username: username, password: password, title: title, notes: notes, otpAuth: otpAuth, created: created,
                 replacingExisting: replacingExisting, generatedFor: nil)
    }

    /// A strong password the site hasn't taken yet: always a new login with no username of its own, marked as
    /// pending for `account` (empty when the form had no username).
    @discardableResult
    func saveGenerated(origin: Origin, for account: String, password: SecretString) throws -> Credential {
        try save(origin: origin, username: "", password: password, title: nil, notes: "", otpAuth: "", created: Date(),
                 replacingExisting: false, generatedFor: account)
    }

    private func save(origin: Origin, username: String, password: SecretString, title: String?, notes: String, otpAuth: String,
                      created: Date, replacingExisting: Bool, generatedFor: String?) throws -> Credential {
        if replacingExisting, var existing = try credentials(for: origin).first(where: { $0.username == username && !$0.isPendingGenerated }) {
            existing.modified = Date()
            if let title { existing.title = title }
            if !notes.isEmpty { existing.notes = notes }
            if !otpAuth.isEmpty { existing.otpAuth = otpAuth }
            try update(existing, password: password)
            return existing
        }
        let credential = Credential(id: UUID(), origin: origin, username: username, title: title ?? origin.displayName,
                                    notes: notes, otpAuth: otpAuth, created: created, modified: Date(), lastUsed: nil,
                                    isPendingGenerated: generatedFor != nil, generatedFor: generatedFor ?? "")
        try add(credential, password: password)
        return credential
    }

    /// Adds a login just as it is, dates and all, never over another one: a new one, or a deleted one put back.
    func add(_ credential: Credential, password: SecretString) throws {
        #if DEBUG
        if memory != nil { try checkMemoryKey(of: credential); memory?[credential.id] = (credential, password); notify(); return }
        #endif
        var item = attributes(for: credential)
        item[kSecValueData] = password.data
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        notify()
    }

    /// Changes a login's details, and its password when one is given.
    func update(_ credential: Credential, password: SecretString? = nil) throws {
        #if DEBUG
        if let memory {
            guard let entry = memory[credential.id] else { throw Failure.notFound }
            try checkMemoryKey(of: credential)
            self.memory?[credential.id] = (credential, password ?? entry.password)
            notify()
            return
        }
        #endif
        var changes = attributes(for: credential)
        for key in [kSecClass, kSecUseDataProtectionKeychain, kSecAttrAccessGroup, kSecAttrSynchronizable] { changes[key] = nil }
        if let password { changes[kSecValueData] = password.data }
        let status = SecItemUpdate(try itemQuery(for: credential.id) as CFDictionary, changes as CFDictionary)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        notify()
    }

    /// Adds an imported login without looking anything up first (the importer already knows what's here) and
    /// without announcing it: the importer announces the whole batch once.
    @discardableResult
    func addImported(origin: Origin, username: String, password: SecretString, notes: String, otpAuth: String,
                     created: Date, modified: Date) throws -> Credential {
        let credential = Credential(id: UUID(), origin: origin, username: username, title: origin.displayName,
                                    notes: notes, otpAuth: otpAuth, created: created, modified: modified, lastUsed: nil)
        #if DEBUG
        if memory != nil { memory?[credential.id] = (credential, password); return credential }
        #endif
        var item = attributes(for: credential)
        item[kSecValueData] = password.data
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        return credential
    }

    /// Replaces an imported login's password, quietly, for the same reason.
    func replaceImported(_ credential: Credential, password: SecretString) throws {
        #if DEBUG
        if memory != nil { memory?[credential.id] = (credential, password); return }
        #endif
        var changes = attributes(for: credential)
        for key in [kSecClass, kSecUseDataProtectionKeychain, kSecAttrAccessGroup, kSecAttrSynchronizable] { changes[key] = nil }
        changes[kSecValueData] = password.data
        let status = SecItemUpdate(try itemQuery(for: credential.id) as CFDictionary, changes as CFDictionary)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }

    /// Tells everyone listening that passwords changed, once, after a batch.
    func announceChanges() { notify() }

    func markUsed(_ id: UUID) throws {
        guard var credential = try all().first(where: { $0.id == id }) else { return }
        credential.lastUsed = Date()
        try update(credential)
    }

    func delete(_ id: UUID) throws {
        #if DEBUG
        if memory != nil { memory?[id] = nil; notify(); return }
        #endif
        let status = SecItemDelete(try itemQuery(for: id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
        notify()
    }

    // MARK: Never for this site

    func neverSaves(on origin: Origin) -> Bool {
        #if DEBUG
        if memory != nil { return memoryNever.contains(origin) }
        #endif
        var query = neverQuery(origin)
        query[kSecMatchLimit] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    func setNeverSave(_ never: Bool, on origin: Origin) {
        defer { notify() }
        #if DEBUG
        if memory != nil {
            if never { memoryNever.insert(origin) } else { memoryNever.remove(origin) }
            return
        }
        #endif
        let query = neverQuery(origin)
        SecItemDelete(query as CFDictionary)
        guard never else { return }
        var item = query
        item[kSecAttrSynchronizable] = synchronizable
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        item[kSecValueData] = Data()
        SecItemAdd(item as CFDictionary, nil)
    }

    func neverSaveSites() -> [Origin] {
        #if DEBUG
        if memory != nil { return Array(memoryNever) }
        #endif
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: Self.neverService + "." + label,
                                      kSecUseDataProtectionKeychain: true, kSecAttrAccessGroup: Self.accessGroup,
                                      kSecAttrSynchronizable: kSecAttrSynchronizableAny]
        query[kSecMatchLimit] = kSecMatchLimitAll
        query[kSecReturnAttributes] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let items = result as? [[CFString: Any]] else { return [] }
        return items.compactMap { ($0[kSecAttrAccount] as? String).flatMap { Origin(URL(string: $0)) } }
    }

    /// Removes everything this store's label owns. Tests use it to clean up after themselves.
    func deleteAll() {
        #if DEBUG
        if memory != nil { memory = [:]; memoryNever = []; return }
        #endif
        var query = baseQuery()
        query[kSecMatchLimit] = nil
        SecItemDelete(query as CFDictionary)
        let never: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: Self.neverService + "." + label,
                                      kSecUseDataProtectionKeychain: true, kSecAttrAccessGroup: Self.accessGroup,
                                      kSecAttrSynchronizable: kSecAttrSynchronizableAny]
        SecItemDelete(never as CFDictionary)
    }

    // MARK: Keychain plumbing

    private func baseQuery() -> [CFString: Any] {
        [kSecClass: kSecClassInternetPassword,
         kSecUseDataProtectionKeychain: true,
         kSecAttrAccessGroup: Self.accessGroup,
         kSecAttrLabel: label,
         kSecAttrSynchronizable: kSecAttrSynchronizableAny]
    }

    private func neverQuery(_ origin: Origin) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: Self.neverService + "." + label,
         kSecAttrAccount: origin.description,
         kSecUseDataProtectionKeychain: true,
         kSecAttrAccessGroup: Self.accessGroup,
         kSecAttrSynchronizable: kSecAttrSynchronizableAny]
    }

    private func itemQuery(for id: UUID) throws -> [CFString: Any] {
        // The ID lives in the item's comment, so one item can be found without reading any password.
        var query = baseQuery()
        query[kSecAttrComment] = id.uuidString
        return query
    }

    private struct Details: Codable {
        var title: String
        var notes: String
        var otpAuth: String
        var created: Date
        var modified: Date
        var lastUsed: Date?
        // Only on a strong password the site hasn't taken yet; older items have neither.
        var pendingGenerated: Bool?
        var generatedFor: String?
    }

    private func attributes(for credential: Credential) -> [CFString: Any] {
        let details = Details(title: credential.title, notes: credential.notes, otpAuth: credential.otpAuth,
                              created: credential.created, modified: credential.modified, lastUsed: credential.lastUsed,
                              pendingGenerated: credential.isPendingGenerated ? true : nil,
                              generatedFor: credential.isPendingGenerated && !credential.generatedFor.isEmpty ? credential.generatedFor : nil)
        var item: [CFString: Any] = [
            kSecClass: kSecClassInternetPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: Self.accessGroup,
            kSecAttrSynchronizable: synchronizable,
            // Readable while the Mac is unlocked; required for sync, and never needs Touch ID to fill.
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlocked,
            kSecAttrLabel: label,
            kSecAttrComment: credential.id.uuidString,
            kSecAttrServer: credential.origin.host,
            kSecAttrProtocol: credential.origin.scheme == "http" ? kSecAttrProtocolHTTP : kSecAttrProtocolHTTPS,
            kSecAttrAccount: credential.username,
            // Always written, so a pending password that gets its account's name gives its path up again.
            kSecAttrPath: Self.path(of: credential),
            // Title, notes and dates, as JSON; internet-password items have no generic attribute.
            kSecAttrDescription: (try? JSONEncoder().encode(details)).flatMap { String(data: $0, encoding: .utf8) } ?? "",
        ]
        if let port = credential.origin.port { item[kSecAttrPort] = port }
        return item
    }

    private static func credential(from item: [CFString: Any]) -> Credential? {
        guard let comment = item[kSecAttrComment] as? String, let id = UUID(uuidString: comment),
              let host = item[kSecAttrServer] as? String else { return nil }
        let scheme = (item[kSecAttrProtocol] as? String) == (kSecAttrProtocolHTTP as String) ? "http" : "https"
        let port = (item[kSecAttrPort] as? Int).flatMap { $0 == 0 ? nil : $0 }
        let details = (item[kSecAttrDescription] as? String).flatMap { try? JSONDecoder().decode(Details.self, from: Data($0.utf8)) }
        let origin = Origin(scheme: scheme, host: host, port: port)
        return Credential(id: id, origin: origin, username: item[kSecAttrAccount] as? String ?? "",
                          title: details?.title ?? origin.displayName, notes: details?.notes ?? "", otpAuth: details?.otpAuth ?? "",
                          created: details?.created ?? (item[kSecAttrCreationDate] as? Date ?? Date()),
                          modified: details?.modified ?? (item[kSecAttrModificationDate] as? Date ?? Date()),
                          lastUsed: details?.lastUsed, isPendingGenerated: details?.pendingGenerated ?? false,
                          generatedFor: details?.generatedFor ?? "")
    }

    private func notify() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.didChange, object: nil) }
    }
}

/// Touch ID (or the Mac's password) before a password is shown, copied or exported. Filling never asks.
enum PasswordAuthentication {
    /// The last successful check, so one unlock covers the Passwords window for a while, even after it's closed.
    /// It ends when the Mac sleeps or locks, whether or not the window is open.
    @MainActor private static var unlockedUntil: Date? { didSet { if unlockedUntil != nil { watchForSleep() } } }
    @MainActor private static var sleepObservers: [LockObserver] = []

    /// Registered on first unlock: sleep, display sleep, screen lock or user switch locks again.
    @MainActor private static func watchForSleep() {
        guard sleepObservers.isEmpty else { return }
        sleepObservers = observeLocking { lock() }
    }

    /// Posted on manual screen lock (Control-Command-Q, the menu, a hot corner), even with the display on.
    static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")

    /// One registration, removable from its center.
    struct LockObserver {
        let center: NotificationCenter
        let token: Any
        func remove() { center.removeObserver(token) }
    }

    /// Calls `action` on sleep, display sleep, screen lock or user switch. Centers are injectable so tests never
    /// broadcast a screen lock.
    @MainActor static func observeLocking(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
                                          distributed: NotificationCenter = DistributedNotificationCenter.default(),
                                          _ action: @escaping @MainActor () -> Void) -> [LockObserver] {
        let events: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (distributed, screenLockedNotification),
        ]
        return events.map { center, name in
            LockObserver(center: center, token: center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { action() }
            })
        }
    }

    @MainActor static var isUnlocked: Bool { (unlockedUntil ?? .distantPast) > Date() }

    @MainActor static func lock() { unlockedUntil = nil }

    /// How long an unlock lasts after its last use.
    static let unlockDuration: TimeInterval = 15 * 60

    #if DEBUG
    /// For the debug bridge only: stands in for Touch ID so the Passwords window can be checked by script.
    @MainActor static func unlockForTesting() { unlockedUntil = Date().addingTimeInterval(120) }
    #endif

    /// Asks for Touch ID with a reason in plain words ("show your password for github.com").
    @MainActor static func authenticate(_ reason: String, keepUnlockedFor seconds: TimeInterval = 0) async -> Bool {
        if seconds > 0, isUnlocked {
            // Using it keeps it open: the time counts from the last use, not from when it was unlocked.
            unlockedUntil = max(unlockedUntil ?? .distantPast, Date().addingTimeInterval(seconds))
            return true
        }
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "Cancel", comment: "Button in the Touch ID prompt for passwords.")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        if ok, seconds > 0 { unlockedUntil = Date().addingTimeInterval(seconds) }
        return ok
    }
}
