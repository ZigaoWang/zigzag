import AppKit
import WebKit

/// Notices logins as they happen and offers to save them once the site has taken them. The watching script runs in
/// Zigzag's own script world, where neither the page nor extensions can see it; the password goes from its message
/// straight into a `SecretString`, and nothing about it is logged.
///
/// A login is held, per tab or pop-up window, from the moment it's sent until the site answers: offered once the tab is
/// on a page without the sign-in form (or on another site) or the pop-up closes itself, dropped if the form comes back
/// with its password empty. A mistyped password is never offered, so it can't replace a good saved one.
@MainActor
final class PasswordCapture: NSObject, WKScriptMessageHandler {
    static let shared = PasswordCapture()
    static let messageName = "zigzagPassword"
    /// Tests put a vault of their own here.
    var store = PasswordStore.shared

    /// Offer to save passwords, chosen for each profile. On by default, unless a password-manager extension is
    /// handling them there. Never where the profile isn't given your data (`Profile.getsYourData`).
    static func offersToSave(in profile: Profile) -> Bool {
        profile.getsYourData && PasswordManagers.zigzagHandles(chosen: ProfileKey.offersToSavePasswords.choice(in: profile.id), managerOn: PasswordManagers.active(in: profile) != nil)
    }

    static func setOffersToSave(_ on: Bool, in profile: Profile) {
        UserDefaults.standard.set(on, forKey: ProfileKey.offersToSavePasswords.name(in: profile.id))
    }

    /// For logins split over two pages: the username from the first step, per tab or pop-up, for a couple of minutes.
    private var pendingUsernames: [ObjectIdentifier: (origin: Origin, username: String, at: Date)] = [:]

    /// A login that was sent, waiting for the site's answer.
    private final class HeldLogin {
        let origin: Origin
        var username: String
        let password: SecretString
        let isChange: Bool
        let sent: Date
        weak var owner: PageOwner?
        /// Sent from a frame of another site (an embedded sign-in): the page the tab was on then. The tab's own page
        /// says nothing about how the frame's sign-in went, so only the tab moving on counts as it having worked.
        let framedOn: URL?
        /// Sent as its page went away, not at a press.
        let leaving: Bool
        var urlToken: SignalToken?
        var checks: [DispatchWorkItem] = []

        init(origin: Origin, username: String, password: SecretString, isChange: Bool, owner: PageOwner, framedOn: URL?, sent: Date = Date(),
             leaving: Bool = false) {
            self.origin = origin
            self.username = username
            self.password = password
            self.isChange = isChange
            self.owner = owner
            self.framedOn = framedOn
            self.sent = sent
            self.leaving = leaving
        }
    }

    /// Per tab or pop-up: the login sent there whose answer hasn't come yet.
    private var held: [ObjectIdentifier: HeldLogin] = [:]
    /// Per open pop-up: the last login sent there, once the site has taken it, to ask about when the window closes.
    private var taken: [ObjectIdentifier: HeldLogin] = [:]

    /// A Use Strong Password password, saved as a pending login (`Credential.isPendingGenerated`) until the site
    /// accepts it. Another for the same form before the first could be sent replaces it; one for another form is kept
    /// too.
    private final class PendingGenerated {
        let origin: Origin
        let id: UUID
        let password: SecretString
        let username: String
        weak var owner: PageOwner?
        /// The last press that may have sent its form (a button, or Return in one of its fields).
        var attempted: Date?
        var urlToken: SignalToken?
        var checks: [DispatchWorkItem] = []

        init(origin: Origin, id: UUID, password: SecretString, username: String, owner: PageOwner?) {
            self.origin = origin
            self.id = id
            self.password = password
            self.username = username
            self.owner = owner
        }

        func stopWatching() {
            urlToken = nil
            checks.forEach { $0.cancel() }
            checks = []
        }
    }

    private var generated: [PendingGenerated] = []

    /// The watched one holding `password` on `origin`.
    private func pendingGenerated(on origin: Origin, matching password: SecretString) -> PendingGenerated? {
        generated.last { $0.origin == origin && $0.password.matches(password) }
    }

    private func isWatched(_ pending: PendingGenerated) -> Bool { generated.contains { $0 === pending } }

    /// How long a filled strong password is watched for its form going through.
    private static let watchGeneratedFor: TimeInterval = 30 * 60
    /// How long after a press that may have sent the form a new page, or a new address, counts as its answer.
    nonisolated static let attemptCountsFor: TimeInterval = 45

    /// What the page in a tab shows after a login was sent.
    nonisolated struct PageAfterLogin: Equatable, Sendable {
        /// The host of the page now.
        var host: String?
        /// A password field a person can see.
        var hasPasswordField: Bool
        /// …with something in it.
        var passwordFilled: Bool
    }

    nonisolated enum Verdict: Equatable, Sendable {
        /// The site took it: offer to save or update.
        case offer
        /// The sign-in failed: forget it, offering nothing.
        case drop
        /// Can't tell yet (still on the form, the password still in it).
        case wait
    }

    /// Whether a login sent on `loginHost` worked, from the page the tab is on now. Another site means it went
    /// through (signed in, on to the app); on the same site, the form gone means it worked, the form back with its
    /// password empty means it didn't, and the password still typed in means the site hasn't answered.
    nonisolated static func verdict(loginHost: String, page: PageAfterLogin) -> Verdict {
        if let host = page.host?.lowercased(), !host.isEmpty, site(of: host) != site(of: loginHost.lowercased()) { return .offer }
        if !page.hasPasswordField { return .offer }
        return page.passwordFilled ? .wait : .drop
    }

    /// The site a host belongs to: a sign-in often hops between its hosts (accounts. to www.).
    nonisolated private static func site(of host: String) -> String { PublicSuffix.registrableDomain(host) ?? host }

    /// How long a sent login waits for the site's answer before it's forgotten.
    private static let holdFor: TimeInterval = 180

    static var script: WKUserScript {
        WKUserScript(source: watcher, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let owner = message.webView.flatMap({ Autofill.owner(of: $0) }),
              !owner.isPrivate, let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        let security = message.frameInfo.securityOrigin
        let origin = Origin(scheme: security.protocol, host: security.host.lowercased(), port: security.port == 0 ? nil : security.port)
        guard origin.scheme == "https" || origin.scheme == "http" else { return }
        let key = ObjectIdentifier(owner)
        let typedUsername = (body["username"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // A new page finished loading in the tab: the site's answer to a login sent before it, if one is waiting.
        if kind == "page" {
            guard message.frameInfo.isMainFrame else { return }
            let page = PageAfterLogin(host: origin.host, hasPasswordField: body["form"] as? Bool ?? false, passwordFilled: body["filled"] as? Bool ?? false)
            if held[key] != nil { judge(key, page: page) }
            pageChanged(in: owner, page: page)
            return
        }
        // A press that may have sent the form a strong password was filled into.
        if kind == "attempt" {
            if message.frameInfo.isMainFrame, let pending = generated.last(where: { $0.origin == origin && $0.owner === owner }) { pending.attempted = Date() }
            return
        }
        // A pop-up's own Cancel, where a password sent before it may have been turned down.
        if kind == "cancel" {
            if owner is PopupWindowController { release(key) }
            return
        }
        // A link off a form that still has the password in it: a wrong one, or one never sent.
        if kind == "left" {
            release(key)
            return
        }
        if kind == "username" {
            if !typedUsername.isEmpty { pendingUsernames[key] = (origin, typedUsername, Date()) }
            return
        }
        guard kind == "login" || kind == "change", let raw = body["password"] as? String, !raw.isEmpty else { return }
        let password = SecretString(raw)
        var username = typedUsername
        if username.isEmpty, let pending = pendingUsernames[key], pending.origin == origin, Date().timeIntervalSince(pending.at) < 120 {
            username = pending.username
        }
        pendingUsernames[key] = nil
        // A strong password Zigzag filled is settled whatever Offer to save says: choosing it was saying to keep it.
        let isGenerated = pendingGenerated(on: origin, matching: password) != nil
        guard Self.watches(offersToSave: Self.offersToSave(in: owner.passwordProfile), isGenerated: isGenerated) else { return }
        let framed = !message.frameInfo.isMainFrame && owner.passwordPageURL?.host()?.lowercased() != origin.host
        hold(HeldLogin(origin: origin, username: username, password: password, isChange: kind == "change", owner: owner,
                       framedOn: framed ? owner.passwordPageURL : nil, leaving: body["leaving"] as? Bool ?? false), key: key)
    }

    /// Keeps a sent login until the site answers. The answer is usually a new page, which reports itself; a site that
    /// signs in without one (it changes its address, or just takes the form away) is checked on now and then.
    private func hold(_ login: HeldLogin, key: ObjectIdentifier) {
        release(key)
        taken[key] = nil
        held[key] = login
        login.urlToken = login.owner?.observePasswordPageURL { [weak self] in self?.check(key, after: 0.8) }
        for delay in [3.0, 8.0, 20.0] { check(key, after: delay) }
        let expire = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if self?.held[key] === login { self?.release(key) } }
        }
        login.checks.append(expire)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdFor, execute: expire)
    }

    private func release(_ key: ObjectIdentifier) {
        guard let login = held.removeValue(forKey: key) else { return }
        login.urlToken = nil
        login.checks.forEach { $0.cancel() }
    }

    /// A pop-up's page closed its window, as sign-ins do once they're done: the site took what was sent there.
    func closedItself(_ popup: PopupWindowController) {
        let now = Date(), key = ObjectIdentifier(popup)
        let pressed = popup.pagesThatMayCloseIt.compactMap { PageInput.sincePress(in: $0) }.min().map { now.addingTimeInterval(-$0) }
        if let login = held[key], Self.closingTakes(sent: login.sent, leaving: login.leaving, pressed: pressed, closed: now) {
            judge(key, verdict: .offer)
        }
        for pending in generated where pending.owner === popup {
            guard let attempted = pending.attempted, Self.closingTakes(sent: attempted, pressed: pressed, closed: now) else { continue }
            settleIfTaken(pending, page: PageAfterLogin(host: nil, hasPasswordField: false, passwordFilled: false))
        }
    }

    /// Whether a pop-up closing itself says a login sent there was taken: not once you've pressed something since, there or
    /// in the page that opened it, which may be a Cancel after a wrong password. The second allows for a double-click on
    /// its button. Nor when it closes at the press that seemed to send the login, too soon for any site to answer: that was
    /// its Cancel.
    nonisolated static func closingTakes(sent: Date, leaving: Bool = false, pressed: Date?, closed: Date) -> Bool {
        guard leaving || closed.timeIntervalSince(sent) >= 0.1 else { return false }
        return pressed.map { $0 < sent.addingTimeInterval(1) } ?? true
    }

    /// A pop-up's window closed: a login the site hasn't answered goes with it, and one it took is asked about, by what's
    /// saved now. The window may have been open for hours since.
    func forget(_ popup: PopupWindowController) {
        let key = ObjectIdentifier(popup)
        release(key)
        pendingUsernames[key] = nil
        for pending in generated where pending.owner === popup { pending.urlToken = nil }
        guard let login = taken.removeValue(forKey: key) else { return }
        Task {
            let offers = Self.offersToSave(in: popup.passwordProfile)
            guard let kind = await question(about: login, offers: offers, unlessChangedSince: login.sent) else { return }
            popup.askToSave(kind, origin: login.origin, password: login.password)
        }
    }

    #if DEBUG
    /// A login taken in `popup` is asked about when its window closes.
    func debugAsks(onClosing popup: PopupWindowController) -> Bool { taken[ObjectIdentifier(popup)] != nil }
    #endif

    /// Asks the tab's page how it looks now. Not while a new page is on its way: that one reports itself once it's
    /// loaded, and a half-built page could look like the form had gone.
    private func check(_ key: ObjectIdentifier, after delay: TimeInterval) {
        guard let login = held[key] else { return }
        let work = DispatchWorkItem { [weak self, weak login] in
            MainActor.assumeIsolated {
                guard let self, let login, self.held[key] === login, let owner = login.owner, !owner.isClosed,
                      let webView = owner.passwordPage, !webView.isLoading else { return }
                // Only whether there's a password field and whether it's filled; never what's in it.
                webView.evaluateJavaScript(Self.stateCall, in: nil, in: .defaultClient) { [weak self, weak login, weak owner] result in
                    guard let self, let login, self.held[key] === login, let owner,
                          case .success(let value) = result, let state = value as? [String: Any] else { return }
                    self.judge(key, page: PageAfterLogin(host: owner.passwordPageURL?.host(), hasPasswordField: state["form"] as? Bool ?? false,
                                                         passwordFilled: state["filled"] as? Bool ?? false))
                }
            }
        }
        login.checks.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func judge(_ key: ObjectIdentifier, page: PageAfterLogin) {
        guard let login = held[key] else { return }
        if let framedOn = login.framedOn {
            // Still on the page that held the frame: wait, and if the tab never moves on, nothing is offered.
            guard let now = login.owner?.passwordPageURL, now != framedOn else { return }
            judge(key, verdict: .offer)
            return
        }
        judge(key, verdict: Self.verdict(loginHost: login.origin.host, page: page))
    }

    private func judge(_ key: ObjectIdentifier, verdict: Verdict) {
        guard let login = held[key] else { return }
        switch verdict {
        case .wait:
            return
        case .drop:
            release(key)
        case .offer:
            release(key)
            guard let owner = login.owner, !owner.isClosed else { return }
            let offers = Self.offersToSave(in: owner.passwordProfile)
            let pending = pendingGenerated(on: login.origin, matching: login.password)
            guard Self.watches(offersToSave: offers, isGenerated: pending != nil) else { return }
            if let pending {
                forgetGenerated(pending)
                // The form's username, or else the one the strong password was made for.
                if login.username.isEmpty { login.username = pending.username }
            }
            ask(about: login, in: owner) { await self.question(about: login, offers: offers) }
        }
    }

    /// Asks what `question` finds to ask about a login the site took. In a pop-up still open the login waits for its
    /// window to close (`forget`).
    private func ask(about login: HeldLogin, in owner: PageOwner, _ question: @escaping () async -> SavePasswordPrompt.Kind?) {
        let popup = owner as? PopupWindowController
        if let popup { taken[ObjectIdentifier(popup)] = nil }
        Task {
            guard let kind = await question() else { return }
            if let popup, !popup.isClosed {
                taken[ObjectIdentifier(popup)] = login
            } else {
                owner.askToSave(kind, origin: login.origin, password: login.password)
            }
        }
    }

    /// Whether a sent login is watched for the site's answer: always for a strong password Zigzag filled, which is
    /// settled whatever Offer to save says; otherwise only when Zigzag offers to save.
    nonisolated static func watches(offersToSave: Bool, isGenerated: Bool) -> Bool { offersToSave || isGenerated }

    /// Whether a strong password whose form was never seen sent (a page that sends it by script) is settled by the
    /// page the tab is on now: only soon after a press that may have sent it, and only once the site has taken it,
    /// the way `verdict` reads a sent login. A link followed, or an address typed, with no such press settles
    /// nothing, so a password the site never got never takes the account's place.
    nonisolated static func settlesGenerated(attempted: Date?, now: Date, loginHost: String, page: PageAfterLogin) -> Bool {
        guard let attempted else { return false }
        let since = now.timeIntervalSince(attempted)
        guard since >= 0, since < attemptCountsFor else { return false }
        return verdict(loginHost: loginHost, page: page) == .offer
    }

    // MARK: Strong passwords

    /// Saves a generated password as its own pending login (never over the account's) and watches the tab for the form
    /// submitting. Another for the same form before submit replaces it, so retries leave one. `sameForm`: the script
    /// found the same fields on the same page.
    @discardableResult
    func filledGenerated(_ password: SecretString, origin: Origin, username: String, sameForm: Bool, in owner: PageOwner?) async throws -> Credential {
        let previous = generated.last { $0.origin == origin && $0.owner === owner }
        let replacing = previous.flatMap { Self.replacesPending(attempted: $0.attempted, sameForm: sameForm) ? $0.id : nil }
        let credential = try await Self.keepGenerated(password, origin: origin, username: username, replacing: replacing, in: store)
        if let previous, previous.id == credential.id { forgetGenerated(previous) }
        let pending = PendingGenerated(origin: origin, id: credential.id, password: password, username: username, owner: owner)
        generated.append(pending)
        watch(pending)
        return credential
    }

    /// A new generated password replaces the tab's last one only for the same form and only if it can't have been sent.
    /// One that may have been (a press on its form or another, maybe via an unrecognized clickable box) stays, since
    /// the site may have accepted it.
    nonisolated static func replacesPending(attempted: Date?, sameForm: Bool) -> Bool { sameForm && attempted == nil }

    /// Generated passwords are never pruned by age: one the site accepted unseen (a verification step that outlasted
    /// the watch, cookie-only sign-ins afterwards) may be the only copy. One is removed only when a later one for the
    /// same site and account settles (`dropEarlierStandIns`); until then Passwords lists it as generated.

    /// Deletes pending generated passwords on `origin` for `account` up to `settled`. Ones for no or another account
    /// stay for you to assign. Returns the count removed.
    @discardableResult
    static func dropEarlierStandIns(origin: Origin, account: String, settled: Credential, in store: PasswordStore) async -> Int {
        guard !account.isEmpty else { return 0 }
        let saved = (try? await store.credentials(for: origin)) ?? []
        var removed = 0
        for candidate in saved where candidate.isPendingGenerated && candidate.id != settled.id && candidate.created <= settled.created
            && candidate.generatedFor.caseInsensitiveCompare(account) == .orderedSame {
            if (try? await store.delete(candidate.id)) != nil { removed += 1 }
        }
        return removed
    }

    /// Saves a strong password as a pending login: over the pending one `replacing` names when it's still there and
    /// still pending on this site, otherwise as a new one.
    static func keepGenerated(_ password: SecretString, origin: Origin, username: String, replacing: UUID?,
                              in store: PasswordStore) async throws -> Credential {
        if let replacing, var earlier = try await store.credentials(for: origin).first(where: { $0.id == replacing && $0.isPendingGenerated }) {
            earlier.generatedFor = username
            earlier.modified = Date()
            try await store.update(earlier, password: password)
            return earlier
        }
        return try await store.saveGenerated(origin: origin, for: username, password: password)
    }

    private func watch(_ pending: PendingGenerated) {
        pending.urlToken = pending.owner?.observePasswordPageURL { [weak self, weak pending] in
            if let pending { self?.checkGenerated(pending, after: 0.8) }
        }
        let expire = DispatchWorkItem { [weak self, weak pending] in
            MainActor.assumeIsolated { if let pending { self?.forgetGenerated(pending) } }
        }
        pending.checks.append(expire)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.watchGeneratedFor, execute: expire)
    }

    /// Stops watching for its form. The pending login stays in the vault, listed as a generated password.
    private func forgetGenerated(_ pending: PendingGenerated) {
        pending.stopWatching()
        generated.removeAll { $0 === pending }
    }

    /// A new page finished loading in a tab: the answer to a strong password's form sent from it, if there is one.
    private func pageChanged(in owner: PageOwner, page: PageAfterLogin) {
        for pending in generated where pending.owner === owner { settleIfTaken(pending, page: page) }
    }

    /// The tab's address changed without a new page (a single-page app): how its page looks a moment later.
    private func checkGenerated(_ pending: PendingGenerated, after delay: TimeInterval) {
        let work = DispatchWorkItem { [weak self, weak pending] in
            MainActor.assumeIsolated {
                guard let self, let pending, self.isWatched(pending), pending.attempted != nil, let owner = pending.owner,
                      !owner.isClosed, let webView = owner.passwordPage, !webView.isLoading else { return }
                // Only whether there's a password field and whether it's filled; never what's in it.
                webView.evaluateJavaScript(Self.stateCall, in: nil, in: .defaultClient) { [weak self, weak pending, weak owner] result in
                    guard let self, let pending, let owner, case .success(let value) = result, let state = value as? [String: Any] else { return }
                    self.settleIfTaken(pending, page: PageAfterLogin(host: owner.passwordPageURL?.host(), hasPasswordField: state["form"] as? Bool ?? false,
                                                                     passwordFilled: state["filled"] as? Bool ?? false))
                }
            }
        }
        pending.checks.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func settleIfTaken(_ pending: PendingGenerated, page: PageAfterLogin) {
        guard isWatched(pending), let owner = pending.owner, let attempted = pending.attempted,
              Self.settlesGenerated(attempted: attempted, now: Date(), loginHost: pending.origin.host, page: page) else { return }
        forgetGenerated(pending)
        let login = HeldLogin(origin: pending.origin, username: pending.username, password: pending.password, isChange: false, owner: owner,
                              framedOn: nil, sent: attempted)
        ask(about: login, in: owner) {
            let outcome = await Self.settleGenerated(origin: login.origin, username: login.username, password: login.password, in: self.store)
            return if case .ask(let account) = outcome { .update(account) } else { nil }
        }
    }

    /// The watcher's own look at the page, from Zigzag's script world.
    private static let stateCall = "window.__zigzagPasswordState ? window.__zigzagPasswordState() : null"

    /// How settling a strong password went.
    enum Settlement {
        /// Not a pending generated password: handle as typed.
        case notGenerated
        /// Done: the account has it, it's a new account's login, or it stays pending to be named.
        case settled
        /// The account has a different saved password, which only you replace: ask as for a typed one. The pending one
        /// keeps the new password meanwhile.
        case ask(Credential)

        var wasGenerated: Bool { if case .notGenerated = self { false } else { true } }
    }

    /// Generated passwords are saved as separate pending logins when filled (`filledGenerated`), never over the
    /// account's, so a rejected change or a reload loses nothing; they settle once the site accepts the form. An
    /// account saved with another password (`username`'s, or the form's at fill time) is replaced only with your OK,
    /// since acceptance is a guess; a new account gets the pending one as its login. Without a username it stays
    /// pending unless it's the site's only login.
    static func settleGenerated(origin: Origin, username: String, password: SecretString, in store: PasswordStore) async -> Settlement {
        let saved = (try? await store.credentials(for: origin)) ?? []
        guard let generated = await pendingGenerated(matching: password, among: saved, in: store) else { return .notGenerated }
        let name = username.isEmpty ? generated.generatedFor : username
        let accounts = saved.filter { $0.id != generated.id && !$0.isPendingGenerated }
        // Email addresses are the same login whatever their capitals ("Sam@x.com" is "sam@x.com").
        if !name.isEmpty, let account = accounts.first(where: { $0.username.caseInsensitiveCompare(name) == .orderedSame }) {
            guard let current = try? await store.password(for: account.id), current.matches(password) else {
                try? await store.markUsed(generated.id)
                return .ask(account)
            }
            // The account already has it.
            try? await store.markUsed(account.id)
            try? await store.delete(generated.id)
            await dropEarlierStandIns(origin: origin, account: account.username, settled: generated, in: store)
        } else if !name.isEmpty || accounts.isEmpty {
            var named = generated
            named.username = name
            named.isPendingGenerated = false
            named.generatedFor = ""
            named.modified = Date()
            named.lastUsed = Date()
            // It stays saved as a generated password either way; only its name for the account is missing.
            do { try await store.update(named) } catch {
                Diagnostics.note("Couldn't name a generated password", site: origin.host, Diagnostics.describe(error as NSError))
            }
            await dropEarlierStandIns(origin: origin, account: name, settled: generated, in: store)
        } else {
            // Which of the site's accounts it's for is yours to say; it stays, listed as a generated password.
            try? await store.markUsed(generated.id)
        }
        return .settled
    }

    /// The pending strong password on a site holding `password`, if there is one.
    private static func pendingGenerated(matching password: SecretString, among saved: [Credential], in store: PasswordStore) async -> Credential? {
        for candidate in saved where candidate.isPendingGenerated {
            if let stored = try? await store.password(for: candidate.id), stored.matches(password) { return candidate }
        }
        return nil
    }

    /// A pending password assigned by hand (the update prompt): drop it and earlier ones for that account.
    static func dropGenerated(origin: Origin, password: SecretString, account: String, in store: PasswordStore) async {
        let saved = (try? await store.credentials(for: origin)) ?? []
        guard let generated = await pendingGenerated(matching: password, among: saved, in: store) else { return }
        try? await store.delete(generated.id)
        await dropEarlierStandIns(origin: origin, account: account, settled: generated, in: store)
    }

    /// Saves nothing by itself: decides whether to ask, and what. A strong password Zigzag filled is settled even
    /// when Zigzag doesn't `offer` to save, or never saves on the site: you chose to keep it. An account saved or changed
    /// after `unlessChangedSince` isn't asked about: what it has is newer.
    private func question(about login: HeldLogin, offers: Bool, unlessChangedSince: Date? = nil) async -> SavePasswordPrompt.Kind? {
        let origin = login.origin, username = login.username, password = login.password, isChange = login.isChange
        func update(_ account: Credential) -> SavePasswordPrompt.Kind? {
            if let unlessChangedSince, account.modified > unlessChangedSince { return nil }
            return .update(account)
        }
        let settlement = await Self.settleGenerated(origin: origin, username: username, password: password, in: store)
        // Ask regardless of Offer to save: you chose this password.
        if case .ask(let account) = settlement { return update(account) }
        if settlement.wasGenerated {
            guard offers, await !store.neverSaves(on: origin) else { return nil }
            // A change form with no username, on a site with one account saved: that one is offered the new
            // password, for you to say so, as a typed one would be. The pending one keeps it meanwhile.
            let named = ((try? await store.credentials(for: origin)) ?? []).filter { !$0.username.isEmpty && !$0.isPendingGenerated }
            if isChange, username.isEmpty, named.count == 1, let account = named.first {
                if let current = try? await store.password(for: account.id), current.matches(password) { return nil }
                return update(account)
            }
            return nil
        }
        guard offers, await !store.neverSaves(on: origin) else { return nil }
        let saved = ((try? await store.credentials(for: origin)) ?? []).filter { !$0.isPendingGenerated }
        // A change form often has no username; if there's one login for the site, it's that one.
        // Email addresses are the same login whatever their capitals ("Sam@x.com" is "sam@x.com").
        let target = saved.first { $0.username.caseInsensitiveCompare(username) == .orderedSame }
            ?? (isChange && username.isEmpty && saved.count == 1 ? saved.first : nil)
        if let target {
            if let current = try? await store.password(for: target.id), current.matches(password) {
                try? await store.markUsed(target.id)
                return nil
            }
            return update(target)
        }
        // A page that only confirms your password names no account: one saved with this password is the one meant.
        if username.isEmpty {
            for login in saved {
                guard let current = try? await store.password(for: login.id), current.matches(password) else { continue }
                try? await store.markUsed(login.id)
                return nil
            }
        }
        return .save(username: username)
    }

    /// Watches password fields and reports a login when it's submitted, or when the page goes away with a
    /// typed password (sites that sign in without a form). Hidden fields are ignored. The top page also says, once
    /// it has loaded, whether it shows a password field and whether it's filled: how a sent login turned out.
    private static let watcher = """
    (() => {
      if (window.__zigzagPasswordWatcher) return;
      window.__zigzagPasswordWatcher = true;
      const post = (message) => { try { window.webkit.messageHandlers.zigzagPassword.postMessage(message); } catch (e) {} };
      // Only fields a person can see: a real size, on the page, not transparent or hidden by an ancestor.
      const visible = (el) => {
        if (!el || el.type === 'hidden' || el.disabled) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 8 || r.height < 8 || r.right < 0 || r.bottom < 0 || r.left > innerWidth + 1000) return false;
        if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
        const s = getComputedStyle(el);
        return s.visibility === 'visible' && parseFloat(s.opacity) >= 0.1;
      };
      const fields = (scope) => [...(scope || document).querySelectorAll('input')].filter(visible);
      // Still in the document, even scrolled away, disabled or grayed while the site responds. Pushed past the top or
      // left edge counts as gone.
      const present = (el) => {
        if (!el || el.type === 'hidden') return false;
        const r = el.getBoundingClientRect();
        if (r.width < 8 || r.height < 8 || r.right + scrollX < 0 || r.bottom + scrollY < 0) return false;
        if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
        const s = getComputedStyle(el);
        return s.visibility === 'visible' && parseFloat(s.opacity) >= 0.1;
      };
      const isUserField = (el) => /username|email/.test(el.autocomplete || '') || el.type === 'email'
        || ((el.type === 'text' || el.type === 'tel' || el.type === '') && /user|login|email|account|id/i.test((el.name || '') + (el.id || '') + (el.placeholder || '')));
      const usernameBefore = (password, scope) => {
        const all = fields(scope);
        const marked = all.find((el) => /username/.test(el.autocomplete || '') && el.value);
        if (marked) return marked.value;
        const before = all.slice(0, all.indexOf(password)).filter((el) => el.type !== 'password' && el.value && (isUserField(el) || el.type === 'text'));
        return before.length ? before[before.length - 1].value : '';
      };
      // `canceled`: your last press was on a Cancel or a link elsewhere, so what's typed isn't sent, even if the page
      // goes away.
      let typed = new WeakSet(), last = '', lastUser = '', pressed = -Infinity, canceled = false;
      // A password typed again (after a failed try, often the same length) is a new login to report. Only typing a
      // person did counts: a page can fill in a password of its own, but mustn't get it offered for saving.
      document.addEventListener('input', (e) => { if (e.isTrusted && e.target && e.target.type === 'password') { typed.add(e.target); last = ''; } }, true);
      // Typed here, or filled from Zigzag's own menu (which marks the fields it fills).
      const yours = (el) => typed.has(el) || !!(window.__zigzagFilled && window.__zigzagFilled.has(el));
      // A form sent just after a click or key press of yours, not one the page sends by itself.
      for (const kind of ['mousedown', 'keydown']) document.addEventListener(kind, (e) => { if (e.isTrusted) { pressed = performance.now(); canceled = false; } }, true);
      const capture = (scope, leaving = false) => {
        const passwords = fields(scope).filter((el) => el.type === 'password' && el.value);
        if (!passwords.length) {
          // The first page of a two-step login: just the username.
          const user = fields(scope).find((el) => isUserField(el) && el.value);
          if (user && !fields(scope).some((el) => el.type === 'password')) post({ kind: 'username', username: user.value });
          return;
        }
        const fresh = passwords.filter((el) => /new-password/.test(el.autocomplete || ''));
        const change = fresh.length > 0 || passwords.length >= 2;
        const chosen = change ? (fresh.length ? fresh[fresh.length - 1] : passwords[passwords.length - 1]) : passwords[0];
        if (!yours(chosen)) return;
        const signature = chosen.value.length + ':' + location.href, username = usernameBefore(passwords[0], scope);
        // The same one again, unless under another name: one mistyped, then put right.
        if (signature === last && (!username || username === lastUser)) return;
        last = signature;
        lastUser = username;
        post({ kind: change ? 'change' : 'login', username, password: chosen.value, leaving });
      };
      document.addEventListener('submit', (e) => { if (e.isTrusted && !canceled && performance.now() - pressed < 1000) capture(e.target); }, true);
      // A button that sends the form, not one that shows the password or links to "Forgot?": a submit button, or
      // one labelled like signing in.
      const label = (el) => ((el.getAttribute('aria-label') || '') + ' ' + (el.value || '') + ' ' + (el.textContent || '')).trim();
      const sends = (button) => {
        const text = label(button);
        if (/show|hide|reveal|forgot|reset|visib|显示|隐藏|忘记/i.test(text)) return false;
        if (button.matches('input[type=submit], button[type=submit]') || (button.tagName === 'BUTTON' && !button.getAttribute('type') && button.form)) return true;
        return /log ?in|sign ?in|sign ?up|log ?on|continue|next|submit|register|create|save|update|change|登录|登入|注册|继续|下一步|确定|提交/i.test(text);
      };
      // One that cancels instead, in the languages Zigzag speaks: in a form it's often a submit button too.
      const cancels = (el) => /^(cancel|annul|abbrechen|anuluj|отмен|vazgeç|[iİ]ptal|キャンセル|취소|取消|close|dismiss|关闭|關閉)/i.test(label(el));
      // One for a forgotten password, in the same languages.
      const forgets = (el) => /forgot|vergessen|olvid|oubli|dimentic|忘|잊|vergeten|zapomnia|esquec|забыл|unuttu/i.test(label(el));
      // A link in this tab to somewhere else, not one drawn as the button that signs in.
      const goesElsewhere = (el, e) => {
        const href = el.tagName === 'A' ? (el.getAttribute('href') || '') : '';
        return !!href && !href.startsWith('#') && !/^javascript:/i.test(href) && el.target !== '_blank' && !e.metaKey && !e.shiftKey && !sends(el);
      };
      document.addEventListener('click', (e) => {
        if (!e.isTrusted || !e.target || !e.target.closest) return;
        const el = e.target.closest('button, input[type=submit], input[type=button], [role=button], a');
        canceled = !!el && cancels(el);
        if (canceled) post({ kind: 'cancel' });
        else if (el && (forgets(el) || goesElsewhere(el, e)) && fields(document).some((el) => el.type === 'password' && el.value)) {
          canceled = true;
          post({ kind: 'left' });
        }
        const button = e.target.closest('button, input[type=submit], [role=button]');
        if (button && !canceled && sends(button)) capture(button.form || button.closest('form') || document);
      }, true);
      // A press that may send the form a strong password was filled into (Zigzag marks those fields), for pages that
      // send it by script: a button, or a link that goes nowhere, in its form if it has one, but not one to cancel,
      // go back, show the password or follow a link; or Return in one of its fields.
      const generatedForm = () => {
        const marked = (window.__zigzagGenerated || []).filter((el) => el.isConnected && el.value);
        return marked.length ? { form: marked[0].form } : null;
      };
      const staysHere = /cancel|back|close|dismiss|show|hide|reveal|forgot|reset|visib|取消|返回|关闭|显示|隐藏|忘记/i;
      document.addEventListener('click', (e) => {
        if (!e.isTrusted || !e.target || !e.target.closest) return;
        const generated = generatedForm();
        if (!generated) return;
        const el = e.target.closest('button, input[type=submit], input[type=button], input[type=image], [role=button], a');
        if (!el || canceled || staysHere.test(label(el))) return;
        const href = el.tagName === 'A' ? (el.getAttribute('href') || '') : '';
        if (href && href !== '#' && !/^javascript:/i.test(href)) return;
        if (generated.form && el.form !== generated.form && !generated.form.contains(el)) return;
        post({ kind: 'attempt' });
      }, true);
      document.addEventListener('keydown', (e) => {
        if (!e.isTrusted || e.key !== 'Enter' || e.isComposing || !e.target || e.target.tagName !== 'INPUT') return;
        const generated = generatedForm();
        if (generated && (!generated.form || e.target.form === generated.form)) post({ kind: 'attempt' });
      }, true);
      // Return in the password field, or in the username on its own page of a two-step sign-in.
      document.addEventListener('keydown', (e) => {
        if (!e.isTrusted || e.key !== 'Enter' || e.isComposing || !e.target || e.target.tagName !== 'INPUT') return;
        if (e.target.type === 'password' || isUserField(e.target)) capture(e.target.form || document);
      }, true);
      window.addEventListener('pagehide', () => {
        if (!canceled && fields(document).some((el) => el.type === 'password' && el.value && typed.has(el))) capture(document, true);
      });
      // Whether the page shows a password field, and whether anything's in it. Never the password itself.
      const state = () => {
        const passwords = [...document.querySelectorAll('input[type=password]')].filter(present);
        return { form: passwords.length > 0, filled: passwords.some((el) => !!el.value) };
      };
      window.__zigzagPasswordState = state;
      if (window === top) {
        // Once the page has loaded and drawn its form (if it has one), or after a few seconds for pages that never
        // quite finish.
        let reported = false;
        const report = () => {
          if (reported) return;
          reported = true;
          setTimeout(() => post(Object.assign({ kind: 'page' }, state())), 400);
        };
        if (document.readyState === 'complete') report();
        else { addEventListener('load', report, { once: true }); setTimeout(report, 3000); }
      }
    })();
    """
}

/// Password-manager extensions. Where one is installed and on, it handles passwords and Zigzag stays out of the way:
/// in that profile, since each profile has its own extensions.
enum PasswordManagers {
    /// Each by the ID the Chrome Web Store gives it, with the name people know it by.
    static let known: [String: String] = [
        "aeblfdkhhhdcdjpifhhbdiojplfjncoa": "1Password",
        "nngceckbapebfimnlniiiahkandclblb": "Bitwarden",
        "hdokiejnpimakedhajhdlcegeplioahd": "LastPass",
        "fdjamakpfbbddfjaooikfcpapjohcfmg": "Dashlane",
        "ghmbeldphafepmbegfdlkpapadhbakde": "Proton Pass",
        "bfogiafebfohielmmehodmfbbebbbpei": "Keeper",
        "eiaeiblijfjekdanodkjadfinkhbfgcd": "NordPass",
        "pejdijmoenmkgeppbflobdenhhabjlaj": "iCloud Passwords",
        "mnilpkfepdibngheginihjpknnopchbn": "Strongbox",
    ]

    /// Safari web extensions from From Apps on This Mac, by the Mac App Store bundle ID of the app they come in (#632).
    static let safariApps: [String: String] = [
        "com.1password.safari": "1Password",
        "com.bitwarden.desktop": "Bitwarden",
        "com.dashlane.dashlanephonefinal": "Dashlane",
        "com.lastpass.lastpassforsafari": "LastPass",
        "me.proton.pass.catalyst": "Proton Pass",
        "com.keepersecurity.safari.keeperfill": "Keeper",
        "com.callpod.keepermac.lite": "Keeper",
        "com.nordpass.safari.app.password.manager": "NordPass",
        "in.sinew.Enpass-Desktop": "Enpass",
        "com.sibersystems.RoboFormMac": "RoboForm",
        "com.markmcguill.strongbox": "Strongbox",
        "com.markmcguill.strongbox.pro": "Strongbox",
        "com.markmcguill.strongbox.mac": "Strongbox",
    ]

    /// A Safari extension's name by its own bundle ID, which starts with its app's.
    static func safariName(bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        var app = bundleID
        while let dot = app.lastIndex(of: ".") {
            app = String(app[..<dot])
            if let name = safariApps[app] { return name }
        }
        return nil
    }

    /// The same for an installed .appex, from its Info.plist.
    static func safariName(appexAt url: URL) -> String? {
        guard ExtensionLoader.isAppex(url) else { return nil }
        return safariName(bundleID: Bundle(url: url)?.bundleIdentifier)
    }

    /// The known ones, with the Safari ones installed in a profile under their own IDs.
    static func known(in installs: ExtensionInstalls) -> [String: String] {
        var all = known
        for id in installs.installedIDs where all[id] == nil {
            if let path = ExtensionStore.package(id)?.unpackedPath, let name = safariName(appexAt: URL(fileURLWithPath: path)) { all[id] = name }
        }
        return all
    }

    /// The password manager installed and turned on in a profile, by name. Read from what the profile has
    /// installed, not from what's running: asking never starts a profile's extensions, and pages restored at
    /// launch, before extensions finish loading, already get it right.
    static func active(in profile: Profile) -> String? {
        guard #available(macOS 15.4, *) else { return nil }
        let installs = profile.installs
        return active(chosen: PasswordFiller.chosenManager(in: profile.id), claimed: PasswordSavingClaims.claimants(in: profile.id),
                      isOn: { installs.isEnabled($0) && installs.isInstalled($0) }, name: { name(of: $0, in: profile) }, known: known(in: installs))
    }

    /// The one chosen in Settings while it's on (#513); else, of the known ones and those that turned the browser's
    /// saving off, the first by name.
    static func active(chosen: String?, claimed: [String], isOn: (String) -> Bool, name: (String) -> String,
                       known: [String: String] = known) -> String? {
        if let chosen, isOn(chosen) { return known[chosen] ?? name(chosen) }
        return Set(known.keys).union(claimed).filter(isOn).map { known[$0] ?? name($0) }.sorted().first
    }

    /// With several on, the first by name, so the answer doesn't change from one time to the next.
    static func active(among ids: [String], known: [String: String] = known) -> String? { ids.compactMap { known[$0] }.sorted().first }

    /// The ones the Password manager choice lists by name after iCloud Passwords: known, other than iCloud, sorted by name.
    static func listed(among ids: [String], known: [String: String] = known) -> [String] {
        ids.filter { known[$0] != nil && $0 != PasswordFiller.iCloudExtensionID }.sorted { known[$0]! < known[$1]! }
    }

    /// The same, with those that turned the browser's saving off and the one chosen listed too, by their own names.
    static func listed(among ids: [String], claimed: [String], chosen: String?, name: (String) -> String,
                       known: [String: String] = known) -> [String] {
        let named = ids.filter { (known[$0] != nil || claimed.contains($0) || $0 == chosen) && $0 != PasswordFiller.iCloudExtensionID }
            .map { (id: $0, name: known[$0] ?? name($0)) }
        return named.sorted { ($0.name, $0.id) < ($1.name, $1.id) }.map(\.id)
    }

    /// Installed and turned on in a profile, as listed.
    static func listed(in profile: Profile) -> [String] {
        guard #available(macOS 15.4, *) else { return [] }
        let installs = profile.installs, claimed = PasswordSavingClaims.claimants(in: profile.id), chosen = PasswordFiller.chosenManager(in: profile.id)
        let known = known(in: installs)
        let ids = Set(known.keys).union(claimed).union([chosen].compactMap { $0 }).filter { installs.isEnabled($0) && installs.isInstalled($0) }
        return listed(among: Array(ids), claimed: claimed, chosen: chosen, name: { name(of: $0, in: profile) }, known: known)
    }

    /// The name people know it by: the known one, else what its manifest says.
    static func name(of id: String, in profile: Profile) -> String {
        if let name = known[id] { return name }
        if let path = ExtensionStore.package(id)?.unpackedPath, let name = safariName(appexAt: URL(fileURLWithPath: path)) { return name }
        if #available(macOS 15.4, *), let name = profile.startedExtensions?.installed[id]?.displayName ?? profile.startedExtensions?.context(for: id)?.webExtension.displayName {
            return name
        }
        if #available(macOS 15.4, *), let manifest = ExtensionStore.manifest(for: id),
           let folder = ExtensionStore.packageDirectory(for: id).map(ExtensionLoader.manifestFolder(for:)),
           let name = ChromiumExtensions.name(manifest, in: folder) {
            return name
        }
        return id
    }

    /// Whether Zigzag itself saves or fills in a profile: what you chose there; until you choose, yes, unless a
    /// password manager is on there. `imported`: passwords were brought over from another browser, which are
    /// there to be filled even so.
    static func zigzagHandles(chosen: Bool?, managerOn: Bool, imported: Bool = false) -> Bool {
        chosen ?? (!managerOn || imported)
    }
}

/// Extensions that set the browser's own password saving through chrome.privacy.services.passwordSavingEnabled, by
/// profile: Chrome's way for a password manager (Bitwarden, 1Password) to turn it off. One that turned it off counts as
/// a password manager (#513).
nonisolated enum PasswordSavingClaims {
    /// What `get` answers, as Chrome does.
    struct Answer: Equatable {
        var value: Bool
        var levelOfControl: String
        var dictionary: [String: Any] { ["value": value, "levelOfControl": levelOfControl] }
    }

    /// What each extension set, by ID.
    static func all(in profile: UUID, defaults: UserDefaults = .standard) -> [String: Bool] {
        defaults.dictionary(forKey: ProfileKey.passwordSavingClaims.name(in: profile)) as? [String: Bool] ?? [:]
    }

    static func set(_ value: Bool, by id: String, in profile: UUID, defaults: UserDefaults = .standard) {
        var claims = all(in: profile, defaults: defaults)
        claims[id] = value
        defaults.set(claims, forKey: ProfileKey.passwordSavingClaims.name(in: profile))
    }

    /// `clear`, or the extension turned off or removed. Whether it had set anything.
    @discardableResult
    static func clear(by id: String, in profile: UUID, defaults: UserDefaults = .standard) -> Bool {
        var claims = all(in: profile, defaults: defaults)
        guard claims.removeValue(forKey: id) != nil else { return false }
        if claims.isEmpty { defaults.removeObject(forKey: ProfileKey.passwordSavingClaims.name(in: profile)) }
        else { defaults.set(claims, forKey: ProfileKey.passwordSavingClaims.name(in: profile)) }
        return true
    }

    /// Those that turned saving off.
    static func claimants(in profile: UUID, defaults: UserDefaults = .standard) -> [String] {
        all(in: profile, defaults: defaults).filter { !$0.value }.keys.sorted()
    }

    /// The setter's own value controlled by it; another's, controlled by others; else on and free to change.
    static func answer(for id: String, in profile: UUID, defaults: UserDefaults = .standard) -> Answer {
        let claims = all(in: profile, defaults: defaults)
        if let mine = claims[id] { return Answer(value: mine, levelOfControl: "controlled_by_this_extension") }
        if let other = claims.sorted(by: { $0.key < $1.key }).first { return Answer(value: other.value, levelOfControl: "controlled_by_other_extensions") }
        return Answer(value: true, levelOfControl: "controllable_by_this_extension")
    }
}

/// Who saves and fills passwords in a profile (#248): Zigzag, or Apple's iCloud Passwords extension (via the Passwords
/// app). Choosing iCloud turns Zigzag's saving and filling off and remembers them; choosing Zigzag restores them. The
/// Passwords window works either way.
nonisolated enum PasswordFiller: String {
    case zigzag
    case iCloud

    /// iCloud Passwords' Chrome Web Store ID.
    static let iCloudExtensionID = "pejdijmoenmkgeppbflobdenhhabjlaj"

    /// Nil until chosen.
    static func chosen(in profile: UUID, defaults: UserDefaults = .standard) -> PasswordFiller? {
        defaults.string(forKey: ProfileKey.passwordFiller.name(in: profile)).flatMap(PasswordFiller.init)
    }

    /// Until chosen: iCloud if its extension is on and Zigzag already stepped aside (PasswordManagers).
    static func current(chosen: PasswordFiller?, iCloudOn: Bool, zigzagSaves: Bool, zigzagFills: Bool) -> PasswordFiller {
        chosen ?? (iCloudOn && !zigzagSaves && !zigzagFills ? .iCloud : .zigzag)
    }

    /// Turns Zigzag's saving and filling off, remembering them.
    static func useICloud(in profile: UUID, saves: Bool, fills: Bool, defaults: UserDefaults = .standard) {
        if chosen(in: profile, defaults: defaults) != .iCloud && chosenManager(in: profile, defaults: defaults) == nil {
            defaults.set([saves, fills], forKey: ProfileKey.passwordsBeforeICloud.name(in: profile))
        }
        defaults.set(false, forKey: ProfileKey.offersToSavePasswords.name(in: profile))
        defaults.set(false, forKey: ProfileKey.fillsPasswords.name(in: profile))
        defaults.removeObject(forKey: ProfileKey.passwordManager.name(in: profile))
        defaults.set(PasswordFiller.iCloud.rawValue, forKey: ProfileKey.passwordFiller.name(in: profile))
    }

    /// The password manager extension chosen in Settings, by ID; nil until one is.
    static func chosenManager(in profile: UUID, defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: ProfileKey.passwordManager.name(in: profile))
    }

    /// Hands passwords to a password manager extension: Zigzag's saving and filling off, remembered as for iCloud.
    static func useManager(_ id: String, in profile: UUID, saves: Bool, fills: Bool, defaults: UserDefaults = .standard) {
        if chosen(in: profile, defaults: defaults) != .iCloud && chosenManager(in: profile, defaults: defaults) == nil {
            defaults.set([saves, fills], forKey: ProfileKey.passwordsBeforeICloud.name(in: profile))
        }
        defaults.set(false, forKey: ProfileKey.offersToSavePasswords.name(in: profile))
        defaults.set(false, forKey: ProfileKey.fillsPasswords.name(in: profile))
        defaults.set(id, forKey: ProfileKey.passwordManager.name(in: profile))
        defaults.set(PasswordFiller.zigzag.rawValue, forKey: ProfileKey.passwordFiller.name(in: profile))
    }

    /// Restores saving and filling as they were before iCloud, set explicitly so the still-installed extension doesn't
    /// turn them off. Both on if both were off.
    static func useZigzag(in profile: UUID, defaults: UserDefaults = .standard) {
        let before = defaults.array(forKey: ProfileKey.passwordsBeforeICloud.name(in: profile)) as? [Bool] ?? []
        var saves = before.first ?? true, fills = before.dropFirst().first ?? true
        if !saves && !fills { (saves, fills) = (true, true) }
        defaults.set(saves, forKey: ProfileKey.offersToSavePasswords.name(in: profile))
        defaults.set(fills, forKey: ProfileKey.fillsPasswords.name(in: profile))
        defaults.removeObject(forKey: ProfileKey.passwordsBeforeICloud.name(in: profile))
        defaults.removeObject(forKey: ProfileKey.passwordManager.name(in: profile))
        defaults.set(PasswordFiller.zigzag.rawValue, forKey: ProfileKey.passwordFiller.name(in: profile))
    }

    /// What choosing iCloud needs first: install or re-enable the extension.
    enum Need: Equatable { case nothing, turnOn, install }

    static func need(installed: Bool, enabled: Bool) -> Need { !installed ? .install : enabled ? .nothing : .turnOn }

    /// Offer iCloud once when its extension was installed by hand, while Zigzag still saves or fills and nothing's
    /// chosen.
    static func offersSwitch(chosen: PasswordFiller?, zigzagHandles: Bool, offered: Bool) -> Bool {
        chosen == nil && zigzagHandles && !offered
    }
}

/// What the Password manager choice in Settings shows checked: Zigzag, iCloud Passwords, or a password manager
/// extension by ID.
nonisolated enum PasswordManagerChoice: Equatable {
    case zigzag
    case iCloud
    case manager(String)

    /// A listed extension once Zigzag neither saves nor fills: the one chosen, else the first listed.
    static func current(filler: PasswordFiller, chosenManager: String?, listed: [String], zigzagSaves: Bool, zigzagFills: Bool) -> PasswordManagerChoice {
        if filler == .iCloud { return .iCloud }
        guard !zigzagSaves && !zigzagFills, let first = listed.first else { return .zigzag }
        return .manager(chosenManager.flatMap { listed.contains($0) ? $0 : nil } ?? first)
    }

    /// The choices in order: Zigzag, iCloud Passwords, then each listed extension.
    static func all(listed: [String]) -> [PasswordManagerChoice] { [.zigzag, .iCloud] + listed.map { .manager($0) } }
}

/// Switches a profile's passwords to iCloud Passwords and back.
@MainActor
enum ICloudPasswords {
    static var id: String { PasswordFiller.iCloudExtensionID }

    static func filler(in profile: Profile) -> PasswordFiller {
        PasswordFiller.current(chosen: PasswordFiller.chosen(in: profile.id), iCloudOn: isOn(in: profile),
                               zigzagSaves: PasswordCapture.offersToSave(in: profile), zigzagFills: Autofill.isOn(in: profile))
    }

    /// Installed and enabled in the profile.
    static func isOn(in profile: Profile) -> Bool {
        guard #available(macOS 15.4, *) else { return false }
        return profile.installs.isInstalled(id) && profile.installs.isEnabled(id)
    }

    /// Uses iCloud in the profile (extension already present); pins its button by the address when there's room, so
    /// it's easy to connect.
    static func use(in profile: Profile) {
        PasswordFiller.useICloud(in: profile.id, saves: PasswordCapture.offersToSave(in: profile), fills: Autofill.isOn(in: profile))
        Autofill.shared.hide()
        let installs = profile.installs
        if installs.isEnabled(id) && !installs.pins.contains(id) { installs.togglePin(id) }
    }

    static func useZigzag(in profile: Profile) {
        PasswordFiller.useZigzag(in: profile.id)
        Passkeys.refresh()
    }

    /// What the Password manager choice shows checked in the profile.
    static func choice(in profile: Profile) -> PasswordManagerChoice {
        PasswordManagerChoice.current(filler: filler(in: profile), chosenManager: PasswordFiller.chosenManager(in: profile.id),
                                      listed: PasswordManagers.listed(in: profile),
                                      zigzagSaves: PasswordCapture.offersToSave(in: profile), zigzagFills: Autofill.isOn(in: profile))
    }

    static func useManager(_ id: String, in profile: Profile) {
        PasswordFiller.useManager(id, in: profile.id, saves: PasswordCapture.offersToSave(in: profile), fills: Autofill.isOn(in: profile))
        Autofill.shared.hide()
        // A chosen extension Zigzag doesn't know steps in for passkeys too.
        Passkeys.refresh()
    }
}
