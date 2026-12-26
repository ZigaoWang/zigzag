import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A Keychain that won't answer, as when it's locked or the build isn't signed.
private nonisolated struct NoKeys: SessionFileCipher.KeyStore {
    func key(for scope: String) -> Data? { nil }
}

/// Counts the Keychain's asks, across the threads that make them.
private nonisolated final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var asked: Int { lock.lock(); defer { lock.unlock() }; return count }
    func tick() { lock.lock(); count += 1; lock.unlock() }
}

/// A cookie store that keeps what it's given, slowly when asked to.
@MainActor
private final class FakeJar: SessionCookieJar {
    var cookies: [HTTPCookie] = []
    var delay: Duration = .zero

    func setSessionCookies(_ cookies: [HTTPCookie]) async {
        if delay > .zero { try? await Task.sleep(for: delay) }
        self.cookies += cookies
    }
}

@MainActor
@Suite(.serialized)
struct SessionCookiesTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SessionCookiesTests-\(UUID().uuidString)", isDirectory: true)
    private var url: URL { SessionCookies.file(in: folder) }

    private func cookie(_ name: String, domain: String, expires: Date? = nil, secure: Bool = false, httpOnly: Bool = false,
                        sameSite: HTTPCookieStringPolicy? = nil) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "v-\(name)", .domain: domain, .path: "/"]
        if let expires { properties[.expires] = expires }
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let sameSite { properties[.sameSitePolicy] = sameSite.rawValue }
        return HTTPCookie(properties: properties)!
    }

    private func save(_ cookies: [HTTPCookie]) {
        let chosen = SessionCookies.toSave(cookies)
        SessionCookies.write(chosen.isEmpty ? nil : SessionCookies.encode(chosen), to: url)
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    @Test func onlySessionCookiesComeBackAsTheyWere() async throws {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com", secure: true, httpOnly: true, sameSite: .sameSiteLax),
              cookie("kept", domain: "example.com", expires: Date().addingTimeInterval(86_400))])
        let jar = FakeJar()
        let count = await SessionCookies.restore(from: url, into: jar)
        #expect(count == 1)
        #expect(jar.cookies.count == 1)
        let back = try #require(jar.cookies.first)
        #expect(back.name == "wide" && back.value == "v-wide" && back.domain == ".youtube.com" && back.path == "/")
        #expect(back.isSessionOnly && back.isSecure && back.isHTTPOnly && back.sameSitePolicy == .sameSiteLax)
    }

    /// Microsoft's sign-in cookies as its servers send them come back from WebKit with every attribute (#502).
    @Test func microsoftSignInCookiesComeBackFromWebKitAsTheyWere() async {
        let page = URL(string: "https://login.microsoftonline.com/common/login")!
        let headers = [
            "ESTSAUTH=a; domain=.login.microsoftonline.com; path=/; secure; HttpOnly; SameSite=None",
            "ESTSAUTHPERSISTENT=b; expires=Wed, 03-Mar-2027 20:32:47 GMT; domain=.login.microsoftonline.com; path=/; secure; HttpOnly; SameSite=None",
            "buid=c; expires=Sun, 03-Jan-2027 20:32:47 GMT; path=/; secure; HttpOnly; SameSite=None",
            "fpc=d; expires=Sun, 03-Jan-2027 20:32:47 GMT; path=/; secure; HttpOnly; SameSite=None",
            "esctx=e; domain=.login.microsoftonline.com; path=/; secure; HttpOnly; SameSite=None",
            "x-ms-gateway-slice=f; path=/; secure; samesite=none; httponly",
        ]
        let sent = headers.flatMap { HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": $0], for: page) }
        let before = WKWebsiteDataStore.nonPersistent(), after = WKWebsiteDataStore.nonPersistent()
        for cookie in sent { await before.httpCookieStore.setCookie(cookie) }
        let saved = SessionCookies.toSave(await before.httpCookieStore.allCookies())
        await after.httpCookieStore.setSessionCookies(saved.compactMap(\.cookie))
        func shape(_ cookie: HTTPCookie) -> String {
            "\(cookie.name)=\(cookie.value) \(cookie.domain)\(cookie.path) \(cookie.isSecure) \(cookie.isHTTPOnly) \(cookie.sameSitePolicy?.rawValue ?? "-")"
        }
        let expected = sent.filter(\.isSessionOnly).map(shape).sorted()
        #expect(expected == ["ESTSAUTH=a .login.microsoftonline.com/ true true none", "esctx=e .login.microsoftonline.com/ true true none",
                             "x-ms-gateway-slice=f login.microsoftonline.com/ true true none"])
        let back = await after.httpCookieStore.allCookies()
        #expect(back.filter { !$0.isSessionOnly }.isEmpty)
        #expect(back.map(shape).sorted() == expected)
    }

    /// The report counts the cookies with an expiry date at quit and launch, to show whether WebKit kept them (#502).
    @Test func quitAndLaunchNotesCountLastingCookies() {
        #expect(SessionCookies.quitNote(kept: 247, left: 0, lasting: 1530) == "247 session cookies, 1530 with an expiry date")
        #expect(SessionCookies.quitNote(kept: 2000, left: 3, lasting: 9) == "2000 session cookies, 3 past the limit left out, 9 with an expiry date")
        #expect(SessionCookies.launchNote(lasting: 1530) == "1530 with an expiry date")
    }

    /// Put back at launch, the file stays until a save writes over it: a run that never gets to save them (#502)
    /// still has them at the next launch.
    @Test func theFileStaysUntilASaveReplacesIt() async {
        defer { cleanUp() }
        save([cookie("ESTSAUTH", domain: ".login.microsoftonline.com", secure: true, httpOnly: true)])
        await SessionCookies.restore(from: url, into: FakeJar())
        let jar = FakeJar()
        #expect(await SessionCookies.restore(from: url, into: jar) == 1)
        #expect(jar.cookies.map(\.name) == ["ESTSAUTH"])
    }

    /// A read with no network process known before it (none was running, or WebKit doesn't say which) is saved: it
    /// came from the one running now (#502).
    @Test func aReadWithNoKnownNetworkProcessIsSaved() {
        let store = WKWebsiteDataStore.default()
        defer { NetworkProcessCookies.forget(store) }
        #expect(NetworkProcessCookies.noted(store, cookies: [], process: 0))
    }

    /// The periodic save writes only a profile whose cookies changed since its last save, not every profile in use.
    @Test func onlyAProfileWithAChangeIsLeftForThePeriodicSave() {
        let changed = UUID(), quiet = UUID()
        SessionCookies.changed(changed)
        #expect(SessionCookies.unsaved.contains(changed))
        #expect(!SessionCookies.unsaved.contains(quiet))
    }

    /// A change after a quiet spell is saved in 5 seconds; while they keep coming, the saves are 20 seconds apart.
    @Test func savesAreFurtherApartWhileCookiesKeepChanging() {
        #expect(SessionCookies.delay(sinceRead: nil) == 5)
        #expect(SessionCookies.delay(sinceRead: 60) == 5)
        #expect(SessionCookies.delay(sinceRead: 0) == 20)
        #expect(SessionCookies.delay(sinceRead: 8) == 12)
        #expect(SessionCookies.delay(sinceRead: 18) == 5)
    }

    /// WebKit stops telling of cookie changes once the network process it was watching ends: from then on the periodic
    /// save writes the profile every time, as it does when WebKit doesn't say which process it is.
    @Test func aProfileWhoseChangesMayGoUnheardIsSavedEachTime() {
        #expect(!SessionCookies.periodicSave(unsaved: false, watchedIn: 41, now: 41))
        #expect(SessionCookies.periodicSave(unsaved: true, watchedIn: 41, now: 41))
        #expect(SessionCookies.periodicSave(unsaved: false, watchedIn: 41, now: 57))
        #expect(SessionCookies.periodicSave(unsaved: false, watchedIn: 0, now: 0))
        // Between those, only one whose process is known to have ended: it may end again with a new sign-in in it.
        #expect(SessionCookies.periodicSave(unsaved: false, watchedIn: 41, now: 57, round: false))
        #expect(!SessionCookies.periodicSave(unsaved: true, watchedIn: 41, now: 41, round: false))
        #expect(!SessionCookies.periodicSave(unsaved: false, watchedIn: 0, now: 57, round: false))
    }

    @Test func aHostOnlyCookieStaysOnItsHost() async throws {
        defer { cleanUp() }
        save([cookie("sid", domain: "www.example.com")])
        let jar = FakeJar()
        await SessionCookies.restore(from: url, into: jar)
        #expect(try #require(jar.cookies.first).domain == "www.example.com")
    }

    @Test func openANewWindowDropsThemUnread() {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com")])
        let key = NSObject()
        var asked = false
        let began = SessionCookies.prepare(url, resumes: false, for: key) { asked = true; return FakeJar() }
        #expect(!began && !asked && !SessionCookies.isRestoring(key))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// A file a newer Zigzag wrote is left as it is: not read empty, not saved over, not removed.
    @Test func aNewerCookiesFileIsLeftAsItIs() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let future = try JSONSerialization.data(withJSONObject: [
            "version": 2,
            "cookies": [["name": "sid", "value": "future", "domain": "example.com", "path": "/", "secure": false, "httpOnly": false]]
        ])
        try future.write(to: url)
        #expect(SessionCookies.read(url).isEmpty)
        let kept = try #require(SessionCookies.encode([SessionCookies.Saved(name: "sid", value: "mine", domain: "example.com")]))
        #expect(!SessionCookies.write(kept, to: url))
        #expect(try Data(contentsOf: url) == future)
        // As when Zigzag opens a new window.
        let began = SessionCookies.prepare(url, resumes: false, for: NSObject()) { FakeJar() }
        #expect(!began)
        #expect(try Data(contentsOf: url) == future)
        SessionCookies.remove(url)
        #expect(try Data(contentsOf: url) == future)
    }

    @Test func aNewerSessionStorageFileIsLeftAsItIs() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = SavedSessionStorage.file(in: folder)
        let future = try JSONSerialization.data(withJSONObject: ["version": 2, "tabs": [], "later": true])
        try future.write(to: file)
        #expect(SavedSessionStorage.read(file).isEmpty)
        let entry = SavedSessionStorage.Saved(tab: UUID(), url: URL(string: "https://example.com/")!, origin: "https://example.com",
                                              items: [["key", "mine"]])
        #expect(!SavedSessionStorage.write([entry], to: file))
        #expect(try Data(contentsOf: file) == future)
    }

    @Test func theyreBackBeforeThePageAsksForAnything() async {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com")])
        let key = NSObject()
        let jar = FakeJar()
        jar.delay = .milliseconds(300)
        #expect(SessionCookies.prepare(url, resumes: true, for: key) { jar })
        #expect(SessionCookies.isRestoring(key))
        // What a page's first navigation waits on.
        await SessionCookies.ready(key)
        #expect(jar.cookies.map(\.name) == ["wide"])
        #expect(!SessionCookies.isRestoring(key))
    }

    @Test func aStuckRestoreHoldsPagesOnlySoLong() async {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com")])
        let key = NSObject()
        let jar = FakeJar()
        jar.delay = .seconds(5)
        SessionCookies.prepare(url, resumes: true, for: key) { jar }
        let start = Date()
        defer { Diagnostics.forget(since: start) }
        await SessionCookies.ready(key)
        #expect(Date().timeIntervalSince(start) < 4)
        // Help › Report a Problem says a page went on without them (#502).
        #expect(Diagnostics.events.contains { $0.kind == "Session cookies late" && $0.date >= start })
    }

    @Test func privateWindowsKeepNone() {
        #expect(SessionCookies.profile(of: WKWebsiteDataStore.nonPersistent()) == nil)
    }

    @Test func theFileIsOwnerOnly() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data("{}".utf8), attributes: [.posixPermissions: 0o644])
        save([cookie("wide", domain: ".youtube.com")])
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        // Nothing to keep: no file at all.
        save([])
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func clearingASiteTakesItsSavedCookies() {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com"), cookie("pref", domain: "m.youtube.com"), cookie("sid", domain: "example.com"),
              cookie("sid", domain: "github.com")])
        SessionCookies.forget(site: "youtube.com", in: url)
        #expect(Set(SessionCookies.read(url).map(\.domain)) == ["example.com", "github.com"])
        // Every site's but the kept ones.
        SessionCookies.forget(site: nil, keeping: ["github.com"], in: url)
        #expect(SessionCookies.read(url).map(\.domain) == ["github.com"])
        SessionCookies.forget(site: nil, in: url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func clearingOnQuitKeepsOnlyKeptSites() {
        let saved = SessionCookies.toSave([cookie("a", domain: ".github.com"), cookie("b", domain: "www.example.com")], keeping: ["github.com"])
        #expect(saved.map(\.domain) == [".github.com"])
    }

    @Test func theSizeIsCapped() throws {
        let many = (0..<(SessionCookies.maxCount + 500)).map { cookie("c\($0)", domain: "example.com") }
        #expect(SessionCookies.toSave(many).count == SessionCookies.maxCount)
        let value = String(repeating: "x", count: 3000)
        let big = try (0..<500).map { try #require(HTTPCookie(properties: [.name: "b\($0)", .value: value, .domain: "example.com", .path: "/"])) }
        let saved = SessionCookies.toSave(big)
        #expect(saved.count < 500 && !saved.isEmpty)
        #expect(saved.map(\.bytes).reduce(0, +) <= SessionCookies.maxBytes)
    }

    /// Session cookies pile up across relaunches; past the limit, the ones a site set lately (a sign-in) stay, not the
    /// first by name, which put every host-only one after every domain-wide one (#502).
    @Test func pastTheLimitARecentSignInStaysOverOldCookies() {
        let old = Date(timeIntervalSince1970: 1_000_000)
        let piled = (0..<SessionCookies.maxCount).map { cookie("s", domain: ".site\($0).example") }
        let before = SessionCookies.toSave(piled, now: old)
        #expect(before.count == SessionCookies.maxCount)
        let signIn = cookie("ESTSAUTH", domain: "login.microsoftonline.com", secure: true, httpOnly: true)
        let saved = SessionCookies.toSave(piled + [signIn], previous: before, now: old.addingTimeInterval(60))
        #expect(saved.count == SessionCookies.maxCount)
        #expect(saved.contains { $0.name == "ESTSAUTH" && $0.domain == "login.microsoftonline.com" })
        // One a site changed counts as new too; one left as it was keeps its date.
        let changed = cookie("s", domain: ".site5.example", expires: nil)
        let renewed = SessionCookies.toSave([changed], previous: [SessionCookies.Saved(name: "s", value: "older", domain: ".site5.example", changed: old)], now: old.addingTimeInterval(60))
        #expect(renewed.first?.changed == old.addingTimeInterval(60))
        #expect(SessionCookies.toSave([changed], previous: before, now: old.addingTimeInterval(60)).first?.changed == old)
    }

    /// Save after save past the limit, the ones left out keep their dates, so they never push the sign-in out.
    @Test func pastTheLimitASignInStaysThroughLaterSaves() {
        let old = Date(timeIntervalSince1970: 1_000_000)
        var cookies = (0..<SessionCookies.maxCount + 300).map { cookie("s", domain: ".site\($0).example") }.map(SessionCookies.Saved.init)
        var previous = SessionCookies.capped(cookies, previous: [], now: old).dated
        cookies.append(SessionCookies.Saved(cookie("ESTSAUTH", domain: "login.microsoftonline.com", secure: true, httpOnly: true)))
        for day in 1...20 {
            // One more site each time.
            cookies.append(SessionCookies.Saved(cookie("s", domain: ".new\(day).example")))
            let saved = SessionCookies.capped(cookies, previous: previous, now: old.addingTimeInterval(TimeInterval(day) * 60))
            #expect(saved.kept.count == SessionCookies.maxCount && saved.left == cookies.count - SessionCookies.maxCount)
            #expect(saved.kept.contains { $0.name == "ESTSAUTH" }, "gone at save \(day)")
            previous = saved.dated
        }
    }

    /// Files written before cookies were dated, and before files were sealed, still come back.
    @Test func anUndatedFileStillComesBack() async throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = Data(#"{"version":1,"cookies":[{"name":"sid","value":"v","domain":"example.com","path":"/","secure":false,"httpOnly":false}]}"#.utf8)
        try data.write(to: url)
        let jar = FakeJar()
        #expect(await SessionCookies.restore(from: url, into: jar) == 1)
        #expect(jar.cookies.first?.name == "sid")
    }

    /// Both files are sealed with a key that isn't in them, so a copy of the folder doesn't bring its sign-ins with it
    /// (#807).
    @Test func theFilesAreSealedWithAKeyThatIsNotInThem() throws {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com")])
        let data = try Data(contentsOf: url)
        #expect(SessionFileCipher.isSealed(data))
        #expect(!String(decoding: data, as: UTF8.self).contains("v-wide"))
        #expect(SessionCookies.read(url).map(\.name) == ["wide"])
        SavedSessionStorage.write([stored()], to: storageURL)
        #expect(SessionFileCipher.isSealed(try Data(contentsOf: storageURL)))
        #expect(SavedSessionStorage.read(storageURL).count == 1)
    }

    /// A sealed file is never replaced with a readable one when the Keychain won't answer: the next launch that has the
    /// key still finds it (#807).
    @Test func aSealedFileIsNeverMadeReadableWithoutItsKey() throws {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com")])
        let sealed = try Data(contentsOf: url)
        let newer = SessionCookies.encode([SessionCookies.Saved(name: "sid", value: "v", domain: "example.com")])
        #expect(!SessionCookies.write(newer, to: url, keys: NoKeys()))
        #expect(try Data(contentsOf: url) == sealed)
        #expect(SessionCookies.read(url, keys: NoKeys()).isEmpty)
        #expect(SessionCookies.read(url).map(\.name) == ["wide"])
    }

    /// A save with nothing to keep doesn't delete a sealed file whose key can't be read; clearing every site still does,
    /// because that's the person's choice (#807).
    @Test func anEmptySaveKeepsASealedFileWithoutItsKey() throws {
        defer { cleanUp() }
        save([cookie("wide", domain: ".youtube.com")])
        let sealed = try Data(contentsOf: url)
        #expect(!SessionCookies.write(nil, to: url, keys: NoKeys()))
        #expect(try Data(contentsOf: url) == sealed)
        SessionCookies.forget(site: nil, in: url, keys: NoKeys())
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// With no Keychain, a file that was plaintext stays readable and is written plaintext: the feature keeps working
    /// rather than losing the sign-ins.
    @Test func aPlaintextFileStillWorksWithoutAKey() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = Data(#"{"version":1,"cookies":[{"name":"sid","value":"v","domain":"example.com","path":"/","secure":false,"httpOnly":false}]}"#.utf8)
        try old.write(to: url)
        #expect(SessionCookies.read(url, keys: NoKeys()).map(\.name) == ["sid"])
        let newer = SessionCookies.encode([SessionCookies.Saved(name: "sid2", value: "v", domain: "example.com")])
        #expect(SessionCookies.write(newer, to: url, keys: NoKeys()))
        #expect(!SessionFileCipher.isSealed(try Data(contentsOf: url)))
        #expect(SessionCookies.read(url, keys: NoKeys()).map(\.name) == ["sid2"])
    }

    /// The Keychain is asked once for a profile's key, and a refusal is remembered a few seconds, so a save doesn't ask
    /// again every time (#807) and a Mac unlocked since gives it.
    @Test func theKeychainIsAskedOnceForEachProfile() {
        let asked = Asked(), clock = Asked(), key = Data(repeating: 7, count: 32)
        let keys = SessionFileCipher.KeychainKeys(ask: { _ in asked.tick(); return asked.asked > 2 ? key : nil }, now: { TimeInterval(clock.asked) })
        #expect(keys.key(for: "profile.a") == nil)
        #expect(keys.key(for: "profile.a") == nil)
        #expect(keys.key(for: "profile.b") == nil)
        #expect(asked.asked == 2)
        for _ in 0..<10 { clock.tick() }
        #expect(keys.key(for: "profile.a") == key)
        #expect(keys.key(for: "profile.a") == key)
        #expect(asked.asked == 3)
    }

    /// Zigzag started while the Mac was locked: once the Keychain answers, the last session's cookies go back where the
    /// store has none, a tab still asleep takes its sessionStorage, and a site cleared meanwhile stays cleared.
    @Test func aLaunchWhileLockedPutsSignInsBackOnceUnlocked() async throws {
        let library = Library.shared
        let info = library.addProfile(name: "Locked launch test")
        let profile = Profiles.shared.profile(info.id)
        let space = library.addSpace(name: "Locked launch", profile: info.id).id
        let controller = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        defer {
            controller.window?.close()
            WindowManager.shared.forgetClosedForTesting()
            library.takeBackSpace(space)
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            try? FileManager.default.removeItem(at: profile.folder)
        }
        let asleep = Tab(url: URL(string: "https://login.example.com/app"), spaceID: space), cleared = Tab(url: URL(string: "https://app.cleared.org/app"), spaceID: space)
        controller.tabManager.adopt([asleep, cleared], in: space)
        let file = SessionCookies.file(in: profile.folder), storage = SavedSessionStorage.file(in: profile.folder)
        SessionCookies.write(SessionCookies.encode(SessionCookies.toSave([cookie("old", domain: "example.com"), cookie("both", domain: "example.com"),
                                                                          cookie("gone", domain: "cleared.org")])), to: file)
        SavedSessionStorage.write([stored(asleep.id), stored(cleared.id, origin: "https://app.cleared.org")], to: storage)
        #expect(SessionFileCipher.isShut(file, keys: NoKeys()) && !SessionFileCipher.isShut(file))
        SessionCookies.debugShut(profile)

        // Signed in again since, and another site cleared.
        let jar = profile.store.httpCookieStore
        let newer = try #require(HTTPCookie(properties: [.name: "both", .value: "newer", .domain: "example.com", .path: "/"]))
        await jar.setSessionCookies([newer])
        Tab.forgetSessions(in: profile.store, site: "cleared.org")
        SessionCookies.cleared(site: "cleared.org", in: profile.store)

        SessionCookies.openShut()
        #expect(!SessionCookies.isShut(info.id))
        await SessionCookies.ready(profile.store)
        let there = Dictionary(await jar.allCookies().map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
        #expect(there == ["old": "v-old", "both": "newer"])
        #expect(asleep.pageState?.session?.items == stored(asleep.id).items)
        #expect(cleared.pageState?.session == nil)
    }

    @Test func aValueNeverShowsInADescription() {
        let saved = SessionCookies.Saved(cookie("sid", domain: "example.com"))
        #expect(!String(describing: saved).contains("v-sid"))
        #expect(!String(reflecting: saved).contains("v-sid"))
    }

    // MARK: sessionStorage (#502)

    private var storageURL: URL { SavedSessionStorage.file(in: folder) }

    private func stored(_ tab: UUID = UUID(), origin: String = "https://login.example.com", size: Int = 10) -> SavedSessionStorage.Saved {
        SavedSessionStorage.Saved(tab: tab, url: URL(string: origin + "/app")!, origin: origin, items: [["k", String(repeating: "v", count: size - 1)]])
    }

    @Test func sessionStorageWaitsForItsTabAndTheFileStays() {
        defer { cleanUp() }
        let tab = UUID()
        SavedSessionStorage.write([stored(tab)], to: storageURL)
        #expect(SavedSessionStorage.read(storageURL).map(\.tab) == [tab])
        SavedSessionStorage.prepare(storageURL, resumes: true, profile: Profile.defaultID)
        #expect(SavedSessionStorage.isWaiting(for: tab))
        // Kept until saving starts, in case the session waits for a window and Zigzag quits first.
        #expect(FileManager.default.fileExists(atPath: storageURL.path))
        // Another tab made from the session takes nothing of it.
        SavedSessionStorage.restore(into: Tab(url: URL(string: "https://login.example.com/app"), spaceID: Library.shared.spaces[0].id))
        #expect(SavedSessionStorage.isWaiting(for: tab))
        // What no tab took is dropped once the session's tabs are made.
        SavedSessionStorage.dropWaiting()
        #expect(!SavedSessionStorage.isWaiting(for: tab))
    }

    /// A site's data cleared while the session still waits for a window (Zigzag opened for Zigzag Mini alone): what
    /// waits for the site's tabs goes, from the file too; another site's and another profile's stay.
    @Test func clearingASiteTakesTheSessionStorageThatWaits() throws {
        let library = Library.shared
        let info = library.addProfile(name: "Waiting session test")
        let profile = Profiles.shared.profile(info.id)
        defer {
            SavedSessionStorage.dropWaiting()
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
            try? FileManager.default.removeItem(at: profile.folder)
        }
        let file = SavedSessionStorage.file(in: profile.folder)
        let signedIn = UUID(), sister = UUID(), other = UUID(), elsewhere = UUID()
        var whole = stored(other, origin: "https://other.org")
        whole.data = Data(repeating: 7, count: 64)
        SavedSessionStorage.write([stored(signedIn), stored(sister, origin: "https://app.example.com"), whole], to: file)
        SavedSessionStorage.prepare(file, resumes: true, profile: info.id)
        SavedSessionStorage.write([stored(elsewhere)], to: storageURL)
        defer { cleanUp() }
        SavedSessionStorage.prepare(storageURL, resumes: true, profile: UUID())

        // A private window's data is its own.
        Tab.forgetSessions(in: .nonPersistent(), site: "example.com")
        #expect(SavedSessionStorage.isWaiting(for: signedIn))
        Tab.forgetSessions(in: profile.store, site: "example.com")
        #expect(!SavedSessionStorage.isWaiting(for: signedIn) && !SavedSessionStorage.isWaiting(for: sister))
        #expect(SavedSessionStorage.isWaiting(for: other) && SavedSessionStorage.isWaiting(for: elsewhere))
        SessionFileQueue.shared.finish()
        let left = SavedSessionStorage.read(file)
        #expect(left.map(\.tab) == [other])
        // WebKit's copy of the whole tab may hold the cleared site's.
        #expect(left.first?.items == whole.items && left.first?.data == nil)
        // Every site's but the kept ones', then every site's.
        Tab.forgetSessions(in: profile.store, keeping: ["other.org"])
        #expect(SavedSessionStorage.isWaiting(for: other))
        Tab.forgetSessions(in: profile.store)
        #expect(!SavedSessionStorage.isWaiting(for: other))
        SessionFileQueue.shared.finish()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func openANewWindowDropsSessionStorageUnread() {
        defer { cleanUp() }
        let tab = UUID()
        SavedSessionStorage.write([stored(tab)], to: storageURL)
        SavedSessionStorage.prepare(storageURL, resumes: false, profile: Profile.defaultID)
        #expect(!SavedSessionStorage.isWaiting(for: tab))
        #expect(!FileManager.default.fileExists(atPath: storageURL.path))
    }

    @Test func aPrivateTabsSessionStorageIsNeverKept() {
        let tab = Tab(url: URL(string: "https://login.example.com/app"), spaceID: Library.shared.spaces[0].id)
        tab.privateStore = .nonPersistent()
        let saved = stored(tab.id)
        #expect(SavedSessionStorage.entry(for: tab, read: [tab.id: saved]) == nil)
        tab.takeSavedSession(saved.session, from: saved.url)
        #expect(tab.pageState == nil)
    }

    @Test func theSessionStorageFileIsOwnerOnly() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: storageURL.path, contents: Data("{}".utf8), attributes: [.posixPermissions: 0o644])
        SavedSessionStorage.write([stored()], to: storageURL)
        let permissions = try FileManager.default.attributesOfItem(atPath: storageURL.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        SavedSessionStorage.write([], to: storageURL)
        #expect(!FileManager.default.fileExists(atPath: storageURL.path))
    }

    @Test func savedSessionStorageIsCappedATabAtATime() {
        let big = stored(size: SavedSessionStorage.maxTabSize + 1)
        let small = stored()
        #expect(SavedSessionStorage.toSave([big, small]) == [small])
        // Past the total, the tabs that still fit go.
        let tabs = (0..<20).map { _ in stored(size: 240_000) } + [small]
        let saved = SavedSessionStorage.toSave(tabs)
        #expect(saved.contains(small) && saved.count < tabs.count)
        #expect(saved.map(\.size).reduce(0, +) <= SavedSessionStorage.maxSize)
        #expect(SavedSessionStorage.toSave((0..<300).map { _ in stored() }).count == SavedSessionStorage.maxTabs)
        // An opaque origin or nothing in it: nothing to keep.
        #expect(SavedSessionStorage.toSave([stored(origin: "null"), SavedSessionStorage.Saved(tab: UUID(), url: small.url, origin: small.origin, items: [])]).isEmpty)
        // A profile that clears cookies as Zigzag quits keeps only its kept sites'.
        #expect(SavedSessionStorage.toSave([small, stored(origin: "https://other.org")], keeping: ["example.com"]) == [small])
    }

    /// WebKit's copy of a tab's every origin and frame goes in the file and comes back, but never for a profile that
    /// clears cookies as Zigzag quits: it may hold sites that aren't kept (#502).
    @Test func wholeTabSessionStorageIsKeptButNotPastClearing() throws {
        var whole = stored()
        whole.data = Data(repeating: 7, count: 64)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("whole-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        SavedSessionStorage.write([whole], to: file)
        #expect(SavedSessionStorage.read(file) == [whole])
        #expect(SavedSessionStorage.read(file).first?.session.data == whole.data)
        #expect(SavedSessionStorage.toSave([whole], keeping: ["example.com"]).first?.data == nil)
        // WebKit's copy alone, for a page that didn't answer, is still kept.
        let alone = SavedSessionStorage.Saved(tab: UUID(), url: whole.url, origin: whole.origin, items: [], data: whole.data)
        #expect(SavedSessionStorage.toSave([alone]) == [alone])
        #expect(SavedSessionStorage.toSave([alone], keeping: ["example.com"]).isEmpty)
        // Too big with it, the page's own still goes.
        var big = stored()
        big.data = Data(repeating: 7, count: SavedSessionStorage.maxTabSize)
        #expect(SavedSessionStorage.toSave([big]).first?.items == big.items)
        #expect(SavedSessionStorage.toSave([big]).first?.data == nil)
    }

    @Test func savedSessionStorageNeverShowsInADescription() {
        let saved = SavedSessionStorage.Saved(tab: UUID(), url: URL(string: "https://a.example/")!, origin: "https://a.example", items: [["token", "secret-value"]])
        #expect(!String(describing: saved).contains("secret-value"))
        #expect(!String(reflecting: saved).contains("secret-value"))
    }
}

/// Session cookie and sessionStorage files are written off the main thread, in order, and a quit waits for them (#651).
@MainActor struct SessionFileQueueTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SessionFileQueueTests-\(UUID().uuidString)", isDirectory: true)

    private func cookies(_ value: String) -> Data? {
        SessionCookies.encode([SessionCookies.Saved(name: "sid", value: value, domain: "example.com")])
    }

    private func storage(_ value: String) -> Data? {
        SavedSessionStorage.encode([SavedSessionStorage.Saved(tab: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                                                              url: URL(string: "https://example.com/")!, origin: "https://example.com",
                                                              items: [["key", value]])])
    }

    @Test func whatWasWrittenJustBeforeQuitIsOnDiskAfter() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = SessionFileQueue.shared
        let cookieFile = SessionCookies.file(in: folder), storageFile = SavedSessionStorage.file(in: folder)
        let before = DiskWatch.count
        for i in 0..<50 {
            let a = cookies("value \(i)"), b = storage("value \(i)")
            files.write(to: cookieFile) { a }
            files.write(to: storageFile) { b }
        }
        #expect(DiskWatch.count == before)
        // What the quit waits for.
        files.finish()
        #expect(SessionCookies.read(cookieFile).map(\.value) == ["value 49"])
        #expect(SavedSessionStorage.read(storageFile).map(\.items) == [[["key", "value 49"]]])
        // Sealed on the way to disk, as every session file is (#807).
        #expect(SessionFileCipher.isSealed(try Data(contentsOf: cookieFile)))
    }

    @Test func aQuitsCookieSaveReturnsOnceWritten() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = SessionCookies.file(in: folder), data = cookies("last")
        await SessionFileQueue.shared.writeAndWait(to: file) { data }
        #expect(SessionCookies.read(file).map(\.value) == ["last"])
    }

    @Test func nothingToKeepRemovesTheFileAndClearingWritesItAgain() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = SessionFileQueue.shared, file = SessionCookies.file(in: folder), data = cookies("kept")
        files.write(to: file) { data }
        files.write(to: file) { nil }
        files.finish()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        files.write(to: file) { data }
        // A site cleared from the file: the same cookies saved again go back to disk.
        files.rewrite(file) { SessionCookies.forget(site: "example.com", in: file) }
        files.write(to: file) { data }
        files.finish()
        #expect(SessionCookies.read(file).map(\.value) == ["kept"])
    }
}
