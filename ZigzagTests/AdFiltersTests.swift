import AppKit
import CryptoKit
import JavaScriptCore
import Testing
import WebKit
@testable import Zigzag

/// The community lists' site filters (Web/AdFilters.swift): downloaded, checked and kept, built by Ghostery's engine,
/// and handed to pages of their own site only (#129). The lists and scriptlets here are made up for the tests:
/// uBlock Origin's own are never part of Zigzag or its tests.
@MainActor
@Suite(.serialized)
struct AdFiltersTests {
    // MARK: Made-up lists and scriptlets

    private static func list(_ title: String, _ filters: String, expires: String = "12 hours") -> Data {
        Data(("! Title: \(title)\n! Expires: \(expires)\n" + String(repeating: "! A line the list keeps for its readers.\n", count: 40) + filters + "\n").utf8)
    }

    private static let filters = list("Test filters", """
        www.youtube.com##+js(set-flag, zigzagFlag, yes)
        www.youtube.com##+js(mark-apart)
        www.youtube.com##.ad-box
        """)

    private static let quickFixes = list("Test quick fixes", "example.org##+js(set-flag, zigzagFlag, fixed)")
    private static let unbreak = list("Test unbreak", "example.org#@#+js(set-flag, zigzagFlag, fixed)", expires: "5 days")

    /// Zigzag's own list as the website might serve it, in place of the one in the app.
    private static let zigzagFixes = list("Test Zigzag fixes", "example.net##+js(set-flag, zigzagFlag, ours)")

    /// Fifty scriptlets, as the engine's resources are shaped: one that sets a value on the page, one that runs apart
    /// from the page's scripts, two that note what they were asked to stop under the names of uBlock Origin's, and
    /// others that do nothing.
    private static let scriptlets: Data = {
        var all: [[String: Any]] = [
            ["name": "set-flag.js", "aliases": ["sf.js"], "body": "function setFlag(name, value) { window[name] = value; }", "dependencies": []],
            ["name": "mark-apart.js", "aliases": [], "executionWorld": "ISOLATED",
             "body": "function markApart() { window.zigzagApart = true; document.documentElement.dataset.apart = 'yes'; }", "dependencies": []],
            ["name": "prevent-fetch.js", "aliases": [], "body": "function preventFetch(url) { (window.zigzagStopped ||= []).push('fetch ' + url); }", "dependencies": []],
            ["name": "prevent-xhr.js", "aliases": [], "body": "function preventXhr(url) { (window.zigzagStopped ||= []).push('xhr ' + url); }", "dependencies": []],
        ]
        for n in 0..<50 { all.append(["name": "nothing-\(n).js", "aliases": [], "body": "function nothing() {}", "dependencies": []]) }
        return try! JSONSerialization.data(withJSONObject: ["scriptlets": all, "redirects": []])
    }()

    private static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    // MARK: A server that answers as the publishers do

    nonisolated final class Server: URLProtocol, @unchecked Sendable {
        /// `delay`: response latency.
        struct Answer { var status: Int; var body: Data; var headers: [String: String] = [:]; var delay: TimeInterval = 0 }
        private static let lock = NSLock()
        nonisolated(unsafe) private static var served: [String: Answer] = [:]
        nonisolated(unsafe) private static var log: [URLRequest] = []
        static var answers: [String: Answer] {
            get { lock.withLock { served } }
            set { lock.withLock { served = newValue } }
        }
        static var asked: [URLRequest] {
            get { lock.withLock { log } }
            set { lock.withLock { log = newValue } }
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.lock.withLock { Self.log.append(request) }
            let answer = Self.answers[request.url?.absoluteString ?? ""] ?? Answer(status: 404, body: Data())
            // A copy that's still current: the publisher's validator came back.
            let current = answer.headers["ETag"].map { $0 == request.value(forHTTPHeaderField: "If-None-Match") } ?? false
            let response = HTTPURLResponse(url: request.url!, statusCode: current ? 304 : answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)!
            let answering = { [self] in
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if !current { client?.urlProtocol(self, didLoad: answer.body) }
                client?.urlProtocolDidFinishLoading(self)
            }
            if answer.delay > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + answer.delay, execute: answering) } else { answering() }
        }
        override func stopLoading() {}
    }

    /// The scriptlet revisions the engines here take, as a release pins its own.
    nonisolated(unsafe) static var pinned: [String] = []

    private static func serveEverything(scriptlets: Data = scriptlets, filters: Data = filters) {
        let revision = sha256(scriptlets)
        pinned = [revision]
        Server.asked = []
        Server.answers = [
            AdFilterSources.zigzagFixes.urls[0].absoluteString: .init(status: 200, body: zigzagFixes, headers: ["ETag": "\"z1\""]),
            AdFilterSources.lists[0].urls[0].absoluteString: .init(status: 200, body: filters, headers: ["ETag": "\"f1\""]),
            AdFilterSources.lists[1].urls[0].absoluteString: .init(status: 200, body: quickFixes, headers: ["ETag": "\"q1\""]),
            AdFilterSources.lists[2].urls[0].absoluteString: .init(status: 200, body: unbreak, headers: ["Last-Modified": "Wed, 11 Nov 2026 12:00:00 GMT"]),
            AdFilterSources.scriptlets(revision: revision).absoluteString: .init(status: 200, body: scriptlets),
        ]
    }

    private static func newDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AdFiltersTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeEngine(in directory: URL = newDirectory(), fetchScriptlets: AdEngine.ScriptletFetcher? = nil,
                            watchNetwork: AdEngine.NetworkWatcher? = nil, retryDelays: [TimeInterval] = [5, 15, 60, 300, 900]) -> (AdEngine, URL) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Server.self]
        return (AdEngine(directory: directory, session: URLSession(configuration: configuration), pinnedRevisions: Self.pinned,
                         fetchScriptlets: fetchScriptlets, watchNetwork: watchNetwork, retryDelays: retryDelays), directory)
    }

    private func waitUntilReady(_ engine: AdEngine, generation: Int = 1) async throws {
        for _ in 0..<200 where engine.status.generation < generation { try await Task.sleep(for: .milliseconds(50)) }
        #expect(engine.status.ready)
        #expect(engine.status.generation >= generation)
    }

    /// The first generation can contain only lists. A later rebuild cannot inject into an already loaded document.
    private func waitUntilScriptletsAreReady(_ engine: AdEngine, count: Int? = nil) async throws {
        try await waitUntilReady(engine)
        func ready() -> Bool { count.map { engine.status.scriptlets == $0 } ?? (engine.status.scriptlets > 0) }
        try await until { ready() }
        try #require(ready())
    }

    /// Waits for the build with both the lists and the scriptlets: one with only one of them can come first, and
    /// the next build replaces it (a new generation clears what pages had).
    private func waitUntilEverythingIsIn(_ engine: AdEngine, for url: URL) async throws {
        try await waitUntilReady(engine)
        for _ in 0..<400 {
            let injection = await engine.injection(for: url)
            if !injection.page.isEmpty && !injection.isolated.isEmpty && !injection.styles.isEmpty { return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Checking what comes down

    @Test func listDownloadsSendThePageUserAgent() {
        let headers = AdEngine.makeConfiguration().httpAdditionalHeaders as? [String: String]
        #expect(headers?["User-Agent"] == WebKitSetup.userAgent)
        #expect(WebKitSetup.pageLikeRequest(URL(string: "https://example.com/")!).value(forHTTPHeaderField: "User-Agent") == WebKitSetup.userAgent)
        #expect(!WebKitSetup.userAgent.contains("Zigzag"))
    }

    @Test func aListIsTextThatStartsWithItsTitle() {
        #expect(AdFilterSources.isList(Self.filters))
        #expect(!AdFilterSources.isList(Data("<!doctype html><title>Rate limited</title>".utf8)))
        #expect(!AdFilterSources.isList(Data("! Title: cut short".utf8)))
        #expect(!AdFilterSources.isList(Data(repeating: 0xff, count: 4_000)))
    }

    @Test func aListStaysFreshAsLongAsItSaysWithinLimits() {
        #expect(AdFilterSources.lifetime(of: Self.list("x", "", expires: "12 hours")) == 12 * 3_600)
        #expect(AdFilterSources.lifetime(of: Self.list("x", "", expires: "5 days")) == 86_400)
        #expect(AdFilterSources.lifetime(of: Self.list("x", "", expires: "1 hours")) == 6 * 3_600)
        #expect(AdFilterSources.lifetime(of: Data("! Title: no expiry\n".utf8)) == 86_400)
    }

    @Test func scriptletsMustBeTheRevisionAskedFor() throws {
        let revision = Self.sha256(Self.scriptlets)
        #expect(AdFilterSources.isScriptlets(Self.scriptlets, revision: revision))
        var changed = Self.scriptlets
        changed.append(contentsOf: Data(" ".utf8))
        #expect(!AdFilterSources.isScriptlets(changed, revision: revision))
        let few = try JSONSerialization.data(withJSONObject: ["scriptlets": [["name": "a.js", "aliases": [], "body": "function a() {}", "dependencies": []]]])
        #expect(!AdFilterSources.isScriptlets(few, revision: Self.sha256(few)))
    }

    // MARK: Downloading and building

    @Test func theListsAreDownloadedBuiltAndMatchedBySite() async throws {
        Self.serveEverything()
        // The lists can be ready while the scriptlets are still downloading.
        Server.answers[AdFilterSources.scriptlets(revision: Self.pinned[0]).absoluteString]?.delay = 0.3
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine, count: 54)

        let youTube = await engine.injection(for: URL(string: "https://www.youtube.com/watch?v=x")!)
        #expect(youTube.page.count == 1)
        #expect(youTube.page.first?.contains("zigzagFlag") == true)
        #expect(youTube.isolated.count == 1)
        #expect(youTube.styles.contains(".ad-box"))
        // The unbreak list's exception wins over quick fixes' filter.
        #expect(await engine.injection(for: URL(string: "https://example.org/")!).isEmpty)
        #expect(await engine.injection(for: URL(string: "https://example.com/")!).isEmpty)

        // Built once: the next launch takes the saved engine, without building again.
        let again = AdEngine(directory: directory, session: URLSession(configuration: { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Server.self]; return c }()), pinnedRevisions: Self.pinned)
        again.start()
        try await waitUntilReady(again)
        #expect(again.status.builtIn == 0)
        #expect(await again.injection(for: URL(string: "https://www.youtube.com/")!).page.count == 1)
    }

    /// Scriptlets requested mid-download wait so lists and scriptlets build once, together.
    @Test func scriptletsComingMidDownloadWaitForTheLists() async throws {
        Self.serveEverything()
        let website = AdFilterSources.zigzagFixes.urls[0].absoluteString
        Server.answers[website]?.delay = 0.5
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilReady(engine)
        #expect(engine.status.generation == 1)
        #expect(engine.status.scriptlets == 54)
        #expect(await engine.injection(for: URL(string: "https://example.net/")!).page.first?.contains("ours") == true)
        #expect(await engine.injection(for: URL(string: "https://chat.deepseek.com/")!).isEmpty)
    }

    /// The next look sends each list's validator back and keeps what it has when nothing changed.
    @Test func anUnchangedListIsNotDownloadedAgain() async throws {
        Self.serveEverything()
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(await engine.update())
        Server.asked = []
        #expect(await engine.update(force: true) == false)
        let first = try #require(Server.asked.first { $0.url == AdFilterSources.lists[0].urls[0] })
        #expect(first.value(forHTTPHeaderField: "If-None-Match") == "\"f1\"")
        let unbreak = try #require(Server.asked.first { $0.url == AdFilterSources.lists[2].urls[0] })
        #expect(unbreak.value(forHTTPHeaderField: "If-Modified-Since") == "Wed, 11 Nov 2026 12:00:00 GMT")
        // The pinned scriptlets are here, and a revision never changes: they aren't asked for again.
        #expect(!Server.asked.contains { $0.url?.absoluteString.hasSuffix("list.txt") == true })
        // Not expired: nothing is asked at all.
        Server.asked = []
        #expect(await engine.update() == false)
        #expect(Server.asked.isEmpty)
    }

    /// A publisher answering with an error page, or scriptlets that aren't what they say, leaves the last good copy.
    @Test func aBadDownloadKeepsTheLastGoodCopy() async throws {
        Self.serveEverything()
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(await engine.update())
        let saved = try Data(contentsOf: directory.appendingPathComponent("ublock-filters.txt"))
        let first = AdFilterSources.lists[0].urls[0].absoluteString
        Server.answers[first] = .init(status: 200, body: Data("<html>Too many requests</html>".utf8))
        // The mirror after it has the list.
        Server.answers[AdFilterSources.lists[0].urls[1].absoluteString] = .init(status: 200, body: Self.filters)
        #expect(await engine.update(force: true) == false)
        #expect(try Data(contentsOf: directory.appendingPathComponent("ublock-filters.txt")) == saved)
        #expect(try Data(contentsOf: engine.scriptletsFile(revision: Self.pinned[0])) == Self.scriptlets)
        #expect(Server.asked.contains { $0.url == AdFilterSources.lists[0].urls[1] })
    }

    /// A list that breaks off into something that isn't text can't be read: the mirror after it is asked, and a copy
    /// like that already here is downloaded again.
    @Test func aListThatIsntTextThroughoutIsntTaken() async throws {
        let broken = Self.filters + Data([0xff, 0xfe, 0x0a])
        #expect(!AdFilterSources.isList(broken))
        Self.serveEverything()
        let list = AdFilterSources.lists[0]
        Server.answers[list.urls[0].absoluteString] = .init(status: 200, body: broken, headers: ["ETag": "\"b1\""])
        Server.answers[list.urls[1].absoluteString] = .init(status: 200, body: Self.filters, headers: ["ETag": "\"f1\""])
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("\(list.id).txt")
        #expect(await engine.update())
        #expect(try Data(contentsOf: file) == Self.filters)

        try broken.write(to: file)
        #expect(await engine.update())
        #expect(try Data(contentsOf: file) == Self.filters)
    }

    /// Quit after new lists came and before they were built: the next launch has the last ones until the new are built,
    /// unless its scriptlets are no longer this release's.
    @Test func theLastListsBuiltServeUntilTheNewOnesAre() async throws {
        Self.serveEverything()
        let youTube = URL(string: "https://www.youtube.com/")!
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilEverythingIsIn(engine, for: youTube)
        Server.answers[AdFilterSources.lists[0].urls[0].absoluteString] = .init(status: 200, body: Self.list("Test filters", "www.youtube.com##+js(set-flag, zigzagFlag, newer)"))
        #expect(await engine.update(force: true))

        let (again, _) = makeEngine(in: directory)
        again.start()
        // The last ones, then the new ones.
        try await waitUntilReady(again, generation: 2)
        #expect(again.status.generation == 2)
        #expect(await again.injection(for: youTube).page.first?.contains("newer") == true)

        Self.pinned = [Self.sha256(Self.olderScriptlets)]
        let network = FakeNetwork()
        let (other, _) = makeEngine(in: directory, watchNetwork: network.watch, retryDelays: [3_600])
        other.start()
        try await waitUntilReady(other)
        #expect(other.status.generation == 1)
        #expect(other.status.scriptlets == 0)
    }

    /// The scriptlets are the code that runs in pages: only a revision the release pinned is ever used, whatever the
    /// CDN serves, and without one the lists run with no scriptlets.
    @Test func onlyPinnedScriptletsRun() async throws {
        Self.serveEverything()
        let pin = Self.pinned[0]
        // The CDN, or someone in between, serves something else at the pinned address.
        var changed = Self.scriptlets
        changed.append(contentsOf: Data(" ".utf8))
        Server.answers[AdFilterSources.scriptlets(revision: pin).absoluteString] = .init(status: 200, body: changed)
        // A copy already on disk that isn't pinned (left from before pinning, or changed there) isn't used either.
        let directory = Self.newDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Scriptlets"), withIntermediateDirectories: true)
        try changed.write(to: directory.appendingPathComponent("scriptlets.json"))
        try changed.write(to: directory.appendingPathComponent("Scriptlets/\(pin).json"))
        let (engine, _) = makeEngine(in: directory)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("scriptlets.json").path))
        engine.start()
        try await waitUntilReady(engine)
        #expect(engine.status.scriptlets == 0)
        let youTube = await engine.injection(for: URL(string: "https://www.youtube.com/watch?v=x")!)
        #expect(youTube.page.isEmpty && youTube.isolated.isEmpty)
        // The lists still hide what they name.
        #expect(youTube.styles.contains(".ad-box"))
        // The pinned revision, once it comes, is taken.
        Server.answers[AdFilterSources.scriptlets(revision: pin).absoluteString] = .init(status: 200, body: Self.scriptlets)
        #expect(await engine.update(force: true))
        #expect(try Data(contentsOf: engine.scriptletsFile(revision: pin)) == Self.scriptlets)
    }

    // MARK: Pinned scriptlets right after an update

    /// The scriptlet CDN as the engine asks it: what each revision brings, nothing while "offline", and what was asked.
    nonisolated final class FakeScriptlets: @unchecked Sendable {
        private let lock = NSLock()
        private var served: [String: Data] = [:]
        private var log: [String] = []
        var asked: [String] { lock.withLock { log } }
        func serve(_ data: Data?, for revision: String) { lock.withLock { served[revision] = data } }
        func fetch(_ revision: String) async -> Data? { lock.withLock { log.append(revision); return served[revision] } }
    }

    /// The network watch, fired by hand. Watching while what it handed out is held.
    nonisolated final class FakeNetwork: @unchecked Sendable {
        final class Watch { let gone: () -> Void; init(gone: @escaping () -> Void) { self.gone = gone }; deinit { gone() } }
        private let lock = NSLock()
        private var callback: (@Sendable () -> Void)?
        var watching: Bool { lock.withLock { callback != nil } }
        func watch(_ cameBack: @escaping @Sendable () -> Void) -> AnyObject {
            lock.withLock { callback = cameBack }
            return Watch { [weak self] in self?.lock.withLock { self?.callback = nil } }
        }
        func comeBack() { lock.withLock { callback }?() }
    }

    /// Another revision than `scriptlets`, one more scriptlet in it.
    private static let olderScriptlets: Data = {
        var all = (try! JSONSerialization.jsonObject(with: scriptlets) as! [String: Any])["scriptlets"] as! [[String: Any]]
        all.append(["name": "older.js", "aliases": [], "body": "function older() {}", "dependencies": []])
        return try! JSONSerialization.data(withJSONObject: ["scriptlets": all, "redirects": []])
    }()

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// A Mac whose copy is from before the pin gets the pinned one at launch, on its own: not left with none until
    /// the lists' next update.
    @Test func aCopyThatIsntPinnedIsReplacedAtLaunch() async throws {
        Self.serveEverything()
        let pin = Self.pinned[0]
        let fake = FakeScriptlets()
        fake.serve(Self.scriptlets, for: pin)
        let directory = Self.newDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.olderScriptlets.write(to: directory.appendingPathComponent("scriptlets.json"))
        let (engine, _) = makeEngine(in: directory, fetchScriptlets: fake.fetch)
        #expect(engine.needsScriptlets)
        engine.start()
        try await until(2) { fake.asked == [pin] }
        #expect(fake.asked == [pin])
        try await until { engine.status.scriptlets == 54 }
        #expect(engine.status.scriptlets == 54)
        #expect(!engine.needsScriptlets)
        #expect(try Data(contentsOf: engine.scriptletsFile(revision: pin)) == Self.scriptlets)
    }

    /// Offline at launch: asked again after a while, longer each time, until they come; then no more.
    @Test func offlineTheScriptletsAreAskedForAgainUntilTheyCome() async throws {
        Self.serveEverything()
        let pin = Self.pinned[0]
        let fake = FakeScriptlets(), network = FakeNetwork()
        let (engine, directory) = makeEngine(fetchScriptlets: fake.fetch, watchNetwork: network.watch, retryDelays: [0.05, 0.1])
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await until { fake.asked.count >= 3 }
        #expect(fake.asked.count >= 3)
        #expect(network.watching)
        try await waitUntilReady(engine)
        #expect(engine.status.scriptlets == 0)
        // Online again.
        fake.serve(Self.scriptlets, for: pin)
        try await until { engine.status.scriptlets == 54 }
        #expect(engine.status.scriptlets == 54)
        let asked = fake.asked.count
        try await Task.sleep(for: .milliseconds(400))
        #expect(fake.asked.count == asked)
        #expect(!network.watching)
    }

    /// The network coming back asks at once, not after the wait.
    @Test func theNetworkComingBackAsksForTheScriptletsAtOnce() async throws {
        Self.serveEverything()
        let pin = Self.pinned[0]
        let fake = FakeScriptlets(), network = FakeNetwork()
        let (engine, directory) = makeEngine(fetchScriptlets: fake.fetch, watchNetwork: network.watch, retryDelays: [3_600])
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await until { fake.asked.count == 1 && network.watching }
        #expect(network.watching)
        fake.serve(Self.scriptlets, for: pin)
        network.comeBack()
        try await until { engine.status.scriptlets == 54 }
        #expect(engine.status.scriptlets == 54)
        #expect(fake.asked.count == 2)
        #expect(!network.watching)
    }

    /// A release that moves the pin keeps the one before in its list: the copy of it here runs until the new one
    /// comes, and stays on disk after.
    @Test func thePinBeforeRunsUntilTheNewOneComes() async throws {
        Self.serveEverything()
        let new = Self.pinned[0], old = Self.sha256(Self.olderScriptlets)
        Self.pinned = [new, old]
        let fake = FakeScriptlets()
        let directory = Self.newDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Scriptlets"), withIntermediateDirectories: true)
        try Self.olderScriptlets.write(to: directory.appendingPathComponent("Scriptlets/\(old).json"))
        let (engine, _) = makeEngine(in: directory, fetchScriptlets: fake.fetch, retryDelays: [0.05])
        engine.start()
        try await until { engine.status.scriptlets == 55 }
        #expect(engine.status.scriptlets == 55)
        #expect(fake.asked.first == new)
        // Never the old one: it's here.
        #expect(!fake.asked.contains(old))
        fake.serve(Self.scriptlets, for: new)
        try await until { engine.status.scriptlets == 54 }
        #expect(engine.status.scriptlets == 54)
        #expect(FileManager.default.fileExists(atPath: engine.scriptletsFile(revision: old).path))
    }

    // MARK: Lists that don't come

    private static func timesAsked(_ list: AdFilterSources.List) -> Int { Server.asked.count { $0.url == list.urls[0] } }

    /// No network at the first launch: the lists are asked for again, longer after each time, and at once when it's back.
    @Test func listsThatDidntComeAreAskedForAgain() async throws {
        Self.serveEverything()
        let served = Server.answers
        for list in AdFilterSources.lists { Server.answers[list.urls[0].absoluteString] = nil }
        let fake = FakeScriptlets(), network = FakeNetwork()
        fake.serve(Self.scriptlets, for: Self.pinned[0])
        let (engine, directory) = makeEngine(fetchScriptlets: fake.fetch, watchNetwork: network.watch, retryDelays: [0.05, 3_600])
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        let first = AdFilterSources.lists[0]
        try await until { Self.timesAsked(first) == 2 }
        // The next wait is the long one, though the scriptlets are here.
        try await Task.sleep(for: .milliseconds(400))
        #expect(Self.timesAsked(first) == 2)
        #expect(network.watching)

        Server.answers = served
        network.comeBack()
        try await waitUntilEverythingIsIn(engine, for: URL(string: "https://www.youtube.com/")!)
        #expect(await engine.injection(for: URL(string: "https://www.youtube.com/")!).page.count == 1)
        #expect(Self.timesAsked(first) == 3)
        try await until { !network.watching }
        #expect(!network.watching)
    }

    /// With one of the lists out of reach, the others run: uBlock Origin's only with its own exceptions, Zigzag's always.
    @Test(arguments: [(missing: 1, youTube: 1), (missing: 2, youTube: 0)])
    func aMissingListLeavesTheOthersRunning(missing: Int, youTube: Int) async throws {
        Self.serveEverything()
        Server.answers[AdFilterSources.lists[missing].urls[0].absoluteString] = nil
        let network = FakeNetwork()
        let (engine, directory) = makeEngine(watchNetwork: network.watch, retryDelays: [3_600])
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine, count: 54)
        #expect(await engine.injection(for: URL(string: "https://example.net/")!).page.first?.contains("ours") == true)
        #expect(await engine.injection(for: URL(string: "https://www.youtube.com/")!).page.count == youTube)
        #expect(await engine.injection(for: URL(string: "https://example.org/")!).isEmpty)

        // The next launch has them ready-built.
        let (again, _) = makeEngine(in: directory, watchNetwork: network.watch, retryDelays: [3_600])
        again.start()
        try await waitUntilReady(again)
        #expect(again.status.builtIn == 0)
    }

    /// A list names a scriptlet and hands it strings, nothing more: an argument that tries to close the scriptlet's
    /// string and go on with code of its own stays a string.
    @Test func aFiltersArgumentsStayStrings() async throws {
        let sneaky = Self.list("Test sneaky", #"""
            www.youtube.com##+js(set-flag, zigzagFlag, a`);window.zigzagRan=1;(`)
            example.org##+js(set-flag, zigzagFlag, $'$`$&)
            example.net##+js(set-flag, zigzagFlag, ${window.zigzagRan=2})
            """#)
        Self.serveEverything(filters: sneaky)
        // Let the lists arrive first. The engine can report ready before it has any scriptlets.
        Server.answers[AdFilterSources.scriptlets(revision: Self.pinned[0]).absoluteString]?.delay = 0.3
        Server.answers[AdFilterSources.lists[1].urls[0].absoluteString] = .init(status: 200, body: Self.list("Test quick fixes", ""))
        Server.answers[AdFilterSources.lists[2].urls[0].absoluteString] = .init(status: 200, body: Self.list("Test unbreak", ""))
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine, count: 54)
        let expected = ["https://www.youtube.com/": "a`);window.zigzagRan=1;(`", "https://example.org/": "$'$`$&", "https://example.net/": "${window.zigzagRan=2}"]
        for (address, value) in expected {
            let script = try #require(await engine.injection(for: URL(string: address)!).page.first, "\(address)")
            let context = try #require(JSContext())
            context.evaluateScript("var window = globalThis;")
            context.evaluateScript(script)
            #expect(context.exception == nil, "\(address)")
            #expect(context.evaluateScript("window.zigzagRan === undefined").toBool(), "\(address)")
            #expect(context.evaluateScript("window.zigzagFlag").toString() == value, "\(address)")
        }
    }

    /// A scriptlet that asks for trust runs from uBlock Origin's own lists only: from Zigzag's list, under its name or
    /// an alias, it's left out, as it is by any list that isn't uBlock Origin's.
    @Test func trustedScriptletsRunFromUBlockOriginsListsOnly() async throws {
        var all = try #require(try JSONSerialization.jsonObject(with: Self.scriptlets) as? [String: Any])
        var scriptlets = try #require(all["scriptlets"] as? [[String: Any]])
        scriptlets.append(["name": "trusted-set-flag.js", "aliases": ["tsf.js"], "requiresTrust": true,
                           "body": "function trustedSetFlag(name, value) { window[name] = value; }", "dependencies": []])
        scriptlets.append(["name": "quiet-trust.js", "aliases": [], "requiresTrust": true,
                           "body": "function quietTrust() { window.zigzagQuiet = 1; }", "dependencies": []])
        all["scriptlets"] = scriptlets
        let resources = try JSONSerialization.data(withJSONObject: all)
        Self.serveEverything(scriptlets: resources, filters: Self.list("Test filters", "www.youtube.com##+js(trusted-set-flag, zigzagFlag, ublock)"))
        Server.answers[AdFilterSources.zigzagFixes.urls[0].absoluteString] = .init(status: 200, body: Self.list("Test Zigzag fixes", """
            example.net##+js(trusted-set-flag, zigzagFlag, ours)
            example.net##+js(tsf, zigzagFlag, alias)
            example.net##+js(quiet-trust)
            example.com##+js(trusted-set-flag, zigzagFlag, ours)
            example.com##+js(set-flag, zigzagFlag, plain)
            """))
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine, count: scriptlets.count)

        let youTube = await engine.injection(for: URL(string: "https://www.youtube.com/")!)
        #expect(youTube.page.count == 1)
        #expect(youTube.page.first?.contains("ublock") == true)
        #expect(await engine.injection(for: URL(string: "https://example.net/")!).isEmpty)
        let plain = await engine.injection(for: URL(string: "https://example.com/")!)
        #expect(plain.page.count == 1)
        #expect(plain.page.first?.contains("plain") == true)
        #expect(plain.page.first?.contains("trustedSetFlag") == false)
    }

    /// A scriptlet named twice, by one list or by two, is handed to the page once (#687).
    @Test func aScriptletNamedTwiceRunsOnce() async throws {
        Self.serveEverything(filters: Self.list("Test filters", """
            www.youtube.com##+js(set-flag, zigzagFlag, yes)
            youtube.com##+js(set-flag, zigzagFlag, yes)
            www.youtube.com##+js(mark-apart)
            www.youtube.com##+js(mark-apart)
            www.youtube.com##+js(set-flag, zigzagOther, yes)
            """))
        Server.answers[AdFilterSources.lists[1].urls[0].absoluteString] = .init(status: 200, body: Self.list("Test quick fixes", "www.youtube.com##+js(set-flag, zigzagFlag, yes)"))
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine, count: 54)
        let youTube = await engine.injection(for: URL(string: "https://www.youtube.com/")!)
        #expect(youTube.page.count == 2)
        #expect(youTube.page.filter { $0.contains("zigzagFlag") }.count == 1)
        #expect(youTube.page.filter { $0.contains("zigzagOther") }.count == 1)
        #expect(youTube.isolated.count == 1)
    }

    /// A hiding rule hides: a selector that would close its rule and write CSS of its own never reaches the style sheet.
    @Test func aSelectorThatWritesCSSIsLeftOut() async throws {
        Self.serveEverything(filters: Self.list("Test filters", """
            www.youtube.com##x{}*{background:red}y
            www.youtube.com##@import url(https://evil.example/a.css)
            www.youtube.com##a;b
            www.youtube.com##.ad-box
            """))
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilReady(engine)
        let styles = await engine.injection(for: URL(string: "https://www.youtube.com/")!).styles
        #expect(styles.contains(".ad-box"))
        #expect(!styles.contains("background"))
        #expect(!styles.contains("@import"))
        #expect(!styles.contains("a;b"))
        #expect(styles.filter { $0 == "{" }.count == 1)
    }

    // MARK: Pages

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private func load(_ webView: WKWebView, at address: String) async {
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<html><body><div class='ad-box'>Ad</div></body></html>", baseURL: URL(string: address))
        }
        withExtendedLifetime(loading) {}
    }

    @Test func aPageGetsItsOwnSitesFiltersOnly() async throws {
        Self.serveEverything()
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        let youTube = URL(string: "https://www.youtube.com/watch?v=x")!
        try await waitUntilEverythingIsIn(engine, for: youTube)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = configuration.userContentController
        let other = WKUserScript(source: "window.other = 1", injectionTime: .atDocumentStart, forMainFrameOnly: false)
        controller.addUserScript(other)
        await PageFilters.prepare(controller, for: youTube, mainFrame: true, wanted: true, engine: engine)
        await PageFilters.prepare(controller, for: youTube, mainFrame: true, wanted: true, engine: engine)
        #expect(controller.userScripts.filter(PageFilters.isOurs).count == 3)
        #expect(PageFilters.hosts(in: controller) == ["www.youtube.com"])

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        await load(webView, at: "https://www.youtube.com/watch?v=x")
        #expect(try await webView.callAsyncJavaScript("return window.zigzagFlag", contentWorld: .page) as? String == "yes")
        // The scriptlet that keeps apart ran apart: the page sees what it did to the page, not its variables.
        #expect(try await webView.callAsyncJavaScript("return document.documentElement.dataset.apart", contentWorld: .page) as? String == "yes")
        #expect(try await webView.callAsyncJavaScript("return window.zigzagApart === undefined", contentWorld: .page) as? Bool == true)
        #expect(try await webView.callAsyncJavaScript("return getComputedStyle(document.querySelector('.ad-box')).display", contentWorld: .page) as? String == "none")

        // Another site in the same web view runs none of them.
        await load(webView, at: "https://example.com/")
        #expect(try await webView.callAsyncJavaScript("return window.zigzagFlag === undefined && document.documentElement.dataset.apart === undefined",
                                                      contentWorld: .page) as? Bool == true)
        #expect(try await webView.callAsyncJavaScript("return getComputedStyle(document.querySelector('.ad-box')).display", contentWorld: .page) as? String == "block")

        // A frame from another host joins the page's; another page takes the place of the page before it.
        let nocookie = URL(string: "https://www.youtube-nocookie.com/embed/x")!
        await PageFilters.prepare(controller, for: nocookie, mainFrame: false, wanted: true, engine: engine)
        #expect(PageFilters.hosts(in: controller) == ["www.youtube.com", "www.youtube-nocookie.com"])
        await PageFilters.prepare(controller, for: URL(string: "https://example.com/")!, mainFrame: true, wanted: true, engine: engine)
        #expect(PageFilters.hosts(in: controller) == ["example.com"])
        #expect(controller.userScripts.filter(PageFilters.isOurs).isEmpty)
        await PageFilters.prepare(controller, for: youTube, mainFrame: true, wanted: true, engine: engine)
        #expect(controller.userScripts.filter(PageFilters.isOurs).count == 3)

        // A frame an ad blocker extension takes care of leaves the page its own.
        await PageFilters.prepare(controller, for: nocookie, mainFrame: false, wanted: false, engine: engine)
        #expect(PageFilters.hosts(in: controller) == ["www.youtube.com"])

        // Not wanted (blocking off, the site allowed): only Zigzag's filters go.
        await PageFilters.prepare(controller, for: youTube, mainFrame: true, wanted: false, engine: engine)
        #expect(controller.userScripts.count == 1)
        #expect(controller.userScripts.first === other)
        #expect(PageFilters.hosts(in: controller).isEmpty)
    }

    @Test func clearingFiltersDiscardsUnfinishedMatches() async {
        let controller = WKUserContentController()
        let first = URL(string: "https://first.example/")!
        let next = URL(string: "https://next.example/")!
        await PageFilters.prepare(controller, for: first, mainFrame: true, wanted: true, generation: 1) {
            PageFilters.clear(controller)
            return AdInjection(page: ["window.stale = true"])
        }
        #expect(PageFilters.hosts(in: controller).isEmpty)
        #expect(controller.userScripts.isEmpty)

        await PageFilters.prepare(controller, for: first, mainFrame: false, wanted: true, generation: 1) {
            await PageFilters.prepare(controller, for: next, mainFrame: true, wanted: true, generation: 1) {
                AdInjection(page: ["window.current = true"])
            }
            return AdInjection(page: ["window.stale = true"])
        }
        #expect(PageFilters.hosts(in: controller) == ["next.example"])
        #expect(controller.userScripts.count == 1)
        #expect(controller.userScripts.first?.source.contains("window.current") == true)
    }

    /// A scriptlet's helpers stay its own: a page that looks for uBlock Origin's names on its window finds none.
    @Test func aScriptletsHelpersAreNotOnThePagesWindow() async throws {
        var all = try #require(try JSONSerialization.jsonObject(with: Self.scriptlets) as? [String: Any])
        var scriptlets = try #require(all["scriptlets"] as? [[String: Any]])
        scriptlets.append(["name": "safe-self.fn", "aliases": [], "body": "function safeSelf() { return { helps: 'yes' }; }", "dependencies": []])
        scriptlets.append(["name": "helped.js", "aliases": [], "body": "function helped(name) { window[name] = scriptletGlobals.safeSelf.helps; }",
                           "dependencies": ["safe-self.fn"]])
        all["scriptlets"] = scriptlets
        Self.serveEverything(scriptlets: try JSONSerialization.data(withJSONObject: all),
                             filters: Self.list("Test filters", "www.youtube.com##+js(helped, zigzagFlag)"))
        Server.answers[AdFilterSources.scriptlets(revision: Self.pinned[0]).absoluteString]?.delay = 0.3
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine, count: scriptlets.count)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let youTube = "https://www.youtube.com/"
        await PageFilters.prepare(configuration.userContentController, for: URL(string: youTube)!, mainFrame: true, wanted: true, engine: engine)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        await load(webView, at: youTube)
        #expect(try await webView.callAsyncJavaScript("return window.zigzagFlag", contentWorld: .page) as? String == "yes")
        #expect(try await webView.callAsyncJavaScript("return ['scriptletGlobals', 'safeSelf', 'helped'].filter((name) => name in window).join()",
                                                      contentWorld: .page) as? String == "")
    }

    /// A private window's web view, which no profile's store matches, keeps Zigzag's filters: it runs no extensions.
    @Test func aPrivatePageKeepsZigzagsFilters() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        #expect(ContentBlocker.extensionBlocker(for: webView) == nil)
    }

    // MARK: Zigzag's own fixes

    @Test func zigzagsOwnListIsInTheAppAndReadsAsAList() throws {
        let data = try #require(AdFilterSources.zigzagFixes.bundledData)
        #expect(AdFilterSources.isList(data, minimumSize: AdFilterSources.zigzagFixes.minimumSize))
        #expect(AdFilterSources.lifetime(of: data) == 12 * 3_600)
        let text = String(decoding: data, as: UTF8.self)
        // DeepSeek's telemetry, which EasyPrivacy blocks (#208).
        #expect(text.contains("\nchat.deepseek.com##+js(prevent-fetch, /api/v0/telemetry)\n"))
        #expect(text.contains("\nchat.deepseek.com##+js(prevent-xhr, /api/v0/telemetry)\n"))
        // Every filter is for a site it names: nothing in it reaches every site.
        for line in text.split(separator: "\n") where !line.hasPrefix("!") {
            #expect(!line.hasPrefix("#") && line.contains("#"), "\(line)")
        }
        // A cut-off copy, or an error page, isn't taken for it.
        #expect(!AdFilterSources.isList(Data("! Title: Zigzag fixes\n".utf8), minimumSize: AdFilterSources.zigzagFixes.minimumSize))
        #expect(!AdFilterSources.isList(Data(("<html>" + String(repeating: "Not found. ", count: 40)).utf8), minimumSize: AdFilterSources.zigzagFixes.minimumSize))
    }

    /// Offline, or before the website answers, the copy in the app is the one in use, for its own sites only; the
    /// website's copy takes its place once it comes.
    @Test func theCopyInTheAppIsUsedUntilTheWebsitesComes() async throws {
        Self.serveEverything()
        let website = AdFilterSources.zigzagFixes.urls[0].absoluteString
        Server.answers[website] = nil
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilReady(engine)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("zigzag-fixes.txt").path))

        let deepSeek = URL(string: "https://chat.deepseek.com/a/chat/s/x")!
        // The copy in the app can come in just after the lists, under load.
        var fixes = await engine.injection(for: deepSeek)
        for _ in 0..<100 where fixes.page.count != 2 {
            try await Task.sleep(for: .milliseconds(50))
            fixes = await engine.injection(for: deepSeek)
        }
        #expect(fixes.page.count == 2)
        #expect(fixes.page.contains { $0.contains("preventFetch") && $0.contains("/api/v0/telemetry") })
        #expect(fixes.page.contains { $0.contains("preventXhr") && $0.contains("/api/v0/telemetry") })
        #expect(fixes.isolated.isEmpty && fixes.styles.isEmpty)
        #expect(await engine.injection(for: URL(string: "https://deepseek.com/")!).isEmpty)
        #expect(await engine.injection(for: URL(string: "https://example.com/")!).isEmpty)

        // The website answers: its copy is downloaded, and the engine built from it next has it in place of the app's.
        Server.answers[website] = .init(status: 200, body: Self.zigzagFixes)
        #expect(await engine.update())
        #expect(try Data(contentsOf: directory.appendingPathComponent("zigzag-fixes.txt")) == Self.zigzagFixes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Server.self]
        let again = AdEngine(directory: directory, session: URLSession(configuration: configuration), pinnedRevisions: Self.pinned)
        again.start()
        // The engine built before the update comes first.
        try await waitUntilReady(again, generation: 2)
        #expect(await again.injection(for: deepSeek).isEmpty)
        #expect(await again.injection(for: URL(string: "https://example.net/")!).page.first?.contains("ours") == true)
    }

    /// uBlock Origin's own scriptlets (GPL-3.0) are kept out of the repository, so the test that runs Zigzag's list
    /// with them runs only where a copy is in Fixtures: `ublock-scriptlets.json`, as the app keeps it in
    /// Ad Filters/Scriptlets/<revision>.json.
    nonisolated static var realScriptlets: URL? {
        if let bundled = Bundle(for: AdFiltersFixtureMarker.self).url(forResource: "ublock-scriptlets", withExtension: "json") {
            return bundled
        }
        let local = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/ublock-scriptlets.json")
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }

    /// The content blocker's rule for DeepSeek's telemetry, as EasyPrivacy has it, and one for a call that isn't it.
    private static let telemetryRules = """
    [{"trigger": {"url-filter": "\\\\/api\\\\/v0\\\\/telemetry"}, "action": {"type": "block"}},
     {"trigger": {"url-filter": "\\\\/api\\\\/v0\\\\/blocked-call"}, "action": {"type": "block"}}]
    """

    /// DeepSeek's own flush, as its telemetry sends it: a keepalive POST to the blocked address, read as a network
    /// failure when nothing comes back. Then the same by XMLHttpRequest.
    private static let telemetry = """
    const sent = await fetch('/api/v0/telemetry', { method: 'POST', body: new Uint8Array([1, 2, 3]), keepalive: true,
                                                     headers: { 'Content-Type': 'application/octet-stream' } })
      .then((response) => response.status, () => 'failed');
    const posted = await new Promise((done) => {
      const xhr = new XMLHttpRequest();
      xhr.open('POST', '/api/v0/telemetry');
      xhr.onload = () => done(xhr.readyState + ' ' + xhr.status);
      xhr.onerror = () => done('failed');
      xhr.send('x');
    });
    return sent + ' ' + posted;
    """

    /// DeepSeek told you to check your browser extensions when its blocked telemetry kept failing (#208). With the
    /// list's scriptlets, its fetch and XMLHttpRequest get an empty answer before the content blocker sees a request.
    @Test(.enabled(if: realScriptlets != nil)) func deepSeeksBlockedTelemetryGetsAnAnswer() async throws {
        Self.serveEverything(scriptlets: try Data(contentsOf: try #require(Self.realScriptlets)))
        Server.answers[AdFilterSources.zigzagFixes.urls[0].absoluteString] = nil
        let (engine, directory) = makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        engine.start()
        try await waitUntilScriptletsAreReady(engine)

        func page(at address: String, filters: Bool = true) async throws -> WKWebView {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let rules = try #require(try await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "zigzag-test-fixes-\(UUID().uuidString)", encodedContentRuleList: Self.telemetryRules))
            configuration.userContentController.add(rules)
            await PageFilters.prepare(configuration.userContentController, for: URL(string: address)!, mainFrame: true, wanted: filters, engine: engine)
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
            await load(webView, at: address)
            return webView
        }
        func run(_ body: String, in webView: WKWebView) async throws -> String? {
            try await webView.callAsyncJavaScript(body, contentWorld: .page).map { String(describing: $0) }
        }

        let deepSeek = try await page(at: "https://chat.deepseek.com/")
        #expect(try await run(Self.telemetry, in: deepSeek) == "200 4 200")
        // On DeepSeek, a blocked address that isn't its telemetry stays blocked.
        let call = "return await fetch('/api/v0/blocked-call').then((response) => String(response.status), () => 'failed')"
        #expect(try await run(call, in: deepSeek) == "failed")
        // Without the site filters (blocking off for the scriptlets, an ad blocker extension) it fails as before.
        #expect(try await run(Self.telemetry, in: try await page(at: "https://chat.deepseek.com/", filters: false)) == "failed failed")
        // Another site's own telemetry stays blocked, and its fetch stays the browser's.
        let other = try await page(at: "https://example.com/")
        #expect(try await run(Self.telemetry, in: other) == "failed failed")
        #expect(try await run("return String(fetch.toString().includes('[native code]'))", in: other) == "true")
    }

    // MARK: Stepping aside for an ad blocker extension

    @Test func knownAdBlockersAreFoundByTheirStoreIDs() {
        #expect(AdBlockers.active(among: ["ddkjiahejlhfcafbddmgiahcphecmpfh"]) == "uBlock Origin Lite")
        #expect(AdBlockers.active(among: ["cjpalhdlnbpafiamejdnhcphjbkeiagm"]) == "uBlock Origin")
        #expect(AdBlockers.active(among: ["bgnkhhnnamicmpeenaelnjfhikgbkllg"]) == "AdGuard")
        #expect(AdBlockers.active(among: ["gighmmpiobklfepjocnamgkkbiglidom"]) == "AdBlock")
        #expect(AdBlockers.active(among: ["cfhdojbkjhnklbpkdaibdccddilifddb"]) == "Adblock Plus")
        #expect(AdBlockers.active(among: ["mlomiejdfkolichcflejclcbmpeaniij"]) == "Ghostery")
        // Not an ad blocker (1Password), or none at all: Zigzag's filters run.
        #expect(AdBlockers.active(among: ["aeblfdkhhhdcdjpifhhbdiojplfjncoa"]) == nil)
        #expect(AdBlockers.active(among: []) == nil)
        // Several: the same one every time.
        #expect(AdBlockers.active(among: ["mlomiejdfkolichcflejclcbmpeaniij", "ddkjiahejlhfcafbddmgiahcphecmpfh"]) == "Ghostery")
        #expect(AdBlockers.active(among: ["ddkjiahejlhfcafbddmgiahcphecmpfh", "mlomiejdfkolichcflejclcbmpeaniij"]) == "Ghostery")
    }

    /// The extension takes over only where it runs: on a site it's kept from, Zigzag's filters do.
    @Test func zigzagsFiltersRunWhereTheAdBlockerCant() throws {
        let folder = try FileManager.default.scratchFolder("zigzag-ad-blocker")
        try Data(#"{"manifest_version": 3, "name": "Blocker", "version": "1.0"}"#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let profile = Profile(id: UUID())
        ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
        ExtensionStore.forgetWhatWasRead()
        defer {
            UserDefaults.standard.removeObject(forKey: ProfileKey.extensionsOffSites.name(in: profile.id))
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }
        let id = "ddkjiahejlhfcafbddmgiahcphecmpfh"
        ExtensionStore.save(ExtensionStore.Package(version: "1.0", unpackedPath: folder.path), for: id)
        func isActive(_ state: ExtensionInstalls.State, on address: String?) -> Bool {
            profile.installs.save(state, for: id)
            return AdBlockers.active(in: profile, on: address.flatMap(URL.init(string:))) != nil
        }
        let youTube = "https://www.youtube.com/embed/x", scores = "https://www.hltv.org/matches", other = "https://example.com/"
        let everywhere = ExtensionInstalls.State(grantedMatchPatterns: ["<all_urls>"])
        #expect(AdBlockers.active(in: profile) == nil)
        #expect(isActive(everywhere, on: youTube))
        profile.installs.update(id) { $0.enabled = false }
        #expect(AdBlockers.active(in: profile) == nil)
        profile.installs.update(id) { $0.enabled = true }
        #expect(AdBlockers.active(in: profile) == "uBlock Origin Lite")
        profile.installs.remove(id)
        #expect(AdBlockers.active(in: profile) == nil)
        for address in [nil, youTube, scores, other] { #expect(isActive(everywhere, on: address), "\(address ?? "")") }

        // It's excluded from the site, or was turned off on it.
        for state in [ExtensionInstalls.State(grantedMatchPatterns: ["<all_urls>"], excludedSites: ["hltv.org"]),
                      ExtensionInstalls.State(grantedMatchPatterns: ["<all_urls>"], offSites: ["hltv.org"])] {
            #expect(!isActive(state, on: scores))
            for address in [nil, youTube, other] { #expect(isActive(state, on: address), "\(address ?? "")") }
        }
        // On Specific Sites, with a site allowed when it asked.
        let listed = ExtensionInstalls.State(grantedMatchPatterns: ["<all_urls>"], requestedMatchPatterns: ["https://example.com/*"],
                                             siteAccess: .sites, accessSites: ["youtube.com"])
        #expect(!isActive(listed, on: scores))
        for address in [nil, youTube, other] { #expect(isActive(listed, on: address), "\(address ?? "")") }
        // Extensions off for the site.
        ExtensionStore.setExtensionsOffSites(["hltv.org"], in: profile)
        #expect(!isActive(everywhere, on: scores))
        for address in [nil, youTube, other] { #expect(isActive(everywhere, on: address), "\(address ?? "")") }
    }

    /// Only an ad blocker that may run on YouTube takes over: one kept off YouTube leaves it to Zigzag.
    @Test func anAdBlockerStepsInOnlyWhereItRunsOnYouTube() {
        #expect(AdBlockers.reachesYouTube(access: .all, approved: nil, sites: [], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["*://*/*"], sites: [], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["https://*.youtube.com/*"], sites: [], offSites: []))
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: [], sites: [], offSites: []))
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: ["https://github.com/*", "http://*/*"], sites: [], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .sites, approved: ["<all_urls>"], sites: ["youtube.com"], offSites: []))
        #expect(!AdBlockers.reachesYouTube(access: .sites, approved: ["<all_urls>"], sites: ["github.com"], offSites: []))
        #expect(!AdBlockers.reachesYouTube(access: .click, approved: ["<all_urls>"], sites: [], offSites: []))
        #expect(!AdBlockers.reachesYouTube(access: .click, approved: ["<all_urls>"], sites: ["youtube.com"], offSites: []))
        // Extensions off on YouTube.
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], offSites: ["youtube.com"]))
        // The person excluded it from YouTube: off there too, under the two choices that have an exclusion list.
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], excluded: ["youtube.com"], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], excluded: ["github.com"], offSites: []))
        #expect(!AdBlockers.reachesYouTube(access: .click, approved: ["<all_urls>"], sites: [], excluded: ["youtube.com"], offSites: []))
        // On Specific Sites has no exclusion list: its own sites say where it runs.
        #expect(AdBlockers.reachesYouTube(access: .sites, approved: ["<all_urls>"], sites: ["youtube.com"], excluded: ["youtube.com"], offSites: []))
    }
}

/// Finds the test bundle, for the fixtures only some Macs have.
private final class AdFiltersFixtureMarker {}
