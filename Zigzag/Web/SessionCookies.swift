import CryptoKit
import Foundation
import Security
import WebKit

/// Cookies with no expiry date, which WebKit drops when Zigzag quits, kept across a relaunch that brings the last
/// session back, as Chrome does (YouTube's theater mode, sign-ins that use them). One file per profile, in its
/// folder, owner-only; never for a private window, whose store is no profile's.
@MainActor
enum SessionCookies {
    /// One cookie as it's written down. Its value never shows in a description or a log.
    nonisolated struct Saved: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var secure: Bool
        var httpOnly: Bool
        var sameSite: String?
        /// When a save first found it with this value; nil in a file from before Zigzag noted it.
        var changed: Date? = nil

        init(name: String, value: String, domain: String, path: String = "/", secure: Bool = false, httpOnly: Bool = false, sameSite: String? = nil,
             changed: Date? = nil) {
            self.changed = changed
            self.name = name
            self.value = value
            self.domain = domain
            self.path = path
            self.secure = secure
            self.httpOnly = httpOnly
            self.sameSite = sameSite
        }

        init(_ cookie: HTTPCookie) {
            self.init(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path, secure: cookie.isSecure,
                      httpOnly: cookie.isHTTPOnly, sameSite: cookie.sameSitePolicy?.rawValue)
        }

        /// What WebKit takes back: still a session cookie, for the same host or domain as before.
        var cookie: HTTPCookie? {
            var properties: [HTTPCookiePropertyKey: Any] = [.domain: domain, .path: path.isEmpty ? "/" : path, .name: name, .value: value, .discard: "TRUE"]
            if secure { properties[.secure] = "TRUE" }
            if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let sameSite { properties[.sameSitePolicy] = sameSite }
            return HTTPCookie(properties: properties)
        }

        var bytes: Int { name.utf8.count + value.utf8.count + domain.utf8.count + path.utf8.count }

        /// The same cookie, whatever its value.
        var key: String { "\(domain)\n\(path)\n\(name)" }

        var description: String { "SessionCookie(\(name) for \(domain))" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: []) }
    }

    nonisolated struct File: Codable, Sendable {
        static let currentVersion = 1
        var version = 1
        var cookies: [Saved]
    }

    /// At most this many are kept per profile, and this many bytes of them.
    nonisolated static let maxCount = 2000
    nonisolated static let maxBytes = 1024 * 1024

    nonisolated static func file(in folder: URL) -> URL { folder.appendingPathComponent("SessionCookies.json") }

    // MARK: Choosing and writing

    /// The session cookies among `cookies`, in a fixed order, within the caps (`capped`). `kept`: only those sites'
    /// (a profile that clears cookies when Zigzag quits keeps no others).
    nonisolated static func toSave(_ cookies: [HTTPCookie], keeping kept: Set<String>? = nil, previous: [Saved] = [], now: Date = Date()) -> [Saved] {
        capped(candidates(cookies, keeping: kept), previous: previous, now: now).kept
    }

    /// The session cookies among `cookies` that may be kept.
    nonisolated static func candidates(_ cookies: [HTTPCookie], keeping kept: Set<String>? = nil) -> [Saved] {
        let saved = cookies.filter(\.isSessionOnly).map(Saved.init)
        guard let kept else { return saved }
        return saved.filter { KeptCookies.covers(kept, record: $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
    }

    /// `cookies` within the caps, dated from the `previous` save: past them, the ones set or changed most recently are
    /// kept (a sign-in), not the first by name (#502). In a fixed order, with how many were left out, and all of them
    /// as dated.
    nonisolated static func capped(_ cookies: [Saved], previous: [Saved], now: Date) -> (kept: [Saved], left: Int, dated: [Saved]) {
        let before = Dictionary(previous.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let dated = cookies.map { cookie in
            var cookie = cookie
            if let old = before[cookie.key], old.value == cookie.value { cookie.changed = old.changed } else { cookie.changed = now }
            return cookie
        }
        func byKey(_ a: Saved, _ b: Saved) -> Bool { (a.domain, a.path, a.name) < (b.domain, b.path, b.name) }
        let newestFirst = dated.sorted { a, b in
            let (dateA, dateB) = (a.changed ?? .distantPast, b.changed ?? .distantPast)
            return dateA != dateB ? dateA > dateB : byKey(a, b)
        }
        var total = 0
        var capped: [Saved] = []
        for cookie in newestFirst where capped.count < maxCount {
            // A single oversized one is skipped, not the rest.
            guard total + cookie.bytes <= maxBytes else { continue }
            total += cookie.bytes
            capped.append(cookie)
        }
        return (capped.sorted(by: byKey), cookies.count - capped.count, dated)
    }

    nonisolated static func encode(_ cookies: [Saved]) -> Data? { JSONStore.encode(File(cookies: cookies)) }

    /// Writes the file sealed with the Keychain's key, owner-only (0600) from the first byte, through a file beside it;
    /// none at all when there's nothing to keep. A sealed file is never written over with plaintext, and is kept when its
    /// key can't be read (#807).
    @discardableResult
    nonisolated static func write(_ data: Data?, to url: URL, keys: any SessionFileCipher.KeyStore = SessionFileCipher.keys) -> Bool {
        DiskWatch.note()
        // A newer Zigzag's file, found when it was read, stays as it is.
        guard !JSONStore.isProtected(url) else { return false }
        return SessionFileCipher.write(data, to: url, keys: keys)
    }

    nonisolated static func read(_ url: URL, keys: any SessionFileCipher.KeyStore = SessionFileCipher.keys) -> [Saved] {
        guard let data = SessionFileCipher.read(url, keys: keys) else { return [] }
        if let version = JSONStore.version(in: data), version > File.currentVersion {
            JSONStore.keepNewerFile(at: url)
            return []
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == File.currentVersion else { return [] }
        return Array(file.cookies.prefix(maxCount))
    }

    nonisolated static func remove(_ url: URL) {
        guard !JSONStore.isProtected(url) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// A session file from before files were sealed is written sealed now, so it isn't left readable until the next
    /// save; when no key can be had it stays as it is, and plaintext keeps working (#807).
    nonisolated static func sealPlaintextFile(_ url: URL) {
        guard let data = try? Data(contentsOf: url), !SessionFileCipher.isSealed(data), SessionFileCipher.canSeal(url) else { return }
        write(data, to: url)
    }

    /// Takes a site's saved cookies out of the file ("youtube.com", covering its subdomains); every site's when `site`
    /// is nil, but the `kept` sites'.
    nonisolated static func forget(site: String?, keeping kept: Set<String> = [], in url: URL,
                                   keys: any SessionFileCipher.KeyStore = SessionFileCipher.keys) {
        // Clearing every site is the person's choice, so it removes the file even when its key can't be had.
        if site == nil, kept.isEmpty { try? FileManager.default.removeItem(at: url); return }
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let saved = read(url, keys: keys)
        let left = saved.filter { cookie in
            let host = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if let site { return !KeptCookies.covers([site.lowercased()], record: host) }
            return !kept.isEmpty && KeptCookies.covers(kept, record: host)
        }
        guard left != saved else { return }
        write(left.isEmpty ? nil : encode(left), to: url, keys: keys)
    }

    // MARK: Putting them back

    /// Sets the saved cookies into `jar`. The file stays until a save writes over it, so a run that never saves keeps
    /// them for the next launch (#502). How many were set.
    @discardableResult
    static func restore(from url: URL, into jar: any SessionCookieJar) async -> Int {
        let saved = read(url)
        let cookies = saved.compactMap(\.cookie)
        if !cookies.isEmpty { await jar.setSessionCookies(cookies) }
        return cookies.count
    }

    /// Restores still under way, by the store they're for.
    private static var restoring: [ObjectIdentifier: Task<Void, Never>] = [:]
    /// Restores a page went on without, noted once each.
    private static var wentOnWithout: Set<ObjectIdentifier> = []
    /// How long a page waits for them at most.
    static let restoreWait: Duration = .seconds(2)

    /// At launch, before any page of the store loads: puts a saved file back when the last session comes back;
    /// otherwise (On launch is Open a new window) removes it. Whether a restore began.
    @discardableResult
    static func prepare(_ url: URL, resumes: Bool, for store: AnyObject, jar: () -> any SessionCookieJar) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard resumes else { remove(url); return false }
        let jar = jar()
        putBack(for: store) { await restore(from: url, into: jar) }
        return true
    }

    /// The launch's restore for a profile's store, noted with how many came back and how long it took.
    private static func restoreAtLaunch(_ url: URL, into store: WKWebsiteDataStore) {
        let began = ContinuousClock.now
        putBack(for: store) {
            let count = await restore(from: url, into: store.httpCookieStore)
            let took = (ContinuousClock.now - began).formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow))
            Diagnostics.note("Session cookies put back", "\(count) at launch, in \(took)")
        }
    }

    /// Runs `work` as a restore: pages wait for it and nothing is saved meanwhile.
    /// One under way for the store runs first.
    static func putBack(for store: AnyObject, _ work: @escaping @MainActor () async -> Void) {
        let key = ObjectIdentifier(store)
        wentOnWithout.remove(key)
        let before = restoring[key]
        let turn = restoreTurn[key, default: 0] + 1
        restoreTurn[key] = turn
        restoring[key] = Task { @MainActor in
            await before?.value
            await work()
            if restoreTurn[key] == turn { restoring[key] = nil }
        }
    }

    /// The latest restore for each store, so an earlier one ending doesn't end the wait for a later one.
    private static var restoreTurn: [ObjectIdentifier: Int] = [:]

    static func isRestoring(_ store: AnyObject) -> Bool { restoring[ObjectIdentifier(store)] != nil }

    /// Waits for the store's restore, if one is under way, so a page's first request carries the cookies.
    static func ready(_ store: AnyObject) async {
        guard let task = restoring[ObjectIdentifier(store)] else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let once = Countdown(1) { done.resume() }
            Task { @MainActor in
                await task.value
                once.tick()
            }
            Task { @MainActor in
                try? await Task.sleep(for: restoreWait)
                // A page goes on without them.
                if restoring[ObjectIdentifier(store)] == task, !wentOnWithout.contains(ObjectIdentifier(store)) {
                    wentOnWithout.insert(ObjectIdentifier(store))
                    Diagnostics.note("Session cookies late", "a page loaded before they were back")
                }
                once.tick()
            }
        }
    }

    // MARK: Saving while Zigzag runs

    /// On once launch has decided what comes back: nothing is saved before, so a file waiting to be restored isn't
    /// written over. Never on while tests run.
    private(set) static var isOn = false
    private static var watchers: [UUID: Watcher] = [:]
    private static var waiting: Set<UUID> = []
    /// Profiles with a change no save has read yet: the only ones the periodic save writes, while changes are heard.
    private(set) static var unsaved: Set<UUID> = []
    /// The network process each profile's watcher was added in: WebKit doesn't watch the cookies of one started after it.
    private static var watchedIn: [UUID: Int] = [:]
    private static var generation: [UUID: Int] = [:]
    private static var timer: Timer?
    /// Zigzag is quitting: only the quit's own saves run, so none of them is passed over for one that won't finish.
    private static var quitting = false
    /// A change is saved this long after it, collecting the ones that follow.
    static let saveDelay: TimeInterval = 5
    /// While changes keep coming (a video's page sets cookies all the time), a profile is read this far apart: every
    /// read goes through all its cookies.
    static let readGap: TimeInterval = 20
    private static var lastRead: [UUID: TimeInterval] = [:]

    /// How long after a change its save runs, `sinceRead` the last one (nil: none yet).
    static func delay(sinceRead: TimeInterval?) -> TimeInterval { max(saveDelay, readGap - (sinceRead ?? readGap)) }
    /// And this often, a profile in use with a change not yet read (a save that was passed over), or whose changes
    /// can't be heard.
    static let saveInterval: TimeInterval = 300
    /// A profile whose network process ended since its watcher was added is read this often: nothing tells of a
    /// sign-in there, and the process may end again.
    static let unheardInterval: TimeInterval = 30
    private static var ticks = 0

    /// Profiles whose files couldn't be opened at launch, as when Zigzag starts while the Mac is locked and the
    /// Keychain gives no key, with the sites cleared since. Nothing is written over the files until they're read.
    private static var shut: [UUID: [Cleared]] = [:]
    typealias Cleared = (site: String?, kept: Set<String>)
    private static var shutTimer: Timer?

    static func isShut(_ profile: UUID) -> Bool { shut[profile] != nil }

    /// Tries the shut files again, until every one is open.
    static func openShut() {
        for id in shut.keys {
            if let profile = Profiles.shared.listed(id) { open(profile) } else { shut[id] = nil }
        }
        guard shut.isEmpty else { return }
        shutTimer?.invalidate()
        shutTimer = nil
    }

    /// Opens a profile's files that were shut at launch once their key can be had: the cookies its store lacks go
    /// back, its sleeping tabs take their sessionStorage, and saving starts. Whether they're open.
    @discardableResult
    private static func open(_ profile: Profile) -> Bool {
        guard let cleared = shut[profile.id] else { return true }
        let url = file(in: profile.folder)
        guard SessionFileCipher.canSeal(url) else { return false }
        shut[profile.id] = nil
        for clear in cleared { SessionFileQueue.shared.rewrite(url) { forget(site: clear.site, keeping: clear.kept, in: url) } }
        SessionFileQueue.shared.finish()
        let saved = read(url).compactMap(\.cookie)
        let store = profile.store
        putBack(for: store) {
            let missing = lacking(saved, in: await store.httpCookieStore.allCookies())
            await store.httpCookieStore.setSessionCookies(missing)
            Diagnostics.note("Session cookies put back", "\(missing.count), once the Keychain could be read")
        }
        SavedSessionStorage.open(profile, cleared: cleared)
        Task { @MainActor in
            await ready(store)
            await save(profile)
        }
        return true
    }

    /// The saved cookies a store has none of: one set since then stays as it is.
    nonisolated static func lacking(_ saved: [HTTPCookie], in there: [HTTPCookie]) -> [HTTPCookie] {
        func key(_ cookie: HTTPCookie) -> String { "\(cookie.domain)\n\(cookie.path)\n\(cookie.name)" }
        let there = Set(there.map(key))
        return saved.filter { !there.contains(key($0)) }
    }

    #if DEBUG
    /// A profile's files as a launch finds them while the Mac is locked.
    static func debugShut(_ profile: Profile) { shut[profile.id] = [] }
    #endif

    /// From launch: each profile's saved file is put back or removed, then saving starts.
    static func start(resumes: Bool) {
        for profile in Profiles.shared.all {
            let url = file(in: profile.folder)
            if resumes, SessionFileCipher.isShut(url) || SessionFileCipher.isShut(SavedSessionStorage.file(in: profile.folder)) { shut[profile.id] = [] }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            if resumes {
                // A file from before files were sealed is sealed now, so it isn't left readable until the next save.
                sealPlaintextFile(url)
                let store = profile.store
                restoreAtLaunch(url, into: store)
                Task { @MainActor in
                    await ready(store)
                    await save(profile, atLaunch: true)
                }
            } else {
                remove(url)
            }
        }
        isOn = true
        Profiles.shared.opened.forEach(watch)
        if !shut.isEmpty {
            Diagnostics.note("Session cookies late", "the Keychain gave no key at launch")
            shutTimer = Timer.scheduledTimer(withTimeInterval: SessionFileCipher.KeychainKeys.retry, repeats: true) { _ in
                MainActor.assumeIsolated { openShut() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: unheardInterval, repeats: true) { _ in
            MainActor.assumeIsolated {
                ticks += 1
                let round = ticks % Int(saveInterval / unheardInterval) == 0
                for profile in Profiles.shared.opened {
                    guard let store = profile.storeIfMade else { continue }
                    let due = periodicSave(unsaved: unsaved.contains(profile.id), watchedIn: watchedIn[profile.id] ?? 0,
                                           now: NetworkProcessCookies.process(of: store), round: round)
                    if due { Task { await save(profile) } }
                }
            }
        }
        NetworkProcessCookies.start()
    }

    /// A profile's store was made: its cookie changes are saved from now on.
    static func watch(_ profile: Profile) {
        guard isOn, watchers[profile.id] == nil, let store = profile.storeIfMade, store.isPersistent else { return }
        let watcher = Watcher(profile: profile.id)
        store.httpCookieStore.add(watcher)
        watchers[profile.id] = watcher
        watchedIn[profile.id] = NetworkProcessCookies.process(of: store)
    }

    /// The network process a store's watcher was added in (0 when none was known), nil for a store without a watcher.
    /// WebKit reports the cookie changes of that one only, to every observer of the store.
    static func watchedProcess(of store: WKWebsiteDataStore) -> Int? {
        guard let profile = Profiles.shared.opened.first(where: { $0.storeIfMade === store }) else { return nil }
        return watchedIn[profile.id]
    }

    /// Whether the periodic save writes a profile: one with an unread change, or one whose changes may go unheard (its
    /// network process ended since its watcher was added, or WebKit doesn't say which one it is). `round`: the one
    /// every `saveInterval`; between them only a profile whose process is known to have ended since.
    nonisolated static func periodicSave(unsaved: Bool, watchedIn: Int, now: Int, round: Bool = true) -> Bool {
        if watchedIn != 0, now != 0, now != watchedIn { return true }
        return round && (unsaved || now != watchedIn || watchedIn == 0)
    }

    static func changed(_ id: UUID) {
        unsaved.insert(id)
        guard isOn, waiting.insert(id).inserted else { return }
        let since = lastRead[id].map { ProcessInfo.processInfo.systemUptime - $0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay(sinceRead: since)) {
            waiting.remove(id)
            guard let profile = Profiles.shared.listed(id) else { return }
            Task { await save(profile) }
        }
    }

    /// A profile past the limits: all its session cookies as the last save dated them. The file has only those kept, and
    /// one left out would count as new at the next save, pushing out a sign-in.
    private static var overLimit: [UUID: [Saved]] = [:]

    /// Writes the profile's session cookies now, from its store; none if it has none; notes the counts at quit and launch.
    static func save(_ profile: Profile, forQuit: Bool = false, atLaunch: Bool = false) async {
        guard isOn, !quitting || forQuit, let store = profile.storeIfMade, store.isPersistent else { return }
        if shut[profile.id] != nil {
            // Never over a file not read yet.
            guard open(profile) else { unsaved.insert(profile.id); return }
            await ready(store)
        }
        guard !isRestoring(store) else { return }
        // Cookies an ended network process took go back before any are written.
        await NetworkProcessCookies.recover(store)
        let id = profile.id
        // Changes from here on are in the read below; one passed over is marked again.
        unsaved.remove(id)
        let turn = generation[id, default: 0] + 1
        generation[id] = turn
        let process = NetworkProcessCookies.process(of: store)
        lastRead[id] = ProcessInfo.processInfo.systemUptime
        let cookies = await store.httpCookieStore.allCookies()
        // A later save is under way, or the profile was removed meanwhile.
        guard generation[id] == turn, Profiles.shared.listed(id) != nil else { return }
        // Read from a process that ended meanwhile: the next save writes them.
        guard NetworkProcessCookies.noted(store, cookies: cookies, process: process) else { unsaved.insert(id); return }
        let kept = KeptCookies.clearsOnQuit(in: id) ? KeptCookies.sites(in: id) : nil
        let candidates = candidates(cookies, keeping: kept)
        let url = file(in: profile.folder)
        let before = overLimit[id]
        // Dated from the file, encoded and written off the main thread; a quit's save waits for it.
        let (count, left, dated) = await SessionFileQueue.shared.update(url) {
            let (chosen, left, dated) = capped(candidates, previous: before ?? read(url), now: Date())
            return (chosen.isEmpty ? nil : encode(chosen), (chosen.count, left, dated))
        }
        overLimit[id] = left > 0 ? dated : nil
        guard forQuit || atLaunch else { return }
        let lasting = cookies.filter { !$0.isSessionOnly }.count
        if forQuit { Diagnostics.note("Sign-ins kept at quit", quitNote(kept: count, left: left, lasting: lasting)) }
        if atLaunch { Diagnostics.note("Cookies at launch", launchNote(lasting: lasting)) }
    }

    /// What a quit's save says in Help › Report a Problem: counts only.
    nonisolated static func quitNote(kept: Int, left: Int, lasting: Int) -> String {
        "\(kept) session cookies" + (left > 0 ? ", \(left) past the limit left out" : "") + ", \(lasting) with an expiry date"
    }

    /// What a launch's save says: the lasting cookies WebKit kept on disk, to compare with the quit's (#502).
    nonisolated static func launchNote(lasting: Int) -> String { "\(lasting) with an expiry date" }

    /// The saves to run as Zigzag quits, after its cookie clearing: one per profile in use.
    static func quitJobs() -> [@MainActor () async -> Void] {
        guard isOn else { return [] }
        timer?.invalidate()
        quitting = true
        return Profiles.shared.opened.map { profile in { await save(profile, forQuit: true) } }
    }

    // MARK: Clearing

    /// The profile a store is, never a private window's: that one keeps nothing.
    static func profile(of store: WKWebsiteDataStore) -> Profile? {
        guard store.isPersistent else { return nil }
        return Profiles.shared.profile(ofStore: store)
    }

    /// A site's cookies, or every site's but the kept ones, were cleared in a store: they leave its saved file too.
    static func cleared(site: String?, keeping kept: Set<String> = [], in store: WKWebsiteDataStore) {
        guard let profile = profile(of: store) else { return }
        NetworkProcessCookies.forget(store)
        let url = file(in: profile.folder)
        shut[profile.id]?.append((site, kept))
        SessionFileQueue.shared.rewrite(url) { forget(site: site, keeping: kept, in: url) }
        Task { await save(profile) }
    }

    /// Hears a profile's cookie changes. The store doesn't retain it.
    private final class Watcher: NSObject, WKHTTPCookieStoreObserver {
        let profile: UUID
        init(profile: UUID) { self.profile = profile }

        nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            MainActor.assumeIsolated { SessionCookies.changed(profile) }
        }
    }
}

/// Session cookies live only in WebKit's network process; when it ends, the last ones read go back into the new one (#502).
@MainActor
enum NetworkProcessCookies {
    private struct Known {
        let process: Int
        let cookies: [HTTPCookie]
    }

    private static var known: [ObjectIdentifier: Known] = [:]
    private static var timer: Timer?
    /// How often the stores in use are checked, besides each navigation.
    static let checkInterval: TimeInterval = 5

    private static let processKey = "_networkProcessIdentifier"

    /// The network process the store's cookies are in now; 0 when none is running.
    static func process(of store: WKWebsiteDataStore) -> Int {
        guard store.responds(to: NSSelectorFromString(processKey)) else { return 0 }
        return (store.value(forKey: processKey) as? NSNumber)?.intValue ?? 0
    }

    /// Starts checking the stores in use every few seconds.
    static func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: checkInterval, repeats: true) { _ in
            MainActor.assumeIsolated {
                for profile in Profiles.shared.opened {
                    if let store = profile.storeIfMade { check(store) }
                }
            }
        }
        timer.tolerance = checkInterval / 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Reads the store's session cookies now, and which process holds them.
    static func note(_ store: WKWebsiteDataStore) async {
        await recover(store)
        let process = process(of: store)
        noted(store, cookies: await store.httpCookieStore.allCookies(), process: process)
    }

    /// Keeps `cookies` read from `store`, unless the process they were read from (`before`) ended meanwhile. With none
    /// known before (none was running, or WebKit doesn't say), they came from the one running now (#502).
    @discardableResult
    static func noted(_ store: WKWebsiteDataStore, cookies: [HTTPCookie], process before: Int) -> Bool {
        guard store.isPersistent, !SessionCookies.isRestoring(store) else { return false }
        let now = process(of: store)
        guard before == 0 || now == before else { return false }
        if now > 0 { known[ObjectIdentifier(store)] = Known(process: now, cookies: cookies.filter(\.isSessionOnly)) }
        return true
    }

    /// If the process holding the noted cookies ended, puts them back; pages wait for it (`SessionCookies.ready`).
    @discardableResult
    static func check(_ store: WKWebsiteDataStore) -> Bool {
        let key = ObjectIdentifier(store)
        guard let noted = known[key], process(of: store) != noted.process, !SessionCookies.isRestoring(store) else { return false }
        known[key] = nil
        SessionCookies.putBack(for: store) { await setBack(noted.cookies, into: store) }
        return true
    }

    /// `check`, then waits for what it put back.
    static func recover(_ store: WKWebsiteDataStore) async {
        check(store)
        if SessionCookies.isRestoring(store) { await SessionCookies.ready(store) }
    }

    /// The store's cookies were cleared: what was noted goes.
    static func forget(_ store: WKWebsiteDataStore) {
        known[ObjectIdentifier(store)] = nil
    }

    /// Sets the cookies the new process lacks, then notes its own.
    private static func setBack(_ cookies: [HTTPCookie], into store: WKWebsiteDataStore) async {
        let jar = store.httpCookieStore
        let missing = SessionCookies.lacking(cookies, in: await jar.allCookies())
        await jar.setSessionCookies(missing)
        let process = process(of: store)
        let now = await jar.allCookies()
        if process > 0, self.process(of: store) == process {
            known[ObjectIdentifier(store)] = Known(process: process, cookies: now.filter(\.isSessionOnly))
        }
        Diagnostics.note("Session cookies put back", "\(missing.count), after WebKit's network process ended")
    }
}

/// The sessionStorage sleeping tabs keep (#502), and open tabs' as Zigzag quits, kept across a relaunch that brings the
/// last session back, as Chrome does: a site that keeps you signed in there still has you signed in. One file per
/// profile, beside its session cookies, owner-only; never a private tab's.
@MainActor
enum SavedSessionStorage {
    /// One tab's, as it's written down. Its items never show in a description or a log.
    nonisolated struct Saved: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        var tab: UUID
        /// The page it was read from: only that page gets it back.
        var url: URL
        var origin: String
        var items: [[String]]
        /// WebKit's copy of every origin's and frame's in the tab (`WholeSession`).
        var data: Data? = nil

        var session: PageState.Session { PageState.Session(origin: origin, items: items, data: data) }
        var size: Int { items.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } } + (data?.count ?? 0) }

        var description: String { "SavedSessionStorage(\(items.count) items)" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: []) }
    }

    nonisolated struct File: Codable, Sendable {
        static let currentVersion = 1
        var version = 1
        var tabs: [Saved]
    }

    /// One tab carries what a page script should (`PageState.sleepReader`); a profile this many tabs, and this much.
    nonisolated static let maxTabSize = 250_000
    nonisolated static let maxTabs = 200
    nonisolated static let maxSize = 4_000_000

    nonisolated static func file(in folder: URL) -> URL { folder.appendingPathComponent("SessionStorage.json") }

    // MARK: Choosing and writing

    /// What a tab holds to write down: its sleeping page's sessionStorage, or `read` from its open page. Never a
    /// private tab's.
    static func entry(for tab: Tab, read: [UUID: Saved] = [:]) -> Saved? {
        guard !tab.isPrivate, !tab.isClosed else { return nil }
        if let saved = read[tab.id] { return saved }
        guard let state = tab.pageState, let session = state.session else { return nil }
        return Saved(tab: tab.id, url: state.url, origin: session.origin, items: session.items, data: session.data)
    }

    /// Within the caps: a tab that would take the rest past them is skipped, not the rest. `kept`: only those sites'
    /// (a profile that clears cookies when Zigzag quits keeps no others).
    nonisolated static func toSave(_ saved: [Saved], keeping kept: Set<String>? = nil) -> [Saved] {
        var total = 0
        var capped: [Saved] = []
        for var entry in saved where capped.count < maxTabs {
            // WebKit's copy may hold sites that aren't kept.
            if kept != nil { entry.data = nil }
            guard !entry.items.isEmpty || entry.data != nil, let host = URL(string: entry.origin)?.host()?.lowercased(), !host.isEmpty else { continue }
            if let kept, !KeptCookies.covers(kept, record: host) { continue }
            // Too big with WebKit's copy: the page's own still goes.
            if entry.data != nil, entry.size > maxTabSize || total + entry.size > maxSize, !entry.items.isEmpty { entry.data = nil }
            let size = entry.size
            guard size <= maxTabSize, total + size <= maxSize else { continue }
            total += size
            capped.append(entry)
        }
        return capped
    }

    nonisolated static func encode(_ saved: [Saved]) -> Data? { saved.isEmpty ? nil : JSONStore.encode(File(tabs: saved)) }

    /// Sealed with the Keychain's key as session cookies are, owner-only from the first byte; no file at all when
    /// there's nothing to keep.
    @discardableResult
    nonisolated static func write(_ saved: [Saved], to url: URL) -> Bool { SessionCookies.write(encode(saved), to: url) }

    nonisolated static func read(_ url: URL) -> [Saved] {
        guard let data = SessionFileCipher.read(url) else { return [] }
        if let version = JSONStore.version(in: data), version > File.currentVersion {
            JSONStore.keepNewerFile(at: url)
            return []
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == File.currentVersion else { return [] }
        return toSave(file.tabs)
    }

    // MARK: Putting it back

    /// Read at launch for the session's tabs, by tab, with the profile each was saved in.
    private static var waiting: [UUID: (profile: UUID, saved: Saved)] = [:]

    /// A profile's file at launch: read for the tabs the last session brings back, and kept until saving starts
    /// writes it again (a session left waiting may not come back before Zigzag quits); or (On launch is Open a new
    /// window) removed unread.
    static func prepare(_ url: URL, resumes: Bool, profile: UUID) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard resumes else { SessionCookies.remove(url); return }
        for saved in read(url) { waiting[saved.tab] = (profile, saved) }
    }

    /// A tab made from the last session: its page's sessionStorage goes back on it, before its first load.
    static func restore(into tab: Tab) {
        guard let entry = waiting.removeValue(forKey: tab.id), !tab.isPrivate, tab.profile.id == entry.profile else { return }
        tab.takeSavedSession(entry.saved.session, from: entry.saved.url)
    }

    /// Whether a tab's is still waiting to be put back.
    static func isWaiting(for id: UUID) -> Bool { waiting[id] != nil }

    // MARK: Saving while Zigzag runs

    /// On once the last session's tabs are made: nothing is written before. Never on while tests run.
    private(set) static var isOn = false
    /// Zigzag is quitting and the quit's save is written: nothing after it (tabs closing as windows go) writes over it.
    private static var quitting = false
    private static var scheduled = false

    /// From launch, before the session's tabs are made.
    static func start(resumes: Bool) {
        for profile in Profiles.shared.all {
            let url = file(in: profile.folder)
            // A file from before files were sealed is sealed now, so it isn't left readable until the next save.
            if resumes { SessionCookies.sealPlaintextFile(url) }
            prepare(url, resumes: resumes, profile: profile.id)
        }
    }

    /// The session's tabs are made: what none of them took is dropped, and the files are written for what they hold.
    static func started() {
        sessionLeftWaiting = false
        dropWaiting()
        isOn = true
        saveNow()
    }

    /// Opened for Zigzag Mini, an installed site or AI apps alone: saving starts once the session comes back.
    private static var sessionLeftWaiting = false

    /// The session waits for a browser window (`WindowManager.sessionWaiting`): its tabs take theirs when it comes back.
    static func waitForSession() { sessionLeftWaiting = true }

    /// The waiting session came back, or there was none to bring.
    static func sessionCameBack() { if sessionLeftWaiting { started() } }

    static func dropWaiting() { waiting = [:] }

    /// `Tab.forgetSessions` for the tabs the last session hasn't brought back yet, here and in the file.
    static func forgetWaiting(in profile: Profile, site: String?, keeping kept: Set<String>) {
        let mine = waiting.filter { $0.value.profile == profile.id }
        guard !mine.isEmpty else { return }
        for (tab, entry) in mine { waiting[tab] = left(of: entry.saved, site: site, keeping: kept).map { (profile.id, $0) } }
        let left = waiting.values.filter { $0.profile == profile.id }.map(\.saved)
        SessionFileQueue.shared.write(to: file(in: profile.folder)) { encode(left) }
    }

    /// What stays of a tab's once `site`'s data is cleared, or every site's but the `kept` ones' (`site` nil).
    private static func left(of saved: Saved, site: String?, keeping kept: Set<String>) -> Saved? {
        var saved = saved
        // WebKit's copy may hold any site's: it goes whichever site was cleared.
        saved.data = nil
        return saved.items.isEmpty || isCleared(saved.origin, site: site, keeping: kept) ? nil : saved
    }

    /// The file couldn't be opened at launch and can be now: the last session's tabs still asleep take theirs, but for
    /// the sites cleared since.
    static func open(_ profile: Profile, cleared: [SessionCookies.Cleared]) {
        let tabs = WindowManager.shared.openTabs
        for saved in read(file(in: profile.folder)) {
            guard let entry = cleared.reduce(saved as Saved?, { entry, clear in entry.flatMap { left(of: $0, site: clear.site, keeping: clear.kept) } }) else { continue }
            if sessionLeftWaiting {
                waiting[entry.tab] = (profile.id, entry)
            } else if let tab = tabs.first(where: { $0.id == entry.tab }), !tab.isPrivate, tab.profile.id == profile.id {
                tab.takeSavedSession(entry.session, from: entry.url)
            }
        }
        changed()
    }

    /// Whether what a page on `origin` keeps goes when `site`'s data is cleared, or every site's but the `kept` ones'
    /// (`site` nil). Sites are compared as WebKit keeps their data, by registrable domain: clearing app.example.com's
    /// clears accounts.example.com's too.
    nonisolated static func isCleared(_ origin: String, site: String?, keeping kept: Set<String>) -> Bool {
        let domain = URL(string: origin)?.host().map(SiteDataListing.site(of:))
        if let site { return domain == SiteDataListing.site(of: site) }
        return !kept.contains { SiteDataListing.site(of: $0) == domain }
    }

    /// A tab's kept sessionStorage changed: the files are written again, once, on the next turn of the run loop.
    static func changed() {
        guard isOn, !quitting, !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async {
            scheduled = false
            saveNow()
        }
    }

    /// Writes every profile's file now from what its tabs hold, with `read` for the open ones. How many tabs' it
    /// keeps, and how many held some it can't (past the caps, or not a kept site).
    @discardableResult
    static func saveNow(read: [UUID: Saved] = [:]) -> (kept: Int, left: Int) {
        guard isOn, !quitting else { return (0, 0) }
        let tabs = WindowManager.shared.openTabs
        var counts = (kept: 0, left: 0)
        // Never over a file not read yet.
        for profile in Profiles.shared.all where !profile.isHeadless && !SessionCookies.isShut(profile.id) {
            let kept = KeptCookies.clearsOnQuit(in: profile.id) ? KeptCookies.sites(in: profile.id) : nil
            let held = tabs.filter { $0.profile === profile }.compactMap { entry(for: $0, read: read) }
            let saved = toSave(held, keeping: kept)
            counts.kept += saved.count
            counts.left += held.count - saved.count
            // Encoded and written off the main thread.
            SessionFileQueue.shared.write(to: file(in: profile.folder)) { encode(saved) }
        }
        return counts
    }

    /// As Zigzag quits: open tabs' pages are asked for their sessionStorage side by side, and what answers within
    /// `wait` is written with what sleeping tabs hold. Nothing is written after.
    static func saveForQuit(within wait: TimeInterval, done: @escaping () -> Void) {
        guard isOn, !quitting else { done(); return }
        SessionCookies.openShut()
        let open = WindowManager.shared.openTabs.filter { !$0.isPrivate && $0.isLoaded }
        capture(open, within: wait) { read, answered in
            let (kept, left) = saveNow(read: read)
            let slow = open.count - answered
            Diagnostics.note("Sign-ins kept at quit", "sessionStorage of \(kept) tabs" + (left > 0 ? ", \(left) past the limit left out" : "")
                             + (slow > 0 ? ", \(slow) open tabs too slow to answer" : ""))
            SessionFileQueue.shared.finish()
            quitting = true
            done()
        }
    }

    /// Each tab's page's sessionStorage, read as a tab going to sleep reads it, for those that answer within `wait`.
    static func capture(_ tabs: [Tab], within wait: TimeInterval, done: @escaping ([UUID: Saved], _ answered: Int) -> Void) {
        let reading = Reading(count: tabs.count, done: done)
        guard !tabs.isEmpty else { reading.finish(); return }
        for tab in tabs {
            // The page's answer and WebKit's copy side by side, each written down as it comes: a page too busy to
            // answer still has WebKit's go.
            var answered: PageState?
            var whole: Data?
            func note() {
                let page = answered?.url ?? tab.webView?.url ?? tab.url
                if let page, let session = PageState.Session.kept(read: answered?.session, whole: whole, page: page) {
                    reading.read[tab.id] = Saved(tab: tab.id, url: page, origin: session.origin, items: session.items, data: session.data)
                }
            }
            let both = Countdown(2) {
                reading.answered += 1
                reading.tick()
            }
            tab.readPageState(includingSession: true) { state in
                answered = state
                note()
                both.tick()
            }
            if let webView = tab.webView {
                WholeSession.fetch(webView) { data in
                    whole = data
                    note()
                    both.tick()
                }
            } else {
                both.tick()
            }
        }
        // From the run loop, so the wait ends even while the main queue is held up.
        reading.perform(#selector(Reading.finish), with: nil, afterDelay: wait, inModes: [.common])
    }

    /// The answers `capture` waits for, handed on once: all in, or the wait over.
    private final class Reading: NSObject {
        var read: [UUID: Saved] = [:]
        /// Tabs whose page and WebKit both answered.
        var answered = 0
        private var left: Int
        private var done: (([UUID: Saved], Int) -> Void)?
        init(count: Int, done: @escaping ([UUID: Saved], Int) -> Void) {
            left = count
            self.done = done
        }
        func tick() {
            left -= 1
            if left <= 0 { finish() }
        }
        @objc func finish() {
            guard let call = done else { return }
            done = nil
            NSObject.cancelPreviousPerformRequests(withTarget: self)
            call(read, answered)
        }
    }
}

/// Writes the session cookie and sessionStorage files on one queue, in order, only when they changed (#651).
nonisolated final class SessionFileQueue: @unchecked Sendable {
    static let shared = SessionFileQueue()

    private let queue = DispatchQueue(label: "app.zigzag.session-files", qos: .utility)
    /// What each file was last written with; touched only on `queue`.
    private var written: [URL: Data] = [:]

    /// Writes what `make` gives (nil removes the file), made on the queue.
    func write(to url: URL, _ make: @escaping @Sendable () -> Data?) {
        queue.async { self.put(make(), at: url) }
    }

    /// `write`, returning once it's on disk.
    func writeAndWait(to url: URL, _ make: @escaping @Sendable () -> Data?) async {
        await update(url) { (make(), ()) }
    }

    /// Writes what `make` gives, made on the queue where it may read the file first, returning once it's on disk with
    /// what else `make` gave.
    func update<T: Sendable>(_ url: URL, _ make: @escaping @Sendable () -> (Data?, T)) async -> T {
        await withCheckedContinuation { (done: CheckedContinuation<T, Never>) in
            queue.async {
                let (data, result) = make()
                self.put(data, at: url)
                done.resume(returning: result)
            }
        }
    }

    /// Runs `change` on the file in turn; the next write goes to disk whatever it holds.
    func rewrite(_ url: URL, _ change: @escaping @Sendable () -> Void) {
        queue.async {
            change()
            self.written[url] = nil
        }
    }

    /// Waits for every write queued so far.
    func finish() { queue.sync {} }

    private func put(_ data: Data?, at url: URL) {
        if data == written[url], (data != nil) == FileManager.default.fileExists(atPath: url.path) { return }
        if SessionCookies.write(data, to: url) { written[url] = data }
    }
}

/// Where restored cookies are set: a store's cookies, or a made-up one in tests.
@MainActor
protocol SessionCookieJar: AnyObject {
    /// Returns once every one is set.
    func setSessionCookies(_ cookies: [HTTPCookie]) async
}

extension WKHTTPCookieStore: SessionCookieJar {
    func setSessionCookies(_ cookies: [HTTPCookie]) async {
        guard !cookies.isEmpty else { return }
        if #available(macOS 26.0, *) { return await setCookies(cookies) }
        // All sent at once, rather than a round trip each.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let left = Countdown(cookies.count) { done.resume() }
            for cookie in cookies { setCookie(cookie) { left.tick() } }
        }
    }
}

/// Calls its closure once, when it has ticked `count` times.
private final class Countdown {
    private var left: Int
    private var done: (() -> Void)?
    init(_ count: Int, done: @escaping () -> Void) {
        left = count
        self.done = done
    }
    func tick() {
        left -= 1
        guard left <= 0, let call = done else { return }
        done = nil
        call()
    }
}

/// Seals the session files (`SessionCookies.json`, `SessionStorage.json`) with a key from the Keychain, one key for each
/// profile's folder, so a copy of the folder (a backup, another account, a sync tool) doesn't bring its sign-ins with it
/// (#807). A file written before this is read as it is and sealed at the next launch or save; when the Keychain doesn't
/// give a key, a plaintext file still works, and a sealed one is kept, never replaced with a readable copy.
nonisolated enum SessionFileCipher {
    /// Where a key comes from. Tests hand in their own.
    nonisolated protocol KeyStore: Sendable {
        /// The key for `scope`, made when there isn't one yet; nil when it can't be had.
        func key(for scope: String) -> Data?
    }

    /// The first bytes of a sealed file: ZigZag Session File, then the format's version.
    static let magic = Data("ZZSF".utf8)
    static let format: UInt8 = 1
    private static let header = magic + Data([format])

    /// The group Zigzag's passwords are in is the one group its signature carries, so the keys are kept in it too, under
    /// a service of their own. They never sync: the files are on this Mac only.
    static let keychain = KeychainKeys()
    /// Under tests, keys of their own in memory, so no run reads or writes the person's Keychain.
    static let memory = MemoryKeys()

    /// What seals the files: the Keychain, or under tests, memory.
    static var keys: any KeyStore {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return memory }
        #endif
        return keychain
    }

    /// The key a file in `url`'s folder is sealed with: its profile's, or one for the first profile's folder (and any
    /// folder that isn't a profile's, as tests make).
    static func scope(of url: URL) -> String {
        let folder = url.deletingLastPathComponent().standardizedFileURL
        if folder.deletingLastPathComponent().lastPathComponent == "Profiles", let id = UUID(uuidString: folder.lastPathComponent) {
            return "profile." + id.uuidString.lowercased()
        }
        return "default"
    }

    /// Whether these bytes were sealed.
    static func isSealed(_ data: Data) -> Bool { data.starts(with: magic) }

    /// Whether the file is sealed and its key can't be had now, as while the Mac is locked.
    static func isShut(_ url: URL, keys: any KeyStore = SessionFileCipher.keys) -> Bool {
        isSealedFile(url) && keys.key(for: scope(of: url)) == nil
    }

    /// Whether a key can be had for the file now, making one when there is none yet.
    static func canSeal(_ url: URL, keys: any KeyStore = SessionFileCipher.keys) -> Bool { keys.key(for: scope(of: url)) != nil }

    // MARK: Reading and writing

    /// What's in the file: its bytes when they aren't sealed, opened when they are. Nil when it isn't there, or its key
    /// can't be had.
    static func read(_ url: URL, keys: any KeyStore = SessionFileCipher.keys) -> Data? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard isSealed(data) else { return data }
        return open(data, for: url, keys: keys)
    }

    /// Writes `data` sealed (nil removes the file), owner-only (0600) from the first byte, through a file beside it. With
    /// no key it writes plaintext only where the file is plaintext already or isn't there: a sealed file stays as it is,
    /// readable again when the Keychain answers.
    @discardableResult
    static func write(_ data: Data?, to url: URL, keys: any KeyStore = SessionFileCipher.keys) -> Bool {
        guard let data else {
            // Nothing to keep. A sealed file goes only once its key can be read, so a launch without the key doesn't
            // throw away the session it couldn't open (#807).
            if isSealedFile(url), keys.key(for: scope(of: url)) == nil { return false }
            remove(url)
            return true
        }
        let bytes: Data
        if let sealed = seal(data, for: url, keys: keys) {
            bytes = sealed
        } else if isSealedFile(url) {
            return false
        } else {
            bytes = data
        }
        let manager = FileManager.default
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard manager.createFile(atPath: temporary.path, contents: bytes, attributes: [.posixPermissions: 0o600]) else { return false }
        guard rename(temporary.path, url.path) == 0 else {
            try? manager.removeItem(at: temporary)
            return false
        }
        return true
    }

    static func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }

    // MARK: Sealing

    static func seal(_ data: Data, for url: URL, keys: any KeyStore = SessionFileCipher.keys) -> Data? {
        guard let key = keys.key(for: scope(of: url)) else { return nil }
        return seal(data, key: key)
    }

    static func seal(_ data: Data, key: Data) -> Data? {
        guard let sealed = try? AES.GCM.seal(data, using: SymmetricKey(data: key), authenticating: header), let combined = sealed.combined else { return nil }
        return header + combined
    }

    static func open(_ data: Data, for url: URL, keys: any KeyStore = SessionFileCipher.keys) -> Data? {
        guard let key = keys.key(for: scope(of: url)) else { return nil }
        return open(data, key: key)
    }

    static func open(_ data: Data, key: Data) -> Data? {
        guard data.starts(with: header), let box = try? AES.GCM.SealedBox(combined: data.dropFirst(header.count)) else { return nil }
        return try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: header)
    }

    /// Whether the file on disk starts sealed, read without loading all of it.
    private static func isSealedFile(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return isSealed((try? handle.read(upToCount: magic.count)) ?? Data())
    }
}

extension SessionFileCipher {
    /// Keys in Zigzag's own Keychain group, one 256-bit key for each folder, made the first time it's needed and kept for
    /// this run. A folder the Keychain can't answer for is asked about again after a few seconds, not on every read and
    /// write: a locked Mac gives no key until it's unlocked.
    nonisolated final class KeychainKeys: KeyStore, @unchecked Sendable {
        static let service = "app.zigzag.session-files"
        /// How long a refusal is remembered.
        static let retry: TimeInterval = 10
        private let ask: @Sendable (String) -> Data?
        private let now: @Sendable () -> TimeInterval
        private let lock = NSLock()
        private var kept: [String: Data] = [:]
        private var failed: [String: TimeInterval] = [:]

        init(ask: @escaping @Sendable (String) -> Data? = KeychainKeys.fromKeychain,
             now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
            self.ask = ask
            self.now = now
        }

        func key(for scope: String) -> Data? {
            lock.lock()
            defer { lock.unlock() }
            if let key = kept[scope] { return key }
            // A little under it, so the timer that asks this often is never too early.
            if let at = failed[scope], now() - at < Self.retry - 1 { return nil }
            guard let key = ask(scope) else {
                failed[scope] = now()
                return nil
            }
            failed[scope] = nil
            kept[scope] = key
            return key
        }

        static func fromKeychain(_ scope: String) -> Data? { find(scope) ?? make(scope) }

        private static func query(_ scope: String) -> [CFString: Any] {
            [kSecClass: kSecClassGenericPassword,
             kSecAttrService: service,
             kSecAttrAccount: scope,
             kSecUseDataProtectionKeychain: true,
             kSecAttrAccessGroup: PasswordStore.accessGroup]
        }

        private static func find(_ scope: String) -> Data? {
            var query = query(scope)
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var found: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
            return found as? Data
        }

        private static func make(_ scope: String) -> Data? {
            var bytes = Data(count: 32)
            let made = bytes.withUnsafeMutableBytes { buffer in
                SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
            }
            guard made == errSecSuccess else { return nil }
            var item = query(scope)
            // Only this Mac, only while it's unlocked: a key that syncs would travel with the backup it protects.
            item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            item[kSecAttrSynchronizable] = false
            item[kSecValueData] = bytes
            let status = SecItemAdd(item as CFDictionary, nil)
            // Another copy of Zigzag made it first.
            if status == errSecDuplicateItem { return find(scope) }
            return status == errSecSuccess ? bytes : nil
        }
    }

    /// A key for each folder, kept for this run: what tests seal their files with, never the person's Keychain.
    nonisolated final class MemoryKeys: KeyStore, @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [String: Data] = [:]

        func key(for scope: String) -> Data? {
            lock.lock()
            defer { lock.unlock() }
            if let key = kept[scope] { return key }
            var generator = SystemRandomNumberGenerator()
            let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
            kept[scope] = key
            return key
        }
    }
}
