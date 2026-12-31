import AppKit
import WebKit

/// What a page belongs to where passwords are concerned: a tab, wherever it's shown, or a pop-up window.
protocol PageOwner: AnyObject {
    /// The profile whose password choices count there.
    var passwordProfile: Profile { get }
    var isPrivate: Bool { get }
    var isClosed: Bool { get }
    var passwordPage: WKWebView? { get }
    /// The address of the page on screen.
    var passwordPageURL: URL? { get }
    func observePasswordPageURL(_ body: @escaping @MainActor () -> Void) -> SignalToken
    /// Asks whether to save or update a login a site took on its page.
    func askToSave(_ kind: SavePasswordPrompt.Kind, origin: Origin, password: SecretString)
}

extension Tab: PageOwner {
    var passwordProfile: Profile { profile }
    var passwordPage: WKWebView? { webView }
    var passwordPageURL: URL? { url }
    func observePasswordPageURL(_ body: @escaping @MainActor () -> Void) -> SignalToken {
        changed.observe { if $0 == .url { body() } }
    }
    func askToSave(_ kind: SavePasswordPrompt.Kind, origin: Origin, password: SecretString) {
        guard !isClosed else { return }
        SavePasswordPrompt.show(kind, origin: origin, password: password, in: self)
    }
}

/// Offers saved logins when a sign-in field is focused, and fills the one picked. Only logins saved for the
/// frame's exact origin (scheme, host and port) are offered, and the origin is checked again right before
/// filling, so a page that navigated away in between gets nothing. Filling needs no Touch ID; showing or copying
/// a password does.
@MainActor
final class Autofill: NSObject, WKScriptMessageHandler {
    static let shared = Autofill()
    static let messageName = "zigzagAutofill"
    /// Set once passwords have been imported.
    static let importedKey = "PasswordsImported"
    static let importedAtKey = "PasswordsImportedAt"
    /// Sites that already said "no saved password" this session; once is enough.
    private var toldMissing: Set<String> = []
    private var offeredImport = false

    /// Nothing saved here and nothing ever imported, with another browser on this Mac: the first sign-in of the
    /// session offers to bring its passwords over (once; skipping the import in onboarding is easy to regret).
    private func browserToImport() -> String? {
        guard !offeredImport, !UserDefaults.standard.bool(forKey: Self.importedKey) else { return nil }
        let sources = ImportCoordinator.detectedSources().filter { if case .file = $0.kind { false } else { true } }
        let suggested = ImportCoordinator.suggested(sources)
        guard let source = sources.first(where: { suggested.contains($0.id) }) ?? sources.first else { return nil }
        offeredImport = true
        switch source.kind {
        case .chromium(let browser): return browser.name
        case .firefox(let browser): return browser.name
        case .safari: return "Safari"
        case .orion: return OrionImporter.name
        case .file, .profile: return nil
        }
    }

    /// Soon after an import, a sign-in with nothing saved says so, instead of leaving you to think the import
    /// failed (Chrome, for one, doesn't keep the password of the Google account you're signed in to it with).
    private func shouldSayMissing(on origin: Origin) -> Bool {
        guard let at = UserDefaults.standard.object(forKey: Self.importedAtKey) as? Date, Date().timeIntervalSince(at) < 14 * 24 * 3600 else { return false }
        let site = PublicSuffix.registrableDomain(origin.host) ?? origin.host
        return toldMissing.insert(site).inserted
    }

    private var menu: AutofillMenu?
    /// The frame and field the menu belongs to.
    private var target: (webView: WKWebView, frame: WKFrameInfo, origin: Origin)?
    /// Bumped on every focus change, so a slow vault lookup for an old field never shows a menu.
    private var generation = 0
    /// The field that can get its menu back after macOS asks for passkey access.
    private var passkeyFieldID: String?
    /// The page the last field was focused in, which a lookup under way is for.
    private weak var focusedPage: WKWebView?
    /// The new-password field's own rules, for the generator.
    private var rules = PasswordGenerator.Rules()
    /// Hides the menu as a scroll over the page starts, as Safari's goes (#378).
    private var scrollMonitor: Any?

    /// Offer saved logins in sign-in fields. On by default, unless a password-manager extension is handling them
    /// and Zigzag has no passwords brought over from another browser. Never where the profile isn't given your data (`Profile.getsYourData`).
    static func isOn(in profile: Profile) -> Bool {
        profile.getsYourData && PasswordManagers.zigzagHandles(chosen: ProfileKey.fillsPasswords.choice(in: profile.id), managerOn: PasswordManagers.active(in: profile) != nil,
                                       imported: UserDefaults.standard.bool(forKey: importedKey))
    }

    static func setOn(_ on: Bool, in profile: Profile) {
        UserDefaults.standard.set(on, forKey: ProfileKey.fillsPasswords.name(in: profile.id))
    }

    /// Whether a form in `owner`'s page is offered your card from Contacts: not in a private window, nor in AI apps' profile.
    static func fillsForms(in owner: PageOwner?) -> Bool {
        ContactCard.isOn && !(owner?.isPrivate ?? false) && (owner?.passwordProfile.getsYourData ?? true)
    }

    /// A page the menu and the key icon are for: a tab's, or a website's in a pop-up window, not an extension's own there.
    static func serves(_ webView: WKWebView) -> Bool {
        webView is BrowserWebView || (PopupWindowController.showing(webView) != nil && Origin(webView.url) != nil)
    }

    static func owner(of webView: WKWebView) -> PageOwner? {
        if let page = webView as? BrowserWebView { return page.owner }
        return PopupWindowController.showing(webView)
    }

    /// The profile whose password choices count in `webView`.
    static func profile(of webView: WKWebView) -> Profile {
        owner(of: webView)?.passwordProfile ?? Profiles.shared.profile(ofPage: webView)
    }

    static func isPrivate(_ webView: WKWebView) -> Bool {
        owner(of: webView)?.isPrivate ?? !webView.configuration.websiteDataStore.isPersistent
    }

    static var script: WKUserScript {
        WKUserScript(source: watcher, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let webView = message.webView, Self.serves(webView),
              let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        switch kind {
        case "focus":
            generation += 1
            passkeyFieldID = body["passkeyFieldID"] as? String
            focusedPage = webView
            let profile = Self.profile(of: webView)
            let fills = Self.isOn(in: profile)
            debugLog("autofill focus main=\(message.frameInfo.isMainFrame) on=\(fills) form=\(body["isForm"] ?? "-") new=\(body["isNew"] ?? "-")")
            let security = message.frameInfo.securityOrigin
            let origin = Origin(scheme: security.protocol, host: security.host.lowercased(), port: security.port == 0 ? nil : security.port)
            // Saved passkeys, where the page waits for one: also while Zigzag doesn't fill passwords.
            let passkeysHere = PasskeySuggestions.mayOffer(available: PasskeySuggestions.shared.isAvailable, getsYourData: profile.getsYourData,
                                                           managerOn: PasskeySuggestions.managerOn(in: profile), isMainFrame: message.frameInfo.isMainFrame,
                                                           passkeyField: body["passkeys"] as? Bool == true, newPassword: body["isNew"] as? Bool == true,
                                                           scheme: origin.scheme, host: origin.host)
            // Fields inside frames are positioned relative to the frame, which the page can't tell us reliably.
            guard message.frameInfo.isMainFrame, fills || passkeysHere,
                  let field = Self.fieldRect(body, in: webView) else { hide(); return }
            // Only visible fields; never open the menu for one scrolled away or offscreen.
            guard Self.isInView(field, viewport: webView.bounds.size) else { hide(); return }
            // Keep the open menu on a second click (#378). A site may have started waiting for a
            // passkey since the first click, so check just that offer on a WebAuthn field (#559).
            if let menu, let target, target.webView === webView, target.origin == origin, Self.isSameField(field, self.field) {
                guard passkeysHere else { return }
                let current = generation
                Task {
                    guard let items = await menu.addingLatePasskeys(in: webView, origin: origin, suggestions: .shared),
                          current == self.generation, self.menu === menu, !menu.isPointerInside,
                          Origin(webView.url) == origin, Self.isInFront(webView) else { return }
                    self.show(items, under: self.field, in: webView, frame: target.frame, origin: origin)
                }
                return
            }
            focusedByUser = body["byUser"] as? Bool == true
            let frame = message.frameInfo
            #if DEBUG
            lastFrame = frame
            #endif
            let current = generation
            let isForm = body["isForm"] as? Bool == true
            let isNew = body["isNew"] as? Bool == true
            let isPrivate = Self.isPrivate(webView)
            if isNew {
                rules = PasswordGenerator.Rules(passwordRules: body["rules"] as? String ?? "", minLength: body["minLength"] as? Int ?? -1,
                                                maxLength: body["maxLength"] as? Int ?? -1)
            }
            Task {
                let passkeys = passkeysHere ? await PasskeySuggestions.shared.items(in: webView, origin: origin) : []
                guard current == self.generation else { return }
                if isForm {
                    let items = Self.formItems(passkeys: passkeys, offerContact: fills && Self.fillsForms(in: Self.owner(of: webView)))
                    guard !items.isEmpty else { self.hide(); return }
                    self.show(items, under: field, in: webView, frame: frame, origin: origin)
                    return
                }
                // Zigzag doesn't fill passwords here: the passkeys alone, or no menu.
                guard fills else {
                    if passkeys.isEmpty { self.hide() } else { self.show(passkeys, under: field, in: webView, frame: frame, origin: origin) }
                    return
                }
                let all: [Credential]
                var readable = true
                do { all = try await PasswordStore.shared.all() } catch { debugLog("autofill vault error \(error)"); all = []; readable = false }
                let logins = all.filter { $0.origin.fills(on: origin) }
                debugLog("autofill \(origin.host): \(logins.count) of \(all.count) match")
                guard current == self.generation else { return }
                // A field for a new password offers a strong one first, and still your saved logins under it: a
                // sign-in Zigzag takes for a sign-up (or a change of password) is still yours to fill.
                if isNew {
                    self.show(Self.menuItems(logins, on: origin, newPassword: true, isPrivate: isPrivate), under: field, in: webView, frame: frame, origin: origin)
                    return
                }
                // Nothing saved here: Passwords… is what's left, with a word on why above it when there's one.
                if logins.isEmpty {
                    var hint: [AutofillMenu.Item] = []
                    // With a passkey to sign in with, nothing is missing.
                    if passkeys.isEmpty, !all.isEmpty, self.shouldSayMissing(on: origin) {
                        hint = [.missing]
                    } else if passkeys.isEmpty, readable, all.isEmpty, let browser = self.browserToImport() {
                        hint = [.importFrom(browser)]
                    }
                    self.show(hint + Self.menuItems([], on: origin, passkeys: passkeys), under: field, in: webView, frame: frame, origin: origin)
                    return
                }
                self.show(Self.menuItems(logins, on: origin, passkeys: passkeys), under: field, in: webView, frame: frame, origin: origin)
            }
        case "blur":
            generation += 1
            let current = generation
            // A click on the menu blurs the field first; let the click land before hiding. Focus that moved on to
            // another field meanwhile has its own menu, which stays.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, current == self.generation, let menu = self.menu, !menu.isPointerInside else { return }
                self.hide()
            }
        case "move":
            // The field moved under the menu (zoom, a resize, the page's own layout): the menu goes with it (#378).
            guard let menu, let target, target.webView === webView, message.frameInfo.isMainFrame,
                  let field = Self.fieldRect(body, in: webView) else { return }
            guard Self.isInView(field, viewport: webView.bounds.size), let overlay = menu.superview else { hide(); return }
            self.field = field
            let fieldInOverlay = overlay.convert(webView.convert(field, to: nil), from: nil)
            menu.frame = Self.menuFrame(under: fieldInOverlay, in: overlay.bounds, height: menu.contentHeight)
        case "key":
            guard let menu, let key = body["key"] as? String else { return }
            if key == "Escape" { hide(); return }
            // Like clicks, Return is ignored for the first half second so a page can't pre-queue Down, Down, Return
            // into a menu it just opened. Arrows only move the selection.
            guard menu.takesKey(key) else { return }
            switch key {
            case "ArrowDown": menu.move(1); markSelected(menu.selected != nil)
            case "ArrowUp": menu.move(-1); markSelected(menu.selected != nil)
            case "Enter":
                if let item = menu.selected, Self.enterMayFill(focusedByUser: focusedByUser, menuOnScreen: menu.isOnScreen) { pick(item) }
            default: break
            }
        default: break
        }
    }

    /// A phone field marked "tel webauthn" can offer both. Keep My Card available without
    /// looking up passwords for a contact field. Contacts is read only when the row is picked.
    static func formItems(passkeys: [AutofillMenu.Item], offerContact: Bool) -> [AutofillMenu.Item] {
        guard offerContact else { return passkeys }
        return passkeys.prefix(AutofillMenu.maxRows - 1) + [.contact]
    }

    /// The rows for the logins that may fill on `origin`: those saved for this host, newest used first, then one quiet
    /// row standing for those saved for other parts of the site, which list only once you pick it. A login of
    /// another subdomain is never one click away.
    ///
    /// On a field for a new password, "Use Strong Password" comes first and the logins follow, as in Safari; in a
    /// private window, which keeps no new password, a row says so in its place.
    ///
    /// Passwords… (the Mac's own list: the Passwords app and password manager apps) is always last, in private
    /// windows too: what it fills is never saved anywhere.
    ///
    /// `passkeys`: the saved passkeys the page waits for, first, as Safari lists them.
    static func menuItems(_ logins: [Credential], on origin: Origin, newPassword: Bool = false, isPrivate: Bool = false,
                          systemPasswords: Bool = true, passkeys: [AutofillMenu.Item] = []) -> [AutofillMenu.Item] {
        let lead: [AutofillMenu.Item] = (newPassword ? [isPrivate ? .note(.privateWindow) : .generate] : []) + passkeys.prefix(AutofillMenu.maxRows - 3)
        let tail: [AutofillMenu.Item] = systemPasswords ? [.systemPasswords] : []
        let newest: (Credential, Credential) -> Bool = { a, b in
            if a.origin.isExact(for: origin) != b.origin.isExact(for: origin) { return a.origin.isExact(for: origin) }
            return (a.lastUsed ?? a.modified) > (b.lastUsed ?? b.modified)
        }
        let here = logins.filter { $0.origin.host == origin.host }.sorted(by: newest)
        let elsewhere = logins.filter { $0.origin.host != origin.host }.sorted(by: newest)
        let room = AutofillMenu.maxRows - lead.count - tail.count
        guard !elsewhere.isEmpty else { return lead + here.prefix(room).map { .login($0) } + tail }
        return lead + here.prefix(room - 1).map { .login($0) } + [.elsewhere(elsewhere)] + tail
    }

    /// The logins saved for other parts of the site, once that row is picked: Passwords… is last here too.
    static func elsewhereItems(_ logins: [Credential]) -> [AutofillMenu.Item] {
        logins.prefix(AutofillMenu.maxRows - 1).map { .login($0) } + [.systemPasswords]
    }

    /// Where the menu showing was put: picking "other parts of the site" lists them in the same place.
    private var field = NSRect.zero
    /// Focused by click or Tab, not by the page.
    private var focusedByUser = false

    /// The field the page reported, in web view points from the top left.
    private static func fieldRect(_ body: [String: Any], in webView: WKWebView) -> NSRect? {
        guard let rect = body["rect"] as? [String: Double], let x = rect["x"], let y = rect["y"], let w = rect["w"], let h = rect["h"] else { return nil }
        let view = body["view"] as? [String: Double]
        return fieldRect(css: NSRect(x: x, y: y, width: w, height: h), viewportOffset: NSPoint(x: view?["x"] ?? 0, y: view?["y"] ?? 0),
                         pageZoom: webView.pageZoom, magnification: webView.magnification)
    }

    /// A rect in the page's CSS pixels in points: each is pageZoom points, times the pinch magnification, counted from
    /// the part of the page in view.
    static func fieldRect(css: NSRect, viewportOffset: NSPoint, pageZoom: CGFloat, magnification: CGFloat) -> NSRect {
        let scale = pageZoom * magnification
        return NSRect(x: (css.minX - viewportOffset.x) * scale, y: (css.minY - viewportOffset.y) * scale, width: css.width * scale, height: css.height * scale)
    }

    /// Whether the field's center (web view points, top left) is inside the view.
    static func isInView(_ field: NSRect, viewport: NSSize) -> Bool {
        field.width > 0 && field.height > 0 && field.midX >= 0 && field.midX <= viewport.width && field.midY >= 0 && field.midY <= viewport.height
    }

    /// The same field, give or take a point of rounding.
    static func isSameField(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }

    /// Whether a scroll hides the menu: one being made now, over the page or the menu.
    static func scrollHidesMenu(phase: NSEvent.Phase, momentumPhase: NSEvent.Phase, overPage: Bool, overMenu: Bool) -> Bool {
        (overPage || overMenu) && SystemPanelWatch.isUserScroll(phase: phase, momentumPhase: momentumPhase)
    }

    /// Return fills only for a user-focused field or a visible menu.
    static func enterMayFill(focusedByUser: Bool, menuOnScreen: Bool) -> Bool { focusedByUser || menuOnScreen }

    /// Menu frame below the field, or above when there's no room, clamped to the window (overlay coordinates).
    static func menuFrame(under field: NSRect, in bounds: NSRect, height: CGFloat) -> NSRect {
        let margin = Tokens.Space.x2
        let width = min(max(field.width, 260), 360)
        var y = field.maxY + Tokens.Space.x1
        if y + height > bounds.maxY - margin { y = field.minY - Tokens.Space.x1 - height }
        y = min(max(y, bounds.minY + margin), bounds.maxY - height - margin)
        let x = min(max(field.minX, bounds.minX + margin), bounds.maxX - width - margin)
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func show(_ items: [AutofillMenu.Item], under field: NSRect, in webView: WKWebView, frame: WKFrameInfo, origin: Origin) {
        guard let overlay = WindowManager.shared.pageOverlay(for: webView)?.promptOverlay else { return }
        // The page it was up for keeps handing over its arrow keys, Return and Esc until told the menu is gone.
        if let target, target.webView !== webView { hide() }
        self.field = field
        menu?.removeFromSuperview()
        let menu = AutofillMenu(items: Array(items.prefix(AutofillMenu.maxRows)), origin: origin)
        menu.onPick = { [weak self] item in self?.pick(item) }
        menu.onHoverSelect = { [weak self, weak menu] in self?.markSelected(menu?.selected != nil) }
        let fieldInOverlay = overlay.convert(webView.convert(field, to: nil), from: nil)
        menu.frame = Self.menuFrame(under: fieldInOverlay, in: overlay.bounds, height: menu.contentHeight)
        overlay.addSubview(menu)
        menu.grow(from: fieldInOverlay)
        menu.present()
        self.menu = menu
        target = (webView, frame, origin)
        setSuggesting(true)
        watchScrolls(in: webView)
    }

    private func watchScrolls(in webView: WKWebView) {
        if let scrollMonitor { EventMonitors.remove(scrollMonitor) }
        scrollMonitor = EventMonitors.add(matching: .scrollWheel) { [weak self, weak webView] event in
            MainActor.assumeIsolated {
                guard let self, let webView, let menu = self.menu, event.window === webView.window else { return }
                let overPage = webView.bounds.contains(webView.convert(event.locationInWindow, from: nil))
                let overMenu = menu.bounds.contains(menu.convert(event.locationInWindow, from: nil))
                if Self.scrollHidesMenu(phase: event.phase, momentumPhase: event.momentumPhase, overPage: overPage, overMenu: overMenu) { self.hide() }
            }
            return event
        }
    }

    var isShowing: Bool { menu != nil }

    /// The page is the one on screen in its window: the selected tab's, or Zigzag Mini's, an installed app's or a pop-up's
    /// only page. The window needn't be key: the Mac's list and Touch ID take that while they're up.
    static func isInFront(_ webView: WKWebView) -> Bool {
        if PopupWindowController.showing(webView) != nil { return true }
        let host = WindowManager.shared.promptHost(for: webView.window)
        if let controller = host as? BrowserWindowController { return controller.selectedWebView === webView }
        return host?.promptFrontTab?.webView === webView
    }

    #if DEBUG
    private var lastFrame: WKFrameInfo?
    /// For the debug bridge: one of the hint rows under a spot on the page, with no vault involved.
    func debugShow(_ kind: String, in webView: WKWebView) {
        guard let origin = Origin(webView.url), let frame = lastFrame else { return }
        let item: AutofillMenu.Item = kind == "missing" ? .missing : .importFrom("Chrome")
        show([item], under: NSRect(x: 40, y: 120, width: 320, height: 32), in: webView, frame: frame, origin: origin)
    }

    /// For the debug bridge: the menu with two made-up logins (never saved) in `overlay`, to look at; `move` steps its
    /// highlight as the arrow keys do.
    func debugPreview(in overlay: NSView, move: Int) {
        if let menu, move != 0 { menu.move(move); return }
        menu?.removeFromSuperview()
        guard let origin = Origin(URL(string: "https://example.com")) else { return }
        let logins = ["sam@example.com", "alex@example.com"].map {
            Credential(id: UUID(), origin: origin, username: $0, title: "", notes: "", otpAuth: "", created: Date(), modified: Date(), lastUsed: nil)
        }
        let menu = AutofillMenu(items: logins.map { .login($0) } + [.systemPasswords], origin: origin)
        menu.frame = NSRect(x: 40, y: 120, width: 320, height: menu.contentHeight)
        overlay.addSubview(menu)
        self.menu = menu
    }

    /// The menu's rows, for the debug log.
    var debugRows: [String] { menu?.debugRows ?? [] }

    /// A mouse down and up on the middle of `view`'s `rect`, sent to its window as a click would arrive.
    private static func debugSendClick(at rect: NSRect, in view: NSView, right: Bool = false) {
        guard let window = view.window, let content = window.contentView?.superview else { return }
        let point = view.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        // Straight to the view under the point, as the window passes a click on: a test copy in the background
        // (another app in front) would otherwise take it as the click that only brings the window forward.
        guard let target = content.hitTest(content.convert(point, from: nil)) else { return }
        debugLog("autofill debug click on \(type(of: target))")
        if window.firstResponder !== target, target.acceptsFirstResponder { window.makeFirstResponder(target) }
        if right {
            // A right-click: the page's own context menu, as WebKit builds it.
            if let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { target.rightMouseDown(with: event) }
            return
        }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            if type == .leftMouseDown { target.mouseDown(with: event) } else { target.mouseUp(with: event) }
        }
    }

    /// For the debug bridge: a click on the page element `selector` matches, as a person's click reaches the page.
    /// `selector@x,y` clicks that far from the element's top left corner instead of its middle.
    static func debugClick(_ spec: String, in webView: WKWebView, right: Bool = false) {
        let parts = spec.split(separator: "@", maxSplits: 1).map(String.init)
        let selector = parts[0]
        let offset = parts.count > 1 ? parts[1].split(separator: ",").compactMap { Double($0) } : []
        Task {
            let rect = try? await webView.callAsyncJavaScript("const r = document.querySelector(s).getBoundingClientRect(); return [r.left, r.top, r.width, r.height]",
                                                              arguments: ["s": selector], in: nil, contentWorld: .defaultClient) as? [Double]
            guard let rect, rect.count == 4 else { debugLog("autofillclick: no \(selector)"); return }
            let zoom = webView.pageZoom * webView.magnification
            // Page coordinates run down from the top; the web view is flipped the same way.
            var local = offset.count == 2 ? NSRect(x: (rect[0] + offset[0]) * zoom - 1, y: (rect[1] + offset[1]) * zoom - 1, width: 2, height: 2)
                : NSRect(x: rect[0] * zoom, y: rect[1] * zoom, width: rect[2] * zoom, height: rect[3] * zoom)
            if !webView.isFlipped { local.origin.y = webView.bounds.height - local.maxY }
            debugSendClick(at: local, in: webView, right: right)
        }
    }

    /// For the debug bridge: a click on a row of the menu showing, once Zigzag is the app in front (the Mac's list
    /// of passwords opens only for that), waiting up to five seconds for it.
    func debugPickWhenActive(_ row: Int, tries: Int = 0) {
        guard NSApp.isActive, NSApp.keyWindow != nil else {
            guard tries < 50 else { debugLog("autofillpickactive: never in front"); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.debugPickWhenActive(row, tries: tries + 1) }
            return
        }
        debugPick(row)
    }

    /// For the debug bridge: a click on a row of the menu showing.
    func debugPick(_ row: Int) {
        guard let menu, let frame = menu.debugRowFrame(row) else { debugLog("autofillpick: no row \(row)"); return }
        Self.debugSendClick(at: frame, in: menu)
    }
    #endif

    func hide() {
        if let scrollMonitor { EventMonitors.remove(scrollMonitor) }
        scrollMonitor = nil
        guard let menu else { target = nil; return }
        setSuggesting(false)
        self.menu = nil
        target = nil
        menu.dismiss()
    }

    /// Another page is in `webView`: a menu open on the one before goes, and so does a lookup for it. A menu on another
    /// page stays.
    func pageChanged(in webView: WKWebView) {
        guard focusedPage === webView || target?.webView === webView else { return }
        if focusedPage === webView {
            generation += 1
            passkeyFieldID = nil
        }
        hide()
    }

    /// A page going away (its tab closed or put to sleep, its window closed): the menu lets go of it, so nothing
    /// keeps the page alive (and playing) after it's gone.
    func forget(_ webView: WKWebView) {
        if target?.webView === webView { hide() }
        if systemRequest?.webView === webView { SystemPasswordPicker.shared.cancel() }
        if panelWatch?.webView === webView { closeSystemPasswords() }
    }

    /// The same for every page in a window that's closing.
    func forget(windowOf window: NSWindow?) {
        if let window, target?.webView.window === window { hide() }
        if let window, systemRequest?.webView.window === window { SystemPasswordPicker.shared.cancel() }
        if let window, panelWatch?.webView?.window === window { closeSystemPasswords() }
    }

    /// Watches the page the Mac's Passwords list is open for, to close it as Safari's closes.
    private var panelWatch: SystemPanelWatch?

    private func watchSystemPasswords(for webView: WKWebView) {
        panelWatch?.stop()
        guard let window = webView.window else { panelWatch = nil; return }
        panelWatch = SystemPanelWatch(webView: webView, window: window) { [weak self] _ in self?.closeSystemPasswords() }
    }

    /// Closes the Mac's Passwords list opened from Passwords… or the key icon, if it's open.
    func closeSystemPasswords() {
        guard let watch = panelWatch else { return }
        panelWatch = nil
        watch.stop()
        if SystemPasswordPicker.shared.isPresented { SystemPasswordPicker.shared.cancel() } else { SystemPasswordPicker.dismissSystemAutoFill() }
    }

    /// The second click of a double-click on Passwords… stops here: the menu is gone by then, and it would land on
    /// the page under it, in the next field (#378).
    private var secondClickMonitor: Any?

    private func swallowSecondClick(in window: NSWindow?) {
        if let secondClickMonitor { EventMonitors.remove(secondClickMonitor) }
        let since = ProcessInfo.processInfo.systemUptime, interval = NSEvent.doubleClickInterval
        let monitor = EventMonitors.add(matching: [.leftMouseDown, .leftMouseUp]) { event in
            Self.isSecondClick(clickCount: event.clickCount, sameWindow: event.window === window, after: event.timestamp - since, interval: interval) ? nil : event
        }
        secondClickMonitor = monitor
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [weak self] in
            guard let self, let monitor, let current = self.secondClickMonitor, current as AnyObject === monitor as AnyObject else { return }
            EventMonitors.remove(current)
            self.secondClickMonitor = nil
        }
    }

    static func isSecondClick(clickCount: Int, sameWindow: Bool, after elapsed: TimeInterval, interval: TimeInterval) -> Bool {
        clickCount >= 2 && sameWindow && elapsed <= interval
    }

    /// While the menu is up, the page script hands arrow keys and Escape to it; Return only once a login in it is
    /// highlighted, so Return in a field still signs in as usual.
    private func setSuggesting(_ on: Bool) {
        guard let target else { return }
        target.webView.evaluateJavaScript("window.__zigzagSuggesting = \(on); window.__zigzagSelected = false", in: target.frame, in: .defaultClient)
    }

    private func markSelected(_ on: Bool) {
        guard let target else { return }
        target.webView.evaluateJavaScript("window.__zigzagSelected = \(on)", in: target.frame, in: .defaultClient)
    }

    private func pick(_ item: AutofillMenu.Item) {
        switch item {
        case .login(let login): fill(login)
        case .elsewhere(let logins):
            // The same field, now with the logins of the site's other addresses: picking one is a second, deliberate step.
            guard let target, Self.isInFront(target.webView) else { hide(); return }
            show(Self.elsewhereItems(logins), under: field, in: target.webView, frame: target.frame, origin: target.origin)
        case .generate: fillGenerated()
        case .contact: fillContact()
        case .systemPasswords: openSystemPasswords()
        case .passkey(let passkey): usePasskey(passkey)
        case .allowPasskeys: allowPasskeys()
        // Says why something isn't offered; nothing to do.
        case .note: break
        case .importFrom:
            hide()
            ImportWindowController.show()
        case .missing:
            let site = target.map { PublicSuffix.registrableDomain($0.origin.host) ?? $0.origin.displayName } ?? ""
            hide()
            // "google.com" finds logins saved under any part of it.
            PasswordsWindowController.show(searching: site.split(separator: ".").first.map(String.init) ?? site)
        }
    }

    /// Signs in with a saved passkey: the page's waiting request asks the Mac for that one, which shows its sheet.
    private func usePasskey(_ passkey: SavedPasskey) {
        guard let target else { hide(); return }
        hide()
        guard Origin(target.webView.url) == target.origin, Self.isInFront(target.webView) else { Self.tell(Self.pageMovedOn, about: target.webView); return }
        Task {
            if await !PasskeySuggestions.shared.use(passkey, in: target.webView) { Self.tell(Self.pageMovedOn, about: target.webView) }
        }
    }

    /// Asks macOS whether Zigzag may list the passkeys saved on this Mac. Allowed, the field's menu comes back with
    /// this site's.
    private func allowPasskeys() {
        guard let target, let id = passkeyFieldID else { hide(); return }
        hide()
        Task {
            guard await PasskeySuggestions.shared.requestAccess() == .allowed,
                  self.passkeyFieldID == id, Origin(target.webView.url) == target.origin, Self.isInFront(target.webView) else { return }
            let passkeys = await PasskeySuggestions.shared.items(in: target.webView, origin: target.origin)
            guard !passkeys.isEmpty, let field = await Self.passkeyField(id, in: target.webView),
                  self.passkeyFieldID == id, self.menu == nil, Origin(target.webView.url) == target.origin, Self.isInFront(target.webView) else { return }
            self.generation += 1 // A delayed blur from the prompt belongs to the previous menu.
            self.show(passkeys, under: field, in: target.webView, frame: target.frame, origin: target.origin)
        }
    }

    /// The prompt can blur the field and give it focus back. Check the field itself, where it is now (#559).
    static func passkeyField(_ id: String, in webView: WKWebView) async -> NSRect? {
        guard let body = try? await webView.runOwnScript("return window.__zigzagPasskeyField?.(id)", asFunction: true,
                                                        arguments: ["id": id]) as? [String: Any],
              let field = fieldRect(body, in: webView), isInView(field, viewport: webView.bounds.size) else { return nil }
        return field
    }

    /// A short word in the page's window about a fill that didn't happen, so a pick never just does nothing.
    private static func tell(_ text: String, about webView: WKWebView) {
        if let overlay = WindowManager.shared.pageOverlay(for: webView) {
            overlay.promptToast(text, symbol: "exclamationmark.triangle", duration: 4)
        } else {
            AlertSound.beep()
        }
    }

    /// Says whether the strong password just filled was saved, in its tab's window even if you've switched tabs since.
    static func tellGenerated(saved: Bool, on origin: Origin, in webView: WKWebView) {
        let tab = (webView as? BrowserWebView)?.owner
        let host: PageOverlay? = WindowManager.shared.pageOverlay(for: webView) ?? tab.flatMap { WindowManager.shared.promptHost(holding: $0) }
        if saved {
            host?.promptToast(String(localized: "Strong password saved for \(origin.displayName)", comment: "Toast after a strong password was filled and saved. The placeholder is a site, like github.com."), symbol: "key", duration: 2)
        } else {
            host?.promptToast(String(localized: "Couldn’t save the new password. Copy it before you leave this page.", comment: "Toast when a strong password was filled but couldn't be saved."), symbol: "exclamationmark.triangle", duration: 4)
        }
    }

    private static var noPasswordField: String {
        String(localized: "Zigzag couldn’t find a password field it can see on this page. Copy the password from Passwords instead.", comment: "Toast when a login or strong password was picked but the page has no visible password field to put it in. Passwords is the window.")
    }

    private static var pageMovedOn: String {
        String(localized: "This page changed before Zigzag could fill it. Click the field again.", comment: "Toast when a login or strong password was picked but the page went to another site, or its tab was no longer in front.")
    }

    private static var rulesTooTight: String {
        String(localized: "This site’s password rules didn’t fit a strong password. Type one yourself.", comment: "Toast when Zigzag couldn't make a strong password the site accepts.")
    }

    /// Fills a new strong password into the form's new-password fields, and saves it right away as a login of its
    /// own, so it's never lost if the sign-up's submit goes unnoticed or the page reloads. It replaces the account's
    /// saved password, or gets the username, only once the site has taken the form.
    private func fillGenerated() {
        // As the other fills do: only into the page the menu was for, still on that site, in the tab you're looking at.
        guard let target else { hide(); return }
        guard Origin(target.webView.url) == target.origin, Self.isInFront(target.webView) else { hide(); Self.tell(Self.pageMovedOn, about: target.webView); return }
        let origin = target.origin
        let webView = target.webView
        hide()
        // Rules so tight the password would be a short PIN: not strong, so not filled or saved.
        guard rules.allowsStrongPassword else { Self.tell(Self.rulesTooTight, about: webView); return }
        let candidates = PasswordGenerator.candidates(rules, count: 6)
        Task {
            let arguments: [String: Any] = ["candidates": candidates.map { $0.withUnsafeString { String($0) } }, "expectedOrigin": origin.description]
            // Checked again right before filling: the page may have moved on while the menu was open.
            guard Origin(webView.url) == origin, Self.isInFront(webView) else { Self.tell(Self.pageMovedOn, about: webView); return }
            let result = try? await webView.callAsyncJavaScript(Self.generatedFiller, arguments: arguments, in: target.frame, contentWorld: .defaultClient) as? [String: Any]
            guard let index = result?["index"] as? Int, candidates.indices.contains(index) else {
                if result?["moved"] as? Bool == true {
                    Self.tell(Self.pageMovedOn, about: webView)
                } else if result?["noField"] as? Bool == true {
                    Self.tell(Self.noPasswordField, about: webView)
                } else {
                    Self.tell(Self.rulesTooTight, about: webView)
                }
                return
            }
            let password = candidates[index]
            let username = (result?["username"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            do {
                // Saved at once as a separate pending login, never over the account's, so a missed submit or a rejected
                // change loses nothing. It replaces the saved one once the site accepts the form; another for the same
                // form replaces it (`PasswordCapture.filledGenerated`).
                try await PasswordCapture.shared.filledGenerated(password, origin: origin, username: username,
                                                                 sameForm: result?["sameForm"] as? Bool == true, in: Self.owner(of: webView))
                Self.tellGenerated(saved: true, on: origin, in: webView)
            } catch {
                Self.tellGenerated(saved: false, on: origin, in: webView)
            }
        }
    }

    /// Fills the form's name, email, phone, company and address fields from your card, leaving anything typed alone.
    private func fillContact() {
        guard let target else { return }
        hide()
        // As with a login: still the site the menu was offered on, in the tab you're looking at. Checked again once
        // the card is read (asking for Contacts can take a while), and by the page script as it fills.
        let stillThere = {
            Origin(target.webView.url) == target.origin
                && Self.isInFront(target.webView)
        }
        guard stillThere() else { return }
        Task {
            guard let values = await ContactCard.values() else {
                WindowManager.shared.pageOverlay(for: target.webView)?
                    .promptToast(String(localized: "Zigzag can’t read your card. Allow it in System Settings › Privacy & Security › Contacts, and set My Card in Contacts.", comment: "Toast when filling a form from Contacts isn't allowed. System Settings › Privacy & Security › Contacts and My Card are names macOS uses; match them."),
                                 symbol: "person.crop.circle.badge.exclamationmark", duration: 5)
                return
            }
            guard stillThere() else { return }
            let arguments: [String: Any] = ["values": values, "expectedOrigin": target.origin.description]
            let filled = try? await target.webView.callAsyncJavaScript(Self.formFiller, arguments: arguments, in: target.frame, contentWorld: .defaultClient)
            // Nothing visible filled (or the page navigated): say so instead of failing silently.
            if (filled as? NSNumber)?.intValue ?? 0 == 0, stillThere() {
                Self.tell(String(localized: "Zigzag couldn’t find fields for your card that it can see here.", comment: "Toast when Fill from My Card was picked but no visible name, email, phone or address field on the page could take it. My Card is the person's own card in Contacts, as macOS calls it."),
                          about: target.webView)
            }
        }
    }

    /// The page Passwords… was chosen on, while the Mac's list is open.
    private(set) var systemRequest: (webView: WKWebView, frame: WKFrameInfo, origin: Origin)?

    /// Passwords…: the Mac's own list, opened at the field. What you pick in it goes into the page only if it's still
    /// the site it was asked for, in the tab you're looking at; it's never saved, in Zigzag or anywhere.
    private func openSystemPasswords() {
        guard let target else { hide(); return }
        guard Origin(target.webView.url) == target.origin, Self.isInFront(target.webView),
              let overlay = WindowManager.shared.pageOverlay(for: target.webView)?.promptOverlay else {
            hide(); Self.tell(Self.pageMovedOn, about: target.webView); return
        }
        let request = target
        let rect = overlay.convert(target.webView.convert(field, to: nil), from: nil)
        swallowSecondClick(in: target.webView.window)
        // Only for a field on the page: the list points at it, and at the screen's corner without one.
        guard Self.isInView(field, viewport: target.webView.bounds.size) else { hide(); Self.tell(Self.pageMovedOn, about: target.webView); return }
        hide()
        // The Mac's AutoFill panel on the page's own field, with this site's logins first. Without it, the list
        // opened on native fields laid over the page.
        guard SystemAutoFillPanel.isAvailable else { openSystemList(over: rect, in: overlay, for: request); return }
        Task {
            if await SystemAutoFillPanel.open(in: request.webView, frame: request.frame, origin: request.origin, inFront: Self.isInFront) {
                self.watchSystemPasswords(for: request.webView)
                return
            }
            // It couldn't be asked for, and it's still the page in front, on its site: the list over the field, as before.
            guard Origin(request.webView.url) == request.origin, Self.isInFront(request.webView) else { return }
            self.openSystemList(over: rect, in: overlay, for: request)
        }
    }

    /// Passwords… without the Mac's AutoFill panel: its list of passwords, opened on native fields over the page's.
    private func openSystemList(over rect: NSRect, in overlay: NSView, for request: (webView: WKWebView, frame: WKFrameInfo, origin: Origin)) {
        systemRequest = request
        watchSystemPasswords(for: request.webView)
        let watch = panelWatch
        SystemPasswordPicker.shared.present(over: rect, in: overlay, restoringFocusTo: request.webView) { [weak self] outcome in
            guard let self else { return }
            if self.systemRequest?.webView === request.webView { self.systemRequest = nil }
            if let watch, self.panelWatch === watch { watch.stop(); self.panelWatch = nil }
            switch outcome {
            case .filled(let username, let password):
                self.fillFromSystem(username: username, password: password, into: request)
            case .cancelled(.unavailable):
                Self.tell(String(localized: "Passwords didn’t open. Click the field and try again.", comment: "Toast when Passwords… was chosen in the fill-password menu but the Mac's list of passwords couldn't be shown."), about: request.webView)
            case .cancelled: break
            }
        }
    }

    /// macOS 27's key icon in a sign-in field, clicked (WebKit tells the page's UI delegate): the Mac's AutoFill
    /// panel on that field, in place of Zigzag's menu. Only for a click you just made in the page in front; where the
    /// panel can't open, the click on the field has brought Zigzag's menu as it always has.
    func keyIconClicked(in webView: WKWebView) {
        debugLog("autofill key icon clicked")
        // Only where Zigzag shows the key (`AutofillKeyIcon.shows`); fields marked before Fill passwords was turned off
        // do nothing.
        guard #available(macOS 27, *), AutofillKeyIcon.shows(in: webView), Self.justClicked(in: webView), Self.isInFront(webView),
              let origin = Origin(webView.url) else { return }
        // Zigzag's menu for the same click, shown or on its way, makes room for the panel.
        generation += 1
        hide()
        Task { if await SystemAutoFillPanel.open(in: webView, frame: nil, origin: origin, inFront: Self.isInFront) { self.watchSystemPasswords(for: webView) } }
    }

    /// You clicked in the page a moment ago. A tab's page notes when each click ended; a pop-up's goes by `PageInput`.
    private static func justClicked(in webView: WKWebView) -> Bool {
        if let page = webView as? BrowserWebView { return justClicked(page.lastClickUp) }
        return PageInput.since(in: webView).map { $0 >= 0 && $0 < 1 } ?? false
    }

    /// A click in the page ended (`clickUp`, system uptime) a moment ago.
    static func justClicked(_ clickUp: TimeInterval, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        now - clickUp >= 0 && now - clickUp < 1
    }

    /// Fills what the Mac's list gave into the page Passwords… was chosen on, then lets go of it.
    func fillFromSystem(username: SecretString, password: SecretString, into request: (webView: WKWebView, frame: WKFrameInfo, origin: Origin)) {
        let webView = request.webView
        guard Self.systemFillAllowed(asked: request.origin, now: webView.url, inFront: Self.isInFront(webView)) else {
            PasswordsLog.write("page-fill", ["allowed": .flag(false)])
            Self.tell(Self.pageMovedOn, about: webView)
            return
        }
        Task {
            let arguments = Self.systemFillArguments(username: username, password: password, origin: request.origin)
            let filled = try? await webView.callAsyncJavaScript(Self.filler, arguments: arguments, in: request.frame, contentWorld: .defaultClient) as? [String: Any]
            PasswordsLog.write("page-fill", ["answered": .flag(filled != nil), "moved": .flag(filled?["moved"] as? Bool == true),
                                             "username": .flag(filled?["username"] as? Bool == true), "password": .flag(filled?["password"] as? Bool == true),
                                             "usernameEmpty": .flag(filled?["usernameEmpty"] as? Bool == true),
                                             "usernameFocused": .flag(filled?["usernameFocused"] as? Bool == true)])
            guard let filled, filled["moved"] as? Bool != true else { Self.tell(Self.pageMovedOn, about: webView); return }
            guard filled["password"] as? Bool == true || filled["username"] as? Bool == true else { Self.tell(Self.noPasswordField, about: webView); return }
            // Only a password came back, and the username field is still empty: say so, or it looks like a slip.
            if username.isEmpty, filled["usernameEmpty"] as? Bool == true {
                WindowManager.shared.pageOverlay(for: webView)?
                    .promptToast(String(localized: "Only the password was filled. Type your username.", comment: "Toast after a login picked from the Mac's list of passwords came back without a username."),
                                 symbol: "key", duration: 3)
            }
        }
    }

    /// `filler`'s arguments for a login from the Mac's list. Passed as arguments, never pasted into the script's
    /// source, held only for the call, and not marked as Zigzag's own fill: signing in with it never offers to save it.
    static func systemFillArguments(username: SecretString, password: SecretString, origin: Origin) -> [String: Any] {
        ["username": username.withUnsafeString { String($0) }, "password": password.withUnsafeString { String($0) },
         "expectedOrigin": origin.description, "mark": false, "caretToUsername": true]
    }

    /// A login from the Mac's list goes only to the exact site it was asked for, in the tab you're looking at.
    static func systemFillAllowed(asked: Origin, now: URL?, inFront: Bool) -> Bool {
        Origin(now) == asked && inFront
    }

    private func fill(_ login: Credential) {
        guard let target else { return }
        hide()
        // The page may have moved on since the menu opened: it must still be the login's own site, in the tab
        // you're looking at. The page script checks again at the moment it fills.
        guard login.origin.fills(on: target.origin), Origin(target.webView.url) == target.origin,
              Self.isInFront(target.webView) else { Self.tell(Self.pageMovedOn, about: target.webView); return }
        Task {
            guard let password = try? await PasswordStore.shared.password(for: login.id) else {
                WindowManager.shared.pageOverlay(for: target.webView)?
                    .promptToast(String(localized: "Couldn’t open that password. Try again from the Passwords window.", comment: "Toast when a saved password couldn't be read to fill a form."), symbol: "exclamationmark.triangle", duration: 3)
                return
            }
            // Passed as an argument, never pasted into the script's source, and held only for the call.
            let arguments: [String: Any] = ["username": login.username, "password": password.withUnsafeString { String($0) },
                                            "expectedOrigin": target.origin.description]
            let filled = try? await target.webView.callAsyncJavaScript(Self.filler, arguments: arguments, in: target.frame, contentWorld: .defaultClient) as? [String: Any]
            if filled?["moved"] as? Bool == true { Self.tell(Self.pageMovedOn, about: target.webView); return }
            // No field it could see to put the login in: it says so, and the password is a click away in Passwords. (A
            // first step that asks only for the username fills just that.)
            guard filled?["password"] as? Bool == true || filled?["username"] as? Bool == true else { Self.tell(Self.noPasswordField, about: target.webView); return }
            // Private windows leave no trace, not even "last used".
            if !Self.isPrivate(target.webView) { try? await PasswordStore.shared.markUsed(login.id) }
        }
    }

    /// Whether a field is one you sign in with: a password (not a new one), or the username beside one.
    static let signInCheck = """
    const isSignInField = (el, passwords) => {
        if (!el || el.tagName !== 'INPUT' || el.disabled || el.readOnly) return false;
        if (el.type === 'password') return !/new-password/.test(el.autocomplete || '');
        if (!['text', 'email', 'tel', ''].includes(el.type)) return false;
        const auto = (el.autocomplete || '').toLowerCase();
        if (/username|email/.test(auto)) return true;
        // Your own name on a sign-up form isn't what you sign in with.
        const hint = [el.name, el.id, el.placeholder, el.getAttribute('aria-label')].filter(Boolean).join(' ');
        if (/\\b(given-name|additional-name|family-name)\\b/.test(auto)) return false;
        if (/(first|last|middle|full|given|family)[ _-]?name|surname/i.test(hint) && !/user[ _-]?name|e-?mail|login/i.test(hint)) return false;
        if (!/user|login|email|account|id|name/i.test((el.name || '') + (el.id || '') + (el.placeholder || '') + (el.getAttribute('aria-label') || ''))) return false;
        const scope = el.form || document;
        if (passwords?.has(scope)) return passwords.get(scope);
        const found = !!scope.querySelector('input[type=password]');
        passwords?.set(scope, found);
        return found;
      };
    const signIn = (el) => isSignInField(el);
    """

    /// Reports focus on sign-in fields (with the field's place on screen), blur, and the keys the menu takes.
    private static let watcher = """
    (() => {
      if (window.__zigzagAutofillWatcher) return;
      window.__zigzagAutofillWatcher = true;
      const post = (m) => { try { window.webkit.messageHandlers.zigzagAutofill.postMessage(m); } catch (e) {} };
      \(signInCheck)
      // A field for a new password: marked new-password, or on a form with several password fields (sign-up and
      // confirm, or current, new and confirm) where it isn't the current one.
      const isNew = (el) => {
        if (!el || el.tagName !== 'INPUT' || el.type !== 'password' || el.disabled || el.readOnly) return false;
        if (/new-password/.test(el.autocomplete || '')) return true;
        if (/current-password/.test(el.autocomplete || '')) return false;
        const all = [...(el.form || document).querySelectorAll('input[type=password]')].filter((f) => f.getBoundingClientRect().width > 1);
        if (all.length < 2) return false;
        if (all.some((f) => /current-password/.test(f.autocomplete || ''))) return true;  // and this isn't it
        if (all.length === 2) return true;  // a password and its confirmation
        return all.indexOf(el) > 0;         // current, new, confirm
      };
      // A field for your own details: says so in autocomplete, or by its name (but never a search box or a sign-in).
      const formField = (el) => {
        if (!el || el.tagName !== 'INPUT' || el.disabled || el.readOnly || el.value) return false;
        if (!['text', 'email', 'tel', ''].includes(el.type) || signIn(el)) return false;
        const auto = (el.autocomplete || '').toLowerCase();
        if (/\\b(name|given-name|family-name|email|tel|organization|street-address|address-line1|postal-code|address-level1|address-level2|country-name)\\b/.test(auto)) return true;
        if (auto === 'off' || /search/i.test(el.type + el.name + el.id + (el.getAttribute('role') || ''))) return false;
        const hint = (el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || '') + ' ' + (el.getAttribute('aria-label') || '');
        return /first.?name|last.?name|full.?name|your.?name|^name$|e-?mail|phone|mobile|address|street|city|zip|postal|postcode|company|organi[sz]ation/i.test(hint.trim());
      };
      // A field the site marks for passkeys (autocomplete "username webauthn"), where a waiting request's passkeys are offered.
      const passkeyField = (el) => !!el && el.tagName === 'INPUT' && !el.disabled && !el.readOnly
        && /(^|\\s)webauthn(\\s|$)/i.test(el.getAttribute('autocomplete') || '');
      // Zoom changes the field's size on screen, not in CSS pixels, so it's kept with the rect.
      const place = (r) => ({ x: r.left, y: r.top, w: r.width, h: r.height, zoom: devicePixelRatio, scale: window.visualViewport ? visualViewport.scale : 1 });
      // The part of the page in view, when pinched in.
      const view = () => ({ x: window.visualViewport ? visualViewport.offsetLeft : 0, y: window.visualViewport ? visualViewport.offsetTop : 0 });
      let reported = null, watching = 0, pendingField = null;
      let passkeyID = null;
      window.__zigzagPasskeyField = (id) => {
        const el = window.__zigzagField?.deref();
        if (id !== passkeyID || el !== document.activeElement || !passkeyField(el) || isNew(el)) return null;
        reported = place(el.getBoundingClientRect());
        follow(el);
        return { rect: reported, view: view() };
      };
      // Checks the field once a frame while the menu is up, so the menu follows it (#378).
      const follow = (el) => {
        const id = ++watching, since = performance.now();
        const tick = () => {
          if (id !== watching || !el.isConnected) return;
          if (window.__zigzagSuggesting) {
            const now = place(el.getBoundingClientRect());
            if (!Object.keys(now).every((k) => Math.abs(now[k] - reported[k]) < 0.01)) {
              reported = now;
              post({ kind: 'move', rect: now, view: view() });
            }
          } else if (performance.now() - since > 2000) return;
          requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);
      };
      // `byUser`: focused by click or Tab, not by the page.
      const report = (el, byUser) => {
        const r = el.getBoundingClientRect();
        // Only visible fields, never scrolled away or offscreen.
        const x = r.left + r.width / 2, y = r.top + r.height / 2;
        if (!(r.width > 0 && r.height > 0 && x >= 0 && x <= innerWidth && y >= 0 && y <= innerHeight)) return;
        // The field the menu is for, should Passwords… open the Mac's panel on it (SystemAutoFillPanel).
        const passkeys = passkeyField(el);
        if (!passkeys) passkeyID = null;
        else if (!passkeyID || window.__zigzagField?.deref() !== el) passkeyID = crypto.getRandomValues(new Uint32Array(4)).join('-');
        window.__zigzagField = new WeakRef(el);
        pendingField = window.__zigzagField;
        reported = place(r);
        follow(el);
        post({ kind: 'focus', isForm: formField(el), isNew: isNew(el) && !el.value, rules: el.getAttribute('passwordrules') || '',
               minLength: el.minLength, maxLength: el.maxLength, rect: reported, view: view(), byUser: !!byUser, passkeys, passkeyFieldID: passkeyID });
      };
      const wanted = (el) => signIn(el) || isNew(el) || formField(el) || passkeyField(el);
      // The menu opens only for something you did: a click on the field, or Tab to it. A page can put the cursor in a
      // field by itself, and mustn't get the menu up under a click you were about to make elsewhere.
      let pressed = null, pressedAt = -Infinity, pressX = 0, pressY = 0;
      // A click on the field's own box counts, whatever the page put there: its label, the box around it (a field
      // with an icon in it, whose page focuses it for you), or a placeholder laid over it until you type.
      const onField = (el) => {
        if (pressed === el || [...(el.labels || [])].some((label) => label === pressed || label.contains(pressed))) return true;
        const r = el.getBoundingClientRect(), m = 8;
        if (pressX >= r.left - m && pressX <= r.right + m && pressY >= r.top - m && pressY <= r.bottom + m) return true;
        if (!(pressed instanceof Element) || !pressed.contains(el)) return false;
        const b = pressed.getBoundingClientRect();
        return b.width <= r.width + 120 && b.height <= r.height * 2 + 24;
      };
      const byYou = (el) => performance.now() - pressedAt < 1000 && (pressed === 'Tab' || onField(el));
      // Pointer down first: a page that handles presses itself can stop the mouse events that follow, never this one.
      const press = (e) => {
        if (!e.isTrusted || e.button !== 0) return;
        const again = e.type === 'mousedown' && pressed === e.target && performance.now() - pressedAt < 500;
        pressed = e.target; pressedAt = performance.now(); pressX = e.clientX; pressY = e.clientY;
        // A click on a field the cursor is already in (one the page put it in when it opened) brings the menu too.
        const active = document.activeElement;
        if (!again && !window.__zigzagFilling && active && wanted(active) && onField(active)) report(active, true);
      };
      document.addEventListener('pointerdown', press, true);
      document.addEventListener('mousedown', press, true);
      document.addEventListener('focusin', (e) => { if (!window.__zigzagFilling && wanted(e.target) && byYou(e.target)) report(e.target, true); }, true);
      // The first edit cancels a lookup even if macOS hasn't returned the suggestions yet.
      const dismiss = (e) => {
        if (passkeyID && e.type === 'input' && window.__zigzagField?.deref() === e.target) passkeyID = null;
        if (pendingField?.deref() === e.target) pendingField = null;
        else if (e.type === 'input' && !window.__zigzagSuggesting) return;
        else if (!wanted(e.target)) return;
        post({ kind: 'blur' });
      };
      document.addEventListener('focusout', dismiss, true);
      document.addEventListener('input', dismiss, true);
      document.addEventListener('keydown', (e) => {
        if (!e.isTrusted) return;
        if (e.key === 'Tab') { pressed = 'Tab'; pressedAt = performance.now(); }
        // A field the page put the cursor in when it opened (Google's sign-in does): the menu comes with a click on it,
        // or the down arrow.
        if (e.key === 'ArrowDown' && !window.__zigzagSuggesting && !window.__zigzagFilling && e.target === document.activeElement && wanted(e.target)) {
          report(e.target, false);
          return;
        }
        // Only keys a person pressed: a page can send itself key events, but must never pick a login with them.
        if (!window.__zigzagSuggesting || !['ArrowDown', 'ArrowUp', 'Enter', 'Escape'].includes(e.key)) return;
        if (e.key === 'Enter' && !window.__zigzagSelected) return;
        e.preventDefault(); e.stopPropagation();
        post({ kind: 'key', key: e.key });
      }, true);
    })();
    """

    /// Whether what covers a field at (x, y) is only something laid over it inside its own box, as an old-style
    /// placeholder is ("Password" in a span over the field, gone once you type): the field is still the one you see.
    /// Anything larger, or anything you could type in or press, hides it.
    static let placeholderCheck = """
    const placeholderOver = (el, x, y) => {
      const stack = document.elementsFromPoint(x, y), at = stack.indexOf(el);
      if (at <= 0) return false;
      const r = el.getBoundingClientRect(), m = 4;
      return stack.slice(0, at).every((over) => {
        if (/^(INPUT|SELECT|TEXTAREA|BUTTON|A|IFRAME|IMG|VIDEO|CANVAS|OBJECT|EMBED)$/.test(over.tagName)) return false;
        if (over.querySelector('input, select, textarea, button, a, iframe')) return false;
        const b = over.getBoundingClientRect();
        return b.left >= r.left - m && b.top >= r.top - m && b.right <= r.right + m && b.bottom <= r.bottom + m;
      });
    };

    """

    /// Shared `visible` and `inView` checks for `filler` and `generatedFiller`, so they can't drift.
    static let loginFields = placeholderCheck + """
    // Visible fields only: real size, on the page, not transparent or hidden by an ancestor, within half a screen of
    // the viewport, not clipped in a tiny box, not covered.
    const visible = (el) => {
      if (el.disabled || el.readOnly || el.type === 'hidden') return false;
      const r = el.getBoundingClientRect();
      if (r.width < 8 || r.height < 8) return false;
      if (r.right < 0 || r.left > innerWidth || r.bottom < -innerHeight / 2 || r.top > innerHeight * 1.5) return false;
      if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
      const style = getComputedStyle(el);
      if (style.visibility !== 'visible' || parseFloat(style.opacity) < 0.1) return false;
      for (let box = el.parentElement; box && box !== document.body; box = box.parentElement) {
        const o = getComputedStyle(box);
        const overflow = o.overflow + o.overflowX + o.overflowY;
        if (!/(hidden|clip|scroll|auto)/.test(overflow)) continue;
        const b = box.getBoundingClientRect();
        if (b.width < 8 || b.height < 8) return false;
        // A scrolling box can be scrolled to what's below; one that clips can't.
        if (!/(hidden|clip)/.test(overflow)) continue;
        const w = Math.min(r.right, b.right) - Math.max(r.left, b.left), h = Math.min(r.bottom, b.bottom) - Math.max(r.top, b.top);
        if (w < 8 || h < 8) return false;
      }
      if (r.top >= 0 && r.bottom <= innerHeight) {
        const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
        if (hit && hit !== el && !el.contains(hit) && !(hit.control === el) && !placeholderOver(el, r.left + r.width / 2, r.top + r.height / 2)) return false;
      }
      return true;
    };
    // The menu's field is in the viewport.
    const inView = (el) => {
      const r = el.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2;
      return x >= 0 && x <= innerWidth && y >= 0 && y <= innerHeight;
    };

    """

    /// Fills the first candidate the field accepts (`pattern`, lengths) into every new-password field of the focused
    /// form (password and confirmation); returns its index and the username so far.
    static let generatedFiller = loginFields + """
    // Checked at fill time: only the origin the menu was offered on.
    if (location.origin !== expectedOrigin) return { index: -1, moved: true };
    const active = document.activeElement;
    const scope = (active && active.form) || document;
    if (active && active.tagName === 'INPUT' && !inView(active)) return { index: -1, noField: true };
    const inputs = [...scope.querySelectorAll('input')].filter(visible);
    const passwords = inputs.filter((el) => el.type === 'password');
    const current = passwords.find((el) => /current-password/.test(el.autocomplete || ''));
    const fresh = passwords.filter((el) => el !== current && (/new-password/.test(el.autocomplete || '') || !/current-password/.test(el.autocomplete || '')));
    const targets = current || passwords.length < 3 ? fresh : fresh.slice(1);
    const field = targets.includes(active) ? active : targets[0];
    if (!field) return { index: -1, noField: true };
    const fits = (value) => {
      if (field.minLength > 0 && value.length < field.minLength) return false;
      if (field.maxLength > 0 && value.length > field.maxLength) return false;
      if (!field.pattern) return true;
      try { return new RegExp('^(?:' + field.pattern + ')$', 'v').test(value); } catch (e) {
        try { return new RegExp('^(?:' + field.pattern + ')$', 'u').test(value); } catch (e2) { return true; }
      }
    };
    const index = candidates.findIndex(fits);
    if (index < 0) return { index: -1 };
    const password = candidates[index];
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    // Marked as filled by Zigzag, so sending the form still names the login just saved.
    const filled = (window.__zigzagFilled = window.__zigzagFilled || new WeakSet());
    for (const el of targets) {
      filled.add(el);
      setter.call(el, password);
      el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertReplacementText' }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    }
    // Same fields as the last generated password on this page: a retry for the same form.
    const sameForm = (window.__zigzagGenerated || []).some((el) => targets.includes(el));
    // The fields holding it, so a press that may send their form is noticed (the password watcher's script).
    window.__zigzagGenerated = targets;
    const first = passwords[0];
    const users = inputs.filter((el) => ['text', 'email', 'tel', ''].includes(el.type) && el.value && inputs.indexOf(el) < inputs.indexOf(first));
    const marked = users.find((el) => /username|email/.test(el.autocomplete || '') || el.type === 'email');
    // A change form often names the account in a hidden field for password managers.
    const named = [...scope.querySelectorAll('input[autocomplete~="username"]')].find((el) => el.value && el.type !== 'password');
    return { index, sameForm, username: (marked || users[users.length - 1] || named || {}).value || '' };
    """

    /// Fills the focused form's fields for your details from `values` (keyed by autocomplete token), each field found
    /// by its autocomplete attribute or else its name; selects (country, state) pick the matching option. Fields
    /// already filled in are left as they are.
    static let formFiller = """
    // Checked here, at the moment of filling: only the site the card was offered on gets it.
    if (location.origin !== expectedOrigin) return 0;
    // The focused element, through open shadow roots (activeElement is only their host).
    let active = document.activeElement;
    while (active && active.shadowRoot && active.shadowRoot.activeElement) active = active.shadowRoot.activeElement;
    // Parent, crossing a shadow root to its host.
    const up = (el) => el.parentElement || (el.parentNode && el.parentNode.host) || null;
    // Phone and address fill only visible fields: the focused one and its form's (or nearby section's without a form),
    // at a real size, on screen now (not far down the page), not faded, not clipped in a tiny box, not covered.
    const visible = (el) => {
      if (el.disabled || el.readOnly || el.type === 'hidden') return false;
      const r = el.getBoundingClientRect();
      if (r.width < 20 || r.height < 10) return false;
      const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
      if (cx < 0 || cx > innerWidth || cy < 0 || cy > innerHeight) return false;
      if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
      const style = getComputedStyle(el);
      if (style.visibility !== 'visible') return false;
      // Combined opacity of the element and its ancestors.
      let opacity = 1;
      for (let box = el; box; box = up(box)) opacity *= parseFloat(getComputedStyle(box).opacity);
      if (opacity < 0.5) return false;
      for (let box = up(el); box && box !== document.body; box = up(box)) {
        const o = getComputedStyle(box);
        const overflow = o.overflow + o.overflowX + o.overflowY;
        if (!/(hidden|clip|scroll|auto)/.test(overflow)) continue;
        const b = box.getBoundingClientRect();
        if (b.width < 8 || b.height < 8) return false;
        // On screen means inside any box it's in too, scrolling or not.
        const w = Math.min(r.right, b.right) - Math.max(r.left, b.left), h = Math.min(r.bottom, b.bottom) - Math.max(r.top, b.top);
        if (w < 8 || h < 8) return false;
      }
      // Hit-test in its own shadow root; the document would return the host.
      const root = el.getRootNode();
      const hit = (root && root.elementFromPoint ? root : document).elementFromPoint(Math.min(cx, innerWidth - 1), Math.min(cy, innerHeight - 1));
      if (hit && hit !== el && !el.contains(hit) && !(hit.control === el)) return false;
      return true;
    };
    // A form with a section for shipping and one for billing (autocomplete "section-…", "shipping", "billing"):
    // only the part you're in.
    const section = (el) => ((el && el.autocomplete) || '').toLowerCase().split(/\\s+/).filter((t) => /^(section-|shipping$|billing$)/.test(t)).join(' ');
    const here = section(active);
    const guess = (el) => {
      const auto = (el.autocomplete || '').toLowerCase().split(/\\s+/).filter((t) => !/^(section-|shipping|billing|home|work|mobile)/.test(t)).pop();
      if (auto && values[auto] !== undefined) return auto;
      if (auto === 'country') return 'country';
      const h = ((el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || '') + ' ' + (el.getAttribute('aria-label') || '')).toLowerCase();
      if (/first.?name|given/.test(h)) return 'given-name';
      if (/last.?name|family|surname/.test(h)) return 'family-name';
      if (/e-?mail/.test(h)) return 'email';
      if (/phone|mobile|tel/.test(h)) return 'tel';
      if (/company|organi[sz]ation/.test(h)) return 'organization';
      if (/address.?(line)?.?2|apartment|suite|apt/.test(h)) return 'address-line2';
      if (/address|street/.test(h)) return 'address-line1';
      if (/city|town|locality/.test(h)) return 'address-level2';
      if (/state|province|region|county/.test(h)) return 'address-level1';
      if (/zip|postal|postcode/.test(h)) return 'postal-code';
      if (/country/.test(h)) return el.tagName === 'SELECT' ? 'country' : 'country-name';
      // The name you go by on a site is yours to pick, and the card has no middle name. Rails calls your own name
      // user[name], with the id user_name.
      if (auto === 'username' || auto === 'nickname' || auto === 'additional-name' || /middle[ _-]?name/.test(h)) return null;
      if (/user[ _-]?name|nick[ _-]?name|screen[ _-]?name/.test(h) && !/\\[name\\]$/.test(el.name || '')) return null;
      if (/name/.test(h)) return 'name';
      return null;
    };
    const setInput = (el, value) => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      el.focus(); setter.call(el, value);
      el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertReplacementText' }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    };
    const setSelect = (el, value, other) => {
      const want = [value, other].filter(Boolean).map((v) => v.toLowerCase());
      const option = [...el.options].find((o) => want.includes(o.value.toLowerCase()) || want.includes(o.text.trim().toLowerCase()));
      if (!option) return;
      el.value = option.value;
      el.dispatchEvent(new Event('change', { bubbles: true }));
    };
    if (!active || !['INPUT', 'SELECT'].includes(active.tagName) || !visible(active)) return 0;
    // Without a form, the nearest ancestor (a few levels up, never the whole page) holding other detail fields, widened
    // to its section when close. Fields belonging to another form inside are excluded.
    const around = () => {
      const part = 'section, fieldset, dialog, [role="group"], [role="form"], [role="dialog"], [role="region"]';
      const outside = (box) => !box || box === document.body || box === document.documentElement;
      // Its fields, including inside open shadow roots.
      const loose = (box) => {
        const found = [];
        const walk = (node) => {
          for (const el of node.querySelectorAll('*')) {
            if (el.matches('input, select') && !el.form) found.push(el);
            if (el.shadowRoot) walk(el.shadowRoot);
          }
        };
        if (box.shadowRoot) walk(box.shadowRoot);
        walk(box);
        return found;
      };
      let box = up(active);
      for (let level = 0; level < 4 && !outside(box); level++, box = up(box)) {
        if (!loose(box).some((el) => el !== active && guess(el))) {
          if (box.matches(part)) return [active];
          continue;
        }
        let wider = box;
        for (let more = 0; more < 3 && !wider.matches(part); more++) {
          const next = up(wider);
          if (outside(next)) break;
          wider = next;
        }
        return loose(wider.matches(part) ? wider : box);
      }
      return [active];
    };
    const fields = active.form ? [...active.form.elements].filter((el) => ['INPUT', 'SELECT'].includes(el.tagName)) : around();
    window.__zigzagFilling = true;
    let filled = 0;
    try {
      for (const el of fields.filter((el) => visible(el) && section(el) === here)) {
        const key = guess(el);
        if (!key) continue;
        if (el.tagName === 'SELECT') {
          if (key === 'country') setSelect(el, values['country'], values['country-name']);
          else if (key === 'address-level1') setSelect(el, values['address-level1']);
          continue;
        }
        if (el.value || !['text', 'email', 'tel', ''].includes(el.type)) continue;
        const value = key === 'address-line1' && !values['address-line1'] ? values['street-address'] : values[key];
        if (value) { setInput(el, value); filled++; }
      }
    } finally { setTimeout(() => { window.__zigzagFilling = false; }, 0); }
    return filled;
    """

    /// Fills the focused form: the username field (if there is one) and the password field, the way typing would.
    /// An empty username or password leaves its field as it is. `mark` (true unless given) marks the fields as filled
    /// by Zigzag, so signing in with them counts as your login.
    static let filler = loginFields + """
    // Checked here, at the moment of filling: only the exact site the login belongs to gets it.
    if (location.origin !== expectedOrigin) return { moved: true };
    const active = document.activeElement;
    const scope = (active && active.form) || document;
    if (active && active.tagName === 'INPUT' && !inView(active)) return { password: false, username: false, usernameEmpty: false };
    const inputs = [...scope.querySelectorAll('input')].filter(visible);
    // The password field you picked the login in, unless it's marked for a new password; then the current
    // password's field; and on a form only for new passwords (a sign-up, or a sign-in that looks like one), the
    // field you're in after all: you chose a saved login for it.
    const yours = active && active.type === 'password' && inputs.includes(active) ? active : null;
    const passwordField = (yours && !/new-password/.test(yours.autocomplete || '') ? yours : null)
      || inputs.find((el) => el.type === 'password' && !/new-password/.test(el.autocomplete || '')) || yours;
    const userFields = inputs.filter((el) => ['text', 'email', 'tel', ''].includes(el.type));
    const userField = userFields.find((el) => /username|email/.test(el.autocomplete || ''))
      || (passwordField ? userFields.filter((el) => inputs.indexOf(el) < inputs.indexOf(passwordField)).pop() : null)
      || (active && userFields.includes(active) ? active : null);
    const remember = typeof mark === 'undefined' || mark === true;
    const set = (el, value) => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      // Filled by Zigzag, as you asked: signing in with it counts as your login.
      if (remember) (window.__zigzagFilled = window.__zigzagFilled || new WeakSet()).add(el);
      el.focus();
      setter.call(el, value);
      el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertReplacementText' }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    };
    // Focusing the fields to fill them mustn't bring the menu back.
    window.__zigzagFilling = true;
    try {
      if (userField && username) set(userField, username);
      if (passwordField && password) set(passwordField, password);
      // A login from the Mac's list with no username: the cursor goes to the empty username field.
      if (typeof caretToUsername !== 'undefined' && caretToUsername === true && !username && userField && !userField.value) userField.focus();
    } finally {
      setTimeout(() => { window.__zigzagFilling = false; }, 0);
    }
    return { password: !!(passwordField && password), username: !!(userField && username), usernameEmpty: !!(userField && !userField.value),
             usernameFocused: !!userField && document.activeElement === userField };
    """
}

/// The list under a sign-in field: one row per saved login, newest used first, or a strong new password.
final class AutofillMenu: FloatingPanelView {
    enum Item {
        case login(Credential)
        case generate
        case contact
        /// Nothing saved for this site: a way to look.
        case missing
        /// Nothing saved at all: bring passwords over from this browser.
        case importFrom(String)
        /// Logins saved for other parts of the site (mail.example.com, signing in on www.example.com): listed only
        /// once you ask for them.
        case elsewhere([Credential])
        /// Something this field can't have, and why: a dimmed row that does nothing, rather than a menu that's
        /// quietly missing a row.
        case note(Note)
        /// The Mac's own list of passwords: the Passwords app and password manager apps.
        case systemPasswords
        /// A passkey saved on this Mac for the site, which the page waits for.
        case passkey(SavedPasskey)
        /// The page waits for a passkey and macOS hasn't been asked whether Zigzag may list them: asks it.
        case allowPasskeys
    }

    enum Note {
        /// A private window keeps no new password, so it offers no strong one.
        case privateWindow
    }

    /// The most rows the menu lists.
    static let maxRows = 8

    /// Ignores clicks for the first half second so a page can't pop it up under a click aimed elsewhere (a "click here,
    /// fast" game). Return waits the same (`Autofill`'s key handling); arrows work at once.
    private let shownAt = ProcessInfo.processInfo.systemUptime
    static let quietFor: TimeInterval = 0.5

    static func takesInput(shownFor: TimeInterval) -> Bool { shownFor > quietFor }
    /// Passwords… takes a click at once: it fills nothing by itself, the Mac's list still needs your pick (#378).
    static func takesClick(on item: Item, shownFor: TimeInterval) -> Bool {
        if case .systemPasswords = item { return true }
        return takesInput(shownFor: shownFor)
    }
    static func takesKey(_ key: String, shownFor: TimeInterval) -> Bool { key != "Enter" || takesInput(shownFor: shownFor) }
    func takesKey(_ key: String) -> Bool { Self.takesKey(key, shownFor: ProcessInfo.processInfo.systemUptime - shownAt) }
    var takesInput: Bool { Self.takesInput(shownFor: ProcessInfo.processInfo.systemUptime - shownAt) }

    /// In a visible, front window and fully inside the page.
    var isOnScreen: Bool {
        guard let window, window.isVisible, window.isKeyWindow, window.occlusionState.contains(.visible), let superview, !isHidden else { return false }
        return superview.visibleRect.contains(frame)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        let row = rows.first { hit === $0 || hit.isDescendant(of: $0) }
        let shownFor = ProcessInfo.processInfo.systemUptime - shownAt
        if let row { return Self.takesClick(on: row.item, shownFor: shownFor) ? hit : self }
        return takesInput ? hit : self
    }

    /// A click on the menu that isn't on a row (or comes too soon) ends here, never on the page or window behind.
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    private var rows: [AutofillRow] = []
    private let footer = PillButton(title: String(localized: "Manage Passwords", comment: "Link at the bottom of the menu that fills a password into a page: opens the Passwords window."), style: .quiet)
    private let footerLine = ColorView(color: Tokens.Color.separator)
    private let hasFooter: Bool
    private var selection = -1 {
        didSet {
            rows.enumerated().forEach { $0.element.isSelected = $0.offset == selection }
            moveHighlight()
        }
    }
    private let highlight = HighlightGlide()
    private var highlighted: Int?
    var onPick: ((Item) -> Void)?
    /// The pointer chose a row, or left the one chosen.
    var onHoverSelect: (() -> Void)?

    private let pad = Tokens.Metric.panelInset
    private let rowHeight = Tokens.Space.x10 + Tokens.Space.x1

    init(items: [Item], origin: Origin) {
        hasFooter = items.contains { switch $0 { case .login, .elsewhere: true; default: false } }
        super.init(frame: .zero)
        if hasFooter {
            [footerLine, footer].forEach { addSubview($0) }
            footer.onClick = { _ in
                Autofill.shared.hide()
                PasswordsWindowController.show()
            }
        }
        radius = Tokens.Radius.panel
        addSubview(highlight)
        rows = items.enumerated().map { index, item in
            let row = AutofillRow(item: item, origin: origin)
            row.onClick = { [weak self] _ in self?.onPick?(item) }
            row.hoverChanged = { [weak self, weak row] on in
                guard let self, let row else { return }
                // As in MenuPanel: the pointer and the keys move one choice, which Return fills.
                if on { self.selection = row.isEnabled ? index : -1 } else if self.selection == index { self.selection = -1 } else { return }
                self.onHoverSelect?()
            }
            row.pressChanged = { [weak self] pressed in self?.highlight.showPressed(pressed) }
            addSubview(row)
            return row
        }
        setAccessibilityRole(.menu)
        setAccessibilityLabel(String(localized: "Passwords", comment: "What VoiceOver calls the menu that fills a password into a page."))
        onLayout = { [weak self] in self?.layoutRows() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Reuse the rows already loaded, leaving the menu alone unless a passkey row can be added.
    func addingLatePasskeys(in webView: WKWebView, origin: Origin, suggestions: PasskeySuggestions) async -> [Item]? {
        // Keep the highlighted row in place if the user starts navigating during the lookup.
        guard selection < 0 else { return nil }
        let items = rows.map(\.item)
        for item in items {
            switch item {
            case .passkey, .allowPasskeys, .generate, .note: return nil
            case .login(let login) where login.origin.host != origin.host: return nil // Already showing other sites.
            default: break
            }
        }
        let passkeys = await suggestions.items(in: webView, origin: origin)
        guard selection < 0, !passkeys.isEmpty else { return nil }
        if case .contact = items.first { return Autofill.formItems(passkeys: passkeys, offerContact: true) }
        let logins = items.flatMap { item -> [Credential] in
            switch item {
            case .login(let login): [login]
            case .elsewhere(let others): others
            default: []
            }
        }
        return Autofill.menuItems(logins, on: origin, passkeys: passkeys)
    }

    private let footerHeight = Tokens.Space.x8

    var contentHeight: CGFloat { pad * 2 + CGFloat(rows.count) * rowHeight + (hasFooter ? footerHeight + pad : 0) }

    var selected: Item? { rows.indices.contains(selection) ? rows[selection].item : (rows.count == 1 ? rows[0].item : nil) }

    var isPointerInside: Bool {
        guard let window else { return false }
        return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    func move(_ delta: Int) {
        guard !rows.isEmpty else { return }
        selection = selection < 0 ? (delta > 0 ? 0 : rows.count - 1) : (selection + delta + rows.count) % rows.count
        // The cursor stays in the page's field, so VoiceOver has to be told.
        Announcement.post(rows[selection].spoken)
    }

    #if DEBUG
    var debugRows: [String] { rows.map(\.debugName) }
    func debugRowFrame(_ index: Int) -> NSRect? { rows.indices.contains(index) ? rows[index].frame : nil }
    /// The pointer over row `index`, or off it.
    func debugHover(_ index: Int, _ on: Bool) { if rows.indices.contains(index) { rows[index].isHovered = on } }
    /// The one highlight: where it is, and whether it's showing.
    var debugHighlight: (frame: NSRect, shown: Bool, gliding: Bool) {
        (highlight.frame, highlighted != nil, highlight.layer?.animation(forKey: "glide") != nil)
    }
    /// Whether any row paints a fill of its own.
    var debugRowsFilled: Bool { rows.contains { $0.layer?.backgroundColor != nil } }
    #endif

    /// One highlight on the row the pointer or the arrow keys chose last, gliding between them.
    private func moveHighlight() {
        let next = rows.indices.contains(selection) ? selection : nil
        guard next != highlighted else { return }
        let old = highlighted
        highlighted = next
        highlight.move(to: next.map { rows[$0].frame }, wasShown: old != nil)
    }

    private func layoutRows() {
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(x: pad, y: pad + CGFloat(index) * rowHeight, width: bounds.width - pad * 2, height: rowHeight)
        }
        if let highlighted, rows.indices.contains(highlighted) { highlight.follow(rows[highlighted].frame) }
        guard hasFooter else { return }
        let y = pad + CGFloat(rows.count) * rowHeight + pad / 2
        footerLine.frame = NSRect(x: pad + Tokens.Space.x2, y: y, width: bounds.width - (pad + Tokens.Space.x2) * 2, height: Tokens.Metric.hairline)
        let fh = Tokens.Page.controlHeight
        footer.frame = NSRect(x: pad, y: y + pad / 2 + (footerHeight - fh) / 2, width: footer.fittingWidth, height: fh)
    }
}

final class AutofillRow: InteractiveView {
    let item: AutofillMenu.Item
    private let icon = NSImageView()
    private let name: Label
    private let detail: Label

    init(item: AutofillMenu.Item, origin: Origin) {
        self.item = item
        switch item {
        case .login(let login):
            name = Label(login.shownUsername, font: Tokens.Font.body(.medium),
                         color: login.username.isEmpty ? Tokens.Color.textSecondary : Tokens.Color.textPrimary)
            detail = Label(String(localized: "Password for \(login.origin.displayName)", comment: "Under a login in the menu that fills a password into a page. The placeholder is a site, like github.com."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = origin.url.flatMap { FaviconStore.shared.cachedIcon(for: $0) } ?? Tokens.Symbol.image("key")
            icon.contentTintColor = Tokens.Color.textSecondary
        case .importFrom(let browser):
            name = Label(String(localized: "Bring your passwords from \(browser)", comment: "A row in the fill-password menu when nothing is saved yet. The placeholder is a browser, like Chrome."), font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "Import them, and sign in here in one click", comment: "Under the row offering to import passwords, in the fill-password menu."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("square.and.arrow.down")
            icon.contentTintColor = Tokens.Color.accent
        case .elsewhere(let logins):
            let site = PublicSuffix.registrableDomain(origin.host) ?? origin.displayName
            name = Label(String(localized: "From other parts of \(site)", comment: "A quiet row in the fill-password menu: shows the logins saved for other addresses on the same site. The placeholder is a site, like example.com."), font: Tokens.Font.body(.medium), color: Tokens.Color.textSecondary)
            var hosts: [String] = []
            for login in logins where !hosts.contains(login.origin.displayName) { hosts.append(login.origin.displayName) }
            detail = Label(ListFormatter.localizedString(byJoining: hosts), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("chevron.right")
            icon.contentTintColor = Tokens.Color.textSecondary
        case .missing:
            name = Label(String(localized: "No saved password for \(PublicSuffix.registrableDomain(origin.host) ?? origin.displayName)", comment: "A row in the fill-password menu. The placeholder is a site, like github.com."), font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "Search your passwords", comment: "Under the row saying nothing is saved for a site, in the fill-password menu."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("key")
            icon.contentTintColor = Tokens.Color.textSecondary
        case .contact:
            name = Label(String(localized: "Fill from My Card", comment: "A row in the menu that fills a form. My Card is the person's own card in Contacts, as macOS calls it."), font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "Name, email, phone and address, from Contacts", comment: "Under Fill from My Card in the menu that fills a form."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("person.crop.circle")
            icon.contentTintColor = Tokens.Color.accent
        case .generate:
            name = Label(String(localized: "Use Strong Password", comment: "A row in the fill-password menu on a sign-up form: fill in a password Zigzag makes."), font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "Saved to your Keychain for \(origin.displayName)", comment: "Under Use Strong Password in the fill-password menu. The placeholder is a site, like github.com."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("key.viewfinder")
            icon.contentTintColor = Tokens.Color.accent
        case .systemPasswords:
            name = Label(String(localized: "Passwords…", comment: "A row at the bottom of the fill-password menu: opens the Mac’s own list of passwords to pick one from, as Edit › AutoFill › Passwords… does in other apps."), font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "From your password apps", comment: "Under Passwords… in the fill-password menu: Apple’s Passwords app, and password manager apps like 1Password or Dashlane."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("key")
            icon.contentTintColor = Tokens.Color.accent
        case .passkey(let passkey):
            name = Label(passkey.name, font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "Passkey for \(passkey.relyingParty)", comment: "Under a saved passkey in the menu that fills a password into a page. The placeholder is a site, like github.com."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("person.badge.key")
            icon.contentTintColor = Tokens.Color.textSecondary
        case .allowPasskeys:
            name = Label(String(localized: "Use a Saved Passkey", comment: "A row in the fill-password menu on a site that takes passkeys, before macOS has been asked whether Zigzag may list the passkeys saved on this Mac. Picking it asks."), font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
            detail = Label(String(localized: "macOS asks once whether Zigzag may list them", comment: "Under Use a Saved Passkey in the fill-password menu: picking it shows macOS's prompt about passkey access."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("person.badge.key")
            icon.contentTintColor = Tokens.Color.accent
        case .note(.privateWindow):
            name = Label(String(localized: "No strong password in a private window", comment: "A dimmed row in the fill-password menu on a sign-up form in a private window, in place of Use Strong Password."), font: Tokens.Font.body(.medium), color: Tokens.Color.textSecondary)
            detail = Label(String(localized: "Private windows don’t save new passwords", comment: "Under the dimmed row saying a private window offers no strong password, in the fill-password menu."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
            icon.image = Tokens.Symbol.image("key.slash")
            icon.contentTintColor = Tokens.Color.textSecondary
        }
        super.init(frame: .zero)
        if case .note = item { isEnabled = false }
        layer?.cornerRadius = Tokens.Radius.field
        layer?.cornerCurve = .continuous
        icon.imageScaling = .scaleProportionallyUpOrDown
        [icon, name, detail].forEach { addSubview($0) }
        setAccessibilityRole(.menuItem)
        setAccessibilityLabel(name.stringValue)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    /// What VoiceOver says when the arrow keys reach it.
    var spoken: String { [name.stringValue, detail.stringValue].filter { !$0.isEmpty }.joined(separator: ", ") }

    #if DEBUG
    var debugName: String { name.stringValue }
    #endif

    override func layout() {
        super.layout()
        let side = Tokens.Space.x4
        icon.frame = NSRect(x: Tokens.Space.x2 + 2, y: (bounds.height - side) / 2, width: side, height: side)
        let x = icon.frame.maxX + Tokens.Space.x3
        let total = name.lineHeight + detail.lineHeight
        let top = (bounds.height - total) / 2
        name.frame = NSRect(x: x, y: top, width: bounds.width - x - Tokens.Space.x2, height: name.lineHeight)
        detail.frame = NSRect(x: x, y: name.frame.maxY, width: bounds.width - x - Tokens.Space.x2, height: detail.lineHeight)
    }

    // The menu's one gliding highlight shows hover, the keys' choice and the press; the row draws none of its own.
    override func stateDidChange(animated: Bool) {}
}
