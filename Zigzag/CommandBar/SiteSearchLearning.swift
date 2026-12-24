import Foundation
import WebKit

/// Learns how a site searches when you search on it (specs/settings.md, Sites you search on). A script in Zigzag's
/// own world notes a search sent from the site's own box: a form sent by GET with one text field you typed in, or
/// Enter in a text field whose destination address gains a query parameter holding what you typed. Its address
/// becomes the site's search, or the one its OpenSearch description gives, fetched once, without cookies. Never from
/// a page only visited, a private window or the AI Apps profile.
@MainActor
final class SiteSearchLearning: NSObject, WKScriptMessageHandler {
    static let shared = SiteSearchLearning()
    static let messageName = "zigzagSiteSearch"

    /// The kind of field Enter was pressed in: text or search are searchable; the rest are sign-in fields and never
    /// teach a search address.
    enum FieldKind: String, Equatable {
        case text, search, password, email, username
        case currentPassword = "current-password"

        var isSearchable: Bool { self == .text || self == .search }
    }

    /// What the script sends: the form as it was sent, when the page let it go, what the page says of itself, or
    /// Enter in a text field (where it was pressed, what was typed and the kind of field).
    struct Submission: Equatable {
        /// The address the form sends to, before its fields.
        var action: URL?
        /// The fields in order, nil for the one you typed in.
        var pairs: [(name: String, value: String?)]
        var openSearch: URL?
        var siteName: String
        /// Where Enter was pressed, what was typed there, and the kind of field it was.
        var previous: URL?
        var typed: String?
        var field: FieldKind?

        static func == (a: Submission, b: Submission) -> Bool {
            a.action == b.action && a.openSearch == b.openSearch && a.siteName == b.siteName
                && a.previous == b.previous && a.typed == b.typed && a.field == b.field
                && a.pairs.map(\.name) == b.pairs.map(\.name) && a.pairs.map(\.value) == b.pairs.map(\.value)
        }

        init(action: URL?, pairs: [(name: String, value: String?)], openSearch: URL? = nil, siteName: String = "",
             previous: URL? = nil, typed: String? = nil, field: FieldKind? = nil) {
            self.action = action
            self.pairs = pairs
            self.openSearch = openSearch
            self.siteName = siteName
            self.previous = previous
            self.typed = typed
            self.field = field
        }

        init?(_ body: Any) {
            guard let body = body as? [String: Any] else { return nil }
            let form = body["form"] as? [String: Any]
            action = (form?["action"] as? String).flatMap(URL.init(string:))
            pairs = []
            for pair in form?["pairs"] as? [Any] ?? [] {
                guard let pair = pair as? [Any], pair.count == 2, let name = pair[0] as? String else { return nil }
                pairs.append((name, pair[1] as? String))
            }
            openSearch = (body["openSearch"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            siteName = body["siteName"] as? String ?? ""
            previous = nil
            typed = nil
            field = nil
            if let enter = body["enter"] {
                guard let enter = enter as? [String: Any], let previous = (enter["previous"] as? String).flatMap(URL.init(string:)),
                      let typed = enter["typed"] as? String, let field = (enter["field"] as? String).flatMap({ FieldKind(rawValue: $0) }) else { return nil }
                self.previous = previous
                self.typed = typed
                self.field = field
            }
        }
    }

    /// Each site's description while it's fetched: Enter in a form sends two notes, and both wait for the one fetch.
    private var fetching: [String: Task<Data?, Never>] = [:]

    static var script: WKUserScript {
        WKUserScript(source: watcher, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, message.frameInfo.isMainFrame, let tab = (message.webView as? BrowserWebView)?.owner else { return }
        let origin = message.frameInfo.securityOrigin
        receive(message.body, from: tab, scheme: origin.protocol, host: origin.host)
    }

    /// A search sent from `tab`'s page, or Enter in one of its text fields, on `host`; nothing from a private window,
    /// the AI Apps profile or a page that isn't https.
    @discardableResult
    func receive(_ body: Any, from tab: Tab, scheme: String, host: String, fetch: ((URL) async -> Data?)? = nil) -> Task<Bool, Never>? {
        guard !tab.isPrivate, tab.profile.getsYourData, scheme == "https", let submission = Submission(body) else { return nil }
        let profile = tab.profile.id
        let fetch = fetch ?? { await SiteSearchLearning.fetch($0, profile: profile) }
        if let previous = submission.previous, submission.typed != nil, submission.field != nil {
            let wait = Wait()
            wait.start(on: tab, after: previous)
            return Task {
                guard let destination = await wait.value() else { return false }
                return await learn(submission, onHost: host, destination: destination, fetch: fetch)
            }
        }
        return Task { await learn(submission, onHost: host, fetch: fetch) }
    }

    /// The address `tab` moves to after Enter in `previous`, within a few seconds. Only a change from after Enter
    /// counts: a tab already elsewhere teaches nothing. Watching starts now, before the page's navigation lands.
    @MainActor
    private final class Wait {
        private var continuation: CheckedContinuation<URL?, Never>?
        private var result: URL??
        private var token: SignalToken?
        private var timeout: DispatchWorkItem?

        func start(on tab: Tab, after previous: URL, within seconds: TimeInterval = 5) {
            guard tab.url == previous else { finish(nil); return }
            token = tab.changed.observe { [weak tab] change in
                guard case .url = change, let tab, let url = tab.url, url != previous else { return }
                MainActor.assumeIsolated { self.finish(url) }
            }
            let timeout = DispatchWorkItem { MainActor.assumeIsolated { self.finish(nil) } }
            self.timeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timeout)
        }

        func value() async -> URL? {
            if let result { return result }
            return await withCheckedContinuation { continuation in
                if let result { continuation.resume(returning: result) } else { self.continuation = continuation }
            }
        }

        private func finish(_ url: URL?) {
            guard result == nil else { return }
            result = .some(url)
            token?.cancel()
            token = nil
            timeout?.cancel()
            timeout = nil
            continuation?.resume(returning: url)
            continuation = nil
        }
    }

    /// Learns the site `host` is part of from a search sent there, or Enter in a text field that lands on
    /// `destination`; false when nothing is kept.
    @discardableResult
    func learn(_ submission: Submission, onHost host: String, destination: URL? = nil, fetch: @escaping (URL) async -> Data? = { await SiteSearchLearning.fetch($0) }) async -> Bool {
        guard let domain = SiteSearches.domain(of: host), !SiteSearches.knows(domain) else { return false }
        if let known = SiteSearches.learned.first(where: { $0.domain == domain }) {
            return SiteSearches.learn(domain: domain, name: known.name, template: known.template)
        }
        var template: String?
        if let destination, let previous = submission.previous, let typed = submission.typed, let field = submission.field {
            template = Self.urlTemplate(from: previous, to: destination, typed: typed, field: field)
        } else {
            template = Self.formTemplate(submission, domain: domain)
        }
        var name = Self.cleanName(submission.siteName)
        if let description = submission.openSearch, description.scheme?.lowercased() == "https",
           SiteSearches.domain(of: description.host()) == domain {
            let task = fetching[domain] ?? Task { await fetch(description) }
            fetching[domain] = task
            defer { if fetching[domain] == task { fetching[domain] = nil } }
            if let data = await task.value, let found = Self.openSearch(data), let address = SiteSearches.learnable(found.template, on: domain) {
                template = address
                if !found.name.isEmpty { name = found.name }
            }
        }
        guard let template else { return false }
        return SiteSearches.learn(domain: domain, name: name.isEmpty ? domain : name, template: template)
    }

    // MARK: - Forms

    /// Fields that carry who you are or a one-time key: a form with one is never kept, and an address is kept without it.
    private static let secretWords = ["token", "csrf", "xsrf", "nonce", "session", "sessid", "secret", "signature", "auth", "password", "passwd",
                                      "apikey", "api_key", "ticket", "otp", "jwt"]
    private static let secretNames: Set<String> = ["sid", "sig", "key", "state", "code"]

    private static func isSecret(_ name: String, _ value: String) -> Bool {
        let lower = name.lowercased()
        return value.count > 64 || secretNames.contains(lower) || secretWords.contains(where: lower.contains)
    }

    /// `address` without the ;jsessionid= Java sites add to the path before they know cookies work.
    private static func withoutPathSession(_ address: String) -> String {
        address.replacingOccurrences(of: ";jsessionid=[^/;?#&]*", with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// The search address a form sends to: https on `domain`, its fields in order with `%s` for the one you typed,
    /// encoded as a browser sends them; nil for anything else.
    static func formTemplate(_ submission: Submission, domain: String) -> String? {
        guard let action = submission.action, action.scheme?.lowercased() == "https", action.user() == nil, action.password() == nil,
              SiteSearches.domain(of: action.host()) == domain, submission.pairs.count(where: { $0.value == nil }) == 1,
              var components = URLComponents(url: action, resolvingAgainstBaseURL: false) else { return nil }
        var query: [String] = []
        for pair in submission.pairs {
            guard let name = encode(pair.name), !pair.name.isEmpty else { return nil }
            guard let value = pair.value else { query.append("\(name)=\(Self.marker)"); continue }
            guard !isSecret(pair.name, value), let encoded = encode(value) else { return nil }
            query.append("\(name)=\(encoded)")
        }
        // A GET form replaces the address's own query with its fields.
        components.percentEncodedQuery = query.joined(separator: "&")
        components.fragment = nil
        return components.string.map(withoutPathSession)?.replacingOccurrences(of: Self.marker, with: "%s")
    }

    /// Where the words go, until the address is put together: `%s` isn't a valid escape.
    private static let marker = "ZIGZAGSEARCHTERMS"

    /// application/x-www-form-urlencoded, as a form sends it: spaces as +.
    private static func encode(_ text: String) -> String? {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        allowed.insert(charactersIn: "*-._ ")
        return text.addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: " ", with: "+")
    }

    private static func cleanName(_ text: String) -> String {
        let line = text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return String(line.prefix(40))
    }

    // MARK: - Addresses

    private struct QueryItem {
        let name: String
        let value: String
        let rawName: String
        let rawValue: String?
    }

    /// The search address an address you land on reveals after Enter in a text field: the one query parameter that
    /// is new or changed from `previous` and whose decoded value equals `typed` exactly, with `%s` in its place and
    /// without any that looks like a key or token. Nil for sign-in fields, another site, an address that isn't https,
    /// a term already in the previous address, when no single parameter matches, or when another parameter also
    /// carries the typed text.
    static func urlTemplate(from previous: URL, to destination: URL, typed: String, field: FieldKind) -> String? {
        guard field.isSearchable else { return nil }
        guard previous.scheme?.lowercased() == "https", destination.scheme?.lowercased() == "https",
              destination.user() == nil, destination.password() == nil,
              let host = destination.host(), let domain = SiteSearches.domain(of: host),
              SiteSearches.domain(of: previous.host()) == domain else { return nil }
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let spaced = previous.absoluteString.replacingOccurrences(of: "+", with: " ")
        let decodedPrevious = spaced.removingPercentEncoding ?? spaced
        guard !previous.absoluteString.contains(typed), !decodedPrevious.contains(typed) else { return nil }
        let old = queryItems(previous), new = queryItems(destination)
        var candidates: [(offset: Int, item: QueryItem)] = []
        for (offset, item) in new.enumerated() {
            let unchanged = old.contains { $0.name == item.name && $0.value == item.value }
            if !unchanged, item.value == typed { candidates.append((offset, item)) }
        }
        guard candidates.count == 1, let chosen = candidates.first else { return nil }
        // Another parameter carrying the words would stay fixed in the template for every later search.
        guard !new.enumerated().contains(where: { $0.offset != chosen.offset && $0.element.value.contains(typed) }) else { return nil }
        let query = new.enumerated().compactMap { pair -> String? in
            let offset = pair.offset, item = pair.element
            if offset == chosen.offset { return "\(item.rawName)=\(Self.marker)" }
            if isSecret(item.name, item.value) { return nil }
            if let raw = item.rawValue { return "\(item.rawName)=\(raw)" }
            return item.rawName
        }.joined(separator: "&")
        guard var components = URLComponents(url: destination, resolvingAgainstBaseURL: false) else { return nil }
        components.percentEncodedQuery = query
        guard let address = components.string else { return nil }
        let template = withoutPathSession(address).replacingOccurrences(of: Self.marker, with: "%s")
        return template.components(separatedBy: "%s").count == 2 ? template : nil
    }

    private static func queryItems(_ url: URL) -> [QueryItem] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let query = components.percentEncodedQuery, !query.isEmpty else { return [] }
        return query.split(separator: "&", omittingEmptySubsequences: true).map { piece in
            let pair = piece.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawName = String(pair[0])
            let rawValue = pair.count > 1 ? String(pair[1]) : nil
            return QueryItem(name: decode(rawName), value: decode(rawValue ?? ""), rawName: rawName, rawValue: rawValue)
        }
    }

    /// Percent-decoded, with `+` read as a space.
    private static func decode(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    // MARK: - OpenSearch

    /// The name and search address an OpenSearch description gives: its text/html address fetched by GET, with
    /// `%s` for {searchTerms}; nil when it has none, or one with a parameter Zigzag can't fill.
    static func openSearch(_ data: Data) -> (name: String, template: String)? {
        let reader = OpenSearchReader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse() else { return nil }
        for url in reader.urls where url.type.lowercased() == "text/html" && ["", "get"].contains(url.method.lowercased()) {
            var template = url.template
            if !url.params.isEmpty {
                let extra = url.params.map { "\($0.name)=\($0.value)" }.joined(separator: "&")
                template += (template.contains("?") ? "&" : "?") + extra
            }
            guard template.components(separatedBy: "{searchTerms}").count == 2 else { continue }
            template = template.replacingOccurrences(of: "{searchTerms}", with: "%s")
            let fills = ["inputEncoding": "UTF-8", "outputEncoding": "UTF-8", "language": "*", "count": "20",
                         "startIndex": url.indexOffset ?? "1", "startPage": url.pageOffset ?? "1"]
            for (name, value) in fills { template = template.replacingOccurrences(of: "{\(name)}", with: value) }
            // Optional ones are left empty.
            template = template.replacingOccurrences(of: #"\{[A-Za-z:]+\?\}"#, with: "", options: .regularExpression)
            guard !template.contains("{"), !template.contains("}") else { continue }
            return (cleanName(reader.shortName), template)
        }
        return nil
    }

    nonisolated private final class OpenSearchReader: NSObject, XMLParserDelegate {
        struct Address { var type = "", method = "", template = "", indexOffset: String?, pageOffset: String?, params: [(name: String, value: String)] = [] }
        var urls: [Address] = []
        var shortName = ""
        private var text = ""
        private var inURL = false

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            text = ""
            if local == "Url" {
                inURL = true
                urls.append(Address(type: attributes["type"] ?? "", method: attributes["method"] ?? "", template: attributes["template"] ?? "",
                                    indexOffset: attributes["indexOffset"], pageOffset: attributes["pageOffset"]))
            } else if local == "Param", inURL, let name = attributes["name"], let value = attributes["value"], !urls.isEmpty {
                urls[urls.count - 1].params.append((name, value))
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            if local == "Url" { inURL = false }
            if local == "ShortName", shortName.isEmpty { shortName = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    /// The description, from the site itself: no cookies, no cache, at most 100 KB, and only redirected within the
    /// site over https.
    nonisolated static func fetch(_ url: URL, profile: UUID? = nil) async -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.followsSecureDNS(of: profile)
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration, delegate: SameSite(domain: SiteSearches.domain(of: url.host())), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: url), let http = response as? HTTPURLResponse,
              http.statusCode == 200, data.count <= 100_000 else { return nil }
        return data
    }

    nonisolated private final class SameSite: NSObject, URLSessionTaskDelegate {
        let domain: String?
        init(domain: String?) { self.domain = domain }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            guard let url = request.url, url.scheme?.lowercased() == "https", domain != nil, SiteSearches.domain(of: url.host()) == domain else {
                return completionHandler(nil)
            }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // A server's certificate is checked as usual; a request for a password or a certificate of yours is refused.
            completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }
    }

    // MARK: - The page's side

    /// Reads a form as it's sent: what `formTemplate` needs, or null when it isn't a search. `typed(field)` says
    /// whether you typed in a field. Kept apart so tests can call it.
    static let reader = """
    (form, submitter, typed) => {
      const method = ((submitter && submitter.getAttribute('formmethod')) || form.getAttribute('method') || 'get').toLowerCase();
      if (method !== 'get') return null;
      let field = null;
      for (const el of form.elements) {
        if (el.disabled) continue;
        if (el instanceof HTMLTextAreaElement) return null;
        if (el instanceof HTMLSelectElement) {
          for (const option of el.options) if (option.selected !== option.defaultSelected) return null;
          continue;
        }
        if (!(el instanceof HTMLInputElement)) continue;
        const type = el.type;
        if (['hidden', 'submit', 'image', 'button', 'reset'].includes(type)) continue;
        if (type === 'checkbox' || type === 'radio') { if (el.checked !== el.defaultChecked) return null; continue; }
        if (type === 'text' || type === 'search') { if (field) return null; field = el; continue; }
        return null;
      }
      if (!field || !field.name || !field.value.trim() || !typed(field)) return null;
      const tokens = value => (value || '').toLowerCase().split(/\\s+/).filter(Boolean);
      const signIn = tokens => tokens.includes('username') || tokens.includes('current-password');
      if (signIn(tokens(field.getAttribute('autocomplete')))) return null;
      if (signIn(tokens(form.getAttribute('autocomplete')))) return null;
      let data;
      try { data = submitter ? new FormData(form, submitter) : new FormData(form); } catch (_) { data = new FormData(form); }
      const pairs = [];
      let marked = false;
      for (const [name, value] of data) {
        if (typeof value !== 'string') return null;
        if (!marked && name === field.name && value === field.value) { pairs.push([name, null]); marked = true; } else pairs.push([name, value]);
      }
      if (!marked) return null;
      const action = submitter && submitter.hasAttribute('formaction') ? submitter.formAction : form.action;
      return { action, pairs };
    }
    """

    /// Reads Enter in a text field as `urlTemplate` needs: where it was pressed, what was typed, and the kind of
    /// field. Sign-in fields (password, email, username, current-password) are refused here and by `urlTemplate`.
    static let enterReader = """
    (input, typed) => {
      if (!(input instanceof HTMLInputElement) || input.disabled) return null;
      const type = (input.type || 'text').toLowerCase();
      if (type !== 'text' && type !== 'search') return null;
      const tokens = value => (value || '').toLowerCase().split(/\\s+/).filter(Boolean);
      const signIn = tokens => tokens.includes('username') || tokens.includes('current-password');
      if (signIn(tokens(input.getAttribute('autocomplete')))) return null;
      if (input.form && signIn(tokens(input.form.getAttribute('autocomplete')))) return null;
      if (!input.value.trim() || !typed(input)) return null;
      return { previous: location.href, typed: input.value, field: type };
    }
    """

    /// Notes fields you typed in, then Enter in one or a form sent from one. A form's note goes once the page's own
    /// handlers have run: a form the page sends itself gives no address, only its OpenSearch description.
    private static let watcher = """
    (() => {
      if (window.top !== window || window.__zigzagSiteSearch) return;
      window.__zigzagSiteSearch = true;
      const read = \(reader);
      const enter = \(enterReader);
      const typed = new WeakSet();
      const searchLink = () => document.querySelector('link[rel~="search" i][type="application/opensearchdescription+xml" i][href]');
      const siteName = link => {
        const meta = document.querySelector('meta[property="og:site_name"][content], meta[name="application-name"][content]');
        return (meta && meta.content) || (link && link.title) || '';
      };
      const post = message => { try { window.webkit.messageHandlers.\(messageName).postMessage(message); } catch (_) {} };
      document.addEventListener('input', e => { if (e.isTrusted && e.target instanceof HTMLInputElement) typed.add(e.target); }, true);
      window.addEventListener('keydown', e => {
        if (!e.isTrusted || e.repeat || e.key !== 'Enter' || !(e.target instanceof HTMLInputElement)) return;
        let capture = null;
        try { capture = enter(e.target, f => typed.has(f)); } catch (_) {}
        if (!capture) return;
        const link = searchLink();
        post({ enter: capture, openSearch: link ? link.href : '', siteName: siteName(link) });
      }, true);
      window.addEventListener('submit', e => {
        const form = e.target;
        if (!e.isTrusted || !(form instanceof HTMLFormElement)) return;
        let found = null;
        try { found = read(form, e.submitter, f => typed.has(f)); } catch (_) {}
        if (!found) return;
        const link = searchLink();
        const name = siteName(link);
        setTimeout(() => {
          post({ form: e.defaultPrevented ? null : found, openSearch: link ? link.href : '', siteName: name });
        }, 0);
      }, true);
    })();
    """
}
