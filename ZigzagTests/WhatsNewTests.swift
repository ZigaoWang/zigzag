import AppKit
import Testing
@testable import Zigzag

/// The notes the app shows after an update, read from the same file the release uses.
@MainActor
struct WhatsNewTests {
    @Test func parsesThisVersionOnly() {
        let log = """
        # Changelog

        ## [1.1.0] - 2026-11-01

        ### New
        - One
        - Two

        ### Fixed
        - Three

        ## [1.0.0] - 2026-10-01

        ### New
        - Old
        """
        let release = WhatsNew.parse(log, version: "1.1.0")
        #expect(release.sections.map(\.title) == ["New", "Fixed"])
        #expect(release.sections.map { $0.items.map(\.text) } == [["One", "Two"], ["Three"]])
        #expect(release.date == ISO8601DateFormatter().date(from: "2026-11-01T00:00:00Z"))
        #expect(WhatsNew.parse(log, version: "1.0.0").sections.map { $0.items.map(\.text) } == [["Old"]])
        // A version with no notes shows none, rather than another version's.
        #expect(WhatsNew.parse(log, version: "1.1").sections.isEmpty)
        #expect(WhatsNew.parse(log, version: "2.0.0") == WhatsNew.Release())
    }

    /// A point that runs on over more lines is one point; one indented under another is nested in it.
    @Test func continuationAndNestedPoints() {
        let log = """
        ## [1.2.0] - 2026-11-02

        ### Fixed
        - A long point
          that runs on. ([#4](https://github.com/o/r/issues/4))
          - A detail under it.
        * Another point.

        - After a blank line.
        """
        let items = WhatsNew.parse(log, version: "1.2.0").sections.first?.items ?? []
        #expect(items.map(\.text) == ["A long point that runs on.", "A detail under it.", "Another point.", "After a blank line."])
        #expect(items.map(\.nested) == [false, true, false, false])
        #expect(items.first?.issues.map(\.number) == [4])
    }

    /// A beta reads the notes of the version it leads up to.
    @Test func betaReadsItsPlannedVersion() {
        #expect(WhatsNew.notesVersion == WhatsNew.version.components(separatedBy: "-").first)
        let log = "## [0.8.0] - 2026-12-01\n\n### New\n- Planned\n"
        #expect(WhatsNew.parse(log, version: "0.8.0").sections.first?.items.first?.text == "Planned")
        #expect(WhatsNew.parse(log, version: "0.8.0-beta.1").sections.isEmpty)
    }

    /// Every build carries notes for its own version: a release without them can't go out.
    @Test func iconLinksAreReadFromAPage() {
        let html = #"<head><link rel="icon" type="image/png" href="https://cdn.x.com/f.png" sizes="96x96"/><link rel="stylesheet" href="a.css"><LINK REL='apple-touch-icon' HREF='/t.png'></head>"#
        let links = FaviconStore.iconLinks(in: html)
        #expect(links.count == 2)
        #expect(links.first?["href"] == "https://cdn.x.com/f.png" && links.first?["sizes"] == "96x96")
        #expect(links.last?["rel"] == "apple-touch-icon")
    }

    @Test func customSearchNeedsAPlaceForTheWords() {
        #expect(SearchEngine.isValidTemplate("https://example.com/search?q=%s"))
        #expect(!SearchEngine.isValidTemplate("https://example.com/search"))
        #expect(!SearchEngine.isValidTemplate("javascript:alert(%s)"))
    }

    @Test func unknownSearchEngineKeepsTheLibrary() throws {
        let engine = try JSONDecoder().decode([SearchEngine].self, from: Data(#"["notanengine","kagi"]"#.utf8))
        #expect(engine == [.google, .kagi])
    }

    /// Issue references at a point's end become its issues; links in its words, credits among them, stay.
    @Test func issuesAndLinks() {
        let one = WhatsNew.item("Spaces can have an icon. ([#1](https://x/issues/1), [#7](https://x/pull/7))")
        #expect(one.text == "Spaces can have an icon.")
        #expect(one.issues == [WhatsNew.Issue(number: 1, url: URL(string: "https://x/issues/1")!), WhatsNew.Issue(number: 7, url: URL(string: "https://x/pull/7")!)])
        let credit = WhatsNew.item("Faster. Thanks to [zemu](https://github.com/ze-mu-zhou) for measuring it. ([#29](https://x/29))")
        #expect(credit.text == "Faster. Thanks to [zemu](https://github.com/ze-mu-zhou) for measuring it.")
        #expect(credit.issues.map(\.number) == [29])
        // A link whose address has parentheses, and a reference mid-sentence, are words, not issues.
        let wiki = WhatsNew.item("See [Foo](https://en.wikipedia.org/wiki/Foo_(bar)) and ([#3](https://x/3)) here.")
        #expect(wiki.issues.isEmpty && wiki.text.hasSuffix("here."))
        #expect(WhatsNew.item("No references.").issues.isEmpty)
    }

    /// The sheet draws the Markdown: links clickable in the words, issues as "#n" links, no stray syntax.
    @Test func drawsInlineMarkdown() {
        let item = WhatsNew.item("**Bold** and `code` see [Foo](https://en.wikipedia.org/wiki/Foo_(bar)). Thanks to [zemu](https://github.com/ze-mu-zhou). ([#1](https://x/1), [#2](https://x/2))")
        let text = WhatsNew.attributed(item, accent: .systemBlue)
        #expect(text.string == "Bold and code see Foo. Thanks to zemu. #1, #2")
        var links: [URL] = []
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let url = value as? URL { links.append(url) }
        }
        #expect(links.map(\.absoluteString) == ["https://en.wikipedia.org/wiki/Foo_(bar)", "https://github.com/ze-mu-zhou", "https://x/1", "https://x/2"])
        let bold = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(bold.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true)
        // Only web links are links.
        let local = WhatsNew.attributed(WhatsNew.item("[x](file:///etc/hosts) [y](javascript:alert(1))"), accent: .systemBlue)
        #expect(local.attribute(.link, at: 0, effectiveRange: nil) == nil)
    }

    /// Straight quotes in the notes are drawn curly, as the app's own words are: after a link, a digit or a letter,
    /// and around words, but never in code.
    @Test func quotesAreCurly() {
        func drawn(_ text: String) -> String { WhatsNew.attributed(WhatsNew.item(text), accent: .systemBlue).string }
        #expect(drawn("A page's menu, macOS 26's bar and [zemu](https://github.com/ze-mu-zhou)'s fix") == "A page’s menu, macOS 26’s bar and zemu’s fix")
        #expect(drawn("'Space Name' and **'Work'** ('Home')") == "‘Space Name’ and ‘Work’ (‘Home’)")
        #expect(drawn("`it's` isn't") == "it's isn’t")
        #expect(drawn("the Mini’s toolbar") == "the Mini’s toolbar")
    }

    /// The notes after an update: owed from the first launch of a new version until they've been on screen, and
    /// never on a fresh install.
    @Test func offerIsOwedUntilShown() throws {
        let suite = "zigzag-whatsnew-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        // A fresh install: quiet.
        WhatsNew.noteLaunch(defaults: defaults, version: "0.7.7")
        #expect(!WhatsNew.isPending(defaults: defaults, version: "0.7.7"))
        // Updated from 0.7.6: owed, even after the backup records 0.7.7 as run, as it does at every new build.
        defaults.set("0.7.6", forKey: "LastRunVersion")
        WhatsNew.noteLaunch(defaults: defaults, version: "0.7.7")
        UpdateBackup.backUpIfUpdated(build: "72", version: "0.7.7", defaults: defaults, root: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        #expect(defaults.string(forKey: "LastRunVersion") == "0.7.7")
        #expect(WhatsNew.isPending(defaults: defaults, version: "0.7.7"))
        // No browser window came up that launch: the next one still owes it.
        WhatsNew.noteLaunch(defaults: defaults, version: "0.7.7")
        #expect(WhatsNew.isPending(defaults: defaults, version: "0.7.7"))
        // Shown once: done, and the launch after stays quiet.
        WhatsNew.markOffered(defaults: defaults)
        WhatsNew.noteLaunch(defaults: defaults, version: "0.7.7")
        #expect(!WhatsNew.isPending(defaults: defaults, version: "0.7.7"))
        // A Mac that ran Zigzag before the version was remembered.
        defaults.removeObject(forKey: "LastRunVersion")
        defaults.set(3, forKey: "LaunchCount")
        WhatsNew.noteLaunch(defaults: defaults, version: "0.8.0-beta.1")
        #expect(WhatsNew.isPending(defaults: defaults, version: "0.8.0-beta.1"))
        // Owed for one version only: the next one owes its own.
        #expect(!WhatsNew.isPending(defaults: defaults, version: "0.8.0"))
    }

    @Test func shippedNotesAreThere() {
        #expect(!WhatsNew.sections.isEmpty)
    }

    /// Every shipped language reads its own notes; English, and a language Zigzag doesn't ship, read CHANGELOG.md alone.
    @Test func everyLanguageReadsItsOwnChangelog() {
        #expect(WhatsNew.notesFile(for: "zh-Hans") == "CHANGELOG.zh-Hans")
        #expect(WhatsNew.notesFile(for: "zh-Hans-CN") == "CHANGELOG.zh-Hans")
        #expect(WhatsNew.notesFile(for: "zh-Hant") == "CHANGELOG.zh-Hant")
        #expect(WhatsNew.notesFile(for: "zh-Hant-HK") == "CHANGELOG.zh-Hant")
        #expect(WhatsNew.notesFile(for: "pt-BR") == "CHANGELOG.pt-BR")
        #expect(WhatsNew.notesFile(for: "en") == nil)
        #expect(WhatsNew.notesFile(for: "en-GB") == nil)
        #expect(WhatsNew.notesFile(for: "sv") == nil)
        for language in Self.languages {
            let file = WhatsNew.notesFile(for: language)
            #expect(file == "CHANGELOG.\(language)")
            #expect(Bundle.main.url(forResource: file, withExtension: "md") != nil, "\(language)'s notes aren't in the app")
        }
    }

    /// A version with no notes in the language shows the English ones, under the app's headings in that language,
    /// and the changelog's own headings are the ones What's New knows.
    @Test(arguments: [
        ("ja", "新機能", "修正"), ("de", "Neu", "Behoben"), ("es", "Nuevo", "Correcciones"), ("fr", "Nouveautés", "Corrections"),
        ("it", "Novità", "Correzioni"), ("ko", "새로운 기능", "수정 사항"), ("nl", "Nieuw", "Opgelost"), ("pl", "Nowe", "Naprawiono"),
        ("pt-BR", "Novo", "Corrigido"), ("ru", "Новое", "Исправлено"), ("tr", "Yeni Özellikler", "Düzeltmeler"),
    ]) func aVersionNotTranslatedReadsTheEnglishNotes(_ language: String, _ new: String, _ fixed: String) throws {
        #expect(WhatsNew.notesFile(for: "\(language)-XX") == "CHANGELOG.\(language)")
        let english = """
        ## [1.1.0] - 2026-11-01

        ### New
        - One

        ### Fixed
        - Two
        """
        let older = """
        ## [1.0.0] - 2026-10-01

        ### \(new)
        - Alt
        """
        let notes = WhatsNew.pick(english: english, localized: older, version: "1.1.0", requireCompleteTranslation: true)
        #expect(notes == WhatsNew.parse(english, version: "1.1.0"))
        #expect(notes.sections.map { $0.items.map(\.text) } == [["One"], ["Two"]])
        let translated = english.replacingOccurrences(of: "### New", with: "### \(new)")
            .replacingOccurrences(of: "### Fixed", with: "### \(fixed)")
        #expect(WhatsNew.pick(english: english, localized: translated, version: "1.1.0", requireCompleteTranslation: true)
                == WhatsNew.parse(translated, version: "1.1.0"))
        let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
        #expect(bundle.localizedString(forKey: "New", value: nil, table: nil) == new)
        #expect(bundle.localizedString(forKey: "Fixed", value: nil, table: nil) == fixed)
        #expect(WhatsNew.sectionKind(new) == "New" && WhatsNew.sectionKind(fixed) == "Fixed")
    }

    private static let betaNotes = Data("""
    {"version": "1.1.0-beta.3", "languages": {
      "en": {"title": "New in beta 3", "sections": [{"title": "Fixed", "items": ["One. ([#1](https://github.com/o/r/issues/1))"]}]},
      "de": {"title": "Neu in Beta 3", "sections": [{"title": "Behoben", "items": ["Eins. ([#1](https://github.com/o/r/issues/1))"]}]},
      "ja": {"title": "ベータ3の新機能", "sections": []}}}
    """.utf8)

    /// A beta's new points, in the app's language when the full notes are.
    @Test func aBetaStartsWithWhatsNewSinceTheLast() throws {
        func since(_ file: String?, translated: Bool) -> WhatsNew.SinceBeta? {
            WhatsNew.sinceBeta(in: Self.betaNotes, version: "1.1.0-beta.3", notesFile: file, translated: translated)
        }
        let english = try #require(since(nil, translated: false))
        #expect(english.title == "New in beta 3")
        #expect(english.sections == [WhatsNew.Section(title: "Fixed", items: [WhatsNew.item("One. ([#1](https://github.com/o/r/issues/1))")])])
        #expect(english.sections[0].items[0].issues.map(\.number) == [1])
        let german = try #require(since("CHANGELOG.de", translated: true))
        #expect(german.title == "Neu in Beta 3")
        #expect(german.sections.map(\.title) == ["Behoben"] && german.sections[0].items[0].text == "Eins.")
        // The full notes fell back to English, so the points do too.
        let fallback = try #require(since("CHANGELOG.de", translated: false))
        #expect(fallback.title == "Neu in Beta 3" && fallback.sections == english.sections)
        // Nothing new in that language's notes.
        #expect(since("CHANGELOG.ja", translated: true) == nil)
    }

    /// A stable version, a first beta, and a file that's missing, empty, broken or for another beta: no new points.
    @Test func withoutNewPointsTheNotesStandAlone() {
        func since(_ data: Data?, _ version: String) -> WhatsNew.SinceBeta? {
            WhatsNew.sinceBeta(in: data, version: version, notesFile: nil, translated: false)
        }
        for version in ["1.1.0", "1.1.0-beta.1", "1.1.0-beta.4"] { #expect(since(Self.betaNotes, version) == nil) }
        for data in [nil, Data(), Data("{}".utf8), Data("{\"version\": \"1.1.0-beta.3\"".utf8)] { #expect(since(data, "1.1.0-beta.3") == nil) }
        // What every build but a beta release carries.
        let shipped = Bundle.main.url(forResource: "BetaNotes", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        #expect(shipped == Data("{}\n".utf8))
        #expect(WhatsNew.sinceBeta == nil)
    }

    /// The new points come first under their own name, then the version's number and all its notes; without them the
    /// sheet has neither name.
    @Test func theSheetShowsTheNewPointsFirst() throws {
        let since = try #require(WhatsNew.sinceBeta(in: Self.betaNotes, version: "1.1.0-beta.3", notesFile: nil, translated: false))
        let number = WhatsNew.notesVersion
        let all = WhatsNew.sections.map { WhatsNew.heading($0.title) }
        #expect(try headings(since) == ["New in beta 3", WhatsNew.heading("Fixed"), number] + all)
        #expect(try headings(nil) == all)
    }

    /// Without Latin letters on the keyboard (Russian, Greek, Hebrew), ⌘C, ⌘Q and ⌘W still do what they do.
    @Test func theSheetsKeysWorkOnALayoutWithoutLatinLetters() throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { WhatsNewSheet.makeRoom(in: controller.window); done() }
        WhatsNewSheet.present(in: controller, sinceBeta: nil)
        let window = try #require(controller.window)
        let sheet = try #require(window.contentView?.subviews.compactMap { $0 as? WhatsNewSheet }.first)
        window.makeFirstResponder(try #require(sheet.selfAndDescendants(of: NSTextView.self).first))
        for (code, typed) in [(8, "с"), (12, "й"), (12, ";"), (12, "/")] as [(UInt16, String)] {
            let event = try NSEvent.key(code, .command, typed: typed, in: window)
            #expect(sheet.handle(event) === event, "⌘\(typed)")
        }
        let monitors = EventMonitors.counts["WhatsNew", default: 0], close = try NSEvent.key(13, .command, typed: "ц", in: window)
        #expect(sheet.handle(close) == nil)
        #expect(EventMonitors.counts["WhatsNew", default: 0] == monitors - 1, "⌘Ц didn't close it")
    }

    /// With Full Keyboard Access, Tab goes round the sheet's two buttons, and Return and Space press the one it's on;
    /// with neither reached, Return still closes the sheet.
    @Test func tabGoesRoundTheSheetsButtons() throws {
        let access = InteractiveView.debugKeyboardAccess
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = access }
        let (controller, done) = BookmarkStoreTests.window()
        defer { WhatsNewSheet.makeRoom(in: controller.window); done() }
        WhatsNewSheet.present(in: controller, sinceBeta: nil)
        let window = try #require(controller.window)
        window.contentView?.layoutSubtreeIfNeeded()
        let sheet = try #require(window.contentView?.subviews.compactMap { $0 as? WhatsNewSheet }.first)
        let tab = try NSEvent.key(48, [], typed: "\t", in: window)
        var reached: [NSResponder?] = []
        for _ in 0..<3 {
            #expect(sheet.handle(tab) == nil)
            reached.append(window.firstResponder)
        }
        #expect(reached[0] is PillButton && reached[1] is PillButton && reached[0] !== reached[1] && reached[2] === reached[0])
        for (code, typed) in [(36, "\r"), (49, " ")] as [(UInt16, String)] {
            let press = try NSEvent.key(code, [], typed: typed, in: window)
            #expect(sheet.handle(press) === press, "\(code) goes to the button")
        }
        window.makeFirstResponder(nil)
        let monitors = EventMonitors.counts["WhatsNew", default: 0], enter = try NSEvent.key(36, [], typed: "\r", in: window)
        #expect(sheet.handle(enter) == nil)
        #expect(EventMonitors.counts["WhatsNew", default: 0] == monitors - 1, "Return didn't close it")
    }

    /// The sheet's headings from the top down.
    private func headings(_ since: WhatsNew.SinceBeta?) throws -> [String] {
        let (controller, done) = BookmarkStoreTests.window()
        defer { WhatsNewSheet.makeRoom(in: controller.window); done() }
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        WhatsNewSheet.present(in: controller, sinceBeta: since)
        let content = try #require(controller.window?.contentView)
        content.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let sheet = try #require(content.subviews.first { $0 is WhatsNewSheet })
        let notes = try #require(all(sheet).compactMap { $0 as? NSScrollView }.first?.documentView)
        let labels = notes.subviews.compactMap { $0 as? Label }.sorted { $0.frame.minY < $1.frame.minY }
        for (upper, lower) in zip(labels, labels.dropFirst()) { #expect(upper.frame.maxY <= lower.frame.minY) }
        return labels.map(\.stringValue)
    }

    /// The app icon's art, not its clear margin, sits as far down as it is in: on What's New's padding, and in the
    /// update note where the other cards at the top of the page have their picture.
    @Test func theAppIconsArtKeepsTheMargins() throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { WhatsNewSheet.makeRoom(in: controller.window); WhatsNewOffer.close(in: controller); done() }
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        let content = try #require(controller.window?.contentView)
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        /// The first picture's art in `view`, in `panel`'s coordinates.
        func art(in view: NSView, on panel: NSView) throws -> NSRect {
            let picture = try #require(all(view).compactMap { $0 as? NSImageView }.first)
            let ink = ConfirmSheet.inkShare(of: try #require(picture.image)), frame = panel.convert(picture.bounds, from: picture)
            return NSRect(x: frame.minX + ink.minX * frame.width, y: frame.minY + ink.minY * frame.height,
                          width: ink.width * frame.width, height: ink.height * frame.height)
        }
        WhatsNewOffer.show(in: controller)
        content.layoutSubtreeIfNeeded()
        let note = try #require(all(content).first { $0 is WhatsNewOffer })
        let header = try #require(all(note).first { $0 is DialogHeader })
        let noteArt = try art(in: header, on: header)
        #expect(abs(noteArt.minX) < 0.5 && abs(noteArt.midY - header.bounds.midY) < 0.75, "\(noteArt) in \(header.bounds)")
        #expect(abs(noteArt.height - Tokens.Dialog.iconSide) < 0.5, "\(noteArt)")
        WhatsNewSheet.present(in: controller)
        content.layoutSubtreeIfNeeded()
        let sheet = try #require(content.subviews.first { $0 is WhatsNewSheet })
        let panel = try #require(sheet.subviews.first)
        let sheetArt = try art(in: panel, on: panel)
        #expect(abs(sheetArt.minX - Tokens.Space.x6) < 1 && abs(sheetArt.minY - sheetArt.minX) < 0.5, "\(sheetArt)")
    }

    /// The translated notes when they have the version, the English ones when they don't.
    @Test func translatedNotesFallBackToEnglish() {
        let english = """
        ## [1.1.0] - 2026-11-01

        ### New
        - One. ([#1](https://github.com/o/r/issues/1))

        ## [1.0.0] - 2026-10-01

        ### Fixed
        - Old
        """
        let chinese = """
        <!-- Each release adds its section here too. -->
        # 更新日志

        ## [1.1.0] - 2026-11-01

        ### 新功能
        - 一。([#1](https://github.com/o/r/issues/1))
        """
        let translated = WhatsNew.pick(english: english, localized: chinese, version: "1.1.0")
        #expect(translated.sections.map(\.title) == ["新功能"])
        #expect(translated.sections.first?.items.first?.text == "一。")
        #expect(translated.sections.first?.items.first?.issues.map(\.number) == [1])
        #expect(translated.date == ISO8601DateFormatter().date(from: "2026-11-01T00:00:00Z"))
        // A version not translated yet: its English notes.
        #expect(WhatsNew.pick(english: english, localized: chinese, version: "1.0.0").sections.map { $0.items.map(\.text) } == [["Old"]])
        // No translation at all, as in English.
        #expect(WhatsNew.pick(english: english, localized: nil, version: "1.1.0") == WhatsNew.parse(english, version: "1.1.0"))
        #expect(WhatsNew.pick(english: english, localized: chinese, version: "2.0.0").sections.isEmpty)
    }

    @Test func incompleteTraditionalChineseNotesFallBackToEnglish() {
        let english = """
        ## [1.1.0] - 2026-11-01

        ### New
        - One
        - Two

        ### Fixed
        - Three
        """
        let traditional = """
        ## [1.1.0] - 2026-11-01

        ### 新功能
        - 一
        - 二

        ### 修正
        - 三
        """
        let source = WhatsNew.parse(english, version: "1.1.0")
        let incomplete = traditional.replacingOccurrences(of: "\n- 二", with: "")
        let missingVersion = traditional.replacingOccurrences(of: "[1.1.0]", with: "[1.0.0]")
        for notes in [nil, missingVersion, incomplete] {
            #expect(WhatsNew.pick(english: english, localized: notes, version: "1.1.0", requireCompleteTranslation: true) == source)
        }
        #expect(WhatsNew.pick(english: english, localized: traditional, version: "1.1.0", requireCompleteTranslation: true)
                == WhatsNew.parse(traditional, version: "1.1.0"))
    }

    /// New and Fixed are shown in the app's language from either changelog; other headings as written.
    @Test func sectionHeadingsAreTheApps() {
        let new = String(localized: "New", comment: "Heading in What’s New: the new things in this version.")
        let fixed = String(localized: "Fixed", comment: "Heading in What’s New: what this version fixes.")
        #expect(WhatsNew.heading("New") == new && WhatsNew.heading("新功能") == new)
        #expect(WhatsNew.heading("Fixed") == fixed && WhatsNew.heading("修复") == fixed && WhatsNew.heading("修正") == fixed)
        #expect(WhatsNew.heading("Security") == "Security")
    }

    nonisolated private static let languages = ["de", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "zh-Hans", "zh-Hant"]

    /// Each shipped language's notes match the English in every version they have: the day, the sections, and each
    /// point's issues.
    @Test(arguments: Self.languages) func shippedNotesMatchTheEnglish(_ language: String) throws {
        func text(_ name: String) throws -> String {
            let url = try #require(Bundle.main.url(forResource: name, withExtension: "md"))
            return try String(contentsOf: url, encoding: .utf8)
        }
        let english = try text("CHANGELOG"), translated = try text("CHANGELOG.\(language)")
        let versions = translated.components(separatedBy: .newlines).compactMap { line -> String? in
            guard line.hasPrefix("## ["), let end = line.firstIndex(of: "]") else { return nil }
            return String(line[line.index(line.startIndex, offsetBy: 4)..<end])
        }.filter { $0 != "Unreleased" }
        #expect(versions.count >= (language.hasPrefix("zh") ? 6 : 1))
        for version in versions {
            let en = WhatsNew.parse(english, version: version), notes = WhatsNew.parse(translated, version: version)
            #expect(!en.sections.isEmpty, "\(version) isn't in CHANGELOG.md")
            #expect(notes.date == en.date, "\(language) \(version) has another day")
            #expect(notes.sections.map { WhatsNew.sectionKind($0.title) } == en.sections.map(\.title),
                    "\(language) \(version) has other sections")
            #expect(notes.sections.map { $0.items.map { $0.issues.map(\.number) } } == en.sections.map { $0.items.map { $0.issues.map(\.number) } },
                    "\(language) \(version) has other points or issues")
        }
    }

    /// Notes close when another tab or space comes forward, not on every selection event; closing a split's other pane keeps the same tab in front.
    @Test func notesStayWhileTheSameTabIsInFront() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false) }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        guard let pair = TabManager.SplitPair(ids: tabs.map(\.id), shape: TileShape(regions: [.left, .topRight, .bottomRight])) else {
            Issue.record("no group"); return
        }
        manager.restoreSplit(pair)
        manager.select(tabs[0])
        let opened = WhatsNewSheet.Front(of: manager)
        var selections = 0
        let token = manager.changed.observe { if $0 == .selection { selections += 1 } }
        manager.close(tabs[2])
        #expect(selections > 0)
        #expect(WhatsNewSheet.Front(of: manager) == opened)
        manager.select(tabs[1])
        #expect(WhatsNewSheet.Front(of: manager) != opened)
        _ = token
    }
}

/// Light or dark text follows what actually reads on a space's colors.
@MainActor
struct ReadableAppearanceTests {
    private func space(_ hue: Double, _ depth: Double, to hue2: Double? = nil, _ depth2: Double? = nil) -> SpaceInfo {
        var s = SpaceInfo(name: "Test", color: .sky)
        s.hue = hue; s.brightness = depth; s.hue2 = hue2; s.brightness2 = depth2
        return s
    }

    @Test func lightAndDeepColors() {
        #expect(space(0.6, 0.1).readableAppearance == "light")
        #expect(space(0.6, 0.9).readableAppearance == "dark")
    }

    @Test func gradientJudgedAtItsHarderEnd() {
        // Deep green into pale orange: white text would vanish on the pale end, so it's light.
        #expect(space(0.25, 0.54, to: 0.06, 0.09).readableAppearance == "light")
    }

    @Test func followsTheMacUntilChosen() {
        var s = SpaceInfo(name: "Test", color: .sky)
        s.appearance = nil
        #expect(s.readableAppearance == nil)
    }
}

/// Spaces saved before 0.4, with white, grays and black as their own kind and see-through as glass, look the same
/// after the update.
@MainActor
struct SpaceLookUpgradeTests {
    private func decode(_ fields: String) throws -> SpaceInfo {
        let json = #"{"id":"11111111-1111-1111-1111-111111111111","name":"Old","bookmarks":[],"# + fields + "}"
        return try JSONDecoder().decode(SpaceInfo.self, from: Data(json.utf8)).upgraded
    }

    /// sRGB components of a color, resolved in light or dark.
    private func rgba(_ color: NSColor, dark: Bool = false) -> [Double] {
        var out: [Double] = []
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            let c = color.usingColorSpace(.sRGB)!
            out = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map(Double.init)
        }
        return out
    }

    /// What the frame shows laid over a backdrop of plain `white`.
    private func over(_ color: [Double], _ white: Double) -> [Double] {
        color.prefix(3).map { $0 * color[3] + white * (1 - color[3]) }
    }

    private func close(_ a: [Double], _ b: [Double], _ tolerance: Double = 0.004) -> Bool {
        zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
    }

    @Test func colorsStayAsTheyWere() throws {
        let space = try decode(#""color":"sky","hue":0.57,"brightness":0.22,"hue2":0.95,"brightness2":0.4"#)
        #expect(space.tint == nil && space.translucency == nil && !space.isSeeThrough)
        #expect(close(rgba(space.background), rgba(SpaceColor.paint(hue: 0.57, depth: 0.22))))
        #expect(close(rgba(space.background2!), rgba(SpaceColor.paint(hue: 0.95, depth: 0.4))))
    }

    @Test func graysBecomeNoTint() throws {
        let space = try decode(#""color":"graphite","brightness":0.3"#)
        #expect(space.tint == 0 && space.isNeutral)
        // Before: the gray of OKLab lightness 0.975 - 0.69 × depth.
        let gray = OKLab.encode(pow(0.975 - 0.69 * 0.3, 3))
        #expect(close(rgba(space.background), [gray, gray, gray, 1]))
        let swatch = 0.86 - 0.56 * 0.3
        #expect(close(rgba(space.swatch), [swatch, swatch, swatch, 1]))
        // Following the Mac, a gray keeps its curated colors.
        let automatic = try decode(#""color":"snow""#)
        #expect(close(rgba(automatic.background), rgba(SpaceColor.snow.background)))
        #expect(close(rgba(automatic.background, dark: true), rgba(SpaceColor.snow.background, dark: true)))
    }

    @Test func glassBecomesSeeThroughAtItsShade() throws {
        for shade in [0.15, 0.5, 0.8] {
            let space = try decode(#""color":"sky","hue":0.6,"glass":true,"brightness":\#(shade)"#)
            #expect(space.glass == nil && space.isSeeThrough && space.isNeutral)
            // Before: white to black with the shade, at half, over the frosted desktop.
            let old = [1 - shade, 1 - shade, 1 - shade, 0.5]
            let new = rgba(space.frameColor)
            for backdrop in [0.0, 0.5, 1.0] { #expect(close(over(new, backdrop), over(old, backdrop), 0.01)) }
        }
    }

    @Test func automaticGlassStaysWhiteByDayAndBlackAtNight() throws {
        let space = try decode(#""color":"rose","glass":true"#)
        #expect(space.brightness == nil && space.isSeeThrough)
        #expect(close(rgba(space.frameColor), [1, 1, 1, 0.5]))
        #expect(close(rgba(space.frameColor, dark: true), [0, 0, 0, 0.5]))
    }

    @Test func tintThinsTowardGray() {
        var space = SpaceInfo(name: "Test", color: .sky)
        space.hue = 0.6
        space.brightness = 0.4
        space.tint = 0
        let gray = rgba(space.background)
        #expect(abs(gray[0] - gray[1]) < 0.004 && abs(gray[1] - gray[2]) < 0.004)
        space.tint = 0.5
        let half = rgba(space.background)
        #expect(half[2] > half[0] + 0.02)
    }
}

@MainActor
struct SpacePresetTests {
    private func rgb(_ color: NSColor) -> [Double] {
        let c = color.usingColorSpace(.sRGB)!
        return [c.redComponent, c.greenComponent, c.blueComponent].map(Double.init)
    }

    @Test func shadeRunsFromWhiteToBlack() {
        #expect(rgb(SpaceColor.paint(hue: 0.6, depth: 0, tint: 0)).allSatisfy { $0 > 0.999 })
        #expect(rgb(SpaceColor.paint(hue: 0.6, depth: 1, tint: 0)).allSatisfy { $0 < 0.001 })
        #expect(rgb(SpaceColor.paint(hue: 0.3, depth: 1)).allSatisfy { $0 < 0.001 })
    }

    @Test func everyPresetIsPickedOnceApplied() {
        for look in SpaceLook.presets {
            var space = SpaceInfo(name: "Test", color: .sky)
            space.grain = 0.7
            space.translucency = 0.4
            look.apply(to: &space)
            #expect(look.matches(space), "\(look.name)")
            #expect(SpaceLook.presets.filter { $0.matches(space) }.count == 1, "\(look.name)")
        }
    }

    @Test func oldWhiteAndBlackAreThePresets() {
        let white = SpaceLook.presets.first { $0.name == "White" }!
        let black = SpaceLook.black
        #expect(white.matches(SpaceInfo(name: "Old", color: .snow)))
        #expect(black.matches(SpaceInfo(name: "Old", color: .ink)))
    }
}
