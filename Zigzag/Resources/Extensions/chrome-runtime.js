// A site an installed extension lets message it (its manifest's externally_connectable.matches) may call
// chrome.runtime.sendMessage(id, …), as sites written for Chrome do (claude.ai, to finish Claude's sign-in). WebKit
// offers that as browser.runtime, so on those sites alone it's offered under Chrome's name too, with Chrome's
// callbacks. Every other page is left as it was: no `chrome` that would make it think it's in Chrome.
// WebKit also gives every web page `browser.runtime`; only the sites above keep it (#551).
(() => {
  if (/^(webkit|chrome)-extension:/.test(location.protocol) || /^(webkit|chrome)-extension:/.test(String(self.origin))) return;
  const patterns = __PATTERNS__;   // extension ID -> the sites it lets message it
  // Chrome's match patterns ("https://*.claude.ai/*"): scheme, host (a leading "*." for any subdomain), path.
  const matches = (pattern) => {
    const m = /^(\*|https?):\/\/(\*|(?:\*\.)?[^/*]+)(\/.*)$/.exec(pattern);
    if (!m) return false;
    const [, scheme, host, path] = m;
    if (scheme === '*' ? !/^https?:$/.test(location.protocol) : location.protocol !== scheme + ':') return false;
    if (host !== '*') {
      const bare = host.replace(/^\*\./, '');
      if (!(location.hostname === bare || (host.startsWith('*.') && location.hostname.endsWith('.' + bare)))) return false;
    }
    const glob = new RegExp('^' + path.split('*').map((part) => part.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*') + '$');
    return glob.test(location.pathname + location.search);
  };
  // The extensions that let this page message them: a message for any other gets Chrome's answer at once.
  const reachable = Object.keys(patterns).filter((id) => patterns[id].some(matches));
  if (!reachable.length) {
    // WebKit sets it again as the page's other worlds start, so the slot stays and drops WebKit's object.
    const isWebKits = (value) => !!value && typeof value === 'object' && Object.keys(value).join() === 'runtime' &&
      !!value.runtime && typeof value.runtime.sendMessage === 'function';
    let own;
    const slot = { get: () => own, set: (value) => { if (!isWebKits(value)) own = value; }, configurable: true, enumerable: false };
    try { Object.defineProperty(window, 'browser', slot); } catch (e) { return; }
    // Chrome and Safari have no `browser` here at all, so `'browser' in window` is false. WebKit sets it again only
    // while the page's script worlds start, before the page's own scripts: once the page is parsed into, the slot
    // goes, keeping anything the page set itself. A WebKit object set after that is taken out again.
    const dropWebKits = () => {
      const now = Object.getOwnPropertyDescriptor(window, 'browser');
      if (now && 'value' in now && isWebKits(now.value)) delete window.browser;
    };
    let freed = false;
    const free = () => {
      if (freed) return;
      freed = true;
      observer.disconnect();
      const now = Object.getOwnPropertyDescriptor(window, 'browser');
      if (now && now.get === slot.get) {
        delete window.browser;
        if (own !== undefined) window.browser = own;
      }
      dropWebKits();
    };
    const observer = new MutationObserver(free);
    observer.observe(document, { childList: true, subtree: true });
    setTimeout(free, 0);
    document.addEventListener('DOMContentLoaded', dropWebKits, { once: true });
    return;
  }
  const runtime = window.browser && window.browser.runtime;
  if (!runtime || typeof runtime.sendMessage !== 'function') return;
  // Inside one of these extensions' own pages (Claude's side panel shows claude.ai in a frame), the site checks it's
  // framed by the extension as Chrome names it: chrome-extension://<id>. An install from before #668 has its pages at
  // WebKit's webkit-extension://<id>; the site reads Chrome's, and what it sends back to that page goes to WebKit's.
  // One added since is at Chrome's address already, and nothing here changes for it.
  const toChrome = (origin) => {
    const match = /^webkit-extension:\/\/([a-p]{32})$/.exec(origin || '');
    return match && reachable.includes(match[1]) ? 'chrome-extension://' + match[1] : origin;
  };
  const toWebKit = (origin) => (typeof origin === 'string' ? origin.replace(/^chrome-extension:\/\/([a-p]{32})$/, 'webkit-extension://$1') : origin);
  const ancestors = location.ancestorOrigins;
  if (window.parent !== window && ancestors && ancestors.length && toChrome(ancestors[0]) !== ancestors[0]) {
    const named = Object.freeze(Object.assign([...ancestors].map(toChrome), { contains: (o) => [...ancestors].map(toChrome).includes(o), item: (i) => toChrome(ancestors[i]) }));
    try { Object.defineProperty(Location.prototype, 'ancestorOrigins', { get: () => named, configurable: true }); } catch (e) {}
    const parent = window.parent;
    const standIn = new Proxy({}, {
      get(_, name) {
        if (name === 'postMessage') {
          return (message, target, transfer) => (target && typeof target === 'object'
            ? parent.postMessage(message, Object.assign({}, target, { targetOrigin: toWebKit(target.targetOrigin) }))
            : parent.postMessage(message, toWebKit(target), transfer));
        }
        const value = parent[name];
        return typeof value === 'function' ? value.bind(parent) : value;
      },
    });
    try { Object.defineProperty(window, 'parent', { get: () => standIn, configurable: true }); } catch (e) {}
  }
  if (window.chrome) return;
  // Chrome's sendMessage(extensionId?, message, options?, callback?): WebKit's takes no options, and refuses the call
  // outright when given some, so they're left out (they only say whether to include a TLS channel ID).
  const sendMessage = (...args) => {
    const callback = typeof args[args.length - 1] === 'function' ? args.pop() : null;
    const [first, second] = args;
    const toExtension = typeof first === 'string' && args.length >= 2;
    const call = toExtension ? [first, second] : [first];
    let result;
    // Sites try a list of extension IDs and take the one that answers (claude.ai, for Claude's builds). Chrome refuses
    // one that isn't installed at once; WebKit never answers, and the site would wait forever on the first.
    if (toExtension && !reachable.includes(first)) {
      result = Promise.reject(new Error('Could not establish connection. Receiving end does not exist.'));
    } else {
      try { result = runtime.sendMessage(...call); } catch (error) { result = Promise.reject(error); }
    }
    result = Promise.resolve(result);
    if (!callback) return result;
    // As Chrome does: a failure reaches the callback with nothing, and chrome.runtime.lastError says why, only
    // while the callback runs (sites check it to try the next extension).
    result.then((value) => callback(value), (error) => {
      lastError = { message: (error && error.message) || 'Could not establish connection. Receiving end does not exist.' };
      try { callback(undefined); } finally { lastError = undefined; }
    });
    return undefined;
  };
  let lastError;
  const chromeRuntime = { sendMessage };
  Object.defineProperty(chromeRuntime, 'lastError', { get: () => lastError, enumerable: true });
  if (typeof runtime.connect === 'function') chromeRuntime.connect = (...args) => runtime.connect(...args);
  Object.defineProperty(window, 'chrome', { value: Object.freeze({ runtime: Object.freeze(chromeRuntime) }), configurable: true });
})();
