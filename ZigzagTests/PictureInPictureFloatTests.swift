import AppKit
import Testing
@testable import Zigzag

/// WebKit's Picture in Picture window comes up in Zigzag as an ordinary window; it's lifted to float over every app
/// and on every desktop, as Safari's does (#210).
@MainActor struct PictureInPictureFloatTests {
    @Test func findsWebKitsWindowOnly() {
        #expect(PictureInPicture.isPanel(className: "PIPPanel"))
        #expect(!PictureInPicture.isPanel(className: "BrowserWindow"))
        #expect(!PictureInPicture.isPanel(className: "MiniPlayerPanel"))
    }

    @Test func joinsEveryDesktop() {
        let behavior = PictureInPicture.floatingBehavior(from: [.moveToActiveSpace, .managed, .ignoresCycle])
        #expect(behavior.contains(.canJoinAllSpaces))
        #expect(behavior.contains(.fullScreenAuxiliary))
        #expect(!behavior.contains(.moveToActiveSpace))
        #expect(!behavior.contains(.managed))
        // What else it had stays.
        #expect(behavior.contains(.ignoresCycle))
    }

    @Test func floatsAndStaysWhenZigzagIsntInFront() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: [.titled], backing: .buffered, defer: true)
        panel.hidesOnDeactivate = true
        PictureInPicture.float(panel)
        #expect(panel.level == .floating)
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        // Already higher (a full screen video's own level) is left as it is.
        panel.level = .statusBar
        PictureInPicture.float(panel)
        #expect(panel.level == .statusBar)
    }
}

/// The test host is never seen: it never asks the system for Picture in Picture, whose window another process draws,
/// and the mini player's panel is clear on the window server wherever it's put.
@MainActor struct TestHostStaysUnseenTests {
    /// The window's strength on the window server once it's there: nil while it isn't on screen.
    private func shownAlpha(_ window: NSWindow) async throws -> Double? {
        for _ in 0..<40 {
            let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window.windowNumber)) as? [[String: Any]]
            if let info = list?.first, info[kCGWindowIsOnscreen as String] as? Bool == true { return info[kCGWindowAlpha as String] as? Double }
            try await Task.sleep(for: .milliseconds(25))
        }
        return nil
    }

    @Test func neverAsksForPictureInPicture() throws {
        let controller = try #require(NSClassFromString("PIPViewController") as? NSViewController.Type)
        let before = StayBehind.pictureInPictureAsked
        let pip = controller.init(nibName: nil, bundle: nil)
        pip.perform(NSSelectorFromString("presentViewControllerAsPictureInPicture:"), with: NSViewController())
        #expect(StayBehind.pictureInPictureAsked == before + 1)
        #expect(!NSApp.windows.contains { PictureInPicture.isPanel($0) && $0.isVisible })
    }

    @Test func theMiniPlayersPanelIsClear() async throws {
        let panel = MiniPlayerPanel()
        panel.setFrame(NSRect(x: 100, y: 100, width: 320, height: 180), display: false)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        #expect(panel.isVisible)
        let shown = try await shownAlpha(panel)
        #expect(shown == 0, "on the window server at \(String(describing: shown))")
        panel.alphaValue = 1
        #expect(panel.alphaValue == 1)
        let after = try await shownAlpha(panel)
        #expect(after == 0, "on the window server at \(String(describing: after))")
    }
}
