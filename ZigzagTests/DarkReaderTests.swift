import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Dark pages on Dark Reader (#134): its site fixes read and matched as Dark Reader does, the theme and ground for
/// Pure black, the bar's color, Force dark, and pages drawn by it: a light one darkened (written in rgb() or in oklch()
/// and light-dark(), as Cloudflare's dashboard is), a dark one and one with its own dark theme left alone, a forced one
/// darkened anyway, frames on their own, and its proxy run in the page's world.
@MainActor
@Suite(.serialized)
struct DarkReaderTests {
    private func withDefaults<T>(_ body: () async throws -> T) async rethrows -> T {
        let name = "DarkReaderTests-\(UUID().uuidString)"
        let saved = DarkPages.defaults
        DarkPages.defaults = UserDefaults(suiteName: name)!
        defer {
            DarkPages.defaults.removeScratchSuite(name)
            DarkPages.defaults = saved
            DarkPages.refreshAll()
        }
        return try await body()
    }

    // MARK: Site fixes

    private static let config = """
    *

    INVERT
    .logo

    CSS
    .everywhere { color: red; }

    ================================

    example.com
    *.example.org

    INVERT
    .a
    .b

    CSS
    .x {
        background: ${white} !important;
    }

    IGNORE INLINE STYLE
    .picker

    ================================

    docs.example.com/guide

    IGNORE IMAGE ANALYSIS
    .hero

    IGNORE CSS URL
    ^https://cdn.example.com/

    ================================

    /^https://regex\\.test/a/

    INVERT
    .r

    ================================

    no-commands.test
    """

    @Test func blocksAreReadAsDarkReaderReadsThem() {
        let fixes = DarkReaderFixes.parse(Self.config)
        #expect(fixes.count == 4)
        #expect(fixes[0].url == ["*"] && fixes[0].invert == [".logo"] && fixes[0].css == ".everywhere { color: red; }")
        #expect(fixes[1].url == ["example.com", "*.example.org"])
        #expect(fixes[1].invert == [".a", ".b"])
        #expect(fixes[1].css == ".x {\n    background: ${white} !important;\n}")
        #expect(fixes[1].ignoreInlineStyle == [".picker"])
        #expect(fixes[2].ignoreImageAnalysis == [".hero"] && fixes[2].ignoreCSSUrl == ["^https://cdn.example.com/"])
        #expect(fixes[3].url == ["/^https://regex\\.test/a/"])
    }

    /// Dark Reader's patterns: a site covers its www, not its other subdomains; "*." covers them; a path narrows it;
    /// "^"/"$" make the host or path exact; a scheme or port must match; slashes make a regular expression.
    @Test func addressesAreMatchedAsDarkReaderMatchesThem() {
        func m(_ url: String, _ pattern: String) -> Bool { DarkReaderFixes.matches(URL(string: url)!, pattern) }
        #expect(m("https://example.com/", "example.com"))
        #expect(m("https://www.example.com/a/b", "example.com"))
        #expect(!m("https://docs.example.com/", "example.com"))
        #expect(m("https://docs.example.com/", "*.example.com"))
        #expect(m("https://a.b.example.com/", "*.example.com"))
        #expect(!m("https://example.net/", "example.com"))
        #expect(m("https://example.com/", "*"))
        #expect(m("https://docs.example.com/guide/intro", "docs.example.com/guide"))
        #expect(!m("https://docs.example.com/api", "docs.example.com/guide"))
        #expect(m("https://docs.example.com/guide", "docs.example.com/guide$"))
        #expect(!m("https://docs.example.com/guide/intro", "docs.example.com/guide$"))
        #expect(m("https://google.co.uk/", "google.*.*"))
        #expect(m("https://github.com/", "github.*"))
        #expect(!m("https://www.example.com/", "^example.com"))
        #expect(m("http://example.com:8080/", "example.com:8080"))
        #expect(!m("http://example.com/", "example.com:8080"))
        #expect(m("https://example.com/", "https://example.com"))
        #expect(!m("http://example.com/", "https://example.com"))
        #expect(m("https://regex.test/a/b", "/^https://regex\\.test/a/"))
        #expect(!m("https://regex.test/b", "/^https://regex\\.test/a/"))
        #expect(!m("https://example.com/", ""))
    }

    /// A page gets the fix for every address, then each block matching it, as one; a frame the one for every address.
    @Test func aPageGetsTheCommonFixAndItsSitesTogether() {
        let fixes = DarkReaderFixes.parse(Self.config)
        let own = DarkReaderFixes.combined(DarkReaderFixes.fixes(for: URL(string: "https://www.example.com/"), in: fixes))
        #expect(own.invert == [".logo", ".a", ".b"])
        #expect(own.css == ".everywhere { color: red; }\n.x {\n    background: ${white} !important;\n}")
        #expect(own.ignoreInlineStyle == [".picker"])
        let docs = DarkReaderFixes.combined(DarkReaderFixes.fixes(for: URL(string: "https://docs.example.com/guide"), in: fixes))
        #expect(docs.invert == [".logo"] && docs.ignoreImageAnalysis == [".hero"])
        #expect(DarkReaderFixes.combined(DarkReaderFixes.fixes(for: nil, in: fixes)).invert == [".logo"])
        #expect(DarkReaderFixes.combined(DarkReaderFixes.fixes(for: URL(string: "https://other.test/"), in: fixes)).css == ".everywhere { color: red; }")
    }

    /// The bundled list: Dark Reader's own, with its fix for every address and its fixes for sites.
    @Test func theBundledFixesAreRead() {
        DarkReaderFixes.loadNow()
        #expect(DarkReaderFixes.isRead)
        let everywhere = DarkReaderFixes.fix(for: nil)
        #expect(!everywhere.invert.isEmpty && !everywhere.css.isEmpty)
        let cloudflare = DarkReaderFixes.fix(for: URL(string: "https://dash.cloudflare.com/login"))
        #expect(cloudflare.invert.count > everywhere.invert.count)
        #expect(cloudflare.css.hasPrefix(everywhere.css))
        #expect(DarkPages.config(for: nil, url: URL(string: "https://dash.cloudflare.com/"))["fix"] as? [String: Any] != nil)
    }

    /// A page's fix from the blocks filed by host label is the one going through every block gives (#984).
    @Test func filedBlocksGiveTheSameFixAsEveryBlock() throws {
        DarkReaderFixes.loadNow()
        let url = try #require(Bundle.main.url(forResource: "darkreader-fixes", withExtension: "config"))
        let list = DarkReaderFixes.parse(try String(contentsOf: url, encoding: .utf8))
        let common = list.filter { $0.url.first == "*" }
        var addresses = [URL(string: "http://127.0.0.1:5555/first")!, URL(string: "https://dash.cloudflare.com/login")!]
        for (n, pattern) in list.flatMap(\.url).enumerated() where n % 25 == 0 && pattern != "*" && !pattern.hasPrefix("/") {
            var text = pattern.replacingOccurrences(of: "^", with: "").replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "*", with: "x")
            if !text.contains("://") { text = "https://" + text }
            if let address = URL(string: text) { addresses.append(address) }
        }
        #expect(addresses.count > 50)
        for address in addresses {
            let site = list.filter { $0.url.first != "*" && $0.url.contains { DarkReaderFixes.matches(address, $0) } }
            #expect(DarkReaderFixes.fix(for: address) == DarkReaderFixes.combined(common + site), "\(address)")
        }
        #expect(DarkReaderFixes.key(for: URL(string: "https://dash.cloudflare.com/")) != DarkReaderFixes.key(for: URL(string: "https://other.test/")))
    }

    // MARK: Theme and ground

    private func gray(_ color: NSColor?) -> Int {
        Int(((color?.usingColorSpace(.sRGB)?.redComponent ?? -1) * 255).rounded())
    }

    @Test func pureBlackIsOffUntilChosenAndIsTheThemesBackground() async {
        await withDefaults {
            #expect(!DarkPages.pureBlack)
            #expect((DarkPages.config(for: nil)["theme"] as? [String: Any])?["darkSchemeBackgroundColor"] as? String == "#181a1b")
            DarkPages.pureBlack = true
            #expect(DarkPages.pureBlack)
            #expect((DarkPages.config(for: nil)["theme"] as? [String: Any])?["darkSchemeBackgroundColor"] as? String == "#000000")
            #expect(DarkPages.config(for: nil)["prepaint"] as? String == DarkPages.prepaintCSS(black: true))
        }
        #expect(gray(DarkPages.background(black: true)) == 0)
        #expect(gray(DarkPages.background(black: false)) == 0x18)
    }

    @Test func thePrepaintIsADarkSchemeAndGroundWithTheBodyClear() {
        let dark = DarkPages.prepaintCSS(black: false)
        #expect(dark.contains(":root { color-scheme: dark !important; background-color: #181a1b !important; }"))
        #expect(dark.contains("body { background-color: transparent !important; }"))
        #expect(DarkPages.prepaintCSS(black: true).contains("background-color: #000000 !important"))
        #expect(DarkPages.prepaintCSS(black: false, color: "#0d1117").contains("#0d1117"))
    }

    /// A web view whose pages are darkened draws no white of WebKit's own under them: before a page has drawn
    /// anything the dark behind it shows instead. Where pages aren't darkened it draws its background as always.
    @Test func aDarkenedWebViewDrawsNoWhiteOfItsOwn() async {
        await withDefaults {
            DarkPages.mode = .always
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: WKWebViewConfiguration())
            DarkPages.attach(to: webView)
            #expect(webView.value(forKey: "drawsBackground") as? Bool == false)
            #expect(gray(webView.underPageBackgroundColor) == 0x18)
            DarkPages.mode = .off
            #expect(webView.value(forKey: "drawsBackground") as? Bool == true)
            // Not darkened, the page is asked for the Mac's look, not the window's (#134).
            #expect(webView.appearance?.name == (DarkPages.systemIsDark ? .darkAqua : .aqua))
        }
    }

    /// Once its page has drawn, a darkened web view draws its background again: left clear, the Mac's classic scroll
    /// bar showed what lay behind the page instead of a track, a light band down a dark page. Going to another site
    /// it's clear again until that page has drawn.
    @Test func aDarkenedPageDrawsItsBackgroundOnceDrawn() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let webView = await page("<html><body style='background:#111;color:#eee;margin:0;min-height:3000px'><p>Dark.</p></body></html>")
            let drawn = await until { webView.value(forKey: "drawsBackground") as? Bool == true }
            #expect(drawn)
            webView.loadHTMLString("<p>Next.</p>", baseURL: URL(string: "https://dark-reader-next.test/"))
            for _ in 0..<600 where webView.url?.host() != "dark-reader-next.test" { try await Task.sleep(for: .milliseconds(5)) }
            #expect(webView.url?.host() == "dark-reader-next.test")
            #expect(webView.value(forKey: "drawsBackground") as? Bool == false)
            let drawnAgain = await until { webView.value(forKey: "drawsBackground") as? Bool == true }
            #expect(drawnAgain)
        }
    }

    // MARK: The bar

    private static let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    private static let dark = NSColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 1)

    /// A page dark on its own colors the bar with its own dark, though its theme color is white; a light page left
    /// alone takes the background under it, else its theme color.
    @Test func aDarkPagesOwnDarkBeatsAWhiteThemeColor() {
        let native = DarkPages.State(darkened: false, native: true, color: Self.dark, site: "example.com")
        #expect(Tab.pageColor(dark: native, under: Self.white, theme: Self.white) == Self.dark)
        let darkened = DarkPages.State(darkened: true, native: false, color: Self.dark, site: "example.com")
        #expect(Tab.pageColor(dark: darkened, under: Self.white, theme: Self.white) == Self.dark)
        let light = DarkPages.State(darkened: false, native: false, color: Self.white, site: "example.com")
        #expect(Tab.pageColor(dark: light, under: nil, theme: Self.white) == Self.white)
        #expect(Tab.pageColor(dark: light, under: Self.dark, theme: Self.white) == Self.dark)
        #expect(Tab.pageColor(dark: nil, under: nil, theme: Self.white) == Self.white)
        let unknown = DarkPages.State(darkened: false, native: true, color: nil, site: "example.com")
        #expect(Tab.pageColor(dark: unknown, under: nil, theme: Self.white) == Self.white)
        // Dark on its own but light at the top, with no dark found to give: no white from it.
        let lightTop = DarkPages.State(darkened: false, native: true, color: Self.white, site: "example.com")
        #expect(Tab.pageColor(dark: lightTop, under: Self.dark, theme: Self.white) == Self.dark)
    }

    /// A page Zigzag darkened never paints the bar light, whatever color its script sent (#250).
    @Test func aDarkenedPageNeverGivesALightBar() {
        let light = DarkPages.State(darkened: true, native: false, color: Self.white, site: "example.com")
        #expect(Tab.pageColor(dark: light, under: Self.white, theme: Self.white).map(DarkPages.isDark) == true)
        let none = DarkPages.State(darkened: true, native: false, color: nil, site: "example.com")
        #expect(Tab.pageColor(dark: none, under: Self.white, theme: Self.white).map(DarkPages.isDark) == true)
    }

    /// With dark pages off, a page dark on its own still says so, and its dark, for the bar above it (#134), from the
    /// plain script with no Dark Reader in it; turned on, Dark Reader's script takes over from it.
    @Test func aDarkPageSaysItsDarkWithDarkPagesOff() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .off
            let html = "<html style='background:#fff'><head><style>body { background: #111; color: #eee; margin: 0; min-height: 600px }</style></head><body><p>Dark.</p></body></html>"
            let webView = await page(html)
            let seen = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(seen)
            let found = try await state(webView)
            #expect(found["plain"] as? Bool == true && found["darkened"] as? Bool == false && found["color"] as? String == "#111111")
            DarkPages.mode = .always
            let tookOver = await until { (try? await state(webView))?["plain"] as? Bool == false }
            #expect(tookOver)
        }
    }

    /// A site that switches its own theme is looked at again (#134): gone light from dark with its own selector,
    /// Dark Reader takes over, even through a fade of its background; back to dark, it steps aside.
    @Test func aSiteSwitchingItsThemeIsDecidedAgain() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html data-theme="dark"><head><style>
            html { transition: background-color .4s, color .4s; }
            html[data-theme=dark] { background: #14161a; color: #e6e6e6; }
            html[data-theme=light] { background: #ffffff; color: #1a1a1a; }
            body { margin: 0; min-height: 600px; }
            </style></head><body><p>Theme.</p></body></html>
            """
            let webView = await page(html)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            _ = try await js(webView, "document.documentElement.dataset.theme = 'light'")
            let darkened = await until(3) { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            _ = try await js(webView, "document.documentElement.dataset.theme = 'dark'")
            let leftAlone = await until(3) {
                let s = try? await state(webView)
                return s?["darkened"] as? Bool == false && s?["native"] as? Bool == true
            }
            #expect(leftAlone)
        }
    }

    private func offScreenWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    /// How a darkened page looked the first time it wasn't dark within `seconds`: let go of, taken for dark on its own, or
    /// drawn light at `part`. Nil when it stayed dark.
    private func lapse(_ webView: WKWebView, at part: String, for seconds: Double) async throws -> String? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            let found = try await state(webView)
            let drawn = try await lightness(webView, "getComputedStyle(document.querySelector('\(part)')).backgroundColor")
            if found["darkened"] as? Bool != true || found["native"] as? Bool != false || drawn > 0.3 { return "\(found), drawn \(drawn)" }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return nil
    }

    private static func fadingPage(_ part: String) -> String {
        """
        <html><head><style>
        body, #app { margin: 0; min-height: 600px; }
        \(part) { background: #fff; color: #111; transition: background-color .3s; }
        #slide { width: 40px; height: 40px; transition: transform 20s linear, opacity 20s linear; }
        #slide::before { content: ''; background: #fff; }
        #slide.on { transform: translateX(100px); opacity: 0; }
        #slide.on::before { background: #c00; transition: background-color 20s linear; }
        </style></head><body><div id="app"><p>Light.</p><div id="slide"></div></div></body></html>
        """
    }

    /// A light page whose background fades is darkened once and stays dark (#1057): switching Zigzag's style off to look
    /// at it sets no fade off, so it isn't taken for dark on its own, let go of and darkened again, over and over.
    @Test(arguments: ["body", "#app"]) func aLightPageThatFadesItsBackgroundStaysDark(_ part: String) async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(Self.fadingPage(part), in: window)
            let darkened = await until { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            let light = try await lapse(webView, at: part, for: 1.5)
            #expect(light == nil, "\(light ?? "")")
        }
    }

    /// Looking at a darkened page leaves what's moving on it to move: a slide, an opacity fade or a color fade of its
    /// ::before under way isn't ended.
    @Test func aSlideGoesOnAsADarkenedPageIsLookedAt() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(Self.fadingPage("body"), in: window)
            let darkened = await until { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            _ = try await js(webView, "document.getElementById('slide').className = 'on'")
            _ = try await webView.callAsyncJavaScript("window.__zigzagDark.check(); return true", arguments: [:], in: nil, contentWorld: DarkPages.world)
            let moving = try await js(webView, "return document.getElementById('slide').getAnimations({ subtree: true }).map((a) => a.transitionProperty).sort().join()") as? String
            #expect(moving == "background-color,opacity,transform")
        }
    }

    /// Dark pages turned off, a page whose background fades is seen light at once, not as the dark it's leaving (#1057).
    @Test func aFadingPageTurnedOffIsSeenLight() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(Self.fadingPage("#app"), in: window)
            let darkened = await until { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            // Its fade to dark is over.
            try? await Task.sleep(for: .milliseconds(400))
            let found = try await webView.callAsyncJavaScript("""
            window.__zigzagDark.set({ on: false, topWanted: false });
            const { darkened, native, color } = window.__zigzagDark.state();
            return [darkened, native, color].join();
            """, arguments: [:], in: nil, contentWorld: DarkPages.world) as? String
            #expect(found == "false,false,#ffffff")
        }
    }

    /// A site that fades from its dark theme to its light one is darkened without its white showing first (#1057), and
    /// stays dark.
    @Test func aSiteFadingToItsLightThemeIsNeverDrawnWhite() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html data-theme="dark"><head><style>
            html { transition: background-color .4s; }
            html[data-theme=dark] { background: #14161a; color: #e6e6e6; }
            html[data-theme=light] { background: #ffffff; color: #1a1a1a; }
            body { margin: 0; min-height: 600px; }
            </style></head><body><p>Theme.</p></body></html>
            """
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(html, in: window)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            _ = try await js(webView, "document.documentElement.dataset.theme = 'light'")
            let darkened = await until(3) { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            let light = try await lapse(webView, at: "html", for: 1)
            #expect(light == nil, "\(light ?? "")")
        }
    }

    /// A dark page whose script animates its background to white is darkened as it turns light, not once it has been drawn
    /// white (#1057), whether the body or an element over it paints the background.
    @Test(arguments: ["body", "#app"]) func aDarkPageAnimatedToLightIsNeverDrawnWhite(_ part: String) async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><style>
            body { margin: 0; }
            \(part) { min-height: 600px; background: var(--bg); color: #888; }
            </style></head><body style="--bg: #111111"><div id="app"><p>Words.</p></div></body></html>
            """
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(html, in: window)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            // Over 400 ms, and no more than a step a frame, so a busy Mac doesn't skip ahead between two looks.
            let brightest = try await js(webView, """
            const ground = getComputedStyle(document.querySelector('\(part)'));
            const start = performance.now();
            let brightest = 0;
            for (let done = 0; done < 1;) {
              await new Promise(requestAnimationFrame);
              done = Math.min(1, done + .04, (performance.now() - start) / 400);
              const v = Math.round(17 + 238 * done);
              document.body.style.setProperty('--bg', `rgb(${v}, ${v}, ${v})`);
              brightest = Math.max(brightest, parseInt(ground.backgroundColor.slice(4)));
            }
            return brightest / 255;
            """) as? Double
            #expect(brightest ?? 1 < 0.75)
            #expect(try await state(webView)["darkened"] as? Bool == true)
        }
    }

    /// With dark pages off, a site switching its theme keeps its fades, and the bar is told the theme's color at once
    /// (#1057).
    @Test func aSitesOwnFadesRunWithDarkPagesOff() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .off
            let html = """
            <html data-theme="dark"><head><style>
            html[data-theme=dark] { background: #14161a; color: #e6e6e6; }
            html[data-theme=light] { background: #ffffff; color: #1a1a1a; }
            body { margin: 0; min-height: 600px; }
            #note { opacity: 0; transition: opacity 20s linear; }
            </style></head><body><p>Theme.</p><p id="note">Light now.</p></body></html>
            """
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(html, in: window)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            // A transparent root also measures as dark on the canvas. Start the fade only after
            // the page has its own opaque background so we measure the theme change, not the load.
            let start = try await js(webView, """
            const root = document.documentElement;
            root.style.transition = 'background-color 20s linear';
            await new Promise(requestAnimationFrame);
            await new Promise(requestAnimationFrame);
            const color = getComputedStyle(root).backgroundColor;
            root.dataset.theme = 'light';
            document.getElementById('note').style.opacity = 1;
            return color;
            """) as? String
            try #require(start == "rgb(20, 22, 26)")
            let light = await until(3) {
                let s = try? await state(webView)
                return s?["native"] as? Bool == false && s?["color"] as? String == "#ffffff"
            }
            #expect(light)
            let fading = try await js(webView, """
            return document.documentElement.getAnimations().some(a => a.transitionProperty === 'background-color');
            """) as? Bool
            #expect(fading == true)
            #expect(try await lightness(webView, "getComputedStyle(document.documentElement).backgroundColor") < 0.5)
            #expect(try await js(webView, "return parseFloat(getComputedStyle(document.getElementById('note')).opacity)") as? Double ?? 1 < 0.5)
        }
    }

    /// With dark pages off, a site that fades its background through a custom property has the bar end on the color it
    /// fades to, not one from halfway (#1057).
    @Test func theBarEndsOnTheColorAFadedPropertyEndsOn() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .off
            let html = """
            <html data-theme="dark"><head><style>
            @property --bg { syntax: '<color>'; inherits: true; initial-value: #111111; }
            html { --bg: #111111; transition: --bg 1s; }
            html[data-theme=light] { --bg: #ffffff; }
            body { margin: 0; min-height: 600px; background: var(--bg); color: #888; }
            </style></head><body><p>Theme.</p></body></html>
            """
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(html, in: window)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            let told = hearWhatIsTold(webView)
            // Between the looks two and five seconds after a page has loaded.
            _ = try await webView.callAsyncJavaScript("""
            const wait = (ms) => new Promise((done) => setTimeout(done, ms));
            await wait(2300);
            const ended = new Promise((done) => addEventListener('transitionend', done, { once: true }));
            document.documentElement.dataset.theme = 'light';
            await Promise.race([ended, wait(2000)]);
            await wait(300);
            """, arguments: [:], in: nil, contentWorld: DarkPages.world)
            #expect(told.colors.last == "#ffffff")
        }
    }

    /// A site that marks its dark theme on the root after load, as YouTube does with `dark`, is let go of (#712).
    @Test func aSiteMarkingItsDarkAfterLoadIsLetGoOf() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><style>
            body { margin: 0; }
            ytd-app { display: block; min-height: 100vh; background: #fff; }
            html[dark] ytd-app { background: #0f0f0f; }
            .title { color: #0f0f0f; font: 14px sans-serif; }
            html[dark] .title { color: #f1f1f1; }
            </style></head><body><ytd-app><p class="title">Video</p></ytd-app></body></html>
            """
            let webView = await page(html)
            let darkened = await until { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            _ = try await js(webView, "document.documentElement.setAttribute('dark', '')")
            let letGo = await until(3) {
                let s = try? await state(webView)
                return s?["darkened"] as? Bool == false && s?["native"] as? Bool == true
            }
            #expect(letGo)
        }
    }

    /// With dark pages off, a dark app drawn over a white page well after it has loaded still gives the bar its dark
    /// (#134), and a site gone light again gives it back.
    @Test func anAppDrawnDarkLateIsSeenWithDarkPagesOff() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .off
            let html = "<html><head><meta name='theme-color' content='#ffffff'><style>body { background: #fff; margin: 0; min-height: 600px }</style></head><body><p>Loading</p></body></html>"
            let webView = await page(html)
            try? await Task.sleep(for: .milliseconds(300))
            #expect(try await state(webView)["native"] as? Bool == false)
            _ = try await js(webView, "const a = document.createElement('div'); a.id = 'app'; a.style.cssText = 'position:fixed;inset:0;background:#15202b;color:#eee'; a.textContent = 'App'; document.body.appendChild(a);")
            let seen = await until(3) { (try? await state(webView))?["color"] as? String == "#15202b" }
            #expect(seen)
            _ = try await js(webView, "document.getElementById('app').remove()")
            let light = await until(3) { (try? await state(webView))?["native"] as? Bool == false }
            #expect(light)
        }
    }

    // MARK: How often a page is looked at

    /// Hears the page script in place of `DarkPages`, for a test counting what it says.
    private final class Told: NSObject, WKScriptMessageHandler {
        var colors: [String] = []
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let color = (message.body as? [String: Any])?["color"] as? String { colors.append(color) }
        }
    }

    private func hearWhatIsTold(_ webView: WKWebView) -> Told {
        let told = Told()
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: DarkPages.messageName, contentWorld: DarkPages.world)
        controller.add(told, contentWorld: DarkPages.world, name: DarkPages.messageName)
        return told
    }

    /// Counts the page script's looks from here on: each reads the page's color-scheme once.
    private func countLooks(_ webView: WKWebView) async throws {
        _ = try await webView.callAsyncJavaScript("""
        const find = document.querySelector.bind(document);
        window.looks = 0;
        document.querySelector = (selector) => { if (selector === 'meta[name="color-scheme"]') window.looks++; return find(selector); };
        return true;
        """, arguments: [:], in: nil, contentWorld: DarkPages.world)
    }

    private func looks(_ webView: WKWebView) async throws -> Int {
        try await webView.callAsyncJavaScript("return window.looks", arguments: [:], in: nil, contentWorld: DarkPages.world) as? Int ?? -1
    }

    /// A page setting its background on every frame isn't looked at whole each time (#1057); the bar still hears its
    /// color as it changes, and the color it ends on.
    @Test(arguments: [DarkPages.Mode.off, .always]) func aPageAnimatingItsBackgroundIsLookedAtNowAndThen(_ mode: DarkPages.Mode) async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = mode
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page("<html><body style='background:#111;color:#eee;margin:0;min-height:600px'><p>Dark.</p></body></html>", in: window)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            let told = hearWhatIsTold(webView)
            try await countLooks(webView)
            _ = try await js(webView, """
            for (let i = 0; i < 120; i++) {
              document.body.style.backgroundColor = `rgb(${20 + i % 40}, 20, 20)`;
              await new Promise(requestAnimationFrame);
            }
            document.body.style.backgroundColor = '#123456';
            """)
            let looked = try await looks(webView)
            #expect(looked > 0 && told.colors.count > 2 * looked, "\(told.colors.count) colors, \(looked) looks")
            let ended = await until(3) { told.colors.last == "#123456" }
            #expect(ended)
        }
    }

    /// Scripts and preloads put in a darkened page's head don't each have it looked at again (#1057); a preload turned
    /// into a style sheet does.
    @Test func onlyWhatChangesTheLookInTheHeadIsLookedAt() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page("<html><head></head><body style='background:#fff;margin:0;min-height:600px'><p>Light.</p></body></html>", in: window)
            let darkened = await until { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            try await countLooks(webView)
            // Between the looks two and five seconds after a page has loaded.
            let looks = try await webView.callAsyncJavaScript("""
            const wait = (ms) => new Promise((done) => setTimeout(done, ms));
            await wait(2300);
            // Observe the delay the mutation requests. A background web view may run a
            // 400 ms timer late, and a periodic check must not pass for the stylesheet check.
            const later = window.setTimeout;
            const delays = [];
            let finish;
            const checked = new Promise(resolve => { finish = resolve; });
            window.setTimeout = (run, ms, ...args) => {
              if (ms !== 400 && ms !== 2000) return later(run, ms, ...args);
              delays.push(ms);
              return later(() => {
                const before = window.looks;
                run(...args);
                finish(window.looks - before);
              }, ms);
            };
            try {
              const before = window.looks;
              for (let i = 0; i < 8; i++) {
                const script = document.createElement('script');
                script.type = 'text/plain';
                document.head.appendChild(script);
                await Promise.resolve();
              }
              const link = document.createElement('link');
              link.rel = 'preload';
              link.as = 'style';
              link.href = 'data:text/css,';
              document.head.appendChild(link);
              await Promise.resolve();
              const scripts = window.looks - before;
              const deferred = delays.slice();
              link.rel = 'stylesheet';
              await Promise.resolve();
              const scheduled = delays.slice();
              const changes = await Promise.race([checked, wait(2500)]);
              return { scripts, deferred, scheduled, changes };
            } finally {
              window.setTimeout = later;
            }
            """, arguments: [:], in: nil, contentWorld: DarkPages.world) as? [String: Any]
            #expect(looks?["scripts"] as? Int == 0)
            #expect(looks?["deferred"] as? [Int] == [2000])
            #expect(looks?["scheduled"] as? [Int] == [2000, 400])
            #expect(looks?["changes"] as? Int == 1)
        }
    }

    /// A page that keeps putting scripts in its head is still looked at for what they draw (#1057).
    @Test func scriptsThatKeepComingDontHoldALookBack() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page("<html><head></head><body style='background:#fff;margin:0;min-height:600px'><p>Light.</p></body></html>", in: window)
            let darkened = await until { (try? await state(webView))?["darkened"] as? Bool == true }
            #expect(darkened)
            try await countLooks(webView)
            // Between the looks two and five seconds after a page has loaded.
            let looked = try await webView.callAsyncJavaScript("""
            const wait = (ms) => new Promise((done) => setTimeout(done, ms));
            await wait(2300);
            const before = window.looks;
            for (let i = 0; i < 11 && window.looks === before; i++) {
              const script = document.createElement('script');
              script.type = 'text/plain';
              document.head.appendChild(script);
              await wait(200);
            }
            return window.looks > before;
            """, arguments: [:], in: nil, contentWorld: DarkPages.world) as? Bool
            #expect(looked == true)
        }
    }

    /// A light view a script draws in a dark page is darkened within half a second, not left white for longer because all
    /// that was seen of it was a script put in the head (#1057).
    @Test func aLightViewAScriptDrawsIsDarkenedSoon() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><style>
            body { margin: 0; }
            #app { min-height: 600px; background: #111; color: #eee; }
            #app.day { background: #fff; color: #111; }
            </style></head><body><div id="app"><p>Words.</p></div></body></html>
            """
            let window = offScreenWindow()
            defer { window.orderOut(nil) }
            let webView = await page(html, in: window)
            let dark = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(dark)
            // Between the looks two and five seconds after a page has loaded.
            let darkened = try await webView.callAsyncJavaScript("""
            const wait = (ms) => new Promise((done) => setTimeout(done, ms));
            await wait(2300);
            const script = document.createElement('script');
            script.textContent = "setTimeout(() => { document.getElementById('app').className = 'day'; }, 100)";
            document.head.appendChild(script);
            await wait(1000);
            return window.__zigzagDark.state().darkened;
            """, arguments: [:], in: nil, contentWorld: DarkPages.world) as? Bool
            #expect(darkened == true)
        }
    }

    /// Past a dark page's edges, its own dark; past any other where dark pages are wanted, the ground.
    @Test func aDarkPageShowsItsOwnDarkPastItsEdges() {
        let ground = DarkPages.background(black: false)
        let native = DarkPages.State(darkened: false, native: true, color: Self.dark, site: "example.com")
        #expect(DarkPages.underPage(native, site: "example.com", ground: ground) == Self.dark)
        #expect(DarkPages.underPage(native, site: "example.org", ground: ground) == ground)
        let forced = DarkPages.State(darkened: true, native: true, color: Self.dark, site: "example.com")
        #expect(DarkPages.underPage(forced, site: "example.com", ground: ground) == ground)
        #expect(DarkPages.underPage(nil, site: "example.com", ground: ground) == ground)
    }

    // MARK: Force dark

    @Test func forceDarkTurnsDarkPagesOnAndGoesWithIt() async {
        await withDefaults {
            DarkPages.mode = .off
            let url = URL(string: "https://www.bing.com/search?q=a")
            DarkPages.setForced(true, for: url)
            #expect(DarkPages.sitesForced == ["bing.com"])
            #expect(DarkPages.isForced(URL(string: "https://cn.bing.com/")))
            #expect(DarkPages.wants(url))
            #expect(DarkPages.config(for: nil, url: url)["sitesForced"] as? [String] == ["bing.com"])
            #expect(DarkPages.config(for: nil, url: url)["topForced"] as? Bool == true)
            DarkPages.setChoice(false, for: url)
            #expect(DarkPages.sitesForced.isEmpty && !DarkPages.wants(url))
            DarkPages.setForced(true, for: url)
            DarkPages.setForced(false, for: url)
            #expect(DarkPages.sitesForced.isEmpty && DarkPages.wants(url))
            DarkPages.setForced(true, for: url)
            DarkPages.forgetAll()
            #expect(DarkPages.sitesForced.isEmpty && DarkPages.sitesOn.isEmpty)
        }
    }

    // MARK: Fetching for it

    @Test func onlyStyleAndPicturesOnTheWebAreFetched() async throws {
        #expect(await DarkPages.fetchable(URL(string: "https://8.8.8.8/a.css")))
        // Localhost and LAN addresses in every resolver spelling.
        for text in ["file:///etc/hosts", "http://localhost:8080/a.css", "http://localhost./a.css", "http://192.168.1.1/a.css", "http://10.0.0.2/a.css",
                     "http://127.1/a.css", "http://2130706433/a.css", "http://0x7f.0.0.1/a.css", "http://0177.0.0.1/a.css", "http://router.lan/a.css",
                     "http://router/a.css", "http://100.64.0.1/a.css", "http://[::1]/a.css", "http://169.254.169.254/latest"] {
            #expect(await !DarkPages.fetchable(URL(string: text)), "\(text)")
        }
        #expect(IconAddress.isPublicName("8.8.8.8"))
        // Unresolvable names go by name only behind a proxy (it resolves itself); local names never, to block DNS rebinding.
        let nowhere = "zigzag-test-\(UUID().uuidString.lowercased()).invalid"
        let unresolved = try #require(URL(string: "https://\(nowhere)/a.css"))
        _ = await IconAddress.addresses(of: nowhere, resolver: { _ in [] })
        #expect(await IconAddress.mayFetchForPage(unresolved, proxied: true))
        #expect(await !IconAddress.mayFetchForPage(unresolved, proxied: false))
        #expect(await DarkPages.fetchable(unresolved, proxied: true))
        #expect(await !IconAddress.mayFetchForPage(try #require(URL(string: "http://zigzag-test-no-such-host.local/a.css")), proxied: true))
        #expect(DarkPages.fetchableType("text/css; charset=utf-8"))
        #expect(DarkPages.fetchableType("image/png"))
        #expect(!DarkPages.fetchableType("text/html"))
        #expect(!DarkPages.fetchableType("application/json"))
        #expect(!DarkPages.fetchableType("") && !DarkPages.fetchableType("text/plain"))
    }

    /// A name checked as public that the connection resolves again to this Mac or its network (DNS rebinding) is refused.
    @Test func aFetchMustConnectToAPublicAddress() {
        for address in ["93.184.216.34:443", "[2606:2800:220:1::1]:443", "2606:2800:220:1::1", "198.18.0.7:443"] {
            #expect(IconAddress.isPublicConnection(address), "\(address)")
        }
        for address in ["127.0.0.1:80", "192.168.1.1:443", "10.0.0.2:443", "169.254.169.254:80", "[::1]:443", "::1", "[fe80::1%en0]:80",
                        "[::ffff:127.0.0.1]:443", "", "example.com:443"] {
            #expect(!IconAddress.isPublicConnection(address), "\(address)")
        }
        #expect(DarkPages.connectedPublicly([("93.184.216.34:443", false, false)]))
        #expect(!DarkPages.connectedPublicly([("93.184.216.34:443", false, false), ("127.0.0.1:443", false, false)]))
        #expect(!DarkPages.connectedPublicly([(nil, false, false)]) && !DarkPages.connectedPublicly([]))
        #expect(DarkPages.connectedPublicly([("127.0.0.1:7890", true, false), (nil, false, true)]))
    }

    /// An SVG picture is drawn for Dark Reader to look at, at its own size (Hacker News's vote arrow); anything else,
    /// or too much, isn't.
    @Test func anSVGIsDrawnForDarkReader() async throws {
        let svg = ##"<svg height="32" viewBox="0 0 32 16" width="32" xmlns="http://www.w3.org/2000/svg"><path d="m2 27 14-29 14 29z" fill="#999"/></svg>"##
        let base64 = try #require(await DarkPages.rasterize("data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()))
        #expect(base64.width == 32 && base64.height == 32)
        let png = try #require(Data(base64Encoded: base64.png))
        #expect(NSBitmapImageRep(data: png)?.pixelsWide == 32)
        let escaped = try #require(await DarkPages.rasterize("data:image/svg+xml," + (svg.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")))
        #expect(escaped.width == 32)
        #expect(await DarkPages.rasterize("data:image/png;base64,iVBORw0KGgo=") == nil)
        #expect(await DarkPages.rasterize("data:image/svg+xml;base64,bm90IGFuIHN2Zw==") == nil)
        #expect(await DarkPages.rasterize("data:image/svg+xml," + String(repeating: "a", count: DarkPages.maxImageBytes)) == nil)
    }

    // MARK: Pages

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// `in window`: off screen, so the page gets its frames and its fades run (in no window they don't).
    private func page(_ html: String, at origin: String = "https://dark-reader-\(UUID().uuidString.prefix(8).lowercased()).test",
                      in window: NSWindow? = nil) async -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.inactiveSchedulingPolicy = .none
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        if let window {
            // Off screen it counts as hidden, and gets no frames, unless WebKit is told not to look.
            let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            if webView.responds(to: occlusion) {
                typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(webView.method(for: occlusion), to: SetBool.self)(webView, occlusion, false)
            }
            window.contentView = webView
            window.orderFrontRegardless()
        }
        DarkPages.attach(to: webView)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: origin + "/"))
        }
        return webView
    }

    private func until(_ seconds: Double = 10, _ condition: () async throws -> Bool) async rethrows -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if try await condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return try await condition()
    }

    private func js(_ webView: WKWebView, _ source: String, in frame: WKFrameInfo? = nil) async throws -> Any? {
        try await webView.callAsyncJavaScript(source, arguments: [:], in: frame, contentWorld: .page)
    }

    private func state(_ webView: WKWebView) async throws -> [String: Any] {
        let json = try await webView.callAsyncJavaScript("return JSON.stringify(window.__zigzagDark.state())", arguments: [:], in: nil, contentWorld: DarkPages.world) as? String
        return try JSONSerialization.jsonObject(with: Data((json ?? "{}").utf8)) as? [String: Any] ?? [:]
    }

    /// The sRGB lightness of a computed color, read by drawing it (oklch() and the rest included).
    private func lightness(_ webView: WKWebView, _ expression: String) async throws -> Double {
        try await js(webView, """
        const c = new OffscreenCanvas(1, 1).getContext('2d', { willReadFrequently: true });
        c.fillStyle = \(expression); c.fillRect(0, 0, 1, 1);
        const d = c.getImageData(0, 0, 1, 1).data;
        return (0.2126 * d[0] + 0.7152 * d[1] + 0.0722 * d[2]) / 255;
        """) as? Double ?? -1
    }

    /// A light page written in oklch() and light-dark(), as Cloudflare's dashboard is: its surfaces come out dark
    /// and its text light, not left as they were (#134).
    @Test func aPageInOklchAndLightDarkIsDarkenedWholly() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><style>
            :root { color-scheme: light; --canvas: light-dark(oklch(98.75% 0 0), oklch(10% 0 0)); --text: light-dark(oklch(21% 0.006 285.885), oklch(97% 0 0)); }
            [data-mode="dark"] { color-scheme: dark; }
            body { background: var(--canvas); color: var(--text); margin: 0; min-height: 600px; font: 16px sans-serif }
            .menu { background: oklch(100% 0 0); color: oklch(20.5% 0 0); padding: 20px; }
            </style></head><body><h1 id="h">Shipping today?</h1><div class="menu" id="menu">Light mode</div></body></html>
            """
            let webView = await page(html)
            let drawn = await until { (try? await js(webView, "return document.documentElement.getAttribute('data-darkreader-mode')") as? String) == "dynamic" }
            #expect(drawn)
            try? await Task.sleep(for: .milliseconds(500))
            #expect(try await lightness(webView, "getComputedStyle(document.body).backgroundColor") < 0.2)
            #expect(try await lightness(webView, "getComputedStyle(document.getElementById('menu')).backgroundColor") < 0.2)
            #expect(try await lightness(webView, "getComputedStyle(document.getElementById('h')).color") > 0.7)
            #expect(try await lightness(webView, "getComputedStyle(document.getElementById('menu')).color") > 0.7)
            let found = try await state(webView)
            #expect(found["darkened"] as? Bool == true && found["native"] as? Bool == false)
        }
    }

    /// A page dark on its own in oklch() is seen as dark, and left alone.
    @Test func aDarkPageInOklchIsLeftAlone() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = "<html><head><style>body { background: oklch(17% 0 0); color: oklch(97% 0 0); min-height: 600px }</style></head><body><p>Dark.</p></body></html>"
            let webView = await page(html)
            let decided = await until { (try? await state(webView))?["native"] as? Bool == true }
            #expect(decided)
            #expect(try await js(webView, "return document.documentElement.hasAttribute('data-darkreader-mode')") as? Bool == false)
        }
    }

    /// Force dark: a page that's dark on its own is drawn by Dark Reader anyway.
    @Test func aForcedPageIsDarkenedThoughItLooksDark() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let origin = "https://forced-\(UUID().uuidString.prefix(8).lowercased()).test"
            DarkPages.setForced(true, for: URL(string: origin))
            let html = "<html><head><meta name='color-scheme' content='dark'></head><body style='background:#111;color:#eee'><p>Dark.</p></body></html>"
            let webView = await page(html, at: origin)
            let drawn = await until { (try? await js(webView, "return document.documentElement.getAttribute('data-darkreader-mode')") as? String) == "dynamic" }
            #expect(drawn)
            try? await Task.sleep(for: .milliseconds(800))
            #expect(try await state(webView)["darkened"] as? Bool == true)
        }
    }

    /// Dark Reader's proxy runs in the page's own world, asked for by an event rather than an inline script a page's
    /// Content-Security-Policy would block.
    @Test func theProxyRunsInThePagesWorldUnderAStrictPolicy() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><meta http-equiv="Content-Security-Policy" content="script-src 'nonce-a'">
            <script nonce="a">window.proxied = false; document.addEventListener('__darkreader__inlineScriptsAllowed', () => { window.proxied = true; });</script>
            </head><body style="background:#fff;color:#111"><p>Strict.</p></body></html>
            """
            let webView = await page(html)
            let proxied = await until { (try? await js(webView, "return window.proxied") as? Bool) == true }
            #expect(proxied)
        }
    }

    /// The event it's asked for with had a fixed name a page could listen for.
    @Test func aPageHearsNoOldProxyEvent() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><script>window.proxied = false; window.heard = [];
            document.addEventListener('__darkreader__inlineScriptsAllowed', () => { window.proxied = true; });
            for (const on of ['00', '01', '10', '11']) document.addEventListener('__zigzag_darkreader_proxy_' + on, () => heard.push(on));</script>
            </head><body style="background:#fff;color:#111"><p>Light.</p></body></html>
            """
            let webView = await page(html)
            let proxied = await until { (try? await js(webView, "return window.proxied") as? Bool) == true }
            #expect(proxied)
            #expect(try await js(webView, "return heard.join()") as? String == "")
        }
    }

    /// A page whose policy lets no image load a data: URL, with the same picture in two rules (Hacker News's vote
    /// arrows): Dark Reader still gets to look at it, and neither rule loses its background.
    @Test func picturesKeepTheirPlaceUnderAStrictImagePolicy() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let svg = ##"<svg height="32" viewBox="0 0 32 16" width="32" xmlns="http://www.w3.org/2000/svg"><path d="m2 27 14-29 14 29z" fill="#999"/></svg>"##
            let icon = "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
            let html = """
            <html><head><meta http-equiv="Content-Security-Policy" content="img-src 'self'"><style>
            body { background: #fff; color: #111; min-height: 600px }
            .arrow { width: 10px; height: 10px; background: url("\(icon)"), linear-gradient(transparent, transparent) no-repeat; background-size: 10px; }
            @media screen { .arrow { background: url("\(icon)"), linear-gradient(transparent, transparent) no-repeat; background-size: 10px; } }
            </style></head><body><p>Strict.</p><div class="arrow" id="a"></div></body></html>
            """
            let webView = await page(html)
            let drawn = await until { (try? await js(webView, "return document.documentElement.getAttribute('data-darkreader-mode')") as? String) == "dynamic" }
            #expect(drawn)
            try? await Task.sleep(for: .milliseconds(1500))
            let image = try await js(webView, "return getComputedStyle(document.getElementById('a')).backgroundImage") as? String ?? ""
            #expect(image.contains("url("), "\(image)")
        }
    }

    /// Dark Reader's first pass runs after a frame is drawn, even in a page that gets no frames (a tab behind others),
    /// and its rough dark meanwhile is taken off once the pass is done.
    @Test func aLightPageIsDrawnRoughlyDarkBeforeDarkReadersPass() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><style>body { background: #fff; color: #111; min-height: 600px }</style>
            </head><body><p>Light.</p></body></html>
            """
            let webView = await page(html)
            let drawn = await until { (try? await js(webView, "return document.documentElement.getAttribute('data-darkreader-mode')") as? String) == "dynamic" }
            #expect(drawn)
            // Taken off once the pass is done.
            let cleared = await until { (try? await js(webView, "return !document.querySelector('.zigzag-dark-fallback')") as? Bool) == true }
            #expect(cleared)
        }
    }

    /// A page drawn dark over a body Dark Reader didn't reach (a style sheet it couldn't read, as on Shopify's
    /// checkout) gives the dark at its top for the bar, not the body's white (#250).
    @Test func aBodyDarkReaderMissedGivesTheDarkAtTheTop() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><meta name="theme-color" content="#ffffff"><style>body { margin: 0 }
            #app { background: #fff; color: #111; min-height: 600px }</style></head>
            <body><div id="app"><header>Store</header><p>Checkout</p></div></body></html>
            """
            let webView = await page(html)
            let drawn = await until { (try? await js(webView, "return document.documentElement.getAttribute('data-darkreader-mode')") as? String) == "dynamic" }
            #expect(drawn)
            try? await Task.sleep(for: .milliseconds(500))
            // A white body Dark Reader leaves alone, as one from a sheet it couldn't read.
            _ = try await js(webView, "const s = document.createElement('style'); s.className = 'darkreader'; s.textContent = 'body { background-color: #fff !important }'; document.head.appendChild(s); return true")
            #expect(try await lightness(webView, "getComputedStyle(document.body).backgroundColor") > 0.9)
            #expect(try await lightness(webView, "getComputedStyle(document.getElementById('app')).backgroundColor") < 0.2)
            _ = try await webView.callAsyncJavaScript("window.__zigzagDark.check(); return true", arguments: [:], in: nil, contentWorld: DarkPages.world)
            let color = try await state(webView)["color"] as? String
            #expect(color.flatMap(DarkPages.color(hex:)).map(DarkPages.isDark) == true, "\(color ?? "none")")
        }
    }

    /// A light frame in a dark page darkens itself; the page around it is left as it is.
    @Test func aLightFrameInADarkPageDarkensItself() async throws {
        try await withDefaults { () async throws in
            DarkPages.mode = .always
            let html = """
            <html><head><meta name="color-scheme" content="dark"><style>body { background: #111; color: #eee }</style></head>
            <body><iframe id="f" style="width:600px;height:300px" srcdoc="<html><body style='background:#fff;color:#111;min-height:280px'><p>Light widget</p></body></html>"></iframe></body></html>
            """
            let webView = await page(html)
            let darkened = await until {
                (try? await js(webView, "const d = document.getElementById('f').contentDocument; return d && d.documentElement.getAttribute('data-darkreader-mode')") as? String) == "dynamic"
            }
            #expect(darkened)
            #expect(try await js(webView, "return document.documentElement.hasAttribute('data-darkreader-mode')") as? Bool == false)
        }
    }
}
