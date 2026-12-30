import AppKit
import WebKit

enum WebKitSetup {
    /// Sites like Google refuse sign-in from "embedded" web views. A Safari version token
    /// (matching the installed Safari, since we run the same engine) makes us a real browser to them.
    nonisolated static let applicationNameForUserAgent = applicationName(safari: safariVersion)

    /// The installed Safari's major and minor version, like "26.2".
    nonisolated static let safariVersion: String = {
        let fallback = "26.0"
        let plist = URL(fileURLWithPath: "/Applications/Safari.app/Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist), let full = info["CFBundleShortVersionString"] as? String else { return fallback }
        let parts = full.split(separator: ".")
        return parts.count >= 2 ? "\(parts[0]).\(parts[1])" : (parts.first.map { "\($0).0" } ?? fallback)
    }()

    nonisolated static func applicationName(safari version: String) -> String { "Version/\(version) Safari/605.1.15" }

    /// The whole user agent a page here sends, for a request made outside a web view.
    nonisolated static let userAgent = userAgent(safari: safariVersion)

    /// A request for a background fetch from a site's host, sent as a page here would be, with no app name.
    nonisolated static func pageLikeRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    nonisolated static func userAgent(safari version: String) -> String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) \(applicationName(safari: version))"
    }

    /// Shares one user script's source between page processes on macOS 27 (Safari does, #485); older WebKit leaves
    /// each process a copy. What happens without the private call is in `WebKitPrivateAPI`.
    static func shareUserScriptSources() {
        WebKitPrivateAPI.shareUserScriptSources()
    }

    /// The one process pool every web view shares; WebKit otherwise makes one per web view (#653). Nil where WebKit
    /// has no `WKProcessPool`, and each configuration then keeps its own.
    static var processPool: AnyObject? { WebKitPrivateAPI.processPool }

    /// A configuration in the shared process pool; every web view Zigzag makes starts from one.
    static func newConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        share(configuration)
        return configuration
    }

    /// Puts this configuration in the shared process pool. Where WebKit no longer answers the deprecated property,
    /// it keeps its own pool instead of failing.
    static func share(_ configuration: WKWebViewConfiguration) {
        WebKitPrivateAPI.shareProcessPool(configuration)
    }

    /// What a page in this profile is made with: the profile's website data and its extensions.
    static func makeConfiguration(for profile: Profile) -> WKWebViewConfiguration {
        let configuration = newConfiguration()
        configure(configuration, for: profile)
        return configuration
    }

    /// A configuration WebKit hands over for an opened page (tab or pop-up) shares the opener's preferences object,
    /// so per-page changes (WebRTC switch, Disable Styles) would leak across sites. Gives each web view its own copy,
    /// identical otherwise, with developer-tools changes reset to WebKit's defaults; the page then applies its own
    /// settings. Feature flags apply as to any open page (`FeatureFlags`).
    static func separatePreferences(of configuration: WKWebViewConfiguration) {
        guard let own = configuration.preferences.copy() as? WKPreferences else { return }
        PageStyles.set(true, in: own)
        // A new page starts at the chosen frame rate, even when its opener was held near 60 fps.
        FeatureFlags.applyOwn(to: own)
        configuration.preferences = own
    }

    /// This page's media with sound waits for a click or key in it; muted media still plays. WebKit's per-page policy
    /// (`_WKWebsiteAutoplayPolicyAllowWithoutSound`), what Safari's Stop Media with Sound sets; where WebKit no longer
    /// answers it, the page keeps WebKit's default policy.
    static func autoplayWithoutSound(_ preferences: WKWebpagePreferences) {
        WebKitPrivateAPI.autoplayWithoutSound(preferences)
    }

    /// Sets a private WebKit preference by key (`_set<Key>:`) if it exists and differs (reading only where the getter
    /// exists too); where it is gone, the preference stays at WebKit's default.
    static func setIfAvailable(_ on: Bool, key: String, in preferences: WKPreferences) {
        WebKitPrivateAPI.setPreferenceIfAvailable(on, key: key, in: preferences)
    }

    /// Whether this WebKit has a private preference with this key.
    static func hasPreference(_ key: String) -> Bool {
        WebKitPrivateAPI.hasPreference(key)
    }

    /// WKWebView still goes Back on ⌫ (Forward on ⇧⌫) with no field focused; Safari and Chrome dropped that years
    /// ago.
    static func turnOffBackspaceNavigation(_ preferences: WKPreferences) {
        setIfAvailable(false, key: "backspaceKeyNavigationEnabled", in: preferences)
    }

    /// Applies our defaults. Popup configurations handed to us by WebKit already carry most of these.
    static func configure(_ configuration: WKWebViewConfiguration, for profile: Profile) {
        configuration.websiteDataStore = profile.store
        configuration.applicationNameForUserAgent = applicationNameForUserAgent
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.isFraudulentWebsiteWarningEnabled = true
        // PopupNotice decides which pop-ups open.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        #if DEBUG
        // Testing on video sites: nothing plays until clicked, so nothing makes a sound.
        if UserDefaults.standard.bool(forKey: "DebugNoAutoplay") { configuration.mediaTypesRequiringUserActionForPlayback = .all }
        #endif
        // WKWebView disables page-initiated Picture in Picture by default (Safari enables it), so sites like Bilibili
        // say they "don't support it" and View › Picture in Picture finds nothing. Pages still need a click.
        setIfAvailable(true, key: "allowsPictureInPictureMediaPlayback", in: configuration.preferences)
        turnOffBackspaceNavigation(configuration.preferences)
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.upgradeKnownHostsToHTTPS = true
        setIfAvailable(true, key: "developerExtrasEnabled", in: configuration.preferences)
        // The WebKit feature flags changed in Settings › Developer (#173), after Zigzag's own preferences above.
        FeatureFlags.apply(to: configuration.preferences)
        if profile.isHeadless { Headless.prepare(configuration) }
        if #available(macOS 15.4, *), configuration.webExtensionController == nil {
            configuration.webExtensionController = profile.extensions.controller
        }
        if configuration.userContentController.userScripts.isEmpty {
            for script in PageScripts.all + Reader.scripts { configuration.userContentController.addUserScript(script) }
            // Runs in its own world, invisible to the page.
            configuration.userContentController.add(PageMessages.shared, contentWorld: .defaultClient, name: "zigzagHover")
            configuration.userContentController.add(ScrollMessages.shared, contentWorld: .defaultClient, name: ScrollMessages.messageName)
            configuration.userContentController.add(PageMessages.shared, contentWorld: .defaultClient, name: "zigzagLinkClick")
            configuration.userContentController.add(PageMessages.shared, contentWorld: .defaultClient, name: "zigzagIcons")
            configuration.userContentController.add(PageMessages.shared, contentWorld: .defaultClient, name: FilePage.fileLinkMessage)
            configuration.userContentController.addUserScript(PasswordCapture.script)
            configuration.userContentController.add(PasswordCapture.shared, contentWorld: .defaultClient, name: PasswordCapture.messageName)
            configuration.userContentController.addUserScript(Autofill.script)
            configuration.userContentController.add(Autofill.shared, contentWorld: .defaultClient, name: Autofill.messageName)
            // A search sent from a site's own box teaches Site Search how that site searches.
            configuration.userContentController.addUserScript(SiteSearchLearning.script)
            configuration.userContentController.add(SiteSearchLearning.shared, contentWorld: .defaultClient, name: SiteSearchLearning.messageName)
            // Safari's key icon in sign-in fields, where WebKit lets an app draw it.
            if #available(macOS 27, *) { AutofillKeyIcon.install(in: configuration.userContentController) }
            configuration.userContentController.addUserScript(PageFrames.script)
            configuration.userContentController.add(PageFrames.shared, contentWorld: .defaultClient, name: PageFrames.messageName)
            // One passkey request at a time, where passkeys are the system's. Here, not with the tab's other passkey
            // script, so an extension's sign-in window and its pop-ups on a site have it too. It asks PageFrames' frames.
            if Passkeys.available { Passkeys.attachRequests(to: configuration.userContentController) }
            FramePacing.attach(to: configuration.userContentController)
            configuration.userContentController.addUserScript(PageVideos.script)
            configuration.userContentController.add(PageVideos.shared, contentWorld: .defaultClient, name: PageVideos.messageName)
            MediaSessionActions.attach(to: configuration.userContentController)
            CaptureSound.attach(to: configuration.userContentController)
            configuration.userContentController.addUserScript(SwipeAnswers.script)
            configuration.userContentController.addUserScript(PinchAnswers.script)
            configuration.userContentController.addUserScript(PageState.script)
            // The same note of what was a password, in the world AI apps read pages in (#214).
            configuration.userContentController.addUserScript(MCPPageScript.watch)
            configuration.userContentController.add(SwipeAnswers.shared, contentWorld: .defaultClient, name: SwipeAnswers.messageName)
            configuration.userContentController.add(PinchAnswers.shared, contentWorld: .defaultClient, name: PinchAnswers.messageName)
            ContentBlocker.attach(to: configuration)
            // Cookie consent pop-ups answered with no (#175), in Zigzag's own world, apart from ad blocking.
            CookieBanners.attach(to: configuration.userContentController)
            WebStoreButton.attach(to: configuration)
            AddonsStoreButton.attach(to: configuration)
            // Extension pages only: their uncaught errors go to the extensions log, so a page that stalls says why.
            configuration.userContentController.addUserScript(PageErrors.script)
            configuration.userContentController.add(PageErrors.shared, contentWorld: .page, name: PageErrors.messageName)
            configuration.userContentController.addUserScript(ExtensionPageErrors.script)
            configuration.userContentController.add(ExtensionPageErrors.shared, contentWorld: .page, name: ExtensionPageErrors.messageName)
            // An extension's own page in a frame on a site (1Password's sign-in banner, Bitwarden's autofill menu)
            // answers as Chrome's would, as its pages elsewhere do.
            configuration.userContentController.addUserScript(WKUserScript(
                source: "if \(ExtensionOrigin.pageCheck) {\n\(ExtensionBridgeScript.differences)\n}",
                injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
            configuration.userContentController.addScriptMessageHandler(FramedExtensionPopups.shared, contentWorld: .page, name: FramedExtensionPopups.messageName)
        }
        // Sites an extension lets message it get Chrome's name for that messaging; other pages get no `browser`.
        if #available(macOS 15.4, *) {
            let script = PageScripts.chromeRuntime(matching: profile.installs.externallyConnectablePatterns())
            PageScripts.replaceChromeRuntime(with: script, in: configuration.userContentController)
        }
        // With an extension that can capture tabs (Shazam), pages note where their Web Audio plays, so it can hear them.
        if #available(macOS 15.4, *), profile.installs.someEnabledExtensionDeclares("tabCapture"),
           !configuration.userContentController.userScripts.contains(BridgeTabCapture.routesScript) {
            configuration.userContentController.addUserScript(BridgeTabCapture.routesScript)
        }
        // Per-site third-party cookie choices: strict rules and the script that takes document.cookie away from
        // third-party frames where all cookies are blocked. After Zigzag's own scripts, which are only added once.
        SiteCookiePolicy.attach(to: configuration, profile: profile.id)
    }

    /// WebKit's tracking prevention keeps cookies from any site embedded in another, as Safari does by default. That
    /// breaks sign-ins that check quietly in a hidden frame: Teams' Assignments asks Microsoft's sign-in page whether
    /// you're signed in, hears no, and its Continue gives up without opening anything. Chrome and Arc send them, and
    /// so does Zigzag. Tracking prevention stays on: third-party cookies are blocked on a site until you've used it,
    /// and on sites you have used WebKit's own list still blocks known trackers. CFNetwork's cookie jar would drop a
    /// sign-in frame's first cookie from a site it has none for yet, so it takes those; without that, the artifact a
    /// site loads in a frame says the browser isn't supported. The trade-off is that on a site you've used, a
    /// third-party frame not yet classified can set a cookie even if its site was never opened on its own. The
    /// content blocker still stops trackers loading at all. Each store has its own setting, so each profile's is told
    /// once, when the profile is made. A site can override this in Site Controls or Settings › Privacy › Sites
    /// (`SiteCookiePolicy`); private windows keep their own store, untouched.
    static func scopeCrossSiteCookies(in store: WKWebsiteDataStore) {
        // Not public API, but how Safari's own "Prevent cross-site tracking" switch is made. On, as WebKit starts
        // it: the blocking below is only applied while statistics are on.
        let statistics = NSSelectorFromString("_setResourceLoadStatisticsEnabled:")
        if store.responds(to: statistics) {
            typealias SetEnabled = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(store.method(for: statistics), to: SetEnabled.self)(store, statistics, true)
        }
        guard WebKitPrivateAPI.supportsCookieExceptions else { return }
        // Third-party cookies wait for the site's first user interaction; WebKit's per-site list decides after.
        let blocking = NSSelectorFromString("_setThirdPartyCookieBlockingMode:onlyOnSitesWithoutUserInteraction:completionHandler:")
        if store.responds(to: blocking) {
            typealias SetMode = @convention(c) (AnyObject, Selector, Bool, Bool, @escaping @convention(block) () -> Void) -> Void
            unsafeBitCast(store.method(for: blocking), to: SetMode.self)(store, blocking, true, true) {}
        }
        // Which third-party cookies may be used is tracking prevention's decision; this only lets a permitted
        // frame's first cookie be stored, which CFNetwork would otherwise drop for a site it has none for.
        let accept = NSSelectorFromString("_setCookieAcceptPolicy:completionHandler:")
        let cookies = store.httpCookieStore
        if cookies.responds(to: accept) {
            typealias SetPolicy = @convention(c) (AnyObject, Selector, UInt, @escaping @convention(block) () -> Void) -> Void
            unsafeBitCast(cookies.method(for: accept), to: SetPolicy.self)(cookies, accept, HTTPCookie.AcceptPolicy.always.rawValue) {}
        }
    }
}

/// Small scripts injected into every page.
enum PageScripts {
    static var all: [WKUserScript] {
        // Picture in Picture lives in the site panel and View › Picture in Picture (⌥⌘P), not as a pill drawn over
        // videos: pages lay out their own players, and a pill placed from outside drifts off them.
        [WKUserScript(source: linkHover, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient), applePayMark,
         modifiedLinkClicks, ScrollMessages.script, iconWatch, FilePage.fileLinkClicks]
    }

    /// Tells the browser when the page changes its icon links, as GitHub does for dark mode, so the tab's icon follows (#386).
    static let iconWatch = WKUserScript(source: """
    (() => {
      if (!/^https?:$/.test(location.protocol)) return;
      const isIcon = (n) => n && n.localName === 'link' && /icon/i.test(n.getAttribute('rel') || '');
      let timer = 0;
      const tell = () => {
        clearTimeout(timer);
        timer = setTimeout(() => { try { window.webkit.messageHandlers.zigzagIcons.postMessage(''); } catch (e) {} }, 300);
      };
      const watch = () => {
        new MutationObserver((changes) => {
          if (changes.some((c) => isIcon(c.target) || [...c.addedNodes, ...c.removedNodes].some(isIcon))) tell();
        }).observe(document.head || document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ['href', 'rel', 'sizes', 'type'] });
      };
      if (document.head) watch(); else document.addEventListener('DOMContentLoaded', watch, { once: true });
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)

    /// ⌘-click on a web link is stopped before the page (#317); ⇧ and ⌥ reach the page and are reported, so the
    /// page's navigation right after becomes Zigzag Mini or a download (#322). A ⌘ or middle press on an anchor whose
    /// href was taken off on purpose puts back its `data-zigzag-href` for WebKit to follow (#517, docs/extensions.md).
    static let modifiedLinkClicks = WKUserScript(source: """
    (() => {
      if (!/^https?:$/.test(location.protocol)) return;
      // The web link clicked, unless it's editable, a download or a same-page anchor.
      const target = (e) => {
        const link = e.composedPath().find((n) => n instanceof Element && (n.localName === 'a' || n.localName === 'area') &&
                                              (n.hasAttribute('href') || n.hasAttribute('xlink:href')));
        if (!link || link.hasAttribute('download') || link.isContentEditable) return null;
        let url;
        try { url = new URL(link.getAttribute('href') ?? link.getAttribute('xlink:href'), document.baseURI); } catch (error) { return null; }
        if (!/^https?:$/.test(url.protocol)) return null;
        if (url.hash && url.href.split('#')[0] === location.href.split('#')[0]) return null;
        return url;
      };
      const tell = (url, e) => {
        try { window.webkit.messageHandlers.zigzagLinkClick.postMessage({ url: url.href, shift: e.shiftKey, alt: e.altKey }); } catch (error) {}
      };
      // A completed Look Up owns the click ending this press (#1086). Keep mouseup for the page,
      // but stop both native navigation and routers that use pushState. A fresh press always wins.
      let previewed = false;
      window.zigzagLinkPreviewOpened = () => { previewed = true; };
      addEventListener('click', (e) => {
        if (!e.isTrusted || e.button !== 0 || e.ctrlKey) return;
        if (previewed && e.detail > 0) {
          previewed = false;
          e.preventDefault();
          e.stopImmediatePropagation();
          return;
        }
        const url = target(e);
        if (!url) return;
        if (e.metaKey) { e.stopImmediatePropagation(); return; }
        if (e.shiftKey || e.altKey) tell(url, e);
      }, true);
      const restored = new WeakMap();
      addEventListener('mousedown', (e) => {
        if (!e.isTrusted) return;
        if (e.button === 0) previewed = false;
        if (!(e.button === 1 || (e.button === 0 && e.metaKey))) return;
        const link = e.composedPath().find((n) => n instanceof Element && n.localName === 'a' && n.hasAttribute('data-zigzag-href'));
        if (!link || !link.isConnected) return;
        const href = link.getAttribute('data-zigzag-href');
        try { if (!/^https?:$/.test(new URL(href, document.baseURI).protocol)) return; } catch (error) { return; }
        // The mark tells the page's own click handlers this press is the browser's.
        link.setAttribute('data-zigzag-modified', '');
        link.setAttribute('href', href);
        clearTimeout(restored.get(link));
        restored.set(link, setTimeout(() => {
          restored.delete(link);
          link.removeAttribute('data-zigzag-modified');
          if (link.getAttribute('href') === href && link.getAttribute('data-zigzag-href') === href) link.removeAttribute('href');
        }, 2000));
      }, true);
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient)

    /// The Apple Store checkout should show one Apple Pay mark (#235). WebKit gives Apple Pay only to Safari, so the
    /// store uses Apple's script for other browsers, adds `supports-applepay-ac` and writes the mark as text. Its
    /// option also has a `-webkit-named-image` logo only WebKit draws, so Zigzag showed both. Hide the logo in that
    /// case, as the store does on its button.
    static let applePayMark = WKUserScript(source: """
    (() => {
      const host = location.hostname;
      if (host !== 'apple.com' && !host.endsWith('.apple.com')) return;
      const style = document.createElement('style');
      style.textContent = 'html.supports-applepay-ac .rf-paymentoptions-image-applepay { background-image: none !important; }';
      (document.head || document.documentElement).appendChild(style);
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)

    /// Chrome's name for the messaging WebKit gives sites an extension lists (Resources/Extensions/chrome-runtime.js).
    static func chromeRuntime(matching patterns: [String: [String]]) -> WKUserScript {
        let json = (try? JSONSerialization.data(withJSONObject: patterns, options: .sortedKeys)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        // Every new tab asks with the same sites until an extension changes them: the script made last time is it.
        if let last = lastChromeRuntime, last.json == json { return last.script }
        let script = WKUserScript(source: chromeRuntimeSource.replacingOccurrences(of: "__PATTERNS__", with: json),
                                  injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)
        lastChromeRuntime = (json, script)
        return script
    }
    /// Web views are set up on the main thread only.
    nonisolated(unsafe) private static var lastChromeRuntime: (json: String, script: WKUserScript)?

    /// Once per controller: a popup shares its opener's, whose copy may name the sites from before an install.
    static func replaceChromeRuntime(with script: WKUserScript, in controller: WKUserContentController) {
        if controller.userScripts.contains(where: { $0 === script || $0.source == script.source }) { return }
        if !chromeRuntimeHead.isEmpty { OwnScripts.remove(from: controller) { $0.source.hasPrefix(chromeRuntimeHead) } }
        controller.addUserScript(script)
    }

    /// The script up to where the sites go: what every copy of it starts with.
    private static let chromeRuntimeHead = chromeRuntimeSource.components(separatedBy: "__PATTERNS__")[0]

    private static let chromeRuntimeSource: String = {
        guard let url = Bundle.main.url(forResource: "chrome-runtime", withExtension: "js") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }()

    /// Tells the browser which link the pointer is over, for the link preview in the corner.
    static let linkHover = """
    (() => {
      let current = null, link = null, pressed = null;
      const post = (body) => { try { window.webkit.messageHandlers.zigzagHover.postMessage(body); } catch (e) {} };
      const linkAt = (e) => e.target && e.target.closest ? e.target.closest('a[href], area[href]') : null;
      // The text a link reads as, laid out for the page: costly while the page's layout is dirty, so right-click
      // asks for it, when Pin Link and Bookmark Link need the name, never on every link the pointer crosses.
      const readable = (a) => ((a.getAttribute('aria-label') || a.innerText || a.textContent || '').trim().slice(0, 200));
      const remember = (a) => {
        if (a) post({ url: a.href, text: readable(a), quiet: true });
      };
      const send = (a) => {
        const url = a ? a.href : null;
        // Two links to one address can touch, a picture and its title: each has its own text.
        if (url === current && a === link) return;
        current = url;
        link = a;
        // The fast text is only for the preview and the rare menu that asks; right-click replaces it with the
        // readable text once, before the menu is chosen.
        const text = a ? ((a.getAttribute('aria-label') || a.textContent || '').trim().slice(0, 200)) : '';
        post(url ? { url, text } : '');
      };
      document.addEventListener('mouseover', (e) => {
        send(linkAt(e));
      }, true);
      // The pointer is the only thing that decides: every move shows the link under it, or nothing. A move that
      // lands anywhere but a link clears the preview, so it can't stay over a page that isn't a link.
      document.addEventListener('mousemove', (e) => {
        send(linkAt(e));
      }, true);
      document.addEventListener('mouseout', (e) => {
        const to = e.relatedTarget;
        const a = to && to.closest ? to.closest('a[href], area[href]') : null;
        if (!a) send(null);
      }, true);
      // A click can start a navigation before the page reports a mouseout, and moving away during the load then
      // leaves the pill showing the old address. Hide it as soon as the button goes down, and on the click itself.
      document.addEventListener('mousedown', (e) => {
        pressed = e.button === 2 || (e.button === 0 && e.ctrlKey) ? linkAt(e) : null;
        remember(pressed);
        send(null);
      }, true);
      // Only the menu from this press already has the readable title.
      document.addEventListener('contextmenu', (e) => {
        const a = linkAt(e);
        if (a !== pressed) remember(a);
        pressed = null;
      }, true);
      document.addEventListener('mouseup', () => { pressed = null; }, true);
      document.addEventListener('click', () => send(null), true);
      // The page can move under a still pointer, taking the link away without a mouse event.
      window.addEventListener('scroll', () => send(null), true);
      window.addEventListener('blur', () => { pressed = null; send(null); });
      window.addEventListener('pagehide', () => send(null));
    })();
    """

    /// Collects the page's declared icons, best first.
    static let iconLinks = """
    (() => {
      const links = Array.from(document.querySelectorAll('link[rel~="icon"], link[rel="shortcut icon"], link[rel="apple-touch-icon"], link[rel="apple-touch-icon-precomposed"]'));
      // On the web or in the page itself only (FaviconStore checks again): never file: or another scheme.
      return links.filter(l => /^(https?|data):/i.test(l.href))
        .map(l => ({ href: l.href, sizes: l.getAttribute('sizes') || '', rel: l.rel, type: l.type || '' }));
    })();
    """
}

/// The name of a handler a page's own scripts post to. A page can ask whether a name is there
/// (`'zigzagPageError' in window.webkit.messageHandlers`), so a fixed one says Zigzag on every site. Each gets a name
/// at random, made once per launch, and the script that posts to it carries the name (#804).
nonisolated enum PageBridgeName {
    /// A name for one handler, a property name in JavaScript: `_` and random hex digits.
    static func random() -> String { "_" + String(format: "%016llx", UInt64.random(in: 0 ... UInt64.max)) }
}

/// The page's own scrolls for Autohide: one report a frame, from the main frame only (#359). The script listens only
/// while Autohide is on for its page.
final class ScrollMessages: NSObject, WKScriptMessageHandler {
    static let shared = ScrollMessages()
    static let messageName = "zigzagScroll"

    static let script = WKUserScript(source: """
    (() => {
      if (window.__zigzagScroll) return;
      window.__zigzagScroll = true;
      // The person's own input: a wheel, trackpad or finger, a scrolling key, or the scroll bar held.
      let input = 0, keyInput = 0, pressed = false, dragged = false;
      const post = (message) => {
        try { window.webkit.messageHandlers.\(messageName).postMessage(message); } catch (e) {}
      };
      // A scrollbar release needn't scroll the page. If the last movement is still queued,
      // send the release after it in the same frame.
      const release = () => {
        pressed = false;
        if (dragged && !pending) post({dragEnded: true});
        dragged = false;
      };
      const reset = () => {
        pending = null; last = null; pressed = dragged = false;
        input = keyInput = 0;
      };
      const mark = () => { input = Date.now(); };
      const markKey = () => { input = keyInput = Date.now(); };
      const keys = new Set(['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End', ' ']);
      const options = { capture: true, passive: true };
      const listeners = {
        wheel: (event) => { if (event.isTrusted) mark(); },
        keydown: (event) => { if (event.isTrusted && keys.has(event.key)) markKey(); },
        // On the scroll bar, not a click on the page: a link that jumps somewhere is the page scrolling.
        mousedown: (event) => {
          const html = document.documentElement;
          if (event.isTrusted && (event.target === html || event.clientX >= html.clientWidth)) pressed = true;
        },
        mouseup: (event) => { if (event.isTrusted) release(); },
        blur: (event) => { if (event.isTrusted && event.target === window) release(); },
        pagehide: reset,
      };
      const root = document.scrollingElement || document.documentElement;
      const y = () => Math.max(0, window.scrollY || root.scrollTop || 0);
      // A field has the focus: the bar stays where it is while the person types (a page's own field counts too).
      const editing = () => {
        const el = document.activeElement;
        if (!el) return false;
        if (el.isContentEditable) return true;
        const tag = el.localName;
        return tag === 'input' || tag === 'textarea' || tag === 'select' || !!el.closest?.('[contenteditable=""], [contenteditable="true"]');
      };
      // `dy` is the page's own movement since the last report, without the browser's scrolls back (`__zigzagScrollBy`).
      let pending = null, frame = 0, last = null;
      let on = false;
      const report = (trusted) => {
        if (!on) return;
        const now = y();
        // `over` is how far the page is pulled past its top, springing back: the bar goes down with it (#1059).
        const next = { y: now, over: Math.max(0, -window.scrollY || 0), dy: last == null ? 0 : now - last, trusted, key: Date.now() - keyInput < 400, editing: editing(), dragging: pressed };
        last = now;
        if (pending) {
          // The last place is the one that counts; a real gesture anywhere in the frame still marks it.
          next.dy += pending.dy;
          next.trusted = next.trusted || pending.trusted;
          next.key = next.key || pending.key;
          next.dragging = next.dragging || pending.dragging;
        }
        pending = next;
        if (frame) return;
        frame = requestAnimationFrame(() => {
          frame = 0;
          const out = pending;
          pending = null;
          if (!out) return;
          post(out);
          if (out.dragging && !pressed) post({dragEnded: true});
        });
      };
      window.__zigzagScrollBy = (dy) => {
        const before = y();
        window.scrollBy({ top: dy, behavior: 'instant' });
        if (last != null) last += y() - before;
      };
      listeners.scroll = (event) => {
        const target = event.target;
        // A page's own elements scroll inside it all the time; only the page itself moves the bar.
        if (target !== document && target !== document.documentElement && target !== root) return;
        // A key's smooth scroll runs on a little after the key, and a dragged scroll bar for as long as it's held.
        if (pressed) dragged = true;
        report(pressed || Date.now() - input < 400);
      };
      // Listening only while the window's address bar is on Autohide: otherwise every wheel and scroll event of a
      // scroll was handed to this script for nothing.
      // The window may have turned reports on before this script ran (the controller says so as the page commits):
      // that setting is kept, and the listeners go on as the setter below would put them.
      const wanted = window.__zigzagAutohide === true;
      Object.defineProperty(window, '__zigzagAutohide', {
        configurable: true,
        get: () => on,
        set: (value) => {
          value = !!value;
          if (value === on) return;
          on = value;
          reset();
          for (const type in listeners) {
            if (on) window.addEventListener(type, listeners[type], options);
            else window.removeEventListener(type, listeners[type], options);
          }
        },
      });
      if (wanted) window.__zigzagAutohide = true;
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)

    /// Turns a page's reports on or off; a new document starts with them off.
    static func setReporting(_ on: Bool, in webView: WKWebView) {
        webView.evaluateJavaScript("window.__zigzagAutohide = \(on)", in: nil, in: .defaultClient, completionHandler: nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName,
              let webView = message.webView as? BrowserWebView, let tab = webView.owner,
              tab.webView === webView, let body = message.body as? [String: Any],
              let controller = webView.window?.windowController as? BrowserWindowController,
              let pane = controller.paneIndex(of: tab) else { return }
        if body["dragEnded"] as? Bool == true {
            controller.scrollBarDragEnded(inPane: pane, tab: tab)
            return
        }
        guard let y = (body["y"] as? NSNumber)?.doubleValue else { return }
        // The page reports CSS pixels. Keep the bar and its saved scroll position in window points.
        let scale = webView.pageZoom * webView.magnification
        controller.pageScrolled(to: CGFloat(y) * scale, by: (body["dy"] as? NSNumber).map { CGFloat($0.doubleValue) * scale },
                                trusted: (body["trusted"] as? Bool) ?? false,
                                editing: (body["editing"] as? Bool) ?? false,
                                dragging: (body["dragging"] as? Bool) ?? false,
                                key: (body["key"] as? Bool) ?? false,
                                inPane: pane, tab: tab)
        let over = CGFloat((body["over"] as? NSNumber)?.doubleValue ?? 0)
        controller.pageBounced(by: over * scale)
    }
}

/// Receives messages from our page scripts and routes them to the tab that sent them.
final class PageMessages: NSObject, WKScriptMessageHandler {
    static let shared = PageMessages()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let webView = message.webView as? BrowserWebView, let tab = webView.owner else { return }
        switch message.name {
        case "zigzagHover":
            if let body = message.body as? [String: Any], let url = (body["url"] as? String).flatMap(URL.init(string:)) {
                tab.hoveredLinkChanged(url, text: body["text"] as? String, quiet: body["quiet"] as? Bool == true)
            } else {
                let text = message.body as? String ?? ""
                tab.hoveredLinkChanged(text.isEmpty ? nil : URL(string: text))
            }
        case "zigzagLinkClick":
            guard let body = message.body as? [String: Any], let text = body["url"] as? String,
                  let url = URL(string: text) else { return }
            tab.modifiedClickFollowed(url, mini: body["shift"] as? Bool == true, download: body["alt"] as? Bool == true)
        case "zigzagIcons":
            guard message.frameInfo.isMainFrame, webView.owner === tab else { return }
            tab.pageIconsChanged()
        case FilePage.fileLinkMessage:
            let origin = message.frameInfo.securityOrigin
            guard message.frameInfo.isMainFrame, origin.protocol == FilePage.scheme, origin.host == FilePage.Kind.markdown.rawValue,
                  let body = message.body as? [String: Any], let url = (body["url"] as? String).flatMap(URL.init(string:)) else { return }
            tab.fileLinkClicked(url, newTab: body["newTab"] as? Bool == true, inFront: body["front"] as? Bool == true)
        default:
            break
        }
    }
}

/// A website's uncaught errors and failed promises, and requests it makes that fail, for the diagnostics record: so
/// "I click it and nothing happens" comes with the error the page hit. Only the message and the site, never the page's
/// address or data (`Diagnostics.clean`), at most a few per page, and nothing from a private window.
///
/// A development tab counts its page's errors and failed promises too (`Tab.pageErrorCount`, #141), every one of
/// them: past the few it describes, the page says only how many more there were, at most twice a second, so a page
/// that throws in a loop costs two small messages a second. It says so only where someone listens for it
/// (`counts(in:)`, a development tab's pages): on every other page the script stops at those few, as it always has.
final class PageErrors: NSObject, WKScriptMessageHandler {
    static let shared = PageErrors()
    nonisolated static let messageName = PageBridgeName.random()
    /// What a development tab's pages say how many more errors on (`counts(in:)`).
    nonisolated static let countName = PageBridgeName.random()

    static let script = WKUserScript(source: """
    (() => {
      if (!/^https?:$/.test(location.protocol)) return;
      let sent = 0, more = 0, waiting = 0;
      // The page's own timers may be stood in for (a test's fake clock): the real one, from before the page ran.
      const later = window.setTimeout.bind(window);
      const tell = () => { waiting = 0; const count = more; more = 0; try { window.webkit.messageHandlers.\(countName).postMessage(count); } catch (e) {} };
      const post = (kind, text) => {
        if (++sent > 8) {
          // Counted on only where a development tab listens.
          if (kind !== 'http' && window.webkit.messageHandlers.\(countName)) { more++; if (!waiting) waiting = later(tell, 500); }
          return;
        }
        try { window.webkit.messageHandlers.\(messageName).postMessage({ kind, text: String(text || '').slice(0, 300) }); } catch (e) {}
      };
      const where = (file, line) => { try { return ' (' + new URL(file).host + ':' + line + ')'; } catch (e) { return ''; } };
      window.addEventListener('error', (e) => { if (e.message) post('error', e.message + where(e.filename, e.lineno)); });
      window.addEventListener('unhandledrejection', (e) => post('rejection', (e.reason && (e.reason.message || e.reason.name)) || e.reason));
      const failed = new Set();
      // A cross-origin script can fail without a visible HTTP status. Its error doesn't bubble.
      window.addEventListener('error', e => {
        if (sent >= 8 || !e.isTrusted || !(e.target instanceof HTMLScriptElement)) return;
        try {
          const url = new URL(e.target.src);
          if (!/^https?:$/.test(url.protocol) || failed.has(url.host)) return;
          failed.add(url.host);
          post('http', 'Script from ' + url.host);
        } catch (e) {}
      }, true);
      try {
        new PerformanceObserver((list) => {
          for (const entry of list.getEntries()) {
            if (entry.responseStatus >= 500 || entry.responseStatus === 401 || entry.responseStatus === 403) {
              let host = ''; try { host = new URL(entry.name).host; } catch (e) {}
              const key = entry.responseStatus + ' ' + host;
              if (!failed.has(key)) { failed.add(key); post('http', entry.responseStatus + ' from ' + host); }
            }
          }
        }).observe({ type: 'resource', buffered: true });
      } catch (e) {}
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)

    /// How many errors a message the page describes stands for: one for an error or a failed promise, none for a
    /// request that failed.
    static func errors(in body: [String: Any]) -> Int {
        switch body["kind"] as? String {
        case "error", "rejection": 1
        default: 0
        }
    }

    /// How many more a page says there were, past the ones it described.
    static func more(_ body: Any) -> Int { max(0, min(body as? Int ?? 0, 100_000)) }

    /// Hears a development tab's pages say how many more errors there were.
    private final class Counter: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            (message.webView as? BrowserWebView)?.owner?.countPageErrors(PageErrors.more(message.body))
        }
    }
    private static let counter = Counter()
    /// The sets of scripts the counter is in, so it's put in once and taken out once.
    private static let counting = NSHashTable<WKUserContentController>.weakObjects()
    /// Per set of scripts, the web views listened to. A page and the pop-ups it opened share one set: the counter
    /// stays in it while any of them is a development tab's, rather than one that isn't taking it from one that is.
    private static let listened = NSMapTable<WKUserContentController, NSHashTable<WKWebView>>.weakToStrongObjects()

    /// Whether the counter is in a web view's set of scripts.
    static func isCounting(in webView: WKWebView) -> Bool { counting.contains(webView.configuration.userContentController) }

    /// A web view's pages are listened to for the count, or no longer: a development tab's are. The page script
    /// looks for the listener each time it would count, so a page already open follows at once.
    static func counts(in webView: WKWebView, _ on: Bool) {
        let controller = webView.configuration.userContentController
        let webViews = listened.object(forKey: controller) ?? NSHashTable<WKWebView>.weakObjects()
        if on { webViews.add(webView) } else { webViews.remove(webView) }
        listened.setObject(webViews, forKey: controller)
        let wanted = !webViews.allObjects.isEmpty
        guard wanted != counting.contains(controller) else { return }
        if wanted {
            controller.add(counter, contentWorld: .page, name: countName)
            counting.add(controller)
        } else {
            controller.removeScriptMessageHandler(forName: countName, contentWorld: .page)
            counting.remove(controller)
        }
    }

    /// Max error text kept for Diagnostics (and problem reports), quotes included.
    static let maxText = 300
    /// Page events kept per kind, so a page can't push Zigzag's own events out of the record.
    static let keptPerKind = 25

    /// The page's words in quotes, on one line, minus characters that could pass for Zigzag's own report lines
    /// (line breaks, controls, bidi marks, double spaces, quote marks). The page controls this text.
    static func noteText(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            guard kept.count < maxText - 2 else { break }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned, .privateUse: kept.append(" ")
            default: kept.append(scalar == "\"" ? "'" : scalar)
            }
        }
        let line = String(kept).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return "\"\(line)\""
    }

    /// Only a status or the word "Script" and a host. A missing script may have no status the page can read.
    static func requestNote(_ text: String) -> String? {
        let parts = text.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[1] == "from", parts[0] == "Script" || [401, 403].contains(Int(parts[0]) ?? 0) || (500..<600).contains(Int(parts[0]) ?? 0),
              !parts[2].isEmpty, parts[2].count <= 253, parts[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-:[]".contains($0)) }) else { return nil }
        return text
    }

    /// Only the tab's main document is logged; frames (ads) and unknown message kinds are ignored.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any], let kind = body["kind"] as? String,
              ["error", "rejection", "http"].contains(kind), let text = body["text"] as? String, let webView = message.webView else { return }
        (webView as? BrowserWebView)?.owner?.countPageErrors(Self.errors(in: body))
        let title = kind == "http" ? "Request failed" : kind == "rejection" ? "Page error (promise)" : "Page error"
        guard let detail = kind == "http" ? Self.requestNote(text) : Optional(Self.noteText(text)) else { return }
        Diagnostics.note(title, site: webView.url?.host() ?? message.frameInfo.securityOrigin.host, detail,
                         isPrivate: !webView.configuration.websiteDataStore.isPersistent, limit: Self.maxText, keepingLast: Self.keptPerKind)
    }
}

/// Uncaught errors and failed promises on an extension's own pages, as one line each in the extensions log: the
/// error's message and where it was thrown, nothing from the page's data. Ordinary websites never send these.
final class ExtensionPageErrors: NSObject, WKScriptMessageHandler {
    static let shared = ExtensionPageErrors()
    nonisolated static let messageName = PageBridgeName.random()

    static let script = WKUserScript(source: """
    (() => {
      if (!\(ExtensionOrigin.pageCheck)) return;
      const post = (kind, text) => { try { window.webkit.messageHandlers.\(messageName).postMessage(kind + ': ' + String(text).slice(0, 240)); } catch (e) {} };
      window.addEventListener('error', (e) => post('error', (e.message || '') + ' @ ' + (e.filename || '').split('/').pop() + ':' + (e.lineno || 0)));
      window.addEventListener('unhandledrejection', (e) => post('rejection', (e.reason && (e.reason.message || e.reason.name)) || e.reason));
      const failed = new Set();
      new PerformanceObserver((list) => {
        for (const entry of list.getEntries()) {
          if (entry.responseStatus >= 400 && !failed.has(entry.name)) { failed.add(entry.name); let host = '?'; try { host = new URL(entry.name).host; } catch (e) {} post('http ' + entry.responseStatus, host); }
        }
      }).observe({ type: 'resource', buffered: true });
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

    /// Extension pages are built from the extension's own setup, so they get this separately, once.
    static func attach(to configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        guard !controller.userScripts.contains(where: { $0.source == script.source }) else { return }
        controller.addUserScript(script)
        controller.removeScriptMessageHandler(forName: messageName, contentWorld: .page)
        controller.add(shared, contentWorld: .page, name: messageName)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard ExtensionOrigin.isExtensionScheme(message.frameInfo.securityOrigin.protocol), let text = message.body as? String else { return }
        let isPrivate = !(message.webView?.configuration.websiteDataStore.isPersistent ?? true)
        DebugRecording.record(.extensionPageError, isPrivate: isPrivate)
        ExtensionLog.write("page \(message.frameInfo.securityOrigin.host.prefix(8)) \(text)")
    }
}

/// action.openPopup() from an extension page framed on a site (webkit-differences.js), which WebKit won't accept from
/// a site's process (#248). Only the extension's own frame can post this.
final class FramedExtensionPopups: NSObject, WKScriptMessageHandlerWithReply {
    static let shared = FramedExtensionPopups()
    nonisolated static let messageName = PageBridgeName.random()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        let origin = message.frameInfo.securityOrigin
        guard ExtensionOrigin.isExtensionScheme(origin.protocol), !message.frameInfo.isMainFrame,
              let tab = (message.webView as? BrowserWebView)?.owner else {
            replyHandler(nil, "Not allowed")
            return
        }
        guard #available(macOS 15.4, *), let host = tab.extensionHost else {
            replyHandler("Extensions don't run here.", nil)
            return
        }
        replyHandler(host.openPopup(origin.host, from: tab), nil)
    }
}
