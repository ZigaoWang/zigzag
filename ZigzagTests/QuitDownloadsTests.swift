import Foundation
import Testing
import os
@testable import Zigzag

/// Quitting while files download (#846, #869): the sheet counts only the downloads quitting keeps, says which ones it
/// loses, and the saved list is on disk before Zigzag ends.
@MainActor
@Suite(.serialized)
struct QuitDownloadsTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("QuitDownloads-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A download still coming in, with a file of its own already there so a paused row can be read back.
    private func item(_ name: String, in folder: URL, scheme: String = "https", isPrivate: Bool = false,
                      profile: UUID = Profile.defaultID, placed: Bool = true) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: URL(string: "\(scheme)://example.com/\(name)"), isPrivate: isPrivate, profile: profile)
        if placed {
            let destination = folder.appendingPathComponent(name)
            try? Data("file \(name)".utf8).write(to: destination)
            DownloadManager.shared.debugSetDestination(destination, of: item)
            DownloadManager.shared.debugSetProgress(10, of: 100, on: item)
        }
        return item
    }

    /// The sheet counts the downloads it pauses and writes down, and the ones it loses, never AI apps' downloads.
    @Test func theQuitSheetCountsOnlyDownloadsThatComeBack() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let library = Library.shared
        let hadAIApps = library.directory.headless != nil
        _ = library.headlessSpace()
        let aiApps = try #require(library.directory.headless)
        defer {
            if !hadAIApps {
                _ = library.removeProfile(aiApps.id)
                library.finishedRemovingProfile(aiApps.id)
            }
        }

        let kept = item("kept-\(UUID().uuidString).zip", in: folder)
        let waiting = item("waiting-\(UUID().uuidString).zip", in: folder, placed: false)
        let blob = item("blob-\(UUID().uuidString).bin", in: folder, scheme: "blob")
        let privateDownload = item("private-\(UUID().uuidString).zip", in: folder, isPrivate: true)
        let forAIApps = item("ai-\(UUID().uuidString).zip", in: folder, profile: aiApps.id)
        #expect(forAIApps.isForAIApps)
        manager.debugReplaceItems(with: [kept, waiting, blob, privateDownload, forAIApps])

        #expect(manager.activeCount == 5)
        #expect(manager.quittingDownloads.pausing == 1)
        #expect(manager.quittingDownloads.losing == 3)
    }

    /// Quitting pauses and writes down what it can resume. The save-panel pending, blob:, private and AI apps'
    /// downloads are left alone and never saved.
    @Test func quittingPausesAndKeepsWhatItCanResume() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let library = Library.shared
        let hadAIApps = library.directory.headless != nil
        _ = library.headlessSpace()
        let aiApps = try #require(library.directory.headless)
        defer {
            if !hadAIApps {
                _ = library.removeProfile(aiApps.id)
                library.finishedRemovingProfile(aiApps.id)
            }
        }

        let keptName = "kept-\(UUID().uuidString).zip"
        let kept = item(keptName, in: folder)
        let waiting = item("waiting-\(UUID().uuidString).zip", in: folder, placed: false)
        let blob = item("blob-\(UUID().uuidString).bin", in: folder, scheme: "blob")
        let privateDownload = item("private-\(UUID().uuidString).zip", in: folder, isPrivate: true)
        let forAIApps = item("ai-\(UUID().uuidString).zip", in: folder, profile: aiApps.id)
        manager.debugReplaceItems(with: [kept, waiting, blob, privateDownload, forAIApps])

        var finished = false
        manager.pauseAllForQuit { finished = true }
        #expect(finished)
        #expect(kept.state == .paused)
        for item in [waiting, blob, privateDownload, forAIApps] {
            #expect(item.state == .downloading)
        }

        manager.finishWriting()
        let reloaded = DownloadManager()
        let saved = try #require(reloaded.items.first { $0.filename == keptName })
        #expect(saved.state == .paused)
        for item in [waiting, blob, privateDownload, forAIApps] {
            #expect(!reloaded.items.contains { $0.filename == item.filename })
        }
    }

    /// Quitting writes the list itself, not only what a change queued: nothing is left for the next launch to miss.
    @Test func theListIsOnDiskBeforeZigzagEnds() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let name = "finished-\(UUID().uuidString).zip"
        let finished = item(name, in: folder)
        manager.debugSetState(.finished, of: finished)
        // Added without a change, so only the quit's own write can put it on disk.
        manager.debugInsert(finished)

        manager.finishWriting()
        let reloaded = DownloadManager()
        let saved = try #require(reloaded.items.first { $0.filename == name })
        #expect(saved.state == .finished)
    }

    /// A write that fails is tried once more, so a disk that was busy for a moment doesn't lose the list.
    @Test func aFailedWriteIsTriedOnceMore() {
        // Anything an earlier test queued is on disk before the failure hook is in place.
        DownloadManager.shared.finishWriting()
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        DownloadManager.debugWriteList = { _ in
            attempts.withLock {
                $0 += 1
                return $0 > 1
            }
        }
        defer { DownloadManager.debugWriteList = nil }
        DownloadManager.shared.debugSaveNow()
        #expect(attempts.withLock { $0 } == 2)
    }

    /// The sheet says exactly what happens: the ones that pause and come back, then the ones quitting cancels.
    @Test func theQuitSheetSaysWhatWillBeLost() {
        #expect(AppDelegate.downloadsNote(pausing: 0, losing: 0) == nil)
        #expect(AppDelegate.downloadsNote(pausing: 2, losing: 0)
                == "2 downloads are still in progress. They pause, and you can resume them from Downloads when you open Zigzag again.")
        #expect(AppDelegate.downloadsNote(pausing: 0, losing: 1)
                == "A download is still in progress. It can’t be paused, so it will be cancelled when you quit.")
        #expect(AppDelegate.downloadsNote(pausing: 1, losing: 2)
                == "A download is still in progress. It pauses, and you can resume it from Downloads when you open Zigzag again. 2 more downloads can’t be paused, so they will be cancelled when you quit.")
    }
}
