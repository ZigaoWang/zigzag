import AppKit
import Testing
import WebKit
@testable import Zigzag

@MainActor struct ArchiveTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let locale = Locale(identifier: "en_US")

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func entry(_ url: String, _ when: String?, space: UUID = UUID(), title: String = "Page") -> ArchivedTab {
        ArchivedTab(url: URL(string: url)!, title: title, spaceID: space, archivedAt: when.map(date) ?? Date())
    }

    @Test func groupsByDayNewestFirst() {
        let entries = [
            entry("https://a.com", "2026-11-18T09:00:00Z"),
            entry("https://b.com", "2026-11-16T22:00:00Z"),
            entry("https://c.com", "2026-11-18T15:30:00Z"),
            entry("https://d.com", "2026-11-17T00:10:00Z"),
            entry("https://e.com", "2026-11-16T01:00:00Z"),
        ]
        let days = ArchiveDays.group(entries, calendar: calendar)
        #expect(days.map(\.start) == [date("2026-11-18T00:00:00Z"), date("2026-11-17T00:00:00Z"), date("2026-11-16T00:00:00Z")])
        #expect(days[0].entries.map(\.url.host) == ["c.com", "a.com"])
        #expect(days[1].entries.map(\.url.host) == ["d.com"])
        #expect(days[2].entries.map(\.url.host) == ["b.com", "e.com"])
        #expect(ArchiveDays.group([], calendar: calendar).isEmpty)
    }

    @Test func daysAreTodayYesterdayThenDated() {
        let now = date("2026-11-18T12:00:00Z")
        func title(_ day: String) -> String { ArchiveDays.title(of: date(day), now: now, calendar: calendar, locale: locale) }
        #expect(title("2026-11-18T00:00:00Z") == String(localized: "Today"))
        #expect(title("2026-11-17T00:00:00Z") == String(localized: "Yesterday"))
        #expect(title("2026-11-14T00:00:00Z") == "Saturday, November 14")
        // Across New Year the year is shown.
        #expect(title("2025-12-30T00:00:00Z").contains("2025"))
        // Future dates (clock set back) count as today.
        #expect(title("2026-11-19T00:00:00Z") == String(localized: "Today"))
    }

    @Test func searchFindsTitleAddressAndSpace() {
        let tab = entry("https://github.com/zigzag", "2026-11-18T09:00:00Z", title: "Pull Requests")
        #expect(ArchiveDays.matches(tab, words: ArchiveDays.words("pull"), space: "Work"))
        #expect(ArchiveDays.matches(tab, words: ArchiveDays.words("GitHub requests"), space: "Work"))
        #expect(ArchiveDays.matches(tab, words: ArchiveDays.words("work"), space: "Work"))
        #expect(!ArchiveDays.matches(tab, words: ArchiveDays.words("home"), space: "Work"))
        #expect(ArchiveDays.matches(tab, words: ArchiveDays.words("  "), space: nil))
    }

    @Test func restoreOpensInItsSpaceAndLeavesTheArchive() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        let tab = entry("https://example.com/restored", nil, space: space, title: "Restored")
        let other = entry("https://example.com/kept", nil, space: space)
        let archive = TabArchive(file: nil, entries: [tab, other])
        let before = manager.tabs(in: space).count

        let restored = manager.restore(tab, from: archive)
        #expect(restored.url == tab.url)
        #expect(restored.spaceID == space)
        #expect(manager.selectedTab === restored)
        #expect(manager.tabs(in: space).count == before + 1)
        #expect(archive.entries.map(\.url) == [other.url])
    }

    @Test func restoreWithItsSpaceGoneOpensInTheCurrentOne() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        let tab = entry("https://example.com/orphan", nil, space: UUID())
        let archive = TabArchive(file: nil, entries: [tab])
        let restored = manager.restore(tab, from: archive)
        #expect(restored.spaceID == manager.currentSpaceID)
        #expect(archive.entries.isEmpty)
    }

    @Test func restoreGoesToTheTabAlreadyOpen() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        let open = manager.newTab(url: URL(string: "https://example.com/open")!, spaceID: space, select: false)
        let count = manager.tabs(in: space).count
        let archive = TabArchive(file: nil, entries: [entry("https://example.com/open", nil, space: space)])
        let restored = manager.restore(archive.entries[0], from: archive)
        #expect(restored === open)
        #expect(manager.selectedTab === open)
        #expect(manager.tabs(in: space).count == count)
        #expect(archive.entries.isEmpty)
    }

    /// The name and icon you gave a tab are its own again, also once its page has said its title.
    @Test func aTabComesBackWithTheNameAndIconYouGaveIt() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        var renamed = entry("https://example.com/tax", nil, space: space, title: "Tax forms")
        renamed.customTitle = "Tax forms"
        renamed.customIcon = "doc.text"
        // As kept on disk, and one from before names were kept.
        let old = Data(#"{"id":"\#(UUID())","url":"https://example.com/old","title":"Old","spaceID":"\#(space)","archivedAt":0}"#.utf8)
        #expect(try JSONDecoder().decode(ArchivedTab.self, from: old).customTitle == nil)
        renamed = try JSONDecoder().decode(ArchivedTab.self, from: JSONEncoder().encode(renamed))
        let restored = manager.restore(renamed, from: TabArchive(file: nil, entries: [renamed]))
        #expect(restored.customTitle == "Tax forms")
        #expect(restored.customIcon == "doc.text")
        #expect(restored.displayTitle == "Tax forms")
    }

    /// The same page archived in two profiles is in both Archives: archiving, opening and putting back in one leaves
    /// the other's.
    @Test func eachProfileHasItsOwnArchive() {
        let library = Library.shared
        let mine = library.spaces[0].id, info = library.addProfile(name: "Archive test")
        let theirs = library.addSpace(name: "Archive test", profile: info.id).id
        defer {
            library.takeBackSpace(theirs)
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        let page = "https://example.com/both", url = URL(string: page)!
        let archive = TabArchive(file: nil, entries: [])
        archive.add(contentsOf: [entry(page, nil, space: mine), entry(page, nil, space: theirs)])
        #expect(Set(archive.entries.map(\.spaceID)) == [mine, theirs])
        // Archived again in one: still once there.
        archive.add(entry(page, nil, space: theirs, title: "Newer"))
        #expect(archive.entries.count == 2)
        #expect(archive.remove(url: url, inProfileOf: theirs)?.title == "Newer")
        #expect(archive.entries.map(\.spaceID) == [mine])
        archive.putBack([entry(page, nil, space: theirs)])
        #expect(Set(archive.entries.map(\.spaceID)) == [mine, theirs])
        #expect(archive.remove(url: URL(string: "https://example.com/never")!, inProfileOf: mine) == nil)
    }

    /// A private window keeps nothing, so a page opened there from the Archive stays in it.
    @Test func aPrivateWindowLeavesTheArchiveAlone() {
        let manager = TabManager(isPrivate: true)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        let tab = entry("https://example.com/private", nil, space: Library.shared.spaces[0].id)
        let archive = TabArchive(file: nil, entries: [tab])
        let restored = manager.restore(tab, from: archive)
        #expect(restored.url == tab.url)
        #expect(archive.entries.map(\.url) == [tab.url])
        TabArchive.shared.add(tab)
        defer { TabArchive.shared.remove(url: tab.url, inProfileOf: tab.spaceID) }
        #expect(manager.takeFromArchive(tab.url) == nil)
        #expect(TabArchive.shared.entries.contains { $0.url == tab.url })
    }

    /// Stands in for the browser: answers the Archive page from `titles`, each one's ID its title, and keeps what it asked for.
    private final class Browser: NSObject, WKScriptMessageHandlerWithReply {
        let titles = ["News", "GitHub", "Recipes"]
        var asked: [[String: Any]] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { replyHandler(nil, "?"); return }
            asked.append(body)
            guard action == "list" else { replyHandler(true, nil); return }
            let query = (body["query"] as? String ?? "").lowercased()
            let items = titles.filter { query.isEmpty || $0.lowercased().contains(query) }.map {
                ["id": $0, "url": "https://example.com/", "title": $0, "site": "example.com", "space": "", "time": 0] as [String: Any]
            }
            replyHandler(["on": true, "any": true, "days": items.isEmpty ? [] : [["title": "Today", "items": items] as [String: Any]]] as [String: Any], nil)
        }

        func asked(_ action: String) -> [[String: Any]] { asked.filter { $0["action"] as? String == action } }
    }

    /// Return before the search typed is drawn restores its first match, never a tab of the list shown before (#1057):
    /// at once, then with the search on its way.
    @Test func returnRightAfterTypingRestoresTheMatch() async throws {
        let browser = Browser()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addScriptMessageHandler(browser, contentWorld: .page, name: ArchivePage.Bridge.messageName)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: configuration)
        window.contentView = webView
        webView.loadHTMLString(ArchivePage.html(for: webView), baseURL: nil)
        func rows() async throws -> Int? {
            try await webView.callAsyncJavaScript("return document.querySelectorAll('#list .row').length", contentWorld: .page) as? Int
        }
        for _ in 0..<200 where try await rows() != 3 { try await Task.sleep(for: .milliseconds(25)) }
        for (title, wait) in [("GitHub", 0), ("Recipes", 120)] {
            let restored = browser.asked("restore").count
            _ = try await webView.callAsyncJavaScript("""
                query.focus(); query.value = '\(title)'; query.dispatchEvent(new Event('input'));
                if (\(wait)) await new Promise((r) => setTimeout(r, \(wait)));
                query.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
                """, contentWorld: .page)
            for _ in 0..<200 where browser.asked("restore").count == restored { try await Task.sleep(for: .milliseconds(25)) }
            #expect(browser.asked("restore").last?["id"] as? String == title)
        }
        #expect(browser.asked("restore").count == 2)
        // ⌘F: the page's own field, its text chosen to type over.
        ArchivePage.focusSearch(in: webView)
        let field = try await webView.callAsyncJavaScript("return [document.activeElement.id, query.selectionStart, query.selectionEnd].join()", contentWorld: .page) as? String
        #expect(field == "query,0,7")
        withExtendedLifetime(window) {}
    }

    /// The page's policy: one script, allowed by its nonce, and nothing loaded from anywhere else (#881).
    @Test func thePageRunsUnderItsPolicy() {
        let page = ArchivePage.html(for: WKWebView(frame: .zero), nonce: "n0nce")
        #expect(page.contains(#"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-n0nce'; img-src zigzag: data:; base-uri 'none'; form-action 'none'">"#))
        #expect(page.contains(#"<script nonce="n0nce">"#))
        #expect(page.components(separatedBy: "<script").count == 2)
    }
}
