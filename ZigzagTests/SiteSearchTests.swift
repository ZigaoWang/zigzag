import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Settings › Search › Site Search and the command bar's Tab into a site (specs/settings.md, Search).
@MainActor @Suite(.serialized) struct SiteSearchTests {
    private static let taobao = "http://127.0.0.1:9/search?q=%s"

    /// A store of its own for each test, put back afterwards.
    private func withStore(_ body: () async throws -> Void) async rethrows {
        let name = "SiteSearchTests.\(UUID().uuidString)"
        let previous = SiteSearches.defaults
        SiteSearches.defaults = UserDefaults(suiteName: name)!
        defer {
            SiteSearches.defaults.removePersistentDomain(forName: name)
            SiteSearches.defaults = previous
        }
        try await body()
    }

    @Test func aSiteYouAddIsSearchedWithItsKeyword() async throws {
        try await withStore {
            let saved = try #require(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "TB", template: Self.taobao)))
            #expect(SiteSearches.custom == [saved])
            let site = try #require(SiteSearch.match("tb"))
            #expect(site.name == "Taobao" && site.isCustom)
            #expect(SiteSearch.match("Taob")?.name == "Taobao")
            #expect(site.url(for: "red shoes")?.absoluteString == "http://127.0.0.1:9/search?q=red%20shoes")
            // Built-ins still answer as before.
            #expect(SiteSearch.match("yt")?.name == "YouTube")
        }
    }

    @Test func theSitesFollowEveryChangeThoughTheyAreKept() async throws {
        try await withStore {
            let youTube = try #require(SiteSearch.builtIn.first { $0.name == "YouTube" })
            #expect(SiteSearch.all.contains { $0.id == youTube.id })
            SiteSearches.setOn(false, builtIn: youTube.id)
            #expect(!SiteSearch.all.contains { $0.id == youTube.id })
            SiteSearches.setOn(true, builtIn: youTube.id)
            #expect(SiteSearch.all.contains { $0.id == youTube.id })
            let saved = try #require(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: Self.taobao)))
            #expect(SiteSearch.all.contains { $0 == saved.site })
        }
    }

    @Test func editingASiteChangesItsKeywordAndAddress() async throws {
        try await withStore {
            var site = try #require(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: Self.taobao)))
            site.keyword = "taob"
            site.template = "http://127.0.0.1:9/s?k={query}"
            #expect(SiteSearches.save(site) != nil)
            #expect(SiteSearches.custom.count == 1)
            #expect(SiteSearches.custom[0].template == "http://127.0.0.1:9/s?k=%s")
            #expect(SiteSearch.match("tb") == nil)
            #expect(SiteSearch.match("taob")?.url(for: "x")?.absoluteString == "http://127.0.0.1:9/s?k=x")
            // Turned off, it's left out.
            SiteSearches.setEnabled(false, custom: site.id)
            #expect(SiteSearch.match("taob") == nil)
        }
    }

    @Test func removingASiteTakesItsKeywordAway() async throws {
        try await withStore {
            let site = try #require(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: Self.taobao)))
            SiteSearches.remove(site.id)
            #expect(SiteSearches.custom.isEmpty)
            #expect(SiteSearch.match("tb") == nil)
            #expect(SiteSearches.defaults.data(forKey: SiteSearches.key) == nil)
        }
    }

    @Test func aKeywordAlreadyUsedIsRefused() async throws {
        try await withStore {
            let first = try #require(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: Self.taobao)))
            #expect(SiteSearches.problem(name: "Other", keyword: "TB", template: Self.taobao) == .keywordTaken("Taobao"))
            #expect(SiteSearches.save(CustomSiteSearch(name: "Other", keyword: "Tb", template: Self.taobao)) == nil)
            // A built-in's, whatever its case, while it's on.
            #expect(SiteSearches.problem(name: "Other", keyword: "YT", template: Self.taobao) == .keywordTaken("YouTube"))
            SiteSearches.setOn(false, builtIn: "youtube")
            #expect(SiteSearches.problem(name: "Other", keyword: "yt", template: Self.taobao) == nil)
            // Its own keyword is no clash when it's saved again.
            #expect(SiteSearches.problem(name: "Taobao", keyword: "tb", template: Self.taobao, editing: first.id) == nil)
            #expect(SiteSearches.problem(name: "Other", keyword: "t b", template: Self.taobao) == .spaceInKeyword)
            #expect(SiteSearches.problem(name: "Other", keyword: "t", template: Self.taobao) == .keywordTooShort)
            #expect(SiteSearches.problem(name: " ", keyword: "ot", template: Self.taobao) == .noName)
        }
    }

    @Test func anAddressThatCantSearchIsRefused() async throws {
        try await withStore {
            for bad in ["", "http://127.0.0.1:9/search", "http://127.0.0.1:9/?q=%s&r=%s", "ftp://example.com/?q=%s",
                        "http://127.0.0.1:9/?q=%s&r={query}"] {
                #expect(SiteSearches.problem(name: "Taobao", keyword: "tb", template: bad) == .invalidTemplate, "\(bad)")
            }
            #expect(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: "http://127.0.0.1:9/search")) == nil)
            #expect(SiteSearches.custom.isEmpty)
            #expect(SiteSearches.template("s.taobao.com/search?q={query}") == "https://s.taobao.com/search?q=%s")
        }
    }

    @Test func aBuiltInTurnedOffIsNotOffered() async throws {
        try await withStore {
            SiteSearches.setOn(false, builtIn: "youtube")
            #expect(SiteSearch.match("youtube") == nil)
            #expect(!SiteSearch.all.contains { $0.id == "youtube" })
            SiteSearches.setOn(true, builtIn: "youtube")
            #expect(SiteSearch.match("youtube")?.name == "YouTube")
        }
    }

    @Test func googleDriveAndGmailAreSearchedFromTheBar() async throws {
        try await withStore {
            let drive = try #require(SiteSearch.match("drive"))
            #expect(drive.name == "Google Drive")
            #expect(SiteSearch.match("google dr")?.name == "Google Drive")
            #expect(drive.url(for: "q3 budget")?.absoluteString == "https://drive.google.com/drive/search?q=q3%20budget")
            let gmail = try #require(SiteSearch.match("gma"))
            #expect(gmail.name == "Gmail")
            #expect(gmail.url(for: "from:bob invoice")?.absoluteString == "https://mail.google.com/mail/u/0/#search/from:bob%20invoice")
            // Google itself still comes first.
            #expect(SiteSearch.match("goo")?.name == "Google")
        }
    }

    /// "AC/DC" is one search where the words are a step of the address, and an address of yours that takes a path keeps
    /// it as typed (#1057).
    @Test func aSlashInTheWordsIsPartOfTheSearch() async throws {
        try await withStore {
            @MainActor func address(_ keyword: String, _ words: String) -> String? { SiteSearch.exact(keyword)?.url(for: words)?.absoluteString }
            #expect(address("spotify", "AC/DC") == "https://open.spotify.com/search/AC%2FDC")
            #expect(address("maps", "24/7 pharmacy") == "https://www.google.com/maps/search/24%2F7%20pharmacy")
            #expect(address("gmail", "invoice 2024/11") == "https://mail.google.com/mail/u/0/#search/invoice%202024%2F11")
            #expect(address("yt", "AC/DC") == "https://www.youtube.com/results?search_query=AC/DC")
            for (keyword, template) in [("work", "https://mail.google.com/mail/u/1/#search/%s"), ("repo", "https://127.0.0.1:9/%s"),
                                        ("path", "https://127.0.0.1:9/search/%s")] {
                #expect(SiteSearches.save(CustomSiteSearch(name: keyword, keyword: keyword, template: template)) != nil)
            }
            #expect(address("work", "2024/11") == "https://mail.google.com/mail/u/1/#search/2024%2F11")
            #expect(address("repo", "apple/swift") == "https://127.0.0.1:9/apple/swift")
            #expect(address("path", "apple/swift") == "https://127.0.0.1:9/search/apple/swift")
            // Zigzag's own, its address changed to open a repository.
            #expect(SiteSearches.editBuiltIn("github", name: "GitHub", keyword: "gh", template: "https://github.com/%s"))
            #expect(address("gh", "apple/swift") == "https://github.com/apple/swift")
        }
    }

    @Test func tabSearchesASiteYouAddedAndBackspaceLeavesIt() async throws {
        try await withStore {
            #expect(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: Self.taobao)) != nil)
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: nil, title: "A", spaceID: space)
            manager.adopt([tab], in: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
            defer { controller.window?.close() }
            controller.newTab(nil)
            let bar = controller.commandBar
            defer { if bar.isVisible { bar.debugEscape(); bar.debugEscape() } }
            bar.debugType("tb")
            #expect(bar.debugState["hint"] as? String == "Search Taobao")
            bar.debugTab()
            #expect(bar.debugState["chip"] as? String == "Taobao")
            #expect(bar.isSearchingSite)
            bar.debugType("shoes")
            let rows = try #require(bar.debugState["rows"] as? [[String: Any]])
            #expect(rows.first?["kind"] as? String == "searchOn(http://127.0.0.1:9/search?q=shoes)")
            #expect(rows.first?["detail"] as? String == "Search Taobao")
            bar.debugType("")
            bar.debugBackspace()
            #expect(bar.debugState["chip"] as? String == "")
            #expect(bar.debugState["typed"] as? String == "tb")
        }
    }

    /// The address bar completes a site's address from your open tabs: it offers that site's search, and Tab goes
    /// into it, as typing the address in full does (#790).
    @Test func tabOnACompletedSiteSearchesIt() async throws {
        try await withStore {
            #expect(SiteSearches.save(CustomSiteSearch(name: "Zq Search", keyword: "zqs", template: "https://zq-search.test/find?q=%s")) != nil)
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: nil, title: "A", spaceID: space)
            let open = [Tab(url: URL(string: "https://zq-search.test/")!, title: "Zq", spaceID: space),
                        Tab(url: URL(string: "https://xjother.test/")!, title: "Other", spaceID: space)]
            manager.adopt([tab] + open, in: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
            defer { controller.window?.close() }
            controller.newTab(nil)
            let bar = controller.commandBar
            defer { if bar.isVisible { bar.debugEscape(); bar.debugEscape() } }
            @MainActor func completes(_ typed: String, to text: String) async {
                bar.debugType(typed)
                for _ in 0..<200 where bar.debugState["field"] as? String != text { try? await Task.sleep(for: .milliseconds(50)) }
                #expect(bar.debugState["field"] as? String == text)
            }

            // Two letters name no site; the completion does.
            await completes("zq", to: "zq-search.test")
            #expect(bar.debugState["hint"] as? String == "Search Zq Search")
            bar.debugTabKey()
            #expect(bar.debugState["chip"] as? String == "Zq Search")
            bar.debugType("shoes")
            let rows = try #require(bar.debugState["rows"] as? [[String: Any]])
            #expect(rows.first?["kind"] as? String == "searchOn(https://zq-search.test/find?q=shoes)")
            bar.debugType("")
            bar.debugBackspace()
            #expect(bar.debugState["chip"] as? String == "")
            #expect(bar.debugState["typed"] as? String == "zq-search.test")

            // A completion that names no site is only accepted.
            bar.debugEscape()
            bar.debugEscape()
            controller.newTab(nil)
            await completes("xj", to: "xjother.test")
            #expect(bar.debugState["hint"] as? String == "")
            bar.debugTabKey()
            #expect(bar.debugState["chip"] as? String == "")
            #expect(bar.debugState["typed"] as? String == "xjother.test")
        }
    }

    /// ⌘T's bar in a window, searching a site you added: "zqt", Tab, then "lofi". Suggestions are the text and " songs".
    private func searchingASite(_ body: (BrowserWindowController, CommandBarController) throws -> Void) async throws {
        try await withStore {
            #expect(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "zqt", template: Self.taobao)) != nil)
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: nil, title: "A", spaceID: space)
            manager.adopt([tab], in: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
            defer { controller.window?.close() }
            let bar = controller.commandBar
            bar.debugFetcher.debugAnswer = { $0.isEmpty ? [] : [$0 + " songs"] }
            controller.newTab(nil)
            bar.debugType("zqt")
            bar.debugTab()
            bar.debugType("lofi")
            try #require(bar.debugState["chip"] as? String == "Taobao")
            try body(controller, bar)
        }
    }

    /// Out of a site by Esc or Backspace: the list is for the text given back, its suggestions asked for again. The next
    /// ⌘T asks for nothing (#1057).
    @Test func leavingASiteBringsBackSuggestionsForWhatWasTyped() async throws {
        try await searchingASite { controller, bar in
            let fetcher = bar.debugFetcher
            @MainActor func titles() -> [String] { bar.debugResults.map(\.title) }
            #expect(titles() == ["lofi", "lofi songs"])
            bar.debugEscape()
            #expect(bar.debugState["typed"] as? String == "zqt" && fetcher.debugAsked.last == "zqt")
            #expect(titles().contains("zqt songs") && !titles().contains("lofi songs"))
            bar.debugTab()
            bar.debugBackspace()
            #expect(bar.debugState["typed"] as? String == "zqt" && titles().contains("zqt songs"))
            // Closed while still in the site.
            bar.debugTab()
            bar.dismiss(restoringFocus: false)
            let asked = fetcher.debugAsked
            controller.newTab(nil)
            #expect(fetcher.debugAsked == asked && !titles().contains("zqt songs"))
        }
    }

    /// New Tab in the sidebar with the bar open: the site and what's typed stay, and the field has the keyboard (#1057).
    @Test func newTabInTheSidebarKeepsWhatIsInTheBar() async throws {
        try await searchingASite { controller, bar in
            controller.window?.makeFirstResponder(nil)
            controller.listNewTab()
            #expect(bar.debugState["chip"] as? String == "Taobao" && bar.debugState["field"] as? String == "lofi")
            #expect(bar.debugResults.map(\.title) == ["lofi", "lofi songs"] && bar.debugFieldHasKeys)
            bar.debugEscape()
            controller.listNewTab()
            #expect(bar.debugState["chip"] as? String == "" && bar.debugState["field"] as? String == "zqt")
            #expect(bar.debugFieldHasKeys)
        }
    }

    /// ⌘T after a site search: the bar is simply there, with none of the motion Esc has leaving one (#1057).
    @Test func theNextBarOpensWithoutTheLastSiteLeavingIt() async throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try await searchingASite { controller, bar in
            // Its views have their layers once the window has drawn.
            controller.window?.displayIfNeeded()
            @MainActor func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
            let all = views(bar.panelView)
            // Held open: in a window that isn't on screen, motion is over as soon as it's committed.
            CATransaction.begin()
            defer { CATransaction.commit() }
            let field = try #require(all.first { $0 is PlainTextField })
            let name = try #require(all.first { ($0 as? Label)?.stringValue == "Taobao" }?.superview)
            @MainActor func motion() -> Set<String> {
                let layers = [field, name].compactMap(\.layer)
                let keys = Set(layers.flatMap { $0.animationKeys() ?? [] })
                layers.forEach { $0.removeAllAnimations() }
                return keys.intersection(["glide", "hide", kCATransition])
            }
            _ = motion()
            bar.debugEscape()
            #expect(motion() == ["glide", "hide", kCATransition])
            bar.debugTab()
            _ = motion()
            bar.dismiss(restoringFocus: false)
            controller.newTab(nil)
            #expect(bar.debugState["chip"] as? String == "" && !bar.isSearchingSite)
            #expect(motion().isEmpty)
        }
    }

    /// Esc out of a site and Tab straight back in: its name is there, though it was still fading out (#1057).
    @Test func aSiteEnteredAgainAtOnceShowsItsName() async throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try await searchingASite { controller, bar in
            controller.window?.displayIfNeeded()
            @MainActor func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
            let name = try #require(views(bar.panelView).first { ($0 as? Label)?.stringValue == "Taobao" }?.superview)
            bar.debugEscape()
            #expect(name.layer?.opacity == 0)
            bar.debugTab()
            #expect(name.layer?.opacity == 1 && !name.isHidden)
        }
    }

    private final class Host: CommandBarHost {
        let window: NSWindow? = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let commandBarProfile: Profile
        var opened: [CommandResult.Kind] = []
        init(profile: Profile = Profiles.shared.default) {
            commandBarProfile = profile
            window?.isReleasedWhenClosed = false
            window?.contentView = overlay
        }
        var commandBarOverlay: NSView { overlay }
        var commandBarPageFrame: NSRect { overlay.bounds }
        func commandBarAnchor(asked: NSView?) -> NSView? { asked }
        var commandBarTabs: TabManager? { nil }
        var commandBarTab: Tab? { nil }
        var commandBarSpace: SpaceInfo? { nil }
        var commandBarIsPrivate: Bool { false }
        func commandBarWillShow() {}
        func commandBarRestoreFocus() {}
        func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool {
            opened.append(kind)
            return true
        }
        func commandBarDidHide() {}
    }

    /// A bar over `host` with nothing suggested, searching the site whose keyword is `keyword`.
    private func openBar(over host: Host, searching keyword: String) throws -> CommandBarController {
        // An icon it has isn't fetched.
        FaviconStore.shared.remember(NSImage(size: NSSize(width: 16, height: 16)), for: try #require(SiteSearch.exact(keyword)).home)
        let bar = CommandBarController(host: host)
        bar.debugFetcher.debugAnswer = { _ in [] }
        bar.show(mode: .newTab)
        bar.debugType(keyword)
        bar.debugTab()
        #expect(bar.isSearchingSite)
        return bar
    }

    /// Before anything is typed in a site's search, the pages under it are that site's: not another's whose name ends
    /// the same, nor every site under ".co.uk" (#1057).
    @Test func aSitesSearchListsOnlyItsOwnPages() async throws {
        try await withStore {
            let sites = [(home: "https://ex.test", own: "https://help.ex.test/cats", other: "https://netflex.test"),
                         (home: "https://www.zqargos.co.uk", own: "https://zqargos.co.uk/cats", other: "https://www.zqnews.co.uk")]
            for (index, site) in sites.enumerated() {
                let profile = Profile(id: UUID())
                defer { try? FileManager.default.removeItem(at: profile.folder) }
                // The other site has more pages, visited more.
                let others = (0..<60).map { (URL(string: "\(site.other)/watch/\($0)?from=\(site.home)")!, "Other", 50, Date()) }
                #expect(profile.history.importVisits(others + [(URL(string: site.own)!, "Cats", 1, Date())]).imported == 61)
                #expect(SiteSearches.save(CustomSiteSearch(name: "Zq \(index)", keyword: "zq\(index)", template: site.home + "/search?q=%s")) != nil)
                let host = Host(profile: profile)
                let bar = try openBar(over: host, searching: "zq\(index)")
                defer { bar.dismiss(restoringFocus: false) }
                for _ in 0..<200 where bar.debugResults.count < 2 { try await Task.sleep(for: .milliseconds(50)) }
                #expect(bar.debugResults.map(\.kind) == [.open(URL(string: site.home)!), .history(URL(string: site.own)!)])
            }
        }
    }

    /// Paste and Search in a site's search searches that site, as Return does; an address still opens (#1057).
    @Test func pasteAndSearchSearchesTheSiteInFront() async throws {
        try await withStore {
            #expect(SiteSearches.save(CustomSiteSearch(name: "Zq Search", keyword: "zqs", template: "https://zq-search.test/find?q=%s")) != nil)
            @MainActor func paste(_ text: String, into bar: CommandBarController) throws {
                let item = try #require(bar.pasteItems(for: text).first)
                _ = item.target?.perform(try #require(item.action), with: item)
            }
            let host = Host()
            try paste("red shoes", into: try openBar(over: host, searching: "zqs"))
            try paste("https://example.com/a", into: try openBar(over: host, searching: "zqs"))
            // No site in front: the search engine, as before.
            let bar = CommandBarController(host: host)
            bar.show(mode: .newTab)
            try paste("red shoes", into: bar)
            #expect(host.opened == [.searchOn(URL(string: "https://zq-search.test/find?q=red%20shoes")!), .open(URL(string: "https://example.com/a")!), .search("red shoes")])
        }
    }

    @Test func settingsListsYourSitesThenZigzagsOwn() async throws {
        try await withStore {
            #expect(SiteSearches.save(CustomSiteSearch(name: "Taobao", keyword: "tb", template: Self.taobao)) != nil)
            let settings = SettingsView(pane: .search)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            let rows = settings.debugSiteSearchRows
            #expect(rows.first == "Taobao")
            #expect(rows.dropFirst().first == "\(SiteSearch.builtIn.count) sites from Zigzag")
            // Removed elsewhere, the list follows.
            SiteSearches.remove(SiteSearches.custom[0].id)
            #expect(settings.debugSiteSearchRows.first == "\(SiteSearch.builtIn.count) sites from Zigzag")
        }
    }

    /// An address with its search words deleted says where they go (#792).
    @Test func anEmptiedQueryIsTheSearchTerm() {
        func template(_ url: String) -> String? { SiteSearches.template(pasted: url) }
        #expect(template("https://example.com/?s=") == "https://example.com/?s=%s")
        #expect(template("https://example.com/?s=&y=xyz") == "https://example.com/?s=%s&y=xyz")
        #expect(template("https://example.com/find?lang=en&zz=") == "https://example.com/find?lang=en&zz=%s")
        #expect(template("https://example.com/?s") == "https://example.com/?s=%s")
        #expect(template("https://example.com/?y=xyz&s#top") == "https://example.com/?y=xyz&s=%s#top")
        let bare = SiteSearches.detect("https://example.com/?s&y=1")
        #expect(bare?.before == "example.com/?s=" && bare?.after == "&y=1")
        // More than one empty: the usual names among them, else nothing.
        #expect(template("https://example.com/?a=&q=") == "https://example.com/?a=&q=%s")
        #expect(template("https://example.com/?a=&b=") == nil)
        #expect(template("https://example.com/?q=&s=") == nil)
        // Nothing emptied: as before.
        #expect(template("https://example.com/?q=cats") == "https://example.com/?q=%s")
        #expect(template("https://example.com/?q=cats&a=&b=") == "https://example.com/?q=%s&a=&b=")
        #expect(template("https://example.com/?q=cats&page=") == "https://example.com/?q=%s&page=")
        #expect(template("https://example.com/?q=&page=") == "https://example.com/?q=%s&page=")
    }

    /// The example row marks the search words with the pill, not an invented search (#792).
    @Test func theExampleRowShowsTheSearchTermPill() {
        let example = SearchExample()
        example.show(shortcut: "yandex", template: "https://yandex.com/search/?text=%s")
        #expect(example.subviews.contains { $0 is AddressField.Pill })
        #expect(example.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.allSatisfy { $0 != SiteSearchSheet.exampleWords })
    }
}

/// Sites you search on, learned for Tab (specs/settings.md, Sites you search on).
@MainActor @Suite(.serialized) struct SiteSearchLearningTests {
    private typealias Submission = SiteSearchLearning.Submission

    private func withStore(_ body: () async throws -> Void) async rethrows {
        let name = "SiteSearchLearningTests.\(UUID().uuidString)"
        let previous = SiteSearches.defaults
        SiteSearches.defaults = UserDefaults(suiteName: name)!
        defer {
            SiteSearches.defaults.removePersistentDomain(forName: name)
            SiteSearches.defaults = previous
        }
        try await body()
    }

    private let taobaoForm = Submission(action: URL(string: "https://s.taobao.com/search?old=1#top"), pairs: [("q", nil), ("ie", "utf8")])

    private func noFetch(_ url: URL) async -> Data? {
        Issue.record("fetched \(url)")
        return nil
    }

    @Test func aSiteSearchedOnIsLearned() async throws {
        try await withStore {
            #expect(await SiteSearchLearning.shared.learn(taobaoForm, onHost: "www.taobao.com", fetch: noFetch))
            let learned = try #require(SiteSearches.learned.first)
            #expect(learned.domain == "taobao.com" && learned.name == "taobao.com" && learned.isEnabled)
            #expect(learned.template == "https://s.taobao.com/search?q=%s&ie=utf8")
            let site = try #require(SiteSearch.match("taobao"))
            #expect(site.isLearned && site.name == "taobao.com")
            #expect(SiteSearch.match("taob")?.isLearned == true)
            #expect(SiteSearch.match("taobao.com")?.isLearned == true)
            #expect(site.url(for: "red shoes")?.absoluteString == "https://s.taobao.com/search?q=red%20shoes&ie=utf8")
            // The site's own name, when the page gives one.
            var named = taobaoForm
            named.siteName = " 淘宝网 \n"
            SiteSearches.removeLearned("taobao.com")
            #expect(await SiteSearchLearning.shared.learn(named, onHost: "www.taobao.com", fetch: noFetch))
            #expect(SiteSearches.learned.first?.name == "淘宝网")
        }
    }

    @Test func openSearchIsPreferredAndReadSafely() async throws {
        try await withStore {
            let description = """
            <?xml version="1.0"?>
            <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
              <ShortName>Example Shop</ShortName>
              <Url type="application/x-suggestions+json" template="https://shop.example.co.uk/suggest?q={searchTerms}"/>
              <Url type="text/html" method="get" template="https://shop.example.co.uk/find?q={searchTerms}&amp;page={startPage?}&amp;enc={inputEncoding}"/>
            </OpenSearchDescription>
            """
            var fetched: [URL] = []
            var submission = Submission(action: URL(string: "https://shop.example.co.uk/search"), pairs: [("query", nil)])
            submission.openSearch = URL(string: "https://shop.example.co.uk/opensearch.xml")
            #expect(await SiteSearchLearning.shared.learn(submission, onHost: "shop.example.co.uk") { url in
                fetched.append(url)
                return Data(description.utf8)
            })
            #expect(fetched == [URL(string: "https://shop.example.co.uk/opensearch.xml")!])
            #expect(SiteSearches.learned.first?.name == "Example Shop")
            #expect(SiteSearches.learned.first?.template == "https://shop.example.co.uk/find?q=%s&page=&enc=UTF-8")
            // Learned already: nothing is fetched again.
            #expect(await SiteSearchLearning.shared.learn(submission, onHost: "shop.example.co.uk", fetch: noFetch))

            // A description on another site isn't fetched; the form's address is kept.
            SiteSearches.removeLearned("example.co.uk")
            submission.openSearch = URL(string: "https://elsewhere.test/opensearch.xml")
            #expect(await SiteSearchLearning.shared.learn(submission, onHost: "shop.example.co.uk", fetch: noFetch))
            #expect(SiteSearches.learned.first?.template == "https://shop.example.co.uk/search?query=%s")

            // One that searches another site, or has a parameter Zigzag can't fill, gives way to the form.
            #expect(SiteSearchLearning.openSearch(Data(description.replacingOccurrences(of: "https://shop.example.co.uk/find", with: "https://evil.test/find").utf8))?.template
                    == "https://evil.test/find?q=%s&page=&enc=UTF-8")
            SiteSearches.removeLearned("example.co.uk")
            submission.openSearch = URL(string: "https://shop.example.co.uk/opensearch.xml")
            #expect(await SiteSearchLearning.shared.learn(submission, onHost: "shop.example.co.uk") { _ in
                Data(description.replacingOccurrences(of: "https://shop.example.co.uk/find", with: "https://evil.test/find").utf8)
            })
            #expect(SiteSearches.learned.first?.template == "https://shop.example.co.uk/search?query=%s")
            // So does an old one that still says http (#1057).
            SiteSearches.removeLearned("example.co.uk")
            #expect(await SiteSearchLearning.shared.learn(submission, onHost: "shop.example.co.uk") { _ in
                Data(description.replacingOccurrences(of: "https://", with: "http://").utf8)
            })
            #expect(SiteSearches.learned.first?.template == "https://shop.example.co.uk/search?query=%s")
            #expect(SiteSearchLearning.openSearch(Data(description.replacingOccurrences(of: "{inputEncoding}", with: "{sessionKey}").utf8)) == nil)
            #expect(SiteSearchLearning.openSearch(Data("<html>not a description</html>".utf8)) == nil)
            // POST only: none.
            #expect(SiteSearchLearning.openSearch(Data(description.replacingOccurrences(of: "method=\"get\"", with: "method=\"post\"").utf8)) == nil)
        }
    }

    @Test func urlTemplateLearnsTheChangedSearchParameter() throws {
        let cases: [(from: String, to: String, typed: String, field: SiteSearchLearning.FieldKind, template: String)] = [
            ("https://yandex.com/", "https://yandex.com/search/?text=cats&lr=213", "cats", .text,
             "https://yandex.com/search/?text=%s&lr=213"),
            ("https://www.amazon.com/", "https://www.amazon.com/s?k=cats&ref=nb_sb_noss", "cats", .text,
             "https://www.amazon.com/s?k=%s&ref=nb_sb_noss"),
            ("https://www.ebay.com/", "https://www.ebay.com/sch/i.html?_nkw=cats&_sacat=0", "cats", .text,
             "https://www.ebay.com/sch/i.html?_nkw=%s&_sacat=0"),
            ("https://www.imdb.com/", "https://www.imdb.com/find/?q=cats#results", "cats", .text,
             "https://www.imdb.com/find/?q=%s#results"),
            ("https://www.youtube.com/", "https://www.youtube.com/results?search_query=cats", "cats", .text,
             "https://www.youtube.com/results?search_query=%s"),
            ("https://shop.test/", "https://shop.test/search?q=red+shoes&sort=new", "red shoes", .text,
             "https://shop.test/search?q=%s&sort=new"),
            ("https://shop.test/", "https://shop.test/search?q=red%20shoes", "red shoes", .search,
             "https://shop.test/search?q=%s"),
            ("https://shop.test/", "https://shop.test/?q=a%2Bb", "a+b", .text,
             "https://shop.test/?q=%s"),
            ("https://shop.test/search?lang=en&q=old", "https://shop.test/search?lang=en&q=cats", "cats", .text,
             "https://shop.test/search?lang=en&q=%s"),
            ("https://shop.test/?lang=en", "https://shop.test/?lang=en&q=cats", "cats", .text,
             "https://shop.test/?lang=en&q=%s"),
            ("https://shop.test/", "https://shop.test/find?term2=cats&x=1", "cats", .text,
             "https://shop.test/find?term2=%s&x=1"),
            // One that looks like a key or token is left out (#1057), unless it's the search itself.
            ("https://forum.test/", "https://forum.test/search.php?keywords=cats&sid=3f9a7c", "cats", .text,
             "https://forum.test/search.php?keywords=%s"),
            ("https://forum.test/", "https://forum.test/search.php?PHPSESSID=3f9a7c&keywords=cats", "cats", .text,
             "https://forum.test/search.php?keywords=%s"),
            ("https://shop.test/?lang=en", "https://shop.test/search?csrf_token=ab12&lang=en&q=cats&t=\(String(repeating: "a", count: 65))#results", "cats", .text,
             "https://shop.test/search?lang=en&q=%s#results"),
            ("https://shop.test/", "https://shop.test/search?key=cats&sort=new", "cats", .text,
             "https://shop.test/search?key=%s&sort=new"),
            // So is a session ID in the path, and nothing else there.
            ("https://www.shop.test/", "https://www.shop.test/search.do;jsessionid=ABC123?q=cats", "cats", .text,
             "https://www.shop.test/search.do?q=%s"),
            ("https://shop.test/", "https://shop.test/en;v=1;JSESSIONID=9F!-12.node1/find;page=1?q=cats&sort=new#results", "cats", .text,
             "https://shop.test/en;v=1/find;page=1?q=%s&sort=new#results"),
        ]
        for item in cases {
            let from = try #require(URL(string: item.from))
            let to = try #require(URL(string: item.to))
            #expect(SiteSearchLearning.urlTemplate(from: from, to: to, typed: item.typed, field: item.field) == item.template, "\(item.to)")
        }
    }

    @Test func urlTemplateRefusesUnsafeOrAmbiguousMatches() throws {
        func template(_ from: String, _ to: String, typed: String = "cats",
                      field: SiteSearchLearning.FieldKind = .text) throws -> String? {
            SiteSearchLearning.urlTemplate(from: try #require(URL(string: from)), to: try #require(URL(string: to)),
                                           typed: typed, field: field)
        }
        #expect(try template("https://shop.test/", "https://shop.test/search?q=cats", field: .search) == "https://shop.test/search?q=%s")
        for field in [SiteSearchLearning.FieldKind.password, .email, .username, .currentPassword] {
            #expect(try template("https://shop.test/", "https://shop.test/search?q=cats", field: field) == nil)
        }
        #expect(try template("https://www.shop.test/", "https://m.shop.test/search?q=cats") == "https://m.shop.test/search?q=%s")
        #expect(try template("https://www.shop.co.uk/", "https://search.shop.co.uk/?q=cats") == "https://search.shop.co.uk/?q=%s")
        #expect(try template("https://www.shop.test/", "https://evil.test/search?q=cats") == nil)
        #expect(try template("http://shop.test/", "https://shop.test/search?q=cats") == nil)
        #expect(try template("https://shop.test/", "http://shop.test/search?q=cats") == nil)
        #expect(try template("https://shop.test/", "https://user:pw@shop.test/search?q=cats") == nil)
        #expect(try template("https://shop.test/search?q=cats", "https://shop.test/search?q=cats&page=2") == nil)
        #expect(try template("https://shop.test/search?q=red+shoes", "https://shop.test/search?q=red+shoes&page=2",
                             typed: "red shoes") == nil)
        #expect(try template("https://shop.test/search/cats", "https://shop.test/search?q=cats") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/search") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/search?q=dogs") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/search?q=cats+shoes") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/search?q=cats+-+Search") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/search?q=cats&oq=cats") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/?q=cats&foo=cats") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/?q=cats&search=cats") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/?q=cats&next=/search?q=cats") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/?q=cats&other=my+cats") == nil)
        #expect(try template("https://shop.test/", "https://shop.test/?q=cats", typed: "  ") == nil)
    }

    @Test func enterInATextFieldIsCapturedOnlyWhenSearchable() async throws {
        let html = """
        <form id="login" autocomplete="current-password"><input id="loginp" type="text" name="u" value="cats"></form>
        <form id="signup" autocomplete="section-signup username"><input id="signupp" type="text" name="u" value="cats"></form>
        <form id="userform"><input id="user" type="text" name="u" value="cats" autocomplete="section-blue username"></form>
        <input id="text" type="text" value="cats">
        <input id="search" type="search" value="cats">
        <input id="bare" value="cats">
        <input id="off" type="text" autocomplete="off" value="cats">
        <input id="password" type="password" value="secret">
        <input id="email" type="email" value="cats">
        <input id="username" type="text" autocomplete="username" value="cats">
        <input id="current" type="text" autocomplete="current-password" value="cats">
        <input id="disabled" type="text" value="cats" disabled>
        <input id="empty" type="text" value="  ">
        """
        let webView = await page(html)
        func read(_ id: String, typed: Bool = true) async throws -> [String: Any]? {
            let result = try await webView.evaluateJavaScript("""
                (() => { const input = document.getElementById('\(id)');
                  return JSON.stringify((\(SiteSearchLearning.enterReader))(input, () => \(typed))); })()
                """) as? String
            return try result.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) as? [String: Any] }
        }
        let text = try #require(try await read("text"))
        #expect(text["previous"] as? String == "https://forms.test/")
        #expect(text["typed"] as? String == "cats")
        #expect(text["field"] as? String == "text")
        let search = try #require(try await read("search"))
        #expect(search["previous"] as? String == "https://forms.test/")
        #expect(search["typed"] as? String == "cats" && search["field"] as? String == "search")
        let bare = try #require(try await read("bare"))
        #expect(bare["field"] as? String == "text")
        let off = try #require(try await read("off"))
        #expect(off["field"] as? String == "text")
        #expect(try await read("text", typed: false) == nil)
        #expect(try await read("disabled") == nil)
        #expect(try await read("empty") == nil)
        for id in ["password", "email", "username", "current", "loginp", "signupp", "user"] {
            #expect(try await read(id) == nil, "\(id)")
        }
        // The message the script sends parses on Zigzag's side; one it can't read teaches nothing.
        let body: [String: Any] = ["enter": ["previous": "https://forms.test/", "typed": "cats", "field": "search"],
                                   "openSearch": "", "siteName": ""]
        let submission = try #require(Submission(body))
        #expect(submission.previous == URL(string: "https://forms.test/"))
        #expect(submission.typed == "cats" && submission.field == .search)
        #expect(Submission(["enter": ["previous": "https://forms.test/", "typed": "cats", "field": "checkbox"]]) == nil)
    }

    @Test func aVisitedPageWithOpenSearchSaysNothing() async throws {
        let messages = Recorder()
        let html = """
        <link rel="search" type="application/opensearchdescription+xml" href="/opensearch.xml" title="Shop Search">
        <form action="/s"><input id="q" type="search" name="q" value="cats"></form>
        """
        let webView = await page(html, watched: messages)
        try await Task.sleep(for: .milliseconds(300))
        #expect(messages.bodies.isEmpty)
        // An Enter event the page raises itself isn't trusted, so the script says nothing more.
        _ = try await webView.evaluateJavaScript("""
            (() => { const input = document.getElementById('q');
              input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true })); })()
            """)
        try await Task.sleep(for: .milliseconds(100))
        #expect(messages.bodies.isEmpty)
    }

    @Test func enterLearnsOnlyAfterTheNavigationItStarted() async throws {
        try await withStore {
            let space = Library.shared.spaces[0].id
            let from = try #require(URL(string: "https://www.shop.test/"))
            let to = try #require(URL(string: "https://www.shop.test/search?q=cats&sort=new"))
            let tab = Tab(url: from, title: "Shop", spaceID: space)
            defer { tab.close() }
            let body: [String: Any] = ["enter": ["previous": from.absoluteString, "typed": "cats", "field": "text"],
                                       "openSearch": "", "siteName": "Shop"]
            let learning = try #require(SiteSearchLearning.shared.receive(body, from: tab, scheme: "https", host: "www.shop.test", fetch: noFetch))
            await Task.yield()
            #expect(SiteSearches.learned.isEmpty)
            tab.load(to)
            #expect(await learning.value)
            let learned = try #require(SiteSearches.learned.first)
            #expect(learned.domain == "shop.test")
            #expect(learned.name == "Shop")
            #expect(learned.template == "https://www.shop.test/search?q=%s&sort=new")
        }
    }

    @Test func enterRefusesAStaleTabAndAnAddressWithoutTheExactQuery() async throws {
        try await withStore {
            let space = Library.shared.spaces[0].id
            let from = try #require(URL(string: "https://www.shop.test/"))
            let destination = try #require(URL(string: "https://www.shop.test/search?q=cats"))
            let body: [String: Any] = ["enter": ["previous": from.absoluteString, "typed": "cats", "field": "search"],
                                       "openSearch": "", "siteName": "Shop"]
            // A different navigation arrived before the search words reached a changed query parameter.
            let redirect = try #require(URL(string: "https://www.shop.test/login?next=/search?q=cats"))
            let redirected = Tab(url: from, title: "Shop", spaceID: space)
            defer { redirected.close() }
            let refused = try #require(SiteSearchLearning.shared.receive(body, from: redirected, scheme: "https", host: "www.shop.test", fetch: noFetch))
            await Task.yield()
            redirected.load(redirect)
            #expect(await !refused.value)
            #expect(SiteSearches.learned.isEmpty)

            // A tab already away from where Enter was pressed teaches nothing, even as it navigates later.
            let stale = Tab(url: redirect, title: "Shop", spaceID: space)
            defer { stale.close() }
            let staleLearning = try #require(SiteSearchLearning.shared.receive(body, from: stale, scheme: "https", host: "www.shop.test", fetch: noFetch))
            await Task.yield()
            stale.load(destination)
            #expect(await !staleLearning.value)
            #expect(SiteSearches.learned.isEmpty)
        }
    }

    @Test func openSearchWaitsForEnterToLandAndIsThenPreferred() async throws {
        try await withStore {
            let description = """
            <?xml version="1.0"?>
            <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
              <ShortName>Arrive Shop</ShortName>
              <Url type="text/html" method="get" template="https://arrive-shop.com/find?q={searchTerms}"/>
            </OpenSearchDescription>
            """
            let space = Library.shared.spaces[0].id
            let from = try #require(URL(string: "https://www.arrive-shop.com/"))
            let to = try #require(URL(string: "https://www.arrive-shop.com/search?q=cats"))
            let tab = Tab(url: from, title: "Arrive", spaceID: space)
            defer { tab.close() }
            let identifier = try #require(URL(string: "https://www.arrive-shop.com/opensearch.xml"))
            let body: [String: Any] = ["enter": ["previous": from.absoluteString, "typed": "cats", "field": "text"],
                                       "openSearch": identifier.absoluteString, "siteName": "Page Name"]
            var fetched: [URL] = []
            let learning = try #require(SiteSearchLearning.shared.receive(body, from: tab, scheme: "https", host: "www.arrive-shop.com") { url in
                fetched.append(url)
                return Data(description.utf8)
            })
            await Task.yield()
            #expect(fetched.isEmpty && SiteSearches.learned.isEmpty)
            tab.load(to)
            #expect(await learning.value)
            #expect(fetched == [identifier])
            let learned = try #require(SiteSearches.learned.first)
            #expect(learned.domain == "arrive-shop.com")
            #expect(learned.name == "Arrive Shop")
            #expect(learned.template == "https://arrive-shop.com/find?q=%s")
        }
    }

    /// Enter in a form sends two notes, and the results can arrive before the site's description: both wait for it, and
    /// it's fetched once (#1057).
    @Test func enterLandingBeforeTheDescriptionWaitsForIt() async throws {
        try await withStore {
            let description = """
            <?xml version="1.0"?>
            <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
              <ShortName>Slow Shop</ShortName>
              <Url type="text/html" method="get" template="https://www.slow-shop.test/find?q={searchTerms}"/>
            </OpenSearchDescription>
            """
            let from = try #require(URL(string: "https://www.slow-shop.test/"))
            let to = try #require(URL(string: "https://www.slow-shop.test/search?q=cats&visit=1"))
            let tab = Tab(url: from, title: "Shop", spaceID: Library.shared.spaces[0].id)
            defer { tab.close() }
            let (arrived, arrive) = AsyncStream.makeStream(of: Void.self)
            var fetched: [URL] = []
            let fetch: (URL) async -> Data? = { url in
                fetched.append(url)
                for await _ in arrived {}
                return Data(description.utf8)
            }
            let page: [String: Any] = ["openSearch": "https://www.slow-shop.test/opensearch.xml", "siteName": "Page Name"]
            let enter = page.merging(["enter": ["previous": from.absoluteString, "typed": "cats", "field": "search"]]) { $1 }
            let form = page.merging(["form": ["action": "https://www.slow-shop.test/search", "pairs": [["q", NSNull()], ["visit", "1"]]]]) { $1 }
            let notes = try [enter, form].map {
                try #require(SiteSearchLearning.shared.receive($0, from: tab, scheme: "https", host: "www.slow-shop.test", fetch: fetch))
            }
            for _ in 0..<200 where fetched.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            tab.load(to)
            try await Task.sleep(for: .milliseconds(50))
            #expect(fetched.count == 1 && SiteSearches.learned.isEmpty)
            arrive.finish()
            for note in notes { #expect(await note.value) }
            #expect(fetched.count == 1)
            #expect(SiteSearches.learned.map(\.name) == ["Slow Shop"])
            #expect(SiteSearches.learned.first?.template == "https://www.slow-shop.test/find?q=%s")
        }
    }

    @Test func formsThatAreNotASearchAreNotLearned() async throws {
        // The page's side: what the script reads from each form.
        let html = """
        <form id="search" action="/s"><input type="search" name="q" value="shoes"><input type="hidden" name="ie" value="utf8">
          <input type="checkbox" name="new" value="1"><select name="sort"><option value="a" selected>A</option><option value="b">B</option></select></form>
        <form id="post" method="post" action="/s"><input name="q" value="shoes"></form>
        <form id="password" action="/s"><input name="q" value="shoes"><input type="password" name="p" value="x"></form>
        <form id="textarea" action="/s"><input name="q" value="shoes"><textarea name="t"></textarea></form>
        <form id="two" action="/s"><input name="q" value="shoes"><input name="r" value="x"></form>
        <form id="email" action="/s"><input type="email" name="q" value="a@b.c"></form>
        <form id="login" autocomplete="current-password" action="/s"><input name="q" value="shoes"></form>
        <form id="signup" autocomplete="section-signup username" action="/s"><input name="q" value="shoes"></form>
        <form id="username" action="/s"><input name="q" value="shoes" autocomplete="section-blue username"></form>
        <form id="current" action="/s"><input name="q" value="shoes" autocomplete="current-password"></form>
        <form id="checked" action="/s"><input name="q" value="shoes"><input type="checkbox" name="new" value="1"></form>
        <form id="empty" action="/s"><input name="q" value=" "></form>
        """
        let webView = await page(html)
        func read(_ id: String, typed: Bool = true, prepare: String = "") async throws -> [String: Any]? {
            let result = try await webView.evaluateJavaScript("""
                (() => { \(prepare); const form = document.getElementById('\(id)');
                  return JSON.stringify((\(SiteSearchLearning.reader))(form, null, () => \(typed))); })()
                """) as? String
            return try result.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) as? [String: Any] }
        }
        let search = try #require(try await read("search"))
        #expect(search["action"] as? String == "https://forms.test/s")
        #expect((search["pairs"] as? [[Any]])?.map { "\($0[0])=\($0[1] is NSNull ? "%s" : "\($0[1])")" } == ["q=%s", "ie=utf8", "sort=a"])
        #expect(try await read("search", typed: false) == nil)
        for id in ["post", "password", "textarea", "two", "email", "login", "signup", "username", "current", "empty"] {
            #expect(try await read(id) == nil, "\(id)")
        }
        #expect(try await read("checked", prepare: "document.querySelector('#checked [name=new]').checked = true") == nil)
        #expect(try await read("search", prepare: "document.querySelector('#search select').value = 'b'") == nil)

        // Zigzag's side: hidden fields that carry a key, or that are long, keep a form out.
        for (name, value) in [("csrf_token", "abc"), ("sessionid", "1"), ("PHPSESSID", "1"), ("key", "x"), ("ref", String(repeating: "a", count: 65))] {
            #expect(SiteSearchLearning.formTemplate(Submission(action: URL(string: "https://www.taobao.com/s"), pairs: [("q", nil), (name, value)]), domain: "taobao.com") == nil)
        }
        #expect(SiteSearchLearning.formTemplate(Submission(action: URL(string: "https://www.taobao.com/s"), pairs: [("q", nil), ("q2", nil)]), domain: "taobao.com") == nil)
        #expect(SiteSearchLearning.formTemplate(Submission(action: URL(string: "https://www.taobao.com/s"), pairs: [("q", nil), ("cat", "a b&c")]), domain: "taobao.com")
                == "https://www.taobao.com/s?q=%s&cat=a+b%26c")
        // A session ID in the form's own address is left out (#1057).
        #expect(SiteSearchLearning.formTemplate(Submission(action: URL(string: "https://www.taobao.com/s;jsessionid=ABC123?old=1"), pairs: [("q", nil), ("cat", "1")]), domain: "taobao.com")
                == "https://www.taobao.com/s?q=%s&cat=1")
    }

    @Test func onlySameSiteHttpsAddressesAreKept() async throws {
        try await withStore {
            for action in ["http://s.taobao.com/search", "https://evil.test/search", "https://user:pw@s.taobao.com/search"] {
                #expect(SiteSearchLearning.formTemplate(Submission(action: URL(string: action), pairs: [("q", nil)]), domain: "taobao.com") == nil, "\(action)")
            }
            #expect(!SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://evil.test/?q=%s"))
            #expect(!SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "http://taobao.com/?q=%s"))
            #expect(!SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://taobao.com/?q=%s&r=%s"))
            // A page that's an address or has no registrable domain teaches nothing.
            #expect(await !SiteSearchLearning.shared.learn(Submission(action: URL(string: "https://127.0.0.1/s"), pairs: [("q", nil)]), onHost: "127.0.0.1", fetch: noFetch))
            #expect(SiteSearches.learned.isEmpty)
        }
    }

    @Test func visitsPrivateWindowsAndKnownSitesTeachNothing() async throws {
        try await withStore {
            // A page with a search box, visited, and its form sent by the page itself: the script says nothing.
            let messages = Recorder()
            let webView = await page("""
                <form action="/s"><input type="search" name="q"></form>
                <script>setTimeout(() => { const f = document.forms[0]; f.q.value = 'shoes'; f.requestSubmit(); }, 50)</script>
                """, watched: messages)
            _ = webView
            try await Task.sleep(for: .milliseconds(600))
            #expect(messages.bodies.isEmpty)

            let body: [String: Any] = ["form": ["action": "https://s.taobao.com/search", "pairs": [["q", NSNull()]]], "openSearch": "", "siteName": ""]
            let space = Library.shared.spaces[0].id
            let tab = Tab(url: nil, title: "A", spaceID: space)
            tab.privateStore = .nonPersistent()
            #expect(SiteSearchLearning.shared.receive(body, from: tab, scheme: "https", host: "www.taobao.com", fetch: noFetch) == nil)
            tab.privateStore = nil
            #expect(SiteSearchLearning.shared.receive(body, from: tab, scheme: "http", host: "www.taobao.com", fetch: noFetch) == nil)
            #expect(SiteSearches.learned.isEmpty)
            let learning = try #require(SiteSearchLearning.shared.receive(body, from: tab, scheme: "https", host: "www.taobao.com", fetch: noFetch))
            #expect(await learning.value)
            #expect(SiteSearches.learned.map(\.domain) == ["taobao.com"])

            // Zigzag's own, on or off, and yours are never learned.
            let youtube = Submission(action: URL(string: "https://www.youtube.com/results"), pairs: [("search_query", nil)])
            #expect(await !SiteSearchLearning.shared.learn(youtube, onHost: "www.youtube.com", fetch: noFetch))
            SiteSearches.setOn(false, builtIn: "youtube")
            #expect(await !SiteSearchLearning.shared.learn(youtube, onHost: "www.youtube.com", fetch: noFetch))
            #expect(SiteSearches.save(CustomSiteSearch(name: "Shop", keyword: "shop", template: "https://shop.example.co.uk/s?q=%s")) != nil)
            #expect(await !SiteSearchLearning.shared.learn(Submission(action: URL(string: "https://shop.example.co.uk/x"), pairs: [("q", nil)]), onHost: "shop.example.co.uk", fetch: noFetch))
            #expect(SiteSearches.learned.map(\.domain) == ["taobao.com"])
        }
    }

    @Test func learnedSitesComeAfterBuiltInsAndYours() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "amazon.de", name: "Amazon", template: "https://www.amazon.de/s?k=%s"))
            #expect(SiteSearch.match("amazon")?.id == "amazon")
            #expect(SiteSearch.match("amazon.de")?.isLearned == true)
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            #expect(SiteSearches.save(CustomSiteSearch(name: "Mine", keyword: "taobao", template: "https://127.0.0.1:9/?q=%s")) != nil)
            #expect(SiteSearch.match("taobao")?.name == "Mine")
        }
    }

    @Test func theLearnedListIsBounded() async throws {
        try await withStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            for i in 0..<SiteSearches.learnedLimit {
                #expect(SiteSearches.learn(domain: "site\(i).com", name: "", template: "https://site\(i).com/?q=%s", at: start.addingTimeInterval(Double(i) * 60)))
            }
            // The oldest, searched again with Tab, stays; the next oldest goes.
            let oldest = try #require(SiteSearches.learned.last)
            #expect(oldest.domain == "site0.com")
            SiteSearches.searched(oldest.site, at: start.addingTimeInterval(2 * 24 * 60 * 60))
            #expect(SiteSearches.learned.first?.domain == "site0.com")
            #expect(SiteSearches.learn(domain: "new.com", name: "", template: "https://new.com/?q=%s", at: start.addingTimeInterval(3 * 24 * 60 * 60)))
            let domains = SiteSearches.learned.map(\.domain)
            #expect(domains.count == SiteSearches.learnedLimit)
            #expect(domains.first == "new.com" && domains.contains("site0.com") && !domains.contains("site1.com"))
            // Searched again within a day: nothing is written.
            let before = SiteSearches.defaults.data(forKey: SiteSearches.learnedKey)
            #expect(SiteSearches.learn(domain: "new.com", name: "", template: "https://new.com/?q=%s", at: start.addingTimeInterval(3 * 24 * 60 * 60 + 60)))
            #expect(SiteSearches.defaults.data(forKey: SiteSearches.learnedKey) == before)
        }
    }

    @Test func offStaysOffAndRemoveForgets() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            SiteSearches.setEnabled(false, learned: "taobao.com")
            #expect(SiteSearch.match("taobao") == nil)
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s", at: Date().addingTimeInterval(3 * 24 * 60 * 60)))
            #expect(SiteSearches.learned.first?.isEnabled == false)
            #expect(SiteSearch.match("taobao") == nil)
            SiteSearches.removeLearned("taobao.com")
            #expect(SiteSearches.learned.isEmpty)
            #expect(SiteSearches.defaults.data(forKey: SiteSearches.learnedKey) == nil)
            #expect(SiteSearch.match("taobao") == nil)
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            #expect(SiteSearch.match("taobao")?.isLearned == true)
        }
    }

    @Test func learnedSitesSyncAndAreBackedUp() {
        #expect(SyncPreferences.keys.contains(SiteSearches.learnedKey))
        #expect(ZigzagBackup.settingKeys.contains(SiteSearches.learnedKey))
        #expect(SyncPreferences.keys.contains(SiteSearches.builtInKey) && ZigzagBackup.settingKeys.contains(SiteSearches.builtInKey))
    }

    @Test func settingsListsLearnedSitesBetweenYoursAndZigzags() async throws {
        try await withStore {
            #expect(SiteSearches.save(CustomSiteSearch(name: "Mine", keyword: "mi", template: "https://127.0.0.1:9/?q=%s")) != nil)
            let settings = SettingsView(pane: .search)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            let zigzags = "\(SiteSearch.builtIn.count) sites from Zigzag"
            #expect(settings.debugSiteSearchRows == ["Mine", zigzags])
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            #expect(settings.debugSiteSearchRows == ["Mine", "Taobao", zigzags])
            SiteSearches.removeLearned("taobao.com")
            #expect(settings.debugSiteSearchRows == ["Mine", zigzags])
        }
    }

    @Test func rowsShowTheShortcutThenTabOrOff() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            #expect(SiteSearches.learn(domain: "etsy.com", name: "Etsy", template: "https://www.etsy.com/search?q=%s"))
            SiteSearches.setEnabled(false, learned: "etsy.com")
            let settings = SettingsView(pane: .search)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            let rows = settings.debugSiteSearchViews
            #expect(rows.first { $0.siteName == "Taobao" }?.debugTrailing == "taobao Tab")
            #expect(rows.first { $0.siteName == "Etsy" }?.debugTrailing == "Off")
            // Nothing but the row itself to press: no switches, no trash.
            #expect(rows.allSatisfy { $0.selfAndDescendants(of: Toggle.self).isEmpty && $0.selfAndDescendants(of: IconButton.self).isEmpty })
        }
    }

    @Test func deleteIsInEveryEditSheet() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            // A learned site: Delete, at once.
            let sheet = SiteSearchSheet.show(.learned(try #require(SiteSearches.learned.first)), in: host)
            let remove = try #require(sheet.leadingButtons.first)
            #expect(sheet.leadingButtons.map(\.title) == ["Delete"] && remove.isDestructive)
            #expect(remove.accessibilityPerformPress())
            #expect(SiteSearches.learned.isEmpty)
            // A site you added: Delete, which asks first (here, the closure that would).
            let mine = try #require(SiteSearches.save(CustomSiteSearch(name: "Mine", keyword: "mi", template: "https://127.0.0.1:9/?q=%s")))
            var asked: CustomSiteSearch?
            let edit = SiteSearchSheet.show(.custom(mine), in: host) { asked = $0 }
            let delete = try #require(edit.leadingButtons.first)
            #expect(edit.leadingButtons.map(\.title) == ["Delete"] && delete.isDestructive)
            #expect(delete.accessibilityPerformPress())
            #expect(asked == mine && SiteSearches.custom == [mine])
            // Zigzag's own: Delete at once, and Reset once changed.
            let builtIn = SiteSearchSheet.show(.builtIn(SiteSearch.builtIn[0]), in: host)
            #expect(builtIn.leadingButtons.map(\.title) == ["Delete"] && builtIn.leadingButtons[0].isDestructive)
            #expect(builtIn.leadingButtons[0].accessibilityPerformPress())
            #expect(!SiteSearches.builtIns.contains { $0.id == "youtube" })
            #expect(SiteSearches.editBuiltIn("github", name: "GitHub", keyword: "gh", template: "https://github.com/search?q=%s&type=code"))
            let github = try #require(SiteSearches.builtIns.first { $0.id == "github" })
            let edited = SiteSearchSheet.show(.builtIn(github), in: host)
            #expect(edited.leadingButtons.map(\.title) == ["Delete", "Reset to Default"])
            #expect(edited.leadingButtons[1].accessibilityPerformPress())
            #expect(!SiteSearches.isEdited(builtIn: "github"))
            // Adding one has nothing to delete.
            #expect(SiteSearchSheet.show(.new, in: host).leadingButtons.isEmpty)
        }
    }

    @Test func eachRowsMenuEditsAndDeletes() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            #expect(SiteSearches.save(CustomSiteSearch(name: "Mine", keyword: "mi", template: "https://127.0.0.1:9/?q=%s")) != nil)
            let settings = SettingsView(pane: .search)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            @MainActor func menu(_ name: String) throws -> NSMenu { try #require(settings.debugSiteSearchViews.first { $0.siteName == name }).actionsMenu() }
            @MainActor func titles(_ name: String) throws -> [String] { try menu(name).items.filter { !$0.isSeparatorItem }.map(\.title) }
            @MainActor func run(_ item: NSMenuItem?) { (item?.representedObject as? SidebarMenus.Handler)?.run() }
            // Yours asks before deleting; the others go at once.
            #expect(try titles("Mine") == ["Edit…", "Delete…"])
            #expect(try titles("Taobao") == ["Edit…", "Delete"] && titles("YouTube") == ["Edit…", "Delete"])
            #expect(try menu("YouTube").items.last.flatMap { $0.representedObject as? SidebarMenus.Handler }?.isDestructive == true)
            // Edit… opens the sheet, as a click does.
            run(try menu("YouTube").items.first)
            let sheet = try #require(settings.subviews.compactMap { $0 as? FormSheet }.last)
            #expect(sheet.leadingButtons.map(\.title) == ["Delete"])
            sheet.close()
            run(try menu("Taobao").items.last)
            #expect(SiteSearches.learned.isEmpty)
            run(try menu("YouTube").items.last)
            #expect(!SiteSearches.builtIns.contains { $0.id == "youtube" })
            run(try menu("Mine").items.last)
            #expect(SiteSearches.custom.count == 1)
            let confirm = try #require(settings.subviews.compactMap { $0 as? ConfirmSheet }.last)
            #expect(confirm.accessibilityLabel() == "Delete “Mine” from Site Search?")
        }
    }

    @Test func theSheetSwitchOnlyTurnsASiteOnOrOff() async throws {
        try await withStore {
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            let youtube = SiteSearch.builtIn[0]
            let sheet = SiteSearchSheet.show(.builtIn(youtube), in: host)
            let toggle = try #require(sheet.selfAndDescendants(of: Toggle.self).first)
            toggle.isOn = false
            sheet.revalidate()
            sheet.debugAnswer(true)
            // Switched off where it is, not copied into your sites.
            #expect(!SiteSearches.isOn(youtube.id))
            #expect(SiteSearches.custom.isEmpty)
            #expect(SiteSearchSheet.show(.builtIn(youtube), in: host).selfAndDescendants(of: Toggle.self).first?.isOn == false)
        }
    }

    /// Two sites with one shortcut, as a restored built-in and yours: yours still switches off (#1057).
    @Test func theSheetSwitchWorksWhileTwoSitesShareAShortcut() async throws {
        try await withStore {
            SiteSearches.delete(builtIn: "youtube")
            let mine = try #require(SiteSearches.save(CustomSiteSearch(name: "Mine", keyword: "yt", template: "https://127.0.0.1:9/?q=%s")))
            SiteSearches.restoreBuiltIns()
            #expect(SiteSearch.match("yt")?.name == "Mine")
            let sheet = SiteSearchSheet.show(.custom(mine), in: NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)))
            try #require(sheet.selfAndDescendants(of: Toggle.self).first).isOn = false
            sheet.revalidate()
            sheet.debugAnswer(true)
            #expect(SiteSearches.custom.map(\.isEnabled) == [false] && SiteSearches.custom.first?.keyword == "yt")
            #expect(SiteSearch.match("yt")?.name == "YouTube")
        }
    }

    @Test func aPastedResultsAddressBecomesTheSearchAddress() {
        #expect(SiteSearches.template(pasted: "https://www.youtube.com/results?search_query=zigzag") == "https://www.youtube.com/results?search_query=%s")
        #expect(SiteSearches.template(pasted: "https://mail.google.com/mail/u/0/#search/ZigZag") == "https://mail.google.com/mail/u/0/#search/%s")
        #expect(SiteSearches.template(pasted: "s.taobao.com/search?q=zigzag&tab=all") == "https://s.taobao.com/search?q=%s&tab=all")
        // The host is never taken for the words, and the first time after it is.
        #expect(SiteSearches.template(pasted: "https://zigzagbrowser.com/search?q=zigzag&oq=zigzag") == "https://zigzagbrowser.com/search?q=%s&oq=zigzag")
        // A template as before.
        #expect(SiteSearches.template(pasted: "https://example.com/?q={query}") == "https://example.com/?q=%s")
        // Any results page: the part sites use for search, or the step after /search/.
        #expect(SiteSearches.template(pasted: "https://example.com/search?lang=en&q=red+shoes") == "https://example.com/search?lang=en&q=%s")
        #expect(SiteSearches.template(pasted: "https://www.google.com/maps/search/coffee/@31.2,121.4,14z") == "https://www.google.com/maps/search/%s/@31.2,121.4,14z")
        #expect(SiteSearches.template(pasted: "https://shop.test/list?id=7&page=2") == nil)
        // The words the sheet showed are found first, where no usual name holds them.
        #expect(SiteSearches.template(pasted: "https://shop.test/find?term2=cats&x=1", hint: "cats") == "https://shop.test/find?term2=%s&x=1")
        let found = try? #require(SiteSearches.detect("https://www.youtube.com/results?search_query=cats"))
        #expect(found?.before == "www.youtube.com/results?search_query=" && found?.after == "")
    }

    @Test func editingABuiltInChangesItInPlace() async throws {
        try await withStore {
            let template = "https://www.youtube.com/results?search_query=%s&sp=EgIQAQ"
            #expect(SiteSearches.editBuiltIn("youtube", name: "YouTube Videos", keyword: "yt", template: template))
            #expect(SiteSearches.custom.isEmpty && SiteSearches.isOn("youtube") && SiteSearches.isEdited(builtIn: "youtube"))
            let site = try #require(SiteSearch.match("yt"))
            #expect(site.id == "youtube" && site.name == "YouTube Videos")
            #expect(site.url(for: "cats")?.absoluteString == "https://www.youtube.com/results?search_query=cats&sp=EgIQAQ")
            // Still listed where it was.
            #expect(SiteSearches.builtIns.first?.name == "YouTube Videos")
            // A new keyword takes the old short forms' place.
            #expect(SiteSearches.editBuiltIn("youtube", name: "YouTube", keyword: "tube", template: template))
            #expect(SiteSearch.match("yt") == nil && SiteSearch.match("tube")?.id == "youtube")
            // Reset: as it came.
            SiteSearches.resetBuiltIn("youtube")
            #expect(!SiteSearches.isEdited(builtIn: "youtube"))
            #expect(SiteSearch.match("yt")?.template == SiteSearch.builtIn[0].template)
            // Saved as it came, nothing is kept.
            #expect(SiteSearches.editBuiltIn("youtube", name: "YouTube", keyword: "yt", template: SiteSearch.builtIn[0].template))
            #expect(SiteSearches.defaults.data(forKey: SiteSearches.builtInKey) == nil)
        }
    }

    @Test func deletingABuiltInAndRestoringThem() async throws {
        try await withStore {
            SiteSearches.delete(builtIn: "youtube")
            #expect(SiteSearch.match("yt") == nil && !SiteSearches.builtIns.contains { $0.id == "youtube" })
            let settings = SettingsView(pane: .search)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            #expect(settings.debugSiteSearchRows.contains("\(SiteSearch.builtIn.count - 1) sites from Zigzag"))
            #expect(settings.debugSiteSearchRows.last == "Restore Zigzag’s sites")
            #expect(settings.debugSiteSearchRestoreDetail == "1 deleted")
            #expect(SiteSearches.editBuiltIn("github", name: "GitHub Code", keyword: "gh", template: "https://github.com/search?q=%s&type=code"))
            #expect(settings.debugSiteSearchRestoreDetail == "1 deleted, 1 changed")
            SiteSearches.restoreBuiltIns()
            #expect(SiteSearch.match("yt")?.name == "YouTube" && SiteSearch.match("gh")?.name == "GitHub")
            #expect(settings.debugSiteSearchRows.last == "\(SiteSearch.builtIn.count) sites from Zigzag")
            #expect(SiteSearches.editBuiltIn("github", name: "GitHub Code", keyword: "gh", template: "https://github.com/search?q=%s&type=code"))
            #expect(settings.debugSiteSearchRestoreDetail == "1 changed")
            SiteSearches.restoreBuiltIns()
            // Deleted, its site is still never learned.
            SiteSearches.delete(builtIn: "youtube")
            #expect(SiteSearches.knows("youtube.com"))
        }
    }

    @Test func deletedBuiltInsSavedByBeta9StayDeleted() async throws {
        try await withStore {
            SiteSearches.defaults.set(Data(#"{"hidden":["youtube"],"edits":{}}"#.utf8), forKey: SiteSearches.builtInKey)
            #expect(SiteSearches.builtInChanges.deleted == ["youtube"] && SiteSearch.match("yt") == nil)
            SiteSearches.delete(builtIn: "github")
            let saved = try #require(SiteSearches.defaults.data(forKey: SiteSearches.builtInKey))
            #expect(String(decoding: saved, as: UTF8.self).contains(#""hidden":["youtube","github"]"#))
        }
    }

    @Test func editingALearnedSiteChangesItInPlace() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s"))
            #expect(SiteSearches.editLearned("taobao.com", name: "淘宝", keyword: "tb", template: "https://s.taobao.com/search?q=%s&sort=sale-desc", isEnabled: true))
            let learned = try #require(SiteSearches.learned.first)
            #expect(SiteSearches.custom.isEmpty && learned.name == "淘宝" && learned.keyword == "tb")
            #expect(SiteSearch.match("tb")?.url(for: "x")?.absoluteString == "https://s.taobao.com/search?q=x&sort=sale-desc")
            // Searching there again keeps your changes.
            #expect(SiteSearches.learn(domain: "taobao.com", name: "Taobao", template: "https://s.taobao.com/search?q=%s", at: Date().addingTimeInterval(3 * 24 * 60 * 60)))
            #expect(SiteSearches.learned.first?.name == "淘宝" && SiteSearches.learned.first?.keyword == "tb")
            // Capitals in a shortcut are shown as typed and match any case.
            #expect(SiteSearches.editLearned("taobao.com", name: "淘宝", keyword: "TB", template: "https://s.taobao.com/search?q=%s", isEnabled: true))
            #expect(SiteSearches.learned.first?.keyword == "TB")
            #expect(SiteSearch.exact("tb")?.isLearned == true && SiteSearch.match("TB")?.isLearned == true)
            // A shortcut another site has is refused.
            #expect(!SiteSearches.editLearned("taobao.com", name: "淘宝", keyword: "yt", template: "https://s.taobao.com/search?q=%s", isEnabled: true))
        }
    }

    /// A site's address can hold the example's words before its search term (#710).
    @Test func editingKeepsTheSearchTermWhereItWas() async throws {
        try await withStore {
            let words = SiteSearchSheet.exampleWords
            for template in ["https://example.com/\(words)/search?q=%s", "https://example.com/\(words)?q=%s&tag=\(words)",
                             "https://example.com/find/%s/\(words)", "https://example.com/#\(words)/%s"] {
                let shown = template.replacingOccurrences(of: "%s", with: words)
                #expect(SiteSearches.detect(shown, editing: template, shownWith: words)?.template == template, "\(template)")
                // Changed after the term, or before it.
                #expect(SiteSearches.detect(shown + "&sort=new", editing: template, shownWith: words)?.template == template + "&sort=new", "\(template)")
                #expect(SiteSearches.detect(shown.replacingOccurrences(of: "example.com", with: "www.example.com"), editing: template, shownWith: words)?.template
                        == template.replacingOccurrences(of: "example.com", with: "www.example.com"), "\(template)")
            }
            // The words no longer where they were: found as in a pasted address.
            #expect(SiteSearches.detect("https://example.com/list?tag=\(words)&page=2", editing: "https://example.com/search?q=%s", shownWith: words)?.template
                    == "https://example.com/list?tag=%s&page=2")
            #expect(SiteSearches.detect("https://example.com/find?q={query}", editing: "https://example.com/search?q=%s", shownWith: words)?.template
                    == "https://example.com/find?q=%s")

            // In the sheet: only the name changed, the address stays.
            let template = "https://example.com/\(words)/search?q=%s"
            let mine = try #require(SiteSearches.save(CustomSiteSearch(name: "Mine", keyword: "mi", template: template)))
            let sheet = SiteSearchSheet.show(.custom(mine), in: NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)))
            let name = try #require(sheet.selfAndDescendants(of: FilledField.self).first { $0.stringValue == "Mine" })
            name.stringValue = "Renamed"
            sheet.revalidate()
            sheet.debugAnswer(true)
            #expect(SiteSearches.custom.map(\.name) == ["Renamed"] && SiteSearches.custom.first?.template == template)
        }
    }

    /// A learned site on a one-letter domain keeps its keyword through an edit (#710).
    @Test func aKeywordLeftAsItWasIsNeverTooShort() async throws {
        try await withStore {
            #expect(SiteSearches.learn(domain: "q.com", name: "Q", template: "https://q.com/search?q=%s"))
            #expect(SiteSearches.learned.first?.keyword == "q")
            #expect(SiteSearches.problem(name: "Q Search", keyword: "q", template: "https://q.com/search?q=%s", replacing: .learned("q.com")) == nil)
            #expect(SiteSearches.editLearned("q.com", name: "Q Search", keyword: "q", template: "https://q.com/find?q=%s", isEnabled: true))
            let learned = try #require(SiteSearches.learned.first)
            #expect(learned.name == "Q Search" && learned.keyword == "q" && learned.template == "https://q.com/find?q=%s")
            #expect(SiteSearch.match("q.com")?.isLearned == true)
            // Any other one-letter keyword is still refused, for it and for a new site.
            #expect(SiteSearches.problem(name: "Q", keyword: "z", template: "https://q.com/search?q=%s", replacing: .learned("q.com")) == .keywordTooShort)
            #expect(!SiteSearches.editLearned("q.com", name: "Q", keyword: "z", template: "https://q.com/search?q=%s", isEnabled: true))
            #expect(SiteSearches.problem(name: "Q", keyword: "q", template: "https://127.0.0.1:9/?q=%s") == .keywordTooShort)

            // In the sheet: its name changed, Save works.
            let sheet = SiteSearchSheet.show(.learned(learned), in: NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)))
            let name = try #require(sheet.selfAndDescendants(of: FilledField.self).first { $0.stringValue == "Q Search" })
            name.stringValue = "Q"
            sheet.revalidate()
            sheet.debugAnswer(true)
            #expect(SiteSearches.learned.first?.name == "Q")
        }
    }

    /// Apple Developer is known by its two-word name: it can be edited without giving it a shortcut (#1057).
    @Test func aBuiltInWithATwoWordNameCanBeEdited() async throws {
        try await withStore {
            let apple = try #require(SiteSearches.builtIns.first { $0.id == "apple developer" })
            let sheet = SiteSearchSheet.show(.builtIn(apple), in: NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)))
            let name = try #require(sheet.selfAndDescendants(of: FilledField.self).first { $0.stringValue == "Apple Developer" })
            name.stringValue = "Apple Docs"
            sheet.revalidate()
            sheet.debugAnswer(true)
            #expect(SiteSearch.match("apple developer")?.name == "Apple Docs" && SiteSearch.match("developer.apple.com")?.name == "Apple Docs")
            // Any other shortcut with a space is still refused, for it and for a new site.
            #expect(SiteSearches.problem(name: "Apple", keyword: "apple docs", template: apple.template, replacing: .builtIn(apple.id)) == .spaceInKeyword)
            #expect(SiteSearches.problem(name: "Mine", keyword: "apple developer", template: "https://127.0.0.1:9/?q=%s") == .spaceInKeyword)
        }
    }

    /// The address field's placeholder searches for the example's words, in your language (#792).
    @Test func theAddressPlaceholderUsesTheExampleWords() {
        let placeholder = AddressField().field.placeholder
        #expect(placeholder == "https://www.youtube.com/results?search_query=\(SiteSearchSheet.exampleWords)")
    }

    /// The two steps under the address field start their words on one line: their numbers are as wide as each other.
    @Test func theStepsNumbersAreOneWidth() throws {
        let guide = try #require(AddressField().subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("1.") })
        let font = try #require(guide.font)
        func width(_ number: String) -> CGFloat { (number as NSString).size(withAttributes: [.font: font]).width }
        #expect(width("1. ") == width("2. "))
    }

    /// Searching a learned site again changes nothing sync carries (#710).
    @Test func usingALearnedSiteWritesNothingSynced() async throws {
        try await withStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), day: TimeInterval = 24 * 60 * 60
            for i in 0..<SiteSearches.learnedLimit {
                #expect(SiteSearches.learn(domain: "site\(i).com", name: "", template: "https://site\(i).com/?q=%s", at: start.addingTimeInterval(Double(i) * 60)))
            }
            let synced = try #require(SiteSearches.defaults.data(forKey: SiteSearches.learnedKey))
            // On the site and with Tab, days apart.
            #expect(SiteSearches.learn(domain: "site0.com", name: "", template: "https://site0.com/?q=%s", at: start.addingTimeInterval(2 * day)))
            SiteSearches.searched(try #require(SiteSearches.learned.first { $0.domain == "site1.com" }).site, at: start.addingTimeInterval(4 * day))
            SiteSearches.searched(try #require(SiteSearches.learned.first { $0.domain == "site0.com" }).site, at: start.addingTimeInterval(6 * day))
            #expect(SiteSearches.defaults.data(forKey: SiteSearches.learnedKey) == synced)
            #expect(!SyncPreferences.owner(SiteSearches.learnedDatesKey).carried)
            // Still the most recently searched first, and the last to go.
            #expect(SiteSearches.learned.prefix(2).map(\.domain) == ["site0.com", "site1.com"])
            #expect(SiteSearches.learned.first?.searched == start.addingTimeInterval(6 * day))
            #expect(SiteSearches.learn(domain: "new.com", name: "", template: "https://new.com/?q=%s", at: start.addingTimeInterval(7 * day)))
            let domains = SiteSearches.learned.map(\.domain)
            #expect(domains.prefix(3) == ["new.com", "site0.com", "site1.com"] && domains.count == SiteSearches.learnedLimit && !domains.contains("site2.com"))
            // A list that arrives from another Mac keeps this Mac's dates for the sites still in it.
            SiteSearches.defaults.set(synced, forKey: SiteSearches.learnedKey)
            #expect(SiteSearches.learned.prefix(2).map(\.domain) == ["site0.com", "site1.com"])
            // A site forgotten and learned again starts from its new date.
            SiteSearches.removeLearned("site0.com")
            #expect(SiteSearches.learn(domain: "site0.com", name: "", template: "https://site0.com/?q=%s", at: start.addingTimeInterval(5 * day)))
            #expect(SiteSearches.learned.first { $0.domain == "site0.com" }?.searched == start.addingTimeInterval(5 * day))
        }
    }

    // MARK: - Pages

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private final class Recorder: NSObject, WKScriptMessageHandler {
        var bodies: [Any] = []
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { bodies.append(message.body) }
    }

    private func page(_ html: String, watched: Recorder? = nil) async -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        if let watched {
            configuration.userContentController.addUserScript(SiteSearchLearning.script)
            configuration.userContentController.add(watched, contentWorld: .defaultClient, name: SiteSearchLearning.messageName)
        }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://forms.test/"))
        }
        return webView
    }
}
