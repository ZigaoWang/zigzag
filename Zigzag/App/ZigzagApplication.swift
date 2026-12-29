import AppKit

/// Zigzag's application object. In Debug builds, the test host and a test copy started with `ZIGZAG_STAY_BEHIND=1`
/// never bring themselves forward, so a test run doesn't take the screen or the keyboard from whatever you're doing.
final class ZigzagApplication: NSApplication {
    /// One that left a Swift job leaves the runtime pointing at the job's freed frame, which a later deinit crashes on.
    /// Nonisolated: the main actor check itself reads that freed frame.
    nonisolated override func reportException(_ exception: NSException) {
        switch Self.jobException(name: exception.name.rawValue, reason: exception.reason, thrownAt: exception.callStackSymbols,
                                 caughtAt: Thread.callStackSymbols, crashes: Self.crashesOnJobExceptions) {
        case .crash(let message): fatalError(message)
        case .note(let kind, let detail): Diagnostics.note(kind, detail, limit: 1000)
        case nil: break
        }
        typealias Report = @convention(c) (NSApplication, Selector, NSException) -> Void
        let selector = #selector(NSApplication.reportException(_:))
        unsafeBitCast(class_getMethodImplementation(NSApplication.self, selector), to: Report.self)(self, selector, exception)
    }

    override func finishLaunching() {
        super.finishLaunching()
        #if DEBUG
        logThrowsInSwiftJobs()
        #endif
    }

    /// Whether a Swift job ran between the throw and the catch.
    nonisolated static func leftASwiftJob(thrownAt: [String], caughtAt: [String]) -> Bool {
        func jobs(_ frames: [String]) -> Int { frames.count(where: isSwiftJobFrame) }
        return jobs(thrownAt) > jobs(caughtAt)
    }

    /// A job's frame: a synchronous one runs under swift_job_run; an async one's stack ends in its task's completeTask.
    nonisolated static func isSwiftJobFrame(_ frame: String) -> Bool {
        frame.contains("swift_job_run") || frame.contains("completeTask")
    }

    /// Tests and test copies crash on one, so the throw is named; the app notes it for Report a Problem.
    #if DEBUG
    nonisolated static let crashesOnJobExceptions = true
    #else
    nonisolated static let crashesOnJobExceptions = false
    #endif

    nonisolated enum JobException: Equatable {
        case crash(String)
        case note(kind: String, detail: String)
    }

    /// What to do with an exception AppKit caught: nothing unless it left a Swift job.
    nonisolated static func jobException(name: String, reason: String?, thrownAt: [String], caughtAt: [String],
                                         crashes: Bool) -> JobException? {
        guard leftASwiftJob(thrownAt: thrownAt, caughtAt: caughtAt) else { return nil }
        let kind = "Exception thrown out of a Swift job", what = "\(name): \(reason ?? "")"
        if crashes { return .crash((["\(kind): \(what)"] + thrownAt).joined(separator: "\n")) }
        let top = thrownAt.prefix(8).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return .note(kind: kind, detail: ([what] + top).joined(separator: " | "))
    }

    /// A key an AI app pressed in a page (press_key) that the page didn't take comes back here from WebKit on its
    /// way to the menus, as keys do. It stops here: it never runs a Zigzag shortcut or reaches anything but the page.
    override func sendEvent(_ event: NSEvent) {
        #if DEBUG
        if Self.drainsEachEvent { autoreleasepool { send(event) }; return }
        #endif
        send(event)
    }

    private func send(_ event: NSEvent) {
        if MCPKeyDelivery.stopsOnTheWayBack(event) { return }
        // Coarse input shape only: never a key character, keycode or typed text.
        DebugInput.observe(event)
        // Your own clicks and keys, for a page's pop-up that WebKit didn't count as clicked.
        PopupNotice.noteInput(event)
        if PageDialogSheet.takesViewerEscape(event) { return }
        // A finger's click beside a small control is that control's.
        super.sendEvent(TouchRetarget.shared.adjust(event))
    }

    /// Records the action's selector name (sanitized, never typed text) while a debug recording runs: menu items,
    /// shortcuts and controls all arrive here.
    override func sendAction(_ action: Selector, to target: Any?, from sender: Any?) -> Bool {
        if DebugRecording.isRecording(), let name = DebugTrace.sanitizeActionName(NSStringFromSelector(action)) {
            DebugRecording.record(.action, name)
        }
        return super.sendAction(action, to: target, from: sender)
    }

    #if DEBUG
    /// The test host: XCTest waits for the tests by pumping events with no pool of its own, and AppKit autoreleases
    /// every window as it reads them for each event, so closed windows stayed alive for the whole run.
    private static let drainsEachEvent = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode,
                            dequeue deqFlag: Bool) -> NSEvent? {
        guard Self.drainsEachEvent else { return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: deqFlag) }
        return autoreleasepool { super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: deqFlag) }
    }
    #endif

    #if DEBUG
    static let staysBehind = ProcessInfo.processInfo.environment["ZIGZAG_STAY_BEHIND"] == "1"
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #else
    static let staysBehind = false
    #endif

    /// A panel that doesn't bring Zigzag forward still takes the keyboard when made key: staying behind, it only does
    /// once Zigzag is the app in front.
    static var panelMayTakeKeyboard: Bool { panelMayTakeKeyboard(staysBehind: staysBehind, isActive: NSApp.isActive) }

    nonisolated static func panelMayTakeKeyboard(staysBehind: Bool, isActive: Bool) -> Bool { !staysBehind || isActive }

    /// Running for AI apps alone, Zigzag never comes forward until you open it.
    override func activate() {
        guard !Self.staysBehind, !Headless.isBackgroundOnly else { return }
        ComingForward.asksForApp()
        super.activate()
    }

    override func activate(ignoringOtherApps flag: Bool) {
        guard !Self.staysBehind, !Headless.isBackgroundOnly else { return }
        ComingForward.asksForApp()
        super.activate(ignoringOtherApps: flag)
    }
}
