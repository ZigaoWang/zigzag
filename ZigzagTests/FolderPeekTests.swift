import AppKit
import Testing
@testable import Zigzag

/// The panel of a shut folder's pages (#671, specs/pinning.md, Folders): it opens once the pointer has rested on the
/// folder's row, lists the pages, filters a long list, and opens the page picked with the folder still shut.
@MainActor @Suite(.serialized)
struct FolderPeekTests {
    private var space: UUID { Library.shared.spaces[0].id }

    /// A window on the first space with one tab, and a shut folder of `count` pinned pages named Page 0, Page 1, ….
    private func inWindow(pages count: Int = 3, isPrivate: Bool = false, _ body: (BrowserWindowController, BookmarkFolder, [Bookmark]) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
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
            let entries = FolderPeek.entries(of: folder.id, isPrivate: false)
            #expect(entries.count == 5)
            #expect(entries[3] == .folder(try #require(Library.shared.folder(nested.id)).opened, depth: 0))
            #expect(entries[4] == .page(inner, depth: 1))
            // Beside the sidebar, over the page.
            #expect(panel.frame.minX >= controller.root.sidebarContainer.frame.maxX)
            #expect(Library.shared.folder(folder.id)?.isOpen == false)
        }
    }

    /// A live folder inside it and its pages: listed in a window, never in a private one, nor opened with the rest there.
    @Test(arguments: [false, true])
    func aPrivateWindowsPanelHasNoLiveFolder(isPrivate: Bool) async throws {
        try await inWindow(isPrivate: isPrivate) { controller, folder, pins in
            @MainActor func fill(_ parent: UUID) throws -> Bookmark {
                let live = try #require(Library.shared.addLiveFolder(named: "Feed", source: .feed(URL(string: "http://127.0.0.1:9/peek/feed")!), limit: 10,
                                                                     namedByFeed: false, in: space, parent: parent))
                Library.shared.setLiveItems([LiveItem(key: "new", url: URL(string: "http://127.0.0.1:9/peek/new")!, title: "New", bookmarkID: UUID())],
                                            ofFolder: live.id)
                Library.shared.setFolderOpen(parent, false)
                return try #require(Library.shared.allBookmarkIDs(inFolder: live.id).first.flatMap(Library.shared.bookmark))
            }
            let peek = controller.folderPeek
            let new = try fill(folder.id)
            let shown = isPrivate ? pins.map(\.id) : pins.map(\.id) + [new.id]
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            #expect(Set(panel.pages.map(\.id)) == Set(shown))
            #expect(panel.entries.count == (isPrivate ? 3 : 5))
            // The library changing under it brings none in.
            Library.shared.updateBookmark(pins[0].id, title: "Renamed")
            #expect(peek.panel?.pages.first { $0.id == pins[0].id }?.title == "Renamed")
            #expect(Set(panel.pages.map(\.id)) == Set(shown))
            peek.hide()
            controller.openAllInTabs(folder.id)
            let opened = controller.tabManager.currentTabs.compactMap(\.url)
            #expect(opened.count == shown.count && opened.contains(new.url) == !isPrivate)
            // With nothing else in it, it's an empty folder there.
            let outer = try #require(Library.shared.addFolder(named: "Outer", with: [], in: space))
            _ = try fill(outer.id)
            peek.rested(on: outer.id, row: try row(controller, outer.id))
            #expect(peek.isOpen == !isPrivate)
        }
    }

    /// A pinned split's row carries all its pages; here each has its line, to find and to pick.
    @Test func aPinnedSplitListsEveryPage() async throws {
        try await inWindow { controller, folder, pins in
            Library.shared.addPinnedSplits([PinnedSplit(left: pins[0].id, right: pins[1].id)], in: space)
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            #expect(panel.entries == pins.map { FolderPeek.Entry.page($0, depth: 0) })
            #expect(FolderPeek.matching(panel.entries, "peek/1").compactMap(\.page?.id) == [pins[1].id])
            panel.onPick?(pins[1])
            #expect(controller.tabManager.selectedTab?.bookmarkID == pins[1].id)
        }
    }

    /// Splits pinned above the folder don't move a folder inside it: the panel's order is the sidebar's.
    @Test func aFolderInsideKeepsItsPlaceBelowPinnedSplits() async throws {
        try await inWindow { _, folder, pins in
            let above = try (0..<4).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/peek/above/\(i)")!, title: "Above \(i)", to: space, at: i)).id
            }
            Library.shared.addPinnedSplits([PinnedSplit(left: above[0], right: above[1]), PinnedSplit(left: above[2], right: above[3])], in: space)
            let inner = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/peek/inner")!, title: "Inside", to: space))
            let nested = try #require(Library.shared.addFolder(named: "Inner", with: [inner.id], in: space, parent: .some(folder.id)))
            // Dropped between the folder's first two pages.
            let index = try #require(Library.shared.bookmarks(in: space).filter { $0.id != inner.id }.firstIndex { $0.id == pins[1].id })
            let drop = SidebarDrop(section: .bookmarks, index: index, folder: folder.id,
                                   place: .gap(above: .bookmark(pins[0].id), below: .bookmark(pins[1].id), depth: 1))
            #expect(Library.shared.movePinned(.folder(nested.id), to: drop, in: space))
            #expect(FolderPeek.entries(of: folder.id, isPrivate: false).compactMap(\.page?.id) == [pins[0].id, inner.id, pins[1].id, pins[2].id])
        }
    }

    /// A panel's rows come off a per-space line prepared once per library change: nested folders, a split's riders and
    /// the folder's own pages stay in the sidebar's order, and a change to the library rebuilds them.
    @Test func preparedEntriesKeepNestedFoldersAndSplitsInOrder() async throws {
        try await inWindow(pages: 0) { _, _, _ in
            let pages = try ["A", "B", "C", "D", "E", "F"].enumerated().map { i, name in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/prepared/\(i)")!, title: name, to: space))
            }
            let ids = pages.map(\.id)
            let layout = try #require(TabManager.SplitPair(ids: Array(ids[1...3]), shape: TileShape(regions: [.left, .topRight, .bottomRight])))
            Library.shared.addPinnedSplits([PinnedSplit(layout: layout)], in: space)
            let outer = try #require(Library.shared.addFolder(named: "Outer", with: Array(ids[0...3]), in: space))
            let inner = try #require(Library.shared.addFolder(named: "Inner", with: [ids[4]], in: space, parent: .some(outer.id)))
            let deep = try #require(Library.shared.addFolder(named: "Deep", with: [ids[5]], in: space, parent: .some(inner.id)))
            Library.shared.setFolderOpen(outer.id, false)
            func opened(_ folder: BookmarkFolder) -> BookmarkFolder {
                var open = folder
                open.isOpen = true
                open.tucked = nil
                return open
            }
            let expected: [FolderPeek.Entry] = [
                .page(pages[0], depth: 0), .page(pages[1], depth: 0), .page(pages[2], depth: 0), .page(pages[3], depth: 0),
                .folder(opened(inner), depth: 0), .page(pages[4], depth: 1), .folder(opened(deep), depth: 1), .page(pages[5], depth: 2),
            ]
            let builds = FolderPeek.debugPreparedBuilds
            #expect(FolderPeek.entries(of: outer.id, isPrivate: false) == expected)
            #expect(FolderPeek.debugPreparedBuilds == builds + 1)
            // Another folder in the same space reads off the same prepared line.
            #expect(FolderPeek.entries(of: inner.id, isPrivate: false)
                    == [.page(pages[4], depth: 0), .folder(opened(deep), depth: 0), .page(pages[5], depth: 1)])
            #expect(FolderPeek.debugPreparedBuilds == builds + 1)
            // A private window's line is prepared on its own, even with no live folder to leave out.
            #expect(FolderPeek.entries(of: outer.id, isPrivate: true) == expected)
            #expect(FolderPeek.debugPreparedBuilds == builds + 2)
            // A rename, a page added and a page removed each rebuild the line on the next hover.
            Library.shared.renameFolder(inner.id, to: "Renamed")
            let renamed = try #require(Library.shared.folder(inner.id))
            #expect(FolderPeek.entries(of: outer.id, isPrivate: false).contains(.folder(opened(renamed), depth: 0)))
            #expect(FolderPeek.debugPreparedBuilds == builds + 3)
            let added = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/prepared/g")!, title: "G", to: space))
            Library.shared.setFolder(of: added.id, to: outer.id)
            #expect(FolderPeek.entries(of: outer.id, isPrivate: false).compactMap(\.page?.id)
                    == [ids[0], ids[1], ids[2], ids[3], added.id, ids[4], ids[5]])
            #expect(FolderPeek.debugPreparedBuilds == builds + 4)
            Library.shared.removeBookmark(added.id)
            #expect(FolderPeek.entries(of: outer.id, isPrivate: false).compactMap(\.page?.id) == ids)
            #expect(FolderPeek.debugPreparedBuilds == builds + 5)
        }
    }

    /// A big folder with a split and a nested folder lists every row in the sidebar's order, and a nested folder
    /// reads off the same prepared line.
    @Test func aBigFolderPreviewKeepsSidebarOrderAcrossNestedRowsAndSplits() async throws {
        try await inWindow(pages: 0) { _, _, _ in
            var pages: [Bookmark] = []
            Library.shared.together {
                for i in 0..<200 {
                    if let page = Library.shared.addBookmark(url: URL(string: "http://127.0.13.\(i / 250).\(i % 250 + 1):9/big/\(i)")!,
                                                             title: "Page \(i)", to: space) {
                        pages.append(page)
                    }
                }
            }
            try #require(pages.count == 200)
            let ids = pages.map(\.id)
            let layout = try #require(TabManager.SplitPair(ids: Array(ids[20...22]), shape: TileShape(regions: [.left, .topRight, .bottomRight])))
            Library.shared.addPinnedSplits([PinnedSplit(layout: layout)], in: space)
            let big = try #require(Library.shared.addFolder(named: "Big", with: Array(ids[0...189]), in: space))
            let nested = try #require(Library.shared.addFolder(named: "Nested", with: Array(ids[190...199]), in: space, parent: .some(big.id)))
            Library.shared.setFolderOpen(big.id, false)
            var opened = nested
            opened.isOpen = true
            opened.tucked = nil
            let builds = FolderPeek.debugPreparedBuilds
            let clock = ContinuousClock()
            var entries: [FolderPeek.Entry] = []
            let cold = clock.measure { entries = FolderPeek.entries(of: big.id, isPrivate: false) }
            #expect(entries.count == 201)
            #expect(Array(entries.prefix(190)) == pages[0...189].map { FolderPeek.Entry.page($0, depth: 0) })
            #expect(entries[190] == .folder(opened, depth: 0))
            #expect(Array(entries.suffix(10)) == pages[190...199].map { FolderPeek.Entry.page($0, depth: 1) })
            #expect(FolderPeek.debugPreparedBuilds == builds + 1)
            let warm = clock.measure { entries = FolderPeek.entries(of: big.id, isPrivate: false) }
            #expect(entries.compactMap(\.page?.id) == ids)
            #expect(FolderPeek.entries(of: nested.id, isPrivate: false) == pages[190...199].map { FolderPeek.Entry.page($0, depth: 0) })
            #expect(FolderPeek.debugPreparedBuilds == builds + 1)
            print("FolderPeekTests 200 pages prepared: cold \(cold), warm \(warm)")
            // Loose, for a Mac busy with other builds: only a runaway cost fails.
            #expect(cold < .milliseconds(500))
            #expect(warm < .milliseconds(500))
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

    @Test func crossingAnotherFolderOnTheWayToThePanelKeepsThePanel() async throws {
        // To the right of the row, down toward the panel's foot: on its way. Straight down, back, or past its ends: not.
        let panelFrame = NSRect(x: 248, y: 100, width: 280, height: 300)
        #expect(FolderPeek.heads(from: NSPoint(x: 120, y: 115), to: NSPoint(x: 150, y: 147), toward: panelFrame))
        #expect(FolderPeek.heads(from: NSPoint(x: 120, y: 115), to: NSPoint(x: 160, y: 115), toward: panelFrame))
        #expect(!FolderPeek.heads(from: NSPoint(x: 120, y: 115), to: NSPoint(x: 120, y: 147), toward: panelFrame))
        #expect(!FolderPeek.heads(from: NSPoint(x: 120, y: 115), to: NSPoint(x: 122, y: 147), toward: panelFrame))
        #expect(!FolderPeek.heads(from: NSPoint(x: 120, y: 115), to: NSPoint(x: 90, y: 147), toward: panelFrame))
        #expect(!FolderPeek.heads(from: NSPoint(x: 120, y: 115), to: NSPoint(x: 150, y: 83), toward: panelFrame))
        // A panel on the sidebar's left, with the sidebar on the right.
        let left = NSRect(x: 372, y: 100, width: 280, height: 300)
        #expect(FolderPeek.heads(from: NSPoint(x: 780, y: 115), to: NSPoint(x: 750, y: 147), toward: left))
        #expect(!FolderPeek.heads(from: NSPoint(x: 780, y: 115), to: NSPoint(x: 800, y: 147), toward: left))

        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            let page = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/peek/b")!, title: "B", to: space))
            let second = try #require(Library.shared.addFolder(named: "Second", with: [page.id], in: space))
            Library.shared.setFolderOpen(second.id, false)
            let overlay = controller.root.overlay
            var first = try row(controller, folder.id), next = try row(controller, second.id)
            let from = first.convert(NSPoint(x: first.bounds.midX, y: first.bounds.midY), to: overlay)
            peek.debugPoint = from
            peek.rested(on: folder.id, row: first)
            let panel = try #require(peek.panel)
            // Across the next folder toward the panel: the panel stays this folder's.
            let nextFrame = next.convert(next.bounds, to: overlay)
            peek.debugPoint = NSPoint(x: nextFrame.maxX - 4, y: nextFrame.midY)
            #expect(FolderPeek.heads(from: from, to: try #require(peek.debugPoint), toward: panel.frame))
            peek.hover(nil, row: first)
            peek.hover(second.id, row: next)
            #expect(peek.folderID == folder.id)
            // On to the panel: the folder crossed never opens its own.
            peek.hover(nil, row: next)
            peek.debugPointer = .panel
            try await Task.sleep(for: .seconds(FolderPeekController.crossDelay + 0.2))
            #expect(peek.folderID == folder.id)
            // Resting on the folder crossed instead: its panel opens.
            peek.debugPointer = .row
            first = try row(controller, folder.id)
            next = try row(controller, second.id)
            peek.debugPoint = from
            peek.followPointer()
            peek.debugPoint = NSPoint(x: nextFrame.maxX - 4, y: nextFrame.midY)
            peek.hover(nil, row: first)
            peek.hover(second.id, row: next)
            #expect(peek.folderID == folder.id)
            try await Task.sleep(for: .seconds(FolderPeekController.crossDelay + 0.2))
            #expect(peek.folderID == second.id)
            // Straight down onto a folder: its panel at once.
            first = try row(controller, folder.id)
            let below = first.convert(first.bounds, to: overlay)
            peek.debugPoint = NSPoint(x: nextFrame.midX, y: nextFrame.midY)
            peek.followPointer()
            peek.debugPoint = NSPoint(x: nextFrame.midX, y: below.midY)
            peek.hover(nil, row: next)
            peek.hover(folder.id, row: first)
            #expect(peek.folderID == folder.id)
        }
    }

    @Test func neverWhileTheListsSlideAndItGoesWhenItsRowMoves() async throws {
        try await inWindow { controller, folder, _ in
            let peek = controller.folderPeek
            var row = try row(controller, folder.id)
            // A swipe between spaces holds hover in the sidebar: no panel opens, and an open one goes.
            defer { HoverHold.release() }
            HoverHold.hold(controller.sidebar) { false }
            peek.rested(on: folder.id, row: row)
            #expect(!peek.isOpen)
            HoverHold.release()
            peek.rested(on: folder.id, row: row)
            #expect(peek.isOpen)
            HoverHold.hold(controller.sidebar) { false }
            peek.followPointer()
            #expect(!peek.isOpen)
            HoverHold.release()
            // The row moved under the pointer, sideways or up and down: the panel goes.
            for shift in [NSPoint(x: 24, y: 0), NSPoint(x: 0, y: 12)] {
                row = try self.row(controller, folder.id)
                peek.rested(on: folder.id, row: row)
                #expect(peek.isOpen)
                peek.followPointer()
                #expect(peek.isOpen)
                row.setFrameOrigin(NSPoint(x: row.frame.minX + shift.x, y: row.frame.minY + shift.y))
                peek.followPointer()
                #expect(!peek.isOpen)
            }
        }
    }

    /// Rename chosen in a menu over another row: that row lights under the still pointer, and neither its card nor its
    /// panel comes out while the name is typed. The pointer coming onto it opens them, as ever.
    @Test(arguments: ["tab", "folder"])
    func aRowLitAsAMenuClosesOpensNothingUntilThePointerComesOntoIt(_ kind: String) async throws {
        try await inWindow { controller, folder, _ in
            let window = try #require(controller.window), list = controller.sidebar.list
            let named = try #require(controller.tabManager.selectedTab)
            let other = Tab(url: URL(string: "about:blank#other"), title: "Other", spaceID: space)
            controller.tabManager.adopt([other], in: space)
            let folderRow = try row(controller, folder.id)
            let row = try #require((kind == "tab" ? list.row(for: other) : folderRow) as? InteractiveView)
            window.orderFrontRegardless()
            var pointer = NSPoint(x: -100, y: -100)
            let active = SidebarView.appIsActive, landed = TouchPress.landedAt
            InteractiveView.debugPointerInWindow = { pointer }
            InteractiveView.heldButtons = { 0 }
            SidebarView.appIsActive = { true }
            TouchPress.landedAt = nil
            controller.previews.debugRow = row
            defer {
                MenuPanel.current?.close(animated: false)
                HoverHold.release()
                InteractiveView.debugPointerInWindow = nil
                InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
                SidebarView.appIsActive = active
                TouchPress.landedAt = landed
                controller.previews.hide()
                controller.previews.debugRow = nil
                window.makeFirstResponder(window.contentView)
            }
            let middle = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            let menu = try #require(MenuPanel.show(menu: SidebarMenus.itemMenu(for: .tab(named.id), controller: controller), from: row,
                                                   placement: .at(NSPoint(x: middle.x - 20, y: middle.y + 20))))
            pointer = middle
            try await Task.sleep(for: .milliseconds(50))
            try #require(menu.bounds.contains(menu.convert(pointer, from: nil)) && !row.isHovered, "the menu covers the row")
            for (code, characters) in [(UInt16(15), "ren"), (36, "\r")] {
                let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                        context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
                #expect(menu.handleKey(key))
            }
            let opensAfter = Duration.seconds(Tokens.Motion.previewDelay + 0.3)
            try await Task.sleep(for: opensAfter)
            #expect((list.row(for: named) as? TabRowView)?.isRenaming == true)
            #expect(row.isHovered)
            #expect(!controller.previews.isShowing && !controller.folderPeek.isOpen)
            // Off the row and back.
            row.isHovered = false
            row.isHovered = true
            try await Task.sleep(for: opensAfter)
            #expect(kind == "tab" ? controller.previews.isShowing : controller.folderPeek.isOpen)
        }
    }

    @Test func aNarrowWindowKeepsThePanelInside() async throws {
        for onRight in [false, true] {
            let was = BrowserRootView.sidebarOnRight
            defer { BrowserRootView.sidebarOnRight = was }
            BrowserRootView.sidebarOnRight = onRight
            try await inWindow { controller, folder, _ in
                let window = try #require(controller.window)
                window.setFrame(NSRect(origin: window.frame.origin, size: Tokens.Metric.windowMinSize), display: false)
                controller.root.frame = NSRect(origin: .zero, size: Tokens.Metric.windowMinSize)
                controller.root.sidebarWidth = Tokens.Metric.sidebarMaxWidth
                controller.root.needsLayout = true
                controller.root.layoutSubtreeIfNeeded()
                let peek = controller.folderPeek
                peek.rested(on: folder.id, row: try row(controller, folder.id))
                let panel = try #require(peek.panel)
                let bounds = controller.root.overlay.bounds
                #expect(panel.frame.minX >= Tokens.Space.x2 && panel.frame.maxX <= bounds.width - Tokens.Space.x2, "\(panel.frame) in \(bounds)")
                #expect(panel.frame.width == Tokens.Metric.folderPeekWidth)
            }
        }
    }

    @Test func aFolderOfTwoHundredPagesOpensAndFiltersQuickly() async throws {
        try await inWindow(pages: 200) { controller, folder, pins in
            let peek = controller.folderPeek
            let row = try row(controller, folder.id)
            let clock = ContinuousClock()
            let open = clock.measure {
                peek.rested(on: folder.id, row: row)
                peek.panel?.layoutSubtreeIfNeeded()
            }
            let panel = try #require(peek.panel)
            #expect(panel.pages.count == pins.count)
            // Twelve lines tall at most, the rest scrolled to.
            #expect(panel.frame.height == panel.fittingHeight)
            #expect(panel.frame.maxY <= controller.root.overlay.bounds.height)
            let filter = try #require(panel.filter)
            let typed = clock.measure {
                for query in ["p", "pa", "pag", "page", "page 1", "page 19", "page 199"] {
                    filter.stringValue = query
                    panel.applyFilter()
                    panel.layoutSubtreeIfNeeded()
                }
            }
            #expect(panel.pages.map(\.id) == [pins[199].id])
            let changed = clock.measure { Library.shared.removeBookmark(pins[0].id) }
            #expect(peek.isOpen)
            print("FolderPeekTests 200 pages: open \(open), seven letters \(typed), a library change \(changed)")
            // Loose, for a Mac busy with other builds: only a runaway cost fails.
            #expect(open < .milliseconds(500))
            #expect(typed < .milliseconds(1500))
            #expect(changed < .milliseconds(500))
        }
    }

    /// A shut folder's preview loads only the page rows in view; scrolling and filtering load what they bring.
    @Test func folderPreviewLoadsOnlyVisibleRows() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<120).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.1.\(i / 250).\(i % 250 + 1):9/peek/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            let nested = try (0..<10).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.3.0.\(i + 1):9/nested/\(i)")!, title: "Nested \(i)", to: space))
            }
            let inner = try #require(Library.shared.addFolder(named: "Nested", with: nested.map(\.id), in: space, parent: .some(folder.id)))
            Library.shared.setFolderOpen(folder.id, false)
            Library.shared.setFolderOpen(inner.id, false)
            var hosts = Set<String>()
            FaviconStore.debugPrefetch = { url in
                if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.") { hosts.insert(host) }
            }
            defer { FaviconStore.debugPrefetch = nil }
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            for _ in 0..<40 {
                if !hosts.isEmpty { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(panel.pages.count == pages.count + nested.count)
            #expect(hosts.count > 0)
            #expect(hosts.count <= FolderPeekPanel.maxRows + 1)
            #expect(hosts.allSatisfy { $0.hasPrefix("127.1.") })
            let beforeSearch = hosts.count
            let filter = try #require(panel.filter)
            filter.stringValue = "Nested 2"
            panel.applyFilter()
            panel.layoutSubtreeIfNeeded()
            for _ in 0..<40 {
                if hosts.contains("127.3.0.3") { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(hosts.contains("127.3.0.3"))
            #expect(hosts.count > beforeSearch)
            filter.stringValue = ""
            panel.applyFilter()
            panel.layoutSubtreeIfNeeded()
            let beforeScroll = hosts.count
            let scroll = try #require(scrollView(in: panel))
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: 0, y: max(0, (scroll.documentView?.bounds.height ?? 0) - clip.bounds.height)))
            scroll.reflectScrolledClipView(clip)
            panel.layoutSubtreeIfNeeded()
            for _ in 0..<40 {
                if hosts.count > beforeScroll { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(hosts.count > beforeScroll)
            #expect(hosts.count < pages.count + nested.count)
            peek.hide()
        }
    }

    /// Filtering before the deferred pass starts drops the old rows' work instead of still fetching them.
    @Test func changingFilterBeforeDelayCancelsPreviousPrefetch() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<120).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.7.0.\(i + 1):9/cancel/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            let only = try #require(Library.shared.addBookmark(url: URL(string: "http://127.7.1.1:9/cancel/only")!,
                                                              title: "Only Match", to: space))
            Library.shared.setFolder(of: only.id, to: folder.id)
            Library.shared.setFolderOpen(folder.id, false)
            var hosts = Set<String>()
            FaviconStore.debugPrefetch = { url in
                if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.7.") { hosts.insert(host) }
            }
            defer { FaviconStore.debugPrefetch = nil }
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let filter = try #require(panel.filter)
            filter.stringValue = "Only Match"
            panel.applyFilter()
            panel.layoutSubtreeIfNeeded()
            for _ in 0..<40 {
                if hosts.contains("127.7.1.1") { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            try await Task.sleep(for: .milliseconds(200))
            #expect(hosts == ["127.7.1.1"])
            peek.hide()
        }
    }

    /// Stopping the preview's prefetch is final, even when layout runs again while the panel is going.
    @Test func stoppingPrefetchCancelsPendingAndLaterLayouts() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<20).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.8.0.\(i + 1):9/stopped/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            Library.shared.setFolderOpen(folder.id, false)
            var hosts = Set<String>()
            FaviconStore.debugPrefetch = { url in
                if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.8.") { hosts.insert(host) }
            }
            defer { FaviconStore.debugPrefetch = nil }
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            panel.stopPrefetching()
            panel.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            #expect(hosts.isEmpty)
            peek.hide()
        }
    }

    /// Opening a folder asks only for icons of rows in view, never every page it holds.
    @Test func openedFolderLoadsOnlyVisibleRows() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<120).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.4.0.\(i + 1):9/open/\(i)")!, title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            var hosts = Set<String>()
            FaviconStore.debugPrefetch = { url in
                if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.4.") { hosts.insert(host) }
            }
            defer { FaviconStore.debugPrefetch = nil }
            controller.listSetFolderOpen(folder.id, true)
            _ = try row(controller, folder.id)
            controller.sidebar.layoutSubtreeIfNeeded()
            for _ in 0..<40 {
                if !hosts.isEmpty { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(hosts.count > 0)
            #expect(hosts.count < pages.count)
        }
    }

    /// A huge folder keeps row views for the visible lines only, not one for every page.
    @Test func aHugeFolderBuildsOnlyVisibleLines() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<600).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.6.\(i / 250).\(i % 250 + 1):9/huge/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            Library.shared.setFolderOpen(folder.id, false)
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let scroll = try #require(scrollView(in: panel))
            let lines = scroll.documentView?.subviews.compactMap { $0 as? InteractiveView } ?? []
            #expect(panel.pages.count == pages.count)
            #expect(lines.count > 0)
            #expect(lines.count <= FolderPeekPanel.maxRows + 1)
            peek.hide()
        }
    }

    /// Keys and filtering keep their page index, highlight, and bounded row set while the list is virtualized.
    @Test func aLargeFolderKeepsHighlightAndFilterInStep() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            @MainActor func suffix(_ index: Int) -> String {
                "\(Character(UnicodeScalar(97 + index % 26)!))\(index / 26)"
            }
            let pins = try (0..<100).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://localhost:9/peek/\(suffix(i))")!,
                                                        title: "Page \(i)", to: space))
            }
            for pin in pins { Library.shared.setFolder(of: pin.id, to: folder.id) }
            Library.shared.setFolderOpen(folder.id, false)
            let pointer = InteractiveView.debugPointerInWindow
            InteractiveView.debugPointerInWindow = { NSPoint(x: -10_000, y: -10_000) }
            defer { InteractiveView.debugPointerInWindow = pointer }
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let scroll = try #require(scrollView(in: panel))
            @MainActor func rows() -> [InteractiveView] {
                (scroll.documentView?.subviews.compactMap { $0 as? InteractiveView } ?? []).sorted { $0.frame.minY < $1.frame.minY }
            }
            #expect(rows().count <= FolderPeekPanel.maxRows + 1)
            for _ in 0..<91 { panel.move(1) }
            panel.layoutSubtreeIfNeeded()
            #expect(panel.highlighted == 90, "highlighted \(String(describing: panel.highlighted))")
            #expect(panel.highlightedPage?.id == pins[90].id)
            #expect(rows().filter { $0.isSelected }.count == 1)
            #expect(rows().count <= FolderPeekPanel.maxRows + 1)

            let filter = try #require(panel.filter)
            filter.stringValue = "Page 7"
            panel.applyFilter()
            panel.layoutSubtreeIfNeeded()
            #expect(panel.highlightedPage?.id == pins[7].id, "first match \(panel.highlightedPage?.title ?? "none")")
            // Page 7, the pages ending in 7, and 70 through 79 all contain "7".
            #expect(rows().count == 19, "rows \(rows().count), pages \(panel.pages.count)")
            filter.stringValue = "nothing like this"
            panel.applyFilter()
            #expect(panel.pages.isEmpty)
            #expect(panel.highlighted == nil)
            #expect(rows().isEmpty)
            filter.stringValue = ""
            panel.applyFilter()
            panel.layoutSubtreeIfNeeded()
            #expect(panel.pages.count == 100)
            #expect(rows().count <= FolderPeekPanel.maxRows + 1)
            peek.hide()
        }
    }

    /// Key scrolling above the view limit leaves the lit page alone until the pointer moves again.
    @Test func aLargeFolderLeavesTheLitPageToTheKeysUnderARestingPointer() async throws {
        try await inWindow(pages: FolderPeekPanel.viewLimit + 8) { controller, folder, pins in
            let window = try #require(controller.window)
            window.setFrameOrigin(NSPoint(x: -6000, y: 200))
            window.orderFrontRegardless()
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let scroll = try #require(scrollView(in: panel))
            @MainActor func rows() -> [InteractiveView] {
                (scroll.documentView?.subviews.compactMap { $0 as? InteractiveView } ?? []).sorted { $0.frame.minY < $1.frame.minY }
            }
            let first = try #require(rows().first)
            var pointer = first.convert(NSPoint(x: first.bounds.midX, y: first.bounds.height * 3.5), to: nil)
            InteractiveView.debugPointerInWindow = { pointer }
            InteractiveView.heldButtons = { 0 }
            defer {
                InteractiveView.debugPointerInWindow = nil
                InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            }
            @MainActor func hovered() -> Int? {
                rows().forEach { $0.refreshHover() }
                return rows().firstIndex { $0.isHovered }
            }
            #expect(hovered() == 3)
            #expect(panel.highlighted == 3)
            for _ in 0..<pins.count {
                if panel.highlighted == pins.count - 1 { break }
                panel.move(1)
                _ = hovered()
            }
            #expect(panel.highlightedPage?.id == pins[pins.count - 1].id)
            #expect(rows().count <= FolderPeekPanel.maxRows + 1)
            let under = try #require(hovered())
            let underPage = Int(round(rows()[under].frame.minY / FolderPeekPanel.rowHeight))
            #expect(panel.highlighted == pins.count - 1)
            pointer.x += 3
            let moved = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: pointer, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 0, pressure: 0))
            panel.mouseMoved(with: moved)
            #expect(panel.highlighted == underPage)
            peek.hide()
        }
    }

    /// VoiceOver keeps every page in a large preview even though ordinary layout materializes only visible rows.
    @Test func voiceOverKeepsEveryLargeFolderLine() async throws {
        FolderPeekPanel.debugKeepsEveryLineForVoiceOver = true
        defer { FolderPeekPanel.debugKeepsEveryLineForVoiceOver = false }
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<60).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.11.0.\(i + 1):9/voiceover/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            Library.shared.setFolderOpen(folder.id, false)
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let scroll = try #require(scrollView(in: panel))
            let rows = scroll.documentView?.subviews.compactMap { $0 as? InteractiveView } ?? []
            #expect(panel.pages.count == pages.count)
            #expect(rows.count == pages.count)
            peek.hide()
        }
    }

    /// Favourites, and the same grid for pinned tiles, ask for icons only while their tiles are in view.
    @Test func onlyVisibleFavoriteTilesAskForIcons() async throws {
        try await inWindow(pages: 0) { controller, _, _ in
            let favorites: [(Bookmark, partners: [Bookmark])] = (0..<60).map { i in
                (Bookmark(url: URL(string: "http://127.2.\(i / 250).\(i % 250 + 1):9/favorite/\(i)")!, title: "Favorite \(i)"),
                 partners: [])
            }
            var hosts = Set<String>()
            FaviconStore.debugPrefetch = { url in
                if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.2.") { hosts.insert(host) }
            }
            defer { FaviconStore.debugPrefetch = nil }
            let sidebar = controller.sidebar
            sidebar.favorites.reload(favorites: favorites, selectedID: nil)
            sidebar.layoutSubtreeIfNeeded()
            let grid = sidebar.favorites
            let visible = visibleHosts(of: favorites.map(\.0), in: grid)
            let bottom = favorites[59].0
            let bottomHost = try #require(bottom.url.host())
            let bottomTile = try #require(grid.tile(for: bottom.id))
            #expect(visible.count > 0 && visible.count < favorites.count)
            #expect(!bottomTile.frame.intersects(grid.visibleRect))
            for _ in 0..<80 {
                if hosts == visible { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            // The whole first viewport is done; the bottom tile is still out of sight and unfetched.
            #expect(hosts == visible)
            #expect(!hosts.contains(bottomHost))
            let scroll = sidebar.favoritesScroll
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: 0, y: max(0, grid.bounds.height - clip.bounds.height)))
            scroll.reflectScrolledClipView(clip)
            NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: clip)
            #expect(bottomTile.frame.intersects(grid.visibleRect))
            for _ in 0..<80 {
                if hosts.contains(bottomHost) { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(hosts.contains(bottomHost))
            #expect(hosts.count < favorites.count)
        }
    }

    @Test func hoveringAPinnedTilePreviewsItsPageWithoutOpeningIt() async throws {
        let saved = SidebarView.pinnedTabsAsTiles
        let buttons = SidebarView.pressedButtons
        defer {
            SidebarView.pinnedTabsAsTiles = saved
            SidebarView.pressedButtons = buttons
        }
        SidebarView.pinnedTabsAsTiles = true
        SidebarView.pressedButtons = { 0 }
        try await inWindow { controller, _, _ in
            let window = try #require(controller.window)
            window.alphaValue = 0
            window.orderFrontRegardless()
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.org/preview")!, title: "Preview", to: space))
            controller.reloadPinnedTiles()
            controller.root.layoutSubtreeIfNeeded()
            let tile = try #require(controller.sidebar.pinnedTiles.tile(for: pin.id) as? FavoriteTile)
            controller.previews.debugRow = tile
            defer { controller.previews.hide() }
            tile.isHovered = true
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay + 0.3))
            #expect(controller.previews.isShowing)
            #expect(controller.tabManager.bookmarkTab(for: pin.id) == nil)
            tile.isHovered = false
            try await Task.sleep(for: .milliseconds(400))
            #expect(!controller.previews.isShowing)
        }
    }

    /// The pinned tile grid asks for icons only while its tiles are in view.
    @Test func onlyVisiblePinnedTilesAskForIcons() async throws {
        let saved = UserDefaults.standard.object(forKey: SidebarView.pinnedTilesKey)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: SidebarView.pinnedTilesKey) }
            else { UserDefaults.standard.removeObject(forKey: SidebarView.pinnedTilesKey) }
        }
        SidebarView.pinnedTabsAsTiles = true
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        let pins = try (0..<60).map { i in
            try #require(Library.shared.addBookmark(url: URL(string: "http://127.15.\(i / 250).\(i % 250 + 1):9/pinned/\(i)")!,
                                                    title: "Pinned \(i)", to: space))
        }
        var hosts = Set<String>()
        FaviconStore.debugPrefetch = { url in
            if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.15.") { hosts.insert(host) }
        }
        defer { FaviconStore.debugPrefetch = nil }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { controller.window?.close() }
        controller.reloadPinnedTiles()
        controller.root.layoutSubtreeIfNeeded()
        controller.sidebar.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.pinnedTiles
        let visible = visibleHosts(of: pins, in: grid)
        let bottom = pins[59]
        let bottomHost = try #require(bottom.url.host())
        let bottomTile = try #require(grid.tile(for: bottom.id))
        #expect(controller.sidebar.pinnedTiles.tileIDs.count == pins.count)
        #expect(visible.count > 0 && visible.count < pins.count)
        #expect(!bottomTile.frame.intersects(grid.visibleRect))
        for _ in 0..<80 {
            if hosts == visible { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        // The first viewport is done; the bottom tile is still out of sight and unfetched.
        #expect(hosts == visible)
        #expect(!hosts.contains(bottomHost))
        let scroll = controller.sidebar.favoritesScroll
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: max(0, controller.sidebar.favorites.bounds.height - clip.bounds.height)))
        scroll.reflectScrolledClipView(clip)
        NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: clip)
        #expect(bottomTile.frame.intersects(grid.visibleRect))
        for _ in 0..<80 {
            if hosts.contains(bottomHost) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(hosts.contains(bottomHost))
        #expect(hosts.count < pins.count)
    }

    /// A new window asks for its visible favorite tiles' icons once the grid becomes visible, and the tiles follow
    /// the icons as they arrive.
    @Test func favoriteGridLoadsIconsOnFirstWindowLayout() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        var hosts = Set<String>()
        FaviconStore.debugPrefetch = { url in
            if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.5.") { hosts.insert(host) }
        }
        defer { FaviconStore.debugPrefetch = nil }
        let favorites = (0..<60).map { i in
            Library.shared.addFavorite(url: URL(string: "http://127.5.\(i / 250).\(i % 250 + 1):9/favorite/\(i)")!,
                                       title: "Favorite \(i)", in: profile)
        }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        controller.sidebar.layoutSubtreeIfNeeded()
        for _ in 0..<40 {
            if !hosts.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(hosts.count > 0)
        #expect(hosts.count < favorites.count)

        let tile = try #require(controller.sidebar.tile(for: favorites[0].id) as? FavoriteTile)
        let icon = try #require(tile.pageIcons.first)
        let image = try #require(NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil))
        FaviconStore.shared.remember(image, for: favorites[0].url)
        #expect(icon.image != nil)
    }

    /// Revealing the hidden sidebar starts the visible-icon pass for both its grids and its list.
    @Test func showingHiddenSidebarLoadsVisibleFavoritesAndRows() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        controller.root.setSidebarForm(.hidden, animated: false)
        controller.root.layoutSubtreeIfNeeded()

        var hosts = Set<String>()
        var requested: [String] = []
        FaviconStore.debugPrefetch = { url in
            if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.9.") {
                hosts.insert(host)
                requested.append(url.path)
            }
        }
        defer { FaviconStore.debugPrefetch = nil }
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.9.1.1:9/pin")!,
                                                         title: "Pinned reveal", to: space, at: 0))
        let favorites = (0..<60).map { i in
            Library.shared.addFavorite(url: URL(string: "http://127.9.0.\(i + 1):9/favorite/\(i)")!,
                                       title: "Favorite \(i)", in: profile)
        }
        controller.sidebar.favorites.reload(favorites: favorites.map { ($0, []) }, selectedID: nil)
        controller.sidebar.list.reload(animated: false)
        controller.root.layoutSubtreeIfNeeded()
        controller.sidebar.layoutSubtreeIfNeeded()
        #expect(controller.root.sidebarForm == .hidden)
        #expect(!controller.sidebar.favorites.isVisibleForPrefetch)
        #expect(!controller.sidebar.pinnedTiles.isVisibleForPrefetch)
        #expect(!controller.sidebar.list.isVisibleForPrefetch)
        try await Task.sleep(for: .milliseconds(250))
        #expect(hosts.isEmpty, "requested while hidden: \(requested.prefix(5))")
        #expect(controller.sidebar.tile(for: favorites[0].id) != nil)
        #expect(controller.sidebar.list.debugItems.contains { if case .bookmark(let id) = $0 { id == pin.id } else { false } })

        controller.root.setSidebarForm(.full, animated: false)
        controller.root.layoutSubtreeIfNeeded()
        for _ in 0..<40 {
            if hosts.contains("127.9.0.1"), hosts.contains("127.9.1.1") { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(hosts.contains("127.9.0.1"))
        #expect(hosts.contains("127.9.1.1"))
        #expect(hosts.count < favorites.count)
        #expect(controller.sidebar.favorites.isVisibleForPrefetch)
        #expect(controller.sidebar.pinnedTiles.isVisibleForPrefetch)
        #expect(controller.sidebar.list.isVisibleForPrefetch)
    }

    /// A window opened with its sidebar hidden asks for no icons until the sidebar is shown.
    @Test func windowOpenedWithHiddenSidebarLoadsIconsOnlyWhenShown() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                 sidebarVisible: false)
        defer { controller.window?.close() }

        var hosts = Set<String>()
        var requested: [String] = []
        FaviconStore.debugPrefetch = { url in
            if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.13.") {
                hosts.insert(host)
                requested.append(url.path)
            }
        }
        defer { FaviconStore.debugPrefetch = nil }
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.13.1.1:9/pin")!,
                                                         title: "Hidden pin", to: space, at: 0))
        let favorites = (0..<60).map { i in
            Library.shared.addFavorite(url: URL(string: "http://127.13.0.\(i + 1):9/favorite/\(i)")!,
                                       title: "Hidden favorite \(i)", in: profile)
        }
        controller.sidebar.favorites.reload(favorites: favorites.map { ($0, []) }, selectedID: nil)
        controller.sidebar.list.reload(animated: false)
        controller.root.layoutSubtreeIfNeeded()
        controller.sidebar.layoutSubtreeIfNeeded()
        #expect(controller.root.sidebarForm == .hidden)
        #expect(!controller.sidebar.favorites.isVisibleForPrefetch)
        #expect(!controller.sidebar.pinnedTiles.isVisibleForPrefetch)
        #expect(!controller.sidebar.list.isVisibleForPrefetch)
        try await Task.sleep(for: .milliseconds(250))
        #expect(hosts.isEmpty, "requested while hidden: \(requested.prefix(5))")
        #expect(controller.sidebar.tile(for: favorites[0].id) != nil)
        #expect(controller.sidebar.list.debugItems.contains { if case .bookmark(let id) = $0 { id == pin.id } else { false } })

        controller.root.setSidebarForm(.full, animated: false)
        controller.root.layoutSubtreeIfNeeded()
        for _ in 0..<40 {
            if hosts.contains("127.13.0.1"), hosts.contains("127.13.1.1") { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(hosts.contains("127.13.0.1"))
        #expect(hosts.contains("127.13.1.1"))
        #expect(hosts.count < favorites.count)
    }

    /// The Whole Screen hides the sidebar with its icons; leaving it starts the visible-icon pass again.
    @Test func wholeScreenHidesSidebarIconPrefetchUntilItLeaves() async throws {
        try await inWindow(pages: 0) { controller, _, _ in
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
            controller.root.isImmersive = true
            controller.root.layoutSubtreeIfNeeded()

            var hosts = Set<String>()
            var requested: [String] = []
            FaviconStore.debugPrefetch = { url in
                if url.scheme == "http", url.port == 9, let host = url.host(), host.hasPrefix("127.16.") {
                    hosts.insert(host)
                    requested.append(url.path)
                }
            }
            defer { FaviconStore.debugPrefetch = nil }
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.16.1.1:9/pin")!,
                                                             title: "Whole Screen pin", to: space, at: 0))
            let favorites = (0..<60).map { i in
                Library.shared.addFavorite(url: URL(string: "http://127.16.0.\(i + 1):9/favorite/\(i)")!,
                                           title: "Whole Screen favorite \(i)", in: profile)
            }
            controller.sidebar.favorites.reload(favorites: favorites.map { ($0, []) }, selectedID: nil)
            controller.sidebar.list.reload(animated: false)
            controller.root.layoutSubtreeIfNeeded()
            controller.sidebar.layoutSubtreeIfNeeded()
            #expect(controller.root.isImmersive)
            #expect(!controller.root.chromeSidebarShown)
            #expect(!controller.sidebar.favorites.isVisibleForPrefetch)
            #expect(!controller.sidebar.pinnedTiles.isVisibleForPrefetch)
            #expect(!controller.sidebar.list.isVisibleForPrefetch)
            try await Task.sleep(for: .milliseconds(250))
            #expect(hosts.isEmpty, "requested in Whole Screen: \(requested.prefix(5))")

            controller.root.isImmersive = false
            controller.root.layoutSubtreeIfNeeded()
            for _ in 0..<40 {
                if hosts.contains("127.16.0.1"), hosts.contains("127.16.1.1") { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(hosts.contains("127.16.0.1"))
            #expect(hosts.contains("127.16.1.1"))
            #expect(hosts.count < favorites.count)
            #expect(controller.sidebar.favorites.isVisibleForPrefetch)
            #expect(controller.sidebar.pinnedTiles.isVisibleForPrefetch)
            #expect(controller.sidebar.list.isVisibleForPrefetch)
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

    /// A preview row shows its icon when the fetch arrives while the panel is open, and a later opening reads the cache.
    @Test func previewRowShowsItsIconWhenFetchArrives() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pins = try (0..<3).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.12.0.\(i + 1):9/peek/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for pin in pins { Library.shared.setFolder(of: pin.id, to: folder.id) }
            Library.shared.setFolderOpen(folder.id, false)
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            await Task.yield()
            let icons = rowIcons(in: panel)
            #expect(icons.count == pins.count)
            #expect(icons.allSatisfy { $0.image == nil })

            let image = try #require(NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil))
            FaviconStore.shared.remember(image, for: pins[0].url)
            #expect(icons[0].image != nil)
            #expect(icons.dropFirst().allSatisfy { $0.image == nil })
            peek.hide()

            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let next = try #require(peek.panel)
            next.layoutSubtreeIfNeeded()
            let nextIcons = rowIcons(in: next)
            #expect(nextIcons[0].image != nil)
            peek.hide()
        }
    }

    /// Filtering out every preview row releases its favicon observer, not only its view.
    @Test func previewRowsReleaseFaviconObserversWhenFilteredOut() async throws {
        try await inWindow(pages: 0) { controller, folder, _ in
            let pages = try (0..<10).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.10.0.\(i + 1):9/observer/\(i)")!,
                                                        title: "Page \(i)", to: space))
            }
            for page in pages { Library.shared.setFolder(of: page.id, to: folder.id) }
            Library.shared.setFolderOpen(folder.id, false)
            let peek = controller.folderPeek
            let before = FaviconStore.shared.updated.observerCount
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let opened = FaviconStore.shared.updated.observerCount
            #expect(FaviconStore.shared.updated.observerCount > before)
            let filter = try #require(panel.filter)
            filter.stringValue = "nothing like this"
            panel.applyFilter()
            try await Task.sleep(for: .milliseconds(100))
            #expect(FaviconStore.shared.updated.observerCount < opened)
            #expect(FaviconStore.shared.updated.observerCount <= before)
            peek.hide()
        }
    }

    /// The page rows' favicon views, in the order the rows were added.
    private func rowIcons(in view: NSView) -> [FaviconView] {
        view.subviews.flatMap { child -> [FaviconView] in
            if let icon = child as? FaviconView { return [icon] }
            return rowIcons(in: child)
        }
    }

    /// The panel puts its content inside its surface view, so the scroll view is not a direct subview.
    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews {
            if let scroll = scrollView(in: child) { return scroll }
        }
        return nil
    }

    /// The hosts of the grid's tiles whose frames intersect the part of the grid its scroll view shows.
    private func visibleHosts(of items: [Bookmark], in grid: FavoritesView) -> Set<String> {
        Set(items.compactMap { item -> String? in
            guard let tile = grid.tile(for: item.id), let host = item.url.host() else { return nil }
            return tile.convert(tile.bounds, to: grid).intersects(grid.visibleRect) ? host : nil
        })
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

    @Test func aFilterClickedAtOnceGivesTheKeyboardBackToThePage() async throws {
        try await inWindow(pages: FolderPeek.filterThreshold + 1) { controller, folder, _ in
            let peek = controller.folderPeek
            let window = try #require(controller.window)
            let webView = try #require(controller.tabManager.selectedTab).ensureWebView()
            if webView.window !== window { window.contentView?.addSubview(webView) }
            #expect(window.makeFirstResponder(webView))
            #expect(controller.selectedWebView === webView)
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let filter = try #require(peek.panel?.filter)
            // Clicked before the pointer was ever seen on the panel.
            #expect(window.makeFirstResponder(filter.field))
            #expect(filter.field.currentEditor() != nil)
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

    /// Rows coming and going under a pointer at rest, as the list narrows or scrolls by key, leave the lit page to the
    /// keys.
    @Test func aRestingPointerLeavesTheLitPageToTheKeys() async throws {
        try await inWindow(pages: FolderPeekPanel.maxRows + 6) { controller, folder, pins in
            let window = try #require(controller.window)
            window.setFrameOrigin(NSPoint(x: -6000, y: 200))
            window.orderFrontRegardless()
            let peek = controller.folderPeek
            peek.rested(on: folder.id, row: try row(controller, folder.id))
            let panel = try #require(peek.panel)
            panel.layoutSubtreeIfNeeded()
            let scroll = try #require(panel.subviews.flatMap(\.subviews).compactMap { $0 as? NSScrollView }.first)
            @MainActor func rows() -> [InteractiveView] { scroll.documentView?.subviews.compactMap { $0 as? InteractiveView } ?? [] }
            let first = try #require(rows().first)
            var pointer = first.convert(NSPoint(x: first.bounds.midX, y: first.bounds.height * 3.5), to: nil)
            // Just inside the list's edges, where a row only peeks out.
            let edge = FolderPeekPanel.pad / 2
            let top = first.convert(NSPoint(x: first.bounds.midX, y: edge), to: nil)
            let bottom = first.convert(NSPoint(x: first.bounds.midX, y: FolderPeekPanel.rowHeight * CGFloat(FolderPeekPanel.maxRows) + edge), to: nil)
            InteractiveView.debugPointerInWindow = { pointer }
            InteractiveView.heldButtons = { 0 }
            defer {
                InteractiveView.debugPointerInWindow = nil
                InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            }
            /// The row under the pointer, once the rows' tracking areas have looked.
            @MainActor func hovered() -> Int? {
                rows().forEach { $0.refreshHover() }
                return rows().firstIndex { $0.isHovered }
            }
            #expect(hovered() == 3 && panel.highlighted == 3)

            // Typed: the first match is lit, not the one now under the pointer.
            @MainActor func typeFilter() throws {
                panel.filter?.stringValue = "peek"
                panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
                try #require(rows().count == pins.count)
            }
            try typeFilter()
            #expect(hovered() == 3 && panel.highlighted == 0)
            // ↓ goes on to the last one, the list scrolling under the pointer.
            for step in 1..<pins.count {
                panel.move(1)
                _ = hovered()
                #expect(panel.highlighted == step)
            }
            let under = try #require(hovered())
            #expect(under > 3 && under < pins.count - 1)
            // The pointer moving on its row lights it.
            pointer.x += 3
            let moved = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: pointer, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            panel.mouseMoved(with: moved)
            #expect(panel.highlighted == under)
            // Off its row and back to where it rested, it lights it again.
            let rest = pointer
            panel.move(-1)
            pointer.y -= FolderPeekPanel.rowHeight
            panel.mouseMoved(with: moved)
            #expect(hovered() == under + 1 && panel.highlighted == under + 1)
            pointer = rest
            #expect(hovered() == under && panel.highlighted == under)
            // So does a scroll by hand.
            panel.move(1)
            scroll.contentView.scroll(to: .zero)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
            #expect(hovered() == 3 && panel.highlighted == 3)

            // At the list's edges the page just lit is itself carried out from under the pointer, and stays lit.
            pointer = bottom
            #expect(hovered() == FolderPeekPanel.maxRows && panel.highlighted == FolderPeekPanel.maxRows)
            try typeFilter()
            #expect(hovered() == FolderPeekPanel.maxRows && panel.highlighted == 0)
            for step in 1..<pins.count {
                panel.move(1)
                _ = hovered()
                #expect(panel.highlighted == step)
            }
            pointer = top
            let from = try #require(hovered())
            #expect(from > 1 && panel.highlighted == from)
            for step in (0..<from).reversed() {
                panel.move(-1)
                _ = hovered()
                #expect(panel.highlighted == step)
            }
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

    /// The window's content drawn from its layers at 2x, never captured.
    private func render(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let layer = try #require(view.layer)
        let scale: CGFloat = 2
        let size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: scale, y: scale)
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        return rep
    }

    /// The panel in its window: beside the sidebar on either side, a long folder's, and with the mini player docked.
    @Test func inTheWindowBesideTheSidebar() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let onRight = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight } }
        try FileManager.default.createDirectory(at: PanelPolishShots.shots, withIntermediateDirectories: true)
        let names = ["Roadmap", "Design Review", "Release Notes", "Sprint Board", "Budget", "Hiring Plan", "Team Calendar", "Metrics", "Support Queue", "Style Guide",
                     "Onboarding", "Postmortems", "Changelog", "Brand Kit"]
        let icons = ["map", "paintbrush", "doc.text", "square.grid.2x2", "chart.bar", "person.2", "calendar", "chart.line.uptrend.xyaxis", "tray.full", "textformat",
                     "figure.walk", "exclamationmark.triangle", "list.bullet", "swatchpalette"]
        func pins(_ count: Int) throws -> [UUID] {
            try (0..<count).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/shot/\(UUID().uuidString)")!, title: names[i], icon: icons[i], to: space)).id
            }
        }
        _ = try pins(2)
        let small = try #require(Library.shared.addFolder(named: "Work", with: try pins(4), in: space))
        let big = try #require(Library.shared.addFolder(named: "Reading", with: try pins(14), in: space))
        let other = try #require(Library.shared.addFolder(named: "Travel", with: try pins(3), in: space))
        for id in [small.id, big.id, other.id] { Library.shared.setFolderOpen(id, false) }
        let variants: [(name: String, right: Bool, folder: UUID, docked: Bool, query: String?)] = [
            ("left", false, small.id, false, nil), ("right", true, small.id, false, nil), ("right-filter", true, big.id, false, "re"),
            ("dock", false, big.id, true, nil), ("dock-right", true, other.id, true, nil),
        ]
        for variant in variants {
            if BrowserRootView.sidebarOnRight != variant.right { BrowserRootView.sidebarOnRight = variant.right }
            for dark in [false, true] {
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "GitHub")
                _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Hacker News")
                let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Big Buck Bunny")
                manager.select(first)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 620))
                defer { controller.folderPeek.hide(); controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.root.frame = NSRect(x: 0, y: 0, width: 900, height: 620)
                controller.root.layoutSubtreeIfNeeded()
                PanelPolishShots.pump(0.5)
                let sidebar = controller.sidebar
                if variant.docked {
                    let dock = sidebar.playerDock
                    sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: .undock))
                    let card = MiniPlayerView()
                    card.siteName = "videos.example"
                    card.dockControl = .undock
                    card.update(PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 640, height: 360), natural: CGSize(width: 1280, height: 720),
                                          isPlaying: true, time: 40, duration: 120))
                    let picture = ColorView(color: NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.62, alpha: 1))
                    picture.frame = card.bounds
                    picture.autoresizingMask = [.width, .height]
                    card.subviews.first?.addSubview(picture)
                    dock.tab = playing
                    dock.adopt(card)
                    sidebar.dockChanged(animated: false)
                }
                sidebar.list.reload(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                PanelPolishShots.pump(0.3)
                let row = try #require(sidebar.list.row(forFolder: variant.folder) as? FolderRowView)
                row.isHovered = true
                let peek = controller.folderPeek
                peek.debugPointer = .row
                peek.rested(on: variant.folder, row: row)
                let panel = try #require(peek.panel)
                Tokens.Motion.settle(panel)
                if let query = variant.query {
                    panel.filter?.stringValue = query
                    panel.applyFilter()
                } else {
                    panel.move(1)
                    panel.move(1)
                }
                PanelPolishShots.pump(0.4)
                let content = try #require(controller.window?.contentView)
                let rep = try render(content)
                let png = try #require(rep.representation(using: .png, properties: [:]))
                let name = "folder-peek-window-\(variant.name)-\(dark ? "dark" : "light").png"
                try png.write(to: PanelPolishShots.shots.appendingPathComponent(name))

                // Beside the sidebar on its page side, a gap from it, inside the window, its first line level with the row.
                let overlay = controller.root.overlay, bounds = overlay.bounds
                let side = controller.root.sidebarContainer.frame
                #expect(variant.right ? abs(side.minX - panel.frame.maxX - Tokens.Space.x2) < 0.5 : abs(panel.frame.minX - side.maxX - Tokens.Space.x2) < 0.5, "\(name): \(panel.frame)")
                #expect(panel.frame.minY >= 0 && panel.frame.maxY <= bounds.height && panel.frame.minX >= 0 && panel.frame.maxX <= bounds.width, "\(name): \(panel.frame)")
                let rowFrame = row.convert(row.bounds, to: overlay)
                let level = abs(panel.frame.minY + panel.firstLineMid - rowFrame.midY) <= 0.5
                let atFoot = abs(bounds.height - panel.frame.maxY - Tokens.Metric.cardInset * 2) < 0.5
                #expect(level || atFoot, "\(name): \(panel.frame) beside \(rowFrame)")
                // The docked card and its row stay clear of it: the panel is over the page, never over the sidebar.
                if variant.docked {
                    let dock = sidebar.playerDock
                    #expect(sidebar.dockShows)
                    #expect(!panel.frame.intersects(dock.convert(dock.bounds, to: overlay)), "\(name)")
                    #expect(!controller.miniPlayer.isUnderPointer)
                }
            }
        }
    }
}
