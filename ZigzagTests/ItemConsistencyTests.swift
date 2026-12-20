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
        case menu, touchHold, middleDrop, move, pullOut, close, keys, commandBar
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

    /// What each ability is called in a menu (a move is named for where the item is), and its section's rank: the
    /// split first, then the page, the moves, the name and icon.
    private static let words: [(ability: TabManager.ItemAbility, names: [String], rank: Int)] = [
        (.leaveSplit, ["Remove from Split View"], 0),
        (.separate, ["Separate Tabs"], 0),
        (.copyLink, ["Copy Link"], 1),
        (.move(.tabs), ["Unpin Tab", "Unpin Split View", "Move to Tabs"], 2),
        (.move(.pinned), ["Pin Tab", "Pin Split View", "Move to Pinned", "Remove from Folder"], 2),
        (.move(.favorites), ["Add to Favorites"], 2),
        (.move(.folder), ["Add to New Folder"], 2),
        (.rename, ["Rename"], 3),
        (.changeIcon, [SidebarMenus.changeIconTitle], 3),
    ]

    /// The abilities are the same in every sitting (but for moving to where it already is), and the menu of each
    /// page lists exactly them, in one order.
    private func menu(_ item: Item) throws {
        for page in item.pages {
            let abilities = item.manager.abilities(of: page)
            var expected: Set<TabManager.ItemAbility> = [.copyLink, .rename, .changeIcon]
            if item.count > 1 { expected.insert(.separate) }
            if item.count > 2 { expected.insert(.leaveSplit) }
            for place in TabManager.ItemPlace.allCases where place != item.sitting.place { expected.insert(.move(place)) }
            // A folder is a place inside Pinned: its menu items are Pinned's, to a folder or to another one.
            switch item.sitting.place {
            case .tabs, .favorites: expected.remove(.move(.folder))
            case .pinned: break
            case .folder: expected.insert(.move(.folder))
            }
            #expect(abilities == expected, "\(item.label): abilities")
            let shown = titles(item.menu(page))
            var ranks: [(at: Int, rank: Int)] = []
            for word in Self.words {
                let at = shown.firstIndex { word.names.contains($0) }
                #expect((at != nil) == abilities.contains(word.ability), "\(item.label): \(word.names[0])")
                if let at { ranks.append((at, word.rank)) }
            }
            let inMenuOrder = ranks.sorted { $0.at < $1.at }.map(\.rank)
            #expect(inMenuOrder == inMenuOrder.sorted(), "\(item.label): the split, the page, the moves, then the name and icon")
            #expect(!shown.contains("Rename…"))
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

    /// The command bar offers every item its way to the other side: Pin for a tab, the way back for a kept one.
    private func commandBar(_ item: Item) throws {
        _ = try select(item)
        let actions = CommandRanker.contextActions(CommandRanker.context(for: item.manager)).map(\.id)
        switch item.sitting.place {
        case .tabs: #expect(actions.contains("pin") && actions.contains("favorite"), "\(item.label): pin and favorite")
        case .pinned, .folder, .favorites: #expect(actions.contains("unpin"), "\(item.label): the way back to the tabs")
        }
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
