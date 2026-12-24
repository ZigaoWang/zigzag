import AppKit

/// What a browser window does with bookmarks (#630): its menu bar items, opening them, and changes that ⌘Z takes back.
extension BrowserWindowController {
    /// The profile whose bookmarks this window shows: its space's.
    var bookmarkProfile: UUID { Library.shared.profileID(ofSpace: tabManager.currentSpaceID) }

    /// Whether the page you're on can be bookmarked: a web page, in a window that keeps things.
    var canBookmarkPage: Bool { !tabManager.isPrivate && BookmarkAddress.bookmarked(selectedTab?.url) != nil }

    // MARK: Menu bar

    /// Bookmarks › Bookmark Page… (no keys of its own; Settings › Shortcuts can give it some): the page you're on.
    @objc func bookmarkPage(_ sender: Any?) {
        guard !tabManager.isPrivate, let tab = selectedTab, let url = BookmarkAddress.bookmarked(tab.url) else { return }
        bookmark(url, title: tab.displayTitle)
    }

    /// The name every Bookmark Page… has, in the menu bar, the menus and the command bar.
    static var bookmarkPageTitle: String {
        String(localized: "Bookmark Page…", comment: "Item in the Bookmarks menu, a tab's and a pinned tab's right-click menus, the bookmarks bar's right-click menu and the command bar: bookmarks the page, then shows its name and folder to change.")
    }

    /// Bookmarked at once where the last one went, then the panel to change its name and folder; a page that's
    /// already bookmarked gets the panel for that bookmark. Pinned or not, the same: pins and bookmarks are apart.
    func bookmark(_ url: URL, title: String) {
        guard !tabManager.isPrivate, BookmarkAddress.canBookmark(url) else { return }
        let profile = bookmarkProfile
        let store = BookmarkStore.shared
        store.whenLoaded { [weak self] in
            guard let self else { return }
            let same = store.bookmarks(of: url, in: profile), key = BookmarkAddress.keyWithFragment(url)
            // The one of this very view first: others of the page can differ after the #.
            if let existing = same.first(where: { $0.url.map(BookmarkAddress.keyWithFragment) == key }) ?? same.first {
                BookmarkPanel.show(existing.id, profile: profile, isNew: false, in: self)
                return
            }
            let folder = store.newBookmarkFolder(in: profile, barShown: BookmarksBar.isShown)
            let item = BookmarkItem.page(url, title: title.isEmpty ? CommandRanker.displayURL(url) : title)
            self.bookmarkChange(Self.addBookmarkName, profile: profile) { tree in
                tree.add(item, to: folder)
                tree.lastFolder = folder
            }
            BookmarkPanel.show(item.id, profile: profile, isNew: true, in: self)
        }
    }

    static var addBookmarkName: String { String(localized: "Add Bookmark", comment: "Undo action name, shown in the Edit menu as Undo Add Bookmark.") }

    /// Bookmarks › Show Bookmarks Bar (⇧⌘B): on or off in every window.
    @objc func toggleBookmarksBar(_ sender: Any?) { BookmarksBar.isShown.toggle() }

    @objc func showBookmarks(_ sender: Any?) { BookmarksPage.open(in: self) }
    @objc func importBookmarks(_ sender: Any?) { BookmarkExchange.askToImport(in: self) }
    @objc func exportBookmarks(_ sender: Any?) { BookmarkExchange.export(from: self) }

    /// The Bookmarks menu's items: nil for any other.
    func validateBookmarkItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(bookmarkPage(_:)): return canBookmarkPage
        case #selector(toggleBookmarksBar(_:)):
            item.title = BookmarksBar.menuTitle(shown: BookmarksBar.isShown)
            return true
        case #selector(showBookmarks(_:)), #selector(exportBookmarks(_:)): return true
        case #selector(importBookmarks(_:)): return !tabManager.isPrivate
        default: return nil
        }
    }

    // MARK: Changes

    /// A change to this window's bookmarks, undoable here with ⌘Z. A private window changes nothing.
    func bookmarkChange(_ name: String, profile: UUID? = nil, _ body: @escaping (inout BookmarkTree) -> Void) {
        guard !tabManager.isPrivate else { return }
        let profile = profile ?? bookmarkProfile
        let store = BookmarkStore.shared
        store.whenLoaded { [weak self] in
            let before = store.tree(profile)
            var after = before
            body(&after)
            guard after != before else { return }
            store.set(after, for: profile)
            self?.registerBookmarkUndo(name, profile: profile, from: after, to: before)
        }
    }

    /// Puts `target` back while the bookmarks are still `now`; changed since (in another window), it says so instead.
    func registerBookmarkUndo(_ name: String, profile: UUID, from now: BookmarkTree, to target: BookmarkTree) {
        sidebarUndo.registerUndo(withTarget: self) { controller in
            let store = BookmarkStore.shared
            guard store.tree(profile) == now else {
                Toast.show(String(localized: "Can’t undo: bookmarks have changed since then", comment: "Toast when ⌘Z can't take back a change to bookmarks because they changed since, in another window."),
                           symbol: "arrow.uturn.backward", duration: 2.5, in: controller)
                return
            }
            store.set(target, for: profile)
            controller.registerBookmarkUndo(name, profile: profile, from: target, to: now)
        }
        sidebarUndo.setActionName(name)
    }

    /// Deletes bookmarks and folders, with a toast that takes it back.
    func deleteBookmarks(_ ids: [UUID]) {
        let tree = BookmarkStore.shared.tree(bookmarkProfile)
        let gone = ids.filter { tree[$0] != nil && !tree.isRoot($0) }
        guard !gone.isEmpty, !tabManager.isPrivate else { return }
        let name = String(localized: "Delete Bookmarks", comment: "Undo action name, shown in the Edit menu as Undo Delete Bookmarks.")
        bookmarkChange(name) { $0.remove(gone) }
        let text = gone.count == 1
            ? String(localized: "bookmarks.deleted-one", defaultValue: "Deleted “\(tree[gone[0]]?.shownName ?? "")”", comment: "Toast after a bookmark or a bookmarks folder is deleted. The placeholder is its name.")
            : String(localized: "Deleted \(gone.count) bookmarks", comment: "Toast after several bookmarks or bookmarks folders are deleted, two or more.")
        Toast.show(text, symbol: "trash", action: (String(localized: "Undo", comment: "Button in a toast: takes back what was just done."), { [weak self] in
            guard let undo = self?.sidebarUndo, undo.canUndo, undo.undoActionName == name else { return }
            undo.undo()
        }), duration: Toast.undoDuration, in: self)
    }

    /// A folder named New Folder at the top of `folder`; its id, for the page to rename.
    @discardableResult
    func newBookmarkFolder(in folder: UUID) -> UUID? {
        guard !tabManager.isPrivate else { return nil }
        let made = BookmarkItem.folder(BookmarkStore.newFolderName)
        bookmarkChange(String(localized: "New Folder", comment: "Undo action name, shown in the Edit menu as Undo New Folder.")) { $0.add(made, to: folder, at: 0) }
        return made.id
    }

    func moveBookmarks(_ ids: [UUID], to folder: UUID, at index: Int) {
        bookmarkChange(String(localized: "Move Bookmarks", comment: "Undo action name, shown in the Edit menu as Undo Move Bookmarks.")) { $0.move(ids, to: folder, at: index) }
    }

    /// Bookmarks a dropped address in `folder` at `index`.
    func addBookmark(_ url: URL, title: String?, to folder: UUID, at index: Int? = nil) {
        guard BookmarkAddress.canBookmark(url) else { return }
        let item = BookmarkItem.page(url, title: (title?.isEmpty == false ? title : nil) ?? CommandRanker.displayURL(url))
        bookmarkChange(Self.addBookmarkName) { $0.add(item, to: folder, at: index) }
    }

    /// A tab or pinned page carried from the sidebar, as a bookmark of its page.
    func bookmarkable(_ item: SidebarItem) -> (url: URL, title: String)? {
        let page: (URL?, String)? = switch item {
        case .tab(let id): tabManager.tab(with: id).map { ($0.url, $0.displayTitle) }
        case .bookmark(let id): Library.shared.bookmark(id).map { ($0.url, $0.title) }
        default: nil
        }
        guard let page, let url = BookmarkAddress.bookmarked(page.0) else { return nil }
        return (url, page.1)
    }

    // MARK: Opening

    /// Where a click opens a bookmark: ⌘ or the middle button behind, ⇧⌘ in front, else in this tab.
    static func bookmarkDisposition(for event: NSEvent?) -> OpenDisposition {
        guard let event else { return .currentTab }
        if event.type == .otherMouseUp || event.type == .otherMouseDown { return .backgroundTab }
        let flags = event.modifierFlags
        if flags.contains(.command) { return flags.contains(.shift) ? .foregroundTab : .backgroundTab }
        return .currentTab
    }

    func openBookmark(_ url: URL, _ disposition: OpenDisposition) {
        if disposition == .currentTab, selectedTab == nil { open(url, disposition: .foregroundTab); return }
        open(url, disposition: disposition, allowSwitch: false)
    }

    /// Beside the page you're on, as a split; alone in a tab when there's nothing to split with.
    func openBookmarkInSplit(_ url: URL) {
        guard let current = selectedTab else { open(url, disposition: .foregroundTab); return }
        // The new tab opens as part of the change, so ⌘Z closes it again.
        pageChange(String(localized: "Split View", comment: "Undo action name, shown in the Edit menu as Undo Split View.")) { [tabManager] in
            let tab = tabManager.newTab(url: url, select: false)
            if tabManager.canSplit(current, with: tab) { tabManager.makeSplit(current, with: tab) } else { tabManager.select(tab) }
        }
    }

    /// Every bookmark in a folder and the folders in it, in tabs behind this one; past 10 it asks first.
    func openAllBookmarks(in folder: UUID) {
        let tree = BookmarkStore.shared.tree(bookmarkProfile)
        let pages = tree.pages(in: folder).compactMap(\.url)
        guard !pages.isEmpty else { return }
        guard pages.count > Self.openAllAsksPast else { openBehind(pages); return }
        let name = BookmarkStore.name(of: folder, in: tree)
        let message = tree.children(of: folder).contains(where: \.isFolder)
            ? String(localized: "Each page in “\(name)” and the folders inside it opens in a new tab.", comment: "Message of the sheet that asks before Open All in Tabs opens many tabs at once. The folder's name.")
            : String(localized: "Each page in “\(name)” opens in a new tab.", comment: "Message of the sheet that asks before Open All in Tabs opens many tabs at once, from a folder with no folders inside. The folder's name.")
        ConfirmSheet.show(in: root.overlay, title: String(localized: "Open \(pages.count) tabs?", comment: "Title of the sheet that asks before Open All in Tabs opens many tabs from a folder at once (more than 10)."),
                          message: message,
                          confirmTitle: String(localized: "Open All", comment: "Button in the sheet that asks before Open All in Tabs opens many tabs from a folder at once.")) { [weak self] confirmed in
            if confirmed { self?.openBehind(pages) }
        }
    }

    /// Bookmarks chosen together on the page: several behind open in order as one change, else each as a click would.
    func openBookmarks(_ urls: [URL], _ disposition: OpenDisposition) {
        guard disposition == .backgroundTab, urls.count > 1 else { urls.forEach { openBookmark($0, disposition) }; return }
        openBehind(urls)
    }

    /// In tabs behind this one, in order. One change, so a single ⌘Z closes them all again.
    private func openBehind(_ urls: [URL]) {
        pageChange(String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs.")) { [tabManager] in
            tabManager.newTabs(urls.map { ($0, nil) }, select: false)
        }
    }

    /// Links pasted as a list, in tabs behind this one that load once you go to them; past 10 it asks first (#1037).
    func openLinks(_ links: [LinkList.Link]) {
        // One change, so a single ⌘Z closes them all again.
        let open = { [weak self] in
            guard let self else { return }
            self.pageChange(String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs.")) { [tabManager] in
                tabManager.newUnloadedTabs(links)
            }
        }
        guard links.count > Self.openAllAsksPast else { open(); return }
        ConfirmSheet.show(in: root.overlay, title: String(localized: "Open \(links.count) tabs?", comment: "Title of the sheet that asks before Open All in Tabs opens many tabs from a folder at once (more than 10)."),
                          message: String(localized: "Each link opens in a new tab and loads when you go to it.", comment: "Message of the sheet that asks before many links pasted as a list open in tabs at once."),
                          confirmTitle: String(localized: "Open All", comment: "Button in the sheet that asks before Open All in Tabs opens many tabs from a folder at once.")) { confirmed in
            if confirmed { open() }
        }
    }

    // MARK: Menus

    /// A bookmark's or folder's right-click menu, in the bar and on the page. Several chosen on the page: what all of
    /// them can do.
    func bookmarkMenu(for ids: [UUID], profile: UUID? = nil) -> NSMenu {
        typealias M = SidebarMenus
        let tree = BookmarkStore.shared.tree(profile ?? bookmarkProfile)
        let items = ids.compactMap { tree[$0] }
        let keeps = !tabManager.isPrivate
        if items.count > 1 {
            let urls = items.flatMap { $0.isFolder ? tree.pages(in: $0.id).compactMap(\.url) : [$0.url].compactMap { $0 } }
            let open = urls.isEmpty ? [] : [M.Item(String(localized: "Open \(urls.count) in New Tabs", comment: "Item in the right-click menu of several bookmarks chosen on the Bookmarks page: opens each in a tab behind. Always two or more."),
                                                   symbol: M.Symbol.openAll) { [weak self] in self?.openBookmarks(urls, .backgroundTab) }]
            let delete = keeps ? [M.Item(Self.deleteTitle, symbol: M.Symbol.remove, destructive: true) { [weak self] in self?.deleteBookmarks(items.map(\.id)) }] : []
            return M.menu([open, delete])
        }
        guard let item = items.first else { return NSMenu() }
        let edit: [NSMenuItem]
        if item.isFolder {
            let open = tree.pages(in: item.id).isEmpty ? [] : [M.Item(String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs."),
                                                                      symbol: M.Symbol.openAll) { [weak self] in self?.openAllBookmarks(in: item.id) }]
            edit = keeps && !tree.isRoot(item.id) ? [
                M.Item(String(localized: "Rename…", comment: "Item in the right-click menu of a bookmarks folder, in the bookmarks bar or on the Bookmarks page."), symbol: M.Symbol.edit) { [weak self] in self?.renameBookmarkFolder(item.id) },
                M.Item(Self.deleteTitle, symbol: M.Symbol.remove, destructive: true) { [weak self] in self?.deleteBookmarks([item.id]) },
            ] : []
            return M.menu([open, edit])
        }
        guard let url = item.url else { return NSMenu() }
        var open = [
            M.Item(String(localized: "Open in New Tab", comment: "Item in the right-click menu of a bookmark, in the bookmarks bar or on the Bookmarks page."), symbol: M.Symbol.newTab) { [weak self] in self?.open(url, disposition: .foregroundTab, allowSwitch: false) },
            M.Item(String(localized: "Open in New Window", comment: "Item in the right-click menu of a bookmark, in the bookmarks bar or on the Bookmarks page."), symbol: M.Symbol.newWindow) { [weak self] in self?.open(url, disposition: .newWindow) },
        ]
        if selectedTab != nil {
            open.append(M.Item(String(localized: "Open in Split View", comment: "Item in the right-click menu of a bookmark: opens it beside the page you're on."), symbol: M.Symbol.split) { [weak self] in self?.openBookmarkInSplit(url) })
        }
        let copy = [M.Item(String(localized: "Copy Link", comment: "Item in the right-click menu of a bookmark: copies its address."), symbol: M.Symbol.copyLink) { [weak self] in self?.copyLink(url, title: item.title) }]
        edit = keeps ? [
            M.Item(String(localized: "Edit…", comment: "Item in the right-click menu of a bookmark: changes its name and address."), symbol: M.Symbol.edit) { [weak self] in self?.editBookmark(item.id) },
            M.Item(Self.deleteTitle, symbol: M.Symbol.remove, destructive: true) { [weak self] in self?.deleteBookmarks([item.id]) },
        ] : []
        return M.menu([open, copy, edit])
    }

    static var deleteTitle: String { String(localized: "Delete", comment: "Item in the right-click menu of a bookmark or a bookmarks folder.") }

    // MARK: Editing

    /// Asks for a bookmark's name and address.
    func editBookmark(_ id: UUID) {
        let profile = bookmarkProfile
        guard !tabManager.isPrivate, let item = BookmarkStore.shared.tree(profile)[id], let url = item.url else { return }
        let name = FilledField(placeholder: String(localized: "Name", comment: "Placeholder of the name field in the sheet that edits a bookmark."))
        name.stringValue = item.title
        name.placeholder = CommandRanker.displayURL(url)
        let address = FilledField(placeholder: String(localized: "Address", comment: "Placeholder of the address field in the sheet that edits a bookmark."))
        address.stringValue = url.absoluteString
        let typed = { () -> URL? in
            let text = address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let found = URL(string: text).flatMap { BookmarkAddress.canBookmark($0) ? $0 : nil } ?? CommandRanker.url(from: text)
            return BookmarkAddress.canBookmark(found) ? found : nil
        }
        FormSheet.show(in: root.overlay, title: String(localized: "Edit Bookmark", comment: "Title of the sheet that changes a bookmark's name and address."), symbol: "bookmark",
                       rows: [FormSheet.Row(label: String(localized: "Name", comment: "Label of the name field in the sheet that edits a bookmark."), view: name),
                              FormSheet.Row(label: String(localized: "Address", comment: "Label of the address field in the sheet that edits a bookmark."), view: address)],
                       confirmTitle: String(localized: "Save", comment: "Button of the sheet that edits a bookmark."),
                       canConfirm: { typed() != nil }) { [weak self] confirmed in
            guard confirmed, let newURL = typed() else { return }
            let title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            self?.bookmarkChange(String(localized: "Edit Bookmark", comment: "Undo action name, shown in the Edit menu as Undo Edit Bookmark."), profile: profile) { tree in
                tree.rename(id, to: title)
                tree.setURL(id, to: newURL)
            }
        }
    }

    /// Asks for a folder's new name.
    func renameBookmarkFolder(_ id: UUID) {
        let profile = bookmarkProfile
        let tree = BookmarkStore.shared.tree(profile)
        guard !tabManager.isPrivate, let item = tree[id], item.isFolder, !tree.isRoot(id) else { return }
        let name = FilledField(placeholder: String(localized: "Name", comment: "Placeholder of the field that renames a bookmarks folder."))
        name.stringValue = item.title
        let trimmed = { name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        FormSheet.show(in: root.overlay, title: String(localized: "Rename Folder", comment: "Title of the sheet that renames a bookmarks folder."), symbol: "folder",
                       rows: [FormSheet.Row(label: nil, view: name)],
                       confirmTitle: String(localized: "Rename", comment: "Button of the sheet that renames a bookmarks folder."),
                       canConfirm: { !trimmed().isEmpty }) { [weak self] confirmed in
            guard confirmed else { return }
            let title = trimmed()
            self?.bookmarkChange(String(localized: "Rename Folder", comment: "Undo action name, shown in the Edit menu as Undo Rename Folder."), profile: profile) { $0.rename(id, to: title) }
        }
    }
}
