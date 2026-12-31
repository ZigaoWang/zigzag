import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The password menu opens for a click on a sign-in field however the page dressed it up, fills what you pick, and
/// on a field for a new password offers a strong one with your saved logins under it (#68).
@MainActor
struct PasswordMenuTests {
    // MARK: Pages

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// What the password watcher tells Zigzag, by kind.
    private final class Heard: NSObject, WKScriptMessageHandler {
        var kinds: [String] = []
        var focuses: [[String: Any]] = []
        var moves: [[String: Any]] = []
        var frame: WKFrameInfo?
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
            frame = message.frameInfo
            kinds.append(kind)
            if kind == "focus" { focuses.append(body) }
            if kind == "move" { moves.append(body) }
        }
    }

    /// A made-up page on https://example.com with the password watcher, in a window that's never shown.
    /// `drawn`: the window drawn off screen, so the page gets its frames and layout callbacks.
    private func page(_ html: String, drawn: Bool = false) async -> (WKWebView, NSWindow, Heard, Loading) {
        let heard = Heard()
        let configuration = WKWebViewConfiguration()
        if drawn { configuration.preferences.inactiveSchedulingPolicy = .none }
        configuration.userContentController.addUserScript(Autofill.script)
        configuration.userContentController.add(heard, contentWorld: .defaultClient, name: Autofill.messageName)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        window.contentView = webView
        if drawn { drawOffscreen(webView, window) }
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://example.com/"))
        }
        return (webView, window, heard, loading)
    }

    /// A person's click at a point on the page (CSS pixels from its top left), as the window hands it to the page.
    private func click(_ webView: WKWebView, x: Double, y: Double) async throws {
        guard let window = webView.window else { return }
        window.makeFirstResponder(webView)
        let point = webView.convert(NSPoint(x: x, y: webView.isFlipped ? y : webView.bounds.height - y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
        try await Task.sleep(for: .milliseconds(300))
        // Anything the watcher posted arrives before this.
        _ = try await webView.callAsyncJavaScript("return 1", arguments: [:], in: nil, contentWorld: .defaultClient)
    }

    private func spot(_ selector: String, in webView: WKWebView, dx: Double? = nil, dy: Double? = nil) async throws -> (Double, Double) {
        let r = try #require(try await webView.callAsyncJavaScript("const r = document.querySelector(s).getBoundingClientRect(); return [r.left, r.top, r.width, r.height]",
                                                                   arguments: ["s": selector], in: nil, contentWorld: .page) as? [Double])
        return (r[0] + (dx ?? r[2] / 2), r[1] + (dy ?? r[3] / 2))
    }

    private func active(_ webView: WKWebView) async -> String? {
        try? await webView.evaluateJavaScript("document.activeElement && document.activeElement.id") as? String
    }

    /// Whether the click got through to the page: the cursor is in the field, as the page puts it there.
    private func clicksReach(_ webView: WKWebView, _ id: String) async -> Bool {
        await active(webView) == id
    }

    // An old-style placeholder: a span over the field that focuses it, gone once you type. Clicking it is clicking
    // the field; before, the menu came only once a typed character took the placeholder away.
    private let overlay = """
    <style>.f{position:relative;width:300px;margin:12px 0}.f input{width:100%;box-sizing:border-box;padding:10px}.ph{position:absolute;inset:0;padding:10px}</style>
    <form><div class="f"><input id="u" name="account"><span class="ph" id="uph">Phone or email</span></div>
    <div class="f"><input id="p" type="password" name="password"><span class="ph" id="pph">Password</span></div></form>
    <script>for (const [ph, f] of [[uph, u], [pph, p]]) { ph.addEventListener('click', () => f.focus()); f.addEventListener('input', () => { ph.style.display = f.value ? 'none' : ''; }); }</script>
    """

    @Test func aClickOnAPlaceholderOverTheFieldOpensTheMenu() async throws {
        let (webView, window, heard, _) = await page(overlay)
        _ = window
        let (x, y) = try await spot("#uph", in: webView)
        try await click(webView, x: x, y: y)
        #expect(await clicksReach(webView, "u"))
        #expect(heard.kinds.contains("focus"))
    }

    @Test func aPhoneNumberCanAlsoBeAPasskeyField() async throws {
        let (webView, window, heard, _) = await page(#"<input id="phone" type="tel" autocomplete="tel webauthn">"#)
        defer { window.close() }
        let (x, y) = try await spot("#phone", in: webView)
        try await click(webView, x: x, y: y)
        let focus = try #require(heard.focuses.last)
        #expect(focus["isForm"] as? Bool == true)
        #expect(focus["passkeys"] as? Bool == true)
    }

    @Test func passkeyAccessReturnsToTheSameFieldAfterThePrompt() async throws {
        let (webView, window, heard, _) = await page("""
        <input id="user" autocomplete="username webauthn"><input id="other" autocomplete="username webauthn">
        """)
        defer { window.close() }
        let (x, y) = try await spot("#user", in: webView)
        try await click(webView, x: x, y: y)
        let id = try #require(heard.focuses.last?["passkeyFieldID"] as? String)
        // The Mac takes focus and gives it back. The form moved while permission was being asked.
        _ = try await webView.evaluateJavaScript("user.blur(); user.style.transform = 'translateY(50px)'; user.focus()")
        let field = try #require(await Autofill.passkeyField(id, in: webView))
        #expect(abs(field.midY - y - 50) < 1)
        _ = try await webView.evaluateJavaScript("other.focus()")
        #expect(await Autofill.passkeyField(id, in: webView) == nil)
        _ = try await webView.evaluateJavaScript("user.focus(); user.dispatchEvent(new InputEvent('input', { bubbles: true }))")
        #expect(await Autofill.passkeyField(id, in: webView) == nil)
    }

    @Test func passkeyAccessDoesNotFollowANavigationOnTheSameSite() async throws {
        let html = #"<input id="user" autocomplete="username webauthn">"#
        let (webView, window, heard, loading) = await page(html)
        defer { window.close() }
        let (x, y) = try await spot("#user", in: webView)
        try await click(webView, x: x, y: y)
        let id = try #require(heard.focuses.last?["passkeyFieldID"] as? String)
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://example.com/next"))
        }
        withExtendedLifetime(loading) {}
        try await click(webView, x: x, y: y)
        let next = try #require(heard.focuses.last?["passkeyFieldID"] as? String)
        #expect(await Autofill.passkeyField(next, in: webView) != nil)
        #expect(await Autofill.passkeyField(id, in: webView) == nil)
    }

    @Test func aClickOnTheBoxAroundTheFieldOpensTheMenu() async throws {
        // A field with an icon in its box, as many sign-ins have: the page focuses the field for a click on the box.
        let (webView, window, heard, _) = await page("""
        <div id="box" style="display:flex;width:320px;padding:6px 12px;border:1px solid #999"><span style="width:20px">@</span>
        <input id="u" name="username" style="flex:1;border:0"></div><input id="p" type="password">
        <script>box.addEventListener('mousedown', (e) => { if (e.target !== u) { e.preventDefault(); u.focus(); } });</script>
        """)
        _ = window
        let (x, y) = try await spot("#box", in: webView, dx: 10)
        try await click(webView, x: x, y: y)
        #expect(await clicksReach(webView, "u"))
        #expect(heard.kinds.contains("focus"))
    }

    @Test func aPageThatTakesPressesItselfStillGetsTheMenu() async throws {
        // A page that stops the mouse events (a tap library) and puts the cursor in the field itself.
        let (webView, window, heard, _) = await page("""
        <form><input id="u" name="email" autocomplete="username"><input id="p" type="password"></form>
        <script>document.addEventListener('pointerdown', (e) => { if (e.target.tagName === 'INPUT') { e.preventDefault(); const t = e.target; setTimeout(() => t.focus(), 0); } });</script>
        """)
        _ = window
        let (x, y) = try await spot("#u", in: webView)
        try await click(webView, x: x, y: y)
        #expect(await clicksReach(webView, "u"))
        #expect(heard.kinds.contains("focus"))
    }

    @Test func aClickOnTheFieldTheCursorIsAlreadyInOpensTheMenu() async throws {
        let (webView, window, heard, _) = await page("""
        <form><input id="u" name="email" autocomplete="username" autofocus><input id="p" type="password"></form>
        <script>u.focus()</script>
        """)
        _ = window
        #expect(!heard.kinds.contains("focus"))
        let (x, y) = try await spot("#u", in: webView)
        try await click(webView, x: x, y: y)
        #expect(await clicksReach(webView, "u"))
        #expect(heard.kinds.filter { $0 == "focus" }.count == 1)
    }

    @Test func typingCancelsAPendingPasskeyMenuOnce() async throws {
        let (webView, window, heard, _) = await page("""
        <form><input id="u" autocomplete="username webauthn"><input type="password"></form>
        """)
        defer { window.orderOut(nil) }
        let (x, y) = try await spot("#u", in: webView)
        try await click(webView, x: x, y: y)
        try #require(heard.kinds.last == "focus")
        // The system is still looking up suggestions when the first two characters arrive.
        _ = try await webView.callAsyncJavaScript("""
        const field = document.getElementById('u');
        for (const c of 'ab') {
          field.value += c;
          field.dispatchEvent(new InputEvent('input', { bubbles: true, data: c }));
        }
        """, arguments: [:], in: nil, contentWorld: .page)
        _ = try await webView.callAsyncJavaScript("return 1", arguments: [:], in: nil, contentWorld: .defaultClient)
        #expect(heard.kinds.filter { $0 == "blur" }.count == 1)
    }

    @Test func aClickElsewhereStillNeverOpensTheMenu() async throws {
        // The page moves the cursor into the sign-in field on a click on its button: not a click on the field.
        let (webView, window, heard, _) = await page("""
        <button id="b" style="width:300px;height:60px">Go</button>
        <form style="margin-top:200px"><input id="u" name="email" autocomplete="username"><input id="p" type="password"></form>
        <script>b.addEventListener('mousedown', () => setTimeout(() => u.focus(), 10));</script>
        """)
        _ = window
        let (x, y) = try await spot("#b", in: webView)
        try await click(webView, x: x, y: y)
        #expect(await clicksReach(webView, "u"))
        #expect(!heard.kinds.contains("focus"))
    }

    /// A down-arrow key press sent through the window.
    private func pressDown(_ webView: WKWebView) async throws {
        guard let window = webView.window else { return }
        window.makeFirstResponder(webView)
        let arrow = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.numericPad, .function], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, characters: arrow, charactersIgnoringModifiers: arrow,
                                                      isARepeat: false, keyCode: 125))
            if type == .keyDown { webView.keyDown(with: event) } else { webView.keyUp(with: event) }
        }
        try await Task.sleep(for: .milliseconds(300))
        _ = try await webView.callAsyncJavaScript("return 1", arguments: [:], in: nil, contentWorld: .defaultClient)
    }

    /// Down arrow in a page-focused field opens the menu marked page-chosen; a click marks it user-chosen.
    @Test func theMenuKnowsWhoChoseTheField() async throws {
        let (webView, window, heard, _) = await page("""
        <form><input id="u" name="email" autocomplete="username"><input id="p" type="password"></form>
        <script>u.focus()</script>
        """)
        _ = window
        try await pressDown(webView)
        #expect(heard.focuses.count == 1)
        #expect(heard.focuses.first?["byUser"] as? Bool == false)
        let (x, y) = try await spot("#p", in: webView)
        try await click(webView, x: x, y: y)
        #expect(heard.focuses.last?["byUser"] as? Bool == true)
    }

    /// A page-focused field far out of view gets no menu from the down arrow.
    @Test func aFieldOffThePageYouSeeGetsNoMenu() async throws {
        let (webView, window, heard, _) = await page("""
        <form style="position:absolute;top:250vh"><input id="u" name="email" autocomplete="username"><input id="p" type="password"></form>
        <script>u.focus({ preventScroll: true })</script>
        """)
        _ = window
        #expect(try await webView.evaluateJavaScript("window.scrollY") as? Double == 0)
        try await pressDown(webView)
        #expect(await active(webView) == "u")
        #expect(heard.focuses.isEmpty)
    }

    // MARK: The menu on screen

    private func drawOffscreen(_ webView: WKWebView, _ window: NSWindow) {
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if webView.responds(to: occlusion) {
            typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(webView.method(for: occlusion), to: SetBool.self)(webView, occlusion, false)
        }
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
    }

    private func y(of rect: Any?) -> Double? { (rect as? [String: Any])?["y"] as? Double }

    /// Before, the menu stayed where it opened when the page zoomed or the field moved, covering the field, and a click
    /// meant for the field picked a login (#378).
    @Test func theMenuFollowsAFieldThatMoves() async throws {
        let (webView, window, heard, _) = await page("""
        <form><input id="u" name="email" autocomplete="username"><input id="p" type="password"></form>
        """, drawn: true)
        defer { window.orderOut(nil) }
        let (x, y) = try await spot("#u", in: webView)
        try await click(webView, x: x, y: y)
        let opened = try #require(self.y(of: heard.focuses.last?["rect"]))
        // No menu up: nothing is followed.
        _ = try await webView.evaluateJavaScript("document.body.style.paddingTop = '40px'")
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.moves.isEmpty)
        _ = try await webView.evaluateJavaScript("document.body.style.paddingTop = ''")
        try await Task.sleep(for: .milliseconds(300))
        // The menu up: the page's layout moving the field down reports where it is now.
        // Set where Zigzag sets it, in the watcher's own world.
        _ = try await webView.callAsyncJavaScript("window.__zigzagSuggesting = true", arguments: [:], in: nil, contentWorld: .defaultClient)
        _ = try await webView.evaluateJavaScript("document.body.style.paddingTop = '120px'")
        try await Task.sleep(for: .milliseconds(400))
        _ = try await webView.callAsyncJavaScript("return 1", arguments: [:], in: nil, contentWorld: .defaultClient)
        let moved = try #require(self.y(of: heard.moves.last?["rect"]))
        #expect(abs(moved - opened - 120) < 1)
        // So does the page zooming.
        let count = heard.moves.count
        webView.pageZoom = 1.5
        try await Task.sleep(for: .milliseconds(500))
        _ = try await webView.callAsyncJavaScript("return 1", arguments: [:], in: nil, contentWorld: .defaultClient)
        #expect(heard.moves.count > count)
    }

    /// A box on the page scrolling by itself, a carousel or the page's own glide, leaves the menu: only your own scroll
    /// closes it (`Autofill.scrollHidesMenu`).
    @Test func aBoxThatScrollsByItselfLeavesTheMenu() async throws {
        let (webView, window, heard, _) = await page("""
        <form><input id="u" name="email" autocomplete="username"><input id="p" type="password"></form>
        <div id="box" style="width:200px;height:60px;overflow:auto"><div style="height:600px"></div></div>
        """, drawn: true)
        defer { window.orderOut(nil) }
        let (x, y) = try await spot("#u", in: webView)
        try await click(webView, x: x, y: y)
        try #require(heard.kinds.contains("focus"))
        _ = try await webView.callAsyncJavaScript("window.__zigzagSuggesting = true", arguments: [:], in: nil, contentWorld: .defaultClient)
        _ = try await webView.callAsyncJavaScript("""
        const box = document.getElementById('box');
        await new Promise((done) => { box.addEventListener('scroll', done, { once: true }); box.scrollTop = 200; });
        """, arguments: [:], in: nil, contentWorld: .page)
        _ = try await webView.callAsyncJavaScript("return 1", arguments: [:], in: nil, contentWorld: .defaultClient)
        #expect(!heard.kinds.contains("blur"))
    }

    /// Pinched in, the page's CSS pixels are bigger on screen: the menu still goes under the field (#378).
    @Test func aPinchedPageStillPutsTheMenuUnderItsField() {
        let css = NSRect(x: 40, y: 90, width: 320, height: 30)
        #expect(Autofill.fieldRect(css: css, viewportOffset: .zero, pageZoom: 1, magnification: 1) == css)
        #expect(Autofill.fieldRect(css: css, viewportOffset: .zero, pageZoom: 1, magnification: 1.5) == NSRect(x: 60, y: 135, width: 480, height: 45))
        #expect(Autofill.fieldRect(css: css, viewportOffset: .zero, pageZoom: 1.25, magnification: 1) == NSRect(x: 50, y: 112.5, width: 400, height: 37.5))
        // Panned across a pinched page: counted from the part in view.
        #expect(Autofill.fieldRect(css: css, viewportOffset: NSPoint(x: 20, y: 10), pageZoom: 1, magnification: 2) == NSRect(x: 40, y: 160, width: 640, height: 60))
    }

    @Test func theMenuStaysInsideTheWindow() {
        let bounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        // Far below or to the side of the window.
        for field in [NSRect(x: 40, y: 1500, width: 300, height: 30), NSRect(x: -900, y: -400, width: 300, height: 30), NSRect(x: 2000, y: 300, width: 300, height: 30)] {
            let frame = Autofill.menuFrame(under: field, in: bounds, height: 200)
            #expect(bounds.contains(frame))
        }
        // A normal field: right under it.
        let field = NSRect(x: 40, y: 100, width: 300, height: 30)
        let frame = Autofill.menuFrame(under: field, in: bounds, height: 200)
        #expect(frame.minY == field.maxY + Tokens.Space.x1 && frame.minX == field.minX)
    }

    @Test func onlyAFieldYouCanSeeIsInView() {
        let viewport = NSSize(width: 800, height: 600)
        #expect(Autofill.isInView(NSRect(x: 40, y: 100, width: 300, height: 30), viewport: viewport))
        #expect(!Autofill.isInView(NSRect(x: 40, y: 1500, width: 300, height: 30), viewport: viewport))
        #expect(!Autofill.isInView(NSRect(x: -400, y: 100, width: 300, height: 30), viewport: viewport))
        #expect(!Autofill.isInView(NSRect(x: 40, y: 100, width: 0, height: 0), viewport: viewport))
    }

    /// Keys wait the same half second as clicks; Return fills only for a field you chose, or with the menu visible.
    @Test func keysWaitAndReturnNeedsYou() {
        #expect(!AutofillMenu.takesInput(shownFor: 0.1))
        #expect(!AutofillMenu.takesInput(shownFor: 0.5))
        #expect(AutofillMenu.takesInput(shownFor: 0.6))
        // Only Return waits; arrows move immediately.
        #expect(!AutofillMenu.takesKey("Enter", shownFor: 0.1) && AutofillMenu.takesKey("Enter", shownFor: 0.6))
        #expect(AutofillMenu.takesKey("ArrowDown", shownFor: 0.1) && AutofillMenu.takesKey("ArrowUp", shownFor: 0.1))
        #expect(Autofill.enterMayFill(focusedByUser: true, menuOnScreen: false))
        #expect(Autofill.enterMayFill(focusedByUser: false, menuOnScreen: true))
        #expect(!Autofill.enterMayFill(focusedByUser: false, menuOnScreen: false))
    }

    /// The menu stays while a page arrives in a tab behind, and goes as one arrives in its own (#1057).
    @Test func aPageArrivingBehindLeavesTheMenuOpen() async throws {
        // A name field's menu needs no saved passwords read.
        let server = try LocalPageServer { _, path in
            .html(path == "/form" ? "<!doctype html><title>form</title><input id='u' autocomplete='name'>" : "<!doctype html><title>other</title>")
        }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let front = Tab(url: site.appendingPathComponent("form"), title: "Front", spaceID: space)
        let behind = Tab(url: site.appendingPathComponent("behind"), title: "Behind", spaceID: space)
        manager.adopt([front, behind], in: space)
        manager.select(front)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        WindowManager.shared.debugController = controller
        defer {
            Autofill.shared.hide()
            WindowManager.shared.debugController = nil
            controller.window?.close()
        }
        func until(_ condition: () -> Bool) async throws -> Bool {
            for _ in 0..<250 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
            return condition()
        }
        #expect(try await until { front.webView?.title == "form" && front.webView?.isLoading == false && front.pageShows })
        let page = try #require(front.webView)
        let (x, y) = try await spot("#u", in: page)
        try await click(page, x: x, y: y)
        #expect(try await until { Autofill.shared.isShowing })

        _ = behind.ensureWebView()
        #expect(try await until { behind.webView?.title == "other" && behind.webView?.isLoading == false })
        #expect(Autofill.shared.isShowing, "closed by a page in another tab")

        front.load(site.appendingPathComponent("next"))
        #expect(try await until { page.title == "other" })
        #expect(!Autofill.shared.isShowing, "still open over the next page")
    }

    /// A menu in an offscreen window isn't visible.
    @Test func aMenuInAHiddenWindowIsNotOnScreen() throws {
        let menu = AutofillMenu(items: [.generate], origin: try #require(Origin(URL(string: "https://example.com"))))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(menu)
        menu.frame = NSRect(x: 10, y: 10, width: 300, height: menu.contentHeight)
        #expect(!menu.isOnScreen)
    }

    // MARK: The menu's window

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Runs `body` with the address of a page of `html`, served on this Mac.
    private func withPage(_ html: String, _ body: (URL) async throws -> Void) async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><title>page</title>" + html) }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try await body(site)
    }

    /// An installed app's window on `url`.
    private func openApp(_ url: URL) throws -> WebAppWindowController {
        let space = Library.shared.spaces[0].id
        let id = String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(16))
        WebAppWindowController.show(WebApp(id: id, name: "Page", url: url, profileID: Library.shared.profileID(ofSpace: space), spaceID: space,
                                           bundlePath: "/nonexistent/Page.app", created: Date()))
        return try #require(WebAppWindowController.controller(for: id))
    }

    private func loaded(_ tab: Tab) async throws -> BrowserWebView {
        #expect(await until { tab.webView?.isLoading == false && tab.webView?.title == "page" })
        return try #require(tab.webView)
    }

    private func menuIsUp(in host: PageOverlay) -> Bool {
        host.promptOverlay.subviews.contains { ($0 as? AutofillMenu)?.dismissing == false }
    }

    /// A field for your own details, whose menu looks up no saved login.
    private let details = "<form><input id='n' name='name' autocomplete='name'></form>"

    private func clickDetails(_ webView: WKWebView) async throws {
        let (x, y) = try await spot("#n", in: webView)
        try await click(webView, x: x, y: y)
    }

    @Test func aFieldInAnInstalledAppGetsTheMenu() async throws {
        try await withPage(details) { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            let webView = try await loaded(app.tab)
            #expect(Autofill.isInFront(webView))
            try await clickDetails(webView)
            #expect(await until { menuIsUp(in: app) })
        }
    }

    /// Whether the page hands its arrow keys, Return and Esc to a menu.
    private func givesUpKeys(_ webView: WKWebView) async throws -> Bool {
        try await webView.callAsyncJavaScript("return window.__zigzagSuggesting === true", arguments: [:], in: nil, contentWorld: .defaultClient) as? Bool == true
    }

    /// The first page's arrow keys and Esc stayed dead once the menu had moved to another window.
    @Test func theMenuMovingToAnotherWindowGivesTheFirstPageItsKeysBack() async throws {
        try await withPage(details) { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            let mini = MiniWindowController.open(url: url)
            defer { mini.window?.close() }
            let first = try await loaded(app.tab), second = try await loaded(mini.tab)
            try await clickDetails(first)
            #expect(await until { menuIsUp(in: app) })
            #expect(try await givesUpKeys(first))
            try await clickDetails(second)
            #expect(await until { menuIsUp(in: mini) })
            #expect(!menuIsUp(in: app))
            #expect(try await !givesUpKeys(first))
            #expect(try await givesUpKeys(second))
        }
    }

    /// The page's own frame, as its messages name it.
    private func mainFrame(of webView: WKWebView) async throws -> WKFrameInfo {
        let heard = Heard()
        webView.configuration.userContentController.add(heard, contentWorld: .defaultClient, name: "passwordMenuTests")
        _ = try await webView.callAsyncJavaScript("webkit.messageHandlers.passwordMenuTests.postMessage({ kind: 'frame' }); return 1", arguments: [:],
                                                  in: nil, contentWorld: .defaultClient)
        #expect(await until { heard.frame != nil })
        return try #require(heard.frame)
    }

    private func toast(in host: PageOverlay) -> String? {
        host.promptOverlay.subviews.lazy.compactMap { $0 as? ToastView }.first { !$0.dismissing }?.label.stringValue
    }

    /// Zigzag Mini and installed apps only beeped, or said nothing of a strong password that wasn't saved.
    @Test func whatAFillHasToSayShowsInZigzagMiniAndInstalledApps() async throws {
        try await withPage("<form><input id='u' name='email' autocomplete='username'><input id='p' type='password'></form>") { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            let mini = MiniWindowController.open(url: url)
            defer { mini.window?.close() }
            let windows: [(PromptHost, Tab)] = [(app, app.tab), (mini, mini.tab)]
            for (host, tab) in windows {
                let webView = try await loaded(tab)
                let frame = try await mainFrame(of: webView)
                let here = try #require(Origin(webView.url)), elsewhere = try #require(Origin(URL(string: "https://other.example")))
                Autofill.shared.fillFromSystem(username: SecretString("sam"), password: SecretString("fake-pass"), into: (webView, frame, elsewhere))
                #expect(toast(in: host) == "This page changed before Zigzag could fill it. Click the field again.")
                Autofill.shared.fillFromSystem(username: SecretString(""), password: SecretString("fake-pass"), into: (webView, frame, here))
                #expect(await until { toast(in: host) == "Only the password was filled. Type your username." })
                Autofill.tellGenerated(saved: false, on: here, in: webView)
                #expect(toast(in: host) == "Couldn’t save the new password. Copy it before you leave this page.")
            }
        }
    }

    // MARK: Pop-up windows

    /// A pop-up `tab`'s page opened, on a page of `site`, once it's laid out; `store`: another store than the tab's own.
    private func openPopUp(_ site: URL, from tab: Tab, store: WKWebsiteDataStore? = nil) async throws -> PopupWindowController {
        let opener = try await loaded(tab), configuration = opener.configuration
        if let store { configuration.websiteDataStore = store }
        return try await openPopUp(site, configuration: configuration, parent: opener.window, opener: tab)
    }

    private func openPopUp(_ site: URL, configuration: WKWebViewConfiguration, parent: NSWindow?, opener: Tab?) async throws -> PopupWindowController {
        let webView = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: parent, opener: opener)
        let popup = try #require(PopupWindowController.showing(webView))
        await load(site.appendingPathComponent("signin"), in: webView)
        return popup
    }

    private func load(_ url: URL, in webView: WKWebView) async {
        webView.load(URLRequest(url: url))
        #expect(await until { !webView.isLoading && webView.title == "page" && webView.url?.path == url.path })
        for _ in 0..<250 {
            if let width = try? await webView.evaluateJavaScript("innerWidth") as? Double, width > 0 { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("the page never got its size")
    }

    @Test func aFieldInAPopUpGetsTheMenu() async throws {
        try await withPage(details) { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            let popup = try await openPopUp(url, from: app.tab)
            defer { popup.window?.close() }
            let webView = popup.webView
            #expect(Autofill.isInFront(webView))
            try await clickDetails(webView)
            #expect(await until { menuIsUp(in: popup) })
            #expect(!menuIsUp(in: app))
            if #available(macOS 27, *) { #expect(AutofillKeyIcon.shows(in: webView) == AutofillKeyIcon.shows(in: app.tab.webView)) }

            // It goes with the page it was for, and with the window.
            await load(url.appendingPathComponent("next"), in: webView)
            #expect(await until { !menuIsUp(in: popup) })
            try await clickDetails(webView)
            #expect(await until { menuIsUp(in: popup) })
            popup.window?.close()
            #expect(!menuIsUp(in: popup))
            #expect(!Autofill.isInFront(webView))
        }
    }

    /// A fill for another site than the pop-up's own puts nothing in, and says so over it.
    @Test func whatAFillHasToSayShowsInAPopUp() async throws {
        try await withPage("<form><input id='u' name='email' autocomplete='username'><input id='p' type='password'></form>") { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            let popup = try await openPopUp(url, from: app.tab)
            defer { popup.window?.close() }
            let webView = popup.webView
            let frame = try await mainFrame(of: webView)
            let here = try #require(Origin(webView.url)), elsewhere = try #require(Origin(URL(string: "https://other.example")))
            Autofill.shared.fillFromSystem(username: SecretString("sam"), password: SecretString("fake-pass"), into: (webView, frame, elsewhere))
            #expect(toast(in: popup) == "This page changed before Zigzag could fill it. Click the field again.")
            #expect(await value("p", in: webView) == "")
            Autofill.shared.fillFromSystem(username: SecretString(""), password: SecretString("fake-pass"), into: (webView, frame, here))
            #expect(await until { toast(in: popup) == "Only the password was filled. Type your username." })
            #expect(await value("p", in: webView) == "fake-pass")
        }
    }

    /// A private window's pop-up was taken for an everyday page: it has no tab to say otherwise.
    @Test func aPrivateWindowsPopUpIsPrivate() async throws {
        try await withPage(details) { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            let popup = try await openPopUp(url, from: app.tab, store: .nonPersistent())
            defer { popup.window?.close() }
            #expect(Autofill.isPrivate(popup.webView))
            // Your card is offered in no private window.
            try await clickDetails(popup.webView)
            #expect(await clicksReach(popup.webView, "n"))
            #expect(!menuIsUp(in: popup))
        }
    }

    // MARK: Saving from a pop-up window

    private func form(password: String, button: String) -> String {
        """
        <meta charset="utf-8"><form onsubmit="event.preventDefault()"><input id="u" name="email" autocomplete="username">
        <input id="p" type="password" autocomplete="\(password)"><button id="go">\(button)</button></form>
        """
    }

    /// Runs `body` with a pop-up on a page of `html`, which an installed app's page on another site opened, and an empty
    /// vault in place of yours.
    private func withPopUp(_ html: String, store: WKWebsiteDataStore? = nil,
                           _ body: (_ app: WebAppWindowController, _ popup: PopupWindowController, _ vault: PasswordStore) async throws -> Void) async throws {
        try await withPage(html) { url in
            let vault = PasswordStore(label: "Zigzag Test memory", synchronizable: false), yours = PasswordCapture.shared.store
            PasswordCapture.shared.store = vault
            defer { PasswordCapture.shared.store = yours }
            let app = try openApp(url)
            defer { app.window?.close() }
            let port = try #require(url.port)
            let site = try #require(URL(string: "http://localhost:\(port)"))
            let popup = try await openPopUp(site, from: app.tab, store: store)
            defer { popup.window?.close() }
            defer { SavePasswordPrompt.debugClose() }
            try await body(app, popup, vault)
        }
    }

    /// Presses the form's button and gives a site the time it takes to answer.
    private func pressButton(_ webView: WKWebView) async throws {
        let (x, y) = try await spot("#go", in: webView)
        try await click(webView, x: x, y: y)
        try await Task.sleep(for: .milliseconds(200))
    }

    /// Fills the form as the menu does and presses its button.
    private func signIn(_ webView: WKWebView, password: String = "fake-pass") async throws {
        let site = try #require(Origin(webView.url))
        _ = try await webView.callAsyncJavaScript(Autofill.filler, arguments: ["username": "sam@example.com", "password": password,
                                                                               "expectedOrigin": site.description],
                                                  in: nil, contentWorld: .defaultClient)
        #expect(await value("p", in: webView) == password)
        try await pressButton(webView)
    }

    /// The site takes what was sent, as a page that signs in by script does: the form goes and the address changes.
    private func takeLogin(_ webView: WKWebView, to path: String) async throws {
        _ = try await webView.evaluateJavaScript("document.querySelector('form').remove(); history.pushState({}, '', '\(path)')")
    }

    /// Another form on the same page, after `takeLogin`.
    private func show(_ form: String, in webView: WKWebView) async throws {
        _ = try await webView.callAsyncJavaScript("document.body.insertAdjacentHTML('afterbegin', form); return 1", arguments: ["form": form],
                                                  in: nil, contentWorld: .page)
    }

    private func waitForLogin(in vault: PasswordStore, _ isDone: (Credential) -> Bool) async throws {
        for _ in 0..<500 {
            if let login = try await vault.all().first, isDone(login) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("the vault never changed")
    }

    private func asksToSave(in host: PromptHost) -> Bool {
        host.promptOverlay.subviews.contains { ($0 as? SavePasswordPrompt)?.dismissing == false }
    }

    /// A sign-in that ends on another site keeps its question while that page changes its own address, and loses it
    /// with the next site.
    @Test func aSignInThatLandsOnAnotherSiteKeepsItsQuestion() async throws {
        try await withPage("home") { url in
            let app = try openApp(url)
            defer { app.window?.close() }
            defer { SavePasswordPrompt.debugClose() }
            let page = try await loaded(app.tab)
            let login = try #require(Origin(URL(string: "https://login.example.com/")))
            SavePasswordPrompt.show(.save(username: "sam"), origin: login, password: SecretString("fake-pass"), in: app.tab)
            #expect(await until { asksToSave(in: app) })
            _ = try await page.evaluateJavaScript("history.pushState({}, '', '/home')")
            #expect(await until { app.tab.url?.path == "/home" })
            try await Task.sleep(for: .milliseconds(200))
            #expect(asksToSave(in: app))
            let port = try #require(url.port)
            app.tab.load(try #require(URL(string: "http://localhost:\(port)/")))
            #expect(await until { !asksToSave(in: app) })
        }
    }

    /// A login sent in a sign-in pop-up was never offered: the pop-up closes before anything could ask in it.
    @Test func aSignInPopUpThatClosesItselfOffersToSave() async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, popup, _ in
            try await signIn(popup.webView)
            #expect(!asksToSave(in: app))
            popup.webViewDidClose(popup.webView)
            #expect(popup.isClosed)
            #expect(await until { asksToSave(in: app) })
            // The page that opened it goes on, signed in: it's still asked there.
            app.tab.load(try #require(app.tab.url).appendingPathComponent("home"))
            #expect(await until { app.tab.url?.path == "/home" && app.tab.webView?.isLoading == false })
            #expect(asksToSave(in: app))
        }
    }

    /// Signed in, and the pop-up stays open until you close it.
    @Test func aPopUpYouCloseOnceSignedInOffersToSave() async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, popup, _ in
            try await signIn(popup.webView)
            try await takeLogin(popup.webView, to: "/home")
            #expect(await until(10) { PasswordCapture.shared.debugAsks(onClosing: popup) })
            #expect(!asksToSave(in: app))
            popup.window?.close()
            #expect(await until { asksToSave(in: app) })
        }
    }

    /// Signed in, then the password changed to a strong one: Save password? came up with the old one as the pop-up
    /// closed, and Save put it over the strong one.
    @Test func aStrongPasswordTakenSinceLeavesNothingToAsk() async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, popup, vault in
            let webView = popup.webView, site = try #require(Origin(webView.url))
            try await signIn(webView)
            try await takeLogin(webView, to: "/home")
            #expect(await until(10) { PasswordCapture.shared.debugAsks(onClosing: popup) })

            try await show(form(password: "new-password", button: "Change password"), in: webView)
            #expect(try await fillStrong(webView, origin: site.description)?["index"] as? Int == 0)
            try await PasswordCapture.shared.filledGenerated(SecretString("Strong-1-abc"), origin: site, username: "sam@example.com", sameForm: false, in: popup)
            try await pressButton(webView)
            try await takeLogin(webView, to: "/changed")
            try await waitForLogin(in: vault) { !$0.isPendingGenerated }

            popup.window?.close()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
            let saved = try await vault.all()
            #expect(saved.map(\.username) == ["sam@example.com"])
            let kept = try await vault.password(for: try #require(saved.first).id)
            #expect(kept.matches(SecretString("Strong-1-abc")))
        }
    }

    /// A wrong password on the way to a page without a form, then the saved one: Update password? came up with the wrong
    /// one as the pop-up closed.
    @Test func aLaterSignInLeavesNothingToAsk() async throws {
        let html = form(password: "current-password", button: "Sign in")
        try await withPopUp(html) { app, popup, vault in
            let webView = popup.webView, site = try #require(Origin(webView.url))
            try await vault.save(origin: site, username: "sam@example.com", password: SecretString("right-pass"))
            try await signIn(webView, password: "wrong-one")
            try await takeLogin(webView, to: "/code")
            #expect(await until(10) { PasswordCapture.shared.debugAsks(onClosing: popup) })

            try await show(html, in: webView)
            try await signIn(webView, password: "right-pass")
            try await takeLogin(webView, to: "/home")
            try await waitForLogin(in: vault) { $0.lastUsed != nil }
            popup.window?.close()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
        }
    }

    /// The account got a newer password elsewhere while the pop-up stayed open.
    @Test func aLoginChangedSinceIsNotAskedAbout() async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, popup, vault in
            let site = try #require(Origin(popup.webView.url))
            try await signIn(popup.webView)
            try await takeLogin(popup.webView, to: "/home")
            #expect(await until(10) { PasswordCapture.shared.debugAsks(onClosing: popup) })
            try await vault.save(origin: site, username: "sam@example.com", password: SecretString("newer-pass"))
            popup.window?.close()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
        }
    }

    /// A pop-up opened from another one with no tab of its own, and one whose tab has closed since, never asked.
    @Test(arguments: [false, true]) func aPopUpWithNoOpenTabAsksOverTheWindowItCameFrom(fromAPopUp: Bool) async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, first, _ in
            let site = try #require(URL(string: "/", relativeTo: first.webView.url)?.absoluteURL)
            let closed = Tab(url: nil, title: "Closed", spaceID: app.tab.spaceID)
            closed.close()
            let popup = try await openPopUp(site, configuration: first.webView.configuration, parent: fromAPopUp ? first.window : app.window,
                                            opener: fromAPopUp ? nil : closed)
            defer { popup.window?.close() }
            try await signIn(popup.webView)
            popup.webViewDidClose(popup.webView)
            #expect(await until { asksToSave(in: app) })
            withExtendedLifetime(closed) {}
        }
    }

    /// Closed by you, or by a Cancel in it or in the page that opened it, with the sign-in unanswered: the password may be
    /// wrong.
    @Test(arguments: ["you", "its Cancel", "its opener's Cancel"]) func aPopUpClosedBeforeTheSiteAnswersOffersNothing(by closer: String) async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, popup, _ in
            try await signIn(popup.webView)
            if closer == "you" {
                popup.window?.close()
            } else {
                let page = closer == "its Cancel" ? popup.webView : try #require(app.tab.webView)
                PageInput.notePress(in: page, at: ProcessInfo.processInfo.systemUptime + 2)
                popup.webViewDidClose(popup.webView)
            }
            #expect(popup.isClosed)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
        }
    }

    /// A Cancel in the form is often a submit button as far as the page goes, and the password was never sent.
    @Test(arguments: ["Cancel", "Abbrechen", "取消"]) func aPopUpsOwnCancelSendsNothing(button: String) async throws {
        try await withPopUp(form(password: "current-password", button: button)) { app, popup, _ in
            try await signIn(popup.webView)
            popup.webViewDidClose(popup.webView)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
        }
    }

    /// Cancel, a link for a forgotten password or any other link leads to a page without the form: what was typed, or
    /// sent and turned down with the password left in its field, was asked about.
    @Test(arguments: [false, true], ["Cancel", "Forgot password?", "忘记密码", "Help"])
    func aCancelThatLeadsToAnotherPageOffersNothing(sent: Bool, link: String) async throws {
        let html = form(password: "current-password", button: "Sign in") + """
        <a id="cancel" href="/canceled">\(link)</a><script>if (location.pathname !== '/signin') document.querySelector('form').remove()</script>
        """
        try await withPopUp(html) { app, popup, _ in
            let webView = popup.webView
            if sent {
                try await signIn(webView)
            } else {
                // As your own typing reaches the page.
                _ = try await webView.evaluateJavaScript("document.getElementById('p').focus(); document.execCommand('insertText', false, 'half-typed')")
                #expect(await value("p", in: webView) == "half-typed")
            }
            let (x, y) = try await spot("#cancel", in: webView)
            // The page may go while the click is still being waited for.
            try? await click(webView, x: x, y: y)
            #expect(await until { !webView.isLoading && webView.url?.path == "/canceled" })
            // A page says whether it has a form a moment after it has loaded.
            try await Task.sleep(for: .seconds(1))
            #expect(!PasswordCapture.shared.debugAsks(onClosing: popup))
            popup.webViewDidClose(webView)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
        }
    }

    /// A mistyped name put right, with the password left in its field: it's the right one that's asked about.
    @Test func aNamePutRightIsTheOneAskedAbout() async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in")) { app, popup, _ in
            let webView = popup.webView
            try await signIn(webView)
            _ = try await webView.evaluateJavaScript("document.getElementById('u').value = 'samantha@example.com'")
            try await pressButton(webView)
            // Emptied as the site answers, it's still that one.
            _ = try await webView.evaluateJavaScript("document.getElementById('u').value = ''")
            try await pressButton(webView)
            try await takeLogin(webView, to: "/home")
            #expect(await until(10) { PasswordCapture.shared.debugAsks(onClosing: popup) })
            popup.window?.close()
            #expect(await until { asksToSave(in: app) })
            let prompt = try #require(app.promptOverlay.subviews.compactMap { $0 as? SavePasswordPrompt }.first { !$0.dismissing })
            #expect(prompt.debugUsername == "samantha@example.com")
        }
    }

    /// A page that only asks to confirm your password shows no name: the login saved with it is the one meant.
    @Test(arguments: [true, false]) func confirmingASavedPasswordAsksNothing(saved: Bool) async throws {
        let html = """
        <meta charset="utf-8"><form onsubmit="event.preventDefault()"><input id="p" type="password" autocomplete="current-password"><button id="go">Confirm</button></form>
        """
        try await withPopUp(html) { app, popup, vault in
            let webView = popup.webView, site = try #require(Origin(webView.url))
            _ = try await vault.save(origin: site, username: "other@example.com", password: SecretString("another-pass"))
            _ = try await vault.save(origin: site, username: "sam@example.com", password: SecretString(saved ? "fake-pass" : "old-pass"))
            _ = try await webView.evaluateJavaScript("document.getElementById('p').focus(); document.execCommand('insertText', false, 'fake-pass')")
            #expect(await value("p", in: webView) == "fake-pass")
            try await pressButton(webView)
            try await takeLogin(webView, to: "/home")
            if saved {
                // Long enough for the new address to be looked at: it's saved already, so nothing waits to be asked.
                try await Task.sleep(for: .seconds(2))
                #expect(!PasswordCapture.shared.debugAsks(onClosing: popup))
            } else {
                #expect(await until(10) { PasswordCapture.shared.debugAsks(onClosing: popup) })
            }
            popup.window?.close()
            if saved {
                try await Task.sleep(for: .milliseconds(500))
                #expect(!asksToSave(in: app))
            } else {
                #expect(await until { asksToSave(in: app) })
            }
        }
    }

    /// A strong password whose form was canceled isn't the account's.
    @Test func aStrongPasswordCanceledInAPopUpStaysPending() async throws {
        try await withPopUp(form(password: "new-password", button: "Abbrechen")) { app, popup, vault in
            let webView = popup.webView, site = try #require(Origin(webView.url))
            #expect(try await fillStrong(webView, origin: site.description)?["index"] as? Int == 0)
            try await PasswordCapture.shared.filledGenerated(SecretString("Strong-1-abc"), origin: site, username: "new@example.com", sameForm: false, in: popup)
            try await pressButton(webView)
            popup.webViewDidClose(webView)
            try await Task.sleep(for: .milliseconds(500))
            #expect(try await vault.all().map(\.isPendingGenerated) == [true])
            #expect(!asksToSave(in: app))
        }
    }

    /// No site answers at the very press: a pop-up that closes with it was canceled, whatever its button says.
    @Test func aPopUpThatClosesAtThePressTookNothing() {
        let sent = Date()
        #expect(!PasswordCapture.closingTakes(sent: sent, pressed: sent, closed: sent.addingTimeInterval(0.01)))
        #expect(PasswordCapture.closingTakes(sent: sent, pressed: sent, closed: sent.addingTimeInterval(0.5)))
        // The page it went on to closes at once.
        #expect(PasswordCapture.closingTakes(sent: sent, leaving: true, pressed: sent, closed: sent.addingTimeInterval(0.01)))
        #expect(!PasswordCapture.closingTakes(sent: sent, pressed: sent.addingTimeInterval(2), closed: sent.addingTimeInterval(3)))
    }

    @Test func aPrivateWindowsPopUpOffersNothingToSave() async throws {
        try await withPopUp(form(password: "current-password", button: "Sign in"), store: .nonPersistent()) { app, popup, vault in
            try await signIn(popup.webView)
            popup.webViewDidClose(popup.webView)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asksToSave(in: app))
            #expect(try await vault.all().isEmpty)
        }
    }

    /// Use Strong Password in a sign-up pop-up: the account's login once the pop-up closes itself, no longer a pending one.
    @Test func aStrongPasswordInAPopUpSettlesAsItCloses() async throws {
        try await withPopUp(form(password: "new-password", button: "Sign up")) { app, popup, vault in
            let webView = popup.webView, site = try #require(Origin(webView.url))
            #expect(try await fillStrong(webView, origin: site.description)?["index"] as? Int == 0)
            try await PasswordCapture.shared.filledGenerated(SecretString("Strong-1-abc"), origin: site, username: "new@example.com", sameForm: false, in: popup)
            #expect(try await vault.all().map(\.isPendingGenerated) == [true])
            try await pressButton(webView)
            popup.webViewDidClose(webView)
            try await waitForLogin(in: vault) { !$0.isPendingGenerated }
            let saved = try await vault.all()
            #expect(saved.map(\.username) == ["new@example.com"] && saved.map(\.isPendingGenerated) == [false])
            #expect(!asksToSave(in: app))
        }
    }

    // MARK: Filling

    private func fill(_ webView: WKWebView, focusing id: String) async throws -> [String: Any]? {
        _ = try await webView.evaluateJavaScript("document.getElementById('\(id)').focus()")
        return try await webView.callAsyncJavaScript(Autofill.filler, arguments: ["username": "sam@example.com", "password": "fake-pass",
                                                                                 "expectedOrigin": "https://example.com"],
                                                     in: nil, contentWorld: .defaultClient) as? [String: Any]
    }

    private func value(_ id: String, in webView: WKWebView) async -> String? {
        try? await webView.evaluateJavaScript("document.getElementById('\(id)').value") as? String
    }

    @Test func aPasswordFillsUnderItsPlaceholder() async throws {
        let (webView, _, _, _) = await page(overlay)
        let result = try await fill(webView, focusing: "u")
        #expect(await value("u", in: webView) == "sam@example.com")
        // Before, the placeholder over it hid it from the filler, and choosing the login seemed to do nothing.
        #expect(await value("p", in: webView) == "fake-pass")
        #expect(result?["password"] as? Bool == true)
    }

    @Test func aFieldCoveredBySomethingElseStaysEmpty() async throws {
        // Something bigger than the field over it, or something you could press: it's not the field you see.
        let (webView, _, _, _) = await page("""
        <form><input id="u" name="email" autocomplete="username">
        <div style="position:relative"><input id="p" type="password"><div style="position:absolute;left:-20px;top:-20px;width:400px;height:80px;background:white"></div></div></form>
        """)
        let result = try await fill(webView, focusing: "u")
        #expect(await value("p", in: webView) == "")
        #expect(result?["password"] as? Bool == false)
    }

    @Test func aSavedLoginPickedInANewPasswordFieldFillsIt() async throws {
        // A sign-in Zigzag took for a sign-up (two password boxes on the page): the login you chose goes in.
        let (webView, _, _, _) = await page("""
        <input id="u" placeholder="Username"><input id="p" type="password"><input id="p2" type="password">
        """)
        let result = try await fill(webView, focusing: "p")
        #expect(await value("p", in: webView) == "fake-pass")
        #expect(await value("p2", in: webView) == "")
        #expect(result?["password"] as? Bool == true)
    }

    @Test func aChangeOfPasswordStillFillsTheCurrentOne() async throws {
        let (webView, _, _, _) = await page("""
        <form><input id="u" autocomplete="username"><input id="old" type="password" autocomplete="current-password">
        <input id="new" type="password" autocomplete="new-password"><input id="again" type="password" autocomplete="new-password"></form>
        """)
        _ = try await fill(webView, focusing: "new")
        #expect(await value("old", in: webView) == "fake-pass")
        #expect(await value("new", in: webView) == "")
    }

    /// The field scrolled out of view: nothing is filled.
    @Test func aFieldScrolledAwayIsNotFilled() async throws {
        let (webView, _, _, _) = await page("""
        <form style="position:absolute;top:250vh"><input id="u" autocomplete="username"><input id="p" type="password"></form>
        """)
        _ = try await webView.evaluateJavaScript("document.getElementById('p').focus({ preventScroll: true })")
        let result = try await webView.callAsyncJavaScript(Autofill.filler, arguments: ["username": "sam@example.com", "password": "fake-pass",
                                                                                       "expectedOrigin": "https://example.com"],
                                                           in: nil, contentWorld: .defaultClient) as? [String: Any]
        #expect(result?["password"] as? Bool == false)
        #expect(await value("p", in: webView) == "")
        #expect(await value("u", in: webView) == "")
    }

    private func fillStrong(_ webView: WKWebView, origin: String = "https://example.com") async throws -> [String: Any]? {
        try await webView.callAsyncJavaScript(Autofill.generatedFiller, arguments: ["candidates": ["Strong-1-abc", "Strong-2-def"], "expectedOrigin": origin],
                                              in: nil, contentWorld: .defaultClient) as? [String: Any]
    }

    /// A strong password fills only on the site it was offered for.
    @Test func aStrongPasswordChecksTheSite() async throws {
        let (webView, _, _, _) = await page("<form><input id='n' type='password' autocomplete='new-password'></form>")
        _ = try await webView.evaluateJavaScript("document.getElementById('n').focus()")
        let moved = try await fillStrong(webView, origin: "https://other.example")
        #expect(moved?["moved"] as? Bool == true)
        #expect(await value("n", in: webView) == "")
        let filled = try await fillStrong(webView)
        #expect(filled?["index"] as? Int == 0)
        #expect(await value("n", in: webView) == "Strong-1-abc")
    }

    /// Another strong password in the same form is a retry; in another form it isn't.
    @Test func aStrongPasswordKnowsItsForm() async throws {
        let (webView, _, _, _) = await page("""
        <form id="a"><input id="n1" type="password" autocomplete="new-password"></form>
        <form id="b"><input id="n2" type="password" autocomplete="new-password"></form>
        """)
        _ = try await webView.evaluateJavaScript("document.getElementById('n1').focus()")
        #expect(try await fillStrong(webView)?["sameForm"] as? Bool == false)
        #expect(try await fillStrong(webView)?["sameForm"] as? Bool == true)
        _ = try await webView.evaluateJavaScript("document.getElementById('n2').focus()")
        #expect(try await fillStrong(webView)?["sameForm"] as? Bool == false)
    }

    @Test func aPageThatMovedOnSaysSo() async throws {
        let (webView, _, _, _) = await page("<input id='p' type='password'>")
        _ = try await webView.evaluateJavaScript("document.getElementById('p').focus()")
        let result = try await webView.callAsyncJavaScript(Autofill.filler, arguments: ["username": "", "password": "fake-pass", "expectedOrigin": "https://other.example"],
                                                           in: nil, contentWorld: .defaultClient) as? [String: Any]
        #expect(result?["moved"] as? Bool == true)
        #expect(await value("p", in: webView) == "")
    }

    // MARK: The menu's rows

    private func login(_ site: String, _ username: String) -> Credential {
        Credential(id: UUID(), origin: Origin(URL(string: site))!, username: username, title: "", notes: "", otpAuth: "",
                   created: Date(), modified: Date(), lastUsed: nil)
    }

    private func names(_ items: [AutofillMenu.Item]) -> [String] {
        items.map { item in
            switch item {
            case .login(let login): login.username
            case .generate: "strong"
            case .note: "note"
            case .elsewhere(let logins): "elsewhere: " + logins.map(\.username).joined(separator: ",")
            default: "other"
            }
        }
    }

    @Test func aNewPasswordFieldOffersAStrongOneAndYourLogins() throws {
        let here = try #require(Origin(URL(string: "https://www.example.com")))
        let mine = login("https://www.example.com", "sam"), mail = login("https://mail.example.com", "mail")
        #expect(names(Autofill.menuItems([mine, mail], on: here, newPassword: true, systemPasswords: false)) == ["strong", "sam", "elsewhere: mail"])
        #expect(names(Autofill.menuItems([], on: here, newPassword: true, systemPasswords: false)) == ["strong"])
        // A private window keeps no new password: a row says so, and the logins are still there.
        #expect(names(Autofill.menuItems([mine], on: here, newPassword: true, isPrivate: true, systemPasswords: false)) == ["note", "sam"])
        // A sign-in field: logins only.
        #expect(names(Autofill.menuItems([mine], on: here, systemPasswords: false)) == ["sam"])
        // Never more rows than the menu lists, the strong password and the other parts of the site kept.
        let many = (0..<12).map { login("https://www.example.com", "user\($0)") }
        let items = names(Autofill.menuItems(many + [mail], on: here, newPassword: true, systemPasswords: false))
        #expect(items.count == AutofillMenu.maxRows)
        #expect(items.first == "strong")
        #expect(items.last == "elsewhere: mail")
    }

    /// The logins for other parts of the site, once that row is picked, end with Passwords… as every list does.
    @Test func theOtherPartsOfTheSiteEndWithPasswords() {
        let many = (0..<12).map { login("https://mail.example.com", "user\($0)") }
        let items = Autofill.elsewhereItems(many)
        #expect(items.count == AutofillMenu.maxRows)
        #expect(names(items).first == "user0")
        guard case .systemPasswords? = items.last else { Issue.record("no Passwords… row"); return }
    }

    /// The cursor stays in the page's field, so each row the arrow keys reach is said.
    @Test func theArrowKeysSayWhichRowTheyreOn() throws {
        let origin = try #require(Origin(URL(string: "https://example.com")))
        let menu = AutofillMenu(items: [.login(login("https://example.com", "sam")), .systemPasswords], origin: origin)
        var heard: [String] = []
        let listening = Announcement.debugPosted.observe { heard.append($0) }
        defer { listening.cancel() }
        menu.move(1)
        menu.move(1)
        #expect(heard.count == 2)
        #expect(heard.first?.hasPrefix("sam") == true)
        #expect(heard.last?.hasPrefix("Passwords…") == true)
    }

    @Test func theNoteRowTakesNoClick() throws {
        let menu = AutofillMenu(items: [.note(.privateWindow)], origin: try #require(Origin(URL(string: "https://example.com"))))
        var picked = false
        menu.onPick = { _ in picked = true }
        #expect(menu.subviews.compactMap { $0 as? InteractiveView }.allSatisfy { !$0.isEnabled })
        #expect(!picked)
    }

    /// One highlight glides between rows, as in every drawn menu: the arrow keys put it on a row, the pointer takes it
    /// to another, and no row lights on its own.
    @Test func oneHighlightGlidesBetweenRows() throws {
        let origin = try #require(Origin(URL(string: "https://example.com")))
        let menu = AutofillMenu(items: [.login(login("https://example.com", "sam")), .login(login("https://example.com", "alex")), .systemPasswords], origin: origin)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView?.addSubview(menu)
        menu.frame = NSRect(x: 20, y: 20, width: 320, height: menu.contentHeight)
        menu.layoutSubtreeIfNeeded()
        #expect(!menu.debugHighlight.shown)
        menu.move(1)
        #expect(menu.debugHighlight.shown)
        #expect(menu.debugHighlight.frame == menu.debugRowFrame(0))
        menu.debugHover(1, true)
        #expect(menu.debugHighlight.frame == menu.debugRowFrame(1))
        #expect(menu.debugHighlight.gliding == !Tokens.Motion.reduceMotion)
        // Off the row it chose, nothing is chosen, as in MenuPanel.
        menu.debugHover(1, false)
        #expect(!menu.debugHighlight.shown)
        #expect(!menu.debugRowsFilled)
        _ = window
    }

    /// Rows are inset as in every drawn menu, so the highlight's corners run with the panel's.
    @Test func rowsAreInsetAsInOtherMenus() throws {
        let menu = AutofillMenu(items: [.generate], origin: try #require(Origin(URL(string: "https://example.com"))))
        menu.frame = NSRect(x: 0, y: 0, width: 320, height: menu.contentHeight)
        menu.layoutSubtreeIfNeeded()
        let inset = Tokens.Metric.panelInset
        #expect(menu.debugRowFrame(0) == menu.bounds.insetBy(dx: inset, dy: inset))
    }

    /// With the pointer resting on a row, the arrow keys move the highlight on from it, and Return fills the row lit.
    @Test func theKeysTakeTheHighlightFromThePointer() throws {
        let origin = try #require(Origin(URL(string: "https://example.com")))
        let menu = AutofillMenu(items: [.login(login("https://example.com", "sam")), .login(login("https://example.com", "alex")), .systemPasswords], origin: origin)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView?.addSubview(menu)
        menu.frame = NSRect(x: 20, y: 20, width: 320, height: menu.contentHeight)
        menu.layoutSubtreeIfNeeded()
        menu.debugHover(0, true)
        guard case .login(let first)? = menu.selected else { Issue.record("no row chosen"); return }
        #expect(first.username == "sam")
        menu.move(1)
        #expect(menu.debugHighlight.frame == menu.debugRowFrame(1))
        guard case .login(let next)? = menu.selected else { Issue.record("no row chosen"); return }
        #expect(next.username == "alex")
        // The pointer leaving the row it no longer lights keeps the keys' choice.
        menu.debugHover(0, false)
        #expect(menu.debugHighlight.frame == menu.debugRowFrame(1))
        _ = window
    }
}
