import Foundation
import JavaScriptCore
import Testing
@testable import Zigzag

/// Every word Zigzag says goes through the string catalog, so it can be translated, and English reads exactly as it
/// did before. These read the built app's own catalog and the app's source; none of them opens the library.
struct LocalizationTests {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// The app's English, as String(localized:) finds it: the catalog's English, else the key itself.
    private static func english(_ key: String, _ value: String? = nil) -> String {
        let bundle = Bundle(path: Bundle.main.path(forResource: "en", ofType: "lproj") ?? "") ?? .main
        return bundle.localizedString(forKey: key, value: value, table: nil)
    }

    /// A handful of strings from around the app read the same English as before the catalog.
    @Test func englishIsUnchanged() {
        #expect(Self.english("New Tab") == "New Tab")
        #expect(Self.english("Import from Another Browser…") == "Import from Another Browser…")
        #expect(Self.english("Back to Pinned Page") == "Back to Pinned Page")
        #expect(Self.english("key.space-bar", "Space") == "Space")
        #expect(String(format: Self.english("%@ (%@)"), "Reload", "⌘R") == "Reload (⌘R)")
        #expect(SaveFailure.message("Couldn’t save the page", CocoaError(.fileWriteOutOfSpace))
                == "Couldn’t save the page. Not enough space on your Mac.")
    }

    /// Counts read in the singular for one, from the catalog's plural forms, as the code's own ternaries did.
    @Test func pluralsReadAsBefore() {
        func count(_ key: String, _ n: Int) -> String { String.localizedStringWithFormat(Self.english(key), n) }
        #expect(count("%lld tabs", 1) == "1 tab")
        #expect(count("%lld tabs", 3) == "3 tabs")
        #expect(count("Close %lld Tabs", 1) == "Close Tab")
        #expect(count("Close %lld Tabs", 2) == "Close 2 Tabs")
        #expect(count("Closed %lld tabs", 1) == "Closed 1 tab")
        #expect(String.localizedStringWithFormat(Self.english("Updated %lld passwords from %@."), 1, "Chrome")
                == "Updated 1 password from Chrome.")
        #expect(String.localizedStringWithFormat(Self.english("Read and change what you see on %@ and %lld other sites"), "github.com", 1)
                == "Read and change what you see on github.com and 1 other site")
        // Every plural form the catalog keeps reaches the built app.
        let plurals = Self.catalogPlurals()
        #expect(plurals.count > 25)
        for (key, forms) in plurals {
            if let one = forms["one"] { #expect(count(key, 1) == String.localizedStringWithFormat(one, 1), "\(key) for 1") }
            if let other = forms["other"] { #expect(count(key, 3) == String.localizedStringWithFormat(other, 3), "\(key) for 3") }
        }
    }

    /// The catalog holds what the code says: a key the code no longer uses is stale, and one that isn't in the
    /// catalog yet means scripts/sync-strings.sh wasn't run after the change.
    @Test func catalogIsInStep() throws {
        let strings = try Self.catalog()
        #expect(strings.count > 1000)
        let stale = strings.filter { (($0.value as? [String: Any])?["extractionState"] as? String) == "stale" }.map(\.key)
        #expect(stale.isEmpty, "Stale in the catalog, run scripts/sync-strings.sh: \(stale.sorted().prefix(20))")
    }

    /// Both Chinese localizations separate Chinese from Latin letters and digits. Placeholders are skipped.
    @Test(arguments: ["zh-Hans", "zh-Hant"]) func chineseSpacesLatinAndDigits(_ language: String) throws {
        let strings = try Self.catalog()
        let gap = try NSRegularExpression(pattern: #"[\u4E00-\u9FFF][A-Za-z0-9]|[A-Za-z0-9][\u4E00-\u9FFF]"#)
        let placeholder = try NSRegularExpression(pattern: #"%(\d+\$)?(lld|ld|d|@|f|\.\d+f|#@[A-Za-z]+@)"#)
        func values(_ any: Any?) -> [String] {
            guard let dict = any as? [String: Any] else { return [] }
            var out: [String] = []
            if let unit = dict["stringUnit"] as? [String: Any], let value = unit["value"] as? String { out.append(value) }
            for (_, nested) in dict where nested is [String: Any] { out += values(nested) }
            return out
        }
        var missing: [String] = []
        for (_, entry) in strings {
            let zh = ((entry as? [String: Any])?["localizations"] as? [String: Any])?[language]
            for value in values(zh) {
                let plain = placeholder.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: "§")
                if gap.firstMatch(in: plain, range: NSRange(plain.startIndex..., in: plain)) != nil { missing.append(value) }
            }
        }
        #expect(missing.isEmpty, "Chinese without a space beside Latin letters or digits: \(missing.prefix(10))")
    }

    /// Where a literal becomes words people read: controls, menu items, tooltips, accessibility, alerts, form and
    /// settings rows, Zigzag's own Label, PillButton and TextButton, and its menu and row builders.
    private static let wordSinks = [
        #"toolTip\s*[:=]"#, #"setAccessibility(?:Label|Value|Help|Title|RoleDescription)\("#, #"accessibilityLabel:"#,
        #"NSMenuItem\(title:"#, #"NSMenu\(title:"#, #"\.stringValue\s*="#, #"placeholderString\s*="#, #"messageText\s*="#,
        #"informativeText\s*="#, #"\.title\s*="#, #"titleText\s*="#, #"detailText\s*="#, #"\bLabel\("#, #"\.section\("#,
        #"\.groupHeading\("#, #"PillButton\(title:"#, #"TextButton\(title:"#, #"IconButton\([^)\n]*toolTip:"#, #"confirmTitle:"#,
        #"alternateTitle:"#, #"allowTitle:"#, #"denyTitle:"#, #"SidebarMenus\.Item\("#, #"\bItem\(title:"#, #"\bItem\("#,
        #"\bitem\("#, #"\bSubmenu\("#, #"(?<![\w)\]])\.header\("#, #"(?<![\w)\]])\.note\("#, #"Option\(title:"#, #"FormRow\(title:"#,
        #"\bdetail:"#, #"Row\(label:"#, #"PanelRow\.(?:toggle|choice|custom)\("#, #"PanelLinkRow\("#, #"addButton\(withTitle:"#,
        #"setActionName\("#, #"placeholder:"#, #"StatusLabel\("#, #"\btitle:"#, #"\bmessage:"#, #"NSTextField\((?:labelWithString|wrappingLabelWithString):"#,
        #"\.dialogText\("#, #"NSButton\(title:"#, #"NSAttributedString\(string:"#, #"AttributedString\("#,
    ]

    /// No words people read come from a bare literal: each goes through String(localized:). Debug-only code is left
    /// out, and literals that aren't words: no letters, a web address, an identifier or a host (no space, with a dot,
    /// slash or underscore). ZigzagTests/LocalizationAllowlist.txt keeps the rest that are meant: brands, probes.
    @Test func noBareStringsInControls() throws {
        let sink = try NSRegularExpression(pattern: "(?:" + Self.wordSinks.joined(separator: "|") + #")\s*"((?:[^"\\\n]|\\.)*)""#)
        let allowed = try Self.allowlist()
        let root = Self.repo.appendingPathComponent("Zigzag")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        var found: [String] = []
        for url in files where url.pathExtension == "swift" {
            let name = url.lastPathComponent
            guard !allowed.contains("\(name): *"), let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let lines = text.components(separatedBy: "\n")
            // Lines inside #if DEBUG, and comments.
            var skipped = Set<Int>(), debug = 0
            for (i, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#if") { if debug > 0 || trimmed.contains("DEBUG") { debug += 1 } }
                else if trimmed.hasPrefix("#endif"), debug > 0 { debug -= 1; skipped.insert(i) }
                if debug > 0 || trimmed.hasPrefix("//") { skipped.insert(i) }
            }
            let ns = text as NSString
            var lineStarts: [Int] = [0]
            for (i, unit) in text.utf16.enumerated() where unit == 10 { lineStarts.append(i + 1) }
            for match in sink.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let range = match.range(at: 1)
                let line = (lineStarts.lastIndex { $0 <= range.location } ?? 0)
                guard !skipped.contains(line) else { continue }
                let literal = ns.substring(with: range)
                guard Self.isWords(literal), !allowed.contains("\(name): \(literal)"), !allowed.contains("*: \(literal)") else { continue }
                found.append("\(name):\(line + 1) “\(literal)”")
            }
        }
        #expect(found.isEmpty, "Not localizable (localize it, or add it to ZigzagTests/LocalizationAllowlist.txt):\n\(found.joined(separator: "\n"))")
    }

    /// Whether a literal reads as words: two letters in a row outside its interpolations, and not a web address,
    /// identifier, host or path.
    private static func isWords(_ literal: String) -> Bool {
        let plain = literal.replacingOccurrences(of: #"\\\([^)]*\)"#, with: "", options: .regularExpression)
        guard plain.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil, !literal.contains("://") else { return false }
        let spaced = plain.contains(" ")
        return spaced || plain.rangeOfCharacter(from: CharacterSet(charactersIn: "._/")) == nil
    }

    /// The allowlist's lines, "File.swift: literal", "*: literal" or "File.swift: *", without comments.
    private static func allowlist() throws -> Set<String> {
        let text = try String(contentsOf: repo.appendingPathComponent("ZigzagTests/LocalizationAllowlist.txt"), encoding: .utf8)
        return Set(text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") })
    }

    /// Sentences join per language: no space after a full-width stop, one after an English one.
    @MainActor @Test func sentencesJoinWithoutASpaceAfterAFullWidthStop() {
        #expect(Words.sentences("图片和视频保持原样。", "使用 Dark Reader。") == "图片和视频保持原样。使用 Dark Reader。")
        #expect(Words.sentences("绝不替你同意！", "使用 Autoconsent。") == "绝不替你同意！使用 Autoconsent。")
        #expect(Words.sentences("Never says yes.", "Uses Autoconsent.") == "Never says yes. Uses Autoconsent.")
        #expect(Words.sentences("", "Uses Autoconsent.") == "Uses Autoconsent.")
        #expect(Words.sentences("Never says yes.", nil) == "Never says yes.")
        // After an English closing quote the space stays, unless a full-width stop is inside it.
        #expect(Words.sentences("It says “Allow.”", "Then reload.") == "It says “Allow.” Then reload.")
        #expect(Words.sentences("它说“允许。”", "然后重新载入。") == "它说“允许。”然后重新载入。")
        #expect(Words.sentences("它顯示「已允許。」", "接著重新載入。") == "它顯示「已允許。」接著重新載入。")
    }

    /// A sentence is one string with placeholders, so each language can order its words: localized fragments are
    /// never glued to each other with a space or punctuation, interpolated into a literal that adds words or
    /// punctuation, or nested in another localized string. Two sentences join with `Words.sentences`.
    @Test func noSentencesBuiltFromFragments() throws {
        let patterns = try [
            // "…" + " " + String(localized:), and += " " + String(localized:).
            #"\+=?\s*"[\s:,;.!?—–-]*"\s*\+\s*String\(localized:"#,
            // String(localized: …) + ": " + …
            #"String\(localized:[^\n]*"\)\s*\+\s*"[\s:,;.!?—–-]+""#,
            // "\(String(localized: …)): \(detail)", a literal that starts with a localized fragment.
            #"(?<!localized: )(?<!localized:)"\\\(String\(localized:"#,
            // String(localized: "Close \(String(localized: "Tab"))").
            #"String\(localized:\s*"[^"\n]*\\\(\s*String\(localized:"#,
        ].map { try NSRegularExpression(pattern: $0) }
        let root = Self.repo.appendingPathComponent("Zigzag")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        var found: [String] = []
        for url in files where url.pathExtension == "swift" && !["DebugBridge.swift", "MaterialsShowcase.swift"].contains(url.lastPathComponent) {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for (i, line) in text.components(separatedBy: "\n").enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                let range = NSRange(line.startIndex..., in: line)
                if patterns.contains(where: { $0.firstMatch(in: line, range: range) != nil }) { found.append("\(url.lastPathComponent):\(i + 1)") }
            }
        }
        #expect(found.isEmpty, "Make it one sentence with placeholders, or join sentences with Words.sentences:\n\(found.joined(separator: "\n"))")
    }

    @Test func onlyEnglishLimitNamesLowercaseForASubsequentListItem() {
        #expect(Words.lowercasedForList("Cookie partition details", language: "en") == "cookie partition details")
        #expect(Words.lowercasedForList("Notifications", language: "en") == "notifications")
        #expect(Words.lowercasedForList("Side panel", language: "en-GB") == "side panel")
        #expect(Words.lowercasedForList("Notifications", language: "fr") == "Notifications")
        #expect(Words.lowercasedForList("Cookie 分区详情", language: "en") == "Cookie 分区详情")
        #expect(Words.lowercasedForList("Détails des cookies", language: "fr") == "Détails des cookies")
        #expect(Words.lowercasedForList("", language: "en") == "")
    }

    /// A port and an issue's number are written as they're typed, never with a language's thousands separator.
    @Test func portsAndIssueNumbersArentGrouped() throws {
        let catalog = try Data(contentsOf: Self.repo.appendingPathComponent("Zigzag/Resources/Localizable.xcstrings"))
        let strings = try #require((JSONSerialization.jsonObject(with: catalog) as? [String: Any])?["strings"] as? [String: Any])
        for start in ["Couldn’t start. Port ", "#"] {
            let keys = strings.keys.filter { $0.hasPrefix(start) && $0.contains("%") }
            #expect(!keys.isEmpty)
            #expect(keys.allSatisfy { $0.contains("%@") && !$0.contains("%lld") })
        }
    }

    /// Only what came from the Chrome Web Store can be added again from there.
    @MainActor @Test func removingAnExtensionNamesTheStoreItCameFrom() {
        #expect(ConfirmSheet.removalMessage(kind: .chromium, staysOnThisMac: false).contains("Chrome Web Store"))
        #expect(!ConfirmSheet.removalMessage(kind: .chromium, staysOnThisMac: true).contains("Chrome Web Store"))
        #expect(!ConfirmSheet.removalMessage(kind: .firefox, staysOnThisMac: false).contains("Chrome Web Store"))
    }

    /// iCloud's version is kept at a first sync, the newer edit when it's turned on again (specs/sync.md).
    @MainActor @Test func theSyncSheetSaysWhichVersionIsKept() {
        let first = SyncSettingsRows.turnOnSheet(again: false).message, again = SyncSettingsRows.turnOnSheet(again: true).message
        #expect(first.contains("iCloud’s version is kept") && !first.contains("newer edit"))
        #expect(again.contains("the newer edit wins"))
        #expect([first, again].allSatisfy { $0.contains("Passwords sync separately") })
    }

    /// The big number an import finishes on has its word in each form the language has, shown without the number again.
    @Test func anImportsBigNumberTakesTheLanguagesForms() throws {
        let catalog = try Self.catalog()
        for (language, forms) in ["ru": ["one": "закладка", "few": "закладки", "many": "закладок"],
                                  "pl": ["one": "zakładka", "few": "zakładki", "many": "zakładek"],
                                  "en": ["one": "bookmark", "other": "bookmarks"], "ja": ["other": "ブックマーク"]] {
            let entry = try #require(catalog["import.lead.bookmarks"] as? [String: Any])
            let locale = try #require((entry["localizations"] as? [String: [String: Any]])?[language])
            let plural = try #require((locale["variations"] as? [String: [String: Any]])?["plural"] as? [String: [String: [String: String]]])
            for (form, word) in forms {
                let text = try #require(plural[form]?["stringUnit"]?["value"])
                #expect(ImportLead.word(text.replacingOccurrences(of: "%lld", with: "3")) == word, "\(language) \(form)")
            }
        }
        #expect(ImportLead.word(String(localized: "import.lead.spaces", defaultValue: "\(1)|spaces")) == "space")
        #expect(ImportLead.word(String(localized: "import.lead.spaces", defaultValue: "\(3)|spaces")) == "spaces")
    }

    /// History and the Bookmarks page count by themselves: each number takes its language's own form, "3 страницы" and
    /// "21 страница" in Russian, "3 zakładki" and "21 zakładek" in Polish (#1057).
    @Test(arguments: [("ru", "%lld pages", ["1 страница", "3 страницы", "5 страниц", "21 страница", "22 страницы"]),
                      ("pl", "%lld bookmarks", ["1 zakładka", "3 zakładki", "5 zakładek", "21 zakładek", "22 zakładki"]),
                      ("fr", "%lld pages", ["1 page", "3 pages", "5 pages", "21 pages", "22 pages"]),
                      ("ja", "%lld pages", ["1ページ", "3ページ", "5ページ", "21ページ", "22ページ"])])
    func aPagesOwnCountsTakeTheLanguagesForms(_ language: String, _ key: String, _ expected: [String]) throws {
        let entry = try #require(try Self.catalog()[key] as? [String: Any])
        let locale = try #require((entry["localizations"] as? [String: [String: Any]])?[language])
        let plural = try #require((locale["variations"] as? [String: [String: Any]])?["plural"] as? [String: [String: [String: String]]])
        // The catalog's text for the numbers asked for here, by the language's rule for them.
        func text(_ number: Int) -> String {
            let form = [1: "one", 3: "few", 5: "many"][number] ?? "other"
            return (plural[form] ?? plural["other"])?["stringUnit"]?["value"]?.replacingOccurrences(of: "%lld", with: String(number)) ?? ""
        }
        let context = try #require(JSContext())
        context.setObject(PageCount.forms(text), forKeyedSubscript: "forms" as NSString)
        context.evaluateScript("""
        const document = { documentElement: { lang: '\(language)' } };
        const fill = (text, values) => text.replace(/\\{(\\w+)\\}/g, (m, k) => (k in values ? String(values[k]) : m));
        \(PageCount.script)
        """)
        #expect(context.exception == nil, "\(String(describing: context.exception))")
        #expect(context.evaluateScript("[1, 3, 5, 21, 22].map((n) => counted(forms, n))")?.toArray() as? [String] == expected)
    }

    // MARK: Chinese localizations

    private static func chinese(_ key: String, language: String = "zh-Hans") -> String {
        let bundle = Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? "") ?? .main
        return bundle.localizedString(forKey: key, value: "⟨missing⟩", table: nil)
    }

    /// Every shipped language is in the app; a string not translated yet reads in English until the release fills it
    /// (scripts/check-strings.py), so a pull request needs English only.
    @Test func everyShippedLanguageIsInTheApp() {
        for language in Self.translated { #expect(Bundle.main.localizations.contains(language), "\(language)") }
    }

    /// Each translated string takes the same arguments as its English, of the same types, so a translation that
    /// reorders them can't read the wrong one or crash.
    @Test(arguments: Self.translated) func everyLanguageKeepsTheFormatSpecifiers(_ language: String) throws {
        var wrong: [String] = []
        for (key, entry) in try Self.catalog() {
            let en = Self.forms(entry, "en").first ?? key
            let expected = Self.arguments(en, entry, "en")
            let forms = Self.forms(entry, language, includeSubstitutions: false)
            // An untranslated entry is left to the English source, including any substitutions.
            let locales = (entry as? [String: Any])?["localizations"] as? [String: [String: Any]]
            guard let localization = locales?[language] else { continue }
            let plural = (localization["variations"] as? [String: Any])?["plural"] as? [String: Any]
            let one = ((plural?["one"] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
            for zh in forms where Self.arguments(zh, entry, language) != expected {
                // A singular may leave out its count, as English "Close Tab" does, but reads every other argument where it was.
                if zh == one, Self.arguments(zh, entry, language).allSatisfy({ expected[$0.key] == $0.value }) { continue }
                wrong.append("\(key) → \(zh)")
            }
            // Each substitution has its own argument specifier and plural forms, independent of the outer format.
            let source = locales?["en"]?["substitutions"] as? [String: [String: Any]] ?? [:]
            let translated = localization["substitutions"] as? [String: [String: Any]] ?? [:]
            for (name, sub) in source {
                let format = sub["formatSpecifier"] as? String
                let plural = (translated[name]?["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]]
                if format == nil || translated[name]?["formatSpecifier"] as? String != format
                    || translated[name]?["argNum"] as? Int != sub["argNum"] as? Int
                    || plural?["other"] == nil {
                    wrong.append("\(key) → \(name)")
                }
            }
        }
        #expect(wrong.isEmpty, "Arguments differ:\n\(wrong.joined(separator: "\n"))")
    }

    /// The Simplified Chinese glossary's words, everywhere: one English term is one Chinese term, and the words Zigzag decided
    /// against never come back.
    @Test func chineseFollowsTheGlossary() throws {
        let terms: [(english: String, chinese: String)] = [
            (#"\bSpaces?\b"#, "空间"), ("Favorite", "收藏"), (#"\bPeek\b"#, "速览"), ("[Cc]ommand bar", "命令栏"),
            ("[Ss]idebar", "边栏"), (#"\bShare"#, "共享"), (#"\bReload"#, "重新载入"), ("Private [Ww]indow", "无痕浏览窗口"),
            // Zigzag's Reader, not Dark Reader, whose name stays as it is.
            (#"(?<!Dark )\bReader\b"#, "阅读器"), ("Split View", "分屏浏览"), ("[Ss]ign-ins", "登录状态"), (#"\bArchive"#, "归档"),
            (#"\b[Pp]rofiles?\b"#, "个人资料"),
        ]
        let avoided = ["您", "侧边栏", "分享", "刷新", "工作区", "隐私浏览", "扩展程序", "描述文件"]
        var off: [String] = []
        for (key, entry) in try Self.catalog() where key != "key.space-bar" {
            guard let zh = Self.forms(entry, "zh-Hans").first else { continue }
            let en = Self.forms(entry, "en").first ?? key
            // A macOS Space is a desktop (桌面), not one of Zigzag's spaces.
            let macOSSpace = ((entry as? [String: Any])?["comment"] as? String)?.contains("macOS Space") == true
            for term in terms where en.range(of: term.english, options: .regularExpression) != nil && !zh.contains(term.chinese)
                && !(macOSSpace && term.chinese == "空间") {
                off.append("\(en) → \(zh), wants \(term.chinese)")
            }
            for word in avoided where zh.contains(word) { off.append("\(zh) says \(word)") }
            // Full-width punctuation in Chinese sentences: no half-width comma or full stop beside a Chinese word.
            if zh.range(of: #"\p{Han}[,.;:?!]\s|\p{Han}[,;?!]"#, options: .regularExpression) != nil { off.append("\(zh): half-width punctuation") }
        }
        #expect(off.isEmpty, "\(off.joined(separator: "\n"))")
    }

    /// The built app speaks Chinese, counts included: Chinese has one plural form, used for one as for many.
    @Test func chineseReachesTheApp() {
        #expect(Self.chinese("New Tab") == "新建标签页")
        #expect(Self.chinese("Reopen Closed Tab") == "重新打开已关闭的标签页")
        #expect(Self.chinese("key.space-bar") == "空格键")
        func count(_ key: String, _ n: Int) -> String { String.localizedStringWithFormat(Self.chinese(key), n) }
        #expect(count("%lld tabs", 3) == "3 个标签页")
        #expect(count("Close %lld Tabs", 2) == "关闭 2 个标签页")
        #expect(String.localizedStringWithFormat(Self.chinese("Updated %lld passwords from %@."), 5, "Chrome") == "已从 Chrome 更新 5 个密码。")
        #expect(String(format: Self.chinese("%@ (%@)"), "重新载入", "⌘R") == "重新载入（⌘R）")
    }

    @MainActor @Test func traditionalChineseReachesTheApp() throws {
        let language = "zh-Hant"
        let folder = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: folder))
        #expect(AppLanguage.choices.contains { $0.code == language && $0.title == "繁體中文" })
        #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: ["zh-Hant"]).first == language)
        #expect(Self.chinese("New Tab", language: language) == "新增分頁")
        #expect(Self.chinese("New Private Window", language: language) == "新增私密瀏覽視窗")
        #expect(Self.chinese("key.space-bar", language: language) == "空白鍵")
        #expect(String.localizedStringWithFormat(Self.chinese("%lld tabs", language: language), 3) == "3 個分頁")
        let updated = Self.chinese("Updated %lld passwords from %@.", language: language)
        #expect(String.localizedStringWithFormat(updated, 5, "Chrome") == "已從 Chrome 更新 5 個密碼。")
        #expect(bundle.localizedString(forKey: "NSCameraUsageDescription", value: nil, table: "InfoPlist")
                == "你造訪的網站可以要求使用你的相機。")
        for mac in ["zh-TW", "zh-HK", "zh-Hant-MO"] {
            #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: [mac]).first == language, "\(mac)")
        }
        #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: ["zh-CN"]).first == "zh-Hans")
    }

    /// A string with no translation yet reads in English, never as a raw key: a key that isn't
    /// English text carries its English in the code, and an entry that is there is complete.
    @Test(arguments: Self.translated) func everyLanguageFallsBackToEnglish(_ language: String) throws {
        let identifier = try NSRegularExpression(pattern: #"^[a-z0-9]+([.-][A-Za-z0-9]+)+$"#)
        var off: [String] = []
        for name in ["Localizable", "InfoPlist"] {
            for (key, entry) in try Self.catalog(name) {
                let entry = entry as? [String: Any] ?? [:]
                guard let unit = (entry["localizations"] as? [String: Any])?[language] as? [String: Any] else {
                    let keyed = identifier.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil
                    if name == "Localizable" && keyed && entry["extractionState"] as? String != "extracted_with_value" { off.append("\(key): no English to fall back to") }
                    continue
                }
                let forms = Self.forms(["localizations": [language: unit]], language)
                if forms.isEmpty || forms.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { off.append("\(name) \(key): empty") }
                if let state = (unit["stringUnit"] as? [String: Any])?["state"] as? String, state != "translated" { off.append("\(name) \(key): \(state)") }
            }
        }
        #expect(off.isEmpty, "\(off.sorted().prefix(20))")
        let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
        #expect(bundle.localizedString(forKey: "A sentence not in the catalog.", value: nil, table: nil) == "A sentence not in the catalog.")
        #expect(bundle.localizedString(forKey: "not.in.catalog", value: "Space", table: nil) == "Space")
    }

    /// Open in Zigzag Mini in a tab's menu has an entry of its own, described to translators as the menu's item, in
    /// every language; the Edit menu's undo name keeps its entry and its own description.
    @Test func theMenusOpenInZigzagMiniHasItsOwnEntry() throws {
        let strings = try Self.catalog()
        let item = try #require(strings["menu.open-in-mini"] as? [String: Any])
        #expect((item["comment"] as? String)?.hasPrefix("Item in a tab's context menu") == true)
        #expect(Self.forms(item, "en") == ["Open in Zigzag Mini"] && item["extractionState"] as? String == "extracted_with_value")
        for language in Self.translated {
            let forms = Self.forms(item, language)
            #expect(forms.count == 1 && forms.allSatisfy { $0.contains("Zigzag Mini") }, "\(language)")
        }
        let undo = try #require(strings["Open in Zigzag Mini"] as? [String: Any])
        #expect(undo["comment"] as? String == "Undo action name, shown in the Edit menu as Undo Open in Zigzag Mini.")
        let menus = try String(contentsOf: Self.repo.appendingPathComponent("Zigzag/Sidebar/SidebarMenus.swift"), encoding: .utf8)
        #expect(menus.contains("\"menu.open-in-mini\"") && !menus.contains("openInMiniName"))
    }

    /// Traditional Chinese reads as Taiwan's macOS does, not as Simplified Chinese in Traditional characters.
    @Test func traditionalChineseAvoidsMainlandWords() throws {
        let avoided = ["您", "賬", "標籤頁", "設置", "默認", "菜單", "窗口", "屏幕", "軟件", "信息", "用戶", "打開", "保存", "刷新", "視頻",
                       "鼠標", "擴展程序", "地址欄", "構建", "分屏", "收藏夾", "支持", "文件夾", "網絡", "服務器"]
        var off: [String] = []
        for name in ["Localizable", "InfoPlist"] {
            for (_, entry) in try Self.catalog(name) {
                for zh in Self.forms(entry, "zh-Hant") {
                    for word in avoided where zh.contains(word) { off.append("\(zh) says \(word)") }
                    if zh.range(of: #"\p{Han}[,.;:?!]\s|\p{Han}[,;?!]|[“”]"#, options: .regularExpression) != nil { off.append("\(zh): half-width punctuation or “” quotes") }
                }
            }
        }
        #expect(off.isEmpty, "\(off.joined(separator: "\n"))")
    }

    // MARK: Names from macOS and Safari

    /// The strings whose English holds `path` but that, in some language, lack the name `names` has for it there.
    private static func misnamed(_ path: String, _ names: [String: String]) throws -> [String] {
        try catalog().filter { $0.key.contains(path) }.flatMap { key, entry in
            names.filter { language, name in !(language == "en" ? [key] : forms(entry, language)).allSatisfy { $0.contains(name) } }.map { "\($0.key): \(key)" }
        }
    }

    /// A path into System Settings names the pane as macOS does.
    @Test func settingsPathsNameThePaneAsMacOSDoes() throws {
        let wrong = try Self.misnamed("System Settings › Privacy", [
            "en": "Privacy & Security", "de": "Datenschutz & Sicherheit", "es": "Privacidad y seguridad", "fr": "Confidentialité et sécurité",
            "it": "Privacy e sicurezza", "ja": "プライバシーとセキュリティ", "ko": "개인정보 보호 및 보안", "nl": "Privacy en beveiliging",
            "pl": "Prywatność i ochrona", "pt-BR": "Privacidade e Segurança", "ru": "Конфиденциальность и безопасность", "tr": "Gizlilik ve Güvenlik",
            "zh-Hans": "隐私与安全性", "zh-Hant": "隱私權與安全性",
        ])
        #expect(wrong.isEmpty, "\(wrong.sorted().joined(separator: "\n"))")
    }

    /// Safari's export is named as its File menu names it.
    @Test func safarisExportIsNamedAsInItsFileMenu() throws {
        let wrong = try Self.misnamed("Export Browsing Data", [
            "en": "File › Export Browsing Data to File", "de": "Browsingdaten als Datei exportieren",
            "es": "Archivo › Exportar los datos de navegación a un archivo", "fr": "Fichier › Exporter des données de navigation vers un fichier",
            "it": "File › Esporta dati di navigazione in un file", "ja": "ファイル › ブラウズデータをファイルに書き出す",
            "ko": "파일 › 브라우징 데이터를 파일로 내보내기", "nl": "Archief › Exporteer browsergegevens naar bestand",
            "pl": "Eksportuj dane przeglądania do pliku", "pt-BR": "Arquivo › Exportar Dados de Navegação para Arquivo",
            "ru": "Экспортировать данные браузера в файл", "tr": "Dosya › Dolaşma Verilerini Dosyaya Aktar",
            "zh-Hans": "文件 › 将浏览数据导出到文件", "zh-Hant": "檔案 › 輸出瀏覽資料至檔案",
        ])
        #expect(wrong.isEmpty, "\(wrong.sorted().joined(separator: "\n"))")
    }

    // MARK: Japanese

    @MainActor @Test func japaneseReachesTheApp() throws {
        let language = "ja"
        let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
        #expect(AppLanguage.choices.contains { $0.code == language && $0.title == "日本語" })
        for mac in ["ja", "ja-JP"] {
            #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: [mac]).first == language, "\(mac)")
        }
        #expect(Self.chinese("New Tab", language: language) == "新規タブ")
        #expect(Self.chinese("New Private Window", language: language) == "新規プライベートウインドウ")
        #expect(Self.chinese("key.space-bar", language: language) == "スペース")
        #expect(String.localizedStringWithFormat(Self.chinese("%lld tabs", language: language), 1) == "1個のタブ")
        #expect(String.localizedStringWithFormat(Self.chinese("%lld tabs", language: language), 3) == "3個のタブ")
        #expect(String(format: Self.chinese("%@ (%@)", language: language), "再読み込み", "⌘R") == "再読み込み（⌘R）")
        #expect(bundle.localizedString(forKey: "NSCameraUsageDescription", value: nil, table: "InfoPlist")
                == "アクセスしたWebサイトが、カメラの使用を求めることがあります。")
    }

    /// Japanese reads as Apple's Japanese does: no space between Japanese and Latin letters, digits or a placeholder,
    /// full-width punctuation and 「」, Apple's spellings, and one word for each of Zigzag's own things.
    @Test func japaneseFollowsTheGlossary() throws {
        let japanese = #"[\p{Hiragana}\p{Katakana}\p{Han}ー、。「」（）：！？]"#
        let space = try NSRegularExpression(pattern: "\(japanese) [!-~]|[!-~] \(japanese)")
        let terms: [(english: String, japanese: String)] = [
            (#"\bSpaces?\b"#, "スペース"), ("[Ss]idebar", "サイドバー"), ("[Cc]ommand bar", "コマンドバー"), (#"\bFavorite"#, "お気に入り"),
            ("Site Controls", "サイトコントロール"), (#"\b[Pp]rofiles?\b"#, "プロファイル"), (#"\bReload"#, "再読み込み"),
            ("Private [Ww]indow", "プライベートウインドウ"), (#"\bArchive"#, "アーカイブ"), ("Live Folder", "ライブフォルダ"),
        ]
        let avoided = ["あなた", "ウィンドウ", "フォルダー", "ブラウザー", "ユーザー", "サーバー", "デベロッパー", "拡張機能", "新しいタブ",
                       "インポート", "エクスポート", "ウェブサイト", "印刷", "貼り付け", "ネストされた", "聴", "もう一度試して", "アプリの"]
        var off: [String] = []
        for name in ["Localizable", "InfoPlist"] {
            for (key, entry) in try Self.catalog(name) {
                let forms = Self.forms(entry, "ja")
                // Search words are a list split by spaces, and never shown.
                let searchWords = ((entry as? [String: Any])?["comment"] as? String)?.contains("Not shown") == true
                for ja in forms {
                    // A numbered step keeps the space after its number, and a file name the one before its date.
                    let plain = ja.replacingOccurrences(of: "%arg", with: "X")
                        .replacingOccurrences(of: #"(?m)^\d+\. "#, with: "", options: .regularExpression)
                        .replacingOccurrences(of: #" (%(\d\$)?@\.)"#, with: "$1", options: .regularExpression)
                    if !searchWords, space.firstMatch(in: plain, range: NSRange(plain.startIndex..., in: plain)) != nil { off.append("\(ja): space beside Latin") }
                    if ja.range(of: #"[\p{Hiragana}\p{Katakana}\p{Han}][,.;:?!()]|[()][\p{Hiragana}\p{Katakana}\p{Han}]|[“”]"#, options: .regularExpression) != nil {
                        off.append("\(ja): half-width punctuation or “” quotes")
                    }
                    for word in avoided where ja.contains(word) { off.append("\(ja) says \(word)") }
                }
                guard name == "Localizable", key != "key.space-bar", let ja = forms.first else { continue }
                let en = Self.forms(entry, "en").first ?? key
                // A macOS Space is a desktop (デスクトップ), not one of Zigzag's spaces.
                let macOSSpace = ((entry as? [String: Any])?["comment"] as? String)?.contains("macOS Space") == true
                for term in terms where en.range(of: term.english, options: .regularExpression) != nil && !forms.contains(where: { $0.contains(term.japanese) })
                    && !(macOSSpace && term.japanese == "スペース") {
                    off.append("\(en) → \(ja), wants \(term.japanese)")
                }
            }
        }
        #expect(off.isEmpty, "\(off.joined(separator: "\n"))")
    }

    // MARK: Every language

    /// Every language Zigzag ships besides English.
    nonisolated private static let translated = ["de", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "zh-Hans", "zh-Hant"]

    @Test func translatedListsEveryShippedLanguage() {
        #expect(Set(Bundle.main.localizations).subtracting(["en", "Base"]) == Set(Self.translated))
    }

    /// Each language is in the app under the code Bundle picks it by, named in itself in Settings, with its words.
    @MainActor @Test(arguments: [
        ("de", "Deutsch", ["de-DE", "de-AT", "de-CH"]), ("es", "Español", ["es-ES", "es-MX", "es-419"]),
        ("fr", "Français", ["fr-FR", "fr-CA"]), ("it", "Italiano", ["it-IT"]), ("ko", "한국어", ["ko-KR"]),
        ("nl", "Nederlands", ["nl-NL", "nl-BE"]), ("pl", "Polski", ["pl-PL"]), ("pt-BR", "Português (Brasil)", []),
        ("ru", "Русский", ["ru-RU"]), ("tr", "Türkçe", ["tr-TR"]),
    ]) func everyLanguageReachesTheApp(_ language: String, _ name: String, _ macs: [String]) throws {
        let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
        #expect(AppLanguage.choices.contains { $0.code == language && $0.title == name })
        #expect(AppLanguage.ownName(language) == name)
        for mac in [language] + macs {
            #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: [mac]).first == language, "\(mac)")
        }
        let catalog = try Self.catalog()
        for key in ["New Tab", "Settings…", "Reopen Closed Tab"] {
            let entry = try #require(catalog[key])
            let expected = try #require(Self.forms(entry, language).first)
            #expect(bundle.localizedString(forKey: key, value: "⟨missing⟩", table: nil) == expected)
            #expect(expected != key)
        }
        let camera = bundle.localizedString(forKey: "NSCameraUsageDescription", value: nil, table: "InfoPlist")
        #expect(camera != Self.english("NSCameraUsageDescription") && !camera.isEmpty)
    }

    /// CLDR's plural categories for whole numbers, and the ones a language may leave to "other": French, Italian,
    /// Spanish and Portuguese have "many" only for millions written as digits, which read the same as "other".
    private static let pluralCategories: [String: (required: Set<String>, optional: Set<String>)] = [
        "de": (["one", "other"], []), "nl": (["one", "other"], []), "tr": (["one", "other"], []),
        "es": (["one", "other"], ["many"]), "fr": (["one", "other"], ["many"]), "it": (["one", "other"], ["many"]),
        "pt-BR": (["one", "other"], ["many"]), "pl": (["one", "few", "many", "other"], []), "ru": (["one", "few", "many", "other"], []),
        "ja": (["other"], []), "ko": (["other"], []), "zh-Hans": (["other"], []), "zh-Hant": (["other"], []),
    ]

    /// English that reads the same in a language because it is a name, a format, an example or a word both share.
    private static let sameAsEnglish: Set<String> = [
        "Zigzag Mini", "Split View", "Chrome Web Store", "Firefox Add-ons", "GitHub Issues", "JSON-RPC", "XML-RPC", "Full HD",
        "Picture in Picture", "Web Inspector", "User agent", "Pop-ups", "pdf, epub", "© %1$@ Zigao Wang. %2$@.",
        "example.com/files/", "https://example.com/file.zip", "Zigzag Passwords.csv",
        "Tokens: {link}, {encoded_link}, {host}, {path}, {query}, {referrer}, {cookies}, {cookie_header}, {filename}, {mime}, {space}.",
    ]
    private static let sameAsEnglishIn: [String: Set<String>] = [
        // Dutch "Open" is the same word.
        "nl": ["Open in", "Open in %@", "Open URL", "Open 1Password", "Open Safari", "Open in Zigzag", "Open in Zigzag Mini", "Open in Split View"],
    ]

    /// Every translation keeps product names, keyboard symbols and addresses as the English has them, ends a
    /// "…" item in "…", translates every sentence, and has the plural forms its language needs.
    @Test(arguments: Self.translated) func everyLanguageKeepsNamesSymbolsAndPlurals(_ language: String) throws {
        let names = ["Zigzag Mini", "Zigzag", "Chrome", "Safari", "Firefox", "Arc", "GitHub", "1Password", "WebRTC", "JavaScript"]
        // Japanese leaves out a sentence's subject, Zigzag included, as Apple's Japanese leaves out the app.
        let droppable: Set<String> = language == "ja" ? ["Zigzag"] : []
        let placeholder = try NSRegularExpression(pattern: #"%(\d+\$)?(lld|ld|d|@|f|\.\d+f|#@\w+@|arg)"#)
        let address = try NSRegularExpression(pattern: #"https?://[^\s)»”"]*[^\s)»”".,]"#)
        let allowed = Self.sameAsEnglish.union(Self.sameAsEnglishIn[language] ?? [])
        let plurals = try #require(Self.pluralCategories[language])
        func has(_ text: String, _ regex: NSRegularExpression) -> Bool { regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
        // A name, not part of a longer word or of Zigzag Mini; letters of other scripts may touch it.
        let exact = try names.map { name in
            try NSRegularExpression(pattern: #"(?<![A-Za-z0-9-])"# + NSRegularExpression.escapedPattern(for: name)
                                    + (name == "Zigzag" ? "(?! Mini)" : "") + "(?![A-Za-z0-9])")
        }
        let anyCase = try names.map { try NSRegularExpression(pattern: #"(?<![A-Za-z0-9])"# + NSRegularExpression.escapedPattern(for: $0) + "(?![A-Za-z0-9])", options: .caseInsensitive) }
        var off: [String] = []
        for catalogName in ["Localizable", "InfoPlist"] {
            for (key, entry) in try Self.catalog(catalogName) {
                let forms = Self.forms(entry, language)
                guard let first = forms.first else { continue }
                let english = Self.forms(entry, "en")
                let en = english.first ?? key
                let allEnglish = english.isEmpty ? [key] : english
                for (i, brand) in names.enumerated() where has(en, exact[i]) && !droppable.contains(brand) && !forms.contains(where: { has($0, exact[i]) }) {
                    off.append("\(key) → \(first): keeps \(brand)")
                }
                // Search words are lowercase and never shown, and addresses and variables keep their own case.
                let searchWords = ((entry as? [String: Any])?["comment"] as? String)?.contains("Not shown") == true
                for (i, brand) in names.enumerated() where !searchWords {
                    for form in forms {
                        for match in anyCase[i].matches(in: form, range: NSRange(form.startIndex..., in: form)) {
                            let spelled = String(form[Range(match.range, in: form)!])
                            if spelled != brand, spelled != spelled.lowercased(), spelled != spelled.uppercased() { off.append("\(form): spells \(brand) \(spelled)") }
                        }
                    }
                }
                for form in forms {
                    if form.contains("...") && !en.contains("...") { off.append("\(form): three dots for …") }
                    for symbol in ["⌘", "⌥", "⇧", "⌃"] where form.components(separatedBy: symbol).count != en.components(separatedBy: symbol).count {
                        off.append("\(key) → \(form): keeps \(symbol)")
                    }
                }
                if en.hasSuffix("…"), !first.hasSuffix("…") { off.append("\(key) → \(first): ends in …") }
                for english in allEnglish {
                    for match in address.matches(in: english, range: NSRange(english.startIndex..., in: english)) {
                        let url = String(english[Range(match.range, in: english)!])
                        if !forms.contains(where: { $0.contains(url) }) { off.append("\(key) → \(first): keeps \(url)") }
                    }
                }
                let words = placeholder.stringByReplacingMatches(in: en, range: NSRange(en.startIndex..., in: en), withTemplate: "")
                    .components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
                if words.count > 1, first == en, !allowed.contains(en) { off.append("\(en): left in English") }
                // Each plural set has the language's categories, and every form but a singular one shows the number.
                let units = (entry as? [String: Any])?["localizations"] as? [String: [String: Any]] ?? [:]
                func sets(_ unit: [String: Any]?) -> [String: [String: Any]] {
                    var out: [String: [String: Any]] = [:]
                    if let plural = (unit?["variations"] as? [String: Any])?["plural"] as? [String: Any] { out[""] = plural as [String: Any] }
                    for (sub, value) in unit?["substitutions"] as? [String: [String: Any]] ?? [:] {
                        if let plural = (value["variations"] as? [String: Any])?["plural"] as? [String: Any] { out[sub] = plural }
                    }
                    return out
                }
                let source = sets(units["en"])
                let target = sets(units[language])
                if !source.isEmpty, target.isEmpty, plurals.required != ["other"] { off.append("\(key): no plural forms") }
                for (sub, forms) in target {
                    let categories = Set(forms.keys)
                    if !plurals.required.isSubset(of: categories) || !categories.isSubset(of: plurals.required.union(plurals.optional)) {
                        off.append("\(key) \(sub): plural forms \(categories.sorted())")
                    }
                    let other = ((source[sub]?["other"] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String ?? ""
                    guard placeholder.firstMatch(in: other, range: NSRange(other.startIndex..., in: other)) != nil else { continue }
                    // Russian "one" is also 21, 31 and on; elsewhere it's 1, or 0 and 1.
                    for (category, form) in forms where category != "one" || language == "ru" {
                        let value = ((form as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String ?? ""
                        if placeholder.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) == nil { off.append("\(key) \(category) → \(value): no number") }
                    }
                }
            }
        }
        #expect(off.isEmpty, "\(off.sorted().joined(separator: "\n"))")
    }

    /// A catalog entry's strings in one language: its single string, or each plural form and substitution.
    private static func forms(_ entry: Any, _ language: String, includeSubstitutions: Bool = true) -> [String] {
        guard let unit = ((entry as? [String: Any])?["localizations"] as? [String: Any])?[language] as? [String: Any] else { return [] }
        func value(_ any: Any?) -> String? { ((any as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
        var forms: [String] = []
        if let main = value(unit) { forms.append(main) }
        if let plural = (unit["variations"] as? [String: Any])?["plural"] as? [String: Any] {
            forms += ["other", "one", "zero", "few", "many", "two"].compactMap { plural[$0] }.compactMap(value)
        }
        guard includeSubstitutions else { return forms }
        for case let sub as [String: Any] in (unit["substitutions"] as? [String: Any])?.values.map({ $0 }) ?? [] {
            let plural = (sub["variations"] as? [String: Any])?["plural"] as? [String: Any] ?? [:]
            forms += plural.values.compactMap(value)
        }
        return forms
    }

    /// The arguments a format reads, as argument number and type: "%2$@ has %lld" reads [1: lld, 2: @].
    private static func arguments(_ format: String, _ entry: Any, _ language: String) -> [Int: String] {
        let unit = ((entry as? [String: Any])?["localizations"] as? [String: Any])?[language] as? [String: Any]
        let subs = unit?["substitutions"] as? [String: Any] ?? [:]
        let pattern = try! NSRegularExpression(pattern: #"%(?:(\d+)\$)?(#@\w+@|[-+ 0#]*\d*(?:\.\d+)?(?:ll|l|h|hh|q|z|t|j)?[@dDuUxXoOfeEgGcCsSpaFi]|%)"#)
        var arguments: [Int: String] = [:]
        var next = 0
        for match in pattern.matches(in: format, range: NSRange(format.startIndex..., in: format)) {
            let type = String(format[Range(match.range(at: 2), in: format)!])
            guard type != "%" else { continue }
            next += 1
            let position = Range(match.range(at: 1), in: format).flatMap { Int(format[$0]) } ?? next
            if type.hasPrefix("#@") {
                let sub = subs[String(type.dropFirst(2).dropLast())] as? [String: Any]
                arguments[sub?["argNum"] as? Int ?? position] = sub?["formatSpecifier"] as? String
            } else {
                arguments[position] = type.hasSuffix("lld") ? "lld" : String(type.suffix(1))
            }
        }
        return arguments
    }

    private static func catalog(_ name: String = "Localizable") throws -> [String: Any] {
        let data = try Data(contentsOf: repo.appendingPathComponent("Zigzag/Resources/\(name).xcstrings"))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["strings"] as? [String: Any] ?? [:]
    }

    /// The English plural forms the catalog keeps, by key: ["%lld tabs": ["one": "%lld tab", "other": "%lld tabs"]].
    private static func catalogPlurals() -> [String: [String: String]] {
        var plurals: [String: [String: String]] = [:]
        for (key, entry) in (try? catalog()) ?? [:] {
            let en = ((entry as? [String: Any])?["localizations"] as? [String: Any])?["en"] as? [String: Any]
            guard let forms = (en?["variations"] as? [String: Any])?["plural"] as? [String: Any] else { continue }
            plurals[key] = forms.compactMapValues { (($0 as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
        }
        return plurals
    }
}
