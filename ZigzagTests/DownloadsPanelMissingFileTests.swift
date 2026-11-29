import Foundation
import Testing
@testable import Zigzag

/// A download whose file goes away while the panel is open is noticed without reopening it. Split out of #589's
/// work: this is the downloads panel's own behaviour, for every download, handed off or not.
@MainActor
struct DownloadsPanelMissingFileTests {
    private func item(_ name: String, _ state: DownloadItem.State) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetState(state, of: item)
        item.started = Date().addingTimeInterval(-3600)
        return item
    }

    /// A file that's gone is noticed while the panel is open, not only when it's reopened: its row says so, and its
    /// button offers to fetch it again.
    @Test func aDeletedFileIsNoticedWhileThePanelIsOpen() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-panel-\(UUID().uuidString).zip")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let download = item("gone.zip", .finished)
        DownloadManager.shared.debugSetDestination(file, of: download)
        let row = DownloadRowView()
        #expect(!download.fileIsMissing)
        row.configure(download)
        #expect(row.debugStatus != "Moved or deleted")
        // The file goes while the panel is open; the same row, configured again, says so.
        try FileManager.default.removeItem(at: file)
        #expect(download.fileIsMissing)
        row.configure(download)
        #expect(row.debugStatus == String(localized: "Moved or deleted", comment: "Under a download's name in the downloads panel: the downloaded file is no longer where it was saved."))
    }
}
