import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Clicked links to a site installed as an app (#1116): which links open in the app, the site's permission for them,
/// the prompt asking, and the setting that turns it on.
@MainActor
@Suite(.serialized)
struct InstalledAppLinkTests {
    private let profile = Profile.defaultID

    private func app(_ id: String, _ name: String, _ url: String, profile: UUID = Profile.defaultID) -> WebApp {
        WebApp(id: id, name: name, url: URL(string: url)!, profileID: profile, spaceID: profile, bundlePath: "/x.app", created: Date())
    }

    // MARK: Matching and eligibility

    @Test func matchingNeedsAnAvailableAppOnTheSameHostProfileAndPort() {
        let available: (WebApp) -> Bool = { _ in true }
        let example = app("aaaaaaaaaaaaaaaa", "Example", "https://example.com/")
        let www = app("bbbbbbbbbbbbbbbb", "WWW", "https://www.example.com/app")
        let ported = app("cccccccccccccccc", "Ported", "https://example.com:8443/")
        let http = app("dddddddddddddddd", "HTTP", "http://example.com:80/")
        let apps = [example, www, ported, http]
        func match(_ text: String, profile id: UUID = Profile.defaultID, apps apps: [WebApp] = apps,
                   available ready: @escaping (WebApp) -> Bool = available) -> WebApp? {
            InstalledAppLinks.matchedApp(for: URL(string: text)!, profile: id, apps: apps, available: ready)
        }
        // Case and one leading www. don't matter.
        #expect(match("https://example.com/page") == example)
        #expect(match("https://WWW.EXAMPLE.COM/page") == example)
        #expect(match("https://example.com/app/inner") == www)
        // A default port is the same as none; another port is another site.
        #expect(match("https://example.com:443/page") == example)
        #expect(match("https://example.com:8443/page") == ported)
        #expect(match("https://example.com:8444/page") == example)
        #expect(InstalledAppLinks.matchedApp(for: URL(string: "https://example.com/page")!, profile: Profile.defaultID,
                                             apps: [ported], available: available) == nil)
        #expect(match("http://example.com/page") == http)
        #expect(match("http://example.com:80/page") == http)
        // Only on the app's own profile.
        #expect(match("https://example.com/page", profile: UUID()) == nil)
        // Only while its bundle is there.
        #expect(match("https://example.com/page", apps: [example], available: { _ in false }) == nil)
        // Only web addresses, and only apps installed from one.
        for text in ["mailto:someone@example.com", "file:///tmp/page.html", "about:blank", "javascript:void(0)"] {
            #expect(InstalledAppLinks.matchedApp(for: URL(string: text)!, profile: Profile.defaultID, apps: apps, available: available) == nil, "\(text)")
        }
        let odd = app("eeeeeeeeeeeeeeee", "Odd", "ftp://example.com/")
        #expect(match("https://example.com/page", apps: [odd]) == nil)
    }

    @Test func onlyAPlainLeftClickInABrowserTabToAnotherSiteIsEligible() {
        let available: (WebApp) -> Bool = { _ in true }
        let example = app("aaaaaaaaaaaaaaaa", "Example", "https://example.com/")
        let login = app("bbbbbbbbbbbbbbbb", "Login", "https://login.example.com/")
        let apps = [example, login]
        let source = URL(string: "https://source.example/")!, targetURL = URL(string: "https://example.com/page")!
        func target(_ url: URL = targetURL, from source: URL? = source, targetFrameIsMainFrame: Bool = true, isBrowserWindow: Bool = true,
                    isPrivate: Bool = false, navigationType: WKNavigationType = .linkActivated, modifiers: NSEvent.ModifierFlags = [],
                    buttonNumber: Int = 0, userInitiated: Bool = true, signsIn: Bool = false, hasPendingDisposition: Bool = false,
                    profile id: UUID = Profile.defaultID, enabled: Bool = true) -> WebApp? {
            InstalledAppLinks.target(for: url, from: source, targetFrameIsMainFrame: targetFrameIsMainFrame, isBrowserWindow: isBrowserWindow,
                                     isPrivate: isPrivate, navigationType: navigationType, modifiers: modifiers, buttonNumber: buttonNumber,
                                     userInitiated: userInitiated, signsIn: signsIn, hasPendingDisposition: hasPendingDisposition,
                                     profile: id, enabled: enabled, apps: apps, available: available)
        }
        #expect(target() == example)
        #expect(target(enabled: false) == nil)
        #expect(target(targetFrameIsMainFrame: false) == nil)
        #expect(target(isBrowserWindow: false) == nil)
        #expect(target(isPrivate: true) == nil)
        for type: WKNavigationType in [.other, .formSubmitted, .backForward, .reload, .formResubmitted] {
            #expect(target(navigationType: type) == nil, "\(type.rawValue)")
        }
        for modifiers: NSEvent.ModifierFlags in [.command, .shift, .option, .control] {
            #expect(target(modifiers: modifiers) == nil, "\(modifiers.rawValue)")
        }
        #expect(target(buttonNumber: 4) == nil)
        #expect(target(buttonNumber: 1) == nil)
        #expect(target(userInitiated: false) == nil)
        #expect(target(signsIn: true) == nil)
        #expect(target(hasPendingDisposition: true) == nil)
        // Same site stays in the browser.
        #expect(target(from: URL(string: "https://www.example.com/other")!) == nil)
        #expect(target(from: URL(string: "https://example.com/start")!) == nil)
        // With no page address yet, there's no site it's the same as.
        #expect(target(from: nil) == example)
        // A sign-in page stays in the browser.
        #expect(target(URL(string: "https://login.example.com/oauth")!) == nil)
        // An AI app's page isn't yours to leave.
        let library = Library.shared, hadHeadless = library.directory.headless != nil
        let headless = library.profileID(ofSpace: library.headlessSpace().id)
        defer {
            if !hadHeadless {
                _ = library.removeProfile(headless)
                library.finishedRemovingProfile(headless)
            }
        }
        let theirs = app("cccccccccccccccc", "Their App", "https://example.com/", profile: headless)
        #expect(InstalledAppLinks.target(for: targetURL, from: source, targetFrameIsMainFrame: true, isBrowserWindow: true, isPrivate: false,
                                         navigationType: .linkActivated, modifiers: [], buttonNumber: 0, userInitiated: true, signsIn: false,
                                         hasPendingDisposition: false, profile: headless, enabled: true, apps: [theirs], available: available) == nil)
    }

    @Test func theLongestMatchingPathWinsAndTiesBreakByName() {
        let available: (WebApp) -> Bool = { _ in true }
        let root = app("1111111111111111", "Root", "https://example.com/")
        let docs = app("2222222222222222", "Docs", "https://example.com/docs")
        let api = app("3333333333333333", "API", "https://example.com/docs/api")
        let apps = [api, root, docs]
        func match(_ path: String, apps apps: [WebApp] = apps) -> WebApp? {
            InstalledAppLinks.matchedApp(for: URL(string: "https://example.com\(path)")!, profile: profile, apps: apps, available: available)
        }
        #expect(match("/docs/api/v1") == api)
        #expect(match("/docs/api") == api)
        #expect(match("/docs/intro") == docs)
        #expect(match("/docs") == docs)
        // A path is a whole piece: /docs is not a prefix of /docs2.
        #expect(match("/docs2") == root)
        #expect(match("/") == root)
        #expect(match("/docs?tab=1") == docs)
        #expect(match("/docs#top") == docs)
        // The same path on two apps: the address, then the name, then the id.
        let bare = app("4444444444444444", "News", "https://example.com/news")
        let www = app("5555555555555555", "News", "https://www.example.com/news")
        #expect(match("/news/1", apps: [www, bare]) == bare)
        let zed = app("6666666666666666", "Zed", "https://example.com/store")
        let amy = app("7777777777777777", "Amy", "https://example.com/store")
        #expect(match("/store/1", apps: [zed, amy]) == amy)
        let later = app("9999999999999999", "Amy", "https://example.com/store")
        #expect(match("/store/1", apps: [later, amy]) == amy)
    }
}
