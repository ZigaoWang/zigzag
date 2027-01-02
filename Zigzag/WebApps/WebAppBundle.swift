import AppKit
import CoreServices

/// Makes the small app for a site installed as an app: Info.plist, the icon, the marker, and the launcher copied out of
/// Zigzag, signed on this Mac (ad hoc, as Chrome signs its app shims), in ~/Applications/Zigzag Apps. Made apart and
/// moved into place whole, so a half-made app never shows in Finder or the Dock.
nonisolated enum WebAppBundle {
    struct Spec {
        var id: String
        var name: String
        var url: URL
        /// The Zigzag the app opens in: its bundle id, where it is, and the team that signed it, when it has one.
        var host: String
        var hostPath: String
        var hostTeam: String?
        /// Zigzag's own copy of the launcher.
        var launcher: URL
        var icns: Data
        /// What the app says when that Zigzag is gone, in the language Zigzag speaks now.
        var missingHostMessage: String
    }

    enum Failure: Error, Equatable {
        case noLauncher
        case signing(String)
    }

    static func infoPlist(_ spec: Spec) -> [String: Any] {
        var plist: [String: Any] = [
            "CFBundleIdentifier": WebApps.bundleIdentifier(host: spec.host, id: spec.id),
            "CFBundleName": spec.name,
            "CFBundleDisplayName": spec.name,
            "CFBundleExecutable": WebApps.launcherName,
            "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL",
            "CFBundleSignature": "????",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "CFBundleDevelopmentRegion": "en",
            "LSMinimumSystemVersion": "15.4",
            "LSApplicationCategoryType": "public.app-category.productivity",
            // An app with a Dock icon and a place in ⌘Tab, one copy at a time.
            "LSUIElement": false,
            "LSMultipleInstancesProhibited": true,
            "NSPrincipalClass": "NSApplication",
            "NSHighResolutionCapable": true,
            // It has no windows of its own: macOS mustn't take that for idle and end it.
            "NSSupportsAutomaticTermination": false,
            "NSSupportsSuddenTermination": true,
            "ZigzagWebAppID": spec.id,
            "ZigzagWebAppURL": spec.url.absoluteString,
            "ZigzagHostBundleIdentifier": spec.host,
            "ZigzagHostPath": spec.hostPath,
            "ZigzagMissingHostMessage": spec.missingHostMessage,
        ]
        if let team = spec.hostTeam { plist["ZigzagHostTeamIdentifier"] = team }
        return plist
    }

    static func marker(_ spec: Spec) -> WebApps.Marker {
        WebApps.Marker(kind: WebApps.markerKind, id: spec.id, host: spec.host, name: spec.name, url: spec.url)
    }

    /// Where the app goes in `folder`: its name, or "Name 2" and on when another app has that name. `own` is where
    /// this app already is, which it may take again.
    static func destination(for spec: Spec, in folder: URL, own: URL?) -> URL {
        let base = WebApps.fileName(for: spec.name, fallback: spec.url.host() ?? String(localized: "Web App", comment: "Name of a site installed as an app, in the Applications folder, when the site has neither a name nor an address to name it by."))
        var n = 1
        while true {
            let name = n == 1 ? base : "\(base) \(n)"
            let candidate = folder.appendingPathComponent("\(name).app", isDirectory: true)
            let taken = FileManager.default.fileExists(atPath: candidate.path)
            if !taken || candidate.standardizedFileURL == own?.standardizedFileURL
                || WebApps.isMadeByZigzag(candidate, id: spec.id, host: spec.host) { return candidate }
            n += 1
        }
    }

    /// Writes the app's parts into an empty folder `bundle` (named .app), unsigned.
    static func write(_ spec: Spec, to bundle: URL) throws {
        let fm = FileManager.default
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(fromPropertyList: infoPlist(spec), format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try Data("APPL????".utf8).write(to: contents.appendingPathComponent("PkgInfo"))
        // Read and written afresh rather than copied, so none of Zigzag's own file attributes come along to trouble
        // the signature.
        guard let program = try? Data(contentsOf: spec.launcher), !program.isEmpty else { throw Failure.noLauncher }
        let executable = macOS.appendingPathComponent(WebApps.launcherName)
        try program.write(to: executable)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        try spec.icns.write(to: resources.appendingPathComponent("AppIcon.icns"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(marker(spec)).write(to: resources.appendingPathComponent(WebApps.markerName))
    }

    /// The icon file of an app Zigzag made; nil when it's missing or damaged.
    static func icns(in bundle: URL) -> Data? {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Contents/Resources/AppIcon.icns")),
              !WebAppIcon.icnsContents(data).isEmpty else { return nil }
        return data
    }

    /// Signs the app on this Mac, as it was made here: an ad hoc signature, which Apple silicon needs to run it at all.
    /// Gatekeeper looks only at apps that came from elsewhere (quarantined); one made here is never asked about.
    static func sign(_ bundle: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--force", "--sign", "-", "--timestamp=none", bundle.path]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let said = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw Failure.signing(said.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Makes the app in `folder` and returns where it is. Replaces this app's earlier copy (`old`, only if Zigzag made
    /// it), which may have had another name.
    static func install(_ spec: Spec, in folder: URL, replacing old: URL?) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let previous = old.flatMap { WebApps.isMadeByZigzag($0, id: spec.id, host: spec.host) ? $0 : nil }
        let staging = folder.appendingPathComponent(".\(spec.id).partial.app", isDirectory: true)
        try? fm.removeItem(at: staging)
        do {
            try write(spec, to: staging)
            try sign(staging)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        let target = destination(for: spec, in: folder, own: previous)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: staging, to: target)
        if let previous, previous.standardizedFileURL != target.standardizedFileURL { try? fm.removeItem(at: previous) }
        // Launch Services hears of it now, so the Dock, Spotlight and Launchpad have its name and icon at once.
        LSRegisterURL(target as CFURL, true)
        return target
    }
}

/// Why Open didn't open an installed app, and what the sheet that says so reads.
nonisolated enum WebAppOpenFailure: Equatable {
    case bundleGone
    case launchFailed
    case reinstallFailed

    func title(for app: WebApp) -> String {
        String(localized: "Couldn’t open \(app.name)", comment: "Title of the sheet shown when an installed app can’t be opened. The placeholder is the app’s name.")
    }

    var message: String {
        switch self {
        case .bundleGone:
            String(localized: "It may have been moved or deleted. Reinstall makes a new copy.", comment: "Message of the sheet shown when an installed app can’t be opened because its app is gone.")
        case .launchFailed:
            String(localized: "It may have been moved or deleted, or it didn’t start. Reinstall makes a new copy, or Show in Finder opens the app that’s there.", comment: "Message of the sheet shown when an installed app can’t be opened because macOS couldn’t start it.")
        case .reinstallFailed:
            String(localized: "It couldn’t be installed again. Check that its folder can be written to, then try Open again.", comment: "Message of the sheet shown when reinstalling an installed app failed.")
        }
    }
}

/// Installing from a tab: the icon drawn, the app made off the main thread, the list updated.
@MainActor
enum WebAppInstaller {
    static var launcher: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/\(WebApps.launcherName)") }

    static var missingHostMessage: String {
        String(localized: "This app opens in Zigzag, which isn’t on this Mac anymore.", comment: "Shown by an app made with Install as App when the Zigzag that made it is gone.")
    }

    /// Opens the app just installed, as Chrome does: its small app starts and its window comes forward. The one it
    /// replaced may still be on its way out; it waits for that first (briefly), so the new one isn't taken for it. An
    /// open window's small app stays, so there's nothing to wait for then.
    /// When its app is gone or won't start, a sheet says so with Reinstall and Show in Finder (#875).
    /// `opening`: a clicked link the window should start at instead of the app's own address.
    static func launch(_ app: WebApp, attempt: Int = 0, opening url: URL? = nil) {
        guard let bundle = WebAppStore.shared.bundle(of: app) else {
            WebAppWindowController.discardPendingOpen(url, for: app.id)
            Diagnostics.note("Opening an installed app failed", site: app.url.host(), "The app is missing from \(app.bundlePath)")
            present(.bundleGone, for: app)
            return
        }
        if WebAppWindowController.controller(for: app.id) == nil, isLauncherRunning(app.id), attempt < 20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { launch(app, attempt: attempt + 1, opening: url) }
            return
        }
        // A window that appeared while the old small app was going still gets the clicked link, without starting again.
        if let url, WebAppWindowController.controller(for: app.id) != nil {
            WebAppWindowController.show(app, opening: url)
            return
        }
        if let url, WebAppWindowController.controller(for: app.id) == nil {
            WebAppWindowController.expectOpen(url, for: app.id)
        }
        #if DEBUG
        // A test copy kept behind opens the window itself: the small app would come to the front.
        if ZigzagApplication.staysBehind { WebAppWindowController.show(app); return }
        #endif
        start(bundle, of: app) {
            WebAppWindowController.discardPendingOpen(url, for: app.id)
            present(.launchFailed, for: app)
        }
    }

    /// Starts the small app again for `window`, which is open: after it was quit, or after Zigzag's own restart. It waits for
    /// the one that quit to end, as `launch` does, and starts behind.
    static func relaunch(for window: WebAppWindowController, attempt: Int = 0) {
        let app = window.app
        guard WebAppWindowController.controller(for: app.id) === window else { return }
        if isLauncherRunning(app.id), attempt < 20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { relaunch(for: window, attempt: attempt + 1) }
            return
        }
        // The bundle can disappear while the previous launcher is quitting.
        guard let bundle = WebAppStore.shared.bundle(of: app) else {
            window.launcherFailedToStart()
            return
        }
        startInBackground(bundle, app) { [weak window] in window?.launcherFailedToStart() }
    }

    static var startInBackground: @MainActor (URL, WebApp, @escaping @MainActor () -> Void) -> Void = { bundle, app, failed in
        #if DEBUG
        // A test copy kept behind runs no small apps, as in `launch`.
        if ZigzagApplication.staysBehind { return }
        #endif
        start(bundle, of: app, comesForward: false, failed: failed)
    }

    /// Whether a small app of `id` is running; tests give their own.
    static var isLauncherRunning: @MainActor (_ id: String) -> Bool = { !WebAppStore.runningLauncher(of: $0).allSatisfy(\.isTerminated) }

    private static func start(_ bundle: URL, of app: WebApp, comesForward: Bool = true, failed: @escaping @MainActor () -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = comesForward
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                Diagnostics.note("Opening an installed app failed", site: app.url.host(), "\(error)")
                failed()
            }
        }
    }

    /// Shows why Open didn't open `app`: Reinstall (the default), Show in Finder, or Cancel; a failed reinstall is
    /// only acknowledged.
    private static func present(_ failure: WebAppOpenFailure, for app: WebApp) {
        guard let host = NSApp.keyWindow?.contentView ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })?.contentView else { return }
        guard failure != .reinstallFailed else {
            ConfirmSheet.notice(in: host, title: failure.title(for: app), message: failure.message)
            return
        }
        ConfirmSheet.choose(in: host, title: failure.title(for: app), message: failure.message,
                            confirmTitle: String(localized: "Reinstall", comment: "Button of the sheet shown when an installed app can’t be opened: makes the app again."),
                            alternateTitle: String(localized: "Show in Finder", comment: "Button of the sheet shown when an installed app can’t be opened: shows the app or its folder in Finder.")) { choice in
            switch choice {
            case .confirm: reinstall(app)
            case .alternate: showInFinder(app)
            case .cancel: break
            }
        }
    }

    /// Installs `app` again in place, with the same name, site, profile and icon, then opens it.
    static func reinstall(_ app: WebApp) {
        let originalFolder = URL(fileURLWithPath: app.bundlePath, isDirectory: true).deletingLastPathComponent()
        let folder = FileManager.default.fileExists(atPath: originalFolder.path) ? originalFolder : WebApps.folder
        findIcon(for: app) { icns in
            install(name: app.name, url: app.url, spaceID: app.spaceID, icns: icns, themeColor: app.themeColor, folder: folder,
                    replacing: app) { installed in
                guard let installed else {
                    present(.reinstallFailed, for: app)
                    return
                }
                launch(installed)
            }
        }
    }

    /// The icon file `app` is installed again with: the one it has, else the site's icon looked up again, for as long as
    /// the install sheet waits for it, else the one Zigzag shows for the site, else its letter.
    private static func findIcon(for app: WebApp, done: @escaping (Data?) -> Void) {
        if let icns = WebAppStore.shared.bundle(of: app).flatMap(WebAppBundle.icns(in:)) {
            done(icns)
            return
        }
        var settled = false
        func settle(_ found: CGImage?) {
            guard !settled else { return }
            settled = true
            let picture = found ?? FaviconStore.shared.cachedIcon(for: app.url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            done(WebAppIcon.render(picture, name: app.name).flatMap(WebAppIcon.icns(from:)))
        }
        let route = ProfileProxy.pageFetchRoute(in: Profiles.shared.profile(forSpace: WebAppWindowController.space(for: app)).store, for: app.url)
        Task { settle(await WebAppIconFinder.look(facts: WebAppIcon.PageFacts(), url: app.url, route: route).picture) }
        DispatchQueue.main.asyncAfter(deadline: .now() + WebAppIconWell.patience) { settle(nil) }
    }

    /// Show in Finder for an app that couldn't be opened: the app itself when it's there, else its folder when that
    /// exists, else Zigzag's folder for installed apps.
    private static func showInFinder(_ app: WebApp) {
        if WebAppStore.shared.revealInFinder(app) { return }
        let folder = URL(fileURLWithPath: app.bundlePath, isDirectory: true).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: folder.path) {
            NSWorkspace.shared.open(folder)
        } else if FileManager.default.fileExists(atPath: WebApps.folder.path) {
            NSWorkspace.shared.open(WebApps.folder)
        }
    }

    /// Makes the app for `url` on `space`'s profile, named `name`, with `icns`, its icon file, or nil if that couldn't be
    /// made. `replacing`: the app being reinstalled, whose id and profile are kept even if its space or profile is gone.
    /// `done` hears the record, or nil if it couldn't be made.
    static func install(name: String, url: URL, spaceID: UUID, icns: Data?, themeColor: String? = nil, folder: URL = WebApps.folder,
                        replacing known: WebApp? = nil, done: @escaping (WebApp?) -> Void) {
        let profileID = known?.profileID ?? Library.shared.profileID(ofSpace: spaceID)
        let id = known?.id ?? WebApps.makeID(url: url, profileID: profileID)
        let host = Bundle.main.bundleIdentifier ?? "wang.zigao.zigzag"
        let previous = known ?? WebAppStore.shared.app(id)
        let old = previous.flatMap { WebAppStore.shared.bundle(of: $0) }
        guard let icns else { done(nil); return }
        let spec = WebAppBundle.Spec(id: id, name: name, url: url, host: host, hostPath: Bundle.main.bundlePath,
                                     hostTeam: WebAppLauncher.team(of: Bundle.main.bundleURL),
                                     launcher: launcher, icns: icns, missingHostMessage: missingHostMessage)
        // Open already: its window and its small app close first, so the new one takes their place.
        WebAppWindowController.controller(for: id)?.window?.close()
        WebAppStore.runningLauncher(of: id).forEach { $0.terminate() }
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try WebAppBundle.install(spec, in: folder, replacing: old) } }.value
            switch result {
            case .success(let bundle):
                // Installed again, it keeps the toolbar as you had it.
                let app = WebApp(id: id, name: name, url: url, profileID: profileID, spaceID: spaceID, bundlePath: bundle.path,
                                 created: known?.created ?? Date(), hidesToolbar: previous?.hidesToolbar, themeColor: themeColor)
                WebAppStore.shared.save(app)
                Diagnostics.note("Installed as app", site: url.host())
                done(app)
            case .failure(let error):
                Diagnostics.note("Install as app failed", site: url.host(), "\(error)")
                done(nil)
            }
        }
    }
}
