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
        case menu, touchHold, middleDrop, move, pullOut, detach, turnSplit, close, remove, keys, commandBar
        case openInSplit, newSplit, paneStep, pageDrop, suspend, newTab, dragOut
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
                case .remove: try remove(item)
                case .keys: try keys(item)
                case .commandBar: try commandBar(item)
                case .openInSplit: try openInSplit(item)
                case .newSplit: try newSplit(item)
                case .paneStep: try paneStep(item)
                case .pageDrop: try pageDrop(item)
                case .suspend: try suspend(item)
                case .newTab: try newTab(item)
                case .dragOut: try dragOut(item)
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

        /// Runs `change` as one ⌘Z, then checks ⌘Z puts the library and the tabs back (`tabs` false: a tab the change
        /// was handed stays).
        func undoing(_ what: String, tabs checksTabs: Bool = true, _ change: () throws -> Void, then check: () throws -> Void) rethrows {
            let library = Library.shared.snapshot, tabs = manager.tabs(in: space).map(\.id)
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            try change()
            undo.endUndoGrouping()
            try check()
            undo.undo()
            #expect(Library.shared.snapshot == library, "\(label): ⌘Z after \(what) puts the library back")
            if checksTabs { #expect(manager.tabs(in: space).map(\.id) == tabs, "\(label): ⌘Z after \(what) puts the tabs back") }
        }

        /// Runs `change` as one event's worth of undo, as a key or a click is.
        func grouped(_ change: () throws -> Void) rethrows {
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            defer { undo.endUndoGrouping() }
            try change()
        }

        /// A tab of its own beside the item's space's tabs, at an address.
        func tab(_ name: String) throws -> Tab {
            let page = try base.make(1, at: .tabs, named: name, in: controller, space)[0]
            return try #require(manager.tab(with: page.id))
        }

        var isKept: Bool { sitting.place != .tabs }

        /// The page of the item under a point of its view (the view's own coordinates), by the part it's on.
        func page(at point: NSPoint, in view: NSView) -> TabManager.RowPage? {
            if let tile = view as? FavoriteTile { return tile.page(at: point).map { .pinned($0.id) } }
            guard let row = view as? TabRowView else { return nil }
            if case .pinned(let lead) = pages[0] {
                let ids = Library.shared.pinnedSplit(containing: lead)?.ids ?? [lead]
                let part = row.half(at: point)
                return ids.indices.contains(part) ? .pinned(ids[part]) : nil
            }
            return row.page(at: point).map { .tab($0.id) }
        }

        /// The item's view and a point of it (in the window) on `page`'s part.
        func point(on page: TabManager.RowPage) throws -> (view: InteractiveView, point: NSPoint) {
            let view = try view()
            view.layoutSubtreeIfNeeded()
            for y in stride(from: 0.125, to: 1, by: 0.125) {
                for x in stride(from: 0.125, to: 1, by: 0.125) {
                    let point = NSPoint(x: view.bounds.width * x, y: view.bounds.height * y)
                    if self.page(at: point, in: view) == page { return (view, view.convert(point, to: nil)) }
                }
            }
            throw PartMissing(label: label)
        }
        struct PartMissing: Error { let label: String }

        /// Presses the view at a point (⌥ held or not) and picks it up as a finger that moved does: the view's own
        /// drag, carried by the finger returned.
        func carry(from start: (view: InteractiveView, point: NSPoint), option: Bool = false) throws -> TouchCarry {
            let window = try #require(controller.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start.point, modifierFlags: option ? [.option] : [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                       eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil }
            #expect(start.view.onDragStart?(down) == true, "\(label): it's picked up")
            #expect(finger.isAttached, "\(label): the finger carries it")
            finger.move(to: start.point)
            return finger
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
        case .markRead: return ["Mark as Read", "Mark as Unread"]
        case .mute: return ["Mute Tab", "Unmute Tab"]
        case .giveToAIApps: return [GivenTabsWords.give, GivenTabsWords.takeBack]
        case .reload: return ["Reload Page"]
        case .suspend: return ["Suspend Page"]
        case .suspendOthers: return ["Suspend Other Tabs"]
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
        case .close: return tab ? ["Close Tab"] : (1...TileShape.maxPanes).map(SidebarMenus.unloadTitle)
        case .closeAll: return [tab ? "Close Split View" : "Unload Pages"]
        case .delete: return [tab ? "Delete Tab" : favorite ? "Delete Favorite" : "Delete Pinned Page"]
        case .closeBelow: return ["Close Tabs Below"]
        case .closeOthers: return ["Close Other Tabs"]
        case .remove: return favorite ? ["Remove from Favorites"] : (1...TileShape.maxPanes).map(SidebarMenus.removePinsTitle)
        }
    }

    /// The menu's section an ability is in: the split, the page, where it's kept, where it's shown, its name and
    /// icon, closing.
    private func section(of ability: TabManager.ItemAbility) -> Int {
        switch ability {
        case .goBack, .keepCurrent, .detach, .leaveSplit, .separate, .giveToAIApps, .markRead: 0
        case .reload, .suspend, .suspendOthers, .duplicate, .mute, .copyLink: 1
        case .move, .bookmark, .group, .pickedToTabs, .moveToSpace: 2
        case .openInSplit, .moveToWindow, .openInMini, .showAsTile: 3
        case .rename, .changeIcon: 4
        case .close, .closeAll, .closeBelow, .closeOthers, .remove, .delete: 5
        }
    }

    /// What depends on the rest of the window (the tab you're on, the tabs around it, a setting), not on the item.
    private static let situational: Set<TabManager.ItemAbility> = [.openInSplit, .suspend, .suspendOthers, .closeBelow, .closeOthers, .giveToAIApps, .pickedToTabs]

    /// What a page of the item can do: the same in every sitting, but for what a place declares.
    private func expected(_ item: Item, _ page: TabManager.RowPage) -> Set<TabManager.ItemAbility> {
        var can: Set<TabManager.ItemAbility> = [.copyLink, .bookmark, .rename, .changeIcon]
        if item.count > 1 { can.insert(.separate) }
        if item.count > 2 { can.insert(.leaveSplit) }
        if item.manager.liveTab(of: page) != nil { can.formUnion([.reload, .duplicate, .mute, .close]) }
        if item.count > 1, item.sitting.place == .tabs, item.pages.contains(where: { item.manager.liveTab(of: $0) != nil }) { can.insert(.closeAll) }
        for place in TabManager.ItemPlace.allCases where place != item.sitting.place { can.insert(.move(place)) }
        // Declared by the place: groups are the tabs', folders and tiles Pinned's; a tab can leave for a window of
        // its own or Zigzag Mini, a kept page can be removed; a favorite has no space to move to.
        switch item.sitting.place {
        case .tabs:
            can.remove(.move(.folder))
            can.formUnion([.group, .moveToWindow, .openInMini, .moveToSpace, .delete])
        case .pinned: can.formUnion([.remove, .delete, .showAsTile, .moveToSpace])
        case .folder: can.formUnion([.remove, .delete, .move(.folder), .moveToSpace])
        case .favorites:
            can.remove(.move(.folder))
            can.formUnion([.remove, .delete])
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
        for page in item.pages {
            let label = "\(item.label), \(state)"
            let abilities = item.manager.abilities(of: page)
            #expect(abilities.subtracting(Self.situational) == expected(item, page).subtracting(Self.situational), "\(label): abilities")
            let shown = titles(item.menu(page))
            checkMenu(shown, lists: abilities, in: item.sitting.place, label)
            #expect(shown.contains("Move to Space") == (item.sitting.place != .favorites), "\(label): only a favorite has no space to move to")
            // The menu's Open in Zigzag Mini and a tab dragged out with ⌥ go by one check.
            #expect(abilities.contains(.openInMini) == (item.manager.liveTab(of: page).map(item.manager.canOpenInMini) ?? false), "\(label): Zigzag Mini")
        }
    }

    /// A menu lists exactly `abilities`: each by its words for the place, nothing else, in the one order of sections.
    private func checkMenu(_ shown: [String], lists abilities: Set<TabManager.ItemAbility>, in place: TabManager.ItemPlace, _ label: String) {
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
    }

    /// Move to Space is one item wherever a menu has it: a tab's, a pinned page's, one in a folder's and a group of
    /// tabs' show the same name and symbol over the same list, the spaces but the one it's in.
    @Test func moveToSpaceIsOneItemInEveryMenu() throws {
        try base.inWindow { controller, space in
            let manager = controller.tabManager
            if Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Other") }
            let tab = try base.make(1, at: .tabs, named: "t", in: controller, space)[0]
            let pinned = try base.make(1, at: .pinned, named: "p", in: controller, space)[0]
            let filed = try base.make(1, at: .folder, named: "f", in: controller, space)[0]
            let grouped = try #require(manager.tab(with: try base.make(1, at: .tabs, named: "g", in: controller, space)[0].id))
            let groupID = try #require(manager.makeGroup(with: [grouped], name: "Reading"))
            let group = try #require(manager.group(groupID))
            let menus = [SidebarMenus.itemMenu(for: tab, controller: controller), SidebarMenus.itemMenu(for: pinned, controller: controller),
                         SidebarMenus.itemMenu(for: filed, controller: controller), SidebarMenus.groupMenu(for: group, controller: controller)]
            let items = try menus.map { try #require($0.items.first { $0.title == "Move to Space" }, "every one has Move to Space") }
            // Under their profiles' names once there's more than one profile.
            let headed = Library.shared.hasManyOfYourProfiles
            let spaces = Library.shared.spaceGroups(excluding: space).flatMap { group in
                (headed ? [group.profile.displayName] : []) + group.spaces.map(\.name)
            }
            for item in items {
                #expect(item.title == SidebarMenus.moveToSpaceTitle && item.image?.tiffRepresentation == items[0].image?.tiffRepresentation)
                #expect(titles(try #require(item.submenu)).filter { $0 != "-" } == spaces, "the spaces but its own")
            }
            // A favorite belongs to every space of its profile: it has none to move to.
            let favorite = try base.make(1, at: .favorites, named: "v", in: controller, space)[0]
            #expect(!titles(SidebarMenus.itemMenu(for: favorite, controller: controller)).contains("Move to Space"))
        }
    }

    /// A loaded page of a space on another profile asks before it comes over, however it comes: joining a tab, a
    /// pinned page or a favorite here, moved here, or pulled out of its split onto here. Declined, nothing has
    /// changed; accepted, it happens.
    @Test(arguments: [PageItemTests.Place.tabs, .pinned, .folder], PageItemTests.Place.allCases)
    func aPageFromAnotherProfileAsksBeforeItComesOver(carried: PageItemTests.Place, target: PageItemTests.Place) throws {
        try base.inWindow { controller, space in
            let manager = controller.tabManager
            controller.window?.orderFront(nil)
            let profile = Library.shared.addProfile(name: "Crossing \(carried.rawValue) \(target.rawValue)")
            let other = Library.shared.addSpace(name: "Crossing space", profile: profile.id).id
            var asked: Set<ObjectIdentifier> = []
            /// The sheet that came up since the last one, if any.
            @MainActor func sheet() -> ConfirmSheet? {
                let new = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.filter { !asked.contains(ObjectIdentifier($0)) }
                asked.formUnion(new.map(ObjectIdentifier.init))
                return new.last
            }
            /// `count` loaded pages kept at `carried` in the other profile's space.
            @MainActor func loaded(_ count: Int, _ name: String) throws -> [TabManager.RowPage] {
                let pages = try base.make(count, at: carried, named: name, in: controller, other)
                for page in pages {
                    let tab = switch page {
                    case .tab(let id): try #require(manager.tab(with: id))
                    case .pinned(let id): manager.pageTab(for: try #require(Library.shared.bookmark(id)))
                    }
                    tab.ensureWebView()
                }
                return pages
            }
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            /// One event's worth of undo, as a click is.
            @MainActor func grouped(_ body: () throws -> Void) rethrows {
                undo.beginUndoGrouping()
                defer { undo.endUndoGrouping() }
                try body()
            }
            /// Runs `change` twice: declined, then accepted.
            @MainActor func asks(_ label: String, _ change: () -> Void) throws {
                undo.removeAllActions()
                let before = Library.shared.snapshot, tabs = manager.arrangement
                grouped(change)
                let first = try #require(sheet(), "\(label): asks first")
                #expect(Library.shared.snapshot == before && manager.isUnchanged(since: tabs), "\(label): nothing moves before the answer")
                grouped { first.debugCancel() }
                #expect(Library.shared.snapshot == before && manager.isUnchanged(since: tabs), "\(label): declined, nothing changes")
                grouped(change)
                let second = try #require(sheet(), "\(label): asks again")
                grouped { second.debugConfirm() }
                #expect(Library.shared.snapshot != before || !manager.isUnchanged(since: tabs), "\(label): accepted, it happens")
            }

            // Joining what's here.
            let onto = try base.make(1, at: target, named: "t", in: controller, space)[0]
            let joiner = try loaded(1, "j")[0]
            #expect(manager.middleDrop(joiner, onto: onto, onRight: true) != nil)
            try asks("join") { controller.dropOnMiddle(joiner, onto: onto, onRight: true) }
            let anchor = try #require(base.find(base.address("t", 0), in: controller, space))
            let joined = try #require(base.item(of: anchor, in: controller, space))
            #expect(joined.pages == [base.address("t", 0), base.address("j", 0)] && joined.place == target)
            undo.undo()
            #expect(sheet() == nil, "undoing doesn't ask")

            // Moved here, to where the target is kept.
            let mover = try loaded(1, "m")[0]
            let place: TabManager.ItemPlace = switch target {
            case .tabs: .tabs
            case .pinned: .pinned
            case .folder: .folder
            case .favorites: .favorites
            }
            let folder: UUID? = if target == .folder { try #require(Library.shared.addFolder(named: "Into", with: [], in: space)).id } else { nil }
            try asks("move") { controller.move(mover, to: place, folder: folder, at: TabManager.ItemLanding(space: target == .favorites ? nil : space, index: 0)) }
            let moved = try #require(base.find(base.address("m", 0), in: controller, space))
            #expect(base.item(of: moved, in: controller, space)?.place == target)

            // Pulled out of its split onto here.
            let split = try loaded(2, "s")
            try asks("pull out") {
                controller.pullOut(split[1], to: space) { page in controller.move(page, to: .tabs, at: TabManager.ItemLanding(space: space, index: 0)) }
            }
            #expect(manager.tabs(in: space).first?.url == base.address("s", 1))
            #expect(sheet() == nil, "one question for the whole change")
            #expect(undo.undoActionName == BrowserWindowController.moveTabName)
        }
    }

    /// Where a kept page is let go in another window: the gap after a tab, a pinned row or a tile, or a tile's middle.
    enum Landing: String, CaseIterable, Sendable {
        case tabs, pinned, favorites, tiles, favoriteMiddle, tileMiddle

        /// Where it's kept from then on.
        var place: PageItemTests.Place {
            switch self {
            case .tabs: .tabs
            case .pinned, .tiles, .tileMiddle: .pinned
            case .favorites, .favoriteMiddle: .favorites
            }
        }
        var isOnTile: Bool { self != .tabs && self != .pinned }
        var isMiddle: Bool { self == .favoriteMiddle || self == .tileMiddle }
    }

    /// A loaded pinned page or favorite carried to another window lands where it's let go: by its row or its tile in
    /// the list, its open page with it, or by its row among the tiles. On another profile that window asks first, once:
    /// declined, nothing has changed in either window.
    @Test(arguments: [Sitting.pinned, .folderPin, .favorite, .pinnedTile], Landing.allCases)
    func aKeptPageCarriedToAnotherWindowAsksFirstOnAnotherProfile(sitting: Sitting, landing: Landing) throws {
        // Another window's list takes a tile wherever it's let go.
        guard !landing.isOnTile || sitting == .pinned || sitting == .folderPin else { return }
        for (count, crosses) in [(1, false), (1, true), (2, false), (2, true)] {
            // Among the tiles a split lands whole; only its second page is loaded.
            guard count == 1 || (landing.isOnTile && !landing.isMiddle) else { continue }
            try base.inWindow { controller, space in
                let label = "\(count) as \(sitting.rawValue) to \(landing.rawValue), \(crosses ? "another" : "the same") profile"
                let profile = crosses ? Library.shared.addProfile(name: "Carried across").id : Library.shared.profileID(ofSpace: space)
                let other = Library.shared.addSpace(name: "Carried to", profile: profile).id
                let there = TabManager(spaceID: other)
                defer { there.invalidate() }
                let target = BrowserWindowController(tabManager: there, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
                defer { target.window?.close() }
                let item = try Item(sitting, count, base: base, controller: controller, space: space)
                let page = item.pages[count - 1]
                let tab = item.manager.pageTab(for: try #require(Library.shared.bookmark(page.id)))
                let web = tab.ensureWebView()
                let mark = try base.make(1, at: landing.place, named: "t", in: target, other)[0]
                if landing.isOnTile, landing.place == .pinned { Library.shared.showAsTile(true, [mark.id]) }
                var seen: [ConfirmSheet] = []
                /// The sheet that came up over the other window since the last one, if any.
                @MainActor func sheet() -> ConfirmSheet? {
                    let new = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.filter { shown in !seen.contains { $0 === shown } }
                    seen += new
                    return new.last
                }
                /// The point of the other window (in its own coordinates) the item is let go at.
                @MainActor func spot() throws -> NSPoint {
                    if landing.isOnTile {
                        let tile = try #require(target.sidebar.tile(for: mark.id), "\(label): the other window's tile")
                        return tile.convert(NSPoint(x: landing.isMiddle ? tile.bounds.midX + 2 : tile.bounds.maxX - 1, y: tile.bounds.midY), to: nil)
                    }
                    let list = target.sidebar.list
                    let row = try #require(landing == .tabs ? list.tabRow(mark.id) : list.bookmarkRow(mark.id), "\(label): the other window's row")
                    return row.convert(NSPoint(x: row.bounds.midX, y: row.isFlipped ? row.bounds.maxY - 1 : 1), to: nil)
                }
                @MainActor func carryOver() throws {
                    item.show()
                    target.window?.orderFrontRegardless()
                    target.sidebar.reloadSpaces(current: other)
                    target.sidebar.list.reload(animated: false)
                    target.sidebar.layoutSubtreeIfNeeded()
                    target.sidebar.list.layoutSubtreeIfNeeded()
                    target.sidebar.favorites.layoutSubtreeIfNeeded()
                    target.sidebar.pinnedTiles.layoutSubtreeIfNeeded()
                    let screen = try #require(target.window).convertPoint(toScreen: try spot())
                    let point = try #require(controller.window).convertPoint(fromScreen: screen)
                    let finger = try item.carry(from: try item.point(on: page))
                    finger.move(to: point)
                    finger.release(at: point)
                }

                if crosses {
                    let library = Library.shared.snapshot, tabs = item.manager.arrangement, tabsThere = there.arrangement
                    @MainActor func nothingChanged(_ when: String) {
                        #expect(Library.shared.snapshot == library, "\(label), \(when): kept where it was")
                        #expect(item.manager.isUnchanged(since: tabs) && there.isUnchanged(since: tabsThere), "\(label), \(when): both windows as they were")
                        #expect(item.manager.liveTab(of: page) === tab && tab.webView === web, "\(label), \(when): its page is still open where it was")
                    }
                    try carryOver()
                    let first = try #require(sheet(), "\(label): asks first")
                    nothingChanged("before the answer")
                    first.debugCancel()
                    nothingChanged("declined")
                    try carryOver()
                    try #require(sheet(), "\(label): asks again").debugConfirm()
                } else {
                    try carryOver()
                }
                #expect(sheet() == nil, "\(label): no other question")
                let landed = try #require(base.find(item.addresses[0], in: target, other), "\(label): it's there")
                let kept = try #require(base.item(of: landed, in: target, other), "\(label): it's one item there")
                let after: [URL] = [base.address("t", 0)] + item.addresses
                #expect(kept.place == landing.place, "\(label): kept where it was let go")
                #expect(kept.pages == (landing.isMiddle ? after : item.addresses), "\(label): every page, in order")
                let order: [URL] = switch landing.place {
                case .tabs: there.tabs(in: other).compactMap(\.url)
                case .pinned, .folder: Library.shared.bookmarks(in: other).map(\.url)
                case .favorites: Library.shared.favorites(in: profile).map(\.url)
                }
                #expect(Array(order.suffix(count + 1)) == after, "\(label): after the one it was let go by")
                if landing.place == .pinned {
                    let tiles = Library.shared.pinnedTiles(in: other).flatMap { [$0.0.id] + $0.partners.map(\.id) }
                    #expect(tiles.contains(landed.id) == landing.isOnTile, "\(label): a tile among the tiles, a row among the rows")
                }
                if !landing.isOnTile {
                    #expect(there.liveTab(of: landed) === tab && item.manager.liveTab(of: page) == nil, "\(label): its open page went along")
                }
                #expect((tab.webView === web) == !crosses, "\(label): reloaded only on another profile")
            }
        }
    }

    /// A pinned page goes to its new space in every window, so one loaded only in another window asks first too, moved
    /// on its own or with other rows.
    @Test func aPinnedPageLoadedOnlyInAnotherWindowAsksFirst() throws {
        try base.inWindow { controller, space in
            let profile = Library.shared.addProfile(name: "Loaded elsewhere")
            let other = Library.shared.addSpace(name: "Loaded elsewhere", profile: profile.id).id
            let marks = try (0..<2).map { i in
                let url = try #require(URL(string: "http://127.0.0.1:9/elsewhere/\(i)"))
                return try #require(Library.shared.addBookmark(url: url, title: "e\(i)", to: space))
            }
            let there = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
            defer {
                there.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            // A window in the other space, for rows carried there from this one.
            let across = TabManager(spaceID: other)
            defer { across.invalidate() }
            let target = BrowserWindowController(tabManager: across, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
            defer { target.window?.close() }
            let tab = there.tabManager.pageTab(for: marks[0])
            let web = tab.ensureWebView()
            #expect(controller.tabManager.bookmarkTab(for: marks[0].id) == nil)
            var seen: [ConfirmSheet] = []
            @MainActor func sheet() -> ConfirmSheet? {
                let new = [controller, target].flatMap { $0.root.overlay.subviews.compactMap { $0 as? ConfirmSheet } }.filter { shown in !seen.contains { $0 === shown } }
                seen += new
                return new.last
            }
            let rows = marks.map { SidebarItem.bookmark($0.id) }
            let top = SidebarDrop(section: .bookmarks, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            let firstTab = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            let ways: [(name: String, move: () -> Void)] = [
                ("one", { controller.move(.pinned(marks[0].id), to: .pinned, at: TabManager.ItemLanding(space: other)) }),
                ("one, on another window's pinned tiles", {
                    target.sidebar.pinnedTiles.isDropTarget = true
                    _ = target.takePinned(marks[0].id, from: controller, at: .zero)
                }),
                ("picked, on a dot", { controller.listMovePickedToSpace(rows, spaceID: other) }),
                ("picked, among the pinned", { controller.listMovePicked(rows, around: rows[0], to: top, in: other) }),
                ("picked, among the tabs", { controller.listMovePickedToTabs(rows, at: 0, in: other, from: space) }),
                ("picked, among another window's tabs", { _ = target.listMovePickedToWindow(rows, around: rows[0], to: firstTab, from: controller) }),
                ("picked, by the menu", { controller.movePickedSidebarSet(rows, to: other) }),
                ("picked pages, by the menu", { controller.moveMarked(rows, to: other) }),
            ]
            for way in ways {
                way.move()
                let asked = try #require(sheet(), "\(way.name): asks first")
                asked.debugCancel()
                #expect(tab.webView === web && Library.shared.spaceID(ofBookmark: marks[0].id) == space, "\(way.name): declined, nothing changes")
            }
            ways[0].move()
            try #require(sheet()).debugConfirm()
            #expect(Library.shared.spaceID(ofBookmark: marks[0].id) == other && tab.spaceID == other)
            // A page not loaded anywhere has nothing to lose.
            controller.move(.pinned(marks[1].id), to: .pinned, at: TabManager.ItemLanding(space: other))
            #expect(sheet() == nil && Library.shared.spaceID(ofBookmark: marks[1].id) == other)
        }
    }

    /// Unload Page on a kept page closes its loaded copies in every window, including a hidden one in a window on
    /// another space. Undo opens the page here again, and the other window's copy stays unloaded, so moving the kept
    /// page across profiles asks nothing.
    @Test func unloadingAPinnedPageAlsoUnloadsItsHiddenCopyInAnotherWindow() throws {
        try base.inWindow { controller, space in
            let profile = Library.shared.addProfile(name: "Hidden pinned copy").id
            let other = Library.shared.addSpace(name: "Hidden pinned copy", profile: profile).id
            let mark = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/hidden-copy/pin")!,
                                                               title: "Pin", to: space))
            let there = WindowManager.shared.newWindow(spaceID: other, showCommandBar: false, placement: .behind)
            defer {
                there.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            let hidden = there.tabManager.pageTab(for: mark)
            _ = hidden.ensureWebView()
            #expect(hidden.spaceID == space && there.tabManager.currentSpaceID == other,
                    "the copy is loaded in the other window, on another space")
            controller.tabManager.openBookmark(mark)
            let here = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            _ = here.ensureWebView()

            controller.closePage(.pinned(mark.id))
            #expect(here.isClosed && controller.tabManager.bookmarkTab(for: mark.id) == nil, "the page unloads here")
            #expect(hidden.isClosed && there.tabManager.bookmarkTab(for: mark.id) == nil,
                    "its hidden copy in the other window unloads too")

            controller.sidebarUndo.undo()
            #expect(controller.tabManager.bookmarkTab(for: mark.id) != nil, "undo opens the page here again")
            #expect(there.tabManager.bookmarkTab(for: mark.id)?.webView == nil,
                    "the other window's copy stays unloaded")
            controller.closePage(.pinned(mark.id))
            #expect(controller.tabManager.bookmarkTab(for: mark.id) == nil)

            controller.move(.pinned(mark.id), to: .pinned, at: TabManager.ItemLanding(space: other))
            let sheets = [controller, there].flatMap { $0.root.overlay.subviews.compactMap { $0 as? ConfirmSheet } }
            #expect(sheets.isEmpty, "an unloaded page moved across profiles asks nothing")
            #expect(Library.shared.spaceID(ofBookmark: mark.id) == other)
        }
    }

    @Test(arguments: [false, true])
    func approvingOnlyTheSourcePageLeavesOtherWindowsAlone(many: Bool) throws {
        try base.inWindow { controller, space in
            let mark = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/only-here")!,
                                                               title: "Pin", to: space))
            let other = Library.shared.addSpace(name: "Other", profile: Library.shared.addProfile(name: "Other").id).id
            let there = WindowManager.shared.newWindow(spaceID: other, showCommandBar: false, placement: .behind)
            defer {
                there.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            let copy = there.tabManager.pageTab(for: mark)
            let page = copy.ensureWebView()
            controller.tabManager.openBookmark(mark)
            let here = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            if many { controller.closeManyWithUndo([here], asking: false) }
            else { controller.closeWithUndo(here, alone: true, asking: false) }
            #expect(here.isClosed)
            #expect(!copy.isClosed && there.tabManager.bookmarkTab(for: mark.id) === copy)
            #expect(copy.webView === page)
        }
    }

    /// Unloading several picked pages does the same for their copies in other windows.
    @Test func unloadingPickedPinnedPagesUnloadsTheirCopiesInOtherWindows() throws {
        try base.inWindow { controller, space in
            let other = Library.shared.addSpace(name: "Picked hidden copies",
                                               profile: Library.shared.addProfile(name: "Picked hidden copies").id).id
            let mark = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/hidden-copy/picked")!,
                                                               title: "Picked", to: space))
            let there = WindowManager.shared.newWindow(spaceID: other, showCommandBar: false, placement: .behind)
            defer {
                there.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            let hidden = there.tabManager.pageTab(for: mark)
            _ = hidden.ensureWebView()
            controller.tabManager.openBookmark(mark)
            let here = try #require(controller.tabManager.bookmarkTab(for: mark.id))

            controller.closeManyWithUndo([here])
            #expect(controller.tabManager.bookmarkTab(for: mark.id) == nil)
            #expect(hidden.isClosed && there.tabManager.bookmarkTab(for: mark.id) == nil,
                    "the other window's hidden copy unloads too")

            controller.sidebarUndo.undo()
            #expect(controller.tabManager.bookmarkTab(for: mark.id) != nil)
            #expect(there.tabManager.bookmarkTab(for: mark.id)?.webView == nil,
                    "undo keeps the other window's copy unloaded")
        }
    }

    /// A favorite loaded only in another window: kept from now on in a space on another profile, that window's page
    /// goes there too, so it asks first. Made a tab there, it leaves that page where it is, and nothing is asked.
    @Test func aFavoriteLoadedOnlyInAnotherWindowAsksWhereItStaysKept() throws {
        try base.inWindow { controller, space in
            let home = Library.shared.profileID(ofSpace: space)
            let other = Library.shared.addSpace(name: "Kept here", profile: Library.shared.addProfile(name: "Kept here").id).id
            let there = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
            defer {
                there.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            let across = TabManager(spaceID: other)
            defer { across.invalidate() }
            let target = BrowserWindowController(tabManager: across, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
            defer { target.window?.close() }
            // As a tile carried over the space's dot leaves it.
            controller.tabManager.showSpaceKeepingPage(other)
            let address = try #require(URL(string: "http://127.0.0.1:9/kept"))
            let row = try #require(Library.shared.addBookmark(url: address.appendingPathComponent("row"), title: "Row", to: other))
            let tab = Tab(url: address.appendingPathComponent("tab"), title: "Tab", spaceID: other)
            controller.tabManager.adopt([tab], in: other)
            var seen: [ConfirmSheet] = []
            @MainActor func sheet() -> ConfirmSheet? {
                let new = [controller, target].flatMap { $0.root.overlay.subviews.compactMap { $0 as? ConfirmSheet } }.filter { shown in !seen.contains { $0 === shown } }
                seen += new
                return new.last
            }
            func gap(_ section: SidebarListView.Section) -> SidebarDrop {
                SidebarDrop(section: section, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            }
            let ways: [(name: String, split: Bool, asks: Bool, move: (TabManager.RowPage) -> Void)] = [
                ("beside a pinned page", false, true, { controller.dropOnMiddle($0, onto: .pinned(row.id), onRight: true) }),
                ("beside a tab", false, false, { controller.dropOnMiddle($0, onto: .tab(tab.id), onRight: true) }),
                ("out of its split, among the pinned", true, true, { controller.pullOut($0, toListAt: (section: .bookmarks, index: 0, folder: nil)) }),
                ("out of its split, among the tabs", true, false, { controller.pullOut($0, toListAt: (section: .tabs, index: 0, folder: nil)) }),
                ("among another window's pinned", false, true, { _ = target.take($0.id, from: controller, to: gap(.bookmarks), at: .zero) }),
                ("among another window's tabs", false, false, { _ = target.take($0.id, from: controller, to: gap(.tabs), at: .zero) }),
            ]
            for (i, way) in ways.enumerated() {
                let marks = (0..<(way.split ? 2 : 1)).map { j in Bookmark(url: address.appendingPathComponent("\(i)/\(j)"), title: "f\(i)\(j)") }
                if way.split {
                    Library.shared.addFavoriteSplit(marks, as: PinnedSplit(left: marks[0].id, right: marks[1].id), in: home)
                } else {
                    Library.shared.addFavorite(url: marks[0].url, title: marks[0].title, id: marks[0].id, in: home)
                }
                let page = there.tabManager.pageTab(for: marks[0])
                let web = page.ensureWebView()
                way.move(.pinned(marks[0].id))
                let asked = sheet()
                #expect((asked != nil) == way.asks, "\(way.name)")
                if way.asks {
                    #expect(page.webView === web && Library.shared.isFavorite(marks[0].id), "\(way.name): nothing moves before the answer")
                    asked?.debugConfirm()
                    #expect(page.spaceID == other && Library.shared.spaceID(ofBookmark: marks[0].id) == other, "\(way.name): there in every window")
                } else {
                    #expect(page.webView === web && page.spaceID == space && !page.isClosed, "\(way.name): the other window's page stays")
                }
                #expect(!Library.shared.isFavorite(marks[0].id), "\(way.name): it went")
            }
        }
    }

    /// The page can close itself, go to another window or lose the space it was to go to while the sheet is up: Move
    /// and Reload then moves only what's still there, and the toast counts just that.
    @Test func nothingGoneWhileTheSheetAskedIsMoved() throws {
        try base.inWindow { controller, space in
            let manager = controller.tabManager
            let profile = Library.shared.addProfile(name: "Asked meanwhile")
            let other = Library.shared.addSpace(name: "Asked meanwhile", profile: profile.id).id
            let tabs = try (0..<11).map { i in
                Tab(url: try #require(URL(string: "http://127.0.0.1:9/asked/\(i)")), title: "Asked \(i)", spaceID: space)
            }
            manager.adopt(tabs, in: space)
            tabs.prefix(5).forEach { $0.ensureWebView() }
            var seen: [ConfirmSheet] = []
            @MainActor func sheet() throws -> ConfirmSheet {
                let new = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.filter { shown in !seen.contains { $0 === shown } }
                seen += new
                return try #require(new.last, "asks first")
            }
            @MainActor func toasts() -> [String] { controller.root.overlay.subviews.compactMap { ($0 as? ToastView)?.label.stringValue } }

            controller.moveToSpaceWithToast(tabs[0], spaceID: other)
            let closed = try sheet()
            manager.close(tabs[0])
            closed.debugConfirm()
            #expect(manager.tabs(in: other).isEmpty && tabs[0].isClosed, "no row for a closed tab")
            #expect(toasts().isEmpty && !controller.sidebarUndo.canUndo)

            let elsewhere = TabManager(spaceID: space)
            defer { elsewhere.invalidate() }
            controller.moveToSpaceWithToast(tabs[1], spaceID: other)
            let left = try sheet()
            elsewhere.take(tabs[1], from: manager, at: 0)
            left.debugConfirm()
            #expect(manager.tabs(in: other).isEmpty && elsewhere.tabs(in: space) == [tabs[1]], "it's in one window only")

            // Picked rows, all of them gone, then the ones left still go.
            controller.moveMarked([.tab(tabs[2].id), .tab(tabs[3].id)], to: other)
            let picked = try sheet()
            manager.close([tabs[2], tabs[3]])
            picked.debugConfirm()
            #expect(manager.tabs(in: other).isEmpty && toasts().isEmpty && !controller.sidebarUndo.canUndo)
            let ways: [(gone: Int, toast: String, move: ([SidebarItem]) -> Void)] = [
                (1, "Moved 2 to Asked meanwhile", { controller.moveMarked($0, to: other) }),
                (2, "Moved to Asked meanwhile", { controller.movePickedSidebarSet($0, to: other) }),
            ]
            for (i, way) in ways.enumerated() {
                let rows = Array(tabs[(5 + i * 3)..<(8 + i * 3)])
                rows[0].ensureWebView()
                way.move(rows.map { .tab($0.id) })
                let asked = try sheet()
                manager.close(Array(rows.prefix(way.gone)))
                asked.debugConfirm()
                #expect(manager.tabs(in: other).filter(rows.contains) == Array(rows.dropFirst(way.gone)))
                #expect(toasts() == [way.toast])
            }

            controller.sidebarUndo.removeAllActions()
            controller.moveToSpaceWithToast(tabs[4], spaceID: other)
            let gone = try sheet()
            Library.shared.removeSpace(other)
            gone.debugConfirm()
            #expect(manager.tabs(in: space).contains(tabs[4]) && tabs[4].spaceID == space && !tabs[4].isClosed)
            #expect(!controller.sidebarUndo.canUndo)
        }
    }

    /// A live folder's page has the item's menu, made from its abilities: what any pinned page in a folder can do,
    /// less what its feed decides (its name, its place, whether it's there), and read or unread.
    @Test func aFeedsPageHasTheItemsMenu() throws {
        try base.inWindow { controller, space in
            let manager = controller.tabManager
            let folder = try #require(Library.shared.addLiveFolder(named: "News", source: .feed(URL(string: "https://example.com/item/feed")!), limit: 25,
                                                                   namedByFeed: false, in: space))
            LiveFolders.shared.apply(.entries([LiveFeed.Entry(key: "n1", url: base.address("feed", 0), title: "N1")], title: nil, feed: nil,
                                              validators: .init()), to: folder.id)
            let mark = try #require(Library.shared.folder(folder.id)?.bookmarkIDs.first.flatMap(Library.shared.bookmark))
            let page = TabManager.RowPage.pinned(mark.id)
            #expect(manager.place(of: page) == .folder)
            var expected: Set<TabManager.ItemAbility> = [.markRead, .copyLink, .bookmark, .move(.favorites)]
            #expect(manager.abilities(of: page).subtracting(Self.situational) == expected, "at rest")
            checkMenu(titles(SidebarMenus.itemMenu(for: page, controller: controller)), lists: manager.abilities(of: page), in: .folder, "a feed's page at rest")
            manager.openBookmark(mark)
            expected.formUnion([.reload, .duplicate, .mute, .close])
            #expect(manager.abilities(of: page).subtracting(Self.situational) == expected, "loaded")
            let shown = titles(SidebarMenus.itemMenu(for: page, controller: controller))
            checkMenu(shown, lists: manager.abilities(of: page), in: .folder, "a feed's page loaded")
            // Opened, it's read.
            #expect(shown.contains("Unload Page") && shown.contains("Mark as Unread"))
            // Read from its menu.
            LiveFolders.shared.setRead(bookmark: mark.id, false)
            #expect(LiveFolders.shared.isUnread(bookmark: mark.id))
            let read = try #require(SidebarMenus.itemMenu(for: page, controller: controller).items.first { $0.title == "Mark as Read" })
            NSApp.sendAction(try #require(read.action), to: read.target, from: read)
            #expect(!LiveFolders.shared.isUnread(bookmark: mark.id))
        }
    }

    /// A finger held on the item, by the hold's own entry points: the menu that opens beside the finger is the menu
    /// of the page held, the one the item's builder makes; moving away puts the menu away and picks the item up, and
    /// it drags; called off, nothing has changed.
    private func touchHold(_ item: Item) throws {
        let start = try item.point(on: item.pages[0])
        let view = start.view
        #expect(view.onRightClick != nil && view.onDragStart != nil && view.dragsByTouch, "\(item.label): a hold has a menu and a drag")
        let list = item.controller.sidebar.list
        let before = try item.now()
        let hold = try #require(view.beginTouchHold(at: start.point), "\(item.label): a hold begins")
        hold.menuWaitEnded()
        let panel = try #require(MenuPanel.current, "\(item.label): the menu opens")
        #expect(hold.menu === panel && panel.isHeldByTouch, "\(item.label): held by the finger")
        #expect(!panel.touchContains(start.point) && panel.touchDistance(to: start.point) >= TouchHold.menuGap - 0.5, "\(item.label): beside the finger")
        #expect(panel.debugItemFrames.map(\.title) == titles(item.menu(item.pages[0])).filter { $0 != "-" }, "\(item.label): the item's own menu for the page held")
        // A finger's sway keeps the menu; moving away picks the item up.
        hold.moved(to: NSPoint(x: start.point.x - 2, y: start.point.y - 6))
        #expect(MenuPanel.current === panel && hold.carry == nil, "\(item.label): still held")
        hold.moved(to: NSPoint(x: start.point.x - 4, y: start.point.y - 44))
        #expect(MenuPanel.current == nil && hold.carry != nil, "\(item.label): moving away picks it up")
        let carried = view is FavoriteTile ? view.alphaValue == CarriedCopy.faint : list.isDragging
        #expect(carried, "\(item.label): it drags")
        let finger = hold.carry
        hold.cancelled()
        #expect(TouchHold.current == nil && !list.isDragging && finger?.isAttached == false, "\(item.label): put down")
        let after = try item.now()
        #expect(after.pages == before.pages && after.place == before.place, "\(item.label): called off, nothing changed")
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

    /// The item's move to `place` run from its own menu; false when its menu has no item that goes there.
    private func moveByMenu(_ item: Item, _ page: TabManager.RowPage, to place: TabManager.ItemPlace, folder: UUID?) throws -> Bool {
        guard let from = item.manager.place(of: page) else { return false }
        let menu = item.menu(page)
        var entry: NSMenuItem?
        if place == .folder {
            let name = folder.flatMap(Library.shared.folder)?.name
            entry = menu.items.first { $0.title == "Add to Folder" }?.submenu?.items.first { $0.title == name }
        } else {
            let wanted = names(of: .move(place), in: from)
            entry = menu.items.first { wanted.contains($0.title) && $0.action != nil }
        }
        guard let entry else { return false }
        NSApp.sendAction(try #require(entry.action), to: entry.target, from: entry)
        return true
    }

    /// Carries the item whole by a real drag, pressed on its last page's part, into the gap before a favorite's tile
    /// or the gap under a tab's row, and lets go.
    private func drag(_ item: Item, beforeFavorite favorite: UUID? = nil, under tab: UUID? = nil) throws {
        item.show()
        let finger = try item.carry(from: try item.point(on: try item.page(item.addresses[item.count - 1])))
        if let favorite {
            let grid = item.controller.sidebar.favorites
            let tile = try #require(grid.tile(for: favorite), "\(item.label): the favorite's tile")
            let gap = tile.convert(NSPoint(x: 1, y: tile.bounds.midY), to: nil)
            finger.move(to: gap)
            #expect(grid.isDropTarget && grid.splitTarget == nil && grid.dropIndex == 0, "\(item.label): the bar before the tile")
            finger.release(at: gap)
        } else if let tab {
            let row = try #require(item.controller.sidebar.list.tabRow(tab), "\(item.label): the tab's row")
            let gap = row.convert(NSPoint(x: row.bounds.midX, y: row.isFlipped ? row.bounds.maxY - 1 : 1), to: nil)
            finger.move(to: gap)
            #expect(item.controller.sidebar.list.lineScreenRect != nil, "\(item.label): the line under the tab")
            finger.release(at: gap)
        }
    }

    /// To every other place and back, its pages whole and in order each way, each move one ⌘Z: one place by a real
    /// drag (a tab's into the favorites, a kept one's down among the tabs), the others by the item's own menu, and
    /// where its menu has no item for a place, by the move the menu and the drops share.
    private func move(_ item: Item) throws {
        let folder = try #require(Library.shared.addFolder(named: "Shelf", with: [], in: item.space)).id
        let anchorTab = try item.tab("anchor")
        let anchorFavorite = Library.shared.addFavorite(url: item.base.address("anchor", 1), title: "anchor", in: Library.shared.profileID(ofSpace: item.space))
        let home = try item.now()
        let homeFolder = item.sitting.place == .folder ? Library.shared.folderID(containing: item.pages[0].id) : nil
        let dragged: TabManager.ItemPlace = item.sitting.place == .tabs ? .favorites : .tabs
        for place in TabManager.ItemPlace.allCases where place != item.sitting.place {
            try item.undoing("a move to \(place)") {
                let page = try item.page(item.addresses[0])
                if place == dragged {
                    try drag(item, beforeFavorite: place == .favorites ? anchorFavorite.id : nil, under: place == .tabs ? anchorTab.id : nil)
                } else if try !moveByMenu(item, page, to: place, folder: place == .folder ? folder : nil) {
                    #expect(!item.manager.abilities(of: page).contains(.move(place)), "\(item.label) → \(place): its menu has an item for what it can do")
                    item.controller.move(page, to: place, folder: place == .folder ? folder : nil)
                }
                let there = try item.now()
                #expect(there.pages == item.addresses, "\(item.label) → \(place): every page, in order")
                #expect(TabManager.ItemPlace(there.place) == place, "\(item.label) → \(place): it's there")
                if place == dragged {
                    // Where it was let go: before the favorite, or right under the tab.
                    let order = place == .favorites
                        ? Library.shared.favorites(in: Library.shared.profileID(ofSpace: item.space)).map(\.url)
                        : item.manager.tabs(in: item.space).filter { $0.bookmarkID == nil }.compactMap(\.url)
                    let anchor = place == .favorites ? anchorFavorite.url : try #require(anchorTab.url)
                    let at = try #require(order.firstIndex(of: anchor)), first = order.firstIndex(of: item.addresses[0])
                    #expect(first == (place == .favorites ? at - item.count : at + 1), "\(item.label) → \(place): where it was let go")
                }
                let back = try item.page(item.addresses[0])
                if try !moveByMenu(item, back, to: item.sitting.place, folder: homeFolder) {
                    item.controller.move(back, to: item.sitting.place, folder: homeFolder)
                }
            } then: {
                let back = try item.now()
                #expect(back.pages == item.addresses && back.place == home.place, "\(item.label) → \(place) → back")
            }
        }
        // Let go at a spot, as a drop is: the same move, and it lands there. Its own place too: that's a reorder.
        for place in TabManager.ItemPlace.allCases {
            _ = try item.base.make(1, at: place == .folder ? .pinned : PageItemTests.Place(rawValue: "\(place)")!, named: "o\(place)", in: item.controller, item.space)
            try item.undoing("a drop in \(place)") {
                item.controller.move(try item.page(item.addresses[0]), to: place, folder: place == .folder ? folder : nil,
                                     at: TabManager.ItemLanding(space: item.space, index: 0))
            } then: {
                let there = try item.now()
                #expect(there.pages == item.addresses && TabManager.ItemPlace(there.place) == place, "\(item.label) let go in \(place): whole, and there")
                #expect(Set(first(item.count, in: place, item)) == Set(item.addresses), "\(item.label) let go in \(place): at the spot")
            }
        }
    }

    /// The first pages of a place, in its order.
    private func first(_ count: Int, in place: TabManager.ItemPlace, _ item: Item) -> [URL] {
        switch place {
        case .tabs: Array(item.manager.tabs(in: item.space).filter { $0.bookmarkID == nil }.compactMap(\.url).prefix(count))
        case .pinned, .folder: Array(Library.shared.bookmarks(in: item.space).map(\.url).prefix(count))
        case .favorites: Array(Library.shared.favorites(in: Library.shared.profileID(ofSpace: item.space)).map(\.url).prefix(count))
        }
    }

    /// One page out of its split or group, every way: from its menu it stays where it's kept, on its own; ⌥-dragged
    /// by its part of the row or tile, or dragged by its pane's strip, it goes where it's let go, alone in a gap or
    /// into the item whose middle it's dropped on. The rest close up and stay together where they are (of two, the
    /// split ends), and each is one ⌘Z.
    private func pullOut(_ item: Item) throws {
        let last = item.pages[item.count - 1], address = item.addresses[item.count - 1]
        guard item.count > 1 else {
            #expect(!item.manager.abilities(of: last).contains(.separate) && !item.manager.abilities(of: last).contains(.leaveSplit))
            #expect(!item.controller.canPullOut(last), "\(item.label): nothing to pull it out of")
            return
        }
        let place = try item.now().place
        func restStays(_ how: String) throws {
            let rest = try item.now()
            #expect(rest.pages == Array(item.addresses.dropLast()) && rest.place == place, "\(item.label), \(how): the rest stay together where they were")
        }
        try item.undoing("pulling a page out") {
            try item.run(item.count > 2 ? "Remove from Split View" : "Separate Tabs", in: item.menu(last))
        } then: {
            try restStays("from the menu")
            let out = try #require(item.base.item(of: try item.page(address), in: item.controller, item.space))
            #expect(out.pages == [address] && out.place == place, "\(item.label): the page is on its own, where it was")
        }

        // ⌥-dragged by its part into the gap under a tab: a tab of its own there.
        let other = try item.tab("o")
        let otherURL = try #require(other.url)
        func otherRow() throws -> NSView { try #require(item.controller.sidebar.list.tabRow(other.id), "\(item.label): the other tab's row") }
        item.show()
        var finger = try item.carry(from: try item.point(on: last), option: true)
        var row = try otherRow()
        finger.move(to: row.convert(NSPoint(x: row.bounds.midX, y: row.isFlipped ? row.bounds.maxY - 1 : 1), to: nil))
        #expect(item.controller.sidebar.list.lineScreenRect != nil, "\(item.label): the line shows the gap")
        try item.undoing("pulling a page out by its part") {
            finger.release(at: row.convert(NSPoint(x: row.bounds.midX, y: row.isFlipped ? row.bounds.maxY - 1 : 1), to: nil))
        } then: {
            try restStays("by its part")
            let out = try #require(item.base.item(of: try item.page(address), in: item.controller, item.space))
            #expect(out.pages == [address] && out.place == .tabs, "\(item.label): the page is a tab on its own")
            let tabs = item.manager.tabs(in: item.space).filter { $0.bookmarkID == nil }.compactMap(\.url)
            #expect(tabs.firstIndex(of: address) == tabs.firstIndex(of: otherURL).map { $0 + 1 }, "\(item.label): in the gap it was let go in")
        }

        // ⌥-dragged onto the tab's middle: it joins it.
        item.show()
        finger = try item.carry(from: try item.point(on: last), option: true)
        row = try otherRow()
        let middle = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        finger.move(to: middle)
        #expect((row as? TabRowView)?.splitDropSide != nil && item.controller.sidebar.list.lineScreenRect == nil, "\(item.label): the tab's row lights a half")
        try item.undoing("pulling a page onto another") {
            finger.release(at: middle)
        } then: {
            try restStays("onto another's middle")
            let joined = try #require(item.base.item(of: .tab(other.id), in: item.controller, item.space))
            #expect(Set(joined.pages) == [otherURL, address] && joined.place == .tabs, "\(item.label): the page joins the tab")
        }

        // Without ⌥ the same press carries the item whole, and Esc puts it down unchanged.
        item.show()
        finger = try item.carry(from: try item.point(on: last))
        finger.cancel()
        let whole = try item.now()
        #expect(whole.pages == item.addresses && whole.place == place, "\(item.label): a plain drag carries it whole")

        // By its pane's strip, on screen: a tab at the top of the list.
        _ = try select(item)
        let pane = try #require(item.manager.liveTab(of: last), "\(item.label): on screen")
        #expect(item.controller.canMovePane(pane, toListOf: item.controller), "\(item.label): its pane can be dragged out")
        try item.undoing("pulling a pane out", tabs: false) {
            item.controller.movePaneToList(pane, of: item.controller, at: (.tabs, 0, nil))
        } then: {
            try restStays("by its pane")
            let out = try #require(item.base.item(of: try item.page(address), in: item.controller, item.space))
            #expect(out.pages == [address] && out.place == .tabs, "\(item.label): the pane's page is a tab on its own")
        }
    }

    /// Let go outside every window, the item opens in a new window there: carried whole by its row or tile, one page
    /// ⌥-dragged by its part, and one page dragged by its pane's strip. A tab moves there; a kept item stays kept
    /// where it is, its open pages go along and the rest open there. One ⌘Z in the new window puts everything back.
    private func dragOut(_ item: Item) throws {
        // A tab that stays, so the window never empties.
        _ = try item.tab("stays")
        let place = try item.now().place
        let window = try #require(item.controller.window)
        let last = item.pages[item.count - 1]

        func out(_ how: String, alone: Bool, _ letGo: (NSPoint) throws -> Void) throws {
            let label = "\(item.label), \(how)"
            item.show()
            let screen = try #require(window.screen ?? NSScreen.main).visibleFrame
            let taken = NSApp.orderedWindows.filter(\.isVisible).map(\.frame) + [window.frame]
            let spots = stride(from: screen.maxX - 40, to: screen.minX, by: -80).flatMap { x in [screen.midY, screen.maxY - 40, screen.minY + 40].map { NSPoint(x: x, y: $0) } }
            let away = try #require(spots.first { spot in !taken.contains { $0.contains(spot) } }, "a free place on screen, clear of \(taken)")
            let shown = alone ? [item.addresses[item.count - 1]] : item.addresses
            let library = Library.shared.snapshot, tabs = item.manager.tabs(in: item.space).map(\.id)
            let live = item.pages.map { item.manager.liveTab(of: $0) }
            let splits = live.map { $0.flatMap(item.manager.split(for:)) }
            let front = item.manager.selectedTab
            let windows = Set(WindowManager.shared.controllers.map(ObjectIdentifier.init))
            try letGo(away)
            let made = WindowManager.shared.controllers.filter { !windows.contains(ObjectIdentifier($0)) }
            defer { made.forEach { $0.window?.close() } }
            let target = try #require(made.first, "\(label): a new window")
            #expect(made.count == 1, "\(label): one new window")
            let there = target.tabManager
            let onScreen = there.selectedTab.map(there.panes(of:)) ?? []
            #expect(Set(onScreen.compactMap(\.url)) == Set(shown) && onScreen.count == shown.count, "\(label): the new window shows \(shown.count), side by side")
            #expect(!item.controller.sidebarUndo.canUndo, "\(label): nothing to undo in the window it left")
            let gone = alone ? [last] : item.pages
            if item.isKept {
                let whole = try item.now()
                #expect(whole.pages == item.addresses && whole.place == place && Library.shared.snapshot == library, "\(label): still kept, where it was")
                #expect(onScreen.compactMap(\.bookmarkID).count == shown.count, "\(label): the kept pages themselves")
                #expect(item.manager.tabs(in: item.space).map(\.id) == tabs, "\(label): no tab moved")
                for (page, tab) in zip(item.pages, live) where gone.contains(page) {
                    #expect(item.manager.liveTab(of: page) == nil, "\(label): open in one window")
                    if let tab { #expect(there.liveTab(of: page) === tab, "\(label): its open page went along") }
                }
            } else {
                #expect(!item.manager.allTabs.contains { tab in shown.contains { $0 == tab.url } }, "\(label): it left this window")
                #expect(onScreen.allSatisfy { $0.bookmarkID == nil } && there.tabs(in: item.space).count == shown.count, "\(label): tabs there")
                if alone {
                    let rest = try item.now()
                    #expect(rest.pages == Array(item.addresses.dropLast()) && rest.place == place, "\(label): the rest stay together where they were")
                }
            }

            target.sidebarUndo.undo()
            let back = try item.now()
            #expect(back.pages == item.addresses && back.place == place, "\(label): ⌘Z puts the item back")
            #expect(Library.shared.snapshot == library, "\(label): ⌘Z leaves the library as it was")
            #expect(item.manager.tabs(in: item.space).map(\.id) == tabs, "\(label): ⌘Z puts the tabs back")
            for (page, tab) in zip(item.pages, live) { #expect(item.manager.liveTab(of: page) === tab, "\(label): ⌘Z gives each open page back, and closes what opened") }
            #expect(live.map { $0.flatMap(item.manager.split(for:)) } == splits, "\(label): ⌘Z puts them side by side again")
            if item.isKept { #expect(item.manager.selectedTab === front, "\(label): ⌘Z shows what was on screen") }
            #expect(there.allTabs.isEmpty && !target.sidebarUndo.canUndo, "\(label): one ⌘Z, and the new window has nothing left")
        }

        func ways() throws {
            try out("carried whole", alone: false) { away in
                let finger = try item.carry(from: try item.point(on: last))
                finger.release(at: window.convertPoint(fromScreen: away))
            }
            guard item.count > 1 else { return }
            try out("one page by its part", alone: true) { away in
                let finger = try item.carry(from: try item.point(on: last), option: true)
                finger.release(at: window.convertPoint(fromScreen: away))
            }
        }
        // As made: a kept item isn't open yet.
        try ways()
        // On screen.
        _ = try select(item)
        try ways()
        guard item.count > 1 else { return }
        let pane = try #require(item.manager.liveTab(of: last), "\(item.label): on screen")
        #expect(item.controller.canMovePaneOut(pane), "\(item.label): its pane can be dragged out")
        try out("one page by its pane's strip", alone: true) { away in item.controller.movePaneToNewWindow(pane, at: away) }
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
            let open = item.pages.filter { item.manager.liveTab(of: $0) != nil }
            try item.run(open.count == 1 ? "Unload Page" : "Unload \(open.count) Pages", in: item.menu(page))
            #expect(open.allSatisfy { item.manager.liveTab(of: $0) == nil })
            #expect(item.manager.bookmarkTab(for: mark.id) == nil, "\(item.label): unloaded")
            #expect(Library.shared.bookmark(mark.id) != nil, "\(item.label): still kept")
        }
    }

    /// Removing a favorite closes its pages. Unpinning returns the pages to the tab list.
    private func remove(_ item: Item) throws {
        let page = item.pages[0]
        guard item.isKept else {
            #expect(!item.manager.abilities(of: page).contains(.remove), "\(item.label): a tab only closes")
            return
        }
        _ = try select(item)
        let open = item.pages.filter { item.manager.liveTab(of: $0) != nil }
        #expect(!open.isEmpty, "\(item.label): open")
        let menu = item.menu(page)
        let title = try #require(names(of: .remove, in: item.sitting.place).first { title in menu.items.contains { $0.title == title } }, "\(item.label): Remove")
        func isRegularTab(_ url: URL) -> Bool {
            if case .tab? = item.base.find(url, in: item.controller, item.space) { return true }
            return false
        }
        try item.undoing("removing it", tabs: false) {
            try item.run(title, in: menu)
        } then: {
            if item.sitting.place == .favorites {
                #expect(item.addresses.allSatisfy { item.base.find($0, in: item.controller, item.space) == nil }, "\(item.label): every page is gone")
            } else {
                #expect(item.addresses.allSatisfy { isRegularTab($0) }, "\(item.label): every page comes back as a tab")
            }
            #expect(open.allSatisfy { item.manager.liveTab(of: $0) == nil }, "\(item.label): its open pages closed or became tabs")
        }
        let back = try item.now()
        #expect(back.pages == item.addresses && TabManager.ItemPlace(back.place) == item.sitting.place, "\(item.label): ⌘Z puts it back")
        #expect(open.allSatisfy { item.manager.liveTab(of: $0) != nil }, "\(item.label): ⌘Z opens its pages again")
        // ⇧⌘Z takes it out again, and ⌘Z brings it back once more.
        let undo = item.controller.sidebarUndo
        undo.redo()
        if item.sitting.place == .favorites {
            #expect(item.addresses.allSatisfy { item.base.find($0, in: item.controller, item.space) == nil }, "\(item.label): ⇧⌘Z removes it again")
        } else {
            #expect(item.addresses.allSatisfy { isRegularTab($0) }, "\(item.label): ⇧⌘Z turns it into tabs again")
        }
        undo.undo()
        #expect(try item.now().pages == item.addresses && open.allSatisfy { item.manager.liveTab(of: $0) != nil }, "\(item.label): and ⌘Z brings it back, open")
    }

    // MARK: Side by side

    /// Open in Split View, both ways round. A page alone comes beside the one you're on: two tabs split; a tab and a
    /// kept page are only shown together, and nothing kept changes; a tab brought to a kept split joins it, kept
    /// there, and four take no more. A split is never brought.
    private func openInSplit(_ item: Item) throws {
        let other = try item.tab("c")
        let name = "Open in Split View"
        // The item beside the tab you're on.
        item.manager.select(other)
        #expect(titles(item.menu(item.pages[0])).contains(name) == (item.count == 1), "\(item.label): only a page alone comes beside the tab")
        if item.count == 1 {
            try item.undoing(name) {
                try item.run(name, in: item.menu(item.pages[0]))
            } then: {
                let live = try #require(item.manager.liveTab(of: item.pages[0]), "\(item.label): open")
                #expect(item.manager.split(for: other)?.ids == [other.id, live.id], "\(item.label): on the tab's right")
                #expect(other.bookmarkID == nil && (live.bookmarkID != nil) == item.isKept, "\(item.label): each stays what it was")
                let now = try item.now()
                #expect(TabManager.ItemPlace(now.place) == item.sitting.place && Library.shared.pinnedSplit(containing: item.pages[0].id) == nil, "\(item.label): nothing kept changes")
            }
        }
        // The tab beside the item you're on.
        let page = try select(item)
        let full = item.isKept && item.count == TileShape.maxPanes
        #expect(titles(item.menu(.tab(other.id))).contains(name) == !full, "\(item.label): a tab comes beside it")
        guard !full else { return }
        let place = try item.now().place
        try item.undoing(name) {
            try item.run(name, in: item.menu(.tab(other.id)))
        } then: {
            let now = try item.now()
            #expect(now.place == place, "\(item.label): it stays where it's kept")
            if item.isKept, item.count > 1 {
                #expect(Set(now.pages) == Set(item.addresses + [other.url].compactMap { $0 }) && other.bookmarkID != nil, "\(item.label): the tab joins the kept split")
                #expect(item.manager.split(for: page)?.count == item.count + 1, "\(item.label): and shows with it")
            } else {
                #expect(item.manager.split(for: page)?.ids == [page.id, other.id], "\(item.label): the two side by side")
                #expect(other.bookmarkID == nil && Library.shared.pinnedSplit(containing: item.pages[0].id) == nil, "\(item.label): nothing kept changes")
            }
        }
    }

    /// New Split View (⌃⇧=) on the item: beside a page alone the new page is shown, a tab; in a split it joins, kept
    /// where the split is; a kept split of four takes no more, a split of tabs at four ends for the new pair.
    private func newSplit(_ item: Item) throws {
        let page = try select(item)
        let key = NSMenuItem(title: "", action: #selector(BrowserWindowController.newSplitView(_:)), keyEquivalent: "")
        let full = item.isKept && item.count == TileShape.maxPanes
        #expect(item.controller.validateMenuItem(key) == !full, "\(item.label): New Split View")
        guard !full else { return }
        let address = item.base.address("new", 0), root = item.controller.root
        // Closed again, the empty pane leaves the item as it was.
        let tiles = root.tiles, library = Library.shared.snapshot, open = item.manager.allTabs.map(\.id)
        item.controller.newSplitView(nil)
        let widened = root.tiles
        #expect(root.emptyPane != nil && widened != nil && widened != tiles, "\(item.label): an empty pane opens")
        item.controller.commandBar.debugEscape()
        #expect(root.emptyPane == nil && root.tiles == tiles, "\(item.label): and goes")
        #expect(Library.shared.snapshot == library && item.manager.allTabs.map(\.id) == open, "\(item.label): with nothing changed")
        try item.undoing("New Split View", tabs: false) {
            item.controller.newSplitView(nil)
            #expect(item.controller.commandBar.isVisible && item.controller.commandBar.mode == .split, "\(item.label): the bar opens")
            item.controller.commandBar.debugType(address.absoluteString)
            item.controller.commandBar.debugEnter()
        } then: {
            let shown = try #require(item.manager.split(for: page), "\(item.label): side by side")
            let added = try #require(item.manager.selectedTab)
            #expect(added.url == address && shown.contains(added.id), "\(item.label): the new page is in it")
            #expect(root.tiles == widened && root.emptyPane == nil, "\(item.label): in the empty pane's place")
            let now = try item.now()
            switch item.count {
            case 1:
                #expect(shown.ids == [page.id, added.id] && added.bookmarkID == nil, "\(item.label): shown on the right, a tab")
                #expect(Library.shared.pinnedSplit(containing: item.pages[0].id) == nil, "\(item.label): nothing kept changes")
            case TileShape.maxPanes:
                #expect(shown.ids == [page.id, added.id], "\(item.label): four end for the new pair")
            default:
                #expect(shown.count == item.count + 1 && (added.bookmarkID != nil) == item.isKept, "\(item.label): it joins")
                #expect(Set(now.pages) == Set(item.addresses + [address]) && TabManager.ItemPlace(now.place) == item.sitting.place, "\(item.label): kept where the split is")
            }
        }
    }

    /// Next and Previous Tab in Pane: the pane steps through the pages kept where its own is; the page that leaves is
    /// on its own there, and the rest of the split stays.
    private func paneStep(_ item: Item) throws {
        let next = NSMenuItem(title: "", action: #selector(BrowserWindowController.showNextTabInPane(_:)), keyEquivalent: "")
        // Two more pages kept beside it, each alone.
        let place = try item.now().place
        let more = try ["n", "m"].map { try item.base.make(1, at: place == .folder ? .pinned : place, named: $0, in: item.controller, item.space)[0] }
        if item.sitting.place == .folder {
            let folder = try #require(Library.shared.folderID(containing: item.pages[0].id))
            for page in more { Library.shared.setFolder(of: page.id, to: folder) }
        }
        if item.sitting == .pinnedTile { Library.shared.showAsTile(true, more.map(\.id)) }
        item.show()
        _ = try select(item)
        guard item.count > 1 else {
            #expect(!item.controller.validateMenuItem(next), "\(item.label): no pane to step")
            return
        }
        item.manager.select(try #require(item.manager.liveTab(of: item.pages[item.count - 1])))
        #expect(item.controller.validateMenuItem(next), "\(item.label): Next Tab in Pane")
        let rest = Array(item.addresses.dropLast()), last = item.addresses[item.count - 1]
        let coming = [item.base.address("n", 0), item.base.address("m", 0)]
        func check(_ url: URL, _ what: String) throws {
            let now = try item.now()
            #expect(now.pages == rest + [url] && now.place == place, "\(item.label) \(what): \(now.pages.map(\.lastPathComponent)) at \(now.place)")
            let front = try #require(item.manager.selectedTab)
            #expect(front.url == url && item.manager.split(for: front)?.count == item.count, "\(item.label) \(what): shown in the pane")
        }
        try item.undoing("a step") {
            item.controller.stepPane(by: 1)
        } then: {
            try check(coming[0], "next")
            let out = try #require(item.base.item(of: try item.page(last), in: item.controller, item.space))
            #expect(out.pages == [last] && out.place == place, "\(item.label): the page that left is on its own, where it was kept")
        }
        item.manager.select(try #require(item.manager.liveTab(of: item.pages[item.count - 1])))
        // On down the list, then back up it to the page it began with.
        for (step, url) in [(1, coming[0]), (1, coming[1]), (-1, coming[0]), (-1, last)] {
            item.grouped { item.controller.stepPane(by: step) }
            try check(url, "by \(step)")
        }
    }

    /// A tab let go on the page area beside the item. Beside a page alone: two tabs split, a tab and a kept page are
    /// only shown together. On a split: it joins, kept where the split is, or takes a page's place, which stays kept
    /// there on its own.
    private func pageDrop(_ item: Item) throws {
        let other = try item.tab("c")
        let page = try select(item)
        let place = try item.now().place
        guard item.count > 1 else {
            let card = item.controller.root.card
            item.controller.window?.contentView?.layoutSubtreeIfNeeded()
            try item.undoing("a drop on the page") {
                item.controller.listDragOverPage(at: card.convert(NSPoint(x: card.bounds.maxX - 40, y: card.bounds.midY), to: nil), item: .tab(other.id))
                #expect(item.controller.listDropOnPage(.tab(other.id)), "\(item.label): the page takes it")
            } then: {
                #expect(item.manager.split(for: page)?.ids == [page.id, other.id], "\(item.label): on the right")
                #expect(other.bookmarkID == nil && Library.shared.pinnedSplit(containing: item.pages[0].id) == nil, "\(item.label): nothing kept changes")
            }
            return
        }
        let shown = try #require(item.manager.split(for: page))
        #expect(shown.count == item.count, "\(item.label): on screen whole")
        if let kind = TileShape.joining(shown.shape.regions, onRight: true) {
            try item.undoing("a drop beside its pages") {
                item.controller.dropOnMiddle(.tab(other.id), onto: .tab(page.id), at: .area(kind))
            } then: {
                let now = try item.now()
                #expect(Set(now.pages) == Set(item.addresses + [other.url].compactMap { $0 }) && now.place == place, "\(item.label): it joins, kept there")
                #expect(item.manager.split(for: page)?.count == item.count + 1)
            }
        } else {
            #expect(item.count == TileShape.maxPanes, "\(item.label): only four are full")
        }
        let last = item.addresses[item.count - 1]
        try item.undoing("a drop on a page's middle") {
            item.controller.dropOnMiddle(.tab(other.id), onto: .tab(page.id), at: .area(.replace(item.count - 1)))
        } then: {
            let now = try item.now()
            #expect(now.pages == item.addresses.dropLast() + [other.url].compactMap { $0 } && now.place == place, "\(item.label): it takes the page's place")
            let out = try #require(item.base.item(of: try item.page(last), in: item.controller, item.space))
            #expect(out.pages == [last] && out.place == place, "\(item.label): that page is on its own, where it was")
        }
    }

    /// Suspend Page is there wherever the page can sleep: loaded, with another tab to go to. A tab and a kept page
    /// alike; a kept page also unloads.
    private func suspend(_ item: Item) throws {
        let other = try item.tab("c")
        let page = try select(item)
        page.ensureWebView()
        let key = NSMenuItem(title: "", action: #selector(BrowserWindowController.suspendPage(_:)), keyEquivalent: "")
        #expect(item.manager.abilities(of: item.pages[0]).contains(.suspend), "\(item.label): it can sleep")
        #expect(titles(item.menu(item.pages[0])).contains("Suspend Page") && item.controller.validateMenuItem(key), "\(item.label): in its menu and the menu bar")
        // Out of sight it still can; not loaded, there's nothing to put to sleep.
        item.manager.select(other)
        #expect(titles(item.menu(item.pages[0])).contains("Suspend Page"), "\(item.label): out of sight")
        for page in item.pages.dropFirst() where item.manager.liveTab(of: page)?.isLoaded != true {
            #expect(!titles(item.menu(page)).contains("Suspend Page"), "\(item.label): a page not loaded has none")
        }
    }

    /// What ⌘T comes to, and what's left once its bar is closed.
    private func barState(_ item: Item) -> [String] {
        let bar = item.controller.commandBar
        return ["front \(item.manager.selectedTab?.id.uuidString ?? "none")", "tabs \(item.manager.tabs(in: item.space).map(\.id))",
                "bar \(bar.isVisible) \(bar.mode)", "typed \(bar.debugState["typed"] ?? "") field \(bar.debugState["field"] ?? "")",
                "focus \(item.controller.window?.firstResponder.map { ObjectIdentifier($0).debugDescription } ?? "none")",
                "loaded \(Library.shared.bookmarks(in: item.space).filter { item.manager.bookmarkTab(for: $0.id) != nil }.count)"]
    }

    /// A kept new tab (pinned, in a folder, a tile or a favorite) opened is New Tab, exactly as ⌘T: the same page in
    /// front, the same bar with the same focus, and nothing loaded. A tab isn't kept: ⌘T is its own way.
    private func newTab(_ item: Item) throws {
        guard item.count == 1 else { return }
        item.manager.select(try item.tab("front"))
        let mark: Bookmark
        switch item.sitting.place {
        case .tabs: return
        case .pinned, .folder:
            mark = try #require(Library.shared.addBookmark(url: Bookmark.emptyTab, title: "New Tab", to: item.space))
            if let folder = Library.shared.folderID(containing: item.pages[0].id) { Library.shared.setFolder(of: mark.id, to: folder) }
            if item.sitting == .pinnedTile { Library.shared.showAsTile(true, [mark.id]) }
        case .favorites:
            mark = Library.shared.addFavorite(url: Bookmark.emptyTab, title: "New Tab", in: Library.shared.profileID(ofSpace: item.space))
        }
        item.show()
        #expect(item.manager.isNewTab(mark), "\(item.label): a kept new tab")
        item.controller.newTab(nil)
        let wanted = barState(item)
        #expect(item.controller.commandBar.isVisible && item.controller.commandBar.mode == .newTab, "\(item.label): ⌘T opens the new tab bar")
        item.controller.commandBar.dismiss()
        let closed = barState(item)
        // By its row or tile, by ⌘1–⌘9's path, and from the command bar.
        let ways: [(String, () -> Void)] = [
            ("its row", { item.controller.listOpenBookmark(mark) }),
            ("its tile", { item.controller.sidebar.favorites.onOpen?(mark) }),
            ("a key or the command bar", { item.controller.openKept(mark) }),
        ]
        for (way, open) in ways {
            open()
            #expect(barState(item) == wanted, "\(item.label) by \(way): as ⌘T leaves it")
            #expect(item.manager.bookmarkTab(for: mark.id) == nil, "\(item.label) by \(way): nothing loaded")
            item.controller.commandBar.dismiss()
            #expect(barState(item) == closed, "\(item.label) by \(way): closed, as ⌘T's bar closes")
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

    /// The menu bar's item for an action, as the app builds its menus.
    private func barItem(_ action: Selector, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.action == action { return item }
            if let found = item.submenu.flatMap({ barItem(action, in: $0) }) { return found }
        }
        return nil
    }

    /// The keys, through the menu bar's own items: ⌃⌘\ separates its pages where they're kept; Add to Favorites
    /// takes it there whole; ⌘D is named as its menu names the move and moves it whole, a tab's into Pinned, a kept
    /// one's back to the tabs.
    private func keys(_ item: Item) throws {
        let bar = MainMenu.build()
        let controller = item.controller
        func press(_ entry: NSMenuItem) throws { _ = controller.perform(try #require(entry.action), with: entry) }
        let place = try item.now().place

        _ = try select(item)
        let separate = try #require(barItem(#selector(BrowserWindowController.closeSplitView(_:)), in: bar))
        #expect(separate.keyEquivalent == "\\" && separate.keyEquivalentModifierMask == [.control, .command])
        #expect(controller.validateMenuItem(separate) == (item.count > 1), "\(item.label): ⌃⌘\\")
        if item.count > 1 {
            try item.undoing("Separate Tabs") {
                try press(separate)
            } then: {
                for url in item.addresses {
                    let own = try #require(item.base.item(of: try item.page(url), in: controller, item.space))
                    #expect(own.pages == [url] && own.place == place, "\(item.label): ⌃⌘\\ leaves each page on its own, where it was")
                }
            }
        }

        _ = try select(item)
        let favorite = try #require(barItem(#selector(BrowserWindowController.addToFavorites(_:)), in: bar))
        #expect(controller.validateMenuItem(favorite) == (item.sitting.place != .favorites), "\(item.label): Add to Favorites")
        if item.sitting.place != .favorites {
            try item.undoing("Add to Favorites") {
                try press(favorite)
            } then: {
                let moved = try item.now()
                #expect(moved.pages == item.addresses && moved.place == .favorites, "\(item.label): Add to Favorites takes it whole")
            }
        }

        _ = try select(item)
        let pin = try #require(barItem(#selector(BrowserWindowController.toggleBookmark(_:)), in: bar))
        #expect(pin.keyEquivalent == "d" && pin.keyEquivalentModifierMask == [.command])
        #expect(controller.validateMenuItem(pin), "\(item.label): ⌘D is on")
        #expect(titles(item.menu(try item.page(item.addresses[0]))).contains(pin.title), "\(item.label): ⌘D is named \(pin.title), as its menu names it")
        try item.grouped { try press(pin) }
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
