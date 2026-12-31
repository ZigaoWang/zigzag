import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Dark pages: when a page is drawn dark (the setting, the Mac's appearance and the site's own choice), and that only
/// a page still light after being told dark is preferred gets Zigzag's dark style.
@MainActor
@Suite(.serialized)
struct DarkPagesTests {
    // MARK: Deciding

    @Test func settingAndMacDecideWithoutASiteChoice() {
        #expect(!DarkPages.wants(mode: .off, systemIsDark: false, site: nil))
        #expect(!DarkPages.wants(mode: .off, systemIsDark: true, site: nil))
        #expect(!DarkPages.wants(mode: .system, systemIsDark: false, site: nil))
        #expect(DarkPages.wants(mode: .system, systemIsDark: true, site: nil))
        #expect(DarkPages.wants(mode: .always, systemIsDark: false, site: nil))
        #expect(DarkPages.wants(mode: .always, systemIsDark: true, site: nil))
    }

    @Test func aSiteChoiceWinsOverTheSetting() {
        for mode in DarkPages.Mode.allCases {
            for dark in [false, true] {
                #expect(DarkPages.wants(mode: mode, systemIsDark: dark, site: true))
                #expect(!DarkPages.wants(mode: mode, systemIsDark: dark, site: false))
            }
        }
    }

    @Test func onlyALightPageIsDarkened() {
        #expect(DarkPages.darkens(wants: true, pageIsDark: false))
        // Not looked at yet: darkened from the start, so it never shows white first.
        #expect(DarkPages.darkens(wants: true, pageIsDark: nil))
        #expect(!DarkPages.darkens(wants: true, pageIsDark: true))
        for page in [nil, false, true] as [Bool?] { #expect(!DarkPages.darkens(wants: false, pageIsDark: page)) }
    }

    @Test func everyCombination() {
        // setting × Mac × site choice × page already dark
        for mode in DarkPages.Mode.allCases {
            for macDark in [false, true] {
                for site in [nil, false, true] as [Bool?] {
                    for pageDark in [false, true] {
                        let wanted = site ?? (mode == .always || mode == .system && macDark)
                        let darkened = DarkPages.darkens(wants: DarkPages.wants(mode: mode, systemIsDark: macDark, site: site), pageIsDark: pageDark)
                        #expect(darkened == (wanted && !pageDark), "\(mode) mac dark \(macDark) site \(String(describing: site)) page dark \(pageDark)")
                    }
                }
            }
        }
    }

    // MARK: A site's choice

    private func withDefaults(_ body: () throws -> Void) rethrows {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
        }
        try body()
    }

    @Test func aSiteChoiceCoversItsSubdomainsAndCanBeForgotten() {
        withDefaults {
            DarkPages.mode = .off
            DarkPages.setChoice(true, for: URL(string: "https://www.example.com/a"))
            #expect(DarkPages.sitesOn == ["example.com"])
            #expect(DarkPages.choice(for: URL(string: "https://docs.example.com/")) == true)
            #expect(DarkPages.choice(for: URL(string: "https://example.org/")) == nil)
            #expect(DarkPages.wants(URL(string: "https://example.com/")))
            DarkPages.setChoice(nil, for: URL(string: "https://example.com/"))
            #expect(DarkPages.sitesOn.isEmpty)
            #expect(!DarkPages.wants(URL(string: "https://example.com/")))
        }
    }

    /// A choice is kept as made, the same as the setting or not: the dropdown has Follow Setting to follow it, and Always
    /// chosen while the setting is Always stays Always when the setting changes (#134).
    @Test func aChoiceIsKeptAsMade() {
        withDefaults {
            let url = URL(string: "https://example.com/")
            DarkPages.mode = .always
            DarkPages.setSiteChoice(.on, for: url)
            #expect(DarkPages.sitesOn == ["example.com"] && DarkPages.siteChoice(for: url) == .on)
            DarkPages.mode = .off
            #expect(DarkPages.wants(url))
            DarkPages.setSiteChoice(.off, for: url)
            #expect(DarkPages.sitesOff == ["example.com"] && DarkPages.sitesOn.isEmpty && !DarkPages.wants(url))
            DarkPages.setSiteChoice(.automatic, for: url)
            #expect(DarkPages.sitesOff.isEmpty && DarkPages.sitesOn.isEmpty && DarkPages.siteChoice(for: url) == .automatic)
        }
    }

    /// The dropdown's four choices and the three lists they're kept in, both ways; what older versions kept reads as
    /// the choice it meant.
    @Test func theDropdownsChoicesAreTheListsKept() {
        for choice in DarkPages.SiteChoice.allCases {
            let lists = DarkPages.lists(for: choice)
            #expect(DarkPages.siteChoice(on: lists.on, off: lists.off, forced: lists.forced) == choice)
        }
        // Force kept without On, as Force once was where the setting darkened the site already.
        #expect(DarkPages.siteChoice(on: false, off: false, forced: true) == .force)
        // Off holds over anything else.
        #expect(DarkPages.siteChoice(on: true, off: true, forced: true) == .off)
        withDefaults {
            DarkPages.mode = .off
            DarkPages.sitesForced = ["example.com"]
            let url = URL(string: "https://www.example.com/")
            #expect(DarkPages.siteChoice(for: url) == .force && DarkPages.choice(for: url) == true && DarkPages.wants(url))
            #expect(DarkPages.config(for: nil, url: url)["topForced"] as? Bool == true)
            DarkPages.setSiteChoice(.on, for: url)
            #expect(DarkPages.sitesForced.isEmpty && DarkPages.sitesOn == ["example.com"])
        }
    }

    /// What a page is asked for, light or dark (#134): dark where dark pages are wanted, light when forced (then
    /// darkened); otherwise light for a site turned Off, else the Mac's, never the window's.
    @Test func thePagesLookFollowsTheChoice() {
        #expect(DarkPages.look(wanted: true, forced: false, siteOff: false, systemIsDark: false) == .darkAqua)
        #expect(DarkPages.look(wanted: true, forced: true, siteOff: false, systemIsDark: true) == .aqua)
        #expect(DarkPages.look(wanted: false, forced: false, siteOff: true, systemIsDark: true) == .aqua)
        #expect(DarkPages.look(wanted: false, forced: false, siteOff: false, systemIsDark: true) == .darkAqua)
        #expect(DarkPages.look(wanted: false, forced: false, siteOff: false, systemIsDark: false) == .aqua)
    }

    @Test func aSubdomainsChoiceTakesThePlaceOfItsSites() {
        withDefaults {
            DarkPages.mode = .system
            DarkPages.setChoice(true, for: URL(string: "https://example.com/"))
            DarkPages.setChoice(false, for: URL(string: "https://docs.example.com/"))
            #expect(DarkPages.sitesOn.isEmpty)
            #expect(DarkPages.sitesOff == ["docs.example.com"])
            #expect(DarkPages.choice(for: URL(string: "https://example.com/")) == nil)
        }
    }

    @Test func readsThePageScriptsColors() {
        let color = DarkPages.color(hex: "#1e1e1e")?.usingColorSpace(.sRGB)
        #expect(color.map { abs($0.redComponent - 30.0 / 255) < 0.001 && abs($0.blueComponent - 30.0 / 255) < 0.001 } == true)
        #expect(DarkPages.color(hex: "ffffff") != nil)
        #expect(DarkPages.color(hex: "#fff") == nil)
        #expect(DarkPages.color(hex: "rgb(0, 0, 0)") == nil)
    }

    // MARK: Pages

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// The page script's own view of a page, once it has loaded and been looked at.
    private func state(of html: String) async throws -> [String: Any] {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        DarkPages.mode = .always
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
        DarkPages.attach(to: webView)
        #expect(webView.appearance?.name == .darkAqua)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://dark-pages.test/"))
        }
        try await Task.sleep(for: .milliseconds(300))
        let state = try await webView.callAsyncJavaScript("return window.__zigzagDark.state()", arguments: [:], in: nil, contentWorld: DarkPages.world)
        let engine = try await webView.callAsyncJavaScript("return document.documentElement.getAttribute('data-darkreader-mode') || ''", arguments: [:], in: nil, contentWorld: .page)
        let body = try await webView.callAsyncJavaScript("return getComputedStyle(document.body).backgroundColor", arguments: [:], in: nil, contentWorld: .page)
        var result = state as? [String: Any] ?? [:]
        result["engine"] = engine as? String ?? ""
        result["body"] = body as? String ?? ""
        return result
    }

    @Test func aLightPageIsDarkened() async throws {
        let state = try await state(of: "<html><body style='background:#fff;color:#222'><main><p>Light page</p></main></body></html>")
        #expect(state["darkened"] as? Bool == true)
        #expect(state["native"] as? Bool == false)
        // Dark Reader's dynamic theme, its own dark under the page.
        #expect(state["engine"] as? String == "dynamic")
        #expect(state["body"] as? String == "rgb(24, 26, 27)")
    }

    @Test func aDarkPageIsLeftAlone() async throws {
        let state = try await state(of: "<html><body style='background:#111;color:#eee'><main><p>Dark page</p></main></body></html>")
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
        #expect(state["engine"] as? String == "")
        #expect(state["body"] as? String == "rgb(17, 17, 17)")
    }

    @Test func aPageWithItsOwnDarkThemeUsesIt() async throws {
        let html = """
        <html><head><meta name="color-scheme" content="light dark">
        <style>body { background: #fff; } @media (prefers-color-scheme: dark) { body { background: #181818; color: #ddd; } }</style>
        </head><body><p>Both themes</p></body></html>
        """
        let state = try await state(of: html)
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
    }

    @Test func aPageDeclaringColorSchemeDarkIsLeftAlone() async throws {
        let state = try await state(of: "<html><head><meta name='color-scheme' content='dark'></head><body><p>Dark by declaration</p></body></html>")
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
    }

    /// A page laid out as YouTube's: its dark painted on a full-size custom element over an unpainted root and body,
    /// text colored only where it's set, and a light chip.
    private static func videoSite(rootMarks: String, chip: Bool) -> String {
        """
        <html \(rootMarks)><head><style>
        :root { --base: #0f0f0f; --text: #f1f1f1; }
        body { margin: 0; }
        ytd-app { display: block; min-height: 100vh; background: var(--base); }
        #masthead { position: fixed; top: 0; left: 0; right: 0; height: 56px; background: var(--base); }
        #guide { position: fixed; top: 56px; left: 0; bottom: 0; width: 240px; }
        #contents { margin: 56px 0 0 240px; padding: 24px; display: grid; grid-template-columns: repeat(2, 1fr); gap: 40px 16px; }
        .thumb { height: 90px; border-radius: 12px; background: #272727; }
        .title { color: var(--text); font: 14px sans-serif; }
        #chip { position: fixed; left: 280px; top: 70px; width: 60px; height: 40px; border-radius: 8px; background: #f1f1f1; }
        </style></head><body><ytd-app><div id="masthead"></div>
        <div id="guide"><p class="title">Home</p><p class="title">Shorts</p></div>
        \(chip ? "<div id='chip'></div>" : "")
        <div id="contents">\(String(repeating: "<div><div class='thumb'></div><p class='title'>Video</p></div>", count: 8))</div>
        </ytd-app></body></html>
        """
    }

    /// YouTube marks its dark theme with a `dark` attribute on the root (#712).
    @Test func aPageMarkedDarkByAnAttributeIsLeftAlone() async throws {
        let state = try await state(of: Self.videoSite(rootMarks: "dark darker-dark-theme", chip: true))
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
    }

    /// A dark app on a full-size element over an unpainted root and body is seen by what it draws (#712).
    @Test func aDarkAppOverAnUnpaintedPageIsSeenByWhatItDraws() async throws {
        let state = try await state(of: Self.videoSite(rootMarks: "", chip: false))
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
    }

    /// Twitch marks its dark theme with a `tw-root--theme-dark` class on the root (#712).
    @Test func aPageMarkedDarkByAThemeClassIsLeftAlone() async throws {
        let html = """
        <html class="tw-root--theme-dark"><head><style>
        body { margin: 0; background: #0e0e10; color: #efeff1; min-height: 600px; }
        .card { position: absolute; left: 250px; top: 200px; width: 300px; height: 200px; background: #fff; }
        </style></head><body><p>Live</p><div class="card"></div></body></html>
        """
        let state = try await state(of: html)
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
    }

    /// A light mark beside a dark one, or a light page saying data-theme="light", is still darkened (#712).
    @Test func aLightPageWithALightMarkIsDarkened() async throws {
        for marks in ["data-theme=\"light\"", "class=\"dark\" data-theme=\"light\"", "dark class=\"tw-root--theme-light\""] {
            let state = try await state(of: "<html \(marks)><body style='background:#fff;color:#222;min-height:600px'><p>Light</p></body></html>")
            #expect(state["darkened"] as? Bool == true, "\(marks)")
        }
    }

    /// A light page under a dark overlay (a fixed layer with a small dialog, or a backdrop drawn at half opacity or
    /// none) is still darkened (#712).
    @Test func aLightPageUnderADarkOverlayIsDarkened() async throws {
        let light = "<style>body { margin: 0; background: #fff; color: #222; min-height: 600px; }</style><p>Light</p>"
        let fixed = "<div style='position:fixed;inset:0;background:rgba(0,0,0,.75)'><div style='position:absolute;left:320px;top:240px;width:160px;height:120px;background:#fff'>Over 18?</div></div>"
        let faded = "<div style='position:absolute;left:0;top:0;width:100%;height:100vh;background:#000;opacity:.5'></div>"
        let hidden = "<div style='position:absolute;left:0;top:0;width:100%;height:100vh;background:#000;opacity:0'></div>"
        for overlay in [fixed, faded, hidden] {
            let state = try await state(of: "<html><body>\(light)\(overlay)</body></html>")
            #expect(state["darkened"] as? Bool == true, "\(overlay)")
        }
    }

    /// A dark page with a light frosted bar is left alone: a see-through background isn't judged on its own (#712).
    @Test func aDarkPageWithAFrostedBarIsLeftAlone() async throws {
        let html = """
        <html><body style='margin:0;background:#111;color:#eee;min-height:600px'>
        <div style='position:absolute;left:0;right:0;top:70px;height:60px;background:rgba(255,255,255,.65)'></div><p>Dark</p></body></html>
        """
        let state = try await state(of: html)
        #expect(state["darkened"] as? Bool == false)
        #expect(state["native"] as? Bool == true)
    }

    /// A light page with a dark bar at its top, or a dark first screen over a light rest, is still darkened (#712).
    @Test func aLightPageWithADarkPartIsDarkened() async throws {
        let bar = "<html><body style='margin:0;background:#fff;color:#222'><header style='height:140px;background:#111;color:#eee'>Bar</header><main style='height:1200px'>Light</main></body></html>"
        let hero = "<html><body style='margin:0'><section style='height:100vh;background:#111;color:#eee'>Hero</section><main style='height:1200px'>Light</main></body></html>"
        for html in [bar, hero] {
            let state = try await state(of: html)
            #expect(state["darkened"] as? Bool == true)
        }
    }

    /// A body shorter than the window, its background drawn over all of it: dark is dark, light is darkened.
    @Test func aShortPagesBackgroundCountsForTheWholeWindow() async throws {
        let dark = try await state(of: "<html><body style='background:#101418;color:#eee'><p>Dark</p></body></html>")
        #expect(dark["darkened"] as? Bool == false && dark["native"] as? Bool == true)
        let light = try await state(of: "<html><body style='background:#fff;color:#222'><p>Light</p></body></html>")
        #expect(light["darkened"] as? Bool == true)
    }

    // MARK: What a page says

    private final class Heard: NSObject, WKScriptMessageHandler {
        var messages: [[String: Any]] = []
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any] { messages.append(body) }
        }
    }

    /// What the page script tells Zigzag about a page loaded with dark pages on Always, with these sites turned off.
    private func heard(loading load: (WKWebView) -> Void, sitesOff: [String] = []) async throws -> [[String: Any]] {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
        }
        DarkPages.mode = .always
        DarkPages.sitesOff = Set(sitesOff)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let heard = Heard()
        configuration.userContentController.add(heard, contentWorld: DarkPages.world, name: DarkPages.messageName)
        configuration.userContentController.addUserScript(DarkPages.libraryScript)
        configuration.userContentController.addUserScript(DarkPages.script(for: configuration.websiteDataStore))
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            load(webView)
        }
        try await Task.sleep(for: .milliseconds(300))
        return heard.messages
    }

    /// A page on a site turned off says it isn't darkened: the tab would otherwise keep the darkened look of the page
    /// before it, and the bar above it that look's color.
    @Test func aPageOnASiteTurnedOffSaysItIsNotDarkened() async throws {
        let messages = try await heard(loading: { $0.loadHTMLString("<html><body><p>Light</p></body></html>", baseURL: URL(string: "https://off.test/")) },
                                       sitesOff: ["off.test"])
        #expect(!messages.isEmpty)
        #expect(messages.allSatisfy { $0["darkened"] as? Bool == false })
    }

    @Test func aPictureOnItsOwnSaysItIsNotDarkened() async throws {
        let png = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in NSColor.red.setFill(); rect.fill(); return true }
        let data = try #require(png.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
        let messages = try await heard(loading: { $0.load(data, mimeType: "image/png", characterEncodingName: "", baseURL: URL(string: "https://picture.test/a.png")!) })
        #expect(messages.contains { $0["darkened"] as? Bool == false })
        #expect(!messages.contains { $0["darkened"] as? Bool == true })
    }

    /// Back to a page WebKit kept, one opened on its own too: it says its look again, so the bar above it leaves the
    /// dark of the page you were on (#1057).
    @Test func aPageYouGoBackToSaysItsLookAgain() async throws {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        DarkPages.mode = .off
        let picture = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in NSColor.white.setFill(); rect.fill(); return true }
        let png = try #require(picture.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
        let server = try LocalPageServer { _, path in
            switch path {
            case "/picture": LocalPageServer.Reply(headers: ["Content-Type": "image/png"], body: png)
            case "/dark": .html("<!doctype html><html style='background:#101418;color:#eee'><body><p>Dark</p></body></html>")
            default: .html("<!doctype html><body style='background:#fff;color:#111'><p>Light</p></body>")
            }
        }
        defer { server.stop() }
        let start = try await server.start()
        for path in ["light", "picture"] {
            let tab = Tab(url: start, spaceID: UUID())
            tab.isOutsideTabList = true
            defer { tab.close() }
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let webView = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
            webView.owner = tab
            DarkPages.attach(to: webView)
            // The bar's color over a page with nothing dark in it: white.
            func bar() -> String? { Tab.pageColor(dark: tab.darkPage, under: .white, theme: nil).map(DarkPages.hex) }
            func waitFor(_ done: () async -> Bool) async throws -> Bool {
                for _ in 0..<200 {
                    if await done() { return true }
                    try await Task.sleep(for: .milliseconds(50))
                }
                return await done()
            }
            webView.load(URLRequest(url: start.appendingPathComponent(path)))
            let marked = try await waitFor {
                (try? await webView.callAsyncJavaScript("if (document.readyState !== 'complete' || !location.pathname.endsWith(path)) return false; window.kept = true; return true",
                                                        arguments: ["path": path], in: nil, contentWorld: .page)) as? Bool == true
            }
            #expect(marked)
            webView.load(URLRequest(url: start.appendingPathComponent("dark")))
            let dark = try await waitFor { bar() == "#101418" }
            #expect(dark)
            webView.goBack()
            let kept = try await waitFor {
                (try? await webView.callAsyncJavaScript("return window.kept === true", arguments: [:], in: nil, contentWorld: .page)) as? Bool == true
            }
            #expect(kept, "WebKit kept the page")
            let said = try await waitFor { bar() == "#ffffff" }
            #expect(said, "\(path): the bar keeps the dark page's color")
        }
    }

    // MARK: Sites seen dark

    /// Whether a page was darkened from its first moment is something the page can see, so the sites seen dark in
    /// one profile are never given to another's pages, or to a private window's.
    @Test func sitesSeenDarkAreKeptForEachProfile() {
        let one = UUID().uuidString, other = UUID().uuidString
        #expect(DarkPages.nativeScope(of: .nonPersistent()) == nil)
        #expect(DarkPages.nativeScope(of: .default()) == "default")
        let dark = DarkPages.State(darkened: false, native: true, color: nil, site: "seen-dark-\(UUID().uuidString).test")
        #expect(DarkPages.learn(dark, in: one))
        #expect(DarkPages.nativeSites(in: one).contains(dark.site))
        #expect(!DarkPages.nativeSites(in: other).contains(dark.site))
        // A private window learns nothing and is given nothing.
        #expect(!DarkPages.learn(dark, in: nil))
        #expect(DarkPages.nativeSites(in: nil).isEmpty)
        #expect((DarkPages.config(for: .nonPersistent())["native"] as? [String])?.isEmpty == true)
        // Seen light again, it leaves that profile's list.
        #expect(DarkPages.learn(DarkPages.State(darkened: true, native: false, color: nil, site: dark.site), in: one))
        #expect(!DarkPages.nativeSites(in: one).contains(dark.site))
    }

    // MARK: Its script among the others (#89)

    /// The page script is known by its first line; a big script that merely talks about it isn't taken for it.
    @Test func thePageScriptIsKnownByItsFirstLine() {
        #expect(DarkPages.isOurs(DarkPages.script(for: nil)))
        let mentions = WKUserScript(source: "// reads window.__zigzagDark\n" + String(repeating: "x", count: 1000),
                                    injectionTime: .atDocumentStart, forMainFrameOnly: true)
        #expect(!DarkPages.isOurs(mentions))
    }

    /// A new tab next to a megabyte of other scripts gets its page script at once, and only one, however often it's
    /// put in: telling the scripts apart once searched every one of them and held each new tab up.
    @Test func puttingTheScriptInIsQuickAndLeavesOne() {
        withDefaults {
            DarkPages.mode = .always
            let configuration = WKWebViewConfiguration()
            let big = WKUserScript(source: "/* other */" + String(repeating: "let a = 1; // window.__zigzag\n", count: 40_000),
                                   injectionTime: .atDocumentStart, forMainFrameOnly: false)
            for _ in 0..<4 { configuration.userContentController.addUserScript(big) }
            let webView = WKWebView(frame: .zero, configuration: configuration)
            DarkPages.attach(to: webView)
            let started = Date()
            for _ in 0..<5 { DarkPages.attach(to: webView) }
            let each = Date().timeIntervalSince(started) / 5
            let scripts = configuration.userContentController.userScripts
            // The page script, Dark Reader and its proxy, once each.
            #expect(scripts.filter(DarkPages.isOurs).count == 3)
            #expect(scripts.count == 7)
            #expect(each < 0.05, "attaching took \(Int(each * 1000)) ms")
            // Where dark pages aren't wanted, Dark Reader isn't put in at all: only the plain script, for the top page,
            // which says how the page looks for the bar above it (#134).
            DarkPages.mode = .off
            DarkPages.attach(to: webView)
            let plain = configuration.userContentController.userScripts.filter(DarkPages.isOurs)
            #expect(plain.count == 1 && plain.allSatisfy(\.isForMainFrameOnly))
            #expect(plain.allSatisfy { $0.source.count < 100_000 })
            DarkPages.mode = .always
        }
    }

    /// Dark Reader is one script every web view shares; each view's own page script holds only the choices, so a tab
    /// doesn't carry its own copy of Dark Reader's few hundred kilobytes.
    @Test func darkReaderIsOneScriptSharedByEveryWebView() {
        withDefaults {
            DarkPages.mode = .always
            let webViews = (0..<2).map { _ in WKWebView(frame: .zero, configuration: WKWebViewConfiguration()) }
            for webView in webViews { DarkPages.attach(to: webView) }
            for webView in webViews {
                let ours = webView.configuration.userContentController.userScripts.filter(DarkPages.isOurs)
                #expect(ours.contains { $0 === DarkPages.libraryScript })
                #expect(ours.allSatisfy { $0 === DarkPages.libraryScript || $0.source.count < 100_000 })
            }
            #expect(DarkPages.libraryScript.source.count > 100_000)
        }
    }

    @Test func aClosedTabStopsFollowingSiteChangesWhileItsViewIsStillHeld() {
        withDefaults {
            DarkPages.mode = .always
            let url = URL(string: "http://localhost:1/")!
            let tab = Tab(url: url, spaceID: UUID())
            let page = tab.ensureWebView()
            #expect(page.appearance?.name == .darkAqua)
            tab.close()
            DarkPages.setSiteChoice(.off, for: url)
            #expect(page.appearance?.name == .darkAqua)
        }
    }

    /// Zigzag Mini's page (#225) is a tab's like any other: with no choice for its site it follows the setting, and
    /// the choice made in its Site Controls applies to it at once.
    @Test func zigzagMinisPageFollowsTheSettingAndItsSitesChoice() {
        withDefaults {
            DarkPages.mode = .always
            let tab = Tab(url: URL(string: "http://localhost:1/"), spaceID: UUID())
            tab.isOutsideTabList = true
            let webView = tab.ensureWebView()
            defer { tab.close() }
            #expect(DarkPages.choice(for: tab.url) == nil)
            #expect(webView.appearance?.name == .darkAqua)
            // Dark Reader, its proxy and the page script, not the plain script.
            #expect(webView.configuration.userContentController.userScripts.filter(DarkPages.isOurs).count == 3)
            DarkPages.setSiteChoice(.off, for: tab.url)
            #expect(webView.appearance?.name == .aqua)
            DarkPages.mode = .off
            DarkPages.setSiteChoice(.on, for: tab.url)
            #expect(webView.appearance?.name == .darkAqua)
            DarkPages.setSiteChoice(.automatic, for: tab.url)
            // Following the Mac, as a site not turned Off does: light on a light Mac, dark on a dark one.
            #expect(webView.appearance?.name == (DarkPages.systemIsDark ? .darkAqua : .aqua))
        }
    }

    // MARK: A page on its way

    private final class OnItsWay: NSObject, WKNavigationDelegate {
        var started: (() -> Void)?
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { started?(); started = nil }
        // As Tab's own delegate does.
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { DarkPages.pageCommitted(in: webView) }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// A page whose look changed while it loaded in a process of its own (another site's) gets that look: WebKit
    /// told only the page before it, which left the new one light under a dark web view.
    @Test func aLookChangedWhileAPageIsOnItsWayReachesIt() async throws {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        DarkPages.mode = .off
        let there = URL(string: "https://on-its-way.test/")!
        DarkPages.setSiteChoice(.off, for: there)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        DarkPages.attach(to: webView)
        let loading = OnItsWay()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<p>Before</p>", baseURL: URL(string: "https://before.test/"))
        }
        // The site turned on once its page is on its way.
        loading.started = { DarkPages.setSiteChoice(.on, for: there) }
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<p>After</p>", baseURL: there)
        }
        #expect(webView.appearance?.name == .darkAqua)
        let dark = try await webView.callAsyncJavaScript("return matchMedia('(prefers-color-scheme: dark)').matches", arguments: [:], in: nil, contentWorld: .page)
        #expect(dark as? Bool == true)
        try await Task.sleep(for: .milliseconds(300))
        let state = try await webView.callAsyncJavaScript("return window.__zigzagDark.state()", arguments: [:], in: nil, contentWorld: DarkPages.world)
        #expect((state as? [String: Any])?["wanted"] as? Bool == true)
    }

    // MARK: The Mac's look

    /// Whether the page at `webView` matches `prefers-color-scheme: dark`, as a site's script and an extension's see it.
    private func prefersDark(_ webView: WKWebView) async throws -> [Bool?] {
        let page = try await webView.callAsyncJavaScript("return matchMedia('(prefers-color-scheme: dark)').matches", arguments: [:], in: nil, contentWorld: .page)
        let other = try await webView.callAsyncJavaScript("return matchMedia('(prefers-color-scheme: dark)').matches", arguments: [:], in: nil, contentWorld: .world(name: "an-extension"))
        return [page as? Bool, other as? Bool]
    }

    /// A page's light or dark follows the Mac as it changes, in a tab in front or behind, and whatever the window's
    /// own look (a light space on a dark Mac), with dark pages off and on When the Mac is dark (#593).
    @Test func aPagesLightOrDarkFollowsTheMacLive() async throws {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        let savedLook = NSApp.appearance
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            NSApp.appearance = savedLook
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        for mode in [DarkPages.Mode.off, .system] {
            DarkPages.mode = mode
            NSApp.appearance = NSAppearance(named: .darkAqua)
            let shown = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
            let behind = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: .aqua)
            window.contentView?.addSubview(shown)
            for webView in [shown, behind] {
                DarkPages.attach(to: webView)
                let loading = OnItsWay()
                webView.navigationDelegate = loading
                await withCheckedContinuation { done in
                    loading.done = done
                    webView.loadHTMLString("<p>Follows</p>", baseURL: URL(string: "https://follows-the-mac.test/"))
                }
            }
            for webView in [shown, behind] { #expect(try await prefersDark(webView) == [true, true], "\(mode)") }
            NSApp.appearance = NSAppearance(named: .aqua)
            for _ in 0..<40 where try await prefersDark(behind) != [false, false] { try await Task.sleep(for: .milliseconds(50)) }
            for webView in [shown, behind] { #expect(try await prefersDark(webView) == [false, false], "\(mode)") }
            NSApp.appearance = NSAppearance(named: .darkAqua)
            for _ in 0..<40 where try await prefersDark(behind) != [true, true] { try await Task.sleep(for: .milliseconds(50)) }
            for webView in [shown, behind] { #expect(try await prefersDark(webView) == [true, true], "\(mode)") }
        }
    }

    /// An extension's popup reads the Mac's light or dark, not its window's: a light space on a dark Mac told Dark
    /// Reader the system was light (#593).
    @available(macOS 15.4, *)
    @Test func anExtensionsPopupFollowsTheMacNotItsWindow() async throws {
        let savedLook = NSApp.appearance
        defer { NSApp.appearance = savedLook }
        for (mac, space) in [(NSAppearance.Name.darkAqua, NSAppearance.Name.aqua), (.aqua, .darkAqua)] {
            NSApp.appearance = NSAppearance(named: mac)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: space)
            let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 400), configuration: WKWebViewConfiguration())
            window.contentView?.addSubview(popup)
            let loading = OnItsWay()
            popup.navigationDelegate = loading
            await withCheckedContinuation { done in
                loading.done = done
                popup.loadHTMLString("<p>Popup</p>", baseURL: URL(string: "https://popup.test/"))
            }
            let dark = mac == .darkAqua
            // Before, the window's look.
            #expect(try await prefersDark(popup) == [!dark, !dark], "\(mac.rawValue)")
            ExtensionHost.followsTheMac(popup)
            for _ in 0..<40 where try await prefersDark(popup) != [dark, dark] { try await Task.sleep(for: .milliseconds(50)) }
            #expect(try await prefersDark(popup) == [dark, dark], "\(mac.rawValue)")
        }
    }
}


// MARK: #794: the choices a page is given are for its address

/// A page's choices — whether it's darkened, its site's own fixes, its own dark — are the ones for the address it's
/// going to, known before its web view has one (#794): a tab made for an address knows it, the web view made for the
/// tab's first page doesn't. And a page already dark takes its site's fixes when they change: Dark Reader is started
/// with the fixes it is given, and a page darkened with another address's fixes (or none) stayed so until dark pages
/// were turned off and on, which started Dark Reader again.
@MainActor
@Suite(.serialized)
struct DarkPages794Tests {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private func withDefaults(_ body: () throws -> Void) rethrows {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        try body()
    }

    /// A tab's web view as `ensureWebView` makes it: the tab owns it, the page scripts go in, and no page is asked for
    /// yet, so the web view has no address of its own.
    private func firstWebView(of tab: Tab) -> (BrowserWebView, WKWebViewConfiguration) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        webView.owner = tab
        DarkPages.attach(to: webView)
        return (webView, configuration)
    }

    /// Dark Reader's own sheet for a site's fixes.
    private func overrideCSS(_ webView: WKWebView) async throws -> String {
        let css = try await webView.callAsyncJavaScript(
            "return (document.head && document.head.querySelector('style.darkreader--override')?.textContent) || ''",
            arguments: [:], in: nil, contentWorld: .page) as? String
        return css ?? ""
    }

    /// A page is darkened before its site's fixes are known (the first document of a tab, #794), then given them: Dark
    /// Reader is started again with the new fixes, rather than left with the ones it began with.
    @Test func aDarkPageIsDrawnWithFixesThatChange() async throws {
        let name = "DarkPagesTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        DarkPages.mode = .always
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        DarkPages.attach(to: webView)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<html><body style='background:#fff;color:#222'><main><p>Light page</p></main></body></html>",
                                   baseURL: URL(string: "https://fixes-change.test/")!)
        }
        // Dark Reader's pass, with the fixes for no address the script began with.
        var drawn = false
        for _ in 0..<100 {
            let mode = try await webView.callAsyncJavaScript(
                "return document.documentElement.getAttribute('data-darkreader-mode') || ''",
                arguments: [:], in: nil, contentWorld: .page) as? String
            if mode == "dynamic" { drawn = true; break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(drawn, "Dark Reader drew the page")
        let before = try await overrideCSS(webView)
        #expect(!before.contains("zigzag-794"))
        let fix: [String: Any] = ["css": "#zigzag-794 { background-color: rgb(1, 2, 3) !important; }", "invert": [],
                                  "ignoreInlineStyle": [], "ignoreImageAnalysis": [], "ignoreCSSUrl": []]
        _ = try await webView.callAsyncJavaScript("window.__zigzagDark.set({fix: fix, frameFix: fix})",
                                                  arguments: ["fix": fix], in: nil, contentWorld: DarkPages.world)
        try await Task.sleep(for: .milliseconds(300))
        let after = try await overrideCSS(webView)
        #expect(after.contains("zigzag-794"), "the page took the fixes that changed")
    }

    /// A tab's first page gets the script its address wants, not the one for the web view's no address: dark pages off
    /// everywhere, this site on, and the first document still gets Dark Reader rather than the plain script (#794).
    @Test func aTabsFirstPageGetsTheScriptItsAddressWants() {
        withDefaults {
            DarkPages.mode = .off
            let url = URL(string: "https://first-page.test/")!
            DarkPages.setSiteChoice(.on, for: url)
            let tab = Tab(url: url, spaceID: UUID())
            tab.isOutsideTabList = true
            defer { tab.close() }
            let (webView, configuration) = firstWebView(of: tab)
            #expect(webView.url == nil, "the web view has no address yet")
            // Dark Reader, its proxy and the page script, as for any page where dark pages are wanted.
            #expect(configuration.userContentController.userScripts.filter(DarkPages.isOurs).count == 3)
        }
    }

    /// A tab's first page starts with its site's fixes (#794): the block only IMDb's address gets is in the page script
    /// its first document runs, not only the fixes for every address.
    @Test func aTabsFirstPageStartsWithItsSitesFixes() {
        withDefaults {
            DarkReaderFixes.loadNow()
            #expect(DarkReaderFixes.isRead)
            DarkPages.mode = .always
            let tab = Tab(url: URL(string: "https://www.imdb.com/title/tt0000001/")!, spaceID: UUID())
            tab.isOutsideTabList = true
            defer { tab.close() }
            let (webView, configuration) = firstWebView(of: tab)
            #expect(webView.url == nil, "the web view has no address yet")
            let sources = configuration.userContentController.userScripts.filter(DarkPages.isOurs).map(\.source)
            #expect(sources.contains { $0.contains("ipc-watchlist-ribbon") }, "the site's fixes are in the page script")
        }
    }
}
