import Foundation

/// When a background tab gives its memory back: it sleeps (its page is let go, its history and place kept) and loads
/// again where it was when you go back to it.
///
/// A reload is never quite free: a long page that builds itself (a forum thread far down, a feed) can come back
/// somewhere else, and a live one misses what came in. Safari never sleeps a tab on its own, and Edge waits two hours.
/// So a tab out of sight sleeps after an hour, after a quarter of an hour once more than 20 are awake, and after
/// five minutes only while macOS says it's short of memory (sooner Zigzag's choice of tab than macOS's choice of
/// process). Never while something you typed is still in it. Settings › Tabs changes the hour (`After`); the crowded
/// time follows it, a quarter of it but never under a quarter of an hour. Only time the Mac is awake counts.
///
/// A page holding a file you picked, perhaps uploading, stays awake for half an hour from when it was first seen,
/// unless memory runs short: a reload would lose the file or cut the upload short (#877).
///
/// A favorite never sleeps for being idle or one of many, as in Arc: it's the page you keep coming back to, so it
/// stays as you left it. Only memory running critically short puts it to sleep; macOS's first warning, which a Mac
/// in everyday use gives often, doesn't.
///
/// A site you keep awake (its site controls, `KeepAwake`) never sleeps for being idle or one of many either, favorite
/// or not. When memory is critically short it's the last to go: one at a time, and only once nothing else is left to
/// sleep, since a Mac that runs out ends a page itself, maybe the one you're looking at.
nonisolated enum TabSleep {
    /// Why a tab slept when memory was short, as `Tab.suspend` is told.
    static let memoryReason = "Mac low on memory"
    /// Why a tab slept when an extension asked (`tabs.discard`).
    static let extensionReason = "an extension put it to sleep"

    struct Candidate: Sendable {
        let id: UUID
        /// How long since you last saw or heard it, the Mac's own sleep left out.
        let unseen: TimeInterval
        /// On screen, playing, in a call, or from a site that notifies.
        let mustStay: Bool
        let hasTypedText: Bool
        /// A file picked in the page, perhaps uploading (#877).
        var hasChosenFile = false
        var isFavorite = false
        /// From a site kept awake in its site controls.
        var keptAwake = false
        /// Loading: let it finish first (#305).
        var isLoading = false
    }

    /// What macOS last said of memory, within `MemoryPressure.lasts`.
    enum Memory: Sendable {
        case normal
        /// Its warning: memory is getting short.
        case low
        /// Its critical level: it's about to take memory back by ending processes.
        case critical
    }

    static let idle: TimeInterval = 60 * 60
    static let crowd = 20
    static let crowdedIdle: TimeInterval = 15 * 60
    static let lowOnMemoryIdle: TimeInterval = 5 * 60
    /// How long a tab stays awake on a picked file from when it was first seen: an upload can take a while, and a page
    /// that keeps the file in its input after the upload says nothing more (#877).
    static let chosenFileStay: TimeInterval = 30 * 60

    /// The clock tabs are timed by, the Mac's uptime: it stops while the Mac sleeps.
    static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// What it read on `date`, as if the Mac had been awake since.
    static func uptimeOn(_ date: Date) -> TimeInterval { uptime - Date().timeIntervalSince(date) }

    /// Whether a tab whose page first held a picked file at `seenAt` stays awake at `now`, both by `uptime`.
    static func holdsChosenFile(seenAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let seenAt else { return false }
        return now - seenAt < chosenFileStay
    }

    /// How long a tab out of sight waits to sleep, chosen in Settings › Tabs. Memory running short still sleeps
    /// tabs sooner, whatever the choice.
    enum After: String, CaseIterable, Sendable {
        case fifteenMinutes, thirtyMinutes, hour, twoHours, fourHours, never

        /// Nil for Never: no tab sleeps for time alone.
        var idle: TimeInterval? {
            switch self {
            case .fifteenMinutes: 15 * 60
            case .thirtyMinutes: 30 * 60
            case .hour: TabSleep.idle
            case .twoHours: 2 * 60 * 60
            case .fourHours: 4 * 60 * 60
            case .never: nil
            }
        }

        /// With more than `crowd` awake: a quarter of the choice, never under `crowdedIdle` or over the choice;
        /// an hour for Never, as for four hours.
        var crowdedIdle: TimeInterval {
            guard let idle else { return 60 * 60 }
            return min(idle, max(TabSleep.crowdedIdle, idle / 4))
        }

        /// For Help › Report a Problem: why a tab slept.
        var reason: String {
            switch self {
            case .fifteenMinutes: "unseen for 15 minutes"
            case .thirtyMinutes: "unseen for 30 minutes"
            case .hour: "unseen for an hour"
            case .twoHours: "unseen for 2 hours"
            case .fourHours: "unseen for 4 hours"
            case .never: "unseen"
            }
        }
    }

    /// The tabs to sleep now, longest unseen first. `awake`: how many tabs have their page loaded, all told.
    static func sleepers(_ tabs: [Candidate], awake: Int, memory: Memory, after: After = .hour) -> [UUID] {
        var awake = awake
        var out: [UUID] = []
        var keptAwake: UUID?
        let lowOnMemory = memory != .normal
        let idle = after.idle ?? .infinity, crowdedIdle = after.crowdedIdle
        for tab in tabs.sorted(by: { $0.unseen > $1.unseen }) where !tab.mustStay && !tab.hasTypedText && !(tab.hasChosenFile && memory == .normal) && !tab.isLoading {
            if tab.keptAwake {
                if memory == .critical, tab.unseen > lowOnMemoryIdle, keptAwake == nil { keptAwake = tab.id }
                continue
            }
            if tab.isFavorite {
                guard memory == .critical, tab.unseen > lowOnMemoryIdle else { continue }
            } else {
                guard tab.unseen > idle || (lowOnMemory && tab.unseen > lowOnMemoryIdle) || (awake > crowd && tab.unseen > crowdedIdle) else { continue }
            }
            out.append(tab.id)
            awake -= 1
        }
        // A site kept awake gives way last: the longest unseen, one each time.
        if out.isEmpty, let keptAwake { out.append(keptAwake) }
        return out
    }

    /// A page that comes back without you loading it then (restored after a relaunch, woken from sleep, reloaded after
    /// it stopped out of sight) starts without sound until you use it, as in Chrome and Safari (#493).
    static func startsQuietly(restored: Bool, asleep: Bool, openedByPage: Bool) -> Bool {
        (restored || asleep) && !openedByPage
    }

    /// Whether a main-frame navigation goes without autoplaying sound: a quiet start's, never one you clicked.
    static func autoplaysWithoutSound(startsQuietly: Bool, userInitiated: Bool) -> Bool {
        startsQuietly && !userInitiated
    }
}

/// Sites whose tabs stay awake in the background, chosen in the site controls (Settings › Privacy › Sites lists
/// them). A site covers its subdomains, as the other choices for a site do. Not chosen in a private window, so a
/// private visit never ends up in the list; a private window's tabs still follow it.
enum KeepAwake {
    /// Where the list is kept; tests use their own.
    static var defaults: UserDefaults = .standard
    private static let key = "KeepAwakeSites"

    /// Hosts without "www.".
    static var sites: Set<String> {
        get { held ?? Set(defaults.stringArray(forKey: key) ?? []) }
        set {
            if held != nil { held = newValue }
            defaults.set(Array(newValue).sorted(), forKey: key)
        }
    }

    /// The list as read once for a pass over every tab (`reading`).
    private static var held: Set<String>?

    /// Runs `body` with the list read once, for a pass that asks about every tab.
    static func reading<Result>(_ body: () -> Result) -> Result {
        guard held == nil else { return body() }
        held = sites
        defer { held = nil }
        return body()
    }

    static func isOn(for url: URL?) -> Bool {
        guard let site = ContentBlocker.site(of: url) else { return false }
        return sites.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// Whether the site controls offer the choice: for a web page, and not in a private window.
    static func isOffered(for url: URL?, isPrivate: Bool) -> Bool {
        !isPrivate && ["http", "https"].contains(url?.scheme?.lowercased() ?? "")
    }

    /// Off takes away whatever covered the site, its parent domain's choice included, so it's off here at once.
    static func set(_ on: Bool, for url: URL?) {
        guard let site = ContentBlocker.site(of: url) else { return }
        var kept = sites.filter { !(site == $0 || site.hasSuffix("." + $0)) }
        if on { kept.insert(site) }
        sites = kept
    }
}

/// Why a page's process ended. WebKit says (in its private `_WKProcessTerminationReason`) when it ended a page for
/// going over the memory or processor time it allows one; anything else looks like a crash to it, macOS taking the
/// memory back included, so a page that stops while the Mac is short of memory is put down to that.
nonisolated enum PageStop: Equatable, Sendable {
    case pageMemory, macMemory, processor, crash

    /// `lowOnMemoryAgo`: how long since macOS last said memory was short.
    init(webKitReason: Int?, lowOnMemoryAgo: TimeInterval?) {
        switch webKitReason {
        case 0: self = .pageMemory
        case 1: self = .processor
        default: self = (lowOnMemoryAgo ?? .infinity) < MemoryPressure.lasts ? .macMemory : .crash
        }
    }

    /// For Help › Report a Problem.
    var detail: String {
        switch self {
        case .pageMemory: "used too much memory"
        case .macMemory: "Mac low on memory"
        case .processor: "used too much CPU"
        case .crash: "crashed"
        }
    }

    /// Said over the page once it has loaded again, for the memory cases; a crash reload stays quiet, as before.
    var reloadedText: String? {
        switch self {
        case .pageMemory: String(localized: "This page was reloaded because it was using a lot of memory", comment: "Toast after a page loaded again because WebKit ended it for using too much memory.")
        case .macMemory: String(localized: "This page was reloaded because your Mac was low on memory", comment: "Toast after a page loaded again because macOS ended it while memory was short.")
        case .processor, .crash: nil
        }
    }
}

/// macOS saying memory is running short (before it starts ending processes): background tabs sleep sooner, and a
/// page that stops soon after is put down to it.
@MainActor
final class MemoryPressure {
    static let shared = MemoryPressure()
    /// How long after a warning the Mac counts as short of memory.
    nonisolated static let lasts: TimeInterval = 2 * 60

    private(set) var lastWarning: Date?
    /// The last time macOS said memory was critically short.
    private(set) var lastCritical: Date?
    private var source: DispatchSourceMemoryPressure?

    var isLow: Bool { lastWarning.map { Date().timeIntervalSince($0) < Self.lasts } ?? false }
    var isCritical: Bool { lastCritical.map { Date().timeIntervalSince($0) < Self.lasts } ?? false }
    var level: TabSleep.Memory { isCritical ? .critical : isLow ? .low : .normal }
    var warningAgo: TimeInterval? { lastWarning.map { Date().timeIntervalSince($0) } }

    func start() {
        guard source == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak source] in
            let critical = source?.data.contains(.critical) == true
            MainActor.assumeIsolated { MemoryPressure.shared.warned(critical: critical) }
        }
        source.activate()
        self.source = source
    }

    func warned(critical: Bool) {
        let now = Date()
        Self.trimPictures()
        // Noted once in a while: macOS can say it again and again. Going from its warning to critical is noted too.
        if !isLow || (critical && !isCritical) { Diagnostics.note("Mac low on memory", critical ? "critical" : "warning") }
        lastWarning = now
        if critical { lastCritical = now }
        guard TabSleep.looksAgain(at: now, lastLook: lastLook, lastLevel: lastLookLevel, level: level) else { return }
        lastLook = now
        lastLookLevel = level
        for controller in WindowManager.shared.everyController { controller.tabManager.sleepIdleTabs() }
    }

    /// When a warning last had every window look for tabs to sleep, and how short memory was then.
    private var lastLook: Date?
    private var lastLookLevel = TabSleep.Memory.normal

    /// How long Zigzag is in the background before the pictures it keeps only to be quick go.
    nonisolated static let awayTrim: TimeInterval = 10 * 60
    private var away: DispatchWorkItem?

    /// Pictures kept only to be quick: tab pictures held only in memory (each is on disk too), pictures for
    /// swipes drawn for pages out of sight (each is kept compressed), the tab overview's while it's closed, and tabs' own
    /// drawn pictures that can't stand in for their page.
    static func trimPictures() {
        for controller in WindowManager.shared.everyController { controller.desk.letPicturesGo() }
        SnapshotStore.trimMemory()
        SwipeSnapshots.trimMemory()
        TabPictures.trimMemory()
    }

    func appWentToBackground() {
        away?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { Self.trimPictures() } }
        away = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.awayTrim, execute: work)
    }

    func appCameBack() {
        away?.cancel()
        away = nil
    }
}

nonisolated extension TabSleep.Memory: Comparable {
    private var rank: Int {
        switch self {
        case .normal: 0
        case .low: 1
        case .critical: 2
        }
    }
    static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
}

nonisolated extension TabSleep {
    /// How long after one look for tabs to sleep, for memory, another warning brings no new one: macOS repeats its
    /// warning while memory stays short, and each look went through every tab again. Memory getting shorter (its
    /// warning turning critical) is looked at at once.
    static let warningRescan: TimeInterval = 30

    static func looksAgain(at now: Date, lastLook: Date?, lastLevel: Memory, level: Memory) -> Bool {
        guard let lastLook else { return true }
        return level > lastLevel || now.timeIntervalSince(lastLook) >= warningRescan
    }
}

/// Work that comes in a crowd, done a few at a time: macOS's memory warning, or a busy process shared by a site's
/// tabs, put dozens of tabs to sleep in one turn of the run loop, each taking its picture and taking down its page,
/// and Zigzag stopped answering for a second or more (#89). A key added again keeps its place and does the newer work.
@MainActor
final class StagedQueue<Key: Hashable> {
    private var order: [Key] = []
    private var work: [Key: () -> Void] = [:]
    private let perStep: Int
    private let interval: TimeInterval
    private var scheduled = false

    /// What's still waiting, first first.
    var pending: [Key] { order }

    init(perStep: Int = 2, interval: TimeInterval = 0.1) {
        self.perStep = perStep
        self.interval = interval
    }

    /// Done at the next turn of the run loop at the soonest, never inside the caller.
    func add(_ key: Key, _ run: @escaping () -> Void) {
        if work[key] == nil { order.append(key) }
        work[key] = run
        schedule(after: 0)
    }

    func remove(_ key: Key) {
        guard work.removeValue(forKey: key) != nil else { return }
        order.removeAll { $0 == key }
    }

    private func schedule(after delay: TimeInterval) {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                self?.scheduled = false
                self?.step()
            }
        }
    }

    private func step() {
        for _ in 0..<perStep {
            guard !order.isEmpty else { break }
            work.removeValue(forKey: order.removeFirst())?()
        }
        if !order.isEmpty { schedule(after: interval) }
    }
}

extension TabSleep {
    /// The choice in Settings › Tabs › Put tabs to sleep after; an hour until you choose. The next look for tabs to
    /// sleep, within a minute, uses it.
    @MainActor static var after: After {
        get { After(rawValue: defaults.string(forKey: afterKey) ?? "") ?? .hour }
        set { defaults.set(newValue.rawValue, forKey: afterKey) }
    }

    /// Where the choice is kept; tests use their own.
    @MainActor static var defaults: UserDefaults = .standard
    static let afterKey = "TabSleepAfter"

    /// Every tab on its way to sleep, whichever window or watcher sent it: two at a time, a tenth of a second apart.
    @MainActor static let queue = StagedQueue<UUID>()
}

/// What a sleeping tab gave back, and how that's said where you point at it.
nonisolated enum SleepMemory {
    /// One tab's part of its page process's memory: WebKit runs a site's tabs in one process, so the tabs still awake
    /// in it share what it holds evenly. Nil when the process didn't say.
    static func share(footprint: UInt64?, tabsSharing: Int) -> UInt64? {
        guard let footprint, footprint > 0 else { return nil }
        return footprint / UInt64(max(1, tabsSharing))
    }

    /// "180 MB", "1.2 GB": rounded to a whole megabyte, or a tenth of a gigabyte, as it's only ever about that much.
    static func formatted(_ bytes: UInt64) -> String {
        let mb: UInt64 = 1 << 20, gb: UInt64 = 1 << 30
        let rounded = bytes < gb ? max(1, (bytes + mb / 2) / mb) * mb : (bytes * 10 + gb / 2) / gb * gb / 10
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.isAdaptive = false
        formatter.formattingContext = .middleOfSentence
        return formatter.string(fromByteCount: Int64(rounded))
    }

    /// Why a tab sleeps: Zigzag put it to sleep for memory or energy, or you did (Suspend Page).
    enum Cause: Sendable {
        case memory, energy, chosen
    }

    /// Said of a sleeping tab: why, and about how much memory that gave back when Zigzag asked for it and it's known.
    /// One you put to sleep isn't down as memory freed: nothing asked for the memory (#342).
    static func note(_ cause: Cause, freed: UInt64?) -> String {
        if cause == .chosen {
            return String(localized: "You put it to sleep. Loads when you click it.", comment: "Under a sleeping tab's title in its hover card, or its tooltip: you put it to sleep with Suspend Page in its menu, and its page loads again once you click it.")
        }
        let forEnergy = cause == .energy
        if let freed {
            let size = formatted(freed)
            return forEnergy
                ? String(localized: "Asleep to save energy. Freed about \(size).", comment: "Under a sleeping tab's title in its hover card, or its tooltip: Zigzag put it to sleep because it used a lot of energy in the background. The size is how much memory that gave back, like 180 MB.")
                : String(localized: "Asleep to save memory. Freed about \(size).", comment: "Under a sleeping tab's title in its hover card, or its tooltip: Zigzag put it to sleep because it wasn't used for a while or the Mac was low on memory. The size is how much memory that gave back, like 180 MB.")
        }
        return forEnergy
            ? String(localized: "Asleep to save energy.", comment: "Under a sleeping tab's title in its hover card, or its tooltip: Zigzag put it to sleep because it used a lot of energy in the background.")
            : String(localized: "Asleep to save memory.", comment: "Under a sleeping tab's title in its hover card, or its tooltip: Zigzag put it to sleep because it wasn't used for a while or the Mac was low on memory.")
    }
}
