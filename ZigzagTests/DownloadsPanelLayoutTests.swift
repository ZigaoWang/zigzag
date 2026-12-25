import AppKit
import Foundation
import Testing
@testable import Zigzag

/// The downloads panel is as wide as its labels need (#430): at the narrowest sidebar, in English and Chinese, every
/// label gets at least its own width.
@MainActor struct DownloadsPanelLayoutTests {
    private static let keys = (title: "Downloads", empty: "Nothing downloaded yet", open: "Open Downloads Folder", showAll: "Show All Downloads")

    private func words(_ language: String) throws -> (String, String, String, String) {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let k = Self.keys
        let t = { (key: String) in bundle.localizedString(forKey: key, value: nil, table: nil) }
        return (t(k.title), t(k.empty), t(k.open), t(k.showAll))
    }

    @Test(arguments: ["en", "zh-Hans"]) func everyLabelFitsAtTheNarrowestSidebar(language: String) throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: Tokens.Metric.windowMinSize.width, height: 600))
        defer { controller.window?.close() }
        controller.root.sidebarWidth = Tokens.Metric.sidebarMinWidth
        controller.root.layoutSubtreeIfNeeded()
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close() }
        let (title, empty, open, showAll) = try words(language)
        for folder in [open, showAll] {
            // Each wording of the last row in turn, as the one shown.
            panel.debugRelabel(title: title, empty: empty, open: folder, showAll: folder)
            #expect(panel.frame.width >= panel.fittingWidth)
            for label in panel.debugLabels {
                #expect(label.given >= label.needs, "\(language) \(label.name): \(label.given) < \(label.needs)")
            }
        }
        // Within the window.
        let overlay = controller.root.overlay.bounds
        #expect(panel.frame.minX >= 0 && panel.frame.maxX <= overlay.maxX)
    }

    /// A window, the sidebar at its default width, and the panel opened on the first of these downloads, as when one
    /// lands; the panel's frame and the panel, laid out.
    private func opened(on items: [DownloadItem], height: CGFloat = 600) -> (BrowserWindowController, DownloadsPanelView) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: height))
        controller.root.layoutSubtreeIfNeeded()
        DownloadManager.shared.debugReplaceItems(with: items)
        DownloadsPanel.reveal(from: controller.sidebar.downloadsAnchor, in: controller, closingAfter: items[0], arrival: .pop)
        let panel = controller.root.overlay.subviews.compactMap { $0 as? DownloadsPanelView }.last!
        panel.layoutSubtreeIfNeeded()
        return (controller, panel)
    }

    private func coming(_ name: String) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetState(.downloading, of: item)
        DownloadManager.shared.debugSetProgress(185_400_000, of: 187_000_000, speed: 2_000_000, on: item)
        // Its file chosen, so the row shows its progress rather than Starting….
        DownloadManager.shared.debugSetDestination(FileManager.default.temporaryDirectory.appendingPathComponent(name), of: item)
        return item
    }

    /// One width whatever the rows say (#740): a short name, a very long one, twelve downloads, and a status that
    /// changes from a few seconds left to done all leave it as it was.
    @Test func theWidthNeverFollowsTheRows() throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        var widths: [CGFloat] = []
        let long = String(repeating: "A very long file name that goes on ", count: 6) + ".dmg"
        for items in [[coming("a.zip")], [coming(long)], (0..<12).map { coming("download \($0).dmg") }] {
            let (controller, panel) = opened(on: items)
            widths.append(panel.frame.width)
            panel.close()
            controller.window?.close()
            controller.tabManager.invalidate()
        }
        #expect(Set(widths).count == 1, "\(widths)")

        let item = coming("Installer-1.261210.dmg")
        let (controller, panel) = opened(on: [item])
        defer { panel.close(); controller.window?.close(); controller.tabManager.invalidate() }
        let width = panel.frame.width
        let row = try #require(panel.debugRows.first)
        let first = row.debugStatus
        #expect(first != String(localized: "Starting…"))
        for state in [DownloadItem.State.paused, .failed, .finished] {
            DownloadManager.shared.debugSetState(state, of: item)
            DownloadManager.shared.debugReplaceItems(with: [item])
            panel.layoutSubtreeIfNeeded()
            #expect(panel.frame.width == width, "\(state): \(row.debugStatus)")
        }
        #expect(row.debugStatus != first)
        #expect(widths.first == width)
    }

    /// A status too long for its row, like why a download failed, wraps onto more lines and is drawn whole at the
    /// narrowest sidebar, in English and German; the panel keeps its width, that row grows, a progress row doesn't (#740).
    @Test(arguments: ["en", "de"]) func aLongStatusWrapsAndShowsWhole(language: String) throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer {
            DownloadManager.shared.debugReplaceItems(with: others)
            DownloadRowView.debugFailedStatus = nil
        }
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let t = { (key: String) in bundle.localizedString(forKey: key, value: nil, table: nil) }
        DownloadRowView.debugFailedStatus = { String(format: t("Didn’t finish. %@."), $0 ?? "") }
        let reasons = [t("Not enough space on your Mac"), t("Zigzag isn’t allowed to save in that folder"),
                       String(format: t("“%@” is on a disk that isn’t connected"), "Downloads")]
        let failed = reasons.enumerated().map { index, reason in
            let item = DownloadItem(filename: "file \(index).zip", sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugSetState(.failed, of: item)
            DownloadManager.shared.debugSetFailure(reason, of: item)
            return item
        }
        let progress = coming("Installer.dmg")
        DownloadManager.shared.debugReplaceItems(with: [progress])

        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: Tokens.Metric.windowMinSize.width, height: 600))
        defer { controller.window?.close() }
        controller.root.sidebarWidth = Tokens.Metric.sidebarMinWidth
        controller.root.layoutSubtreeIfNeeded()
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close() }
        panel.layoutSubtreeIfNeeded()
        let width = panel.frame.width
        let height = panel.frame.height

        DownloadManager.shared.debugReplaceItems(with: [progress] + failed)
        panel.layoutSubtreeIfNeeded()
        #expect(panel.frame.width == width)
        #expect(panel.debugRows.count == 4)
        let first = try #require(panel.debugRows.first)
        #expect(first.debugStatusLines.lines == 1 && first.frame.height == DownloadRowView.height)
        var wrapped = 0
        for row in panel.debugRows.dropFirst() {
            let status = row.debugStatusLines
            let line = row.debugStatusLineHeight
            // The whole text fits the lines it's given, inside the row, and its ink reaches its last line.
            #expect(status.needs <= status.frame.height + 0.5, "\(language) \(row.debugStatus): needs \(status.needs), has \(status.frame.height)")
            #expect(status.frame.minY >= 0 && status.frame.maxY <= row.bounds.height)
            #expect(row.frame.height == DownloadRowView.height + CGFloat(status.lines - 1) * line)
            #expect(status.inkBottom > status.frame.height - line, "\(language) \(row.debugStatus): ink to \(status.inkBottom)")
            if status.lines > 1 { wrapped += 1 }
        }
        #expect(wrapped >= 2, "\(language)")
        // The panel grows by the rows, every one in view with nothing to scroll.
        let rows = panel.debugRows.map(\.frame.height).reduce(0, +)
        #expect(panel.frame.height > height)
        #expect(panel.debugScroll.frame.height >= rows)
        #expect(panel.debugScroll.documentView?.frame.height == panel.debugScroll.frame.height)
        try PanelPolishShots.save(panel, "downloads-failed-\(language)", dark: false)
    }

    /// A row under way has as much room over its name's capitals as under its bar, as thick as the update card's.
    @Test func aRowUnderWayHasEvenRoomAboveAndBelow() throws {
        let row = DownloadRowView(frame: NSRect(x: 0, y: 0, width: 316, height: DownloadRowView.height))
        let window = NSWindow(contentRect: row.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = row
        defer { window.close() }
        row.configure(coming("Installer.dmg"))
        row.layoutSubtreeIfNeeded()
        let name = try #require(row.subviews.compactMap { $0 as? Label }.first { $0.stringValue == "Installer.dmg" })
        let bar = try #require(row.subviews.first { $0 is ColorView })
        #expect(!bar.isHidden && bar.frame.height == UpdateBar.height)
        let above = name.frame.minY + name.capsSpan.top, below = row.bounds.height - bar.frame.maxY
        #expect(abs(above - below) <= 1, "\(above) above, \(below) below")
    }

    /// Clear finished: rows going away fade where they were, the list keeping their height until they're gone (#740).
    @Test func leavingRowsFadeWhereTheyWere() async throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        let kept = coming("kept.dmg")
        let done = (0..<4).map { index in
            let item = DownloadItem(filename: "done \(index).zip", sourceURL: nil, isPrivate: false)
            DownloadManager.shared.debugSetState(.finished, of: item)
            return item
        }
        // Opened yourself, so it lists the recent ones too.
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        controller.root.layoutSubtreeIfNeeded()
        DownloadManager.shared.debugReplaceItems(with: [kept] + done)
        let panel = DownloadsPanelView(controller: controller)
        panel.show(from: controller.sidebar.downloadsAnchor)
        defer { panel.close(); controller.window?.close(); manager.invalidate() }
        panel.layoutSubtreeIfNeeded()
        #expect(panel.debugRows.count == 5)
        let leaving = Array(panel.debugRows.dropFirst())
        let height = panel.debugScroll.frame.height
        let places = leaving.map(\.frame)
        DownloadManager.shared.debugReplaceItems(with: [kept])
        let list = try #require(panel.debugScroll.documentView)
        // Still in the list, which still shows where they were as they start to fade.
        #expect(panel.debugScroll.frame.height >= height)
        for (row, place) in zip(leaving, places) {
            #expect(row.superview === list)
            #expect(panel.debugScroll.contentView.bounds.contains(place), "\(place)")
        }
        // Faded: the rows are gone and the list is one row high again.
        for _ in 0..<250 where leaving.contains(where: { $0.superview != nil }) || panel.debugScroll.frame.height != DownloadRowView.height {
            try await Task.sleep(for: .milliseconds(20))
            panel.layoutSubtreeIfNeeded()
        }
        #expect(leaving.allSatisfy { $0.superview == nil })
        #expect(panel.debugScroll.frame.height == DownloadRowView.height)
    }

    /// Many rows: the panel stops growing at the room above its button and the list scrolls inside it (#740).
    @Test func manyRowsScrollInsideThePanel() throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        var heights: [CGFloat] = []
        for count in [12, 20] {
            let (controller, panel) = opened(on: (0..<count).map { coming("download \($0).dmg") })
            defer { panel.close(); controller.window?.close(); controller.tabManager.invalidate() }
            #expect(panel.debugRows.count == count)
            heights.append(panel.frame.height)
            // Within the window, every row in the list, the list taller than what shows of it.
            #expect(panel.frame.minY >= 0)
            let scroll = panel.debugScroll
            let list = try #require(scroll.documentView)
            #expect(list.frame.height > scroll.frame.height)
            #expect(panel.debugRows.allSatisfy { $0.superview === list })
            // It scrolls, and the panel stays where it is.
            let frame = panel.frame
            list.scroll(NSPoint(x: 0, y: list.frame.height - scroll.contentView.bounds.height))
            #expect(scroll.contentView.bounds.minY > 0)
            #expect(panel.frame == frame)
        }
        #expect(heights[0] == heights[1])
    }

    /// Tabbing to a row, or to its Cancel, scrolled out of the list brings the whole row into view; a download landing
    /// while the list is scrolled shows at the top (#740).
    @Test func aRowReachedByTheKeyboardScrollsIntoView() throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = false }
        let (controller, panel) = opened(on: (0..<20).map { coming("download \($0).dmg") })
        defer { panel.close(); controller.window?.close(); controller.tabManager.invalidate() }
        let clip = panel.debugScroll.contentView
        let shown = { (view: NSView) in clip.bounds.contains(view.convert(view.bounds, to: clip)) }
        let last = try #require(panel.debugRows.last)
        #expect(!shown(last))
        #expect(controller.window?.makeFirstResponder(last) == true)
        #expect(shown(last))
        // Back at the top, then to a hidden row's Cancel: the row comes in whole.
        clip.scroll(to: .zero)
        let row = panel.debugRows[panel.debugRows.count - 2]
        #expect(!shown(row))
        #expect(controller.window?.makeFirstResponder(row.actionButton) == true)
        #expect(shown(row))

        // Scrolled down, a new download lands: its row at the top is in view.
        let new = coming("new.dmg")
        DownloadManager.shared.debugAdd(new)
        DownloadsPanel.reveal(from: controller.sidebar.downloadsAnchor, in: controller, closingAfter: new)
        let top = try #require(panel.debugRows.first)
        #expect(top.item === new)
        #expect(shown(top))
    }

    /// Opened yourself in a short window and scrolled down, a new download lands: its row at the top is in view (#740).
    @Test func aNewDownloadScrollsIntoViewInAPanelYouOpened() throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 340))
        controller.root.layoutSubtreeIfNeeded()
        DownloadManager.shared.debugReplaceItems(with: (0..<5).map { coming("download \($0).dmg") })
        DownloadsPanel.show(from: controller.sidebar.downloadsAnchor, in: controller)
        let panel = try #require(controller.root.overlay.subviews.compactMap { $0 as? DownloadsPanelView }.last)
        defer { panel.close(); controller.window?.close(); manager.invalidate() }
        panel.layoutSubtreeIfNeeded()
        let clip = panel.debugScroll.contentView
        let list = try #require(panel.debugScroll.documentView)
        #expect(list.frame.height > clip.bounds.height)
        list.scroll(NSPoint(x: 0, y: list.frame.height - clip.bounds.height))
        let new = coming("new.dmg")
        DownloadManager.shared.debugAdd(new)
        DownloadsPanel.reveal(from: controller.sidebar.downloadsAnchor, in: controller, closingAfter: new)
        let top = try #require(panel.debugRows.first)
        #expect(top.item === new)
        #expect(clip.bounds.contains(top.convert(top.bounds, to: clip)))
    }

    /// Made taller or shorter with Downloads open, the window keeps it above its button.
    @Test func thePanelStaysAboveItsButtonAsTheWindowIsResized() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 600))
        controller.root.frame = NSRect(x: 0, y: 0, width: 1000, height: 600)
        controller.root.layoutSubtreeIfNeeded()
        let button = controller.sidebar.downloadsAnchor
        DownloadsPanel.show(from: button, in: controller)
        let panel = try #require(controller.root.overlay.subviews.compactMap { $0 as? DownloadsPanelView }.last)
        defer { panel.close(); controller.window?.close(); manager.invalidate() }
        func gap() -> CGFloat { button.convert(button.bounds, to: controller.root.overlay).minY - panel.frame.maxY }
        #expect(gap() == Tokens.Space.x2)
        let was = panel.frame.maxY
        for height in [CGFloat(820), 480] {
            controller.root.frame.size.height = height
            controller.root.layoutSubtreeIfNeeded()
            #expect(gap() == Tokens.Space.x2, "\(height)")
            #expect(panel.frame.maxY != was, "\(height)")
        }
    }

    /// With the sidebar hidden, the button standing in for Downloads turns round if it's wanted again on its way out, and
    /// a layout meanwhile doesn't keep it.
    @Test func theStandInButtonComesBackOnItsWayOut() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 600))
        defer { controller.window?.close(); manager.invalidate() }
        controller.root.setSidebarForm(.hidden, animated: false)
        controller.root.layoutSubtreeIfNeeded()
        controller.showFloatingDownloads()
        let button = try #require(controller.floatingDownloadsButton.superview as? FloatingPanelView)
        #expect(button.superview != nil && !button.dismissing)
        controller.hideFloatingDownloads()
        try #require(button.dismissing)
        controller.root.needsLayout = true
        controller.root.layoutSubtreeIfNeeded()
        #expect(button.dismissing)
        controller.showFloatingDownloads()
        #expect(button.superview != nil && !button.dismissing)
    }

    /// Two done close together: the panel, on the second now, keeps to the second's time, not the first's.
    @Test func theLatestDownloadsTimeIsTheOneThatCounts() async throws {
        let others = DownloadManager.shared.debugReplaceItems(with: []), stays = DownloadsPanelView.staysFor
        DownloadsPanelView.staysFor = 0.8
        defer { DownloadManager.shared.debugReplaceItems(with: others); DownloadsPanelView.staysFor = stays }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 600))
        controller.root.layoutSubtreeIfNeeded()
        defer { DownloadsPanel.closeCurrent(); controller.window?.close(); manager.invalidate() }
        let first = coming("first.zip"), second = coming("second.zip")
        DownloadManager.shared.debugReplaceItems(with: [second, first])
        DownloadManager.shared.debugFinish(first)
        DownloadsPanel.reveal(from: controller.sidebar.downloadsAnchor, in: controller, closingAfter: first)
        try await Task.sleep(for: .milliseconds(300))
        // Still coming in, it isn't counting down at all.
        DownloadsPanel.reveal(from: controller.sidebar.downloadsAnchor, in: controller, closingAfter: second)
        try await Task.sleep(for: .milliseconds(900))
        #expect(DownloadsPanel.isOpen(in: controller.window) && !controller.root.overlay.subviews.contains { ($0 as? DownloadsPanelView)?.dismissing == true })
        DownloadManager.shared.debugFinish(second)
        for _ in 0..<100 where DownloadsPanel.isOpen(in: controller.window) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!DownloadsPanel.isOpen(in: controller.window))
    }

    /// Settings sets the menu of where downloads go each time its window comes forward: the folder's name and icon
    /// are asked of Launch Services once, not each time.
    @Test func theDownloadsFolderIsLookedUpOnce() {
        let button = DropdownButton()
        DownloadPlace.configure(button)
        let asked = DownloadPlace.lookups
        for _ in 0..<5 { DownloadPlace.configure(button) }
        _ = DownloadPlace.shown(DownloadManager.folder)
        #expect(DownloadPlace.lookups == asked)
        #expect(button.options.first?.title == FileManager.default.displayName(atPath: DownloadManager.folder.path))
        // Another folder is looked up afresh.
        let other = FileManager.default.temporaryDirectory
        #expect(DownloadPlace.shown(other).name == FileManager.default.displayName(atPath: other.path))
        #expect(DownloadPlace.lookups == asked + 1)
    }

    /// As Safari's: Downloads and the picked folder with their Finder icons, Ask Each Time with none but lined up with
    /// them, then Choose Folder… after a line with none; never a globe.
    @Test func onlyFoldersHaveIconsInTheMenu() throws {
        let defaults = UserDefaults.standard
        let keptFolder = defaults.object(forKey: "DownloadFolder")
        let keptAsks = DownloadManager.asksWhereToSave
        defer {
            defaults.set(keptFolder, forKey: "DownloadFolder")
            DownloadManager.asksWhereToSave = keptAsks
            MenuPanel.current?.close(animated: false)
        }
        let picked = FileManager.default.temporaryDirectory.appendingPathComponent("Picked \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: picked) }
        DownloadManager.folder = picked
        DownloadManager.asksWhereToSave = true

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let button = DropdownButton(frame: NSRect(x: 20, y: 80, width: 240, height: Tokens.Page.controlHeight))
        window.contentView?.addSubview(button)
        DownloadPlace.configure(button)
        let downloads = DownloadPlace.shown(DownloadPlace.downloads)
        let folder = DownloadPlace.shown(picked)
        #expect(button.options.map(\.title) == [downloads.name, folder.name, DownloadPlace.title(.ask)])
        #expect(button.options[0].image === downloads.icon && button.options[1].image === folder.icon)
        #expect(button.options[2].image == nil)
        #expect(button.selectedIndex == 2)

        // Closed, Ask Each Time shows no picture, its title where a folder's is.
        button.layoutSubtreeIfNeeded()
        #expect(button.debugShownImage == nil)
        let askX = button.debugTitleX
        button.selectedIndex = 1
        button.layoutSubtreeIfNeeded()
        #expect(button.debugShownImage === folder.icon)
        #expect(button.debugTitleX == askX)
        button.selectedIndex = 2

        button.openMenu()
        let menu = try #require(MenuPanel.current)
        #expect(menu.itemTitles == [downloads.name, folder.name, DownloadPlace.title(.ask), DownloadPlace.chooseTitle])
        #expect(menu.debugEntryKinds == ["item", "item", "item", "separator", "item"])
        let images = menu.debugItemImages
        #expect(images[0] === downloads.icon && images[1] === folder.icon)
        #expect(images[2] == nil && images[3] == nil)
    }

    /// Progress ticks redraw the rows; a row's icon is made once for its file and kept, and made again when the
    /// download finishes.
    @Test func progressKeepsARowsIcon() throws {
        let others = DownloadManager.shared.debugReplaceItems(with: [])
        defer { DownloadManager.shared.debugReplaceItems(with: others) }
        let item = coming("Installer.dmg")
        let (controller, panel) = opened(on: [item])
        defer { panel.close(); controller.window?.close(); controller.tabManager.invalidate() }
        let row = try #require(panel.debugRows.first)
        let made = row.debugIconsMade
        let shown = row.debugIcon
        for done in 1...5 {
            DownloadManager.shared.debugSetProgress(185_400_000 + Int64(done) * 100_000, of: 187_000_000, speed: 2_000_000, on: item)
            DownloadManager.shared.debugReplaceItems(with: [item])
        }
        #expect(row.debugIconsMade == made)
        #expect(row.debugIcon === shown)
        DownloadManager.shared.debugSetState(.finished, of: item)
        DownloadManager.shared.debugReplaceItems(with: [item])
        #expect(row.debugIconsMade == made + 1)
    }
}

/// The downloads panel lists the newest first and keeps earlier ones behind Show All Downloads (#586).
@MainActor struct DownloadsPanelListTests {
    private let now = Date()

    /// A download in this state, started this many minutes ago; lists have the newest first, as the manager does.
    private func item(_ name: String, _ state: DownloadItem.State, minutesAgo: Double) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugSetState(state, of: item)
        item.started = now.addingTimeInterval(-minutesAgo * 60)
        return item
    }

    @Test func aFinishedDownloadIsShownAloneWithTheRestBehindShowAll() {
        let new = item("new.zip", .finished, minutesAgo: 0)
        let earlier = [item("old.pdf", .finished, minutesAgo: 2), item("older.dmg", .finished, minutesAgo: 600)]
        let shown = DownloadsPanelView.shown([new] + earlier, focused: new, showingAll: false, now: now)
        #expect(shown.items.map(\.filename) == ["new.zip"])
        #expect(shown.more)
        // One still coming in shows beside it.
        let coming = item("coming.iso", .downloading, minutesAgo: 1)
        #expect(DownloadsPanelView.shown([new, coming] + earlier, focused: new, showingAll: false, now: now).items.map(\.filename) == ["new.zip", "coming.iso"])
        // The only download: nothing more to show, so the last row opens the folder.
        #expect(!DownloadsPanelView.shown([new], focused: new, showingAll: false, now: now).more)
    }

    @Test func openedYourselfItListsTheRecentOnesNewestFirst() {
        let all = [item("a", .finished, minutesAgo: 1), item("b", .failed, minutesAgo: 30), item("c", .paused, minutesAgo: 300),
                   item("d", .finished, minutesAgo: 120), item("e", .finished, minutesAgo: 2000)]
        let shown = DownloadsPanelView.shown(all, focused: nil, showingAll: false, now: now)
        #expect(shown.items.map(\.filename) == ["a", "b", "c"])
        #expect(shown.more)
        // Nothing recent: the newest alone.
        let old = [item("x", .finished, minutesAgo: 500), item("y", .finished, minutesAgo: 900)]
        #expect(DownloadsPanelView.shown(old, focused: nil, showingAll: false, now: now).items.map(\.filename) == ["x"])
        // At most five recent ones.
        let many = (0..<8).map { item("\($0)", .finished, minutesAgo: Double($0)) }
        #expect(DownloadsPanelView.shown(many, focused: nil, showingAll: false, now: now).items.count == DownloadsPanelView.recentCount)
    }

    /// A download counts from when it was done: one that took over an hour is listed and is the newest, whatever began
    /// after it.
    @Test func aLongDownloadCountsFromItsEnd() {
        let quick = item("quick.pdf", .finished, minutesAgo: 20), long = item("long.iso", .finished, minutesAgo: 90)
        quick.finishedAt = now.addingTimeInterval(-19 * 60)
        long.finishedAt = now.addingTimeInterval(-60)
        #expect(DownloadsPanelView.shown([quick, long], focused: nil, showingAll: false, now: now).items.map(\.filename) == ["quick.pdf", "long.iso"])
        #expect(DownloadsPanelView.newest(of: [quick, long]) === long)
        // From a list saved before the end was kept: from when it began.
        long.finishedAt = nil
        #expect(DownloadsPanelView.newest(of: [quick, long]) === quick)
        #expect(DownloadsPanelView.shown([quick, long], focused: nil, showingAll: false, now: now).items.map(\.filename) == ["quick.pdf"])
    }

    @Test func showAllListsAsManyAsFitNewestFirst() {
        let all = (0..<20).map { item("\($0)", .finished, minutesAgo: Double($0) * 90) }
        let roomy = DownloadsPanelView.shown(all, focused: nil, showingAll: true, room: DownloadsPanelView.allCount, now: now)
        #expect(roomy.items.map(\.filename) == (0..<DownloadsPanelView.allCount).map { "\($0)" })
        #expect(!roomy.more)
        // A short window still lists the five newest.
        #expect(DownloadsPanelView.shown(all, focused: nil, showingAll: true, room: 2, now: now).items.count == DownloadsPanelView.recentCount)
    }
}
