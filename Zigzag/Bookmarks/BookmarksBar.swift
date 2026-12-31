import AppKit

/// Bookmarks › Show Bookmarks Bar (#630): off until turned on, the same in every window.
enum BookmarksBar {
    static let key = "ShowBookmarksBar"
    static let shownChanged = Notification.Name("BookmarksBarShownChanged")

    static let iconsOnlyKey = "BookmarksBarIconsOnly"
    static var iconsOnly: Bool {
        get { UserDefaults.standard.bool(forKey: iconsOnlyKey) }
        set {
            guard newValue != iconsOnly else { return }
            UserDefaults.standard.set(newValue, forKey: iconsOnlyKey)
            NotificationCenter.default.post(name: shownChanged, object: nil)
        }
    }

    static var isShown: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            guard newValue != isShown else { return }
            UserDefaults.standard.set(newValue, forKey: key)
            NotificationCenter.default.post(name: shownChanged, object: nil)
        }
    }

    static func menuTitle(shown: Bool) -> String {
        shown ? String(localized: "Hide Bookmarks Bar", comment: "Bookmarks menu item, with ⇧⌘B, and an item in the bookmarks bar's right-click menu: hides the bar.")
              : String(localized: "Show Bookmarks Bar", comment: "Bookmarks menu item, with ⇧⌘B: shows the row of bookmarks over the page.")
    }
}

/// Site icons for bookmarks, read from Zigzag's icon files off the main thread and kept in memory: the bar and its
/// menus ask for many at once and never wait on the disk.
@MainActor
final class BookmarkIcons {
    static let shared = BookmarkIcons()
    private var images: [String: NSImage] = [:]
    private var asked: Set<String> = []
    private var fetched: Set<String> = []
    private var announcing = false
    let changed = Signal<Void>()
    private var token: SignalToken?

    private init() {
        // An icon arriving or changing for a site: read again.
        token = FaviconStore.shared.updated.observe { [weak self] key in
            guard let self, self.asked.contains(key) else { return }
            self.asked.remove(key)
            self.images[key] = nil
            self.announce()
        }
    }

    /// The icon kept for `url`'s site, if it's been read; a chosen icon first, as the sidebar shows it.
    func icon(for url: URL) -> NSImage? {
        if let chosen = SiteIcons.icon(for: url) { return IconChoice.pageIcon(chosen) }
        return FaviconStore.siteKey(for: url).flatMap { images[$0] }
    }

    /// Reads these sites' icons, each once; `fetch`: one that has none yet is fetched from its site, for the few the
    /// bar shows, never for a whole import.
    func want(_ urls: [URL], fetch: Bool = false) {
        for url in urls {
            guard let key = FaviconStore.siteKey(for: url), asked.insert(key).inserted else { continue }
            Task { [weak self] in
                guard let image = await FaviconStore.shared.storedIcon(for: url) else {
                    if fetch, self?.fetched.insert(key).inserted == true { FaviconStore.shared.prefetch(for: url) }
                    return
                }
                self?.images[key] = image
                self?.announce()
            }
        }
    }

    /// Many icons arriving together are said once.
    private func announce() {
        guard !announcing else { return }
        announcing = true
        DispatchQueue.main.async { [weak self] in
            self?.announcing = false
            self?.changed.send()
        }
    }
}

/// The row of the Bookmarks Bar's bookmarks and folders over the page (#630), on the window's frame as the sidebar's
/// rows are: an icon and a name each, a folder's menu on a click, and what doesn't fit in a » menu at the end.
final class BookmarksBarView: NSView {
    /// A chip is a toolbar button's height, and its icon sits in a toolbar button's middle: 26pt, the icon 5pt in.
    static let chipHeight: CGFloat = Tokens.Sidebar.button
    /// Every row above the page keeps this from the next: the toolbar's buttons from the bar's edges, the chips from
    /// the toolbar's buttons and from the page.
    static var rowGap: CGFloat { (TopBarView.height - chipHeight) / 2 }
    /// With nothing above it: its chips on the sidebar's top row's line (midway to the address), and the page
    /// starting where the sidebar's address does.
    static let heightAlone: CGFloat = Tokens.Sidebar.addressTop
    /// Under the bar above the page: a second row of buttons, `rowGap` under the bar's and above the page.
    static var heightUnderBar: CGFloat { chipHeight + rowGap }
    static let chipMaxWidth: CGFloat = 160
    /// Between two chips: the gap between two of the sidebar's rows.
    static let chipGap: CGFloat = Tokens.Sidebar.rowGap
    static let iconInset: CGFloat = (chipHeight - Tokens.Metric.favicon) / 2
    /// From the icon to the name, as in the sidebar's rows.
    static let titleGap: CGFloat = Tokens.Sidebar.iconGap
    static let titleTrailing: CGFloat = Tokens.Space.x2

    weak var controller: BrowserWindowController?
    /// The top bar height of this window; set by the window so this row's gaps follow that window's bar.
    var topBarHeight: CGFloat = TopBarView.height {
        didSet { if topBarHeight != oldValue { needsLayout = true } }
    }
    /// The row gap for this window's top bar.
    var rowGapForBar: CGFloat { (topBarHeight - Self.chipHeight) / 2 }
    /// This row's height under this window's top bar.
    var heightUnderBarForBar: CGFloat { Self.chipHeight + rowGapForBar }
    private(set) var chips: [BookmarkChip] = []
    let overflow = IconButton(symbol: "chevron.right.2", size: Tokens.Sidebar.button, symbolSize: Tokens.Sidebar.glyph, toolTip: String(localized: "More Bookmarks", comment: "Tooltip of the » button at the end of the bookmarks bar: the bookmarks that don't fit."))
    private let empty = Label(String(localized: "Bookmarks you put in the Bookmarks Bar show here.", comment: "In the bookmarks bar while it has nothing in it."), font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    /// Where a dragged bookmark or link would go: a 2pt accent line between two chips.
    private let dropLine = ColorView(color: .clear)
    /// Where the first chip's icon starts, from the bar's leading edge: on the column of what leads the row above
    /// (the traffic lights, or the first button's glyph), set by the window (`BrowserRootView.bookmarksColumn`).
    var iconStart: CGFloat = 0 { didSet { if iconStart != oldValue { needsLayout = true } } }
    /// Where the » ends, from the bar's trailing edge: where the row above's last button ends.
    var trailingInset: CGFloat = Tokens.Sidebar.edge { didSet { if trailingInset != oldValue { needsLayout = true } } }
    /// The chips' middle line, from the bar's top.
    var rowCenter: CGFloat = TopBarView.midY { didSet { if rowCenter != oldValue { needsLayout = true } } }
    /// The page's own color under it, when the bar above the page and this row are the top of the page's card;
    /// nil on the window's frame. Ink and washes follow it, as the bar's own buttons do.
    var ground: NSColor? {
        didSet {
            guard ground != oldValue else { return }
            appearance = PageBar.ink(on: ground, in: look)
            overflow.isOnPage = ground != nil
            overflow.ground = ground
            chips.forEach { $0.ground = ground }
            refreshInk()
        }
    }
    /// The window's light or dark, as `TopBarView.look`.
    var look: NSAppearance? {
        didSet {
            guard look?.name != oldValue?.name else { return }
            appearance = PageBar.ink(on: ground, in: look)
            refreshInk()
        }
    }
    /// How many of the bar's items have a chip; the rest are under ».
    private(set) var shownCount = 0
    private var items: [BookmarkItem] = []
    private var profile: UUID?
    private var tokens: [SignalToken] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(BookmarkStore.barName)
        overflow.isChrome = true
        overflow.onClick = { [weak self] _ in self?.showOverflow() }
        dropLine.wantsLayer = true
        dropLine.layer?.cornerRadius = 1
        dropLine.isHidden = true
        [empty, overflow, dropLine].forEach(addSubview)
        registerForDraggedTypes([.URL, .string])
        tokens = [
            BookmarkStore.shared.changed.observe { [weak self] profile in
                guard let self, profile == nil || profile == self.profile else { return }
                self.reload()
            },
            BookmarkIcons.shared.changed.observe { [weak self] in self?.refreshIcons() },
            Brand.themeChanged.observe { [weak self] in self?.refreshInk() },
        ]
    }

    required init?(coder: NSCoder) { fatalError() }

    private var iconsOnly = BookmarksBar.iconsOnly {
        didSet {
            guard oldValue != iconsOnly else { return }
            refreshIcons()
            needsLayout = true
        }
    }
    private var shownObserver: NSObjectProtocol?

    /// Takes its window: the profile its space is in, shown or hidden as Bookmarks › Show Bookmarks Bar says.
    func attach(to controller: BrowserWindowController) {
        self.controller = controller
        tokens.append(controller.tabManager.changed.observe { [weak self] change in
            guard let self, let controller = self.controller else { return }
            // Its space can move to another profile too.
            if change == .space || controller.bookmarkProfile != self.profile { self.reload() }
        })
        shownObserver = NotificationCenter.default.addObserver(forName: BookmarksBar.shownChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.iconsOnly = BookmarksBar.iconsOnly
                self?.controller?.root.showsBookmarksBar = BookmarksBar.isShown
            }
        }
        controller.root.showsBookmarksBar = BookmarksBar.isShown
        reload()
    }

    isolated deinit {
        if let shownObserver { NotificationCenter.default.removeObserver(shownObserver) }
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    private var isPrivate: Bool { controller?.tabManager.isPrivate ?? false }

    /// Shows the Bookmarks Bar of the window's profile as it is now.
    func reload() {
        let profile = controller?.bookmarkProfile ?? Profile.defaultID
        self.profile = profile
        let tree = BookmarkStore.shared.tree(profile)
        items = tree.children(of: tree.bar)
        BookmarkIcons.shared.want(items.compactMap(\.url), fetch: true)
        // Kept where they still stand for the same item, so a hovered chip doesn't flicker.
        let old = Dictionary(chips.map { ($0.itemID, $0) }, uniquingKeysWith: { a, _ in a })
        let made = items.map { item -> BookmarkChip in
            let chip = old[item.id] ?? BookmarkChip(itemID: item.id)
            chip.ground = ground
            chip.show(item, iconsOnly: iconsOnly)
            return chip
        }
        for chip in chips where !made.contains(where: { $0 === chip }) { chip.removeFromSuperview() }
        for chip in made where chip.superview !== self {
            addSubview(chip, positioned: .below, relativeTo: dropLine)
            wire(chip)
        }
        chips = made
        empty.isHidden = !items.isEmpty || !BookmarkStore.shared.isLoaded
        refreshInk()
        needsLayout = true
    }

    /// The quiet line an empty Bookmarks Bar shows.
    var showsEmptyLine: Bool { !empty.isHidden }

    private func refreshIcons() {
        for (chip, item) in zip(chips, items) { chip.show(item, iconsOnly: iconsOnly) }
    }

    private func refreshInk() {
        let theme = Brand.Theme.for(self)
        // On the page's own color the bar's controls take plain ink; on the frame, the space's.
        chips.forEach { $0.ink = ground == nil ? theme.rowInk : Tokens.Color.textPrimary }
        empty.textColor = ground == nil ? theme.quietInk : Tokens.Color.textSecondary
        dropLine.color = theme.accent
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshInk()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshInk()
        chips.forEach { $0.stateDidChange(animated: false) }
    }

    // MARK: Layout

    /// The chips' widths in order, and how many fit in `width` with room for » when not all do.
    static func fit(_ widths: [CGFloat], in width: CGFloat) -> Int {
        let total = widths.reduce(0) { $0 + $1 } + chipGap * CGFloat(max(0, widths.count - 1))
        guard total > width else { return widths.count }
        let room = width - Tokens.Metric.compactIconButton - chipGap
        var x: CGFloat = 0, count = 0
        for w in widths {
            guard x + w <= room else { break }
            x += w + chipGap
            count += 1
        }
        return count
    }

    override func layout() {
        super.layout()
        let mid = rowCenter, h = Self.chipHeight
        let start = iconStart - Self.iconInset
        let room = max(0, bounds.width - trailingInset)
        shownCount = Self.fit(chips.map(\.fittingWidth), in: room - start)
        var x: CGFloat = start
        for (i, chip) in chips.enumerated() {
            chip.isHidden = i >= shownCount
            guard i < shownCount else { continue }
            let w = chip.fittingWidth
            chip.frame = NSRect(x: x, y: mid - h / 2, width: w, height: h)
            x += w + Self.chipGap
        }
        overflow.isHidden = shownCount == chips.count
        overflow.frame = NSRect(x: room - h, y: mid - h / 2, width: h, height: h)
        empty.frame = NSRect(x: iconStart - Label.inset, y: round(mid - h / 2) + empty.centeredY(in: h), width: max(0, room - iconStart), height: empty.lineHeight)
    }

    /// What it shows and where, in the window's view: from where `slide` starts.
    var places: [ObjectIdentifier: NSRect] {
        Dictionary(uniqueKeysWithValues: shownViews.map { (ObjectIdentifier($0), $0.frame.offsetBy(dx: frame.minX, dy: frame.minY)) })
    }
    private var shownViews: [NSView] { (chips as [NSView] + [overflow, empty]).filter { !$0.isHidden } }

    /// With the bar at its new place, each bookmark glides from where it was (`old`, from `places`), as the controls in
    /// the row above do (`TopBarView.slideControls`). One there's room for only now comes along behind the others.
    func slide(from old: [ObjectIdentifier: NSRect], curve: Tokens.Motion.Curve) {
        layoutSubtreeIfNeeded()
        var shift: CGFloat = 0
        for view in shownViews {
            let place = view.frame
            if let was = old[ObjectIdentifier(view)] { shift = was.minX - frame.minX - place.minX } else if !(view is BookmarkChip) { shift = 0 }
            Tokens.Motion.withoutAnimation { view.frame.origin.x = place.minX + shift }
            Tokens.Motion.glide(view, to: place, duration: curve.duration, timing: curve.timing)
        }
    }

    // MARK: Opening

    private func wire(_ chip: BookmarkChip) {
        chip.onClick = { [weak self, weak chip] event in
            guard let self, let chip else { return }
            self.activate(chip, event: event)
        }
        chip.onOtherClick = { [weak self, weak chip] event in
            guard let self, let chip, let url = self.item(chip.itemID)?.url else { return }
            self.controller?.openBookmark(url, BrowserWindowController.bookmarkDisposition(for: event))
        }
        chip.onRightClick = { [weak self, weak chip] _ in
            guard let self, let chip, let controller = self.controller else { return nil }
            return controller.bookmarkMenu(for: [chip.itemID], profile: self.profile)
        }
        chip.onDragStart = { [weak self, weak chip] event in
            guard let self, let chip, !self.isPrivate else { return false }
            self.carry(chip, from: event)
            return true
        }
        chip.dragsByTouch = true
    }

    private func item(_ id: UUID) -> BookmarkItem? { items.first { $0.id == id } }

    /// A bookmark opens by the click's keys; a folder opens its menu under it.
    func activate(_ chip: BookmarkChip, event: NSEvent?) {
        guard let item = item(chip.itemID) else { return }
        if item.isFolder {
            chip.isSelected = true
            MenuPanel.show(entries(for: item.id), from: chip, placement: .below) { [weak chip] in chip?.isSelected = false }
        } else if let url = item.url {
            controller?.openBookmark(url, BrowserWindowController.bookmarkDisposition(for: event))
        }
    }

    private func showOverflow() {
        let rest = Array(items.dropFirst(shownCount))
        guard !rest.isEmpty else { return }
        overflow.isSelected = true
        MenuPanel.show(entries(for: rest), from: overflow, placement: .below) { [weak self] in self?.overflow.isSelected = false }
    }

    /// The most a menu lists of one folder; the rest are on the Bookmarks page.
    static let menuLimit = 300

    func entries(for folder: UUID) -> [MenuPanel.Entry] {
        let tree = BookmarkStore.shared.tree(profile ?? Profile.defaultID)
        var list = entries(for: tree.children(of: folder), tree: tree)
        if !tree.pages(in: folder).isEmpty {
            list += [.separator, .item(MenuPanel.Item(title: String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs."),
                                                      symbol: SidebarMenus.Symbol.openAll) { [weak self] in self?.controller?.openAllBookmarks(in: folder) })]
        }
        return list
    }

    private func entries(for children: [BookmarkItem], tree: BookmarkTree? = nil) -> [MenuPanel.Entry] {
        let tree = tree ?? BookmarkStore.shared.tree(profile ?? Profile.defaultID)
        var list: [MenuPanel.Entry] = []
        BookmarkIcons.shared.want(children.prefix(Self.menuLimit).compactMap(\.url))
        for child in children.prefix(Self.menuLimit) {
            if child.isFolder {
                list.append(.item(MenuPanel.Item(title: child.title, symbol: "folder", submenu: entries(for: child.id)) {}))
            } else if let url = child.url {
                var item = MenuPanel.Item(title: child.title.isEmpty ? CommandRanker.displayURL(url) : child.title,
                                          image: BookmarkIcons.shared.icon(for: url) ?? MenuPanel.placeholder, isQuiet: child.title.isEmpty) { [weak self] in
                    self?.controller?.openBookmark(url, BrowserWindowController.bookmarkDisposition(for: NSApp.currentEvent))
                }
                item.middleAction = { [weak self] in self?.controller?.openBookmark(url, .backgroundTab) }
                list.append(.item(item))
            }
        }
        if children.count > Self.menuLimit {
            list += [.separator, .item(MenuPanel.Item(title: String(localized: "Show All in Bookmarks", comment: "Last item of a bookmarks folder's menu that lists only its first few hundred: opens the Bookmarks page."),
                                                      symbol: "book") { [weak self] in self?.controller.map(BookmarksPage.open) })]
        }
        if list.isEmpty {
            list = [.item(MenuPanel.Item(title: String(localized: "bookmarks.empty-folder", defaultValue: "Empty", comment: "The one, dimmed item in the menu of a bookmarks folder with nothing in it."), isEnabled: false) {})]
        }
        return list
    }

    // MARK: Its own menu

    override func rightMouseDown(with event: NSEvent) {
        guard let controller else { return }
        MenuPanel.show(menu: backgroundMenu(in: controller), from: self, placement: .at(event.locationInWindow))
    }

    func backgroundMenu(in controller: BrowserWindowController) -> NSMenu {
        typealias M = SidebarMenus
        var first: [NSMenuItem] = []
        if controller.canBookmarkPage {
            first.append(M.withShortcut(M.Item(BrowserWindowController.bookmarkPageTitle, symbol: "bookmark") { [weak controller] in controller?.bookmarkPage(nil) },
                                        of: #selector(BrowserWindowController.bookmarkPage(_:))))
        }
        let show = M.withShortcut(M.Item(BookmarksPage.showTitle, symbol: "book") { [weak controller] in controller.map(BookmarksPage.open) },
                                  of: #selector(BrowserWindowController.showBookmarks(_:)))
        let hide = M.withShortcut(M.Item(BookmarksBar.menuTitle(shown: true), symbol: "eye.slash") { BookmarksBar.isShown = false },
                                  of: #selector(BrowserWindowController.toggleBookmarksBar(_:)))
        return M.menu([first, [show, hide]])
    }

    // MARK: Moving along the bar

    /// Where a drop at `x` goes among the bar's items: before item `index`, or into the folder whose middle it's on.
    enum Drop: Equatable {
        case at(Int)
        case into(UUID)
    }

    func drop(at x: CGFloat, carrying id: UUID? = nil) -> Drop {
        for (i, chip) in chips.prefix(shownCount).enumerated() {
            let frame = chip.frame
            guard x < frame.maxX + Self.chipGap / 2 else { continue }
            // A folder's middle half takes it in.
            if let item = item(chip.itemID), item.isFolder, item.id != id, abs(x - frame.midX) < frame.width / 4 { return .into(item.id) }
            return .at(x < frame.midX ? i : i + 1)
        }
        return .at(shownCount)
    }

    private func showDrop(_ drop: Drop?) {
        for chip in chips { chip.isDropTarget = drop == .into(chip.itemID) }
        guard case .at(let index)? = drop else { dropLine.isHidden = true; return }
        let shown = Array(chips.prefix(shownCount))
        let x: CGFloat
        if shown.isEmpty { x = iconStart - Self.iconInset } else if index < shown.count { x = shown[index].frame.minX - Self.chipGap / 2 } else { x = shown[shown.count - 1].frame.maxX + Self.chipGap / 2 }
        let h = Tokens.Symbol.row
        dropLine.frame = NSRect(x: max(0, x - 1), y: round(rowCenter - h / 2), width: 2, height: h)
        dropLine.isHidden = false
    }

    /// Picked up: it stays faint where it was, a see-through copy follows the pointer, and a line marks where it goes.
    private func carry(_ chip: BookmarkChip, from event: NSEvent) {
        guard let window, let controller, let profile else { return }
        let screen = window.convertPoint(toScreen: event.locationInWindow)
        let copy = CarriedCopy(of: chip, picture: CarriedCopy.picture(of: chip), grabbedAt: screen, ground: Tokens.Chrome.card, radius: Tokens.Sidebar.rowRadius)
        copy.lift()
        chip.alphaValue = CarriedCopy.faint
        var drop: Drop?
        CarriedCopy.carry(in: window, moved: { [weak self] event in
            guard let self else { return }
            copy.follow(window.convertPoint(toScreen: event.locationInWindow))
            let point = self.convert(event.locationInWindow, from: nil)
            drop = self.bounds.insetBy(dx: 0, dy: -Tokens.Space.x4).contains(point) ? self.drop(at: point.x, carrying: chip.itemID) : nil
            self.showDrop(drop)
        }, ended: { [weak self] release in
            guard let self else { return }
            self.showDrop(nil)
            let tree = BookmarkStore.shared.tree(profile)
            switch release == nil ? nil : drop {
            case .at(let index)?: controller.moveBookmarks([chip.itemID], to: tree.bar, at: index)
            case .into(let folder)?: controller.moveBookmarks([chip.itemID], to: folder, at: tree.children(of: folder).count)
            case nil: break
            }
            self.layoutSubtreeIfNeeded()
            let landed = self.chips.first { $0.itemID == chip.itemID && !$0.isHidden }
            copy.land(on: landed) { chip.alphaValue = 1 }
            if landed !== chip { chip.alphaValue = 1 }
        })
    }

    // MARK: Rows carried from the sidebar

    /// Where a row carried from the sidebar would be bookmarked, while it's over the bar.
    private var carried: Drop?

    /// A row carried from the sidebar at `windowPoint` (nil: it left): the line shows while it's over the bar. True
    /// while it is, so the page's split hint stays away.
    @discardableResult
    func carry(_ windowPoint: NSPoint?) -> Bool {
        guard let windowPoint, !isHidden, !isPrivate, bounds.contains(convert(windowPoint, from: nil)) else {
            if carried != nil { carried = nil; showDrop(nil) }
            return false
        }
        carried = drop(at: convert(windowPoint, from: nil).x)
        showDrop(carried)
        return true
    }

    /// Bookmarks a carried row's page where the line was. False when it wasn't over the bar.
    func dropCarried(_ url: URL, title: String) -> Bool {
        guard let drop = carried, let controller, let profile else { return false }
        carried = nil
        showDrop(nil)
        let tree = BookmarkStore.shared.tree(profile)
        switch drop {
        case .at(let index): controller.addBookmark(url, title: title, to: tree.bar, at: index)
        case .into(let folder): controller.addBookmark(url, title: title, to: folder)
        }
        return true
    }

    // MARK: Links dropped on it

    static func droppedURL(_ board: NSPasteboard) -> (URL, String?)? {
        if let url = (board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.first, BookmarkAddress.canBookmark(url) {
            return (url, board.string(forType: NSPasteboard.PasteboardType("public.url-name")))
        }
        // Text that may be words too ("node:18") isn't taken: there's no search beside a bookmark.
        guard let text = board.string(forType: .string), let destination = CommandRanker.destination(from: text), !destination.mayBeWords,
              BookmarkAddress.canBookmark(destination.url) else { return nil }
        return (destination.url, nil)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isPrivate, Self.droppedURL(sender.draggingPasteboard) != nil else { showDrop(nil); return [] }
        showDrop(drop(at: convert(sender.draggingLocation, from: nil).x))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { showDrop(nil) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { showDrop(nil) }
        guard !isPrivate, let controller, let profile, let (url, title) = Self.droppedURL(sender.draggingPasteboard) else { return false }
        let tree = BookmarkStore.shared.tree(profile)
        switch drop(at: convert(sender.draggingLocation, from: nil).x) {
        case .at(let index): controller.addBookmark(url, title: title, to: tree.bar, at: index)
        case .into(let folder): controller.addBookmark(url, title: title, to: folder)
        }
        return true
    }
}

/// One bookmark or folder in the bar: its icon and name on the frame, the frame's hover and press washes.
final class BookmarkChip: InteractiveView {
    let itemID: UUID
    private let icon = FaviconView()
    private let folderIcon = NSImageView()
    private let title = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textPrimary)
    private(set) var isFolder = false
    /// A bookmark without a name: just its icon, as Chrome, Firefox and Zen show one.
    private(set) var isIconOnly = false
    var onOtherClick: ((NSEvent) -> Void)?
    var ink: NSColor = Tokens.Color.textPrimary {
        didSet {
            title.textColor = ink
            folderIcon.contentTintColor = ink
        }
    }
    /// The page's color under it (`BookmarksBarView.ground`), which its washes are measured against.
    var ground: NSColor? { didSet { if ground != oldValue { stateDidChange(animated: false) } } }
    /// A link or bookmark would go into this folder.
    var isDropTarget = false { didSet { if isDropTarget != oldValue { stateDidChange(animated: false) } } }

    init(itemID: UUID) {
        self.itemID = itemID
        super.init(frame: .zero)
        pressScales = true
        dragsHorizontally = true
        layer?.cornerRadius = Tokens.Sidebar.rowRadius
        layer?.cornerCurve = .continuous
        title.lineBreakMode = .byTruncatingTail
        folderIcon.image = Tokens.Symbol.image("folder", size: Tokens.Sidebar.glyph)
        folderIcon.imageScaling = .scaleNone
        [icon, folderIcon, title].forEach(addSubview)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ item: BookmarkItem, iconsOnly: Bool) {
        isFolder = item.isFolder
        isIconOnly = !item.isFolder && (iconsOnly || item.title.isEmpty)
        let name = item.title.isEmpty ? item.url.map(CommandRanker.displayURL) ?? "" : item.title
        title.stringValue = isIconOnly ? "" : name
        title.isHidden = isIconOnly
        setAccessibilityLabel(name)
        toolTip = isIconOnly ? name : item.url.map { "\(name)\n\(CommandRanker.displayURL($0))" } ?? name
        icon.isHidden = isFolder
        folderIcon.isHidden = !isFolder
        if let url = item.url { icon.image = BookmarkIcons.shared.icon(for: url) }
        needsLayout = true
    }

    var fittingWidth: CGFloat {
        // Its icon with the same space on every side: as wide as it's high.
        if isIconOnly { return BookmarksBarView.iconInset * 2 + Tokens.Metric.favicon }
        let text = ceil((title.stringValue as NSString).size(withAttributes: [.font: title.font ?? Tokens.Font.sidebarRow()]).width)
        let width = BookmarksBarView.iconInset + Tokens.Metric.favicon + BookmarksBarView.titleGap + text + BookmarksBarView.titleTrailing
        return min(BookmarksBarView.chipMaxWidth, ceil(width))
    }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon, x = BookmarksBarView.iconInset
        let slot = NSRect(x: x, y: round((bounds.height - side) / 2), width: side, height: side)
        icon.frame = slot
        folderIcon.frame = slot
        let tx = slot.maxX + BookmarksBarView.titleGap - Label.inset
        title.frame = NSRect(x: tx, y: title.centeredY(in: bounds.height), width: max(0, bounds.width - tx - BookmarksBarView.titleTrailing + Label.inset), height: title.lineHeight)
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2, bounds.contains(convert(event.locationInWindow, from: nil)) { onOtherClick?(event) } else { super.otherMouseUp(with: event) }
    }

    override func stateDidChange(animated: Bool) {
        let grounds = ground.map { [$0] } ?? frameGrounds
        let fill: NSColor? = isDropTarget ? Brand.Theme.for(self).accent.withAlphaComponent(0.14)
            : isPressed ? Tokens.Chrome.buttonWash(pressed: true, on: grounds)
            : (isHovered || isSelected) ? Tokens.Chrome.buttonWash(pressed: false, on: grounds) : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: animated && !isHovered)
        layer?.borderWidth = isDropTarget ? 1.5 : 0
        layer?.borderColor = isDropTarget ? cgColor(Brand.Theme.for(self).accent) : nil
    }
}
