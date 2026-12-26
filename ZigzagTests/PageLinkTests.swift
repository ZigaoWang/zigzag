import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Links a page opens: only to the web, never as yours, and a site's Block on opening apps always holds.
@MainActor
struct PageLinkTests {
    @Test func aPageOpensOnlyTheWeb() {
        let page = URL(string: "https://example.com/")
        for link in ["https://example.org/a", "http://example.org", "about:blank", "blob:https://example.com/1"] {
            #expect(Tab.route(forPageLink: URL(string: link)!, from: page) == .load, "\(link)")
        }
        // Another app's link asks, as the page's doing.
        for link in ["smb://evil/share", "zoommtg://zoom.us/join", "mailto:a@example.com", "afp://server", "vnc://host"] {
            #expect(Tab.route(forPageLink: URL(string: link)!, from: page) == .app, "\(link)")
        }
        // Never file, javascript, extension, zigzag or data: URLs (WebKit blocks data: top-level navigation).
        for link in ["file:///etc/passwd", "javascript:alert(1)", "webkit-extension://abc/options.html", "chrome-extension://abc/options.html", "zigzag://settings", "data:text/html,hi", "DATA:text/html;base64,PHA+"] {
            #expect(Tab.route(forPageLink: URL(string: link)!, from: page) == .refuse, "\(link)")
        }
        // A local page may link to the file beside it.
        #expect(Tab.route(forPageLink: URL(string: "file:///tmp/b.html")!, from: URL(string: "file:///tmp/a.html")) == .load)
    }

    /// What a click on a link opens: a new tab (⌘, in front with ⇧), Zigzag Mini (⇧), a download (⌥), or the page's own
    /// navigation. ⌘ is taken from the page outright; ⇧ and ⌥ are the page's, and count only once the page sends this
    /// tab to that same link right after the click (#322, #317).
    @Test func aClicksModifierDecidesWhereALinkOpens() {
        func activation(_ flags: NSEvent.ModifierFlags, type: WKNavigationType = .linkActivated,
                        button: Int = 0, mainFrame: Bool = true, followed: Tab.LinkActivation? = nil) -> Tab.LinkActivation {
            Tab.linkActivation(type: type, isMainFrame: mainFrame, modifiers: flags, buttonNumber: button, followed: followed)
        }
        #expect(activation([]) == .page)
        #expect(activation(.command) == .newTab(inFront: false))
        #expect(activation([.command, .shift]) == .newTab(inFront: true))
        #expect(activation(.shift) == .mini)
        #expect(activation(.option) == .download)
        // ⌘ is read before ⌥: ⌥⌘ opens a tab, as in Chrome.
        #expect(activation([.command, .option]) == .newTab(inFront: false))
        // A middle click opens a tab of its own, with or without a modifier.
        #expect(activation([], button: 4) == .newTab(inFront: false))
        #expect(activation(.shift, button: 4) == .newTab(inFront: true))
        // A page's own navigation is the page's, and so is a frame's link with ⇧, ⌥ or nothing held.
        #expect(activation(.shift, type: .other) == .page)
        #expect(activation(.command, type: .formSubmitted) == .page)
        #expect(activation(.shift, mainFrame: false) == .page)
        #expect(activation(.option, mainFrame: false) == .page)
        #expect(activation([], mainFrame: false) == .page)
        #expect(activation(.command, type: .other, mainFrame: false) == .page)
        #expect(activation([], type: .other, mainFrame: false, followed: .mini) == .page)
        // A frame's link opens a tab on ⌘ or a middle click, as on the page.
        #expect(activation(.command, mainFrame: false) == .newTab(inFront: false))
        #expect(activation([.command, .shift], mainFrame: false) == .newTab(inFront: true))
        #expect(activation([], button: 4, mainFrame: false) == .newTab(inFront: false))
        #expect(activation(.shift, button: 4, mainFrame: false) == .newTab(inFront: true))
        // Control is not one of the modifiers a click opens elsewhere with: ⌃-click is the page's context menu.
        #expect(activation(.control) == .page)
        // A page's own navigation is the click's only when it follows that very click: ⇧ opens Zigzag Mini, ⌥ downloads, and a
        // plain navigation of the page's own stays the page's.
        #expect(activation([], type: .other, followed: .mini) == .mini)
        #expect(activation([], type: .other, followed: .download) == .download)
        #expect(activation([], type: .other, followed: .page) == .page)
        // The guard every page gets takes ⌘ from the page, and reports ⇧ and ⌥ so the navigation after them is known.
        let guardScript = PageScripts.modifiedLinkClicks.source
        #expect(guardScript.contains("metaKey") && guardScript.contains("shiftKey") && guardScript.contains("altKey"))
        #expect(guardScript.contains("stopImmediatePropagation"))
        #expect(guardScript.contains("zigzagLinkClick"))
    }

    /// A ⇧-click on a link the page then sends this tab to opens Zigzag Mini, taken once: the same link, within the window.
    @Test func aShiftClickThePageFollowsOpensMiniOnce() {
        let tab = Tab(url: URL(string: "https://example.com/")!, spaceID: UUID())
        tab.modifiedClickFollowed(URL(string: "https://example.com/watch?v=1")!, mini: true, download: false)
        #expect(tab.followedActivation(for: URL(string: "https://example.com/watch?v=1")!) == .mini)
        // Taken once: a second navigation to the same link is the page's own.
        #expect(tab.followedActivation(for: URL(string: "https://example.com/watch?v=1")!) == nil)
        // Another link is another navigation.
        tab.modifiedClickFollowed(URL(string: "https://example.com/watch?v=1")!, mini: true, download: false)
        #expect(tab.followedActivation(for: URL(string: "https://example.com/other")!) == nil)
        // ⌥ is the download.
        tab.modifiedClickFollowed(URL(string: "https://example.com/file.zip")!, mini: false, download: true)
        #expect(tab.followedActivation(for: URL(string: "https://example.com/file.zip")!) == .download)
        // Nothing for a click that carried neither.
        tab.modifiedClickFollowed(URL(string: "https://example.com/plain")!, mini: false, download: false)
        #expect(tab.followedActivation(for: URL(string: "https://example.com/plain")!) == nil)
    }

    /// The mark goes when the moment passes: a page navigation a while after a ⇧-click is the page's own, not Zigzag Mini.
    @Test func aClickMarkGoesOnceTheMomentHasPassed() {
        let tab = Tab(url: URL(string: "https://example.com/")!, spaceID: UUID())
        tab.followedClick = (URL(string: "https://example.com/watch?v=1")!, .mini, Date().addingTimeInterval(-Tab.followedClickWindow - 1))
        #expect(tab.followedActivation(for: URL(string: "https://example.com/watch?v=1")!) == nil)
    }

    /// A page-handled ⇧-click opens Zigzag Mini; Command-Shift still opens a foreground tab.
    @Test func aPageHandledShiftClickIsMiniAndCommandShiftIsNot() {
        let tab = Tab(url: URL(string: "https://example.com/")!, spaceID: UUID())
        let clicked = URL(string: "https://example.com/watch?v=1")!
        tab.modifiedClickFollowed(clicked, mini: true, download: false)
        #expect(tab.newWindowActivation(for: clicked, type: .other, isMainFrame: true,
                                        modifiers: [], buttonNumber: 0) == .mini)
        // Taken once.
        #expect(tab.newWindowActivation(for: clicked, type: .other, isMainFrame: true,
                                        modifiers: [], buttonNumber: 0) == .page)
        // Native clicks use the existing precedence.
        #expect(tab.newWindowActivation(for: clicked, type: .linkActivated, isMainFrame: true,
                                        modifiers: [.shift], buttonNumber: 0) == .mini)
        #expect(tab.newWindowActivation(for: clicked, type: .linkActivated, isMainFrame: true,
                                        modifiers: [.command, .shift], buttonNumber: 0) == .newTab(inFront: true))
        // A frame's Shift-click stays the frame's.
        #expect(tab.newWindowActivation(for: clicked, type: .linkActivated, isMainFrame: false,
                                        modifiers: [.shift], buttonNumber: 0) == .page)
    }

    @Test func blockAlwaysHolds() {
        // Block holds even for an address you typed: being yours only spares the question.
        #expect(ExternalLinks.verdict(byYou: true, clickedHere: true, scheme: "zoommtg", stored: "deny") == .block)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: true, scheme: "mailto", stored: "deny") == .block)
        #expect(ExternalLinks.verdict(byYou: true, clickedHere: false, scheme: "smb", stored: nil) == .open)
        // From a page, an app asks, unless the site was told it may.
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "smb", stored: nil) == .ask)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: true, scheme: "smb", stored: nil) == .ask)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "smb", stored: "allow") == .open)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: true, scheme: "mailto", stored: nil) == .open)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "mailto", stored: nil) == .ask)
    }

    /// Kept answers are trusted, and questions only store where allowed. An http Allow can only come from Site Controls, so it opens without asking; insecure pages, foreign frames and private windows never store.
    @Test func anAnswerIsKeptOnlyWhereItMayBe() {
        #expect(ExternalLinks.saves(isPrivate: false, origin: "https://example.com", canRemember: true) == true)
        #expect(ExternalLinks.saves(isPrivate: true, origin: "https://example.com", canRemember: true) == false)
        #expect(ExternalLinks.saves(isPrivate: false, origin: nil, canRemember: true) == false)
        #expect(ExternalLinks.saves(isPrivate: false, origin: "http://example.com", canRemember: false) == false)
        #expect(ExternalLinks.saves(isPrivate: false, origin: "https://example.com", canRemember: false) == false)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "zoommtg", stored: "allow") == .open)
    }

    @Test func everydayAppsOpenOnlyForALinkClickInThePage() {
        #expect(ExternalLinks.isEverydayClick(clickedHere: true, linkClick: true, sourceIsMainFrame: true, fromPDF: false))
        // A script after your click, a frame link, a PDF link, a background page: they ask.
        #expect(!ExternalLinks.isEverydayClick(clickedHere: true, linkClick: false, sourceIsMainFrame: true, fromPDF: false))
        #expect(!ExternalLinks.isEverydayClick(clickedHere: true, linkClick: true, sourceIsMainFrame: false, fromPDF: false))
        #expect(!ExternalLinks.isEverydayClick(clickedHere: true, linkClick: true, sourceIsMainFrame: true, fromPDF: true))
        #expect(!ExternalLinks.isEverydayClick(clickedHere: false, linkClick: true, sourceIsMainFrame: true, fromPDF: false))
    }

    /// A link no app opens says so only when you clicked it or typed it, from any frame of a page in front (#609).
    @Test func aLinkNoAppOpensSaysSoOnlyWhenYouAskedForIt() {
        #expect(ExternalLinks.saysNoApp(isClick: true, byYou: false, isShowing: true))
        #expect(ExternalLinks.saysNoApp(isClick: false, byYou: true, isShowing: true))
        // A page's own redirect, or a tab you can't see: nothing.
        #expect(!ExternalLinks.saysNoApp(isClick: false, byYou: false, isShowing: true))
        #expect(!ExternalLinks.saysNoApp(isClick: true, byYou: false, isShowing: false))
    }

    @Test func aFrameWithNoHostIsNotThePage() {
        // The page itself or a same-site frame.
        #expect(!ExternalLinks.isForeign(askerHost: nil, pageHost: "zoom.us"))
        #expect(!ExternalLinks.isForeign(askerHost: "us02web.zoom.us", pageHost: "zoom.us"))
        #expect(ExternalLinks.isForeign(askerHost: "ads.example", pageHost: "zoom.us"))
        // Sandboxed or data: frames have no host, so never the page's Always Open.
        #expect(ExternalLinks.isForeign(askerHost: "", pageHost: "zoom.us"))
        #expect(!ExternalLinks.isForeign(askerHost: "", pageHost: ""))
    }

    @Test func ownLoadMatchesOnlyItsAddress() throws {
        let typed = try #require(URL(string: "https://Example.com"))
        let own = Tab.OwnLoad(sender: .you, url: typed)
        #expect(Tab.ownSender(of: own, for: URL(string: "https://example.com/")) == .you)
        #expect(Tab.ownSender(of: own, for: typed) == .you)
        // The page's own in-flight navigation when you pressed Return isn't yours.
        #expect(Tab.ownSender(of: own, for: URL(string: "ssh://example.com")) == nil)
        #expect(Tab.ownSender(of: own, for: URL(string: "https://example.com/other")) == nil)
        #expect(Tab.ownSender(of: nil, for: typed) == nil)
        #expect(Tab.ownSender(of: own, for: nil) == nil)
    }

    /// Still matches after WebKit normalizes the URL: default port, "." and "..".
    @Test func ownLoadMatchesItsTidiedAddress() throws {
        let pairs = [("https://example.com:443/a", "https://example.com/a"), ("http://example.com:80", "http://example.com/"),
                     ("https://example.com/a/b/../c", "https://example.com/a/c"), ("https://example.com/./a/./", "https://example.com/a/"),
                     ("https://example.com/..", "https://example.com/"), ("https://example.com/a/..?q=1", "https://example.com/?q=1")]
        for (typed, asked) in pairs {
            let own = Tab.OwnLoad(sender: .you, url: try #require(URL(string: typed)))
            #expect(Tab.ownSender(of: own, for: URL(string: asked)) == .you, "\(typed)")
        }
        // A different port or path is a different address.
        #expect(!Tab.sameAddress(try #require(URL(string: "https://example.com:8443/")), try #require(URL(string: "https://example.com/"))))
        #expect(!Tab.sameAddress(try #require(URL(string: "http://example.com:443/")), try #require(URL(string: "http://example.com/"))))
        #expect(!Tab.sameAddress(try #require(URL(string: "https://example.com/a/../b")), try #require(URL(string: "https://example.com/a/b"))))
        #expect(Tab.withoutDotSegments("/a/b/c/./../../g") == "/a/g")
        #expect(Tab.withoutDotSegments("mid/content=5/../6") == "mid/6")
    }

    /// A schemeless address falls back to http once, at the same address, only when https isn't served; never for HSTS sites.
    @Test func aTypedAddressFallsBackToHTTPOnlyWhereHTTPSCantBeReached() throws {
        let secure = try #require(URL(string: "https://LocalTest.me:3600"))
        let plain = try #require(URL(string: "http://LocalTest.me:3600"))
        let pending = Tab.HTTPFallback(secure: secure, plain: plain, sender: .you)
        func error(_ code: Int) -> NSError { NSError(domain: NSURLErrorDomain, code: code) }
        // Same address after WebKit normalizes it.
        let failing = URL(string: "https://localtest.me:3600/")
        #expect(Tab.fallbackURL(for: pending, after: error(NSURLErrorSecureConnectionFailed), failing: failing, strictTransport: false) == plain)
        #expect(Tab.fallbackURL(for: pending, after: error(NSURLErrorCannotConnectToHost), failing: secure, strictTransport: false) == plain)
        // Certificate errors keep the warning; timeouts, lost connections and DNS failures wouldn't work over http either.
        for code in [NSURLErrorServerCertificateUntrusted, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost] {
            #expect(Tab.fallbackURL(for: pending, after: error(code), failing: secure, strictTransport: false) == nil, "\(code)")
        }
        let refused = error(NSURLErrorSecureConnectionFailed)
        // Only at the original address: not after a redirect, nor when http itself failed.
        #expect(Tab.fallbackURL(for: pending, after: refused, failing: URL(string: "https://localtest.me:3600/login"), strictTransport: false) == nil)
        #expect(Tab.fallbackURL(for: pending, after: refused, failing: plain, strictTransport: false) == nil)
        #expect(Tab.fallbackURL(for: pending, after: refused, failing: nil, strictTransport: false) == nil)
        #expect(Tab.fallbackURL(for: nil, after: refused, failing: secure, strictTransport: false) == nil)
        // HSTS sites never fall back.
        #expect(Tab.fallbackURL(for: pending, after: refused, failing: secure, strictTransport: true) == nil)
    }

    /// Only the scheme changes; port, path, query and fragment are kept.
    @Test func theAddressOverHTTPIsTheSameAddress() {
        #expect(Tab.overHTTP(URL(string: "https://localtest.me:3600/x?y=1#/login")!)?.absoluteString == "http://localtest.me:3600/x?y=1#/login")
        #expect(Tab.overHTTP(URL(string: "HTTPS://example.com")!)?.absoluteString == "http://example.com")
        #expect(Tab.overHTTP(URL(string: "http://example.com")!) == nil)
        #expect(Tab.overHTTP(URL(string: "file:///tmp/a.html")!) == nil)
    }
}

/// When a page's link for another app may put its question up again.
struct ExternalLinkAskingTests {
    let key = "https://zoom.us|zoommtg"

    /// Two quick clicks never stack two questions: one is up, so the second waits for nothing.
    @Test func oneQuestionAtATimeEvenForClicks() {
        var asked = ExternalLinks.Asked()
        let tab = UUID()
        asked.asking.insert(.init(key: key, tab: tab))
        let ask1 = asked.mayAsk(key, tab: tab, clickedHere: true, linkClick: true)
        #expect(!ask1)
        let ask2 = asked.mayAsk(key, tab: tab, clickedHere: false, linkClick: false)
        #expect(!ask2)
    }

    /// A question held in one tab silences no other tab, on the same site or another, clicked or not.
    @Test func aQuestionInOneTabHoldsUpNoOther() {
        var asked = ExternalLinks.Asked()
        let held = UUID(), other = UUID()
        asked.asking.insert(.init(key: key, tab: held))
        let clicked = asked.mayAsk(key, tab: other, clickedHere: true, linkClick: false)
        #expect(clicked)
        let onItsOwn = asked.mayAsk("https://slack.example|slack", tab: other, clickedHere: false, linkClick: false)
        #expect(onItsOwn)
        // The tab that has one still waits.
        let again = asked.mayAsk("https://slack.example|slack", tab: held, clickedHere: false, linkClick: false,
                                 now: Date().addingTimeInterval(ExternalLinks.Asked.unaskedGap + 1))
        #expect(!again)
    }

    /// Put off: the page on its own waits a minute, but a click of yours asks at once (claude.ai's Open Claude).
    @Test func aClickAsksRightAfterAQuestionWasPutOff() {
        var asked = ExternalLinks.Asked()
        let now = Date()
        asked.putOff[key] = now.addingTimeInterval(60)
        let ask3 = asked.mayAsk(key, clickedHere: false, linkClick: false, now: now)
        #expect(!ask3)
        let ask4 = asked.mayAsk(key, clickedHere: true, linkClick: false, now: now)
        #expect(ask4)
        #expect(asked.putOff[key] == nil)
    }

    /// Unprompted questions from many frames on one page come one at a time, a few seconds apart.
    @Test func questionsOnTheirOwnAreSpacedAcrossFrames() {
        var asked = ExternalLinks.Asked()
        let now = Date()
        let page = "https://a.example"
        let first = asked.mayAsk("https://a.example|zoommtg", page: page, clickedHere: false, linkClick: false, now: now)
        #expect(first)
        asked.asking.insert(.init(key: "https://a.example|zoommtg", tab: nil))
        let whileUp = asked.mayAsk("https://b.example|zoommtg", page: page, clickedHere: false, linkClick: false, now: now.addingTimeInterval(1))
        #expect(!whileUp)
        asked.asking.removeAll()
        let tooSoon = asked.mayAsk("https://c.example|steam", page: page, clickedHere: false, linkClick: false, now: now.addingTimeInterval(2))
        #expect(!tooSoon)
        // A click always asks.
        let clicked = asked.mayAsk("https://d.example|zoommtg", page: page, clickedHere: true, linkClick: true, now: now.addingTimeInterval(3))
        #expect(clicked)
        let later = asked.mayAsk("https://e.example|zoommtg", page: page, clickedHere: false, linkClick: false,
                                 now: now.addingTimeInterval(ExternalLinks.Asked.unaskedGap + 1))
        #expect(later)
    }

    /// The gap is per page site; another site asks immediately.
    @Test func theGapIsPerSite() {
        var asked = ExternalLinks.Asked()
        let now = Date()
        let zoom = asked.mayAsk("https://zoom.us|zoommtg", page: "https://zoom.us", clickedHere: false, linkClick: false, now: now)
        #expect(zoom)
        let teams = asked.mayAsk("https://teams.example|msteams", page: "https://teams.example", clickedHere: false, linkClick: false, now: now.addingTimeInterval(1))
        #expect(teams)
        let zoomAgain = asked.mayAsk("https://zoom.us|zoommtg", page: "https://zoom.us", clickedHere: false, linkClick: false, now: now.addingTimeInterval(2))
        #expect(!zoomAgain)
    }

    /// Don't Open holds against a page's script riding on a click; only a link you click asks again.
    @Test func onlyALinkClickUndoesDontOpen() {
        var asked = ExternalLinks.Asked()
        asked.declined.insert(key)
        let ask5 = asked.mayAsk(key, clickedHere: false, linkClick: false)
        #expect(!ask5)
        let ask6 = asked.mayAsk(key, clickedHere: true, linkClick: false)
        #expect(!ask6)
        #expect(asked.declined.contains(key))
        let ask7 = asked.mayAsk(key, clickedHere: true, linkClick: true)
        #expect(ask7)
        #expect(!asked.declined.contains(key))
    }
    /// A ⇧-click a page handles itself comes back as its own `window.open`: the Mini is offered no WebKit configuration,
    /// since no web view is returned for it to belong to.
    @Test func aPageHandledShiftClickOffersTheMiniNoConfiguration() {
        let host = InPageMiniRecordingHost()
        let tab = Tab(url: URL(string: "https://example.com/")!, spaceID: UUID())
        tab.host = host
        #expect(tab.openPageHandledMini(URL(string: "https://example.com/watch?v=1")!))
        #expect(host.configurations.count == 1)
        #expect(host.configurations[0] == nil)
    }

    /// An extension sending the tab to an app link (Downie): the link shows as the address while deciding, but the question belongs to the page, so its Always Open applies (#239).
    @Test func anAppLinkZigzagSendsIsFromThePageItsOn() {
        let link = URL(string: "downie://XUOpenLink?url=https://www.instagram.com/reel/1")
        let page = ExternalLinks.page(showing: link, asker: "https://www.instagram.com")
        #expect(page == URL(string: "https://www.instagram.com"))
        #expect(SiteOrigin.of(page) == "https://www.instagram.com")
        #expect(!ExternalLinks.isForeign(askerHost: "www.instagram.com", pageHost: page?.host() ?? ""))
        // The page URL stays the page, whoever asked.
        let zoom = URL(string: "https://zoom.us/j/1")
        #expect(ExternalLinks.page(showing: zoom, asker: "https://ads.example") == zoom)
        // No asker: no page to store an answer under.
        #expect(ExternalLinks.page(showing: link, asker: nil) == nil)
    }
}

/// A real page's link for another app: where its question comes up, and what the answer opens.
@MainActor
@Suite(.serialized)
struct AppLinkQuestionTests {
    /// Every Mac has an app for it. Nothing here opens one.
    private let link = URL(string: "mailto:someone@example.com")!

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// A window with `count` tabs on a local site, the first in front, each loaded.
    private func inWindow(tabs count: Int = 1, _ body: (BrowserWindowController, [Tab]) async throws -> Void) async throws {
        let server = try LocalPageServer { _, _ in LocalPageServer.Reply.html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<count).map { _ in Tab(url: nil, spaceID: space) }
        manager.adopt(tabs, in: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        for tab in tabs.reversed() {
            manager.select(tab)
            _ = tab.load(site)
            let page = tab.ensureWebView()
            #expect(await until { !page.isLoading && page.title == "page" })
        }
        try await body(controller, tabs)
    }

    /// A page opened behind fired its link, and its question waits there unseen: a click on the page in front still
    /// asks, and the one held comes up in its own tab.
    @Test func aQuestionHeldInATabBehindLetsThePageInFrontAsk() async throws {
        try await inWindow(tabs: 2) { controller, tabs in
            let front = try #require(tabs[0].webView), behind = try #require(tabs[1].webView)
            ExternalLinks.open(link, isMainFrame: true, isClick: false, from: behind)
            #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 1 })
            #expect(!PermissionPrompt.isShowing(in: controller))
            ExternalLinks.open(link, isMainFrame: true, isClick: true, linkClick: false, from: front)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 2)
            PermissionPrompt.debugAnswer(nil, in: controller)
            #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 1 })
            controller.tabManager.select(tabs[1])
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            PermissionPrompt.debugAnswer(nil, in: controller)
            #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 0 })
        }
    }

    /// Open for this time is one launch: the page firing its link again right after doesn't open the app twice. The
    /// link typed in the address bar and a click, in a frame of the page too, still open it.
    @Test func openForThisTimeOpensTheAppOnce() async throws {
        let launch = ExternalLinks.launch
        var opened = 0
        ExternalLinks.launch = { _ in opened += 1 }
        defer { ExternalLinks.launch = launch }
        try await inWindow { controller, tabs in
            let page = try #require(tabs[0].webView)
            ExternalLinks.open(link, isMainFrame: true, isClick: false, from: page)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            // Open takes nothing in the card's first half second.
            #expect(await until {
                PermissionPrompt.debugAnswer(PermissionAnswer(action: "allow", remember: false), in: controller)
                return opened > 0
            })
            #expect(opened == 1)
            ExternalLinks.open(link, isMainFrame: true, isClick: false, from: page)
            #expect(opened == 1)
            ExternalLinks.open(link, isMainFrame: true, isClick: false, from: page, byYou: true)
            #expect(opened == 2)
            ExternalLinks.open(link, isMainFrame: false, isClick: true, linkClick: false, from: page)
            #expect(opened == 3)
        }
    }

    // MARK: A click's window.open to an app

    /// The page opens the link in a new window, as from a click: Zigzag's own scripts count as one to WebKit.
    private func windowOpen(in page: WKWebView) async throws {
        _ = try await page.evaluateJavaScript("window.open('\(link.absoluteString)'); 1")
    }

    /// The question is on the page clicked, naming its site, and no tab opens for it.
    @Test func aClickedWindowOpenAsksOnItsOwnPage() async throws {
        try await inWindow { controller, tabs in
            let page = try #require(tabs[0].webView)
            let site = try #require(page.url?.host())
            try await windowOpen(in: page)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(PermissionPrompt.debugShowing(in: controller)?.contains(site) == true)
            #expect(controller.tabManager.allTabs.count == 1)
            #expect(controller.tabManager.selectedTab === tabs[0])
            PermissionPrompt.debugAnswer(nil, in: controller)
        }
    }

    /// From a pop-up too: it asks in the window behind it, and neither a tab nor another pop-up opens.
    @Test func aClickedWindowOpenInAPopUpOpensNoTab() async throws {
        try await inWindow { controller, _ in
            WindowManager.shared.debugController = controller
            defer { WindowManager.shared.debugController = nil }
            let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(),
                                                     parent: controller.window, opener: nil)
            defer { popup.close() }
            #expect(popup.revealHeldPage())
            popup.webView.loadHTMLString("<title>pop-up</title>", baseURL: URL(string: "https://popup.example/"))
            #expect(await until { !popup.webView.isLoading && popup.webView.title == "pop-up" })
            let popups = PopupWindowController.all.count
            try await windowOpen(in: popup.webView)
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(controller.tabManager.allTabs.count == 1)
            #expect(PopupWindowController.all.count == popups)
            PermissionPrompt.debugAnswer(nil, in: controller)
        }
    }

    /// A page in Zigzag Mini opened from another app asks there, and stays after the app opens.
    @Test func aClickedWindowOpenLeavesZigzagMiniOpen() async throws {
        let launch = ExternalLinks.launch
        var opened = 0
        ExternalLinks.launch = { _ in opened += 1 }
        defer { ExternalLinks.launch = launch }
        MiniWindowController.debugPromptsShow = true
        defer { MiniWindowController.debugPromptsShow = false }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let server = try LocalPageServer { _, _ in LocalPageServer.Reply.html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let mini = MiniWindowController.open(url: site, fromAnotherApp: true)
        defer { mini.window?.close() }
        #expect(await until { mini.tab.webView?.isLoading == false && mini.tab.webView?.title == "page" })
        try await windowOpen(in: try #require(mini.tab.webView))
        #expect(await until { PermissionPrompt.isShowing(in: mini) })
        #expect(await until {
            PermissionPrompt.debugAnswer(PermissionAnswer(action: "allow", remember: false), in: mini)
            return opened > 0
        })
        try await Task.sleep(for: .milliseconds(500))
        #expect(!mini.isLeavingDock)
        #expect(MiniWindowController.all.contains { $0 === mini })
    }
}

/// A page asking for one it opened to come forward: a link to a tab open by name, or `popup.focus()`.
@MainActor
@Suite(.serialized)
struct PageComesForwardTests {
    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// A window on a local page, in front with the keys, that has opened `/docs` by name with `features`.
    private func onAPage(opening features: String = "",
                         _ body: (_ controller: BrowserWindowController, _ tab: Tab, _ page: WKWebView) async throws -> Void) async throws {
        let server = try LocalPageServer { _, path in LocalPageServer.Reply.html("<!doctype html><title>\(path)</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: nil, spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        window.debugActsKey = true
        window.orderBack(nil)
        _ = tab.load(site)
        let page = tab.ensureWebView()
        #expect(await until { !page.isLoading && page.title == "/" && page.window === window && !page.bounds.isEmpty })
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        let front = PageInput.pageInFront
        PageInput.pageInFront = { page }
        defer { PageInput.pageInFront = front }
        _ = try await page.evaluateJavaScript("window.docs = window.open('/docs', 'docs', '\(features)'); 1")
        try await body(controller, tab, page)
    }

    /// The page is seen with the keys and its own process knows: only then does WebKit pass on what it asks.
    private func hasKeys(_ page: WKWebView) async -> Bool {
        let isFocused = await until { page.window?.makeFirstResponder(page) == true }
        guard isFocused else { return false }
        for _ in 0..<250 {
            if (try? await page.evaluateJavaScript("document.hasFocus() && document.visibilityState == 'visible'")) as? Bool == true { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    private func focusDocs(from page: WKWebView) async throws {
        _ = try await page.evaluateJavaScript("window.docs.focus(); 1")
    }

    /// Presses a link to `/docs` in the tab or window open by that name.
    private func pressDocsLink(in page: WKWebView) async throws {
        _ = try await page.evaluateJavaScript("""
        (() => { const link = document.createElement('a'); link.href = '/docs'; link.target = 'docs'; document.body.append(link); link.click(); return 1 })()
        """)
    }

    /// WebKit loads a link to a tab open by its name in that tab, and asks for it to come forward. It does after your
    /// click, once a click, and never on the page's own.
    @Test func aClickBringsTheTabOpenByNameForward() async throws {
        try await onAPage { controller, tab, page in
            let manager = controller.tabManager
            let docs = try #require(manager.allTabs.first { $0 !== tab })
            #expect(await until { docs.webView?.title == "/docs" })
            manager.select(tab)
            #expect(await hasKeys(page))
            try await focusDocs(from: page)
            try await Task.sleep(for: .milliseconds(300))
            #expect(manager.selectedTab === tab)
            PageInput.note(in: page)
            try await pressDocsLink(in: page)
            #expect(await until { manager.selectedTab === docs })
            manager.select(tab)
            #expect(await hasKeys(page))
            try await focusDocs(from: page)
            try await Task.sleep(for: .milliseconds(300))
            #expect(manager.selectedTab === tab)
        }
    }

    /// A sign-in window that slipped behind comes back when its page's button is clicked again.
    @Test func aClickBringsThePopUpBack() async throws {
        let open = PopupWindowController.all
        try await onAPage(opening: "width=400,height=300") { _, _, page in
            let popup = try #require(PopupWindowController.all.first { popup in !open.contains { $0 === popup } })
            defer { popup.close() }
            let window = try #require(popup.window)
            #expect(await until { popup.webView.title == "/docs" })
            window.orderOut(nil)
            #expect(await hasKeys(page))
            try await focusDocs(from: page)
            try await Task.sleep(for: .milliseconds(300))
            #expect(!window.isVisible)
            PageInput.note(in: page)
            try await focusDocs(from: page)
            #expect(await until { window.isVisible })
        }
    }

    /// ⌘ with a click opens the link behind, so nothing comes forward; nor does a page the one in front has nothing to
    /// do with, one asking long after the click, or one asking while you type.
    @Test func onlyAPlainClickInItsOwnSiteCounts() async throws {
        try await onAPage { controller, tab, page in
            let manager = controller.tabManager, window = try #require(controller.window)
            let docs = try #require(manager.allTabs.first { $0 !== tab }?.webView)
            let other = manager.newTab(url: nil, select: false).ensureWebView()
            manager.select(tab)
            #expect(await until { page.window === window && !page.bounds.isEmpty })
            @MainActor func click(_ modifiers: NSEvent.ModifierFlags) throws {
                let middle = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
                PopupNotice.noteInput(try #require(NSEvent.mouseEvent(
                    with: .leftMouseUp, location: middle, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)))
            }
            for held in [NSEvent.ModifierFlags.command, .shift, .option] {
                try click(held)
                #expect(!PageInput.bringsForward(docs))
            }
            @MainActor func press(_ key: UInt16, _ text: String) throws {
                PopupNotice.noteInput(try #require(NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: key)))
            }
            #expect(await hasKeys(page))
            for (key, text) in [(36, "\r"), (76, "\u{3}"), (49, " ")] as [(UInt16, String)] {
                try press(key, text)
                #expect(PageInput.bringsForward(docs), "key \(key)")
            }
            _ = try await page.evaluateJavaScript("document.body.append(document.createElement('textarea')); document.querySelector('textarea').focus(); 1")
            #expect(await until { page.inputContext != nil })
            for (key, text) in [(0, "a"), (49, " ")] as [(UInt16, String)] {
                try click([])
                try press(key, text)
                #expect(!PageInput.bringsForward(docs), "key \(key)")
            }
            try click([])
            #expect(!PageInput.bringsForward(other))
            #expect(!PageInput.bringsForward(page))
            #expect(!PageInput.bringsForward(docs, now: ProcessInfo.processInfo.systemUptime + PageInput.questionWindow))
            #expect(PageInput.bringsForward(docs))
        }
    }
}

/// Pin Link and Bookmark Link… in the menu of a real page's link, in a window never shown.
@MainActor
@Suite(.serialized)
struct PinLinkTests {
    /// WebKit's own Open Link in New Window: the page asks for a new web view, which WebKit doesn't count as clicked.
    final class NewWindowItem: NSObject {
        let page: BrowserWebView, link: URL
        init(page: BrowserWebView, link: URL) {
            self.page = page
            self.link = link
        }
        @objc func choose() { page.runOwnScript("window.open('\(link.absoluteString)'); 1") }
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// A window with one tab on a local page whose first link goes to `link`.
    private func onAPage(_ body: (_ controller: BrowserWindowController, _ page: BrowserWebView, _ link: URL) async throws -> Void) async throws {
        let server = try LocalPageServer { _, _ in
            LocalPageServer.Reply.html("""
            <!doctype html><title>page</title><a href='/notes'>Release notes\n  for <b>1.1</b></a>
            <a href='/card'><h3>Zigzag 1.1</h3><div>What is new<span hidden>, in full</span></div></a>
            <a href='/story'><img></a><a href='/story'>The story</a>
            """)
        }
        let site = try await server.start()
        defer { server.stop() }
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        WindowManager.shared.debugController = controller
        defer {
            BookmarkPanel.current?.close(keeping: true)
            WindowManager.shared.debugController = nil
            done()
        }
        let tab = controller.tabManager.newTab(url: site, select: true)
        let page = tab.ensureWebView()
        #expect(await until { !page.isLoading && page.title == "page" && page.window === controller.window })
        try await body(controller, page, try #require(URL(string: "/notes", relativeTo: site)?.absoluteURL))
    }

    /// Chooses the menu item named `identifier` over a link to `link`.
    private func choose(_ identifier: String, over link: URL, in page: BrowserWebView) throws {
        let webKit = NewWindowItem(page: page, link: link)
        let original = NSMenuItem(title: "Open Link in New Window", action: #selector(NewWindowItem.choose), keyEquivalent: "")
        original.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierOpenLinkInNewWindow")
        original.target = webKit
        let menu = NSMenu()
        menu.addItem(original)
        let press = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                    windowNumber: page.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        page.willOpenMenu(menu, with: press)
        let item = try #require(menu.items.first { $0.identifier?.rawValue == identifier })
        withExtendedLifetime(webKit) { _ = NSApp.sendAction(item.action!, to: item.target, from: item) }
    }

    /// The pointer goes over the page's links numbered `links`, one onto the next, then the press that opens the menu
    /// ends the hover.
    private func press(_ links: Int..., in page: BrowserWebView) async throws {
        _ = try await page.runOwnScript("""
        (() => {
          const links = \(links).map((number) => document.links[number]);
          for (const link of links) link.dispatchEvent(new MouseEvent('mousemove', { bubbles: true }));
          links.at(-1).dispatchEvent(new MouseEvent('mousedown', { bubbles: true, button: 2 }));
          return 1;
        })()
        """)
    }

    /// The link is pinned though WebKit saw no click: no pop-up question, and no tab.
    @Test func pinLinkIsNeverStoppedAsAPopUp() async throws {
        try await onAPage { controller, page, link in
            let tabs = controller.tabManager.allTabs.count
            try choose(BrowserWebView.saveToPinsIdentifier, over: link, in: page)
            let space = controller.tabManager.currentSpaceID
            #expect(await until { Library.shared.bookmarks(in: space).contains { $0.url == link } })
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(controller.tabManager.allTabs.count == tabs)
            // The choice was for that one request.
            #expect(!BrowserWebView.hasPendingMenuChoice(for: page))
        }
    }

    @Test func bookmarkLinkIsNeverStoppedAsAPopUp() async throws {
        try await onAPage { controller, page, link in
            let tabs = controller.tabManager.allTabs.count
            try choose(BrowserWebView.bookmarkLinkIdentifier, over: link, in: page)
            #expect(await until { !BookmarkStore.shared.bookmarks(of: link, in: controller.bookmarkProfile).isEmpty })
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(controller.tabManager.allTabs.count == tabs)
            #expect(!BrowserWebView.hasPendingMenuChoice(for: page))
        }
    }

    /// The press that opens the menu ends the hover; the link still has its text, on one line.
    @Test func aLinkIsNamedAfterItsText() async throws {
        try await onAPage { controller, page, link in
            try await press(0, in: page)
            let space = controller.tabManager.currentSpaceID
            @MainActor func pin(_ url: URL) -> Bookmark? { Library.shared.bookmarks(in: space).first { $0.url == url } }
            @MainActor func bookmark(_ url: URL) -> BookmarkItem? { BookmarkStore.shared.bookmarks(of: url, in: controller.bookmarkProfile).first }
            try choose(BrowserWebView.saveToPinsIdentifier, over: link, in: page)
            #expect(await until { pin(link) != nil })
            #expect(pin(link)?.title == "Release notes for 1.1")
            try choose(BrowserWebView.bookmarkLinkIdentifier, over: link, in: page)
            #expect(await until { bookmark(link) != nil })
            #expect(bookmark(link)?.title == "Release notes for 1.1")
            // Another link never gets that text.
            let other = link.appending(path: "other")
            try choose(BrowserWebView.saveToPinsIdentifier, over: other, in: page)
            #expect(await until { pin(other) != nil })
            #expect(pin(other)?.title == "127.0.0.1")
        }
    }

    /// A card's heading and the line under it have a space between them, and its hidden text is left out.
    @Test func aLinkOfBlocksIsNamedAsItReads() async throws {
        try await onAPage { controller, page, link in
            let card = try #require(URL(string: "/card", relativeTo: link)?.absoluteURL)
            try await press(1, in: page)
            try choose(BrowserWebView.saveToPinsIdentifier, over: card, in: page)
            let space = controller.tabManager.currentSpaceID
            #expect(await until { Library.shared.bookmarks(in: space).contains { $0.url == card } })
            #expect(Library.shared.bookmarks(in: space).first { $0.url == card }?.title == "Zigzag 1.1 What is new")
        }
    }

    /// Hovering does not lay out every link for its text; opening the menu asks for the readable text once.
    @Test func aHoverLeavesLayoutAloneUntilTheMenuIsOpened() async throws {
        try await onAPage { controller, page, link in
            let card = try #require(URL(string: "/card", relativeTo: link)?.absoluteURL)
            let tab = try #require(controller.tabManager.selectedTab)
            _ = try await page.runOwnScript("document.links[1].dispatchEvent(new MouseEvent('mousemove', { bubbles: true })); 1")
            #expect(await until { tab.lastHoveredLink?.url == card })
            #expect(tab.lastHoveredLink?.text == "Zigzag 1.1What is new, in full")
            _ = try await page.runOwnScript("document.links[1].dispatchEvent(new MouseEvent('mousedown', { bubbles: true, button: 2 })); 1")
            #expect(await until { tab.lastHoveredLink?.text.split(whereSeparator: \.isWhitespace).joined(separator: " ") == "Zigzag 1.1 What is new" })
        }
    }

    @Test func reopeningTheMenuOnTheSameLinkReadsItsNewTitle() async throws {
        try await onAPage { controller, page, _ in
            let tab = try #require(controller.tabManager.selectedTab)
            _ = try await page.runOwnScript("""
            (() => {
              const card = document.links[1];
              card.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, button: 2 }));
              card.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, button: 2 }));
              card.setAttribute('aria-label', 'Updated title');
              card.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true }));
              return 1;
            })()
            """)
            #expect(await until { tab.lastHoveredLink?.text == "Updated title" })
        }
    }

    /// From a picture straight onto the title beside it, both links to one address: the title is the name.
    @Test func aTitleBesideItsPictureNamesTheLink() async throws {
        try await onAPage { controller, page, link in
            let story = try #require(URL(string: "/story", relativeTo: link)?.absoluteURL)
            try await press(2, 3, in: page)
            try choose(BrowserWebView.saveToPinsIdentifier, over: story, in: page)
            let space = controller.tabManager.currentSpaceID
            #expect(await until { Library.shared.bookmarks(in: space).contains { $0.url == story } })
            #expect(Library.shared.bookmarks(in: space).first { $0.url == story }?.title == "The story")
        }
    }
}

/// A link clicked in a real page: where it opens, and what it leaves alone (#1057).
@MainActor
@Suite(.serialized)
struct ClickedLinkTests {
    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    nonisolated private static func reply(_ path: String, _ redirects: [String: String], title: String, body: String = "") -> LocalPageServer.Reply {
        guard let target = redirects[path] else { return .html("<!doctype html><title>\(title)</title>\(body)") }
        return LocalPageServer.Reply(status: "302 Found", headers: ["Location": target])
    }

    /// A tab on a page of 127.0.0.1 holding `links`, by id; `elsewhere` is another site's address on this Mac.
    private func onAPage(links: @escaping @Sendable (_ elsewhere: String) -> [String: String],
                         redirects: @escaping @Sendable (_ elsewhere: String) -> [String: String] = { _ in [:] },
                         _ body: (_ tab: Tab, _ page: WKWebView, _ host: LinkRecordingHost, _ elsewhere: String) async throws -> Void) async throws {
        let other = try LocalPageServer { _, path in Self.reply(path, redirects(""), title: "elsewhere") }
        let its = try await other.start()
        defer { other.stop() }
        let elsewhere = "http://localhost:\(try #require(its.port))"
        let anchors = links(elsewhere).map { "<a id='\($0.key)' \($0.value)>\($0.key)</a>" }.joined()
        let server = try LocalPageServer { _, path in Self.reply(path, redirects(elsewhere), title: "page", body: anchors) }
        let site = try await server.start()
        defer { server.stop() }
        let host = LinkRecordingHost()
        let tab = Tab(url: site, spaceID: Library.shared.spaces[0].id)
        tab.host = host
        defer { tab.close() }
        let page = tab.ensureWebView()
        #expect(await until { page.title == "page" && !page.isLoading })
        try await body(tab, page, host, elsewhere)
    }

    private func click(_ id: String, in page: WKWebView) async throws {
        _ = try await page.evaluateJavaScript("document.getElementById('\(id)').click(); 1")
    }

    /// Log In on the page's own site, which redirects to the company's sign-in at an address no list knows, and that
    /// one to a page of its own; Out leaves by a redirect too.
    private func onAPageWithSignIn(_ body: (_ tab: Tab, _ page: WKWebView, _ host: LinkRecordingHost, _ elsewhere: String) async throws -> Void) async throws {
        try await onAPage(links: { _ in ["login": "href='/start'", "out": "href='/out'"] },
                          redirects: { ["/start": "\($0)/adfs/ls/?SAMLRequest=fZJNT", "/adfs/ls/?SAMLRequest=fZJNT": "/adfs/form", "/out": "\($0)/article"] },
                          body)
    }

    /// A pinned page, a favorite or an installed app keeps its site, and signs in on it all the same.
    @Test func aRedirectToASignInStaysInAPageThatKeepsItsSite() async throws {
        try await onAPageWithSignIn { tab, page, host, elsewhere in
            tab.keepsSite = true
            // A redirect anywhere else opens beside it, as a link there does.
            try await click("out", in: page)
            #expect(await until { !host.opened.isEmpty })
            #expect(host.opened.map(\.url.absoluteString) == ["\(elsewhere)/article"] && page.title == "page")
            try await click("login", in: page)
            #expect(await until { page.title == "elsewhere" && !page.isLoading })
            #expect(page.url?.absoluteString == "\(elsewhere)/adfs/form")
            #expect(host.opened.count == 1)
        }
    }

    @Test func aRedirectToASignInIsNeverRoutedToASpace() async throws {
        try await onAPageWithSignIn { _, page, host, elsewhere in
            host.routes = { $0.absoluteString.hasPrefix(elsewhere) }
            try await click("login", in: page)
            #expect(await until { page.title == "elsewhere" && !page.isLoading })
            #expect(page.url?.absoluteString == "\(elsewhere)/adfs/form")
            #expect(host.routed.isEmpty)
        }
    }

    /// A link rule for the sign-in's site still takes a redirect to any other page there.
    @Test func aRedirectToASignInIsNeverTakenByALinkRule() async throws {
        try await onAPageWithSignIn { _, page, _, elsewhere in
            // Already answered Hand Off, to a program that does nothing.
            var action = DownloadRuleAction(kind: .runScript)
            action.scriptPath = "/usr/bin/true"
            var rule = DownloadRule(name: "Elsewhere \(UUID().uuidString)", applies: .linksAndDownloads, match: .startsWith,
                                    pattern: elsewhere, action: action)
            rule.handoffAnswer = "handOff"
            let store = DownloadRulesStore.shared
            store.replace([rule] + store.rules)
            let port = URL(string: elsewhere)?.port
            @MainActor func taken() -> [DownloadItem] {
                DownloadManager.shared.items.filter { $0.state == .handedOff && $0.sourceURL?.port == port }
            }
            defer {
                store.replace(store.rules.filter { $0.id != rule.id })
                for record in taken() { DownloadManager.shared.remove(record) }
            }
            try await click("out", in: page)
            #expect(await until { !taken().isEmpty })
            #expect(taken().map { $0.sourceURL?.path } == ["/article"] && page.title == "page")
            try await click("login", in: page)
            #expect(await until { page.title == "elsewhere" && !page.isLoading })
            #expect(page.url?.absoluteString == "\(elsewhere)/adfs/form")
            #expect(taken().count == 1)
        }
    }

    /// A link that opens a new tab for a site allowed WebRTC: the page that stays doesn't get it.
    @Test func aLinkForANewTabLeavesThisPagesSettingsAlone() async throws {
        guard WebRTCProtection.isAvailable else { return }
        let suite = "ClickedLinkTests-\(UUID().uuidString)"
        let saved = SitePermissions.defaults
        SitePermissions.defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            SitePermissions.defaults.removeScratchSuite(suite)
            SitePermissions.defaults = saved
        }
        WebRTCProtection.isOn = true
        try await onAPage(links: { ["call": "target='_blank' href='\($0)/call'"] }) { tab, page, host, elsewhere in
            @MainActor func hasWebRTC() -> Bool? { page.configuration.preferences.value(forKey: "peerConnectionEnabled") as? Bool }
            SitePermissions.setChoice(.allow, for: .webRTC, origin: elsewhere, profile: tab.profile.id)
            #expect(WebRTCProtection.allows(URL(string: elsewhere), in: tab))
            #expect(hasWebRTC() == false)
            try await click("call", in: page)
            #expect(await until { !host.windows.isEmpty })
            #expect(host.windows.map(\.path) == ["/call"])
            #expect(hasWebRTC() == false)
        }
    }
}

/// A tab host that notes where links open.
@MainActor
final class LinkRecordingHost: TabHost {
    var opened: [(url: URL, disposition: OpenDisposition, sender: Tab.LoadSender)] = []
    /// New windows the page asked for; none is made.
    var windows: [URL] = []
    /// The addresses a rule sends to another space, and the links it took.
    var routes: (URL) -> Bool = { _ in false }
    var routed: [URL] = []
    var hostWindow: NSWindow? { nil }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) { opened.append((url, disposition, sender)) }
    func tab(_ tab: Tab, routesLink url: URL, arrival: SiteRoutes.Arrival, inBackground: Bool) -> Bool {
        guard routes(url) else { return false }
        routed.append(url)
        return true
    }
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
             features: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { windows.append(url) }
        return nil
    }
    func tabDidRequestClose(_ tab: Tab) {}
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tab(_ tab: Tab, hoveringLink url: URL?) {}
    func tabWantsToBeShown(_ tab: Tab) {}
}

/// A tab host that records the configuration its in-page Mini was offered.
@MainActor
private final class InPageMiniRecordingHost: TabHost {
    var configurations: [WKWebViewConfiguration?] = []
    var hostWindow: NSWindow? { nil }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) {}
    func tab(_ tab: Tab, openInPageMini url: URL, configuration: WKWebViewConfiguration?,
             by sender: Tab.LoadSender) -> Bool {
        configurations.append(configuration)
        return true
    }
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
             features: WKWindowFeatures) -> WKWebView? { nil }
    func tabDidRequestClose(_ tab: Tab) {}
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tab(_ tab: Tab, hoveringLink url: URL?) {}
    func tabWantsToBeShown(_ tab: Tab) {}
}
