import AppKit
import Foundation
import Testing
@testable import Zigzag

/// A handoff arrives in the downloads panel the way a download does (#698): a URL handoff's own row flies into the
/// Downloads button and the panel opens on it as it lands, while a File handoff does not fly again because its row's
/// download already did. The animation itself is not watched here: the choice to fly, its window and its glyph are.
@MainActor
@Suite(.serialized)
struct HandoffFlightTests {
    private func rule(_ handoff: DownloadRule.HandoffType) -> DownloadRule {
        var action = DownloadRuleAction(kind: .openApp)
        action.appPath = "/Applications/VLC.app"
        return DownloadRule(name: "Videos", applies: .linksAndDownloads, match: .any, pattern: "",
                            action: action, handoffType: handoff)
    }

    /// A URL handoff's record has no file, so it flies as its own `link` glyph, the one its row draws. A download
    /// keeps its file's icon.
    @Test func aURLHandoffFliesAsTheRowsLink() {
        let record = DownloadItem(filename: "clip.mp4", sourceURL: URL(string: "https://example.com/clip.mp4")!,
                                  isPrivate: false)
        DownloadManager.shared.debugSetState(.handedOff, of: record)
        #expect(record.state == .handedOff)
        #expect(BrowserWindowController.flyerSymbol(for: record.state) == "link")
        #expect(BrowserWindowController.flyerSymbol(for: .finished) == nil)
        #expect(BrowserWindowController.flyerSymbol(for: .downloading) == nil)
    }

    /// A stand-in for a window where only identity matters.
    private final class WindowBox {}

    /// The choice to fly is the item's: a URL handoff's new row does, a finished file's row doesn't. Both are in a
    /// window of their own kind.
    @Test func onlyANewURLHandoffRowFlies() {
        let here = ObjectIdentifier(WindowBox())
        #expect(BrowserWindowController.handoffFlies(.handedOff, isPrivate: false, from: here, in: here,
                                                     windowIsPrivate: false))
        #expect(!BrowserWindowController.handoffFlies(.finished, isPrivate: false, from: here, in: here,
                                                      windowIsPrivate: false))
        #expect(!BrowserWindowController.handoffFlies(.downloading, isPrivate: false, from: here, in: here,
                                                      windowIsPrivate: false))
    }

    /// It flies in the window it came from, even one behind another, and in the key window when it has no source.
    @Test func aHandoffFliesOnlyInTheWindowItCameFrom() {
        let first = WindowBox(), second = WindowBox()
        let cameFrom = ObjectIdentifier(first), other = ObjectIdentifier(second)
        #expect(BrowserWindowController.handoffFlies(.handedOff, isPrivate: false, from: cameFrom, in: cameFrom,
                                                     windowIsPrivate: false))
        #expect(!BrowserWindowController.handoffFlies(.handedOff, isPrivate: false, from: cameFrom, in: other,
                                                      windowIsPrivate: false))
        #expect(BrowserWindowController.handoffFlies(.handedOff, isPrivate: false, from: nil, in: other,
                                                     windowIsPrivate: false))
    }

    /// A private handoff's flight never shows in a normal window, and a normal one's never in a private window.
    @Test func aPrivateHandoffNeverFliesInANormalWindow() {
        let first = WindowBox(), second = WindowBox()
        let normal = ObjectIdentifier(first), secret = ObjectIdentifier(second)
        #expect(!BrowserWindowController.handoffFlies(.handedOff, isPrivate: true, from: secret, in: normal,
                                                      windowIsPrivate: false))
        #expect(!BrowserWindowController.handoffFlies(.handedOff, isPrivate: false, from: normal, in: secret,
                                                      windowIsPrivate: true))
        #expect(BrowserWindowController.handoffFlies(.handedOff, isPrivate: true, from: secret, in: secret,
                                                     windowIsPrivate: true))
    }

    /// Through the real observation: a URL handoff flies once in its window, a File handoff does not fly after the
    /// download it decorates already did.
    @Test func onlyAURLHandoffReachesTheFlight() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()

        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/clip.mp4")!,
                                              window: controller.window)
        let urlRecord = DownloadManager.shared.recordHandoff(rule(.url), request: request)
        defer { DownloadManager.shared.remove(urlRecord) }
        #expect(controller.debugFlights == [urlRecord.id])

        // A File handoff reuses the row its download made, which already flew: no second arc for one file.
        let file = DownloadItem(filename: "a.torrent", sourceURL: URL(string: "https://example.com/a.torrent")!,
                                isPrivate: false)
        DownloadManager.shared.debugSetState(.finished, of: file)
        DownloadManager.shared.debugAdd(file)
        defer { DownloadManager.shared.remove(file) }
        // The download's own start is what flew it.
        DownloadManager.shared.started.send((file, controller.window))
        #expect(controller.debugFlights == [urlRecord.id, file.id])
        let fileRequest = DownloadHandoff.Request(url: URL(string: "https://example.com/a.torrent")!,
                                                  window: controller.window)
        let decorated = DownloadManager.shared.recordHandoff(rule(.file), request: fileRequest,
                                                             file: URL(fileURLWithPath: "/tmp/a.torrent"), item: file)
        defer { DownloadManager.shared.remove(decorated) }
        #expect(decorated === file)
        #expect(decorated.state == .finished)
        #expect(controller.debugFlights == [urlRecord.id, file.id])
        DownloadsPanel.closeCurrent()
    }

    /// Landing is a download's: the panel opens on the handed-off row, and nothing opens over a panel already up.
    @Test func aHandoffLandsThePanelOnItsRowAndNeverOverAnotherPanel() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()

        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/clip.mp4")!,
                                              window: controller.window)
        let record = DownloadManager.shared.recordHandoff(rule(.url), request: request)
        defer { DownloadManager.shared.remove(record) }
        #expect(DownloadsPanel.isOpen(in: controller.window))
        let panel = controller.root.overlay.subviews.compactMap { $0 as? DownloadsPanelView }.first { $0.superview != nil }
        #expect(panel?.debugRows.map(\.item).contains { $0 === record } == true)

        // Another panel up: the next handoff pulses but opens nothing over it.
        DownloadsPanel.closeCurrent()
        for _ in 0..<20 where DownloadsPanel.isOpen { try await Task.sleep(for: .milliseconds(50)) }
        controller.commandBar.show(mode: .newTab)
        #expect(controller.hasFloatingPanel)
        let second = DownloadManager.shared.recordHandoff(rule(.url), request: DownloadHandoff.Request(
            url: URL(string: "https://example.com/other.mp4")!, window: controller.window))
        defer { DownloadManager.shared.remove(second) }
        #expect(!DownloadsPanel.isOpen)
        controller.commandBar.dismiss(restoringFocus: false)
    }
}
