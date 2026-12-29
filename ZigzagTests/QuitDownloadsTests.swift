import AppKit
import Testing
import os
@testable import Zigzag

/// Quitting while files download (#846, #869): the sheet counts only the downloads quitting keeps, says which ones it
/// loses, and the saved list is on disk before Zigzag ends. The sheet itself asks where you see it (#1057).
@MainActor
@Suite(.serialized)
struct QuitDownloadsTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("QuitDownloads-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A download still coming in, with a file of its own already there so a paused row can be read back.
    private func item(_ name: String, in folder: URL, scheme: String = "https", isPrivate: Bool = false,
                      profile: UUID = Profile.defaultID, placed: Bool = true) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: URL(string: "\(scheme)://example.com/\(name)"), isPrivate: isPrivate, profile: profile)
        if placed {
            let destination = folder.appendingPathComponent(name)
            try? Data("file \(name)".utf8).write(to: destination)
            DownloadManager.shared.debugSetDestination(destination, of: item)
            DownloadManager.shared.debugSetProgress(10, of: 100, on: item)
        }
        return item
    }

    /// The sheet counts the downloads it pauses and writes down, and the ones it loses, never AI apps' downloads.
    @Test func theQuitSheetCountsOnlyDownloadsThatComeBack() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let library = Library.shared
        let hadAIApps = library.directory.headless != nil
        _ = library.headlessSpace()
        let aiApps = try #require(library.directory.headless)
        defer {
            if !hadAIApps {
                _ = library.removeProfile(aiApps.id)
                library.finishedRemovingProfile(aiApps.id)
            }
        }

        let kept = item("kept-\(UUID().uuidString).zip", in: folder)
        let waiting = item("waiting-\(UUID().uuidString).zip", in: folder, placed: false)
        let blob = item("blob-\(UUID().uuidString).bin", in: folder, scheme: "blob")
        let privateDownload = item("private-\(UUID().uuidString).zip", in: folder, isPrivate: true)
        let forAIApps = item("ai-\(UUID().uuidString).zip", in: folder, profile: aiApps.id)
        #expect(forAIApps.isForAIApps)
        manager.debugReplaceItems(with: [kept, waiting, blob, privateDownload, forAIApps])

        #expect(manager.activeCount == 5)
        #expect(manager.quittingDownloads.pausing == 1)
        #expect(manager.quittingDownloads.losing == 3)
    }

    /// Quitting pauses and writes down what it can resume. The save-panel pending, blob:, private and AI apps'
    /// downloads are left alone and never saved.
    @Test func quittingPausesAndKeepsWhatItCanResume() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let library = Library.shared
        let hadAIApps = library.directory.headless != nil
        _ = library.headlessSpace()
        let aiApps = try #require(library.directory.headless)
        defer {
            if !hadAIApps {
                _ = library.removeProfile(aiApps.id)
                library.finishedRemovingProfile(aiApps.id)
            }
        }

        let keptName = "kept-\(UUID().uuidString).zip"
        let kept = item(keptName, in: folder)
        let waiting = item("waiting-\(UUID().uuidString).zip", in: folder, placed: false)
        let blob = item("blob-\(UUID().uuidString).bin", in: folder, scheme: "blob")
        let privateDownload = item("private-\(UUID().uuidString).zip", in: folder, isPrivate: true)
        let forAIApps = item("ai-\(UUID().uuidString).zip", in: folder, profile: aiApps.id)
        manager.debugReplaceItems(with: [kept, waiting, blob, privateDownload, forAIApps])

        var finished = false
        manager.pauseAllForQuit { finished = true }
        #expect(finished)
        #expect(kept.state == .paused)
        for item in [waiting, blob, privateDownload, forAIApps] {
            #expect(item.state == .downloading)
        }

        manager.finishWriting()
        let reloaded = DownloadManager()
        let saved = try #require(reloaded.items.first { $0.filename == keptName })
        #expect(saved.state == .paused)
        for item in [waiting, blob, privateDownload, forAIApps] {
            #expect(!reloaded.items.contains { $0.filename == item.filename })
        }
    }

    /// A paused download is saved however many newer ones have finished, in its place in the list; of the rest, the
    /// newest 50 are.
    @Test func aPausedDownloadIsKeptUnderFiftyNewerOnes() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = folder.appendingPathComponent("Downloads.json")
        let manager = DownloadManager(file: list)
        let paused = item("large.zip", in: folder)
        manager.debugSetState(.paused, of: paused)
        let finished = (1...60).map { item("photo \($0).jpg", in: folder) }
        for item in finished { manager.debugSetState(.finished, of: item) }
        manager.debugReplaceItems(with: finished + [paused])
        manager.debugSaveNow()
        let reloaded = DownloadManager(file: list)
        #expect(reloaded.items.map(\.filename) == finished.prefix(50).map(\.filename) + ["large.zip"])
        #expect(reloaded.items.last?.state == .paused)
    }

    /// Quitting writes the list itself, not only what a change queued: nothing is left for the next launch to miss.
    @Test func theListIsOnDiskBeforeZigzagEnds() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let name = "finished-\(UUID().uuidString).zip"
        let finished = item(name, in: folder)
        manager.debugSetState(.finished, of: finished)
        // Added without a change, so only the quit's own write can put it on disk.
        manager.debugInsert(finished)

        manager.finishWriting()
        let reloaded = DownloadManager()
        let saved = try #require(reloaded.items.first { $0.filename == name })
        #expect(saved.state == .finished)
    }

    /// A download that isn't done, its part on disk under the temporary name.
    private func stopped(_ name: String, _ state: DownloadItem.State, in folder: URL, scheme: String = "https", isPrivate: Bool = false) throws -> DownloadItem {
        let item = item(name, in: folder, scheme: scheme, isPrivate: isPrivate, placed: false)
        let part = folder.appendingPathComponent(name + ".download")
        try Data("part".utf8).write(to: part)
        DownloadManager.shared.debugSetDestination(folder.appendingPathComponent(name), of: item)
        DownloadManager.shared.debugSetPartial(part, of: item)
        DownloadManager.shared.debugSetProgress(10, of: 100, on: item)
        DownloadManager.shared.debugSetState(state, of: item)
        return item
    }

    private func names(in folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    /// Quitting takes the parts of downloads it gives up: canceled, private, or made by the page. One that failed or is
    /// kept keeps its part, and a file that came in whole stays, whatever its row says.
    @Test func quittingTakesThePartsOfDownloadsItGivesUp() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let whole = item("whole.zip", in: folder), privateWhole = item("private-whole.zip", in: folder, isPrivate: true)
        manager.debugSetState(.cancelled, of: whole)
        manager.debugSetState(.finished, of: privateWhole)
        manager.debugReplaceItems(with: [
            whole, privateWhole,
            try stopped("canceled.zip", .cancelled, in: folder),
            try stopped("page.bin", .downloading, in: folder, scheme: "blob"),
            try stopped("private-coming.zip", .downloading, in: folder, isPrivate: true),
            try stopped("private-paused.zip", .paused, in: folder, isPrivate: true),
            try stopped("private-failed.zip", .failed, in: folder, isPrivate: true),
            try stopped("paused.zip", .paused, in: folder),
            try stopped("failed.zip", .failed, in: folder),
            try stopped("coming.zip", .downloading, in: folder),
        ])

        manager.finishWriting()
        #expect(try names(in: folder) == ["coming.zip.download", "failed.zip.download", "paused.zip.download", "private-whole.zip", "whole.zip"])
    }

    /// The last private window closing takes the parts of its downloads that stopped; whole files, and other windows'
    /// parts, stay.
    @Test func closingTheLastPrivateWindowTakesItsParts() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let whole = item("whole.zip", in: folder, isPrivate: true), late = item("late.zip", in: folder, isPrivate: true)
        manager.debugSetState(.finished, of: whole)
        // Canceled as its last bytes came: its file is whole.
        manager.debugSetState(.cancelled, of: late)
        let yours = try stopped("yours.zip", .cancelled, in: folder)
        manager.debugReplaceItems(with: [
            whole, late, yours,
            try stopped("paused.zip", .paused, in: folder, isPrivate: true),
            try stopped("canceled.zip", .cancelled, in: folder, isPrivate: true),
            try stopped("failed.zip", .failed, in: folder, isPrivate: true),
        ])

        manager.forgetPrivate()
        #expect(manager.items.map(\.id) == [yours.id])
        #expect(try names(in: folder) == ["late.zip", "whole.zip", "yours.zip.download"])
    }

    /// A part that's gone leaves its temporary name free: a file another app has there since stays, at quit and when the
    /// last private window closes.
    @Test func anotherAppsFileUnderAPartsNameStays() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = DownloadManager.shared
        let others = manager.debugReplaceItems(with: [])
        defer { manager.debugReplaceItems(with: others) }
        let canceled = try stopped("movie.mkv", .paused, in: folder)
        manager.debugReplaceItems(with: [
            canceled,
            try stopped("private-failed.zip", .failed, in: folder, isPrivate: true),
            try stopped("private-paused.zip", .paused, in: folder, isPrivate: true),
        ])
        manager.cancel(canceled)
        #expect(canceled.state == .cancelled)
        #expect(try names(in: folder) == ["private-failed.zip.download", "private-paused.zip.download"])

        // Theirs: a package for one, plain files for the others.
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("movie.mkv.download"), withIntermediateDirectories: false)
        for name in ["private-failed.zip.download", "private-paused.zip.download"] {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            try Data("theirs".utf8).write(to: folder.appendingPathComponent(name))
        }
        let theirs = try names(in: folder)
        #expect(theirs.count == 3)
        manager.finishWriting()
        #expect(try names(in: folder) == theirs)
        manager.forgetPrivate()
        #expect(manager.items.map(\.id) == [canceled.id])
        #expect(try names(in: folder) == theirs)
    }

    /// A write that fails is tried once more, so a disk that was busy for a moment doesn't lose the list.
    @Test func aFailedWriteIsTriedOnceMore() {
        // Another test's write still on its way would count too.
        DownloadManager.shared.finishWriting()
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        DownloadManager.debugWriteList = { _ in
            attempts.withLock {
                $0 += 1
                return $0 > 1
            }
        }
        defer { DownloadManager.debugWriteList = nil }
        DownloadManager.shared.debugSaveNow()
        #expect(attempts.withLock { $0 } == 2)
    }

    /// The sheet says exactly what happens: the ones that pause and come back, then the ones quitting cancels.
    @Test func theQuitSheetSaysWhatWillBeLost() {
        #expect(AppDelegate.downloadsNote(pausing: 0, losing: 0) == nil)
        #expect(AppDelegate.downloadsNote(pausing: 2, losing: 0)
                == "2 downloads are still in progress. They pause, and you can resume them from Downloads when you open Zigzag again.")
        #expect(AppDelegate.downloadsNote(pausing: 0, losing: 1)
                == "A download is still in progress. It can’t be paused, so it will be canceled when you quit.")
        #expect(AppDelegate.downloadsNote(pausing: 1, losing: 2)
                == "A download is still in progress. It pauses, and you can resume it from Downloads when you open Zigzag again. 2 more downloads can’t be paused, so they will be canceled when you quit.")
    }

    // MARK: The quit sheet (#1057)

    /// A window in the Dock or in sight as a test says.
    private final class QuitWindow: NSWindow {
        var inDock = false
        var inSight: Bool?
        var cameOverOtherApps = false
        override var isMiniaturized: Bool { inDock }
        override var isVisible: Bool { inSight ?? super.isVisible }
        override func deminiaturize(_ sender: Any?) { inDock = false }
        override func orderFrontRegardless() {
            cameOverOtherApps = true
            super.orderFrontRegardless()
        }
    }

    private func quitWindow(_ size: NSSize = NSSize(width: 900, height: 600)) -> QuitWindow {
        let window = QuitWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    /// A window in sight asks before one in the Dock, and one too small for the sheet only when there's no other.
    /// Hidden with Zigzag counts as in sight; with no window to ask in there's nothing to ask.
    @Test func theQuitSheetFindsAWindowYouCanSee() {
        let front = quitWindow(), small = quitWindow(NSSize(width: 160, height: 90)), docked = quitWindow(), unseen = quitWindow()
        defer {
            for window in [front, small, docked, unseen] {
                window.inSight = nil
                window.close()
            }
        }
        for window in [front, small] { window.inSight = true }
        for window in [docked, unseen] { window.inSight = false }
        docked.inDock = true
        #expect(AppDelegate.windowToAsk([docked, unseen, small, front], hidden: false) === front)
        #expect(AppDelegate.windowToAsk([small, unseen, docked], hidden: false) === docked)
        #expect(AppDelegate.windowToAsk([unseen, small], hidden: false) === small)
        #expect(AppDelegate.windowToAsk([docked, unseen], hidden: true) === unseen)
        #expect(AppDelegate.windowToAsk([unseen], hidden: false) == nil)
    }

    /// The window that asks comes out of the Dock, and over the app in front when Zigzag isn't. Closing it while it asks
    /// calls the quit off, once.
    @Test func theWindowThatAsksComesOutOfTheDock() throws {
        let window = quitWindow()
        window.inDock = true
        AppDelegate.bringForwardToAsk(window)
        #expect(!window.inDock)
        #expect(window.isVisible)
        #expect(window.cameOverOtherApps == !NSApp.isActive)
        let host = try #require(window.contentView)
        var quits: [Bool] = []
        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 1, losing: 0) { quits.append($0) }
        #expect(AppDelegate.isAskingToQuit)
        window.close()
        #expect(quits == [false])
        #expect(!AppDelegate.isAskingToQuit)
    }

    /// ⌘Q over another question cancels that one, wherever it is in the window, and asks about quitting: only the quit
    /// sheet itself makes the next quit a yes, and not while it fades out after Cancel.
    @Test func quittingOverAnotherQuestionCancelsItAndAsks() throws {
        let window = quitWindow()
        defer { window.close() }
        let host = try #require(window.contentView)
        let overlay = NSView(frame: host.bounds)
        host.addSubview(overlay)
        var answers: [Bool] = []
        for view in [host, overlay] {
            ConfirmSheet.show(in: view, title: "Clear history?", message: "Pages are forgotten.", confirmTitle: "Clear", destructive: true) { answers.append($0) }
        }
        #expect(!AppDelegate.isAskingToQuit)

        var quits: [Bool] = []
        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 0, losing: 1) { quits.append($0) }
        #expect(answers == [false, false])
        #expect(quits.isEmpty)
        #expect(AppDelegate.isAskingToQuit)
        let sheet = try #require(host.subviews.last as? ConfirmSheet)
        #expect(sheet.debugCompact?.title.stringValue == "Quit Zigzag?")

        sheet.debugCancel()
        #expect(quits == [false])
        #expect(!AppDelegate.isAskingToQuit)
    }

    @Test func onlyAConfirmedQuitDiscardsCaptureBeforeDownloadsPause() throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let scheduler = DebugTestDeadlineScheduler()
        let recording = DebugRecording(base: base, scheduler: scheduler)
        try #require(recording.start())
        for confirm in [false, true] {
            let window = quitWindow()
            defer { window.close() }
            let host = try #require(window.contentView)
            var answer: Bool?
            AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 1, losing: 0, recording: recording) { quits in
                answer = quits
                if quits {
                    // A deadline already dispatched can arrive during the download pause.
                    scheduler.fire(at: 0, ignoringCancel: true)
                }
            }
            let sheet = try #require(host.subviews.last as? ConfirmSheet)
            try #require(recording.isRecording)
            if confirm { sheet.debugConfirm() } else { sheet.debugCancel() }
            #expect(answer == confirm)
            #expect(recording.isRecording == !confirm)
        }
        recording.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: DebugRecording.folder(in: base).path))
    }

    /// The Quit key again, while it asks, means yes.
    @Test func theQuitKeyAgainQuits() throws {
        let window = quitWindow()
        defer { window.close() }
        let host = try #require(window.contentView)
        let monitors = EventMonitors.counts["AppDelegate", default: 0]
        var quits: [Bool] = []
        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 0, losing: 0) { quits.append($0) }
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                                context: nil, characters: "q", charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12))
        try #require(EventMonitors.counts["AppDelegate", default: 0] == monitors + 1)
        // Handed over directly: sent to the app, a ⌘Q nothing takes ends the test host.
        #expect(AppDelegate.quitKeyAgain(key, in: host) == nil)
        #expect(quits == [true])
        #expect(!AppDelegate.isAskingToQuit)
        #expect(!host.subviews.contains { $0 is ConfirmSheet })
        #expect(EventMonitors.counts["AppDelegate", default: 0] == monitors)
    }

    /// Quit given other keys in Settings › Shortcuts: those keys get past a form and a question, and pressed again
    /// while it asks they mean yes.
    @Test func aChangedQuitKeyAgainQuits() throws {
        let item = try #require(Shortcuts.item(for: #selector(AppDelegate.quitFromMenu(_:)))), shipped = Shortcuts.combo(of: item)
        item.keyEquivalentModifierMask = [.command, .option]
        defer { item.keyEquivalentModifierMask = shipped.flags }
        let window = quitWindow()
        defer { window.close() }
        let host = try #require(window.contentView)
        let key = try NSEvent.key(12, [.command, .option], typed: "q", in: window)
        try #require(AppDelegate.isQuitKey(key))
        let form = FormSheet.show(in: host, title: "Edit", rows: [], confirmTitle: "Save") { _ in }
        #expect(form.handle(key, in: window) === key)
        form.close()

        var quits: [Bool] = []
        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 0, losing: 0) { quits.append($0) }
        let sheet = try #require(host.subviews.last as? ConfirmSheet)
        #expect(sheet.handle(key, in: window) === key)
        #expect(AppDelegate.quitKeyAgain(key, in: host) == nil)
        #expect(quits == [true])
        #expect(!AppDelegate.isAskingToQuit)
    }

    private func esc(in window: NSWindow) throws -> NSEvent { try NSEvent.key(53, typed: "\u{1b}", in: window) }

    /// The quit sheet over a form or the sheet that adds an extension has every key: neither is answered behind it.
    /// Once it's answered, the keys are theirs again.
    @Test func theQuitSheetHasTheKeysOverOtherSheets() throws {
        let window = quitWindow()
        defer { window.close() }
        let host = try #require(window.contentView)
        let overlay = NSView(frame: host.bounds)
        host.addSubview(overlay)
        var saved: [Bool] = [], added: [Bool] = [], quits: [Bool] = []
        let form = FormSheet.show(in: overlay, title: "Edit Bookmark", rows: [.init(label: "Name", view: FilledField(placeholder: "Name"))], confirmTitle: "Save") { saved.append($0) }
        let content = ExtensionSheet.Content(icon: nil, title: "Dark Reader", subtitle: "4.9.96", heading: "It will be able to",
                                             report: ExtensionReport(requesting: ["tabs"], patterns: ["<all_urls>"], id: "eimadpbcbfnmbkopoojfekhnkhdbieeh"),
                                             confirm: "Add", cancel: "Cancel")
        let adding = ExtensionSheet.present(content, over: overlay, onConfirm: { added.append(true) }, onCancel: { added.append(false) })
        let enter = try NSEvent.key(36, typed: "\r", in: window), esc = try esc(in: window), tab = try NSEvent.key(48, typed: "\t", in: window)

        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 0, losing: 0) { quits.append($0) }
        let question = try #require(host.subviews.last as? ConfirmSheet)
        for event in [enter, esc, tab] {
            #expect(form.handle(event, in: window) === event)
            #expect(adding.handle(event, in: window) === event)
        }
        #expect(question.handle(esc, in: window) == nil)
        #expect(quits == [false])
        #expect(saved.isEmpty && added.isEmpty)

        #expect(adding.handle(esc, in: window) == nil)
        #expect(form.handle(esc, in: window) == nil)
        #expect(saved == [false] && added == [false])
    }

    /// Over Downloads, Site Controls or the list of Zigzag Minis, Esc answers the quit sheet and the panel stays; after
    /// that Esc closes the panel, as before.
    @Test func theQuitSheetTakesEscBeforeThePanelUnderIt() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window), overlay = controller.root.overlay, esc = try esc(in: window)
        DownloadsPanel.show(from: controller.sidebar.downloadsAnchor, in: controller)
        let downloads = try #require(overlay.subviews.compactMap { $0 as? DownloadsPanelView }.last)
        let site = try #require(SitePanel.forTesting(tab: Tab(url: URL(string: "https://example.com/"), title: "Example", spaceID: manager.currentSpaceID)))
        let minis = MiniListPanelView(controller: controller)
        for panel in [site, minis] { overlay.addSubview(panel) }

        var quits: [Bool] = []
        let host = try #require(window.contentView)
        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 0, losing: 0) { quits.append($0) }
        let question = try #require(host.subviews.last as? ConfirmSheet)
        #expect(!downloads.key(esc))
        #expect(site.handle(esc) === esc)
        #expect(!minis.key(esc))
        #expect(question.handle(esc, in: window) == nil)
        #expect(quits == [false])
        #expect(DownloadsPanel.isOpen(in: window) && !downloads.dismissing)

        #expect(downloads.key(esc))
        #expect(site.handle(esc) == nil)
        #expect(minis.key(esc))
        #expect(downloads.dismissing || downloads.superview == nil)
    }

    /// “Quit Zigzag?” over a page that fills the window: Esc answers the question, and the next one takes the page out
    /// of full screen. Reader and an enlarged pane ask the same (#1057).
    @Test func theQuitSheetTakesEscBeforeAPageThatFillsTheWindow() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/film"), title: "Film", spaceID: manager.currentSpaceID)
        manager.adopt([tab], in: manager.currentSpaceID)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window), host = try #require(window.contentView), esc = try esc(in: window)
        _ = tab.ensureWebView()
        tab.isInPageFullScreen = true
        window.makeFirstResponder(nil)
        #expect(!controller.escIsForWhatsInFront)

        var quits: [Bool] = []
        AppDelegate.waitForQuitAnswer(in: host, of: window, pausing: 0, losing: 0) { quits.append($0) }
        let question = try #require(host.subviews.last as? ConfirmSheet)
        #expect(controller.escIsForWhatsInFront)
        #expect(!PageFullScreen.key(esc, in: controller))
        #expect(tab.isInPageFullScreen)
        #expect(question.handle(esc, in: window) == nil)
        #expect(quits == [false])

        question.removeFromSuperview()
        #expect(!controller.escIsForWhatsInFront)
        window.makeFirstResponder(nil)
        #expect(PageFullScreen.key(esc, in: controller))
        #expect(!tab.isInPageFullScreen)
    }

    /// The command bar open over a finished capture's card: Esc is the bar's, and the card stays.
    @Test func theCommandBarTakesEscBeforeACapturesCard() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let card = CapturePreview(image: NSImage(size: NSSize(width: 20, height: 20)), data: Data(), name: "Capture", note: nil, dragFolder: nil)
        controller.root.overlay.addSubview(card)
        #expect(!card.escIsForWhatsInFront)
        controller.commandBar.show(mode: .newTab)
        #expect(card.escIsForWhatsInFront)
        controller.commandBar.dismiss()
        #expect(!card.escIsForWhatsInFront)
    }
}
