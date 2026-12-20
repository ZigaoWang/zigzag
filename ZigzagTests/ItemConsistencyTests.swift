import AppKit
import Foundation
import Testing
@testable import Zigzag

/// The contract (#1009): a tab, a pinned page, a pin in a folder, a favorite, a pinned tile and a folded tile are one
/// item in different places. Every sitting × every page count × every action runs here from two lists, and each
/// action must come out the same. A new sitting or action has no case in the switches below, so it doesn't build
/// until it's handled; a new place in the app fails `everyPlaceHasASitting`.
@MainActor @Suite(.serialized) struct ItemConsistencyTests {
    /// Every way an item sits in the sidebar.
    enum Sitting: String, CaseIterable, Sendable {
        case tab, pinned, folderPin, favorite, pinnedTile, foldedTile

        /// Where its pages are kept.
        var place: TabManager.ItemPlace {
            switch self {
            case .tab: .tabs
            case .pinned, .pinnedTile, .foldedTile: .pinned
            case .folderPin: .folder
            case .favorite: .favorites
            }
        }
    }

    /// Everything an item can be asked to do.
    enum Action: String, CaseIterable, Sendable {
        case menu, touchHold, middleDrop, move, pullOut, detach, turnSplit, close, keys, commandBar
    }

    private let base = PageItemTests()

    @Test func everyPlaceHasASitting() {
        #expect(Set(Sitting.allCases.map(\.place)) == Set(TabManager.ItemPlace.allCases))
    }

    @Test(arguments: Sitting.allCases, Action.allCases) func everyActionComesOutTheSame(sitting: Sitting, action: Action) throws {
        for count in 1...TileShape.maxPanes {
            try base.inWindow { controller, space in
                let item = try Item(sitting, count, base: base, controller: controller, space: space)
                switch action {
                case .menu: try menu(item)
                case .touchHold: try touchHold(item)
                case .middleDrop: try middleDrop(item)
                case .move: try move(item)
                case .pullOut: try pullOut(item)
                case .detach: try detach(item)
                case .turnSplit: try turnSplit(item)
                case .close: try close(item)
                case .keys: try keys(item)
                case .commandBar: try commandBar(item)
                }
            }
        }
    }

    // MARK: The item under test

    /// An item of `count` pages sitting one way, in a window laid out to show it.
    @MainActor struct Item {
        let sitting: Sitting
        let count: Int
        let pages: [TabManager.RowPage]
        let base: PageItemTests
        let controller: BrowserWindowController
        let space: UUID
        var manager: TabManager { controller.tabManager }
        var label: String { "\(count) as \(sitting.rawValue)" }
        var addresses: [URL] { (0..<count).map { base.address("i", $0) } }

        init(_ sitting: Sitting, _ count: Int, base: PageItemTests, controller: BrowserWindowController, space: UUID) throws {
            self.sitting = sitting
            self.count = count
            self.base = base
            self.controller = controller
            self.space = space
            let at: PageItemTests.Place = switch sitting.place {
            case .tabs: .tabs
            case .pinned: .pinned
            case .folder: .folder
            case .favorites: .favorites
            }
            pages = try base.make(count, at: at, named: "i", in: controller, space)
            if sitting == .pinnedTile { Library.shared.showAsTile(true, pages.map(\.id)) }
            if sitting == .foldedTile { controller.sidebar.isFolded = true }
            show()
        }

        func show() {
            controller.window?.orderFront(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.layoutSubtreeIfNeeded()
            controller.sidebar.favorites.layoutSubtreeIfNeeded()
            controller.sidebar.pinnedTiles.layoutSubtreeIfNeeded()
        }

        /// The row or tile that draws it.
        func view() throws -> InteractiveView {
            let lead = pages[0].id
            let view: NSView? = switch sitting {
            case .tab: controller.sidebar.list.tabRow(lead)
            case .pinned, .folderPin, .foldedTile: controller.sidebar.list.bookmarkRow(lead)
            case .favorite: controller.sidebar.favorites.tile(for: lead)
            case .pinnedTile: controller.sidebar.pinnedTiles.tile(for: lead)
            }
            return try #require(view as? InteractiveView, "\(label) has a view")
        }

        /// The item as it is now, found by its first address.
        func now() throws -> (pages: [URL], place: PageItemTests.Place) {
            let page = try #require(base.find(addresses[0], in: controller, space), "\(label) is somewhere")
            return try #require(base.item(of: page, in: controller, space), "\(label) is one item")
        }

        func page(_ url: URL) throws -> TabManager.RowPage { try #require(base.find(url, in: controller, space)) }

        /// Runs `change` as one ⌘Z, then checks ⌘Z puts the library and the tabs back.
        func undoing(_ what: String, _ change: () throws -> Void, then check: () throws -> Void) rethrows {
            let library = Library.shared.snapshot, tabs = manager.tabs(in: space).map(\.id)
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            try change()
            undo.endUndoGrouping()
            try check()
            undo.undo()
            #expect(Library.shared.snapshot == library, "\(label): ⌘Z after \(what) puts the library back")
            #expect(manager.tabs(in: space).map(\.id) == tabs, "\(label): ⌘Z after \(what) puts the tabs back")
        }

        func menu(_ page: TabManager.RowPage) -> NSMenu { SidebarMenus.itemMenu(for: page, controller: controller) }

        func run(_ title: String, in menu: NSMenu) throws {
            let item = try #require(menu.items.first { $0.title == title }, "\(label): \(title)")
            NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        }
    }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }

    // MARK: Menu

    /// What an ability is called in a menu, by the place the item is in: only moves, going back and closing are named
    /// for the place.
    private func names(of ability: TabManager.ItemAbility, in place: TabManager.ItemPlace) -> [String] {
        let favorite = place == .favorites, tab = place == .tabs
        switch ability {
        case .goBack: return [favorite ? "Back to Favorite’s Page" : "Back to Pinned Page"]
        case .keepCurrent: return [favorite ? "Set Current Page as Favorite" : "Set Current Page as Pinned"]
        case .detach: return [favorite ? "Separate from Favorite" : "Separate from Pinned Tab"]
        case .leaveSplit: return ["Remove from Split View"]
        case .separate: return ["Separate Tabs"]
        case .mute: return ["Mute Tab", "Unmute Tab"]
        case .giveToAIApps: return [GivenTabsWords.give, GivenTabsWords.takeBack]
        case .reload: return ["Reload Page"]
        case .suspend: return ["Suspend Page"]
        case .duplicate: return ["Duplicate Tab"]
        case .copyLink: return ["Copy Link"]
        case .move(let to):
            switch (place, to) {
            case (.tabs, .pinned): return ["Pin Tab", "Pin Split View", "Pin Group"]
            case (.pinned, .tabs), (.folder, .tabs): return ["Unpin Tab", "Unpin Split View", "Unpin Group"]
            case (.favorites, .tabs): return ["Move to Tabs"]
            case (.tabs, .favorites), (.pinned, .favorites), (.folder, .favorites): return ["Add to Favorites"]
            case (.favorites, .pinned): return ["Move to Pinned"]
            case (.folder, .pinned): return ["Remove from Folder"]
            case (.pinned, .folder), (.folder, .folder): return ["Add to New Folder", "Add to Folder"]
            case (.tabs, .tabs), (.pinned, .pinned), (.favorites, .favorites), (.tabs, .folder), (.favorites, .folder): return []
            }
        case .bookmark: return ["Bookmark Page…"]
        case .group: return ["New Group with Tab", "Add to Group", "Remove from Group"]
        case .pickedToTabs: return ["Move to Tabs"]
        case .moveToSpace: return ["Move to Space"]
        case .openInSplit: return ["Open in Split View"]
        case .moveToWindow: return ["Move Tab to New Window"]
        case .openInMini: return ["Open in Zigzag Mini"]
        case .showAsTile: return ["Show as Tile", "Show as Row"]
        case .rename: return ["Rename"]
        case .changeIcon: return [SidebarMenus.changeIconTitle]
        case .close: return [tab ? "Close Tab" : "Unload Page"]
        case .closeAll: return [tab ? "Close Split View" : "Unload Pages"]
        case .closeBelow: return ["Close Tabs Below"]
        case .closeOthers: return ["Close Other Tabs"]
        case .remove: return favorite ? ["Remove from Favorites"] : (1...TileShape.maxPanes).map(SidebarMenus.removePinsTitle)
        }
    }

    /// The menu's section an ability is in: the split, the page, where it's kept, where it's shown, its name and
    /// icon, closing.
    private func section(of ability: TabManager.ItemAbility) -> Int {
        switch ability {
        case .goBack, .keepCurrent, .detach, .leaveSplit, .separate, .giveToAIApps: 0
        case .reload, .suspend, .duplicate, .mute, .copyLink: 1
        case .move, .bookmark, .group, .pickedToTabs, .moveToSpace: 2
        case .openInSplit, .moveToWindow, .openInMini, .showAsTile: 3
        case .rename, .changeIcon: 4
        case .close, .closeAll, .closeBelow, .closeOthers, .remove: 5
        }
    }

    /// What depends on the rest of the window (the tab you're on, the tabs around it, a setting), not on the item.
    private static let situational: Set<TabManager.ItemAbility> = [.openInSplit, .suspend, .closeBelow, .closeOthers, .giveToAIApps, .pickedToTabs]

    /// What a page of the item can do: the same in every sitting, but for what a place declares.
    private func expected(_ item: Item, _ page: TabManager.RowPage) -> Set<TabManager.ItemAbility> {
        var can: Set<TabManager.ItemAbility> = [.copyLink, .bookmark, .rename, .changeIcon]
        if item.count > 1 { can.insert(.separate) }
        if item.count > 2 { can.insert(.leaveSplit) }
        if item.manager.liveTab(of: page) != nil { can.formUnion([.reload, .duplicate, .mute, .close]) }
        if item.count > 1, item.pages.contains(where: { item.manager.liveTab(of: $0) != nil }) { can.insert(.closeAll) }
        for place in TabManager.ItemPlace.allCases where place != item.sitting.place { can.insert(.move(place)) }
        // Declared by the place: groups are the tabs', folders and tiles Pinned's; a tab can leave for a window of
        // its own or Zigzag Mini, a kept page can be removed; a favorite has no space to move to.
        switch item.sitting.place {
        case .tabs:
            can.remove(.move(.folder))
            can.formUnion([.group, .moveToWindow, .openInMini, .moveToSpace])
        case .pinned: can.formUnion([.remove, .showAsTile, .moveToSpace])
        case .folder: can.formUnion([.remove, .move(.folder), .moveToSpace])
        case .favorites:
            can.remove(.move(.folder))
            can.insert(.remove)
        }
        return can
    }

    /// The menu of each page lists exactly its abilities: every ability by its words for the place, nothing else,
    /// in the one order of sections. Checked as the item is made, and again with its pages loaded.
    private func menu(_ item: Item) throws {
        if Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Other") }
        try checkMenus(item, "at rest")
        for page in item.pages {
            if case .pinned(let id) = page { item.manager.openBookmark(try #require(Library.shared.bookmark(id))) }
        }
        #expect(item.manager.liveTab(of: item.pages[0]) != nil, "\(item.label): loaded")
        try checkMenus(item, "loaded")
    }

    private func checkMenus(_ item: Item, _ state: String) throws {
        let place = item.sitting.place
        for page in item.pages {
            let label = "\(item.label), \(state)"
            let abilities = item.manager.abilities(of: page)
            #expect(abilities.subtracting(Self.situational) == expected(item, page).subtracting(Self.situational), "\(label): abilities")
            let shown = titles(item.menu(page))
            var sections: [[Int]] = [[]]
            for title in shown {
                if title == "-" { sections.append([]); continue }
                let owners = abilities.filter { names(of: $0, in: place).contains(title) }
                #expect(owners.count == 1, "\(label): \(title) is there for one ability")
                if let owner = owners.first { sections[sections.count - 1].append(section(of: owner)) }
            }
            for ability in abilities {
                #expect(shown.contains { names(of: ability, in: place).contains($0) }, "\(label): \(ability) is in the menu")
            }
            // Mute leads the menu only while the page sounds; nothing here does.
            #expect(sections.allSatisfy { Set($0).count == 1 }, "\(label): one section each \(sections)")
            let order = sections.compactMap(\.first)
            #expect(order == order.sorted() && Set(order).count == order.count, "\(label): the split, the page, kept, shown, name and icon, closing")
            #expect(shown.contains("Move to Space") == (place != .favorites), "\(label): only a favorite has no space to move to")
        }
    }

    /// A hold opens the menu a right-click opens, the one the item's builder makes, and moving away drags: the view
    /// hands the one hold path (`InteractiveView.beginTouchHold`) its menu and its drag.
    private func touchHold(_ item: Item) throws {
        let view = try item.view()
        #expect(view.onRightClick != nil && view.onDragStart != nil && view.dragsByTouch, "\(item.label): a hold has a menu and a drag")
        let window = try #require(item.controller.window)
        let point = view.convert(NSPoint(x: 3, y: view.bounds.midY), to: nil)
        let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let held = try #require(view.onRightClick?(event), "\(item.label): a menu")
        let built = item.pages.map { titles(item.menu($0)) }
        #expect(built.contains(titles(held)), "\(item.label): the view's menu is the item's own")
    }

    // MARK: Drops and moves

    /// A page alone dropped on its middle: two make a split, a split takes it in, four take no more.
    private func middleDrop(_ item: Item) throws {
        let carried = try item.base.make(1, at: .tabs, named: "c", in: item.controller, item.space)[0]
        let offer = item.manager.middleDrop(carried, onto: item.pages[0], onRight: true)
        guard item.count < TileShape.maxPanes else {
            #expect(offer == nil, "\(item.label): full")
            return
        }
        #expect(offer != nil, "\(item.label): takes a page")
        let place = try item.now().place
        try item.undoing("a middle drop") {
            item.controller.dropOnMiddle(carried, onto: item.pages[0], onRight: true)
        } then: {
            let joined = try item.now()
            #expect(joined.pages.count == item.count + 1 && joined.place == place, "\(item.label): one more page, where it was")
        }
    }

    /// To every other place and back: its pages whole and in order each way, each move one ⌘Z.
    private func move(_ item: Item) throws {
        let folder = try #require(Library.shared.addFolder(named: "Shelf", with: [], in: item.space)).id
        let home = try item.now()
        for place in TabManager.ItemPlace.allCases where place != item.sitting.place {
            try item.undoing("a move to \(place)") {
                item.controller.move(try item.page(item.addresses[0]), to: place, folder: place == .folder ? folder : nil)
                let there = try item.now()
                #expect(there.pages == item.addresses, "\(item.label) → \(place): every page, in order")
                #expect(TabManager.ItemPlace(there.place) == place, "\(item.label) → \(place): it's there")
                item.controller.move(try item.page(item.addresses[0]), to: item.sitting.place,
                                     folder: item.sitting.place == .folder ? Library.shared.folders(in: item.space).first { $0.id != folder }?.id : nil)
            } then: {
                let back = try item.now()
                #expect(back.pages == item.addresses && back.place == home.place, "\(item.label) → \(place) → back")
            }
        }
    }

    /// One page out from its menu: of three or four it leaves and the rest close up; of two the split ends; either
    /// way every page stays where it's kept.
    private func pullOut(_ item: Item) throws {
        let last = item.pages[item.count - 1]
        guard item.count > 1 else {
            #expect(!item.manager.abilities(of: last).contains(.separate) && !item.manager.abilities(of: last).contains(.leaveSplit))
            return
        }
        let place = try item.now().place
        try item.undoing("pulling a page out") {
            try item.run(item.count > 2 ? "Remove from Split View" : "Separate Tabs", in: item.menu(last))
        } then: {
            let rest = try item.now()
            #expect(rest.pages == Array(item.addresses.dropLast()) && rest.place == place, "\(item.label): the rest stay together")
            let out = try #require(item.base.item(of: try item.page(item.addresses[item.count - 1]), in: item.controller, item.space))
            #expect(out.pages == [item.addresses[item.count - 1]] && out.place == place, "\(item.label): the page is on its own, where it was")
        }
    }

    /// A kept page that wandered off its address lets that page go as a tab of its own; one ⌘Z puts it back in the
    /// kept page, and in its split. A tab has no address to wander from.
    private func detach(_ item: Item) throws {
        let page = item.pages[0]
        let title: String
        switch item.sitting.place {
        case .tabs:
            #expect(!item.manager.abilities(of: page).contains(.detach), "\(item.label): nothing to separate from")
            return
        case .pinned, .folder: title = "Separate from Pinned Tab"
        case .favorites: title = "Separate from Favorite"
        }
        let tab = try select(item)
        Library.shared.updateBookmark(page.id, url: item.base.address("kept", 0))
        #expect(item.manager.abilities(of: page).contains(.detach), "\(item.label): it wandered off")
        let split = item.manager.split(for: tab)
        #expect((split?.count ?? 1) == item.count, "\(item.label): open as it's kept")
        try item.undoing("separating its page") {
            try item.run(title, in: item.menu(page))
        } then: {
            #expect(item.manager.bookmarkTab(for: page.id) == nil && tab.bookmarkID == nil, "\(item.label): the page is its own")
            #expect(item.manager.tabs(in: item.space).contains { $0 === tab }, "\(item.label): among the tabs")
            #expect(Library.shared.bookmark(page.id) != nil, "\(item.label): still kept")
            #expect(item.controller.sidebarUndo.undoActionName == title)
        }
        #expect(item.manager.bookmarkTab(for: page.id) === tab && tab.bookmarkID == page.id, "\(item.label): ⌘Z puts the page back in it")
        #expect(item.manager.split(for: tab) == split, "\(item.label): ⌘Z puts its split back")
    }

    /// Stack Vertically turns a split of two, and the layout kept for it; one ⌘Z turns both back, ⇧⌘Z turns them
    /// again. A page alone has no split to turn, and a group's pages keep their places.
    private func turnSplit(_ item: Item) throws {
        let tab = try select(item)
        let turn = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleSplitOrientation(_:)), keyEquivalent: "")
        guard item.count == 2 else {
            #expect(!item.controller.validateMenuItem(turn), "\(item.label): nothing to turn")
            return
        }
        #expect(item.controller.validateMenuItem(turn) && turn.title == "Stack Vertically", "\(item.label): Stack Vertically")
        let before = try #require(item.manager.split(for: tab))
        func kept() -> Bool? { Library.shared.pinnedSplit(containing: item.pages[0].id)?.vertical }
        #expect((kept() != nil) == (item.sitting.place != .tabs), "\(item.label): a kept split keeps its layout")
        let undo = item.controller.sidebarUndo
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        item.controller.toggleSplitOrientation(turn)
        undo.endUndoGrouping()
        #expect(item.manager.split(for: tab)?.vertical == true && kept() != false, "\(item.label): stacked")
        #expect(undo.undoActionName == "Stack Vertically")
        undo.undo()
        #expect(item.manager.split(for: tab) == before && kept() != true, "\(item.label): ⌘Z puts it side by side again")
        undo.redo()
        #expect(item.manager.split(for: tab)?.vertical == true && kept() != false, "\(item.label): ⇧⌘Z stacks it again")
    }

    /// Closing a page: a tab closes; a kept page unloads and stays kept. The one difference a place makes.
    private func close(_ item: Item) throws {
        let page = item.pages[0]
        switch item.sitting.place {
        case .tabs:
            #expect(titles(item.menu(page)).contains("Close Tab"))
            guard case .tab(let id) = page, let tab = item.manager.tab(with: id) else { return }
            item.controller.closeWithUndo(tab)
            #expect(item.manager.tab(with: id) == nil, "\(item.label): closed")
        case .pinned, .folder, .favorites:
            let mark = try #require(Library.shared.bookmark(page.id))
            item.manager.openBookmark(mark)
            #expect(item.manager.bookmarkTab(for: mark.id) != nil)
            try item.run("Unload Page", in: item.menu(page))
            #expect(item.manager.bookmarkTab(for: mark.id) == nil, "\(item.label): unloaded")
            #expect(Library.shared.bookmark(mark.id) != nil, "\(item.label): still kept")
        }
    }

    // MARK: Keys and the command bar

    /// The item's first page in front, as a click on it puts it.
    private func select(_ item: Item) throws -> Tab {
        switch item.pages[0] {
        case .tab(let id):
            let tab = try #require(item.manager.tab(with: id))
            item.manager.select(tab)
            return tab
        case .pinned(let id):
            item.manager.openBookmark(try #require(Library.shared.bookmark(id)))
            return try #require(item.manager.bookmarkTab(for: id))
        }
    }

    /// ⌘D is on for every item and moves it whole: a tab's into Pinned, a kept one back to the tabs.
    private func keys(_ item: Item) throws {
        _ = try select(item)
        let pin = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleBookmark(_:)), keyEquivalent: "")
        #expect(item.controller.validateMenuItem(pin), "\(item.label): ⌘D is on")
        item.controller.toggleBookmark(nil)
        let moved = try item.now()
        #expect(moved.pages == item.addresses, "\(item.label): ⌘D moves it whole")
        #expect(TabManager.ItemPlace(moved.place) == (item.sitting.place == .tabs ? .pinned : .tabs), "\(item.label): ⌘D")
    }

    /// The command bar offers every item its way to the other side, in the menu's words: Pin for a tab, the way back
    /// for a kept one.
    private func commandBar(_ item: Item) throws {
        _ = try select(item)
        let actions = CommandRanker.contextActions(CommandRanker.context(for: item.manager))
        let across: String
        switch item.sitting.place {
        case .tabs:
            #expect(actions.contains { $0.id == "favorite" }, "\(item.label): favorite")
            across = "pin"
        case .pinned, .folder, .favorites: across = "unpin"
        }
        // Named as the item's menu names it: Pin Split View for a split, not Pin Tab.
        let command = try #require(actions.first { $0.id == across }, "\(item.label): the way to the other side")
        let named = try #require(item.menu(item.pages[0]).items.first { $0.title == command.title }, "\(item.label): \(command.title) is the menu's word")
        #expect(named.action != nil)
        #expect((command.title == "Pin Split View" || command.title == "Unpin Split View") == (item.count > 1 && item.sitting.place != .favorites), "\(item.label): \(command.title)")
    }
}

extension TabManager.ItemPlace {
    /// The fixture's place as the app names it.
    init(_ place: PageItemTests.Place) {
        self = switch place {
        case .tabs: .tabs
        case .pinned: .pinned
        case .folder: .folder
        case .favorites: .favorites
        }
    }
}
