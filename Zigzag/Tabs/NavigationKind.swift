import Foundation

/// Whether an address is a sign-in page. Pinned tabs, spaces, favicons and History all ask this one classifier
/// instead of each keeping its own host, path and query rules. Redirect lists belong to the non-sign-in site policy.
nonisolated enum NavigationKind: String, Sendable, Equatable, CaseIterable {
    case signIn = "sign-in"
    case ordinary

    /// The shared page rules: Tab's host and path prefixes, History's host and path rules, and `idmsa.apple.com`.
    /// With `followingReturnURL`, routing also treats `redirect_uri` and `client_id` as a sign-in, as it did before;
    /// keeping, History and icons classify the page itself, so an arbitrary `client_id` is not a sign-in there.
    static func of(_ url: URL, followingReturnURL: Bool = false) -> NavigationKind {
        isSignInPage(url) || (followingReturnURL && hasReturnURLQuery(url)) ? .signIn : .ordinary
    }

    var isSignIn: Bool { self == .signIn }
    var isOrdinary: Bool { self == .ordinary }

    private static func normalizedHost(_ url: URL) -> String {
        SiteIdentity(url: url)?.exactHost.withoutWWW ?? ""
    }

    /// Tab's old host prefixes. A host matches only when it starts with one of these, never when a label merely
    /// contains the word (`lasso.com`, `auth0.com` and `author.today` stay ordinary).
    private static let tabSignInHostPrefixes = [
        "accounts.", "login.", "auth.", "signin.", "sso.", "id.", "appleid.",
    ]
    /// Sites whose "id." is their Indonesian edition, not a sign-in host.
    private static let indonesianEditions: Set<String> = [
        "wikipedia.org", "wiktionary.org", "wikibooks.org", "wikiquote.org", "wikisource.org", "wikimedia.org",
        "wikihow.com", "linkedin.com", "pinterest.com", "quora.com", "tradingview.com", "investing.com", "aliexpress.com",
        "indeed.com", "scribd.com",
    ]
    /// Tab's old path prefixes.
    private static let tabSignInPathPrefixes = ["/login", "/signin", "/sign-in", "/oauth", "/sso"]
    /// History's old sign-in hosts, matched as domains so their subdomains count too. `idmsa.apple.com` is Apple's
    /// sign-in host even though it does not start with one of Tab's prefixes.
    private static let historySignInHosts = [
        "accounts.google.com", "login.microsoftonline.com", "login.microsoft.com", "login.live.com",
        "appleid.apple.com", "idmsa.apple.com", "accounts.youtube.com",
    ]
    /// History's old sign-in path prefixes.
    private static let historySignInPathPrefixes = [
        "/login/oauth", "/oauth/", "/oauth2/", "/o/oauth2", "/saml", "/sso/", "/signin-oidc", "/auth/callback",
    ]

    private static func isSignInPage(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path.lowercased()
        if let prefix = tabSignInHostPrefixes.first(where: { host.hasPrefix($0) }),
           prefix != "id." || !indonesianEditions.contains(SiteIdentity(url: url)?.site ?? "") { return true }
        if tabSignInPathPrefixes.contains(where: { path.hasPrefix($0) }) { return true }
        let site = normalizedHost(url)
        if historySignInHosts.contains(where: { site == $0 || site.hasSuffix("." + $0) }) { return true }
        return historySignInPathPrefixes.contains { path.hasPrefix($0) }
    }

    private static let returnURLQueryNames: Set<String> = ["redirect_uri", "client_id"]
    /// What a site sends you to a sign-in service with: OpenID Connect's, SAML's and WS-Federation's requests.
    private static let signInRequestQueryNames: Set<String> = ["redirect_uri", "request_uri", "samlrequest", "wtrealm"]

    private static func hasReturnURLQuery(_ url: URL) -> Bool { hasQuery(url, named: returnURLQueryNames) }

    /// Whether a site that redirects to `url` asks another to sign you in for it, whatever that one's address.
    static func isSignInRequest(_ url: URL) -> Bool { hasQuery(url, named: signInRequestQueryNames) }

    /// The host a sign-in request asks to be sent back to.
    static func returnHost(of request: URL) -> String? {
        let items = URLComponents(url: request, resolvingAgainstBaseURL: false)?.queryItems
        let address = items?.first { $0.name.lowercased() == "redirect_uri" }?.value
        return SiteIdentity(url: address.flatMap { URL(string: $0) })?.host
    }

    private static func hasQuery(_ url: URL, named wanted: Set<String>) -> Bool {
        let names = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map { $0.name.lowercased() } ?? []
        return names.contains { wanted.contains($0) }
    }
}

/// The sign-in requests a navigation's redirects went through, first to last.
nonisolated struct SignInRedirects {
    private var requests: [URL] = []

    /// Whether a redirect to `url` signs you in: a sign-in page, any site with a request for one, or another page of a
    /// site that got one. It ends at the host the first request asks to be sent back to.
    mutating func signsIn(at url: URL, isRedirect: Bool) -> Bool {
        let here = SiteIdentity(url: url)
        if !isRedirect || here?.host == requests.first.flatMap(NavigationKind.returnHost) { requests = [] }
        if NavigationKind.isSignInRequest(url) { requests.append(url) }
        guard isRedirect, let site = here?.site else { return false }
        return NavigationKind.of(url) == .signIn || requests.contains { SiteIdentity(url: $0)?.site == site }
    }
}
