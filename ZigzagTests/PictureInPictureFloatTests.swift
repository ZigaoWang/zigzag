import AppKit
import Testing
@testable import Zigzag

#if DEBUG
/// Stands in for WebKit's Picture in Picture window in trace tests: only its class name matters.
private final class TestPIPPanel: NSPanel {}
#endif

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

    @Test func experimentSeparatesAllSpacesFromFullScreenAuxiliaryWhenAFullScreenPrimaryWindowExists() {
        let behavior = PictureInPicture.floatingBehavior(from: [.moveToActiveSpace, .managed, .ignoresCycle, .fullScreenAuxiliary],
                                                          fullScreenPrimaryOpen: true, splitFullScreenPair: true)
        #expect(behavior.contains(.canJoinAllSpaces))
        #expect(!behavior.contains(.fullScreenAuxiliary))
        #expect(!behavior.contains(.moveToActiveSpace))
        #expect(!behavior.contains(.managed))
        #expect(behavior.contains(.ignoresCycle))
    }

    @Test func experimentKeepsTheFullScreenPairWithItOffOrNoFullScreenPrimaryWindow() {
        let current: NSWindow.CollectionBehavior = [.moveToActiveSpace, .managed, .ignoresCycle]
        let control = PictureInPicture.floatingBehavior(from: current, fullScreenPrimaryOpen: true, splitFullScreenPair: false)
        #expect(control.contains(.canJoinAllSpaces))
        #expect(control.contains(.fullScreenAuxiliary))
        let noPrimary = PictureInPicture.floatingBehavior(from: current, fullScreenPrimaryOpen: false, splitFullScreenPair: true)
        #expect(noPrimary.contains(.canJoinAllSpaces))
        #expect(noPrimary.contains(.fullScreenAuxiliary))
    }

    @Test func experimentCountsOnlyFullScreenPrimaryWindowsOtherThanTheExcludedWindow() {
        let browser = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        browser.isReleasedWhenClosed = false
        defer { browser.close() }
        browser.collectionBehavior = [.fullScreenPrimary]
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: [.titled], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        panel.collectionBehavior = []
        #expect(PictureInPicture.hasFullScreenPrimaryWindow(in: [browser]))
        #expect(!PictureInPicture.hasFullScreenPrimaryWindow(in: [panel]))
        #expect(!PictureInPicture.hasFullScreenPrimaryWindow(in: [browser], excluding: browser))
        panel.collectionBehavior = [.fullScreenPrimary]
        #expect(PictureInPicture.hasFullScreenPrimaryWindow(in: [panel]))
        #expect(!PictureInPicture.hasFullScreenPrimaryWindow(in: [panel], excluding: panel))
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

#if DEBUG
/// #1033 diagnostic trace: records window, full-screen and Space state to NDJSON so intermittent takeovers can be
/// compared before and after a new Space appears.
@MainActor
@Suite(.serialized)
struct SpaceStateTraceTests {
    private func temporaryPath() -> String {
        NSTemporaryDirectory() + "zigzag-space-trace-\(UUID().uuidString).ndjson"
    }

    private func traceLines(_ path: String) throws -> [[String: Any]] {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        return try text.split(whereSeparator: \.isNewline).map { line in
            try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        }
    }

    private func traceReasons(_ path: String) throws -> [String] {
        try traceLines(path).compactMap { $0["reason"] as? String }
    }

    private func browserWindow() -> (BrowserWindowController, Tab, TabManager) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/trace")!, title: "Trace Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        return (controller, tab, manager)
    }

    @Test func windowRowReportsStyleMaskCollectionBehaviorPhaseAndWholeScreenTab() throws {
        let (controller, tab, manager) = browserWindow()
        defer { manager.invalidate() }
        let window = try #require(controller.window as? BrowserWindow)
        defer { controller.debugWholeScreen(nil); window.close() }
        window.collectionBehavior = [.fullScreenPrimary, .fullScreenAuxiliary, .canJoinAllSpaces]
        window.fullScreenPhase = .fullScreen
        window.level = .floating
        controller.debugWholeScreen(tab)

        let row = SpaceStateTrace.windowRow(window, controller: controller)
        #expect(row["windowNumber"] as? Int == window.windowNumber)
        #expect(row["class"] as? String == NSStringFromClass(type(of: window)))
        #expect(row["kind"] as? String == "browser")
        #expect(row["frame"] as? String == NSStringFromRect(window.frame))
        #expect(row["isOnActiveSpace"] as? Bool == window.isOnActiveSpace)
        #expect(row["isVisible"] as? Bool == window.isVisible)
        #expect(row["isKeyWindow"] as? Bool == window.isKeyWindow)
        #expect(row["isMainWindow"] as? Bool == window.isMainWindow)
        #expect(row["level"] as? Int == window.level.rawValue)
        #expect(row["hidesOnDeactivate"] as? Bool == window.hidesOnDeactivate)

        let styleNames = try #require(row["styleMask"] as? [String])
        #expect(styleNames.contains("titled"))
        #expect(row["styleMaskRaw"] as? UInt == window.styleMask.rawValue)
        let fullScreenNames = SpaceStateTrace.styleMaskNames([.titled, .fullScreen, .nonactivatingPanel])
        #expect(fullScreenNames.contains("titled"))
        #expect(fullScreenNames.contains("fullScreen"))
        #expect(fullScreenNames.contains("nonactivatingPanel"))

        let behaviorNames = try #require(row["collectionBehavior"] as? [String])
        #expect(behaviorNames.contains("fullScreenPrimary"))
        #expect(behaviorNames.contains("fullScreenAuxiliary"))
        #expect(behaviorNames.contains("canJoinAllSpaces"))
        #expect(row["collectionBehaviorRaw"] as? UInt == window.collectionBehavior.rawValue)

        #expect(row["fullScreenPhase"] as? String == "fullScreen")
        let page = try #require(row["pageFullScreenTab"] as? [String: Any])
        #expect(page["title"] as? String == "Trace Page")
        #expect(page["url"] as? String == tab.url?.absoluteString)
        #expect(page["selected"] as? Bool == true)
        #expect(page["inPageFullScreen"] as? Bool == tab.isInPageFullScreen)
    }

    @Test func panelRowIdentifiesPiPAndHasNoBrowserOnlyState() {
        let panel = TestPIPPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: [.titled],
                                 backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = .floating
        panel.hidesOnDeactivate = false
        #expect(PictureInPicture.isPanel(panel))

        let row = SpaceStateTrace.windowRow(panel, controller: nil)
        #expect(row["kind"] as? String == "pip")
        #expect(row["level"] as? Int == NSWindow.Level.floating.rawValue)
        #expect(row["hidesOnDeactivate"] as? Bool == false)
        let behaviorNames = row["collectionBehavior"] as? [String]
        #expect(behaviorNames?.contains("canJoinAllSpaces") == true)
        #expect(behaviorNames?.contains("fullScreenAuxiliary") == true)
        #expect(row["fullScreenPhase"] is NSNull)
        #expect(row["pageFullScreenTab"] is NSNull)
    }

    @Test func snapshotFiltersRelevantWindowsAndIncludesAppState() throws {
        let (controller, _, manager) = browserWindow()
        defer { manager.invalidate() }
        let window = try #require(controller.window as? BrowserWindow)
        defer { window.close() }
        let panel = TestPIPPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: [.titled],
                                 backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let plain = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled],
                            backing: .buffered, defer: true)
        plain.isReleasedWhenClosed = false
        defer { plain.close() }
        plain.collectionBehavior = []

        let snapshot = SpaceStateTrace.snapshot(reason: "unit", windows: [plain, panel, window], controllers: [controller])
        #expect(snapshot["schema"] as? Int == 1)
        #expect(snapshot["reason"] as? String == "unit")
        #expect(snapshot["time"] is String)
        let rows = try #require(snapshot["windows"] as? [[String: Any]])
        let classes = rows.compactMap { $0["class"] as? String }
        #expect(rows.count == 2)
        #expect(classes.contains(NSStringFromClass(type(of: window))))
        #expect(classes.contains(NSStringFromClass(type(of: panel))))
        #expect(!classes.contains(NSStringFromClass(type(of: plain))))
        let numbers = rows.compactMap { $0["windowNumber"] as? Int }
        #expect(numbers == numbers.sorted())

        let app = try #require(snapshot["app"] as? [String: Any])
        #expect(app["active"] as? Bool == NSApp.isActive)
        #expect(app["pid"] as? Int == Int(ProcessInfo.processInfo.processIdentifier))
        #expect(app["keyWindow"] as? Int == NSApp.keyWindow?.windowNumber ?? -1)
        #expect(app["mainWindow"] as? Int == NSApp.mainWindow?.windowNumber ?? -1)
    }

    @Test func writesNDJSONForStartEventsAndStop() throws {
        let path = temporaryPath()
        defer {
            SpaceStateTrace.stop()
            try? FileManager.default.removeItem(atPath: path)
        }
        SpaceStateTrace.stop()
        SpaceStateTrace.start(path: path)
        #expect(SpaceStateTrace.isRunning)
        SpaceStateTrace.record("marker")
        SpaceStateTrace.stop()
        #expect(!SpaceStateTrace.isRunning)

        let lines = try traceLines(path)
        #expect(lines.compactMap { $0["reason"] as? String } == ["start", "marker", "stop"])
        #expect(lines[0]["schema"] as? Int == 1)
        #expect(lines[0]["app"] is [String: Any])
        #expect(lines[0]["windows"] is [[String: Any]])
    }

    @Test func samplingSkipsUnchangedStateAndRecordsChanges() throws {
        let path = temporaryPath()
        defer {
            SpaceStateTrace.stop()
            try? FileManager.default.removeItem(atPath: path)
        }
        let (controller, _, manager) = browserWindow()
        defer { manager.invalidate() }
        let window = try #require(controller.window as? BrowserWindow)
        defer { window.close() }

        SpaceStateTrace.stop()
        SpaceStateTrace.start(path: path)
        SpaceStateTrace.tick()
        #expect(try traceReasons(path) == ["start"])

        window.level = .floating
        SpaceStateTrace.tick()
        let lines = try traceLines(path)
        #expect(lines.compactMap { $0["reason"] as? String } == ["start", "sample"])
        let rows = try #require(lines.last?["windows"] as? [[String: Any]])
        let row = rows.first { ($0["windowNumber"] as? Int) == window.windowNumber }
        #expect((row?["level"] as? NSNumber)?.intValue == NSWindow.Level.floating.rawValue)
        SpaceStateTrace.stop()
    }

    @Test func debugBridgeCommandStartsAndStopsTheTrace() throws {
        let path = temporaryPath()
        defer {
            SpaceStateTrace.stop()
            try? FileManager.default.removeItem(atPath: path)
        }
        SpaceStateTrace.stop()
        DebugBridge.run("spacetrace \(path)")
        #expect(SpaceStateTrace.isRunning)
        DebugBridge.run("spacetrace off")
        #expect(!SpaceStateTrace.isRunning)
        #expect(try traceReasons(path) == ["start", "stop"])
    }

    @Test func fullScreenChangesRecordTheirPhaseEvents() throws {
        let path = temporaryPath()
        defer {
            SpaceStateTrace.stop()
            try? FileManager.default.removeItem(atPath: path)
        }
        let (controller, _, manager) = browserWindow()
        defer { manager.invalidate() }
        let window = try #require(controller.window as? BrowserWindow)
        defer { window.close() }

        SpaceStateTrace.stop()
        SpaceStateTrace.start(path: path)
        controller.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification, object: window))
        controller.windowDidEnterFullScreen(Notification(name: NSWindow.didEnterFullScreenNotification, object: window))
        controller.windowWillExitFullScreen(Notification(name: NSWindow.willExitFullScreenNotification, object: window))
        controller.windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification, object: window))
        controller.windowDidFailToEnterFullScreen(window)
        controller.windowDidFailToExitFullScreen(window)
        SpaceStateTrace.stop()

        #expect(try traceReasons(path) == [
            "start",
            "fullScreenWillEnter",
            "fullScreenDidEnter",
            "fullScreenWillExit",
            "fullScreenDidExit",
            "fullScreenDidFailToEnter",
            "fullScreenDidFailToExit",
            "stop",
        ])
    }

    @Test func activeSpaceChangeRecordsNowAndAfterDelays() async throws {
        let path = temporaryPath()
        defer {
            SpaceStateTrace.stop()
            try? FileManager.default.removeItem(atPath: path)
        }
        SpaceStateTrace.stop()
        SpaceStateTrace.start(path: path)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(try traceReasons(path).contains("activeSpaceDidChange"))

        let totalDelay = (SpaceStateTrace.followUpDelays.max() ?? 0) + 0.4
        try await Task.sleep(for: .milliseconds(Int(totalDelay * 1000)))
        let reasons = try traceReasons(path)
        for delay in SpaceStateTrace.followUpDelays {
            #expect(reasons.contains("activeSpaceDidChange+\(delay)s"))
        }
    }
}
#endif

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

