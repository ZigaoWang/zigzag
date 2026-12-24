import AppKit
import Sparkle

/// Automatic updates via Sparkle. Checks every few hours and on wake; a ready update shows on the sidebar card and
/// installs on Restart or quit. `QuietUserDriver` replaces Sparkle's windows; manual checks show progress on the card
/// and a toast only for "checking" or nothing found.
final class Updater {
    static let shared = Updater()
    private var updater: SPUUpdater?
    private let delegate = UpdaterDelegate()
    private let driver = QuietUserDriver()

    /// Betas come from their own feed, which also carries every stable release, so turning betas off later never
    /// strands you: the next stable version newer than your beta comes through either feed.
    static let betaFeed = "https://zigzagbrowser.com/updates/beta.xml"
    private static let betaKey = "BetaUpdates"

    /// Get new versions before everyone else, to try them on your own tabs and data. Running a beta means you
    /// chose to, so it's on until you turn it off.
    static var getsBetas: Bool {
        get { UserDefaults.standard.object(forKey: betaKey) as? Bool ?? isBeta }
        set {
            UserDefaults.standard.set(newValue, forKey: betaKey)
            shared.feedChosen()
        }
    }

    /// Looks again at once, on the feed just chosen. Turned off, the check drops a beta waiting to install (`found`).
    private func feedChosen() {
        fetchesAfterCycle = true
        feedChanged = true
        whenSparkleIsFree({ self.fetchAgain() }, tries: .max)
    }

    /// A restored backup wrote these settings: the updater's own take effect as their switches in Settings do.
    static func settingsRestored(_ keys: Set<String>) {
        if keys.contains(betaKey) { shared.feedChosen() }
        if keys.contains(automaticKey) { shared.automaticChanged(installsAutomatically) }
    }

    /// Sparkle's own setting, kept in defaults; Info.plist turns it on.
    private static let automaticKey = "SUAutomaticallyUpdate"

    /// Updates download and install on their own (#492). Off, Zigzag still checks and offers what it finds on the card.
    static var installsAutomatically: Bool {
        get { UserDefaults.standard.object(forKey: automaticKey) as? Bool ?? (Bundle.main.object(forInfoDictionaryKey: automaticKey) as? Bool ?? true) }
        set {
            if let updater = shared.updater { updater.automaticallyDownloadsUpdates = newValue } else { UserDefaults.standard.set(newValue, forKey: automaticKey) }
            shared.automaticChanged(newValue)
        }
    }

    /// This copy of Zigzag is a beta (0.5.0-beta.1).
    static var isBeta: Bool { VersionName.isBeta(VersionName.running) }

    /// Only signed release builds with a feed key can update; debug builds stay put.
    private var isConfigured: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !key.isEmpty
    }

    /// The staged update; the card, menu and Settings follow it (`changed`).
    private(set) var readiness = UpdateReadiness() {
        didSet { if readiness != oldValue { Self.changed.send() } }
    }
    static let changed = Signal<Void>()

    /// A manual update's download or preparation, for the card.
    private(set) var activity: UpdateCardState? {
        didSet { if activity?.differsVisibly(from: oldValue) ?? (oldValue != nil) { Self.changed.send() } }
    }

    /// Found with automatic installs off, or downloaded but only installable with an administrator's password.
    private(set) var offer = UpdateOffer() {
        didSet { if offer.available != oldValue.available { Self.changed.send() } }
    }

    /// What the update card shows, if anything: an update coming in that you asked for, one that's ready, or one on
    /// offer.
    var cardState: UpdateCardState? {
        if let activity { return activity }
        if readiness.showsCard, let staged = readiness.staged { return .ready(version: staged.version) }
        if readiness.isDismissed { return nil }
        return offer.available.map { .available(version: $0.version) }
    }

    /// With the sidebar hidden, the card floats for a manual update, and once when an update is ready, until closed,
    /// restarted or the sidebar shows.
    private(set) var cardFloats = false {
        didSet { if cardFloats != oldValue { Self.changed.send() } }
    }
    /// So a ready build floats only once.
    private var floatedBuild: String?

    func stopFloating() { cardFloats = false }

    /// Zigzag › Check for Updates…, or Restart to Update while one is ready.
    var menuTitle: String {
        readiness.canRestart ? String(localized: "Restart to Update", comment: "Zigzag menu item in place of Check for Updates… while an update is ready: restarts Zigzag into it.")
            : String(localized: "Check for Updates…", comment: "Zigzag menu item.")
    }

    /// `waiting` while Sparkle is busy, `running` once installing.
    private enum Restart { case none, waiting, running }
    private var restart = Restart.none
    /// A manual check answers in toasts.
    private(set) var manualCheck = false
    /// The window showing "Checking…", cleared if the check ends silently.
    private weak var workingToast: BrowserWindowController?
    /// Another background check once Sparkle's done: the staged update was dropped, or the feed changed meanwhile.
    private var fetchesAfterCycle = false
    /// That check follows a change of Beta updates: a version dropped before it may be wanted again.
    private var feedChanged = false
    private var skipRecord = SkipRecord()
    /// The update this check found, staged once ready.
    private var found: UpdateReadiness.Staged?
    private var clock: Timer?
    private var wakeObserver: NSObjectProtocol?
    #if DEBUG
    /// Set by `updateready`: Restart only logs.
    private var stagedForDebug = false
    /// Set by `updateoffer`: Update only logs.
    private var offeredForDebug = false
    #endif

    func start() {
        // The first run of a beta keeps you on betas from then on, even after a stable version replaces it.
        if Self.isBeta, UserDefaults.standard.object(forKey: Self.betaKey) == nil { UserDefaults.standard.set(true, forKey: Self.betaKey) }
        guard isConfigured else { return }
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: delegate)
        guard (try? updater.start()) != nil else { return }
        self.updater = updater
        // Sparkle stops its own checks once an update is staged; this timer keeps comparing it with the feed.
        let clock = Timer(timeInterval: 30 * 60, repeats: true) { _ in MainActor.assumeIsolated { Updater.shared.checkQuietly(onWake: false) } }
        clock.tolerance = 5 * 60
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
        // Check after waking, once the network is back.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { MainActor.assumeIsolated { Updater.shared.checkQuietly(onWake: true) } }
        }
    }

    /// A silent check: Sparkle stages what it finds, or with an update staged, Zigzag compares it with the feed
    /// (`found(_:state:reply:)`).
    func checkQuietly(onWake: Bool) {
        guard let updater, !updater.sessionInProgress, restart == .none, !isGoingBack,
              UpdateSchedule.shouldCheck(lastCheck: updater.lastUpdateCheckDate, now: Date(), onWake: onWake) else { return }
        updater.checkForUpdatesInBackground()
    }

    /// Menu and Settings: restarts into a ready update, else checks and answers in a toast.
    func checkForUpdates() {
        if readiness.canRestart { restartToUpdate(); return }
        guard let updater else {
            // A development build: say so where you're looking, not in a system alert.
            say(String(localized: "This build doesn’t update itself. Release builds of Zigzag update automatically.",
                       comment: "Toast after Check for Updates in a development build."), symbol: "arrow.down.circle")
            return
        }
        // Already downloading: float the card.
        if activity != nil { cardFloats = true; return }
        let checking = String(localized: "Checking for updates…", comment: "Toast while Zigzag › Check for Updates… looks for a new version.")
        // Already checking.
        if manualCheck { sayWorking(checking); return }
        manualCheck = true
        sayWorking(checking)
        whenSparkleIsFree { [weak self] in
            guard let self, self.manualCheck else { return }
            // A background check may have staged one meanwhile.
            if self.readiness.canRestart { self.showReady(); self.manualCheck = false; return }
            // Sparkle busy or refusing checks would never answer, so fail now.
            guard updater.canCheckForUpdates else { self.failed(); self.manualCheck = false; return }
            updater.checkForUpdates()
        }
    }

    /// Installs the staged update and relaunches with windows and tabs restored (`UpdateRelaunch`).
    func restartToUpdate() {
        cardFloats = false
        #if DEBUG
        if stagedForDebug {
            say(String(localized: "Zigzag would restart into \(VersionName.display(readiness.staged?.version ?? "")) now.",
                       comment: "Debug builds only: toast after Restart on a pretend update. The placeholder is its version."), symbol: "arrow.clockwise")
            return
        }
        #endif
        guard let updater, readiness.canRestart, restart == .none else { return }
        restart = .waiting
        whenSparkleIsFree { [weak self] in
            guard let self, self.restart == .waiting else { return }
            // Otherwise the restart would wait forever and block later checks.
            guard updater.canCheckForUpdates else { self.failed(); self.restart = .none; return }
            self.restart = .running
            // Resumes the staged update as a manual check, installed at once (`found`).
            updater.checkForUpdates()
        }
    }

    /// Update on the card: downloads what's on offer, then restarts into it.
    func getUpdate() {
        #if DEBUG
        if offeredForDebug, let offered = offer.available {
            say(String(localized: "Zigzag would download \(VersionName.display(offered.version)) and restart now.",
                       comment: "Debug builds only: toast after Update on a pretend update. The placeholder is its version."), symbol: "arrow.down.circle")
            return
        }
        #endif
        guard let updater, offer.available != nil, restart == .none else { return }
        restart = .waiting
        whenSparkleIsFree { [weak self] in
            guard let self, self.restart == .waiting else { return }
            guard updater.canCheckForUpdates else { self.failed(); self.restart = .none; return }
            self.restart = .running
            // Found again as a manual check, then downloaded and installed at once (`found`).
            updater.checkForUpdates()
        }
    }

    /// Skip This Version: the card goes; a newer version is still offered, and Check for Updates… still finds this one.
    func skipOffered() {
        cardFloats = false
        offer.skip()
        // Sparkle keeps the skip once a background check finds the build again.
        whenSparkleIsFree { [weak self] in
            guard let self, self.offer.skipping != nil, self.restart == .none else { return }
            self.updater?.checkForUpdatesInBackground()
        }
    }

    /// On again: what was offered downloads in the background as before. Off: nothing staged is touched.
    private func automaticChanged(_ on: Bool) {
        guard on else { Self.changed.send(); return }
        offer.clear()
        if let updater, !updater.sessionInProgress { updater.checkForUpdatesInBackground() }
        Self.changed.send()
    }

    /// An update is being checked, downloaded or is ready: Sparkle would install it over an app put back now.
    var blocksGoingBack: Bool {
        readiness.canRestart || activity != nil || (updater?.sessionInProgress ?? false)
    }

    /// While the previous app goes back in, no update check starts (`mayPerform`).
    private(set) var isGoingBack = false

    func beginGoingBack() -> Bool {
        guard !blocksGoingBack, !isGoingBack else { return false }
        isGoingBack = true
        return true
    }

    func endGoingBack() { isGoingBack = false }

    /// Hides the card for this version until relaunch; it still installs on quit.
    func dismissCard() {
        cardFloats = false
        readiness.dismiss()
    }

    /// Runs `action` once Sparkle has no check of its own running.
    private func whenSparkleIsFree(_ action: @escaping () -> Void, tries: Int = 120) {
        guard let updater else { return }
        guard updater.sessionInProgress, tries > 0 else { action(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { self?.whenSparkleIsFree(action, tries: tries - 1) }
        }
    }

    // MARK: What Sparkle says

    /// An already staged or downloaded update found by a background check is compared with the feed and dropped if
    /// outdated, or if it's a beta and betas are off: Sparkle doesn't read the feed again while it holds one.
    fileprivate func found(_ item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let update = UpdateReadiness.Staged(version: item.displayVersionString, build: item.versionString)
        found = update
        if item.isInformationOnlyUpdate { reply(.dismiss); return }
        guard state.stage != .notDownloaded, !state.userInitiated, restart != .running else {
            take(update, state: state, reply: reply)
            return
        }
        if UpdateReadiness.isUnwanted(update, getsBetas: Self.getsBetas) { dropBeta(update, reply: reply); return }
        newestOnFeed { [weak self] newest in
            guard let self else { return }
            if let newest, UpdateReadiness.isNewer(newest.build, than: update.build) {
                // Outdated: Sparkle drops it, then downloads the newer one.
                self.readiness.clear()
                self.fetchesAfterCycle = true
                self.skipRecord.dropping(update.build)
                reply(.skip)
            } else {
                self.take(update, state: state, reply: reply)
            }
        }
    }

    /// Betas were turned off: this one goes, and the stable feed is read next.
    private func dropBeta(_ beta: UpdateReadiness.Staged, reply: (SPUUserUpdateChoice) -> Void) {
        readiness.clear()
        offer.clear()
        fetchesAfterCycle = true
        feedChanged = true
        skipRecord.dropping(beta.build)
        reply(.skip)
    }

    /// A staged update installs now for Restart and otherwise waits. Anything else downloads, in the background unless
    /// manual, or is offered on the card.
    private func take(_ update: UpdateReadiness.Staged, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard state.stage == .installing else {
            switch offer.found(update, automatic: Self.installsAutomatically, getting: restart == .running, background: !state.userInitiated,
                               downloaded: state.stage == .downloaded) {
            case .install:
                // Manual, or Restart or Update fetching it: the card replaces the toast.
                if manualCheck || restart == .running {
                    downloadBegins(update.version)
                }
                reply(.install)
            case .skip:
                reply(.skip)
            case .offer:
                reply(.dismiss)
                showOffer(update.build)
            }
            return
        }
        if restart == .running { reply(.install); return }
        stage(update)
        reply(.dismiss)
    }

    /// Ready to install: staged until Restart or quit.
    fileprivate func readyToInstall(_ reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if let found { stage(found) }
        reply(restart == .running ? .install : .dismiss)
    }

    /// Same, from Sparkle's automatic download. A pending Restart installs it now.
    fileprivate func willInstallOnQuit(_ item: SUAppcastItem, now install: @escaping () -> Void) -> Bool {
        stage(.init(version: item.displayVersionString, build: item.versionString))
        guard restart != .none else { return false }
        restart = .running
        install()
        return true
    }

    /// No newer version, so nothing is staged. Sparkle tells both the driver (`manual`) and the delegate; toast once.
    fileprivate func noUpdate(manual: Bool) {
        readiness.clear()
        offer.clear()
        activity = nil
        if manual {
            say(String(localized: "Zigzag is up to date.", comment: "Toast after Check for Updates… finds no newer version."), symbol: "checkmark.circle")
        }
    }

    fileprivate func failed(insecureFeed: Bool = false) {
        activity = nil
        guard manualCheck || restart != .none else { return }
        say(Self.failure(of: found, insecureFeed: insecureFeed), symbol: "exclamationmark.triangle")
    }

    /// What the toast says: the check failed, or the download or install of the update it found.
    static func failure(of update: UpdateReadiness.Staged?, insecureFeed: Bool) -> String {
        if insecureFeed {
            return String(localized: "Couldn’t check for updates. Zigzag’s update feed must use https.",
                          comment: "Toast when Check for Updates… finds that the update feed’s address isn’t https.")
        }
        if update != nil {
            return String(localized: "Couldn’t update Zigzag. Try again later.", comment: "Toast when an update was found but its download or install failed.")
        }
        return String(localized: "Couldn’t check for updates. Try again later.", comment: "Toast when Check for Updates… or Restart to Update can't reach the update feed.")
    }

    /// `manual`: a check you asked for. One still waiting behind a background check goes on to answer.
    func cycleFinished(manual: Bool) {
        // A running restart that got here failed; a waiting one continues.
        if restart == .running { restart = .none }
        if manual {
            hideWorkingToast()
            manualCheck = false
        }
        // Download ended without an update.
        activity = nil
        found = nil
        whenSparkleIsFree { [weak self] in self?.fetchAgain() }
    }

    /// The check `fetchesAfterCycle` asks for.
    private func fetchAgain() {
        guard fetchesAfterCycle else { return }
        fetchesAfterCycle = false
        if feedChanged { skipRecord.putBack() }
        feedChanged = false
        updater?.checkForUpdatesInBackground()
    }

    private func stage(_ update: UpdateReadiness.Staged) {
        // The app that's about to be replaced is kept, so Settings can go back to it (#720).
        PreviousApp.keepSoon()
        let asked = manualCheck || activity != nil
        activity = nil
        offer.clear()
        readiness.stage(version: update.version, build: update.build)
        if asked { showReady() } else if floatedBuild != update.build {
            // Background update ready: float once with the sidebar hidden.
            floatedBuild = update.build
            cardFloats = true
        }
    }

    /// An update on offer floats once per build with the sidebar hidden, and always for a check you asked for.
    private func showOffer(_ build: String) {
        if manualCheck { hideWorkingToast() } else if floatedBuild == build { return }
        floatedBuild = build
        cardFloats = true
    }

    /// Manual check: show the card, not a toast.
    private func showReady() {
        hideWorkingToast()
        readiness.undismiss()
        floatedBuild = readiness.staged?.build
        cardFloats = true
    }

    // MARK: The download, for the card

    /// Manual download started: the card replaces the toast.
    private func downloadBegins(_ version: String) {
        hideWorkingToast()
        activity = .downloading(version: version, received: 0, total: 0)
        cardFloats = true
    }

    fileprivate func downloadExpects(_ length: UInt64) {
        guard case .downloading(let version, _, _) = activity else { return }
        activity = .downloading(version: version, received: 0, total: length)
    }

    fileprivate func downloadReceived(_ length: UInt64) {
        guard case .downloading(let version, let received, let total) = activity else { return }
        activity = .downloading(version: version, received: received + length, total: total)
    }

    /// Sparkle unpacks and checks the signature.
    fileprivate func extracting() {
        guard let activity else { return }
        self.activity = .preparing(version: activity.version)
    }

    /// One shared cookieless session; per-check sessions would leak.
    private static let feedSession = URLSession.cookieless

    /// Newest version on the feed, or nil if unreadable. Zigzag's own service, so https only.
    private func newestOnFeed(_ done: @escaping (UpdateFeed.Item?) -> Void) {
        guard let url = updater?.feedURL else { done(nil); return }
        guard ServiceTransport.mayFetch(url) else {
            failed(insecureFeed: true)
            done(nil)
            return
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        Task {
            let answer = try? await Self.feedSession.data(for: request)
            let ok = (answer?.1 as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            done(ok ? answer.flatMap { UpdateFeed.newest(in: $0.0) } : nil)
        }
    }

    // MARK: Toasts

    private var toastWindow: BrowserWindowController? { WindowManager.shared.keyController ?? WindowManager.shared.controllers.first }

    private func say(_ text: String, symbol: String) {
        guard let window = workingToast ?? toastWindow else { return }
        workingToast = nil
        workingTimeout?.cancel()
        Toast.show(text, symbol: symbol, duration: 3, in: window)
    }

    private func hideWorkingToast() {
        workingTimeout?.cancel()
        if let window = workingToast { Toast.hide(in: window) }
        workingToast = nil
    }

    /// "Checking…" times out after this; the check is no longer treated as manual (results still go to the card).
    static let workingLimit: TimeInterval = 90
    private var workingTimeout: DispatchWorkItem?

    private func sayWorking(_ text: String) {
        workingTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let window = self.workingToast { Toast.hide(in: window) }
                self.workingToast = nil
                self.manualCheck = false
            }
        }
        workingTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.workingLimit, execute: timeout)
        guard let window = toastWindow else { return }
        workingToast = window
        Toast.working(text, in: window)
    }

    #if DEBUG
    /// `updateready <version>`: a pretend staged update; `off` removes it.
    func debugStage(_ version: String?) {
        simulation += 1
        stagedForDebug = version != nil
        var shown = UpdateReadiness()
        if let version { shown.stage(version: version, build: version) }
        activity = nil
        readiness = shown
        if version == nil { cardFloats = false; floatedBuild = nil }
    }

    /// `updateoffer <version>`: a pretend update on offer, as with automatic installs off; `off` removes it.
    func debugOffer(_ version: String?) {
        offeredForDebug = version != nil
        activity = nil
        offer.clear()
        if let version {
            _ = offer.found(.init(version: version, build: version), automatic: false, getting: false, background: true)
            floatedBuild = version
            cardFloats = true
        } else {
            cardFloats = false
        }
    }

    /// Bumped by `updateready` and each `updatesim` run, to cancel the last run.
    private var simulation = 0

    /// `updatesim <version> [share|preparing]`: a pretend manual update through Sparkle's steps, held at that download
    /// share (0.3) or at preparing.
    func debugSimulate(_ version: String, holdAt hold: String?) {
        debugStage(nil)
        let run = simulation
        manualCheck = true
        sayWorking(String(localized: "Checking for updates…", comment: "Toast while Zigzag › Check for Updates… looks for a new version."))
        let size: UInt64 = 40_000_000, chunk: UInt64 = 400_000
        let holdShare = hold.flatMap(Double.init)
        func after(_ seconds: TimeInterval, _ step: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                MainActor.assumeIsolated { if self?.simulation == run { step() } }
            }
        }
        func receive() {
            if let holdShare, let share = activity?.share, share >= holdShare { return }
            guard (activity?.share ?? 0) < 1 else {
                extracting()
                if hold == "preparing" { return }
                after(2) {
                    self.stagedForDebug = true
                    self.stage(.init(version: version, build: version))
                    self.cycleFinished(manual: true)
                }
                return
            }
            downloadReceived(chunk)
            after(0.05) { receive() }
        }
        after(1.2) {
            self.downloadBegins(version)
            after(0.6) {
                self.downloadExpects(size)
                after(0.2) { receive() }
            }
        }
    }
    #endif
}

/// Feed URL, no release notes, and staging.
private final class UpdaterDelegate: NSObject, SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? {
        Updater.getsBetas ? Updater.betaFeed : nil
    }

    /// Zigzag shows what's new itself after updating.
    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool { false }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        Updater.shared.willInstallOnQuit(item, now: immediateInstallHandler)
    }

    /// No check while the previous app is going back in: an update found then would install over it.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        if Updater.shared.isGoingBack { throw NSError(domain: "Zigzag.GoingBack", code: 1) }
    }

    /// Last chance to keep the outgoing app, if staging didn't already.
    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        PreviousApp.keepNow()
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        Updater.shared.noUpdate(manual: false)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        Updater.shared.cycleFinished(manual: updateCheck == .updates)
    }

    /// Restarting to finish an update isn't a quit to ask about, and everything open comes back after it: the
    /// windows, tabs and Zigzag Mini windows are written down before Sparkle quits Zigzag.
    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        MainActor.assumeIsolated { UpdateRelaunch.prepare() }
    }
}

/// Sparkle's UI replaced: nothing pops up. Finds go to `Updater` for the card; manual checks answer in toasts.
private final class QuietUserDriver: NSObject, SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // Info.plist enables automatic checks; answer the same if Sparkle ever asks.
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        Updater.shared.found(appcastItem, state: state, reply: reply)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        Updater.shared.noUpdate(manual: true)
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        Updater.shared.failed()
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {}

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        Updater.shared.downloadExpects(expectedContentLength)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        Updater.shared.downloadReceived(length)
    }

    func showDownloadDidStartExtractingUpdate() {
        Updater.shared.extracting()
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        Updater.shared.readyToInstall(reply)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showUpdateInFocus() {}
    func dismissUpdateInstallation() {}
}

/// Copies of your data from before each update: spaces, pins, favorites, bookmarks, open tabs and history. The last
/// three are kept. Logins, cookies and passwords live with macOS and WebKit, outside any update's reach, so they're
/// not part of it.
nonisolated enum UpdateBackup {
    private static let files = ["Library.json", "Profiles.json", "Session.json", "Downloads.json", "History.sqlite", "History.sqlite-wal", "History.sqlite-shm"]
    /// Left as it is when a backup from before there were profiles is put back: without it every space would land
    /// on the first profile, away from the sign-ins and extensions it had.
    private static let keptWhenNotInBackup: Set<String> = ["Profiles.json"]
    /// Copied with `files`, but a restore adds what's missing from it to today's instead of replacing them.
    private static let bookmarksFile = "Bookmarks.json"
    private static let historyFiles = ["History.sqlite", "History.sqlite-wal", "History.sqlite-shm"]
    private static let kept = 3

    /// The histories of the profiles made since the first, as paths under `root` (the data folder, or a backup of
    /// it): each is kept in its profile's folder.
    private static func profileFiles(in root: URL) -> [String] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Profiles", isDirectory: true).path)) ?? []
        return ids.filter { UUID(uuidString: $0) != nil }.sorted().flatMap { id in historyFiles.map { "Profiles/\(id)/\($0)" } }
    }

    /// A removed profile goes from every backup too: its history, its bookmarks, and its name in the backup's own
    /// lists, with the favorites that were its. Putting a backup back then never brings back an emptied profile, or
    /// what the removal said was gone for good; the spaces it had come back on the first profile, as they are now.
    ///
    /// Returns false when any backup or file could not be changed and verified by reading it back. The caller then
    /// keeps the removal in `ProfileDirectory.deleting`, so the next launch tries again.
    @discardableResult
    static func forget(profile: UUID, in root: URL = Paths.support) -> Bool {
        let id = profile.uuidString
        var forgotAll = true
        for backup in all(in: root) where !forget(profile: id, in: backup) { forgotAll = false }
        return forgotAll
    }

    private static func forget(profile id: String, in backup: URL) -> Bool {
        let fm = FileManager.default
        var ok = true
        let folder = backup.appendingPathComponent("Profiles/\(id)", isDirectory: true)
        do {
            if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
        } catch { ok = false }
        if fm.fileExists(atPath: folder.path) { ok = false }

        var favorites: Set<String> = []
        let profilesFile = backup.appendingPathComponent("Profiles.json")
        do {
            try edit(profilesFile) { json in
                let owned = (json["favorites"] as? [String: String]) ?? [:]
                favorites = Set(owned.filter { $0.value == id }.keys)
                if json["favorites"] != nil { json["favorites"] = owned.filter { $0.value != id } }
                if let spaces = json["spaces"] as? [String: String] { json["spaces"] = spaces.filter { $0.value != id } }
                for list in ["others", "deleting"] {
                    if let profiles = json[list] as? [[String: Any]] { json[list] = profiles.filter { $0["id"] as? String != id } }
                }
            }
            if fm.fileExists(atPath: profilesFile.path) {
                let json = try read(profilesFile)
                let owned = (json["favorites"] as? [String: String]) ?? [:]
                if owned.values.contains(id) { ok = false }
                if let spaces = json["spaces"] as? [String: String], spaces.values.contains(id) { ok = false }
                for list in ["others", "deleting"] {
                    if let profiles = json[list] as? [[String: Any]], profiles.contains(where: { $0["id"] as? String == id }) { ok = false }
                }
            }
        } catch { ok = false }

        let bookmarks = backup.appendingPathComponent(bookmarksFile)
        do {
            // A damaged copy can't be put back, and may still hold the profile's: it goes whole.
            if let data = try? Data(contentsOf: bookmarks), !((try? JSONSerialization.jsonObject(with: data)) is [String: Any]) {
                try fm.removeItem(at: bookmarks)
            }
            try edit(bookmarks) { json in
                if let profiles = json["profiles"] as? [[String: Any]] { json["profiles"] = profiles.filter { $0["profile"] as? String != id } }
            }
            if fm.fileExists(atPath: bookmarks.path), let profiles = try read(bookmarks)["profiles"] as? [[String: Any]],
               profiles.contains(where: { $0["profile"] as? String == id }) { ok = false }
        } catch { ok = false }

        guard !favorites.isEmpty else { return ok }
        let libraryFile = backup.appendingPathComponent("Library.json")
        do {
            try edit(libraryFile) { json in
                if let kept = json["favorites"] as? [[String: Any]] { json["favorites"] = kept.filter { !favorites.contains($0["id"] as? String ?? "") } }
                if let splits = json["favoriteSplits"] as? [[String: Any]] {
                    json["favoriteSplits"] = splits.filter { !favorites.contains($0["left"] as? String ?? "") && !favorites.contains($0["right"] as? String ?? "") }
                }
            }
            if fm.fileExists(atPath: libraryFile.path) {
                let json = try read(libraryFile)
                if let kept = json["favorites"] as? [[String: Any]], kept.contains(where: { favorites.contains($0["id"] as? String ?? "") }) { ok = false }
                if let splits = json["favoriteSplits"] as? [[String: Any]],
                   splits.contains(where: { favorites.contains($0["left"] as? String ?? "") || favorites.contains($0["right"] as? String ?? "") }) { ok = false }
            }
        } catch { ok = false }
        return ok
    }

    private static func read(_ file: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: file)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        return json
    }

    private static func edit(_ file: URL, _ change: (inout [String: Any]) -> Void) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return }
        var json = try read(file)
        change(&json)
        let data = try JSONSerialization.data(withJSONObject: json)
        try data.write(to: file, options: .atomic)
    }
    private static let restoreMarker = "Restore"
    private static let lastBuildKey = "LastRunBuild"
    private static let lastVersionKey = "LastRunVersion"
    private static let updatedFromKey = "UpdatedFromBuild"
    /// Ends the name of a backup made just before a restore, so a restore that wasn't wanted can be undone.
    private static let beforeRestore = "before restore"

    private static func folder(in root: URL) -> URL { root.appendingPathComponent("Backups", isDirectory: true) }

    /// The backups, newest first.
    static func all(in root: URL = Paths.support) -> [URL] {
        let found = (try? FileManager.default.contentsOfDirectory(at: folder(in: root), includingPropertiesForKeys: nil)) ?? []
        return found.filter(\.hasDirectoryPath).sorted {
            (date(of: $0.lastPathComponent) ?? .distantPast) > (date(of: $1.lastPathComponent) ?? .distantPast)
        }
    }

    /// The backups made at updates, newest first: the ones a restore puts back.
    static func updates(in root: URL = Paths.support) -> [URL] {
        all(in: root).filter { !$0.lastPathComponent.hasSuffix(beforeRestore) }
    }

    /// The newest backup that has spaces; an empty one is never offered.
    static func restorable(in root: URL = Paths.support) -> URL? {
        updates(in: root).first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Library.json").path) }
    }

    static var latest: URL? { restorable() }

    /// When the newest backup was made, from its name.
    static var latestDate: Date? {
        latest.flatMap { date(of: $0.lastPathComponent) }
    }

    /// When a backup was made, from its name: in UTC, so a change of time zone or clocks can't reorder them.
    /// Older backups were named in local time, without the Z.
    static func date(of name: String) -> Date? {
        stamp.date(from: String(name.prefix(20))) ?? localStamp.date(from: String(name.prefix(19)))
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss'Z'"
        return formatter
    }()

    private static let localStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return formatter
    }()

    /// At launch, before anything reads your data: the first run of a new build backs up what the last one left,
    /// named for the version it came from. Sparkle installs most updates quietly on quit, so this is the one moment
    /// every update passes through.
    @discardableResult
    static func backUpIfUpdated(build: String, version: String, defaults: UserDefaults = .standard, root: URL = Paths.support) -> URL? {
        let lastBuild = defaults.string(forKey: lastBuildKey)
        guard lastBuild != build else { return nil }
        // Only back up data a previous run left; a first run has nothing, and an empty backup would be offered. Runs
        // from before builds were recorded are still backed up.
        var made: URL?
        if FileManager.default.fileExists(atPath: root.appendingPathComponent("Library.json").path) {
            made = make(from: defaults.string(forKey: lastVersionKey), in: root)
        }
        // The build this one replaced, so going back is offered only to the app kept from it.
        if let lastBuild { defaults.set(lastBuild, forKey: updatedFromKey) } else { defaults.removeObject(forKey: updatedFromKey) }
        defaults.set(build, forKey: lastBuildKey)
        defaults.set(version, forKey: lastVersionKey)
        return made
    }

    /// The build that ran before this one, when this one came after another.
    static func updatedFromBuild(defaults: UserDefaults = .standard) -> String? { defaults.string(forKey: updatedFromKey) }

    /// Named for when it was made and the version it was made from, when that's known. Whole or not at all: a
    /// file that can't be copied leaves no backup, but for the bookmarks, which a restore only adds from. The last
    /// three of each kind are kept.
    @discardableResult
    static func make(from version: String?, beforeRestoring: Bool = false, in root: URL = Paths.support) -> URL? {
        let name = [stamp.string(from: Date()), version, beforeRestoring ? beforeRestore : nil].compactMap { $0 }.joined(separator: " ")
        let target = folder(in: root).appendingPathComponent(name, isDirectory: true)
        let manager = FileManager.default
        guard (try? manager.createDirectory(at: target, withIntermediateDirectories: true)) != nil else { return nil }
        for name in files + profileFiles(in: root) {
            let source = root.appendingPathComponent(name)
            guard manager.fileExists(atPath: source.path) else { continue }
            let copy = target.appendingPathComponent(name)
            try? manager.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? manager.copyItem(at: source, to: copy)) != nil else {
                try? manager.removeItem(at: target)
                return nil
            }
        }
        let bookmarks = target.appendingPathComponent(bookmarksFile)
        if (try? manager.copyItem(at: root.appendingPathComponent(bookmarksFile), to: bookmarks)) == nil { try? manager.removeItem(at: bookmarks) }
        // A backup a restore is waiting to put back is never the one that goes.
        let asked = try? String(contentsOf: folder(in: root).appendingPathComponent(restoreMarker), encoding: .utf8)
        let sameKind = all(in: root).filter { $0.lastPathComponent.hasSuffix(beforeRestore) == beforeRestoring && $0.lastPathComponent != asked }
        for old in sameKind.dropFirst(kept) { try? manager.removeItem(at: old) }
        return target
    }

    /// Puts the newest backup back the next time Zigzag starts, before anything reads your data, then restarts
    /// Zigzag so that's now. False, without restarting, when the restore couldn't be asked for.
    @MainActor @discardableResult
    static func restoreLatestAndRelaunch(in root: URL = Paths.support, restart: @MainActor (URL) -> Void = openAgain) -> Bool {
        guard let latest = restorable(in: root), askToRestore(latest.lastPathComponent, in: root) else { return false }
        relaunch(restoring: true, restart: restart)
        return true
    }

    /// The backup the next launch puts back, before anything reads your data.
    @discardableResult
    static func askToRestore(_ name: String, in root: URL = Paths.support) -> Bool {
        (try? name.write(to: folder(in: root).appendingPathComponent(restoreMarker), atomically: true, encoding: .utf8)) != nil
    }

    /// A restore asked for, called off.
    static func forgetRestore(in root: URL = Paths.support) {
        try? FileManager.default.removeItem(at: folder(in: root).appendingPathComponent(restoreMarker))
    }

    /// Bytes the data a backup copies takes now: what the backup before a restore needs.
    static func dataSize(in root: URL = Paths.support) -> Int64 {
        (files + [bookmarksFile] + profileFiles(in: root)).reduce(0) { $0 + PreviousApp.size(of: root.appendingPathComponent($1)) }
    }

    /// The newest backup with spaces made as `version` was updated from: the data that version last had.
    static func restorable(from version: String, in root: URL = Paths.support) -> URL? {
        updates(in: root).first { backup in
            let name = backup.lastPathComponent
            guard let space = name.firstIndex(of: " "), String(name[name.index(after: space)...]) == version else { return false }
            return FileManager.default.fileExists(atPath: backup.appendingPathComponent("Library.json").path)
        }
    }

    /// Quits and opens Zigzag again at `app`, as when a restore, a new language or a move to Applications needs it,
    /// with what's open now back after it (`UpdateRelaunch`).
    @MainActor static func relaunch(at app: URL = Bundle.main.bundleURL, restoring: Bool = false,
                                    restart: @MainActor (URL) -> Void = openAgain) {
        UpdateRelaunch.prepare(restoring: restoring)
        restart(app)
    }

    /// The new copy waits for this one to finish saving before it starts reading.
    @MainActor static func openAgain(_ app: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The path and process go in as arguments, never into the script itself.
        task.arguments = ["-c", "while kill -0 \"$2\" 2>/dev/null; do sleep 0.2; done; open \"$1\"",
                          "sh", app.path, String(ProcessInfo.processInfo.processIdentifier)]
        try? task.run()
        NSApp.terminate(nil)
    }

    /// A backup folder name as `make` writes it ("2026-10-02T09-00-00Z 0.4.0"): one dated path component.
    static func isBackupName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0") && !name.hasPrefix(".")
            && date(of: name) != nil
    }

    /// At launch: if a restore was asked for, the backup's files replace the ones in use. What's there now is
    /// backed up first, and nothing live goes until its replacement is in place.
    /// What a restore asked for came to: nothing asked, put back, not put back with your data left as it was, or
    /// only some files put back.
    enum RestoreOutcome: Equatable { case notAsked, restored, notRestored, partlyRestored }

    /// `current` is a backup of the data now in place made this launch (`backUpIfUpdated`): if the usual backup
    /// before restoring can't be made, that one stands in for it.
    @discardableResult
    static func restoreIfAsked(root: URL = Paths.support, current: URL? = nil) -> RestoreOutcome {
        let manager = FileManager.default
        let marker = folder(in: root).appendingPathComponent(restoreMarker)
        guard let name = try? String(contentsOf: marker, encoding: .utf8) else { return .notAsked }
        try? manager.removeItem(at: marker)
        // Only a backup name directly in Backups, never a path out of it.
        guard isBackupName(name) else { return .notRestored }
        let source = folder(in: root).appendingPathComponent(name, isDirectory: true)
        guard manager.fileExists(atPath: source.path) else { return .notRestored }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        guard make(from: version, beforeRestoring: true, in: root) != nil || current.map({ manager.fileExists(atPath: $0.path) }) == true else { return .notRestored }
        // Each file is copied in beside the one it replaces, then swapped in whole.
        var staged: [(temp: URL, target: URL)] = []
        for file in files + profileFiles(in: source) where manager.fileExists(atPath: source.appendingPathComponent(file).path) {
            let place = root.appendingPathComponent(file)
            let temp = place.deletingLastPathComponent().appendingPathComponent(".\(place.lastPathComponent).restoring")
            try? manager.createDirectory(at: temp.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? manager.removeItem(at: temp)
            guard (try? manager.copyItem(at: source.appendingPathComponent(file), to: temp)) != nil else {
                for item in staged { try? manager.removeItem(at: item.temp) }
                return .notRestored
            }
            staged.append((temp, place))
        }
        var replacedAll = true
        for item in staged {
            let replaced = manager.fileExists(atPath: item.target.path)
                ? (try? manager.replaceItemAt(item.target, withItemAt: item.temp)) != nil
                : (try? manager.moveItem(at: item.temp, to: item.target)) != nil
            if !replaced { replacedAll = false; try? manager.removeItem(at: item.temp) }
        }
        // A file the backup doesn't have (the history's journal, say) wouldn't match what came back, so it goes,
        // once everything else is in place.
        guard replacedAll else { return .partlyRestored }
        for file in files where !keptWhenNotInBackup.contains(file) && !manager.fileExists(atPath: source.appendingPathComponent(file).path) {
            try? manager.removeItem(at: root.appendingPathComponent(file))
        }
        let outcome: RestoreOutcome = addBackBookmarks(from: source, in: root) ? .restored : .partlyRestored
        // The other profiles' histories too, when the backup knows of profiles; one from before them leaves the
        // profiles as they are, history and all.
        guard manager.fileExists(atPath: source.appendingPathComponent("Profiles.json").path) else { return outcome }
        for file in profileFiles(in: root) where !manager.fileExists(atPath: source.appendingPathComponent(file).path) {
            try? manager.removeItem(at: root.appendingPathComponent(file))
        }
        return outcome
    }

    /// Adds the backup's bookmarks that aren't among today's; all of them when today's file is gone or can't be read.
    /// False when the backup's can't be read or they couldn't be written.
    private static func addBackBookmarks(from backup: URL, in root: URL) -> Bool {
        let copy = backup.appendingPathComponent(bookmarksFile)
        // A backup from before bookmarks were copied has none.
        guard FileManager.default.fileExists(atPath: copy.path) else { return true }
        guard let data = try? Data(contentsOf: copy), let kept = JSONStore.decode(BookmarkStore.Stored.self, from: data),
              kept.version <= BookmarkStore.Stored.currentVersion else { return false }
        let file = root.appendingPathComponent(bookmarksFile)
        var now = BookmarkStore.Stored(profiles: [])
        if FileManager.default.fileExists(atPath: file.path) {
            let read = JSONStore.loadVersioned(BookmarkStore.Stored.self, from: file)
            // A newer Zigzag's stays as it is.
            guard read.status != .newer else { return true }
            if let value = read.value { now = value }
        }
        for profile in kept.profiles {
            if let i = now.profiles.firstIndex(where: { $0.profile == profile.profile }) {
                _ = BookmarkExchange.mergeAdded(profile.tree, into: &now.profiles[i].tree)
            } else {
                now.profiles.append(profile)
            }
        }
        return JSONStore.saveVersioned(now, to: file)
    }
}

/// The app that ran before the last update, kept once so Settings can put it back with the data it had (#720).
/// One copy at a time, about the size of Zigzag.app (65 MB), outside Time Machine; named without .app so macOS
/// never takes it for a second Zigzag.
nonisolated enum PreviousApp {
    struct Kept: Equatable {
        var url: URL
        var version: String
        var build: String
    }

    /// What going back puts in place: the kept app, and the backup of its data.
    struct Offer: Equatable {
        var app: Kept
        var backup: URL
    }

    enum Failure: Error, Equatable {
        /// Sparkle would install an update over it.
        case updating
        /// The copy isn't signed as this Zigzag is.
        case notSigned
        /// It couldn't be copied in beside this app, or swapped in.
        case cantReplace(String?)
    }

    private static let queue = DispatchQueue(label: "PreviousApp", qos: .utility)

    static func folder(in root: URL) -> URL { root.appendingPathComponent("Previous", isDirectory: true) }

    static func bundle(in root: URL) -> URL { folder(in: root).appendingPathComponent("Zigzag", isDirectory: true) }

    /// A bundle's version and build, from its Info.plist.
    static func info(of bundle: URL) -> (version: String, build: String)? {
        guard let plist = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
              let version = plist["CFBundleShortVersionString"] as? String, let build = plist["CFBundleVersion"] as? String else { return nil }
        return (version, build)
    }

    static func kept(in root: URL = Paths.support) -> Kept? {
        let url = bundle(in: root)
        return info(of: url).map { Kept(url: url, version: $0.version, build: $0.build) }
    }

    /// Going back: only to the app this version was updated from, and only with the newest backup, the one made
    /// as it was updated from. An app kept from further back (an update put in by hand since) isn't offered.
    static func offer(runningBuild: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                      updatedFrom: String? = UpdateBackup.updatedFromBuild(), in root: URL = Paths.support) -> Offer? {
        guard let app = kept(in: root), app.build == updatedFrom, UpdateReadiness.isNewer(runningBuild, than: app.build),
              let backup = UpdateBackup.restorable(from: app.version, in: root), backup == UpdateBackup.restorable(in: root) else { return nil }
        return Offer(app: app, backup: backup)
    }

    static func keepSoon() { queue.async { keep() } }

    /// Waits for a copy already under way.
    static func keepNow() { queue.sync { keep() } }

    /// Copies `app` in whole, replacing an older copy, once per build. Signature and attributes come along as they are.
    @discardableResult
    static func keep(_ app: URL = Bundle.main.bundleURL, in root: URL = Paths.support) -> Bool {
        guard let running = info(of: app) else { return false }
        if kept(in: root)?.build == running.build { return true }
        let manager = FileManager.default
        var place = folder(in: root)
        guard (try? manager.createDirectory(at: place, withIntermediateDirectories: true)) != nil else { return false }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
        let temp = place.appendingPathComponent(".keeping", isDirectory: true)
        try? manager.removeItem(at: temp)
        guard (try? manager.copyItem(at: app, to: temp)) != nil, info(of: temp)?.build == running.build else {
            try? manager.removeItem(at: temp)
            return false
        }
        let target = bundle(in: root)
        let placed = manager.fileExists(atPath: target.path)
            ? (try? manager.replaceItemAt(target, withItemAt: temp)) != nil
            : (try? manager.moveItem(at: temp, to: target)) != nil
        if !placed { try? manager.removeItem(at: temp) }
        return placed
    }

    /// Where the app being replaced went, and how to put it back.
    struct Swapped: Equatable {
        var app: URL
        var outgoing: URL
        /// Swapped in one step; otherwise Foundation's replace moved the outgoing app aside.
        var inOneStep: Bool
    }

    private static let stagedMark = ".going-back-"
    private static let outgoingMark = ".outgoing-"

    /// The kept app copied in beside `app`, checked, then swapped with it in one step. On any failure `app` is as it
    /// was.
    static func swap(into app: URL, from kept: URL, verify: (URL) -> Bool) throws(Failure) -> Swapped {
        let manager = FileManager.default
        let staged = app.deletingLastPathComponent().appendingPathComponent(".\(app.lastPathComponent)\(stagedMark)\(UUID().uuidString)", isDirectory: true)
        do {
            try manager.copyItem(at: kept, to: staged)
        } catch {
            try? manager.removeItem(at: staged)
            throw .cantReplace(SaveFailure.reason(for: error))
        }
        guard verify(staged) else {
            try? manager.removeItem(at: staged)
            throw .notSigned
        }
        if renamex_np(staged.path, app.path, UInt32(RENAME_SWAP)) == 0 { return Swapped(app: app, outgoing: staged, inOneStep: true) }
        // A disk that can't swap in one step: Foundation's replace, which keeps the outgoing app aside.
        let aside = ".\(app.lastPathComponent)\(outgoingMark)\(UUID().uuidString)"
        do {
            try manager.replaceItemAt(app, withItemAt: staged, backupItemName: aside, options: .withoutDeletingBackupItem)
        } catch {
            try? manager.removeItem(at: staged)
            throw .cantReplace(SaveFailure.reason(for: error))
        }
        return Swapped(app: app, outgoing: app.deletingLastPathComponent().appendingPathComponent(aside, isDirectory: true), inOneStep: false)
    }

    /// The app that was replaced put back, the kept copy's duplicate removed. False if it couldn't be.
    @discardableResult
    static func unswap(_ swapped: Swapped) -> Bool {
        let manager = FileManager.default
        if swapped.inOneStep {
            guard renamex_np(swapped.outgoing.path, swapped.app.path, UInt32(RENAME_SWAP)) == 0 else { return false }
            try? manager.removeItem(at: swapped.outgoing)
            return true
        }
        return (try? manager.replaceItemAt(swapped.app, withItemAt: swapped.outgoing)) != nil
    }

    /// Copies a going back left beside the app when it was cut short: only Zigzag's own, by those names.
    static func clearLeftovers(beside app: URL = Bundle.main.bundleURL, bundleID: String? = Bundle.main.bundleIdentifier) {
        let manager = FileManager.default
        let folder = app.deletingLastPathComponent()
        let prefixes = [stagedMark, outgoingMark].map { ".\(app.lastPathComponent)\($0)" }
        for name in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? [] where prefixes.contains(where: name.hasPrefix) {
            let item = folder.appendingPathComponent(name, isDirectory: true)
            let plist = NSDictionary(contentsOf: item.appendingPathComponent("Contents/Info.plist"))
            guard let bundleID, plist?["CFBundleIdentifier"] as? String == bundleID else { continue }
            try? manager.removeItem(at: item)
        }
    }

    /// The app it replaced takes the kept copy's place until the next update, so nothing is left beside Zigzag.
    static func setAside(_ outgoing: URL, in root: URL = Paths.support) {
        let manager = FileManager.default
        let target = bundle(in: root)
        let moved = manager.fileExists(atPath: target.path)
            ? (try? manager.replaceItemAt(target, withItemAt: outgoing)) != nil
            : (try? manager.moveItem(at: outgoing, to: target)) != nil
        if !moved { try? manager.trashItem(at: outgoing, resultingItemURL: nil) }
    }

    /// Background checks pass over `build` and older, as Skip This Version does; a newer version still installs.
    static func skip(build: String, defaults: UserDefaults = .standard) {
        if let skipped = defaults.string(forKey: SkipRecord.key), !UpdateReadiness.isNewer(build, than: skipped) { return }
        defaults.set(build, forKey: SkipRecord.key)
    }

    /// Room left over after going back.
    static let margin: Int64 = 100 * 1024 * 1024

    /// Room for the backup made before restoring, the restored files and the app's copy: data and backups in `root`,
    /// the copy beside `app`. A disk that doesn't say how much is free isn't held against it.
    static func hasRoom(for offer: Offer, app: URL, in root: URL = Paths.support, free: (URL) -> Int64? = freeSpace) -> Bool {
        let data = UpdateBackup.dataSize(in: root) + size(of: offer.backup) + margin
        let copy = size(of: offer.app.url) + margin
        let here = app.deletingLastPathComponent()
        if volume(of: here) == volume(of: root) { return free(root).map { $0 >= data + copy } ?? true }
        return (free(root).map { $0 >= data } ?? true) && (free(here).map { $0 >= copy } ?? true)
    }

    static func freeSpace(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    private static func volume(of url: URL) -> String? {
        ((try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject)?.description
    }

    /// Bytes on disk under `url`, a file or a folder.
    static func size(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        func one(_ item: URL) -> Int64 { Int64((try? item.resourceValues(forKeys: Set(keys)))?.totalFileAllocatedSize ?? 0) }
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return one(url) }
        var total = one(url)
        for case let item as URL in walk { total += one(item) }
        return total
    }

    /// The kept app in place of this one, its data put back as it starts, this version skipped, then a restart into
    /// it. Updates don't start meanwhile. A failure changes nothing and comes back to `failed`.
    @MainActor static func goBack(_ offer: Offer, failed: @escaping @MainActor (Failure) -> Void) {
        guard Updater.shared.beginGoingBack() else { failed(.updating); return }
        let app = Bundle.main.bundleURL
        let running = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let fail: @MainActor (Failure) -> Void = { failure in
            Updater.shared.endGoingBack()
            failed(failure)
        }
        queue.async {
            guard hasRoom(for: offer, app: app) else {
                let full = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
                onMain { fail(.cantReplace(SaveFailure.reason(for: full))) }
                return
            }
            let swapped: Swapped
            do throws(Failure) {
                swapped = try swap(into: app, from: offer.app.url) { MoveToApplications.isSigned(like: app, $0) }
            } catch {
                onMain { fail(error) }
                return
            }
            onMain {
                // An update that got going meanwhile would install over it: back as it was.
                if Updater.shared.blocksGoingBack {
                    queue.async {
                        unswap(swapped)
                        onMain { fail(.updating) }
                    }
                    return
                }
                queue.async {
                    // Asked for only once the app is in place, so a failure never restores data into this version.
                    guard UpdateBackup.askToRestore(offer.backup.lastPathComponent) else {
                        unswap(swapped)
                        onMain { fail(.cantReplace(nil)) }
                        return
                    }
                    // Launch Services reads the version now at that path, as Sparkle has it do after an install.
                    LSRegisterURL(app as CFURL, true)
                    setAside(swapped.outgoing)
                    onMain {
                        skip(build: running)
                        UpdateBackup.relaunch(restoring: true)
                    }
                }
            }
        }
    }

    private static func onMain(_ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
    }
}
