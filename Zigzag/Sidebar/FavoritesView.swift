import AppKit

/// Favorites: a grid of icon tiles under the address, the same in every space.
final class FavoritesView: NSView {
    var onOpen: ((Bookmark) -> Void)?
    var onMenu: ((Bookmark) -> NSMenu?)?
    /// A page's × on its part of a tile, or a middle-click there: unloads that page alone; it stays kept.
    var onClosePage: ((Bookmark) -> Void)?
    /// The page of the tile under the pointer, the part of a split or group one; nil when the pointer leaves a tile.
    var onHoverPage: ((Bookmark?, NSView) -> Void)?
    private var tiles: [FavoriteTile] = []
    /// Missing-icon requests wait until the grid is up and are spaced one visible tile apart.
    private let prefetch = DeferredPrefetch()
    /// False while the sidebar form or reveal hides this grid, even though it remains in the view hierarchy.
    var isVisibleForPrefetch = true {
        didSet {
            if !isVisibleForPrefetch && oldValue { prefetch.cancel() }
        }
    }
    /// A grid laid out inside this one, below its tiles (#539): drops and drags here keep to the tiles' own area.
    weak var below: NSView?
    /// The tiles' own area: the whole view unless another grid sits below them.
    var ownArea: NSRect {
        guard let below, !below.isHidden else { return bounds }
        return NSRect(x: 0, y: 0, width: bounds.width, height: preferredHeight)
    }
    /// Whether a point in the window is the list's, from the space's name down: a grid never takes it.
    var isInList: ((NSPoint) -> Bool)?
    /// How far above its tiles the favorites' grid takes what's carried.
    var reachAbove: CGFloat = Tokens.Space.x2
    /// Whether something carried at this point in the window is this grid's to place: over its tiles on show or a
    /// little past them. With no favorite yet, where the first would go, the same before its place opens as after, so
    /// opening it never takes the pointer off it.
    func takes(_ windowPoint: NSPoint) -> Bool {
        guard window != nil, isInList?(windowPoint) != true else { return false }
        let point = convert(windowPoint, from: nil), past = Tokens.Space.x2
        let isUnderFavorites = superview is FavoritesView
        guard tiles.isEmpty, !isUnderFavorites else {
            // The pinned tiles leave the gap above them to the favorites.
            let shown = visibleRect.intersection(ownArea)
            return !shown.isEmpty && NSRect(x: shown.minX, y: shown.minY - (isUnderFavorites ? 0 : past), width: shown.width,
                                            height: shown.height + (isUnderFavorites ? past : past * 2)).contains(point)
        }
        // Scrolled down, the first favorite's place is out of sight.
        if let scroll = enclosingScrollView, scroll.contentView.bounds.minY > -scroll.contentInsets.top + 1 { return false }
        let isShut = !isDropTarget && below?.isHidden == false
        return point.x >= 0 && point.x < bounds.width && point.y >= -reachAbove && point.y < (isShut ? 0 : rowHeight + past)
    }
    /// The leading page of each tile, in order.
    var tileIDs: [UUID] { tiles.compactMap { $0.bookmark?.id } }
    /// The picked cards, by their lead page, in grid order. The window owns the pick; the grid draws it and carries it.
    private(set) var markedIDs: [UUID] = []
    /// A click on a tile, before it opens: true when it picked the card instead (⌘-click or ⇧-click).
    var onPick: ((UUID, NSEvent) -> Bool)?
    /// A plain click or a drag of an unpicked card lets the picks go.
    var onClearPicks: (() -> Void)?
    /// The cards a drag is carrying, in grid order: the picked set, or the one card.
    var draggingIDs: [UUID] = []
    /// Cards picked in the other grid and rows picked in the list, so a drag from this grid knows its whole set.
    var additionalPick: (() -> (count: Int, canLandOnGrid: Bool))?

    /// What a carried card set shows: the stack, and how many cards it holds.
    nonisolated static func carriedStack(count: Int) -> CarriedCopy.Stack? {
        count > 1 ? CarriedCopy.Stack(total: count) : nil
    }

    /// Draws the window's pick. Cards that have left the grid are not shown.
    func setMarked(_ ids: [UUID]) {
        markedIDs = ids
        for tile in tiles {
            let marked = tile.bookmark.map { ids.contains($0.id) } ?? false
            tile.isMarked = marked
            // The same mark in a new space is a new accent: its ring is redrawn, not left in the last one's color.
            if marked { tile.refreshLook() }
        }
    }
    #if DEBUG
    /// For a script or a test: the slot a drop takes without a pointer.
    func debugSetDrop(_ index: Int?) {
        clearAim()
        dropIndex = index
    }

    /// For a script or a test: what a point in the grid offers a one-card drag or a set.
    func debugAim(at point: NSPoint, carrying: TabManager.RowPage?, moving: FavoriteTile?, multiple: Bool) {
        aim(at: point, carried: carrying, moving: moving, multiple: multiple)
    }

    func debugDropState() -> String {
        "target=\(isDropTarget) index=\(String(describing: dropIndex)) barHidden=\(dropBar.isHidden) bar=\(dropBar.frame)"
    }

    func debugTiles() -> [(String, NSRect)] {
        guard let window else { return [] }
        return tiles.map { tile in
            ("fav:" + ([tile.bookmark?.title] + tile.partners.map(\.title)).compactMap { $0 }.joined(separator: "|"),
             tile.convert(tile.bounds, to: nil).flippedIn(window))
        }
    }
    /// How many times a swipe has turned each tile's icons' look.
    var debugIconTurns: [Int] { tiles.map(\.debugIconTurns) }
    #endif

    /// The first favorite: an empty tile in the empty grid shows where it will be.
    private let dropTile = FavoriteTile(bookmark: nil)
    /// Where a tab carried over the grid would go between tiles, as the tab list shows it with a line.
    private let dropBar = ColorView()
    /// The bar's color, from the sidebar this grid is in.
    var dropAccent: (() -> NSColor?)?
    /// While a tab or pinned page is carried over the grid. As in the tab list, nothing moves: a bar shows where it
    /// would go, and the middle of a tile offers to open the two side by side as one favorite.
    var isDropTarget = false {
        didSet {
            guard oldValue != isDropTarget else { return }
            if !isDropTarget {
                scrollNearEdge(at: nil)
                region = nil
                dropIndex = nil
                showSplit(nil)
                dropBar.isHidden = true
            }
            dropTile.isHidden = !(isDropTarget && tiles.isEmpty)
            if !dropTile.isHidden { dropTile.stateDidChange(animated: false) }
            if tiles.isEmpty {
                onHeightChange?(false)
                relayout(gliding: false)
            }
        }
    }
    /// Where among the tiles it would land; nil: at the end.
    private(set) var dropIndex: Int?
    /// The favorite whose middle it's over, and on which side it would open.
    private(set) var splitTarget: (id: UUID, onRight: Bool)?

    /// What a pointer is over in the grid: a tile's middle, or the gap before a tile. The same one again is the same
    /// offer, so a drag only moves the bar or lights a tile when it really changed place.
    private enum DropRegion: Equatable {
        case gap(Int)
        case tile(UUID, onRight: Bool)
    }
    private var region: DropRegion?

    /// Whether the page carried may be dropped on the middle of the tile led by this page, on that side
    /// (`TabManager.middleDrop`): the grid only asks.
    var canJoin: ((TabManager.RowPage, UUID, Bool) -> Bool)?

    /// Carried over the grid at this point (in window coordinates). `carrying`: the page carried (nil: more than
    /// one, which only lands between tiles).
    func hoverDrop(at windowPoint: NSPoint, carrying: TabManager.RowPage?, multiple: Bool = false) {
        aim(at: convert(windowPoint, from: nil), carried: carrying, moving: nil, multiple: multiple)
        scrollNearEdge(at: windowPoint) { [weak self] in
            guard let self, self.isDropTarget else { return }
            self.aim(at: self.convert(windowPoint, from: nil), carried: carrying, moving: nil, multiple: multiple)
        }
    }

    /// How close to the grid's top or bottom a carried item scrolls it, while it's taller than its room.
    static let edgeScrollZone: CGFloat = 16
    private var edgeScrollTimer: Timer?

    /// Held near the top or bottom of a grid that scrolls: it scrolls that way, a step a frame, `moved` after each.
    /// Nil, or away from the edges: stops.
    func scrollNearEdge(at windowPoint: NSPoint?, _ moved: @escaping () -> Void = {}) {
        // What shows of the grid, without the room above it for a corner ×.
        let top = enclosingScrollView?.contentInsets.top ?? 0
        let visible = enclosingScrollView.map { scroll in
            let clip = scroll.contentView.bounds
            return NSRect(x: clip.minX, y: clip.minY + top, width: clip.width, height: clip.height - top)
        } ?? visibleRect
        var direction: CGFloat = 0
        // In the scrolled grid's terms: a grid inside another scrolls that one.
        let whole = enclosingScrollView?.documentView ?? self
        if let windowPoint, let clip = enclosingScrollView?.contentView, whole.bounds.height > visible.height + 1 {
            let y = whole.convert(windowPoint, from: nil).y
            let zone = Self.edgeScrollZone
            if y < visible.minY + zone, y > visible.minY - zone, visible.minY > 0 { direction = -1 }
            if y > visible.maxY - zone, y < visible.maxY + zone, visible.maxY < whole.bounds.height { direction = 1 }
            if direction != 0 {
                guard edgeScrollTimer == nil else { edgeScrollDirection = direction; edgeScrollMoved = moved; return }
                edgeScrollDirection = direction
                edgeScrollMoved = moved
                let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self, weak clip] _ in
                    MainActor.assumeIsolated {
                        guard let self, let clip, let scroll = self.enclosingScrollView else { return }
                        let limit = max(-top, (scroll.documentView ?? self).bounds.height - clip.bounds.height)
                        let y = min(max(clip.bounds.minY + self.edgeScrollDirection * 4, -top), limit)
                        guard y != clip.bounds.minY else { self.scrollNearEdge(at: nil); return }
                        clip.scroll(to: NSPoint(x: 0, y: y))
                        scroll.reflectScrolledClipView(clip)
                        self.edgeScrollMoved()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                edgeScrollTimer = timer
                return
            }
        }
        edgeScrollTimer?.invalidate()
        edgeScrollTimer = nil
    }
    private var edgeScrollDirection: CGFloat = 0
    private var edgeScrollMoved: () -> Void = {}

    /// Where something carried over the grid would go, from a point in this view: beside a favorite as a split, or
    /// between two. `moving`: a favorite of this grid being moved, which stays where it is meanwhile.
    private func aim(at point: NSPoint, carried: TabManager.RowPage?, moving: FavoriteTile?, multiple: Bool) {
        guard !tiles.isEmpty else {
            guard region != .gap(0) else { return }
            region = .gap(0)
            dropIndex = 0
            return
        }
        // Most of a tile, away from its edges, is for a split. A picked set never splits: its cards insert
        // between tiles, so a tile's middle is the gap on its near side.
        let middle = multiple ? nil : tiles.first { tile in
            guard tile !== moving, let carried, let id = tile.bookmark?.id,
                  tile.frame.insetBy(dx: tile.frame.width * 0.2, dy: tile.frame.height * 0.2).contains(point) else { return false }
            return canJoin?(carried, id, isAfter(point, in: tile.frame)) ?? false
        }
        let next: DropRegion
        if let middle, let id = middle.bookmark?.id {
            next = .tile(id, onRight: isAfter(point, in: middle.frame))
        } else {
            next = .gap(gap(at: point))
        }
        // The same tile, or the same gap, is the same offer: the bar, the split and the tiles stay as they are. A grid
        // scrolling under a still pointer moves the bar with it, so a bar on show is put in its place again.
        guard next != region else {
            if case let .gap(index) = next, !dropBar.isHidden { placeBar(at: index) }
            return
        }
        region = next
        if case let .tile(id, onRight) = next {
            showSplit((id, onRight))
            dropBar.isHidden = true
            return
        }
        guard case let .gap(index) = next else { return }
        showSplit(nil)
        dropIndex = index
        // Next to where the carried favorite already is, it wouldn't move: no bar.
        if let moving, let from = tiles.firstIndex(where: { $0 === moving }), index == from || index == from + 1 {
            dropBar.isHidden = true
            return
        }
        placeBar(at: index)
    }

    /// Which side of a tile's middle a point is on: its right half, or folded, where the pages stack, its lower one.
    private func isAfter(_ point: NSPoint, in frame: NSRect) -> Bool {
        foldedSide == nil ? point.x > frame.midX : point.y > frame.midY
    }

    /// The slot the pointer is over between tiles: the row at its height, and the tiles in it it's past.
    private func gap(at point: NSPoint) -> Int {
        let row = tiles.filter { point.y >= $0.frame.minY - Tokens.Space.x2 / 2 }.last.map { $0.frame.minY }
        let rowStart = tiles.firstIndex { $0.frame.minY == row } ?? 0
        return foldedSide == nil ? rowStart + tiles[rowStart...].prefix { $0.frame.minY == row && $0.frame.midX < point.x }.count
            : tiles.prefix { $0.frame.midY < point.y }.count
    }

    func clearAim() {
        region = nil
        dropIndex = nil
        showSplit(nil)
        dropBar.isHidden = true
    }

    private func showSplit(_ target: (id: UUID, onRight: Bool)?) {
        splitTarget = target
        for tile in tiles { tile.splitSide = tile.bookmark?.id == target?.id ? (target?.onRight == true ? 1 : 0) : nil }
    }

    /// The bar in the gap before tile `index` (after the last one for the end), the height of its row.
    private func placeBar(at index: Int) {
        dropBar.color = dropAccent?() ?? Brand.Theme.for(self).accent
        // One column: a line across it between two tiles.
        if foldedSide != nil {
            let above = index > 0 ? tiles[index - 1].frame : nil, below = index < tiles.count ? tiles[index].frame : nil
            let y = above.map { a in below.map { (a.maxY + $0.minY) / 2 } ?? a.maxY + rowGap / 2 } ?? (below?.minY ?? 0) - rowGap / 2
            let height: CGFloat = 2
            Tokens.Motion.withoutAnimation {
                dropBar.frame = NSRect(x: Tokens.Space.x1, y: min(max(y - height / 2, 0), max(0, bounds.height - height)), width: max(0, bounds.width - Tokens.Space.x2), height: height)
            }
            dropBar.isHidden = false
            addSubview(dropBar, positioned: .above, relativeTo: nil)
            return
        }
        let gap = Tokens.Space.x2
        let x: CGFloat, row: NSRect
        if index < tiles.count {
            row = tiles[index].frame
            let previous = index > 0 ? tiles[index - 1].frame : nil
            x = previous.map { $0.minY == row.minY ? ($0.maxX + row.minX) / 2 : row.minX - gap / 2 } ?? row.minX - gap / 2
        } else {
            row = tiles.last?.frame ?? .zero
            x = row.maxX + gap / 2
        }
        let width: CGFloat = 2
        Tokens.Motion.withoutAnimation {
            dropBar.frame = NSRect(x: min(max(x - width / 2, 0), bounds.width - width), y: row.minY + 6, width: width, height: row.height - 12)
        }
        dropBar.isHidden = false
        // Above the tiles, once: a bar that is already on top stays there when it only moves.
        if subviews.last !== dropBar { addSubview(dropBar, positioned: .above, relativeTo: nil) }
    }

    /// Whether what's below glides to its new place, as the tiles do.
    var onHeightChange: ((_ gliding: Bool) -> Void)?
    /// A tile is being carried: where the pointer is, in screen points. Returns true while it's over the tab list,
    /// where it would become a tab again.
    var onDragBegin: ((Bookmark, NSPoint) -> Void)?
    var onDragMove: ((Bookmark, NSPoint) -> Bool)?
    /// The wheel or trackpad while it's off the grid: how far the list under it should move.
    var onDragScroll: ((CGFloat) -> Void)?
    /// Dropped somewhere outside the grid: whether that did something, and the row it became, to land on.
    var onDrop: ((Bookmark, NSPoint) -> (handled: Bool, landing: NSView?))?
    /// The drag is over, dropped or called off with Esc (true).
    var onDragEnd: ((Bool) -> Void)?
    var onReorder: ((Bookmark, Int) -> Void)?
    /// Several picked cards moved to one slot, in grid order, as one change.
    var onReorderSet: (([UUID], Int) -> Void)?
    /// A favorite dropped on another's middle: the two become one, side by side (`onRight`: the carried one right).
    var onJoin: ((Bookmark, UUID, Bool) -> Void)?
    /// A page of a split's or group's tile pressed with ⌥ and dragged: it alone is carried out, its icon faint
    /// meanwhile (the closure). Returns whether it was picked up.
    var onDragPart: ((Bookmark, FavoriteTile, @escaping (Bool) -> Void, NSEvent) -> Bool)?
    /// Off in the screen edge's sidebar: a drag would leave its panel.
    var allowsDragging = true
    /// Keyboard focus came onto a tile, or left it.
    var onTileFocus: ((NSView, Bool) -> Void)?

    static var tileHeight: CGFloat { Tokens.Sidebar.favoriteHeight }

    /// In the sidebar folded to icons (#737): one column of square tiles this wide, a row's gap apart.
    var foldedSide: CGFloat? {
        didSet {
            guard foldedSide != oldValue else { return }
            for tile in tiles + [dropTile] { tile.stacks = foldedSide != nil }
            relayout(gliding: false)
            onHeightChange?(false)
        }
    }
    /// A column with titles, docked or widened over the page: the icon stays where it was,
    /// with the name beside it.
    var showsTitles = false {
        didSet {
            guard showsTitles != oldValue else { return }
            needsLayout = true
        }
    }
    /// Widened on the right: the icon at the row's trailing end, where the column has it.
    var iconsTrailing = false { didSet { if iconsTrailing != oldValue { needsLayout = true } } }
    private var rowHeight: CGFloat { foldedSide ?? Self.tileHeight }
    private var rowGap: CGFloat { foldedSide == nil ? Tokens.Sidebar.favoriteGap : Tokens.Sidebar.foldedGap }
    #if DEBUG
    /// A fixed column count for tests: when set, the grid lays out this many columns whatever its width.
    var columnsOverride: Int? {
        didSet {
            guard columnsOverride != oldValue else { return }
            relayout(gliding: false)
        }
    }
    #endif

    private func columnCount(for width: CGFloat, count: Int) -> Int {
        #if DEBUG
        if let columnsOverride { return columnsOverride }
        #endif
        return foldedSide == nil ? Self.columns(for: width, count: count) : 1
    }

    /// How many favorites to a row, a setting: 0 for as many as fit (`Sidebar.favoriteMinWidth`), or 2, 3 or 4.
    static var perRow: Int {
        get { UserDefaults.standard.integer(forKey: "FavoritesPerRow") }
        set {
            UserDefaults.standard.set(newValue, forKey: "FavoritesPerRow")
            NotificationCenter.default.post(name: perRowChanged, object: nil)
        }
    }
    static let perRowChanged = Notification.Name("FavoritesPerRowChanged")
    static let perRowChoices = [0, 2, 3, 4]

    /// The columns a grid this wide has for this many favorites: the chosen count, or, on Automatic, rows that look
    /// whole. As few columns as fill every row, so tiles stay large; failing that, a last row of at least two, never
    /// one tile left on its own. Tiles may narrow from their comfortable width to their tightest for that: four at the
    /// usual width sit in one row rather than three and a lone one.
    static func columns(for width: CGFloat, count: Int) -> Int {
        if perRow > 0 { return perRow }
        let gap = Tokens.Sidebar.favoriteGap
        func fitting(_ tile: CGFloat) -> Int { min(max(Int((width + gap) / (tile + gap)), 2), Tokens.Sidebar.favoriteMaxColumns) }
        let roomy = fitting(Tokens.Sidebar.favoriteMinWidth), tight = max(roomy, fitting(Tokens.Sidebar.favoriteTightWidth))
        guard count > roomy else { return roomy }
        // As few rows as the width allows, then the fewest columns that keep that many rows, so rows come out even:
        // six where four fit are 3 and 3, not 4 and 2.
        let rows = (count + tight - 1) / tight
        let even = max(2, (count + rows - 1) / rows)
        if count % even != 1 { return even }
        if let whole = (roomy...tight).first(where: { count % $0 == 0 }) { return whole }
        // Then fewer, larger columns; when every count leaves one over (13 does), the roomy one.
        return (roomy...tight).first { count % $0 != 1 } ?? (2..<roomy).reversed().first { count % $0 != 1 } ?? roomy
    }

    /// The setting changing: the tiles glide to their new rows and widths, and the sidebar makes room.
    private var perRowObserver: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dropTile.isHidden = true
        dropTile.isPlaceholder = true
        addSubview(dropTile)
        dropBar.wantsLayer = true
        dropBar.layer?.cornerRadius = 1
        dropBar.isHidden = true
        addSubview(dropBar)
        perRowObserver = NotificationCenter.default.addObserver(forName: Self.perRowChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.relayout(gliding: true)
                self.onHeightChange?(true)
            }
        }
        // Settings › Sidebar › Sidebar size: the tiles take their new height and icons at once.
        sizeObserver = NotificationCenter.default.addObserver(forName: Tokens.Sidebar.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.onHeightChange?(false)
                self.relayout(gliding: false)
                self.tiles.forEach { $0.needsLayout = true }
            }
        }
    }
    private var sizeObserver: NSObjectProtocol?

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// A favorite's × hangs past its tile's corner, and past this grid's edge in the top row or last column.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        for tile in tiles.reversed() { if let badge = tile.badgeHit(at: convert(local, to: tile)) { return badge } }
        return super.hitTest(point)
    }

    private var tileCount: Int { tiles.count + (isDropTarget && tiles.isEmpty ? 1 : 0) }

    /// How tall the grid is at its own width.
    var preferredHeight: CGFloat { preferredHeight(for: bounds.width) }

    /// How tall the grid is at a width: its rows of tiles and the gaps between them.
    func preferredHeight(for width: CGFloat) -> CGFloat {
        guard tileCount > 0 else { return 0 }
        // Folded: a square for each page of each tile, one above the other.
        if let side = foldedSide {
            let squares = tiles.reduce(0) { $0 + $1.pageCount } + (tileCount - tiles.count)
            return CGFloat(squares) * side + CGFloat(squares - tileCount) * Tokens.Sidebar.foldedGap + CGFloat(tileCount - 1) * rowGap
        }
        let columns = columnCount(for: width, count: tileCount)
        let rows = (tileCount + columns - 1) / columns
        return CGFloat(rows) * rowHeight + CGFloat(rows - 1) * rowGap
    }

    /// One tile per favorite; a split favorite's two pages, or a tile group's three or four (#203), share one, each
    /// part opening its own page (and the rest with it).
    /// `tabs`: the favorites' tabs, by favorite; a tile is open only while one of its pages is loaded (#205).
    func reload(favorites: [(Bookmark, partners: [Bookmark])], selectedID: UUID?, tabs: [UUID: Tab] = [:], marked: [UUID]? = nil) {
        self.selectedID = selectedID
        previewedID = nil
        if tiles.map({ [$0.bookmark?.id] + $0.partners.map(\.id) }) != favorites.map({ [$0.0.id] + $0.partners.map(\.id) }) {
            // The tiles that stay are the same tiles, gliding to their new places; a new one fades in where it lands
            // and one that's gone fades out where it was.
            let animated = window != nil && !tiles.isEmpty && !Tokens.Motion.isFromKey
            var kept: [[UUID?]: FavoriteTile] = [:]
            for tile in tiles { kept[[tile.bookmark?.id] + tile.partners.map(\.id)] = tile }
            let wanted = Set(favorites.map { [$0.0.id] + $0.partners.map(\.id) as [UUID?] })
            for (key, tile) in kept where !wanted.contains(key) {
                kept[key] = nil
                guard animated else { tile.removeFromSuperview(); continue }
                Tokens.Motion.animate(Tokens.Motion.feedback, { tile.animator().alphaValue = 0 }, completion: { tile.removeFromSuperview() })
            }
            tiles = favorites.map { favorite, partners in
                if let tile = kept[[favorite.id] + partners.map(\.id)] { return tile }
                let tile = FavoriteTile(bookmark: favorite, partners: partners)
                tile.stacks = foldedSide != nil
                // Each reads the tile's favorite when it happens, never the one it was made with.
                tile.onClick = { [weak self, weak tile] event in
                    guard let self, let tile, let favorite = tile.bookmark else { return }
                    if self.onPick?(favorite.id, event) == true { return }
                    self.onOpen?(tile.page(at: tile.convert(event.locationInWindow, from: nil)) ?? favorite)
                }
                // The menu and a middle-click are the part's under the pointer, as on a split's row.
                tile.onRightClick = { [weak self, weak tile] event in
                    guard let tile, let favorite = tile.bookmark else { return nil }
                    return self?.onMenu?(tile.page(at: tile.convert(event.locationInWindow, from: nil)) ?? favorite)
                }
                tile.onClose = { [weak self, weak tile] in if let page = tile?.closingPage { self?.onClosePage?(page) } }
                tile.onMiddleClick = { [weak self, weak tile] in
                    guard let tile, let favorite = tile.bookmark else { return }
                    self?.onClosePage?(tile.pageUnderPointer ?? favorite)
                }
                tile.onDragStart = { [weak self, weak tile] event in
                    guard let self, self.allowsDragging, let tile, let favorite = tile.bookmark else { return false }
                    // ⌥ on a part of a split's tile carries that page alone; without it, the tile whole.
                    if event.modifierFlags.contains(.option), !tile.partners.isEmpty,
                       let page = tile.page(at: tile.convert(event.locationInWindow, from: nil)),
                       self.onDragPart?(page, tile, { [weak tile] on in tile?.carriedPage = on ? page.id : nil }, event) == true {
                        return true
                    }
                    self.drag(tile, favorite: favorite, event: event)
                    return true
                }
                tile.dragsByTouch = true
                tile.hoverChanged = { [weak self, weak tile] hovering in
                    guard let self, let tile else { return }
                    self.onHoverPage?(hovering ? tile.pageUnderPointer : nil, tile)
                }
                tile.keyboardFocusChanged = { [weak self, weak tile] focused in if let tile { self?.onTileFocus?(tile, focused) } }
                // Moving across a split's or tile group's parts reports each part.
                tile.onHoverPart = { [weak self, weak tile] page in
                    guard let self, let tile, let page else { return }
                    self.onHoverPage?(page, tile)
                }
                addSubview(tile)
                if animated {
                    tile.alphaValue = 0
                    DispatchQueue.main.async { Tokens.Motion.animate(Tokens.Motion.feedback) { tile.animator().alphaValue = 1 } }
                }
                return tile
            }
            relayout(gliding: animated)
            // New tiles: the next aim lights and places everything again.
            region = nil
        }
        for (tile, favorite) in zip(tiles, favorites) {
            tile.update(favorite.0, partners: favorite.partners, regions: Library.shared.pinnedSplit(containing: favorite.0.id)?.regions)
        }
        for tile in tiles {
            guard let id = tile.bookmark?.id else { continue }
            let ids = [id] + tile.partners.map(\.id)
            let wasSelected = tile.isSelected
            tile.isSelected = selectedID.map(ids.contains) ?? false
            tile.refreshWash()
            // Opened from a key or the menu while scrolled out of the grid's room: it comes into view.
            if tile.isSelected, !wasSelected { tile.scrollToVisible(tile.bounds) }
            tile.track(tabs[id], partners: tile.partners.map { tabs[$0.id] })
            tile.refreshIcon()
        }
        // A reload keeps the pick: a card still in the grid keeps its mark, one that left lets go. The grid's own
        // space color may have changed, so every tile redraws its ring and edge.
        setMarked(marked ?? markedIDs.filter { id in tiles.contains { $0.bookmark?.id == id } })
        for tile in tiles { tile.refreshLook() }
        prefetchVisibleIcons()
    }

    /// Tiles intersect `rect`, found from the top of the grid rather than scanning every offscreen tile.
    /// Tiles are laid out in visual order with nondecreasing top edges, both in the grid and folded.
    private func tiles(intersecting rect: NSRect) -> [FavoriteTile] {
        var low = 0, high = tiles.count
        while low < high {
            let middle = (low + high) / 2
            if tiles[middle].frame.maxY <= rect.minY { low = middle + 1 } else { high = middle }
        }
        var shown: [FavoriteTile] = []
        var index = low
        while index < tiles.count, tiles[index].frame.minY < rect.maxY {
            let tile = tiles[index]
            if tile.frame.intersects(rect) { shown.append(tile) }
            index += 1
        }
        return shown
    }

    /// Asks for missing icons only for tiles in view; a scrolled-away favorite keeps its placeholder.
    func prefetchVisibleIcons() {
        guard isVisibleForPrefetch, window != nil, !isHiddenOrHasHiddenAncestor else {
            prefetch.cancel()
            return
        }
        prefetch.schedule(tiles(intersecting: visibleRect).map { tile in
            { [weak self, weak tile] in
                guard let self, let tile, self.isVisibleForPrefetch, self.window != nil, !self.isHiddenOrHasHiddenAncestor,
                      self.tiles.contains(where: { $0 === tile }), tile.frame.intersects(self.visibleRect) else { return }
                tile.prefetchMissingIcons()
            }
        })
    }

    /// The favorite you're on, as the window last said.
    private(set) var selectedID: UUID?
    /// Mid-swipe past halfway: the favorite you're on in the space coming in, so the grid already looks as it will once
    /// there. Nil: the window's own.
    private var previewedID: UUID??

    /// Shows `id` as the favorite you're on until the window says otherwise; `.none`: back to the window's own.
    /// Mid-swipe: each tile `share` of the way from its look in `from` to its look in `to`, lit there as the favorite
    /// that space is on would be (`selecting`; `.none`: the one lit here).
    /// `icons` false leaves the icons' look as it is: a landing's samples, which only read the tiles' layers.
    func blendLook(from: NSAppearance, to: NSAppearance, space: UUID, share: CGFloat, selecting: UUID??, icons: Bool = true) {
        let there: UUID? = selecting ?? selectedID
        for tile in tiles {
            guard let first = tile.bookmark?.id else { continue }
            let lit = there.map(([first] + tile.partners.map(\.id)).contains) ?? false
            tile.blendsIcons = icons
            tile.lookBlend = (from, to, space, share, lit)
        }
    }

    /// The layers a swipe's blend sets on each tile.
    var inkLayers: [CALayer] { tiles.flatMap(\.inkLayers) }

    /// The tiles in the window's own look again.
    func endBlend() { for tile in tiles where tile.lookBlend != nil { tile.lookBlend = nil } }

    func preview(selected id: UUID??) {
        guard id != previewedID else { return }
        previewedID = id
        let shown = id ?? selectedID
        for tile in tiles {
            guard let first = tile.bookmark?.id else { continue }
            tile.isSelected = shown.map(([first] + tile.partners.map(\.id)).contains) ?? false
        }
    }

    /// While ⌘ is held: each tile's number, by its favorite (the left page's, for a split one). Empty: none.
    func showNumbers(_ numbers: [UUID: Int]) {
        for tile in tiles { tile.number = tile.bookmark.flatMap { numbers[$0.id] } }
    }

    /// A tile of this grid is being carried, by the mouse or a finger.
    private(set) var isDragging = false
    #if DEBUG
    func debugCarry(_ on: Bool) { isDragging = on }
    #endif

    /// The tile showing a favorite (any page of a split or group one).
    func tile(for bookmarkID: UUID) -> NSView? { tiles.first { $0.bookmark?.id == bookmarkID || $0.partners.contains { $0.id == bookmarkID } } }

    /// Picks the tile up, as a row in the tab list is: it stays in its place, faint, and a see-through copy follows
    /// the pointer. Over the grid a bar shows where it would go, and the middle of another favorite offers to open
    /// the two side by side as one. Off the grid (the tab list, a space's dot) it's handed on; over the tab list the
    /// copy turns into the row it would be there.
    private func drag(_ tile: FavoriteTile, favorite: Bookmark, event: NSEvent) {
        guard let window, let from = tiles.firstIndex(where: { $0 === tile }) else { return }
        // Dragging a marked card carries every marked card in grid order; an unmarked one clears the picks and
        // carries alone.
        let picked = markedIDs.contains(favorite.id)
        if !picked { onClearPicks?() }
        let moving = picked ? markedIDs.filter { id in tiles.contains { $0.bookmark?.id == id } } : [favorite.id]
        let extra = additionalPick?() ?? (count: 0, canLandOnGrid: true)
        let total = moving.count + extra.count
        let multiple = total > 1
        let mixed = total > moving.count
        draggingIDs = moving
        // Captured before the copy is carried: a trackpad swipe can switch the space before the first move.
        let start = window.convertPoint(toScreen: event.locationInWindow)
        onDragBegin?(favorite, start)
        let row = TabRowView.carried(favorite, icon: tile.iconImage, partners: tile.partners, partnerIcons: tile.partnerIconImages)
        let rowSize = NSSize(width: bounds.width, height: Tokens.Sidebar.rowHeight)
        // As a row it's held just past its icon, as if it had been picked up there.
        let rowGrab = NSPoint(x: Tokens.Sidebar.rowInset + Tokens.Sidebar.favicon + Tokens.Space.x1, y: rowSize.height / 2)
        let stack = Self.carriedStack(count: total)
        let copy = CarriedCopy(of: tile, picture: CarriedCopy.picture(of: tile), grabbedAt: start, ground: Tokens.Color.panelBackground,
                               radius: Tokens.Sidebar.favoriteRadius, stack: stack,
                               alternate: (row, rowSize, rowGrab, Tokens.Sidebar.rowRadius))
        // A set stays whole while it is carried: only one card picked up fades into its copy.
        if !multiple { tile.alphaValue = CarriedCopy.faint }
        copy.lift()
        let carried = TabManager.RowPage.pinned(favorite.id)
        let sourceController = window.windowController as? BrowserWindowController
        let privateSource = sourceController?.tabManager.isPrivate == true
        var last = start
        var inside = extra.canLandOnGrid
        isDragging = true
        if multiple { copy.showsAlternate = true }
        CarriedCopy.carry(in: window, scrolls: true, moved: { event in
            // A wheel or trackpad step moves the grid under the pointer, not the pointer. The bar is put in its
            // place again once the tiles have moved.
            if event.type == .scrollWheel {
                let delta = DragScroll.step(for: event)
                // Off the grid, the list it's over.
                if !inside { self.onDragScroll?(delta) }
                if inside, delta != 0, let scroll = self.enclosingScrollView {
                    let clip = scroll.contentView
                    let top = scroll.contentInsets.top
                    let limit = max(-top, (scroll.documentView ?? self).bounds.height - clip.bounds.height)
                    let y = min(max(clip.bounds.origin.y - delta, -top), limit)
                    if abs(y - clip.bounds.origin.y) > 0.01 {
                        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
                        scroll.reflectScrolledClipView(clip)
                        self.aim(at: self.convert(window.convertPoint(fromScreen: last), from: nil),
                                 carried: carried, moving: tile, multiple: multiple)
                    }
                }
                return
            }
            last = window.convertPoint(toScreen: event.locationInWindow)
            copy.follow(last)
            let point = window.convertPoint(fromScreen: last)
            // The rest of the sidebar first: the first favorite's place opening or going moves this grid.
            let overList = self.onDragMove?(favorite, last) ?? false
            copy.showsAlternate = multiple || overList
            // Showing another space's tiles by now, or another profile's favorites, this grid has no place of the
            // tile's: it takes it as it takes a row (`isDropTarget`), and the bar is that drop's.
            inside = extra.canLandOnGrid && self.tile(for: favorite.id) != nil && self.takes(point)
            if !self.isDropTarget {
                if inside { self.aim(at: self.convert(point, from: nil), carried: carried, moving: tile, multiple: multiple) } else { self.clearAim() }
                self.scrollNearEdge(at: inside ? point : nil) { [weak self] in
                    guard let self, let window = self.window else { return }
                    self.aim(at: self.convert(window.convertPoint(fromScreen: last), from: nil), carried: carried, moving: tile, multiple: multiple)
                }
            }
            // Over the tree's line, the card keeps its fixed lead, so the line's indent shows and the card stays on screen.
            if let (_, list) = SidebarListView.list(at: last), list.lineScreenRect != nil {
                copy.hangClearOfLine()
            }
            // The sidebar under the pointer is asked directly: the card grids' bar or the list's line, and the drop
            // that follows it, come from this answer whichever grid the drag started in. A private window refuses the
            // set before any aim is made. Off every sidebar the source grids let their targets go.
            if !privateSource, let (controller, list) = SidebarListView.list(at: last), let targetWindow = list.window {
                let localPoint = targetWindow.convertPoint(fromScreen: last)
                let overCards = extra.canLandOnGrid && controller.listDragOverFavorites(
                    at: localPoint,
                    carrying: .pinned(favorite.id),
                    multiple: multiple)
                if controller.tabManager.isPrivate || (!extra.canLandOnGrid && list.favoritesGrid(at: localPoint) != nil) {
                    list.externalHover(at: nil)
                    controller.clearCardDropTargets()
                } else if overCards {
                    list.externalHover(at: nil)
                } else {
                    let sameWindow = targetWindow === window
                    let nestX = sameWindow
                        ? SidebarListView.nestX(pointer: last.x, grabbedAt: start.x, depth: 0)
                        : nil
                    list.externalHover(at: last, allowsPinned: true, carrying: .bookmark(favorite.id),
                                       joining: sameWindow && !multiple ? .pinned(favorite.id) : nil,
                                       nestX: nestX)
                }
            } else {
                sourceController?.clearCardDropTargets()
            }
        }) { released in
            self.isDragging = false
            self.scrollNearEdge(at: nil)
            let split = self.splitTarget, index = self.dropIndex
            if !self.isDropTarget { self.clearAim() }
            var landing: NSView? = tile
            if released == nil {
                copy.showsAlternate = false
            } else if inside {
                if mixed {
                    // A set with rows or cards from another grid lands whole at the slot, as on any other grid.
                    var slot = index ?? from
                    slot -= moving.filter { id in
                        guard let at = self.tiles.firstIndex(where: { $0.bookmark?.id == id }) else { return false }
                        return at < slot
                    }.count
                    self.dropIndex = slot
                    self.isDropTarget = true
                    if let dropped = self.onDrop?(favorite, last), dropped.handled {
                        landing = dropped.landing
                    } else {
                        self.isDropTarget = false
                    }
                } else if let split, !multiple {
                    self.onJoin?(favorite, split.id, split.onRight)
                } else if multiple, let onReorderSet = self.onReorderSet {
                    // The bar counts the carried cards where they are; past them, everything is that many places
                    // earlier. The set keeps its grid order.
                    var slot = index ?? from
                    slot -= moving.filter { id in
                        guard let at = self.tiles.firstIndex(where: { $0.bookmark?.id == id }) else { return false }
                        return at < slot
                    }.count
                    onReorderSet(moving, slot)
                } else {
                    // The bar counts the carried favorite where it is; past it, everything is one place earlier.
                    var slot = index ?? from
                    if slot > from { slot -= 1 }
                    if slot != from { self.onReorder?(favorite, slot) }
                }
                copy.showsAlternate = false
                self.layoutSubtreeIfNeeded()
                landing = self.tile(for: favorite.id)
                landing?.scrollToVisible(landing?.bounds ?? .zero)
            } else if let dropped = self.onDrop?(favorite, last), dropped.handled {
                landing = dropped.landing
            } else {
                copy.showsAlternate = false
            }
            self.onDragEnd?(released == nil)
            self.draggingIDs = []
            tile.alphaValue = 1
            copy.land(on: landing)
        }
    }

    /// While true, tiles already in place slide to their new places instead of jumping there.
    private var glides = false

    private func relayout(gliding: Bool) {
        glides = gliding && window != nil
        needsLayout = true
        layoutSubtreeIfNeeded()
        glides = false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        prefetchVisibleIcons()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        prefetchVisibleIcons()
    }

    override func layout() {
        super.layout()
        var all = tiles
        if isDropTarget, tiles.isEmpty { all.append(dropTile) }
        let gap = Tokens.Sidebar.favoriteGap
        // As many columns as fit or were chosen, every tile one size, a shorter last row from the left. A lone
        // favorite is never wider than two would be: half the row, not a long bar around a small icon.
        var columns = foldedSide == nil ? max(2, min(Self.columns(for: bounds.width, count: all.count), all.count)) : 1
        #if DEBUG
        if let columnsOverride { columns = columnsOverride }
        #endif
        let width = foldedSide ?? (bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        // Folded, a split's tile is as tall as its pages' squares; the next starts under it.
        var top: CGFloat = 0
        for (i, tile) in all.enumerated() {
            let row = i / columns, column = i % columns
            let titled = foldedSide != nil && showsTitles
            tile.titledSide = titled ? foldedSide : nil
            tile.titledTrailing = titled && iconsTrailing
            let height = foldedSide.map { $0 * CGFloat(tile.pageCount) + Tokens.Sidebar.foldedGap * CGFloat(tile.pageCount - 1) } ?? rowHeight
            let frame = NSRect(x: (width + gap) * CGFloat(column), y: foldedSide == nil ? (rowHeight + rowGap) * CGFloat(row) : top,
                               width: titled ? bounds.width : width, height: height).integral
            top += height + rowGap
            if glides, tile !== dropTile, tile.frame.width > 0 {
                // A row gaining or losing a column: the tiles change width as they move, on the render server.
                Tokens.Motion.glide(tile, to: frame, resizes: true)
            } else {
                tile.frame = frame
            }
        }
        prefetchVisibleIcons()
    }
}

/// A favorite: a soft gray tile with the site's icon, a split's two icons side by side, or a tile group's three or
/// four small icons placed as its pages are on screen (#203).
final class FavoriteTile: InteractiveView {
    /// The favorite as it is now: renamed or moved to another address, the same tile shows and opens the new one.
    private(set) var bookmark: Bookmark?
    /// A split favorite's other page, or a tile group's other pages, in order, shown with the first in the same tile.
    private(set) var partners: [Bookmark] = []
    /// A tile group's places, in its pages' order; nil for a favorite of one page or a split of two.
    private var regions: [TileRegion]?
    private let icon = FaviconView()
    private let partnerIcon = FaviconView()
    /// A tile group's third and fourth pages' icons.
    private var extraIcons: [FaviconView] = []
    /// Every page's icon view, in order.
    var pageIcons: [FaviconView] { [icon, partnerIcon] + extraIcons }
    /// While a tab is held over this tile's middle: the half it would open in, as a tab row shows it.
    private let dropHalf = ColorView()
    /// 0: would open on the left, 1: on the right, nil: not a split target.
    var splitSide: Int? {
        didSet {
            guard oldValue != splitSide else { return }
            needsLayout = true
            dropHalf.isHidden = splitSide == nil
        }
    }
    /// The page a drag is carrying out of the tile: its icon is faint meanwhile.
    var carriedPage: UUID? {
        didSet {
            guard oldValue != carriedPage, let bookmark else { return }
            for (part, (page, view)) in zip([bookmark] + partners, pageIcons).enumerated() {
                view.alphaValue = page.id == carriedPage ? CarriedCopy.faint : 1
                speakers[part]?.alphaValue = view.alphaValue
            }
        }
    }
    /// Page loaded in the background: shown with a fine edge. Not for sleeping pages or ones not loaded since relaunch,
    /// which look unopened (#205).
    private(set) var isOpen = false { didSet { if oldValue != isOpen { stateDidChange(animated: false) } } }
    /// Picked with ⌘-click or ⇧-click, as a row in the list is: the accent rim marks it.
    var isMarked = false { didSet { if oldValue != isMarked { stateDidChange(animated: false) } } }

    /// Tile style in tab row terms: the current one gets the selected card, a loaded one the open edge, others neither.
    enum Look: Equatable { case closed, open, selected }

    static func look(selected: Bool, loaded: [Bool]) -> Look {
        selected ? .selected : TabRowView.showsOpenCard(pinned: true, loaded: loaded) ? .open : .closed
    }

    /// Whether the open page has left its saved URL (`TabManager.isAway`, as pinned rows): neither the saved URL nor where
    /// it redirects.
    static func isAway(current: URL?, saved: URL, landing: URL?) -> Bool {
        guard let current else { return false }
        let here = TabManager.normalize(current)
        return here != TabManager.normalize(saved) && here != landing.map(TabManager.normalize)
    }

    /// Tooltip: the name, plus the current page while away, like a pinned row's "Original / Current page".
    static func pageName(saved: String, away current: String?) -> String {
        guard let current, !current.isEmpty else { return saved }
        return String(localized: "\(saved) — \(current)", comment: "Tooltip of a favorite whose page moved on from the one it was saved with: the favorite's name, then the page it shows now.")
    }

    /// Which pages, in order, have left their saved URL.
    private(set) var awayParts: [Bool] = []

    /// Each page's open tab, in order (nil when not open).
    private var livePages: [Tab?] { [tab] + partners.indices.map { partnerTabs.indices.contains($0) ? partnerTabs[$0].tab : nil } }
    override var pressSinks: Bool { get { true } set {} }
    var iconImage: NSImage? { icon.image }
    var partnerIconImages: [NSImage?] { Array(pageIcons.dropFirst().prefix(partners.count).map(\.image)) }

    /// In the sidebar folded to icons (#737): a square for each page, one above the other in the group's order, a
    /// hairline between, as a folded row stacks them.
    var stacks = false {
        didSet {
            guard oldValue != stacks else { return }
            // In the column its corners are those of the tabs' tiles.
            let radius = stacks ? Tokens.Sidebar.rowRadius : Tokens.Sidebar.favoriteRadius
            layer?.cornerRadius = radius
            dropHalf.layer?.cornerRadius = radius - Tokens.Metric.dropInset
            needsLayout = true
        }
    }
    /// How many pages the tile shows.
    var pageCount: Int { 1 + partners.count }
    /// The hairlines between a stacked tile's squares.
    private var stackLines: [ColorView] = []

    /// The page a click at `point` opens: the part of the tile it's in, as the pages share the page area; the first
    /// page for a favorite of one.
    func page(at point: NSPoint) -> Bookmark? {
        guard let bookmark else { return nil }
        let pages = [bookmark] + partners, part = self.part(at: point)
        return pages.indices.contains(part) ? pages[part] : bookmark
    }

    /// Which page's part of the tile a point is in, in the pages' order.
    private func part(at point: NSPoint) -> Int {
        guard !partners.isEmpty else { return 0 }
        if stacks {
            let down = isFlipped ? point.y : bounds.height - point.y, gap = Tokens.Sidebar.foldedGap
            return min(partners.count, max(0, Int((down + gap / 2) / max(1, (bounds.height + gap) / CGFloat(pageCount)))))
        }
        let column = point.x > bounds.midX ? 1 : 0
        if let regions, regions.count == pageCount {
            let row = (point.y > bounds.midY) == isFlipped ? 1 : 0
            let cell: UInt8 = 1 << (row * 2 + column)
            return regions.firstIndex { $0.cells & cell != 0 } ?? 0
        }
        return column
    }

    /// The quarters of the tile a page's part covers (`TileRegion.cells`): all four for a favorite of one, a half
    /// each for a split.
    private func cells(ofPart part: Int) -> UInt8 {
        guard !partners.isEmpty else { return 0b1111 }
        if let regions, regions.count == pageCount, regions.indices.contains(part) { return regions[part].cells }
        return part == 0 ? 0b0101 : 0b1010
    }

    /// A stacked tile's square for a page.
    private func square(ofPart part: Int) -> NSRect {
        let gap = Tokens.Sidebar.foldedGap, side = (bounds.height - gap * CGFloat(pageCount - 1)) / CGFloat(pageCount)
        let down = (side + gap) * CGFloat(part)
        return NSRect(x: 0, y: isFlipped ? down : bounds.height - down - side, width: bounds.width, height: side)
    }

    /// The page the × is for: the part under the pointer, or the one tapped.
    private var closingPart = 0 {
        didSet {
            guard oldValue != closingPart else { return }
            needsLayout = true
            refreshClose()
            updateTrackingAreas()
        }
    }
    var closingPage: Bookmark? {
        guard let bookmark else { return nil }
        let pages = [bookmark] + partners, part = voicedPart ?? closingPart
        return pages.indices.contains(part) ? pages[part] : bookmark
    }
    /// The part VoiceOver's unload action is for, while it runs.
    private var voicedPart: Int?
    var onClose: (() -> Void)?
    /// Shown under the pointer on every page that's open, the one you're on too, as a tab's is: a small × for the
    /// page whose part the pointer is on, hanging on that part's own corner of the tile, clear of every icon even
    /// four to a row. One × per page, as a split's row has.
    private static let closeSide = Tokens.Sidebar.favoriteClose
    /// From the tile's top and right edges to the number hint: inside the tile's rounded corner, not on it.
    private static let closeInset = Tokens.Sidebar.favoriteCloseInset
    private lazy var closeButton: IconButton = {
        let button = IconButton(symbol: "xmark", size: Self.closeSide, symbolSize: Tokens.Sidebar.favoriteCloseGlyph, toolTip: String(localized: "Unload Page", comment: "Tooltip of a favorite's close button: unloads its page; the favorite stays."))
        button.tint = Tokens.Color.textSecondary
        button.wantsLayer = true
        button.radius = Self.closeSide / 2
        // A small solid chip with a hairline, so the mark reads cleanly on any icon or tile behind it.
        button.showsFillAtRest = true
        button.layer?.borderWidth = Tokens.Metric.hairline
        button.onClick = { [weak self] _ in self?.onClose?() }
        button.isHidden = true
        addSubview(button)
        return button
    }()

    /// How far the × hangs past its tile's corner: nearly half of it, as far as the sidebar's edge allows.
    static let badgeOverhang = min(Tokens.Sidebar.favoriteClose / 2, Tokens.Sidebar.edge)

    /// A × on a corner of `bounds`: hanging past the side and the top; at the bottom, where the grid has no room
    /// past its last row, it keeps inside the edge.
    static func badgeFrame(in bounds: NSRect, flipped: Bool, right: Bool = true, top: Bool = true) -> NSRect {
        let side = closeSide, out = badgeOverhang
        let x = right ? bounds.maxX - side + out : bounds.minX - out
        let y = top ? (flipped ? bounds.minY - out : bounds.maxY - side + out) : (flipped ? bounds.maxY - side : bounds.minY)
        return NSRect(x: x, y: y, width: side, height: side)
    }

    /// Where a page's × goes: on its part's own corner of the tile, the top right one first, as a single favorite's.
    /// Stacked, on the top right of the page's square.
    func closeFrame(forPart part: Int) -> NSRect {
        if titledSide != nil {
            // Titled, where a row has its ×: at the line's end, in its middle.
            let line = stacks ? square(ofPart: part) : bounds, side = Tokens.Sidebar.rowButton, edge = TabRowView.buttonEdge
            return NSRect(x: titledTrailing ? edge : bounds.width - edge - side, y: round(line.midY - side / 2), width: side, height: side)
        }
        if stacks { return Self.badgeFrame(in: square(ofPart: part), flipped: isFlipped) }
        let cells = cells(ofPart: part)
        // Bits as `TileRegion.cells`: top left, top right, bottom left, bottom right.
        let corner = [0b0010, 0b0001, 0b1000, 0b0100].first { cells & $0 != 0 } ?? 0b0010
        return Self.badgeFrame(in: bounds, flipped: isFlipped, right: corner & 0b1010 != 0, top: corner & 0b0011 != 0)
    }

    /// The × while it shows and `point` (in this tile) is on it, outside the tile too.
    func badgeHit(at point: NSPoint) -> NSView? {
        if let rowClose, !rowClose.isHidden, rowClose.frame.contains(point) { return rowClose }
        return !closeButton.isHidden && closeButton.frame.contains(point) ? closeButton : nil
    }

    /// Whether the × shows: on an open favorite under the pointer or tapped, not over a number hint or a placeholder.
    nonisolated static func showsClose(open: Bool, hovered: Bool, numbered: Bool, placeholder: Bool) -> Bool {
        open && hovered && !numbered && !placeholder
    }

    private func refreshClose() {
        // The page under the pointer, while it's loaded.
        let live = livePages
        let open = live.indices.contains(closingPart) && live[closingPart]?.isLoaded == true
        let shows = Self.showsClose(open: open, hovered: isHovered || touchRevealed, numbered: number != nil, placeholder: isPlaceholder)
        if titledSide != nil {
            // Titled, a row's own × on the page's line; no chip on the corner.
            closeButton.isHidden = true
            closeBacking?.isHidden = true
            if shows, rowClose == nil {
                let button = TabRowView.rowButton("xmark", toolTip: closeButton.toolTip ?? "")
                button.onClick = { [weak self] _ in self?.onClose?() }
                addSubview(button)
                rowClose = button
            }
            if let rowClose, rowClose.isHidden == shows { rowClose.isHidden = !shows; needsLayout = true }
            return
        }
        rowClose?.isHidden = true
        closeButton.isHidden = !shows
        let backed = !closeButton.isHidden
        // Set on each state change, so the edge follows light and dark.
        if backed { closeButton.layer?.borderColor = cgColor(Tokens.Color.controlEdge) }
        if backed, closeBacking == nil {
            let disc = ColorView(color: Tokens.Color.surface)
            disc.layer?.cornerRadius = Self.closeSide / 2
            disc.frame = closeButton.frame
            addSubview(disc, positioned: .below, relativeTo: closeButton)
            closeBacking = disc
        }
        closeBacking?.isHidden = !backed
    }

    /// VoiceOver unloads each open page of a split or tile group with its own action, as on its row.
    private func refreshCloseActions() {
        guard let bookmark, !partners.isEmpty else { setAccessibilityCustomActions(nil); return }
        let live = livePages
        let actions = ([bookmark] + partners).enumerated().compactMap { part, page -> NSAccessibilityCustomAction? in
            guard live[part]?.isLoaded == true else { return nil }
            let name = String(localized: "Unload \(page.title)", comment: "VoiceOver action on a split view's row in the sidebar: unloads one pinned page of it. The name is that page's title.")
            return NSAccessibilityCustomAction(name: name) { [weak self] in
                guard let self else { return false }
                self.voicedPart = part
                defer { self.voicedPart = nil }
                self.onClose?()
                return true
            }
        }
        setAccessibilityCustomActions(actions)
    }

    /// Under the ×, which sits partly off the tile: a solid disc, so it reads the same over the sidebar.
    private var closeBacking: ColorView?

    /// The part of the × outside the tile keeps it hovered.
    private var badgeTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let badgeTracking { removeTrackingArea(badgeTracking) }
        badgeTracking = nil
        // The edge panel answers hover with another app in front, so its parts and the × must too.
        let active: NSTrackingArea.Options = tracksHoverWhileInactive ? .activeAlways : .activeInActiveApp
        let area = NSTrackingArea(rect: closeFrame(forPart: closingPart), options: [.mouseEnteredAndExited, active], owner: self)
        addTrackingArea(area)
        badgeTracking = area
        if let moveTracking { removeTrackingArea(moveTracking) }
        let moves = NSTrackingArea(rect: .zero, options: [.mouseMoved, active, .inVisibleRect], owner: self)
        addTrackingArea(moves)
        moveTracking = moves
    }

    override func mouseEntered(with event: NSEvent) {
        // Only the tile itself lights up; the × past its corner shows once it does.
        if let badgeTracking, event.trackingArea === badgeTracking { return }
        TouchReveal.pointerMoved(over: self)
        super.mouseEntered(with: event)
        trackPart(event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        trackPart(event)
    }

    private var moveTracking: NSTrackingArea?
    /// The part of a split or tile group the pointer moved onto, for the edge sidebar's preview.
    var onHoverPart: ((Bookmark?) -> Void)?
    private var reportedPart: UUID?
    /// The page under the pointer: the part of a split or tile group, or the tile's own.
    var pageUnderPointer: Bookmark? {
        guard let window else { return bookmark }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return bounds.contains(point) ? page(at: point) : bookmark
    }

    /// A split's tile that slid under a pointer that kept still has its × on the page there.
    override func refreshHover(at windowPoint: NSPoint? = nil) {
        super.refreshHover(at: windowPoint)
        guard isHovered, !partners.isEmpty, Self.heldButtons() == 0, let window else { return }
        closingPart = part(at: convert(windowPoint ?? Self.pointer(in: window), from: nil))
    }

    private func trackPart(_ event: NSEvent) { trackPart(at: convert(event.locationInWindow, from: nil)) }

    /// The pointer is at `point` (own coordinates): the part it's on has the ×.
    func trackPart(at point: NSPoint) {
        if bounds.contains(point) { closingPart = part(at: point) }
        let part = !partners.isEmpty && bounds.contains(point) ? page(at: point) : nil
        guard part?.id != reportedPart else { return }
        reportedPart = part?.id
        onHoverPart?(part)
    }

    // MARK: Touch

    /// Shown by a tap as hovering shows it: the × of an open favorite (`TouchReveal`).
    private(set) var touchRevealed = false {
        didSet { if oldValue != touchRevealed { refreshClose() } }
    }

    /// A tap on the tile (at a point in the window), once AppKit's click from it has gone through: the ×  of the page
    /// tapped shows as if hovered.
    func touchTapped(at windowPoint: NSPoint) {
        let point = convert(windowPoint, from: nil)
        if bounds.contains(point) { closingPart = part(at: point) }
        touchRevealed = true
        var area: NSView? = superview
        while let current = area, !(current is SidebarView) { area = current.superview }
        TouchReveal.reveal(self, keptWithin: area) { [weak self] in self?.touchRevealed = false }
    }

    private func addTouchWatch() {
        let watch = TouchWatch()
        watch.onTap = { [weak self] point in self?.touchTapped(at: point) }
        addGestureRecognizer(watch)
    }

    override func mouseExited(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isHovered, bounds.contains(point) || badgeHit(at: point) != nil { return }
        super.mouseExited(with: event)
    }

    #if DEBUG
    var debugCloseButton: IconButton { closeButton }
    var debugRowClose: IconButton? { rowClose }
    var debugPageLabels: [Label] { pageLabels.filter { !$0.isHidden } }
    var debugDropFrame: NSRect { dropHalf.frame }
    #endif

    /// While a page plays sound, or is muted: a small speaker badge on its icon's bottom corner (`SpeakerBadge`), as
    /// a status sits on an avatar. Clicking it mutes that page, or unmutes it. By the page's part, made when first needed.
    private var speakers: [Int: IconButton] = [:]

    private func makeSpeaker(forPart part: Int) -> IconButton {
        let button = IconButton(symbol: "speaker.wave.2", size: Self.closeSide, symbolSize: Tokens.Sidebar.favoriteCloseGlyph,
                                toolTip: String(localized: "Mute Tab", comment: "Tooltip of the speaker on a favorite whose page plays sound."))
        button.tint = Tokens.Color.textSecondary
        SpeakerBadge.style(button)
        button.onClick = { [weak self] _ in
            guard let pages = self?.livePages, pages.indices.contains(part), let page = pages[part] else { return }
            page.setMuted(!page.isMuted)
        }
        button.isHidden = true
        // Under the ×, which takes the click where a narrow tile's part has both in one corner.
        addSubview(button, positioned: .below, relativeTo: closeBacking ?? closeButton)
        speakers[part] = button
        return button
    }

    /// Developer Mode (#141): the icon of a favorite whose open page is in it has the chip a tab's row has
    /// (`FaviconView.developerBadge`), and its tooltip says so, with the host.
    private var inDeveloperMode: Bool { tab?.isDevelopment == true && !isPlaceholder }

    private func refreshDeveloperMode() {
        refreshLoading()
        stateDidChange(animated: false)
    }

    /// The camera or microphone on the icon of a page using it; a split's tile shows none, as its row.
    private func refreshCapture() {
        let mark = partners.isEmpty ? TabRowView.captureMark(for: tab) : nil
        guard icon.capture != mark else { return }
        icon.capture = mark
        refreshSpokenState()
    }

    private func refreshAudio() {
        var sounds = false
        for (part, page) in livePages.enumerated() {
            let shows = page?.showsSpeaker == true
            guard shows || speakers[part]?.isHidden == false else { continue }
            sounds = true
            let button = speakers[part] ?? makeSpeaker(forPart: part)
            if button.isHidden == shows { button.isHidden = !shows; needsLayout = true }
            if !shows { pageIcons[part].speakerCut = nil }
            let muted = page?.isMuted == true
            SpeakerBadge.show(button, muted: muted)
            button.toolTip = muted ? String(localized: "Unmute Tab", comment: "Tooltip of the speaker on a favorite whose page is muted.")
                : String(localized: "Mute Tab", comment: "Tooltip of the speaker on a favorite whose page plays sound.")
        }
        if sounds { refreshSpokenState() }
    }

    /// While ⌘ is held: the number that opens it with ⌘, in the corner its × uses (the × steps aside meanwhile).
    var number: Int? {
        didSet {
            guard oldValue != number else { return }
            if let number {
                let hint = numberHint ?? NumberHintView()
                if numberHint == nil { numberHint = hint; addSubview(hint) }
                hint.number = number
                layoutNumber()
                hint.show(true)
            } else {
                numberHint?.show(false)
            }
            if titledSide != nil { needsLayout = true }
            stateDidChange(animated: false)
        }
    }
    private var numberHint: NumberHintView?
    private weak var tab: Tab?
    private var tabToken: SignalToken?
    /// A split or group favorite's other pages, while open.
    private struct WeakTab { weak var tab: Tab? }
    private var partnerTabs: [WeakTab] = []
    private var partnerTokens: [SignalToken] = []
    /// The wash and the Developer Mode chip follow the space's color as it changes.
    private lazy var themeToken: SignalToken = Brand.themeChanged.observe { [weak self] in
        guard let self else { return }
        self.refreshWash()
        if self.inDeveloperMode { self.icon.developerBadge = Brand.Theme.for(self).badge }
        if self.isMarked { self.refreshLook() }
    }
    /// An icon that arrives later (fetched, or saved by a visit) shows at once, not only after a relaunch.
    private var iconToken: SignalToken?
    var isPlaceholder = false { didSet { icon.isHidden = isPlaceholder; stateDidChange(animated: false) } }

    init(bookmark: Bookmark?, partners: [Bookmark] = []) {
        self.bookmark = bookmark
        self.partners = partners
        super.init(frame: .zero)
        _ = themeToken
        drawsMenu = true
        layer?.cornerRadius = Tokens.Sidebar.favoriteRadius
        layer?.cornerCurve = .continuous
        addSubview(icon)
        partnerIcon.isHidden = partners.isEmpty
        addSubview(partnerIcon)
        makeExtraIcons()
        dropHalf.wantsLayer = true
        dropHalf.layer?.cornerRadius = Tokens.Sidebar.favoriteRadius - Tokens.Metric.dropInset
        dropHalf.layer?.cornerCurve = .continuous
        dropHalf.layer?.borderWidth = Tokens.Metric.dropEdge
        dropHalf.isHidden = true
        addSubview(dropHalf, positioned: .below, relativeTo: icon)
        setAccessibilityRole(.button)
        describe()
        _ = themeToken
        if TouchGestures.isAvailable { addTouchWatch() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The same favorite, changed (renamed, another address, its group laid out anew): its name and icons follow.
    func update(_ bookmark: Bookmark, partners: [Bookmark], regions: [TileRegion]? = nil) {
        let changed = bookmark != self.bookmark || partners != self.partners
        let placed = partners.count > 1 ? regions : nil
        if placed != self.regions { self.regions = placed; needsLayout = true }
        self.bookmark = bookmark
        self.partners = partners
        if closingPart > partners.count { closingPart = 0 }
        makeExtraIcons()
        if changed { describe() }
    }

    /// One icon view for each of a group's third and fourth pages.
    private func makeExtraIcons() {
        while extraIcons.count < partners.count - 1 {
            let view = FaviconView()
            addSubview(view, positioned: .above, relativeTo: partnerIcon)
            extraIcons.append(view)
        }
        partnerIcon.isHidden = partners.isEmpty
        for (i, view) in extraIcons.enumerated() { view.isHidden = i >= partners.count - 1 }
    }

    /// Page names in order; an away page with its current page.
    private var name: String { Words.list(pageNames) }

    /// Each page's own name, in order.
    private var pageNames: [String] {
        guard let bookmark else { return [] }
        let live = livePages
        return ([bookmark] + partners).enumerated().map { i, page in
            let away = awayParts.indices.contains(i) && awayParts[i]
            return Self.pageName(saved: page.title, away: away ? live[i]?.displayTitle : nil)
        }
    }

    private func refreshAway() {
        guard let bookmark else { awayParts = []; return }
        let live = livePages
        let away = ([bookmark] + partners).enumerated().map { i, page in
            live[i].map { Self.isAway(current: $0.url, saved: page.url, landing: $0.pinnedLanding) } ?? false
        }
        guard away != awayParts else { return }
        awayParts = away
        setAccessibilityLabel(name)
        refreshIcon()
    }

    private func describe() {
        let name = self.name
        toolTip = name
        setAccessibilityLabel(name)
        refreshSpokenState()
        refreshCloseActions()
        refreshIcon()
        // Only its own sites' icons arriving redraw it.
        let keys = Set(([bookmark] + partners.map { Optional($0) }).compactMap { $0.flatMap { FaviconStore.shared.iconKey(for: $0.url) } })
        iconToken = FaviconStore.shared.updated.observe { [weak self] key in
            guard let self, keys.contains(key), self.tab?.favicon == nil || self.tab?.isLoading != true else { return }
            self.refreshIcon()
        }
    }

    /// Follows the favorite's page (and a split or group favorite's other pages), so the tile shows the loading ribbon
    /// while it loads, like a tab does, and its open edge only while one of them is loaded.
    func track(_ tab: Tab?, partners: [Tab?] = []) {
        if partners.map({ $0.map(ObjectIdentifier.init) }) != partnerTabs.map({ $0.tab.map(ObjectIdentifier.init) }) {
            partnerTabs = partners.map { WeakTab(tab: $0) }
            partnerTokens = partners.compactMap { $0 }.map { page in
                page.changed.observe { [weak self] change in
                    if change == .webView || change == .url || change == .title || change == .favicon || change == .loading { self?.refreshLoading() }
                    if change == .audio || change == .webView { self?.refreshAudio() }
                }
            }
        }
        guard tab !== self.tab else { refreshLoading(); refreshAudio(); refreshCapture(); return }
        self.tab = tab
        tabToken = tab?.changed.observe { [weak self] change in
            if change == .loading || change == .favicon || change == .webView || change == .url || change == .title { self?.refreshLoading() }
            if change == .audio || change == .webView { self?.refreshAudio() }
            if change == .capture || change == .webView { self?.refreshCapture() }
            if change == .developer { self?.refreshDeveloperMode() }
        }
        refreshLoading()
        refreshAudio()
        refreshCapture()
        refreshDeveloperMode()
    }

    private func refreshLoading() {
        let live = livePages
        for (page, view) in zip(live, pageIcons) {
            view.isLoading = (page?.isLoading ?? false) && !(page?.isSuspended ?? true)
        }
        isOpen = TabRowView.showsOpenCard(pinned: true, loaded: live.compactMap { $0?.isLoaded })
        refreshClose()
        refreshCloseActions()
        refreshAway()
        toolTip = ([name].filter { !$0.isEmpty } + notes).joined(separator: "\n")
        if awayParts.first != true, let image = tab?.displayIcon, !(tab?.isLoading ?? false) { icon.image = image; needsLayout = true }
        refreshAwayIcons()
    }

    /// What the tooltip says after the name. Favorites have no hover card, so it explains an unloaded page (asleep and
    /// memory freed, or not loaded since relaunch). Shown without an edge, like an unopened favorite.
    private var notes: [String] {
        [inDeveloperMode ? TabRowView.developerTip(for: tab?.url) : nil, tab?.notLoadedNote].compactMap { $0 }
    }

    override func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        let tip = super.view(view, stringForToolTip: tag, point: point, userData: data)
        // Titled, its name is drawn beside it.
        return titledSide == nil || tip.isEmpty ? tip : notes.joined(separator: "\n")
    }

    func refreshIcon() {
        guard let bookmark else { return }
        for (i, (partner, view)) in zip(partners, pageIcons.dropFirst()).enumerated() where !isAway(part: i + 1) {
            if let image = partner.displayIcon {
                view.image = image
            } else {
                // Back to its site's icon, not fetched yet: the one you chose doesn't stay meanwhile.
                if view.image.map(IconChoice.isPageIcon) == true { view.image = nil }
            }
        }
        if isAway(part: 0) {
            // Current page's icon: `refreshAwayIcons`.
        } else if let image = bookmark.displayIcon {
            icon.image = image
            needsLayout = true
        } else {
            if icon.image.map(IconChoice.isPageIcon) == true { icon.image = nil; needsLayout = true }
        }
        refreshAwayIcons()
    }

    /// Fetches only when this tile is in view; `refreshIcon` itself reads cached artwork.
    func prefetchMissingIcons() {
        guard let bookmark else { return }
        let live = livePages
        for (i, page) in ([bookmark] + partners).enumerated() {
            if isAway(part: i) {
                if Self.awayIcon(away: true, current: live[i]?.favicon) == nil, page.displayIcon == nil {
                    FaviconStore.shared.prefetch(for: page.url)
                }
            } else if page.displayIcon == nil {
                FaviconStore.shared.prefetch(for: page.url)
            }
        }
    }

    private func isAway(part: Int) -> Bool { awayParts.indices.contains(part) && awayParts[part] }

    /// An away page shows its current page's icon with the saved icon as a small corner badge, so the tile is still
    /// recognizable. Tooltip names both; the menu goes back. Only once that icon is known (`awayIcon`); until then the
    /// saved icon, no badge.
    private func refreshAwayIcons() {
        guard let bookmark else { return }
        let live = livePages
        for (i, (page, view)) in zip([bookmark] + partners, pageIcons).enumerated() {
            let now = Self.awayIcon(away: isAway(part: i), current: live[i]?.favicon)
            view.originalIcon = now == nil ? nil : page.displayIcon ?? FaviconView.globeIcon
            if let now {
                if view.image !== now { view.image = now; needsLayout = true }
            } else if isAway(part: i) {
                guard let own = page.displayIcon else { continue }
                if view.image !== own { view.image = own; needsLayout = true }
            }
        }
    }

    /// Icon for an away page: the current page's once known; nil draws the saved icon with no badge.
    static func awayIcon(away: Bool, current: NSImage?) -> NSImage? { away ? current : nil }

    override func layout() {
        super.layout()
        refreshCardShadowPath()
        // The selected card's top rim follows the tile's width, as the grid's columns change.
        if isSelected, !isPlaceholder { setCardRim(true) }
        // Big enough to read at a glance when the site gives a sharp icon; a small one stays at a tab's 16pt rather
        // than being stretched and blurred.
        let inset = Tokens.Metric.dropInset
        if stacks {
            // The pages stack, so the part a drop takes is the upper or the lower one.
            let lower = (splitSide == 1) == isFlipped
            dropHalf.frame = NSRect(x: inset, y: lower ? bounds.midY : inset, width: bounds.width - inset * 2, height: bounds.height / 2 - inset)
        } else {
            dropHalf.frame = NSRect(x: splitSide == 1 ? bounds.midX : inset, y: inset, width: bounds.width / 2 - inset, height: bounds.height - inset * 2)
        }
        if splitSide != nil {
            let accent = Brand.Theme.for(self).accent
            dropHalf.color = accent.withAlphaComponent(Tokens.Color.dropAlpha)
            dropHalf.layer?.borderColor = cgColor(accent.withAlphaComponent(Tokens.Color.dropEdgeAlpha))
        }
        layoutStackLines()
        let area = iconArea
        if stacks, !partners.isEmpty {
            // Each page's icon alone in its square, at a tab's size, as a folded row draws them.
            let size = Tokens.Sidebar.favicon
            for (part, view) in pageIcons.prefix(pageCount).enumerated() {
                let square = square(ofPart: part)
                view.frame = backingAlignedRect(NSRect(x: area.midX - size / 2, y: square.midY - size / 2, width: size, height: size), options: .alignAllEdgesNearest)
            }
        } else if let regions, regions.count == partners.count + 1, partners.count > 1 {
            // A tile group: a small icon for each page, placed as the pages share the page area, in a grid of two
            // columns and two rows; a half sits across the two cells it covers.
            let rowGap: CGFloat = 2, columnGap = Tokens.Space.x1
            let size = min(Tokens.Sidebar.favicon, floor((area.height - Tokens.Space.x1 * 2 - rowGap) / 2),
                           floor((area.width - inset * 2 - columnGap) / 2))
            let columns = [area.midX - (size + columnGap) / 2, area.midX + (size + columnGap) / 2]
            let top = area.midY + (isFlipped ? -1 : 1) * (size + rowGap) / 2, bottom = area.midY + (isFlipped ? 1 : -1) * (size + rowGap) / 2
            let rows = [top, bottom]
            for (region, view) in zip(regions, pageIcons) {
                let x = region.columns.map { columns[$0] }.reduce(0, +) / CGFloat(region.columns.count)
                let y = region.rows.map { rows[$0] }.reduce(0, +) / CGFloat(region.rows.count)
                view.frame = backingAlignedRect(NSRect(x: x - size / 2, y: y - size / 2, width: size, height: size), options: .alignAllEdgesNearest)
            }
        } else if !partners.isEmpty {
            // A split: both pages' icons side by side, at a tab's size. In the narrowest tiles they move closer, then
            // shrink, so the two always fit inside it.
            let room = area.width - inset * 2
            let gap = max(2, min(Tokens.Space.x1, room - Tokens.Sidebar.favicon * 2))
            let size = min(Tokens.Sidebar.favicon, floor((room - gap) / 2))
            let x = area.minX + (area.width - size * 2 - gap) / 2, y = (area.height - size) / 2
            icon.frame = backingAlignedRect(NSRect(x: x, y: y, width: size, height: size), options: .alignAllEdgesNearest)
            partnerIcon.frame = backingAlignedRect(NSRect(x: x + size + gap, y: y, width: size, height: size), options: .alignAllEdgesNearest)
        } else {
            // Every favorite at one size: a site's own 32px icon is drawn up to it with the best filtering, only a
            // 16px one stays at a tab's size rather than blur.
            // An icon you chose is drawn, never blurred: always the larger size. In the folded column every icon is a tab's size.
            let size = !stacks && icon.image.map { IconChoice.isPageIcon($0) || FaviconStore.sharpSide(of: $0) >= Self.iconSide } == true ? Self.iconSide : Tokens.Sidebar.favicon
            icon.frame = backingAlignedRect(NSRect(x: area.minX + (area.width - size) / 2, y: (area.height - size) / 2, width: size, height: size), options: .alignAllEdgesNearest)
        }
        closeButton.frame = closeFrame(forPart: closingPart)
        rowClose?.frame = closeButton.frame
        closeBacking?.frame = closeButton.frame
        // Each on its icon's bottom corner, its button centered on it.
        for (part, button) in speakers where !button.isHidden { SpeakerBadge.place(button, on: pageIcons[part]) }
        layoutNumber()
        layoutName()
    }

    /// In the folded column widened (#1010): the icons keep to a leading square this wide and the name stands beside
    /// them, where a row's title starts.
    var titledSide: CGFloat? {
        didSet {
            guard titledSide != oldValue else { return }
            if titledSide == nil {
                pageLabels.forEach { $0.isHidden = true }
                rowClose?.isHidden = true
            }
            refreshClose()
            needsLayout = true
        }
    }
    /// Titled: a name a page, each beside its own icon, as a row's title.
    private var pageLabels: [Label] = []
    /// Titled: the page's × as a row has it, at its line's end, in place of the corner's.
    private var rowClose: IconButton?

    /// Where the icons are laid out: the tile, or its leading square with the name beside it.
    private var iconArea: NSRect {
        guard let side = titledSide.map({ min($0, bounds.width) }) else { return bounds }
        return NSRect(x: titledTrailing ? bounds.width - side : 0, y: 0, width: side, height: bounds.height)
    }
    /// On the right: the leading square at the trailing end, the name before it.
    var titledTrailing = false { didSet { if titledTrailing != oldValue { needsLayout = true } } }

    private func layoutName() {
        guard titledSide != nil else { return }
        // Stacked, a line a page; else the one name.
        let names = stacks ? pageNames : [name]
        while pageLabels.count < names.count {
            let label = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textPrimary)
            label.fadesTail = true
            addSubview(label)
            pageLabels.append(label)
        }
        let lead = SidebarRowView.textX - Label.inset
        let closes = rowClose.map { !$0.isHidden } ?? false
        for (i, label) in pageLabels.enumerated() {
            label.isHidden = i >= names.count
            guard i < names.count else { continue }
            // Set again, the same name would be measured and faded from scratch.
            if label.stringValue != names[i] { label.stringValue = names[i] }
            let line = stacks ? square(ofPart: i) : bounds
            // Leave the end of this line for its × or the favorite's keyboard hint.
            let room: CGFloat
            if i == 0, number != nil, let hint = numberHint {
                room = TabRowView.buttonEdge + hint.width + Tokens.Space.x1
            } else {
                room = closes && i == closingPart ? TabRowView.buttonEdge + Tokens.Sidebar.rowButton + Tokens.Space.x1 : SidebarRowView.inset
            }
            var frame = NSRect(x: lead, y: line.minY + label.centeredY(in: line.height), width: max(0, bounds.width - lead - room), height: label.lineHeight)
            if titledTrailing {
                frame.size.width = min(frame.width, label.inkWidth + Label.inset * 2)
                frame.origin.x = bounds.width - lead - frame.width
            }
            label.frame = frame
            label.fadeTail()
        }
    }

    /// A hairline between a stacked tile's squares, inset as a folded row's.
    private func layoutStackLines() {
        let count = stacks ? partners.count : 0
        while stackLines.count < count {
            let line = ColorView(color: Tokens.Color.separator)
            addSubview(line, positioned: .below, relativeTo: icon)
            stackLines.append(line)
        }
        let inset = Tokens.Space.x2
        for (i, line) in stackLines.enumerated() {
            line.isHidden = i >= count
            guard i < count else { continue }
            // In the middle of the gap between two pages.
            let gap = Tokens.Sidebar.foldedGap, edge = isFlipped ? square(ofPart: i).maxY + gap / 2 : square(ofPart: i).minY - gap / 2
            // With names the line runs from the inset by the icons to the row's end, as a split's row has it (#1010).
            let span = titledSide == nil ? NSRect(x: inset, y: 0, width: bounds.width - inset * 2, height: 0)
                : NSRect(x: titledTrailing ? 0 : inset, y: 0, width: bounds.width - inset, height: 0)
            line.frame = backingAlignedRect(NSRect(x: span.minX, y: edge - Tokens.Metric.hairline / 2, width: span.width, height: Tokens.Metric.hairline),
                                            options: .alignAllEdgesNearest)
        }
    }

    /// The number tucked into the top-right corner: the digit alone, one mark as the × is, so it
    /// stays clear of the icon however narrow the tile.
    private func layoutNumber() {
        guard let hint = numberHint, number != nil else { return }
        let edge = Self.closeInset, height = NumberHintView.height
        hint.showsCommand = false
        if titledSide != nil {
            // As on a tab, opposite the icon and centered on the first page's line.
            let x = titledTrailing ? TabRowView.buttonEdge : bounds.width - TabRowView.buttonEdge - hint.width
            hint.frame = NSRect(x: x, y: round(square(ofPart: 0).midY - height / 2), width: hint.width, height: height)
        } else {
            hint.frame = NSRect(x: bounds.width - edge - hint.width, y: isFlipped ? edge : bounds.height - height - edge, width: hint.width, height: height)
        }
    }

    /// VoiceOver says which favorite you're on, which are open and which of its pages play sound, as it does for tab rows.
    private func refreshSpokenState() {
        let state = isSelected ? String(localized: "current tab", comment: "Spoken by VoiceOver after a tab row's name: it's the tab you're on.") : isOpen ? String(localized: "open", comment: "Spoken by VoiceOver after a favorite's name: its page is loaded.") : nil
        let mode = inDeveloperMode ? DeveloperTool.modeName : nil
        let sounds = zip([bookmark].compactMap { $0 } + partners, livePages).map { TabRowView.soundWords(for: $1, page: partners.isEmpty ? nil : $0.title) }
        let capture = partners.isEmpty ? TabRowView.captureWords(for: tab) : nil
        let value = ([state, mode, capture] + sounds).compactMap { $0 }.joined(separator: String(localized: "accessibility.state-separator", defaultValue: ", ", comment: "Separates the states VoiceOver reads after a tab row's name, like “current tab, playing audio”."))
        setAccessibilityValue(value.isEmpty ? nil : value)
        setAccessibilitySelected(isSelected)
    }

    func refreshLook() { stateDidChange(animated: false) }

    override func stateDidChange(animated: Bool) {
        refreshSpokenState()
        // In the space's color, so it follows the space as the tile's own fill does.
        icon.developerBadge = inDeveloperMode ? Brand.Theme.for(self).badge : nil
        let theme = Brand.Theme.for(self)
        if isPlaceholder {
            // Where the first favorite will land: the drop target's look.
            let accent = Brand.Theme.for(self).accent
            layer?.backgroundColor = cgColor(accent.withAlphaComponent(Tokens.Color.dropAlpha))
            layer?.borderColor = cgColor(accent.withAlphaComponent(Tokens.Color.dropEdgeAlpha))
            layer?.borderWidth = Tokens.Metric.dropEdge
            return
        }
        refreshClose()
        if let blend = lookBlend {
            showBlend(blend)
            return
        }
        layer?.set(backgroundColor: cgColor(fill(selected: isSelected, pressed: isPressed, on: washGrounds)), animated: animated && !isHovered, duration: Tokens.Motion.selection)
        Tokens.Motion.withoutAnimation {
            // The picked card wears the accent rim, heavier than the hairline an open or current tile has.
            layer?.borderWidth = isMarked ? Tokens.Metric.focusRing : isSelected ? Tokens.Metric.hairline : 0
            layer?.borderColor = cgColor(isMarked ? theme.accent : Tokens.Chrome.cardEdge)
            setCardShadow(isSelected)
        }
        for button in speakers.values where !button.isHidden { SpeakerBadge.refreshColor(button) }
        setCardRim(isSelected)
    }

    /// The tile's fill on a frame of `grounds`: the selected card on the page you're on and nowhere else; the open wash
    /// while loaded, as a pinned row has; a lighter one under the pointer while closed.
    private func fill(selected: Bool, pressed: Bool = false, on grounds: @autoclosure () -> [NSColor]) -> NSColor {
        if isMarked {
            return Brand.Theme.for(self).accent.withAlphaComponent(isHovered ? 0.26 : 0.2)
        }
        if selected { return isHovered ? Tokens.Chrome.cardHover : Tokens.Chrome.card }
        if pressed { return Tokens.Chrome.tileWash(.pressed, on: grounds()) }
        if isOpen { return Tokens.Chrome.tileWash(isHovered ? .hover : .rest, on: grounds()) }
        return isHovered ? Tokens.Chrome.tileWash(.closedHover, on: grounds()) : Tokens.Chrome.tile
    }

    /// The open wash again for the space now shown, whose frame it lies on.
    func refreshWash() {
        guard lookBlend == nil, !isSelected, isOpen || isHovered || isPressed else { return }
        layer?.set(backgroundColor: cgColor(fill(selected: false, pressed: isPressed, on: washGrounds)), animated: false)
    }

    private static var iconSide: CGFloat { Tokens.Sidebar.favoriteIcon }

    /// Mid-swipe: from how the tile looks here to how it looks in the space coming in, its light or dark and whether
    /// it's the one that space is on, `share` of the way, with the fingers.
    var lookBlend: (from: NSAppearance, to: NSAppearance, space: UUID, share: CGFloat, lit: Bool)? {
        didSet {
            guard lookBlend != nil || oldValue != nil else { return }
            // On the way, only the blend moves.
            if let lookBlend, oldValue != nil, !isPlaceholder {
                showBlend(lookBlend)
                return
            }
            if lookBlend == nil {
                cardShown = -1
                if inkLook != nil {
                    inkLook = nil
                    for view in subviews { view.appearance = nil }
                }
                if let rim = layer?.sublayers?.first(where: { $0.name == "rim" }) { Tokens.Motion.withoutAnimation { rim.opacity = 1 } }
            }
            stateDidChange(animated: false)
        }
    }

    /// The layers a swipe's blend sets: the tile's and its rim's.
    var inkLayers: [CALayer] { [layer].compactMap { $0 } + (layer?.sublayers ?? []).filter { $0.name == "rim" } }

    private var blendEnds: (key: [String], fill: (NSColor, NSColor), edge: (NSColor, NSColor))?
    /// How much of the selected card a swipe shows on this tile: -1 before it has shown any.
    private var cardShown: CGFloat = -1
    /// The look a swipe has given the tile's icons, nil for the window's.
    private var inkLook: NSAppearance?
    /// Whether a blend turns the icons' look too.
    var blendsIcons = true
    #if DEBUG
    /// How many times a blend has turned the icons' look.
    var debugIconTurns = 0
    #endif

    private func showBlend(_ blend: (from: NSAppearance, to: NSAppearance, space: UUID, share: CGFloat, lit: Bool)) {
        let t = blend.share
        // Both ends worked out once a swipe, not on every move.
        let key = [blend.from.name.rawValue, blend.to.name.rawValue, blend.space.uuidString, "\(isSelected)\(blend.lit)\(isOpen)\(isHovered)"]
        if blendEnds?.key != key {
            blendEnds = (key, (fill(selected: isSelected, on: washGrounds).resolved(in: blend.from),
                               fill(selected: blend.lit, on: Brand.Theme.of(Library.shared.space(blend.space)).washGrounds).resolved(in: blend.to)),
                         (Tokens.Chrome.cardEdge.resolved(in: blend.from), Tokens.Chrome.cardEdge.resolved(in: blend.to)))
        }
        guard let ends = blendEnds else { return }
        let shown = ends.fill.0.mixed(t, with: ends.fill.1)
        // How much of the selected card shows: all of it where it's lit, none where it isn't.
        let card = (isSelected ? 1 - t : 0) + (blend.lit ? t : 0)
        let edge = ends.edge.0.mixed(t, with: ends.edge.1)
        // The card's shadow and rim made only as it starts to show; on the way, only how much of them shows.
        if (card > 0) != (cardShown > 0) {
            Tokens.Motion.withoutAnimation { setCardShadow(card > 0) }
            setCardRim(card > 0)
        }
        cardShown = card
        // The icons and their marks are pictures, not colors: they take the look there past halfway.
        let look: NSAppearance? = t >= 0.5 ? blend.to : nil
        if blendsIcons, inkLook !== look {
            #if DEBUG
            debugIconTurns += 1
            #endif
            inkLook = look
            for view in subviews { view.appearance = look }
        }
        Tokens.Motion.withoutAnimation {
            layer?.backgroundColor = shown.cgColor
            layer?.borderWidth = card > 0 ? Tokens.Metric.hairline : 0
            layer?.borderColor = edge.withAlphaComponent(edge.alphaComponent * card).cgColor
            if card > 0 { layer?.shadowOpacity = Float(card) }
            if card > 0, let rim = layer?.sublayers?.first(where: { $0.name == "rim" }) { rim.opacity = Float(card) }
        }
    }
}

/// The row a carried favorite turns into over the tab list: the same row a tab or pinned page has there, a split's or
/// tile group's pages in its parts.
extension TabRowView {
    static func carried(_ favorite: Bookmark, icon: NSImage?, partners: [Bookmark], partnerIcons: [NSImage?]) -> TabRowView {
        let row = carried(named: favorite.title, icon: icon)
        row.configure(parts: partners.enumerated().map { i, page in
            Part(page: nil, name: page.title, icon: partnerIcons.indices.contains(i) ? partnerIcons[i] : nil)
        })
        return row
    }

    /// The row one page alone is carried as.
    static func carried(named name: String, icon: NSImage?) -> TabRowView {
        let row = TabRowView()
        row.bookmarkIcon = icon
        row.fixedTitle = name
        row.configure(tab: nil)
        return row
    }
}
