import AppKit
import Foundation
import Testing
@testable import Zigzag

/// A tab with tabs nested under it, dragged into Pinned: the whole subtree comes down as pinned pages in order, at the
/// root or in a folder, and one undo puts the tabs back with their nesting.
@MainActor
struct NestedPinTests {
    private func rows(_ list: SidebarListView) -> [String: NSRect] {
        Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
    }

    private func screenPoint(_ topLeft: NSPoint, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: NSPoint(x: topLeft.x, y: window.frame.height - topLeft.y))
    }

    /// A window on a, x, y (under x), b: x is the tab with a nested tab under it.
    private func withNestedWindow(blankChild: Bool = false, _ body: (BrowserWindowController, TabManager, [Tab]) throws -> Void) rethrows {
        let saved = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = ["a", "x", "y", "b"].map { title in
            Tab(url: blankChild && title == "y" ? nil : URL(string: "https://example.com/nested-pin/" + title), title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        _ = manager.nest(tabs[2], deeper: true)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        defer {
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(saved)
        }
        try body(controller, manager, tabs)
    }

    private func drag(_ list: SidebarListView, _ title: String, to point: NSPoint) {
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag(title))
        guard let local = list.window?.convertPoint(fromScreen: point) else {
            Issue.record("Missing source window")
            return
        }
        finger.move(to: local)
        finger.release(at: local)
    }

    /// Dragged to the top of Pinned, the tab with a nested tab under it comes down as two pins, in order.
    @Test func aNestedTabDraggedToPinnedRootTakesItsChildren() throws {
        try withNestedWindow { controller, manager, tabs in
            let space = manager.currentSpaceID
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/nested-pin/pinned")!, title: "Pinned", to: space))
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let window = try #require(controller.window)
            let pin = try #require(rows(list)["pin:Pinned"])
            drag(list, "tab:x", to: screenPoint(NSPoint(x: pin.midX, y: pin.minY + 1), in: window))
            let x = tabs[1], y = tabs[2]
            #expect(x.bookmarkID != nil)
            #expect(y.bookmarkID != nil, "the tab under x comes with it")
            #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[3].id])
            #expect(Library.shared.bookmarks(in: space).map(\.title) == ["x", "y", "Pinned"])
        }
    }

    @Test func aBlankNestedPageStaysWithItsParentWhenPinned() throws {
        try withNestedWindow(blankChild: true) { controller, manager, tabs in
            let space = manager.currentSpaceID
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            controller.listPinTabs([tabs[1], tabs[2]], at: drop, in: space)
            let child = try #require(tabs[2].bookmarkID)
            #expect(manager.bookmarkTab(for: child) === tabs[2])
            #expect(Library.shared.bookmarks(in: space).map(\.url) == [tabs[1].keptURL, Bookmark.emptyTab])
        }
    }

    /// Dropped into a pinned folder, both pages land in it, the tab above the one under it.
    @Test func aNestedTabDraggedIntoAPinnedFolderTakesItsChildren() throws {
        try withNestedWindow { controller, manager, tabs in
            let space = manager.currentSpaceID
            let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/nested-pin/in-folder")!, title: "In folder", to: space))
            let folder = try #require(Library.shared.addFolder(named: "F", with: [page.id], in: space))
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let window = try #require(controller.window)
            let row = try #require(rows(list)["folder:F"])
            drag(list, "tab:x", to: screenPoint(NSPoint(x: row.midX, y: row.midY), in: window))
            let x = tabs[1], y = tabs[2]
            let xMark = try #require(x.bookmarkID)
            let yMark = try #require(y.bookmarkID, "the tab under x comes with it")
            #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [page.id, xMark, yMark])
            #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[3].id])
        }
    }

    /// Hovering over another profile's space before dropping into Pinned must ask even if only the child is loaded.
    @Test func pinningAcrossProfilesAsksOnceForTheLoadedChild() throws {
        let library = Library.shared
        let profile = library.addProfile(name: "Nested pins")
        defer { library.removeProfile(profile.id); library.finishedRemovingProfile(profile.id) }
        try withNestedWindow { controller, manager, tabs in
            let origin = manager.currentSpaceID
            let target = library.addSpace(name: "Other profile", profile: profile.id).id
            let parent = tabs[1], child = tabs[2]
            let page = child.ensureWebView()
            try #require(parent.webView == nil)
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            for confirm in [false, true] {
                controller.listSwitchSpaceDuringDrag(target)
                try #require(manager.currentSpaceID == target)
                let overlay = controller.root.overlay
                let before = overlay.subviews.compactMap { $0 as? ConfirmSheet }.count
                controller.listPinTabs([parent, child], at: drop, in: target)
                let sheets = overlay.subviews.compactMap { $0 as? ConfirmSheet }
                try #require(sheets.count == before + 1)
                #expect(library.bookmarks(in: target).isEmpty)
                #expect(child.webView === page)
                let question = try #require(sheets.last)
                if confirm {
                    question.debugConfirm()
                    let first = try #require(parent.bookmarkID)
                    let second = try #require(child.bookmarkID)
                    #expect(library.bookmarks(in: target).map(\.id) == [first, second])
                    #expect(parent.profile.id == profile.id && child.profile.id == profile.id)
                    #expect(child.webView != nil && child.webView !== page)
                } else {
                    question.debugCancel()
                    #expect(manager.currentSpaceID == origin)
                    #expect(manager.tabs(in: origin).map(\.id) == tabs.map(\.id))
                    #expect(child.parentID == parent.id && child.webView === page)
                    #expect(library.bookmarks(in: target).isEmpty)
                }
            }
        }
    }

    /// A tab from another window brings the tabs under it too, at the target's line.
    @Test func aNestedTabFromAnotherWindowTakesItsChildrenToPinned() throws {
        try withNestedWindow { controller, manager, tabs in
            let targetSpace = Library.shared.addSpace(name: "Nested pin target").id
            let targetManager = TabManager(spaceID: targetSpace)
            let targetWindow = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 700, height: 700))
            targetWindow.window?.orderFront(nil)
            let targetList = targetWindow.sidebar.list
            targetList.reload(animated: false)
            targetList.layoutSubtreeIfNeeded()
            defer { targetManager.invalidate(); targetWindow.window?.close() }
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/nested-pin/target")!, title: "Target pin", to: targetSpace))
            targetList.reload(animated: false)
            targetList.layoutSubtreeIfNeeded()
            let targetWindowRef = try #require(targetWindow.window)
            let targetPin = try #require(rows(targetList)["pin:Target pin"])
            let sourceList = controller.sidebar.list
            let x = tabs[1], y = tabs[2]
            drag(sourceList, "tab:x", to: screenPoint(NSPoint(x: targetPin.midX, y: targetPin.minY + 1), in: targetWindowRef))
            let xMark = try #require(x.bookmarkID, "the tab is pinned in the other window")
            let yMark = try #require(y.bookmarkID, "the tab under it comes along")
            #expect(Library.shared.spaceID(ofBookmark: xMark) == targetSpace)
            #expect(Library.shared.spaceID(ofBookmark: yMark) == targetSpace)
            #expect(Library.shared.bookmarks(in: targetSpace).map(\.title) == ["x", "y", "Target pin"])
            #expect(manager.tabs(in: manager.currentSpaceID).map(\.id) == [tabs[0].id, tabs[3].id])
        }
    }

    /// One undo puts both tabs back, the one under x nested under it again.
    @Test func undoAfterPinningANestedTabRestoresItsChildrenUnderIt() throws {
        try withNestedWindow { controller, manager, tabs in
            let space = manager.currentSpaceID
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/nested-pin/pinned")!, title: "Pinned", to: space))
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let window = try #require(controller.window)
            let pin = try #require(rows(list)["pin:Pinned"])
            drag(list, "tab:x", to: screenPoint(NSPoint(x: pin.midX, y: pin.minY + 1), in: window))
            #expect(tabs[1].bookmarkID != nil)
            #expect(tabs[2].bookmarkID != nil)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            #expect(tabs[1].parentID == nil)
            #expect(tabs[2].parentID == tabs[1].id, "the tab under x is under it again")
            #expect(tabs[1].bookmarkID == nil)
            #expect(tabs[2].bookmarkID == nil)
        }
    }
}
