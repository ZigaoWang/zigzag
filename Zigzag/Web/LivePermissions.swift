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

    static func apply(_ permission: SitePermission, origin: String, to page: Page, allowed: Bool) {
        let webView = page.webView
        switch permission {
        case .camera: if !allowed { webView.setCameraCaptureState(.none) { } }
        case .microphone: if !allowed { webView.setMicrophoneCaptureState(.none) { } }
        case .location: allowed ? PageLocation.shared.allow(in: webView) : PageLocation.shared.block(in: webView)
        // A kept Block beats a tab's own answer, as for every other permission. Allowing it again waits for a load.
        case .webRTC:
            guard !allowed else { return }
            page.tab?.webRTCHere[origin] = nil
            WebRTCProtection.block(webView, in: page.tab)
        case .notifications: if !allowed { WebNotifications.shared.removeAll(origin: origin) }
        case .popups, .downloads, .apps, .screen: break
        }
        Diagnostics.note(permission.rawValue, site: SiteOrigin.label(origin), allowed ? "allowed on the open page" : "blocked on the open page",
                         isPrivate: page.isPrivate)
    }

    /// Every page open in the app, across its windows, Minis and pop-ups: a kept answer is the site's, wherever it is.
    static var openPages: [Page] {
        var tabs: [Tab] = []
        for controller in WindowManager.shared.controllers { tabs += controller.tabManager.allTabs }
        tabs += MiniWindowController.all.map(\.tab)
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

    /// Observes kept answers changing, for the life of the app: the one place that turns a stored change into a cut
    /// on the pages that are open. Called once at launch (`AppDelegate`), and by tests that need it.
    static func start() {
        guard token == nil else { return }
        token = SitePermissions.choiceChanged.observe { permission, origin in
            MainActor.assumeIsolated { keptAnswerChanged(permission, origin: origin) }
        }
    }

    private static var token: SignalToken?

    /// The stored answer changing: cut the open pages of that site on a Block, hand the right back on an Allow.
    static func keptAnswerChanged(_ permission: SitePermission, origin: String) {
        guard cutsLive(permission), let allowed = isAllowedNow(permission, origin: origin) else { return }
        apply(permission, origin: origin, allowed: allowed, to: openPages)
    }

    /// What the site is allowed now, as the page would see it on its next use. Nil for Ask, which ends nothing: the
    /// page keeps what it holds and is asked on its next request, as after Reset Permissions.
    static func isAllowedNow(_ permission: SitePermission, origin: String) -> Bool? {
        let choice = permission == .webRTC ? WebRTCProtection.choice(origin: origin, in: nil)
            : SitePermissions.choice(permission, origin: origin)
        switch choice {
        case .allow: return true
        case .block: return false
        case .ask: return nil
        }
    }
}

/// What reaches into an open page for a Block: the frames a page has, and a way to tell the guards installed at
/// document start (`WebRTCProtection`, `PageLocation`) to refuse. The guards' handle on `window` has a name and a key
/// made at launch, is hidden from enumeration and can't be replaced, so a page can neither find it by name nor call it.
@MainActor
final class PageGuard: NSObject, WKScriptMessageHandler {
    static let shared = PageGuard()

    enum Command: String { case blockWebRTC, blockLocation, allowLocation }

    /// The handles' names and the key, the same for every page this run.
    static let webRTCHandle = randomName()
    static let locationHandle = randomName()
    static let key = UUID().uuidString

    private static func randomName() -> String {
        "_" + String((0..<12).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })
    }

    /// Defines `name` on `window` as a hidden handle that runs `body(command)` when given the key.
    static func handle(_ name: String, body: String) -> String {
        """
        try {
          Object.defineProperty(window, '\(name)', {
            value: (key, command) => { if (key === '\(Self.key)') { (\(body))(command); } },
            enumerable: false, configurable: false, writable: false
          });
        } catch (e) {}
        """
    }

    private static let world = WKContentWorld.world(name: "PageGuardFrames")
    private static let messageName = "frame"
    private static let marker = "/* page guard frames */"

    /// Each frame says it's there, in a world of its own the page can't reach, so a Block can reach every frame.
    static func attach(to configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        guard !controller.userScripts.contains(where: { $0.source.hasPrefix(marker) }) else { return }
        let source = marker + "\ntry { window.webkit.messageHandlers.\(messageName).postMessage(0); } catch (e) {}"
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        controller.add(shared, contentWorld: world, name: messageName)
    }

    /// The frames seen for each web view since its main frame last loaded.
    private let frames = NSMapTable<WKWebView, NSMutableArray>.weakToStrongObjects()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let webView = message.webView else { return }
        let frame = message.frameInfo
        if frame.isMainFrame {
            frames.setObject(NSMutableArray(), forKey: webView)
            return
        }
        let list = frames.object(forKey: webView) ?? NSMutableArray()
        list.add(frame)
        if list.count > 64 { list.removeObject(at: 0) }
        frames.setObject(list, forKey: webView)
    }

    /// The page's main frame and every other frame seen in it.
    func frames(of webView: WKWebView) -> [WKFrameInfo?] {
        [nil] + ((frames.object(forKey: webView) as? [WKFrameInfo]) ?? [])
    }

    /// Tells the guards in every frame of `webView`.
    static func run(_ command: Command, in webView: WKWebView) {
        let handle = command == .blockWebRTC ? webRTCHandle : locationHandle
        let body = "const h = window[n]; if (typeof h === 'function') h(k, c); return true;"
        for frame in shared.frames(of: webView) {
            webView.callAsyncJavaScript(body, arguments: ["n": handle, "k": key, "c": command.rawValue], in: frame, in: .page) { _ in }
        }
    }
}
