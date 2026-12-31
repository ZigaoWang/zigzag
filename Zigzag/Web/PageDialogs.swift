import AppKit
import WebKit
import UniformTypeIdentifiers

/// Dialogs pages are allowed to ask for. Always sheets over the page that asked, never free-floating.
enum PageDialogs {
    private static func originText(_ frame: WKFrameInfo) -> String {
        let origin = frame.securityOrigin
        return origin.host.isEmpty ? String(localized: "This page", comment: "Stands for the site in a page's JavaScript dialog when the page has no host, as in “This page says”.") : origin.host
    }

    /// Dialogs shown per page (web view and the address it's on), and pages whose dialogs were blocked.
    private static var shown: [ObjectIdentifier: (url: URL?, count: Int)] = [:]
    private static var blocked: [ObjectIdentifier: Bool] = [:]

    /// A page loaded (a reload included): its count and any block are forgotten, as in Safari, and what the page before
    /// it still asks goes. A proxy's sign-in stays: other pages wait on it.
    static func pageLoaded(_ webView: WKWebView) {
        shown[ObjectIdentifier(webView)] = nil
        blocked[ObjectIdentifier(webView)] = nil
        endFormQuestion(webView, overtaken: true)
        AskingLoad.end(on: webView)
        PageDialogSheet.cancel(for: webView, about: [.page, .load], as: .left)
    }

    /// Stop was pressed: what the load waited for an answer to goes with it.
    static func loadStopped(_ webView: WKWebView) {
        endFormQuestion(webView, overtaken: false)
        AskingLoad.end(on: webView)
        SharedQuestion.stopWaiting(webView)
        PageDialogSheet.cancel(for: webView, about: [.load], as: .left)
    }

    /// The page is gone: its tab closed or went to sleep, or its process ended. What it asked goes unanswered.
    static func pageGone(_ webView: WKWebView) {
        AskingLoad.end(on: webView)
        SharedQuestion.stopWaiting(webView)
        PageDialogSheet.cancel(for: webView, as: .left)
    }

    /// Whether `page` can be asked on: a tab's page always, as its sheet waits until the tab is in front; one without a
    /// tab only while it's on screen in `window`.
    static func canAsk(on page: WKWebView?, in window: NSWindow?) -> Bool {
        if (page as? BrowserWebView)?.owner != nil { return true }
        guard let window else { return false }
        return window.isVisible && page.map { $0.window === window } ?? true
    }

    /// Asks in Zigzag's own sheet, titled with `name`, or the frame's site without one. A page whose dialogs were
    /// blocked gets its quiet default at once, until it loads again.
    private static func ask(_ frame: WKFrameInfo, window: NSWindow?, name: String?, message: String, fields: [PageDialogSheet.Field] = [],
                            showsCancel: Bool) async -> PageDialogSheet.Result {
        guard let window else { return .cancelled }
        let page = frame.webView.map(ObjectIdentifier.init)
        let url = frame.webView?.url
        if let page, blocked[page] != nil { return .cancelled }
        var count = 1
        if let page {
            count = shown[page].map { $0.url == url ? $0.count + 1 : 1 } ?? 1
            shown[page] = (url, count)
        }
        let result = await PageDialogSheet.ask(in: window, title: String(localized: "\(name ?? originText(frame)) says", comment: "Title of a page's JavaScript alert, confirm or prompt sheet. The placeholder is the site's host name, or “This page”."), message: message, fields: fields,
                                               showsCancel: showsCancel, offersBlock: count >= 2, page: frame.webView, tag: frame.webView.map(scriptTag))
        if case .blocked = result, let page { blocked[page] = true }
        if case .blocked = result {
            Diagnostics.note("Page’s dialogs blocked", site: frame.webView?.url?.host(), isPrivate: frame.webView?.configuration.websiteDataStore.isPersistent == false)
        }
        return result
    }

    private static func scriptTag(_ webView: WKWebView) -> String { "script \(ObjectIdentifier(webView))" }

    /// The page is asked whether it may close: its alert, confirm or prompt goes unanswered, as its script waits on it
    /// and can't say.
    static func endScriptDialogs(_ webView: WKWebView) { PageDialogSheet.cancel(tag: scriptTag(webView)) }

    static func alert(message: String, frame: WKFrameInfo, window: NSWindow?, name: String? = nil) async {
        _ = await ask(frame, window: window, name: name, message: message, showsCancel: false)
    }

    static func confirm(message: String, frame: WKFrameInfo, window: NSWindow?, name: String? = nil) async -> Bool {
        if case .confirmed = await ask(frame, window: window, name: name, message: message, showsCancel: true) { return true }
        return false
    }

    static func prompt(message: String, defaultText: String?, frame: WKFrameInfo, window: NSWindow?, name: String? = nil) async -> String? {
        let result = await ask(frame, window: window, name: name, message: message, fields: [.init(placeholder: "", value: defaultText ?? "")], showsCancel: true)
        if case .confirmed(let values) = result { return values.first ?? "" }
        return nil
    }

    /// Whether you blocked the page's dialogs, "Leave this page?" with them.
    static func areBlocked(_ webView: WKWebView) -> Bool { blocked[ObjectIdentifier(webView)] != nil }

    /// How many times a page has asked "Leave this page?" since launch.
    private(set) static var leaveQuestions = 0

    /// A page with changes it may lose asks before it goes (beforeunload), as Chrome and Safari ask. WebKit asks only
    /// for a page you've used. With no one there, or the page's dialogs blocked, it goes.
    static func leave(_ webView: WKWebView, window: NSWindow?) async -> Bool {
        guard let window, !areBlocked(webView) else { return true }
        leaveQuestions += 1
        let result = await PageDialogSheet.ask(in: window, title: String(localized: "Leave this page?", comment: "Title of the sheet a page shows when you leave it with changes it may not have saved."),
                                               message: String(localized: "Changes you made may not be saved.", comment: "Message of the sheet a page shows when you leave it with changes it may not have saved."),
                                               confirmTitle: String(localized: "Leave", comment: "Button in the sheet a page shows when you leave it with changes it may not have saved: leaves the page."),
                                               cancelTitle: String(localized: "Stay", comment: "Button in the sheet a page shows when you leave it with changes it may not have saved: stays on the page."),
                                               showsCancel: true, offersBlock: false, page: webView)
        if case .confirmed = result { return true }
        return false
    }

    // MARK: Sending a form again (#1057)

    /// Whether going there sends a form again: a reload of what the form led to, or Back to it once WebKit has let it go.
    static func sendsFormAgain(_ action: WKNavigationAction) -> Bool {
        [.reload, .formResubmitted].contains(action.navigationType) && (action.request.httpMethod ?? "GET").uppercased() != "GET"
    }

    /// The question asked on each page, and which navigation it's asked for.
    private static var formQuestions: [ObjectIdentifier: (answer: Task<Bool, Never>, turn: Int)] = [:]
    private static var formTurn = 0

    /// Asks before a form is sent again, as Safari does; no with no one there. Reloaded again while it asks, the same
    /// question answers for the later one. Nil: the page has gone on, and the answer is no longer this navigation's.
    static func sendFormAgain(_ webView: WKWebView, window: NSWindow?) async -> Bool? {
        guard let window else { return false }
        let page = ObjectIdentifier(webView)
        formTurn += 1
        let turn = formTurn
        // Stop dismisses the sheet synchronously. A reload in the same turn must
        // not inherit the cancelled answer while the previous navigation unwinds.
        let pending = formQuestions[page]?.answer
        let answer = pending.flatMap { $0.isCancelled ? nil : $0 } ?? askAboutForm(webView, window: window)
        formQuestions[page] = (answer, turn)
        let sends = await answer.value
        guard formQuestions[page]?.turn == turn else { return nil }
        formQuestions[page] = nil
        return !answer.isCancelled && sends
    }

    private static func askAboutForm(_ webView: WKWebView, window: NSWindow) -> Task<Bool, Never> {
        Task {
            guard !Task.isCancelled else { return false }
            let result = await PageDialogSheet.ask(in: window, title: String(localized: "Send the form again?", comment: "Title of the sheet shown before a reload, or Back, sends a form on a web page again."),
                                                   message: String(localized: "This might result in duplicate purchases, comments or other actions.", comment: "Message of the sheet shown before a reload, or Back, sends a form on a web page again."),
                                                   confirmTitle: String(localized: "Send Again", comment: "Button in the sheet shown before a reload, or Back, sends a form on a web page again: sends it."),
                                                   showsCancel: true, offersBlock: false, page: webView, tag: formTag(webView))
            if case .confirmed = result { return true }
            return false
        }
    }

    private static func formTag(_ webView: WKWebView) -> String { "form \(ObjectIdentifier(webView))" }

    /// The question goes, as Cancel (Stop was pressed) or `overtaken`, with nothing left to ask about.
    static func endFormQuestion(_ webView: WKWebView, overtaken: Bool) {
        let page = ObjectIdentifier(webView)
        formQuestions[page]?.answer.cancel()
        if overtaken { formQuestions[page] = nil }
        PageDialogSheet.cancel(tag: formTag(webView))
    }

    #if DEBUG
    /// Tests: the files chosen, instead of a real panel over the window.
    static var debugChooseFiles: ((NSWindow?) -> [URL]?)?
    #endif

    /// The files a page's list lets you choose. Nil, any file: the list is empty, or has a type macOS doesn't know, whose
    /// files would be grayed out though the page takes them.
    static func acceptedTypes(mimeTypes: [String], extensions: [String]) -> [UTType]? {
        let groups: [String: UTType] = ["image/*": .image, "video/*": .movie, "audio/*": .audio, "text/*": .text]
        var types: [UTType] = []
        for mime in mimeTypes.map({ $0.lowercased() }) {
            guard let type = groups[mime] ?? UTType(mimeType: mime), !type.isDynamic else { return nil }
            types.append(type)
        }
        types += extensions.compactMap { UTType(filenameExtension: $0.hasPrefix(".") ? String($0.dropFirst()) : $0) }
        return types.isEmpty ? nil : types
    }

    static func openPanel(parameters: WKOpenPanelParameters, window: NSWindow?) async -> [URL]? {
        #if DEBUG
        if let debugChooseFiles { return debugChooseFiles(window) }
        #endif
        let panel = NSOpenPanel()
        // A page that asks for a folder gets a folder; one that asks for files gets files.
        panel.canChooseFiles = !parameters.allowsDirectories
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.resolvesAliases = true
        // What the page accepts ("image/*", ".pdf"), as Safari offers it: other files are grayed out. WebKit keeps the
        // list on its parameters without a public name; when it isn't there, any file goes.
        if !parameters.allowsDirectories {
            func strings(_ key: String) -> [String] {
                parameters.responds(to: NSSelectorFromString(key)) ? (parameters.value(forKey: key) as? [String]) ?? [] : []
            }
            if let types = acceptedTypes(mimeTypes: strings("_acceptedMIMETypes"), extensions: strings("_acceptedFileExtensions")) {
                panel.allowedContentTypes = types
            }
        }
        let response: NSApplication.ModalResponse
        if let window {
            response = await withCheckedContinuation { continuation in
                panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
        } else {
            response = panel.runModal()
        }
        return response == .OK ? panel.urls : nil
    }
}

/// What a page is loading, from one page or Stop to the next. WebKit doesn't say that a sign-in or certificate request is
/// no longer waited for, so whoever answers one asks here. A download that asks has one of its own.
final class AskingLoad {
    private var hasEnded = false
    /// Of the page a download asks over: once that's over, so is this.
    private let pageLoad: AskingLoad?
    var isOver: Bool { hasEnded || pageLoad?.isOver == true }
    private static let loads = NSMapTable<WKWebView, AskingLoad>.weakToStrongObjects()

    init(over page: WKWebView? = nil) { pageLoad = page.map { AskingLoad.current(on: $0) } }

    func end() { hasEnded = true }

    /// The load under way on `page`; without a page, one that never ends.
    static func current(on page: WKWebView?) -> AskingLoad {
        guard let page else { return AskingLoad() }
        if let load = loads.object(forKey: page) { return load }
        let load = AskingLoad()
        loads.setObject(load, forKey: page)
        return load
    }

    /// `page` stopped loading, or another is in its place.
    static func end(on page: WKWebView) {
        loads.object(forKey: page)?.end()
        loads.removeObject(forKey: page)
    }
}

/// A question several loads wait on (a site's sign-in, a proxy's, a certificate): those of the page it's asked on, and of
/// a page in the same place, beside it or out of sight with it. A page elsewhere asks for itself.
final class SharedQuestion {
    typealias Answer = (URLSession.AuthChallengeDisposition, URLCredential?)

    let load: AskingLoad
    var sheetShown = false
    /// A name and password that came before the sheet showed, from an extension or another page.
    var early: [String]?
    private let key: String
    private let page: WKWebView?
    private var waiting: [(page: WKWebView?, done: CheckedContinuation<Answer?, Never>)] = []
    private var isOver = false
    private var given: Answer?
    private static var open: [SharedQuestion] = []

    /// Asked on `page` for `load`, from now until `finish`.
    init(_ key: String, on page: WKWebView?, for load: AskingLoad) {
        self.key = key
        self.page = page
        self.load = load
        Self.open.append(self)
    }

    static func all(_ key: String) -> [SharedQuestion] { open.filter { $0.key == key } }

    #if DEBUG
    static func isWaiting(_ page: WKWebView, on asker: WKWebView) -> Bool {
        open.contains { $0.page === asker && $0.waiting.contains { $0.page === page } }
    }
    #endif

    /// The question about `key` that `page` can wait on.
    static func asked(_ key: String, for page: WKWebView?) -> SharedQuestion? {
        open.last { $0.key == key && !$0.load.isOver && $0.isWith(page) }
    }

    /// Without a page, it's asked over the window, for any.
    private func isWith(_ other: WKWebView?) -> Bool {
        guard let page, let other else { return true }
        // A pop-up that's minimized or hidden can't ask for itself: it goes on with what's answered elsewhere.
        guard PageDialogs.canAsk(on: other, in: other.window) else { return true }
        return page === other || page.window === other.window && (!Self.isUnderZoom(page) || Self.isUnderZoom(other))
    }

    private static func isUnderZoom(_ page: WKWebView) -> Bool {
        (page.window?.windowController as? BrowserWindowController)?.root.isUnderZoom(page) == true
    }

    /// Its answer for a load of `page`; nil when nobody gave one, or it's no longer asked where `page` is.
    func answer(for page: WKWebView?) async -> Answer? {
        guard !isOver else { return given }
        guard isWith(page) else { return nil }
        return await withCheckedContinuation { waiting.append((page, $0)) }
    }

    /// `answer`: nil when nobody gave one. A refusal for a load that's over is nobody's.
    func finish(_ answer: Answer?) {
        isOver = true
        given = load.isOver && answer?.1 == nil ? nil : answer
        Self.open.removeAll { $0 === self }
        let waited = waiting
        waiting = []
        for wait in waited { wait.done.resume(returning: given) }
    }

    /// A page came into a window or left one, or a pane was enlarged over others: once it has settled, those no longer
    /// where their question is asked ask for themselves.
    static func pageMoved() {
        guard !open.isEmpty else { return }
        DispatchQueue.main.async { for question in open { question.letGo { !question.isWith($0) } } }
    }

    /// What `page` was loading is over: it waits on no question.
    static func stopWaiting(_ page: WKWebView) {
        for question in open { question.letGo { $0 === page } }
    }

    /// What `load` asked goes unanswered, with its sheet.
    static func takeAway(askedFor load: AskingLoad) {
        for question in open where question.load === load { PageDialogSheet.cancel(tag: question.key, on: question.page) }
    }

    private func letGo(_ leaves: (WKWebView?) -> Bool) {
        let gone = waiting.filter { leaves($0.page) }
        waiting.removeAll { leaves($0.page) }
        for wait in gone { wait.done.resume(returning: nil) }
    }
}

/// HTTP authentication (basic/digest) and client certificate prompts.
/// Sites whose certificate you chose to trust anyway, from the warning page. A choice for a local server (a NAS, a
/// container on this Mac's network) is remembered in Settings › Developer until its certificate changes or you remove
/// it. Every other choice lasts until Zigzag quits, as Safari's do, and never longer than `lifetime`, as Chrome's.
/// Kept per website data store, so a private window's choices stay in that window and go when it does, and kept per
/// profile across launches, so one profile's choice is never another's.
@MainActor enum CertificateExceptions {
    /// How long a choice lasts at most, if Zigzag is left open that long.
    static let lifetime: TimeInterval = 24 * 60 * 60

    /// A remembered choice changed: Settings › Developer's list follows.
    static let changed = Signal<Void>()

    /// Where remembered local certificates are kept; tests use their own.
    static var defaults: UserDefaults = .standard

    /// The one certificate a host may show, and until when.
    private final class Exception {
        let leaf: Data
        let until: Date
        init(leaf: Data, until: Date) { self.leaf = leaf; self.until = until }
    }

    /// Per data store, each host's trusted certificate, as Safari keeps it: the one you were warned about and
    /// chose to trust, not whatever that host shows next.
    private static let trusted = NSMapTable<WKWebsiteDataStore, NSMutableDictionary>.weakToStrongObjects()

    /// A local server whose certificate is trusted across launches: one web address, not one host with every port.
    struct RememberedSite: Equatable {
        let host: String
        let port: Int
        var name: String { CertificateExceptions.name(host: host, port: port) }
    }

    private static func key(host: String, port: Int) -> String { "\(host.lowercased())|\(port)" }

    private static func host(of key: String) -> String? {
        key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)
    }

    /// How a remembered server is named in Settings › Developer, as a page's address names it.
    static func name(host: String, port: Int) -> String {
        let host = host.lowercased()
        return (host.contains(":") ? "[\(host)]" : host) + ":\(port)"
    }

    /// Where a profile keeps the local servers whose certificate you chose to trust for good, by host and port, as
    /// base64. A private window never reads or writes them, so its choices still go with it. Kept per profile, as
    /// Chromium and Firefox keep theirs. The first profile's are where they were kept before profiles existed, so an
    /// older choice is the first profile's and never a second profile's.
    private static func rememberedKey(for profile: UUID) -> String { ProfileKey.trustedCertificates.name(in: profile) }

    /// The profile a store's choices are kept for. A private window's store is no profile's, and never remembers; a
    /// store that isn't a profile's at all (as in tests) reads the first profile's.
    private static func profile(of store: WKWebsiteDataStore) -> UUID {
        Profiles.shared.profile(ofStore: store)?.id ?? Profile.defaultID
    }

    private static func remembered(_ profile: UUID) -> [String: String] {
        shareOldChoices()
        return defaults.dictionary(forKey: rememberedKey(for: profile))?.compactMapValues { $0 as? String } ?? [:]
    }

    /// Set once the one list kept before choices were per profile was given to every profile there was then.
    private static let sharedOldChoicesKey = "TrustedCertificatesPerProfile"

    /// Choices kept before this were every profile's, so each profile there is now gets them once and nobody is asked
    /// again (#810). A profile made later starts with none.
    private static func shareOldChoices() {
        guard !defaults.bool(forKey: sharedOldChoicesKey) else { return }
        defaults.set(true, forKey: sharedOldChoicesKey)
        guard let old = defaults.dictionary(forKey: rememberedKey(for: Profile.defaultID)), !old.isEmpty else { return }
        for id in Library.shared.profiles.map(\.id) where id != Profile.defaultID {
            let key = rememberedKey(for: id)
            if defaults.object(forKey: key) == nil { defaults.set(old, forKey: key) }
        }
    }

    private static func setRemembered(_ sites: [String: String], for profile: UUID) {
        if sites.isEmpty { defaults.removeObject(forKey: rememberedKey(for: profile)) }
        else { defaults.set(sites, forKey: rememberedKey(for: profile)) }
    }

    private static func rememberedCertificate(for host: String, port: Int, of profile: UUID) -> Data? {
        remembered(profile)[key(host: host, port: port)].flatMap { Data(base64Encoded: $0) }
    }

    /// The local servers whose certificate is trusted across launches, as Settings › Developer lists them for a
    /// profile. A choice ends when its certificate changes or you remove it.
    static func rememberedSites(in profile: UUID) -> [RememberedSite] {
        remembered(profile).compactMap { stored, value in
            guard Data(base64Encoded: value) != nil else { return nil }
            let parts = stored.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let port = Int(parts[1]) else { return nil }
            return RememberedSite(host: String(parts[0]), port: port)
        }.sorted { $0.name < $1.name }
    }

    /// Whether a choice for `host` in `store` should outlast this launch: only a local server, where a certificate
    /// of its own is the norm, and never a private window.
    static func mayRemember(host: String, in store: WKWebsiteDataStore) -> Bool {
        guard store.isPersistent else { return false }
        var parts = URLComponents()
        parts.scheme = "https"
        // An address with colons goes in brackets, as it does in a page's address.
        parts.host = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        guard let url = parts.url else { return false }
        return ErrorPage.isOnThisMac(url) || IconAddress.isLocal(url)
    }

    /// Forgets one remembered certificate, in every window. The site's warning comes back the next time it loads,
    /// in the profile whose list it was removed from.
    static func forgetRemembered(_ site: RememberedSite, of profile: UUID) { forgetRemembered(host: site.host, port: site.port, of: profile) }

    static func forgetRemembered(host: String, port: Int, of profile: UUID) {
        var kept = remembered(profile)
        let had = kept.removeValue(forKey: key(host: host, port: port)) != nil
        if had { setRemembered(kept, for: profile) }
        forgetSession(host: host, port: port)
        if had { changed.send() }
    }

    /// Whether `host` is `site` or covered by it, as site data's names cover subdomains and a parent domain.
    private static func covered(_ host: String, by site: String) -> Bool {
        host == site || host.hasSuffix("." + site) || site.hasSuffix("." + host)
    }

    private static func remember(_ host: String, port: Int, certificate: Data, of profile: UUID) {
        var kept = remembered(profile)
        kept[key(host: host, port: port)] = certificate.base64EncodedString()
        setRemembered(kept, for: profile)
        changed.send()
    }

    private static func forgetSession(site: String?) {
        guard let site else {
            trusted.removeAllObjects()
            return
        }
        for store in stores {
            guard let hosts = trusted.object(forKey: store) else { continue }
            for case let key as String in hosts.allKeys {
                guard let host = host(of: key), covered(host, by: site) else { continue }
                hosts.removeObject(forKey: key)
            }
        }
    }

    private static func forgetSession(host: String, port: Int) {
        let siteKey = key(host: host, port: port)
        for store in stores { (trusted.object(forKey: store))?.removeObject(forKey: siteKey) }
    }

    /// The stores that have a choice in memory, without keeping one alive.
    private static var stores: [WKWebsiteDataStore] {
        var stores: [WKWebsiteDataStore] = []
        let enumerator = trusted.keyEnumerator()
        while let store = enumerator.nextObject() as? WKWebsiteDataStore { stores.append(store) }
        return stores
    }

    /// Whether the warning may offer "Visit anyway": only with the certificate it's about in hand, the one choice
    /// is for, and never for a site that asked to be reached only securely (HSTS), as in Chrome.
    static func mayOffer(certificate: Data?, strictTransport: Bool) -> Bool {
        guard let certificate, !certificate.isEmpty else { return false }
        return !strictTransport
    }

    /// Trusts `certificate` for `host:port` in `store`. Refused without a certificate: an empty one would stand for
    /// any. A local server's choice is remembered across launches; any other's lasts this session.
    @discardableResult
    static func allow(_ host: String, port: Int = 443, certificate: Data?, in store: WKWebsiteDataStore, now: Date = Date()) -> Bool {
        guard let certificate, !certificate.isEmpty, !host.isEmpty else { return false }
        let host = host.lowercased()
        let siteKey = key(host: host, port: port)
        let hosts = trusted.object(forKey: store) ?? NSMutableDictionary()
        hosts[siteKey] = Exception(leaf: certificate, until: now.addingTimeInterval(lifetime))
        trusted.setObject(hosts, forKey: store)
        if mayRemember(host: host, in: store) { remember(host, port: port, certificate: certificate, of: profile(of: store)) }
        return true
    }

    static func allows(_ host: String, port: Int = 443, trust: SecTrust, in store: WKWebsiteDataStore) -> Bool {
        allows(host, port: port, leaf: leaf(of: trust), in: store)
    }

    /// Whether `leaf` is the certificate you chose to trust for `host:port`, and the choice still holds. A local
    /// server's remembered choice has no time limit; it ends when its certificate changes or you remove it. None holds
    /// once the host is known for HSTS, which covers every port, as in Chrome.
    /// The certificate is read only for a host with a choice: reading it asks the system's trust service (#687).
    static func allows(_ host: String, port: Int = 443, leaf: @autoclosure () -> Data?, in store: WKWebsiteDataStore, now: Date = Date()) -> Bool {
        guard hasException(for: host, port: port, in: store, now: now) else { return false }
        guard let leaf = leaf(), !leaf.isEmpty, !StrictTransport.isKnown(host, in: store, now: now) else { return false }
        if let exception = trusted.object(forKey: store)?[key(host: host, port: port)] as? Exception,
           now < exception.until, exception.leaf == leaf { return true }
        return store.isPersistent && rememberedCertificate(for: host, port: port, of: profile(of: store)) == leaf
    }

    /// Whether the shown page was loaded through a certificate trusted from the warning page.
    static func isShowingException(in webView: WKWebView?) -> Bool {
        guard let webView, let url = webView.url, url.scheme?.lowercased() == "https", let host = url.host(),
              let trust = webView.serverTrust else { return false }
        return wasTrusted(host, port: url.port ?? 443, leaf: leaf(of: trust), in: webView.configuration.websiteDataStore)
    }

    /// Whether you trusted `leaf` for `host:port`, even if that has since expired: a page still showing it isn't secure.
    /// The certificate is read only for a host with a choice (#687).
    static func wasTrusted(_ host: String, port: Int = 443, leaf: @autoclosure () -> Data?, in store: WKWebsiteDataStore) -> Bool {
        let exception = trusted.object(forKey: store)?[key(host: host, port: port)] as? Exception
        let remembered = exception == nil && store.isPersistent ? rememberedCertificate(for: host, port: port, of: profile(of: store)) : nil
        guard let chosen = exception?.leaf ?? remembered, let leaf = leaf(), !leaf.isEmpty else { return false }
        return chosen == leaf
    }

    /// Whether `host:port` has a choice to trust a certificate in `store` (it may be the one it shows, or not).
    static func hasException(for host: String, port: Int = 443, in store: WKWebsiteDataStore, now: Date = Date()) -> Bool {
        if let exception = trusted.object(forKey: store)?[key(host: host, port: port)] as? Exception, now < exception.until { return true }
        return store.isPersistent && rememberedCertificate(for: host, port: port, of: profile(of: store)) != nil
    }

    /// Clears choices after site data is cleared: all, or one site's (its subdomains and parent domains, on every
    /// port). A private window's own data never clears a normal window's remembered local servers.
    static func forget(in store: WKWebsiteDataStore, site: String? = nil) {
        var forgotRemembered = false
        if store.isPersistent {
            let profile = profile(of: store)
            if let site = site?.lowercased() {
                var kept = remembered(profile)
                for key in Array(kept.keys) {
                    guard let host = host(of: key), covered(host, by: site) else { continue }
                    kept.removeValue(forKey: key)
                    forgotRemembered = true
                }
                if forgotRemembered { setRemembered(kept, for: profile) }
            } else if !remembered(profile).isEmpty {
                setRemembered([:], for: profile)
                forgotRemembered = true
            }
        }
        if forgotRemembered { changed.send() }
        guard let site = site?.lowercased() else {
            trusted.removeObject(forKey: store)
            return
        }
        guard let hosts = trusted.object(forKey: store) else { return }
        for case let key as String in hosts.allKeys {
            guard let host = host(of: key), covered(host, by: site) else { continue }
            hosts.removeObject(forKey: key)
        }
    }

    /// Per data store, the certificate each development server on this Mac first showed, by host and port: two
    /// servers on localhost each have their own. Kept apart from the ones you chose to trust on the warning page,
    /// and only read while the setting that trusts them is on.
    private static let localServers = NSMapTable<WKWebsiteDataStore, NSMutableDictionary>.weakToStrongObjects()

    /// Whether a development server on this Mac is trusted with the certificate it shows (#141,
    /// `DeveloperTools.trustsServer`): the first one it shows is, and is the only one for the session, so another
    /// later gets the warning as anywhere. `page`: the address of the page that asks. Only a development page on
    /// this Mac gets that: a page from anywhere else, a listed site included, that reaches for a server on this Mac
    /// gets the warning, so no remote page has a local server's certificate accepted for it (#811).
    /// The certificate is read only for such a server (#687). `pageOnThisMac`: what `isOnThisMac` found for `page`;
    /// without it, only a loopback name or address counts.
    static func allowsLocalServer(_ host: String, port: Int, leaf: @autoclosure () -> Data?, askedBy page: URL?,
                                  pageOnThisMac: Bool? = nil, in store: WKWebsiteDataStore) -> Bool {
        guard DeveloperTools.trustsServer(host), let page, pageOnThisMac ?? ErrorPage.isOnThisMac(page),
              DeveloperTools.applies(to: page), let leaf = leaf() else { return false }
        let key = "\(host.lowercased()):\(port)"
        let servers = localServers.object(forKey: store) ?? NSMutableDictionary()
        if let shown = servers[key] as? Data { return shown == leaf }
        servers[key] = leaf
        localServers.setObject(servers, forKey: store)
        return true
    }

    /// Whether the page asking is on this Mac by address: a loopback name or address, or a name that resolves only to
    /// this Mac, as a development name does (#811). A public page never is.
    static func isOnThisMac(_ page: URL?, resolver: (@Sendable (String) -> [[UInt8]])? = nil) async -> Bool {
        guard let page else { return false }
        if ErrorPage.isOnThisMac(page) { return true }
        return await IconAddress.resolvesToThisMac(page, resolver: resolver)
    }

    /// The site's own certificate (not its issuers'), as data to compare.
    nonisolated static func leaf(of trust: SecTrust) -> Data? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let first = chain.first else { return nil }
        return SecCertificateCopyData(first) as Data
    }

    /// The certificate a failed load was shown, from its error.
    nonisolated static func certificate(in error: NSError) -> Data? {
        if let chain = error.userInfo["NSErrorPeerCertificateChainKey"] as? [SecCertificate], let first = chain.first {
            return SecCertificateCopyData(first) as Data
        }
        if let value = error.userInfo[NSURLErrorFailingURLPeerTrustErrorKey], CFGetTypeID(value as CFTypeRef) == SecTrustGetTypeID() {
            return leaf(of: value as! SecTrust)
        }
        return nil
    }

    /// The link the warning page's "Visit anyway" goes to; the tab catches it before it loads.
    static let scheme = "zigzag-proceed"
    /// Carries the nonce on that link, so a page can't make one up.
    private static let nonceItem = "zigzag-nonce"
    /// Made fresh for each warning and written only into that page: one a page read from another warning (its own
    /// site's) opens nothing.
    static func makeNonce() -> String { UUID().uuidString }

    /// The "Visit anyway" link for a page whose certificate failed.
    static func proceedLink(for url: URL, nonce: String) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.host != nil else { return nil }
        parts.scheme = scheme
        // As they're written: decoded and encoded again, a %2B would come back as a plus.
        parts.percentEncodedQueryItems = (parts.percentEncodedQueryItems ?? []) + [URLQueryItem(name: nonceItem, value: nonce)]
        return parts.url
    }

    /// The page a "Visit anyway" link opens, or nil unless it carries the warning's nonce and is for the host the
    /// tab warned about.
    static func destination(of link: URL, warnedHost: String?, nonce: String) -> URL? {
        guard link.scheme == scheme, var parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              let host = parts.host?.lowercased(), !host.isEmpty, host == warnedHost?.lowercased(),
              var items = parts.percentEncodedQueryItems, items.last?.name == nonceItem, items.last?.value == nonce else { return nil }
        items.removeLast()
        parts.percentEncodedQueryItems = items.isEmpty ? nil : items
        parts.scheme = "https"
        return parts.url
    }
}

enum AuthenticationPrompt {
    /// `store`: the asking web view's data store, whose certificate exceptions apply. `page`: the web view asking,
    /// whose tab the sign-in sheet stays with; without one it covers the window. `tab`: the tab asking, as extensions
    /// know it, whose onAuthRequired listeners may answer before the sheet; never a private one. `own`: a download's
    /// load, asked for in place of the page's.
    static func respond(to challenge: URLAuthenticationChallenge, window: NSWindow?, store: WKWebsiteDataStore,
                        page: WKWebView? = nil, tab: (any WKWebExtensionTab)? = nil, own: AskingLoad? = nil) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let method = challenge.protectionSpace.authenticationMethod
        // A certificate you chose to trust on the warning page: accepted for this session.
        if method == NSURLAuthenticationMethodServerTrust, let trust = challenge.protectionSpace.serverTrust,
           CertificateExceptions.allows(challenge.protectionSpace.host, port: challenge.protectionSpace.port,
                                        trust: trust, in: store) {
            return (.useCredential, URLCredential(trust: trust))
        }
        // A development server on this Mac, asked for by a development page (Settings › Developer › Local Servers).
        // The page's name is looked up only for such a server.
        if method == NSURLAuthenticationMethodServerTrust, let trust = challenge.protectionSpace.serverTrust,
           DeveloperTools.trustsServer(challenge.protectionSpace.host) {
            let asking = page?.url
            let onThisMac = await CertificateExceptions.isOnThisMac(asking)
            if CertificateExceptions.allowsLocalServer(challenge.protectionSpace.host, port: challenge.protectionSpace.port,
                                                       leaf: CertificateExceptions.leaf(of: trust), askedBy: asking,
                                                       pageOnThisMac: onThisMac, in: store) {
                return (.useCredential, URLCredential(trust: trust))
            }
        }
        // Client certificate from the Keychain, as in Safari.
        if method == NSURLAuthenticationMethodClientCertificate {
            return await ClientCertificates.respond(to: challenge, window: window, store: store, page: page, own: own)
        }
        guard method == NSURLAuthenticationMethodHTTPBasic || method == NSURLAuthenticationMethodHTTPDigest || method == NSURLAuthenticationMethodNTLM else {
            return (.performDefaultHandling, nil)
        }
        // The proxy pages go through, not the site: asked as Chrome asks, whatever page needed it.
        if challenge.protectionSpace.isProxy() { return await askForProxy(challenge, window: window, store: store, page: page) }
        let load = own ?? AskingLoad.current(on: page)
        // Only the page's own site can sign in over it. Cross-site resources (images, frames) get no sheet and no
        // saved credentials; checked before saved logins are read.
        // A page with no site (about:blank, a file) has none to sign in to.
        let pageHost = await MainActor.run { page.map { $0.url?.host() ?? "" } }
        guard Self.mayAnswer(pageHost: pageHost, askingHost: challenge.protectionSpace.host) else {
            return (.cancelAuthenticationChallenge, nil)
        }
        // Your saved sign-ins are never offered to AI apps' pages; their own extensions still are.
        let offersYours = await MainActor.run { Profiles.shared.profile(ofPage: page).getsYourData }
        if offersYours, challenge.previousFailureCount == 0, let saved = URLCredentialStorage.shared.defaultCredential(for: challenge.protectionSpace) {
            return (.useCredential, saved)
        }
        guard let window else { return (.cancelAuthenticationChallenge, nil) }
        // Several loads asking for the same sign-in at once (a page and its images): one question, one answer for all.
        let space = challenge.protectionSpace
        let key = "\(ObjectIdentifier(store).hashValue)|\(space.host):\(space.port)|\(space.realm ?? "")"
        // A private tab's sign-ins go only to extensions allowed in private windows (BridgeWebRequest.askForSignIn).
        let asker = tab
        let answer: SharedQuestion.Answer?
        if challenge.previousFailureCount == 0, let asking = SharedQuestion.asked(key, for: page) {
            // Asked again while the sheet is up: the page loaded again, often because an extension was told what to
            // fill (1Password reloads the tab once you pick a login in it). Its answer answers the sheet too.
            if asking.sheetShown, case .credentials(let username, let password) = await askExtensions(challenge, page: page, tab: asker) {
                passOn([username, password], about: key)
                return (.useCredential, URLCredential(user: username, password: password, persistence: .forSession))
            }
            answer = await asking.answer(for: page)
        } else {
            let question = SharedQuestion(key, on: page, for: load)
            // While the sheet asks, an extension's late name and password signs in with it (#387).
            let late = BridgeWebRequest.LateAnswer { username, password in passOn([username, password], about: key) }
            switch await askExtensions(challenge, page: page, tab: asker, late: late) {
            case .credentials(let username, let password):
                // After a refusal it may be the refused one again.
                if challenge.previousFailureCount == 0 { passOn([username, password], about: key) }
                answer = (.useCredential, URLCredential(user: username, password: password, persistence: .forSession))
            case .cancel:
                answer = (.cancelAuthenticationChallenge, nil)
            case .none:
                answer = await ask(challenge, for: question, window: window, page: page, tag: key, offersYours: offersYours)
            }
            late.end()
            question.finish(answer)
        }
        if let answer { return answer }
        // Nobody answered: the page it was asked on went, or this one is elsewhere now. It asks for itself, unless it went too.
        guard !load.isOver, PageDialogs.canAsk(on: page, in: window) else { return (.cancelAuthenticationChallenge, nil) }
        return await respond(to: challenge, window: window, store: store, page: page, tab: tab, own: own)
    }

    /// The same question in other tabs and windows is answered with it too. Only as it's entered or an extension gives
    /// it: passed on again, a refused one could go back to the page it came from.
    private static func passOn(_ values: [String], about key: String) {
        PageDialogSheet.answer(tag: key, with: values)
        for question in SharedQuestion.all(key) where !question.sheetShown { question.early = values }
    }

    /// What asked is given up: its sheet goes, and others waiting for the same answer ask for themselves. A proxy's
    /// stays: pages wait on it.
    @MainActor static func end(_ own: AskingLoad) {
        own.end()
        SharedQuestion.takeAway(askedFor: own)
    }

    /// WebKit asks only about a proxy an extension set (BridgeProxy) whose extension gave no sign-in; the Mac's own
    /// proxies sign in with what System Settings keeps. Several loads asking at once get one sheet. Your saved
    /// passwords are for sites, so none are offered. With no window, the system's answer.
    @MainActor
    private static func askForProxy(_ challenge: URLAuthenticationChallenge, window: NSWindow?, store: WKWebsiteDataStore,
                                    page: WKWebView?) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let window else { return (.performDefaultHandling, nil) }
        let space = challenge.protectionSpace
        let key = proxyKey(space, store: store)
        // Each connection to the proxy asks again: what you gave holds until Zigzag quits, as in Chrome, unless the
        // proxy turns it down.
        if challenge.previousFailureCount == 0, let given = proxySignIns[key] { return (.useCredential, given) }
        proxySignIns[key] = nil
        let load = AskingLoad.current(on: page)
        let answer: SharedQuestion.Answer?
        if challenge.previousFailureCount == 0, let asking = SharedQuestion.asked(key, for: page) {
            answer = await asking.answer(for: page)
        } else {
            // Asked for every page, for a load of its own that's never over.
            let question = SharedQuestion(key, on: page, for: AskingLoad())
            answer = await ask(challenge, for: question, window: window, page: page, tag: key, offersYours: false, proxy: true)
            if case (.useCredential, let given?)? = answer { proxySignIns[key] = given }
            question.finish(answer)
        }
        if let answer { return answer }
        guard !load.isOver, PageDialogs.canAsk(on: page, in: window) else { return (.cancelAuthenticationChallenge, nil) }
        return await askForProxy(challenge, window: window, store: store, page: page)
    }

    /// Proxy sign-ins given this session, by `proxyKey`. Never written down.
    @MainActor private static var proxySignIns: [String: URLCredential] = [:]

    /// The sheet's tag for a proxy's sign-in, which tests answer it by.
    nonisolated static func proxyKey(_ space: URLProtectionSpace, store: WKWebsiteDataStore) -> String {
        "proxy|\(ObjectIdentifier(store).hashValue)|\(space.host):\(space.port)|\(space.realm ?? "")"
    }

    /// Only on its own site; never over a page with no site (an empty host). With no page, allowed.
    nonisolated static func mayAnswer(pageHost: String?, askingHost: String) -> Bool {
        guard let pageHost = pageHost?.lowercased() else { return true }
        guard !pageHost.isEmpty else { return false }
        return sameSite(pageHost, askingHost.lowercased())
    }

    nonisolated private static func sameSite(_ a: String, _ b: String) -> Bool {
        a == b || (PublicSuffix.registrableDomain(a) ?? a) == (PublicSuffix.registrableDomain(b) ?? b)
    }

    #if DEBUG
    /// For tests: answers in the extensions' place.
    @MainActor static var debugExtensions: (() async -> BridgeWebRequest.Answer)?
    #endif

    /// Extensions' onAuthRequired listeners, asked as Chrome asks them before its own dialog. After a wrong password
    /// they're asked once more, as in Chrome; after that only the sheet asks, so a wrong answer can't go round and round.
    @MainActor
    private static func askExtensions(_ challenge: URLAuthenticationChallenge, page: WKWebView?, tab: (any WKWebExtensionTab)?,
                                      late: BridgeWebRequest.LateAnswer? = nil) async -> BridgeWebRequest.Answer {
        #if DEBUG
        if let debugExtensions { return await debugExtensions() }
        #endif
        // The extensions of the profile the page is in: another profile's never hear of its sign-ins.
        guard challenge.previousFailureCount < 2, let page, let site = SiteChallenge(challenge, pageURL: page.url),
              let host = (page as? BrowserWebView)?.owner?.extensionHost ?? Profiles.shared.profile(of: page)?.extensions else { return .none }
        return await host.bridge.webRequest.askForSignIn(site, tab: tab, isPrivate: !page.configuration.websiteDataStore.isPersistent, late: late)
    }

    @MainActor
    /// `offersYours`: whether your saved passwords for the site are offered in the sheet.
    /// `proxy`: the proxy pages go through asks, not the site. Nil when nobody answered.
    private static func ask(_ challenge: URLAuthenticationChallenge, for question: SharedQuestion, window: NSWindow,
                            page: WKWebView?, tag: String, offersYours: Bool, proxy: Bool = false) async -> SharedQuestion.Answer? {
        let isPrivate = page?.configuration.websiteDataStore.isPersistent != true
        let asker = proxy ? "Proxy" : "Site"
        Diagnostics.note(challenge.previousFailureCount > 0 ? "\(asker) sign-in didn’t work" : "\(asker) asked to sign in", site: proxy ? nil : challenge.protectionSpace.host,
                         isPrivate: isPrivate)
        let message = challenge.previousFailureCount > 0 ? String(localized: "That name or password didn’t work. Try again.", comment: "Message in the sheet a site's HTTP sign-in asks with, after a wrong name or password.")
            : proxy ? String(localized: "The proxy pages go through needs a name and password.", comment: "Message in the sheet a proxy's sign-in asks with, for a proxy an extension set.")
            : String(localized: "This site needs a name and password.", comment: "Message in the sheet a site's HTTP sign-in asks with.")
        let unencrypted = proxy ? nil : unencryptedLine(challenge.protectionSpace)
        var fields: [PageDialogSheet.Field] = [.init(placeholder: String(localized: "Username", comment: "Placeholder of the name field in a site's HTTP sign-in sheet.")), .init(placeholder: String(localized: "Password", comment: "Placeholder of the password field in a site's HTTP sign-in sheet."), secure: true)]
        // Passwords you saved for the site: the one saved for this exact address comes filled in; others (several, or
        // saved for another part of the site) wait behind a quiet button. Filling asks for no Touch ID, as filling a
        // page's form doesn't. After a wrong password, nothing is filled in again by itself.
        let saved = offersYours ? await savedLogins(for: challenge.protectionSpace) : nil
        var prefilled: Credential?
        if let saved, challenge.previousFailureCount == 0, let login = Self.prefill(saved.logins, for: saved.origin),
           let values = await saved.fill(login) {
            fields[0].value = values[0]
            fields[1].value = values[1]
            prefilled = login
        }
        let offered = saved.flatMap { prefilled != nil && $0.logins.count == 1 ? nil : $0 }
        // The page, tab or window may have gone while extensions and saved passwords were asked: nothing to put a sheet on,
        // and a sheet on nothing would never be answered, leaving the site's next sign-in waiting on it.
        guard !question.load.isOver, PageDialogs.canAsk(on: page, in: window) else { return nil }
        // An extension or another page answered while saved passwords were read: no sheet.
        question.sheetShown = true
        if let early = question.early, early.count == 2 { return (.useCredential, URLCredential(user: early[0], password: early[1], persistence: .forSession)) }
        let host = proxy ? ProxyCheck.address(challenge.protectionSpace.host, port: challenge.protectionSpace.port) : challenge.protectionSpace.host
        let result = await PageDialogSheet.ask(in: window, title: String(localized: "Sign in to \(host)", comment: "Title of the sheet a site's HTTP sign-in asks with. The placeholder is the site's host name."), message: Words.sentences(message, unencrypted),
                                               fields: fields, confirmTitle: String(localized: "Sign In", comment: "Button in a site's HTTP sign-in sheet."), showsCancel: true, offersBlock: false, page: page,
                                               about: proxy ? .proxy : .load, savedLogins: offered, tag: tag)
        let values: [String]
        switch result {
        case .confirmed(let entered) where entered.count == 2:
            values = entered
            passOn(entered, about: tag)
        case .given(let given) where given.count == 2: values = given
        case .left: return nil
        default: return (.cancelAuthenticationChallenge, nil)
        }
        // Only once you've signed in with it is a saved login "used". Private windows leave no trace, not even that. The
        // sign-in doesn't wait for the Keychain.
        if let saved, !isPrivate { Task { await markUsed(saved.logins, signingInWith: values) } }
        return (.useCredential, URLCredential(user: values[0], password: values[1], persistence: .forSession))
    }

    /// As Safari says when a site's sign-in would go over plain http; nil when it goes securely.
    nonisolated static func unencryptedLine(_ space: URLProtectionSpace) -> String? {
        space.receivesCredentialSecurely ? nil
            : String(localized: "Your name and password will be sent unencrypted.", comment: "Second line of the message in the sheet a site's HTTP sign-in asks with, when the site isn't on https and Basic sign-in sends the password as it is.")
    }

    /// The login the sheet comes with filled in: the only one saved for this exact address. One saved for another part
    /// of the site waits behind Saved Passwords, for you to choose.
    nonisolated static func prefill(_ logins: [Credential], for origin: Origin) -> Credential? {
        let exact = logins.filter { $0.origin.isExact(for: origin) }
        return exact.count == 1 ? exact[0] : nil
    }

    @MainActor
    private static func markUsed(_ logins: [Credential], signingInWith values: [String]) async {
        for login in logins where login.username == values[0] {
            guard let password = try? await PasswordStore.shared.password(for: login.id), password.withUnsafeString({ String($0) == values[1] }) else { continue }
            try? await PasswordStore.shared.markUsed(login.id)
            return
        }
    }

    /// The logins saved for the site asking, as the menu that fills a page's form lists them: those saved for this
    /// exact address first, then other parts of the site, newest used first.
    @MainActor
    private static func savedLogins(for space: URLProtectionSpace) async -> PageDialogSheet.SavedLogins? {
        guard let origin = Origin(URL(string: "\(space.protocol ?? "https")://\(space.host):\(space.port)")),
              let all = try? await PasswordStore.shared.all() else { return nil }
        let logins = all.filter { $0.origin.fills(on: origin) }.sorted { a, b in
            let exactA = a.origin.isExact(for: origin), exactB = b.origin.isExact(for: origin)
            if exactA != exactB { return exactA }
            return (a.lastUsed ?? a.modified) > (b.lastUsed ?? b.modified)
        }
        guard !logins.isEmpty else { return nil }
        return PageDialogSheet.SavedLogins(logins: logins, origin: origin) { login in
            guard let password = try? await PasswordStore.shared.password(for: login.id) else { return nil }
            return [login.username, password.withUnsafeString { String($0) }]
        }
    }
}

/// Recognizes search engine results pages so results can fold their search into back history.
enum SearchFolding {
    private static let engines: [(host: String, path: String, param: String)] = [
        ("google.", "/search", "q"),
        ("bing.com", "/search", "q"),
        ("duckduckgo.com", "/", "q"),
        ("kagi.com", "/search", "q"),
        ("ecosia.org", "/search", "q"),
        ("search.yahoo.com", "/search", "p"),
        ("search.brave.com", "/search", "q"),
        ("perplexity.ai", "/search", "q"),
    ]

    static func isSearchResultsPage(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return false }
        return engines.contains { engine in
            host.contains(engine.host) && url.path().hasPrefix(engine.path) && items.contains { $0.name == engine.param && !($0.value ?? "").isEmpty }
        }
    }
}
