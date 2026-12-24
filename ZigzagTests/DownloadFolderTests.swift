import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A browser window with no window: enough of one for a page to start a download of its own.
@MainActor
private final class FolderTestHost: TabHost {
    var tabs: [Tab] = []
    var hostWindow: NSWindow? { nil }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) {}
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
             features: WKWindowFeatures) -> WKWebView? { nil }
    func tabDidRequestClose(_ tab: Tab) {}
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tab(_ tab: Tab, hoveringLink url: URL?) {}
    func tabWantsToBeShown(_ tab: Tab) {}
}

/// A download into a folder that isn't there, isn't a folder, or can't be written to says which folder and why (#588).
struct DownloadFolderTests {
    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zz-downloads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func aFolderThereAndWritableHasNoProblem() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(DownloadManager.folderProblem(dir) == nil)
    }

    @Test func aMissingFolderIsNamedAndSaysWhy() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Gone-\(UUID().uuidString)", isDirectory: true)
        let name = folder.lastPathComponent
        #expect(DownloadManager.folderProblem(folder) == "“\(name)” isn’t there anymore")
    }

    /// A folder under /Volumes whose disk is mounted but the folder itself is gone: moved or deleted, not a disk out.
    @Test func aMissingFolderOnAConnectedDiskIsNotBlamedOnTheDisk() {
        let disk = "/Volumes/Backup-\(UUID().uuidString)"
        let folder = URL(fileURLWithPath: "\(disk)/Downloads", isDirectory: true)
        #expect(DownloadManager.folderProblem(folder, mounted: [disk]) == "“Downloads” isn’t there anymore")
        #expect(DownloadManager.folderProblem(folder, mounted: []) == "“Downloads” is on a disk that isn’t connected")
    }

    @Test func aFileWhereTheFolderShouldBeSaysSo() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Notes")
        try Data("x".utf8).write(to: file)
        #expect(DownloadManager.folderProblem(file) == "“Notes” isn’t a folder")
    }

    @Test func aReadOnlyFolderSaysSo() throws {
        let dir = try scratch()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        #expect(DownloadManager.folderProblem(dir) == "“\(dir.lastPathComponent)” is read-only")
    }

    /// The setup this was reported from: `~/Downloads` is a link to a folder on an external disk, and the disk is out.
    /// The link itself is there and its target is not, and `fileExists` follows the link, so it answers no — but the
    /// name that is said has to be Downloads, as the user knows it, never the link's target.
    @Test func aDownloadsLinkToAnUnmountedDiskIsNamed() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("Downloads")
        let unmounted = URL(fileURLWithPath: "/Volumes/Unmounted-\(UUID().uuidString)/Downloads", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: unmounted)
        #expect(DownloadManager.folderProblem(link) == "“Downloads” is on a disk that isn’t connected")
    }

    /// The spec's rule: the folder picked in Settings counts while it's there; once it's gone, Downloads.
    @Test func aChosenFolderThatIsGoneFallsBackToDownloads() throws {
        let key = "DownloadFolder"
        let before = UserDefaults.standard.string(forKey: key)
        defer {
            if let before { UserDefaults.standard.set(before, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let gone = FileManager.default.temporaryDirectory.appendingPathComponent("Gone-\(UUID().uuidString)", isDirectory: true)
        UserDefaults.standard.set(gone.path, forKey: key)
        #expect(DownloadManager.folder.standardizedFileURL == downloads.standardizedFileURL)
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        UserDefaults.standard.set(dir.path, forKey: key)
        #expect(DownloadManager.folder.standardizedFileURL == dir.standardizedFileURL)
    }

    /// A failed download says the folder's problem as it is when the download fails, so a disk ejected partway
    /// through is named too, rather than WebKit's "Couldn't save it in that folder"; a folder that's fine keeps the
    /// error's own reason.
    @Test func theFolderIsNamedBeforeWebKitsOwnReason() throws {
        let dir = try scratch()
        let name = dir.lastPathComponent
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        #expect(DownloadManager.failure(offline, savingInto: dir) == "You’re offline")
        try FileManager.default.removeItem(at: dir)
        let webKit = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile)
        #expect(DownloadManager.failure(webKit, savingInto: dir) == "“\(name)” isn’t there anymore")
        #expect(DownloadManager.failure(webKit, savingInto: nil) == "Couldn’t save it in that folder")
    }

    /// What the downloads panel shows under the file's name when it fails: "Didn't finish." then the reason.
    @Test func theRowSaysTheFolderAndWhy() {
        let message = "“Movies” is on a disk that isn’t connected"
        #expect(DownloadRowView.failedStatus(message) == "Didn’t finish. “Movies” is on a disk that isn’t connected.")
        // No reason to give: just that it didn't finish, as before.
        #expect(DownloadRowView.failedStatus(nil) == "Didn’t finish")
    }

    /// A paused download whose disk isn't connected at launch stays listed and says so; Resume leaves it paused, with
    /// what it needs to go on still saved. A finished one there goes from the list, as does a paused one whose file is
    /// gone from a disk that is connected.
    @MainActor @Test func aPausedDownloadWaitsForItsDisk() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let list = dir.appendingPathComponent("Downloads.json")
        let away = URL(fileURLWithPath: "/Volumes/Unmounted-\(UUID().uuidString)/Downloads", isDirectory: true)
        let rest = Data("what WebKit needs".utf8).base64EncodedString()
        func entry(_ name: String, in folder: URL, paused: Bool) -> [String: Any] {
            var entry: [String: Any] = ["filename": name, "destination": folder.appendingPathComponent(name).absoluteString,
                                        "sourceURL": "https://example.com/\(name)", "started": 800_000_000, "totalBytes": 100]
            if paused {
                entry.merge(["paused": true, "completedBytes": 40, "resumeData": rest,
                             "partial": folder.appendingPathComponent(name + ".download").absoluteString]) { $1 }
            }
            return entry
        }
        let entries = [entry("large.zip", in: away, paused: true), entry("done.zip", in: away, paused: false),
                       entry("deleted.zip", in: dir, paused: true)]
        try JSONSerialization.data(withJSONObject: entries).write(to: list)

        let manager = DownloadManager(file: list)
        #expect(manager.items.map(\.filename) == ["large.zip"])
        let waiting = try #require(manager.items.first)
        manager.resume(waiting)
        #expect(waiting.state == .paused)
        let row = DownloadRowView()
        row.configure(waiting)
        #expect(row.debugStatus == "“Downloads” is on a disk that isn’t connected")
        #expect(row.debugBarHidden)
        manager.debugSaveNow()
        let saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: list)) as? [[String: Any]])
        #expect(saved.count == 1)
        #expect(saved.first?["resumeData"] as? String == rest)
    }

    /// A real download into a folder it can't write in → a failed row that names the folder and why, with Try Again
    /// still offered, and nothing saved there.
    @MainActor @Test func aDownloadIntoAReadOnlyFolderFailsAndSaysSo() async throws {
        let folder = try scratch()
        let name = folder.lastPathComponent
        let keys = ["DownloadFolder", "DownloadsAskWhere"]
        let before = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        defer {
            for (key, value) in before { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        DownloadManager.folder = folder
        DownloadManager.asksWhereToSave = false
        let message = "“\(name)” is read-only"
        #expect(DownloadManager.folderProblem() == message)

        let server = try LocalPageServer { _, _ in
            LocalPageServer.Reply(headers: ["Content-Type": "application/octet-stream",
                                            "Content-Disposition": "attachment; filename=\"file.bin\""], body: Data("gone".utf8))
        }
        let site = try await server.start()
        defer { server.stop() }
        let host = FolderTestHost()
        let tab = Tab(url: nil, spaceID: UUID())
        tab.host = host
        host.tabs.append(tab)
        defer { host.tabs.forEach { $0.close() } }
        tab.load(site.appendingPathComponent("file.bin"))
        _ = tab.ensureWebView()

        var item: DownloadItem?
        for _ in 0..<300 {
            item = DownloadManager.shared.items(isPrivate: false).first { $0.destination?.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL }
            if let item, item.state == .failed { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let failed = try #require(item)
        #expect(failed.state == .failed)
        #expect(failed.failure == message)
        #expect(DownloadRowView.failedStatus(failed.failure) == "Didn’t finish. \(message).")
        #expect(DownloadManager.shared.canRetry(failed))
        #expect((try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true)
        DownloadManager.shared.remove(failed)
    }
}
