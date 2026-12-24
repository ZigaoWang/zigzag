// Dark pages (Settings › Appearance): a page that's dark on its own is left alone, any other is drawn dark by Dark
// Reader's dynamic theme (darkreader.js, MIT, in Zigzag/Resources/DarkReader; see THIRD_PARTY_NOTICES.md), which
// rewrites the site's own style (its sheets, custom properties, inline styles, shadow roots) rather than filtering it.
// Runs in Zigzag's own script world, in every frame, from the start of the document. DarkPages.swift puts the
// choices in `config` below: { on: default for sites without a choice, sitesOn, sitesOff, sitesForced, native: sites
// last seen dark on their own, marker: the mark this site's own dark look sets on the root, prepaint: the ground a
// page starts on, topWanted and topForced: the top page's choice, for frames, theme: Dark Reader's theme, fix and
// frameFix: Dark Reader's fixes for the page and for its frames }, and Dark Reader itself where it's marked below.
//
// First the site gets to do it: the web view is dark wherever dark pages are on, so `prefers-color-scheme: dark`
// matches and a site with a dark theme of its own uses it. A page starts on a plain dark ground (`prepaint`), so no
// white shows first: its site's own dark if it was last seen dark (with the mark its dark look sets, `marker`), else
// the dark Dark Reader draws white as. Just before the first frame the page has its style in, it's looked at: one
// dark on its own keeps its own colors, any other is drawn by Dark Reader from that frame on. A page that switches its
// theme later is looked at again, with Dark Reader's style switched off.
(() => {
  if (window.__zigzagDark) return;
  const config = __CONFIG__;
  const isTop = window === window.top;
  const type = document.contentType || '';
  // A page left alone still says so: what Zigzag heard about the page before this one doesn't hold here.
  const leftAlone = () => {
    if (!isTop) return;
    const say = () => { try { window.webkit.messageHandlers.zigzagDark.postMessage({ darkened: false, native: false, site: '' }); } catch (e) {} };
    say();
    addEventListener('pageshow', (e) => { if (e.persisted) say(); });
  };
  // A picture, video or PDF opened on its own has nothing to darken.
  if (!/html|xml|text\/plain/.test(type)) { leftAlone(); return; }
  // Web pages, files and Zigzag's own pages; an extension's own page is its own business. A frame with no address of
  // its own (about:blank, srcdoc) is part of the page around it.
  if (!(isTop ? /^(https?|file|about|zigzag):$/ : /^(https?|file|about):$/).test(location.protocol)) { leftAlone(); return; }

  const siteOf = (host) => host.toLowerCase().replace(/^www\./, '');
  const matches = (site, list) => list.some((s) => site === s || site.endsWith('.' + s));
  const site = siteOf(location.hostname || '');
  // A frame follows the top page's choice. Off holds over anything else kept for the site, and Force is on too, as
  // DarkPages.siteChoice reads them.
  const choice = () => (!isTop ? config.topWanted === true
    : matches(site, config.sitesOff) ? false
      : matches(site, config.sitesOn) || matches(site, config.sitesForced || []) ? true : config.on);
  // Force dark (the site panel, #134): darkened even when it looks dark on its own.
  const forced = () => (isTop ? matches(site, config.sitesForced || []) : config.topForced === true);
  let wanted = choice();
  // null until the page has been looked at; a site last seen dark starts as dark.
  // Not where dark pages aren't wanted: there the site's own look follows the Mac's, which may be light now.
  let native = isTop && wanted && matches(site, config.native) ? true : null;
  let darkened = false;
  let lastSent = '';
  // The plain script (`DarkPages.plainSource`, no Dark Reader in it) once dark pages are wanted: Dark Reader's takes over.
  let retired = false;

  // MARK: Dark Reader

  // Dark Reader in this world alone: the page never sees it, and its `window.chrome` stand-in stays here.
  const DarkReader = (() => {
    const module = { exports: {} };
    const exports = module.exports;
    // The pictures it looks at (a background icon, to tell whether it needs turning light) it loads as data: URLs,
    // which a page's Content-Security-Policy can refuse even here, where an extension's own world wouldn't (Hacker
    // News allows its own images only): the picture then counted as missing and the page's icons went with it. So
    // its `Image` is this: a canvas, drawn with the picture as an image loads it where the page allows that, else
    // decoded without loading anything, by the page's own decoder for a bitmap or by Zigzag for an SVG.
    const Image = function () {
      const canvas = document.createElement('canvas');
      canvas.width = 0;
      canvas.height = 0;
      let done = false;
      const fail = () => { if (!done) { done = true; if (canvas.onerror) canvas.onerror(); } };
      const draw = (source, width, height) => {
        if (done) return;
        canvas.width = Math.max(1, Math.round(width));
        canvas.height = Math.max(1, Math.round(height));
        try { canvas.getContext('2d').drawImage(source, 0, 0, canvas.width, canvas.height); } catch (e) { fail(); return; }
        done = true;
        if (canvas.onload) canvas.onload();
      };
      // A data: URL's bytes, read here: fetching it is a request the page's policy could refuse too.
      const blobOf = (url) => {
        const comma = url.indexOf(',');
        const head = url.slice(5, comma);
        const body = url.slice(comma + 1);
        const text = /;base64$/i.test(head) ? atob(body) : decodeURIComponent(body);
        return new Blob([Uint8Array.from(text, (c) => c.charCodeAt(0))], { type: head.split(';')[0] });
      };
      const decode = async (url) => {
        if (!url.startsWith('data:')) { fail(); return; }
        try {
          if (/^data:image\/svg\+xml/i.test(url)) {
            const got = await window.webkit.messageHandlers.zigzagDarkImage.postMessage(url);
            if (!got || !got.png) { fail(); return; }
            const bytes = Uint8Array.from(atob(got.png), (c) => c.charCodeAt(0));
            const bitmap = await createImageBitmap(new Blob([bytes], { type: 'image/png' }));
            draw(bitmap, got.width, got.height);
          } else {
            const bitmap = await createImageBitmap(blobOf(url));
            draw(bitmap, bitmap.width, bitmap.height);
          }
        } catch (e) { fail(); }
      };
      Object.defineProperty(canvas, 'src', {
        set(url) {
          const real = new window.Image();
          real.onload = () => draw(real, real.naturalWidth, real.naturalHeight);
          real.onerror = () => { decode(String(url)); };
          real.src = url;
        },
      });
      return canvas;
    };
    __DARKREADER__
    return module.exports;
  })();
  // What it can't fetch itself (a style sheet or picture from another site, without CORS) Zigzag fetches for it,
  // without cookies.
  DarkReader.setFetchMethod(async (address) => {
    const url = new URL(address, location.href);
    if (url.origin === location.origin || url.protocol === 'data:' || url.protocol === 'blob:') return fetch(url.href);
    const got = await window.webkit.messageHandlers.zigzagDarkFetch.postMessage(url.href);
    if (!got || typeof got.body !== 'string') throw new Error('Not fetched: ' + url.href);
    const bytes = Uint8Array.from(atob(got.body), (c) => c.charCodeAt(0));
    return new Response(bytes, { status: 200, headers: { 'Content-Type': got.type || '' } });
  });
  const theme = () => config.theme;
  // A frame's address isn't the page's: the fix for every address alone.
  const fix = () => (isTop ? config.fix : config.frameFix) || null;
  // Dark Reader's first pass over a big page's style takes a while, all in one go. Its own rough dark (its
  // "fallback": every surface on its dark, every text in its light) goes on first, so the page is drawn at once and
  // readable, and the pass runs just after that first paint. It comes off in the frame after the pass: style still
  // loading then has Dark Reader's own fallback (Zigzag's is apart from it, so Dark Reader never empties it early).
  const fallback = document.createElement('style');
  fallback.className = 'darkreader zigzag-dark-fallback';
  fallback.media = 'screen';
  const fallbackCSS = () => {
    const t = theme();
    return `html, body, body :not(iframe) { background-color: ${t.darkSchemeBackgroundColor} !important; `
      + `border-color: #776e62 !important; color: ${t.darkSchemeTextColor} !important; }`;
  };
  let started = 0;
  // Dark Reader's pass over the page has run, so its fixes are the ones on it. A pass still to come reads `fix()` when
  // it runs (`startSoon`), which is the choices as they are then.
  let passDone = false;
  // The page's first paint with something in it, which WebKit holds back until there's enough to show: the pass
  // waits for it, so it doesn't hold the paint back too.
  let painted = isTop ? performance.getEntriesByName('first-contentful-paint').length > 0 : true;
  const paintWaiters = [];
  if (!painted) {
    try {
      new PerformanceObserver((list, observer) => {
        if (!list.getEntriesByName('first-contentful-paint').length) return;
        observer.disconnect();
        painted = true;
        paintWaiters.splice(0).forEach((f) => f());
      }).observe({ type: 'paint', buffered: true });
    } catch (e) { painted = true; }
  }
  // Just after the page's first paint, else the next frame; a page that isn't being drawn (a tab behind others) gets
  // neither, so a little later regardless.
  const startSoon = () => {
    const run = ++started;
    const go = () => {
      if (run !== started || !darkened) return;
      started++;
      DarkReader.enable(theme(), fix());
      passDone = true;
      // Its pass done, the page's color is told again as it's drawn now.
      requestAnimationFrame(() => { if (darkened) { fallback.remove(); send(); } });
      setTimeout(() => { if (darkened) fallback.remove(); }, 1000);
    };
    if (painted) requestAnimationFrame(() => setTimeout(go, 0));
    else paintWaiters.push(() => setTimeout(go, 0));
    setTimeout(go, painted ? 150 : 1500);
  };
  const apply = (on) => {
    if (on === darkened) return;
    hold();
    darkened = on;
    passDone = false;
    started++;
    if (on) {
      dropPrepaint();
      fallback.textContent = fallbackCSS();
      const root = document.head || document.documentElement;
      if (root && fallback.parentNode !== root) root.appendChild(fallback);
      startSoon();
    } else {
      fallback.remove();
      DarkReader.disable();
    }
    send();
  };

  // MARK: The site's own dark ground and mark

  // The plain dark ground a page starts on while it's not known whether it's dark on its own (`prepaint`).
  const prepaint = document.createElement('style');
  prepaint.setAttribute('data-zigzag-dark', 'prepaint');
  prepaint.textContent = config.prepaint || '';
  const putPrepaint = () => {
    const root = document.documentElement;
    if (isTop && config.prepaint && root && prepaint.parentNode !== root) root.appendChild(prepaint);
  };
  const dropPrepaint = () => { if (prepaint.parentNode) prepaint.remove(); };

  // A site that marks its dark look on the root by script (a class of "dark", data-theme="dark") draws light until that
  // script has run. Seen setting one, the site's pages start with it (`config.marker`), so its dark style applies from
  // the first sheet. Only a mark the site was seen setting itself, and only where the root has none of its own yet; the
  // site touching it makes it the site's, and one the site never touches by a moment after the page has loaded is
  // taken off again and forgotten (the site's look doesn't use it any more).
  const markAttributes = ['data-color-mode', 'data-theme', 'data-bs-theme', 'data-mode', 'data-color-scheme', 'data-mantine-color-scheme'];
  const markClasses = ['dark', 'dark-mode', 'theme-dark', 'dark-theme'];
  const lightClasses = ['light', 'light-mode', 'theme-light', 'light-theme'];
  const marksOn = (root) => {
    const out = [];
    if (!root || !root.getAttribute) return out;
    for (const a of markAttributes) if ((root.getAttribute(a) || '').toLowerCase() === 'dark') out.push('attr:' + a + '=dark');
    for (const c of markClasses) if (root.classList.contains(c)) out.push('class:' + c);
    return out;
  };
  // What the page came with, before any script of its own ran.
  const servedMarks = isTop ? marksOn(document.documentElement) : [];
  // The mark Zigzag put on the root, while the site hasn't touched it.
  let markPut = null;
  // The site took it off without using it: said once, so it's forgotten.
  let markDropped = false;
  const markWatch = new MutationObserver((records) => {
    const root = document.documentElement;
    if (!markPut || !root) { markWatch.disconnect(); return; }
    if (markPut.cls) {
      // A light look the site asks for isn't held dark by the class left beside it.
      const light = lightClasses.some((c) => root.classList.contains(c));
      if (light) root.classList.remove(markPut.cls);
      // Another class changing (a font loader's) leaves the mark Zigzag's; the site taking it off, or setting the
      // classes it already has (adding its own mark again), makes it the site's.
      const after = records.map((r, i) => (i + 1 < records.length ? records[i + 1].oldValue : root.getAttribute('class')) || '');
      const touched = !root.classList.contains(markPut.cls)
        || records.some((r, i) => !(r.oldValue || '').split(/\s+/).includes(markPut.cls) || (r.oldValue || '') === after[i]);
      if (!light && !touched) return;
    }
    markWatch.disconnect();
    markPut = null;
  });
  const putMark = () => {
    const root = document.documentElement;
    const m = /^attr:([\w-]+)=dark$|^class:([\w-]+)$/.exec(config.marker || '');
    if (!root || !m) return;
    if (m[1]) {
      if (!markAttributes.includes(m[1]) || root.hasAttribute(m[1])) return;
      root.setAttribute(m[1], 'dark');
      markPut = { attr: m[1] };
    } else {
      if (!markClasses.includes(m[2]) || [...markClasses, ...lightClasses].some((c) => root.classList.contains(c))) return;
      root.classList.add(m[2]);
      markPut = { cls: m[2] };
    }
    markWatch.observe(root, { attributes: true, attributeOldValue: true, attributeFilter: [markPut.attr || 'class'] });
  };
  const releaseMark = () => {
    if (!markPut) return;
    markWatch.disconnect();
    hold();
    const root = document.documentElement;
    if (root) { if (markPut.attr) root.removeAttribute(markPut.attr); else root.classList.remove(markPut.cls); }
    markPut = null;
    markDropped = true;
  };
  // The mark the site's dark look set by script, for Zigzag to keep: "" for none, undefined until the page has loaded
  // (a script setting it may not have run) or while it's the one Zigzag put.
  const markNow = () => {
    if (markDropped) return '';
    if (markPut || document.readyState !== 'complete') return undefined;
    const set = marksOn(document.documentElement).filter((m) => !servedMarks.includes(m));
    return set.length ? set[0] : '';
  };

  // MARK: Is the page dark on its own?

  // Any color the page's computed style gives (rgb(), oklch(), lab(), color()...) as sRGB, by drawing it: a page's own
  // design system may be written in any of them.
  let ink = null;
  const known = new Map();
  const rgba = (text) => {
    if (!text) return null;
    if (known.has(text)) return known.get(text);
    try {
      if (!ink) ink = new OffscreenCanvas(1, 1).getContext('2d', { willReadFrequently: true });
      ink.clearRect(0, 0, 1, 1);
      ink.fillStyle = '#000';
      ink.fillStyle = text;
      ink.fillRect(0, 0, 1, 1);
      const d = ink.getImageData(0, 0, 1, 1).data;
      const c = { r: d[0], g: d[1], b: d[2], a: d[3] / 255 };
      if (known.size > 256) known.clear();
      known.set(text, c);
      return c;
    } catch (e) { return null; }
  };
  const lightness = (c) => (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) / 255;
  // An element's background, or the one it's fading to: halfway it still reads as the theme it's leaving.
  const ownBackground = (el, style) => {
    const fade = el.getAnimations().find((a) => a.transitionProperty === 'background-color');
    return rgba(fade ? fade.effect.getKeyframes().pop().backgroundColor : style.backgroundColor);
  };

  // A full-size element's: as wide as the window, from above the first points looked at (`top`) to the page's end.
  const coversPage = (el, top) => {
    const r = el.getBoundingClientRect();
    const page = document.documentElement;
    if (r.left > 1 || r.right < page.clientWidth - 1) return false;
    return r.top + scrollY <= top && r.bottom + scrollY >= page.scrollHeight - 1;
  };
  // Dark Reader's own test for a site with a dark theme of its own (its detector.ts, MIT): points across the window,
  // each one's background light or not, then the root and body. A see-through element is judged by what's drawn under
  // it (the first solid background at that point, #712), else by its text, as Dark Reader does.
  const drawsDark = () => {
    const rootStyle = getComputedStyle(document.documentElement);
    if (rootStyle.filter.includes('invert(1)') || /^(only )?dark( only)?$/.test(rootStyle.colorScheme)) return true;
    const w = innerWidth, h = innerHeight;
    const stepX = Math.floor(w / Math.min(4, Math.ceil(w / 256))), stepY = Math.floor(h / Math.min(4, Math.ceil(h / 256)));
    // Whether an element is in a layer over the page (fixed, or sticky over the whole window: an overlay, a bar), and
    // the opacity it's drawn at with its ancestors'.
    const layers = new Map();
    const layerOf = (el) => {
      if (!el || el === document.documentElement || el === document.body) return { over: false, opacity: 1 };
      if (layers.has(el)) return layers.get(el);
      const style = getComputedStyle(el);
      const parent = layerOf(el.parentElement);
      let over = parent.over || style.position === 'fixed';
      if (!over && style.position === 'sticky') {
        const r = el.getBoundingClientRect();
        over = r.left <= 1 && r.top <= 1 && r.right >= innerWidth - 1 && r.bottom >= innerHeight - 1;
      }
      const own = parseFloat(style.opacity);
      const layer = { over, opacity: parent.opacity * (isNaN(own) ? 1 : own) };
      layers.set(el, layer);
      return layer;
    };
    // A background drawn solid (90% or more, with its opacity) by an element in the page itself.
    const solid = (el, style) => {
      const layer = layerOf(el);
      if (layer.over) return null;
      const bg = ownBackground(el, style);
      return bg && bg.a * layer.opacity >= 0.9 ? bg : null;
    };
    // With nothing on the root, the body's background is drawn over the whole window, past a short body's end too.
    const rootBack = rgba(rootStyle.backgroundColor);
    const canvas = rootBack && rootBack.a === 0 && rootStyle.backgroundImage === 'none' ? document.body : null;
    const done = new Set();
    const stacks = [];
    for (let y = Math.floor(stepY / 2); y < h; y += stepY) {
      for (let x = Math.floor(stepX / 2); x < w; x += stepX) {
        const stack = document.elementsFromPoint(x, y);
        const el = stack[0];
        if (!el || done.has(el) || el.tagName.toLowerCase() === 'img') continue;
        done.add(el);
        stacks.push(stack);
        let surface = null, picture = false;
        for (const under of stack) {
          const style = under === document.documentElement ? rootStyle : getComputedStyle(under);
          surface = solid(under, style);
          if (surface) break;
          // A picture or gradient in the page: judged by the text over it, as Dark Reader does.
          if (style.backgroundImage !== 'none' && !layerOf(under).over) { picture = true; break; }
        }
        if (!surface && !picture && canvas && !stack.includes(canvas)) surface = solid(canvas, getComputedStyle(canvas));
        if (surface) {
          if (lightness(surface) > 0.6) return false;
        } else {
          const text = rgba((el === document.documentElement ? rootStyle : getComputedStyle(el)).color);
          if (!text || lightness(text) < 0.4) return false;
        }
      }
    }
    // A dark ground in the page under every point, down to its end, is what's seen, whatever the root and body paint.
    const ground = stacks.length ? stacks[0].find((e) => {
      if (e === document.documentElement || e === document.body) return false;
      const bg = solid(e, getComputedStyle(e));
      return bg && lightness(bg) < 0.5 && coversPage(e, Math.floor(stepY / 2));
    }) : null;
    if (ground && stacks.every((s) => s.includes(ground))) return true;
    const root = ownBackground(document.documentElement, rootStyle);
    const body = document.body ? ownBackground(document.body, getComputedStyle(document.body)) : { r: 0, g: 0, b: 0, a: 0 };
    if (!root || !body) return false;
    if (root.a === 0 && body.a === 0) {
      const text = rgba(rootStyle.color);
      if (text) return lightness(text) > 0.5;
    }
    const rootL = (1 - root.a) + root.a * lightness(root);
    return (1 - body.a) * rootL + body.a * lightness(body) < 0.5;
  };
  // Dark Reader's style, and Zigzag's ground: switched off to look at the page as it draws itself, and on again in
  // the same go, so nothing is drawn in between.
  const ownSheets = () => {
    const out = [];
    for (const s of document.styleSheets) {
      const node = s.ownerNode;
      if (node && node.classList && (node.classList.contains('darkreader') || node === prepaint)) out.push(s);
    }
    for (const s of document.adoptedStyleSheets || []) {
      try { if (s.cssRules[0] && s.cssRules[0].selectorText && s.cssRules[0].selectorText.startsWith('#__darkreader')) out.push(s); } catch (e) {}
    }
    return out.filter((s) => !s.disabled);
  };
  // On the page while Zigzag switches its own style (to look at the page, darken it or let go of it) and off again in the
  // same go (`release`): a switch would set off the page's own fades, and a fading background reads as the color it's
  // leaving. A slide or an opacity fade under way goes on; a fade of a color Dark Reader changes ends.
  // 'settled': every fade ends, for a look just after the site switched its theme (#134). 'look': any other look, which
  // leaves the page as it was, so ::before and ::after, half of what the rule costs, are left out.
  const freeze = document.createElement('style');
  freeze.setAttribute('data-zigzag-dark', 'freeze');
  let held = '';
  const hold = (how = 'switch') => {
    const root = document.documentElement;
    if (!root || (freeze.isConnected && (how === 'look' || held !== 'look'))) return;
    held = how;
    // Reading a size brings the whole page's style up to date, so what the page changed before this still fades.
    void root.offsetHeight;
    freeze.textContent = (how === 'look' ? '* { ' : '*, *::before, *::after { ')
      + (how === 'settled' ? 'transition: none !important; }' : 'transition-duration: 0s !important; transition-delay: 0s !important; }');
    root.appendChild(freeze);
  };
  const release = () => {
    if (!freeze.isConnected) return;
    void document.documentElement.offsetHeight;
    freeze.remove();
  };
  // True when the page draws itself dark, false when light. `settled`: with its transitions ended (`hold`).
  const isDarkOnItsOwn = (settled) => {
    if (settled) hold('settled');
    return looksDark();
  };
  // A site's own dark mark on the root or body: a `dark` attribute (YouTube), a theme attribute set to dark, or a dark
  // theme class (Tailwind's `dark`, Twitch's `tw-root--theme-dark`). A light mark on either means it isn't one (#712).
  const themeMarks = [...markAttributes, 'color-scheme'];
  const darkClass = /^(dark|dark-mode|dark-theme|theme-dark)$|--theme-dark$/i;
  const lightClass = /^(light|light-mode|light-theme|theme-light)$|--theme-light$/i;
  const markOf = (el) => {
    if (!el || !el.getAttribute) return 0;
    let dark = false;
    const bare = el.getAttribute('dark');
    if (bare !== null && bare.toLowerCase() !== 'false') dark = true;
    for (const a of themeMarks) {
      const v = (el.getAttribute(a) || '').toLowerCase().trim();
      if (v === 'light') return -1;
      if (v === 'dark') dark = true;
    }
    for (const c of el.classList) {
      if (lightClass.test(c)) return -1;
      if (darkClass.test(c)) dark = true;
    }
    return dark ? 1 : 0;
  };
  const markedDark = () => {
    const root = markOf(document.documentElement), body = markOf(document.body);
    return root !== -1 && body !== -1 && (root === 1 || body === 1);
  };
  const looksDark = () => {
    const meta = document.querySelector('meta[name="color-scheme"]');
    if (meta) {
      const content = (meta.content || '').toLowerCase().trim();
      if (content === 'dark' || content === 'only dark') return true;
      if (content === 'light' || content === 'only light') return false;
    }
    // A dark mark the site set itself (not one Zigzag put there to start it on its own dark).
    if (!markPut && markedDark()) return true;
    const sheets = ownSheets();
    if (sheets.length) hold('look');
    sheets.forEach((s) => { s.disabled = true; });
    try { return drawsDark(); } finally { sheets.forEach((s) => { s.disabled = false; }); }
  };
  // Whether there's a page to look at: a body with something drawn in it, and some style of its own.
  const hasStyle = () => {
    if (document.querySelector('meta[name="color-scheme"]')) return true;
    if (document.documentElement.style.backgroundColor || (document.body && document.body.style.backgroundColor)) return true;
    for (const s of document.styleSheets) {
      const node = s.ownerNode;
      if (node && !(node.classList && node.classList.contains('darkreader')) && node !== prepaint) return true;
    }
    return false;
  };
  const styled = () => {
    const body = document.body;
    if (!body) return false;
    if (document.readyState === 'complete') return true;
    if (body.scrollHeight < 32 || body.clientHeight < 32 || !hasStyle()) return false;
    for (const child of body.children) if (!/^(SCRIPT|STYLE|LINK)$/.test(child.tagName)) return true;
    return false;
  };

  // `settled`: the site just switched its theme, so it's looked at as the theme ends up (`hold`).
  const check = (settled) => {
    try { if (!retired) decide(settled === true); } finally { release(); }
  };
  const decide = (settled) => {
    wanted = choice();
    // Not wanted, it's still looked at, for the bar above it: a page dark on its own gives it its dark (#134).
    // A dark app over an unpainted root and body is dark at both the top and middle; a light page with a dark top bar
    // (star-history.com) is light. Never `settled`: that would end the page's own fades.
    if (!wanted) { dropPrepaint(); releaseMark(); apply(false); if (styled()) native = looksDark() || !!quietDark(true); send(); return; }
    if (forced()) { native = null; apply(true); return; }
    if (styled()) { native = isDarkOnItsOwn(settled); dropPrepaint(); }
    // Until the page can be looked at it stays on its dark ground (`prepaint`), never white: Dark Reader goes to work
    // only on a page that needs it, not first on every page with a dark look of its own too.
    else if (native === null) { putPrepaint(); send(); return; }
    apply(native !== true);
    if (!darkened) spotsSeen = lightSpots();
    send();
  };

  // MARK: Telling Zigzag

  const hex = (c) => '#' + [c.r, c.g, c.b].map((v) => Math.round(v).toString(16).padStart(2, '0')).join('');
  const backgroundOf = (el) => {
    for (; el && el.nodeType === 1; el = el.parentElement) {
      const c = ownBackground(el, getComputedStyle(el));
      if (c && c.a > 0.6) return c;
    }
    return null;
  };
  // The page's color as it's drawn now, for the bar above it.
  const colorOf = () => {
    const body = document.body;
    // Before there's a body, the root has the ground the page starts on (`prepaint`).
    let c = backgroundOf(body || document.documentElement);
    // Nothing painted under a natively dark page: use its dark, not Dark Reader's.
    if (!c && native === true && !darkened) c = quietDark();
    if (!c) c = darkened || native === true ? rgba(theme().darkSchemeBackgroundColor) : { r: 255, g: 255, b: 255, a: 1 };
    // A page dark on its own whose root and body paint white or nothing (a dark app laid over them): the dark at its
    // top, else its middle, which is what's seen under the bar (#134). Only a quiet dark, not a button's green.
    if (native === true && !darkened && lightness(c) >= 0.5 && body) c = quietDark() || c;
    // Darkened, a light body is one Dark Reader didn't reach (a style sheet it couldn't read) under a page drawn
    // dark: the dark at its top, else Dark Reader's (#250).
    if (darkened && lightness(c) >= 0.5) c = quietDark() || rgba(theme().darkSchemeBackgroundColor);
    return hex(c);
  };
  // The quiet dark at the page's top, else its middle: what's seen under the bar. Not a button's green.
  // `both`: only when top and middle are both a quiet dark (returns the top's).
  const quietDark = (both) => {
    if (!document.body) return null;
    let found = null;
    for (const [x, y] of [[0.5, 0.02], [0.5, 0.5]]) {
      const el = document.elementFromPoint(innerWidth * x, innerHeight * y);
      const under = el ? backgroundOf(el) : null;
      const quiet = under && lightness(under) < 0.3 && Math.max(under.r, under.g, under.b) - Math.min(under.r, under.g, under.b) <= 48;
      if (quiet && !both) return under;
      if (!quiet && both) return null;
      if (quiet && !found) found = under;
    }
    return found;
  };
  // Whether the page's ground, and what's at the window's middle, are light; `spotsSeen`: as the last look left them.
  const lightSpots = () => [document.body, document.elementFromPoint(innerWidth / 2, innerHeight / 2)].map((el) => {
    const c = backgroundOf(el);
    return !!c && lightness(c) >= 0.5;
  });
  let spotsSeen = [];
  // Only the top page tells Zigzag; a frame's look is the page's business.
  const send = () => {
    if (!isTop || retired) return;
    // `looked`: whether checked yet; until then `native` is unset.
    const message = { darkened, native: native === true, color: colorOf(), site, wanted, looked: native !== null };
    if (native === true && !darkened) { const mark = markNow(); if (mark !== undefined) message.marker = mark; }
    const key = JSON.stringify(message);
    if (key === lastSent) return;
    lastSent = key;
    try { window.webkit.messageHandlers.zigzagDark.postMessage(message); } catch (e) {}
  };

  // MARK: When to look

  // The page is looked at again whenever its look may have changed, live, for as long as it's open (#134): a site
  // switching its theme with its own selector, an app drawing its dark over a white page after it has loaded, a
  // style sheet swapped. Never more than once a `delay` from the first change asking: a page changing all the time
  // is looked at as often as that, not once per change. A look asked for sooner than the one waiting takes its place.
  let checkTimer = 0, checkDue = 0, checkSettled = false;
  const checkSoon = (delay, settled) => {
    if (retired) return;
    if (settled) checkSettled = true;
    const due = performance.now() + delay;
    if (checkTimer && checkDue <= due) return;
    clearTimeout(checkTimer);
    checkDue = due;
    checkTimer = setTimeout(() => {
      checkTimer = 0;
      const s = checkSettled;
      checkSettled = false;
      if (s) { themeLooks.push(performance.now()); themeLooks.splice(0, themeLooks.length - 3); }
      check(s);
    }, delay);
  };
  // The site switched its theme (a class, data-theme, color-scheme or style on the root or body): looked at almost at
  // once, as the theme ends up, so Dark Reader takes over a page that went light, or steps aside for one that went
  // dark, before much of the other is drawn; and again a little later, for a site whose script finishes it in steps.
  // A page animating its background changes on every frame: after three looks in a second they're 400 ms apart, and the
  // bar is told the color in between. One that turns light where dark pages are wanted is looked at then, before it's
  // drawn white.
  const themeLooks = [];
  let settleTimer = 0, colorTimer = 0;
  const colorChanged = () => {
    colorTimer = 0;
    if (wanted && !darkened && lightSpots().some((light, i) => light && !spotsSeen[i])) checkSoon(0, true);
    else send();
  };
  const themeChanged = () => {
    const often = themeLooks.length === 3 && performance.now() - themeLooks[0] < 1000;
    checkSoon(often ? 400 : 40, true);
    if (often && !colorTimer) colorTimer = setTimeout(colorChanged, 40);
    clearTimeout(settleTimer);
    settleTimer = setTimeout(() => checkSoon(0, true), 700);
  };
  // Only a change that's about the look: a theme mark set, a class like "dark" or "theme-light" put on or taken off,
  // or the root's or body's own background, colors or color-scheme set inline. A site that sets a class or style on
  // its body as you scroll or open a menu isn't looked at again for it.
  const themeWord = /dark|light|theme|night|day|mode|scheme/i;
  const tokens = (text) => new Set((text || '').split(/\s+/).filter(Boolean));
  const declarations = (text) => {
    const out = new Map();
    for (const part of (text || '').split(';')) {
      const i = part.indexOf(':');
      if (i > 0) out.set(part.slice(0, i).trim().toLowerCase(), part.slice(i + 1).trim());
    }
    return out;
  };
  const lookProperty = /^(color|color-scheme|background|background-color)$|^--.*(color|bg|background|theme|surface|scheme|base)/;
  const aboutTheLook = (r) => {
    const now = r.target.getAttribute(r.attributeName);
    if (r.attributeName === 'class') {
      const was = tokens(r.oldValue), is = tokens(now);
      return [...was].some((t) => !is.has(t) && themeWord.test(t)) || [...is].some((t) => !was.has(t) && themeWord.test(t));
    }
    if (r.attributeName === 'style') {
      const was = declarations(r.oldValue), is = declarations(now);
      return [...new Set([...was.keys(), ...is.keys()])].some((k) => lookProperty.test(k) && was.get(k) !== is.get(k));
    }
    return r.oldValue !== now;
  };
  const themes = new MutationObserver((records) => { if (records.some(aboutTheLook)) themeChanged(); });
  const themeAttributes = ['class', 'style', 'dark', 'color-scheme', 'data-theme', 'data-color-mode', 'data-mode', 'data-bs-theme',
    'data-color-scheme', 'data-mantine-color-scheme'];
  const themeOptions = { attributes: true, attributeOldValue: true, attributeFilter: themeAttributes };
  // Dark Reader's own nodes and Zigzag's aren't the page changing.
  const ours = (node) => node.nodeType !== 1 || node === prepaint || node === freeze || node === fallback
    || (node.classList && node.classList.contains('darkreader')) || (node.getAttribute('name') || '') === 'darkreader';
  const theirs = (records) => records.flatMap((r) => (r.type === 'attributes' ? [r.target] : [...r.addedNodes, ...r.removedNodes]))
    .filter((n) => !ours(n));
  // What else can change the look: the body's own children (an app's root put in or swapped), and the head's style
  // sheets, their media and addresses, and its color-scheme and theme-color.
  const content = new MutationObserver((records) => { if (theirs(records).length) checkSoon(400); });
  const headLook = 'style, link[rel~="stylesheet" i], meta[name="color-scheme"], meta[name="theme-color"]';
  // A script, preload or icon put in the head changes no look by itself, only by what it draws. On a loaded, darkened
  // page, where a look costs most and no new view shows white, the look for it comes 2 s later.
  const headContent = new MutationObserver((records) => {
    const nodes = theirs(records);
    if (!nodes.length) return;
    const canWait = darkened && document.readyState === 'complete' && !nodes.some((n) => n.matches(headLook) || n.querySelector(headLook));
    checkSoon(canWait ? 2000 : 400);
  });
  let watchedBody = null;
  const watchBody = () => {
    if (document.body && document.body !== watchedBody) {
      watchedBody = document.body;
      themes.observe(watchedBody, themeOptions);
      content.observe(watchedBody, { childList: true });
    }
  };
  let watchedHead = null;
  const watchHead = () => {
    if (document.head && document.head !== watchedHead) {
      watchedHead = document.head;
      headContent.observe(watchedHead, { childList: true, subtree: true, attributes: true, attributeFilter: ['href', 'rel', 'media', 'disabled', 'content'] });
    }
  };
  // A fade of the root's or body's background, or of a custom property it may be drawn with, once it's done.
  addEventListener('transitionend', (e) => {
    if ((e.target === document.documentElement || e.target === document.body) && /^(background|color|all|--)/.test(e.propertyName)) checkSoon(30);
  }, true);
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') checkSoon(100); });
  // While the page comes in it's looked at just before each frame is drawn (`requestAnimationFrame` runs then), until
  // it has its style: the first look decides it in the frame its own colors would first show in.
  let decided = false;
  const beforeFrame = () => {
    if (decided) return;
    watchBody();
    watchHead();
    if (!wanted || forced()) { decided = true; return; }
    if (styled()) { decided = true; check(); return; }
    requestAnimationFrame(beforeFrame);
  };

  // No white page first: a page starts on a dark ground until it's looked at, its site's own dark if it was last
  // seen dark (with its own dark mark), else the dark Dark Reader draws white as. A forced one is darkened at once.
  if (wanted && forced()) { apply(true); release(); }
  else { if (wanted) { putPrepaint(); if (native === true) putMark(); } send(); }
  requestAnimationFrame(beforeFrame);
  if (document.documentElement) themes.observe(document.documentElement, themeOptions);
  document.addEventListener('DOMContentLoaded', () => { watchBody(); watchHead(); if ((!decided || !wanted) && styled()) { decided = true; check(); } });
  addEventListener('load', () => {
    decided = true;
    // A mark the site never touched isn't one its look uses now.
    if (markPut) setTimeout(() => { if (markPut) { releaseMark(); check(); } }, 2000);
    check();
    watchBody();
    watchHead();
    // An app that draws a light loading screen, then its own dark, by a style its watched parts don't show.
    for (const t of [600, 2000, 5000, 10000]) setTimeout(() => checkSoon(0), t);
  });
  // Come back to, the page says its state again though it's unchanged: Zigzag has heard another page's since.
  addEventListener('pageshow', (e) => { if (e.persisted) { lastSent = ''; check(); send(); } });
  // The look the page is asked for changed (the Mac's, or a site's choice): a site that follows it switches its theme.
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', themeChanged);

  window.__zigzagDark = {
    // Zigzag's choice changed (a setting, the site's own row, the Mac's appearance).
    set(config2) {
      const themeWas = JSON.stringify(config.theme);
      const fixWas = JSON.stringify(fix());
      Object.assign(config, config2);
      // The theme changed, or the fixes did (a page that changed its address without loading, a tab's first document
      // before its site's fixes were known): drawn again with them. Dark Reader takes fixes only when it's started
      // with them, and a pass still to come reads the new ones as they are then.
      if (darkened && passDone && (JSON.stringify(config.theme) !== themeWas || JSON.stringify(fix()) !== fixWas)) {
        DarkReader.enable(theme(), fix());
      }
      check();
    },
    check,
    state: () => ({ wanted, darkened, native, color: colorOf(), engine: 'darkreader', forced: forced(), plain: DarkReader.plain === true }),
    // The plain script, which steps aside for Dark Reader's (`retire`) once dark pages are wanted.
    plain: DarkReader.plain === true,
    retire() { retired = true; clearTimeout(checkTimer); themes.disconnect(); content.disconnect(); headContent.disconnect(); delete window.__zigzagDark; },
  };
})();
