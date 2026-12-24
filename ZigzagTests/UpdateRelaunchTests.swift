import Foundation
import Testing
@testable import Zigzag

/// An update's restart brings back exactly what was open, whatever a plain launch would have chosen.
struct UpdateRelaunchTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func mini(_ url: String = "https://example.com/") -> UpdateRelaunch.Mini {
        UpdateRelaunch.Mini(url: URL(string: url)!, title: "Example", spaceID: UUID(), frame: [100, 100, 500, 600],
                            keepOnTop: true, interactionState: Data([1, 2, 3]))
    }

    private let webApp = UpdateRelaunch.WebAppWindow(id: "0123456789abcdef", url: URL(string: "https://example.com/inbox")!,
                                                     interactionState: Data([4, 5, 6]))

    private func saved(browsers: Bool, minis: [UpdateRelaunch.Mini], webApps: [UpdateRelaunch.WebAppWindow]? = nil,
                       ago: TimeInterval = 5) -> UpdateRelaunch.Saved {
        UpdateRelaunch.Saved(at: now.addingTimeInterval(-ago), browserWindowsOpen: browsers, minis: minis, webApps: webApps)
    }

    /// The part of a page a Mini showed is saved with it, and a note from before it was says a whole page.
    @Test func aMinisSectionIsSavedWithIt() throws {
        var part = mini()
        part.section = .init(selector: "#score", size: CGSize(width: 300, height: 120), viewport: CGSize(width: 1280, height: 800), gutters: nil, zoom: 1.25)
        let data = try JSONEncoder().encode(part)
        #expect(try JSONDecoder().decode(UpdateRelaunch.Mini.self, from: data) == part)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["section"] = nil
        let whole = try JSONDecoder().decode(UpdateRelaunch.Mini.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(whole.section == nil && whole.url == part.url)
    }

    @Test func aPlainLaunchRestoresTheSession() {
        let plan = UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(plan == .init(restoresSession: true, sessionWaiting: false, restoresMinis: false))
    }

    @Test func aPlainLaunchForZigzagMiniOrAnAppLeavesTheWindowsWaiting() {
        #expect(UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: false, miniOnly: true, webAppOnly: false)
            == .init(restoresSession: false, sessionWaiting: true, restoresMinis: false))
        #expect(UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: false, miniOnly: false, webAppOnly: true)
            == .init(restoresSession: false, sessionWaiting: true, restoresMinis: false))
        #expect(UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: true, miniOnly: false, webAppOnly: false).restoresSession == false)
    }

    @Test func anUpdateRestartBringsBackWindowsAndMinis() {
        let plan = UpdateRelaunch.plan(relaunch: saved(browsers: true, minis: [mini()]), now: now, needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(plan == .init(restoresSession: true, sessionWaiting: false, restoresMinis: true))
    }

    @Test func anUpdateRestartRestoresTheSessionWhateverElseWouldDecide() {
        // Onboarding not marked done, or a link for Zigzag Mini arriving with the launch: the windows still come back.
        for (onboarding, miniOnly, webAppOnly) in [(true, false, false), (false, true, false), (false, false, true)] {
            let plan = UpdateRelaunch.plan(relaunch: saved(browsers: true, minis: []), now: now,
                                           needsOnboarding: onboarding, miniOnly: miniOnly, webAppOnly: webAppOnly)
            #expect(plan == .init(restoresSession: true, sessionWaiting: false, restoresMinis: false))
        }
    }

    @Test func onlyZigzagMiniOpenBringsBackOnlyZigzagMini() {
        let plan = UpdateRelaunch.plan(relaunch: saved(browsers: false, minis: [mini(), mini("https://example.org/")]), now: now,
                                       needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(plan == .init(restoresSession: false, sessionWaiting: true, restoresMinis: true))
    }

    @Test func installedAppsComeBackWithTheWindows() {
        let plan = UpdateRelaunch.plan(relaunch: saved(browsers: true, minis: [], webApps: [webApp]), now: now,
                                       needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(plan == .init(restoresSession: true, sessionWaiting: false, restoresMinis: false, restoresWebApps: true))
    }

    @Test func onlyAnInstalledAppOpenBringsBackOnlyThatApp() {
        let plan = UpdateRelaunch.plan(relaunch: saved(browsers: false, minis: [], webApps: [webApp]), now: now,
                                       needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(plan == .init(restoresSession: false, sessionWaiting: true, restoresMinis: false, restoresWebApps: true))
    }

    @Test func nothingOpenRestoresTheSessionAsAnyLaunch() {
        let plan = UpdateRelaunch.plan(relaunch: saved(browsers: false, minis: [], webApps: []), now: now, needsOnboarding: false,
                                       miniOnly: false, webAppOnly: false)
        #expect(plan == .init(restoresSession: true, sessionWaiting: false, restoresMinis: false))
    }

    @Test func anOldNoteIsNotThisRestart() {
        let plan = UpdateRelaunch.plan(relaunch: saved(browsers: false, minis: [mini()], webApps: [webApp], ago: UpdateRelaunch.freshFor + 1), now: now,
                                       needsOnboarding: false, miniOnly: true, webAppOnly: false)
        #expect(plan == .init(restoresSession: false, sessionWaiting: true, restoresMinis: false))
    }

    @Test func theNoteIsReadOnce() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("UpdateRelaunch-\(UUID().uuidString).json")
        let note = saved(browsers: true, minis: [mini()], webApps: [webApp])
        UpdateRelaunch.write(note, to: url)
        #expect(UpdateRelaunch.take(from: url) == note)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(UpdateRelaunch.take(from: url) == nil)
    }
}

/// Zigzag's own restart brings back exactly what was open, whatever On launch says; it's not a fresh start (#433).
@MainActor
struct RelaunchIgnoresLaunchChoiceTests {
    @Test func anUpdateRelaunchResumesEvenWithStartFresh() throws {
        let suite = "ZigzagRelaunchChoiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let shared = LaunchChoice.defaults
        LaunchChoice.defaults = defaults
        defer {
            LaunchChoice.defaults = shared
            defaults.removeScratchSuite(suite)
        }
        LaunchChoice.choice = .fresh
        let now = Date()
        let saved = UpdateRelaunch.Saved(at: now, browserWindowsOpen: true, minis: [])
        let plan = UpdateRelaunch.plan(relaunch: saved, now: now, needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(plan.restoresSession)
        // The launch's own rule: a relaunch keeps the session, so the setting doesn't turn it into a fresh start.
        #expect(UpdateRelaunch.resumes(plan: plan, relaunch: saved, choice: .fresh))
        #expect(!UpdateRelaunch.resumes(plan: UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: false,
                                                                  miniOnly: false, webAppOnly: false),
                                        relaunch: nil, choice: .fresh))
    }

    /// The note `restart` leaves for the next launch, with nothing restarted.
    private func note(_ restart: (@MainActor (URL) -> Void) -> Void) throws -> UpdateRelaunch.Saved {
        let confirmed = AppDelegate.quitConfirmed
        defer { AppDelegate.quitConfirmed = confirmed }
        _ = UpdateRelaunch.take()
        var restarts = 0
        restart { _ in restarts += 1 }
        #expect(restarts == 1)
        #expect(AppDelegate.quitConfirmed)
        return try #require(UpdateRelaunch.take())
    }

    /// A new language or a move to Applications restarts Zigzag with the note an update's restart leaves.
    @Test func aRestartForANewLanguageKeepsWhatWasOpenEvenWithStartFresh() throws {
        let manager = WindowManager.shared
        let was = manager.startingFresh
        defer { manager.startingFresh = was }
        manager.startingFresh = false
        let saved = try note { UpdateBackup.relaunch(restart: $0) }
        let plan = UpdateRelaunch.plan(relaunch: saved, now: Date(), needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(!UpdateRelaunch.startsFresh(plan: plan, relaunch: saved, choice: .fresh))
        #expect(UpdateRelaunch.keepsSignIns(plan: plan, relaunch: saved, choice: .fresh))
    }

    /// The restored windows show, even from a fresh start still unused or with only a Zigzag Mini open.
    @Test func aRestoresWindowsAlwaysShow() throws {
        let manager = WindowManager.shared
        let was = (manager.startingFresh, manager.sessionWaiting)
        defer { (manager.startingFresh, manager.sessionWaiting) = was }
        manager.startingFresh = true
        manager.sessionWaiting = true
        let saved = try note { UpdateBackup.relaunch(restoring: true, restart: $0) }
        #expect(saved.browserWindowsOpen)
        #expect(saved.startsFresh == false)
        let plan = UpdateRelaunch.plan(relaunch: saved, now: Date(), needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(UpdateRelaunch.resumes(plan: plan, relaunch: saved, choice: .fresh))
    }

    @Test func aRelaunchFromAnUnusedFreshStartStartsFreshAgain() {
        let now = Date()
        let saved = UpdateRelaunch.Saved(at: now, browserWindowsOpen: true, minis: [], startsFresh: true)
        let plan = UpdateRelaunch.plan(relaunch: saved, now: now, needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(UpdateRelaunch.startsFresh(plan: plan, relaunch: saved, choice: .fresh))
        #expect(!UpdateRelaunch.resumes(plan: plan, relaunch: saved, choice: .fresh))
        // Set to reopen meanwhile: the session comes back, as before.
        #expect(UpdateRelaunch.resumes(plan: plan, relaunch: saved, choice: .resume))
        #expect(!UpdateRelaunch.startsFresh(plan: plan, relaunch: saved, choice: .resume))
    }

    @Test func aNoteFromBeforeReadsAsNotFresh() throws {
        let data = Data(#"{"at":0,"browserWindowsOpen":true,"minis":[]}"#.utf8)
        let saved = try JSONDecoder().decode(UpdateRelaunch.Saved.self, from: data)
        #expect(saved.startsFresh == nil)
        #expect(saved.webApps == nil)
        let plan = UpdateRelaunch.Plan(restoresSession: true, sessionWaiting: false, restoresMinis: false)
        #expect(UpdateRelaunch.resumes(plan: plan, relaunch: saved, choice: .fresh))
    }

    @Test func aSessionLeftWaitingKeepsItsSignIns() {
        let now = Date()
        for (mini, webApp, background) in [(true, false, false), (false, true, false), (false, false, true)] {
            let plan = UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: false, miniOnly: mini, webAppOnly: webApp,
                                           backgroundOnly: background)
            #expect(!UpdateRelaunch.resumes(plan: plan, relaunch: nil, choice: .resume))
            #expect(UpdateRelaunch.keepsSignIns(plan: plan, relaunch: nil, choice: .resume))
            // A fresh start drops them, as it would with the session.
            #expect(!UpdateRelaunch.keepsSignIns(plan: plan, relaunch: nil, choice: .fresh))
        }
        let plain = UpdateRelaunch.plan(relaunch: nil, now: now, needsOnboarding: false, miniOnly: false, webAppOnly: false)
        #expect(UpdateRelaunch.keepsSignIns(plan: plain, relaunch: nil, choice: .resume))
        #expect(!UpdateRelaunch.keepsSignIns(plan: plain, relaunch: nil, choice: .fresh))
    }

    @Test func aLaunchForZigzagMiniStillStartsFresh() {
        let plan = UpdateRelaunch.plan(relaunch: nil, now: Date(), needsOnboarding: false, miniOnly: true, webAppOnly: false)
        #expect(plan.sessionWaiting)
        #expect(UpdateRelaunch.startsFresh(plan: plan, relaunch: nil, choice: .fresh))
        #expect(!UpdateRelaunch.startsFresh(plan: plan, relaunch: nil, choice: .resume))
        // Onboarding first: neither.
        let onboarding = UpdateRelaunch.plan(relaunch: nil, now: Date(), needsOnboarding: true, miniOnly: false, webAppOnly: false)
        #expect(!UpdateRelaunch.startsFresh(plan: onboarding, relaunch: nil, choice: .fresh))
    }

    @Test func anUnusedFreshStartNeverRestoresTheSessionItPassedOver() {
        let manager = WindowManager.shared
        let was = manager.startingFresh
        defer { manager.startingFresh = was }
        guard !manager.sessionWasUsed else { return }
        manager.startingFresh = true
        manager.sessionWaiting = true
        #expect(!manager.restoreSession())
        #expect(!manager.sessionWaiting)
    }
}

/// A fresh start keeps the session it passed over where saving the new one can't reach it, and the copy is made
/// once per run, from the session that launch found (#433).
@MainActor
struct LastSessionKeptTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZigzagLastSession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func session(tabIDs: [UUID], space: UUID) -> SessionState {
        SessionState(windows: [SessionState.WindowState(
            frame: [], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
            spaces: [SessionState.SpaceTabs(spaceID: space, tabs: tabIDs.map { id in
                SessionState.TabState(id: id, url: URL(string: "https://kept.example/\(id)"), title: "Kept",
                                      lastActivated: Date(), createdAt: Date())
            }, selectedTabID: tabIDs.first)],
            bookmarkTabs: [])])
    }

    @Test func aFreshStartKeepsTheSessionItPassedOver() throws {
        let manager = WindowManager.shared
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = root.appendingPathComponent("Session.json")
        let kept = root.appendingPathComponent("SessionBeforeFreshStart.json")
        let tabStates = root.appendingPathComponent("TabState", isDirectory: true)
        let keptTabStates = root.appendingPathComponent("TabStateBeforeFreshStart", isDirectory: true)
        try FileManager.default.createDirectory(at: tabStates, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: keptTabStates, withIntermediateDirectories: true)
        manager.forgetKeptSessionForTesting()
        // Nothing saved: nothing to keep, and nothing to reopen.
        #expect(!manager.hasSessionToReopen(at: kept))
        let space = Library.shared.spaces[0].id
        let state = session(tabIDs: [UUID()], space: space)
        guard JSONStore.save(state, to: saved) else { return }
        manager.keepSessionForReopening(session: saved, kept: kept, tabStates: tabStates, keptTabStates: keptTabStates)
        // The copy is the session that was there, byte for byte.
        #expect(try Data(contentsOf: kept) == (try Data(contentsOf: saved)))
        #expect(manager.hasSessionToReopen(at: kept))
    }

    @Test func anEmptySessionNeverReplacesTheKeptOne() throws {
        let manager = WindowManager.shared
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = root.appendingPathComponent("Session.json")
        let kept = root.appendingPathComponent("SessionBeforeFreshStart.json")
        let tabStates = root.appendingPathComponent("TabState", isDirectory: true)
        let keptTabStates = root.appendingPathComponent("TabStateBeforeFreshStart", isDirectory: true)
        try FileManager.default.createDirectory(at: tabStates, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: keptTabStates, withIntermediateDirectories: true)
        let space = Library.shared.spaces[0].id
        let good = session(tabIDs: [UUID()], space: space)
        let empty = session(tabIDs: [], space: space)
        guard JSONStore.save(good, to: kept), JSONStore.save(empty, to: saved) else { return }
        manager.forgetKeptSessionForTesting()
        manager.keepSessionForReopening(session: saved, kept: kept, tabStates: tabStates, keptTabStates: keptTabStates)
        #expect(try JSONStore.load(SessionState.self, from: kept)?.windows.first?.spaces.first?.tabs.count == 1)
        #expect(manager.hasSessionToReopen(at: kept))
    }

    @Test func theKeptSessionKeepsItsBackAndForwardFiles() throws {
        let manager = WindowManager.shared
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = root.appendingPathComponent("Session.json")
        let kept = root.appendingPathComponent("SessionBeforeFreshStart.json")
        let tabStates = root.appendingPathComponent("TabState", isDirectory: true)
        let keptTabStates = root.appendingPathComponent("TabStateBeforeFreshStart", isDirectory: true)
        try FileManager.default.createDirectory(at: tabStates, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: keptTabStates, withIntermediateDirectories: true)
        let id = UUID()
        let history = Data([9, 8, 7])
        try history.write(to: tabStates.appendingPathComponent(id.uuidString))
        let state = session(tabIDs: [id], space: Library.shared.spaces[0].id)
        guard JSONStore.save(state, to: saved) else { return }
        manager.forgetKeptSessionForTesting()
        manager.keepSessionForReopening(session: saved, kept: kept, tabStates: tabStates, keptTabStates: keptTabStates)
        #expect(try Data(contentsOf: keptTabStates.appendingPathComponent(id.uuidString)) == history)
        // The fresh session's save removes the old tab's file; reopening puts the kept one back.
        try FileManager.default.removeItem(at: tabStates.appendingPathComponent(id.uuidString))
        WindowManager.restoreKeptTabStates(of: state, from: keptTabStates, to: tabStates)
        #expect(try Data(contentsOf: tabStates.appendingPathComponent(id.uuidString)) == history)
    }

    @Test func reopeningKeepsALiveTabsCurrentHistory() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let tabStates = root.appendingPathComponent("TabState", isDirectory: true)
        let keptTabStates = root.appendingPathComponent("TabStateBeforeFreshStart", isDirectory: true)
        try FileManager.default.createDirectory(at: tabStates, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: keptTabStates, withIntermediateDirectories: true)
        let id = UUID()
        let live = Data([4, 5, 6])
        try Data([1, 2, 3]).write(to: keptTabStates.appendingPathComponent(id.uuidString))
        try live.write(to: tabStates.appendingPathComponent(id.uuidString))
        let state = session(tabIDs: [id], space: Library.shared.spaces[0].id)
        WindowManager.restoreKeptTabStates(of: state, from: keptTabStates, to: tabStates)
        #expect(try Data(contentsOf: tabStates.appendingPathComponent(id.uuidString)) == live)
    }

    @Test func aKeptSessionWithNoTabsIsNotReopenable() throws {
        let manager = WindowManager.shared
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let kept = root.appendingPathComponent("SessionBeforeFreshStart.json")
        let space = Library.shared.spaces[0].id
        guard JSONStore.save(session(tabIDs: [], space: space), to: kept) else { return }
        #expect(!manager.hasSessionToReopen(at: kept))
    }
}

/// Reopen Last Session brings back only the kept windows not open again, never a tab that's already open (#433).
@MainActor
struct ReopenLastSessionTests {
    private let space = UUID()

    private func window(_ ids: [UUID]) -> SessionState.WindowState {
        SessionState.WindowState(
            frame: [], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
            spaces: [SessionState.SpaceTabs(spaceID: space, tabs: ids.map { id in
                SessionState.TabState(id: id, url: URL(string: "https://kept.example/\(id)"), title: "Kept",
                                      lastActivated: Date(), createdAt: Date())
            }, selectedTabID: ids.first)],
            bookmarkTabs: [])
    }

    private func tabIDs(_ windows: [SessionState.WindowState]) -> [UUID] { windows.flatMap { $0.spaces.flatMap { $0.tabs.map(\.id) } } }

    @Test func sharedTabsWindowsAreBackWithTheWindowHoldingTheTabs() {
        let a = UUID(), b = UUID()
        let saved = SessionState(windows: [window([a, b]), window([]), window([])])
        #expect(WindowManager.windowsToReopen(saved, open: [], shares: true).count == 3)
        #expect(WindowManager.windowsToReopen(saved, open: [a], shares: true).isEmpty)
    }

    @Test func onlyWindowsNotOpenAgainComeBack() {
        let a = UUID(), b = UUID(), c = UUID()
        let saved = SessionState(windows: [window([a]), window([b, c])])
        #expect(WindowManager.windowsToReopen(saved, open: [], shares: false).count == 2)
        // One reopened window closed again: only it comes back, the open one isn't made twice.
        let again = WindowManager.windowsToReopen(saved, open: [b, c], shares: false)
        #expect(tabIDs(again) == [a])
        #expect(WindowManager.windowsToReopen(saved, open: [a, b], shares: false).isEmpty)
    }

    @Test func aSessionWithNoTabsHasNothingToReopen() {
        let saved = SessionState(windows: [window([]), window([])])
        #expect(WindowManager.windowsToReopen(saved, open: [], shares: true).isEmpty)
        #expect(WindowManager.windowsToReopen(saved, open: [], shares: false).isEmpty)
    }
}

/// What makes a fresh start count as used (#433): only a page in a browser window, never a private window, Zigzag
/// Mini, or one of Zigzag's own pages such as Settings.
@MainActor
struct SessionUseTests {
    @Test func onlyABrowserPageCountsAsBrowsing() {
        let page = URL(string: "https://example.com/")!
        #expect(Tab.countsAsBrowsingForSession(isPrivate: false, isInBrowserWindow: true, url: page))
        #expect(!Tab.countsAsBrowsingForSession(isPrivate: true, isInBrowserWindow: true, url: page))
        #expect(!Tab.countsAsBrowsingForSession(isPrivate: false, isInBrowserWindow: false, url: page))
        #expect(!Tab.countsAsBrowsingForSession(isPrivate: false, isInBrowserWindow: true, url: URL(string: "zigzag://settings")!))
    }
}

/// Settings › General › On launch (#433): reopening by default, and remembering the choice.
@MainActor
struct LaunchChoiceTests {
    @Test func launchesReopenTheSessionUnlessToldOtherwise() throws {
        let suite = "ZigzagLaunchChoiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let shared = LaunchChoice.defaults
        LaunchChoice.defaults = defaults
        defer {
            LaunchChoice.defaults = shared
            defaults.removeScratchSuite(suite)
        }
        #expect(LaunchChoice.choice == .resume)
        LaunchChoice.choice = .fresh
        #expect(LaunchChoice.choice == .fresh)
        // Nothing written, or written by something else: back to reopening.
        defaults.set("nonsense", forKey: LaunchChoice.key)
        #expect(LaunchChoice.choice == .resume)
    }
}
