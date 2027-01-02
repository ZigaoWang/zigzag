import AppKit
import WebKit

/// Clicked links to a site installed as an app (#1116): the opt-in setting, which left clicks are eligible for
/// their site's installed app, the per-site question, and opening the app at the clicked link.
@MainActor
enum InstalledAppLinks {
    /// The global opt-in, off until chosen.
    static let defaultsKey = "InstalledAppsOpenClickedLinks"
    /// Where the choice is kept; tests use their own.
    static var defaults: UserDefaults = .standard
    static var isEnabled: Bool {
        get { defaults.bool(forKey: defaultsKey) }
        set { defaults.set(newValue, forKey: defaultsKey) }
    }

    // MARK: Matching

    private struct Address {
        let scheme: String
        let host: String
        let port: Int?
        let path: [Substring]

        init?(_ url: URL) {
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let identity = SiteIdentity(url: url) else { return nil }
            self.scheme = scheme
            self.host = identity.displayHost
            let named = url.port
            switch (scheme, named) {
            case ("http", 80), ("https", 443): port = nil
            default: port = named
            }
            path = url.path.split(separator: "/")
        }
    }

    private struct Candidate {
        let app: WebApp
        let path: [Substring]
    }

    private static func better(_ candidate: Candidate, than other: Candidate) -> Bool {
        if candidate.path.count != other.path.count { return candidate.path.count > other.path.count }
        let address = candidate.app.url.absoluteString, otherAddress = other.app.url.absoluteString
        if address != otherAddress { return address < otherAddress }
        if candidate.app.name != other.app.name { return candidate.app.name < other.app.name }
        return candidate.app.id < other.app.id
    }

    /// The available app on `profile` whose site matches `url`: same scheme, host (case and one leading `www.`
    /// ignored) and port (a default port is the same as none; any other must match exactly), and the app's path as
    /// whole leading segments. Several matching apps on one host go to the longest matching path, then the lowest
    /// address, name and id.
    static func matchedApp(for url: URL, profile: UUID, apps: [WebApp] = WebAppStore.shared.apps,
                           available: (WebApp) -> Bool = { WebAppStore.shared.bundle(of: $0) != nil }) -> WebApp? {
        guard let target = Address(url) else { return nil }
        var best: Candidate?
        for app in apps where app.profileID == profile {
            guard let address = Address(app.url), address.scheme == target.scheme, address.host == target.host,
                  address.port == target.port, target.path.starts(with: address.path) else { continue }
            guard available(app) else { continue }
            let candidate = Candidate(app: app, path: address.path)
            if best.map({ better(candidate, than: $0) }) ?? true { best = candidate }
        }
        return best?.app
    }

    // MARK: Eligibility

    /// The app a link click may open in, or nil when anything about the click, page, profile or setting keeps it in
    /// Zigzag.
    static func target(for url: URL, from source: URL?, targetFrameIsMainFrame: Bool, isBrowserWindow: Bool, isPrivate: Bool,
                       navigationType: WKNavigationType, modifiers: NSEvent.ModifierFlags, buttonNumber: Int, userInitiated: Bool,
                       signsIn: Bool, hasPendingDisposition: Bool, profile: UUID, enabled: Bool = isEnabled,
                       apps: [WebApp] = WebAppStore.shared.apps,
                       available: (WebApp) -> Bool = { WebAppStore.shared.bundle(of: $0) != nil }) -> WebApp? {
        // WKNavigationAction reports a button mask. Zero means no mouse button.
        guard enabled, targetFrameIsMainFrame, isBrowserWindow, !isPrivate, navigationType == .linkActivated,
              buttonNumber == 1, userInitiated, !signsIn, !hasPendingDisposition,
              modifiers.intersection([.command, .shift, .option, .control]).isEmpty,
              Profiles.shared.profile(profile).getsYourData else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard !Tab.isSignIn(url) else { return nil }
        if let source, let sourceSite = Tab.site(of: source), sourceSite == Tab.site(of: url) { return nil }
        return matchedApp(for: url, profile: profile, apps: apps, available: available)
    }

    /// Where a link's permission is kept: its destination origin.
    static func destinationOrigin(for url: URL) -> String? { SiteOrigin.of(url) }

    // MARK: Permission and opening

    enum Outcome: Equatable {
        case open, stay, cancel
    }

    /// What a click does after its site's permission: open the app, stay in the browser, or cancel the navigation when
    /// the question was dismissed.
    static func route(for app: WebApp, target url: URL, tab: Tab?, host: PromptHost?, profile: UUID) async -> Outcome {
        guard tab?.isPrivate != true, app.profileID == profile, let origin = destinationOrigin(for: url),
              Profiles.shared.profile(profile).getsYourData else { return .stay }
        let current: () -> String? = {
            SitePermissions.kept(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile), for: tab)
        }
        if let known = current() { return known == "allow" ? .open : .stay }
        guard let promptHost = host else { return .stay }
        SitePermissions.noteAsked(.installedApp, origin: origin, isPrivate: false, profile: profile)
        let openTitle = String(localized: "Open in \(app.name)", comment: "A question before a clicked link opens in the site’s installed app, and its Open button: the app’s name, without the question mark.")
        let openAction = PermissionAction(id: "allow", title: openTitle, isDeny: false, isProminent: true)
        let icon = WebAppStore.shared.bundle(of: app).map { NSWorkspace.shared.icon(forFile: $0.path) }
        // Each click gets its own question. Otherwise two pending links could share a single “This time”.
        let answer = await PermissionPrompt.ask(
            host: SitePermissions.askerName(origin), origin: origin, answerKey: UUID().uuidString, what: app.name, symbol: "arrow.up.forward.app", icon: icon,
            in: promptHost, tab: tab, title: openTitle, actions: [.deny, openAction], canRemember: true,
            scopes: [.page, .site], defaultScope: .site,
            answered: {
                current().map { PermissionAnswer(action: $0, remember: true, scope: .site) }
            },
            onAnswer: { answer in
                // Save “Always” before the next question checks for it. Opening the app leaves the page in place,
                // so a page grant would outlive the click.
                guard answer.remember, current() == nil else { return }
                SitePermissions.rememberAnswer(answer, subject: PermissionSubject.installedApp, origin: origin, tab: tab,
                                               isPrivate: false, profile: profile)
            })
        guard let answer else { return .cancel }
        return answer.action == "allow" && current() != "deny" ? .open : .stay
    }

    /// Opens `url` in `app`'s window, bringing an open one forward or launching the app to make one.
    static func open(_ app: WebApp, at url: URL) {
        if WebAppWindowController.controller(for: app.id) != nil {
            WebAppWindowController.show(app, opening: url)
        } else {
            WebAppInstaller.launch(app, opening: url)
        }
    }
}
