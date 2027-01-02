import AppKit
import os

protocol SidebarListDelegate: AnyObject {
    var tabManager: TabManager { get }
    func listSelect(_ tab: Tab)
    func listOpenBookmark(_ bookmark: Bookmark)
    /// A tab given a name of its own; nil: its page's title again.
    func listRenameTab(_ tab: Tab, to name: String?)
    func listRenameBookmark(_ id: UUID, to name: String)
    func listClose(_ tab: Tab)
    /// Closes several at once; ⌘Z brings them all back.
    func listClose(_ tabs: [Tab])
    /// ⌘⌫ on picked rows and cards: the cards go, each open page closes, and no tab takes their place.
    func listDelete(_ items: [SidebarItem])
    func listNewTab()
    /// Clear: every tab in the space but the one you're on; with only that one left, it too.
    func listClearTabs()
    func listSetFolderOpen(_ id: UUID, _ open: Bool)
    /// Tab group (#209) toggled, renamed, moved, or given dropped tabs.
    func listSetGroupOpen(_ id: UUID, _ open: Bool)
    func listRenameGroup(_ id: UUID, to name: String)
    func listMoveGroup(_ id: UUID, to index: Int, in spaceID: UUID)
    /// A group's row dropped among the pinned pages: the whole group pins there as one folder (#325).
    func listPinGroup(_ id: UUID, at index: Int, in spaceID: UUID, folder: UUID?)
    /// The same at the line's own place, so a group lands above the folder the line showed, not after it.
    func listPinGroup(_ id: UUID, to drop: SidebarDrop, in spaceID: UUID)
    func listAddToGroup(_ tabs: [Tab], group: UUID)
    func listRenameFolder(_ id: UUID, to name: String)
    /// Runs several of these as one change: one ⌘Z takes it all back, and redo does it all again.
    func listAsOne(_ name: String, _ body: @escaping () -> Void)
    /// A folder dropped where the drag resolved. The drop carries the whole place: the parent, the page
    /// index and the rows on either side of the gap the line showed. One change, one ⌘Z, and nothing at all when the
    /// drop leaves the rows as they were.
    func listMovePinned(_ item: SidebarItem, to drop: SidebarDrop, in spaceID: UUID)
    /// A whole picked selection onto the pinned side: the primary row at the drop and the rest around it, one change.
    func listMovePicked(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop, in spaceID: UUID,
                        from originSpace: UUID?)
    func listMovePicked(_ tabs: [Tab], around dragged: Tab, to index: Int, in spaceID: UUID, parent: UUID?, group: UUID?)
    /// A tab and the tabs nested under it, pinned in order at the line's place.
    func listPinTabs(_ pages: [Tab], at drop: SidebarDrop, in spaceID: UUID)
    /// A whole picked selection onto another space's dot: one profile question for all of it, one change.
    func listMovePickedToSpace(_ items: [SidebarItem], spaceID: UUID, from originSpace: UUID?)
    func listMovePickedToSpace(_ items: [SidebarItem], spaceID: UUID, from originSpace: UUID?,
                               at index: Int?, select: Bool, expandingRuns: Bool)
    /// A whole picked selection dropped into the Tabs section after the space changed under the drag: one profile
    /// question for all of it, every item a tab in order, one change.
    func listMovePickedToTabs(_ items: [SidebarItem], at index: Int, in spaceID: UUID, from originSpace: UUID?,
                              group: UUID?, under parent: UUID?)
    func listMoveFolder(_ id: UUID, to index: Int, in spaceID: UUID, parent: UUID?)
    func listHover(_ tab: Tab?, row: NSView?, bookmark: Bookmark?)
    /// The pointer came onto a shut folder's row, or left a folder's row (nil). With no row, a drag began.
    func listHoverFolder(_ id: UUID?, row: NSView?)
    /// A folder's row was clicked, which opens or shuts it: with the mouse, or from the keyboard or VoiceOver.
    func listFolderClicked(_ id: UUID, byMouse: Bool)
    func listMenu(for item: SidebarItem) -> NSMenu?
    /// The menu for a row of several pages, `page` being the one under the pointer.
    func listMenu(for item: SidebarItem, page: Tab?) -> NSMenu?
    /// The menu for several picked rows at once.
    func listMenu(forMarked items: [SidebarItem]) -> NSMenu?
    /// Returns the space under a window point while dragging (the space dots), highlighting it.
    func listDragHoverSpace(at windowPoint: NSPoint) -> UUID?
    /// The drag is over: nothing is highlighted for it any more (the dots, the favorites, the page).
    func listDragEnded()
    /// The drop has been handled, whatever it did.
    func listDropFinished()
    /// A row's item, its split or group whole, let go in a place: among the tabs, the pinned pages or a folder's, or
    /// on a space's dot (`BrowserWindowController.move`).
    func listMove(_ page: TabManager.RowPage, to place: TabManager.ItemPlace, folder: UUID?, at landing: TabManager.ItemLanding)
    /// Folds away, or shows again, the tabs nested under a tab.
    func listSetNestedTabsCollapsed(_ tab: Tab, _ collapsed: Bool)
    /// While dragging, hovering a space's dot opens that space so the tab can be dropped into place.
    func listSwitchSpaceDuringDrag(_ spaceID: UUID)
    /// A row's item let go outside the window, with the tabs picked with it: tabs onto another window's page; anything
    /// outside every window opens in a new one (`BrowserWindowController.openInNewWindow`). Returns true if handled.
    func listDropOutside(_ page: TabManager.RowPage, tabs: [Tab], group: UUID?, at screenPoint: NSPoint) -> Bool
    /// Tabs dropped into another window's sidebar at an index, in order. Returns true if handled.
    func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int, joining group: UUID?) -> Bool
    /// The same with the target tab the drop was set in under, for a row that nests there.
    func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int, joining group: UUID?,
                          under parent: UUID?) -> Bool
    /// A pinned page dropped into another window's sidebar at a point on screen. Returns the row it landed as.
    func listMovePinnedToWindow(_ bookmarkID: UUID, controller: BrowserWindowController, to drop: SidebarDrop?, at screenPoint: NSPoint) -> NSView?
    /// A tab or bookmark dragged over the favorites grid (nil: it's not over this window). Returns true while it's
    /// over the grid.
    func listDragOverFavorites(at windowPoint: NSPoint?, carrying: TabManager.RowPage?) -> Bool
    /// A page dropped on the middle of another's row: side by side, or into its split (`TabManager.middleDrop`).
    func listDropOnMiddle(_ page: TabManager.RowPage, onto target: TabManager.RowPage, onRight: Bool)
    /// A part of a split's row pressed with ⌥ and dragged: that page alone is carried out of it; `faint` dims its
    /// part meanwhile. Returns whether it was picked up.
    func listDragPart(_ page: TabManager.RowPage, from view: NSView, faint: @escaping (Bool) -> Void, event: NSEvent) -> Bool
    /// ⇧-clicked a part of the row of the pages on screen: that pane zooms over the rest, or goes back (#160).
    func listZoomPane(_ tab: Tab)
    /// Tabs and pinned pages dropped on the favorites grid: each a favorite, open or not, in order where the grid
    /// showed; on a favorite's middle, the dragged one alone joins it. Returns true if the grid took them.
    func listDropOnFavorites(_ items: [SidebarItem], dragged: SidebarItem) -> Bool
    /// A favorite's tile, for a row that became one to land on.
    func listFavoriteTile(for bookmarkID: UUID) -> NSView?
    /// A tab or pinned page dragged over the page: show which half it would open in (nil: it's not over the page).
    func listDragOverPage(at windowPoint: NSPoint?, item: SidebarItem)
    /// Dropped on the page: open it in split view beside the current page. Returns true if it did.
    func listDropOnPage(_ item: SidebarItem) -> Bool
    /// The profile's name by the space's: Settings › Profiles.
    func listShowProfiles()
}

extension SidebarListDelegate {
    func listRenameTab(_ tab: Tab, to name: String?) { tab.customTitle = name }
    /// Without a window to pin tabs, the picked pinned rows move in one place transaction.
    func listMovePicked(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop, in spaceID: UUID,
                        from originSpace: UUID?) {
        guard !tabManager.isPrivate else { return }
        listAsOne(String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows.")) {
            _ = Library.shared.movePicked(items, around: dragged, to: drop, in: spaceID)
        }
    }
    func listMovePicked(_ tabs: [Tab], around dragged: Tab, to index: Int, in spaceID: UUID, parent: UUID?, group: UUID?) {
        listMove(.tab(dragged.id), to: .tabs, folder: nil,
                 at: TabManager.ItemLanding(space: spaceID, index: index, nesting: .under(parent), grouping: .into(group)))
    }
    func listMovePickedToTabs(_ items: [SidebarItem], at index: Int, in spaceID: UUID, from originSpace: UUID?,
                              group: UUID?, under parent: UUID?) {}
    /// A host that pins only pages has no nesting of its own to carry: the tab alone goes in.
    func listPinTabs(_ pages: [Tab], at drop: SidebarDrop, in spaceID: UUID) {
        guard let first = pages.first else { return }
        listMove(.tab(first.id), to: drop.folder == nil ? .pinned : .folder, folder: drop.folder,
                 at: TabManager.ItemLanding(space: spaceID, index: drop.index, gap: drop, alone: true))
    }
    /// A group dropped at the line's own place, so it lands above the folder the line showed, not after it.
    func listPinGroup(_ id: UUID, to drop: SidebarDrop, in spaceID: UUID) {
        listPinGroup(id, at: drop.index, in: spaceID, folder: drop.folder)
    }
    func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int, joining group: UUID?,
                          under parent: UUID?) -> Bool {
        listMoveToWindow(tabs, controller: controller, index: index, joining: group)
    }
    /// One row at a time: each method asks its own profile question. A window with several picked rows overrides this
    /// with one question for the lot.
    func listMovePickedToSpace(_ items: [SidebarItem], spaceID: UUID, from originSpace: UUID?,
                               at index: Int?, select: Bool, expandingRuns: Bool) {
        listMovePickedToSpace(items, spaceID: spaceID, from: originSpace)
    }
    func listMovePickedToSpace(_ items: [SidebarItem], spaceID: UUID, from originSpace: UUID?) {
        for item in items {
            switch item {
            case .tab(let id):
                if let tab = tabManager.tab(with: id), tab.spaceID != spaceID { listMove(.tab(id), to: .tabs, folder: nil, at: TabManager.ItemLanding(space: spaceID, index: Int.max)) }
            case .bookmark(let id):
                if Library.shared.spaceID(ofBookmark: id) != spaceID { listMove(.pinned(id), to: .pinned, folder: nil, at: TabManager.ItemLanding(space: spaceID)) }
            case .folder(let id):
                if !Library.shared.folders(in: spaceID).contains(where: { $0.id == id }) {
                    listMoveFolder(id, to: Int.max, in: spaceID, parent: nil)
                }
            case .tabGroup(let id):
                if tabManager.tabs(inGroup: id).first?.spaceID != spaceID {
                    listMoveGroup(id, to: Int.max, in: spaceID)
                }
            default: break
            }
        }
    }
    /// Without a window to move pages between places, a pinned row still moves among the pinned rows.
    func listMove(_ page: TabManager.RowPage, to place: TabManager.ItemPlace, folder: UUID?, at landing: TabManager.ItemLanding) {
        guard case .pinned(let id) = page, let gap = landing.gap, let space = landing.space else { return }
        listMovePinned(.bookmark(id), to: gap, in: space)
    }
    func listMenu(for item: SidebarItem, page: Tab?) -> NSMenu? { listMenu(for: item) }
    func listDragPart(_ page: TabManager.RowPage, from view: NSView, faint: @escaping (Bool) -> Void, event: NSEvent) -> Bool { false }
    func listShowProfiles() {}
    func listHoverFolder(_ id: UUID?, row: NSView?) {}
    func listFolderClicked(_ id: UUID, byMouse: Bool) {}

    func listDragOverFavorites(at windowPoint: NSPoint?, carrying: TabManager.RowPage?, multiple: Bool) -> Bool {
        listDragOverFavorites(at: windowPoint, carrying: carrying)
    }

    /// A pinned row dropped where the line showed: the place transaction does it all at once, so one ⌘Z takes it all
    /// back, and a drop that leaves the rows as they were records nothing.
    func listMovePinned(_ item: SidebarItem, to drop: SidebarDrop, in spaceID: UUID) {
        guard !tabManager.isPrivate else { return }
        let folder: Bool = if case .folder = item { true } else { false }
        let name = folder
            ? (drop.folder == nil
               ? String(localized: "Move Folder", comment: "Undo action name, shown in the Edit menu as Undo Move Folder.")
               : String(localized: "Move into Folder", comment: "Undo action name, shown in the Edit menu as Undo Move into Folder."))
            : String(localized: "Move Pinned Tab", comment: "Undo action name, shown in the Edit menu as Undo Move Pinned Tab.")
        listAsOne(name) {
            _ = Library.shared.movePinned(item, to: drop, in: spaceID)
        }
    }
}

/// A row's identity, shared by the drag resolver, which is nonisolated: only `height` needs the main actor.
nonisolated enum SidebarItem: Hashable {
    case header
    case bookmark(UUID)
    /// A folder of pinned pages; its pages follow it, set in, while it's open.
    case folder(UUID)
    case separator
    case newTab
    case tab(UUID)
    /// Tab group (#209), drawn like a folder; its tabs show indented while open.
    case tabGroup(UUID)
    case placeholder

    /// A tab or a pinned page, a split's two pages included (they become one split favorite): what the favorites
    /// grid takes.
    var canBeFavorite: Bool {
        switch self {
        case .tab, .bookmark: true
        default: false
        }
    }

    @MainActor var height: CGFloat {
        switch self {
        case .header: SpaceHeaderView.rowHeight
        // Room enough that Clear, on the line, isn't in the way of New Tab just below it.
        case .separator: Tokens.Sidebar.labelHeight
        case .placeholder, .bookmark, .folder, .newTab, .tab, .tabGroup: Tokens.Sidebar.rowHeight
        }
    }

    var isDraggable: Bool {
        switch self {
        case .bookmark, .tab, .folder, .tabGroup: true
        default: false
        }
    }
    /// Can be picked along with others (⌘-click, ⇧-click).
    var isPickable: Bool {
        switch self {
        case .bookmark, .tab, .folder, .tabGroup: true
        default: false
        }
    }

    /// A page's row, the one ⌘1–⌘9 count and opens: a folder can be picked, but it is no page.
    var isPageRow: Bool {
        switch self {
        case .bookmark, .tab: true
        default: false
        }
    }
}

/// Signposts around the drag's two per-move paths: one resolver pass, and one line move. A drag that feels slow then
/// reads in Instruments as those two intervals. A debug build also keeps the worst of each, for `dragmeasure` to say.
@MainActor
enum SidebarDragTiming {
    private static let signposter = OSSignposter(subsystem: "wang.zigao.zigzag", category: "sidebar-drag")

    struct Interval {
        fileprivate let name: StaticString
        fileprivate let state: OSSignpostIntervalState
        fileprivate let start: CFTimeInterval

        /// Ends the signpost, and gives back how long it ran.
        func end() -> CFTimeInterval {
            SidebarDragTiming.signposter.endInterval(name, state)
            return CACurrentMediaTime() - start
        }
    }

    static func begin(_ name: StaticString) -> Interval {
        Interval(name: name, state: signposter.beginInterval(name), start: CACurrentMediaTime())
    }

    /// The main thread's own running time. A move's wall time also counts the process waiting to be given the CPU
    /// again, which is the machine's business; this is what the drag itself costs.
    static func threadTime() -> CFTimeInterval {
        CFTimeInterval(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000_000
    }

    #if DEBUG
    /// Whether a `dragmeasure` run keeps the numbers; false, a drag only adds signposts.
    static var measured = false
    static var moves = 0
    static var targetChanges = 0
    static var lineMoves = 0
    static var taps = 0
    private static var dropCount = 0
    private static var dropTotal: CFTimeInterval = 0
    private static var dropWorst: CFTimeInterval = 0
    private static var moveWorst: CFTimeInterval = 0
    private static var moveWorstCPU: CFTimeInterval = 0
    private static var worstMove = 0
    private static var worstMoveChanged = false
    private static var changedInMove = false

    static func reset() {
        moves = 0; targetChanges = 0; lineMoves = 0; taps = 0
        dropCount = 0; dropTotal = 0; dropWorst = 0; moveWorst = 0; moveWorstCPU = 0
        worstMove = 0; worstMoveChanged = false; changedInMove = false
    }

    /// A resolver pass, `seconds` long.
    static func dropRan(_ seconds: CFTimeInterval) {
        guard measured else { return }
        dropCount += 1
        dropTotal += seconds
        dropWorst = max(dropWorst, seconds)
    }

    /// One pointer move: its wall time on the main thread, and the thread's own time in it.
    static func moved(_ seconds: CFTimeInterval, cpu: CFTimeInterval) {
        guard measured else { return }
        moves += 1
        moveWorstCPU = max(moveWorstCPU, cpu)
        if seconds > moveWorst {
            moveWorst = seconds
            worstMove = moves
            worstMoveChanged = changedInMove
        }
        changedInMove = false
    }

    static func targetChanged() {
        guard measured else { return }
        targetChanges += 1
        changedInMove = true
    }
    static func lineMoved() { if measured { lineMoves += 1 } }
    static func tapped() { if measured { taps += 1 } }

    static func report() -> String {
        let average = dropCount > 0 ? dropTotal / Double(dropCount) : 0
        return String(format: "moves=%d targets=%d lineMoves=%d taps=%d pinnedDrop=%d avg=%.3fms worst=%.3fms moveWorst=%.3fms cpu=%.3fms at=%d changed=%@",
                      moves, targetChanges, lineMoves, taps, dropCount, average * 1000, dropWorst * 1000, moveWorst * 1000,
                      moveWorstCPU * 1000, worstMove, worstMoveChanged ? "yes" : "no")
    }
    #else
    static func reset() {}
    static func dropRan(_ seconds: CFTimeInterval) {}
    static func moved(_ seconds: CFTimeInterval, cpu: CFTimeInterval) {}
    static func targetChanged() {}
    static func lineMoved() {}
    static func tapped() {}
    static func report() -> String { "" }
    #endif
}

/// The scrolling list of bookmarks and tabs. Rows are reused by identity and animate between layouts.
final class SidebarListView: NSView {
    /// Re-lays the list when the space name goes, comes back or changes style in Settings.
    private lazy var nameStyleObserver: NSObjectProtocol = NotificationCenter.default.addObserver(forName: SpaceHeaderView.styleChanged, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
            guard let self else { return }
            (self.rows[.header] as? SpaceHeaderView)?.stateDidChange(animated: false)
            if let header = self.rows[.header] { self.dress(header, for: .header) }
            self.rows[.header]?.needsLayout = true
            self.reload(animated: false)
            self.needsLayout = true
        }
    }
    /// Settings › Sidebar › Tabs label and New Tab row.
    private lazy var optionsObserver: NSObjectProtocol = NotificationCenter.default.addObserver(forName: TabListOptions.changed, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
            guard let self else { return }
            (self.rows[.separator] as? SeparatorRowView)?.showsLabel = TabListOptions.showsLabel
            self.reload(animated: false)
            self.needsLayout = true
        }
    }
    /// Settings › Sidebar › Sidebar size: every row is made again at the new size, its type and buttons with it.
    private lazy var sizeObserver: NSObjectProtocol = NotificationCenter.default.addObserver(forName: Tokens.Sidebar.sizeChanged, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
            guard let self, self.drag == nil else { return }
            for view in self.rows.values { view.removeFromSuperview() }
            self.rows = [:]
            self.dropSpareRows()
            self.reload(animated: false)
            self.needsLayout = true
        }
    }
    weak var delegate: SidebarListDelegate?
    /// Esc lets the other surface's picks go too: the window's card grids.
    var onEscape: (() -> Void)?
    /// The window's picked cards, carried with a picked row set. The cards stay out of `marked`: they are not rows.
    var pickedCards: (() -> [UUID])?
    /// The drag is over: the card picks it carried let go.
    var clearPickedCards: (() -> Void)?
    /// Shows this space instead of the current one (the neighbor that slides in during a swipe), in that space's own
    /// light or dark, so its titles read on its own color while the window still wears the other space's.
    var spaceOverride: UUID? {
        didSet { appearance = privateLabel ? nil : spaceOverride.flatMap { Library.shared.space($0)?.windowAppearance } }
    }
    /// Off in the screen edge's sidebar: a drag would leave its panel.
    var allowsDragging = true
    /// In a private window, the header says "Private" instead of the space name.
    var privateLabel = false
    private var shownSpaceID: UUID? { spaceOverride ?? manager?.currentSpaceID }
    /// The pinned and tab rows showing, top to bottom, a split's one row once: what ⌘1–⌘9 count after the favorites.
    var pageRows: [SidebarItem] { items.filter(\.isPageRow) }
    /// The first row under the space's name: what the folded column (#737) puts between the favorites and the list.
    var firstRow: SidebarItem? { items.first { $0 != .header } }

    /// Folded (#737): the tile at `y` (window terms) for a page, a split or a folder, and its view, while it shows in
    /// the list's scroll view.
    func tile(atWindowY y: CGFloat) -> (item: SidebarItem, tile: NSView)? {
        guard iconOnly, let clip = enclosingScrollView?.contentView else { return nil }
        let shown = clip.convert(clip.bounds, to: nil)
        guard y >= shown.minY, y <= shown.maxY else { return nil }
        for (item, view) in rows where !view.isHidden && view.superview === self {
            switch item {
            case .tab, .bookmark, .folder, .tabGroup: break
            default: continue
            }
            let frame = view.convert(view.bounds, to: nil)
            if y >= frame.minY, y < frame.maxY, frame.width > 0 { return (item, view) }
        }
        return nil
    }

    /// The row or tile showing `item`, while it's in the list.
    func shownView(for item: SidebarItem) -> NSView? { rows[item].flatMap { $0.isHidden ? nil : $0 } }

    /// While ⌘ is held: each row's number, by its place in `pageRows`. Empty: none.
    func showNumbers(_ numbers: [SidebarItem: Int]) {
        self.numbers = numbers
        for (item, view) in rows { (view as? TabRowView)?.number = numbers[item] }
    }
    /// The numbers ⌘ shows, for rows made while it's held.
    private var numbers: [SidebarItem: Int] = [:]
    /// The page zoomed over the rest of its split or group (#160): its part of the row is lit.
    var zoomedTabID: UUID? { didSet { if zoomedTabID != oldValue { refreshRows() } } }

    private var items: [SidebarItem] = []
    private var rows: [SidebarItem: NSView] = [:]
    /// Missing-icon requests wait until the list is laid out and are spaced one visible row apart.
    private let iconPrefetch = DeferredPrefetch()
    /// False while the sidebar form or reveal hides this list, even though it remains in the view hierarchy.
    var isVisibleForPrefetch = true {
        didSet {
            if !isVisibleForPrefetch && oldValue { iconPrefetch.cancel() }
        }
    }
    private var drag: DragState?
    /// Rows picked with ⌘-click or ⇧-click, in list order, to drag or act on together.
    private(set) var marked: [SidebarItem] = [] {
        didSet {
            markedSet = Set(marked)
            markedTabs = [:]
            for item in marked {
                switch item {
                case .tab(let id): markedTabs[item] = id
                case .bookmark(let id): markedTabs[item] = manager?.bookmarkTab(for: id)?.id
                default: break
                }
            }
            if marked.isEmpty, !oldValue.isEmpty, !hasPickedCards { giveBackFocus() }
        }
    }
    /// The open page behind each picked row, so a row that changes kind (pinned, unpinned) stays picked.
    private var markedTabs: [SidebarItem: UUID] = [:]
    /// The order the user picked the marked rows in. Moves land in this order; `marked` stays in list order for
    /// actions that name the set (its menu, its count, and the rows drawn blue).
    private var pickOrder: [SidebarItem] = []
    /// The picked rows again, for each row to ask whether it's one of them.
    private var markedSet: Set<SidebarItem> = []
    private var springWork: DispatchWorkItem?
    /// The folder a drag has been resting on long enough to open, and the work that opens it.
    private var springFolder: DispatchWorkItem?
    private var springFolderID: UUID?
    /// The last pointer position in the list, for re-resolving after a folder opens under it.
    private var lastDragPoint: NSPoint?
    /// The same pointer in the window, which stays put when the list scrolls under it. A wheel or trackpad scroll
    /// moves the list and reads the drop again here.
    private var lastDragWindowPoint: NSPoint?
    /// The last pointer event of the drag, replayed after a wheel step so the target is read as a move there reads it.
    private var lastDragEvent: NSEvent?
    /// Wheel input has the tree: the edge's own scroll waits this long after the last step before taking over again.
    private var scrollQuietUntil: CFTimeInterval = 0
    private var scrollQuietWork: DispatchWorkItem?
    /// Scrolls the list on each frame while the drag is held near its top or bottom, by mouse or finger alike.
    private var edgeScroller: TouchAutoscroll?
    /// The same for what a tile, a split's part or another window's row carries over this list.
    private var outsideScroller: TouchAutoscroll?
    /// Set while the edge's own frame step reads the drop again, which then takes no step of its own.
    private var edgeTicking = false
    private var wasOverFavorites = false
    private var lastFolderTarget: UUID?
    private var lastSplitTarget: SplitDrop?
    /// The drag move being handled, and the one that has already tapped: a move that changes several targets taps once.
    private var moveTick = 0
    private var tappedTick = -1
    var isDragging: Bool { drag != nil }
    private let rowGap: CGFloat = Tokens.Sidebar.rowGap

    struct DragState {
        let item: SidebarItem
        let view: NSView
        let copy: CarriedCopy
        /// What lands together, in list order: the picked rows, or just this one.
        let together: [SidebarItem]
        // A folder or a group can't become a grid card. Never offer just part of a selection.
        let canLandOnGrid: Bool
        /// Rows that leave with it and so don't count where it lands: a folder's pages go with the folder.
        let carried: Set<SidebarItem>
        /// True when a picked tab has a picked tab under it: the pick is a subset the user built, so only the picked
        /// tabs move and the rest of the run stays behind.
        let explicitSubset: Bool
        /// True when the dragged row sits in a pick the user built: exactly the marked rows move, not a whole run.
        let explicitPick: Bool
        /// Rows left faint in their places meanwhile.
        let faint: [SidebarItem]
        /// Where it would land in this list; nil while the pointer is somewhere else.
        var targetSection: Section?
        var targetIndex: Int
        /// The one place the pointer resolves to, when it is over the pinned rows: the line and the drop both read it.
        var drop: SidebarDrop?
        /// The pinned rows, the page order without the carried pages, and the maps over them, built when the drag starts
        /// and again when the list changes. A mouse move only resolves against it.
        var snapshot: DragSnapshot
        /// The tab and group rows on show, the tab list without the moving ones, and the tree over them, built with
        /// `snapshot`. The tab side of a pointer resolves against it, and the line reads it too.
        var tabSnapshot: TabDropSnapshot
        /// The space dot under the pointer: let go there, it moves into that space.
        var hoverSpace: UUID?
        /// The folder or group row lit as the target, while the pointer rests on its middle.
        var folderTarget: UUID?
        /// A tab's or pinned page's row the dragged one rests on: dropping opens them side by side.
        var splitTarget: SplitDrop?
        /// Where it was picked up from; dropping there changes nothing, so no line shows.
        var originSection: Section?
        var originIndex = 0
        /// The folder the picked-up row sat in, when it is over the pinned rows: the same test, for a folder drop.
        var originFolder: UUID?
        /// Over another window's sidebar: the one place its tab snapshot resolved, which the line there and the drop
        /// both read. Nil when the pointer is elsewhere or over that list's pinned rows.
        var externalDrop: SidebarDrop?
        /// Over a live folder in another window's sidebar, which takes nothing.
        var externalRefused = false
        /// Over another window's favorites grid: that window takes the drop as a favorite there.
        var externalFavorite: BrowserWindowController?
        /// The space it was picked up in; carried to another, it's no longer in the list on show.
        let originSpace: UUID
        /// Where the pointer picked the row up, and how far in that row was set: among tabs, how far the pointer has
        /// moved across since then sets the carried row in or out (#523).
        var grabX: CGFloat = 0
        var grabDepth = 0
        /// The pointer's place in the list, for `nestX`.
        var pointX: CGFloat = 0
        /// Whether the pointer has left the list since: back over it, the move across counts from where it came back.
        var leftList = false
        /// Where the carried row's start would be, set in as far as the pointer moved across.
        var nestX: CGFloat { SidebarListView.nestX(pointer: pointX, grabbedAt: grabX, depth: grabDepth) }
        /// The tab the carried tab was under: dropped where it was but at another level, it's a move all the same.
        var originParent: UUID?
        /// The carried tab's original group, for the same reason.
        var originGroup: UUID?
        /// Group row the dragged tab hovers; dropping adds it to that group.
        var groupTarget: UUID?
    }

    /// Something carried in from elsewhere (another window's tab, a favorite): where the line shows it would land.
    private var external: (section: Section, index: Int, pointX: CGFloat)?
    /// The tab snapshot target an external tab resolves to, made once per pointer position. The line and the drop
    /// read this, not a row count and a placeholder worked out again.
    private var externalDrop: SidebarDrop?
    /// The last place a tab from another window was over is in a live folder, which fills itself.
    private(set) var externalRefused = false
    private var externalSnapshot: TabDropSnapshot?
    /// The pinned rows' snapshot for a tab from another window over the pinned section: it can land there now.
    private var externalPinnedSnapshot: DragSnapshot?
    /// The group row a tab from another window rests on, for its light. The row's middle still only says where the
    /// tab lands through the gap the tab snapshot resolved.
    private var externalGroupRow: UUID?
    /// What the last outside hover asked for, so a wheel step over this list can read the same target again.
    private var lastExternalHover: (point: NSPoint?, allowsPinned: Bool, allowsTabs: Bool, carrying: SidebarItem?, joining: TabManager.RowPage?, leaving: Bool, nestX: CGFloat?)?
    /// The row whose middle a page carried in from elsewhere rests on, lit as a row's own drag lights it.
    private var externalSplit: SplitDrop?

    /// The two sections the list shows: the pinned rows and the tabs. Nonisolated so the drag resolver, which reads
    /// the section of a drop, can compare it off the main actor.
    nonisolated enum Section { case bookmarks, tabs }

    nonisolated override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Made once, hidden, so a drag only ever moves it; `showLine` keeps it above the rows.
        // Layer-backed: a move is one frame set on its layer.
        insertionLine.wantsLayer = true
        insertionLine.isHidden = true
        addSubview(insertionLine)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Model

    private var manager: TabManager? { delegate?.tabManager }
    /// The folders of the space on show: what a picked folder carries.
    private var foldersOnShow: [BookmarkFolder] {
        manager.map { Library.shared.folders(in: spaceOverride ?? $0.currentSpaceID) } ?? []
    }

    /// Each group on show and its tabs, so a picked group takes them out of a picked set.
    private var groupsOnShow: [UUID: Set<UUID>] {
        guard let manager, let space = shownSpaceID else { return [:] }
        return Dictionary(uniqueKeysWithValues: manager.groups(in: space).map { group in
            (group.id, Set(manager.tabs(inGroup: group.id).map(\.id)))
        })
    }

    /// Each tab on show and the tabs under it that show too, so a ⌘-click on a parent picks its visible run.
    private var nestedOnShow: [UUID: Set<UUID>] {
        guard let manager else { return [:] }
        var parents: [UUID: UUID?] = [:]
        for case .tab(let id) in items { parents[id] = manager.tab(with: id)?.parentID }
        var result: [UUID: Set<UUID>] = [:]
        for case .tab(let id) in items {
            var seen: Set<UUID> = [id]
            var up = parents[id] ?? nil
            while let parent = up, parents[parent] != nil, seen.insert(parent).inserted {
                result[parent, default: []].insert(id)
                up = parents[parent] ?? nil
            }
        }
        return result
    }

    private func buildItems() -> [SidebarItem] {
        guard let manager else { return [] }
        var result: [SidebarItem] = [.header]
        let spaceID = spaceOverride ?? manager.currentSpaceID
        var (bookmarks, folders) = Library.shared.pins(in: spaceID, isPrivate: manager.isPrivate)
        // Folded, the section still shows the pinned page you're on, so where you are never disappears.
        let collapsed = Self.isCollapsed(spaceID)
        // A private window with Show Favorites and pinned tabs off shows a space with none (#885).
        if !SidebarView.showsSavedPages(isPrivate: manager.isPrivate) {
            bookmarks = []
            folders = []
        }
        rowDepth = [:]
        folderPageCounts = [:]
        // The right page of a pinned split rides in its left page's row, as a split among tabs does.
        let riders = Set(Library.shared.pinnedSplits(in: spaceID).flatMap(\.riders))
        let current = manager.selectedTab?.bookmarkID.map(Self.rowID)
        // A pinned page that's open shows even inside a shut folder or a folded section, as in Arc: you see what's
        // open without opening every folder on the way to it, and never a page that isn't: one closed, asleep or not
        // loaded since Zigzag reopened. The page you're on always shows. A pinned split is open while one of its
        // pages is.
        let splitPages = Dictionary(Library.shared.pinnedSplits(in: spaceID).map { ($0.left, Array($0.ids)) }, uniquingKeysWith: { a, _ in a })
        let running: (UUID) -> Bool = { id in (splitPages[id] ?? [id]).contains { manager.bookmarkTab(for: $0).map(Self.isRunning) == true } }
        let isOpen: (UUID) -> Bool = { running($0) || self.heldPins.contains($0) }
        holdPins(shownSpace: spaceID, pages: bookmarks.map(\.id), running: running)
        // Shown as tiles under the favorites instead (#539, #670): pages in no folder, by the setting or their own choice.
        let tiled = Set(Library.shared.pinnedTiles(in: spaceID).flatMap { [$0.0.id] + $0.partners.map(\.id) })
        // The tiled pages have no row here, but their places still count on the page line a folder's rank is on. Add
        // them to the pages that ride in no row instead of removing them from the line.
        let pinned = Self.pinnedRows(bookmarks: bookmarks.map(\.id), folders: folders, riders: riders.union(tiled),
                                     current: current, folded: collapsed, isOpen: isOpen)
        result += pinned.rows
        rowDepth = pinned.depth
        folderPageCounts = pinned.pageCounts
        let hasPinnedRows = result.contains { if case .bookmark = $0 { true } else if case .folder = $0 { true } else { false } }
        // The line above today's tabs, which carries Clear: there when there are pinned tabs above it or tabs to clear.
        let tabs = manager.tabs(in: spaceID)
        if hasPinnedRows || !tabs.isEmpty { result.append(.separator) }
        // Off in Settings, a space with no tabs still has it.
        if TabListOptions.showsNewTabRow || tabs.isEmpty { result.append(.newTab) }
        // A kept page shown as a tile has no row to carry the tab beside it: that tab keeps its own.
        let rightHalves = Self.ridingTabs(tabs: tabs.map(\.id), groups: manager.splits.map(\.ids),
                                          pinned: Set(manager.splits.flatMap(\.ids).filter { id in
                                              manager.tab(with: id)?.bookmarkID.map { !Library.shared.isFavorite($0) && !tiled.contains($0) } ?? false
                                          }))
        // Nested tabs are set in under the tab they're under, up to two levels. A folded tab hides the tabs under it but
        // the one you're on, as a shut folder does.
        let levels = TabTree.levels(manager.treeNodes(in: spaceID))
        tabLevels = levels
        let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let selected = manager.selectedTab(in: spaceID)
        // Tab groups (#209) show like folders: the row at the first tab, tabs indented below. Collapsed, only the current tab
        // stays visible.
        var shownGroup: UUID?
        groupTabCounts = [:]
        for tab in tabs where !rightHalves.contains(tab.id) {
            let group = tab.groupID.flatMap(manager.group)
            if let group, group.id != shownGroup { result.append(.tabGroup(group.id)) }
            shownGroup = group?.id
            if let group { groupTabCounts[group.id, default: 0] += 1 }
            var hidden = group?.isOpen == false
            var parent = tab.parentID.flatMap { byID[$0] }
            var seen: Set<UUID> = []
            while !hidden, let up = parent, seen.insert(up.id).inserted {
                if up.isCollapsed { hidden = true; break }
                parent = up.parentID.flatMap { byID[$0] }
            }
            if hidden, tab !== selected, !manager.partners(of: tab).contains(where: { $0 === selected }) { continue }
            result.append(.tab(tab.id))
            let depth = (group == nil ? 0 : 1) + TabTree.shownLevel(levels[tab.id] ?? 0)
            if depth > 0 { rowDepth[.tab(tab.id)] = depth }
        }
        return result
    }

    /// The tabs that ride in another row instead of having their own: the right half of a split whose left half has a
    /// row here, and a tab split beside a pinned page, which shows in that page's row, as in Arc, so the page shows
    /// once and one row is lit. `pinned` are the pinned pages' tabs.
    nonisolated static func ridingTabs(tabs: [UUID], splits: [(left: UUID, right: UUID)], pinned: Set<UUID>) -> Set<UUID> {
        ridingTabs(tabs: tabs, groups: splits.map { [$0.left, $0.right] }, pinned: pinned)
    }

    /// The same for splits and tile groups (#160), each its pages in order: a group's first page with a row here
    /// carries the rest.
    nonisolated static func ridingTabs(tabs: [UUID], groups: [[UUID]], pinned: Set<UUID>) -> Set<UUID> {
        let rows = Set(tabs)
        var riding: Set<UUID> = []
        for ids in groups {
            let lead = ids.first(where: pinned.contains) ?? ids.first(where: rows.contains)
            if let lead { riding.formUnion(ids.filter { $0 != lead }) }
        }
        return riding.intersection(rows)
    }

    /// The pinned section's rows, folders and pages, with how far in each is set and how many pages each folder holds.
    /// A folder sits where its place says: its stored rank among its parent's children, or just before its first page
    /// when it has never been moved; an empty folder sits at the top of its parent, in the folders' own order. A shut
    /// folder hides all that's inside it but the page you're on and its pages opened since it was shut (#94): the ones
    /// open when you shut it, it hides too (#154). `bookmarks` is the space's pinned pages in list order, the pages that
    /// ride in another's row included, so a folder's place and a page's index are on one line; `riders` are those pages.
    /// `folded`: the section is folded, so only open pages and the page you're on show, each under the folders on its
    /// way (#325).
    static func pinnedRows(bookmarks: [UUID], folders: [BookmarkFolder], riders: Set<UUID> = [], current: UUID?,
                           folded: Bool = false,
                           isOpen: (UUID) -> Bool) -> (rows: [SidebarItem], depth: [SidebarItem: Int], pageCounts: [UUID: Int]) {
        PinnedRows.of(bookmarks: bookmarks, folders: folders, riders: riders, current: current, folded: folded, isOpen: isOpen)
    }

    /// How deep each tab of the space on show is nested, as the list was last built.
    private var tabLevels: [UUID: Int] = [:]
    /// Tab row count per group in the shown space, as of the last build.
    private var groupTabCounts: [UUID: Int] = [:]

    /// The pinned page whose row shows this one: itself, or for the right half of a pinned split, its left half.
    static func rowID(_ bookmarkID: UUID) -> UUID {
        Library.shared.pinnedSplit(containing: bookmarkID)?.left ?? bookmarkID
    }

    // MARK: Layout

    /// In the sidebar folded to icons (#737): square tiles in one column, a split's pages one above the other, no
    /// nesting, the space's name away and a hairline for the Tabs label.
    var iconOnly = false {
        didSet {
            guard iconOnly != oldValue else { return }
            for (item, view) in rows { dress(view, for: item) }
            reload(animated: false)
            needsLayout = true
        }
    }

    /// The column can show titles at its resting width or widened over the page. Both keep split pages stacked.
    private(set) var showsTitles = false
    private(set) var compactTitles = false
    /// Widened on the right: each row its mirror image, the icon trailing where the column has it.
    private(set) var iconsTrailing = false

    /// Apply the new width and side together so each row is dressed once.
    func showTitles(_ widened: Bool, iconsTrailing trailing: Bool, compact: Bool = false) {
        let shows = widened || compact
        guard shows != showsTitles || compact != compactTitles || trailing != iconsTrailing else { return }
        let came = shows && !showsTitles
        showsTitles = shows
        compactTitles = compact
        iconsTrailing = trailing
        for (item, view) in rows { dress(view, for: item) }
        needsLayout = true
        guard came, rows.values.contains(where: { ($0 as? InteractiveView)?.isHovered == true }) else { return }
        // The row pointed at was a tile when the pointer came, with no card or panel of its own: it has one now.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.showsTitles else { return }
                for case let row as InteractiveView in self.rows.values where row.isHovered { row.hoverChanged?(true) }
            }
        }
    }

    /// Folded: what comes between the column's tiles or buttons above and the first row. It's the list's own, so each
    /// space's list has it as it lands, mid-swipe too.
    enum FoldedLead: Equatable {
        case none
        /// A section's break.
        case gap
        /// A section's break with a hairline in it, under the favorites.
        case line
    }
    var foldedLead = FoldedLead.none {
        didSet {
            guard foldedLead != oldValue else { return }
            reload(animated: false)
        }
    }
    /// The hairline under the favorites, between them and the pinned pages or the tabs.
    private let leadLine = ColorView(color: Tokens.Color.separator)

    /// Folded, the list starts right under what's above it, a tile's gap over its first row: Clear, on a hairline that
    /// comes first, reaches up there (#1010).
    var headroom: CGFloat { iconOnly ? Tokens.Sidebar.foldedGap : 0 }

    /// Room above the first row: none when the Tabs label's line comes first, which has its own.
    private var leadHeight: CGFloat {
        guard iconOnly, foldedLead != .none, firstRow != .separator else { return 0 }
        return Tokens.Sidebar.foldedBreak - Tokens.Sidebar.foldedGap
    }

    private func placeLeadLine() {
        let shows = leadHeight > 0 && foldedLead == .line && firstRow != .newTab && firstRow != nil
        (rows[.separator] as? SeparatorRowView)?.leadsColumn = iconOnly && foldedLead == .gap && firstRow == .separator
        if leadLine.superview !== self { addSubview(leadLine) }
        leadLine.isHidden = !shows
        guard shows else { return }
        // Half a section's gap under the tile above, as the Tabs label's line.
        leadLine.frame = backingAlignedRect(NSRect(x: Tokens.Space.x1, y: headroom + Tokens.Sidebar.sectionGap / 2 - Tokens.Sidebar.foldedGap,
                                                   width: max(0, bounds.width - Tokens.Space.x2), height: Tokens.Metric.hairline),
                                            options: .alignAllEdgesNearest)
    }

    /// At a compact width a single tab uses a stacked page's layout too, with the speaker on the icon.
    /// Again whenever its pages change: a row becomes a split or stops being one after it's dressed (#1028).
    private func dressStack(_ view: NSView) {
        let stacked = (view as? TabRowView).map { $0.isSplit || compactTitles } ?? false
        (view as? SidebarRowView)?.iconOnly = iconOnly && (!showsTitles || stacked)
    }

    private func dress(_ view: NSView, for item: SidebarItem) {
        // Titles first going back, last coming out, so a row's buttons are worked out once.
        let stacks = iconOnly && showsTitles
        (view as? SidebarRowView)?.compactTitle = iconOnly && compactTitles
        if !stacks { (view as? TabRowView)?.stacksTitles = false }
        dressStack(view)
        if stacks { (view as? TabRowView)?.stacksTitles = true }
        (view as? SidebarRowView)?.iconTrailing = iconOnly && showsTitles && iconsTrailing
        if let row = view as? SidebarRowView {
            row.keyboardFocusChanged = { [weak self, weak row] focused in
                guard let self, let row, self.iconOnly, !self.showsTitles, row.superview === self else { return }
                self.onTileFocus?(item, row, focused)
            }
        }
        if let separator = view as? SeparatorRowView {
            separator.iconOnly = iconOnly
            separator.isWidened = iconOnly && showsTitles && !compactTitles
            separator.clearLeads = separator.isWidened && iconsTrailing
            // Clear's fill is over the rows it stands between.
            separator.layer?.zPosition = iconOnly ? 1 : 0
        }
        if item == .header { view.isHidden = !showsName }
    }

    /// The space's name over the rows: not with the icons alone, nor turned off in Settings (#1051). The row stays
    /// in the list either way, with no height.
    private var showsName: Bool { !iconOnly && (privateLabel || SpaceHeaderView.isShown) }

    /// A row's height: as `SidebarItem.height` has it, or with the icons alone, a square for each of its pages.
    private func height(of item: SidebarItem) -> CGFloat {
        if item == .header, !showsName { return 0 }
        guard iconOnly else { return item.height }
        let side = Tokens.Sidebar.foldedTile
        switch item {
        // A section's break less the gap the row above already leaves.
        case .separator: return Tokens.Sidebar.foldedBreak - Tokens.Sidebar.foldedGap
        case .tab(let id): return TabRowView.iconOnlyHeight(side: side, pages: 1 + (manager?.tab(with: id).map { manager?.rowMates(of: $0).count ?? 0 } ?? 0))
        case .bookmark(let id):
            let riders = Library.shared.pinnedSplit(containing: id).map { $0.left == id ? $0.riders.count : 0 } ?? 0
            let beside = riders == 0 && manager?.bookmarkTab(for: id).flatMap { manager?.partner(of: $0) } != nil ? 1 : 0
            return TabRowView.iconOnlyHeight(side: side, pages: 1 + riders + beside)
        default: return side
        }
    }

    /// Frames for a list of items stacked top to bottom.
    private func frames(for items: [SidebarItem]) -> [(SidebarItem, NSRect)] {
        var y = headroom + leadHeight
        var result: [(SidebarItem, NSRect)] = []
        for item in items {
            let h = height(of: item)
            var inset: CGFloat = 0
            inset = iconOnly ? 0 : Self.indent(depth: rowDepth[item] ?? 0)
            result.append((item, NSRect(x: inset, y: y, width: bounds.width - inset, height: h)))
            y += h + (item == .separator || item == .header ? 0 : iconOnly ? Tokens.Sidebar.foldedGap : rowGap)
        }
        return result
    }

    var contentHeight: CGFloat {
        (frames(for: items).last?.1.maxY ?? 0) + Tokens.Space.x2
    }

    func reload(animated: Bool) {
        Freezes.mark("sidebar reload")
        #if DEBUG
        debugReloads += 1
        #endif
        // Re-place the space name after a reload, which may recreate its row at a new size.
        defer { followMarks(); pinHeader(); rowsAsIs = false }
        libraryIconKeys = [:]
        guard drag == nil else { return }
        // A window's own list reloads whenever its tabs or spaces change, the space it shows mid-switch or not: a list
        // filled ahead for a neighbor space knows by this whether it may be out of date.
        if !fillsAhead { Self.changes += 1 }
        items = buildItems()
        apply(items: items, animated: animated)
    }

    /// A list beside the sidebar's own, filled ahead with a neighbor space: its reloads aren't the window's changes.
    var fillsAhead = false

    /// Counts reloads of the lists that show a window's own space.
    private(set) static var changes = 0

    private func apply(items displayed: [SidebarItem], animated: Bool) {
        madeThisTurn = 0
        let layout = frames(for: displayed)
        placeLeadLine()
        let visible = Set(displayed)
        shownLayout = layout
        shownFrames = Dictionary(layout, uniquingKeysWith: { a, _ in a })
        let near = nearRect, inSight = sightRect

        // A page that changes kind (a tab pinned with ⌘D, or a pinned page made a tab again) keeps one row that
        // glides from where it was to where it now belongs, instead of one fading out and another fading in.
        // Which page a row shows; for rows that are leaving, the page it showed last time, since an unpinned page has
        // already left its pinned item by now.
        func pageID(_ item: SidebarItem) -> UUID? {
            switch item {
            case .tab(let id): id
            case .bookmark(let id): manager?.bookmarkTab(for: id)?.id ?? shownPages[item]
            default: nil
            }
        }
        var departing: [UUID: NSRect] = [:]
        for (item, view) in rows where !visible.contains(item) && view !== drag?.view {
            if animated, let id = pageID(item) { departing[id] = view.frame }
        }

        // Consecutive closing rows (a folder closing) collapse as one block, accordion-style: each slides up as the rows above
        // it close, keeping the block's bottom on the rows below, onto the row above the block.
        var foldTo: [ObjectIdentifier: CGFloat] = [:]
        if animated, !Tokens.Motion.reduceMotion {
            var above: (item: SidebarItem, oldMaxY: CGFloat)?
            var anchor: CGFloat?
            // Skip the space name; it's pinned to the top while scrolled.
            for (item, view) in rows.sorted(by: { $0.value.frame.minY < $1.value.frame.minY }) where view !== drag?.view && item != .header {
                if visible.contains(item) {
                    above = (item, view.frame.maxY)
                    anchor = nil
                    continue
                }
                if anchor == nil {
                    let top = view.frame.minY
                    if let above, let now = shownFrames[above.item] { anchor = now.maxY + (top - above.oldMaxY) } else { anchor = top }
                }
                foldTo[ObjectIdentifier(view)] = anchor
            }
        }

        // Leaving rows fade out where they are; out of sight, they simply go.
        for (item, view) in rows where !visible.contains(item) && view !== drag?.view {
            rows[item] = nil
            if let id = pageID(item), departing[id] != nil, displayed.contains(where: { pageID($0) == id }) {
                setAside(view, of: item)
                continue
            }
            if animated, Self.overlaps(view.frame, near) {
                if let y = foldTo[ObjectIdentifier(view)], abs(y - view.frame.minY) > 0.5 {
                    Tokens.Motion.glide(view, to: NSRect(origin: NSPoint(x: view.frame.minX, y: y), size: view.frame.size))
                }
                collapse(view)
            } else {
                setAside(view, of: item)
            }
        }

        var changes: [() -> Void] = []
        var moves: [(NSView, NSRect)] = []
        // Start point for consecutive arriving rows (a folder opening): just below the row above them. The reverse of
        // `collapse`, so rows below never pass over the block.
        var unfoldFrom: CGFloat?
        for (item, frame) in layout {
            if let view = rows[item] {
                // A row out of sight, staying out of sight, gives its view up: only the rows near what's on screen
                // have one.
                if view !== drag?.view, !keepsView(item, view), !Self.overlaps(frame, near), !Self.overlaps(view.frame, near) {
                    rows[item] = nil
                    setAside(view, of: item)
                    unfoldFrom = nil
                    continue
                }
                if !rowsAsIs { configure(view, for: item) }
                // Skip the space name; it's pinned to the top while scrolled.
                unfoldFrom = view === drag?.view || item == .header ? nil : view.frame.maxY + (item == .separator ? 0 : rowGap)
                // `pinHeader` places the space name while scrolled.
                if view === drag?.view || item == .header { continue }
                if view.frame != frame {
                    if animated { moves.append((view, frame)) } else { view.frame = frame }
                }
            } else {
                // Out of sight it waits, made just after (or when a scroll comes to it), unless it's a page on its way
                // from a row in sight.
                guard Self.overlaps(frame, inSight) || Self.alwaysMade(item) || (animated && pageID(item).map { departing[$0] != nil } == true) else { continue }
                if !takesRow(item) { continue }
                let view = makeRow(item)
                if animated, let id = pageID(item), let from = departing[id] {
                    view.frame = from
                    carry(view, to: frame)
                } else {
                    if animated, !Tokens.Motion.reduceMotion, let start = unfoldFrom, start < frame.minY - 0.5 {
                        view.frame = NSRect(x: frame.minX, y: start, width: frame.width, height: frame.height)
                        Tokens.Motion.glide(view, to: frame)
                    } else {
                        view.frame = frame
                    }
                    if animated {
                        view.alphaValue = 0
                        changes.append { view.animator().alphaValue = 1 }
                        grow(view)
                    }
                }
            }
        }
        // Rows slide on the render server, so a gap that moves again mid-slide carries on from where things are.
        // The rest move at drag speed, from keys too: a ⌘T tab arrives as a ⌘W tab leaves, and typing isn't delayed.
        for (view, frame) in moves {
            Tokens.Motion.glide(view, to: frame, duration: Tokens.Motion.standard, timing: Tokens.Motion.drawer)
        }
        // Reduce Motion: arriving rows crossfade, as closing ones do.
        let fade = Tokens.Motion.reduceMotion ? Tokens.Motion.crossfading : Tokens.Motion.snappy
        if !changes.isEmpty { Tokens.Motion.animate(fade, evenFromKeyboard: true) { changes.forEach { $0() } } }
        // The carried row's faint stand-in, and the rows going with it, show only in its own space.
        drag?.view.isHidden = !carriedRowShown
        if carriedRowShown { for item in drag?.faint ?? [] { rows[item]?.alphaValue = CarriedCopy.faint } }
        shownPages = [:]
        for item in displayed { if let id = pageID(item) { shownPages[item] = id } }
        rowsAsIs = false
        updateDocumentHeight()
        pinHeader()
        slideCard()
        fillSoon()
        prefetchVisibleIcons()
    }

    /// A row that's going (a closed tab) folds away: it stops taking clicks at once, and its height closes to nothing
    /// as it fades, in step with the rows below gliding up, so they never slide over it. With Reduce Motion it fades.
    private func collapse(_ view: NSView) {
        (view as? SidebarRowView)?.isLeaving = true
        if let row = view as? TabRowView {
            row.isHovered = false
            row.closeButton.isHidden = true
        }
        guard let layer = view.layer, !Tokens.Motion.reduceMotion else {
            Tokens.Motion.animate(Tokens.Motion.crossfading, evenFromKeyboard: true, { view.animator().alphaValue = 0 }, completion: { view.removeFromSuperview() })
            return
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { view.removeFromSuperview() }
        let shown = layer.presentation()?.opacity ?? 1
        reveal(layer, from: layer.bounds.height, to: 0)
        let fade = Tokens.Motion.easeAnimation(keyPath: "opacity", duration: Tokens.Motion.standard)
        fade.fromValue = shown
        fade.toValue = 0
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "opacity")
        CATransaction.commit()
    }

    /// Arriving rows (new tab, opened link, moved tab, opened group) grow from zero height while fading in, in step with
    /// the rows below (`collapse` reversed). Reduce Motion: fade only.
    private func grow(_ view: NSView) {
        guard let layer = view.layer, !Tokens.Motion.reduceMotion else { return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak layer] in layer?.mask = nil }
        reveal(layer, from: 0, to: layer.bounds.height)
        CATransaction.commit()
    }

    /// Shows a row's top `from`...`to` points through a mask, on the same curve and pace as the rows gliding around
    /// it (`Motion.standard`, on the drawer curve), so the two edges move together and nothing overlaps.
    private func reveal(_ layer: CALayer, from: CGFloat, to: CGFloat) {
        let mask = CALayer()
        mask.backgroundColor = NSColor.black.cgColor
        mask.anchorPoint = .zero
        mask.position = .zero
        mask.bounds = CGRect(x: 0, y: 0, width: layer.bounds.width, height: to)
        layer.mask = mask
        let open = Tokens.Motion.easeAnimation(keyPath: "bounds.size.height", duration: Tokens.Motion.standard)
        open.timingFunction = Tokens.Motion.drawer
        open.fromValue = from
        open.toValue = to
        open.fillMode = .backwards
        mask.add(open, forKey: "reveal")
    }

    /// The page each row showed at the last update.
    private var shownPages: [SidebarItem: UUID] = [:]

    // MARK: Rows near the screen
    //
    // Every row of the list has a place, but only the ones on screen or a screenful from it have a view: a folder of
    // hundreds of pages opens at once, and a scroll makes the rows it comes to.

    /// Where each row of the list as last laid out sits, whether it has a view or not.
    private var shownLayout: [(SidebarItem, NSRect)] = []
    private var shownFrames: [SidebarItem: NSRect] = [:]
    private var scrollObservers: [NSObjectProtocol] = []

    /// What's on screen of the list and a screenful above and below it.
    private var nearRect: NSRect {
        // VoiceOver walks every row, not only the ones in sight: with it on, every row has its view.
        guard !NSWorkspace.shared.isVoiceOverEnabled, let clip = enclosingScrollView?.contentView else { return bounds }
        let shown = convert(clip.bounds, from: clip)
        let reach = max(shown.height, 400)
        return NSRect(x: 0, y: shown.minY - reach, width: bounds.width, height: shown.height + reach * 2)
    }

    /// What's on screen of the list now: the rows a change makes at once.
    private var sightRect: NSRect {
        guard let clip = enclosingScrollView?.contentView else { return bounds }
        return convert(clip.bounds, from: clip).insetBy(dx: 0, dy: -Tokens.Sidebar.rowHeight)
    }

    private var fillPending = false

    /// The rows a screenful either side get their views on the next turn, once what's on screen has shown.
    private func fillSoon() {
        guard !fillPending else { return }
        fillPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.fillPending = false
                self?.fillNear()
            }
        }
    }

    /// Only up and down counts: a row's width can be nothing yet before the list is laid out.
    private static func overlaps(_ frame: NSRect, _ area: NSRect) -> Bool { frame.maxY >= area.minY && frame.minY <= area.maxY }

    /// The rows that always have a view, wherever the list is scrolled: the code around the list reaches for them.
    private static func alwaysMade(_ item: SidebarItem) -> Bool { item == .header || item == .separator || item == .newTab }

    /// A row out of sight that still keeps its view: one being renamed, or one still moving.
    private func keepsView(_ item: SidebarItem, _ view: NSView) -> Bool {
        if Self.alwaysMade(item) { return true }
        if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: view) { return true }
        return view.layer?.animationKeys()?.isEmpty == false
    }

    /// A row's view, made and set up as the list stands now: one set aside by a row that left, if there is one.
    private func makeRow(_ item: SidebarItem) -> NSView {
        if let view = reusedRow(for: item) { return view }
        let view = makeView(for: item)
        rows[item] = view
        dress(view, for: item)
        configure(view, for: item)
        (view as? TabRowView)?.number = numbers[item]
        if let drag, carriedRowShown, drag.faint.contains(item) { view.alphaValue = CarriedCopy.faint }
        if let drag, let id = Self.folderRowID(item) { (view as? FolderRowView)?.isDropTarget = drag.folderTarget == id }
        addSubview(view, positioned: .below, relativeTo: drag?.view)
        return view
    }

    // MARK: Rows used again
    //
    // Making a row and putting it in the window takes a few milliseconds, so a space's worth of new rows (a space
    // switch landing, a scroll through a long list) held the main thread for several frames. A row that leaves at once
    // is hidden and set aside instead, still in the list, and the next row of its kind takes it, as NSTableView reuses
    // its cell views. Rows that fold away, are being renamed or carried, or are pressed are let go as before.

    fileprivate enum RowKind {
        case tab, pinned, folder, group
        init?(_ item: SidebarItem) {
            switch item {
            case .tab: self = .tab
            case .bookmark: self = .pinned
            case .folder: self = .folder
            case .tabGroup: self = .group
            default: return nil
            }
        }
    }
    /// About two screenfuls of each kind for a sidebar's lists: more than a scroll or a space switch hands on at once.
    private static let spareLimit = 60

    /// Rows set aside, hidden in the list that let them go: one set for a sidebar's lists, so a row the list on
    /// screen lets go can show the next space beside it, and the other way round.
    final class SpareRows {
        fileprivate var byKind: [RowKind: [SidebarRowView]] = [:]
    }
    var spares = SpareRows()
    private var spareRows: [RowKind: [SidebarRowView]] {
        get { spares.byKind }
        set { spares.byKind = newValue }
    }

    /// Set when this list takes over from the sidebar's own at a space switch's landing with nothing changed since it
    /// was filled: its rows are already set up and drawn for the space, so the reload after leaves them be.
    private var rowsAsIs = false

    /// A space switch's landing: this list, filled ahead and slid in with the space coming in, becomes the sidebar's
    /// own in place of `old`, so the frame it lands on moves and draws nothing. It takes what the window set on `old`.
    /// `asIs`: nothing changed since it was filled.
    func takeOver(from old: SidebarListView, asIs: Bool) {
        privateLabel = old.privateLabel
        onEscape = old.onEscape
        old.onEscape = nil
        pickedCards = old.pickedCards
        old.pickedCards = nil
        clearPickedCards = old.clearPickedCards
        old.clearPickedCards = nil
        onFold = old.onFold
        old.onFold = nil
        pinnedTile = old.pinnedTile
        old.pinnedTile = nil
        allowsDragging = old.allowsDragging
        // Rows picked in the list while it slid in stay picked.
        if marked.isEmpty {
            marked = old.marked
            pickOrder = old.pickOrder
        }
        old.marked = []
        old.pickOrder = []
        let numbers = old.numbers, zoom = old.zoomedTabID
        old.showNumbers([:])
        old.zoomedTabID = nil
        rowsAsIs = asIs && zoomedTabID == zoom && numbers.isEmpty && marked.isEmpty && clearPreview == nil
        showNumbers(numbers)
        zoomedTabID = zoom
        fillsAhead = false
        old.fillsAhead = true
        prefetchVisibleIcons()
    }

    /// A row leaving the list at once: hidden and kept for the next of its kind, or let go.
    private func setAside(_ view: NSView, of item: SidebarItem) {
        guard drag == nil, let kind = RowKind(item), let row = view as? SidebarRowView, row.superview === self,
              row.canBeReused, (spareRows[kind]?.count ?? 0) < Self.spareLimit,
              !((window?.firstResponder as? NSView)?.isDescendant(of: row) ?? false) else {
            view.removeFromSuperview()
            return
        }
        if cardRow === row { cardRow = nil }
        if waitingRow === row { waitingRow = nil }
        row.isHidden = true
        row.resetForReuse()
        spareRows[kind, default: []].append(row)
    }

    /// A row set aside, given to `item` and set up as a new one would be; nil while there's none, or during a drag.
    private func reusedRow(for item: SidebarItem) -> NSView? {
        guard drag == nil, let kind = RowKind(item), let row = spareRows[kind]?.popLast() else { return nil }
        rows[item] = row
        // Set aside by another of the sidebar's lists.
        if row.superview !== self { addSubview(row) }
        // A new row comes in still: nothing it was set to turns or fades into place.
        row.isSettingUp = true
        Tokens.Motion.withoutAnimation {
            bind(row, to: item)
            dress(row, for: item)
            configure(row, for: item)
            (row as? TabRowView)?.number = numbers[item]
            // Inked for this list's space, as a row joining the window is.
            row.stateDidChange(animated: false)
            row.isHidden = false
        }
        row.isSettingUp = false
        row.layer?.removeAllAnimations()
        Self.settleIcons(in: row)
        return row
    }

    private static func settleIcons(in view: NSView) {
        for child in view.subviews {
            if let icon = child as? FaviconView { icon.settle() } else { settleIcons(in: child) }
        }
    }

    private func dropSpareRows() {
        spareRows.values.joined().forEach { $0.removeFromSuperview() }
        spareRows = [:]
    }

    /// A row's view, made for it now if it's in the list but out of sight.
    private func madeRow(_ item: SidebarItem) -> NSView? {
        if let view = rows[item] { return view }
        guard let frame = shownFrames[item] else { return nil }
        let view = makeRow(item)
        view.frame = NSRect(x: frame.minX, y: frame.minY, width: bounds.width - frame.minX, height: frame.height)
        return view
    }

    /// After a scroll or a resize: rows coming near the screen get their views, and ones well away give theirs up.
    private func fillNear() {
        guard !shownLayout.isEmpty else { return }
        let near = nearRect
        // A little further out before letting go, so a row near the edge doesn't come and go with each small scroll.
        // First, so the rows coming near can use their views.
        let far = near.insetBy(dx: 0, dy: -near.height / 4)
        for (item, view) in rows where view !== drag?.view && !keepsView(item, view) && !Self.overlaps(view.frame, far) {
            rows[item] = nil
            setAside(view, of: item)
        }
        madeThisTurn = 0
        for (item, frame) in shownLayout where rows[item] == nil && (Self.overlaps(frame, near) || Self.alwaysMade(item)) {
            guard takesRow(item) else { fillSoon(); break }
            let view = makeRow(item)
            view.frame = NSRect(x: frame.minX, y: frame.minY, width: bounds.width - frame.minX, height: frame.height)
        }
        prefetchVisibleIcons()
    }

    /// Asks for missing icons only for rows actually in view, not the buffer made ready above and below for scrolling.
    func prefetchVisibleIcons() {
        guard isVisibleForPrefetch, window != nil, !isHiddenOrHasHiddenAncestor else {
            iconPrefetch.cancel()
            return
        }
        let visible = visibleRect
        let actions = rows.filter({ $0.value.frame.intersects(visible) }).compactMap { entry -> (@MainActor () -> Void)? in
            guard case .bookmark(let id) = entry.key else { return nil }
            return { [weak self] in
                guard let self, self.isVisibleForPrefetch, self.window != nil, !self.isHiddenOrHasHiddenAncestor,
                      let view = self.rows[entry.key], view.frame.intersects(self.visibleRect),
                      let bookmark = Library.shared.bookmark(id) else { return }
                if bookmark.displayIcon == nil { FaviconStore.shared.prefetch(for: bookmark.url) }
                let riders = Library.shared.pinnedSplit(containing: id).flatMap { $0.left == id ? $0.riders.compactMap(Library.shared.bookmark) : nil } ?? []
                for mark in riders where mark.displayIcon == nil { FaviconStore.shared.prefetch(for: mark.url) }
            }
        }
        iconPrefetch.schedule(actions)
    }

    /// Filling a list ahead, out of sight: so many rows a turn of the run loop, the rest on the turns after, so filling
    /// it never holds up what's on screen. Nil: all at once.
    var rowsPerTurn: Int?
    private var madeThisTurn = 0

    /// Whether `item`'s row may be made this turn.
    private func takesRow(_ item: SidebarItem) -> Bool {
        guard let rowsPerTurn, !Self.alwaysMade(item) else { return true }
        madeThisTurn += 1
        return madeThisTurn <= rowsPerTurn
    }

    /// About to show: every row near the screen made now.
    func fillNow() {
        rowsPerTurn = nil
        fillNear()
    }

    /// The list takes in its scroll view's scrolling, to make the rows it comes to.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        scrollObservers.forEach(NotificationCenter.default.removeObserver)
        scrollObservers = []
        guard let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            scrollObservers.append(NotificationCenter.default.addObserver(forName: name, object: clip, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.fillNear()
                    self?.pinHeader()
                }
            })
        }
    }

    /// A page moving between the tabs and the pinned section travels there for you to see: it lifts above the other
    /// rows with a soft shadow, glides to its new place, and settles back down.
    private func carry(_ view: NSView, to frame: NSRect) {
        guard !Tokens.Motion.reduceMotion else { view.frame = frame; return }
        view.wantsLayer = true
        addSubview(view)
        let layer = view.layer
        // The row's own shadow (the card of the tab you're on) is lent to the lift and given back after it.
        let own = layer.map { ($0.shadowColor, $0.shadowRadius, $0.shadowOffset, $0.shadowPath) }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak view] in
            MainActor.assumeIsolated {
                guard let view, let layer = view.layer, layer.animation(forKey: "lift") == nil else { return }
                if let own {
                    layer.shadowColor = own.0
                    layer.shadowRadius = own.1
                    layer.shadowOffset = own.2
                    layer.shadowPath = own.3
                }
                // A row draws its card from its state, which may have changed while it moved.
                (view as? InteractiveView)?.stateDidChange(animated: false)
                view.refreshCardShadowPath()
            }
        }
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowRadius = Tokens.Shadow.carryRadius
        // Its shape given up front, so the shadow costs nothing to draw while it moves.
        let radius = Tokens.Sidebar.rowRadius
        layer?.shadowPath = CGPath(roundedRect: view.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        layer?.shadowOffset = CGSize(width: 0, height: isFlipped ? Tokens.Shadow.carryDrop : -Tokens.Shadow.carryDrop)
        let lift = CAKeyframeAnimation(keyPath: "shadowOpacity")
        lift.values = [0, 0.14, 0.14, 0]
        lift.keyTimes = [0, 0.25, 0.7, 1]
        lift.duration = Tokens.Motion.standard
        layer?.add(lift, forKey: "lift")
        CATransaction.commit()
        Tokens.Motion.glide(view, to: frame, duration: Tokens.Motion.standard, timing: Tokens.Motion.drawer)
    }

    private func updateDocumentHeight() {
        guard let clip = enclosingScrollView?.contentView else { return }
        let height = max(contentHeight, clip.bounds.height)
        if frame.height != height { setFrameSize(NSSize(width: clip.bounds.width, height: height)) }
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        guard oldSize.width != bounds.width else { return }
        let layout = frames(for: items)
        placeLeadLine()
        // `pinHeader` places the space name; when scrolled it lives in the scroll view, not at the list's frame.
        for (item, frame) in layout where item != .header {
            if let view = rows[item], view !== drag?.view { view.frame = frame }
        }
        drag?.view.frame.size.width = bounds.width
        if drag == nil {
            shownLayout = layout
            shownFrames = Dictionary(layout, uniquingKeysWith: { a, _ in a })
        }
        fillNear()
        pinHeader()
    }

    // MARK: Folders

    /// Pinned pages shown inside an open folder, set in by this much.
    nonisolated static let folderIndent: CGFloat = 14
    /// Folders this deep set their rows in a full step each; deeper ones half a step, so a tree imported eight deep
    /// still leaves its names room in a narrow sidebar, each level a step in from the one it's in.
    nonisolated static let fullIndentLevels = 3

    /// How far in a row sits, `depth` folders deep.
    nonisolated static func indent(depth: Int) -> CGFloat {
        let full = min(depth, fullIndentLevels), half = max(0, depth - fullIndentLevels)
        return CGFloat(full) * folderIndent + CGFloat(half) * (folderIndent / 2).rounded()
    }

    /// The folder or tab group a row shows: the two are drawn alike and take the same drop highlight.
    nonisolated static func folderRowID(_ item: SidebarItem) -> UUID? {
        switch item {
        case .folder(let id), .tabGroup(let id): id
        default: nil
        }
    }
    /// How many folders in each pinned row is drawn, in the list as last built.
    private var rowDepth: [SidebarItem: Int] = [:]
    /// How many pinned pages each folder holds, at any depth, in the list as last built.
    private var folderPageCounts: [UUID: Int] = [:]

    /// The carried row's start, from how far across the pointer moved since it picked up a row `depth` steps in: a
    /// level for each whole step, so a drift of less than a step either way keeps the level it was picked up at.
    nonisolated static func nestX(pointer: CGFloat, grabbedAt: CGFloat, depth: Int) -> CGFloat {
        let steps = Int(((pointer - grabbedAt) / folderIndent).rounded(.towardZero))
        return indent(depth: max(0, depth + steps))
    }

    /// Whether a carried tab's start (`nestX`) is set in as far as a row `depth` steps in: past half a step short of it.
    nonisolated static func setsIn(_ x: CGFloat, depth: Int) -> Bool {
        x > indent(depth: depth) - folderIndent / 2
    }

    /// The folder a drop at the gap would go into: right under an open folder, between two of its pages, or just
    /// after its last page with the pointer set in.
    private func folderForGap(in items: [SidebarItem], pointX: CGFloat) -> UUID? {
        guard let gap = items.firstIndex(of: .placeholder) else { return nil }
        let before = gap > 0 ? items[gap - 1] : nil
        let after = gap + 1 < items.count ? items[gap + 1] : nil
        if case .folder(let id)? = before, Library.shared.folder(id)?.isOpen == true { return id }
        // Parents and depths looked up once, not searched for each folder on the way up (#961).
        let levels = Library.folderLevels(Library.shared.spaces)
        func parent(_ id: UUID) -> UUID? { levels[id]?.parent ?? nil }
        func depth(_ id: UUID) -> Int { levels[id]?.depth ?? 0 }
        // The folder a row is inside: a page's own folder, or a folder's parent.
        func folder(of item: SidebarItem?) -> UUID? {
            switch item {
            case .bookmark(let id)?:
                // The folder it's drawn in: its own, or for a page shown under a shut folder, that shut folder, never one
                // hidden inside it.
                let shown = rowDepth[.bookmark(id)] ?? 0
                guard shown > 0, var folder = Library.shared.folderID(containing: id) else { return nil }
                while depth(folder) + 1 > shown, let up = parent(folder) { folder = up }
                return folder
            case .folder(let id)?: return parent(id)
            default: return nil
            }
        }
        let below = folder(of: after)
        // After a folder's last row, how far in the pointer is picks how many folders out it lands, never further out
        // than the row below it.
        var candidate = folder(of: before)
        while let id = candidate {
            if id == below { return id }
            if pointX > Self.indent(depth: depth(id) + 1) + Tokens.Space.x2 { return id }
            candidate = parent(id)
        }
        return nil
    }

    /// One tap for a move that changes the target, however many of its parts changed: the first tap in a move is the
    /// one the hand feels.
    private func tapForTarget() {
        guard tappedTick != moveTick else { return }
        tappedTick = moveTick
        Haptics.snap()
        SidebarDragTiming.tapped()
    }

    /// Lights the folder or group row that takes the drop. A new target is the only news: the same one again changes
    /// nothing, so the rows are left alone.
    private func showFolderTarget(_ id: UUID?) {
        guard id != lastFolderTarget else { return }
        if id != nil { tapForTarget() }
        lastFolderTarget = id
        for (item, view) in rows {
            guard let row = view as? FolderRowView, let rowID = Self.folderRowID(item) else { continue }
            row.isDropTarget = rowID == id
        }
    }

    /// Pages Clear would close while it has hover or focus; their rows dim.
    private var clearPreview: Set<UUID>?

    /// Hover or focus on Clear dims the rows it would close; leaving restores them.
    private func previewClear(_ on: Bool) {
        guard let manager else { return }
        clearPreview = on ? Set(manager.tabsToClear(in: shownSpaceID ?? manager.currentSpaceID).tabs.map(\.id)) : nil
        for case let row as TabRowView in rows.values { showClearPreview(row) }
    }

    private func showClearPreview(_ row: TabRowView) {
        let pages = row.pages
        row.isAboutToClear = !row.isBookmark && clearPreview.map { ids in pages.contains { ids.contains($0.id) } } == true
    }

    /// Starts renaming a folder's row (a new folder, or Rename in its menu).
    func renameFolder(_ id: UUID) {
        layoutSubtreeIfNeeded()
        (renameRow(.folder(id)) as? FolderRowView)?.beginRename()
    }

    /// The row to type a name in: its own, or folded, its row in the whole sidebar out over the column (#1010).
    private func renameRow(_ item: SidebarItem) -> NSView? {
        guard let row = shownRow(item) else { return nil }
        if iconOnly { return unfoldForRename?(item) }
        return row
    }
    /// Folded (#1010): the whole sidebar brought out, and the row to rename in (set by the sidebar).
    var unfoldForRename: ((SidebarItem) -> NSView?)?
    /// A row is about to be carried (set by the sidebar).
    var onDragWillStart: (() -> Void)?
    /// Folded: a tile took or lost keyboard focus, which brings the whole sidebar out (set by the sidebar, #1010).
    var onTileFocus: ((SidebarItem, NSView, Bool) -> Void)?

    /// Starts renaming a group row (new group, or Rename).
    func renameGroup(_ id: UUID) {
        layoutSubtreeIfNeeded()
        (renameRow(.tabGroup(id)) as? FolderRowView)?.beginRename()
    }

    // MARK: Hover

    /// Over the list: the space header offers Clear.
    private(set) var isPointerInside = false {
        didSet {
            (rows[.separator] as? SeparatorRowView)?.showsClear = showsClear
        }
    }
    /// Clear is offered under the pointer, never while something is being dragged past it, nor again right after it.
    private var showsClear: Bool { isPointerInside && drag == nil }

    /// The next press can arrive before AppKit updates tracking areas for the rows sliding up.
    /// Use the row at its new frame, including the part of a split now under the pointer.
    func refreshAfterClose() {
        guard drag == nil, let window, window.isVisible, let superview else { return }
        let point = InteractiveView.pointer(in: window)
        guard visibleRect.contains(convert(point, from: nil)),
              let hit = hitTest(superview.convert(point, from: nil)),
              let row = (hit as? TabRowView) ?? (hit.superview as? TabRowView) else { return }
        // The next left press can already be down while AppKit dispatches the preceding
        // mouseUp. Only arm the replacement row, never other controls along a drag.
        if InteractiveView.heldButtons() == 1, SidebarView.appIsActive(), InteractiveView.isPointerOn(window),
           !TouchPress.isTouchScroll(at: ProcessInfo.processInfo.systemUptime) {
            row.updateHover(at: point, afterClose: true)
        }
        HoverHold.refresh(in: row)
        row.layoutSubtreeIfNeeded()
    }

    /// Hover follows where the pointer really is, once rows have moved under it during a drag.
    private func syncHover() {
        guard let window else { return }
        let mouse = window.mouseLocationOutsideOfEventStream
        isPointerInside = bounds.contains(convert(mouse, from: nil))
        for case let row as InteractiveView in rows.values {
            row.isHovered = row.bounds.contains(row.convert(mouse, from: nil))
        }
    }
    private var hoverArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return (rows[.separator] as? SeparatorRowView)?.clear(at: convert(point, from: superview)) ?? hit
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let active: NSTrackingArea.Options = tracksHoverWhileInactive ? .activeAlways : .activeInKeyWindow
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, active, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isPointerInside = true
        // Clear shown by a tap: hover takes over.
        if let separator = rows[.separator] { TouchReveal.pointerMoved(over: separator) }
    }
    #if DEBUG
    func debugHover(_ on: Bool) { isPointerInside = on }
    /// Hover on or off Clear dims the rows it would close. Returns the tooltip.
    func debugClearHover(_ on: Bool) -> String {
        isPointerInside = on
        let separator = rows[.separator] as? SeparatorRowView
        separator?.clearButton.isHovered = on
        return separator?.clearButton.toolTip ?? "-"
    }
    #endif
    override func mouseExited(with event: NSEvent) { pointerLeft() }

    /// No row hovered: the list is moving under a pointer that isn't (`HoverHold`).
    func clearHover() {
        for case let row as InteractiveView in rows.values { row.isHovered = false }
    }

    private func pointerLeft() {
        isPointerInside = false
        // The rows of pages closed under the pointer go now it's gone.
        guard !heldPins.isEmpty else { return }
        heldPins = []
        reload(animated: true)
    }

    // MARK: Held rows

    /// Pinned pages whose rows showed under the pointer when they stopped being open (⌘W, their ×): in a folded
    /// section or a shut folder they keep their rows, unloaded, until the pointer leaves the list, so nothing moves
    /// under it mid-action, as Safari keeps a closed tab's place until you leave the tab bar.
    private var heldPins: Set<UUID> = []
    /// The space they're in: going to another lets them go.
    private var heldSpace: UUID?

    /// The pinned pages open when the list was last built.
    private var openAtBuild: Set<UUID> = []

    /// A page's tab counts as open while it's loaded, or opened and about to load; not asleep nor waiting since a
    /// relaunch.
    static func isRunning(_ tab: Tab) -> Bool { tab.isLoaded || !(tab.isAsleep || tab.isRestored) }

    private func holdPins(shownSpace: UUID, pages: [UUID], running: (UUID) -> Bool) {
        guard let manager else { return }
        if heldSpace != manager.currentSpaceID { heldPins = []; heldSpace = manager.currentSpaceID; openAtBuild = [] }
        guard shownSpace == manager.currentSpaceID else { return }
        let open = Set(pages.filter(running))
        defer { openAtBuild = open }
        guard isPointerInside else { heldPins = []; return }
        // Rows on show whose pages were open last time and aren't now.
        for case .bookmark(let id) in items where openAtBuild.contains(id) && !open.contains(id) { heldPins.insert(id) }
    }

    /// Folding the section lets every held row go; opening or shutting a folder, the ones in it.
    func forgetHeldPins() { heldPins = [] }
    func forgetHeldPins(_ ids: [UUID]) { heldPins.subtract(ids) }

    // MARK: Rows

    private func makeView(for item: SidebarItem) -> NSView {
        switch item {
        case .header:
            let header = SpaceHeaderView()
            header.onClick = { [weak self, weak header] event in
                guard let self, let header else { return }
                // The profile's name opens Settings › Profiles.
                if header.isOnProfile(event.locationInWindow) { self.delegate?.listShowProfiles(); return }
                // The name folds the pinned tabs away, as the chevron does; the space itself is edited from its menu.
                self.toggleCollapsed()
            }
            header.onToggleCollapsed = { [weak self] in self?.toggleCollapsed() }
            header.onRightClick = { [weak self, weak header] _ in
                let menu = self?.delegate?.listMenu(for: .header)
                guard let header, header.canCollapse else { return menu }
                // The pinned tabs fold from here too, not only from the chevron.
                let folding = menu ?? NSMenu()
                folding.autoenablesItems = false
                if !folding.items.isEmpty { folding.insertItem(.separator(), at: 0) }
                folding.insertItem(SidebarMenus.Item(header.isCollapsed ? String(localized: "Show Pinned Tabs", comment: "Item in the context menu of the space's name above its pinned tabs: unfolds them.")
                                                                          : String(localized: "Hide Pinned Tabs", comment: "Item in the context menu of the space's name above its pinned tabs: folds them away."),
                                                   symbol: header.isCollapsed ? SidebarMenus.Symbol.showPins : SidebarMenus.Symbol.hidePins) { [weak self] in

                    self?.toggleCollapsed()
                }, at: 0)
                return folding
            }
            return header
        case .folder, .tabGroup:
            let row = FolderRowView()
            bind(row, to: item)
            return row
        case .separator:
            let separator = SeparatorRowView()
            separator.clearButton.onClick = { [weak self, weak separator] event in
                // One step per deliberate click: the second click of a double-click is ignored, and each step re-arms.
                // VoiceOver's press can come with an event that isn't a click, which has no click count to ask for.
                let isRepeat = event.type == .leftMouseUp && event.clickCount > 1
                guard separator?.clearIsArmed == true, !isRepeat else { return }
                separator?.rearmClear()
                self?.previewClear(false)
                self?.delegate?.listClearTabs()
                // Still hovered: once the closed rows go, preview the next press.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self, weak separator] in
                    guard let separator, separator.isPreviewingClear, separator.window != nil else { return }
                    self?.previewClear(true)
                }
            }
            separator.onPreview = { [weak self] on in self?.previewClear(on) }
            separator.showsClear = showsClear
            return separator
        case .placeholder:
            // The room the carried row will land in: empty, the row's own size.
            return NSView()
        case .newTab:
            let row = NewTabRowView()
            row.onClick = { [weak self] _ in self?.delegate?.listNewTab() }
            return row
        case .tab:
            let row = TabRowView()
            bind(row, to: item)
            return row
        case .bookmark:
            let row = TabRowView()
            row.isBookmark = true
            bind(row, to: item)
            return row
        }
    }

    /// What a row does for `item` when clicked, renamed, closed or dragged: set as it's made, and again when it's used
    /// for another.
    private func bind(_ view: NSView, to item: SidebarItem) {
        switch item {
        case .folder(let id):
            guard let row = view as? FolderRowView else { return }
            row.onClick = { [weak self, weak row] event in
                guard let self, let open = Library.shared.folder(id)?.isOpen else { return }
                // ⌘-click and ⇧-click pick the folder with the other rows; a plain click opens or shuts it.
                if self.mark(item, with: event) { return }
                self.delegate?.listFolderClicked(id, byMouse: row?.currentPress != nil)
                // In a folded section, it unfolds the section.
                if let space = self.shownSpaceID, Self.isCollapsed(space) { self.toggleCollapsed(); return }
                self.delegate?.listSetFolderOpen(id, !open)
            }
            row.onRename = { [weak self] name in self?.delegate?.listRenameFolder(id, to: name) }
            row.hoverChanged = { [weak self, weak row] hovering in
                guard let self, let row, !(self.iconOnly && !self.showsTitles && row.superview === self) else { return }
                self.delegate?.listHoverFolder(hovering && !row.isOpen && self.drag == nil ? id : nil, row: row)
            }
            // Through the same menu path as a tab or pinned page, so a right-click on a picked folder opens the
            // picked rows' menu.
            row.onRightClick = { [weak self] _ in self?.menu(for: item) }
            row.onDragStart = { [weak self, weak row] event in
                guard let self, let row else { return false }
                return self.beginDrag(item, view: row, event: event)
            }
            row.dragsByTouch = true
            row.touchLiftsWith = { [weak self] in self?.pickedRows(besides: item) ?? [] }
        case .tabGroup(let id):
            // Same as a folder: ⌘-click and ⇧-click pick the group with the other rows; a plain click opens or shuts it.
            guard let row = view as? FolderRowView else { return }
            row.onClick = { [weak self] event in
                guard let self else { return }
                if self.mark(item, with: event) { return }
                guard let open = self.manager?.group(id)?.isOpen else { return }
                self.delegate?.listSetGroupOpen(id, !open)
            }
            row.onRename = { [weak self] name in self?.delegate?.listRenameGroup(id, to: name) }
            row.onRightClick = { [weak self] _ in
                self?.clearMarks()
                return self?.delegate?.listMenu(for: item)
            }
            row.onDragStart = { [weak self, weak row] event in
                guard let self, let row else { return false }
                return self.beginDrag(item, view: row, event: event)
            }
            row.dragsByTouch = true
            row.touchLiftsWith = { [weak self] in self?.pickedRows(besides: item) ?? [] }
        case .tab(let id):
            guard let row = view as? TabRowView else { return }
            row.onClick = { [weak self, weak row] event in
                guard let self, let row, let tab = row.tab else { return }
                // ⇧-click a part of the row of the pages on screen: that pane zooms over the rest, or goes back (#160).
                // Anywhere else ⇧ picks rows, as always.
                if self.zoomsPart(of: row, with: event) { return }
                if self.mark(item, with: event) { return }
                // A split row: each half selects its own page, and each part of a tile group's.
                self.delegate?.listSelect(row.page(at: row.convert(event.locationInWindow, from: nil)) ?? tab)
                _ = id
            }
            // In a row of several pages, the part double-clicked is the page renamed.
            row.onDoubleClick = { [weak row] in row?.beginRename(at: Self.pointer(in: row)) }
            row.onRename = { [weak self, weak row] name in
                if let page = row?.renamingPage { self?.delegate?.listRenameTab(page, to: name.isEmpty ? nil : name) }
            }
            // A split row's × closes the page of the part it's on, as a middle-click there does; the rest stay open (#404).
            row.onClose = { [weak self, weak row] in
                guard let page = row?.closingPage else { return }
                self?.delegate?.listClose(page)
            }
            row.onMiddleClick = { [weak self, weak row] in
                guard let row, let page = Self.pointer(in: row).flatMap(row.partPage(at:)) ?? row.tab else { return }
                self?.delegate?.listClose(page)
            }
            row.onToggleNested = { [weak self, weak row] in
                guard let tab = row?.tab else { return }
                self?.delegate?.listSetNestedTabsCollapsed(tab, !tab.isCollapsed)
            }
            row.onRightClick = { [weak self, weak row] event in self?.menu(for: item, row: row, event: event) }
            row.onDragStart = { [weak self, weak row] event in
                guard let self, let row else { return false }
                return self.dragPart(of: item, row: row, event: event) || self.beginDrag(item, view: row, event: event)
            }
            row.dragsByTouch = true
            row.touchLiftsWith = { [weak self] in self?.pickedRows(besides: item) ?? [] }
            observeHover(row, item)
        case .bookmark(let id):
            guard let row = view as? TabRowView else { return }
            // In a pinned split's or group's row, the part double-clicked is the page renamed.
            row.onDoubleClick = { [weak self, weak row] in
                guard let row else { return }
                let point = Self.pointer(in: row)
                // A private window never renames your pins, and a live folder's page is named by its feed; a tab split
                // beside either still takes a name.
                if self?.manager?.isPrivate == true || Library.shared.isLivePage(id),
                   !(point.flatMap(row.page(at:)).map { $0.bookmarkID == nil } ?? false) { return }
                row.beginRename(at: point)
            }
            row.onRename = { [weak self, weak row] name in
                if let pin = row?.renamingBookmarkID {
                    if !name.isEmpty { self?.delegate?.listRenameBookmark(pin, to: name) }
                } else if let page = row?.renamingPage {
                    // The tab split beside the pinned page, riding in its row, keeps a name of its own.
                    self?.delegate?.listRenameTab(page, to: name.isEmpty ? nil : name)
                }
            }
            row.onClick = { [weak self, weak row] event in
                guard let self, let row else { return }
                if self.zoomsPart(of: row, with: event) { return }
                if self.mark(item, with: event) { return }
                // A pinned split's or group's row: each part opens its own page, and all open side by side.
                var opening = id
                let part = row.half(at: row.convert(event.locationInWindow, from: nil))
                if part > 0 {
                    if let pinned = Library.shared.pinnedSplit(containing: id), pinned.ids.indices.contains(part) {
                        opening = pinned.ids[part]
                    } else if part == 1, let partner = row.partner, partner.bookmarkID == nil {
                        // The tab split beside it, riding in this row.
                        self.delegate?.listSelect(partner)
                        return
                    }
                }
                if let bookmark = Library.shared.bookmark(opening) { self.delegate?.listOpenBookmark(bookmark) }
            }
            // Away from its page, the button says "Back to Pinned Page", and does that. Otherwise the × unloads the page,
            // in a split the part's alone, as a middle-click there does. The second click of a double-click on it lands on
            // the × it has become, and leaves the page loaded.
            var wentBack: (pin: UUID, at: TimeInterval)?
            row.onClose = { [weak self, weak row] in
                guard let self, let row, let page = row.closingPage else { return }
                if let wentBack, wentBack.pin == page.bookmarkID,
                   ProcessInfo.processInfo.systemUptime - wentBack.at < NSEvent.doubleClickInterval { return }
                guard row.closingAway, let pin = page.bookmarkID else { self.delegate?.listClose(page); return }
                self.manager?.resetBookmarkTab(pin)
                // Counted from here: the second click waits for however long that took.
                wentBack = (pin, ProcessInfo.processInfo.systemUptime)
            }
            // Away from its pinned page or back on it, in front or not, the row shows it: a turn later, as a page that has
            // just loaded notes where it landed.
            row.onPageChange = { [weak self, weak row] in
                DispatchQueue.main.async { [weak self, weak row] in
                    guard let self, let row, self.rows[item] === row else { return }
                    let away = ([row.tab] + row.parts.map(\.page)).map { self.isAway($0) }
                    if away != row.awayParts { self.configure(row, for: item) }
                }
            }
            row.onMiddleClick = { [weak self, weak row] in
                guard let row, let page = row.isSplit ? Self.pointer(in: row).flatMap(row.partPage(at:)) : row.tab else { return }
                self?.delegate?.listClose(page)
            }
            row.onRightClick = { [weak self, weak row] event in self?.menu(for: item, row: row, event: event) }
            row.onDragStart = { [weak self, weak row] event in
                guard let self, let row else { return false }
                return self.dragPart(of: item, row: row, event: event) || self.beginDrag(item, view: row, event: event)
            }
            row.dragsByTouch = true
            row.touchLiftsWith = { [weak self] in self?.pickedRows(besides: item) ?? [] }
            observeHover(row, item)
        default:
            break
        }
    }

    private func configure(_ view: NSView, for item: SidebarItem) {
        guard let manager else { return }
        defer { (view as? TabRowView)?.refreshWash() }
        let selected = manager.selectedTab(in: shownSpaceID ?? manager.currentSpaceID)
        switch item {
        case .header:
            let spaceID = shownSpaceID ?? manager.currentSpaceID
            let spaceName = Library.shared.space(spaceID)?.name ?? ""
            let showsPins = SidebarView.showsSavedPages(isPrivate: manager.isPrivate)
            (view as? SpaceHeaderView)?.canCollapse = showsPins && !Library.shared.bookmarks(in: spaceID).isEmpty
            (view as? SpaceHeaderView)?.isCollapsed = showsPins && Self.isCollapsed(spaceID)
            (view as? SpaceHeaderView)?.name = privateLabel ? String(localized: "Private", comment: "The heading at the top of a private window's sidebar, where a space's name would be.") : spaceName
            (view as? SpaceHeaderView)?.refreshInk()
            (view as? SpaceHeaderView)?.icon = privateLabel ? nil : Library.shared.space(spaceID)?.icon
            // Which profile, only while the spaces are on more than one; a private window is on none.
            (view as? SpaceHeaderView)?.profileName = privateLabel ? nil : Library.shared.shownProfileName(ofSpace: spaceID, spaceName: spaceName)
            view.needsLayout = true

        case .separator:
            // For the space this list shows: the neighbor sliding in during a swipe has its own tabs.
            let space = shownSpaceID ?? manager.currentSpaceID
            let (closing, kind) = manager.tabsToClear(in: space)
            // Clear is there whenever it has something to close, and its tooltip says what.
            (view as? SeparatorRowView)?.hasTabs = !closing.isEmpty
            (view as? SeparatorRowView)?.refreshInk()
            (view as? SeparatorRowView)?.clearButton.step = ClearTabsButton.step(kind: kind, closing: Set(closing.map(\.id)), current: manager.selectedTab(in: space)?.id,
                                                                                listed: Set(manager.tabs(in: space).map(\.id)), groups: manager.splits.map(\.ids))
            // What Clear would close changed under the pointer (new tab, playback): update the rows.
            if clearPreview != nil, Set(closing.map(\.id)) != clearPreview { previewClear(true) }

        case .tab(let id):
            guard let row = view as? TabRowView, let tab = manager.tab(with: id) else { return }
            row.pinnedBookmarkID = nil
            row.configure(tab: tab)
            // Both halves of a split show as open, and every page of a tile group.
            let partners = manager.rowMates(of: tab)
            configureGroup(row, own: tab, parts: partners.map { TabRowView.Part(page: $0) },
                           partnerLeads: partners.count == 1 && manager.split(for: tab)?.left == partners.first?.id, selected: selected)
            // A split's age for Clear is its newest page's.
            row.freshness = SiteTint.freshness(lastActivated: ([tab] + partners).map(\.lastActivated).max() ?? tab.lastActivated)
            row.isMarked = markedSet.contains(item)
            showClearPreview(row)
            // A tab with tabs nested under it carries the folder's chevron, to fold them away.
            row.nestedTabs = manager.hasNestedTabs(tab) ? (tab.isCollapsed ? .collapsed : .expanded) : nil
            row.setAccessibilityDisclosureLevel(tabLevels[id] ?? 0)
        case .folder(let id):
            guard let row = view as? FolderRowView, let folder = Library.shared.folder(id) else { return }
            let count = folderPageCounts[id] ?? Library.shared.allBookmarkIDs(inFolder: id).count
            let folded = shownSpaceID.map(Self.isCollapsed) ?? false
            let siteIcon = folder.icon == nil ? folder.live.flatMap { LiveFolderSheet.siteIcon(for: $0.source) } : nil
            row.configure(name: folder.name, open: folder.isOpen && !folded, count: count, icon: folder.icon,
                          live: folder.live != nil, siteIcon: siteIcon, unread: folder.live == nil ? 0 : LiveFolders.shared.unreadCount(id),
                          updating: folder.live != nil && LiveFolders.shared.isRefreshing(id))
            // A folder picked with the other rows draws the same mark as a picked tab or page.
            row.isMarked = markedSet.contains(item)
            row.setAccessibilityDisclosureLevel(rowDepth[item] ?? 0)
        case .tabGroup(let id):
            guard let row = view as? FolderRowView, let group = manager.group(id) else { return }
            row.configure(name: group.name, open: group.isOpen, count: groupTabCounts[id] ?? 0, tabGroup: true)
            // A group picked with the other rows draws the same mark as a picked folder, tab or page.
            row.isMarked = markedSet.contains(item)
            row.isDropTarget = drag?.groupTarget == id
            row.setAccessibilityDisclosureLevel(0)
        case .bookmark(let id):
            guard let row = view as? TabRowView, let bookmark = Library.shared.bookmark(id) else { return }
            let tab = manager.bookmarkTab(for: id)
            row.pinnedBookmarkID = id
            row.bookmarkIcon = bookmark.displayIcon
            // Moved on from its pinned page: the row shows where it is now, and its button goes back.
            let away = isAway(tab)
            row.isAway = away
            row.fixedTitle = away ? nil : bookmark.title
            row.pinName = away ? bookmark.title : nil
            row.configure(tab: tab)
            // A pinned split or group shows all its pages, open or not, the way a split among tabs does.
            let riders = Library.shared.pinnedSplit(containing: id).flatMap { $0.left == id ? $0.riders.compactMap(Library.shared.bookmark) : nil } ?? []
            // Split beside a tab, it carries that tab too: the page shows once, in its own place.
            let beside = riders.isEmpty ? tab.flatMap(manager.partner(of:)) : nil
            let parts = riders.map {
                TabRowView.Part(page: manager.bookmarkTab(for: $0.id), name: $0.title, icon: $0.displayIcon, bookmarkID: $0.id,
                                isAway: isAway(manager.bookmarkTab(for: $0.id)))
            }
                + [beside].compactMap { $0.map { TabRowView.Part(page: $0, bookmarkID: $0.bookmarkID, isAway: isAway($0)) } }
            configureGroup(row, own: tab, parts: parts,
                           partnerLeads: beside != nil && tab.flatMap(manager.split(for:))?.left == beside?.id, selected: selected)
            row.setAccessibilityDisclosureLevel(rowDepth[item] ?? 0)
            row.isMarked = markedSet.contains(item)
            row.isUnread = !manager.isPrivate && LiveFolders.shared.isUnread(bookmark: id)
        default:
            break
        }
        dressStack(view)
    }

    /// Whether a page has moved on from its pinned one. One still loading goes where its site sends it, and hasn't yet.
    private func isAway(_ page: Tab?) -> Bool {
        guard let page, !page.isLanding, let pin = page.bookmarkID else { return false }
        return manager?.isAway(pin) == true
    }

    /// What a split's or tile group's row shows besides its own page, the same in the tab list and among the pinned
    /// pages: its other parts, which one leads, which is lit as the page you're in, and the one zoomed over the rest.
    private func configureGroup(_ row: TabRowView, own: Tab?, parts: [TabRowView.Part], partnerLeads: Bool, selected: Tab?) {
        row.configure(parts: parts)
        row.partnerLeads = partnerLeads
        let pages = [own] + parts.map(\.page)
        let focused = selected.flatMap { selected in pages.firstIndex { $0 != nil && $0 === selected } }
        row.isSelected = focused != nil
        row.focusedHalf = focused ?? 0
        // The pane zoomed over the rest: its part of the row is lit (#160).
        row.zoomedPart = zoomedTabID.flatMap { zoomed in pages.firstIndex { $0?.id == zoomed } }
    }

    /// ⇧-click a part of the row of the pages on screen: that pane zooms over the rest, or goes back (#160). Anywhere
    /// else ⇧ picks rows, as always.
    private func zoomsPart(of row: TabRowView, with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.shift, .command, .option, .control]) == .shift, row.pages.count > 1,
              let selected = manager?.selectedTab, row.pages.contains(where: { $0 === selected }),
              let page = row.partPage(at: row.convert(event.locationInWindow, from: nil)) else { return false }
        delegate?.listZoomPane(page)
        return true
    }

    // MARK: Picking several

    /// The row the last ⌘-click picked, where a ⇧-click's run starts, as in Finder.
    private var markAnchor: SidebarItem?

    /// ⌘-click adds or takes away one row, ⇧-click picks everything from the last ⌘-clicked row (or the tab you're
    /// on) to here. A plain click lets go of them all. Returns true when the click was a pick, not an open.
    private func mark(_ item: SidebarItem, with event: NSEvent?) -> Bool {
        let flags = event?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
        guard flags.contains(.command) || flags.contains(.shift) else {
            if !marked.isEmpty { clearMarks() }
            clearPickedCards?()
            return false
        }
        let places = itemPlaces
        let pickable = items.filter(\.isPickable)
        // A command-click picks the clicked row, not the row you are on. Shift uses the anchor, or the row you are on
        // when no pick has started, to extend its range.
        let anchor = markAnchor.flatMap { marked.contains($0) ? $0 : nil } ?? marked.last ?? currentItem
        if flags.contains(.shift), let anchor, let a = pickable.firstIndex(of: anchor), let b = pickable.firstIndex(of: item) {
            let before = marked
            let next = Self.markedRows(marked, clicking: item, anchor: anchor, extending: true, all: items,
                                       folders: foldersOnShow, places: places, markedSet: markedSet, groups: groupsOnShow,
                                       nested: nestedOnShow)
            let nextSet = Set(next)
            var order = pickOrder.filter { nextSet.contains($0) }
            let added = next.filter { !before.contains($0) }
            let orderedAdded = added.sorted { lhs, rhs in
                let left = places[lhs] ?? 0, right = places[rhs] ?? 0
                return b < a ? left > right : left < right
            }
            order.append(contentsOf: orderedAdded)
            pickOrder = PickedRows.normalized(order, folders: foldersOnShow, groups: groupsOnShow)
            marked = next
            markAnchor = anchor
        } else {
            if let i = marked.firstIndex(of: item) {
                marked.remove(at: i)
                pickOrder.removeAll { $0 == item }
            } else {
                marked.append(item)
                pickOrder.append(item)
                if case .tab(let id) = item, let children = nestedOnShow[id] {
                    let alreadyPicked = Set(marked)
                    for case .tab(let child) in items where children.contains(child) && !alreadyPicked.contains(.tab(child)) {
                        marked.append(.tab(child))
                        pickOrder.append(.tab(child))
                    }
                }
                markAnchor = item
            }
            marked.sort { (places[$0] ?? 0) < (places[$1] ?? 0) }
            marked = PickedRows.normalized(marked, folders: foldersOnShow, groups: groupsOnShow)
            pickOrder = PickedRows.normalized(pickOrder, folders: foldersOnShow, groups: groupsOnShow)
        }
        takeFocus()
        refreshRows()
        return true
    }

    /// The selection after one ⌘-click or ⇧-click. ⇧ extends from the anchor through the pickable rows, folders
    /// and groups included; ⌘ adds or takes away one row. Rows a picked folder or group carries leave the selection:
    /// the row moves them with it, once. The rows stay in the order the list draws them; the list keeps their pick
    /// order separately for landing.
    nonisolated static func markedRows(_ marked: [SidebarItem], clicking item: SidebarItem, anchor: SidebarItem?,
                                       extending: Bool, all: [SidebarItem], folders: [BookmarkFolder],
                                       places: [SidebarItem: Int]? = nil,
                                       markedSet: Set<SidebarItem>? = nil,
                                       groups: [UUID: Set<UUID>] = [:],
                                       nested: [UUID: Set<UUID>] = [:]) -> [SidebarItem] {
        let places = places ?? Dictionary(all.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let seen = markedSet ?? Set(marked)
        let pickable = all.filter(\.isPickable)
        var picked = marked
        // No row was picked before this one, so the anchor is the first click: it joins the selection now.
        if picked.isEmpty, let anchor, anchor != item, places[anchor] != nil { picked.append(anchor) }
        if extending, let anchor, places[anchor] != nil,
           let a = pickable.firstIndex(of: anchor), let b = pickable.firstIndex(of: item) {
            var added = seen.union(picked)
            for row in pickable[min(a, b)...max(a, b)] where added.insert(row).inserted {
                picked.append(row)
            }
        } else if let i = picked.firstIndex(of: item) {
            picked.remove(at: i)
        } else if places[item] != nil {
            picked.append(item)
            // A tab picked with ⌘ takes the tabs under it that show, so a run can be picked whole from its top;
            // picking one of them again takes only that one away. ⇧ keeps to the range it always did.
            if case .tab(let id) = item {
                for child in nested[id] ?? [] where !picked.contains(.tab(child)) { picked.append(.tab(child)) }
            }
        }
        picked.sort { (places[$0] ?? 0) < (places[$1] ?? 0) }
        return PickedRows.normalized(picked, folders: folders, groups: groups)
    }

    /// The rows these pages, pinned pages and tab groups show as now, picked; the ones not in the list are left out.
    /// After a change to the picked rows, so the next one applies to the same set without picking them again.
    func mark(pages: [Tab] = [], pins: [UUID] = [], folders: [UUID] = [], groups: [UUID] = []) {
        let rows = pages.compactMap(rowItem(for:)) + pins.map { SidebarItem.bookmark(Self.rowID($0)) }
            + folders.map(SidebarItem.folder) + groups.map(SidebarItem.tabGroup)
        let places = itemPlaces
        var picked: [SidebarItem] = []
        var seen: Set<SidebarItem> = []
        for item in rows where places[item] != nil && seen.insert(item).inserted { picked.append(item) }
        picked.sort { (places[$0] ?? 0) < (places[$1] ?? 0) }
        marked = PickedRows.normalized(picked, folders: foldersOnShow, groups: groupsOnShow)
        pickOrder = marked
        if !marked.isEmpty { takeFocus() }
        refreshRows()
    }

    /// Where each row is in the list, counted once for a whole pick: looking each one up walked the list again, which
    /// with every tab picked (⌘A) held up each reload.
    private var itemPlaces: [SidebarItem: Int] {
        Dictionary(items.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The row a tab shows in: its pinned page's, its own, or for the right half of a split, the pair's.
    private func rowItem(for tab: Tab) -> SidebarItem? {
        if let id = tab.bookmarkID { return .bookmark(Self.rowID(id)) }
        if items.contains(.tab(tab.id)) { return .tab(tab.id) }
        if let partner = manager?.partner(of: tab) { return partner.bookmarkID.map { .bookmark(Self.rowID($0)) } ?? .tab(partner.id) }
        // A page of a tile group rides in the row of the group's page that has one.
        return manager?.partners(of: tab).first { items.contains(.tab($0.id)) }.map { .tab($0.id) }
    }

    /// After the list changes, picked rows stay picked: one that became the other kind (a tab pinned, a pinned page
    /// unpinned) is picked in its new row. Rows that left the list (closed, moved to another space) let go.
    private func followMarks() {
        guard !marked.isEmpty else { return }
        let places = itemPlaces
        func mapped(_ rows: [SidebarItem]) -> [SidebarItem] {
            var result: [SidebarItem] = [], seen: Set<SidebarItem> = []
            for item in rows {
                let now = places[item] != nil ? item : markedTabs[item].flatMap { manager?.tab(with: $0) }.flatMap(rowItem(for:))
                if let now, places[now] != nil, seen.insert(now).inserted { result.append(now) }
            }
            return result
        }
        var picked = mapped(marked)
        picked.sort { (places[$0] ?? 0) < (places[$1] ?? 0) }
        let next = PickedRows.normalized(picked, folders: foldersOnShow, groups: groupsOnShow)
        let nextOrder = PickedRows.normalized(mapped(pickOrder), folders: foldersOnShow, groups: groupsOnShow)
        if next != marked || nextOrder != pickOrder {
            marked = next
            pickOrder = nextOrder
            refreshRows()
        }
    }

    // MARK: Keys for picked rows

    /// Picking rows or cards gives the list the keyboard, as selecting in Finder does: Esc lets go, ⌘⌫ deletes them,
    /// ⌘A picks the rest, ⌘W closes them all. Clicking into the page takes the keys back, and the picked set waits.
    override var acceptsFirstResponder: Bool { !marked.isEmpty || hasPickedCards }
    /// Where the keys were before picking started, to hand them back when it ends.
    private weak var focusBeforeMarking: NSResponder?

    /// Whether the keys act on the picked rows: there are some, and nothing else has taken the keyboard since.
    var marksHaveFocus: Bool { !marked.isEmpty && window?.firstResponder === self }

    private var hasPickedCards: Bool { !(pickedCards?() ?? []).isEmpty }

    private func takeFocus() {
        guard !marked.isEmpty || hasPickedCards, let window, window.firstResponder !== self else { return }
        focusBeforeMarking = window.firstResponder
        window.makeFirstResponder(self)
    }

    /// A card was picked: the list takes the keyboard, so ⌘⌫ acts on cards too and leaves a page or field alone once
    /// the keys move there.
    func takeFocusForPickedCards() {
        guard hasPickedCards else { return }
        takeFocus()
    }

    /// Cards let go: hand the keyboard back when no row is picked either.
    func cardPicksCleared() {
        guard marked.isEmpty, window?.firstResponder === self else { return }
        giveBackFocus()
    }

    private func giveBackFocus() {
        guard let window, window.firstResponder === self else { return }
        let back = focusBeforeMarking.flatMap { $0 as? NSView }.flatMap { $0.window === window ? $0 : nil }
        focusBeforeMarking = nil
        window.makeFirstResponder(back)
    }

    /// ⌫ or ⌦.
    nonisolated static func isDeleteKey(_ keyCode: UInt16) -> Bool { keyCode == 51 || keyCode == 117 }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.keyCode == 53, mods.isEmpty {
            onEscape?()
            clearMarks()
        } else if Self.isDeleteKey(event.keyCode), mods.isEmpty || mods == .command {
            // Only ⌘⌫ acts on a pick, rows and cards alike. Plain ⌫ belongs to the page, and once the keys moved to a
            // page or field, they are not the sidebar's.
            guard !event.isARepeat, mods == .command, window?.firstResponder === self else { return }
            (window as? BrowserWindow)?.holdsBackDeleteRepeats = true
            delegate?.listDelete(marked)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Select All (⌘A) with rows selected: every row in their section, or both sections. After a plain click with nothing
    /// selected: every tab (#302).
    override func selectAll(_ sender: Any?) {
        let all = Self.rowsToPick(all: items.filter(\.isPickable), marked: marked)
        guard all.count > 1 else { return }
        marked = PickedRows.normalized(all, folders: foldersOnShow, groups: groupsOnShow)
        pickOrder = marked
        takeFocus()
        refreshRows()
    }

    /// Rows ⌘A selects: tabs when none or only tabs are selected, pinned pages when only those are, else all. Tabs hidden in
    /// a collapsed group or folded tab aren't rows.
    nonisolated static func rowsToPick(all: [SidebarItem], marked: [SidebarItem]) -> [SidebarItem] {
        func inTabs(_ item: SidebarItem) -> Bool {
            switch item {
            case .tab, .tabGroup: true
            default: false
            }
        }
        let tabs = marked.isEmpty || marked.contains(where: inTabs)
        let pins = !marked.allSatisfy(inTabs)
        let picked = Set(marked)
        return all.filter { item in
            // Select visible tabs without taking a folded group's hidden tabs along.
            if case .tabGroup = item { return picked.contains(item) }
            return inTabs(item) ? tabs : pins
        }
    }

    #if DEBUG
    /// For the debug bridge: a ⌘-click (or ⇧-click) on the pickable row at this position.
    func debugMark(_ index: Int, shift: Bool) {
        let pickable = items.filter(\.isPickable)
        guard pickable.indices.contains(index) else { return }
        let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: shift ? .shift : .command, timestamp: 0,
                                       windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        _ = mark(pickable[index], with: event)
    }
    #endif

    /// The row of the tab you're on, if it's in this list.
    private var currentItem: SidebarItem? {
        guard let tab = manager?.selectedTab else { return nil }
        if let id = tab.bookmarkID.map(Self.rowID), items.contains(.bookmark(id)) { return .bookmark(id) }
        if items.contains(.tab(tab.id)) { return .tab(tab.id) }
        // A tab riding in the row of the pinned page it's split beside.
        if let id = manager?.partner(of: tab)?.bookmarkID.map(Self.rowID), items.contains(.bookmark(id)) { return .bookmark(id) }
        return nil
    }

    func clearMarks() {
        guard !marked.isEmpty else { return }
        marked = []
        pickOrder = []
        refreshRows()
    }

    private func menu(for item: SidebarItem, row: TabRowView? = nil, event: NSEvent? = nil) -> NSMenu? {
        if marked.count > 1, marked.contains(item) { return delegate?.listMenu(forMarked: marked) }
        clearMarks()
        // In a row of several pages, the part right-clicked: a pinned split's by its place, open or not.
        if let row, let event {
            let point = row.convert(event.locationInWindow, from: nil)
            if case .bookmark(let id) = item, let ids = Library.shared.pinnedSplit(containing: id)?.ids, ids.indices.contains(row.half(at: point)) {
                return delegate?.listMenu(for: .bookmark(ids[row.half(at: point)]))
            }
            if row.pages.count > 1 { return delegate?.listMenu(for: item, page: row.page(at: point)) }
        }
        return delegate?.listMenu(for: item)
    }

    /// Refreshes selection, fading and content without changing layout.
    func refreshRows() {
        libraryIconKeys = [:]
        for (item, view) in rows { configure(view, for: item) }
        slideCard()
    }

    // MARK: The sliding card

    /// The tab you're on's card, while it slides from the row it was on to the one you picked. At rest each row
    /// draws its own; this one only travels.
    private lazy var travelingCard: SelectionCardView = {
        let card = SelectionCardView()
        card.isHidden = true
        addSubview(card, positioned: .below, relativeTo: nil)
        return card
    }()
    /// The row that had the card at the last update, and the one waiting for it to land.
    private weak var cardRow: SidebarRowView?
    private weak var waitingRow: SidebarRowView?
    private var cardTrip = 0

    /// When the selection moves from one row to another with the pointer, the card slides there (`Motion.selection`,
    /// eased out) instead of one row going dark and another lighting up. From the keyboard, with Reduce Motion, or
    /// while anything is being carried, it simply lands.
    private func slideCard() {
        let lit = rows.values.compactMap { $0 as? SidebarRowView }.filter(\.isSelected)
        let now = lit.count == 1 ? lit[0] : nil
        let from = cardRow
        cardRow = now
        guard from !== now else { return }
        // A row that's still opening into place carries its own card in with it: a card sliding there ahead of
        // the row would show empty for a moment.
        guard let now, let from, from.superview === self, drag == nil, window != nil, now.layer?.mask == nil,
              !Tokens.Motion.isFromKey, !Tokens.Motion.reduceMotion, abs(from.frame.minY - now.frame.minY) < 600 else {
            // No slide this time: a card still traveling stops where it is, and the row it was going to shows its
            // own at once, so two cards never show together.
            cardTrip += 1
            travelingCard.layer?.removeAllAnimations()
            travelingCard.isHidden = true
            waitingRow?.holdsCardBack = false
            waitingRow = nil
            return
        }
        waitingRow?.holdsCardBack = false
        let card = travelingCard
        // From wherever the card is now: a slide interrupted by another click carries on from there.
        var start = from.frame
        if !card.isHidden, let shown = card.layer?.presentation() {
            start = card.frame.offsetBy(dx: shown.transform.m41, dy: shown.transform.m42)
        }
        // Rows made since the card was go in under everything, the card too: it's put back under them, or it would
        // slide over their titles.
        if subviews.first !== card { addSubview(card, positioned: .below, relativeTo: nil) }
        Tokens.Motion.withoutAnimation { card.frame = start }
        card.isHidden = false
        card.refresh()
        now.holdsCardBack = true
        waitingRow = now
        cardTrip += 1
        let trip = cardTrip
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.cardTrip == trip else { return }
                self.travelingCard.isHidden = true
                self.waitingRow?.holdsCardBack = false
                self.waitingRow = nil
            }
        }
        Tokens.Motion.glide(card, to: now.frame, duration: Tokens.Motion.selection, timing: Tokens.Motion.easeOut)
        CATransaction.commit()
    }

    /// Pinned pages show their icon as soon as one arrives, not only after a relaunch: only the rows showing that
    /// site redraw, not every row in every window.
    private lazy var iconToken: SignalToken = FaviconStore.shared.updated.observe { [weak self] key in
        guard let self, self.window != nil else { return }
        for (item, view) in self.rows where self.iconKeys(for: item).contains(key) { self.configure(view, for: item) }
    }

    /// The sites a row's icons come from: its page, and in a split its partner's.
    private func iconKeys(for item: SidebarItem) -> Set<String> {
        let store = FaviconStore.shared
        var urls: [URL?] = []
        switch item {
        case .tab(let id):
            let tab = manager?.tab(with: id)
            urls = [tab?.url] + (tab.flatMap { manager?.rowMates(of: $0) } ?? []).map(\.url)
        case .bookmark(let id):
            let tab = manager?.bookmarkTab(for: id)
            urls = [tab?.url, tab.flatMap { manager?.partner(of: $0) }?.url]
        default:
            break
        }
        return libraryIconKeys(for: item).union(urls.compactMap { store.iconKey(for: $0) })
    }

    /// The sites of a row's saved pages, kept until the rows are next set up: finding them searches the whole Library,
    /// which every row did for every icon that arrived. Open pages' sites are asked each time, as they move on.
    private var libraryIconKeys: [SidebarItem: Set<String>] = [:]
    private func libraryIconKeys(for item: SidebarItem) -> Set<String> {
        if let keys = libraryIconKeys[item] { return keys }
        var urls: [URL?] = []
        switch item {
        case .bookmark(let id):
            urls = [Library.shared.bookmark(id)?.url]
            if let pair = Library.shared.pinnedSplit(containing: id) {
                urls += pair.ids.map { Library.shared.bookmark($0)?.url }
            }
        case .folder(let id):
            urls = [Library.shared.folder(id)?.live?.source.iconSite]
        default:
            break
        }
        let keys = Set(urls.compactMap { FaviconStore.shared.iconKey(for: $0) })
        libraryIconKeys[item] = keys
        return keys
    }

    override func viewDidMoveToWindow() {
        _ = nameStyleObserver
        _ = optionsObserver
        _ = sizeObserver
        super.viewDidMoveToWindow()
        _ = iconToken
        prefetchVisibleIcons()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        prefetchVisibleIcons()
    }

    var headerView: NSView? { rows[.header] }

    #if DEBUG
    /// The rows the list holds, top to bottom, laid out or not.
    var debugItems: [SidebarItem] { items }
    /// The picked rows in the order the user picked them, which moves use as their landing order.
    var debugPickOrder: [SidebarItem] { pickOrder }
    func debugFrame(of item: SidebarItem) -> NSRect? { shownFrames[item] }
    /// How many times the whole list was rebuilt.
    private(set) var debugReloads = 0
    /// Rows that have a view now.
    var debugRowViews: Int { rows.count }
    /// Row views drawn in the list that no row owns and that aren't folding away.
    var debugStrayRows: [SidebarRowView] {
        let owned = Set(rows.values.map(ObjectIdentifier.init))
        return subviews.compactMap { $0 as? SidebarRowView }.filter { !$0.isHidden && !$0.isLeaving && !owned.contains(ObjectIdentifier($0)) }
    }

    /// Folds or opens the pinned section, as its header does.
    func debugToggleFold() { toggleCollapsed() }

    /// Where the drop line is, while it shows.
    var debugInsertionLine: NSRect? { insertionLine.superview === self && !insertionLine.isHidden ? insertionLine.frame : nil }

    /// The carried card on screen, for checking where the line sits against it.
    var debugCarriedCardFrame: NSRect? { drag?.copy.visibleCardFrame }
    /// The count over the carried card; nil for a single row.
    var debugCarriedBadgeText: String? { drag?.copy.debugStackBadgeText }

    /// How far the carried card leads the pointer.
    var debugLead: CGFloat? { drag?.copy.debugLead }

    /// Every row as it's laid out: a name a test can find it by, and where it is in the window.
    func debugRows() -> [(String, NSRect)] {
        guard let manager else { return [] }
        return rows.compactMap { item, view in
            guard view.superview === self || item == .header, !view.isHidden, let window else { return nil }
            let name: String
            switch item {
            case .tab(let id): name = "tab:" + (manager.tab(with: id).map { tab in manager.panes(of: tab) }?.map(\.displayTitle).joined(separator: "|") ?? "")
            case .bookmark(let id):
                let ids = Library.shared.pinnedSplit(containing: id).map(\.ids) ?? [id]
                var titles: [String] = ids.compactMap { Library.shared.bookmark($0)?.title }
                if let beside = manager.bookmarkTab(for: id).flatMap(manager.partner(of:)), beside.bookmarkID == nil { titles.append(beside.displayTitle) }
                name = "pin:" + titles.joined(separator: "|")
            case .folder(let id): name = "folder:" + (Library.shared.folder(id)?.name ?? "")
            case .tabGroup(let id): name = "group:" + (manager.group(id)?.name ?? "")
            case .newTab: name = "newtab"
            case .header: name = "header"
            case .separator: name = "separator"
            default: return nil
            }
            return (name, view.convert(view.bounds, to: nil).offsetBy(dx: 0, dy: 0).flippedIn(window))
        }
    }
    #endif
    func folderRow(_ id: UUID) -> NSView? { madeRow(.folder(id)) }
    func groupRow(_ id: UUID) -> NSView? { madeRow(.tabGroup(id)) }
    /// A tab's or pinned page's row, scrolled into sight, for something to open beside it.
    func tabRow(_ id: UUID) -> NSView? {
        if let row = shownRow(.tab(id)) { return row }
        // A page of a split or tile group: the group's row.
        guard let item = rows.first(where: { ($0.value as? TabRowView)?.pages.contains { $0.id == id } == true })?.key else { return nil }
        return shownRow(item)
    }
    /// A pinned page's row, a pinned split's for any of its pages, or its tile.
    func bookmarkRow(_ id: UUID) -> NSView? { shownRow(.bookmark(Self.rowID(id))) ?? pinnedTile?(id) }
    /// Where a tab's own row sits in the list as last laid out, whether it has a view or not; nil inside a closed folder.
    func layoutFrame(ofTab id: UUID) -> NSRect? { shownFrames[.tab(id)] }

    /// A row scrolled into sight, to type in.
    private func shownRow(_ item: SidebarItem) -> NSView? {
        guard let frame = shownFrames[item] else { return nil }
        scrollToVisible(frame)
        return madeRow(item)
    }

    /// Starts renaming a pinned page right in its row: in a pinned split's or group's row, in its own part.
    func beginRenaming(bookmark id: UUID) -> Bool {
        guard let row = renameRow(.bookmark(Self.rowID(id))) as? TabRowView else { return false }
        row.beginRename(part: Library.shared.pinnedSplit(containing: id)?.ids.firstIndex(of: id))
        return true
    }

    /// A tab's row turns into a field for its name, as a double-click does.
    func beginRenaming(tab id: UUID) {
        if rows[.tab(id)] != nil || shownFrames[.tab(id)] != nil, let row = renameRow(.tab(id)) as? TabRowView { row.beginRename(); return }
        // A page of a split or tile group: its part of the group's row.
        guard let (item, _) = rows.first(where: { ($0.value as? TabRowView)?.pages.contains { $0.id == id } == true }),
              let row = renameRow(item) as? TabRowView else { return }
        row.beginRename(page: row.pages.first { $0.id == id })
    }

    /// Where the pointer is in a row, for what the event in hand did there.
    private static func pointer(in row: NSView?) -> NSPoint? {
        guard let row, let event = NSApp.currentEvent, event.window === row.window else { return nil }
        return row.convert(event.locationInWindow, from: nil)
    }


    /// The space name stays at the top while scrolling, as in Arc. Rows pass under it clipped at its bottom edge, with no
    /// solid backdrop (flat color over the sidebar's grain looked like a smudge): when scrolled, the name sits in the
    /// scroll view and the list is masked above its bottom edge. At the top it's the first row again, and it follows the
    /// rows when pulled past the top.
    func pinHeader() {
        guard let header = rows[.header], let scroll = enclosingScrollView, let slot = shownFrames[.header] else {
            layer?.mask = nil
            return
        }
        let top = scroll.contentView.bounds.minY
        let height = slot.height
        Tokens.Motion.withoutAnimation {
            header.layer?.backgroundColor = nil
            if Self.pinnedHeaderOffset(scrolled: top) > 0 {
                if header.superview !== scroll { scroll.addSubview(header, positioned: .above, relativeTo: scroll.contentView) }
                header.frame = convert(NSRect(x: slot.minX, y: top, width: bounds.width - slot.minX, height: height), to: scroll)
                clipRows(above: top + height)
            } else {
                if header.superview !== self { addSubview(header) }
                header.frame = NSRect(x: slot.minX, y: slot.minY, width: bounds.width - slot.minX, height: height)
                layer?.mask = nil
            }
        }
    }

    /// Offset of the space name below its own place when scrolled `scrolled` points: the scroll distance, so it stays at
    /// the top; zero at or past the top.
    nonisolated static func pinnedHeaderOffset(scrolled: CGFloat) -> CGFloat { scrolled > 0.5 ? scrolled : 0 }

    /// Space name height, for the hairline under it while scrolled.
    var headerHeight: CGFloat { shownFrames[.header]?.height ?? SpaceHeaderView.rowHeight }

    /// Masks everything above `y` (list coordinates) under the pinned name.
    private let rowClip = CALayer()
    private func clipRows(above y: CGFloat) {
        // Own layer to mask, not the one AppKit shares with the scroll view.
        if !wantsLayer { wantsLayer = true }
        guard let layer else { return }
        rowClip.backgroundColor = NSColor.black.cgColor
        let height = max(0, bounds.height - y)
        // The list is flipped and so is its layer: the mask runs from the top.
        rowClip.frame = isFlipped || layer.isGeometryFlipped ? CGRect(x: 0, y: y, width: bounds.width, height: height)
            : CGRect(x: 0, y: 0, width: bounds.width, height: height)
        if layer.mask !== rowClip { layer.mask = rowClip }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        pinHeader()
    }

    // MARK: Folding bookmarks

    private static let collapsedKey = "CollapsedBookmarkSpaces"

    #if DEBUG
    /// Folded sections kept in memory instead of the defaults, for tests and the debug bridge.
    static var debugCollapsed: Set<String>?
    #endif

    private static var collapsedSpaces: Set<String> {
        get {
            #if DEBUG
            if let debugCollapsed { return debugCollapsed }
            #endif
            return Set(UserDefaults.standard.stringArray(forKey: collapsedKey) ?? [])
        }
        set {
            #if DEBUG
            if debugCollapsed != nil { debugCollapsed = newValue; return }
            #endif
            UserDefaults.standard.set(Array(newValue), forKey: collapsedKey)
        }
    }

    static func isCollapsed(_ spaceID: UUID) -> Bool { collapsedSpaces.contains(spaceID.uuidString) }

    /// Opens or folds a space's pinned section (opened again for a new folder, so it shows).
    static func setCollapsed(_ spaceID: UUID, _ collapsed: Bool) {
        if collapsed { collapsedSpaces.insert(spaceID.uuidString) } else { collapsedSpaces.remove(spaceID.uuidString) }
    }

    /// The pinned section folded or opened from its header.
    var onFold: (() -> Void)?

    /// Whether the space has pinned tabs to fold away, and whether they are; nil with none.
    var pinsFolded: Bool? {
        guard let manager, SidebarView.showsSavedPages(isPrivate: manager.isPrivate), !Library.shared.bookmarks(in: manager.currentSpaceID).isEmpty else { return nil }
        return Self.isCollapsed(manager.currentSpaceID)
    }

    /// Folds the pinned tabs away or shows them, from the space's name or, without it, the sidebar's own menu.
    func toggleCollapsed() {
        guard let manager, SidebarView.showsSavedPages(isPrivate: manager.isPrivate),
              !Library.shared.bookmarks(in: manager.currentSpaceID).isEmpty else { return }
        Self.setCollapsed(manager.currentSpaceID, !Self.isCollapsed(manager.currentSpaceID))
        forgetHeldPins()
        reload(animated: true)
        onFold?()
    }

    /// A pinned page's tile, while pinned pages show as tiles (#539).
    var pinnedTile: ((UUID) -> NSView?)?

    /// The row showing a tab: its own, its pinned page's, or for the right half of a split, the row of the pair.
    func row(for tab: Tab) -> NSView? {
        if let bookmarkID = tab.bookmarkID { return madeRow(.bookmark(Self.rowID(bookmarkID))) ?? pinnedTile?(bookmarkID) }
        if let row = madeRow(.tab(tab.id)) { return row }
        if let partner = manager?.partner(of: tab) {
            return partner.bookmarkID.map { madeRow(.bookmark(Self.rowID($0))) } ?? madeRow(.tab(partner.id))
        }
        // A page of a tile group: the group's row.
        return manager?.partners(of: tab).lazy.compactMap { self.madeRow(.tab($0.id)) }.first
    }

    /// The row showing a pinned page (a pinned split's row for either of its pages).
    func row(forBookmark id: UUID) -> NSView? { madeRow(.bookmark(Self.rowID(id))) ?? pinnedTile?(id) }

    /// The folder's row, if visible.
    func row(forFolder id: UUID) -> NSView? { madeRow(.folder(id)) }

    /// The New Tab row; nil while the list doesn't show it.
    var newTabRow: NSView? { madeRow(.newTab) }

    private func observeHover(_ row: TabRowView, _ item: SidebarItem) {
        row.hoverChanged = { [weak self, weak row] hovering in
            guard let self, let row, self.drag == nil else { return }
            // A tile in the folded column has no card of its own: widened, its row has (#1010).
            if self.iconOnly, !self.showsTitles, row.superview === self { return }
            if hovering {
                if EdgeSidebar.shared.isPanel(row.window) {
                    // The edge panel previews the part under the pointer, including an unloaded pinned page.
                    guard let window = row.window else { return }
                    let point = row.convert(window.mouseLocationOutsideOfEventStream, from: nil)
                    let subject = row.bounds.contains(point) ? row.hoverSubject(at: point) : (tab: row.tab, bookmark: nil)
                    self.delegate?.listHover(subject.tab, row: row, bookmark: subject.bookmark)
                } else {
                    var bookmark: Bookmark?
                    if case .bookmark(let id) = item { bookmark = Library.shared.bookmark(id) }
                    self.delegate?.listHover(row.tab, row: row, bookmark: bookmark)
                }
            } else {
                self.delegate?.listHover(nil, row: nil, bookmark: nil)
            }
        }
        // Moving across a split's or tile group's parts in the edge panel previews each part.
        row.onHoverPart = { [weak self, weak row] page in
            guard let self, let row, self.drag == nil, EdgeSidebar.shared.isPanel(row.window) else { return }
            if case .bookmark = item, let point = Self.pointer(in: row) {
                // Off the row, no part is under the pointer: the row's own hover report has the last word.
                guard row.bounds.contains(point) else { return }
                let subject = row.hoverSubject(at: point)
                self.delegate?.listHover(subject.tab, row: row, bookmark: subject.bookmark)
                return
            }
            guard let page else { return }
            self.delegate?.listHover(page, row: row, bookmark: nil)
        }
    }

    // MARK: Dragging
    //
    // The dragged row stays in its place, faint, and a copy of it follows the pointer (CarriedCopy), above
    // everything: within the list, across spaces (hold over a dot), into another Zigzag window, or out to make a new
    // one. Nothing else in the list moves meanwhile: a line says where it would land.

    /// The pinned pages of the space on show in order, without the ones being carried.
    private func pinnedOrder(without carried: Set<SidebarItem>) -> [UUID] {
        var moving: Set<UUID> = []
        for item in carried {
            switch item {
            case .bookmark(let id): moving.formUnion(Library.shared.pinnedSplit(containing: id).map(\.ids) ?? [id])
            case .folder(let id): moving.formUnion(Library.shared.allBookmarkIDs(inFolder: id))
            default: break
            }
        }
        guard let space = shownSpaceID else { return [] }
        return Library.shared.bookmarks(in: space).map(\.id).filter { !moving.contains($0) }
    }

    /// The pinned side of a drag, built once when it starts: the rows on show with their frames and depths, the page
    /// order without the carried pages, and the folders they sit in. The resolver reads only this, never the window.
    func dragSnapshot(carrying item: SidebarItem, carried: Set<SidebarItem>) -> DragSnapshot {
        let rows: [DropRow] = shownLayout.compactMap { row, frame in
            switch row {
            case .bookmark, .folder:
                return DropRow(item: row, frame: frame, depth: rowDepth[row] ?? 0)
            default:
                return nil
            }
        }
        let kind: DragKind = switch item {
        case .folder: .folder
        case .tabGroup: .group
        default: .page
        }
        let folder: UUID? = if case .folder(let id) = item { id } else { nil }
        let fullOrder = shownSpaceID.map { Library.shared.bookmarks(in: $0).map(\.id) } ?? []
        return DragSnapshot(rows: rows, order: pinnedOrder(without: carried), fullOrder: fullOrder,
                            folders: shownSpaceID.map { Library.shared.folders(in: $0) } ?? [],
                            carried: carried, kind: kind, carriedFolder: folder, isFlat: iconOnly)
    }

    /// The tab side of a drag, built once when it starts: the tab and group rows on show with their frames and depths,
    /// the tabs each row shows, the space's tab list without the moving ones, and the tree over them. The tab resolver
    /// reads only this, never the window. `alone`: no other picked rows go with it.
    func tabSnapshot(carrying item: SidebarItem, carried: Set<SidebarItem>, alone: Bool = true) -> TabDropSnapshot {
        let moving: Set<UUID> = switch item {
        case .tab(let id): [id]
        case .tabGroup(let id): Set(manager?.tabs(inGroup: id).map(\.id) ?? [])
        default: []
        }
        let kind: DragKind = switch item {
        case .folder: .folder
        case .tabGroup: .group
        default: .page
        }
        let tab: Tab? = if case .tab(let id) = item { manager?.tab(with: id) } else { nil }
        return tabSnapshot(moving: moving, carried: carried, kind: kind, takesGroup: tab != nil, splits: alone, isFlat: iconOnly, home: tab?.parentID)
    }

    /// The tab rows and the tree a tab drop resolves against. The rows keep the carried ones, faint in their places, and
    /// the tree leaves them out, so a gap never goes under a tab that is leaving.
    private func tabSnapshot(moving: Set<UUID>, carried: Set<SidebarItem>, kind: DragKind,
                             takesGroup: Bool = false, splits: Bool = true, isFlat: Bool = false, home: UUID? = nil) -> TabDropSnapshot {
        guard let manager, let space = shownSpaceID else { return .empty }
        var nodes = manager.treeNodes(in: space)
        for item in carried {
            if case .tab(let id) = item { nodes = TabTree.removing(id, from: nodes) }
        }
        let tabs = manager.tabs(in: space)
        let groups = Dictionary(tabs.compactMap { tab in tab.groupID.map { (tab.id, $0) } },
                                uniquingKeysWith: { first, _ in first })
        let open = Dictionary(manager.groups(in: space).map { ($0.id, $0.isOpen) },
                              uniquingKeysWith: { first, _ in first })
        var rows: [DropRow] = [], rowTabs: [[UUID]] = []
        for (item, frame) in shownLayout {
            switch item {
            case .tab(let id):
                rows.append(DropRow(item: item, frame: frame, depth: rowDepth[item] ?? 0))
                rowTabs.append([id] + (manager.tab(with: id).map { manager.rowMates(of: $0).map(\.id) } ?? []))
            case .tabGroup(let id):
                rows.append(DropRow(item: item, frame: frame, depth: 0))
                rowTabs.append(manager.tabs(inGroup: id).map(\.id))
            default:
                continue
            }
        }
        return TabDropSnapshot(rows: rows, rowTabs: rowTabs, list: tabs.map(\.id).filter { !moving.contains($0) },
                               nodes: nodes, groups: groups, openGroups: open, carried: carried, kind: kind,
                               moving: moving, takesGroup: takesGroup, splits: splits, isFlat: isFlat, home: home)
    }

    /// Where the tabs start: the line above them. A page or tab below it is among the tabs; above it, among the pinned
    /// rows. With no pinned section at all, the tabs start at the top.
    private var tabsBoundary: CGFloat {
        shownLayout.first { $0.0 == .separator || $0.0 == .newTab }?.1.midY ?? .infinity
    }

    /// The pinned drop a pointer resolves to, against the snapshot built for the drag. Nil when the pointer is among the
    /// tabs: a folder never lands there, so a folder drag always resolves among the pinned rows.
    private func pinnedDrop(at point: NSPoint, dragging drag: DragState) -> SidebarDrop? {
        // In a private window the pinned pages can't change, so nothing drags into them.
        guard manager?.isPrivate == false else { return nil }
        guard drag.snapshot.kind == .folder || point.y < tabsBoundary else { return nil }
        let interval = SidebarDragTiming.begin("pinnedDrop")
        let drop = drag.snapshot.drop(at: point, grabbedAt: drag.grabX, grabDepth: drag.grabDepth)
        SidebarDragTiming.dropRan(interval.end())
        // A live folder fills itself: nothing lands inside one, and its own pages keep their order.
        if let folder = drop?.folder, Library.shared.folder(folder)?.live != nil { return nil }
        return drop
    }

    /// The tab drop a pointer resolves to, against the tab snapshot built for the drag. Nil above the tabs' line, where
    /// the pinned rows decide, and nil for a folder, which stays among the pinned rows wherever the pointer is.
    private func tabDrop(at point: NSPoint, dragging drag: DragState) -> SidebarDrop? {
        guard drag.tabSnapshot.kind != .folder else { return nil }
        guard point.y >= tabsBoundary else { return nil }
        return drag.tabSnapshot.drop(at: point, grabbedAt: drag.grabX, grabDepth: drag.grabDepth)
    }

    /// The one place a pointer over this list resolves to: a pinned drop, or a place among the tabs.
    private func resolved(at point: NSPoint, dragging drag: DragState)
        -> (section: Section?, index: Int, drop: SidebarDrop?) {
        if let drop = pinnedDrop(at: point, dragging: drag) { return (.bookmarks, drop.index, drop) }
        if let drop = tabDrop(at: point, dragging: drag) { return (.tabs, drop.index, drop) }
        let (section, index) = reorderTarget(pointerY: point.y, dragging: drag)
        return (section, index, nil)
    }

    /// How many pinned pages (in `order`) come before a row's place ends: up to its last page for a pinned page or a
    /// shut folder, up to its first page for an open folder, whose pages follow as rows of their own. Pages tucked in
    /// shut folders, and the ones a shut pinned section hides, count too. For a pass over every row while a page is
    /// carried: where each page sits is looked up once, not searched for again at each row of thousands.
    private func pinsThrough(in order: [UUID]) -> (SidebarItem) -> Int {
        let at = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let folders = shownSpaceID.map { Library.shared.folders(in: $0) } ?? []
        // The first and last place of each folder's pages, its folders' too, gathered up the tree once.
        let byID = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var span: [UUID: ClosedRange<Int>] = [:]
        for folder in folders {
            guard let low = folder.bookmarkIDs.compactMap({ at[$0] }).min(), let high = folder.bookmarkIDs.compactMap({ at[$0] }).max() else { continue }
            var next: UUID? = folder.id, seen: Set<UUID> = []
            while let id = next, seen.insert(id).inserted {
                span[id] = span[id].map { min($0.lowerBound, low)...max($0.upperBound, high) } ?? low...high
                next = byID[id]?.parentID
            }
        }
        return { row in
            switch row {
            case .bookmark(let id):
                let ids = Library.shared.pinnedSplit(containing: id).map(\.ids) ?? [id]
                return ids.compactMap { at[$0] }.max().map { $0 + 1 } ?? 0
            case .folder(let id):
                guard let folder = byID[id], let places = span[id] else { return 0 }
                return folder.isOpen ? places.lowerBound : places.upperBound + 1
            default:
                return 0
            }
        }
    }

    /// The list with the gap where something would land: among the pinned rows after the last one that comes before
    /// pinned page `index`, or among the tabs.
    private func withPlaceholder(_ items: [SidebarItem], section: Section?, index: Int, carried: Set<SidebarItem>) -> [SidebarItem] {
        var base = items
        switch section {
        case .bookmarks:
            let through = pinsThrough(in: pinnedOrder(without: carried))
            var at = (base.firstIndex(of: .header) ?? 0) + 1
            for i in at..<base.count {
                if base[i] == .separator || base[i] == .newTab { break }
                if through(base[i]) <= index { at = i + 1 }
            }
            base.insert(.placeholder, at: min(at, base.count))
        case .tabs:
            let start = (base.firstIndex(of: .newTab) ?? base.firstIndex(of: .separator) ?? base.count - 1) + 1
            base.insert(.placeholder, at: min(start + index, base.count))
        case nil:
            break
        }
        return base
    }

    /// Where something would land from the pointer's height, against the list without what's carried.
    /// `allowsPinned`: it can land among the pinned pages too, not only among the tabs.
    private func target(at y: CGFloat, allowsPinned: Bool, carried: Set<SidebarItem>) -> (Section, Int) {
        let base = items.filter { !carried.contains($0) }
        let layout = frames(for: base)
        let boundary = layout.first { $0.0 == .separator || $0.0 == .newTab }.map { $0.1.midY } ?? 0
        // A folder stays among the pinned pages, and lands between groups, not inside one.
        let folder: UUID? = carried.lazy.compactMap { if case .folder(let id) = $0 { id } else { nil } }.first
        if allowsPinned, y < boundary || folder != nil {
            let through = pinsThrough(in: pinnedOrder(without: carried))
            var count = layout.filter { $0.1.midY < y }.map { through($0.0) }.max() ?? 0
            if let folder, let space = shownSpaceID {
                count = Library.shared.folderDropIndex(count, moving: folder, in: space)
            }
            return (.bookmarks, count)
        }
        // Among tabs, a group row (#209) counts as one: just above is outside the group, just below is its first slot.
        let slots = layout.filter { Self.isTabSlot($0.0) }
        var count = slots.filter { $0.1.midY < y }.count
        // A group goes between groups and between tabs with nested tabs, never inside one.
        if carried.contains(where: { if case .tabGroup = $0 { true } else { false } }) {
            let rows = slots.map(\.0)
            while count > 0, count < rows.count, !isTopLevelGap(before: rows[count - 1], after: rows[count]) { count += 1 }
        }
        return (.tabs, count)
    }

    /// A tab or group row among the tabs that gaps are counted by.
    nonisolated static func isTabSlot(_ item: SidebarItem) -> Bool {
        switch item {
        case .tab, .tabGroup: true
        default: false
        }
    }

    /// Whether the gap between two tab rows is outside every group and nested tab list.
    private func isTopLevelGap(before: SidebarItem, after: SidebarItem) -> Bool {
        guard let manager, case .tab(let id) = after, let tab = manager.tab(with: id) else { return true }
        if (tabLevels[id] ?? 0) > 0 { return false }
        guard let group = tab.groupID else { return true }
        switch before {
        case .tabGroup(let other): return other != group
        case .tab(let above): return manager.tab(with: above)?.groupID != group
        default: return true
        }
    }

    /// A gap among the tab rows (`row` rows above it) as a position in the space's tab list. A split is one row but
    /// two tabs, so the two counts differ once a split sits above the gap. `rows` are the tabs each row shows, top to
    /// bottom; `list` is the tab list the position is for. The gap lands just before the next row's first tab.
    static func listIndex(forRow row: Int, rows: [[UUID]], in list: [UUID]) -> Int {
        for group in rows.dropFirst(max(row, 0)) {
            if let position = group.compactMap({ list.firstIndex(of: $0) }).min() { return position }
        }
        return list.count
    }

    /// `listIndex(forRow:rows:in:)` for this list: its tab rows but the carried ones, and the space's tabs but the
    /// ones being moved (taken out before they're put back in).
    private func tabListIndex(forRow row: Int, carried: Set<SidebarItem>, moving: Set<UUID>) -> Int {
        guard let manager else { return row }
        let rows: [[UUID]] = items.filter { !carried.contains($0) }.compactMap { item in
            switch item {
            case .tab(let id): return [id] + (manager.tab(with: id).map { manager.rowMates(of: $0).map(\.id) } ?? [])
            // A group row stands for its tabs: just above it is before its first tab.
            case .tabGroup(let id): return manager.tabs(inGroup: id).map(\.id)
            default: return nil
            }
        }
        let list = manager.tabs(in: shownSpaceID ?? manager.currentSpaceID).map(\.id).filter { !moving.contains($0) }
        return Self.listIndex(forRow: row, rows: rows, in: list)
    }

    /// Tab rows on either side of a gap (`row` rows above it), excluding the carried ones.
    private func tabGapNeighbors(row: Int, carried: Set<SidebarItem>) -> (before: SidebarItem?, after: SidebarItem?) {
        let slots = items.filter { !carried.contains($0) && Self.isTabSlot($0) }
        let before = row > 0 && row - 1 < slots.count ? slots[row - 1] : nil
        let after = row >= 0 && row < slots.count ? slots[row] : nil
        return (before, after)
    }

    /// The sidebar list under a screen point, in whichever window is in front there.
    static func list(at screenPoint: NSPoint) -> (BrowserWindowController, SidebarListView)? {
        list(at: screenPoint, in: NSApp.orderedWindows)
    }

    /// The same, over a given window list, so a test can put a panel in front of the windows.
    static func list(at screenPoint: NSPoint, in windows: [NSWindow]) -> (BrowserWindowController, SidebarListView)? {
        for window in windows where window.isInView && window.frame.contains(screenPoint) {
            // A drag's carried copy, a menu or any other panel is in front of the window the pointer is over. It
            // is not a browser window, so it has no list: look behind it.
            guard let controller = window.windowController as? BrowserWindowController else { continue }
            let container = controller.root.sidebarContainer
            guard controller.root.chromeSidebarShown || controller.root.isSidebarFloatingVisible else { return nil }
            let local = container.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
            return container.bounds.contains(local) ? (controller, controller.sidebar.list) : nil
        }
        return nil
    }

    /// The browser window in front at a point on screen, if any. A panel in front of it, such as a drag's carried
    /// copy, is not a browser window: look behind it.
    static func window(at screenPoint: NSPoint) -> BrowserWindowController? {
        for window in NSApp.orderedWindows where window.isInView && window.frame.contains(screenPoint) {
            if let controller = window.windowController as? BrowserWindowController { return controller }
        }
        return nil
    }

    /// Something from elsewhere hovering this list: the line shows where it would land (nil to hide it).
    /// `allowsPinned`: what's carried can land among the pinned tabs too. `allowsTabs`: it can land among the tabs.
    /// `carrying`: the row being carried, so a tab can resolve against the pinned rows as a page does, and one that
    /// is pinned itself leaves its row out.
    /// `joining`: the page carried, when it may be let go on a row's middle (`TabManager.middleDrop`): the row lights
    /// its half and the line hides, as for a row carried over it. `leaving`: it's being pulled out of its split.
    /// Returns the target it resolved, for the window carrying it to use at the drop: the same value the line shows.
    @discardableResult
    func externalHover(at screenPoint: NSPoint?, allowsPinned: Bool = false, allowsTabs: Bool = true,
                       carrying: SidebarItem? = nil, joining: TabManager.RowPage? = nil, leaving: Bool = false,
                       nestX: CGFloat? = nil) -> SidebarDrop? {
        lastExternalHover = (screenPoint, allowsPinned, allowsTabs, carrying, joining, leaving, nestX)
        if screenPoint == nil { externalGroupRow = nil }
        scrollForOutside(at: screenPoint)
        moveTick &+= 1
        externalRefused = false
        var split: SplitDrop?
        if let joining, let screenPoint, let window {
            split = middle(at: convert(window.convertPoint(fromScreen: screenPoint), from: nil), for: joining, leaving: leaving)
        }
        if split != externalSplit {
            externalSplit = split
            if split != nil {
                external = nil
                externalDrop = nil
                externalSnapshot = nil
                externalPinnedSnapshot = nil
                externalGroupRow = nil
            }
            showSplitTarget(split)
        }
        if split != nil {
            showFolderTarget(nil)
            return nil
        }
        var landing: (section: Section, index: Int, pointX: CGFloat)?
        var resolved: SidebarDrop?
        var snapshot: TabDropSnapshot?
        var pinnedSnapshot: DragSnapshot?
        var groupRow: UUID?
        if let screenPoint, let window {
            let local = convert(window.convertPoint(fromScreen: screenPoint), from: nil)
            let carriesTab = if case .tab? = carrying { true } else { false }
            if let carrying, (carriesTab || allowsPinned), local.y >= 0, local.y < tabsBoundary {
                // A tab, a pinned page, a favorite or a folder can land among the pinned rows in this window: a gap,
                // or a folder's row to go inside it. A folder this list also shows leaves its own rows out, as a drag
                // from this window does, and so does a pinned page, as a row or a tile. Nothing goes into a live folder.
                var carried: Set<SidebarItem> = []
                if case .bookmark(let id) = carrying { carried.insert(.bookmark(Self.rowID(id))) }
                if case .folder(let id) = carrying {
                    if items.contains(carrying) {
                        carried.insert(carrying)
                        carried.formUnion(Library.shared.allBookmarkIDs(inFolder: id).map { .bookmark(Self.rowID($0)) })
                        carried.formUnion(Library.shared.subfolderIDs(of: id).map { .folder($0) })
                    }
                }
                let pinned = dragSnapshot(carrying: carrying, carried: carried)
                if let drop = pinned.drop(at: local, nestX: nestX ?? local.x) {
                    externalRefused = drop.folder.map { Library.shared.folder($0)?.live != nil } == true
                    if !externalRefused {
                        resolved = drop
                        pinnedSnapshot = pinned
                        landing = (drop.section, drop.index, local.x)
                    }
                }
            } else if allowsPinned, local.y >= 0, local.y < tabsBoundary {
                let (section, index) = target(at: local.y, allowsPinned: true, carried: [])
                landing = (section, index, local.x)
            } else if local.y >= 0, allowsTabs {
                // Among the tabs, the tab snapshot is the one answer: its rows and the tab list give the gap, its
                // level and the index the drop uses. A group carried from another window leaves its own tabs out
                // where this list shares them. A single tab can take a group row whole.
                var moving: Set<UUID> = []
                var kind: DragKind = .page
                var tabCarried: Set<SidebarItem> = []
                if case .tabGroup(let id) = carrying {
                    // A group lands at the gap its line shows, as one group: its own tabs leave the gap, when this
                    // window shares them.
                    kind = .group
                    let members = manager?.tabs(inGroup: id).map(\.id) ?? []
                    moving = Set(members)
                    tabCarried.formUnion(members.map(SidebarItem.tab).filter(items.contains))
                }
                let tabs = tabSnapshot(moving: moving, carried: tabCarried, kind: kind, takesGroup: carriesTab)
                // A tab or pinned row joins the group at its middle. Tiles have their own hover target.
                let pinnedRow = if case .bookmark? = carrying { joining == nil } else { false }
                if carriesTab || pinnedRow,
                   let row = tabs.rows.first(where: { local.y >= $0.frame.minY && local.y <= $0.frame.maxY }),
                   case .tabGroup(let id) = row.item,
                   RowBand.band(of: local, in: row.frame, edge: RowBand.folderEdge) == .onto {
                    groupRow = id
                }
                if let drop = tabs.drop(at: local, allowsOnto: false, nestX: local.x) {
                    resolved = drop
                    snapshot = tabs
                    landing = (.tabs, drop.index, local.x)
                } else {
                    // No tab row to resolve against: fall back to the row count, which puts the line under New Tab.
                    let (section, index) = target(at: local.y, allowsPinned: false, carried: [])
                    landing = (section, index, local.x)
                }
            }
        }
        guard landing?.section != external?.section || landing?.index != external?.index || landing?.pointX != external?.pointX
                || resolved != externalDrop || groupRow != externalGroupRow else { return resolved }
        external = landing
        externalDrop = resolved
        externalGroupRow = groupRow
        externalSnapshot = snapshot
        externalPinnedSnapshot = pinnedSnapshot
        placeLine()
        return resolved
    }

    /// Where something from outside the list lands, at a point on screen, and the folder it goes into, if any.
    /// `carrying`: pinned pages it's carrying, which don't count where it lands.
    func dropTarget(at screenPoint: NSPoint, allowsPinned: Bool, carrying: Set<SidebarItem> = []) -> (section: Section, index: Int, folder: UUID?) {
        // A tab from another window uses the one target its snapshot resolved for the line, not a second reading.
        if !allowsPinned, let externalDrop, externalDrop.section == .tabs {
            return (.tabs, externalDrop.index, nil)
        }
        guard let window else { return (.tabs, 0, nil) }
        let point = convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        let (section, index) = target(at: point.y, allowsPinned: allowsPinned, carried: carrying)
        let folder = section == .bookmarks ? folderForGap(in: withPlaceholder(items, section: section, index: index, carried: carrying), pointX: point.x) : nil
        // Among the tabs, a position in the tab list rather than a count of rows.
        return (section, section == .tabs ? tabListIndex(forRow: index, carried: [], moving: []) : index, folder)
    }

    /// Where a tab from another window would land, for a screen point over this list.
    func dropIndex(at screenPoint: NSPoint) -> Int { dropTarget(at: screenPoint, allowsPinned: false).index }

    /// The other picked rows, which rise with `item`'s row when a finger lifts it.
    private func pickedRows(besides item: SidebarItem) -> [InteractiveView] {
        guard marked.count > 1, marked.contains(item) else { return [] }
        return marked.filter { $0 != item }.compactMap { rows[$0] as? InteractiveView }
    }

    /// ⌥ held as a drag starts on a part of a split's or group's row: that page alone is carried out of it. Without
    /// ⌥ the row is carried whole.
    private func dragPart(of item: SidebarItem, row: TabRowView, event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.option), allowsDragging, row.isSplit, !(marked.count > 1 && marked.contains(item)) else { return false }
        onDragWillStart?()
        let point = row.convert(event.locationInWindow, from: nil)
        let part = row.half(at: point)
        let page: TabManager.RowPage?
        // A pinned split's part by its place, open or not.
        if case .bookmark(let id) = item, let ids = Library.shared.pinnedSplit(containing: id)?.ids, ids.indices.contains(part) {
            page = .pinned(ids[part])
        } else {
            page = row.page(at: point).map { .tab($0.id) }
        }
        guard let page else { return false }
        return delegate?.listDragPart(page, from: row, faint: { [weak row] on in row?.carriedPart = on ? part : nil }, event: event) ?? false
    }

    private func beginDrag(_ item: SidebarItem, view: NSView, event: NSEvent) -> Bool {
        guard allowsDragging, let window, let manager, item.isDraggable else { return false }
        onDragWillStart?()
        delegate?.listHover(nil, row: nil, bookmark: nil)
        delegate?.listHoverFolder(nil, row: nil)
        // Dragging one of several picked rows carries them all, landing together in the order they were picked. A
        // marked row keeps the card picks too. An unmarked row starts over, like a plain click.
        let inPick = marked.contains(item)
        let picked = marked.count > 1 && inPick ? pickOrder.filter(marked.contains) : [item]
        if !inPick {
            clearMarks()
            clearPickedCards?()
        }
        let explicitPick = inPick
        // A folder's pages go with it, and every tab's nested tabs with it, shown or folded away.
        var carried: Set<SidebarItem> = [item]
        var together = picked
        let pickedTabIDs = Set(picked.compactMap { picked -> UUID? in
            if case .tab(let id) = picked { id } else { nil }
        })
        // A picked tab with a picked tab under it is a subset the user built: only the picked tabs move, so the
        // badge's picked count matches what moves. A plain drag of a row with no pick above or below it carries its
        // whole run; a picked row carries only what is marked, plus the run a fold hides.
        let pickedDescendants = pickedTabIDs.contains { id in
            guard let tab = manager.tab(with: id) else { return false }
            return manager.nestedTabs(under: tab).contains { pickedTabIDs.contains($0.id) }
        }
        let runIDs = manager.pickedRunIDs(pickedTabIDs, expandingRuns: !explicitPick)
        carried.formUnion(runIDs.map { .tab($0) })
        // A picked group carries its tabs, nested tabs included, and those tabs leave the picked set so they move
        // once. The same goes for any group among the picked rows.
        let pickedGroups: [UUID] = together.compactMap { picked in
            if case .tabGroup(let id) = picked { id } else { nil }
        }
        for id in Set(pickedGroups) {
            let members = manager.tabs(inGroup: id).map { SidebarItem.tab($0.id) }
            carried.formUnion(members.filter(items.contains))
            together.removeAll { members.contains($0) }
        }
        if case .folder(let id) = item {
            // Its pages and its folders, at any depth.
            carried.formUnion(Library.shared.allBookmarkIDs(inFolder: id).map { .bookmark(Self.rowID($0)) })
            carried.formUnion(Library.shared.subfolderIDs(of: id).map { .folder($0) })
        }
        // Option A: a row set and a card set pick together. In the sidebar the card grids sit above the rows, so
        // the cards go first, in their grids' order, then the rows top to bottom. Every landing reads this order.
        if let cards = pickedCards?() {
            let cardItems = cards.map(SidebarItem.bookmark).filter { !together.contains($0) }
            together.insert(contentsOf: cardItems, at: 0)
        }
        // Cards, then rows, exactly as the sidebar draws them. The carried picture and every landing read this order.
        together = sidebarOrdered(together)
        // The badge counts the items that move. A picked folded tab carries its hidden run, so those count too.
        let togetherTabIDs = Set(together.compactMap { item -> UUID? in
            if case .tab(let id) = item { id } else { nil }
        })
        let hiddenByFold = explicitPick ? runIDs.subtracting(pickedTabIDs).subtracting(togetherTabIDs).count : 0
        // A picked group is one row that carries its tabs, and those tabs are what move: they count as the tabs they
        // are, not as the row that carries them. A plain drag keeps the one-row count, as a plain drag of a run does.
        let pickedGroupIDs = explicitPick ? Set(pickedGroups) : []
        let groupTabCount = pickedGroupIDs.reduce(0) { count, id in count + manager.tabs(inGroup: id).count }
        let badgeTotal = together.count - pickedGroupIDs.count + hiddenByFold + groupTabCount
        let faint = Array(carried.union(together))
        (view as? SidebarRowView)?.isLifted = true
        let picture = CarriedCopy.picture(of: view)
        (view as? SidebarRowView)?.isLifted = false
        // A carried set shows its count over a deck in the space's tint; one row is carried as before.
        let stack: CarriedCopy.Stack? = badgeTotal > 1 ? CarriedCopy.Stack(total: badgeTotal) : nil
        let ground = stack == nil ? Tokens.Color.panelBackground
            : CarriedCopy.deckColors(for: Brand.Theme.for(view), appearance: view.effectiveAppearance).fill
        let copy = CarriedCopy(of: view, picture: picture, grabbedAt: window.convertPoint(toScreen: event.locationInWindow),
                               ground: ground, radius: Tokens.Sidebar.rowRadius, stack: stack)
        // Built once for the whole drag. The carried rows are still in it, faint in their places.
        let snapshot = dragSnapshot(carrying: item, carried: carried)
        let tabs = tabSnapshot(carrying: item, carried: carried, alone: together.count == 1)
        drag = DragState(item: item, view: view, copy: copy, together: together,
                         canLandOnGrid: together.allSatisfy(\.canBeFavorite), carried: carried,
                         explicitSubset: pickedDescendants, explicitPick: explicitPick, faint: faint,
                         targetSection: nil, targetIndex: 0, snapshot: snapshot, tabSnapshot: tabs,
                         originSpace: shownSpaceID ?? manager.currentSpaceID)
        if case .tab(let id) = item {
            drag?.originParent = manager.tab(with: id)?.parentID
            drag?.originGroup = manager.tab(with: id)?.groupID
        }
        // Where it was picked up is the first place it resolves to, so letting go without moving changes nothing.
        let point = convert(event.locationInWindow, from: nil)
        lastDragWindowPoint = event.locationInWindow
        lastDragEvent = event
        lastDragPoint = point
        drag?.grabX = point.x
        drag?.pointX = point.x
        drag?.grabDepth = rowDepth[item] ?? 0
        if let start = drag.map({ resolved(at: point, dragging: $0) }) {
            drag?.targetSection = start.section
            drag?.targetIndex = start.index
            drag?.drop = start.drop
            drag?.originSection = start.section
            drag?.originIndex = start.index
            // Where it was picked up from, for the no-op test: the drop a row's own middle resolves to is nothing, so
            // the folder comes from the row itself. Without it a page in a folder looked picked up outside one.
            let homeFolder: UUID? = switch item {
            case .bookmark(let id): Library.shared.folderID(containing: id)
            case .folder(let id): Library.shared.folder(id)?.parentID
            default: nil
            }
            drag?.originFolder = start.drop?.folder ?? homeFolder
        }
        // Nothing in the list reacts to the pointer while a row is carried over it.
        for case let row as InteractiveView in rows.values { row.isHovered = false }
        (rows[.separator] as? SeparatorRowView)?.showsClear = false
        for item in faint { rows[item]?.alphaValue = CarriedCopy.faint }
        copy.hangClearOfLine()
        copy.lift()
        // A pointer or finger held near the list's top or bottom scrolls it on.
        edgeScroller = enclosingScrollView.map { TouchAutoscroll(scroll: $0) { [weak self] _ in self?.edgeScrolled() } }
        CarriedCopy.carry(in: window, scrolls: true, moved: { self.dragMoved(to: $0) }) { released in
            self.endDrag(released: released.map { window.convertPoint(toScreen: $0.locationInWindow) })
        }
        return true
    }

    struct SplitDrop: Equatable {
        let id: UUID
        let onRight: Bool
    }

    /// Which slot the pointer is over, counted in the list without the carried rows (which stay where they were
    /// while you drag): below them, every row sits that much lower than it will.
    private func reorderTarget(pointerY y: CGFloat, dragging drag: DragState) -> (Section, Int) {
        var y = y
        if carriedRowShown, let block = drag.carried.compactMap({ shownFrames[$0] }).reduce(nil, { $0?.union($1) ?? $1 }) {
            if y > block.maxY { y -= block.height + rowGap } else if y >= block.minY { y = block.minY }
        }
        return target(at: y, allowsPinned: manager?.isPrivate == false, carried: drag.carried)
    }

    /// The row as a page a middle drop carries or lands on: a tab's or a pinned page's.
    static func rowPage(_ item: SidebarItem) -> TabManager.RowPage? {
        switch item {
        case .tab(let id): .tab(id)
        case .bookmark(let id): .pinned(id)
        default: nil
        }
    }

    private func canSplit(_ carried: SidebarItem, onto target: SidebarItem, leaving: Bool = false) -> Bool {
        guard let manager, let page = Self.rowPage(carried), let onto = Self.rowPage(target) else { return false }
        return [true, false].contains { manager.middleDrop(page, onto: onto, at: .half(onRight: $0), leaving: leaving) != nil }
    }

    /// Which side of a row's middle a point is on: its right half, or with the icons alone (#737), where a row's
    /// pages stack, its lower one.
    private func isAfter(_ point: NSPoint, in frame: NSRect) -> Bool {
        iconOnly ? point.y > frame.midY : point.x > frame.midX
    }

    /// The row whose middle band the pointer is on: most of a row's height, so it's easy to hit and holds still. Its
    /// top and bottom bands are for reordering. A tab row's middle comes from the resolved drop; a pinned page's is read
    /// here, since the pinned resolver only takes folder rows whole.
    private func splitTarget(pointer: NSPoint, dragging item: SidebarItem, drop: SidebarDrop?) -> SplitDrop? {
        if case .onto(.tab(let id))? = drop?.place, let frame = shownFrames[.tab(id)],
           drag?.carried.contains(.tab(id)) != true, canSplit(item, onto: .tab(id)) {
            return SplitDrop(id: id, onRight: isAfter(pointer, in: frame))
        }
        for (candidate, view) in rows {
            guard case .bookmark(let id) = candidate, view is TabRowView else { continue }
            guard drag?.carried.contains(candidate) != true, view !== drag?.view else { continue }
            // A live folder's page is its feed's: nothing joins it.
            if Library.shared.isLivePage(id) { continue }
            guard view.frame.contains(pointer), RowBand.band(of: pointer, in: view.frame) == .onto else { continue }
            guard canSplit(item, onto: candidate) else { continue }
            return SplitDrop(id: id, onRight: isAfter(pointer, in: view.frame))
        }
        return nil
    }

    /// The row whose middle band a page carried in from elsewhere is over, and the side it would take: the rule a
    /// row's own drag asks.
    private func middle(at point: NSPoint, for page: TabManager.RowPage, leaving: Bool) -> SplitDrop? {
        for (candidate, view) in rows where view is TabRowView && !view.isHidden {
            guard let target = Self.rowPage(candidate), let frame = shownFrames[candidate], frame.contains(point),
                  RowBand.band(of: point, in: frame) == .onto, canSplit(page.sidebarItem, onto: candidate, leaving: leaving) else { continue }
            return SplitDrop(id: target.id, onRight: isAfter(point, in: frame))
        }
        return nil
    }

    /// The row's middle something carried in from elsewhere rests on, for the window carrying it to drop it there.
    var externalSplitTarget: (page: TabManager.RowPage, onRight: Bool)? {
        externalSplit.map { (manager?.tab(with: $0.id) == nil ? .pinned($0.id) : .tab($0.id), $0.onRight) }
    }

    private let insertionLine = InsertionLineView()

    /// Whether the row being carried is in the list on show: in its own space it stays there, faint; carried to
    /// another space, it isn't there at all.
    private var carriedRowShown: Bool {
        guard let drag else { return false }
        return shownSpaceID == drag.originSpace
    }

    /// The line between the rows where the carried row would land, set in to the level it lands at. Hidden when it would
    /// land where it already is, while a row takes it whole, or while a split is on offer.
    private func placeLine() {
        guard let drag else {
            placeExternalLine()
            return
        }
        guard drag.folderTarget == nil, drag.groupTarget == nil, splitCandidate == nil, drag.splitTarget == nil else {
            hideLine()
            return
        }
        guard !isHome(drag) else {
            hideLine()
            return
        }
        // The pinned side reads the drop its snapshot resolved: the same value the drop itself uses.
        if drag.targetSection == .bookmarks {
            guard let drop = drag.drop else { hideLine(); return }
            guard let line = pinnedLine(for: drop, in: drag.snapshot) else {
                hideLine()
                return
            }
            showLine(at: line.y, depth: line.depth)
            return
        }
        // The tabs read their drop the same way, with the same anchor: the edge of the row at the drop's index.
        guard drag.targetSection == .tabs, let line = tabLine(drag) else {
            hideLine()
            return
        }
        showLine(at: line.y, depth: line.depth)
    }

    /// The line of a drop among the pinned rows. With none there yet, it goes where the first would be: under the
    /// space's name.
    private func pinnedLine(for drop: SidebarDrop, in snapshot: DragSnapshot) -> DropLine? {
        guard snapshot.rows.isEmpty else { return snapshot.line(for: drop, rowGap: rowGap) }
        let top = shownFrames[.header]?.maxY ?? (shownFrames[.separator] ?? shownFrames[.newTab])?.minY
        return top.map { DropLine(y: $0 + rowGap / 2, depth: 0) }
    }

    /// The tab line the drop draws, from the tab snapshot: the row at the drop's index, or below the last one. With no
    /// tab row to anchor it, the line goes under New Tab, or where that row would start.
    private func tabLine(_ drag: DragState) -> DropLine? {
        guard let drop = drag.drop else {
            return tabsTop.map { DropLine(y: $0, depth: 0) }
        }
        if let line = drag.tabSnapshot.line(for: drop, rowGap: rowGap) { return line }
        guard case .gap(_, _, let depth) = drop.place, let top = tabsTop else { return nil }
        return DropLine(y: top, depth: depth)
    }

    /// Where a line goes with no tab row to put it by.
    private var tabsTop: CGFloat? { (shownFrames[.newTab] ?? shownFrames[.separator]).map { $0.maxY + rowGap / 2 } }

    /// The gap a tab drop sits at, from its place or, for a row's middle, from its index.
    private func tabGap(of drop: SidebarDrop, in drag: DragState) -> (above: SidebarItem?, below: SidebarItem?) {
        if case .gap(let above, let below, _) = drop.place { return (above, below) }
        return drag.tabSnapshot.gap(at: drop.index)
    }

    /// Whether letting go here would leave the carried row where it already is, so no line shows.
    private func isHome(_ drag: DragState) -> Bool {
        guard carriedRowShown, drag.targetSection == drag.originSection else { return false }
        switch drag.targetSection {
        case .bookmarks:
            guard let drop = drag.drop else { return false }
            // A row's place can differ from its page index: above an empty folder the index is the page index, while
            // its place among the siblings changes, for a pinned page as for a folder. The line must show for that. The
            // gap it sits in now, the rows either side of it, is that place, so the answer needs no second number line.
            if case .gap(let above, let below, _) = drop.place {
                let now = drag.snapshot.neighbours(of: drag.item)
                return above == now.above && below == now.below
            }
            return drop.index == drag.originIndex && drop.folder == drag.originFolder
        case .tabs:
            guard let drop = drag.drop, drop.index == drag.originIndex else { return false }
            // The parent and group are the drop's own, resolved with the pointer: asking again could disagree.
            return drop.folder == drag.originParent && drop.group == drag.originGroup
        case nil:
            return false
        }
    }

    /// Puts the line at a y, set in by a level, and shows it. A move that would leave it where it already is does
    /// nothing at all.
    private func showLine(at y: CGFloat, depth: Int) {
        // The folded column's rows aren't set in, nor is the line between them.
        let x = iconOnly ? 0 : Self.indent(depth: depth)
        // The bar is centred on the gap's edge. Its top half sits in the gap and its bottom half over the first points
        // of the row below, which are that row's own top band: both resolve to the gap the line shows. It must not reach
        // into the middle of the row below, where the target changes, nor up into the row above.
        let rect = NSRect(x: x, y: round(y) - 3, width: max(0, bounds.width - x), height: 6)
        if !insertionLine.isHidden, insertionLine.frame == rect { return }
        SidebarDragTiming.lineMoved()
        let interval = SidebarDragTiming.begin("line")
        Tokens.Motion.withoutAnimation { insertionLine.frame = rect }
        insertionLine.isHidden = false
        // Rows set aside by another list and the space's name come back on top: the line stays above them.
        if subviews.last !== insertionLine { addSubview(insertionLine, positioned: .above, relativeTo: nil) }
        _ = interval.end()
    }

    /// Takes the line away.
    private func hideLine() {
        guard !insertionLine.isHidden else { return }
        insertionLine.isHidden = true
    }

    /// The line on screen while it shows.
    var lineScreenRect: NSRect? {
        guard insertionLine.superview === self, !insertionLine.isHidden, let window else { return nil }
        return window.convertToScreen(insertionLine.convert(insertionLine.bounds, to: nil))
    }

    /// The line for something carried in from elsewhere (another window's tab, a favorite). It resolves against the
    /// list without the carried rows, the way a drag from this list used to.
    private func placeExternalLine() {
        guard let external else {
            showFolderTarget(nil)
            hideLine()
            return
        }
        // Over the pinned rows, a tab from another window reads the pinned snapshot: a gap draws its line, a folder
        // row that takes it lights up and the line stays away.
        if external.section == .bookmarks, let drop = externalDrop, let snapshot = externalPinnedSnapshot {
            if case .onto(.folder(let id)) = drop.place {
                hideLine()
                showFolderTarget(id)
                return
            }
            showFolderTarget(nil)
            if let line = pinnedLine(for: drop, in: snapshot) {
                showLine(at: line.y, depth: line.depth)
            } else {
                hideLine()
            }
            return
        }
        // Among the tabs, a group row under a tab from another window lights. Its gap still decides where the tab
        // lands. Any other row draws the snapshot's own line: the same value the drop uses.
        if external.section == .tabs {
            if let group = externalGroupRow {
                hideLine()
                showFolderTarget(group)
                return
            }
            if let drop = externalDrop, let snapshot = externalSnapshot,
               let line = snapshot.line(for: drop, rowGap: rowGap) {
                showFolderTarget(nil)
                showLine(at: line.y, depth: line.depth)
                return
            }
        }
        showFolderTarget(nil)
        let carried: Set<SidebarItem> = []
        let placed = withPlaceholder(items, section: external.section, index: external.index, carried: carried)
        guard let gap = placed.firstIndex(of: .placeholder) else {
            hideLine()
            return
        }
        let before = placed[..<gap].last { shownFrames[$0] != nil }
        let after = placed[(gap + 1)...].first { shownFrames[$0] != nil }
        let y: CGFloat
        if let after, after != .separator, let next = shownFrames[after] {
            y = next.minY - rowGap / 2
        } else if let before, let previous = shownFrames[before] {
            y = previous.maxY + rowGap / 2
        } else {
            hideLine()
            return
        }
        let depth: Int
        if external.section == .tabs {
            // The same tab gap the drag path reads, from the rows on either side of this gap.
            let (above, below) = tabGapNeighbors(row: external.index, carried: carried)
            let snapshot = tabSnapshot(moving: [], carried: carried, kind: .page)
            let parent = snapshot.tabGapParent(above: above, below: below)
            let group = snapshot.tabGapGroup(above: above, below: below, parent: parent)
            depth = (group == nil ? 0 : 1) + (parent.flatMap { snapshot.level(of: $0) }.map { TabTree.shownLevel($0 + 1) } ?? 0)
        } else {
            depth = folderForGap(in: placed, pointX: external.pointX)
                .map { Library.shared.depth(ofFolder: $0) + 1 } ?? 0
        }
        showLine(at: y, depth: depth)
    }

    /// The row the carried row is resting on, before it lights up as a split.
    private var splitCandidate: SplitDrop?
    private var splitWork: DispatchWorkItem?

    /// Lights the half of a tab's or pinned page's row the carried row would take. Only a new target touches rows: the
    /// row it left goes out, the row it came to lights, and the same offer again changes nothing.
    private func showSplitTarget(_ target: SplitDrop?) {
        guard target != lastSplitTarget else { return }
        if target != nil { tapForTarget() }
        let previous = lastSplitTarget
        lastSplitTarget = target
        drag?.splitTarget = target
        for id in Set([previous?.id, target?.id].compactMap { $0 }) {
            guard let row = (rows[.tab(id)] ?? rows[.bookmark(id)]) as? TabRowView else { continue }
            row.splitDropSide = id == target?.id ? (target?.onRight == true ? 1 : 0) : nil
        }
        placeLine()
    }

    #if DEBUG
    /// The offer a drag shows with `carried` resting on `target`'s middle, without a pointer: the carried row faint
    /// and the half it would take lit, if `canSplit` allows it; nil puts it all away. Returns whether it's offered.
    @discardableResult
    func debugOfferSplit(_ carried: SidebarItem?, onto target: SidebarItem?, onRight: Bool) -> Bool {
        for view in rows.values { view.alphaValue = 1 }
        guard let carried, let target, canSplit(carried, onto: target) else { showSplitTarget(nil); return false }
        rows[carried]?.alphaValue = CarriedCopy.faint
        switch target {
        case .tab(let id), .bookmark(let id): showSplitTarget(SplitDrop(id: id, onRight: onRight))
        default: return false
        }
        return true
    }

    /// The drop a pointer at `point` (the list's own coordinates) would resolve with `item` picked up, without a mouse:
    /// the section, index, folder, level and the line's y, as one line. Builds the same rows, order and carried set a
    /// drag of this row does, so a script can check a pointer position without moving the real cursor.
    func debugDrop(at point: NSPoint, carrying item: SidebarItem) -> String {
        guard shownSpaceID != nil else { return "none (no space)" }
        var carried: Set<SidebarItem> = [item]
        switch item {
        case .folder(let id):
            carried.formUnion(Library.shared.allBookmarkIDs(inFolder: id).map { .bookmark(Self.rowID($0)) })
            carried.formUnion(Library.shared.subfolderIDs(of: id).map { .folder($0) })
        case .tab(let id):
            if let tab = manager?.tab(with: id) {
                carried.formUnion(manager?.nestedTabs(under: tab).map { .tab($0.id) } ?? [])
            }
        case .tabGroup(let id):
            carried.formUnion(manager?.tabs(inGroup: id).map { .tab($0.id) } ?? [])
        default:
            break
        }
        let pinned = dragSnapshot(carrying: item, carried: carried)
        let tabs = tabSnapshot(carrying: item, carried: carried)
        // The drag's own order: the pinned rows first, unless the item is a tab and the pointer is among the tabs. A
        // folder always resolves among the pinned rows.
        let drop: SidebarDrop?
        if tabs.kind == .folder || point.y < tabsBoundary {
            drop = manager?.isPrivate == false ? pinned.drop(at: point) : nil
        } else {
            drop = tabs.drop(at: point)
        }
        guard let drop else { return "none" }
        let level: Int
        var y = "none"
        switch drop.place {
        case .gap(_, _, let depth):
            level = depth
            // The same line `placeLine` draws: the anchor the drop's index falls at, in the rows' own frames.
            let line = drop.section == .tabs ? tabs.line(for: drop, rowGap: rowGap) : pinned.line(for: drop, rowGap: rowGap)
            if let line { y = String(format: "%.1f", line.y) }
        case .onto(let row):
            level = (rowDepth[row] ?? 0) + 1
            // A tab row's middle is a split offer; a group row takes the tab whole. Neither draws a line.
        }
        let section = drop.section == .bookmarks ? "bookmarks" : "tabs"
        return "section=\(section) index=\(drop.index) folder=\(drop.folder?.uuidString ?? "nil") level=\(level) y=\(y)"
    }

    #endif

    private weak var externalTarget: SidebarListView?
    private var edgeDirection: Int?
    private var edgeWork: DispatchWorkItem?
    /// The pointer has been away from the edges during this drag, so holding at one now means flip.
    private var edgeArmed = false

    /// Carry a row or a favorite to the sidebar's left or right edge and hold: the space flips that way, and keeps
    /// flipping while it's held there. Nil: the drag is over.
    func carryToEdge(at screenPoint: NSPoint?) {
        let root = (window?.windowController as? BrowserWindowController)?.root
        let container = root?.sidebarContainer
        var edge: Int?
        // A private window keeps to one space: nothing to flip to.
        if let screenPoint, let window, let container, manager?.isPrivate == false {
            let local = container.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
            // A little past the window's edge, more past the edge by the page.
            let outer = Tokens.Space.x6, inner = Tokens.Space.x12
            let onRight = root?.sidebarOnRight == true
            if local.y >= 0, local.y <= container.bounds.height,
               local.x > -(onRight ? inner : outer), local.x < container.bounds.width + (onRight ? outer : inner) {
                // The sidebar's very edge and just past it, clear of the icons and close buttons in the rows.
                let zone = Tokens.Space.x2
                var side = local.x < zone ? -1 : local.x > container.bounds.width - zone ? 1 : nil
                // Out over the page while it offers to open the page there, the page's offer is what's meant.
                let overPage = onRight ? local.x < 0 : local.x > container.bounds.width
                if overPage, root?.splitDropHint.isShowing == true { side = nil }
                // Only once the pointer has been away from the edges, so a row picked up near one doesn't flip at once.
                if side == nil { edgeArmed = true }
                edge = edgeArmed ? side : nil
            }
        } else if screenPoint == nil {
            edgeArmed = false
        }
        guard edge != edgeDirection else { return }
        edgeDirection = edge
        edgeWork?.cancel()
        if let edge { scheduleEdgeFlip(edge) }
    }

    /// Flips to the neighboring space after a short hold at the edge, and keeps flipping while held.
    private func scheduleEdgeFlip(_ direction: Int) {
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.edgeDirection == direction, let manager = self.manager else { return }
                let spaces = manager.listedSpaces
                guard let index = spaces.firstIndex(where: { $0.id == manager.currentSpaceID }), spaces.indices.contains(index + direction) else { return }
                self.delegate?.listSwitchSpaceDuringDrag(spaces[index + direction].id)
                self.scheduleEdgeFlip(direction)
            }
        }
        edgeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func dragMoved(to event: NSEvent) {
        guard var drag, let window else { return }
        // A wheel or trackpad step moves the list under the pointer, not the pointer. It has its own path.
        if event.type == .scrollWheel {
            dragScrolled(event)
            return
        }
        lastDragWindowPoint = event.locationInWindow
        lastDragEvent = event
        let wheelRecent = CACurrentMediaTime() < scrollQuietUntil
        moveTick &+= 1
        #if DEBUG
        let moveStarted = CACurrentMediaTime(), moveStartedCPU = SidebarDragTiming.threadTime()
        defer {
            SidebarDragTiming.moved(CACurrentMediaTime() - moveStarted, cpu: SidebarDragTiming.threadTime() - moveStartedCPU)
        }
        #endif
        let mouse = window.convertPoint(toScreen: event.locationInWindow)
        drag.copy.follow(mouse)
        let hit = Self.list(at: mouse)
        let inWindow = Self.window(at: mouse) === window.windowController
        // One page alone can split a favorite. A picked page set only lands as favorite cards.
        let favoriteSplit = drag.together.count == 1 ? Self.rowPage(drag.item) : nil

        // Another window's list shows where the row would land there: a tab, a pinned page, a favorite or a picked
        // folder, among its pinned rows or its tabs. Over its favorites grid, a page or tab is taken as a favorite
        // there. Only where it would be taken: neither window private, as the drop itself asks.
        let folderCarried = if case .folder = drag.item { true } else { false }
        let groupCarried = if case .tabGroup = drag.item { true } else { false }
        let takesPinned = drag.item.canBeFavorite || folderCarried || groupCarried
        if let (controller, list) = hit, list !== self, takesPinned,
           manager?.isPrivate == false, !controller.tabManager.isPrivate {
            let targetPoint = controller.window?.convertPoint(fromScreen: mouse) ?? .zero
            let overTargetFavorites = drag.canLandOnGrid && controller.listDragOverFavorites(at: targetPoint, carrying: favoriteSplit)
            if overTargetFavorites {
                externalTarget?.externalHover(at: nil)
                externalTarget = nil
                drag.externalDrop = nil
                drag.externalFavorite = controller
                self.drag?.externalDrop = nil
                self.drag?.externalFavorite = controller
            } else {
                // Off the cards: the row they reserved for the first favorite goes with the pointer, so a drop
                // elsewhere in this window leaves no empty frame behind.
                drag.externalFavorite?.clearCardDropTargets()
                drag.externalFavorite = nil
                self.drag?.externalFavorite = nil
                if externalTarget !== list { externalTarget?.externalHover(at: nil) }
                externalTarget = list
                let overGrid = !drag.canLandOnGrid && list.favoritesGrid(at: targetPoint) != nil
                let target = list.externalHover(at: overGrid ? nil : mouse, allowsPinned: takesPinned,
                                                allowsTabs: drag.together.count > 1 || !folderCarried, carrying: drag.item)
                drag.externalDrop = target
                self.drag?.externalDrop = target
                drag.externalRefused = list.externalRefused
                self.drag?.externalRefused = list.externalRefused
            }
        } else if externalTarget != nil || drag.externalFavorite != nil {
            externalTarget?.externalHover(at: nil)
            externalTarget = nil
            drag.externalDrop = nil
            drag.externalFavorite?.listDragOverFavorites(at: nil, carrying: nil)
            drag.externalFavorite = nil
            self.drag?.externalDrop = nil
            self.drag?.externalFavorite = nil
        }

        // Over this window's favorites grid: a bar shows where it would go there, and the list's line goes. The pinned
        // section's own strip, from the space's name down, is not the grid: a page dropped in the gap under the name
        // goes at the top of Pinned, where the line says, even when the grid is empty and its band reaches down here.
        let windowPoint = window.convertPoint(fromScreen: mouse)
        let overFavorites = delegate?.listDragOverFavorites(at: drag.canLandOnGrid && inWindow ? windowPoint : nil, carrying: favoriteSplit) ?? false
        if overFavorites, !wasOverFavorites { tapForTarget() }
        wasOverFavorites = overFavorites

        // Over this window's page (not the sidebar): offer to open the tab or pinned page beside it.
        if drag.item.canBeFavorite {
            delegate?.listDragOverPage(at: hit == nil && inWindow ? window.convertPoint(fromScreen: mouse) : nil, item: drag.item)
        }

        var section: Section? = nil
        var index = drag.targetIndex
        var candidate: SplitDrop?
        let oldCandidate = splitCandidate
        let overGrid = overFavorites || (!drag.canLandOnGrid && favoritesGrid(at: windowPoint) != nil)
        if hit?.1 !== self || overGrid { drag.leftList = true }
        var drop: SidebarDrop?
        if !edgeTicking {
            if hit?.1 === self, !overGrid, !wheelRecent { edgeScroller?.follow(windowPoint) } else { edgeScroller?.stop() }
        }
        if let (_, list) = hit, list === self, !overGrid {
            if !wheelRecent, !edgeTicking { autoscroll(with: event) }
            var point = convert(windowPoint, from: nil)
            if drag.leftList { drag.grabX = point.x; drag.leftList = false }
            if !wheelRecent, !edgeTicking {
                // The edge's step moves the tree under the pointer. Read the point and the rows again after it, or the
                // move aims at the row that was there before the list moved.
                if scrollDuringDrag(at: point) {
                    point = convert(windowPoint, from: nil)
                }
            }
            lastDragPoint = point
            // In the folded column a move right sets nothing in; a step left still takes a row out a level.
            drag.pointX = iconOnly ? min(point.x, drag.grabX) : point.x
            // One target for the pointer: a folder row's middle takes the drop whole, a tab row's offers a split, and
            // the edges of a row are gaps. A page or tab goes in a folder it rests on, or into a folder at the gap it
            // aims at. A folder stays among the pinned rows, wherever the pointer is.
            // Above the space's name is the favorites grid, whose tile sits under the address: no pinned line there.
            let pinned = isInPinnedSection(windowPoint) ? pinnedDrop(at: point, dragging: drag) : nil
            let overCarried = isInPinnedSection(windowPoint) && drag.snapshot.takesNothing(at: point)
            if let pinned {
                // The drop is the row it aims at, taken whole or at a gap: the drop uses this exactly.
                drop = pinned
                section = .bookmarks
                index = pinned.index
            } else if overCarried {
                // The pointer is over the rows that are moving, or a gap inside them: nothing takes the drop, and no
                // line shows. Without this, the fallback below would put the row back at the end of the list.
                section = nil
            } else if let tabs = tabDrop(at: point, dragging: drag) {
                drop = tabs
                section = .tabs
                index = tabs.index
            } else {
                (section, index) = reorderTarget(pointerY: point.y, dragging: drag)
            }
            let folderHit: UUID? = if case .onto(.folder(let id))? = drop?.place { id } else { nil }
            let groupHit = groupTarget(of: drop, dragging: drag.item)
            if folderHit != drag.folderTarget || groupHit != drag.groupTarget {
                drag.folderTarget = folderHit
                drag.groupTarget = groupHit
                showFolderTarget(folderHit ?? groupHit)
            }
            // Resting on a shut folder opens it, so the pointer can then go in among its children and aim at a gap
            // there. A move off the row puts the wait away.
            if let folderHit, Library.shared.folder(folderHit)?.isOpen == false {
                if springFolderID != folderHit {
                    springFolder?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, self.drag?.folderTarget == folderHit else { return }
                            self.delegate?.listSetFolderOpen(folderHit, true)
                            // The list leaves a library change alone while a drag runs, so it is rebuilt here: the
                            // folder's children show, and the target is resolved again at the pointer.
                            self.refreshDuringDrag()
                            if let point = self.lastDragPoint, var live = self.drag,
                               let drop = self.pinnedDrop(at: point, dragging: live) {
                                live.drop = drop
                                live.targetSection = drop.section
                                live.targetIndex = drop.index
                                live.folderTarget = nil
                                live.groupTarget = nil
                                self.drag = live
                                self.showFolderTarget(nil)
                                self.placeLine()
                            }
                        }
                    }
                    springFolder = work
                    springFolderID = folderHit
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
                }
            } else if springFolder != nil {
                springFolder?.cancel()
                springFolder = nil
                springFolderID = nil
            }
            if folderHit == nil, groupHit == nil, drag.together.count == 1 {
                // On a row's middle: offer to open the two side by side, the line out of the way. On its edges, and
                // anywhere on it for a picked set: the line shows where it would go.
                candidate = splitTarget(pointer: point, dragging: drag.item, drop: drop)
            }
        } else if drag.folderTarget != nil || drag.groupTarget != nil {
            drag.folderTarget = nil
            drag.groupTarget = nil
            showFolderTarget(nil)
        }

        if candidate != splitCandidate {
            splitCandidate = candidate
            splitWork?.cancel()
            if let active = drag.splitTarget, let candidate, active.id == candidate.id {
                // Already offered on this row: switching halves is immediate.
                drag.splitTarget = candidate
                self.drag = drag
                showSplitTarget(candidate)
            } else {
                drag.splitTarget = nil
                self.drag = drag
                showSplitTarget(nil)
                if let candidate {
                    let work = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, self.drag != nil, self.splitCandidate == candidate else { return }
                            // A move of its own, so the offer that waited can tap even if the move that began it did.
                            self.moveTick &+= 1
                            self.showSplitTarget(candidate)
                        }
                    }
                    splitWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
                }
            }
            guard let refreshed = self.drag else { return }
            drag = refreshed
        }

        carryToEdge(at: mouse)

        // Holding over another space's dot opens that space, so you can drop it in place there. Let go on a dot,
        // it goes into that space, shown or not.
        let hovered = delegate?.listDragHoverSpace(at: window.convertPoint(fromScreen: mouse))
        if hovered != drag.hoverSpace {
            springWork?.cancel()
            if let hovered, hovered != manager?.currentSpaceID {
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.drag?.hoverSpace == hovered else { return }
                        self.delegate?.listSwitchSpaceDuringDrag(hovered)
                    }
                }
                springWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
            }
            if hovered != nil { tapForTarget() }
        }
        drag.hoverSpace = hovered
        // On the space dots it's going to a space, not to a place in this list: no line meanwhile.
        if hovered != nil { section = nil; drop = nil }
        // Crossing between pinned tabs and tabs is a different kind of place: a tap says so.
        if let section, let old = drag.targetSection, section != old { tapForTarget() }
        // Nothing it would land on has changed: the line, the highlight and the line's place all stay as they are.
        // A split offer that came or went hides or shows the line too.
        let targetChanged = section != drag.targetSection || index != drag.targetIndex || drop != drag.drop
            || splitCandidate != oldCandidate
        drag.targetSection = section
        drag.targetIndex = index
        drag.drop = drop
        self.drag = drag
        if targetChanged {
            SidebarDragTiming.targetChanged()
            placeLine()
        }
    }

    /// A wheel or trackpad step during a drag: the list moves under the pointer by that much, and the line and the
    /// drop are read again where the pointer now sits. The pointer and the carried copy stay put.
    private func dragScrolled(_ event: NSEvent) {
        dragScrolled(by: DragScroll.step(for: event))
    }

    private func dragScrolled(by delta: CGFloat) {
        guard delta != 0, let window, var drag else { return }
        let windowPoint = lastDragWindowPoint ?? window.mouseLocationOutsideOfEventStream
        // Over another window's sidebar, the wheel scrolls that window's list or grid, and its line follows.
        let mouse = window.convertPoint(toScreen: windowPoint)
        if let (_, list) = Self.list(at: mouse), list !== self {
            if let moved = list.externalScroll(by: delta) {
                drag.externalDrop = moved
                self.drag?.externalDrop = moved
            }
            cancelEdgeAutoscroll()
            return
        }
        // The cards are their own scroll view and their own drop target: over them the wheel scrolls that grid, and
        // the list underneath does not move.
        let favoriteSplit = drag.together.count == 1 ? Self.rowPage(drag.item) : nil
        let overCards = drag.canLandOnGrid && delegate?.listDragOverFavorites(at: windowPoint, carrying: favoriteSplit) == true
        if overCards || favoritesGrid(at: windowPoint) != nil {
            if let grid = favoritesGrid(at: windowPoint) { scrollGrid(grid, by: delta) }
            if overCards { _ = delegate?.listDragOverFavorites(at: windowPoint, carrying: favoriteSplit) }
            cancelEdgeAutoscroll()
            return
        }
        guard let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView
        let limit = max(0, bounds.height - clip.bounds.height)
        let y = DragScroll.offset(current: clip.bounds.origin.y, delta: delta, limit: limit)
        guard y != clip.bounds.origin.y else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        scroll.reflectScrolledClipView(clip)
        cancelEdgeAutoscroll()
        // The same resolve as a move to where the pointer is, so splits, shut folders and the carried rows act alike.
        if let last = lastDragEvent { dragMoved(to: last) }
    }

    /// The cards' grid under a window point, this window's favorites or the pinned tiles below them: the two are one
    /// scroll view, and either takes the wheel away from the list.
    func favoritesGrid(at windowPoint: NSPoint) -> FavoritesView? {
        guard let window, let controller = window.windowController as? BrowserWindowController else { return nil }
        for sidebar in [controller.sidebar, controller.edgeSidebar].compactMap({ $0 }) {
            for grid in [sidebar.favorites, sidebar.pinnedTiles] {
                guard grid.window === window, !grid.isHiddenOrHasHiddenAncestor else { continue }
                // The grid's own part of its scroll view: the favorites' row above the pinned tiles, or the tiles'
                // own rows. A point anywhere else is the list's.
                let shown = grid.convert(grid.visibleRect.intersection(grid.ownArea), to: nil)
                if shown.contains(windowPoint) { return grid }
            }
        }
        return nil
    }

    /// A step of the cards' own scroll view, which starts a little above its first row for a corner ×.
    private func scrollGrid(_ grid: FavoritesView, by delta: CGFloat) {
        guard let scroll = grid.enclosingScrollView else { return }
        let clip = scroll.contentView
        let top = scroll.contentInsets.top
        let limit = max(-top, (scroll.documentView ?? grid).bounds.height - clip.bounds.height)
        let y = min(max(clip.bounds.origin.y - delta, -top), limit)
        guard abs(y - clip.bounds.origin.y) > 0.01 else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        scroll.reflectScrolledClipView(clip)
    }

    /// Wheel input wins over the edge's own scroll while it is coming. After 0.3 seconds of quiet the edge takes over
    /// again if the pointer is still near it.
    private func cancelEdgeAutoscroll() {
        edgeScroller?.stop()
        outsideScroller?.stop()
        scrollQuietWork?.cancel()
        scrollQuietUntil = CACurrentMediaTime() + 0.3
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.scrollQuietUntil = 0
                guard self.drag != nil else { self.outsideScrolled(); return }
                guard let last = self.lastDragEvent else { return }
                self.dragMoved(to: last)
            }
        }
        scrollQuietWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// The edge's frame step has moved the list: the drop is read again where the pointer is, as a move there reads it.
    private func edgeScrolled() {
        guard drag != nil, let last = lastDragEvent else { edgeScroller?.stop(); return }
        edgeTicking = true
        defer { edgeTicking = false }
        dragMoved(to: last)
    }

    /// After a cross-window scroll the target window's own scroll view has moved. Its line is read again at the
    /// pointer, and the window carrying the row reads that same drop at the release.
    func externalScrolled(_ event: NSEvent) {
        guard drag == nil, DragScroll.step(for: event) != 0, let last = lastExternalHover, let point = last.point else { return }
        // The scroll view moves after this event; the line is read once it has.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.drag == nil else { return }
                self.externalHover(at: point, allowsPinned: last.allowsPinned, allowsTabs: last.allowsTabs,
                                   carrying: last.carrying, joining: last.joining, leaving: last.leaving,
                                   nestX: last.nestX)
            }
        }
    }

    /// A wheel or trackpad step from a drag in another window: this window's list or card grid scrolls by it, and its
    /// line is read again at the pointer. Returns the drop, so the carrying window reads the same one at the release.
    @discardableResult
    func externalScroll(by delta: CGFloat) -> SidebarDrop? {
        guard drag == nil, delta != 0, let last = lastExternalHover, let point = last.point, let window else { return nil }
        let windowPoint = window.convertPoint(fromScreen: point)
        if let grid = favoritesGrid(at: windowPoint) {
            scrollGrid(grid, by: delta)
        } else if let scroll = enclosingScrollView {
            let clip = scroll.contentView
            let limit = max(0, bounds.height - clip.bounds.height)
            let y = DragScroll.offset(current: clip.bounds.origin.y, delta: delta, limit: limit)
            guard y != clip.bounds.origin.y else { return nil }
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
            scroll.reflectScrolledClipView(clip)
        } else {
            return nil
        }
        cancelEdgeAutoscroll()
        return externalHover(at: point, allowsPinned: last.allowsPinned, allowsTabs: last.allowsTabs,
                             carrying: last.carrying, joining: last.joining, leaving: last.leaving,
                             nestX: last.nestX)
    }

    /// Something from outside the list held near its top or bottom: the list scrolls that way under it, faster nearer
    /// the edge, as it does for its own rows. Not over a card grid, and not right after a wheel's step.
    private func scrollForOutside(at screenPoint: NSPoint?) {
        guard let screenPoint, drag == nil, let window, CACurrentMediaTime() >= scrollQuietUntil,
              case let point = window.convertPoint(fromScreen: screenPoint), favoritesGrid(at: point) == nil else {
            outsideScroller?.stop()
            return
        }
        if outsideScroller == nil {
            outsideScroller = enclosingScrollView.map { TouchAutoscroll(scroll: $0) { [weak self] _ in self?.outsideScrolled() } }
        }
        outsideScroller?.follow(point)
    }

    /// The list moved under it: its line is read again where the pointer is.
    private func outsideScrolled() {
        guard drag == nil, let last = lastExternalHover, let point = last.point else { outsideScroller?.stop(); return }
        externalHover(at: point, allowsPinned: last.allowsPinned, allowsTabs: last.allowsTabs,
                      carrying: last.carrying, joining: last.joining, leaving: last.leaving,
                      nestX: last.nestX)
    }

    /// Ends a drag: let go at a point on screen, or called off with Esc (nil), changing nothing. The copy lands on
    /// the row in its new place, or back on the row it came from.
    private func endDrag(released mouse: NSPoint?) {
        guard var drag else { return }
        let external = externalTarget
        let externalFavorite = drag.externalFavorite
        // Held still over another window's list, its line has moved on as that list scrolled.
        if let external, drag.externalDrop != nil { drag.externalDrop = external.externalDropTarget }
        self.drag = nil
        externalTarget = nil
        external?.externalHover(at: nil)
        showFolderTarget(nil)
        hideLine()
        springWork?.cancel()
        springFolder?.cancel()
        springFolder = nil
        springFolderID = nil
        lastDragPoint = nil
        lastDragWindowPoint = nil
        lastDragEvent = nil
        scrollQuietWork?.cancel()
        scrollQuietWork = nil
        scrollQuietUntil = 0
        edgeScroller?.stop()
        edgeScroller = nil
        carryToEdge(at: nil)
        splitWork?.cancel()
        splitCandidate = nil
        lastSplitTarget = nil
        wasOverFavorites = false
        for view in rows.values { (view as? TabRowView)?.splitDropSide = nil }

        var landing: NSView?
        if let mouse {
            landing = drop(settled(drag), at: mouse, into: external)
        } else {
            delegate?.listDragEnded()
            if let manager, manager.currentSpaceID != drag.originSpace { delegate?.listSwitchSpaceDuringDrag(drag.originSpace) }
            landing = drag.view
        }
        externalFavorite?.clearCardDropTargets()
        delegate?.listDropFinished()
        reload(animated: true)
        // Only while it's still a row: one set aside by the reload stays hidden.
        if rows.values.contains(where: { $0 === drag.view }) { drag.view.isHidden = false }
        for item in drag.faint { rows[item]?.alphaValue = 1 }
        layoutSubtreeIfNeeded()
        drag.copy.land(on: landing)
        clearPickedCards?()
        // A drop that landed lets the row marks go; a drag called off keeps them, as Finder does.
        if mouse != nil { clearMarks() }
        syncHover()
    }

    /// The drag with its place read again in the list as it is now. Rows that came or went while it was carried (a live
    /// folder's, sync's, a tab that closed itself) aren't shown until it ends, and its indexes were counted without them.
    private func settled(_ drag: DragState) -> DragState {
        guard let drop = drag.drop else { return drag }
        var drag = drag
        items = buildItems()
        shownLayout = frames(for: items)
        switch drop.section {
        case .bookmarks:
            drag.drop = drag.snapshot.settled(drop, in: dragSnapshot(carrying: drag.item, carried: drag.carried))
        case .tabs:
            let now = tabSnapshot(carrying: drag.item, carried: drag.carried, alone: drag.together.count == 1)
            let settled = drag.tabSnapshot.settled(drop, in: now)
            drag.originIndex += settled.index - drop.index
            drag.tabSnapshot = now
            drag.drop = settled
        }
        return drag
    }

    /// Whether a point (in the window) is in the pinned section: at or below the space's name as it shows now. Above
    /// the name is the favorites grid, whose tile sits under the address, even when the list is scrolled.
    private func isInPinnedSection(_ windowPoint: NSPoint) -> Bool {
        guard let header = shownFrames[.header], isAboveGoal?(windowPoint) != true else { return false }
        var top = convert(header, to: nil).maxY
        // Scrolled down, the name is above the list's visible top, behind the favorites: the section starts there.
        if let clip = enclosingScrollView?.contentView { top = min(top, clip.convert(clip.bounds, to: nil).maxY) }
        return windowPoint.y <= top
    }

    /// Drags the list along while the pointer comes near its top or bottom, before AppKit's own edge scroll starts: by
    /// the space's name the list is already moving, so the top of Pinned is easy to reach in a crowded section.
    /// A row is no exception: the top edge has no clear margin once the list has scrolled down.
    /// Whether it moved.
    @discardableResult
    private func scrollDuringDrag(at point: NSPoint) -> Bool {
        guard let scroll = enclosingScrollView else { return false }
        let clip = scroll.contentView
        let visible = convert(clip.bounds, from: clip)
        let near: CGFloat = 44, step: CGFloat = 7
        let top = point.y < visible.minY + near
        let bottom = point.y > visible.maxY - near
        guard top || bottom else { return false }
        let limit = max(0, bounds.height - visible.height)
        let y = max(0, min(clip.bounds.origin.y + (top ? -step : step), limit))
        guard abs(y - clip.bounds.origin.y) > 0.01 else { return false }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        scroll.reflectScrolledClipView(clip)
        return true
    }

    /// Whether a point in this list's window is in the pinned section, at or below the space's name. A window carrying
    /// something here asks before the favorites grid gets the point.
    func isPointInPinnedSection(_ windowPoint: NSPoint) -> Bool { isInPinnedSection(windowPoint) }

    /// Whether a point in the window is over where the list is gliding to, though the list still covers it.
    var isAboveGoal: ((NSPoint) -> Bool)?

    /// The target the external line shows, for the window carrying the row: it lands at the same index and folder the
    /// line drew, not at a second reading of the release point.
    var externalDropTarget: SidebarDrop? { externalDrop }

    /// The rows as the sidebar draws them, for ordering a picked set.
    func itemOrder() -> [SidebarItem] { items }

    #if DEBUG
    /// What the held drag carries, in the order it will land.
    func debugDragTogether() -> [SidebarItem] { drag?.together ?? [] }

    /// The count the carried deck shows while the drag is held.
    func debugDragBadgeTotal() -> Int? { drag?.copy.stackTotal }

    /// The insertion line in the window's top-left points, to compare with a row's own frame.
    func debugInsertionLineInWindow() -> NSRect? {
        guard debugInsertionLine != nil, let window else { return nil }
        return insertionLine.convert(insertionLine.bounds, to: nil).flippedIn(window)
    }

    /// The external line's own state, for a script: the drop another window's row resolved, and the line it drew or why
    /// it is hidden.
    func debugExternalState() -> String {
        var out: [String] = []
        out.append("external=\(external.map { "\($0.section == .bookmarks ? "bookmarks" : "tabs")/\($0.index)" } ?? "none")")
        if let drop = externalDrop {
            out.append("section=\(drop.section == .bookmarks ? "bookmarks" : "tabs") index=\(drop.index) folder=\(drop.folder?.uuidString ?? "nil")")
            switch drop.place {
            case .gap(let above, let below, let depth):
                out.append("place=gap above=\(above.map { String(describing: $0) } ?? "nil") below=\(below.map { String(describing: $0) } ?? "nil") depth=\(depth)")
            case .onto(let item):
                out.append("place=onto \(item)")
            }
            let line = externalPinnedSnapshot?.line(for: drop, rowGap: rowGap) ?? externalSnapshot?.line(for: drop, rowGap: rowGap)
            out.append("line=\(line.map { "\($0.y)/\($0.depth)" } ?? "none")")
        } else {
            out.append("drop=none")
        }
        out.append("hidden=\(insertionLine.isHidden) frame=\(NSStringFromRect(insertionLine.frame))")
        return out.joined(separator: " ")
    }
    #endif

    /// Cards use grid order followed by the rows top to bottom. Rows alone keep their pick order.
    func sidebarOrdered(_ picked: [SidebarItem]) -> [SidebarItem] {
        var remaining = picked
        var result: [SidebarItem] = []
        func take(_ item: SidebarItem) {
            guard let at = remaining.firstIndex(of: item) else { return }
            result.append(remaining.remove(at: at))
        }
        var view: NSView? = self
        while let current = view, !(current is SidebarView) { view = current.superview }
        if let sidebar = view as? SidebarView {
            for id in sidebar.favorites.tileIDs { take(.bookmark(id)) }
            for id in sidebar.pinnedTiles.tileIDs { take(.bookmark(id)) }
        }
        guard !result.isEmpty else { return picked }
        for item in items { take(item) }
        return result + remaining
    }

    /// The carried rows as cards: every tab brings the tabs nested under it, each as a card of its own.
    private func cardLandingRows(_ items: [SidebarItem]) -> [SidebarItem] {
        guard let manager else { return items }
        var rows: [SidebarItem] = []
        var seen = Set<SidebarItem>()
        for item in items {
            if case .tab(let id) = item, let tab = manager.tab(with: id) {
                for row in [tab] + manager.nestedTabs(under: tab) {
                    let card = SidebarItem.tab(row.id)
                    if seen.insert(card).inserted { rows.append(card) }
                }
            } else if seen.insert(item).inserted {
                rows.append(item)
            }
        }
        return rows
    }

    private func drop(_ drag: DragState, at mouse: NSPoint, into external: SidebarListView?) -> NSView? {
        guard let manager else { return nil }
        // Whatever it's over has had its say once the drop is done: nothing stays lit for it.
        defer { delegate?.listDragEnded() }
        if !drag.canLandOnGrid, let (_, list) = Self.list(at: mouse), let window = list.window,
           list.favoritesGrid(at: window.convertPoint(fromScreen: mouse)) != nil { return nil }
        // The pinned place the pointer resolved to, made once for this drop: its index and folder are used exactly.
        let pinned = drag.drop
        // Whole tab group (#209) carried: its tabs move with it.
        let groupID: UUID? = if case .tabGroup(let id) = drag.item { id } else { nil }
        let groupTabs = groupID.map(manager.tabs(inGroup:)) ?? []
        let tab: Tab? = { if case .tab(let id) = drag.item { manager.tab(with: id) } else { nil } }() ?? groupTabs.first

        // A picked set of pinned rows let go over another window whose space is empty: the whole set moves to that
        // space's Pinned. An empty space has no row for the line to resolve, so the hover can leave no target at all.
        // This reads the release point directly, before any row offer can take the drop.
        let pickedForWindow = drag.together
        let pinnedOnlyForWindow = pickedForWindow.allSatisfy { if case .tab = $0 { false } else { true } }
        if pinnedOnlyForWindow, pickedForWindow.count > 1, drag.externalDrop == nil,
           !pickedForWindow.contains(where: { if case .tabGroup = $0 { true } else { false } }),
           let (controller, list) = Self.list(at: mouse), list !== self,
           controller.tabManager !== manager,
           let source = window?.windowController as? BrowserWindowController,
           Library.shared.bookmarks(in: controller.tabManager.currentSpaceID).isEmpty,
           Library.shared.folders(in: controller.tabManager.currentSpaceID).isEmpty,
           !controller.sidebar.favorites.isDropTarget,
           !controller.pinnedTilesTakeDrop {
            return controller.listMovePinnedSetToWindow(pickedForWindow, from: source)
        }

        // Onto the middle of a tab's or pinned page's row: the two open side by side, or the page joins the split
        // there. The result takes the kind of the row it was dropped on, so it shows once.
        if let split = drag.splitTarget, let page = Self.rowPage(drag.item) {
            let onto: SidebarItem = manager.tab(with: split.id) == nil ? .bookmark(split.id) : .tab(split.id)
            if let target = Self.rowPage(onto) { delegate?.listDropOnMiddle(page, onto: target, onRight: split.onRight) }
            if let tab { return landingView(for: tab) }
            return rows[onto]
        }

        // Onto another window's card grids: a tab moves to that window first, then becomes the card or the pinned
        // page its grid showed. A pinned page or a favorite is every window's already and takes the grid directly.
        if let target = drag.externalFavorite, drag.canLandOnGrid,
           let source = window?.windowController as? BrowserWindowController, target.tabManager !== manager {
            let cards = cardLandingRows(drag.together)
            if cards.count > 1 {
                if target.sidebar.favorites.isDropTarget,
                   target.listFavoritePickedInWindow(cards, from: source) {
                    target.listDragOverFavorites(at: nil, carrying: nil)
                    return nil
                }
                if target.pinnedTilesTakeDrop,
                   target.listPinPickedInWindowToTiles(cards, from: source) {
                    target.listDragOverFavorites(at: nil, carrying: nil)
                    return nil
                }
            }
            if let tab {
                if target.sidebar.favorites.isDropTarget,
                   target.listFavoriteTabInWindow(tab, controller: source) {
                    target.listDragOverFavorites(at: nil, carrying: nil)
                    return nil
                }
                if target.pinnedTilesTakeDrop,
                   target.listPinTabInWindowToTiles(tab, from: source) {
                    target.listDragOverFavorites(at: nil, carrying: nil)
                    return nil
                }
            }
            // A pinned page over another window's pinned tiles: brought to that window's space, then pinned at the
            // bar or beside the tile whose middle it took.
            if case .bookmark(let id) = drag.item, target.pinnedTilesTakeDrop {
                return delegate?.listMovePinnedToWindow(id, controller: target, to: nil, at: mouse)
            }
            if target.listDropOnFavorites(cards, dragged: drag.item, from: source) {
                target.listDragOverFavorites(at: nil, carrying: nil)
                return nil
            }
        }

        // Onto the favorites grid, picked rows and all. Above the space's name is the grid; the name and below are Pinned.
        let windowPoint = window?.convertPoint(fromScreen: mouse) ?? mouse
        if drag.canLandOnGrid, !isInPinnedSection(windowPoint),
           delegate?.listDropOnFavorites(drag.together, dragged: drag.item) == true {
            if let tab { return landingView(for: tab) }
            if case .bookmark(let id) = drag.item { return delegate?.listFavoriteTile(for: id) }
            return nil
        }

        // Onto this window's page: open it in split view beside what's showing.
        if Self.list(at: mouse) == nil, Self.window(at: mouse) === window?.windowController, delegate?.listDropOnPage(drag.item) == true {
            return nil
        }

        // Picked tabs go along to another window, and so do the tabs nested under the one carried. Pinned pages are
        // every window's already.
        let movingTabIDs = Set(drag.together.compactMap { item -> UUID? in if case .tab(let id) = item { id } else { nil } }
            + drag.carried.compactMap { item -> UUID? in if case .tab(let id) = item { id } else { nil } })
        let tabs = groupID != nil ? groupTabs : manager.currentTabs.filter { movingTabIDs.contains($0.id) }

        // Into another window's sidebar, where its line showed: the target that line came from, not a second reading
        // of the release point. A row that drifted a point at the end still lands where the line said. The drag's own
        // order is the sidebar's, and nested tabs ride with their parent.
        let picked = drag.together
        let folderItem = if case .folder = drag.item { true } else { false }
        // Over a live folder there: back to its row.
        if external != nil, drag.externalRefused { return shownSpaceID == drag.originSpace ? drag.view : nil }
        if let externalList = external, let target = drag.externalDrop,
           let controller = externalList.window?.windowController as? BrowserWindowController,
           controller.tabManager !== manager,
           let source = window?.windowController as? BrowserWindowController {
            let groupPicked = picked.contains { if case .tabGroup = $0 { true } else { false } }
            if let groupID, picked.count == 1 {
                // A group goes over as one group among the tabs, or as one folder among the pinned rows.
                return controller.takeGroup(groupID, from: source, to: target, at: mouse)
            }
            if groupPicked {
                // A picked set with a group in it: the group stays whole and the other rows land around it.
                return controller.listMovePickedWithGroupToWindow(picked, around: drag.item, to: target, from: source)
            }
            if picked.count > 1 || (folderItem && target.section == .bookmarks) {
                // A picked set, or one folder into Pinned: every row lands in the one place the line showed, one
                // change. A lone folder over another window's Tabs does nothing, as on main.
                return controller.listMovePickedToWindow(picked, around: drag.item, to: target, from: source)
            }
            if let tab {
                if target.section == .bookmarks {
                    // The tab and every tab nested under it, in list order: they all come over and pin.
                    return controller.listPinTabToWindow(tabs, from: source, at: target)
                }
                if target.section == .tabs,
                   delegate?.listMoveToWindow(tabs, controller: controller, index: target.index,
                                             joining: target.group, under: target.folder) == true {
                    return externalList.row(for: tab)
                }
            }
        }
        // Same, for a tab whose target has no tab rows to resolve: the old reading, as the line was drawn.
        if let tab, let externalList = external, let (controller, list) = Self.list(at: mouse), list === externalList,
           controller.tabManager !== manager,
           delegate?.listMoveToWindow(tabs, controller: controller, index: list.dropIndex(at: mouse), joining: nil) == true {
            return list.row(for: tab)
        }
        // A picked set of pinned rows over another window whose space has nothing for the line to resolve: the whole
        // set still has a place, this space's Pinned. It moves there even when the hover produced no drop.
        let groupInSet = picked.contains { if case .tabGroup = $0 { true } else { false } }
        let pinnedOnly = picked.allSatisfy { if case .tab = $0 { false } else { true } } && !groupInSet
        if drag.externalDrop == nil, picked.count > 1, pinnedOnly,
           let externalList = external ?? Self.list(at: mouse)?.1,
           let controller = externalList.window?.windowController as? BrowserWindowController,
           controller.tabManager !== manager,
           let source = window?.windowController as? BrowserWindowController {
            return controller.listMovePinnedSetToWindow(picked, from: source)
        }
        if case .bookmark(let id) = drag.item, let externalList = external,
           let (controller, list) = Self.list(at: mouse), list === externalList, controller.tabManager !== manager {
            // Nil while that window asks first: nothing below may move the page meanwhile.
            return delegate?.listMovePinnedToWindow(id, controller: controller, to: drag.externalDrop, at: mouse)
        }

        // Onto another window's page, tabs go into that window; somewhere that isn't any Zigzag window, the item opens
        // in a new window there: tabs move to it, and a pinned page, carried alone, stays on its row.
        if let page = tab.map({ TabManager.RowPage.tab($0.id) }) ?? Self.rowPage(drag.item), tab != nil || picked.count == 1,
           Self.window(at: mouse) !== window?.windowController, delegate?.listDropOutside(page, tabs: tabs, group: groupID, at: mouse) == true {
            return tab == nil ? rows[drag.item] : nil
        }

        // Onto a space's dot: into that space, whichever one is showing. Several picked rows are one change, and a
        // tab takes the tabs nested under it with it, as it does into another window.
        if let space = drag.hoverSpace {
            let oneTab: Bool = if picked.count == 1, case .tab = picked[0] { true } else { false }
            if picked.count > 1 || oneTab {
                delegate?.listMovePickedToSpace(picked, spaceID: space, from: drag.originSpace,
                                                at: oneTab ? 0 : Int.max, select: oneTab,
                                                expandingRuns: !drag.explicitPick)
                return nil
            }
            for item in drag.together {
                switch item {
                case .tab(let id):
                    if let tab = manager.tab(with: id), tab.spaceID != space {
                        if manager.hasNestedTabs(tab) {
                            delegate?.listMovePickedToSpace([.tab(id)], spaceID: space, from: drag.originSpace,
                                                            at: 0, select: false, expandingRuns: !drag.explicitPick)
                        } else {
                            delegate?.listMove(.tab(id), to: .tabs, folder: nil, at: TabManager.ItemLanding(space: space, index: 0))
                        }
                    }
                case .bookmark(let id):
                    if Library.shared.spaceID(ofBookmark: id) != space { delegate?.listMove(.pinned(id), to: .pinned, folder: nil, at: TabManager.ItemLanding(space: space)) }
                case .folder(let id):
                    if !Library.shared.folders(in: space).contains(where: { $0.id == id }) { delegate?.listMoveFolder(id, to: Int.max, in: space, parent: nil) }
                case .tabGroup(let id):
                    if groupTabs.first?.spaceID != space { delegate?.listMoveGroup(id, to: Int.max, in: space) }
                default: break
                }
            }
            return nil
        }

        let space = manager.currentSpaceID
        // Onto a group row in this space: tabs go in after its last. A drop from another space takes the group with
        // the whole run below, so the tabs are the picked set, not this list's rows. A pinned page is not a tab: its
        // gap in `tabDrop` carries the group, and `place` takes it there, so it falls through instead of stopping here.
        if let group = drag.groupTarget, drag.originSpace == space, !tabs.isEmpty {
            delegate?.listAddToGroup(tabs, group: group)
            return tab.map(landingView(for:)) ?? rows[drag.item]
        }

        // Nowhere new: back to its row, if that's on show. (Asked of this drag: the list's own has ended by now.)
        guard let section = drag.targetSection, section == .tabs || pinned != nil else {
            return shownSpaceID == drag.originSpace ? drag.view : nil
        }
        // Several picked rows onto the pinned side: the primary row lands where the line showed, then the rest of the
        // selection around it, all in one change. A single row keeps its own path below.
        if section == .bookmarks, let pinned, drag.together.count > 1 {
            delegate?.listMovePicked(drag.together, around: drag.item, to: pinned, in: space, from: drag.originSpace)
            switch drag.item {
            case .bookmark(let id): return row(forBookmark: id) ?? rows[.bookmark(id)]
            case .folder(let id): return rows[.folder(id)]
            case .tab(let id):
                guard let bookmarkID = manager.tab(with: id)?.bookmarkID else { return nil }
                return row(forBookmark: bookmarkID)
            default: return nil
            }
        }
        var landing: NSView?
        // Among the tabs, the drop's place in the tab list (the dragged tab taken out first), with the parent tab among
        // nested tabs and the target group. A drag with no tab drop falls back to the row count.
        let moving = groupID != nil ? groupTabs.map(\.id) : tab.map { [$0.id] } ?? []
        let tabDrop = section == .tabs ? drag.drop : nil
        let listIndex = tabDrop?.index ?? tabListIndex(forRow: drag.targetIndex, carried: drag.carried, moving: Set(moving))
        var gapParent: UUID?
        var gapGroup: UUID?
        if section == .tabs, let tabDrop {
            // The drop's own parent and group, resolved with the pointer: the line showed these. The resolver also
            // gives a group row's middle a group it has no gap for, so reading it here keeps that offer.
            gapParent = tabDrop.folder
            gapGroup = tabDrop.group
        }
        // A group's tab let go back at its own index without a step across is still in its own place: the row's
        // indent alone must not nest it under the row above or take it out of the group. Inside the row it changes
        // nothing; just outside it, the tab leaves the group as the rows say.
        let releasePoint = windowPoint
        let insideOwnRow = drag.view.convert(drag.view.bounds, to: nil).contains(releasePoint)
        let steppedAcross = abs(drag.nestX - Self.indent(depth: drag.grabDepth)) >= Self.folderIndent
        if section == .tabs, case .tab = drag.item, let tab, tab.groupID != nil, !steppedAcross,
           let tabDrop, case .gap = tabDrop.place, listIndex == drag.originIndex {
            if insideOwnRow { return drag.view }
            gapParent = drag.originParent
            gapGroup = nil
        }
        if section == .tabs, drag.explicitPick || drag.explicitSubset, !tabs.isEmpty, let tab,
           drag.together.allSatisfy({ if case .tab = $0 { true } else { false } }) {
            delegate?.listMovePicked(tabs, around: tab, to: listIndex, in: space, parent: gapParent, group: gapGroup)
            return landingView(for: tab)
        }
        // The move itself. Among the tabs, a picked selection is one change: the primary row lands first and `carry`
        // places the rest around it, and the nested `pageChange` calls coalesce, so one ⌘Z puts every row back.
        func place() {
            switch (drag.item, section) {
            case (.tabGroup(let id), .tabs):
                delegate?.listMoveGroup(id, to: listIndex, in: space)
                landing = rows[.tabGroup(id)]
                return
            case (.tabGroup(let id), .bookmarks):
                guard let pinned else { break }
                delegate?.listPinGroup(id, to: pinned, in: space)
                landing = groupTabs.first?.bookmarkID.flatMap(Library.shared.pinnedGroup(containing:)).flatMap { madeRow(.folder($0.id)) }
                return
            case (.tab, .tabs):
                if let tab {
                    delegate?.listMove(.tab(tab.id), to: .tabs, folder: nil,
                                       at: TabManager.ItemLanding(space: space, index: listIndex, nesting: .under(gapParent), grouping: .into(gapGroup)))
                }
            case (.tab, .bookmarks):
                if let tab, let pinned {
                    // The tabs nested under it come along, unless the tab pins whole as a group or a split.
                    let nested = manager.nestedTabs(under: tab)
                    let pinsWhole = manager.pinsGroup(tab) || manager.pinsSplit(tab)
                    if !nested.isEmpty, !pinsWhole {
                        delegate?.listPinTabs([tab] + nested, at: pinned, in: space)
                    } else {
                        // Among a folder's pages: into that folder.
                        delegate?.listMove(.tab(tab.id), to: pinned.folder == nil ? .pinned : .folder, folder: pinned.folder,
                                           at: TabManager.ItemLanding(space: space, index: pinned.index, gap: pinned, alone: true))
                    }
                }
            case (.bookmark(let id), .bookmarks):
                guard let pinned else { break }
                // In its own space the gap is one place transaction: the pages and every folder's place together.
                delegate?.listMove(.pinned(id), to: pinned.folder == nil ? .pinned : .folder, folder: pinned.folder,
                                   at: TabManager.ItemLanding(space: space, index: pinned.index, gap: drag.originSpace == space ? pinned : nil))
                landing = row(forBookmark: id)
            case (.folder(let id), .bookmarks):
                guard let pinned else { break }
                if drag.originSpace == space {
                    delegate?.listMovePinned(.folder(id), to: pinned, in: space)
                } else {
                    delegate?.listMoveFolder(id, to: pinned.index, in: space, parent: pinned.folder)
                }
                landing = rows[.folder(id)]
            case (.bookmark(let id), .tabs):
                delegate?.listMove(.pinned(id), to: .tabs, folder: nil,
                                   at: TabManager.ItemLanding(space: space, index: listIndex, nesting: .under(gapParent), grouping: .into(gapGroup)))
                let tabs = manager.tabs(in: space)
                landing = tabs.indices.contains(listIndex) ? row(for: tabs[listIndex]) : nil
            default:
                break
            }
            if drag.together.count > 1 {
                // The rest redraws the windows once, not once for each row.
                manager.together {
                    Library.shared.together {
                        carry(drag.together, around: drag.item, to: section, at: section == .tabs ? listIndex : pinned?.index ?? 0,
                              folder: pinned?.folder, group: gapGroup)
                    }
                }
            }
        }
        // The space dot switched this window before the release, and the pointer ended in the Tabs section. The
        // whole pick has to cross as one: one profile question, every item a tab in its carried order.
        let singleNestedRun = drag.together.count == 1 && drag.together.contains { item in
            guard case .tab(let id) = item, let tab = manager.tab(with: id) else { return false }
            return manager.hasNestedTabs(tab)
        }
        if section == .tabs, drag.originSpace != space, singleNestedRun {
            delegate?.listMovePickedToTabs(drag.together, at: listIndex, in: space, from: drag.originSpace,
                                           group: gapGroup, under: gapParent)
            return nil
        }
        if section == .tabs, drag.together.count > 1, drag.originSpace != space {
            delegate?.listMovePickedToTabs(drag.together, at: listIndex, in: space, from: drag.originSpace,
                                           group: gapGroup, under: gapParent)
            return nil
        }
        if section == .tabs, drag.together.count > 1 {
            delegate?.listAsOne(String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows."), place)
        } else {
            place()
        }
        return tab.map(landingView(for:)) ?? landing
    }

    /// Where a tab shows now: its row, or its tile once it's a favorite.
    private func landingView(for tab: Tab) -> NSView? {
        if tab.isFavorite, let id = tab.bookmarkID { return delegate?.listFavoriteTile(for: id) }
        return row(for: tab)
    }

    /// The pinned page a picked row is, pinning a tab (at the end of this space's pins) to get one.
    private func pin(_ item: SidebarItem, in space: UUID) -> UUID? {
        guard let manager else { return nil }
        switch item {
        case .bookmark(let id):
            if Library.shared.spaceID(ofBookmark: id) != space { delegate?.listMove(.pinned(id), to: .pinned, folder: nil, at: TabManager.ItemLanding(space: space)) }
            return id
        case .tab(let id):
            guard let tab = manager.tab(with: id) else { return nil }
            if tab.bookmarkID == nil { delegate?.listMove(.tab(id), to: .pinned, folder: nil, at: TabManager.ItemLanding(space: space, index: Int.max, alone: true)) }
            return tab.bookmarkID
        default:
            return nil
        }
    }

    /// The rest of a dragged group, placed around the row that was dragged (which has already landed), keeping
    /// their order: the ones above it just before it, the ones below just after.
    private func carry(_ together: [SidebarItem], around dragged: SidebarItem, to section: Section, at index: Int, folder: UUID?, group: UUID?) {
        guard let manager, let p = together.firstIndex(of: dragged) else { return }
        let space = manager.currentSpaceID
        let below = Array(together[(p + 1)...]), above = Array(together[..<p].reversed())
        switch section {
        case .bookmarks:
            let landed: UUID? = {
                switch dragged {
                case .bookmark(let id): return id
                case .tab(let id): return manager.tab(with: id)?.bookmarkID
                case .tabGroup(let id): return Library.shared.folders(in: space).first { $0.groupID == id }?.id
                default: return nil
                }
            }()
            guard let landed else { return }
            for (list, after) in [(below, true), (above, false)] {
                var neighbor = landed
                for item in list {
                    if case .tabGroup(let id) = item {
                        // A picked group pins as one folder, beside the row the list order gives it.
                        delegate?.listPinGroup(id, at: Library.shared.bookmarks(in: space).count, in: space, folder: folder)
                        guard let made = Library.shared.folders(in: space).first(where: { $0.groupID == id }) else { continue }
                        if let at = Library.shared.bookmarks(in: space).firstIndex(where: { $0.id == neighbor }) {
                            Library.shared.moveFolder(made.id, to: after ? at + 1 : at, in: space, parent: folder)
                        }
                        continue
                    }
                    guard let id = pin(item, in: space) else { continue }
                    let rest = Library.shared.bookmarks(in: space).map(\.id).filter { $0 != id }
                    let at = rest.firstIndex(of: neighbor).map { after ? $0 + 1 : $0 } ?? rest.count
                    delegate?.listMove(.pinned(id), to: folder == nil ? .pinned : .folder, folder: folder, at: TabManager.ItemLanding(space: space, index: at))
                    neighbor = id
                }
            }
        case .tabs:
            let landed: Tab? = {
                if case .tab(let id) = dragged { return manager.tab(with: id) }
                let tabs = manager.tabs(in: space)
                return tabs.indices.contains(index) ? tabs[index] : nil
            }()
            for (list, after) in [(below, true), (above, false)] {
                var neighbor = landed
                for item in list {
                    let tabs = manager.tabs(in: space)
                    switch item {
                    case .tab(let id):
                        guard let tab = manager.tab(with: id) else { continue }
                        let rest = tabs.filter { $0 !== tab }
                        // Beside the dragged one, after the tabs nested under it, and at its level.
                        let nodes = manager.treeNodes(in: space).filter { $0.id != tab.id }
                        let at = neighbor.flatMap { n in rest.firstIndex { $0 === n } }
                            .map { after ? TabTree.subtreeEnd(at: $0, in: nodes) : $0 } ?? rest.count
                        delegate?.listMove(.tab(id), to: .tabs, folder: nil,
                                           at: TabManager.ItemLanding(space: space, index: at, nesting: .under(neighbor?.parentID), grouping: .into(group)))
                        neighbor = tab
                    case .bookmark(let id):
                        let at = neighbor.flatMap { n in tabs.firstIndex { $0 === n } }.map { after ? $0 + 1 : $0 } ?? tabs.count
                        rows.removeValue(forKey: .bookmark(id))?.removeFromSuperview()
                        delegate?.listMove(.pinned(id), to: .tabs, folder: nil, at: TabManager.ItemLanding(space: space, index: at, grouping: .into(group)))
                        let now = manager.tabs(in: space)
                        neighbor = now.indices.contains(at) ? now[at] : neighbor
                    case .tabGroup(let id):
                        // A picked group stays one group, at the place the list order gives it.
                        let members = manager.tabs(inGroup: id)
                        guard !members.isEmpty else { continue }
                        let moving = Set(members.map(\.id))
                        let rest = tabs.filter { !moving.contains($0.id) }
                        let at = neighbor.flatMap { n in rest.firstIndex { $0 === n } }
                            .map { after ? $0 + 1 : $0 } ?? rest.count
                        delegate?.listMoveGroup(id, to: at, in: space)
                        neighbor = manager.tabs(in: space).first { $0.id == members.last?.id } ?? neighbor
                    default:
                        continue
                    }
                }
            }
        }
    }

    /// The group row a drop lights. A tab dropped on a group row's middle is `.onto`; a pinned page's drop there is
    /// the gap at the group's end, which joins the group too, so it lights the row as another window's line does.
    private func groupTarget(of drop: SidebarDrop?, dragging item: SidebarItem?) -> UUID? {
        if case .onto(.tabGroup(let id))? = drop?.place { return id }
        if case .bookmark? = item { return drop?.group }
        return nil
    }

    /// Redraws for a new space while a drag is in progress (the space slide is animated by the sidebar).
    func refreshDuringDrag() {
        guard let drag else { return }
        items = buildItems()
        apply(items: items, animated: false)
        // The list has changed under the drag, so its rows, order and maps are made again, and the target with them.
        refreshDragSnapshots()
        self.drag?.drop = nil
        self.drag?.targetSection = nil
        self.drag?.folderTarget = nil
        self.drag?.groupTarget = nil
        showFolderTarget(nil)
        hideLine()
    }

    /// The rows, order and tree a drag resolves against, made again after the list moved under the pointer. A scroll
    /// moves which row the window point is over, so the target is read from the new place.
    private func refreshDragSnapshots() {
        guard let drag else { return }
        self.drag?.snapshot = dragSnapshot(carrying: drag.item, carried: drag.carried)
        self.drag?.tabSnapshot = tabSnapshot(carrying: drag.item, carried: drag.carried, alone: drag.together.count == 1)
    }

    #if DEBUG
    /// Picks up the row named as `debugRows` names it, at its middle, as a press does, without the mouse loop. A test
    /// sets `TouchCarry.starting` first so the drag returns at once. Returns whether it started.
    @discardableResult
    func debugBeginDrag(_ title: String) -> Bool {
        guard let window, let named = debugRows().first(where: { $0.0 == title || $0.0.hasSuffix(":" + title) }),
              let entry = rows.first(where: { entry in
                  let view = entry.value
                  guard view.window === window, !view.isHidden else { return false }
                  return view.convert(view.bounds, to: nil).flippedIn(window) == named.1
              }) else { return false }
        let frame = named.1
        let point = NSPoint(x: frame.midX, y: window.frame.height - frame.midY)
        guard let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                             clickCount: 1, pressure: 1) else { return false }
        return beginDrag(entry.key, view: entry.value, event: down)
    }

    /// Feeds the held drag a wheel or trackpad step, as the wheel would at the pointer's last place.
    func debugDragScroll(by delta: CGFloat) { dragScrolled(by: delta) }

    /// Where the list's clip is scrolled to, for a test that the tree moved.
    func debugDragClipOffset() -> CGFloat? { enclosingScrollView?.contentView.bounds.origin.y }

    /// Whether the edge's own scroll is running.
    var debugEdgeScrolling: Bool { edgeScroller?.isRunning ?? false }
    /// Whether it scrolls under something carried from outside it.
    var debugOutsideScrolling: Bool { outsideScroller?.isRunning ?? false }

    func debugDragDropIndex() -> Int? { drag?.drop?.index }
    /// The row's middle the drag rests on and the side it would take, before the offer lights.
    var debugSplitCandidate: SplitDrop? { splitCandidate }
    func debugDragSection() -> String? {
        drag?.targetSection.map { $0 == .bookmarks ? "bookmarks" : "tabs" }
    }
    func debugDragLine() -> NSPoint? {
        guard let drag, let drop = drag.drop else { return nil }
        let line = drop.section == .tabs
            ? drag.tabSnapshot.line(for: drop, rowGap: rowGap)
            : drag.snapshot.line(for: drop, rowGap: rowGap)
        return line.map { NSPoint(x: $0.y, y: CGFloat($0.depth)) }
    }
    #endif
}
