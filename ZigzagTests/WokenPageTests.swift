import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A tab woken from sleep, or brought back by a relaunch, comes back where you were, under a sharp picture (#1044).
@MainActor @Suite(.serialized)
struct WokenPageTests {
    /// Notes where the page is, and how long it is, each frame it changes.
    private static let watch = """
        <script>
        window.seen = [];
        (function tick() {
          const at = [Math.round(scrollY), document.documentElement.scrollHeight], last = seen[seen.length - 1];
          if (!last || last[1] !== at[0] || last[2] !== at[1]) seen.push([performance.timeOrigin + performance.now(), ...at]);
          requestAnimationFrame(tick);
        })();
        </script>
        """
    private static func rows(_ count: Int) -> String {
        (0..<count).map { "<p style='height:40px;margin:0;font:15px sans-serif;background:hsl(\($0 * 7 % 360) 60% 85%)'>Row \($0) of the page</p>" }.joined()
    }

    enum Kind: String, CaseIterable {
        /// All there at once; with a picture that takes two seconds; filled by script 0.9 s after it loads; growing
        /// as a feed does.
        case plain, slowPicture, late, feed

        @MainActor var html: String {
            let head = "<!doctype html><body style='margin:0;background:#fff'>\(WokenPageTests.watch)"
            switch self {
            case .plain: return head + WokenPageTests.rows(300)
            case .slowPicture: return head + "<img src='/slow.png' width=10 height=10>" + WokenPageTests.rows(300)
            case .late: return head + "<div id=a><h1>Loading</h1></div><script>setTimeout(() => { a.innerHTML = `\(WokenPageTests.rows(300))`; }, 900)</script>"
            case .feed: return head + """
                <div id=a>\(WokenPageTests.rows(30))</div><script>let n = 0;
                const t = setInterval(() => { a.insertAdjacentHTML('beforeend', `\(WokenPageTests.rows(60))`); if (++n > 5) clearInterval(t); }, 200)</script>
                """
            }
        }
    }

    enum Way: String, CaseIterable { case sleep, relaunch }

    /// How the tab looked as it came back.
    private struct Look: Equatable {
        var cover: PageHolder.Cover?
        var shows: Bool
        var pixels: Int
        var commits: Int
    }

    /// The page at `kind`, scrolled to 6000, left and put to sleep (or its tab made again, as a relaunch does), then
    /// gone back to. `body` gets the tab, the time it was gone back to (ms since 1970), and the looks since.
    private func woken(_ kind: Kind, _ way: Way, width: CGFloat = 1900, refreshDelay: Double = 0, seconds: Double = 4,
                       during: ((Tab) async throws -> Void)? = nil,
                       _ body: (Tab, Double, [(ms: Double, look: Look)]) async throws -> Void) async throws {
        let html = kind.html
        // A cache miss can send WebKit back to the server for the restored document itself.
        // Hold only the refresh Zigzag asks for once that document has committed.
        let restored = Counter()
        let server = try LocalPageServer { _, path in
            if path == "/slow.png" { return .init(status: "404 Not Found", delay: 2) }
            guard path == "/page" else { return .html("<!doctype html><body>other") }
            var page = LocalPageServer.Reply.html(html)
            if restored.current > 0 { page.delay = refreshDelay }
            return page
        }
        let base = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        var manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let left = Tab(url: base.appendingPathComponent("page"), title: "Left", spaceID: space)
        let other = Tab(url: base.appendingPathComponent("other"), title: "Other", spaceID: space)
        manager.adopt([left, other], in: space)
        manager.select(left)
        // AppKit can clamp the height a turn after ordering. Both windows need the same viewport
        // when the tab is selected, or the saved picture is correctly rejected as a different size.
        let height = min(900, NSScreen.main?.visibleFrame.height ?? 900)
        func openWindow(for manager: TabManager) throws -> BrowserWindowController {
            let frame = NSRect(x: -6000, y: 200, width: width, height: height)
            let controller = BrowserWindowController(tabManager: manager, frame: frame)
            let window = try #require(controller.window as? BrowserWindow)
            window.orderBack(nil)
            // Ordering on a small display can shrink the page below the snapshot width.
            window.isParked = true
            window.setFrame(NSRect(origin: window.frame.origin, size: frame.size), display: true)
            window.isParked = false
            return controller
        }
        var controller = try openWindow(for: manager)
        defer {
            controller.window?.close()
            SnapshotStore.remove(left.id)
        }
        #expect(await until { left.webView?.isLoading == false && left.pageShows })
        for _ in 0..<200 {
            let at = try await left.webView?.evaluateJavaScript("scrollTo(0, 6000); scrollY") as? Double
            if at == 6000 { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        // As your own scroll does.
        left.scrolled()
        #expect(await until { left.place?.y == 6000 })
        let history = left.interactionStateForSaving
        let pageSize = try #require(left.webView?.frame.size)
        manager.select(other)
        #expect(await until { left.pictured != nil })
        var tab = left
        switch way {
        case .sleep:
            left.suspend(because: "test", chosen: true)
            #expect(await until { left.isAsleep })
        case .relaunch:
            // Through the session's own file format, into a window of its own.
            let saved = try JSONDecoder().decode(SessionState.TabState.self, from: JSONEncoder().encode(SessionState.TabState(left)))
            SnapshotStore.finishWriting()
            tab = Tab(id: left.id, url: left.url, title: "Left", spaceID: space, interactionState: history)
            saved.apply(to: tab)
            tab.isRestored = true
            controller.window?.close()
            manager.invalidate()
            SnapshotStore.letGo(left.id)
            manager = TabManager(spaceID: space)
            let beside = Tab(url: other.url, title: "Other", spaceID: space)
            manager.adopt([beside, tab], in: space)
            manager.select(beside)
            controller = try openWindow(for: manager)
            #expect(await until { beside.pageShows })
            try #require(beside.webView?.frame.size == pageSize)
        }
        let committed = tab.changed.observe { if $0 == .document { _ = restored.next() } }
        defer { committed.cancel() }
        let start = Date().timeIntervalSince1970 * 1000
        manager.select(tab)
        var looks: [(ms: Double, look: Look)] = []
        var acted = false
        while Date().timeIntervalSince1970 * 1000 - start < seconds * 1000 {
            let look = Look(cover: tab.pageHolder?.covering, shows: tab.pageShows, pixels: tab.pageHolder?.debugPicturePixels ?? 0, commits: tab.documentCommits)
            if looks.last?.look != look { looks.append((Date().timeIntervalSince1970 * 1000 - start, look)) }
            if let during, !acted, tab.documentCommits >= (way == .sleep ? 3 : 2) {
                acted = true
                try await during(tab)
            }
            try await Task.sleep(for: .milliseconds(4))
        }
        try await body(tab, start, looks)
    }

    /// A page scrolled to 3000, with a comment half written if `typing`, then left for another tab. Each time it's asked
    /// for, the server sends what `page` says for that turn (counted from 1); `/held.png` never comes.
    private func leaving(typing: Bool, page: @escaping @Sendable (Int) -> LocalPageServer.Reply,
                         _ body: (TabManager, Tab, Tab) async throws -> Void) async throws {
        let asked = Counter()
        let server = try LocalPageServer { _, path in
            if path == "/held.png" { return nil }
            guard path == "/page" else { return .html("<!doctype html><body>other") }
            var reply = page(asked.next())
            // Never WebKit's own copy of it.
            reply.headers["Cache-Control"] = "no-store"
            return reply
        }
        let base = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: base.appendingPathComponent("page"), title: "Left", spaceID: space)
        let other = Tab(url: base.appendingPathComponent("other"), title: "Other", spaceID: space)
        manager.adopt([tab, other], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 800))
        controller.window?.orderBack(nil)
        defer {
            controller.window?.close()
            SnapshotStore.remove(tab.id)
        }
        #expect(await until { tab.webView?.isLoading == false && tab.pageShows })
        try await scroll(tab, to: 3000)
        if typing { try await type("half written", in: tab) }
        manager.select(other)
        let state = await read(tab)
        let typed = typing ? Self.typed : []
        try #require(state?.scroll.y == 3000 && state?.fields == typed, "\(String(describing: state))")
        try await body(manager, tab, other)
    }

    private static let typed = [PageState.Field(selector: "#note", value: "half written")]
    /// A page with a field for a comment and room to scroll.
    private static let longPage = "<!doctype html><body style='margin:0'><textarea id='note'></textarea>" + rows(300)

    private func scroll(_ tab: Tab, to y: Double) async throws {
        for _ in 0..<200 {
            if try await tab.webView?.evaluateJavaScript("scrollTo(0, \(y)); scrollY") as? Double == y { return }
            try await Task.sleep(for: .milliseconds(30))
        }
        Issue.record("the page never scrolled to \(y)")
    }

    /// The comment field holds `text`, as if you'd typed it, or cleared it.
    private func type(_ text: String, in tab: Tab) async throws {
        for _ in 0..<200 {
            let typed = try await tab.webView?.evaluateJavaScript("""
                (() => { const note = document.getElementById('note'); if (!note) return false;
                  note.value = '\(text)'; window.__zigzagTyped.add(note); return true; })()
                """, in: nil, contentWorld: .defaultClient) as? Bool
            if typed == true { return }
            try await Task.sleep(for: .milliseconds(30))
        }
        Issue.record("the page has no comment field")
    }

    /// What's in the comment field.
    private func note(_ tab: Tab) async -> String? {
        try? await tab.webView?.evaluateJavaScript("document.getElementById('note').value") as? String
    }

    /// What's read of the page now, as it's left.
    private func read(_ tab: Tab) async -> PageState? {
        await withCheckedContinuation { (done: CheckedContinuation<PageState?, Never>) in tab.readPageState { done.resume(returning: $0) } }
    }

    /// The process of a page out of sight ends, as macOS ends one when memory is short.
    private func stop(_ tab: Tab) async throws {
        let page = try #require(tab.webView)
        page.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
        try await Task.sleep(for: .milliseconds(300))
        // WebKit's word that it ended, in case ending it from here doesn't bring it.
        tab.webViewWebContentProcessDidTerminate(page)
    }

    /// Exercise the real message handler and reload with a deterministic media clock.
    @Test(arguments: [false, true])
    func aVisibleStoppedPageGetsItsVideoPositionBackOnlyOnce(inShadow: Bool) async throws {
        try await checkVideoReload(inShadow: inShadow, when: .visible)
    }

    @Test(arguments: [false, true])
    func aBackgroundVideoRecoversOnlyOnAutomaticReload(manual: Bool) async throws {
        try await checkVideoReload(inShadow: false, when: manual ? .manual : .deferred)
    }

    private enum VideoReload { case visible, deferred, manual }

    private func checkVideoReload(inShadow: Bool, when mode: VideoReload) async throws {
        let html = Self.longPage + (inShadow
            ? "<div id='player'></div><script>document.getElementById('player').attachShadow({mode:'open'}).innerHTML='<video></video>'</script>"
            : "<video></video>")
        let video = inShadow ? "document.getElementById('player').shadowRoot.querySelector('video')" : "document.querySelector('video')"
        try await leaving(typing: false, page: { _ in .html(html) }) { manager, tab, other in
            manager.select(tab)
            let page = try #require(tab.webView)
            try #require(await until { page.window != nil && !page.isLoading && tab.pageShows })
            _ = try await page.evaluateJavaScript(inShadow ? "window.__zigzagVideos.look()" : "window.__zigzagVideos.report()", in: nil, in: .defaultClient)
            try #require(await until { PageVideos.shared.frames(in: page).contains { $0.isMain } })
            let frame = try #require(PageVideos.shared.frames(in: page).first { $0.isMain })
            let controller = page.configuration.userContentController
            let clock = WKUserScript(source: """
            Object.defineProperties(\(video), {
              currentSrc: {value: 'https://example.org/movie'}, duration: {value: 120},
              readyState: {value: 4}, currentTime: {value: 0, writable: true}
            });
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)
            controller.addUserScript(clock)
            defer { OwnScripts.remove(from: controller) { $0 === clock } }
            _ = try await page.callAsyncJavaScript("""
            window.webkit.messageHandlers.\(PageVideos.messageName).postMessage({
              id, place: true, page: location.href, source: 'https://example.org/movie', time: 31, duration: 120
            });
            """, arguments: ["id": frame.id], in: nil, contentWorld: .defaultClient)
            try #require(await until { PageVideos.shared.playbackPlace(in: page)?.time == 31 })
            if mode != .visible {
                manager.select(other)
                try #require(await until { page.window == nil && other.webView?.window != nil })
                try #require(PageVideos.shared.playbackPlace(in: page)?.time == 31)
            }
            let commits = tab.documentCommits
            tab.webViewWebContentProcessDidTerminate(page)
            if mode != .visible {
                #expect(!page.isLoading)
                if mode == .manual {
                    tab.reload()
                    try #require(await until { tab.documentCommits > commits && !page.isLoading })
                }
                manager.select(tab)
            }
            try #require(await until { tab.documentCommits > commits && tab.pageShows && !page.isLoading })
            @MainActor func position() async throws -> Double? {
                try await page.callAsyncJavaScript("return \(video).currentTime",
                                                   arguments: [:], in: nil, contentWorld: .defaultClient) as? Double
            }
            if mode != .manual {
                for _ in 0..<100 {
                    if (try? await position()) == 31 { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
            }
            let restored = try await position()
            #expect(restored == (mode == .manual ? 0 : 31))
            #expect(tab.documentCommits == commits + 1)
            #expect(PageVideos.shared.playbackPlace(in: page) == nil)
            page.reload()
            try #require(await until { tab.documentCommits > commits + 1 && !page.isLoading && tab.pageShows })
            let reloaded = try await position()
            #expect(reloaded == 0)
        }
    }

    /// Left again before its page has come back, a tab keeps where you were and what you'd typed until it has (#1057).
    @Test(arguments: ["sleep", "stop"])
    func leavingBeforeThePageIsBackKeepsWhereYouWere(how: String) async throws {
        let html = Self.longPage, typing = how == "stop", typed = typing ? Self.typed : [], written = typing ? "half written" : ""
        try await leaving(typing: typing, page: { turn in
            var reply = LocalPageServer.Reply.html(html)
            reply.delay = turn > 1 ? 1.5 : 0
            return reply
        }) { manager, tab, other in
            if how == "stop" {
                try await stop(tab)
            } else {
                tab.suspend(because: "test", chosen: true)
                #expect(await until { tab.isAsleep })
            }
            let commits = tab.documentCommits
            manager.select(tab)
            try await Task.sleep(for: .milliseconds(200))
            manager.select(other)
            let state = await read(tab)
            #expect(tab.documentCommits == commits && !tab.pageShows, "the page came too soon to say")
            #expect(state?.scroll.y == 3000 && tab.place?.y == 3000, "\(String(describing: state))")
            #expect(state?.fields == typed)
            // Gone back to, it comes back with both.
            manager.select(tab)
            var y: Double?, text: String?
            for _ in 0..<500 {
                y = try? await tab.webView?.evaluateJavaScript("scrollY") as? Double
                text = await note(tab)
                if tab.pageShows, y == 3000, text == written { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(tab.pageShows && y == 3000 && text == written, "at \(y ?? -1), holding \(text ?? "nothing")")
        }
    }

    /// Seen but still loading as you leave it: too short yet, it keeps where you were; where you took it since is kept
    /// instead. What you'd typed, which goes back once it has loaded, stays either way.
    @Test(arguments: [false, true])
    func aPageHalfBackKeepsWhatIsntThereYet(scrolled: Bool) async throws {
        let html = Self.longPage
        try await leaving(typing: true, page: { turn in
            turn == 1 ? .html(html) : .html(scrolled ? html + "<img src='/held.png'>" : "<!doctype html><body><h1>Loading</h1><img src='/held.png'>")
        }) { manager, tab, other in
            try await stop(tab)
            let commits = tab.documentCommits
            manager.select(tab)
            #expect(await until { tab.documentCommits > commits && tab.pageShows })
            if scrolled { try await scroll(tab, to: 500) }
            #expect(tab.webView?.isLoading == true)
            manager.select(other)
            let state = await read(tab)
            #expect(state?.scroll.y == (scrolled ? 500 : 3000), "\(String(describing: state))")
            #expect(tab.place?.y == (scrolled ? 500 : 3000))
            #expect(state?.fields == Self.typed)
        }
    }

    /// A comment you write and send while its page is still loading back isn't kept, nor put back as the page finishes,
    /// whether or not you've left the tab again since (#1057).
    @Test(arguments: [false, true])
    func whatYouSentWhileItLoadsStaysGone(leftAgain: Bool) async throws {
        let html = Self.longPage
        try await leaving(typing: true, page: { turn in .html(turn == 1 ? html : html + "<img src='/held.png'>") }) { manager, tab, other in
            try await stop(tab)
            let commits = tab.documentCommits
            manager.select(tab)
            #expect(await until { tab.documentCommits > commits && tab.pageShows })
            try await type("written since", in: tab)
            manager.select(other)
            let written = await read(tab)
            #expect(written?.fields == [PageState.Field(selector: "#note", value: "written since")])
            manager.select(tab)
            // The site empties its field once the comment is sent.
            try await type("", in: tab)
            if leftAgain {
                manager.select(other)
                let state = await read(tab)
                #expect(state?.fields == [] && tab.pageState?.hasTypedText == false, "\(String(describing: state))")
            }
            let page = try #require(tab.webView)
            #expect(page.isLoading, "it finished too soon to say")
            // As when the image it waits for comes.
            tab.webView(page, didFinish: nil)
            try await Task.sleep(for: .milliseconds(600))
            let text = await note(tab)
            #expect(text == "", "brought back: \(text ?? "nothing")")
        }
    }

    /// A form sent as you leave its tab: once the next page is here, what you typed and picked no longer keeps the tab
    /// awake (#1057). With an error page there instead it does, as Back may still have it.
    @Test(arguments: [false, true])
    func whatYouSentAsYouLeftNoLongerKeepsTheTabAwake(fails: Bool) async throws {
        let html = Self.longPage
        try await leaving(typing: true, page: { turn in fails && turn == 2 ? .init(status: "502 Bad Gateway") : .html(html) }) { _, tab, _ in
            _ = try await tab.webView?.evaluateJavaScript("window.__zigzagFileAt = Date.now(); true", in: nil, contentWorld: .defaultClient)
            _ = await read(tab)
            try #require(tab.pageState?.hasTypedText == true && tab.holdsChosenFile)
            let commits = tab.documentCommits
            tab.webView?.evaluateJavaScript("""
                const form = document.createElement('form'); form.method = 'post'; form.action = '/page'; document.body.append(form); form.submit()
                """, completionHandler: nil)
            #expect(await until { tab.documentCommits > commits && tab.webView?.isLoading == false })
            #expect(tab.showsErrorDocument == fails)
            #expect((tab.pageState?.hasTypedText == true) == fails && tab.holdsChosenFile == fails)
        }
    }

    /// Text typed in an editor in a frame, or in a field in a web component, keeps its tab awake until it's cleared, as
    /// any does. What it says isn't kept (#1057).
    @Test(arguments: ["frame", "component"])
    func textInAnEmbeddedEditorKeepsTheTabAwake(kind: String) async throws {
        let framed = kind == "frame"
        let html = Self.longPage + (framed ? "<iframe sandbox='allow-scripts' srcdoc='<textarea id=t></textarea>'></iframe>"
            : "<div id='host'></div><script>host.attachShadow({ mode: 'open' }).innerHTML = '<textarea id=t></textarea>'</script>")
        try await leaving(typing: false, page: { _ in .html(html) }) { _, tab, _ in
            let page = try #require(tab.webView)
            let frame = framed ? PageFrames.shared.frames(in: page).last : nil
            try #require((frame != nil) == framed)
            let field = framed ? "document.getElementById('t')" : "document.getElementById('host').shadowRoot.getElementById('t')"
            // As your own typing reaches the page, unlike a value its script sets.
            @MainActor func edit(_ command: String) async throws -> String? {
                try await page.evaluateJavaScript("(() => { const t = \(field); t.focus(); t.select(); document.execCommand(\(command)); return t.value })()",
                                                  in: frame, contentWorld: .defaultClient) as? String
            }
            let written = try await edit("'insertText', false, 'half written'")
            try #require(written == "half written")
            let holding = await read(tab)
            #expect(holding?.hasTypedText == true && holding?.fields == [], "\(String(describing: holding))")
            var refused: [Tab.StaysAwake] = []
            tab.suspend(because: "test", chosen: true) { refused.append($0) }
            #expect(await until { !refused.isEmpty || tab.isAsleep })
            #expect(refused == [.typedText])

            let cleared = try await edit("'delete'")
            try #require(cleared == "")
            #expect(await read(tab)?.hasTypedText == false)
        }
    }

    /// A page too busy to answer before one from another site has come: its late answer isn't taken for that page's.
    @Test func aLateAnswerIsntTakenForTheNextPages() async throws {
        let html = Self.longPage
        try await leaving(typing: true, page: { turn in
            var reply = LocalPageServer.Reply.html(html)
            reply.delay = turn > 1 ? 0.6 : 0
            return reply
        }) { _, tab, _ in
            let page = try #require(tab.webView), port = try #require(page.url?.port)
            let commits = tab.documentCommits
            // Another host has a page process of its own, which the busy one doesn't hold up.
            tab.load(try #require(URL(string: "http://localhost:\(port)/page")))
            try await Task.sleep(for: .milliseconds(200))
            page.evaluateJavaScript("for (const t = Date.now(); Date.now() - t < 2000;) {}", completionHandler: nil)
            let state = await read(tab)
            try #require(tab.documentCommits > commits, "the page came too late to say")
            #expect(state?.url.host() == "localhost" && state?.hasTypedText == false, "\(String(describing: state))")
            #expect(tab.pageState?.hasTypedText != true)
        }
    }

    /// Typed into the page as WebKit kept it, then left and come back to: it's in the page asked for in its place.
    @Test func whatYouTypeInAKeptPageGoesIntoTheOneAskedFor() async throws {
        let html = Self.longPage
        try await leaving(typing: false, page: { turn in
            var reply = LocalPageServer.Reply.html(html)
            reply.delay = turn > 2 ? 2 : 0
            return reply
        }) { manager, tab, other in
            tab.suspend(because: "test", chosen: true)
            #expect(await until { tab.isAsleep })
            let commits = tab.documentCommits
            manager.select(tab)
            #expect(await until { tab.documentCommits > commits })
            try await type("half written", in: tab)
            manager.select(other)
            let state = await read(tab)
            #expect(tab.documentCommits == commits + 1, "the page came too soon to say")
            #expect(state?.fields == Self.typed)
            manager.select(tab)
            #expect(await until { tab.documentCommits == commits + 2 && tab.webView?.isLoading == false })
            var text: String?
            for _ in 0..<200 {
                text = await note(tab)
                if text == "half written" { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(text == "half written", "holding \(text ?? "nothing")")
        }
    }

    /// A page that stopped and can't load as you go back to it: once it can, it comes back where you were, with what
    /// you'd typed, left meanwhile or not (#1057).
    @Test(arguments: [false, true])
    func aPageThatCouldntLoadComesBackWhereYouWere(left: Bool) async throws {
        let html = Self.longPage
        // An answer with nothing in it, which Zigzag's error page explains.
        try await leaving(typing: true, page: { turn in turn == 2 ? .init(status: "502 Bad Gateway") : .html(html) }) { manager, tab, other in
            try await stop(tab)
            manager.select(tab)
            #expect(await until { tab.showsErrorDocument && tab.pageShows && tab.webView?.isLoading == false })
            if left {
                manager.select(other)
                let state = await read(tab)
                #expect(state?.scroll.y == 3000 && tab.place?.y == 3000 && state?.fields == Self.typed, "\(String(describing: state))")
                manager.select(tab)
            }
            tab.reload()
            var y: Double?, text: String?
            for _ in 0..<500 {
                y = try? await tab.webView?.evaluateJavaScript("scrollY") as? Double
                text = await note(tab)
                if tab.pageShows, y == 3000, text == "half written" { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(!tab.showsErrorDocument && tab.pageShows && y == 3000 && text == "half written", "at \(y ?? -1), holding \(text ?? "nothing")")
        }
    }

    @Test func aStoppedPageHeldForAThumbnailWaitsUntilSelected() async throws {
        let html = Self.longPage, asks = Counter()
        try await leaving(typing: false, page: { _ in
            _ = asks.next()
            return .html(html)
        }) { manager, tab, other in
            let page = try #require(tab.webView)
            try #require(await until { other.webView?.window != nil && page.window == nil })
            let content = try #require(other.webView?.window?.contentView)
            let host = NSView(frame: content.bounds)
            content.addSubview(host, positioned: .below, relativeTo: nil)
            defer { host.removeFromSuperview() }
            let release = try #require(tab.holdOutOfSight(in: host, size: host.bounds.size))
            let before = asks.current
            try #require(page.window != nil && tab.isHeldOutOfSight)
            tab.webViewWebContentProcessDidTerminate(page)
            #expect(!page.isLoading)
            try await Task.sleep(for: .milliseconds(300))
            #expect(asks.current == before)
            release()
            manager.select(tab)
            #expect(await until { asks.current == before + 1 && tab.pageShows && !page.isLoading })
        }
    }

    /// Its page stopped out of sight and was loaded again there (Reload Page on its row): going to it loads nothing more.
    @Test func aStoppedPageLoadedAgainIsntReloadedAsYouGoToIt() async throws {
        let html = Self.longPage
        try await leaving(typing: false, page: { _ in .html(html) }) { manager, tab, _ in
            try await stop(tab)
            let stopped = tab.documentCommits
            tab.reload()
            #expect(await until { tab.documentCommits > stopped && tab.webView?.isLoading == false })
            let commits = tab.documentCommits
            manager.select(tab)
            #expect(tab.pageShows && tab.webView?.isLoading == false, "taken away as you went to it")
            try await Task.sleep(for: .milliseconds(500))
            #expect(tab.documentCommits == commits, "loaded again as you went to it")
        }
    }

    /// The same, gone to before the site has answered: the load on its way is the one that comes.
    @Test func aStoppedPageOnItsWayAgainIsAskedForOnce() async throws {
        let html = Self.longPage, asks = Counter()
        try await leaving(typing: false, page: { turn in
            _ = asks.next()
            var reply = LocalPageServer.Reply.html(html)
            reply.delay = turn > 1 ? 1 : 0
            return reply
        }) { manager, tab, _ in
            try await stop(tab)
            let before = asks.current, commits = tab.documentCommits
            tab.reload()
            #expect(await until { asks.current == before + 1 })
            manager.select(tab)
            #expect(tab.documentCommits == commits && !tab.pageShows, "the page came too soon to say")
            #expect(await until { tab.documentCommits > commits && tab.pageShows && tab.webView?.isLoading == false })
            #expect(asks.current == before + 1, "asked for again as you went to it")
        }
    }

    /// Stopped before it had finished loading, nothing of it is on its way any more: it's asked for as you go to it.
    @Test func aPageStoppedAsItLoadsIsAskedForAgain() async throws {
        let html = Self.longPage
        try await leaving(typing: false, page: { turn in .html(turn == 1 ? html : html + "<img src='/held.png'>") }) { manager, tab, other in
            for _ in 0..<2 {
                try await stop(tab)
                let commits = tab.documentCommits
                manager.select(tab)
                #expect(await until { tab.documentCommits > commits && tab.pageShows })
                #expect(tab.webView?.isLoading == true)
                manager.select(other)
            }
        }
    }

    private nonisolated final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func next() -> Int { lock.withLock { count += 1; return count } }
        var current: Int { lock.withLock { count } }
    }

    private func until(_ seconds: Double = 15, _ met: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 100) {
            if met() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return met()
    }

    /// Where the page has been since `start`: ms, scroll, height.
    private func places(_ tab: Tab, since start: Double) async throws -> [[Double]] {
        let text = try await tab.webView?.evaluateJavaScript("JSON.stringify(seen)") as? String ?? "[]"
        let rows = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[NSNumber]] ?? []
        return rows.map { [$0[0].doubleValue - start, $0[1].doubleValue, $0[2].doubleValue] }
    }

    @Test(arguments: Kind.allCases, Way.allCases)
    func aWokenPageShowsWhereYouWere(kind: Kind, way: Way) async throws {
        try await woken(kind, way) { tab, start, looks in
            let places = try await places(tab, since: start)
            let what = "\(kind) \(way): \(looks.map { "\(Int($0.ms)) \($0.look)" }) \(places.map { $0.map(Int.init) })"
            #expect(looks.first?.look.cover == .picture, "\(what)")
            let shown = try #require(looks.first { $0.look.shows }, "\(what)")
            #expect(looks.filter { $0.ms >= shown.ms }.allSatisfy { $0.look.cover == nil }, "\(what)")
            // The page asked for, not WebKit's copy of it about to be replaced by an empty one.
            #expect(shown.look.commits == looks.last?.look.commits, "shown before the page asked for: \(what)")
            let place = places.last { $0[0] <= shown.ms + 1 }
            #expect(place?[1] == 6000, "shown somewhere else: \(what)")
            #expect(places.last?[1] == 6000, "ended somewhere else: \(what)")
        }
    }

    @Test(arguments: Way.allCases)
    func aWidePagesPictureIsSharp(way: Way) async throws {
        try await woken(.late, way) { tab, _, looks in
            let page = try #require(tab.webView)
            let scale = page.window?.backingScaleFactor ?? 2
            try #require(page.bounds.width > PageHolder.pictureWidth)
            let pictured = looks.filter { $0.look.cover == .picture }
            #expect(pictured.last?.look.pixels == Int(page.bounds.width * scale), "\(looks)")
            // What's kept in memory is as big as before.
            #expect(tab.wakePicture?.width == Int(PageHolder.pictureWidth * scale))
            let sharp = pictured.first { $0.look.pixels == Int(page.bounds.width * scale) }
            let bytes = (try? Data(contentsOf: SnapshotStore.sharpFile(tab.id)).count) ?? 0
            print("SHARP \(way): \(Int(page.bounds.width * scale)) px, after \(Int(sharp?.ms ?? -1)) ms, \(bytes / 1024) KB on disk")
            #expect(bytes > 0)
        }
    }

    /// You scroll while the page is still coming back: it stays where you took it, and is seen at once.
    @Test(arguments: Way.allCases)
    func yourOwnScrollWins(way: Way) async throws {
        var scrolledAt = 0.0
        try await woken(.feed, way, during: { tab in
            guard let page = tab.webView else { return }
            // Once the page has drawn and its script hears the wheel.
            try await Task.sleep(for: .milliseconds(250))
            let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 60, wheel2: 0, wheel3: 0))
            // Aim at the document even when the pointer is outside the test window.
            let window = try #require(page.window)
            let middle = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
            let screen = window.convertPoint(toScreen: middle)
            let top = try #require(NSScreen.screens.first).frame.maxY
            wheel.location = CGPoint(x: screen.x, y: top - screen.y)
            page.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
            scrolledAt = Date().timeIntervalSince1970 * 1000
        }) { tab, start, looks in
            let places = try await places(tab, since: start)
            let what = "\(looks.map { "\(Int($0.ms)) \($0.look)" }) \(places.map { $0.map(Int.init) })"
            let shown = try #require(looks.first { $0.look.shows }, "\(what)")
            #expect(shown.ms < scrolledAt - start + 300, "it waited on after you scrolled: \(what)")
            #expect((places.last?[1] ?? 6000) < 5000, "taken back to where you were: \(what)")
        }
    }

    /// A site slow to answer: the page as WebKit kept it is seen after a few seconds, and once you may have moved it, it
    /// isn't moved again.
    @Test func aSlowSitesKeptPageIsSeenMeanwhile() async throws {
        try await woken(.plain, .sleep, refreshDelay: 5, seconds: 7) { tab, start, looks in
            let what = "\(looks.map { "\(Int($0.ms)) \($0.look)" })"
            let shown = try #require(looks.first { $0.look.shows }, "\(what)")
            #expect(shown.look.commits == 2, "the restored page was skipped: \(what)")
            #expect(looks.last?.look.commits == 3, "the refresh did not arrive: \(what)")
            #expect(shown.ms < 1000 * (Tab.longestUnshown + 1.5), "\(what)")
            #expect(looks.filter { $0.ms > shown.ms }.allSatisfy { $0.look.shows }, "\(what)")
            let places = try await places(tab, since: start)
            #expect(places.last?[1] == 6000)
        }
    }

    @Test func thePlaceIsKeptWithTheSessionOnlyForItsPage() throws {
        let space = Library.shared.spaces[0].id
        let tab = Tab(url: URL(string: "http://127.0.0.1:9/a")!, title: "A", spaceID: space)
        #expect(SessionState.TabState(tab).place == nil)
        tab.place = PagePlace(PageState(url: URL(string: "http://127.0.0.1:9/a")!, scroll: CGPoint(x: 0, y: 700)))
        let saved = SessionState.TabState(tab)
        #expect(saved.place?.y == 700)
        tab.place?.url = URL(string: "http://127.0.0.1:9/b")!
        #expect(SessionState.TabState(tab).place == nil)
        // A session from before has none.
        var older = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        older["place"] = nil
        #expect(try JSONDecoder().decode(SessionState.TabState.self, from: JSONSerialization.data(withJSONObject: older)).place == nil)
    }

    /// The full-size copies go with their tabs, and only the latest are kept.
    @Test func sharpCopiesArePrunedWithTheirTabs() throws {
        let bitmap = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
        let image = NSImage(cgImage: bitmap, size: NSSize(width: 8, height: 8))
        let page = URL(string: "http://127.0.0.1:9/")!
        let sharp = try #require(SnapshotStore.jpeg(bitmap, quality: 0.85, about: .init(url: page, dark: false, stamp: "one")))
        let id = UUID()
        defer { SnapshotStore.remove(id) }
        SnapshotStore.save(image, for: id, of: page, dark: false, stamp: "one", sharp: sharp)
        SnapshotStore.finishWriting()
        #expect(SnapshotStore.about(id)?.stamp == "one")
        #expect(SnapshotStore.sharp(id, stamp: "one") == sharp && SnapshotStore.sharp(id, stamp: "two") == nil)
        // A newer picture without one takes the old one's away.
        SnapshotStore.save(image, for: id, of: page, dark: false)
        SnapshotStore.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: SnapshotStore.sharpFile(id).path))
        SnapshotStore.save(image, for: id, of: page, dark: false, stamp: "one", sharp: sharp)
        SnapshotStore.remove(id)
        SnapshotStore.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: SnapshotStore.sharpFile(id).path))
    }

    @Test func onlyTheLatestSharpCopiesAreKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sharp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ids = (0..<5).map { _ in UUID() }
        for (age, id) in ids.enumerated() {
            let file = SnapshotStore.sharpFile(id, inFolder: folder)
            try Data([1]).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(-60 * age))], ofItemAtPath: file.path)
        }
        let plain = folder.appendingPathComponent(ids[4].uuidString + ".jpg")
        try Data([1]).write(to: plain)
        SnapshotStore.trimSharp(in: folder, to: 2)
        #expect(ids.map { FileManager.default.fileExists(atPath: SnapshotStore.sharpFile($0, inFolder: folder).path) } == [true, true, false, false, false])
        #expect(FileManager.default.fileExists(atPath: plain.path))
    }
}
