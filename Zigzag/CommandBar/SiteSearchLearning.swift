import Foundation
import WebKit

/// Learns how a site searches when you search on it (specs/settings.md, Sites you search on). A script in Zigzag's
/// own world notes a search sent from the site's own box: a form sent by GET with one text field you typed in. Its
/// address becomes the site's search, or the one its OpenSearch description gives, fetched once, without cookies.
/// Never from a page only visited, a private window or the AI Apps profile.
@MainActor
final class SiteSearchLearning: NSObject, WKScriptMessageHandler {
    static let shared = SiteSearchLearning()
    static let messageName = "zigzagSiteSearch"

    /// What the script sends: the form as it was sent, when the page let it go, and what the page says of itself.
    struct Submission: Equatable {
        /// The address the form sends to, before its fields.
        var action: URL?
        /// The fields in order, nil for the one you typed in.
        var pairs: [(name: String, value: String?)]
        var openSearch: URL?
        var siteName: String

        static func == (a: Submission, b: Submission) -> Bool {
            a.action == b.action && a.openSearch == b.openSearch && a.siteName == b.siteName
                && a.pairs.map(\.name) == b.pairs.map(\.name) && a.pairs.map(\.value) == b.pairs.map(\.value)
        }

        init(action: URL?, pairs: [(name: String, value: String?)], openSearch: URL? = nil, siteName: String = "") {
            self.action = action
            self.pairs = pairs
            self.openSearch = openSearch
            self.siteName = siteName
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
        }
    }

    /// Sites whose description is being fetched, so a second search there doesn't fetch it again.
    private var fetching: Set<String> = []

    static var script: WKUserScript {
        WKUserScript(source: watcher, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, message.frameInfo.isMainFrame, let tab = (message.webView as? BrowserWebView)?.owner else { return }
        let origin = message.frameInfo.securityOrigin
        receive(message.body, from: tab, scheme: origin.protocol, host: origin.host)
    }

    /// A search sent from `tab`'s page, on `host`; nothing from a private window, the AI Apps profile or a page that
    /// isn't https.
    @discardableResult
    func receive(_ body: Any, from tab: Tab, scheme: String, host: String, fetch: @escaping (URL) async -> Data? = SiteSearchLearning.fetch) -> Task<Bool, Never>? {
        guard !tab.isPrivate, tab.profile.getsYourData, scheme == "https", let submission = Submission(body) else { return nil }
        return Task { await learn(submission, onHost: host, fetch: fetch) }
    }

    /// Learns the site `host` is part of from a search sent there; false when nothing is kept.
    @discardableResult
    func learn(_ submission: Submission, onHost host: String, fetch: (URL) async -> Data? = SiteSearchLearning.fetch) async -> Bool {
        guard let domain = SiteSearches.domain(of: host), !SiteSearches.knows(domain) else { return false }
        if let known = SiteSearches.learned.first(where: { $0.domain == domain }) {
            return SiteSearches.learn(domain: domain, name: known.name, template: known.template)
        }
        var template = Self.formTemplate(submission, domain: domain)
        var name = Self.cleanName(submission.siteName)
        if let description = submission.openSearch, description.scheme?.lowercased() == "https",
           SiteSearches.domain(of: description.host()) == domain, !fetching.contains(domain) {
            fetching.insert(domain)
            defer { fetching.remove(domain) }
            if let data = await fetch(description), let found = Self.openSearch(data),
               SiteSearches.domain(ofTemplate: found.template) == domain {
                template = found.template
                if !found.name.isEmpty { name = found.name }
            }
        }
        guard let template else { return false }
        return SiteSearches.learn(domain: domain, name: name.isEmpty ? domain : name, template: template)
    }

    // MARK: - Forms

    /// Hidden fields that carry who you are or a one-time key: such a form is never kept.
    private static let secretWords = ["token", "csrf", "xsrf", "nonce", "session", "secret", "signature", "auth", "password", "passwd",
                                      "apikey", "api_key", "ticket", "otp", "jwt"]
    private static let secretNames: Set<String> = ["sid", "sig", "key", "state", "code"]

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
            let lower = pair.name.lowercased()
            if value.count > 64 || secretNames.contains(lower) || secretWords.contains(where: lower.contains) { return nil }
            guard let encoded = encode(value) else { return nil }
            query.append("\(name)=\(encoded)")
        }
        // A GET form replaces the address's own query with its fields.
        components.percentEncodedQuery = query.joined(separator: "&")
        components.fragment = nil
        return components.string?.replacingOccurrences(of: Self.marker, with: "%s")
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
    nonisolated static func fetch(_ url: URL) async -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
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

    /// Notes fields you typed in, then a form sent from one. The note goes once the page's own handlers have run:
    /// a form the page sends itself gives no address, only its OpenSearch description.
    private static let watcher = """
    (() => {
      if (window.top !== window || window.__zigzagSiteSearch) return;
      window.__zigzagSiteSearch = true;
      const read = \(reader);
      const typed = new WeakSet();
      document.addEventListener('input', e => { if (e.isTrusted && e.target instanceof HTMLInputElement) typed.add(e.target); }, true);
      window.addEventListener('submit', e => {
        const form = e.target;
        if (!e.isTrusted || !(form instanceof HTMLFormElement)) return;
        let found = null;
        try { found = read(form, e.submitter, f => typed.has(f)); } catch (_) {}
        if (!found) return;
        const link = document.querySelector('link[rel~="search" i][type="application/opensearchdescription+xml" i][href]');
        const meta = document.querySelector('meta[property="og:site_name"][content], meta[name="application-name"][content]');
        const siteName = (meta && meta.content) || (link && link.title) || '';
        setTimeout(() => {
          window.webkit.messageHandlers.\(messageName).postMessage({
            form: e.defaultPrevented ? null : found, openSearch: link ? link.href : '', siteName
          });
        }, 0);
      }, true);
    })();
    """
}
