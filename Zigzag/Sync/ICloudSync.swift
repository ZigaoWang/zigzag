import AppKit
import CloudKit
import Network
import os

/// Settings › General › Sync with iCloud: spaces, profiles, pinned pages, folders, favorites, live folders and
/// preferences through the private database of your own iCloud, with CKSyncEngine. Off by default; while it's off
/// nothing here touches CloudKit.
final class ICloudSync {
    static let shared = ICloudSync()

    static let containerID = "iCloud.wang.zigao.zigzag"
    static let zoneID = CKRecordZone.ID(zoneName: "Library", ownerName: CKCurrentUserDefaultName)
    /// On or off; never synced itself.
    static let enabledKey = "SyncWithICloud"
    private static let log = Logger(subsystem: "wang.zigao.zigzag", category: "sync")

    enum Status: Equatable {
        case off
        case syncing
        case synced(Date?)
        case notSignedIn
        case otherAccount
        case restricted
        case full
        case offline
        case removedElsewhere
        case notEntitled
        /// Turning it on couldn't save the backup first, so it stayed off.
        case backupFailed
        /// Many things were removed here at once (an old copy of the library put back, say), counted by kind: they
        /// don't go up until asked whether to remove them everywhere or bring them back. With what sync is doing besides.
        indirect case removalsHeld([SyncKind: Int], Status)
        case failed(String)
    }

    var status: Status {
        let current = Self.status(line.status, lastSynced: session?.state.lastSynced)
        guard let held = session?.state.heldNames, !held.isEmpty else { return current }
        return .removalsHeld(SyncKind.count(held), current)
    }
    /// What sync is doing; the line shows it through `line`, which keeps quick catch-ups quiet.
    private var shown: Status = .off {
        didSet {
            guard oldValue != shown else { return }
            if let name = Self.statusToLog(shown, after: loggedStatus) {
                loggedStatus = name
                log.note("status: \(name)")
            }
            line.update(shown, lastSynced: quietSince)
        }
    }
    /// The status the log last noted.
    private var loggedStatus: String?
    /// A status worth a line in the log: not Syncing…, which every fetch and send shows, nor the one noted last.
    static func statusToLog(_ status: Status, after last: String?) -> String? {
        let name = logName(status)
        return name == logName(.syncing) || name == last ? nil : name
    }
    private let line = SyncStatusLine()
    /// The last sync, once the first has completed here: work after it is background work.
    private var quietSince: Date? {
        guard let state = session?.state, state.merged, !state.resumed else { return nil }
        return state.lastSynced
    }
    private var lastSyncedSeen: Date?

    /// Synced, as of the last contact with iCloud the state knows of.
    static func status(_ shown: Status, lastSynced: Date?) -> Status {
        guard case .synced(let date) = shown, let lastSynced, lastSynced > date ?? .distantPast else { return shown }
        return .synced(lastSynced)
    }
    /// Fires when the status changes.
    let changed = Signal<Void>()

    var isOn: Bool { defaults.bool(forKey: Self.enabledKey) }

    /// What stays on this Mac because it's too big for iCloud.
    var tooBig: SyncTooBig { session?.tooBig ?? SyncTooBig() }

    /// What sync did lately, for Help › Report a Problem.
    let log: SyncLog
    /// Records iCloud refused for a reason other than a conflict, by name, with its error code. They stay unsent and
    /// go up again with the next sync.
    private(set) var refused: [String: Int] = [:]
    /// Record types iCloud's schema doesn't have yet (a new kind not yet deployed to production), with how many tries
    /// in a row it refused them. Their records wait here and are tried again later; the rest keeps syncing.
    private(set) var missingTypes: [String: Int] = [:]
    private var typeRetries: [String: () -> Void] = [:]
    /// Runs a missing type's retry after the delay and returns what cancels it; tests run it by hand.
    var scheduleTypeRetry: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = { delay, work in
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
    /// 10 minutes after the first refusal, doubling each time, at most 6 hours.
    static func typeRetryDelay(afterFailures failures: Int) -> TimeInterval {
        min(600 * pow(2, Double(max(failures, 1) - 1)), 6 * 3600)
    }

    /// For Sync details in Settings.
    var details: SyncDetails {
        guard let session else { return SyncDetails() }
        let state = session.state
        return SyncDetails(lastSynced: state.lastSynced, inICloud: SyncKind.count(Set(state.serverPayloads.keys)),
                           waiting: state.unsent.subtracting([SyncName.claim]).subtracting(session.tooBigNames).subtracting(session.heldNames).count,
                           refused: refused.keys.filter(state.unsent.contains).count, tooBig: session.tooBig)
    }

    /// Sync Now in Sync details: a fetch and a send at once, or connecting again when it isn't connected.
    func syncNow() {
        guard isOn, session != nil else { return }
        log.note("sync now")
        tryAgain()
    }

    /// For Help › Report a Problem: whether sync is on and what it's doing, what iCloud has by kind, and the sync log.
    /// Counts and kinds only, never an address or a title.
    var report: String {
        var lines = ["", "Sync with iCloud"]
        lines.append(isOn ? "On, \(Self.logName(status))" : hasCopy ? "Off, iCloud has a copy" : "Off")
        if isOn {
            let details = details
            let kinds = details.inICloud.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.value) \($0.key.rawValue)" }
            lines.append("Last synced \(details.lastSynced.map { $0.formatted(date: .abbreviated, time: .standard) } ?? "never")")
            lines.append("In iCloud: \(kinds.isEmpty ? "nothing" : kinds.joined(separator: ", "))")
            lines.append("Waiting to send: \(details.waiting), refused by iCloud: \(details.refused)")
            let tooBig = details.tooBig
            if !tooBig.isEmpty {
                lines.append("Too big for iCloud: \(tooBig.kinds.map { "\($0.value) \($0.key.rawValue)" }.sorted().joined(separator: ", "))"
                             + (tooBig.settings ? " settings" : "") + (tooBig.other ? " other" : ""))
            }
            if !missingTypes.isEmpty { lines.append("Not in iCloud's schema yet: \(missingTypes.keys.sorted().joined(separator: ", "))") }
        }
        let log = log.lines
        lines += ["", "Sync log, latest last"] + (log.isEmpty ? ["Nothing yet"] : log)
        return lines.joined(separator: "\n") + "\n"
    }

    /// A status as the sync log names it, without iCloud's own words.
    static func logName(_ status: Status) -> String {
        switch status {
        case .off: "off"
        case .syncing: "syncing"
        case .synced: "synced"
        case .notSignedIn: "not signed in"
        case .otherAccount: "another iCloud account"
        case .restricted: "iCloud restricted"
        case .full: "iCloud full"
        case .offline: "can't reach iCloud"
        case .removedElsewhere: "removed from iCloud elsewhere"
        case .notEntitled: "not entitled"
        case .backupFailed: "backup failed"
        case .removalsHeld(_, let other): "removals held, " + logName(other)
        case .failed: "failed"
        }
    }

    /// An error as the sync log names it: its domain and code, never its message.
    static func logName(_ error: Error) -> String {
        let error = error as NSError
        return error.domain == CKError.errorDomain ? "CKError \(error.code)" : "\(error.domain) \(error.code)"
    }

    /// A send went through: what it saved is no longer refused, and what iCloud refused is noted.
    func noteSend(saved: [String], refused new: [String: Int]) {
        let before = refused
        for name in saved { refused[name] = nil }
        refused.merge(new) { $1 }
        for code in Set(new.values).sorted() { log.note("refused (CKError \(code))", new.filter { $0.value == code }.keys) }
        if refused != before { changed.send() }
    }

    /// A save found its record type missing from iCloud's schema: that type's records wait here, noted once, and are
    /// tried again after a wait that grows. The switch stays on and the rest keeps syncing.
    private func typeMissing(_ type: String) {
        guard let session, !session.heldTypes.contains(type) else { return }
        let failures = (missingTypes[type] ?? 0) + 1
        if failures == 1 { log.note("not in iCloud's schema yet, kept here: \(type)") }
        missingTypes[type] = failures
        session.heldTypes.insert(type)
        typeRetries[type]?()
        typeRetries[type] = scheduleTypeRetry(Self.typeRetryDelay(afterFailures: failures)) { [weak self] in self?.retryType(type, in: session) }
        changed.send()
    }

    private func retryType(_ type: String, in session: SyncSession) {
        typeRetries[type] = nil
        guard isOn, self.session === session else { return }
        session.heldTypes.remove(type)
        tryAgain()
    }

    /// Records of a type iCloud didn't have went up: it has it now.
    private func typesSaved(_ types: Set<String>) {
        let back = types.intersection(missingTypes.keys)
        guard !back.isEmpty else { return }
        for type in back {
            missingTypes[type] = nil
            typeRetries.removeValue(forKey: type)?()
            session?.heldTypes.remove(type)
        }
        log.note("in iCloud's schema now: \(back.sorted().joined(separator: ", "))")
        changed.send()
    }

    /// A save iCloud refused because its schema has no such record type, as for a new kind not yet in production:
    /// "Cannot create new type OpenTabs in production schema".
    static func isTypeMissing(_ error: Error) -> Bool {
        guard let error = error as? CKError, error.code == .invalidArguments || error.code == .serverRejectedRequest else { return false }
        let text = ([error.localizedDescription] + error.userInfo.values.compactMap { $0 as? String }).joined(separator: " ")
        return text.range(of: "create new type", options: .caseInsensitive) != nil
    }

    /// iCloud has a copy from this Mac, so Remove from iCloud… still means something while sync is off.
    static let copyKey = "SyncWithICloudCopy"
    var hasCopy: Bool { defaults.bool(forKey: Self.copyKey) }

    /// Picture icons of pins that wait for their folder or space, so aren't in Library.json.
    var waitingPictures: [String] { session.map { Array($0.state.waitingPictures.values) } ?? [] }

    /// Whether this build may use the container: one signed without it would stop at CKContainer.
    static var isEntitled: Bool {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) else { return false }
        return (value as? [String])?.contains(containerID) == true
    }

    private var session: SyncSession?
    private var engine: SyncEngine?
    private let cloud: SyncCloud
    private let host: SyncHost
    /// Where sync's own switch and what it notes beside it are kept.
    private let defaults: UserDefaults
    private var tokens: [SignalToken] = []
    private var observers: [NSObjectProtocol] = []
    private let localDebouncer = Debouncer(delay: 1, maxWait: 10)
    /// Open tabs: after 5 seconds of quiet, at most every 30.
    fileprivate let tabsDebouncer = Debouncer(delay: 5, maxWait: 30)
    private let saveDebouncer = Debouncer(delay: 1, maxWait: 10)
    /// Once a finished first sync is on disk, changes are saved 30 seconds after the first; quitting and stopping save at once.
    private let settledSaveDebouncer = Debouncer(delay: 30, maxWait: 30)
    private var mergedSaved = false
    private let pushDebouncer = Debouncer(delay: 1, maxWait: 5)
    private let laterFetchDebouncer = Debouncer(delay: SyncSession.folderMoveWait + 5)
    private var timer: Timer?
    private var lastFetch = Date.distantPast
    private var connecting = false
    /// A fetch or send that failed is tried again on its own.
    let retry = SyncRetry()
    private var network: NWPathMonitor?
    private var reachable: Bool?

    private let stateFile: SyncStateFile

    /// Zigzag's own sync is `shared`; tests make one on a stand-in for iCloud, with a library and settings of their own.
    init(cloud: SyncCloud = CloudKitCloud(), host: SyncHost = AppSyncHost(), defaults: UserDefaults = .standard,
         stateFile: URL = Paths.directory("Sync").appendingPathComponent("State.json")) {
        self.cloud = cloud
        self.host = host
        self.defaults = defaults
        self.stateFile = SyncStateFile(url: stateFile)
        // Beside the state, named after it: Sync/State Log.json.
        log = SyncLog(url: stateFile.deletingLastPathComponent().appendingPathComponent(stateFile.deletingPathExtension().lastPathComponent + " Log.json"))
        retry.onRetry = { [weak self] in self?.tryAgain() }
        line.onChange = { [weak self] in self?.changed.send() }
    }

    /// Last synced moved: the line says so.
    private func noteLastSynced() {
        guard let date = session?.state.lastSynced, date != lastSyncedSeen else { return }
        lastSyncedSeen = date
        if case .synced = line.status { changed.send() }
    }

    // MARK: Starting and stopping

    /// At launch: picks up where it was, when it's on.
    func startIfOn() {
        watchPreferencesWhileOff()
        guard isOn, session == nil else { return }
        let library = Library.shared
        let saved = stateFile.load() ?? SyncState()
        start(state: Self.stateAtLaunch(saved: saved, libraryWasRead: Self.libraryWasRead(library.wasRead && !library.profilesWereSetAside,
                                                                                        profilesFile: library.profilesFileExisted, saved: saved),
                                        account: defaults.string(forKey: Self.accountKey)))
    }

    /// A Profiles.json that's gone while iCloud has this Mac's other profiles counts as unreadable, not as every
    /// profile removed: Zigzag writes it once there's a second profile and never deletes it.
    static func libraryWasRead(_ read: Bool, profilesFile: Bool, saved: SyncState) -> Bool {
        guard read else { return false }
        if profilesFile { return true }
        return !saved.base.contains { name, item in
            guard case .profile = item.body, let id = SyncName.id(name) else { return false }
            return saved.aliases.local(id) != Profile.defaultID && !saved.keptProfiles.contains(saved.aliases.local(id))
        }
    }

    /// Removals held: said in a toast too, not only in Settings, once the windows are up.
    private func tellHeld() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, case .removalsHeld = self.status,
                  let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            let text = SyncSettingsRows.describe(self.status, hasCopy: true).text
            let settings = String(localized: "Settings…", comment: "Zigzag menu item, and a command in the command bar.")
            controller.promptToast(text, symbol: "exclamationmark.icloud", duration: 12,
                                   action: (title: settings, run: { SettingsPage.open(.general, in: controller) }))
        }
    }

    /// What the toast says when an older Library.json was brought up to date from iCloud, and its button when the
    /// older copy was backed up first.
    static func tookICloudToast(backup: URL?) -> (text: String, action: String?) {
        guard backup != nil else {
            return (String(localized: "This Mac’s library was an older copy, so Zigzag brought it up to date from iCloud.",
                           comment: "Toast at launch when Library.json was an older copy (put back from Time Machine, say), so Sync with iCloud brought its spaces, pinned tabs and settings up to date from iCloud; what was only on this Mac stays."), nil)
        }
        return (String(localized: "This Mac’s library was an older copy, so Zigzag brought it up to date from iCloud. The older copy is saved in Zigzag’s Backups folder.",
                       comment: "Toast at launch when Library.json was an older copy (put back from Time Machine, say), so Sync with iCloud brought its spaces, pinned tabs and settings up to date from iCloud; what was only on this Mac stays. The older copy was saved first as a Zigzag backup; Backups is a folder's name on disk."),
                String(localized: "Show in Finder", comment: "Button in the toast after Sync with iCloud brought an older library up to date: shows the backup of the older copy in Finder."))
    }

    /// The older copy, backed up just before iCloud's version was laid out over it.
    private var backupBeforeICloud: URL?

    /// A Library.json older than what was last synced: brought up to date from iCloud, said in a toast, with the
    /// backup of the older copy.
    private func tellTookICloud() {
        let backup = backupBeforeICloud
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            let toast = Self.tookICloudToast(backup: backup)
            var action: (title: String, run: () -> Void)?
            if let title = toast.action, let backup { action = (title, { NSWorkspace.shared.activateFileViewerSelecting([backup]) }) }
            controller.promptToast(toast.text, symbol: "icloud", duration: 12, action: action)
        }
    }

    /// Removals held: the library here as it was before them, from iCloud, with what else changed here kept.
    func bringBackRemovals() {
        session?.bringBackHeld()
        sent()
        changed.send()
    }

    /// Removals held: removed from iCloud and every Mac too.
    func sendRemovals() {
        session?.sendHeld()
        sent()
        changed.send()
    }

    /// What was waiting has gone up (or nothing waits): the line under the switch says so, held removals or not.
    fileprivate func sent() {
        guard let session else { return }
        shown = isFull ? .full : Self.status(afterSending: shown, merged: session.state.merged, lastSynced: session.state.lastSynced)
    }

    static func status(afterSending shown: Status, merged: Bool, lastSynced: Date?) -> Status {
        merged && shown == .syncing ? .synced(lastSynced) : shown
    }

    /// What sync starts from at launch. A library that couldn't be read (and started afresh) is merged with iCloud as
    /// on a first sync, so iCloud fills it in rather than its missing spaces being removed from every Mac. A first
    /// sync that didn't finish reads all of iCloud again, not only what changed since it was cut short. `account`: the
    /// one sync was turned on with, kept apart too, so a State.json that couldn't be read doesn't let another in.
    static func stateAtLaunch(saved: SyncState, libraryWasRead: Bool, account: String? = nil) -> SyncState {
        var state = saved
        if !libraryWasRead {
            state = SyncState()
            state.account = saved.account
            state.aliases = saved.aliases
        }
        if !state.merged { state.engine = nil }
        if state.account == nil { state.account = account }
        return state
    }

    /// When each carried preference changed while sync was off, by key, so turning it on again counts each from then.
    static let preferenceTimesKey = "SyncWithICloudPreferenceTimes"
    private var preferenceObserver: NSObjectProtocol?
    private var lastPreferences: [String: SettingValue] = [:]
    private let preferenceDebouncer = Debouncer(delay: 1, maxWait: 5)

    private func currentPreferences() -> [String: SettingValue] {
        SyncPreferences.read(from: .standard, profiles: Set(Library.shared.profiles.map(\.id)))
    }

    private func watchPreferencesWhileOff() {
        guard preferenceObserver == nil else { return }
        lastPreferences = currentPreferences()
        preferenceObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferenceDebouncer.call { self?.notePreferences() } }
        }
    }

    private func notePreferences() {
        let now = currentPreferences()
        defer { lastPreferences = now }
        // While on, sync reads them as they change.
        guard !isOn else { return }
        var times = defaults.dictionary(forKey: Self.preferenceTimesKey) as? [String: Date] ?? [:]
        let changed = Set(now.keys).union(lastPreferences.keys).filter { now[$0] != lastPreferences[$0] }
        guard !changed.isEmpty else { return }
        for key in changed { times[key] = Date() }
        defaults.set(times, forKey: Self.preferenceTimesKey)
    }

    /// The account sync was turned on with, beside State.json.
    static let accountKey = "SyncWithICloudAccount"

    /// The backup turning sync on saves first, when not `backUp()`: a test's.
    var backUpFirst: (() -> URL?)?

    /// Turned on in Settings: a backup first, then the first sync merges this Mac's library with iCloud's. Without the
    /// backup (a full disk), it stays off.
    func turnOn(backingUp: (() -> URL?)? = nil) {
        guard !isOn else { return }
        guard (backingUp ?? backUpFirst ?? { self.backUp() })() != nil else { shown = .backupFailed; return }
        log.note("turned on")
        defaults.set(true, forKey: Self.enabledKey)
        stop()
        start(state: Self.stateTurningOn(saved: stateFile.load()))
    }

    /// What's kept while sync is off: which items here match which in iCloud, and what this Mac and iCloud last agreed
    /// on, so turning it on again keeps what changed on each side since (`stateTurningOn`). Not after iCloud's copy
    /// was removed (`keepingLibrary` false): then it's merged afresh.
    static func stateTurningOff(_ state: SyncState?, keepingLibrary: Bool = true) -> SyncState {
        var kept = SyncState()
        kept.aliases = state?.aliases ?? SyncAliases()
        // This Mac's ID in a first-sync claim, so a claim it made is still known as its own.
        kept.device = state?.device
        kept.claimSeen = state?.claimSeen
        guard keepingLibrary, let state, state.merged else { return kept }
        kept.merged = true
        // A first sync still going up when it was turned off carries on, and marks its claim complete.
        kept.claimed = state.claimed
        kept.base = state.base
        kept.serverPayloads = state.serverPayloads
        kept.serverDates = state.serverDates
        kept.systemFields = state.systemFields
        kept.unsent = state.unsent
        kept.emptyFolders = state.emptyFolders
        kept.removed = state.removed
        kept.keptProfiles = state.keptProfiles
        kept.libraryStamp = state.libraryStamp
        kept.lastSynced = state.lastSynced
        // Only for the same account: another one is merged afresh.
        kept.resumeAccount = state.account ?? state.resumeAccount
        return kept
    }

    /// Turned on again: what changed only here is kept, what changed only in iCloud is taken, what changed on both
    /// goes to the later (this Mac's edits made while off count from when its library was last saved), and what was
    /// removed here goes as any removal at launch does, many at once held. All of iCloud is read again, so what was
    /// removed there goes too.
    static func stateTurningOn(saved: SyncState?) -> SyncState {
        var state = stateTurningOff(saved)
        state.resumed = state.merged
        return state
    }

    /// Turned off: everything stays on this Mac, and iCloud keeps its copy.
    func turnOff(keepingLibrary: Bool = true) {
        log.note(keepingLibrary ? "turned off" : "turned off, iCloud's copy gone")
        defaults.set(false, forKey: Self.enabledKey)
        let state = session?.state ?? stateFile.load()
        stop()
        cloud.receivePushes(false)
        stateFile.saveNow(Self.stateTurningOff(state, keepingLibrary: keepingLibrary))
        defaults.removeObject(forKey: Self.accountKey)
        shown = .off
    }

    /// Remove from iCloud…: the synced copy goes from iCloud, for every Mac; this Mac keeps its own, and sync turns off.
    /// When iCloud can't or won't, sync stays as it was, on or off, and a toast says so.
    func removeFromICloud() async -> Bool {
        guard cloud.isEntitled else { shown = .notEntitled; return false }
        // Stopped first, so nothing makes the zone again on its way out.
        stop()
        do {
            try await cloud.removeZone()
        } catch where Self.isZoneGone(error) {
            // Gone already: deleted in System Settings, say.
        } catch {
            Self.log.error("removing the zone failed: \(error.localizedDescription, privacy: .public)")
            log.note("remove from iCloud failed (\(Self.logName(error)))")
            startIfOn()
            (WindowManager.shared.keyController ?? WindowManager.shared.controllers.first)?
                .promptToast(Self.notRemovedText(error), symbol: "exclamationmark.icloud", duration: 8)
            return false
        }
        log.note("removed from iCloud")
        turnOff(keepingLibrary: false)
        defaults.set(false, forKey: Self.copyKey)
        return true
    }

    static func notRemovedText(_ error: Error) -> String {
        guard status(for: error) != .notSignedIn else {
            return String(localized: "Couldn’t remove your library from iCloud. This Mac isn’t signed in to iCloud.", comment: "Toast when Remove from iCloud… in Settings › General fails because no one is signed in to iCloud. The library is still in iCloud.")
        }
        return String(localized: "Couldn’t remove your library from iCloud. Try again later.", comment: "Toast when Remove from iCloud… in Settings › General fails: no connection, or iCloud is busy. The library is still in iCloud.")
    }

    private func start(state: SyncState) {
        let session = SyncSession(host: host, state: state)
        mergedSaved = state.merged
        session.onChange = { [weak self] in
            self?.saveSoon()
            self?.noteLastSynced()
        }
        session.onTookICloud = { [weak self] in self?.tellTookICloud() }
        session.onTakingICloud = { [weak self] in self?.backupBeforeICloud = self?.backUp() }
        session.onTooBig = { [weak self] in self?.changed.send() }
        session.onTypeMissing = { [weak self] type in self?.typeMissing(type) }
        session.onTypesSaved = { [weak self] types in self?.typesSaved(types) }
        session.onEvent = { [weak self] event, names in self?.log.note(event, names) }
        session.onHeld = { [weak self] in
            self?.changed.send()
            if self?.session?.state.heldRemovals != nil { self?.tellHeld() }
        }
        session.onZoneGone = { [weak self] in self?.zoneGone(userDeleted: false) }
        session.onWaiting = { [weak self] in self?.retry.failed(nil) }
        session.onStartedOver = { [weak self] in
            self?.engine?.stop()
            self?.engine = nil
            Task { await self?.connect() }
        }
        session.onNeedsFetch = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.pushDebouncer.call { self?.fetchSoon(after: 0) } }
        }
        session.onNeedsLaterFetch = { [weak self] in
            self?.laterFetchDebouncer.call { self?.fetchSoon(after: 0) }
        }
        self.session = session
        watchLibrary()
        session.checkAfterLaunch()
        defaults.removeObject(forKey: Self.preferenceTimesKey)
        // CKSyncEngine listens for pushes too, but its own fetch on one goes through a scheduler that can refuse it.
        cloud.receivePushes(true)
        shown = .syncing
        Task { await connect() }
    }

    private func stop() {
        saveNow()
        engine?.stop()
        engine = nil
        session?.close()
        session = nil
        tokens = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        timer?.invalidate()
        timer = nil
        network?.cancel()
        network = nil
        laterFetchDebouncer.cancel()
        retry.reset()
        isFull = false
        refused = [:]
        typeRetries.values.forEach { $0() }
        typeRetries = [:]
        missingTypes = [:]
        log.saveNow()
    }

    /// Checks the account before anything goes up: a different one than before pauses until sync is turned on again.
    private func connect() async {
        guard cloud.isEntitled else { shown = .notEntitled; return }
        // One engine at a time.
        guard !connecting, engine == nil else { return }
        connecting = true
        defer { connecting = false }
        do {
            let account = try await cloud.accountStatus()
            // Turned off meanwhile: nothing to say, and nothing to try again.
            guard isOn, session != nil else { return }
            switch account {
            case .available: break
            // Signing in, or iCloud allowed again, posts CKAccountChanged.
            case .noAccount: shown = .notSignedIn; return
            case .restricted: shown = .restricted; return
            default: shown = .offline; retry.failed(nil); return
            }
            let user = try await cloud.userRecordName()
            guard let session, isOn else { return }
            // What was kept while off belongs to the account it was synced with: another one is merged afresh.
            if let earlier = session.state.resumeAccount {
                if earlier != user { session.startOver() } else { session.updateState { $0.resumeAccount = nil } }
            }
            guard Self.mayUse(account: user, saved: session.state.account) else { shown = .otherAccount; return }
            log.note(session.state.merged ? "connected" : "connected, first sync")
            session.updateState { $0.account = user }
            defaults.set(user, forKey: Self.accountKey)
            let engine = cloud.engine(for: session, owner: self)
            self.engine = engine
            session.server = engine
            engine.start()
            // What's unsent is queued again by the catch-up, after its fetch has read what was removed meanwhile.
            await catchUp()
        } catch {
            guard isOn, session != nil else { return }
            Self.log.error("connecting failed: \(error.localizedDescription, privacy: .public)")
            log.note("connecting failed (\(Self.logName(error)))")
            failed(error)
        }
    }

    /// Every connection and every fetch: the first sync's merge, or what changed elsewhere while this Mac was away;
    /// then what's waiting here goes up.
    private var catchingUp = false, catchUpAgain = false
    /// iCloud was too full for a change, and not all has gone up since. Reading from it still works, so the line says
    /// it's full rather than Last synced until a whole catch-up has gone through.
    private var isFull = false
    /// This catch-up's failure has been counted: refused changes and the error after them are one try, not several.
    private var countedFailure = false
    /// iCloud refused a change in this catch-up for another reason, which the line says.
    private var refusedChange = false

    /// One at a time: one asked for meanwhile runs once more after it.
    func catchUp() async {
        guard !catchingUp else { catchUpAgain = true; return }
        catchingUp = true
        defer { catchingUp = false }
        repeat {
            catchUpAgain = false
            await catchUpOnce()
        } while catchUpAgain
    }

    private func catchUpOnce() async {
        guard let engine, let session else { return }
        lastFetch = Date()
        countedFailure = false
        refusedChange = false
        do {
            try await Self.catchUp(session, through: engine, isCurrent: { [weak self] in self?.session === session }) { [weak self] first in
                guard let self else { return }
                if first {
                    self.defaults.set(true, forKey: Self.copyKey)
                    shown = .synced(session.state.lastSynced)
                }
                if session.state.resumed { session.updateState { $0.resumed = false } }
            }
            guard self.session === session, self.engine === engine, session.state.merged, !countedFailure else { return }
            // Only now, with what waited here gone up too, does a full iCloud's wait start over.
            retry.succeeded()
            isFull = false
            if !refusedChange { shown = .synced(session.state.lastSynced) }
        } catch {
            Self.log.error("syncing failed: \(error.localizedDescription, privacy: .public)")
            log.note("sync failed (\(Self.logName(error)))")
            guard self.session === session else { return }
            if Self.isZoneGone(error) {
                zoneMissing(error)
                return
            }
            guard !countedFailure else { return }
            countedFailure = true
            failed(error)
        }
    }

    /// A fetch, merged as the first sync when it hasn't been yet, then a send. The first sync merges only once
    /// everything in iCloud has been read; later fetches settle as their changes arrive.
    static func catchUp(_ session: SyncSession, through server: SyncTransport, isCurrent: () -> Bool = { true },
                        fetched: (_ first: Bool) -> Void = { _ in }) async throws {
        do {
            try await server.fetchChanges(.zone)
        } catch where isZoneGone(error) && !session.state.merged {
            // No zone yet before the first sync: iCloud has nothing, and the send makes it.
        }
        guard isCurrent() else { return }
        let first = !session.state.merged
        if first { session.fetchFinished() }
        if !session.state.merged {
            // This Mac's claim on an empty iCloud goes up first; once it's saved, the library follows.
            session.requeue()
            try await server.sendChanges()
            // Not merged still: another Mac's first sync is going up, and this one reads again later.
            guard session.state.merged else { return }
        }
        fetched(first)
        session.requeue()
        try await server.sendChanges()
        // The first sync's library has all gone up: its claim, marked complete, goes too.
        if session.state.unsent.contains(SyncName.claim) { try await server.sendChanges() }
    }

    /// The status for a failure, and the next try unless waiting won't help.
    private func failed(_ error: Error) {
        shown = Self.status(for: error) ?? (SyncRetry.isPermanent(error) ? .failed(error.localizedDescription) : .offline)
        if let wait = retry.failed(error) { log.note("trying again in \(Int(wait)) s") } else { log.note("waiting for the account or the network") }
    }

    /// What failed is tried again: connecting, the first sync, or a fetch and what's waiting to go up.
    private func tryAgain() {
        guard isOn, session != nil else { return }
        lastFetch = Date()
        guard engine != nil else { Task { await connect() }; return }
        Task { await catchUp() }
    }

    private func watchLibrary() {
        tokens = [Library.shared.changed.observe { [weak self] in self?.localChangedSoon() }]
        tokens += watchTabsAndExtensions()
        carried = currentPreferences()
        observers = [
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // Sync's own writes of what came from iCloud aren't changes made here.
                    if self.host.isWriting || self.session?.isApplying == true { self.carried = self.currentPreferences(); return }
                    self.carriedDebouncer.call { [weak self] in self?.preferencesChanged() }
                }
            },
            // Without a push, a Mac coming back to Zigzag still sees what changed.
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fetchSoon(after: 60) }
            },
            // Signed in again, or into another account: checked before anything goes up.
            NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.accountChanged() }
            },
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.woke() }
            },
        ]
        watchNetwork()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fetchSoon(after: 5 * 60) }
        }
    }

    /// The carried preferences as last read while on.
    private var carried: [String: SettingValue] = [:]
    private let carriedDebouncer = Debouncer(delay: 0.5, maxWait: 5)

    private func preferencesChanged() {
        guard Self.carriedPreferencesChanged(&carried, now: currentPreferences()) else { return }
        localChangedSoon()
    }

    /// Whether a defaults change touched what sync carries; a window's frame or another Mac-only key doesn't.
    static func carriedPreferencesChanged(_ last: inout [String: SettingValue], now: [String: SettingValue]) -> Bool {
        guard now != last else { return false }
        last = now
        return true
    }

    private func localChangedSoon() {
        guard let session, !session.isApplying, !host.isWriting else { return }
        localDebouncer.call { [weak self] in self?.session?.localChanged() }
    }

    /// A fetch when the last was at least `after` seconds ago.
    private func fetchSoon(after seconds: TimeInterval) {
        guard session != nil, Date().timeIntervalSince(lastFetch) > seconds else { return }
        lastFetch = Date()
        // Not connected yet (signed out, offline at launch), or the first sync didn't finish: tried again.
        guard engine != nil else { Task { await connect() }; return }
        Task { await catchUp() }
    }

    /// What failed is tried again, and otherwise what changed while the Mac slept is fetched.
    private func woke() {
        if retry.failures > 0 || retry.isStopped { retry.soon() } else { fetchSoon(after: 60) }
    }

    /// The network coming back tries again at once.
    private func watchNetwork() {
        let monitor = NWPathMonitor()
        reachable = nil
        monitor.pathUpdateHandler = { [weak self] path in
            let now = path.status == .satisfied
            MainActor.assumeIsolated {
                guard let self else { return }
                if now, self.reachable == false { self.retry.soon() }
                self.reachable = now
            }
        }
        monitor.start(queue: .main)
        network = monitor
    }

    /// A push from iCloud: another Mac changed something, so the zone is fetched.
    func remoteNotification(_ userInfo: [AnyHashable: Any]) {
        guard isOn, session != nil, Self.isOurPush(userInfo) else { return }
        log.note("push from iCloud")
        pushDebouncer.call { [weak self] in self?.fetchSoon(after: 0) }
    }

    static func isOurPush(_ userInfo: [AnyHashable: Any]) -> Bool {
        CKNotification(fromRemoteNotificationDictionary: userInfo)?.containerIdentifier == containerID
    }

    // MARK: Saving the state

    private func saveSoon() {
        (mergedSaved ? settledSaveDebouncer : saveDebouncer).call { [weak self] in self?.writeState() }
    }

    /// Before quitting, and when sync stops: Library.json first, then what changed in it read now, not at the next
    /// launch, then sync's own state, on disk before this returns.
    func saveNow() {
        log.saveNow()
        Library.shared.flush()
        localDebouncer.cancel()
        let written = session?.state.wroteLibrary
        session?.localChanged()
        // That can lay the library out again: saved too, or the next launch would take what's missing for removed.
        if session?.state.wroteLibrary != written { Library.shared.flush() }
        writeState(now: true)
    }

    /// A copy of the state goes to `stateFile`, which encodes and writes it off the main thread.
    private func writeState(now: Bool = false) {
        saveDebouncer.cancel()
        settledSaveDebouncer.cancel()
        guard let session else { return }
        var state = session.state
        mergedSaved = state.merged
        if let engine { state.engine = engine.serialization ?? state.engine }
        if now { stateFile.saveNow(state) } else { stateFile.save(state) }
    }

    // MARK: Before the first sync

    /// A Zigzag backup of what's here now, in Backups, with every preference sync carries. Restoring it (File › Import)
    /// adds back what's missing; it doesn't undo renames or remove what the merge added.
    @discardableResult
    func backUp() -> URL? {
        let folder = Paths.directory("Backups")
        guard let data = try? ZigzagBackup.make(managers: [], openTabs: false, history: false).encoded() else { return nil }
        let url = DataExport.unusedFile(named: DataExport.backupName(), in: folder)
        return (try? data.write(to: url, options: .atomic)) != nil ? url : nil
    }

    // MARK: From the engine

    fileprivate func engineEvent(_ status: Status) {
        if case .failed = status { refusedChange = true }
        shown = status
    }

    private var beforeFetch = Status.off

    func engineFetches() {
        if shown != .syncing { beforeFetch = shown }
        shown = .syncing
    }

    /// The engine's fetch ended, which it says of one that failed too. `answered`: iCloud answered it.
    func engineFetched(answered: Bool) {
        guard let session else { return }
        if isFull { shown = .full; return }
        // One that brought nothing may have failed: what was wrong before still is, until a catch-up goes through.
        let isTryingAgain = retry.failures > 0 || retry.isStopped
        shown = !answered && isTryingAgain ? beforeFetch : .synced(session.state.lastSynced)
    }

    /// iCloud is full: changes wait here, tried again with the usual waits.
    func iCloudFull() {
        isFull = true
        shown = .full
        guard !countedFailure || !retry.isWaiting else { return }
        countedFailure = true
        retry.failed(CKError(.quotaExceeded))
    }

    func accountChanged() {
        log.note("iCloud account changed")
        // Signed out or another account: nothing more goes up or comes down; the library here stays.
        retry.reset()
        isFull = false
        engine?.stop()
        engine = nil
        session?.server = nil
        Task { await connect() }
    }

    /// Our zone isn't in iCloud. Before the first sync that's an empty iCloud; after it, the zone was removed or reset.
    fileprivate func zoneMissing(_ error: Error) {
        zoneGone(userDeleted: Self.isUserDeleted(error))
    }

    enum ZoneGone: Equatable { case reset, removed, askWhy }

    /// What the zone found gone after the first sync, by a fetch, a save or a removal, means. Deleted by the user
    /// (iCloud's data deleted in System Settings): removed. Gone while sync was off here: merged afresh, as sync was
    /// just turned on. Otherwise iCloud's copy reset and Remove from iCloud on another Mac both leave it not found,
    /// and the database's own changes say which (`isReset`).
    static func zoneGone(userDeleted: Bool, resumed: Bool) -> ZoneGone {
        if userDeleted { return .removed }
        return resumed ? .reset : .askWhy
    }

    /// The database's note of the zone's deletion: iCloud's copy reset (its keys) merges again; removed, deleted in
    /// System Settings, or no note at all, sync turns off.
    static func isReset(_ reason: CKDatabase.DatabaseChange.Deletion.Reason?) -> Bool { reason == .encryptedDataReset }

    static func isUserDeleted(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        if error.code == .userDeletedZone { return true }
        return error.partialErrorsByItemID?.values.contains { isUserDeleted($0) } == true
    }

    /// A zone found gone is decided once: what a question still on its way finds changes nothing after.
    private var zoneDecisions = 0
    private var askingWhyZoneGone = false

    fileprivate func zoneGone(userDeleted: Bool) {
        guard let session, session.state.merged else { return }
        switch Self.zoneGone(userDeleted: userDeleted, resumed: session.state.resumed) {
        case .reset: zoneDeleted(reset: true)
        case .removed: zoneDeleted(reset: false)
        case .askWhy:
            guard !askingWhyZoneGone, let engine else { return }
            askingWhyZoneGone = true
            let decided = zoneDecisions
            Task {
                let reason: CKDatabase.DatabaseChange.Deletion.Reason?
                do {
                    reason = try await engine.zoneDeletion()
                } catch {
                    // No answer (offline): nothing is decided; sync stays on, its state kept, and asks again later.
                    askingWhyZoneGone = false
                    guard self.session === session else { return }
                    Self.log.error("asking why the zone is gone failed: \(error.localizedDescription, privacy: .public)")
                    failed(error)
                    return
                }
                askingWhyZoneGone = false
                // The database's changes, read meanwhile, may have decided it already.
                guard self.session === session, zoneDecisions == decided else { return }
                zoneDeleted(reset: Self.isReset(reason))
            }
        }
    }

    static func isZoneGone(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        if error.code == .zoneNotFound || error.code == .userDeletedZone { return true }
        return error.partialErrorsByItemID?.values.contains { isZoneGone($0) } == true
    }

    fileprivate func zoneDeleted(reset: Bool) {
        zoneDecisions += 1
        log.note(reset ? "iCloud's copy was reset" : "iCloud's copy was removed")
        if reset {
            // iCloud's copy was reset (its encryption keys): this Mac's library goes up again, merged as on a first sync.
            session?.startOver()
            engine?.stop()
            engine = nil
            Task { await connect() }
        } else {
            // Remove from iCloud on another Mac, or iCloud's data deleted in System Settings: sync stops here too, and
            // the library here stays.
            turnOff(keepingLibrary: false)
            defaults.set(false, forKey: Self.copyKey)
            shown = .removedElsewhere
        }
    }

    /// Only the account sync was turned on with: another one waits until sync is turned on again, and asked.
    static func mayUse(account: String, saved: String?) -> Bool { saved.map { $0 == account } ?? true }

    static func status(for error: Error) -> Status? {
        guard let error = error as? CKError else { return nil }
        switch error.code {
        case .notAuthenticated: return .notSignedIn
        case .quotaExceeded: return .full
        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy,
             .serverRejectedRequest, .internalError, .serverResponseLost: return .offline
        case .managedAccountRestricted: return .restricted
        case .partialFailure:
            // A save's partial failure: one record refused for a full iCloud means iCloud is full, not unreachable.
            let inner = (error.partialErrorsByItemID ?? [:]).values.compactMap { $0 as? CKError }
            if inner.contains(where: { $0.code == .quotaExceeded }) { return .full }
            if inner.contains(where: { $0.code == .notAuthenticated }) { return .notSignedIn }
            return nil
        default: return nil
        }
    }
}

// MARK: - iCloud itself

/// What sync asks of iCloud: CloudKit, or a test's stand-in.
protocol SyncCloud: AnyObject {
    /// Whether this build may use the container.
    var isEntitled: Bool { get }
    func accountStatus() async throws -> CKAccountStatus
    /// The signed-in account's own name for this app (its user record's).
    func userRecordName() async throws -> String
    /// What fetches and sends for `session`.
    func engine(for session: SyncSession, owner: ICloudSync) -> SyncEngine
    /// Remove from iCloud…: the library's zone goes, for every Mac.
    func removeZone() async throws
    /// iCloud's pushes for this app, on or off.
    func receivePushes(_ on: Bool)
}

/// What fetches and sends: CKSyncEngine, or a test's stand-in.
protocol SyncEngine: SyncServer, SyncTransport {
    /// The engine's own state, kept in State.json.
    var serialization: Data? { get }
    func start()
    func stop()
    /// Why the zone is gone, as the database's changes say, or nil when they say nothing.
    /// Throws when the database couldn't be asked (offline): no answer, never taken for one.
    func zoneDeletion() async throws -> CKDatabase.DatabaseChange.Deletion.Reason?
}

/// The private database of the signed-in iCloud account.
final class CloudKitCloud: SyncCloud {
    /// Made only when it's used: a build signed without the container would stop at it.
    private lazy var container = CKContainer(identifier: ICloudSync.containerID)

    var isEntitled: Bool {
        #if DEBUG
        // The test host never reaches a real iCloud account (tests use their own stand-in), and a test copy only when
        // launched with --sync-with-icloud.
        if DevDefaults.testsData != nil || !DevDefaults.mayUseICloud() { return false }
        #endif
        return ICloudSync.isEntitled
    }

    func accountStatus() async throws -> CKAccountStatus { try await container.accountStatus() }
    func userRecordName() async throws -> String { try await container.userRecordID().recordName }
    func engine(for session: SyncSession, owner: ICloudSync) -> SyncEngine { CloudEngine(container: container, session: session, owner: owner) }

    func removeZone() async throws {
        // It throws only when the whole request fails; what became of the zone is in its own result.
        let result = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [ICloudSync.zoneID])
        try result.deleteResults[ICloudSync.zoneID]?.get()
    }

    func receivePushes(_ on: Bool) {
        if on { NSApplication.shared.registerForRemoteNotifications() } else { NSApplication.shared.unregisterForRemoteNotifications() }
    }
}

/// While sync asks why the zone is gone, the zone's deletion that the database's changes bring is kept for it to
/// decide, never acted on as it arrives; at other times it's acted on at once.
final class SyncZoneDeletionWatch {
    private(set) var isAsking = false
    private var seen: CKDatabase.DatabaseChange.Deletion.Reason?

    /// The database's changes brought the zone's deletion. Returns whether the one asking takes it; if not, it's
    /// acted on now.
    func noted(_ reason: CKDatabase.DatabaseChange.Deletion.Reason) -> Bool {
        guard isAsking else { return false }
        seen = reason
        return true
    }

    /// The deletion `fetch` brought, or nil when it brought none. Throws when the fetch failed before bringing one:
    /// no answer, never taken for one.
    func ask(_ fetch: () async throws -> Void) async throws -> CKDatabase.DatabaseChange.Deletion.Reason? {
        isAsking = true
        seen = nil
        defer { isAsking = false }
        do {
            try await fetch()
        } catch {
            if let seen { return seen }
            throw error
        }
        return seen
    }
}

// MARK: - The state file

/// Sync's State.json, encoded and written off the main thread: one write at a time, in the order they were asked
/// for, each from the copy handed over then, and none when it would write what's there already. Reads wait for the
/// writes before them.
nonisolated final class SyncStateFile: @unchecked Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "app.zigzag.sync-state", qos: .utility)
    /// What was written last; touched only on `queue`.
    private var lastWritten: Data?

    init(url: URL) { self.url = url }

    /// Written soon, after what was asked for before it.
    func save(_ state: SyncState) { queue.async { self.write(state) } }

    /// Written now, after what was asked for before it: before quitting, and when sync stops or turns off.
    @discardableResult
    func saveNow(_ state: SyncState) -> Bool { queue.sync { write(state) } }

    /// What's on disk once every write asked for has landed.
    func load() -> SyncState? { queue.sync { JSONStore.load(SyncState.self, from: url) } }

    @discardableResult
    private func write(_ state: SyncState) -> Bool {
        guard let data = JSONStore.encode(state) else { return false }
        if data == lastWritten { return true }
        guard JSONStore.write(data, to: url) else { return false }
        lastWritten = data
        return true
    }
}

// MARK: - The sync log

/// The last 200 things sync did, for Help › Report a Problem: each with its time and how many records of which kind,
/// never an address, a title or an error's own words. Kept in memory and in Sync/State Log.json, so it outlasts a quit.
nonisolated final class SyncLog: @unchecked Sendable {
    struct Entry: Codable, Equatable {
        var date: Date
        var event: String
        /// Records by kind ("page", "space", "settings"), how many of each.
        var kinds: [String: Int]?
    }

    static let keep = 200
    private let url: URL?
    private let lock = NSLock()
    private var entries: [Entry]
    private var saveScheduled = false
    private let queue = DispatchQueue(label: "app.zigzag.sync-log", qos: .utility)

    init(url: URL?) {
        self.url = url
        entries = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// A record's kind from its name: "page.<UUID>" is a page, "settings" is itself.
    static func kind(_ name: String) -> String { String(name.prefix { $0 != "." }) }

    func note(_ event: String, _ names: some Sequence<String> = [String](), at date: Date = Date()) {
        var kinds: [String: Int] = [:]
        for name in names { kinds[Self.kind(name), default: 0] += 1 }
        let schedule = lock.withLock {
            entries.append(Entry(date: date, event: event, kinds: kinds.isEmpty ? nil : kinds))
            if entries.count > Self.keep { entries.removeFirst(entries.count - Self.keep) }
            defer { saveScheduled = true }
            return !saveScheduled
        }
        if schedule, url != nil { queue.asyncAfter(deadline: .now() + 2) { self.save() } }
    }

    var all: [Entry] { lock.withLock { entries } }

    /// One line each, oldest first: "2026-11-28 21:04:05 fetched: 3 page, 1 space".
    var lines: [String] {
        let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash).dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeSeparator(.colon)
        return all.map { entry in
            let kinds = (entry.kinds ?? [:]).sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
            return "\(entry.date.formatted(format)) \(entry.event)" + (kinds.isEmpty ? "" : ": \(kinds)")
        }
    }

    /// On disk now, before quitting.
    func saveNow() { queue.sync { save() } }

    private func save() {
        let entries = lock.withLock { saveScheduled = false; return self.entries }
        guard let url, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// What Settings › General › Sync details shows: when sync last went through, what iCloud has by kind, what waits to
/// be sent, and what iCloud couldn't take. Kinds are counted from record names, so a new kind shows once `SyncKind`
/// has it.
struct SyncDetails: Equatable {
    var lastSynced: Date?
    var inICloud: [SyncKind: Int] = [:]
    /// Records changed here that iCloud hasn't confirmed yet.
    var waiting = 0
    /// Records iCloud refused for a reason other than a conflict, which go up again with the next sync.
    var refused = 0
    var tooBig = SyncTooBig()
}

// MARK: - The status line

/// The status the line under the switch shows. Once the first sync has completed, a fetch or send keeps the line as
/// it was and says Syncing… only when it's still going after `delay`; everything else shows at once.
final class SyncStatusLine {
    static let delay: TimeInterval = 1.5

    /// Runs the work after the delay and returns what cancels it; tests run it by hand.
    var schedule: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = { delay, work in
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
    var onChange: (() -> Void)?
    private(set) var status: ICloudSync.Status = .off
    private var cancelPending: (() -> Void)?

    /// `lastSynced`: nil before the first sync has completed, or turned on again, which shows Syncing… at once.
    func update(_ new: ICloudSync.Status, lastSynced: Date?) {
        guard new == .syncing, let lastSynced else {
            cancel()
            set(new)
            return
        }
        if status == .off { set(.synced(lastSynced)) }
        guard status != .syncing, cancelPending == nil else { return }
        cancelPending = schedule(Self.delay) { [weak self] in
            self?.cancelPending = nil
            self?.set(.syncing)
        }
    }

    private func set(_ new: ICloudSync.Status) {
        guard new != status else { return }
        status = new
        onChange?()
    }

    private func cancel() {
        cancelPending?()
        cancelPending = nil
    }
}

// MARK: - Trying again

/// A fetch or send that failed is tried again: after 30 seconds, then twice as long each time up to 30 minutes, a
/// little sooner at random so Macs don't all ask at once, and never sooner than iCloud asks. The network coming back
/// or the Mac waking tries at once. An error that waiting won't fix waits for one of those, or for the account.
final class SyncRetry {
    static let first: TimeInterval = 30
    static let longest: TimeInterval = 30 * 60
    /// A try at once still waits this long after the last, so a flapping network isn't a loop.
    static let shortest: TimeInterval = 5

    /// Runs the work after the delay and returns what cancels it; tests run it by hand.
    var schedule: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = { delay, work in
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
    /// A share of the wait, from 0.8 to 1.
    var jitter: () -> Double = { .random(in: 0.8...1) }
    var now: () -> Date = Date.init
    /// The try itself.
    var onRetry: (() -> Void)?

    /// Failures in a row since the last success.
    private(set) var failures = 0
    /// Stopped by an error waiting won't fix.
    private(set) var isStopped = false
    private var cancelPending: (() -> Void)?
    private var lastTry = Date.distantPast
    var isWaiting: Bool { cancelPending != nil }

    /// The wait before the next try after `failures` failures in a row.
    static func delay(afterFailures failures: Int, retryAfter: TimeInterval? = nil, jitter: Double = 1) -> TimeInterval {
        let doubled = first * pow(2, Double(max(0, min(failures - 1, 16))))
        return max(min(doubled, longest) * jitter, retryAfter ?? 0)
    }

    /// Waiting won't fix these: they show their status and wait for the account, the network or a wake. A full iCloud
    /// isn't one: room is made without a sign, so it's tried again on the usual schedule.
    static func isPermanent(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .notAuthenticated, .managedAccountRestricted, .incompatibleVersion, .badContainer,
             .badDatabase, .missingEntitlement, .permissionFailure:
            return true
        default:
            return false
        }
    }

    /// After a failure (nil for one without an error, like an account iCloud can't check yet): the wait before the
    /// next try, or nil when there's none.
    @discardableResult
    func failed(_ error: Error?) -> TimeInterval? {
        cancel()
        if let error, Self.isPermanent(error) {
            isStopped = true
            return nil
        }
        isStopped = false
        failures += 1
        let delay = Self.delay(afterFailures: failures, retryAfter: (error as? CKError)?.retryAfterSeconds, jitter: jitter())
        wait(delay)
        return delay
    }

    func succeeded() {
        cancel()
        failures = 0
        isStopped = false
    }

    /// The network came back or the Mac woke: what failed is tried now, without starting the waits over.
    func soon() {
        guard failures > 0 || isStopped else { return }
        cancel()
        wait(max(0, Self.shortest - now().timeIntervalSince(lastTry)))
    }

    /// Sync turned off or started again: nothing waits.
    func reset() { succeeded() }

    private func wait(_ delay: TimeInterval) {
        cancelPending = schedule(delay) { [weak self] in
            guard let self else { return }
            self.cancelPending = nil
            self.lastTry = self.now()
            self.onRetry?()
        }
    }

    private func cancel() {
        cancelPending?()
        cancelPending = nil
    }
}

// MARK: - What syncs

extension ICloudSync {
    /// Settings › General › Sync with iCloud › What syncs (#595). A kind turned off keeps iCloud's copy and this Mac's
    /// as they are; turned on again, it merges as a first sync does.
    func choice(_ kind: SyncChoices.Kind) -> Bool { SyncChoices.read(from: defaults)[kind] }

    func setChoice(_ kind: SyncChoices.Kind, _ on: Bool) {
        guard choice(kind) != on else { return }
        // What changed here goes up first, as it was chosen.
        session?.localChanged()
        SyncChoices.write(kind, on, to: defaults)
        if on { session?.kindTurnedOn() } else { session?.localChanged() }
        changed.send()
    }

    /// Tabs and extensions changed here: read after a pause, so a page that keeps changing its address isn't sent each
    /// time. When windows come up after none could be read, what iCloud has is laid out.
    fileprivate func watchTabsAndExtensions() -> [SignalToken] {
        SyncTabsHost.shared.clock = { [weak self] in self?.session?.tabsNow() ?? Date() }
        var tokens = [SyncTabsHost.shared.changed.observe { [weak self] in
            guard let self, SyncChoices.read(from: self.defaults).syncsOpenTabs else { return }
            self.tabsDebouncer.call { [weak self] in
                guard let self, let session = self.session, !session.isApplying, !self.host.isWriting else { return }
                if SyncTabsHost.shared.windowsCameUp() {
                    session.layOutAgain()
                } else {
                    session.localChanged()
                }
            }
        }]
        if #available(macOS 15.4, *) {
            tokens.append(ExtensionCenter.changed.observe { [weak self] in
                guard let self, SyncChoices.read(from: self.defaults).extensions else { return }
                self.localChangedSoon()
            })
        }
        return tokens
    }
}

// MARK: - The library it reads and writes

/// Zigzag's own library and preferences, for sync.
final class AppSyncHost: SyncHost {
    /// While it writes, the library's change signal isn't one made here.
    private(set) var isWriting = false

    var libraryStamp: Date? {
        (try? FileManager.default.attributesOfItem(atPath: Paths.library.path))?[.modificationDate] as? Date
    }

    var settingTimes: [String: Date] { UserDefaults.standard.dictionary(forKey: ICloudSync.preferenceTimesKey) as? [String: Date] ?? [:] }

    func read() -> SyncLibrary {
        let library = Library.shared
        var synced = SyncLibrary(contents: library.contents, searchEngine: library.searchEngine,
                                 settings: SyncPreferences.read(from: .standard, profiles: Set(library.profiles.map(\.id))))
        synced.choices = SyncChoices.read()
        if synced.choices.syncsOpenTabs { synced.openTabs = SyncTabsHost.shared.read(library.contents) }
        if synced.choices.extensions { synced.extensions = SyncExtensionsHost.shared.read() }
        return synced
    }

    func write(_ synced: SyncLibrary) {
        isWriting = true
        defer { isWriting = false }
        let library = Library.shared
        let before = read()
        library.applySynced(synced.contents)
        if synced.searchEngine != library.searchEngine { library.searchEngine = synced.searchEngine }
        var changes: [String: SettingValue?] = [:]
        for key in Set(before.settings.keys).union(synced.settings.keys) where before.settings[key] != synced.settings[key] {
            changes[key] = .some(synced.settings[key])
        }
        if !changes.isEmpty { Self.writePreferences(changes) }
        if let tabs = synced.openTabs, let had = before.openTabs, tabs != had { SyncTabsHost.shared.write(tabs, over: had) }
        if let extensions = synced.extensions, let had = before.extensions, extensions != had { SyncExtensionsHost.shared.write(extensions, over: had) }
    }
}

// MARK: - What a synced preference does

/// A preference sync or a restored backup writes takes effect as the same change made here does: what its own setter
/// does besides saving it (telling windows, open pages, the content blocker or extensions) is done too, once per write.
enum SyncedPreferenceEffects {
    /// Carried preferences whose setters only save them: read each time they're used, so nothing more is needed.
    static let readWhenUsed: Set<String> = [
        "AskBeforeQuitting", "LaunchChoice", "DownloadsAskWhere", "FormsAutofill", "NewSpacesGetOwnProfile", "OpensExternalLinksInMini",
        "CaptureMode", "CardFinish", "sidebarDoubleClickNewTab", "ShowLinkAddressOnHover", "ReduceMotion", "ControlTabOrder", TabNumbers.openOnlyKey, "VimKeys",
        "NestsOpenedLinks", "ArchiveTabsAfter", "SleepsBusyTabs", "NewTabPlace", "NewTabPlaceOtherwise", "PictureInPictureFollowsTabs",
        "PictureInPictureWhenLeaving", "SwipeBetweenPages", "OffersToPinWanderedPage", "InPageMini", "LinkPreviewPresentation", "LinkPreviewActivation.popover", "LinkPreviewActivation.inPageMini",
        "LinkPreviewActivation.standaloneMini", "SearchSuggestions",
        "CommandBarSources", "CustomSearchTemplate", "pdfTwoPages", "ProtectsIPFromWebRTC", "JavaScriptAllowed", "JavaScriptOffSites", "CookieBanners",
        "CookieBannersHandledSites", "CookieBannersLeftSites", "TranslateInto", "TranslateOffers", "ReaderFace", "ReaderSize",
        "ReaderTheme", "ReaderWidth", "ZoomLevels", "UserAgentSites", "KeepAwakeSites",
    ]

    private struct Effect {
        var keys: Set<String>
        var run: (_ changed: Set<String>, _ before: [String: SettingValue?]) -> Void
    }

    private static func post(_ name: Notification.Name) { NotificationCenter.default.post(name: name, object: nil) }

    /// The rest, each with what its setter does.
    private static let effects: [Effect] = [
        Effect(keys: ["borderlessPage"]) { _, _ in post(BrowserRootView.borderlessChanged) },
        Effect(keys: ["addressBarPlace", "addressAbovePage"]) { _, _ in post(BrowserRootView.addressPlaceChanged) },
        Effect(keys: ["sidebarOnRight"]) { _, _ in post(BrowserRootView.sidebarSideChanged) },
        Effect(keys: [BrowserRootView.shortFloatingKey]) { _, _ in post(BrowserRootView.shortFloatingChanged) },
        Effect(keys: [SidebarClosedForm.defaultsKey]) { _, _ in post(BrowserRootView.closedFormChanged); post(BrowserRootView.closedFormChosen) },
        Effect(keys: [SidebarView.pinnedTilesKey]) { _, _ in post(SidebarView.pinnedTilesChanged) },
        Effect(keys: [SidebarView.privatePinsKey]) { _, _ in post(SidebarView.privatePinsChanged) },
        Effect(keys: [BookmarksBar.key, BookmarksBar.iconsOnlyKey]) { _, _ in post(BookmarksBar.shownChanged) },
        Effect(keys: [TopBarView.sizeKey]) { _, _ in post(TopBarView.sizeChanged) },
        Effect(keys: ["LargeSpaceNames", SpaceHeaderView.shownKey]) { _, _ in post(SpaceHeaderView.styleChanged) },
        Effect(keys: [TabListOptions.labelKey, TabListOptions.newTabKey]) { _, _ in post(TabListOptions.changed) },
        Effect(keys: [AddressOptions.fullKey, AddressOptions.wideKey, AddressOptions.starKey]) { _, _ in post(AddressOptions.changed) },
        Effect(keys: [EmptyPageOptions.searchKey]) { _, _ in post(EmptyPageOptions.changed) },
        Effect(keys: ["FavoritesPerRow"]) { _, _ in post(FavoritesView.perRowChanged) },
        Effect(keys: ["DefaultZoom"]) { _, before in ZoomLevels.defaultZoomChanged(from: ZoomLevels.defaultZoom(before["DefaultZoom"] ?? nil)) },
        Effect(keys: ["DarkPages", "DarkPagesPureBlack", "DarkPagesOnSites", "DarkPagesOffSites", "DarkPagesForcedSites"]) { _, _ in DarkPages.refreshAll() },
        Effect(keys: [PDFPictures.key]) { _, _ in PDFPictures.changed.send() },
        Effect(keys: [EdgeSidebar.defaultsKey, EdgeSidebar.onlyOnItsSpaceKey]) { _, _ in
            EdgeSidebar.shared.setOn(EdgeSidebar.isOn)
            EdgeSidebar.shared.setOnlyOnItsSpace(EdgeSidebar.isOnlyOnItsSpace)
        },
        Effect(keys: [SidebarAppearance.key]) { _, _ in SidebarAppearance.reload() },
        Effect(keys: [AppIconTint.defaultsKey]) { _, _ in AppIconTint.shared.refresh() },
        Effect(keys: ["WindowsShareTabs"]) { _, _ in WindowManager.shared.tabSharingChanged() },
        Effect(keys: ["FullScreenFills", "FullScreenPageSites", "FullScreenScreenSites"]) { _, _ in PageFullScreen.changed.send() },
        Effect(keys: ["ShortcutOverrides"]) { _, _ in Shortcuts.reapply() },
        Effect(keys: ["TranslateAlways", "TranslateNever", "TranslateNeverSites"]) { _, _ in PageTranslator.choicesChanged.send() },
        Effect(keys: ["SiteIcons"]) { _, _ in SiteIcons.refreshTabs() },
        Effect(keys: [SiteSearches.key, SiteSearches.learnedKey, SiteSearches.builtInKey]) { _, _ in SiteSearches.changed.send() },
        Effect(keys: ["DeveloperTools", "DeveloperToolsInBar", "DevelopmentSites", "DeveloperPageSizes"]) { _, _ in DeveloperTools.changed.send() },
        // Compatibility mode, zaps and styles: extensions and the content blocker are told, and open pages of each site
        // that changed get its zaps and style again.
        Effect(keys: [SiteBoosts.key]) { _, before in
            SiteCompatibility.apply()
            for site in changedSites(before[SiteBoosts.key] ?? nil) { PageBoosts.refreshOpenTabs(site: site) }
        },
        // Told once: compatibility mode tells the blocker too.
        Effect(keys: ["BlockAdsAndTrackers", "AdsAllowedSites"]) { changed, _ in
            if !changed.contains(SiteBoosts.key) { ContentBlocker.changed.send() }
        },
        Effect(keys: [ProfileKey.extensionsOffSites.rawValue]) { changed, _ in
            guard !changed.contains(SiteBoosts.key), #available(macOS 15.4, *) else { return }
            for profile in Profiles.shared.all {
                guard let host = profile.startedExtensions else { continue }
                for id in profile.installs.installedIDs { host.applySiteAccess(id) }
            }
        },
    ]

    /// Every carried preference with an effect.
    static var keysWithEffects: Set<String> { effects.reduce([]) { $0.union($1.keys) } }

    /// After sync or a backup wrote `changed`, which held `before`.
    static func apply(changed: Set<String>, before: [String: SettingValue?]) {
        // A profile's own preference counts as its kind.
        let kinds = Set(changed.map { key in SyncPreferences.profileKeys.first { key.hasPrefix($0.rawValue + ".") }?.rawValue ?? key })
        for effect in effects where !effect.keys.isDisjoint(with: kinds) { effect.run(kinds, before) }
    }

    /// The sites whose zaps, style or compatibility mode differ from what they were.
    private static func changedSites(_ before: SettingValue?) -> Set<String> {
        func boosts(_ value: SettingValue?) -> [String: SiteBoost] {
            guard case .data(let data)? = value else { return [:] }
            return (try? JSONDecoder().decode([String: SiteBoost].self, from: data)) ?? [:]
        }
        let old = boosts(before), new = SiteBoosts.all
        return Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }
    }
}

extension AppSyncHost {
    /// Preferences from another Mac, written as they came, then each takes effect as the same change made here does.
    /// One already as it is here changes nothing and does nothing.
    static func writePreferences(_ changes: [String: SettingValue?]) {
        let defaults = UserDefaults.standard
        var before: [String: SettingValue?] = [:], after: [String: SettingValue?] = [:]
        for (key, value) in changes where SyncPreferences.owner(key).carried {
            let current = defaults.object(forKey: key).flatMap(SettingValue.init)
            let value = key == "SiteIcons" ? SyncPreferences.keepingImages(value, of: current) : value
            guard current != value else { continue }
            before[key] = .some(current)
            after[key] = .some(value)
        }
        guard !before.isEmpty else { return }
        SyncPreferences.write(after, to: defaults)
        SyncedPreferenceEffects.apply(changed: Set(before.keys), before: before)
    }
}

// MARK: - CloudKit

/// CKSyncEngine on the private database, one zone. Records carry their fields as JSON (`payload`) and their date
/// (`modified`), so a newer Zigzag adds fields without a new schema.
final class CloudEngine: SyncEngine, CKSyncEngineDelegate {
    private let container: CKContainer
    private weak var session: SyncSession?
    private weak var owner: ICloudSync?
    private var engine: CKSyncEngine?
    private(set) var serialization: Data?
    /// When the engine's current fetch started.
    private var fetchStarted: Date?
    /// iCloud answered the engine's current fetch with something: a fetch's end says nothing of one that failed.
    private var fetchAnswered = false
    /// When the engine's current send started, by this Mac's clock.
    private var sendStarted: Date?
    /// While `zoneDeletion` asks, the zone's deletion the database's changes bring, kept for it to decide.
    private let deletionWatch = SyncZoneDeletionWatch()
    private static let log = Logger(subsystem: "wang.zigao.zigzag", category: "sync")

    init(container: CKContainer, session: SyncSession, owner: ICloudSync) {
        self.container = container
        self.session = session
        self.owner = owner
        serialization = session.state.engine
    }

    func start() {
        let saved = serialization.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        var configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase, stateSerialization: saved, delegate: self)
        configuration.automaticallySync = true
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        // Made only by the first sync: a zone gone after it was removed elsewhere, and isn't made again.
        if session?.state.merged != true { engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: ICloudSync.zoneID))]) }
    }

    func stop() {
        engine = nil
    }

    func fetchChanges(_ scope: SyncFetchScope) async throws {
        switch scope {
        case .pending: try await engine?.fetchChanges()
        // Without a push the engine knows of no changed zone and asks nothing, so the zone is named.
        case .zone:
            try await engine?.fetchChanges(CKSyncEngine.FetchChangesOptions(scope: .zoneIDs([ICloudSync.zoneID])))
            try await fetchZone()
        }
    }

    /// The zone's changes since Zigzag's own token, read without CKSyncEngine, which only fetches a zone a push marked.
    /// Each batch is saved with the token it brought; once merged, what came settles into the library.
    private func fetchZone() async throws {
        guard let session else { return }
        let started = session.now()
        let database = container.privateCloudDatabase
        var token = session.state.zoneToken.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        // Read from the start: what isn't there any more was removed.
        var all: Set<String>? = token == nil ? [] : nil
        var more = true
        while more {
            let changes: (modificationResultsByID: [CKRecord.ID: Result<CKDatabase.RecordZoneChange.Modification, Error>],
                          deletions: [CKDatabase.RecordZoneChange.Deletion], changeToken: CKServerChangeToken, moreComing: Bool)
            do {
                changes = try await database.recordZoneChanges(inZoneWith: ICloudSync.zoneID, since: token)
            } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                // Read from the start again: what's already here takes no change.
                token = nil
                all = []
                continue
            }
            guard self.session === session else { return }
            let records = changes.modificationResultsByID.values.compactMap { try? $0.get().record }
                .filter { $0.recordID.zoneID == ICloudSync.zoneID }.map(Self.remote)
            session.fetched(records, deleted: changes.deletions.map(\.recordID.recordName), startedAt: started)
            all = Self.fullRead(all, adding: changes.modificationResultsByID.filter { $0.key.zoneID == ICloudSync.zoneID }
                .map { id, result in result.map { _ in id.recordName } })
            token = changes.changeToken
            let archived = try? NSKeyedArchiver.archivedData(withRootObject: changes.changeToken, requiringSecureCoding: true)
            session.updateState { $0.zoneToken = archived }
            more = changes.moreComing
        }
        if let all { session.readAll(all, startedAt: started) }
        if session.state.merged { session.fetchFinished() }
    }

    /// The names a read from the start has seen so far, or nil once a record failed to read: one missing then isn't
    /// a removal.
    static func fullRead(_ all: Set<String>?, adding results: [Result<String, Error>]) -> Set<String>? {
        guard var all else { return nil }
        for result in results {
            guard case .success(let name) = result else { return nil }
            all.insert(name)
        }
        return all
    }
    /// Why the zone is gone, as the database's changes say, or nil when they say nothing.
    func zoneDeletion() async throws -> CKDatabase.DatabaseChange.Deletion.Reason? {
        guard let engine else { throw CKError(.operationCancelled) }
        return try await deletionWatch.ask { try await engine.fetchChanges() }
    }

    func sendChanges() async throws {
        guard let engine, hasPending(engine) else { return }
        try await engine.sendChanges()
    }

    private func hasPending(_ engine: CKSyncEngine) -> Bool {
        !engine.state.pendingRecordZoneChanges.isEmpty || !engine.state.pendingDatabaseChanges.isEmpty
    }

    func queue(saves: [String], deletes: [String]) {
        let changes = saves.map { CKSyncEngine.PendingRecordZoneChange.saveRecord(CKRecord.ID(recordName: $0, zoneID: ICloudSync.zoneID)) }
            + deletes.map { CKSyncEngine.PendingRecordZoneChange.deleteRecord(CKRecord.ID(recordName: $0, zoneID: ICloudSync.zoneID)) }
        engine?.state.add(pendingRecordZoneChanges: changes)
    }

    // MARK: Records

    static let payloadField = "payload", modifiedField = "modified", formatField = "format"

    func record(for id: CKRecord.ID) -> CKRecord? {
        guard let upload = session?.upload(id.recordName) else { return nil }
        var record: CKRecord?
        if let fields = upload.systemFields, let coder = try? NSKeyedUnarchiver(forReadingFrom: fields) {
            coder.requiresSecureCoding = true
            record = CKRecord(coder: coder)
            coder.finishDecoding()
        }
        if record?.recordType != upload.type || record?.recordID != id { record = CKRecord(recordType: upload.type, recordID: id) }
        guard let record else { return nil }
        record[Self.payloadField] = upload.payload as NSData
        record[Self.modifiedField] = upload.modified as NSDate
        record[Self.formatField] = 1 as NSNumber
        return record
    }

    static func remote(_ record: CKRecord) -> SyncRemote {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return SyncRemote(name: record.recordID.recordName, type: record.recordType,
                          payload: (record[payloadField] as? Data) ?? Data("{}".utf8),
                          modified: (record[modifiedField] as? Date) ?? record.modificationDate ?? .distantPast,
                          systemFields: coder.encodedData, serverModified: record.modificationDate)
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === engine, let session else { return }
        switch event {
        case .stateUpdate(let update):
            serialization = try? JSONEncoder().encode(update.stateSerialization)
            session.updateState { $0.engine = serialization }
        case .accountChange(let change):
            // The engine's first start reads as a sign-in: only another account, or none, stops it.
            switch change.changeType {
            case .signIn(let user):
                if !ICloudSync.mayUse(account: user.recordName, saved: session.state.account) { owner?.accountChanged() }
            case .signOut, .switchAccounts:
                owner?.accountChanged()
            @unknown default:
                owner?.accountChanged()
            }
        case .fetchedDatabaseChanges(let changes):
            fetchAnswered = true
            for deletion in changes.deletions where deletion.zoneID == ICloudSync.zoneID {
                if deletionWatch.noted(deletion.reason) { return }
                owner?.zoneDeleted(reset: ICloudSync.isReset(deletion.reason))
                return
            }
        case .didFetchRecordZoneChanges(let fetched):
            if fetched.zoneID == ICloudSync.zoneID { fetchAnswered = fetched.error == nil }
            if fetched.zoneID == ICloudSync.zoneID, let error = fetched.error, ICloudSync.isZoneGone(error), !deletionWatch.isAsking { owner?.zoneMissing(error) }
        case .fetchedRecordZoneChanges(let changes):
            let records = changes.modifications.map(\.record).filter { $0.recordID.zoneID == ICloudSync.zoneID }.map(Self.remote)
            session.fetched(records, deleted: changes.deletions.filter { $0.recordID.zoneID == ICloudSync.zoneID }.map(\.recordID.recordName),
                            startedAt: fetchStarted)
        case .sentRecordZoneChanges(let sent):
            session.saved(sent.savedRecords.map(Self.remote), sentAt: sendStarted)
            session.deleted(sent.deletedRecordIDs.map(\.recordName))
            var full = false
            var refused: [String: Int] = [:]
            defer {
                owner?.noteSend(saved: sent.savedRecords.map(\.recordID.recordName), refused: refused)
                if full { owner?.iCloudFull() }
            }
            var newer: [SyncRemote] = []
            for failure in sent.failedRecordSaves {
                let name = failure.record.recordID.recordName
                // A kind iCloud's schema doesn't have yet: only its records wait; the rest keeps syncing.
                if ICloudSync.isTypeMissing(failure.error) {
                    session.saveFailed(name, .typeMissing)
                    continue
                }
                switch failure.error.code {
                case .serverRecordChanged:
                    if let server = failure.error.serverRecord { newer.append(Self.remote(server)) } else { session.saveFailed(name, .conflictUnread) }
                case .zoneNotFound, .userDeletedZone:
                    if !session.state.merged { syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: ICloudSync.zoneID))]) }
                    // Deleted by the user, it's removed; not found, it may be a reset, and the database is asked.
                    if session.state.merged, failure.error.code == .userDeletedZone { owner?.zoneGone(userDeleted: true); return }
                    session.saveFailed(name, .zoneMissing)
                    if session.state.merged { return }
                case .unknownItem:
                    session.saveFailed(name, .gone)
                case .quotaExceeded:
                    // Stays unsent and goes up again after a wait.
                    full = true
                    refused[name] = failure.error.code.rawValue
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated, .operationCancelled, .requestRateLimited:
                    break
                default:
                    Self.log.error("a save failed: \(failure.error.localizedDescription, privacy: .public)")
                    refused[name] = failure.error.code.rawValue
                    owner?.engineEvent(.failed(failure.error.localizedDescription))
                }
            }
            session.savesConflicted(newer)
            for (id, error) in sent.failedRecordDeletes {
                switch error.code {
                case .unknownItem:
                    session.deleteFailed(id.recordName, .gone)
                case .zoneNotFound, .userDeletedZone:
                    if session.state.merged, error.code == .userDeletedZone { owner?.zoneGone(userDeleted: true); return }
                    session.deleteFailed(id.recordName, .zoneMissing)
                    if session.state.merged { return }
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated, .operationCancelled, .requestRateLimited:
                    // The engine tries these again itself.
                    break
                default:
                    // Asked again with the next sync, from the state.
                    Self.log.error("a removal failed: \(error.localizedDescription, privacy: .public)")
                    owner?.engineEvent(.failed(error.localizedDescription))
                }
            }
        case .willFetchChanges:
            fetchStarted = session.now()
            fetchAnswered = false
            owner?.engineFetches()
        case .willSendChanges:
            if sendStarted == nil { sendStarted = session.now() }
            if hasPending(syncEngine) { owner?.engineEvent(.syncing) }
        case .didFetchChanges:
            fetchStarted = nil
            guard session.state.merged else { break }
            // Only `fetchZone` knows it read everything.
            session.fetchFinished(zoneRead: false, answered: fetchAnswered)
            owner?.engineFetched(answered: fetchAnswered)
        case .didSendChanges:
            sendStarted = nil
            owner?.sent()
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        // A removal of something that has come back since isn't sent.
        let undone = syncEngine.state.pendingRecordZoneChanges.filter { change in
            if case .deleteRecord(let id) = change { session?.sendsRemoval(of: id.recordName) == false } else { false }
        }
        if !undone.isEmpty { syncEngine.state.remove(pendingRecordZoneChanges: undone) }
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }.sorted { a, b in
            func key(_ change: CKSyncEngine.PendingRecordZoneChange) -> (Int, Int, String) {
                switch change {
                case .saveRecord(let id): (0, SyncName.rank(id.recordName), id.recordName)
                // A profile's removal first, so another Mac knows it before its spaces move off it.
                case .deleteRecord(let id): (SyncName.rank(id.recordName) == 0 ? -1 : 1, SyncName.rank(id.recordName), id.recordName)
                @unknown default: (2, 0, "")
                }
            }
            return key(a) < key(b)
        }
        guard !pending.isEmpty else { return nil }
        // While this Mac's first sync goes up, the renewed claim goes alone before each part.
        if let claim = pending.first, case .saveRecord(let id) = claim, id.recordName == SyncName.claim, session?.claimFirst == true {
            return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: [claim]) { [weak self] id in await self?.record(for: id) }
        }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { [weak self] id in
            guard let record = await self?.record(for: id) else {
                // Nothing to send (removed here since, or too big for iCloud): dropped, so it isn't asked for again.
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
                return nil
            }
            return record
        }
    }
}
