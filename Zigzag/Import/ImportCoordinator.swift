import AppKit
import UniformTypeIdentifiers
import WebKit

/// "Bring your stuff from another browser": finds the browsers on this Mac, imports what the person picks,
/// merges with what's already here, and says plainly what came over and what couldn't.
@MainActor
enum ImportCoordinator {
    enum Kind: Hashable, Sendable {
        case chromium(ChromiumImporter.Browser)
        case firefox(FirefoxImporter.Browser)
        case safari
        case orion(OrionImporter.Browser)
        /// A CSV, bookmarks HTML or Safari export zip.
        case file(URL)
        /// Another Zigzag profile: its bookmarks.
        case profile(UUID)
    }

    struct Source: Identifiable, Hashable {
        let kind: Kind
        let name: String
        let bundleID: String?
        var id: String { name }
        var isProfile: Bool { if case .profile = kind { true } else { false } }

        /// The browser's real icon, from the app on this Mac.
        var icon: NSImage {
            if case .profile(let id) = kind, let info = Library.shared.directory.profile(id) { return ProfileSheets.tile(for: info, side: Tokens.Space.x8) }
            if let bundleID, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return NSWorkspace.shared.icon(forFile: app.path)
            }
            // Icon from the file's type.
            if case .file(let url) = kind, let type = UTType(filenameExtension: url.pathExtension) { return NSWorkspace.shared.icon(for: type) }
            return NSWorkspace.shared.icon(for: .commaSeparatedText)
        }

        /// What can come over from it.
        var offers: Choice {
            switch kind {
            // Only Chrome and its kin share a store with Zigzag: Firefox's and Safari's extensions come from their own.
            case .chromium(let browser) where browser.name == "Arc" || browser.name == "Dia": [.passwords, .bookmarks, .history, .tabs, .openTabs, .signIns, .extensions]
            // Passwords and most sign-ins need the browser's Keychain item; without one known, they stay behind.
            case .chromium(let browser) where browser.safeStorage == nil: [.bookmarks, .history, .extensions]
            case .chromium: [.passwords, .bookmarks, .history, .signIns, .extensions]
            case .firefox: [.passwords, .bookmarks, .history, .signIns]
            // Safari's cookies sit behind Full Disk Access, and a file holds none: nothing to offer.
            case .safari: [.passwords, .bookmarks, .history]
            // Orion's passwords are in its own Keychain (a note says how to export them); its sign-ins, like
            // Safari's, aren't in a file Zigzag reads. Its Chrome Web Store extensions come from the same store.
            case .orion: [.passwords, .bookmarks, .history, .extensions]
            // A Zigzag backup brings what it holds; its settings only when asked.
            case .file(let url) where ZigzagBackup.isBackup(url): [.bookmarks, .history, .tabs, .openTabs, .settings]
            case .file: [.passwords, .bookmarks, .history]
            case .profile: [.bookmarks]
            }
        }
    }

    struct Choice: OptionSet, Hashable {
        let rawValue: Int
        static let passwords = Choice(rawValue: 1)
        static let bookmarks = Choice(rawValue: 2)
        static let history = Choice(rawValue: 4)
        /// Arc's spaces and pinned tabs. Its Favorites come with `bookmarks`.
        static let tabs = Choice(rawValue: 8)
        /// The sites you're signed in to there, so you stay signed in here.
        static let signIns = Choice(rawValue: 16)
        /// Its extensions from the Chrome Web Store, added here from the store after one question.
        static let extensions = Choice(rawValue: 32)
        /// Each of Arc's spaces' open tabs (Today's, not pinned), which wait to load until clicked.
        static let openTabs = Choice(rawValue: 64)
        /// A Zigzag backup's settings, in place of the ones here.
        static let settings = Choice(rawValue: 128)

        /// What trying again after these problems should run: just the parts that failed, or everything.
        static func retrying(_ problems: [ImportProblem], else all: Choice) -> Choice {
            // Extensions are asked about once, for every browser together: never again from one browser's Try Again,
            // unless macOS kept all of its files private, so none were found.
            let wasPrivate = problems.contains { $0.fix == .fullDiskAccess && $0.retries == 0 }
            let all = wasPrivate ? all : all.subtracting(.extensions)
            let scopes: [Choice] = problems.filter { [.retry, .primaryPassword, .fullDiskAccess].contains($0.fix) }
                .map { $0.fix == .primaryPassword ? Choice.passwords : Choice(rawValue: $0.retries) }
            guard !scopes.isEmpty, !scopes.contains(where: { $0.isEmpty }) else { return all }
            var union: Choice = []
            for scope in scopes { union.formUnion(scope) }
            return union.intersection(all)
        }

        var reading: ChromiumImporter.Choice {
            var choice: ChromiumImporter.Choice = []
            if contains(.passwords) { choice.insert(.passwords) }
            if contains(.bookmarks) { choice.insert(.bookmarks) }
            if contains(.history) { choice.insert(.history) }
            if contains(.signIns) { choice.insert(.cookies) }
            return choice
        }
    }

    /// Browsers on this Mac with something to bring, Arc first, then by how commonly they're switched from.
    static func detectedSources() -> [Source] {
        var sources: [Source] = []
        #if DEBUG
        // A debug copy checked by script (its own data folder or debug channel) lists each browser once, by name:
        // its profiles' names, often email addresses, never show in a capture, even if the run forgot to ask.
        let env = ProcessInfo.processInfo.environment
        let plainNames = ["ZIGZAG_FAKE_BROWSERS", "ZIGZAG_DATA_DIR", "ZIGZAG_DEBUG_CHANNEL"].contains { !(env[$0] ?? "").isEmpty }
        #else
        let plainNames = false
        #endif
        for browser in ChromiumImporter.browsers where ChromiumImporter.isInstalled(browser) {
            // Several profiles: each is its own choice ("Chrome (Work)"), as other browsers' importers do.
            let profiles = browser.name == "Arc" || plainNames ? [] : ChromiumImporter.profileLabels(of: browser)
            if !profiles.isEmpty {
                for (folder, label, display) in profiles {
                    sources.append(Source(kind: .chromium(browser.only(folder, named: display)), name: "\(browser.name) (\(label))", bundleID: browser.bundleID))
                }
            } else {
                sources.append(Source(kind: .chromium(browser), name: browser.name, bundleID: browser.bundleID))
            }
        }
        #if DEBUG
        let realSafari = BrowserFolders.fake == nil
        #else
        let realSafari = true
        #endif
        if realSafari, NSWorkspace.shared.urlForApplication(withBundleIdentifier: SafariImporter.bundleID) != nil {
            sources.append(Source(kind: .safari, name: "Safari", bundleID: SafariImporter.bundleID))
        }
        for browser in FirefoxImporter.browsers where FirefoxImporter.isInstalled(browser) {
            sources.append(Source(kind: .firefox(browser), name: browser.name, bundleID: browser.bundleID))
        }
        if OrionImporter.isInstalled() {
            // Several profiles: each is its own choice ("Orion (Work)"), as Chrome's are.
            let profiles = plainNames ? [] : OrionImporter.profileNames()
            if profiles.count > 1 {
                for (folder, name) in profiles {
                    sources.append(Source(kind: .orion(OrionImporter.Browser().only(folder, named: name)),
                                          name: "\(OrionImporter.name) (\(name))", bundleID: OrionImporter.bundleID))
                }
            } else {
                sources.append(Source(kind: .orion(OrionImporter.Browser()), name: OrionImporter.name, bundleID: OrionImporter.bundleID))
            }
        }
        return sources
    }

    /// Your Zigzag profiles, each a source of its bookmarks: none with only one, never AI Apps.
    static func profileSources(in directory: ProfileDirectory = Library.shared.directory) -> [Source] {
        let yours = directory.all.filter { !$0.isHeadless }
        guard yours.count > 1 else { return [] }
        return yours.map { Source(kind: .profile($0.id), name: "Zigzag (\($0.displayName))", bundleID: nil) }
    }

    /// What the Import window lists: the browsers on this Mac, then your other profiles.
    static func importSources() -> [Source] { detectedSources() + profileSources() }

    /// The sources to start with checked: the browser this person really uses (their default browser, or else
    /// the one used most recently), and every profile of it used in the last three months. Never just whichever
    /// happens to be listed first, which brought over an empty "Default" profile while the real one stayed behind.
    static func suggested(_ sources: [Source]) -> Set<String> {
        let browsers = sources.filter { switch $0.kind { case .file, .profile: false; default: true } }
        guard !browsers.isEmpty else { return [] }
        let used = Dictionary(browsers.map { ($0.id, lastUsed($0)) }, uniquingKeysWith: { a, _ in a })
        let defaultBrowser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        let main: String? = {
            if let defaultBrowser, browsers.contains(where: { $0.bundleID == defaultBrowser }) { return defaultBrowser }
            // Zigzag (or something else) is the default: the browser touched most recently.
            return browsers.max { ((used[$0.id] ?? nil) ?? .distantPast) < ((used[$1.id] ?? nil) ?? .distantPast) }?.bundleID
        }()
        let candidates = browsers.filter { $0.bundleID == main }
        guard !candidates.isEmpty else { return [browsers[0].id] }
        let newest = candidates.compactMap { used[$0.id] ?? nil }.max()
        let picked = candidates.filter { source in
            guard let newest, let date = used[source.id] ?? nil else { return newest == nil }
            return newest.timeIntervalSince(date) < 90 * 24 * 3600
        }
        return Set((picked.isEmpty ? candidates : picked).map(\.id))
    }

    /// When a browser (or one of its profiles) was last used, as far as can be told without reading its data.
    static func lastUsed(_ source: Source) -> Date? {
        let fm = FileManager.default
        func modified(_ url: URL) -> Date? { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date }
        switch source.kind {
        case .chromium(let browser):
            let root = ChromiumImporter.rootURL(of: browser)
            // Chromium notes each profile's last use in Local State.
            if let data = try? Data(contentsOf: root.appendingPathComponent("Local State")),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let profile = json["profile"] as? [String: Any], let cache = profile["info_cache"] as? [String: Any] {
                let folders = browser.profile.map { [$0] } ?? Array(cache.keys)
                let times = folders.compactMap { ((cache[$0] as? [String: Any])?["active_time"] as? Double).map { Date(timeIntervalSince1970: $0) } }
                if let latest = times.max() { return latest }
                if let last = profile["last_used"] as? String, folders.contains(last) { return modified(root.appendingPathComponent("Local State")) }
            }
            return ChromiumImporter.profiles(of: browser).compactMap { modified($0.appendingPathComponent("History")) }.max()
                ?? modified(root.appendingPathComponent("Local State"))
        case .firefox(let browser):
            return FirefoxImporter.profiles(of: browser).compactMap { modified($0.appendingPathComponent("places.sqlite")) }.max()
        case .safari:
            return modified(fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari/History.db"))
        case .orion(let browser):
            return OrionImporter.profiles(of: browser).compactMap { modified($0.appendingPathComponent("history")) }.max()
        case .file, .profile:
            return nil
        }
    }

    nonisolated static func shortProfileName(_ display: String) -> String {
        guard let open = display.firstIndex(of: "("), display.hasSuffix(")") else { return display }
        let name = display[..<open].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? display : name
    }

    nonisolated static func profileEmail(_ display: String) -> String? {
        guard let open = display.firstIndex(of: "("), display.hasSuffix(")") else { return nil }
        return String(display[display.index(after: open)..<display.index(before: display.endIndex)])
    }

    static func fileSource(_ url: URL) -> Source {
        Source(kind: .file(url), name: url.lastPathComponent, bundleID: nil)
    }

    /// What of `choice` macOS asks for the Mac's password for. Only Chrome and its kin keep their passwords and
    /// sign-ins behind a Keychain item.
    static func behindKeychain(_ sources: [Source], _ choice: Choice) -> Choice {
        sources.reduce(into: []) { result, source in
            guard case .chromium(let browser) = source.kind, browser.safeStorage != nil else { return }
            result.formUnion(choice.intersection(source.offers).intersection([.passwords, .signIns]))
        }
    }

    /// What a source holds, counted without decrypting anything: "6 passwords, 57 bookmarks and history".
    /// "Spaces, 6 passwords, history": what a browser holds, in one short line.
    nonisolated private static func sentence(_ parts: [String]) -> String {
        let line = parts.dropFirst().reduce(parts[0]) {
            // Its own key: Chinese joins a list's items with 、, where a comma joins other things.
            String(localized: "import.short-list", defaultValue: "\($0), \($1)",
                   comment: "Joins the items of a short list in the Import window, like “6 passwords, history”.")
        }
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// The previews of a browser macOS keeps private until you allow Zigzag to read it.
    nonisolated static let needsPermission = String(localized: "macOS will need your permission to read it", comment: "Under a browser's name in the Import window's list.")
    nonisolated static let safariNeedsPermission = String(localized: "Bookmarks and history, with your permission",
                                                          comment: "Under Safari's name in the Import window's list: what can come over from it.")

    /// Whether a preview says macOS has to allow reading the browser first.
    static func asksPermission(_ preview: String) -> Bool { preview == needsPermission || preview == safariNeedsPermission }

    /// `extensions`: count the extensions it has that `profile` (left out, the first) doesn't, where they're offered.
    static func preview(_ source: Source, extensions: Bool = false, in profile: Profile? = nil) async -> String {
        let kind = source.kind
        if case .profile(let id) = source.kind {
            let count = await BookmarkExchange.pages(ofProfile: id).count
            return count > 0 ? sentence([String(localized: "\(count) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.")])
                             : String(localized: "Nothing to bring over", comment: "Under a browser's name in the Import window's list.")
        }
        let installed: Set<String>? = extensions ? Set((profile ?? Profiles.shared.default).installs.installedIDs) : nil
        return await Task.detached(priority: .utility) { () -> String in
            let spaces = String(localized: "spaces", comment: "Item in the short list of what a browser holds, in the Import window: Arc's spaces.")
            let history = String(localized: "history", comment: "Item in the short list of what a browser holds, in the Import window: its browsing history.")
            let signIns = String(localized: "sign-ins", comment: "Item in the short list of what a browser holds, in the Import window: the sites it keeps you signed in to.")
            func passwords(_ n: Int) -> String? { n > 0 ? String(localized: "\(n) passwords", comment: "Item in a list of what a browser holds or what came over, in the Import window.") : nil }
            func bookmarks(_ n: Int) -> String? { n > 0 ? String(localized: "\(n) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.") : nil }
            switch kind {
            case .chromium(let browser):
                let profiles = ChromiumImporter.profiles(of: browser)
                let files = profiles.flatMap { p in (["Login Data", "History"] + ChromiumImporter.bookmarkFiles).map { p.appendingPathComponent($0) } }
                if files.contains(where: { FileManager.default.fileExists(atPath: $0.path) && !FileManager.default.isReadableFile(atPath: $0.path) }) {
                    return Self.needsPermission
                }
                let counts = ChromiumImporter.counts(browser)
                let newExtensions = installed.map { ChromiumExtensions.toAdd(ChromiumExtensions.found(in: browser, source: ""), installed: $0).count } ?? 0
                // Short enough for one line in the list: Arc's spaces first, then what's counted.
                let opens = browser.safeStorage != nil
                let parts = [browser.name == "Arc" ? spaces : nil, opens ? passwords(counts.passwords) : nil,
                             bookmarks(counts.bookmarks), counts.history > 0 ? history : nil,
                             opens && SignInImporter.hasAny(chromium: profiles) ? signIns : nil,
                             newExtensions > 0 ? String(localized: "\(newExtensions) extensions", comment: "Item in a list of what a browser holds or what came over, in the Import window.") : nil].compactMap { $0 }
                return parts.isEmpty ? String(localized: "Nothing to bring over", comment: "Under a browser's name in the Import window's list.") : Self.sentence(parts)
            case .firefox(let browser):
                let counts = FirefoxImporter.counts(browser)
                let parts = [passwords(counts.passwords), bookmarks(counts.bookmarks), counts.history > 0 ? history : nil,
                             SignInImporter.hasAny(firefox: FirefoxImporter.profiles(of: browser)) ? signIns : nil].compactMap { $0 }
                return parts.isEmpty ? String(localized: "Nothing to bring over", comment: "Under a browser's name in the Import window's list.") : Self.sentence(parts)
            case .safari:
                return SafariImporter.hasAccess
                    ? String(localized: "Bookmarks and history, no passwords", comment: "Under Safari's name in the Import window's list: what can come over from it.")
                    : Self.safariNeedsPermission
            case .orion(let browser):
                if OrionImporter.isPrivate(browser) { return Self.needsPermission }
                let counts = OrionImporter.counts(browser)
                let newExtensions = installed.map { ChromiumExtensions.toAdd(OrionImporter.extensions(of: browser, source: ""), installed: $0).count } ?? 0
                let parts = [bookmarks(counts.bookmarks), counts.history > 0 ? history : nil,
                             newExtensions > 0 ? String(localized: "\(newExtensions) extensions", comment: "Item in a list of what a browser holds or what came over, in the Import window.") : nil].compactMap { $0 }
                return parts.isEmpty ? String(localized: "Nothing to bring over", comment: "Under a browser's name in the Import window's list.") : Self.sentence(parts)
            case .file(let url):
                return url.lastPathComponent
            case .profile:
                return ""
            }
        }.value
    }

    struct Summary {
        let source: String
        var passwords = 0
        var updatedPasswords = 0
        /// Logins already here whose imported password differed but wasn't known to be newer, so stayed as they were.
        var keptPasswords = 0
        var bookmarks = 0
        var history = 0
        var spaces = 0
        /// Open tabs that came over (Arc's).
        var tabs = 0
        /// Sites whose sign-ins came over.
        var signedInSites = 0
        /// Extensions added from the Chrome Web Store.
        var extensions = 0
        /// Its extensions Zigzag doesn't have yet, waiting for the one question before any is added.
        var foundExtensions: [ChromiumExtensions.Found] = []
        var problems: [ImportProblem] = []
        /// Worth saying, with nothing to fix: the import still went fine.
        var notes: [String] = []

        /// Something came over: anything counted above.
        var broughtAny: Bool { passwords + updatedPasswords + bookmarks + history + spaces + tabs + signedInSites + extensions > 0 }

        /// Adds what an earlier run from the same browser brought: trying again brings only the rest. Its problems
        /// are what this run tried again, and passwords kept and sites signed in to can be the same ones twice.
        mutating func add(earlier: Summary) {
            passwords += earlier.passwords
            updatedPasswords += earlier.updatedPasswords
            keptPasswords = max(keptPasswords, earlier.keptPasswords)
            bookmarks += earlier.bookmarks
            history += earlier.history
            spaces += earlier.spaces
            tabs += earlier.tabs
            signedInSites = max(signedInSites, earlier.signedInSites)
            extensions += earlier.extensions
            notes = earlier.notes + notes.filter { !earlier.notes.contains($0) }
        }

        /// Adds what brought-over history changed, and says when the import rolled back or left pages out over its cap.
        mutating func addHistory(_ result: HistoryImport) {
            history += result.imported
            if result.failed {
                problems.append(ImportProblem(message: String(localized: "Zigzag couldn’t add the history it read, so none of it was imported. Try again.",
                                                              comment: "Problem in the Import window when adding the history failed and nothing was saved."),
                                              fix: .retry, retries: Choice.history.rawValue))
            }
            if result.skipped > 0 {
                notes.append(String(localized: "\(result.skipped) pages were left out because one import brings over up to \(HistoryDatabase.maximumImportRows) pages of history.",
                                    comment: "Note in the Import window when a browser has more history than one import brings over. The first placeholder is how many pages were left out; the second is the limit."))
            }
        }

        /// "Imported 214 passwords and 86 bookmarks from Arc."
        var sentence: String {
            var parts: [String] = []
            if passwords > 0 { parts.append(String(localized: "\(passwords) passwords", comment: "Item in a list of what a browser holds or what came over, in the Import window.")) }
            if bookmarks > 0 { parts.append(String(localized: "\(bookmarks) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.")) }
            if spaces > 0 { parts.append(String(localized: "\(spaces) spaces", comment: "Item in the list of what came over, in the Import window.")) }
            if tabs > 0 { parts.append(String(localized: "\(tabs) open tabs", comment: "Item in the list of what came over, in the Import window: Arc's open tabs.")) }
            if history > 0 { parts.append(String(localized: "\(history) pages of history", comment: "Item in the list of what came over, in the Import window.")) }
            if extensions > 0 { parts.append(String(localized: "\(extensions) extensions", comment: "Item in a list of what a browser holds or what came over, in the Import window.")) }
            var sentences: [String] = []
            if parts.isEmpty {
                sentences.append(!foundExtensions.isEmpty
                    ? String(localized: "Found \(foundExtensions.count) extensions to add from \(source).",
                             comment: "Import window, before the extensions found are added: how many, then a browser's name, like Chrome.")
                    : signedInSites > 0
                    ? String(localized: "Brought over sign-ins for \(signedInSites) sites from \(source).",
                             comment: "Import window, when only sign-ins came over: how many sites, then a browser's name, like Chrome.")
                    : updatedPasswords > 0
                    ? String(localized: "Updated \(updatedPasswords) passwords from \(source).", comment: "Import window: how many passwords were updated, then a browser's name, like Chrome.")
                    : String(localized: "Nothing new to bring over from \(source).", comment: "Import window. The placeholder is a browser's name, like Chrome."))
            } else {
                let list = Words.list(parts)
                sentences.append(String(localized: "Imported \(list) from \(source).",
                                        comment: "Import window: a list like “214 passwords and 86 bookmarks”, then a browser's name, like Chrome."))
                if signedInSites > 0 {
                    sentences.append(String(localized: "Brought over sign-ins for \(signedInSites) sites.", comment: "Import window, after what was imported: how many sites' sign-ins came over."))
                }
            }
            if keptPasswords > 0 {
                sentences.append(String(localized: "Kept \(keptPasswords) passwords already in Zigzag instead of the imported ones.",
                                        comment: "Import window: passwords that stayed as they were because the imported ones weren't known to be newer."))
            }
            return sentences.dropFirst().reduce(sentences[0]) {
                String(localized: "\($0) \($1)", comment: "Joins two sentences, one after the other. Leave out the space if your language doesn't put one between sentences.")
            }
        }
    }

    /// Imports Arc's history per target profile and records the rows it changed, so Undo It can take Arc's history
    /// back like every other browser's.
    static func applyArcHistory(_ byProfile: [UUID?: [(URL, String, Int, Date)]], into profile: Profile,
                                undo: ImportUndo?, summary: inout Summary) async {
        for (profileID, visits) in byProfile {
            let target = profileID.map { Profiles.shared.profile($0) } ?? profile
            let (result, changes) = await target.history.importVisits(visits, recording: undo != nil)
            summary.addHistory(result)
            undo?.record(history: changes, in: target.id)
        }
    }

    /// Imports from one source, reading off the main thread; macOS may prompt along the way (browser password access).
    /// `into` (default: the first profile) gets history, sign-ins, and the new spaces and favorites. Passwords go into
    /// the shared vault. From multi-profile Arc, `into` gets the default profile and the rest map by name
    /// (`ArcImporter.importSidebar`).
    ///
    /// `undo`: what the import writes is recorded in it as it lands, so a stopped import can be taken back.
    static func run(_ source: Source, _ choice: Choice, primaryPassword: String = "", into target: Profile? = nil,
                    undo: ImportUndo? = nil) async -> Summary {
        let choice = choice.intersection(source.offers)
        let profile = target ?? Profiles.shared.default
        var summary = Summary(source: source.name)
        // The profile is held for as long as this writes into it, so it isn't removed meanwhile. One that's
        // already gone gets nothing.
        guard Profiles.shared.hold(profile.id) else {
            summary.problems.append(ImportProblem(message: String(localized: "The profile this was going into has been deleted. Choose another and import again.", comment: "Problem in the Import window, when the profile chosen under Into was deleted before the import ran."),
                                                  fix: .none))
            return summary
        }
        defer { Profiles.shared.done(profile.id) }
        if case .file(let url) = source.kind, ZigzagBackup.isBackup(url) {
            return await ZigzagBackup.restore(url, settings: choice.contains(.settings), undo: undo)
        }
        let reading = choice.reading
        let isArc: Bool = { if case .chromium(let b) = source.kind { return b.name == "Arc" } else { return false } }()

        // Arc's spaces, pinned tabs, favorites, open tabs and history come through its own importer, which knows its
        // sidebar.
        var arcReading = reading
        // Arc profile folders mapped to local profiles; history and sign-ins go there too. Each is held while written,
        // like `profile`.
        var arcProfiles: [String: UUID] = [:]
        var held: Set<UUID> = []
        defer { for id in held { Profiles.shared.done(id) } }
        // Only the parts you chose, each on its own: the sidebar for spaces, Favorites (Arc's bookmarks) and open
        // tabs, history for history.
        if isArc {
            let parts = ArcImporter.Parts(choice)
            // Read and parsed off the main thread: a big library's file runs to tens of megabytes.
            let loaded = !parts.isEmpty || choice.contains(.history) || choice.contains(.signIns) ? await ArcImporter.loadSidebar() : nil
            if !parts.isEmpty {
                let sidebar = { ArcImporter.importSidebar(into: profile.id, parts: parts, from: loaded).result }
                // Spaces and favorites are bookmarks to extensions; open tabs alone aren't.
                let mark = undo?.mark()
                let result = parts.isDisjoint(with: [.spaces, .favorites]) ? sidebar() : Library.shared.importing(into: profile.id, sidebar)
                undo?.record(since: mark)
                summary.spaces = result.spaces
                summary.bookmarks = result.bookmarks
                summary.tabs = result.tabs
                summary.problems += result.problems
                arcProfiles = result.profiles
            } else if choice.contains(.history) || choice.contains(.signIns) {
                // Without the sidebar, only profiles an earlier import created; none are created now.
                arcProfiles = ArcImporter.knownProfiles(from: loaded)
            }
            // Ones mapped to `profile` merge with the rest; deleted ones get nothing.
            arcProfiles = arcProfiles.filter { _, id in
                guard id != profile.id else { return false }
                guard !held.contains(id) else { return true }
                guard Profiles.shared.hold(id) else { return false }
                held.insert(id)
                return true
            }
            if choice.contains(.history) {
                let apart = arcProfiles
                let read = await Task.detached(priority: .userInitiated) { () -> Swift.Result<[UUID?: [(URL, String, Int, Date)]], Error> in
                    Swift.Result { try ArcImporter.readHistory(apart: apart) }
                }.value
                switch read {
                case .success(let byProfile):
                    await applyArcHistory(byProfile, into: profile, undo: undo, summary: &summary)
                case .failure(let error):
                    summary.problems.append(ArcImporter.historyProblem(error))
                }
            }
            arcReading = reading.intersection([.passwords, .cookies])
        }

        // Dia's favorites, pinned tabs and open tabs, into the spaces its profiles' bookmarks go in.
        var diaProblems: [ImportProblem] = []
        if case .chromium(let browser) = source.kind, browser.name == "Dia" {
            let parts = ArcImporter.Parts(choice)
            if !parts.isEmpty {
                let sidebar = { DiaImporter.importSidebar(browser, into: profile.id, parts: parts) }
                let mark = undo?.mark()
                let result = parts.isDisjoint(with: [.spaces, .favorites]) ? sidebar() : Library.shared.importing(into: profile.id, sidebar)
                undo?.record(since: mark)
                summary.spaces += result.spaces
                summary.bookmarks += result.bookmarks
                summary.tabs += result.tabs
                diaProblems = result.problems
            }
        }

        if choice.contains(.extensions), case .chromium(let browser) = source.kind {
            let installed = Set(profile.installs.installedIDs), name = source.name
            summary.foundExtensions = await Task.detached(priority: .userInitiated) {
                ChromiumExtensions.toAdd(ChromiumExtensions.found(in: browser, source: name), installed: installed)
            }.value
        }
        if choice.contains(.extensions), case .orion(let browser) = source.kind {
            let installed = Set(profile.installs.installedIDs), name = source.name
            summary.foundExtensions = await Task.detached(priority: .userInitiated) {
                ChromiumExtensions.toAdd(OrionImporter.extensions(of: browser, source: name), installed: installed)
            }.value
        }

        // Another profile's bookmarks, read from its store here.
        let fromProfile: [BookmarkExchange.Incoming]
        if case .profile(let id) = source.kind, choice.contains(.bookmarks) { fromProfile = await BookmarkExchange.pages(ofProfile: id) } else { fromProfile = [] }

        let kind = source.kind
        let batch: ImportBatch = await Task.detached(priority: .userInitiated) {
            switch kind {
            case .chromium(let browser): return ChromiumImporter.read(browser, isArc ? arcReading : reading)
            case .firefox(let browser): return FirefoxImporter.read(browser, reading, primaryPassword: primaryPassword)
            case .safari: return SafariImporter.read(reading)
            case .orion(let browser): return OrionImporter.read(browser, reading)
            case .profile: return ImportBatch()
            case .file(let url):
                if url.pathExtension.lowercased() == "zip" { return SafariImporter.readExport(url) }
                if ["html", "htm"].contains(url.pathExtension.lowercased()) { return BookmarksHTML.read(url) }
                switch CSVImporter.read(url) {
                case .success(let (_, batch)): return batch
                case .failure: return ImportBatch(problems: [ImportProblem(message: String(localized: "\(url.lastPathComponent) isn’t a password export Zigzag recognizes. Export a CSV from your password manager or browser and choose it.",
                                                                                    comment: "Problem in the Import window. The placeholder is the chosen file's name."),
                                                                  fix: .none)])
                }
            }
        }.value

        summary.problems += batch.problems
        // macOS keeping Dia's data private is said once.
        let saidPrivate = batch.problems.contains { $0.fix == .fullDiskAccess }
        summary.problems += diaProblems.filter { !saidPrivate || $0.fix != .fullDiskAccess }
        if choice.contains(.passwords) { await savePasswords(batch.logins, into: &summary, undo: undo) }
        // Into Bookmarks, as every browser imports them: its bar into the Bookmarks Bar, the rest into Other Bookmarks (#630).
        if choice.contains(.bookmarks), !batch.bookmarks.isEmpty || !fromProfile.isEmpty {
            let pages = batch.bookmarks.map(BookmarkExchange.Incoming.init) + fromProfile
            let added = await BookmarkExchange.importPages(pages, into: profile.id, in: WindowManager.shared.keyController)
            summary.bookmarks += added.count
            undo?.recordBookmarks(profile: profile.id, added: added)
        }
        if choice.contains(.history), !batch.history.isEmpty {
            // Only pages new here count: the same browser again brings nothing new, and says so.
            let (result, changes) = await profile.history.importVisits(batch.history, recording: undo != nil)
            summary.addHistory(result)
            undo?.record(history: changes, in: profile.id)
        }
        // Only ever a profile's own store: private windows each have their own, which nothing imported reaches.
        if choice.contains(.signIns) {
            var applied = SignInImporter.Applied()
            for (target, cookies) in cookieGroups(batch, apart: isArc ? arcProfiles : [:], into: profile.id) {
                let one = await SignInImporter.apply(cookies, to: Profiles.shared.profile(target).store.httpCookieStore)
                applied.sites += one.sites
                applied.cookies += one.cookies
                applied.kept += one.kept
                applied.failed += one.failed
                undo?.record(signIns: one.set, in: target)
            }
            summary.signedInSites = applied.sites
            if let note = SignInImporter.note(unreadable: batch.unreadableCookies + applied.failed,
                                              broughtAny: applied.cookies + applied.kept > 0, from: source.name) {
                summary.notes.append(note)
            }
        }
        return summary
    }

    /// Imported sign-ins per target profile: folders in `apart` to their own, the rest to `into`, which comes first.
    static func cookieGroups(_ batch: ImportBatch, apart: [String: UUID], into: UUID) -> [(profile: UUID, cookies: [SignInImporter.Cookie])] {
        guard !batch.cookies.isEmpty else { return [] }
        var targets = [UUID](repeating: into, count: batch.cookies.count)
        for (folder, ranges) in batch.cookieProfiles {
            guard let id = apart[folder] else { continue }
            for range in ranges { for i in range where i < targets.count { targets[i] = id } }
        }
        var order: [UUID] = [into]
        var groups: [UUID: [SignInImporter.Cookie]] = [:]
        for (cookie, id) in zip(batch.cookies, targets) {
            if !order.contains(id) { order.append(id) }
            groups[id, default: []].append(cookie)
        }
        return order.compactMap { id in groups[id].map { (id, $0) } }
    }

    /// New logins are saved. A login already here is replaced only when the imported password is known to be
    /// newer: a source without dates (a CSV file) never overwrites one. The same login twice in one import (Chrome
    /// keeps it in two files) counts once, the newer copy.
    private static func savePasswords(_ logins: [ImportBatch.Login], into summary: inout Summary, undo: ImportUndo?) async {
        struct Key: Hashable { let origin: Origin; let username: String }
        func when(_ login: ImportBatch.Login) -> Date? { login.changed ?? login.created }
        var newest: [Key: ImportBatch.Login] = [:]
        var order: [Key] = []
        for login in logins {
            guard let origin = Origin(login.url) else { continue }
            let key = Key(origin: origin, username: login.username)
            if let seen = newest[key] {
                if (when(login) ?? .distantPast) > (when(seen) ?? .distantPast) { newest[key] = login }
            } else {
                newest[key] = login
                order.append(key)
            }
        }
        let store = PasswordStore.shared
        // What's here already, looked up once.
        var here: [Key: Credential] = [:]
        // Unreadable (the Keychain locked, or refusing): adding now would put a second copy of every login here.
        guard let existing = try? await store.all() else {
            summary.problems.append(ImportProblem(message: String(localized: "Zigzag couldn’t read the passwords it already has, so it didn’t add any. Try again.", comment: "Problem in the Import window."),
                                                  fix: .retry, retries: Choice.passwords.rawValue))
            return
        }
        for credential in existing { here[Key(origin: credential.origin, username: credential.username)] = credential }
        var changed = false
        var failed = 0
        for key in order {
            guard let login = newest[key] else { continue }
            if var current = here[key] {
                let saved = try? await store.password(for: current.id)
                if saved?.matches(login.password) == true { continue }
                guard let date = when(login), date > current.modified else {
                    // Not known to be newer (a CSV file has no dates): the one here stays, and the summary says so.
                    if saved != nil { summary.keptPasswords += 1 }
                    continue
                }
                let before = current
                current.modified = date
                if (try? await store.replaceImported(current, password: login.password)) != nil {
                    here[key] = current
                    summary.updatedPasswords += 1
                    changed = true
                    if let saved { undo?.record(passwordUpdated: before, was: saved, after: current, now: login.password) }
                    else { undo?.record(passwordUnread: 1) }
                } else {
                    failed += 1
                }
            } else if let added = try? await store.addImported(origin: key.origin, username: key.username, password: login.password,
                                                                notes: login.notes, otpAuth: login.otpAuth,
                                                                created: login.created ?? Date(), modified: when(login) ?? Date()) {
                here[key] = added
                summary.passwords += 1
                changed = true
                undo?.record(passwordAdded: added)
            } else {
                failed += 1
            }
        }
        if changed {
            await store.announceChanges()
            // Passwords brought over are meant to be used: Zigzag keeps offering them even with a password-manager
            // extension added (until you turn that off yourself).
            UserDefaults.standard.set(true, forKey: Autofill.importedKey)
            UserDefaults.standard.set(Date(), forKey: Autofill.importedAtKey)
        }
        if failed > 0 {
            summary.problems.append(ImportProblem(message: String(localized: "\(failed) passwords couldn’t be saved. Try again.", comment: "Problem in the Import window: how many passwords couldn't be saved."),
                                                  fix: .retry, retries: Choice.passwords.rawValue))
        }
    }

    /// The space one of Dia's profiles goes into, on `target`, and the name to make it with when there's none yet. Only ever a space an import made: one of yours with the same name is left alone.
    ///
    /// - The space made for that profile before, found by the profile it keeps (renamed or not).
    /// - Else one an earlier version made for it, known by its name then ("From Chrome (Work)").
    /// - Else none: a new one, named after the profile ("Work"), or "From Chrome (Work)" when a space has that name.
    ///
    /// Bookmarks from a browser of one profile (`from` nil) go into "From Chrome", as they always have.
    static func placement(for from: ImportBatch.BrowserProfile?, source: String, in spaces: [SpaceInfo], on target: UUID,
                          profileOf: (UUID) -> UUID) -> (space: SpaceInfo?, name: String) {
        func fromName(_ name: String) -> String {
            String(localized: "From \(name)", comment: "Name of the space imported bookmarks go into. The placeholder is a browser's name: From Chrome.")
        }
        let here = spaces.filter { profileOf($0.id) == target }
        guard let from else {
            let name = fromName(source)
            return (here.first { $0.name == name && $0.importedFrom == nil }, name)
        }
        if let space = here.first(where: { $0.importedFrom == from.key }) { return (space, space.name) }
        let earlier = fromName("\(from.browser) (\(from.name))")
        let older = Set([earlier] + (from.display.map { [fromName("\(from.browser) (\($0))")] } ?? []))
        if let space = here.first(where: { $0.importedFrom == nil && older.contains($0.name) }) { return (space, space.name) }
        return (nil, spaces.contains { $0.name == from.name } ? earlier : from.name)
    }
}
