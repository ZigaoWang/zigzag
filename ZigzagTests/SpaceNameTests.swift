import AppKit
import Testing
@testable import Zigzag

/// Settings › Sidebar › Space names (#1051): off, the name's row goes and everything it did is still reachable.
@MainActor @Suite(.serialized)
struct SpaceNameTests {
    /// A window on a space with `pins` pinned pages and `count` tabs.
    private func inWindow(pins: Int = 2, tabs count: Int = 2, isPrivate: Bool = false, _ body: @MainActor (BrowserWindowController, SidebarListView, [Tab]) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Reading").id
        for i in 0..<pins { _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/kept/\(i)")!, title: "\(9 - i) kept", to: space)) }
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate() }
        manager.adopt((0..<count).map { Tab(url: URL(string: "https://example.com/\($0)")!, title: "\($0)", spaceID: space) }, in: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        settle(controller.sidebar.list)
        try await body(controller, controller.sidebar.list, manager.currentTabs)
    }

    private func settle(_ list: SidebarListView) {
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
    }

    /// `body` with the name turned off, as the switch leaves it, and back on after.
    static func nameless(_ body: @MainActor () async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard, saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        @MainActor func tell() { NotificationCenter.default.post(name: SpaceHeaderView.styleChanged, object: nil) }
        defaults.setVolatileDomain(saved.merging([SpaceHeaderView.shownKey: false]) { $1 }, forName: UserDefaults.argumentDomain)
        tell()
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain); tell() }
        try await body()
    }

    private func tops(_ list: SidebarListView) -> [CGFloat] {
        list.debugItems.compactMap { list.debugFrame(of: $0)?.minY }
    }

    private func titles(_ entries: [MenuPanel.Entry]) -> [String] {
        entries.compactMap { if case .item(let item) = $0 { item.title } else { nil } }
    }

    @Test func offTheRowsCloseUpAndOnTheyAreAsTheyWere() async throws {
        for pins in [2, 0] {
            try await inWindow(pins: pins) { _, list, _ in
                let header = try #require(list.headerView), before = tops(list)
                #expect(!header.isHidden && header.frame.height == SpaceHeaderView.rowHeight)
                await Self.nameless {
                    #expect(header.isHidden)
                    // Every row up by the name's height, the first at the top of the list.
                    #expect(tops(list).dropFirst().elementsEqual(before.dropFirst().map { $0 - SpaceHeaderView.rowHeight }))
                    #expect(list.firstRow.flatMap(list.debugFrame(of:))?.minY == 0)
                    #expect(list.headerHeight == 0)
                }
                #expect(!header.isHidden && tops(list) == before)
            }
        }
    }

    @Test func offAScrolledListHasNothingOverIt() async throws {
        try await inWindow(tabs: 60) { controller, list, _ in
            try await Self.nameless {
                let scroll = try #require(list.enclosingScrollView)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: 200))
                scroll.reflectScrolledClipView(scroll.contentView)
                list.pinHeader()
                #expect(list.headerView?.isHidden == true && list.headerView?.frame.height == 0)
                // The rows show from the list's very top.
                #expect((list.layer?.mask?.frame.minY ?? 0) <= scroll.contentView.bounds.minY + 0.5)
            }
        }
    }

    /// Folding and sorting the pinned tabs had only the name's menu with one space: they're in the sidebar's own then.
    @Test func whatItsMenuHadIsInTheSidebarsOwn() async throws {
        let hide = SidebarMenus.title(of: .hidePins), show = SidebarMenus.title(of: .showPins), sort = SidebarMenus.title(of: .sort)
        try await inWindow { controller, list, _ in
            #expect(!titles(SidebarMenus.blankPanel(controller: controller)).contains { [hide, show, sort].contains($0) })
            let collapsed = SidebarListView.debugCollapsed
            SidebarListView.debugCollapsed = []
            defer { SidebarListView.debugCollapsed = collapsed }
            try await Self.nameless {
                @MainActor func run(_ title: String) throws {
                    for case .item(let item) in SidebarMenus.blankPanel(controller: controller) where item.title == title { item.action(); return }
                    Issue.record("no \(title)")
                }
                let offered = titles(SidebarMenus.blankPanel(controller: controller))
                #expect(offered.contains(hide) && offered.contains(sort) && offered.contains(SidebarMenus.title(of: .editSpace)))
                @MainActor func pinned() -> Int { list.debugItems.count { if case .bookmark = $0 { true } else { false } } }
                #expect(pinned() == 2)
                try run(hide)
                #expect(pinned() == 0)
                try run(show)
                #expect(pinned() == 2)
                try run(sort)
                #expect(Library.shared.bookmarks(in: controller.tabManager.currentSpaceID).map(\.title) == ["8 kept", "9 kept"])
            }
        }
    }

    @Test func editSpaceOpensWhereItDoesWithTheName() async throws {
        var places: [NSRect] = []
        @MainActor func open(_ controller: BrowserWindowController, _ list: SidebarListView) throws {
            controller.openSpaceEditor(controller.tabManager.currentSpaceID, anchor: list.headerView)
            let editor = try #require(SpaceEditorPanel.current)
            places.append(editor.frame)
            editor.close()
        }
        try await inWindow { controller, list, _ in try open(controller, list) }
        try await inWindow { controller, list, _ in try await Self.nameless { try open(controller, list) } }
        #expect(places.count == 2 && places[0] == places[1], "\(places)")
    }

    /// A page let go at the top of the list is pinned first, and just over the tabs with nothing pinned.
    @Test func dropsStillReachThePinnedTabs() async throws {
        for pins in [2, 0] {
            try await inWindow(pins: pins) { controller, list, _ in
                try await Self.nameless {
                    let window = try #require(controller.window)
                    let top = NSPoint(x: list.bounds.midX, y: 2)
                    #expect(list.isPointInPinnedSection(list.convert(top, to: nil)))
                    let drop = list.dropTarget(at: window.convertPoint(toScreen: list.convert(top, to: nil)), allowsPinned: true)
                    #expect(drop.section == .bookmarks && drop.index == 0, "\(pins) pins: \(drop)")
                }
            }
        }
    }

    @Test func aSpaceComingInHasNoNameEither() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        try await inWindow { controller, _, _ in
            let sidebar = controller.sidebar
            _ = Library.shared.addSpace(name: "Next")
            try await Self.nameless {
                _ = sidebar.handleSwipe(try #require(OneSpaceSwipeTests.scroll(0, phase: 1)))
                for _ in 0..<6 { _ = sidebar.handleSwipe(try #require(OneSpaceSwipeTests.scroll(-15, phase: 2))) }
                let pane = try #require(sidebar.debugShownPane)
                #expect(pane.headerView?.isHidden == true)
                #expect(pane.firstRow.flatMap(pane.debugFrame(of:))?.minY == 0)
                _ = sidebar.handleSwipe(try #require(OneSpaceSwipeTests.scroll(0, phase: 8)))
                HoverHold.release()
            }
        }
    }

    @Test func aPrivateWindowStillSaysPrivate() async throws {
        try await inWindow(pins: 0, isPrivate: true) { _, list, _ in
            await Self.nameless {
                #expect(list.privateLabel && list.headerView?.isHidden == false)
                #expect(list.headerHeight == SpaceHeaderView.rowHeight)
            }
        }
    }

    @Test func largeSpaceNamesIsOfferedOnlyWithTheName() async throws {
        let large = String(localized: "Large space names", comment: "A setting in Settings › Sidebar.")
        let item = String(localized: "Large Space Names", comment: "Item in a space's context menu. A checkmark item: shows every space's name large at the top of the sidebar.")
        try await inWindow { controller, _, _ in
            let space = controller.tabManager.currentSpaceID
            @MainActor func offered() -> Bool { SidebarMenus.spaceMenu(for: space, controller: controller).items.contains { $0.title == item } }
            @MainActor func found() -> Bool {
                let settings = SettingsView(pane: .sidebar)
                settings.debugFind(large)
                return settings.debugFound.contains(large)
            }
            #expect(offered() && found())
            await Self.nameless { #expect(!offered() && !found()) }
        }
    }

    @Test func itStartsOnAndTravels() {
        #expect(SpaceHeaderView.isShown)
        #expect(ZigzagBackup.settingKeys.contains(SpaceHeaderView.shownKey) && SyncPreferences.owner(SpaceHeaderView.shownKey).carried)
        let settings = SettingsView(pane: .sidebar)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = settings
        #expect(settings.debugSpaceNamesToggle.isOn)
    }
}
