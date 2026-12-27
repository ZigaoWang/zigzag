import NaturalLanguage
import Network
import WebKit

/// Zigzag's own page in place of one that didn't load: what happened in plain words, the site's name on its own line,
/// then what you can do about it, on the page's own card with no picture. The error itself waits under Details for
/// whoever needs it. Try Again (Return) loads the real address again.
enum ErrorPage {
    /// A page whose process stopped twice in a row.
    static let crashDomain = "ZigzagPageStopped"
    /// A page a form led to, whose form you chose not to send again.
    static let formDomain = "ZigzagFormNotSent"

    /// The kinds of problem, each with its own drawing, words and actions.
    enum Kind: CaseIterable {
        case offline, notFound, refused, timedOut, secureFailed, certificate, clientCertificate, redirects, broken
        case badAddress, port, blocked, filtered, missingFile, unreadableFile, unavailable, extensionGone, stopped, other
        /// A proxy on this Mac, or an extension's, couldn't reach the site (`ProxyCheck.Route`).
        case proxy
        /// The proxy pages go through wants a name and password it wasn't given.
        case proxySignIn
        /// A page a form led to, and the form wasn't sent again.
        case formNotSent
        /// The server, or something on the way, ended the connection without an answer. The Mac may well be online.
        case dropped
    }

    /// What the page's buttons do; the first is the primary, and Return presses it.
    enum Action: Equatable { case tryAgain, reload, goBack }

    /// A certificate failure, whose page offers "Visit this site anyway".
    static func offersProceed(_ error: NSError) -> Bool {
        [NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateNotYetValid,
         NSURLErrorServerCertificateHasUnknownRoot].contains(error.code) && error.domain == NSURLErrorDomain
    }

    /// The loads that bring an error page. A page is one only by its own navigation: a site's page that comes first,
    /// at whatever address and however close, is never taken for it, nor an error page for a site's.
    private static let loads = NSHashTable<WKNavigation>.weakObjects()
    /// The error page on its way into each web view.
    private static let coming = NSMapTable<WKWebView, WKNavigation>.weakToWeakObjects()
    /// WebKit gives an alternate document no WKNavigation. Keep the exact history entry it will fill instead.
    private static let alternates = NSMapTable<WKWebView, WKBackForwardListItem>.weakToStrongObjects()
    /// Web views that have held an error page, which Back or Forward may bring again from WebKit's cache.
    private static let hosts = NSHashTable<WKWebView>.weakObjects()
    /// Where an error page is marked as one: a world of Zigzag's own, which no page can see or write to. The mark stays
    /// with the document while WebKit keeps it.
    private static let world = WKContentWorld.world(name: "app.zigzag.error-page")

    /// `navigation` brings an error page into `webView`.
    static func expect(_ navigation: WKNavigation?, in webView: WKWebView) {
        guard let navigation else { return }
        alternates.removeObject(forKey: webView)
        loads.add(navigation)
        coming.setObject(navigation, forKey: webView)
        hosts.add(webView)
    }

    /// Another load started, or WebKit abandoned the alternate before commit.
    static func cancelAlternate(in webView: WKWebView) {
        alternates.removeObject(forKey: webView)
    }

    /// Whether an error page is on its way into `webView`.
    static func isComing(in webView: WKWebView) -> Bool {
        coming.object(forKey: webView) != nil || alternates.object(forKey: webView) != nil
    }

    /// Whether `action` is an error page's own load. No where WebKit doesn't say: it's treated as a site's then.
    static func isLoad(_ action: WKNavigationAction) -> Bool {
        WebKitPrivateAPI.mainFrameNavigation(of: action).map(loads.contains) ?? false
    }

    /// `navigation`'s page came into `webView`: whether it's an error page, marked as one if so.
    static func committed(_ navigation: WKNavigation?, in webView: WKWebView) -> Bool {
        coming.removeObject(forKey: webView)
        let item = alternates.object(forKey: webView)
        alternates.removeObject(forKey: webView)
        let ours: Bool
        if let navigation {
            ours = loads.contains(navigation)
        } else if let item, item === webView.backForwardList.currentItem {
            ours = webView.url == item.url && WebKitPrivateAPI.unreachableURL(of: webView) == item.url
        } else {
            ours = false
        }
        guard ours else {
            // Something else came: the offline page it showed is gone.
            OfflineRetry.forget(webView)
            ClientCertificates.noteOpened(webView.url, store: webView.configuration.websiteDataStore)
            return false
        }
        webView.runOwnScript("globalThis.zigzagErrorPage = true", world: world)
        return true
    }

    /// Whether `webView` has held an error page, so the page that came may be it again (`recognize`).
    static func mayReturn(to webView: WKWebView) -> Bool { hosts.contains(webView) }

    /// Asks whether the document in `webView` is an error page kept by WebKit, come back to by Back or Forward.
    static func recognize(in webView: WKWebView, _ answer: @escaping (Bool) -> Void) {
        webView.runOwnScript("globalThis.zigzagErrorPage === true", world: world) { answer((try? $0.get()) as? Bool == true) }
    }

    /// `proceedNonce`: the nonce for this warning's "Visit anyway" link. Without one the page explains, with no way
    /// past.
    /// Why a certificate warning has no "Visit anyway", said where the link would be.
    enum NoWayPast: Equatable {
        /// The site asked to be reached only over a secure connection (HSTS).
        case strictTransport
        /// The warning came without the certificate it's about, so there's none to trust.
        case noCertificate

        var text: String {
            switch self {
            case .strictTransport:
                String(localized: "This site asks to be visited only over a secure connection, so it can’t be opened with this certificate.", comment: "Under Details on the page Zigzag shows for a site whose certificate can't be trusted, in place of Visit this site anyway, for a site that uses HSTS.")
            case .noCertificate:
                String(localized: "Zigzag couldn’t read the site’s certificate, so it can’t be trusted anyway.", comment: "Under Details on the page Zigzag shows for a site whose certificate can't be trusted, in place of Visit this site anyway, when the certificate couldn't be read.")
            }
        }
    }

    /// `noWayPast`: why a certificate warning has no "Visit anyway", said in its place.
    static func show(error: NSError, url: URL?, in webView: WKWebView, proceedNonce: String? = nil, noWayPast: NoWayPast? = nil,
                     revisiting: WKBackForwardListItem? = nil) {
        guard let url else { return }
        let error = ClientCertificates.explain(error, url: url, store: webView.configuration.websiteDataStore)
        // A proxy in the way is the likelier cause than the network or the site.
        let proxy = blamesProxy(error, url: url) ? ProxyCheck.route(for: url, in: webView.configuration.websiteDataStore) : nil
        let kind = Self.kind(of: error, url: url, proxy: proxy)
        // For a certificate you know is fine (your router, a dev server), a quiet way through, with the reason first.
        let proceed = proceedNonce.flatMap { offersProceed(error) ? CertificateExceptions.proceedLink(for: url, nonce: $0) : nil }
        // Over a page that was showing, Back goes to it; on the same address (Try Again, a page that stopped), to
        // whatever was before it.
        let canGoBack = revisiting != nil || webView.url == url ? webView.canGoBack : webView.url != nil
        let nonce = UUID().uuidString
        let page = html(error: error, url: url, canGoBack: canGoBack, proceedLink: proceed, noWayPast: proceed == nil ? noWayPast : nil, proxy: proxy,
                        adBlocking: adBlocking(on: url, in: webView), style: style(for: webView), nonce: nonce)
        // A connection also drops as the Mac goes offline, so that page waits for the network too.
        if kind == .offline || (kind == .dropped && !isOnThisMac(url)) { OfflineRetry.wait(webView, for: url) } else { OfflineRetry.forget(webView) }
        if kind == .clientCertificate { ClientCertificates.noteRefused(url, store: webView.configuration.websiteDataStore) }
        // WebKit won't show anything at an address of an extension it doesn't have, so that page has none.
        if ExtensionOrigin.isExtensionURL(url) {
            expect(webView.loadHTMLString(page, baseURL: nil), in: webView)
        } else if let revisiting, revisiting === webView.backForwardList.currentItem, revisiting.url == url,
                  WebKitPrivateAPI.loadAlternatePage(page, for: url, in: webView) {
            // Still inside didFailProvisionalNavigation. A new request here would discard Forward (#1057).
            coming.removeObject(forKey: webView)
            alternates.setObject(revisiting, forKey: webView)
            hosts.add(webView)
        } else {
            expect(webView.loadSimulatedRequest(URLRequest(url: url), responseHTML: page), in: webView)
        }
        if kind == .certificate { checkIssuer(of: error, url: url, page: nonce, in: webView) }
    }

    /// Checks the issuer off the main thread after the page shows (the system can be slow), and refills the reason
    /// only if it changes what Details says.
    private static func checkIssuer(of error: NSError, url: URL, page nonce: String, in webView: WKWebView) {
        guard let chain = certificateChain(of: error), let facts = certificateFacts(of: chain, checkingIssuer: false) else { return }
        var untrusted = facts
        untrusted.issuerTrusted = false
        let host = url.host(), code = error.code
        let reason = certificateProblem(code: code, facts: untrusted, host: host)
        guard reason != certificateProblem(code: code, facts: facts, host: host) else { return }
        Task { [weak webView] in
            let trusted = await Task.detached { issuerTrusted(chain, validFrom: facts.validFrom, validUntil: facts.validUntil) }.value
            guard trusted == false, let webView else { return }
            fillReason(certificateReason(reason), page: nonce, in: webView)
        }
    }

    /// Fills the reason once the page with `nonce` is showing; retries a few times, then gives up.
    private static func fillReason(_ text: String, page nonce: String, in webView: WKWebView, tries: Int = 30) {
        let source = "const r = document.getElementById('why'); if (!r || r.dataset.page !== page) return false; r.textContent = text; return true;"
        webView.callAsyncJavaScript(source, arguments: ["page": nonce, "text": text], in: nil, in: .page) { [weak webView] result in
            guard (try? result.get()) as? Bool != true, tries > 1, let webView else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak webView] in
                guard let webView else { return }
                fillReason(text, page: nonce, in: webView, tries: tries - 1)
            }
        }
    }

    /// A response that's only a server error with nothing in it, as a proxy on this Mac sends for an address it
    /// can't reach: shown as a broken page rather than a blank one. A real error page from a site has a body, and
    /// is shown as the site sent it. A proxy's own request for a name and password (407) is never the site's page:
    /// the proxy wasn't given them, which its error page says.
    static func emptyServerFailure(_ response: URLResponse) -> NSError? {
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 407 {
            var info: [String: Any] = [NSLocalizedDescriptionKey: "HTTP 407 \(HTTPURLResponse.localizedString(forStatusCode: 407))"]
            if let url = http.url { info[NSURLErrorFailingURLErrorKey] = url }
            return NSError(domain: NSURLErrorDomain, code: NSURLErrorUserAuthenticationRequired, userInfo: info)
        }
        guard http.statusCode >= 500, http.expectedContentLength == 0 else { return nil }
        var info: [String: Any] = [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) \(HTTPURLResponse.localizedString(forStatusCode: http.statusCode))"]
        if let url = http.url { info[NSURLErrorFailingURLErrorKey] = url }
        return NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse, userInfo: info)
    }

    // MARK: - What it says

    /// The failures a proxy would cause, for a site out on the web: the proxy answers for every address, so one it
    /// can't reach fails as a cut-off, an unanswered or a broken connection. A proxy that closes the connection
    /// instead of opening the way to the site gets "connection lost" or "bad URL" from WebKit, which would otherwise
    /// read as the site's doing or a typo.
    static func blamesProxy(_ error: NSError, url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), !isOnThisMac(url) else { return false }
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorBadURL { return true }
        return [.secureFailed, .refused, .timedOut, .broken, .dropped].contains(kind(of: error, url: url))
    }

    /// The kind as the page shows it: a proxy's failure when `proxy` is in the way (`blamesProxy`).
    static func kind(of error: NSError, url: URL, proxy: ProxyCheck.Route?) -> Kind {
        proxy != nil && blamesProxy(error, url: url) ? .proxy : kind(of: error, url: url)
    }

    /// Errors an https address gets from an http-only server, so http is tried next (`Tab.fallbackURL`): TLS failed
    /// or the port refused. Not certificate warnings (they have their own way past), and not timeouts, which take a
    /// minute and can be caused by anyone on the path; offline or not found won't work over http either.
    static func fallsBackToHTTP(_ kind: Kind) -> Bool {
        [.secureFailed, .refused].contains(kind)
    }

    static func kind(of error: NSError, url: URL) -> Kind {
        // An extension's own page, from an extension that's been removed or turned off.
        if ExtensionOrigin.isExtensionURL(url) { return .extensionGone }
        if error.domain == crashDomain { return .stopped }
        if error.domain == formDomain { return .formNotSent }
        // WebKit's own errors.
        if error.domain == "WebKitErrorDomain" {
            switch error.code {
            // A port browsers keep closed, because other services (like email) use it.
            case 103: return .port
            case 101: return .badAddress
            case 104: return .blocked
            case 105: return .filtered
            default: return .other
            }
        }
        guard error.domain == NSURLErrorDomain else { return .other }
        switch error.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff: return .offline
        case NSURLErrorNetworkConnectionLost: return .dropped
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return .notFound
        case NSURLErrorTimedOut: return .timedOut
        case NSURLErrorSecureConnectionFailed: return .secureFailed
        case _ where offersProceed(error): return .certificate
        case NSURLErrorClientCertificateRequired, NSURLErrorClientCertificateRejected: return .clientCertificate
        // WebKit shows a site's own request for a password as its page (401); a load that fails for want of one was
        // asked by the proxy in between.
        case NSURLErrorUserAuthenticationRequired: return .proxySignIn
        case NSURLErrorCannotConnectToHost: return .refused
        case NSURLErrorHTTPTooManyRedirects, NSURLErrorRedirectToNonExistentLocation: return .redirects
        case NSURLErrorBadServerResponse, NSURLErrorZeroByteResource, NSURLErrorCannotDecodeRawData, NSURLErrorCannotDecodeContentData,
             NSURLErrorCannotParseResponse:
            return .broken
        case NSURLErrorBadURL, NSURLErrorUnsupportedURL: return .badAddress
        case NSURLErrorFileDoesNotExist: return .missingFile
        case NSURLErrorNoPermissionsToReadFile: return .unreadableFile
        case NSURLErrorResourceUnavailable: return .unavailable
        default: return .other
        }
    }

    /// The buttons, primary first. Back is there only when there's somewhere to go back to; it leads on a certificate
    /// warning and a blocked address, where going back is the way on. Where trying again can't help (a closed port, a gone
    /// extension), there's no Try Again.
    static func actions(for kind: Kind, canGoBack: Bool) -> [Action] {
        let back: [Action] = canGoBack ? [.goBack] : []
        switch kind {
        case .stopped: return [.reload] + back
        case .certificate, .blocked: return back + [.tryAgain]
        case .port, .badAddress, .filtered, .extensionGone: return back
        default: return [.tryAgain] + back
        }
    }

    /// Whether Zigzag's ad blocking is on for `url` and Site Controls has its switch: not in a private window, and a
    /// pop-up has no Site Controls.
    static func adBlocking(on url: URL, in webView: WKWebView) -> Bool {
        guard let tab = (webView as? BrowserWebView)?.owner, !tab.isPrivate else { return false }
        return ContentBlocker.blocks(on: url)
    }

    /// The title and message for an error, in plain words. Never the system's own text, which reads like a log, and
    /// never the site's name, which the page shows whole on a line of its own. `proxy`: the proxy pages go through,
    /// which is then the likelier cause than the network or the site. `adBlocking`: whether a blocked page
    /// names Zigzag's own switch (`adBlocking(on:in:)`).
    static func describe(_ error: NSError, url: URL, proxy: ProxyCheck.Route? = nil, adBlocking: Bool = false) -> (String, String) {
        let kind = Self.kind(of: error, url: url, proxy: proxy)
        switch kind {
        case .proxy:
            let title = String(localized: "Can’t open this site", comment: "Title of the page Zigzag shows when a page can't load through a proxy on this Mac (like Clash).")
            switch proxy {
            case .system(let server):
                return (title, String(localized: "Pages go through a proxy on your Mac (\(server)), and it couldn’t reach this site. Check the address, and that your proxy app is running, then try again.", comment: "Message on the page Zigzag shows when a page can't load through a proxy on this Mac (like Clash) that the Mac's network settings name. The placeholder is the proxy's address, like 127.0.0.1:7890."))
            case .fromExtension(let name, let server):
                return (title, String(localized: "Pages go through a proxy set by \(name) (\(server)), and it couldn’t reach this site. Check the address, and that the proxy is running, or turn the proxy off in \(name).", comment: "Message on the page Zigzag shows when a page can't load through a proxy an extension set. The first and last placeholders are the extension's name, like SwitchyOmega; the second is the proxy's address, like 127.0.0.1:1080."))
            case .refusedFromExtension(let name):
                return (title, String(localized: "\(name) set a kind of proxy Zigzag can’t use yet, so pages go by your Mac’s own network settings. In \(name), choose a single proxy server instead, or turn on your proxy app’s system proxy.", comment: "Message on the page Zigzag shows when a page can't load and an extension asked for a proxy Zigzag can't use, like a PAC script. Both placeholders are the extension's name, like SwitchyOmega."))
            case .manual(let server):
                return (title, String(localized: "Pages go through the proxy set in Settings › Network (\(server)), and it couldn’t reach this site. Check the address, and that the proxy is running, then try again.", comment: "Message on the page Zigzag shows when a page can't load through the proxy chosen in Zigzag's Settings › Network. The placeholder is the proxy's address, like 127.0.0.1:1080."))
            case .secureDNS(let server):
                return (title, String(localized: "This profile looks up sites with the Secure DNS server \(server), and it can’t be reached right now. Check your connection, or choose another server in Settings › Network, then try again.", comment: "Message on the page Zigzag shows when a page can't load because the Secure DNS server chosen in Zigzag's Settings › Network can't be reached. The placeholder is the server's name, like Cloudflare, Quad9 or dns.example.com."))
            case nil:
                return describe(error, url: url)
            }
        case .proxySignIn:
            return (String(localized: "The proxy needs a password", comment: "Title of the page Zigzag shows when the proxy pages go through asks for a name and password it wasn't given."),
                    String(localized: "The proxy pages go through asks for a name and password. For a proxy set on your Mac, enter them under Proxies for your connection in System Settings › Network; for one an extension set, try again to sign in.", comment: "Message on the page Zigzag shows when the proxy pages go through asks for a name and password it wasn't given."))
        case .offline:
            return (String(localized: "You’re offline", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "Check your Wi-Fi or network connection. Zigzag tries again by itself once you’re back online.", comment: "Message on the page Zigzag shows when a page can't load because the Mac is offline."))
        case .dropped:
            return (String(localized: "The connection dropped", comment: "Why a download failed, under its name in the downloads panel. Also the title of the page Zigzag shows when a page can't load."),
                    isOnThisMac(url) ? String(localized: "If it’s a server on your Mac, check that it’s running, then try again.", comment: "Message on the page Zigzag shows when a server on this Mac (localhost) refuses the connection.")
                        : String(localized: "The site, or the network you’re on, cut it off before the page loaded. Try again in a moment.", comment: "Message on the page Zigzag shows when a page can't load, under “The connection dropped”. “It” is the connection."))
        // Most often the internet is down, or the address has a typo; the site itself rarely vanishes.
        case .notFound:
            return (String(localized: "Can’t find this site", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "The address may have a typo, or your Mac may not be connected to the internet. Check both, then try again.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .refused where isOnThisMac(url):
            return (String(localized: "Nothing’s answering at this address", comment: "Title of the page Zigzag shows when a server on this Mac (localhost) refuses the connection."),
                    String(localized: "If it’s a server on your Mac, check that it’s running, then try again.", comment: "Message on the page Zigzag shows when a server on this Mac (localhost) refuses the connection."))
        case .refused:
            return (String(localized: "Can’t connect to this site", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "The site may be down right now. Try again in a moment.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .timedOut:
            return (String(localized: "This site took too long to answer", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "It may be busy or down right now. Try again in a moment.", comment: "Message on the page Zigzag shows when a page can't load."))
        // The secure connection itself failed (reset, blocked by a network): nothing says the site is an impostor.
        case .secureFailed:
            return (String(localized: "Can’t connect securely", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "The secure connection was cut off, often by the network you’re on. Try again, or try another network.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .certificate:
            return (String(localized: "This connection isn’t private", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "This site couldn’t prove it’s the real site, so Zigzag didn’t open it. Someone could be posing as it to see what you send.", comment: "Message on the page Zigzag shows for a site whose certificate can't be trusted."))
        case .clientCertificate:
            return (String(localized: "This site wants a certificate", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "The site only opens for Macs with a certificate it trusts, often one from work or school.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .redirects:
            return (String(localized: "This page keeps redirecting", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "It sends Zigzag around in a loop. Clearing this site’s cookies often fixes it.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .broken:
            return (String(localized: "This site sent a broken page", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "Something went wrong on the site’s side. Try again in a moment.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .badAddress:
            return (String(localized: "Zigzag can’t open this address", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "Check the address for typos.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .port:
            return (String(localized: "Zigzag won’t open this port", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "The address uses a port kept for other things, like email, so browsers don’t open it.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .blocked:
            return (String(localized: "A blocker stopped this page", comment: "Title of the page Zigzag shows when a content blocker kept a page from loading."),
                    adBlocking ? String(localized: "Zigzag’s ad blocking or an extension doesn’t let this page load. If you trust the site, turn off Ad blocking in Site Controls or allow the site in the extension, then try again.", comment: "Message on the page Zigzag shows when a content blocker kept a page from loading and Zigzag's own ad blocking is on for the site. Ad blocking is the row's name in Site Controls.")
                    : String(localized: "A content blocker doesn’t let this page load. If you trust the site, allow it in the blocker, then try again.", comment: "Message on the page Zigzag shows when a content blocker kept a page from loading."))
        case .filtered:
            return (String(localized: "This site is blocked on this Mac", comment: "Title of the page Zigzag shows when Screen Time or a content filter blocks a site."),
                    String(localized: "Screen Time or a content filter on this Mac doesn’t allow it.", comment: "Message on the page Zigzag shows when Screen Time or a content filter blocks a site."))
        case .missingFile:
            return (String(localized: "This file isn’t there", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "It may have been moved, renamed or deleted.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .unreadableFile:
            return (String(localized: "Zigzag can’t read this file", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "Your Mac doesn’t let Zigzag open it.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .unavailable:
            return (String(localized: "This page isn’t available", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "Try again in a moment.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .extensionGone:
            return (String(localized: "This extension isn’t here", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "The page belongs to an extension that has been removed or turned off. Turn it back on in Settings › Extensions, or close this tab.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .stopped:
            return (String(localized: "This page keeps stopping", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "It may need more memory than your Mac can spare right now. Close some tabs, then reload.", comment: "Message on the page Zigzag shows when a page can't load."))
        case .formNotSent:
            return (String(localized: "The form wasn’t sent again", comment: "Title of the page Zigzag shows in place of a page that came from a form, when you chose not to send the form again."),
                    String(localized: "This page needs it to load. Try Again opens the address without sending the form.", comment: "Message on the page Zigzag shows in place of a page that came from a form, when you chose not to send the form again. “It” is the form; Try Again is the button under it."))
        case .other:
            return (String(localized: "Can’t open this page", comment: "Title of the page Zigzag shows when a page can't load."),
                    String(localized: "Something went wrong while loading it. Try again in a moment.", comment: "Message on the page Zigzag shows when a page can't load."))
        }
    }

    /// An address on this Mac (a dev server), where "the site may be down" would be the wrong guess.
    static func isOnThisMac(_ url: URL) -> Bool {
        Loopback.isLoopback(url)
    }

    /// The site as the page names it: the host with its port, a file's name, or nothing for an extension's page.
    /// Never broken across lines; one too long for the column loses its middle, keeping the end that says whose it is.
    static func siteName(for url: URL, limit: Int = 56) -> String? {
        var name: String
        if url.isFileURL {
            name = url.lastPathComponent
        } else if ExtensionOrigin.isExtensionURL(url) {
            return nil
        } else if let host = url.host(), !host.isEmpty {
            name = host.contains(":") ? "[\(host)]" : host
            if let port = url.port { name += ":\(port)" }
        } else {
            name = url.absoluteString
        }
        guard name.count > limit else { return name.isEmpty ? nil : name }
        let tail = limit * 3 / 5, head = limit - tail - 1
        return String(name.prefix(head)) + "…" + String(name.suffix(tail))
    }

    /// The site's name for its line, whole, in two: only `start` is cut where there's no room, never `end`, which says
    /// whose site it is: the domain it's registered under and its port, or the end of a file's name.
    static func siteParts(for url: URL) -> (start: String, end: String)? {
        guard let name = siteName(for: url, limit: .max) else { return nil }
        if url.isFileURL { return (String(name.dropLast(16)), String(name.suffix(16))) }
        let parts = HostText.parts(of: name)
        return (parts.subdomain, parts.domain + parts.port)
    }

    private static func title(of action: Action) -> String {
        switch action {
        case .tryAgain: String(localized: "Try Again", comment: "Button on the page Zigzag shows when a page can't load.")
        case .reload: String(localized: "Reload Page", comment: "Button on the page Zigzag shows when a page keeps stopping.")
        case .goBack: String(localized: "Go Back", comment: "Button on the page Zigzag shows when a page can't load: back to the page before.")
        }
    }

    /// Why WebKit rejected a certificate, for Details. WebKit uses one error code for most cases, so the certificate
    /// is inspected here (`certificateFacts`).
    enum CertificateProblem: Equatable {
        case expired(Date?)
        case notYetValid(Date?)
        /// The first name it was issued to.
        case wrongHost(String?)
        case selfSigned
        case untrustedIssuer
        case unknown
    }

    /// What the trust WebKit evaluated tells about the certificate.
    struct CertificateFacts: Equatable {
        var validFrom: Date?
        var validUntil: Date?
        /// DNS names, or the common name when there are none.
        var names: [String]
        /// IP addresses (a router's, issued to 192.168.1.1).
        var addresses: [String] = []
        var selfSigned: Bool
        /// Whether macOS trusts the issuing chain, ignoring dates and host; nil when unknown.
        var issuerTrusted: Bool?
    }

    /// From the certificate's facts, or WebKit's code alone when there are none. Host mismatch first (that's what
    /// impersonation looks like), then dates (expired cert or wrong clock), then the issuer.
    nonisolated static func certificateProblem(code: Int, facts: CertificateFacts?, host: String?, now: Date = Date()) -> CertificateProblem {
        if let facts {
            // Self-signed is reported first: anyone can make one for any name, so its name says nothing (a router's,
            // issued to router.local and reached by IP).
            if let host, !host.isEmpty, !facts.selfSigned, !certificate(facts, covers: host) {
                return .wrongHost(facts.names.first ?? facts.addresses.first)
            }
            if let until = facts.validUntil, until < now { return .expired(until) }
            if let from = facts.validFrom, from > now { return .notYetValid(from) }
            if facts.selfSigned { return .selfSigned }
            if facts.issuerTrusted == false { return .untrustedIssuer }
        }
        switch code {
        case NSURLErrorServerCertificateHasBadDate: return .expired(nil)
        case NSURLErrorServerCertificateNotYetValid: return .notYetValid(nil)
        case NSURLErrorServerCertificateHasUnknownRoot: return .untrustedIssuer
        default: return .unknown
        }
    }

    /// IP hosts match its IP addresses (or an IP common name), names match its names. A certificate naming nothing
    /// counts as covering.
    nonisolated static func certificate(_ facts: CertificateFacts, covers host: String) -> Bool {
        guard !facts.names.isEmpty || !facts.addresses.isEmpty else { return true }
        if let address = ipBytes(host) { return (facts.addresses + facts.names).contains { ipBytes($0) == address } }
        return !facts.names.isEmpty && certificateNames(facts.names, cover: host)
    }

    /// 4 or 16 bytes if the text is an IP address (IPv6 in brackets too).
    nonisolated static func ipBytes(_ text: String) -> [UInt8]? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("["), text.hasSuffix("]") { text = String(text.dropFirst().dropLast()) }
        var v4 = in_addr()
        if inet_pton(AF_INET, text, &v4) == 1 { return withUnsafeBytes(of: &v4) { Array($0) } }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, text, &v6) == 1 { return withUnsafeBytes(of: &v6) { Array($0) } }
        return nil
    }

    /// Exact match, or a wildcard (`*.example.com`) covering exactly one label. Case-insensitive, trailing dot
    /// ignored.
    nonisolated static func certificateNames(_ names: [String], cover host: String) -> Bool {
        func clean(_ name: String) -> String {
            var name = name.lowercased().trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "[]")))
            if name.hasSuffix(".") { name.removeLast() }
            return name
        }
        let host = clean(host)
        return names.map(clean).contains { name in
            if name == host { return true }
            guard name.hasPrefix("*."), let dot = host.firstIndex(of: "."), dot != host.startIndex else { return false }
            let rest = String(host[host.index(after: dot)...])
            return rest == String(name.dropFirst(2)) && rest.contains(".")
        }
    }

    /// From the error's trust or chain. `checkingIssuer: false` skips the slow issuer check.
    static func certificateFacts(of error: NSError, checkingIssuer: Bool = true) -> CertificateFacts? {
        certificateChain(of: error).flatMap { certificateFacts(of: $0, checkingIssuer: checkingIssuer) }
    }

    /// Site's own certificate first.
    static func certificateChain(of error: NSError) -> [SecCertificate]? {
        let key = NSURLErrorFailingURLPeerTrustErrorKey
        let value = error.userInfo[key] ?? (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.userInfo[key]
        if let value, CFGetTypeID(value as CFTypeRef) == SecTrustGetTypeID(),
           let chain = SecTrustCopyCertificateChain(value as! SecTrust) as? [SecCertificate] {
            return chain
        }
        return error.userInfo["NSErrorPeerCertificateChainKey"] as? [SecCertificate]
    }

    /// Dates, names and issuer from the chain (site's first). Rechecks the issuer (`issuerTrusted`) unless
    /// `checkingIssuer` is false.
    nonisolated static func certificateFacts(of chain: [SecCertificate], checkingIssuer: Bool = true) -> CertificateFacts? {
        guard let leaf = chain.first else { return nil }
        let summary = CertificateDetails.summary(leaf)
        var names = CertificateDetails.dnsNames(of: leaf)
        if names.isEmpty, !summary.name.isEmpty, !summary.name.contains(" ") { names = [summary.name] }
        let trusted = checkingIssuer ? issuerTrusted(chain, validFrom: summary.validFrom, validUntil: summary.validUntil) : nil
        return CertificateFacts(validFrom: summary.validFrom, validUntil: summary.validUntil, names: names,
                                addresses: CertificateDetails.ipAddresses(of: leaf),
                                selfSigned: summary.isSelfSigned && chain.count == 1, issuerTrusted: trusted)
    }

    /// Local check only (nothing fetched), at a date the certificate was valid, so an expired one from a trusted
    /// authority still reads as trusted. Can block, so never on the main thread.
    nonisolated static func issuerTrusted(_ chain: [SecCertificate], validFrom: Date?, validUntil: Date?) -> Bool? {
        var check: SecTrust?
        guard SecTrustCreateWithCertificates(chain as CFArray, SecPolicyCreateBasicX509(), &check) == errSecSuccess, let check else { return nil }
        SecTrustSetNetworkFetchAllowed(check, false)
        if let from = validFrom, let until = validUntil, from < until {
            SecTrustSetVerifyDate(check, from.addingTimeInterval(until.timeIntervalSince(from) / 2) as CFDate)
        }
        return SecTrustEvaluateWithError(check, nil)
    }

    private static let certificateDates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()

    static func certificateReason(_ problem: CertificateProblem) -> String {
        switch problem {
        case .expired(let date?):
            String(localized: "The site’s certificate expired on \(certificateDates.string(from: date)). The site may not have renewed it, or your Mac’s date and time are wrong.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it. The placeholder is the day it expired, like November 14, 2026.")
        case .expired(nil):
            String(localized: "The site’s certificate has expired, or your Mac’s date and time are wrong.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it.")
        case .notYetValid(let date?):
            String(localized: "The site’s certificate isn’t valid until \(certificateDates.string(from: date)). Check your Mac’s date and time.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it. The placeholder is the first day it's valid, like November 14, 2026.")
        case .notYetValid(nil):
            String(localized: "The site’s certificate isn’t valid yet. Check your Mac’s date and time.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it.")
        case .wrongHost(let name?):
            String(localized: "The site’s certificate is for a different address, \(name).", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it. The placeholder is the address the certificate is for, like *.example.com.")
        case .wrongHost(nil):
            String(localized: "The site’s certificate is for a different address.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it.")
        case .selfSigned:
            String(localized: "The site signed its certificate itself, so nobody your Mac trusts vouches for it. Sites on your own network, like a router, often look like this.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it: it's self-signed.")
        case .untrustedIssuer:
            String(localized: "The site’s certificate wasn’t issued by anyone your Mac trusts. Sites on your own network, like a router, often look like this.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it.")
        case .unknown:
            String(localized: "The site’s certificate can’t be trusted.", comment: "Why a site's certificate can't be trusted, under Show details on the page Zigzag shows for it, when it isn't known why.")
        }
    }

    /// The error as the system reports it, for whoever needs it: its own words, its domain and code, the address.
    static func technical(_ error: NSError, url: URL) -> String {
        var lines: [String] = []
        if ![crashDomain, formDomain].contains(error.domain), !error.localizedDescription.isEmpty { lines.append(error.localizedDescription) }
        lines.append("\(error.domain) \(error.code)")
        lines.append(url.absoluteString)
        return lines.joined(separator: "\n")
    }

    // MARK: - The page

    /// The whole page, everything on it escaped, its one script allowed by `nonce` and nothing loaded from anywhere.
    static func html(error: NSError, url: URL, canGoBack: Bool, proceedLink: URL?, noWayPast: NoWayPast? = nil, proxy: ProxyCheck.Route? = nil,
                     adBlocking: Bool = false, style: String, nonce: String) -> String {
        let kind = Self.kind(of: error, url: url, proxy: proxy)
        let (title, message) = describe(error, url: url, proxy: proxy, adBlocking: adBlocking)
        let site = siteName(for: url)
        let actions = Self.actions(for: kind, canGoBack: canGoBack)
        let buttons = actions.enumerated().map { i, action in
            #"<button class="button \#(i == 0 ? "prominent" : "quiet")" data-action="\#(name(of: action))">\#(escape(self.title(of: action)))</button>"#
        }.joined()
        let noWay = kind == .certificate && proceedLink == nil ? noWayPast.map { #"<p class="why">\#(escape($0.text))</p>"# } ?? "" : ""
        // The issuer is checked later (`checkIssuer`) so the page doesn't wait.
        let problem = kind == .certificate ? certificateProblem(code: error.code, facts: certificateFacts(of: error, checkingIssuer: false), host: url.host()) : nil
        let reason = problem.map { #"<p class="why" id="why" data-page="\#(escape(nonce))">\#(escape(certificateReason($0)))</p>"# + noWay } ?? ""
        let anyway = proceedLink.map {
            #"<a class="button quiet anyway" href="\#(escape($0.absoluteString))">\#(escape(String(localized: "Visit this site anyway", comment: "Link on the page Zigzag shows for a site whose certificate can't be trusted, under Show details.")))</a>"#
        } ?? ""
        let details = String(localized: "Details", comment: "Disclosure on the page Zigzag shows when a page can't load: the error as the system reports it.")
        let copy = String(localized: "Copy", comment: "Button under Details on the page Zigzag shows when a page can't load: copies the error.")
        let copied = String(localized: "Copied", comment: "The Copy button under Details on an error page, once it has copied the error.")
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        return """
        <!doctype html><html lang="\(escape(language))"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-\(escape(nonce))'; img-src data:; base-uri 'none'; form-action 'none'">
        <title>\(escape(site ?? title))</title>
        <style id="colors">
        \(style)
        </style>
        <style>
        \(css)
        </style></head><body>
        <main>
        <h1>\(kind == .certificate ? shield : "")\(phrased(title, language: language))</h1>
        \(siteParts(for: url).map { #"<p class="site"\#(url.isFileURL ? "" : #" data-host="1""#) title="\#(escape($0.start + $0.end))"><span class="start">\#(escape($0.start))</span><span class="end">\#(escape($0.end))</span></p>"# } ?? "")
        <p class="message">\(phrased(message, language: language))</p>
        <div class="actions\(actions.isEmpty ? " plain" : "")">\(buttons)<button class="button quiet" id="toggle" aria-expanded="false" aria-controls="details">\(escape(details))</button></div>
        <section id="details" hidden>\(reason)
        <div class="technical" id="technical">\(escape(technical(error, url: url)))</div>
        <div class="actions plain"><span class="copy" data-word="\(escape(copy))" data-done="\(escape(copied))"><button class="button quiet" id="copy">\(escape(copy))</button></span>\(anyway)</div>
        </section>
        </main>
        <script nonce="\(escape(nonce))">\(script)</script>
        </body></html>
        """
    }

    /// The style for the error page in `webView`: on its tab's space, even while out of sight.
    static func style(for webView: WKWebView) -> String {
        // A pop-up has no card or frame behind its page: the page keeps its own ground.
        guard let tab = (webView as? BrowserWebView)?.owner else { return PageStyle.css(theme: Brand.Theme.for(webView)) }
        var theme = Brand.Theme.of(Library.shared.space(tab.spaceID))
        // A private window, Zigzag Mini and an installed app have the plain card there, with no color of the space's.
        if tab.isPrivate || tab.isOutsideTabList { theme.surfaceHue = nil }
        return style(theme: theme)
    }

    /// Web views showing an error page, for its colors to follow their space's.
    private static let showing = NSHashTable<WKWebView>.weakObjects()
    private static let themeToken = Brand.themeChanged.observe {
        // Another space coming in front says so too: only a page whose own space looks different is styled again.
        for webView in showing.allObjects where colored.object(forKey: webView)?.look != Look(of: webView) { refreshColors(in: webView) }
    }

    /// What an error page's colors come from.
    struct Look: Equatable {
        var space: SpaceInfo?
        var highContrast: Bool

        @MainActor init(of webView: WKWebView) {
            space = (webView as? BrowserWebView)?.owner.flatMap { Library.shared.space($0.spaceID) }
            highContrast = Tokens.Contrast.isHigh(webView.effectiveAppearance)
        }
    }
    final class Colored {
        let look: Look
        init(_ look: Look) { self.look = look }
    }
    /// The look each page showing was last styled in.
    private static let colored = NSMapTable<WKWebView, Colored>.weakToStrongObjects()

    /// An error page came to `webView`, or a page did in its place.
    static func showing(_ on: Bool, in webView: WKWebView) {
        _ = themeToken
        if on { showing.add(webView) } else {
            showing.remove(webView)
            colored.removeObject(forKey: webView)
        }
    }

    /// Gives an error page already showing its space's colors as they are now: the space's color changed, or the tab
    /// moved to another space.
    static func refreshColors(in webView: WKWebView, _ done: (() -> Void)? = nil) {
        guard let style = try? JSONEncoder().encode([style(for: webView)]) else { done?(); return }
        colored.setObject(Colored(Look(of: webView)), forKey: webView)
        webView.evaluateJavaScript("{ const e = document.getElementById('colors'); const s = \(String(decoding: style, as: UTF8.self))[0]; if (e && e.textContent !== s) e.textContent = s; }") { _, _ in done?() }
    }

    /// Zigzag's page style on the page's card (#1029): no ground of its own, so the ground the card had while the page
    /// loaded stays (`Theme.wash`), and the words in the space's inks, which keep 4.5:1 on it.
    static func style(theme: Brand.Theme) -> String {
        PageStyle.css(theme: theme) + """
        :root { \(surface(theme: theme, window: .aqua)) }
        @media (prefers-color-scheme: dark) { :root { \(surface(theme: theme, window: .darkAqua)) } }
        html, body { background: transparent; }

        """
    }

    /// The page's colors on its card in a light or dark window.
    static func surface(theme: Brand.Theme, window: NSAppearance.Name) -> String {
        let words = theme.onWash
        let colors = [PageStyle.colors(theme: theme, window), "--bg: transparent;", "--text: \(css(words.rowInk, window));",
                      "--muted: \(css(words.quietInk, window));", "--warning: \(window == .aqua ? "#b3261e" : "#ff8a80");"]
        return colors.joined(separator: " ")
    }

    /// A color as CSS for one appearance, its alpha kept, Increase Contrast included
    /// (`Tokens.Contrast`).
    private static func css(_ color: NSColor, _ name: NSAppearance.Name) -> String {
        var out = "inherit"
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            guard let c = color.usingColorSpace(.sRGB) else { return }
            out = String(format: "rgba(%d,%d,%d,%.3g)", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()),
                         Int((c.blueComponent * 255).rounded()), c.alphaComponent)
        }
        return out
    }

    private static func name(of action: Action) -> String {
        switch action {
        case .tryAgain: "try-again"
        case .reload: "reload"
        case .goBack: "go-back"
        }
    }

    /// The page's own rules, after `PageStyle`'s: one column as wide as its words, in the middle of the page and a
    /// third of the way down. What Details open hangs from it, so it takes no part in the column's width or place.
    /// On a short page the room above gives way first, then the page scrolls.
    private static let css = """
    /* As wide as the window, scroll bar and all: one coming in as Details open never moves the column. */
    html { overflow-x: hidden; }
    body { display: flex; flex-direction: column; align-items: center; width: 100vw; height: 100vh; padding: 0 var(--gutter);
           font: var(--body)/20px -apple-system, BlinkMacSystemFont, sans-serif; }
    body::before { content: ""; flex: 0 1 34vh; min-height: var(--gutter); }
    main { flex: none; position: relative; width: fit-content; max-width: min(400px, 100%); padding-bottom: var(--gutter); }
    h1 { position: relative; margin: 0; font-size: 22px; line-height: 28px; font-weight: 400; letter-spacing: -0.02em; text-wrap: balance; overflow-wrap: break-word; }
    .shield { position: absolute; left: -32px; top: 3px; width: 22px; height: 22px; color: var(--warning, var(--destructive)); }
    /* One line: where there's no room the script drops labels from the start, never the end, which says whose site it is. */
    .site { margin: 2px 0 0; color: var(--muted); display: flex; white-space: nowrap; }
    .site .start { flex: 0 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; }
    .site .end { flex: none; max-width: 100%; white-space: normal; overflow-wrap: anywhere; }
    .message { margin: 14px 0 0; text-wrap: pretty; overflow-wrap: break-word; }
    .actions { display: flex; flex-wrap: wrap; gap: var(--space-1); margin-top: 20px; }
    .actions .button { height: 28px; border-radius: 14px; }
    .actions .quiet { padding: 0 10px 1px; }
    .actions .prominent { margin-right: var(--space-1); }
    /* With no capsule before it, a quiet button's word starts on the column's edge. */
    .actions.plain { margin-left: -10px; }
    /* Korean breaks at its spaces, Japanese where its phrases are marked (`phrased`), neither inside a word. */
    :lang(ko) :is(h1, .message, .why), :lang(ja) :is(h1, .message) { word-break: keep-all; }
    /* Chinese breaks between any two characters, but not in the path to a setting (`phrased`). */
    .path { white-space: nowrap; }
    #details { position: absolute; top: calc(100% - var(--gutter)); left: 0; width: 400px; max-width: calc(50vw + 50% - var(--gutter));
               margin-top: 18px; padding: 16px 0 var(--gutter); border-top: 1px solid var(--line); color: var(--muted); }
    .why { margin: 0 0 12px; text-wrap: pretty; overflow-wrap: anywhere; }
    .technical { font: var(--label)/17px ui-monospace, Menlo, monospace; white-space: pre-wrap; overflow-wrap: anywhere; -webkit-user-select: text; cursor: text; }
    #details .actions { margin-top: 10px; }
    /* Copy's place is as wide as the longer of its two words, so what's beside it stays put while it says Copied. */
    .copy { display: grid; justify-items: start; }
    .copy .button, .copy::before, .copy::after { grid-area: 1 / 1; }
    .copy::before, .copy::after { visibility: hidden; padding: 0 10px; white-space: nowrap; }
    .copy::before { content: attr(data-word); }
    .copy::after { content: attr(data-done); }
    /* No room in the margin for the shield: over the headline. */
    @media (max-width: 500px) { .shield { position: static; display: block; margin: 0 0 var(--space-2) -2px; } }
    """

    /// Return presses the primary button, unless something else has the keyboard (Details, another button). Details
    /// opens and closes the section under the actions. A host too long for its line loses whole labels from its
    /// start, as `HostText` does: a cut word reads like another. Copy says Copied as long as `PillButton.flash`.
    private static let script = """
    const go = { 'try-again': () => location.reload(), 'reload': () => location.reload(), 'go-back': () => history.back() };
    document.querySelectorAll('[data-action]').forEach(b => b.addEventListener('click', () => go[b.dataset.action]()));
    addEventListener('keydown', e => {
      if (e.key !== 'Enter' || e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
      const at = document.activeElement;
      if (at && at !== document.body) return;
      const primary = document.querySelector('[data-action]');
      if (primary) { e.preventDefault(); primary.click(); }
    });
    const line = document.querySelector('.site'), start = line?.querySelector('.start'), host = start?.textContent ?? '';
    if (line?.dataset.host) {
      const fit = () => {
        let labels = host.split('.');
        start.textContent = host;
        while (labels.length > 1 && start.scrollWidth > start.clientWidth) {
          labels = labels.slice(1);
          start.textContent = '…' + (labels.length > 1 ? labels.join('.') : '');
        }
      };
      fit();
      addEventListener('resize', fit);
    }
    const toggle = document.getElementById('toggle'), details = document.getElementById('details');
    toggle.addEventListener('click', () => {
      details.hidden = !details.hidden;
      toggle.setAttribute('aria-expanded', String(!details.hidden));
    });
    const copy = document.getElementById('copy'), copyWord = copy.textContent;
    let copyTimer;
    copy.addEventListener('click', () => {
      const range = document.createRange(), selection = getSelection();
      range.selectNodeContents(document.getElementById('technical'));
      selection.removeAllRanges(); selection.addRange(range);
      document.execCommand('copy');
      selection.removeAllRanges();
      copy.textContent = copy.parentElement.dataset.done;
      clearTimeout(copyTimer);
      copyTimer = setTimeout(() => { copy.textContent = copyWord; }, 1600);
    });
    """

    /// The certificate warning's mark: a shield, on a 32 square, the only drawing on an error page.
    private static let shield = #"<svg class="shield" viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 3.5l10 3.8v7.4c0 6.3-4.1 10.8-10 13-5.9-2.2-10-6.7-10-13V7.3z"/><path d="M16 10v7"/><circle cx="16" cy="21.3" r="1.3" fill="currentColor" stroke="none"/></svg>"#

    /// `text`, escaped, with the places Japanese may break marked: before a word that starts a phrase, not before the
    /// particles and endings that belong to the word they follow. WebKit breaks it between any two letters otherwise.
    /// In every language the path to a setting ("Settings › Network") holds together at its ›, and in Chinese and
    /// Japanese all of it between its quotes, where a name could break too.
    static func phrased(_ text: String, language: String) -> String {
        let text = text.replacingOccurrences(of: " › ", with: "\u{a0}›\u{a0}")
        let quotedPath = "[“「][^“”「」]*›[^“”「」]*[”」]"
        if language.hasPrefix("zh") {
            return escape(text).replacingOccurrences(of: quotedPath, with: #"<span class="path">$0</span>"#, options: .regularExpression)
        }
        guard language.hasPrefix("ja") else { return escape(text) }
        let path = text.range(of: quotedPath, options: .regularExpression)
        let words = NLTokenizer(unit: .word)
        words.setLanguage(.japanese)
        words.string = text
        var out = "", end = text.startIndex
        func isKana(_ c: Character) -> Bool { c.unicodeScalars.allSatisfy { (0x3040...0x309F).contains($0.value) } }
        for range in words.tokens(for: text.startIndex..<text.endIndex) {
            let between = text[end..<range.lowerBound]
            // An opening bracket stays with the word after it, anything else between with the one before.
            let opening = between.last.map { "「『（(〈《“".contains($0) } == true
            let starts = end > text.startIndex && !(text[range].first.map(isKana) ?? true)
            out += escape(String(opening ? between.dropLast() : between))
            // After a mark any word may start a line, but not after a path's ›, nor inside its quotes.
            let inPath = between.contains("›") || path.map { text.index(after: $0.lowerBound) < range.lowerBound && range.upperBound < $0.upperBound } == true
            if !inPath, starts || (!between.isEmpty && end > text.startIndex) { out += "<wbr>" }
            if opening, let bracket = between.last { out += escape(String(bracket)) }
            out += escape(String(text[range]))
            end = range.upperBound
        }
        return out + escape(String(text[end...]))
    }

    /// Safe anywhere in the page: in text and in a quoted attribute.
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
    }
}

/// A page that didn't load because the Mac was offline loads again by itself once the network is back, as Chrome's
/// does: one watch on the network while any such page is showing, and none otherwise.
@MainActor
enum OfflineRetry {
    /// Each web view showing the offline page, and the address it's for.
    private static let waiting = NSMapTable<WKWebView, NSURL>.weakToStrongObjects()
    private static var monitor: NWPathMonitor?
    private static var gate = Gate()

    /// Tells coming back online from having been online all along: the watch's first word only says how things
    /// are, so a page that failed while the Mac looked connected isn't reloaded in a loop.
    struct Gate {
        private var wasOffline = false

        /// True when this is the network coming back.
        mutating func note(online: Bool) -> Bool {
            if !online { wasOffline = true; return false }
            defer { wasOffline = false }
            return wasOffline
        }
    }

    static func wait(_ webView: WKWebView, for url: URL) {
        waiting.setObject(url as NSURL, forKey: webView)
        guard monitor == nil else { return }
        gate = Gate()
        let watch = NWPathMonitor()
        watch.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in noted(online: online) }
        }
        watch.start(queue: .main)
        monitor = watch
    }

    static func forget(_ webView: WKWebView) {
        guard waiting.object(forKey: webView) != nil else { return }
        waiting.removeObject(forKey: webView)
        stopIfIdle()
    }

    private static func noted(online: Bool) {
        guard gate.note(online: online) else { return }
        let pages = (waiting.keyEnumerator().allObjects as? [WKWebView]) ?? []
        for webView in pages {
            let url = waiting.object(forKey: webView) as URL?
            waiting.removeObject(forKey: webView)
            // Still on that offline page: anywhere else, it's been left.
            guard let url, webView.url == url, !webView.isLoading else { continue }
            webView.reload()
        }
        stopIfIdle()
    }

    private static func stopIfIdle() {
        guard waiting.count == 0 else { return }
        monitor?.cancel()
        monitor = nil
    }
}
