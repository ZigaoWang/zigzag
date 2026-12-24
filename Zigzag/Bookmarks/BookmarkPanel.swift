import AppKit

/// The panel Bookmark Page… opens at the top of the page (#630): the bookmark is already made, and here its name and folder can
/// change. Done, Return, Esc or a click elsewhere keep what's in it; Remove takes the bookmark out.
final class BookmarkPanel: FloatingPanelView, NSTextFieldDelegate {
    private(set) static weak var current: BookmarkPanel?
    static func isOpen(in window: NSWindow?) -> Bool { current?.superview != nil && current?.window === window }

    private let header = DialogHeader(title: "")
    private let nameLabel = Label(String(localized: "Name", comment: "Label of the name field in the panel Bookmark Page… opens over a bookmarked page."), font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
    private let folderLabel = Label(String(localized: "Folder", comment: "Label of the folder menu in the panel Bookmark Page… opens over a bookmarked page."), font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
    let name = FilledField(placeholder: String(localized: "Name", comment: "Placeholder of the name field in the panel Bookmark Page… opens over a bookmarked page."))
    let folder = DropdownButton()
    let newFolder = FilledField(placeholder: String(localized: "New Folder", comment: "Placeholder of the field that names a new folder in the panel Bookmark Page… opens over a bookmarked page."))
    private let buttons = DialogButtons()
    let done = PillButton(title: String(localized: "Done", comment: "Button that closes the panel Bookmark Page… opens, keeping the bookmark as it is now."), style: .prominent)
    let remove = PillButton(title: String(localized: "Remove", comment: "Button in the panel Bookmark Page… opens: takes the bookmark out again."), style: .quiet)

    let bookmarkID: UUID
    private let profile: UUID
    private weak var controller: BrowserWindowController?
    /// The folders the menu offers, in its order.
    private(set) var folderIDs: [UUID] = []
    private var monitors: [Any] = []
    private var tabsToken: SignalToken?
    private var isClosing = false

    private let pad = Tokens.Dialog.padding
    private let gap = Tokens.Space.x3
    private let rowHeight = Tokens.Metric.controlHeight

    private init(bookmark id: UUID, profile: UUID, isNew: Bool, controller: BrowserWindowController) {
        bookmarkID = id
        self.profile = profile
        self.controller = controller
        super.init(frame: NSRect(x: 0, y: 0, width: Tokens.Dialog.width, height: 0))
        radius = Tokens.Radius.panel
        let tree = BookmarkStore.shared.tree(profile)
        let item = tree[id]
        header.title.stringValue = isNew ? String(localized: "Bookmark Added", comment: "Title of the panel Bookmark Page… opens after bookmarking the page.")
            : String(localized: "Edit Bookmark", comment: "Title of the panel Bookmark Page… opens on a page that's already bookmarked.")
        header.subtitle.stringValue = item?.url.map(CommandRanker.displayURL) ?? ""
        if let url = item?.url, let icon = BookmarkIcons.shared.icon(for: url) { header.setImage(icon) } else { header.setSymbol("bookmark", tint: Tokens.Color.icon) }
        name.stringValue = item?.title ?? ""
        // A bookmark without a name shows its address here, and keeps no name while the field stays empty.
        if let url = item?.url { name.placeholder = CommandRanker.displayURL(url) }
        name.field.delegate = self
        newFolder.isHidden = true
        refreshFolders(selecting: tree.parent(of: id) ?? tree.other)
        folder.actions = [DropdownButton.Action(title: String(localized: "New Folder…", comment: "Item at the foot of the folder menu in the panel Bookmark Page… opens: names a new folder for the bookmark."), symbol: "folder.badge.plus") { [weak self] in
            self?.showNewFolder(true)
        }]
        folder.onSelect = { [weak self] _ in self?.showNewFolder(false) }
        buttons.leading = [remove]
        buttons.trailing = [done]
        buttons.stacksWhenNarrow = true
        [header, nameLabel, name, folderLabel, folder, newFolder, buttons].forEach { addSubview($0) }
        done.onClick = { [weak self] _ in self?.close(keeping: true) }
        remove.onClick = { [weak self] _ in self?.close(keeping: false) }
        frame.size = NSSize(width: buttons.dialogWidth(), height: measuredHeight(for: buttons.dialogWidth()))
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Each folder named with the folders it's in ("Bookmarks Bar › Work"), the Bookmarks Bar's first.
    static func folderChoices(in tree: BookmarkTree) -> [(id: UUID, title: String)] {
        var path: [UUID: String] = [:]
        return tree.folders.map { entry in
            let own = BookmarkStore.name(of: entry.item.id, in: tree)
            let title = tree.parent(of: entry.item.id).flatMap { path[$0] }.map { String(localized: "\($0) › \(own)", comment: "A folder in the folder menu of the panel Bookmark Page… opens, after the folders it's in, like “Bookmarks Bar › Work”.") } ?? own
            path[entry.item.id] = title
            return (entry.item.id, title)
        }
    }

    private func refreshFolders(selecting id: UUID) {
        let choices = Self.folderChoices(in: BookmarkStore.shared.tree(profile))
        folderIDs = choices.map(\.id)
        folder.options = choices.map { DropdownButton.Option(title: $0.title, image: Tokens.Symbol.image("folder", size: Tokens.Symbol.compactGlyph)) }
        folder.selectedIndex = folderIDs.firstIndex(of: id) ?? 0
    }

    private func showNewFolder(_ showing: Bool) {
        guard newFolder.isHidden == showing else { return }
        newFolder.isHidden = !showing
        newFolder.stringValue = ""
        let old = frame
        frame = NSRect(x: old.minX, y: old.minY, width: old.width, height: measuredHeight(for: old.width))
        needsLayout = true
        if showing { window?.makeFirstResponder(newFolder.field) }
    }

    private func measuredHeight(for width: CGFloat) -> CGFloat {
        let inner = width - pad * 2
        let rows = CGFloat(newFolder.isHidden ? 2 : 3)
        return pad + header.height(for: inner) + Tokens.Dialog.gap + rows * rowHeight + (rows - 1) * gap + Tokens.Dialog.gap + buttons.height(for: inner) + pad
    }

    private func layoutContent() {
        let w = bounds.width, inner = w - pad * 2
        header.frame = NSRect(x: pad, y: pad, width: inner, height: header.height(for: inner))
        let labels = ceil(max(nameLabel.intrinsicContentSize.width, folderLabel.intrinsicContentSize.width)) + Tokens.Space.x3
        let controlX = pad + labels, controlW = inner - labels
        var y = header.frame.maxY + Tokens.Dialog.gap
        for (label, control) in [(nameLabel, name as NSView), (folderLabel, folder as NSView)] {
            control.frame = NSRect(x: controlX, y: y, width: controlW, height: rowHeight)
            label.frame = NSRect(x: pad - Label.inset, y: y + label.centeredY(in: rowHeight), width: labels, height: label.lineHeight)
            y += rowHeight + gap
        }
        if !newFolder.isHidden {
            newFolder.frame = NSRect(x: controlX, y: y, width: controlW, height: rowHeight)
            y += rowHeight + gap
        }
        buttons.frame = NSRect(x: pad, y: y - gap + Tokens.Dialog.gap, width: inner, height: buttons.height(for: inner))
    }

    // MARK: Showing

    /// Shows the panel for bookmark `id` at the top of the window's page.
    static func show(_ id: UUID, profile: UUID, isNew: Bool, in controller: BrowserWindowController) {
        current?.close(keeping: true)
        controller.closeFloatingPanels()
        let editor = BookmarkPanel(bookmark: id, profile: profile, isNew: isNew, controller: controller)
        editor.slidesFromTop = true
        controller.root.overlay.addSubview(editor)
        editor.place()
        editor.present()
        current = editor
        controller.window?.makeFirstResponder(editor.name.field)
        editor.name.field.currentEditor()?.selectAll(nil)
        editor.watch()
    }

    /// At the top of the page, in its middle.
    private func place() {
        guard let controller, let overlay = superview else { return }
        let area = controller.selectedTab.flatMap(controller.pageFrame(showing:)) ?? overlay.bounds
        let width = min(buttons.dialogWidth(), area.width - Tokens.Space.x6)
        frame = NSRect(x: round(area.midX - width / 2), y: area.minY + Tokens.Space.x3, width: width, height: measuredHeight(for: width))
    }

    private func watch() {
        guard let window = controller?.window else { return }
        monitors.append(EventMonitors.add(matching: .keyDown) { [weak self] event in
            guard let self, event.window === window, !self.isClosing, MenuPanel.current == nil, !ConfirmSheet.isUp(over: self) else { return event }
            // Another field you're typing in, as Find's, keeps its keys.
            if let text = window.firstResponder as? NSText, !text.isDescendant(of: self) { return event }
            // A word still being composed (Chinese, Japanese) keeps its Return.
            if (window.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
            switch event.keyCode {
            case 36, 76, 53: self.close(keeping: true); return nil
            default: return event
            }
        } as Any)
        // A click anywhere else keeps what's in it and closes it; a menu it opened is its own.
        monitors.append(EventMonitors.add(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, event.window === window, MenuPanel.current == nil else { return event }
            let point = self.convert(event.locationInWindow, from: nil)
            if !self.bounds.contains(point) { self.close(keeping: true) }
            return event
        } as Any)
        tabsToken = controller?.tabManager.changed.observe { [weak self] change in
            if case .selection = change { self?.close(keeping: true) }
        }
    }

    // MARK: Closing

    /// Keeps the name and folder as they are in it (one ⌘Z), or takes the bookmark out.
    func close(keeping: Bool) {
        guard !isClosing else { return }
        isClosing = true
        monitors.forEach(EventMonitors.remove)
        monitors = []
        tabsToken = nil
        if Self.current === self { Self.current = nil }
        if let controller {
            if keeping { commit(in: controller) } else {
                controller.bookmarkChange(String(localized: "Remove Bookmark", comment: "Undo action name, shown in the Edit menu as Undo Remove Bookmark."), profile: profile) { [bookmarkID] in $0.remove([bookmarkID]) }
            }
            if let window = controller.window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: self) {
                window.makeFirstResponder(controller.selectedWebView)
            }
        }
        dismiss()
    }

    private func commit(in controller: BrowserWindowController) {
        let tree = BookmarkStore.shared.tree(profile)
        guard let item = tree[bookmarkID] else { return }
        let title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedFolder = newFolder.isHidden ? "" : newFolder.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = folderIDs.indices.contains(folder.selectedIndex) ? folderIDs[folder.selectedIndex] : tree.other
        let renamed = title != item.title
        guard renamed || !typedFolder.isEmpty || chosen != tree.parent(of: bookmarkID) else { return }
        controller.bookmarkChange(String(localized: "Edit Bookmark", comment: "Undo action name, shown in the Edit menu as Undo Edit Bookmark."), profile: profile) { [bookmarkID] tree in
            if renamed { tree.rename(bookmarkID, to: title) }
            var target = chosen
            if !typedFolder.isEmpty {
                let made = BookmarkItem.folder(typedFolder)
                tree.add(made, to: chosen)
                target = made.id
            }
            if target != tree.parent(of: bookmarkID) { tree.move([bookmarkID], to: target, at: tree.children(of: target).count) }
            tree.lastFolder = target
        }
    }

    #if DEBUG
    /// Chooses a folder in the menu, as a click would.
    func debugChoose(folder id: UUID) {
        if let index = folderIDs.firstIndex(of: id) { folder.selectedIndex = index }
    }

    func debugNewFolder(_ name: String) {
        showNewFolder(true)
        newFolder.stringValue = name
    }
    #endif
}
