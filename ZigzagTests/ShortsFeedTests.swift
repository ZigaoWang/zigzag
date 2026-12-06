import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A short-video feed (YouTube Shorts): full-height clips in a scroll-snap list, the one in view playing. Leaving its
/// tab and coming back keeps you on the same clip, with the mini player off, floating or docked.
@MainActor
@Suite(.serialized)
struct ShortsFeedTests {
    /// Five muted canvas clips under a fixed header; whatever the page sees is logged with its viewport height.
    static let html = """
    <!doctype html><title>Shorts</title>
    <style>
    body { margin: 0; background: #000; }
    #head { position: fixed; top: 0; left: 0; right: 0; height: 56px; background: #222; }
    #feed { position: fixed; top: 56px; left: 0; right: 0; bottom: 0; overflow-y: scroll; scroll-snap-type: y mandatory; }
    .item { height: 100%; scroll-snap-align: start; scroll-snap-stop: always; display: flex; align-items: center; justify-content: center; }
    video { height: 94%; aspect-ratio: 9 / 16; background: #111; object-fit: cover; }
    </style>
    <div id="head"></div><div id="feed"></div>
    <script>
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
      const v = document.createElement('video'); v.muted = true; v.playsInline = true; v.loop = true;
      v.srcObject = c.captureStream(30);
      v.addEventListener('pause', () => note('pause', { i }));
      v.addEventListener('play', () => note('play', { i }));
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
    feed.addEventListener('scroll', () => note('scroll'), { passive: true });
    addEventListener('scroll', () => note('window scroll'), { passive: true });
    addEventListener('resize', () => note('resize', { w: innerWidth }));
    document.addEventListener('visibilitychange', () => note('visibility', { state: document.visibilityState }));
    addEventListener('focus', () => note('focus'));
    addEventListener('blur', () => note('blur'));
    addEventListener('pageshow', () => note('pageshow'));
    addEventListener('pagehide', () => note('pagehide'));
    addEventListener('keydown', (e) => note('keydown', { key: e.key }), true);
    addEventListener('wheel', () => note('wheel'), { capture: true, passive: true });
    for (const action of ['nexttrack', 'previoustrack', 'play', 'pause', 'seekforward', 'seekbackward']) {
      try { navigator.mediaSession.setActionHandler(action, () => note('media ' + action)); } catch (e) {}
    }
    window.jump = (i) => { feed.scrollTop = feed.clientHeight * i; return true; };
    </script>
    """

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

    enum Player { case off, floating, docked, keptForSound }

    /// Goes to the fourth clip, leaves the tab for another the way a sidebar row's click does, waits, and comes back.
    private func roundTrip(_ player: Player) async throws {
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
        // The clips are muted: any playing one follows you, as one you can hear would.
        if player == .floating || player == .docked { setenv("ZIGZAG_MINI_ANY", "1", 1) }
        defer { unsetenv("ZIGZAG_MINI_ANY") }

        let html = Self.html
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
        controller.miniPlayer.debugSidebarCovered = false
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        tab.load(address.appendingPathComponent("shorts"))
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        let webView = try #require(tab.webView)
        try await wait("the first clip plays") { await active(webView) == 0 }
        _ = try await webView.callAsyncJavaScript("return jump(3)", contentWorld: .page)
        try await wait("the fourth clip plays") { await active(webView) == 3 }
        try await Task.sleep(for: .milliseconds(600))
        let before = await log(webView).count
        let height = await log(webView).last?.height ?? 0

        let other = manager.newTab(url: address.appendingPathComponent("other"), spaceID: space, select: false)
        if player == .keptForSound { tab.debugShowSound(playing: true, muted: false) }
        manager.select(other)
        if player == .floating || player == .docked {
            try await wait("the mini player takes the clip") { controller.miniPlayer.holds(tab) }
            #expect(controller.miniPlayer.isDocked == (player == .docked))
        }
        try await Task.sleep(for: .milliseconds(1500))
        let away = await log(webView)
        let activeAway = await active(webView)
        manager.select(tab)
        try await Task.sleep(for: .milliseconds(1500))
        let all = await log(webView)

        let leaving = away.dropFirst(before), round = Array(all.dropFirst(before))
        #expect(activeAway == 3, "\(player): \(Array(leaving))")
        #expect(await active(webView) == 3, "\(player): \(round)")
        #expect(!round.contains { $0.type == "active" }, "\(player): \(round)")
        // Its viewport never changes size, so the feed never snaps again.
        #expect(round.allSatisfy { $0.height == height && $0.type != "resize" }, "\(player): \(round)")
        #expect(!round.contains { $0.type.hasPrefix("media ") || $0.type == "keydown" || $0.type == "wheel" }, "\(player): \(round)")
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipWithTheMiniPlayerOff() async throws { try await roundTrip(.off) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipWhenItsPageStaysForItsSound() async throws { try await roundTrip(.keptForSound) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipInTheFloatingMiniPlayer() async throws { try await roundTrip(.floating) }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSameClipInTheDockedMiniPlayer() async throws { try await roundTrip(.docked) }
}
