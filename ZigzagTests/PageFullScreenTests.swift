import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Full screen in the page (#168, #462): where a site's full screen goes is the browser's choice (the setting, a
/// site's own choice), and the page script on a real page: the element fills the viewport, the page is told it's in
/// full screen as WebKit would tell it, Esc and exitFullscreen leave, and everything is given back as it was. The
/// expand button is the one explicit hand-off to WebKit's own full screen.
@MainActor
@Suite(.serialized)
struct PageFullScreenTests {
    // MARK: Deciding

    private func withDefaults(_ body: () throws -> Void) rethrows {
        let name = "PageFullScreenTests-\(UUID().uuidString)"
        let saved = PageFullScreen.defaults
        PageFullScreen.defaults = UserDefaults(suiteName: name)!
        defer {
            PageFullScreen.defaults.removeScratchSuite(name)
            PageFullScreen.defaults = saved
        }
        try body()
    }

    @Test func theWholeScreenUntilChanged() {
        withDefaults {
            #expect(PageFullScreen.fill == .screen)
            #expect(PageFullScreen.fills(for: URL(string: "https://www.youtube.com/watch?v=1")) == .screen)
        }
    }

    @Test func aSiteChoiceWinsOverTheSetting() {
        for setting in PageFullScreen.Fill.allCases {
            #expect(PageFullScreen.fills(setting: setting, site: nil) == setting)
            for site in PageFullScreen.Fill.allCases { #expect(PageFullScreen.fills(setting: setting, site: site) == site) }
        }
    }

    @Test func aSiteChoiceCoversItsSubdomainsAndCanBeForgotten() {
        withDefaults {
            PageFullScreen.setChoice(.page, for: URL(string: "https://www.youtube.com/watch?v=1"))
            #expect(PageFullScreen.pageSites == ["youtube.com"])
            #expect(PageFullScreen.defaults.stringArray(forKey: "FullScreenPageSites") == ["youtube.com"])
            #expect(PageFullScreen.choice(for: URL(string: "https://m.youtube.com/")) == .page)
            #expect(PageFullScreen.fills(for: URL(string: "https://youtube.com/")) == .page)
            #expect(PageFullScreen.choice(for: URL(string: "https://notyoutube.com/")) == nil)
            #expect(PageFullScreen.fills(for: URL(string: "https://vimeo.com/")) == .screen)
            PageFullScreen.setChoice(nil, for: URL(string: "https://youtube.com/"))
            #expect(PageFullScreen.pageSites.isEmpty)
            #expect(PageFullScreen.fills(for: URL(string: "https://youtube.com/")) == .screen)
        }
    }

    @Test func aChoiceTheSameAsTheSettingIsntKept() {
        withDefaults {
            PageFullScreen.setChoice(.screen, for: URL(string: "https://example.com/"))
            #expect(PageFullScreen.screenSites.isEmpty)
            PageFullScreen.fill = .page
            PageFullScreen.setChoice(.screen, for: URL(string: "https://example.com/"))
            #expect(PageFullScreen.screenSites == ["example.com"])
            #expect(PageFullScreen.fills(for: URL(string: "https://example.com/")) == .screen)
            #expect(PageFullScreen.fills(for: URL(string: "https://example.org/")) == .page)
            // The other way, the site's choice moves from one list to the other.
            PageFullScreen.fill = .screen
            PageFullScreen.setChoice(.page, for: URL(string: "https://example.com/"))
            #expect(PageFullScreen.screenSites.isEmpty)
            #expect(PageFullScreen.pageSites == ["example.com"])
            PageFullScreen.forgetAll()
            #expect(PageFullScreen.pageSites.isEmpty && PageFullScreen.screenSites.isEmpty)
        }
    }

    @Test func aSubdomainsChoiceReplacesItsParents() {
        withDefaults {
            PageFullScreen.setChoice(.page, for: URL(string: "https://example.com/"))
            PageFullScreen.setChoice(.screen, for: URL(string: "https://video.example.com/"))
            #expect(PageFullScreen.pageSites.isEmpty)
            #expect(PageFullScreen.fills(for: URL(string: "https://video.example.com/")) == .screen)
        }
    }

    @Test func offeredOnWebPagesOutsidePrivateWindows() {
        #expect(PageFullScreen.isOffered(for: URL(string: "https://youtube.com/"), isPrivate: false))
        #expect(!PageFullScreen.isOffered(for: URL(string: "https://youtube.com/"), isPrivate: true))
        #expect(!PageFullScreen.isOffered(for: URL(string: "file:///tmp/a.html"), isPrivate: false))
        #expect(!PageFullScreen.isOffered(for: nil, isPrivate: false))
    }

    @Test func aChoiceChangeTellsTheWindow() {
        withDefaults {
            final class Counter { var value = 0 }
            let heard = Counter()
            let token = PageFullScreen.changed.observe { heard.value += 1 }
            PageFullScreen.fill = .page
            PageFullScreen.setChoice(.page, for: URL(string: "https://example.com/"))
            PageFullScreen.forgetAll()
            token.cancel()
            #expect(heard.value == 3)
        }
    }

    // MARK: The script

    @Test func theScriptIsOurs() {
        let script = PageFullScreen.script()
        #expect(PageFullScreen.isOurs(script))
        #expect(!script.isForMainFrameOnly)
        #expect(script.injectionTime == .atDocumentStart)
        #expect(PageFullScreen.source().hasPrefix(PageFullScreen.scriptMark))
        // The script carries no setting or site list: the browser owns where the page's full screen goes.
        #expect(!PageFullScreen.source().contains("__CONFIG__"))
        #expect(!PageFullScreen.isOurs(WKUserScript(source: "1", injectionTime: .atDocumentStart, forMainFrameOnly: true)))
    }

    @Test func fillingThePageNeedsAClick() async throws {
        let webView = await load(Self.page)
        // Without a user gesture WebKit refuses and the page isn't filled.
        _ = try? await webView.runOwnScript("try { await document.getElementById('player').requestFullscreen(); } catch (e) {} await new Promise(r => setTimeout(r, 10)); return 0",
                                            asFunction: true, world: .page)
        #expect(try await page("return document.getElementById('player').hasAttribute('data-zigzag-fullscreen')", in: webView) as? Bool == false)
        _ = try? await webView.runOwnScript("document.querySelector('video').webkitEnterFullscreen()", world: .page)
        #expect(try await page("return document.querySelector('video').hasAttribute('data-zigzag-fullscreen')", in: webView) as? Bool == false)
    }

    @Test func aFrameWithoutAllowFullscreenCantFillThePage() async throws {
        let inner = "<html><body style='margin:0'><div id='p' style='width:200px;height:100px'>video</div></body></html>"
        let html = """
        <html><body style="margin:0"><iframe id="f" style="width:300px;height:150px" srcdoc="\(inner.replacingOccurrences(of: "'", with: "&#39;"))"></iframe></body></html>
        """
        let webView = await load(html)
        let result = try await page("""
        const f = document.getElementById('f');
        await new Promise(r => { if (f.contentDocument && f.contentDocument.readyState === 'complete') r(); else f.onload = r; });
        try { await f.contentDocument.getElementById('p').requestFullscreen.call(f.contentDocument.getElementById('p')); } catch (e) {}
        // Its message alone, as any frame could send it, doesn't either.
        f.contentWindow.parent.postMessage({ __zigzagFullScreen: 'enter' }, '*');
        f.contentWindow.eval("parent.postMessage({ __zigzagFullScreen: 'enter' }, '*')");
        await new Promise(r => setTimeout(r, 50));
        return [f.hasAttribute('data-zigzag-fullscreen'), document.fullscreenElement === f]
        """, in: webView) as? [Any]
        let values = try #require(result)
        #expect(values[0] as? Bool == false)
        #expect(values[1] as? Bool == false)
    }

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private final class Heard: NSObject, WKScriptMessageHandler {
        var said: [Bool] = []
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let on = message.body as? Bool { said.append(on) }
        }
    }

    /// A page laid out as a video site's is: the player inside a column that has a transform and a stacking order of
    /// its own (which would hold a fixed child inside it), a bar fixed over the page, and a rule for :fullscreen.
    private static let page = """
    <html><head><style>body{margin:0;height:3000px} header{position:fixed;top:0;left:0;right:0;height:56px;z-index:2020;background:#fff}
    #column{position:relative;z-index:1;transform:translateZ(0);margin:80px 40px;width:640px}
    #player{position:relative;width:640px;height:360px;padding:4px} video{width:100%;height:100%}
    #player:fullscreen .bar{color:rgb(1, 2, 3)} #player:-webkit-full-screen .label{color:rgb(4, 5, 6)}</style></head>
    <body><header>Bar</header><div id="column"><div id="player" style="color: red"><video muted></video>
    <div class="bar">Bar</div><div class="label">Label</div></div></div></body></html>
    """

    /// WebKit's own requestFullscreen, captured by the page script before the page runs: a test can see whether a
    /// request was left to WebKit or filled by the script.
    private static let nativeProbe = """
    window.__nativeFullScreenRequests = 0;
    Element.prototype.requestFullscreen = function () {
      window.__nativeFullScreenRequests++;
      return Promise.reject(new Error('WebKit\\'s own full screen'));
    };
    """

    private func load(_ html: String, probe: String? = nil, heard: Heard? = nil) async -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.isElementFullscreenEnabled = true
        if let probe {
            configuration.userContentController.addUserScript(WKUserScript(source: probe, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        configuration.userContentController.addUserScript(PageFullScreen.script())
        if let heard { configuration.userContentController.add(heard, contentWorld: .page, name: PageFullScreen.messageName) }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://videos.test/watch"))
        }
        return webView
    }

    /// The web view at another width, once the page has heard of it.
    private func resize(_ webView: WKWebView, toWidth width: Double) async throws {
        try await page("window.sized = new Promise(r => addEventListener('resize', () => { if (innerWidth === \(Int(width))) r(true); }))", in: webView)
        webView.setFrameSize(NSSize(width: width, height: 700))
        #expect(try await page("return await Promise.race([sized, new Promise(r => setTimeout(r, 5000, false))])", in: webView) as? Bool == true)
    }

    /// A window around `webView`, so a real click can reach the page.
    private func window(around webView: WKWebView) -> NSWindow {
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        return window
    }

    /// A real click on the page, which an app script isn't to the page script.
    private func click(_ webView: WKWebView) async throws {
        let window = try #require(webView.window)
        window.makeFirstResponder(webView)
        let point = webView.convert(NSPoint(x: 500, y: 600), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
        try await Task.sleep(for: .milliseconds(100))
    }

    @discardableResult
    private func page(_ source: String, in webView: WKWebView) async throws -> Any? {
        try await webView.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
    }

    @Test func theElementFillsThePageAndThePageIsTold() async throws {
        let heard = Heard()
        let webView = await load(Self.page, heard: heard)
        let before = try await page("return document.documentElement.outerHTML", in: webView) as? String
        let entered = try await page("""
        window.events = [];
        for (const name of ['fullscreenchange', 'webkitfullscreenchange']) document.addEventListener(name, () => events.push(name + ':' + (document.fullscreenElement && document.fullscreenElement.id)));
        await document.getElementById('player').requestFullscreen();
        const r = document.getElementById('player').getBoundingClientRect();
        const look = getComputedStyle(document.getElementById('player'));
        return [document.fullscreenElement.id, document.webkitFullscreenElement.id, document.webkitIsFullScreen, document.fullscreen,
                r.left, r.top, r.width, r.height, look.position, look.zIndex, events.join(','),
                getComputedStyle(document.querySelector('.bar')).color, getComputedStyle(document.querySelector('.label')).color,
                getComputedStyle(document.getElementById('column')).transform, getComputedStyle(document.body).overflow,
                document.elementFromPoint(500, 20).closest('#player') !== null]
        """, in: webView) as? [Any]
        let values = try #require(entered)
        #expect(values[0] as? String == "player")
        #expect(values[1] as? String == "player")
        #expect(values[2] as? Bool == true)
        #expect(values[3] as? Bool == true)
        #expect((values[4] as? Double) == 0 && (values[5] as? Double) == 0)
        #expect((values[6] as? Double) == 1000 && (values[7] as? Double) == 700)
        #expect(values[8] as? String == "fixed")
        #expect(values[9] as? String == "2147483647")
        #expect(values[10] as? String == "fullscreenchange:player,webkitfullscreenchange:player")
        // The page's own :fullscreen rules, its webkit name too, are matched.
        #expect(values[11] as? String == "rgb(1, 2, 3)")
        #expect(values[12] as? String == "rgb(4, 5, 6)")
        // What held it inside the column is let go of, and it's over the bar fixed above the page.
        #expect(values[13] as? String == "none")
        #expect(values[14] as? String == "hidden")
        #expect(values[15] as? Bool == true)
        #expect(heard.said.last == true)

        let left = try await page("""
        await document.exitFullscreen();
        return [document.fullscreenElement, document.webkitIsFullScreen, events.length, document.documentElement.outerHTML]
        """, in: webView) as? [Any]
        let after = try #require(left)
        #expect(after[0] is NSNull)
        #expect(after[1] as? Bool == false)
        #expect(after[2] as? Int == 4)
        // The page is given back exactly as it was, the player's own style included.
        #expect((after[3] as? String)?.replacingOccurrences(of: #" style="color: red;""#, with: #" style="color: red""#) == before)
        #expect(heard.said.last == false)
    }

    /// Nothing on the page draws over the element, as in WebKit's top layer: here a bar fixed over the page and a
    /// side column with its own stacking order, while the player sits in a sticky column, which a z-index can't undo
    /// (#543).
    @Test func nothingOnThePageDrawsOverTheElement() async throws {
        let html = """
        <html><head><style>body{margin:0;height:3000px} header{position:fixed;top:0;left:0;right:0;height:64px;z-index:1002;background:#fff}
        #main{display:flex;margin-top:80px} #left{position:sticky;top:64px;z-index:1;width:640px}
        #player{position:relative;width:640px;height:360px} video{width:100%;height:100%}
        #right{position:relative;width:350px} #box{position:relative;z-index:11;height:600px;background:#eee}</style></head>
        <body><header>Bar</header><div id="main"><div id="left"><div id="player" style="padding:4px"><video muted></video></div></div>
        <div id="right"><div id="box">Danmaku</div></div></div></body></html>
        """
        let webView = await load(html)
        let result = try await page("""
        const player = document.getElementById('player');
        const look = () => ['padding', 'border', 'overflow', 'color'].map(p => getComputedStyle(player).getPropertyValue(p)).join('|');
        const was = look();
        await player.requestFullscreen();
        const over = (x, y) => document.elementFromPoint(x, y).closest('#player') !== null;
        const inside = [over(500, 20), over(900, 300), over(20, 690), player.matches(':popover-open'), look() === was];
        await document.exitFullscreen();
        return inside.concat([player.hasAttribute('popover'), player.getBoundingClientRect().width])
        """, in: webView) as? [Any]
        let values = try #require(result)
        #expect(values[0] as? Bool == true)
        #expect(values[1] as? Bool == true)
        #expect(values[2] as? Bool == true)
        #expect(values[3] as? Bool == true)
        // The top layer's popover leaves the element looking as it did.
        #expect(values[4] as? Bool == true)
        #expect(values[5] as? Bool == false)
        #expect(values[6] as? Double == 648)
    }

    @Test func escLeavesAndSoDoesZigzag() async throws {
        let webView = await load(Self.page)
        let window = window(around: webView)
        defer { window.close() }
        let viaEsc = try await page("""
        await document.getElementById('player').webkitRequestFullScreen();
        let heard = false;
        document.addEventListener('keydown', () => { heard = true; });
        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
        await new Promise(r => setTimeout(r, 10));
        return [document.webkitFullscreenElement, heard]
        """, in: webView) as? [Any]
        #expect(viaEsc?[0] is NSNull)
        // Esc is the full screen's, as WebKit's is: the page doesn't hear it.
        #expect(viaEsc?[1] as? Bool == false)
        try await click(webView)
        try await page("await document.getElementById('player').requestFullscreen()", in: webView)
        let left = try await webView.evaluateJavaScript(PageFullScreen.exitCall, in: nil, contentWorld: .page) as? Bool
        #expect(left == true)
        #expect(try await page("return document.fullscreenElement", in: webView) is NSNull)
    }

    /// An article scrolled to a player far down, in a box that scrolls too. With html and body as high as the viewport (a
    /// common reset), the page is too short to stay there once the player is lifted out of it. In a wider window it is
    /// shorter altogether.
    private static let article = """
    <!doctype html><html><head><style>html,body{height:100%;margin:0} html{scroll-behavior:smooth} .gap{height:1800px}
    @media (min-width:1200px){.gap{height:500px}} @media (min-width:1500px){.gap{height:700px}} #box{height:400px;overflow:auto} #player{width:640px;height:360px}</style></head><body>
    <div class="gap"></div><div id="box"><div style="height:700px"></div><div id="player"></div></div><div class="gap"></div></body></html>
    """

    @Test func leavingGoesBackToWhereThePageWasScrolled() async throws {
        let webView = await load(Self.article)
        let result = try await page("""
        const box = document.getElementById('box');
        window.scrollTo({ top: 1500, behavior: 'instant' });
        box.scrollTo({ top: 600, behavior: 'instant' });
        await document.getElementById('player').requestFullscreen();
        const inside = [scrollY, box.scrollTop];
        let told = null;
        document.addEventListener('fullscreenchange', () => { told = scrollY; });
        await document.exitFullscreen();
        return inside.concat([scrollY, box.scrollTop, told])
        """, in: webView) as? [Double]
        // The page moved while it was filled, and is back by the time the site hears it left.
        #expect(result == [0, 300, 1500, 600, 1500])
    }

    /// After The Whole Screen the window has its old size only a moment later, and the page can be too short until then:
    /// it is scrolled back once more, unless you scrolled or pressed something first. What the page scrolls itself, a
    /// moment after it hears it left, stays there.
    @Test(arguments: [("", [1500.0, 600.0]), ("window.dispatchEvent(new WheelEvent('wheel'))", [700.0, 600.0]),
                      ("document.dispatchEvent(new KeyboardEvent('keydown', { key: ' ', bubbles: true }))", [700.0, 600.0]),
                      ("window.scrollTo({ top: 300, behavior: 'instant' })", [300.0, 600.0]),
                      ("box.scrollTo({ top: 100, behavior: 'instant' })", [1500.0, 100.0])])
    func thePageIsScrolledBackOnceTheWindowHasItsOldSize(used: String, places: [Double]) async throws {
        let webView = await load(Self.article)
        try await page("""
        window.box = document.getElementById('box');
        window.scrollTo({ top: 1500, behavior: 'instant' });
        box.scrollTo({ top: 600, behavior: 'instant' });
        await document.getElementById('player').requestFullscreen();
        """, in: webView)
        try await resize(webView, toWidth: 1600)
        let left = try await page("""
        let left = null;
        document.addEventListener('fullscreenchange', () => Promise.resolve().then(() => { left = scrollY; \(used); }));
        await document.exitFullscreen();
        return left
        """, in: webView) as? Double
        // Now 700 + 400 + 700 high, seen through 700, and on the way back only 500 + 400 + 500.
        #expect(left == 1100)
        try await resize(webView, toWidth: 1300)
        try await resize(webView, toWidth: 1000)
        #expect(try await page("return [scrollY, box.scrollTop]", in: webView) as? [Double] == places)
    }

    /// A site that goes to the next photo or video while something fills the page: leaving ends where it scrolled to, and
    /// a page at another address isn't given the last one's place.
    @Test(arguments: [("", [1500.0, 600.0]), ("window.scrollTo({ top: 800, behavior: 'instant' })", [800.0, 600.0]),
                      ("box.scrollTo({ top: 100, behavior: 'instant' })", [1500.0, 100.0]),
                      ("history.pushState({}, '', '/watch2')", [1500.0, 300.0])])
    func aPageThatMovedOnWhileFilledKeepsItsPlace(moved: String, places: [Double]) async throws {
        let webView = await load(Self.article.replacingOccurrences(of: "height:100%;", with: ""))
        let result = try await page("""
        const box = document.getElementById('box');
        window.scrollTo({ top: 1500, behavior: 'instant' });
        box.scrollTo({ top: 600, behavior: 'instant' });
        await document.getElementById('player').requestFullscreen();
        \(moved);
        await document.exitFullscreen();
        return [scrollY, box.scrollTop]
        """, in: webView) as? [Double]
        // Without the player in it, the box only scrolls to 300.
        #expect(result == places)
    }

    /// The next lesson's player put in, a single-page site gone back: full screen ends with the element, without the page
    /// asking what is in full screen. What else it adds meanwhile changes nothing.
    @Test(arguments: ["player.remove()", "document.getElementById('column').remove()", "document.body.innerHTML = 'Next lesson'",
                      "document.body.append(player)"])
    func anElementThePageTakesOutLeavesFullScreen(taken: String) async throws {
        let heard = Heard()
        let webView = await load(Self.page, heard: heard)
        let result = try await page("""
        const player = document.getElementById('player');
        let told = 0;
        document.addEventListener('fullscreenchange', () => { told++; });
        await player.requestFullscreen();
        document.body.append(document.createElement('aside'));
        await new Promise(r => setTimeout(r, 10));
        const stayed = player.hasAttribute('data-zigzag-fullscreen');
        \(taken);
        await new Promise(r => setTimeout(r, 10));
        return [stayed, told, getComputedStyle(document.body).overflow, (document.documentElement.outerHTML + player.outerHTML).includes('data-zigzag')]
        """, in: webView) as? [Any]
        let values = try #require(result)
        #expect(values[0] as? Bool == true)
        #expect(values[1] as? Int == 2)
        #expect(values[2] as? String == "visible")
        #expect(values[3] as? Bool == false)
        #expect(heard.said.last == false)
    }

    /// Moving the element closes the popover it fills the page with, which hides it unless the site gives it a display.
    @Test func aPlayerMovedWhereItStillShowsKeepsFilling() async throws {
        let webView = await load(Self.page.replacingOccurrences(of: "#player{", with: "#player{display:flex;"))
        let result = try await page("""
        const player = document.getElementById('player');
        await player.requestFullscreen();
        document.body.append(player);
        await new Promise(r => setTimeout(r, 10));
        const filled = [document.fullscreenElement === player, player.getBoundingClientRect().width === 1000];
        player.remove();
        await new Promise(r => setTimeout(r, 10));
        return filled.concat([document.documentElement.hasAttribute('data-zigzag-fullscreen-page')])
        """, in: webView) as? [Bool]
        #expect(result == [true, true, false])
    }

    /// A web component that keeps its player's frame in a shadow tree, or in one inside another.
    @Test(arguments: [false, true])
    func aFrameInAWebComponentFillsThePage(deep: Bool) async throws {
        let html = """
        <!doctype html><html><head><style>html,body{height:100%;margin:0}</style></head><body><x-embed></x-embed><script>
        let root = document.querySelector('x-embed').attachShadow({ mode: 'open' });
        if (\(deep)) root = root.appendChild(document.createElement('x-inner')).attachShadow({ mode: 'open' });
        root.innerHTML = `<iframe allowfullscreen style="width: 300px; height: 150px"
          srcdoc="<body style='margin:0'><div id='p' style='width:200px;height:100px'>video</div></body>"></iframe>`;
        </script></body></html>
        """
        let webView = await load(html)
        let result = try await page("""
        const until = async (done) => {
          const end = performance.now() + 5000;
          while (!done() && performance.now() < end) await new Promise(r => setTimeout(r, 10));
          return done();
        };
        const size = (element) => { const r = element.getBoundingClientRect(); return [r.width, r.height].join(); };
        const f = root.querySelector('iframe');
        const player = f.contentDocument.getElementById('p');
        await player.requestFullscreen();
        const filled = await until(() => root.fullscreenElement === f && size(player) === '1000,700');
        const inside = [filled, document.fullscreenElement === document.querySelector('x-embed'), size(f) === '1000,700'];
        await f.contentDocument.exitFullscreen();
        return inside.concat([await until(() => !root.fullscreenElement), size(f) === '304,154'])
        """, in: webView) as? [Bool]
        #expect(result == [true, true, true, true, true])
    }

    @Test(arguments: ["f.remove()", "f.contentDocument.getElementById('p').remove()"])
    func aFrameOrWhatFillsItTakenOutLeavesFullScreen(taken: String) async throws {
        let html = """
        <html><body><iframe id="f" allowfullscreen srcdoc="<div id='p'>video</div>"></iframe></body></html>
        """
        let heard = Heard()
        let webView = await load(html, heard: heard)
        let result = try await page("""
        const f = document.getElementById('f');
        const filled = () => document.documentElement.hasAttribute('data-zigzag-fullscreen-page');
        const until = async (done) => {
          const end = performance.now() + 5000;
          while (!done() && performance.now() < end) await new Promise(r => setTimeout(r, 10));
          return done();
        };
        await f.contentDocument.getElementById('p').requestFullscreen();
        const was = await until(filled);
        \(taken);
        return [was, await until(() => !filled())]
        """, in: webView) as? [Bool]
        #expect(result == [true, true])
        #expect(heard.said.last == false)
    }

    /// A player built as a web component inside another: the box that fills the page sits two shadow trees down.
    private static let component = """
    <!doctype html><html><head><style>body{margin:0;height:3000px} @layer site { x-player:fullscreen { color: rgb(1, 1, 1) } }</style></head>
    <body><x-player></x-player><script>
    const outer = document.querySelector('x-player').attachShadow({ mode: 'open' });
    outer.innerHTML = `<style>:host(:fullscreen) #title { color: rgb(2, 2, 2) }</style>
      <div style="transform: translateZ(0px);"><b id="title">Title</b><x-controls></x-controls></div>`;
    const inner = outer.querySelector('x-controls').attachShadow({ mode: 'open' });
    inner.innerHTML = `<style>@layer player { #box:fullscreen #play { color: rgb(3, 3, 3) } } #box { &:fullscreen #mute { color: rgb(4, 4, 4) } }
      :host { display: block; container-type: inline-size } @container (width > 1px) { #box:fullscreen #time { color: rgb(5, 5, 5) } }</style>
      <div id="box" style="color: red; width: 300px; height: 200px;"><video muted></video><b id="play"></b><b id="mute"></b><b id="time"></b><b id="exit"></b></div>`;
    const own = new CSSStyleSheet();
    own.replaceSync('#box:fullscreen #exit { color: rgb(6, 6, 6) }');
    inner.adoptedStyleSheets = [own];
    </script></body></html>
    """

    /// Each tree is told what fills the page as it sees it: its own element, or the component it is in. A player's button
    /// reads its own tree to know whether to leave.
    @Test func aShadowTreeIsToldWhatFillsThePage() async throws {
        let webView = await load(Self.component)
        let result = try await page("""
        const other = document.body.appendChild(document.createElement('div')).attachShadow({ mode: 'open' });
        const box = inner.getElementById('box');
        await box.requestFullscreen();
        const told = [document.fullscreenElement === outer.host, outer.fullscreenElement === inner.host, inner.fullscreenElement === box, other.fullscreenElement === null];
        await document.exitFullscreen();
        return told.concat([outer.fullscreenElement === null, inner.fullscreenElement === null])
        """, in: webView) as? [Bool]
        #expect(result == [true, true, true, true, true, true])
    }

    /// The component's own :fullscreen rules count wherever they are written, and those for the component it is in. The box
    /// looks as it did otherwise, and the trees are given back as they were.
    @Test func aWebComponentsOwnFullScreenStylesAreUsed() async throws {
        let webView = await load(Self.component)
        let result = try await page("""
        const box = inner.getElementById('box');
        const color = (element) => getComputedStyle(element).color;
        const look = () => ['padding', 'border', 'overflow', 'color'].map(p => getComputedStyle(box).getPropertyValue(p)).join('|');
        const trees = () => [document.documentElement.outerHTML, outer.innerHTML, inner.innerHTML, outer.adoptedStyleSheets.length, inner.adoptedStyleSheets.length].join();
        const was = [look(), trees()];
        await box.requestFullscreen();
        const inside = [color(outer.host), color(outer.getElementById('title')), ...['play', 'mute', 'time', 'exit'].map(id => color(inner.getElementById(id))),
                        look() === was[0]];
        await document.exitFullscreen();
        return inside.concat([color(inner.getElementById('exit')), look() === was[0], trees() === was[1]])
        """, in: webView) as? [Any]
        let values = try #require(result)
        let colors = values.prefix(6).compactMap { $0 as? String }
        #expect(colors == (1 ... 6).map { "rgb(\($0), \($0), \($0))" })
        #expect(values[6] as? Bool == true)
        #expect(values[7] as? String == "rgb(255, 0, 0)")
        #expect(values[8] as? Bool == true)
        #expect(values[9] as? Bool == true)
    }

    /// A page WebKit keeps for Back or Forward never starts again, so it gives everything back as it goes.
    @Test func goingToAnotherPageLeavesFullScreen() async throws {
        let heard = Heard()
        let webView = await load(Self.page, heard: heard)
        try await page("await document.getElementById('player').requestFullscreen()", in: webView)
        #expect(heard.said.last == true)
        let left = try await page("""
        window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: true }));
        const player = document.getElementById('player');
        return [document.fullscreenElement, player.hasAttribute('data-zigzag-fullscreen'), getComputedStyle(player).position]
        """, in: webView) as? [Any]
        let values = try #require(left)
        #expect(values[0] is NSNull)
        #expect(values[1] as? Bool == false)
        #expect(values[2] as? String == "relative")
        #expect(heard.said.last == false)
    }

    /// The tab doesn't wait for the page to say so: the one that filled itself may already be asleep in WebKit's cache.
    @Test func aNewPageInTheTabIsNeverInFullScreen() throws {
        let tab = Tab(url: URL(string: "http://127.0.0.1:1/video"), spaceID: UUID())
        let webView = tab.ensureWebView()
        defer { tab.close() }
        tab.isInPageFullScreen = true
        tab.webView(webView, didCommit: nil)
        #expect(!tab.isInPageFullScreen)
    }

    /// Asleep while its page filled, it wakes as any tab does: no expand button over the page that loads.
    @Test func aTabThatFallsAsleepLeavesFullScreen() throws {
        let tab = Tab(url: URL(string: "http://127.0.0.1:1/video"), spaceID: UUID())
        tab.ensureWebView()
        defer { tab.close() }
        tab.isInPageFullScreen = true
        #expect(tab.pageHolder?.showsExpand == true)
        tab.debugSleepNow()
        #expect(!tab.isInPageFullScreen)
        #expect(tab.pageHolder?.showsExpand == false)
    }

    /// A click or key gives one entry, as the spec's consumed user activation: asked again in the same one, from its
    /// fullscreenchange as Esc leaves, or right after its own exit, the page isn't filled and WebKit isn't asked.
    @Test func eachClickOrKeyFillsThePageOnce() async throws {
        let webView = await load(Self.page, probe: Self.nativeProbe)
        let window = window(around: webView)
        defer { window.close() }
        let first = try await page("""
        const player = document.getElementById('player'), video = document.querySelector('video');
        window.errors = 0;
        document.addEventListener('fullscreenerror', () => errors++);
        await player.requestFullscreen();
        let switched = 'filled';
        try { await video.requestFullscreen(); } catch (e) { switched = 'refused'; }
        const stayed = document.fullscreenElement.id;
        let back = 'none';
        document.addEventListener('fullscreenchange', () => {
          if (!document.fullscreenElement && back === 'none') { back = 'asked'; player.requestFullscreen().then(() => { back = 'filled'; }, () => { back = 'refused'; }); }
        }, { once: true });
        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
        // A click the page makes up is no click.
        player.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
        video.webkitEnterFullscreen();
        await new Promise(r => setTimeout(r, 20));
        return [switched, stayed, back, document.fullscreenElement, video.webkitDisplayingFullscreen, errors, window.__nativeFullScreenRequests]
        """, in: webView) as? [Any]
        let values = try #require(first)
        #expect(values[0] as? String == "refused")
        #expect(values[1] as? String == "player")
        #expect(values[2] as? String == "refused")
        #expect(values[3] is NSNull)
        #expect(values[4] as? Bool == false)
        #expect(values[5] as? Int == 2)
        #expect(values[6] as? Int == 0)

        // A real click gives one more.
        try await click(webView)
        let second = try await page("""
        const player = document.getElementById('player');
        await player.requestFullscreen();
        const filled = document.fullscreenElement && document.fullscreenElement.id;
        await document.exitFullscreen();
        let again = 'filled';
        try { await player.requestFullscreen(); } catch (e) { again = 'refused'; }
        return [filled, again, document.fullscreenElement, window.__nativeFullScreenRequests]
        """, in: webView) as? [Any]
        let after = try #require(second)
        #expect(after[0] as? String == "player")
        #expect(after[1] as? String == "refused")
        #expect(after[2] is NSNull)
        #expect(after[3] as? Int == 0)
    }

    @Test func aVideosOwnFullScreenFillsThePageToo() async throws {
        let webView = await load(Self.page)
        let result = try await page("""
        const v = document.querySelector('video');
        const events = [];
        v.addEventListener('webkitbeginfullscreen', () => events.push('begin'));
        v.addEventListener('webkitendfullscreen', () => events.push('end'));
        v.webkitEnterFullscreen();
        const inside = [v.webkitDisplayingFullscreen, document.fullscreenElement === v, getComputedStyle(v).position, getComputedStyle(v).objectFit];
        v.webkitExitFullscreen();
        return inside.concat([v.webkitDisplayingFullscreen, events.join(',')])
        """, in: webView) as? [Any]
        let values = try #require(result)
        #expect(values[0] as? Bool == true)
        #expect(values[1] as? Bool == true)
        #expect(values[2] as? String == "fixed")
        #expect(values[3] as? String == "contain")
        #expect(values[4] as? Bool == false)
        #expect(values[5] as? String == "begin,end")
    }

    /// Whatever the setting says, the page's request is the page script's: The Whole Screen is the browser taking
    /// its own space, not WebKit taking the page to a window of its own (#462).
    @Test func thePageScriptAlwaysFillsThePage() async throws {
        let webView = await load(Self.page, probe: Self.nativeProbe)
        let result = try await page("""
        await document.getElementById('player').requestFullscreen();
        return [document.getElementById('player').hasAttribute('data-zigzag-fullscreen'),
                document.fullscreenElement && document.fullscreenElement.id,
                window.__nativeFullScreenRequests]
        """, in: webView) as? [Any]
        let values = try #require(result)
        #expect(values[0] as? Bool == true)
        #expect(values[1] as? String == "player")
        #expect(values[2] as? Int == 0)
    }

    /// What the script says goes to Zigzag past the page's own stand-in, which never learns where.
    @Test func aPageCantReadHowItsFullScreenIsTold() async throws {
        let heard = Heard()
        let webView = await load(Self.page, heard: heard)
        let read = try await page("""
        const read = [];
        const spy = new Proxy({}, { get: (_, name) => { read.push(String(name)); return { postMessage: () => {} }; } });
        Reflect.defineProperty(window, 'webkit', { value: { messageHandlers: spy }, configurable: true });
        const handler = window.UserMessageHandler && UserMessageHandler.prototype;
        if (handler) handler.postMessage = function () { read.push('postMessage'); };
        await document.getElementById('player').requestFullscreen();
        return read;
        """, in: webView) as? [String]
        #expect(read == [])
        for _ in 0..<200 where heard.said.last != true { try await Task.sleep(for: .milliseconds(10)) }
        #expect(heard.said.last == true)
    }

    /// A pop-up's window has no space of its own: The Whole Screen is WebKit's there, and The Page fills the window.
    @Test(arguments: [PageFullScreen.Fill.screen, .page]) func aPopUpsFullScreenIsWebKits(fill: PageFullScreen.Fill) async throws {
        let name = "PageFullScreenTests-\(UUID().uuidString)"
        let saved = PageFullScreen.defaults
        PageFullScreen.defaults = UserDefaults(suiteName: name)!
        defer {
            PageFullScreen.defaults.removeScratchSuite(name)
            PageFullScreen.defaults = saved
        }
        PageFullScreen.fill = fill
        let configuration = WKWebViewConfiguration()
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.userContentController.addUserScript(WKUserScript(source: Self.nativeProbe, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        // As the page that opened it, whose scripts and messages a pop-up shares.
        PageFullScreen.attach(to: WKWebView(frame: .zero, configuration: configuration))
        let webView = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: nil, opener: nil)
        defer { webView.window?.close() }
        webView.loadHTMLString(Self.page, baseURL: URL(string: "https://videos.test/watch"))
        for _ in 0..<300 {
            if try await page("return document.readyState === 'complete' && !!document.getElementById('player')", in: webView) as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await page("await document.getElementById('player').requestFullscreen()", in: webView)
        for _ in 0..<(fill == .screen ? 200 : 30) {
            if try await page("return window.__nativeFullScreenRequests", in: webView) as? Int == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try await page("return window.__nativeFullScreenRequests", in: webView) as? Int == (fill == .screen ? 1 : 0))
        #expect(try await page("return document.getElementById('player').hasAttribute('data-zigzag-fullscreen')", in: webView) as? Bool == (fill == .page))
    }

    /// The one place WebKit gets the page: the expand button. The script leaves its fill first, then hands the same
    /// element to WebKit's own full screen.
    @Test func theExpandButtonHandsTheElementToWebKitsFullScreen() async throws {
        let webView = await load(Self.page, probe: Self.nativeProbe)
        try await page("await document.getElementById('player').requestFullscreen()", in: webView)
        #expect(try await page("return document.getElementById('player').hasAttribute('data-zigzag-fullscreen')", in: webView) as? Bool == true)
        let handed = try await webView.evaluateJavaScript(PageFullScreen.expandCall, in: nil, contentWorld: .page) as? Bool
        #expect(handed == true)
        let after = try await page("""
        return [window.__nativeFullScreenRequests,
                document.getElementById('player').hasAttribute('data-zigzag-fullscreen'),
                document.fullscreenElement]
        """, in: webView) as? [Any]
        let values = try #require(after)
        #expect(values[0] as? Int == 1)
        #expect(values[1] as? Bool == false)
        #expect(values[2] is NSNull)
    }

    @Test func aFrameFillsThePageWithItself() async throws {
        let inner = "<html><body style='margin:0'><div id='p' style='width:200px;height:100px'>video</div></body></html>"
        let html = """
        <html><body style="margin:0"><div style="transform:translateZ(0);margin:50px"><iframe id="f" allowfullscreen style="width:300px;height:150px"
        srcdoc="\(inner.replacingOccurrences(of: "'", with: "&#39;"))"></iframe></div></body></html>
        """
        let webView = await load(html)
        let result = try await page("""
        const f = document.getElementById('f');
        await new Promise(r => { if (f.contentDocument && f.contentDocument.readyState === 'complete') r(); else f.onload = r; });
        await f.contentDocument.getElementById('p').requestFullscreen.call(f.contentDocument.getElementById('p'));
        await new Promise(r => setTimeout(r, 50));
        const r = f.getBoundingClientRect();
        const inside = f.contentDocument.getElementById('p').getBoundingClientRect();
        const was = [document.fullscreenElement === f, r.width, r.height, inside.width, inside.height];
        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
        await new Promise(r => setTimeout(r, 50));
        return was.concat([document.fullscreenElement, f.contentDocument.fullscreenElement])
        """, in: webView) as? [Any]
        let values = try #require(result)
        #expect(values[0] as? Bool == true)
        #expect((values[1] as? Double) == 1000 && (values[2] as? Double) == 700)
        #expect((values[3] as? Double) == 1000 && (values[4] as? Double) == 700)
        #expect(values[5] is NSNull)
        #expect(values[6] is NSNull)
    }
}

/// The layout rules around The Whole Screen (#462): the browser takes its own space only for a page on its own, the
/// space goes when the page is no longer alone, and the address stays in the bar while the page has it.
@MainActor
struct WholeScreenLayoutTests {
    @Test func theWholeScreenTakesTheBrowserSpaceOnlyAlone() {
        #expect(BrowserWindowController.pageFullScreenGoes(fill: .screen, onScreen: true, inSplit: false) == .browserSpace)
        #expect(BrowserWindowController.pageFullScreenGoes(fill: .screen, onScreen: true, inSplit: true) == .page)
        #expect(BrowserWindowController.pageFullScreenGoes(fill: .page, onScreen: true, inSplit: false) == .page)
        #expect(BrowserWindowController.pageFullScreenGoes(fill: .page, onScreen: true, inSplit: true) == .page)
    }

    /// A page off screen here (the mini player has it) keeps WebKit's own full screen for The Whole Screen.
    @Test func aPageOffScreenGoesToWebKit() {
        #expect(BrowserWindowController.pageFullScreenGoes(fill: .screen, onScreen: false, inSplit: false) == .webKit)
        #expect(BrowserWindowController.pageFullScreenGoes(fill: .page, onScreen: false, inSplit: false) == .page)
    }

    @Test func theWholeScreenEndsWhenThePageIsNoLongerAlone() {
        #expect(!BrowserWindowController.wholeScreenEnds(selectedIsFull: true, inSplit: false))
        #expect(BrowserWindowController.wholeScreenEnds(selectedIsFull: true, inSplit: true))
        #expect(BrowserWindowController.wholeScreenEnds(selectedIsFull: false, inSplit: false))
    }

    @Test func theAddressStaysInTheBarWhileThePageHasTheWholeScreen() {
        #expect(BrowserWindowController.addressBelongsInBar(abovePage: false, wholeScreen: true))
        #expect(BrowserWindowController.addressBelongsInBar(abovePage: true, wholeScreen: true))
        #expect(!BrowserWindowController.addressBelongsInBar(abovePage: false, wholeScreen: false))
        #expect(BrowserWindowController.addressBelongsInBar(abovePage: true, wholeScreen: false))
    }

    /// The bar, once down for the keyboard, stays while the pointer is on it and goes once it's past, unless a panel
    /// or the keyboard keeps it.
    @Test func theBarComesDownFromTheTop() {
        let bar = NSRect(x: 0, y: 0, width: 1000, height: TopBarView.height)
        let below = NSPoint(x: 500, y: bar.maxY + 40)
        #expect(BrowserRootView.topBarRevealed(at: NSPoint(x: 500, y: bar.midY), bar: bar, revealed: true, kept: { false }))
        #expect(!BrowserRootView.topBarRevealed(at: below, bar: bar, revealed: true, kept: { false }))
        #expect(BrowserRootView.topBarRevealed(at: below, bar: bar, revealed: true, kept: { true }))
        #expect(!BrowserRootView.topBarRevealed(at: below, bar: bar, revealed: false, kept: { true }))
    }

    /// The pointer at the top brings nothing down over the page, as in Safari and Chrome.
    @Test func hoveringTheTopShowsNoBar() {
        let bar = NSRect(x: 0, y: 0, width: 1000, height: TopBarView.height)
        #expect(!BrowserRootView.topBarRevealed(at: NSPoint(x: 500, y: 0), bar: bar, revealed: false, kept: { false }))
        #expect(!BrowserRootView.topBarRevealed(at: NSPoint(x: 500, y: bar.midY), bar: bar, revealed: false, kept: { false }))
    }

    /// Only a window that is windowed, and not on its way anywhere, enters the browser's space for the page.
    @Test func theSpaceIsTakenOnlyFromAWindowedWindow() {
        #expect(BrowserWindowController.wholeScreenTakesSpace(phase: .windowed, inFullScreen: false))
        #expect(!BrowserWindowController.wholeScreenTakesSpace(phase: .fullScreen, inFullScreen: true))
        #expect(!BrowserWindowController.wholeScreenTakesSpace(phase: .entering, inFullScreen: false))
        #expect(!BrowserWindowController.wholeScreenTakesSpace(phase: .windowed, inFullScreen: true))
    }

    /// A space the page took isn't saved with the session: the window comes back windowed.
    @Test func aSpaceThePageTookIsntSaved() {
        #expect(!BrowserWindowController.savesFullScreen(inFullScreen: true, pageTookSpace: true))
        #expect(BrowserWindowController.savesFullScreen(inFullScreen: true, pageTookSpace: false))
        #expect(!BrowserWindowController.savesFullScreen(inFullScreen: false, pageTookSpace: false))
    }

    /// The window is told when a page fills and when it leaves: without that, The Whole Screen would never start and
    /// the page would keep the chrome (#462).
    @Test func theWindowHearsWhenAPageFillsAndLeaves() {
        final class Host: TabHost {
            var heard: [Bool] = []
            var hostWindow: NSWindow? { nil }
            func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) {}
            func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                     features: WKWindowFeatures) -> WKWebView? { nil }
            func tabDidRequestClose(_ tab: Tab) {}
            func tabWantsToReturnToOpener(_ tab: Tab) {}
            func tab(_ tab: Tab, hoveringLink url: URL?) {}
            func tabWantsToBeShown(_ tab: Tab) {}
            func tab(_ tab: Tab, pageFullScreenChanged on: Bool) { heard.append(on) }
        }
        let host = Host()
        let tab = Tab(url: URL(string: "https://example.com/"), spaceID: UUID())
        tab.host = host
        tab.isInPageFullScreen = true
        tab.isInPageFullScreen = false
        // Setting it to what it already is says nothing.
        tab.isInPageFullScreen = false
        #expect(host.heard == [true, false])
    }

    /// A window already in full screen, so nothing asks macOS for the Space, whose first page has The Whole Screen.
    private func withWholeScreen(_ manager: TabManager, _ tabs: [Tab], _ body: (BrowserWindowController) throws -> Void) throws {
        manager.adopt(tabs, in: Library.shared.spaces[0].id)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        window.fullScreenPhase = .fullScreen
        tabs[0].isInPageFullScreen = true
        #expect(controller.hasWholeScreen(tabs[0]))
        #expect(controller.root.isImmersive)
        try body(controller)
    }

    private func page(_ name: String) throws -> Tab {
        Tab(url: try #require(URL(string: "https://page.invalid/\(name)")), title: name, spaceID: Library.shared.spaces[0].id)
    }

    /// ⌘W on the only tab while its video has the whole screen: the sidebar and bar come back around the empty page.
    @Test func closingTheOnlyTabEndsTheWholeScreen() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let video = try page("video")
        try withWholeScreen(manager, [video]) { controller in
            manager.close(video)
            #expect(manager.selectedTab == nil)
            #expect(!controller.hasWholeScreen(video))
            #expect(!controller.root.isImmersive)
        }
    }

    /// A page put beside a full-screen video: the video keeps filling, in its pane, and the window has its chrome back.
    @Test func aVideoThatGoesIntoASplitKeepsItsFill() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let video = try page("video"), beside = try page("beside")
        try withWholeScreen(manager, [video, beside]) { controller in
            manager.makeSplit(video, with: beside)
            #expect(manager.selectedTab === beside)
            #expect(video.isInPageFullScreen)
            #expect(!controller.hasWholeScreen(video))
            #expect(!controller.root.isImmersive)
        }
    }

    /// New Split View beside a full-screen video, with an address typed: the same, the new page on the right.
    @Test func newSplitViewBesideAVideoKeepsItsFill() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let video = try page("video")
        try withWholeScreen(manager, [video]) { controller in
            controller.newSplitView(nil)
            controller.commandBar.debugType("https://page.invalid/typed")
            controller.commandBar.debugEnter()
            #expect(manager.split(for: video)?.ids.first == video.id)
            #expect(manager.selectedTab?.url?.path == "/typed")
            #expect(video.isInPageFullScreen)
            #expect(!controller.hasWholeScreen(video))
            #expect(!controller.root.isImmersive)
        }
    }

    /// Another tab instead: the video leaves its full screen as it leaves the screen.
    @Test func aVideoYouLeaveLeavesItsFullScreen() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let video = try page("video"), other = try page("other")
        try withWholeScreen(manager, [video, other]) { controller in
            manager.select(other)
            #expect(!video.isInPageFullScreen)
            #expect(!controller.hasWholeScreen(video))
            #expect(!controller.root.isImmersive)
        }
    }

    /// With tabs shared between windows, a full-screen video chosen in another window goes there, and the window it
    /// left has its sidebar and bar back.
    @Test func aVideoTakenByAnotherWindowEndsTheWholeScreenHere() throws {
        let space = Library.shared.spaces[0].id
        let store = TabStore()
        let manager = TabManager(spaceID: space, store: store), there = TabManager(spaceID: space, store: store)
        defer { there.invalidate(); manager.invalidate() }
        let video = try page("video")
        try withWholeScreen(manager, [video]) { controller in
            there.select(video)
            #expect(manager.selectedTab === video && manager.isShownElsewhere(video))
            #expect(!controller.hasWholeScreen(video))
            #expect(!controller.root.isImmersive)
        }
    }

    /// Plain Esc in a window in macOS full screen with no page filling itself stays with the page (#942).
    @Test func escInAFullScreenWindowStaysWithThePage() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/")!, title: "Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        // Already in full screen, so a page filling itself never asks AppKit for the Space.
        window.fullScreenPhase = .fullScreen
        func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        }
        let esc = key(53, "\u{1b}")
        window.debugInFullScreen = false
        #expect(!window.keepsFullScreen(on: esc))
        window.debugInFullScreen = true
        #expect(window.keepsFullScreen(on: esc))
        #expect(!window.keepsFullScreen(on: key(47, ".", .command)))
        #expect(!window.keepsFullScreen(on: key(53, "\u{1b}", .shift)))
        #expect(!window.keepsFullScreen(on: nil))
        tab.isInPageFullScreen = true
        #expect(!window.keepsFullScreen(on: esc))
        tab.isInPageFullScreen = false
        #expect(window.keepsFullScreen(on: esc))
    }

    /// A page that leaves Esc unused gets it back to AppKit after its answer: by then the Esc has been released, or
    /// the pointer has moved, and the window still stays in full screen (#1013).
    @Test func escAnsweredLateStillStaysInFullScreen() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/")!, title: "Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        window.debugInFullScreen = true
        func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                             context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: code)
        }
        let moved = NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
        let now = ProcessInfo.processInfo.systemUptime
        // The Esc itself is released first.
        #expect(window.keepsFullScreen(on: key(.keyUp, 53), now: now))
        // No Esc went down lately: another event is not an answer to one.
        #expect(!window.keepsFullScreen(on: moved, now: now))
        window.sendEvent(try #require(key(.keyDown, 53)))
        #expect(window.keepsFullScreen(on: moved, now: ProcessInfo.processInfo.systemUptime))
        #expect(window.keepsFullScreen(on: nil, now: ProcessInfo.processInfo.systemUptime))
        // Too long after, or a ⌘. in between, is not.
        #expect(!window.keepsFullScreen(on: moved, now: ProcessInfo.processInfo.systemUptime + 10))
        #expect(!window.keepsFullScreen(on: key(.keyDown, 47, .command), now: ProcessInfo.processInfo.systemUptime))
    }

    /// A plain Esc reaching the window itself in full screen stays there on macOS 27, where AppKit no longer turns
    /// it into cancelOperation; key-up is kept too (#1013).
    @Test func escKeyEventsThroughTheWindowStayInFullScreen() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/")!, title: "Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        // Already in full screen before a page fills itself, so beginWholeScreen never asks AppKit for the Space.
        window.fullScreenPhase = .fullScreen
        func key(_ type: NSEvent.EventType, _ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        }
        let escDown = try #require(key(.keyDown, 53, "\u{1b}"))
        let escUp = try #require(key(.keyUp, 53, "\u{1b}"))
        let commandPeriod = try #require(key(.keyDown, 47, ".", .command))
        window.debugInFullScreen = true
        window.keyDown(with: escDown)
        window.keyUp(with: escUp)
        #expect(window.debugAppKitKeyDowns == 0)
        #expect(window.debugAppKitKeyUps == 0)
        #expect(window.debugEscKept == 2)

        window.debugInFullScreen = false
        window.keyDown(with: escDown)
        window.keyUp(with: escUp)
        #expect(window.debugAppKitKeyDowns == 1)
        #expect(window.debugAppKitKeyUps == 1)
        #expect(window.debugEscKept == 2)

        window.debugInFullScreen = true
        tab.isInPageFullScreen = true
        window.keyDown(with: escDown)
        window.keyUp(with: escUp)
        #expect(window.debugAppKitKeyDowns == 2)
        #expect(window.debugAppKitKeyUps == 2)
        #expect(window.debugEscKept == 2)

        tab.isInPageFullScreen = false
        window.keyDown(with: commandPeriod)
        #expect(window.debugAppKitKeyDowns == 3)
    }

    /// A real Esc through the window, to a page that uses it and to one that doesn't: neither leaves full screen (#1013).
    @Test func escThroughTheWindowNeverLeavesFullScreen() async throws {
        let server = try LocalPageServer { _, path in
            let script = path.hasPrefix("/uses")
                ? "addEventListener('keydown', e => { if (e.key === 'Escape') { e.preventDefault(); window.heard = (window.heard || 0) + 1 } })"
                : "addEventListener('keydown', e => { if (e.key === 'Escape') window.heard = (window.heard || 0) + 1 })"
            return .html("<title>Page</title><body><input id=f><script>\(script)</script>")
        }
        defer { server.stop() }
        let address = try await server.start()
        let controller = WindowManager.shared.newWindow(url: address.appendingPathComponent("uses"), showCommandBar: false, placement: .behind)
        defer { controller.window?.close(); WindowManager.shared.forgetClosedForTesting() }
        let tab = try #require(controller.tabManager.selectedTab)
        for _ in 0..<750 where tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let window = try #require(controller.window as? BrowserWindow)
        let webView = try #require(tab.webView)
        window.fullScreenPhase = .fullScreen
        window.debugInFullScreen = true
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
        for path in ["uses", "ignores"] {
            webView.load(URLRequest(url: address.appendingPathComponent(path)))
            for _ in 0..<750 where webView.isLoading || webView.url?.lastPathComponent != path {
                try await Task.sleep(for: .milliseconds(20))
            }
            window.makeFirstResponder(webView)
            let keptBefore = window.debugEscKept
            let esc = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                                    charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            window.sendEvent(esc)
            try await Task.sleep(for: .milliseconds(500))
            #expect(window.debugAppKitCancels == 0, "\(path)")
            #expect(window.debugAppKitKeyDowns == 0, "\(path): keyDown")
            #expect(window.fullScreenPhase == .fullScreen, "\(path)")
            if path == "ignores" {
                #expect(window.debugEscKept > keptBefore, "\(path): hand-back reached the window and was swallowed")
            } else {
                #expect(window.debugEscKept == keptBefore, "\(path): preventDefault kept Esc in the page")
            }
            #expect(try await webView.evaluateJavaScript("window.heard || 0") as? Int == 1, "\(path): the page heard it")
        }
    }
}

/// The bar that comes down over a page with The Whole Screen, and what else may sit over a page in full screen.
@MainActor
@Suite(.serialized)
struct FullScreenBarTests {
    private static let darkPage = NSColor(srgbRed: 0.06, green: 0.06, blue: 0.06, alpha: 1)

    /// A page under the bar that runs its own title along its top, as YouTube's player does.
    private final class BusyPage: NSView {
        init(dark: Bool) {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = (dark ? NSColor.black : NSColor.white).cgColor
            let ink: NSColor = dark ? .white : .black
            let title = NSTextField(labelWithString: "Achieve Excellence in Your IGCSE with This Analysis of ‘A Different History’ by Sujata Bhatt")
            title.font = .systemFont(ofSize: 18, weight: .semibold)
            title.textColor = ink
            title.frame = NSRect(x: 14, y: 10, width: 900, height: 24)
            addSubview(title)
            for (i, line) in ["complexities of cultural identity, colonisation, and language", "backdrop of India’s rich cultural heritage",
                              "how history, religion, and language shape identity", "a shared sense of belonging to a group"].enumerated() {
                let text = NSTextField(labelWithString: line)
                text.font = .systemFont(ofSize: 34, weight: .light)
                text.textColor = i % 2 == 0 ? ink : NSColor(srgbRed: 0.3, green: 0.7, blue: 0.25, alpha: 1)
                text.frame = NSRect(x: 30, y: 60 + CGFloat(i) * 56, width: 1400, height: 44)
                addSubview(text)
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
    }

    private func window(width: CGFloat = 1000, dark: Bool) -> (BrowserWindowController, Tab, TabManager) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://video.invalid/watch?v=fullscreen")!, title: "Video", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: width, height: 640))
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.root.setSidebarVisible(false, animated: false)
        controller.root.layoutSubtreeIfNeeded()
        return (controller, tab, manager)
    }

    /// The Whole Screen with the bar down, a busy page under it and the expand button over it.
    private func wholeScreen(width: CGFloat = 1000, dark: Bool) -> (BrowserWindowController, Tab, TabManager) {
        let (controller, tab, manager) = window(width: width, dark: dark)
        _ = tab.ensureWebView()
        controller.root.layoutSubtreeIfNeeded()
        controller.debugWholeScreen(tab)
        controller.root.paintTopBar(dark ? Self.darkPage : .white)
        if let holder = tab.pageHolder {
            let page = BusyPage(dark: dark)
            page.frame = holder.bounds
            page.autoresizingMask = [.width, .height]
            holder.addSubview(page)
            holder.showsExpand = true
        }
        controller.root.debugRevealTopBar(true)
        controller.root.layoutSubtreeIfNeeded()
        return (controller, tab, manager)
    }

    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func shoot(_ view: NSView, _ name: String, rect: NSRect? = nil, layout: Bool = true) {
        if layout { view.layoutSubtreeIfNeeded() }
        let area = rect ?? view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: area) else { return }
        view.cacheDisplay(in: area, to: rep)
        try? FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: Self.shots.appendingPathComponent("\(name).png"))
    }

    /// The bar is solid over the page, reaches the window's top, and the page's expand button sits under it, clear
    /// of its controls, at every width.
    @Test func theBarIsSolidAndNothingOverlapsIt() throws {
        // The address in the sidebar: no bar above the page unless The Whole Screen brings it.
        let place = BrowserRootView.addressBarPlace
        BrowserRootView.addressBarPlace = .off
        defer { BrowserRootView.addressBarPlace = place }
        for dark in [false, true] {
            for width in [1512, 1000, 720, 560] as [CGFloat] {
                let (controller, tab, manager) = wholeScreen(width: width, dark: dark)
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root, bar = root.topBar
                #expect(!bar.isHidden && bar.frame.minY == 0)
                let ground = try #require(bar.ground)
                #expect(ground.alphaComponent > 0.99)
                let controls = bar.subviews.filter { !$0.isHidden && $0.alphaValue > 0 && $0.frame.width > 0 && !($0 is ColorView) }
                    .map { bar.convert($0.frame, to: root) }
                for (i, a) in controls.enumerated() {
                    for b in controls[(i + 1)...] { #expect(!a.intersects(b), "\(a) overlaps \(b) at \(width)") }
                }
                let holder = try #require(tab.pageHolder)
                let expand = holder.convert(holder.expandFrame, to: root)
                #expect(expand.minY >= bar.frame.maxY, "expand \(expand) under the bar \(bar.frame) at \(width)")
                if width == 1000 {
                    // In full screen the lights are up with the menu bar, so the bar keeps no room for them.
                    bar.trafficLightsWidth = 0
                    bar.layoutSubtreeIfNeeded()
                    shoot(root, "fullscreen-bar-\(dark ? "dark" : "light")", rect: NSRect(x: 0, y: 0, width: width, height: 140), layout: false)
                }
                // Put away, it gives the page its corner back.
                root.debugRevealTopBar(false)
                root.layoutSubtreeIfNeeded()
                #expect(bar.isHidden && holder.coveredTop == 0)
            }
        }
    }

    /// Full screen with the bar away, or a page with The Whole Screen: no sidebar toggle stays over the page.
    @Test func noToggleFloatsOverAFullScreenPage() {
        // The address in the sidebar: no bar above the page unless The Whole Screen brings it.
        let place = BrowserRootView.addressBarPlace
        BrowserRootView.addressBarPlace = .off
        defer { BrowserRootView.addressBarPlace = place }
        for dark in [false, true] {
            let (controller, tab, manager) = window(dark: dark)
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            root.debugFullScreen = true
            root.debugTouchedRecently()
            #expect(!root.isGrabberShown && root.grabber.isHidden)
            shoot(root, "fullscreen-no-toggle-\(dark ? "dark" : "light")", rect: NSRect(x: 0, y: 0, width: 300, height: 90))
            // A tap where it sits shows it a while, on its own.
            root.debugRevealTap()
            #expect(root.isGrabberShown)
            root.notePointerMoved(at: ProcessInfo.processInfo.systemUptime)
            // A page with The Whole Screen: never, tapped or not.
            controller.debugWholeScreen(tab)
            root.debugTouchedRecently()
            root.debugRevealTap()
            #expect(!root.isGrabberShown)
            controller.debugWholeScreen(nil)
            root.debugFullScreen = nil
        }
    }

    /// In a window the touch toggle's group runs alongside the window's rounded corner.
    @Test func theTouchGroupIsConcentricWithTheWindowCorner() throws {
        // The address in the sidebar: no bar above the page unless The Whole Screen brings it.
        let place = BrowserRootView.addressBarPlace
        BrowserRootView.addressBarPlace = .off
        defer { BrowserRootView.addressBarPlace = place }
        for dark in [false, true] {
            let (controller, _, manager) = window(dark: dark)
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            root.debugRevealTap()
            #expect(root.isGrabberShown)
            let group = root.grabber.frame
            let inset = try #require(root.grabber.cornerInset)
            #expect(abs(inset - min(group.minX, root.isFlipped ? group.minY : root.bounds.height - group.maxY)) < 0.5)
            let radius = TouchSidebarGrabber.radius(height: group.height, toggleRadius: root.grabber.button.radius, cornerInset: inset)
            #expect(radius <= group.height / 2 && abs(radius - min(group.height / 2, Tokens.Radius.window - inset)) < 0.5)
            if let frame = root.superview {
                shoot(frame, "touch-group-\(dark ? "dark" : "light")", rect: NSRect(x: 0, y: frame.bounds.height - 70, width: 220, height: 70))
            }
        }
    }
}
