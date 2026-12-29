import AppKit
import WebKit

/// What a launch does with the last session: pick it up, or start with one fresh window, the saved session left for
/// History › Reopen Last Session (#433). Reopening is the default, so nothing changes for anyone who never opens Settings.
enum LaunchChoice: String, CaseIterable, Sendable {
    case resume, fresh

    /// Kept in the app's defaults, beside the other settings.
    static var choice: LaunchChoice {
        get { LaunchChoice(rawValue: defaults.string(forKey: key) ?? "") ?? .resume }
        set { defaults.set(newValue.rawValue, forKey: key) }
    }

    /// What keeps it, so a test can swap in its own suite instead of the dev app's defaults.
    static var defaults: UserDefaults = .standard

    static let key = "LaunchChoice"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var pendingURLs: [URL] = []
    /// Which of `pendingURLs` were handed off from another device: those open in a tab, never Zigzag Mini (#456).
    private var pendingHandoffs: Set<URL> = []
    /// Sites installed as apps asked for before launch finished (one opened with Zigzag not running).
    private var pendingWebApps: [URL] = []
    /// Zigzag backups opened from Finder before launch finished.
    private var pendingBackups: [URL] = []
    private var pendingExtensionFiles: [URL] = []
    /// Set at the end of launch: what's opened from then on goes to its window at once. Tests set their own.
    var launched = false
    private var blockerToken: SignalToken?
    private var extensionsToken: SignalToken?
    private var developerToken: SignalToken?

    /// What you type into a web page stays as you typed it, as in Chrome and Safari: WebKit would otherwise follow
    /// the Mac's text substitutions, turning `--` into `—` (breaking GitHub's `<!-- Uploading … -->` placeholders
    /// and every pasted command) and straight quotes into curly ones. Your own Text Replacements (System Settings ›
    /// Keyboard) do apply, as in Safari: they only ever change a shortcut you set up yourself. Edit › Substitutions
    /// turns each on or off.
    static let pageTextDefaults: [String: Any] = [
        "WebAutomaticDashSubstitutionEnabled": false,
        "WebAutomaticQuoteSubstitutionEnabled": false,
        "WebAutomaticTextReplacementEnabled": true,
    ]

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: Self.pageTextDefaults)
        // Applies the saved spelling and substitution choices to every page (#296).
        PageTextChecking.shared.start()
        // A second copy (one opened from the disk image while the installed one runs) would load the same data
        // and save over it: it hands over to the one already running and goes, before reading anything.
        // With --headless it asks the running copy instead; otherwise it gives it what you opened, or says you did.
        if !Self.isHostingTests, !SingleCopy.claim() {
            if Headless.isAsked(by: CommandLine.arguments) {
                Headless.askRunningCopy()
                exit(0)
            }
            SingleCopy.handOver()
            return
        }
        // With --headless: runs for AI apps alone, with no Dock icon or window. Set before anything shows.
        if !Self.isHostingTests { Headless.willLaunch() }
        // Tests and test copies run in the background, never the app in front.
        if ZigzagApplication.staysBehind { NSApp.setActivationPolicy(.accessory) }
        if !Self.isHostingTests {
            // A new version backs up the data the last one left, and a restore asked for before restarting puts
            // a backup back, both before anything reads it.
            // The day Zigzag was first used here, kept once, while the last run's version is still on record.
            CardStart.settle()
            // A new version owes its notes: noted before the backup records this version as the one that ran.
            WhatsNew.noteLaunch()
            let info = Bundle.main.infoDictionary
            let current = UpdateBackup.backUpIfUpdated(build: info?["CFBundleVersion"] as? String ?? "", version: info?["CFBundleShortVersionString"] as? String ?? "")
            restoreOutcome = UpdateBackup.restoreIfAsked(current: current)
            ExtensionStore.activateWorkerUpdates()
            // A going back cut short leaves its copy beside the app.
            DispatchQueue.global(qos: .utility).async { PreviousApp.clearLeftovers() }
            // Site permissions kept by host alone become per origin before any page can ask, in each profile: only the
            // first has answers kept before profiles, which are under the plain names.
            // Answers and certificate choices kept before they were per profile stay with every profile there is.
            let keeping = Library.shared.profiles.filter { !$0.isHeadless }.map(\.id)
            SitePermissions.shareOldAnswers(with: keeping)
            ClientCertificates.shareOldChoices(with: keeping)
            for profile in Profiles.shared.all {
                SitePermissions.migrateHostOnlyAnswers(profile: profile.id)
                SitePermissions.migrateMediaAnswers(profile: profile.id)
                // Converts old yes/no answers to action ids once at launch.
                SitePermissions.migrateAnswersToActions(profile: profile.id)
            }
            // Extensions' service worker backgrounds start afresh, as in Chrome, before WebKit reads their registrations:
            // in every profile's store, each before WebKit has opened it. Off the main thread, while launch goes on; a
            // store waits for it as it's first made (Profile.store).
            let stores = [ExtensionStore.defaultWebsiteData]
                + Library.shared.profiles.filter { !$0.isDefault }.map { ExtensionStore.websiteData(ofStore: $0.id) }
            ExtensionStore.forgetServiceWorkerRegistrationsInBackground(in: stores)
            Library.shared.pruneProfileAssignments()
            Profiles.finishRemovals()
            // History's file stayed busy in the background: said once, so pages only in memory aren't a mystery.
            NotificationCenter.default.addObserver(forName: HistoryStore.historyOnlyInMemory, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tellHistoryOnlyInMemory() }
            }
        }
        // Dark Reader's site fixes are read in the background while launch goes on, not by the first tab (#651).
        DarkPages.readFixes()
        NSApp.mainMenu = MainMenu.build()
        DebugTraceHooks.install()
        Shortcuts.apply()
        // An installed app's window in front gets the app's own menus.
        WebAppMenuBar.start()
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    static var startDebugRecordingTitle: String {
        String(localized: "Start Debug Recording (10 Seconds)", comment: "Help menu item: starts a 10-second live diagnostics recording.")
    }
    static var stopDebugRecordingTitle: String {
        String(localized: "Stop Debug Recording", comment: "Help menu item while a live diagnostics recording runs: stops it early and saves it.")
    }
    /// The deadline can pass while Help is open. A displayed Stop must never start a new recording.
    static func updateDebugRecordingItem(_ item: NSMenuItem, isRecording: Bool) {
        item.title = isRecording ? stopDebugRecordingTitle : startDebugRecordingTitle
        item.action = isRecording ? #selector(AppDelegate.stopDebugRecording(_:)) : #selector(AppDelegate.startDebugRecording(_:))
    }

    /// Unit tests run inside the app; they must never touch the person's windows, session or extensions.
    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if Self.isHostingTests {
            TestStores.removeLeftovers()
            TestHostSound.install()
        }
        #endif
        guard !Self.isHostingTests else { return }
        // Every other window (Settings, a sheet's) hears fingers once it's in use.
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { if let window { TouchPress.watch(window) } }
        }
        settleSpaceNameStyle()
        Tutorial.migrate()
        // Captures dragged out a day ago or more, and any a private window left.
        DispatchQueue.global(qos: .utility).async { CaptureDragFiles.cleanUpAtLaunch() }
        // Copies of web documents left if Zigzag stopped while showing them.
        DispatchQueue.global(qos: .utility).async { DocumentCopies.shared.cleanUpAtLaunch() }
        // The sidebar at the screen's edge (#363), if it's on.
        EdgeSidebar.shared.startIfOn()
        // A permission changed while a page is open reaches that page at once (#545).
        LivePermissions.start()
        // Getting started picks up where you left off, if you'd begun and haven't ended it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard !Tutorial.done.isEmpty, WelcomeWindowController.shared == nil,
                  let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            GuidedTour.start(in: controller)
        }
        _ = Library.shared
        _ = Profiles.shared.default.history
        // Bookmarks are read off the main thread; open Bookmarks pages follow their changes.
        _ = BookmarkStore.shared
        BookmarksPage.watch()
        // Sync with iCloud, when it's on.
        ICloudSync.shared.startIfOn()
        // Deletes empty-page backgrounds no space uses; kept until now for ⌘Z. Not when the library couldn't be read:
        // the one set aside may be put back.
        if Library.shared.wasRead {
            let backgrounds = Set(Library.shared.spaces.compactMap(\.backgroundImage))
            DispatchQueue.global(qos: .utility).async { SpaceBackground.prune(keeping: backgrounds) }
        }
        // Deletes image icons nothing uses any more (#303); kept until now for ⌘Z.
        let started = Date()
        // Site icons (#310) live in settings, and icons of pins that wait for their folder in sync's state, not in these files.
        let otherIcons = Data((SiteIcons.all.values + ICloudSync.shared.waitingPictures).joined(separator: "\n").utf8)
        DispatchQueue.global(qos: .utility).async {
            let saved = ((try? FileManager.default.contentsOfDirectory(at: Paths.support, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "json" }.compactMap { try? Data(contentsOf: $0) } + [otherIcons]
            PageImageIcon.prune(keepingNamesIn: saved, before: started)
        }
        // Icons clearing history set aside, if Zigzag didn't get to remove them when it quit.
        try? FileManager.default.removeItem(at: Paths.setAsideIcons)
        // Copies an import read through, if Zigzag stopped before removing them: they can hold passwords.
        DispatchQueue.global(qos: .utility).async {
            ImportScratch.removeLeftovers()
            HandoffCookies.removeLeftovers()
        }
        // Loads the Public Suffix List off the main thread before the first address shows. The HSTS list is searched in
        // place.
        DispatchQueue.global(qos: .userInitiated).async { _ = PublicSuffix.isLoaded }
        ContentBlocker.prepare()
        SiteCookiePolicy.prepare()
        // A page stuck working hard (an extension in a loop, usually) gets named, with a way out.
        EnergyWatch.shared.start()
        // macOS saying memory is short: background tabs sleep sooner, Zigzag's pick rather than macOS's.
        MemoryPressure.shared.start()
        // Crash and freeze reports from macOS, kept here for Help › Report a Problem.
        CrashReports.shared.start()
        DebugRecording.shared.pruneAtLaunch()
        // What goes wrong from now on, kept for the same report, and whether the last run ended badly.
        Diagnostics.start()
        // HTTP/3 kept from another network can go around a VPN or proxy: forgotten now and whenever the network changes.
        NetworkChanges.start()
        // Live folders fetch their feeds in the background; the test host fetches nothing.
        if !Self.isHostingTests { LiveFolders.shared.start() }
        // The app you were in, for Zigzag Mini to go back to.
        AppSwitching.start()
        // New lists or settings reach open pages on their next load, Zigzag Mini's and installed apps' too.
        blockerToken = ContentBlocker.changed.observe {
            for tab in WindowManager.shared.everyOpenTab + MiniWindowController.all.map(\.tab) + WebAppWindowController.all.map(\.tab) {
                if let webView = tab.webView, !Tab.isExtensionPage(tab.url) { ContentBlocker.apply(to: webView, for: tab.url) }
            }
        }
        // Developer tools turned on or off, or a site put on its list or taken off: open tabs are told at once.
        developerToken = DeveloperTools.changed.observe {
            // Before the tabs, so a listed page waits for its no-images rule.
            PageImages.sitesChanged()
            // Before the tabs too: one that reloads for this loads with its flags as they are now.
            FeatureFlags.developerModeChanged()
            for tab in WindowManager.shared.everyOpenTab { tab.refreshDevelopment(settingsChanged: true) }
            // Its menu items come and go with it, and whatever lists the menu bar's shortcuts hears of it.
            // The listed sizes in View › Developer › Page Size follow the list.
            if DeveloperTools.isOn { MainMenu.refreshPageSizes(in: NSApp.mainMenu) }
            if MainMenu.setDeveloperTools(DeveloperTools.isOn, in: NSApp.mainMenu) {
                if DeveloperTools.isOn {
                    Shortcuts.applyToNew(Shortcuts.allItems.filter { item in DeveloperTool.menuItems.contains { $0.action == item.action } })
                }
                Shortcuts.changed.send()
            }
        }
        if #available(macOS 15.4, *) {
            // An ad blocker extension turned on or off, or let onto YouTube or not: open pages follow on their next load.
            extensionsToken = ExtensionCenter.changed.observe {
                for tab in WindowManager.shared.everyOpenTab {
                    if let webView = tab.webView, !Tab.isExtensionPage(tab.url) { ContentBlocker.applyFilters(to: webView, for: tab.url) }
                }
            }
            ExtensionStore.setUpIfNeeded()
        }
        // Onboarding not finished: it comes first, instead of the window that was waiting behind it. Opened for links that
        // all go to Zigzag Mini, only Zigzag Mini comes up, as Little Arc does; the windows come back when you ask.
        let handoffs = pendingHandoffs
        let goesToMini = { (url: URL) in Self.pendingOpensInMini(url, handedOff: handoffs, opensInMini: WindowManager.shared.opensInMini) }
        let miniOnly = !pendingURLs.isEmpty && !WindowManager.needsOnboarding && pendingURLs.allSatisfy(goesToMini)
        // Opened by a site installed as an app: only its window comes up, as Chrome's apps do; the browser windows
        // wait until you ask for them.
        let webAppOnly = pendingURLs.isEmpty && !pendingWebApps.isEmpty && !WindowManager.needsOnboarding
        // With --headless alone it runs for AI apps; a link, a file or an installed site makes it the regular app.
        if !pendingURLs.isEmpty || !pendingWebApps.isEmpty || !pendingBackups.isEmpty || !pendingExtensionFiles.isEmpty {
            Headless.becomeRegular()
        }
        let backgroundOnly = Headless.isBackgroundOnly
        // Zigzag restarted itself: exactly what was open comes back, Zigzag Mini windows and installed apps too.
        let relaunch = backgroundOnly ? nil : UpdateRelaunch.take()
        let plan = UpdateRelaunch.plan(relaunch: relaunch, now: Date(), needsOnboarding: WindowManager.needsOnboarding,
                                       miniOnly: miniOnly, webAppOnly: webAppOnly, backgroundOnly: backgroundOnly)
        WindowManager.shared.sessionWaiting = plan.sessionWaiting
        // Settings › General › On launch: a fresh start keeps the saved session for History › Reopen Last Session
        // instead of bringing it back, and doesn't write over it until the new window is used (#433). Zigzag's own
        // restart puts exactly what was open back, unless it interrupted a fresh start still unused.
        let resumes = UpdateRelaunch.resumes(plan: plan, relaunch: relaunch, choice: LaunchChoice.choice)
        WindowManager.shared.startingFresh = UpdateRelaunch.startsFresh(plan: plan, relaunch: relaunch, choice: LaunchChoice.choice)
        if WindowManager.shared.startingFresh { WindowManager.shared.keepSessionForReopening() }
        // Session cookies come back with the session, before any of its pages loads, a session left waiting for a
        // browser window included; otherwise they're dropped.
        let keepsSignIns = UpdateRelaunch.keepsSignIns(plan: plan, relaunch: relaunch, choice: LaunchChoice.choice)
        SessionCookies.start(resumes: keepsSignIns)
        // Cookies the last quit was clearing when it ran out of time go now, after those, before any page loads.
        KeptCookies.finishLeftClearing { Profiles.shared.listed($0)?.store }
        // So does the sessionStorage tabs kept, onto the tabs it was read from, whenever those are made.
        SavedSessionStorage.start(resumes: keepsSignIns)
        // Installed apps first, so the browser windows come up over them.
        if plan.restoresWebApps { relaunch?.webApps?.forEach { WebAppWindowController.reopen($0) } }
        let restored = resumes ? WindowManager.shared.restoreSession() : false
        if plan.sessionWaiting, keepsSignIns { SavedSessionStorage.waitForSession() } else { SavedSessionStorage.started() }
        if plan.restoresMinis { relaunch?.minis.forEach { MiniWindowController.reopen($0) } }
        // Opened from the disk image or a download macOS keeps apart: offered a move to Applications, so it can update.
        MoveToApplications.offerWhenReady()
        launched = true
        if !pendingURLs.isEmpty {
            // A link for Zigzag Mini opens just that, as it would with Zigzag already running.
            if !restored, !goesToMini(pendingURLs[0]) {
                WindowManager.shared.newWindow(forLink: pendingURLs.removeFirst())
            }
            pendingURLs.forEach { handoffs.contains($0) ? WindowManager.shared.openHandedOff($0) : WindowManager.shared.openExternal($0) }
            pendingURLs = []
            pendingHandoffs = []
        } else if !restored, !plan.sessionWaiting {
            WindowManager.shared.newWindow()
        }
        pendingWebApps.forEach { WebAppStore.handle($0) }
        pendingWebApps = []
        pendingBackups.forEach { ImportWindowController.restore($0) }
        pendingBackups = []
        pendingExtensionFiles.forEach(installExtensionFile)
        pendingExtensionFiles = []
        // For you, not AI apps: running for them alone, this waits until you open Zigzag.
        let forYou = { [weak self] in
            Updater.shared.start()
            // Just updated: what's new comes first, and the default browser offer waits for another launch. Profiles
            // that couldn't be read come before either: what's new waits a launch.
            if let outcome = self?.restoreOutcome { self?.tellRestore(outcome) }
            if Library.shared.wasSetAside {
                self?.tellLibrarySetAside()
            } else if Library.shared.wasNewer {
                self?.tellNewerData()
            } else if Library.shared.profilesWereSetAside {
                self?.tellProfilesSetAside()
            } else if !WhatsNew.offerIfUpdated() {
                self?.offerDefaultBrowserOnce()
            }
            // Bookmarks are read off the main thread: said once they're in, if their file was set aside.
            BookmarkStore.shared.whenLoaded { [weak self] in self?.tellStoreFilesIfKept() }
            DockProgress.shared.start()
            AppIconTint.shared.start()
            AutoPictureInPicture.shared.start()
        }
        if Headless.isBackgroundOnly { Headless.whenOpened = forYou } else { forYou() }
        Tokens.Contrast.start()
        ScreenLock.shared.start()
        ComingForward.start()
        DebugBridge.start()
        // Only if you turned it on in Settings: otherwise nothing listens.
        MCPService.startIfOn()
        Headless.start()
    }

    func applicationWillBecomeActive(_ notification: Notification) { MiniLinkWake.appWillActivate() }

    // Sync with iCloud: a push says another Mac changed something.
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        ICloudSync.shared.remoteNotification(userInfo)
    }
    func applicationWillResignActive(_ notification: Notification) {
        // A Picture in Picture window that hasn't floated yet does before you're in the other app (#210).
        PictureInPicture.floatPanels()
    }
    func applicationDidResignActive(_ notification: Notification) {
        MiniLinkWake.appDidResign()
        MemoryPressure.shared.appWentToBackground()
    }
    func applicationDidBecomeActive(_ notification: Notification) { MemoryPressure.shared.appCameBack() }
    // A hidden Zigzag offers no page to your other devices.
    func applicationDidHide(_ notification: Notification) { WindowManager.shared.controllers.forEach { $0.updateHandoff() } }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Opened while it ran for AI apps alone: it's yours now, your windows with it.
        if Headless.openedByYou() { return true }
        // Only a Zigzag Mini up counts as no window: the Dock icon brings the browser back.
        let browsing = WindowManager.shared.controllers.contains { $0.window?.isVisible == true }
        guard !flag || !browsing else { return true }
        // Only minimized: the window comes back (the last one you used first), rather than another opening beside it.
        if let minimized = Self.browserWindows.first(where: \.isMiniaturized) {
            minimized.deminiaturize(nil)
        } else {
            WindowManager.shared.reopen()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Browser windows, the last one you used first.
    private static var browserWindows: [NSWindow] {
        ([WindowManager.shared.keyController] + WindowManager.shared.controllers.reversed()).compactMap { $0?.window }
    }

    /// Zigzag Minis, installed apps' windows and pop-ups, the one you're in first. Not a Mini over a page or beside the
    /// edge sidebar, nor one fading away: a question there would go with it.
    static var otherWindows: [NSWindow] {
        let minis = MiniWindowController.all.filter { !$0.isDockedInPage && !$0.isLeavingDock }
        let controllers: [[NSWindowController]] = [minis, WebAppWindowController.all, PopupWindowController.all]
        let windows = controllers.joined().compactMap(\.window)
        return windows.filter(\.isKeyWindow) + windows
    }

    /// Set once quitting is decided (confirmed, or restarting for an update), so it isn't asked twice.
    static var quitConfirmed = false

    /// Set while quitting goes on after every page agreed to go (`applicationShouldTerminate`).
    private static var pagesAgreedToQuit = false
    private static var askingPagesToQuit = false

    /// Every open page, once each: browser windows (sharing tabs or not), Zigzag Minis, installed sites and pop-ups. The
    /// Minis over a page come first, as closing its window asks them (`BrowserWindowController.pagesClosing`).
    static func openPages(in windows: [BrowserWindowController] = WindowManager.shared.controllers) -> [any AsksToLeave] {
        let overPages = MiniWindowController.all.filter { $0.isDockedInPage && $0.isExtensionWindow }
        var seen = Set(overPages.map { ObjectIdentifier($0.tab) })
        let tabs = windows.flatMap(\.tabManager.allTabs) + MiniWindowController.all.map(\.tab) + WebAppWindowController.all.map(\.tab)
        let pages: [any AsksToLeave] = overPages
        return pages + tabs.filter { seen.insert(ObjectIdentifier($0)).inserted } + PopupWindowController.all
    }

    /// Asks before quitting, in the window, like Zigzag's other confirmations. Never when the Mac is logging out,
    /// restarting or shutting down, when an update restarts Zigzag, or for Quit chosen in the menu or the Dock: only
    /// the Quit key asks. ⌘Q again, or Return, quits.
    static var asksBeforeQuitting: Bool {
        get { UserDefaults.standard.object(forKey: "AskBeforeQuitting") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "AskBeforeQuitting") }
    }

    /// Set while the Quit key quits: choosing Quit anywhere else is the confirmation, as in Chrome (#441).
    private static var quittingFromKey = false

    /// Whether the setting asks for this quit: only for the Quit key, or always while files download.
    static func asks(fromKey: Bool, setting: Bool, downloading: Int) -> Bool {
        (setting && fromKey) || downloading > 0
    }

    /// Quit Zigzag's shortcut as it is now, after Settings › Shortcuts; ⌘Q before the menu bar is built.
    static var quitCombo: Shortcuts.Combo {
        Shortcuts.item(for: #selector(quitFromMenu(_:))).map(Shortcuts.combo(of:))
            ?? Shortcuts.Combo(key: "q", modifiers: NSEvent.ModifierFlags.command.rawValue)
    }

    /// Whether the event is Quit's shortcut, the one quit the setting asks about, or another item's `combo`.
    static func isQuitKey(_ event: NSEvent?, combo: Shortcuts.Combo = quitCombo) -> Bool {
        guard let event, event.type == .keyDown, !combo.key.isEmpty, let pressed = Shortcuts.combo(from: event) else { return false }
        let wanted = combo.flags.intersection([.command, .option, .control, .shift])
        // An uppercase key equivalent carries ⇧ by itself.
        let flags = combo.key.lowercased() != combo.key ? wanted.union(.shift) : wanted
        guard pressed.flags == flags else { return false }
        // A layout without Latin letters (Russian, Greek, Hebrew) types its own character there, and the menu still
        // takes the key: so does this.
        let key = combo.key.lowercased()
        return Shortcuts.latinKey(of: event) == key || Shortcuts.spellings(of: event).contains { $0.key == key }
    }

    /// Letters and digits by where they sit on a US keyboard (the kVK_ANSI_ codes).
    private static let ansiKeyCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
        "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]

    /// Where a letter or digit sits on a US keyboard.
    static func ansiKeyCode(_ key: String) -> UInt16? {
        guard key.count == 1, let char = key.lowercased().first else { return nil }
        return ansiKeyCodes[char]
    }

    /// The letter or digit a key has on a US keyboard.
    static func ansiKey(at code: UInt16) -> String? { ansiKeyCodes.first { $0.value == code }.map { String($0.key) } }

    @objc func quitFromMenu(_ sender: Any?) { Self.quit(fromKey: Self.isQuitKey(NSApp.currentEvent)) }

    private static func quit(fromKey: Bool) {
        quittingFromKey = fromKey
        defer { quittingFromKey = false }
        NSApp.terminate(nil)
    }

    /// Whether these pages all go at once. Otherwise they're asked one after another, and `agreed` hears once they all
    /// go, with whether the Quit key still asks: not when a page asked you, as Leave was the answer to quitting.
    static func pagesLeave(_ pages: [any AsksToLeave], fromKey: Bool, agreed: @escaping (_ fromKey: Bool) -> Void) -> Bool {
        // Already asking: the pages that said Leave aren't asked again.
        guard !askingPagesToQuit else { return false }
        let questions = PageDialogs.leaveQuestions
        var answered: Bool?
        Tab.askToLeave(pages) { leaves in
            // Quitting can still be called off.
            pages.forEach { $0.staysAfterAll() }
            guard askingPagesToQuit else { answered = leaves; return }
            askingPagesToQuit = false
            if leaves { agreed(fromKey && PageDialogs.leaveQuestions == questions) }
        }
        askingPagesToQuit = answered == nil
        return answered == true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Self.isHostingTests else { return .terminateNow }
        // Pages with changes they may lose ask first, one by one, as closing their tabs would; Stay calls the quit off.
        // Not when the Mac logs out, restarts or shuts down, nor once quitting is decided (an update's restart).
        let systemQuit = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        if Self.pagesAgreedToQuit {
            Self.pagesAgreedToQuit = false
        } else if !Self.quitConfirmed, !systemQuit {
            let leftAtOnce = Self.pagesLeave(Self.openPages(), fromKey: Self.quittingFromKey) { fromKey in
                Self.pagesAgreedToQuit = true
                Self.quit(fromKey: fromKey)
            }
            guard leftAtOnce else { return .terminateCancel }
        }
        let quitting = DownloadManager.shared.quittingDownloads
        let downloading = quitting.pausing + quitting.losing
        // Going for good: downloads still coming in pause first, so they go on from Downloads after the next launch.
        func quitNow() -> NSApplication.TerminateReply {
            // The recording deadline keeps running while downloads pause and sessions save.
            DebugRecording.shared.cancel()
            guard downloading > 0 || !KeptCookies.profilesClearingOnQuit().isEmpty || SessionCookies.isOn || SavedSessionStorage.isOn else { return .terminateNow }
            Self.finishBeforeQuitting(downloading: downloading)
            return .terminateLater
        }
        // Asked already, or not asking: downloads are the one thing worth asking about anyway.
        guard !Self.quitConfirmed, Self.asks(fromKey: Self.quittingFromKey, setting: Self.asksBeforeQuitting, downloading: downloading) else { return quitNow() }
        // Logging out, restarting or shutting down: the system's own reason is on the quit event.
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil { return quitNow() }
        // Already asking: ⌘Q a second time means yes.
        guard !Self.isAskingToQuit else { return quitNow() }
        guard let window = Self.windowToAsk(Self.browserWindows + Self.otherWindows, hidden: NSApp.isHidden), let host = window.contentView else { return quitNow() }
        Self.bringForwardToAsk(window)
        Self.waitForQuitAnswer(in: host, of: window, pausing: quitting.pausing, losing: quitting.losing) { quits in
            guard quits else { NSApp.reply(toApplicationShouldTerminate: false); return }
            Self.quitConfirmed = true
            Self.finishBeforeQuitting(downloading: downloading)
        }
        return .terminateLater
    }

    /// Which of these windows asks before quitting: the first in sight with room for the sheet, else the first in the
    /// Dock, else the first in sight at all. A `hidden` Zigzag's windows count as in sight.
    static func windowToAsk(_ windows: [NSWindow], hidden: Bool) -> NSWindow? {
        let inSight = windows.filter { $0.isVisible || hidden && !$0.isMiniaturized }
        let room = Tokens.Metric.miniWindowMinSize
        return inSight.first { $0.frame.width >= room.width && $0.frame.height >= room.height }
            ?? windows.first(where: \.isMiniaturized) ?? inSight.first
    }

    /// Brings Zigzag and the window that asks to the front, so the question isn't asked out of sight.
    static func bringForwardToAsk(_ window: NSWindow) {
        ComingForward.asks("the question before quitting")
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if !NSApp.isActive {
            // macOS may not activate Zigzag: the window still comes over the app in front.
            window.orderFrontRegardless()
            MiniLinkWake.activatingForOneWindow()
        }
        NSApp.activate()
    }

    /// Answers the quit sheet while it's up; nil when it isn't.
    private static var answerQuit: ((Bool) -> Void)?
    static var isAskingToQuit: Bool { answerQuit != nil }

    /// Shows the quit sheet and hears its answer, once. `window` closing while it asks calls the quit off.
    static func waitForQuitAnswer(in host: NSView, of window: NSWindow, pausing: Int, losing: Int,
                                  recording: DebugRecording = .shared, completion: @escaping (Bool) -> Void) {
        var monitor: Any?
        let closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { ConfirmSheet.cancelAll(in: host) }
        }
        answerQuit = { quits in
            answerQuit = nil
            NotificationCenter.default.removeObserver(closing)
            if let monitor { EventMonitors.remove(monitor) }
            if quits { recording.cancel() }
            completion(quits)
        }
        askToQuit(in: host, pausing: pausing, losing: losing) { answerQuit?($0) }
        monitor = EventMonitors.add(matching: .keyDown) { quitKeyAgain($0, in: host) }
    }

    /// While it asks, the Quit key again means yes (macOS doesn't ask the app a second time on its own).
    static func quitKeyAgain(_ event: NSEvent, in host: NSView) -> NSEvent? {
        guard isAskingToQuit, isQuitKey(event) else { return event }
        host.subviews.compactMap { $0 as? ConfirmSheet }.forEach { $0.removeFromSuperview() }
        answerQuit?(true)
        return nil
    }

    /// The sheet that asks before quitting, with what quitting keeps. Another question up in `host` closes unanswered.
    static func askToQuit(in host: NSView, pausing: Int, losing: Int = 0, completion: @escaping (Bool) -> Void) {
        ConfirmSheet.cancelAll(in: host)
        // Under Start Fresh the next launch won't bring these back by itself, so the sheet doesn't promise it does.
        let fresh = LaunchChoice.choice == .fresh
        let keepsTabs = String(localized: "Your tabs and spaces will be right here when you open it again.",
                               comment: "Message of the sheet that asks before quitting; “it” is Zigzag.")
        let freshTabs = String(localized: "Your tabs and spaces are saved, and History › Reopen Last Session brings them back.",
                               comment: "Message of the sheet that asks before quitting, with On launch set to Start Fresh: the next launch opens a new window, and the session is reopened from the History menu.")
        let message = downloadsNote(pausing: pausing, losing: losing) ?? (fresh ? freshTabs : keepsTabs)
        ConfirmSheet.show(in: host, title: String(localized: "Quit Zigzag?", comment: "Title of the sheet that asks before quitting."), message: message,
                          confirmTitle: String(localized: "Quit", comment: "Button of the sheet that asks before quitting."),
                          picture: NSApp.applicationIconImage) { completion($0) }
    }

    /// What the quit sheet says about the downloads still coming in: the ones that pause and resume, then the ones
    /// quitting will cancel. Nil when none are coming in.
    static func downloadsNote(pausing: Int, losing: Int) -> String? {
        guard pausing > 0 || losing > 0 else { return nil }
        guard pausing > 0 else {
            return String(localized: "\(losing) downloads are still in progress. They can’t be paused, so they will be canceled when you quit.",
                          comment: "Message of the sheet that asks before quitting while files download that can’t be kept: a file the page made itself, one still waiting for its place, or a private window’s.")
        }
        let pauses = String(localized: "\(pausing) downloads are still in progress. They pause, and you can resume them from Downloads when you open Zigzag again.",
                            comment: "Message of the sheet that asks before quitting while files download.")
        guard losing > 0 else { return pauses }
        let loses = String(localized: "\(losing) more downloads can’t be paused, so they will be canceled when you quit.",
                           comment: "Ends the message of the sheet that asks before quitting while files download: the downloads that can’t pause, after the ones that do. A file the page made itself, one still waiting for its place, or a private window’s.")
        return Words.sentences(pauses, loses)
    }

    /// Pauses downloads and clears the cookies chosen to go at quit (#334), then saves session cookies, and saves tabs'
    /// sessionStorage, side by side, each bounded, then quits.
    private static func finishBeforeQuitting(downloading: Int) {
        let cookieJobs = KeptCookies.clearJobs(KeptCookies.profilesClearingOnQuit()) + SessionCookies.quitJobs()
        let savesSessions = SavedSessionStorage.isOn
        var left = (downloading > 0 ? 1 : 0) + (cookieJobs.isEmpty ? 0 : 1) + (savesSessions ? 1 : 0)
        guard left > 0 else { NSApp.reply(toApplicationShouldTerminate: true); return }
        let finish = {
            left -= 1
            if left == 0 { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        if downloading > 0 { DownloadManager.shared.pauseAllForQuit(then: finish) }
        if !cookieJobs.isEmpty { KeptCookies.whenDone(cookieJobs, within: KeptCookies.quitWait, done: finish) }
        if savesSessions { SavedSessionStorage.saveForQuit(within: 1, done: finish) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Quitting mid-record leaves no file: the trace was only in memory.
        DebugRecording.shared.cancel(notify: false)
        DebugTraceHooks.stop()
        guard !Self.isHostingTests else { return }
        AppIconTint.shared.stop()
        WindowManager.shared.prepareForTermination()
        // What's still being written goes to disk before Zigzag ends.
        TabArchive.flush()
        HistoryStore.finishWriting()
        FaviconStore.finishWriting()
        StrictTransport.finishWriting()
        SessionFileQueue.shared.finish()
        LiveFolders.shared.saveNow()
        BookmarkStore.shared.finishWriting()
        DownloadManager.shared.finishWriting()
        ICloudSync.shared.saveNow()
        ExportWriter.finishWriting()
        // Undo ends with Zigzag, and the icons clearing history set aside for it go now (or at the next start).
        try? FileManager.default.removeItem(at: Paths.setAsideIcons)
        // Tabs stay open as Zigzag quits, so the web documents they show still have their copies.
        DocumentCopies.shared.removeAll()
        // Clears a copied password from the clipboard on quit.
        Clipboard.clearIfStillOurs()
        MCPService.removeSocket()
        // Password managers' helpers end with Zigzag, so none are left running.
        if #available(macOS 15.4, *) { NativeMessagingHost.terminateAll() }
        // Quit properly: the next launch knows this wasn't a crash.
        Diagnostics.stop()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Opening URLs from elsewhere

    /// A `file:` URL to a readable local HTML, SVG or PDF file; never a folder or anything runnable.
    nonisolated static func localPage(_ string: String) -> URL? {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)), url.isFileURL,
              ["html", "htm", "xhtml", "svg", "pdf"].contains(url.pathExtension.lowercased()) else { return nil }
        let file = url.standardizedFileURL
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey]),
              values.isRegularFile == true, values.isReadable == true else { return nil }
        return file
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else { return }
        // A site installed as an app, opened or quit (only its small app sends these).
        if let link = URL(string: string), WebAppLink.parse(link) != nil {
            let sender = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value
            if launched {
                // An installed site opened while Zigzag ran for AI apps alone: you're here.
                Headless.becomeRegular()
                WebAppStore.handle(link, from: sender)
            } else {
                pendingWebApps.append(link)
            }
            return
        }
        // Only a web address or a local page; never an internal, extension or folder URL, or other file types.
        guard let url = Scripting.webAddress(string) ?? Self.localPage(string) else { return }
        // Zigzag handing a link to macOS (as the default browser) gets it straight back: that's a link from inside
        // Zigzag, so it opens in a tab here, not in Zigzag Mini as one from another app would.
        if launched, Self.isFromZigzag(event) { WindowManager.shared.openFromZigzag(url); return }
        open(url)
    }

    /// Whether the app that sent this event is Zigzag itself.
    static func isFromZigzag(_ event: NSAppleEventDescriptor) -> Bool {
        isZigzag(senderPID: event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value)
    }

    /// An event macOS delivers says which process sent it; one without a sender is never taken for Zigzag's own.
    static func isZigzag(senderPID: Int32?) -> Bool {
        senderPID == ProcessInfo.processInfo.processIdentifier
    }

    /// Files opened with Zigzag, and links handed over as a document: web addresses and local files only. A Zigzag
    /// backup goes to the Import window, which asks before restoring it.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            let route = Self.documentRoute(url)
            // A file opened while it ran for AI apps alone: you're here.
            if launched, route != .ignore { Headless.becomeRegular() }
            switch route {
            case .restore:
                if launched { ImportWindowController.restore(url) } else { pendingBackups.append(url) }
            case .installExtension:
                if launched { installExtensionFile(url) } else { pendingExtensionFiles.append(url) }
            case .page: open(url)
            case .ignore: break
            }
        }
    }

    nonisolated enum DocumentRoute: Equatable { case page, restore, installExtension, ignore }

    /// Where a URL handed over as a document goes: a Zigzag backup to the Import window, a Chrome extension (.crx) to
    /// its install sheet, never a tab.
    nonisolated static func documentRoute(_ url: URL) -> DocumentRoute {
        guard opensAsDocument(url) else { return .ignore }
        guard url.isFileURL else { return .page }
        switch url.pathExtension.lowercased() {
        case "zigzagbackup": return .restore
        case "crx": return .installExtension
        default: return .page
        }
    }

    /// A .crx opened with Zigzag: Settings › Extensions in your front window, and the same sheet Install from File shows.
    private func installExtensionFile(_ url: URL) {
        guard #available(macOS 15.4, *), let controller = frontBrowserWindow() else { return }
        SettingsPage.open(.extensions, in: controller)
        // Settings opens in a normal window, never a private one: the sheet goes where it is.
        guard let window = NSApp.orderedWindows.first(where: { candidate in
                  WindowManager.shared.controllers.contains { $0.window === candidate && !$0.tabManager.isPrivate } }),
              let normal = WindowManager.shared.controllers.first(where: { $0.window === window }),
              let host = window.contentView else { return }
        NSApp.activate()
        ExtensionSheet.installFile(url, in: normal.tabManager.profile, over: host)
    }

    /// Whether a URL handed over as a document opens: local files always open in a tab; web addresses only when Zigzag
    /// Mini takes links.
    nonisolated static func opensAsDocument(_ url: URL) -> Bool {
        url.isFileURL || ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    /// Whether a link waiting for launch goes to Zigzag Mini: as the setting says, but never a handed-off page (#456).
    static func pendingOpensInMini(_ url: URL, handedOff: Set<URL>, opensInMini: (URL) -> Bool) -> Bool {
        !handedOff.contains(url) && opensInMini(url)
    }

    private func open(_ url: URL) {
        guard launched else { pendingURLs.append(url); return }
        // A link while it ran for AI apps alone: you're here, so it's the Zigzag you know.
        Headless.becomeRegular()
        // Zigzag Mini comes forward on its own, as Little Arc does: activating the whole app would bring every browser
        // window up behind it.
        let mini = WindowManager.shared.opensInMini(url)
        WindowManager.shared.openExternal(url)
        if !mini { NSApp.activate() }
    }

    /// Right-click the Dock icon: a new window, or a private one, as every browser offers.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "New Window", comment: "Item in the Dock icon's menu."), action: #selector(newWindowFromDock(_:)),
                     keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "New Private Window", comment: "Item in the Dock icon's menu."), action: #selector(newPrivateWindowFromDock(_:)),
                     keyEquivalent: "").target = self
        // Here too, for when the menu bar doesn't answer (#993).
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Show Problem Report in Finder", comment: "Item in the Dock icon's menu: writes the problem report and shows it in Finder."),
                     action: #selector(showProblemReportInFinder(_:)), keyEquivalent: "").target = self
        return menu
    }

    @objc private func newWindowFromDock(_ sender: Any?) {
        newWindow(sender)
        comeForwardFromDock()
    }
    @objc private func newPrivateWindowFromDock(_ sender: Any?) {
        newPrivateWindow(sender)
        comeForwardFromDock()
    }

    /// macOS doesn't bring an app forward for a choice in its Dock menu: the new window would stay behind the app
    /// you're in.
    private func comeForwardFromDock() {
        ComingForward.asks("the Dock's menu")
        if !NSApp.isActive { MiniLinkWake.activatingForOneWindow() }
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
    }

    func application(_ application: NSApplication, willContinueUserActivityWithType userActivityType: String) -> Bool {
        userActivityType == NSUserActivityTypeBrowsingWeb
    }

    /// A page handed off from your iPhone or another Mac opens in a tab here, routed like a link from any app.
    /// macOS hands a browsing activity from another device only to the default browser.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        guard launched else {
            pendingURLs.append(url)
            pendingHandoffs.insert(url)
            return true
        }
        // Handed off while it ran for AI apps alone: you're here.
        Headless.becomeRegular()
        WindowManager.shared.openHandedOff(url)
        NSApp.activate()
        return true
    }

    /// Space names start small, a plain heading most people coming from Arc read at a glance; large and light is one
    /// right-click away. Someone who used Zigzag before small became the start keeps the large names they had.
    private func settleSpaceNameStyle() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "LargeSpaceNames") == nil else { return }
        defaults.set(defaults.integer(forKey: "LaunchCount") > 0, forKey: "LargeSpaceNames")
    }

    /// What a restore asked for before restarting came to.
    private var restoreOutcome: UpdateBackup.RestoreOutcome = .notAsked
    /// History's file stayed busy after its first background retry: said once, so pages only in memory aren't a mystery.
    private var toldHistoryOnlyInMemory = false

    /// Said once, so data from a newer version in an older one, or a restore that only partly ran, isn't a mystery
    /// (#720, #837).
    private func tellRestore(_ outcome: UpdateBackup.RestoreOutcome) {
        guard let message = Self.restoreNote(outcome) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            Toast.show(message, symbol: "exclamationmark.triangle", duration: 12, closes: true, in: controller)
        }
    }

    /// What the launch toast says about a restore asked for before restarting; nothing when it went as asked.
    nonisolated static func restoreNote(_ outcome: UpdateBackup.RestoreOutcome) -> String? {
        switch outcome {
        case .notAsked, .restored: nil
        case .notRestored:
            String(localized: "Zigzag couldn’t put back your data from before the update, so your spaces, tabs and history are as you left them. Restore… in Settings › General can try again.",
                   comment: "Toast at launch when a restore asked for before restarting, like going back to the previous version, couldn't put the backup back.")
        case .partlyRestored:
            String(localized: "Zigzag could put back only part of your data from before the update. Restore… in Settings › General can try again.",
                   comment: "Toast at launch when a restore asked for before restarting put back some of the backup's files but not all of them.")
        }
    }

    /// Profiles.json couldn't be read and was set aside: said once, so spaces turning up on Default isn't a mystery.
    /// Settings › Profiles lists the data the other profiles left, to keep or erase.
    private func tellProfilesSetAside() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            Toast.show(String(localized: "Zigzag couldn’t read your profiles, so every space is on Default for now. The file was kept.", comment: "Toast at launch when the file listing the profiles couldn't be read and was set aside. Default is the first profile's name."),
                       symbol: "exclamationmark.triangle",
                       action: (String(localized: "Show Profiles", comment: "Button in the toast saying the profiles couldn't be read: opens Settings › Profiles."),
                                { [weak controller] in controller.map { SettingsPage.open(.profiles, in: $0) } }),
                       duration: 12, closes: true, in: controller)
        }
    }

    /// History's file stayed busy and its pages are only in memory: said once, and the pages are saved if it opens.
    private func tellHistoryOnlyInMemory() {
        guard !toldHistoryOnlyInMemory else { return }
        toldHistoryOnlyInMemory = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            Toast.show(String(localized: "Zigzag couldn’t open your saved history, so this session’s pages are only in memory. Zigzag keeps trying and saves them when the file is free.",
                              comment: "Toast when the history database stayed busy past the first retry, so pages visited now are kept only in memory."),
                       symbol: "exclamationmark.triangle", duration: 12, closes: true, in: controller)
        }
    }

    /// A saved file was written by a newer Zigzag, so this one left it as it is and started that part afresh.
    private func tellNewerData() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            Toast.show(String(localized: "Zigzag found saved data from a newer version, so it left it as it is. Update Zigzag to use it.",
                              comment: "Toast at launch when saved data was written by a newer Zigzag and was kept as it is."),
                       symbol: "exclamationmark.triangle", duration: 12, closes: true, in: controller)
        }
    }

    /// Bookmarks, downloads or rules that couldn't be read or were a newer Zigzag's: said once, so those lists
    /// starting empty isn't a mystery. The library's own toast comes first.
    private func tellStoreFilesIfKept() {
        guard !Library.shared.wasSetAside, !Library.shared.wasNewer, !Library.shared.profilesWereSetAside else { return }
        let statuses = [BookmarkStore.shared.fileStatus, DownloadManager.shared.fileStatus, DownloadRulesStore.shared.fileStatus]
        guard statuses.contains(.setAside) || statuses.contains(.newer) else { return }
        let text = statuses.contains(.newer)
            ? String(localized: "Zigzag found saved data from a newer version, so it left it as it is. Update Zigzag to use it.",
                     comment: "Toast at launch when saved data was written by a newer Zigzag and was kept as it is.")
            : String(localized: "Zigzag couldn’t read some of its saved data, so those lists start empty. The files were kept.",
                     comment: "Toast at launch when a bookmarks, downloads or download rules file couldn't be read and was set aside.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            Toast.show(text, symbol: "exclamationmark.triangle", duration: 12, closes: true, in: controller)
        }
    }

    /// Library.json couldn't be read and was set aside: said once, so an empty sidebar isn't a mystery. With a backup
    /// from before the last update, Settings › General can put it back.
    private func tellLibrarySetAside() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            let hasBackup = UpdateBackup.latestDate != nil
            let text = hasBackup
                ? String(localized: "Zigzag couldn’t read your spaces and pinned tabs, so it started afresh. The file was kept, and Settings › General can restore your backup.",
                         comment: "Toast at launch when the file with the spaces, pinned tabs and favorites couldn't be read and was set aside, and a backup from before the last update can be restored in Settings › General.")
                : String(localized: "Zigzag couldn’t read your spaces and pinned tabs, so it started afresh. The file was kept.",
                         comment: "Toast at launch when the file with the spaces, pinned tabs and favorites couldn't be read and was set aside.")
            let action: (title: String, run: () -> Void)? = hasBackup
                ? (String(localized: "Open Settings", comment: "Button in the toast saying the spaces couldn’t be read: opens Settings › General, where the backup from before the last update can be restored."),
                   { [weak controller] in if let controller { SettingsPage.open(.general, in: controller) } })
                : nil
            Toast.show(text, symbol: "exclamationmark.triangle", action: action, duration: 12, closes: true, in: controller)
        }
    }

    /// One quiet offer, on the second launch, never repeated: by then you know whether you like it here.
    private func offerDefaultBrowserOnce() {
        let defaults = UserDefaults.standard
        let launches = defaults.integer(forKey: "LaunchCount") + 1
        defaults.set(launches, forKey: "LaunchCount")
        guard launches >= 2, !defaults.bool(forKey: "DefaultBrowserOffered"), !DefaultBrowser.isDefault else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard let controller = WindowManager.shared.keyController else { return }
            defaults.set(true, forKey: "DefaultBrowserOffered")
            Toast.show(String(localized: "Open links in Zigzag?", comment: "Toast offering to make Zigzag the default browser."), symbol: "safari",
                       action: (String(localized: "Set as Default", comment: "Button in the toast offering to make Zigzag the default browser."),
                                { DefaultBrowser.make() }),
                       duration: 8, closes: true, in: controller)
        }
    }

    // MARK: App menu actions

    @objc func newWindow(_ sender: Any?) {
        // With every window closed, a new one brings back the one you closed, tabs and all.
        if WindowManager.shared.controllers.contains(where: { !$0.tabManager.isPrivate }) { WindowManager.shared.newWindow() } else { WindowManager.shared.reopen() }
    }
    @objc func newPrivateWindow(_ sender: Any?) { WindowManager.shared.newWindow(isPrivate: true) }
    /// The command bar on its own, for a quick look in Zigzag Mini that needn't become a tab. Again, it goes.
    @objc func newMiniWindow(_ sender: Any?) { MiniQuickOpen.toggle() }

    // With Passwords or Import in front, or no window open, these reach here rather than a browser window: that
    // window comes forward (or the closed one comes back) and does it, instead of the menu item being greyed out.
    @objc func newTab(_ sender: Any?) { frontBrowserWindow()?.commandBar.show(mode: .newTab) }
    @objc func openLocation(_ sender: Any?) {
        // Its own ⌘L puts away an address already being edited; from another window you come back to it.
        guard let controller = frontBrowserWindow(), !(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent) else { return }
        controller.openLocation(sender)
    }
    @objc func openDocument(_ sender: Any?) { frontBrowserWindow()?.openDocument(sender) }
    @objc func reopenClosedWindow(_ sender: Any?) { WindowManager.shared.reopenClosedWindow() }
    /// History › Reopen Last Session: the session a fresh start passed over (#433).
    @objc func reopenLastSession(_ sender: Any?) { WindowManager.shared.reopenLastSession() }
    /// The latest closed tab or window, as in Chrome; with no window open, that's usually the window.
    @objc func reopenClosedTab(_ sender: Any?) {
        WindowManager.shared.reopenLastClosed(from: WindowManager.shared.controllers.isEmpty ? nil : WindowManager.shared.keyController?.tabManager)
    }
    @objc func showHistory(_ sender: Any?) { frontBrowserWindow().map(HistoryPage.open) }
    @objc func showArchive(_ sender: Any?) { frontBrowserWindow().map(ArchivePage.open) }
    @objc func showBookmarks(_ sender: Any?) { frontBrowserWindow().map(BookmarksPage.open) }
    /// From any window, or none: the bar is the same in every one.
    @objc func toggleBookmarksBar(_ sender: Any?) { BookmarksBar.isShown.toggle() }
    /// From Zigzag Mini or with no window open too: in the browser window, which comes forward.
    @objc func showWhatsNew(_ sender: Any?) { frontBrowserWindow().map { WhatsNew.show(in: $0) } }

    @objc func sendFeedback(_ sender: Any?) { frontBrowserWindow().map(Feedback.show) }
    @objc func reportProblem(_ sender: Any?) {
        // Read before a window is brought forward for the sheet.
        let input = ProblemReport.inputNow
        frontBrowserWindow().map { ProblemReport.show(in: $0, input: input) }
    }

    @objc func startDebugRecording(_ sender: Any?) { DebugRecording.shared.start() }
    @objc func stopDebugRecording(_ sender: Any?) { DebugRecording.shared.stop() }

    /// The Dock's: the report written as things are now and shown in Finder, with no sheet to click (#993).
    @objc func showProblemReportInFinder(_ sender: Any?) {
        let input = ProblemReport.inputNow
        Task { await ProblemReport.saveAndReveal(input: input) }
    }
    /// Help › Zigzag on GitHub: the source, issues and releases, opened in a tab here.
    @objc func showSourceCode(_ sender: Any?) {
        WindowManager.shared.openFromZigzag(Feedback.repoURL)
    }

    /// ⌘W in a window without tabs (Passwords, Import) closes that window, as on any Mac.
    @objc func closeTab(_ sender: Any?) { NSApp.keyWindow?.performClose(sender) }

    private func frontBrowserWindow() -> BrowserWindowController? {
        if WindowManager.shared.controllers.isEmpty { WindowManager.shared.reopen() }
        // Onboarding in front: the window waits behind it. Left open behind a browser window, it doesn't stop ⌘Y or ⌘,.
        if WelcomeWindowController.shared?.window?.isKeyWindow == true { return nil }
        guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return nil }
        controller.window?.makeKeyAndOrderFront(nil)
        return controller
    }

    @objc func showAbout(_ sender: Any?) { AboutWindowController.show() }

    /// Window › Show AI Apps Window: brings the AI apps' background window on screen (Headless).
    @objc func showHeadlessWindow(_ sender: Any?) { Headless.showWindow() }

    /// Settings opens as a tab in the front window, as History does.
    @objc func showSettings(_ sender: Any?) { frontBrowserWindow().map { SettingsPage.open(in: $0) } }
    /// Help › Keyboard Shortcuts: every shortcut, where you can change them.
    @objc func showKeyboardShortcuts(_ sender: Any?) { frontBrowserWindow().map { SettingsPage.open(.shortcuts, in: $0) } }

    @objc func checkForUpdates(_ sender: Any?) {
        // The answer shows in a browser window; a ready update restarts at once instead.
        if !Updater.shared.readiness.canRestart { _ = frontBrowserWindow() }
        Updater.shared.checkForUpdates()
    }

    @objc func makeDefaultBrowser(_ sender: Any?) {
        DefaultBrowser.make { [weak self] cancelled in
            // macOS can leave the change unmade, as on a managed Mac. The item stays in the menu then, so say the Mac
            // didn't take it, and where the Mac keeps the setting instead. Saying no to its question needs no word.
            guard !cancelled, !DefaultBrowser.isDefault, let self, let controller = self.frontBrowserWindow() else { return }
            Toast.show(DefaultBrowser.notChanged, symbol: "exclamationmark.triangle", duration: 8, closes: true, in: controller)
        }
    }

    @objc func installCommandLineTool(_ sender: Any?) { frontBrowserWindow().map(CommandLineTool.offer(in:)) }

    @objc func importFromBrowser(_ sender: Any?) { ImportWindowController.show() }

    @objc func exportData(_ sender: Any?) { frontBrowserWindow().map { DataExport.show(in: $0) } }

    @objc func showPasswords(_ sender: Any?) { PasswordsWindowController.show() }

    /// Window › Keep on Top, for the window in front.
    @objc func toggleKeepOnTop(_ sender: Any?) {
        guard let window = KeepOnTop.frontWindow, KeepOnTop.applies(to: window) else { return }
        KeepOnTop.toggle(window)
    }
}

extension AppDelegate: NSMenuItemValidation {
    /// Reopen Closed Window is dimmed when there's nothing to bring back; Set as Default Browser hides once it is.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(reopenClosedWindow(_:)) { return WindowManager.shared.canReopenClosedWindow }
        // There when a fresh start is the setting, and dimmed once its session is back.
        if menuItem.action == #selector(reopenLastSession(_:)) {
            menuItem.isHidden = LaunchChoice.choice != .fresh
            // The kept session is read only where its item shows.
            return !menuItem.isHidden && WindowManager.shared.canReopenLastSession
        }
        // Only while AI apps work in the background.
        if menuItem.action == #selector(showHeadlessWindow(_:)) {
            menuItem.isHidden = !Headless.isActive
            return Headless.isActive
        }
        // Zigzag Mini names it Open in Zigzag while it's in front; anywhere else it's itself again.
        if menuItem.action == #selector(openDocument(_:)) { menuItem.title = BrowserWindowController.openFileTitle }
        // Shows Restart to Update while an update is ready.
        if menuItem.action == #selector(checkForUpdates(_:)) { menuItem.title = Updater.shared.menuTitle }
        if menuItem.action == #selector(startDebugRecording(_:)) || menuItem.action == #selector(stopDebugRecording(_:)) {
            AppDelegate.updateDebugRecordingItem(menuItem, isRecording: DebugRecording.shared.isRecording)
        }
        if menuItem.action == #selector(reopenClosedTab(_:)) {
            let manager = WindowManager.shared.controllers.isEmpty ? nil : (WindowManager.shared.keyController ?? WindowManager.shared.controllers.first)?.tabManager
            return WindowManager.shared.canReopenLastClosed(from: manager)
        }
        // Already your browser: nothing to offer, so it isn't there (as in Safari and Chrome).
        if menuItem.action == #selector(makeDefaultBrowser(_:)) { menuItem.isHidden = DefaultBrowser.isDefault; return true }
        if menuItem.action == #selector(closeTab(_:)) { return NSApp.keyWindow?.styleMask.contains(.closable) ?? false }
        if menuItem.action == #selector(toggleBookmarksBar(_:)) { menuItem.title = BookmarksBar.menuTitle(shown: BookmarksBar.isShown) }
        if menuItem.action == #selector(toggleKeepOnTop(_:)) {
            let window = KeepOnTop.frontWindow
            menuItem.state = window.map(KeepOnTop.isOn) == true ? .on : .off
            return KeepOnTop.applies(to: window)
        }
        return true
    }
}

/// One Zigzag per data folder: a lock on a file in it, held for as long as Zigzag runs. The system lets it
/// go when the process ends, crash or not.
enum SingleCopy {
    private static var lock: Int32 = -1

    static func claim() -> Bool {
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        let file = Paths.support.appendingPathComponent("Running.lock").path
        lock = open(file, O_RDWR | O_CREAT, 0o600)
        guard lock >= 0 else { return true }
        return flock(lock, LOCK_EX | LOCK_NB) == 0
    }

    private static var runningCopy: NSRunningApplication? {
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        return others.first { $0.processIdentifier != me }
    }

    /// Brings the copy already running to the front.
    private static func showRunningCopy() {
        guard !ZigzagApplication.staysBehind else { return }
        runningCopy?.activate()
    }

    private static var handoff: CopyHandoff?

    /// Gives the links and files this copy was opened with to the one already running, then quits.
    static func handOver() {
        let handoff = CopyHandoff(open: openInRunningCopy) { handedOver in
            // A link or a file brings the running copy forward on its own, as any link does.
            if !handedOver {
                Headless.tellRunningCopyYouOpened()
                showRunningCopy()
            }
            exit(0)
        }
        self.handoff = handoff
        handoff.start()
    }

    private static func openInRunningCopy(_ urls: [URL]) async -> Bool {
        guard let copy = runningCopy, let app = copy.bundleURL else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = !ZigzagApplication.staysBehind
        let opened = try? await NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration)
        // The same app opened twice: macOS may give them back to this one.
        return opened?.processIdentifier == copy.processIdentifier
    }
}

/// Takes the app delegate's place in a second copy: macOS says what an app was opened with only as it finishes
/// launching. Nothing of yours is read or saved here.
final class CopyHandoff: NSObject, NSApplicationDelegate {
    private var urls: [URL] = []
    private let wait: TimeInterval
    private let open: @MainActor ([URL]) async -> Bool
    private var done: (@MainActor (_ handedOver: Bool) -> Void)?

    /// `wait`: how long the running copy has to take them. `done` runs once.
    init(wait: TimeInterval = 5, open: @escaping @MainActor ([URL]) async -> Bool,
         done: @escaping @MainActor (_ handedOver: Bool) -> Void) {
        self.wait = wait
        self.open = open
        self.done = done
    }

    func start() {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        NSApp.delegate = self
    }

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue.flatMap(URL.init(string:)) else { return }
        urls.append(url)
    }

    func application(_ application: NSApplication, open urls: [URL]) { self.urls += urls }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !urls.isEmpty else { finish(false); return }
        Task { finish(await open(urls)) }
        Task {
            try? await Task.sleep(for: .seconds(wait))
            finish(false)
        }
    }

    private func finish(_ handedOver: Bool) {
        let done = done
        self.done = nil
        done?(handedOver)
    }
}
