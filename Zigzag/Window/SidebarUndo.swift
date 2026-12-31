import AppKit
import WebKit

/// ⌘Z for everything you do in the sidebar. Each action registers its own inverse, and the inverse registers the redo.
extension BrowserWindowController {
    /// Routes ⌘Z: text fields keep their own undo; in a page, the last step goes, its typing or the sidebar's.
    func handleUndoKey(redo: Bool) -> Bool {
        let responder = window?.firstResponder
        if responder is NSText { return false }
        let page = responder.flatMap { sequence(first: $0, next: \.nextResponder).lazy.compactMap { $0 as? PageUndo }.first }
        let undo = page?.undoSteps(redo: redo) ?? sidebarUndo
        guard redo ? undo.canRedo : undo.canUndo else { return false }
        redo ? undo.redo() : undo.undo()
        return true
    }

    /// The window whose ⌘Z takes changes made from elsewhere (settings, menus without a window).
    static var undoTarget: BrowserWindowController? { WindowManager.shared.keyController ?? WindowManager.shared.controllers.first }

    /// A change made from outside any browser window (Settings): undoable from the front one, made all the same
    /// when there's none.
    static func changeLibrary(_ name: String, _ change: () -> Void) {
        if let undoTarget { undoTarget.libraryChange(name, change) } else { change() }
    }

    /// Runs a change to spaces, bookmarks or favorites; ⌘Z puts the library back exactly as it was.
    func libraryChange(_ name: String, _ change: () -> Void) {
        let before = Library.shared.snapshot
        change()
        registerLibraryUndo(name, restoring: before, redo: Library.shared.snapshot)
    }

    /// For changes made step by step (the space editor): one ⌘Z back to `before`. `space`: the step is New Space's, to
    /// go with it if it's called off.
    func recordLibraryUndo(_ name: String, before: Library.Snapshot, of space: NewSpace? = nil) {
        registerLibraryUndo(name, restoring: before, redo: Library.shared.snapshot, of: space)
    }

    private func registerLibraryUndo(_ name: String, restoring before: Library.Snapshot, redo after: Library.Snapshot, of space: NewSpace? = nil) {
        let target: AnyObject = space ?? self
        // The undo manager doesn't hold its target: the step itself holds `space`.
        sidebarUndo.registerUndo(withTarget: target) { [weak self] _ in
            // Changed since (an import, another window): putting back the old copy would undo those too.
            guard let self, libraryUnchanged(since: after) else { return }
            Self.closeTabs(inSpacesGoneFrom: before)
            Library.shared.restore(before, undoing: after)
            registerLibraryUndo(name, restoring: after, redo: before, of: space)
        }
        sidebarUndo.setActionName(name)
    }

    /// Undoing New Space takes the space away: the tabs opened in it since close first, the way closing any tab
    /// does, so ⇧⌘T still brings each one back.
    static func closeTabs(inSpacesGoneFrom snapshot: Library.Snapshot) {
        let gone = Set(Library.shared.spaces.map(\.id)).subtracting(snapshot.spaceIDs)
        for window in WindowManager.shared.controllers {
            for id in gone { window.tabManager.close(window.tabManager.tabs(in: id)) }
        }
    }

    /// Whether the library is still as a change left it; if not, says why ⌘Z did nothing.
    func libraryUnchanged(since snapshot: Library.Snapshot) -> Bool {
        guard Library.shared.snapshot != snapshot else { return true }
        sayLibraryChanged()
        return false
    }

    /// Why ⌘Z did nothing: the library changed since.
    func sayLibraryChanged() {
        Toast.show(String(localized: "Can’t undo: spaces or pinned tabs have changed since then", comment: "Toast when ⌘Z can't take back a change because the sidebar changed since."), symbol: "arrow.uturn.backward", duration: 2.5, in: self)
    }

    /// Runs a change to tabs, pinned pages or favorites. ⌘Z puts the library and this window's tabs back exactly as
    /// they were (the same pages, names and places, open or not); ⇧⌘Z does the change again.
    /// `puttingBack`: the change only takes pinned pages or folders away, and ⌘Z puts back just those, whatever else
    /// changed in the library since.
    func pageChange(_ name: String, puttingBack: Bool = false, closingPins: [UUID] = [], checkingGroupFold: Bool = false,
                    checkingNestedFold: Set<UUID> = [], _ change: @escaping () -> Void) {
        // One step of a bigger change: the outer one records it all.
        if isInPageChange { change(); return }
        let before = (library: Library.shared.snapshot, tabs: tabManager.arrangement)
        isInPageChange = true
        change()
        isInPageChange = false
        let after = (library: Library.shared.snapshot, tabs: tabManager.arrangement)
        guard before.library != after.library || !before.tabs.isSame(as: after.tabs) else { return }
        if puttingBack {
            registerPutBack(name, before: before, after: after, closingPins: closingPins, change)
        } else {
            registerPageUndo(name, before: before, after: after, closingPins: closingPins, checkingGroupFold: checkingGroupFold,
                             checkingNestedFold: checkingNestedFold, change)
        }
    }

    private func registerPageUndo(_ name: String, before: (library: Library.Snapshot, tabs: TabManager.Arrangement),
                                  after: (library: Library.Snapshot, tabs: TabManager.Arrangement),
                                  closingPins: [UUID], checkingGroupFold: Bool = false, checkingNestedFold: Set<UUID> = [],
                                  _ change: @escaping () -> Void) {
        sidebarUndo.registerUndo(withTarget: self) { controller in
            guard controller.libraryUnchanged(since: after.library), controller.tabsUnchanged(since: after.tabs) else { return }
            Library.shared.restore(before.library, undoing: after.library)
            controller.tabManager.restore(before.tabs, undoing: after.tabs)
            // As ⌘Z left things: a page it opened again is a new tab.
            let restored = (library: Library.shared.snapshot, tabs: controller.tabManager.arrangement)
            controller.clearCardPick()
            controller.sidebarUndo.registerUndo(withTarget: controller) { controller in
                guard controller.libraryUnchanged(since: restored.library), controller.tabsUnchanged(since: restored.tabs) else { return }
                // `change` holds the tabs it was made with: with one closed and back as another, what it did is put back.
                guard !controller.tabManager.canRepeat(from: before.tabs, to: after.tabs) else {
                    controller.tabManager.forgetUndone(from: before.tabs, to: after.tabs)
                    controller.pageChange(name, closingPins: closingPins, checkingGroupFold: checkingGroupFold, checkingNestedFold: checkingNestedFold, change)
                    return
                }
                Library.shared.restore(after.library, undoing: before.library)
                controller.tabManager.redo(after.tabs, undoing: before.tabs)
                controller.registerPageUndo(name, before: before, after: after, closingPins: closingPins, checkingGroupFold: checkingGroupFold,
                                            checkingNestedFold: checkingNestedFold, change)
            }
            controller.sidebarUndo.setActionName(name)
            controller.checkFolds(restored.tabs, groups: checkingGroupFold, nested: checkingNestedFold)
            controller.askBeforeRemoving(closingPins, requiring: restored.library, tabs: restored.tabs)
        }
        sidebarUndo.setActionName(name)
        checkFolds(after.tabs, groups: checkingGroupFold, nested: checkingNestedFold)
        askBeforeRestoring(before.tabs, undoing: after.tabs, requiring: after.library)
    }

    private func checkFolds(_ tabs: TabManager.Arrangement, groups: Bool, nested: Set<UUID>) {
        guard groups || !nested.isEmpty else { return }
        sidebarUndo.checkBeforeReplay { [weak self] in
            guard let self else { return true }
            // Stale moves go through the usual undo handler, which tells the user what changed.
            guard tabManager.isUnchanged(since: tabs) else { return true }
            guard !tabManager.isUnchanged(since: tabs, checkingGroupFold: groups, checkingNestedFold: nested) else { return true }
            sayTabsChanged()
            return false
        }
    }

    private func registerPutBack(_ name: String, before: (library: Library.Snapshot, tabs: TabManager.Arrangement),
                                 after: (library: Library.Snapshot, tabs: TabManager.Arrangement), closingPins: [UUID],
                                 _ change: @escaping () -> Void) {
        // Tabs count only when the change moved some (Unpin, a page closed with its pin).
        let movedTabs = !before.tabs.isSame(as: after.tabs)
        sidebarUndo.registerUndo(withTarget: self) { controller in
            guard !movedTabs || controller.tabsUnchanged(since: after.tabs) else { return }
            Library.shared.putBack(before.library, removedBy: after.library)
            if movedTabs { controller.tabManager.restore(before.tabs, undoing: after.tabs) }
            let restored = controller.tabManager.arrangement
            controller.sidebarUndo.registerUndo(withTarget: controller) { controller in
                guard !movedTabs || controller.tabsUnchanged(since: restored) else { return }
                if movedTabs { controller.tabManager.forgetUndone(from: before.tabs, to: after.tabs) }
                controller.pageChange(name, puttingBack: true, closingPins: closingPins, change)
            }
            controller.sidebarUndo.setActionName(name)
            controller.askBeforeRemoving(closingPins, tabs: movedTabs ? restored : nil)
        }
        sidebarUndo.setActionName(name)
        if movedTabs { askBeforeRestoring(before.tabs, undoing: after.tabs) }
    }

    /// A pin may have been closed when removed and opened for the first time after Undo.
    private func askBeforeRemoving(_ ids: [UUID], requiring library: Library.Snapshot? = nil, tabs: TabManager.Arrangement?) {
        guard !ids.isEmpty else { return }
        askBeforeReplay(requiring: library, tabs: tabs) { manager in
            ids.compactMap(manager.bookmarkTab(for:))
        }
    }

    /// An unpin can open pages that weren't there before. Ask before restoring either the folder or the tabs.
    private func askBeforeRestoring(_ before: TabManager.Arrangement, undoing after: TabManager.Arrangement, requiring library: Library.Snapshot? = nil) {
        guard after.openedPages(since: before) else { return }
        askBeforeReplay(requiring: library, tabs: after) { $0.pagesClosedByRestoring(before, undoing: after) }
    }

    private func askBeforeReplay(requiring library: Library.Snapshot?, tabs: TabManager.Arrangement?,
                                 closing: @escaping (TabManager) -> [Tab]) {
        sidebarUndo.confirmBeforeReplay { [weak self] proceed in
            guard let self else { return }
            // Let the normal replay guard explain an invalid step without asking a page to leave.
            if let library, library != Library.shared.snapshot { proceed(); return }
            if let tabs, !tabManager.isUnchanged(since: tabs) { proceed(); return }
            let pages = closing(tabManager)
            askToLeave(pages) { [weak self] in
                guard let self, closing(tabManager).elementsEqual(pages, by: { $0 === $1 }) else { return }
                proceed()
            }
        }
    }

    /// Whether this window's tabs are still as a change left them; if not, says why ⌘Z did nothing.
    private func tabsUnchanged(since arrangement: TabManager.Arrangement) -> Bool {
        guard !tabManager.isUnchanged(since: arrangement) else { return true }
        sayTabsChanged()
        return false
    }

    /// Why ⌘Z or a toast's Undo did nothing: the tabs changed since.
    func sayTabsChanged() {
        Toast.show(String(localized: "Can’t undo: tabs have changed since then", comment: "Toast when ⌘Z can't take back a change because the tabs changed since."), symbol: "arrow.uturn.backward", duration: 2.5, in: self)
    }

    /// The Undo button of a toast that says what the change named `name` just did. It takes back that change alone: never
    /// an older one of the same name, nor what was done since, and then it says so with `changed`. Nil if nothing was
    /// recorded to take back.
    func undoButton(for name: String, changed: @escaping (BrowserWindowController) -> Void = { $0.sayTabsChanged() }) -> (title: String, run: () -> Void)? {
        let undo = sidebarUndo, step = undo.newest
        guard undo.newestName == name else { return nil }
        return (String(localized: "Undo", comment: "Button in a toast: takes back what was just done."), { [weak self] in
            guard let self else { return }
            if undo.canUndo, undo.step(redo: false) == step {
                undo.undo()
            } else if undo.step(redo: true) != step {
                // Not one ⌘Z took back already.
                changed(self)
            }
        })
    }

    // MARK: Split view

    func splitWithUndo(_ tab: Tab, with other: Tab, otherOnRight: Bool = true, vertical: Bool = false) {
        guard tabManager.canSplit(tab, with: other) else { return }
        pageChange(String(localized: "Split View", comment: "Undo action name, shown in the Edit menu as Undo Split View.")) { [tabManager] in
            tabManager.makeSplit(tab, with: other, otherOnRight: otherOnRight, vertical: vertical)
        }
    }

    /// `page` beside `current`, the page you're on, as `TabManager.beside` has it (Open in Split View; `growing`: New
    /// Split View, #931). A kept page not loaded yet opens as part of the change. One ⌘Z.
    func openBeside(_ page: TabManager.RowPage, _ current: Tab, growing: Bool = false) {
        switch tabManager.beside(page, current, growing: growing) {
        case .pair:
            switch tabManager.resolved(page) {
            case .tab(let id): if let tab = tabManager.tab(with: id) { splitWithUndo(current, with: tab) }
            case .pinned(let id): if let mark = Library.shared.bookmark(id) { splitWithUndo(current, withBookmark: mark) }
            }
        case .join: dropOnMiddle(page, onto: .tab(current.id), onRight: true)
        case nil: break
        }
    }

    func dropOnMiddle(_ page: TabManager.RowPage, onto target: TabManager.RowPage, onRight: Bool) {
        dropOnMiddle(page, onto: target, at: .half(onRight: onRight))
    }

    /// A page let go on another's row or tile, or beside it on the page area, wherever each is kept
    /// (`TabManager.middleDrop`): the two side by side, or the page joins the split there. One ⌘Z.
    func dropOnMiddle(_ page: TabManager.RowPage, onto target: TabManager.RowPage, at spot: TabManager.DropSpot, aside before: Bool = false) {
        guard tabManager.middleDrop(page, onto: target, at: spot) != nil else { return }
        askCrossing(loadedAlone(page, asTab: tabManager.resolved(target).isTab), to: tabManager.space(of: target)) { [weak self] in
            self?.pageChange(String(localized: "Split View", comment: "Undo action name, shown in the Edit menu as Undo Split View.")) {
                self?.tabManager.dropOnMiddle(page, onto: target, at: spot, aside: before)
            }
        }
    }

    /// The loaded pages that move with the page without the rest of its split (`TabManager.loadedKept`).
    private func loadedAlone(_ page: TabManager.RowPage, asTab: Bool) -> [Tab] {
        if case .pinned(let id) = tabManager.resolved(page) { return tabManager.loadedKept([id], asTab: asTab) }
        return tabManager.liveTab(of: page).map { [$0] } ?? []
    }

    /// Asks before loaded pages go to a space on another profile (`confirmProfileCrossing`), then runs `change`. Every
    /// move, join and pull-out of an item asks here, once: a step of a bigger change was asked for with it.
    func askCrossing(_ pages: [Tab], to space: UUID?, then change: @escaping () -> Void) {
        guard let space, !isInPageChange, !isCrossingAnswered else { change(); return }
        confirmProfileCrossing(pages, to: space) { [weak self] in
            self?.isCrossingAnswered = true
            change()
            self?.isCrossingAnswered = false
        }
    }

    /// A pinned page beside `tab`; not loaded yet, it opens as part of the change, so ⌘Z puts it back unloaded.
    func splitWithUndo(_ tab: Tab, withBookmark bookmark: Bookmark) {
        pageChange(String(localized: "Split View", comment: "Undo action name, shown in the Edit menu as Undo Split View.")) { [tabManager] in
            let other = tabManager.pageTab(for: bookmark)
            if tabManager.canSplit(tab, with: other) { tabManager.makeSplit(tab, with: other) }
        }
    }

    /// Ends a split, showing `keep` (or the tab itself) on its own. A pinned split ends too: both pages stay pinned,
    /// no longer a pair.
    func unsplitWithUndo(_ tab: Tab, keep: Tab? = nil) {
        guard tabManager.split(for: tab) != nil else { return }
        pageChange(String(localized: "Separate Tabs", comment: "Undo action name, shown in the Edit menu as Undo Separate Tabs.")) { [tabManager] in
            if let keep { tabManager.unsplit(tab, keep: keep) } else { tabManager.unsplit(tab) }
            if let id = tab.bookmarkID { Library.shared.removePinnedSplit(containing: id) }
        }
    }

    /// A pane dragged by its strip to another place in its group (#160). One ⌘Z puts every pane back where it was.
    func rearrangeWithUndo(_ tab: Tab, _ move: PaneMove.Kind) {
        guard let before = tabManager.split(for: tab), let after = before.moving(tab.id, move),
              tabManager.rearrange(before, to: after) else { return }
        registerRearrangeUndo(from: after, to: before)
    }

    /// Stack Vertically or Side by Side for the split of two `tab` is in; a kept split keeps the direction. One ⌘Z
    /// puts the split, and the layout kept for it, back as they were.
    func toggleSplitOrientationWithUndo(_ tab: Tab) {
        guard let before = tabManager.split(for: tab) else { return }
        tabManager.toggleSplitOrientation(for: tab)
        guard let after = tabManager.split(for: tab), after != before else { return }
        registerRearrangeUndo(from: after, to: before, name: Self.orientationTitle(vertical: before.vertical))
    }

    /// The two pages of `tab`'s split trade places; one ⌘Z puts them back, and the steps before it still find the split.
    func swapSplitWithUndo(_ tab: Tab) {
        guard let before = tabManager.split(for: tab) else { return }
        tabManager.swapSplit(for: tab)
        guard let after = tabManager.split(for: tab), after != before else { return }
        registerRearrangeUndo(from: after, to: before, name: PaneHeaderView.swapTitle(vertical: before.vertical))
    }

    /// What turning a split of two does next: the menu bar's item, and the change's name in Edit › Undo.
    static func orientationTitle(vertical: Bool) -> String {
        vertical ? String(localized: "Side by Side", comment: "Menu bar item: lays the split view's two pages side by side.")
            : String(localized: "Stack Vertically", comment: "Menu bar item: stacks the split view's two pages one above the other.")
    }

    /// The page a pinned page or favorite wandered to becomes a tab of its own; the kept page stays, unloaded. One ⌘Z
    /// puts the page back in it, and in its split.
    func detachWithUndo(_ bookmarkID: UUID) {
        guard let place = tabManager.place(of: .pinned(bookmarkID)) else { return }
        pageChange(SidebarMenus.ItemWords(place: place).detach) { [tabManager] in tabManager.separateBookmarkTab(bookmarkID) }
    }

    private func registerRearrangeUndo(from now: TabManager.SplitPair, to target: TabManager.SplitPair, name: String = moveTabName) {
        sidebarUndo.registerUndo(withTarget: self) { controller in
            // The group changed since (a pane closed, another came in): nothing to put back.
            guard controller.tabManager.rearrange(now, to: target) else {
                controller.sayTabsChanged()
                return
            }
            controller.registerRearrangeUndo(from: target, to: now, name: name)
        }
        sidebarUndo.setActionName(name)
    }

    static var moveTabName: String { String(localized: "Move Tab", comment: "Undo action name, shown in the Edit menu as Undo Move Tab.") }

    /// A pane dragged by its strip onto a sidebar's tab list: it leaves its group, which closes up, and is a tab of
    /// its own there, as a tab dragged into the list lands. Another window's list: it leaves the group here and moves
    /// to that window as a tab moved there does (#167), whose ⌘Z sends it back; ⌘Z here then puts it back in the group.
    /// A pinned page or favorite leaves its kept split and lands as its own row would: pinned there, or a tab among
    /// the tabs.
    func movePaneToList(_ tab: Tab, of target: BrowserWindowController, at place: (section: SidebarListView.Section, index: Int, folder: UUID?),
                        joining group: UUID? = nil) {
        guard canMovePane(tab, toListOf: target) else { return }
        guard target !== self else {
            pullOut(.tab(tab.id), toListAt: place, joining: group)
            return
        }
        guard !tabManager.isPrivate, !target.tabManager.isPrivate else { return }
        target.window?.makeKeyAndOrderFront(nil)
        target.confirmProfileCrossing([tab], to: target.tabManager.currentSpaceID) { [weak self, weak target] in
            guard let self, let target else { return }
            self.leaveSplit(.tab(tab.id))
            self.move([tab], to: target, at: place.index, joining: group)
        }
    }

    /// Whether the page can be pulled out of its split or group: it's in one, and a private window leaves what's
    /// kept as it is.
    func canPullOut(_ page: TabManager.RowPage) -> Bool {
        let page = tabManager.resolved(page)
        guard let place = tabManager.place(of: page), place == .tabs || !tabManager.isPrivate else { return false }
        return Library.shared.pinnedSplit(containing: page.id) != nil || tabManager.liveTab(of: page).map { tabManager.split(for: $0) != nil } ?? false
    }

    /// One page pulled out of its split or group: the rest close up as Remove from Split View leaves them, and
    /// `land` puts the page, an item on its own now, where it was let go, in `space`. `asTab`: a favorite is a tab
    /// there. One ⌘Z.
    func pullOut(_ page: TabManager.RowPage, to space: UUID?, asTab: Bool = false, then land: @escaping (TabManager.RowPage) -> Void) {
        let page = tabManager.resolved(page)
        guard canPullOut(page) else { return }
        askCrossing(loadedAlone(page, asTab: asTab), to: space) { [weak self] in
            self?.pageChange(Self.moveTabName) {
                guard let tabManager = self?.tabManager else { return }
                // Pulled off the screen, the rest of its group stays there.
                let onScreen = tabManager.isOnScreen(page)
                if let rest = tabManager.leaveSplit(page), onScreen { tabManager.select(rest) }
                land(page)
            }
        }
    }

    /// A page pulled out and let go on this window's list, at a place counted with the page still where it was: a
    /// row of its own there, pinned among the pinned pages or a tab among the tabs, in the `group` the line was set in to.
    func pullOut(_ page: TabManager.RowPage, toListAt place: (section: SidebarListView.Section, index: Int, folder: UUID?),
                 joining group: UUID? = nil) {
        let space = tabManager.currentSpaceID
        // The list counted a pinned page where it sat in its split; once out, the place after it is one less.
        let was: Int? = if case .pinned(let id) = tabManager.resolved(page) { Library.shared.bookmarks(in: space).firstIndex { $0.id == id } } else { nil }
        pullOut(page, to: space, asTab: place.section == .tabs) { [self] page in
            switch place.section {
            case .bookmarks:
                let index = was.map { place.index > $0 ? place.index - 1 : place.index } ?? place.index
                move(page, to: place.folder == nil ? .pinned : .folder, folder: place.folder, at: TabManager.ItemLanding(space: space, index: index, alone: true))
            case .tabs:
                var index = place.index
                // A tab's place was counted with it still in the list; a move counts without.
                if case .tab(let id) = page, let tab = tabManager.tab(with: id), tab.spaceID == space,
                   let at = tabManager.tabs(in: space).firstIndex(where: { $0 === tab }), at < index { index -= 1 }
                move(page, to: .tabs, at: TabManager.ItemLanding(space: space, index: index, grouping: group.map { .into($0) } ?? .fit))
            }
        }
    }

    /// A pane dragged by its strip out of every window: its page alone opens in a new window where it was let go, as
    /// ⌥-dragged out by its part of the row or tile (`openInNewWindow`).
    func movePaneToNewWindow(_ tab: Tab, at screenPoint: NSPoint) {
        guard canMovePaneOut(tab) else { return }
        openInNewWindow(.tab(tab.id), alone: true, at: screenPoint)
    }

    // MARK: Names and icons

    /// A tab's own name (nil: its page's title again). ⌘Z finds the tab by its id, closed and reopened since or not.
    func renameWithUndo(_ tab: Tab, to name: String?) {
        let before = tab.customTitle
        // Closed while its name was typed: a step here would sit on top of the one that brings it back.
        guard before != name, !tab.isClosed else { return }
        tab.customTitle = name
        let id = tab.id
        sidebarUndo.registerUndo(withTarget: self) { controller in
            guard let tab = controller.tabManager.tabNow(id) else { return }
            controller.renameWithUndo(tab, to: before)
        }
        sidebarUndo.setActionName(String(localized: "Rename Tab", comment: "Undo action name, shown in the Edit menu as Undo Rename Tab."))
    }

    /// A tab's own icon (nil: its site's again). ⌘Z finds the tab by its id, so a tab closed since is left alone.
    func setIconWithUndo(_ icon: String?, for tab: Tab) {
        let before = tab.customIcon
        guard before != icon else { return }
        tab.customIcon = icon
        // Save with the session now, not only on the next change.
        onStateChange?()
        let id = tab.id
        sidebarUndo.registerUndo(withTarget: self) { controller in
            guard let tab = controller.tabManager.tabNow(id) else { return }
            controller.setIconWithUndo(before, for: tab)
        }
        sidebarUndo.setActionName(Self.changeIconName)
    }

    /// A pinned page's or favorite's icon (nil: its site's again).
    func setIconWithUndo(_ icon: String?, forBookmark id: UUID) {
        guard !tabManager.isPrivate, let bookmark = Library.shared.bookmark(id), bookmark.icon != icon else { return }
        libraryChange(Self.changeIconName) { Library.shared.setIcon(icon, forBookmark: id) }
    }

    static var changeIconName: String { String(localized: "Change Icon", comment: "Undo action name, shown in the Edit menu as Undo Change Icon.") }

    // MARK: Moving an item

    /// An item, its split or group whole, to a place (`folder`: which one, for `.folder`) or to another spot in the
    /// place it's in. The one move behind the menus, the keys and every drop: `landing` is where a drop put it, nil
    /// for a menu's item. One ⌘Z.
    /// `done` runs once it has moved, not when the question was turned down.
    func move(_ page: TabManager.RowPage, to place: TabManager.ItemPlace, folder: UUID? = nil, at landing: TabManager.ItemLanding? = nil,
              then done: (() -> Void)? = nil) {
        guard let from = tabManager.place(of: page), from != place || place == .folder || landing != nil else { return }
        // Kept pages are every window's: a private one only moves its tabs among themselves.
        guard !tabManager.isPrivate || (from == .tabs && place == .tabs) else { return }
        let at = landing ?? TabManager.ItemLanding()
        // Favorites are the profile's you're in; anything else stays in the item's own space unless it's let go in another.
        let space = at.space ?? (place == .favorites || from == .favorites ? tabManager.currentSpaceID : tabManager.space(of: page))
        askCrossing(tabManager.loadedPages(of: page, alone: at.alone, asTab: place == .tabs), to: space) { [weak self] in
            self?.moveNow(page, from: from, to: place, folder: folder, at)
            done?()
        }
    }

    private func moveNow(_ page: TabManager.RowPage, from: TabManager.ItemPlace, to place: TabManager.ItemPlace, folder: UUID?, _ at: TabManager.ItemLanding) {
        switch (tabManager.resolved(page), place) {
        case (.tab(let id), .tabs):
            guard let tab = tabManager.tab(with: id) else { return }
            moveNow(tab, to: at.index ?? 0, in: at.space ?? tab.spaceID, nesting: at.nesting, grouping: at.grouping)
        case (.tab(let id), .pinned), (.tab(let id), .folder):
            if let tab = tabManager.tab(with: id) { pin(tab, in: place == .folder ? folder : nil, at) }
        case (.tab(let id), .favorites):
            guard let tab = tabManager.tab(with: id) else { return }
            pageChange(Self.favoriteName) { [tabManager] in tabManager.favoriteTab(tab, at: at.index) }
        case (.pinned(let id), .tabs):
            unkeep(id, from: from, at)
        case (.pinned(let id), .favorites):
            guard from == .favorites else {
                pageChange(Self.favoriteName) { [tabManager] in tabManager.favoriteBookmark(id, at: at.index) }
                return
            }
            guard let index = at.index else { return }
            let profile = at.space.map { Library.shared.profileID(ofSpace: $0) }
            pageChange(String(localized: "Move Favorite", comment: "Undo action name, shown in the Edit menu as Undo Move Favorite.")) {
                Library.shared.moveFavorite(id, to: index, in: profile)
            }
        case (.pinned(let id), .pinned), (.pinned(let id), .folder):
            let into = place == .folder ? folder : nil
            if from == .favorites { pinFavorite(id, in: into, at) } else { movePinned(id, in: into, at) }
        }
    }

    private static var favoriteName: String { String(localized: "Add to Favorites", comment: "Undo action name, shown in the Edit menu as Undo Add to Favorites.") }

    /// A tab (its split whole, and its group of tabs unless it comes alone) pinned: in its space or the one it's let go
    /// in, at a place among the pinned pages or the tiles, in a folder.
    private func pin(_ tab: Tab, in folder: UUID?, _ at: TabManager.ItemLanding) {
        let space = at.space ?? tab.spaceID
        Tutorial.complete("pin")
        let pinsGroup = !at.alone && tabManager.pinsGroup(tab)
        let name = pinsGroup ? Self.pinGroupUndoName : SavePath.saveName
        pageChange(name) { [self] in
            if tab.spaceID != space { moveNow(tab, to: 0, in: space, nesting: .fit, grouping: .fit) }
            let index = at.asTile ? pinnedIndex(forTile: at.index, moving: []) : at.index
            tabManager.bookmarkTab(tab, at: index, in: space, keepingGroup: !at.alone)
            guard let mark = tab.bookmarkID else { return }
            if let gap = at.gap, gap.section == .bookmarks, gap.folder != nil || !pinsGroup {
                // The one place transaction puts it at the gap and keeps every folder beside it in order.
                _ = Library.shared.movePinned(.bookmark(mark), to: gap, in: space)
            } else if let folder {
                if let index { Library.shared.moveBookmark(mark, to: index, in: space, folder: .some(folder)) } else { Library.shared.setFolder(of: mark, to: folder) }
            }
            if at.asTile { Library.shared.showAsTile(true, [mark]) } else if at.index != nil { Library.shared.landedAmongRows([mark]) }
        }
    }

    /// A kept item back among the tabs: a favorite's in the space you're in, a pinned one's in its own space or the
    /// one it's let go in.
    private func unkeep(_ id: UUID, from: TabManager.ItemPlace, _ at: TabManager.ItemLanding) {
        let under: UUID? = if case .under(let parent) = at.nesting { parent } else { nil }
        let group: UUID? = if case .into(let group) = at.grouping { group } else { nil }
        guard from != .favorites else {
            pageChange(String(localized: "Move to Tabs", comment: "Undo action name, shown in the Edit menu as Undo Move to Tabs.")) { [tabManager] in
                tabManager.unbookmark(id, toIndex: at.index ?? 0, in: at.space, under: under, group: group)
            }
            return
        }
        let home = Library.shared.spaceID(ofBookmark: id)
        let space = at.space ?? home ?? tabManager.currentSpaceID
        // In its own space only pinned pages go, and ⌘Z puts back just those, whatever else changed since.
        pageChange(SavePath.unsaveName, puttingBack: home == space) { [tabManager] in
            // From another space: into this one first, so it comes down among the tabs you're looking at.
            if home != space { Library.shared.moveBookmark(id, to: Int.max, in: space) }
            tabManager.unbookmark(id, toIndex: at.index ?? 0, under: under, group: group)
        }
    }

    /// A favorite down into a space's Pinned (nil: the one you're in): at a place in its list or among its tiles,
    /// in a folder.
    private func pinFavorite(_ id: UUID, in folder: UUID?, _ at: TabManager.ItemLanding) {
        let space = at.space ?? tabManager.currentSpaceID
        pageChange(SavePath.saveName) { [self] in
            let index = at.asTile ? pinnedIndex(forTile: at.index, moving: []) : at.index ?? Library.shared.bookmarks(in: space).count
            Library.shared.pinFavorite(id, in: space, at: index)
            if let gap = at.gap, gap.section == .bookmarks, !at.asTile {
                _ = Library.shared.movePinned(.bookmark(id), to: gap, in: space)
            } else if let folder {
                Library.shared.moveBookmark(id, to: index, in: space, folder: .some(folder))
            }
            if at.asTile { Library.shared.showAsTile(true, [id]) } else if at.index != nil || Library.shared.bookmark(id)?.tile == true { Library.shared.landedAmongRows([id]) }
        }
    }

    /// A pinned item to another spot in Pinned: a gap of the list, a slot among the tiles, another space, or into a
    /// folder and out of one.
    private func movePinned(_ id: UUID, in folder: UUID?, _ at: TabManager.ItemLanding) {
        let home = Library.shared.spaceID(ofBookmark: id) ?? tabManager.currentSpaceID
        let space = at.space ?? home
        let moveName = String(localized: "Move Pinned Tab", comment: "Undo action name, shown in the Edit menu as Undo Move Pinned Tab.")
        if let gap = at.gap, space == home {
            // The place transaction moves the pages and every folder's place together.
            pageChange(moveName) {
                _ = Library.shared.movePinned(.bookmark(id), to: gap, in: space)
                Library.shared.landedAmongRows([id])
            }
        } else if at.index != nil || at.asTile {
            let moving = Set(Library.shared.pinnedSplit(containing: id)?.ids ?? [id])
            let index = at.asTile ? pinnedIndex(forTile: at.index, moving: moving) : at.index ?? Int.max
            pageChange(moveName) {
                Library.shared.moveBookmark(id, to: index, in: space, folder: .some(folder))
                guard folder == nil else { return }
                if at.asTile { Library.shared.showAsTile(true, [id]) } else { Library.shared.landedAmongRows([id]) }
            }
        } else if space != home {
            pageChange(String(localized: "Move to Space", comment: "Undo action name, shown in Edit › Undo.")) { Library.shared.moveBookmark(id, to: Int.max, in: space) }
        } else {
            pageChange(folder == nil ? String(localized: "Remove from Folder", comment: "Undo action name, shown in the Edit menu as Undo Remove from Folder.") : String(localized: "Add to Folder", comment: "Undo action name, shown in the Edit menu as Undo Add to Folder.")) { Library.shared.setFolder(of: id, to: folder) }
        }
    }

    // MARK: One item, by its page

    /// One page out of its split or group; the rest stay together where they are, and a tab's stay on screen if they
    /// were there.
    func leaveSplit(_ page: TabManager.RowPage) {
        let page = tabManager.resolved(page)
        guard page.isTab || !tabManager.isPrivate else { return }
        pageChange(String(localized: "Separate Tabs", comment: "Undo action name, shown in the Edit menu as Undo Separate Tabs.")) { [tabManager] in
            let onScreen = page.isTab && tabManager.isOnScreen(page)
            if let rest = tabManager.leaveSplit(page), onScreen { tabManager.select(rest) }
        }
    }

    /// Ends the item's split: every page stays where it's kept, each on its own.
    func separate(_ page: TabManager.RowPage) {
        let live = tabManager.liveTab(of: page)
        guard case .pinned(let id) = tabManager.resolved(page) else {
            if let live { unsplitWithUndo(live) }
            return
        }
        // A kept split on screen ends there; beside a tab, its own page carries the pair.
        if let open = tabManager.splitPages(of: page).first(where: { tabManager.split(for: $0) != nil }) ?? live, tabManager.split(for: open) != nil {
            unsplitWithUndo(open)
        } else {
            // Not on screen as a split: only the kept pages part.
            libraryChange(String(localized: "Separate Tabs", comment: "Undo action name, shown in Edit › Undo.")) { Library.shared.removePinnedSplit(containing: id) }
        }
    }

    /// The page beside the one you're on.
    func openInSplit(_ page: TabManager.RowPage) {
        if let current = tabManager.selectedTab { openBeside(page, current) }
    }

    /// The item to another space, or the whole picked set it's part of. A kept page's open page goes with it: to
    /// another profile's space, that's asked first.
    func moveToSpace(_ page: TabManager.RowPage, with picked: [SidebarItem], to spaceID: UUID) {
        if picked.count > 1 { movePickedSidebarSet(picked, to: spaceID); return }
        switch tabManager.resolved(page) {
        case .tab(let id): if let tab = tabManager.tab(with: id) { moveToSpaceWithToast(tab, spaceID: spaceID) }
        case .pinned(let id):
            let name = Library.shared.space(spaceID)?.name ?? ""
            move(page, to: .pinned, at: TabManager.ItemLanding(space: spaceID)) { [weak self] in
                self?.toastMoved([.bookmark(id)], to: spaceID, name: name)
            }
        }
    }

    func rename(_ page: TabManager.RowPage) {
        switch tabManager.resolved(page) {
        case .tab(let id): sidebar.list.beginRenaming(tab: id)
        case .pinned(let id): BookmarkEditor.edit(id, in: self)
        }
    }

    func chooseIcon(for page: TabManager.RowPage) {
        switch tabManager.resolved(page) {
        case .tab(let id): if let tab = tabManager.tab(with: id) { chooseIcon(for: tab) }
        case .pinned(let id): chooseIcon(forBookmark: id)
        }
    }

    /// Closes this page alone: a tab closes, a kept page unloads and stays kept.
    func closePage(_ page: TabManager.RowPage) {
        guard let live = tabManager.liveTab(of: page) else { return }
        closeWithUndo(live, alone: live.bookmarkID != nil)
    }

    /// Takes a kept item out of where it's kept, its split whole.
    func removeKept(_ page: TabManager.RowPage) {
        guard case .pinned(let id) = tabManager.resolved(page), let place = tabManager.place(of: page) else { return }
        switch place {
        case .favorites: removeFavoriteWithUndo(id)
        case .pinned, .folder: removePinnedWithUndo([id])
        case .tabs: break
        }
    }

    func removeFavoriteWithUndo(_ id: UUID) {
        removeFavoritesWithUndo([id])
    }

    /// Remove from Favorites: each page goes, with its open page closed, one undo. A split favorite goes once.
    func removeFavoritesWithUndo(_ ids: [UUID]) {
        let cards = favoriteCards(ids).map { BrowserWindowController.RemovalCard(id: $0, isFavorite: true) }
        guard !tabManager.isPrivate, !cards.isEmpty else { return }
        let pages = cards.flatMap { Self.deletePageIDs(of: $0) }.compactMap { tabManager.bookmarkTab(for: $0) }
        askToLeaveStillOpen(pages) { [weak self] in
            guard let self else { return }
            let closeIDs = cards.flatMap { card in
                Library.shared.favoriteSplits.first { $0.contains(card.id) }?.ids ?? [card.id]
            }
            pageChange(SidebarMenus.removeFavoritesTitle(cards.count), closingPins: closeIDs) { [tabManager] in
                for card in cards {
                    let ids = Library.shared.favoriteSplits.first { $0.contains(card.id) }?.ids ?? [card.id]
                    for id in ids { if let live = tabManager.bookmarkTab(for: id) { tabManager.close(live) } }
                    Library.shared.removeBookmarks(ids)
                }
            }
        }
    }

    /// Remove Cards: a mixed pick's favorites and pinned pages go together, in picked order, in one undo. Each
    /// favorite closes as Remove from Favorites brings it, and each pinned card comes back as a tab at the first
    /// regular tab.
    func removeCardsWithUndo(_ cards: [BrowserWindowController.RemovalCard]) {
        guard !tabManager.isPrivate, !cards.isEmpty else { return }
        let pages = cards.flatMap { Self.deletePageIDs(of: $0) }.compactMap { tabManager.bookmarkTab(for: $0) }
        askToLeaveStillOpen(pages) { [weak self] in
            guard let self else { return }
            let closeIDs = cards.filter(\.isFavorite).flatMap { Self.deletePageIDs(of: $0) }
            pageChange(SidebarMenus.removalTitle(for: cards), closingPins: closeIDs) { [tabManager] in
                BrowserWindowController.removeCards(cards, in: tabManager)
            }
        }
    }

    /// Takes each card out in order. A favorite closes its open pages and goes; each pinned card comes back as a tab
    /// at the first regular tab, counted with the pages of a split or group.
    static func removeCards(_ cards: [BrowserWindowController.RemovalCard], in tabManager: TabManager) {
        var tabIndex = 0
        for card in cards {
            if card.isFavorite {
                let ids = Library.shared.favoriteSplits.first { $0.contains(card.id) }?.ids ?? [card.id]
                for id in ids { if let live = tabManager.bookmarkTab(for: id) { tabManager.close(live) } }
                Library.shared.removeBookmarks(ids)
            } else {
                let pages = Library.shared.pinnedSplit(containing: card.id)?.ids.count
                    ?? Library.shared.pinnedGroup(containing: card.id)?.bookmarkIDs.count ?? 1
                tabManager.unbookmark(card.id, toIndex: tabIndex)
                tabIndex += pages
            }
        }
    }

    // MARK: Delete

    /// Whether a delete's own page closes have settled without one of them coming back open. Closing the last
    /// page reselects a tab and can move a split's other half into its place after the delete was written down;
    /// the delete made those itself, so they don't refuse its undo. A page it closed that is open again does.
    private func pagesStillClosed(_ closed: [UUID], since arrangement: TabManager.Arrangement) -> Bool {
        guard !tabManager.isUnchanged(since: arrangement) else { return true }
        guard closed.allSatisfy({ tabManager.tab(with: $0)?.isClosed ?? true }) else {
            sayTabsChanged()
            return false
        }
        return true
    }

    /// Delete Favorite, Delete Pinned Page, Delete Folder or Delete on a mixed pick: every card goes, each open page
    /// closes, and no tab takes their place. One undo brings back the cards, their open pages and every closed tab
    /// with its group, parent and place. A private window only closes its own tabs.
    func deleteCardsWithUndo(_ cards: [BrowserWindowController.RemovalCard], title: String? = nil) {
        let cards = tabManager.isPrivate ? cards.filter(\.isTabKind) : cards
        guard !cards.isEmpty else { return }
        deleteCards(cards, name: title ?? SidebarMenus.deleteTitle(for: cards))
    }

    private struct DeletePlan {
        let ids: [UUID]
        let tabs: [Tab]
        let itemCards: [BrowserWindowController.RemovalCard]
    }

    private func deletePlan(_ cards: [BrowserWindowController.RemovalCard]) -> DeletePlan {
        let tabCards = cards.filter(\.isTabKind)
        let itemCards = cards.filter { !$0.isTabKind }
        var ids: [UUID] = []
        for card in itemCards {
            for id in Self.deletePageIDs(of: card) where !ids.contains(id) { ids.append(id) }
        }
        var tabsToClose: [Tab] = []
        var tabIDs: Set<UUID> = []
        for card in tabCards {
            let tabs: [Tab] = if card.isTabGroup {
                tabManager.tabs(inGroup: card.id).flatMap(tabManager.panes(of:))
            } else if let tab = tabManager.tab(with: card.id), tab.bookmarkID == nil {
                tabManager.panes(of: tab)
            } else {
                []
            }
            for tab in tabs where tabIDs.insert(tab.id).inserted { tabsToClose.append(tab) }
        }
        return DeletePlan(ids: ids, tabs: tabsToClose, itemCards: itemCards)
    }

    /// The pages a delete asks about and closes: the picked tab rows and groups, and every open page behind a card.
    private func deleteTargetPages(for cards: [BrowserWindowController.RemovalCard]) -> [Tab] {
        let plan = deletePlan(cards)
        var pages = plan.tabs
        var seen = Set(pages.map(\.id))
        for id in plan.ids {
            if let tab = tabManager.bookmarkTab(for: id), seen.insert(tab.id).inserted { pages.append(tab) }
        }
        return pages
    }

    private func deleteCards(_ cards: [BrowserWindowController.RemovalCard], name: String, asking: Bool = true) {
        let cards = tabManager.isPrivate ? cards.filter(\.isTabKind) : cards
        guard !cards.isEmpty else { return }
        let plan = deletePlan(cards)
        guard !plan.ids.isEmpty || plan.itemCards.contains(where: \.isFolder) || !plan.tabs.isEmpty else { return }
        guard asking else {
            performDeleteCards(cards, name: name)
            return
        }
        let expected = deleteTargetPages(for: cards)
        guard !expected.isEmpty else {
            performDeleteCards(cards, name: name)
            return
        }
        askToLeave(expected) { [weak self] in
            guard let self else { return }
            let now = self.deleteTargetPages(for: cards)
            guard now.count == expected.count, zip(now, expected).allSatisfy({ $0 === $1 }) else { return }
            self.performDeleteCards(cards, name: name)
        }
    }

    private func performDeleteCards(_ cards: [BrowserWindowController.RemovalCard], name: String) {
        let isPrivate = tabManager.isPrivate
        let plan = deletePlan(cards)
        let ids = plan.ids
        let itemCards = plan.itemCards
        let tabsToClose = plan.tabs
        guard !ids.isEmpty || itemCards.contains(where: \.isFolder) || !tabsToClose.isEmpty else { return }
        let beforeLibrary = Library.shared.snapshot
        let beforeTabs = tabManager.arrangement
        let selectedID = tabManager.selectedTab?.id
        var closed: [UUID] = []
        var splits: [TabManager.SplitPair] = []
        tabManager.together {
            if !tabsToClose.isEmpty { closed.append(contentsOf: tabManager.close(tabsToClose)) }
            for id in ids {
                guard let tab = tabManager.bookmarkTab(for: id) else { continue }
                if let pair = tabManager.split(for: tab), !splits.contains(where: { $0.ids == pair.ids }) { splits.append(pair) }
                closed.append(tab.id)
                tabManager.close(tab)
            }
            guard !itemCards.isEmpty else { return }
            Library.shared.together {
                for card in itemCards {
                    guard card.isFolder else {
                        Library.shared.removeBookmarks(Self.deletePageIDs(of: card))
                        continue
                    }
                    // A live folder goes with its feed; a plain folder goes with every folder inside it, and a
                    // live folder that sat inside one stays in its feed.
                    if card.isLiveFolder {
                        Library.shared.removeFolder(card.id)
                        continue
                    }
                    let tree = [card.id] + Library.shared.subfolderIDs(of: card.id)
                    let pages = Library.shared.allBookmarkIDs(inFolder: card.id).filter { !Library.shared.isLivePage($0) }
                    Library.shared.removeBookmarks(pages)
                    for id in tree.reversed() where Library.shared.folder(id)?.live == nil {
                        Library.shared.removeFolder(id)
                    }
                }
            }
        }
        let afterLibrary = Library.shared.snapshot
        let afterTabs = tabManager.arrangement
        guard beforeLibrary != afterLibrary || !beforeTabs.isSame(as: afterTabs) else { return }
        sidebarUndo.registerUndo(withTarget: self) { controller in
            // The pages this delete closed can reselect on the way out; that is its own doing, not a change to
            // refuse. The library still has to be as the delete left it.
            guard controller.libraryUnchanged(since: afterLibrary), controller.pagesStillClosed(closed, since: afterTabs) else { return }
            if !isPrivate { Library.shared.restore(beforeLibrary) }
            var reopened: [UUID: UUID] = [:]
            controller.tabManager.together {
                // In reverse, so each tab lands back at the place it left.
                for id in closed.reversed() {
                    guard let tab = controller.tabManager.reopenClosedTab(id, select: false) else { continue }
                    reopened[id] = tab.id
                }
                controller.tabManager.restoreSplits(splits)
                if let selectedID {
                    let selected = reopened[selectedID].flatMap { controller.tabManager.tab(with: $0) }
                        ?? controller.tabManager.tab(with: selectedID)
                    if let selected { controller.tabManager.select(selected) }
                }
            }
            controller.clearCardPick()
            // A tab came back as a new tab, so redo closes it by the id it has now.
            let redoCards = cards.map { card -> BrowserWindowController.RemovalCard in
                guard card.isTab, let id = reopened[card.id] else { return card }
                return BrowserWindowController.RemovalCard(id: id, isFavorite: false, isTab: true)
            }
            controller.sidebarUndo.registerUndo(withTarget: controller) { controller in
                guard controller.libraryUnchanged(since: beforeLibrary) else { return }
                controller.deleteCards(redoCards, name: name, asking: false)
            }
            controller.sidebarUndo.setActionName(name)
            // Redo asks again before closing pages a draft was left in since the undo.
            controller.sidebarUndo.confirmBeforeReplay { [weak controller] proceed in
                guard let controller else { return }
                let expected = controller.deleteTargetPages(for: redoCards)
                guard !expected.isEmpty else { proceed(); return }
                controller.askToLeave(expected) {
                    let now = controller.deleteTargetPages(for: redoCards)
                    guard now.count == expected.count, zip(now, expected).allSatisfy({ $0 === $1 }) else { return }
                    proceed()
                }
            }
        }
        sidebarUndo.setActionName(name)
    }

    /// Every page a card stands for: both pages of a split favorite or pinned split, every page in a folder and its
    /// subfolders, else the page itself. A live folder's feed pages are its own; a live page in a plain folder is not.
    private static func deletePageIDs(of card: BrowserWindowController.RemovalCard) -> [UUID] {
        if card.isFolder {
            let pages = Library.shared.allBookmarkIDs(inFolder: card.id)
            return card.isLiveFolder ? pages : pages.filter { !Library.shared.isLivePage($0) }
        }
        if card.isFavorite { return Library.shared.favoriteSplits.first { $0.contains(card.id) }?.ids ?? [card.id] }
        return Library.shared.pinnedSplit(containing: card.id)?.ids ?? [card.id]
    }

    /// The picked favorites, one id per card: a split favorite's partner is not a card of its own.
    private func favoriteCards(_ ids: [UUID]) -> [UUID] {
        var cards: [UUID] = []
        for id in ids where Library.shared.isFavorite(id) {
            let card = Library.shared.favoriteSplits.first { $0.contains(id) }?.ids.first ?? id
            if !cards.contains(card) { cards.append(card) }
        }
        return cards
    }

    // MARK: Tabs

    /// Asks the pages about to close, one after another (`Tab.askToLeave`), then runs `proceed`: at once when none asks,
    /// never once you stay on one. A page that asks comes to the front, so you're back where you were before `proceed`.
    func askToLeave(_ pages: [Tab], then proceed: @escaping () -> Void) {
        let space = tabManager.currentSpaceID, page = tabManager.selectedTab, wasKey = window?.isKeyWindow == true
        let questions = PageDialogs.leaveQuestions
        Tab.askToLeave(pages) { [weak self] leaves in
            guard leaves, let self, !self.windowClosed else { return }
            // None asked, so none came to the front: if you're elsewhere by now, you went there.
            guard PageDialogs.leaveQuestions != questions else { proceed(); return }
            // A page another window shows (#162) asked there, and that window came forward for it.
            if wasKey, window?.isKeyWindow != true, pages.contains(where: { $0.host !== self }) { window?.makeKeyAndOrderFront(nil) }
            tabManager.switchToSpace(space)
            if let page {
                // It may have moved to another window while a page asked.
                if tabManager.selectedTab !== page, tabManager.tab(with: page.id) === page { tabManager.select(page, claiming: false) }
            } else if tabManager.selectedTab != nil {
                tabManager.clearSelection()
            }
            proceed()
        }
    }

    /// Asks the pages about to close, then runs `proceed` only if they are still the same open pages once the sheet
    /// is gone, so a change while the question was up is never closed by surprise.
    private func askToLeaveStillOpen(_ pages: [Tab], then proceed: @escaping () -> Void) {
        guard !pages.isEmpty else { proceed(); return }
        askToLeave(pages) { [weak self] in
            guard let self else { return }
            guard pages.allSatisfy({ page in
                guard !page.isClosed else { return false }
                if let mark = page.bookmarkID { return self.tabManager.bookmarkTab(for: mark) === page }
                return self.tabManager.tab(with: page.id) === page
            }) else { return }
            proceed()
        }
    }

    static var pinAndCloseGroupTitle: String {
        String(localized: "Pin and Close Group", comment: "Item in a tab group's context menu in the sidebar. Pins the group as a folder and closes its tabs. Also the Undo action name.")
    }

    static var unpinGroupTitle: String {
        String(localized: "Unpin Group", comment: "Item in a pinned tab's context menu in the sidebar. The tab is in a pinned group; the whole group goes back to the tabs.")
    }

    func canPinAndCloseGroup(_ id: UUID) -> Bool {
        guard !tabManager.isPrivate, tabManager.group(id) != nil else { return false }
        let pages = tabManager.tabs(inGroup: id)
        return !pages.isEmpty && pages.allSatisfy { !$0.keepsToAIApps && $0.spaceID == tabManager.currentSpaceID }
    }

    /// Ask before saving anything. A different set of pages may be in this group by the time they answer.
    func pinAndCloseGroup(_ id: UUID) {
        guard canPinAndCloseGroup(id) else { return }
        let pages = tabManager.tabs(inGroup: id)
        askToLeave(pages) { [weak self] in
            self?.saveAndCloseGroup(id, pages: pages)
        }
    }

    private func saveAndCloseGroup(_ id: UUID, pages: [Tab]) {
        guard canPinAndCloseGroup(id),
              tabManager.tabs(inGroup: id).elementsEqual(pages, by: { $0 === $1 }) else { return }
        let before = (library: Library.shared.snapshot, tabs: tabManager.arrangement)
        guard tabManager.pinGroup(id) != nil else { return }
        let pinned = tabManager.arrangement
        let closed = tabManager.close(pages)
        let after = (library: Library.shared.snapshot, tabs: tabManager.arrangement)
        // Reopen the saved pages before undoing the pin, so their history and selection come back too.
        sidebarUndo.registerUndo(withTarget: self) { controller in
            let manager = controller.tabManager
            guard controller.libraryUnchanged(since: after.library), controller.tabsUnchanged(since: after.tabs) else { return }
            guard Set(closed).isSubset(of: manager.store.closedTabs.map(\.id)) else { controller.sayTabsChanged(); return }
            manager.together {
                for page in closed.reversed() { manager.reopenClosedTab(page, select: false) }
                Library.shared.restore(before.library, undoing: after.library)
                manager.restore(before.tabs, undoing: pinned)
            }
            let restored = manager.tabs(inGroup: id)
            controller.sidebarUndo.registerUndo(withTarget: controller) { $0.saveAndCloseGroup(id, pages: restored) }
            controller.sidebarUndo.setActionName(Self.pinAndCloseGroupTitle)
            // Ask before consuming Redo. The group may be in another space or have different members now.
            controller.sidebarUndo.confirmBeforeReplay { [weak controller] proceed in
                guard let controller else { return }
                guard controller.canPinAndCloseGroup(id),
                      controller.tabManager.tabs(inGroup: id).elementsEqual(restored, by: { $0 === $1 }) else {
                    controller.sayTabsChanged()
                    return
                }
                controller.askToLeave(restored) { [weak controller] in
                    guard let controller, controller.canPinAndCloseGroup(id),
                          controller.tabManager.tabs(inGroup: id).elementsEqual(restored, by: { $0 === $1 }) else { return }
                    proceed()
                }
            }
        }
        sidebarUndo.setActionName(Self.pinAndCloseGroupTitle)
    }

    func canUnpinGroup(_ folder: BookmarkFolder) -> Bool {
        !tabManager.isPrivate && folder.groupID != nil && !folder.bookmarkIDs.isEmpty
            && Library.shared.spaceID(ofFolder: folder.id) == tabManager.currentSpaceID
    }

    func unpinGroup(_ folderID: UUID) {
        guard let folder = Library.shared.folder(folderID), canUnpinGroup(folder),
              let first = folder.bookmarkIDs.first else { return }
        pageChange(Self.unpinGroupTitle, puttingBack: true) { [tabManager] in
            let selected = tabManager.selectedTab?.bookmarkID.map { folder.bookmarkIDs.contains($0) } == true
            if let tab = tabManager.unbookmark(first, toIndex: 0), !selected { tabManager.select(tab) }
        }
    }

    /// Closes several tabs; ⌘Z reopens them all, each where it was, with the tab you were on selected again. Pages with
    /// changes they may lose ask first, unless `asking` is false (they already did); Stay on one keeps them all.
    /// `leavingSpaceEmpty`: if no tabs are left, the space shows empty instead of a pinned page from earlier.
    /// `done` runs once they've closed.
    func closeManyWithUndo(_ tabs: [Tab], leavingSpaceEmpty: Bool = false, asking: Bool = true, then done: (() -> Void)? = nil) {
        guard asking else {
            closeApprovedPages(tabs, copies: [], leavingSpaceEmpty: leavingSpaceEmpty, then: done)
            return
        }
        let copies = keptCopies(of: tabs).map(\.tab)
        askToLeave(tabs + copies) { [weak self] in
            self?.closeApprovedPages(tabs, copies: copies, leavingSpaceEmpty: leavingSpaceEmpty, then: done)
        }
    }

    /// Delete on picked rows has already asked both the pinned pages and the ordinary tabs.
    func closePickedTabs(_ tabs: [Tab], removingPins pins: [UUID]) {
        closeApprovedPages(tabs, copies: [], leavingSpaceEmpty: false, removingPins: pins, then: nil)
    }

    private func closeApprovedPages(_ tabs: [Tab], copies approved: [Tab], leavingSpaceEmpty: Bool,
                                    removingPins pins: [UUID]? = nil, then done: (() -> Void)?) {
        // One may have closed or moved to another window while another asked.
        let closing = tabs.filter { tabManager.tab(with: $0.id) === $0 }
        let idsApproved = Set(approved.map(ObjectIdentifier.init))
        let copies = approved.isEmpty ? [] : keptCopies(of: closing).filter { idsApproved.contains(ObjectIdentifier($0.tab)) }
        let selectedID = tabManager.selectedTab?.id
        let ids = leavingSpaceEmpty ? tabManager.closeLeavingSpaceEmpty(closing) : tabManager.close(closing)
        guard !ids.isEmpty else { return }
        let closedCopies = copies.map { KeptCopy(controller: $0.controller, id: $0.tab.id) }
        for (controller, copy) in copies where !copy.isClosed { controller.tabManager.close(copy) }
        sidebarUndo.registerUndo(withTarget: self) { controller in
            // By id, so a tab reopened meanwhile with ⇧⌘T doesn't make this bring back an unrelated one.
            var reopened: [Tab] = []
            var selected = selectedID.flatMap { controller.tabManager.tab(with: $0) }
            controller.tabManager.together {
                for id in ids.reversed() {
                    guard let tab = controller.tabManager.reopenClosedTab(id, select: false) else { continue }
                    reopened.append(tab)
                    if id == selectedID { selected = tab }
                }
                for copy in closedCopies {
                    guard let other = copy.controller, other.window != nil else { continue }
                    _ = other.tabManager.reopenClosedTab(copy.id, select: false)
                }
            }
            if let selected { controller.tabManager.select(selected) }
            let restored = reopened.map(\.id)
            controller.sidebarUndo.registerUndo(withTarget: controller) { controller in
                let pages = restored.compactMap(controller.tabManager.tabNow)
                if let pins { controller.closePickedTabs(pages, removingPins: pins) }
                else { controller.closeManyWithUndo(pages) }
            }
            controller.sidebarUndo.setActionName(String(localized: "Close Tabs", comment: "Undo action name, shown in the Edit menu as Undo Close Tabs."))
            if let pins {
                // Undo restored the pins first. Ask for the whole selection before Redo
                // runs either half, so Stay also keeps the pins and the Redo step.
                controller.askBeforeReplay(requiring: nil, tabs: nil) { manager in
                    pins.compactMap(manager.bookmarkTab(for:)) + restored.compactMap(manager.tabNow)
                }
            }
        }
        sidebarUndo.setActionName(String(localized: "Close Tabs", comment: "Undo action name, shown in the Edit menu as Undo Close Tabs."))
        done?()
    }

    /// The same kept pages' other live copies, in the other windows.
    private func keptCopies(of tabs: [Tab]) -> [(controller: BrowserWindowController, tab: Tab)] {
        var seen = Set<ObjectIdentifier>()
        var copies: [(controller: BrowserWindowController, tab: Tab)] = []
        for tab in tabs {
            for copy in keptCopies(of: tab) where seen.insert(ObjectIdentifier(copy.tab)).inserted {
                copies.append(copy)
            }
        }
        return copies
    }

    // MARK: Spaces

    /// Deletes a space; ⌘Z brings back the space, its bookmarks and its tabs, history and all. Pages in it with changes
    /// they may lose ask first, in every window, unless `asking` is false (they already did); Stay on one keeps the
    /// space. `done` runs once it's gone.
    func removeSpaceWithUndo(_ id: UUID, asking: Bool = true, then done: (() -> Void)? = nil) {
        // Asked for twice while a page decided, it went the first time.
        guard Library.shared.yourSpaces.count > 1, let index = Library.shared.index(of: id), let space = Library.shared.space(id) else { return }
        /// The space's pages open in a window: pinned ones, then its tabs.
        func open(in window: BrowserWindowController) -> [Tab] {
            space.bookmarks.compactMap { window.tabManager.bookmarkTab(for: $0.id) } + window.tabManager.tabs(in: id)
        }
        let windows = WindowManager.shared.controllers.contains { $0 === self } ? WindowManager.shared.controllers : [self] + WindowManager.shared.controllers
        if asking {
            // Windows sharing tabs show the same ones: each asks once.
            var asked = Set<ObjectIdentifier>()
            let pages = windows.flatMap(open).filter { asked.insert(ObjectIdentifier($0)).inserted }
            askToLeave(pages) { [weak self] in self?.removeSpaceWithUndo(id, asking: false, then: done) }
            return
        }
        struct Closed {
            weak var window: BrowserWindowController?
            let isPrivate: Bool
            let tabs: [(id: UUID, url: URL?, title: String, isPinned: Bool)]
        }
        // Read before any closes: with shared tabs, the first window's closing takes them from the others too.
        let selected = tabManager.selectedTab(in: id)?.id
        // The space's pages in every window close first, as closed tabs, so ⌘Z can reopen each where it was.
        let closed = windows.map { window in
            let list = open(in: window)
            let info = Dictionary(list.map { ($0.id, (url: $0.url, title: $0.displayTitle, isPinned: $0.bookmarkID != nil)) }, uniquingKeysWith: { first, _ in first })
            let order = window.tabManager.close(list)
            return Closed(window: window, isPrivate: window.tabManager.isPrivate,
                          tabs: order.compactMap { tabID in info[tabID].map { (id: tabID, url: $0.url, title: $0.title, isPinned: $0.isPinned) } })
        }
        let routes = Library.shared.siteRoutes.enumerated().filter { $0.element.spaceID == id }
        Library.shared.removeSpace(id)
        sidebarUndo.registerUndo(withTarget: self) { controller in
            // Only this space comes back, so whatever changed since in the others stays.
            Library.shared.insertSpace(space, at: index, routes: routes)
            var shown: Tab?
            for entry in closed {
                // A window closed since: its tabs come back here, unless they were private.
                let target: BrowserWindowController
                if let window = entry.window, WindowManager.shared.controllers.contains(where: { $0 === window }) {
                    target = window
                } else if !entry.isPrivate {
                    target = controller
                } else {
                    continue
                }
                target.tabManager.together {
                    for tab in entry.tabs.reversed() {
                        // Too long ago to still be among the closed tabs: back as a fresh one. A pinned page is there
                        // with the space, closed.
                        let reopened = target.tabManager.reopenClosedTab(tab.id, select: false)
                            ?? (tab.isPinned ? nil : target.tabManager.newTab(url: tab.url, spaceID: id, select: false, title: tab.title))
                        if tab.id == selected { shown = reopened.flatMap { controller.tabManager.tab(with: $0.id) } }
                    }
                }
            }
            if let shown { controller.tabManager.select(shown) } else { controller.tabManager.switchToSpace(id) }
            controller.sidebarUndo.registerUndo(withTarget: controller) { $0.removeSpaceWithUndo(id) }
            controller.sidebarUndo.setActionName(String(localized: "Delete Space", comment: "Undo action name, shown in the Edit menu as Undo Delete Space."))
        }
        sidebarUndo.setActionName(String(localized: "Delete Space", comment: "Undo action name, shown in the Edit menu as Undo Delete Space."))
        done?()
    }
}

/// A space just made with New Space, still being named: Esc calls it off.
@MainActor
final class NewSpace {
    let space: SpaceInfo
    /// The profile made with it, when Settings › Spaces gives new spaces one of their own (#291).
    let ownProfile: UUID?
    private weak var window: BrowserWindowController?

    /// On `profile`, or its own. `window`: whose ⌘Z takes it away.
    init(on profile: UUID, undoneIn window: BrowserWindowController?) {
        let before = Library.shared.snapshot, own = Library.newSpacesGetOwnProfile
        space = Library.shared.addSpace(profile: profile, ownProfile: own)
        ownProfile = own ? Library.shared.profileID(ofSpace: space.id) : nil
        self.window = window
        window?.recordLibraryUndo(String(localized: "New Space", comment: "Undo action name, shown in the Edit menu as Undo New Space."), before: before, of: self)
    }

    /// Takes the space away, with its ⌘Z step and the profile made for it; the guide still asks for one. `goingBack`
    /// runs while it's still there.
    func callOff(goingBack: () -> Void = {}) {
        guard Library.shared.space(space.id) != nil else { return }
        Tutorial.undo("space")
        goingBack()
        window?.sidebarUndo.removeAllActions(withTarget: self)
        Library.shared.takeBackSpace(space.id)
        // Remove the profile made for it too, unless another space uses it.
        if let ownProfile, ownProfile != Profile.defaultID, Library.shared.spaces(in: ownProfile).isEmpty {
            Task { await Profiles.shared.remove(ownProfile) }
        }
    }
}

/// When the sidebar and the page last recorded something undoable, so ⌘Z undoes the newer one.
@MainActor
extension BrowserWindowController {
    /// Takes pages out of History (`HistoryStore.remove`); ⌘Z puts back everything it took, ⇧⌘Z takes it out again.
    /// Open History pages show it, and each undo and redo; the one making the change itself (`page`) has shown it
    /// already.
    func historyChange(_ name: String, shownBy page: WKWebView? = nil, _ take: @escaping () -> HistoryRemoval) {
        let removal = take()
        HistoryPage.refreshOpenPages(except: page)
        guard !removal.isEmpty else { return }
        sidebarUndo.registerUndo(withTarget: self) { controller in
            // Back into the profile it came from; one removed since has nowhere to put it.
            guard Library.shared.directory.profile(removal.profile) != nil else { return }
            Profiles.shared.profile(removal.profile).history.restore(removal)
            HistoryPage.refreshOpenPages()
            controller.sidebarUndo.registerUndo(withTarget: controller) { $0.historyChange(name, take) }
            controller.sidebarUndo.setActionName(name)
        }
        sidebarUndo.setActionName(name)
    }

    /// The same, from outside a browser window (Settings): undoable from the front one, done all the same if none.
    static func historyChange(_ name: String, _ take: @escaping () -> HistoryRemoval) {
        if let undoTarget { undoTarget.historyChange(name, take) } else { _ = take(); HistoryPage.refreshOpenPages() }
    }
}

/// A page in a window, or the view that holds it. What you type there has undo steps of its own: ⌘Z never reaches typing
/// in a page you can't see, and a page's own undo never reaches the sidebar's steps.
@MainActor protocol PageUndo: NSView {
    var typingUndo: WindowUndoManager { get }
}

extension PageUndo {
    /// Where Undo or Redo is taken from here: the page's typing or the window's own steps, whichever came last.
    func undoSteps(redo: Bool) -> UndoManager {
        guard let window = window?.undoManager, window !== typingUndo else { return typingUndo }
        guard redo ? typingUndo.canRedo : typingUndo.canUndo else {
            // Typing since leaves nothing of the window's to redo, as in one list.
            guard redo, let steps = window as? WindowUndoManager, steps.turn(redo: true) < typingUndo.newest else { return window }
            return typingUndo
        }
        guard redo ? window.canRedo : window.canUndo, let steps = window as? WindowUndoManager else { return typingUndo }
        return typingUndo.turn(redo: redo) > steps.turn(redo: redo) ? typingUndo : window
    }

    func takeUndoStep(redo: Bool) {
        let steps = undoSteps(redo: redo)
        redo ? steps.redo() : steps.undo()
    }

    /// Edit › Undo and Redo, named after the step they take. Nil for any other item.
    func offersUndo(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        let redo = item.action == #selector(BrowserWebView.redo(_:))
        guard redo || item.action == #selector(BrowserWebView.undo(_:)) else { return nil }
        let steps = undoSteps(redo: redo)
        (item as? NSMenuItem)?.title = redo ? steps.redoMenuItemTitle : steps.undoMenuItemTitle
        return redo ? steps.canRedo : steps.canUndo
    }
}

/// The undo manager of a window, a page's typing and a field. Undo or redo while a group is still open inside another
/// raises in AppKit, which quit Zigzag on ⌘Z; then the step is skipped and noted instead.
final class WindowUndoManager: UndoManager {
    private struct ReplayCheck {
        let allows: () -> Bool
    }
    private struct Confirmation {
        // AppKit copies action metadata to the inverse step. Opening the pages again needs no leave prompt.
        let forRedo: Bool
        let ask: (@escaping () -> Void) -> Void
    }
    private static let confirmationKey = UserInfoKey(rawValue: "confirmBeforeReplay")
    private static let checkKey = UserInfoKey(rawValue: "checkBeforeReplay")
    private static var turns = 0
    private static let turnKey = UserInfoKey(rawValue: "turn")
    private static let stepKey = UserInfoKey(rawValue: "step")
    /// The turn of the last new step, not one undone or redone, and its name.
    private(set) var newest = 0
    private(set) var newestName = ""
    /// The step being undone or redone: the one that takes its place is still the same change.
    private var replayed: Int?

    /// Every step is named as it's made: then it gets its turn among all steps (`PageUndo`).
    override func setActionName(_ name: String) {
        super.setActionName(name)
        Self.turns += 1
        setActionUserInfoValue(Self.turns, forKey: Self.turnKey)
        let isNew = !isUndoing && !isRedoing
        setActionUserInfoValue(isNew ? Self.turns : replayed ?? Self.turns, forKey: Self.stepKey)
        if isNew { (newest, newestName) = (Self.turns, name) }
    }

    /// The turn of the step Undo or Redo takes next; 0 if none.
    func turn(redo: Bool) -> Int { value(of: Self.turnKey, redo: redo) }

    /// The turn the step Undo or Redo takes next was first made at, however often it was undone and redone since; 0 if none.
    func step(redo: Bool) -> Int { value(of: Self.stepKey, redo: redo) }

    /// A temporarily blocked move stays on its own stack, behind any later edits.
    func checkBeforeReplay(_ check: @escaping () -> Bool) {
        setActionUserInfoValue(ReplayCheck(allows: check), forKey: Self.checkKey)
    }

    /// Leave the action on its stack until every page agrees. Stay leaves it available for another try.
    func confirmBeforeReplay(_ ask: @escaping (@escaping () -> Void) -> Void) {
        setActionUserInfoValue(Confirmation(forRedo: isUndoing, ask: ask), forKey: Self.confirmationKey)
    }

    private func allowsReplay(redo: Bool) -> Bool {
        let value = redo ? redoActionUserInfoValue(forKey: Self.checkKey) : undoActionUserInfoValue(forKey: Self.checkKey)
        return (value as? ReplayCheck)?.allows() ?? true
    }

    private func value(of key: UserInfoKey, redo: Bool) -> Int {
        (redo ? redoActionUserInfoValue(forKey: key) : undoActionUserInfoValue(forKey: key)) as? Int ?? 0
    }

    private var keepsSteps = false

    /// WebKit drops a page's steps as its view changes windows, as when you leave its tab, taking them for the
    /// window's. Here they're the page's own, so a view's move keeps them.
    func keepingSteps(_ move: () -> Void) {
        keepsSteps = true
        move()
        keepsSteps = false
    }

    override func removeAllActions(withTarget target: Any) {
        if !keepsSteps { super.removeAllActions(withTarget: target) }
    }

    override func undo() {
        guard groupingLevel <= 1 else { skipped("Undo"); return }
        requestReplay(redo: false)
    }

    override func redo() {
        guard groupingLevel == 0 || (groupingLevel == 1 && groupsByEvent) else { skipped("Redo"); return }
        if groupingLevel == 1 { endUndoGrouping() }
        requestReplay(redo: true)
    }

    private func requestReplay(redo: Bool) {
        guard allowsReplay(redo: redo) else { return }
        let value = redo ? redoActionUserInfoValue(forKey: Self.confirmationKey) : undoActionUserInfoValue(forKey: Self.confirmationKey)
        guard let confirmation = value as? Confirmation, confirmation.forRedo == redo else { replay(redo: redo); return }
        let requested = turn(redo: redo)
        confirmation.ask { [weak self] in
            // An answer can arrive after another edit or even after the original step was undone and redone.
            guard let self, requested != 0, turn(redo: redo) == requested,
                  groupingLevel <= (redo ? 0 : 1), allowsReplay(redo: redo) else { return }
            replay(redo: redo)
        }
    }

    private func replay(redo: Bool) {
        replayed = step(redo: redo)
        defer { replayed = nil }
        if redo { guarded("Redo") { super.redo() } }
        else { guarded("Undo") { super.undo() } }
    }

    /// A step AppKit can't replay (typing on text that has changed since, #786) raises; the steps are dropped instead.
    private func guarded(_ what: String, _ step: () -> Void) {
        guard let exception = catchingException(step) else { return }
        removeAllActions()
        AlertSound.beep()
        Diagnostics.note("\(what) failed", "\(exception.name.rawValue): \(exception.reason ?? "")")
    }

    private func skipped(_ what: String) {
        AlertSound.beep()
        Diagnostics.note("\(what) skipped", "an undo group was still open (\(groupingLevel) deep)")
    }
}
