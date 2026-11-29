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

    /// An extension's "overwrite" only replaces an empty name or a file it saved itself.
    @available(macOS 15.4, *)
    @Test func anExtensionOverwritesOnlyItsOwnFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zz-overwrite-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let yours = dir.appendingPathComponent("taxes.pdf")
        try Data("x".utf8).write(to: yours)
        let its = dir.appendingPathComponent("export.csv")
        try Data("y".utf8).write(to: its)
        let saved: Set<String> = [its.standardizedFileURL.path]
        #expect(!BridgeDownloads.mayOverwrite(yours, savedBefore: saved))
        #expect(BridgeDownloads.mayOverwrite(its, savedBefore: saved))
        #expect(BridgeDownloads.mayOverwrite(dir.appendingPathComponent("new.txt"), savedBefore: []))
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
}
