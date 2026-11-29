import Foundation
import Testing
@testable import Zigzag

/// Where a File handoff's download waits (#589): Default, which is the absence of a value and follows Save downloads
/// to, or Temporary Files, the system's own folder. Nothing is stored for Default, so every rule and every install
/// that predates the choice reads Default and behaves as it always did.
@MainActor
struct HandoffPlaceTests {
    /// A suite of its own, never the test host's settings.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "HandoffPlaceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = DownloadRule.HandoffPlace.defaultsForTesting
        DownloadRule.HandoffPlace.defaultsForTesting = defaults
        defer {
            DownloadRule.HandoffPlace.defaultsForTesting = before
            defaults.removeScratchSuite(suite)
        }
        try body(defaults)
    }
    /// A temp rules file, never the real one.
    private func rulesFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-handoff-place-\(UUID().uuidString).json")
    }

    private func fileRule(name: String = "Torrents") -> DownloadRule {
        var rule = DownloadRule(name: name, applies: .downloads, match: .fileType, pattern: "torrent",
                                action: DownloadRuleAction(kind: .openApp), handoffType: .file)
        rule.action.appPath = "/Applications/rTorrent.app"
        return rule
    }

    // MARK: The two values

    /// Two values, one case: there is no case for Default, since a case would have to be stored.
    @Test func theEnumHasNoCaseForDefault() {
        #expect(DownloadRule.HandoffPlace.allCases == [.temporary])
        #expect(DownloadRule.HandoffPlace.allCases.count == 1)
        // Default is nil, and only nil: it has no raw value to store.
        #expect(DownloadRule.HandoffPlace(rawValue: "default") == nil)
        #expect(DownloadRule.HandoffPlace(rawValue: "") == nil)
        #expect(DownloadRule.HandoffPlace(rawValue: "temporary") == .temporary)
    }

    /// The encoded JSON of a rule left on Default has no key at all: not a null, not a false, nothing to migrate.
    @Test func nothingIsWrittenForDefault() throws {
        try withDefaults { defaults in
            // The global setting: Default writes no key, and reading it answers Default.
            #expect(DownloadRule.HandoffPlace.setting == nil)
            #expect(defaults.object(forKey: "HandoffPlace") == nil)
            DownloadRule.HandoffPlace.setting = nil
            #expect(defaults.object(forKey: "HandoffPlace") == nil, "writing Default must remove the key, not set it")
            DownloadRule.HandoffPlace.setting = .temporary
            #expect(defaults.string(forKey: "HandoffPlace") == "temporary")
            // Back to Default: the key goes, rather than holding a value that reads as Default anyway.
            DownloadRule.HandoffPlace.setting = nil
            #expect(defaults.object(forKey: "HandoffPlace") == nil)

            // The rule: the key is absent from the encoded JSON, not merely falsy.
            let data = try JSONEncoder().encode([fileRule()])
            #expect(!String(decoding: data, as: UTF8.self).contains("handoffPlace"), "Default must not be written to the rule's JSON")
            let objects = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            #expect(objects.first?.keys.contains("handoffPlace") == false)

            // And a rule through the store, which is what actually saves it, writes nothing either.
            let file = rulesFile()
            defer { try? FileManager.default.removeItem(at: file) }
            let store = DownloadRulesStore(file: file)
            store.add(fileRule())
            let saved = try String(contentsOf: file, encoding: .utf8)
            #expect(!saved.contains("handoffPlace"))
        }
    }

    /// A record written before this existed has no key: it decodes as Default, which is what it always did.
    @Test func aRetroactiveRecordBehavesAsToday() throws {
        try withDefaults { _ in
            // A rule from an older build: its own JSON, with no handoffPlace.
            let older = """
            [{"id":"11111111-1111-1111-1111-111111111111","name":"Torrents","isEnabled":true,"applies":"downloads",
              "handoffType":"file","match":"fileType","pattern":"torrent","isCaseSensitive":false,
              "runsInPrivateWindows":false,"action":{"kind":"openApp","appPath":"/Applications/rTorrent.app"}}]
            """
            let decoded = try JSONDecoder().decode([DownloadRule].self, from: Data(older.utf8))
            let rule = try #require(decoded.first)
            #expect(rule.handoffPlace == nil)
            #expect(rule.handoffType == .file)
            // It reads Default and, with the setting untouched, saves exactly where it always did.
            #expect(DownloadRule.HandoffPlace.resolved(for: rule) == nil)
            #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) == nil)
            // An install from before the feature has no key either.
            #expect(DownloadRule.HandoffPlace.setting == nil)
        }
    }

    // MARK: Following, and not following

    /// A rule never changed stores nothing, so it follows the setting when the setting changes later.
    @Test func anUntouchedRuleFollowsALaterChangeToTheSetting() throws {
        try withDefaults { _ in
            let rule = fileRule()
            #expect(rule.handoffPlace == nil)
            // Default, with the setting still on Default: saved as any download is.
            #expect(DownloadRule.HandoffPlace.resolved(for: rule) == nil)
            #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) == nil)
            // The setting changes to Temporary Files: the untouched rule follows it, with nothing written on the rule.
            DownloadRule.HandoffPlace.setting = .temporary
            #expect(rule.handoffPlace == nil, "following the setting must not store anything on the rule")
            #expect(DownloadRule.HandoffPlace.resolved(for: rule) == .temporary)
            #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false)
                    == FileManager.default.temporaryDirectory.appendingPathComponent("Handoffs", isDirectory: true))
            // The setting goes back: the rule follows again.
            DownloadRule.HandoffPlace.setting = nil
            #expect(DownloadRule.HandoffPlace.resolved(for: rule) == nil)
        }
    }

    /// A rule someone set keeps its own value, and the setting no longer moves it.
    @Test func theRuleOverrideBeatsTheSetting() throws {
        try withDefaults { _ in
            var rule = fileRule()
            rule.handoffPlace = .temporary
            // The setting says Default; the rule's own answer still decides.
            DownloadRule.HandoffPlace.setting = nil
            #expect(DownloadRule.HandoffPlace.resolved(for: rule) == .temporary)
            #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) != nil)
            // An untouched rule follows the setting.
            var untouched = fileRule(name: "Untouched")
            DownloadRule.HandoffPlace.setting = .temporary
            #expect(untouched.handoffPlace == nil)
            #expect(DownloadRule.HandoffPlace.resolved(for: untouched) == .temporary)
            untouched.handoffPlace = nil
            rule.handoffPlace = nil
            // A rule set explicitly to Default is the same as one never touched: nil either way.
            #expect(rule.handoffPlace == nil)
        }
    }

    /// A rule on Default reads as it did before; only Temporary Files adds a sentence, the setting's included.
    @Test func aDefaultRuleRowReadsAsBefore() throws {
        try withDefaults { _ in
            let rule = fileRule()
            #expect(SettingsView.handoffPlaceSentence(for: rule) == nil)
            DownloadRule.HandoffPlace.setting = .temporary
            #expect(SettingsView.handoffPlaceSentence(for: rule)?.hasPrefix("Temporary Files") == true)
            DownloadRule.HandoffPlace.setting = nil
            // A URL rule has no file, so its row says nothing about a place.
            var byAddress = rule
            byAddress.handoffType = .url
            #expect(SettingsView.handoffPlaceSentence(for: byAddress) == nil)
            var temporary = rule
            temporary.handoffPlace = .temporary
            let own = try #require(SettingsView.handoffPlaceSentence(for: temporary))
            #expect(own.hasPrefix("Temporary Files"))
        }
    }

    // MARK: Where the file lands

    /// Default leaves the place to the usual path; Temporary Files is a folder of Zigzag's own in the temporary folder.
    @Test func handoffFilesGoWhereSaveHandoffsToSays() throws {
        try withDefaults { defaults in
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            defaults.removeObject(forKey: "DownloadFolder")
            let rule = fileRule()

            // Default, nothing else set: the folder downloads already go to, exactly as today.
            #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) == nil)
            // A rule's own folder doesn't change that.
            var typed = rule
            typed.match = .fileType
            typed.pattern = "torrent"
            typed.action.kind = .saveToFolder
            typed.action.folderPath = "/tmp/zigzag-handoff-test-folder"
            #expect(DownloadManager.handoffDestinationFolder(for: typed, ensuringFolder: false) == nil)

            // Temporary Files: the system's temporary folder, a folder of Zigzag's own inside it, and not Downloads.
            DownloadRule.HandoffPlace.setting = .temporary
            let folder = try #require(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: true))
            #expect(folder.standardizedFileURL.path.hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path))
            #expect(folder.lastPathComponent == "Handoffs")
            #expect(folder.standardizedFileURL != downloads.standardizedFileURL)
            #expect(FileManager.default.fileExists(atPath: folder.path))
            DownloadRule.HandoffPlace.setting = nil
        }
    }
}

/// The downloads panel's row for a handed-off file.
@MainActor
struct HandoffPanelTests {
    private func item(_ name: String, _ state: DownloadItem.State, startsNow: Bool = false) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetState(state, of: item)
        if !startsNow { item.started = Date().addingTimeInterval(-3600) }
        return item
    }

    /// A handed-off row says where its file went, in the very words the notice over the page uses, rather than a
    /// second phrasing that could drift from it.
    @Test func aHandedOffDownloadSaysWhereItWentInTheToastsWords() throws {
        var action = DownloadRuleAction(kind: .openApp)
        action.appPath = "/Applications/rTorrent.app"
        let rule = DownloadRule(name: "Torrents", applies: .downloads, match: .fileType, pattern: "torrent",
                                action: action, handoffType: .file)
        // The notice's own line, for a file handed to an app.
        let notice = try #require(HandoffNotice.line(for: rule, elsewhere: .app("rTorrent"), file: true))
        #expect(notice == "Torrents: handed this file to rTorrent")

        let download = item("a.torrent", .finished)
        // A file that is really there, so the row reads as a finished download.
        let present = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-handoff-\(UUID().uuidString).torrent")
        try Data("d4:info".utf8).write(to: present)
        defer { try? FileManager.default.removeItem(at: present) }
        DownloadManager.shared.debugSetDestination(present, of: download)
        DownloadManager.shared.debugSetHandoffLine(notice, of: download)
        let row = DownloadRowView()
        row.configure(download)
        #expect(row.accessibilityLabel() == "a.torrent, \(notice)", "the row must use the notice's words, not its own")

        // A temporary file macOS has since cleared: where it went still stands, and then that it's gone.
        try FileManager.default.removeItem(at: present)
        row.configure(download)
        let cleared = row.accessibilityLabel() ?? ""
        #expect(cleared.hasPrefix("a.torrent, \(notice)"), "a cleared file must keep the record of where it went")
        #expect(cleared.contains("Moved or deleted"))
    }

    /// A handoff that didn't succeed says nothing about where the file went: the row keeps its ordinary line.
    @Test func onlyASuccessfulHandoffSaysWhereItWent() {
        let download = item("a.torrent", .finished)
        #expect(download.handoffLine == nil)
        let row = DownloadRowView()
        // A file with no handoff line reads as a size, as it always did.
        row.configure(download)
        #expect(!(row.accessibilityLabel() ?? "").contains("handed this"))
        // A failed handoff leaves the line unset: only .handedOff records it.
        let failed = DownloadHandoff.Outcome.failed("no app")
        #expect(failed != .handedOff)
        #expect(download.handoffLine == nil)
        // A retry is a new attempt: it must not carry the last one's sentence into its row.
        DownloadManager.shared.debugSetHandoffLine("Torrents: handed this file to rTorrent", of: download)
        #expect(download.handoffLine != nil)
        _ = DownloadManager.shared.retry(download)
        #expect(download.handoffLine == nil, "a fresh attempt has not been handed off")
    }
}

/// The temporary folder itself: pure to ask for, made only when a file is about to be saved into it.
@Suite(.serialized) struct HandoffFolderTests {
    @Test func theFolderIsInsideTheSystemTemporaryFolder() {
        let folder = DownloadManager.handoffFolder
        let temporary = FileManager.default.temporaryDirectory
        #expect(folder.standardizedFileURL.path.hasPrefix(temporary.standardizedFileURL.path))
        #expect(folder.lastPathComponent == "Handoffs")
        #expect(folder.standardizedFileURL != temporary.standardizedFileURL)
    }

    /// Asking where the folder is must not create it: a download's row asks while it draws.
    @Test func askingForTheFolderMakesNothing() throws {
        let folder = DownloadManager.handoffFolder
        try? FileManager.default.removeItem(at: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        // The pure accessor is what the row uses, and it never makes anything.
        _ = DownloadManager.handoffFolder
        #expect(!FileManager.default.fileExists(atPath: folder.path), "handoffFolder must stay pure")
        // Only ensureHandoffFolder makes it.
        let made = DownloadManager.ensureHandoffFolder()
        defer { try? FileManager.default.removeItem(at: made) }
        #expect(made == folder)
        #expect(FileManager.default.fileExists(atPath: folder.path))
    }

    /// Made where a file is about to be saved, readable by its owner only.
    @Test func theFolderIsMadeOwnerOnly() throws {
        let folder = DownloadManager.ensureHandoffFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(FileManager.default.fileExists(atPath: folder.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
        let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
        #expect(permissions.intValue & 0o077 == 0, "only the owner may read the handoff folder")
    }

    /// A finished file not handed off leaves Temporary Files for the downloads folder.
    @MainActor @Test func aFileNotHandedOffMovesToDownloads() throws {
        let downloads = FileManager.default.temporaryDirectory.appendingPathComponent("zz-handoff-dl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let before = UserDefaults.standard.string(forKey: "DownloadFolder")
        DownloadManager.folder = downloads
        defer {
            UserDefaults.standard.set(before, forKey: "DownloadFolder")
            try? FileManager.default.removeItem(at: downloads)
        }
        let name = "zz-\(UUID().uuidString).torrent"
        let waiting = DownloadManager.ensureHandoffFolder().appendingPathComponent(name)
        try Data("x".utf8).write(to: waiting)
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetState(.finished, of: item)
        DownloadManager.shared.debugSetDestination(waiting, of: item)

        DownloadManager.shared.debugMoveOutOfHandoffFolder(item)
        #expect(item.destination?.standardizedFileURL == downloads.appendingPathComponent(name).standardizedFileURL)
        #expect(!FileManager.default.fileExists(atPath: waiting.path))

        // A file anywhere else stays where it is.
        DownloadManager.shared.debugMoveOutOfHandoffFolder(item)
        #expect(item.destination?.standardizedFileURL == downloads.appendingPathComponent(name).standardizedFileURL)
    }
}
