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
        let exactPort: Bool
    }

    private static func portMatch(app: Int?, target: Int?) -> Bool? {
        if app == target { return true }
        if app == nil { return false }
        return nil
    }

    private static func better(_ candidate: Candidate, than other: Candidate) -> Bool {
        if candidate.path.count != other.path.count { return candidate.path.count > other.path.count }
        if candidate.exactPort != other.exactPort { return candidate.exactPort }
        let address = candidate.app.url.absoluteString, otherAddress = other.app.url.absoluteString
        if address != otherAddress { return address < otherAddress }
        if candidate.app.name != other.app.name { return candidate.app.name < other.app.name }
        return candidate.app.id < other.app.id
    }

    /// The available app on `profile` whose site matches `url`: same scheme and host (case and one leading `www.`
    /// ignored), a non-default port only for the app installed with it, and the app's path as whole leading segments.
    /// Several matching apps on one host go to the longest matching path, then the exact port, then the lowest
    /// address, name and id.
    static func matchedApp(for url: URL, profile: UUID, apps: [WebApp] = WebAppStore.shared.apps,
                           available: (WebApp) -> Bool = { WebAppStore.shared.bundle(of: $0) != nil }) -> WebApp? {
        guard let target = Address(url) else { return nil }
        var best: Candidate?
        for app in apps where app.profileID == profile && available(app) {
            guard let address = Address(app.url), address.scheme == target.scheme, address.host == target.host,
                  let port = portMatch(app: address.port, target: target.port),
                  target.path.starts(with: address.path) else { continue }
            let candidate = Candidate(app: app, path: address.path, exactPort: port)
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
        guard enabled, targetFrameIsMainFrame, isBrowserWindow, !isPrivate, navigationType == .linkActivated,
              buttonNumber == 0, userInitiated, !signsIn, !hasPendingDisposition,
              modifiers.intersection([.command, .shift, .option, .control]).isEmpty,
              Profiles.shared.profile(profile).getsYourData else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard !Tab.isSignIn(url) else { return nil }
        if let source, let sourceSite = Tab.site(of: source), sourceSite == Tab.site(of: url) { return nil }
        return matchedApp(for: url, profile: profile, apps: apps, available: available)
    }

    /// Where a link's permission is kept: its destination origin.
    static func destinationOrigin(for url: URL) -> String? { SiteOrigin.of(url) }
}
