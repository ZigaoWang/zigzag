import AppKit
import Foundation
import WebKit

/// Runs the first matching rule: opens an app or URL, runs a script, or calls a JSON-RPC or XML-RPC service. Cookies
/// come from the tab's own store, so sign-ins carry over. Never builds a shell line, so `&`, `;` or `$()` in a URL
/// stays one argument.
@MainActor
enum DownloadHandoff {
    struct Request {
        var url: URL
        var referrer: URL?
        /// The asking page's site: keys the handoff question, and the only site whose cookies may go to its own
        /// target.
        var pageOrigin: String?
        var filename = ""
        /// False when `filename` is only a guess from the address.
        var filenameIsKnown = false
        var mime = ""
        var space = ""
        var dataStore: WKWebsiteDataStore?
        var isPrivate = false
        var window: NSWindow?
        /// The asking tab: keeps the page answer, and is "This Tab" for an Open URL rule opening in Zigzag.
        var tab: Tab?
        /// The asking page's, where there is no tab (a pop-up): an Open URL rule's Zigzag Mini opens in the same profile.
        var configuration: WKWebViewConfiguration?
        /// Place picked in the handoff card, for this handoff only. Only the separate question's Always saves one on
        /// the rule.
        var place: OpenInZigzag.Choice?
        /// A click may send this page's cookies to the target; a page-started download or navigation may not.
        var wasClicked = false
        /// False for pop-ups: no page store of their own and their window can sit behind the browser's, so they never
        /// ask. A kept page answer is still read.
        var mayAsk = true
        /// The private session it was asked in: once that has ended, no private window lists it.
        var privateSession = DownloadManager.shared.privateSession
    }

    enum Outcome: Equatable {
        /// The navigation, and any download WebKit made for it, is cancelled.
        case handedOff
        /// No rule matched, or an Open URL question was put off: carry on as normal.
        case noMatch
        /// Refused at the question: cancel without running the rule, and don't save the download.
        case cancelled
        case failed(String)
    }

    /// A download's name for a handoff: the one the server or WebKit gave, else a guess from the address.
    nonisolated static func name(for url: URL, given: String?) -> (filename: String, isKnown: Bool) {
        let given = given ?? ""
        let isKnown = !DownloadTokens.safeName(given.removingPercentEncoding ?? given).isEmpty
        return (DownloadTokens.filename(for: url, suggested: isKnown ? given : ""), isKnown)
    }

    /// Whether this handoff waits for Zigzag to save the file first. Never for a link, which has no file.
    static func defersToSavedFile(_ rule: DownloadRule, forDownload: Bool) -> Bool {
        forDownload && rule.handoffType == .file
    }

    /// A handoff's flight is feedback that it is under way, so it happens when the handoff is attempted, as a
    /// download's arc does — not when `perform` returns (#698).
    ///
    /// Only a handoff with no download of its own flies at the attempt. A File handoff downloads the file in Zigzag,
    /// so `DownloadManager.started` already flies for it, and a download a rule takes has had that same start; flying
    /// again would be a second arc for one handoff.
    nonisolated static func fliesAtAttempt(hasDownload: Bool) -> Bool { !hasDownload }

    /// A handoff that has no download to fly for it: the window its rule ran in shows it leaving for the Downloads
    /// button. Sent at the decision, before `perform`, so a slow or failed handoff still shows that it began.
    static let attempted = Signal<Request>()

    #if DEBUG
    /// For tests: every request a rule is run for.
    static var debugPerformed: ((Request) -> Void)?
    /// For tests, whose windows are never key: answers a request's question in place of the card. Nil leaves it to that.
    static var debugAnswer: ((Request) -> Decision?)?
    #endif

    /// The matching rule, if any. `appliesToLinks` is true for links, false for downloads.
    static func firstMatch(_ url: URL, appliesToLinks: Bool, filename: String = "", isPrivate: Bool = false, in profile: Profile?) -> DownloadRule? {
        guard isHandoffable(url) else { return nil }
        return DownloadRulesStore.shared.firstHandoffMatch(url: url, filename: filename, appliesToLinks: appliesToLinks,
                                                           isPrivate: isPrivate, in: profile)
    }

    /// Zigzag's own pages and the certificate warning's proceed link are never handed off; a catch-all rule could
    /// otherwise turn "Visit this site anyway" into an app launch.
    static func isHandoffable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == HistoryPage.scheme || scheme == CertificateExceptions.scheme || scheme == "zigzag-webapp" { return false }
        if ["about", "data", "blob", "javascript", "file"].contains(scheme) { return false }
        if scheme.hasSuffix("-extension") { return false }
        return true
    }

    /// Whether a new question would be seen: tab in front (or none named), window visible and key. Not needed for a
    /// kept page answer.
    static func questionCanShow(tabIsInFront: Bool?, windowIsVisible: Bool, windowIsKey: Bool) -> Bool {
        (tabIsInFront ?? true) && windowIsVisible && windowIsKey
    }

    /// The window a question for `request` would be seen in. None for a pop-up's page, which never asks, a background
    /// tab, a covered window or Zigzag in the background.
    private static func questionHost(for request: Request, tab: Tab?) -> PromptHost? {
        guard request.mayAsk,
              let host = tab.flatMap({ WindowManager.shared.promptHost(holding: $0) })
                ?? (request.window?.windowController as? PromptHost)
                ?? WindowManager.shared.promptHost(for: request.window)
                ?? WindowManager.shared.promptHost(for: NSApp?.keyWindow),
              questionCanShow(tabIsInFront: tab.map { host.promptShows($0) }, windowIsVisible: host.window?.isVisible == true,
                              windowIsKey: host.window?.isKeyWindow == true) else { return nil }
        return host
    }

    enum HandoffGate: Equatable { case handOff, browser, cancel }

    /// The answer, plus the place picked in the card (when offered). The place applies to this handoff only and is
    /// never saved on the rule.
    struct Decision {
        let gate: HandoffGate
        var place: OpenInZigzag.Choice? = nil
        /// Put off rather than answered: carries on, but the same download isn't offered to the rule again.
        var declined = false
    }

    /// Unknown or nil reads as the browser.
    static func gate(stored: String?) -> HandoffGate {
        switch stored {
        case "handOff": .handOff
        case "browser": .browser
        case "deny": .cancel
        default: .browser
        }
    }

    /// Like `gate`, but nil when there's no valid answer yet, meaning ask.
    private static func keptGate(_ stored: String?) -> HandoffGate? {
        switch stored {
        case "handOff": .handOff
        case "browser": .browser
        case "deny": .cancel
        default: nil
        }
    }

    /// Per rule, so two rules on one page keep their own answers.
    static func handoffKind(_ rule: DownloadRule) -> String { "handoff:\(rule.id.uuidString)" }

    /// This Tab first, since Hand Off uses the first entry without the dropdown being touched. The rule's own
    /// question and sheet use `Choice.destinations`' order, browser first.
    static let cardPlaces: [OpenInZigzag.Choice] = [.thisTab] + OpenInZigzag.Choice.destinations.filter { $0 != .thisTab }

    /// The source site, preferring the page or referrer over the destination.
    static func questionOrigin(for request: Request) -> String? {
        request.pageOrigin ?? SiteOrigin.of(request.referrer) ?? SiteOrigin.of(request.url)
    }

    /// The third duration: the rule by name, or "this rule". Saved on the rule, so it's exported and removed with it.
    static func alwaysFor(_ rule: DownloadRule) -> String {
        let name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty
            ? String(localized: "Always for this rule", comment: "Duration choice on a question a download rule asks: the answer is kept on the rule, for every site. The rule has no name.")
            : String(localized: "Always for “\(name)”", comment: "Duration choice on a question a download rule asks: the answer is kept on the rule, for every site. The placeholder is the rule's name.")
    }

    /// Asks where a handoff goes unless the page, site or rule already answered. Asked in the page's window; with no
    /// window, nothing is handed off. A link that starts a download asks once.
    static func decide(_ rule: DownloadRule, request: Request, tab: Tab? = nil, forDownload: Bool = false,
                       profile: UUID) async -> Decision {
        // Guards callers that pass a rule directly.
        guard !request.isPrivate || rule.runsInPrivateWindows else { return Decision(gate: .browser) }
        guard isHandoffable(request.url) else { return Decision(gate: .browser) }
        // Keyed by the page's site. A page with no site (file, data URL) asks every time rather than falling back to
        // the target's site; the target is only used to name the prompt.
        let pageOrigin = request.pageOrigin ?? SiteOrigin.of(request.referrer)
        let origin = pageOrigin ?? SiteOrigin.of(request.url)
        let kind = handoffKind(rule)
        let subject = PermissionSubject.handoff(rule.id)
        // An Open URL rule with no place yet asks for it: in the card below, or on its own once Hand Off is kept. That
        // question has to be seen too, except after a File handoff's download, which holds nothing up.
        let asksPlace = asksWhereToOpen(rule, request: request)
        func keeping(_ gate: HandoffGate) -> Decision {
            let hidden = gate == .handOff && asksPlace
                && (defersToSavedFile(rule, forDownload: forDownload) ? !request.mayAsk : questionHost(for: request, tab: tab) == nil)
            return Decision(gate: hidden ? .browser : gate)
        }
        // The page's answer holds even in a background tab.
        if let pageOrigin, let tab, let kept = tab.permissionAnswers.action(key: pageOrigin, kind: kind),
           let answered = keptGate(kept) {
            return keeping(answered)
        }
        // The site's kept answer doesn't apply in a private window.
        if !request.isPrivate, let pageOrigin, let kept = SitePermissions.action(subject, origin: pageOrigin, profile: profile),
           let answered = keptGate(kept) {
            return keeping(answered)
        }
        // The rule's own answer applies in private windows that allow the rule.
        if let kept = rule.handoffAnswer, let answered = keptGate(kept) { return keeping(answered) }
        #if DEBUG
        if request.mayAsk, let answer = debugAnswer?(request) { return answer }
        #endif
        // Only ask where it can be seen. Otherwise carry on as if no rule matched.
        guard let controller = questionHost(for: request, tab: tab) else { return Decision(gate: .browser) }
        // This time, the site (when there is one), then the rule. A private window can't keep a site answer, so only
        // the rule's is offered there.
        let siteMayKeep = !request.isPrivate && !controller.promptIsPrivate && pageOrigin != nil
        var durations = [String(localized: "This time", comment: "Duration choice on a site's permission question: the answer holds for this page only.")]
        if siteMayKeep {
            durations.append(String(localized: "Always on this site", comment: "Duration choice on a site's permission question: the answer is remembered for this site."))
        }
        durations.append(alwaysFor(rule))
        let ruleScope = durations.count - 1
        let answer = await PermissionPrompt.ask(
            host: SitePermissions.askerName(origin), origin: origin, answerKey: pageOrigin, what: rule.name, symbol: "arrow.up.forward.app",
            in: controller, tab: tab,
            title: String(localized: "Hand Off \(rule.name)", comment: "A page's question before a download rule handles a link or download. The placeholder is the rule's name."),
            actions: [
                .deny,
                .alternate("browser", forDownload
                    ? String(localized: "Save in Zigzag", comment: "Button that saves a download in Zigzag instead of running a download rule.")
                    : String(localized: "Open in Browser", comment: "Button that lets a link stay in the browser instead of running a download rule.")),
                PermissionAction(id: "handOff", title: String(localized: "Hand Off", comment: "Button that runs the named download rule for a link or download."), isDeny: false, isProminent: true)
            ],
            chooser: asksPlace ? cardPlaces.map { .alternate($0.rawValue, $0.title) } : [],
            durations: durations,
            canRemember: false,
            answered: {
                // May have been answered while another question was up.
                if let pageOrigin, let tab, let kept = tab.permissionAnswers.action(key: pageOrigin, kind: kind),
                   keptGate(kept) != nil {
                    return PermissionAnswer(action: kept, remember: false)
                }
                if siteMayKeep, let pageOrigin, let kept = SitePermissions.action(subject, origin: pageOrigin, profile: profile),
                   keptGate(kept) != nil {
                    return PermissionAnswer(action: kept, remember: true, scopeIndex: 1)
                }
                if let kept = rule.handoffAnswer, keptGate(kept) != nil {
                    return PermissionAnswer(action: kept, remember: true, scopeIndex: ruleScope)
                }
                return nil
            })
        guard let answer else { return Decision(gate: .browser, declined: true) }
        // Your answer, so what opens is yours too, even while an AI app works in the page.
        if let page = tab?.webView { PageInput.notePress(in: page) }
        let action: String
        switch answer.action {
        case "handOff": action = "handOff"
        case "browser": action = "browser"
        default: action = "deny"
        }
        if answer.scopeIndex == ruleScope {
            var remembered = DownloadRulesStore.shared.rules.first { $0.id == rule.id } ?? rule
            remembered.handoffAnswer = action
            DownloadRulesStore.shared.update(remembered)
        } else if answer.scopeIndex == 1, siteMayKeep, let pageOrigin, !request.isPrivate {
            SitePermissions.remember(action, subject: subject, origin: pageOrigin, profile: profile)
        } else if let pageOrigin, let tab {
            tab.permissionAnswers.note(action, key: pageOrigin, kind: kind)
        }
        let place = action == "handOff" && asksPlace ? answer.choice.flatMap(OpenInZigzag.Choice.init(rawValue:)) : nil
        return Decision(gate: gate(stored: action), place: place)
    }

    /// Only for an Open URL rule with no place and a web target; other schemes (mpv://, magnet) go to their app.
    private static func asksWhereToOpen(_ rule: DownloadRule, request: Request) -> Bool {
        guard rule.action.kind == .openURL, rule.action.openIn == .ask else { return false }
        let values = HandoffValues(link: request.url, referrer: request.referrer, filename: request.filename,
                                   filenameIsKnown: request.filenameIsKnown, mime: request.mime, space: request.space)
        let text = DownloadTokens.expand(rule.action.urlTemplate, with: values, secret: "", query: true)
        guard let url = URL(string: text) else { return false }
        return OpenInZigzag.handles(url)
    }

    /// Cookies may go only to the page's own site or to a link you clicked.
    static func maySendCookies(_ request: Request) -> Bool {
        request.wasClicked || (request.pageOrigin != nil && SiteOrigin.of(request.url) == request.pageOrigin)
    }

    /// Whether an endpoint is local. Cookies never go to a remote host, so a remote seedbox gets no site sign-in.
    static func serviceIsOnThisMac(_ endpoint: String) -> Bool {
        guard let url = URL(string: endpoint) else { return false }
        return Loopback.isLoopback(url)
    }

    /// Scripts and apps run locally; RPC services must be local; Open URL may carry cookies only to a custom scheme
    /// or a local http(s) address. A page that triggers a rule can't send cookies off the Mac.
    static func targetIsOnThisMac(_ action: DownloadRuleAction, values: HandoffValues) -> Bool {
        switch action.kind {
        case .openApp, .runScript:
            return true
        case .jsonRPC:
            return serviceIsOnThisMac(action.rpcEndpoint)
        case .openURL:
            let text = DownloadTokens.expand(action.urlTemplate, with: values, query: true)
            guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return false }
            return (scheme != "http" && scheme != "https") || serviceIsOnThisMac(text)
        case .saveToFolder, .openFile:
            // Destinations never carry cookies.
            return false
        }
    }

    /// Cookies are read only when the action uses them; temporary files are removed afterwards. `file` is the saved
    /// download for a File handoff, nil for a link or a URL handoff.
    ///
    /// `hasDownload` says a download of this same attempt has already flown to the Downloads button (`started`), so
    /// the handoff must not fly again. A link handed off has no download, and flies as it is attempted (#698).
    @discardableResult
    static func perform(_ rule: DownloadRule, request: Request, file: URL? = nil, hasDownload: Bool = false) async -> Outcome {
        // The decision is made and the attempt begins now: show it leaving before the work, which may take a while
        // or fail. Only for a handoff with no download of its own to have flown for it.
        if fliesAtAttempt(hasDownload: hasDownload) { attempted.send(request) }
        #if DEBUG
        debugPerformed?(request)
        #endif
        var values = HandoffValues(link: request.url, file: file, referrer: request.referrer, filename: request.filename,
                                   filenameIsKnown: request.filenameIsKnown, mime: request.mime, space: request.space)
        // The file's real name may have gained a number to avoid another download.
        if let file { values.filename = file.lastPathComponent }
        let secret = rule.action.kind == .jsonRPC ? (HandoffSecrets.secret(for: rule.id) ?? "") : ""
        var cookieFile: URL?
        let cookiesMayLeave = maySendCookies(request) && targetIsOnThisMac(rule.action, values: values)
        if rule.needsCookies {
            // A rule using the cookie file always gets one, empty when cookies can't be sent, so it still runs.
            let cookies = cookiesMayLeave ? await cookies(from: request.dataStore, for: request.url) : []
            values.cookieHeader = HandoffCookies.header(cookies)
            if rule.usesCookieFile, let file = try? HandoffCookies.writeFile(cookies) {
                values.cookieFile = file.path
                cookieFile = file
            }
        }
        let outcome: Outcome
        switch rule.action.kind {
        case .runScript:
            outcome = runScript(rule.action, values: values, secret: secret, request: request, rule: rule)
            // A running script keeps the file until it exits.
            if outcome != .handedOff, let cookieFile { HandoffCookies.removeFile(cookieFile) }
        case .openApp:
            outcome = await openApp(rule.action, values: values, secret: secret)
            if let cookieFile { removeWhenTheOtherAppHasRead(cookieFile) }
        case .openURL:
            outcome = await openURL(rule.action, values: values, secret: secret, request: request, rule: rule)
            if let cookieFile { removeWhenTheOtherAppHasRead(cookieFile) }
        case .jsonRPC:
            outcome = await callService(rule.action, values: values, secret: secret, ruleID: rule.id)
            if let cookieFile { HandoffCookies.removeFile(cookieFile) }
        case .saveToFolder, .openFile:
            // Destinations are applied when the download is made and never cancel it.
            outcome = .noMatch
        }
        // Failures show their own message.
        if outcome == .handedOff { announce(rule, request: request, values: values, secret: secret) }
        return outcome
    }

    /// Announces in the window holding the tab, so a background tab's rule says so there. Only for handoffs that
    /// leave Zigzag, once per session (see `HandoffNotice.takeLine`).
    private static func announce(_ rule: DownloadRule, request: Request, values: HandoffValues, secret: String) {
        let choice = opening(rule, at: request.place)
        guard let host = handoffHost(for: request),
              let line = HandoffNotice.takeLine(for: rule, elsewhere: elsewhere(of: rule.action, at: choice, values: values, secret: secret),
                                                file: values.file != nil)
        else { return }
        host.promptToast(line, symbol: rule.action.kind.symbol, duration: 4)
    }

    /// What a successful handoff did, in `HandoffNotice`'s words, for the downloads panel's row.
    static func noticeLine(_ rule: DownloadRule, request: Request, file: URL?) -> String? {
        var values = HandoffValues(link: request.url, file: file, referrer: request.referrer, filename: request.filename,
                                   filenameIsKnown: request.filenameIsKnown, mime: request.mime, space: request.space)
        if let file { values.filename = file.lastPathComponent }
        let secret = rule.action.kind == .jsonRPC ? (HandoffSecrets.secret(for: rule.id) ?? "") : ""
        let choice = opening(rule, at: request.place)
        return HandoffNotice.line(for: rule, elsewhere: elsewhere(of: rule.action, at: choice, values: values, secret: secret),
                                  file: values.file != nil)
    }

    /// A rule failed: shown over the page and logged without the link, cookies or secret.
    static func report(_ outcome: Outcome, rule: DownloadRule?, request: Request) {
        report(outcome, rule: rule, url: request.url, isPrivate: request.isPrivate, window: request.window)
    }

    /// For a failure that arrives after the tab moved on (a script exiting non-zero).
    static func report(_ outcome: Outcome, rule: DownloadRule?, url: URL, isPrivate: Bool, window: NSWindow? = nil) {
        guard case .failed(let reason) = outcome else { return }
        Diagnostics.note("Handoff failed", site: url.host(), "\(rule?.name ?? "Rule"): \(reason)", isPrivate: isPrivate)
        guard let controller = WindowManager.shared.controller(for: window) ?? WindowManager.shared.keyController else { return }
        Toast.show(String(localized: "Couldn’t hand off: \(reason)", comment: "Toast when a download rule's action fails for a link or a download. The placeholder is the reason, a few words."),
                   symbol: "exclamationmark.triangle", duration: 4, in: controller)
    }

    /// Where a handoff went when Zigzag shows nothing for it: an app or a service. Nil for tabs, Mini, script cards
    /// and downloads.
    private static func elsewhere(of action: DownloadRuleAction, at choice: OpenInZigzag.Choice,
                                  values: HandoffValues, secret: String) -> HandoffNotice.Elsewhere? {
        switch action.kind {
        case .openApp:
            return .app(action.summary)
        case .jsonRPC:
            return .service(action.summary)
        case .openURL:
            // Non-web addresses open in their app; web addresses are announced only when sent to another browser.
            guard let url = URL(string: DownloadTokens.expand(action.urlTemplate, with: values, secret: secret, query: true)),
                  let scheme = url.scheme else { return nil }
            if !OpenInZigzag.handles(url) { return .app(ExternalLinks.appName(forScheme: scheme)) }
            // If Zigzag is the default browser, the link opens in a tab here.
            guard choice == .defaultBrowser, !DefaultBrowser.isDefault else { return nil }
            return .app(ExternalLinks.appName(forScheme: "https"))
        case .runScript, .saveToFolder, .openFile:
            return nil
        }
    }

    /// An app given a `{cookies}` path may read it after open returns, so the owner-only temp file stays a few
    /// minutes.
    private static func removeWhenTheOtherAppHasRead(_ file: URL) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(300))
            HandoffCookies.removeFile(file)
        }
    }

    // MARK: Cookies

    /// From the tab's own store, never another profile's.
    static func cookies(from store: WKWebsiteDataStore?, for url: URL) async -> [HandoffCookie] {
        guard let store else { return [] }
        let all: [HandoffCookie] = await withCheckedContinuation { continuation in
            store.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies.map(HandoffCookie.init))
            }
        }
        return HandoffCookies.matching(all, for: url)
    }

    // MARK: Actions

    /// An app gets the saved file for a File handoff, and the address otherwise.
    static func appTarget(_ values: HandoffValues) -> URL { values.file ?? values.link }

    private static func openApp(_ action: DownloadRuleAction, values: HandoffValues, secret: String) async -> Outcome {
        // Literal: a link can fill an argument but never pick the program.
        let path = (action.appPath as NSString).expandingTildeInPath
        let app = URL(fileURLWithPath: path, isDirectory: true)
        guard FileManager.default.fileExists(atPath: app.path) else {
            return .failed(String(localized: "The app is no longer there.", comment: "Why a download rule failed: the app it was told to open is gone."))
        }
        let configuration = NSWorkspace.OpenConfiguration()
        let error: Error? = await withCheckedContinuation { continuation in
            NSWorkspace.shared.open([appTarget(values)], withApplicationAt: app, configuration: configuration) { _, error in
                continuation.resume(returning: error)
            }
        }
        if let error { return .failed(error.localizedDescription) }
        return .handedOff
    }

    /// Web addresses open where the rule says; a rule with no place asks in the card, or in the separate question
    /// when there was no card. Only the separate question's Always saves a place. Other schemes (mpv://, magnet,
    /// mailto) go to their handler.
    private static func openURL(_ action: DownloadRuleAction, values: HandoffValues, secret: String,
                                request: Request, rule: DownloadRule) async -> Outcome {
        let text = DownloadTokens.expand(action.urlTemplate, with: values, secret: secret, query: true)
        guard let url = URL(string: text), url.scheme != nil else {
            return .failed(String(localized: "The URL isn’t valid.", comment: "Why a download rule failed: the URL it was told to open can't be made."))
        }
        guard OpenInZigzag.handles(url) else { return openWithTheSystem(url) }
        // The card's place is never saved, so the rule asks again next time.
        var choice = opening(rule, at: request.place)
        if choice == .ask { choice = await askWhereToOpen(rule: rule, request: request) ?? .ask }
        switch choice {
        case .defaultBrowser:
            return openWithTheSystem(url)
        case .thisTab, .newTab, .mini:
            // Put off or nowhere to show: carry on as if no rule matched.
            guard let place = choice.place, let host = WindowManager.shared.promptHost(for: request.window),
                  OpenInZigzag.open(url, at: place, from: request.tab, in: host, configuration: request.configuration) else { return .noMatch }
            return .handedOff
        case .ask:
            return .noMatch
        }
    }

    /// The card's place for this time, else the rule's. Never saved from the card; the rule's place comes from its
    /// sheet or the separate question's Always.
    static func opening(_ rule: DownloadRule, at cardPlace: OpenInZigzag.Choice?) -> OpenInZigzag.Choice {
        cardPlace ?? rule.action.openIn
    }

    /// Always saves the picked place; Once leaves the rule asking. Nil means save nothing.
    static func ruleToKeep(_ rule: DownloadRule, choice: OpenInZigzag.Choice, always: Bool) -> DownloadRule? {
        guard always else { return nil }
        var kept = rule
        kept.action.openIn = choice
        return kept
    }

    /// Hands a non-Zigzag address to its system handler.
    private static func openWithTheSystem(_ url: URL) -> Outcome {
        NSWorkspace.shared.open(url) ? .handedOff
            : .failed(String(localized: "No app opens that URL.", comment: "Why a download rule failed: nothing on this Mac handles the URL's scheme."))
    }

    /// Asks where this rule's web addresses open. The dropdown picks a place; Once or Always says whether it's saved
    /// on the rule.
    private static func askWhereToOpen(rule: DownloadRule, request: Request) async -> OpenInZigzag.Choice? {
        guard let host = WindowManager.shared.promptHost(for: request.window) else { return nil }
        // Named by site, like other questions, and dismissed when you leave that site.
        let origin = SiteOrigin.of(request.referrer) ?? SiteOrigin.of(request.url)
        let answer = await PermissionPrompt.ask(
            host: SitePermissions.askerName(origin), origin: origin,
            what: "", // `title` words the question; `what` is only ever its fallback's wording.
            symbol: "macwindow.badge.plus", in: host, tab: request.tab,
            title: String(localized: "Where should this open", comment: "A download rule's question the first time an Open URL rule fires on a web address: which place to open it in. The card adds the question mark."),
            actions: [.alternate("once", String(localized: "Once", comment: "Button on a download rule's question: open it where the dropdown says this one time, and ask again next time.")),
                      .alternate("always", String(localized: "Always", comment: "Button on a download rule's question: open it where the dropdown says, and keep that on the rule, which never asks again."))],
            chooser: OpenInZigzag.Choice.destinations.map { .alternate($0.rawValue, $0.title) },
            canRemember: false)
        guard let answer, let choice = OpenInZigzag.Choice(rawValue: answer.choice ?? "") else { return nil }
        if let page = request.tab?.webView { PageInput.notePress(in: page) }
        // Re-read the rule: its question may have just saved an answer.
        let current = DownloadRulesStore.shared.rules.first { $0.id == rule.id } ?? rule
        if let kept = ruleToKeep(current, choice: choice, always: answer.action != "once") {
            DownloadRulesStore.shared.update(kept)
        }
        return choice
    }

    /// Every token is its own argument or environment value. `.sh` files run via `/bin/sh`, anything else must be
    /// executable. Never `/bin/sh -c` or a joined command line.
    private static func runScript(_ action: DownloadRuleAction, values: HandoffValues, secret: String,
                                  request: Request, rule: DownloadRule?) -> Outcome {
        // A bare name is in the scripts folder; a path is used as is. Literal, so a link can't pick the script.
        let path = Paths.script(named: action.scriptPath).path
        guard FileManager.default.fileExists(atPath: path) else {
            return .failed(String(localized: "The script is no longer there.", comment: "Why a download rule failed: the script it was told to run is gone."))
        }
        let process = Process()
        if path.lowercased().hasSuffix(".sh") {
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [path] + action.arguments.map { DownloadTokens.expand($0, with: values, secret: secret) }
        } else {
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = action.arguments.map { DownloadTokens.expand($0, with: values, secret: secret) }
        }
        var environment = ProcessInfo.processInfo.environment
        // Apps launched from Finder get a bare `PATH`, so prepend Homebrew and /usr/local/bin for tools like
        // `yt-dlp`.
        let inherited = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + inherited
        environment["ZIGZAG_LINK"] = values.link.absoluteString
        if let file = values.file {
            environment["ZIGZAG_FILE"] = file.path
            environment["ZIGZAG_FILE_URL"] = file.absoluteString
        }
        environment["ZIGZAG_REFERRER"] = values.referrer?.absoluteString ?? ""
        environment["ZIGZAG_FILENAME"] = values.filename
        environment["ZIGZAG_MIME"] = values.mime
        environment["ZIGZAG_SPACE"] = values.space
        if !values.cookieFile.isEmpty { environment["ZIGZAG_COOKIES"] = values.cookieFile }
        if !values.cookieHeader.isEmpty { environment["ZIGZAG_COOKIE_HEADER"] = values.cookieHeader }
        if !secret.isEmpty { environment["ZIGZAG_SECRET"] = secret }
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let cookieFile = values.cookieFile
        let link = values.link
        let isPrivate = request.isPrivate
        // Card over the page in the tab's window. Quick runs skip "running" and show only the result.
        let script = ScriptNotice(script: (path as NSString).lastPathComponent, state: .running)
        let card = handoffHost(for: request).map { NoticeCard.show(script, tab: request.tab, in: $0) }
        let ended: @Sendable (Int32, String) -> Void = { status, said in
            Task { @MainActor in
                // Falls back to the notice below if the card is gone, so failures are never silent.
                let ended: ScriptNotice.State = status == 0 ? .ran : .failed(said)
                let onCard = card?.say(ScriptNotice(script: script.script, state: ended)) == true
                guard status != 0 else { return }
                let reason = said.isEmpty
                    ? String(localized: "The script exited with status \(status).", comment: "Why a download rule failed: the script finished with an error code. The placeholder is a number, like 1.")
                    : String(localized: "The script failed: \(said)", comment: "Why a download rule failed: the script exited with an error code and printed this. The placeholder is the script's own last line of error text.")
                // Still logged, as every failed handoff is.
                if onCard {
                    Diagnostics.note("Handoff failed", site: link.host(), "\(rule?.name ?? "Rule"): \(reason)", isPrivate: isPrivate)
                } else {
                    report(.failed(reason), rule: rule, url: link, isPrivate: isPrivate)
                }
            }
        }
        do {
            try RuleScript.run(process, ended: ended) {
                if !cookieFile.isEmpty { HandoffCookies.removeFile(URL(fileURLWithPath: cookieFile)) }
            }
        } catch {
            // Never started, so nothing would end its card.
            card?.putAway()
            return .failed(error.localizedDescription)
        }
        return .handedOff
    }

    /// The window holding the handed tab, else the request's window.
    private static func handoffHost(for request: Request) -> PromptHost? {
        if let tab = request.tab, let host = WindowManager.shared.promptHost(holding: tab) { return host }
        return WindowManager.shared.promptHost(for: request.window)
    }

    // MARK: JSON-RPC and XML-RPC

    private static func callService(_ action: DownloadRuleAction, values: HandoffValues, secret: String,
                                    ruleID: UUID) async -> Outcome {
        // Endpoint and method are literal; a page fills parameters only.
        guard let endpoint = URL(string: action.rpcEndpoint) else {
            return .failed(String(localized: "The service’s address isn’t valid.", comment: "Why a download rule failed: the JSON-RPC endpoint can't be made into a URL."))
        }
        let method = action.rpcMethod
        // Up to 16 MB, read off the main thread. A rule that sends the file but has none says so rather than send
        // nothing, which the service would refuse with something far less clear.
        let template = action.rpcParameters
        let fileRaw = await Task.detached { Self.fileRaw(for: template, values: values) }.value
        if let problem = fileRaw?.problem { return .failed(message(for: problem)) }
        guard let parameters = parameters(action.rpcParameters, values: values, secret: secret, fileRaw: fileRaw) else {
            return .failed(String(localized: "The parameters aren’t valid JSON.", comment: "Why a download rule failed: the JSON-RPC parameters don't parse."))
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        // An endpoint that used to carry `user:pass@` sends it as a header now, out of the rules file.
        if let authorization = HandoffSecrets.endpointAuthorization(for: ruleID, endpoint: action.rpcEndpoint) {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        }
        if action.rpcStyle == .xmlrpc {
            request.setValue("text/xml", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(xmlRPC(method: method, parameters: parameters).utf8)
        } else {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let ready = jsonReady(parameters) as? [Any] ?? parameters
            var call: [String: Any] = ["jsonrpc": "2.0", "id": "zigzag", "method": method,
                                       "params": jsonParameters(ready, method: method, secret: secret)]
            if call["params"] == nil { call["params"] = [] }
            guard let body = try? JSONSerialization.data(withJSONObject: call) else {
                return .failed(String(localized: "The request couldn’t be built.", comment: "Why a download rule failed: its JSON-RPC body can't be made."))
            }
            request.httpBody = body
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return .failed(String(localized: "The service answered \(http.statusCode).", comment: "Why a download rule failed: the service's HTTP status. The placeholder is a number, like 401."))
            }
            if let message = serviceError(in: data, style: action.rpcStyle) { return .failed(message) }
            return .handedOff
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The saved file's bytes, read once and only when the parameters use `{file_raw}`.
    nonisolated static func fileRaw(for template: String, values: HandoffValues) -> FileRaw? {
        template.contains("{file_raw}") ? FileRaw(values.file) : nil
    }

    /// What to tell someone whose rule asked for bytes it doesn't have.
    private static func message(for problem: FileRaw.Problem) -> String {
        switch problem {
        case .noFile:
            String(localized: "This rule sends the file itself, but there was no file to send. Set Hand off to File, and let the download finish first.",
                   comment: "Why a download rule failed: its parameters use {file_raw}, which needs the saved file, but no file was handed off.")
        case .tooLarge(let size):
            String(localized: "This file is too large to send that way (\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))).",
                   comment: "Why a download rule failed: the file is bigger than a rule can send as {file_raw}. The placeholder is a size, like 40 MB.")
        case .unreadable:
            String(localized: "The saved file couldn’t be read.", comment: "Why a download rule failed: its {file_raw} couldn't be read from disk.")
        }
    }

    /// Parameters with every `FileRaw` as text, for a body that has no binary type of its own.
    static func jsonReady(_ node: Any) -> Any {
        if let raw = node as? FileRaw { return raw.base64 ?? "" }
        if let list = node as? [Any] { return list.map(jsonReady) }
        if let map = node as? [String: Any] { return map.mapValues(jsonReady) }
        return node
    }

    /// The rule's JSON, parsed first and then filled in string by string, so no value has to be escaped for the body
    /// and `{file_raw}` on its own stays `FileRaw`. `fileRaw` is read here when not given.
    static func parameters(_ template: String, values: HandoffValues, secret: String, fileRaw: FileRaw? = nil) -> [Any]? {
        guard let parsed = try? JSONSerialization.jsonObject(with: Data(template.utf8)) else { return nil }
        let raw = fileRaw ?? self.fileRaw(for: template, values: values)
        return filled(parsed, values: values, secret: secret, fileRaw: raw, isPositional: true) as? [Any]
    }

    /// Leaves out a member or item that is one token with no value, except in the outermost list, read by place.
    private static func filled(_ node: Any, values: HandoffValues, secret: String, fileRaw: FileRaw?,
                               isPositional: Bool = false) -> Any {
        func isLeftOut(_ node: Any) -> Bool {
            guard !isPositional, let text = node as? String else { return false }
            return DownloadTokens.leavesOut(text, with: values, secret: secret, fileRaw: fileRaw)
        }
        if let text = node as? String {
            return DownloadTokens.substitute(text, with: values, secret: secret, fileRaw: fileRaw)
        }
        if let list = node as? [Any] {
            return list.filter { !isLeftOut($0) }.map { filled($0, values: values, secret: secret, fileRaw: fileRaw) }
        }
        if let map = node as? [String: Any] {
            return map.filter { !isLeftOut($0.value) }.mapValues { filled($0, values: values, secret: secret, fileRaw: fileRaw) }
        }
        return node
    }

    /// What a rule would send for a typed test address, whose name is only a guess: a service's parameters as built.
    static func preview(of rule: DownloadRule, testing url: URL, file: URL? = nil) -> String {
        guard let template = rule.action.textFields.first else { return "" }
        let values = HandoffValues(link: url, file: file, filename: DownloadTokens.filename(for: url, suggested: ""),
                                   filenameIsKnown: false, space: "")
        // An empty `FileRaw`, so a preview never reads a file.
        if rule.action.kind == .jsonRPC,
           let sent = parameters(template, values: values, secret: "", fileRaw: FileRaw(nil)),
           let data = try? JSONSerialization.data(withJSONObject: jsonReady(sent), options: [.sortedKeys, .withoutEscapingSlashes]) {
            return String(decoding: data, as: UTF8.self)
        }
        return DownloadTokens.expand(template, with: values)
    }

    /// aria2 and rTorrent want the token first; added only when a secret is kept and the template hasn't placed it.

    static func jsonParameters(_ parameters: [Any], method: String, secret: String) -> [Any] {
        guard !secret.isEmpty, method.hasPrefix("aria2.") || method.hasPrefix("system.") || method.hasPrefix("torrent.") else { return parameters }
        if let first = parameters.first as? String, first.hasPrefix("token:") { return parameters }
        return ["token:\(secret)"] + parameters
    }

    static func xmlRPC(method: String, parameters: [Any]) -> String {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&apos;")
        }
        let params = parameters.map { parameter -> String in
            let value: String
            // JSONSerialization returns booleans as NSNumber too; send them as <boolean>, not <int>1.
            if let raw = parameter as? FileRaw {
                // rTorrent reads these as the XML-RPC binary type; as a string it would be a path it can't open.
                value = "<base64>\(raw.base64 ?? "")</base64>"
            } else if let number = parameter as? NSNumber {
                value = CFGetTypeID(number) == CFBooleanGetTypeID()
                    ? "<boolean>\(number.boolValue ? 1 : 0)</boolean>"
                    : "<int>\(number.intValue)</int>"
            } else { value = "<string>\(escape(String(describing: parameter)))</string>" }
            return "<param><value>\(value)</value></param>"
        }.joined()
        return "<?xml version=\"1.0\"?><methodCall><methodName>\(escape(method))</methodName><params>\(params)</params></methodCall>"
    }

    /// The service's own error message, if any.
    static func serviceError(in data: Data, style: DownloadRuleAction.RPCStyle) -> String? {
        if style == .xmlrpc {
            let text = String(decoding: data, as: UTF8.self)
            guard let range = text.range(of: "<name>faultString</name>") else { return nil }
            let rest = text[range.upperBound...]
            guard let start = rest.range(of: "<string>"), let end = rest.range(of: "</string>", range: start.upperBound..<rest.endIndex) else { return nil }
            return String(rest[start.upperBound..<end.lowerBound])
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] as? [String: Any] else { return nil }
        return error["message"] as? String
    }
}

/// One handoff per address at a time: asked again while the first is under way, it gives the first's answer.
@MainActor
final class HandoffsUnderWay {
    private var waiting: [String: [CheckedContinuation<Bool, Never>]] = [:]

    /// How many wait for a handoff under way.
    var waiterCount: Int { waiting.values.reduce(0) { $0 + $1.count } }

    /// `savesOnce`: when no one takes it, only the last click goes on to save the file, and the others count as taken.
    /// WebKit may have dropped the earlier ones.
    func once(_ url: URL, asLink: Bool, savesOnce: Bool = false, _ handOff: () async -> Bool) async -> Bool {
        let key = (asLink ? "link " : "download ") + url.absoluteString
        if waiting[key] != nil {
            return await withCheckedContinuation { waiting[key]?.append($0) }
        }
        waiting[key] = []
        let took = await handOff()
        var waiters = waiting.removeValue(forKey: key) ?? []
        let last = waiters.popLast()
        for waiter in waiters { waiter.resume(returning: took || savesOnce) }
        last?.resume(returning: took)
        return took || savesOnce && last != nil
    }
}

/// Runs a rule's script and listens to what it writes as errors.
nonisolated enum RuleScript {
    /// `ended`: once, as the script itself exits, with its status and the last line of its errors, whatever it left
    /// running. `closed`: once that's done too, or let go of the script's errors: what it was lent can go. Gives back
    /// where the errors are read, for tests.
    @discardableResult
    static func run(_ process: Process, ended: @escaping @Sendable (Int32, String) -> Void, closed: @escaping @Sendable () -> Void) throws -> FileHandle {
        let pipe = Pipe(), errors = ScriptErrors()
        // `written` until its errors are let go of; `all` until it has ended too.
        let written = DispatchGroup(), all = DispatchGroup()
        written.enter()
        all.enter()
        all.enter()
        let letGo: @Sendable () -> Void = {
            guard errors.close() else { return }
            written.leave()
            all.leave()
        }
        let reading = pipe.fileHandleForReading
        reading.readabilityHandler = { handle in
            let data = handle.availableData
            // Closed: stop listening. Left in place, the handler fires again at once, forever, and keeps a core busy.
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                letGo()
                return
            }
            errors.append(data)
        }
        process.standardError = pipe
        process.terminationHandler = { finished in
            // Its last words may still be on their way; a player it started may hold them open for hours.
            _ = written.wait(timeout: .now() + 0.5)
            ended(finished.terminationStatus, errors.text)
            all.leave()
        }
        do { try process.run() } catch {
            reading.readabilityHandler = nil
            process.terminationHandler = nil
            letGo()
            all.leave()
            throw error
        }
        // Read until then, so what's still running never writes to a closed pipe.
        all.notify(queue: .global(qos: .utility)) {
            withExtendedLifetime(pipe) { closed() }
        }
        return reading
    }
}

/// Tail of a script's stderr for its failure message. Locked: written on a background queue, read on main.
fileprivate nonisolated final class ScriptErrors: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var isClosed = false
    private let limit = 2_000

    /// True the first time only.
    func close() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        defer { isClosed = true }
        return !isClosed
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
        if data.count > limit { data = Data(data.suffix(limit)) }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        let last = String(decoding: data, as: UTF8.self)
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
        return last.map { String($0.prefix(300)) } ?? ""
    }
}
