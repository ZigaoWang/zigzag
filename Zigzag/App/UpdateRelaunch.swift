import AppKit

/// Zigzag restarting itself (for an update, a new language, a restore, or its move to Applications) puts back exactly
/// what was open: every browser window with its spaces, tabs and splits (the saved session, written before it quits),
/// and the Zigzag Mini windows and installed apps, which a plain quit lets go. What was open is noted in a file the next
/// launch reads once and removes.
enum UpdateRelaunch {
    /// A Zigzag Mini window, as it was.
    nonisolated struct Mini: Codable, Equatable, Sendable {
        var url: URL
        var title: String
        var spaceID: UUID
        var frame: [Double]
        /// The displays the window was on, each as its frame.
        var displays: [[Double]]? = nil
        var keepOnTop: Bool
        /// Its back/forward list and place on the page.
        var interactionState: Data?
        /// The part of the page it was showing; nil for a whole page.
        var section: Section? = nil

        /// As `MiniSection` has it, and the zoom the whole page had.
        nonisolated struct Section: Codable, Equatable, Sendable {
            var selector: String
            var size: CGSize
            var viewport: CGSize?
            var gutters: CGSize?
            var zoom: CGFloat?
        }
    }

    /// An installed app's window, on the page it had. Its place on screen is remembered with the app.
    nonisolated struct WebAppWindow: Codable, Equatable, Sendable {
        var id: String
        var url: URL
        /// Its back/forward list and place on the page.
        var interactionState: Data?
    }

    nonisolated struct Saved: Codable, Equatable, Sendable {
        var at: Date
        /// Browser windows were showing; false when only Zigzag Mini or an installed app was, or no window at all.
        var browserWindowsOpen: Bool
        var minis: [Mini]
        /// A fresh start nothing was done in yet: the relaunch starts fresh again (#433).
        var startsFresh: Bool? = nil
        /// Nil in a note from a version that didn't bring them back.
        var webApps: [WebAppWindow]? = nil
    }

    /// What launch brings back.
    nonisolated struct Plan: Equatable, Sendable {
        var restoresSession: Bool
        /// The saved browser windows stay waiting until something asks for one (`WindowManager.sessionWaiting`).
        var sessionWaiting: Bool
        var restoresMinis: Bool
        var restoresWebApps = false
    }

    /// Whether this launch brings the session back: Zigzag's own restart always does, since it puts exactly what was
    /// open back; any other launch follows Settings › General › On launch (#433).
    nonisolated static func resumes(plan: Plan, relaunch: Saved?, choice: LaunchChoice) -> Bool {
        plan.restoresSession && !startsFresh(plan: plan, relaunch: relaunch, choice: choice)
    }

    /// Whether the last session's sign-ins (session cookies, kept sessionStorage) come back: with the session, or
    /// waiting with it for a browser window; dropped on a fresh start.
    nonisolated static func keepsSignIns(plan: Plan, relaunch: Saved?, choice: LaunchChoice) -> Bool {
        resumes(plan: plan, relaunch: relaunch, choice: choice)
            || (plan.sessionWaiting && !startsFresh(plan: plan, relaunch: relaunch, choice: choice))
    }

    /// Whether this launch is a fresh start, the saved windows waiting for a Zigzag Mini link included. Zigzag's own
    /// restart is one only when the fresh start it interrupted was still unused.
    nonisolated static func startsFresh(plan: Plan, relaunch: Saved?, choice: LaunchChoice) -> Bool {
        guard choice == .fresh, plan.restoresSession || plan.sessionWaiting else { return false }
        return relaunch.map { $0.startsFresh == true } ?? true
    }

    /// A note older than this isn't from the restart that's launching now (an update that never came back up).
    nonisolated static let freshFor: TimeInterval = 30 * 60

    nonisolated static var file: URL { Paths.file("UpdateRelaunch.json") }

    /// The launch's choice. After Zigzag's own restart: what was open, whatever else would decide (onboarding not marked
    /// done, a link for Zigzag Mini). Otherwise the usual: the session, unless onboarding comes first or
    /// Zigzag opened for Zigzag Mini, an installed site, or AI apps in the background (`backgroundOnly`) alone.
    nonisolated static func plan(relaunch: Saved?, now: Date, needsOnboarding: Bool, miniOnly: Bool, webAppOnly: Bool,
                                 backgroundOnly: Bool = false) -> Plan {
        if let relaunch, case let age = now.timeIntervalSince(relaunch.at), age > -60, age < freshFor {
            let minis = !relaunch.minis.isEmpty, webApps = relaunch.webApps?.isEmpty == false
            // Nothing open at all (every window closed): the browser windows, as any launch.
            let browsers = relaunch.browserWindowsOpen || !(minis || webApps)
            return Plan(restoresSession: browsers, sessionWaiting: !browsers, restoresMinis: minis, restoresWebApps: webApps)
        }
        let waiting = miniOnly || webAppOnly || backgroundOnly
        return Plan(restoresSession: !needsOnboarding && !waiting, sessionWaiting: waiting, restoresMinis: false)
    }

    /// Zigzag is about to quit and open again: what's open is written down now, the session on disk before the quit
    /// goes on, and the quit isn't asked about. `restoring`: a backup is put back first, and its windows always show.
    static func prepare(restoring: Bool = false) {
        AppDelegate.quitConfirmed = true
        let manager = WindowManager.shared
        let browsers = !manager.sessionWaiting && manager.controllers.contains { !$0.tabManager.isPrivate }
        write(Saved(at: Date(), browserWindowsOpen: browsers || restoring, minis: MiniWindowController.all.compactMap(\.savedForRelaunch),
                    startsFresh: manager.freshStartUnused && !restoring, webApps: WebAppWindowController.all.map(\.savedForRelaunch)))
        manager.saveNow(synchronously: true)
    }

    nonisolated static func write(_ saved: Saved, to url: URL = file) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// The note from the restart, read once: it's removed as it's read.
    nonisolated static func take(from url: URL = file) -> Saved? {
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }
}
