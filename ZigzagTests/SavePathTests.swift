import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Saving a page (#326): the star, ⌘D and Save in a menu are one quick save that asks nothing and lands at the end of
/// the space's Pinned pages; ⇧ on any of them asks where, offering the folders of the space you're in and no other.
/// Favorites aren't a destination of their own, a link saves without being opened, and a private window writes nothing.
/// The sheet and the star's two looks belong to a window, so those are left to the app.
@MainActor struct SavePathTests {
    private let library = Library.shared

    /// A space of its own, with a folder in it and another space beside it, closed when the test is done.
    private func scratch(_ body: (UUID, UUID, BookmarkFolder) throws -> Void) rethrows {
        // Favorites are the profile's, not a space's: put back as they were for the suites that follow.
        let before = library.snapshot
        defer { library.restore(before) }
        let space = library.addSpace(name: "Save tests")
        let elsewhere = library.addSpace(name: "Save tests elsewhere")
        let folder = library.addFolder(named: "Reading", with: [], in: space.id)
        defer {
            library.removeSpace(space.id)
            library.removeSpace(elsewhere.id)
        }
        try body(space.id, elsewhere.id, folder ?? BookmarkFolder(name: "Reading"))
    }

    private func page(_ path: String = "page", title: String = "A Page") -> SavePath.Page {
        SavePath.Page(url: URL(string: "https://example.com/\(path)")!, title: title)
    }

    /// A page saved with no question sits at the end of the space's Pinned pages, in no folder.
    private func assertQuicklySaved(_ bookmark: Bookmark?, in space: UUID, sourceLocation: SourceLocation = #_sourceLocation) {
        let saved = library.bookmarks(in: space)
        #expect(bookmark != nil, sourceLocation: sourceLocation)
        #expect(saved.last?.id == bookmark?.id, "the end of Pinned", sourceLocation: sourceLocation)
        #expect(library.spaceID(ofBookmark: bookmark?.id ?? UUID()) == space, sourceLocation: sourceLocation)
        #expect(library.folderID(containing: bookmark?.id ?? UUID()) == nil, "the top level", sourceLocation: sourceLocation)
    }

    /// A favorite filed into Pinned or a folder, from the picker or the toast, leaves Favorites: one page, never both.
    @Test func aFavoriteFiledInASpaceLeavesFavorites() throws {
        try scratch { space, _, folder in
            let profile = library.profileID(ofSpace: space)
            for move in 0..<3 {
                let favorite = library.addFavorite(url: URL(string: "https://example.com/favorite\(move)")!, title: "Favorite", in: profile)
                defer { library.removeBookmark(favorite.id) }
                switch move {
                case 0: #expect(SavePath.moveToTop(favorite.id, in: space))
                case 1:
                    #expect(SavePath.move(favorite.id, to: SavePath.place(in: space, folder: folder.id)))
                    #expect(library.folderID(containing: favorite.id) == folder.id)
                default: #expect(SavePath.move(favorite.id, to: SavePath.place(in: space, folder: nil, atTop: true)))
                }
                #expect(!library.isFavorite(favorite.id), "move \(move)")
                #expect(library.spaceID(ofBookmark: favorite.id) == space, "move \(move)")
                #expect(library.bookmarks(in: space).filter { $0.id == favorite.id }.count == 1, "move \(move)")
            }
        }
    }

    /// ⇧ on a click of Pin Tab asks where; keys of yours for Pin Tab that hold ⇧ pin and unpin as they always did.
    @Test func pinTabsOwnKeysNeverAsk() {
        #expect(BrowserWindowController.shiftAsks(event: .leftMouseUp, shiftHeld: true))
        #expect(BrowserWindowController.shiftAsks(event: nil, shiftHeld: true))
        #expect(!BrowserWindowController.shiftAsks(event: .keyDown, shiftHeld: true))
        #expect(!BrowserWindowController.shiftAsks(event: .leftMouseUp, shiftHeld: false))
    }

    // MARK: Groups and split views move as one

    /// Tabs in the scratch space, adopted by a manager of their own.
    private func tabs(_ count: Int, in space: UUID, _ body: (TabManager, [Tab]) throws -> Void) rethrows {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<count).map { Tab(url: URL(string: "https://example.com/unit/\($0)")!, title: "Unit \($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        try body(manager, tabs)
    }

    /// What's pinned says what it is, and the picker's words follow it.
    @Test func thePickerNamesWhatItPins() throws {
        try scratch { space, _, _ in
            try tabs(4, in: space) { manager, tabs in
                #expect(SavePath.kind(of: tabs[0], in: manager) == .page)
                manager.makeSplit(tabs[0], with: tabs[1])
                #expect(SavePath.kind(of: tabs[0], in: manager) == .split)
                _ = try #require(manager.makeGroup(with: [tabs[2], tabs[3]], name: "Reading"))
                #expect(SavePath.kind(of: tabs[3], in: manager) == .group(name: "Reading", folder: nil))
                #expect(SavePlaceSheet.words(for: .page, space: "S").title == String(localized: "Pin Page", comment: "Title of the sheet that pins the page you're on, with where in the space it goes and its name."))
                #expect(SavePlaceSheet.words(for: .split, space: "S").title == String(localized: "Pin Split View", comment: "Title of the sheet that pins the split view you're in, with where in the space it goes and its name."))
                #expect(SavePlaceSheet.words(for: .group(name: "Reading", folder: nil), space: "S").title == String(localized: "Pin Group", comment: "Title of the sheet that pins the tab group you're in as a folder, with where in the space it goes and its name."))
            }
        }
    }

    /// The picker's name comes first, then the folder menu with a new folder's field right under it, all three the same
    /// width; Add to Favorites takes away the folder, never the name.
    @Test func thePickersFieldsLineUp() throws {
        try scratch { space, _, _ in
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 700))
            let sheet = SavePlaceSheet.show(page: page(), spaceID: space, in: host) { _ in }
            defer { sheet.close() }
            let folder = try #require(sheet.selfAndDescendants(of: DropdownButton.self).first)
            let fields = sheet.selfAndDescendants(of: FilledField.self)
            try #require(fields.count == 2)
            let name = fields[0], newFolder = fields[1]
            #expect(name.stringValue == "A Page")
            // New Folder…, the menu's last item.
            try #require(folder.actions.last).run()
            #expect(!newFolder.isHidden)
            #expect(name.frame.maxY < folder.frame.minY && folder.frame.maxY < newFolder.frame.minY)
            for control in [folder, newFolder] as [NSView] {
                #expect(control.frame.minX == name.frame.minX && control.frame.width == name.frame.width)
            }
            let favorites = try #require(sheet.selfAndDescendants(of: Toggle.self).first)
            favorites.onChange?(true)
            #expect(folder.isHidden && newFolder.isHidden && !name.isHidden)
        }
    }

    /// Add to Favorites on, then off again: the folder menu is back as it was, with a new folder's field only if one was
    /// being named.
    @Test func favoritesOnAndOffPutsTheFoldersBack() throws {
        try scratch { space, _, _ in
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 700))
            let sheet = SavePlaceSheet.show(page: page(), spaceID: space, in: host) { _ in }
            defer { sheet.close() }
            let folder = try #require(sheet.selfAndDescendants(of: DropdownButton.self).first)
            let newFolder = try #require(sheet.selfAndDescendants(of: FilledField.self).last)
            let favorites = try #require(sheet.selfAndDescendants(of: Toggle.self).first)
            favorites.onChange?(true)
            favorites.onChange?(false)
            #expect(!folder.isHidden && newFolder.isHidden)
            try #require(folder.actions.last).run()
            newFolder.stringValue = "Trips"
            favorites.onChange?(true)
            #expect(folder.isHidden && newFolder.isHidden)
            favorites.onChange?(false)
            #expect(!folder.isHidden && !newFolder.isHidden && newFolder.stringValue == "Trips")
        }
    }

    /// A group pinned with the picker into a folder: its own folder goes inside that one, every page still in it, named
    /// as the picker said.
    @Test func aGroupPinnedIntoAFolderGoesWhole() throws {
        try scratch { space, _, folder in
            try tabs(3, in: space) { manager, tabs in
                _ = try #require(manager.makeGroup(with: tabs, name: "Reading list"))
                let page = try #require(SavePath.Page(tab: tabs[1]))
                _ = SavePath.save(page, to: SavePath.place(in: space, folder: folder.id), in: manager, name: "Weekend")
                let group = try #require(tabs[1].bookmarkID.flatMap(Library.shared.pinnedGroup(containing:)))
                #expect(group.bookmarkIDs == tabs.compactMap(\.bookmarkID))
                #expect(group.bookmarkIDs.count == 3)
                #expect(group.name == "Weekend")
                #expect(Library.shared.folder(group.id)?.parentID == folder.id)
                #expect(Library.shared.allBookmarkIDs(inFolder: folder.id).count == 3)
            }
        }
    }

    /// A pinned group moved to a folder, to the top or into a new folder, by the picker or the toast, moves its folder
    /// and never pulls a page out of it. Its own folder isn't offered, nor Favorites.
    @Test func aPinnedGroupMovesAsItsFolder() throws {
        try scratch { space, _, folder in
            try tabs(3, in: space) { manager, tabs in
                _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/first")!, title: "First", to: space))
                _ = try #require(manager.makeGroup(with: tabs, name: "Reading"))
                manager.bookmarkTab(tabs[0], in: space)
                let member = try #require(tabs[2].bookmarkID)
                let group = try #require(Library.shared.pinnedGroup(containing: member))
                let pages = group.bookmarkIDs

                let entries = SavePath.placeEntries(of: member, in: space)
                #expect(!entries.contains { $0.kind == .everySpace })
                #expect(!entries.contains { $0.kind == .folder(group.id) })
                #expect(entries.contains { $0.kind == .folder(folder.id) })

                #expect(SavePath.move(member, to: SavePath.place(in: space, folder: folder.id)))
                #expect(Library.shared.folder(group.id)?.parentID == folder.id)
                #expect(Library.shared.folder(group.id)?.bookmarkIDs == pages)
                #expect(SavePath.placeEntries(of: member, in: space).first { $0.kind == .folder(folder.id) }?.isOn == true)

                #expect(SavePath.moveToTop(member, in: space))
                #expect(Library.shared.folder(group.id)?.parentID == nil)
                #expect(Array(Library.shared.bookmarks(in: space).prefix(3).map(\.id)) == pages)
                #expect(Library.shared.folder(group.id)?.bookmarkIDs == pages)

                #expect(SavePath.move(member, to: SavePath.place(in: space, folder: nil, newFolder: "Later")))
                let made = try #require(Library.shared.folders(in: space).first { $0.name == "Later" })
                #expect(Library.shared.folder(group.id)?.parentID == made.id)
                #expect(Library.shared.folder(group.id)?.bookmarkIDs == pages)

                // ⇧⌘D on a page of the pinned group: the picker files the group too.
                let page = try #require(SavePath.Page(tab: tabs[1]))
                _ = SavePath.save(page, to: SavePath.place(in: space, folder: folder.id), in: manager, name: "Reading")
                #expect(Library.shared.folder(group.id)?.parentID == folder.id)
                #expect(Library.shared.folder(group.id)?.bookmarkIDs == pages)
            }
        }
    }

    /// A split view pinned into a folder, then moved by the toast to another folder and the top: both pages go each
    /// time, and they stay a split.
    @Test func aSplitViewMovesAsOne() throws {
        try scratch { space, _, folder in
            try tabs(2, in: space) { manager, tabs in
                manager.makeSplit(tabs[0], with: tabs[1])
                let page = try #require(SavePath.Page(tab: tabs[0]))
                _ = SavePath.save(page, to: SavePath.place(in: space, folder: folder.id), in: manager)
                let ids = tabs.compactMap(\.bookmarkID)
                #expect(ids.count == 2)
                #expect(Library.shared.pinnedSplit(containing: ids[0])?.ids.sorted { $0.uuidString < $1.uuidString } == ids.sorted { $0.uuidString < $1.uuidString })
                #expect(Set(Library.shared.folder(folder.id)?.bookmarkIDs ?? []) == Set(ids))

                let other = try #require(Library.shared.addFolder(named: "Other", with: [], in: space))
                #expect(SavePath.move(ids[1], to: SavePath.place(in: space, folder: other.id)))
                #expect(Set(Library.shared.folder(other.id)?.bookmarkIDs ?? []) == Set(ids))
                #expect(Library.shared.folder(folder.id)?.bookmarkIDs.isEmpty != false)

                #expect(SavePath.moveToTop(ids[1], in: space))
                #expect(ids.allSatisfy { Library.shared.folderID(containing: $0) == nil })
                #expect(Set(Library.shared.bookmarks(in: space).prefix(2).map(\.id)) == Set(ids))
                #expect(Library.shared.pinnedSplit(containing: ids[0]) != nil)
            }
        }
    }

    /// The toast keeps the pin and its space from when it was made: after a switch to another space, its menu moves
    /// that pin in its own space, and each move is one ⌘Z.
    @Test func theToastMovesItsOwnPinInItsOwnSpaceUndoably() throws {
        try scratch { space, elsewhere, folder in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: "https://example.com/toast")!, spaceID: space)
            manager.adopt([tab], in: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/top")!, title: "Top", to: space))
            // One group per step, as each click is in the app.
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            func step(_ body: () -> Void) { undo.beginUndoGrouping(); body(); undo.endUndoGrouping() }
            step { controller.saveFromStar() }
            let item = try #require(controller.pinnedItem(of: tab))
            #expect(item.spaceID == space)
            manager.switchToSpace(elsewhere)
            #expect(manager.currentSpaceID == elsewhere)

            step { controller.moveSaved(item, to: .folder(folder.id)) }
            #expect(Library.shared.spaceID(ofBookmark: item.bookmarkID) == space)
            #expect(Library.shared.folderID(containing: item.bookmarkID) == folder.id)
            step { controller.moveSaved(item, to: .top) }
            #expect(Library.shared.bookmarks(in: space).first?.id == item.bookmarkID)
            #expect(Library.shared.bookmarks(in: elsewhere).isEmpty)

            undo.undo()
            #expect(Library.shared.folderID(containing: item.bookmarkID) == folder.id)
            undo.undo()
            #expect(Library.shared.folderID(containing: item.bookmarkID) == nil)
            #expect(Library.shared.bookmarks(in: space).last?.id == item.bookmarkID)
        }
    }

    // MARK: Quick save, no question

    /// The star, ⌘D and Save in a page's or a link's menu ask nothing: unmodified, each is the quick save.
    @Test func everyPathUnmodifiedIsTheQuickSave() {
        for entry in [SavePath.Entry.star, .savePageCommand, .pageMenu, .linkMenu] {
            #expect(SavePath.request(for: entry) == .quick, "\(entry)")
            #expect(SavePath.request(for: entry, shiftHeld: false) == .quick, "\(entry)")
        }
    }

    /// A quick save from each way in lands in the same place: the end of this space's Pinned pages, no folder, no
    /// second copy of a page already saved.
    @Test func aQuickSaveFromEachPathLandsAtTheEndOfPinned() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let first = Tab(url: URL(string: "https://example.com/one")!, spaceID: space)
            manager.adopt([first], in: space)

            // ⌘D, the star and a page's menu: the same request, so the same place.
            var saved: [Bookmark?] = []
            for entry in [SavePath.Entry.savePageCommand, .star, .pageMenu] {
                #expect(SavePath.request(for: entry) == .quick)
                let tab = entry == .pageMenu ? first : Tab(url: URL(string: "https://example.com/\(entry)")!, spaceID: space)
                if tab !== first { manager.adopt([tab], in: space) }
                saved.append(SavePath.save(try #require(SavePath.Page(tab: tab)), to: SavePath.quickPlace(in: space), in: manager))
                assertQuicklySaved(saved.last ?? nil, in: space)
            }
            #expect(library.bookmarks(in: space).count == 3)
            // A link's Save, with no question: the same place again, and the link never opened as a tab.
            let link = SavePath.saveLink(URL(string: "https://example.com/link")!, to: SavePath.quickPlace(in: space), in: manager)
            assertQuicklySaved(link, in: space)
            #expect(!manager.allTabs.contains { $0.url?.absoluteString == "https://example.com/link" })
        }
    }

    /// Saving the same page twice is one saved page, filed as asked the second time.
    @Test func savingAgainNeverMakesASecondCopy() throws {
        try scratch { space, _, folder in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: "https://example.com/again")!, spaceID: space)
            manager.adopt([tab], in: space)
            let page = try #require(SavePath.Page(tab: tab))
            let once = SavePath.save(page, to: SavePath.quickPlace(in: space), in: manager)
            let twice = SavePath.save(page, to: SavePath.place(in: space, folder: folder.id), in: manager)
            #expect(once?.id == twice?.id)
            #expect(library.bookmarks(in: space).count == 1)
            #expect(library.folderID(containing: twice?.id ?? UUID()) == folder.id)
        }
    }

    /// A link pinned again keeps the name you gave its pin, whatever the link says; a name typed in the picker still takes.
    @Test func aLinkPinnedAgainKeepsItsPinsName() throws {
        try scratch { space, _, folder in
            let once = try #require(SavePath.save(page("link", title: "Read more"), to: SavePath.quickPlace(in: space), in: nil))
            library.updateBookmark(once.id, title: "My notes")
            let again = SavePath.save(page("link", title: "here"), to: SavePath.quickPlace(in: space), in: nil)
            #expect(again?.id == once.id)
            #expect(again?.title == "My notes")
            let typed = SavePath.save(page("link", title: "here"), to: SavePath.place(in: space, folder: folder.id), in: nil, name: "Weekend")
            #expect(typed?.id == once.id)
            #expect(typed?.title == "Weekend")
            #expect(library.folderID(containing: once.id) == folder.id)
        }
    }

    /// A web app's views differ only after the #: a link to another one is a page of its own, the same one never twice.
    @Test func aLinkToAnotherViewMakesItsOwnPin() throws {
        try scratch { space, _, _ in
            @MainActor func pin(_ view: String) throws -> Bookmark? {
                SavePath.saveLink(try #require(URL(string: "https://app.example.com/#/\(view)")), title: view, to: SavePath.quickPlace(in: space), in: nil)
            }
            let board = try #require(try pin("board")), inbox = try #require(try pin("inbox"))
            #expect(inbox.id != board.id && inbox.url.fragment() == "/inbox")
            #expect(try pin("inbox")?.id == inbox.id)
            #expect(library.bookmarks(in: space).map(\.title) == ["board", "inbox"])
        }
    }

    // MARK: ⇧ asks where

    /// ⇧ on the star, on ⌘D's item and in a page's or a link's menu asks where, and ⇧⌘D is its own item that always
    /// does.
    @Test func shiftOnEveryPathAsksWhere() {
        for entry in [SavePath.Entry.star, .savePageCommand, .pageMenu, .linkMenu] {
            #expect(SavePath.request(for: entry, shiftHeld: true) == .picker, "\(entry) with ⇧")
        }
        #expect(SavePath.request(for: .savePageToFolderCommand) == .picker)
        #expect(SavePath.request(for: .savePageToFolderCommand, shiftHeld: false) == .picker)
    }

    /// What the picker offers: the folders of the space the save began in, and nothing of another space's.
    @Test func thePickerOffersOnlyThisSpacesFolders() throws {
        try scratch { space, elsewhere, folder in
            let own = SavePath.options(in: space)
            #expect(own.spaceID == space)
            #expect(own.folders.map(\.id) == [folder.id])
            let other = SavePath.options(in: elsewhere)
            #expect(other.folders.isEmpty)
            #expect(!other.folders.contains { $0.id == folder.id })
        }
    }

    /// A feed cannot accept a pin, even when an older picker remembered it (#1081).
    @Test func liveFoldersAreNeverPinDestinations() throws {
        let saved = SavePath.defaults
        let name = "SavePathTests.liveFolders"
        let suite = try #require(UserDefaults(suiteName: name))
        SavePath.defaults = suite
        defer { SavePath.defaults = saved; suite.removeScratchSuite(name) }

        try scratch { space, _, folder in
            let feed = URL(string: "https://example.com/feed")!
            let live = try #require(library.addLiveFolder(named: "News", source: .feed(feed), limit: 5,
                                                         namedByFeed: false, in: space, parent: folder.id))
            #expect(SavePath.options(in: space).folders.map(\.id) == [folder.id])
            #expect(SavePath.place(in: space, folder: live.id).folderID == nil)
            let key = "SavePlaceFolder.\(space.uuidString)"
            suite.set(live.id.uuidString, forKey: key)
            #expect(SavePath.lastPlace(in: space).folderID == nil)
            SavePath.remember(SavePath.Place(spaceID: space, folderID: live.id))
            #expect(suite.string(forKey: key) == "")

            let pin = try #require(library.addBookmark(url: page().url, title: "Page", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let menu = SidebarMenus.itemMenu(for: .pinned(pin.id), controller: controller)
            let choices = try #require(menu.items.compactMap(\.submenu).first { $0.item(withTitle: folder.name) != nil })
            #expect(choices.item(withTitle: live.name) == nil)
            let toast = try #require(controller.savedPlacesMenu(for: .init(bookmarkID: pin.id, spaceID: space), tab: nil))
            #expect(toast.item(withTitle: folder.name) != nil)
            #expect(toast.item(withTitle: live.name) == nil)
        }
    }

    /// A place the picker makes is in the space it was asked for, whatever folder it's handed: another space's folder
    /// is no folder here, so the page lands at the top of this space's Pinned.
    @Test func aPickerPlaceNeverCrossesSpaces() throws {
        try scratch { space, elsewhere, folder in
            let stray = SavePath.place(in: elsewhere, folder: folder.id)
            #expect(stray.spaceID == elsewhere)
            #expect(stray.folderID == nil)

            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let saved = SavePath.save(page("stray"), to: stray, in: manager)
            #expect(library.spaceID(ofBookmark: saved?.id ?? UUID()) == elsewhere)
            #expect(library.folderID(containing: saved?.id ?? UUID()) == nil)
        }
    }

    /// A save from a space lands in that space, with the folder chosen, or in a new folder named in the picker.
    @Test func aPickerSaveLandsInItsSpace() throws {
        try scratch { space, _, folder in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let inFolder = SavePath.save(page("in-folder"), to: SavePath.place(in: space, folder: folder.id), in: manager)
            #expect(library.spaceID(ofBookmark: inFolder?.id ?? UUID()) == space)
            #expect(library.folderID(containing: inFolder?.id ?? UUID()) == folder.id)

            let made = SavePath.save(page("new-folder"), to: SavePath.place(in: space, folder: nil, newFolder: "Later"), in: manager)
            let named = library.folders(in: space).first { $0.name == "Later" }
            #expect(named != nil)
            #expect(library.folderID(containing: made?.id ?? UUID()) == named?.id)
        }
    }

    /// The picker opens on the last folder a page was filed in, in the space being saved to; a folder of another space
    /// is not that place.
    @Test func thePickerRemembersTheLastFolder() throws {
        let saved = SavePath.defaults
        defer { SavePath.defaults = saved }
        let suite = UserDefaults(suiteName: "SavePathTests.remembered")!
        defer { suite.removeScratchSuite("SavePathTests.remembered") }
        SavePath.defaults = suite

        try scratch { space, elsewhere, folder in
            #expect(SavePath.lastPlace(in: space).folderID == nil)
            SavePath.remember(SavePath.place(in: space, folder: folder.id))
            #expect(SavePath.lastPlace(in: space).folderID == folder.id)
            #expect(SavePath.lastPlace(in: space).spaceID == space)
            // Another space has no last folder of this one's: its top of Pinned.
            #expect(SavePath.lastPlace(in: elsewhere).folderID == nil)
            #expect(SavePath.lastPlace(in: elsewhere).spaceID == elsewhere)
            // Filing one there leaves this space's as it was.
            SavePath.remember(SavePath.place(in: elsewhere, folder: nil))
            #expect(SavePath.lastPlace(in: space).folderID == folder.id)
            // A folder that's gone is no place to open on.
            library.removeFolder(folder.id)
            #expect(SavePath.lastPlace(in: space).folderID == nil)
        }
    }

    /// A plain ⌘D pins at the top and says nothing about the picker's folder; one remembered before spaces had their
    /// own still counts.
    @Test func aQuickPinLeavesThePickersFolderAlone() throws {
        let saved = SavePath.defaults
        defer { SavePath.defaults = saved }
        let suite = UserDefaults(suiteName: "SavePathTests.quick")!
        defer { suite.removeScratchSuite("SavePathTests.quick") }
        SavePath.defaults = suite

        try scratch { space, _, folder in
            suite.set(folder.id.uuidString, forKey: "SavePlaceFolder")
            #expect(SavePath.lastPlace(in: space).folderID == folder.id)
            SavePath.remember(SavePath.place(in: space, folder: folder.id))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            #expect(controller.save(page("quick"), to: SavePath.place(in: space, folder: nil)))
            #expect(SavePath.lastPlace(in: space).folderID == folder.id)
            SavePath.remember(SavePath.place(in: space, folder: nil))
            #expect(SavePath.lastPlace(in: space).folderID == nil)
        }
    }

    // MARK: A private window writes nothing

    /// A private window's page is never saved, and its link never joins the pins: pins belong to every window.
    @Test func aPrivateWindowWritesNothing() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space, isPrivate: true)
            defer { manager.invalidate() }
            let before = library.bookmarks(in: space).count
            let tab = Tab(url: URL(string: "https://example.com/private")!, spaceID: space)
            manager.adopt([tab], in: space)
            let page = try #require(SavePath.Page(tab: tab))
            #expect(SavePath.save(page, to: SavePath.quickPlace(in: space), in: manager) == nil)
            #expect(SavePath.save(self.page("private-link"), to: SavePath.place(in: space, folder: nil), in: manager) == nil)
            #expect(SavePath.saveLink(URL(string: "https://example.com/private-link")!, to: SavePath.quickPlace(in: space), in: manager) == nil)
            #expect(library.bookmarks(in: space).count == before)
            #expect(tab.bookmarkID == nil)
        }
    }

    // MARK: In Every Space

    /// In Every Space is a tick on a page already saved, never a destination: the same page shows in every space of
    /// its profile, and one that isn't saved isn't kept anywhere by the tick.
    @Test func inEverySpaceIsATickOnASavedPage() throws {
        try scratch { space, elsewhere, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: "https://example.com/everywhere")!, spaceID: space)
            manager.adopt([tab], in: space)
            let page = try #require(SavePath.Page(tab: tab))
            let saved = SavePath.save(page, to: SavePath.quickPlace(in: space), in: manager)
            let id = try #require(saved?.id)
            let profile = library.profileID(ofSpace: space)

            #expect(!library.isFavorite(id))
            let ticked = SavePath.keepInEverySpace(id, profile: profile)
            #expect(ticked)
            #expect(library.isFavorite(id))
            // One page, not two: the same id, now a favorite, so it left the space's Pinned pages rather than being
            // saved a second time.
            #expect(library.bookmarks(in: space).isEmpty)
            #expect(library.favorites(in: library.profileID(ofSpace: space)).contains { $0.id == id })
            #expect(library.bookmark(id)?.url.absoluteString == "https://example.com/everywhere")

            // Ticked off, the page is still saved, among the space's Pinned pages.
            #expect(SavePath.keepInThisSpace(id, spaceID: space))
            #expect(!library.isFavorite(id))
            #expect(library.spaceID(ofBookmark: id) == space)
            #expect(library.bookmark(id)?.url.absoluteString == "https://example.com/everywhere")
            _ = elsewhere
            _ = page
        }
    }

    /// A save made with the tick (the picker's In Every Space) is a favorite, and saving the page again to a space
    /// takes it back out without losing it.
    @Test func thePickersInEverySpaceSavesAFavorite() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: "https://example.com/tick")!, spaceID: space)
            manager.adopt([tab], in: space)
            let place = SavePath.place(in: space, folder: nil, inEverySpace: true)
            let saved = SavePath.save(try #require(SavePath.Page(tab: tab)), to: place, in: manager)
            #expect(library.isFavorite(saved?.id ?? UUID()))
            #expect(library.bookmarks(in: space).isEmpty)
        }
    }

    // MARK: The star's two looks

    /// The star and ⌘D are one quick action: unsaved saves, saved unsaves, and the star shows it at once.
    @Test func theQuickSaveTogglesAndTheStarFollows() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: "https://example.com/toggle")!, spaceID: space)
            manager.adopt([tab], in: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }

            controller.saveFromStar()
            #expect(tab.bookmarkID != nil)
            #expect(controller.sidebar.address.isSaved)

            controller.saveFromStar()
            #expect(tab.bookmarkID == nil)
            #expect(!controller.sidebar.address.isSaved)

            controller.toggleBookmark(nil)
            #expect(tab.bookmarkID != nil)
            #expect(controller.sidebar.address.isSaved)

            controller.toggleBookmark(nil)
            #expect(tab.bookmarkID == nil)
            #expect(!controller.sidebar.address.isSaved)
        }
    }

    /// Pinned or unpinned some other way than the star or ⌘D (the row's menu, a drag, ⌘Z): the star shows it too.
    @Test func theStarFollowsAPinMadeFromTheRow() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: "https://example.com/row")!, spaceID: space)
            manager.adopt([tab], in: space)
            manager.select(tab)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            #expect(!controller.sidebar.address.isSaved)

            controller.move(.tab(tab.id), to: .pinned)
            #expect(tab.bookmarkID != nil)
            #expect(controller.sidebar.address.isSaved)

            controller.sidebarUndo.undo()
            #expect(tab.bookmarkID == nil)
            #expect(!controller.sidebar.address.isSaved)

            controller.move(.tab(tab.id), to: .pinned)
            controller.move(.pinned(try #require(tab.bookmarkID)), to: .tabs)
            let unpinned = try #require(manager.selectedTab)
            #expect(unpinned.bookmarkID == nil)
            #expect(!controller.sidebar.address.isSaved)
        }
    }

    /// Pin Tab and Pin Tab to Folder… in the menu bar are offered by the rule the star uses: on any page, Zigzag's own
    /// pages included.
    @Test func theMenuBarsPinFollowsTheStarsRule() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let settings = Tab(url: try #require(URL(string: "zigzag://settings")), title: "Settings", spaceID: space)
            let page = Tab(url: try #require(URL(string: "https://example.com/menu")), title: "Page", spaceID: space)
            manager.adopt([settings, page], in: space)
            manager.select(settings)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let pin = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleBookmark(_:)), keyEquivalent: "")
            let folder = NSMenuItem(title: "", action: #selector(BrowserWindowController.savePageToFolder(_:)), keyEquivalent: "")
            #expect(AddressView.canSave(for: settings))
            #expect(controller.validateMenuItem(pin))
            #expect(controller.validateMenuItem(folder))
            manager.select(page)
            #expect(AddressView.canSave(for: page))
            #expect(controller.validateMenuItem(pin))
            #expect(controller.validateMenuItem(folder))
        }
    }

    // MARK: Names

    /// A page saved is called what the page says, with a home page shaved down to its site; the picker's name wins.
    @Test func aSavedPagesName() {
        let home = SavePath.name(ofTitle: "Example.com – Home", url: URL(string: "https://example.com")!)
        #expect(home == "Example.com")
        let deep = SavePath.name(ofTitle: "A Post", url: URL(string: "https://example.com/post")!)
        #expect(deep == "A Post")
        let unnamed = SavePath.name(ofTitle: "", url: URL(string: "https://example.com/post")!)
        #expect(unnamed == "example.com")
    }

    // MARK: The saved toast's chevron

    /// The menu behind the toast lists every place once, ticks the one the page is in, and ticks nothing of the
    /// space's while the page is a favorite.
    @Test func thePlaceMenuTicksWhereThePageIs() {
        let folders = [BookmarkFolder(name: "Reading"), BookmarkFolder(name: "Work")]
        let atTop = SavePath.placeEntries(folders: folders, folderID: nil, inEverySpace: false, isAtTop: true)
        #expect(atTop == [SavePath.PlaceEntry(kind: .everySpace, isOn: false),
                          SavePath.PlaceEntry(kind: .top, isOn: true),
                          SavePath.PlaceEntry(kind: .folder(folders[0].id), isOn: false),
                          SavePath.PlaceEntry(kind: .folder(folders[1].id), isOn: false)])
        // At the bottom of Pinned, outside every folder: nothing is ticked, since Top of Pinned is where it isn't.
        let atEnd = SavePath.placeEntries(folders: folders, folderID: nil, inEverySpace: false, isAtTop: false)
        #expect(atEnd.filter(\.isOn).isEmpty)
        let inWork = SavePath.placeEntries(folders: folders, folderID: folders[1].id, inEverySpace: false, isAtTop: false)
        #expect(inWork.filter(\.isOn).map(\.kind) == [.folder(folders[1].id)])
        let everywhere = SavePath.placeEntries(folders: folders, folderID: folders[0].id, inEverySpace: true, isAtTop: true)
        #expect(everywhere.filter(\.isOn).map(\.kind) == [.everySpace])
    }

    /// Top of Pinned in the picker puts the page at the very top, as its name says, not at the end.
    @Test func topOfPinnedIsTheTop() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let first = try #require(SavePath.save(page("one"), to: SavePath.quickPlace(in: space), in: manager))
            let last = try #require(SavePath.save(page("two"), to: SavePath.quickPlace(in: space), in: manager))
            #expect(library.bookmarks(in: space).map(\.id) == [first.id, last.id])
            let place = SavePath.place(in: space, folder: nil, atTop: true)
            #expect(SavePath.move(last.id, to: place))
            #expect(library.bookmarks(in: space).map(\.id) == [last.id, first.id])
        }
    }

    /// The chevron's moves change where an already saved page sits, without saving it twice: into a folder, out of
    /// one to the top, and one record either way.
    @Test func thePlaceMenuMovesASavedPage() throws {
        try scratch { space, _, folder in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let saved = try #require(SavePath.save(page(), to: SavePath.quickPlace(in: space), in: manager))
            #expect(SavePath.move(saved.id, to: SavePath.place(in: space, folder: folder.id)))
            #expect(library.folderID(containing: saved.id) == folder.id)
            #expect(library.bookmarks(in: space).count == 1, "moved, not saved again")
            #expect(SavePath.moveToTop(saved.id, in: space))
            #expect(library.folderID(containing: saved.id) == nil)
        }
    }


    /// Every page with an address can be pinned, Zigzag's own pages and a blank page included (owner decision: every
    /// tab pins); only a new tab with no address has nothing to pin.
    @Test func everyPageWithAnAddressCanBePinned() throws {
        let space = library.spaces[0].id
        for address in ["zigzag://settings", "zigzag://history", "about:blank", "https://example.com/", "file:///tmp/a.pdf"] {
            let tab = Tab(url: try #require(URL(string: address)), title: address, spaceID: space)
            #expect(SavePath.Page(tab: tab) != nil, "\(address) pins")
            #expect(AddressView.canSave(for: tab), "\(address) has the star")
        }
        let empty = Tab(url: nil, spaceID: space)
        #expect(SavePath.Page(tab: empty)?.url == Bookmark.emptyTab)
        #expect(AddressView.canSave(for: empty))
    }

    /// Pin Tab in a tab's menu, ⌘D and Pin Split View → the Edit menu says Undo Pin Tab, and after unpinning Undo
    /// Unpin Tab, as before the menus were one.
    @Test func pinningFromTheMenuIsNamedPinTabInTheEditMenu() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = (0..<3).map { Tab(url: URL(string: "https://example.com/undo-name/\($0)")!, title: "Page \($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.select(tabs[0])
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            @MainActor func run(_ title: String, on tab: Tab) throws {
                let menu = SidebarMenus.itemMenu(for: .tab(tab.id), controller: controller)
                let item = try #require(menu.items.first { $0.title == title }, "\(title)")
                undo.beginUndoGrouping()
                defer { undo.endUndoGrouping() }
                NSApp.sendAction(try #require(item.action), to: item.target, from: item)
            }
            #expect(SavePath.saveName == "Pin Tab" && SavePath.unsaveName == "Unpin Tab")
            try run("Pin Tab", on: tabs[0])
            #expect(tabs[0].bookmarkID != nil)
            #expect(undo.undoActionName == "Pin Tab" && undo.undoMenuItemTitle == "Undo Pin Tab")
            try run("Unpin Tab", on: tabs[0])
            #expect(tabs[0].bookmarkID == nil && undo.undoActionName == "Unpin Tab")
            // ⌘D.
            manager.select(tabs[0])
            undo.beginUndoGrouping()
            controller.toggleBookmark(nil)
            undo.endUndoGrouping()
            #expect(tabs[0].bookmarkID != nil && undo.undoActionName == "Pin Tab")
            // A split from its menu.
            manager.makeSplit(tabs[1], with: tabs[2])
            try run("Pin Split View", on: tabs[1])
            #expect(tabs[1].bookmarkID != nil && tabs[2].bookmarkID != nil && undo.undoActionName == "Pin Tab")
        }
    }

    /// A new tab's empty page pins and becomes a favorite like any tab. Kept, it has the empty tab's address; opened
    /// from its pin it's an empty tab with no address, not away from its pin; unpinned, an empty tab again.
    @Test func anEmptyTabPinsAndOpensAsAnEmptyTab() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let empty = Tab(url: nil, spaceID: space), other = Tab(url: nil, spaceID: space)
            manager.adopt([empty, other], in: space)
            manager.select(empty)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            #expect(controller.canPinFromMenu(empty))
            let actions = CommandRanker.contextActions(CommandRanker.context(for: manager)).map(\.id)
            #expect(actions.contains("pin") && actions.contains("favorite"))
            controller.move(.tab(empty.id), to: .pinned)
            controller.move(.tab(other.id), to: .favorites)
            let pin = try #require(empty.bookmarkID), favorite = try #require(other.bookmarkID)
            #expect(Library.shared.bookmark(pin)?.url == Bookmark.emptyTab)
            #expect(Library.shared.isFavorite(favorite) && Library.shared.bookmark(favorite)?.url == Bookmark.emptyTab)
            #expect(Library.shared.bookmark(pin)?.title == empty.displayTitle)
            // Unloaded and opened again from its pin: an empty tab, as a new tab is.
            manager.close(empty)
            #expect(manager.bookmarkTab(for: pin) == nil)
            manager.openBookmark(try #require(Library.shared.bookmark(pin)))
            let opened = try #require(manager.bookmarkTab(for: pin))
            #expect(opened.url == nil)
            #expect(opened.displayTitle == Tab(url: nil, spaceID: space).displayTitle)
            #expect(!manager.isAway(pin))
            // Back among the tabs: an empty tab again, and it pins once more.
            controller.move(.pinned(pin), to: .tabs)
            #expect(opened.bookmarkID == nil && opened.url == nil)
            #expect(manager.tabs(in: space).contains { $0 === opened })
            controller.move(.tab(opened.id), to: .pinned)
            #expect(opened.bookmarkID.flatMap(Library.shared.bookmark)?.url == Bookmark.emptyTab)
        }
    }

    /// A pinned new tab is an empty tab wherever it opens, never a page at about:blank: Back to Pinned Page from a
    /// page it went to, Open All in Tabs on its folder, and beside the page you're on from New Split View.
    @Test func aPinnedNewTabNeverLoadsABlankPage() throws {
        try scratch { space, _, folder in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let here = Tab(url: URL(string: "https://example.com/here")!, title: "Here", spaceID: space)
            manager.adopt([here], in: space)
            manager.select(here)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let kept = try #require(Library.shared.addBookmark(url: Bookmark.emptyTab, title: "New Tab", to: space))
            var blank: [Tab] { manager.allTabs.filter { $0.url == Bookmark.emptyTab } }

            // It went to a page: back is the empty tab it's kept as.
            let wandered = Tab(url: URL(string: "https://example.com/wandered")!, title: "Wandered", spaceID: space)
            manager.adoptBookmarkTab(wandered, bookmarkID: kept.id)
            #expect(manager.isAway(kept.id))
            manager.resetBookmarkTab(kept.id)
            #expect(manager.bookmarkTab(for: kept.id) == nil && manager.isNewTab(kept) && !manager.isAway(kept.id))
            #expect(blank.isEmpty)

            // Open All in Tabs: an empty tab among the folder's pages.
            let filed = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/filed")!, title: "Filed", to: space))
            Library.shared.setFolder(of: kept.id, to: folder.id)
            Library.shared.setFolder(of: filed.id, to: folder.id)
            controller.openAllInTabs(folder.id)
            let opened = manager.currentTabs.filter { $0 !== here && $0.bookmarkID == nil }
            #expect(opened.map(\.url) == Library.shared.allBookmarkIDs(inFolder: folder.id).map { Library.shared.bookmark($0)?.pageURL })
            #expect(opened.contains { $0.url == nil } && blank.isEmpty)
            _ = manager.close(opened)

            // In a pinned split, back is an empty pane again.
            let pair = try #require(TabManager.SplitPair(ids: [kept.id, filed.id], shape: TileShape(regions: [.left, .right], column: 0.5)))
            Library.shared.addPinnedSplits([PinnedSplit(layout: pair)], in: space)
            let wanderedAgain = Tab(url: URL(string: "https://example.com/again")!, title: "Again", spaceID: space)
            manager.adoptBookmarkTab(wanderedAgain, bookmarkID: kept.id)
            manager.resetBookmarkTab(kept.id)
            let pane = try #require(manager.bookmarkTab(for: kept.id))
            #expect(pane.url == nil && manager.split(for: pane)?.count == 2 && blank.isEmpty)
            _ = manager.close(manager.panes(of: pane))

            // New Split View on it while it's in that split: its page opens here, an empty tab.
            manager.select(here)
            controller.newSplitView(nil)
            #expect(controller.commandBar.mode == .split)
            let before = Set(manager.allTabs.map(\.id))
            controller.commandBar.debugActivate(CommandResult(kind: .bookmark(kept.id), title: kept.title, detail: ""))
            let made = manager.allTabs.filter { !before.contains($0.id) }
            #expect(made.count == 1 && made.first?.url == nil && made.first?.bookmarkID == nil)
            #expect(blank.isEmpty)
        }
    }

    /// A pinned tab gone to a Zigzag view or about:blank still unpins with ⌘D and keeps its filled star.
    @Test func aPinnedTabShowingAZigzagViewStillUnpins() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let blank = Tab(url: try #require(URL(string: "about:blank")), title: "Blank", spaceID: space)
            let settings = Tab(url: try #require(URL(string: "zigzag://settings")), title: "Settings", spaceID: space)
            manager.adopt([blank, settings], in: space)
            manager.select(blank)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            #expect(AddressView.canSave(for: blank))

            let pinned = SavePath.Page(url: try #require(URL(string: "https://example.com/pinned")), title: "Pinned", tab: blank)
            let saved = try #require(SavePath.save(pinned, to: SavePath.quickPlace(in: space), in: manager))
            #expect(blank.bookmarkID == saved.id)
            #expect(AddressView.canSave(for: blank))
            let address = AddressView()
            address.setSaved(true, canSave: AddressView.canSave(for: blank))
            #expect(!address.saveButton.isHidden)
            #expect(address.saveButton.symbol == "star.fill")

            #expect(controller.save(blank, request: .quick))
            #expect(blank.bookmarkID == nil)
            #expect(library.bookmark(saved.id) == nil)
        }
    }

    /// Every route pins a Zigzag page: drag, a split beside a pinned page, the favorites, a folder, the command bar.
    @Test func zigzagsOwnViewsPinByEveryRoute() throws {
        try scratch { space, _, folder in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let settings = Tab(url: try #require(URL(string: "zigzag://settings")), title: "Settings", spaceID: space)
            let history = Tab(url: try #require(URL(string: "zigzag://history")), title: "History", spaceID: space)
            let blank = Tab(url: try #require(URL(string: "about:blank")), title: "Blank", spaceID: space)
            let page = Tab(url: try #require(URL(string: "https://example.com/drag")), title: "Example", spaceID: space)
            manager.adopt([settings, history, blank, page], in: space)
            manager.select(settings)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pinned")!, title: "Pinned", to: space))
            let actions = CommandRanker.contextActions(CommandRanker.context(for: manager)).map(\.id)
            #expect(actions.contains("pin") && actions.contains("pin-to-folder") && actions.contains("favorite"))
            controller.move(.tab(settings.id), to: .pinned, at: TabManager.ItemLanding(space: space, index: 0, alone: true))
            #expect(settings.bookmarkID != nil)
            controller.move(.tab(blank.id), to: .favorites)
            #expect(blank.isFavorite)
            controller.fileMarked([.tab(history.id)], in: folder.id)
            #expect(history.bookmarkID != nil)
            controller.dropOnMiddle(.tab(page.id), onto: .pinned(pinned.id), onRight: true)
            #expect(page.bookmarkID != nil)
        }
    }

    /// Out of Pinned or Favorites to the tabs and back in, whatever the page shows: it pins again at its address.
    @Test func aPinnedOrFavoritePageGoesOutToTheTabsAndBackIn() throws {
        try scratch { space, _, _ in
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let settings = Tab(url: try #require(URL(string: "zigzag://settings")), title: "Settings", spaceID: space)
            let blank = Tab(url: try #require(URL(string: "about:blank")), title: "Blank", spaceID: space)
            manager.adopt([settings, blank], in: space)
            manager.select(settings)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            controller.move(.tab(settings.id), to: .pinned)
            controller.move(.tab(blank.id), to: .favorites)
            let pinID = try #require(settings.bookmarkID), favoriteID = try #require(blank.bookmarkID)
            controller.move(.pinned(pinID), to: .tabs)
            controller.move(.pinned(favoriteID), to: .tabs)
            #expect(settings.bookmarkID == nil && blank.bookmarkID == nil && !blank.isFavorite)
            #expect(manager.tabs(in: space).contains { $0 === settings } && manager.tabs(in: space).contains { $0 === blank })
            controller.move(.tab(settings.id), to: .pinned)
            controller.move(.tab(blank.id), to: .favorites)
            #expect(Library.shared.bookmark(try #require(settings.bookmarkID))?.url.absoluteString == "zigzag://settings")
            let again = try #require(blank.bookmarkID)
            #expect(Library.shared.isFavorite(again) && Library.shared.bookmark(again)?.url.absoluteString == "about:blank")
        }
    }

    /// After a relaunch a pinned or favorite Zigzag page opens as itself: the saved address comes back out of
    /// Library.json, and a fresh window's tab for it is Settings, History or a blank page again.
    @Test func pinnedZigzagPagesComeBackAfterARelaunch() throws {
        // The file goes back to what the library holds once this is over.
        defer { Library.shared.flush() }
        try scratch { space, _, _ in
            let addresses = ["zigzag://settings", "zigzag://history", "about:blank"]
            for address in addresses {
                let url = try #require(URL(string: address))
                _ = try #require(Library.shared.addBookmark(url: url, title: address, to: space))
            }
            _ = Library.shared.addFavorite(url: try #require(URL(string: "zigzag://history")), title: "History", in: Library.shared.profileID(ofSpace: space))
            // The relaunch: the file the library's writer leaves, read as launch reads it.
            let read = try PageItemTests().relaunched()
            let kept = try #require(read.spaces.first { $0.id == space }).bookmarks
            #expect(kept.map(\.url.absoluteString) == addresses)
            #expect(read.favorites.contains { $0.url.absoluteString == "zigzag://history" && $0.title == "History" })
            // The library holds only what the file gave back.
            for mark in Library.shared.bookmarks(in: space) { Library.shared.removeBookmark(mark.id) }
            #expect(Library.shared.bookmarks(in: space).isEmpty)
            for mark in kept { _ = try #require(Library.shared.addBookmark(url: mark.url, title: mark.title, icon: mark.icon, to: space, id: mark.id)) }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            for mark in Library.shared.bookmarks(in: space) {
                manager.openBookmark(mark)
                let tab = try #require(manager.bookmarkTab(for: mark.id))
                // A blank page is kept as an empty tab and opens as one.
                #expect(tab.url == mark.pageURL)
                #expect(tab.url.map { addresses.contains($0.absoluteString) } ?? (mark.url == Bookmark.emptyTab))
                if SettingsPage.isSettings(tab.url) { #expect(tab.displayTitle == "Settings") }
                if HistoryPage.isHistory(tab.url) { #expect(HistoryPage.isInternal(tab.url)) }
            }
        }
    }
}
