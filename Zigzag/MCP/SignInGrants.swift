import AppKit
import WebKit

/// request_sign_in (#607): which site an app asks for, and the rules on asking. Plain data, tested on its own.
nonisolated enum SignInRequest {
    static let nameMax = 40
    static var reasonMax: Int { MCPTools.reasonMax }
    /// How long an app waits before asking again for a site you didn't allow.
    static let cooldown: TimeInterval = 10 * 60
    static let asksPerMinute = 3
    /// How long the tool waits for your answer, under the 60 seconds any tool may take.
    static let wait: TimeInterval = 50

    enum Refusal: Error, Equatable { case notASite, publicSuffix, ownPage }

    /// The site asked for, as its registrable domain (github.com for gist.github.com or https://github.com/settings),
    /// or why it can't be asked for: never a public suffix (com, co.uk, github.io), an IP address, localhost, a
    /// non-web address or Zigzag's own pages.
    static func site(from text: String) -> Result<String, Refusal> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return .failure(.notASite) }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("zigzag:") { return .failure(.ownPage) }
        let address = lower.contains("://") ? lower : "https://" + lower
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme ?? ""), url.user == nil, url.password == nil,
              var host = url.host(percentEncoded: false), !host.isEmpty else { return .failure(.notASite) }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if host == "localhost" || host.hasSuffix(".localhost") || host.contains(":") || host.hasPrefix("[") { return .failure(.notASite) }
        if host.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789.").inverted) == nil { return .failure(.notASite) }
        guard let site = PublicSuffix.registrableDomain(host) else { return .failure(.publicSuffix) }
        return .success(site)
    }

    static func message(_ refusal: Refusal, asked: String) -> String {
        switch refusal {
        case .notASite: "\(MCPBrowser.plain(asked)) isn't a website's address. Ask for one site, like github.com."
        case .publicSuffix: "\(MCPBrowser.plain(asked)) isn't one site: it's a suffix many sites share. Ask for the one site the task needs, like github.com."
        case .ownPage: "Zigzag's own pages can't be signed in to."
        }
    }

    static func notSignedIn(_ site: String) -> String {
        "The person isn't signed in to \(site) in Zigzag. Ask them to sign in in the AI Apps window instead (they can show it with Show AI Apps Window)."
    }

    /// A cookie's domain (".github.com", "gist.github.com") is the site's, or one of its subdomains'.
    static func covers(domain: String, site: String) -> Bool {
        let host = domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !host.isEmpty else { return false }
        return host == site || host.hasSuffix("." + site)
    }

    /// The app's own words, on one line, cut short: they can't pass for Zigzag's.
    static func line(_ text: String?, max: Int) -> String? {
        guard let text else { return nil }
        let plain = MCPBrowser.plain(text).replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
        guard !plain.isEmpty else { return nil }
        return plain.count > max ? String(plain.prefix(max)) + "…" : plain
    }

    /// Sites whose sign-in opens much more than the site: one more line on the card. A short fixed list.
    enum Account: Equatable { case google, apple, microsoft, facebook }

    static func account(for site: String) -> Account? {
        if isGoogleCountrySite(site) { return .google }
        return switch site {
        case "google.com", "youtube.com", "gmail.com": .google
        case "apple.com", "icloud.com": .apple
        case "microsoft.com", "live.com", "outlook.com", "office.com", "microsoftonline.com": .microsoft
        case "facebook.com", "instagram.com": .facebook
        default: nil
        }
    }

    /// google.de, google.co.uk, google.com.au: one of Google's country sites, which share its account sign-in.
    private static func isGoogleCountrySite(_ site: String) -> Bool {
        guard site.hasPrefix("google.") else { return false }
        let labels = site.dropFirst("google.".count).split(separator: ".", omittingEmptySubsequences: false)
        let country = labels.last.map { $0.count == 2 && $0.allSatisfy(\.isLetter) } ?? false
        switch labels.count {
        case 1: return country
        case 2: return country && ["co", "com"].contains(labels[0])
        default: return false
        }
    }

    /// What the tool answers. Never a cookie's name or value: how many there were is all it says.
    static func answer(site: String, given: Bool, cookies: Int? = nil, state: String? = nil) -> MCPToolResult {
        var object: [String: JSON] = ["site": .string(site), "given": .bool(given)]
        if let cookies { object["cookies"] = .int(cookies) }
        if let state { object["answer"] = .string(state) }
        let text: String = given ? "The person let you use their sign-in to \(site). Use the tabs in your window there."
            : state == "pending" ? "The person hasn't answered yet. Ask again with request_sign_in to keep waiting, or go on without it."
            : "The person didn't allow it. Go on without their sign-in to \(site), and don't ask for it again now."
        return MCPToolResult(content: [["type": "text", "text": .string(text)]], structured: .object(object), fromPages: false)
    }
}

/// When an app may ask: one card at a time per app, three asks a minute, and none for ten minutes for a site you
/// didn't allow. An app's name is its own say and a new session is a new key, so the count and the cooldown are kept
/// for all apps together.
nonisolated struct SignInLimits: Equatable {
    enum Verdict: Equatable { case ask, sameCard, otherCard, coolingDown, tooMany }

    private(set) var pending: [String: String] = [:]
    private(set) var declined: [String: Date] = [:]
    private(set) var asks: [Date] = []

    mutating func check(client: String, site: String, now: Date) -> Verdict {
        if let waiting = pending[client] { return waiting == site ? .sameCard : .otherCard }
        if let when = declined[site], now.timeIntervalSince(when) < SignInRequest.cooldown { return .coolingDown }
        let recent = asks.filter { now.timeIntervalSince($0) < 60 }
        guard recent.count < SignInRequest.asksPerMinute else { asks = recent; return .tooMany }
        asks = recent + [now]
        pending[client] = site
        return .ask
    }

    mutating func answered(client: String, site: String, allowed: Bool, now: Date) {
        if pending[client] == site { pending[client] = nil }
        if !allowed { declined[site] = now }
    }
}

/// The sign-ins you gave AI apps, listed in Settings › Automation with Take Back. Only the site, where it came from,
/// the app and the day: never a cookie's name or value.
nonisolated struct SignInGrant: Codable, Equatable {
    var site: String
    var from: UUID
    var fromName: String
    var app: String?
    var date: Date
    /// The AI Apps profile it went into: once that profile is deleted, the grant is gone with it.
    var into: UUID
}

@MainActor
enum SignInGrants {
    static let key = "AIAppsSignIns"
    static let changed = Signal<Void>()

    static func all(_ defaults: UserDefaults = .standard, aiProfile: UUID? = Library.shared.directory.headless?.id) -> [SignInGrant] {
        guard let aiProfile, let data = defaults.data(forKey: key), let list = try? JSONDecoder().decode([SignInGrant].self, from: data) else { return [] }
        return list.filter { $0.into == aiProfile }
    }

    static func save(_ list: [SignInGrant], _ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(list), forKey: key)
        changed.send()
    }

    static func note(_ grant: SignInGrant, _ defaults: UserDefaults = .standard) {
        save(all(defaults, aiProfile: grant.into).filter { $0.site != grant.site } + [grant], defaults)
    }

    /// Your profiles that have cookies for the site, each with how many: where a sign-in can come from. Never the AI
    /// Apps profile, and never a private window, which isn't a profile.
    static func sources(for site: String) async -> [(profile: Profile, cookies: Int)] {
        var found: [(Profile, Int)] = []
        for profile in Profiles.shared.all where profile.getsYourData {
            let count = await profile.store.httpCookieStore.allCookies().filter { SignInRequest.covers(domain: $0.domain, site: site) }.count
            if count > 0 { found.append((profile, count)) }
        }
        return found
    }

    /// Copies the site's cookies, with their subdomains', from one store into another, as they are (expiry, Secure,
    /// HttpOnly, SameSite). Nothing else moves. Returns the cookies copied.
    @discardableResult
    static func copy(site: String, from source: WKWebsiteDataStore, to destination: WKWebsiteDataStore) async -> [HTTPCookie] {
        guard source !== destination else { return [] }
        let cookies = await source.httpCookieStore.allCookies().filter { SignInRequest.covers(domain: $0.domain, site: site) }
        for cookie in cookies { await destination.httpCookieStore.setCookie(cookie) }
        return cookies
    }

    /// Take Back: the site's cookies and everything else it stored go from the AI Apps profile, and its tabs there
    /// load again, signed out: in the AI Apps window and in yours (tabs apps opened with only tabs you give them).
    static func takeBack(site: String, in store: WKWebsiteDataStore, defaults: UserDefaults = .standard, aiProfile: UUID?,
                         tabs: @autoclosure () -> [Tab] = WindowManager.shared.everyOpenTab) async {
        let cookies = await store.httpCookieStore.allCookies().filter { SignInRequest.covers(domain: $0.domain, site: site) }
        for cookie in cookies { await store.httpCookieStore.deleteCookie(cookie) }
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types).filter { SignInRequest.covers(domain: $0.displayName, site: site) }
        if !records.isEmpty { await store.removeData(ofTypes: types, for: records) }
        // What its sleeping tabs hold, and the session cookies kept for the next launch, would sign them back in.
        Tab.forgetSessions(in: store, site: site)
        SessionCookies.cleared(site: site, in: store)
        guard let aiProfile else { return }
        save(all(defaults, aiProfile: aiProfile).filter { $0.site != site }, defaults)
        // One not loaded loads signed out when it's next shown.
        for tab in signedIn(to: site, aiProfile: aiProfile, among: tabs()) where tab.webView != nil { tab.reload() }
    }

    /// The tabs on the AI Apps profile showing the site, in any window.
    static func signedIn(to site: String, aiProfile: UUID, among tabs: [Tab]) -> [Tab] {
        tabs.filter { !$0.isPrivate && $0.profile.id == aiProfile && $0.url?.host().map { SignInRequest.covers(domain: $0, site: site) } == true }
    }

    /// The AI Apps profile's store, made with the profile on first need.
    static var aiStore: (id: UUID, store: WKWebsiteDataStore) {
        let space = Library.shared.headlessSpace()
        let profile = Profiles.shared.profile(Library.shared.profileID(ofSpace: space.id))
        return (profile.id, profile.store)
    }

    static func takeBack(site: String) async {
        guard let id = Library.shared.directory.headless?.id else { return }
        await takeBack(site: site, in: Profiles.shared.profile(id).store, aiProfile: id)
    }
}

/// The asks waiting for your answer, and the card each shows.
@MainActor
final class SignInRequests {
    static let shared = SignInRequests()

    enum Answer: Equatable { case allowed(cookies: Int), declined }

    /// One ask on its card: what the card shows and who waits for it.
    final class Pending {
        let client: MCPClient
        let site: String
        let reason: String?
        let sources: [(profile: Profile, cookies: Int)]
        var waiting: [UUID: CheckedContinuation<Answer?, Never>] = [:]
        var answer: Answer?
        /// Allow is copying the cookies: a second Allow waits on it, Don't Allow still answers.
        var isCopying = false
        weak var card: SignInCard?

        init(client: MCPClient, site: String, reason: String?, sources: [(profile: Profile, cookies: Int)]) {
            self.client = client; self.site = site; self.reason = reason; self.sources = sources
        }
    }

    private(set) var limits = SignInLimits()
    private(set) var pending: [Pending] = []
    /// Asks whose card is being made (the profiles looked through), by app and site: the same ask again waits on it.
    private var making: [String: Task<Pending?, Never>] = [:]
    private var keyObserver: NSObjectProtocol?
    /// Your profiles with cookies for a site (`SignInGrants.sources`); tests put their own.
    var findSources: (String) async -> [(profile: Profile, cookies: Int)] = { await SignInGrants.sources(for: $0) }

    func ask(site asked: String, reason: String?, client: MCPClient, now: Date = Date()) async -> MCPToolResult {
        let site: String
        switch SignInRequest.site(from: asked) {
        case .failure(let refusal): return .error(SignInRequest.message(refusal, asked: asked))
        case .success(let found): site = found
        }
        let key = client.key + "|" + site
        let request: Pending
        if let existing = pending.first(where: { $0.client.key == client.key && $0.site == site }) {
            request = existing
        } else if let made = making[key] {
            guard let found = await made.value else { return .error(SignInRequest.notSignedIn(site)) }
            request = found
        } else {
            switch limits.check(client: client.key, site: site, now: now) {
            case .ask, .sameCard: break
            case .otherCard: return .error("You already asked the person for a sign-in, and they haven't answered yet. Wait for that answer before asking for another site.")
            case .coolingDown: return .error("The person didn't allow your sign-in to \(site) a short while ago. Don't ask for it again now; go on without it.")
            case .tooMany: return .error("You've asked for sign-ins too often. Wait a minute before asking again.")
            }
            let made = Task { await self.card(client: client, site: site, reason: reason, now: now) }
            making[key] = made
            let found = await made.value
            making[key] = nil
            guard let found else { return .error(SignInRequest.notSignedIn(site)) }
            request = found
        }
        let answer = await waitForAnswer(request)
        switch answer {
        case .allowed(let cookies)?: return SignInRequest.answer(site: site, given: true, cookies: cookies)
        case .declined?: return SignInRequest.answer(site: site, given: false, state: "declined")
        case nil: return SignInRequest.answer(site: site, given: false, state: "pending")
        }
    }

    /// The ask on its card, or nil when no profile of yours is signed in to the site.
    private func card(client: MCPClient, site: String, reason: String?, now: Date) async -> Pending? {
        let sources = await findSources(site)
        guard !sources.isEmpty else {
            limits.answered(client: client.key, site: site, allowed: true, now: now)
            return nil
        }
        let request = Pending(client: client, site: site, reason: SignInRequest.line(reason, max: SignInRequest.reasonMax), sources: sources)
        pending.append(request)
        present(request)
        return request
    }

    /// The answer, or nil when it hasn't come in `SignInRequest.wait`.
    private func waitForAnswer(_ request: Pending) async -> Answer? {
        if let answer = request.answer { return answer }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            request.waiting[id] = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + SignInRequest.wait) { [weak request] in
                MainActor.assumeIsolated {
                    // Still waiting: told it's pending; the card stays up for the next ask.
                    request?.waiting.removeValue(forKey: id)?.resume(returning: nil)
                }
            }
        }
    }

    /// Your answer on the card. Allow copies from `profile` into the AI Apps profile, nothing else.
    func answer(_ request: Pending, allow: Bool, from profile: Profile?) async {
        guard request.answer == nil, !(allow && request.isCopying) else { return }
        guard allow, let profile, request.sources.contains(where: { $0.profile === profile }), Headless.isActive else {
            return finish(request, .declined)
        }
        let ai = SignInGrants.aiStore
        let given = await copyAllowed(request, from: profile.store, into: ai.store) { Headless.isActive }
        guard let given else { return }
        SignInGrants.note(SignInGrant(site: request.site, from: profile.id, fromName: Library.shared.directory.profile(profile.id)?.displayName ?? "",
                                      app: request.client.name, date: Date(), into: ai.id))
        finish(request, .allowed(cookies: given))
        Self.allowedToast(app: request.client.name, site: request.site)
    }

    /// Copies the site's cookies, and how many, unless the ask was answered (Don't Allow, the app gone, Reset Key) or
    /// AI apps went off in the background while they copied: then what was copied is removed again and it's nil.
    func copyAllowed(_ request: Pending, from source: WKWebsiteDataStore, into destination: WKWebsiteDataStore,
               stillOn: () -> Bool) async -> Int? {
        request.isCopying = true
        let alreadyThere = await destination.httpCookieStore.allCookies().filter { SignInRequest.covers(domain: $0.domain, site: request.site) }
        let cookies = await SignInGrants.copy(site: request.site, from: source, to: destination)
        request.isCopying = false
        if request.answer == nil, stillOn() { return cookies.count }
        if request.answer == nil { finish(request, .declined) }
        // Only cookies that weren't there before: a sign-in given earlier stays as it was.
        let before = Set(alreadyThere.map { [$0.name, $0.domain, $0.path] })
        for cookie in cookies where !before.contains([cookie.name, cookie.domain, cookie.path]) {
            await destination.httpCookieStore.deleteCookie(cookie)
        }
        return nil
    }

    /// Closing the card, Stop, the app gone, AI apps turned off: as Don't Allow.
    func declineAll() {
        for request in pending { finish(request, .declined) }
    }

    /// The app's connection ended.
    func decline(for client: MCPClient) {
        for request in pending where request.client.key == client.key { finish(request, .declined) }
    }

    private func finish(_ request: Pending, _ answer: Answer) {
        request.answer = answer
        limits.answered(client: request.client.key, site: request.site, allowed: answer != .declined, now: Date())
        pending.removeAll { $0 === request }
        let left = request.waiting.values
        request.waiting = [:]
        left.forEach { $0.resume(returning: answer) }
        request.card?.close()
        WebNotifications.shared.clearForExtension(keys: [Self.notificationKey(request)])
    }

    // MARK: Where the card shows

    /// In your front window; with none, a notification, and the card once a window of yours comes up.
    private func present(_ request: Pending) {
        watchForWindows()
        if let controller = Self.host() { SignInCard.show(request, in: controller) }
        if !NSApp.isActive || Self.host() == nil { notify(request) }
    }

    private static func host() -> BrowserWindowController? {
        let yours = WindowManager.shared.controllers.filter { $0 !== Headless.window && $0.window?.isVisible == true }
        return yours.first { $0 === WindowManager.shared.keyController } ?? yours.first
    }

    /// A window of yours comes forward (opened, or from the notification): asks without a card get one there.
    private func watchForWindows() {
        guard keyObserver == nil else { return }
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SignInRequests.shared.showWaiting() }
        }
    }

    func showWaiting() {
        guard let controller = Self.host() else { return }
        for request in pending where request.card == nil || request.card?.window == nil { SignInCard.show(request, in: controller) }
    }

    static let notificationPrefix = "zigzag.ai-sign-in:"
    private static func notificationKey(_ request: Pending) -> String { notificationPrefix + request.client.key + "|" + request.site }

    /// Only opens the card: it has no Allow of its own, so a stray click can't give anything.
    private func notify(_ request: Pending) {
        let title = SignInCard.question(app: request.client.name, site: request.site)
        let key = Self.notificationKey(request)
        Task { [weak request] in
            await WebNotifications.shared.showForAIApps(key: key, title: title) { request?.answer == nil }
        }
    }

    /// The notification was clicked: Zigzag comes forward with a window of yours, where the card is.
    func openedFromNotification() {
        if Headless.isBackgroundOnly { _ = Headless.openedByYou() }
        NSApp.activate()
        if Self.host() == nil { WindowManager.shared.reopen() }
        showWaiting()
    }

    private static func allowedToast(app: String?, site: String) {
        guard let controller = host() else { return }
        let name = SignInRequest.line(app, max: SignInRequest.nameMax)
        let text = name.map { String(localized: "\($0) is signed in to \(site). Take it back in Settings › Automation.", comment: "Toast after you let an AI app use your sign-in to a site. The first placeholder is the app's name as it gives it, the second the site, like github.com.") }
            ?? String(localized: "AI apps are signed in to \(site). Take it back in Settings › Automation.", comment: "Toast after you let an AI app that gave no name use your sign-in to a site. The placeholder is the site, like github.com.")
        Toast.show(text, symbol: "person.badge.key", action: (String(localized: "Settings", comment: "Button on the toast after you let an AI app use your sign-in: opens Settings › Automation."), {
            SettingsPage.open(.automation, in: controller)
        }), duration: 6, in: controller)
    }

    #if DEBUG
    /// Tests: an ask waiting, with no card.
    func debugAdd(_ request: Pending) { pending.append(request) }

    /// Tests: starts over.
    func debugReset() {
        declineAll()
        limits = SignInLimits()
        findSources = { await SignInGrants.sources(for: $0) }
    }
    #endif
}
