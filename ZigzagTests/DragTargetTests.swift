import AppKit
import Testing
@testable import Zigzag

/// Where a drag in the sidebar lands, followed point by point down and up the sidebar in every arrangement of
/// favorites, pinned tiles, pinned rows and folders (#670). What a mark changes on screen never changes what the
/// pointer is over.
@MainActor @Suite(.serialized)
struct DragTargetTests {
    enum Pins: String, CaseIterable { case tiles, rows, both, neither, folders }
    enum Form: String, CaseIterable { case open, topBar, onRight, topBarRight, folded, foldedTopBar, widened, out }
    enum Carried: String, CaseIterable { case tab, row, filed, tile }

    /// One arrangement of the sidebar.
    struct Case: Sendable, CustomTestStringConvertible {
        var form: Form, pins: Pins, favorites = 0, setting = false
        var testDescription: String { "\(form), \(pins), \(favorites) favorites, as tiles \(setting)" }
        nonisolated static let sweeps = Form.allCases.flatMap { form in Pins.allCases.flatMap { pins in [0, 2].map { Case(form: form, pins: pins, favorites: $0) } } }
        nonisolated static let drops = [Form.open, .foldedTopBar].flatMap { form in
            [Pins.tiles, .folders, .neither].flatMap { pins in [false, true].map { Case(form: form, pins: pins, setting: $0) } }
        }
    }

    /// The part of the sidebar that shows the mark, top to bottom.
    private enum Region: Int { case favorites, tiles, pinned, tabs }

    private struct Mark: Equatable, CustomStringConvertible {
        var region: Region?
        var detail = ""
        var description: String { region.map { "\($0) \(detail)" } ?? "none" }
    }

    /// The mark, and where everything it could push is.
    private struct Look: Equatable, CustomStringConvertible {
        var marks: [Mark]
        var frames: [NSRect]
        var region: Region? { marks.first?.region }
        var description: String { "\(marks) \(frames.map { "\(Int($0.minY))+\(Int($0.height))" })" }
    }

    @MainActor private final class Stage {
        let controller: BrowserWindowController
        let space: UUID
        let first: Tab
        var tab: Tab
        var row: Bookmark?
        var filed: Bookmark?
        var tile: Bookmark?
        var sidebar: SidebarView { controller.sidebar }
        var list: SidebarListView { controller.sidebar.list }
        var carriesTile = false

        init(controller: BrowserWindowController, space: UUID, first: Tab, tab: Tab) {
            self.controller = controller
            self.space = space
            self.first = first
            self.tab = tab
        }

        func layout() {
            controller.root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
        }

        private func gridMark(_ grid: FavoritesView, _ region: Region, own: Bool) -> Mark? {
            guard grid.isDropTarget || own && (grid.dropIndex != nil || grid.splitTarget != nil) else { return nil }
            if let split = grid.splitTarget { return Mark(region: region, detail: "onto \(split.id) \(split.onRight)") }
            return Mark(region: region, detail: "slot \(grid.dropIndex ?? -1)")
        }

        private var newTabFrame: NSRect? {
            list.subviews.first { $0 is NewTabRowView && !$0.isHidden }.map { $0.convert($0.bounds, to: nil) }
        }

        func look() -> Look {
            var marks = [gridMark(sidebar.favorites, .favorites, own: false), gridMark(sidebar.pinnedTiles, .tiles, own: carriesTile)].compactMap { $0 }
            if let split = list.externalSplitTarget {
                marks.append(Mark(region: split.page.isTab ? .tabs : .pinned, detail: "onto \(split.page) \(split.onRight)"))
            } else if let split = list.debugSplitCandidate {
                marks.append(Mark(region: controller.tabManager.tab(with: split.id)?.bookmarkID == nil && Library.shared.bookmark(split.id) == nil ? .tabs : .pinned,
                                  detail: "onto \(split.id) \(split.onRight)"))
            } else if let section = list.debugDragSection(), section == "tabs" || list.debugDragDropIndex() != nil {
                // Above the list it names the pinned rows with no place there: no line shows, and a drop changes nothing.
                marks.append(Mark(region: section == "tabs" ? .tabs : .pinned, detail: "at \(list.debugDragDropIndex() ?? -1)"))
            } else if list.debugDragSection() == nil, let folder = list.subviews.first(where: { ($0 as? FolderRowView)?.isDropTarget == true }) {
                marks.append(Mark(region: .pinned, detail: "into \(Int(folder.frame.minY))"))
            } else if list.debugDragDropIndex() == nil, let line = list.lineScreenRect {
                let boundary = newTabFrame?.midY ?? 0
                let y = controller.window!.convertPoint(fromScreen: NSPoint(x: line.midX, y: line.midY)).y
                marks.append(Mark(region: y < boundary ? .tabs : .pinned, detail: "line"))
            }
            let views: [NSView] = [sidebar.favorites, sidebar.pinnedTiles, list.enclosingScrollView ?? list]
            return Look(marks: marks, frames: views.map { $0.isHidden ? .zero : $0.convert($0.bounds, to: nil) })
        }

        func grab(_ carried: Carried) throws -> (TouchCarry, NSPoint) {
            layout()
            carriesTile = carried == .tile
            let view: NSView? = switch carried {
            case .tab: list.row(for: tab)
            case .row: row.flatMap { list.row(forBookmark: $0.id) }
            case .filed: filed.flatMap { list.row(forBookmark: $0.id) }
            case .tile: tile.flatMap { sidebar.pinnedTiles.tile(for: $0.id) }
            }
            let from = try #require(view as? InteractiveView)
            let start = from.convert(NSPoint(x: from.bounds.midX, y: from.bounds.midY), to: nil)
            let window = try #require(controller.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil }
            #expect(from.onDragStart?(down) == true)
            return (finger, start)
        }

        /// The sidebar as it was made, before whatever was dropped since.
        func reset(to library: Library.Snapshot) {
            let manager = controller.tabManager
            // The carried tab may be pinned now, and in no list of tabs.
            if !tab.isClosed { manager.close(tab) }
            Library.shared.restore(library)
            _ = manager.close(manager.tabs(in: space).filter { $0 !== first })
            let tabs = ["B", "C"].map { manager.newTab(url: URL(string: "http://127.0.0.1:9/drag/\($0)"), spaceID: space, select: false, title: $0) }
            tab = tabs[0]
            manager.select(first)
            controller.reloadPinnedTiles()
            list.reload(animated: false)
            layout()
        }

        /// One move, then what a frame on screen would show.
        func move(_ finger: TouchCarry, to point: NSPoint) -> Look {
            finger.move(to: point)
            layout()
            return look()
        }

        /// Whether a height is near where one part of the sidebar ends and another starts, as they are now.
        func isNearEdge(_ y: CGFloat) -> Bool {
            let header = list.subviews.first { $0 is SpaceHeaderView && !$0.isHidden }.map { $0.convert($0.bounds, to: nil) }
            let parts = [sidebar.favorites, sidebar.pinnedTiles].filter { !$0.isHidden && $0.bounds.height > 0 }.map { $0.convert($0.bounds, to: nil) }
            return (parts + [header, newTabFrame].compactMap { $0 }).contains { abs($0.minY - y) < 20 || abs($0.maxY - y) < 20 }
        }

        /// The sidebar's height a drag may cross, top first.
        var span: ClosedRange<CGFloat> {
            let whole = sidebar.convert(sidebar.bounds, to: nil)
            let last = newTabFrame?.minY ?? whole.minY
            return max(whole.minY + 60, last - 70)...(whole.maxY - 4)
        }
        func x(_ share: CGFloat) -> CGFloat {
            let grid = sidebar.favorites.superview!.convert(sidebar.favorites.frame, to: nil)
            return grid.minX + grid.width * share
        }
    }

    /// Each window is let go before the next one: a closed one still held hears every change to the library.
    private func staged(_ pins: Pins, _ form: Form, favorites: Int, setting: Bool = false, dark: Bool? = nil, _ body: (Stage) throws -> Void) throws {
        try autoreleasepool { try stagedNow(pins, form, favorites: favorites, setting: setting, dark: dark, body) }
    }

    private func stagedNow(_ pins: Pins, _ form: Form, favorites: Int, setting: Bool, dark: Bool?, _ body: (Stage) throws -> Void) throws {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        let onRight = form == .onRight || form == .topBarRight, topBar = [.topBar, .topBarRight, .foldedTopBar].contains(form)
        arguments["sidebarOnRight"] = onRight
        arguments["addressBarPlace"] = topBar ? "always" : "off"
        arguments[SidebarView.pinnedTilesKey] = setting
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let kept = BrowserRootView.defaults, name = "DragTargetTests.\(UUID().uuidString)"
        BrowserRootView.defaults = UserDefaults(suiteName: name)!
        let before = Library.shared.snapshot
        let look = NSApp.appearance
        if let dark { NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        defer {
            if dark != nil { NSApp.appearance = look }
            Library.shared.restore(before)
            BrowserRootView.defaults.removePersistentDomain(forName: name)
            BrowserRootView.defaults = kept
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
            SidebarView.pressedButtons = { 0 }
        }
        let space = Library.shared.spaces[0].id, profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
        for pin in Library.shared.bookmarks(in: space) { Library.shared.removeBookmark(pin.id) }
        @MainActor func pin(_ title: String, tile: Bool) throws -> Bookmark {
            let page = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/drag/\(title)")!, title: title, to: space))
            Library.shared.showAsTile(tile, [page.id])
            return page
        }
        for i in 0..<favorites { _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/drag/f\(i)")!, title: "F\(i)", in: profile) }
        let tiles = pins == .rows || pins == .neither ? [] : try (0..<5).map { try pin("T\($0)", tile: true) }
        let rows = pins == .tiles || pins == .neither ? [] : try (0..<3).map { try pin("R\($0)", tile: false) }
        var filed: Bookmark?
        if pins == .folders {
            let inside = try (0..<2).map { try pin("I\($0)", tile: false) }
            let folder = try #require(Library.shared.addFolder(named: "Open", with: inside.map(\.id), in: space))
            Library.shared.setFolderOpen(folder.id, true)
            let shut = try pin("S", tile: false)
            let other = try #require(Library.shared.addFolder(named: "Shut", with: [shut.id], in: space))
            Library.shared.setFolderOpen(other.id, false)
            filed = inside[0]
        }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["A", "B", "C"].map { manager.newTab(url: URL(string: "http://127.0.0.1:9/drag/\($0)"), spaceID: space, title: $0) }
        manager.select(tabs[0])
        let folds = [.folded, .foldedTopBar, .widened].contains(form)
        let frame = NSRect(x: 0, y: 0, width: 1000, height: 900)
        let controller = BrowserWindowController(tabManager: manager, frame: frame, sidebarVisible: true, sidebarFolded: folds)
        let window = try #require(controller.window as? BrowserWindow)
        defer { window.close() }
        if let dark { window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        let root = controller.root
        root.setSidebarOnRight(onRight, animated: false)
        controller.placeAddress()
        root.showsTopBar = topBar
        // A short screen can crop the list and start edge scrolling under a stationary pointer.
        positionTabDropWindow(window)
        window.isParked = true
        window.setFrame(NSRect(origin: window.frame.origin, size: frame.size), display: false)
        window.isParked = false
        if form == .out { root.setSidebarForm(.hidden, animated: false) }
        controller.reloadPinnedTiles()
        controller.sidebar.list.reload(animated: false)
        root.layoutSubtreeIfNeeded()
        if form == .out || form == .widened {
            root.debugEdgePointer(NSPoint(x: 20, y: root.bounds.midY))
            root.reveal(true)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            SidebarView.pressedButtons = { 1 }
        }
        let stage = Stage(controller: controller, space: space, first: tabs[0], tab: tabs[1])
        stage.row = rows.dropFirst().first
        stage.filed = filed
        stage.tile = tiles.dropFirst().first
        stage.layout()
        if form == .widened { #expect(controller.sidebar.isWidened) }
        try body(stage)
    }

    private func carried(in pins: Pins) -> [Carried] {
        switch pins {
        case .tiles: [.tab, .tile]
        case .rows: [.tab, .row]
        case .both: [.tab, .row, .tile]
        case .neither: [.tab]
        case .folders: [.tab, .row, .filed, .tile]
        }
    }

    /// A pointer at rest keeps its mark and the layout; one going steadily down, or up, meets the favorites, the
    /// tiles, the pinned rows and the tabs in that order and never one of them twice; one mark at a time. Point by point
    /// near the edges of each part and wherever the mark or the layout just changed, in bigger steps inside them.
    @Test(arguments: Case.sweeps)
    func theTargetNeverGoesBackAndForth(_ at: Case) throws {
        // Across the grid's columns where it has them and where it's folded; the other forms lay out the same way.
        let shares: [CGFloat] = [.open, .foldedTopBar].contains(at.form) ? [0.2, 0.5, 0.8] : [0.5]
        try staged(at.pins, at.form, favorites: at.favorites) { stage in
            let clip = try #require(stage.list.enclosingScrollView?.contentView)
            try #require(stage.list.contentHeight <= clip.bounds.height)
            for carried in carried(in: at.pins) {
                for share in shares {
                    for down in [true, false] {
                        let (finger, _) = try stage.grab(carried)
                        defer { finger.cancel(); stage.layout() }
                        let name = "\(carried) at \(share) \(down ? "down" : "up")"
                        let span = stage.span, x = stage.x(share)
                        var met: [Region] = [], last: Look?, fine = 0
                        var y = down ? span.upperBound : span.lowerBound
                        while span.contains(y) {
                            let point = NSPoint(x: x, y: y)
                            let look = stage.move(finger, to: point), again = stage.move(finger, to: point)
                            try #require(look == again, "\(name), \(Int(y)): at rest \(look) became \(again)")
                            try #require(look.marks.count <= 1, "\(name), \(Int(y)): two marks, \(look)")
                            if let region = look.region, met.last != region {
                                let isNext = met.last.map { down ? $0.rawValue < region.rawValue : $0.rawValue > region.rawValue } ?? true
                                try #require(isNext, "\(name), \(Int(y)): met \(met), then \(region)")
                                met.append(region)
                            }
                            if let last, last.region != look.region || last.frames != look.frames { fine = 20 }
                            last = look
                            let step: CGFloat = fine > 0 || stage.isNearEdge(y) ? 1 : 6
                            fine = max(0, fine - 1)
                            y += down ? -step : step
                        }
                        #expect(met.last == (down ? .tabs : .favorites), "\(name): met \(met)")
                    }
                }
            }
        }
    }

    /// The first favorite's place opens with the pointer in the gap over the tiles, never under them, and closes again.
    @Test(arguments: [Form.open, .topBar, .foldedTopBar], [Carried.tab, .tile])
    func theFirstFavoritesPlaceOpensAboveTheTiles(_ form: Form, _ carried: Carried) throws {
        try staged(.both, form, favorites: 0) { stage in
            let grid = stage.sidebar.pinnedTiles, favorites = stage.sidebar.favorites
            let shut = grid.convert(grid.bounds, to: nil)
            let (finger, _) = try stage.grab(carried)
            defer { finger.cancel() }
            let x = stage.x(0.5)
            for y in [shut.minY - 1, shut.minY - 9, shut.minY + 3] {
                let look = stage.move(finger, to: NSPoint(x: x, y: y))
                #expect(look.region != .favorites && grid.convert(grid.bounds, to: nil) == shut, "at the tiles' bottom, \(y - shut.minY): \(look)")
            }
            let look = stage.move(finger, to: NSPoint(x: x, y: shut.maxY + 3))
            #expect(look.region == .favorites, "\(look)")
            #expect(grid.convert(grid.bounds, to: nil).maxY < shut.maxY, "the tiles make room")
            #expect(favorites.convert(favorites.bounds, to: nil).maxY == shut.maxY, "the place is where the first tile was")
            _ = stage.move(finger, to: NSPoint(x: x, y: shut.minY + 3))
            #expect(!favorites.isDropTarget && grid.convert(grid.bounds, to: nil) == shut, "gone again")
        }
    }

    /// Pages pinned meanwhile, by a live folder or another Mac, or a tab that closed itself: the rows and the line stay
    /// as they are, and what's let go lands between the rows the line showed.
    @Test func itLandsWhereTheLineIsWhenTheListChangedMeanwhile() throws {
        for below in [false, true] {
            try staged(.rows, .open, favorites: 0) { stage in
                let space = stage.space
                let (finger, _) = try stage.grab(.row)
                defer { finger.cancel() }
                @MainActor func titles() -> [String] { Library.shared.bookmarks(in: space).map(\.title) }
                let end = try #require(Library.shared.bookmarks(in: space).first { $0.title == (below ? "R2" : "R0") })
                let row = try #require(stage.list.row(forBookmark: end.id))
                let frame = row.convert(row.bounds, to: nil)
                let point = NSPoint(x: frame.midX, y: below ? frame.minY + 2 : frame.maxY - 2)
                _ = stage.move(finger, to: point)
                let line = try #require(stage.list.debugInsertionLine)
                for i in 0..<3 { _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/drag/n\(i)")!, title: "N\(i)", to: space, at: i) }
                try #require(titles() == ["N0", "N1", "N2", "R0", "R1", "R2"])
                stage.layout()
                #expect(stage.list.debugInsertionLine == line && row.convert(row.bounds, to: nil) == frame, "nothing moves while it's carried")
                finger.release(at: point)
                stage.layout()
                #expect(titles() == (below ? ["N0", "N1", "N2", "R0", "R2", "R1"] : ["N0", "N1", "N2", "R1", "R0", "R2"]), "\(titles())")
            }
        }
        try staged(.neither, .open, favorites: 0) { stage in
            let manager = stage.controller.tabManager
            let more = ["D", "E"].map { Tab(url: URL(string: "http://127.0.0.1:9/drag/\($0)"), title: $0, spaceID: stage.space) }
            manager.adopt(more, in: stage.space)
            stage.list.reload(animated: false)
            stage.layout()
            @MainActor func titles() -> [String] { manager.tabs(in: stage.space).map(\.displayTitle) }
            try #require(titles() == ["A", "B", "C", "D", "E"])
            let (finger, start) = try stage.grab(.tab)
            defer { finger.cancel() }
            let row = try #require(stage.list.row(for: more[0]))
            let point = NSPoint(x: start.x, y: row.convert(row.bounds, to: nil).maxY - 2)
            _ = stage.move(finger, to: point)
            manager.close(stage.first)
            stage.layout()
            finger.release(at: point)
            #expect(titles() == ["C", "B", "D", "E"], "\(titles())")
        }
    }

    /// The folder it's held over is deleted meanwhile: what's carried stays where it was.
    @Test(arguments: [Carried.tab, .row])
    func heldOverAFolderThatGoesItStaysWhereItWas(_ carried: Carried) throws {
        try staged(.folders, .open, favorites: 0) { stage in
            let shut = try #require(Library.shared.folders(in: stage.space).first { $0.name == "Shut" })
            let (finger, _) = try stage.grab(carried)
            defer { finger.cancel() }
            let row = try #require(stage.list.row(forFolder: shut.id) as? FolderRowView)
            let point = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            _ = stage.move(finger, to: point)
            #expect(row.isDropTarget)
            Library.shared.removeFolder(shut.id)
            let after = Library.shared.snapshot
            finger.release(at: point)
            stage.layout()
            #expect(Library.shared.snapshot == after && stage.tab.bookmarkID == nil)
        }
    }

    /// The line between rows and the bar between favorites are the accent of the window's space, given a color after
    /// the sidebar was made.
    @Test func theMarksTakeTheSpacesColor() throws {
        try staged(.neither, .open, favorites: 2) { stage in
            let grid = stage.sidebar.favorites
            Library.shared.setHue(0.33, intensity: 0.8, for: stage.space)
            let accent = grid.cgColor(Brand.Theme.for(grid).accent)
            try #require(accent != grid.cgColor(Brand.Theme.brand.accent))
            let (finger, start) = try stage.grab(.tab)
            defer { finger.cancel() }
            let last = try #require(stage.controller.tabManager.tabs(in: stage.space).last.flatMap { stage.list.row(for: $0) })
            _ = stage.move(finger, to: NSPoint(x: start.x, y: last.convert(last.bounds, to: nil).minY + 2))
            let line = try #require(stage.list.subviews.first { $0 is InsertionLineView && !$0.isHidden }?.subviews.first as? ColorView)
            #expect(line.layer?.backgroundColor == accent)
            let first = try #require(grid.tileIDs.first.flatMap(grid.tile(for:)))
            let frame = first.convert(first.bounds, to: nil)
            _ = stage.move(finger, to: NSPoint(x: frame.maxX + 1, y: frame.midY))
            let bar = try #require(grid.subviews.first { $0 is ColorView && !$0.isHidden } as? ColorView)
            #expect(bar.layer?.backgroundColor == accent)
        }
    }

    /// Where what was carried is kept now.
    private func place(of carried: Carried, on stage: Stage) -> Region {
        let id: UUID? = switch carried {
        case .tab: stage.tab.bookmarkID
        case .row: stage.row?.id
        case .filed: stage.filed?.id
        case .tile: stage.tile?.id
        }
        guard let id, Library.shared.bookmark(id) != nil else { return .tabs }
        if Library.shared.isFavorite(id) { return .favorites }
        return Library.shared.isPinnedTile(id) ? .tiles : .pinned
    }

    /// How many favorites, tiles, pinned pages and tabs there are.
    private func sections(on stage: Stage) -> [Int] {
        [stage.sidebar.favorites.tileIDs.count, stage.sidebar.pinnedTiles.tileIDs.count, Library.shared.bookmarks(in: stage.space).count,
         stage.controller.tabManager.tabs(in: stage.space).count]
    }

    /// With no pinned row yet, the line shows where the first would be, under the space's name or at the top of the
    /// folded column, for a tab as for a tile.
    @Test(arguments: [Form.open, .foldedTopBar], [Pins.neither, .tiles])
    func theLineShowsWhereTheFirstPinnedRowWouldBe(_ form: Form, _ pins: Pins) throws {
        for carried in carried(in: pins) {
            try staged(pins, form, favorites: 0) { stage in
                let scroll = stage.list.enclosingScrollView ?? stage.list
                let name = stage.list.subviews.first { $0 is SpaceHeaderView && !$0.isHidden }.map { $0.convert($0.bounds, to: nil) }
                let top = name?.minY ?? scroll.convert(scroll.bounds, to: nil).maxY
                let (finger, _) = try stage.grab(carried)
                defer { finger.cancel() }
                // In the folded column the grids over the list take its first points.
                let x = stage.x(0.5), heights = name == nil ? (1...20).map { top - CGFloat($0) } : [top + 1]
                let found = heights.map { NSPoint(x: x, y: $0) }.first { stage.move(finger, to: $0).region == .pinned }
                if found == nil, name == nil, carried == .tab { return }
                let point = try #require(found)
                let window = try #require(stage.controller.window), line = try #require(stage.list.lineScreenRect)
                #expect(abs(window.convertFromScreen(line).midY - top) <= 6, "\(carried): \(window.convertFromScreen(line)) under \(top)")
                finger.release(at: point)
                stage.layout()
                #expect(place(of: carried, on: stage) == .pinned)
            }
        }
    }

    /// Let go at the first and last point of each part of the sidebar, going down and up: it's kept where the mark
    /// was, a tile among the tiles and a row among the rows, whatever Pinned tabs as tiles says. With no mark it stays
    /// where it was.
    @Test(arguments: Case.drops)
    func itLandsWhereTheMarkIs(_ at: Case) throws {
        for carried in carried(in: at.pins) {
            for down in [true, false] {
                try staged(at.pins, at.form, favorites: 0, setting: at.setting) { stage in
                    let library = Library.shared.snapshot, sections = self.sections(on: stage)
                    let span = stage.span, x = stage.x(0.5), top = down ? span.upperBound : span.lowerBound
                    var stops: [CGFloat] = [], last: (y: CGFloat, region: Region?)?
                    let (scan, _) = try stage.grab(carried)
                    for y in stride(from: top, through: down ? span.lowerBound : span.upperBound, by: down ? -1 : 1) {
                        let region = stage.move(scan, to: NSPoint(x: x, y: y)).region
                        if let last, last.region != region { stops += [last.y, y] }
                        last = (y, region)
                    }
                    scan.cancel()
                    #expect(stops.count >= 4)
                    for stop in stops {
                        stage.reset(to: library)
                        try #require(self.sections(on: stage) == sections, "as it was before the last drop")
                        let before = place(of: carried, on: stage)
                        let (finger, _) = try stage.grab(carried)
                        var y = top
                        while down ? y > stop : y < stop {
                            _ = stage.move(finger, to: NSPoint(x: x, y: y))
                            y += (down ? -1 : 1) * (abs(y - stop) > 30 ? 6 : 1)
                        }
                        let shown = stage.move(finger, to: NSPoint(x: x, y: stop))
                        finger.release(at: NSPoint(x: x, y: stop))
                        stage.layout()
                        let landed = place(of: carried, on: stage)
                        try #require(landed == shown.region ?? before, "\(carried) \(down ? "down" : "up") to \(Int(stop)): \(shown) but landed in \(landed)")
                    }
                }
            }
        }
    }
}
