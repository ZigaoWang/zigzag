import Foundation
import WebKit

/// Where you were on a page and what you'd typed into it, read as you leave its tab, so a page that has to load
/// again (it slept, or its process stopped) comes back there. WebKit's own history does this for a plain page; a page
/// that builds itself with script (a feed, a forum thread) is often still building when WebKit looks, so this tries
/// again for a few seconds as it fills in. Only text you typed into an ordinary field is kept, never a password or
/// card number, and only in memory, until the tab is back. A tab put to sleep also keeps its page's sessionStorage,
/// in memory the same way (`session`).
nonisolated struct PageState: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        /// Where the field is on the page, as a CSS selector.
        let selector: String
        let value: String
    }

    let url: URL
    let scroll: CGPoint
    let fields: [Field]
    /// Something you typed is still there: a field above, or text in an editor (a rich reply box) you wrote in.
    let hasTypedText: Bool
    /// A file you picked into a file input, maybe uploading: a reload would lose it or cut the upload short (#877).
    let hasChosenFile: Bool
    /// The page handles its own scrolling (history.scrollRestoration = "manual"), as a forum that keeps the post
    /// you're reading in its address does: it's given a moment to put itself there, and only a page that stays at
    /// the top (a topic list, which never does) is scrolled back for it.
    let placesItself: Bool
    /// The page's sessionStorage, read only as the tab goes to sleep (`sleepReader`): it goes with the web view, and a
    /// site that keeps you signed in there would ask you to sign in again (#502). Put back by `sessionRestorer`.
    let session: Session?

    struct Session: Equatable, Sendable {
        /// The page's own origin and its sessionStorage there, read by `sleepReader`.
        let origin: String
        let items: [[String]]
        /// WebKit's copy of the tab's sessionStorage on every origin and in every frame (`WholeSession`): a sign-in
        /// page the tab went through, a sign-in frame inside the page.
        let data: Data?

        init(origin: String, items: [[String]], data: Data? = nil) {
            self.origin = origin
            self.items = items
            self.data = data
        }

        /// What a tab going to sleep keeps: what its page said (`read`), with WebKit's copy of the whole tab's; that
        /// alone when the page didn't answer.
        static func kept(read: Session?, whole: Data?, page: URL?) -> Session? {
            guard let whole, WholeSession.holdsAny(whole) else { return read }
            if let read { return Session(origin: read.origin, items: read.items, data: whole) }
            guard let page, let scheme = page.scheme, let host = page.host(), !host.isEmpty else { return nil }
            return Session(origin: "\(scheme)://\(host)" + (page.port.map { ":\($0)" } ?? ""), items: [], data: whole)
        }

        /// The same without WebKit's copy; nil when that was all there was.
        var withoutWhole: Session? { items.isEmpty ? nil : Session(origin: origin, items: items) }
    }

    init(url: URL, scroll: CGPoint, fields: [Field] = [], hasTypedText: Bool = false, hasChosenFile: Bool = false,
         placesItself: Bool = false, session: Session? = nil) {
        self.url = url
        self.scroll = scroll
        self.fields = fields
        self.hasTypedText = hasTypedText || !fields.isEmpty
        self.hasChosenFile = hasChosenFile
        self.placesItself = placesItself
        self.session = session
    }

    /// The same, without the sessionStorage: once it's been handed on, or its site's data was cleared.
    var withoutSession: PageState { with(session: nil) }

    /// The same, its scroll left alone.
    var withoutScroll: PageState {
        PageState(url: url, scroll: .zero, fields: fields, hasTypedText: hasTypedText, hasChosenFile: hasChosenFile,
                  placesItself: placesItself, session: session)
    }

    /// The same, holding `session`.
    func with(session: Session?) -> PageState {
        PageState(url: url, scroll: scroll, fields: fields, hasTypedText: hasTypedText, hasChosenFile: hasChosenFile,
                  placesItself: placesItself, session: session)
    }

    /// What's still to come back to the page loading back that was read as `read`: the fields with nothing of yours in
    /// them yet, and the scroll unless it's `inPlace`.
    func missing(from read: PageState, inPlace: Bool) -> PageState {
        let here = Set(read.fields.map { $0.selector })
        return PageState(url: url, scroll: inPlace ? .zero : scroll, fields: fields.filter { !here.contains($0.selector) }, placesItself: placesItself)
    }

    /// As read from a page still loading back, with what's `missing` from it.
    func adding(_ missing: PageState) -> PageState {
        let place = missing.scroll == .zero ? self : missing
        return PageState(url: url, scroll: place.scroll, fields: fields + missing.fields, hasTypedText: hasTypedText,
                         hasChosenFile: hasChosenFile, placesItself: place.placesItself, session: session)
    }

    /// From what `reader` returns. `typedInFrame`: a frame inside the page holds text you typed.
    init?(_ result: Any?, url: URL?, typedInFrame: Bool = false) {
        guard let url, let result = result as? [String: Any] else { return nil }
        let fields = (result["fields"] as? [[String]] ?? []).compactMap { $0.count == 2 ? Field(selector: $0[0], value: $0[1]) : nil }
        let stored = result["session"] as? [String: Any]
        let session = (stored?["origin"] as? String).flatMap { origin in
            (stored?["items"] as? [[String]]).map { Session(origin: origin, items: $0.filter { $0.count == 2 }) }
        }
        self.init(url: url, scroll: CGPoint(x: result["x"] as? Double ?? 0, y: result["y"] as? Double ?? 0), fields: fields,
                  hasTypedText: typedInFrame || result["typed"] as? Bool ?? false, hasChosenFile: result["file"] as? Bool ?? false,
                  placesItself: result["manual"] as? Bool ?? false, session: session?.items.isEmpty == false ? session : nil)
    }

    /// Whether this is the page now loaded: the same address, give or take its #fragment.
    func belongs(to url: URL?) -> Bool {
        guard let url else { return false }
        func bare(_ url: URL) -> String { url.absoluteString.components(separatedBy: "#")[0] }
        return bare(url) == bare(self.url)
    }

    /// The arguments `restorer` takes.
    var restoreArguments: [String: Any] {
        ["x": Double(scroll.x), "y": Double(scroll.y), "waits": placesItself, "fields": fields.map { [$0.selector, $0.value] }]
    }

    /// A field that was a password while typed stays secret once "Show password" makes it plain text. `fieldRules`
    /// reads the fields noted, also in the world AI apps read pages in (MCPPageScript.watch).
    static let secretWatch = """
      const secret = window.__zigzagSecret = new WeakSet();
      addEventListener('input', (e) => {
        const el = e.composedPath()[0];
        if (e.isTrusted && el instanceof HTMLInputElement && el.type === 'password') secret.add(el);
      }, true);
    """

    /// Notes which fields you typed into, also inside a web component; the page's own script filling one in doesn't
    /// count.
    static let typedWatch = """
    \(secretWatch)
      const typed = window.__zigzagTyped = new Set();
      addEventListener('input', (e) => {
        const el = e.composedPath()[0];
        if (e.isTrusted && el instanceof Element) typed.add(el);
      }, true);
    """

    /// Notes which fields you typed into, and when a file was picked into a file input, which an uploader may take
    /// straight out of it. In Zigzag's own world, so the page can't see it. Frames inside the page have `PageFrames.script`.
    @MainActor static let script = WKUserScript(source: """
    (() => {
    \(typedWatch)
      addEventListener('change', (e) => {
        if (!e.isTrusted || !(e.target instanceof HTMLInputElement) || e.target.type !== 'file') return;
        window.__zigzagFileAt = Date.now();
      }, true);
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)

    /// Which fields' text may be kept: a text area, or a plain text field, that isn't a password (or wasn't one while
    /// you typed), a card's details, a one-time code or the like, by its type, its autocomplete, its name and label,
    /// or text the page hides as it's typed.
    static let fieldRules = """
      const kinds = new Set(['text', 'search', 'email', 'url', 'tel', 'number']);
      const secretWords = /pass|pwd|cc-|card|cvc|cvv|csc|security.?code|one.?time|otp|totp|2fa|mfa|verif|pin(?![a-z])|ssn|social.?security|iban|routing|account.?num|secret|token/i;
      // What a field says it holds, by its autocomplete, name, id, label or placeholder, is a secret.
      const secretSaid = (el) => secretWords.test([el.autocomplete, el.name, el.id, el.getAttribute('aria-label'), el.placeholder]
        .filter((part) => typeof part === 'string').join(' '));
      const keepable = (el) => {
        const plain = el instanceof HTMLTextAreaElement || (el instanceof HTMLInputElement && kinds.has(el.type));
        if (!plain || window.__zigzagSecret?.has(el)) return false;
        if (secretSaid(el)) return false;
        const hidden = getComputedStyle(el).getPropertyValue('-webkit-text-security');
        return !hidden || hidden === 'none';
      };
    """

    /// Whether a field you typed into still holds text of yours: an editor, or a field whose text may be kept.
    private static let typedRules = """
    \(fieldRules)
      const holdsText = (el) => el.isConnected
        && (el.isContentEditable ? !!el.innerText.trim() : keepable(el) && !!el.value && el.value !== el.defaultValue);
    """

    /// Whether what you typed in a frame inside the page is still there, never what it is.
    static let frameReader = """
    (() => {
    \(typedRules)
      // A frame of a page WebKit only keeps for Back has no parent: what's typed there isn't in the page you're on.
      return !!window.parent && [...(window.__zigzagTyped || [])].some(holdsText);
    })()
    """

    /// Reads the page's scroll, what you typed and a file you picked, as an object `init?(_:url:)` reads.
    static let reader = """
    (() => {
    \(typedRules)
      const path = (el) => {
        const parts = [];
        for (let e = el; e && e !== document.documentElement; e = e.parentElement) {
          if (e.id && document.querySelectorAll('#' + CSS.escape(e.id)).length === 1) { parts.unshift('#' + CSS.escape(e.id)); break; }
          let i = 1;
          for (let s = e.previousElementSibling; s; s = s.previousElementSibling) if (s.localName === e.localName) i++;
          parts.unshift(e.localName + ':nth-of-type(' + i + ')');
        }
        return parts.join(' > ');
      };
      const fields = [];
      let size = 0, editing = false;
      for (const el of window.__zigzagTyped || []) {
        if (!holdsText(el)) continue;
        // An editor's text isn't kept, nor a web component's, which no selector finds again.
        if (el.isContentEditable || el.getRootNode() !== document) { editing = true; continue; }
        if (fields.length >= 30 || size + el.value.length > 200000) break;
        size += el.value.length;
        fields.push([path(el), el.value]);
      }
      // A file still in its input, or one picked in the last ten minutes that the page took out to upload it (#877).
      let file = Date.now() - (window.__zigzagFileAt || 0) < 600000;
      if (!file) {
        for (const el of document.querySelectorAll('input[type=file]')) {
          if (el.files && el.files.length) { file = true; break; }
        }
      }
      return { x: scrollX, y: scrollY, fields, typed: editing, file, manual: history.scrollRestoration === 'manual' };
    })()
    """

    /// `reader`, and the page's sessionStorage too, for a tab going to sleep. Not Zigzag's own Dark Reader cache,
    /// which builds itself again, and not an item that would take the rest past what one page script should carry
    /// (#178): the items that fit still go, so one big entry doesn't cost a site the rest of its session.
    static let sleepReader = """
    Object.assign(\(reader), { session: (() => {
      try {
        if (location.origin === 'null') return null;
        const items = [];
        let stored = 0;
        for (let i = 0; i < sessionStorage.length; i++) {
          const key = sessionStorage.key(i);
          if (key.startsWith('__darkreader__')) continue;
          const value = sessionStorage.getItem(key) ?? '';
          const size = key.length + value.length;
          if (stored + size > 250000) continue;
          stored += size;
          items.push([key, value]);
        }
        return items.length ? { origin: location.origin, items } : null;
      } catch (e) { return null; }
    })() })
    """

    /// Marks `sessionRestorer`'s script.
    static let sessionMark = "/* zigzag: sessionStorage of a woken tab */"

    /// What `sessionRestorer` says once it has run on its origin, to Zigzag's world only (`SessionRestored`).
    static let sessionMessage = "zigzagSessionRestored"

    /// Puts `session` back into the page's sessionStorage as it starts, before the page's own scripts run: only on
    /// its origin, and never over a key already there. Done, it says so, and the tab takes it out; a page on another
    /// origin (a sign-in page the woken one sends you to) leaves it for the page you come back to.
    @MainActor static func sessionRestorer(_ session: Session) -> WKUserScript? {
        let options: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes]
        guard let origin = try? JSONSerialization.data(withJSONObject: session.origin, options: options),
              let items = try? JSONSerialization.data(withJSONObject: session.items, options: options) else { return nil }
        return WKUserScript(source: """
        \(sessionMark)
        (() => {
          if (location.origin !== \(String(decoding: origin, as: UTF8.self))) return;
          try {
            for (const [key, value] of \(String(decoding: items, as: UTF8.self))) {
              if (sessionStorage.getItem(key) === null) sessionStorage.setItem(key, value);
            }
          } catch (e) {}
          try { window.webkit.messageHandlers.\(sessionMessage).postMessage(true); } catch (e) {}
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)
    }

    /// Puts the page back: what you typed into fields that are empty again, and the scroll, unless the page has put
    /// itself somewhere or you've scrolled or typed since. Tried again as the page builds, for up to five seconds.
    /// `waits`: a page that does its own scrolling gets a second and a half to put itself somewhere first.
    static let restorer = """
    \(fieldRules)
    const waitFor = waits ? 6 : 0;
    let moved = false;
    const stop = () => { moved = true; };
    // Passive: a wheel listener that could cancel makes WebKit wait for the page before it scrolls.
    for (const kind of ['wheel', 'keydown', 'mousedown', 'touchstart']) addEventListener(kind, stop, { capture: true, once: true, passive: true });
    const setter = (el) => Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value')?.set;
    let left = fields.slice(), scrolled = y < 1 && x < 1, lastY = scrollY;
    for (let i = 0; i < 20 + waitFor && !(scrolled && left.length === 0); i++) {
      left = left.filter(([selector, value]) => {
        let el = null;
        try { el = document.querySelector(selector); } catch (e) { return false; }
        if (!el) return true;
        // The page changed since and something else is there now (a password field, a card number): left alone.
        if (!keepable(el)) return false;
        if (el.value === '' || el.value === el.defaultValue) {
          setter(el)?.call(el, value);
          el.dispatchEvent(new Event('input', { bubbles: true }));
        }
        // Still yours: it counts as typed, so it's kept if the page has to load again.
        if (el.value === value) window.__zigzagTyped?.add(el);
        return false;
      });
      if (!scrolled) {
        // The page moved on its own, or you did: it's where it should be.
        if (moved || (i > 0 && Math.abs(scrollY - lastY) > 1)) scrolled = true;
        // Its own scrolling took it somewhere already (the post you were reading).
        else if (waitFor && i <= waitFor && Math.abs(scrollY) > 1) scrolled = true;
        else if (i >= waitFor) {
          scrollTo(x, y);
          if (Math.abs(scrollY - y) < 2 && Math.abs(scrollX - x) < 2) scrolled = true;
        }
      }
      lastY = scrollY;
      await new Promise((r) => setTimeout(r, 250));
    }
    return { scrolled, left: left.length };
    """
}

extension PageState {
    /// Scrolls a page to `x`, `y` as it loads: at once when it's long enough, else as far as it goes, again as it
    /// grows, up to ten seconds after it has loaded. Ends as it's there, as you scroll, click or type, or as the page's
    /// own script goes somewhere. WebKit restores a scroll too, and moves one as content comes in above: neither counts
    /// as the page's.
    static let placer = """
    let yours = false;
    const kinds = ['wheel', 'keydown', 'mousedown', 'touchstart'], quiet = { capture: true, passive: true };
    const keys = new Set(['Shift', 'Alt', 'Meta', 'Control', 'CapsLock', 'Fn']);
    const act = (e) => { if (e.isTrusted && !(e.type === 'keydown' && (e.metaKey || e.ctrlKey || keys.has(e.key)))) yours = true; };
    for (const kind of kinds) addEventListener(kind, act, quiet);
    const near = (a, b) => Math.abs(a - b) < 2;
    const longest = () => { const r = document.scrollingElement || document.documentElement; return r ? Math.max(0, r.scrollHeight - innerHeight) : 0; };
    const began = performance.now();
    let loaded = 0, last = scrollY, lastMost = longest(), tried = -1000, how = 'late';
    while (true) {
      const now = performance.now(), most = longest();
      if (yours) { how = 'yours'; break; }
      if (!near(scrollY, last) && !near(scrollY, y) && !near(scrollY, most) && !near(scrollY, lastMost)
          && !near(scrollY - last, most - lastMost)) { how = 'page'; break; }
      if (document.body && (most >= y - 1 || now - tried >= 250)) {
        tried = now;
        scrollTo({ left: x, top: y, behavior: 'instant' });
        if (near(scrollY, y)) { how = 'there'; break; }
      }
      last = scrollY;
      lastMost = most;
      if (!loaded && document.readyState === 'complete') loaded = now;
      if ((loaded && now - loaded > 10000) || now - began > 60000) break;
      await new Promise((r) => setTimeout(r, now - began < 3000 ? 30 : 100));
    }
    for (const kind of kinds) removeEventListener(kind, act, quiet);
    return how;
    """
}

/// Where you were on a page, kept with the session. WebKit's own history has it too, but gives it up on a page that is
/// still short when it loads (#1044).
nonisolated struct PagePlace: Codable, Equatable, Sendable {
    var url: URL
    var x: Double
    var y: Double
    /// The page handles its own scrolling (`PageState.placesItself`).
    var placesItself = false

    init(_ state: PageState) {
        url = state.url
        x = Double(state.scroll.x)
        y = Double(state.scroll.y)
        placesItself = state.placesItself
    }

    /// From what `reader` returns.
    init?(_ value: Any?, url: URL) {
        guard let value = value as? [String: Any], let x = value["x"] as? Double, let y = value["y"] as? Double else { return nil }
        self.url = url
        self.x = x
        self.y = y
        placesItself = value["manual"] as? Bool ?? false
    }

    static let reader = "({ x: scrollX, y: scrollY, manual: history.scrollRestoration === 'manual' })"
}

/// Hears `PageState.sessionRestorer` say it has run, so its tab takes it out before any later page can get it.
@MainActor final class SessionRestored: NSObject, WKScriptMessageHandler {
    static let shared = SessionRestored()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let tab = (message.webView as? BrowserWebView)?.owner else { return }
        tab.sessionRestored()
    }
}

/// A tab's whole sessionStorage as WebKit keeps it, every origin's and every frame's, taken from its web view and put
/// into the next one (#502). macOS 26 and later; before, only the page's own origin goes (`PageState.sleepReader`).
@MainActor
enum WholeSession {
    /// WebKit's copy, or nil (an older macOS, or WebKit couldn't say).
    static func fetch(_ webView: WKWebView, _ done: @escaping (Data?) -> Void) {
        guard #available(macOS 26.0, *) else { done(nil); return }
        webView.fetchData(of: .sessionStorage) { data, _ in done(data) }
    }

    /// Puts it into a web view before its first page loads.
    static func restore(_ data: Data, into webView: WKWebView) {
        guard #available(macOS 26.0, *) else { return }
        webView.restoreData(data) { _ in }
    }

    /// Whether it holds anything: an empty one is a fixed short header, too short to name a single origin.
    nonisolated static func holdsAny(_ data: Data) -> Bool { data.count > 32 }
}

/// Back and Forward between the routes of a page whose history was restored (a tab woken, brought back by a relaunch
/// or duplicated). WebKit's Navigation API doesn't know the restored entries, so `navigate` never comes for a step to
/// one, and a site that draws its routes from it (reddit) keeps showing the route it was on (#611).
enum RestoredRoutes {
    /// How long the page has to draw the route, in ms: under `SwipeNavigator.routeWait`, so a swipe's picture is still up.
    static let wait = 900

    /// Run as a page of a restored history commits: notes, from popstate on, whether the page changes, scrolls or seeks to a chapter.
    /// The body, and the root's own attributes: WebKit and Zigzag add styles to the rest.
    static let watch = """
    (() => {
      if (!window.navigation || window.__zigzagSteps) return;
      const w = window.__zigzagSteps = { at: location.href, told: null, step: null };
      navigation.addEventListener('navigate', (e) => {
        if (e.navigationType === 'traverse') w.told = e.destination.url;
        else setTimeout(() => { w.at = location.href; });
      });
      addEventListener('popstate', () => {
        // A second history step can arrive before the first has drawn anything.
        w.step?.stop?.();
        const page = (url) => url.split('#')[0];
        const step = w.step = { drawn: w.told === location.href || page(w.at) === page(location.href) };
        w.at = location.href;
        w.told = null;
        if (step.drawn) return;
        // Chapter links can move a player without changing the document or scrolling.
        step.sought = e => {
          // A same-origin frame's player belongs to that frame's own realm.
          const view = e.target.ownerDocument?.defaultView;
          if (e.isTrusted && view && e.target instanceof view.HTMLMediaElement) drawn();
        };
        const drawn = () => {
          step.drawn = true;
          step.stop?.();
        };
        step.stop = () => {
          step.stop = null;
          observer.disconnect();
          removeEventListener('scroll', drawn, true);
          removeEventListener('seeking', step.sought, true);
          step.sought = null;
        };
        const observer = new MutationObserver(drawn);
        if (document.body) observer.observe(document.body, { subtree: true, childList: true, attributes: true, characterData: true });
        observer.observe(document.documentElement, { attributes: true });
        addEventListener('scroll', drawn, true);
        addEventListener('seeking', step.sought, true);
      }, true);
    })();
    """

    /// Whether the page wasn't told of the step just made, and drew nothing for it in `wait` ms.
    static let missed = """
    const w = window.__zigzagSteps;
    if (!w) return false;
    const pause = (ms) => new Promise((done) => setTimeout(done, ms));
    // WebKit reports the step before the page's popstate.
    if (w.at !== location.href) {
      const address = location.href;
      const arrived = await new Promise((done) => {
        const finish = (event) => {
          clearTimeout(timer);
          removeEventListener('popstate', finish);
          done(!!event);
        };
        const timer = setTimeout(finish, wait);
        addEventListener('popstate', finish);
      });
      if (!arrived || w.at !== address || location.href !== address) return false;
    }
    const step = w.step;
    if (!step) return false;
    if (!step.drawn) await pause(wait);
    step.stop?.();
    return w.step === step && !step.drawn;
    """
}
