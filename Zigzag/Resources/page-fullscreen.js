// Full screen in the page (#168, #462): Zigzag handles it. A page asking for full screen (a player's button,
// Element.requestFullscreen and its webkit names, video.webkitEnterFullscreen) gets its element filling the page's
// own area. The host may also take the browser into its own full-screen space (The Whole Screen), or leave the window
// as it is (The Page); the page never takes the screen by itself. The page is told it's in full screen as it would be
// (fullscreenElement, fullscreenchange), its own :fullscreen styles are matched through a mark, and Esc leaves. A
// frame asks the page around it to fill the page with the frame, all the way up. The expand button is the one
// explicit hand-off to WebKit's own full screen.
//
// Like WebKit, it fills only on a user gesture, and frames only with full screen allowed.
(() => {
  // Zigzag reaches it through `calls` (PageCalls), never a name on window.
  const calls = __PAGE_CALLS__;
  if (calls.find('fullscreen')) return;
  const MARK = 'data-zigzag-fullscreen';
  const ANCESTOR = 'data-zigzag-fullscreen-ancestor';
  const PAGE = 'data-zigzag-fullscreen-page';
  const MESSAGE = '__zigzagFullScreen';
  const isTop = window === window.top;

  // Page globals captured before its scripts run, so redefinitions aren't called.
  const call = Function.prototype.call.bind(Function.prototype.call);
  const own = (o, n) => (o ? Object.getOwnPropertyDescriptor(o, n) : undefined);
  const userActivation = own(window.Navigator && Navigator.prototype, 'userActivation');
  const activeNow = own(window.UserActivation && UserActivation.prototype, 'isActive');
  const frameAllows = own(window.HTMLIFrameElement && HTMLIFrameElement.prototype, 'allowFullscreen');
  const frameAllow = own(window.HTMLIFrameElement && HTMLIFrameElement.prototype, 'allow');
  const H = window.HTMLElement && HTMLElement.prototype;
  const showPopover = H && H.showPopover, hidePopover = H && H.hidePopover;
  const Watcher = window.MutationObserver;
  const scrollBox = Element.prototype.scrollTo;
  // Taken before the page can put its own in their place: a page that read the handler's name could post to it itself.
  const handlers = window.webkit && window.webkit.messageHandlers;
  const send = handlers && handlers.__HANDLER__ && handlers.__HANDLER__.postMessage;

  // A recent user gesture, which WebKit full screen requires.
  const activated = () => {
    try { return userActivation && activeNow ? !!call(activeNow.get, call(userActivation.get, navigator)) : true; } catch (e) { return false; }
  };

  const E = Element.prototype, D = Document.prototype, R = ShadowRoot.prototype, V = window.HTMLVideoElement && HTMLVideoElement.prototype;
  const native = {
    request: E.requestFullscreen, webkitRequest: E.webkitRequestFullscreen, webkitRequestS: E.webkitRequestFullScreen,
    exit: D.exitFullscreen, webkitExit: D.webkitExitFullscreen, webkitCancel: D.webkitCancelFullScreen,
    element: own(D, 'fullscreenElement'), webkitElement: own(D, 'webkitFullscreenElement'), rootElement: own(R, 'fullscreenElement'),
    webkitCurrent: own(D, 'webkitCurrentFullScreenElement'), webkitIs: own(D, 'webkitIsFullScreen'), fullscreen: own(D, 'fullscreen'),
    videoEnter: V && V.webkitEnterFullscreen, videoEnterS: V && V.webkitEnterFullScreen,
    videoExit: V && V.webkitExitFullscreen, videoExitS: V && V.webkitExitFullScreen,
    videoDisplaying: own(V, 'webkitDisplayingFullscreen'), videoMode: own(V, 'webkitPresentationMode'),
    enabled: own(D, 'fullscreenEnabled') || own(D, 'webkitFullscreenEnabled'),
  };
  // Whether this document may go full screen: frames only with allowfullscreen, as in WebKit.
  const enabled = () => {
    try { return native.enabled ? !!call(native.enabled.get, document) : true; } catch (e) { return false; }
  };
  // Whether a frame here was allowed full screen (allowfullscreen or allow="fullscreen").
  const frameMayFill = (frame) => {
    try {
      if (frame.tagName !== 'IFRAME') return false;
      if (frameAllows && call(frameAllows.get, frame)) return true;
      const allow = frameAllow ? String(call(frameAllow.get, frame) || '') : '';
      return /(^|;)\s*fullscreen(\s|;|$)/i.test(allow) && !/fullscreen\s+'none'/i.test(allow);
    } catch (e) { return false; }
  };
  const mayFill = () => enabled() && activated();
  // Each click or key gives one entry, as the spec's consumed user activation; Esc gives none, as in Chrome and Safari.
  let spent = false;
  const fresh = (event) => {
    if (event.isTrusted && !(event.type === 'keydown' && event.key === 'Escape')) spent = false;
  };
  for (const type of ['keydown', 'mousedown', 'pointerdown', 'pointerup', 'touchend']) window.addEventListener(type, fresh, true);
  const refused = (el) => {
    tell(el.isConnected ? el : document, 'fullscreenerror');
    tell(el.isConnected ? el : document, 'webkitfullscreenerror');
    return Promise.reject(new TypeError('Full screen needs a new click or key'));
  };
  const nativeElement = () => {
    try { return (native.element ? native.element.get.call(document) : native.webkitElement && native.webkitElement.get.call(document)) || null; } catch (e) { return null; }
  };

  // The element filling the page (in the page around a frame, the frame), whether it came from a video's own
  // full screen, what was in its style and its ancestors' before, and the sheets added for it.
  let current = null, viaVideo = false, saved = [], sheet = null, adopted = [], lifted = false;

  const fill = {
    position: 'fixed', top: '0', right: '0', bottom: '0', left: '0', width: '100vw', height: '100vh',
    'min-width': '0', 'min-height': '0', 'max-width': 'none', 'max-height': 'none', margin: '0', 'box-sizing': 'border-box',
    'z-index': '2147483647', transform: 'none', translate: 'none', scale: 'none', rotate: 'none',
  };
  // What WebKit puts on a full screen element's ancestors, so nothing they make (a stacking order, a transform that
  // holds fixed children, a filter) keeps it inside them.
  const freed = {
    'z-index': 'auto', isolation: 'auto', opacity: '1', filter: 'none', 'backdrop-filter': 'none', transform: 'none',
    translate: 'none', scale: 'none', rotate: 'none', perspective: 'none', 'clip-path': 'none', mask: 'none',
    contain: 'none', 'will-change': 'auto', transition: 'none', 'content-visibility': 'visible',
  };
  const setStyle = (el, props) => {
    const before = {};
    for (const p of Object.keys(props)) {
      before[p] = [el.style.getPropertyValue(p), el.style.getPropertyPriority(p)];
      el.style.setProperty(p, props[p], 'important');
    }
    saved.push([el, before]);
  };
  const restoreStyles = () => {
    for (const [el, before] of saved.reverse()) {
      for (const p of Object.keys(before)) {
        const [value, priority] = before[p];
        if (value) el.style.setProperty(p, value, priority); else el.style.removeProperty(p);
      }
      if (el.getAttribute('style') === '') el.removeAttribute('style');
    }
    saved = [];
  };
  // A manual popover puts the element in the top layer, as WebKit's full screen does, keeping the look it had.
  const popoverLook = ['color', 'overflow-x', 'overflow-y'].concat(...['top', 'right', 'bottom', 'left'].map((side) =>
    [`padding-${side}`, `border-${side}-width`, `border-${side}-style`, `border-${side}-color`]));
  const lift = (el) => {
    if (!showPopover || !(el instanceof HTMLElement) || el.hasAttribute('popover')) return;
    try { if (el.matches(':modal')) return; } catch (e) {}
    const look = getComputedStyle(el);
    const before = popoverLook.map((p) => look.getPropertyValue(p));
    try {
      el.setAttribute('popover', 'manual');
      call(showPopover, el);
      lifted = true;
    } catch (e) { el.removeAttribute('popover'); return; }
    const kept = popoverLook.map((p, i) => (look.getPropertyValue(p) === before[i] ? '' : `${p}: ${before[i]}`)).filter(Boolean);
    const inTree = adopted.find(([root]) => root === el.getRootNode());
    if (kept.length) addRules(inTree ? inTree[1] : sheet.sheet, [`:where([${MARK}][popover]) { ${kept.join('; ')} }`]);
  };
  const drop = (el) => {
    if (!lifted) return;
    lifted = false;
    try { call(hidePopover, el); } catch (e) {}
    el.removeAttribute('popover');
  };
  const parentOf = (el) => el.parentElement || (el.getRootNode && el.getRootNode() instanceof ShadowRoot ? el.getRootNode().host : null);

  // Where the page and the boxes around the element were scrolled before anything filled it, and the viewport's size
  // then: without the element in it, a page can be too short to stay there.
  let scrolled = null;
  const readScroll = (el) => {
    const around = (a) => a.assignedSlot || parentOf(a);
    const boxes = new Set([document.scrollingElement || document.documentElement]);
    for (let a = around(el); a; a = around(a)) boxes.add(a);
    const places = [...boxes].map((box) => ({ box, left: box.scrollLeft, top: box.scrollTop })).filter((at) => at.left || at.top);
    return { places, width: window.innerWidth, height: window.innerHeight, address: location.href };
  };
  // Where each one is now (x, y).
  const settle = (was) => { for (const at of was.places) { at.x = at.box.scrollLeft; at.y = at.box.scrollTop; } };
  // Drops the places the page or you scrolled away from since, and all of them once the page is at another address. A
  // page too short for one only takes it along.
  const forgetMoved = (was) => {
    const within = (at, room) => Math.sign(at) * Math.min(Math.abs(at), room);
    was.places = was.places.filter((at) => {
      at.x = within(at.x, at.box.scrollWidth - at.box.clientWidth);
      at.y = within(at.y, at.box.scrollHeight - at.box.clientHeight);
      return location.href === was.address && Math.abs(at.box.scrollLeft - at.x) <= 2 && Math.abs(at.box.scrollTop - at.y) <= 2;
    });
  };
  const scrollBack = (was) => {
    for (const { box, left, top } of was.places) { try { call(scrollBox, box, { left, top, behavior: 'instant' }); } catch (e) {} }
    settle(was);
  };
  // After The Whole Screen the window gets its old size back a moment later, and until then the page can be too short:
  // scrolled back once more at that size, unless it was scrolled or you pressed something first.
  const scrollBackAtOldSize = (was) => {
    const isOldSize = () => window.innerWidth === was.width && window.innerHeight === was.height;
    if (isOldSize()) return;
    const uses = ['wheel', 'keydown', 'pointerdown'];
    const stop = () => {
      window.removeEventListener('resize', resized);
      for (const type of uses) window.removeEventListener(type, used, true);
    };
    // An Esc still held down is no new press.
    const used = (event) => { if (!event.repeat) stop(); };
    const resized = () => {
      if (current) { stop(); return; }
      forgetMoved(was);
      if (!isOldSize()) return;
      stop();
      scrollBack(was);
    };
    window.addEventListener('resize', resized);
    for (const type of uses) window.addEventListener(type, used, { capture: true, passive: true });
    setTimeout(stop, 5000);
  };

  // The page's own :fullscreen rules, matched through the mark: each same-origin sheet's rules that name it,
  // copied with the mark in its place, inside what they were in (@media, @layer, @container, another rule).
  const pseudo = /:(?:-webkit-)?full-?screen-ancestor\b|:-webkit-full-screen-document\b|:(?:-webkit-)?full-?screen\b/gi;
  const rewrite = (selector) => selector.replace(pseudo, (m) => {
    const name = m.toLowerCase();
    if (name.endsWith('ancestor')) return `[${ANCESTOR}]`;
    if (name.endsWith('document')) return `[${PAGE}]`;
    return `[${MARK}]`;
  });
  const copyRules = (rules, out) => {
    for (const rule of rules) {
      pseudo.lastIndex = 0;
      if (rule.selectorText && pseudo.test(rule.selectorText)) { out.push(rewrite(rule.cssText)); continue; }
      if (!rule.cssRules || !rule.cssRules.length) continue;
      const inner = [];
      copyRules(rule.cssRules, inner);
      if (inner.length) out.push(`${rule.cssText.slice(0, rule.cssText.indexOf('{'))}{ ${inner.join('\n')} }`);
    }
  };
  const base = [
    `html[${PAGE}], html[${PAGE}] body { overflow: hidden !important; }`,
    `video[${MARK}] { object-fit: contain !important; }`,
    `iframe[${MARK}] { border: 0 !important; }`,
  ];
  const copied = (root) => {
    const rules = base.slice();
    for (const s of [...root.styleSheets, ...root.adoptedStyleSheets]) {
      try { copyRules(s.cssRules, rules); } catch (e) {}
    }
    return rules;
  };
  const addRules = (to, rules) => {
    for (const rule of rules) { try { to.insertRule(rule, to.cssRules.length); } catch (e) {} }
  };
  // The document's sheets don't reach into a shadow tree: each one around the element gets its own, and so does the
  // element's. Its host is marked too, as :fullscreen matches it.
  const addSheets = (el) => {
    const rules = copied(document);
    const style = document.createElement('style');
    style.setAttribute(MARK + '-style', '');
    (document.head || document.documentElement).appendChild(style);
    addRules(style.sheet, rules);
    sheet = style;
    const roots = el.shadowRoot ? [el.shadowRoot] : [];
    for (let root = el.getRootNode(); root instanceof ShadowRoot; root = root.host.getRootNode()) roots.push(root);
    for (const root of roots) {
      const own = new CSSStyleSheet();
      addRules(own, copied(root));
      root.adoptedStyleSheets = [...root.adoptedStyleSheets, own];
      root.host.setAttribute(MARK, '');
      adopted.push([root, own]);
    }
  };
  const removeSheets = () => {
    if (sheet) { sheet.remove(); sheet = null; }
    for (const [root, own] of adopted) {
      root.adoptedStyleSheets = [...root.adoptedStyleSheets].filter((s) => s !== own);
      root.host.removeAttribute(MARK);
    }
    adopted = [];
  };

  const tell = (target, type) => {
    try { target.dispatchEvent(new Event(type, { bubbles: true, composed: true })); } catch (e) {}
  };
  const changed = (el, video, entering) => {
    const target = el && el.isConnected ? el : document;
    tell(target, 'fullscreenchange');
    tell(target, 'webkitfullscreenchange');
    if (video && el) tell(el, entering ? 'webkitbeginfullscreen' : 'webkitendfullscreen');
    if (video && el) tell(el, 'webkitpresentationmodechanged');
    try { window.dispatchEvent(new Event('resize')); } catch (e) {}
  };
  const report = () => {
    if (!isTop || !send) return;
    try { call(send, handlers.__HANDLER__, !!current); } catch (e) {}
  };
  // The frame a message came from, in the page or in a shadow tree of it.
  const frameFor = (source, root = document) => {
    for (const f of root.querySelectorAll('iframe, frame')) { if (f.contentWindow === source) return f; }
    for (const el of root.querySelectorAll('*')) {
      const frame = el.shadowRoot && frameFor(source, el.shadowRoot);
      if (frame) return frame;
    }
    return null;
  };
  // The element taken out of the page ends its full screen, as in WebKit, and so does one put where it no longer shows:
  // moving it closes its popover. Each parent up to the document is watched, through the shadow trees around it.
  let watcher = null;
  const unwatch = () => { if (watcher) watcher.disconnect(); watcher = null; };
  const watch = () => {
    unwatch();
    watcher = new Watcher(() => {
      const shows = !lifted || current.matches(':popover-open') || current.getClientRects().length;
      if (current.isConnected && shows) watch(); else leave();
    });
    for (let a = current.parentNode; a; a = a.parentNode || a.host) watcher.observe(a, { childList: true });
  };
  const post = (target, type, extra) => { try { target.postMessage(Object.assign({ [MESSAGE]: type }, extra || {}), '*'); } catch (e) {} };

  function enter(el, video) {
    if (current === el) return;
    if (current) leave({ quiet: true }); else scrolled = readScroll(el);
    current = el;
    viaVideo = !!video;
    el.setAttribute(MARK, '');
    document.documentElement.setAttribute(PAGE, '');
    const look = getComputedStyle(el);
    const ground = look.backgroundColor;
    setStyle(el, ground === 'rgba(0, 0, 0, 0)' || ground === 'transparent' ? Object.assign({ 'background-color': 'black' }, fill) : fill);
    for (let a = parentOf(el); a && a !== document.documentElement; a = parentOf(a)) {
      a.setAttribute(ANCESTOR, '');
      setStyle(a, freed);
    }
    addSheets(el);
    lift(el);
    settle(scrolled);
    watch();
    if (!isTop) post(window.parent, 'enter');
    changed(el, viaVideo, true);
    report();
  }

  function leave(options) {
    const el = current;
    if (!el) return;
    const video = viaVideo;
    current = null;
    viaVideo = false;
    unwatch();
    forgetMoved(scrolled);
    drop(el);
    for (const a of document.querySelectorAll(`[${ANCESTOR}]`)) a.removeAttribute(ANCESTOR);
    for (const [a] of saved) a.removeAttribute(ANCESTOR);
    restoreStyles();
    el.removeAttribute(MARK);
    document.documentElement.removeAttribute(PAGE);
    removeSheets();
    // A frame filling the page leaves with it; the page around a frame that left leaves too.
    if (el.tagName === 'IFRAME' || el.tagName === 'FRAME') { if (!(options && options.fromChild)) post(el.contentWindow, 'exit'); }
    if (!isTop && !(options && options.fromParent)) post(window.parent, 'exit');
    if (!(options && options.quiet)) {
      scrollBack(scrolled);
      scrollBackAtOldSize(scrolled);
      scrolled = null;
      changed(el, video, false);
    }
    report();
  }

  // As WebKit does: the change is told in a moment, then the promise settles.
  const later = (work) => new Promise((resolve) => setTimeout(() => { work(); resolve(); }, 0));
  const requested = function (fallback) {
    return function (...args) {
      // Not page fill, no user gesture, or a disallowed frame: defer to WebKit.
      if (!mayFill()) return fallback ? fallback.apply(this, args) : Promise.reject(new TypeError('Not supported'));
      const el = this;
      if (el === current) return later(() => {});
      // Spent: refused here, not left to WebKit, whose activation is still on.
      if (spent) return refused(el);
      spent = true;
      return later(() => { if (el.isConnected) enter(el, false); });
    };
  };
  const exited = function (fallback) {
    return function (...args) {
      if (!current) return fallback ? fallback.apply(this, args) : Promise.reject(new TypeError('Not in full screen'));
      return later(() => leave());
    };
  };
  // The standard names always; WebKit's own only where this WebKit still has them.
  const standard = new Set(['requestFullscreen', 'exitFullscreen', 'fullscreenElement', 'fullscreen']);
  const define = (o, n, value) => {
    if (!o || !(n in o) && !standard.has(n)) return;
    try { Object.defineProperty(o, n, Object.assign({ configurable: true }, value.descriptor)); } catch (e) {}
  };
  const method = (fn) => ({ descriptor: { value: fn, writable: true, enumerable: false } });
  const getter = (fn) => ({ descriptor: { get: fn, enumerable: true } });

  // What the page is told: its element, retargeted out of a shadow tree as WebKit's is.
  const seen = (doc) => {
    if (!current) return null;
    if (!current.isConnected) { leave(); return null; }
    let el = current;
    while (el && el.getRootNode() !== doc) el = el.getRootNode().host;
    return el || null;
  };
  const read = (descriptor) => function () { return seen(this) || (descriptor ? descriptor.get.call(this) : null); };

  define(E, 'requestFullscreen', method(requested(native.request)));
  define(E, 'webkitRequestFullscreen', method(requested(native.webkitRequest)));
  define(E, 'webkitRequestFullScreen', method(requested(native.webkitRequestS)));
  define(D, 'exitFullscreen', method(exited(native.exit)));
  define(D, 'webkitExitFullscreen', method(exited(native.webkitExit)));
  define(D, 'webkitCancelFullScreen', method(exited(native.webkitCancel)));
  define(D, 'fullscreenElement', getter(read(native.element)));
  // A player in a web component asks the shadow tree it sits in.
  define(R, 'fullscreenElement', getter(read(native.rootElement)));
  define(D, 'webkitFullscreenElement', getter(read(native.webkitElement)));
  define(D, 'webkitCurrentFullScreenElement', getter(read(native.webkitCurrent)));
  define(D, 'webkitIsFullScreen', getter(function () { return !!seen(this) || !!(native.webkitIs && native.webkitIs.get.call(this)); }));
  define(D, 'fullscreen', getter(function () { return !!seen(this) || !!(native.fullscreen && native.fullscreen.get.call(this)); }));
  if (V) {
    const videoEnter = (fallback) => function (...args) {
      if (!mayFill()) return fallback ? fallback.apply(this, args) : undefined;
      if (this === current || spent) return;
      spent = true;
      if (this.isConnected) enter(this, true);
    };
    const videoExit = (fallback) => function (...args) {
      if (current !== this) return fallback ? fallback.apply(this, args) : undefined;
      leave();
    };
    define(V, 'webkitEnterFullscreen', method(videoEnter(native.videoEnter)));
    define(V, 'webkitEnterFullScreen', method(videoEnter(native.videoEnterS)));
    define(V, 'webkitExitFullscreen', method(videoExit(native.videoExit)));
    define(V, 'webkitExitFullScreen', method(videoExit(native.videoExitS)));
    define(V, 'webkitDisplayingFullscreen', getter(function () { return current === this || !!(native.videoDisplaying && native.videoDisplaying.get.call(this)); }));
    define(V, 'webkitPresentationMode', getter(function () { return current === this && viaVideo ? 'fullscreen' : native.videoMode ? native.videoMode.get.call(this) : 'inline'; }));
  }

  // Esc leaves, before the page hears it, as it does WebKit's full screen.
  window.addEventListener('keydown', (event) => {
    if (!current || event.key !== 'Escape' || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
    event.stopImmediatePropagation();
    event.preventDefault();
    leave();
  }, true);

  // Full screen WebKit started itself (a video's own controls), while the page is to be filled: back out of it, and
  // fill the page with the same element.
  // Only WebKit's own events count: the ones told here are the page's to hear.
  let backingOut = false;
  // Sent to the screen by Zigzag's button (`expand`): leave that full screen alone until it ends.
  let toScreen = false;
  const tookScreen = (event) => {
    if (toScreen) { if (event.isTrusted && !nativeElement()) toScreen = false; return; }
    if (!event.isTrusted || backingOut) return;
    const el = nativeElement();
    if (!el) return;
    backingOut = true;
    event.stopImmediatePropagation();
    const fills = !spent;
    spent = true;
    const done = () => { backingOut = false; if (fills && el.isConnected) enter(el, el instanceof HTMLVideoElement); };
    try { Promise.resolve(native.exit ? native.exit.call(document) : native.webkitExit.call(document)).then(done, done); } catch (e) { done(); }
  };
  document.addEventListener('fullscreenchange', tookScreen, true);
  document.addEventListener('webkitfullscreenchange', tookScreen, true);
  // A video's own full screen, apart from the page's.
  document.addEventListener('webkitbeginfullscreen', (event) => {
    const video = event.target;
    if (!event.isTrusted || !(video instanceof HTMLVideoElement) || !native.videoExit) return;
    event.stopImmediatePropagation();
    try { native.videoExit.call(video); } catch (e) {}
    const fills = !spent;
    spent = true;
    setTimeout(() => { if (fills && video.isConnected) enter(video, true); }, 0);
  }, true);

  window.addEventListener('message', (event) => {
    const data = event.data;
    if (!data || typeof data !== 'object' || !(MESSAGE in data)) return;
    const type = data[MESSAGE];
    if (event.source === window.parent && !isTop) {
      if (type === 'exit' && current) leave({ fromParent: true });
      return;
    }
    if (type === 'exit' && current && current.contentWindow === event.source) leave({ fromChild: true });
    if (type !== 'enter' || !mayFill()) return;
    // A frame fills the page only if allowed full screen and on a user gesture (which reaches the parent pages too); the
    // message alone could come from anyone.
    const frame = frameFor(event.source);
    if (frame && frameMayFill(frame)) enter(frame, false);
  });

  // A page that starts is never in full screen, whatever the one before it was.
  report();
  // One WebKit keeps for Back or Forward doesn't start again, so it leaves full screen as it goes.
  if (isTop) window.addEventListener('pagehide', () => leave());
  calls.offer('fullscreen', Object.freeze({
    exit: () => { if (current) { leave(); return true; } return false; },
    // Zigzag's button: move the page-filling element into real full screen.
    expand: () => {
      const el = current;
      if (!el) return false;
      leave();
      toScreen = true;
      const request = native.request || native.webkitRequest || native.webkitRequestS;
      try { Promise.resolve(request.call(el)).catch(() => { toScreen = false; }); } catch (e) { toScreen = false; return false; }
      return true;
    },
    get active() { return !!current; },
  }));
})();
