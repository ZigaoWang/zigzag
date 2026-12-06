import AppKit
import Testing
@testable import Zigzag

/// The panel of a shut folder's pages (#671, specs/pinning.md, Folders): it opens once the pointer has rested on the
/// folder's row, lists the pages, filters a long list, and opens the page picked with the folder still shut.
@MainActor @Suite(.serialized)
struct FolderPeekTests {
    private var space: UUID { Library.shared.spaces[0].id }

    /// A window on the first space with one tab, and a shut folder of `count` pinned pages named Page 0, Page 1, ….
    private func inWindow(pages count: Int = 3, _ body: (BrowserWindowController, BookmarkFolder, [Bookmark]) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: nil, title: "Tab", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.folderPeek.hide(); controller.window?.close() }
        let pins = try (0..<count).map { i in
            try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/peek/\(i)")!, title: "Page \(i)", to: space))
        }
        let folder = try #require(Library.shared.addFolder(named: "Shut", with: pins.map(\.id), in: space))
        Library.shared.setFolderOpen(folder.id, false)
        controller.folderPeek.debugPointer = .row
        try await body(controller, folder, pins)
    }

    private func row(_ controller: BrowserWindowController, _ folder: UUID) throws -> FolderRowView {
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        return try #require(controller.sidebar.list.row(forFolder: folder) as? FolderRowView)
    }

    /// A press and release of the mouse in the middle of `row`.
    private func click(_ row: NSView) throws {
        let window = try #require(row.window)
        let point = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { row.mouseDown(with: event) } else { row.mouseUp(with: event) }
        }
    }

    private func keys(_ panel: FolderPeekPanel, _ selector: Selector) throws {
        let field = try #require(panel.filter?.field)
        #expect(panel.control(field, textView: NSTextView(), doCommandBy: selector))
    }

    @Test func restingOnAShutFolderListsItsPages() async throws {
        try await inWindow { controller, folder, pins in
            let inner = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/peek/inner")!, title: "Inside", to: space))
            let nested = try #require(Library.shared.addFolder(named: "Inner", with: [inner.id], in: space, parent: .some(folder.id)))
            // A folder made inside opens the one around it.
            Library.shared.setFolderOpen(folder.id, false)
            let peek = controller.folderPeek
            let row = try row(controller, folder.id)
            #expect(!row.isOpen)
            // The pointer just arrived: nothing yet.
            peek.hover(folder.id, row: row)
            #expect(!peek.isOpen)
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay + 0.3))
            let panel = try #require(peek.panel)
            #expect(peek.folderID == folder.id)
            #expect(panel.superview === controller.root.overlay)
            #expect(panel.pages.map(\.id) == pins.map(\.id) + [inner.id])
            #expect(panel.filter == nil)
            // The folder inside is a line over its page, which is set in.
            let entries = FolderPeek.entries(of: folder.id)
            #expect(entries.count == 5)
            #expect(entries[3] == .folder(try #require(Library.shared.folder(nested.id)).opened, depth: 0))
            #expect(entries[4] == .page(inner, depth: 1))
            // Beside the sidebar, over the page.
            #expect(panel.frame.minX >= controller.root.sidebarContainer.frame.maxX)
            #expect(Library.shared.folder(folder.id)?.isOpen == false)
        }
    }

    @Test func leavingBeforeTheDelayShowsNothing() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            let row = try row(controller, folder.id)
            peek.hover(folder.id, row: row)
            peek.hover(nil, row: row)
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay + 0.3))
            #expect(!peek.isOpen)
            // Resting with the pointer elsewhere by then shows nothing either.
            peek.debugPointer = .away
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
        }
    }

    @Test func anOpenOrEmptyFolderShowsNoPanel() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            controller.listSetFolderOpen(folder.id, true)
            var row = try row(controller, folder.id)
            #expect(row.isOpen)
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
            controller.listSetFolderOpen(folder.id, false)
            row = try self.row(controller, folder.id)
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
            peek.hide()
            let empty = try #require(Library.shared.addFolder(named: "Empty", with: [], in: space))
            Library.shared.setFolderOpen(empty.id, false)
            let emptyRow = try self.row(controller, empty.id)
            #expect(!emptyRow.isOpen)
            peek.rested(on: empty.id, row: emptyRow)
            #expect(!peek.isOpen)
        }
    }

    @Test func neverDuringADragAMenuOrAfterTheClickThatShutIt() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            var row = try row(controller, folder.id)
            let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            // A drag picks the row up with the panel open: the panel goes, and none opens while it's carried.
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(row.onDragStart?(down) == true)
            #expect(list.isDragging)
            #expect(!peek.isOpen)
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
            finger.release(at: start)
            try await Task.sleep(for: .seconds(0.3))
            #expect(!list.isDragging)

            // A menu tracking: none opens, and an open one goes.
            row = try self.row(controller, folder.id)
            NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: nil)
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
            NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: nil)
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
            NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: nil)
            #expect(!peek.isOpen)
            NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: nil)

            // Clicked open, then shut: the click takes an open panel away, and resting on after it shows none.
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
            try click(row)
            #expect(Library.shared.folder(folder.id)?.isOpen == true)
            #expect(!peek.isOpen)
            row = try self.row(controller, folder.id)
            try click(row)
            #expect(Library.shared.folder(folder.id)?.isOpen == false)
            row = try self.row(controller, folder.id)
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
            // Off the row and back: it shows again.
            peek.hover(nil, row: row)
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
        }
    }

    @Test func movingToAnotherShutFolderShowsItsPanel() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            let page = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/peek/b")!, title: "B", to: space))
            let second = try #require(Library.shared.addFolder(named: "Second", with: [page.id], in: space))
            Library.shared.setFolderOpen(second.id, false)
            // No panel open: B's opens once the pointer has rested on it.
            peek.hover(folder.id, row: try row(controller, folder.id))
            peek.hover(nil, row: try row(controller, folder.id))
            peek.hover(second.id, row: try row(controller, second.id))
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay + 0.3))
            #expect(peek.folderID == second.id)
            // With a panel open, the next shut folder's row switches to its panel at once.
            peek.hover(nil, row: try row(controller, second.id))
            peek.hover(folder.id, row: try row(controller, folder.id))
            #expect(peek.folderID == folder.id)
            #expect(peek.panel?.pages.map(\.id).contains(page.id) == false)
            peek.hover(nil, row: try row(controller, folder.id))
            peek.hover(second.id, row: try row(controller, second.id))
            #expect(peek.folderID == second.id)
            #expect(peek.panel?.pages.map(\.id) == [page.id])
            peek.followPointer(at: 400)
            peek.followPointer(at: 400 + FolderPeekController.leaveGrace)
            #expect(peek.folderID == second.id)
        }
    }

    @Test func thePanelGoesWithItsWindow() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            #expect(peek.isOpen)
            controller.window?.close()
            #expect(!peek.isOpen)
        }
    }

    @Test func textBeingTypedKeepsTheKeyboard() async throws {
        try await inWindow(pages: FolderPeek.filterThreshold + 1) { controller, folder, _ in
            let peek = controller.folderPeek
            let window = try #require(controller.window)
            let other = try #require(Library.shared.addFolder(named: "Other", with: [], in: space))
            let renaming = try row(controller, other.id)
            let folderRow = try row(controller, folder.id)
            // A rename underway: the filter leaves it be, and the panel going doesn't end it.
            renaming.beginRename()
            #expect(renaming.isRenaming)
            peek.rested(on: folder.id, row: folderRow)
            let filter = try #require(peek.panel?.filter)
            peek.debugPointer = .panel
            peek.followPointer()
            #expect(filter.field.currentEditor() == nil)
            peek.hide()
            #expect(renaming.isRenaming)
            window.makeFirstResponder(window.contentView)
            #expect(!renaming.isRenaming)
            // Any field being typed in, the same.
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
            window.contentView?.addSubview(field)
            defer { field.removeFromSuperview() }
            window.makeFirstResponder(field)
            #expect(field.currentEditor() != nil)
            peek.debugPointer = .row
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            peek.debugPointer = .panel
            peek.followPointer()
            #expect(peek.panel?.filter?.field.currentEditor() == nil)
            peek.hide()
            #expect(field.currentEditor() != nil)
        }
    }

    @Test func aPageWithTheKeyboardKeepsItUntilTheFilterIsClicked() async throws {
        try await inWindow(pages: FolderPeek.filterThreshold + 1) { controller, folder, _ in
            let peek = controller.folderPeek
            let window = try #require(controller.window)
            let webView = try #require(controller.tabManager.selectedTab).ensureWebView()
            if webView.window !== window { window.contentView?.addSubview(webView) }
            #expect(window.makeFirstResponder(webView))
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let filter = try #require(peek.panel?.filter)
            // Resting on the panel leaves the page the keyboard.
            peek.debugPointer = .panel
            peek.followPointer()
            #expect(filter.field.currentEditor() == nil)
            #expect(window.firstResponder === webView)
            // A click on the filter takes it, and typing filters; the panel going gives it back to the page.
            let point = filter.convert(NSPoint(x: filter.bounds.midX, y: filter.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            filter.mouseDown(with: down)
            #expect(filter.field.currentEditor() != nil)
            filter.stringValue = "Page 3"
            try #require(peek.panel).applyFilter()
            #expect(peek.panel?.pages.map(\.title) == ["Page 3"])
            peek.hide()
            #expect(window.firstResponder === webView)
        }
    }

    @Test func openedAndShutFromTheKeyboardItStillShowsOnRest() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            var row = try row(controller, folder.id)
            #expect(row.accessibilityPerformPress())
            #expect(Library.shared.folder(folder.id)?.isOpen == true)
            row = try self.row(controller, folder.id)
            #expect(row.accessibilityPerformPress())
            #expect(Library.shared.folder(folder.id)?.isOpen == false)
            row = try self.row(controller, folder.id)
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
            // After a mouse click, the pointer coming onto another folder's row lets go of the hold.
            peek.hide()
            try click(row)
            try click(try self.row(controller, folder.id))
            row = try self.row(controller, folder.id)
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
            let other = try #require(Library.shared.addFolder(named: "Other", with: [], in: space))
            peek.hover(other.id, row: try self.row(controller, other.id))
            peek.rested(on: folder.id, row: try self.row(controller, folder.id))
            #expect(peek.isOpen)
        }
    }

    @Test func aPageDeletedMeanwhileOpensNothing() async throws {
        try await inWindow { controller, folder, pins in
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            let tabs = controller.tabManager.allTabs.count
            // Deleted elsewhere: the panel shows the folder as it is now, and the gone page opens nothing.
            Library.shared.removeBookmark(pins[1].id)
            #expect(peek.panel === panel)
            #expect(panel.pages.map(\.id) == [pins[0].id, pins[2].id])
            panel.onPick?(pins[1])
            #expect(!peek.isOpen)
            #expect(controller.tabManager.allTabs.count == tabs)
            #expect(controller.tabManager.selectedTab?.bookmarkID != pins[1].id)
            // Its last pages gone, the panel goes.
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            #expect(peek.isOpen)
            Library.shared.removeBookmarks([pins[0].id, pins[2].id])
            #expect(!peek.isOpen)
        }
    }

    @Test func pickingAPageOpensItAndLeavesTheFolderShut() async throws {
        try await inWindow { controller, folder, pins in
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.onPick?(pins[1])
            #expect(controller.tabManager.selectedTab?.bookmarkID == pins[1].id)
            #expect(Library.shared.folder(folder.id)?.isOpen == false)
            #expect(!peek.isOpen)
        }
    }

    @Test func thePanelGoesOnceThePointerLeaves() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            #expect(peek.isOpen)
            // On the row or on the panel, it stays, however long.
            peek.followPointer(at: 100)
            peek.debugPointer = .panel
            peek.followPointer(at: 200)
            #expect(peek.isOpen)
            // Off both for a moment, on the way from one to the other: it stays; longer, it goes.
            peek.debugPointer = .away
            peek.followPointer(at: 300)
            peek.followPointer(at: 300 + FolderPeekController.leaveGrace / 2)
            #expect(peek.isOpen)
            peek.debugPointer = .panel
            peek.followPointer(at: 301)
            peek.debugPointer = .away
            peek.followPointer(at: 302)
            #expect(peek.isOpen)
            peek.followPointer(at: 302 + FolderPeekController.leaveGrace)
            #expect(!peek.isOpen)
            // The floating sidebar is kept out only while the panel is open.
            #expect(controller.root.keepsRevealed?() == false)
            peek.debugPointer = .row
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            #expect(controller.root.keepsRevealed?() == true)
        }
    }

    @Test func aBigFolderHasAFilterThatNarrowsByNameAndAddress() async throws {
        try await inWindow(pages: FolderPeek.filterThreshold) { controller, folder, _ in
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            #expect(try #require(peek.panel).filter == nil)
        }
        try await inWindow(pages: FolderPeek.filterThreshold + 1) { controller, folder, pins in
            let cafe = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/menu")!, title: "Café Roma", to: space))
            Library.shared.setFolder(of: cafe.id, to: folder.id)
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            let filter = try #require(panel.filter)
            #expect(panel.pages.count == pins.count + 1)
            // By name, whatever the case or accents.
            filter.stringValue = "CAFE"
            panel.applyFilter()
            #expect(panel.pages.map(\.id) == [cafe.id])
            #expect(panel.highlightedPage?.id == cafe.id)
            // By address, every word typed.
            filter.stringValue = "page peek/7"
            panel.applyFilter()
            #expect(panel.pages.map(\.id) == [pins[7].id])
            filter.stringValue = "nothing like it"
            panel.applyFilter()
            #expect(panel.pages.isEmpty)
            filter.stringValue = ""
            panel.applyFilter()
            #expect(panel.pages.count == pins.count + 1)
            #expect(panel.highlightedPage == nil)
            // The pointer on the panel: the filter takes the keyboard, and gives it back when the panel goes.
            let window = try #require(controller.window)
            #expect(filter.field.currentEditor() == nil)
            peek.debugPointer = .panel
            peek.followPointer()
            #expect(filter.field.currentEditor() != nil)
            peek.hide()
            #expect((window.firstResponder as? NSTextView)?.isFieldEditor != true)
        }
    }

    @Test func arrowsAndReturnPickAndEscCloses() async throws {
        try await inWindow(pages: FolderPeek.filterThreshold + 2) { controller, folder, pins in
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            var panel = try #require(peek.panel)
            try keys(panel, #selector(NSResponder.moveDown(_:)))
            #expect(panel.highlightedPage?.id == pins[0].id)
            try keys(panel, #selector(NSResponder.moveDown(_:)))
            try keys(panel, #selector(NSResponder.moveDown(_:)))
            try keys(panel, #selector(NSResponder.moveUp(_:)))
            #expect(panel.highlightedPage?.id == pins[1].id)
            try keys(panel, #selector(NSResponder.insertNewline(_:)))
            #expect(controller.tabManager.selectedTab?.bookmarkID == pins[1].id)
            #expect(!peek.isOpen)
            #expect(Library.shared.folder(folder.id)?.isOpen == false)

            // Typed, Return opens the first match.
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            panel = try #require(peek.panel)
            panel.filter?.stringValue = "peek/9"
            panel.applyFilter()
            try keys(panel, #selector(NSResponder.insertNewline(_:)))
            #expect(controller.tabManager.selectedTab?.bookmarkID == pins[9].id)

            peek.rested(on: folder.id, row: try row(controller, folder.id))
            panel = try #require(peek.panel)
            try keys(panel, #selector(NSResponder.cancelOperation(_:)))
            #expect(!peek.isOpen)
        }
    }

    @Test func itOpensOnTheRightSidebarsOtherSide() async throws {
        let onRight = BrowserRootView.sidebarOnRight
        defer { BrowserRootView.sidebarOnRight = onRight }
        BrowserRootView.sidebarOnRight = true
        try await inWindow { controller, folder, _ in
            #expect(controller.root.sidebarOnRight)
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            #expect(panel.frame.maxX <= controller.root.sidebarContainer.frame.minX)
            #expect(panel.frame.minX >= 0)
        }
    }
}

private extension BookmarkFolder {
    /// As the panel reads it: open, with nothing tucked.
    var opened: BookmarkFolder {
        var copy = self
        copy.isOpen = true
        copy.tucked = nil
        return copy
    }
}

/// Pictures of the panel, light and dark, with its margins measured; written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct FolderPeekShots {
    private func page(_ title: String, _ path: String, icon: String? = nil) -> Bookmark {
        Bookmark(url: URL(string: "http://127.0.0.1:9/\(path)")!, title: title, icon: icon)
    }

    @Test func aSmallFoldersPanel() throws {
        var inner = BookmarkFolder(name: "Invoices")
        inner.isOpen = true
        let entries: [FolderPeek.Entry] = [
            .page(page("Quarterly Plan", "plan", icon: "doc.text"), depth: 0),
            .page(page("Team Calendar", "calendar", icon: "calendar"), depth: 0),
            .folder(inner, depth: 0),
            .page(page("November", "november", icon: "tray.full"), depth: 1),
            .page(page("A long name that runs past the end of the panel and fades out", "long", icon: "link"), depth: 1),
            .page(page("Budget", "budget", icon: "chart.bar"), depth: 0),
        ]
        for dark in [false, true] {
            let panel = FolderPeekPanel(name: "Work", entries: entries)
            let size = NSSize(width: Tokens.Metric.folderPeekWidth, height: panel.fittingHeight)
            let (window, host) = PanelPolishShots.host(size, dark: dark)
            defer { window.close() }
            panel.frame = NSRect(origin: NSPoint(x: 24, y: 24), size: size)
            host.addSubview(panel)
            panel.present(arrival: .instant)
            panel.move(1)
            PanelPolishShots.pump(0.3)
            try PanelPolishShots.save(host, "folder-peek", dark: dark)
            #expect(panel.filter == nil)
            // Every line has the same room at both sides, the first as far from the top as the last from the foot.
            let lines = PanelPolishShots.all(panel).filter { !($0 is HighlightGlide) && $0.frame.height == FolderPeekPanel.rowHeight && $0.frame.width == size.width - FolderPeekPanel.pad * 2 }
            #expect(lines.count == entries.count)
            let frames = lines.map { $0.convert($0.bounds, to: panel) }
            #expect(frames.allSatisfy { abs($0.minX - FolderPeekPanel.pad) < 0.5 && abs(panel.bounds.maxX - $0.maxX - FolderPeekPanel.pad) < 0.5 })
            #expect(abs((frames.map(\.minY).min() ?? 0) - FolderPeekPanel.pad) < 0.5)
            #expect(abs(panel.bounds.maxY - (frames.map(\.maxY).max() ?? 0) - FolderPeekPanel.pad) < 0.5)
        }
    }

    @Test func aBigFoldersPanelWithItsFilter() throws {
        let names = ["Roadmap", "Design Review", "Release Notes", "Sprint Board", "Budget", "Hiring Plan", "Team Calendar", "Metrics", "Support Queue", "Style Guide"]
        let icons = ["map", "paintbrush", "doc.text", "square.grid.2x2", "chart.bar", "person.2", "calendar", "chart.line.uptrend.xyaxis", "tray.full", "textformat"]
        let entries = zip(names, icons).map { FolderPeek.Entry.page(page($0, $0.lowercased().replacingOccurrences(of: " ", with: "-"), icon: $1), depth: 0) }
        for (name, query) in [("folder-peek-filter", ""), ("folder-peek-filtered", "re"), ("folder-peek-no-match", "zebra")] {
            for dark in [false, true] {
                let panel = FolderPeekPanel(name: "Work", entries: entries)
                let size = NSSize(width: Tokens.Metric.folderPeekWidth, height: panel.fittingHeight)
                let (window, host) = PanelPolishShots.host(size, dark: dark)
                defer { window.close() }
                panel.frame = NSRect(origin: NSPoint(x: 24, y: 24), size: size)
                host.addSubview(panel)
                panel.present(arrival: .instant)
                let filter = try #require(panel.filter)
                filter.stringValue = query
                panel.applyFilter()
                if query.isEmpty { panel.move(1) }
                PanelPolishShots.pump(0.3)
                try PanelPolishShots.save(host, name, dark: dark)
                // The filter is as far from the top as from the sides, its corners running with the panel's.
                let inset = Tokens.Radius.panel - Tokens.Radius.field
                #expect(abs(filter.frame.minX - inset) < 0.5 && abs(filter.frame.minY - inset) < 0.5)
                #expect(abs(panel.bounds.maxX - filter.frame.maxX - inset) < 0.5)
                // Its glass sits over the rows' icons and its text starts where their titles do.
                if let first = panel.pages.first {
                    let title = try #require(PanelPolishShots.all(panel).compactMap { $0 as? Label }.first { $0.stringValue == first.title })
                    let icon = try #require(PanelPolishShots.all(panel).first { $0 is FaviconView })
                    let glass = try #require(filter.subviews.first { $0 is NSImageView })
                    #expect(abs(filter.field.convert(filter.field.bounds, to: panel).minX - title.convert(title.bounds, to: panel).minX) < 0.5)
                    #expect(abs(glass.convert(glass.bounds, to: panel).midX - icon.convert(icon.bounds, to: panel).midX) < 0.5)
                }
                // Typing never resizes the panel under the pointer.
                #expect(panel.frame.size == size)
                #expect(panel.pages.count == (query.isEmpty ? 10 : query == "re" ? 2 : 0))
            }
        }
    }
}
