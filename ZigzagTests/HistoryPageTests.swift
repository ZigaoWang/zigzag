import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// The History page: how its search matches, and how its list answers the keyboard and the pointer.
@MainActor
struct HistoryPageTests {
    // MARK: Search

    /// Mid-afternoon, so a few minutes back never crosses into another part of the day.
    private let base = Calendar.current.date(bySettingHour: 14, minute: 30, second: 0, of: Date())!

    private func entry(_ url: String, _ title: String, minutesAgo: Double = 0, count: Int = 1) -> HistoryEntry {
        HistoryEntry(url: URL(string: url)!, title: title, visitCount: count, lastVisit: base.addingTimeInterval(-minutesAgo * 60))
    }

    private func found(_ query: String, in entries: [HistoryEntry]) -> [String] {
        let rows = entries.sorted { $0.lastVisit > $1.lastVisit }.map(HistorySearch.row)
        return HistorySearch.find(HistorySearch.words(query), in: rows).map(\.title)
    }

    /// Every word, in any order, in the title or the address; case, accents and full-width letters aside.
    @Test func searchMatchesEveryWordInAnyOrderInTitleOrAddress() {
        let entries = [
            entry("https://fr.wikipedia.org/wiki/Caf%C3%A9_de_Flore", "Café de Flore — Wikipédia", minutesAgo: 1),
            entry("https://github.com/zigzag/zigzag/issues/412", "History search is slow", minutesAgo: 2),
            entry("https://www.google.com/search?q=naive", "naïve - Google Search", minutesAgo: 3),
            entry("https://example.com/ＡＢＣ", "Full width", minutesAgo: 4),
        ]
        #expect(found("cafe", in: entries) == ["Café de Flore — Wikipédia"])
        #expect(found("CAFÉ", in: entries) == ["Café de Flore — Wikipédia"])
        #expect(found("wikipedia flore", in: entries) == ["Café de Flore — Wikipédia"])
        #expect(found("flore wikipedia", in: entries) == ["Café de Flore — Wikipédia"])
        // The host and the path count as the address; "www." doesn't.
        #expect(found("github 412", in: entries) == ["History search is slow"])
        #expect(found("google.com naive", in: entries) == ["naïve - Google Search"])
        #expect(found("www.google", in: entries).isEmpty)
        #expect(found("abc", in: entries) == ["Full width"])
        // Every word must be there.
        #expect(found("github flore", in: entries).isEmpty)
        #expect(found("   ", in: entries).isEmpty)
    }

    /// Chinese is found in titles and in addresses, which are read decoded; an ideographic space splits words too.
    @Test func searchFindsChineseInTitlesAndAddresses() {
        let entries = [
            entry("https://zh.wikipedia.org/wiki/%E5%A4%96%E6%BB%A9", "Bund", minutesAgo: 1),
            entry("https://www.zhihu.com/question/1", "上海 天气 怎么样", minutesAgo: 2),
            entry("https://www.baidu.com/s?wd=%E4%B8%8A%E6%B5%B7", "百度一下", minutesAgo: 3),
        ]
        #expect(found("外滩", in: entries) == ["Bund"])
        #expect(found("上海", in: entries) == ["上海 天气 怎么样", "百度一下"])
        #expect(found("天气\u{3000}上海", in: entries) == ["上海 天气 怎么样"])
        #expect(found("知乎", in: entries).isEmpty)
    }

    /// Matches come newest first, as History lists them, and a visit counted often doesn't jump the line.
    @Test func searchListsMatchesNewestFirst() {
        let entries = [
            entry("https://a.com/old", "Swift old", minutesAgo: 600, count: 50),
            entry("https://a.com/new", "Swift new", minutesAgo: 1),
            entry("https://a.com/mid", "Swift mid", minutesAgo: 60, count: 5),
        ]
        #expect(found("swift", in: entries) == ["Swift new", "Swift mid", "Swift old"])
        let many = (0..<1500).map { entry("https://a.com/\($0)", "Swift \($0)", minutesAgo: Double($0)) }
        #expect(found("swift", in: many).count == HistorySearch.limit)
        #expect(found("swift", in: many).first == "Swift 0")
    }

    /// Fifty thousand pages: the first search reads and folds them all, and each letter after that only looks.
    @Test func searchOverFiftyThousandPagesStaysQuick() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(path: folder.appendingPathComponent("History.sqlite").path)
        let titles = ["Swift release notes", "上海 天气 预报", "Café guide", "Kitchen garden recipe", "Python docs api"]
        let now = Date()
        store.importVisits((0..<50_000).map { i in
            (URL(string: "https://site\(i % 3000).example.com/p/\(i)")!, titles[i % titles.count] + " \(i)", 1 + i % 7, now.addingTimeInterval(-Double(i) * 30))
        })
        let cold = Date()
        let first = await store.pageSearch("swift notes", asker: 1) { $0.count }
        let coldTime = Date().timeIntervalSince(cold)
        #expect(first == HistorySearch.limit)
        var warmTimes: [TimeInterval] = []
        for query in ["cafe", "上海 天气", "kitchen 4999", "zzz nothing"] {
            let start = Date()
            _ = await store.pageSearch(query, asker: 1) { $0.count }
            warmTimes.append(Date().timeIntervalSince(start))
        }
        #expect(await store.pageSearch("kitchen 49998", asker: 1) { $0.map(\.title) } == ["Kitchen garden recipe 49998"])
        // Wide enough for a busy test machine: only a search gone slow by far fails them.
        #expect(coldTime < 20, "first search took \(coldTime) s")
        #expect(warmTimes.max()! < 2, "searches took \(warmTimes) s")
        // A page recorded since is found: the folded copy is read again once the file changes.
        store.recordVisit(url: URL(string: "https://new.example.com/")!, title: "Brand new zebra", at: Date())
        #expect(await store.pageSearch("zebra", asker: 1) { $0.count } == 1)
    }

    /// Removing a site takes all its pages, "www." or not, and ⌘Z's restore brings them back.
    @Test func removingASiteTakesAllItsPagesAndComesBack() {
        let store = HistoryStore(path: ":memory:")
        store.recordVisit(url: URL(string: "https://www.github.com/a")!, title: "A")
        store.recordVisit(url: URL(string: "https://github.com/b")!, title: "B")
        store.recordVisit(url: URL(string: "https://gist.github.com/c")!, title: "C")
        let removal = store.remove(host: "github.com")
        #expect(Set(removal.visits.map(\.title)) == ["A", "B"])
        #expect(store.recent().map(\.title) == ["C"])
        store.restore(removal)
        #expect(store.recent().count == 3)
    }

    /// A site with many pages goes in one go, and extensions hear every page of it, and nothing for a site not there.
    @Test func removingABigSiteTakesEveryPage() {
        let store = HistoryStore(path: ":memory:")
        store.importVisits((0..<2000).map { (URL(string: "https://www.big.example/\($0)")!, "", 1, Date()) }
                           + [(URL(string: "https://big.example.org/")!, "", 1, Date())])
        var heard: [URL]?
        store.onRemove = { heard = $0 }
        let removal = store.remove(host: "BIG.example")
        #expect(removal.visits.count == 2000)
        #expect(heard?.count == 2000)
        #expect(store.recent(limit: 10).map(\.url.absoluteString) == ["https://big.example.org/"])
        heard = nil
        #expect(store.remove(host: "nothing.example").isEmpty)
        #expect(heard == nil)
    }

    /// History, the Archive and Settings are light or dark with the window, as Settings' own views are: never darkened
    /// as a web page, never set to the Mac's look alone. A Markdown file stays a document.
    @Test func ownPagesFollowTheWindow() {
        for url in [HistoryPage.url, ArchivePage.url, SettingsPage.url, SettingsPage.url(for: .privacy)] {
            #expect(HistoryPage.followsWindow(url), "\(url)")
            #expect(!DarkPages.applies(to: url), "\(url)")
        }
        let markdown = URL(string: "\(HistoryPage.scheme)://\(FilePage.Kind.markdown.rawValue)/notes.md")!
        #expect(!HistoryPage.followsWindow(markdown))
        #expect(DarkPages.applies(to: markdown))
        #expect(!HistoryPage.followsWindow(URL(string: "https://history.example.com/")))
    }

    // MARK: Escaping and the page's policy

    /// The shared escaper knows where its text goes: between tags, or inside an attribute's quotes, single or double.
    @Test func escapingKnowsWhereItsTextGoes() {
        let hostile = #"<script>alert("x") & 'y'</script>"#
        // Between tags a quote is only text; markup characters and the ampersand are not.
        #expect(HTMLEscape.text(hostile) == #"&lt;script&gt;alert("x") &amp; 'y'&lt;/script&gt;"#)
        #expect(HTMLEscape.attribute(hostile) == "&lt;script&gt;alert(&quot;x&quot;) &amp; &#39;y&#39;&lt;/script&gt;")
        #expect(HTMLEscape.attribute("&<>\"'") == "&amp;&lt;&gt;&quot;&#39;")
        // An ampersand is escaped once, not on a second pass.
        #expect(HTMLEscape.attribute("&amp;") == "&amp;amp;")
        // A single-quoted attribute can't be broken out of (#880).
        let title = "x' onmouseover='alert(1)"
        let element = "<p title='\(HTMLEscape.attribute(title))'>"
        #expect(element == "<p title='x&#39; onmouseover=&#39;alert(1)'>")
    }

    /// Each placeholder is filled once from the template, so a value that contains another placeholder stays as text (#907).
    @Test func pageTemplatesFillEveryPlaceholderOnce() {
        let page = PageTemplate.fill("<title>%TITLE%</title><p>%BODY%</p>%UNKNOWN% 100%", with: [
            "TITLE": "Heading",
            "BODY": "A name with %TITLE% inside &lt;b&gt;",
        ])
        #expect(page == "<title>Heading</title><p>A name with %TITLE% inside &lt;b&gt;</p>%UNKNOWN% 100%")
    }

    // MARK: The page

    /// Stands in for the browser: serves `entries`, or a history of its own, and keeps what the page asked for.
    private final class Browser: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
        var entries: [HistoryEntry] = []
        var history: HistoryStore?
        /// How long a search takes to answer.
        var searchTime = Duration.zero
        var asked: [[String: Any]] = []
        /// The pages opened in place of History, none of them loaded.
        var opened: [String] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { replyHandler(nil, "?"); return }
            asked.append(body)
            switch action {
            case "page":
                if let history {
                    let last = HistoryPage.place(of: body["after"])
                    Task { replyHandler(await HistoryPage.page(after: last, in: history), nil) }
                    return
                }
                replyHandler(body["after"] is NSNull || body["after"] == nil ? HistoryPage.sessions(entries) : [], nil)
            case "search":
                let rows = entries.sorted { $0.lastVisit > $1.lastVisit }.map(HistorySearch.row)
                let found = HistorySearch.find(HistorySearch.words(body["query"] as? String ?? ""), in: rows)
                let json = try? JSONSerialization.data(withJSONObject: HistoryPage.sessions(found, stacks: false))
                let answer = json.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                guard searchTime > .zero else { replyHandler(answer, nil); return }
                Task { [searchTime] in
                    try? await Task.sleep(for: searchTime)
                    replyHandler(answer, nil)
                }
            case "delete":
                let gone = Set((body["urls"] as? [String]) ?? [])
                entries.removeAll { gone.contains($0.url.absoluteString) }
                replyHandler(true, nil)
            default:
                replyHandler(true, nil)
            }
        }

        func asked(_ action: String) -> [[String: Any]] { asked.filter { $0["action"] as? String == action } }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, url.scheme == "https" else { return .allow }
            opened.append(url.absoluteString)
            return .cancel
        }
    }

    /// Two github.com pages, a stack of three on example.com, and one on news.com, a minute apart.
    private func load(injecting extra: String = "") async throws -> (WKWebView, NSWindow, Browser) {
        let browser = Browser()
        browser.entries = [
            entry("https://github.com/a", "GitHub A", minutesAgo: 1),
            entry("https://github.com/b", "GitHub B", minutesAgo: 2),
            entry("https://example.com/1", "Example 1", minutesAgo: 3),
            entry("https://example.com/2", "Example 2", minutesAgo: 4),
            entry("https://example.com/3", "Example 3", minutesAgo: 5),
            entry("https://news.com/", "Café news", minutesAgo: 6),
        ]
        let (webView, window) = open(browser, injecting: extra)
        for _ in 0..<100 where try await rows(webView).count < 4 { try await Task.sleep(for: .milliseconds(50)) }
        // The search field takes the keyboard as the page first draws; on a busy Mac that's after the rows, and a row would lose it.
        for _ in 0..<40 where try await run(webView, "return document.activeElement?.id") as? String != "query" { try await Task.sleep(for: .milliseconds(50)) }
        return (webView, window, browser)
    }

    /// Has an icon for every site but news.com.
    private final class Icons: NSObject, WKURLSchemeHandler {
        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url, !url.absoluteString.contains("news.com"), let png = HistoryPage.globe else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            task.didReceive(URLResponse(url: url, mimeType: "image/png", expectedContentLength: png.count, textEncodingName: nil))
            task.didReceive(png)
            task.didFinish()
        }
        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
    }

    private func open(_ browser: Browser, injecting extra: String = "") -> (WKWebView, NSWindow) {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Icons(), forURLScheme: HistoryPage.scheme)
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addScriptMessageHandler(browser, contentWorld: .page, name: HistoryPage.Bridge.messageName)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 800), configuration: configuration)
        window.contentView = webView
        webView.navigationDelegate = browser
        // A fixed nonce, so a test can name the policy the page carries.
        var page = HistoryPage.html(for: webView, nonce: "n0nce")
        if !extra.isEmpty, let body = page.range(of: "<body>") { page.replaceSubrange(body.upperBound..<body.upperBound, with: extra) }
        webView.loadHTMLString(page, baseURL: nil)
        return (webView, window)
    }

    private func until(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<250 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Waits until `condition`, in the page's own terms, holds.
    private func wait(_ webView: WKWebView, for condition: String) async throws {
        for _ in 0..<200 {
            if try await run(webView, "return !!(\(condition))") as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        Issue.record("never: \(condition)")
    }

    private func run(_ webView: WKWebView, _ body: String) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, contentWorld: .page)
    }

    /// The rows as drawn, each "title" with a "*" when chosen.
    private func rows(_ webView: WKWebView) async throws -> [String] {
        try await run(webView, "return [...document.querySelectorAll('#list .row')].map((r) => r.querySelector('.title').textContent + (r.classList.contains('selected') ? '*' : ''))") as? [String] ?? []
    }

    private func press(_ webView: WKWebView, _ key: String, shift: Bool = false, meta: Bool = false) async throws {
        _ = try await run(webView, """
            const target = document.activeElement || document.body;
            target.dispatchEvent(new KeyboardEvent('keydown', { key: \(Self.quoted(key)), shiftKey: \(shift), metaKey: \(meta), bubbles: true, cancelable: true }));
            await new Promise((r) => setTimeout(r, 30));
            """)
    }

    private static func quoted(_ s: String) -> String { "'" + s + "'" }

    /// The list ends at the oldest page, also when its time isn't the same once taken to milliseconds and back (#1057).
    @Test func theListEndsAtTheOldestPage() async throws {
        let history = HistoryStore(path: ":memory:"), oldest = Date(timeIntervalSince1970: 1_766_500_930.352544)
        history.importVisits([(URL(string: "https://news.com/")!, "Newer", 1, oldest.addingTimeInterval(60)),
                              (URL(string: "https://example.com/")!, "Oldest", 1, oldest)])
        let time = try #require(history.page().last).lastVisit.timeIntervalSince1970
        #expect(time * 1000 / 1000 > time)
        let browser = Browser()
        browser.history = history
        let (webView, window) = open(browser)
        try await wait(webView, for: "typeof loadMore === 'function'")
        // As scrolling down does.
        try await wait(webView, for: "(await loadMore(), done)")
        #expect(try await rows(webView) == ["Newer", "Oldest"])
        withExtendedLifetime(window) {}
    }

    /// Pages that share one time, as in a restored backup, which keeps whole seconds, are each listed once (#1057).
    @Test func pagesOfOneTimeAreEachListedOnce() async {
        let history = HistoryStore(path: ":memory:"), newest = Date(timeIntervalSince1970: 1_766_500_000)
        history.importVisits((0..<700).map { i in
            (URL(string: "https://example.com/\(i)")!, "", 1, i < 400 ? newest : newest.addingTimeInterval(-86_400))
        })
        var listed: [String] = [], last: [String: Any]?
        for _ in 0..<10 {
            let clusters = await HistoryPage.page(after: HistoryPage.place(of: last), in: history).flatMap { $0["clusters"] as? [[String: Any]] ?? [] }
            let rows = clusters.flatMap { $0["items"] as? [[String: Any]] ?? [] }
            guard let end = rows.last else { break }
            listed += rows.compactMap { $0["url"] as? String }
            last = end
        }
        #expect(listed.count == 700)
        #expect(Set(listed).count == 700)
    }

    @Test func historyRowsKeepTheirContentsCentered() async throws {
        let (webView, window, _) = try await load()
        defer { window.orderOut(nil) }
        try await wait(webView, for: "document.querySelector('.head img')?.naturalWidth > 0 && document.querySelector('.row .dot')")
        for width in [988, 520] {
            window.setContentSize(NSSize(width: width, height: 600))
            try await wait(webView, for: "innerWidth === \(width)")
            for expanded in [false, true] {
                if expanded { _ = try await run(webView, "document.querySelector('.head').click()") }
                try await wait(webView, for: "document.querySelectorAll('#list .row').length === \(expanded ? 7 : 4)")
                let issues = try await run(webView, """
                const issues = [];
                const rows = [...document.querySelectorAll('#list .row')];
                for (const row of rows) {
                  const box = row.getBoundingClientRect();
                  if (box.height !== rows[0].getBoundingClientRect().height) issues.push('uneven row height');
                  for (const part of row.querySelectorAll('.chevron, img, .dot, .title, .where, time, .remove')) {
                    const r = part.getBoundingClientRect();
                    if (r.width && Math.abs(r.top + r.height / 2 - box.top - box.height / 2) > 1)
                      issues.push([row.className, part.tagName, r.top - box.top + r.height / 2, box.height / 2].join(' '));
                  }
                }
                return issues;
                """) as? [String]
                let offsets = try #require(issues)
                #expect(offsets.isEmpty, "width \(width), expanded \(expanded): \(offsets)")
            }
            _ = try await run(webView, "document.querySelector('.head').click()")
        }
    }

    /// The stack of three folds; the two GitHub pages, too few to stack, are rows.
    @Test func runsOfTwoAreRowsAndThreeStack() async throws {
        let (webView, window, _) = try await load()
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com", "Café news"])
        withExtendedLifetime(window) {}
    }

    /// ↓ from the search field chooses the first row, ↓ and ⇧↓ walk and extend, → opens a stack and ← closes it,
    /// Esc lets go, ↑ from the top goes back to the search field.
    @Test func arrowsChooseExtendAndOpenStacks() async throws {
        let (webView, window, _) = try await load()
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView) == ["GitHub A*", "GitHub B", "example.com", "Café news"])
        try await press(webView, "ArrowDown", shift: true)
        try await press(webView, "ArrowDown", shift: true)
        #expect(try await rows(webView) == ["GitHub A*", "GitHub B*", "example.com*", "Café news"])
        try await press(webView, "ArrowRight")
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com*", "Example 1", "Example 2", "Example 3", "Café news"])
        try await press(webView, "ArrowRight")
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com", "Example 1", "Example 2*", "Example 3", "Café news"])
        try await press(webView, "ArrowLeft")
        try await press(webView, "ArrowLeft")
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com*", "Café news"])
        try await press(webView, "Escape")
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com", "Café news"])
        try await press(webView, "ArrowUp")
        try await press(webView, "ArrowUp")
        try await press(webView, "ArrowUp")
        try await press(webView, "ArrowUp")
        #expect(try await run(webView, "return document.activeElement.id") as? String == "query")
        withExtendedLifetime(window) {}
    }

    /// A stack clicked open or shut answers the keys: ↑ and ↓ go on from it, → and ← open and close it, Esc lets go of it
    /// and Delete removes its pages. A row only pressed, as a drag starts, leaves Delete alone (#1057).
    @Test func aClickedStackAnswersTheKeys() async throws {
        let (webView, window, browser) = try await load()
        // As the mouse does it: pressed, which takes the focus off the search field, then clicked.
        func down(on row: Int) -> String {
            "document.activeElement.blur(); rowsNow()[\(row)].dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true }));"
        }
        let click = down(on: 2) + "rowsNow()[2].click();"
        _ = try await run(webView, click)
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com*", "Example 1", "Example 2", "Example 3", "Café news"])
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com", "Example 1*", "Example 2", "Example 3", "Café news"])
        _ = try await run(webView, click)
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com*", "Café news"])
        try await press(webView, "ArrowRight")
        #expect(try await rows(webView).count == 7)
        _ = try await run(webView, click)
        try await press(webView, "Escape")
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com", "Café news"])
        _ = try await run(webView, down(on: 0))
        #expect(try await rows(webView) == ["GitHub A*", "GitHub B", "example.com", "Café news"])
        try await press(webView, "Backspace")
        #expect(browser.asked("delete").isEmpty)
        _ = try await run(webView, click)
        try await press(webView, "Backspace")
        try await wait(webView, for: "rowsNow().length === 3 && chosenRows().length === 1")
        #expect(browser.asked("delete").last?["urls"] as? [String] == ["https://example.com/1", "https://example.com/2", "https://example.com/3"])
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "Café news*"])
        withExtendedLifetime(window) {}
    }

    /// Delete removes what's chosen (a stack: all its pages) and chooses the row after; ⌘Return opens the chosen
    /// pages in tabs behind; typing on a row goes to the search field.
    @Test func deleteRemovesTheChosenAndCommandReturnOpensThem() async throws {
        let (webView, window, browser) = try await load()
        try await press(webView, "ArrowDown")
        try await press(webView, "ArrowDown")
        try await press(webView, "ArrowDown")
        try await press(webView, "Enter", meta: true)
        #expect(browser.asked("open").last?["urls"] as? [String] == ["https://example.com/1", "https://example.com/2", "https://example.com/3"])
        try await press(webView, "Backspace")
        #expect(browser.asked("delete").last?["urls"] as? [String] == ["https://example.com/1", "https://example.com/2", "https://example.com/3"])
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "Café news*"])
        try await press(webView, "ArrowUp", shift: true)
        try await press(webView, "Delete")
        #expect(browser.asked("delete").last?["urls"] as? [String] == ["https://github.com/b", "https://news.com/"])
        #expect(try await rows(webView) == ["GitHub A*"])
        try await press(webView, "g")
        #expect(try await run(webView, "return document.activeElement.id + ' ' + document.getElementById('query').value") as? String == "query g")
        withExtendedLifetime(window) {}
    }

    /// A search shows every match as its own row, never folded in a stack, with what was typed marked and the first
    /// match chosen for Return.
    @Test func searchNeverHidesAMatchInAStack() async throws {
        let (webView, window, _) = try await load()
        _ = try await run(webView, "document.getElementById('query').value = 'example'; await search();")
        #expect(try await rows(webView) == ["Example 1*", "Example 2", "Example 3"])
        #expect(try await run(webView, "return document.querySelectorAll('.cluster').length") as? Int == 0)
        _ = try await run(webView, "document.getElementById('query').value = 'CAFE'; await search();")
        #expect(try await rows(webView) == ["Café news*"])
        #expect(try await run(webView, "return [...document.querySelectorAll('#list .title mark')].map((m) => m.textContent)") as? [String] == ["Café"])
        _ = try await run(webView, "document.getElementById('query').value = 'nothing here'; await search();")
        #expect(try await rows(webView) == [])
        #expect(try await run(webView, "return document.getElementById('empty').hidden") as? Bool == false)
        withExtendedLifetime(window) {}
    }

    /// Return before the search typed is drawn waits for it and opens its first match, never a row of the list shown before
    /// (#1057): at once, then with the search on its way, and after another search.
    @Test func returnRightAfterTypingOpensTheMatch() async throws {
        let (webView, window, browser) = try await load()
        browser.searchTime = .milliseconds(600)
        for (typed, wait, match) in [("news", 0, "https://news.com/"), ("example", 250, "https://example.com/1")] {
            let searches = browser.asked("search").count, opened = browser.opened.count
            _ = try await run(webView, """
                query.focus(); query.value = '\(typed)'; query.dispatchEvent(new Event('input'));
                if (\(wait)) await new Promise((r) => setTimeout(r, \(wait)));
                """)
            if wait > 0 { #expect(browser.asked("search").count == searches + 1, "on its way") }
            try await press(webView, "Enter")
            #expect(await until { browser.opened.count > opened })
            #expect(browser.opened.last == match)
            #expect(browser.asked("search").count == searches + 1, "searched once")
        }
        #expect(browser.opened.count == 2)
        withExtendedLifetime(window) {}
    }

    /// Typed on since Return: nothing opens, as the matches that come aren't for the words in the field (#1057).
    @Test func typingOnAfterReturnOpensNothing() async throws {
        let (webView, window, browser) = try await load()
        browser.searchTime = .milliseconds(100)
        _ = try await run(webView, """
            query.focus(); query.value = 'example'; query.dispatchEvent(new Event('input'));
            query.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
            query.value = 'news'; query.dispatchEvent(new Event('input'));
            """)
        try await wait(webView, for: "shown === 'news'")
        #expect(try await rows(webView) == ["Café news*"])
        #expect(browser.opened.isEmpty)
        withExtendedLifetime(window) {}
    }

    /// Pages removed on one History page go from another open one at once; the one they were removed on has shown it.
    @Test func aRemovalShowsOnTheOtherOpenPages() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        let controller = windows.newWindow(url: HistoryPage.url, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        controller.tabManager.newTab(url: HistoryPage.url, select: true)
        let pages = controller.tabManager.allTabs.map { $0.ensureWebView() }
        try #require(pages.count == 2)
        for page in pages {
            try await wait(page, for: "typeof window.zigzagRefresh === 'function'")
            _ = try await run(page, "window.zigzagRefresh = () => { window.asked = (window.asked || 0) + 1; };")
        }
        controller.historyChange("Remove", shownBy: pages[0]) { [history = controller.tabManager.profile.history] in
            history.remove([URL(string: "https://history-removal.example.com/none")!])
        }
        try await wait(pages[1], for: "window.asked === 1")
        #expect(try await run(pages[0], "return window.asked === undefined") as? Bool == true)
    }

    // WebKit can apply autofocus after the first rows arrive, taking the keyboard back from the chosen row.
    private func waitForSearchFocus(_ webView: WKWebView) async throws {
        try await wait(webView, for: "typeof rowsNow === 'function' && rowsNow().length && document.activeElement === query")
    }

    /// A removal undone while searching shows the matches again where the list was scrolled, with the chosen row still
    /// chosen, and the keys go on from it (#1057).
    @Test func aChangeDuringASearchKeepsYourPlace() async throws {
        let browser = Browser()
        browser.entries = (0..<400).map { entry("https://github.com/\($0)", "GitHub \($0)", minutesAgo: Double($0) * 2) }
        let (webView, window) = open(browser)
        try await waitForSearchFocus(webView)
        let before = try await run(webView, """
            query.value = 'github'; await search();
            // As scrolling down does.
            for (let i = 0; i < 20 && !sessions.every((s) => s.el); i++) { scrollTo(0, document.body.scrollHeight); drawMore(); }
            choose(rowsNow()[300]);
            return scrollY;
            """) as? Double
        #expect((before ?? 0) > 2000)
        let after = try await run(webView, "await window.zigzagRefresh(); document.body.offsetHeight; return scrollY;") as? Double
        #expect(after == before)
        #expect(try await rows(webView).filter { $0.hasSuffix("*") } == ["GitHub 300*"])
        #expect(try await run(webView, "return list.style.minHeight") as? String == "")
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView).filter { $0.hasSuffix("*") } == ["GitHub 301*"])
        withExtendedLifetime(window) {}
    }

    @Test func undoCanPushTheSelectedSearchResultBeyondTheVisibleSessions() async throws {
        let browser = Browser()
        browser.entries = (0..<25).map { entry("https://example.org/\($0)", "Page \($0)", minutesAgo: Double(60 + $0) * 1440) }
        let (webView, window) = open(browser)
        try await waitForSearchFocus(webView)
        _ = try await run(webView, "query.value = 'page'; await search(); choose(rowsNow()[2]);")
        let restored = (0..<60).map { entry("https://example.org/undo/\($0)", "Page restored \($0)", minutesAgo: Double($0) * 1440) }
        browser.entries.insert(contentsOf: restored, at: 0)
        let position = try await run(webView, "await window.zigzagRefresh(); return scrollY;") as? Double
        #expect(position == 0)
        #expect(try await rows(webView).filter { $0.hasSuffix("*") } == ["Page 2*"])
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView).filter { $0.hasSuffix("*") } == ["Page 3*"])
        withExtendedLifetime(window) {}
    }

    /// The page turns dark while it's open: its icons are the ones for dark at once, one in a single ink never stays
    /// dark on dark, and back again. A site with none keeps the globe (#1057).
    @Test func iconsFollowThePagesLook() async throws {
        let (webView, window, _) = try await load()
        window.appearance = NSAppearance(named: .aqua)
        let icons = "[...document.querySelectorAll('#list .row img')]"
        try await wait(webView, for: "\(icons).length === 3 && \(icons).every((i) => i.complete && i.naturalWidth > 0 && !i.currentSrc.includes('dark'))")
        #expect(try await run(webView, "return document.querySelectorAll('#list .row .dot').length") as? Int == 1)
        window.appearance = NSAppearance(named: .darkAqua)
        try await wait(webView, for: "\(icons).length === 3 && \(icons).every((i) => i.complete && i.naturalWidth > 0 && i.currentSrc.endsWith('&dark=1'))")
        window.appearance = NSAppearance(named: .aqua)
        try await wait(webView, for: "\(icons).every((i) => !i.currentSrc.includes('dark'))")
        let side = Int(Tokens.Metric.favicon)
        #expect(try await run(webView, "const [i] = \(icons); const r = i.getBoundingClientRect(); return [r.width, r.height, getComputedStyle(i.parentElement).gridColumnStart].join()") as? String == "\(side),\(side),2")
    }

    /// A search for a long address that matches nothing says so in a block as wide as the other pages' (#1057).
    @Test func aLongSearchWithNoMatchStaysInItsColumn() async throws {
        let (webView, window, _) = try await load()
        let long = "https://example.com/" + String(repeating: "abcdefghij", count: 30)
        _ = try await run(webView, "const q = document.getElementById('query'); q.value = '\(long)'; q.dispatchEvent(new Event('input', { bubbles: true }));")
        try await wait(webView, for: "document.getElementById('emptyText').textContent.includes('abcdefghij') && !document.getElementById('empty').hidden")
        let fits = "const e = document.getElementById('emptyText'); return [e.getBoundingClientRect().width, e.scrollWidth - e.clientWidth]"
        let size = try #require(try await run(webView, fits) as? [Double])
        #expect(size[0] <= Double(Tokens.EmptyState.textWidth) && size[1] <= 0, "\(size)")
        withExtendedLifetime(window) {}
    }

    /// The policy: the page's one script runs because of its nonce and nothing else does, so a script or an inline
    /// handler slipped into the page is refused while its rows, styles and keys work as before (#881).
    @Test func thePolicyAllowsItsOwnScriptAndNothingElse() async throws {
        let (webView, window, _) = try await load(injecting: #"<script>window.slipped = 'script'</script><img src="x" onerror="window.slipped = 'image'">"#)
        let page = HistoryPage.html(for: webView, nonce: "n0nce")
        #expect(page.contains(#"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-n0nce'; img-src zigzag: data:; base-uri 'none'; form-action 'none'">"#))
        #expect(page.contains(#"<script nonce="n0nce">"#))
        #expect(page.components(separatedBy: "<script").count == 2)
        // Its own script ran: the rows are drawn and its functions are there.
        #expect(try await rows(webView) == ["GitHub A", "GitHub B", "example.com", "Café news"])
        #expect(try await run(webView, "return typeof window.zigzagFocusSearch") as? String == "function")
        // What was slipped in never ran, by script or by an inline handler.
        #expect(try await run(webView, "return typeof window.slipped") as? String == "undefined")
        // Its stylesheet is in force.
        #expect(try await run(webView, "return getComputedStyle(document.documentElement).getPropertyValue('--bg').trim().length > 0") as? Bool == true)
        withExtendedLifetime(window) {}
    }
}
