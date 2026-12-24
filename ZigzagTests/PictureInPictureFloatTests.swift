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

    /// The mini player's panel doesn't join every Space at once (#1033): a window already on the next empty Space
    /// lets macOS pick Zigzag as the app there and pull its full-screen window across. It lives on one Space and,
    /// as a non-activating panel, moves to the active one when the card follows a Space switch.
    @Test func theMiniPlayersPanelLivesOnOneSpaceAndMovesToTheActiveOne() {
        let panel = MiniPlayerPanel()
        defer { panel.close() }
        #expect(panel.collectionBehavior.contains(.moveToActiveSpace))
        #expect(!panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.hidesOnDeactivate == false)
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

    /// The strongest any of the test host's windows shows on the window server, waiting a moment for it to catch up.
    private func strongestShown() async throws -> Double {
        try await Task.sleep(for: .milliseconds(200))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let own = list.filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(getpid()) }
        return own.compactMap { $0[kCGWindowAlpha as String] as? Double }.max() ?? 0
    }

    @Test(.enabled(if: !StayBehind.showsWindows, "ZZ_SHOW_TEST_WINDOWS=1 shows test windows on purpose"))
    func aRevealedWindowStaysClearUnlessAsked() async throws {
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        defer { window.close() }
        StayBehind.reveal(window)
        #expect(try await shownAlpha(window) == 0)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.1
            window.animator().alphaValue = 1
        }, completionHandler: nil)
        #expect(try await strongestShown() == 0)
    }

    @Test(.enabled(if: !StayBehind.showsWindows, "ZZ_SHOW_TEST_WINDOWS=1 shows test windows on purpose"))
    func aBrowserWindowAndItsCommandBarAreClear() async throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        _ = manager.newTab(url: nil, spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.commandBar.show(mode: .newTab)
        #expect(try await strongestShown() == 0)
    }
}

