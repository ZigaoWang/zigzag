import Foundation
import Security
import WebKit

/// Client certificates (#297): a site that asks (mutual TLS, e.g. some Microsoft sign-ins and intranets) is offered
/// matching Keychain identities, as in Safari. Importing is Keychain Access's job; Zigzag only reads. The choice
/// holds for the host for the session; "Always use" keeps it until it leaves the Keychain or expires. Private windows
/// ignore kept choices and keep nothing past their session.
enum ClientCertificates {
    nonisolated struct Info: Equatable, Sendable {
        var name: String
        var issuer: String?
        var validFrom: Date?
        var validUntil: Date?
        /// Kept choices are matched by this.
        var sha256: String
    }

    nonisolated struct Found: @unchecked Sendable {
        let identity: SecIdentity
        let certificate: SecCertificate
        let info: Info
    }

    /// What this session already answered for a host.
    nonisolated enum SessionAnswer: Equatable, Sendable {
        case identity(sha256: String)
        /// Cancel holds briefly so the page's other connections don't ask again at once.
        case declined(until: Date)
    }

    nonisolated enum Decision: Equatable, Sendable {
        /// Nothing fits: default WebKit handling.
        case noMatch
        case use(Int)
        case declined
        case ask
    }

    nonisolated static let declineHolds: TimeInterval = 60

    /// Session choice first, then the kept one; a choice whose identity is gone or expired, or that the site refused,
    /// asks again.
    nonisolated static func decide(candidates: [Info], session: SessionAnswer?, kept: String?, refused: Set<String> = [], now: Date) -> Decision {
        guard !candidates.isEmpty else { return .noMatch }
        func place(of sha256: String) -> Int? { refused.contains(sha256) ? nil : candidates.firstIndex { $0.sha256 == sha256 } }
        switch session {
        case .identity(let sha256):
            if let index = place(of: sha256) { return .use(index) }
        case .declined(let until):
            if until > now { return .declined }
        case nil: break
        }
        if let kept, let index = place(of: kept) { return .use(index) }
        return .ask
    }

    nonisolated static func isValid(_ info: Info, at now: Date) -> Bool {
        if let from = info.validFrom, from > now { return false }
        if let until = info.validUntil, until < now { return false }
        return true
    }

    /// Limited to chains containing one of the site's issuers (DER distinguished names), if it named any.
    nonisolated static func query(issuers: [Data]?, searchList: [SecKeychain]? = nil) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassIdentity, kSecMatchLimit: kSecMatchLimitAll, kSecReturnRef: true]
        if let issuers, !issuers.isEmpty { query[kSecMatchIssuers] = issuers }
        if let searchList { query[kSecMatchSearchList] = searchList }
        return query
    }

    /// Matching Keychain and smart card identities valid at `now`, by name. Listing doesn't prompt; using a key later
    /// may bring up macOS's key access prompt. Call off the main thread. `searchList` is for tests: only those
    /// keychains, no smart cards.
    nonisolated static func find(issuers: [Data]?, searchList: [SecKeychain]? = nil, now: Date = Date()) -> [Found] {
        var queries = [query(issuers: issuers, searchList: searchList)]
        if searchList == nil {
            var tokens = query(issuers: issuers)
            tokens[kSecUseDataProtectionKeychain] = true
            tokens[kSecAttrAccessGroup] = kSecAttrAccessGroupToken
            queries.append(tokens)
        }
        var found: [Found] = []
        for query in queries {
            var result: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let items = result as? [Any] else { continue }
            for item in items {
                guard CFGetTypeID(item as CFTypeRef) == SecIdentityGetTypeID() else { continue }
                let identity = item as! SecIdentity
                var certificate: SecCertificate?
                guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate else { continue }
                let summary = CertificateDetails.summary(certificate)
                let info = Info(name: summary.name, issuer: summary.issuer, validFrom: summary.validFrom, validUntil: summary.validUntil,
                                sha256: summary.sha256)
                guard isValid(info, at: now), !found.contains(where: { $0.info.sha256 == info.sha256 }) else { continue }
                found.append(Found(identity: identity, certificate: certificate, info: info))
            }
        }
        return found.sorted { $0.info.name.localizedStandardCompare($1.info.name) == .orderedAscending }
    }

    /// Includes the intermediates up to the root so the server can follow the chain. No network. Call off the main
    /// thread.
    nonisolated static func credential(for found: Found) -> URLCredential {
        var trust: SecTrust?
        var intermediates: [SecCertificate] = []
        if SecTrustCreateWithCertificates(found.certificate, SecPolicyCreateBasicX509(), &trust) == errSecSuccess, let trust {
            SecTrustSetNetworkFetchAllowed(trust, false)
            _ = SecTrustEvaluateWithError(trust, nil)
            let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate] ?? []
            intermediates = Array(chain.dropFirst())
            if let root = intermediates.last, CertificateDetails.summary(root).isSelfSigned { intermediates.removeLast() }
        }
        return URLCredential(identity: found.identity, certificates: intermediates.isEmpty ? nil : intermediates, persistence: .forSession)
    }

    /// Where identities are looked for; tests bring their own.
    static var search: @Sendable ([Data]?) -> [Found] = { find(issuers: $0) }

    // MARK: Kept choices

    /// Tests use their own.
    static var defaults: UserDefaults = .standard
    /// Kept per profile (#802): the first profile's are under the plain name Zigzag has always used.
    private static func key(in profile: UUID) -> String { ProfileKey.clientCertificateChoices.name(in: profile) }

    struct Kept: Equatable {
        var sha256: String
        var name: String
    }

    private static func stored(in profile: UUID) -> [String: [String: String]] {
        defaults.dictionary(forKey: key(in: profile)) as? [String: [String: String]] ?? [:]
    }

    private static func setStored(_ store: [String: [String: String]], in profile: UUID) {
        if store.isEmpty { defaults.removeObject(forKey: key(in: profile)) }
        else { defaults.set(store, forKey: key(in: profile)) }
    }

    /// The asking host, lowercased.
    nonisolated static func site(_ host: String) -> String { host.lowercased() }

    static func kept(host: String, profile: UUID) -> Kept? {
        guard let entry = stored(in: profile)[site(host)], let sha256 = entry["sha256"] else { return nil }
        return Kept(sha256: sha256, name: entry["name"] ?? sha256)
    }

    /// For Settings › Privacy › Sites.
    static func sites(profile: UUID) -> Set<String> { Set(stored(in: profile).keys) }

    static func forget(site host: String, profile: UUID) {
        var now = stored(in: profile)
        now[site(host)] = nil
        setStored(now, in: profile)
    }

    static func forgetAll(profile: UUID) { defaults.removeObject(forKey: key(in: profile)) }

    /// Set once the choices kept before they were per profile were given to every profile there was then.
    private static let sharedOldChoicesKey = "ClientCertificateChoicesPerProfile"

    /// Choices kept before this were every profile's, so each profile there is now gets a copy once and nobody is
    /// asked again (#802). A profile made later starts with none.
    static func shareOldChoices(with profiles: [UUID]) {
        guard !defaults.bool(forKey: sharedOldChoicesKey) else { return }
        defaults.set(true, forKey: sharedOldChoicesKey)
        guard let old = defaults.dictionary(forKey: key(in: Profile.defaultID)), !old.isEmpty else { return }
        for id in profiles where id != Profile.defaultID && defaults.object(forKey: key(in: id)) == nil {
            defaults.set(old, forKey: key(in: id))
        }
    }

    /// Per data store, so a private window's answers go with it.
    private static let sessions = NSMapTable<WKWebsiteDataStore, SessionBox>.weakToStrongObjects()
    private final class SessionBox {
        var answers: [String: SessionAnswer] = [:]
        var asked: [String: Date] = [:]
        /// Each host's certificates by sha256: the one last sent, the one that last opened it and those it refused.
        var sent: [String: String] = [:]
        var opened: [String: String] = [:]
        var refused: [String: Set<String>] = [:]
    }

    private static func box(for store: WKWebsiteDataStore) -> SessionBox {
        if let box = sessions.object(forKey: store) { return box }
        let box = SessionBox()
        sessions.setObject(box, forKey: store)
        return box
    }

    static func sessionAnswer(host: String, store: WKWebsiteDataStore) -> SessionAnswer? {
        sessions.object(forKey: store)?.answers[site(host)]
    }

    private static func setSession(_ answer: SessionAnswer?, host: String, store: WKWebsiteDataStore) {
        box(for: store).answers[site(host)] = answer
    }

    private static func noteAsked(host: String, store: WKWebsiteDataStore, now: Date = Date()) {
        box(for: store).asked[site(host)] = now
    }

    private static func noteSent(_ info: Info, host: String, store: WKWebsiteDataStore) {
        box(for: store).sent[site(host)] = info.sha256
    }

    private static func refused(host: String, store: WKWebsiteDataStore) -> Set<String> {
        sessions.object(forKey: store)?.refused[site(host)] ?? []
    }

    /// The site's page came: it takes the certificate last sent to it.
    static func noteOpened(_ url: URL?, store: WKWebsiteDataStore) {
        guard url?.scheme?.lowercased() == "https", let host = url?.host().map(site), let box = sessions.object(forKey: store),
              let sent = box.sent[host] else { return }
        box.opened[host] = sent
    }

    /// The site only opens with another certificate, or with one: the next try asks which, in place of the one it refused
    /// or a Cancel. One that had opened the site is sent once more first, as the connection may only have dropped.
    static func noteRefused(_ url: URL, store: WKWebsiteDataStore) {
        guard let host = url.host().map(site), let box = sessions.object(forKey: store) else { return }
        if case .declined = box.answers[host] { box.answers[host] = nil }
        guard let sent = box.sent.removeValue(forKey: host), box.opened.removeValue(forKey: host) != sent else { return }
        box.refused[host, default: []].insert(sent)
    }

    /// How long after a certificate request a dropped connection counts as a refusal.
    nonisolated static let refusalWindow: TimeInterval = 30

    /// Whether a failed load was the site rejecting us for lack of an accepted certificate. Over TLS 1.3 the server
    /// says so only after the handshake, so it shows up as a lost connection that would read as offline.
    nonisolated static func isRefusal(code: Int, askedAt: Date?, now: Date) -> Bool {
        guard let askedAt, now.timeIntervalSince(askedAt) < refusalWindow, askedAt <= now else { return false }
        return code == NSURLErrorNetworkConnectionLost || code == NSURLErrorSecureConnectionFailed
    }

    /// Shows a refusal (`isRefusal`) as a certificate error; other errors unchanged.
    static func explain(_ error: NSError, url: URL?, store: WKWebsiteDataStore, now: Date = Date()) -> NSError {
        guard error.domain == NSURLErrorDomain, let host = url?.host(),
              isRefusal(code: error.code, askedAt: sessions.object(forKey: store)?.asked[site(host)], now: now) else { return error }
        return NSError(domain: NSURLErrorDomain, code: NSURLErrorClientCertificateRequired, userInfo: error.userInfo)
    }

    /// Always for the session; kept for the host only with `always`, in the profile the store belongs to, and never
    /// from a non-persistent (private) store.
    static func noteChosen(_ info: Info, host: String, store: WKWebsiteDataStore, always: Bool, profile: UUID) {
        setSession(.identity(sha256: info.sha256), host: host, store: store)
        box(for: store).refused[site(host)]?.remove(info.sha256)
        guard always, store.isPersistent else { return }
        var now = stored(in: profile)
        now[site(host)] = ["sha256": info.sha256, "name": info.name]
        setStored(now, in: profile)
    }

    static func noteDeclined(host: String, store: WKWebsiteDataStore, now: Date = Date()) {
        setSession(.declined(until: now.addingTimeInterval(declineHolds)), host: host, store: store)
    }

    /// Settings' Forget also clears the site's session choice in `store`, so the site asks again. `store` is the
    /// profile's own (`Profile.storeIfMade`), so another profile's session answers are left alone (#802).
    static func forgetSessions(site host: String, in store: WKWebsiteDataStore?) {
        guard let store else { return }
        sessions.object(forKey: store)?.answers[site(host)] = nil
    }

    /// Reset All… for one profile: only its store's session choices go.
    static func forgetAllSessions(in store: WKWebsiteDataStore?) {
        guard let store else { return }
        sessions.removeObject(forKey: store)
    }

    // MARK: Answering

    /// No match: default handling. Cancel continues without one (`rejectProtectionSpace`), like Safari and Chrome, so
    /// the site can show its own page instead of failing. One question per store and host; simultaneous connections
    /// share one sheet.
    static func respond(to challenge: URLAuthenticationChallenge, window: NSWindow?, store: WKWebsiteDataStore,
                        page: WKWebView?, own: AskingLoad? = nil) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        // No certificate of yours for AI apps' pages: on without one, as after Cancel.
        let owner = Profiles.shared.profile(ofStore: store)
        if owner?.getsYourData == false { return (.rejectProtectionSpace, nil) }
        let host = challenge.protectionSpace.host
        let key = "certificate|\(ObjectIdentifier(store).hashValue)|\(site(host))"
        noteAsked(host: host, store: store)
        let load = own ?? AskingLoad.current(on: page)
        let answer: SharedQuestion.Answer?
        if let asking = SharedQuestion.asked(key, for: page) {
            answer = await asking.answer(for: page)
        } else {
            let question = SharedQuestion(key, on: page, for: load)
            // A kept choice is the profile's whose page asked (#802), never another's.
            answer = await choose(for: challenge.protectionSpace, load: load, window: window, store: store, page: page,
                                  profile: owner?.id ?? Profile.defaultID, tag: key)
            question.finish(answer)
        }
        if let answer { return answer }
        // Nobody answered: the page it was asked on went, this one is elsewhere now, or another tab was given the
        // choice. It asks for itself, unless it went too.
        guard !load.isOver, let window, PageDialogs.canAsk(on: page, in: window) else { return (.rejectProtectionSpace, nil) }
        return await respond(to: challenge, window: window, store: store, page: page, own: own)
    }

    /// The certificate to send, asking on `page` when none is settled. Nil when nobody answered.
    private static func choose(for space: URLProtectionSpace, load: AskingLoad, window: NSWindow?, store: WKWebsiteDataStore, page: WKWebView?,
                               profile: UUID, tag: String) async -> SharedQuestion.Answer? {
        let host = space.host, issuers = space.distinguishedNames, search = Self.search
        let candidates = await Task.detached { search(issuers) }.value
        // Private windows never send a kept choice unasked.
        let keptHere = store.isPersistent ? kept(host: host, profile: profile)?.sha256 : nil
        switch decide(candidates: candidates.map(\.info), session: sessionAnswer(host: host, store: store), kept: keptHere,
                      refused: refused(host: host, store: store), now: Date()) {
        case .noMatch:
            return (.performDefaultHandling, nil)
        case .declined:
            return (.rejectProtectionSpace, nil)
        case .use(let index):
            let found = candidates[index]
            noteSent(found.info, host: host, store: store)
            return (.useCredential, await Task.detached { credential(for: found) }.value)
        case .ask:
            guard !load.isOver, let window, PageDialogs.canAsk(on: page, in: window) else { return nil }
            Diagnostics.note("Site asked for a certificate", site: host, isPrivate: !store.isPersistent)
            let rows = candidates.map { PageDialogSheet.Choice(title: $0.info.name, detail: detail(of: $0.info)) }
            let result = await PageDialogSheet.ask(in: window, title: String(localized: "Choose a certificate", comment: "Title of the sheet a site asks for a certificate from your Keychain with."),
                                                   message: String(localized: "\(host) wants a certificate to identify you.", comment: "Message in the sheet a site asks for a certificate with. The placeholder is the site's host name."),
                                                   confirmTitle: String(localized: "Continue", comment: "Button in the sheet a site asks for a certificate with: sends the chosen one."),
                                                   showsCancel: true, offersBlock: false, page: page, about: .load, tag: tag, choices: rows,
                                                   remember: store.isPersistent ? String(localized: "Always use this certificate for \(host)", comment: "Choice in the sheet a site asks for a certificate with. The placeholder is the site's host name.") : nil)
            // Gone unanswered isn't a no: the site asks again when you're back.
            if case .left = result { return nil }
            // A refusal comes after the answer, however long that took.
            noteAsked(host: host, store: store)
            guard case .chose(let index, let always) = result, candidates.indices.contains(index) else {
                noteDeclined(host: host, store: store)
                return (.rejectProtectionSpace, nil)
            }
            let found = candidates[index]
            noteChosen(found.info, host: host, store: store, always: always, profile: profile)
            noteSent(found.info, host: host, store: store)
            // Other tabs and windows asking the same go on with it.
            PageDialogSheet.cancel(tag: tag)
            return (.useCredential, await Task.detached { credential(for: found) }.value)
        }
    }

    static func detail(of info: Info) -> String {
        let date = info.validUntil.map { $0.formatted(date: .abbreviated, time: .omitted) }
        switch (info.issuer, date) {
        case let (issuer?, date?):
            return String(localized: "Issued by \(issuer), expires \(date)", comment: "Under a certificate's name in the sheet a site asks for one with. The placeholders are who issued it and the date it expires.")
        case let (issuer?, nil):
            return String(localized: "Issued by \(issuer)", comment: "Under a certificate's name in the sheet a site asks for one with. The placeholder is who issued it.")
        case let (nil, date?):
            return String(localized: "Expires \(date)", comment: "Under a certificate's name in the sheet a site asks for one with. The placeholder is the date it expires.")
        case (nil, nil):
            return ""
        }
    }
}
