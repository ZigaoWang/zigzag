import AppKit

/// Help › Report a Problem: a plain text report to go with an email or a GitHub issue, so a bug arrives with what's needed to find it.
/// It holds which Zigzag, macOS and Mac, how much is open, a few settings, the extensions, what went wrong lately and
/// on which sites (`Diagnostics`, and the sites held near 60 fps since Zigzag opened), crash and freeze reports
/// (`CrashReports`), and what sync with iCloud did lately (`SyncLog`). Never a page's address, a tab, history or
/// anything you typed. It's written to a file you can read first, and goes nowhere until you send it.
@MainActor
enum ProblemReport {
    nonisolated static let file = CrashReports.folder.appendingPathComponent("Zigzag Problem Report.txt")

    /// The sheet: email the report, copy the address for any mail app, open an issue on GitHub, or show the report in
    /// Finder to drag in. Copy and Show Report keep it open; Email and GitHub go on from it.
    /// `input`: read before anything was brought forward for it; now, when nil.
    static func show(in controller: BrowserWindowController, input: InputState? = nil) {
        // Read before the sheet takes the keyboard.
        let input = input ?? inputNow
        weak var sheet: FormSheet?
        let email = ReportChannelRow(symbol: "envelope", title: String(localized: "Email Report", comment: "Button of the Report a Problem sheet."),
                                     detail: String(localized: "Opens your mail app with the report attached.",
                                                    comment: "A row of the Report a Problem sheet, beside the Email Report button."),
                                     trailing: "arrow.up.right")
        let address = ReportChannelRow(symbol: "at", title: String(localized: "Copy Address", comment: "Button in the Open on Your Phone sheet of the developer tools: copies the page's address for a phone."),
                                       detail: Feedback.address, trailing: "doc.on.doc")
        address.setAccessibilityHelp(String(localized: "Mail opens somewhere else? Paste the address into any mail app.",
                                            comment: "A row of the Report a Problem sheet, under the support email address, beside its Copy button."))
        let github = ReportChannelRow(symbol: "exclamationmark.bubble",
                                      title: String(localized: "Report on GitHub", comment: "Button of the Report a Problem sheet: opens a new issue on GitHub. GitHub is a product name."),
                                      detail: String(localized: "Opens a new public issue in a tab.",
                                                     comment: "A row of the Report a Problem sheet, beside the Report on GitHub button."),
                                      trailing: "arrow.up.right")
        let file = ReportChannelRow(symbol: "doc.text",
                                    title: String(localized: "Show Report in Finder", comment: "Row of the Report a Problem sheet: shows the report file in Finder, to read it or drag it into an email."),
                                    detail: String(localized: "Read it first, or drag it into an email or a GitHub issue.",
                                                   comment: "A row of the Report a Problem sheet, beside the Show Report button."),
                                    trailing: "arrow.up.right")
        let recordingRow = debugRecordingRow(DebugRecording.latest())
        let note = FormSheet.Row.note(String(localized: "You can drag the report, a debug recording, a screenshot or a video (.mov or .mp4) into the email or the GitHub page.",
                                             comment: "Last line of the Report a Problem sheet."))
        email.onClick = { _ in
            withReport(in: controller, input: input) { report in
                let inBrowser = mailOpensInBrowser
                self.email(report, inBrowser: inBrowser, in: controller)
                // Webmail in another browser: the sheet stays, with the address to copy into any mail app.
                if !inBrowser { sheet?.close() }
            }
        }
        address.onClick = { [weak address] _ in
            copyAddress()
            address?.showCopied()
        }
        github.onClick = { _ in
            sheet?.close()
            WindowManager.shared.openFromZigzag(issueURL)
        }
        file.onClick = { _ in
            withReport(in: controller, input: input) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
        }
        let list = ReportChannelList([email, address, github, file] + [recordingRow].compactMap { $0 })
        sheet = FormSheet.show(in: controller.root.overlay, title: String(localized: "Report a Problem", comment: "Title of the Report a Problem sheet."),
                               message: String(localized: "The report has Zigzag’s version, your Mac’s model and what went wrong lately, naming a few sites involved. Never your tabs, history or full page addresses.",
                                               comment: "Message of the Report a Problem sheet, at most two lines: what the report holds and what it never does."),
                               rows: [FormSheet.Row(label: nil, view: list, height: 0), note],
                               confirmTitle: String(localized: "Done", comment: "Button that closes the Report a Problem sheet."),
                               showsCancel: false, width: Tokens.Dialog.wideWidth) { _ in }
    }

    /// Writes the report, saying so if it takes more than a moment, then hands it on.
    private static func withReport(in controller: BrowserWindowController, input: InputState,
                                   _ then: @escaping @MainActor (URL) -> Void) {
        Task { @MainActor in
            // Written away from the window, so it never stops; anything slower than a moment says it's working.
            let notice = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { Toast.working(String(localized: "Writing report…", comment: "Toast while the problem report is written."), in: controller) }
            }
            let report = await write(input: input)
            notice.cancel()
            Toast.hide(in: controller)
            guard let report else {
                Toast.show(String(localized: "Couldn’t write the report", comment: "Toast when the problem report can't be written."), symbol: "exclamationmark.triangle",
                           duration: 3, in: controller)
                return
            }
            then(report)
        }
    }

    /// The support address on the clipboard, for any mail app.
    static func copyAddress(to board: NSPasteboard = .general) {
        Clipboard.copy(Feedback.address, concealed: false, to: board)
    }

    /// A new issue on GitHub from the bug report form, with only Zigzag's version, macOS's and the Mac's model filled
    /// in: the address bar and GitHub see it, so never anything from the report itself.
    static var issueURL: URL {
        issueURL(version: Feedback.version, macOS: Feedback.macOS, model: systemValue("hw.model") ?? "unknown")
    }

    static func issueURL(version: String, macOS: String, model: String) -> URL {
        var parts = URLComponents(string: "https://github.com/ZigaoWang/zigzag/issues/new")!
        parts.queryItems = [URLQueryItem(name: "template", value: "bug_report.yml"),
                            URLQueryItem(name: "title", value: "Zigzag problem report"),
                            URLQueryItem(name: "zigzag-version", value: version),
                            URLQueryItem(name: "macos-version", value: macOS),
                            URLQueryItem(name: "diagnostics", value: "Mac: \(model)")]
        return parts.url!
    }

    /// Whether mailto: links open in a web browser (webmail) rather than a mail app: no attachments there, and it may
    /// be another browser altogether.
    static var mailOpensInBrowser: Bool {
        let workspace = NSWorkspace.shared
        guard let mail = URL(string: "mailto:a@example.com"), let web = URL(string: "https://example.com") else { return false }
        return isBrowser(workspace.urlForApplication(toOpen: mail), browsers: workspace.urlsForApplications(toOpen: web))
    }

    /// A mail handler is a browser when it also opens web pages.
    static func isBrowser(_ handler: URL?, browsers: [URL]) -> Bool {
        guard let handler else { return false }
        return browsers.contains { $0.standardizedFileURL == handler.standardizedFileURL }
    }

    /// A new message in your mail app with the report attached, and the crash reports' own files with it. Without a
    /// mail app that takes attachments (webmail in a browser), a plain email opens and the report is shown in Finder,
    /// to drag in.
    private static func email(_ report: URL, inBrowser: Bool, in controller: BrowserWindowController) {
        let attachments = emailAttachments(report: report)
        // The question is for the person writing; the report itself stays in English, for the developer.
        let body = String(localized: "What happened, and what were you doing just before?", comment: "First line of the problem report email, for the person to answer.")
            + "\n\n\n" + Feedback.versions
        if !inBrowser, let mail = NSSharingService(named: .composeEmail) {
            mail.recipients = [Feedback.address]
            mail.subject = "Zigzag problem report"
            let items: [Any] = [body] + attachments
            if mail.canPerform(withItems: items) { mail.perform(withItems: items); return }
        }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = Feedback.address
        parts.queryItems = [URLQueryItem(name: "subject", value: "Zigzag problem report"), URLQueryItem(name: "body", value: body)]
        if let url = parts.url { NSWorkspace.shared.open(url) }
        NSWorkspace.shared.activateFileViewerSelecting(attachments)
        Toast.show(String(localized: "Attach the report from Finder to your email", comment: "Toast after the problem report email opens; the report is shown in Finder."),
                   symbol: "paperclip", duration: 6, in: controller)
    }

    /// From the Dock, for when the window doesn't answer (#993): written with `input` and shown in Finder, no sheet.
    @discardableResult
    static func saveAndReveal(input: InputState,
                              reveal: @escaping @MainActor ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }) async -> URL? {
        guard let report = await write(input: input) else { AlertSound.beep(); return nil }
        reveal([report])
        return report
    }

    /// Writes the report and returns where, or nil if it couldn't be saved. What's open is read here, the rest
    /// (the crash reports on disk, the file itself) away from the main thread.
    static func write(input: InputState? = nil) async -> URL? {
        let summary = openNow + inputLines(input ?? inputNow).joined(separator: "\n") + "\n"
        let sync = ICloudSync.shared.report
        let destination = file
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            try? FileManager.default.createDirectory(at: CrashReports.folder, withIntermediateDirectories: true)
            // The events on disk match the report.
            Diagnostics.saveNow()
            let text = summary + debugRecordingMetadata() + recent + crashes + freezes + extensionLog + passwordsLog + sync
            return (try? Data(text.utf8).write(to: destination, options: .atomic)) == nil ? nil : destination
        }.value
    }

    /// Clearing history: a report written since then goes too, as it names the sites you were on.
    nonisolated static func forget(since date: Date?, at report: URL = file) {
        guard let written = (try? FileManager.default.attributesOfItem(atPath: report.path))?[.modificationDate] as? Date else { return }
        if date.map({ written >= $0 }) ?? true { try? FileManager.default.removeItem(at: report) }
    }

    /// Everything but the crash reports: versions, the Mac, what's open and the settings that matter.
    static var openNow: String {
        var lines = ["Zigzag problem report", "Written \(Date().formatted(date: .abbreviated, time: .standard))", ""]
        lines.append(Feedback.versions.trimmingCharacters(in: .whitespacesAndNewlines))
        lines.append("Mac: \(systemValue("hw.model") ?? "unknown"), \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB memory, \(ProcessInfo.processInfo.activeProcessorCount) cores")
        lines.append(displays(NSScreen.screens.map(\.maximumFramesPerSecond), everyPageNear60: FeatureFlags.pagesStartNear60FPS))
        lines.append("Zigzag running for \(Duration.seconds(ProcessInfo.processInfo.systemUptime - launchUptime).formatted(.units(allowed: [.hours, .minutes], width: .wide)))")

        let controllers = WindowManager.shared.controllers
        let tabs = WindowManager.shared.openTabs
        lines += ["", "Open now"]
        func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }
        lines.append("\(count(controllers.count, "window")) (\(controllers.filter(\.tabManager.isPrivate).count) private), \(count(Library.shared.spaces.count, "space"))")
        lines.append("\(count(tabs.count, "tab")), \(tabs.filter { !$0.isSuspended }.count) loaded")

        lines += ["", "Settings"]
        lines.append("Ad blocking \(ContentBlocker.isEnabled ? "on" : "off")")
        let filters = AdEngine.shared.status
        lines.append("Ad filter lists: " + (filters.ready ? "\(filters.filters) filters, checked \(AdEngine.shared.listsChecked?.formatted(date: .abbreviated, time: .shortened) ?? "never")" : "not downloaded yet"))
        lines.append("Reduce motion \(Tokens.Motion.reduceMotion ? "on" : "off")")
        lines += signInSettings(launch: LaunchChoice.choice, clearing: KeptCookies.profilesClearingOnQuit().map { KeptCookies.sites(in: $0.id) })
        lines += scrollSettings(dark: DarkPages.mode, bar: BrowserRootView.addressBarPlace, swipes: SwipeNavigator.isOn, held: FramePacing.held,
                                since: Date().addingTimeInterval(launchUptime - ProcessInfo.processInfo.systemUptime))
        lines.append("Smooth scrolling with a mouse wheel \(WheelGlide.isOn ? "on" : "off")")
        lines.append("Mac proxy settings: \(ProxyCheck.summary)")
        if let proxy = Profiles.shared.default.startedExtensions?.bridge.proxy.summary { lines.append("Extension proxy: \(proxy)") }
        lines.append("Proxy setting: \(ProfileProxy.report(profiles: Profiles.shared.all.filter { !$0.isHeadless }.map(\.id)))")
        lines.append("Secure DNS: \(ProfileProxy.secureDNSReport(profiles: Profiles.shared.all.filter { !$0.isHeadless }.map(\.id)))")

        lines += ["", "Space swipes"]
        lines += swipeLines(controllers.map(\.spaceSwipeStatus))

        lines += ["", "Extensions"]
        let profile = Profiles.shared.default
        let ids = profile.installs.installedIDs
        if ids.isEmpty { lines.append("None") }
        for id in ids {
            let name = profile.extensions.context(for: id)?.webExtension.displayName ?? id
            let version = ExtensionStore.package(id)?.version ?? "?"
            lines.append("\(name) \(version), \(profile.installs.isEnabled(id) ? "on" : "off")")
        }

        return lines.joined(separator: "\n") + "\n"
    }

    /// One window's space swipe (#775): what a scroll over the sidebar has to get past, and where the swipe stands.
    /// Times are seconds ago; nil is never.
    nonisolated struct SpaceSwipeStatus: Equatable {
        var state: String
        var lastScroll: TimeInterval?
        var landing = false
        var handOff = false
        var listDragging = false
        /// The finger swipe on a touch screen; nil without one.
        var fingerSwipe: Bool?
        var sidebarShown = true
        var deskShown = false
        /// What's under the pointer in the sidebar's middle when it isn't the sidebar.
        var coveredBy: String?
        var lastSwitch: TimeInterval?
        /// The front page's back and forward swipe.
        var pageSwipe: String?
    }

    /// A line per window, so a report shows why swipes between spaces stopped.
    static func swipeLines(_ windows: [SpaceSwipeStatus]) -> [String] {
        guard !windows.isEmpty else { return ["No windows"] }
        func ago(_ seconds: TimeInterval?) -> String {
            guard let seconds else { return "never" }
            return seconds < 120 ? "\(Int(seconds)) s ago" : "\(Int(seconds / 60)) min ago"
        }
        return windows.enumerated().map { index, w in
            var parts = ["sidebar \(w.sidebarShown ? "shown" : "hidden")", "swipe \(w.state)"]
            if w.landing { parts.append("landing") }
            if w.handOff { parts.append("handing off") }
            if w.listDragging { parts.append("list dragging") }
            if w.fingerSwipe == false { parts.append("finger swipe off") }
            if w.deskShown { parts.append("desk shown") }
            if let covered = w.coveredBy { parts.append("covered by \(covered)") }
            parts.append("last sidebar scroll \(ago(w.lastScroll))")
            parts.append("last switch by swipe \(ago(w.lastSwitch))")
            if let page = w.pageSwipe { parts.append("page swipe \(page)") }
            return "Window \(index + 1): " + parts.joined(separator: ", ")
        }
    }

    /// Each display's highest refresh rate, which pages draw at unless held near 60 fps (#687).
    static func displays(_ rates: [Int], everyPageNear60: Bool) -> String {
        let shown = rates.isEmpty ? "none" : rates.map { "\($0) Hz" }.joined(separator: ", ")
        return "Displays: \(shown)" + (everyPageNear60 ? ", every page held near 60 fps by Feature Flags" : "")
    }

    /// The settings that decide whether sign-ins outlast a quit (#502): what comes back at launch, and the profiles
    /// that clear cookies on quit with the sites each keeps.
    static func signInSettings(launch: LaunchChoice, clearing: [Set<String>]) -> [String] {
        let onLaunch = "On launch: " + (launch == .resume ? "continue where you left off" : "open a new window")
        guard !clearing.isEmpty else { return [onLaunch, "Cookies cleared on quit: off"] }
        let sites = Set(clearing.flatMap { $0 }).sorted()
        let named = sites.isEmpty ? "no sites kept" : "keeping " + sites.prefix(20).joined(separator: ", ") + (sites.count > 20 ? " and \(sites.count - 20) more" : "")
        return [onLaunch, "Cookies cleared on quit: on, \(named)"]
    }

    /// The settings that change how pages scroll and draw: dark pages, where the address bar is, swiping, and how many
    /// sites are held near 60 fps, naming only those held `since` Zigzag opened, newest first, each with why.
    static func scrollSettings(dark: DarkPages.Mode, bar: AddressBarPlace, swipes: Bool, held: FramePacing.HeldSites, since: Date) -> [String] {
        let place = switch bar {
        case .off: "in the sidebar"
        case .autohide: "above the page, Autohide"
        case .always: "above the page"
        }
        let sites = held.sites.filter { held.contains($0.key) }
        let lately = sites.filter { $0.value >= since }.sorted { $0.value > $1.value }.map { site, _ in
            switch held.reason(site) {
            case .scrolling: "\(site) (scrolling)"
            case .input: "\(site) (after clicks and keys)"
            case .answers: "\(site) (answering clicks late)"
            case nil: site
            }
        }
        let named = lately.prefix(20).joined(separator: ", ") + (lately.count > 20 ? " and \(lately.count - 20) more" : "")
        let count = "\(sites.count) site\(sites.count == 1 ? "" : "s")"
        return ["Dark pages \(dark.rawValue)", "Address bar \(place)", "Swipe between pages \(swipes ? "on" : "off")",
                "Held near 60 fps: \(sites.isEmpty ? "none" : lately.isEmpty ? count : "\(count), since Zigzag opened \(named)")"]
    }

    /// Where clicks and keys go, as Report a Problem opened (#993): the windows that take them and what could hold
    /// them. Kinds and class names only, never a title or an address.
    nonisolated struct InputState: Equatable {
        /// "browser", "Zigzag Mini", "app window", "panel" or the window's class.
        struct Window: Equatable {
            var kind: String
            var visible: Bool
            /// Shown but fully clear.
            var clear = false
        }
        var appActive = true
        var key: Window?
        var main: Window?
        var firstResponder: String?
        var modal: Window?
        /// Each attached sheet's class, on its window's kind.
        var sheets: [String] = []
        var ignoringMouse: [String] = []
        var miniLinkHolding = false
        var fingerDown = false
        var touchHolding = false
        var monitors: [String: Int] = [:]
    }

    static func inputLines(_ input: InputState) -> [String] {
        func describe(_ window: InputState.Window?) -> String {
            guard let window else { return "none" }
            return "\(window.kind), " + (window.clear ? "shown but clear" : window.visible ? "visible" : "not visible")
        }
        func yesNo(_ on: Bool) -> String { on ? "yes" : "no" }
        let total = input.monitors.values.reduce(0, +)
        let owners = input.monitors.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        return ["", "Input, when the report was asked for",
                "Zigzag in front: \(yesNo(input.appActive))",
                "Key window: \(describe(input.key))",
                "Main window: \(describe(input.main))",
                "First responder: \(input.firstResponder ?? "none")",
                "Modal window: \(describe(input.modal))",
                "Sheets: \(input.sheets.isEmpty ? "none" : input.sheets.joined(separator: ", "))",
                "Shown windows ignoring the mouse: \(input.ignoringMouse.isEmpty ? "none" : input.ignoringMouse.joined(separator: ", "))",
                "Zigzag Mini link wake holding windows: \(yesNo(input.miniLinkHolding))",
                "Touch: finger down \(yesNo(input.fingerDown)), hold \(yesNo(input.touchHolding))",
                "Event monitors: \(total)" + (owners.isEmpty ? "" : " (\(owners.joined(separator: ", ")))")]
    }

    static var inputNow: InputState {
        func window(_ window: NSWindow?) -> InputState.Window? {
            guard let window else { return nil }
            return InputState.Window(kind: kind(of: window), visible: window.isVisible,
                                     clear: window.isVisible && window.alphaValue < 0.01)
        }
        let windows = NSApp.windows
        return InputState(appActive: NSApp.isActive, key: window(NSApp.keyWindow), main: window(NSApp.mainWindow),
                          firstResponder: NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) },
                          modal: window(NSApp.modalWindow),
                          sheets: windows.compactMap { w in w.attachedSheet.map { "\(String(describing: type(of: $0))) on \(kind(of: w))" } },
                          ignoringMouse: windows.filter { $0.isVisible && $0.ignoresMouseEvents && !(($0 as? BrowserWindow)?.isParked ?? false) }
                              .map { kind(of: $0) },
                          miniLinkHolding: MiniLinkWake.isHolding, fingerDown: TouchPress.fingerDown,
                          touchHolding: TouchHold.current != nil, monitors: EventMonitors.counts)
    }

    static func kind(of window: NSWindow) -> String {
        switch window.windowController {
        case is BrowserWindowController: "browser"
        case is MiniWindowController: "Zigzag Mini"
        case is WebAppWindowController: "app window"
        default: window is NSPanel ? "panel" : String(describing: type(of: window))
        }
    }

    /// A row of the Report a Problem sheet for one saved recording: its summary (time, duration, size), opening Finder.
    /// Never its contents; nil when no recording has been saved.
    static func debugRecordingRow(_ recording: DebugRecording.Metadata?) -> ReportChannelRow? {
        recording.map { recording in
            let row = ReportChannelRow(symbol: "waveform.path.ecg",
                                       title: String(localized: "Show Debug Recording in Finder", comment: "Row of the Report a Problem sheet: shows the latest saved debug recording in Finder, to attach it or drag it into an email or issue."),
                                       detail: recording.summary, trailing: "arrow.up.right")
            row.onClick = { _ in NSWorkspace.shared.activateFileViewerSelecting([recording.url]) }
            return row
        }
    }

    /// A line naming the latest saved debug recording by time, duration and size, or none. Never its contents.
    nonisolated static func debugRecordingMetadata(_ metadata: DebugRecording.Metadata? = DebugRecording.latest()) -> String {
        "\nDebug recording: \(metadata?.summary ?? "none")\n"
    }

    /// Files attached to the report email: the report first, then recent crash JSONs, then the latest debug recording if
    /// one was saved. Webmail has no attachments, so this is also what Finder reveals to drag in.
    nonisolated static func emailAttachments(report: URL, crashes: [URL] = CrashReports.recent.prefix(5).map(\.json),
                                             recording: DebugRecording.Metadata? = DebugRecording.latest(), now: Date = Date()) -> [URL] {
        var files = [report] + crashes.filter { FileManager.default.fileExists(atPath: $0.path) }
        if let recording, recording.isCurrent(at: now), FileManager.default.fileExists(atPath: recording.url.path) {
            files.append(recording.url)
        }
        return files
    }

    /// What went wrong lately, newest last: the heart of the report.
    nonisolated static var recent: String {
        let lines = Diagnostics.lines()
        return (["", "What happened recently"] + (lines.isEmpty ? ["Nothing went wrong that Zigzag noticed"] : lines))
            .joined(separator: "\n") + "\n"
    }

    /// The latest errors in the extensions log, when there are any: an extension that stalls usually says why there.
    nonisolated static var extensionLog: String {
        let name = Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true ? "Zigzag Dev" : "Zigzag"
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/\(name)/extensions.log")
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else { return "" }
        // Its errors only: the comings and goings of a password manager's connection are noise here.
        let problems = text.split(separator: "\n").map(String.init).filter { line in
            ["error", "rejection", "failed", "couldn", "crash", "http 4", "http 5", "invalid"].contains { line.localizedCaseInsensitiveContains($0) }
        }
        guard !problems.isEmpty else { return "" }
        return (["", "Extension errors, latest"] + problems.suffix(20).map { Diagnostics.clean($0) }).joined(separator: "\n") + "\n"
    }

    /// The Mac's Passwords list steps, when it was used: facts only, never a login (#378).
    nonisolated static var passwordsLog: String {
        let lines = PasswordsLog.recent(80)
        guard !lines.isEmpty else { return "" }
        return (["", "Passwords list steps, latest last"] + lines).joined(separator: "\n") + "\n"
    }

    /// What the main thread was running in Zigzag's last few freezes, when there were any.
    nonisolated static var freezes: String {
        let text = Freezes.recentStacks.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "" : "\nWhat was running when Zigzag froze, latest last\n" + text + "\n"
    }

    /// The crash and freeze reports kept on this Mac, read from disk.
    nonisolated static var crashes: String {
        var lines = ["", "Crashes and freezes, last two weeks"]
        let reports = CrashReports.recent
        if reports.isEmpty { lines.append("None reported by macOS") }
        for report in reports {
            lines.append("\(report.date.formatted(date: .abbreviated, time: .shortened)): \(report.summary)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// When Zigzag started, as the system clock counts.
    private static let launchUptime: TimeInterval = {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard Darwin.sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return ProcessInfo.processInfo.systemUptime }
        let started = Date(timeIntervalSince1970: TimeInterval(info.kp_proc.p_starttime.tv_sec))
        return ProcessInfo.processInfo.systemUptime - Date().timeIntervalSince(started)
    }()

    static func systemValue(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}

/// The ways to send the report, as one grouped list: each row a symbol, what it does and a line under it, the whole
/// row the button.
final class ReportChannelList: NSView, FormSheetSizing {
    let rows: [ReportChannelRow]
    private let lines: [ColorView]
    /// From the card's edge to a row's hover fill, so the fill's corners run with the card's.
    private static let pad = Tokens.Space.x1

    init(_ rows: [ReportChannelRow]) {
        self.rows = rows
        lines = rows.dropFirst().map { _ in ColorView(color: Tokens.Color.separator) }
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Radius.group
        layer?.cornerCurve = .continuous
        layer?.borderWidth = Tokens.Metric.hairline
        (rows as [NSView] + lines).forEach(addSubview)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        layer?.backgroundColor = cgColor(Tokens.Color.surfaceGroup)
        layer?.borderColor = cgColor(Tokens.Color.surfaceGroupEdge)
    }

    func height(for width: CGFloat) -> CGFloat {
        rows.reduce(Self.pad * 2) { $0 + $1.height(for: width - Self.pad * 2) }
    }

    override func layout() {
        super.layout()
        var y = Self.pad
        for (i, row) in rows.enumerated() {
            let width = bounds.width - Self.pad * 2, height = row.height(for: width)
            row.frame = NSRect(x: Self.pad, y: y, width: width, height: height)
            y += height
            if i < lines.count {
                // Under the words, not the icons, as a grouped list draws them.
                let x = row.frame.minX + row.textX
                lines[i].frame = NSRect(x: x, y: y - Tokens.Metric.hairline / 2, width: row.frame.maxX - CardRow.inset - x, height: Tokens.Metric.hairline)
            }
        }
    }
}

/// A way to send the report: its symbol on the title's line, the title, a line under it, and at the end an arrow for
/// what opens elsewhere, or the copy symbol that turns into a check and "Copied" for a moment.
final class ReportChannelRow: InteractiveView {
    /// Above the title and below its line.
    private static let pad = Tokens.Space.x3
    private let icon = NSImageView()
    private let title: Label
    private let detail: Label
    private let trailing = NSImageView()
    private let copied = Label(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."),
                               font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private let symbolName: String
    private let trailingName: String

    init(symbol: String, title text: String, detail words: String, trailing: String) {
        symbolName = symbol
        trailingName = trailing
        title = Label(text, font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
        detail = Label(words, font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.group - Tokens.Space.x1
        layer?.cornerCurve = .continuous
        icon.image = Tokens.Symbol.image(symbol, size: Tokens.Symbol.row)
        icon.imageScaling = .scaleNone
        icon.contentTintColor = Tokens.Color.icon
        self.trailing.image = Tokens.Symbol.image(trailing, size: Tokens.TypeSize.small)
        self.trailing.imageScaling = .scaleNone
        self.trailing.contentTintColor = Tokens.Color.textTertiary
        title.lineBreakMode = .byTruncatingTail
        // A longer language's line takes a second line rather than losing its end.
        detail.usesSingleLineMode = false
        detail.maximumNumberOfLines = 2
        detail.lineBreakMode = .byWordWrapping
        detail.cell?.wraps = true
        copied.isHidden = true
        [icon, title, detail, self.trailing, copied].forEach(addSubview)
        setAccessibilityRole(.button)
        setAccessibilityLabel(text)
        setAccessibilityHelp(words)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    /// Where the words start: past the icon by the row's inset.
    var textX: CGFloat { CardRow.inset + Tokens.Symbol.row + CardRow.inset }

    /// The room the words have before the trailing symbol (and "Copied", while it shows).
    private func textEnd(_ width: CGFloat) -> CGFloat {
        var end = width - CardRow.inset - Tokens.Space.x4 - Tokens.Space.x2
        if !copied.isHidden { end -= copied.inkWidth + Tokens.Space.x2 }
        return end
    }

    private func detailHeight(_ width: CGFloat) -> CGFloat {
        let room = textEnd(width) - textX
        return ceil(detail.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: room + Label.inset * 2, height: 200)).height ?? detail.lineHeight)
    }

    func height(for width: CGFloat) -> CGFloat { Self.pad * 2 + title.lineHeight + detailHeight(width) }

    /// The check and "Copied" in place of the copy symbol for a moment.
    func showCopied(for seconds: TimeInterval = 1.6) {
        trailing.image = Tokens.Symbol.image("checkmark", size: Tokens.TypeSize.small)
        trailing.contentTintColor = Tokens.Color.success
        copied.isHidden = false
        needsLayout = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            self.trailing.image = Tokens.Symbol.image(self.trailingName, size: Tokens.TypeSize.small)
            self.trailing.contentTintColor = Tokens.Color.textTertiary
            self.copied.isHidden = true
            self.needsLayout = true
        }
    }

    override func stateDidChange(animated: Bool) { applyRowStyle(animated: animated) }

    override func layout() {
        super.layout()
        let side = Tokens.Space.x4, inset = CardRow.inset
        trailing.frame = NSRect(x: bounds.width - inset - side, y: round((bounds.height - side) / 2), width: side, height: side)
        if !copied.isHidden {
            let w = copied.inkWidth + Label.inset * 2
            copied.frame = NSRect(x: trailing.frame.minX - Tokens.Space.x2 - w + Label.inset, y: copied.centeredY(in: bounds.height), width: w, height: copied.lineHeight)
        }
        let end = textEnd(bounds.width)
        // The title and its line as one block in the row's middle, the icon on the title's caps.
        let lines = detailHeight(bounds.width)
        let top = round((bounds.height - title.lineHeight - lines) / 2)
        title.frame = NSRect(x: textX - Label.inset, y: top, width: max(0, end - textX + Label.inset * 2), height: title.lineHeight)
        detail.frame = NSRect(x: textX - Label.inset, y: title.frame.maxY, width: max(0, end - textX + Label.inset * 2), height: lines)
        let caps = title.capsSpan
        let middle = title.frame.minY + (caps.top + caps.bottom) / 2
        let iconSide = Tokens.Symbol.row
        icon.frame = NSRect(x: inset, y: round(middle - iconSide / 2), width: iconSide, height: iconSide)
    }
}
