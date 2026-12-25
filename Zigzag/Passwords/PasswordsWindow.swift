import AppKit

/// Every saved password in one place, laid out as Zigzag's pages are (`Tokens.Page`), a sibling of Settings and
/// History: the wordmark and "Passwords" over a column of kinds (All, Weak, Reused, Never Saved) at the left; the
/// chosen kind's name, the search and Import and Export across the top; the sites under it; the chosen login's
/// details at the right. Locked until Touch ID (or the Mac's password); locks again when the Mac sleeps. Passwords
/// stay dots until revealed, and copies clear themselves from the clipboard.
final class PasswordsWindowController: NSWindowController, NSWindowDelegate {
    static var shared: PasswordsWindowController?

    /// Opens the window, searching for `query` when given (a site whose sign-in had no saved password).
    static func show(searching query: String? = nil) {
        if let shared {
            shared.window?.makeKeyAndOrderFront(nil)
            if let query { (shared.window?.contentView as? PasswordsView)?.search(for: query) }
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = String(localized: "Passwords", comment: "Title of the Passwords window.")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 760, height: 480)
        window.backgroundColor = Tokens.Color.surface
        // Passwords on screen stay out of screenshots and screen sharing (a debug copy on its own test vault aside,
        // so its layout can be checked).
        window.sharingType = PasswordStore.isTestVault ? .readOnly : .none
        let view = PasswordsView(frame: window.contentLayoutRect)
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        let controller = PasswordsWindowController(window: window)
        window.delegate = controller
        if !AppDelegate.isHostingTests { window.setFrameAutosaveName("Passwords") }
        if !window.setFrameUsingName("Passwords") { window.center() }
        shared = controller
        controller.showWindow(nil)
        if let query { view.search(for: query) }
        view.unlock()
    }

    /// Changes to a login that aren't saved yet ask first; the window stays until that's answered.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let view = sender.contentView as? PasswordsView, view.hasUnsavedEdits else { return true }
        view.leaveEditing { [weak sender] in sender?.close() }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        // Closing doesn't lock: reopening soon after shouldn't ask again. Sleep, screen lock or time does.
        Self.shared = nil
    }

    /// ⌘F finds a login, as it finds a page in History.
    @objc func showFindBar(_ sender: Any?) { (window?.contentView as? PasswordsView)?.focusSearch() }
}

extension PasswordsWindowController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(showFindBar(_:)) || (window?.contentView as? PasswordsView)?.isLocked == false
    }
}

private enum Category: CaseIterable {
    case all, weak, reused, never

    var title: String {
        switch self {
        case .all: String(localized: "All Passwords", comment: "A kind of password in the Passwords window's column, and the list's title: every saved password.")
        case .weak: String(localized: "Weak", comment: "A kind of password in the Passwords window's column: easy to guess.")
        case .reused: String(localized: "Reused", comment: "A kind of password in the Passwords window's column: used on more than one site.")
        case .never: String(localized: "Never Saved", comment: "A kind of entry in the Passwords window's column: sites where the person chose never to save a password.")
        }
    }

    var symbol: String {
        switch self {
        case .all: "key"
        case .weak: "exclamationmark.triangle"
        case .reused: "arrow.triangle.2.circlepath"
        case .never: "nosign"
        }
    }
}

/// A kind of password in the column, with how many there are.
private final class CategoryItem: ListItem {
    let category: Category

    init(_ category: Category) {
        self.category = category
        super.init(title: category.title, symbol: category.symbol)
        setAccessibilityRole(.radioButton)
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class PasswordsView: NSView {
    private let column = FlippedView()
    private let columnTitle = PageTitleView(String(localized: "Passwords", comment: "Title over the column of kinds in the Passwords window."))
    private let columnEdge = ColorView(color: Tokens.Color.separator)
    private var items: [CategoryItem] = []
    private let header = PageHeader()
    private let paneTitle = PageTitleView(String(localized: "All Passwords", comment: "A kind of password in the Passwords window's column, and the list's title: every saved password."))
    private let search = FilledField.search(String(localized: "Search sites and usernames", comment: "Placeholder of the search field in the Passwords window."))
    private let importButton = PillButton(title: String(localized: "Import…", comment: "Button in the Passwords window that imports passwords."), symbol: "square.and.arrow.down", style: .plain)
    private let exportButton = PillButton(title: String(localized: "Export", comment: "Button in the Passwords window that exports passwords to a file."), symbol: "square.and.arrow.up", style: .plain)
    private let listScroll = NSScrollView()
    private let list = FlippedView()
    private let listEdge = ColorView(color: Tokens.Color.separator)
    private let detail: DetailView
    private let empty = PageEmptyView()
    private let locked = PageEmptyView()
    private let vault: PasswordStore

    private var credentials: [Credential] = []
    private var neverSites: [Origin] = []
    private var weak: Set<UUID> = []
    private var reused: Set<UUID> = []
    private var category = Category.all
    private var selection: UUID?
    private var selectedNever: Origin?
    private var rows: [SiteRow] = []
    /// Every row made so far, by what it says: a search takes rows out and puts them back rather than making them again.
    private var made: [SiteRow.Content: SiteRow] = [:]
    private var changeObserver: Any?
    private var sleepObservers: [PasswordAuthentication.LockObserver] = []
    private(set) var isLocked = true

    init(frame: NSRect, vault: PasswordStore = .shared) {
        self.vault = vault
        detail = DetailView(vault: vault)
        super.init(frame: frame)
        wantsLayer = true
        items = Category.allCases.map { category in
            let item = CategoryItem(category)
            item.onClick = { [weak self] _ in self?.choose(category) }
            return item
        }
        ([columnTitle] + items as [NSView]).forEach { column.addSubview($0) }
        [column, columnEdge, header, listScroll, listEdge, detail, empty, locked].forEach { addSubview($0) }
        header.leading = paneTitle
        header.trailing = [search, importButton, exportButton]
        importButton.toolTip = String(localized: "Import passwords from another browser or a file", comment: "Tooltip of the Import button in the Passwords window.")
        exportButton.toolTip = String(localized: "Export passwords to a file", comment: "Tooltip of the Export button in the Passwords window.")
        importButton.onClick = { _ in ImportWindowController.show() }
        exportButton.onClick = { [weak self] _ in self?.export() }
        search.field.delegate = self
        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.automaticallyAdjustsContentInsets = false
        listScroll.documentView = list
        listScroll.useSlimScroller()
        listScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(listScrolled), name: NSView.boundsDidChangeNotification, object: listScroll.contentView)
        let unlockButton = PillButton(title: String(localized: "Unlock", comment: "Button in the locked Passwords window: unlocks with Touch ID or the Mac's password."), symbol: "lock.open", style: .prominent)
        unlockButton.onClick = { [weak self] _ in self?.unlock() }
        locked.action = unlockButton
        importPasswords.onClick = { _ in ImportWindowController.show() }
        tryAgain.onClick = { [weak self] _ in
            guard let self else { return }
            self.isLoadingVault = true
            self.updateEmpty()
            self.reload()
        }
        empty.action = importPasswords
        // Out of the list at once, without waiting for the vault to be read again.
        detail.onDeleted = { [weak self] id in
            guard let self else { return }
            credentials.removeAll { $0.id == id }
            weak.remove(id)
            reused.remove(id)
            refreshCounts()
            rebuildList(keepsPlace: true)
            reload()
        }
        detail.onAllowSaving = { [weak self] origin in
            guard let self else { return }
            Task { @MainActor in
                await vault.setNeverSave(false, on: origin)
                neverSites.removeAll { $0 == origin }
                refreshCounts()
                rebuildList(keepsPlace: true)
                reload()
            }
        }
        // A search may have left it out of the list meanwhile.
        detail.onCanceled = { [weak self] in self?.rebuildList() }
        changeObserver = NotificationCenter.default.addObserver(forName: PasswordStore.didChange, object: nil, queue: .main) { [weak self] _ in
            // By whether the list is on screen: the unlock itself runs out long before the window closes.
            MainActor.assumeIsolated { if let self, !self.isLocked { self.reload() } }
        }
        sleepObservers = PasswordAuthentication.observeLocking { [weak self] in self?.lock() }
        // Still unlocked from a moment ago: straight to the passwords, no locked screen in between.
        setLocked(!PasswordAuthentication.isUnlocked)
        refreshCounts()
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = cgColor(Tokens.Color.surface)
        // The column of kinds in its window's theme, the same one its wordmark takes: a light tint of the space when
        // it's shown in a browser window, the plain form gray in a window of its own.
        column.wantsLayer = true
        column.layer?.backgroundColor = cgColor(Brand.Theme.for(self).wash)
    }
    private lazy var themeToken: SignalToken = Brand.themeChanged.observe { [weak self] in self?.needsDisplay = true }
    private lazy var iconToken: SignalToken = FaviconStore.shared.updated.observe { [weak self] site in
        guard let self else { return }
        for row in made.values where row.iconKey == site { row.showIcon() }
        detail.showIcon(for: site)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        _ = themeToken
        _ = iconToken
        needsDisplay = true
    }

    isolated deinit {
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        sleepObservers.forEach { $0.remove() }
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func listScrolled() {
        header.showsEdge = listScroll.contentView.bounds.minY > 0
        fetchIconsInView()
    }

    /// Asks only for the icons missing from the rows in view, not for a whole vault's at once.
    private func fetchIconsInView() {
        guard !listScroll.isHidden else { return }
        let area = NSRect(origin: listScroll.contentView.bounds.origin, size: listScroll.frame.size)
        for row in rows where !row.hasIcon && row.frame.intersects(area) {
            if let url = row.origin.url { FaviconStore.shared.prefetch(for: url) }
        }
    }

    // MARK: Locking

    func unlock() {
        Task { @MainActor in
            locked.action?.isEnabled = false
            locked.text = Self.lockedPrompt
            let ok = await PasswordAuthentication.authenticate(String(localized: "see your saved passwords", comment: "Why Touch ID is asked for, finishing the sentence macOS starts with “Zigzag is trying to”."), keepUnlockedFor: PasswordAuthentication.unlockDuration)
            locked.action?.isEnabled = true
            guard ok else { locked.text = String(localized: "Not unlocked. Try again when you’re ready.", comment: "Shown in the locked Passwords window after Touch ID was cancelled or failed."); return }
            setLocked(false)
            reload()
        }
    }

    private static let lockedPrompt = String(localized: "Your passwords are locked. Unlock with Touch ID or your Mac’s password.", comment: "Shown in the locked Passwords window.")

    private func lock() {
        PasswordAuthentication.lock()
        if asksAboutEdits { ConfirmSheet.cancelAll(in: self) }
        detail.show(nil)
        setLocked(true)
    }

    /// True from unlocking until the vault is read, so an empty state never flashes before the list arrives.
    private var isLoadingVault = false
    /// The keychain wouldn't give up the list: say so, rather than look like there are no passwords at all.
    private var readFailed = false
    private let importPasswords = PillButton(title: String(localized: "Import Passwords…", comment: "Button in the empty Passwords window."), style: .prominent)
    private let tryAgain = PillButton(title: String(localized: "Try Again", comment: "Button in the Passwords window after the passwords couldn't be read."), style: .prominent)

    private func setLocked(_ isLocked: Bool) {
        self.isLocked = isLocked
        locked.text = Self.lockedPrompt
        locked.isHidden = !isLocked
        // Locked, the page is just its title and the way in: no kinds, no counts, no search.
        ([columnEdge, header, listScroll, listEdge, detail, empty] + items as [NSView]).forEach { $0.isHidden = isLocked }
        if isLocked {
            locked.appear()
        } else {
            isLoadingVault = true
            updateEmpty()
        }
        needsLayout = true
    }

    // MARK: Data

    /// The vault being read; a newer read takes its place, so the list never goes back to before a change.
    private var reading: Task<Void, Never>?

    private func reload() {
        reading?.cancel()
        reading = Task { @MainActor in
            var all: [Credential] = [], failed = false
            do { all = try await vault.all() } catch { failed = true }
            all.sort { ($0.origin.displayName, $0.username.lowercased()) < ($1.origin.displayName, $1.username.lowercased()) }
            let never = await vault.neverSaveSites().sorted { ($0.displayName, $0.description) < ($1.displayName, $1.description) }
            // Health is worked out from the passwords themselves, read once, then let go.
            var entries: [(id: UUID, origin: Origin, password: SecretString)] = []
            for credential in all {
                guard !Task.isCancelled else { return }
                if let password = try? await vault.password(for: credential.id) { entries.append((credential.id, credential.origin, password)) }
            }
            let snapshot = entries
            let checked = await Task.detached(priority: .userInitiated) {
                (Set(snapshot.filter { PasswordHealth.isWeak($0.password) }.map(\.id)), Set(PasswordHealth.reused(snapshot).flatMap { $0 }))
            }.value
            entries.removeAll()
            guard !Task.isCancelled else { return }
            credentials = all
            readFailed = failed
            neverSites = never
            weak = checked.0
            reused = checked.1
            isLoadingVault = false
            let current = Set(all.map(SiteRow.Content.init) + never.map(SiteRow.Content.init(never:)))
            made = made.filter { current.contains($0.key) }
            refreshCounts()
            rebuildList(keepsPlace: true)
        }
    }

    private func refreshCounts() {
        for item in items {
            let n: Int
            switch item.category {
            case .all: n = credentials.count
            case .weak: n = weak.count
            case .reused: n = reused.count
            case .never: n = neverSites.count
            }
            item.detail = n == 0 ? "" : n.formatted()
            item.isSelected = item.category == category
        }
        paneTitle.title = category.title
        exportButton.isEnabled = !credentials.isEmpty
        header.needsLayout = true
    }

    private func choose(_ category: Category) {
        guard category != self.category else { return }
        leaveEditing { [weak self] in
            guard let self else { return }
            self.category = category
            selection = nil
            selectedNever = nil
            refreshCounts()
            rebuildList()
            listScroll.contentView.scroll(to: .zero)
        }
    }

    var hasUnsavedEdits: Bool { detail.hasUnsavedEdits }
    private var asksAboutEdits = false

    /// Goes on with `leave`, once you've said what happens to changes that aren't saved yet.
    func leaveEditing(_ leave: @escaping () -> Void) {
        guard hasUnsavedEdits else { return leave() }
        guard !asksAboutEdits else { return }
        asksAboutEdits = true
        ConfirmSheet.choose(in: self, title: String(localized: "Save your changes?", comment: "Title of the question in the Passwords window when you leave a login you were editing without saving."),
                            message: String(localized: "Your changes will be lost if you don’t save them.", comment: "Message of the question in the Passwords window when you leave a login you were editing without saving."),
                            confirmTitle: String(localized: "Save", comment: "Button that saves the changes to a login in the Passwords window."),
                            alternateTitle: String(localized: "Don’t Save", comment: "Button in the Passwords window's question about unsaved changes to a login: goes on without them.")) { [weak self] choice in
            guard let self else { return }
            asksAboutEdits = false
            switch choice {
            case .confirm: detail.saveEdits(then: leave)
            case .alternate: detail.endEditing(); leave()
            case .cancel: break
            }
        }
    }

    private var query: String { search.stringValue.trimmingCharacters(in: .whitespaces).lowercased() }

    private var visibleCredentials: [Credential] {
        let base: [Credential]
        switch category {
        case .all, .never: base = credentials
        case .weak: base = credentials.filter { weak.contains($0.id) }
        case .reused: base = credentials.filter { reused.contains($0.id) }
        }
        guard !query.isEmpty else { return base }
        return base.filter { $0.origin.host.contains(query) || $0.username.lowercased().contains(query) || $0.title.lowercased().contains(query) }
    }

    private var visibleNever: [Origin] {
        query.isEmpty ? neverSites : neverSites.filter { $0.host.contains(query) }
    }

    /// `keepsPlace`: once the chosen one is gone from the vault, the one now in its place is chosen. A new search or
    /// kind starts at the first.
    private func rebuildList(keepsPlace: Bool = false) {
        let place = keepsPlace ? rows.firstIndex(where: \.isSelected) : nil
        let contents: [SiteRow.Content]
        if category == .never {
            let shown = visibleNever
            contents = shown.map(SiteRow.Content.init(never:))
            selectedNever = chosen(selectedNever, in: shown, place: place)
        } else {
            let shown = visibleCredentials
            contents = shown.map(SiteRow.Content.init)
            // Changes that aren't saved yet stay in front of you, whatever the list shows.
            if !hasUnsavedEdits { selection = chosen(selection, in: shown.map(\.id), place: place) }
        }
        // A site kept twice (once synced, once only here) has one row.
        var listed = Set<SiteRow.Content>()
        rows = contents.filter { listed.insert($0).inserted }.map(row(for:))
        // In the list's order, which VoiceOver and Tab follow.
        list.subviews = rows
        needsLayout = true
        updateSelection(animated: false)
        updateEmpty()
    }

    private func row(for content: SiteRow.Content) -> SiteRow {
        if let row = made[content] { return row }
        let row = SiteRow(content)
        row.onClick = { [weak self] _ in
            if let id = content.credentialID { self?.select(id) } else { self?.selectNever(content.origin) }
        }
        made[content] = row
        return row
    }

    /// `id` while it's still shown, else the one now at `place`, else the first.
    private func chosen<ID: Equatable>(_ id: ID?, in shown: [ID], place: Int?) -> ID? {
        if let id, shown.contains(id) { return id }
        guard let last = shown.indices.last else { return nil }
        if id != nil { detail.movedOn = Date() }
        return shown[min(place ?? 0, last)]
    }

    private func select(_ id: UUID) {
        guard id != selection else { return }
        leaveEditing { [weak self] in
            self?.selection = id
            self?.updateSelection(animated: true)
        }
    }

    private func selectNever(_ origin: Origin) {
        guard origin != selectedNever else { return }
        selectedNever = origin
        updateSelection(animated: true)
    }

    private func updateSelection(animated: Bool) {
        if category == .never {
            rows.forEach { $0.setSelected($0.origin == selectedNever, animated: animated) }
            detail.showNever(selectedNever)
        } else {
            rows.forEach { $0.setSelected($0.credentialID == selection, animated: animated) }
            let credential = credentials.first { $0.id == selection }
            // Gone from the vault meanwhile, what you typed stays until you leave it.
            guard credential != nil || !hasUnsavedEdits else { return }
            detail.show(credential, isWeak: credential.map { weak.contains($0.id) } ?? false, isReused: credential.map { reused.contains($0.id) } ?? false)
        }
        if animated { detail.settle() }
    }

    private func updateEmpty() {
        guard !isLocked else { return }
        let nothing = rows.isEmpty
        let said = empty.isHidden || isLoadingVault ? nil : empty.text
        empty.isHidden = !nothing
        listScroll.isHidden = nothing
        // Changes that aren't saved yet stay in view, beside the words.
        detail.isHidden = nothing && !hasUnsavedEdits
        listEdge.isHidden = detail.isHidden
        guard nothing else { return }
        empty.showsAction = false
        empty.isNoMatch = !isLoadingVault && !readFailed && !query.isEmpty
        empty.action = readFailed ? tryAgain : importPasswords
        if isLoadingVault {
            empty.text = String(localized: "Opening your passwords…", comment: "Shown in the Passwords window while the saved passwords are read.")
        } else if readFailed {
            empty.text = String(localized: "Couldn’t read your passwords. Nothing was deleted.", comment: "Shown in the Passwords window when the Keychain wouldn't give up the passwords.")
            empty.showsAction = true
        } else if !query.isEmpty {
            empty.text = String(localized: "No sites or usernames match “\(search.stringValue)”.", comment: "Shown in the Passwords window when a search finds nothing. The placeholder is what was typed.")
        } else {
            switch category {
            case .all:
                empty.text = String(localized: "Passwords you save while signing in, or bring over from another browser, show up here.", comment: "Shown in the Passwords window with no passwords saved yet.")
                empty.showsAction = true
            case .weak: empty.text = String(localized: "No weak passwords. Every one is long and varied enough to stand up to guessing.", comment: "Shown in the Passwords window's Weak list when it's empty.")
            case .reused: empty.text = String(localized: "No reused passwords. Each site has a password of its own.", comment: "Shown in the Passwords window's Reused list when it's empty.")
            case .never: empty.text = String(localized: "Sites where you choose Never when Zigzag offers to save show up here, so you can change your mind.", comment: "Shown in the Passwords window's Never Saved list when it's empty. Never is the button in the save-password prompt.")
            }
        }
        // Another read of the vault that changes nothing doesn't bring the same words in again.
        if empty.text != said { empty.appear() }
    }

    // MARK: Export

    private func export() {
        guard !credentials.isEmpty else { return }
        let count = credentials.count
        ConfirmSheet.show(in: self, title: String(localized: "Export \(count) passwords?", comment: "Title of the sheet that confirms exporting passwords."),
                          message: String(localized: "The file isn’t protected: anyone who opens it can read every password. Keep it somewhere safe and delete it when you’re done.", comment: "Message of the sheet that confirms exporting passwords."),
                          confirmTitle: String(localized: "Export", comment: "Button in the sheet that confirms exporting passwords.")) { [weak self] confirmed in
            guard confirmed, let self else { return }
            Task { @MainActor in
                // Always asked fresh, even while unlocked.
                guard await PasswordAuthentication.authenticate(String(localized: "export your passwords", comment: "Why Touch ID is asked for, finishing the sentence macOS starts with “Zigzag is trying to”.")) else { return }
                let panel = NSSavePanel()
                panel.nameFieldStringValue = String(localized: "Zigzag Passwords.csv", comment: "The file name suggested when exporting passwords. Keep .csv.")
                panel.allowedContentTypes = [.commaSeparatedText]
                guard let window = self.window, await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
                do {
                    let written = try await PasswordExport.write(self.credentials, from: self.vault, to: url)
                    Toast.show(String(localized: "Exported \(written) passwords", comment: "Toast after passwords were exported to a file."), symbol: "square.and.arrow.up", duration: 2, over: self, area: self.detail.frame)
                } catch {
                    Toast.show(String(localized: "Couldn’t write the file. Choose another folder and try again.", comment: "Toast in the Passwords window when the export file couldn't be written."), symbol: "exclamationmark.triangle", duration: 3, over: self, area: self.detail.frame)
                }
            }
        }
    }

    #if DEBUG
    /// For the debug bridge: show a category, or the locked screen, without clicking.
    func debugShow(_ name: String) {
        switch name {
        case "lock": lock()
        case "open": setLocked(false); reload()
        case "reveal", "delete", "edit": detail.debugAction(name)
        default:
            if name.hasPrefix("row ") , let n = Int(name.dropFirst(4)), rows.indices.contains(n) {
                if let id = rows[n].credentialID { select(id) } else { selectNever(rows[n].origin) }
            } else if name.hasPrefix("size ") {
                let n = name.split(separator: " ").dropFirst().compactMap { Double($0) }
                if n.count == 2 { window?.setContentSize(NSSize(width: n[0], height: n[1])) }
            } else if name.hasPrefix("find ") {
                search(for: String(name.dropFirst(5)))
            } else if let category = Category.allCases.first(where: { "\($0)" == name }) {
                choose(category)
            }
        }
    }
    #endif

    // MARK: Layout

    /// Wide enough, the kinds have their names; narrower, just their symbols.
    private var isCompact: Bool { bounds.width < 900 }

    override func layout() {
        super.layout()
        let top = Tokens.Page.windowTop
        let line = Tokens.Metric.hairline
        let gutter = Tokens.Page.gutter, inset = Tokens.Page.rowInset
        let compact = isCompact
        let columnWidth = compact ? Tokens.Space.x16 : Tokens.Page.columnWidth
        column.frame = NSRect(x: 0, y: 0, width: columnWidth, height: bounds.height)
        columnEdge.frame = NSRect(x: columnWidth, y: 0, width: line, height: bounds.height)
        // The title where Settings has its own, under the traffic lights. Locked, it's all the page shows, with room.
        columnTitle.frame = NSRect(x: gutter, y: top + Tokens.Page.headerTop, width: max(columnWidth - gutter * 2, columnTitle.fittingWidth + Tokens.Space.x2),
                                   height: Tokens.Page.controlHeight)
        columnTitle.isHidden = compact && !isLocked
        var y = top + Tokens.Page.headerHeight + Tokens.Space.x1
        for item in items {
            item.isCompact = compact
            if compact {
                let side = Tokens.Space.x10
                item.frame = NSRect(x: (columnWidth - side) / 2, y: y, width: side, height: side)
                y += side + 2
            } else {
                item.frame = NSRect(x: gutter - inset, y: y, width: columnWidth - (gutter - inset) * 2, height: Tokens.Page.rowHeight)
                y += Tokens.Page.rowHeight + 2
            }
        }

        let area = NSRect(x: columnWidth + line, y: 0, width: max(0, bounds.width - columnWidth - line), height: bounds.height)
        header.frame = NSRect(x: area.minX, y: top, width: area.width, height: Tokens.Page.headerHeight)
        // The pane's title lines up with the sites' names under it.
        let rowX = Tokens.Space.x3
        header.contentFrame = (rowX + CardRow.inset, area.width - gutter)
        // Under the header: the sites, a hairline, and the chosen one.
        let bodyY = header.frame.maxY
        let bodyHeight = max(0, bounds.height - bodyY)
        let listWidth = Tokens.Page.listWidth
        listScroll.frame = NSRect(x: area.minX, y: bodyY, width: listWidth, height: bodyHeight)
        listEdge.frame = NSRect(x: listScroll.frame.maxX, y: bodyY, width: line, height: bodyHeight)
        detail.frame = NSRect(x: listEdge.frame.maxX, y: bodyY, width: max(0, area.maxX - listEdge.frame.maxX), height: bodyHeight)
        let rowHeight = Tokens.Page.tallRowHeight
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(x: rowX, y: Tokens.Space.x2 + CGFloat(index) * (rowHeight + Tokens.Metric.rowGap), width: listWidth - rowX * 2, height: rowHeight)
        }
        let listHeight = Tokens.Space.x4 + CGFloat(rows.count) * (rowHeight + Tokens.Metric.rowGap)
        list.frame = NSRect(x: 0, y: 0, width: listWidth, height: max(listScroll.contentSize.height, listHeight))
        fetchIconsInView()
        empty.frame = detail.isHidden ? NSRect(x: area.minX, y: bodyY, width: area.width, height: bodyHeight) : listScroll.frame
        locked.frame = bounds
    }
}

extension PasswordsView: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) { rebuildList() }

    func focusSearch() {
        guard !isLocked else { return }
        window?.makeFirstResponder(search.field)
    }

    func search(for text: String) {
        search.stringValue = text
        rebuildList()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let ids = rows.compactMap(\.credentialID)
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            guard category != .never, !ids.isEmpty else { return false }
            let index = ids.firstIndex { $0 == selection } ?? -1
            let next = selector == #selector(NSResponder.moveDown(_:)) ? min(index + 1, ids.count - 1) : max(index - 1, 0)
            select(ids[next])
            if let row = rows.first(where: { $0.credentialID == ids[next] }) { list.scrollToVisible(row.frame.insetBy(dx: 0, dy: -Tokens.Space.x2)) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            guard !search.stringValue.isEmpty else { return false }
            search.stringValue = ""
            rebuildList()
            return true
        default:
            return false
        }
    }
}

// MARK: - Empty and locked

/// Nothing to show, the way History says it: the wordmark, faint and large, a quiet sentence under it, and at most
/// one thing to do.
private final class PageEmptyView: NSView {
    private let mark = WordmarkView()
    private let label = NSTextField(wrappingLabelWithString: "")
    var action: PillButton? {
        didSet { oldValue?.removeFromSuperview(); action.map { addSubview($0) }; needsLayout = true }
    }
    var showsAction = true { didSet { action?.isHidden = !showsAction; needsLayout = true } }
    /// A search that found nothing: the line sits where the results would start, as every search's does.
    var isNoMatch = false { didSet { needsLayout = true } }
    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue; needsLayout = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = Tokens.Font.body()
        label.textColor = Tokens.Color.textSecondary
        label.alignment = .center
        label.isSelectable = false
        // Faded as one piece, as History's is, so its strokes don't darken where they cross.
        markHolder.wantsLayer = true
        markHolder.alphaValue = Tokens.EmptyState.markOpacity
        markHolder.addSubview(mark)
        [markHolder, label].forEach { addSubview($0) }
        refreshColors()
    }

    private let markHolder = NSView()

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance { mark.color = Tokens.Color.textPrimary }
    }

    /// Eases in, rather than snapping, when it takes the page's place.
    func appear() {
        guard window != nil, !isHidden else { return }
        layoutSubtreeIfNeeded()
        Brand.enter([mark, label, action].compactMap { $0 }.filter { !$0.isHidden })
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        appear()
    }

    static let markWidth = Tokens.EmptyState.markWidth

    override func layout() {
        super.layout()
        let width = min(bounds.width - Tokens.Space.x8 * 2, Tokens.EmptyState.textWidth)
        // No watermark: the sentence and the one thing to do, as every other empty list says it.
        markHolder.isHidden = true
        let markHeight: CGFloat = -Tokens.EmptyState.markGap
        let textHeight = ceil(label.sizeThatFits(NSSize(width: width, height: 400)).height)
        let showsButton = action != nil && showsAction
        let total = markHeight + Tokens.EmptyState.markGap + textHeight + (showsButton ? Tokens.EmptyState.actionGap + Tokens.Page.controlHeight : 0)
        // A little above the middle, where the eye rests.
        var y = isNoMatch ? Tokens.EmptyState.noMatchY(in: bounds, lineHeight: textHeight) - markHeight - Tokens.EmptyState.markGap
            : round((bounds.height - total) / 2.3)
        markHolder.frame = NSRect(x: round((bounds.width - Self.markWidth) / 2), y: y, width: Self.markWidth, height: markHeight)
        mark.frame = markHolder.bounds
        y = markHolder.frame.maxY + Tokens.EmptyState.markGap
        label.frame = NSRect(x: round((bounds.width - width) / 2), y: y, width: width, height: textHeight)
        y = label.frame.maxY + Tokens.EmptyState.actionGap
        if let action {
            let w = max(action.fittingWidth, Tokens.Dialog.minButtonWidth)
            action.frame = NSRect(x: round((bounds.width - w) / 2), y: y, width: w, height: Tokens.Page.controlHeight)
        }
    }
}

// MARK: - Site rows

/// A site in the list: its icon, its name over the username, the soft card when chosen.
private final class SiteRow: InteractiveView {
    /// What a row stands for and says.
    nonisolated struct Content: Hashable {
        let origin: Origin
        let credentialID: UUID?
        let title: String
        let subtitle: String

        init(_ credential: Credential) {
            origin = credential.origin
            credentialID = credential.id
            title = credential.title.isEmpty ? credential.origin.displayName : credential.title
            subtitle = credential.shownUsername
        }

        init(never origin: Origin) {
            self.origin = origin
            credentialID = nil
            title = origin.displayName
            subtitle = origin.scheme == "https" ? String(localized: "Never offer to save", comment: "Under a site in the Passwords window's Never Saved list.") : origin.description
        }
    }

    let origin: Origin
    let credentialID: UUID?
    /// What `FaviconStore.updated` names its site by.
    let iconKey: String?
    private(set) var hasIcon = false
    private let icon = FaviconView()
    private let title: Label
    private let subtitle: Label
    private var animatesNext = false

    init(_ content: Content) {
        origin = content.origin
        credentialID = content.credentialID
        iconKey = FaviconStore.shared.iconKey(for: content.origin.url)
        // A list of places on a page: the row's title over its explanation, as Settings and History set them.
        title = Label(content.title, font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
        subtitle = Label(content.subtitle, font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        showIcon()
        title.lineBreakMode = .byTruncatingTail
        subtitle.lineBreakMode = .byTruncatingMiddle
        [icon, title, subtitle].forEach { addSubview($0) }
        setAccessibilityRole(.row)
        setAccessibilityLabel(String(localized: "\(content.title), \(content.subtitle)", comment: "What VoiceOver says for a row in the Passwords window: the site, then the username."))
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    func showIcon() {
        let own = SiteIcon.own(of: origin)
        hasIcon = own != nil
        icon.image = own ?? SiteIcon.letter(for: origin)
    }

    /// Chosen by a click, the card moves to it; on a rebuilt list it's simply there.
    func setSelected(_ selected: Bool, animated: Bool) {
        animatesNext = animated
        isSelected = selected
        animatesNext = false
    }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon
        icon.frame = NSRect(x: CardRow.inset, y: round((bounds.height - side) / 2), width: side, height: side)
        let x = icon.frame.maxX + CardRow.inset - Label.inset
        let top = round((bounds.height - title.lineHeight - subtitle.lineHeight) / 2)
        title.frame = NSRect(x: x, y: top, width: bounds.width - x - CardRow.inset, height: title.lineHeight)
        subtitle.frame = NSRect(x: x, y: title.frame.maxY, width: bounds.width - x - CardRow.inset, height: subtitle.lineHeight)
    }

    override func stateDidChange(animated: Bool) { applyRowStyle(animated: animated || animatesNext) }
}

/// A site's favicon, or its first letter on a soft tile when there's none yet.
private enum SiteIcon {
    static func image(for origin: Origin) -> NSImage { own(of: origin) ?? letter(for: origin) }

    static func own(of origin: Origin) -> NSImage? { origin.url.flatMap { FaviconStore.shared.cachedIcon(for: $0) } }

    static func letter(for origin: Origin) -> NSImage {
        let letter = String(origin.displayName.first.map { String($0).uppercased() } ?? "?")
        let side = Tokens.Metric.favicon
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            Tokens.Color.fieldFill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: Tokens.Radius.control, yRadius: Tokens.Radius.control).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: Tokens.Font.small(.medium), .foregroundColor: Tokens.Color.textSecondary]
            let size = (letter as NSString).size(withAttributes: attributes)
            (letter as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
            return true
        }
    }
}

// MARK: - Detail

private final class DetailView: NSView, NSTextFieldDelegate {
    private let icon = FaviconView()
    private let title = Label("", font: Tokens.Font.title(.semibold), color: Tokens.Color.textPrimary)
    private let subtitle = Label("", font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    private let warning = WarningBanner()
    /// The login's details as quiet grouped rows, as Settings groups its own.
    private let card = FormGroup()
    private let usernameRow = FieldRow(name: String(localized: "Username", comment: "Name of a field of a saved login in the Passwords window."))
    private let passwordRow = FieldRow(name: String(localized: "Password", comment: "Name of a field of a saved login in the Passwords window."))
    private let websiteRow = FieldRow(name: String(localized: "Website", comment: "Name of a field of a saved login in the Passwords window."))
    private let notesRow = FieldRow(name: String(localized: "Notes", comment: "Name of a field of a saved login in the Passwords window."))
    private let editButton = PillButton(title: String(localized: "Edit", comment: "Button on a saved login in the Passwords window."), style: .plain)
    private let deleteButton = PillButton(title: String(localized: "Delete", comment: "Button on a saved login in the Passwords window."), style: .plain)
    private let saveButton = PillButton(title: String(localized: "Save", comment: "Button that saves the changes to a login in the Passwords window."), style: .prominent)
    private let cancelButton = PillButton(title: String(localized: "Cancel", comment: "Button that stops editing a login in the Passwords window."), style: .plain)
    private let usernameField = FilledField(placeholder: String(localized: "Username", comment: "Name of a field of a saved login in the Passwords window."))
    private let passwordField = FilledField(placeholder: String(localized: "Password", comment: "Name of a field of a saved login in the Passwords window."))
    private let notesField = FilledField(placeholder: String(localized: "Notes", comment: "Name of a field of a saved login in the Passwords window."))
    private let neverBody = NSTextField(wrappingLabelWithString: "")
    private let allowButton = PillButton(title: String(localized: "Allow Saving", comment: "Button for a Never Saved site in the Passwords window: offer to save its passwords again."), style: .prominent)

    private let vault: PasswordStore
    private var credential: Credential?
    private var neverOrigin: Origin?
    private var revealed: SecretString?
    /// What the fields held as the edit began.
    private var loaded: (username: String, password: SecretString, notes: String)?
    private var isEditing: Bool { loaded != nil }
    /// Something in the fields was changed since.
    var hasUnsavedEdits: Bool {
        guard let loaded else { return false }
        return usernameField.stringValue != loaded.username || notesField.stringValue != loaded.notes
            || !loaded.password.matches(SecretString(passwordField.stringValue))
    }
    private var isDeleting = false
    /// When what's shown last gave way to the next one by itself. A press right after, like a double-click's second,
    /// was meant for the one before.
    var movedOn = Date.distantPast
    private var takesPress: Bool { Toast.acceptsAction(shownAt: movedOn) }
    var onDeleted: ((UUID) -> Void)?
    var onAllowSaving: ((Origin) -> Void)?
    var onCanceled: (() -> Void)?

    init(vault: PasswordStore) {
        self.vault = vault
        super.init(frame: .zero)
        title.lineBreakMode = .byTruncatingTail
        neverBody.font = Tokens.Font.body()
        neverBody.textColor = Tokens.Color.textSecondary
        neverBody.isSelectable = false
        [icon, title, subtitle, warning, card, editButton, deleteButton, saveButton, cancelButton, neverBody, allowButton].forEach { addSubview($0) }
        let rows = [websiteRow, usernameRow, passwordRow, notesRow]
        rows.forEach { card.add($0) }
        // One column of names, as wide as its longest in any language.
        let nameWidth = rows.map(\.fittingNameWidth).max() ?? 0
        rows.forEach { $0.nameWidth = max($0.nameWidth, nameWidth) }
        deleteButton.isDestructive = true
        passwordField.field.font = .monospacedSystemFont(ofSize: Tokens.TypeSize.body, weight: .regular)

        usernameRow.actions = [("doc.on.doc", String(localized: "Copy Username", comment: "Tooltip of a button by a login's username in the Passwords window."), { [weak self] in self?.copyUsername() })]
        passwordRow.actions = [("eye", String(localized: "Show Password", comment: "Tooltip of a button by a login's password in the Passwords window."), { [weak self] in self?.toggleReveal() }),
                               ("doc.on.doc", String(localized: "Copy Password", comment: "Tooltip of a button by a login's password in the Passwords window."), { [weak self] in self?.copyPassword() })]
        websiteRow.actions = [("arrow.up.forward.app", String(localized: "Open Website", comment: "Tooltip of a button by a login's website in the Passwords window."), { [weak self] in self?.openWebsite() })]
        editButton.onClick = { [weak self] _ in self?.beginEditing() }
        cancelButton.onClick = { [weak self] _ in self?.cancelEditing() }
        saveButton.onClick = { [weak self] _ in self?.saveEdits() }
        deleteButton.onClick = { [weak self] _ in self?.delete() }
        [usernameField, passwordField, notesField].forEach { $0.field.delegate = self }
        allowButton.onClick = { [weak self] _ in
            guard let self, takesPress, let origin = neverOrigin else { return }
            onAllowSaving?(origin)
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    func show(_ credential: Credential?, isWeak: Bool = false, isReused: Bool = false) {
        // Changed since it was shown, its password goes back to dots.
        if credential != self.credential { revealed = nil }
        if isEditing, credential?.id != self.credential?.id { endEditing() }
        self.credential = credential
        neverOrigin = nil
        guard let credential else { subviews.forEach { $0.isHidden = true }; return }
        subviews.forEach { $0.isHidden = false }
        [neverBody, allowButton].forEach { $0.isHidden = true }
        icon.image = SiteIcon.image(for: credential.origin)
        title.stringValue = credential.title.isEmpty ? credential.origin.displayName : credential.title
        let changed = credential.modified.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Words.locale))
        subtitle.stringValue = String(localized: "Last changed \(changed)", comment: "Under a saved login's name in the Passwords window. The placeholder is a date, like Nov 8, 2026.")
        if credential.isPendingGenerated { subtitle.stringValue = credential.shownUsername }
        usernameRow.value = credential.username.isEmpty ? String(localized: "No username", comment: "Shown in place of a login's username when it has none.") : credential.username
        usernameRow.isPlaceholder = credential.username.isEmpty
        usernameRow.showsActions = !credential.username.isEmpty
        updatePasswordRow()
        websiteRow.value = credential.origin.displayName + (credential.origin.port.map { ":\($0)" } ?? "")
        notesRow.value = credential.notes
        if credential.isPendingGenerated {
            // Said first: until the site takes it, the account's saved password is the one that signs in.
            warning.set(String(localized: "Zigzag made this strong password for a form on this site. It takes the place of the account’s saved password once the site accepts it; until then, the old one stays saved too.", comment: "Note on a generated password in the Passwords window that the site hasn't been seen to accept yet."), color: Tokens.Color.accent, symbol: "key.fill")
        } else if isReused {
            warning.set(String(localized: "This password is used on other sites. If one of them leaks, this account is at risk too. Change it on the site, then update it here.", comment: "Warning on a reused password in the Passwords window."), color: Tokens.Color.caution)
        } else if isWeak {
            warning.set(String(localized: "This password is easy to guess. Change it on the site, and use a strong password Zigzag makes for you.", comment: "Warning on a weak password in the Passwords window."), color: Tokens.Color.warning)
        }
        warning.isHidden = !(isWeak || isReused || credential.isPendingGenerated)
        applyEditing()
        needsLayout = true
    }

    func showNever(_ origin: Origin?) {
        credential = nil
        revealed = nil
        neverOrigin = origin
        subviews.forEach { $0.isHidden = true }
        guard let origin else { return }
        [icon, title, subtitle, neverBody, allowButton].forEach { $0.isHidden = false }
        icon.image = SiteIcon.image(for: origin)
        title.stringValue = origin.displayName
        subtitle.stringValue = origin.description
        neverBody.stringValue = String(localized: "Zigzag won’t offer to save passwords on this site. Allow it, and the next time you sign in there you’ll be asked again.", comment: "Shown for a Never Saved site in the Passwords window.")
        needsLayout = true
    }

    /// `site`'s icon has just arrived.
    func showIcon(for site: String) {
        guard let origin = credential?.origin ?? neverOrigin, FaviconStore.shared.iconKey(for: origin.url) == site else { return }
        icon.image = SiteIcon.image(for: origin)
    }

    private func updatePasswordRow() {
        if let revealed {
            passwordRow.value = revealed.withUnsafeString { $0 }
            passwordRow.isMonospaced = true
            passwordRow.actions[0].symbol = "eye.slash"
            passwordRow.actions[0].tip = String(localized: "Hide Password", comment: "Tooltip of the button that hides a shown password in the Passwords window.")
        } else {
            passwordRow.value = String(repeating: "•", count: 12)
            passwordRow.isMonospaced = false
            passwordRow.actions[0].symbol = "eye"
            passwordRow.actions[0].tip = String(localized: "Show Password", comment: "Tooltip of a button by a login's password in the Passwords window.")
        }
    }

    #if DEBUG
    func debugAction(_ name: String) {
        switch name {
        case "reveal": toggleReveal()
        case "delete": delete()
        case "edit": beginEditing()
        default: break
        }
    }
    #endif

    // MARK: Actions

    private func password() async -> SecretString? {
        guard let credential, await PasswordAuthentication.authenticate(String(localized: "show your password for \(credential.origin.displayName)", comment: "Why Touch ID is asked for, finishing the sentence macOS starts with “Zigzag is trying to”. The placeholder is a site, like github.com."), keepUnlockedFor: PasswordAuthentication.unlockDuration) else { return nil }
        return try? await vault.password(for: credential.id)
    }

    private func toggleReveal() {
        if revealed != nil { revealed = nil; updatePasswordRow(); return }
        let id = credential?.id
        Task { @MainActor in
            let secret = await password()
            // Another login chosen while Touch ID was up: its password isn't the one asked for.
            guard credential?.id == id else { return }
            revealed = secret
            updatePasswordRow()
        }
    }

    private func copyUsername() {
        guard let credential else { return }
        Clipboard.copy(credential.username, concealed: false)
        toast(String(localized: "Username copied", comment: "Toast in the Passwords window."))
    }

    private func copyPassword() {
        Task { @MainActor in
            guard let secret = await password() else { return }
            secret.withUnsafeString { Clipboard.copy($0, concealed: true) }
            toast(String(localized: "Password copied. It leaves the clipboard in 90 seconds.", comment: "Toast in the Passwords window."))
        }
    }

    private func openWebsite() {
        guard let url = credential?.origin.url else { return }
        WindowManager.shared.openExternal(url)
    }

    private func delete() {
        guard let credential, !isDeleting, takesPress else { return }
        isDeleting = true
        Task { @MainActor in
            defer { isDeleting = false }
            // Kept in memory only, so Undo can put it back.
            // Unreadable: deleting now would offer an Undo that can't bring it back.
            guard let kept = try? await vault.password(for: credential.id) else {
                toast(String(localized: "Couldn’t delete it. Try again.", comment: "Toast in the Passwords window when a login couldn't be deleted."))
                return
            }
            do { try await vault.delete(credential.id) } catch {
                toast(String(localized: "Couldn’t delete it. Try again.", comment: "Toast in the Passwords window when a login couldn't be deleted."))
                return
            }
            onDeleted?(credential.id)
            guard let host = superview else { return }
            let area = frame
            Toast.show(String(localized: "Deleted \(credential.origin.displayName)", comment: "Toast after a login is deleted in the Passwords window. The placeholder is a site, like github.com."), symbol: "trash", action: (String(localized: "Undo", comment: "Button in the toast after a login is deleted."), { [weak host, vault] in
                Task { @MainActor in
                    do {
                        try await vault.add(credential, password: kept)
                    } catch {
                        if let host { Toast.show(String(localized: "Couldn’t put it back", comment: "Toast when undoing a deleted login failed."), symbol: "exclamationmark.triangle", duration: 4, over: host, area: area) }
                    }
                }
            }), duration: Toast.undoDuration, over: host, area: frame)
        }
    }

    private func beginEditing() {
        guard let credential else { return }
        Task { @MainActor in
            // Another login chosen while Touch ID was up: this one isn't on screen to edit any more.
            guard let secret = await password(), self.credential?.id == credential.id else { return }
            usernameField.stringValue = credential.username
            passwordField.stringValue = secret.withUnsafeString { $0 }
            notesField.stringValue = credential.notes
            loaded = (usernameField.stringValue, secret, notesField.stringValue)
            applyEditing()
            window?.makeFirstResponder(usernameField.field)
        }
    }

    func endEditing() {
        loaded = nil
        passwordField.stringValue = ""
        applyEditing()
    }

    private func cancelEditing() {
        endEditing()
        onCanceled?()
    }

    /// `then` goes on once they're saved; if they can't be, the fields stay open.
    func saveEdits(then: (() -> Void)? = nil) {
        guard var edited = credential, let loaded else { return }
        let newPassword = SecretString(passwordField.stringValue)
        guard !newPassword.isEmpty else { toast(String(localized: "A password can’t be empty.", comment: "Toast when saving a login with its password cleared.")); return }
        edited.username = usernameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.notes = notesField.stringValue
        // Edited by hand, a generated password is yours like any other login.
        edited.isPendingGenerated = false
        edited.generatedFor = ""
        edited.modified = Date()
        // Left alone, it isn't written back: a page may have updated it since the fields opened.
        let changesPassword = !loaded.password.matches(newPassword)
        Task { @MainActor in
            do {
                try await vault.update(edited, password: changesPassword ? newPassword : nil)
                // Still showing the login that was saved: its fields close. Another one chosen meanwhile is left as it is.
                if credential?.id == edited.id {
                    revealed = nil
                    endEditing()
                }
                toast(String(localized: "Saved", comment: "Toast after changes to a login are saved."))
                then?()
            } catch PasswordStore.Failure.keychain(errSecDuplicateItem) {
                toast(String(localized: "This site already has a saved password for that username.", comment: "Toast in the Passwords window when a login is given a username that another login of the same site has."))
            } catch {
                toast(String(localized: "Couldn’t save the changes. Try again.", comment: "Toast when changes to a login couldn't be saved."))
            }
        }
    }

    /// While editing, Return saves and Esc cancels, from any of the fields.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard isEditing else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): saveEdits(); return true
        case #selector(NSResponder.cancelOperation(_:)): cancelEditing(); return true
        default: return false
        }
    }

    private func applyEditing() {
        let editing = isEditing && credential != nil
        usernameRow.editor = editing ? usernameField : nil
        passwordRow.editor = editing ? passwordField : nil
        notesRow.editor = editing ? notesField : nil
        websiteRow.isHidden = false
        notesRow.isHidden = !editing && (credential?.notes.isEmpty ?? true)
        editButton.isHidden = editing || credential == nil
        deleteButton.isHidden = editing || credential == nil
        saveButton.isHidden = !editing
        cancelButton.isHidden = !editing
        needsLayout = true
    }

    private func toast(_ text: String) {
        guard let host = superview else { return }
        Toast.show(text, duration: 2, over: host, area: frame)
    }

    /// A new login chosen: what's shown eases in, so the change reads as a change rather than a flicker.
    func settle() {
        guard window != nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.35
        fade.toValue = 1
        fade.duration = Tokens.Motion.state
        fade.timingFunction = Tokens.Motion.easeOut
        wantsLayer = true
        layer?.add(fade, forKey: "settle")
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        // The page's gutter around a column no wider than reading wants.
        let pad = Tokens.Page.gutter
        let width = max(0, min(bounds.width - pad * 2, Tokens.Page.detailWidth))
        let x = pad
        var y: CGFloat = Tokens.Space.x5
        let side = Tokens.Space.x10
        icon.frame = NSRect(x: x, y: y, width: side, height: side)
        let textX = icon.frame.maxX + Tokens.Space.x3
        let textWidth = max(0, width - (textX - x))
        let block = title.lineHeight + 2 + subtitle.lineHeight
        title.frame = NSRect(x: textX - Label.inset, y: y + round((side - block) / 2), width: textWidth, height: title.lineHeight)
        subtitle.frame = NSRect(x: textX - Label.inset, y: title.frame.maxY + 2, width: textWidth, height: subtitle.lineHeight)
        y = icon.frame.maxY + Tokens.Space.x6

        if neverOrigin != nil {
            let h = ceil(neverBody.sizeThatFits(NSSize(width: width, height: 200)).height)
            neverBody.frame = NSRect(x: x, y: y, width: width, height: h)
            y = neverBody.frame.maxY + Tokens.Space.x5
            allowButton.frame = NSRect(x: x, y: y, width: allowButton.fittingWidth, height: Tokens.Page.controlHeight)
            return
        }
        if !warning.isHidden {
            let h = warning.height(for: width)
            warning.frame = NSRect(x: x, y: y, width: width, height: h)
            y = warning.frame.maxY + Tokens.Space.x4
        }
        for row in [websiteRow, usernameRow, passwordRow, notesRow] { row.frame.size = NSSize(width: width, height: FieldRow.height) }
        card.frame = NSRect(x: x, y: y, width: width, height: card.fittingHeight(for: width))
        y = card.frame.maxY + Tokens.Space.x4
        let h = Tokens.Page.controlHeight
        if isEditing {
            let sw = max(saveButton.fittingWidth, Tokens.Dialog.minButtonWidth)
            saveButton.frame = NSRect(x: x + width - sw, y: y, width: sw, height: h)
            let cw = max(cancelButton.fittingWidth, Tokens.Dialog.minButtonWidth)
            cancelButton.frame = NSRect(x: saveButton.frame.minX - Tokens.Dialog.buttonGap - cw, y: y, width: cw, height: h)
        } else {
            let ew = max(editButton.fittingWidth, Tokens.Dialog.minButtonWidth)
            editButton.frame = NSRect(x: x, y: y, width: ew, height: h)
            let dw = max(deleteButton.fittingWidth, Tokens.Dialog.minButtonWidth)
            deleteButton.frame = NSRect(x: editButton.frame.maxX + Tokens.Dialog.buttonGap, y: y, width: dw, height: h)
        }
    }
}

/// One line of the detail card: a name on the left, the value, and small icon buttons on the right.
private final class FieldRow: NSView {
    private let nameLabel: Label
    private let valueLabel = Label("", font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
    private var buttons: [IconButton] = []
    /// As tall as a row in Settings' groups.
    static let height: CGFloat = 44
    var nameWidth: CGFloat = 88 { didSet { needsLayout = true } }
    var fittingNameWidth: CGFloat { nameLabel.inkWidth + Label.inset * 2 }

    var value: String {
        get { valueLabel.stringValue }
        set { valueLabel.stringValue = newValue }
    }
    var isPlaceholder = false { didSet { valueLabel.textColor = isPlaceholder ? Tokens.Color.textTertiary : Tokens.Color.textPrimary } }
    var isMonospaced = false {
        didSet { valueLabel.font = isMonospaced ? .monospacedSystemFont(ofSize: Tokens.TypeSize.body, weight: .regular) : Tokens.Font.body() }
    }
    var showsActions = true { didSet { showButtons() } }
    /// While editing, a field takes the value's place; the name stays.
    var editor: NSView? {
        didSet {
            // Taken out and put back, it would lose the cursor.
            guard editor !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let editor { addSubview(editor) }
            valueLabel.isHidden = editor != nil
            showButtons()
            needsLayout = true
        }
    }
    var actions: [(symbol: String, tip: String, run: () -> Void)] = [] {
        didSet {
            buttons.forEach { $0.removeFromSuperview() }
            buttons = actions.map { action in
                let button = IconButton(symbol: action.symbol, size: .compact, toolTip: action.tip)
                button.onClick = { _ in action.run() }
                addSubview(button)
                return button
            }
            showButtons()
            needsLayout = true
        }
    }

    private func showButtons() { buttons.forEach { $0.isHidden = !showsActions || editor != nil } }

    init(name: String) {
        nameLabel = Label(name, font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
        super.init(frame: .zero)
        valueLabel.isSelectable = false
        [nameLabel, valueLabel].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let pad = Tokens.Space.x3
        nameLabel.frame = NSRect(x: pad, y: nameLabel.centeredY(in: bounds.height), width: nameWidth, height: nameLabel.lineHeight)
        var right = bounds.width - Tokens.Space.x2
        for button in buttons.reversed() where !button.isHidden {
            let side = Tokens.Metric.compactIconButton
            button.frame = NSRect(x: right - side, y: (bounds.height - side) / 2, width: side, height: side)
            right = button.frame.minX - 2
        }
        let x = nameLabel.frame.maxX + Tokens.Space.x2
        if let editor {
            let h = Tokens.Page.controlHeight
            editor.frame = NSRect(x: x - Tokens.Space.x2, y: (bounds.height - h) / 2, width: bounds.width - x - Tokens.Space.x1, height: h)
        }
        valueLabel.frame = NSRect(x: x, y: valueLabel.centeredY(in: bounds.height), width: right - x - Tokens.Space.x2, height: valueLabel.lineHeight)
    }
}

private final class WarningBanner: NSView {
    private let icon = NSImageView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private var color = Tokens.Color.warning

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Radius.group
        layer?.cornerCurve = .continuous
        icon.image = Tokens.Symbol.image("exclamationmark.triangle.fill", size: Tokens.TypeSize.body)
        text.font = Tokens.Font.body()
        text.textColor = Tokens.Color.textPrimary
        text.isSelectable = false
        [icon, text].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    func set(_ message: String, color: NSColor, symbol: String = "exclamationmark.triangle.fill") {
        text.stringValue = message
        icon.image = Tokens.Symbol.image(symbol, size: Tokens.TypeSize.body)
        self.color = color
        icon.contentTintColor = color
        updateColors()
        needsLayout = true
    }

    func height(for width: CGFloat) -> CGFloat {
        ceil(text.sizeThatFits(NSSize(width: width - Tokens.Space.x12, height: 400)).height) + Tokens.Space.x3 * 2
    }

    private func updateColors() {
        // A soft wash of the warning's color: noticed, never loud.
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = color.withAlphaComponent(Tokens.Color.statusFillAlpha).cgColor }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    override func layout() {
        super.layout()
        let side = Tokens.Space.x4
        icon.frame = NSRect(x: Tokens.Space.x3, y: Tokens.Space.x3 + 1, width: side, height: side)
        let x = icon.frame.maxX + Tokens.Space.x3
        text.frame = NSRect(x: x, y: Tokens.Space.x3, width: bounds.width - x - Tokens.Space.x3, height: bounds.height - Tokens.Space.x3 * 2)
    }
}

// MARK: - Clipboard and export

enum Clipboard {
    private static var clearWork: DispatchWorkItem?

    /// Copies text. A concealed copy is marked so clipboard managers skip it, and is cleared after 90 seconds if
    /// it's still what's on the clipboard.
    static func copy(_ text: String, concealed: Bool, to board: NSPasteboard = .general) {
        // A concealed copy stays on this Mac: Universal Clipboard would hand it to your other devices, where the
        // 90-second clear never reaches.
        write(text, marked: concealed, to: board, currentHostOnly: concealed)
        clearWork?.cancel()
        clearWork = nil
        guard concealed else { ownCopy = nil; return }
        ownCopy = (board, board.changeCount)
        let work = DispatchWorkItem { clearIfStillOurs() }
        clearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
    }

    /// Clipboard change count after a concealed copy.
    private static var ownCopy: (board: NSPasteboard, count: Int)?

    /// Clears a concealed copy if nothing was copied since: after 90 seconds, or on quit.
    static func clearIfStillOurs() {
        clearWork?.cancel()
        clearWork = nil
        defer { ownCopy = nil }
        guard let own = ownCopy, own.board.changeCount == own.count else { return }
        own.board.clearContents()
    }

    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Writes `text` in one write. `marked` adds the concealed and transient types (nspasteboard.org) in the same
    /// write, so clipboard managers skip it.
    static func write(_ text: String, marked: Bool, to board: NSPasteboard, currentHostOnly: Bool = false) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if marked {
            item.setData(Data(), forType: concealedType)
            item.setData(Data(), forType: transientType)
        }
        board.prepareForNewContents(with: currentHostOnly ? .currentHostOnly : [])
        board.writeObjects([item])
    }
}

enum PasswordExport {
    /// The CSV every browser and password manager imports: name, url, username, password, note.
    /// Returns how many passwords went into the file: one that can't be read from the Keychain is left out.
    @discardableResult
    static func write(_ credentials: [Credential], from vault: PasswordStore, to url: URL) async throws -> Int {
        // Chrome's columns, which every password manager reads, and the one-time-code secret as Apple's Passwords
        // writes it, so codes come along too.
        var data = Data("name,url,username,password,note,otpauth\n".utf8)
        var written = 0
        defer { data.resetBytes(in: 0..<data.count) }
        for credential in credentials {
            guard let password = try? await vault.password(for: credential.id) else { continue }
            let line = password.withUnsafeString { secret in
                [field(credential.title.isEmpty ? credential.origin.displayName : credential.title), field(credential.origin.description),
                 field(credential.username), field(secret, neutralized: false), field(credential.notes), field(credential.otpAuth)]
                    .joined(separator: ",") + "\n"
            }
            data.append(Data(line.utf8))
            written += 1
        }
        try writePrivately(data, to: url)
        return written
    }

    /// Writes `data` to `url` as 0600 from the first byte: a new temp file created with those permissions, then moved
    /// into place. Nothing is left behind on failure.
    nonisolated static func writePrivately(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var moved = false
        defer { if !moved { unlink(temporary.path) } }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            // The umask only removes bits; force exactly 0600.
            guard fchmod(descriptor, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EPERM) }
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        }
        guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        moved = true
        // Remove the file if it ended up readable by others.
        do {
            let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
            if mode?.int16Value != 0o600 { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// One CSV field, quoted when it must be. Text a spreadsheet would run as a formula (starting with =, +, -, @,
    /// a tab or a return) gets a leading ' so opening the file can't run it. Not the password: it must stay exactly
    /// what it is for the file to sign you in anywhere.
    nonisolated static func field(_ text: String, neutralized: Bool = true) -> String {
        let text = neutralized && text.unicodeScalars.first.map({ "=+-@\t\r".unicodeScalars.contains($0) }) == true ? "'" + text : text
        return text.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
    }
}
