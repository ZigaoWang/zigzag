import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A download that's to replace what's at its name (an extension's "overwrite") only ever replaces a plain file:
/// never a folder, a package or a link.
struct DownloadReplaceTests {
    @Test func onlyAPlainFileIsReplaced() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zz-replace-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.txt")
        try Data("x".utf8).write(to: file)
        let folder = dir.appendingPathComponent("Photos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(DownloadManager.isPlainFile(file))
        #expect(!DownloadManager.isPlainFile(folder))
        #expect(!DownloadManager.isPlainFile(link))
        #expect(!DownloadManager.isPlainFile(dir.appendingPathComponent("missing")))
    }

    /// An extension's "overwrite" only replaces an empty name or the very file it saved itself.
    @available(macOS 15.4, *)
    @Test func anExtensionOverwritesOnlyItsOwnFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zz-overwrite-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let yours = dir.appendingPathComponent("taxes.pdf")
        try Data("x".utf8).write(to: yours)
        let its = dir.appendingPathComponent("export.csv")
        try Data("y".utf8).write(to: its)
        let saved = [its.standardizedFileURL.path: try #require(FileIdentity(its))]
        #expect(!BridgeDownloads.mayOverwrite(yours, savedBefore: saved))
        #expect(BridgeDownloads.mayOverwrite(its, savedBefore: saved))
        #expect(BridgeDownloads.mayOverwrite(dir.appendingPathComponent("new.txt"), savedBefore: [:]))

        // The same name, a different file: yours, made after the one it saved was deleted.
        try FileManager.default.removeItem(at: its)
        try Data("z".utf8).write(to: its)
        #expect(!BridgeDownloads.mayOverwrite(its, savedBefore: saved), "a file that took the name since isn't the extension's")
        #expect(BridgeDownloads.mayOverwrite(its, savedBefore: [its.standardizedFileURL.path: try #require(FileIdentity(its))]))
    }
}

/// Only a download that finished makes its file the extension's own: a name it asked for and never got stays yours
/// (#815).
@MainActor
struct ExtensionDownloadOwnershipTests {
    @Test func onlyAFinishedDownloadsFileIsItsOwn() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zz-ownership-\(UUID().uuidString)", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let profile = Profile(id: UUID())
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: profile.folder)
        }
        let theirs = downloads.appendingPathComponent("export.csv")
        try Data("y".utf8).write(to: theirs)
        let yours = downloads.appendingPathComponent("report.pdf")
        try Data("x".utf8).write(to: yours)
        let finished = DownloadItem(filename: "export.csv", sourceURL: nil, isPrivate: false, profile: profile.id)
        let stopped = DownloadItem(filename: "report.pdf", sourceURL: nil, isPrivate: false, profile: profile.id)
        DownloadManager.shared.debugSetDestination(theirs, of: finished)
        DownloadManager.shared.debugSetDestination(yours, of: stopped)
        DownloadManager.shared.debugAdd(stopped)
        DownloadManager.shared.debugAdd(finished)
        defer {
            DownloadManager.shared.debugRemove(stopped)
            DownloadManager.shared.debugRemove(finished)
        }

        let bridge = BridgeDownloads(host: profile.extensions)
        bridge.debugStart(finished, for: "saver@example.com")
        bridge.debugStart(stopped, for: "saver@example.com")

        // Stopped partway: the name it asked for isn't its own.
        DownloadManager.shared.debugSetState(.cancelled, of: stopped)
        DownloadManager.shared.debugChanged(stopped)
        #expect(bridge.debugSaved()["saver@example.com"] == nil)

        // Finished, it is, and only at the file it wrote there.
        DownloadManager.shared.debugFinish(finished)
        let saved = try #require(bridge.debugSaved()["saver@example.com"])
        #expect(saved[theirs.standardizedFileURL.path] == FileIdentity(theirs))
        #expect(saved[yours.standardizedFileURL.path] == nil)
        #expect(BridgeDownloads.mayOverwrite(theirs, savedBefore: saved))
        #expect(!BridgeDownloads.mayOverwrite(yours, savedBefore: saved))
    }
}

/// An extension's "overwrite" that can't replace what's at its chosen name (a folder there) takes a new name in the
/// folder the extension chose, never one in Downloads.
@MainActor
@Suite(.serialized)
struct DownloadBesideTests {
    @Test func anOverwriteBlockedByAFolderSavesBesideIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zz-beside-\(UUID().uuidString)", isDirectory: true)
        let chosen = root.appendingPathComponent("Chosen", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let previousFolder = DownloadManager.folder
        let previousAsks = DownloadManager.asksWhereToSave
        DownloadManager.folder = downloads
        DownloadManager.asksWhereToSave = false
        defer {
            DownloadManager.folder = previousFolder
            DownloadManager.asksWhereToSave = previousAsks
            try? FileManager.default.removeItem(at: root)
        }

        // A folder sits where the extension's file would go: not a plain file, so it can't be replaced.
        let blocked = chosen.appendingPathComponent("report.pdf")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)

        let server = try LocalPageServer { _, _ in
            LocalPageServer.Reply(headers: ["Content-Type": "application/pdf",
                                            "Content-Disposition": "attachment; filename=\"report.pdf\""],
                                  body: Data("pdf".utf8))
        }
        let site = try await server.start()
        defer { server.stop() }

        let webView = WKWebView(frame: .zero)
        defer { webView.stopLoading() }
        webView.startDownload(using: URLRequest(url: site.appendingPathComponent("report.pdf"))) { download in
            DownloadManager.shared.track(download, window: nil, saveTo: blocked)
        }

        let beside = chosen.appendingPathComponent("report 2.pdf")
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: beside.path) {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(FileManager.default.fileExists(atPath: beside.path), "the file is saved beside the folder it couldn't replace")
        let inDownloads = (try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []
        #expect(inDownloads.isEmpty, "nothing is saved in Downloads instead")
        DownloadManager.shared.items.filter { $0.destination?.deletingLastPathComponent().standardizedFileURL == chosen.standardizedFileURL }
            .forEach(DownloadManager.shared.remove)
    }

    /// A file whose name is near the file system's limit can be replaced: the hidden name the new one comes in under
    /// is shortened to fit, and the old file stays until it's done.
    @Test func aFileWithALongNameCanBeReplaced() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zz-long-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(String(repeating: "上海", count: 40) + ".pdf")
        try Data("mine".utf8).write(to: target)
        let server = try LocalPageServer { _, _ in
            LocalPageServer.Reply(headers: ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename=\"a.pdf\""],
                                  body: Data(repeating: 7, count: 200_000), sendsOnly: 50_000)
        }
        let site = try await server.start()
        let webView = WKWebView(frame: .zero)
        let item = await withCheckedContinuation { done in
            webView.startDownload(using: URLRequest(url: site.appendingPathComponent("a.pdf"))) { download in
                done.resume(returning: DownloadManager.shared.track(download, window: nil, saveTo: target))
            }
        }
        defer {
            DownloadManager.shared.remove(item)
            server.stop()
            try? FileManager.default.removeItem(at: folder)
        }
        for _ in 0..<200 where item.completedBytes == 0 && item.state == .downloading { try await Task.sleep(for: .milliseconds(50)) }
        #expect(item.state == .downloading)
        #expect(item.completedBytes > 0)
        #expect(item.filename == target.lastPathComponent)
        let hidden = try #require(item.destination)
        #expect(hidden != target)
        #expect(hidden.lastPathComponent.utf8.count <= 255)
        #expect(FileManager.default.fileExists(atPath: hidden.path))
        #expect(try Data(contentsOf: target) == Data("mine".utf8))
    }

    /// An extension's claim on a file is checked again when the server answers and again when the bytes have come: a
    /// file that took the name meanwhile keeps its place, and the download is saved beside it (#815).
    @Test func aFileThatTookTheNameMeanwhileKeepsItsPlace() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zz-claim-\(UUID().uuidString)", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let previousFolder = DownloadManager.folder
        let previousAsks = DownloadManager.asksWhereToSave
        DownloadManager.folder = downloads
        DownloadManager.asksWhereToSave = false
        defer {
            DownloadManager.folder = previousFolder
            DownloadManager.asksWhereToSave = previousAsks
            DownloadManager.shared.items.filter { $0.destination?.deletingLastPathComponent().standardizedFileURL == downloads.standardizedFileURL }
                .forEach(DownloadManager.shared.remove)
            try? FileManager.default.removeItem(at: root)
        }

        let server = try LocalPageServer { _, path in
            let headers = ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename=\"report.pdf\""]
            // /early answers slowly, so the file can change before the destination is chosen; /late sends its body
            // slowly, so it can change while the download runs.
            return path == "/early"
                ? LocalPageServer.Reply(headers: headers, body: Data("new".utf8), delay: 0.5)
                : LocalPageServer.Reply(headers: headers, body: Data("new".utf8), bodyDelay: 0.5)
        }
        let site = try await server.start()
        defer { server.stop() }

        let target = downloads.appendingPathComponent("report.pdf")
        func expectKept(_ item: DownloadItem) throws {
            #expect(item.state == .finished)
            #expect(try Data(contentsOf: target) == Data("mine".utf8), "the file that took the name keeps its place")
            let saved = try #require(item.destination)
            #expect(saved.standardizedFileURL != target.standardizedFileURL)
            #expect(try Data(contentsOf: saved) == Data("new".utf8))
        }
        func finished(_ item: DownloadItem?) async throws -> DownloadItem {
            for _ in 0..<200 {
                if let item, item.state == .finished { return item }
                try await Task.sleep(for: .milliseconds(50))
            }
            return try #require(item)
        }

        // The extension picked a free name. Another save takes it before WebKit asks for the destination.
        let automaticView = WKWebView(frame: .zero)
        defer { automaticView.stopLoading() }
        let automatic: DownloadItem = try await withCheckedThrowingContinuation { done in
            automaticView.startDownload(using: URLRequest(url: site.appendingPathComponent("early"))) { download in
                let item = DownloadManager.shared.track(download, window: nil, saveTo: target, replacing: .uniquify)
                done.resume(with: Result {
                    try Data("mine".utf8).write(to: target, options: .withoutOverwriting)
                    return item
                })
            }
        }
        try expectKept(await finished(automatic))
        DownloadManager.shared.remove(automatic)
        try FileManager.default.removeItem(at: target)

        // The file changes before the server answers: the destination is chosen when it does.
        try Data("theirs".utf8).write(to: target)
        let early = try #require(FileIdentity(target))
        var first: DownloadItem?
        let firstView = WKWebView(frame: .zero)
        defer { firstView.stopLoading() }
        firstView.startDownload(using: URLRequest(url: site.appendingPathComponent("early"))) { download in
            first = DownloadManager.shared.track(download, window: nil, saveTo: target, replacing: .owned(early))
        }
        for _ in 0..<200 where first == nil { try await Task.sleep(for: .milliseconds(10)) }
        _ = try #require(first)
        try FileManager.default.removeItem(at: target)
        try Data("mine".utf8).write(to: target)
        let earlyItem = try await finished(first)
        try expectKept(earlyItem)
        DownloadManager.shared.remove(earlyItem)

        // The file changes while the bytes come, once the destination was chosen: it's checked again at the end.
        try FileManager.default.removeItem(at: target)
        try Data("theirs".utf8).write(to: target)
        let late = try #require(FileIdentity(target))
        var second: DownloadItem?
        let secondView = WKWebView(frame: .zero)
        defer { secondView.stopLoading() }
        secondView.startDownload(using: URLRequest(url: site.appendingPathComponent("late"))) { download in
            second = DownloadManager.shared.track(download, window: nil, saveTo: target, replacing: .owned(late))
        }
        for _ in 0..<200 where second?.destination == nil { try await Task.sleep(for: .milliseconds(20)) }
        let started = try #require(second)
        try FileManager.default.removeItem(at: target)
        try Data("mine".utf8).write(to: target)
        let lateItem = try await finished(started)
        #expect(lateItem === started)
        try expectKept(lateItem)
    }
}
