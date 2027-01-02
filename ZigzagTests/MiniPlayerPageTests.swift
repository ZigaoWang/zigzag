import AppKit
import Foundation
import JavaScriptCore
import Testing
import WebKit
@testable import Zigzag

/// The mini player's page script on a real page: only the video shows while it's in the card (a site's own player
/// controls and overlays, and the page around it, made invisible), and the page is given back exactly as it was.
@MainActor
@Suite(.serialized)
struct MiniPlayerPageTests {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// Whether a page's 2D canvas can be drawn and read back here. On the CI runner (macOS 27.0 in a VM) every canvas
    /// context throws InvalidStateError, so nothing drawn on one, or streamed from one, ever shows.
    static func canvasDraws() async -> Bool {
        if let known = canvasChecked { return known }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<html><body></body></html>", baseURL: nil)
        }
        let result = try? await webView.callAsyncJavaScript("""
            const g = document.createElement('canvas').getContext('2d');
            g.fillRect(0, 0, 4, 4);
            return g.getImageData(0, 0, 1, 1).data[3] === 255;
            """, arguments: [:], in: nil, contentWorld: .page) as? Bool
        canvasChecked = result == true
        return result == true
    }
    private static var canvasChecked: Bool?

    /// A page laid out as YouTube's watch page is: the video in a player with its own control bar, title and end card
    /// over it, an article beside it.
    private static let page = """
    <html><head><style>body{margin:0;background:#fff} #movie_player{position:relative;width:640px;height:360px;background:#000}
    video{width:640px;height:360px} .ytp-chrome-bottom,.ytp-chrome-top{position:absolute;left:0;right:0;height:40px}
    .ytp-chrome-bottom{bottom:0} .ytp-chrome-top{top:0} .ytp-gradient-bottom{position:absolute;inset:0}
    #movie_player::after{content:'';position:absolute;inset:0}</style></head>
    <body><div id="page"><div id="movie_player"><div class="html5-video-container"><video controls="controls" style="left:0"></video></div>
    <div class="ytp-gradient-bottom"></div><div class="ytp-chrome-top">Title</div><div class="ytp-chrome-bottom"><button>CC</button></div>
    <div class="ytp-ce-element">Next</div></div><article><p>Article text beside the video</p></article></div>
    </body></html>
    """

    private func load(_ html: String) async -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(PageVideos.script)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://videos.test/"))
        }
        return webView
    }

    @discardableResult
    private func script(_ source: String, in webView: WKWebView) async throws -> Any? {
        try await webView.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .defaultClient)
    }

    private func visibility(_ selector: String, in webView: WKWebView, pseudo: String = "") async throws -> String {
        try await script("return getComputedStyle(document.querySelector('\(selector)'), '\(pseudo)' || null).visibility", in: webView) as? String ?? ""
    }

    @Test func reattachingAPlayerReportsEachSeekOnce() async throws {
        let page = await load("<div id='player'></div>")
        let seeks = try await script("""
        const player = document.getElementById('player');
        const video = document.createElement('video');
        player.attachShadow({ mode: 'open' }).append(video);
        let seeks = 0;
        window.__zigzagSteps = { step: { sought: e => { if (e.target === video) seeks++; } } };
        for (let i = 0; i < 3; i++) {
          window.__zigzagVideos.look();
          video.dispatchEvent(new Event('seeking'));
          player.remove();
          window.__zigzagVideos.report();
          document.body.append(player);
        }
        return seeks;
        """, in: page) as? Int
        #expect(seeks == 3)
    }

    @Test func forgettingOnePageLeavesOtherVideoReportsAlone() async throws {
        let receiver = PageVideos()
        let first = await load("<video></video>")
        let second = await load("<video></video><video></video>")
        for page in [first, second] {
            page.configuration.userContentController.add(receiver, contentWorld: .defaultClient, name: PageVideos.messageName)
            try await script("window.__zigzagVideos.report()", in: page)
            for _ in 0..<100 where receiver.reportedAt(in: page) == nil { try await Task.sleep(for: .milliseconds(10)) }
        }
        try #require(receiver.frames(in: first).first?.videos.count == 1)
        let other = try #require(receiver.reportedAt(in: second))
        receiver.forget(first)
        #expect(receiver.frames(in: first).isEmpty)
        #expect(receiver.reportedAt(in: first) == nil)
        #expect(receiver.frames(in: second).first?.videos.count == 2)
        #expect(receiver.reportedAt(in: second) == other)
    }

    @Test func onlyTheVideoShowsAndThePageComesBackExactly() async throws {
        let webView = await load(Self.page)
        let before = try await script("return document.documentElement.outerHTML", in: webView) as? String
        try await script("window.__zigzagVideos.report(); return window.__zigzagVideos.isolate(0)", in: webView)
        #expect(try await visibility("video", in: webView) == "visible")
        for overlay in [".ytp-chrome-bottom", ".ytp-chrome-bottom button", ".ytp-chrome-top", ".ytp-gradient-bottom", ".ytp-ce-element", "article p"] {
            #expect(try await visibility(overlay, in: webView) == "hidden", "\(overlay)")
        }
        #expect(try await visibility("#movie_player", in: webView, pseudo: "::after") == "hidden")
        // The player it sits in stays, on black.
        #expect(try await script("return getComputedStyle(document.body).backgroundColor", in: webView) as? String == "rgb(0, 0, 0)")
        // Native controls are off in the card so they don't overlap its own (#230).
        #expect(try await script("return document.querySelector('video').controls", in: webView) as? Bool == false)
        // Nothing moved: the video is where it was.
        #expect(try await script("return document.querySelector('video').getBoundingClientRect().width", in: webView) as? Double == 640)

        // Again for the same video: nothing changes.
        #expect(try await script("return window.__zigzagVideos.isolate(0)", in: webView) as? Bool == true)
        #expect(try await script("return document.querySelectorAll('[data-zigzag-mini=\"style\"]').length", in: webView) as? Int == 1)

        #expect(try await script("return window.__zigzagVideos.unisolate()", in: webView) as? Bool == true)
        #expect(try await script("return document.documentElement.outerHTML", in: webView) as? String == before)
        #expect(try await visibility(".ytp-chrome-bottom", in: webView) == "visible")
        #expect(try await script("return document.querySelector('video').controls", in: webView) as? Bool == true)
        #expect(try await script("return window.__zigzagVideos.unisolate()", in: webView) as? Bool == false)
    }

    /// A homepage's video card plays its preview inside the link to the video's page; a video the page plays by
    /// itself, with no press or key from you, isn't one you started (#156).
    @Test func aLinksPreviewAndAVideoNoOneStartedAreToldApart() async throws {
        let html = """
        <html><body><a href="/video/1"><video id="preview" muted style="width:290px;height:163px"></video></a>
        <video id="main" style="width:640px;height:360px"></video></body></html>
        """
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(PageVideos.script)
        configuration.userContentController.add(PageVideos.shared, contentWorld: .defaultClient, name: PageVideos.messageName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://videos.test/"))
        }
        // The page plays and turns up its own videos: no one pressed anything.
        _ = try await webView.callAsyncJavaScript("document.querySelectorAll('video').forEach((v) => { v.volume = 0.5; v.dispatchEvent(new Event('play')); }); return true",
                                              arguments: [:], in: nil, contentWorld: .page)
        try await script("return window.__zigzagVideos.report()", in: webView)
        var videos: [PageVideo] = []
        for _ in 0..<40 where videos.count < 2 {
            try await Task.sleep(for: .milliseconds(50))
            videos = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos ?? []
        }
        #expect(videos.count == 2)
        #expect(videos.first?.isInLink == true)
        #expect(videos.last?.isInLink == false)
        #expect(videos.allSatisfy { !$0.isStartedByUser })
        configuration.userContentController.removeScriptMessageHandler(forName: PageVideos.messageName, contentWorld: .defaultClient)
    }

    /// The mini player's watch on a page whose video is paused: one report as it starts, then nothing until something changes.
    @Test func aPausedVideoIsNotPolled() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(PageVideos.script)
        configuration.userContentController.add(PageVideos.shared, contentWorld: .defaultClient, name: PageVideos.messageName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(Self.page, baseURL: URL(string: "https://videos.test/"))
        }
        try await script("return window.__zigzagVideos.watch(true)", in: webView)
        var first: Date?
        for _ in 0..<40 where first == nil {
            try await Task.sleep(for: .milliseconds(50))
            first = PageVideos.shared.reportedAt(in: webView)
        }
        #expect(first != nil)
        // Long enough for a timer WebKit slows to once a second, in a page out of sight, to fire.
        try await Task.sleep(for: .milliseconds(1500))
        #expect(PageVideos.shared.reportedAt(in: webView) == first)
        // A seek while paused still reaches the card, for its time.
        try await script("document.querySelector('video').dispatchEvent(new Event('seeked')); return true", in: webView)
        var seeked = false
        for _ in 0..<40 where !seeked {
            try await Task.sleep(for: .milliseconds(50))
            seeked = PageVideos.shared.reportedAt(in: webView) != first
        }
        #expect(seeked)
        try await script("return window.__zigzagVideos.watch(false)", in: webView)
        configuration.userContentController.removeScriptMessageHandler(forName: PageVideos.messageName, contentWorld: .defaultClient)
    }

    @Test func aVideoThePageMovesIsShownAloneWhereItWent() async throws {
        let webView = await load(Self.page)
        try await script("window.__zigzagVideos.report(); return window.__zigzagVideos.isolate(0)", in: webView)
        // The site lays its player out again somewhere else (theater mode, a new layout).
        try await script("document.querySelector('article').appendChild(document.querySelector('video')); return true", in: webView)
        #expect(try await visibility("video", in: webView) == "hidden")
        try await script("return window.__zigzagVideos.isolate(0)", in: webView)
        #expect(try await visibility("video", in: webView) == "visible")
        #expect(try await visibility("article p", in: webView) == "hidden")
        try await script("return window.__zigzagVideos.unisolate()", in: webView)
        #expect(try await script("return document.querySelectorAll('[data-zigzag-mini]').length", in: webView) as? Int == 0)
    }

    /// A player that's a web component, put into another's slot: its video is in a tree of its own, with its bar over
    /// it, and the outer one lays a title and a shade around the slot (#1057).
    @Test func aVideoInAWebComponentIsShownAloneAndGivenBack() async throws {
        let webView = await load("""
        <html><body><x-post id="post"><x-player id="player" slot="media"></x-player><p id="text">Comments</p></x-post>
        <script>
        document.getElementById('post').attachShadow({ mode: 'open' }).innerHTML =
          '<header id="title">Title</header><div id="frame"><slot name="media"></slot><div id="shade"></div></div><slot></slot>';
        document.getElementById('player').attachShadow({ mode: 'open' }).innerHTML =
          '<div id="box"><video controls style="width:640px;height:360px"></video><div id="bar">0:12</div></div>';
        </script></body></html>
        """)
        let parts = "const post = document.getElementById('post'), player = document.getElementById('player');"
        let html = "\(parts) return [document.documentElement.outerHTML, post.shadowRoot.innerHTML, player.shadowRoot.innerHTML].join('')"
        func seen(_ part: String) async throws -> Bool {
            try await script("\(parts) return getComputedStyle(\(part)).visibility", in: webView) as? String == "visible"
        }
        let before = try await script(html, in: webView) as? String
        #expect(try await script("return window.__zigzagVideos.isolate(0)", in: webView) as? Bool == false)
        #expect(try await script("return window.__zigzagVideos.look()", in: webView) as? Bool == true)
        #expect(try await script("return window.__zigzagVideos.isolate(0)", in: webView) as? Bool == true)
        for part in ["player.shadowRoot.querySelector('video')", "player.shadowRoot.getElementById('box')", "player", "post.shadowRoot.getElementById('frame')", "post"] {
            #expect(try await seen(part), "\(part)")
        }
        for part in ["player.shadowRoot.getElementById('bar')", "post.shadowRoot.getElementById('shade')", "post.shadowRoot.getElementById('title')", "document.getElementById('text')"] {
            #expect(try await !seen(part), "\(part)")
        }
        #expect(try await script("\(parts) return player.shadowRoot.querySelector('video').controls", in: webView) as? Bool == false)
        // Again for the same video: nothing changes.
        let alone = try await script(html, in: webView) as? String
        #expect(try await script("return window.__zigzagVideos.isolate(0)", in: webView) as? Bool == true)
        #expect(try await script(html, in: webView) as? String == alone)

        #expect(try await script("return window.__zigzagVideos.unisolate()", in: webView) as? Bool == true)
        #expect(try await script(html, in: webView) as? String == before)
        #expect(try await seen("player.shadowRoot.getElementById('bar')"))
    }

    /// A page's Web Audio that only outputs silence (a call app's idle graph) isn't playing sound to WebKit, so it
    /// never keeps a covered window's page on screen; any sound at all is (#199).
    @Test func silentWebAudioIsNotPlayingSound() async throws {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        let key = "_isPlayingAudio"
        guard webView.responds(to: NSSelectorFromString(key)) else { return }
        window.contentView = webView
        let loading = Loading()
        webView.navigationDelegate = loading
        // In the page's own world. A source held at zero; then a step far below hearing (-120 dB).
        let page = "<html><body><script>window.ctx = new AudioContext(); window.s = ctx.createConstantSource(); s.offset.value = 0; s.connect(ctx.destination); s.start(); window.started = ctx.resume();</script></body></html>"
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(page, baseURL: URL(string: "https://audio.test/"))
        }
        func playing(after wait: Int) async throws -> Bool {
            try await Task.sleep(for: .milliseconds(wait))
            return webView.value(forKey: key) as? Bool ?? false
        }
        // Navigation can finish before the audio device starts. Measure silence only once it's running.
        let state = try await webView.callAsyncJavaScript("""
            await Promise.race([started, new Promise(resolve => setTimeout(resolve, 5000))]);
            return ctx.state;
            """, contentWorld: .page)
        try #require(state as? String == "running")
        #expect(try await !playing(after: 1500))
        _ = try await webView.evaluateJavaScript("s.offset.value = 0.000001; 1")
        // WebKit hears it within a second or two, later while the Mac is busy.
        var heard = false
        for _ in 0..<40 where !heard { heard = try await playing(after: 250) }
        #expect(heard)
        _ = try await webView.evaluateJavaScript("ctx.close(); 1")
    }

    /// A sound that started with a video playing is over shortly after the video stops, however long WebKit says it
    /// plays; one that started without (Web Audio) lasts as long as WebKit says.
    @Test func aSoundFromAVideoEndsOnceItStops() {
        let start = Date()
        var sound = PageSound()
        #expect(sound.update(webKit: true, media: true, now: start) == (true, nil))
        #expect(sound.update(webKit: true, media: false, now: start + 5) == (true, PageSound.hold))
        #expect(sound.update(webKit: true, media: false, now: start + 6).playing)
        #expect(sound.update(webKit: true, media: false, now: start + 5 + PageSound.hold) == (false, nil))
        #expect(sound.update(webKit: true, media: true, now: start + 20) == (true, nil))
        #expect(sound.update(webKit: false, media: false, now: start + 21) == (false, nil))

        // The video's report comes just after WebKit's.
        #expect(sound.update(webKit: true, media: false, now: start + 30) == (true, nil))
        #expect(sound.update(webKit: true, media: true, now: start + 30.5) == (true, nil))
        #expect(sound.update(webKit: true, media: false, now: start + 40 + PageSound.hold).playing)
        #expect(sound.update(webKit: true, media: false, now: start + 45) == (false, nil))
        _ = sound.update(webKit: false, media: false, now: start + 50)

        // Web Audio: a video played and paused later on doesn't end it.
        #expect(sound.update(webKit: true, media: false, now: start + 60) == (true, nil))
        #expect(sound.update(webKit: true, media: true, now: start + 70) == (true, nil))
        #expect(sound.update(webKit: true, media: false, now: start + 80) == (true, nil))
        #expect(sound.update(webKit: true, media: false, now: start + 90) == (true, nil))
    }

    /// Serves a page on a.test with a frame from b.test, another site.
    private final class TwoSites: NSObject, WKURLSchemeHandler {
        static let media = """
        function wav(seconds) { const rate = 8000, n = rate * seconds, b = new ArrayBuffer(44 + n * 2), v = new DataView(b);
          const s = (o, t) => { for (let i = 0; i < t.length; i++) v.setUint8(o + i, t.charCodeAt(i)); };
          s(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); s(8, 'WAVE'); s(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);
          v.setUint16(22, 1, true); v.setUint32(24, rate, true); v.setUint32(28, rate * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
          s(36, 'data'); v.setUint32(40, n * 2, true);
          return URL.createObjectURL(new Blob([b], { type: 'audio/wav' })); }
        window.a = document.createElement('audio'); a.loop = true; a.src = wav(0.5); document.documentElement.appendChild(a);
        window.webAudio = () => { window.c = new AudioContext(); c.createMediaElementSource(a).connect(c.destination); return 1; };
        addEventListener('message', (e) => { if (e.source === parent) parent.postMessage(String(eval(e.data)), '*'); });
        """

        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            guard let url = task.request.url else { return }
            let body = url.host == "a.test" ? "<iframe id=f src='zz://b.test/'></iframe>" : ""
            let data = Data("<html><body>\(body)<script>\(Self.media)</script></body></html>".utf8)
            task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8"))
            task.didReceive(data)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
    }

    /// A paused audio whose sound went through Web Audio, on the page and in another site's frame: WebKit may go on
    /// saying the page plays, but the tab's sound ends. The page is muted and its audio is silence, too short for Now Playing.
    @Test func aPausedAudioThroughWebAudioEndsTheSound() async throws {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.setURLSchemeHandler(TwoSites(), forURLScheme: "zz")
        configuration.userContentController.addUserScript(PageVideos.script)
        configuration.userContentController.add(PageVideos.shared, contentWorld: .defaultClient, name: PageVideos.messageName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        let key = "_isPlayingAudio"
        guard webView.responds(to: NSSelectorFromString(key)), webView.setPageAudioMuted(true) == true else { return }
        window.contentView = webView
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.load(URLRequest(url: URL(string: "zz://a.test/")!))
        }
        try await Task.sleep(for: .milliseconds(500))
        func page(_ source: String) async throws {
            _ = try await webView.evaluateJavaScript(source)
        }
        func frame(_ source: String) async throws {
            let ask = "return await new Promise((r) => { addEventListener('message', (e) => r(e.data), { once: true }); document.getElementById('f').contentWindow.postMessage(source, '*'); })"
            _ = try await webView.callAsyncJavaScript(ask, arguments: ["source": source], contentWorld: .page)
        }
        typealias Sounds = (webKit: Bool, media: Bool, playing: Bool)
        // Every 250 ms, on the sound's own clock, until `done` or 10 s: WebKit and the page's report lag while the Mac is busy.
        func sounds(_ sound: inout PageSound, until done: (Sounds) -> Bool) async throws -> Sounds {
            let start = Date()
            var result = (webKit: false, media: false, playing: false)
            for step in 0...40 {
                if step > 0 { try await Task.sleep(for: .milliseconds(250)) }
                let webKit = webView.value(forKey: key) as? Bool ?? false
                let media = PageVideos.shared.playsSound(in: webView)
                result = (webKit, media, sound.update(webKit: webKit, media: media, now: start + Double(step) * 0.25).playing)
                if done(result) { break }
            }
            return result
        }
        // Both say it plays before the sound hears of it: a report later than `PageSound.started` is a busy Mac's.
        func bothPlay() async throws {
            for _ in 0..<40 {
                if webView.value(forKey: key) as? Bool == true, PageVideos.shared.playsSound(in: webView) { return }
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        for run in [page, frame] {
            var sound = PageSound()
            try await run("a.play(); 1")
            try await bothPlay()
            #expect(try await sounds(&sound) { $0 == (true, true, true) } == (true, true, true))
            // Played straight out, WebKit says it stopped.
            try await run("a.pause(); 1")
            #expect(try await sounds(&sound) { $0 == (false, false, false) } == (false, false, false))
            try await run("webAudio(); a.play(); 1")
            try await bothPlay()
            #expect(try await sounds(&sound) { $0 == (true, true, true) } == (true, true, true))
            try await run("a.pause(); 1")
            let paused = try await sounds(&sound) { !$0.media && !$0.playing }
            #expect(!paused.media && !paused.playing)
            try await run("c.close(); 1")
        }
    }

    /// WebKit is told whether a covered window hides the page, as `Tab` does while it plays (#199).
    @Test func aPageCanBeLeftOnScreenInACoveredWindow() {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let key = "_windowOcclusionDetectionEnabled"
        guard webView.responds(to: NSSelectorFromString(key)) else { return }
        #expect(webView.value(forKey: key) as? Bool == true)
        Tab.setWatchesCover(false, of: webView)
        #expect(webView.value(forKey: key) as? Bool == false)
        Tab.setWatchesCover(true, of: webView)
        #expect(webView.value(forKey: key) as? Bool == true)
    }

    /// A page out of the window counts as hidden, where WebKit won't load or start a playlist's next song; kept in the
    /// window, out of sight, it counts as on screen (#199).
    @Test func aPageKeptOutOfSightInTheWindowCountsAsOnScreen() async throws {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        window.contentView = root
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let webView = await load("<html><body><audio></audio></body></html>")
        // Off screen it would count as hidden whatever its place, unless WebKit is told not to look.
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if webView.responds(to: occlusion) {
            typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(webView.method(for: occlusion), to: SetBool.self)(webView, occlusion, false)
        }
        let holder = PageHolder(holding: webView)
        let parking = MiniPlayerParking()
        root.addSubview(parking)
        func state() async throws -> String { try await script("return document.visibilityState", in: webView) as? String ?? "" }
        func becomes(_ wanted: String) async throws -> Bool {
            for _ in 0..<100 {
                if try await state() == wanted { return true }
                try await Task.sleep(for: .milliseconds(50))
            }
            return false
        }
        #expect(try await becomes("hidden"))
        parking.park(holder)
        #expect(try await becomes("visible"))
        parking.release(holder)
        #expect(try await becomes("hidden"))
    }

    // MARK: The page's previous and next (#565)

    /// A page that sets its own previous and next as it loads.
    private func mediaSessionPage(_ body: String) async -> (WKWebView, WKUserContentController) {
        let configuration = WKWebViewConfiguration()
        MediaSessionActions.attach(to: configuration.userContentController)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<html><body><video muted></video><script>window.ran = [];\n\(body)</script></body></html>",
                                   baseURL: URL(string: "https://videos.test/"))
        }
        return (webView, configuration.userContentController)
    }

    private func ran(in webView: WKWebView) async throws -> [String] {
        try await webView.callAsyncJavaScript("return window.ran", arguments: [:], in: nil, contentWorld: .page) as? [String] ?? []
    }

    private func card(showing tracks: Set<MediaSessionActions.Action>) -> MiniPlayerView {
        let card = MiniPlayerView(frame: NSRect(x: 0, y: 0, width: 480, height: 270))
        card.setTracks(tracks)
        return card
    }

    @Test func aPagesPreviousAndNextShowAndRunItsOwnHandlers() async throws {
        let (webView, controller) = await mediaSessionPage("""
            navigator.mediaSession.setActionHandler('nexttrack', (d) => ran.push('next ' + d.action));
            navigator.mediaSession.setActionHandler('previoustrack', (d) => ran.push('previous ' + d.action));
            """)
        defer { controller.removeScriptMessageHandler(forName: MediaSessionActions.messageName, contentWorld: .page) }
        let tracks = await MediaSessionActions.shared.actions(in: nil, of: webView)
        #expect(tracks == [.previous, .next])
        let card = card(showing: tracks)
        #expect(card.shownTracks == [.previous, .next])
        var pressed: [MediaSessionActions.Action] = []
        card.onTrack = { pressed.append($0) }
        card.debugPress("next")
        card.debugPress("previous")
        #expect(pressed == [.next, .previous])
        for action in pressed { #expect(await MediaSessionActions.shared.run(action, in: nil, of: webView)) }
        #expect(try await ran(in: webView) == ["next nexttrack", "previous previoustrack"])
    }

    @Test func aPageWithoutHandlersHasNoButtons() async throws {
        let (webView, controller) = await mediaSessionPage("navigator.mediaSession.setActionHandler('play', () => ran.push('play'));")
        defer { controller.removeScriptMessageHandler(forName: MediaSessionActions.messageName, contentWorld: .page) }
        let tracks = await MediaSessionActions.shared.actions(in: nil, of: webView)
        #expect(tracks.isEmpty)
        let card = card(showing: tracks)
        #expect(card.shownTracks.isEmpty)
        card.onTrack = { _ in Issue.record("no button to press") }
        card.debugPress("next")
        #expect(await MediaSessionActions.shared.run(.next, in: nil, of: webView) == false)
        #expect(try await ran(in: webView).isEmpty)
    }

    @Test func handlersTakenAwayTakeTheirButtons() async throws {
        let (webView, controller) = await mediaSessionPage("""
            navigator.mediaSession.setActionHandler('nexttrack', () => ran.push('next'));
            navigator.mediaSession.setActionHandler('previoustrack', () => ran.push('previous'));
            """)
        defer { controller.removeScriptMessageHandler(forName: MediaSessionActions.messageName, contentWorld: .page) }
        let card = card(showing: await MediaSessionActions.shared.actions(in: nil, of: webView))
        #expect(card.shownTracks == [.previous, .next])
        // The page says so as it changes them, and the card follows.
        var told = 0
        let token = MediaSessionActions.shared.changed.observe { page in if page === webView { told += 1 } }
        defer { token.cancel() }
        let steps: [(String, Set<MediaSessionActions.Action>)] = [("nexttrack", [.previous]), ("previoustrack", [])]
        for (action, left) in steps {
            let before = told
            _ = try await webView.callAsyncJavaScript("navigator.mediaSession.setActionHandler('\(action)', null); return true",
                                                      arguments: [:], in: nil, contentWorld: .page)
            for _ in 0..<40 where told == before { try await Task.sleep(for: .milliseconds(25)) }
            #expect(told == before + 1)
            card.setTracks(await MediaSessionActions.shared.actions(in: nil, of: webView))
            #expect(card.shownTracks == left)
        }
        #expect(await MediaSessionActions.shared.run(.next, in: nil, of: webView) == false)
        #expect(try await ran(in: webView).isEmpty)
    }

    // MARK: Which video follows you out (#582)

    /// Plays every video on the page from a canvas with a sound track of silence (nothing is ever heard), as the
    /// page's own script would; `muted` marks a feed that autoplays muted, `data-silent` a video with no sound track.
    private static func playing(_ body: String) -> String {
        """
        <html><head><style>body{margin:0} video{display:block;object-fit:cover}</style></head><body>\(body)
        <script>
        const c = document.createElement('canvas'); c.width = 640; c.height = 360;
        const g = c.getContext('2d'); let n = 0;
        setInterval(() => { g.fillStyle = `hsl(${n++ % 360} 60% 50%)`; g.fillRect(0, 0, 640, 360); }, 30);
        \(SilentSound.script)
        window.stream = voiced(c.captureStream(30));
        window.start = (v) => { v.srcObject = v.hasAttribute('data-silent') ? c.captureStream(30) : window.stream; return v.play(); };
        document.querySelectorAll('video[data-autoplay]').forEach((v) => window.start(v));
        document.querySelectorAll('video[data-click]').forEach((v) => v.addEventListener('pointerdown', () => window.start(v)));
        </script></body></html>
        """
    }

    /// A page in an offscreen window, so the pointer can press on it, with the videos' reports reaching `PageVideos`.
    private func open(_ html: String) async -> (WKWebView, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.addUserScript(PageVideos.script)
        configuration.userContentController.add(PageVideos.shared, contentWorld: .defaultClient, name: PageVideos.messageName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        window.contentView = webView
        window.orderFrontRegardless()
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://videos.test/"))
        }
        return (webView, window)
    }

    private func close(_ webView: WKWebView, _ window: NSWindow) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: PageVideos.messageName, contentWorld: .defaultClient)
        window.orderOut(nil)
    }

    /// The page's videos once `count` of them play.
    private func playingVideos(_ count: Int, in webView: WKWebView) async throws -> [PageVideo] {
        var videos: [PageVideo] = []
        for _ in 0..<80 {
            videos = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos ?? []
            if videos.filter(\.isPlaying).count >= count { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return videos
    }

    /// The page's videos once `done` says they're as wanted, or as they are after four seconds.
    private func videos(in webView: WKWebView, once done: ([PageVideo]) -> Bool) async throws -> [PageVideo] {
        var videos: [PageVideo] = []
        for _ in 0..<80 {
            videos = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos ?? []
            if done(videos) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return videos
    }

    private func followed(in webView: WKWebView) -> PageVideo? {
        PageVideos.shared.followed(in: webView, leavingPage: false)?.video
    }

    /// A feed whose clips autoplay muted as you scroll (x.com): a press on the page as you go doesn't make any of them
    /// one you started, and none follows you out.
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aMutedAutoplayFeedNeverFollows() async throws {
        let (webView, window) = await open(Self.playing((0..<3).map { _ in
            "<article style='height:420px'><video data-autoplay muted playsinline style='width:516px;height:290px'></video></article>"
        }.joined()))
        defer { close(webView, window) }
        let videos = try await playingVideos(3, in: webView)
        #expect(videos.filter(\.isPlaying).count == 3)
        #expect(videos.allSatisfy { $0.isMuted && !$0.isStartedByUser && $0.heardSince == nil })
        #expect(followed(in: webView) == nil)
    }

    /// A shop's product video beside its pictures, playing with its sound on by itself (Taobao): it's heard, but it's
    /// small, so it never follows.
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aSmallProductVideoNeverFollows() async throws {
        let (webView, window) = await open(Self.playing("""
        <div style='display:flex;gap:12px;padding:40px'><video data-autoplay playsinline style='width:300px;height:170px'></video>
        <img style='width:300px;height:300px;background:#ddd'></div>
        """))
        defer { close(webView, window) }
        let videos = try await playingVideos(1, in: webView)
        #expect(videos.first?.isPlaying == true)
        #expect(videos.first?.isMuted == false)
        #expect(videos.first?.heardSince != nil)
        #expect(videos.first?.isStartedByUser == false)
        #expect(followed(in: webView) == nil)
    }

    /// A page's own moving picture, as big as a player and left unmuted, with no sound track (a hero video, a clip
    /// shown as a GIF): there's nothing to hear, so it never follows; the same with sound does.
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aSilentUnmutedLoopNeverFollows() async throws {
        for silent in [true, false] {
            let (webView, window) = await open(Self.playing("<video data-autoplay \(silent ? "data-silent" : "") loop playsinline style='width:640px;height:360px'></video>"))
            defer { close(webView, window) }
            var video: PageVideo?
            for _ in 0..<80 {
                video = try await playingVideos(1, in: webView).first
                if video?.isPlaying == true, video?.hasAudio == !silent { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(video?.isPlaying == true && video?.isMuted == false && video?.hasAudio == !silent, "\(silent): \(String(describing: video))")
            #expect((followed(in: webView) == nil) == silent, "\(silent)")
        }
    }

    /// A video you press play on yourself (YouTube, Bilibili): it's yours, and it follows you out at once. A press
    /// somewhere else on the page before another one starts doesn't count for that one.
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aVideoYouStartedFollows() async throws {
        let (webView, window) = await open(Self.playing("""
        <video id='main' data-click playsinline style='width:640px;height:360px'></video>
        <p id='text' style='height:200px'>About this video</p>
        <video id='other' playsinline style='width:640px;height:360px'></video>
        """))
        defer { close(webView, window) }
        // A real press, as the pointer makes it, on the first video: y runs up in the window.
        func press(at point: NSPoint) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                window.sendEvent(event)
            }
        }
        press(at: NSPoint(x: 320, y: 700 - 180))
        let videos = try await playingVideos(1, in: webView)
        #expect(videos.first?.isPlaying == true)
        #expect(videos.first?.isStartedByUser == true)
        #expect(followed(in: webView)?.index == 0)
        // A press on the text, then the page starts the second video itself: not one you started.
        try await script("document.getElementById('main').pause(); return true", in: webView)
        press(at: NSPoint(x: 320, y: 700 - 460))
        _ = try await webView.callAsyncJavaScript("window.start(document.getElementById('other')); return true", arguments: [:], in: nil, contentWorld: .page)
        var other: PageVideo?
        for _ in 0..<80 {
            other = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos.first { $0.index == 1 && $0.isPlaying }
            if other != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(other?.isStartedByUser == false)
    }

    @Test func aPlayingClipReportsSoundWithoutScanningTheFeed() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, scans = 0, heard = [], timer, navigator = {};
        var webkit = {messageHandlers: {\(CaptureSound.messageName): {postMessage(m) { heard.push(m.heard); }}}};
        function setTimeout(f) { timer = f; return 1; }
        function flush() { timer(); }
        class EventTarget { addEventListener() {} dispatchEvent() {} }
        class CustomEvent { get detail() { return null; } }
        class Element {}
        class AudioNode {}
        class AudioContext {}
        class HTMLMediaElement { play() {} }
        class Document { querySelectorAll() { scans++; return [clip, other]; } }
        class DocumentFragment {}
        var document = new Document(), clip = new HTMLMediaElement(), other = {paused: true, volume: 1};
        clip.volume = 1;
        """)
        context.evaluateScript(CaptureSound.script.source)
        try #require(context.exception == nil)
        context.evaluateScript("""
        let oldReads = 0;
        const older = Array.from({length: 200}, () => {
            const m = new HTMLMediaElement();
            Object.defineProperty(m, 'paused', {get() { oldReads++; return true; }});
            m.play();
            return m;
        });
        oldReads = 0;
        clip.play(); flush();
        clip.play(); flush();
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("oldReads").toInt32() == 0)
        #expect(context.evaluateScript("scans").toInt32() == 0)
        #expect(context.evaluateScript("heard.join()").toString() == "other")
        // Muted, this clip no longer decides the answer. Another element can still be audible.
        context.evaluateScript("clip.muted = true; other.paused = false; clip.play(); flush()")
        #expect(context.evaluateScript("scans").toInt32() == 1)
        #expect(context.evaluateScript("heard.join()").toString() == "other")
        context.evaluateScript("other.paused = true; clip.play(); flush()")
        #expect(context.evaluateScript("heard.join()").toString() == "other,")
    }

    private func playbackContext(inShadow: Bool) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, innerWidth = 800, innerHeight = 600;
        var handlers = {}, reports = [], scans = 0, now = 0, performance = { now: () => now };
        var location = {href: 'https://example.org/watch'};
        var webkit = {messageHandlers: {\(PageVideos.messageName): {postMessage(m) { reports.push(m); }}}};
        function addEventListener(kind, f) { (handlers[kind] ??= []).push(f); }
        const inShadow = \(inShadow), playerHandlers = inShadow ? {} : handlers;
        function fire(type) {
          const target = type === 'pointerdown' ? handlers : playerHandlers;
          target[type]?.forEach(f => f({type, target: clip, isTrusted: true, clientX: 10, clientY: 10}));
        }
        function setTimeout() { return 1; }
        function getComputedStyle() { return {}; }
        class ShadowRoot {
          isConnected = true;
          addEventListener(kind, f) { (playerHandlers[kind] ??= []).push(f); }
          querySelectorAll(selector) { scans++; return selector === '*' ? [] : [clip]; }
        }
        const shadowRoot = new ShadowRoot();
        var clip = {tagName: 'VIDEO', localName: 'video', paused: false, volume: 1, readyState: 4,
                    currentSrc: 'https://example.org/movie', currentTime: 31, duration: 120,
                    matches: () => false, getRootNode: () => inShadow ? shadowRoot : document,
                    getBoundingClientRect: () => ({left: 0, top: 0, bottom: 240, right: 320, width: 320})};
        var document = {addEventListener, visibilityState: 'visible', querySelectorAll(selector) {
          scans++;
          if (selector === '*') return inShadow ? [{shadowRoot}] : [];
          return inShadow ? [] : [clip];
        }};
        """)
        context.evaluateScript(PageVideos.script.source)
        try #require(context.exception == nil)
        return context
    }

    @Test(arguments: [false, true])
    func aReloadCanFinishBeforeTheMovieMetadata(inShadow: Bool) throws {
        for change in ["", "now = 6000", "fire('pointerdown')", "clip.currentTime = 12", "clip.paused = false",
                       "clip.currentSrc += '?new'", "clip.duration = 130", "location.href += '?new'"] {
            let context = try playbackContext(inShadow: inShadow)
            context.evaluateScript("""
            let ready;
            clip.addEventListener = (kind, f) => { if (kind === 'loadedmetadata') ready = f; };
            clip.currentTime = 0;
            clip.paused = true;
            clip.readyState = 0;
            window.__zigzagVideos.restorePlace(location.href, clip.currentSrc, 31, 120);
            clip.readyState = 1;
            \(change);
            ready();
            """)
            try #require(context.exception == nil)
            let expected = change.isEmpty ? 31 : change == "clip.currentTime = 12" ? 12 : 0
            #expect(context.evaluateScript("clip.currentTime").toInt32() == Int32(expected), "\(change)")
        }
    }

    @Test(arguments: [false, true])
    func recoveryLeavesAPlayingVideoAtZeroAlone(inShadow: Bool) throws {
        let context = try playbackContext(inShadow: inShadow)
        context.evaluateScript("""
        clip.currentTime = 0;
        function restore() { window.__zigzagVideos.restorePlace(location.href, clip.currentSrc, 31, 120); }
        restore();
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("clip.currentTime").toInt32() == 0)
        context.evaluateScript("clip.paused = true; restore()")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("clip.currentTime").toInt32() == 31)
    }

    @Test(arguments: [false, true])
    func onlyASingleUserStartedVideoSavesItsPlace(inShadow: Bool) throws {
        let context = try playbackContext(inShadow: inShadow)
        context.evaluateScript("""
        if (inShadow) window.__zigzagVideos.look(); else window.__zigzagVideos.report();
        reports = [];
        fire('timeupdate');
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("reports.length").toInt32() == 0)
        context.evaluateScript("""
        fire('pointerdown'); fire('play');
        for (let i = 0; i < 100; ++i) fire('timeupdate');
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("reports.length === 1 && reports[0].time === 31").toBool())
        #expect(context.evaluateScript("scans").toInt32() == (inShadow ? 4 : 1))
        context.evaluateScript("""
        fire('seeking'); clip.currentSrc = 'blob:https://example.org/movie'; now = 6000; fire('timeupdate');
        """)
        #expect(context.evaluateScript("reports.length === 2 && reports[1].place === false").toBool())
    }

    @Test func aCachedPageReportsMediaOnlyAfterItReturns() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, innerWidth = 800, innerHeight = 600;
        var handlers = {}, reports = [], pending, tick, scans = 0;
        var webkit = {messageHandlers: {\(PageVideos.messageName): {postMessage(m) { reports.push(m); }}}};
        function addEventListener(kind, f) { (handlers[kind] ??= []).push(f); }
        function fire(kind, isTrusted = true) { handlers[kind]?.forEach(f => f({isTrusted, persisted: true})); }
        function setTimeout(f) { pending = f; return 1; }
        function clearTimeout() { pending = null; }
        function setInterval(f) { tick = f; return 2; }
        function clearInterval() { tick = null; }
        function getComputedStyle() { return {}; }
        class ShadowRoot {}
        var clip = {localName: 'video', paused: false, volume: 1, readyState: 4,
                    matches: () => false, getRootNode: () => document,
                    getBoundingClientRect: () => ({width: 320})};
        var document = {addEventListener, visibilityState: 'visible', querySelectorAll() { scans++; return [clip]; }};
        """)
        context.evaluateScript(PageVideos.script.source)
        context.evaluateScript("""
        fire('pageshow');
        window.__zigzagVideos.watch(true);
        fire('resize');
        """)
        try #require(context.exception == nil)
        try #require(context.evaluateScript("scans === 1 && !!pending && !!tick").toBool())
        context.evaluateScript("""
        fire('pagehide');
        fire('visibilitychange');
        fire('pageshow', false);
        if (pending) pending();
        if (tick) tick();
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("reports.length === 2 && reports[1].gone && !pending && !tick").toBool())
        context.evaluateScript("clip.paused = true; fire('pageshow')")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("reports.length === 3 && !reports[2].videos[0].playing && !tick").toBool())
    }

    @Test func scrollingAFeedDoesNotPollEveryClipBetweenReports() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, innerWidth = 800, innerHeight = 600;
        var reads = 0, handlers = {}, pending, result;
        var webkit = {messageHandlers: {\(PageVideos.messageName): {postMessage(m) { result = m; }}}};
        function addEventListener(kind, listener) { (handlers[kind] ??= []).push(listener); }
        function send(kind, target) { handlers[kind].forEach(f => f({target})); }
        function setTimeout(f) { pending = f; return 1; }
        function flush() { const f = pending; pending = null; f(); }
        function getComputedStyle() { return {}; }
        class ShadowRoot {}
        function clip() {
            return {localName: 'video', tagName: 'VIDEO', idle: true, readyState: 4, volume: 1,
                    get paused() { reads++; return this.idle; },
                    matches: () => false, getRootNode: () => document,
                    getBoundingClientRect: () => ({width: 320})};
        }
        var clips = Array.from({length: 200}, clip);
        var document = {addEventListener, querySelectorAll() { return clips; }};
        function scrollFeed() {
            reads = 0;
            for (let i = 0; i < 60; i++) send('scroll');
            return reads;
        }
        """)
        context.evaluateScript(PageVideos.script.source)
        context.evaluateScript("window.__zigzagVideos.report()")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("reads === clips.length && !result.sound").toBool())
        #expect(context.evaluateScript("scrollFeed()").toInt32() == 0)
        #expect(context.evaluateScript("!pending").toBool())

        context.evaluateScript("clips[199].idle = false; send('play', clips[199]); flush()")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("result.videos.some(v => v.i === 199 && v.playing)").toBool())
        #expect(context.evaluateScript("scrollFeed()").toInt32() == 0)
        try #require(context.evaluateScript("!!pending").toBool())

        context.evaluateScript("flush()")
        #expect(context.evaluateScript("reads === clips.length && result.sound").toBool())

        context.evaluateScript("clips[199].idle = true; send('pause', clips[199]); flush()")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("scrollFeed()").toInt32() == 0)
        #expect(context.evaluateScript("!pending").toBool())

        context.evaluateScript("clips[199].idle = false; send('play', clips[199]); flush(); scrollFeed()")
        try #require(context.evaluateScript("!!pending").toBool())
        // A feed may replace a playing clip without sending a pause event.
        context.evaluateScript("clips.pop(); flush()")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("result.videos.every(v => !v.playing)").toBool())
        #expect(context.evaluateScript("scrollFeed()").toInt32() == 0)
        #expect(context.evaluateScript("!pending").toBool())
    }

    /// A feed can pause several players before adding the next one in the same update (#1019).
    @Test(arguments: [false, true])
    func pausingWebComponentsFindsTheirReplacementInOneSearch(immediateReport: Bool) async throws {
        let page = await load("<body></body>")
        let result = try await script("""
            const addPlayer = () => {
                const host = document.body.appendChild(document.createElement('div'));
                const video = host.attachShadow({mode: 'open'}).appendChild(document.createElement('video'));
                Object.defineProperties(video, {
                    paused: {value: false, writable: true},
                    readyState: {value: 4},
                    audioTracks: {value: [{}]}
                });
                return video;
            };
            const clips = [addPlayer(), addPlayer(), addPlayer()];
            const videos = window.__zigzagVideos;
            let searches = 0, mediaScans = 0, playerScans = 0;
            const queryRoot = ShadowRoot.prototype.querySelectorAll;
            ShadowRoot.prototype.querySelectorAll = function(selector) {
                if (selector.includes('video')) playerScans++;
                return queryRoot.call(this, selector);
            };
            const query = document.querySelectorAll.bind(document);
            document.querySelectorAll = selector => {
                if (selector === '*') searches++;
                if (selector === 'video, audio') mediaScans++;
                return query(selector);
            };
            if (!videos.look()) throw Error('Initial players missing');
            const initialScans = mediaScans, initialPlayerScans = playerScans;
            searches = mediaScans = playerScans = 0;
            for (const clip of clips) clip.paused = true;
            for (const clip of clips) clip.dispatchEvent(new Event('pause'));
            const next = addPlayer();
            const scheduled = new Promise(resolve => setTimeout(resolve, 250));
            if (\(immediateReport)) videos.report();
            else await scheduled;
            const found = videos.isolate(clips.length) && next.hasAttribute('data-zigzag-mini');
            await scheduled;
            return [searches, Number(found), initialScans, initialPlayerScans, mediaScans, playerScans];
            """, in: page) as? [Int]
        // An explicit report leaves the scheduled update in place. Each reads the document and each player root once.
        let reports = immediateReport ? 2 : 1
        #expect(result == [1, 1, 1, 3, reports, 4 * reports])
    }

    @Test func oneDocumentScanReportsSoundWithoutCountingAudioAsVideo() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, innerWidth = 800, innerHeight = 600, scans = 0, result;
        var webkit = {messageHandlers: {\(PageVideos.messageName): {postMessage(m) { result = m; }}}};
        function addEventListener() {}
        function getComputedStyle() { return {}; }
        class ShadowRoot {}
        function clip(width) {
            return {localName: 'video', paused: true, matches: () => false, getRootNode: () => document,
                    getBoundingClientRect: () => ({width})};
        }
        var media = [clip(320), {localName: 'audio', paused: false, volume: 1}, clip(640)];
        var document = {addEventListener, querySelectorAll(selector) {
            scans++;
            return media.filter(m => selector.includes(m.localName));
        }};
        """)
        context.evaluateScript(PageVideos.script.source)
        context.evaluateScript("window.__zigzagVideos.report()")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("scans").toInt32() == 1)
        #expect(context.evaluateScript("result.sound").toBool())
        #expect(context.evaluateScript("result.videos.map(v => [v.i, v.w]).join()").toString() == "0,320,1,640")

        // A buffering video still counts for page sound, but needs a frame before the card can play it.
        context.evaluateScript("media[1].paused = true; Object.assign(media[2], {paused:false, readyState:1, volume:1}); window.__zigzagVideos.report()")
        #expect(context.evaluateScript("result.sound && !result.videos[1].playing && !result.videos[1].a").toBool())
        context.evaluateScript("media[2].muted = true; window.__zigzagVideos.report()")
        #expect(!context.evaluateScript("result.sound").toBool())

        // A shadow player has its own hearing time. WebKit decides whether the page is heard.
        context.evaluateScript("""
        const player = Object.assign(clip(480), {paused:false, readyState:4, volume:1});
        const root = {isConnected:true, addEventListener, querySelectorAll: selector => selector === '*' ? [] : [player]};
        document.querySelectorAll = selector => selector === '*' ? [{shadowRoot:root}] : media;
        window.__zigzagVideos.look();
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("!result.sound && result.videos[2].a > 0").toBool())
    }

    /// Only the first press that reaches a video needs its geometry. Missing a different clip
    /// must leave it eligible for a later press (#1019).
    @Test func playingAndMutingTheSameVideoOnlyHitTestItOnce() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, handlers = {}, performance = {now: () => 1};
        function addEventListener(type, f) { (handlers[type] ??= []).push(f); }
        var document = {addEventListener};
        function setTimeout() { return 1; }
        function send(type, event) { handlers[type].forEach(f => f(event)); }
        function clip(left) {
            return {tagName: 'VIDEO', reads: 0, getBoundingClientRect() {
                this.reads++;
                return {left, right: left + 100, top: 0, bottom: 100};
            }};
        }
        """)
        context.evaluateScript(PageVideos.script.source)
        try #require(context.exception == nil)
        context.evaluateScript("""
        var first = clip(0), second = clip(200);
        send('pointerdown', {type: 'pointerdown', isTrusted: true, clientX: 50, clientY: 50});
        send('play', {target: first});
        send('volumechange', {target: first});
        send('play', {target: second});
        send('pointerdown', {type: 'pointerdown', isTrusted: true, clientX: 250, clientY: 50});
        send('volumechange', {target: second});
        send('play', {target: second});
        send('play', {target: first});
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("first.reads").toInt32() == 1)
        #expect(context.evaluateScript("second.reads").toInt32() == 2)
    }

    /// A feed that keeps a hundred videos on its page, the last of them the one you hear: it follows as the first
    /// would, stays the card's while paused, and what the page says stays short however many play (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aVideoFarDownALongFeedFollows() async throws {
        let (webView, window) = await open(Self.playing("""
        <div id='feed' style='display:none'>\(String(repeating: "<video muted></video>", count: 99))</div>
        <video data-autoplay playsinline style='width:640px;height:360px'></video>
        <script>document.querySelectorAll('#feed video').forEach((v) => { v.play().catch(() => {}); });</script>
        """))
        defer { close(webView, window) }
        let playing = try await videos(in: webView) { _ in followed(in: webView) != nil }
        #expect(followed(in: webView)?.index == 99, "\(playing.map(\.index))")
        #expect(playing.count <= 24, "\(playing.map(\.index))")
        // In the card, a pause leaves it listed, and the card's button plays it again.
        #expect(try await script("return window.__zigzagVideos.isolate(99)", in: webView) as? Bool == true)
        try await script("return window.__zigzagVideos.toggle(99)", in: webView)
        let paused = try await videos(in: webView) { $0.contains { $0.index == 99 && !$0.isPlaying } }
        #expect(paused.contains { $0.index == 99 && !$0.isPlaying }, "\(paused.map(\.index))")
        try await script("return window.__zigzagVideos.toggle(99)", in: webView)
        let again = try await videos(in: webView) { $0.contains { $0.index == 99 && $0.isPlaying } }
        #expect(again.contains { $0.index == 99 && $0.isPlaying }, "\(again.map(\.index))")
    }

    /// A player in a web component, whose video's events never reach the document: once looked for, it follows and
    /// its pause is heard, and so are a new component's as it stops; one inside a link, the page's or a card's own
    /// around the slot it's in, is still a preview (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aVideoInAWebComponentFollows() async throws {
        let (webView, window) = await open(Self.playing("""
        <x-player id='first'></x-player><a href='/next'><x-player id='second'></x-player></a>
        <x-card id='card'><x-player id='slotted'></x-player></x-card><div id='more'></div>
        <script>
        window.player = (host) => {
          host.attachShadow({ mode: 'open' }).innerHTML = "<video playsinline style='display:block;width:640px;height:170px'></video>";
          return host.shadowRoot.firstChild;
        };
        addEventListener('load', () => {
          document.getElementById('card').attachShadow({ mode: 'open' }).innerHTML = "<a href='/next'><slot></slot></a>";
          window.first = player(document.getElementById('first')); window.second = player(document.getElementById('second'));
          window.slotted = player(document.getElementById('slotted'));
          start(first);
        });
        </script>
        """))
        defer { close(webView, window) }
        func page(_ source: String) async throws {
            _ = try await webView.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
        }
        func looked() async throws {
            for _ in 0..<80 where followed(in: webView) == nil {
                try await script("window.__zigzagVideos.look(); window.__zigzagVideos.report(); return true", in: webView)
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        try await looked()
        #expect(followed(in: webView)?.index == 0)
        // Another component comes and plays as the first stops: heard of with no look asked for.
        try await page("first.pause(); window.third = player(document.getElementById('more')); start(third); return true")
        let moved = try await videos(in: webView) { $0.count == 4 && $0[3].isPlaying }
        #expect(moved.map(\.isPlaying) == [false, false, false, true])
        #expect(moved.map(\.isInLink) == [false, true, true, false])
        // One in a link plays with its sound on: the page's own preview, which stays.
        try await page("third.pause(); start(second); return true")
        let preview = try await videos(in: webView) { $0.count == 4 && $0[1].isPlaying }
        #expect(preview.map(\.isPlaying) == [false, true, false, false])
        #expect(followed(in: webView) == nil)
    }

    /// A clip with no sound track, left unmuted, plays on a page whose player is a web component: the page is searched
    /// for the video that's heard all the same (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await canvasDraws() })
    func aSilentClipDoesntKeepAWebComponentsVideoFromFollowing() async throws {
        let (webView, window) = await open(Self.playing("""
        <video data-autoplay data-silent loop playsinline style='width:640px;height:360px'></video><x-player id='player'></x-player>
        """))
        defer { close(webView, window) }
        let clip = try await playingVideos(1, in: webView)
        #expect(clip.map(\.isPlaying) == [true] && clip.map(\.isMuted) == [false] && clip.map(\.hasAudio) == [false])
        _ = try await webView.callAsyncJavaScript("""
            const root = document.getElementById('player').attachShadow({ mode: 'open' });
            root.innerHTML = "<video playsinline style='display:block;width:640px;height:240px'></video>";
            start(root.firstChild); return true
            """, arguments: [:], in: nil, contentWorld: .page)
        PageVideos.shared.look(in: webView)
        let found = try await videos(in: webView) { _ in followed(in: webView) != nil }
        #expect(found.count == 2)
        #expect(followed(in: webView)?.index == 1)
    }
}

/// A sound track of pure silence for a test page's stream: `voiced(stream)` gives the stream one, so its video has
/// sound as WebKit counts it and nothing is ever heard.
enum SilentSound {
    static let script = """
    const __quiet = (() => { const ac = new AudioContext(), out = ac.createMediaStreamDestination(), tone = ac.createOscillator(), level = ac.createGain();
      level.gain.value = 0; tone.connect(level); level.connect(out); tone.start(); return out.stream.getAudioTracks()[0]; })();
    const voiced = (stream) => { stream.addTrack(__quiet.clone()); return stream; };
    """
}
