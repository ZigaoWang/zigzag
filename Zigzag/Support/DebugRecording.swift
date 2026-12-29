import AppKit
import Foundation
import os
import WebKit

nonisolated protocol DebugDeadlineScheduling: Sendable {
    /// Schedules `work` off the main thread after `delay` seconds. The returned closure cancels it.
    func schedule(after delay: TimeInterval, _ work: @escaping @Sendable () -> Void) -> @Sendable () -> Void
}

/// Schedules a recording's deadline on a background queue: a stalled main thread can neither run the timer late nor
/// extend how much is recorded.
nonisolated final class DispatchDeadlineScheduler: DebugDeadlineScheduling, @unchecked Sendable {
    private let queue: DispatchQueue

    init(queue: DispatchQueue = DispatchQueue(label: "app.zigzag.debug-recording.deadline", qos: .userInitiated)) {
        self.queue = queue
    }

    func schedule(after delay: TimeInterval, _ work: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        let flag = DeadlineFlag()
        queue.asyncAfter(deadline: .now() + max(0, delay)) {
            guard flag.claim() else { return }
            work()
        }
        return { flag.cancel() }
    }
}

private nonisolated final class DeadlineFlag: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    func claim() -> Bool {
        state.withLock { stopped in
            guard !stopped else { return false }
            stopped = true
            return true
        }
    }

    func cancel() { state.withLock { $0 = true } }
}

private nonisolated final class DeadlineCancelBox: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: Optional<@Sendable () -> Void>.none)

    func set(_ cancel: @escaping @Sendable () -> Void) {
        let old = state.withLock { old -> (@Sendable () -> Void)? in
            defer { old = cancel }
            return old
        }
        old?()
    }

    func cancel() {
        let cancel = state.withLock { c -> (@Sendable () -> Void)? in
            defer { c = nil }
            return c
        }
        cancel?()
    }
}

/// Help › Start Debug Recording: a 10-second live diagnostics capture that stays in memory until Stop, then writes one
/// owner-only plain-text file off the main thread under Diagnostics/Debug Recordings. Nothing leaves the Mac unless
/// the person attaches it, and nothing is written while recording, so quitting or crashing mid-capture leaves no file.
nonisolated final class DebugRecording: @unchecked Sendable {
    typealias StartHandler = @MainActor @Sendable () -> Void
    typealias StopHandler = @MainActor @Sendable (Outcome) -> Void

    enum Outcome: Sendable {
        case saved(Metadata)
        case discarded
        case failed
    }

    static let defaultDuration: TimeInterval = 10
    static let maxRecordings = 3
    static let keepFor: TimeInterval = 7 * 24 * 60 * 60

    struct Metadata: Equatable, Sendable {
        let url: URL
        let date: Date
        let duration: TimeInterval
        let size: Int

        func isCurrent(at now: Date) -> Bool {
            date >= now.addingTimeInterval(-DebugRecording.keepFor)
        }

        /// A report sheet may stay open while a recording expires or is cleared.
        func canReveal(at now: Date) -> Bool {
            guard isCurrent(at: now) else { return false }
            let file = URL(fileURLWithPath: url.path)
            return DebugRecording.isRecordingDirectory(file.deletingLastPathComponent())
                && DebugRecording.regularFileSize(file) == size
        }

        @MainActor func reveal() {
            guard DebugRecording.shared.canShowInFinder(self) else { AlertSound.beep(); return }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }

        var durationText: String {
            String(format: "%.1f s", locale: Locale(identifier: "en_US_POSIX"), max(0, duration))
        }

        var sizeText: String {
            if size < 1024 { return "\(size) bytes" }
            let kb = Double(size) / 1024
            if kb < 1024 { return String(format: "%.1f KB", locale: Locale(identifier: "en_US_POSIX"), kb) }
            return String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), kb / 1024)
        }

        var summary: String {
            "\(date.formatted(date: .abbreviated, time: .shortened)) · \(durationText) · \(sizeText)"
        }
    }

    private struct Active {
        let id: UUID
        let historyGeneration: UInt64
        let recorder: DebugTrace.Recorder
        let startedMonotonic: TimeInterval
        let startedWall: Date
        let deadlineAt: TimeInterval
        let duration: TimeInterval
        let cancel: DeadlineCancelBox
    }

    private struct State {
        var active: Active?
        var historyGeneration: UInt64 = 0
        var pendingClears: [DateInterval] = []
    }

    // Separate from the recordings folder, which may itself be unreadable or locked.
    private let clearKey: String
    private let base: URL
    private let duration: TimeInterval
    private let limits: DebugTrace.Limits
    private let monotonic: @Sendable () -> TimeInterval
    private let wall: @Sendable () -> Date
    private let scheduler: DebugDeadlineScheduling
    private let writeQueue: DispatchQueue
    private let onStart: StartHandler?
    private let onStop: StopHandler?
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(base: URL = CrashReports.folder,
         duration: TimeInterval = DebugRecording.defaultDuration,
         limits: DebugTrace.Limits = .default,
         monotonic: @escaping @Sendable () -> TimeInterval = { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 },
         wall: @escaping @Sendable () -> Date = { Date() },
         scheduler: DebugDeadlineScheduling = DispatchDeadlineScheduler(),
         writeQueue: DispatchQueue = DispatchQueue(label: "app.zigzag.debug-recording.write", qos: .utility),
         onStart: StartHandler? = nil,
         onStop: StopHandler? = nil) {
        self.base = base
        clearKey = "DebugRecording.pendingClear." + base.standardizedFileURL.path
        self.duration = max(0, duration)
        self.limits = limits
        self.monotonic = monotonic
        self.wall = wall
        self.scheduler = scheduler
        self.writeQueue = writeQueue
        self.onStart = onStart
        self.onStop = onStop
        if let ranges = CFPreferencesCopyAppValue(clearKey as CFString, kCFPreferencesCurrentApplication) as? [[Date]] {
            state.withLock { s in
                for pair in ranges where pair.count == 2 && pair[0] <= pair[1] {
                    s.pendingClears.append(DateInterval(start: pair[0], end: pair[1]))
                }
            }
        }
    }

    /// The app's one recorder. Its deadline is the fixed 10 seconds; the HUD and toast present its state on the main
    /// thread without the capture path touching either.
    private static let appRecorder: DebugRecording = {
        DebugRecording(base: CrashReports.folder, duration: defaultDuration,
                       onStart: { DebugRecordingPresenter.started() },
                       onStop: { DebugRecordingPresenter.finished($0) })
    }()

    #if DEBUG
    // Exercise real recording hooks without showing a HUD or touching other recordings.
    @TaskLocal static var shared = appRecorder
    #else
    static let shared = appRecorder
    #endif

    /// Where recordings live under a base folder (the Diagnostics folder, or a test's own): no disk access.
    nonisolated static func folder(in base: URL = CrashReports.folder) -> URL {
        base.appendingPathComponent("Debug Recordings", isDirectory: true)
    }

    nonisolated static var folder: URL { folder(in: CrashReports.folder) }

    nonisolated static func isRecording() -> Bool { shared.isRecording }

    var isRecording: Bool { state.withLock { $0.active != nil } }

    /// Adds one allowlisted event when a recording is running; a no-op otherwise. Capture stays in memory and takes
    /// the recorder's own lock, so hooks on the main thread never block on disk I/O.
    func record(_ kind: DebugTrace.Kind, _ detail: String? = nil, site: String? = nil, isPrivate: Bool = false) {
        let recorder = state.withLock { $0.active?.recorder }
        recorder?.record(kind, detail, site: site, isPrivate: isPrivate)
    }

    nonisolated static func record(_ kind: DebugTrace.Kind, _ detail: String? = nil, site: String? = nil, isPrivate: Bool = false) {
        shared.record(kind, detail, site: site, isPrivate: isPrivate)
    }

    /// Milliseconds left on the monotonic deadline, for the HUD's countdown (never a trace event).
    func remaining(at now: TimeInterval? = nil) -> TimeInterval {
        state.withLock { s in
            guard let active = s.active else { return 0 }
            return max(0, active.deadlineAt - (now ?? monotonic()))
        }
    }

    /// Starts immediately: no sheet, no disk access. Returns false while already recording.
    @discardableResult
    func start() -> Bool {
        let generation = state.withLock { $0.historyGeneration }
        let now = monotonic()
        let startedWall = wall()
        let id = UUID()
        let deadlineAt = now + duration
        let recorder = DebugTrace.Recorder(limits: limits, deadline: deadlineAt, monotonic: monotonic, wall: wall)
        let cancel = DeadlineCancelBox()
        let active = Active(id: id, historyGeneration: generation, recorder: recorder, startedMonotonic: now, startedWall: startedWall,
                            deadlineAt: deadlineAt, duration: duration, cancel: cancel)
        let accepted = state.withLock { s -> Bool in
            guard s.active == nil, s.historyGeneration == generation else { return false }
            s.active = active
            return true
        }
        guard accepted else { return false }
        let cancelDeadline = scheduler.schedule(after: duration) { [weak self] in
            self?.deadlineReached(id: id)
        }
        cancel.set(cancelDeadline)
        // A zero-length recording can finish inside schedule(); don't announce it after it's gone.
        if isRecording {
            deliverOnMain { [onStart] in onStart?() }
        }
        return true
    }

    /// Stops early, or at the deadline, and writes the recording off the main thread. Returns false when nothing was
    /// recording; `completion` (and `onStop`) runs on the main actor once the atomic write has finished.
    @discardableResult
    func stop(reason: DebugTrace.StopReason = .manual,
              completion: (@MainActor @Sendable (Metadata?) -> Void)? = nil) -> Bool {
        let now = monotonic()
        let stoppedWall = wall()
        let active = state.withLock { s -> Active? in
            guard let active = s.active else { return nil }
            s.active = nil
            return active
        }
        guard let active else { return false }
        active.cancel.cancel()
        let elapsed = min(max(0, now - active.startedMonotonic), active.duration)
        finish(active, reason: reason, duration: elapsed, stoppedWall: stoppedWall, completion: completion)
        return true
    }

    /// Quitting or cancelling: discard the in-memory trace and leave no file, partial or otherwise.
    func cancel(notify: Bool = true) {
        let active = state.withLock { s -> Active? in
            defer { s.active = nil }
            return s.active
        }
        guard let active else { return }
        active.cancel.cancel()
        if notify {
            deliverOnMain { [onStop] in onStop?(.discarded) }
        }
    }

    /// Recordings can name sites from any profile. A trace spanning the cutoff goes too.
    /// Invalidate pending saves before queuing removal behind any write already in progress.
    func forget(since date: Date?) {
        let now = wall()
        if let date, date > now { return }
        let active = state.withLock { s -> Active? in
            s.historyGeneration &+= 1
            // Keep separate requests separate. A retry must not erase a recording between them.
            // Clear All includes files dated ahead of a corrected clock. No new recording can be
            // written until retryClear succeeds. Timed clears keep their original millisecond cutoff.
            let end = date == nil ? Date.distantFuture : Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970 * 1000) / 1000)
            s.pendingClears.append(DateInterval(start: date ?? .distantPast, end: end))
            // UserDefaults change observers can wait for the main thread while it drains this queue at quit.
            let bounds = s.pendingClears.map { [$0.start, $0.end] }
            CFPreferencesSetAppValue(clearKey as CFString, bounds as CFArray, kCFPreferencesCurrentApplication)
            writeQueue.async { [self] in _ = retryClear() }
            defer { s.active = nil }
            return s.active
        }
        if let active {
            active.cancel.cancel()
            deliverOnMain { [onStop] in onStop?(.discarded) }
        }
    }

    /// On quit, let any pending history removals finish.
    func finishWriting() { writeQueue.sync {} }

    /// Only on the writer queue. A failed clear stays pending across launches, including when
    /// the folder could not be listed. A second clear during removal has its own queued retry.
    private func retryClear() -> Bool {
        let (generation, ranges) = state.withLock { ($0.historyGeneration, $0.pendingClears) }
        guard !ranges.isEmpty else { return true }
        guard CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication),
              Self.removeRecordings(in: Self.folder(in: base), during: ranges) else {
            Logger(subsystem: "wang.zigao.zigzag", category: "diagnostics").error("Debug recording removal is pending")
            return false
        }
        return state.withLock { s in
            guard s.historyGeneration == generation else { return false }
            CFPreferencesSetAppValue(clearKey as CFString, nil, kCFPreferencesCurrentApplication)
            s.pendingClears.removeAll()
            return true
        }
    }

    private static func removeRecordings(in folder: URL, during ranges: [DateInterval]) -> Bool {
        // Inspect and unlink relative to the same directory, without following links.
        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { return errno == ENOENT }
        guard let stream = fdopendir(directory) else { close(directory); return false }
        defer { closedir(stream) }
        var success = true
        while true {
            errno = 0
            guard let entry = readdir(stream) else { return success && errno == 0 }
            let count = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) { String(bytes: $0.prefix(count), encoding: .utf8) }
            guard let name else { continue }
            // The writer runs on this queue, so a partial file here is from an interrupted save.
            if !isTemporaryRecording(name) {
                guard let times = timestamps(name) else { continue }
                let trace = DateInterval(start: times.start, duration: times.duration)
                guard ranges.contains(where: { $0.intersects(trace) }) else { continue }
            }
            var info = stat()
            guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { success = false }
                continue
            }
            guard (info.st_mode & S_IFMT) == S_IFREG else { continue }
            if unlinkat(directory, name, 0) != 0 && errno != ENOENT { success = false }
        }
    }

    /// For tests: waits until the off-main write and main-actor completion are done.
    func stopAndWait(reason: DebugTrace.StopReason = .manual) async -> Metadata? {
        await withCheckedContinuation { continuation in
            let accepted = stop(reason: reason) { metadata in continuation.resume(returning: metadata) }
            if !accepted { continuation.resume(returning: nil) }
        }
    }

    private func deadlineReached(id: UUID) {
        let stoppedWall = wall()
        let active = state.withLock { s -> Active? in
            guard let active = s.active, active.id == id else { return nil }
            s.active = nil
            return active
        }
        guard let active else { return }
        active.cancel.cancel()
        // The recording ends at its deadline even if this queue was delayed: a stalled main thread cannot extend it.
        finish(active, reason: .deadline, duration: active.duration, stoppedWall: max(stoppedWall, active.startedWall.addingTimeInterval(active.duration)),
               completion: nil)
    }

    private func finish(_ active: Active, reason: DebugTrace.StopReason, duration: TimeInterval, stoppedWall: Date,
                        completion: (@MainActor @Sendable (Metadata?) -> Void)?) {
        let base = base
        let build = DebugTrace.build
        let onStop = onStop
        let generation = active.historyGeneration
        writeQueue.async { [state] in
            var metadata: Metadata?
            if self.retryClear(), state.withLock({ $0.historyGeneration == generation }) {
                let text = active.recorder.render(duration: duration, stopReason: reason, build: build)
                let folder = Self.folder(in: base)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                         attributes: [.posixPermissions: 0o700])
                metadata = try? Self.write(Data(text.utf8), folder: folder, startedWall: active.startedWall,
                                           duration: duration, now: stoppedWall)
                if metadata != nil { Self.prune(in: folder, now: stoppedWall) }
            }
            DispatchQueue.main.async { [metadata] in
                MainActor.assumeIsolated {
                    // Clearing history also invalidates a save already in progress.
                    guard state.withLock({ $0.historyGeneration == generation }) else {
                        onStop?(.discarded)
                        completion?(nil)
                        return
                    }
                    onStop?(metadata.map(Outcome.saved) ?? .failed)
                    completion?(metadata)
                }
            }
        }
    }

    private func deliverOnMain(_ body: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { body() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
        }
    }

    // MARK: - Storage

    /// Writes one recording atomically with owner-only permissions (0600) in an owner-only folder (0700). The temp
    /// file is hidden and is never the final name, so a crash can leave no partial recording.
    nonisolated static func write(_ data: Data, folder: URL, startedWall: Date, duration: TimeInterval,
                                  now: Date) throws -> Metadata {
        // Keep all writes relative to the same directory, even if its path changes during a save.
        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(directory) }
        let temp = ".debug-recording-\(UUID().uuidString).tmp"
        let fd = openat(directory, temp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            guard fchmod(directory, 0o700) == 0, fchmod(fd, 0o600) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
            }
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()

            let millis = max(0, Int((startedWall.timeIntervalSince1970 * 1000).rounded()))
            let durationMillis = max(0, Int((duration * 1000).rounded()))
            let stem = "debug-recording-\(millis)-\(durationMillis)"
            var name = "\(stem).txt"
            var suffix = 2
            while renameatx_np(directory, temp, directory, name, UInt32(RENAME_EXCL)) != 0 {
                guard errno == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                name = "\(stem)-\(suffix).txt"
                suffix += 1
            }
            return Metadata(url: folder.appendingPathComponent(name), date: startedWall, duration: duration, size: data.count)
        } catch {
            unlinkat(directory, temp, 0)
            throw error
        }
    }

    private static func isRecordingDirectory(_ folder: URL) -> Bool {
        guard let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private static func regularFileSize(_ file: URL) -> Int? {
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink == false else { return nil }
        return values.fileSize
    }

    /// Never follow links or recursively delete a folder that happens to look like a recording.
    private static func entries(in folder: URL) -> [URL] {
        guard isRecordingDirectory(folder) else { return [] }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        return (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
    }

    /// Share the writer's queue so cleanup cannot remove a file being saved.
    func pruneAtLaunch() {
        writeQueue.async { [self] in
            guard retryClear() else { return }
            Self.prune(in: Self.folder(in: base), now: wall())
        }
    }

    private static func isTemporaryRecording(_ name: String) -> Bool {
        let prefix = ".debug-recording-", suffix = ".tmp"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
        let id = name.dropFirst(prefix.count).dropLast(suffix.count)
        return UUID(uuidString: String(id)) != nil
    }

    /// Latest 3 recordings, and nothing older than 7 days. Also drops leftover hidden temp files from a crash mid-write.
    nonisolated static func prune(in folder: URL = DebugRecording.folder, now: Date = Date(),
                                  keep: Int = maxRecordings, maxAge: TimeInterval = keepFor) {
        let files = entries(in: folder)
        for file in files where isTemporaryRecording(file.lastPathComponent) {
            if regularFileSize(file) != nil { unlink(file.path) }
        }
        let recordings = files.compactMap { parse($0) }.sorted { $0.date > $1.date }
        let cutoff = now.addingTimeInterval(-maxAge)
        for (index, recording) in recordings.enumerated() where index >= keep || recording.date < cutoff {
            unlink(recording.url.path)
        }
    }

    /// Recordings still within the retention period, even if nothing new has been saved to trigger pruning.
    nonisolated static func recordings(in base: URL = CrashReports.folder, now: Date = Date()) -> [Metadata] {
        entries(in: folder(in: base)).compactMap(parse).filter { $0.isCurrent(at: now) }.sorted { $0.date > $1.date }
    }

    nonisolated static func latest(in base: URL = CrashReports.folder, now: Date = Date()) -> Metadata? {
        recordings(in: base, now: now).first
    }

    // A report may be opened, or a previous toast clicked, while a clear waits behind a save.
    // Never wait for the writer on the main thread. Also reject reads that raced with a clear.
    private func readIfCurrent<T>(_ read: () -> T?) -> T? {
        let generation = state.withLock { s in
            s.pendingClears.isEmpty ? s.historyGeneration : nil
        }
        guard let generation, let result = read() else { return nil }
        return state.withLock { $0.historyGeneration == generation } ? result : nil
    }

    func latestForReport() -> Metadata? {
        readIfCurrent { Self.latest(in: base, now: wall()) }
    }

    func canShowInFinder(_ metadata: Metadata) -> Bool {
        readIfCurrent { metadata.canReveal(at: wall()) } == true
    }

    private nonisolated static func parse(_ url: URL) -> Metadata? {
        guard let times = timestamps(url.lastPathComponent), let size = regularFileSize(url) else { return nil }
        return Metadata(url: url, date: times.start, duration: times.duration, size: size)
    }

    private static func timestamps(_ name: String) -> (start: Date, duration: TimeInterval)? {
        guard let regex = try? NSRegularExpression(pattern: #"^debug-recording-(\d+)-(\d+)(?:-\d+)?\.txt\z"#) else { return nil }
        let ns = name as NSString
        guard let match = regex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)),
              let millis = Int(ns.substring(with: match.range(at: 1))),
              let durationMillis = Int(ns.substring(with: match.range(at: 2))) else { return nil }
        return (Date(timeIntervalSince1970: Double(millis) / 1000), Double(durationMillis) / 1000)
    }
}

/// The UI side of a recording, on the main actor: HUD while recording, and a toast with Show in Finder and Report a
/// Problem… after it saves. Nothing is uploaded.
@MainActor
enum DebugRecordingPresenter {
    static func started() {
        DebugTraceHooks.install()
        DebugRecordingHUD.shared.show()
    }

    static func finished(_ outcome: DebugRecording.Outcome) {
        DebugRecordingHUD.shared.recordingFinished()
        guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
        let metadata: DebugRecording.Metadata
        switch outcome {
        case .discarded: return
        case .failed:
            Toast.show(String(localized: "Couldn’t save the debug recording", comment: "Toast when the debug recording could not be written to disk."),
                       symbol: "exclamationmark.triangle", duration: 8, closes: true, in: controller)
            return
        case .saved(let saved): metadata = saved
        }
        let show = (title: String(localized: "Show in Finder", comment: "Toast button after a debug recording saves: reveals the recording file in Finder."), run: {
            metadata.reveal()
        })
        let report = (title: String(localized: "Report a Problem…", comment: "Help menu item."), run: {
            ProblemReport.show(in: controller)
        })
        Toast.show(String(localized: "Debug recording saved", comment: "Toast after a 10-second debug recording stops and saves locally."),
                   symbol: "waveform.path.ecg", action: show, secondaryAction: report, duration: 8, in: controller)
    }
}

/// Coarse input shape for the live trace: event kind, a coarse target (page, sidebar, toolbar or window) and, for
/// scrolls, a small bucketed delta direction/size. Never a key character, keycode, typed or selected text, field
/// contents, page content or title.
@MainActor
enum DebugInput {
    /// Called for every real event on its way through Zigzag. A no-op unless a recording is running.
    static func observe(_ event: NSEvent) {
        guard DebugRecording.isRecording(), !MCPKeyDelivery.isAgentEvent(event) else { return }
        guard let name = eventName(event.type) else { return }
        let target = coarseTarget(of: event)
        var detail = "\(name) \(target)"
        switch event.type {
        case .scrollWheel:
            detail += " dy=\(bucket(event.scrollingDeltaY)) dx=\(bucket(event.scrollingDeltaX))"
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let count = min(max(event.clickCount, 1), 3)
            if count > 1 { detail += " clicks=\(count)" }
        default:
            break
        }
        DebugRecording.record(.input, detail)
    }

    nonisolated static func eventName(_ type: NSEvent.EventType) -> String? {
        switch type {
        case .keyDown: "keyDown"
        case .keyUp: "keyUp"
        case .flagsChanged: "flagsChanged"
        case .leftMouseDown: "leftMouseDown"
        case .leftMouseUp: "leftMouseUp"
        case .rightMouseDown: "rightMouseDown"
        case .rightMouseUp: "rightMouseUp"
        case .otherMouseDown: "otherMouseDown"
        case .otherMouseUp: "otherMouseUp"
        case .leftMouseDragged: "leftMouseDragged"
        case .rightMouseDragged: "rightMouseDragged"
        case .otherMouseDragged: "otherMouseDragged"
        case .mouseMoved: "mouseMoved"
        case .mouseEntered: "mouseEntered"
        case .mouseExited: "mouseExited"
        case .scrollWheel: "scrollWheel"
        case .magnify: "magnify"
        case .rotate: "rotate"
        case .swipe: "swipe"
        case .smartMagnify: "smartMagnify"
        case .beginGesture: "beginGesture"
        case .endGesture: "endGesture"
        case .pressure: "pressure"
        case .tabletPoint: "tabletPoint"
        case .tabletProximity: "tabletProximity"
        case .gesture: "gesture"
        case .appKitDefined: "appKitDefined"
        case .systemDefined: "systemDefined"
        case .applicationDefined: "applicationDefined"
        case .periodic: "periodic"
        case .cursorUpdate: "cursorUpdate"
        case .quickLook: "quickLook"
        case .directTouch: "directTouch"
        default: nil
        }
    }

    /// A coarse scroll delta: none, small, medium, large or huge, with its direction. No exact gesture trace.
    nonisolated static func bucket(_ delta: CGFloat) -> String {
        let magnitude = abs(delta)
        guard magnitude >= 0.5 else { return "none" }
        let size = magnitude < 10 ? "small" : magnitude < 40 ? "medium" : magnitude < 120 ? "large" : "huge"
        return (delta > 0 ? "+" : "-") + size
    }

    static func coarseTarget(of event: NSEvent) -> String {
        guard let window = event.window else { return "window" }
        let view: NSView?
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            view = window.firstResponder as? NSView
        default:
            let root = window.contentView?.superview ?? window.contentView
            view = root?.hitTest(event.locationInWindow)
        }
        return coarseTarget(of: view)
    }

    static func coarseTarget(of view: NSView?) -> String {
        var current = view
        while let candidate = current {
            if candidate is AddressView || candidate is TopBarView { return "toolbar" }
            if candidate is SidebarView || candidate is SidebarContainer { return "sidebar" }
            if candidate is WKWebView || candidate is PageHolder { return "page" }
            current = candidate.superview
        }
        return "window"
    }
}

/// Carries a notification from a main-queue NotificationCenter callback into MainActor.assumeIsolated.
private nonisolated struct MainQueueNote: @unchecked Sendable {
    let value: Notification
}

/// Observer hooks for app, window, display and Space transitions. Installed once at launch; every recording hook is
/// a no-op unless a recording is running. Only coarse kinds are noted: never a window title, page address or tab name.
@MainActor
enum DebugTraceHooks {
    private static var tokens: [NSObjectProtocol] = []
    private static var workspaceTokens: [NSObjectProtocol] = []
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let center = NotificationCenter.default
        func observe(_ name: Notification.Name, object: Any? = nil, _ note: @escaping @MainActor @Sendable (Notification) -> Void) {
            tokens.append(center.addObserver(forName: name, object: object, queue: .main) { notification in
                guard DebugRecording.isRecording() else { return }
                let box = MainQueueNote(value: notification)
                MainActor.assumeIsolated { note(box.value) }
            })
        }
        observe(NSApplication.didBecomeActiveNotification) { _ in DebugRecording.record(.appActivated) }
        observe(NSApplication.didResignActiveNotification) { _ in DebugRecording.record(.appDeactivated) }
        observe(NSApplication.didHideNotification) { _ in DebugRecording.record(.appHidden) }
        observe(NSWindow.didBecomeKeyNotification) { note in
            DebugRecording.record(.windowBecameKey, Self.windowKind(note.object))
        }
        observe(NSWindow.didResignKeyNotification) { note in
            DebugRecording.record(.windowResignedKey, Self.windowKind(note.object))
        }
        observe(NSWindow.didBecomeMainNotification) { note in
            DebugRecording.record(.windowBecameMain, Self.windowKind(note.object))
        }
        observe(NSWindow.didResignMainNotification) { note in
            DebugRecording.record(.windowResignedMain, Self.windowKind(note.object))
        }
        observe(NSWindow.didChangeScreenNotification) { note in
            DebugRecording.record(.displayChanged, "window moved: \(Self.windowKind(note.object))")
        }
        observe(NSApplication.didChangeScreenParametersNotification) { _ in
            let screens = NSScreen.screens
            let rates = screens.map { "\($0.maximumFramesPerSecond)" }.joined(separator: ",")
            DebugRecording.record(.displayChanged, "displays=\(screens.count) rates=\(rates)")
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            guard DebugRecording.isRecording() else { return }
            MainActor.assumeIsolated { DebugRecording.record(.activeSpaceChanged) }
        })
    }

    static func stop() {
        let center = NotificationCenter.default
        tokens.forEach(center.removeObserver)
        tokens.removeAll()
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceTokens.forEach(workspace.removeObserver)
        workspaceTokens.removeAll()
        installed = false
    }

    static func windowKind(_ object: Any?) -> String {
        guard let window = object as? NSWindow else { return "window" }
        if window is DebugRecordingHUDPanel { return "panel" }
        return ProblemReport.kind(of: window)
    }
}
