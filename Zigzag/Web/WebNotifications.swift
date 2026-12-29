import AppKit
import UniformTypeIdentifiers
import UserNotifications
import WebKit
import os

/// Web notifications, for Gmail, Slack, Calendar and the like while their tab is open. WebKit gives an app's web
/// views no Notification API of its own, so a page script stands in for it and macOS shows what it posts. Sites
/// ask once, with Zigzag's own prompt, and only right after a click or a key; private windows never get them.
@MainActor
final class WebNotifications: NSObject, WKScriptMessageHandlerWithReply, UNUserNotificationCenterDelegate {
    static let shared = WebNotifications(systemKeys: {
        guard !AppDelegate.isHostingTests else { return [] }
        let center = UNUserNotificationCenter.current()
        // A request can move from pending to delivered while we look it up.
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
        return Set(pending).union(delivered)
    })
    nonisolated static let messageName = PageBridgeName.random()
    private static let category = "zigzag.web"

    /// What a delivered notification belongs to, so a click finds its tab and tells the page.
    private struct Entry {
        let tabID: UUID
        let origin: String
        /// The profile whose permission allowed it (#802), so a Block in one profile leaves the others' alone.
        let profile: UUID
        let id: String
        weak var webView: WKWebView?
        let frame: WKFrameInfo?
        let attempt = UUID()
        let posted: Date
    }

    private var entries: [String: Entry] = [:]
    // A replacement with the same tag can still be waiting for its icon while the old one is visible.
    private var preparing: [String: Entry] = [:]
    /// Sites whose question was put off in a tab (Esc): not asked again there this session.
    private var putOff: Set<String> = []
    /// macOS's own question came back without a yes: not asked again this launch.
    private var askedWithoutYes = false
    private var started = false

    /// Adds the page script, plus site answers in Zigzag's own world, so `Notification.permission` is right before
    /// page scripts run. The page only learns its own answer, never the list. Per web view: `alwaysDenies` for a page
    /// that may never show one (`alwaysDenies(_:)`).
    static func attach(to configuration: WKWebViewConfiguration, alwaysDenies: Bool, profile: UUID) {
        let controller = configuration.userContentController
        guard !controller.userScripts.contains(where: { $0.source.hasPrefix(marker) }) else { return }
        let decisions = alwaysDenies ? [:] : SitePermissions.notificationDecisions(profile: profile)
        controller.addUserScript(WKUserScript(source: answerSource(decisions: decisions), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        controller.addUserScript(WKUserScript(source: pageSource(alwaysDenies: alwaysDenies), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        controller.addScriptMessageHandler(shared, contentWorld: .page, name: messageName)
    }

    private static let marker = "/* zigzag notifications */"
    /// Holds the answers, isolated from the page's world.
    static let world = WKContentWorld.world(name: "zigzag-notifications")
    /// What the events between the two worlds are named after, new each launch: a page's own listeners hear them too, so
    /// a fixed name would say Zigzag on every site (#591).
    private static let event = PageBridgeName.random()

    /// Replaces `window.Notification`.
    static func pageSource(alwaysDenies: Bool) -> String {
        marker + "\n" + shim.replacingOccurrences(of: "__DENIED__", with: alwaysDenies ? "true" : "false")
            .replacingOccurrences(of: "__PAGE_CALLS__", with: PageCalls.runtime)
    }

    /// Sends the page script its own origin's answer (granted, denied or default) as an event when it asks.
    static func answerSource(decisions: [String: Bool]) -> String {
        let json = (try? JSONSerialization.data(withJSONObject: decisions)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return marker + """

        (() => {
          if (window.__zigzagNotificationAnswers) return;
          window.__zigzagNotificationAnswers = true;
          const decisions = \(json);
          const answer = () => {
            const origin = location.origin;
            const state = Object.prototype.hasOwnProperty.call(decisions, origin) ? (decisions[origin] ? 'granted' : 'denied') : 'default';
            try { window.dispatchEvent(new Event('\(event)' + state)); } catch (e) {}
          };
          window.addEventListener('\(event)ask', answer, true);
          answer();
        })();
        """
    }

    // MARK: Messages

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard message.name == Self.messageName, let body = message.body as? [String: Any], let kind = body["kind"] as? String,
              let webView = message.webView as? BrowserWebView, let tab = webView.owner else { return (nil, nil) }
        // Secure pages only, and frames only on the page's own site: an ad in a frame never gets to ask.
        guard let origin = Self.origin(of: message.frameInfo, in: webView) else { return (kind == "show" ? false : "denied", nil) }
        switch kind {
        case "state":
            return (permission(origin: origin, tab: tab), nil)
        case "request":
            // Noted answered or not, so Site Controls can offer the answer later: a question that goes before you
            // get to it (a click elsewhere, the page moving on) leaves no other way back.
            SitePermissions.noteAsked(.notifications, origin: origin, isPrivate: tab.isPrivate, profile: tab.profile.id)
            let state = permission(origin: origin, tab: tab)
            // Only right after your own click or key in this page: the page's word for it isn't trusted, and a click
            // in another page or window doesn't count for this one.
            guard state == "default", PageInput.isRecent(in: webView), !putOff.contains("\(tab.id)|\(origin)") else { return (state, nil) }
            let answer = await SitePermissions.requestNotifications(origin: origin, window: tab.host?.hostWindow, isPrivate: tab.isPrivate,
                                                                    tab: tab, profile: tab.profile.id)
            if answer == nil { putOff.insert("\(tab.id)|\(origin)") }
            // A private window asks, so the page isn't left waiting, but it still never shows one.
            return (answer.map { $0 && !Self.alwaysDenies(tab) ? "granted" : "denied" } ?? "default", nil)
        case "show":
            guard permission(origin: origin, tab: tab) == "granted", let id = body["id"] as? String, let title = body["title"] as? String else { return (false, nil) }
            let shown = await show(id: id, title: title, body: body["body"] as? String ?? "", tag: body["tag"] as? String ?? "",
                                   icon: (body["icon"] as? String).flatMap { URL(string: $0) }, silent: body["silent"] as? Bool == true,
                                   origin: origin, tab: tab, webView: webView, frame: message.frameInfo)
            return (shown, nil)
        case "close":
            if let id = body["id"] as? String {
                let matches: (Entry) -> Bool = { entry in
                    entry.id == id && entry.tabID == tab.id && entry.origin == origin && entry.profile == tab.profile.id
                }
                preparing = preparing.filter { !matches($0.value) }
                remove(entries.filter { matches($0.value) }.map(\.key))
            }
            return (true, nil)
        default:
            return (nil, nil)
        }
    }

    /// Never in a private window or for AI apps, whose notifications would land on your screen.
    static func alwaysDenies(_ tab: Tab) -> Bool { tab.isPrivate || !tab.profile.getsYourData }

    private func permission(origin: String, tab: Tab) -> String {
        if Self.alwaysDenies(tab) { return "denied" }
        return Self.state(SitePermissions.notifications(origin: origin, tab: tab, profile: tab.profile.id))
    }

    private static func state(_ allowed: Bool?) -> String { allowed.map { $0 ? "granted" : "denied" } ?? "default" }

    /// Set to Ask, or reset: a question put off in any tab may come again.
    func forgetPutOff(origin: String) { putOff = putOff.filter { !$0.hasSuffix("|\(origin)") } }

    /// The answer for `origin` changed: its page in `webView` hears it in every frame, since a page told no never asks
    /// again by itself, and a question put off there may come again.
    func answerChanged(in webView: WKWebView, origin: String, profile: UUID) {
        let tab = (webView as? BrowserWebView)?.owner
        if let tab { putOff.remove("\(tab.id)|\(origin)") }
        let state = Self.state(SitePermissions.notifications(origin: origin, tab: tab, profile: profile))
        for frame in PageGuard.shared.frames(of: webView) {
            webView.runOwnScript("window.dispatchEvent(new Event(name));", asFunction: true, arguments: ["name": Self.event + state],
                                 in: frame, world: Self.world)
        }
    }

    /// The frame's origin when it may use notifications: https (or http on this Mac), the page itself or a frame
    /// from the same origin.
    private static func origin(of frame: WKFrameInfo, in webView: WKWebView) -> String? {
        let security = frame.securityOrigin, host = security.host.lowercased()
        let local = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        guard security.protocol == "https" || (security.protocol == "http" && local), let origin = SiteOrigin.of(security) else { return nil }
        if frame.isMainFrame { return origin }
        return SiteOrigin.of(webView.url) == origin ? origin : nil
    }

    // MARK: Showing

    private func show(id: String, title: String, body: String, tag: String, icon: URL?, silent: Bool,
                      origin: String, tab: Tab, webView: WKWebView, frame: WKFrameInfo) async -> Bool {
        guard !AppDelegate.isHostingTests else { return false }
        // The tab you're looking at already shows what it would say, as in Safari.
        if NSApp.isActive, let controller = WindowManager.shared.keyController, controller.window?.isKeyWindow == true,
           let shown = controller.tabManager.selectedTab, controller.tabManager.panes(of: shown).contains(where: { $0 === tab }) {
            return true
        }
        return await deliver(id: id, tag: tag, origin: origin, tab: tab, webView: webView, frame: frame,
                             authorize: authorize, content: {
            let content = UNMutableNotificationContent()
            content.title = String(title.prefix(200))
            content.subtitle = SiteOrigin.label(origin)
            content.body = String(body.prefix(1000))
            content.threadIdentifier = origin
            content.categoryIdentifier = Self.category
            content.sound = silent ? nil : .default
            if let attachment = await attachment(icon: icon, fallback: tab.favicon, profile: tab.profile.id) { content.attachments = [attachment] }
            return content
        }, submit: { try await UNUserNotificationCenter.current().add($0) })
    }

    /// The grant can expire while macOS asks, while the icon loads or while the system adds the notification.
    /// A late reply from a replaced request must leave its successor alone.
    func deliver(id: String, tag: String, origin: String, tab: Tab, webView: WKWebView, frame: WKFrameInfo?,
                 authorize: @MainActor () async -> Bool, content: @MainActor () async -> UNMutableNotificationContent,
                 submit: @MainActor (UNNotificationRequest) async throws -> Void) async -> Bool {
        let profile = tab.profile.id, document = tab.documentCommits
        let key = "\(tab.id.uuidString)|\(profile)|\(origin)|" + (tag.isEmpty ? "id:\(id)" : "tag:\(tag)")
        let entry = Entry(tabID: tab.id, origin: origin, profile: profile, id: id, webView: webView, frame: frame, posted: Date())
        @MainActor func allowed() -> Bool {
            !tab.isClosed && tab.webView === webView && tab.documentCommits == document && tab.profile.id == profile
                && permission(origin: origin, tab: tab) == "granted"
        }
        guard allowed() else { return false }
        preparing[key] = entry
        defer { if preparing[key]?.attempt == entry.attempt { preparing[key] = nil } }
        guard await authorize(), preparing[key]?.attempt == entry.attempt, allowed() else { return false }
        let body = await content()
        guard preparing[key]?.attempt == entry.attempt, allowed() else { return false }
        preparing[key] = nil
        body.userInfo["zigzagAttempt"] = entry.attempt.uuidString
        entries[key] = entry
        if sweep != nil { postedDuringSweep[Site(profile: profile, origin: origin), default: []].insert(key) }
        trim()
        do {
            try await submit(UNNotificationRequest(identifier: key, content: body, trigger: nil))
            guard let current = entries[key] else {
                // Revocation or close ran before macOS finished adding it.
                withdraw([key])
                return false
            }
            guard current.attempt == entry.attempt else { return false }
            guard allowed() else { remove([key]); return false }
            return true
        } catch {
            if entries[key]?.attempt == entry.attempt { entries[key] = nil }
            return false
        }
    }

    // MARK: Extensions

    /// An extension's notification (`chrome.notifications`), titled with its name. Unlike a site's, it shows even
    /// with Zigzag in front: the extension isn't a tab you're looking at.
    func showForExtension(key: String, extensionID: String, name: String, title: String, message: String, context: String?, silent: Bool) async -> Bool {
        guard !AppDelegate.isHostingTests, await authorize() else { return false }
        let content = UNMutableNotificationContent()
        content.title = String(title.prefix(200))
        content.subtitle = name
        content.body = String(([message] + [context].compactMap { $0 }).joined(separator: "\n").prefix(1000))
        content.threadIdentifier = "extension:\(extensionID)"
        content.categoryIdentifier = Self.category
        content.sound = silent ? nil : .default
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: content, trigger: nil))
            return true
        } catch {
            return false
        }
    }

    /// An AI app asks for your sign-in (#607) while Zigzag isn't in front: a click only brings up the card, which
    /// has the answers. No actions of its own.
    func showForAIApps(key: String, title: String, stillAsked: () -> Bool) async {
        guard !AppDelegate.isHostingTests, await authorize(), stillAsked() else { return }
        let content = UNMutableNotificationContent()
        content.title = String(title.prefix(200))
        content.body = String(localized: "Open Zigzag to answer.", comment: "Body of the notification when an AI app asks for your sign-in to a site while Zigzag isn't in front. Clicking it shows the card with Allow and Don't Allow.")
        content.categoryIdentifier = Self.category
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: content, trigger: nil))
        // Answered on the card while it was being added.
        if !stillAsked() { clearForExtension(keys: [key]) }
    }

    func clearForExtension(keys: [String]) {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: keys)
        center.removePendingNotificationRequests(withIdentifiers: keys)
    }

    /// Asks macOS once, the first time a site you've allowed has something to show.
    private func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if !started {
            started = true
            center.delegate = self
            let category = UNNotificationCategory(identifier: Self.category, actions: [], intentIdentifiers: [], options: [.customDismissAction])
            center.setNotificationCategories([category])
        }
        return await mayNotify(status: { await center.notificationSettings().authorizationStatus },
                               ask: { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false })
    }

    /// macOS's answer, read each time: System Settings can change it while Zigzag runs.
    func mayNotify(status: () async -> UNAuthorizationStatus, ask: () async -> Bool) async -> Bool {
        switch await status() {
        case .authorized, .provisional: return true
        case .notDetermined where !askedWithoutYes:
            let granted = await ask()
            askedWithoutYes = !granted
            return granted
        default: return false
        }
    }

    /// The page's icon (or the site's own), as the picture beside the text.
    private func attachment(icon: URL?, fallback: NSImage?, profile: UUID) async -> UNNotificationAttachment? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WebNotifications", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var data: Data?, type = UTType.png
        // A data: icon is the page's own bytes; one on the web only from a public address (`IconAddress`), as
        // fetched by Zigzag, never from this Mac or its network. Otherwise the site's own icon stands in.
        let route = ProfileProxy.pageFetchRoute(profile: profile)
        var fetches = icon?.scheme?.lowercased() == "data"
        if let icon, !fetches { fetches = await IconAddress.mayFetch(icon, secureDNS: route.secureDNS) }
        if let icon, fetches {
            var request = URLRequest(url: icon, timeoutInterval: 4)
            request.setValue(WebKitSetup.applicationNameForUserAgent, forHTTPHeaderField: "User-Agent")
            // Read by the sandboxed picture helper and handed on as a PNG of its pixels, never as the site's bytes.
            // Through the profile's Secure DNS while it's in use there.
            let configuration = URLSessionConfiguration.cookieless
            configuration.proxyConfigurations = route.proxies
            let session = route.proxies.isEmpty ? Self.session : URLSession(configuration: configuration)
            defer { if session !== Self.session { session.finishTasksAndInvalidate() } }
            if let (bytes, response) = try? await session.data(for: request, delegate: IconRedirects(secureDNS: route.secureDNS)), bytes.count < 4_000_000,
               let mime = response.mimeType, let found = UTType(mimeType: mime), [UTType.png, .jpeg, .gif].contains(found),
               let picture = await SafePictures.shared.decode(bytes, maxSide: 256) {
                data = SafePictures.png(picture.image)
                type = .png
            }
        }
        if data == nil, let fallback, let tiff = fallback.tiffRepresentation {
            data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            type = .png
        }
        guard let data else { return nil }
        let file = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(type.preferredFilenameExtension ?? "png")
        guard (try? data.write(to: file)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "icon", url: file, options: [UNNotificationAttachmentOptionsTypeHintKey: type.identifier])
    }

    /// No cookies or cache: an icon is fetched like a stranger would.
    private static let session = URLSession(configuration: .cookieless)

    private func remove(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        keys.forEach { entries[$0] = nil }
        withdraw(keys)
    }

    private struct Site: Hashable {
        let profile: UUID
        let origin: String

        static func owner(of key: String) -> Site? {
            // The tag itself may contain pipes. Other notifications (extensions, AI apps) have no tab UUID.
            let parts = key.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
            guard parts.count == 4, UUID(uuidString: String(parts[0])) != nil,
                  let profile = UUID(uuidString: String(parts[1])),
                  parts[3].hasPrefix("id:") || parts[3].hasPrefix("tag:") else { return nil }
            return Site(profile: profile, origin: String(parts[2]))
        }
    }

    private let withdraw: ([String]) -> Void
    private let systemKeys: (@MainActor () async -> Set<String>)?
    private var revoked: Set<Site> = []
    private var sweep: Task<Void, Never>?
    private var postedDuringSweep: [Site: Set<String>] = [:]

    init(systemKeys: (@MainActor () async -> Set<String>)? = nil, withdraw: @escaping ([String]) -> Void = { keys in
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: keys)
        center.removePendingNotificationRequests(withIdentifiers: keys)
    }) {
        self.systemKeys = systemKeys
        self.withdraw = withdraw
        super.init()
    }

    /// Notifications from a site you've just turned off go too, in the profile whose answer changed (#802).
    @discardableResult
    func removeAll(origin: String, profile: UUID) -> Task<Void, Never>? {
        preparing = preparing.filter { $0.value.origin != origin || $0.value.profile != profile }
        remove(entries.filter { $0.value.origin == origin && $0.value.profile == profile }.map(\.key))

        // Notification Center can still show entries trimmed from memory or posted before a restart.
        // Batch a reset across sites and tabs, and repeat for any revocations during the lookup.
        guard let systemKeys else { return nil }
        let site = Site(profile: profile, origin: origin)
        revoked.insert(site)
        postedDuringSweep[site] = nil
        if let sweep { return sweep }
        let task = Task {
            defer {
                postedDuringSweep.removeAll()
                sweep = nil
            }
            while !revoked.isEmpty {
                let sites = revoked
                revoked.removeAll()
                let keys = await systemKeys()
                // A fresh grant can reuse a tag while macOS is answering. Keep the replacement.
                let stale = keys.filter { key in
                    guard let owner = Site.owner(of: key), sites.contains(owner) else { return false }
                    return postedDuringSweep[owner]?.contains(key) != true
                }
                if !stale.isEmpty { withdraw(Array(stale)) }
            }
        }
        sweep = task
        return task
    }

    private func trim() {
        guard entries.count > 200 else { return }
        let oldest = entries.sorted { $0.value.posted < $1.value.posted }.prefix(entries.count - 200).map(\.key)
        oldest.forEach { entries[$0] = nil }
    }

    // MARK: Answers from macOS

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let key = response.notification.request.identifier
        let attempt = response.notification.request.content.userInfo["zigzagAttempt"] as? String
        let dismissed = response.actionIdentifier == UNNotificationDismissActionIdentifier
        await MainActor.run { self.answered(key: key, dismissed: dismissed, attempt: attempt) }
    }

    /// A click brings its tab forward, wherever it is, then tells the page. Swiping it away just tells the page.
    func answered(key: String, dismissed: Bool, attempt: String? = nil) {
        // An extension's: it decides what a click does.
        if key.hasPrefix(SignInRequests.notificationPrefix) {
            if !dismissed { SignInRequests.shared.openedFromNotification() }
            return
        }
        if key.hasPrefix(BridgeNotifications.prefix) {
            if #available(macOS 15.4, *) { BridgeNotifications.answered(key: key, dismissed: dismissed) }
            return
        }
        let entry = entries[key]
        if let entry, let attempt, entry.attempt.uuidString != attempt { return }
        entries[key] = nil
        if !dismissed { bringForward(tabID: entry?.tabID ?? key.split(separator: "|").first.flatMap { UUID(uuidString: String($0)) }) }
        guard let entry, let webView = entry.webView else { return }
        let source = "const tell = \(PageCalls.find("notification")); if (tell) tell(id, type);"
        let arguments: [String: Any] = ["id": entry.id, "type": dismissed ? "close" : "click"]
        // A click counts as user activation, as in other browsers (the page may focus its window); a close or
        // dismissal doesn't.
        if dismissed {
            webView.runOwnScript(source, asFunction: true, arguments: arguments, in: entry.frame, world: .page)
        } else {
            webView.callAsyncJavaScript(source, arguments: arguments, in: entry.frame, in: .page, completionHandler: nil)
        }
    }

    /// The window with the tab: a browser window, an installed app's or a Mini's.
    private func bringForward(tabID: UUID?) {
        // These two activate Zigzag for their own window alone, so before anything else activates it.
        if let app = WebAppWindowController.all.first(where: { $0.tab.id == tabID }) { app.bringForward(); return }
        if let tabID, MiniWindowController.bringForward(tabID: tabID) { return }
        NSApp.activate()
        let tab = WindowManager.shared.openTabs.first { $0.id == tabID }
        // A Mini in a page comes up with the browser window it's over.
        let docked = MiniWindowController.all.first { $0.tab.id == tabID && $0.isDockedInPage }
        guard let controller = tab.flatMap({ WindowManager.shared.window(of: $0) }) ?? docked?.source else { return }
        if controller.window?.isMiniaturized == true { controller.window?.deminiaturize(nil) }
        controller.window?.makeKeyAndOrderFront(nil)
        if let tab {
            controller.tabManager.select(tab)
        } else if let mini = docked?.window, mini.isVisible {
            // Not while the sidebar covers it.
            mini.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: Page script

    /// `window.Notification`, the standard shape. Pages call it as they would in Safari or Chrome.
    private static let shim = """
    (() => {
      // Push (notifications while a site is closed) needs a push service Zigzag doesn't have. Saying so up front,
      // as Safari did before it had one, lets a site use ordinary notifications or hide its switch, instead of
      // offering push and then failing ("Couldn't turn on notifications").
      try { delete window.PushManager; } catch (e) {}
      try {
        if (window.ServiceWorkerRegistration) Object.defineProperty(ServiceWorkerRegistration.prototype, 'pushManager', { get() { return undefined; }, configurable: true });
      } catch (e) {}
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageName);
      if (!handler || !window.isSecureContext) return;
      // A frame written with document.open() (Cloudflare's Turnstile does) gets a new document in the same window,
      // and WebKit runs this again there: what's set up already stays, since setting it up again throws.
      const calls = __PAGE_CALLS__;
      if (calls.find('notification')) return;
      const denied = __DENIED__;
      const local = ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);
      let sameSite = window === window.top;
      if (!sameSite) { try { sameSite = window.top.location.origin === location.origin; } catch (e) {} }
      const usable = sameSite && (location.protocol === 'https:' || (location.protocol === 'http:' && local));
      // Per origin (scheme, host, port); only this origin's answer is sent, from Zigzag's world, before page scripts
      // run (WebNotifications.answerSource).
      let permission = !usable || denied ? 'denied' : 'default';
      const listen = EventTarget.prototype.addEventListener, tell = EventTarget.prototype.dispatchEvent, NativeEvent = Event;
      for (const state of ['granted', 'denied', 'default']) {
        listen.call(window, '\(event)' + state, () => { if (usable && !denied) permission = state; }, true);
      }
      tell.call(window, new NativeEvent('\(event)ask'));
      // Whether the page may ask is Zigzag's to decide, from your own click or key in it; nothing here says otherwise.
      const send = (body) => { try { return Promise.resolve(handler.postMessage(body)); } catch (e) { return Promise.resolve(null); } };
      const live = new Map();
      const page = Math.random().toString(36).slice(2, 10);
      let count = 0;
      const types = ['click', 'close', 'show', 'error'];

      class Notification extends EventTarget {
        #id; #title; #options; #handlers = {};
        constructor(title, options) {
          if (arguments.length === 0) throw new TypeError("Failed to construct 'Notification': 1 argument required, but only 0 present.");
          super();
          const o = options || {};
          this.#id = page + '-' + (++count);
          this.#title = String(title);
          let icon = '';
          if (o.icon) { try { icon = new URL(String(o.icon), document.baseURI).href; } catch (e) {} }
          this.#options = {
            body: o.body == null ? '' : String(o.body), tag: o.tag == null ? '' : String(o.tag), icon,
            silent: o.silent == null ? null : !!o.silent, data: o.data === undefined ? null : o.data,
            dir: o.dir || 'auto', lang: o.lang || '', badge: o.badge || '', image: o.image || '',
            requireInteraction: !!o.requireInteraction, renotify: !!o.renotify, timestamp: o.timestamp || Date.now()
          };
          for (const type of types) {
            this.addEventListener(type, (e) => { const f = this.#handlers[type]; if (typeof f === 'function') f.call(this, e); });
          }
          if (permission !== 'granted') { setTimeout(() => this.dispatchEvent(new Event('error')), 0); return; }
          const tag = this.#options.tag;
          if (tag) for (const [id, other] of live) if (other.tag === tag) live.delete(id);
          live.set(this.#id, this);
          send({ kind: 'show', id: this.#id, title: this.#title, body: this.#options.body, tag, icon, silent: this.#options.silent === true })
            .then((shown) => {
              if (shown) { this.dispatchEvent(new Event('show')); } else { live.delete(this.#id); this.dispatchEvent(new Event('error')); }
            });
        }
        get title() { return this.#title; }
        get body() { return this.#options.body; }
        get tag() { return this.#options.tag; }
        get icon() { return this.#options.icon; }
        get silent() { return this.#options.silent; }
        get data() { return this.#options.data; }
        get dir() { return this.#options.dir; }
        get lang() { return this.#options.lang; }
        get badge() { return this.#options.badge; }
        get image() { return this.#options.image; }
        get requireInteraction() { return this.#options.requireInteraction; }
        get renotify() { return this.#options.renotify; }
        get timestamp() { return this.#options.timestamp; }
        get actions() { return []; }
        get vibrate() { return []; }
        close() {
          if (!live.delete(this.#id)) return;
          send({ kind: 'close', id: this.#id });
          this.dispatchEvent(new Event('close'));
        }
        static get permission() { return permission; }
        static get maxActions() { return 0; }
        static requestPermission(callback) {
          const ask = permission === 'default' && usable && !denied
            ? send({ kind: 'request' }).then((answer) => { if (answer === 'granted' || answer === 'denied' || answer === 'default') permission = answer; return permission; })
            : Promise.resolve(permission);
          return ask.then((answer) => { if (typeof callback === 'function') { try { callback(answer); } catch (e) { setTimeout(() => { throw e; }); } } return answer; });
        }
        get onclick() { return this.#handlers.click || null; }
        set onclick(f) { this.#handlers.click = typeof f === 'function' ? f : null; }
        get onclose() { return this.#handlers.close || null; }
        set onclose(f) { this.#handlers.close = typeof f === 'function' ? f : null; }
        get onshow() { return this.#handlers.show || null; }
        set onshow(f) { this.#handlers.show = typeof f === 'function' ? f : null; }
        get onerror() { return this.#handlers.error || null; }
        set onerror(f) { this.#handlers.error = typeof f === 'function' ? f : null; }
      }
      Object.defineProperty(window, 'Notification', { value: Notification, writable: true, configurable: true, enumerable: false });
      // Clicked or swiped away in Notification Center: Zigzag tells the page here.
      calls.offer('notification', (id, type) => {
        const n = live.get(id);
        if (!n) return;
        if (type === 'close') live.delete(id);
        n.dispatchEvent(new Event(type, { cancelable: type === 'click' }));
      });
      // Sites that show theirs through a service worker registration get the same notifications.
      if (window.ServiceWorkerRegistration && !ServiceWorkerRegistration.prototype.showNotification) {
        ServiceWorkerRegistration.prototype.showNotification = function (title, options) {
          if (permission !== 'granted') return Promise.reject(new TypeError('No notification permission has been granted for this origin.'));
          new Notification(title, options);
          return Promise.resolve();
        };
        ServiceWorkerRegistration.prototype.getNotifications = function () { return Promise.resolve([]); };
      }
      // The answer may have changed since this window opened (allowed in another tab): ask for the current one.
      if (usable && !denied) send({ kind: 'state' }).then((state) => { if (state === 'granted' || state === 'denied' || state === 'default') permission = state; });
    })();
    """
}

/// Where Zigzag itself may fetch a page's icons from, or the styles Dark Pages reads. The fetch is Zigzag's, not the
/// page's, so it could go where a page's own requests can't reach unseen: this Mac (localhost), the network it's on (a
/// router's page, a printer), a link-local address. Only http and https to a public address, then, checked for every
/// address the name resolves to, and again for any redirect.
nonisolated enum IconAddress {
    /// Whether `url` may be fetched: http or https, on a host that's a public address or resolves only to them.
    /// `secureDNS`: through Secure DNS's tunnel (`PageFetchRoute`), so judged by name here and by address there.
    static func mayFetch(_ url: URL, secureDNS: Bool = false) async -> Bool {
        if secureDNS { return mayFetchByName(url) }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host(percentEncoded: false), isPublicName(host) else { return false }
        if let literal = bytes(of: host) { return isPublic(literal) }
        let addresses = await addresses(of: host)
        return !addresses.isEmpty && addresses.allSatisfy(isPublic)
    }

    /// Whether `url` may be fetched for a site's icon. A page picks its icon links, so an icon goes where a page's
    /// own styles go (`mayFetchForPage`): only http or https, and only to a public address by what its name resolves
    /// to, never to this Mac or a device on its network. A proxy in fake-IP mode answers every name from
    /// 198.18.0.0/15 itself, and its icons are fetched through it.
    static func mayFetchIcon(_ url: URL, proxied: Bool? = nil) async -> Bool {
        await mayFetchForPage(url, proxied: proxied)
    }

    /// The same by the address as written alone, never by what DNS answers. Only for a fetch through Secure DNS's tunnel,
    /// which checks the address it connects to (`ProxyTunnel.publicUsername`), or through a proxy that answers names
    /// itself (in fake-IP mode, Clash and the like, every name is 198.18.0.0/15), where a lookup here answers nothing or
    /// answers the proxy's address: a name judged on its own can answer anything.
    static func mayFetchByName(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host(percentEncoded: false), isPublicName(host) else { return false }
        // "127.0.0.1." is still an address.
        if let literal = bytes(of: host.trimmingCharacters(in: CharacterSet(charactersIn: "."))) { return isPublic(literal) }
        return true
    }

    /// Whether a page is itself on this Mac or its network, by its name or address alone (never by what the name
    /// resolves to, which its site picks): localhost, a .local name, 192.168.1.1. Its own icons may be there too.
    static func isLocal(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host(percentEncoded: false), !host.isEmpty else { return false }
        if !isPublicName(host) { return true }
        return bytes(of: host).map { !isPublic($0) } ?? false
    }

    /// Whether a page with a public-looking name is on this Mac or its network by what the name resolves to, as an
    /// office intranet's jira.company.com is to 10.x. Fake-IP proxy answers don't count: they stand for public sites.
    static func resolvesLocally(_ page: URL) async -> Bool {
        guard ["http", "https"].contains(page.scheme?.lowercased() ?? ""), let host = page.host(percentEncoded: false),
              isPublicName(host), bytes(of: host) == nil else { return false }
        let addresses = await addresses(of: host)
        return !addresses.isEmpty && addresses.allSatisfy { !isPublic($0) && !isFakeIP($0) }
    }

    /// Whether a page's name resolves only to this Mac (127.x, ::1), as a development name in /etc/hosts or a .test
    /// name from Valet or Herd does. An address as written is not judged here.
    static func resolvesToThisMac(_ page: URL, resolver: (@Sendable (String) -> [[UInt8]])? = nil) async -> Bool {
        guard ["http", "https"].contains(page.scheme?.lowercased() ?? ""), let host = page.host(percentEncoded: false),
              !host.isEmpty, bytes(of: host) == nil else { return false }
        let addresses = await addresses(of: host, resolver: resolver)
        return !addresses.isEmpty && addresses.allSatisfy(isLoopback)
    }

    /// 127.0.0.0/8, ::1, or 127.x carried in IPv6.
    private static func isLoopback(_ a: [UInt8]) -> Bool {
        if a.count == 4 { return a[0] == 127 }
        guard a.count == 16 else { return false }
        if a[0..<15].allSatisfy({ $0 == 0 }), a[15] == 1 { return true }
        return a[0..<10].allSatisfy({ $0 == 0 }) && a[10] == 0xff && a[11] == 0xff && a[12] == 127
    }

    /// Whether two addresses are on the same site, by registrable domain.
    static func sameSite(_ a: URL, _ b: URL) -> Bool {
        guard let one = a.host(percentEncoded: false)?.lowercased(), let other = b.host(percentEncoded: false)?.lowercased() else { return false }
        return sameSite(one, other)
    }

    /// The same for two hosts, in lowercase.
    static func sameSite(_ one: String, _ other: String) -> Bool {
        (PublicSuffix.registrableDomain(one) ?? one) == (PublicSuffix.registrableDomain(other) ?? other)
    }

    /// For fetches a page asks Zigzag to make for it, its styles (Dark Pages reads them) and its icons: checks every
    /// resolved address like `mayFetch`, except that a proxy fake-IP range address (198.18.0.0/15, never a LAN
    /// device) counts as the public site it stands for. `proxied`: whether the fetch uses a proxy (the profile's, set
    /// by an extension); nil checks system settings only. `secureDNS`: as for `mayFetch`.
    static func mayFetchForPage(_ url: URL, proxied: Bool? = nil, secureDNS: Bool = false) async -> Bool {
        if secureDNS { return mayFetchByName(url) }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host(percentEncoded: false), isPublicName(host) else { return false }
        if let literal = bytes(of: host) { return isPublic(literal) }
        let addresses = await addresses(of: host)
        // When only a proxy reaches the web, nothing resolves locally, so judge by name. Only behind a proxy: otherwise
        // a name that resolves to nothing could rebind to the local network a moment later.
        guard !addresses.isEmpty else {
            let behindProxy = proxied ?? ProxyCheck.anyProxy(for: url)
            return behindProxy && mayFetchByName(url)
        }
        return addresses.allSatisfy { isPublic($0) || isFakeIP($0) }
    }

    /// Whether a connection's remote address ("93.184.216.34:443", "[2606:2800::1]:443") is public, or a proxy's
    /// fake-IP stand-in for a public site, as `mayFetchForPage` allows.
    static func isPublicConnection(_ remote: String) -> Bool {
        var text = remote
        if text.hasPrefix("["), let end = text.firstIndex(of: "]") {
            text = String(text[text.index(after: text.startIndex)..<end])
        } else if text.filter({ $0 == ":" }).count == 1, let colon = text.firstIndex(of: ":") {
            text = String(text[..<colon])
        }
        if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
        guard let address = bytes(of: text) else { return false }
        return isPublic(address) || isFakeIP(address)
    }

    /// Lookups block on the network, so they get their own queue rather than Swift's shared threads. Answers are
    /// cached a minute and concurrent requests share one lookup.
    private static let lookups = DispatchQueue(label: "app.zigzag.icon-address", qos: .utility, attributes: .concurrent)
    private static let answers = OSAllocatedUnfairLock(initialState: [String: (addresses: [[UInt8]], at: Date)]())
    private static let underWay = OSAllocatedUnfairLock(initialState: [String: Task<[[UInt8]], Never>]())
    static let answerLifetime: TimeInterval = 60

    /// From the last minute's cache, a pending lookup, or a new one.
    static func addresses(of host: String, now: Date = Date(), resolver: (@Sendable (String) -> [[UInt8]])? = nil) async -> [[UInt8]] {
        let key = host.lowercased()
        if let kept = answers.withLock({ $0[key] }), now.timeIntervalSince(kept.at) < answerLifetime { return kept.addresses }
        let lookup = underWay.withLock { flights -> Task<[[UInt8]], Never> in
            if let running = flights[key] { return running }
            let task = Task.detached {
                let found = await withCheckedContinuation { (done: CheckedContinuation<[[UInt8]], Never>) in
                    Self.lookups.async { done.resume(returning: (resolver ?? resolve)(key)) }
                }
                answers.withLock { cache in
                    if cache.count > 256 { cache = cache.filter { now.timeIntervalSince($0.value.at) < answerLifetime } }
                    cache[key] = (found, now)
                }
                underWay.withLock { _ = $0.removeValue(forKey: key) }
                return found
            }
            flights[key] = task
            return task
        }
        return await lookup.value
    }

    /// Tests.
    static func forgetAnswers() { answers.withLock { $0 = [:] } }

    private static func isFakeIP(_ a: [UInt8]) -> Bool { a.count == 4 && a[0] == 198 && (18...19).contains(a[1]) }

    /// Single-label names (completed by the search domain) and home/office network suffixes are never public.
    static func isPublicName(_ host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        guard !name.isEmpty, name != "localhost" else { return false }
        if bytes(of: name) == nil, !name.contains(".") { return false }
        return !["localhost", "local", "internal", "home.arpa", "lan", "home", "corp", "intranet", "private", "localdomain"].contains { name.hasSuffix("." + $0) }
    }

    /// Whether an address, as text ("10.0.0.1", "::1"), is a public one. Text that isn't an address is not.
    static func isPublic(_ text: String) -> Bool { bytes(of: text).map(isPublic) ?? false }

    /// The address's bytes, 4 or 16, when the text is one.
    private static func bytes(of text: String) -> [UInt8]? {
        var host = text
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        var v4 = in_addr()
        // Parsed as a resolver does, short and legacy forms included: "127.1", "2130706433", "0x7f.0.0.1", and octal
        // "0177.0.0.1" (127.0.0.1, not 177.0.0.1).
        if host.allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == "." || $0 == "x" || $0 == "X") }), host.first?.isNumber == true,
           inet_aton(host, &v4) == 1 { return withUnsafeBytes(of: &v4) { Array($0) } }
        if inet_pton(AF_INET, host, &v4) == 1 { return withUnsafeBytes(of: &v4) { Array($0) } }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 { return withUnsafeBytes(of: &v6) { Array($0) } }
        return nil
    }

    private static func isPublic(_ a: [UInt8]) -> Bool {
        if a.count == 4 {
            switch (a[0], a[1]) {
            case (0, _), (10, _), (127, _), (169, 254), (192, 168), (172, 16...31): return false
            // Carrier NAT's shared space, and the one kept for testing networks.
            case (100, 64...127), (198, 18...19): return false
            case (192, 0) where a[2] == 0: return false
            // Multicast and the reserved space above it.
            default: return a[0] < 224
            }
        }
        guard a.count == 16 else { return false }
        // An IPv4 address carried in IPv6 (::ffff:a.b.c.d, ::a.b.c.d, 64:ff9b::a.b.c.d, 6to4) is judged as itself;
        // :: and ::1 are this Mac.
        if a[0..<10].allSatisfy({ $0 == 0 }), (a[10] == 0xff && a[11] == 0xff) || (a[10] == 0 && a[11] == 0) {
            if a[10] == 0, a[12..<15].allSatisfy({ $0 == 0 }), a[15] <= 1 { return false }
            return isPublic(Array(a[12..<16]))
        }
        if Array(a[0..<12]) == [0x00, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0] { return isPublic(Array(a[12..<16])) }
        if a[0] == 0x20, a[1] == 0x02 { return isPublic(Array(a[2..<6])) }
        // Unique local (fc00::/7), link-local (fe80::/10) and the old site-local (fec0::/10), and multicast.
        if a[0] & 0xfe == 0xfc { return false }
        if a[0] == 0xfe, a[1] & 0x80 == 0x80 { return false }
        return a[0] != 0xff
    }

    /// Every address the name resolves to, as bytes.
    private static func resolve(_ host: String) -> [[UInt8]] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
        defer { freeaddrinfo(first) }
        var found: [[UInt8]] = []
        var next: UnsafeMutablePointer<addrinfo>? = first
        while let info = next {
            if let address = info.pointee.ai_addr {
                switch Int32(address.pointee.sa_family) {
                case AF_INET:
                    var v4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                    found.append(withUnsafeBytes(of: &v4) { Array($0) })
                case AF_INET6:
                    var v6 = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                    found.append(withUnsafeBytes(of: &v6) { Array($0) })
                default: break
                }
            }
            next = info.pointee.ai_next
        }
        return found
    }
}

/// Follows an icon's redirect only to where the icon itself could have been.
nonisolated final class IconRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let secureDNS: Bool
    init(secureDNS: Bool) { self.secureDNS = secureDNS }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url else { completionHandler(nil); return }
        let secureDNS = secureDNS
        Task { completionHandler(await IconAddress.mayFetch(url, secureDNS: secureDNS) ? request : nil) }
    }
}
