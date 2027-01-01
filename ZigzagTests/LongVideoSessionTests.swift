import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A local video for WebKit hosts without canvas support and tests that need a finite duration.
enum TestMovie {
    /// Thirty seconds of one color, with a sound track of silence.
    private static let shortClip = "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IAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAnIGBf//btxF6b3m2Ui3lizYINkj7u94MjY0IC0gY29yZSAxNjUgcjMyMjIgYjM1NjA1YSAtIEguMjY0L01QRUctNCBBVkMgY29kZWMgLSBDb3B5bGVmdCAyMDAzLTIwMjUgLSBodHRwOi8vd3d3LnZpZGVvbGFuLm9yZy94MjY0Lmh0bWwgLSBvcHRpb25zOiBjYWJhYz0wIHJlZj0xNiBkZWJsb2NrPTE6MDowIGFuYWx5c2U9MHgxOjB4MTMxIG1lPXVtaCBzdWJtZT0xMCBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1peGVkX3JlZj0xIG1lX3JhbmdlPTI0IGNocm9tYV9tZT0xIHRyZWxsaXM9MiA4eDhkY3Q9MCBjcW09MCBkZWFkem9uZT0yMSwxMSBmYXN0X3Bza2lwPTEgY2hyb21hX3FwX29mZnNldD0tMiB0aHJlYWRzPTIgbG9va2FoZWFkX3RocmVhZHM9MSBzbGljZWRfdGhyZWFkcz0wIG5yPTAgZGVjaW1hdGU9MSBpbnRlcmxhY2VkPTAgYmx1cmF5X2NvbXBhdD0wIGNvbnN0cmFpbmVkX2ludHJhPTAgYmZyYW1lcz0wIHdlaWdodHA9MCBrZXlpbnQ9MjUwIGtleWludF9taW49MSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTYwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAADNliIIC/iMUAAWE44AAnDRwABKHk5OTk5OTk666666666666666666666666666666668AAAAAHQZocBfwUwAAAAAdBmioBfwUwAAAAB0GaOwF/BTAAAAAHQZpJAF/BTAAAAAdBmllAX8FMAAAAB0GaaYBfwUwAAAAHQZp5wF/BTAAAAAdBmoiAF/BTAAAAB0GamJAX8FMAAAAHQZqooBfwUwAAAAdBmriwF/BTAAAAB0GayMAX8FMAAAAHQZrY0BfwUwAAAAdBmujgF/BTAAAAB0Ga+PAX8FMAAAAHQZsAC/gpgAAAAAdBmxAL+CmAAAAAB0GbIAv4KYAAAAAHQZswC/gpgAEYIAcAAAAHQZtAC/gpgAEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0GbUAv4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0GbYAv4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAAdBm3AL+CmAARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcAAAAHQZuAC/gpgAEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0GbkAv4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAAdBm6AL+CmAARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAAdBm7AL+CmAARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcAAAAHQZvAC3gpgAEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0Gb0Ar4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBw=="
    /// Assign a fresh URL to the page’s video element on each call.
    static let source = """
    const bytes = Uint8Array.from(atob('\(shortClip)'), ch => ch.charCodeAt(0));
    const changeVideo = () => {
      if (v.src) URL.revokeObjectURL(v.src);
      v.src = URL.createObjectURL(new Blob([bytes], { type: 'video/mp4' }));
    };
    """
}

/// A long session on a video site that changes pages without loading them (YouTube): a muted video plays while the
/// page goes to 200 videos in turn, each with its own address, title and new video, all in one document. What Zigzag
/// sets up for the page stays the same however long it runs, and the main thread stays quick (#687).
@MainActor
@Suite(.serialized)
struct LongVideoSessionTests {
    static let videos = 200
    static let batch = 50

    /// What each of Zigzag's script worlds has running in the page, counted by a script that runs first in it.
    static let counter = """
    (() => {
      if (window.__zzCount) return;
      const keyed = new WeakMap();
      let listeners = 0;
      const key = (type, options) => type + ':' + !!(typeof options === 'object' ? options && options.capture : options);
      const add = EventTarget.prototype.addEventListener, remove = EventTarget.prototype.removeEventListener;
      EventTarget.prototype.addEventListener = function (type, fn, options) {
        if (fn && (this === window || this === document) && !(typeof options === 'object' && options && options.once)) {
          let m = keyed.get(this); if (!m) keyed.set(this, m = new Map());
          let s = m.get(fn); if (!s) m.set(fn, s = new Set());
          const k = key(type, options); if (!s.has(k)) { s.add(k); listeners++; }
        }
        return add.call(this, type, fn, options);
      };
      EventTarget.prototype.removeEventListener = function (type, fn, options) {
        const s = fn && keyed.get(this) && keyed.get(this).get(fn), k = key(type, options);
        if (s && s.has(k)) { s.delete(k); listeners--; }
        return remove.call(this, type, fn, options);
      };
      const live = new Set();
      for (const name of ['MutationObserver', 'ResizeObserver', 'IntersectionObserver']) {
        const C = window[name]; if (!C) continue;
        const observe = C.prototype.observe, disconnect = C.prototype.disconnect;
        C.prototype.observe = function (...a) { live.add(this); return observe.apply(this, a); };
        C.prototype.disconnect = function (...a) { live.delete(this); return disconnect.apply(this, a); };
      }
      const intervals = new Set();
      const si = window.setInterval, ci = window.clearInterval;
      window.setInterval = function (...a) { const id = si.apply(this, a); intervals.add(id); return id; };
      window.clearInterval = function (id) { intervals.delete(id); return ci.call(this, id); };
      window.__zzCount = () => [listeners, live.size, intervals.size];
    })();
    """

    static let worlds: [(String, WKContentWorld)] = [
        ("page", .page), ("zigzag", .defaultClient), ("ad filters", PageFilters.world), ("dark", DarkPages.world),
        ("boosts", PageBoosts.world), ("consent", WKContentWorld.world(name: "zigzag-consent")),
        ("frames", WKContentWorld.world(name: "PageGuardFrames")), ("notifications", WebNotifications.world),
        ("ai apps", WKContentWorld.world(name: "app.zigzag.mcp")),
    ]

    private static let canvasSource = """
    const c = document.createElement('canvas'); c.width = 320; c.height = 180;
    const g = c.getContext('2d'); let f = 0;
    setInterval(() => { g.fillStyle = `hsl(${f++ % 360},60%,50%)`; g.fillRect(0, 0, 320, 180); }, 33);
    const changeVideo = () => { v.srcObject = c.captureStream(30); };
    """

    private static func html(source: String) -> String {
        """
        <!doctype html><title>Video 0 - Tube</title>
        <div id="app"><video id="v" muted playsinline style="width:640px;height:360px"></video><div id="list"></div></div>
        <script>
        const v = document.getElementById('v');
        v.muted = true; v.loop = true;
        \(source)
        changeVideo();
        v.play().catch(error => { window.playError = error.name; });
        window.go = async (n) => {
          history.pushState({ n }, '', '/watch?v=' + n);
          document.title = 'Video ' + n + ' - Tube';
          v.pause(); changeVideo();
          await v.play();
          const list = document.getElementById('list'); list.textContent = '';
          for (let i = 0; i < 40; i++) { const d = document.createElement('div'); d.textContent = 'Comment ' + n + '.' + i; list.appendChild(d); }
          return location.pathname + location.search;
        };
        </script>
        """
    }

    struct Counts: Equatable, CustomStringConvertible {
        var scripts = 0
        var tabObservers = 0
        var videoObservers = 0
        var frames = 0
        /// Each world's listeners on the window and document, live observers and intervals.
        var page: [String: [Int]] = [:]
        /// The page's style elements, and elements the mini player marked.
        var styles = 0
        var marked = 0
        var description: String { "scripts \(scripts) tab \(tabObservers) videos \(videoObservers) frames \(frames) styles \(styles) marked \(marked) page \(page.sorted { $0.key < $1.key })" }

        /// Nothing here is more than in `first`.
        func noMore(than first: Counts) -> Bool {
            scripts <= first.scripts && tabObservers <= first.tabObservers && videoObservers <= first.videoObservers
                && frames <= first.frames && styles <= first.styles && marked <= first.marked
                && page.allSatisfy { name, list in
                    let before = first.page[name] ?? []
                    return list.count == before.count && zip(list, before).allSatisfy { $0 <= $1 }
                }
        }
    }

    /// A window with the video page in a tab, Zigzag's scripts running after the counters.
    final class Session {
        let server: LocalPageServer
        let manager: TabManager
        let controller: BrowserWindowController
        let tab: Tab
        let webView: WKWebView
        let main = pthread_mach_thread_np(pthread_self())

        init() async throws {
            let source = await MiniPlayerPageTests.canvasDraws() ? canvasSource : TestMovie.source
            let html = LongVideoSessionTests.html(source: source)
            server = try LocalPageServer { _, _ in .html(html) }
            let address = try await server.start()
            let space = Library.shared.spaces[0].id
            manager = TabManager(spaceID: space)
            tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
            controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
            controller.window?.orderBack(nil)
            try await Self.waitUntilLoaded(tab)
            webView = try #require(tab.webView)
            // The counter goes first in each world, before Zigzag's own scripts.
            let content = webView.configuration.userContentController
            let before = content.userScripts.map { $0 }
            content.removeAllUserScripts()
            for (_, world) in LongVideoSessionTests.worlds {
                content.addUserScript(WKUserScript(source: LongVideoSessionTests.counter, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
            }
            before.forEach(content.addUserScript)
            do {
                tab.load(address.appendingPathComponent("watch"))
                try await Self.waitUntilLoaded(tab)
                try await Task.sleep(for: .milliseconds(500))
                if let error = try await webView.callAsyncJavaScript("return window.playError", contentWorld: .page) as? String {
                    throw NSError(domain: "VideoPlayback", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
                }
            } catch {
                close()
                throw error
            }
        }

        func close() {
            controller.window?.close()
            manager.invalidate()
            server.stop()
        }

        /// The main thread's CPU time: an idle main thread waits too, so blocked time isn't counted.
        var cpu: Double { MainThreadWatch.sample(main).cpu }

        func counts() async -> Counts {
            var counts = Counts(scripts: webView.configuration.userContentController.userScripts.count, tabObservers: tab.changed.observerCount,
                                videoObservers: PageVideos.shared.reported.observerCount,
                                frames: PageVideos.shared.frames(in: webView).count)
            for (name, world) in LongVideoSessionTests.worlds {
                let list = try? await webView.callAsyncJavaScript("return window.__zzCount ? window.__zzCount() : null;", contentWorld: world) as? [Int]
                counts.page[name] = list ?? []
            }
            let dom = try? await webView.callAsyncJavaScript(
                "return [document.querySelectorAll('style').length, document.querySelectorAll('[data-zigzag-mini]').length];",
                contentWorld: .page) as? [Int]
            counts.styles = dom?.first ?? -1
            counts.marked = dom?.last ?? -1
            return counts
        }

        func roundTrip() async -> Double {
            let start = Date()
            for _ in 0..<5 { _ = try? await webView.evaluateJavaScript("1") }
            return Date().timeIntervalSince(start) / 5
        }

        static func waitUntilLoaded(_ tab: Tab, seconds: Double = 15) async throws {
            let start = Date()
            try await Task.sleep(for: .milliseconds(50))
            while tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
                if Date().timeIntervalSince(start) > seconds { Issue.record("page didn't load"); return }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    @Test func longSamePageSessionStaysFlatAndQuick() async throws {
        let session = try await Session()
        defer { session.close() }
        let webView = session.webView
        let watch = MainThreadWatch()
        var first: Counts?
        var firstTime = 0.0, lastTime = 0.0, firstTrip = 0.0, lastTrip = 0.0
        var longest = 0.0
        for start in stride(from: 1, through: Self.videos, by: Self.batch) {
            let trip = await session.roundTrip()
            let began = session.cpu
            watch.start()
            do {
                for n in start..<(start + Self.batch) {
                    let path = try await webView.callAsyncJavaScript("return await go(n);", arguments: ["n": n], contentWorld: .page) as? String
                    #expect(path == "/watch?v=\(n)")
                    // WebKit takes at most 100 address changes in 10 seconds.
                    try await Task.sleep(for: .milliseconds(110))
                }
                try await Task.sleep(for: .milliseconds(400))
            } catch {
                _ = await watch.stop()
                throw error
            }
            longest = max(longest, await watch.stop())
            let spent = session.cpu - began
            let now = await session.counts()
            print("long video session: after \(start + Self.batch - 1): main \(Int(spent * 1000)) ms, trip \(Int(trip * 1000)) ms, \(now)")
            if let first {
                lastTime = spent
                lastTrip = trip
                #expect(now.noMore(than: first), "grew from \(first) to \(now)")
            } else {
                first = now
                firstTime = spent
                firstTrip = trip
            }
        }
        #expect(session.tab.title == "Video \(Self.videos) - Tube")
        #expect(session.tab.url?.query == "v=\(Self.videos)")
        #expect(longest < 0.25, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(lastTime < firstTime * 2 + 0.2, "main thread CPU time per \(Self.batch) videos grew from \(Int(firstTime * 1000)) to \(Int(lastTime * 1000)) ms")
        #expect(lastTrip < firstTrip * 3 + 0.02, "a script round trip grew from \(Int(firstTrip * 1000)) to \(Int(lastTrip * 1000)) ms")
    }

    /// Going to another tab and back, over and over, while the video plays: the mini player takes it and gives it
    /// back each time, and leaves nothing running or marked in the page.
    @Test func miniPlayerComingAndGoingLeavesNothingBehind() async throws {
        setenv("ZIGZAG_MINI_ANY", "1", 1)
        defer { unsetenv("ZIGZAG_MINI_ANY") }
        let session = try await Session()
        defer { session.close() }
        let other = session.manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
        session.manager.select(session.tab)
        try await Task.sleep(for: .milliseconds(500))
        var first: Counts?
        var firstTime = 0.0, lastTime = 0.0
        var taken = 0
        for round in 0..<4 {
            let began = session.cpu
            for _ in 0..<8 {
                session.manager.select(other)
                try await Task.sleep(for: .milliseconds(700))
                if session.controller.miniPlayer.holds(session.tab) { taken += 1 }
                session.manager.select(session.tab)
                try await Task.sleep(for: .milliseconds(700))
            }
            let spent = session.cpu - began
            let now = await session.counts()
            print("long video session: mini player round \(round): main \(Int(spent * 1000)) ms, \(now)")
            if let first {
                lastTime = spent
                #expect(now.noMore(than: first), "grew from \(first) to \(now)")
            } else {
                first = now
                firstTime = spent
            }
        }
        #expect(taken == 32, "the mini player took the video \(taken) of 32 times")
        #expect(first?.marked == 0)
        #expect(lastTime < firstTime * 2 + 0.2, "main thread CPU time per round grew from \(Int(firstTime * 1000)) to \(Int(lastTime * 1000)) ms")
    }
}
