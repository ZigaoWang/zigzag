import AppKit
import NaturalLanguage
import SwiftUI
import Translation
import WebKit

/// Page translation with Apple's Translation framework: on this Mac, no account, nothing sent to us.
/// The page's text is read and written back in Zigzag's own script world, so the page's scripts can't see
/// or interfere; the original words are kept so "Show Original" puts them back exactly.
enum PageTranslator {
    /// The address bar's translate button shows for a foreign page, not one whose language or site is never
    /// translated; a translated page keeps it, to show the original.
    nonisolated static func offersButton(foreign: Bool, translated: Bool, never: Bool) -> Bool {
        translated || (foreign && !never)
    }

    /// The language pages are translated into: chosen in Settings, or the system's first language.
    static var readerLanguage: Locale.Language {
        if let chosen = UserDefaults.standard.string(forKey: "TranslateInto") { return Locale.Language(identifier: chosen) }
        return Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")
    }

    /// nil follows the system.
    static var chosenLanguage: String? {
        get { UserDefaults.standard.string(forKey: "TranslateInto") }
        set { UserDefaults.standard.set(newValue, forKey: "TranslateInto") }
    }

    /// Offer to translate pages in other languages. On by default.
    static var offers: Bool {
        get { UserDefaults.standard.object(forKey: "TranslateOffers") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "TranslateOffers") }
    }

    /// Languages translated without asking, by language code ("zh", "ja").
    static var alwaysLanguages: Set<String> {
        get { Choices().alwaysLanguages }
        set { Choices().alwaysLanguages = newValue }
    }

    nonisolated static func code(of language: Locale.Language) -> String { language.languageCode?.identifier ?? language.minimalIdentifier }

    static func translatesAlways(_ language: Locale.Language) -> Bool { alwaysLanguages.contains(code(of: language)) }

    static func setTranslatesAlways(_ always: Bool, _ language: Locale.Language) { Choices().setAlways(always, code(of: language)) }

    /// An Always or Never choice changed, from the translate menu or Settings, in any window.
    static let choicesChanged = Signal<Void>()

    /// Always and Never Translate choices, by language code and by site.
    struct Choices {
        var defaults: UserDefaults = .standard

        var alwaysLanguages: Set<String> {
            get { read("TranslateAlways") }
            nonmutating set { write(newValue, "TranslateAlways") }
        }
        var neverLanguages: Set<String> {
            get { read("TranslateNever") }
            nonmutating set { write(newValue, "TranslateNever") }
        }
        var neverSites: Set<String> {
            get { read("TranslateNeverSites") }
            nonmutating set { write(newValue, "TranslateNeverSites") }
        }

        private func read(_ key: String) -> Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }
        private func write(_ value: Set<String>, _ key: String) {
            if value.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(value.sorted(), forKey: key) }
            PageTranslator.choicesChanged.send()
        }

        /// A language is either always or never translated, not both.
        func setAlways(_ on: Bool, _ code: String) {
            if on { alwaysLanguages.insert(code); neverLanguages.remove(code) } else { alwaysLanguages.remove(code) }
        }

        func setNever(_ on: Bool, _ code: String) {
            if on { neverLanguages.insert(code); alwaysLanguages.remove(code) } else { neverLanguages.remove(code) }
        }

        /// A private window keeps no list of sites: returns false and writes nothing there.
        @discardableResult
        func setNeverSite(_ on: Bool, _ site: String, isPrivate: Bool) -> Bool {
            guard !isPrivate else { return false }
            if on { neverSites.insert(site) } else { neverSites.remove(site) }
            return true
        }

        /// One line of the lists in Settings › Translation.
        enum Entry: Hashable {
            case always(String), neverLanguage(String), neverSite(String)
        }

        /// Always first, then Never: languages by name, then sites.
        func entries(name: (String) -> String) -> (always: [Entry], never: [Entry]) {
            func byName(_ codes: Set<String>) -> [String] { codes.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending } }
            return (byName(alwaysLanguages).map(Entry.always),
                    byName(neverLanguages).map(Entry.neverLanguage) + neverSites.sorted().map(Entry.neverSite))
        }

        func remove(_ entry: Entry) {
            switch entry {
            case .always(let code): alwaysLanguages.remove(code)
            case .neverLanguage(let code): neverLanguages.remove(code)
            case .neverSite(let site): neverSites.remove(site)
            }
        }

        /// What happens on its own when a page in `language` opens on `site`. Never beats everything, in every window;
        /// a site translated this session keeps translating; then Always; otherwise the offer, on each page until
        /// it's closed for the site (`declined`).
        func automatic(language: Locale.Language, site: String, translatedHere: Bool, neverHere: Set<String> = [],
                       offers: Bool, declined: Bool) -> Automatic {
            if neverSites.contains(site) || neverHere.contains(site) { return .nothing }
            let code = PageTranslator.code(of: language)
            if neverLanguages.contains(code) { return .nothing }
            if translatedHere || alwaysLanguages.contains(code) { return .translate }
            return offers && !declined ? .offer : .nothing
        }
    }

    enum Automatic: Equatable { case translate, offer, nothing }

    /// The sites translated this session, after a Never choice: the site chosen, or every site translated from the
    /// language chosen, stops translating its pages on its own, so the Never holds at once.
    static func translated(_ sites: [String: Locale.Language], neverSite site: String? = nil, neverLanguage code: String? = nil) -> [String: Locale.Language] {
        sites.filter { entry in entry.key != site && (code == nil || self.code(of: entry.value) != code) }
    }

    /// Languages Apple can translate into on this Mac, by name, for the Settings menu.
    @concurrent nonisolated static func targetLanguages() async -> [(id: String, name: String)] {
        let supported = await LanguageAvailability().supportedLanguages
        var seen = Set<String>()
        return supported.compactMap { language -> (String, String)? in
            let id = language.minimalIdentifier
            guard seen.insert(id).inserted else { return nil }
            let name = Words.locale.localizedString(forIdentifier: id) ?? id
            return (id, name)
        }.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    static func name(of language: Locale.Language) -> String {
        Words.locale.localizedString(forLanguageCode: language.languageCode?.identifier ?? language.minimalIdentifier)
            ?? language.minimalIdentifier
    }

    /// The page's language when it isn't the reader's and Apple can translate it; nil otherwise. What the offer
    /// goes by: the language most of the page is in, so an English page quoting a little Chinese doesn't ask.
    static func foreignLanguage(of webView: WKWebView) async -> Locale.Language? {
        await foreign(await pageLanguage(of: webView))
    }

    /// The language, when it isn't one the reader reads and Apple can translate it.
    static func foreign(_ language: Locale.Language?) async -> Locale.Language? {
        guard let language, isForeign(language, readers: readerLanguages, always: alwaysLanguages) else { return nil }
        return await canTranslate(from: language, to: readerLanguage) ? language : nil
    }

    /// The language pages are translated into, then every language in the system's list.
    static var readerLanguages: [Locale.Language] {
        #if DEBUG
        if let debugPreferredLanguages { return [readerLanguage] + debugPreferredLanguages }
        #endif
        return [readerLanguage] + Locale.preferredLanguages.map { Locale.Language(identifier: $0) }
    }

    /// Not one of `readers` by base language (en-IN is English), unless it's set to Always Translate.
    nonisolated static func isForeign(_ language: Locale.Language, readers: [Locale.Language], always: Set<String>) -> Bool {
        if always.contains(code(of: language)) { return true }
        return !readers.contains { code(of: $0) == code(of: language) }
    }

    /// The offer's question, naming the page's language.
    static func offerTitle(_ language: Locale.Language) -> String {
        String(localized: "Translate this page from \(name(of: language))?", comment: "Toast offering to translate a page. The language is its name, like French.")
    }

    /// "Translate to English", for the page's right-click menu and a tab's in the sidebar; "Show Original" once
    /// it's translated, the same words as in the site controls (#218).
    static func menuTitle(translated: Bool) -> String {
        translated ? String(localized: "Show Original", comment: "Tooltip of the Original action in the site panel.")
            : String(localized: "Translate to \(name(of: readerLanguage))", comment: "Item in a page's right-click menu and a tab's in the sidebar: translates the page, whatever language it seemed to be in. The language is the one you read, by name, like English.")
    }

    /// A tab whose page could be translated: a website or a file, not one of Zigzag's own pages.
    static func offersTranslation(_ tab: Tab) -> Bool {
        guard let scheme = tab.url?.scheme?.lowercased() else { return false }
        return ["http", "https", "file"].contains(scheme)
    }

    /// Apple can translate between these on this Mac (now, or once the language is downloaded).
    static func canTranslate(from source: Locale.Language, to target: Locale.Language) async -> Bool {
        await status(from: source, to: target) != .unsupported
    }

    /// Whether Apple can translate this pair here: installed, downloadable, or unsupported.
    static func status(from source: Locale.Language, to target: Locale.Language) async -> LanguageAvailability.Status {
        #if DEBUG
        if fakesTranslation { return .installed }
        #endif
        return await LanguageAvailability().status(from: source, to: target)
    }

    #if DEBUG
    static var debugPreferredLanguages: [Locale.Language]?

    /// ZIGZAG_FAKE_TRANSLATION=1: each piece comes back marked instead of translated, for tests and a test copy without
    /// Apple's languages.
    static var fakesTranslation = ProcessInfo.processInfo.environment["ZIGZAG_FAKE_TRANSLATION"] == "1"
    #endif

    /// The page's language for the offer, like Safari and Chrome: what the page says it's in (`lang`, then a
    /// Content-Language meta, then the server's `header`), checked against its prose. Text overrides it only when
    /// there's enough prose read with confidence (a Spanish page with lang="en" is Spanish, #218); with nothing
    /// declared, only that prose counts, so a web app of short labels is never taken for another language.
    static func pageLanguage(of webView: WKWebView, header: String? = nil) async -> Locale.Language? {
        await reading(of: webView, header: header).language
    }

    /// The page's language, and whether it had enough prose to read: a page that draws its text later is read again.
    static func reading(of webView: WKWebView, header: String? = nil) async -> Reading {
        guard let json = try? await webView.runOwnScript(script("sample()")) as? String,
              let sample = try? JSONDecoder().decode(Sample.self, from: Data(json.utf8)) else { return Reading(language: nil, enough: false) }
        let declared = [sample.lang, sample.meta, header].compactMap { $0 }.first { language(declared: $0) != nil }
        // Off the main thread: reading a long page's language takes tens of milliseconds.
        return await Task.detached(priority: .utility) { reading(blocks: sample.blocks, declared: declared) }.value
    }

    nonisolated struct Reading: Sendable, Equatable {
        var language: Locale.Language?
        /// Enough prose to tell by; without it, `language` is only what the page says.
        var enough: Bool
    }

    private nonisolated struct Sample: Decodable, Sendable {
        var blocks: [String]
        var lang: String?
        var meta: String?
    }

    /// The language most of these blocks are in, by how much text each has; nil when too few can be told, or no
    /// one language has most of it. What a translation you asked for goes by.
    nonisolated static func dominantLanguage(ofBlocks blocks: [String]) -> Locale.Language? {
        let (amounts, total, _) = tally(blocks, weigh: { measure($0).amount })
        guard total >= 80, let top = top(amounts), Double(top.amount) / Double(total) > 0.5 else { return nil }
        return top.language
    }

    nonisolated static func pageLanguage(blocks: [String], declared: String?) -> Locale.Language? {
        reading(blocks: blocks, declared: declared).language
    }

    /// Prose needed to tell a page's language by, in characters (an ideograph, kana or hangul syllable counts three).
    nonisolated static let proseNeeded = 200

    /// With too little prose, what the page says it's in, or nothing. With enough, the declared language when the
    /// text agrees or a quarter of it is in it; otherwise the language three quarters of it is in, read with
    /// confidence. With nothing declared, the language most of it is in, read with confidence.
    nonisolated static func reading(blocks: [String], declared: String?) -> Reading {
        let said = declared.flatMap(language(declared:))
        let prose = blocks.filter(isProse)
        let (amounts, total, counted) = tally(prose, weigh: characters)
        guard total >= proseNeeded, let top = top(amounts) else { return Reading(language: said, enough: false) }
        let topShare = Double(top.amount) / Double(total)
        if let said {
            if top.language.languageCode == said.languageCode { return Reading(language: top.language, enough: true) }
            let saidAmount = amounts.filter { Locale.Language(identifier: $0.key.rawValue).languageCode == said.languageCode }.values.reduce(0, +)
            let overrides = topShare >= 0.75 && Double(saidAmount) / Double(total) < 0.25 && confident(top.language, counted)
            return Reading(language: overrides ? top.language : said, enough: true)
        }
        guard topShare > 0.5, confident(top.language, counted) else { return Reading(language: nil, enough: true) }
        return Reading(language: top.language, enough: true)
    }

    private nonisolated static func top(_ amounts: [NLLanguage: Int]) -> (language: Locale.Language, amount: Int)? {
        amounts.max { $0.value != $1.value ? $0.value < $1.value : $0.key.rawValue > $1.key.rawValue }
            .map { (Locale.Language(identifier: $0.key.rawValue), $0.value) }
    }

    /// The recognizer reads the prose that told a language as `language` at 0.8 or more, well ahead of the next guess.
    private nonisolated static func confident(_ language: Locale.Language, _ prose: [String]) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(prose.joined(separator: "\n").prefix(2000)))
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2).sorted { $0.value > $1.value }
        guard let first = hypotheses.first, first.value >= 0.8,
              Locale.Language(identifier: first.key.rawValue).languageCode == language.languageCode else { return false }
        return hypotheses.count < 2 || hypotheses[1].value * 4 <= first.value
    }

    /// Sentence text rather than a label: in a script written with spaces, four words or more.
    nonisolated static func isProse(_ block: String) -> Bool {
        guard measure(block).long else { return false }
        let letters = block.unicodeScalars.filter(\.properties.isAlphabetic)
        let spaced = letters.filter { !isWordLike($0) && !["Thai", "Laoo", "Khmr", "Mymr", "Tibt"].contains(scriptName(of: $0) ?? "") }
        guard spaced.count * 2 > letters.count else { return true }
        return block.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }.count >= 4
    }

    private nonisolated static func characters(_ text: String) -> Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.reduce(0) { $0 + (isWordLike($1) ? 3 : 1) }
    }

    /// From the first subtag ("zh" of "zh-Hans-CN"); nil for none, "und", "mul", "zxx" or a private "x-" tag.
    nonisolated static func language(declared: String) -> Locale.Language? {
        let tag = declared.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: "-")
        guard let first = tag.split(separator: "-").first?.lowercased(), (2...3).contains(first.count),
              first.allSatisfy({ $0.isASCII && $0.isLetter }), !["und", "mul", "zxx", "mis"].contains(first) else { return nil }
        // Legacy codes mapped to what the recognizer uses: Hebrew, Indonesian, Yiddish, and Norwegian as Bokmål.
        guard let modern = legacyCodes[first] else { return Locale.Language(identifier: tag) }
        return Locale.Language(identifier: ([modern] + tag.split(separator: "-").dropFirst().map(String.init)).joined(separator: "-"))
    }

    private nonisolated static let legacyCodes = ["iw": "he", "in": "id", "ji": "yi", "no": "nb"]

    /// Text amount per language, and in total; blocks too short, too uncertain or not in the language's script are
    /// skipped.
    private nonisolated static func tally(_ blocks: [String], weigh: (String) -> Int) -> (amounts: [NLLanguage: Int], total: Int, counted: [String]) {
        var amounts: [NLLanguage: Int] = [:]
        var total = 0, counted: [String] = []
        let recognizer = NLLanguageRecognizer()
        for block in blocks {
            guard measure(block).long else { continue }
            let amount = weigh(block)
            recognizer.reset()
            recognizer.processString(String(block.prefix(600)))
            guard let (code, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, code != .undetermined,
                  confidence >= neededConfidence(block), fits(Locale.Language(identifier: code.rawValue), block) else { continue }
            amounts[code, default: 0] += amount
            total += amount
            counted.append(block)
        }
        return (amounts, total, counted)
    }

    /// A short line of Latin letters (names, a menu) is often guessed at about half confidence, so it needs more.
    private nonisolated static func neededConfidence(_ text: String) -> Double {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        return letters.count < 60 && letters.allSatisfy(isLatin) ? 0.8 : 0.5
    }

    /// Whether the text is mostly in the language's script: a list of language names in many scripts isn't Marathi.
    nonisolated static func fits(_ language: Locale.Language, _ text: String) -> Bool {
        guard let script = script(of: language) else { return true }
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        if script == "Latn" { return letters.filter(isLatin).count * 2 >= letters.count }
        let accepted = scriptsWriting[script] ?? [script]
        guard !accepted.isDisjoint(with: scriptRanges.map(\.script) + ["Hani"]) else { return true }
        let others = letters.compactMap(scriptName(of:)).filter { $0 != "Latn" }
        return !others.isEmpty && others.filter(accepted.contains).count * 5 >= others.count * 4
    }

    private nonisolated static let scriptsWriting: [String: Set<String>] = ["Hans": ["Hani"], "Hant": ["Hani"], "Jpan": ["Hani", "Kana"], "Kore": ["Hang", "Hani"]]

    /// ISO 15924 codes of the scripts told apart here, by code point.
    private nonisolated static let scriptRanges: [(range: ClosedRange<UInt32>, script: String)] = [
        (0x0370...0x03FF, "Grek"), (0x1F00...0x1FFF, "Grek"), (0x0400...0x052F, "Cyrl"), (0x1C80...0x1C8F, "Cyrl"),
        (0x0530...0x058F, "Armn"), (0x0590...0x05FF, "Hebr"), (0xFB1D...0xFB4F, "Hebr"), (0x0600...0x06FF, "Arab"),
        (0x0750...0x077F, "Arab"), (0x08A0...0x08FF, "Arab"), (0xFB50...0xFDFF, "Arab"), (0xFE70...0xFEFF, "Arab"),
        (0x0900...0x097F, "Deva"), (0x0980...0x09FF, "Beng"), (0x0A00...0x0A7F, "Guru"), (0x0A80...0x0AFF, "Gujr"),
        (0x0B00...0x0B7F, "Orya"), (0x0B80...0x0BFF, "Taml"), (0x0C00...0x0C7F, "Telu"), (0x0C80...0x0CFF, "Knda"),
        (0x0D00...0x0D7F, "Mlym"), (0x0D80...0x0DFF, "Sinh"), (0x0E00...0x0E7F, "Thai"), (0x0E80...0x0EFF, "Laoo"),
        (0x0F00...0x0FFF, "Tibt"), (0x1000...0x109F, "Mymr"), (0x10A0...0x10FF, "Geor"), (0x1200...0x139F, "Ethi"),
        (0x1780...0x17FF, "Khmr"), (0x3040...0x30FF, "Kana"), (0x31F0...0x31FF, "Kana"), (0xFF66...0xFF9F, "Kana"),
        (0x1100...0x11FF, "Hang"), (0x3130...0x318F, "Hang"), (0xA960...0xA97F, "Hang"), (0xAC00...0xD7AF, "Hang"),
    ]

    private nonisolated static func scriptName(of scalar: Unicode.Scalar) -> String? {
        if isLatin(scalar) { return "Latn" }
        if scalar.properties.isIdeographic { return "Hani" }
        return scriptRanges.first { $0.range.contains(scalar.value) }?.script
    }

    /// How much text this is, an ideograph, kana or hangul syllable counting as a few letters (each is about a
    /// word), and whether there's enough of it to tell its language by.
    private nonisolated static func measure(_ text: String) -> (amount: Int, long: Bool) {
        var amount = 0, letters = 0, latin = true
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            if !isLatin(scalar) { latin = false }
            amount += isWordLike(scalar) ? 3 : 1
        }
        return (amount, latin ? letters >= 24 : letters >= 8)
    }

    private nonisolated static func isWordLike(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isIdeographic { return true }
        switch scalar.value {
        case 0x3040...0x30FF, 0xAC00...0xD7AF: return true
        default: return false
        }
    }

    /// The page's text as it's translated: each piece (a run of text in one place), and the block it's in (a
    /// paragraph, a heading, a list item), with each block's text whole, so its language is told from all of it.
    struct PageText: Decodable, Equatable {
        var pieces: [String]
        var blocks: [Int]
        var blockTexts: [String]
        /// Pieces on screen when it was read, translated first.
        var shown: [Int]? = nil
        /// How many pieces are still waiting after these.
        var more: Int? = nil
    }

    /// Most pieces in one request to Apple's translation.
    nonisolated static let batchPieces = 24
    /// Most characters in one request, so a request of long paragraphs still comes back well inside the time limit.
    nonisolated static let batchCharacters = 2400

    /// A group's pieces in the order they're translated, cut into requests: the ones on screen first, then the rest,
    /// each in page order; a request ends at `maxPieces` pieces or `maxCharacters` characters (#465).
    nonisolated static func batches(_ group: [Int], pieces: [String], shown: Set<Int> = [],
                                    maxPieces: Int = batchPieces, maxCharacters: Int = batchCharacters) -> [[Int]] {
        let order = group.filter { shown.contains($0) } + group.filter { !shown.contains($0) }
        var batches: [[Int]] = [], current: [Int] = [], characters = 0
        for index in order where index < pieces.count {
            let size = pieces[index].count
            if !current.isEmpty, current.count >= maxPieces || characters + size > maxCharacters {
                batches.append(current)
                current = []
                characters = 0
            }
            current.append(index)
            characters += size
        }
        if !current.isEmpty { batches.append(current) }
        return batches
    }

    /// How much longer to wait for the next translated batch, or nil when it's been `limit` since the last one:
    /// the limit is on a translation going quiet, not on the whole page (#465).
    nonisolated static func waitLeft(lastProgress: Date, now: Date, limit: TimeInterval) -> TimeInterval? {
        let left = limit - now.timeIntervalSince(lastProgress)
        return left > 0 ? left : nil
    }

    /// The whole percent done, for the toast; never 100 before it's done.
    nonisolated static func percent(_ fraction: Double) -> Int {
        min(99, max(0, Int((fraction * 100).rounded(.down))))
    }

    /// Pieces in one language, translated together.
    struct Group: Equatable {
        let source: Locale.Language
        let pieces: [Int]
    }

    /// The text pieces to translate, in page order, and the blocks they're in. Translations put back with `apply`
    /// go by these pieces' places.
    /// At most `firstPieces`, the ones on screen and near it first; the rest wait for `more(in:)`. `watching`: from
    /// now until `restore`, text the page adds or changes waits there too, and `follow` hears of it.
    static func text(in webView: WKWebView, watching: Bool = false) async -> PageText {
        if watching { listen(in: webView) }
        return await read("collect(\(watching), \(firstPieces))", in: webView)
    }

    /// Text still to translate: what the first reading left, and what the page added or changed since, near the
    /// screen first. Text already translated is never read again.
    static func more(in webView: WKWebView, limit: Int = roundPieces) async -> PageText {
        await read("more(\(limit))", in: webView)
    }

    private static func read(_ call: String, in webView: WKWebView) async -> PageText {
        let json = try? await webView.runOwnScript(script(call)) as? String
        return json.flatMap { try? JSONDecoder().decode(PageText.self, from: Data($0.utf8)) } ?? PageText(pieces: [], blocks: [], blockTexts: [])
    }

    /// Most pieces the first reading of a page hands out.
    nonisolated static let firstPieces = 1500
    /// Most pieces handed out at a time after that, so a long feed goes in small rounds.
    nonisolated static let roundPieces = 300

    /// Calls `changed` when a page read with `watching` has new text to translate; nil stops.
    static func follow(_ webView: WKWebView, _ changed: (() -> Void)?) {
        if let changed { followers.setObject(Follower(changed), forKey: webView) } else { followers.removeObject(forKey: webView) }
    }

    private static let messageName = "zigzagTranslate"
    private static let followers = NSMapTable<WKWebView, Follower>.weakToStrongObjects()
    private static let listening = NSHashTable<WKUserContentController>.weakObjects()

    private final class Follower {
        let changed: () -> Void
        init(_ changed: @escaping () -> Void) { self.changed = changed }
    }

    private static func listen(in webView: WKWebView) {
        let controller = webView.configuration.userContentController
        guard !listening.contains(controller) else { return }
        controller.removeScriptMessageHandler(forName: messageName, contentWorld: .defaultClient)
        controller.add(Messages.shared, contentWorld: .defaultClient, name: messageName)
        listening.add(controller)
    }

    private final class Messages: NSObject, WKScriptMessageHandler {
        static let shared = Messages()
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            MainActor.assumeIsolated {
                guard message.frameInfo.isMainFrame, let webView = message.webView else { return }
                PageTranslator.followers.object(forKey: webView)?.changed()
            }
        }
    }

    /// The language a page is taken to be in when you ask for it translated. Seen as in your own language, or as
    /// too little to tell, it's read again from all of its text: what was seen as it loaded can be a menu, or a
    /// page still drawing (#218). Still mostly yours, it stays so, and only what isn't is translated.
    nonisolated static func sourceLanguage(seen: Locale.Language?, text: PageText, into target: Locale.Language) -> Locale.Language? {
        guard seen == nil || seen?.languageCode == target.languageCode else { return seen }
        return dominantLanguage(ofBlocks: text.blockTexts) ?? seen
    }

    /// On a site translated before, keeps the earlier source when it's the same language in another variant
    /// (Wikipedia's switcher showing Traditional instead of Simplified), so no extra macOS download is needed (#231).
    nonisolated static func keeping(_ kept: Locale.Language?, over seen: Locale.Language?) -> Locale.Language? {
        guard let kept, let seen, seen.languageCode == kept.languageCode else { return seen }
        return kept
    }

    /// After a failed translation: the first source still not downloaded (its download sheet was closed). Nil if all
    /// are here or unsupported.
    static func notDownloaded(_ sources: [Locale.Language], into target: Locale.Language) async -> Locale.Language? {
        for source in sources where await status(from: source, to: target) == .supported { return source }
        return nil
    }

    /// Names a missing language and how to get it; otherwise says to try again.
    static func failureMessage(notDownloaded language: Locale.Language?) -> String {
        guard let language else {
            return String(localized: "Couldn’t translate this page. Try again in a moment.", comment: "Toast when translating a page fails.")
        }
        return String(localized: "\(name(of: language)) isn’t downloaded for translation. Choose Translate again to download it.",
                      comment: "Toast when a page couldn't be translated because macOS's download of its language was closed without downloading it. The language is its name, like French.")
    }

    /// Which groups to translate given each one's `status` (same order). Unsupported languages are skipped and named.
    /// A language still to download runs only if it's the page's own (first group) and you asked: macOS's download
    /// sheet should only follow your action, never a menu of language names or an automatic translation (#231). For
    /// automatic translation with the language missing, nothing runs and `offer` offers it instead.
    nonisolated static func runnable(_ groups: [Group], status: [LanguageAvailability.Status], asked: Bool)
        -> (groups: [Group], unsupported: [Locale.Language], offer: Bool) {
        var run: [Group] = [], unsupported: [Locale.Language] = []
        var first = true
        for (group, status) in zip(groups, status) {
            switch status {
            case .unsupported: unsupported.append(group.source); continue
            case .installed: run.append(group)
            default:
                if first {
                    if asked { run.append(group) } else { return ([], unsupported, true) }
                }
            }
            first = false
        }
        return (run, unsupported, false)
    }

    /// What to translate into `target`, a group for each language, the one with the most text first (#197). Each
    /// block is in the language it reads as; one too short to tell (a button, a menu item) is in the page's. Text
    /// already in the target language is left as it is, so a page in English with a paragraph of Chinese has just
    /// that paragraph translated.
    nonisolated static func plan(_ text: PageText, page: Locale.Language?, into target: Locale.Language) -> [Group] {
        // Confidently detected blocks first, so ambiguous ones (a title mixing Chinese and a product name) can join
        // the page's text in their script.
        let used = Set(text.blocks.filter { $0 < text.blockTexts.count })
        var told: [Int: Locale.Language] = [:]
        var amounts: [String: (language: Locale.Language, amount: Int)] = [:]
        for block in used.sorted() {
            guard let language = surely(text.blockTexts[block]) else { continue }
            told[block] = language
            amounts[language.minimalIdentifier, default: (language, 0)].amount += measure(text.blockTexts[block]).amount
        }
        let onPage = amounts.values.sorted { $0.amount > $1.amount }.map(\.language)
        var languages: [Int: Locale.Language?] = [:]
        var order: [String] = []
        var groups: [String: (variants: [String: (language: Locale.Language, size: Int)], pieces: [Int], size: Int)] = [:]
        for (index, piece) in text.pieces.enumerated() {
            guard index < text.blocks.count else { break }
            let block = text.blocks[index]
            let language: Locale.Language?
            if let known = languages[block] { language = known } else {
                if let sure = told[block] { language = sure }
                else if block < text.blockTexts.count { language = blockLanguage(text.blockTexts[block], page: page, onPage: onPage) }
                else { language = page }
                languages[block] = language
            }
            guard var language, language.languageCode != target.languageCode else { continue }
            // Another variant of the page's language (Traditional on a Simplified page) translates with the page;
            // separately it would need a second download (#231).
            if let page, page.languageCode == language.languageCode { language = page }
            let key = code(of: language)
            if groups[key] == nil { order.append(key); groups[key] = ([:], [], 0) }
            groups[key]?.variants[language.minimalIdentifier, default: (language, 0)].size += piece.count
            groups[key]?.pieces.append(index)
            groups[key]?.size += piece.count
        }
        // Each language's pieces translate together, from their majority script, so a Traditional title on a
        // Simplified page needs no second download (#231).
        return order.compactMap { groups[$0] }.enumerated()
            .sorted { $0.element.size != $1.element.size ? $0.element.size > $1.element.size : $0.offset < $1.offset }
            .compactMap { entry in
                entry.element.variants.values.max { $0.size != $1.size ? $0.size < $1.size : $0.language.minimalIdentifier > $1.language.minimalIdentifier }
                    .map { Group(source: $0.language, pieces: entry.element.pieces) }
            }
    }

    /// A block's language. Long text is detected from its own words. A few words in the page's script ("Home",
    /// "Inicio") are unreliable, so they take the page's language; a few in another script ("首页", "ニュース") are
    /// detected. Mostly non-Latin text that can't be told for sure ("类似Little Arc功能") is taken as a language in that
    /// script, treating the Latin words as names: the page's if it uses that script, else the page's most common one
    /// that does (`onPage`, most first), else what the letters alone suggest.
    nonisolated static func blockLanguage(_ text: String, page: Locale.Language?, onPage: [Locale.Language] = []) -> Locale.Language? {
        let letters = Array(text.unicodeScalars.filter { $0.properties.isAlphabetic })
        guard !letters.isEmpty else { return nil }
        let others = letters.filter { !isLatin($0) }
        if others.isEmpty, !measure(text).long, page != nil { return page }
        if let told = surely(text) { return told }
        guard mostlyOtherScript(letters) else { return page }
        if let fitting = ([page].compactMap { $0 } + onPage).first(where: { writes($0, others) }) { return fitting }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(String.UnicodeScalarView(text.unicodeScalars.map { isLatin($0) ? " " : $0 }).prefix(600)))
        if let (code, _) = recognizer.languageHypotheses(withMaximum: 1).first, code != .undetermined {
            let alone = Locale.Language(identifier: code.rawValue)
            if script(of: alone) != "Latn", !contradicts(alone, others) { return alone }
        }
        return page
    }

    /// Detected confidently from enough text and, for mostly non-Latin text, a language written in that script.
    private nonisolated static func surely(_ text: String) -> Locale.Language? {
        let letters = Array(text.unicodeScalars.filter { $0.properties.isAlphabetic })
        guard !letters.isEmpty else { return nil }
        // Ideographs carry a word each: a few are as much to go on as a sentence of letters.
        let long = measure(text).long
        if !long, letters.allSatisfy(isLatin) { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(600)))
        guard let (code, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, code != .undetermined,
              confidence >= (long ? 0.5 : 0.8) else { return nil }
        let language = Locale.Language(identifier: code.rawValue)
        if mostlyOtherScript(letters), script(of: language) == "Latn" || contradicts(language, letters.filter { !isLatin($0) }) { return nil }
        return language
    }

    /// Weighted by how much each letter carries.
    private nonisolated static func mostlyOtherScript(_ letters: [Unicode.Scalar]) -> Bool {
        var latin = 0, other = 0
        for scalar in letters {
            if isLatin(scalar) { latin += 1 } else { other += isWordLike(scalar) ? 3 : 1 }
        }
        return other > 0 && other >= latin
    }

    /// By the language's usual script (Chinese in ideographs, Japanese in those and kana, Russian in Cyrillic).
    nonisolated static func writes(_ language: Locale.Language, _ letters: [Unicode.Scalar]) -> Bool {
        guard !letters.isEmpty, let script = script(of: language) else { return false }
        return letters.allSatisfy { scripts(of: $0).contains(script) }
    }

    /// Whether any letter is in a known script the language isn't written in.
    private nonisolated static func contradicts(_ language: Locale.Language, _ letters: [Unicode.Scalar]) -> Bool {
        guard let script = script(of: language) else { return false }
        return letters.contains { let known = scripts(of: $0); return !known.isEmpty && !known.contains(script) }
    }

    /// "Hans" for Chinese, "Jpan" for Japanese, "Latn" for English.
    private nonisolated static func script(of language: Locale.Language) -> String? {
        (language.script ?? Locale.Language(identifier: language.maximalIdentifier).script)?.identifier
    }

    /// ISO 15924 scripts for the scripts distinguished here; empty for others.
    private nonisolated static func scripts(of scalar: Unicode.Scalar) -> Set<String> {
        if scalar.properties.isIdeographic { return ["Hans", "Hant", "Jpan", "Kore"] }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return ["Jpan"]
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7AF: return ["Kore"]
        case 0x0400...0x052F, 0x1C80...0x1C8F: return ["Cyrl"]
        case 0x0370...0x03FF, 0x1F00...0x1FFF: return ["Grek"]
        case 0x0590...0x05FF, 0xFB1D...0xFB4F: return ["Hebr"]
        case 0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: return ["Arab"]
        case 0x0E00...0x0E7F: return ["Thai"]
        case 0x0900...0x097F: return ["Deva"]
        default: return []
        }
    }

    private nonisolated static func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF: true
        default: false
        }
    }

    /// The page is marked with the language it shows in, which Reader goes by.
    static func apply(_ translations: [Int: String], in webView: WKWebView, into language: Locale.Language = readerLanguage) async {
        guard let data = try? JSONEncoder().encode(translations.mapKeys(String.init)), let json = String(data: data, encoding: .utf8),
              let tag = try? JSONEncoder().encode(language.maximalIdentifier) else { return }
        _ = try? await webView.runOwnScript(script("apply(\(json), \(String(decoding: tag, as: UTF8.self)))"))
    }

    static func restore(in webView: WKWebView) {
        webView.runOwnScript(script("restore()"))
    }

    private static func script(_ call: String) -> String { core + "\n__zigzagTranslate." + call + ";" }

    /// Lives in Zigzag's script world. Text nodes are kept in order, with their original text, so translations
    /// land in the same places and the original can come back.
    private static let core = """
    window.__zigzagTranslate = window.__zigzagTranslate || (() => {
      // By local name: a formula's and a drawing's tag names keep their own case.
      const skip = new Set(['script', 'style', 'noscript', 'template', 'code', 'pre', 'textarea', 'input', 'select', 'math', 'kbd', 'samp', 'var']);
      // Where a piece of text belongs, for telling its language: the paragraph, heading or cell it's in.
      const blockTags = new Set(['P', 'DIV', 'LI', 'DT', 'DD', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'BLOCKQUOTE', 'FIGCAPTION', 'TD', 'TH',
        'CAPTION', 'SECTION', 'ARTICLE', 'ASIDE', 'HEADER', 'FOOTER', 'NAV', 'MAIN', 'FORM', 'FIELDSET', 'LEGEND', 'LABEL', 'BUTTON',
        'OPTION', 'SUMMARY', 'DETAILS', 'ADDRESS', 'BODY']);
      // Most text nodes waiting to be translated; past it, a page's text isn't kept.
      const queueLimit = 30000;
      // The pieces handed out last, and their text then: a piece the page changed since isn't written over.
      let nodes = [], expected = [];
      // Each node's own text, and the translation Zigzag wrote in it.
      let originals = new WeakMap(), ours = new WeakMap();
      // Nodes holding a translation, for Show Original; nodes still to translate, each with the element it's measured
      // by; added elements still to translate.
      let written = new Set(), queue = new Map(), roots = new Set(), pruneAt = 2000;
      let watching = false, timer = 0, firstChange = 0, observedRoots = new WeakSet();
      // Where things stood after a round that took everything near the screen: until the queue grows, anything
      // scrolls or resizes, or waiting text comes near, nothing near is left, so a round stops once it has its far pieces.
      let settled = '';
      const spot = () => [queue.size, window.scrollX, window.scrollY, window.innerWidth, window.innerHeight].join(' ');
      const up = (el) => el.parentElement || (el.parentNode && el.parentNode.host) || null;
      // Waiting text moved near the screen by the layout, with no scroll: the band `handout` takes first, any width.
      const nearing = (entries) => { if (entries.some((entry) => entry.isIntersecting)) settled = ''; };
      const nearby = new IntersectionObserver(nearing, { root: document, rootMargin: '100% 100000px 200% 100000px' });
      // Elements watched by `nearby`, with how many waiting nodes each holds.
      const held = new Map();
      const hold = (el) => { if (!el) return; const count = held.get(el) || 0; held.set(el, count + 1); if (!count) nearby.observe(el); };
      const release = (el) => {
        if (!el) return;
        const count = held.get(el) - 1;
        if (count) held.set(el, count); else { held.delete(el); nearby.unobserve(el); }
      };
      const enqueue = (node) => {
        const was = queue.has(node);
        if (!was && queue.size >= queueLimit) return;
        const el = up(node);
        if (was) { if (queue.get(node) === el) return; release(queue.get(node)); }
        queue.set(node, el);
        hold(el);
      };
      const dequeue = (node) => { if (queue.has(node)) { release(queue.get(node)); queue.delete(node); } };
      const empty = () => { nearby.disconnect(); held.clear(); queue = new Map(); };
      const excluded = (el) => skip.has(el.localName) || el.isContentEditable || el.getAttribute('translate') === 'no' || el.classList.contains('notranslate');
      const blocked = (node) => {
        for (let el = node.nodeType === 1 ? node : up(node); el; el = up(el)) { if (el.nodeType === 1 && excluded(el)) return true; }
        return false;
      };
      const wanted = (node) => {
        const text = node.nodeValue;
        return !!text && /\\p{L}/u.test(text) && !blocked(node);
      };
      const options = { childList: true, subtree: true, characterData: true };
      const observer = new MutationObserver((records) => {
        for (const record of records) {
          if (record.type === 'characterData') {
            const node = record.target;
            // Zigzag's own translation going in.
            if (ours.get(node) === node.nodeValue) continue;
            // The page wrote new text: that's its original now.
            ours.delete(node);
            originals.delete(node);
            enqueue(node);
          } else {
            for (const added of record.addedNodes) {
              if (added.nodeType === 3) enqueue(added);
              else if (added.nodeType === 1) roots.add(added);
            }
          }
        }
        schedule();
      });
      const observe = (root) => {
        if (!watching || observedRoots.has(root)) return;
        observedRoots.add(root);
        observer.observe(root, options);
      };
      const filter = { acceptNode: (node) => node.nodeType === 1 && excluded(node) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT };
      // Queues the text under `root`, in page order, open shadow roots included.
      const gather = (root) => {
        if (root.nodeType === 3) { enqueue(root); return; }
        if (root.nodeType === 1 && blocked(root)) return;
        if (root.shadowRoot) { observe(root.shadowRoot); gather(root.shadowRoot); }
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, filter);
        while (queue.size < queueLimit && walker.nextNode()) {
          const node = walker.currentNode;
          if (node.nodeType === 3) { if (/\\p{L}/u.test(node.nodeValue)) enqueue(node); }
          else if (node.shadowRoot) { observe(node.shadowRoot); gather(node.shadowRoot); }
        }
      };
      const tell = () => {
        try { window.webkit.messageHandlers.zigzagTranslate.postMessage(queue.size); } catch (error) {}
      };
      const settle = () => {
        clearTimeout(timer);
        timer = 0;
        for (const root of roots) { if (root.isConnected) gather(root); }
        roots.clear();
      };
      // A quiet moment after the page changes, and at most a second after it started changing.
      // A hidden page keeps what changed and is translated when it shows again.
      const schedule = () => {
        if (document.hidden) return;
        const now = Date.now();
        if (timer) clearTimeout(timer); else firstChange = now;
        timer = setTimeout(() => {
          // Hidden since the wait began: keep what changed for when the page shows.
          if (document.hidden) { timer = 0; return; }
          settle();
          if (queue.size) tell();
        }, Math.max(0, Math.min(300, firstChange + 1000 - now)));
      };
      document.addEventListener('visibilitychange', () => { if (watching && (queue.size || roots.size)) schedule(); });
      // A box scrolling inside the page moves text on screen too.
      window.addEventListener('scroll', () => { settled = ''; }, { capture: true, passive: true });
      const stop = () => {
        observer.disconnect();
        watching = false;
        observedRoots = new WeakSet();
        clearTimeout(timer);
        timer = 0;
      };
      const boxOf = (node) => {
        const el = up(node);
        return el ? el.getBoundingClientRect() : null;
      };
      // Up to `limit` queued pieces, the ones on or near the screen first, then the rest in page order.
      const handout = (limit) => {
        const height = window.innerHeight, width = window.innerWidth;
        const near = [], far = [];
        nearing(nearby.takeRecords());
        const still = settled === spot();
        for (const [node, el] of queue) {
          if (still && far.length >= limit) break;
          if (!node.isConnected || ours.get(node) === node.nodeValue || !wanted(node)) { dequeue(node); continue; }
          // Moved to another element while waiting: watch that one.
          if (el !== up(node)) enqueue(node);
          const box = boxOf(node);
          if (box && box.bottom > -height && box.top < height * 2) { near.push(node); if (near.length >= limit) break; }
          else if (far.length < limit) far.push(node);
        }
        const picked = near.concat(far.slice(0, Math.max(0, limit - near.length)));
        const tookAllNear = near.length < limit;
        nodes = [];
        expected = [];
        const pieces = [], blocks = [], blockTexts = [], shown = [], places = new Map();
        for (const node of picked) {
          dequeue(node);
          const box = boxOf(node);
          if (box && box.width > 0 && box.height > 0 && box.bottom > 0 && box.top < height && box.right > 0 && box.left < width) shown.push(pieces.length);
          originals.set(node, node.nodeValue);
          const text = node.nodeValue.trim();
          let block = node.parentElement;
          while (block && !blockTags.has(block.tagName)) block = block.parentElement;
          let place = places.get(block);
          if (place === undefined) { place = blockTexts.length; places.set(block, place); blockTexts.push(''); }
          // Enough of each block to tell its language by.
          if (blockTexts[place].length < 600) blockTexts[place] += (blockTexts[place] ? ' ' : '') + text;
          nodes.push(node);
          expected.push(node.nodeValue);
          pieces.push(text);
          blocks.push(place);
        }
        settled = tookAllNear ? spot() : '';
        return JSON.stringify({ pieces, blocks, blockTexts, shown, more: queue.size });
      };
      return {
        // The text of the paragraphs showing, a block each, leaving out the site's menus, header and footer, and the
        // language the page says it's in.
        sample: () => {
          const root = document.body;
          if (!root) return JSON.stringify({ blocks: [] });
          const chrome = 'nav, header, footer, aside, [role=navigation], [role=banner], [role=contentinfo], [aria-hidden=true]';
          const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
          const blocks = [], places = new Map();
          let seen = 0, total = 0;
          while (walker.nextNode() && seen < 4000 && total < 8000) {
            seen++;
            const node = walker.currentNode;
            if (!wanted(node)) continue;
            let block = node.parentElement;
            while (block && !blockTags.has(block.tagName)) block = block.parentElement;
            let place = places.get(block);
            if (place === undefined) {
              const shown = node.parentElement.getClientRects().length > 0 && !node.parentElement.closest(chrome);
              place = shown ? blocks.length : -1;
              places.set(block, place);
              if (shown) blocks.push('');
            }
            if (place < 0 || blocks[place].length >= 600) continue;
            const text = node.nodeValue.trim();
            blocks[place] += (blocks[place] ? ' ' : '') + text;
            total += text.length;
          }
          const lang = document.documentElement.getAttribute('lang') || root.getAttribute('lang') || '';
          const meta = [...document.querySelectorAll('meta[http-equiv]')].find((m) => m.httpEquiv.toLowerCase() === 'content-language');
          return JSON.stringify({ blocks, lang, meta: meta ? meta.content : null });
        },
        // The page's text from the start. `watch`: its new and changed text is kept for `more` until `restore`.
        collect: (watch, limit) => {
          stop();
          empty();
          roots.clear();
          settled = '';
          if (watch) { watching = true; observe(document.documentElement); }
          gather(document.body || document.documentElement);
          return handout(limit);
        },
        more: (limit) => {
          settle();
          return handout(limit);
        },
        apply: (translations, language) => {
          for (const [index, text] of Object.entries(translations)) {
            const node = nodes[+index];
            if (!node || node.nodeValue !== expected[+index]) continue;
            const original = originals.get(node) || node.nodeValue;
            // Keep the spacing around the words, so the page's layout doesn't shift.
            const lead = original.match(/^\\s*/)[0], trail = original.match(/\\s*$/)[0];
            node.nodeValue = lead + text + trail;
            ours.set(node, node.nodeValue);
            written.add(node);
          }
          // Nodes the page took away are let go.
          if (written.size > pruneAt) {
            written = new Set([...written].filter((node) => node.isConnected));
            pruneAt = Math.max(2000, written.size * 2);
          }
          document.documentElement.setAttribute('data-zigzag-translated', language);
        },
        // The page's heading as it reads now, when its own words are most of `title` and begin it.
        headline: (title) => {
          const plain = (text) => text.replace(/\\s+/g, ' ').trim();
          for (const heading of document.querySelectorAll('h1, h2')) {
            const walker = document.createTreeWalker(heading, NodeFilter.SHOW_TEXT);
            let own = '';
            while (walker.nextNode()) {
              const node = walker.currentNode;
              own += ours.get(node) === node.nodeValue ? originals.get(node) : node.nodeValue;
            }
            own = plain(own);
            if (own.length * 2 > title.length && plain(title).startsWith(own)) return plain(heading.textContent);
          }
          return title;
        },
        restore: () => {
          stop();
          for (const node of written) { if (ours.get(node) === node.nodeValue && originals.has(node)) node.nodeValue = originals.get(node); }
          written = new Set();
          empty();
          roots.clear();
          nodes = [];
          expected = [];
          originals = new WeakMap();
          ours = new WeakMap();
          document.documentElement.removeAttribute('data-zigzag-translated');
        },
      };
    })();
    """
}

private extension Dictionary {
    func mapKeys<T: Hashable>(_ transform: (Key) -> T) -> [T: Value] { Dictionary<T, Value>(uniqueKeysWithValues: map { (transform($0.key), $0.value) }) }
}

// MARK: - Running translations

/// The translations running in a window, one per tab, each on its own: asking for another tab's never makes one
/// already running stale, and asking again for a tab whose translation is running doesn't start a second.
struct TranslationRuns<Key: Hashable, Run: AnyObject> {
    private var runs: [Key: Run] = [:]

    /// Starts `run` for `key`. False, changing nothing, when one is running there already.
    mutating func begin(_ run: Run, for key: Key) -> Bool {
        guard runs[key] == nil else { return false }
        runs[key] = run
        return true
    }

    func run(for key: Key) -> Run? { runs[key] }

    /// Whether `run` is still the one for `key`: an answer from one that ended (gave up, its page went) changes nothing.
    func isCurrent(_ run: Run, for key: Key) -> Bool { runs[key] === run }

    /// Ends `run`. False when it wasn't the current one, so it's ended only once.
    @discardableResult
    mutating func end(_ run: Run, for key: Key) -> Bool {
        guard runs[key] === run else { return false }
        runs[key] = nil
        return true
    }

    var all: [Run] { Array(runs.values) }
}

extension PageTranslator {
    /// Site pages only: never Zigzag's own pages (History and Settings list titles in other languages) or error
    /// pages.
    nonisolated static func readsLanguage(of url: URL?, errorPage: Bool) -> Bool {
        guard let scheme = url?.scheme?.lowercased(), !errorPage else { return false }
        return ["http", "https", "file"].contains(scheme)
    }

    /// Whether an offer made for `offeredFor` still applies: same page (a `#` jump counts), still foreign, not yet
    /// translated.
    nonisolated static func offerStands(offeredFor: URL?, now: URL?, foreign: Bool, translated: Bool) -> Bool {
        guard foreign, !translated, let offeredFor, let now else { return false }
        func page(_ url: URL) -> String {
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            parts?.fragment = nil
            return parts?.string ?? url.absoluteString
        }
        return page(offeredFor) == page(now)
    }

    /// Whether a browser window's tab's translation toasts show: only while it's the tab you're on.
    static func isInView(_ tab: AnyObject, selected: AnyObject?) -> Bool { selected === tab }
}

/// Translations made so far, kept until Zigzag quits, so text met again (a site's menus on its next page, a page
/// translated again) goes straight in. A private tab keeps its own, gone with its translation.
final class TranslationMemory {
    static let shared = TranslationMemory()

    struct Key: Hashable {
        let source: String, target: String, text: String

        init(_ text: String, from source: Locale.Language, to target: Locale.Language) {
            self.source = source.minimalIdentifier
            self.target = target.minimalIdentifier
            self.text = text
        }
    }

    private static let limit = 5000
    private var known: [Key: String] = [:]

    subscript(key: Key) -> String? {
        get { known[key] }
        set {
            if known.count >= Self.limit { known.removeAll() }
            known[key] = newValue
        }
    }
}

/// The Translation framework hands out sessions through a SwiftUI task, so each translation keeps an invisible host
/// for it, in its window. It also gives macOS a window to show its own "download this language?" prompt on.
@MainActor
final class TranslationHost {
    private let model = Model()
    let view: NSView

    init() {
        view = NSHostingView(rootView: HostView(model: model))
        view.frame = .zero
    }

    /// Stops it between batches: nothing more is put in the page, and the completion isn't called.
    func cancel() {
        model.isCancelled = true
        model.job = nil
    }

    /// Translates the pieces of the page in a web view, a language at a time, into `target`. `pieces` are the
    /// page's text as `PageTranslator.text(in:)` read it, and each group names the pieces in one language.
    /// Text in `memory` goes straight in, and other text is translated once however often it's on the page.
    /// Calls back with what happened.
    func translate(_ webView: WKWebView, pieces: [String], shown: Set<Int> = [], groups: [PageTranslator.Group], into target: Locale.Language,
                   memory: TranslationMemory = TranslationMemory(), samePage: (() -> Bool)? = nil,
                   progress: @escaping (Double) -> Void, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let first = groups.first else { completion(.success(())); return }
        let url = webView.url
        let samePage = samePage ?? { [weak webView] in webView?.url == url }
        #if DEBUG
        if PageTranslator.fakesTranslation {
            fake(webView, pieces: pieces, shown: shown, groups: groups, into: target, samePage: samePage, progress: progress, completion: completion)
            return
        }
        #endif
        model.job = Job(webView: webView, samePage: samePage, pieces: pieces, shown: shown, groups: groups, target: target, memory: memory,
                        total: groups.reduce(0) { $0 + $1.pieces.count }, progress: progress, completion: completion)
        model.start(from: first.source, to: target)
    }

    #if DEBUG
    /// The same batches, a moment apart, each piece marked "[en]".
    private func fake(_ webView: WKWebView, pieces: [String], shown: Set<Int>, groups: [PageTranslator.Group], into target: Locale.Language,
                      samePage: @escaping () -> Bool, progress: @escaping (Double) -> Void, completion: @escaping (Result<Void, Error>) -> Void) {
        let total = groups.reduce(0) { $0 + $1.pieces.count }
        Task { @MainActor [weak self, weak webView] in
            var done = 0
            for group in groups {
                for chunk in PageTranslator.batches(group.pieces, pieces: pieces, shown: shown) {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard let self, !self.model.isCancelled else { return }
                    guard let webView, samePage() else { completion(.failure(Cancelled())); return }
                    await PageTranslator.apply(Dictionary(uniqueKeysWithValues: chunk.map { ($0, "[en] " + pieces[$0]) }), in: webView, into: target)
                    done += chunk.count
                    progress(Double(done) / Double(max(total, 1)))
                }
            }
            completion(.success(()))
        }
    }
    #endif

    /// The page went away before it was done: navigated elsewhere, or its tab closed.
    struct Cancelled: Error {}

    struct Job {
        weak var webView: WKWebView?
        /// Whether it's still the page it was asked for: a different page in the same web view is never translated by it.
        let samePage: () -> Bool
        let pieces: [String]
        let shown: Set<Int>
        let groups: [PageTranslator.Group]
        let target: Locale.Language
        let memory: TranslationMemory
        let total: Int
        /// The group being translated now, and how many pieces are done before it.
        var current = 0
        var done = 0
        let progress: (Double) -> Void
        let completion: (Result<Void, Error>) -> Void
    }

    @Observable @MainActor final class Model {
        var configuration: TranslationSession.Configuration?
        @ObservationIgnored var job: Job?
        @ObservationIgnored var isCancelled = false

        /// Runs the task with a session for these languages. The same languages as last time take the same
        /// configuration, invalidated: a new one would equal the last (invalidated just as often) and never run.
        func start(from source: Locale.Language, to target: Locale.Language) {
            if configuration?.source == source, configuration?.target == target {
                configuration?.invalidate()
            } else {
                configuration = TranslationSession.Configuration(source: source, target: target)
            }
        }

        func run(_ session: TranslationSession) async {
            guard !isCancelled, var job else { return }
            self.job = nil
            guard let webView = job.webView, job.samePage() else { job.completion(.failure(Cancelled())); return }
            let group = job.groups[job.current]
            let key = { [job] (text: String) in TranslationMemory.Key(text, from: group.source, to: job.target) }
            // Text already translated goes in now; the rest is asked for once, for every place it's in.
            var known: [Int: String] = [:]
            var places: [String: [Int]] = [:]
            var asking: [Int] = []
            for index in group.pieces where index < job.pieces.count {
                let text = job.pieces[index]
                if let translation = job.memory[key(text)] {
                    known[index] = translation
                } else {
                    if places[text] == nil { asking.append(index) }
                    places[text, default: []].append(index)
                }
            }
            var finished = known.count
            if !known.isEmpty {
                await PageTranslator.apply(known, in: webView, into: job.target)
                if isCancelled { return }
                job.progress(Double(job.done + finished) / Double(max(job.total, 1)))
            }
            do {
                // On-screen text first, in small batches, each put in the page as it comes back.
                for chunk in PageTranslator.batches(asking, pieces: job.pieces, shown: job.shown) {
                    // The framework hands the session to this task alone, and it's used one batch at a time;
                    // its types just aren't marked as safe to pass to the framework's own executor.
                    nonisolated(unsafe) let requests = chunk.compactMap { index in
                        index < job.pieces.count ? TranslationSession.Request(sourceText: job.pieces[index], clientIdentifier: String(index)) : nil
                    }
                    nonisolated(unsafe) let session = session
                    let responses = try await session.translations(from: requests)
                    var translated: [Int: String] = [:]
                    for response in responses {
                        guard let id = response.clientIdentifier.flatMap(Int.init), id < job.pieces.count else { continue }
                        let text = job.pieces[id]
                        job.memory[key(text)] = response.targetText
                        for place in places[text] ?? [] { translated[place] = response.targetText }
                    }
                    // Cancelled meanwhile: quietly, with nothing more put in the page.
                    if isCancelled { return }
                    guard job.samePage() else { throw Cancelled() }
                    await PageTranslator.apply(translated, in: webView, into: job.target)
                    finished += chunk.reduce(0) { $0 + (places[job.pieces[$1]]?.count ?? 0) }
                    job.progress(Double(job.done + finished) / Double(max(job.total, 1)))
                }
            } catch {
                job.completion(.failure(error))
                return
            }
            job.done += group.pieces.count
            job.current += 1
            guard job.current < job.groups.count else { job.completion(.success(())); return }
            // The next language takes a session of its own: the task runs again with it.
            let next = job.groups[job.current].source
            self.job = job
            start(from: next, to: job.target)
        }
    }

    private struct HostView: View {
        @Bindable var model: Model
        var body: some View {
            Color.clear
                .frame(width: 1, height: 1)
                .translationTask(model.configuration) { session in await model.run(session) }
        }
    }
}
