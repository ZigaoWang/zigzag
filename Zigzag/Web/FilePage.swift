import AppKit
import UniformTypeIdentifiers
import WebKit

/// A file as a page in a tab (#566): Markdown formatted, text and code as numbered lines, JSON as a tree, CSV as a
/// table. zigzag://<kind>?url=<the file>, served by Zigzag's own pages' scheme handler. A local file, or a web response
/// of one of these kinds, comes here instead of showing raw or downloading (`Tab`'s response check). The address bar
/// shows the file's own address.
///
/// The page runs nothing: its policy allows no scripts, frames, forms or fonts, and the HTML (`MarkdownHTML`,
/// `CodeHTML`, `JSONHTML`, `CSVHTML`) carries none. Pictures from a local Markdown file come through `pictureHost`,
/// only from the folder a file page could read (`Tab.readAccess`). Preview and Raw (Source, for Markdown) switch with
/// a link to `#zigzag-source`, and text's Wrap with one to `#zigzag-nowrap`, so each tab keeps its own choice in its
/// address and its Back and Forward.
@MainActor
enum FilePage {
    enum Kind: String, CaseIterable, Sendable {
        case markdown, text, json, csv
    }

    nonisolated static let scheme = "zigzag"
    nonisolated static let pictureHost = "markdown-picture"
    nonisolated static let sourceAnchor = MarkdownHTML.reservedAnchor
    nonisolated static let noWrapAnchor = "zigzag-nowrap"
    /// Past this, a file opens as it would without the viewer.
    nonisolated static let maxBytes = 16 << 20
    nonisolated static let maxPictureBytes = 32 << 20
    /// Past this, JSON opens with only its first levels unfolded, and text without colors.
    nonisolated static let bigBytes = 2 << 20

    /// What the page may do: show itself, its styles and pictures. Nothing runs, loads into a frame or submits.
    nonisolated static let policy = "default-src 'none'; img-src http: https: data: \(scheme):; style-src 'unsafe-inline'; "
        + "script-src 'none'; object-src 'none'; frame-src 'none'; child-src 'none'; font-src 'none'; media-src 'none'; "
        + "connect-src 'none'; form-action 'none'; base-uri 'none'"

    // MARK: Which files

    /// The kind a file's name says: its extension, or a whole name like Makefile.
    nonisolated static func kind(ofName url: URL) -> Kind? {
        switch url.pathExtension.lowercased() {
        case "md", "markdown": return .markdown
        case "json", "jsonl", "ndjson", "geojson", "webmanifest": return .json
        case "csv", "tsv": return .csv
        default: return CodeHTML.isTextName(url) ? .text : nil
        }
    }

    /// The kind a web response's type says. Plain text goes by its address, as a .md, .json or .csv file there is
    /// sent as text/plain as often as not.
    nonisolated static func kind(ofType mime: String, at url: URL) -> Kind? {
        switch mime {
        case "text/markdown", "text/x-markdown": return .markdown
        case "application/json", "text/json", "application/x-ndjson", "application/jsonl": return .json
        case "text/csv", "application/csv", "text/tab-separated-values": return .csv
        case "text/plain": return kind(ofName: url) ?? .text
        case "text/javascript", "application/javascript", "application/x-javascript", "text/css", "application/x-sh",
             "application/toml", "application/yaml", "application/x-yaml", "text/yaml", "text/x-diff", "text/x-patch":
            return .text
        default:
            if mime.hasPrefix("application/"), mime.hasSuffix("+json") { return .json }
            if mime.hasPrefix("text/x-"), mime != "text/x-component" { return .text }
            return nil
        }
    }

    /// Which viewer shows a page's response: a local file by its name, else as text when it's sent as plain text, a
    /// web one by its type. Never one sent as a download, past `maxBytes`, anything but a whole reply, or a local
    /// file that isn't text after all.
    nonisolated static func kind(for response: URLResponse, isGet: Bool) -> Kind? {
        guard isGet, let url = response.url else { return nil }
        if url.isFileURL {
            let plain = response.mimeType?.lowercased() == "text/plain"
            guard let kind = kind(ofName: url) ?? (plain ? .text : nil), response.expectedContentLength <= Int64(maxBytes) else { return nil }
            return kind == .markdown || looksLikeText(url) ? kind : nil
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        if let http = response as? HTTPURLResponse {
            guard http.statusCode == 200 else { return nil }
            let disposition = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
            if disposition.hasPrefix("attachment") { return nil }
        }
        if response.expectedContentLength > Int64(maxBytes) { return nil }
        return kind(ofType: (response.mimeType ?? "").lowercased(), at: url)
    }

    /// Whether the viewer's own fetch got a web page, not the file WebKit was sent (#748): a site's service worker
    /// that answered with text, while the site itself sends HTML. The tab shows the page then, as without the viewer.
    nonisolated static func isWebPage(type: String?, data: Data, at url: URL) -> Bool {
        let mime = (type ?? "").lowercased()
        if !mime.isEmpty, mime != "application/octet-stream" { return kind(ofType: mime, at: url) == nil }
        return looksLikeHTML(data)
    }

    /// The bytes start as an HTML document does, after any byte-order mark and white space.
    nonisolated static func looksLikeHTML(_ data: Data) -> Bool {
        var head = data.prefix(1024)
        if head.starts(with: [0xEF, 0xBB, 0xBF]) { head = head.dropFirst(3) }
        let text = String(decoding: head, as: UTF8.self).drop(while: \.isWhitespace).lowercased()
        return ["<!doctype html", "<html", "<head", "<body"].contains { tag in
            guard text.hasPrefix(tag) else { return false }
            guard let next = text.dropFirst(tag.count).first else { return true }
            return next == ">" || next.isWhitespace
        }
    }

    /// The start of a local file reads as text: no zero bytes, unless it's UTF-16 with its mark. A .ts video or a
    /// .log that's really binary opens as it would without the viewer.
    nonisolated static func looksLikeText(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 4096)) ?? Data()
        return head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) || !head.contains(0)
    }

    // MARK: Addresses

    /// Where the viewer shows a file: its address without its fragment, which becomes the page's own.
    nonisolated static func address(for source: URL, kind: Kind = .markdown) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = kind.rawValue
        var bare = URLComponents(url: source, resolvingAgainstBaseURL: true)
        let fragment = bare?.percentEncodedFragment
        bare?.fragment = nil
        let text = bare?.string ?? source.absoluteString
        parts.percentEncodedQuery = "url=" + (text.addingPercentEncoding(withAllowedCharacters: queryValue) ?? "")
        parts.percentEncodedFragment = fragment
        return parts.url!
    }

    private nonisolated static let queryValue: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~/:")
        return set
    }()

    /// The viewer a page is.
    nonisolated static func kind(of page: URL?) -> Kind? {
        guard let page, page.scheme?.lowercased() == scheme, let kind = page.host().flatMap(Kind.init(rawValue:)) else { return nil }
        return source(of: page) != nil ? kind : nil
    }

    /// The file a viewer address shows, with the page's fragment unless it's a switch's.
    nonisolated static func source(of page: URL?) -> URL? {
        guard let page, page.scheme?.lowercased() == scheme, page.host().flatMap(Kind.init(rawValue:)) != nil,
              let parts = URLComponents(url: page, resolvingAgainstBaseURL: false),
              let text = parts.queryItems?.first(where: { $0.name == "url" })?.value,
              var source = URLComponents(string: text),
              ["file", "http", "https"].contains(source.scheme?.lowercased() ?? "") else { return nil }
        if let fragment = parts.percentEncodedFragment, fragment != sourceAnchor, fragment != noWrapAnchor, !fragment.isEmpty {
            source.percentEncodedFragment = fragment
        }
        return source.url
    }

    nonisolated static func isViewer(_ page: URL?) -> Bool { kind(of: page) != nil }
    nonisolated static func isMarkdown(_ page: URL?) -> Bool { kind(of: page) == .markdown }

    /// Whether a page may send its tab to `target`, one of Zigzag's own pages: a viewer only within itself (its
    /// headings, its switches); Zigzag's other pages as before.
    nonisolated static func mayLink(fromHost sourceHost: String, current: URL?, to target: URL) -> Bool {
        guard Kind(rawValue: sourceHost) != nil else { return true }
        return kind(of: target) != nil && kind(of: target) == kind(of: current)
            && source(of: target).map(\.withoutFragment) == source(of: current).map(\.withoutFragment)
    }

    // MARK: Links to files

    nonisolated static let fileLinkMessage = "zigzagFileLink"

    /// A click on a local Markdown file's link to another file, which WebKit won't follow from Zigzag's own page, goes
    /// to the tab instead (#594).
    static let fileLinkClicks = WKUserScript(source: """
    (() => {
      if (location.protocol !== '\(scheme):' || location.host !== '\(Kind.markdown.rawValue)') return;
      const open = (e, newTab) => {
        const link = e.composedPath().find((n) => n instanceof Element && n.localName === 'a' && n.hasAttribute('href'));
        if (!link || !/^file:/i.test(link.href)) return;
        e.preventDefault();
        try { window.webkit.messageHandlers.\(fileLinkMessage).postMessage({ url: link.href, newTab, front: e.shiftKey }); } catch (error) {}
      };
      addEventListener('click', (e) => { if (e.button === 0 && !e.ctrlKey) open(e, e.metaKey); }, true);
      addEventListener('auxclick', (e) => { if (e.button === 1) open(e, true); }, true);
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)

    // MARK: Serving

    private static var running: [ObjectIdentifier: Task<Void, Never>] = [:]

    static func stop(_ task: any WKURLSchemeTask) {
        running.removeValue(forKey: ObjectIdentifier(task))?.cancel()
    }

    static func serve(_ task: any WKURLSchemeTask, in webView: WKWebView) {
        guard let url = task.request.url, let kind = kind(of: url), let source = source(of: url)?.withoutFragment else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let access = source.isFileURL ? Tab.readAccess(for: source) : nil
        let labels = Labels.current
        let style = PageStyle.variables(theme: HistoryPage.theme(for: webView)) + css
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let userAgent = webView.customUserAgent
        let id = ObjectIdentifier(task)
        running[id] = Task { [weak webView] in
            var data: Data?
            var encoding: String?
            if source.isFileURL {
                data = await Task.detached { readFile(source, limit: maxBytes) }.value
            } else if let webView, let fetched = await PDFViewerView.fetchNamingEncoding(source, from: webView, userAgent: userAgent, limit: maxBytes),
                      !isWebPage(type: fetched.type, data: fetched.data, at: source) {
                (data, encoding) = (fetched.data, fetched.encoding)
            }
            guard !Task.isCancelled, running[id] != nil else { return }
            guard let data else {
                running[id] = nil
                // Couldn't fetch or read it again: the tab opens the file as it would without the viewer.
                if let tab = (webView as? BrowserWebView)?.owner, tab.webView === webView {
                    task.didFailWithError(URLError(.cancelled))
                    tab.fileViewerFailed(on: source)
                    return
                }
                task.didFailWithError(URLError(source.isFileURL ? .fileDoesNotExist : .cannotLoadFromNetwork))
                return
            }
            let page = await Task.detached {
                Data(html(for: text(of: data, encoding: encoding), kind: kind, source: source, access: access, labels: labels, style: style,
                          language: language).utf8)
            }.value
            guard !Task.isCancelled, running.removeValue(forKey: id) != nil else { return }
            respond(task, url: url, type: "text/html; charset=utf-8", data: page)
        }
    }

    /// A picture beside a local file the viewer shows, only from where that file's page could read.
    static func servePicture(_ task: any WKURLSchemeTask) {
        guard let url = task.request.url, let document = task.request.mainDocumentURL, kind(of: document) == .markdown,
              let source = source(of: document), source.isFileURL,
              let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              let file = URL(string: text), mayShowPicture(file, access: Tab.readAccess(for: source.withoutFragment)),
              let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image), let mime = type.preferredMIMEType else {
            task.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }
        let id = ObjectIdentifier(task)
        running[id] = Task {
            let data = await Task.detached { readFile(file, limit: maxPictureBytes) }.value
            guard !Task.isCancelled, running.removeValue(forKey: id) != nil else { return }
            guard let data else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
            respond(task, url: url, type: mime, data: data)
        }
    }

    private static func respond(_ task: any WKURLSchemeTask, url: URL, type: String, data: Data) {
        let headers = ["Content-Type": type, "Content-Length": String(data.count), "Content-Security-Policy": policy,
                       "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store"]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? URLResponse(url: url, mimeType: type, expectedContentLength: data.count, textEncodingName: nil)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    /// Where a local file's picture is shown from.
    nonisolated static func pictureAddress(for file: URL) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = pictureHost
        parts.percentEncodedQuery = "url=" + (file.absoluteString.addingPercentEncoding(withAllowedCharacters: queryValue) ?? "")
        return parts.url!
    }

    /// A picture inside `access` (the file's folder, or only the file itself), its links followed first, so one
    /// pointing out of the folder is refused.
    nonisolated static func mayShowPicture(_ file: URL, access: URL) -> Bool {
        guard file.isFileURL, (file.host() ?? "").isEmpty else { return false }
        let path = file.standardizedFileURL.resolvingSymlinksInPath().path
        let root = access.standardizedFileURL.resolvingSymlinksInPath().path
        guard access.hasDirectoryPath || (try? access.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    nonisolated private static func readFile(_ url: URL, limit: Int) -> Data? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { return nil }
        return try? Data(contentsOf: url)
    }

    /// The file's text: UTF-8 (a byte-order mark dropped), UTF-16 with its mark, else the charset the reply named
    /// (`encoding`, an IANA name like gbk), else Windows Latin 1, as browsers read plain text.
    nonisolated static func text(of data: Data, encoding name: String? = nil) -> String {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]), let text = String(data: bytes, encoding: .utf16) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        if let named = name.flatMap(Self.encoding(named:)), named != .utf8, let text = String(data: bytes, encoding: named) { return text }
        if let text = String(data: bytes, encoding: .utf8) { return text }
        return String(data: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self)
    }

    /// The encoding an IANA charset name stands for, nil for one macOS doesn't know.
    nonisolated static func encoding(named name: String) -> String.Encoding? {
        let cf = CFStringConvertIANACharSetNameToEncoding(name.trimmingCharacters(in: .whitespaces) as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    // MARK: The page

    /// The words on the page's switches, in Zigzag's language.
    struct Labels: Sendable {
        var preview: String
        var source: String
        var raw: String
        var group: String
        var wrap: String

        nonisolated static var current: Labels {
            Labels(preview: String(localized: "markdown.preview", defaultValue: "Preview", comment: "Switch at the top of a Markdown file shown in a tab: shows the file formatted."),
                   source: String(localized: "markdown.source", defaultValue: "Source", comment: "Switch at the top of a Markdown file shown in a tab: shows the file's plain text."),
                   raw: String(localized: "file.raw", defaultValue: "Raw", comment: "Switch at the top of a text, code, JSON or CSV file shown in a tab, beside Preview: shows the file exactly as it is, with no line numbers, colors, tree or table."),
                   group: String(localized: "markdown.view", defaultValue: "View", comment: "Accessibility label of the Preview and Source switch on a Markdown file shown in a tab."),
                   wrap: String(localized: "file.wrap", defaultValue: "Wrap", comment: "Toggle at the top of a text or code file shown in a tab: when on, long lines wrap to the window's width; when off, they run on and the page scrolls sideways."))
        }
    }

    nonisolated static func html(for text: String, kind: Kind = .markdown, source: URL, access: URL?,
                                 labels: Labels, style: String, language: String) -> String {
        func escape(_ s: String) -> String { MarkdownHTML.escape(s) }
        let name = source.lastPathComponent.removingPercentEncoding ?? source.lastPathComponent
        var title = name
        var body = ""
        switch kind {
        case .markdown:
            let rendered = MarkdownHTML.render(text, base: source) { file in
                guard let access, mayShowPicture(file, access: access) else { return nil }
                return pictureAddress(for: file)
            }
            title = rendered.title.flatMap { $0.isEmpty ? nil : $0 } ?? name
            body = rendered.body
        case .text:
            body = lines(text, language: text.utf8.count <= bigBytes ? CodeHTML.language(for: source) : nil)
        case .json:
            do {
                let tree = try JSONHTML.render(text, openDepth: text.utf8.count <= bigBytes ? .max : 2)
                body = "<div class=\"tree\">\n" + tree + "</div>\n"
            } catch {
                let note = String(localized: "Line \(error.line) isn’t valid JSON, so the file shows as text.",
                                  comment: "Above a .json file shown in a tab that can't be read as JSON, which then shows as plain text. The placeholder is the line number where it goes wrong.")
                body = "<p class=\"note\">\(escape(note))</p>\n" + lines(text, language: text.utf8.count <= bigBytes ? Languages.json : nil)
            }
        case .csv:
            let ext = source.pathExtension.lowercased()
            let table = CSVHTML.render(text, tabs: ext == "tsv")
            if table.shown < table.rows {
                let note = String(localized: "The first \(table.shown) of \(table.rows) rows. Raw shows them all.",
                                  comment: "Above a long CSV file shown in a tab as a table, when the table holds only its first rows. The placeholders are how many rows it shows, then how many the file has.")
                body = "<p class=\"note\">\(escape(note))</p>\n"
            }
            if table.shownColumns < table.columns {
                let note = String(localized: "The first \(table.shownColumns) of \(table.columns) columns. Raw shows them all.",
                                  comment: "Above a very wide CSV file shown in a tab as a table, when the table holds only its first columns. The placeholders are how many columns it shows, then how many the file has.")
                body += "<p class=\"note\">\(escape(note))</p>\n"
            }
            body += table.table
        }
        var page = ""
        page.reserveCapacity(body.utf8.count + text.utf8.count * 2 + 16_000)
        page += "<!doctype html>\n<html lang=\"\(escape(language))\">\n<head>\n<meta charset=\"utf-8\">\n"
        page += "<meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\">\n"
        page += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n<meta name=\"referrer\" content=\"no-referrer\">\n"
        page += "<title>\(escape(title))</title>\n<style>\n\(style)</style>\n</head>\n<body>\n"
        page += "<div id=\"\(sourceAnchor)\"></div>\n"
        if kind == .text { page += "<div id=\"\(noWrapAnchor)\"></div>\n" }
        page += "<main class=\"\(kind.rawValue)\">\n<nav class=\"bar\" aria-label=\"\(escape(labels.group))\">"
        if kind == .text {
            // A raised Wrap while lines wrap; flat while they run on.
            page += "<span class=\"wrap\"><a class=\"on\" href=\"#\(noWrapAnchor)\" role=\"switch\" aria-checked=\"true\">\(escape(labels.wrap))</a>"
            page += "<a class=\"off\" href=\"#\" role=\"switch\" aria-checked=\"false\">\(escape(labels.wrap))</a></span>"
        }
        page += "<span class=\"view\"><a class=\"preview\" href=\"#\">\(escape(labels.preview))</a>"
        page += "<a class=\"code\" href=\"#\(sourceAnchor)\">\(escape(kind == .markdown ? labels.source : labels.raw))</a></span></nav>\n"
        page += "<article class=\"rendered\">\n"
        page += body
        page += "</article>\n<pre class=\"source\">"
        MarkdownHTML.escape(text, into: &page)
        page += "</pre>\n</main>\n</body>\n</html>\n"
        return page
    }

    /// Numbered lines, as wide a margin as the last number needs.
    nonisolated private static func lines(_ text: String, language: CodeHTML.Language?) -> String {
        var out: [UInt8] = []
        let count = CodeHTML.lines(text, language: language, into: &out)
        return "<div class=\"lines\" style=\"--digits: \(max(2, String(count).count))\">" + String(decoding: out, as: UTF8.self) + "</div>\n"
    }

    /// The window's own surface and inks, the system's fonts at the Mac's sizes, and Xcode's default colors for code.
    static let css = """
    :root { \(Reader.Palette.light.css)
            --sans: -apple-system, system-ui, "Helvetica Neue", sans-serif;
            --mono: ui-monospace, "SF Mono", Menlo, monospace;
            --leading: 1.6; --line-height: calc(var(--leading) * 1rem); --measure: 44rem;
            --page-gutter: clamp(\(Int(Tokens.Page.gutter))px, 6vw, 96px); --edge: \(Int(FileHeaderView.inset))px;
            --link: #0068DA;
            --syn-plain: var(--text); --syn-comment: #5D6C79; --syn-keyword: #9B2393; --syn-string: #C41A16; --syn-number: #1C00CF;
            --syn-key: #0F68A0; --syn-added: rgba(52,199,89,.14); --syn-removed: rgba(255,59,48,.12);
            font-size: 15px; }
    @media (prefers-color-scheme: dark) { :root { \(Reader.Palette.dark.css)
            --link: #419CFF;
            --syn-comment: #6C7986; --syn-keyword: #FC5FA3; --syn-string: #FC6A5D; --syn-number: #D0BF69; --syn-key: #41A1C0;
            --syn-added: rgba(48,209,88,.18); --syn-removed: rgba(255,69,58,.18); } }
    /* The window's surface under the bar, so bar and page are one. */
    :root { --paper: var(--bg); --ink: var(--text); --soft: var(--muted); --rule: var(--line); --code: var(--field); }
    :root:is(:lang(zh), :lang(ja), :lang(ko)) { --leading: 1.75; }

    * { box-sizing: border-box; }
    html { background: var(--paper); }
    ::selection { background: var(--select); }
    body { margin: 0; color: var(--ink); font-family: var(--sans); font-size: 1rem;
           line-height: var(--leading); -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility; overflow-wrap: break-word; }
    /* Prose at a reading width; code, trees and tables the window's width, from the bar's own inset. */
    main { max-width: calc(var(--measure) + 2 * var(--page-gutter)); margin: 0 auto; padding: 32px var(--page-gutter) 120px; }
    main:is(.text, .json, .csv) { max-width: none; padding: 12px var(--edge) 64px; }

    /* Preview, Raw and Wrap are in Zigzag's bar over the page; these links stay for what the address keeps. */
    .bar { display: none; }
    .wrap .off, #\(noWrapAnchor):target ~ main .wrap .on { display: none; }
    #\(noWrapAnchor):target ~ main .wrap .off { display: block; }
    /* At the very top, so switching to Source shows the page from its start. */
    #\(sourceAnchor), #\(noWrapAnchor) { position: absolute; top: 0; }
    .source { display: none; }
    #\(sourceAnchor):target ~ main .rendered { display: none; }
    #\(sourceAnchor):target ~ main .source { display: block; }

    article > :first-child { margin-top: 0; }
    p, ul, ol, dl, table, blockquote, pre { margin: 0 0 calc(var(--line-height) * .75); }
    h1, h2, h3, h4, h5, h6 { margin: calc(var(--line-height) * 1.4) 0 calc(var(--line-height) * .45); line-height: 1.25; font-weight: 600; text-wrap: balance; }
    h1 { font-size: 26px; font-weight: 700; letter-spacing: -0.01em; line-height: 1.2; }
    h2 { font-size: 22px; font-weight: 700; letter-spacing: -0.006em; } h3 { font-size: 17px; } h4 { font-size: 15px; } h5, h6 { font-size: 13px; } h6 { color: var(--soft); }
    :is(h1, h2) { padding-bottom: .3em; border-bottom: 1px solid var(--rule); }
    :is(h1, h2, h3, h4) + :is(h2, h3, h4, h5) { margin-top: calc(var(--line-height) * .75); }
    p { text-wrap: pretty; }

    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline 1px; text-underline-offset: .2em; }

    img { max-width: 100%; height: auto; border-radius: \(Int(Tokens.Radius.small))px; vertical-align: middle; }

    blockquote { padding: 0 0 0 1em; border-left: 3px solid var(--rule); color: var(--soft); }
    blockquote > :last-child { margin-bottom: 0; }

    code, kbd, pre { font-family: var(--mono); font-size: 13px; }
    code { padding: .12em .35em; border-radius: \(Int(Tokens.Radius.small))px; background: var(--code); }
    kbd { padding: .1em .4em; border-radius: \(Int(Tokens.Radius.small))px; border: 1px solid var(--rule); border-bottom-width: 2px; }
    pre { padding: 12px 16px; border-radius: \(Int(Tokens.Radius.field))px; background: var(--code); line-height: 20px; overflow-x: auto; white-space: pre; tab-size: 4; }
    pre code { padding: 0; background: none; font-size: inherit; border-radius: 0; }
    pre.html { color: var(--soft); }
    .source { margin: 0; padding: 0; background: none; border-radius: 0; font-size: 13px; line-height: 20px; white-space: pre-wrap; overflow-wrap: anywhere; }

    /* As the CSV grid: a hairline under the header, rows in soft bands, no cell borders. */
    table { display: block; width: max-content; max-width: 100%; overflow-x: auto; border-collapse: separate; border-spacing: 0; font-size: 13px; line-height: 20px; }
    th, td { padding: 4px 12px; border: 0; text-align: left; vertical-align: top; }
    th { font-weight: 600; box-shadow: inset 0 -1px var(--rule); }
    tbody tr:nth-child(2n) td { background: color-mix(in srgb, var(--paper), var(--ink) 4%); }
    .left { text-align: left; } .center { text-align: center; } .right { text-align: right; }

    ul, ol { padding-left: 1.6em; }
    li { margin: calc(var(--line-height) * .2) 0; } li > :is(p, ul, ol) { margin: calc(var(--line-height) * .2) 0; }
    li::marker { color: var(--soft); }
    ul.tasks > li.task { list-style: none; }
    /* The app's checkbox, in the bullet's place, so a task's words start where a bullet item's do. */
    li.task, li.task > p:first-child { position: relative; }
    li.task input { -webkit-appearance: none; appearance: none; position: absolute; left: -\(Int(Checkbox.side + Checkbox.gap))px;
                    top: calc((var(--line-height) - \(Int(Checkbox.side))px) / 2); width: \(Int(Checkbox.side))px; height: \(Int(Checkbox.side))px; margin: 0;
                    box-sizing: border-box; border: 1px solid color-mix(in srgb, var(--paper), var(--ink) 25%); border-radius: \(Int(Checkbox.boxRadius))px;
                    background: var(--paper); }
    li.task input:checked { border-color: transparent; background: var(--accent); }
    li.task input:checked::after { content: ""; position: absolute; inset: -1px; background: var(--on-accent);
                                   -webkit-mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 14 14'%3E%3Cpath d='M3.7 7.3L6.1 10.2 10.4 3.7' fill='none' stroke='black' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E") center / 100% no-repeat; }
    hr { height: 1px; margin: calc(var(--line-height) * 1.5) 0; border: 0; background: var(--rule); }
    del { color: var(--soft); }
    sup, sub { line-height: 0; font-size: .75em; }

    /* Text and code: numbered lines, the numbers drawn by the page so they're never found or copied. A wrapped
       line's rows hang under its start; its number is on its first row only. */
    .note { margin: 0 0 12px; color: var(--soft); font-size: 13px; }
    .lines { --numbers: calc(var(--digits) * 1ch); font: 400 13px/20px var(--mono); tab-size: 4; color: var(--syn-plain);
             background: linear-gradient(var(--line), var(--line)) no-repeat calc(var(--numbers) + 11px) 0 / 1px 100%; }
    .lines .l { display: block; position: relative; padding-left: calc(var(--numbers) + 24px + var(--i, 0) * 1ch); text-indent: calc(var(--i, 0) * -1ch);
                white-space: pre-wrap; overflow-wrap: anywhere; }
    .lines .l::before { content: attr(data-n); position: absolute; left: 0; width: var(--numbers); text-indent: 0;
                        text-align: right; color: var(--faint); -webkit-user-select: none; user-select: none; }
    #\(noWrapAnchor):target ~ main .lines { width: max-content; min-width: 100%; }
    #\(noWrapAnchor):target ~ main .lines .l { white-space: pre; overflow-wrap: normal; }
    .lines .c { color: var(--syn-comment); }
    .lines .k, .tree .k { color: var(--syn-keyword); font-weight: 600; }
    .lines .s, .tree .s { color: var(--syn-string); }
    .lines .n, .tree .n { color: var(--syn-number); }
    .lines .i { background: var(--syn-added); }
    .lines .d { background: var(--syn-removed); }
    .lines :is(.i, .d) { display: inline-block; min-width: 100%; }

    /* JSON: a tree of folds, each with a small turning arrow, its members hung on a hairline. */
    .tree { font: 400 13px/20px var(--mono); padding-left: 1.1em; overflow-wrap: anywhere; color: var(--syn-plain); }
    .tree .c { margin-left: .3em; padding-left: 1.3em; border-left: 1px solid var(--rule); }
    .tree summary { display: block; position: relative; list-style: none; cursor: default; }
    .tree summary::-webkit-details-marker { display: none; }
    .tree summary::before { content: ""; position: absolute; left: -1em; top: calc(10px - 3.5px); border-style: solid; border-width: 3.5px 0 3.5px 5.5px;
                            border-color: transparent transparent transparent var(--faint); transform: rotate(90deg); }
    .tree details:not([open]) > summary::before { transform: none; }
    .tree details:not([open]) > summary::after { color: var(--soft); }
    .tree .o:not([open]) > summary::after { content: "…}"; }
    .tree .om:not([open]) > summary::after { content: "…},"; }
    .tree .a:not([open]) > summary::after { content: "…]"; }
    .tree .am:not([open]) > summary::after { content: "…],"; }
    .tree .key { color: var(--syn-key); }
    .tree .p { color: var(--soft); }
    .tree a.s { text-decoration: underline 1px; text-underline-offset: .2em; text-decoration-color: color-mix(in srgb, var(--syn-string) 40%, transparent); }

    /* CSV: as a Numbers table at its plainest: a bold header row with a hairline under it, rows in soft bands, the
       header kept at the top and the row numbers at the left as you scroll. */
    table.grid { display: table; width: max-content; max-width: none; overflow: visible; border-collapse: separate; border-spacing: 0;
                 font: 400 13px/20px var(--sans); }
    .grid th, .grid td { max-width: 28em; padding: 4px 12px; border: 0; white-space: pre-wrap; background: var(--paper); }
    .grid thead th { position: sticky; top: 0; z-index: 1; text-align: left; font-weight: 600; box-shadow: inset 0 -1px var(--rule); }
    .grid tbody tr:nth-child(2n) td { background: color-mix(in srgb, var(--paper), var(--ink) 4%); }
    .grid .r { position: sticky; left: 0; min-width: 40px; padding-left: 0; color: var(--faint); text-align: right; font: 400 12px/20px var(--mono);
               box-shadow: inset -1px 0 var(--rule); }
    .grid thead .r { z-index: 2; box-shadow: inset -1px 0 var(--rule), inset 0 -1px var(--rule); }
    .grid .n { text-align: right; font-variant-numeric: tabular-nums; }

    @page { margin: 18mm 20mm; }
    @media print {
      :root { \(Reader.Palette.light.css) --ink: #000; }
      html, body { background: #fff; }
      body { padding: 0; font-size: 11pt; }
      main { max-width: none; }
      pre, .source { white-space: pre-wrap; overflow: visible; }
      .lines .l { white-space: pre-wrap !important; }
      li.task input { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
      .grid thead th, .grid .r { position: static; }
      table { overflow: visible; }
      img, pre, blockquote, tr { break-inside: avoid; }
      h1, h2, h3, h4 { break-after: avoid; }
    }
    """
}

extension URL {
    /// The address without its `#fragment`.
    nonisolated var withoutFragment: URL {
        guard fragment != nil, var parts = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return self }
        parts.fragment = nil
        return parts.url ?? self
    }
}
