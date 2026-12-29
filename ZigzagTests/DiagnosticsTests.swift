import AppKit
import Testing
import os
@testable import Zigzag

/// The diagnostics record names sites, never addresses or anything personal a page's error might quote.
struct DiagnosticsTests {
    @Test func addressesShrinkToTheirSite() {
        let text = Diagnostics.clean("Failed to fetch https://login.example.com/oauth?token=secret#frag from page")
        #expect(text == "Failed to fetch login.example.com from page")
        #expect(!Diagnostics.clean("see http://a.b/c?d=e").contains("d=e"))
    }

    @Test func emailsAreHidden() {
        #expect(Diagnostics.clean("No account for sam@example.com") == "No account for (email)")
    }

    @Test func longTextIsCut() {
        let text = Diagnostics.clean(String(repeating: "x", count: 500))
        #expect(text.count == 201)
        #expect(text.hasSuffix("…"))
    }

    @Test func linesAreOne() {
        #expect(!Diagnostics.clean("one\ntwo").contains("\n"))
    }

    /// A private window's event keeps only its error code: the text could name the site.
    @Test func privateWindowsKeepOnlyTheCode() {
        let kind = "Test private \(UUID().uuidString)"
        let started = Date()
        defer { Diagnostics.forget(since: started) }
        Diagnostics.note(kind, site: "bank.example", "This server could be pretending to be “bank.example” (NSURLErrorDomain -1202)", isPrivate: true)
        let event = Diagnostics.events.last { $0.kind == kind }
        #expect(event?.site == nil)
        #expect(event?.detail == "(NSURLErrorDomain -1202)")
    }

    /// Something that keeps happening on one site: the latest are kept, not the first.
    @Test func theLatestOfARepeatedProblemAreKept() {
        let kind = "Test repeated \(UUID().uuidString)", started = Date()
        defer { Diagnostics.forget(since: started) }
        for i in 1...23 { Diagnostics.note(kind, site: "a.example", "n\(i)") }
        Diagnostics.note(kind, site: "b.example", "other")
        let kept = Diagnostics.events.filter { $0.kind == kind }
        #expect(kept.filter { $0.site == "a.example" }.map(\.detail) == (4...23).map { "n\($0)" })
        #expect(kept.last?.site == "b.example")
    }

    /// What's noted before the last run's events are read, as damaged history is, stays after them.
    @Test func whatWasNotedEarlyInLaunchStays() {
        func event(_ kind: String) -> Diagnostics.Event { .init(date: Date(), kind: kind, site: nil, detail: nil) }
        let previous = (0..<300).map { event("p\($0)") }
        let all = Diagnostics.joined(previous, [event("started")], [event("early")])
        #expect(all.count == 300)
        #expect(all.suffix(3).map(\.kind) == ["p299", "started", "early"])
    }

    /// A report names sites too: clearing history takes the one written since, or any when everything goes.
    @Test func clearingHistoryTakesTheReport() throws {
        let report = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-report-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: report) }
        try Data("a".utf8).write(to: report)
        ProblemReport.forget(since: Date().addingTimeInterval(60), at: report)
        #expect(FileManager.default.fileExists(atPath: report.path))
        ProblemReport.forget(since: Date().addingTimeInterval(-3600), at: report)
        #expect(!FileManager.default.fileExists(atPath: report.path))
        try Data("a".utf8).write(to: report)
        ProblemReport.forget(since: nil, at: report)
        #expect(!FileManager.default.fileExists(atPath: report.path))
    }

    @Test func errorsNameTheirCode() {
        let error = NSError(domain: NSURLErrorDomain, code: -1200, userInfo: [NSLocalizedDescriptionKey: "Secure connection failed"])
        #expect(Diagnostics.describe(error) == "Secure connection failed (NSURLErrorDomain -1200)")
    }
}

/// What Zigzag coming forward leaves in the problem report (#1015, #1033).
@MainActor struct ComingForwardTests {
    @Test func aNoteSaysWhatAskedAndWhatWasOut() {
        let unasked = ComingForward.Moment(asked: nil, click: 12.34, key: 0.52, desktop: 0.31, edge: nil, out: ["Picture in Picture"])
        #expect(ComingForward.detail("a full screen window", unasked)
            == "a full screen window; nothing in Zigzag asked; last click 12.3 s, key 0.5 s; desktop changed 0.3 s before; on every desktop: Picture in Picture")
        let asked = ComingForward.Moment(asked: ("an extension", 0.1), click: 1, key: 9, desktop: nil, edge: 0, out: [])
        #expect(ComingForward.detail("Zigzag", asked)
            == "Zigzag; asked by an extension 0.1 s before; last click 1.0 s, key 9.0 s; edge sidebar out 0.0 s before")
    }

    @Test func onlyWindowsOnEveryDesktopAreNamed() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        #expect(ComingForward.floating(window) == nil)
        window.collectionBehavior = [.canJoinAllSpaces]
        #expect(ComingForward.floating(window) == "a window on top")
        #expect(ComingForward.floating(MiniPlayerPanel()) == "mini player")
    }
}

/// An exception AppKit caught after it left a Swift job: test builds crash on it, the app notes it. Left to AppKit,
/// it leaves the concurrency runtime pointing at the job's freed frame, where a later isolated deinit crashed.
@MainActor
struct SwallowedExceptionTests {
    /// Keeps the frames its isolated deinit ran in.
    private final class Recorder {
        static var frames: [String] = []
        isolated deinit { Self.frames = Thread.callStackSymbols }
    }

    /// The frames of an isolated deinit run as a job: let go of off the main thread, it hops back as one.
    private func framesInADeinitJob() async throws -> [String] {
        Recorder.frames = []
        nonisolated(unsafe) var recorder: Recorder? = Recorder()
        DispatchQueue.global().async { recorder = nil }
        let end = Date().addingTimeInterval(5)
        while Recorder.frames.isEmpty, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        return try #require(Recorder.frames.isEmpty ? nil : Recorder.frames)
    }

    /// The frames of a main queue block, where AppKit catches: outside any job.
    private func framesOutsideAJob() async -> [String] {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume(returning: Thread.callStackSymbols) } }
    }

    @Test func thrownInADeinitJobAndCaughtOutsideItCrashesTestBuilds() async throws {
        let thrownAt = try await framesInADeinitJob()
        let action = ZigzagApplication.jobException(name: "NSGenericException", reason: "gone", thrownAt: thrownAt,
                                                    caughtAt: await framesOutsideAJob(), crashes: true)
        guard case .crash(let message)? = action else { Issue.record("not a crash: \(String(describing: action))"); return }
        #expect(message.hasPrefix("Exception thrown out of a Swift job: NSGenericException: gone\n"))
        #expect(message.contains("swift_job_run"))
    }

    /// A throw in async code, a Task's or a test's: its frames end in the task's completeTask, never swift_job_run.
    @Test func thrownInAsyncCodeAndCaughtOutsideItCrashesTestBuilds() async throws {
        let thrown = try #require(catchingException {
            NSException(name: .genericException, reason: "gone", userInfo: nil).raise()
        })
        let action = ZigzagApplication.jobException(name: "NSGenericException", reason: "gone", thrownAt: thrown.callStackSymbols,
                                                    caughtAt: await framesOutsideAJob(), crashes: true)
        guard case .crash(let message)? = action else { Issue.record("not a crash: \(String(describing: action))"); return }
        #expect(message.hasPrefix("Exception thrown out of a Swift job: NSGenericException: gone\n"))
    }

    @Test func theAppNotesItForReportAProblem() async throws {
        let thrownAt = try await framesInADeinitJob()
        let action = ZigzagApplication.jobException(name: "NSGenericException", reason: "gone", thrownAt: thrownAt,
                                                    caughtAt: await framesOutsideAJob(), crashes: false)
        guard case .note(let kind, let detail)? = action else { Issue.record("not a note: \(String(describing: action))"); return }
        #expect(kind == "Exception thrown out of a Swift job")
        #expect(detail.hasPrefix("NSGenericException: gone | "))
        #expect(detail.components(separatedBy: " | ").count == 9)
    }

    @Test func caughtWhereItWasThrownIsLeftToAppKit() async throws {
        let here = Thread.callStackSymbols
        #expect(ZigzagApplication.jobException(name: "N", reason: nil, thrownAt: here, caughtAt: here, crashes: true) == nil)
        let inJob = try await framesInADeinitJob()
        #expect(ZigzagApplication.jobException(name: "N", reason: nil, thrownAt: inJob, caughtAt: inJob, crashes: true) == nil)
        #expect(ZigzagApplication.jobException(name: "N", reason: nil, thrownAt: [], caughtAt: inJob, crashes: false) == nil)
    }
}

/// An exception thrown inside a Swift job is logged where it was thrown in debug builds: caught outside the job, it
/// crashes later and far away (#695).
@MainActor
struct ThrowInSwiftJobLogTests {
    /// Throws and catches in its isolated deinit, which runs as a job when let go of off the main thread.
    private final class Thrower {
        static var caught: NSException?
        isolated deinit {
            Self.caught = catchingException {
                NSException(name: .genericException, reason: "named where thrown", userInfo: nil).raise()
            }
        }
    }

    @Test func aThrowInsideAJobIsNamed() async throws {
        Thrower.caught = nil
        nonisolated(unsafe) var thrower: Thrower? = Thrower()
        DispatchQueue.global().async { thrower = nil }
        let end = Date().addingTimeInterval(5)
        while Thrower.caught == nil, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(Thrower.caught != nil)
        #expect(lastThrowInSwiftJob() == "NSGenericException: named where thrown")
    }

    @Test func aThrowInAsyncCodeIsNamed() async throws {
        _ = catchingException { NSException(name: .genericException, reason: "named in async code", userInfo: nil).raise() }
        #expect(lastThrowInSwiftJob() == "NSGenericException: named in async code")
    }
}

/// A download macOS couldn't mark as from the web is in Report a Problem: without the mark, its first open isn't checked.
@MainActor struct QuarantineNoteTests {
    @Test func aFileThatCantBeMarkedIsNoted() {
        let started = Date()
        defer { Diagnostics.forget(since: started) }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("never-there-\(UUID().uuidString).zip")
        DownloadManager.markDownloaded(missing, from: URL(string: "https://example.com/a.zip"), page: nil, isPrivate: false)
        #expect(Diagnostics.events.contains { $0.kind == "Download not marked as from the web" && $0.date >= started })
    }
}

/// Report a Problem's ways to send it: GitHub sees only versions and the Mac's model, the address copies for any mail
/// app, and Show Report has a file to drag in.
@MainActor struct ReportChannelsTests {
    @Test func theGitHubIssueCarriesOnlyVersionsAndTheMac() throws {
        let url = ProblemReport.issueURL(version: "1.0.0 (300)", macOS: "26.1", model: "Mac16,7")
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.host == "github.com")
        #expect(parts.path == "/ZigaoWang/zigzag/issues/new")
        let items = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(Set(items.keys) == ["template", "title", "zigzag-version", "macos-version", "diagnostics"])
        #expect(items["template"] == "bug_report.yml")
        #expect(items["zigzag-version"] == "1.0.0 (300)")
        #expect(items["macos-version"] == "26.1")
        #expect(items["diagnostics"] == "Mac: Mac16,7")
    }

    @Test func theLiveGitHubIssueLeavesTheReportOut() async throws {
        let report = try #require(await ProblemReport.write())
        let text = try String(contentsOf: report, encoding: .utf8)
        let url = ProblemReport.issueURL.absoluteString.removingPercentEncoding ?? ""
        #expect(url.count < 400)
        for line in ["Open now", "Settings", "Extensions", "What happened recently", "Crashes and freezes", "Debug recording"] {
            #expect(text.contains(line))
            #expect(!url.contains(line))
        }
    }

    /// What decides whether sign-ins outlast a quit is in the report (#502).
    @Test func theReportSaysWhatQuittingKeeps() {
        #expect(ProblemReport.signInSettings(launch: .resume, clearing: []) == ["On launch: continue where you left off", "Cookies cleared on quit: off"])
        #expect(ProblemReport.signInSettings(launch: .fresh, clearing: [["dev.azure.com"], []])
            == ["On launch: open a new window", "Cookies cleared on quit: on, keeping dev.azure.com"])
        #expect(ProblemReport.signInSettings(launch: .resume, clearing: [[]]).last == "Cookies cleared on quit: on, no sites kept")
    }

    @Test func copyPutsTheAddressOnTheClipboard() {
        let board = NSPasteboard(name: .init("zigzag-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        ProblemReport.copyAddress(to: board)
        #expect(board.string(forType: .string) == "a+zigzag@zigao.wang")
    }

    @Test func showReportHasAFileToDrag() async throws {
        let report = try #require(await ProblemReport.write())
        #expect(report == ProblemReport.file)
        #expect(FileManager.default.fileExists(atPath: report.path))
        #expect(try String(contentsOf: report, encoding: .utf8).hasPrefix("Zigzag problem report\n"))
    }

    @Test func aMailHandlerThatOpensWebPagesIsABrowser() {
        let chrome = URL(fileURLWithPath: "/Applications/Google Chrome.app"), mail = URL(fileURLWithPath: "/System/Applications/Mail.app")
        #expect(ProblemReport.isBrowser(chrome, browsers: [chrome, URL(fileURLWithPath: "/Applications/Safari.app")]))
        #expect(!ProblemReport.isBrowser(mail, browsers: [chrome]))
        #expect(!ProblemReport.isBrowser(nil, browsers: [chrome]))
    }

    @Test func helpHasDebugRecordingBesideReportAProblemAndNamesStopState() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        let help = try #require(MainMenu.build().items.last?.submenu)
        let report = try #require(help.items.firstIndex { $0.action == #selector(BrowserWindowController.reportProblem(_:)) })
        let index = try #require(help.items.firstIndex { $0.action == #selector(AppDelegate.startDebugRecording(_:)) })
        #expect(index == report + 1)
        let item = help.items[index]
        #expect(item.title == "Start Debug Recording (10 Seconds)")
        #expect(item.keyEquivalent == "")
        #expect(help.items[index + 1].isSeparatorItem)
        #expect(!DebugRecording.shared.isRecording)
        #expect(delegate.validateMenuItem(item))
        #expect(item.title == AppDelegate.startDebugRecordingTitle)
        #expect(AppDelegate.startDebugRecordingTitle == "Start Debug Recording (10 Seconds)")
        #expect(AppDelegate.stopDebugRecordingTitle == "Stop Debug Recording")
        AppDelegate.updateDebugRecordingItem(item, isRecording: true)
        #expect(item.title == AppDelegate.stopDebugRecordingTitle)
        #expect(item.action == #selector(AppDelegate.stopDebugRecording(_:)))
        #expect(delegate.validateMenuItem(item))
        #expect(item.title == AppDelegate.startDebugRecordingTitle)
        #expect(item.action == #selector(AppDelegate.startDebugRecording(_:)))
    }

    @Test func stopInAnOpenHelpMenuCannotRestartAnExpiredRecording() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        let item = NSMenuItem()
        AppDelegate.updateDebugRecordingItem(item, isRecording: true)
        // The deadline passed after validation. Dispatch the Stop that is still on screen.
        try #require(!DebugRecording.shared.isRecording)
        try #require(item.action == #selector(AppDelegate.stopDebugRecording(_:)))
        let action = try #require(item.action)
        #expect(NSApp.sendAction(action, to: delegate, from: item))
        #expect(!DebugRecording.shared.isRecording)
    }

    @Test func debugRecordingMetadataNamesOnlyTimeDurationAndSize() {
        #expect(ProblemReport.debugRecordingMetadata(nil) == "\nDebug recording: none\n")
        let metadata = DebugRecording.Metadata(url: URL(fileURLWithPath: "/tmp/secret-trace.txt"),
                                               date: Date(timeIntervalSince1970: 1_700_000_000),
                                               duration: 10, size: 2048)
        let line = ProblemReport.debugRecordingMetadata(metadata)
        #expect(line == "\nDebug recording: \(metadata.summary)\n")
        #expect(line.contains("10.0 s"))
        #expect(line.contains("2.0 KB"))
        #expect(!line.contains("secret-trace"))
        #expect(!line.contains("Recording Zigzag diagnostics"))
    }

    @Test func reportSheetRowShowsTheLatestRecordingSummary() throws {
        let metadata = DebugRecording.Metadata(url: URL(fileURLWithPath: "/tmp/recording.txt"),
                                               date: Date(timeIntervalSince1970: 1_700_000_000),
                                               duration: 10, size: 2048)
        let row = try #require(ProblemReport.debugRecordingRow(metadata))
        #expect(row.accessibilityLabel() == "Show Debug Recording in Finder")
        #expect(row.accessibilityHelp() == metadata.summary)
        #expect(row.onClick != nil)
        #expect(ProblemReport.debugRecordingRow(nil) == nil)
    }

    @Test func emailIncludesOnlyTheReportAndExistingCrashFiles() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-attach-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let report = base.appendingPathComponent("report.txt")
        let crashA = base.appendingPathComponent("a.json")
        let missing = base.appendingPathComponent("missing.json")
        let crashB = base.appendingPathComponent("b.json")
        for url in [report, crashA, crashB] { try Data("x".utf8).write(to: url) }
        #expect(ProblemReport.emailAttachments(report: report, crashes: [crashA, missing, crashB]) == [report, crashA, crashB])
        #expect(ProblemReport.emailAttachments(report: report, crashes: []) == [report])
        let neverReport = base.appendingPathComponent("never.txt")
        #expect(ProblemReport.emailAttachments(report: neverReport, crashes: [missing]) == [neverReport])
    }

    @Test func helpHasZigzagOnGitHub() throws {
        let help = try #require(MainMenu.build().items.last?.submenu)
        let report = try #require(help.items.firstIndex { $0.action == #selector(BrowserWindowController.reportProblem(_:)) })
        let index = try #require(help.items.firstIndex { $0.action == #selector(AppDelegate.showSourceCode(_:)) })
        let item = help.items[index]
        #expect(index > report)
        #expect(item.title == "Zigzag on GitHub")
        #expect(Feedback.repoURL.absoluteString == "https://github.com/ZigaoWang/zigzag")
    }

    @Test func aboutSaysStarOnGitHubBesideSourceCode() {
        let rows = AboutWindowController.debugRows()
        #expect(rows.contains { $0.0 == "Source Code" && $0.1 == "Star on GitHub" })
    }
}

/// Events.json is rewritten at most once per window while events keep coming, and at once on quit.
struct DiagnosticsSaveTests {
    /// Notes and the writes they cause, against a file in a temp folder.
    nonisolated private final class Record: Sendable {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("Events.json")
        private let state = OSAllocatedUnfairLock(initialState: (notes: 0, writes: 0))
        var writes: Int { state.withLock { $0.writes } }
        func note() { state.withLock { $0.notes += 1 } }
        func write() {
            let notes = state.withLock { s -> Int in s.writes += 1; return s.notes }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("\(notes)".utf8).write(to: file, options: .atomic)
        }
        var saved: String? { (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } }
        func cleanUp() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    @Test func theAppSavesEvery30Seconds() {
        #expect(Diagnostics.saveEvery == 30)
    }

    /// 100 notes over two windows (a minute at 30 s) write the file at most twice, ending with all of them.
    @Test func aBurstWritesAtMostTwice() async throws {
        let record = Record()
        defer { record.cleanUp() }
        let saver = CoalescedWrite(interval: 1, queue: DispatchQueue(label: "test.diagnostics.save")) { record.write() }
        let start = ContinuousClock.now
        for _ in 0..<100 {
            record.note()
            saver.changed()
            try await Task.sleep(for: .milliseconds(12))
        }
        #expect(ContinuousClock.now - start < .seconds(2))
        try await Task.sleep(until: start + .seconds(3.2))
        #expect((1...2).contains(record.writes))
        #expect(record.saved == "100")
    }

    @Test func quittingWritesAtOnce() async throws {
        let record = Record()
        defer { record.cleanUp() }
        let saver = CoalescedWrite(interval: 1, queue: DispatchQueue(label: "test.diagnostics.quit")) { record.write() }
        record.note()
        saver.changed()
        saver.flush()
        #expect(record.writes == 1)
        #expect(record.saved == "1")
        // The scheduled write finds nothing new and skips.
        try await Task.sleep(for: .seconds(1.5))
        #expect(record.writes == 1)
    }

    /// A freeze is on disk as soon as the queue runs, not 30 s later; an ordinary note still waits.
    @Test func aFreezeIsWrittenAtOnceAndAnErrorWaits() {
        let record = Record()
        defer { record.cleanUp() }
        let queue = DispatchQueue(label: "test.diagnostics.freeze")
        let saver = CoalescedWrite(interval: 30, queue: queue) { record.write() }
        record.note()
        Diagnostics.save("Page is slow to load", with: saver)
        queue.sync {}
        #expect(record.writes == 0)
        record.note()
        Diagnostics.save("Zigzag froze", with: saver)
        queue.sync {}
        #expect(record.writes == 1)
        #expect(record.saved == "2")
        #expect(Diagnostics.savedAtOnce.contains("Page stopped"))
        #expect(!Diagnostics.savedAtOnce.contains("Zigzag stalled"))
    }

    @Test func aReportRightAfterANoteIncludesIt() {
        let kind = "Test report \(UUID().uuidString)"
        let started = Date()
        defer { Diagnostics.forget(since: started) }
        Diagnostics.note(kind)
        #expect(ProblemReport.recent.contains(kind))
    }
}
