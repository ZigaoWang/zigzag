import Foundation
import Testing
@testable import Zigzag

/// One sign-in policy (#858): exactly the union of the old Tab and History page rules, plus the routing-only
/// return-URL query. Pinned tabs, spaces, favicons and History all ask this one classifier; redirect lists belong to
/// the non-sign-in site policy (#955) and are not classified here.
@MainActor
struct NavigationKindTests {
    private func url(_ text: String) -> URL { URL(string: text)! }
    private func entry(_ text: String, title: String = "Page") -> HistoryEntry {
        HistoryEntry(url: url(text), title: title, visitCount: 1, lastVisit: Date())
    }

    /// Microsoft 365, Google, Apple, GitHub and every old Tab/History host and path rule.
    private let signInPages = [
        "https://login.microsoftonline.com/",
        "https://login.microsoftonline.com/common/oauth2/authorize?client_id=1",
        "https://login.microsoft.com/",
        "https://login.live.com/",
        "https://accounts.google.com/v3/signin/identifier?continue=x",
        "https://accounts.youtube.com/",
        "https://appleid.apple.com/sign-in",
        "https://idmsa.apple.com/appleauth/auth",
        "https://github.com/login/oauth/authorize?client_id=1",
        "https://accounts.example.com/",
        "https://login.example.com/",
        "https://auth.example.com/",
        "https://signin.example.com/",
        "https://sso.example.com/",
        "https://id.example.com/",
        "https://appleid.example.com/",
        "https://example.com/login",
        "https://example.com/signin",
        "https://example.com/sign-in",
        "https://example.com/oauth/callback",
        "https://example.com/sso/start",
        "https://example.com/login/oauth",
        "https://example.com/oauth/authorize",
        "https://example.com/oauth2/callback",
        "https://example.com/o/oauth2/auth",
        "https://example.com/saml/consume",
        "https://example.com/sso/",
        "https://example.com/signin-oidc",
        "https://example.com/auth/callback",
    ]

    /// Host labels and path words that must not make an ordinary page a sign-in.
    private let ordinaryPages = [
        "https://lasso.com/",
        "https://missouri.edu/",
        "https://crossover.com/",
        "https://author.today/",
        "https://auth0.com/",
        "https://supabase.com/docs/guides/auth",
        "https://example.com/author",
        "https://example.com/authentication",
        "https://example.com/logout",
        "https://example.com/search?q=auth",
        "https://www.notion.com/",
        "https://notgoogle.example/url",
        "https://www.youtube.com/watch?v=x",
    ]

    @Test func signInPagesAgreeAcrossKeepingRoutingFaviconsAndHistory() {
        let elsewhere = url("https://pinned.example/")
        for text in signInPages {
            let page = url(text)
            #expect(NavigationKind.of(page) == .signIn, "\(text)")
            #expect(Tab.isSignIn(page), "\(text)")
            #expect(SiteRoutes.isSignIn(page), "\(text)")
            #expect(FaviconStore.isSignIn(page, from: elsewhere), "\(text)")
            #expect(!HistoryMenuDays.isListed(entry(text)), "\(text)")
            #expect(!Tab.leavesSite(from: elsewhere, to: page), "\(text)")
        }
    }

    @Test func hostAndPathWordsDoNotMakeSignInPages() {
        let elsewhere = url("https://pinned.example/")
        for text in ordinaryPages {
            let page = url(text)
            #expect(NavigationKind.of(page) == .ordinary, "\(text)")
            #expect(!Tab.isSignIn(page), "\(text)")
            #expect(!SiteRoutes.isSignIn(page), "\(text)")
            #expect(HistoryMenuDays.isListed(entry(text)), "\(text)")
            #expect(Tab.leavesSite(from: elsewhere, to: page), "\(text)")
        }
    }

    /// "id." is a sign-in host on most sites and the Indonesian edition on some (#1057).
    @Test func anIndonesianEditionIsNoSignIn() {
        let elsewhere = url("https://pinned.example/")
        for text in ["https://id.wikipedia.org/wiki/Jakarta", "https://id.m.wikipedia.org/wiki/Jakarta",
                     "https://id.wiktionary.org/wiki/kata", "https://id.linkedin.com/jobs"] {
            let page = url(text)
            #expect(NavigationKind.of(page) == .ordinary, "\(text)")
            #expect(!SiteRoutes.isSignIn(page), "\(text)")
            #expect(HistoryMenuDays.isListed(entry(text)), "\(text)")
            #expect(Tab.leavesSite(from: elsewhere, to: page), "\(text)")
        }
        for text in ["https://id.atlassian.com/", "https://id.example.org/", "https://id.wikipedia.org.example.com/",
                     "https://auth.wikimedia.org/idwiki/wiki/Istimewa:Masuk_log", "https://id.linkedin.com/login"] {
            #expect(NavigationKind.of(url(text)) == .signIn, "\(text)")
        }
    }

    @Test func namedProvidersStaySignIn() {
        for text in [
            "https://login.microsoftonline.com/common/oauth2/authorize?client_id=1",
            "https://accounts.google.com/v3/signin/identifier?continue=x",
            "https://appleid.apple.com/sign-in",
            "https://idmsa.apple.com/appleauth/auth",
            "https://github.com/login/oauth/authorize?client_id=1",
        ] {
            #expect(NavigationKind.of(url(text)) == .signIn, "\(text)")
            #expect(Tab.isSignIn(url(text)), "\(text)")
            #expect(SiteRoutes.isSignIn(url(text)), "\(text)")
        }
    }

    /// `redirect_uri` and `client_id` stay the routing rule they were, without making an arbitrary query a
    /// sign-in page for keeping or History.
    @Test func returnURLQueriesStayInRoutingOnly() {
        for text in [
            "https://example.com/page?client_id=arbitrary",
            "https://idp.example.net/authorize?client_id=1",
            "https://example.com/return?redirect_uri=https%3A%2F%2Fexample.org%2F",
        ] {
            let page = url(text)
            #expect(NavigationKind.of(page) == .ordinary, "\(text)")
            #expect(NavigationKind.of(page, followingReturnURL: true) == .signIn, "\(text)")
            #expect(!Tab.isSignIn(page), "\(text)")
            #expect(SiteRoutes.isSignIn(page), "\(text)")
            #expect(HistoryMenuDays.isListed(entry(text)), "\(text)")
        }
        #expect(!SiteRoutes.isSignIn(url("https://example.com/page?client_id_extra=1")))
    }

    /// What a site redirects to for signing in says so in its query, at whatever address the service has (#1057).
    @Test func aSignInRequestIsKnownByItsQuery() {
        for text in [
            "https://acme.okta.com/app/acme_portal_1/exk1/sso/saml?SAMLRequest=fZJNT&RelayState=x",
            "https://adfs.company.com/adfs/ls/?SAMLRequest=fZJNT",
            "https://adfs.company.com/adfs/ls/?wa=wsignin1.0&wtrealm=https%3A%2F%2Fintranet.company.com",
            "https://tenant.auth0.com/authorize?response_type=code&redirect_uri=https%3A%2F%2Fapp.example%2Fcallback",
        ] {
            #expect(NavigationKind.isSignInRequest(url(text)), "\(text)")
        }
        for text in ["https://www.google.com/url?q=https://a.example/", "https://shop.example/?client_id=7", "https://example.com/saml"] {
            #expect(!NavigationKind.isSignInRequest(url(text)), "\(text)")
        }
    }

    /// A sign-in service may go through its site's other hosts and another service before it sends you back (#1057).
    @Test func aSignInsRedirectsAreItsOwnUntilItSendsYouBack() {
        /// What each address is found to be, the clicked link's first and then its redirects.
        func signsIn(_ addresses: String...) -> [Bool] {
            var redirects = SignInRedirects()
            return addresses.enumerated().map { redirects.signsIn(at: url($1), isRedirect: $0 > 0) }
        }
        // The form is on another host of the service.
        let form = "https://apps.pingone.com/1/signon/?flowId=2"
        #expect(NavigationKind.of(url(form)) == .ordinary)
        #expect(signsIn("https://app.example/start", "https://auth.pingone.com/1/as/authorize?redirect_uri=https%3A%2F%2Fapp.example%2Fcallback", form,
                        "https://app.example/callback?code=3") == [false, true, true, false])
        // It asks another service in turn.
        #expect(signsIn("https://app.example/start", "https://keycloak.company.com/realms/a/openid-connect/auth?redirect_uri=https%3A%2F%2Fapp.example%2Fcallback",
                        "https://accounts.google.com/o/oauth2/v2/auth?redirect_uri=https%3A%2F%2Fkeycloak.company.com%2Frealms%2Fa%2Fbroker%2Fgoogle%2Fendpoint",
                        "https://keycloak.company.com/realms/a/broker/google/endpoint?code=4", "https://app.example/callback?code=5") == [false, true, true, true, false])
        // Back at a page on the service's own site, the sign-in is over.
        #expect(signsIn("https://portal.example/start", "https://auth.tool.com/authorize?redirect_uri=https%3A%2F%2Fapp.tool.com%2Fcallback",
                        "https://app.tool.com/callback?code=6", "https://www.tool.com/home") == [false, true, false, false])
        // Another click starts over.
        var redirects = SignInRedirects()
        let asked = redirects.signsIn(at: url("https://adfs.company.com/adfs/ls/?SAMLRequest=fZJNT"), isRedirect: true)
        let clicked = redirects.signsIn(at: url("https://www.company.com/help"), isRedirect: false)
        let sentOn = redirects.signsIn(at: url("https://adfs.company.com/help"), isRedirect: true)
        #expect(asked && !clicked && !sentOn)
    }

    /// A site opened directly at `/login` has not landed somewhere else, so it keeps its own icons.
    @Test func faviconKeepsTheLandedElsewhereCheck() {
        let site = url("https://example.com/")
        #expect(!FaviconStore.isSignIn(url("https://example.com/login"), from: site))
        #expect(!FaviconStore.isSignIn(url("https://auth0.com/u/login"), from: url("https://auth0.com/")))
        #expect(FaviconStore.isSignIn(url("https://accounts.google.com/v3/signin/identifier"), from: site))
    }

    /// Icons still skip a page that redirected to a sign-in service the shared list doesn't name, as before.
    @Test func faviconStillSkipsOtherSignInServicesAfterARedirect() {
        let site = url("https://app.example/")
        for text in [
            "https://tenant.auth0.com/u/login",
            "https://tenant.b2clogin.com/tenant/oauth2/v2.0/authorize",
            "https://keycloak.example.org/realms/x/protocol/openid-connect/auth",
            "https://team.cloudflareaccess.com/cdn-cgi/access/login/app.example",
            "https://gitlab.example.org/users/sign_in",
        ] {
            #expect(FaviconStore.isSignIn(url(text), from: site), "\(text)")
        }
        #expect(!FaviconStore.isSignIn(url("https://www.notion.com/"), from: url("https://notion.so/")))
    }

    @Test func redirectsStayOutOfKeepingHistoryAndIcons() {
        let elsewhere = url("https://pinned.example/")
        for text in [
            "https://t.co/abc",
            "https://www.google.com/url?q=https://a.example/",
            "https://www.youtube.com/redirect?q=https://a.example/",
        ] {
            let page = url(text)
            #expect(!Tab.isSignIn(page), "\(text)")
            #expect(!SiteRoutes.isSignIn(page), "\(text)")
            #expect(!FaviconStore.isSignIn(page, from: elsewhere), "\(text)")
            #expect(!HistoryMenuDays.isListed(entry(text)), "\(text)")
        }
    }
}
