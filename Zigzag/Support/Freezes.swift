import AppKit
import os

/// Notices Zigzag freezing as it happens, rather than a day later from macOS: while Zigzag is in front, a run loop
/// observer notes each turn of the main thread, and another thread looks four times a second while the main thread is
/// busy (and not at all while it waits for work). A turn of a second or more is a freeze,
/// noted with how long it lasted once it's over, and with what the main thread was running: while it's stuck, the
/// watcher looks at its stack every half second, and the note names Zigzag's own functions most of those looks were
/// in (MainThreadStack). The last few freezes' whole stacks are kept in "Freezes.log", for Help › Report a Problem.
/// In the background both rest, so an idle Zigzag costs nothing.
///
/// Debug builds started with ZIGZAG_STALL_MS (say 50) watch closely instead, in front or not: every stall at least
/// that long goes to "stalls.log" in the data folder, with what ran, for measuring.
nonisolated final class Freezes: @unchecked Sendable {
    static let shared = Freezes()
    /// `last`: the main thread's latest look at its run loop; `busy`: it's working rather than waiting for work;
    /// `active`: Zigzag is in front; `sleeping`: the watcher waits on `wake`.
    private let beat = OSAllocatedUnfairLock(initialState: (last: Date(), busy: false, active: false, stopped: false, sleeping: false))
    /// Wakes the watcher when the main thread gets work while Zigzag is in front.
    private let wake = DispatchSemaphore(value: 0)
    private var observer: CFRunLoopObserver?
    private var started = false
    private var tokens: [NSObjectProtocol] = []

    /// The shortest stall that counts, and how often the watcher looks while the main thread is busy.
    private let threshold: TimeInterval
    private let tick: TimeInterval
    private let lookEvery: TimeInterval
    /// Debug: every stall over `threshold` is logged, whether Zigzag is in front or not.
    private let measuring: Bool
    /// Watches whether or not Zigzag is in front (tests).
    private let always: Bool
    /// Where the stacks go: Freezes.log, or a test's own file.
    let log: URL
    private static let maxLooks = 12
    #if DEBUG
    /// How many times the watcher has woken to look at the main thread (tests).
    private let looked = OSAllocatedUnfairLock(initialState: 0)
    var debugLooks: Int { looked.withLock { $0 } }
    /// Starts the watcher alone, with no run loop observer: a test says when the main thread works and when it waits,
    /// since a test host's own main thread is never idle.
    func debugStartByHand() {
        beat.withLock { $0.active = true }
        Thread { [weak self] in self?.watch() }.start()
    }
    func debugTurned(busy: Bool) { turned(busy: busy) }
    /// As when you go to another app.
    @MainActor func debugRest() { rest() }
    #endif
    /// A freeze still going this long is written down while it lasts, and again at the second, so one that never
    /// ends (Zigzag force quit) is in the log too.
    static let stillFrozenAfter: [TimeInterval] = [3, 10]

    /// For tests: a watcher of its own, writing to `log`, that doesn't wait for Zigzag to come to the front.
    init(log: URL, threshold: TimeInterval = 1, tick: TimeInterval = 0.25, lookEvery: TimeInterval = 0.5) {
        self.log = log
        self.threshold = threshold
        self.tick = tick
        self.lookEvery = lookEvery
        measuring = false
        always = true
    }

    private init() {
        log = Self.file
        #if DEBUG
        if let ms = ProcessInfo.processInfo.environment["ZIGZAG_STALL_MS"].flatMap(Double.init), ms > 0 {
            threshold = ms / 1000
            tick = min(0.01, threshold / 4)
            lookEvery = max(threshold / 2, 0.02)
            measuring = true
            always = true
            return
        }
        #endif
        threshold = 1
        tick = 0.25
        lookEvery = 0.5
        measuring = false
        always = false
    }

    func start() {
        guard !started else { return }
        started = true
        // Called at launch, on the main thread: it says which thread it is, for the looks at its stack.
        MainThreadStack.prepare()
        let isShared = self === Freezes.shared
        DispatchQueue.main.async { [self] in
            if isShared { MainActor.assumeIsolated { Stalls.shared.start() } }
            if always { MainActor.assumeIsolated { resume() }; return }
            let center = NotificationCenter.default
            self.tokens = [
                center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.resume() }
                },
                center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.rest() }
                },
            ]
            if MainActor.assumeIsolated({ NSApp.isActive }) { self.resume() }
        }
        let watcher = Thread { [weak self] in self?.watch() }
        watcher.name = "Zigzag freeze watch"
        // Looks at the main thread the moment it's stuck, even with the Mac busy.
        watcher.qualityOfService = .userInteractive
        watcher.start()
    }

    /// Ends the watch for good (tests).
    @MainActor func stop() {
        rest()
        beat.withLock { $0.stopped = true }
        wake.signal()
    }

    @MainActor private func resume() {
        guard observer == nil else { return }
        // Runs last, after Core Animation's commit, so drawing before a wait counts as busy; no wakeups of its own.
        let activities: CFRunLoopActivity = [.beforeSources, .beforeWaiting, .afterWaiting]
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, CFIndex.max) { [weak self] _, activity in
            self?.turned(busy: activity != .beforeWaiting)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
        beat.withLock { $0.active = true }
        turned(busy: true)
    }

    @MainActor private func rest() {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
        beat.withLock { s in
            s.active = false
            s.last = Date()
        }
    }

    /// The main thread looked at its run loop: about to work (`busy`) or to wait for work.
    private func turned(busy: Bool) {
        let wakeWatcher = beat.withLock { s -> Bool in
            s.last = Date()
            s.busy = busy
            guard busy, s.active, s.sleeping else { return false }
            s.sleeping = false
            return true
        }
        if wakeWatcher { wake.signal() }
    }

    private func watch() {
        var frozenSince: Date?
        var looks: [[UInt]] = []
        var nextLook = Date.distantFuture
        var written = 0
        while true {
            let frozen = frozenSince != nil
            let (stopped, sleeping) = beat.withLock { s -> (Bool, Bool) in
                // Waiting for work or in the background: wait to be woken, not on a clock.
                if !s.stopped, !frozen, !(s.busy && s.active) { s.sleeping = true }
                return (s.stopped, s.sleeping)
            }
            if stopped { return }
            if sleeping {
                wake.wait()
                continue
            }
            Thread.sleep(forTimeInterval: tick)
            #if DEBUG
            looked.withLock { $0 += 1 }
            #endif
            let (last, busy, active) = beat.withLock { ($0.last, $0.busy, $0.active) }
            let counts = busy && active
            let now = Date()
            let gap = now.timeIntervalSince(last)
            if frozenSince == nil {
                guard counts, gap >= threshold else { continue }
                frozenSince = last
                looks = [MainThreadStack.capture()]
                nextLook = now.addingTimeInterval(lookEvery)
                written = 0
            } else if counts, gap >= min(threshold, 0.5) {
                // Still stuck: another look, to see where it's spending the time.
                if now >= nextLook, looks.count < Self.maxLooks {
                    looks.append(MainThreadStack.capture())
                    nextLook = now.addingTimeInterval(lookEvery)
                }
                // Written while it lasts: one that never ends is never reported below.
                if let since = frozenSince, written < Self.stillFrozenAfter.count, now.timeIntervalSince(since) >= Self.stillFrozenAfter[written] {
                    if report(now.timeIntervalSince(since), since: since, looks: looks, ongoing: true) { written += 1 } else { written = Self.stillFrozenAfter.count }
                }
            } else if let since = frozenSince {
                // Over, or you went to another app during it.
                frozenSince = nil
                let length = last.timeIntervalSince(since)
                // Longer than this is the Mac asleep, not Zigzag stuck, unless it was seen stuck (a look found work).
                let seenStuck = looks.contains { !$0.isEmpty && !MainThreadStack.isIdle(MainThreadStack.frames($0)) }
                if length >= threshold, length < 120 || seenStuck { report(length, since: since, looks: looks, ongoing: false) }
                looks = []
            }
        }
    }

    /// Notes a freeze, ended or (`ongoing`) still going; false when every look found it only waiting for work.
    /// A freeze's entry while it lasts is replaced by the next one written for it.
    @discardableResult
    private func report(_ length: TimeInterval, since: Date, looks: [[UInt]], ongoing: Bool) -> Bool {
        let named = looks.map(MainThreadStack.frames)
        // Every look found it waiting for work: the tick was late (the Mac busy, Zigzag in the background), but
        // nothing was stuck, and nothing was in your way.
        if !named.isEmpty, named.allSatisfy(MainThreadStack.isIdle) { return false }
        let chosen = MainThreadStack.mostCommon(named)
        let running = chosen.map { MainThreadStack.summary($0) } ?? ""
        if measuring, !ongoing {
            Self.append("\(Date().formatted(.iso8601)) \(Int(length * 1000)) ms  \(running)\n", to: Paths.support.appendingPathComponent("stalls.log"), keep: 400_000)
        }
        guard length >= 1 else { return true }
        let seconds = String(format: "%.1f", length)
        Diagnostics.note("Zigzag froze", (ongoing ? "still frozen after \(seconds) s" : "for \(seconds) s") + (running.isEmpty ? "" : ", in \(running)"), limit: 400)
        let lines = chosen.map { $0.prefix(40).map { "  \($0.text)" }.joined(separator: "\n") } ?? "  (no stack read)"
        let started = "\(since.formatted(.iso8601)) froze"
        let header = started + (ongoing ? ", still frozen after \(seconds) s" : " for \(seconds) s") + " (\(looks.count) looks)\n"
        Self.append(header + lines + "\n\n", to: log, keep: 40_000, replacing: started + ", still frozen")
        return true
    }

    // MARK: Short stalls

    /// Short stalls too, in release builds as well: a run loop observer times each piece of work the main thread does
    /// between two looks at its run loop, which costs a clock read and a CPU time read a turn and no wakeups of its
    /// own. Work that took `Stalls.threshold` or longer is noted in Diagnostics with what was going on: the event being
    /// handled, the last few things Zigzag noted doing (`mark`), how much of it was work rather than waiting, whether
    /// Zigzag was in the background or the Mac short of memory, and the front page's site. At most one note every few
    /// seconds; the ones between are counted in the next.
    @MainActor static func mark(_ what: StaticString) { Stalls.shared.mark(what) }

    /// The last few freezes' stacks.
    static var file: URL { CrashReports.folder.appendingPathComponent("Freezes.log") }

    /// The freezes kept on this Mac, newest last; empty when there were none.
    static var recentStacks: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }

    /// Adds to a log, keeping only its last `keep` bytes or so.
    /// `replacing`: an entry starting with this, last in the file, goes first.
    private static func append(_ text: String, to url: URL, keep: Int, replacing: String? = nil) {
        var data = (try? Data(contentsOf: url)) ?? Data()
        if let replacing, let old = data.range(of: Data(replacing.utf8), options: .backwards),
           old.lowerBound == data.startIndex || data[old.lowerBound - 1] == UInt8(ascii: "\n") {
            data = data.prefix(upTo: old.lowerBound)
        }
        data.append(Data(text.utf8))
        if data.count > keep, let cut = data.dropFirst(data.count - keep).firstIndex(of: UInt8(ascii: "\n")) {
            data = data.suffix(from: cut + 1)
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// The main thread's work timed between two looks at its run loop (`Freezes.mark`). Its observer runs last of the run
/// loop's, so Core Animation's drawing before a wait counts too.
@MainActor
final class Stalls {
    static let shared = Stalls()
    /// Work this long, in ms, is a stall you can feel: three frames at 60 Hz.
    nonisolated static let threshold = 50.0
    /// At most one note this often; the stalls between are counted in the next.
    nonisolated static let noteEvery: TimeInterval = 10

    /// When stalls may be noted, and how many waited.
    nonisolated struct Pacing: Equatable {
        private(set) var lastNote: TimeInterval = -.infinity
        private(set) var waiting = 0
        private(set) var longestWaiting = 0.0

        /// A stall of `ms` at `now` (seconds): the count and longest of those held back since the last note, when this
        /// one is to be noted; nil when it waits.
        mutating func add(_ ms: Double, at now: TimeInterval) -> (more: Int, longest: Double)? {
            guard now - lastNote >= Stalls.noteEvery else {
                waiting += 1
                longestWaiting = max(longestWaiting, ms)
                return nil
            }
            defer { lastNote = now; waiting = 0; longestWaiting = 0 }
            return (waiting, longestWaiting)
        }
    }

    private var observer: CFRunLoopObserver?
    private var last: UInt64 = 0
    /// The main thread's CPU time at `last`, in ns: a stall mostly spent waiting (on memory paged back in, a lock, a
    /// reply) is told from one spent working.
    private var lastCPU: UInt64 = 0
    private var awake = false
    private var pacing = Pacing()
    /// What Zigzag noted doing lately, oldest first, at most `keptMarks`.
    private var marks: [(what: StaticString, at: UInt64)] = []
    private static let keptMarks = 8
    private static let msPerTick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom) / 1_000_000
    }()

    func start() {
        guard observer == nil else { return }
        // Once a turn before its sources, and around each wait: enough to time each turn's work, few calls.
        let activities: CFRunLoopActivity = [.beforeSources, .beforeWaiting, .afterWaiting]
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, CFIndex.max) { _, activity in
            MainActor.assumeIsolated { Stalls.shared.turned(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    func mark(_ what: StaticString) {
        if marks.count >= Self.keptMarks { marks.removeFirst() }
        marks.append((what, mach_absolute_time()))
    }

    /// Steps that took `slowStep` or longer lately, oldest first, at most `keptMarks`.
    private var slowSteps: [(what: StaticString, ms: Double, at: UInt64, stack: String?)] = []
    /// A step this long, in ms, is named in the stall note: half a frame at 60 Hz.
    nonisolated static let slowStep = 8.0

    /// Does `work`, timed: two clock reads, and a note kept only when it was slow. While a live debug recording is
    /// running, each slow step also records its bounded stack summary in the trace.
    func time<T>(_ step: StaticString, _ work: () -> T) -> T {
        let start = mach_absolute_time()
        #if DEBUG
        let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        #endif
        defer {
            let ms = Double(mach_absolute_time() - start) * Self.msPerTick
            if ms >= Self.slowStep {
                let recording = DebugRecording.isRecording()
                let stack = recording ? MainThreadStack.currentSummary(appFrames: 3, systemFrames: 1) : nil
                if slowSteps.count >= Self.keptMarks { slowSteps.removeFirst() }
                slowSteps.append((step, ms, start, stack))
                if recording {
                    DebugRecording.record(.slowStep, Self.slowDetail(what: "\(step)", ms: ms, stack: stack))
                }
            }
            #if DEBUG
            let was = SwitchSteps.debugTimes["\(step)"] ?? (0, 0)
            SwitchSteps.debugTimes["\(step)"] = (was.cpu + Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e6, was.elapsed + ms)
            #endif
        }
        return work()
    }

    /// "pages 41 ms, stack: BrowserWindowController.showPages ← …" for one slow step in the trace.
    nonisolated static func slowDetail(what: String, ms: Double, stack: String?) -> String {
        var text = "\(what) \(Int(ms.rounded())) ms"
        if let stack, !stack.isEmpty { text += ", stack: \(String(stack.prefix(240)))" }
        return text
    }

    #if DEBUG
    /// Only this turn's work, so a mark from an earlier switch can't count for this one.
    func debugMarks(during work: () -> Void) -> [String] {
        let start = mach_absolute_time()
        work()
        return marks.filter { $0.at >= start }.map { "\($0.what)" }
    }
    /// The slow steps kept now, oldest first, as the note names them.
    var debugSlowSteps: [String] { slowSteps.map { "\($0.what) \(Int($0.ms.rounded())) ms" } }
    #endif

    private func turned(_ activity: CFRunLoopActivity) {
        let now = mach_absolute_time()
        let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        if awake, last != 0, now > last {
            let ms = Double(now - last) * Self.msPerTick
            // Longer than a second in front is a freeze, which `Freezes` notes with its stack; far longer, the Mac slept.
            if ms >= Self.threshold, ms < 30_000, ms < 1000 || !NSApp.isActive {
                stalled(ms, since: last, working: Double(cpu &- lastCPU) / 1e6)
            }
        }
        awake = activity != .beforeWaiting
        last = now
        lastCPU = cpu
    }

    private func stalled(_ ms: Double, since start: UInt64, working: Double) {
        guard let (more, longest) = pacing.add(ms, at: ProcessInfo.processInfo.systemUptime) else { return }
        let during = marks.filter { $0.at >= start }.map { "\($0.what)" }
        let recentSlow = slowSteps.filter { $0.at >= start }
        let slow = recentSlow.map { "\($0.what) \(Int($0.ms.rounded())) ms" }
        let slowStacks = recentSlow.compactMap(\.stack).filter { !$0.isEmpty }
        let startUptime = Double(start) * Self.msPerTick / 1000
        let event = NSApp.currentEvent.flatMap { $0.timestamp >= startUptime - 0.005 ? Self.name(of: $0.type) : nil }
        let front = WindowManager.shared.keyController
        Diagnostics.note("Zigzag stalled", site: front?.tabManager.selectedTab?.url?.host(),
                         Self.detail(ms: ms, working: min(working, ms), inBackground: !NSApp.isActive, lowMemory: MemoryPressure.shared.isLow,
                                     event: event, marks: during, slow: slow, more: more, longest: longest, slowStacks: slowStacks),
                         isPrivate: front?.tabManager.isPrivate ?? false, limit: 500)
    }

    /// "120 ms, handling a scroll, in session save, sidebar reload, slow: pages 41 ms (3 more since, longest 80 ms)".
    /// `working`: the main thread's CPU ms in it, said when most of the stall was waiting rather than work (#716).
    nonisolated static func detail(ms: Double, working: Double? = nil, inBackground: Bool = false, lowMemory: Bool = false,
                                   event: String?, marks: [String], slow: [String] = [], more: Int, longest: Double,
                                   slowStacks: [String] = []) -> String {
        var seen = Set<String>()
        let named = marks.filter { seen.insert($0).inserted }.suffix(4)
        var text = "\(Int(ms.rounded())) ms"
        if let working, working < ms / 2 { text += ", \(Int(working.rounded())) ms of it working" }
        if inBackground { text += ", Zigzag in the background" }
        if lowMemory { text += ", Mac low on memory" }
        if let event { text += ", handling \(event)" }
        if !named.isEmpty { text += ", in " + named.joined(separator: ", ") }
        if !slow.isEmpty { text += ", slow: " + slow.suffix(4).joined(separator: ", ") }
        let stacks = slowStacks.suffix(2).map { String($0.prefix(160)) }
        if !stacks.isEmpty { text += ", slow stacks: " + stacks.joined(separator: " | ") }
        if more > 0 { text += " (\(more) more since, longest \(Int(longest.rounded())) ms)" }
        return text
    }

    nonisolated static func name(of type: NSEvent.EventType) -> String {
        switch type {
        case .scrollWheel: "a scroll"
        case .keyDown, .keyUp: "a key"
        case .flagsChanged: "a modifier key"
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp: "a click"
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: "a drag"
        case .mouseMoved, .mouseEntered, .mouseExited: "the pointer moving"
        case .magnify, .rotate, .swipe, .smartMagnify, .gesture, .beginGesture, .endGesture, .pressure: "a gesture"
        default: "an event"
        }
    }
}

/// A tab switch's steps, timed: one that took long is named in the stall note with its ms (`Stalls.time`).
@MainActor
enum SwitchSteps {
    static func time<T>(_ step: StaticString, _ work: () -> T) -> T { Stalls.shared.time(step, work) }
    #if DEBUG
    /// Each step's main-thread CPU and elapsed ms, summed since last emptied, for the tests.
    static var debugTimes: [String: (cpu: Double, elapsed: Double)] = [:]
    #endif
}
