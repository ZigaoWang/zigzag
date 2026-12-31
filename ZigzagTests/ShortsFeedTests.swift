import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A short-video feed (YouTube Shorts): full-height clips in a scroll-snap list, the one in view playing. Leaving its
/// tab and coming back keeps you on the same clip, with the mini player off, floating or docked.
@MainActor
@Suite(.serialized)
struct ShortsFeedTests {
    /// How the feed is built.
    struct Feed {
        /// Each clip's video runs a few points above the window and below it, as Shorts' does.
        var overhangs = false
        /// A scroll that settles off the clip goes on to the next or previous one, as Shorts does.
        var stepsOnScroll = false
        /// Muted clips; unmuted ones have a sound track of silence.
        var muted = true
        /// How the feed snaps to a clip: "none" for a feed that moves itself.
        var snap = "y mandatory"
        /// The video's size and place in its clip, overriding `overhangs`.
        var video: String?

        static let shorts = Feed(overhangs: true, stepsOnScroll: true, muted: false)
        /// Keep just over half the clip in view even when the screen constrains the window.
        static let loose = Feed(overhangs: true, stepsOnScroll: true, muted: false, snap: "y proximity", video: "height: 90%; margin-top: -40vh;")
        /// Moved by its own script, with no snapping at all.
        static let scripted = Feed(overhangs: true, stepsOnScroll: true, muted: false, snap: "none")
    }

    /// Five canvas clips under a fixed header; whatever the page sees is logged with its viewport height.
    static func html(_ feed: Feed) -> String {
        let video = feed.video ?? (feed.overhangs ? "height: calc(100% + 40px); margin-top: -4px;" : "height: 94%;")
        return """
        <!doctype html><title>Shorts</title>
        <style>
        body { margin: 0; background: #000; }
        #head { position: fixed; top: 0; left: 0; right: 0; height: 56px; background: #222; z-index: 1; }
        #feed { position: fixed; top: \(feed.overhangs ? 0 : 56)px; left: 0; right: 0; bottom: 0; overflow-y: scroll; scroll-snap-type: \(feed.snap); }
        .item { height: 100%; scroll-snap-align: start; scroll-snap-stop: always; display: flex; align-items: \(feed.overhangs ? "flex-start" : "center"); justify-content: center; }
        video { \(video) aspect-ratio: 9 / 16; background: #111; object-fit: cover; }
        </style>
        <div id="head"></div><div id="feed"></div>
        <script>
        \(SilentSound.script)
        const feed = document.getElementById('feed');
        const log = window.feedLog = [];
        let active = -1;
        const note = (type, extra) => log.push({ type, h: innerHeight, top: Math.round(feed.scrollTop), active, ...extra });
        const videos = [];
        for (let i = 0; i < 5; i++) {
          const item = document.createElement('div'); item.className = 'item'; item.dataset.i = i;
          const c = document.createElement('canvas'); c.width = 90; c.height = 160;
          const g = c.getContext('2d');
          setInterval(() => { g.fillStyle = `hsl(${(i * 70 + performance.now() / 10) % 360},60%,50%)`; g.fillRect(0, 0, 90, 160); }, 33);
          const v = document.createElement('video'); v.muted = \(feed.muted); v.playsInline = true; v.loop = true;
          v.srcObject = \(feed.muted ? "c.captureStream(30)" : "voiced(c.captureStream(30))");
          v.addEventListener('pause', () => note('pause', { i }));
          v.addEventListener('play', () => note('play', { i }));
          // A click plays it from where it is, as pressing play does.
          v.addEventListener('click', () => { v.pause(); v.play().catch(() => {}); });
          item.appendChild(v); feed.appendChild(item); videos.push(v);
        }
        const shares = new Map();
        const observer = new IntersectionObserver((entries) => {
          for (const e of entries) shares.set(+e.target.dataset.i, e.intersectionRatio);
          let best = -1, share = 0;
          for (const [i, s] of shares) if (s > share) { best = i; share = s; }
          if (best >= 0 && share >= 0.6 && best !== active) {
            const from = active; active = best;
            note('active', { from });
            videos.forEach((v, i) => { if (i === best) v.play().catch(() => {}); else v.pause(); });
          }
        }, { root: feed, threshold: [0, 0.25, 0.5, 0.6, 0.75, 1] });
        document.querySelectorAll('.item').forEach((e) => observer.observe(e));
        let settled = 0, stepping = false, moved = 0;
        feed.addEventListener('scroll', () => {
          note('scroll');
          if (!\(feed.stepsOnScroll) || stepping) return;
          const h = feed.clientHeight, at = Math.round(feed.scrollTop / h);
          if (!moved && feed.scrollTop !== at * h) moved = feed.scrollTop > at * h ? 1 : -1;
          if (!moved && at !== Math.max(active, 0)) moved = at > active ? 1 : -1;
          clearTimeout(settled);
          settled = setTimeout(() => {
            if (!moved) return;
            const to = Math.max(0, Math.min(4, active + moved));
            moved = 0; stepping = true;
            note('step', { to });
            feed.scrollTo({ top: to * h, behavior: 'instant' });
            setTimeout(() => { stepping = false; }, 200);
          }, 120);
        }, { passive: true });
        addEventListener('scroll', () => note('window scroll'), { passive: true });
        addEventListener('resize', () => note('resize', { w: innerWidth }));
        document.addEventListener('visibilitychange', () => note('visibility', { state: document.visibilityState }));
        addEventListener('focus', () => note('focus'));
        addEventListener('blur', () => note('blur'));
        addEventListener('pageshow', () => note('pageshow'));
        addEventListener('pagehide', () => note('pagehide'));
        addEventListener('keydown', (e) => note('keydown', { key: e.key }), true);
        addEventListener('wheel', () => note('wheel'), { capture: true, passive: true });
        addEventListener('pointerdown', (e) => note('pointerdown', { x: Math.round(e.clientX), y: Math.round(e.clientY), on: e.target.tagName }), true);
        for (const action of ['nexttrack', 'previoustrack', 'play', 'pause', 'seekforward', 'seekbackward']) {
          try { navigator.mediaSession.setActionHandler(action, () => note('media ' + action)); } catch (e) {}
        }
        window.jump = (i) => { stepping = true; feed.scrollTop = feed.clientHeight * i; setTimeout(() => { stepping = false; }, 200); return true; };
        window.videoCenter = () => { const r = videos[active].getBoundingClientRect(); return [r.left + r.width / 2, Math.max(r.top, 0) + 120]; };
        </script>
        """
    }

    struct Entry: CustomStringConvertible {
        var type: String
        var height: Int
        var top: Int
        var active: Int
        var detail: String
        var description: String { "\(type) h=\(height) top=\(top) active=\(active)\(detail.isEmpty ? "" : " " + detail)" }
    }

    private func wait(_ what: String, seconds: Double = 4, until done: () async -> Bool) async throws {
        let start = Date()
        while !(await done()) {
            if Date().timeIntervalSince(start) > seconds { Issue.record("timed out: \(what)"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func log(_ webView: WKWebView) async -> [Entry] {
        let list = (try? await webView.callAsyncJavaScript("return window.feedLog || []", contentWorld: .page)) as? [[String: Any]] ?? []
        return list.map { item in
            let skip: Set<String> = ["type", "h", "top", "active"]
            let detail = item.filter { !skip.contains($0.key) }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
            return Entry(type: item["type"] as? String ?? "", height: (item["h"] as? NSNumber)?.intValue ?? 0,
                         top: (item["top"] as? NSNumber)?.intValue ?? 0, active: (item["active"] as? NSNumber)?.intValue ?? -1, detail: detail)
        }
    }

    private func active(_ webView: WKWebView) async -> Int {
        ((try? await webView.callAsyncJavaScript("return active", contentWorld: .page)) as? NSNumber)?.intValue ?? -2
    }

    /// A real press and release at a point in the page, in CSS pixels, given to the page as the window would.
    private func click(_ point: CGPoint, in webView: WKWebView) throws {
        let window = try #require(webView.window)
        let inView = webView.isFlipped ? point : CGPoint(x: point.x, y: webView.bounds.height - point.y)
        let location = webView.convert(inView, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
    }

    enum Player { case off, floating, docked, keptForSound }
    enum Away { case page, emptyTab }

    /// Goes to the fourth clip, leaves the tab for another the way a sidebar row's click does, waits, and comes back.
    /// `pressed`: the clip is played with a click first, so the mini player takes it by its own rule.
    private func roundTrip(_ player: Player, feed: Feed = Feed(), pressed: Bool = false, away: Away = .page) async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let follows = PictureInPicture.followsTabs
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PictureInPicture.followsTabs = follows
        }
        keys.forEach(defaults.removeObject)
        PictureInPicture.followsTabs = player == .floating || player == .docked
        MiniPlayer.docks = player == .docked
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        // Muted clips nobody pressed: any playing one follows you, as one you can hear would.
        if (player == .floating || player == .docked) && !pressed { setenv("ZIGZAG_MINI_ANY", "1", 1) }
        defer { unsetenv("ZIGZAG_MINI_ANY") }

        let html = Self.html(feed)
        let server = try LocalPageServer { _, path in .html(path.hasPrefix("/other") ? "<!doctype html><title>Other</title><p>Another page</p>" : html) }
        let address = try await server.start()
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        controller.window?.orderBack(nil)
        defer {
            controller.window?.close()
            manager.invalidate()
            server.stop()
        }
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        tab.load(address.appendingPathComponent("shorts"))
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        let webView = try #require(tab.webView)
        try await wait("the first clip plays") { await active(webView) == 0 }
        _ = try await webView.callAsyncJavaScript("return jump(3)", contentWorld: .page)
        try await wait("the fourth clip plays") { await active(webView) == 3 }
        try await Task.sleep(for: .milliseconds(600))
        if pressed {
            let center = try #require(try await webView.callAsyncJavaScript("return videoCenter()", contentWorld: .page) as? [Double])
            try click(CGPoint(x: center[0], y: center[1]), in: webView)
            try await wait("the clip counts as one you started") {
                PageVideos.shared.followed(in: webView, leavingPage: false)?.video.isStartedByUser == true
            }
        }
        let before = await log(webView).count
        let first = await log(webView).last
        let height = first?.height ?? 0, top = first?.top ?? -1

        let other = away == .emptyTab ? manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: false)
            : manager.newTab(url: address.appendingPathComponent("other"), spaceID: space, select: false)
        if player == .keptForSound { tab.debugShowSound(playing: true, muted: false) }
        manager.select(other)
        if player == .floating || player == .docked {
            try await wait("the mini player takes the clip") { controller.miniPlayer.holds(tab) }
            #expect(controller.miniPlayer.isDocked == (player == .docked))
        }
        try await Task.sleep(for: .milliseconds(1500))
        let activeAway = await active(webView)
        manager.select(tab)
        try await Task.sleep(for: .milliseconds(1500))
        let round = Array(await log(webView).dropFirst(before))

        #expect(activeAway == 3, "\(player): \(round)")
        #expect(await active(webView) == 3, "\(player): \(round)")
        #expect(!round.contains { $0.type == "active" || $0.type == "step" }, "\(player): \(round)")
        // Its viewport never changes size and its feed never scrolls, so it never snaps to another clip.
        #expect(round.allSatisfy { $0.height == height && $0.top == top && $0.type != "resize" && $0.type != "scroll" }, "\(player): \(round)")
        #expect(!round.contains { $0.type.hasPrefix("media ") || $0.type == "keydown" || $0.type == "wheel" }, "\(player): \(round)")
        // A clip you can hear makes the test host the Mac's Now Playing app while it plays.
        _ = try? await webView.callAsyncJavaScript("document.querySelectorAll('video').forEach((v) => v.pause()); return true", contentWorld: .page)
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipWithTheMiniPlayerOff() async throws { try await roundTrip(.off) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipWhenItsPageStaysForItsSound() async throws { try await roundTrip(.keptForSound) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipInTheFloatingMiniPlayer() async throws { try await roundTrip(.floating) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipInTheDockedMiniPlayer() async throws { try await roundTrip(.docked) }

    /// The local page has its development tools in the bar above it; an empty tab has no bar.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipBackFromAnEmptyTab() async throws { try await roundTrip(.off, away: .emptyTab) }

    /// Shorts' own shape: each clip's video past the window's edges, and a scroll that settles moves to the next clip.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPressedClipStaysPutInTheFloatingMiniPlayer() async throws { try await roundTrip(.floating, feed: .shorts, pressed: true) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPressedClipStaysPutInTheDockedMiniPlayer() async throws { try await roundTrip(.docked, feed: .shorts, pressed: true) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aLooselySnappingFeedStaysPutInTheFloatingMiniPlayer() async throws { try await roundTrip(.floating, feed: .loose, pressed: true) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aLooselySnappingFeedStaysPutInTheDockedMiniPlayer() async throws { try await roundTrip(.docked, feed: .loose, pressed: true) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aFeedThatMovesItselfStaysPutInTheFloatingMiniPlayer() async throws { try await roundTrip(.floating, feed: .scripted, pressed: true) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aFeedThatMovesItselfStaysPutInTheDockedMiniPlayer() async throws { try await roundTrip(.docked, feed: .scripted, pressed: true) }

    /// A watch page scrolled on to the comments: the mini player scrolls its video into view to show it whole, and
    /// coming back scrolls the page back to where you were.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aWatchPageScrolledPastItsVideoIsScrolledBack() async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let follows = PictureInPicture.followsTabs
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PictureInPicture.followsTabs = follows
        }
        keys.forEach(defaults.removeObject)
        PictureInPicture.followsTabs = true
        MiniPlayer.docks = false
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let html = """
        <!doctype html><title>Watch</title><body style="margin:0">
        <video id="v" playsinline style="display:block;width:640px;height:360px;margin:20px"></video>
        <div style="height:3000px">Comments</div>
        <script>
        const c = document.createElement('canvas'); c.width = 160; c.height = 90; const g = c.getContext('2d');
        setInterval(() => { g.fillStyle = `hsl(${performance.now() / 10 % 360},60%,50%)`; g.fillRect(0, 0, 160, 90); }, 33);
        \(SilentSound.script)
        const v = document.getElementById('v'); v.srcObject = voiced(c.captureStream(30));
        v.addEventListener('click', () => { v.pause(); v.play().catch(() => {}); });
        </script></body>
        """
        let server = try LocalPageServer { _, _ in .html(html) }
        let address = try await server.start()
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        controller.window?.orderBack(nil)
        defer {
            controller.window?.close()
            manager.invalidate()
            server.stop()
        }
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        tab.load(address.appendingPathComponent("watch"))
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        let webView = try #require(tab.webView)
        try click(CGPoint(x: 340, y: 200), in: webView)
        try await wait("the video counts as one you started") {
            PageVideos.shared.followed(in: webView, leavingPage: false)?.video.isStartedByUser == true
        }
        // Scrolled on so a third of it is above the window: still mostly in view, so it follows you.
        func scrollY() async -> Double { ((try? await webView.callAsyncJavaScript("return scrollY", contentWorld: .page)) as? NSNumber)?.doubleValue ?? -1 }
        _ = try await webView.callAsyncJavaScript("scrollTo(0, 140); return true", contentWorld: .page)
        try await wait("the page reports its scroll") { PageVideos.shared.followed(in: webView, leavingPage: false)?.video.rect.minY ?? 0 < 0 }
        let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: false)
        manager.select(other)
        try await wait("the mini player takes the video") { controller.miniPlayer.holds(tab) }
        try await wait("its video is scrolled into view") { await scrollY() < 140 }
        manager.select(tab)
        try await wait("the page is scrolled back") { await scrollY() == 140 }
        _ = try? await webView.callAsyncJavaScript("document.querySelectorAll('video').forEach((v) => v.pause()); return true", contentWorld: .page)
    }
}
