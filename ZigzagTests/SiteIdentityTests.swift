import Foundation
import Testing
@testable import Zigzag

/// One SiteIdentity for every "site" question (#857): the same address is one site for every feature, IDN hosts
/// agree with their www. form, and punycode is matched once in the Public Suffix List.
@MainActor
struct SiteIdentityTests {
    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test func punycodeMatchesThePublicSuffixList() {
        #expect(PublicSuffix.registrableDomain("news.xn--bcher-kva.de") == "xn--bcher-kva.de")
        #expect(PublicSuffix.registrableDomain("www.xn--bcher-kva.de") == "xn--bcher-kva.de")
        // 公司.cn is a public suffix and 公司 encodes as xn--55qx5d.
        #expect(PublicSuffix.registrableDomain("a.xn--55qx5d.cn") == "a.xn--55qx5d.cn")
        #expect(PublicSuffix.registrableDomain("xn--55qx5d.cn") == nil)
        #expect(PublicSuffix.registrableDomain("www.xn--80ak6aa92e.xn--p1ai") == "xn--80ak6aa92e.xn--p1ai")
        #expect(PublicSuffix.registrableDomain("news.bücher.de") == "bücher.de")
    }

    @Test func punycodeHostsAgreeAcrossSiteDefinitions() {
        let news = url("https://news.xn--bcher-kva.de/story")
        let www = url("https://www.xn--bcher-kva.de/")
        #expect(Tab.site(of: news) == "xn--bcher-kva.de")
        #expect(Tab.site(of: www) == "xn--bcher-kva.de")
        #expect(TabManager.site(of: news) == "xn--bcher-kva.de")
        #expect(TabManager.site(of: www) == "xn--bcher-kva.de")
        #expect(PublicSuffix.registrableDomain("news.xn--bcher-kva.de") == "xn--bcher-kva.de")
        #expect(HostText.registrableDomain(of: "news.xn--bcher-kva.de") == "xn--bcher-kva.de")
        #expect(HostText.parts(of: "mail.xn--bcher-kva.de") == .init(subdomain: "mail.", domain: "xn--bcher-kva.de", port: ""))
        #expect(KeptCookies.site(of: news) == "xn--bcher-kva.de")
        #expect(SiteDataListing.site(of: "news.xn--bcher-kva.de") == "xn--bcher-kva.de")
    }

    @Test func perSiteKeysComeFromTheSameIdentity() throws {
        let news = url("https://news.xn--bcher-kva.de/a?b=1")
        let www = url("https://www.xn--bcher-kva.de:8443/a?b=1")
        let newsID = try #require(SiteIdentity(url: news))
        let wwwID = try #require(SiteIdentity(url: www))
        #expect(newsID.host == "news.xn--bcher-kva.de")
        #expect(newsID.registrableDomain == "xn--bcher-kva.de")
        #expect(newsID.displayHost == "news.xn--bcher-kva.de")
        #expect(newsID.site == "xn--bcher-kva.de")
        #expect(newsID.origin == "https://news.xn--bcher-kva.de")
        #expect(wwwID.host == "www.xn--bcher-kva.de")
        #expect(wwwID.registrableDomain == "xn--bcher-kva.de")
        #expect(wwwID.displayHost == "xn--bcher-kva.de")
        #expect(wwwID.site == "xn--bcher-kva.de")
        #expect(wwwID.origin == "https://www.xn--bcher-kva.de:8443")
        #expect(wwwID.iconKey == "xn--bcher-kva.de:8443")
        #expect(ContentBlocker.site(of: news) == newsID.displayHost)
        #expect(ContentBlocker.site(of: www) == wwwID.displayHost)
        #expect(HistoryStore.normalizedHost(news) == newsID.displayHost)
        #expect(HistoryStore.normalizedHost(www) == wwwID.displayHost)
        #expect(SiteRoutes.site(of: news) == newsID.displayHost)
        #expect(SiteRoutes.site(of: www) == wwwID.displayHost)
        #expect(FaviconStore.siteKey(for: news) == newsID.iconKey)
        #expect(FaviconStore.siteKey(for: www) == wwwID.iconKey)
    }

    @Test func aUnicodeURLAndItsPunycodeSpellingAreOneSite() throws {
        let unicode = url("https://bücher.de/path")
        let punycode = url("https://xn--bcher-kva.de/path")
        let unicodeID = try #require(SiteIdentity(url: unicode))
        let punycodeID = try #require(SiteIdentity(url: punycode))
        #expect(unicodeID == punycodeID)
        #expect(unicodeID.host == "xn--bcher-kva.de")
        #expect(ContentBlocker.site(of: unicode) == punycodeID.displayHost)
        #expect(HistoryStore.normalizedHost(unicode) == punycodeID.displayHost)
        #expect(SiteRoutes.site(of: unicode) == punycodeID.displayHost)
        #expect(FaviconStore.siteKey(for: unicode) == punycodeID.iconKey)
        #expect(Tab.site(of: unicode) == punycodeID.site)
        #expect(TabManager.site(of: unicode) == punycodeID.site)
        #expect(SiteOrigin.of(unicode) == "https://xn--bcher-kva.de")
        #expect(Origin(unicode)?.displayName == "xn--bcher-kva.de")
    }

    @Test func originIconKeyAndHostPlacesAreNormalized() throws {
        let defaultPort = try #require(SiteIdentity(url: url("https://www.Example.com:443/a")))
        #expect(defaultPort.host == "www.example.com")
        #expect(defaultPort.displayHost == "example.com")
        #expect(defaultPort.origin == "https://www.example.com")
        #expect(defaultPort.iconKey == "example.com")
        let otherPort = try #require(SiteIdentity(url: url("http://example.com:8080/a")))
        #expect(otherPort.origin == "http://example.com:8080")
        #expect(otherPort.iconKey == "example.com:8080")
        #expect(try #require(SiteIdentity(url: url("https://www.google.com:8443/maps"))).iconKey == "google.com:8443/maps")
        let ipv6 = try #require(SiteIdentity(url: url("http://[::1]:8080/")))
        #expect(ipv6.host == "::1")
        #expect(ipv6.origin == "http://[::1]:8080")
        #expect(SiteRoutes.site(of: url("http://[::1]:8080/")) == "[::1]")
        #expect(KeptCookies.site(ofHost: "[::1]") == "::1")
        let hostOnly = try #require(SiteIdentity(host: "WWW.Example.COM."))
        #expect(hostOnly.host == "www.example.com")
        #expect(hostOnly.displayHost == "example.com")
        #expect(hostOnly.site == "example.com")
        #expect(hostOnly.origin == nil)
        #expect(hostOnly.iconKey == "example.com.")
        #expect(ContentBlocker.site(of: nil) == nil)
        #expect(SiteRoutes.site(of: url("file:///tmp/a.html")) == nil)
    }

    @Test func storedKeysKeepATrailingDot() throws {
        let page = url("https://WWW.Example.com./a")
        #expect(HistoryStore.normalizedHost(page) == "example.com.")
        #expect(FaviconStore.siteKey(for: page) == "example.com.")
        #expect(SiteOrigin.of(page) == "https://www.example.com.")
        #expect(SiteOrigin.make(scheme: "https", host: "example.com.", port: nil) == "https://example.com.")
        #expect(try #require(Origin(page)).host == "www.example.com.")
        #expect(ContentBlocker.site(of: page) == "example.com")
        #expect(KeptCookies.site(ofHost: "www.example.com.") == "example.com")
    }

    @Test func punycodeThatIsNoInternationalNameHasNoSite() {
        // xn--www- decodes to plain "www", which would match the !www.ck exception rule.
        #expect(PublicSuffix.registrableDomain("a.xn--www-.ck") == nil)
        #expect(PublicSuffix.registrableDomain("b.xn--www-.ck") == nil)
        let a = Origin(scheme: "https", host: "a.xn--www-.ck", port: nil)
        #expect(!a.fills(on: Origin(scheme: "https", host: "b.xn--www-.ck", port: nil)))
        #expect(PublicSuffix.registrableDomain("shop.xn--!!.com") == nil)
        #expect(PublicSuffix.registrableDomain("shop.xn--zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz.com") == nil)
    }

    @Test func savedLoginsFillAcrossTheSameIdnSite() throws {
        let saved = try #require(Origin(url("https://www.xn--bcher-kva.de/login")))
        let page = try #require(Origin(url("https://accounts.xn--bcher-kva.de/")))
        let elsewhere = try #require(Origin(url("https://www.example.de/")))
        #expect(saved.fills(on: page))
        #expect(!saved.fills(on: elsewhere))
    }
}
