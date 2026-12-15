import Foundation
import Testing
import WebKit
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
            let files = ["bg.js": Data(ExtensionDownloadsTests.background.utf8), "page.html": html, "offscreen.html": html]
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
            return try #require(profile.extensions.bridge.offscreen.page(for: prepared.id))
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
    const answers = await Promise.all(names.map(filename =>
      chrome.runtime.sendMessage({ save: { url, filename, saveAs, conflictAction } })));
    return JSON.stringify(answers);
    """

    private struct Answer: Decodable {
        struct Item: Decodable { let state: String; let filename: String; let fileSize: Int; let bytesReceived: Int; let exists: Bool }
        let state: String?
        let item: Item?
        let error: String?
    }

    private static func expected(_ size: Int) -> Data { Data((0..<size).map { UInt8($0 % 251) }) }

    private func save(_ kind: String, size: Int, names: [String], saveAs: Bool = false, conflictAction: String = "uniquify",
                      from offscreen: WKWebView) async throws -> [Answer] {
        let arguments: [String: Any] = ["kind": kind, "size": size, "names": names, "saveAs": saveAs, "conflictAction": conflictAction]
        // An answer that never comes fails the test instead of holding up the whole run.
        let answered = try await Self.within(60) {
            try await offscreen.callAsyncJavaScript(Self.save, arguments: arguments, contentWorld: .page) as? String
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

    @Test func aSingleFileStyleSaveFinishesAndSaysSo() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let offscreen = try await work.start()
        let size = 4 * 1024 * 1024

        // A blob of its offscreen page, named inside a folder: saved whole under the name, flattened into Downloads.
        let first = try await save("blob", size: size, names: ["SingleFile/Page (29.11.2026).html"], from: offscreen)
        #expect(first.first?.error == nil)
        #expect(first.first?.state == "complete")
        let item = try #require(first.first?.item)
        #expect(item.state == "complete")
        #expect(item.fileSize == size && item.bytesReceived == size && item.exists)
        let saved = work.downloads.appendingPathComponent("Page (29.11.2026).html")
        #expect(URL(fileURLWithPath: item.filename).standardizedFileURL == saved.standardizedFileURL)
        #expect(try Data(contentsOf: saved) == Self.expected(size))

        // The same name again: uniquified, and "overwrite" replaces the file this extension saved.
        let again = try await save("blob", size: 1000, names: ["SingleFile/Page (29.11.2026).html"], from: offscreen)
        #expect(again.first?.state == "complete")
        #expect(again.first?.item?.filename.hasSuffix("Page (29.11.2026) 2.html") == true)
        let replaced = try await save("blob", size: 2000, names: ["Page (29.11.2026).html"], conflictAction: "overwrite", from: offscreen)
        #expect(replaced.first?.state == "complete")
        #expect(try Data(contentsOf: saved) == Self.expected(2000))

        // Again, over the file it just wrote: the name is still its own (#815).
        let replacedAgain = try await save("blob", size: 2500, names: ["Page (29.11.2026).html"], conflictAction: "overwrite", from: offscreen)
        #expect(replacedAgain.first?.state == "complete")
        #expect(try Data(contentsOf: saved) == Self.expected(2500))

        // A file you put at that name since isn't its own: it keeps yours, and the download is saved beside it.
        try FileManager.default.removeItem(at: saved)
        try Data("mine".utf8).write(to: saved)
        let yours = try await save("blob", size: 500, names: ["Page (29.11.2026).html"], conflictAction: "overwrite", from: offscreen)
        #expect(yours.first?.state == "complete")
        #expect(try Data(contentsOf: saved) == Data("mine".utf8), "your file keeps its place")
        let beside = URL(fileURLWithPath: try #require(yours.first?.item?.filename)).standardizedFileURL
        #expect(beside != saved.standardizedFileURL)
        #expect(beside.deletingLastPathComponent() == work.downloads.standardizedFileURL)
        #expect(try Data(contentsOf: beside) == Self.expected(500))

        // Asked where, with no window to ask in: saved under its name all the same.
        let asked = try await save("blob", size: 3000, names: ["SingleFile/asked.html"], saveAs: true, from: offscreen)
        #expect(asked.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("asked.html")) == Self.expected(3000))

        // Several at once, each answered as soon as it starts: every one finishes and says so.
        let names = (1...6).map { "SingleFile/burst \($0).html" }
        let burst = try await save("blob", size: 256 * 1024, names: names, from: offscreen)
        #expect(burst.map(\.state) == Array(repeating: "complete", count: names.count))
        for index in 1...6 {
            #expect(try Data(contentsOf: work.downloads.appendingPathComponent("burst \(index).html")) == Self.expected(256 * 1024))
        }

        // A data: address.
        let data = try await save("data", size: 300 * 1024, names: ["SingleFile/data.html"], from: offscreen)
        #expect(data.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("data.html")) == Self.expected(300 * 1024))

        // Finished before its download() answer arrives, as on a busy Mac: the extension still hears it complete.
        ExtensionBridge.debugAnswerDelay["downloads.download"] = .milliseconds(400)
        defer { ExtensionBridge.debugAnswerDelay = [:] }
        let late = try await save("blob", size: 1000, names: ["SingleFile/late.html"], from: offscreen)
        #expect(late.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("late.html")) == Self.expected(1000))
    }

    /// Its first listener reaches Zigzag after its download() would have finished, as on a busy Mac: the download waits
    /// for it, and the extension hears it complete.
    @Test func aDownloadWaitsForTheListenerAddedBeforeIt() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let offscreen = try await work.start()
        ExtensionBridge.debugListenDelay = .seconds(1)
        defer { ExtensionBridge.debugListenDelay = nil }
        let first = try await save("blob", size: 1000, names: ["SingleFile/first.html"], from: offscreen)
        #expect(first.first?.error == nil)
        #expect(first.first?.state == "complete")
        #expect(try Data(contentsOf: work.downloads.appendingPathComponent("first.html")) == Self.expected(1000))
    }
}

/// Whether a wait was answered, by its work or by running out of time.
@MainActor private final class AnsweredOnce {
    var done = false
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
