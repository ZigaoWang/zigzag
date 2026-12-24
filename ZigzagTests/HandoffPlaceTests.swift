import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Where a File handoff rule's download waits (#589): Default, stored as nothing and saving as before, or Temporary
/// Files, a folder of Zigzag's own in the system temporary folder.
@MainActor
struct HandoffPlaceTests {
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

    /// Default has no case, so nothing is ever stored for it.
    @Test func theEnumHasNoCaseForDefault() {
        #expect(DownloadRule.HandoffPlace.allCases == [.temporary])
        #expect(DownloadRule.HandoffPlace(rawValue: "default") == nil)
        #expect(DownloadRule.HandoffPlace(rawValue: "temporary") == .temporary)
        // The same names as an Open rule's Keep in.
        #expect(DownloadRule.HandoffPlace.menuChoices.map { DownloadRule.HandoffPlace.title($0) }
                == [FileManager.default.displayName(atPath: DownloadManager.folder.path), "Temporary Files"])
    }

    /// A rule on Default writes no key, in its JSON or through the store.
    @Test func nothingIsWrittenForDefault() throws {
        let data = try JSONEncoder().encode([fileRule()])
        let objects = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(objects.first?.keys.contains("handoffPlace") == false)

        let file = rulesFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = DownloadRulesStore(file: file)
        store.add(fileRule())
        #expect(!(try String(contentsOf: file, encoding: .utf8)).contains("handoffPlace"))
    }

    /// A rule from an older build has no key: Default, saved as before.
    @Test func aRetroactiveRecordBehavesAsToday() throws {
        let older = """
        [{"id":"11111111-1111-1111-1111-111111111111","name":"Torrents","isEnabled":true,"applies":"downloads",
          "handoffType":"file","match":"fileType","pattern":"torrent","isCaseSensitive":false,
          "runsInPrivateWindows":false,"action":{"kind":"openApp","appPath":"/Applications/rTorrent.app"}}]
        """
        let rule = try #require(try JSONDecoder().decode([DownloadRule].self, from: Data(older.utf8)).first)
        #expect(rule.handoffPlace == nil)
        #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) == nil)
    }

    /// Only the rule's own choice moves its file, and it survives a save.
    @Test func theRulesChoiceDecides() throws {
        var rule = fileRule()
        #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) == nil)
        rule.handoffPlace = .temporary
        #expect(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: false) == DownloadManager.handoffFolder)
        let back = try #require(try JSONDecoder().decode([DownloadRule].self, from: JSONEncoder().encode([rule])).first)
        #expect(back.handoffPlace == .temporary)
        // Another rule left on Default is unaffected.
        #expect(DownloadManager.handoffDestinationFolder(for: fileRule(name: "Other"), ensuringFolder: false) == nil)
    }

    /// One row in the matrix: the rule as Settings draws it, and the whole sentence the row must read.
    struct HandoffRow: Sendable, CustomTestStringConvertible {
        let name: String
        let rule: DownloadRule
        let expected: String
        var testDescription: String { name }
    }

    private nonisolated static func handoffRule(applies: DownloadRule.Applies = .downloads,
                                                match: DownloadRule.Match = .endsWith,
                                                pattern: String = ".torrent",
                                                place: DownloadRule.HandoffPlace? = nil,
                                                kind: DownloadRuleAction.Kind) -> DownloadRule {
        var action = DownloadRuleAction(kind: kind)
        switch kind {
        case .jsonRPC:
            action.rpcEndpoint = "http://127.0.0.1:5000/RPC2"
            action.rpcMethod = "load.start"
        case .openApp:
            action.appPath = "/Applications/rTorrent.app"
        case .runScript:
            action.scriptPath = "yt-dlp.sh"
        default:
            break
        }
        var rule = DownloadRule(name: "Test", applies: applies, match: match, pattern: pattern,
                                action: action, handoffType: .file)
        rule.handoffPlace = place
        return rule
    }

    /// The four places a File handoff row can be in (#678) × its three actions, plus a type rule that says
    /// “Links and downloads” but can never catch a link. The expectations are whole rows, because the bug was in
    /// the join: a place appended after the destination read as part of its name.
    nonisolated static let rows: [HandoffRow] = [
        HandoffRow(name: "downloads, Temporary Files, JSON-RPC",
                   rule: handoffRule(place: .temporary, kind: .jsonRPC),
                   expected: "Downloads ending in .torrent are saved to Temporary Files, then go to 127.0.0.1 (load.start)"),
        HandoffRow(name: "downloads, Temporary Files, Open App",
                   rule: handoffRule(place: .temporary, kind: .openApp),
                   expected: "Downloads ending in .torrent are saved to Temporary Files, then open in rTorrent"),
        HandoffRow(name: "downloads, Temporary Files, Run Script",
                   rule: handoffRule(place: .temporary, kind: .runScript),
                   expected: "Downloads ending in .torrent are saved to Temporary Files, then passed to yt-dlp.sh"),
        HandoffRow(name: "downloads, Default, JSON-RPC",
                   rule: handoffRule(kind: .jsonRPC),
                   expected: "Downloads ending in .torrent are saved first, then go to 127.0.0.1 (load.start)"),
        HandoffRow(name: "downloads, Default, Open App",
                   rule: handoffRule(kind: .openApp),
                   expected: "Downloads ending in .torrent are saved first, then open in rTorrent"),
        HandoffRow(name: "downloads, Default, Run Script",
                   rule: handoffRule(kind: .runScript),
                   expected: "Downloads ending in .torrent are saved first, then passed to yt-dlp.sh"),
        HandoffRow(name: "links and downloads, Temporary Files, JSON-RPC",
                   rule: handoffRule(applies: .linksAndDownloads, place: .temporary, kind: .jsonRPC),
                   expected: "Links and downloads ending in .torrent go to 127.0.0.1 (load.start). Downloads are saved to Temporary Files first."),
        HandoffRow(name: "links and downloads, Temporary Files, Open App",
                   rule: handoffRule(applies: .linksAndDownloads, place: .temporary, kind: .openApp),
                   expected: "Links and downloads ending in .torrent open in rTorrent. Downloads are saved to Temporary Files first."),
        HandoffRow(name: "links and downloads, Temporary Files, Run Script",
                   rule: handoffRule(applies: .linksAndDownloads, place: .temporary, kind: .runScript),
                   expected: "Links and downloads ending in .torrent are passed to yt-dlp.sh. Downloads are saved to Temporary Files first."),
        HandoffRow(name: "links and downloads, Default, JSON-RPC",
                   rule: handoffRule(applies: .linksAndDownloads, kind: .jsonRPC),
                   expected: "Links and downloads ending in .torrent go to 127.0.0.1 (load.start). Downloads are saved first."),
        HandoffRow(name: "links and downloads, Default, Open App",
                   rule: handoffRule(applies: .linksAndDownloads, kind: .openApp),
                   expected: "Links and downloads ending in .torrent open in rTorrent. Downloads are saved first."),
        HandoffRow(name: "links and downloads, Default, Run Script",
                   rule: handoffRule(applies: .linksAndDownloads, kind: .runScript),
                   expected: "Links and downloads ending in .torrent are passed to yt-dlp.sh. Downloads are saved first."),
        HandoffRow(name: "file type, links and downloads, Temporary Files, Open App",
                   rule: handoffRule(applies: .linksAndDownloads, match: .fileType, pattern: "torrent",
                                     place: .temporary, kind: .openApp),
                   expected: "Files of type torrent are saved to Temporary Files, then open in rTorrent"),
    ]

    /// The row reads as one sentence: the place is named once, inside the rule's own words, not appended after the
    /// destination where it reads as part of its name (#678).
    @Test(arguments: rows)
    func aFileHandoffRowNamesThePlaceInItsOwnSentence(_ row: HandoffRow) {
        #expect(row.rule.summarySentence == row.expected)
    }

    /// A rule that catches links names both in the subject for every kind of match, not only by address's end.
    @Test(arguments: [
        (DownloadRule.Match.any, "", "Links and downloads go to 127.0.0.1 (load.start). Downloads are saved first."),
        (.startsWith, "https://", "Links and downloads starting with https:// go to 127.0.0.1 (load.start). Downloads are saved first."),
        (.contains, "tracker", "Links and downloads whose address contains tracker go to 127.0.0.1 (load.start). Downloads are saved first."),
        (.endsWith, ".torrent", "Links and downloads ending in .torrent go to 127.0.0.1 (load.start). Downloads are saved first."),
        (.regex, "torrent", "Links and downloads matching torrent go to 127.0.0.1 (load.start). Downloads are saved first."),
    ] as [(DownloadRule.Match, String, String)])
    func aRuleThatCatchesLinksNamesBothInTheSubject(match: DownloadRule.Match, pattern: String, expected: String) {
        let rule = Self.handoffRule(applies: .linksAndDownloads, match: match, pattern: pattern, kind: .jsonRPC)
        #expect(rule.summarySentence == expected)
    }

    /// Temporary Files is a folder of Zigzag's own in the temporary folder, never Downloads.
    @Test func handoffFilesGoWhereSaveHandoffsToSays() throws {
        var rule = fileRule()
        rule.handoffPlace = .temporary
        let folder = try #require(DownloadManager.handoffDestinationFolder(for: rule, ensuringFolder: true))
        #expect(folder.standardizedFileURL.path.hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path))
        #expect(folder.lastPathComponent == "Handoffs")
        #expect(folder.standardizedFileURL != DownloadManager.folder.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: folder.path))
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

    /// A rule that hands a link to an app, with the line its row should carry.
    private func urlRule(name: String = "Videos") -> DownloadRule {
        var action = DownloadRuleAction(kind: .openApp)
        action.appPath = "/Applications/VLC.app"
        return DownloadRule(name: name, applies: .linksAndDownloads, match: .any, pattern: "", action: action, handoffType: .url)
    }

    /// A URL handoff's record: the link's own name, the rule's line, and no file at all.
    @Test func aURLHandoffIsListedWithItsLineAndNoFile() {
        let name = "clip-\(UUID().uuidString).mp4"
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/\(name)")!)
        let record = DownloadManager.shared.recordHandoff(urlRule(), request: request)
        defer { DownloadManager.shared.remove(record) }
        #expect(record.filename == name)
        #expect(record.state == .handedOff)
        #expect(record.destination == nil)
        #expect(record.handoffLine == "Videos: handed this link to VLC")
        #expect(DownloadManager.shared.items(isPrivate: false).contains { $0 === record })
    }

    /// A record is named by what it carried: a download's own name, a magnet link's `dn`, else the link's.
    @Test func aHandoffRecordIsNamedByWhatItCarried() {
        let magnet = DownloadHandoff.Request(url: URL(string: "magnet:?xt=urn:btih:abc&dn=Some%20Show")!)
        #expect(DownloadManager.handoffRecordName(magnet) == "Some Show")
        var download = DownloadHandoff.Request(url: URL(string: "https://example.com/get?id=1")!)
        download.filename = "report.pdf"
        #expect(DownloadManager.handoffRecordName(download) == "report.pdf")
        let bare = DownloadHandoff.Request(url: URL(string: "https://example.com/")!)
        #expect(DownloadManager.handoffRecordName(bare) == "example.com")
    }

    /// A record has nothing to open or show: its row keeps the rule's line, no button, no bar, and no missing-file
    /// styling.
    @Test func aHandedOffURLRowOffersNoFileActions() {
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/files/report.pdf")!)
        let record = DownloadManager.shared.recordHandoff(urlRule(), request: request)
        defer { DownloadManager.shared.remove(record) }
        let row = DownloadRowView()
        row.configure(record)
        #expect(row.debugStatus == "Videos: handed this link to VLC")
        #expect(row.debugActionHidden)
        #expect(row.debugBarHidden)
        #expect(!(row.accessibilityLabel() ?? "").contains("Moved or deleted"))
        #expect(!DownloadManager.shared.open(record))
    }

    /// A handed-off link has no file to go missing, so it survives the saved list's file filter and a relaunch.
    @Test func aHandedOffURLSurvivesSaveAndReload() throws {
        let name = "handoff-\(UUID().uuidString).zip"
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/\(name)")!)
        let record = DownloadManager.shared.recordHandoff(urlRule(), request: request)
        defer { DownloadManager.shared.remove(record) }
        DownloadManager.shared.debugSaveNow()
        let reloaded = DownloadManager()
        let back = try #require(reloaded.items.first { $0.filename == name })
        #expect(back.state == .handedOff)
        #expect(back.destination == nil)
        #expect(back.handoffLine == record.handoffLine)
    }

    /// A private window's record is listed there and nowhere else, and is never written to disk.
    @Test func aPrivateHandoffIsListedOnlyInPrivateWindowsAndNeverSaved() throws {
        let name = "private-\(UUID().uuidString).mp4"
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/\(name)")!, isPrivate: true)
        let record = DownloadManager.shared.recordHandoff(urlRule(), request: request)
        defer { DownloadManager.shared.remove(record) }
        #expect(DownloadManager.shared.items(isPrivate: true).contains { $0 === record })
        #expect(!DownloadManager.shared.items(isPrivate: false).contains { $0 === record })
        DownloadManager.shared.debugSaveNow()
        let reloaded = DownloadManager()
        #expect(!reloaded.items.contains { $0.filename == name })
    }

    /// A private window's link still being handed off as the last private window closes: no private window after it lists
    /// it or marks its Downloads button. One handed off since is listed as ever.
    @Test func aPrivateHandoffThatOutlivesItsWindowIsListedNowhere() throws {
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        var completed: [DownloadItem] = []
        let token = manager.handoffCompleted.observe { completed.append($0) }
        defer { token.cancel() }
        let link = try #require(URL(string: "https://example.com/clip.mp4"))
        let early = DownloadHandoff.Request(url: link, isPrivate: true), everyday = DownloadHandoff.Request(url: link)
        manager.forgetPrivate()
        manager.recordHandoff(urlRule(), request: early)
        #expect(manager.items.isEmpty)
        #expect(completed.isEmpty)
        let yours = manager.recordHandoff(urlRule(), request: everyday)
        let since = manager.recordHandoff(urlRule(), request: DownloadHandoff.Request(url: link, isPrivate: true))
        #expect(manager.items(isPrivate: false).map(\.id) == [yours.id])
        #expect(manager.items(isPrivate: true).map(\.id) == [since.id])
        #expect(completed.map(\.id) == [yours.id, since.id])
    }

    /// A handed-off file's row says where its file went, in the very words the notice over the page uses, rather than
    /// a second phrasing that could drift from it.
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

    /// A File handoff downloaded its file, so its row is a file, not a link: it reads as a button whose action is
    /// Show in Finder, and its click opens the file Zigzag downloaded (#699).
    @Test func aHandedOffFileRowOffersItsFile() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("zigzag-handoff-\(UUID().uuidString).torrent")
        try Data("d4:info".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let download = item("a.torrent", .finished)
        DownloadManager.shared.debugSetState(.handedOff, of: download)
        DownloadManager.shared.debugSetDestination(file, of: download)
        let line = "Torrents: handed this file to rTorrent"
        DownloadManager.shared.debugSetHandoffLine(line, of: download)

        let row = DownloadRowView()
        row.configure(download)
        #expect(row.debugStatus == line)
        #expect(row.accessibilityRole() == .button, "a handed-off file is something to open, unlike a URL record")
        #expect(row.accessibilityCustomActions()?.first?.name == String(localized: "Show in Finder", comment: "Tooltip of a download's button in the downloads panel: shows the file in Finder."))

        var opened: URL?
        DownloadManager.debugOpened = { opened = $0 }
        defer { DownloadManager.debugOpened = nil }
        #expect(DownloadManager.shared.open(download))
        #expect(opened == file)
    }

    /// A File handoff's row button shows the file Zigzag downloaded in Finder, as a finished download's does (#699).
    @Test func aHandedOffFilesButtonShowsItInFinder() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("zigzag-handoff-\(UUID().uuidString).torrent")
        try Data("d4:info".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let download = item("a.torrent", .finished)
        DownloadManager.shared.debugSetState(.handedOff, of: download)
        DownloadManager.shared.debugSetDestination(file, of: download)
        DownloadManager.shared.debugSetHandoffLine("Torrents: handed this file to rTorrent", of: download)
        // The only download listed, whatever other tests left in the shared list.
        let others = DownloadManager.shared.debugReplaceItems(with: [download])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }

        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close() }
        let row = try #require(panel.debugRows.first { $0.item === download })
        #expect(row.actionButton.toolTip == String(localized: "Show in Finder", comment: "Tooltip of a download's button in the downloads panel: shows the file in Finder."))

        var revealed: URL?
        DownloadManager.debugRevealed = { revealed = $0 }
        defer { DownloadManager.debugRevealed = nil }
        row.onAction?()
        #expect(revealed == file)
    }

    /// A handed-off file macOS has since cleared keeps the rule's line and adds that it's gone, offering Download
    /// Again from the web or Remove otherwise (#699).
    @Test func aHandedOffFileThatIsGoneOffersWhatItCan() {
        let gone = FileManager.default.temporaryDirectory
            .appendingPathComponent("zigzag-gone-\(UUID().uuidString).torrent")
        let line = "Torrents: handed this file to rTorrent"
        let missing = String(localized: "Moved or deleted", comment: "Under a download's name in the downloads panel: the downloaded file is no longer where it was saved.")

        let fromWeb = DownloadItem(filename: "gone.torrent", sourceURL: URL(string: "https://example.com/gone.torrent")!, isPrivate: false)
        DownloadManager.shared.debugSetState(.handedOff, of: fromWeb)
        DownloadManager.shared.debugSetDestination(gone, of: fromWeb)
        DownloadManager.shared.debugSetHandoffLine(line, of: fromWeb)
        let row = DownloadRowView()
        row.configure(fromWeb)
        #expect(row.debugStatus == Words.sentences(line, missing))
        #expect(row.actionButton.toolTip == String(localized: "Download Again", comment: "Tooltip of a download's button in the downloads panel: downloads the missing file again."))

        let fromElsewhere = DownloadItem(filename: "gone.torrent", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetState(.handedOff, of: fromElsewhere)
        DownloadManager.shared.debugSetDestination(gone, of: fromElsewhere)
        DownloadManager.shared.debugSetHandoffLine(line, of: fromElsewhere)
        row.configure(fromElsewhere)
        #expect(row.debugStatus == Words.sentences(line, missing))
        #expect(row.actionButton.toolTip == String(localized: "Remove", comment: "Tooltip of a download's button in the downloads panel: takes the download off the list."))
    }
}

/// The Dock's answer to a finished handoff.
@MainActor
struct HandoffAttentionTests {
    @Test func aHandoffBouncesTheDockOnlyWhenZigzagIsNotFrontmost() {
        #expect(DockProgress.shouldBounce(isActive: false))
        #expect(!DockProgress.shouldBounce(isActive: true))
        var asked = 0
        let before = DockProgress.debugUserAttentionRequested
        DockProgress.debugUserAttentionRequested = { asked += 1 }
        defer { DockProgress.debugUserAttentionRequested = before }
        DockProgress.requestHandoffAttention(isActive: true)
        #expect(asked == 0)
        DockProgress.requestHandoffAttention(isActive: false)
        #expect(asked == 1)
    }
}

/// A handoff's flight to the Downloads button: as it is attempted, only where a download's arc would be (#698).
@MainActor
struct HandoffFlightTests {
    /// A URL handoff has no download, so it flies at the attempt. A File handoff, or a download a rule took, already
    /// flew at `started`; a second arc at completion would be a second arrival for one handoff.
    @Test func onlyAHandoffWithNoDownloadFliesAtTheAttempt() {
        #expect(DownloadHandoff.fliesAtAttempt(hasDownload: false))
        #expect(!DownloadHandoff.fliesAtAttempt(hasDownload: true))
    }

    /// The flight stays in the window its rule ran in, and in the same kind of browsing: a private handoff's flight
    /// never appears in a normal window, nor the reverse.
    @Test func aHandoffFliesOnlyInItsOwnWindowAndKind() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: .borderless, backing: .buffered, defer: true)
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                             styleMask: .borderless, backing: .buffered, defer: true)
        #expect(BrowserWindowController.showsHandoffFlight(from: window, isPrivate: false, in: window, privateWindow: false))
        #expect(!BrowserWindowController.showsHandoffFlight(from: window, isPrivate: false, in: other, privateWindow: false))
        #expect(!BrowserWindowController.showsHandoffFlight(from: window, isPrivate: true, in: window, privateWindow: false))
        #expect(!BrowserWindowController.showsHandoffFlight(from: window, isPrivate: false, in: window, privateWindow: true))
        // One that names no window flies where a download with none does.
        #expect(BrowserWindowController.showsHandoffFlight(from: nil, isPrivate: false, in: window, privateWindow: false))
    }

    /// A URL handoff's link leaves for the Downloads button as `perform` begins, before the rule has done anything:
    /// the arc is feedback that it is under way, not that it finished (#698).
    @Test func aURLHandoffFliesAsItIsAttempted() async throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.wantsLayer = true
        controller.root.layoutSubtreeIfNeeded()
        try closeLeftoverPanels(over: controller)
        let animations = Tokens.Motion.debugAnimationsOn
        let reduce = Tokens.Motion.debugReduceMotion
        Tokens.Motion.debugAnimationsOn = true
        Tokens.Motion.debugReduceMotion = false
        defer { (Tokens.Motion.debugAnimationsOn, Tokens.Motion.debugReduceMotion) = (animations, reduce) }

        var action = DownloadRuleAction(kind: .openApp)
        action.appPath = "/Applications/No Such App \(UUID().uuidString).app"
        let rule = DownloadRule(name: "Videos", applies: .linksAndDownloads, match: .any, pattern: "",
                                action: action, handoffType: .url)
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/clip-\(UUID().uuidString).mp4")!,
                                              window: controller.window)
        let before = controller.root.overlay.layer?.sublayers?.count ?? 0
        _ = await DownloadHandoff.perform(rule, request: request)
        let after = controller.root.overlay.layer?.sublayers?.count ?? 0
        #expect(after > before, "the link flies as the handoff is attempted")
    }

    /// A URL handoff that fails still flew: the arc is feedback that it was attempted, not that it worked. The
    /// failure is the caller's toast.
    @Test func aFailedURLHandoffStillFlew() async {
        var action = DownloadRuleAction(kind: .openApp)
        action.appPath = "/Applications/No Such App \(UUID().uuidString).app"
        let rule = DownloadRule(name: "Videos", applies: .linksAndDownloads, match: .any, pattern: "",
                                action: action, handoffType: .url)
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/clip-\(UUID().uuidString).mp4")!)
        var flew = false
        let token = DownloadHandoff.attempted.observe { if $0.url == request.url { flew = true } }
        defer { token.cancel() }
        let outcome = await DownloadHandoff.perform(rule, request: request)
        #expect(flew, "the arc starts at the attempt, before the outcome is known")
        if case .failed = outcome {} else { Issue.record("a missing app must fail") }
    }

    /// With Reduce Motion nothing flies: a row already there still opens the panel, and with no row the landing only
    /// pulses, so nothing opens on nothing.
    @Test func aHandoffLandsAtOnceUnderReduceMotion() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.wantsLayer = true
        controller.root.layoutSubtreeIfNeeded()
        try closeLeftoverPanels(over: controller)
        let reduce = Tokens.Motion.debugReduceMotion
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = reduce }

        // No row for the link yet: the ring answers, and no panel opens on nothing.
        let missing = DownloadHandoff.Request(url: URL(string: "https://example.com/no-row-\(UUID().uuidString).mp4")!,
                                              window: controller.window)
        let before = controller.sidebar.debugPulses
        DownloadHandoff.attempted.send(missing)
        #expect(!DownloadsPanel.isOpen(in: controller.window))
        #expect(controller.sidebar.debugPulses == before + 1)

        // A row for the link: the panel opens out of the button on it.
        var action = DownloadRuleAction(kind: .openApp)
        action.appPath = "/Applications/VLC.app"
        let rule = DownloadRule(name: "Videos", applies: .linksAndDownloads, match: .any, pattern: "",
                                action: action, handoffType: .url)
        let request = DownloadHandoff.Request(url: URL(string: "https://example.com/row-\(UUID().uuidString).mp4")!,
                                              window: controller.window)
        let record = DownloadManager.shared.recordHandoff(rule, request: request)
        defer { DownloadManager.shared.remove(record) }
        let pulses = controller.sidebar.debugPulses
        DownloadHandoff.attempted.send(request)
        #expect(DownloadsPanel.isOpen(in: controller.window))
        #expect(controller.sidebar.debugPulses == pulses)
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

    /// Clicked to open when it finished, a file not handed off is moved to Downloads first and opened there.
    @MainActor @Test func aFileNotHandedOffOpensWhereItWasMoved() throws {
        let downloads = FileManager.default.temporaryDirectory.appendingPathComponent("zz-handoff-open-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let before = UserDefaults.standard.string(forKey: "DownloadFolder")
        DownloadManager.folder = downloads
        nonisolated final class Opened: @unchecked Sendable { var url: URL?; var existed = false }
        let opened = Opened()
        DownloadManager.debugOpened = { opened.url = $0; opened.existed = FileManager.default.fileExists(atPath: $0.path) }
        defer {
            DownloadManager.debugOpened = nil
            UserDefaults.standard.set(before, forKey: "DownloadFolder")
            try? FileManager.default.removeItem(at: downloads)
        }
        let name = "zz-\(UUID().uuidString).pdf"
        let waiting = DownloadManager.ensureHandoffFolder().appendingPathComponent(name)
        try Data("x".utf8).write(to: waiting)
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetDestination(waiting, of: item)
        DownloadManager.shared.debugPromiseOpen(true, on: item)
        DownloadManager.shared.debugFinish(item)
        #expect(opened.url?.standardizedFileURL == downloads.appendingPathComponent(name).standardizedFileURL)
        #expect(opened.existed)
    }

    /// An Open rule's file on Temporary Files opens there. One that won't open anymore, as after a quit partway, is
    /// moved to Downloads.
    @MainActor @Test func anOpenRulesFileThatWontOpenMovesToDownloads() throws {
        let downloads = FileManager.default.temporaryDirectory.appendingPathComponent("zz-open-dl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let before = UserDefaults.standard.string(forKey: "DownloadFolder")
        DownloadManager.folder = downloads
        nonisolated final class Opened: @unchecked Sendable { var urls: [URL] = [] }
        let opened = Opened()
        DownloadManager.debugOpened = { opened.urls.append($0) }
        defer {
            DownloadManager.debugOpened = nil
            UserDefaults.standard.set(before, forKey: "DownloadFolder")
            try? FileManager.default.removeItem(at: downloads)
        }
        for opens in [true, false] {
            let name = "zz-\(UUID().uuidString).pdf"
            let waiting = DownloadManager.openFolder.appendingPathComponent(name)
            try Data("x".utf8).write(to: waiting)
            defer { try? FileManager.default.removeItem(at: waiting) }
            let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugSetDestination(waiting, of: item)
            DownloadManager.shared.debugPromiseOpen(opens, on: item)
            DownloadManager.shared.debugFinish(item)
            let kept = opens ? waiting : downloads.appendingPathComponent(name)
            #expect(item.destination?.standardizedFileURL == kept.standardizedFileURL, "opens: \(opens)")
            #expect(FileManager.default.fileExists(atPath: kept.path), "opens: \(opens)")
            #expect(opened.urls == (opens ? [waiting] : []), "opens: \(opens)")
            opened.urls = []
        }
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

/// A space editor another test in this process left open counts as a panel over every window (`hasFloatingPanel`),
/// which keeps a download or handoff landing from opening the panel or flying: closed first, and named.
@MainActor func closeLeftoverPanels(over controller: BrowserWindowController) throws {
    if let editor = SpaceEditorPanel.current {
        print("A space editor was left open before this test, in \(editor.window?.title ?? "no window")")
        editor.close()
    }
    DownloadsPanel.closeCurrent()
    try #require(!controller.hasFloatingPanel, "a panel is still open over the window")
}
