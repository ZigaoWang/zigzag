import AppKit
import WebKit

/// Stops WebRTC from leaking the real IP address (#229): its connections bypass proxy and VPN proxy settings, and
/// WebKit hides only local addresses. With Settings › Privacy › Protect IP address from WebRTC on, pages get no
/// `RTCPeerConnection` except on sites allowed in Site Controls (Meet, Zoom, Teams, Discord). Off by default; then
/// only blocked sites lose it. Uses WKPreferences' private `peerConnectionEnabled`, set per page on navigation, so a
/// change takes a reload. If WebKit drops the switch while protection is on, pages get no WebRTC either, and Settings
/// says so, rather than every site silently keeping it. Private windows follow the setting and kept choices; anything
/// allowed there is for that tab only.
@MainActor
final class WebRTCProtection: NSObject, WKScriptMessageHandler {
    static let shared = WebRTCProtection()
    nonisolated static let messageName = PageBridgeName.random()
    private static let settingKey = "ProtectsIPFromWebRTC"
    private static let setter = NSSelectorFromString("_setPeerConnectionEnabled:")
    private static let getter = NSSelectorFromString("_peerConnectionEnabled")
    private static let preferenceKey = "peerConnectionEnabled"

    private static let hasSwitch: Bool = {
        let preferences = WKPreferences()
        return preferences.responds(to: setter) && preferences.responds(to: getter)
    }()

    #if DEBUG
    /// For tests: as if this WebKit had no switch.
    static var debugAvailability: Bool?
    #endif

    /// Whether WebKit still has the switch. Without it, WebRTC can't be allowed on one site, so it's blocked everywhere.
    static var isAvailable: Bool {
        #if DEBUG
        if let debugAvailability { return debugAvailability }
        #endif
        return hasSwitch
    }

    /// Stored with site permissions (`SitePermissions.defaults`). Off by default, and still on if WebKit takes the
    /// switch away.
    static var isOn: Bool {
        get { SitePermissions.defaults.bool(forKey: settingKey) }
        set { SitePermissions.defaults.set(newValue, forKey: settingKey) }
    }

    /// A kept Block first, as for every other permission; then the tab's own choice, the site's kept one and the
    /// setting. Without WebKit's switch there's no per-site choice to make: protection on keeps WebRTC from every page.
    nonisolated static func allows(protectionOn: Bool, kept: Bool?, here: Bool?, supported: Bool = true) -> Bool {
        guard supported else { return !protectionOn }
        if kept == false { return false }
        return here ?? kept ?? !protectionOn
    }

    /// Pages with no site (about:blank, file:, data:) follow the setting. AI apps don't read what you kept.
    static func allows(_ url: URL?, in tab: Tab?) -> Bool {
        allows(url, here: tab?.webRTCHere, readsKept: tab?.profile.getsYourData != false,
               profile: tab?.profile.id ?? Profile.defaultID)
    }

    /// With a tab's own choices (`Tab.webRTCHere`), as a pop-up keeps its opener's.
    static func allows(_ url: URL?, here choices: [String: Bool]?, readsKept: Bool = true, profile: UUID) -> Bool {
        guard isAvailable else { return !isOn }
        let origin = SiteOrigin.of(url)
        return allows(protectionOn: isOn,
                      kept: readsKept ? origin.flatMap { SitePermissions.webRTC(origin: $0, profile: profile) } : nil,
                      here: origin.flatMap { choices?[$0] })
    }

    /// Allow, Don't Allow, or Ask, like every other permission (#545): Ask is what a site with nothing kept reads, so
    /// its row can offer the same three as the rest.
    static func choice(origin: String, in tab: Tab?, profile: UUID) -> PermissionChoice {
        guard isAvailable else { return isOn ? .block : .allow }
        let kept = tab?.profile.getsYourData == false ? nil : SitePermissions.webRTC(origin: origin, profile: profile)
        if kept == false { return .block }
        if let here = tab?.webRTCHere[origin] { return here ? .allow : .block }
        if let kept { return kept ? .allow : .block }
        // Protection off: nothing to ask about, since every page gets it.
        return isOn ? .ask : .allow
    }

    /// The row's choices for `tab`. In a private window a kept Block can't be beaten by the tab's own Allow, so
    /// Block is all there is.
    static func choices(origin: String, in tab: Tab) -> [PermissionChoice] {
        if tab.isPrivate, tab.profile.getsYourData, SitePermissions.webRTC(origin: origin, profile: tab.profile.id) == false { return [.block] }
        return SitePermission.webRTC.choices
    }

    /// Ask in Site Controls for `tab`: its own answer goes, and outside a private window the site's kept one too.
    static func ask(origin: String, in tab: Tab) {
        tab.webRTCHere[origin] = nil
        forgetPutAway(origin: origin)
        if !tab.isPrivate { forget(origin: origin, profile: tab.profile.id) }
    }

    /// Ask: forgets the kept answer so the next attempt asks again, as the other permissions' Ask does.
    static func forget(origin: String, profile: UUID) {
        SitePermissions.setChoice(.ask, for: .webRTC, origin: origin, profile: profile)
    }

    /// Kept for the site, or in a private window for `tab` only. The site's pages in `tab` reload now; other tabs
    /// pick it up on their next load.
    /// `remember: false` holds the answer for `tab` only, as in a private window.
    static func choose(_ allowed: Bool, origin: String, in tab: Tab?, remember: Bool = true, profile: UUID) {
        let before = tab.map { allows(page(of: $0), in: $0) }
        keep(allowed, origin: origin, in: tab, remember: remember, profile: profile)
        guard let tab, SiteOrigin.of(page(of: tab)) == origin, let before, before != allows(page(of: tab), in: tab) else { return }
        Diagnostics.note("WebRTC", site: SiteOrigin.label(origin), allowed ? "allowed, reloaded" : "blocked, reloaded", isPrivate: tab.isPrivate)
        tab.reload()
    }

    private static func keep(_ allowed: Bool, origin: String, in tab: Tab?, remember: Bool = true, profile: UUID) {
        if let tab, tab.isPrivate || !remember {
            tab.webRTCHere[origin] = allowed
        } else {
            // Kept for the site now, so this tab's own answer gives way.
            tab?.webRTCHere[origin] = nil
            SitePermissions.setChoice(allowed ? .allow : .block, for: .webRTC, origin: origin, profile: profile)
        }
    }

    /// Each tab's web view has its own preferences (`WebKitSetup.separatePreferences`), so this only affects its own
    /// page.
    static func apply(to webView: WKWebView, for url: URL?, in tab: Tab?) {
        apply(to: webView, for: url, here: tab?.webRTCHere, profile: tab?.profile.id ?? Profile.defaultID)
    }

    static func apply(to webView: WKWebView, for url: URL?, here choices: [String: Bool]?, profile: UUID) {
        guard isAvailable else { return }
        WebKitSetup.setIfAvailable(allows(url, here: choices, profile: profile), key: preferenceKey, in: webView.configuration.preferences)
    }

    // MARK: Telling when a page tries

    /// When WebRTC is off, reports lookups of `RTCPeerConnection` (which stays undefined, as WebKit leaves it) so
    /// Zigzag can offer to allow the site. After a click (Join, Call) it asks; a lookup during load (Meet does this)
    /// is reported once per frame for a quiet notice (`notice(in:isMainFrame:)`). Does nothing when WebRTC is on.
    private static let script = """
    (() => {
      if ('RTCPeerConnection' in window) return;
      let told = false, noted = false;
      for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection']) {
        try {
          Object.defineProperty(window, name, {
            configurable: true, enumerable: false,
            get() {
              const active = navigator.userActivation?.isActive !== false;
              if (active ? !told : !noted) {
                if (active) told = true; else noted = true;
                try { window.webkit.messageHandlers.\(messageName).postMessage({}); } catch (e) {}
              }
              return undefined;
            },
            set(value) { Object.defineProperty(window, name, { value, writable: true, configurable: true, enumerable: true }); }
          });
        } catch (e) {}
      }
    })();
    """

    private static let marker = "/* zigzag webrtc */"
    private static let noSwitchMarker = "/* zigzag webrtc no switch */"

    /// No switch to turn WebRTC off per page: takes it away before the page's scripts can use it.
    private static let noSwitch = """
    (() => {
      for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection']) {
        try {
          const own = Object.getOwnPropertyDescriptor(window, name);
          if (!own) continue;
          if (own.configurable) delete window[name];
          else if (own.writable) window[name] = undefined;
        } catch (e) {}
      }
    })();
    """

    static func attach(to configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        guard isAvailable else {
            // Protection was on when WebKit took the switch away: take WebRTC away before the page runs.
            guard isOn, !controller.userScripts.contains(where: { $0.source.hasPrefix(noSwitchMarker) }) else { return }
            controller.addUserScript(WKUserScript(source: noSwitchMarker + "\n" + noSwitch, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: false, in: .page))
            return
        }
        guard !controller.userScripts.contains(where: { $0.source.hasPrefix(marker) }) else { return }
        controller.addUserScript(WKUserScript(source: marker + "\n" + script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        controller.add(shared, contentWorld: .page, name: messageName)
        PageGuard.attach(to: configuration)
        // Every connection the page makes, so a Block can close the ones that are up (#545). It passes the real
        // constructor through unchanged, so an allowed site sees no difference.
        if !controller.userScripts.contains(where: { $0.source.hasPrefix(trackerMarker) }) {
            controller.addUserScript(WKUserScript(source: trackerMarker + "\n" + tracker, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: false, in: .page))
        }
    }

    private static let trackerMarker = "/* webrtc peers */"
    /// Notes each `RTCPeerConnection` the page makes, weakly, so a Block can close it and refuse new ones. The
    /// constructor keeps its name, length, prototype, statics (`generateCertificate`), `instanceof` and subclasses, and
    /// reads as the native one. Its channel is `PageGuard`'s.
    private static let tracker = """
    (() => {
      // Read through the descriptor: with WebRTC off, a plain read is the lookup the script above reports.
      const own = Object.getOwnPropertyDescriptor(window, 'RTCPeerConnection');
      const P = own && own.value;
      if (typeof P !== 'function' || typeof WeakRef !== 'function') return;
      \(PageGuard.nativeLook)
      const peers = [];
      const close = P.prototype.close;
      let blocked = false;
      const RTCPeerConnection = function RTCPeerConnection(...args) {
        if (!new.target) throw new saved.TypeError("calling RTCPeerConnection constructor without new is invalid");
        if (blocked) throw new saved.DOMException('The request is not allowed by the user agent or the platform in the current context.', 'NotAllowedError');
        const peer = apply(saved.construct, Reflect, [P, args, new.target === RTCPeerConnection ? P : new.target]);
        try {
          for (let i = peers.length - 1; i >= 0; i--) if (!apply(saved.deref, peers[i], [])) apply(saved.splice, peers, [i, 1]);
          apply(saved.push, peers, [new saved.WeakRef(peer)]);
        } catch (e) {}
        return peer;
      };
      try {
        Object.defineProperty(RTCPeerConnection, 'prototype', { value: P.prototype, writable: false });
        Object.setPrototypeOf(RTCPeerConnection, Object.getPrototypeOf(P));
        for (const name of Object.getOwnPropertyNames(P)) {
          if (['length', 'name', 'prototype', 'arguments', 'caller'].includes(name)) continue;
          Object.defineProperty(RTCPeerConnection, name, Object.getOwnPropertyDescriptor(P, name));
        }
        P.prototype.constructor = RTCPeerConnection;
      } catch (e) {}
      looksNative(RTCPeerConnection, P);
      \(PageGuard.listen(to: [.blockWebRTC], body: trackerCommand))
      window.RTCPeerConnection = RTCPeerConnection;
      if (window.webkitRTCPeerConnection === P) window.webkitRTCPeerConnection = RTCPeerConnection;
    })();
    """

    private static let trackerCommand = """
    (command) => {
      if (command !== 'blockWebRTC') return;
      blocked = true;
      const up = apply(saved.splice, peers, [0, peers.length]);
      for (let i = 0; i < up.length; i++) {
        try { const peer = apply(saved.deref, up[i], []); if (peer) apply(close, peer, []); } catch (e) {}
      }
    }
    """

    /// Takes WebRTC away from a page open now, in every frame: the calls up close and new ones are refused, and the
    /// page's documents still to load get none (`apply`). A page that never had it is left alone.
    static func block(_ webView: WKWebView) {
        guard isAvailable else { return }
        PageGuard.run(.blockWebRTC, in: webView)
        // The caller already matched the page and profile. A popup can outlive its opener.
        WebKitSetup.setIfAvailable(false, key: preferenceKey, in: webView.configuration.preferences)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let webView = message.webView else { return }
        let tab = (webView as? BrowserWebView)?.owner.flatMap { $0.webView === webView ? $0 : nil }
        // Only ask right after a real click or key in this page; the page's own claim isn't trusted, and a click in
        // another page or window doesn't count. Otherwise show the quiet notice.
        guard PageInput.isRecent(in: webView) else {
            if let tab { Self.notice(in: tab, isMainFrame: message.frameInfo.isMainFrame) }
            return
        }
        // A frame with no site of its own (a sandboxed one) can't be named, so it doesn't get to ask.
        let frame = message.frameInfo.isMainFrame ? nil : SiteOrigin.of(message.frameInfo.securityOrigin)
        guard message.frameInfo.isMainFrame || frame != nil else { return }
        if let tab {
            Task { _ = await Self.offer(in: tab, frame: frame) }
        } else if let popup = PopupWindowController.all.first(where: { $0.webView === webView }) {
            // A call in a pop-up asks in its opener tab's window and follows its private choices.
            Task { _ = await Self.offer(in: popup, frame: frame) }
        }
    }

    /// "Use WebRTC for calls?" once per page while it's off. Allow keeps it for the site (a private window: the tab)
    /// and reloads. Returns whether it was allowed. `frame`: the frame that asks, when it isn't the page itself; one from
    /// another site is named, and its Allow is only ever for this tab.
    @discardableResult
    static func offer(in tab: Tab, frame: String? = nil) async -> Bool {
        guard let (origin, remember) = await ask(for: page(of: tab), frame: frame, in: tab) else { return false }
        guard SiteOrigin.of(page(of: tab)) == origin else { return false }
        choose(true, origin: origin, in: tab, remember: remember, profile: tab.profile.id)
        return true
    }

    /// For a pop-up, asked in its opener tab's window; Allow reloads the pop-up.
    @discardableResult
    static func offer(in popup: PopupWindowController, frame: String? = nil) async -> Bool {
        guard let tab = popup.permissionOpener, let (origin, remember) = await ask(for: popup.webView.url, frame: frame, in: tab, bringingForward: true) else { return false }
        keep(true, origin: origin, in: tab, remember: remember, profile: tab.profile.id)
        let webView = popup.webView
        guard SiteOrigin.of(webView.url) == origin else { return true }
        Diagnostics.note("WebRTC", site: SiteOrigin.label(origin), "allowed in a pop-up, reloaded", isPrivate: tab.isPrivate)
        apply(to: webView, for: webView.url, here: popup.webRTCChoices, profile: tab.profile.id)
        webView.reload()
        return true
    }

    /// Returns the allowed origin and whether Remember was checked, or nil.
    private static func ask(for here: URL?, frame: String?, in tab: Tab, bringingForward: Bool = false) async -> (String, Bool)? {
        guard isAvailable, !allows(here, in: tab), let origin = SiteOrigin.of(here) else { return nil }
        // Frames from other sites share one question a page, apart from the page's own: what you say to an ad isn't
        // said to the site.
        let isEmbedded = frame != nil && frame != origin, key = isEmbedded ? embeds(on: origin) : origin
        guard tab.permissionAnswers.answer(key: key, kind: kind) == nil,
              // Never asks again once you chose (Block or Don't Allow) or put the question away this session; Site
              // Controls has the switch.
              SitePermissions.webRTC(origin: origin, profile: tab.profile.id) == nil, !putAway.contains(key) else { return nil }
        // Once per page whatever the answer.
        tab.permissionAnswers.note(false, key: key, kind: kind)
        SitePermissions.noteAsked(.webRTC, origin: origin, isPrivate: tab.isPrivate, profile: tab.profile.id)
        hideNotice(in: tab)
        guard let controller = WindowManager.shared.promptHost(for: tab.host?.hostWindow) else { return nil }
        // Bring the asking window forward so the question isn't behind the pop-up.
        if bringingForward { controller.window?.makeKeyAndOrderFront(nil) }
        let profile = tab.profile.id
        let answer = await PermissionPrompt.ask(host: SitePermissions.askerName(frame: frame ?? origin, page: origin), origin: origin, answerKey: key, what: "WebRTC", symbol: "phone.fill", in: controller, tab: tab,
                                                title: String(localized: "Use WebRTC for calls", comment: "A site's permission question, without its question mark: WebRTC is off for the site (Settings › Privacy › Protect IP address from WebRTC), and it tried to start a call. WebRTC is a name: keep it as it is."),
                                                actions: [.deny, .allow],
                                                canRemember: !isEmbedded,
                                                rememberTitle: String(localized: "Remember for this site", comment: "Checkbox on the question to use WebRTC for calls on a site: keeps the answer for the site, so it isn't asked again."))
        // A newer choice in Settings or Site Controls takes precedence over this outstanding question.
        guard !tab.isClosed, tab.profile.id == profile,
              SitePermissions.webRTC(origin: origin, profile: profile) == nil, tab.webRTCHere[origin] == nil else { return nil }
        switch answer?.action {
        case "allow":
            // Remembered for the site; otherwise for this tab, since the page needs a reload to get it.
            return (origin, answer?.remember == true)
        case "deny":
            if answer?.remember == true { keep(false, origin: origin, in: tab, profile: tab.profile.id) }
            else if isEmbedded { putAway.insert(key) }
            return nil
        // Put away (×, Esc, navigated): not asked again until relaunch.
        default: putAway.insert(key)
        }
        return nil
    }

    /// What the question of frames from other sites on a site's pages goes under.
    private static func embeds(on origin: String) -> String { "\(origin)|embed" }

    /// Set to Ask, or reset: a question or notice you put away may come again, on the site's next load.
    static func forgetPutAway(origin: String) {
        putAway.subtract([origin, embeds(on: origin)])
        noticed.remove(origin)
    }

    /// Sites whose question or notice was dismissed without an answer this session.
    private static var putAway: Set<String> = []
    /// Shown once per site per session, since many sites probe WebRTC on every load (analytics, fingerprinting).
    private static var noticed: Set<String> = []

    private static let kind = "webRTC"
    private static let noticeKind = "webRTCNotice"

    // MARK: Saying so when a page tries on its own

    /// Only the main frame (not an ad's frame), once per load, not after the page asked, and never for a blocked site
    /// or one already noticed or dismissed this session.
    nonisolated static func notices(allowed: Bool, chosen: Bool?, isMainFrame: Bool, noticedHere: Bool, askedHere: Bool,
                                    putAway: Bool) -> Bool {
        !allowed && chosen != false && isMainFrame && !noticedHere && !askedHere && !putAway
    }

    /// "This site tried to use WebRTC, which you've blocked." with Allow for This Site (kept for the site, or the tab
    /// in a private window, then reloads). Logged to Diagnostics once per page even if the tab is in the background.
    /// Returns whether it was logged.
    @discardableResult
    static func notice(in tab: Tab, isMainFrame: Bool) -> Bool {
        let here = page(of: tab)
        guard isAvailable, let origin = SiteOrigin.of(here),
              notices(allowed: allows(here, in: tab),
                      chosen: tab.webRTCHere[origin] ?? SitePermissions.webRTC(origin: origin, profile: tab.profile.id),
                      isMainFrame: isMainFrame, noticedHere: tab.permissionAnswers.answer(key: origin, kind: noticeKind) != nil,
                      askedHere: tab.permissionAnswers.answer(key: origin, kind: kind) != nil,
                      putAway: putAway.contains(origin) || noticed.contains(origin))
        else { return false }
        tab.permissionAnswers.note(false, key: origin, kind: noticeKind)
        Diagnostics.note("WebRTC", site: SiteOrigin.label(origin), "blocked, the page tried to use it", isPrivate: tab.isPrivate)
        guard let controller = WindowManager.shared.window(of: tab),
              controller.promptShows(tab) else { return true }
        noticed.insert(origin)
        Toast.show(String(localized: "This site tried to use WebRTC, which you’ve blocked.", comment: "Notice over a page when WebRTC is off for it (Settings › Privacy › Protect IP address from WebRTC) and the page tried to use it, as a call site like Google Meet does. WebRTC is a name: keep it as it is."),
                   symbol: "phone",
                   action: (String(localized: "Allow for This Site", comment: "Button on the notice that a site tried to use blocked WebRTC: allows WebRTC for the site and reloads the page."), { [weak tab] in
                       guard let tab, SiteOrigin.of(page(of: tab)) == origin else { return }
                       choose(true, origin: origin, in: tab, profile: tab.profile.id)
                   }),
                   duration: 8, owner: noticeOwner, onClose: { putAway.insert(origin) }, in: controller)
        return true
    }

    /// Not the tab, which would match the translate offer's owner.
    private static let noticeOwner = NSObject()

    /// The question says the same and more.
    private static func hideNotice(in tab: Tab) {
        guard let controller = WindowManager.shared.window(of: tab) else { return }
        Toast.hide(for: noticeOwner, in: controller)
    }

    /// The shown page, or the pending one.
    private static func page(of tab: Tab) -> URL? { tab.webView?.url ?? tab.url }
}
