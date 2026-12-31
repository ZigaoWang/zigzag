import AppKit
import JavaScriptCore
import Testing
import WebKit
@testable import Zigzag

/// A site's own sign-in (HTTP Basic and the like), offered to extensions' webRequest.onAuthRequired listeners as
/// Chrome offers it: who may answer, what they're told, and how their answers decide it.
@MainActor
struct SiteSignInTests {
    private final class Sender: NSObject, URLAuthenticationChallengeSender {
        func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
        func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
        func cancel(_ challenge: URLAuthenticationChallenge) {}
    }

    private func challenge(method: String = NSURLAuthenticationMethodHTTPBasic, url: String = "http://127.0.0.1:8123/private/page?x=1",
                           realm: String? = "Test Area", proxy: Bool = false, failures: Int = 0) -> URLAuthenticationChallenge {
        // macOS leaves a proxy's realm out, and what one is given holds until Zigzag quits: each realm here is a proxy of its own.
        let space = proxy ? URLProtectionSpace(proxyHost: realm ?? "127.0.0.1", port: 8123, type: NSURLProtectionSpaceHTTPProxy, realm: realm, authenticationMethod: method)
            : URLProtectionSpace(host: "127.0.0.1", port: 8123, protocol: NSURLProtectionSpaceHTTP, realm: realm, authenticationMethod: method)
        let response = HTTPURLResponse(url: URL(string: url)!, statusCode: 401, httpVersion: "HTTP/1.1",
                                       headerFields: ["WWW-Authenticate": "Basic realm=\"Test Area\"", "Content-Length": "0"])
        return URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: failures,
                                          failureResponse: response, error: nil, sender: Sender())
    }

    @Test func detailsAreChromes() throws {
        let page = URL(string: "http://127.0.0.1:8123/private/page?x=1")
        let site = try #require(SiteChallenge(challenge(), pageURL: page))
        let details = BridgeWebRequest.details(site, tabHint: ["url": "http://127.0.0.1:8123/private/page?x=1", "index": 2, "active": true],
                                               now: Date(timeIntervalSince1970: 1_000))
        #expect(details["url"] as? String == "http://127.0.0.1:8123/private/page?x=1")
        #expect(details["method"] as? String == "GET")
        #expect(details["type"] as? String == "main_frame")
        #expect(details["frameId"] as? Int == 0)
        #expect(details["parentFrameId"] as? Int == -1)
        #expect(details["tabId"] as? Int == -1)
        #expect(details["isProxy"] as? Bool == false)
        #expect(details["scheme"] as? String == "basic")
        #expect(details["realm"] as? String == "Test Area")
        #expect(details["statusCode"] as? Int == 401)
        #expect(details["statusLine"] as? String == "HTTP/1.1 401 Unauthorized")
        #expect(details["timeStamp"] as? Double == 1_000_000)
        let challenger = try #require(details["challenger"] as? [String: Any])
        #expect(challenger["host"] as? String == "127.0.0.1")
        #expect(challenger["port"] as? Int == 8123)
        let headers = try #require(details["responseHeaders"] as? [[String: String]])
        #expect(headers.contains { $0["name"]?.lowercased() == "www-authenticate" && $0["value"] == "Basic realm=\"Test Area\"" })
        // The tab hint is for the bridge, which swaps it for WebKit's tab ID before any listener sees the details.
        #expect((details["__zigzagTab"] as? [String: Any])?["index"] as? Int == 2)
        // Chrome leaves out a realm the server didn't give.
        let bare = try #require(SiteChallenge(challenge(method: NSURLAuthenticationMethodHTTPDigest, realm: nil), pageURL: page))
        #expect(BridgeWebRequest.details(bare, tabHint: nil)["realm"] == nil)
        #expect(BridgeWebRequest.details(bare, tabHint: nil)["scheme"] as? String == "digest")
        #expect(BridgeWebRequest.details(bare, tabHint: nil)["__zigzagTab"] == nil)
    }

    @Test func onlyASitesOwnPasswordQuestionsAreOffered() throws {
        #expect(SiteChallenge(challenge(proxy: true), pageURL: nil) == nil)
        #expect(SiteChallenge(challenge(method: NSURLAuthenticationMethodServerTrust), pageURL: nil) == nil)
        #expect(SiteChallenge(challenge(method: NSURLAuthenticationMethodClientCertificate), pageURL: nil) == nil)
        #expect(try #require(SiteChallenge(challenge(method: NSURLAuthenticationMethodNTLM), pageURL: nil)).scheme == "ntlm")
        // Something on the page, not the page itself.
        let image = try #require(SiteChallenge(challenge(url: "http://127.0.0.1:8123/private/photo.png"), pageURL: URL(string: "http://127.0.0.1:8123/")))
        #expect(BridgeWebRequest.details(image, tabHint: nil)["type"] as? String == "other")
    }

    @Test func onlyExtensionsChromeLetsAnswerAreAsked() {
        func may(_ permissions: Set<String>, version: Double = 3, access: Bool = true) -> Bool {
            BridgeWebRequest.mayAnswer(allows: { permissions.contains($0) }, manifestVersion: version, hasAccess: access)
        }
        // 1Password and Bitwarden, Manifest V3.
        #expect(may(["webRequest", "webRequestAuthProvider"]))
        #expect(!may(["webRequest"]))
        #expect(!may(["webRequestAuthProvider"]))
        #expect(!may(["webRequest", "webRequestBlocking"]))
        // Manifest V2: blocking webRequest was enough.
        #expect(may(["webRequest", "webRequestBlocking"], version: 2))
        #expect(may(["webRequest", "webRequestAuthProvider"], version: 2))
        #expect(!may(["webRequest"], version: 2))
        // No access to the site asking, no question.
        #expect(!may(["webRequest", "webRequestAuthProvider"], access: false))
    }

    @Test func answersReadAsChromeReadsThem() {
        #expect(BridgeWebRequest.answer(from: ["authCredentials": ["username": "tester", "password": "fake-pass"]]) == .credentials(username: "tester", password: "fake-pass"))
        #expect(BridgeWebRequest.answer(from: ["authCredentials": ["username": "tester"]]) == .credentials(username: "tester", password: ""))
        #expect(BridgeWebRequest.answer(from: ["cancel": true]) == .cancel)
        #expect(BridgeWebRequest.answer(from: ["cancel": false]) == .none)
        #expect(BridgeWebRequest.answer(from: [:]) == .none)
        #expect(BridgeWebRequest.answer(from: ["authCredentials": ["password": "no name"]]) == .none)
    }

    @Test func privateSignInsLogNoSite() {
        for answer: BridgeWebRequest.Answer in [.credentials(username: "u", password: "p"), .cancel, .none] {
            #expect(!BridgeWebRequest.logLine(answer, host: "secret.example", isPrivate: true, asked: "A").contains("secret.example"))
            #expect(BridgeWebRequest.logLine(answer, host: "open.example", isPrivate: false, asked: "A").contains("open.example"))
        }
    }

    /// A bridge whose questions go to `reply` instead of extensions, which answers as each extension would.
    private func bridge(listening: Set<String>, reply: @escaping (BridgeWebRequest, String, String) -> Void) -> (BridgeWebRequest, () -> [String]) {
        let bridge = BridgeWebRequest(host: Profiles.shared.default.extensions)
        final class Log { var sent: [String] = [] }
        let log = Log()
        bridge.isListening = { listening.contains($0) }
        bridge.send = { [weak bridge] id, details in
            log.sent.append(id)
            guard let bridge, let request = details["requestId"] as? String else { return }
            reply(bridge, id, request)
        }
        return (bridge, { log.sent })
    }

    private func answer(_ bridge: BridgeWebRequest, _ id: String, _ request: String, _ reply: [String: Any], after delay: Duration = .zero) {
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            _ = try? await bridge.call("authAnswer", args: [request, reply], extensionID: id)
        }
    }

    @Test func theFirstNameAndPasswordSignsIn() async {
        let (bridge, sent) = bridge(listening: ["quiet", "filler"]) { bridge, id, request in
            if id == "quiet" { self.answer(bridge, id, request, [:]) }
            if id == "filler" { self.answer(bridge, id, request, ["authCredentials": ["username": "tester", "password": "fake-pass"]], after: .milliseconds(20)) }
        }
        let answer = await bridge.ask(["url": "http://127.0.0.1/"], of: ["quiet", "filler"], timeout: .seconds(5))
        #expect(answer == .credentials(username: "tester", password: "fake-pass"))
        #expect(Set(sent()) == ["quiet", "filler"])
    }

    @Test func aCancelCancels() async {
        let (bridge, _) = bridge(listening: ["blocker"]) { bridge, id, request in self.answer(bridge, id, request, ["cancel": true]) }
        #expect(await bridge.ask([:], of: ["blocker"], timeout: .seconds(5)) == .cancel)
    }

    @Test func nothingSaidLeavesItToTheSheetAtOnce() async {
        let (bridge, _) = bridge(listening: ["a", "b"]) { bridge, id, request in self.answer(bridge, id, request, [:]) }
        let start = ContinuousClock.now
        #expect(await bridge.ask([:], of: ["a", "b"], timeout: .seconds(5)) == .none)
        // Both said nothing: no waiting out the time.
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test func noAnswerInTimeLeavesItToTheSheet() async {
        let (bridge, _) = bridge(listening: ["slow"]) { bridge, id, request in
            self.answer(bridge, id, request, ["authCredentials": ["username": "late", "password": "late"]], after: .milliseconds(400))
        }
        #expect(await bridge.ask([:], of: ["slow"], timeout: .milliseconds(50)) == .none)
    }

    // MARK: Answers while the sheet asks (#387)

    private final class Fills { var got: [String] = [] }

    @Test func aLateNameAndPasswordFillsTheSheet() async {
        let (bridge, _) = bridge(listening: ["popup"]) { bridge, id, request in
            self.answer(bridge, id, request, ["authCredentials": ["username": "picked", "password": "fake-pass"]], after: .milliseconds(200))
        }
        let fills = Fills()
        let late = BridgeWebRequest.LateAnswer { fills.got.append("\($0):\($1)") }
        #expect(await bridge.ask([:], of: ["popup"], timeout: .milliseconds(50), late: late) == .none)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(fills.got == ["picked:fake-pass"])
    }

    @Test func theFirstLateAnswerWinsAndACancelLeavesTheSheet() async {
        let (bridge, _) = bridge(listening: ["a", "b", "c"]) { bridge, id, request in
            if id == "a" { self.answer(bridge, id, request, ["cancel": true], after: .milliseconds(100)) }
            if id == "b" { self.answer(bridge, id, request, ["authCredentials": ["username": "b", "password": "1"]], after: .milliseconds(200)) }
            if id == "c" { self.answer(bridge, id, request, ["authCredentials": ["username": "c", "password": "2"]], after: .milliseconds(300)) }
        }
        let fills = Fills()
        let late = BridgeWebRequest.LateAnswer { fills.got.append("\($0):\($1)") }
        #expect(await bridge.ask([:], of: ["a", "b", "c"], timeout: .milliseconds(50), late: late) == .none)
        try? await Task.sleep(for: .milliseconds(500))
        #expect(fills.got == ["b:1"])
    }

    @Test func noLateAnswerOnceTheSheetIsAnswered() async {
        let (bridge, _) = bridge(listening: ["slow"]) { bridge, id, request in
            self.answer(bridge, id, request, ["authCredentials": ["username": "late", "password": "late"]], after: .milliseconds(300))
        }
        let fills = Fills()
        let late = BridgeWebRequest.LateAnswer { fills.got.append("\($0):\($1)") }
        #expect(await bridge.ask([:], of: ["slow"], timeout: .milliseconds(50), late: late) == .none)
        late.end()
        try? await Task.sleep(for: .milliseconds(500))
        #expect(fills.got.isEmpty)
    }

    @Test func onlyThoseAskedCanAnswer() async {
        let (bridge, _) = bridge(listening: ["asked"]) { bridge, _, request in
            // Another extension answering a question it wasn't asked changes nothing.
            self.answer(bridge, "stranger", request, ["authCredentials": ["username": "stranger", "password": "x"]])
            self.answer(bridge, "asked", request, [:], after: .milliseconds(30))
        }
        #expect(await bridge.ask([:], of: ["asked"], timeout: .seconds(5)) == .none)
    }

    @Test func noOneToAskIsNoAnswer() async {
        #expect(await BridgeWebRequest(host: Profiles.shared.default.extensions).ask([:], of: [], timeout: .seconds(5)) == .none)
    }

    // MARK: The sheet and the page it's on (#1057)

    static func until(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<250 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        return condition()
    }

    /// Two tabs side by side in a window out of sight, both on the site that asks.
    static func sideBySide(_ body: (NSWindow, [Tab]) async throws -> Void) async throws {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderBack(nil)
        let tabs = [0, 400].map { x in
            let tab = Tab(url: nil, spaceID: Library.shared.spaces[0].id)
            let page = tab.ensureWebView()
            page.frame = NSRect(x: x, y: 0, width: 400, height: 300)
            window.contentView?.addSubview(page)
            page.loadHTMLString("<title>router</title>", baseURL: URL(string: "http://127.0.0.1:8123/"))
            return tab
        }
        defer {
            for tab in tabs { tab.close() }
            window.orderOut(nil)
        }
        #expect(try await until { tabs.allSatisfy { $0.webView?.title == "router" && $0.webView?.isLoading == false && $0.pageShows } })
        try await body(window, tabs)
    }

    private func signIn(on page: WKWebView, in window: NSWindow, realm: String = "Test Area", proxy: Bool = false,
                        failures: Int = 0) -> Task<URLSession.AuthChallengeDisposition, Never> {
        Task {
            await AuthenticationPrompt.respond(to: challenge(realm: realm, proxy: proxy, failures: failures), window: window,
                                               store: page.configuration.websiteDataStore, page: page).0
        }
    }

    /// Fills in the sheet on `page` and presses its `button`.
    static func press(_ button: String, on page: WKWebView, filling values: [String] = []) throws {
        // Over a page that hasn't drawn yet, it's beside it.
        let over = page.superview?.subviews.filter { $0.frame.intersects(page.frame) } ?? []
        // The newest: one just answered fades out under it.
        let sheet = try #require((page.subviews + over).last { $0 is PageDialogSheet })
        for (field, value) in zip(sheet.selfAndDescendants(of: FilledField.self), values) { field.stringValue = value }
        // A certificate to choose takes no click in its first half second on screen.
        (sheet as? PageDialogSheet)?.shownAt = .distantPast
        try #require(sheet.selfAndDescendants(of: PillButton.self).first { $0.title == button }).onClick?(NSEvent())
    }

    @Test func stopTakesTheSignInAway() async throws {
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView)
            let answer = signIn(on: page, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: page) })
            tabs[0].stopLoading()
            try #require(!PageDialogSheet.isUp(on: page), "still asking")
            #expect(await answer.value == .cancelAuthenticationChallenge)
        }
    }

    /// Stop while an extension is still being asked, then Reload: the sheet asks for the new load.
    @Test func reloadAfterStopAsksAgain() async throws {
        let (bridge, _) = bridge(listening: ["slow"]) { bridge, id, request in self.answer(bridge, id, request, [:], after: .milliseconds(600)) }
        AuthenticationPrompt.debugExtensions = { await bridge.ask([:], of: ["slow"]) }
        defer { AuthenticationPrompt.debugExtensions = nil }
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView)
            let stopped = signIn(on: page, in: window)
            try await Task.sleep(for: .milliseconds(100))
            #expect(!PageDialogSheet.isUp(on: page))
            tabs[0].stopLoading()
            let reloaded = signIn(on: page, in: window)
            #expect(await stopped.value == .cancelAuthenticationChallenge)
            try #require(try await Self.until { PageDialogSheet.isUp(on: page) }, "never asked")
            PageDialogSheet.debugConfirm()
            #expect(await reloaded.value == .useCredential)
        }
    }

    private final class Said { var answer: URLSession.AuthChallengeDisposition? }

    /// A second sign-in waits behind the first, or behind a message, which Stop leaves up.
    @Test(arguments: [false, true]) func stopTakesASignInStillWaitingToo(behindAMessage: Bool) async throws {
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView)
            if behindAMessage {
                Task { _ = await PageDialogSheet.ask(in: window, title: "Hello", message: "Hello", showsCancel: false, offersBlock: false, page: page) }
            } else {
                _ = signIn(on: page, in: window, realm: "First")
            }
            #expect(try await Self.until { PageDialogSheet.isUp(on: page) })
            let second = signIn(on: page, in: window, realm: "Second"), said = Said()
            Task { said.answer = await second.value }
            try await Task.sleep(for: .milliseconds(200))
            #expect(said.answer == nil)
            tabs[0].stopLoading()
            #expect(PageDialogSheet.isUp(on: page) == behindAMessage)
            // At once, not when the message is answered.
            #expect(try await Self.until { said.answer == .cancelAuthenticationChallenge })
            if behindAMessage { PageDialogSheet.debugConfirm() }
            try await Task.sleep(for: .milliseconds(200))
            #expect(!PageDialogSheet.isUp(on: page), "asked for a load that was stopped")
        }
    }

    /// Both ask for the same sign-in, on the first. That one goes elsewhere, and the other asks for itself.
    @Test func aPageStillWaitingAsksOnceTheOneThatAskedHasGone() async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            let firstAnswer = signIn(on: first, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let secondAnswer = signIn(on: second, in: window)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!PageDialogSheet.isUp(on: second))
            first.loadHTMLString("<title>elsewhere</title>", baseURL: URL(string: "https://example.com/"))
            #expect(try await Self.until { first.title == "elsewhere" })
            try #require(!PageDialogSheet.isUp(on: first), "still over the next page")
            #expect(await firstAnswer.value == .cancelAuthenticationChallenge)
            try #require(try await Self.until { PageDialogSheet.isUp(on: second) }, "never asked")
            PageDialogSheet.debugConfirm()
            #expect(await secondAnswer.value == .useCredential)
        }
    }

    /// A link opened behind the page you're on, to a site that asks: it asks once you go to the tab, and the page comes.
    @Test func aBackgroundTabAsksOnceYouGoToIt() async throws {
        let server = try SignInServer()
        let root = try await server.start()
        defer { server.listener.cancel() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let front = Tab(url: nil, title: "front", spaceID: Library.shared.spaces[0].id)
        manager.adopt([front], in: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        manager.select(front)
        let tab = manager.newTab(url: root.appendingPathComponent("private"), select: false)
        let page = try #require(tab.webView)
        try #require(try await Self.until { PageDialogSheet.isUp(on: page) }, "refused without asking")
        #expect(page.window == nil)
        #expect(!PageDialogSheet.isShowing(in: controller.window))
        manager.select(tab)
        try #require(try await Self.until { PageDialogSheet.isShowing(in: controller.window) }, "never shown")
        try Self.press("Sign In", on: page, filling: ["me", "secret"])
        #expect(try await Self.until { page.title == "signed in" })
    }

    /// At the back, or in a window that's minimized or hidden with Zigzag: the question is there when you're back.
    @Test(arguments: [false, true]) func aPageOutOfSightKeepsItsQuestion(windowHidden: Bool) async throws {
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView)
            if windowHidden { window.orderOut(nil) } else { page.removeFromSuperview() }
            let answer = signIn(on: page, in: window)
            try #require(try await Self.until { PageDialogSheet.isUp(on: page) }, "refused without asking")
            if windowHidden { window.orderBack(nil) } else { window.contentView?.addSubview(page) }
            #expect(PageDialogSheet.isShowing(in: window))
            try Self.press("Sign In", on: page, filling: ["me", "secret"])
            #expect(await answer.value == .useCredential)
        }
    }

    /// A tab at the back that closes takes its question with it, also while an extension is still being asked.
    @Test(arguments: [false, true]) func closingATabAtTheBackEndsItsQuestion(stillAskingExtensions: Bool) async throws {
        let (bridge, _) = bridge(listening: ["slow"]) { bridge, id, request in self.answer(bridge, id, request, [:], after: .milliseconds(400)) }
        if stillAskingExtensions { AuthenticationPrompt.debugExtensions = { await bridge.ask([:], of: ["slow"]) } }
        defer { AuthenticationPrompt.debugExtensions = nil }
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView)
            page.removeFromSuperview()
            let answer = signIn(on: page, in: window)
            if stillAskingExtensions {
                try await Task.sleep(for: .milliseconds(100))
            } else {
                #expect(try await Self.until { PageDialogSheet.isUp(on: page) })
            }
            tabs[0].close()
            #expect(await answer.value == .cancelAuthenticationChallenge)
            #expect(!PageDialogSheet.isUp(on: page))
        }
    }

    /// Either tab can ask first. Its tab goes to the back, and the one left in front asks for itself. What
    /// you give there signs in both.
    @Test(arguments: [false, true]) func aTabLeftInFrontAsksForItself(proxy: Bool) async throws {
        try await Self.sideBySide { window, tabs in
            let pages = try tabs.map { try #require($0.webView) }
            let realm = UUID().uuidString
            let answers = pages.map { signIn(on: $0, in: window, realm: realm, proxy: proxy) }
            try #require(try await Self.until { pages.contains { PageDialogSheet.isUp(on: $0) } })
            let first = try #require(pages.first { PageDialogSheet.isUp(on: $0) })
            let second = try #require(pages.first { $0 !== first })
            try #require(try await Self.until { SharedQuestion.isWaiting(second, on: first) })
            #expect(!PageDialogSheet.isUp(on: second))
            first.removeFromSuperview()
            try #require(try await Self.until { PageDialogSheet.isUp(on: second) }, "waits on a question out of sight")
            #expect(PageDialogSheet.isUp(on: first))
            try Self.press("Sign In", on: second, filling: ["me", "secret"])
            for answer in answers { #expect(await answer.value == .useCredential) }
            #expect(!PageDialogSheet.isUp(on: first))
        }
    }

    /// A pane enlarged over the one that asks for both would wait on a sheet behind it: it asks for itself.
    @Test func aPaneEnlargedOverTheOneThatAsksAsksForItself() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let tabs = (0..<2).map { _ in manager.newTab(url: URL(string: "about:blank"), select: false) }
        manager.makeSplit(tabs[0], with: tabs[1])
        let pages = tabs.map { $0.ensureWebView() }
        for page in pages { page.loadHTMLString("<title>router</title>", baseURL: URL(string: "http://127.0.0.1:8123/")) }
        #expect(try await Self.until { pages.allSatisfy { $0.title == "router" && !$0.isLoading } })
        let realm = UUID().uuidString
        let answers = pages.map { signIn(on: $0, in: window, realm: realm) }
        // Both challenges start together. Either pane can ask first.
        try #require(try await Self.until { pages.contains { PageDialogSheet.isUp(on: $0) } })
        let asking = PageDialogSheet.isUp(on: pages[0]) ? 0 : 1
        let other = 1 - asking
        #expect(!PageDialogSheet.isUp(on: pages[other]))
        controller.toggleZoom(tabs[other])
        #expect(controller.root.zoomedPane == other)
        try #require(try await Self.until { PageDialogSheet.isUp(on: pages[other]) }, "waits on a question behind it")
        try Self.press("Sign In", on: pages[other], filling: ["me", "secret"])
        for answer in answers { #expect(await answer.value == .useCredential) }
        #expect(!PageDialogSheet.isUp(on: pages[asking]))
    }

    /// A pop-up that's minimized or hidden can't ask for itself: it goes on with what you enter in the tab that asks. Back
    /// in sight, it asks.
    @Test(arguments: [false, true]) func aHiddenPopUpWaitsOnTheTabThatAsks(shownAgain: Bool) async throws {
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView)
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = page.configuration.websiteDataStore
            let popup = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: nil, opener: nil)
            let controller = try #require(PopupWindowController.all.first { $0.webView === popup }), popupWindow = try #require(controller.window)
            defer { popupWindow.close() }
            popup.loadHTMLString("<title>router</title>", baseURL: URL(string: "http://127.0.0.1:8123/"))
            #expect(try await Self.until { popup.title == "router" })
            popupWindow.orderOut(nil)
            let answer = signIn(on: page, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: page) })
            let popupAnswer = signIn(on: popup, in: popupWindow), said = Said()
            Task { said.answer = await popupAnswer.value }
            try await Task.sleep(for: .milliseconds(200))
            try #require(said.answer == nil, "refused without asking")
            if shownAgain {
                popupWindow.orderBack(nil)
                controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
                try #require(try await Self.until { PageDialogSheet.isUp(on: popup) }, "waits on a question elsewhere")
            }
            try Self.press("Sign In", on: page, filling: ["me", "secret"])
            #expect(await answer.value == .useCredential)
            #expect(await popupAnswer.value == .useCredential)
        }
    }

    /// Cancel on the tab in front is that one's answer only: the one at the back still asks.
    @Test func cancelInFrontLeavesTheTabAtTheBackAsking() async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            let firstAnswer = signIn(on: first, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            first.removeFromSuperview()
            let secondAnswer = signIn(on: second, in: window)
            try #require(try await Self.until { PageDialogSheet.isUp(on: second) }, "waits on a question out of sight")
            try Self.press("Cancel", on: second)
            #expect(await secondAnswer.value == .cancelAuthenticationChallenge)
            try #require(PageDialogSheet.isUp(on: first), "canceled without being asked")
            window.contentView?.addSubview(first)
            try Self.press("Sign In", on: first, filling: ["me", "secret"])
            #expect(await firstAnswer.value == .useCredential)
        }
    }

    private final class Typing: NSView {
        override var acceptsFirstResponder: Bool { true }
    }

    /// Show All Tabs, or an AI app's screenshot, has a tab at the back drawn unseen in the window: its question leaves the
    /// keyboard where you're typing until you go to the tab.
    @Test func aQuestionPicturedOutOfSightLeavesTheKeyboard() async throws {
        try await Self.sideBySide { window, tabs in
            let page = try #require(tabs[0].webView), holder = try #require(tabs[0].pageHolder), content = try #require(window.contentView)
            holder.hold(page)
            let answer = signIn(on: page, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: page) })
            let typing = Typing()
            content.addSubview(typing)
            try #require(window.makeFirstResponder(typing))
            let letGo = try #require(tabs[0].holdOutOfSight(in: content, size: content.bounds.size))
            #expect(page.window === window)
            try await Task.sleep(for: .milliseconds(200))
            try #require(window.firstResponder === typing, "typing went to a sheet out of sight")
            letGo()
            #expect(page.window == nil)
            content.addSubview(holder)
            #expect(try await Self.until { (window.firstResponder as? NSView)?.isDescendant(of: holder) == true })
            try Self.press("Sign In", on: page, filling: ["me", "secret"])
            #expect(await answer.value == .useCredential)
        }
    }

    /// Several links opened behind the page you're on, all to the site that asks: whichever tab you go to asks.
    @Test func tabsAtTheBackEachAskOnceShown() async throws {
        try await Self.sideBySide { window, tabs in
            let pages = try tabs.map { try #require($0.webView) }
            for page in pages { page.removeFromSuperview() }
            let answers = pages.map { signIn(on: $0, in: window) }
            // Either challenge can arrive first. Bring the waiting tab forward.
            try #require(try await Self.until { pages.contains { PageDialogSheet.isUp(on: $0) } })
            let waiting = try #require(pages.first { !PageDialogSheet.isUp(on: $0) })
            window.contentView?.addSubview(waiting)
            try #require(try await Self.until { PageDialogSheet.isUp(on: waiting) }, "waits on a question out of sight")
            #expect(PageDialogSheet.isShowing(in: window))
            try Self.press("Sign In", on: waiting, filling: ["me", "secret"])
            for answer in answers { #expect(await answer.value == .useCredential) }
        }
    }

    /// An extension that says nothing until it's let go.
    @MainActor private final class Pause {
        private var waiting: CheckedContinuation<Void, Never>?
        var isAsked: Bool { waiting != nil }
        func ask() async -> BridgeWebRequest.Answer {
            await withCheckedContinuation { waiting = $0 }
            return .none
        }
        func end() {
            waiting?.resume()
            waiting = nil
        }
    }

    /// What you enter goes to a tab still getting ready to ask, and the site refuses it. That tab doesn't hand it back to
    /// the one you entered it in, which asks again.
    @Test func aRefusedPasswordIsntSentAgainUnasked() async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            second.removeFromSuperview()
            let refused = signIn(on: first, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let pause = Pause()
            AuthenticationPrompt.debugExtensions = { await pause.ask() }
            defer {
                AuthenticationPrompt.debugExtensions = nil
                pause.end()
            }
            let secondAnswer = signIn(on: second, in: window)
            #expect(try await Self.until { pause.isAsked })
            AuthenticationPrompt.debugExtensions = nil
            try Self.press("Sign In", on: first, filling: ["me", "old"])
            #expect(await refused.value == .useCredential)
            let again = signIn(on: first, in: window, failures: 1)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            pause.end()
            #expect(await secondAnswer.value == .useCredential)
            try await Task.sleep(for: .milliseconds(200))
            try #require(PageDialogSheet.isUp(on: first), "sent the refused password again")
            try Self.press("Sign In", on: first, filling: ["me", "secret"])
            #expect(await again.value == .useCredential)
        }
    }

    /// The tab that asks for both closes: the one beside it asks for itself.
    @Test(arguments: [false, true]) func closingTheTabThatAsksLeavesTheOtherToAsk(proxy: Bool) async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            let realm = UUID().uuidString
            let firstAnswer = signIn(on: first, in: window, realm: realm, proxy: proxy)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let secondAnswer = signIn(on: second, in: window, realm: realm, proxy: proxy)
            try await Task.sleep(for: .milliseconds(200))
            tabs[0].close()
            #expect(await firstAnswer.value == .cancelAuthenticationChallenge)
            try #require(try await Self.until { PageDialogSheet.isUp(on: second) }, "never asked")
            try Self.press("Sign In", on: second, filling: ["me", "secret"])
            #expect(await secondAnswer.value == .useCredential)
        }
    }

    /// A download asks over the first page, and the second waits on its answer. The download is stopped, and the page asks
    /// for itself.
    @Test func aPageWaitingOnADownloadsSignInAsksForItself() async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            let download = AskingLoad(over: first)
            let answer = Task {
                await AuthenticationPrompt.respond(to: challenge(), window: window, store: first.configuration.websiteDataStore, page: first, own: download).0
            }
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let waiting = signIn(on: second, in: window)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!PageDialogSheet.isUp(on: second))
            AuthenticationPrompt.end(download)
            try #require(!PageDialogSheet.isUp(on: first), "still asking")
            #expect(await answer.value == .cancelAuthenticationChallenge)
            try #require(try await Self.until { PageDialogSheet.isUp(on: second) }, "never asked")
            PageDialogSheet.debugConfirm()
            #expect(await waiting.value == .useCredential)
        }
    }

    /// The other was stopped too while it waited: nothing asks for it once the first has gone.
    @Test func aWaitingPageStoppedTooNeverAsks() async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            _ = signIn(on: first, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let secondAnswer = signIn(on: second, in: window)
            try await Task.sleep(for: .milliseconds(200))
            tabs[1].stopLoading()
            #expect(PageDialogSheet.isUp(on: first))
            tabs[0].stopLoading()
            try await Task.sleep(for: .milliseconds(200))
            try #require(!PageDialogSheet.isUp(on: second), "asked for a load that was stopped")
            #expect(await secondAnswer.value == .cancelAuthenticationChallenge)
        }
    }

    /// At the back, one waits on the other's question and closes, or is stopped: it's over at once, not once that question
    /// is answered.
    @Test(arguments: [false, true]) func aWaitingPagesRequestEndsWithIt(closed: Bool) async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            for page in [first, second] { page.removeFromSuperview() }
            _ = signIn(on: first, in: window)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let secondAnswer = signIn(on: second, in: window), said = Said()
            Task { said.answer = await secondAnswer.value }
            try await Task.sleep(for: .milliseconds(200))
            #expect(said.answer == nil && !PageDialogSheet.isUp(on: second))
            if closed { tabs[1].close() } else { tabs[1].stopLoading() }
            #expect(try await Self.until { said.answer == .cancelAuthenticationChallenge }, "still waits on the other's question")
            #expect(PageDialogSheet.isUp(on: first))
        }
    }

    /// Both wait on the proxy's sign-in, on the first. That one stops and goes elsewhere, and its answer is still for both.
    @Test func aProxysSignInStaysForEveryPageWaiting() async throws {
        try await Self.sideBySide { window, tabs in
            let first = try #require(tabs[0].webView), second = try #require(tabs[1].webView)
            let realm = UUID().uuidString
            let firstAnswer = signIn(on: first, in: window, realm: realm, proxy: true)
            #expect(try await Self.until { PageDialogSheet.isUp(on: first) })
            let secondAnswer = signIn(on: second, in: window, realm: realm, proxy: true)
            try await Task.sleep(for: .milliseconds(200))
            tabs[0].stopLoading()
            first.loadHTMLString("<title>elsewhere</title>", baseURL: URL(string: "http://localhost:8123/"))
            #expect(try await Self.until { first.title == "elsewhere" })
            try #require(PageDialogSheet.isUp(on: first), "went with the page")
            PageDialogSheet.debugConfirm()
            for answer in [firstAnswer, secondAnswer] { #expect(await answer.value == .useCredential) }
        }
    }

    // MARK: The bridge script's side

    /// bridge.js in a fake extension background with the given permissions; what it sends Zigzag lands in __sent.
    private func script(permissions: [String]) -> JSContext {
        let context = JSContext()!
        let list = "[" + permissions.map { "'\($0)'" }.joined(separator: ", ") + "]"
        context.exceptionHandler = { _, exception in Issue.record("\(exception?.toString() ?? "")") }
        context.evaluateScript("""
        var __timers = [];
        var setTimeout = (f) => { __timers.push(f); return __timers.length; };
        var clearTimeout = () => {}, setInterval = () => 0, clearInterval = () => {};
        var __flush = () => { for (let i = 0; i < 20 && __timers.length; i++) { const t = __timers.splice(0); t.forEach((f) => f()); } };
        // Enough of URL for match patterns.
        var URL = function (address) {
          const parts = /^([a-z]+:)\\/\\/([^/:?#]*)(?::\\d+)?([^?#]*)(\\?[^#]*)?/.exec(address);
          if (!parts) throw new TypeError('Invalid URL');
          this.protocol = parts[1]; this.hostname = parts[2]; this.pathname = parts[3] || '/'; this.search = parts[4] || '';
        };
        const event = () => { const l = []; return { addListener: (f) => l.push(f), removeListener: () => {}, hasListener: (f) => l.includes(f), fire: (...a) => l.map((f) => f(...a)) }; };
        var __sent = [], __listening = [];
        var __native = { onMessage: event(), onDisconnect: event(), postMessage: (m) => { if (m.listen) __listening.push(...m.listen); } };
        var chrome = {
          runtime: { id: 'x', getManifest: () => ({ manifest_version: 3, permissions: \(list) }),
                     sendNativeMessage: (host, m) => { __sent.push(m); return Promise.resolve({ value: null }); }, connectNative: () => __native },
          tabs: { query: () => Promise.resolve([{ id: 41, index: 0, active: false, url: 'http://127.0.0.1:8123/private/page' },
                                               { id: 42, index: 3, active: true, url: 'http://127.0.0.1:8123/private/page' }]) },
        };
        """)
        context.evaluateScript(ExtensionBridgeScript.source)
        return context
    }

    private func signIn(in context: JSContext) -> [[String: Any]] {
        context.evaluateScript("""
        __native.onMessage.fire({ event: 'webRequest.onAuthRequired', args: [{ requestId: 'zigzag-auth-1', url: 'http://127.0.0.1:8123/private/page',
          type: 'main_frame', tabId: -1, isProxy: false, responseHeaders: [{ name: 'WWW-Authenticate', value: 'Basic' }],
          __zigzagTab: { url: 'http://127.0.0.1:8123/private/page', index: 3, active: true } }] });
        """)
        for _ in 0..<5 { context.evaluateScript("__flush()") }
        let sent = context.evaluateScript("JSON.stringify(__sent)").toString() ?? "[]"
        return (try? JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [[String: Any]]) ?? []
    }

    private func answers(_ sent: [[String: Any]]) -> [[String: Any]] {
        sent.filter { $0["ns"] as? String == "webRequest" && $0["fn"] as? String == "authAnswer" }.compactMap { ($0["args"] as? [Any])?.last as? [String: Any] }
    }

    @Test func oneAsyncBlockingListenerAnswersAs1PasswordDoes() {
        // 1Password's Chrome build: asyncBlocking, and it both calls back and returns a promise of the same answer.
        let context = script(permissions: ["webRequest", "webRequestAuthProvider"])
        context.evaluateScript("""
        var __seen = null;
        __zigzagSignIn.add(async (details, callback) => {
          __seen = details;
          const answer = { authCredentials: { username: 'tester', password: 'fake-pass' } };
          if (callback) callback(answer);
          return answer;
        }, { urls: ['<all_urls>'] }, ['asyncBlocking']);
        """)
        #expect(context.evaluateScript("__listening.includes('webRequest.onAuthRequired')").toBool())
        let sent = answers(signIn(in: context))
        #expect(sent.count == 1)
        let given = sent.first?["authCredentials"] as? [String: String]
        #expect(given?["username"] == "tester")
        #expect(given?["password"] == "fake-pass")
        // The tab asking, by the ID its own tabs.query gives; the hint and the headers it didn't ask for are gone.
        #expect(context.evaluateScript("__seen.tabId").toInt32() == 42)
        #expect(context.evaluateScript("'__zigzagTab' in __seen").toBool() == false)
        #expect(context.evaluateScript("'responseHeaders' in __seen").toBool() == false)
    }

    @Test func blockingListenersAndFiltersAreChromes() {
        let context = script(permissions: ["webRequest", "webRequestBlocking"])
        context.evaluateScript("""
        // For another site only: never asked.
        var __other = 0;
        __zigzagSignIn.add(() => { __other++; return { cancel: true }; }, { urls: ['https://*.example.com/*'] }, ['blocking']);
        // Blocking, returning its answer, with the headers it asked for.
        var __headers = null;
        __zigzagSignIn.add((details) => { __headers = details.responseHeaders; return { authCredentials: { username: 'tester', password: 'fake-pass' } }; },
                           { urls: ['http://127.0.0.1/*'], types: ['main_frame'] }, ['blocking', 'responseHeaders']);
        """)
        let sent = answers(signIn(in: context))
        let given = sent.first?["authCredentials"] as? [String: String]
        #expect(given?["username"] == "tester")
        #expect(context.evaluateScript("__other").toInt32() == 0)
        #expect(context.evaluateScript("__headers && __headers[0].name").toString() == "WWW-Authenticate")
    }

    @Test func aListenerWithNothingToSayIsSaidAtOnce() {
        let context = script(permissions: ["webRequest", "webRequestAuthProvider"])
        context.evaluateScript("__zigzagSignIn.add((details, callback) => { callback({}); }, { urls: ['<all_urls>'] }, ['asyncBlocking']);")
        let sent = answers(signIn(in: context))
        #expect(sent.count == 1)
        #expect(sent.first?.isEmpty == true)
    }

    @Test func aCancelIsPassedOn() {
        let context = script(permissions: ["webRequest", "webRequestAuthProvider"])
        context.evaluateScript("__zigzagSignIn.add(() => ({ cancel: true }), { urls: ['<all_urls>'] }, ['blocking']);")
        #expect(answers(signIn(in: context)).first?["cancel"] as? Bool == true)
    }

    @Test func withoutTheSignInPermissionNothingListens() {
        let context = script(permissions: ["webRequest"])
        #expect(context.evaluateScript("typeof __zigzagSignIn").toString() == "undefined")
    }
}
