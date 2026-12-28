import AppKit
import WebKit

/// A kept permission changing has to reach the page that is open now, not only the next one (#545). One place decides
/// what can be taken away while a page is open and how, so every way of changing an answer behaves the same: the Site
/// Controls row, Reset Permissions, or a question answered on the page.
///
/// A Block applies to the pages open now, in every frame, without a reload. Camera and microphone are held by the page,
/// so a Block ends the capture. Location and WebRTC are refused in the page by `PageGuard`, which is best effort for a
/// page determined to get around it; the kept Block is what holds from the page's next load. Notifications are the
/// system's, and a Block takes them away now. Pop-ups, downloads and apps to open are used at the moment of use, so
/// there is nothing held open to take away.
@MainActor
enum LivePermissions {
    /// Whether a change to this permission can take something away from a page that is already open.
    static func cutsLive(_ permission: SitePermission) -> Bool {
        switch permission {
        case .camera, .microphone, .location, .webRTC, .notifications: true
        case .popups, .downloads, .apps, .screen: false
        }
    }

    /// A page open now: a tab's, or a pop-up's, which follows its opener's own answers.
    struct Page {
        let webView: WKWebView
        /// The tab, or for a pop-up its opener, whose own answers (`Tab.webRTCHere`) the page follows.
        let tab: Tab?
        let isPrivate: Bool
        /// The tab's address while its web view has none yet.
        private let address: URL?

        init?(tab: Tab) {
            guard let webView = tab.webView else { return nil }
            self.webView = webView
            self.tab = tab
            self.isPrivate = tab.isPrivate
            self.address = tab.url
        }

        init(webView: WKWebView, opener: Tab?) {
            self.webView = webView
            self.tab = opener
            self.isPrivate = !webView.configuration.websiteDataStore.isPersistent
            self.address = nil
        }

        var url: URL? { webView.url ?? address }

        /// The profile whose answers the page reads and is cut by (#802): its tab's, or the profile whose store a
        /// pop-up's page was made in. A private pop-up with no opener reads the first profile's, as a private window
        /// reads kept answers and keeps nothing.
        var profileID: UUID { tab?.profile.id ?? Profiles.shared.profile(ofPage: webView).id }
    }

    /// The pages of `origin` among `pages`. Pages without an origin (file:, about:) keep nothing and are never cut.
    /// AI apps never read kept answers (`SitePermissions.kept`), so a change to one isn't theirs.
    static func pages(of origin: String, in pages: [Page]) -> [Page] {
        pages.filter { page in
            guard page.tab?.isClosed != true,
                  page.tab?.profile.getsYourData != false else { return false }
            return SiteOrigin.of(page.url) == origin
        }
    }

    /// Applies a kept answer to the pages of `origin` that are open now. `allowed` is what the site is allowed now;
    /// false means the right is taken away at once.
    static func apply(_ permission: SitePermission, origin: String, allowed: Bool, to pages: [Page]) {
        guard cutsLive(permission) else { return }
        for page in Self.pages(of: origin, in: pages) { apply(permission, origin: origin, to: page, allowed: allowed) }
    }

    /// `allowed` nil is Ask: nothing the page holds ends, and what a Block refused is asked about again.
    static func apply(_ permission: SitePermission, origin: String, to page: Page, allowed: Bool?) {
        let webView = page.webView
        // The answer given on the page goes with a Block, so Ask later asks rather than going back to it.
        if allowed == false { page.tab?.permissionAnswers.forget(permission.primaryKind, on: origin) }
        switch permission {
        case .camera: if allowed == false { webView.setCameraCaptureState(.none) { } }
        case .microphone: if allowed == false { webView.setMicrophoneCaptureState(.none) { } }
        case .location:
            if allowed == false {
                PageLocation.shared.block(in: webView)
            } else {
                PageLocation.shared.restore(in: webView, allowed: allowed, site: origin, profile: page.profileID)
            }
        // A kept Block beats a tab's own answer, as for every other permission. Allowing it again waits for a load.
        case .webRTC:
            guard allowed == false else { return }
            page.tab?.webRTCHere[origin] = nil
            WebRTCProtection.block(webView, in: page.tab)
        case .notifications:
            if allowed == false { WebNotifications.shared.removeAll(origin: origin, profile: page.profileID) }
            WebNotifications.shared.answerChanged(in: webView, origin: origin, profile: page.profileID)
        case .popups, .downloads, .apps, .screen: break
        }
        guard let allowed else { return }
        Diagnostics.note(permission.rawValue, site: SiteOrigin.label(origin), allowed ? "allowed on the open page" : "blocked on the open page",
                         isPrivate: page.isPrivate)
    }

    /// Every page open in the app, across its windows, Minis, installed apps and pop-ups: a kept answer is the site's,
    /// wherever it is.
    static var openPages: [Page] {
        var tabs: [Tab] = []
        for controller in WindowManager.shared.controllers { tabs += controller.tabManager.allTabs }
        tabs += MiniWindowController.all.map(\.tab) + WebAppWindowController.all.map(\.tab)
        var seen = Set<ObjectIdentifier>()
        var pages: [Page] = []
        for tab in tabs {
            guard let page = Page(tab: tab), seen.insert(ObjectIdentifier(page.webView)).inserted else { continue }
            pages.append(page)
        }
        for popup in PopupWindowController.all where seen.insert(ObjectIdentifier(popup.webView)).inserted {
            pages.append(Page(webView: popup.webView, opener: popup.opener))
        }
        return pages
    }

    /// Reset Permissions: every tab's own WebRTC answer for the site goes too.
    static func forgetTabAnswers(origin: String, in tabs: [Tab]) {
        for tab in tabs where tab.webRTCHere[origin] != nil { tab.webRTCHere[origin] = nil }
    }

    static var openTabs: [Tab] { openPages.compactMap(\.tab) }

    /// Observes kept answers and temporary grants changing, for the life of the app: the one place that turns a stored
    /// change into a cut on the pages that are open. Called once at launch (`AppDelegate`), and by tests that need it.
    static func start() {
        guard token == nil else { return }
        token = SitePermissions.choiceChanged.observe { permission, origin in
            MainActor.assumeIsolated { keptAnswerChanged(permission, origin: origin) }
        }
        temporaryToken = startTemporaryGrants(notifications: .shared)
    }

    /// A grant that expired while Zigzag was closed can still have notifications in Notification Center.
    /// Listen before the first sweep removes those grants from disk.
    static func startTemporaryGrants(notifications: WebNotifications) -> SignalToken {
        let observer = SitePermissions.temporaryEnded.observe { signal in
            MainActor.assumeIsolated { temporaryEnded(signal.0, origin: signal.1, profile: signal.2, notifications: notifications) }
        }
        SitePermissions.startTemporaryGrantExpiry()
        return observer
    }

    private static var token: SignalToken?
    private static var temporaryToken: SignalToken?

    /// The stored answer changing: cut the open pages of that site on a Block, hand the right back on an Allow, let
    /// them ask again on Ask, each page by its own profile's answer (#802), so a Block in one profile leaves the same
    /// site's pages in another as they were.
    static func keptAnswerChanged(_ permission: SitePermission, origin: String) {
        guard cutsLive(permission) else { return }
        for page in pages(of: origin, in: openPages) {
            apply(permission, origin: origin, to: page, allowed: isAllowedNow(permission, origin: origin, profile: page.profileID))
        }
    }

    /// A temporary grant ended or was revoked: a site key cuts the open pages of that origin in the same profile, while
    /// an embedded key (`page|embed:frame`) clears only that embedded permission's page-only answer on its host page.
    /// Screen sharing stops applying to new requests only, and an embedded key cuts nothing live: the embedded frame's
    /// own active capture, location and notifications use continues after expiry.
    static func temporaryEnded(_ permission: SitePermission, origin: String, profile: UUID, pages: [Page]? = nil,
                               notifications: WebNotifications = .shared) {
        let all = pages ?? openPages
        if origin.contains("|embed:") {
            let host = SitePermissions.pageOrigin(ofKey: origin)
            for page in Self.pages(of: host, in: all) where page.profileID == profile {
                page.tab?.permissionAnswers.forget(kind: permission.primaryKind, key: origin)
            }
            return
        }
        // Delivered notifications outlive their page, even when the last tab has closed.
        if permission == .notifications { notifications.removeAll(origin: origin, profile: profile) }
        for page in Self.pages(of: origin, in: all) where page.profileID == profile {
            page.tab?.permissionAnswers.forget(permission.primaryKind, on: origin)
            if permission == .notifications {
                notifications.answerChanged(in: page.webView, origin: origin, profile: profile)
            } else if cutsLive(permission) {
                apply(permission, origin: origin, to: page, allowed: false)
                apply(permission, origin: origin, to: page, allowed: nil)
            }
        }
    }

    /// What the site is allowed now in `profile`, as the page would see it on its next use: its own kept answer or an
    /// active one-day grant, never an embedded frame's, whose No ends nothing. Nil for Ask, which ends nothing either:
    /// the page keeps what it holds and is asked on its next request, as after Reset Permissions.
    static func isAllowedNow(_ permission: SitePermission, origin: String, profile: UUID) -> Bool? {
        if permission == .webRTC { return WebRTCProtection.choice(origin: origin, in: nil, profile: profile).allowed }
        return SitePermissions.effectiveAction(permission.primaryKind, origin: origin, profile: profile).map { $0 != "deny" }
    }
}

/// What reaches into an open page for a Block: the frames a page has, and a way to tell the guards installed at
/// document start (`WebRTCProtection`, `PageLocation`) to refuse. The guards listen on `window` for events named
/// from a secret made at launch; nothing is put on `window`, a page can't list another script's listeners, and the
/// events are sent from a world of Zigzag's own, so a page can neither see the channel nor use it.
@MainActor
final class PageGuard: NSObject, WKScriptMessageHandler {
    static let shared = PageGuard()

    enum Command: String, CaseIterable { case blockWebRTC, blockLocation, allowLocation, askLocation }

    /// The launch's secret. It's only ever in the guards' own script source and the events Zigzag sends.
    static let key = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()

    /// For a guard's script: runs `body(command)` in that guard's scope when Zigzag sends a command to this frame.
    /// On `window`, which a frame's first blank document hands on to the page that replaces it.
    static func listen(to commands: [Command], body: String) -> String {
        let commands = commands.map { "'\($0.rawValue)'" }.joined(separator: ", ")
        return """
        {
          const secret = '\(key)';
          const run = \(body);
          for (const command of [\(commands)]) {
            // The Block first: a page that breaks stopping the event can't stop it.
            window.addEventListener(secret + command, (event) => {
              run(command);
              try { apply(saved.stop, event, []); } catch (e) {}
            }, true);
          }
        }
        """
    }

    /// For a guard's script, at document start: `saved`, the built-ins the guard uses, taken before the page can hook
    /// them and called through `apply`; and `looksNative(wrapper, original)`, which makes `wrapper` read as
    /// `original` does, through a `Function.prototype.toString` that reads as native itself.
    static let nativeLook = """
    const saved = {
      apply: Reflect.apply, construct: Reflect.construct, call: Function.prototype.call,
      has: WeakMap.prototype.has, get: WeakMap.prototype.get, keep: WeakMap.prototype.set,
      mapSet: Map.prototype.set, mapDelete: Map.prototype.delete, mapForEach: Map.prototype.forEach, mapClear: Map.prototype.clear,
      push: Array.prototype.push, splice: Array.prototype.splice,
      deref: typeof WeakRef === 'function' ? WeakRef.prototype.deref : undefined,
      stop: typeof Event === 'function' ? Event.prototype.stopImmediatePropagation : undefined, setTimeout: window.setTimeout,
      setPrototypeOf: Object.setPrototypeOf, WeakRef: window.WeakRef, DOMException: window.DOMException,
      TypeError: TypeError, PositionError: window.GeolocationPositionError
    };
    const apply = saved.apply;
    const realToString = Function.prototype.toString;
    const nativeTexts = new WeakMap();
    const toString = { toString() {
      return apply(saved.has, nativeTexts, [this]) ? apply(saved.get, nativeTexts, [this]) : apply(realToString, this, arguments);
    } }.toString;
    apply(saved.keep, nativeTexts, [toString, apply(realToString, realToString, [])]);
    Object.defineProperty(Function.prototype, 'toString', { value: toString, writable: true, enumerable: false, configurable: true });
    const looksNative = (wrapper, original) => { apply(saved.keep, nativeTexts, [wrapper, apply(realToString, original, [])]); };
    """

    private static let world = WKContentWorld.world(name: "PageGuardFrames")
    private static let messageName = "frame"
    private static let marker = "/* page guard frames */"

    /// Each frame says it's there and when it goes, in Zigzag's own world, so a Block can reach every frame.
    static func attach(to configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        guard !controller.userScripts.contains(where: { $0.source.hasPrefix(marker) }) else { return }
        let source = marker + """

        (() => {
          const id = Math.random().toString(36).slice(2) + Date.now().toString(36);
          const post = (gone) => { try { window.webkit.messageHandlers.\(messageName).postMessage({ id, gone }); } catch (e) {} };
          post(false);
          addEventListener('pagehide', () => post(true));
          addEventListener('pageshow', (event) => { if (event.persisted) post(false); });
        })();
        """
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        controller.add(shared, contentWorld: world, name: messageName)
    }

    /// The frames in each web view's page now, by the id each gave itself.
    private let frames = NSMapTable<WKWebView, NSMutableDictionary>.weakToStrongObjects()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let webView = message.webView, let body = message.body as? [String: Any], let id = body["id"] as? String else { return }
        let gone = body["gone"] as? Bool ?? false
        let frame = message.frameInfo
        // A new main document: the frames of the last one are gone with it.
        if frame.isMainFrame {
            if !gone { frames.setObject(NSMutableDictionary(), forKey: webView) }
            return
        }
        let list = frames.object(forKey: webView) ?? NSMutableDictionary()
        if gone { list.removeObject(forKey: id) } else { list[id] = frame }
        frames.setObject(list, forKey: webView)
    }

    /// The page's main frame and every other frame in it now.
    func frames(of webView: WKWebView) -> [WKFrameInfo?] {
        [nil] + ((frames.object(forKey: webView)?.allValues as? [WKFrameInfo]) ?? [])
    }

    /// Tells the guards in every frame of `webView`.
    static func run(_ command: Command, in webView: WKWebView) {
        for frame in shared.frames(of: webView) { run(command, in: webView, frame: frame) }
    }

    /// Tells the guards in one frame of `webView`, its main frame for nil.
    static func run(_ command: Command, in webView: WKWebView, frame: WKFrameInfo?) {
        let body = "window.dispatchEvent(new Event(t)); return true;"
        webView.callAsyncJavaScript(body, arguments: ["t": key + command.rawValue], in: frame, in: world) { _ in }
    }
}
