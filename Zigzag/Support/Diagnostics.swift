import AppKit
import os

/// What went wrong lately, for Help › Report a Problem: a page that didn't load or stopped, a pop-up blocked, a
/// question a site asked and the answer, an error a page threw, a moment Zigzag froze. Each with the time and the
/// site it happened on (its name only, never the page's address), so a report says where to look.
///
/// Kept on this Mac only: the last 300 events, in memory and in "Diagnostics", so they outlast a crash. Nothing from a
/// private window names its site. Nothing leaves the Mac unless you send a report yourself.
nonisolated enum Diagnostics {
    struct Event: Codable, Sendable {
        let date: Date
        let kind: String
        let site: String?
        let detail: String?
        var count = 1
    }

    private static let keep = 300
    /// The latest of one kind on one site that are kept, so one page in a loop of errors can't push out everything else.
    private static let keepPerSite = 20
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private struct State {
        var events: [Event] = []

        /// Drops the oldest of those that match, down to the latest `count`.
        mutating func keepLatest(_ count: Int, where matches: (Event) -> Bool) {
            let mine = events.indices.filter { matches(events[$0]) }
            guard mine.count > count else { return }
            let drop = Set(mine.prefix(mine.count - count))
            events = events.indices.filter { !drop.contains($0) }.map { events[$0] }
        }
    }
    private static let queue = DispatchQueue(label: "app.zigzag.diagnostics", qos: .utility)
    /// A stalling Mac notes events every few seconds; the file is rewritten at most this often.
    static let saveEvery: TimeInterval = 30
    private static let saver = CoalescedWrite(interval: saveEvery, queue: queue) { save() }
    private static let log = Logger(subsystem: "wang.zigao.zigzag", category: "diagnostics")
    private static var file: URL { CrashReports.folder.appendingPathComponent("Events.json") }
    /// There while Zigzag runs, gone once it quits properly: still there at launch means the last run ended badly.
    private static var runningMark: URL { CrashReports.folder.appendingPathComponent("Running") }

    /// Notes something that went wrong (or a step in a flow that tends to: a pop-up, a sign-in). `site` is a host;
    /// pass `isPrivate` from a private window and the site is left out. Repeats in a row are counted, not added.
    /// `limit`: how long the detail may be; a freeze's says what was running, which takes more room than an error.
    /// `keepingLast`: only the latest few of this kind are kept, the older ones dropped as each comes.
    static func note(_ kind: String, site: String? = nil, _ detail: String? = nil, isPrivate: Bool = false, limit: Int = 200,
                     keepingLast: Int? = nil) {
        let site = isPrivate ? nil : site.map { $0.withoutWWW }.flatMap { $0.isEmpty ? nil : $0 }
        // A private window's own words (an error quoting a host, a certificate naming its site) never land here:
        // only an error's code, which names nothing.
        let detail = isPrivate ? detail.flatMap(errorCode) : detail.map { clean($0, limit: limit) }
        state.withLock { s in
            let now = Date()
            if var last = s.events.last, last.kind == kind, last.site == site, last.detail == detail, now.timeIntervalSince(last.date) < 60 {
                last.count += 1
                s.events[s.events.count - 1] = last
            } else {
                s.events.append(Event(date: now, kind: kind, site: site, detail: detail))
                if let keepingLast {
                    s.keepLatest(keepingLast) { $0.kind == kind }
                } else {
                    s.keepLatest(keepPerSite) { $0.kind == kind && $0.site == site }
                }
                if s.events.count > keep { s.events.removeFirst(s.events.count - keep) }
            }
        }
        // Tab.pageStopped already recorded the termination and its reason before deciding whether to reload.
        if DebugRecording.isRecording(), kind != "Page stopped" {
            let event: DebugTrace.Kind
            var summary: String?
            switch kind {
            case "Zigzag froze": event = .freeze; summary = detail
            case "Zigzag stalled": event = .stall; summary = detail
            case "Page error": event = .pageError
            case "Page error (promise)": event = .pageRejection
            case "Request failed":
                event = .failedRequest
                summary = detail?.split(separator: " ").first.map(String.init)
            default: event = .diagnostic
            }
            DebugRecording.record(event, summary, site: site, isPrivate: isPrivate)
        }
        log.notice("\(kind, privacy: .public) \(site ?? "", privacy: .private) \(detail ?? "", privacy: .private)")
        save(kind, with: saver)
    }

    /// Kinds written at once: a force-quit soon after must not lose them or the events before them.
    static let savedAtOnce: Set<String> = ["Zigzag froze", "Page stopped"]

    /// A serious kind is written as soon as the queue gets to it; the rest wait for the next coalesced write.
    static func save(_ kind: String, with saver: CoalescedWrite) {
        if savedAtOnce.contains(kind) { saver.flushSoon() } else { saver.changed() }
    }

    /// Clearing history: what was noted since then goes too, as it names the sites you were on.
    static func forget(since date: Date?) {
        state.withLock { s in
            s.events.removeAll { date == nil || $0.date >= date! }
        }
        saver.flushSoon()
    }

    /// The events kept, oldest first.
    static var events: [Event] { state.withLock { $0.events } }

    /// At launch: the last run's events come back, marked off, and a run that never quit properly is noted.
    static func start() {
        let folder = CrashReports.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let previous = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Event].self, from: $0) } ?? []
        let endedBadly = FileManager.default.fileExists(atPath: runningMark.path)
        let started = previous.isEmpty && !endedBadly ? []
            : [Event(date: Date(), kind: endedBadly ? "Zigzag started after quitting unexpectedly" : "Zigzag started", site: nil, detail: version)]
        state.withLock { $0.events = joined(previous, started, $0.events) }
        try? Data().write(to: runningMark)
        Freezes.shared.start()
        if endedBadly { saver.flushSoon() }
    }

    /// The last run's events, the start, then what was noted before this read them, as damaged history is.
    static func joined(_ previous: [Event], _ started: [Event], _ early: [Event]) -> [Event] {
        Array((previous + started + early).suffix(keep))
    }

    /// Zigzag is quitting properly: the record is saved, and the next launch knows it wasn't a crash.
    static func stop() {
        saveNow()
        try? FileManager.default.removeItem(at: runningMark)
    }

    /// Writes the events now, after any save already queued.
    static func saveNow() { saver.flush() }

    private static func save() {
        let events = state.withLock { $0.events }
        guard let data = try? JSONEncoder().encode(events) else { return }
        try? data.write(to: file, options: .atomic)
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    /// "(NSURLErrorDomain -1202)" from the end of a described error, or nil.
    private static func errorCode(_ text: String) -> String? {
        text.range(of: #"\([A-Za-z]+ -?\d+\)$"#, options: .regularExpression).map { String(text[$0]) }
    }

    /// A page's own words, kept short, with any address in them cut to its site: an error can quote a link that
    /// carries a token or an email.
    static func clean(_ text: String, limit: Int = 200) -> String {
        var out = text.replacingOccurrences(of: "\n", with: " ")
        if let links = linkPattern {
            out = links.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "$1")
        }
        if let emails = emailPattern {
            out = emails.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "(email)")
        }
        return out.count > limit ? String(out.prefix(limit)) + "…" : out
    }

    // Made once: every tab put to sleep or page that didn't load is noted, and making them is most of the cost.
    private static let linkPattern = try? NSRegularExpression(pattern: #"[a-zA-Z][a-zA-Z0-9+.-]*://([^/\s'"?#)]+)[^\s'")]*"#)
    private static let emailPattern = try? NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)

    /// An error in plain words with its code, so it can be looked up: "The site’s security certificate isn’t valid
    /// (NSURLErrorDomain -1202)".
    static func describe(_ error: NSError) -> String {
        "\(clean(error.localizedDescription)) (\(error.domain) \(error.code))"
    }

    /// The events as report lines: "14:02:11  Page didn't load  teams.microsoft.com  Secure connection failed (×3)".
    static func lines(since: Date? = nil) -> [String] {
        let time = Date.FormatStyle(date: .omitted, time: .standard)
        let day = Date.FormatStyle(date: .abbreviated, time: .standard)
        let today = Calendar.current.startOfDay(for: Date())
        return events.filter { since == nil || $0.date >= since! }.map { e in
            var line = "\(e.date >= today ? e.date.formatted(time) : e.date.formatted(day))  \(e.kind)"
            if let site = e.site { line += "  \(site)" }
            if let detail = e.detail, !detail.isEmpty { line += "  \(detail)" }
            if e.count > 1 { line += " (×\(e.count))" }
            return line
        }
    }
}

/// Notes each time Zigzag comes to the front, or a browser window takes the keyboard right after a desktop change or
/// the edge sidebar, for Help › Report a Problem (#1015, #1033): what in Zigzag asked for it, if anything did, how long
/// ago you last clicked or pressed a key, and which windows were on every desktop. Never a page or a site.
@MainActor
enum ComingForward {
    static let kind = "Came forward"
    /// A request or a change this long ago no longer explains a window coming up.
    static let recent: TimeInterval = 2

    /// The moment of one coming forward, in seconds since each thing happened; nil when it didn't.
    struct Moment {
        var asked: (what: String, ago: TimeInterval)?
        var click: TimeInterval
        var key: TimeInterval
        var desktop: TimeInterval?
        var edge: TimeInterval?
        var out: [String] = []
    }

    private(set) static var asked: (what: String, at: Date)?
    private static var desktopChanged: Date?
    private static var edgeWent: Date?
    private static var observers: [NSObjectProtocol] = []

    /// Something in Zigzag is about to bring a window or Zigzag forward.
    static func asks(_ what: String) { asked = (what, Date()) }

    /// Zigzag activates itself: named only when nothing more exact just asked.
    static func asksForApp() {
        if let asked, Date().timeIntervalSince(asked.at) < 0.5 { return }
        asks("Zigzag itself")
    }

    static func edgeWentAway() { edgeWent = Date() }

    static func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { desktopChanged = Date() }
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { note("Zigzag") }
            },
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { becameKey(window) }
            },
        ]
    }

    private static func becameKey(_ window: NSWindow?) {
        guard window?.windowController is BrowserWindowController else { return }
        let now = moment()
        guard now.desktop != nil || now.edge != nil else { return }
        note(window?.styleMask.contains(.fullScreen) == true ? "a full screen window" : "a window", now)
    }

    private static func note(_ what: String, _ now: Moment? = nil) {
        Diagnostics.note(kind, detail(what, now ?? moment()), limit: 300, keepingLast: 12)
    }

    private static func moment() -> Moment {
        let now = Date(), state = CGEventSourceStateID.combinedSessionState
        func ago(_ date: Date?) -> TimeInterval? { date.map { now.timeIntervalSince($0) }.flatMap { $0 < recent ? $0 : nil } }
        return Moment(asked: asked.flatMap { ask in ago(ask.at).map { (ask.what, $0) } },
                      click: CGEventSource.secondsSinceLastEventType(state, eventType: .leftMouseDown),
                      key: min(CGEventSource.secondsSinceLastEventType(state, eventType: .keyDown),
                               CGEventSource.secondsSinceLastEventType(state, eventType: .flagsChanged)),
                      desktop: ago(desktopChanged), edge: EdgeSidebar.shared.isShowing ? 0 : ago(edgeWent),
                      out: NSApp.windows.filter(\.isVisible).compactMap(floating))
    }

    /// What a window that's on every desktop is; nil for any other.
    static func floating(_ window: NSWindow) -> String? {
        if PictureInPicture.isPanel(window) { return "Picture in Picture" }
        if window is MiniPlayerPanel { return "mini player" }
        if window is EdgeSidebarPanel { return "edge sidebar" }
        return window.collectionBehavior.contains(.canJoinAllSpaces) ? "a window on top" : nil
    }

    static func detail(_ what: String, _ now: Moment) -> String {
        func seconds(_ time: TimeInterval) -> String { String(format: "%.1f s", time) }
        var parts = [what, now.asked.map { "asked by \($0.what) \(seconds($0.ago)) before" } ?? "nothing in Zigzag asked",
                     "last click \(seconds(now.click)), key \(seconds(now.key))"]
        if let desktop = now.desktop { parts.append("desktop changed \(seconds(desktop)) before") }
        if let edge = now.edge { parts.append("edge sidebar out \(seconds(edge)) before") }
        if !now.out.isEmpty { parts.append("on every desktop: \(now.out.joined(separator: ", "))") }
        return parts.joined(separator: "; ")
    }
}

/// Runs `write` at most once per `interval` while changes keep coming, and at once on `flush`.
nonisolated final class CoalescedWrite: Sendable {
    let interval: TimeInterval
    private let queue: DispatchQueue
    private let write: @Sendable () -> Void
    private let pending = OSAllocatedUnfairLock(initialState: false)

    init(interval: TimeInterval, queue: DispatchQueue, write: @escaping @Sendable () -> Void) {
        self.interval = interval
        self.queue = queue
        self.write = write
    }

    /// The first change schedules a write `interval` later; changes before then ride along.
    func changed() {
        let first = pending.withLock { p in defer { p = true }; return !p }
        guard first else { return }
        queue.asyncAfter(deadline: .now() + interval) { [self] in
            // Skipped when a flush already wrote it.
            if pending.withLock({ p in defer { p = false }; return p }) { write() }
        }
    }

    /// Writes now, on this thread, after anything already queued.
    func flush() { queue.sync { writeNow() } }

    /// Writes as soon as the queue gets to it.
    func flushSoon() { queue.async { [self] in writeNow() } }

    private func writeNow() {
        pending.withLock { $0 = false }
        write()
    }
}
