import Foundation
import Testing
@testable import Zigzag

/// The shared site-policy registry: Google's app icons and History's redirect hops come from one place, while the
/// ad blocker's YouTube handoff keeps the strict rule that leaves Zigzag's own filters on for www.youtube.com.
struct SitePolicyTests {
    @Test func googleAppsKeepTheirOwnIconKeys() {
        func key(_ text: String) -> String? { FaviconStore.siteKey(for: URL(string: text)!) }
        for app in ["maps", "travel", "flights", "finance", "shopping", "books", "earth"] {
            #expect(key("https://www.google.com/\(app)/x") == "google.com/\(app)")
        }
        // Another Google path, another Google host, or another site keeps one icon.
        #expect(key("https://www.google.com/search?q=x") == "google.com")
        #expect(key("https://maps.google.com/") == "maps.google.com")
        #expect(key("https://google.de/maps") == "google.de")
        #expect(key("https://example.com/maps") == "example.com")
        // A port stays part of the key.
        #expect(key("https://www.google.com:8443/maps") == "google.com:8443/maps")
    }

    @Test func historySkipsOnlyItsKnownRedirectHops() {
        func listed(_ text: String, title: String = "Page") -> Bool {
            HistoryMenuDays.isListed(HistoryEntry(url: URL(string: text)!, title: title, visitCount: 1, lastVisit: Date()))
        }
        #expect(!listed("https://t.co/abc"))
        #expect(!listed("https://l.facebook.com/l.php?u=https://a.example/"))
        #expect(!listed("https://www.google.com/url?q=https://a.example/"))
        #expect(!listed("https://google.co.uk/url?q=x"))
        #expect(!listed("https://youtube.com/redirect?q=x"))
        #expect(!listed("https://www.youtube.com/redirect?q=x"))
        // A path that looks like a redirect on another site is a page.
        #expect(listed("https://notgoogle.com/url?q=x"))
        #expect(listed("https://www.google.com/search?q=x"))
        #expect(listed("https://www.youtube.com/watch?v=x"))
        // History has always skipped only the bare host's redirect hop, not every YouTube site's.
        #expect(listed("https://music.youtube.com/redirect?q=x"))
    }

    @Test func youTubeRedirectStaysOnTheBareHost() {
        #expect(SitePolicy.matches(.youTubeRedirect, .page(host: "youtube.com", path: "/redirect")))
        #expect(!SitePolicy.matches(.youTubeRedirect, .page(host: "music.youtube.com", path: "/redirect")))
        #expect(!SitePolicy.matches(.youTubeRedirect, .page(host: "youtube.com", path: "/watch")))
    }

    @Test func theAdBlockerKeepsItsStrictYouTubeRule() {
        // Only these match patterns reach the pages where YouTube plays ads.
        for pattern in ["<all_urls>", "*://*/*", "https://*/*", "https://*.youtube.com/*", "https://www.youtube.com/*"] {
            #expect(AdBlockers.coversYouTube(pattern), "\(pattern) reaches YouTube")
        }
        // A bare-host pattern redirects to www.youtube.com, where the extension never runs.
        for pattern in ["https://youtube.com/*", "https://m.youtube.com/*", "https://music.youtube.com/*",
                        "https://youtu.be/*", "http://*.youtube.com/*", "https://notyoutube.com/*"] {
            #expect(!AdBlockers.coversYouTube(pattern), "\(pattern) does not reach where ads play")
        }
        // Specific-site access keeps the old three addresses.
        for site in ["youtube.com", "www.youtube.com", "m.youtube.com"] {
            #expect(AdBlockers.reachesYouTube(access: .sites, approved: [], sites: [site], offSites: []))
        }
        for site in ["music.youtube.com", "studio.youtube.com", "youtu.be"] {
            #expect(!AdBlockers.reachesYouTube(access: .sites, approved: [], sites: [site], offSites: []))
        }
        // An extension approved only for the bare host must not turn Zigzag's filters off for www.youtube.com.
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: ["https://youtube.com/*"], sites: [], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["https://www.youtube.com/*"], sites: [], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["https://*.youtube.com/*"], sites: [], offSites: []))
        // Off or excluded on the addresses the old rule names still stops the handoff.
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], offSites: ["m.youtube.com"]))
        #expect(!AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], excluded: ["youtube.com"], offSites: []))
        #expect(AdBlockers.reachesYouTube(access: .all, approved: ["<all_urls>"], sites: [], offSites: ["music.youtube.com"]))
    }
}
