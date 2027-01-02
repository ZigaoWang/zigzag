import AppKit
import WebKit

/// What a shut folder's panel lists (#671): its pinned pages in the sidebar's order, and a folder inside it as a line
/// over its own pages, set in.
enum FolderPeek {
    enum Entry: Equatable {
        case folder(BookmarkFolder, depth: Int)
        case page(Bookmark, depth: Int)

        var page: Bookmark? { if case .page(let bookmark, _) = self { bookmark } else { nil } }
    }

    /// With more pages than this, the panel has a filter.
    static let filterThreshold = 8

    /// One space's pinned rows as a folder's panel reads them: the sidebar's number line, every folder open and nothing
    /// tucked, and each pinned split's other pages under the page whose row carries it. Rebuilt only when the library
    /// changes.
    private struct Prepared {
        let line: PinnedLine
        let folders: [UUID: BookmarkFolder]
        let riders: [UUID: [UUID]]
    }

    private struct CacheKey: Hashable {
        let space: UUID
        let isPrivate: Bool
    }

    /// Kept while `Library.changeGeneration` stays the same, so resting on folder after folder does not rebuild the
    /// whole space's line or look each of its pages up across the library again.
    private static var cacheGeneration: UInt64?
    private static var preparedSpaces: [CacheKey: Prepared] = [:]
    private static var pageByID: [UUID: Bookmark] = [:]

    #if DEBUG
    /// How many times a space's line was built for the panel; tests read it to see one build serve many hovers.
    private(set) static var debugPreparedBuilds = 0
    #endif

    /// The folder's rows as the window's sidebar would show them with every folder open.
    static func entries(of folderID: UUID, isPrivate: Bool) -> [Entry] {
        let library = Library.shared
        guard let space = library.spaceID(ofFolder: folderID), let prepared = prepared(for: space, isPrivate: isPrivate, of: library) else { return [] }
        let line = prepared.line
        // The sidebar's line reaches the folder from the top without a loop; one it doesn't reach has no row to show.
        var walking: Set<UUID> = []
        var at: UUID? = folderID
        while let id = at {
            guard walking.insert(id).inserted, let folder = prepared.folders[id] else { return [] }
            at = folder.parentID
        }
        var result: [Entry] = []
        // A stack of levels, not recursion: folders thousands deep would run out of stack (#941).
        var levels: [(items: [SidebarItem], next: Int, depth: Int, folder: UUID?)] = [(line.children(of: folderID), 0, 0, nil)]
        while let top = levels.indices.last {
            guard levels[top].next < levels[top].items.count else {
                if let done = levels.removeLast().folder { walking.remove(done) }
                continue
            }
            let item = levels[top].items[levels[top].next], depth = levels[top].depth
            levels[top].next += 1
            switch item {
            case .folder(let id):
                guard let folder = prepared.folders[id], walking.insert(id).inserted else { continue }
                result.append(.folder(folder, depth: depth))
                levels.append((line.children(of: id), 0, depth + 1, id))
            case .bookmark(let id):
                for pageID in [id] + (prepared.riders[id] ?? []) {
                    if let page = pageByID[pageID] { result.append(.page(page, depth: depth)) }
                }
            default:
                break
            }
        }
        return result
    }

    /// The space's prepared line and the library's pages by id, rebuilt only when the library changed since they were
    /// made.
    private static func prepared(for spaceID: UUID, isPrivate: Bool, of library: Library) -> Prepared? {
        if cacheGeneration != library.changeGeneration {
            cacheGeneration = library.changeGeneration
            preparedSpaces = [:]
            pageByID = pageIndex(of: library)
        }
        let key = CacheKey(space: spaceID, isPrivate: isPrivate)
        if let ready = preparedSpaces[key] { return ready }
        let pins = library.pins(in: spaceID, isPrivate: isPrivate)
        // A pinned split's other pages ride in its first page's row; here each has a line, right under it.
        let riders = Dictionary(library.pinnedSplits(in: spaceID).map { ($0.left, Array($0.riders)) }, uniquingKeysWith: { a, _ in a })
        let folders = pins.folders.map { folder -> BookmarkFolder in
            var open = folder
            open.isOpen = true
            open.tucked = nil
            return open
        }
        let ready = Prepared(
            line: PinnedLine(pages: pins.pages.map(\.id), folders: folders, riders: Set(riders.values.joined())),
            folders: Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            riders: riders)
        preparedSpaces[key] = ready
        #if DEBUG
        debugPreparedBuilds += 1
        #endif
        return ready
    }

    /// Every page in the library by id, as `Library.bookmark(_:)` finds it: a favorite first, then each space's pages.
    private static func pageIndex(of library: Library) -> [UUID: Bookmark] {
        var index: [UUID: Bookmark] = [:]
        index.reserveCapacity(library.favorites.count + library.spaces.reduce(0) { $0 + $1.bookmarks.count })
        for favorite in library.favorites where index[favorite.id] == nil { index[favorite.id] = favorite }
        for space in library.spaces {
            for page in space.bookmarks where index[page.id] == nil { index[page.id] = page }
        }
        return index
    }

    /// The pages with every word typed in their name or address, as one flat list; all of `entries` for nothing typed.
    static func matching(_ entries: [Entry], _ query: String) -> [Entry] {
        let words = HistorySearch.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return entries }
        return entries.compactMap { entry in
            guard let page = entry.page else { return nil }
            let text = HistorySearch.fold(page.title) + "\n" + HistorySearch.fold(HistorySearch.address(page.url))
            return words.allSatisfy(text.contains) ? .page(page, depth: 0) : nil
        }
    }

    /// Whether a pointer that went from `from` to `to` is on its way to `panel`, as to a submenu: nearer its facing
    /// edge than before, inside the triangle from where it was to that edge's two ends.
    static func heads(from: NSPoint, to: NSPoint, toward panel: NSRect) -> Bool {
        let edge = from.x < panel.midX ? panel.minX : panel.maxX
        guard abs(to.x - edge) < abs(from.x - edge) else { return false }
        let top = NSPoint(x: edge, y: panel.minY), bottom = NSPoint(x: edge, y: panel.maxY)
        func side(_ a: NSPoint, _ b: NSPoint) -> CGFloat { (b.x - a.x) * (to.y - a.y) - (b.y - a.y) * (to.x - a.x) }
        let sides = [side(from, top), side(top, bottom), side(bottom, from)]
        return sides.allSatisfy { $0 >= 0 } || sides.allSatisfy { $0 <= 0 }
    }

    /// A page's name in the list: its own, or its address when it has none.
    static func name(of page: Bookmark) -> String { page.title.isEmpty ? CommandRanker.displayURL(page.url) : page.title }
}

/// The panel beside a shut folder's row: its pages as a floating list, with a filter at the top of a long one.
final class FolderPeekPanel: FloatingPanelView, NSTextFieldDelegate {
    /// Every line of the folder, whatever is typed.
    private(set) var entries: [FolderPeek.Entry]
    private(set) var shown: [FolderPeek.Entry]
    /// The filter, in a folder with more than `FolderPeek.filterThreshold` pages.
    let filter: FilledField?
    private let scroll = NSScrollView()
    private let list = FlippedView()
    private let pill = HighlightGlide()
    /// Materialized line views, by their place in `shown`; a big folder makes only those in view.
    private var lineViews: [Int: NSView] = [:]
    /// The place in `shown` of each page, and back: pages are what the arrow keys and filter work through.
    private var pageLines: [Int] = []
    private var pageByLine: [Int: Int] = [:]
    /// Missing-icon requests wait until the panel is up, spaced one row apart, and a panel that closes meanwhile
    /// asks for nothing.
    private let prefetch = DeferredPrefetch()
    private let empty = Label(String(localized: "No matching tabs", comment: "In the panel that lists a shut folder's pinned tabs when you rest the pointer on it: nothing in the folder matches what was typed in its filter."),
                              font: Tokens.Font.body(), color: Tokens.Color.textTertiary)
    var onPick: ((Bookmark) -> Void)?
    var onCancel: (() -> Void)?

    static let pad = Tokens.Metric.panelInset
    static let rowHeight = Tokens.Page.controlHeight
    /// From a row's edge to its icon, as in a menu.
    fileprivate static let rowInset = Tokens.Page.rowInset
    /// From the panel's edge to the filter, so its corners run with the panel's.
    private static let filterInset = Tokens.Radius.panel - Tokens.Radius.field
    /// The most rows shown before the list scrolls.
    static let maxRows = 12
    /// Up to this many lines, keep all their views: small panels don't need virtualizing, and the arrows and tests can
    /// walk them directly. A big folder (thousands of pages) only makes the lines its visible rect touches.
    static let viewLimit = 32

    /// The lit page, by its place among the pages shown.
    private(set) var highlighted: Int? {
        didSet {
            guard oldValue != highlighted else { return }
            pill.move(to: highlighted.flatMap(highlightFrame), wasShown: oldValue != nil)
            for (line, view) in lineViews {
                (view as? Row)?.isSelected = pageByLine[line] == highlighted
            }
        }
    }

    /// Where the pointer was at the last key: until it moves, rows coming and going under it leave the lit page alone.
    private var pointerAtRest: NSPoint?
    private weak var rowAtRest: Row?
    private var pointer: NSPoint? { window.map { InteractiveView.pointer(in: $0) } }

    /// The pages shown, in order.
    var pages: [Bookmark] { pageLines.compactMap { shown[$0].page } }
    var highlightedPage: Bookmark? { highlighted.flatMap { pageLines.indices.contains($0) ? shown[pageLines[$0]].page : nil } }

    init(name: String, entries: [FolderPeek.Entry]) {
        self.entries = entries
        shown = entries
        let count = entries.filter { $0.page != nil }.count
        filter = count > FolderPeek.filterThreshold
            ? FilledField.search(String(localized: "Find a tab", comment: "Placeholder of the filter at the top of the panel that lists a shut folder's pinned tabs when you rest the pointer on it: finds one by its name or address."))
            : nil
        super.init(frame: .zero)
        scroll.drawsBackground = false
        scroll.verticalScrollElasticity = .none
        scroll.useSlimScroller()
        scroll.documentView = list
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        list.addSubview(pill)
        empty.isHidden = true
        list.addSubview(empty)
        if let filter {
            // Its glass sits over the rows' icons, so its text starts where their titles do.
            filter.symbolGap = Tokens.Space.x2 - Label.inset
            filter.field.delegate = self
            addSubview(filter)
        }
        build()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
        NotificationCenter.default.addObserver(self, selector: #selector(endRest), name: NSScrollView.didLiveScrollNotification, object: scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(visibleRowsChanged), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        setAccessibilityElement(true)
        setAccessibilityRole(.popover)
        setAccessibilityLabel(name)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The height that shows every line, up to `maxRows`. A panel with a filter keeps it while you type.
    var fittingHeight: CGFloat {
        listTop + CGFloat(min(max(entries.count, 1), Self.maxRows)) * Self.rowHeight + Self.pad
    }

    private var listTop: CGFloat { filter == nil ? Self.pad : Self.filterInset + Self.rowHeight + Tokens.Space.x1 }
    /// The middle of its first line, the filter or the first page, from its top.
    var firstLineMid: CGFloat { (filter == nil ? Self.pad : Self.filterInset) + Self.rowHeight / 2 }

    /// Notes the lines shown and forgets the views of the old ones; `updateLineViews` makes only what's needed.
    private func build() {
        lineViews.values.forEach { $0.removeFromSuperview() }
        lineViews = [:]
        pageLines = []
        pageByLine = [:]
        for (line, entry) in shown.enumerated() {
            guard case .page = entry else { continue }
            pageByLine[line] = pageLines.count
            pageLines.append(line)
        }
        empty.isHidden = !pageLines.isEmpty
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        filter?.frame = NSRect(x: Self.filterInset, y: Self.filterInset, width: width - Self.filterInset * 2, height: Self.rowHeight)
        scroll.frame = NSRect(x: 0, y: listTop, width: width, height: max(0, bounds.height - listTop))
        let content = CGFloat(max(shown.count, 1)) * Self.rowHeight + Self.pad
        list.frame = NSRect(x: 0, y: 0, width: width, height: max(content, scroll.frame.height))
        let textX = Self.pad + Self.rowInset - Label.inset
        empty.frame = NSRect(x: textX, y: empty.centeredY(in: Self.rowHeight), width: max(0, width - textX * 2), height: empty.lineHeight)
        showVisibleIcons()
        if let highlighted, let frame = highlightFrame(highlighted) { pill.follow(frame) }
    }

    // MARK: Pointer

    @objc private func visibleRowsChanged() {
        showVisibleIcons()
    }

    /// A line's frame in the list: every line has the same height and sits edge to edge.
    private func frame(ofLine line: Int) -> NSRect {
        NSRect(x: Self.pad, y: CGFloat(line) * Self.rowHeight, width: max(0, list.bounds.width - Self.pad * 2), height: Self.rowHeight)
    }

    private func highlightFrame(_ page: Int) -> NSRect? {
        guard pageLines.indices.contains(page) else { return nil }
        return frame(ofLine: pageLines[page])
    }

    /// The list area the scroll view shows. Before its clip first lays out, that is the first screenful.
    private var visibleListRect: NSRect {
        let visible = list.visibleRect
        if !visible.isEmpty { return visible }
        return NSRect(x: 0, y: 0, width: list.bounds.width, height: scroll.bounds.height)
    }

    /// The lines intersecting the list's visible rect, or all of them while the panel is small.
    private func updateLineViews() {
        guard !shown.isEmpty, bounds.width > 0 else {
            lineViews.values.forEach { $0.removeFromSuperview() }
            lineViews = [:]
            return
        }
        let lines: Range<Int>
        if shown.count <= Self.viewLimit || keepsEveryLineForVoiceOver {
            lines = 0..<shown.count
        } else {
            let visible = visibleListRect
            let first = max(0, Int(floor(visible.minY / Self.rowHeight)))
            let last = min(shown.count, Int(ceil(visible.maxY / Self.rowHeight)))
            lines = first..<max(first, last)
        }
        let wanted = Set(lines)
        let gone = lineViews.keys.filter { !wanted.contains($0) }
        for line in gone { lineViews.removeValue(forKey: line)?.removeFromSuperview() }
        for line in lines where lineViews[line] == nil { lineViews[line] = makeLine(line) }
        for line in lines { lineViews[line]?.frame = frame(ofLine: line) }
    }

    /// A page's row, or a folder's name over its pages, with the callbacks its place in `shown` needs.
    private func makeLine(_ line: Int) -> NSView {
        switch shown[line] {
        case .page(let page, let depth):
            let row = Row(page, depth: depth)
            let pageIndex = pageByLine[line] ?? 0
            row.onClick = { [weak self] _ in self?.onPick?(page) }
            row.hoverChanged = { [weak self, weak row] hovered in
                guard let self, let row else { return }
                let rests = self.pointer == self.pointerAtRest
                if hovered {
                    if rests { self.rowAtRest = row } else { self.highlighted = pageIndex }
                } else {
                    if self.rowAtRest === row { self.rowAtRest = nil }
                    if !rests, self.highlighted == pageIndex { self.highlighted = nil }
                }
            }
            row.pressChanged = { [weak self] pressed in self?.pill.showPressed(pressed) }
            row.isSelected = highlighted == pageIndex
            list.addSubview(row)
            return row
        case .folder(let folder, let depth):
            let row = FolderLine(folder, depth: depth)
            list.addSubview(row)
            return row
        }
    }

    #if DEBUG
    /// Tests stand in for VoiceOver, which cannot be turned on in the test host.
    static var debugKeepsEveryLineForVoiceOver = false
    #endif

    /// VoiceOver walks the rows as accessibility elements, so every page stays in the view hierarchy for it, as in
    /// `SidebarListView.nearRect`.
    private var keepsEveryLineForVoiceOver: Bool {
        #if DEBUG
        if Self.debugKeepsEveryLineForVoiceOver { return true }
        #endif
        return NSWorkspace.shared.isVoiceOverEnabled
    }

    /// Keeps the line views to what's in view for a big folder, shows cached icons at once, and lets missing icons
    /// start after this layout is done. Moving on to another folder before then cancels the pass.
    private func showVisibleIcons() {
        updateLineViews()
        guard window != nil, !isHiddenOrHasHiddenAncestor else {
            prefetch.cancel()
            return
        }
        let visible = visibleListRect
        var rows: [Row] = []
        for (line, view) in lineViews {
            guard let row = view as? Row, pageByLine[line] != nil, row.frame.intersects(visible) else { continue }
            row.showCachedIconIfNeeded()
            rows.append(row)
        }
        prefetch.schedule(rows.map { row in
            { [weak self, weak row] in
                guard let self, let row, self.window != nil, !self.isHiddenOrHasHiddenAncestor,
                      self.lineViews.values.contains(where: { $0 === row }),
                      row.frame.intersects(self.visibleListRect) else { return }
                row.prefetchIconIfNeeded()
            }
        })
    }

    /// The panel is going: no missing-icon pass starts for it after this.
    func stopPrefetching() {
        prefetch.stop()
    }

    override func mouseMoved(with event: NSEvent) {
        if pointer != pointerAtRest { endRest() }
    }

    /// The pointer moved, or the list was scrolled by hand rather than by ↓ and ↑: what's under it lights again.
    @objc private func endRest() {
        pointerAtRest = nil
        guard let row = rowAtRest, let line = lineViews.first(where: { $0.value === row })?.key,
              let index = pageByLine[line] else { return }
        rowAtRest = nil
        highlighted = index
    }

    // MARK: Filter

    func controlTextDidChange(_ obj: Notification) {
        pointerAtRest = pointer
        applyFilter()
    }

    /// Narrows the list to what's typed; the first match is lit, ready for Return.
    func applyFilter() {
        let query = filter?.stringValue ?? ""
        highlighted = nil
        shown = FolderPeek.matching(entries, query)
        build()
        layoutSubtreeIfNeeded()
        list.scroll(.zero)
        let typed = !query.trimmingCharacters(in: .whitespaces).isEmpty
        highlighted = typed && !pageLines.isEmpty ? 0 : nil
        showVisibleIcons()
    }

    /// The folder as it is now, keeping what's typed and the lit page.
    func reload(_ entries: [FolderPeek.Entry]) {
        let lit = highlightedPage?.id
        self.entries = entries
        applyFilter()
        if let lit, let index = pageLines.firstIndex(where: { shown[$0].page?.id == lit }) { highlighted = index }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // Mid-word in a Chinese or Japanese input method, the keys belong to it.
        if textView.hasMarkedText() { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.insertNewline(_:)): if let page = highlightedPage ?? pages.first { onPick?(page) }
        case #selector(NSResponder.cancelOperation(_:)): onCancel?()
        default: return false
        }
        return true
    }

    /// ↓ and ↑: the next or previous page, stopping at the ends.
    func move(_ step: Int) {
        guard !pageLines.isEmpty else { return }
        pointerAtRest = pointer
        let next = highlighted.map { min(max($0 + step, 0), pageLines.count - 1) } ?? (step > 0 ? 0 : pageLines.count - 1)
        list.scrollToVisible(frame(ofLine: pageLines[next]).insetBy(dx: 0, dy: -Self.pad))
        highlighted = next
        showVisibleIcons()
    }

    /// A page of the folder: its icon and name, as an item in a menu.
    fileprivate final class Row: InteractiveView {
        let page: Bookmark
        private let depth: Int
        private let icon = FaviconView()
        private let title: Label
        private var readIcon = false
        private var askedForIcon = false
        private var observingIcon = false
        private var iconToken: SignalToken?

        init(_ page: Bookmark, depth: Int) {
            self.page = page
            self.depth = depth
            title = Label(FolderPeek.name(of: page), font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
            title.fadesTail = true
            super.init(frame: .zero)
            addSubview(icon)
            addSubview(title)
            setAccessibilityRole(.button)
            setAccessibilityLabel(title.stringValue)
        }

        required init?(coder: NSCoder) { fatalError() }

        /// Reads chosen or cached artwork now; making a network request is `prefetchIconIfNeeded`'s job.
        func showCachedIconIfNeeded() {
            guard !readIcon else { return }
            readIcon = true
            icon.image = page.displayIcon
            if icon.image == nil { observeIconIfNeeded() }
        }

        func prefetchIconIfNeeded() {
            guard icon.image == nil, !askedForIcon else { return }
            showCachedIconIfNeeded()
            guard icon.image == nil else { return }
            askedForIcon = true
            observeIconIfNeeded()
            FaviconStore.shared.prefetch(for: page.url)
        }

        /// The fetch can finish while this panel is up: follow its site's update, so the icon appears on the
        /// first opening instead of waiting for the next one to read the cache.
        private func observeIconIfNeeded() {
            guard !observingIcon, let key = FaviconStore.shared.iconKey(for: page.url) else { return }
            observingIcon = true
            iconToken = FaviconStore.shared.updated.observe { [weak self] updated in
                guard let self, updated == key, self.icon.image == nil else { return }
                self.icon.image = self.page.displayIcon
            }
        }

        override func layout() {
            super.layout()
            let side = DropdownButton.iconSide
            let x = FolderPeekPanel.rowInset + SidebarListView.indent(depth: depth)
            icon.frame = NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side)
            let textX = icon.frame.maxX + Tokens.Space.x2 - Label.inset
            title.frame = NSRect(x: textX, y: title.centeredY(in: bounds.height),
                                 width: max(0, bounds.width - FolderPeekPanel.rowInset + Label.inset - textX), height: title.lineHeight)
            title.fadeTail()
        }
    }

    /// A folder inside the folder: its icon and name, quiet, over its pages.
    fileprivate final class FolderLine: NSView {
        private let depth: Int
        private let icon = NSImageView()
        private let title: Label

        init(_ folder: BookmarkFolder, depth: Int) {
            self.depth = depth
            title = Label(folder.name, font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
            title.fadesTail = true
            super.init(frame: .zero)
            icon.image = IconChoice.folder(folder.icon, open: true, size: DropdownButton.iconSide)
            icon.imageScaling = .scaleNone
            icon.contentTintColor = Tokens.Color.textSecondary
            addSubview(icon)
            addSubview(title)
            setAccessibilityElement(true)
            setAccessibilityRole(.staticText)
            setAccessibilityLabel(folder.name)
        }

        required init?(coder: NSCoder) { fatalError() }

        nonisolated override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            let side = DropdownButton.iconSide
            let x = FolderPeekPanel.rowInset + SidebarListView.indent(depth: depth)
            icon.frame = NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side)
            let textX = icon.frame.maxX + Tokens.Space.x2 - Label.inset
            title.frame = NSRect(x: textX, y: title.centeredY(in: bounds.height),
                                 width: max(0, bounds.width - FolderPeekPanel.rowInset + Label.inset - textX), height: title.lineHeight)
            title.fadeTail()
        }
    }
}

/// Shows a shut folder's panel once the pointer has rested on its row, and takes it away once the pointer has left
/// both the row and the panel.
final class FolderPeekController {
    private weak var controller: BrowserWindowController?
    private(set) var panel: FolderPeekPanel?
    /// The folder whose panel is open.
    private(set) var folderID: UUID?
    private weak var row: NSView?
    /// Where the row was when the panel opened: the list scrolled under the pointer closes it.
    private var rowFrame = NSRect.zero
    private var showWork: DispatchWorkItem?
    private var watchTimer: Timer?
    private var libraryToken: SignalToken?
    private var awaySince: TimeInterval?
    /// The folder just clicked shut: no panel for it until the pointer leaves its row.
    private var justClicked: UUID?
    /// What had the keyboard before the filter took it.
    private weak var focusBefore: NSResponder?

    /// How long the pointer can be off the row and the panel, on its way from one to the other.
    static let leaveGrace: TimeInterval = 0.35
    /// How long the pointer rests on another shut folder it was crossing toward the panel before that one's opens.
    static let crossDelay: TimeInterval = 0.3
    /// Where the pointer last was on the open panel's folder row, in the overlay.
    private var lastOnRow: NSPoint?

    enum Place { case row, panel, away }
    #if DEBUG
    /// Tests' pointer, wherever the real one is.
    var debugPointer: Place?
    /// Tests' pointer in the overlay, for its way from the row to the panel.
    var debugPoint: NSPoint?
    #endif

    private var menuOpen = false
    // Set once in init and only let go in deinit.
    nonisolated(unsafe) private var menuTokens: [NSObjectProtocol] = []

    var isOpen: Bool { panel != nil }

    init(controller: BrowserWindowController) {
        self.controller = controller
        let center = NotificationCenter.default
        menuTokens = [
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuOpen = true; self?.hide() }
            },
            center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuOpen = false }
            },
        ]
    }

    isolated deinit {
        watchTimer?.invalidate()
        menuTokens.forEach(NotificationCenter.default.removeObserver)
    }

    /// The pointer came onto a folder's row, or left it (nil). With no row, a drag began: the panel goes at once.
    func hover(_ folder: UUID?, row: NSView?) {
        guard let folder, let row else {
            showWork?.cancel()
            showWork = nil
            justClicked = nil
            if row == nil { hide() }
            return
        }
        guard folder != folderID else { return }
        showWork?.cancel()
        showWork = nil
        if folder != justClicked { justClicked = nil }
        // With a panel open, another shut folder's row switches to that folder's at once, as tab previews do.
        // Crossed on the way to the open panel, as a menu's item on the way to its submenu, only resting on it does.
        var delay = Tokens.Motion.previewDelay
        if let panel {
            guard let from = lastOnRow, let to = pointer, FolderPeek.heads(from: from, to: to, toward: panel.frame) else {
                rested(on: folder, row: row)
                return
            }
            delay = Self.crossDelay
        }
        let work = DispatchWorkItem { [weak self, weak row] in
            MainActor.assumeIsolated {
                guard let self, let row else { return }
                self.rested(on: folder, row: row)
            }
        }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The pointer in the overlay, in the window in front of the active app.
    private var pointer: NSPoint? {
        guard let controller else { return nil }
        #if DEBUG
        if debugPointer != nil { return debugPoint }
        #endif
        guard NSApp.isActive, let window = controller.window else { return nil }
        return controller.root.overlay.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    /// The folder's row was clicked, which opens or shuts it; only a mouse click holds the panel back.
    func clicked(_ folder: UUID, byMouse: Bool) {
        hide()
        justClicked = byMouse ? folder : nil
    }

    /// The pointer has stayed on the row for the delay: the panel opens if nothing stands in its way.
    func rested(on folder: UUID, row: NSView) {
        showWork = nil
        guard let controller, folder != justClicked, !menuOpen, MenuPanel.current == nil, !controller.blocksSidebarHover,
              row.window === controller.window, let folderRow = row as? FolderRowView, !folderRow.isOpen, !folderRow.isRenaming,
              list(of: row)?.isDragging != true, !isButtonDown, !HoverHold.holds(row), !controller.miniPlayer.isUnderPointer,
              place(row: row, panel: nil) == .row else { return }
        let entries = FolderPeek.entries(of: folder, isPrivate: controller.tabManager.isPrivate)
        guard entries.contains(where: { $0.page != nil }), let name = Library.shared.folder(folder)?.name else { return }
        present(folder, name: name, entries: entries, row: row)
    }

    private func list(of row: NSView) -> SidebarListView? {
        sequence(first: row.superview, next: { $0?.superview }).lazy.compactMap { $0 as? SidebarListView }.first
    }

    /// A mouse button is down; never for the testing pointer, which has none.
    private var isButtonDown: Bool {
        #if DEBUG
        if debugPointer != nil { return false }
        #endif
        return NSEvent.pressedMouseButtons != 0
    }

    private func present(_ folder: UUID, name: String, entries: [FolderPeek.Entry], row: NSView) {
        guard let controller else { return }
        hide()
        let overlay = controller.root.overlay
        let panel = FolderPeekPanel(name: name, entries: entries)
        panel.onPick = { [weak self] page in self?.pick(page) }
        panel.onCancel = { [weak self] in self?.hide() }
        panel.frame = frame(of: panel, beside: row)
        overlay.addSubview(panel)
        let rowFrame = row.convert(row.bounds, to: overlay)
        // Out of the row's side, at the row's height.
        panel.growsFrom = CGPoint(x: controller.root.sidebarOnRight ? 1 : 0,
                                  y: min(max((rowFrame.midY - panel.frame.minY) / max(panel.frame.height, 1), 0), 1))
        panel.present()
        self.panel = panel
        self.row = row
        self.rowFrame = rowFrame
        folderID = folder
        awaySince = nil
        lastOnRow = pointer
        libraryToken = Library.shared.changed.observe { [weak self] in self?.libraryChanged() }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followPointer() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    /// Beside the sidebar, over the page, its first line centered on the folder's row.
    private func frame(of panel: FolderPeekPanel, beside row: NSView) -> NSRect {
        guard let root = controller?.root else { return panel.frame }
        let overlay = root.overlay
        let margin = Tokens.Metric.cardInset * 2
        let width = Tokens.Metric.folderPeekWidth
        let height = min(panel.fittingHeight, overlay.bounds.height - margin * 2)
        let rowFrame = row.convert(row.bounds, to: overlay)
        // In a window too narrow for it beside the sidebar, it stays in the window, over the sidebar's edge.
        let x = max(Tokens.Space.x2, min(root.beside(row, width: width), overlay.bounds.width - width - Tokens.Space.x2))
        let y = max(margin, min(rowFrame.midY - panel.firstLineMid, overlay.bounds.height - height - margin))
        return NSRect(x: round(x), y: round(y), width: width, height: height)
    }

    /// Where the pointer is: on the folder's row, on the panel or the gap between the two, or neither.
    private func place(row: NSView, panel: NSView?) -> Place {
        #if DEBUG
        if let debugPointer { return debugPointer }
        #endif
        guard NSApp.isActive, let window = row.window, window.isVisible, !row.isHiddenOrHasHiddenAncestor else { return .away }
        let mouse = window.mouseLocationOutsideOfEventStream
        if let panel, let overlay = panel.superview {
            // The panel's reach runs back to the sidebar, so crossing the gap doesn't count as leaving.
            let gap = Tokens.Space.x2
            if panel.frame.insetBy(dx: -gap, dy: 0).contains(overlay.convert(mouse, from: nil)) { return .panel }
        }
        return row.bounds.contains(row.convert(mouse, from: nil)) ? .row : .away
    }

    /// One look at the pointer while the panel is open; `now` for tests.
    func followPointer(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let panel, let row, let controller, row.window != nil, let folderRow = row as? FolderRowView, !folderRow.isOpen,
              !menuOpen, MenuPanel.current == nil, !controller.blocksSidebarHover, list(of: row)?.isDragging != true,
              !HoverHold.holds(row), !controller.miniPlayer.isUnderPointer, isStill(row) else { hide(); return }
        switch place(row: row, panel: panel) {
        case .panel:
            awaySince = nil
            focusFilter()
        case .row:
            awaySince = nil
            lastOnRow = pointer
        case .away:
            guard let since = awaySince else { awaySince = now; return }
            // Only this panel goes: another folder's row the pointer rests on still opens its own.
            if now - since >= Self.leaveGrace { close() }
        }
    }

    /// The row is where it was when the panel opened: not scrolled, slid with its list or sidebar, or resized.
    private func isStill(_ row: NSView) -> Bool {
        guard let overlay = controller?.root.overlay else { return false }
        let now = row.convert(row.bounds, to: overlay)
        return abs(now.minX - rowFrame.minX) < 1 && abs(now.minY - rowFrame.minY) < 1 && abs(now.width - rowFrame.width) < 1
    }

    /// The pointer on the panel: its filter takes the keyboard, so typing narrows the list. Text being typed
    /// elsewhere (a rename, find, the address) or a page keeps it; a click on the filter still takes it.
    private func focusFilter() {
        guard let field = panel?.filter?.field, let window = field.window, field.currentEditor() == nil else { return }
        let before = window.firstResponder
        if let text = before as? NSTextView, text.isFieldEditor || text.isEditable { return }
        focusBefore = before
        // A page may have a field in it being typed in: it gets the keyboard back if the filter is clicked.
        if let view = before as? NSView, sequence(first: view, next: \.superview).contains(where: { $0 is WKWebView }) { return }
        window.makeFirstResponder(field)
    }

    private func pick(_ page: Bookmark) {
        hide()
        // A page deleted meanwhile, by sync or another window, opens nothing.
        guard let current = Library.shared.bookmark(page.id) else { return }
        controller?.listOpenBookmark(current)
    }

    /// The library changed under the open panel: it shows the folder as it is now, or goes with its pages.
    func libraryChanged() {
        guard let panel, let folderID, let controller else { return }
        let entries = FolderPeek.entries(of: folderID, isPrivate: controller.tabManager.isPrivate)
        guard entries.contains(where: { $0.page != nil }), let row, row.window != nil else { hide(); return }
        guard entries != panel.entries else { return }
        panel.reload(entries)
        panel.frame = frame(of: panel, beside: row)
    }

    func hide() {
        showWork?.cancel()
        showWork = nil
        close()
    }

    /// Takes the panel away, leaving a folder's pending open alone.
    private func close() {
        watchTimer?.invalidate()
        watchTimer = nil
        libraryToken = nil
        awaySince = nil
        lastOnRow = nil
        folderID = nil
        row = nil
        guard let panel else { return }
        self.panel = nil
        // The keyboard goes back to what had it.
        if let field = panel.filter?.field, let window = field.window, field.currentEditor() != nil {
            let before = (focusBefore as? NSView).flatMap { $0.window === window ? $0 : nil }
            // Clicked before the pointer was seen on the panel, nothing was noted: the page gets it.
            let page = focusBefore == nil ? controller?.selectedWebView.flatMap { $0.window === window ? $0 : nil } : nil
            window.makeFirstResponder(before ?? page ?? window.contentView)
        }
        focusBefore = nil
        panel.stopPrefetching()
        panel.dismiss()
    }
}
