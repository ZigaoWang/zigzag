import Foundation
import WebKit

/// Every frame says which videos it has and how they're playing, in Zigzag's own script world (the page can't see
/// it): as a video starts, stops or changes size, as its sound or an audio's starts or stops, and as the page scrolls
/// while one plays. A page with no video or sound never says anything. While its tab is in the mini player, the frame with its video reports four times a second
/// while a video plays and the page is seen, so the card follows the video and its time. The mini player plays, pauses and seeks through the same script.
final class PageVideos: NSObject, WKScriptMessageHandler {
    static let shared = PageVideos()
    static let messageName = "zigzagVideo"

    static let script = WKUserScript(source: """
    (() => {
      if (window.__zigzagVideos) return;
      const id = Math.random().toString(36).slice(2);
      const main = window === window.top;
      const post = (m) => { try { window.webkit.messageHandlers.\(messageName).postMessage(m); } catch (e) {} };
      let list = [], last = '[]', timer = 0, ticking = 0, watching = false, saved = null;
      // Open shadow roots with a video in them (a web component's player), found by `look`.
      let roots = [];
      const trees = () => { roots = roots.filter((r) => r.isConnected); return [document, ...roots]; };
      // The web component an element is inside, and the next element out from one as the page draws it.
      const host = (e) => { const r = e.getRootNode(); return r instanceof ShadowRoot ? r.host : null; };
      const outer = (e) => e.assignedSlot || e.parentElement || host(e);
      const inLink = (e) => { for (; e; e = outer(e)) if (e.matches('a[href]')) return true; return false; };
      // The videos you started or changed the sound of yourself: one that plays or changes volume within a second of
      // your own press on it, or a key while it's in view (not typing in a field). A press elsewhere on the page, a
      // finger scrolling a feed or a click through a link to another page doesn't start the video that plays next.
      const started = new WeakMap();
      const sourceOf = v => {
        const src = v.currentSrc;
        return src && src.length <= 8192 && /^https?:[/][/]/.test(src) ? src : null;
      };
      let pressed = null;
      const press = (e) => {
        if (!e.isTrusted) return;
        const t = e.target;
        if (e.type === 'keydown' && t && (t.isContentEditable || (t.closest && t.closest('input, textarea, select, [contenteditable]')))) return;
        if (t && t.closest && t.closest('a[href]')) return;
        pressed = { at: performance.now(), key: e.type === 'keydown', x: e.clientX, y: e.clientY };
      };
      addEventListener('pointerdown', press, true);
      addEventListener('keydown', press, true);
      const noteStart = (v) => {
        // Skip the layout read on repeat plays and volume changes once the press counted (#1019).
        if (!pressed || performance.now() - pressed.at >= 1000 || (started.has(v) && started.get(v) === sourceOf(v))) return;
        const r = v.getBoundingClientRect();
        const hit = pressed.key ? r.bottom > 0 && r.top < innerHeight && r.right > 0 && r.left < innerWidth
          : pressed.x >= r.left - 24 && pressed.x <= r.right + 24 && pressed.y >= r.top - 24 && pressed.y <= r.bottom + 24;
        if (hit) started.set(v, sourceOf(v));
      };
      const engage = (e) => { if (e.target && e.target.tagName === 'VIDEO') noteStart(e.target); };
      // When each video began playing with its sound on, in ms since 1970; gone once it pauses or goes quiet.
      const heard = new WeakMap();
      const hearing = (v, audible) => {
        if (audible && v.readyState >= 2) { if (!heard.has(v)) heard.set(v, Date.now()); }
        else heard.delete(v);
        return heard.get(v) || 0;
      };
      // Whether it has a sound track: a file's or a stream's (`audioTracks`), else what it has decoded.
      const voiced = (v) => {
        try { return (v.audioTracks && v.audioTracks.length > 0) || v.webkitAudioDecodedByteCount > 0 || !!v.mozHasAudio; } catch (e) { return false; }
      };
      // Playback changes schedule a report. Between reports a scroll only needs to know
      // whether there was a playing video to reposition, even if the feed just removed it.
      let hasPlayingVideo = false, away = false;
      const describe = (media, players) => {
        // Only the document's own media count for sound. WebKit handles shadow roots.
        const direct = [];
        let sound = false;
        for (const m of media) {
          if (m.localName === 'video') direct.push(m);
          else if (!sound && loud(m)) sound = true;
        }
        list = trees().flatMap((r) => r === document
          ? direct
          : players?.get(r) ?? Array.from(r.querySelectorAll('video')));
        // Sample playback once per clip for sound, player selection and the card (#1019).
        const all = list.map((v, i) => {
          const active = !v.paused && !v.ended;
          const audible = loud(v, active);
          if (i < direct.length && audible) sound = true;
          return { v, i, active, a: hearing(v, audible) };
        });
        // A feed may keep hundreds: told of are the first 12, up to 12 that play, heard ones first, and the card's.
        const playing = all.filter((x) => x.active).sort((x, y) => !!y.a - !!x.a).slice(0, 12);
        hasPlayingVideo = playing.length > 0;
        if (checkpoint && (list.length !== 1 || list[0] !== checkpoint.video)) clearPlace();
        const videos = all.filter((x) => x.i < 12 || playing.includes(x) || (isolated && isolated.target === x.v)).map(({ v, i, a, active }) => {
          const r = v.getBoundingClientRect();
          return { i, x: r.left, y: r.top, w: r.width, h: r.height, vw: v.videoWidth, vh: v.videoHeight,
                   playing: active && v.readyState >= 2, ended: v.ended, muted: v.muted || v.volume === 0,
                   loop: v.loop, autoplay: v.autoplay, controls: v.controls, user: started.has(v), a, au: voiced(v), link: inLink(v), nopip: !!v.disablePictureInPicture, drm: !!(v.mediaKeys || v.webkitKeys), fit: getComputedStyle(v).objectFit || 'contain',
                   t: v.currentTime || 0, d: isFinite(v.duration) ? v.duration : -1 };
        });
        return { videos, sound };
      };
      // A video or audio on the page playing with its sound on.
      const loud = (m, active = !m.paused && !m.ended) => active && !m.muted && m.volume > 0;
      // The watch's ticks run only while a video plays on a page that's seen: paused or out of sight, events say it all.
      const tick = () => {
        const on = !away && watching && document.visibilityState === 'visible' && hasPlayingVideo;
        if (on === (ticking !== 0)) return;
        clearInterval(ticking);
        ticking = on ? setInterval(() => report(true), 250) : 0;
      };
      // A feed can pause several players and then insert the next. Look once before the
      // next report, even if a mini player tick comes before the pause timer (#1019).
      let checkPlayers = false;
      // Discovery and the report it triggers run in the same turn. Read even a long feed just once.
      const readMedia = () => Array.from(document.querySelectorAll('video, audio'));
      const report = (always, media, players) => {
        if (away) return;
        media ??= readMedia();
        if (checkPlayers) {
          checkPlayers = false;
          players = new Map();
          findPlayers(media, players);
        }
        const { videos, sound } = describe(media, players);
        tick();
        const pip = !!document.pictureInPictureElement || list.some((v) => v.webkitPresentationMode === 'picture-in-picture');
        const fs = !!(document.fullscreenElement || document.webkitFullscreenElement);
        // Nothing to say on a page with no video or sound, however it resizes.
        const key = videos.length === 0 && !pip && !fs && !sound ? '[]'
          : JSON.stringify(videos.map((v) => [v.i, v.x | 0, v.y | 0, v.w | 0, v.h | 0, v.vw, v.vh, v.playing, v.ended, v.muted, v.user, v.au])) + pip + fs + sound + innerWidth + 'x' + innerHeight;
        if (!always && key === last) return;
        last = key;
        post({ id, main, vw: innerWidth, vh: innerHeight, videos, pip, fs, sound });
      };
      // While the mini player watches, every change reaches it: its card shows the time, which the page's key leaves out.
      const soon = (event) => {
        if (away) return;
        // Protect clicks before the first report without scanning the feed on play.
        if (event?.type === 'play' && event.isTrusted && event.target.localName === 'video' && !list.length && last !== null) {
          last = null; // Report even an empty list if the player disappears before the timer fires.
          post({ id, startingVideo: true });
        }
        if (!timer) timer = setTimeout(() => { timer = 0; report(watching); }, 150);
      };
      const sought = () => { if (watching) soon(); };
      const listen = (root) => {
        root.addEventListener('play', engage, true);
        root.addEventListener('volumechange', engage, true);
        for (const kind of ['play', 'playing', 'pause', 'ended', 'emptied', 'loadedmetadata', 'resize', 'volumechange',
                            'enterpictureinpicture', 'leavepictureinpicture', 'webkitpresentationmodechanged']) {
          root.addEventListener(kind, soon, true);
        }
        // A seek or a new length while paused, which no tick would catch now.
        for (const kind of ['seeked', 'durationchange']) root.addEventListener(kind, sought, true);
        if (main) {
          root.addEventListener('timeupdate', savePlace, true);
          for (const kind of ['pause', 'ended', 'emptied', 'seeking', 'loadstart']) root.addEventListener(kind, forgetPlace, true);
        }
      };
      listen(document);
      // A video's events never leave its shadow root. The page is searched for such roots when it's heard and nothing
      // known in it is, and as a video in one stops: the next may be in a new one.
      const findShadowVideos = (players) => {
        const found = [];
        const search = (root) => root.querySelectorAll('*').forEach((e) => {
          const shadow = e.shadowRoot;
          if (!shadow) return;
          if (!players.has(shadow)) {
            const videos = Array.from(shadow.querySelectorAll('video'));
            if (videos.length) {
              players.set(shadow, videos);
              found.push(shadow);
            }
          }
          search(shadow);
        });
        search(document);
        return found;
      };
      const findPlayers = (media, players) => {
        // A clip with no sound track, left unmuted, isn't what's heard.
        const audible = (m) => loud(m) && (m.localName === 'audio' || voiced(m));
        // Keep each root's videos only for this report. A feed can replace them before the next one.
        for (const root of trees()) {
          const items = root === document ? media : Array.from(root.querySelectorAll('video, audio'));
          if (root !== document) players.set(root, items.filter((m) => m.localName === 'video'));
          if (items.some(audible)) return false;
        }
        const found = findShadowVideos(players);
        for (const root of found) {
          roots.push(root);
          listen(root);
          root.addEventListener('pause', stopped, true);
          root.addEventListener('seeking', chapterSeek, true);
          players.get(root).forEach((v) => { if (!v.paused) noteStart(v); });
        }
        return found.length > 0;
      };
      // A component's seek never reaches the window. Reuse the listener when a feed reattaches the same player.
      const chapterSeek = e => {
        // A player can be several frames deep. Stop at the first cross-origin boundary.
        let page = window;
        while (page !== top) {
          const frame = page.frameElement;
          if (!frame?.isConnected) return;
          const host = frame.ownerDocument.defaultView;
          if (!host || host === page) return;
          page = host;
        }
        page.__zigzagSteps?.step?.sought?.(e);
      };
      if (!main && window.frameElement) document.addEventListener('seeking', chapterSeek, true);
      const stopped = (e) => { if (heard.has(e.target)) checkPlayers = true; };
      addEventListener('scroll', () => { if (hasPlayingVideo) soon(); }, { capture: true, passive: true });
      addEventListener('resize', soon);
      document.addEventListener('visibilitychange', () => { if (watching) report(true); });
      document.addEventListener('fullscreenchange', soon);
      document.addEventListener('webkitfullscreenchange', soon);
      // The page cache keeps this script alive. Never put a departed frame back in the
      // player with an old timer, and take a fresh reading when Back brings it back.
      addEventListener('pagehide', (event) => {
        if (!event.isTrusted) return;
        away = true;
        checkpoint = null;
        clearTimeout(timer);
        timer = 0;
        tick();
        last = '[]';
        post({ id, main, vw: innerWidth, vh: innerHeight, videos: [], gone: true });
      });
      addEventListener('pageshow', (event) => {
        if (!event.isTrusted || !away) return;
        away = false;
        report(watching);
      });
      const finite = (v) => v && isFinite(v.duration);
      const mark = 'data-zigzag-mini';
      const css = `:not([${mark}]) { visibility: hidden !important; }
        [${mark}]::before, [${mark}]::after { visibility: hidden !important; }
        [${mark}="path"] { background: #000 !important; color: transparent !important; border-color: transparent !important;
          box-shadow: none !important; outline: none !important; text-shadow: none !important; scrollbar-width: none !important; }
        [${mark}="video"]::-webkit-media-controls { display: none !important; }`;
      let isolated = null;
      const unisolate = () => {
        if (!isolated) return false;
        for (const [e, before] of isolated.marked) { if (before === null) e.removeAttribute(mark); else e.setAttribute(mark, before); }
        isolated.styles.forEach((s) => s.remove());
        // Restores the controls attribute in its original position, reinserting the attributes after it.
        const c = isolated.controls;
        if (c && !c.attr.ownerElement && !c.target.hasAttribute('controls')) {
          c.target.setAttributeNode(c.attr);
          for (const a of c.after) if (a.ownerElement === c.target) { c.target.removeAttributeNode(a); c.target.setAttributeNode(a); }
        }
        isolated = null;
        return true;
      };
      const alone = (target) => {
        if (!target) return false;
        // Still alone where it was: nothing to do. Moved (a player laid out again elsewhere), it's done afresh.
        let whole = isolated && isolated.target === target && target.getAttribute(mark) === 'video';
        for (let e = outer(target); whole && e; e = outer(e)) whole = e.getAttribute(mark) === 'path';
        if (whole && target.isConnected) return true;
        unisolate();
        const marked = [], styles = [];
        // Native controls would show over the card when paused, and no style reaches WebKit's newer ones, so they're
        // off while in the card (#230). Not when a src follows them, since restoring that would reload the video.
        let controls = null;
        const attr = target.localName === 'video' ? target.getAttributeNode('controls') : null;
        if (attr) {
          const all = Array.from(target.attributes);
          const after = all.slice(all.indexOf(attr) + 1);
          if (!after.some((a) => a.name === 'src')) { controls = { target, attr, after }; target.removeAttributeNode(attr); }
        }
        const put = (e, value) => { marked.push([e, e.getAttribute(mark)]); e.setAttribute(mark, value); };
        // The page's style never reaches into a shadow root: each one it's in has its own.
        const crossed = new Set([document]);
        const cross = (e) => { const r = e.getRootNode(); if (r instanceof ShadowRoot) crossed.add(r); };
        put(target, 'video');
        cross(target);
        for (let e = outer(target); e; e = outer(e)) { put(e, 'path'); cross(e); }
        for (const root of crossed) {
          const style = document.createElement('style');
          style.setAttribute(mark, 'style');
          style.textContent = css;
          (root === document ? document.documentElement : root).appendChild(style);
          styles.push(style);
        }
        isolated = { target, marked, styles, controls };
        return true;
      };
      // Only keep a place for a single video the user started. Never rescan a feed
      // or wake the mini player on timeupdate. The page and source stay in memory.
      let checkpoint = null;
      const clearPlace = () => {
        if (checkpoint) post({ id, place: false });
        checkpoint = null;
      };
      const eligible = v => !v.loop && !v.srcObject && !v.mediaKeys && !v.webkitKeys &&
        Number.isFinite(v.duration) && v.duration > 0 && /^https?:[/][/]/.test(v.currentSrc);
      function savePlace({ target: v }) {
        if (away || list.length !== 1 || list[0] !== v || !started.has(v)) return;
        const now = performance.now();
        if (checkpoint && now - checkpoint.at < 5000) return;
        if (v.paused || v.ended || v.seeking || !eligible(v) || v.currentTime < 5 ||
            v.duration - v.currentTime < 5 || started.get(v) !== v.currentSrc ||
            location.href.length > 8192 || !/^https?:[/][/]/.test(location.href)) return clearPlace();
        checkpoint = { at: now, video: v };
        post({ id, place: true, page: location.href, source: v.currentSrc, time: v.currentTime, duration: v.duration });
      }
      function forgetPlace(e) {
        if (checkpoint?.video === e.target) clearPlace();
      }
      window.__zigzagVideos = {
        // Only the player already present when the automatic reload finishes.
        restorePlace(page, source, time, duration, waitingFor = null) {
          if (!main || away || pressed || location.href !== page) return;
          // A paused component on the reloaded page hasn't been discovered through sound yet.
          const videos = document.querySelectorAll('video');
          if (videos.length > 1) return;
          const players = new Map();
          findShadowVideos(players);
          let v = videos[0];
          for (const clips of players.values()) {
            if (v || clips.length !== 1) return;
            v = clips[0];
          }
          if (waitingFor && waitingFor !== v) return;
          // The document can finish before the movie duration is known. Listen
          // once on this exact player, then recheck the page and any user input.
          if (!waitingFor && v?.readyState === 0 && v.paused && v.currentSrc === source) {
            const until = performance.now() + 5000;
            const ready = () => {
              if (performance.now() < until) this.restorePlace(page, source, time, duration, v);
            };
            v.addEventListener('loadedmetadata', ready, {once: true});
            setTimeout(() => v.removeEventListener('loadedmetadata', ready), 5000);
            return;
          }
          if (!v || !v.paused || !eligible(v) || v.currentSrc !== source || v.duration !== duration || v.seeking ||
              v.currentTime !== 0 || v.ended || v.readyState < 1) return;
          try { v.currentTime = time; } catch {}
        },
        report: (onlyIfVideo = false) => {
          if (onlyIfVideo && !trees().some(root => root.querySelector('video'))) return false;
          report(true);
          return true;
        },
        look: () => {
          const media = readMedia(), players = new Map();
          if (!findPlayers(media, players)) return false;
          checkPlayers = false;
          report(false, media, players);
          return true;
        },
        watch: (on) => { watching = on; if (on) report(true); else tick(); return true; },
        toggle: (i) => {
          const v = list[i];
          if (!v) return null;
          if (v.paused || v.ended) { v.play().catch(() => {}); } else { v.pause(); }
          return true;
        },
        pause: (i) => { if (list[i]) list[i].pause(); return true; },
        seek: (i, by) => { const v = list[i]; if (finite(v)) v.currentTime = Math.max(0, Math.min(v.duration, v.currentTime + by)); return true; },
        seekTo: (i, f) => { const v = list[i]; if (finite(v)) v.currentTime = Math.max(0, Math.min(1, f)) * v.duration; return true; },
        // Into view if it's partly out of it (you scrolled on to the comments), where you were kept for coming back.
        reveal: (i) => {
          const v = list[i];
          if (!v) return false;
          const r = v.getBoundingClientRect();
          if (r.top >= 0 && r.left >= 0 && r.bottom <= innerHeight && r.right <= innerWidth) return false;
          // Bigger than the window, no scroll shows it whole: left where it is.
          if (r.height > innerHeight || r.width > innerWidth) return false;
          const spots = [];
          for (let e = outer(v); e; e = outer(e)) {
            if (e.scrollHeight <= e.clientHeight && e.scrollWidth <= e.clientWidth) continue;
            // A snapping feed would land on another clip: left where it is.
            if ((getComputedStyle(e).scrollSnapType || 'none') !== 'none') return false;
            spots.push([e, e.scrollLeft, e.scrollTop]);
          }
          saved = { x: scrollX, y: scrollY, spots };
          v.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
          report(true);
          return true;
        },
        restore: () => {
          if (!saved) return false;
          for (const [e, x, y] of saved.spots) { e.scrollLeft = x; e.scrollTop = y; }
          scrollTo(saved.x, saved.y);
          saved = null;
          return true;
        },
        // Only the video shows while it's in the mini player: everything else on the page (the site's own player
        // controls, its title and end cards, the article around it) is made invisible, without moving or resizing
        // anything, so the page never reflows. The video and the elements it sits in stay, the latter on black.
        // Called as often as the page reports; the same video again changes nothing.
        isolate: (i) => alone(list[i]),
        // A frame's video: the frame itself is what stays, found by where its content starts. A video's own controls
        // (its controls attribute) are hidden by the style too: the card has its own.
        isolateFrame: (x, y) => alone(Array.from(document.querySelectorAll('iframe')).find((f) => {
          const r = f.getBoundingClientRect();
          return Math.abs(r.left + f.clientLeft - x) <= 2 && Math.abs(r.top + f.clientTop - y) <= 2;
        })),
        // Everything exactly as it was: no marks, no style.
        unisolate: () => unisolate(),
        isolated: () => !!isolated,
        // The page's frames as it lays them out, so a frame's videos can be placed in it.
        frames: () => Array.from(document.querySelectorAll('iframe')).map((f) => {
          const r = f.getBoundingClientRect();
          let host = '', path = '';
          try { const u = new URL(f.src, location.href); host = u.host; path = u.pathname; } catch (e) {}
          return [r.left + f.clientLeft, r.top + f.clientTop, f.clientWidth, f.clientHeight, host, path];
        }),
      };
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient)

    /// What one frame last said.
    struct Frame {
        let id: String
        var info: WKFrameInfo
        var isMain: Bool
        /// Its viewport, in CSS pixels.
        var viewport: CGSize
        var videos: [PageVideo]
        var pictureInPicture: Bool
        var fullScreen: Bool
        /// A video or audio in it plays with its sound on.
        var playsSound: Bool
    }

    struct PlaybackPlace {
        let page: String
        let source: String
        let time: Double
        let duration: Double

        @MainActor func restore(in webView: WKWebView) {
            guard webView.url?.absoluteString == page else { return }
            webView.runOwnScript("window.__zigzagVideos?.restorePlace(page, source, time, duration)",
                                 asFunction: true, arguments: ["page": page, "source": source, "time": time, "duration": duration])
        }
    }

    func playbackPlace(in webView: WKWebView) -> PlaybackPlace? {
        guard let place = entries.object(forKey: webView)?.place, place.page == webView.url?.absoluteString else { return nil }
        return place
    }

    private final class Entry {
        var place: PlaybackPlace?
        var mainID: String?
        var frames: [String: Frame] = [:]
        var startingVideoFrames: Set<String> = []
        /// When it last said anything.
        var reportedAt: Date?
        /// Whether a video here was last said to be in Picture in Picture, for enter/exit transitions.
        var pictureInPicture = false
    }
    // A report updates only its own page, even with many video tabs open.
    private let entries = NSMapTable<WKWebView, Entry>(keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)
    /// A page said something new about its videos.
    let reported = Signal<WKWebView>()

    /// When the page last said anything about its videos; nil if it never has.
    func reportedAt(in webView: WKWebView) -> Date? {
        entries.object(forKey: webView)?.reportedAt
    }

    /// WebKit can block input for seconds reading a video surface, even on a paused player (#1019).
    /// Use the frames we already know about without asking the page during a click.
    func avoidsSnapshot(in webView: WKWebView) -> Bool {
        guard let entry = entries.object(forKey: webView) else { return false }
        if !entry.startingVideoFrames.isEmpty { return true }
        let played = FramePacing.played(webView)
        return entry.frames.values.contains { frame in
            played ? !frame.videos.isEmpty : frame.videos.contains { $0.isPlaying }
        }
    }

    func frames(in webView: WKWebView) -> [Frame] {
        guard let entry = entries.object(forKey: webView) else { return [] }
        return Array(entry.frames.values)
    }

    /// A video playing in this page that the card goes on with (`MiniPlayerLayout.carriesOn`), and the frame it's in.
    /// `any`: any video playing a picture.
    func playing(in webView: WKWebView, any: Bool = false) -> (frame: Frame, video: PageVideo)? {
        let all = frames(in: webView)
        return MiniPlayerLayout.best(in: all.map { ($0.viewport, $0.videos) }, by: any ? MiniPlayerLayout.plays(_:in:) : MiniPlayerLayout.carriesOn)
            .map { (frame: all[$0.frame], video: $0.video) }
    }

    /// The video leaving this page takes along, by `MiniPlayerLayout.followed`.
    func followed(in webView: WKWebView, leavingPage: Bool, anywhere: Bool = false) -> (frame: Frame, video: PageVideo)? {
        #if DEBUG
        // A test copy with ZIGZAG_MINI_ANY=1, whose pages are all muted: any playing video follows, to see the card.
        if ProcessInfo.processInfo.environment["ZIGZAG_MINI_ANY"] == "1" { return leavingPage ? nil : playing(in: webView, any: true) }
        #endif
        let all = frames(in: webView)
        return MiniPlayerLayout.followed(in: all.map { ($0.viewport, $0.videos) }, leavingPage: leavingPage, presentingItself: isPresentingItself(webView),
                                       anywhere: anywhere)
            .map { (frame: all[$0.frame], video: $0.video) }
    }

    /// A video or audio in one of the page's frames plays with its sound on.
    func playsSound(in webView: WKWebView) -> Bool {
        frames(in: webView).contains(where: \.playsSound)
    }

    /// The page floats a video in Picture in Picture, by WebKit's own or the page's script.
    func isFloating(_ webView: WKWebView) -> Bool {
        webView.isPictureInPictureActive || frames(in: webView).contains { $0.pictureInPicture }
    }

    /// The page shows a video in full screen itself.
    func isFullScreen(_ webView: WKWebView) -> Bool {
        webView.fullscreenState != .notInFullscreen || frames(in: webView).contains { $0.fullScreen }
    }

    /// The page floats a video in Picture in Picture, or shows one in full screen, itself.
    func isPresentingItself(_ webView: WKWebView) -> Bool {
        isFloating(webView) || isFullScreen(webView)
    }

    /// WebKit hears the page: with no video known in it that has sound playing, its frames look for one inside web
    /// components, whose events never reach their document.
    func look(in webView: WKWebView) {
        guard !frames(in: webView).contains(where: { $0.videos.contains { $0.isPlaying && !$0.isMuted && $0.hasAudio } }) else { return }
        let source = "window.__zigzagVideos?.look()"
        webView.runOwnScript(source)
        for frame in CaptureSound.shared.playingFrames(in: webView) { webView.runOwnScript(source, in: frame) }
    }

    /// A closed page or a process that stopped may never say its frames are gone.
    func forget(_ webView: WKWebView) {
        guard entries.object(forKey: webView) != nil else { return }
        entries.removeObject(forKey: webView)
        reported.send(webView)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let webView = message.webView, let body = message.body as? [String: Any],
              let id = body["id"] as? String else { return }
        let isMain = message.frameInfo.isMainFrame
        if let save = body["place"] as? Bool {
            guard isMain, let entry = entries.object(forKey: webView), id == entry.mainID else { return }
            entry.place = nil
            if save, let page = body["page"] as? String, page.utf8.count <= 8192, page == webView.url?.absoluteString,
               let source = body["source"] as? String, source.utf8.count <= 8192,
               let time = body["time"] as? Double, let duration = body["duration"] as? Double,
               duration.isFinite, time >= 5, duration - time >= 5 {
                entry.place = PlaybackPlace(page: page, source: source, time: time, duration: duration)
            }
            return
        }
        let entry: Entry
        if let existing = entries.object(forKey: webView) {
            entry = existing
        } else {
            entry = Entry()
            entries.setObject(entry, forKey: webView)
        }
        if body["startingVideo"] as? Bool == true {
            entry.startingVideoFrames.insert(id)
            return
        }
        entry.startingVideoFrames.remove(id)
        if isMain {
            if entry.mainID != id || body["gone"] as? Bool == true { entry.place = nil }
            entry.mainID = body["gone"] as? Bool == true ? nil : id
        }
        if body["gone"] as? Bool == true {
            // A page going away takes its frames with it.
            if isMain {
                entry.frames.removeAll()
                entry.startingVideoFrames.removeAll()
            } else { entry.frames[id] = nil }
        } else {
            let videos = (body["videos"] as? [Any] ?? []).compactMap(PageVideo.init)
            func number(_ key: String) -> CGFloat { CGFloat((body[key] as? NSNumber)?.doubleValue ?? 0) }
            entry.frames[id] = Frame(id: id, info: message.frameInfo, isMain: isMain, viewport: CGSize(width: number("vw"), height: number("vh")),
                                     videos: videos, pictureInPicture: body["pip"] as? Bool ?? false, fullScreen: body["fs"] as? Bool ?? false,
                                     playsSound: body["sound"] as? Bool ?? false)
        }
        // Many ad frames come and go; the newest few dozen are plenty.
        if entry.frames.count > 32, let drop = entry.frames.values.first(where: { !$0.isMain && $0.videos.isEmpty && !$0.playsSound }) { entry.frames[drop.id] = nil }
        entry.reportedAt = Date()
        let inPictureInPicture = entry.frames.values.contains { $0.pictureInPicture } || (isMain && body["pip"] as? Bool == true)
        if inPictureInPicture != entry.pictureInPicture {
            entry.pictureInPicture = inPictureInPicture
            DebugRecording.record(inPictureInPicture ? .pictureInPictureEntered : .pictureInPictureExited,
                                 site: webView.url?.host(), isPrivate: !webView.configuration.websiteDataStore.isPersistent)
        }
        // A video gone into Picture in Picture, by the page's own button or WebKit's: its window floats (#210).
        if body["pip"] as? Bool == true { PictureInPicture.floatSoon() }
        reported.send(webView)
    }

    // MARK: Commands

    /// Runs one of the script's commands in the frame (nil: the page itself, whether or not it has said anything),
    /// with its arguments in order.
    @discardableResult
    func run(_ command: String, _ arguments: [(String, Any)] = [], in frame: Frame?, of webView: WKWebView) async -> Any? {
        let names = arguments.map(\.0).joined(separator: ", ")
        let source = "return window.__zigzagVideos ? window.__zigzagVideos.\(command)(\(names)) : null;"
        let values = Dictionary(arguments, uniquingKeysWith: { a, _ in a })
        return try? await webView.callAsyncJavaScript(source, arguments: values, in: frame?.info, contentWorld: .defaultClient)
    }

    /// Where a frame's viewport starts in the page, in CSS pixels: none for the page itself.
    func origin(of frame: Frame, in webView: WKWebView) async -> CGPoint? {
        if frame.isMain { return .zero }
        // The page itself is asked, whether or not it has said anything (it may have no video of its own).
        guard let list = try? await webView.runOwnScript("return window.__zigzagVideos ? window.__zigzagVideos.frames() : [];", asFunction: true,
                                                               world: .defaultClient) as? [[Any]] else { return nil }
        return Self.origin(of: frame, among: list)
    }

    private static func origin(of frame: Frame, among list: [[Any]]) -> CGPoint? {
        let frames = list.compactMap { item -> (rect: CGRect, host: String, path: String)? in
            guard item.count >= 5 else { return nil }
            let n = item.prefix(4).map { ($0 as? NSNumber)?.doubleValue ?? 0 }
            return (CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), item[4] as? String ?? "", item.count > 5 ? item[5] as? String ?? "" : "")
        }
        return MiniPlayerLayout.frameOrigin(viewport: frame.viewport, host: frame.info.securityOrigin.host, path: frame.info.request.url?.path ?? "",
                                            among: frames)
    }
}

/// A page's own previous and next, as it sets them through the Media Session API
/// (`navigator.mediaSession.setActionHandler('previoustrack' / 'nexttrack')`), for the mini player's Previous and
/// Next buttons, as Safari's and Chrome's picture in picture windows offer them (#565). WebKit keeps a page's handlers
/// where no other world can read them, so a script in the page's own world notes them as the page sets them and runs
/// them when asked; the page's calls go through unchanged. Each frame has its own.
final class MediaSessionActions: NSObject, WKScriptMessageHandler {
    static let shared = MediaSessionActions()
    nonisolated static let messageName = PageBridgeName.random()

    enum Action: String, CaseIterable, Sendable {
        case previous = "previoustrack"
        case next = "nexttrack"
    }

    /// A frame of the page set or took away one of the two.
    let changed = Signal<WKWebView>()

    static let script = WKUserScript(source: """
    (() => {
      const calls = \(PageCalls.runtime);
      if (calls.find('mediaSession') || typeof MediaSession === 'undefined' || !MediaSession.prototype.setActionHandler) return;
      const watched = ['previoustrack', 'nexttrack'];
      const handlers = new Map();
      const apply = Reflect.apply;
      const tell = () => { try { window.webkit.messageHandlers.\(messageName).postMessage(true); } catch (e) {} };
      MediaSession.prototype.setActionHandler = new Proxy(MediaSession.prototype.setActionHandler, {
        apply(target, self, args) {
          const result = apply(target, self, args);
          const action = args[0], handler = args[1];
          if (watched.includes(action)) {
            const had = handlers.has(action);
            if (typeof handler === 'function') handlers.set(action, handler); else handlers.delete(action);
            if (had !== handlers.has(action)) tell();
          }
          return result;
        }
      });
      calls.offer('mediaSession', Object.freeze({
        actions: () => watched.filter((a) => handlers.has(a)),
        run: (action) => {
          const handler = handlers.get(action);
          if (!handler) return false;
          try { apply(handler, undefined, [{ action }]); } catch (e) {}
          return true;
        },
      }));
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

    static func attach(to controller: WKUserContentController) {
        controller.addUserScript(script)
        controller.add(shared, contentWorld: .page, name: messageName)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let webView = message.webView else { return }
        changed.send(webView)
    }

    /// Which of the two the frame (nil: the page itself) has now. Asked without a user gesture: it reaches page code.
    func actions(in frame: WKFrameInfo?, of webView: WKWebView) async -> Set<Action> {
        let source = "const s = \(PageCalls.find("mediaSession")); return s ? s.actions() : [];"
        let list = (try? await webView.runOwnScript(source, asFunction: true, in: frame, world: .page)) as? [Any] ?? []
        return Set(list.compactMap { ($0 as? String).flatMap(Action.init(rawValue:)) })
    }

    /// Runs the page's own handler, as a press of yours: it may start the next video. Returns whether it had one.
    @discardableResult
    func run(_ action: Action, in frame: WKFrameInfo?, of webView: WKWebView) async -> Bool {
        let source = "const s = \(PageCalls.find("mediaSession")); return s ? s.run(action) : false;"
        let result = try? await webView.callAsyncJavaScript(source, arguments: ["action": action.rawValue], in: frame, contentWorld: .page)
        return result as? Bool ?? false
    }
}

/// Whether a tab plays sound, from what WebKit says (`_isPlayingAudio`) and whether a video or audio on the page plays
/// with its sound on. WebKit goes on saying a page plays sound once a video or audio whose sound goes through Web Audio
/// is paused (TikTok's player), for as long as the page keeps its audio context running. So a sound that started with
/// a video or audio playing is over once none plays, after `hold`; a sound that started without one (Web Audio, an
/// audio element not on the page) lasts as long as WebKit says.
nonisolated struct PageSound: Equatable {
    /// How long none plays before the sound counts as over.
    static let hold: TimeInterval = 1.5
    /// How long after WebKit starts saying so a video or audio starting still counts as where the sound came from.
    static let started: TimeInterval = 2

    private(set) var webKit = false
    private var fromMedia = false
    private var since: Date?
    private var mediaStopped: Date?

    /// Takes what WebKit says now and whether a video or audio plays with sound; answers whether the tab plays sound
    /// and, while that's about to change, when to ask again.
    mutating func update(webKit: Bool, media: Bool, now: Date = Date()) -> (playing: Bool, recheck: TimeInterval?) {
        guard webKit else {
            self = PageSound()
            return (false, nil)
        }
        if !self.webKit {
            self.webKit = true
            since = now
            fromMedia = media
        }
        if media, !fromMedia, let since, now.timeIntervalSince(since) < Self.started { fromMedia = true }
        guard fromMedia, !media else {
            mediaStopped = nil
            return (true, nil)
        }
        let stopped = mediaStopped ?? now
        mediaStopped = stopped
        let quiet = now.timeIntervalSince(stopped)
        return quiet >= Self.hold ? (false, nil) : (true, Self.hold - quiet)
    }
}

/// Whether all a page plays is its own camera or microphone: an element playing its capture stream, or Web Audio fed
/// only by it (a recorder's level meter, a worklet). WebKit says such a page plays sound once a Web Audio graph runs
/// to the speakers, however silent, so it would get a Now Playing card while nothing plays. A script in each frame's
/// own world notes which streams the frame captured and what feeds each audio context, and says whether what it plays
/// is only that, something else, or nothing. A source of any other kind (a file, an oscillator, a call's remote audio,
/// a worklet fed by nothing) is something else, and so is a same-origin frame it can't look into. The row's speaker
/// keeps WebKit's word: a page playing its microphone back can still be muted there.
final class CaptureSound: NSObject, WKScriptMessageHandler {
    static let shared = CaptureSound()
    nonisolated static let messageName = PageBridgeName.random()

    /// A frame said what it plays.
    let changed = Signal<WKWebView>()
    /// WebKit refused to play what the page asked for on a press of yours.
    let refused = Signal<WKWebView>()

    /// What a frame plays, as it last said.
    nonisolated enum Heard: String {
        case nothing = ""
        case capture
        case other
    }

    private struct Entry {
        weak var webView: WKWebView?
        var frames: [String: (main: Bool, heard: Heard, info: WKFrameInfo)] = [:]
    }
    private var entries: [ObjectIdentifier: Entry] = [:]

    static let script = WKUserScript(source: """
    (() => {
      const calls = \(PageCalls.runtime);
      if (calls.find('captureSound') || typeof AudioNode === 'undefined') return;
      calls.offer('captureSound', Object.freeze({ hold: () => hold(), goOn: (withRefused) => goOn(withRefused) }));
      const apply = Reflect.apply, call = Function.prototype.call.bind(Function.prototype.call);
      const has = WeakSet.prototype.has, add = WeakSet.prototype.add, get = WeakMap.prototype.get, put = WeakMap.prototype.set;
      const then = Promise.prototype.then, push = Array.prototype.push, wait = setTimeout, listen = EventTarget.prototype.addEventListener;
      const tell = EventTarget.prototype.dispatchEvent, Made = CustomEvent;
      const query = Document.prototype.querySelectorAll, queryIn = DocumentFragment.prototype.querySelectorAll;
      const Ref = typeof WeakRef === 'function' ? WeakRef : null, deref = Ref ? Ref.prototype.deref : null;
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageName);
      const post = handler ? handler.postMessage : null;
      const id = Math.random().toString(36).slice(2);
      const kinds = ['AudioScheduledSourceNode', 'MediaElementAudioSourceNode', 'MediaStreamTrackAudioSourceNode']
        .map((n) => window[n]).filter((k) => typeof k === 'function');
      const FileSource = window.MediaElementAudioSourceNode, StreamSource = window.MediaStreamAudioSourceNode, Worklet = window.AudioWorkletNode, Processor = window.ScriptProcessorNode;
      const captured = new WeakSet(), fed = new WeakSet(), infos = new WeakMap(), seen = new WeakSet();
      const contexts = [], played = [], roots = [];
      let timer = 0, last = '';
      const keep = (list, value) => call(push, list, Ref ? new Ref(value) : value);
      // Each live one; gone ones leave the list.
      const each = (list, body) => {
        let n = 0;
        for (let i = 0; i < list.length; i++) {
          const v = Ref ? call(deref, list[i]) : list[i];
          if (!v) continue;
          list[n++] = list[i];
          body(v);
        }
        list.length = n;
      };
      // WebKit makes a new object for a track whose last one was collected, which `captured` doesn't know: a stream's
      // tracks are kept with it, and an element's stream with the element.
      const held = new WeakMap();
      const isCapture = (stream) => {
        try {
          const tracks = stream.getAudioTracks();
          if (!(tracks.length > 0 && tracks.every((t) => call(has, captured, t)))) return false;
          call(put, held, stream, stream.getTracks());
          return true;
        } catch (e) { return false; }
      };
      // A same-origin frame this script isn't in (a blank one the page reaches into) may play anything.
      const unseenFrame = () => {
        for (let i = 0; i < window.frames.length; i++) {
          try {
            const w = window.frames[i];
            if (typeof w.AudioContext !== 'function') continue;
            const asked = { name: 'captureSound' };
            call(tell, w, new w.CustomEvent('\(PageCalls.event)', { detail: asked }));
            if (asked.found === undefined) return true;
          } catch (e) {}
        }
        return false;
      };
      // Every video and audio of the frame: in its document, in a shadow root, or only played.
      const media = (body, enough) => {
        // Feeds usually start the newest clip. Still prune dead references even when
        // that clip settles the sound check. Hold and capture need the whole set.
        const tail = enough && played.length ? played[played.length - 1] : null;
        const newest = tail && Ref ? call(deref, tail) : tail;
        if (newest) body(newest);
        each(played, m => { if (m !== newest && !enough?.()) body(m); });
        if (enough?.()) return;
        const untracked = (m) => { if (!enough?.() && !call(has, seen, m)) body(m); };
        Array.prototype.forEach.call(call(query, document, 'video, audio'), untracked);
        each(roots, r => {
          if (!enough?.()) Array.prototype.forEach.call(call(queryIn, r, 'video, audio'), untracked);
        });
      };
      let hasCaptured = false;
      const heardNow = () => {
        let capture = false, other = false;
        each(contexts, (c) => {
          const info = call(get, infos, c);
          if (!info || c.state === 'closed') return;
          if (info.other) other = true;
          if (info.capture) capture = true;
          each(info.processors, (p) => { if (!call(has, fed, p)) other = true; });
        });
        const heard = (m) => {
          if (hasCaptured) call(put, held, m, m.srcObject);
          if (m.paused || m.ended || m.muted || !(m.volume > 0)) return;
          if (m.srcObject && isCapture(m.srcObject)) capture = true; else other = true;
        };
        // An audible clip we saw play already settles this, even on a long feed (#1019).
        // After capture, visit every element to keep its stream and tracks alive together.
        media(heard, () => other && !hasCaptured);
        if (capture && !other && unseenFrame()) other = true;
        return other ? 'other' : capture ? 'capture' : '';
      };
      // What plays live, a stream or Web Audio, as the tab is paused from its Now Playing card.
      const play = HTMLMediaElement.prototype.play, pause = HTMLMediaElement.prototype.pause, resume = AudioContext.prototype.resume;
      let live = [], quiet = [], files = [], refused = null;
      const start = (how, what) => { try { call(then, call(how, what), null, () => {}); } catch (e) {} };
      const hold = () => {
        files = [];
        live = [];
        quiet = [];
        refused = null;
        each(contexts, (c) => {
          if (c.state !== 'running') return;
          const info = call(get, infos, c);
          let own = !info || info.live;
          if (info) each(info.processors, (p) => { if (!call(has, fed, p)) own = true; });
          // One that only carries a file's sound goes on with the file.
          call(push, own ? live : quiet, () => start(resume, c));
        });
        media((m) => {
          if (m.ended) return;
          if (typeof MediaStream !== 'undefined' && m.srcObject instanceof MediaStream) {
            if (!m.paused) call(push, live, () => start(play, m));
          } else if (!m.muted && m.volume > 0) {
            // WebKit may already have suspended the song. An idle player that never played doesn't count.
            if (!m.paused || call(has, seen, m) || m.played.length) keep(files, m);
          }
        });
        return files.length > 0;
      };
      const goOn = (withRefused) => {
        // Lifting WebKit's suspension can restart a file despite pauseAllMediaPlayback.
        // Stop only those files, before the page receives the press that might be its own Play.
        each(files, m => { if (!m.paused && !m.ended && !m.srcObject) call(pause, m); });
        files = [];
        for (let i = 0; i < live.length; i++) live[i]();
        if (withRefused && refused) { start(play, refused); playing(); }
        live = [];
        refused = null;
      };
      const playing = () => {
        for (let i = 0; i < quiet.length; i++) quiet[i]();
        quiet = [];
      };
      const say = (heard) => {
        if (heard === last || !post) return;
        last = heard;
        try { call(post, handler, { id, heard }); } catch (e) {}
      };
      const schedule = () => {
        if (timer || !post) return;
        timer = call(wait, window, () => {
          timer = 0;
          let heard = 'other';
          try { heard = heardNow(); } catch (e) {}
          say(heard);
        }, 0);
      };
      const infoOf = (context) => {
        let info = call(get, infos, context);
        if (!info) {
          info = { other: false, capture: false, live: false, processors: [] };
          call(put, infos, context, info);
          keep(contexts, context);
          try { call(listen, context, 'statechange', schedule); } catch (e) {}
        }
        return info;
      };
      const note = (node, target) => {
        if (target instanceof AudioNode) call(add, fed, target);
        const info = infoOf(node.context);
        if (StreamSource && node instanceof StreamSource) {
          info.live = true;
          if (isCapture(node.mediaStream)) info.capture = true; else info.other = true;
        } else if (kinds.some((k) => node instanceof k)) {
          info.other = true;
          if (!(FileSource && node instanceof FileSource)) info.live = true;
        } else if ((Worklet && node instanceof Worklet) || (Processor && node instanceof Processor)) {
          if (!call(has, seen, node)) { call(add, seen, node); keep(info.processors, node); }
        }
        schedule();
      };
      const wrap = (owner, name, after) => {
        const original = owner && owner[name];
        if (typeof original !== 'function') return;
        owner[name] = new Proxy(original, {
          apply(target, self, args) {
            const result = apply(target, self, args);
            try { return after(self, args, result); } catch (e) { return result; }
          }
        });
      };
      const take = (stream) => {
        hasCaptured = true;
        try {
          const tracks = stream.getTracks();
          for (const t of tracks) call(add, captured, t);
          call(put, held, stream, tracks);
        } catch (e) {}
        schedule();
        return stream;
      };
      // The page gets a promise that settles as its own did: a rejection it doesn't catch is still reported as one.
      const asked = (self, args, result) => call(then, result, take);
      if (typeof MediaDevices !== 'undefined') {
        wrap(MediaDevices.prototype, 'getUserMedia', asked);
        wrap(MediaDevices.prototype, 'getDisplayMedia', asked);
      }
      if (typeof MediaStreamTrack !== 'undefined') {
        wrap(MediaStreamTrack.prototype, 'clone', (self, args, copy) => { if (call(has, captured, self)) call(add, captured, copy); return copy; });
      }
      if (typeof MediaStream !== 'undefined') {
        wrap(MediaStream.prototype, 'clone', (self, args, copy) => isCapture(self) ? take(copy) : copy);
      }
      wrap(AudioNode.prototype, 'connect', (self, args, result) => { note(self, args[0]); return result; });
      wrap(HTMLMediaElement.prototype, 'play', (self, args, result) => {
        if (!call(has, seen, self)) { call(add, seen, self); keep(played, self); }
        // Refused on a press of yours, as while the tab is paused from its card.
        if (self.paused && navigator.userActivation?.isActive && post) {
          refused = self;
          try { call(post, handler, { id, refused: true }); } catch (e) {}
        } else if (!self.paused) playing();
        schedule();
        return result;
      });
      wrap(Element.prototype, 'attachShadow', (self, args, root) => { keep(roots, root); return root; });
      for (const kind of ['play', 'pause', 'ended', 'volumechange', 'emptied']) call(listen, document, kind, schedule, true);
      call(listen, document, 'play', () => playing(), true);
      call(listen, window, 'pagehide', () => say(''));
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

    static func attach(to controller: WKUserContentController) {
        controller.addUserScript(script)
        controller.add(shared, contentWorld: .page, name: messageName)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let webView = message.webView, let body = message.body as? [String: Any],
              let id = body["id"] as? String else { return }
        let wasRefused = body["refused"] as? Bool == true
        entries = entries.filter { $0.value.webView != nil }
        var entry = entries[ObjectIdentifier(webView)].flatMap { $0.webView === webView ? $0 : nil } ?? Entry(webView: webView)
        let heard: Heard = wasRefused ? entry.frames[id]?.heard ?? .nothing : Heard(rawValue: body["heard"] as? String ?? "other") ?? .other
        entry.frames[id] = (message.frameInfo.isMainFrame, heard, message.frameInfo)
        entries[ObjectIdentifier(webView)] = entry
        if wasRefused { refused.send(webView) } else { changed.send(webView) }
    }

    /// What each frame plays, as it last said: main frame first.
    func heard(in webView: WKWebView) -> [(main: Bool, heard: Heard)] {
        guard let entry = entries[ObjectIdentifier(webView)], entry.webView === webView else { return [] }
        return entry.frames.values.sorted { $0.main && !$1.main }.map { (main: $0.main, heard: $0.heard) }
    }

    /// The frames inside the page that say they play something.
    func playingFrames(in webView: WKWebView) -> [WKFrameInfo] {
        guard let entry = entries[ObjectIdentifier(webView)], entry.webView === webView else { return [] }
        return entry.frames.values.filter { !$0.main && $0.heard == .other }.map { $0.info }
    }

    /// Replies belong to one pause. A late reply can't change the next one.
    final class Hold {
        fileprivate(set) var mayPlayFile = true
    }

    /// Until every frame rules out a file, resuming WebKit alone could restart a song on an unrelated click.
    func hold(in webView: WKWebView) -> Hold {
        let hold = Hold()
        let frames = playbackFrames(in: webView)
        var remaining = frames.count
        for frame in frames {
            webView.runOwnScript("(\(PageCalls.find("captureSound")))?.hold()", in: frame, world: .page) { result in
                guard (try? result.get()) as? Bool == false else { return }
                remaining -= 1
                if remaining == 0 { hold.mayPlayFile = false }
            }
        }
        return hold
    }

    /// What played live when the tab was paused from its card plays again, including a refused Play if requested.
    func goOn(in webView: WKWebView, withRefused: Bool) {
        for frame in playbackFrames(in: webView) {
            webView.runOwnScript("(\(PageCalls.find("captureSound")))?.goOn(\(withRefused))", in: frame, world: .page)
        }
    }

    /// Always include the main frame (nil). Its first report can arrive after a child frame's, or after the press.
    private func playbackFrames(in webView: WKWebView) -> [WKFrameInfo?] {
        var frames: [WKFrameInfo?] = [nil]
        if let entry = entries[ObjectIdentifier(webView)], entry.webView === webView {
            for frame in entry.frames.values where !frame.main { frames.append(frame.info) }
        }
        return frames
    }

    /// A new page in the web view: its frames haven't said anything yet.
    func forget(_ webView: WKWebView) {
        entries[ObjectIdentifier(webView)] = nil
    }

    /// Whether all the page plays is its own capture: while it holds a camera or microphone, the page says it plays
    /// only that, no frame says it plays anything else, and no other frame has a video or audio playing with sound.
    /// Without a device in use a page's word is not taken, so it can't hide sound it plays.
    nonisolated static func playsOnlyCapture(holdingDevice: Bool, frames: [(main: Bool, heard: Heard)], otherFrameMedia: Bool) -> Bool {
        holdingDevice && !otherFrameMedia && frames.contains { $0.main && $0.heard == .capture } && !frames.contains { $0.heard == .other }
    }

    func playsOnlyCapture(in webView: WKWebView) -> Bool {
        let holding = webView.microphoneCaptureState != .none || webView.cameraCaptureState != .none
        guard holding else { return false }
        let otherFrameMedia = PageVideos.shared.frames(in: webView).contains { !$0.isMain && $0.playsSound }
        return Self.playsOnlyCapture(holdingDevice: holding, frames: heard(in: webView), otherFrameMedia: otherFrameMedia)
    }
}
