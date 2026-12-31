import AppKit
import Testing
@testable import Zigzag

/// The bookmarks bar over the page (#630).
@MainActor @Suite(.serialized)
struct BookmarksBarTests {
    /// The bar shown (or not) for the test, put back afterwards.
    static func showing(_ shown: Bool) -> () -> Void {
        let before = UserDefaults.standard.object(forKey: BookmarksBar.key)
        BookmarksBar.isShown = shown
        return {
            if let before { UserDefaults.standard.set(before, forKey: BookmarksBar.key) } else { UserDefaults.standard.removeObject(forKey: BookmarksBar.key) }
            NotificationCenter.default.post(name: BookmarksBar.shownChanged, object: nil)
        }
    }

    static func fill(_ controller: BrowserWindowController, _ count: Int, title: @escaping (Int) -> String = { "Site \($0)" }) {
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in
            for i in 0..<count { tree.add(.page(URL(string: "http://127.0.0.1:9/bar/\(i)")!, title: title(i)), to: tree.bar) }
        }
        controller.root.layoutSubtreeIfNeeded()
    }

    private static func mouse(_ type: NSEvent.EventType, at point: NSPoint, in root: BrowserRootView) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: root.convert(point, to: nil), modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: root.window?.windowNumber ?? 0, context: nil,
                                         eventNumber: 0, clickCount: type == .leftMouseDown ? 1 : 0,
                                         pressure: type == .leftMouseDown ? 1 : 0))
    }

    @Test func theBarIsOffUntilTurnedOnAndSitsOverThePage() async throws {
        let before = UserDefaults.standard.object(forKey: BookmarksBar.key)
        UserDefaults.standard.removeObject(forKey: BookmarksBar.key)
        #expect(!BookmarksBar.isShown)
        if let before { UserDefaults.standard.set(before, forKey: BookmarksBar.key) }
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(false)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .off
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let root = controller.root
        root.layoutSubtreeIfNeeded()
        let without = root.card.frame
        #expect(root.bookmarksBar.isHidden)
        BookmarksBar.isShown = true
        root.layoutSubtreeIfNeeded()
        #expect(!root.bookmarksBar.isHidden)
        let bar = root.bookmarksBar.frame
        // Over the page, across its width, on the traffic lights' and sidebar address's line.
        #expect(bar.minX == root.card.frame.minX && bar.width == root.card.frame.width)
        #expect(bar.minY == 0 && bar.height == BookmarksBarView.heightAlone)
        #expect(bar.midY == Tokens.Sidebar.addressTop / 2)
        #expect(root.cardFrame.minY == bar.maxY)
        #expect(root.card.frame.maxY == without.maxY)
        // Under the bar above the page, directly below it, its chips' own height.
        BrowserRootView.addressBarPlace = .always
        controller.placeAddress()
        root.layoutSubtreeIfNeeded()
        #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5)
        #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
        #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
        BookmarksBar.isShown = false
        root.layoutSubtreeIfNeeded()
        #expect(root.bookmarksBar.isHidden)
    }

    /// Runs `body` with Borderless page set for this process only (the arguments domain), then as it was.
    private static func withBorderless(_ borderless: Bool, _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let before = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = before
        arguments["borderlessPage"] = borderless
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain) }
        try body()
    }

    /// Runs `body` with the top bar at `size` for this test, then as it was.
    private static func withTopBarSize(_ size: TopBarSize, _ body: () throws -> Void) rethrows {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        TopBarView.size = size
        try body()
    }

    /// Under the bar above the page the row is exactly its chips' 26pt height, directly below the bar; with nothing
    /// above it, it keeps the sidebar's top row's line and height, the page starting where its address does (#1091).
    @Test func theUnderBarRowIsItsChipsHeightAndStandaloneKeepsItsLine() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 3)
        let root = controller.root
        for borderless in [true, false] {
            Self.withBorderless(borderless) {
                for choice in [AddressBarPlace.off, .always] {
                    BrowserRootView.addressBarPlace = choice
                    controller.placeAddress()
                    root.needsLayout = true
                    root.layoutSubtreeIfNeeded()
                    let bar = root.bookmarksBar, frame = bar.frame
                    let label = "\(choice), borderless \(borderless)"
                    #expect(bar.chips.count == 3, "\(label)")
                    for chip in bar.chips {
                        #expect(chip.frame.height == BookmarksBarView.chipHeight, "\(label)")
                    }
                    if choice == .always {
                        #expect(frame.height == BookmarksBarView.chipHeight, "\(label)")
                        #expect(abs(frame.minY - root.topBar.frame.maxY) < 0.5, "\(label)")
                        for chip in bar.chips { #expect(abs(chip.frame.minY) < 0.5, "\(label)") }
                    } else {
                        #expect(frame.minY == 0 && frame.height == BookmarksBarView.heightAlone, "\(label)")
                        for chip in bar.chips { #expect(abs(chip.frame.midY - BookmarksBarView.heightAlone / 2) < 0.5, "\(label)") }
                    }
                    #expect(root.cardFrame.minY == frame.maxY, "\(label)")
                }
            }
        }
        // Reduce motion changes transitions, not the row's layout: the same 26pt row and flush page with it on.
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        BrowserRootView.addressBarPlace = .always
        controller.placeAddress()
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight, "reduce motion")
        #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY, "reduce motion")
    }

    /// The Bookmarks Bar's row is part of the bar's travel: a fully hidden bar takes the row out too and leaves the
    /// page at the frame's top with no residual row height, framed or edge to edge, and comes back flush with it
    /// (#1091, #1100).
    @Test(arguments: [TopBarSize.full, .compact], [false, true])
    func theBookmarksRowRidesTheBarOutAndLeavesNoGap(size: TopBarSize, autohide: Bool) async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        Self.withTopBarSize(size) {
            for borderless in [false, true] {
                Self.withBorderless(borderless) {
                    let (controller, done) = BookmarkStoreTests.window()
                    defer { done() }
                    Self.fill(controller, 3)
                    controller.placeAddress()
                    let root = controller.root
                    root.showsTopBar = true
                    root.barHoldsAddress = true
                    root.autohidesBar = autohide
                    root.layoutSubtreeIfNeeded()
                    let label = "\(size), autohide \(autohide), borderless \(borderless)"
                    let top = root.topBar.frame, row = root.bookmarksBar.frame
                    let rowHeight = BookmarksBarView.chipHeight
                    #expect(top.height == root.topBarGeometry.height, "\(label)")
                    #expect(row.height == rowHeight, "\(label)")
                    #expect(abs(row.minY - top.maxY) < 0.5, "\(label)")
                    #expect(abs(root.cardFrame.minY - row.maxY) < 0.5, "\(label)")
                    #expect(root.autohideTravel(at: 0) == top.maxY + rowHeight, "\(label)")
                    #expect(root.maxBarOffset == top.maxY + rowHeight, "\(label)")
                    guard autohide else { return }
                    root.setBarOffset(root.maxBarOffset, animated: false)
                    root.layoutSubtreeIfNeeded()
                    #expect(root.barOffset == root.maxBarOffset, "\(label)")
                    #expect(root.barPutAway && !root.barOnScreen, "\(label)")
                    #expect(root.topBar.frame.maxY <= root.bounds.minY + 0.5, "\(label)")
                    #expect(root.bookmarksBar.frame.maxY <= root.bounds.minY + 0.5, "\(label)")
                    let cardTop = borderless ? 0 : Tokens.Metric.cardInset
                    #expect(abs(root.cardFrame.minY - cardTop) < 0.5, "\(label): no residual gap above the page")
                    #expect(abs(root.card.pageFrame.minY - cardTop) < 0.5, "\(label): page rises to the frame's top")
                    // Back together, exactly where they were.
                    root.setBarOffset(0, animated: false)
                    root.layoutSubtreeIfNeeded()
                    #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5, "\(label)")
                    #expect(abs(root.cardFrame.minY - root.bookmarksBar.frame.maxY) < 0.5, "\(label)")
                    #expect(root.bookmarksBar.frame.height == rowHeight, "\(label)")
                }
            }
        }
    }

    /// The space you're in moved to another profile: that profile's bookmarks at once, no other space needed.
    @Test func theBarFollowsItsSpaceToAnotherProfile() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let library = Library.shared, work = library.addProfile(name: "Bar at Work")
        defer { library.removeProfile(work.id); library.finishedRemovingProfile(work.id) }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 2)
        let page = BookmarkItem.page(URL(string: "http://127.0.0.1:9/bar/work")!, title: "Work's")
        BookmarkStore.shared.update(work.id) { tree in tree.add(page, to: tree.bar) }
        let bar = controller.root.bookmarksBar
        #expect(!bar.chips.contains { $0.itemID == page.id })
        library.setProfile(work.id, forSpace: controller.tabManager.currentSpaceID)
        #expect(controller.bookmarkProfile == work.id)
        #expect(bar.chips.map(\.itemID) == [page.id])
        // Its menus change what the bar shows.
        controller.deleteBookmarks([page.id])
        #expect(bar.chips.isEmpty)
    }

    @Test func iconsOnlyKeepsNamesInEveryWindow() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(false)
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .off
        let defaults = UserDefaults.standard, saved = defaults.object(forKey: BookmarksBar.iconsOnlyKey)
        defer { defaults.set(saved, forKey: BookmarksBar.iconsOnlyKey); restore() }
        BookmarksBar.iconsOnly = false
        let settings = SettingsView(pane: .appearance)
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let row = try #require(all(settings).compactMap { $0 as? FormRow }.first { $0.debugTitle == "Show bookmark icons only" })
        let toggle = try #require(row.control as? Toggle)
        #expect(!row.isAvailable)
        BookmarksBar.isShown = true
        #expect(row.isAvailable && !toggle.isOn)
        let (first, done) = BookmarkStoreTests.window()
        defer { done() }
        let (second, finish) = BookmarkStoreTests.window()
        defer { finish() }
        Self.fill(first, 2) { $0 == 0 ? "Example" : "" }
        BookmarkStore.shared.update(first.bookmarkProfile) { tree in
            tree.add(.folder("Work"), to: tree.bar)
        }
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        let bars = [first.root.bookmarksBar, second.root.bookmarksBar]
        let original = bars.map { $0.chips.map(\.itemID) }
        toggle.onChange?(true)
        #expect(toggle.isOn && defaults.bool(forKey: BookmarksBar.iconsOnlyKey))
        for bar in bars {
            bar.layoutSubtreeIfNeeded()
            try #require(bar.chips.count == 3)
            let chip = bar.chips[0]
            #expect(bar.frame.height == BookmarksBarView.heightAlone)
            #expect(chip.frame.height == BookmarksBarView.chipHeight)
            #expect(!chip.isHidden && chip.isIconOnly && chip.frame.width == BookmarksBarView.chipHeight)
            #expect(chip.toolTip == "Example" && chip.accessibilityLabel() == "Example")
            #expect(!bar.chips[2].isIconOnly)
        }
        let tree = BookmarkStore.shared.tree(first.bookmarkProfile)
        #expect(tree.children(of: tree.bar).first?.title == "Example")
        BookmarksBar.iconsOnly = false
        #expect(!toggle.isOn)
        for bar in bars {
            bar.layoutSubtreeIfNeeded()
            #expect(bar.frame.height == BookmarksBarView.heightAlone)
            #expect(bar.chips[0].frame.height == BookmarksBarView.chipHeight)
            #expect(!bar.chips[0].isIconOnly && bar.chips[0].frame.width > bar.chips[0].frame.height)
            #expect(bar.chips[1].isIconOnly)
        }
        #expect(bars.map { $0.chips.map(\.itemID) } == original)
    }

    /// A bookmark without a name: just its icon, as Chrome, Firefox and Zen show one (#630).
    @Test func aBookmarkWithoutANameIsJustItsIcon() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 2) { $0 == 0 ? "" : "Named" }
        let bar = controller.root.bookmarksBar
        bar.layoutSubtreeIfNeeded()
        let bare = bar.chips[0], named = bar.chips[1]
        #expect(bare.isIconOnly && !named.isIconOnly)
        // As high as the others and as wide as it's high, the usual gap to the next.
        #expect(bare.frame.height == BookmarksBarView.chipHeight && named.frame.height == bare.frame.height)
        #expect(bare.frame.width == bare.frame.height)
        #expect(named.frame.minX - bare.frame.maxX == BookmarksBarView.chipGap)
        // Its icon with the same space on every side, where a named chip's icon is.
        let icon = try #require(bare.subviews.first { $0 is FaviconView }).frame
        let namedIcon = try #require(named.subviews.first { $0 is FaviconView }).frame
        #expect(icon.minX == bare.bounds.width - icon.maxX)
        #expect(icon.minY == bare.bounds.height - icon.maxY)
        #expect(icon.minX == icon.minY && icon.minX == BookmarksBarView.iconInset)
        #expect(icon == namedIcon)
        // No name drawn; its address as its tooltip and for VoiceOver.
        #expect(!bare.subviews.contains { ($0 as? NSTextField).map { !$0.isHidden && !$0.stringValue.isEmpty } ?? false })
        #expect(bare.toolTip == "127.0.0.1:9/bar/0")
        #expect(bare.accessibilityLabel() == "127.0.0.1:9/bar/0")
        // In a folder's menu: its address, in the secondary color.
        let profile = controller.bookmarkProfile
        var folder = UUID()
        BookmarkStore.shared.update(profile) { tree in
            folder = tree.folder(named: "Icons", in: tree.bar)
            tree.add(.page(URL(string: "https://www.nameless.example.com/page")!, title: ""), to: folder)
            tree.add(.page(URL(string: "https://named.example.com/")!, title: "Named"), to: folder)
        }
        let items = bar.entries(for: folder).compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }
        #expect(items.first?.title == "nameless.example.com/page" && items.first?.isQuiet == true)
        #expect(items.dropFirst().first?.title == "Named" && items.dropFirst().first?.isQuiet == false)
    }

    @Test func aClickOpensByItsModifier() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let tab = controller.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/start")!, select: true)
        Self.fill(controller, 2)
        let bar = controller.root.bookmarksBar
        let chip = try #require(bar.chips.first)
        let before = controller.tabManager.currentTabs.count
        bar.activate(chip, event: nil)
        #expect(tab.url?.absoluteString == "http://127.0.0.1:9/bar/0")
        #expect(controller.tabManager.currentTabs.count == before)
        let command = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
        bar.activate(bar.chips[1], event: command)
        #expect(controller.tabManager.currentTabs.count == before + 1)
        #expect(controller.tabManager.selectedTab === tab)
        // Its name, cut short past the most a chip takes.
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in tree.rename(tree.children(of: tree.bar)[0].id, to: String(repeating: "Long name ", count: 20)) }
        controller.root.layoutSubtreeIfNeeded()
        #expect(bar.chips[0].frame.width == BookmarksBarView.chipMaxWidth)
    }

    @Test func aFolderOpensItsMenu() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        var folder = UUID()
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in
            folder = tree.folder(named: "Reading", in: tree.bar)
            tree.add(.page(URL(string: "http://127.0.0.1:9/r/1")!, title: "One"), to: folder)
            let inner = tree.folder(named: "Inner", in: folder)
            tree.add(.page(URL(string: "http://127.0.0.1:9/r/2")!, title: "Two"), to: inner)
        }
        let entries = controller.root.bookmarksBar.entries(for: folder)
        let titles = entries.compactMap { entry -> String? in if case .item(let item) = entry { item.title } else { nil } }
        #expect(titles.prefix(2) == ["One", "Inner"])
        #expect(titles.last == String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs."))
        if case .item(let inner) = entries[1] { #expect(inner.submenu != nil) } else { Issue.record("no submenu") }
    }

    /// The middle button on a menu's pages, in a folder inside the folder and in the » menu too (#1054).
    @Test func aMiddleClickInAMenuOpensATabBehind() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { MenuPanel.current?.close(animated: false); done() }
        let window = try #require(controller.window)
        // On screen's list, so an event made for it keeps its window.
        window.orderBack(nil)
        let tab = controller.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/start")!, select: true)
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in
            let folder = tree.folder(named: "Reading", in: tree.bar)
            tree.add(.page(URL(string: "http://127.0.0.1:9/r/1")!, title: "One"), to: folder)
            let inner = tree.folder(named: "Inner", in: folder)
            tree.add(.page(URL(string: "http://127.0.0.1:9/r/2")!, title: "Two"), to: inner)
        }
        Self.fill(controller, 20)
        let bar = controller.root.bookmarksBar
        @MainActor func middle(_ menu: MenuPanel, _ index: Int) throws {
            menu.window?.layoutIfNeeded()
            let point = menu.debugItemPoint(index)
            for type in [NSEvent.EventType.otherMouseDown, .otherMouseUp] {
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)?.cgEvent)
                event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                window.sendEvent(try #require(NSEvent(cgEvent: event)))
            }
        }
        @MainActor func opened() -> [String] { controller.tabManager.currentTabs.compactMap { $0.url?.path }.filter { $0 != "/start" } }

        bar.activate(bar.chips[0], event: nil)
        let menu = try #require(MenuPanel.current)
        // A folder and Open All in Tabs take no middle-click, as a folder in the bar doesn't: the menu stays.
        try middle(menu, 1)
        try middle(menu, 2)
        #expect(MenuPanel.current === menu)
        #expect(opened().isEmpty)
        try middle(menu, 0)
        #expect(MenuPanel.current == nil)
        #expect(opened() == ["/r/1"])
        #expect(controller.tabManager.selectedTab === tab && tab.url?.path == "/start")

        // The folder inside the folder, from its own submenu.
        bar.activate(bar.chips[0], event: nil)
        let again = try #require(MenuPanel.current)
        again.debugOpenSubmenu("Inner")
        try middle(try #require(again.openSubmenu), 0)
        #expect(MenuPanel.current == nil)
        #expect(Set(opened()) == ["/r/1", "/r/2"])

        let click = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        bar.overflow.onClick?(click)
        let rest = try #require(MenuPanel.current)
        rest.layoutSubtreeIfNeeded()
        let shown = bar.shownCount, at = rest.debugItemPoint(0)
        let under = window.contentView?.superview?.hitTest(at).map { "\(type(of: $0)) \($0.frame)" } ?? "nothing"
        try middle(rest, 0)
        #expect(opened().count == 3 && opened().contains("/bar/\(shown - 1)"), "\(opened()), \(shown) shown, \(under) at \(at), menu \(rest.frame)")
        #expect(controller.tabManager.selectedTab === tab)
    }

    @Test func whatDoesntFitIsInTheChevronMenu() async throws {
        #expect(BookmarksBarView.fit([100, 100, 100], in: 400) == 3)
        #expect(BookmarksBarView.fit([100, 100, 100, 100], in: 300) == 2)
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 40)
        let bar = controller.root.bookmarksBar
        #expect(bar.shownCount > 0 && bar.shownCount < 40)
        #expect(!bar.overflow.isHidden)
        let last = try #require(bar.chips.prefix(bar.shownCount).last)
        #expect(last.frame.maxX <= bar.overflow.frame.minX)
        #expect(bar.overflow.frame.maxX <= bar.bounds.width)
    }

    @Test(arguments: [false, true]) func dropsReorderAndBookmark(iconsOnly: Bool) async throws {
        let saved = UserDefaults.standard.object(forKey: BookmarksBar.iconsOnlyKey)
        defer {
            UserDefaults.standard.set(saved, forKey: BookmarksBar.iconsOnlyKey)
            NotificationCenter.default.post(name: BookmarksBar.shownChanged, object: nil)
        }
        BookmarksBar.iconsOnly = iconsOnly
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 3)
        let bar = controller.root.bookmarksBar
        let chips = bar.chips
        #expect(bar.drop(at: chips[0].frame.minX + 2) == .at(0))
        #expect(bar.drop(at: chips[1].frame.maxX - 2) == .at(2))
        #expect(bar.drop(at: bar.bounds.width - 40) == .at(3))
        let profile = controller.bookmarkProfile
        let tree = BookmarkStore.shared.tree(profile)
        controller.moveBookmarks([chips[0].itemID], to: tree.bar, at: 3)
        #expect(BookmarkStore.shared.tree(profile).children(of: tree.bar).map(\.title) == ["Site 1", "Site 2", "Site 0"])
        controller.addBookmark(URL(string: "https://dropped.example.com/")!, title: "Dropped", to: tree.bar, at: 0)
        #expect(BookmarkStore.shared.tree(profile).children(of: tree.bar).first?.title == "Dropped")
        controller.sidebarUndo.undo()
        controller.sidebarUndo.undo()
        #expect(BookmarkStore.shared.tree(profile).children(of: tree.bar).map(\.title) == ["Site 0", "Site 1", "Site 2"])
        // A folder's middle takes it in.
        var folder = UUID()
        BookmarkStore.shared.update(profile) { tree in folder = tree.folder(named: "Box", in: tree.bar) }
        controller.root.layoutSubtreeIfNeeded()
        let box = try #require(bar.chips.first { $0.itemID == folder })
        #expect(bar.drop(at: box.frame.midX) == .into(folder))
    }

    /// An address dropped as text is taken; text that may be words too isn't.
    @Test func droppedTextIsTakenOnlyAsAnAddress() {
        func dropped(_ text: String) -> String? {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.setString(text, forType: .string)
            return BookmarksBarView.droppedURL(board)?.0.absoluteString
        }
        #expect(dropped("example.com/a") == "https://example.com/a")
        #expect(dropped("localhost:3000") == "http://localhost:3000")
        for text in ["node:18", "router/", "https://example.com/a is down", "two words"] { #expect(dropped(text) == nil, "\(text)") }
    }

    /// On a touch screen a chip holds as a sidebar row does (#1006); the mouse's menu is unchanged.
    @Test func aHeldChipHoldsLikeARow() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { MenuPanel.current?.close(animated: false); done() }
        Self.fill(controller, 3)
        let bar = controller.root.bookmarksBar
        bar.layoutSubtreeIfNeeded()
        // The mouse's right-click still gets the system menu.
        #expect(!bar.chips[1].drawsMenu)
        try HeldLikeARow.check("bookmarks bar chip") { bar.chips[1] }
    }

    @Test func aRowCarriedFromTheSidebarIsBookmarked() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 2)
        let tab = controller.tabManager.newTab(url: URL(string: "https://carried.example.com/")!, select: false)
        let bar = controller.root.bookmarksBar
        let point = bar.convert(NSPoint(x: bar.chips[0].frame.minX + 2, y: bar.bounds.midY), to: nil)
        controller.listDragOverPage(at: point, item: .tab(tab.id))
        #expect(controller.root.splitDropHint.drop == nil)
        #expect(controller.listDropOnPage(.tab(tab.id)))
        let tree = BookmarkStore.shared.tree(controller.bookmarkProfile)
        #expect(tree.children(of: tree.bar).first?.url == tab.url)
        // Off the bar, it's the page's split again.
        controller.listDragOverPage(at: nil, item: .tab(tab.id))
        #expect(!bar.dropCarried(tab.url!, title: ""))
    }

    @Test func aRowCarriedOverTheBarAndBackChangesNothing() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 2)
        let manager = controller.tabManager, space = Library.shared.spaces[0].id
        let tabs = (0..<3).map { Tab(url: URL(string: "https://example.com/bar-trip/\($0)"), title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let window = try #require(controller.window)
        // On screen, behind the other windows: a drag finds the list under the pointer among the windows there.
        window.setFrameOrigin(NSPoint(x: 100, y: 100))
        window.orderBack(nil)
        window.layoutIfNeeded()
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        let order = manager.tabs(in: space).map(\.id)
        let row = try #require(list.row(for: tabs[2]) as? TabRowView)
        let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let bar = controller.root.bookmarksBar
        let overBar = bar.convert(NSPoint(x: bar.chips[0].frame.minX + 2, y: bar.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(row.onDragStart?(down) == true)
        // Up over the bar, then back down to its own place a little to the right of where it was picked up.
        finger.move(to: NSPoint(x: start.x, y: start.y + 40))
        finger.move(to: overBar)
        let back = NSPoint(x: start.x + SidebarListView.folderIndent * 1.5, y: start.y)
        finger.move(to: back)
        #expect(list.debugInsertionLine == nil)
        finger.release(at: back)
        let tree = BookmarkStore.shared.tree(controller.bookmarkProfile)
        #expect(tree.children(of: tree.bar).count == 2)
        #expect(manager.tabs(in: space).map(\.id) == order)
        #expect(tabs.allSatisfy { $0.parentID == nil })
    }

    @Test func settingsFollowsTheMenu() async throws {
        let restore = Self.showing(false)
        defer { restore() }
        let settings = SettingsView(pane: .appearance)
        settings.layoutSubtreeIfNeeded()
        #expect(!settings.debugBookmarksBarSwitch.isOn)
        BookmarksBar.isShown = true
        #expect(settings.debugBookmarksBarSwitch.isOn)
        BookmarksBar.isShown = false
        #expect(!settings.debugBookmarksBarSwitch.isOn)
    }

    /// Pulling the top bar grip past Full turns the bar on through the existing setting: Settings, menu, every
    /// window, defaults and the sync/backup key lists all follow (#1093).
    @Test func pullingTheGripTurnsOnTheBarForEveryWindowAndSettings() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(false)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        UserDefaults.standard.set(TopBarSize.compact.rawValue, forKey: key)
        NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        let settings = SettingsView(pane: .appearance)
        let (first, doneFirst) = BookmarkStoreTests.window()
        defer { doneFirst() }
        let (second, doneSecond) = BookmarkStoreTests.window()
        defer { doneSecond() }
        Self.fill(first, 2)
        first.placeAddress()
        second.placeAddress()
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        #expect(!BookmarksBar.isShown && !first.root.showsBookmarksBar && !second.root.showsBookmarksBar)
        #expect(!settings.debugBookmarksBarSwitch.isOn)
        #expect(BookmarksBar.menuTitle(shown: false) == "Show Bookmarks Bar")
        #expect(!first.root.topBar.grip.isHidden)
        let geometry = first.root.topBarGeometry
        #expect(abs(first.root.topBar.frame.height - geometry.compactHeight) < 0.5)
        let bar = first.root.topBar.frame
        first.root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
        first.root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + (geometry.fullHeight - geometry.compactHeight) + BrowserRootView.bookmarksPullThreshold + 2))
        first.root.layoutSubtreeIfNeeded()
        #expect(first.root.topBar.grip.targetLabel.stringValue == "Show bookmarks bar")
        #expect(!BookmarksBar.isShown && !UserDefaults.standard.bool(forKey: BookmarksBar.key))
        first.root.endTopBarResize()
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        #expect(BookmarksBar.isShown && UserDefaults.standard.bool(forKey: BookmarksBar.key))
        #expect(settings.debugBookmarksBarSwitch.isOn)
        #expect(BookmarksBar.menuTitle(shown: BookmarksBar.isShown) == "Hide Bookmarks Bar")
        #expect(ZigzagBackup.settingKeys.contains(BookmarksBar.key) && SyncPreferences.owner(BookmarksBar.key).carried)
        #expect(TopBarView.size == .full && UserDefaults.standard.string(forKey: key) == TopBarSize.full.rawValue)
        for root in [first.root, second.root] {
            let rootGeometry = root.topBarGeometry
            #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden)
            #expect(abs(root.topBar.frame.height - rootGeometry.fullHeight) < 0.5)
            #expect(root.topBar.previewHeight == nil)
            #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
            #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5)
            #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
        }
        #expect(first.root.bookmarksBar.chips.count == 2)
    }

    /// Releasing just below the threshold after dragging past it, with no drag event in between, leaves the
    /// bookmarks bar off in every window and the menu unchanged (#1093).
    @Test func releasingJustBelowThePullThresholdAfterDraggingPastKeepsTheBarOffInEveryWindow() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(false)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        UserDefaults.standard.set(TopBarSize.full.rawValue, forKey: key)
        NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        let settings = SettingsView(pane: .appearance)
        let (first, doneFirst) = BookmarkStoreTests.window()
        defer { doneFirst() }
        let (second, doneSecond) = BookmarkStoreTests.window()
        defer { doneSecond() }
        first.placeAddress()
        second.placeAddress()
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        #expect(!BookmarksBar.isShown && !first.root.showsBookmarksBar && !second.root.showsBookmarksBar)
        #expect(!settings.debugBookmarksBarSwitch.isOn)
        #expect(BookmarksBar.menuTitle(shown: BookmarksBar.isShown) == "Show Bookmarks Bar")
        let geometry = first.root.topBarGeometry
        let bar = first.root.topBar.frame
        let otherHeight = second.root.topBar.frame.height
        let start = NSPoint(x: bar.midX, y: bar.maxY)
        let past = NSPoint(x: bar.midX, y: bar.maxY + BrowserRootView.bookmarksPullThreshold + 2)
        let below = NSPoint(x: bar.midX, y: bar.maxY + BrowserRootView.bookmarksPullThreshold - 1)
        let grip = first.root.topBar.grip
        grip.mouseDown(with: try Self.mouse(.leftMouseDown, at: start, in: first.root))
        grip.mouseDragged(with: try Self.mouse(.leftMouseDragged, at: past, in: first.root))
        #expect(grip.offersBookmarksBar && grip.targetLabel.stringValue == "Show bookmarks bar")
        // The pointer comes back just below the threshold before mouseUp, with no drag event in between.
        grip.mouseUp(with: try Self.mouse(.leftMouseUp, at: below, in: first.root))
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        #expect(!BookmarksBar.isShown && !UserDefaults.standard.bool(forKey: BookmarksBar.key))
        #expect(!settings.debugBookmarksBarSwitch.isOn)
        #expect(BookmarksBar.menuTitle(shown: BookmarksBar.isShown) == "Show Bookmarks Bar")
        for root in [first.root, second.root] {
            #expect(!root.showsBookmarksBar && root.bookmarksBar.isHidden)
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
        }
        #expect(abs(second.root.topBar.frame.height - otherHeight) < 0.5)
        #expect(first.root.topBar.previewHeight == nil && !grip.isDragging && !grip.offersBookmarksBar)
        #expect(grip.targetLabel.stringValue.isEmpty && grip.targetBadge.isHidden)
    }

    /// Releasing past the threshold still pulls the bookmarks bar out and turns it on in every window (#1093).
    @Test func releasingPastThePullThresholdWithTheMouseTurnsOnTheBarInEveryWindow() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(false)
        defer { restore() }
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        UserDefaults.standard.set(TopBarSize.compact.rawValue, forKey: key)
        NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        let settings = SettingsView(pane: .appearance)
        let (first, doneFirst) = BookmarkStoreTests.window()
        defer { doneFirst() }
        let (second, doneSecond) = BookmarkStoreTests.window()
        defer { doneSecond() }
        first.placeAddress()
        second.placeAddress()
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        #expect(!BookmarksBar.isShown && !first.root.showsBookmarksBar && !second.root.showsBookmarksBar)
        let geometry = first.root.topBarGeometry
        let bar = first.root.topBar.frame
        let gap = geometry.fullHeight - geometry.compactHeight
        let start = NSPoint(x: bar.midX, y: bar.maxY)
        let past = NSPoint(x: bar.midX, y: bar.maxY + gap + BrowserRootView.bookmarksPullThreshold + 20)
        let release = NSPoint(x: bar.midX, y: bar.maxY + gap + BrowserRootView.bookmarksPullThreshold + 1)
        let grip = first.root.topBar.grip
        grip.mouseDown(with: try Self.mouse(.leftMouseDown, at: start, in: first.root))
        grip.mouseDragged(with: try Self.mouse(.leftMouseDragged, at: past, in: first.root))
        #expect(grip.offersBookmarksBar && grip.targetLabel.stringValue == "Show bookmarks bar")
        // The release moves back but stays past the threshold, with no drag event in between.
        grip.mouseUp(with: try Self.mouse(.leftMouseUp, at: release, in: first.root))
        first.root.layoutSubtreeIfNeeded()
        second.root.layoutSubtreeIfNeeded()
        #expect(BookmarksBar.isShown && UserDefaults.standard.bool(forKey: BookmarksBar.key))
        #expect(settings.debugBookmarksBarSwitch.isOn)
        #expect(BookmarksBar.menuTitle(shown: BookmarksBar.isShown) == "Hide Bookmarks Bar")
        for root in [first.root, second.root] {
            let rootGeometry = root.topBarGeometry
            #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden)
            #expect(abs(root.topBar.frame.height - rootGeometry.fullHeight) < 0.5)
            #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
        }
    }

    @Test func itsMenusOfferWhatTheyCanDo() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        _ = controller.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/start")!, select: true)
        let menu = controller.root.bookmarksBar.backgroundMenu(in: controller).items.filter { !$0.isSeparatorItem }
        #expect(menu.count == 3)
        #expect(menu.last?.title == BookmarksBar.menuTitle(shown: true))
        #expect(menu.first?.title == BrowserWindowController.bookmarkPageTitle)
    }

    @Test func anEmptyBarSaysWhatItsFor() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        BookmarkStore.shared.update(profile) { tree in tree.remove(tree.children(of: tree.bar).map(\.id)) }
        #expect(controller.root.bookmarksBar.showsEmptyLine)
        Self.fill(controller, 1)
        #expect(!controller.root.bookmarksBar.showsEmptyLine)
    }

    @Test func theBarStaysOutOfFullScreenPages() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let root = controller.root
        root.isImmersive = true
        root.layoutSubtreeIfNeeded()
        #expect(!root.bookmarksBarShown)
        #expect(root.bookmarksBar.isHidden)
        root.isImmersive = false
        root.layoutSubtreeIfNeeded()
        #expect(root.bookmarksBarShown)
        #expect(!root.bookmarksBar.isHidden)
    }

    /// The sidebar comes, goes, folds or changes sides: the bookmarks travel with the page, from where they were.
    @Test(.animationsOn, arguments: [AddressBarPlace.off, .always]) func theBookmarksGlideWithThePage(place: AddressBarPlace) async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let before = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = before }
        BrowserRootView.addressBarPlace = place
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        Self.fill(controller, 3)
        controller.placeAddress()
        let root = controller.root, bar = root.bookmarksBar
        func x(_ chip: BookmarkChip) -> CGFloat { bar.frame.minX + chip.frame.minX }
        func settle() {
            root.needsLayout = true
            root.layoutSubtreeIfNeeded()
            bar.chips.forEach { $0.layer?.removeAllAnimations() }
        }
        let changes: [(String, () -> Void)] = [
            ("folds", { root.setSidebarForm(.folded, animated: true) }), ("goes", { root.setSidebarForm(.hidden, animated: true) }),
            ("comes folded", { root.setSidebarForm(.folded, animated: true) }), ("unfolds", { root.setSidebarForm(.full, animated: true) }),
            ("goes whole", { root.setSidebarForm(.hidden, animated: true) }), ("comes whole", { root.setSidebarForm(.full, animated: true) }),
            ("goes right", { root.setSidebarOnRight(true, animated: true) }), ("goes left", { root.setSidebarOnRight(false, animated: true) }),
        ]
        settle()
        for (name, change) in changes {
            let old = bar.chips.map(x)
            change()
            let new = bar.chips.map(x)
            for (i, chip) in bar.chips.enumerated() where abs(old[i] - new[i]) > 0.5 {
                let glide = try #require(chip.layer?.animation(forKey: "glide") as? CABasicAnimation, "\(name): bookmark \(i) jumps")
                let from = try #require(glide.fromValue as? CATransform3D)
                #expect(abs(from.m41 - (old[i] - new[i])) < 0.5, "\(name): bookmark \(i) starts \(from.m41) off, not \(old[i] - new[i])")
            }
            settle()
            #expect(bar.chips.map(x) == new, "\(name): the bookmarks move again once it's over")
        }
        #expect(!root.isFolded && !root.sidebarOnRight)
    }

    @Test func everyWindowsBarFollowsAChange() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (first, doneFirst) = BookmarkStoreTests.window()
        defer { doneFirst() }
        let (second, doneSecond) = BookmarkStoreTests.window()
        defer { doneSecond() }
        let count = first.root.bookmarksBar.chips.count
        first.addBookmark(URL(string: "https://both.example.com/")!, title: "Both", to: BookmarkStore.shared.tree(first.bookmarkProfile).bar)
        #expect(first.root.bookmarksBar.chips.count == count + 1)
        #expect(second.root.bookmarksBar.chips.count == count + 1)
    }

    @Test func aPrivateWindowOnlyOpensBookmarks() async throws {
        await BookmarkStoreTests.loaded()
        let restore = Self.showing(true)
        defer { restore() }
        let (normal, doneNormal) = BookmarkStoreTests.window()
        defer { doneNormal() }
        Self.fill(normal, 1)
        let (controller, done) = BookmarkStoreTests.window(isPrivate: true)
        defer { done() }
        _ = controller.tabManager.newTab(url: URL(string: "https://private.example.com/")!, select: true)
        let profile = controller.bookmarkProfile
        let before = BookmarkStore.shared.tree(profile)
        #expect(!controller.canBookmarkPage)
        controller.bookmarkPage(nil)
        controller.addBookmark(URL(string: "https://x.example.com/")!, title: nil, to: before.bar)
        controller.deleteBookmarks(before.children(of: before.bar).map(\.id))
        #expect(BookmarkStore.shared.tree(profile) == before)
        // Its bar shows them, to open, never to change.
        let chip = try #require(controller.root.bookmarksBar.chips.first)
        let titles = controller.bookmarkMenu(for: [chip.itemID]).items.map(\.title)
        #expect(!titles.contains(BrowserWindowController.deleteTitle))
        #expect(!controller.root.bookmarksBar.backgroundMenu(in: controller).items.contains { $0.title == BrowserWindowController.bookmarkPageTitle })
    }
}
