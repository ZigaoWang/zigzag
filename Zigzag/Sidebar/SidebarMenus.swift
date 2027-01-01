import AppKit

/// Right-click menus for sidebar rows and spaces, built as AppKit menus and shown as Zigzag's own (`MenuPanel`).
enum SidebarMenus {
    /// Menu items that run a closure. The handler object rides along as the item's represented object, with the
    /// item's symbol for its drawn row.
    final class Handler: NSObject, MenuItemStyle {
        let run: () -> Void
        let symbol: String?
        let isDestructive: Bool
        init(symbol: String? = nil, destructive: Bool = false, _ run: @escaping () -> Void) {
            self.symbol = symbol; self.isDestructive = destructive; self.run = run
        }
        @objc func runAction(_ sender: Any?) { run() }
    }

    /// One symbol per action, the same in every sidebar menu and matching the command bar and the + menu.
    enum Symbol {
        static let newTab = "plus", newFolder = "folder.badge.plus", newSpace = "plus.square", edit = "pencil"
        static let defaultColors = "arrow.counterclockwise", largeNames = "textformat.size"
        static let collapse = "rectangle.compress.vertical", expand = "rectangle.expand.vertical"
        static let showPins = "eye", hidePins = "eye.slash"
        static let reload = "arrow.clockwise", suspend = "moon.zzz", duplicate = "plus.square.on.square", copyLink = "link"
        static let mute = "speaker.slash", unmute = "speaker.wave.2", play = "play", pause = "pause"
        static let pin = "star", unpin = "star.slash", favorite = "heart", toTabs = "arrow.down.square", bookmark = "bookmark"
        static let group = "rectangle.stack.badge.plus", ungroup = "rectangle.stack.badge.minus"
        static let split = "rectangle.split.2x1", separateSplit = "rectangle.split.2x1.slash", leaveSplit = "rectangle.badge.minus"
        static let moveTo = "arrow.right.square", newWindow = "macwindow.badge.plus", mini = "macwindow"
        static let outOfFolder = "arrow.turn.up.left", removeFromFolder = "folder.badge.minus", openAll = "plus.rectangle.on.rectangle"
        static let back = "arrow.uturn.backward", setCurrent = "checkmark.circle", separate = "rectangle.portrait.and.arrow.right"
        // The outline face: macOS draws face.smiling filled in dark mode.
        static let changeIcon = "face.dashed", folder = "folder", showTab = "arrow.forward.square"
        static let pageTitle = "textformat"
        static let close = "xmark", closeSplit = "xmark.rectangle", closeBelow = "arrow.down.to.line", closeOthers = "xmark.circle"
        static let remove = "trash", showAsTile = "square.grid.2x2", showAsRow = "list.bullet", sort = "arrow.up.arrow.down"
    }

    /// The spaces to move something to, as a submenu's items: under their profiles' names once there's more than
    /// one profile, since moving to another profile's space is a bigger step.
    static func addSpaces(to menu: NSMenu, excluding current: UUID?, _ move: @escaping (SpaceInfo) -> Void) {
        let groups = Library.shared.spaceGroups(excluding: current)
        for group in groups {
            if Library.shared.hasManyOfYourProfiles { menu.addItem(.sectionHeader(title: group.profile.displayName)) }
            for space in group.spaces {
                let item = Item(space.name, symbol: space.icon.flatMap { IconChoice.isSymbol($0) ? $0 : nil }) { move(space) }
                if item.image == nil { item.image = space.icon.map { IconChoice.image($0, size: DropdownButton.iconSide) } ?? swatch(space.swatch) }
                menu.addItem(item)
            }
        }
    }

    static func Item(_ title: String, symbol: String? = nil, destructive: Bool = false, enabled: Bool = true, _ handler: @escaping () -> Void) -> NSMenuItem {
        let target = Handler(symbol: symbol, destructive: destructive, handler)
        let item = NSMenuItem(title: title, action: #selector(Handler.runAction(_:)), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        item.isEnabled = enabled
        if let symbol { item.image = Tokens.Symbol.image(symbol) }
        return item
    }

    /// Sections in order, a separator between those that have items.
    static func menu(_ sections: [[NSMenuItem]]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for section in sections where !section.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            section.forEach(menu.addItem)
        }
        return menu
    }

    static func Submenu(_ title: String, symbol: String? = nil, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let symbol {
            item.image = Tokens.Symbol.image(symbol)
            item.representedObject = Handler(symbol: symbol) {}
        }
        let sub = NSMenu(title: title)
        items.forEach(sub.addItem)
        item.submenu = sub
        return item
    }

    /// The menu bar's shortcut for `action`, as it is now, shown on the item.
    static func withShortcut(_ item: NSMenuItem, of action: Selector) -> NSMenuItem {
        guard let bar = Shortcuts.item(for: action), !bar.keyEquivalent.isEmpty else { return item }
        item.keyEquivalent = bar.keyEquivalent
        item.keyEquivalentModifierMask = bar.keyEquivalentModifierMask
        return item
    }

    /// The spaces to move to, as submenu items.
    static func spaceItems(excluding current: UUID?, _ move: @escaping (SpaceInfo) -> Void) -> [NSMenuItem] {
        let menu = NSMenu()
        addSpaces(to: menu, excluding: current, move)
        let items = menu.items
        menu.removeAllItems()
        return items
    }

    /// "Add to New Folder" while the space has no other folder; else "Add to Folder" with New Folder first.
    private static func folderItems(new newTitle: String, add addTitle: String, folders: [BookmarkFolder],
                                    new: @escaping () -> Void, into: @escaping (BookmarkFolder) -> Void) -> [NSMenuItem] {
        guard !folders.isEmpty else { return [Item(newTitle, symbol: Symbol.newFolder, new)] }
        let newFolder = Item(String(localized: "New Folder", comment: "Item in a space's context menu."), symbol: Symbol.newFolder, new)
        return [Submenu(addTitle, symbol: Symbol.newFolder, [newFolder, .separator()] + folders.map { folder in folderItem(folder) { into(folder) } })]
    }

    /// A folder in a list of folders, with the icon its row shows.
    private static func folderItem(_ folder: BookmarkFolder, _ handler: @escaping () -> Void) -> NSMenuItem {
        guard let icon = folder.icon else { return Item(folder.name, symbol: Symbol.folder, handler) }
        let item = Item(folder.name, handler)
        item.image = IconChoice.folder(icon, open: false, size: DropdownButton.iconSide)
        return item
    }

    static var separateSplitTitle: String {
        String(localized: "Separate Tabs", comment: "View menu item.")
    }

    static var removeFromSplitTitle: String {
        String(localized: "Remove from Split View", comment: "Item at the top of a tab's context menu in the sidebar, for one page of a split view of three or four: takes just this page out; the others stay side by side.")
    }

    static var showAsTileTitle: String {
        String(localized: "Show as Tile", comment: "Item in a pinned tab's context menu in the sidebar, and its undo action name: shows the pinned tab as a small tile under the favorites instead of a row.")
    }

    static var showAsRowTitle: String {
        String(localized: "Show as Row", comment: "Item in a pinned tile's context menu in the sidebar, and its undo action name: shows the pinned tab as a row with its name again instead of a tile.")
    }

    static var moveToSpaceTitle: String {
        String(localized: "Move to Space", comment: "Item in the context menu of a tab, a pinned tab, a folder or a group of tabs in the sidebar. Opens a list of spaces.")
    }

    static var moveToTitle: String { moveToSpaceTitle }

    /// Move to Space, the one item every menu that has it shows: the spaces but the one it's in.
    static func moveToSpace(from current: UUID?, _ move: @escaping (SpaceInfo) -> Void) -> NSMenuItem {
        Submenu(moveToSpaceTitle, symbol: Symbol.moveTo, spaceItems(excluding: current, move))
    }

    /// For several picked rows: what makes sense for all of them at once, each item saying how many it acts on.
    /// With pinned pages and tabs picked together, each acts on the rows it makes sense for. The rows stay picked
    /// after it, wherever they now are, so the next one applies to the same set.
    static func markedMenu(for items: [SidebarItem], controller: BrowserWindowController) -> NSMenu {
        let manager = controller.tabManager
        let picked = controller.pickedSidebarItems(with: items)
        let rows = controller.markedTabRows(picked)
        // A favorite is already a card, not a pinned page: Unpin and Add to Folder leave it out.
        let pins = controller.markedPinRows(picked).filter { !Library.shared.isFavorite($0) }
        let folders = controller.markedFolderRows(picked)
        // A favorite card is not offered again; a pinned card or a tab is.
        let favoriteItems = picked.filter { item in
            switch item {
            case .tab: true
            case .bookmark(let id): !Library.shared.isFavorite(id)
            default: false
            }
        }
        let fileItems = picked.filter { item in
            if case .bookmark(let id) = item { return !Library.shared.isFavorite(id) }
            return true
        }
        let fileCount = rows.count + pins.count + folders.count
        // Folders have no tile in the favorites grid, so the item counts only the rows it can take.
        let favoritesCount = favoriteItems.count
        // A private window's tabs never join the pins and favorites every window shares.
        let isPrivate = manager.isPrivate
        var page: [NSMenuItem] = []
        let sleepers = controller.markedTabs(picked).filter(manager.maySuspend)
        if !sleepers.isEmpty {
            page.append(Item(suspendTitle(sleepers.count), symbol: Symbol.suspend) { controller.suspendWithToast(sleepers) })
        }
        var organize: [NSMenuItem] = []
        if !rows.isEmpty, !isPrivate {
            organize.append(Item(rows.count == 1 ? String(localized: "Pin Tab", comment: "Menu item for one picked tab: pins the page into Pinned, at the end of it.")
                                 : String(localized: "Pin \(rows.count) Tabs", comment: "Menu item for several picked tabs: pins them into Pinned, at the end of it."), symbol: Symbol.pin) {
                controller.pinMarked(rows)
            })
        }
        // Pinned pages are shared by every window: a private one doesn't take them away.
        if !pins.isEmpty, !isPrivate {
            organize.append(Item(pins.count == 1 ? String(localized: "Unpin Tab", comment: "Menu item")
                                 : String(localized: "Unpin \(pins.count) Tabs", comment: "Menu item for several picked pinned pages"), symbol: Symbol.unpin) {
                controller.unpinMarked(pins)
            })
        }
        if !isPrivate, favoritesCount > 0 {
            organize.append(Item(String(localized: "Add \(favoritesCount) to Favorites", comment: "Menu item for several picked sidebar rows"), symbol: Symbol.favorite) {
                controller.favoriteMarked(favoriteItems)
            })
        }
        if !isPrivate, fileCount > 0 {
            // A folder cannot go inside itself or a folder inside it, so neither is offered.
            let blocked = Set(folders + folders.flatMap { Library.shared.subfolderIDs(of: $0) })
            organize += folderItems(new: String(localized: "Add \(fileCount) to New Folder", comment: "Menu item for several picked sidebar rows"),
                                    add: String(localized: "Add \(fileCount) to Folder", comment: "Menu item for several picked sidebar rows"),
                                    folders: SavePath.folders(in: manager.currentSpaceID).filter { !blocked.contains($0.id) },
                                    new: { controller.fileMarked(fileItems, in: nil) }, into: { controller.fileMarked(fileItems, in: $0.id) })
        }
        if !rows.isEmpty {
            // New tab group from the selection (#209), placed at the first tab.
            organize.append(Item(rows.count == 1 ? String(localized: "New Group with Tab", comment: "Item in a tab's context menu in the sidebar: puts the tab in a new group of tabs, a folder among the tabs.")
                                 : String(localized: "Group \(rows.count) Tabs", comment: "Menu item for several picked tabs: puts them in a new group of tabs, a folder among the tabs."), symbol: Symbol.group) {
                controller.groupWithUndo(rows)
            })
        }
        // Picked pinned pages alone have Unpin; with a folder, Move to Tabs opens its pages as tabs too.
        if !isPrivate, !folders.isEmpty {
            organize.append(Item(String(localized: "Move to Tabs", comment: "Menu item for picked pinned pages and cards: turns them into plain tabs of the space you're in."), symbol: Symbol.toTabs) {
                controller.movePickedSidebarSetToTabs(picked)
            })
        }
        if Library.shared.yourSpaces.count > 1, !(isPrivate && !pins.isEmpty) {
            organize.append(Submenu(String(localized: "Move \(picked.count) to Space", comment: "Menu item for several picked sidebar rows"), symbol: Symbol.moveTo,
                                    spaceItems(excluding: manager.currentSpaceID) { space in
                // Without a folder or a card pick, the rows go as before: tabs and pinned pages at the top of that
                // space. A card or tile in the pick takes the drag's own set path so every picked item moves.
                if folders.isEmpty, controller.cardPick.ids.isEmpty {
                    controller.moveMarked(items, to: space.id)
                } else {
                    controller.movePickedSidebarSet(picked, to: space.id)
                }
            }))
        }
        // What goes, last, as in a single row's menu.
        var close: [NSMenuItem] = []
        let closeTabs = controller.markedCloseTabs(picked)
        // One set for the whole pick: favourites, pinned tiles and rows, a split's or group's every page, and a live
        // folder's page. A split or group counts every open page.
        let unload = controller.pickedUnloadPages(picked)
        if !unload.isEmpty {
            close.append(Item(unloadTitle(unload.count), symbol: Symbol.close) { controller.closeManyWithUndo(unload) })
        }
        if !closeTabs.isEmpty {
            // ⌘W closes the picked rows too, so the item shows it. A picked group counts every tab it closes.
            close.append(withShortcut(Item(closeTabs.count == 1 ? String(localized: "Close Tab", comment: "Menu item")
                              : String(localized: "Close \(closeTabs.count) Tabs", comment: "Menu item for several picked tabs"), symbol: Symbol.close) {
                controller.closeManyWithUndoToast(closeTabs)
            }, of: #selector(BrowserWindowController.closeTab(_:))))
        }
        let removalCards = controller.pickedRemovalCards(in: picked)
        let deleteCards = controller.pickedDeleteCards(in: picked)
        if !removalCards.isEmpty, !isPrivate {
            close.append(Item(removalTitle(for: removalCards), symbol: Symbol.remove) { removePicked(removalCards, controller: controller) })
        }
        if !deleteCards.isEmpty {
            let title = deleteTitle(for: deleteCards, nestedTabs: controller.pickedNestedTabCount(in: deleteCards))
            close.append(Item(title, symbol: Symbol.remove, destructive: true) {
                controller.deleteCardsWithUndo(deleteCards, title: title)
            })
        }
        return menu([page, organize, close])
    }

    static var suspendOthersTitle: String {
        String(localized: "Suspend Other Tabs", comment: "View › Tabs and sidebar menu item. Puts other background tabs in this space to sleep, keeping visible pages and the clicked tab awake.")
    }

    /// "Suspend Page", or for several, how many (#342).
    static func suspendTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Suspend Page", comment: "Item in a tab's context menu in the sidebar: puts its page to sleep; it loads again when you click the tab.")
            : String(localized: "Suspend \(count) Pages", comment: "Menu item for several picked tabs: puts their pages to sleep; each loads again when you click it.")
    }

    static var changeIconTitle: String {
        String(localized: "Change Icon…", comment: "Item in the context menu of a folder, a tab, a pinned tab or a favorite in the sidebar. Opens the icon choices.")
    }

    static var useSiteIconTitle: String {
        String(localized: "Use Site Icon", comment: "Button at the foot of the icon choices of a tab, a pinned tab or a favorite that has an icon you chose: puts the site's own icon back. Also the tooltip of that choice among the icons.")
    }

    static var chooseImageTitle: String {
        String(localized: "Choose Image…", comment: "Button at the foot of the icon choices of a tab, a pinned tab or a favorite in the sidebar: opens the open panel to pick an image file (SVG, PNG and others) as its icon.")
    }

    /// "Remove Pinned Page", or for several, how many.
    static func removePinsTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Remove Pinned Page", comment: "Menu item: takes a pinned page out of the sidebar")
            : String(localized: "Remove \(count) Pinned Pages", comment: "Menu item: takes several picked pinned pages out of the sidebar")
    }

    /// "Unload Page" for one open page, or "Unload n Pages" for a picked split, group or mixed set.
    static func unloadTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Unload Page", comment: "Item in a pinned tab's context menu in the sidebar. Unloads the page; the pinned tab stays.")
            : String(localized: "Unload \(count) Pages", comment: "Menu item for several picked cards and live pages: unloads their open pages; every card and feed page stays.")
    }

    /// "Remove from Favorites" for one card, or for several, how many.
    static func removeFavoritesTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Remove from Favorites", comment: "Item in a favorite's context menu.")
            : String(localized: "Remove \(count) Favorites", comment: "Menu item: takes several picked favorites out of Favorites")
    }

    /// "Remove Card" for a mixed pick's one card, or "Remove n Cards" for several.
    static func removeCardsTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Remove Card", comment: "Menu item: takes one picked card out of the sidebar.")
            : String(localized: "Remove \(count) Cards", comment: "Menu item: takes several picked favorites and pinned pages out of the sidebar in one step.")
    }

    /// The removal title for a picked set: the one kind it holds keeps its own title, a mixed pick says Remove n Cards.
    static func removalTitle(for cards: [BrowserWindowController.RemovalCard]) -> String {
        let favorites = cards.filter(\.isFavorite).count
        // A pinned split or group goes as one card, but its title counts every page the removal takes.
        let pins = cards.filter { !$0.isFavorite }.reduce(0) { total, card in
            total + (Library.shared.pinnedSplit(containing: card.id)?.ids.count
                     ?? Library.shared.pinnedGroup(containing: card.id)?.bookmarkIDs.count ?? 1)
        }
        if favorites > 0, pins > 0 { return removeCardsTitle(cards.count) }
        return favorites > 0 ? removeFavoritesTitle(favorites) : removePinsTitle(pins)
    }

    /// "Delete Favorite" for one card, or for several, how many.
    static func deleteFavoritesTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete Favorite", comment: "Item in a favorite's context menu: takes the card out of the sidebar without opening it as a tab.")
            : String(localized: "Delete \(count) Favorites", comment: "Menu item: takes several picked favorites out of the sidebar without opening them as tabs.")
    }

    /// "Delete Pinned Page" for one card, or for several, how many.
    static func deletePinsTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete Pinned Page", comment: "Item in a pinned page's context menu: takes the card out of the sidebar without opening it as a tab.")
            : String(localized: "Delete \(count) Pinned Pages", comment: "Menu item: takes several picked pinned pages out of the sidebar without opening them as tabs.")
    }

    /// "Delete Folder" for one folder, or for several, how many.
    static func deleteFoldersTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete Folder", comment: "Item in a folder's context menu: takes the folder and everything inside it out of the sidebar.")
            : String(localized: "Delete \(count) Folders", comment: "Menu item: takes several picked folders and everything inside them out of the sidebar.")
    }

    /// "Delete n items" for a mixed pick that includes a folder.
    static func deleteItemsTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete 1 item", comment: "Menu item: takes one picked card or folder out of the sidebar.")
            : String(localized: "Delete \(count) items", comment: "Menu item: takes several picked favorites, pinned pages and folders out of the sidebar in one step.")
    }

    /// "Delete Live Folder" for one live folder, or for several, how many.
    static func deleteLiveFoldersTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete Live Folder", comment: "Item in a live folder's context menu: the folder and its pages go.")
            : String(localized: "Delete \(count) Live Folders", comment: "Menu item: takes several picked live folders and their pages out of the sidebar.")
    }

    /// "Delete Tab" for one regular tab or tab group row, or for several, how many.
    static func deleteTabsTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete Tab", comment: "Item in a tab's context menu in the sidebar: closes the tab as Close Tab does, with one undo.")
            : String(localized: "Delete \(count) Tabs", comment: "Menu item: closes several picked tabs and tab groups as Close Tab does, with one undo.")
    }

    /// "Delete Card" for a mixed pick's one card, or "Delete n Cards" for several.
    static func deleteCardsTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "Delete Card", comment: "Menu item: takes one picked card out of the sidebar without opening it as a tab.")
            : String(localized: "Delete \(count) Cards", comment: "Menu item: takes several picked favorites and pinned pages out of the sidebar without opening them as tabs.")
    }

    /// The Delete title for a picked set: one kind says which. A tab or group row among other kinds says Delete n items.
    /// `nestedTabs` counts picked tabs that sit under another picked tab, so a nested run counts once at its top tab.
    /// Tabs and groups alone say Delete n Tabs unless a group or a nested run is in the pick, then Delete n items.
    static func deleteTitle(for cards: [BrowserWindowController.RemovalCard], nestedTabs: Int = 0) -> String {
        let count = max(0, cards.count - nestedTabs)
        let tabs = cards.filter(\.isTabKind).count
        if tabs > 0 {
            guard tabs == cards.count else { return deleteItemsTitle(count) }
            guard count > 1 else { return deleteTabsTitle(1) }
            if cards.contains(where: \.isTabGroup) || nestedTabs > 0 { return deleteItemsTitle(count) }
            return deleteTabsTitle(count)
        }
        let live = cards.filter(\.isLiveFolder).count
        let folders = cards.filter { $0.isFolder && !$0.isLiveFolder }.count
        let favorites = cards.filter { !$0.isFolder && $0.isFavorite }.count
        let pins = cards.count - live - folders - favorites
        if live > 0 || folders > 0 {
            if live == cards.count { return deleteLiveFoldersTitle(live) }
            if folders == cards.count { return deleteFoldersTitle(folders) }
            return deleteItemsTitle(count)
        }
        if favorites > 0, pins > 0 { return deleteCardsTitle(count) }
        return favorites > 0 ? deleteFavoritesTitle(favorites) : deletePinsTitle(pins)
    }

    /// Removes a picked set: one kind keeps its own path, a mixed pick goes as one Remove n Cards.
    private static func removePicked(_ cards: [BrowserWindowController.RemovalCard], controller: BrowserWindowController) {
        if cards.allSatisfy({ !$0.isFavorite }) {
            controller.removePinnedWithUndo(cards.map(\.id))
        } else if cards.allSatisfy(\.isFavorite) {
            controller.removeFavoritesWithUndo(cards.map(\.id))
        } else {
            controller.removeCardsWithUndo(cards)
        }
    }

    /// What an item's menu calls things, by where the item is kept: the only words that differ between places. The
    /// menu bar and the command bar name the same moves from here.
    struct ItemWords {
        let place: TabManager.ItemPlace
        var whole: TabManager.ItemWhole = .page

        /// Where ⌘D sends it: a tab into Pinned, a kept page back to the tabs.
        var across: TabManager.ItemPlace { place == .tabs ? .pinned : .tabs }

        /// The move to another place, named for where the item is now; nil where there's no such move.
        func move(to: TabManager.ItemPlace) -> (title: String, symbol: String)? {
            switch (place, to) {
            case (.tabs, .pinned):
                let title = switch whole {
                case .group: String(localized: "Pin Group", comment: "Item in a tab's context menu in the sidebar. The tab is in a group of tabs; the whole group is pinned as a folder.")
                case .split: String(localized: "Pin Split View", comment: "Item in a tab's context menu in the sidebar. The tab is half of a split view; both pages are pinned together.")
                case .page: String(localized: "Pin Tab", comment: "Item in a tab's context menu in the sidebar: pins the page into Pinned, and with ⇧ held, asks which folder.")
                }
                return (title, Symbol.pin)
            case (.pinned, .tabs), (.folder, .tabs):
                let title = switch whole {
                case .group: String(localized: "Unpin Group", comment: "Item in a pinned tab's context menu in the sidebar. The tab is in a pinned group; the whole group goes back to the tabs.")
                case .split: String(localized: "Unpin Split View", comment: "Item in a pinned tab's context menu in the sidebar: takes both pages of a pinned split view out of Pinned.")
                case .page: String(localized: "Unpin Tab", comment: "Item in a pinned tab's context menu in the sidebar: takes it out of Pinned, back among the tabs.")
                }
                return (title, Symbol.unpin)
            case (.favorites, .tabs):
                return (String(localized: "Move to Tabs", comment: "Item in a favorite's context menu. Turns the favorite into a plain tab of the space you're in."), Symbol.toTabs)
            case (.tabs, .favorites), (.pinned, .favorites), (.folder, .favorites):
                return (String(localized: "Add to Favorites", comment: "Item in a tab's context menu in the sidebar."), Symbol.favorite)
            case (.favorites, .pinned):
                return (String(localized: "Move to Pinned", comment: "Item in a favorite's context menu. Moves the favorite (a split whole) down into the Pinned section of the space you're in."), Symbol.pin)
            case (.folder, .pinned):
                return (String(localized: "Remove from Folder", comment: "Item in a pinned tab's context menu in the sidebar."), Symbol.removeFromFolder)
            case (.tabs, .tabs), (.pinned, .pinned), (.favorites, .favorites), (_, .folder):
                return nil
            }
        }

        /// Back to the address it's kept with.
        var goBack: String {
            switch place {
            case .favorites: String(localized: "Back to Favorite’s Page", comment: "Item in a favorite's context menu. Goes back to the page the favorite was saved with.")
            case .tabs, .pinned, .folder: String(localized: "Back to Pinned Page", comment: "Item in a pinned tab's context menu in the sidebar. Goes back to the page the tab was pinned with.")
            }
        }

        /// Keeps the page it shows now instead, and that change's name in Edit › Undo.
        var keepCurrent: (title: String, undo: String) {
            switch place {
            case .favorites:
                (String(localized: "Set Current Page as Favorite", comment: "Item in a favorite's context menu. The page wandered off the favorite's address; this makes the page it shows now the favorite."),
                 String(localized: "Update Favorite", comment: "Undo action name, shown in Edit › Undo."))
            case .tabs, .pinned, .folder:
                (String(localized: "Set Current Page as Pinned", comment: "Item in a pinned tab's context menu in the sidebar. Makes the page it shows now the pinned one."),
                 String(localized: "Update Pinned Page", comment: "Undo action name, shown in Edit › Undo."))
            }
        }

        /// The page it wandered to as a tab of its own.
        var detach: String {
            switch place {
            case .favorites: String(localized: "Separate from Favorite", comment: "Item in a favorite's context menu. The page wandered off; this opens it as a tab of its own.")
            case .tabs, .pinned, .folder: String(localized: "Separate from Pinned Tab", comment: "Item in a pinned tab's context menu in the sidebar. The page wandered off; this opens it as a tab of its own.")
            }
        }

        /// A tab closes; a kept page unloads and stays. Only Close Tab has a key in the menu bar.
        var close: (title: String, key: Selector?) {
            switch place {
            case .tabs: (String(localized: "Close Tab", comment: "Item in a tab's context menu in the sidebar."), #selector(BrowserWindowController.closeTab(_:)))
            case .pinned, .folder, .favorites: (String(localized: "Unload Page", comment: "Item in a pinned tab's context menu in the sidebar. Unloads the page; the pinned tab stays."), nil)
            }
        }

        /// The same for every page of its split.
        var closeAll: (title: String, symbol: String) {
            switch place {
            case .tabs: (String(localized: "Close Split View", comment: "Item in a tab's context menu in the sidebar, for a page of a split view: closes all its pages."), Symbol.closeSplit)
            case .pinned, .folder, .favorites: (String(localized: "Unload Pages", comment: "Item in a pinned tab's context menu in the sidebar. Unloads both pages of a pinned split view."), Symbol.close)
            }
        }

        /// Out of where it's kept, its split's `count` pages with it.
        func remove(_ count: Int) -> String {
            switch place {
            case .favorites: String(localized: "Remove from Favorites", comment: "Item in a favorite's context menu.")
            case .tabs, .pinned, .folder: removePinsTitle(count)
            }
        }
    }

    /// The menu of an item's page, wherever it sits: the one way a row or a tile gets a menu, and the one builder.
    /// Every item is there because `TabManager.abilities(of:among:)` says the page can do it, in one order: its split
    /// and its sound, the page, where it's kept, where it's shown, its name and icon, and closing last. The place
    /// only picks the words (`ItemWords`). In a split or group it's the menu of the page clicked. Translate is the
    /// page's own, in View › Translate Page, Site Controls and the page's menu.
    static func itemMenu(for page: TabManager.RowPage, controller: BrowserWindowController) -> NSMenu {
        typealias C = BrowserWindowController
        let manager = controller.tabManager
        let page = manager.resolved(page)
        guard let place = manager.place(of: page) else { return NSMenu() }
        // A picked set goes whole, as a drag of it does.
        let picked = controller.pickedSidebarItems(including: page.sidebarItem)
        let can = manager.abilities(of: page, among: picked)
        let words = ItemWords(place: place, whole: manager.whole(of: page))
        let live = manager.liveTab(of: page)
        // Every page's menu shows the menu bar's keys, as Chrome's does.
        func keyed(_ item: NSMenuItem, _ action: Selector?) -> NSMenuItem { action.map { withShortcut(item, of: $0) } ?? item }

        func items(_ ability: TabManager.ItemAbility) -> [NSMenuItem] {
            switch ability {
            case .goBack:
                return [Item(words.goBack, symbol: Symbol.back) { manager.resetBookmarkTab(page.id) }]
            case .keepCurrent:
                guard let url = live?.url else { return [] }
                return [Item(words.keepCurrent.title, symbol: Symbol.setCurrent) { controller.libraryChange(words.keepCurrent.undo) { Library.shared.updateBookmark(page.id, url: url) } }]
            case .detach:
                return [Item(words.detach, symbol: Symbol.separate) { controller.detachWithUndo(page.id) }]
            case .leaveSplit:
                // One page of three or four can leave; the rest stay side by side where they are.
                return [Item(removeFromSplitTitle, symbol: Symbol.leaveSplit) { controller.leaveSplit(page) }]
            case .separate:
                return [keyed(Item(separateSplitTitle, symbol: Symbol.separateSplit) { controller.separate(page) }, #selector(C.closeSplitView(_:)))]
            case .markRead:
                let unread = LiveFolders.shared.isUnread(bookmark: page.id)
                return [Item(unread ? String(localized: "Mark as Read", comment: "Item in the menu of a live folder's page in the sidebar: takes its dot off.")
                                    : String(localized: "Mark as Unread", comment: "Item in the menu of a live folder's page in the sidebar: gives it the dot of a new page again."),
                             symbol: unread ? "checkmark.circle" : "circle.fill") { LiveFolders.shared.setRead(bookmark: page.id, unread) }]
            case .mute:
                guard let live else { return [] }
                let title = live.isMuted ? String(localized: "Unmute Tab", comment: "Item in a tab's context menu in the sidebar.") : String(localized: "Mute Tab", comment: "Item in a tab's context menu in the sidebar.")
                return [keyed(Item(title, symbol: live.isMuted ? Symbol.unmute : Symbol.mute) { live.setMuted(!live.isMuted) }, #selector(C.toggleMute(_:)))]
            case .giveToAIApps:
                guard let live else { return [] }
                if AgentControl.shared.isGiven(live.id) { return [Item(GivenTabsWords.takeBack, symbol: GivenTabsWords.symbol) { AgentControl.shared.takeBack(live.id) }] }
                return [Item(GivenTabsWords.give, symbol: GivenTabsWords.symbol) { controller.giveToAIApps(live) }]
            case .reload:
                return [keyed(Item(String(localized: "Reload Page", comment: "Item in a tab's context menu in the sidebar."), symbol: Symbol.reload) { live?.reload() }, #selector(C.reloadPage(_:)))]
            case .suspend:
                return [keyed(Item(suspendTitle(1), symbol: Symbol.suspend) { controller.suspendWithToast([live].compactMap { $0 }) }, #selector(C.suspendPage(_:)))]
            case .suspendOthers:
                guard let live else { return [] }
                return [keyed(Item(suspendOthersTitle, symbol: Symbol.suspend) { manager.suspendOthers(than: live) }, #selector(C.suspendOtherTabs(_:)))]
            case .duplicate:
                return [keyed(Item(String(localized: "Duplicate Tab", comment: "Item in a tab's context menu in the sidebar."), symbol: Symbol.duplicate) { if let live { controller.duplicate(live) } }, #selector(C.duplicateTab(_:)))]
            case .copyLink:
                guard let address = manager.address(of: page) else { return [] }
                return [keyed(Item(String(localized: "Copy Link", comment: "Item in a tab's context menu in the sidebar."), symbol: Symbol.copyLink) { controller.copyLink(address.url, title: address.title) }, #selector(C.copyPageURL(_:)))]
            case .move(.folder):
                // Folders of the space the page is pinned in.
                let folder = Library.shared.folderID(containing: page.id)
                let folders = Library.shared.spaceID(ofBookmark: page.id).map { SavePath.folders(in: $0) } ?? []
                return folderItems(new: String(localized: "Add to New Folder", comment: "Item in a pinned tab's context menu in the sidebar."),
                                   add: String(localized: "Add to Folder", comment: "Item in a pinned tab's context menu in the sidebar. Opens a list of folders."),
                                   folders: folders.filter { $0.id != folder },
                                   new: { controller.newFolder(with: [page.id]) }, into: { controller.move(page, to: .folder, folder: $0.id) })
            case .move(let to):
                guard let word = words.move(to: to) else { return [] }
                let item = Item(word.title, symbol: word.symbol) {
                    // ⇧ held on Pin asks where, as ⇧⌘D does.
                    if C.shiftHeld, to == .pinned, to == words.across, let live { controller.save(live, request: .picker) } else { controller.move(page, to: to) }
                }
                return [keyed(item, to == words.across ? #selector(C.toggleBookmark(_:)) : to == .favorites ? #selector(C.addToFavorites(_:)) : nil)]
            case .bookmark:
                // Bookmarks: the library, apart from the sidebar, keeps its own copy (#630).
                guard let address = manager.address(of: page), let url = BookmarkAddress.bookmarked(address.url) else { return [] }
                return [keyed(Item(C.bookmarkPageTitle, symbol: Symbol.bookmark) { controller.bookmark(url, title: address.title) }, #selector(C.bookmarkPage(_:)))]
            case .group:
                return live.map { groupItems(for: $0, controller: controller) } ?? []
            case .pickedToTabs:
                return [Item(String(localized: "Move to Tabs", comment: "Item in a tab's context menu in the sidebar. Turns the picked pinned pages and cards into tabs beside it."), symbol: Symbol.toTabs) {
                    controller.movePickedSidebarSetToTabs(picked)
                }]
            case .moveToSpace:
                let home = Library.shared.spaceID(ofBookmark: page.id) ?? live?.spaceID
                return [moveToSpace(from: home) { controller.moveToSpace(page, with: picked, to: $0.id) }]
            case .openInSplit:
                // Beside the tab you're on; a kept page not loaded yet opens at its address.
                return [Item(String(localized: "Open in Split View", comment: "Item in a tab's context menu in the sidebar. Shows this tab beside the current one."), symbol: Symbol.split) { controller.openInSplit(page) }]
            case .moveToWindow:
                return [keyed(Item(String(localized: "Move Tab to New Window", comment: "View › Tabs menu item."), symbol: Symbol.newWindow) { if let live { controller.moveToNewWindow(live) } }, #selector(C.moveTabToNewWindow(_:)))]
            case .openInMini:
                return [Item(String(localized: "menu.open-in-mini", defaultValue: "Open in Zigzag Mini", comment: "Item in a tab's context menu in the sidebar: moves the tab's page into Zigzag Mini, the small window for one page without the sidebar. Zigzag Mini is a name, kept in Latin letters."),
                             symbol: Symbol.mini) { if let live { controller.openInMini(live) } }]
            case .showAsTile:
                let tile = Library.shared.isPinnedTile(page.id)
                return [Item(tile ? showAsRowTitle : showAsTileTitle, symbol: tile ? Symbol.showAsRow : Symbol.showAsTile) {
                    controller.libraryChange(tile ? showAsRowTitle : showAsTileTitle) { Library.shared.showAsTile(!tile, [page.id]) }
                }]
            case .rename:
                var items = [Item(String(localized: "Rename", comment: "Item in a tab's context menu in the sidebar."), symbol: Symbol.edit) { controller.rename(page) }]
                // A tab carrying a pin's name can go back to the page's own title.
                if place == .tabs, let live, live.customTitle?.isEmpty == false {
                    items.append(Item(String(localized: "Use Page Title", comment: "Item in a tab's context menu in the sidebar. The tab shows the name of the pin it came from; this shows the page's own title instead."), symbol: Symbol.pageTitle) {
                        controller.renameWithUndo(live, to: nil)
                    })
                }
                return items
            case .changeIcon:
                return [Item(changeIconTitle, symbol: Symbol.changeIcon) { controller.chooseIcon(for: page) }]
            case .close:
                if place == .tabs {
                    // This page alone, in a split too.
                    return [keyed(Item(words.close.title, symbol: Symbol.close) { controller.closePage(page) }, words.close.key)]
                }
                // A kept page, its split and any other picked cards: one Unload item for every open page.
                let pages = controller.pickedUnloadPages(picked)
                guard !pages.isEmpty else { return [] }
                return [Item(unloadTitle(pages.count), symbol: Symbol.close) { controller.closeManyWithUndo(pages) }]
            case .closeAll:
                guard place == .tabs else { return [] }
                return [Item(words.closeAll.title, symbol: words.closeAll.symbol) { controller.closeManyWithUndo(manager.splitPages(of: page)) }]
            case .closeBelow:
                return [keyed(Item(String(localized: "Close Tabs Below", comment: "Item in a tab's context menu in the sidebar."), symbol: Symbol.closeBelow) {
                    controller.closeManyWithUndoToast(live.map(manager.tabsBelow) ?? [])
                }, #selector(C.closeTabsBelow(_:)))]
            case .closeOthers:
                return [keyed(Item(String(localized: "Close Other Tabs", comment: "Item in a tab's context menu in the sidebar."), symbol: Symbol.closeOthers) {
                    controller.closeManyWithUndoToast(live.map(manager.otherTabs(than:)) ?? [])
                }, #selector(C.closeOtherTabs(_:)))]
            case .remove:
                let cards = controller.pickedRemovalCards(in: picked)
                guard !cards.isEmpty else { return [] }
                return [Item(removalTitle(for: cards), symbol: Symbol.remove) { removePicked(cards, controller: controller) }]
            case .delete:
                let cards = controller.pickedDeleteCards(in: picked)
                guard !cards.isEmpty else { return [] }
                let title = deleteTitle(for: cards, nestedTabs: controller.pickedNestedTabCount(in: cards))
                return [Item(title, symbol: Symbol.remove, destructive: true) {
                    controller.deleteCardsWithUndo(cards, title: title)
                }]
            }
        }

        // Mute leads while the page plays or is muted; with the page's actions otherwise, to mute it before it plays (#490).
        let sounds = live.map { $0.isPlayingAudio || $0.isMuted } ?? false
        let moves: [TabManager.ItemPlace] = [.favorites, .folder, .pinned, .tabs]
        let sections: [[TabManager.ItemAbility]] = [
            [.goBack, .keepCurrent, .detach, .leaveSplit, .separate] + (sounds ? [.mute] : []) + [.giveToAIApps, .markRead],
            [.reload, .suspend, .suspendOthers, .duplicate] + (sounds ? [] : [.mute]) + [.copyLink],
            [.move(words.across), .bookmark] + moves.filter { $0 != words.across }.map { .move($0) } + [.group, .pickedToTabs, .moveToSpace],
            [.openInSplit, .moveToWindow, .openInMini, .showAsTile],
            [.rename, .changeIcon],
            [.close, .closeAll, .closeBelow, .closeOthers, .remove, .delete],
        ]
        return menu(sections.map { $0.filter(can.contains).flatMap(items) })
    }

    static func folderMenu(for folder: BookmarkFolder, controller: BrowserWindowController) -> NSMenu {
        if folder.live != nil { return liveFolderMenu(for: folder, controller: controller) }
        // First item, as in Safari's bookmark folders.
        var open: [NSMenuItem] = []
        if !controller.pagesListed(inFolder: folder.id).isEmpty {
            open.append(Item(String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs."), symbol: Symbol.openAll) { controller.openAllInTabs(folder.id) })
        }
        var view = [Item(folder.isOpen ? String(localized: "Close Folder", comment: "Item in a folder's context menu in the sidebar.") : String(localized: "Open Folder", comment: "Item in a folder's context menu in the sidebar."), symbol: folder.isOpen ? Symbol.collapse : Symbol.expand) { controller.listSetFolderOpen(folder.id, !folder.isOpen) }]
        // Only with subfolders, and only when it would change something.
        let folders = Library.shared.spaces.first { $0.folders?.contains { $0.id == folder.id } == true }?.folders ?? []
        if !folders.descendants(of: folder.id).isEmpty {
            if folders.anyInTree(of: folder.id, isOpen: false) {
                view.append(Item(String(localized: "Expand All", comment: "Item in a folder's context menu in the sidebar: opens the folder and every folder inside it."), symbol: Symbol.expand) { controller.setFolderTreeOpen(folder.id, true) })
            }
            if folders.anyInTree(of: folder.id, isOpen: true) {
                view.append(Item(String(localized: "Collapse All", comment: "Item in a folder's context menu in the sidebar: shuts the folder and every folder inside it."), symbol: Symbol.collapse) { controller.setFolderTreeOpen(folder.id, false) })
            }
        }
        let picked = controller.pickedSidebarItems(including: .folder(folder.id))
        if picked.count == 1, controller.canUnpinGroup(folder) {
            open.append(Item(BrowserWindowController.unpinGroupTitle, symbol: Symbol.unpin) { controller.unpinGroup(folder.id) })
        }
        var organize = [Item(String(localized: "New Folder Inside", comment: "Item in a folder's context menu in the sidebar."), symbol: Symbol.newFolder) { controller.newFolder(inside: folder.id) },
                        Item(LiveFolderSheet.newTitle, symbol: LiveFolderSheet.symbol) { controller.newLiveFolder(inside: folder.id) }]
        if picked.count > 1 {
            organize.append(Item(String(localized: "Move to Tabs", comment: "Item in a folder's context menu in the sidebar: opens its pages as tabs in the space you're in."), symbol: Symbol.toTabs) {
                controller.movePickedSidebarSetToTabs(picked)
            })
            if Library.shared.yourSpaces.count > 1, let space = Library.shared.spaceID(ofFolder: folder.id) {
                organize.append(moveToSpace(from: space) { controller.movePickedSidebarSet(picked, to: $0.id) })
            }
        }
        // Out of the folder it's in, to the level above.
        if let parent = folder.parentID {
            organize.append(Item(String(localized: "Move Out of Folder", comment: "Item in a folder's context menu in the sidebar. Moves the folder up a level, out of the folder it's in."), symbol: Symbol.outOfFolder) {
                let up = Library.shared.folder(parent)?.parentID
                // Just after the folder it leaves, counted without its own pages (as moving a folder counts).
                let own = Set(Library.shared.allBookmarkIDs(inFolder: folder.id))
                let after = Library.shared.allBookmarkIDs(inFolder: parent).last { !own.contains($0) }
                let order = Library.shared.bookmarks(in: controller.tabManager.currentSpaceID).map(\.id).filter { !own.contains($0) }
                // Just after the folder it leaves; with nothing else in that folder, where the folder itself sits.
                let first = Library.shared.allBookmarkIDs(inFolder: parent).first { !own.contains($0) }
                let at = after.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 }
                    ?? first.flatMap { order.firstIndex(of: $0) }
                    ?? Library.shared.allBookmarkIDs(inFolder: folder.id).first.flatMap { id in Library.shared.bookmarks(in: controller.tabManager.currentSpaceID).map(\.id).firstIndex(of: id) }
                    ?? 0
                controller.listMoveFolder(folder.id, to: at, in: controller.tabManager.currentSpaceID, parent: up)
            })
        }
        let edit = [
            Item(String(localized: "Rename", comment: "Item in a folder's context menu in the sidebar."), symbol: Symbol.edit) { controller.sidebar.list.renameFolder(folder.id) },
            Item(changeIconTitle, symbol: Symbol.changeIcon) { controller.chooseFolderIcon(folder.id) },
        ]
        // The folder goes; what was in it stays pinned, where it was.
        var close: [NSMenuItem] = []
        // A pinned group's row stands for every page in it; a plain folder has its open pages on show.
        let unload = controller.pickedUnloadPages(picked)
        if !unload.isEmpty {
            close.append(Item(unloadTitle(unload.count), symbol: Symbol.close) { controller.closeManyWithUndo(unload) })
        }
        // A private window opens, folds and unloads folders but leaves them as they are.
        if controller.tabManager.isPrivate { return menu([open, view, close]) }
        close.append(Item(String(localized: "Remove Folder", comment: "Item in a folder's context menu in the sidebar. The folder goes; its pinned tabs stay."), symbol: Symbol.remove) {
            controller.pageChange(String(localized: "Remove Folder", comment: "Undo action name, shown in Edit › Undo."), puttingBack: true) { Library.shared.removeFolder(folder.id) }
        })
        let deleteCards = controller.pickedDeleteCards(in: picked)
        if !deleteCards.isEmpty {
            let title = deleteTitle(for: deleteCards, nestedTabs: controller.pickedNestedTabCount(in: deleteCards))
            close.append(Item(title, symbol: Symbol.remove, destructive: true) { controller.deleteCardsWithUndo(deleteCards, title: title) })
        }
        return menu([open, view, organize, edit, close])
    }

    /// Into a new or existing tab group (#209), or out of one. With no other group, New Group with Tab on its own;
    /// else Add to Group lists them, New Group first.
    private static func groupItems(for tab: Tab, controller: BrowserWindowController) -> [NSMenuItem] {
        let others = controller.tabManager.groups(in: tab.spaceID).filter { $0.id != tab.groupID }
        var items: [NSMenuItem] = []
        let newGroup = { controller.groupWithUndo([tab]) }
        if tab.groupID == nil {
            if others.isEmpty {
                items.append(Item(String(localized: "New Group with Tab", comment: "Item in a tab's context menu in the sidebar: puts the tab in a new group of tabs, a folder among the tabs."), symbol: Symbol.group, newGroup))
            }
        } else {
            items.append(Item(String(localized: "Remove from Group", comment: "Item in a tab's context menu in the sidebar: takes the tab out of its group of tabs."), symbol: Symbol.ungroup) { controller.setGroupWithUndo(of: [tab], to: nil) })
        }
        if !others.isEmpty {
            var list = others.map { group in Item(group.name, symbol: Symbol.folder) { controller.setGroupWithUndo(of: [tab], to: group.id) } }
            if tab.groupID == nil { list = [Item(String(localized: "New Group", comment: "Name a new group of tabs gets, until it's renamed."), symbol: Symbol.group, newGroup), .separator()] + list }
            items.append(Submenu(String(localized: "Add to Group", comment: "Item in a tab's context menu in the sidebar. Opens a list of the space's groups of tabs."), symbol: Symbol.group, list))
        }
        return items
    }

    /// Tab group menu (#209): like a folder's, plus tab actions.
    static func groupMenu(for group: TabGroup, controller: BrowserWindowController) -> NSMenu {
        let view = [Item(group.isOpen ? String(localized: "Collapse Group", comment: "Item in a group of tabs' context menu in the sidebar: folds its tabs away.")
                         : String(localized: "Expand Group", comment: "Item in a group of tabs' context menu in the sidebar: shows its tabs again."), symbol: group.isOpen ? Symbol.collapse : Symbol.expand) {
            controller.listSetGroupOpen(group.id, !group.isOpen)
        }]
        var organize = [Item(String(localized: "Ungroup", comment: "Item in a group of tabs' context menu in the sidebar. The group goes; its tabs stay where they are."), symbol: Symbol.ungroup) { controller.ungroupWithUndo(group.id) }]
        if Library.shared.yourSpaces.count > 1, let space = controller.tabManager.tabs(inGroup: group.id).first?.spaceID {
            organize.append(moveToSpace(from: space) { controller.moveGroupToSpace(group.id, to: $0.id) })
        }
        let edit = [Item(String(localized: "Rename", comment: "Item in a group of tabs' context menu in the sidebar."), symbol: Symbol.edit) { controller.sidebar.list.renameGroup(group.id) }]
        let picked = controller.pickedSidebarItems(including: .tabGroup(group.id))
        let deleteCards = controller.pickedDeleteCards(in: picked)
        var close = [Item(String(localized: "Close Group", comment: "Item in a group of tabs' context menu in the sidebar: closes all its tabs, with Undo."), symbol: Symbol.close) { controller.closeGroupWithUndo(group.id) }]
        if controller.canPinAndCloseGroup(group.id) {
            close.insert(Item(BrowserWindowController.pinAndCloseGroupTitle, symbol: Symbol.pin) { controller.pinAndCloseGroup(group.id) }, at: 0)
        }
        if !deleteCards.isEmpty {
            let title = deleteTitle(for: deleteCards, nestedTabs: controller.pickedNestedTabCount(in: deleteCards))
            close.append(Item(title, symbol: Symbol.remove, destructive: true) { controller.deleteCardsWithUndo(deleteCards, title: title) })
        }
        return menu([view, organize, edit, close])
    }

    /// `anchor`: the row or dot the menu opened on, which Edit Space… opens beside.
    static func spaceMenu(for id: UUID, controller: BrowserWindowController, anchor: NSView? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        // A private window borrows a space's look but keeps nothing: it can't change the spaces you keep.
        guard let space = Library.shared.space(id), !controller.tabManager.isPrivate else { return menu }
        // Its profile on top once there's more than one, as the Move to Space menus head each profile's spaces.
        if let profile = Library.shared.shownProfileName(ofSpace: id, spaceName: space.name) { menu.addItem(.sectionHeader(title: profile)) }
        typealias C = BrowserWindowController
        let isCurrent = id == controller.tabManager.currentSpaceID
        // Every space's menu shows the menu bar's keys, as a tab's does.
        func keyed(_ item: NSMenuItem, _ action: Selector) -> NSMenuItem { withShortcut(item, of: action) }
        menu.addItem(keyed(Item(String(localized: "Edit Space…", comment: "Item in a space's context menu."), symbol: Symbol.edit) {
            controller.openSpaceEditor(id, anchor: anchor ?? controller.sidebar.list.headerView)
        }, #selector(C.renameSpace(_:))))
        _ = space
        menu.addItem(useDefaultColorsItem(for: id, symbol: Symbol.defaultColors) { controller.libraryChange($0, $1) })
        if isCurrent {
            menu.addItem(Item(String(localized: "New Folder", comment: "Item in a space's context menu."), symbol: Symbol.newFolder) { controller.newFolder() })
            menu.addItem(Item(LiveFolderSheet.newTitle, symbol: LiveFolderSheet.symbol) { controller.newLiveFolder() })
        }
        // Any space's menu can sort that space's pins.
        if canSort(id) {
            menu.addItem(Item(String(localized: "Sort Alphabetically", comment: "Item in a space's context menu in the sidebar: sorts the space's pinned tabs and folders by name, at every level."), symbol: Symbol.sort) {
                controller.sortPinnedTabs(in: id)
            })
        }
        // Every pinned folder at once, each only when it would change something (#343).
        if BrowserWindowController.hasFolders(in: id, isOpen: true) {
            menu.addItem(keyed(Item(collapseAllFoldersTitle, symbol: Symbol.collapse) { controller.setAllFoldersOpen(in: id, false) }, #selector(C.collapseAllFolders(_:))))
        }
        if BrowserWindowController.hasFolders(in: id, isOpen: false) {
            menu.addItem(keyed(Item(expandAllFoldersTitle, symbol: Symbol.expand) { controller.setAllFoldersOpen(in: id, true) }, #selector(C.expandAllFolders(_:))))
        }
        // How every space's name shows, large or a plain heading, while names are on. A setting, so it stands apart
        // from the actions, as a menu's checkmark items do.
        menu.addItem(.separator())
        if SpaceHeaderView.isShown {
            let large = Item(String(localized: "Large Space Names", comment: "Item in a space's context menu. A checkmark item: shows every space's name large at the top of the sidebar."), symbol: Symbol.largeNames) { SpaceHeaderView.isLarge.toggle() }
            large.state = SpaceHeaderView.isLarge ? .on : .off
            menu.addItem(large)
            menu.addItem(.separator())
        }
        menu.addItem(withShortcut(Item(String(localized: "New Space", comment: "Item in a space's context menu."), symbol: Symbol.newSpace) { controller.newSpace(anchor) }, of: #selector(C.newSpace(_:))))
        menu.addItem(Item(String(localized: "Delete Space", comment: "Item in a space's context menu."), symbol: Symbol.remove, destructive: true, enabled: Library.shared.yourSpaces.count > 1) {

            SpaceEditor.confirmDelete(spaceID: id, in: controller)
        })
        return menu
    }

    static var collapseAllFoldersTitle: String {
        String(localized: "Collapse All Folders", comment: "Item in the View menu and in a space's context menu in the sidebar: shuts every pinned folder in the space.")
    }
    static var expandAllFoldersTitle: String {
        String(localized: "Expand All Folders", comment: "Item in the View menu and in a space's context menu in the sidebar: opens every pinned folder in the space.")
    }

    /// Use Default Colors, beside Edit Space…: the colors the space was made with, back in one step that ⌘Z undoes.
    /// Dimmed while it still has them.
    static func useDefaultColorsItem(for id: UUID, symbol: String? = nil, change: @escaping (String, () -> Void) -> Void) -> NSMenuItem {
        let title = String(localized: "Use Default Colors", comment: "Item in a space's context menu, and a button in the space editor: puts back the colors the space had when it was made.")
        return Item(title, symbol: symbol, enabled: !Library.shared.hasDefaultColors(id)) {

            change(title) { Library.shared.useDefaultColors(forSpace: id) }
        }
    }

    /// What the sidebar's own menus hold, in order, before they're made into items: the + at its bottom and the
    /// right-click on its empty space. Both are Zigzag's own drawn menu (`MenuPanel`), so they look and work alike.
    enum Entry: Equatable { case newTab, newFolder, newLiveFolder, showPins, hidePins, sort, editSpace, newSpace, separator }

    /// The + at the bottom of the sidebar: what you can add, smallest first. A private window keeps no pinned tabs
    /// or spaces, so only a tab.
    static func addEntries(isPrivate: Bool) -> [Entry] {
        isPrivate ? [.newTab] : [.newTab, .newFolder, .newLiveFolder, .newSpace]
    }

    /// Right-click on the sidebar where there's no row or button: the same as the +, with the space itself beside
    /// a new one. `nameless`: with the space's name turned off (#1051), what only its menu had.
    static func blankEntries(isPrivate: Bool, nameless: [Entry] = []) -> [Entry] {
        isPrivate ? [.newTab] : [.newTab, .newFolder, .newLiveFolder, .separator] + nameless + (nameless.isEmpty ? [] : [.separator]) + [.editSpace, .newSpace]
    }

    /// What the space's name offers that nothing else does, for a space whose name is turned off: folding its pinned
    /// tabs, and sorting them.
    private static func namelessEntries(for list: SidebarListView, in space: UUID) -> [Entry] {
        guard !SpaceHeaderView.isShown else { return [] }
        var entries: [Entry] = []
        if let folded = list.pinsFolded { entries.append(folded ? .showPins : .hidePins) }
        if canSort(space) { entries.append(.sort) }
        return entries
    }

    /// A space with one pinned page and no folder has nothing to sort.
    private static func canSort(_ id: UUID) -> Bool { !Library.shared.folders(in: id).isEmpty || Library.shared.bookmarks(in: id).count > 1 }

    /// What an entry is called, its symbol and the shortcut the menu bar gives it now (none for a folder).
    static func title(of entry: Entry) -> String {
        switch entry {
        case .newTab: String(localized: "New Tab", comment: "Item in the menu of the sidebar's + and its empty space.")
        case .newFolder: String(localized: "New Folder", comment: "Item in a space's context menu.")
        case .newLiveFolder: LiveFolderSheet.newTitle
        case .showPins: String(localized: "Show Pinned Tabs", comment: "Item in the context menu of the space's name above its pinned tabs: unfolds them.")
        case .hidePins: String(localized: "Hide Pinned Tabs", comment: "Item in the context menu of the space's name above its pinned tabs: folds them away.")
        case .sort: String(localized: "Sort Alphabetically", comment: "Item in a space's context menu in the sidebar: sorts the space's pinned tabs and folders by name, at every level.")
        case .editSpace: String(localized: "Edit Space…", comment: "Item in a space's context menu.")
        case .newSpace: String(localized: "New Space", comment: "Item in the menu of the sidebar's + and its empty space: adds a space and opens it to be named.")
        case .separator: ""
        }
    }

    static func symbol(of entry: Entry) -> String? {
        switch entry {
        case .newTab: "plus"
        case .newFolder: "folder.badge.plus"
        case .newLiveFolder: LiveFolderSheet.symbol
        case .showPins: Symbol.showPins
        case .hidePins: Symbol.hidePins
        case .sort: Symbol.sort
        case .editSpace: "pencil"
        case .newSpace: "plus.square"
        case .separator: nil
        }
    }

    static func action(of entry: Entry) -> Selector? {
        switch entry {
        case .newTab: #selector(BrowserWindowController.newTab(_:))
        case .newSpace: #selector(BrowserWindowController.newSpace(_:))
        case .editSpace: #selector(BrowserWindowController.renameSpace(_:))
        case .newFolder, .newLiveFolder, .showPins, .hidePins, .sort, .separator: nil
        }
    }

    static func addPanel(controller: BrowserWindowController) -> [MenuPanel.Entry] {
        let panel = EdgeSidebar.shared.isShowing
        return panelEntries(controller, addEntries(isPrivate: controller.tabManager.isPrivate),
                            panel ? controller.edgeSidebar : nil)
    }

    static func blankPanel(controller: BrowserWindowController) -> [MenuPanel.Entry] {
        let panel = EdgeSidebar.shared.isShowing
        let mirror = panel ? controller.edgeSidebar : nil
        let nameless = namelessEntries(for: (mirror ?? controller.sidebar).list, in: controller.tabManager.currentSpaceID)
        return panelEntries(controller, blankEntries(isPrivate: controller.tabManager.isPrivate, nameless: nameless), mirror)
    }

    /// `mirror`: the edge panel's sidebar while it is out. Its + and name are the ones on screen there, so a space's
    /// editor opens in the panel rather than beside the window behind.
    private static func panelEntries(_ controller: BrowserWindowController, _ entries: [Entry], _ mirror: SidebarView?) -> [MenuPanel.Entry] {
        panel(entries, controller: controller,
              from: mirror?.newSpaceButton ?? controller.sidebar.newSpaceButton,
              list: (mirror ?? controller.sidebar).list)
    }

    /// `from`: the button the menu opened from, where a new space's editor opens. `list`: whose pinned tabs
    /// fold, and whose space's name Edit Space… opens beside.
    private static func panel(_ entries: [Entry], controller: BrowserWindowController, from button: NSView? = nil,
                              list: SidebarListView? = nil) -> [MenuPanel.Entry] {
        entries.map { entry in
            guard entry != .separator else { return .separator }
            let shortcut = action(of: entry).map(Shortcuts.keys(for:)) ?? ""
            var item = MenuPanel.Item(title: title(of: entry), symbol: symbol(of: entry), shortcut: shortcut) { [weak controller, weak button, weak list] in
                guard let controller else { return }
                switch entry {
                case .newTab: controller.listNewTab()
                case .newFolder: controller.newFolder()
                case .newLiveFolder: controller.newLiveFolder()
                // Beside the space's name, as the View menu's Edit Space… opens it.
                case .editSpace: controller.openSpaceEditor(controller.tabManager.currentSpaceID, anchor: list?.headerView)
                case .showPins, .hidePins: list?.toggleCollapsed()
                case .sort: controller.sortPinnedTabs(in: controller.tabManager.currentSpaceID)
                case .newSpace: controller.newSpace(button)
                case .separator: break
                }
            }
            // The panel's own: every item from its + menu is done where the list is, New Tab's bar included (#560).
            item.staysInEdgePanel = true
            return .item(item)
        }
    }

    /// A space with no icon, by its color: a dot in the middle of an icon's square.
    private static func swatch(_ color: NSColor) -> NSImage {
        let side = DropdownButton.iconSide
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: (side - Tokens.Space.x3) / 2, dy: (side - Tokens.Space.x3) / 2)).fill()
            return true
        }
    }

}

/// Renaming spaces and bookmarks happens where they are: the space editor, or the row itself.
enum SpaceEditor {
    static func rename(spaceID: UUID, in controller: BrowserWindowController) {
        controller.openSpaceEditor(spaceID, anchor: controller.sidebar.list.headerView)
    }

    /// Deletes right away: ⌘Z brings the space back with its tabs, so there's nothing to confirm; only a page with
    /// changes it may lose asks. The toast says what went and offers the same Undo, for whoever doesn't know ⌘Z
    /// reaches this far.
    static func confirmDelete(spaceID: UUID, in controller: BrowserWindowController) {
        guard let name = Library.shared.space(spaceID)?.name else { return }
        controller.removeSpaceWithUndo(spaceID) { [weak controller] in
            if let controller { showDeleted(name, in: controller) }
        }
    }

    private static func showDeleted(_ name: String, in controller: BrowserWindowController) {
        Toast.show(String(localized: "Deleted “\(name)”", comment: "Toast after a space is deleted. The name is the space's."), symbol: "trash",
                   action: controller.undoButton(for: String(localized: "Delete Space", comment: "Undo action name, shown in Edit › Undo.")) { $0.sayLibraryChanged() },
                   duration: Toast.undoDuration, in: controller)
    }
}

enum BookmarkEditor {
    static func edit(_ id: UUID, in controller: BrowserWindowController) {
        // Pins and favorites are shared by every window: a private one leaves their names alone.
        guard !controller.tabManager.isPrivate else { return }
        // A favorite has no row to type in; it's renamed in a small field on the page instead.
        if controller.sidebar.list.beginRenaming(bookmark: id) { return }
        guard let bookmark = Library.shared.bookmark(id) else { return }
        RenamePanel.show(title: bookmark.title, in: controller) { title in
            controller.libraryChange(Library.shared.isFavorite(id) ? String(localized: "Rename Favorite", comment: "Undo action name, shown in Edit › Undo.")
                                                                 : String(localized: "Rename Pinned Tab", comment: "Undo action name, shown in Edit › Undo.")) { Library.shared.updateBookmark(id, title: title) }
        }
    }
}

/// One field in a small Zigzag panel, for renaming something that has no row of its own (a favorite).
final class RenamePanel: FloatingPanelView, NSTextFieldDelegate {
    private let field = FilledField(placeholder: String(localized: "Name", comment: "Placeholder of the field that renames a favorite."))
    private let save = PillButton(title: String(localized: "Rename", comment: "Button that saves a favorite's new name."), style: .prominent)
    private var done: ((String) -> Void)?
    /// The name it opened with: left as it was, nothing is renamed.
    private var nameBefore = ""
    private var monitor: Any?
    private(set) static weak var current: RenamePanel?

    /// Puts away the one in this window, renaming nothing, as a click outside it does.
    static func close(in window: NSWindow?) {
        if let current, current.window === window { current.close(commit: false) }
    }

    static func show(title: String, in controller: BrowserWindowController, done: @escaping (String) -> Void) {
        controller.closeFloatingPanels()
        let card = controller.root.cardFrame
        // Never wider than the page it's over, in a small window or one side of a split.
        let width = min(Tokens.Dialog.width, card.width - Tokens.Space.x6)
        let panel = RenamePanel(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.controlHeight + Tokens.Space.x3 * 2))
        panel.done = done
        panel.field.stringValue = title
        panel.nameBefore = panel.name
        panel.field.field.delegate = panel
        panel.refreshSave()
        // Where the command bar opens, the other place you type a name.
        panel.frame.origin = NSPoint(x: round(card.midX - width / 2), y: card.minY + max(Tokens.Space.x12, floor(card.height * 0.18)))
        controller.root.overlay.addSubview(panel)
        panel.present()
        current = panel
        controller.window?.makeFirstResponder(panel.field.field)
        panel.field.field.currentEditor()?.selectAll(nil)
        panel.monitor = TouchPress.addMonitor(matching: [.keyDown, .leftMouseDown]) { [weak panel] event in
            guard let panel, event.window === panel.window else { return event }
            if event.type == .keyDown {
                // Mid-word in a Chinese or Japanese input method, Return and Esc belong to it.
                if (panel.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
                if event.keyCode == 53 { panel.close(commit: false); return nil }
                if event.keyCode == 36 || event.keyCode == 76 { panel.close(commit: true); return nil }
                return event
            }
            if !panel.bounds.contains(panel.convert(event.locationInWindow, from: nil)) { panel.close(commit: false) }
            return event
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        [field, save].forEach { addSubview($0) }
        save.onClick = { [weak self] _ in self?.close(commit: true) }
        onLayout = { [weak self] in
            guard let self else { return }
            let pad = Tokens.Space.x3, h = Tokens.Metric.controlHeight
            let bw = max(self.save.fittingWidth, Tokens.Dialog.minButtonWidth)
            self.save.frame = NSRect(x: self.bounds.width - pad - bw, y: (self.bounds.height - h) / 2, width: bw, height: h)
            self.field.frame = NSRect(x: pad, y: (self.bounds.height - h) / 2, width: self.save.frame.minX - pad * 2, height: h)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private var name: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A name is needed: with the field empty, Rename waits, and Return does nothing.
    fileprivate func refreshSave() { save.isEnabled = !name.isEmpty }

    func controlTextDidChange(_ obj: Notification) { refreshSave() }

    private func close(commit: Bool) {
        if commit, name.isEmpty { return }
        if Self.current === self { Self.current = nil }
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        if commit, name != nameBefore { done?(name) }
        done = nil
        giveKeyboardBack()
        dismiss()
    }
}

/// What picked rows do together. Each is one change, saved and shown once however many rows there are: one ⌘Z
/// takes it all back, and the rows stay picked after it, so the next action applies to the same ones.
extension BrowserWindowController {
    /// The tab of each picked tab row, the left half for a split.
    func markedTabRows(_ items: [SidebarItem]) -> [Tab] {
        items.compactMap { item in if case .tab(let id) = item { tabManager.tab(with: id) } else { nil } }
    }

    /// The tabs of the picked tab rows, both halves of a split, as closing its row closes both.
    func markedTabs(_ items: [SidebarItem]) -> [Tab] {
        markedTabRows(items).flatMap { tab in tabManager.panes(of: tab) }
    }

    /// The tabs a picked set closes with ⌘W: the picked tab rows, both halves of a split, and every tab of a picked
    /// tab group. A group's tabs stay out of the pick itself, because the row carries them, so they are added here.
    func markedCloseTabs(_ items: [SidebarItem]) -> [Tab] {
        var tabs: [Tab] = []
        var seen: Set<UUID> = []
        func add(_ row: Tab) {
            for tab in tabManager.panes(of: row) where seen.insert(tab.id).inserted { tabs.append(tab) }
        }
        for item in items {
            switch item {
            case .tab(let id):
                if let tab = tabManager.tab(with: id) { add(tab) }
            case .tabGroup(let id):
                for tab in tabManager.tabs(inGroup: id) { add(tab) }
            default:
                break
            }
        }
        return tabs
    }

    /// How many picked tab cards sit under another picked tab card. Delete removes the whole run either way. The
    /// title counts the run once, at its top picked tab.
    func pickedNestedTabCount(in cards: [BrowserWindowController.RemovalCard]) -> Int {
        let ids = Set(cards.filter(\.isTab).map(\.id))
        guard !ids.isEmpty else { return 0 }
        var count = 0
        for card in cards where card.isTab {
            var parent = tabManager.tab(with: card.id)?.parentID
            while let id = parent {
                if ids.contains(id) { count += 1; break }
                parent = tabManager.tab(with: id)?.parentID
            }
        }
        return count
    }

    /// The open pages behind a picked set's cards: a favourite, a pinned tile or row, every page of a pinned split or
    /// group, and a live folder's page. A split or group expands to all its open pages. Tabs are left out: their rows
    /// close. A plain folder's open pages on show come along. Only this window's pages count, so a private window
    /// unloads nothing another window has open.
    func pickedUnloadPages(_ items: [SidebarItem]) -> [Tab] {
        var ids: [UUID] = []
        for item in items {
            switch item {
            case .bookmark(let id):
                if let split = Library.shared.pinnedSplit(containing: id) { ids += split.ids }
                else if let group = Library.shared.pinnedGroup(containing: id) { ids += group.bookmarkIDs }
                else { ids.append(id) }
            case .folder(let id):
                guard let folder = Library.shared.folder(id) else { break }
                if folder.groupID != nil {
                    ids += folder.bookmarkIDs
                } else {
                    let inside = Set(Library.shared.allBookmarkIDs(inFolder: id))
                    ids += sidebar.list.itemOrder().compactMap { item -> UUID? in
                        if case .bookmark(let id) = item, inside.contains(id) { return id }
                        return nil
                    }
                }
            default:
                break
            }
        }
        var pages: [Tab] = []
        var seen = Set<UUID>()
        for id in ids {
            guard let tab = tabManager.bookmarkTab(for: id), seen.insert(tab.id).inserted else { continue }
            pages.append(tab)
        }
        return pages
    }

    /// The picked pins, one id per card: a pinned split or group counts once, and a live page is not a pin.
    private func pinnedCards(_ pins: [UUID]) -> [UUID] {
        var cards: [UUID] = []
        for id in pins where !Library.shared.isLivePage(id) && !Library.shared.isFavorite(id)
            && Library.shared.spaceID(ofBookmark: id) != nil {
            let card = Library.shared.pinnedSplit(containing: id)?.ids.first
                ?? Library.shared.pinnedGroup(containing: id)?.bookmarkIDs.first ?? id
            if !cards.contains(card) { cards.append(card) }
        }
        return cards
    }

    /// The pinned page of each picked pinned row, the left one for a pinned split.
    func markedPinRows(_ items: [SidebarItem]) -> [UUID] {
        items.compactMap { item in if case .bookmark(let id) = item { id } else { nil } }
    }

    /// The picked pinned rows that can be removed: a live folder's pages are its feed's, and a private window removes none.
    func removablePins(_ items: [SidebarItem]) -> [UUID] {
        tabManager.isPrivate ? [] : markedPinRows(items).filter { !Library.shared.isLivePage($0) }
    }

    /// The folder of each picked folder row.
    func markedFolderRows(_ items: [SidebarItem]) -> [UUID] {
        items.compactMap { item in if case .folder(let id) = item { id } else { nil } }
    }

    /// Every pinned page in these rows, all of a pinned split or group.
    func markedPinPages(_ pins: [UUID]) -> [UUID] {
        pins.flatMap { id in Library.shared.pinnedSplit(containing: id).map(\.ids) ?? [id] }
    }

    /// The picked pinned rows and the ones on show in a picked folder, which carries them, in list order.
    func markedPinRowsAndFolders(_ items: [SidebarItem]) -> [UUID] {
        let pins = markedPinRows(items)
        let inside = Set(markedFolderRows(items).flatMap { Library.shared.allBookmarkIDs(inFolder: $0) }).subtracting(pins)
        let shown = markedPinRows(sidebar.list.itemOrder()).filter(inside.contains)
        return shown.isEmpty ? pins : markedPinRows(sidebarOrdered(items + shown.map { .bookmark($0) }))
    }

    func unpinMarked(_ pins: [UUID]) {
        guard !tabManager.isPrivate else { return }
        var pages: [Tab] = []
        pageChange(String(localized: "Unpin Tabs", comment: "Undo action name, shown in Edit › Undo."), puttingBack: true) { [tabManager] in
            pages = []
            // Each comes down to the top of the tabs, the last first, so they keep their order.
            Library.shared.together { for id in pins.reversed() { if let tab = tabManager.unbookmark(id, toIndex: 0) { pages.append(tab) } } }
        }
        sidebar.list.mark(pages: pages)
    }

    /// Several tabs pinned at once, each through `SavePath.save`, so a picked row lands where the star and ⌘D do.
    func pinMarked(_ tabs: [Tab]) {
        Tutorial.complete("pin")
        pageChange(String(localized: "Pin Tabs", comment: "Undo action name, shown in Edit › Undo.")) { [tabManager] in
            Library.shared.together {
                for tab in tabs where tab.bookmarkID == nil {
                    guard let page = SavePath.Page(tab: tab) else { continue }
                    _ = SavePath.save(page, to: SavePath.quickPlace(in: tab.spaceID), in: tabManager)
                }
            }
        }
        sidebar.list.mark(pages: tabs)
    }

    /// Into a folder of this space (nil: a new one, named right away), the tabs among them pinned first and the picked
    /// folders moved whole, each with what is inside it.
    func fileMarked(_ items: [SidebarItem], in folder: UUID?) {
        guard !tabManager.isPrivate else { return }
        let space = tabManager.currentSpaceID
        var ids: [UUID] = []
        var movedFolders: [UUID] = []
        var made: BookmarkFolder?
        pageChange(folder == nil ? String(localized: "New Folder", comment: "Undo action name, shown in Edit › Undo.") : String(localized: "Add to Folder", comment: "Undo action name, shown in Edit › Undo.")) { [self] in
            Library.shared.together {
                ids = pinnedIDs(for: items)
                let folders = markedFolderRows(items)
                let target: UUID?
                if let folder {
                    target = folder
                } else {
                    made = Library.shared.addFolder(named: String(localized: "New Folder", comment: "Name a new folder of pinned tabs gets, until it's renamed."), with: ids, in: space)
                    target = made?.id
                }
                for id in ids {
                    if let target { Library.shared.setFolder(of: id, to: target) }
                }
                guard let target else { return }
                for id in folders where id != target && !Library.shared.subfolderIDs(of: id).contains(target) {
                    Library.shared.moveFolder(id, to: Int.max, in: space, parent: .some(target))
                    movedFolders.append(id)
                }
            }
        }
        if let made { revealNewFolder(made.id) }
        sidebar.list.mark(pins: ids, folders: movedFolders)
    }

    /// Into the favorites, in order. They leave the list for the grid, so nothing stays picked.
    func favoriteMarked(_ items: [SidebarItem]) {
        guard !tabManager.isPrivate else { return }
        pageChange(String(localized: "Add to Favorites", comment: "Undo action name, shown in Edit › Undo.")) { [tabManager] in
            Library.shared.together {
                for item in items {
                    switch item {
                    case .tab(let id): if let tab = tabManager.tab(with: id) { tabManager.favoriteTab(tab) }
                    case .bookmark(let id):
                        Library.shared.makeFavorite(id, in: tabManager.profile.id)
                        tabManager.bookmarkTab(for: id)?.isFavorite = true
                    default: break
                    }
                }
            }
        }
    }

    /// Into another space, tabs and pinned pages each at the top of their own section there, in order. They leave
    /// the list on show, so a toast says where they went, with Undo, as moving one tab does.
    func moveMarked(_ items: [SidebarItem], to spaceID: UUID) {
        guard let name = Library.shared.space(spaceID)?.name else { return }
        let pins = markedPinRows(items)
        let groups = items.flatMap { item -> [Tab] in
            guard case .tabGroup(let id) = item else { return [] }
            return groupOpenPages(id, from: self)
        }
        let open = markedTabs(items) + groups + tabManager.loadedKept(markedPinPages(pins))
        confirmProfileCrossing(open, to: spaceID) { [weak self] in self?.moveMarkedNow(items, pins: pins, to: spaceID, name: name) }
    }

    private func moveMarkedNow(_ items: [SidebarItem], pins: [UUID], to spaceID: UUID, name: String) {
        let movesGroup = items.contains { if case .tabGroup = $0 { true } else { false } }
        pageChange(String(localized: "Move to Space", comment: "Undo action name, shown in Edit › Undo."),
                   checkingGroupFold: movesGroup) { [tabManager] in
            // The library's change inside, so the pinned pages have gone too when the next tab is chosen.
            tabManager.leaveTogether {
                Library.shared.together {
                    for item in items.reversed() {
                        switch item {
                        case .tab(let id):
                            if let tab = tabManager.tab(with: id) { tabManager.moveTabToSpace(tab, spaceID: spaceID, at: 0) }
                        case .tabGroup(let id):
                            tabManager.moveGroup(id, to: 0, in: spaceID)
                        default: break
                        }
                    }
                    var at = 0
                    for id in pins {
                        Library.shared.moveBookmark(id, to: at, in: spaceID)
                        at += Library.shared.pinnedSplit(containing: id)?.ids.count ?? 1
                    }
                }
            }
        }
        toastMoved(items, to: spaceID, name: name)
    }

    /// Takes pinned pages out of the sidebar, open ones asking first. ⌘Z (or Undo on the toast) puts them back. Open
    /// ones with changes they may lose ask first, unless `asking` is false (they already did).
    func removePinnedWithUndo(_ pins: [UUID], asking: Bool = true) {
        // A live folder's page belongs to its feed: it never comes out of the sidebar as a pin.
        let cards = pinnedCards(pins).map { BrowserWindowController.RemovalCard(id: $0, isFavorite: false) }
        guard !tabManager.isPrivate, !cards.isEmpty else { return }
        if asking {
            let pages = cards.flatMap { card -> [Tab] in
                let ids = Library.shared.pinnedSplit(containing: card.id)?.ids
                    ?? Library.shared.pinnedGroup(containing: card.id)?.bookmarkIDs ?? [card.id]
                return ids.compactMap(tabManager.bookmarkTab(for:))
            }
            askToLeave(pages) { [weak self] in self?.removePinnedWithUndo(pins, asking: false) }
            return
        }
        let name = SidebarMenus.removalTitle(for: cards)
        pageChange(name, puttingBack: true) { [tabManager] in BrowserWindowController.removeCards(cards, in: tabManager) }
        let total = cards.reduce(0) { total, card in
            total + (Library.shared.pinnedSplit(containing: card.id)?.ids.count
                     ?? Library.shared.pinnedGroup(containing: card.id)?.bookmarkIDs.count ?? 1)
        }
        let what = total == 1 ? String(localized: "Removed 1 pinned page", comment: "Toast")
            : String(localized: "Removed \(total) pinned pages", comment: "Toast after removing several pinned pages")
        Toast.show(what, symbol: "pin.slash",
                   action: undoButton(for: name) { $0.sayLibraryChanged() },
                   duration: Toast.undoDuration, in: self)
    }

    /// ⌘W on picked rows and cards: the picked tabs close, with the count and Undo; every picked card's open pages
    /// unload and the cards stay. A pinned split or group unloads all its open pages.
    func closeMarked(_ items: [SidebarItem]) {
        let tabs = markedCloseTabs(items)
        let pages = pickedUnloadPages(items)
        // Folders and pinned pages with nothing open.
        if tabs.isEmpty, pages.isEmpty { AlertSound.beep(); return }
        if tabs.isEmpty { closeManyWithUndo(pages); return }
        closeManyWithUndo(pages + tabs) { [weak self] in self?.showClosedToast(tabs.count) }
    }

    /// What ⌘W closes or unloads with these rows and cards picked, for the File menu to say: the picked tab rows and
    /// every open page behind the picked cards. A picked group counts every tab it closes.
    func closingCount(_ items: [SidebarItem]) -> Int {
        markedCloseTabs(items).count + pickedUnloadPages(items).count
    }

    // MARK: Groups of tabs (#209)

    /// New group from these tabs (a split's row brings its other pages), renamed in place.
    func groupWithUndo(_ tabs: [Tab]) {
        var made: UUID?
        pageChange(String(localized: "New Group", comment: "Undo action name, shown in Edit › Undo.")) { [tabManager] in
            made = tabManager.makeGroup(with: tabs, name: String(localized: "New Group", comment: "Name a new group of tabs gets, until it's renamed."))
        }
        sidebar.list.clearMarks()
        guard let made else { return }
        sidebar.list.reload(animated: true)
        DispatchQueue.main.async { [weak self] in self?.sidebar.list.renameGroup(made) }
    }

    /// Into a group (nil: out of theirs), after its last tab.
    func setGroupWithUndo(of tabs: [Tab], to group: UUID?) {
        pageChange(group == nil ? String(localized: "Remove from Group", comment: "Undo action name, shown in Edit › Undo.")
                   : String(localized: "Add to Group", comment: "Undo action name, shown in Edit › Undo.")) { [tabManager] in
            for tab in tabs { tabManager.setGroup(of: tab, to: group) }
        }
    }

    /// Ungroup: the group goes, tabs stay.
    func ungroupWithUndo(_ id: UUID) {
        pageChange(String(localized: "Ungroup", comment: "Undo action name, shown in Edit › Undo.")) { [tabManager] in tabManager.ungroup(id) }
    }

    /// Closes every tab in the group, whole splits; ⌘Z (or the toast's Undo) restores them with the group.
    func closeGroupWithUndo(_ id: UUID) {
        closeManyWithUndoToast(tabManager.tabs(inGroup: id).flatMap(tabManager.panes(of:)).reduce(into: [Tab]()) { all, tab in
            if !all.contains(where: { $0 === tab }) { all.append(tab) }
        })
    }

    /// ⌘⌫ on picked rows and cards: the cards go, each open page closes, and no tab takes their place.
    func listDelete(_ items: [SidebarItem]) {
        let picked = pickedSidebarItems(with: items)
        let cards = pickedDeleteCards(in: picked)
        let title = SidebarMenus.deleteTitle(for: cards, nestedTabs: pickedNestedTabCount(in: cards))
        deleteCardsWithUndo(cards, title: title)
    }
}

/// The item-menu entry points kept under their item-kind names for callers and tests.
extension SidebarMenus {
    static func favoriteMenu(for favorite: Bookmark, controller: BrowserWindowController) -> NSMenu {
        itemMenu(for: .pinned(favorite.id), controller: controller)
    }

    static func bookmarkMenu(for bookmark: Bookmark, controller: BrowserWindowController) -> NSMenu {
        itemMenu(for: .pinned(bookmark.id), controller: controller)
    }

    static func tabMenu(for tab: Tab, controller: BrowserWindowController) -> NSMenu {
        itemMenu(for: .tab(tab.id), controller: controller)
    }
}
