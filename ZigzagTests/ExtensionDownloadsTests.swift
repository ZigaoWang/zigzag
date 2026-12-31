import Foundation
import Testing
import WebKit
import os
@testable import Zigzag

/// An extension saving a file it made, as SingleFile does (#623): a blob: from its offscreen page or a data: address,
/// handed to `chrome.downloads.download` in its background with a name inside a folder. The file lands whole under that
/// name, and the extension hears it's complete.
@MainActor
@Suite(.serialized)
struct ExtensionDownloadsTests {
    /// A store and a Downloads folder of the test's own, in a profile no list knows.
    private final class Workspace {
        let folder: URL
        let downloads: URL
        let profile = Profile(id: UUID())
        /// What the shared download list and settings held before, put back after.
        private let listed = DownloadManager.shared.items
        private let folderBefore = DownloadManager.folder
        private let askedBefore = DownloadManager.asksWhereToSave

        init() async throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-ext-downloads-\(UUID().uuidString)")
            downloads = folder.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("Extensions"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
            ExtensionStore.forgetWhatWasRead()
            DownloadManager.folder = downloads
            DownloadManager.asksWhereToSave = false
            // No window to ask in, whatever other tests have open.
            BridgeDownloads.debugAskingWindow = { nil }
            while !profile.extensions.finishedLoading { await Task.yield() }
        }

        func cleanUp() {
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            BridgeDownloads.debugAskingWindow = nil
            DownloadManager.folder = folderBefore
            DownloadManager.asksWhereToSave = askedBefore
            for item in DownloadManager.shared.items where !listed.contains(where: { $0 === item }) { DownloadManager.shared.remove(item) }
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }

        /// The saver installed and running, with its offscreen page open.
        func start() async throws -> WKWebView {
            let manifest: [String: Any] = ["manifest_version": 3, "name": "Saver", "version": "1.0",
                                           "browser_specific_settings": ["gecko": ["id": "saver@example.com"]],
                                           "permissions": ["downloads", "offscreen"],
                                           "background": ["service_worker": "bg.js"]]
            let html = Data("<!doctype html><meta charset=utf-8><title>page</title>".utf8)
            let offscreen = Data(#"<!doctype html><script src="save.js"></script>"#.utf8)
            let files = ["bg.js": Data(ExtensionDownloadsTests.background.utf8), "page.html": html,
                         "offscreen.html": offscreen, "save.js": Data(ExtensionDownloadsTests.save.utf8)]
            guard case .success(let prepared) = await ExtensionStore.prepareInstallXPI(data: try XPIArchive.xpi(manifest, files: files)) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard case .success = await ExtensionStore.finishInstall(prepared, in: profile) else { throw CocoaError(.fileWriteUnknown) }
            profile.extensions.unload(prepared.id)
            let context = try #require(await profile.extensions.load(prepared.id))
            let page = WKWebView(frame: .zero, configuration: try #require(context.webViewConfiguration))
            page.load(URLRequest(url: context.baseURL.appendingPathComponent("page.html")))
            for _ in 0..<100 where page.isLoading || page.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            _ = try await page.callAsyncJavaScript("await chrome.offscreen.createDocument({ url: 'offscreen.html', reasons: ['BLOBS'], justification: 'saving' })",
                                                   contentWorld: .page)
            // WebKit can own the offscreen document. Reach it the same way an extension does.
            let open = try await page.callAsyncJavaScript("return await chrome.offscreen.hasDocument()", contentWorld: .page)
            try #require(open as? Bool == true)
            return page
        }
    }

    /// The background's save, as SingleFile's download-util.js: listen, download, wait for complete, then search.
    private static let background = """
    chrome.runtime.onMessage.addListener((message, sender, reply) => {
      if (!message || !message.save) return;
      let id;
      const ended = new Promise(resolve => chrome.downloads.onChanged.addListener(function changed(delta) {
        if (delta.id === id && delta.state && delta.state.current !== 'in_progress') {
          chrome.downloads.onChanged.removeListener(changed);
          resolve(delta.state.current);
        }
      }));
      (async () => {
        try { id = await chrome.downloads.download(message.save); } catch (error) { return { error: error.message }; }
        const state = await Promise.race([ended, new Promise(done => setTimeout(() => done('no answer'), 15000))]);
        const [item] = await chrome.downloads.search({ id });
        return { state, item };
      })().then(reply);
      return true;
    });
    """

    /// Bytes `size` long, each its index mod 251, as a blob: of the offscreen page or a data: address.
    private static let save = """
    chrome.runtime.onMessage.addListener((message, sender, reply) => {
      if (!message?.makeFile) return;
      const {kind, size, names, saveAs, conflictAction} = message.makeFile;
      (async () => {
        const bytes = new Uint8Array(size);
        for (let i = 0; i < size; i++) bytes[i] = i % 251;
        let url;
        if (kind === 'data') {
          let text = '';
          for (let i = 0; i < size; i += 0x8000) text += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
          url = 'data:text/html;base64,' + btoa(text);
        } else {
          url = URL.createObjectURL(new Blob([bytes], { type: 'text/html' }));
        }
        if (kind === 'missing') url += '-missing';
        const answers = await Promise.all(names.map(filename =>
          chrome.runtime.sendMessage({ save: { url, filename, saveAs, conflictAction } })));
        return JSON.stringify(answers);
      })().then(reply);
      return true;
    });
    """

    private struct Answer: Decodable {
        struct Item: Decodable { let state: String; let filename: String; let fileSize: Int; let bytesReceived: Int; let exists: Bool }
        let state: String?
        let item: Item?
        let error: String?
    }

    private static func expected(_ size: Int) -> Data { Data((0..<size).map { UInt8($0 % 251) }) }

    private func save(_ kind: String, size: Int, names: [String], saveAs: Bool = false, conflictAction: String = "uniquify",
                      from page: WKWebView) async throws -> [Answer] {
        let arguments: [String: Any] = ["kind": kind, "size": size, "names": names, "saveAs": saveAs, "conflictAction": conflictAction]
        // An answer that never comes fails the test instead of holding up the whole run.
        let answered = try await Self.within(60) {
            try await page.callAsyncJavaScript("return await chrome.runtime.sendMessage({makeFile})",
                                               arguments: ["makeFile": arguments], contentWorld: .page) as? String
        }
        let listed = DownloadManager.shared.items.map { "\($0.filename) \($0.state)" }
        let text = try #require(answered, "no answer in 60 s; downloads: \(listed)")
        return try JSONDecoder().decode([Answer].self, from: Data(try #require(text).utf8))
    }

    /// What `work` gives, or nil once `seconds` pass without it.
    private static func within<T>(_ seconds: Double, _ work: @escaping @MainActor () async throws -> T) async throws -> T? {
        let once = AnsweredOnce()
        return try await withCheckedThrowingContinuation { (answer: CheckedContinuation<T?, Error>) in
            Task { @MainActor in
                do {
                    let value = try await work()
                    if !once.done { once.done = true; answer.resume(returning: value) }
                } catch {
                    if !once.done { once.done = true; answer.resume(throwing: error) }
                }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                if !once.done { once.done = true; answer.resume(returning: nil) }
            }
        }
    }

    @Test func freshBlobsOnAWarmExtensionPage() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let page = try await work.start()
        for index in 1...100 {
            let size = 1000 + index
            let answers = try await save("blob", size: size, names: ["Page.html"], from: page)
            let file = index == 1 ? "Page.html" : "Page \(index).html"
            #expect(answers.first?.state == "complete", "save \(index)")
            let item = try #require(answers.first?.item)
            #expect(item.filename.hasSuffix("/" + file))
            #expect(try Data(contentsOf: work.downloads.appendingPathComponent(file)) == Self.expected(size))
        }
    }

    @Test func aSingleFileStyleSaveFinishesAndSaysSo() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let page = try await work.start()
        let size = 4 * 1024 * 1024

        // A blob of its offscreen page, named inside a folder: saved whole under the name, flattened into Downloads.
        let first = try await save("blob", size: size, names: ["SingleFile/Page (29.11.2026).html"], from: page)
        #expect(first.first?.error == nil)
        #expect(first.first?.state == "complete")
        let item = try #require(first.first?.item)
        #expect(item.state == "complete")
        #expect(item.fileSize == size && item.bytesReceived == size && item.exists)
        let saved = work.downloads.appendingPathComponent("Page (29.11.2026).html")
        #expect(URL(fileURLWithPath: item.filename).standardizedFileURL == saved.standardizedFileURL)
        #expect(try Data(contentsOf: saved) == Self.expected(size))

        // The same name again: uniquified, and "overwrite" replaces the file this extension saved.
        let again = try await save("blob", size: 1000, names: ["SingleFile/Page (29.11.2026).html"], from: page)
        #expect(again.first?.state == "complete")
        #expect(again.first?.item?.filename.hasSuffix("Page (29.11.2026) 2.html") == true)
        let replaced = try await save("blob", size: 2000, names: ["Page (29.11.2026).html"], conflictAction: "overwrite", from: page)
        #expect(replaced.first?.state == "complete")
        #expect(try Data(contentsOf: saved) == Self.expected(2000))

        // Again, over the file it just wrote: the name is still its own (#815).
        let replacedAgain = try await save("blob", size: 2500, names: ["Page (29.11.2026).html"], conflictAction: "overwrite", from: page)
        #expect(replacedAgain.first?.state == "complete")
        #expect(try Data(contentsOf: saved) == Self.expected(2500))

        // A file you put at that name since isn't its own: it keeps yours, and the download is saved beside it.
        try FileManager.default.removeItem(at: saved)
        try Data("mine".utf8).write(to: saved)
        let yours = try await save("blob", size: 500, names: ["Page (29.11.2026).html"], conflictAction: "overwrite", from: page)
        #expect(yours.first?.state == "complete")
        #expect(try Data(contentsOf: saved) == Data("mine".utf8), "your file keeps its place")
        let beside = URL(fileURLWithPath: try #require(yours.first?.item?.filename)).standardizedFileURL
        #expect(beside != saved.standardizedFileURL)
        #expect(beside.deletingLastPathComponent() == work.downloads.standardizedFileURL)
        #expect(try Data(contentsOf: beside) == Self.expected(500))

        // Asked where, with no window to ask in: saved under its name all the same.
        let asked = try await save("blob", size: 3000, names: ["SingleFile/asked.html"], saveAs: true, from: page)
        #expect(asked.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("asked.html")) == Self.expected(3000))

        // Several at once, each answered as soon as it starts: every one finishes and says so.
        let names = (1...6).map { "SingleFile/burst \($0).html" }
        let burst = try await save("blob", size: 256 * 1024, names: names, from: page)
        #expect(burst.map(\.state) == Array(repeating: "complete", count: names.count))
        for index in 1...6 {
            #expect(try Data(contentsOf: work.downloads.appendingPathComponent("burst \(index).html")) == Self.expected(256 * 1024))
        }

        // A data: address.
        let data = try await save("data", size: 300 * 1024, names: ["SingleFile/data.html"], from: page)
        #expect(data.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("data.html")) == Self.expected(300 * 1024))

        // Finished before its download() answer arrives, as on a busy Mac: the extension still hears it complete.
        ExtensionBridge.debugAnswerDelay["downloads.download"] = .milliseconds(400)
        defer { ExtensionBridge.debugAnswerDelay = [:] }
        let late = try await save("blob", size: 1000, names: ["SingleFile/late.html"], from: page)
        #expect(late.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("late.html")) == Self.expected(1000))
    }

    @Test(arguments: [false, true])
    func aMissingBlobRetriesOnceOnTheSameRowUnlessCancelled(cancel: Bool) async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let page = try await work.start()
        let manager = DownloadManager.shared
        let before = Set(manager.items.map(\.id))
        var retries: [UUID] = []
        manager.debugRetryingBlob = { item in
            retries.append(item.id)
            if cancel { manager.cancel(item) }
        }
        defer { manager.debugRetryingBlob = nil }

        let answer = try await save("missing", size: 100, names: ["missing.html"], from: page)
        #expect(answer.first?.state == "interrupted")
        let added = manager.items.filter { !before.contains($0.id) }
        let item = try #require(added.first)
        #expect(added.count == 1)
        #expect(retries == [item.id])
        #expect(item.state == (cancel ? .cancelled : .failed))
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.downloads.path).isEmpty)
    }

    /// Its first listener reaches Zigzag after its download() would have finished, as on a busy Mac: the download waits
    /// for it, and the extension hears it complete.
    @Test func aDownloadWaitsForTheListenerAddedBeforeIt() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let page = try await work.start()
        ExtensionBridge.debugListenDelay = .seconds(1)
        defer { ExtensionBridge.debugListenDelay = nil }
        let first = try await save("blob", size: 1000, names: ["SingleFile/first.html"], from: page)
        #expect(first.first?.error == nil)
        #expect(first.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("first.html")) == Self.expected(1000))
    }

    /// A download whose connection drops partway says it can resume, and its resume finishes it in the same row.
    @Test func resumeGoesOnWithAFailedDownload() async throws {
        let whole = Self.expected(200_000)
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let server = try LocalPageServer { _, _ in
            let first = asked.withLock { $0 += 1; return $0 == 1 }
            var headers = ["Content-Type": "application/octet-stream", "ETag": "\"one\"", "Accept-Ranges": "bytes"]
            headers["Content-Length"] = first ? "200000" : "100000"
            if !first { headers["Content-Range"] = "bytes 100000-199999/200000" }
            // The first answer closes halfway through what it said it would send.
            return LocalPageServer.Reply(status: first ? "200 OK" : "206 Partial Content", headers: headers,
                                         body: first ? whole.prefix(100_000) : whole.suffix(100_000), length: .untold)
        }
        let site = try await server.start()
        defer { server.stop() }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let bridge = BridgeDownloads(host: work.profile.extensions)
        func call(_ fn: String, _ argument: Any) async throws -> Any? {
            try await bridge.call(fn, args: [argument], extensionID: "saver@example.com")
        }
        func told() async throws -> [String: Any] { try #require(try await call("search", [String: Any]()) as? [[String: Any]]).first ?? [:] }
        func wait(for state: String) async throws {
            for _ in 0..<200 {
                if try await told()["state"] as? String == state { return }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        let number = try #require(try await call("download", ["url": site.appendingPathComponent("big.bin").absoluteString, "filename": "big.bin"]) as? Int)
        try await wait(for: "interrupted")
        #expect(try await told()["canResume"] as? Bool == true)
        _ = try await call("resume", number)
        try await wait(for: "complete")
        let done = try await told()
        #expect(done["id"] as? Int == number)
        #expect(done["state"] as? String == "complete")
        let file = work.downloads.appendingPathComponent("big.bin")
        #expect(try Data(contentsOf: file) == whole)
        #expect(asked.withLock { $0 } == 2)
        // The file is the extension's own, as one that never stopped is (#815).
        #expect(BridgeDownloads.mayOverwrite(file, savedBefore: bridge.debugSaved()["saver@example.com"] ?? [:]))

        // One with nothing to pick up from doesn't say it can.
        let failed = DownloadItem(filename: "lost.bin", sourceURL: site.appendingPathComponent("lost.bin"), isPrivate: false, profile: work.profile.id)
        DownloadManager.shared.debugSetState(.failed, of: failed)
        DownloadManager.shared.debugInsert(failed)
        #expect(try await told()["filename"] as? String == "lost.bin")
        #expect(try await told()["canResume"] as? Bool == false)
    }
}

/// Whether a wait was answered, by its work or by running out of time.
@MainActor private final class AnsweredOnce {
    var done = false
}

/// What an extension's calls on the download list reach and what it hears of it: only its own profile's downloads, and
/// only the ones it asked for.
@MainActor
@Suite(.serialized)
struct ExtensionDownloadListTests {
    /// Downloads listed in a profile no list knows, and its `chrome.downloads`.
    private final class Listed {
        let profile = Profile(id: UUID())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-ext-list-\(UUID().uuidString)", isDirectory: true)
        let bridge: BridgeDownloads
        private var added: [DownloadItem] = []

        init() throws {
            bridge = BridgeDownloads(host: profile.extensions)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        func cleanUp() {
            bridge.shutDown()
            added.forEach { DownloadManager.shared.debugRemove($0) }
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }

        /// A download listed with its file on disk, or without one (`onDisk` false).
        func add(_ name: String, _ state: DownloadItem.State, from host: String = "example.com", daysAgo: Double = 0,
                 bytes: Int64 = 0, of total: Int64 = 0, onDisk: Bool = true) throws -> DownloadItem {
            let item = DownloadItem(filename: name, sourceURL: URL(string: "https://\(host)/\(name)"), isPrivate: false, profile: profile.id)
            item.started = Date(timeIntervalSinceNow: -daysAgo * 86_400)
            let file = folder.appendingPathComponent(name)
            if onDisk { try Data("file".utf8).write(to: file) }
            DownloadManager.shared.debugSetDestination(file, of: item)
            DownloadManager.shared.debugSetProgress(bytes, of: total, on: item)
            DownloadManager.shared.debugSetState(state, of: item)
            DownloadManager.shared.debugInsert(item)
            added.append(item)
            return item
        }

        /// One call, its argument as JSON carries it from the extension.
        @discardableResult
        func call(_ fn: String, _ argument: Any) async throws -> Any? {
            let args = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: [argument])) as? [Any]
            return try await bridge.call(fn, args: args ?? [], extensionID: "saver@example.com")
        }

        /// What it's told of the downloads a search finds, by name.
        func told(_ query: [String: Any]) async throws -> [String: [String: Any]] {
            let found = try #require(try await call("search", query) as? [[String: Any]])
            return Dictionary(uniqueKeysWithValues: found.map { (($0["filename"] as? String ?? "").components(separatedBy: "/").last ?? "", $0) })
        }

        func found(_ query: [String: Any]) async throws -> Set<String> { Set(try await told(query).keys) }

        func lists(_ item: DownloadItem) -> Bool { DownloadManager.shared.items.contains { $0 === item } }
    }

    /// Clearing downloads older than a week leaves today's and paused ones, and the part a paused one has.
    @Test func eraseTakesOnlyWhatItsFiltersMatch() async throws {
        let listed = try Listed()
        defer { listed.cleanUp() }
        let old = try listed.add("old.pdf", .finished, daysAgo: 10)
        let today = try listed.add("today.pdf", .finished)
        let paused = try listed.add("paused.zip", .paused, bytes: 100, of: 5000)
        let lastWeek = Date(timeIntervalSinceNow: -7 * 86_400)

        // The ways an extension writes a time: text with milliseconds or without, a number, and that number as text.
        let milliseconds = (lastWeek.timeIntervalSince1970 * 1000).rounded()
        let times: [Any] = [Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(lastWeek), lastWeek.ISO8601Format(),
                            String(lastWeek.ISO8601Format().prefix(10)), milliseconds, String(Int(milliseconds))]
        for time in times {
            #expect(try await listed.found(["startedBefore": time]) == ["old.pdf"], "\(time)")
            #expect(try await listed.found(["startedAfter": time]) == ["today.pdf", "paused.zip"], "\(time)")
        }

        let number = try #require(try await listed.told(["startedBefore": lastWeek.ISO8601Format()])["old.pdf"]?["id"] as? Int)
        #expect(try await listed.call("erase", ["startedBefore": lastWeek.ISO8601Format()]) as? [Int] == [number])
        #expect(!listed.lists(old))
        #expect(listed.lists(today))
        #expect(listed.lists(paused))
        #expect(FileManager.default.fileExists(atPath: listed.folder.appendingPathComponent("paused.zip").path), "the part already downloaded stays")
    }

    /// Asked by something Zigzag doesn't keep, or in a way it can't read, a search or erase fails and says which.
    @Test func aFilterZigzagCantApplyErasesNothing() async throws {
        let listed = try Listed()
        defer { listed.cleanUp() }
        let items = [try listed.add("today.pdf", .finished), try listed.add("paused.zip", .paused, bytes: 100, of: 5000)]
        let refused: [(String, Any)] = [("endedBefore", Date().ISO8601Format()), ("endedAfter", Date().ISO8601Format()), ("mime", "application/pdf"),
                                        ("startedBefore", "last week"), ("startedAfter", "2026-12-17T10:00"), ("paused", "yes"), ("state", 5),
                                        ("query", 5), ("urlRegex", "(unclosed")]
        for (key, value) in refused {
            for fn in ["search", "erase"] {
                do {
                    try await listed.call(fn, [key: value])
                    Issue.record("\(fn) by \(key) answered")
                } catch let error as BridgeError {
                    #expect(error.message.contains(key))
                }
            }
        }
        #expect(items.allSatisfy { listed.lists($0) })
        // Null is a filter left out, as in Chrome.
        #expect(try await listed.found(["endedBefore": NSNull(), "paused": NSNull()]) == ["today.pdf", "paused.zip"])
    }

    @Test func searchGoesByEachFilterGiven() async throws {
        let listed = try Listed()
        defer { listed.cleanUp() }
        _ = try listed.add("report.pdf", .finished, daysAgo: 10, bytes: 2000, of: 2000)
        _ = try listed.add("gone.zip", .finished, from: "files.example.com", bytes: 500, of: 500, onDisk: false)
        _ = try listed.add("half.bin", .paused, bytes: 100, of: 5000)
        _ = try listed.add("broken.mov", .failed)
        let all: Set<String> = ["report.pdf", "gone.zip", "half.bin", "broken.mov"]
        #expect(try await listed.found([:]) == all)

        #expect(try await listed.found(["exists": false]) == ["gone.zip"])
        #expect(try await listed.found(["exists": true]) == all.subtracting(["gone.zip"]))
        #expect(try await listed.found(["paused": true]) == ["half.bin"])
        #expect(try await listed.found(["paused": false]) == all.subtracting(["half.bin"]))
        #expect(try await listed.found(["filename": listed.folder.appendingPathComponent("report.pdf").path]) == ["report.pdf"])
        #expect(try await listed.found(["finalUrl": "https://files.example.com/gone.zip"]) == ["gone.zip"])
        #expect(try await listed.found(["urlRegex": #"^https://files\."#]) == ["gone.zip"])
        #expect(try await listed.found(["finalUrlRegex": #"\.(pdf|mov)$"#]) == ["report.pdf", "broken.mov"])
        #expect(try await listed.found(["bytesReceived": 100]) == ["half.bin"])
        #expect(try await listed.found(["totalBytes": 500]) == ["gone.zip"])
        #expect(try await listed.found(["fileSize": 2000]) == ["report.pdf"])
        #expect(try await listed.found(["totalBytesGreater": 1000]) == ["report.pdf", "half.bin"])
        #expect(try await listed.found(["totalBytesLess": 1000]) == ["gone.zip"], "one whose size isn't known isn't under it")
        #expect(try await listed.found(["error": "NETWORK_FAILED"]) == ["broken.mov"])
        #expect(try await listed.found(["danger": "safe"]) == all)
        #expect(try await listed.found(["danger": "file"]) == [])

        // The startTime a download is told with finds that download, and is neither before nor after itself.
        let started = try #require(try await listed.told([:])["report.pdf"]?["startTime"] as? String)
        #expect(try await listed.found(["startTime": started]) == ["report.pdf"])
        #expect(try await listed.found(["startedBefore": started]) == [])
        #expect(try await listed.found(["startedAfter": started]) == all.subtracting(["report.pdf"]))

        // Several at once: only what matches them all.
        #expect(try await listed.found(["state": "complete", "exists": true]) == ["report.pdf"])
        #expect(try await listed.found(["state": "complete", "startedAfter": started]) == ["gone.zip"])
    }

    /// One download's progress doesn't read the others' files, and a row that joined or left the list with it is told.
    @Test func aChangeOfOneDownloadLooksOnlyAtThatOne() throws {
        let listed = try Listed()
        defer { listed.cleanUp() }
        let finished = try (1...20).map { try listed.add("finished \($0).png", .finished, bytes: 10, of: 10) }
        let running = try listed.add("running.png", .downloading, bytes: 10, of: 100)
        var told: [String] = []
        listed.profile.extensions.bridge.debugEmitted = { event, args in
            let about = args.first as? [String: Any]
            told.append("\(event) \(about?["id"] as? Int ?? args.first as? Int ?? 0)")
        }
        listed.bridge.startEvents()
        let manager = DownloadManager.shared
        // Numbers go newest first as the watch starts: the running one is 1, the first finished one 21.
        manager.debugSetProgress(10, of: 200, on: running)
        let before = DiskWatch.count
        manager.debugChanged(running)
        #expect(DiskWatch.count == before)
        #expect(told == ["downloads.onChanged 1"])

        // A new attempt takes a row's place, and only the new row is named.
        told = []
        manager.debugRemove(finished[0])
        let again = try listed.add("again.png", .downloading)
        manager.debugChanged(again)
        #expect(Set(told) == ["downloads.onCreated 22", "downloads.onErased 21"])

        // Handed off: no longer an extension's to see.
        told = []
        manager.debugSetState(.handedOff, of: running)
        manager.debugChanged(running)
        #expect(told == ["downloads.onErased 1"])
    }

    /// The extension that removes a file hears at once that it's gone, and the window doesn't hear of a new download.
    @Test func removingAFileSaysItsGone() async throws {
        let listed = try Listed()
        defer { listed.cleanUp() }
        _ = try listed.add("kept.png", .finished)
        let removed = try listed.add("removed.png", .finished)
        var told: [String] = []
        listed.profile.extensions.bridge.debugEmitted = { event, args in
            let about = args.first as? [String: Any], exists = about?["exists"] as? [String: Any]
            told.append("\(event) \(about?["id"] as? Int ?? 0) \(exists?["previous"] as? Bool == true) \(exists?["current"] as? Bool == true)")
        }
        listed.bridge.startEvents()
        var signaled = false
        let token = DownloadManager.shared.changed.observe { if $0 === removed { signaled = true } }
        defer { token.cancel() }

        let number = try #require(try await listed.told([:])["removed.png"]?["id"] as? Int)
        try await listed.call("removeFile", number)
        #expect(told == ["downloads.onChanged \(number) true false"])
        #expect(!signaled)
        #expect(try await listed.found(["exists": false]) == ["removed.png"])
    }
}

/// A profile's extensions stop watching downloads once the profile is gone: its host lives on in its namespaces, and
/// kept watching, each change to any download read the disk on the main thread for the gone profile's downloads.
@MainActor
struct ExtensionDownloadsGoneProfileTests {
    private func finished(_ name: String, profile: UUID) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false, profile: profile)
        DownloadManager.shared.debugSetDestination(FileManager.default.temporaryDirectory.appendingPathComponent(name), of: item)
        DownloadManager.shared.debugSetState(.finished, of: item)
        return item
    }

    @Test func aGoneProfilesDownloadsBridgeStopsWatching() {
        var profile: Profile? = Profile(id: UUID())
        let folder = profile!.folder
        defer { try? FileManager.default.removeItem(at: folder) }
        let theirs = finished("gone-profile-theirs.bin", profile: profile!.id)
        DownloadManager.shared.debugAdd(theirs)
        defer { DownloadManager.shared.debugRemove(theirs) }
        let downloads = BridgeDownloads(host: profile!.extensions)
        downloads.startEvents()
        profile = nil
        let other = finished("gone-profile-other.bin", profile: Profile.defaultID)
        defer { DownloadManager.shared.debugRemove(other) }
        let before = DiskWatch.count
        DownloadManager.shared.debugAdd(other)
        #expect(DiskWatch.count == before)
    }
}
