import AppKit
import UniformTypeIdentifiers
import WebKit
import os

/// A File handoff waiting for Zigzag to save the file before it runs the rule.
struct PendingFileHandoff {
    var rule: DownloadRule
    var request: DownloadHandoff.Request
    /// A download follows a Hand Off at once; an older answer is left for the next one.
    var at = Date()
}

final class DownloadItem {
    enum State: Equatable { case downloading, paused, finished, handedOff, failed, cancelled }

    let id = UUID()
    fileprivate(set) var filename: String
    fileprivate(set) var destination: URL?
    fileprivate(set) var state: State = .downloading
    fileprivate(set) var fractionCompleted: Double = 0
    fileprivate(set) var totalBytes: Int64 = 0
    fileprivate(set) var completedBytes: Int64 = 0
    var started = Date()
    /// When it was done; nil until then, and in lists saved before this was kept.
    var finishedAt: Date?
    /// When it came: done, or begun for one that isn't.
    var arrived: Date { finishedAt ?? started }
    /// The window it came from, where it's shown once it's done.
    fileprivate(set) weak var window: NSWindow?
    fileprivate weak var download: WKDownload?
    fileprivate enum BlobRetry { case none, available, starting }
    fileprivate var blobRetry: BlobRetry = .none
    fileprivate var progressObservation: NSKeyValueObservation?
    fileprivate(set) var resumeData: Data?
    /// Paused, and WebKit hasn't answered yet with what's needed to go on.
    fileprivate var isStopping = false
    /// Resume came before that answer: it goes on once it's here.
    fileprivate var resumesOnceStopped = false
    /// What it last went on from, and the size of its part then.
    fileprivate var resumedFrom: (data: Data, size: Int64)?
    /// The file this download replaces once it's done; until then it goes to a hidden file beside it, so a failed
    /// or canceled download never costs you the one you had.
    fileprivate var replaces: URL?
    /// The file an extension said it saved, when this download replaces it: only that same file is replaced, never one
    /// that has taken its name since (#815). Nil when you chose to replace it in the save sheet.
    fileprivate var replacesOwned: FileIdentity?
    /// Where the file comes in under a temporary name ("report.pdf.download") until it's done, when it then takes
    /// `destination`'s name; nil once done, and for a download that replaces a file.
    fileprivate(set) var partial: URL?
    /// What a download that isn't done has on disk: its file under the temporary name, or the hidden one beside the file
    /// it replaces. Nil once the file is whole.
    fileprivate var part: URL?
    /// Which file `part` is. Once that's gone its name is free, and what another download or app puts there isn't ours.
    fileprivate var partIdentity: FileIdentity?
    /// Set by a rule's Open or a click on the row: open the finished file in its default app. Not saved.
    fileprivate(set) var opensWhenFinished = false
    /// A File handoff waiting for this download; nil for a URL handoff. Not saved with the item.
    fileprivate(set) var fileHandoff: PendingFileHandoff?
    /// What a successful handoff did with this file, in `HandoffNotice.line`'s words, for its row in the panel.
    fileprivate(set) var handoffLine: String?
    let sourceURL: URL?
    /// Bytes a second, smoothed over the last few seconds, for "time left".
    fileprivate(set) var speed: Double = 0
    fileprivate var lastSample: (at: Date, bytes: Int64)?
    /// Shown in its window already, so choosing its file doesn't show it again.
    fileprivate var announced = false
    /// Ask Each Time: kept out of the list until its place is chosen, so a cancelled save sheet leaves nothing.
    fileprivate var waitsForSheet = false

    /// Why it stopped, in a few plain words, when it failed ("the connection dropped").
    fileprivate(set) var failure: String?

    /// Finished, but the file isn't where it was saved any more (deleted, or moved in Finder). A handed-off file has
    /// one the same way, whether its state is `.finished` or `.handedOff` (#699).
    var fileIsMissing: Bool {
        guard state == .finished || state == .handedOff, destination != nil else { return false }
        DiskWatch.note()
        return !(destination.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
    }

    /// Why a paused download can't go on for now, in plain words, or nil: its part is on a disk that isn't connected.
    var missingDisk: String? {
        guard state == .paused, let folder = (partial ?? destination)?.deletingLastPathComponent() else { return nil }
        DiskWatch.note()
        return DownloadManager.isOnMissingDisk(folder) ? DownloadManager.folderProblem(folder) : nil
    }

    /// Under way but not yet given its file: waiting on the server's answer, a rule or the save sheet.
    var isStarting: Bool { state == .downloading && destination == nil }

    /// Seconds until done at the current speed, once there's enough to tell.
    var secondsLeft: Double? {
        guard state == .downloading, speed > 1, totalBytes > completedBytes else { return nil }
        return Double(totalBytes - completedBytes) / speed
    }
    /// The data store it came from, so a paused download resumes with the same cookies (a private one's own).
    fileprivate weak var dataStore: WKWebsiteDataStore?
    /// Started by you, from its row or a page's menu: whatever page it comes in on, it asks for itself.
    var startedByYou = false
    /// What its sign-in or certificate sheet is for, while it waits for one.
    fileprivate var asking: AskingLoad?
    /// From a private window: listed only in private windows, and forgotten when the last one closes.
    let isPrivate: Bool
    /// Still under way as the last private window closed: it goes on to its end, listed in no window.
    fileprivate(set) var isForgotten = false
    /// The profile it was downloaded in: only that profile's extensions see it (BridgeDownloads).
    let profile: UUID
    /// From the AI Apps profile (Headless): kept out of your list and the Dock.
    let isForAIApps: Bool

    init(filename: String, sourceURL: URL?, isPrivate: Bool, profile: UUID = Profile.defaultID) {
        self.filename = filename
        self.sourceURL = sourceURL
        self.isPrivate = isPrivate
        self.profile = profile
        isForAIApps = Library.shared.directory.profile(profile)?.isHeadless == true
    }
}

/// What a file is, not only where it is: a new file at the same path has a new inode and birth time, so an
/// extension's "overwrite" replaces the very file it saved and never one that took the name since (#815).
nonisolated struct FileIdentity: Equatable, Sendable {
    let device: UInt64
    let inode: UInt64
    let created: Date?

    /// Nil when nothing is at `url`.
    init?(_ url: URL) {
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.path),
              let inode = (values[.systemFileNumber] as? NSNumber)?.uint64Value,
              let device = (values[.systemNumber] as? NSNumber)?.uint64Value else { return nil }
        self.device = device
        self.inode = inode
        created = values[.creationDate] as? Date
    }

    /// The same file, also after its disk was taken out and put back, which can give the disk another number.
    func isSameFile(as other: FileIdentity?) -> Bool { inode == other?.inode && created == other?.created }
}

/// Files downloaded from pages, saved to the Downloads folder setting unless a rule or a question says otherwise.
final class DownloadManager: NSObject {
    static let shared = DownloadManager()

    private(set) var items: [DownloadItem] = []
    let changed = Signal<DownloadItem?>()

    /// Finished downloads are remembered between launches (never private ones), the newest 50, while the file is there.
    /// Every paused one too, with what WebKit needs to go on from where it stopped; a URL handoff, which has no file,
    /// is kept as the record of where its link went.
    nonisolated private struct Saved: Codable, Sendable {
        var filename: String
        var destination: URL?
        var sourceURL: URL?
        var started: Date
        var totalBytes: Int64
        var completedBytes: Int64?
        var paused: Bool?
        var resumeData: Data?
        /// A paused download that replaces a file goes on into a hidden one beside it; this is the file it takes the
        /// place of once done. Missing in lists saved before it was kept.
        var replaces: URL?
        /// A paused download's file under its temporary name, renamed to `destination` once done. Missing in lists
        /// saved before downloads came in under a temporary name.
        var partial: URL?
        /// The profile it was downloaded in, when that isn't the first: a paused one goes on with that profile's
        /// sign-ins, and only that profile's extensions see it. Missing in lists saved before there were profiles.
        var profile: UUID?
        /// The rule's own line for a handed-off row, so it still says where the file or link went after a relaunch.
        var handoffLine: String?
        /// A URL handoff's record: no file, and kept though there is none. Missing in lists saved before it existed.
        var handedOff: Bool?
        /// When it was done. Missing in lists saved before it was kept.
        var finishedAt: Date?
    }

    nonisolated private struct Stored: Codable, Sendable, VersionedStoreFile {
        static let currentVersion = 1
        var version = 1
        var downloads: [Saved]

        private enum CodingKeys: String, CodingKey { case version, downloads }

        init(downloads: [Saved], version: Int = 1) {
            self.version = version
            self.downloads = downloads
        }

        /// A file from before there was a version is the first shape: a bare list.
        init(from decoder: Decoder) throws {
            if let list = try? decoder.singleValueContainer().decode([Saved].self) {
                version = 1
                downloads = list
                return
            }
            let values = try decoder.container(keyedBy: CodingKeys.self)
            version = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
            downloads = try values.decode([Saved].self, forKey: .downloads)
        }

        /// The first shape stays a bare list, so an older Zigzag still reads it.
        func encode(to encoder: Encoder) throws {
            guard version > 1 else { var list = encoder.singleValueContainer(); try list.encode(downloads); return }
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(version, forKey: .version)
            try values.encode(downloads, forKey: .downloads)
        }
    }

    private let file: URL
    /// What the file was when it was read: unreadable and set aside, a newer Zigzag's and left as it is, or read.
    private(set) var fileStatus = JSONStore.Status.ok

    override convenience init() { self.init(file: Paths.downloads) }

    init(file: URL) {
        self.file = file
        super.init()
        let read = JSONStore.loadVersioned(Stored.self, from: file)
        fileStatus = read.status
        let saved = read.value?.downloads ?? []
        items = saved.compactMap { entry in
            // One whose profile is gone is the first's, as its spaces are.
            let profile = entry.profile.flatMap { Library.shared.directory.profile($0) != nil ? $0 : nil } ?? Profile.defaultID
            // A URL handoff has no file to be gone: the row is the record of where the link went.
            if entry.handedOff == true {
                let item = DownloadItem(filename: entry.filename, sourceURL: entry.sourceURL, isPrivate: false, profile: profile)
                item.started = entry.started
                item.state = .handedOff
                item.handoffLine = entry.handoffLine
                return item
            }
            guard let destination = entry.destination else { return nil }
            let place = entry.paused == true ? entry.partial ?? destination : destination
            // A paused one waits for its disk, and keeps what it needs to go on.
            guard FileManager.default.fileExists(atPath: place.path) || (entry.paused == true && Self.isOnMissingDisk(place)) else { return nil }
            let item = DownloadItem(filename: entry.filename, sourceURL: entry.sourceURL, isPrivate: false, profile: profile)
            item.destination = destination
            item.totalBytes = entry.totalBytes
            item.started = entry.started
            item.handoffLine = entry.handoffLine
            if entry.paused == true {
                item.state = .paused
                item.resumeData = entry.resumeData
                item.replaces = entry.replaces
                item.partial = entry.partial
                item.part = entry.partial ?? destination
                notePart(item)
                // One paused before there were profiles, or in the first, goes on in the first: never in whichever
                // profile's page happens to be in front.
                item.dataStore = Profiles.shared.profile(profile).store
                item.completedBytes = entry.completedBytes ?? 0
                item.fractionCompleted = entry.totalBytes > 0 ? Double(item.completedBytes) / Double(entry.totalBytes) : 0
            } else {
                item.state = .finished
                item.finishedAt = entry.finishedAt
                item.fractionCompleted = 1
                item.completedBytes = entry.totalBytes
            }
            return item
        }
        // Written when a download finishes or the list is cleared, not on every progress tick.
        token = changed.observe { [weak self] item in
            if item == nil || item?.state != .downloading { self?.save() }
        }
    }

    private var token: SignalToken?

    /// Writes the list in order, off the main thread: a paused download's resume data can be megabytes.
    private static let writer = DispatchQueue(label: "wang.zigao.zigzag.downloads.save", qos: .utility)

    /// `waiting`: quitting, so the last list is on disk before Zigzag ends.
    private func save(waiting: Bool = false) {
        // The newest 50 that are done, and every paused one: the list is all that knows what it needs to go on.
        var done = 0
        let kept = items.filter { item in
            guard !item.isPrivate, !item.isForAIApps, [.finished, .paused, .handedOff].contains(item.state) else { return false }
            if item.state != .paused { done += 1 }
            return item.state == .paused || done <= 50
        }.compactMap { item in
            let profile = item.profile == Profile.defaultID ? nil : item.profile
            if item.state == .handedOff {
                // A link sent somewhere else has no file to save; the row is the record.
                return Saved(filename: item.filename, destination: nil, sourceURL: item.sourceURL, started: item.started, totalBytes: 0,
                             completedBytes: nil, paused: nil, resumeData: nil, replaces: nil, partial: nil, profile: profile,
                             handoffLine: item.handoffLine, handedOff: true)
            }
            return item.destination.map {
                Saved(filename: item.filename, destination: $0, sourceURL: item.sourceURL, started: item.started, totalBytes: item.totalBytes,
                      completedBytes: item.completedBytes, paused: item.state == .paused ? true : nil, resumeData: item.state == .paused ? item.resumeData : nil,
                      replaces: item.state == .paused ? item.replaces : nil,
                      partial: item.state == .paused ? item.partial : nil,
                      profile: profile,
                      handoffLine: item.handoffLine, handedOff: nil, finishedAt: item.state == .finished ? item.finishedAt : nil)
            }
        }
        let stored = Stored(downloads: kept), url = file
        if waiting { Self.writer.sync { Self.write(stored, to: url) } } else { Self.writer.async { Self.write(stored, to: url) } }
    }

    /// Writes the list, and once more if the first write fails: a disk that's busy for a moment shouldn't lose it.
    private nonisolated static func write(_ stored: Stored, to url: URL) {
        #if DEBUG
        if let write = debugWriteList {
            if !write(url) { _ = write(url) }
            return
        }
        #endif
        guard let data = JSONStore.encode(stored) else { return }
        if !JSONStore.write(data, to: url, keepingNewerThan: Stored.currentVersion) {
            _ = JSONStore.write(data, to: url, keepingNewerThan: Stored.currentVersion)
        }
    }

    /// Writes the list now and waits for it: when Zigzag quits. The parts of downloads quitting gives up go.
    func finishWriting() {
        for item in items where isLostAtQuit(item) { discardPartial(item) }
        save(waiting: true)
    }

    /// Whether quitting gives this download up: one canceled, one the quit sheet said it cancels, or a private one that
    /// isn't done. A failed one's part stays, as it may be all there is of the file.
    private func isLostAtQuit(_ item: DownloadItem) -> Bool {
        switch item.state {
        case .cancelled: true
        case .paused, .failed: item.isPrivate
        case .downloading: !item.isForAIApps && !pausesForQuit(item)
        case .finished, .handedOff: false
        }
    }

    var activeCount: Int { items.filter { $0.state == .downloading }.count }

    /// The downloads still coming in that quitting pauses and keeps, and the ones it loses: waiting for their place,
    /// made by the page (blob:, data:), or in a private window. AI apps' downloads are never listed, so they aren't
    /// counted.
    var quittingDownloads: (pausing: Int, losing: Int) {
        let active = items.filter { $0.state == .downloading && !$0.isForAIApps }
        let pausing = active.filter(pausesForQuit).count
        return (pausing, active.count - pausing)
    }

    /// The downloads the Dock shows: all but AI apps'.
    private var yourActive: [DownloadItem] { items.filter { $0.state == .downloading && !$0.isForAIApps && !$0.waitsForSheet } }
    var yourActiveCount: Int { yourActive.count }

    /// What a window lists: a private window its own downloads, a normal window everything else but AI apps'.
    func items(isPrivate: Bool) -> [DownloadItem] {
        items.filter { $0.isPrivate == isPrivate && !$0.isForAIApps && !$0.waitsForSheet && !$0.isForgotten }
    }

    /// Goes up as the last private window closes: what was asked for before that shows in no private window after it.
    private(set) var privateSession = 0

    /// The last private window closed: its downloads leave the list. Finished files stay in Downloads; the parts of
    /// ones that stopped go. One still coming in goes on, and leaves once it ends.
    func forgetPrivate() {
        privateSession += 1
        let mine = items.filter(\.isPrivate)
        guard !mine.isEmpty else { return }
        for item in mine {
            if item.state == .downloading { item.isForgotten = true } else { drop(item) }
        }
        changed.send(nil)
    }

    /// Takes a private download off the list, with its part if it isn't done.
    private func drop(_ item: DownloadItem) {
        discardPartial(item)
        items.removeAll { $0 === item }
    }

    /// A private download that outlived its windows leaves once it ends.
    private func dropIfForgotten(_ item: DownloadItem) {
        guard item.isForgotten else { return }
        drop(item)
        changed.send(nil)
    }
    var overallProgress: Double {
        let active = yourActive
        guard !active.isEmpty else { return 1 }
        return active.map(\.fractionCompleted).reduce(0, +) / Double(active.count)
    }

    /// Where downloads go: Downloads unless you picked another folder in Settings (and it's still there).
    static var folder: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: "DownloadFolder"), FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        }
        set {
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            UserDefaults.standard.set(newValue.standardizedFileURL == downloads.standardizedFileURL ? nil : newValue.path, forKey: "DownloadFolder")
        }
    }

    /// Why a download can't be saved into this folder, in plain words naming it as Finder does, or nil when it can:
    /// on a disk that isn't connected (also through a link, like Downloads moved to an external disk), gone, not a
    /// folder, or read-only. `mounted`: the disks mounted now; tests give their own.
    static func folderProblem(_ folder: URL = DownloadManager.folder, mounted: Set<String>? = nil) -> String? {
        let name = FileManager.default.displayName(atPath: folder.path)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) else {
            if isOnMissingDisk(folder, mounted: mounted) {
                return String(localized: "“\(name)” is on a disk that isn’t connected", comment: "Why a download failed, under its name in the downloads panel: its folder, named in quotes, is on an external disk that isn't connected now, like “Downloads” is on a disk that isn’t connected.")
            }
            return String(localized: "“\(name)” isn’t there anymore", comment: "Why a download failed, under its name in the downloads panel: its folder, named in quotes, was moved or deleted, like “Downloads” isn’t there anymore.")
        }
        guard isFolder.boolValue else {
            return String(localized: "“\(name)” isn’t a folder", comment: "Why a download failed, under its name in the downloads panel: what's at its folder's place, named in quotes, is a file, like “Movies” isn’t a folder.")
        }
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            return String(localized: "“\(name)” is read-only", comment: "Why a download failed, under its name in the downloads panel: its folder, named in quotes, can't be saved into, like “Movies” is read-only.")
        }
        return nil
    }

    /// Whether this file or folder isn't there because its disk isn't connected, also through a link.
    static func isOnMissingDisk(_ place: URL, mounted: Set<String>? = nil) -> Bool {
        guard !FileManager.default.fileExists(atPath: place.path), let disk = WebApps.volumeRoot(of: place.path) else { return false }
        return !(mounted ?? WebApps.mountedVolumes()).contains(disk)
    }

    /// Temporary Files for a File handoff (#589), in the system temporary folder, which macOS clears. Never made here.
    static var handoffFolder: URL {
        temporaryBase.appendingPathComponent("Handoffs", isDirectory: true)
    }

    /// Makes the handoff folder, owner-only, for a file about to be saved into it.
    static func ensureHandoffFolder() -> URL {
        Paths.privateDirectory("Handoffs", in: temporaryBase)
    }

    /// The system temporary folder; a test process's own scratch folder, so tests never touch the real one's files.
    private static var temporaryBase: URL {
        #if DEBUG
        if let scratch = DevDefaults.testsScratch { return scratch }
        #endif
        return FileManager.default.temporaryDirectory
    }

    /// The folder a File handoff's download goes to, or nil for Default, which saves to Save downloads to as before.
    static func handoffDestinationFolder(for rule: DownloadRule, ensuringFolder: Bool) -> URL? {
        guard rule.handoffPlace == .temporary else { return nil }
        return ensuringFolder ? ensureHandoffFolder() : handoffFolder
    }

    /// Ask with a save sheet each time instead of saving straight to Downloads.
    static var asksWhereToSave: Bool {
        get { UserDefaults.standard.bool(forKey: "DownloadsAskWhere") }
        set { UserDefaults.standard.set(newValue, forKey: "DownloadsAskWhere") }
    }

    /// A download was accepted, before its file is chosen: the window it came from shows it leaving for Downloads.
    let started = Signal<(DownloadItem, NSWindow?)>()
    /// A download clicked again while it was starting: the window shows that one instead of starting another.
    let broughtForward = Signal<(DownloadItem, NSWindow?)>()
    /// A download that was under way is done: the window it came from shows it there (#586).
    let finished = Signal<DownloadItem>()
    /// A handoff returned `.handedOff`: the sidebar's downloads ring answers, and the Dock when Zigzag is behind.
    let handoffCompleted = Signal<DownloadItem>()
    private var windows: [ObjectIdentifier: NSWindow] = [:]
    /// The page's site at download start, and whether you clicked: the tab may have navigated by the time the
    /// destination is decided, and they decide whether cookies may go along.
    private var links: [ObjectIdentifier: PageLink] = [:]
    /// The folder the last save sheet was pointed at, to start there next time.
    private var lastFolder: URL?

    /// Where a download was already told to go (Save Page As picked the place), so it isn't asked again.
    private var chosenDestinations: [ObjectIdentifier: URL] = [:]
    /// The file an extension saved at that place, which the download may replace only while it is still that file.
    private var ownedDestinations: [ObjectIdentifier: FileIdentity] = [:]
    /// Downloads from a page a rule opened; that rule mustn't take the file too.
    private var ruleOpenedDownloads: Set<ObjectIdentifier> = []
    /// Downloads whose handoff question was put off; don't ask the same rule again.
    private var ruleDeclinedDownloads: Set<ObjectIdentifier> = []
    /// File handoffs a tab or pop-up answered before WebKit made its download, by the page's web view.
    private var pendingFileHandoffs: [ObjectIdentifier: [PendingFileHandoff]] = [:]

    /// A tab or pop-up answered Hand Off for a File rule: let the download run, and this rule takes the saved file.
    func expectFileHandoff(_ rule: DownloadRule, request: DownloadHandoff.Request, from webView: WKWebView?) {
        guard let webView else { return }
        let key = ObjectIdentifier(webView)
        let cutoff = Date().addingTimeInterval(-60)
        var waiting = (pendingFileHandoffs[key] ?? []).filter { $0.at > cutoff }
        waiting.append(PendingFileHandoff(rule: rule, request: request))
        pendingFileHandoffs[key] = waiting
    }

    /// The site refused the download a File handoff was waiting for: it won't come.
    func dropFileHandoff(for url: URL, from webView: WKWebView) {
        let key = ObjectIdentifier(webView)
        let waiting = (pendingFileHandoffs[key] ?? []).filter { $0.request.url != url }
        pendingFileHandoffs[key] = waiting.isEmpty ? nil : waiting
    }

    #if DEBUG
    func debugPendingFileHandoffs(from webView: WKWebView) -> [URL] { (pendingFileHandoffs[ObjectIdentifier(webView)] ?? []).map(\.request.url) }
    func debugSetFileHandoff(_ handoff: PendingFileHandoff?, on item: DownloadItem) { item.fileHandoff = handoff }
    func debugSetState(_ state: DownloadItem.State, of item: DownloadItem) { item.state = state }
    /// For tests: says a download changed as its own state change would, without finishing it.
    func debugChanged(_ item: DownloadItem) { changed.send(item) }
    func debugSetHandoffLine(_ line: String?, of item: DownloadItem) { item.handoffLine = line }
    func debugHasHiddenPage(_ item: DownloadItem) -> Bool { helpers[item.id] != nil }
    func debugHasResumeData(_ item: DownloadItem) -> Bool { item.resumeData != nil }
    func debugSetFailure(_ failure: String?, of item: DownloadItem) { item.failure = failure }
    /// For tests: writes the saved list now, waiting for it, so a fresh manager can read it.
    func debugSaveNow() { save(waiting: true) }
    /// For tests: stands in for writing the saved list, returning whether it reached disk.
    nonisolated(unsafe) static var debugWriteList: (@Sendable (URL) -> Bool)?
    func debugMoveOutOfHandoffFolder(_ item: DownloadItem) { moveOutOfHandoffFolder(item) }
    func debugSetProgress(_ completed: Int64, of total: Int64, speed: Double = 0, on item: DownloadItem) {
        item.completedBytes = completed
        item.totalBytes = total
        item.fractionCompleted = total > 0 ? Double(completed) / Double(total) : 0
        item.speed = speed
    }
    func debugSetDestination(_ url: URL?, of item: DownloadItem) { item.destination = url }
    func debugSetPartial(_ url: URL?, of item: DownloadItem) {
        item.partial = url
        item.part = url
        notePart(item)
    }
    /// For tests: lists these downloads instead, and gives back the ones it listed.
    @discardableResult
    func debugReplaceItems(with list: [DownloadItem]) -> [DownloadItem] {
        let was = items
        items = list
        changed.send(nil)
        return was
    }
    /// For tests: a download listed as if it had just started.
    func debugAdd(_ item: DownloadItem) {
        items.insert(item, at: 0)
        changed.send(item)
    }
    func debugPromiseOpen(_ on: Bool, on item: DownloadItem) { item.opensWhenFinished = on }
    /// What was opened, instead of opening it: a row's click, and the finish path run without a download
    /// (`debugFinish`).
    static var debugOpened: ((URL) -> Void)?
    /// What was shown in Finder, instead of showing it: a row's Show in Finder button.
    static var debugRevealed: ((URL) -> Void)?
    /// The file chosen in the save sheet, for a test: the sheet isn't shown, and this gets the name and window.
    static var debugAskWhere: (@MainActor (String, NSWindow?) async -> URL?)?
    /// Test cancellation between a failed blob read and the replacement transfer.
    var debugRetryingBlob: ((DownloadItem) -> Void)?
    /// The last step of `downloadDidFinish`, for a test: the item is finished, and opens if it was promised to.
    func debugFinish(_ item: DownloadItem) {
        item.state = .finished
        item.finishedAt = Date()
        item.fractionCompleted = 1
        changed.send(item)
        openAndHandOff(item)
    }
    func debugInsert(_ item: DownloadItem) { items.insert(item, at: 0) }
    func debugRemove(_ item: DownloadItem) { items.removeAll { $0 === item } }
    #endif

    /// The File handoff waiting for this download, matched by its address, before or after redirects. Never another
    /// download's, so a handoff whose download never started can't take a later file.
    private func takeFileHandoff(for download: WKDownload, response: URLResponse) -> PendingFileHandoff? {
        guard let webView = download.webView else { return nil }
        let key = ObjectIdentifier(webView)
        let cutoff = Date().addingTimeInterval(-60)
        var waiting = (pendingFileHandoffs[key] ?? []).filter { $0.at > cutoff }
        let addresses = [download.originalRequest?.url, response.url].compactMap { $0 }
        guard let index = waiting.firstIndex(where: { addresses.contains($0.request.url) }) else {
            pendingFileHandoffs[key] = waiting.isEmpty ? nil : waiting
            return nil
        }
        var pending = waiting.remove(at: index)
        // Answered at the click, before the server said what the file is.
        if pending.request.mime.isEmpty { pending.request.mime = (response.mimeType ?? "").lowercased() }
        pendingFileHandoffs[key] = waiting.isEmpty ? nil : waiting
        return pending
    }

    /// A Firefox package coming in from a page (the store's Add to Firefox): it is installed, not kept. The file is
    /// temporary, and the window and profile are the ones the page was in, for the install sheet.
    private struct PendingExtensionInstall {
        let file: URL
        weak var window: NSWindow?
        let profile: UUID
        /// The sha256 AMO's API publishes for the file; the bytes must match it.
        let hash: String
        /// AMO's ID for the add-on, for a package that names none itself.
        let storeID: String?
    }
    private var pendingExtensionInstalls: [ObjectIdentifier: PendingExtensionInstall] = [:]
    /// Downloads a click on AMO's button started, with the file AMO's API named for them at the click.
    private var addonsFiles: [ObjectIdentifier: ExtensionStore.PublishedAddonsFile] = [:]

    private static func isPrivate(_ download: WKDownload) -> Bool { isPrivate(page: download.webView) }

    /// A download whose page is gone can't say where it came from, so it's taken as private: no address kept.
    static func isPrivate(page: WKWebView?) -> Bool {
        page.map { !$0.configuration.websiteDataStore.isPersistent } ?? true
    }

@discardableResult
    func track(_ download: WKDownload, window: NSWindow?, saveTo destination: URL? = nil, replacing owned: FileIdentity? = nil,
               extensionBlob: Bool = false, openedByRule: Bool = false, rulesAlreadyDeclined: Bool = false,
               addonsFile: ExtensionStore.PublishedAddonsFile? = nil, link: PageLink? = nil, profile: UUID? = nil, isForgotten: Bool = false) -> DownloadItem {
        let identifier = ObjectIdentifier(download)
        if let addonsFile { addonsFiles[identifier] = addonsFile } else { addonsFiles.removeValue(forKey: identifier) }
        if openedByRule { ruleOpenedDownloads.insert(identifier) } else { ruleOpenedDownloads.remove(identifier) }
        if rulesAlreadyDeclined { ruleDeclinedDownloads.insert(identifier) } else { ruleDeclinedDownloads.remove(identifier) }
        if let destination { chosenDestinations[ObjectIdentifier(download)] = destination }
        if let owned { ownedDestinations[ObjectIdentifier(download)] = owned }
        download.delegate = self
        if let window { windows[ObjectIdentifier(download)] = window }
        let referrer = download.originalRequest?.value(forHTTPHeaderField: "Referer").flatMap { URL(string: $0) }
        links[identifier] = PageLink(site: link?.site ?? SiteOrigin.of(referrer) ?? SiteOrigin.of(download.webView?.url),
                                     wasClicked: link?.wasClicked ?? false, askedRule: link?.askedRule)
        let isPrivate = Self.isPrivate(download)
        let item = DownloadItem(filename: download.originalRequest?.url?.lastPathComponent ?? "Download",
                                sourceURL: download.webView == nil ? nil : download.originalRequest?.url,
                                isPrivate: isPrivate, profile: profile ?? Profiles.shared.profile(ofPage: download.webView).id)
        item.dataStore = download.webView?.configuration.websiteDataStore
        item.isForgotten = isForgotten
        if extensionBlob { item.blobRetry = .available }
        item.waitsForSheet = addonsFile == nil && destination == nil && Self.asksWhereToSave
        attach(download, to: item)
        items.insert(item, at: 0)
        changed.send(item)
        // Shown at once, before the server answers; an Add to Firefox file goes to the install sheet instead, and
        // Ask Each Time shows it once a place is chosen.
        if addonsFile == nil, !item.waitsForSheet { announce(item, in: window) }
        return item
    }

    private func announce(_ item: DownloadItem, in window: NSWindow?) {
        item.announced = true
        if !item.isForgotten { started.send((item, window)) }
    }

    /// Runs `then` on the next turn once `download` no longer waits for Ask Each Time's save sheet: answered,
    /// cancelled or failed. A window holding only the download stays until then, so the sheet isn't closed with it (#726).
    func afterAsked(_ download: WKDownload, _ then: @escaping () -> Void) {
        final class Waiting { var token: SignalToken? }
        let waiting = Waiting()
        let check = { [weak self, weak download] in
            if let self, let download, self.item(for: download)?.waitsForSheet == true { return }
            waiting.token?.cancel()
            waiting.token = nil
            DispatchQueue.main.async(execute: then)
        }
        guard item(for: download)?.waitsForSheet == true else { return check() }
        waiting.token = changed.observe { _ in if waiting.token != nil { check() } }
    }

    /// The download of `url` this page started that is still waiting for its file, shown again instead of a second
    /// one: a second click while the server is slow to answer doesn't save the file twice.
    func bringForwardStarting(_ url: URL, in webView: WKWebView) -> Bool {
        guard let item = items.first(where: { $0.isStarting && ($0.announced || $0.waitsForSheet) && $0.sourceURL == url && $0.download?.webView === webView }) else { return false }
        // Its save sheet is up or on its way: that is the answer to the click.
        if item.waitsForSheet { return true }
        broughtForward.send((item, item.download.flatMap { windows[ObjectIdentifier($0)] } ?? webView.window))
        return true
    }

    /// Follows a download's progress on its row: the first attempt, or the same row after a resume.
    private func attach(_ download: WKDownload, to item: DownloadItem) {
        item.download = download
        item.partIdentity = nil
        // A fast download reports hundreds of times a second; the row, the Dock and every window hear of it four
        // times a second, which is as often as anyone can read it. The throttle sends the last sample of a burst
        // when its interval ends, so a download WebKit stops reporting on still shows the progress it reached
        // rather than the value from a quarter of a second before it stalled.
        let throttle = ProgressThrottle { [weak self, weak item, weak download] sample in
            DispatchQueue.main.async {
                // One held back past the end, or from before a resume, never overwrites the row.
                guard let item, let download, item.download === download, item.state == .downloading || item.state == .paused else { return }
                let now = Date()
                if let last = item.lastSample {
                    let elapsed = now.timeIntervalSince(last.at)
                    if elapsed >= 0.5 {
                        let instant = Double(max(0, sample.completed - last.bytes)) / elapsed
                        item.speed = item.speed == 0 ? instant : item.speed * 0.75 + instant * 0.25
                        item.lastSample = (now, sample.completed)
                    }
                } else {
                    item.lastSample = (now, sample.completed)
                }
                item.fractionCompleted = sample.fraction
                item.completedBytes = sample.completed
                item.totalBytes = sample.total
                // Now, as its disk may be gone by the time it stops.
                if item.partIdentity == nil { self?.notePart(item) }
                self?.changed.send(item)
            }
        }
        // The bytes, not the fraction: a server that doesn't say the size leaves the fraction at 0 until the end (#1040).
        item.progressObservation = download.progress.observe(\.completedUnitCount) { progress, _ in
            throttle.report(ProgressThrottle.Sample(
                fraction: progress.fractionCompleted,
                completed: progress.completedUnitCount,
                total: progress.totalUnitCount
            ))
        }
    }

    private func item(for download: WKDownload) -> DownloadItem? {
        items.first { $0.download === download }
    }

    /// A File handoff that won't run: it is forgotten, and the failure is said once.
    private func failFileHandoff(_ item: DownloadItem) {
        guard let handoff = item.fileHandoff else { return }
        item.fileHandoff = nil
        DownloadHandoff.report(.failed(String(localized: "The download didn’t finish.", comment: "Why a File handoff didn't run: the download failed or was cancelled.")),
                               rule: handoff.rule, request: handoff.request)
    }

    /// A download given up on: the part already downloaded goes too, never another file that has its name since.
    private func discardPartial(_ item: DownloadItem) {
        item.resumeData = nil
        item.resumesOnceStopped = false
        helpers[item.id] = nil
        guard let part = item.part else { return }
        // Still coming in: the file there is the one being written.
        if item.state == .downloading { notePart(item) }
        if item.partIdentity?.isSameFile(as: FileIdentity(part)) == true { try? FileManager.default.removeItem(at: part) }
    }

    /// Notes which file a download's part is, while it's there.
    private func notePart(_ item: DownloadItem) {
        if let part = item.part, let identity = FileIdentity(part) { item.partIdentity = identity }
    }

    /// The transfer stopped: keeps what's needed to go on, if anything, and notes the part it left.
    private func stopped(_ item: DownloadItem, resumeData: Data?) {
        item.resumeData = Self.resumeData(of: item, given: resumeData)
        notePart(item)
    }

    func cancel(_ item: DownloadItem) {
        // Stopped: nothing opens later.
        item.fileHandoff = nil
        item.opensWhenFinished = false
        let startingBlob = item.blobRetry == .starting
        item.blobRetry = .none
        if item.state == .paused || startingBlob {
            discardPartial(item)
            item.state = .cancelled
            changed.send(item)
            return
        }
        stopAsking(item)
        item.download?.cancel { [weak self] data in
            MainActor.assumeIsolated {
                self?.stopped(item, resumeData: data)
                item.state = .cancelled
                self?.changed.send(item)
                self?.dropIfForgotten(item)
            }
        }
    }

    /// The download stopped: its sign-in or certificate sheet goes with it.
    private func stopAsking(_ item: DownloadItem) {
        guard let asking = item.asking else { return }
        item.asking = nil
        AuthenticationPrompt.end(asking)
    }

    /// Takes what a stopped download goes on from, kept aside until more of the file has come.
    private static func takeResumeData(of item: DownloadItem) -> Data? {
        let data = item.resumeData
        item.resumeData = nil
        item.resumedFrom = data.flatMap { data in partSize(of: item).map { (data, $0) } }
        return data
    }

    /// What a download that stopped goes on from. When nothing has come since it was last started, that's what it had
    /// then: WebKit gives none, or data that counts the part twice.
    private static func resumeData(of item: DownloadItem, given data: Data?) -> Data? {
        guard let from = item.resumedFrom, from.size == partSize(of: item) else { return data }
        return from.data
    }

    private static func partSize(of item: DownloadItem) -> Int64? {
        guard let part = item.part else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: part.path))?[.size] as? Int64
    }

    /// Whether a download can stop for now and go on later: one fetched from a web address. A file the page made
    /// itself (blob:, data:) can only be canceled.
    /// Not before the file has started to come: until then there is nothing to keep, and Cancel is the one choice.
    func canPause(_ item: DownloadItem) -> Bool {
        item.state == .downloading && !item.isStarting && item.completedBytes > 0
            && ["http", "https"].contains(item.sourceURL?.scheme?.lowercased() ?? "")
    }

    /// Whether a download can go on where it stopped: a paused one, or a failed one with resume data.
    func canResume(_ item: DownloadItem) -> Bool {
        item.state == .paused || (item.state == .failed && item.resumeData != nil)
    }

    /// Stops a download where it is, keeping what's arrived so far when the server lets it go on from there.
    func pause(_ item: DownloadItem) {
        guard canPause(item), let download = item.download else { return }
        markPaused(item)
        stopAsking(item)
        changed.send(item)
        stop(download, of: item) { [weak self] in
            self?.changed.send(item)
            if item.resumesOnceStopped { self?.resume(item) }
        }
    }

    private func markPaused(_ item: DownloadItem) {
        item.state = .paused
        item.progressObservation = nil
        item.speed = 0
        item.lastSample = nil
    }

    /// Stops the transfer of a paused download; `then` runs once WebKit has given what's needed to go on, if it can.
    private func stop(_ download: WKDownload, of item: DownloadItem, then: @escaping () -> Void) {
        item.isStopping = true
        item.resumesOnceStopped = false
        download.cancel { [weak self] data in
            MainActor.assumeIsolated {
                item.isStopping = false
                // Canceled meanwhile, its part is gone and there's nothing to go on from.
                if item.state == .paused { self?.stopped(item, resumeData: data) }
                then()
            }
        }
    }

    /// Whether quitting pauses this download and writes it down: one from a web address, already under way, not in a
    /// private window and not for AI apps (neither is ever saved).
    private func pausesForQuit(_ item: DownloadItem) -> Bool {
        !item.isPrivate && !item.isForAIApps && canPause(item)
    }

    /// Quitting: every download that can pause and be kept stops where it is, and is written down with what's needed to
    /// go on after the next launch. `done` runs once they've all stopped, or after two seconds at most.
    func pauseAllForQuit(then done: @escaping () -> Void) {
        final class Countdown { var left = 0; var finished = false }
        let countdown = Countdown()
        let finish = { [weak self] in
            guard !countdown.finished else { return }
            countdown.finished = true
            self?.save(waiting: true)
            done()
        }
        // One just paused, with Resume pressed since, stays paused: started again now, it would be left out of what's saved.
        for item in items { item.resumesOnceStopped = false }
        for item in items where pausesForQuit(item) {
            markPaused(item)
            guard let download = item.download else { continue }
            countdown.left += 1
            stop(download, of: item) {
                countdown.left -= 1
                if countdown.left == 0 { finish() }
            }
        }
        if countdown.left == 0 { finish(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish() }
    }

    /// Goes on with a paused download in the same row: from where it stopped, or from the start when the server
    /// doesn't allow picking up partway.
    func resume(_ item: DownloadItem) {
        guard item.state == .paused else { return }
        // Without WebKit's answer to the pause it would start over.
        guard !item.isStopping else { item.resumesOnceStopped = true; return }
        // Tried without its disk, it would fail and lose what it needs to go on; the row says what it waits for.
        guard item.missingDisk == nil else { changed.send(item); return }
        guard let webView = webView(for: item) else { return }
        item.state = .downloading
        item.startedByYou = true
        changed.send(item)
        let attach: @MainActor (WKDownload) -> Void = { [weak self] download in
            MainActor.assumeIsolated {
                download.delegate = self
                self?.attach(download, to: item)
                self?.changed.send(item)
            }
        }
        if let data = Self.takeResumeData(of: item) {
            webView.resumeDownload(fromResumeData: data, completionHandler: attach)
        } else if let url = item.sourceURL {
            // Starting over: the new copy goes to the same file.
            item.completedBytes = 0
            item.fractionCompleted = 0
            webView.startDownload(using: URLRequest(url: url), completionHandler: attach)
        }
    }

    /// A web view to resume in: one from a window of the same kind, else a hidden one on the download's own data
    /// store, kept until the download ends.
    /// A page to fetch it with on its own data store: an open tab of the same kind, else a hidden one, so a private
    /// download never uses another session's cookies.
    func webView(for item: DownloadItem) -> WKWebView? {
        guard let store = Self.store(for: item.dataStore, isPrivate: item.isPrivate, profile: item.profile) else { return nil }
        if let open = WindowManager.shared.controllers.first(where: { $0.tabManager.isPrivate == item.isPrivate })?.selectedWebView,
           open.configuration.websiteDataStore === store {
            return open
        }
        if let helper = helpers[item.id] { return helper }
        let configuration = WebKitSetup.newConfiguration()
        configuration.websiteDataStore = store
        let hidden = WKWebView(frame: .zero, configuration: configuration)
        helpers[item.id] = hidden
        return hidden
    }

    private var helpers: [UUID: WKWebView] = [:]

    /// The store a download is fetched again in: the one it was made in while that's still here, else its profile's
    /// (a download listed from before Zigzag started), never the store of whichever page is in front, which may be
    /// another profile's sign-ins. None for a private window's that's gone, or a profile that's been removed.
    static func store(for made: WKWebsiteDataStore?, isPrivate: Bool, profile: UUID) -> WKWebsiteDataStore? {
        if let made { return made }
        guard !isPrivate else { return nil }
        return Profiles.shared.listed(profile)?.store
    }

    func reveal(_ item: DownloadItem) {
        // Still coming in: the file under its temporary name.
        let partial = item.partial.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        guard let url = partial ?? item.destination else { return }
        #if DEBUG
        if let debugRevealed = Self.debugRevealed { debugRevealed(url); return }
        #endif
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// A click on a row: opens a finished file, or one still coming in when it finishes. False when nothing will open.
    /// A handed-off file opens like a finished one; a handed-off link has no file to open (#699).
    @discardableResult
    func open(_ item: DownloadItem) -> Bool {
        switch item.state {
        case .finished, .handedOff:
            guard let url = item.destination else { return false }
            #if DEBUG
            if let debugOpened = Self.debugOpened { debugOpened(url); return true }
            #endif
            NSWorkspace.shared.open(url)
            return true
        case .downloading, .paused:
            return queueToOpen(item)
        case .failed, .cancelled:
            return false
        }
    }

    /// Whether a click can have it open when it finishes: still coming in, and neither its name nor the file it's
    /// saved as is a type Open refuses.
    static func mayPromiseOpen(_ item: DownloadItem) -> Bool {
        guard item.state == .downloading || item.state == .paused else { return false }
        return !([item.filename] + [item.destination?.lastPathComponent].compactMap { $0 }).contains { DownloadOpening.isRefused(filename: $0) }
    }

    /// Opens the file when it finishes. False for a refused type or a download not coming in.
    @discardableResult
    func queueToOpen(_ item: DownloadItem) -> Bool {
        guard Self.mayPromiseOpen(item) else { return false }
        item.opensWhenFinished = true
        changed.send(item)
        return true
    }

    /// Fetches a finished file again after it was deleted or moved, in the same place in the list.
    /// False when it can't be fetched again (not from the web, or a private window that's gone). `window`: where it was
    /// asked for, which shows it.
    @discardableResult
    func downloadAgain(_ item: DownloadItem, in window: NSWindow?) -> Bool {
        guard let url = item.sourceURL, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let webView = webView(for: item) else { return false }
        webView.startDownload(using: URLRequest(url: url), completionHandler: replace(item, from: webView, in: window))
        return true
    }

    /// Starts a failed or cancelled download again: from where it stopped when the server allows, in the same row
    /// and into the same file (WebKit doesn't ask where to save a resumed download), else from the start, the new
    /// attempt taking the old row's place and shown in `window`, where it was asked for.
    @discardableResult
    func retry(_ item: DownloadItem, in window: NSWindow? = nil) -> Bool {
        // A new attempt hasn't been handed off.
        item.handoffLine = nil
        guard canRetry(item), let webView = webView(for: item) else { return false }
        if let data = Self.takeResumeData(of: item) {
            item.failure = nil
            item.state = .downloading
            item.startedByYou = true
            changed.send(item)
            webView.resumeDownload(fromResumeData: data) { [weak self] download in
                MainActor.assumeIsolated {
                    download.delegate = self
                    self?.attach(download, to: item)
                    self?.changed.send(item)
                }
            }
        } else if let url = item.sourceURL {
            webView.startDownload(using: URLRequest(url: url), completionHandler: replace(item, from: webView, in: window))
        }
        return true
    }

    /// The new attempt takes the old row's place, keeping the hidden page it runs on (if any) until it's done.
    private func replace(_ item: DownloadItem, from webView: WKWebView, in window: NSWindow?) -> @MainActor (WKDownload) -> Void {
        let session = privateSession
        return { [weak self, weak window] download in
            MainActor.assumeIsolated {
                guard let self else { return }
                let helper = self.helpers.removeValue(forKey: item.id)
                // Started over: the part a failed or cancelled attempt left goes, so its name is free again.
                if [.failed, .cancelled].contains(item.state) { self.discardPartial(item) }
                self.items.removeAll { $0 === item }
                // The last private window may have closed before WebKit answered.
                let new = self.track(download, window: window ?? webView.window, isForgotten: item.isPrivate && session != self.privateSession)
                new.startedByYou = true
                if let helper { self.helpers[new.id] = helper }
            }
        }
    }

    /// What went wrong, the way you'd say it.
    static func reason(for error: Error) -> String? {
        let error = error as NSError
        if error.domain == NSURLErrorDomain {
            switch error.code {
            case NSURLErrorNotConnectedToInternet: return String(localized: "You’re offline", comment: "Why a download failed, under its name in the downloads panel.")
            case NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorCannotConnectToHost: return String(localized: "The connection dropped", comment: "Why a download failed, under its name in the downloads panel. Also the title of the page Zigzag shows when a page can't load.")
            case NSURLErrorCannotCreateFile, NSURLErrorCannotWriteToFile, NSURLErrorCannotOpenFile:
                return String(localized: "Couldn’t save it in that folder", comment: "Why a download failed, under its name in the downloads panel.")
            case NSURLErrorBadServerResponse, NSURLErrorResourceUnavailable, NSURLErrorFileDoesNotExist: return String(localized: "The site couldn’t send it", comment: "Why a download failed, under its name in the downloads panel.")
            case NSURLErrorUserAuthenticationRequired, NSURLErrorNoPermissionsToReadFile: return String(localized: "The site refused it", comment: "Why a download failed, under its name in the downloads panel.")
            default: break
            }
        }
        if (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC)) || (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError) {
            return String(localized: "Not enough space on your Mac", comment: "Why a download failed, under its name in the downloads panel.")
        }
        return nil
    }

    /// What a failed download's row says under its name: what's wrong with the folder it was saving into, looked at
    /// as it fails, so a disk ejected partway through is named too; WebKit's error names neither the folder nor why
    /// (#588). Then what the error itself says.
    static func failure(_ error: Error, savingInto folder: URL?) -> String? {
        folder.flatMap { folderProblem($0) } ?? reason(for: error)
    }

    /// A file the page made itself (blob:, data:) can't be fetched again.
    var canRetry: (DownloadItem) -> Bool {
        { $0.resumeData != nil || ["http", "https"].contains($0.sourceURL?.scheme?.lowercased() ?? "") }
    }

    func remove(_ item: DownloadItem) {
        item.fileHandoff = nil
        item.opensWhenFinished = false
        if item.state == .downloading { cancel(item) }
        if [.paused, .cancelled, .failed].contains(item.state) { discardPartial(item) }
        helpers[item.id] = nil
        items.removeAll { $0 === item }
        changed.send(nil)
    }

    func clearFinished(isPrivate: Bool) {
        // Paused downloads stay, like ones still running: Clear never throws away a half-finished file. One that was
        // canceled or failed is given up for good, and the part it left behind goes with it.
        let cleared = items.filter { ![.downloading, .paused].contains($0.state) && $0.isPrivate == isPrivate }
        for item in cleared where [.cancelled, .failed].contains(item.state) { discardPartial(item) }
        for item in cleared { helpers[item.id] = nil }
        items.removeAll { item in cleared.contains { $0 === item } }
        changed.send(nil)
    }

    /// Makes a site's filename safe: no "/" or ":", no control characters, and no invisible characters that reorder
    /// or hide text (a right-to-left override makes "invoice\u{202E}fdp.exe" read as "invoiceexe.pdf"; zero-width
    /// spaces hide between letters). Never a leading dot, never empty.
    nonisolated static func safeFilename(_ filename: String) -> String {
        let name = DownloadTokens.safeName(filename)
        return name.isEmpty ? "Download" : name
    }

    /// AI apps' downloads folder, in their profile's data; nil for yours.
    static func aiAppsFolder(for item: DownloadItem?) -> URL? {
        guard let item, item.isForAIApps else { return nil }
        let folder = Profiles.folder(of: item.profile).appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A free name in Downloads, also avoiding names given to downloads still in progress (their files don't
    /// exist yet), so two "report.pdf"s started together don't collide.
    static func uniqueDestination(for filename: String, avoiding taken: Set<String> = []) -> URL {
        uniqueDestination(for: filename, in: Self.folder, avoiding: taken)
    }

    /// Same, in the rule's folder.
    /// `foldingCase` overrides what the folder's volume answers, so both sides of the case rule can be tested anywhere;
    /// in production it is left out and the volume decides.
    static func uniqueDestination(for filename: String, in folder: URL, avoiding taken: Set<String> = [],
                                  foldingCase: Bool? = nil) -> URL {
        let safe = safeFilename(filename)
        let base = (safe as NSString).deletingPathExtension
        let ext = (safe as NSString).pathExtension
        // The volume decides: on one that ignores case, "Report.pdf" and "report.pdf" are one name. Files on disk
        // already answer that way; downloads still coming in have no file to ask, so their paths are folded here.
        let ignoringCase = foldingCase ?? ignoresCase(folder)
        func key(_ path: String) -> String { ignoringCase ? path.folding(options: .caseInsensitive, locale: nil) : path }
        let inProgress = Set(taken.map(key))
        var candidate = folder.appendingPathComponent(fitting(base, extension: ext))
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) || inProgress.contains(key(candidate.path)) {
            candidate = folder.appendingPathComponent(fitting(base, counter: n, extension: ext))
            n += 1
        }
        return candidate
    }

    /// The longest file name APFS and HFS+ keep, in UTF-8 bytes.
    private static let nameLimit = 255

    /// `base`, its extension whole and the counter if any, cut down to `nameLimit` bytes without splitting a
    /// character: a name at the limit plus " 2" would otherwise be handed to WebKit, whose write then fails.
    private static func fitting(_ base: String, counter: Int? = nil, extension ext: String) -> String {
        let suffix = counter.map { " \($0)" } ?? ""
        let extPart = ext.isEmpty ? "" : "." + ext
        let room = nameLimit - suffix.utf8.count - extPart.utf8.count
        guard room > 0 else { return shortened(base + extPart, to: nameLimit - suffix.utf8.count) + suffix }
        return shortened(base, to: room) + suffix + extPart
    }

    /// The longest prefix of `name` that fits `bytes`, never cutting a character in half or ending in a space.
    private static func shortened(_ name: String, to bytes: Int) -> String {
        var prefix = ""
        var used = 0
        for character in name {
            let size = String(character).utf8.count
            if used + size > bytes { break }
            used += size
            prefix.append(character)
        }
        let trimmed = prefix.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        // Nothing of the name fits: a name still has to be a name.
        return bytes > 0 ? String("Download".prefix(bytes)) : ""
    }

    /// Whether the folder's volume ignores case, so two names that differ only in case are one name there. A folder
    /// that isn't there yet is looked at on the volume of the nearest folder that is; one with nothing above it is
    /// the default, case-insensitive APFS.
    private static func ignoresCase(_ folder: URL) -> Bool {
        var url = folder.standardizedFileURL
        while !FileManager.default.fileExists(atPath: url.path) {
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { return true }
            url = parent
        }
        let values = try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return values?.volumeSupportsCaseSensitiveNames != true
    }

    /// Temporary Files for an Open rule: Zigzag's own 0700 folder in the system temporary directory, which macOS clears.
    static var openFolder: URL {
        Paths.privateDirectory(openFolderName, in: FileManager.default.temporaryDirectory)
    }

    private static let openFolderName = "Open Downloads"

    /// Asked of every finished file, so the folder isn't made for it.
    private static func isInOpenFolder(_ file: URL) -> Bool {
        file.deletingLastPathComponent().standardizedFileURL
            == FileManager.default.temporaryDirectory.appendingPathComponent(openFolderName, isDirectory: true).standardizedFileURL
    }

    /// A destination rule's save location, de-duplicated. Nil when a Save rule's folder is gone, so the setting decides
    /// as if no rule matched. `canOpen` is false in a private window for a rule not allowed there: still saved, never opened.
    static func place(for destination: DownloadDestination, folder: String, filename: String,
                      avoiding taken: Set<String> = [], canOpen: Bool = true) -> (destination: URL, openWhenFinished: Bool)? {
        switch destination {
        case .folder:
            let path = (folder as NSString).expandingTildeInPath
            guard !path.isEmpty else { return nil }
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
            return (uniqueDestination(for: filename, in: URL(fileURLWithPath: path, isDirectory: true), avoiding: taken), false)
        case .open(let temporary):
            // Final check: apps, scripts, installers and archives are saved, never opened.
            let mayOpen = canOpen && !DownloadOpening.isRefused(filename: filename)
            if temporary {
                // Only a file that will open waits where macOS clears it; any other is kept where Save downloads to says.
                guard mayOpen, hasApp(for: filename) else { return (uniqueDestination(for: filename, avoiding: taken), mayOpen) }
                return (uniqueDestination(for: filename, in: openFolder, avoiding: taken), true)
            }
            // Custom's folder, or Save downloads to on Default or when Custom's folder is gone (a disk ejected): it still opens.
            let path = (folder as NSString).expandingTildeInPath
            var isFolder: ObjCBool = false
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
                return (uniqueDestination(for: filename, avoiding: taken), mayOpen)
            }
            return (uniqueDestination(for: filename, in: URL(fileURLWithPath: path, isDirectory: true), avoiding: taken), mayOpen)
        }
    }

    /// Whether some app on this Mac opens files with this name's extension.
    static func hasApp(for filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return NSWorkspace.shared.urlForApplication(toOpen: type) != nil
    }

    /// The first destination rule for this file. Tokens in its folder are filled from this download before `place`
    /// decides.
    private static func rulePlace(url: URL, filename: String, response: URLResponse, download: WKDownload,
                                  avoiding taken: Set<String>) -> (destination: URL, openWhenFinished: Bool)? {
        let owner = (download.webView as? BrowserWebView)?.owner
        guard let (rule, wanted) = DownloadRulesStore.shared.destination(for: url, filename: filename,
                                                                          in: download.webView.map { Profiles.shared.profile(ofPage: $0) }) else { return nil }
        let values = HandoffValues(link: url,
                                   referrer: download.originalRequest?.value(forHTTPHeaderField: "Referer").flatMap { URL(string: $0) },
                                   filename: filename, mime: response.mimeType ?? "",
                                   space: owner.flatMap { Library.shared.space($0.spaceID)?.name } ?? "")
        return place(for: wanted, folder: DownloadTokens.expand(rule.action.destinationFolder, with: values, asFolderNames: true), filename: filename,
                     avoiding: taken, canOpen: !isPrivate(download) || rule.runsInPrivateWindows)
    }

    /// Opens in the default app, as a Finder double-click would. Without one, the file stays in the downloads list.
    private func openWhenFinished(_ item: DownloadItem) {
        item.opensWhenFinished = false
        guard let url = item.destination, !DownloadOpening.isRefused(filename: url.lastPathComponent) else { return }
        #if DEBUG
        if let debugOpened = Self.debugOpened { debugOpened(url); return }
        #endif
        NSWorkspace.shared.open(url)
    }
}

extension DownloadManager: WKDownloadDelegate {
    /// Certificates and sign-ins are answered as they are for a page; without this WebKit turns each one down. An AI
    /// app's download asks nobody and goes by its page, so none of your saved sign-ins are offered to it.
    func download(_ download: WKDownload, respondTo challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let webView = download.webView, let item = item(for: download) else { return (.performDefaultHandling, nil) }
        let space = challenge.protectionSpace, store = webView.configuration.websiteDataStore
        // The server's certificate goes by the page: nothing is asked.
        if space.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            return await AuthenticationPrompt.respond(to: challenge, window: nil, store: store, page: webView)
        }
        let isOnItsSite = AuthenticationPrompt.mayAnswer(pageHost: webView.url?.host() ?? "", askingHost: space.host)
        let isYours = item.startedByYou && !item.isForAIApps
        let window = item.isForAIApps ? nil : isYours ? askingWindow(for: item, download) : webView.window
        // Over the page only when that's its site's: another site's page isn't the one asking.
        let page = isYours && !(isOnItsSite && webView.window === window) ? nil : webView
        let asking = AskingLoad(over: page)
        item.asking = asking
        let answer = await AuthenticationPrompt.respond(to: challenge, window: window, store: store, page: page, own: asking)
        // Stopped meanwhile.
        guard item.asking === asking else { return answer }
        item.asking = nil
        // Only a sign-in is answered so. WebKit would go on without it and save the site's error page as the file.
        if answer.0 == .cancelAuthenticationChallenge {
            await stopUnsigned(download, item, wasAsked: window != nil && (page == nil || isOnItsSite || space.isProxy()))
        }
        return answer
    }

    /// Where a download you started asks: the window it was started from, your front one of its kind, or the one it
    /// first came from. Never one you can't see.
    private func askingWindow(for item: DownloadItem, _ download: WKDownload) -> NSWindow? {
        let open = WindowManager.shared.controllers.filter { $0.tabManager.isPrivate == item.isPrivate && $0.window?.isVisible == true }
        return [windows[ObjectIdentifier(download)], WindowManager.shared.mostRecentlyFocused(open)?.window, item.window, download.webView?.window]
            .compactMap { $0 }.first(where: \.isVisible)
    }

    /// Stops a download that has no sign-in. One you went on with is paused again; a new one is canceled, or failed when
    /// nobody could be asked.
    private func stopUnsigned(_ download: WKDownload, _ item: DownloadItem, wasAsked: Bool) async {
        let data = await download.cancel()
        guard item.download === download, item.state == .downloading else { return }
        // It has its file only when it was started before. With its private window gone, nobody could go on with it.
        if item.destination != nil, !item.isForgotten {
            markPaused(item)
            stopped(item, resumeData: nil)
            changed.send(item)
            return
        }
        if wasAsked { item.state = .cancelled }
        self.download(download, didFailWithError: URLError(.userAuthenticationRequired), resumeData: nil)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        // Names still to be taken: downloads coming in, and paused ones whose file waits under a temporary name.
        let inProgress = Set(items.filter { $0.state == .downloading || $0.state == .paused }.compactMap { $0.destination?.path })
        let name = suggestedFilename.isEmpty ? "Download" : suggestedFilename
        let identifier = ObjectIdentifier(download)
        var destination = Self.uniqueDestination(for: name, avoiding: inProgress)
        let window = windows.removeValue(forKey: identifier)
        let link = links.removeValue(forKey: identifier)
        if let item = item(for: download), let earlier = item.partial ?? item.destination {
            // It has its file already: a paused download started over, which replaces its own partial file.
            try? FileManager.default.removeItem(at: earlier)
            return earlier
        }
        // Add to Firefox: the tab checked the click, its listing and the API's file when the response came (#429), so
        // the file goes to a temporary file and the install sheet, not the download list. Save Page As and the
        // bridge keep their chosen file.
        if let published = addonsFiles.removeValue(forKey: identifier), chosenDestinations[identifier] == nil,
           ExtensionStore.isAddonsFile(download.originalRequest?.url),
           DownloadPolicy.isExtensionPackage(mimeType: response.mimeType, filename: name),
           // The file fetched, after redirects, must be the one the API names.
           ExtensionStore.isPublishedAddonsFile(response.url ?? download.originalRequest?.url, published: published.url) {
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("Zigzag-\(UUID().uuidString)-\(Self.safeFilename(name))")
            pendingExtensionInstalls[identifier] = PendingExtensionInstall(file: file, window: window,
                                                                          profile: item(for: download)?.profile ?? Profile.defaultID,
                                                                          hash: published.hash, storeID: published.guid)
            items.removeAll { $0.download === download }
            changed.send(nil)
            return file
        }
        // A tab or pop-up already answered Hand Off for a File rule. Its download runs, then the saved file is handed
        // off; don't ask again.
        // Save Page As and an extension's chosen file are never a rule's.
        var fileHandoff = chosenDestinations[identifier] == nil ? takeFileHandoff(for: download, response: response) : nil
        // Download rules for downloads the navigation never saw: context-menu Download Linked File, or a page's
        // startDownload. Save Page As already chose its file. A URL handoff cancels WebKit's copy and removes its row;
        // a File handoff lets it finish. A rule-opened page's download and a just-put-off one aren't offered again, or
        // a rule that matches its own file would loop.
        defer {
            ruleOpenedDownloads.remove(identifier)
            ruleDeclinedDownloads.remove(identifier)
        }
        let ruleMayAsk = !ruleOpenedDownloads.contains(identifier) && !ruleDeclinedDownloads.contains(identifier)
        // A replaced navigation can fail before WebKit delivers the download, clearing the tab's
        // decline flag. The link still knows which rule left it in the browser.
        let owner = (download.webView as? BrowserWebView)?.owner
        if fileHandoff == nil, ruleMayAsk, let owner, chosenDestinations[ObjectIdentifier(download)] == nil,
           let url = download.originalRequest?.url,
           let rule = DownloadHandoff.firstMatch(url, appliesToLinks: false, filename: name,
                                                 isPrivate: !(download.webView?.configuration.websiteDataStore.isPersistent ?? false), in: owner.profile),
           rule.id != link?.askedRule {
            // WebKit's name comes from the response or the link's download name.
            let handoffName = DownloadHandoff.name(for: url, given: suggestedFilename)
            var handoff = DownloadHandoff.Request(url: url, referrer: download.originalRequest?.value(forHTTPHeaderField: "Referer").flatMap { URL(string: $0) },
                                                  pageOrigin: link?.site ?? SiteOrigin.of(owner.url ?? download.webView?.url),
                                                  filename: handoffName.filename, filenameIsKnown: handoffName.isKnown,
                                                  mime: (response.mimeType ?? "").lowercased(),
                                                  space: Library.shared.space(owner.spaceID)?.name ?? "",
                                                  dataStore: download.webView?.configuration.websiteDataStore,
                                                  isPrivate: Self.isPrivate(download),
                                                  window: window, tab: owner, wasClicked: link?.wasClicked ?? false)
            let decision = await DownloadHandoff.decide(rule, request: handoff, tab: owner, forDownload: true,
                                                         profile: owner.profile.id)
            handoff.place = decision.place
            switch decision.gate {
            case .handOff:
                if DownloadHandoff.defersToSavedFile(rule, forDownload: true) {
                    fileHandoff = PendingFileHandoff(rule: rule, request: handoff)
                } else {
                    // Ask Each Time holds a download's arc for the sheet, so one handed off first hasn't flown yet.
                    let flown = item(for: download)?.announced == true
                    let outcome = await DownloadHandoff.perform(rule, request: handoff, hasDownload: flown)
                    if outcome == .handedOff {
                        items.removeAll { $0.download === download }
                        changed.send(nil)
                        Task { _ = await download.cancel() }
                        recordHandoff(rule, request: handoff, profile: owner.profile.id)
                        return nil
                    }
                    if case .failed = outcome { DownloadHandoff.report(outcome, rule: rule, request: handoff) }
                    // Matched but not taken: saved as usual.
                }
            case .browser:
                break
            case .cancel:
                // Don't Allow: nothing saved, row removed.
                items.removeAll { $0.download === download }
                changed.send(nil)
                Task { _ = await download.cancel() }
                return nil
            }
        }
        var replacing: URL?
        var owned: FileIdentity?
        var opensWhenFinished = false
        if let folder = Self.aiAppsFolder(for: item(for: download)) {
            // AI apps' files stay in their profile's own folder, and no one is asked where.
            let chosen = chosenDestinations.removeValue(forKey: ObjectIdentifier(download))
            ownedDestinations.removeValue(forKey: ObjectIdentifier(download))
            destination = Self.uniqueDestination(for: chosen?.lastPathComponent ?? name, in: folder, avoiding: inProgress)
        } else if let chosen = chosenDestinations.removeValue(forKey: ObjectIdentifier(download)) {
            destination = chosen
            // A name chosen ahead (an extension's download with "overwrite") only ever replaces a plain file there,
            // never a folder or a link: anything else there keeps its place and the download takes a new name.
            let claim = ownedDestinations.removeValue(forKey: ObjectIdentifier(download))
            if FileManager.default.fileExists(atPath: chosen.path) {
                // An extension's claim is checked again here, so a file that took the name since keeps its place (#815).
                if Self.isPlainFile(chosen), claim.map({ $0 == FileIdentity(chosen) }) ?? true {
                    replacing = chosen
                    // The claim travels with the replacement, checked again when the download finishes.
                    owned = claim
                } else {
                    // Beside the file the extension chose, never in Downloads instead.
                    destination = Self.uniqueDestination(for: chosen.lastPathComponent, in: chosen.deletingLastPathComponent(),
                                                         avoiding: inProgress)
                }
            }
        } else if let handoff = fileHandoff, let folder = Self.handoffDestinationFolder(for: handoff.rule, ensuringFolder: true) {
            // Temporary Files: the file never enters the downloads folder.
            destination = Self.uniqueDestination(for: name, in: folder, avoiding: inProgress)
        } else if fileHandoff == nil, let url = download.originalRequest?.url,
                  let place = Self.rulePlace(url: url, filename: name, response: response, download: download, avoiding: inProgress) {
            // A file-type rule decides the location: its folder, or the normal one for an Open rule. Destinations
            // never stop the download.
            destination = place.destination
            opensWhenFinished = place.openWhenFinished
        } else if fileHandoff == nil, Self.asksWhereToSave {
            guard let chosen = await askWhere(name: destination.lastPathComponent, in: window ?? download.webView?.window) else {
                // Cancelled in the sheet: no download, and nothing left in the list.
                items.removeAll { $0.download === download }
                changed.send(nil)
                return nil
            }
            destination = chosen
            // The sheet already asked about replacing a file of the same name; it's replaced when this one is done.
            if FileManager.default.fileExists(atPath: chosen.path) { replacing = chosen }
        }
        let shownName = destination.lastPathComponent
        // Comes in under a temporary name, so a file cut off partway never looks finished.
        var partial = Self.partialFile(for: destination)
        if let replacing {
            partial = replacing.deletingLastPathComponent()
                .appendingPathComponent(Self.fitting(".\(UUID().uuidString)-\(replacing.lastPathComponent)", extension: "download"))
            destination = partial
        }
        if let item = item(for: download) {
            item.filename = shownName
            item.replaces = replacing
            item.replacesOwned = owned
            item.destination = destination
            item.partial = replacing == nil ? partial : nil
            item.part = partial
            // Keeps a click on the row made before the place was chosen.
            item.opensWhenFinished = item.opensWhenFinished || opensWhenFinished
            item.fileHandoff = fileHandoff
            item.window = window
            item.waitsForSheet = false
            changed.send(item)
            if !item.announced { announce(item, in: window) }
        }
        return partial
    }

    /// The temporary name a download comes in under: its own name with ".download" added, shortened to fit, and
    /// numbered when a file of that name is already there (one left by a crash).
    static func partialFile(for file: URL) -> URL {
        let folder = file.deletingLastPathComponent()
        var candidate = folder.appendingPathComponent(fitting(file.lastPathComponent, extension: "download"))
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(fitting(file.lastPathComponent, counter: n, extension: "download"))
            n += 1
        }
        return candidate
    }

    /// A file Zigzag already has in hand (the PDF viewer's), saved as any download is: into Downloads, or where you
    /// choose with that setting on; marked as downloaded; listed; and flown into the Downloads button. Nil when you
    /// cancel the save sheet.
    @discardableResult
    func save(_ data: Data, named name: String, from source: URL?, isPrivate: Bool, profile: UUID = Profile.defaultID, window: NSWindow?) async throws -> DownloadItem? {
        var destination = Self.uniqueDestination(for: name)
        if Self.asksWhereToSave {
            guard let chosen = await askWhere(name: destination.lastPathComponent, in: window) else { return nil }
            destination = chosen
        }
        // Off the main thread: a PDF can be hundreds of megabytes.
        let target = destination
        try await Task.detached(priority: .userInitiated) { try data.write(to: target, options: .atomic) }.value
        Self.markDownloaded(destination, from: source, page: source, isPrivate: isPrivate)
        let item = DownloadItem(filename: destination.lastPathComponent, sourceURL: source, isPrivate: isPrivate, profile: profile)
        item.destination = destination
        item.state = .finished
        item.finishedAt = Date()
        item.fractionCompleted = 1
        item.totalBytes = Int64(data.count)
        item.completedBytes = item.totalBytes
        items.insert(item, at: 0)
        started.send((item, window))
        changed.send(item)
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: destination.path)
        return item
    }

    /// The standard save sheet, on the window the download came from.
    private func askWhere(name: String, in window: NSWindow?) async -> URL? {
        #if DEBUG
        if let debugAskWhere = Self.debugAskWhere {
            return await Self.answer(unlessClosing: window, dismiss: {}) { await debugAskWhere(name, window) }
        }
        #endif
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.directoryURL = lastFolder ?? Self.folder
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let chosen: URL?
        if let window, window.isVisible || window.isMiniaturized, window.attachedSheet == nil {
            // On the window it came from, in front: never left behind another window or in the Dock.
            if window.isMiniaturized { window.deminiaturize(nil) }
            if NSApp.isActive { window.makeKeyAndOrderFront(nil) } else { NSApp.requestUserAttention(.informationalRequest) }
            chosen = await Self.answer(unlessClosing: window, dismiss: { panel.cancel(nil) }) {
                await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
            }
            await Self.untilClosed(panel)
        } else {
            chosen = panel.runModal() == .OK ? panel.url : nil
        }
        guard let chosen else { return nil }
        lastFolder = chosen.deletingLastPathComponent()
        return chosen
    }

    /// What `ask` answers, or nil once `window` closes first: a sheet closed with its window is a Cancel, never a
    /// question left waiting (#726). `dismiss` takes the sheet down.
    static func answer(unlessClosing window: NSWindow?, dismiss: @escaping @MainActor () -> Void,
                       _ ask: @escaping @MainActor () async -> URL?) async -> URL? {
        guard let window else { return await ask() }
        final class Once {
            var done: CheckedContinuation<URL?, Never>?
            var closing: NSObjectProtocol?
            var dismiss: (@MainActor () -> Void)?
            func finish(_ url: URL?) {
                closing.map(NotificationCenter.default.removeObserver)
                closing = nil
                done?.resume(returning: url)
                done = nil
            }
        }
        let once = Once()
        once.dismiss = dismiss
        return await withCheckedContinuation { done in
            once.done = done
            once.closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                MainActor.assumeIsolated {
                    once.finish(nil)
                    once.dismiss?()
                }
            }
            Task { once.finish(await ask()) }
        }
    }

    /// After the sheet has slid away, so the download's flight never starts under it.
    static func untilClosed(_ sheet: NSWindow) async {
        for _ in 0..<50 where sheet.isVisible || sheet.sheetParent != nil { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(150))
    }

    /// A regular file, not a folder, a package or a link (looked at without following it).
    static func isPlainFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isPackageKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true && values.isPackage != true
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let pending = pendingExtensionInstalls.removeValue(forKey: ObjectIdentifier(download)) {
            offerExtensionInstall(pending)
            return
        }
        guard let item = item(for: download) else { return }
        helpers[item.id] = nil
        // Done: now it takes the place of the file it replaces.
        if let target = item.replaces, let temporary = item.destination {
            // Rechecked, since the folder may have changed during the download. A replaced file goes to the Trash;
            // anything else in the way gets a unique name beside it instead of keeping the hidden temp name.
            let fileManager = FileManager.default
            // Still the file the extension saved, not one that took its name meanwhile (#815).
            let claim = item.replacesOwned
            let stillTheirs = claim == nil || claim == FileIdentity(target)
            if stillTheirs, Self.isPlainFile(target), (try? fileManager.trashItem(at: target, resultingItemURL: nil)) != nil,
               (try? fileManager.moveItem(at: temporary, to: target)) != nil {
                item.destination = target
            } else {
                let beside = Self.uniqueDestination(for: target.lastPathComponent, in: target.deletingLastPathComponent())
                if (try? fileManager.moveItem(at: temporary, to: beside)) != nil { item.destination = beside }
            }
            item.replaces = nil
            item.replacesOwned = nil
        }
        // Done: it takes its own name, or one beside it when something took that name meanwhile.
        if let partial = item.partial, let target = item.destination {
            let fileManager = FileManager.default
            let taken = Set(items.filter { $0 !== item && ($0.state == .downloading || $0.state == .paused) }.compactMap { $0.destination?.path })
            let free = fileManager.fileExists(atPath: target.path) || taken.contains(target.path)
                ? Self.uniqueDestination(for: target.lastPathComponent, in: target.deletingLastPathComponent(), avoiding: taken)
                : target
            if (try? fileManager.moveItem(at: partial, to: free)) != nil {
                item.destination = free
                item.filename = free.lastPathComponent
            } else {
                // Left where it is, so the row still points at the file.
                item.destination = partial
            }
            item.partial = nil
        }
        item.part = nil
        item.state = .finished
        item.finishedAt = Date()
        item.fractionCompleted = 1
        item.progressObservation = nil
        // The file's real size: a download that had to start over after a pause counts its first bytes twice.
        if let path = item.destination?.path, let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int64 {
            item.totalBytes = size
            item.completedBytes = size
        }
        if let destination = item.destination {
            Self.markDownloaded(destination, from: item.sourceURL, page: download.originalRequest?.mainDocumentURL, isPrivate: item.isPrivate)
            // Bounce the Downloads stack in the Dock, like every Mac browser.
            if !item.isForAIApps { DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: destination.path) }
        }
        // Before `changed`: where the panel opens on it, DockProgress's "Downloaded" toast stays away.
        if !item.isForAIApps, !item.isForgotten { finished.send(item) }
        changed.send(item)
        openAndHandOff(item)
        dropIfForgotten(item)
    }

    /// A handoff returned `.handedOff`: a URL handoff gets a row of its own (a link, its rule's line, and no file),
    /// a File handoff's row gains the line for the file it sent. Both then pulse the ring, and the Dock if Zigzag is
    /// behind another app.
    @discardableResult
    func recordHandoff(_ rule: DownloadRule, request: DownloadHandoff.Request, file: URL? = nil, item: DownloadItem? = nil,
                       profile: UUID = Profile.defaultID) -> DownloadItem {
        let line = DownloadHandoff.noticeLine(rule, request: request, file: file)
        let record: DownloadItem
        if let item {
            item.handoffLine = line
            record = item
        } else {
            // The download's own name when there was one, else the link's: a record, not a file to open.
            record = DownloadItem(filename: Self.handoffRecordName(request),
                                  sourceURL: request.url, isPrivate: request.isPrivate, profile: profile)
            record.state = .handedOff
            record.handoffLine = line
            record.window = request.window
            record.isForgotten = request.isPrivate && request.privateSession != privateSession
            if !record.isForgotten { items.insert(record, at: 0) }
        }
        changed.send(record)
        if !record.isForgotten { handoffCompleted.send(record) }
        DockProgress.requestHandoffAttention()
        return record
    }

    /// A magnet link has no path, so its name is the one it carries (`dn`); any other link's is its last path
    /// component, or its host when the path is empty.
    static func handoffRecordName(_ request: DownloadHandoff.Request) -> String {
        if !request.filename.isEmpty { return request.filename }
        if request.url.scheme?.lowercased() == "magnet",
           let name = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?
               .first(where: { $0.name == "dn" })?.value, !name.isEmpty {
            return name
        }
        return DownloadTokens.filename(for: request.url, suggested: "")
    }

    /// A finished download opens if it was promised to and goes to its File handoff, each once the file is where it
    /// stays: one in Temporary Files that isn't handed off moves to Downloads first.
    private func openAndHandOff(_ item: DownloadItem) {
        // A retried download that lost its handoff doesn't stay in Temporary Files, nor one for an Open rule that won't
        // open anymore (paused at a quit).
        if item.fileHandoff == nil { moveOutOfHandoffFolder(item) }
        let opensAfterHandoff = item.fileHandoff != nil && Self.isInHandoffFolder(item.destination)
        if item.opensWhenFinished, !opensAfterHandoff { openWhenFinished(item) }
        if let handoff = item.fileHandoff {
            item.fileHandoff = nil
            guard let file = item.destination else {
                DownloadHandoff.report(.failed(String(localized: "The download didn’t finish.", comment: "Why a File handoff didn't run: the download failed or was cancelled.")),
                                       rule: handoff.rule, request: handoff.request)
                return
            }
            Task { @MainActor in
                let outcome = await DownloadHandoff.perform(handoff.rule, request: handoff.request, file: file, hasDownload: true)
                if case .failed = outcome { DownloadHandoff.report(outcome, rule: handoff.rule, request: handoff.request) }
                if outcome == .handedOff {
                    self.recordHandoff(handoff.rule, request: handoff.request, file: file, item: item)
                } else {
                    // Not handed off: the file is kept in Downloads, not left for macOS to clear.
                    self.moveOutOfHandoffFolder(item)
                }
                if opensAfterHandoff, item.opensWhenFinished { self.openWhenFinished(item) }
            }
        }
    }

    private static func isInHandoffFolder(_ file: URL?) -> Bool {
        file?.deletingLastPathComponent().standardizedFileURL == handoffFolder.standardizedFileURL
    }

    /// Moves a finished file out of Temporary Files into the downloads folder.
    private func moveOutOfHandoffFolder(_ item: DownloadItem) {
        guard let file = item.destination,
              Self.isInHandoffFolder(file) || (!item.opensWhenFinished && Self.isInOpenFolder(file)) else { return }
        let target = Self.uniqueDestination(for: file.lastPathComponent)
        guard (try? FileManager.default.moveItem(at: file, to: target)) != nil else { return }
        item.destination = target
        item.filename = target.lastPathComponent
        changed.send(item)
    }

    /// A package arrived: verify and unpack it, offer it with the store's own sheet in the profile it came from,
    /// and delete the download's own copy either way. The store keeps its staged copy until it's installed or
    /// declined.
    private func offerExtensionInstall(_ pending: PendingExtensionInstall) {
        let file = pending.file
        let profile = Profiles.shared.profile(pending.profile)
        let window = pending.window ?? WindowManager.shared.keyController?.window
        guard #available(macOS 15.4, *), let host = window?.contentView else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        Task { @MainActor in
            // Read once: the bytes checked against AMO's sha256 are the bytes unpacked.
            let data = await ExtensionStore.package(at: file)
            try? FileManager.default.removeItem(at: file)
            let hash = pending.hash
            guard let data, await Task.detached(priority: .userInitiated, operation: { ExtensionStore.matchesPublishedHash(data, sha256: hash) }).value else {
                Self.noticeCouldNotAdd(String(localized: "This extension’s package doesn’t match the one the Firefox Add-ons store publishes, so it wasn’t installed.",
                                              comment: "Shown when an .xpi downloaded from addons.mozilla.org doesn't match the sha256 the store publishes for it."), in: host)
                return
            }
            let prepared = await ExtensionStore.prepareInstallXPI(data: data, storeID: pending.storeID)
            switch prepared {
            case .failure(let error):
                Self.noticeCouldNotAdd(error.message, in: host)
            case .success(let install):
                ExtensionSheet.offer(install, in: profile, over: host, onInstalled: { result in
                    switch result {
                    case .success(let name): Self.sayAdded(name, in: window?.windowController as? BrowserWindowController)
                    case .failure(let error): Self.noticeCouldNotAdd(error.message, in: host)
                    }
                })
            }
        }
    }

    /// An add-on from Firefox Add-ons is in, said as for one from the Chrome Web Store.
    static func sayAdded(_ name: String, in controller: BrowserWindowController?) {
        guard let controller else { return }
        Toast.show(String(localized: "Added \(name)", comment: "Toast after an extension is added. The name is the extension's."),
                   symbol: "checkmark.circle", duration: 2, in: controller)
    }

    static func noticeCouldNotAdd(_ message: String, in host: NSView) {
        ConfirmSheet.notice(in: host,
                            title: String(localized: "Couldn’t add this extension",
                                          comment: "Title of the notice when a picked extension file can't be added."),
                            message: message)
    }

    /// Marks a finished file as downloaded from the web by Zigzag, as Safari does. WebKit marks it as from the
    /// internet but names no app, so opening it asked about a file "created by the app (null)". A private window's
    /// download names no addresses.
    static func markDownloaded(_ file: URL, from source: URL?, page: URL?, isPrivate: Bool) {
        var properties: [String: Any] = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineAgentNameKey as String: "Zigzag",
            kLSQuarantineAgentBundleIdentifierKey as String: Bundle.main.bundleIdentifier ?? "app.zigzag",
            kLSQuarantineTimeStampKey as String: Date(),
        ]
        if !isPrivate {
            if let source { properties[kLSQuarantineDataURLKey as String] = source }
            if let page { properties[kLSQuarantineOriginURLKey as String] = page }
        }
        var url = file
        var values = URLResourceValues()
        values.quarantineProperties = properties
        // Without the mark, macOS wouldn't check the file on its first open: noted for Report a Problem.
        do { try url.setResourceValues(values) } catch {
            Diagnostics.note("Download not marked as from the web", Diagnostics.describe(error as NSError))
        }
        // Where it came from, as Safari and Chrome note it: Finder's Get Info shows it under Where From. macOS keeps
        // no addresses in the quarantine note above, so this is where they're kept.
        if !isPrivate {
            let froms = [source, page].compactMap { $0?.absoluteString }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            if !froms.isEmpty, let plist = try? PropertyListSerialization.data(fromPropertyList: froms, format: .binary, options: 0) {
                _ = plist.withUnsafeBytes { setxattr(file.path, "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, plist.count, 0, 0) }
            }
        }
    }

    /// A blob made in an extension's offscreen page can be missing from WebKit's registry on the first
    /// request. Try that local read once more before any bytes or file decision, keeping the same row.
    private func retryMissingBlob(_ download: WKDownload, error: NSError) -> Bool {
        guard error.domain == "WebKitBlobResource", error.code == 1,
              let item = item(for: download), item.blobRetry == .available, item.isStarting,
              item.part == nil, item.completedBytes == 0, let page = download.webView,
              let request = download.originalRequest, request.httpMethod == "GET",
              request.url?.scheme?.lowercased() == "blob" else { return false }

        let old = ObjectIdentifier(download)
        let destination = chosenDestinations.removeValue(forKey: old)
        let owner = ownedDestinations.removeValue(forKey: old)
        let window = windows.removeValue(forKey: old)
        let link = links.removeValue(forKey: old)
        item.blobRetry = .starting
        item.progressObservation = nil
        item.download = nil
        page.startDownload(using: request) { [weak self] replacement in
            guard let self, item.blobRetry == .starting, item.isStarting,
                  items.contains(where: { $0 === item }) else {
                Task { _ = await replacement.cancel() }
                return
            }
            item.blobRetry = .none
            let key = ObjectIdentifier(replacement)
            chosenDestinations[key] = destination
            ownedDestinations[key] = owner
            windows[key] = window
            links[key] = link
            replacement.delegate = self
            attach(replacement, to: item)
        }
        #if DEBUG
        debugRetryingBlob?(item)
        #endif
        return true
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if resumeData == nil, retryMissingBlob(download, error: error as NSError) { return }
        // A package that never arrived leaves no temporary file behind.
        if let pending = pendingExtensionInstalls.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: pending.file)
        }
        // A failed or cancelled download never reaches the destination decision; clear its state here.
        links.removeValue(forKey: ObjectIdentifier(download))
        windows.removeValue(forKey: ObjectIdentifier(download))
        chosenDestinations.removeValue(forKey: ObjectIdentifier(download))
        ownedDestinations.removeValue(forKey: ObjectIdentifier(download))
        addonsFiles.removeValue(forKey: ObjectIdentifier(download))
        guard let item = item(for: download) else { return }
        stopAsking(item)
        // Failed before Ask Each Time's sheet: listed now, so the failure is seen.
        item.waitsForSheet = false
        // Pausing cancels the transfer underneath; the row stays paused, with what's needed to go on.
        if item.state == .paused || item.isStopping { return }
        // A File handoff never runs for a failed or cancelled download.
        failFileHandoff(item)
        helpers[item.id] = nil
        item.progressObservation = nil
        stopped(item, resumeData: resumeData)
        // Nothing to go on from: its part goes, and a file it would have replaced stays as it was.
        if item.resumeData == nil { discardPartial(item) }
        if item.state != .cancelled {
            item.state = .failed
            item.failure = Self.failure(error, savingInto: item.destination?.deletingLastPathComponent())
            Diagnostics.note("Download failed", site: item.sourceURL?.host(), Diagnostics.describe(error as NSError), isPrivate: item.isPrivate)
        }
        changed.send(item)
        dropIfForgotten(item)
    }
}
