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
    static func show(in controller: BrowserWindowController) {
        weak var sheet: FormSheet?
        let email = ReportChannelRow(symbol: "envelope",
                                     detail: String(localized: "Opens your mail app with the report attached.",
                                                    comment: "A row of the Report a Problem sheet, beside the Email Report button."),
                                     button: String(localized: "Email Report", comment: "Button of the Report a Problem sheet."))
        let address = ReportChannelRow(symbol: "at", title: Feedback.address,
                                       detail: String(localized: "Mail opens somewhere else? Paste the address into any mail app.",
                                                      comment: "A row of the Report a Problem sheet, under the support email address, beside its Copy button."),
                                       button: String(localized: "Copy", comment: "Button that copies something to the clipboard."))
        let github = ReportChannelRow(symbol: "exclamationmark.bubble",
                                      detail: String(localized: "Opens a new public issue in a tab.",
                                                     comment: "A row of the Report a Problem sheet, beside the Report on GitHub button."),
                                      button: String(localized: "Report on GitHub", comment: "Button of the Report a Problem sheet: opens a new issue on GitHub. GitHub is a product name."))
        let file = ReportChannelRow(symbol: "doc.text",
                                    detail: String(localized: "Read the report first, or drag it in from Finder.",
                                                   comment: "A row of the Report a Problem sheet, beside the Show Report button."),
                                    button: String(localized: "Show Report", comment: "Button of the Report a Problem sheet: shows the report in Finder."))
        let note = FormSheet.Row.note(String(localized: "A screenshot or a video (.mov or .mp4) can be dragged into the email or the GitHub page, and the report the same way.",
                                             comment: "Last line of the Report a Problem sheet."))
        email.button.onClick = { _ in
            withReport(in: controller) { report in
                let inBrowser = mailOpensInBrowser
                self.email(report, inBrowser: inBrowser, in: controller)
                // Webmail in another browser: the sheet stays, with the address to copy into any mail app.
                if !inBrowser { sheet?.close() }
            }
        }
        address.button.onClick = { [weak address] _ in
            copyAddress()
            address?.button.flash(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."))
        }
        github.button.onClick = { _ in
            sheet?.close()
            WindowManager.shared.openFromZigzag(issueURL)
        }
        file.button.onClick = { _ in
            withReport(in: controller) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
        }
        let channels = [email, address, github, file]
        let widest = channels.map(\.button.fittingWidth).max() ?? 0
        channels.forEach { $0.buttonWidth = widest }
        sheet = FormSheet.show(in: controller.root.overlay, title: String(localized: "Report a Problem", comment: "Title of the Report a Problem sheet."),
                               message: String(localized: "Zigzag writes a short report with its version, your Mac’s model, what went wrong lately and on which sites, and any crash and freeze reports. It never includes your tabs, your history or the addresses of pages.",
                                               comment: "Message of the Report a Problem sheet."),
                               rows: channels.map { FormSheet.Row(label: nil, view: $0, height: 0) } + [note],
                               confirmTitle: String(localized: "Done", comment: "Button that closes the Report a Problem sheet."),
                               showsCancel: false, width: Tokens.Dialog.wideWidth) { _ in }
    }

    /// Writes the report, saying so if it takes more than a moment, then hands it on.
    private static func withReport(in controller: BrowserWindowController, _ then: @escaping @MainActor (URL) -> Void) {
        Task { @MainActor in
            // Written away from the window, so it never stops; anything slower than a moment says it's working.
            let notice = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { Toast.working(String(localized: "Writing report…", comment: "Toast while the problem report is written."), in: controller) }
            }
            let report = await write()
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
        let attachments = [report] + CrashReports.recent.prefix(5).map(\.json).filter { FileManager.default.fileExists(atPath: $0.path) }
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
        NSWorkspace.shared.activateFileViewerSelecting([report])
        Toast.show(String(localized: "Attach the report from Finder to your email", comment: "Toast after the problem report email opens; the report is shown in Finder."),
                   symbol: "paperclip", duration: 6, in: controller)
    }

    /// Writes the report and returns where, or nil if it couldn't be saved. What's open is read here, the rest
    /// (the crash reports on disk, the file itself) away from the main thread.
    static func write() async -> URL? {
        let summary = openNow
        let sync = ICloudSync.shared.report
        let destination = file
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            try? FileManager.default.createDirectory(at: CrashReports.folder, withIntermediateDirectories: true)
            // The events on disk match the report.
            Diagnostics.saveNow()
            let text = summary + recent + crashes + freezes + extensionLog + passwordsLog + sync
            return (try? Data(text.utf8).write(to: destination, options: .atomic)) == nil ? nil : destination
        }.value
    }

    /// Everything but the crash reports: versions, the Mac, what's open and the settings that matter.
    static var openNow: String {
        var lines = ["Zigzag problem report", "Written \(Date().formatted(date: .abbreviated, time: .standard))", ""]
        lines.append(Feedback.versions.trimmingCharacters(in: .whitespacesAndNewlines))
        lines.append("Mac: \(systemValue("hw.model") ?? "unknown"), \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB memory, \(ProcessInfo.processInfo.activeProcessorCount) cores")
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
    /// sites are held near 60 fps, naming only those held `since` Zigzag opened, newest first.
    static func scrollSettings(dark: DarkPages.Mode, bar: AddressBarPlace, swipes: Bool, held: FramePacing.HeldSites, since: Date) -> [String] {
        let place = switch bar {
        case .off: "in the sidebar"
        case .autohide: "above the page, Autohide"
        case .always: "above the page"
        }
        let sites = held.sites.filter { held.contains($0.key) }
        let lately = sites.filter { $0.value >= since }.sorted { $0.value > $1.value }.map(\.key)
        let named = lately.prefix(20).joined(separator: ", ") + (lately.count > 20 ? " and \(lately.count - 20) more" : "")
        let count = "\(sites.count) site\(sites.count == 1 ? "" : "s")"
        return ["Dark pages \(dark.rawValue)", "Address bar \(place)", "Swipe between pages \(swipes ? "on" : "off")",
                "Held near 60 fps: \(sites.isEmpty ? "none" : lately.isEmpty ? count : "\(count), since Zigzag opened \(named)")"]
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

/// A way to send the report in its sheet: a symbol, what it does in a line or two (under the address, for the one
/// that copies it), and its button at the end.
final class ReportChannelRow: NSView, FormSheetSizing {
    private let icon = NSImageView()
    private let title: NSTextField?
    private let detail: NSTextField
    let button: PillButton
    /// The rows' buttons share one width, so they line up in a column; zero is the button's own.
    var buttonWidth: CGFloat = 0 { didSet { needsLayout = true } }
    private var shownButtonWidth: CGFloat { max(buttonWidth, button.fittingWidth) }
    /// Above and below the words, so rows of two lines don't run into each other.
    private static let pad = Tokens.Space.x1

    init(symbol: String, title text: String? = nil, detail words: String, button name: String) {
        title = text.map {
            let field = NSTextField.dialogText($0)
            field.textColor = Tokens.Color.textPrimary
            // The address can be selected and copied by hand too.
            field.isSelectable = true
            return field
        }
        detail = .dialogText(words, font: Tokens.Font.detail())
        button = PillButton(title: name)
        super.init(frame: .zero)
        icon.image = Tokens.Symbol.image(symbol, size: Tokens.TypeSize.body)
        icon.contentTintColor = Tokens.Color.icon
        ([icon, title, detail, button] as [NSView?]).compactMap { $0 }.forEach(addSubview)
        button.setAccessibilityHelp(words)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private var textX: CGFloat { Checkbox.side + Checkbox.gap }
    private func textWidth(_ width: CGFloat) -> CGFloat { width - textX - Tokens.Space.x3 - shownButtonWidth + Label.inset * 2 }
    private func textHeight(_ width: CGFloat) -> CGFloat {
        (title.map { $0.wrappedHeight(width) } ?? 0) + detail.wrappedHeight(width)
    }

    func height(for width: CGFloat) -> CGFloat { max(Tokens.Metric.controlHeight, textHeight(textWidth(width)) + Self.pad * 2) }

    override func layout() {
        super.layout()
        let buttonWidth = shownButtonWidth
        button.frame = NSRect(x: bounds.width - buttonWidth, y: round((bounds.height - Tokens.Metric.controlHeight) / 2), width: buttonWidth, height: Tokens.Metric.controlHeight)
        let width = textWidth(bounds.width)
        var y = round((bounds.height - textHeight(width)) / 2)
        if let title {
            let h = title.wrappedHeight(width)
            title.frame = NSRect(x: textX - Label.inset, y: y, width: width, height: h)
            y += h
        }
        detail.frame = NSRect(x: textX - Label.inset, y: y, width: width, height: detail.wrappedHeight(width))
        let side = Checkbox.side
        icon.frame = NSRect(x: 0, y: round((bounds.height - side) / 2), width: side, height: side)
    }
}
