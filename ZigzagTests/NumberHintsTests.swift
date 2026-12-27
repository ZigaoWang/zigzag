import AppKit
import Testing
@testable import Zigzag

/// ⌘1–⌘9 and the numbers holding ⌘ shows on the sidebar's places: each shown number goes where it says, and only
/// ⌘ held alone a moment shows them.
struct NumberHintsTests {
    /// With the numbers up, their own keys keep them up while the modifier is held; any other key hides them.
    @MainActor @Test func theNumbersOwnKeysKeepThemShown() {
        let one: UInt16 = 18, five: UInt16 = 23, t: UInt16 = 17
        #expect(NumberHints.keepsShown(keyCode: one, flags: .command, tabsShown: true, spacesShown: false))
        #expect(NumberHints.keepsShown(keyCode: five, flags: .control, tabsShown: false, spacesShown: true))
        // Another key, another modifier with it, or numbers not up yet: they go.
        #expect(!NumberHints.keepsShown(keyCode: t, flags: .command, tabsShown: true, spacesShown: false))
        #expect(!NumberHints.keepsShown(keyCode: one, flags: [.command, .shift], tabsShown: true, spacesShown: false))
        #expect(!NumberHints.keepsShown(keyCode: one, flags: .command, tabsShown: false, spacesShown: false))
        #expect(!NumberHints.keepsShown(keyCode: one, flags: .control, tabsShown: true, spacesShown: false))
    }

    @Test func numbersGoToTheirPlaceAndNineToTheLast() {
        #expect(TabNumbers.index(for: 1, count: 0) == nil)
        #expect(TabNumbers.index(for: 1, count: 12) == 0)
        #expect(TabNumbers.index(for: 8, count: 12) == 7)
        #expect(TabNumbers.index(for: 9, count: 12) == 11)
        #expect(TabNumbers.index(for: 9, count: 3) == 2)
        // Past the end: the last, as before.
        #expect(TabNumbers.index(for: 5, count: 3) == 2)
        #expect(TabNumbers.index(for: 0, count: 3) == nil)
        #expect(TabNumbers.index(for: 10, count: 3) == nil)
    }

    @MainActor private func inWindow(_ body: (BrowserWindowController, UUID, UUID) throws -> Void) rethrows {
        let library = Library.shared
        let before = library.snapshot
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabNumbers.openOnlyKey)
        defaults.removeObject(forKey: TabNumbers.openOnlyKey)
        defer {
            defaults.set(saved, forKey: TabNumbers.openOnlyKey)
            library.restore(before)
        }
        let space = library.addSpace(name: "Numbers", ownProfile: true).id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        try body(controller, space, library.profileID(ofSpace: space))
    }

    @MainActor private func press(_ number: Int, in controller: BrowserWindowController) {
        let item = NSMenuItem()
        item.tag = number
        controller.selectTabByNumber(item)
    }

    @MainActor @Test func numbersOpenSavedPagesByDefaultAndCanSkipThemAll() throws {
        try inWindow { controller, space, profile in
            let manager = controller.tabManager
            let favorite = Library.shared.addFavorite(url: URL(string: "about:blank#favorite")!, title: "Favorite", at: 0, in: profile)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "about:blank#pin")!, title: "Pin", to: space))
            let hints = try #require(controller.numberHints)
            #expect(!TabNumbers.openOnly)
            hints.show(force: true)
            let tile = try #require(controller.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            #expect(tile.number == 1)

            TabNumbers.openOnly = true
            hints.placesChanged()
            #expect(tile.number == nil)
            for number in [1, 9] { press(number, in: controller) }
            #expect(manager.selectedTab == nil)
            #expect(manager.bookmarkTab(for: favorite.id) == nil && manager.bookmarkTab(for: pin.id) == nil)

            TabNumbers.openOnly = false
            press(1, in: controller)
            #expect(manager.selectedTab?.bookmarkID == favorite.id)
            press(9, in: controller)
            #expect(manager.selectedTab?.bookmarkID == pin.id)
        }
    }

    @MainActor @Test func openNumbersCountATileAndTheTabBesideItOnce() throws {
        try inWindow { controller, space, profile in
            let manager = controller.tabManager, library = Library.shared, sidebar = controller.sidebar
            let favorite = library.addFavorite(url: URL(string: "about:blank#favorite")!, title: "Favorite", in: profile)
            let pin = try #require(library.addBookmark(url: URL(string: "about:blank#tile")!, title: "Tile", to: space))
            library.showAsTile(true, [pin.id])
            let first = manager.pageTab(for: favorite), second = manager.pageTab(for: pin)
            let tabs = (0..<3).map { Tab(url: nil, title: "Tab \($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.makeSplit(first, with: tabs[0])
            manager.makeSplit(tabs[1], with: second)
            manager.select(tabs[2])
            sidebar.list.reload(animated: false)

            let hints = try #require(controller.numberHints)
            hints.show(force: true)
            let rows = try tabs.map { tab in try #require(sidebar.list.row(for: tab) as? TabRowView) }
            #expect(rows.map(\.number) == [3, 4, 5])

            TabNumbers.openOnly = true
            hints.placesChanged()
            #expect((sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)?.number == 1)
            #expect((sidebar.pinnedTiles.tile(for: pin.id) as? FavoriteTile)?.number == 2)
            #expect(rows.map(\.number) == [nil, nil, 3])
            for (index, expected) in [first, second, tabs[2]].enumerated() {
                press(index + 1, in: controller)
                #expect(manager.selectedTab === expected)
            }

            manager.unsplit(first)
            press(3, in: controller)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    @MainActor @Test func openNumbersMatchTheTilesAndRowsWithoutOpeningSplitPartners() throws {
        try inWindow { controller, space, profile in
            TabNumbers.openOnly = true
            let manager = controller.tabManager, library = Library.shared, sidebar = controller.sidebar
            let favorite = library.addFavorite(url: URL(string: "about:blank#closed")!, title: "Closed", in: profile)
            let pair = ["Left", "Right"].map { Bookmark(url: URL(string: "about:blank#\($0)")!, title: $0) }
            library.addFavoriteSplit(pair, as: PinnedSplit(left: pair[0].id, right: pair[1].id), in: profile)
            let right = manager.pageTab(for: pair[1])
            let pins = try ["Closed tile", "Tile", "Closed row", "First", "Second"].enumerated().map { i, title in
                try #require(library.addBookmark(url: URL(string: "about:blank#pin\(i)")!, title: title, to: space))
            }
            library.addPinnedSplits([PinnedSplit(left: pins[3].id, right: pins[4].id)], in: space)
            library.showAsTile(true, [pins[0].id, pins[1].id])
            library.showAsTile(false, [pins[2].id, pins[3].id])
            let tile = manager.pageTab(for: pins[1]), row = manager.pageTab(for: pins[4])
            tile.ensureWebView()
            tile.debugSleepNow()
            let tabs = (0..<3).map { Tab(url: nil, title: "Tab \($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[2])
            sidebar.list.reload(animated: false)
            let hints = try #require(controller.numberHints)
            hints.show(force: true)
            #expect((sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)?.number == nil)
            #expect((sidebar.favorites.tile(for: pair[0].id) as? FavoriteTile)?.number == 1)
            #expect((sidebar.pinnedTiles.tile(for: pins[0].id) as? FavoriteTile)?.number == nil)
            #expect((sidebar.pinnedTiles.tile(for: pins[1].id) as? FavoriteTile)?.number == 2)
            #expect((sidebar.list.row(forBookmark: pins[2].id) as? TabRowView)?.number == nil)
            #expect((sidebar.list.row(forBookmark: pins[3].id) as? TabRowView)?.number == 3)
            #expect((sidebar.list.row(for: tabs[0]) as? TabRowView)?.number == 4)
            #expect((sidebar.list.row(for: tabs[2]) as? TabRowView)?.number == 5)
            #expect(tile.isAsleep)
            for (i, page) in [right, tile, row, tabs[0], tabs[2]].enumerated() {
                press(i + 1, in: controller)
                #expect(manager.selectedTab === page)
            }
            press(1, in: controller)
            press(9, in: controller)
            #expect(manager.selectedTab === tabs[2])
            for mark in [favorite, pair[0], pins[0], pins[2], pins[3]] {
                #expect(manager.bookmarkTab(for: mark.id) == nil)
            }
        }
    }

    @Test func labelsShowTheFirstEightAndNineOnTheLast() {
        #expect(TabNumbers.labels(count: 0).isEmpty)
        #expect(TabNumbers.labels(count: 3) == [1, 2, 3])
        #expect(TabNumbers.labels(count: 9) == [1, 2, 3, 4, 5, 6, 7, 8, 9])
        #expect(TabNumbers.labels(count: 11) == [1, 2, 3, 4, 5, 6, 7, 8, nil, nil, 9])
    }

    @Test func everyShownNumberGoesWhereItsShown() {
        for count in 0...20 {
            for (index, label) in TabNumbers.labels(count: count).enumerated() {
                guard let label else { continue }
                #expect(TabNumbers.index(for: label, count: count) == index)
            }
        }
    }

    @Test func holdingCommandAloneShowsAfterTheDelay() {
        var hold = ModifierHold(.command)
        hold.modifiersChanged(to: .command, at: 10)
        #expect(!hold.isDue(at: 10.3))
        #expect(hold.isDue(at: 10 + ModifierHold.delay))
        // Caps Lock on doesn't count as another modifier.
        var capsOn = ModifierHold(.command)
        capsOn.modifiersChanged(to: [.command, .capsLock], at: 0)
        #expect(capsOn.isDue(at: 1))
        hold.modifiersChanged(to: [], at: 10.6)
        #expect(hold.dueAt == nil)
    }

    @Test func aShortcutTypedQuicklyNeverShows() {
        var hold = ModifierHold(.command)
        hold.modifiersChanged(to: .command, at: 0)
        // ⌘T pressed while ⌘ is down: no numbers, even if ⌘ stays held after.
        hold.interrupted(holding: .command)
        #expect(hold.dueAt == nil)
        hold.modifiersChanged(to: .command, at: 0.2)
        #expect(!hold.isDue(at: 5))
        // Let go and press ⌘ again: it counts afresh.
        hold.modifiersChanged(to: [], at: 1)
        hold.modifiersChanged(to: .command, at: 2)
        #expect(hold.isDue(at: 2.5))
    }

    @Test func anotherModifierSpoilsTheHoldUntilAllAreLetGo() {
        var hold = ModifierHold(.command)
        hold.modifiersChanged(to: [.command, .shift], at: 0)
        #expect(hold.dueAt == nil)
        // ⇧ let go, ⌘ still down: still nothing.
        hold.modifiersChanged(to: .command, at: 0.1)
        #expect(!hold.isDue(at: 3))
        hold.modifiersChanged(to: [], at: 3)
        hold.modifiersChanged(to: .command, at: 4)
        #expect(hold.isDue(at: 4.5))
        // ⌥ added on top of a held ⌘ ends it too.
        hold.modifiersChanged(to: [.command, .option], at: 4.6)
        #expect(hold.dueAt == nil)
    }

    @Test func aClickWithNothingHeldLeavesTheNextPressFree() {
        var hold = ModifierHold(.command)
        hold.modifiersChanged(to: .command, at: 0)
        // The window went to the back with ⌘ down; it came back with a plain click.
        hold.interrupted(holding: .command)
        hold.interrupted(holding: [])
        hold.modifiersChanged(to: .command, at: 1)
        #expect(hold.isDue(at: 1.5))
    }

    @Test func holdingControlAloneShowsTheSpacesAfterTheDelay() {
        var hold = ModifierHold(.control)
        hold.modifiersChanged(to: .control, at: 10)
        #expect(!hold.isDue(at: 10.3))
        #expect(hold.isDue(at: 10 + ModifierHold.delay))
        #expect(hold.isAlone([.control, .capsLock]))
        #expect(!hold.isAlone([.control, .command]))
        hold.modifiersChanged(to: [], at: 10.6)
        #expect(hold.dueAt == nil)
    }

    @Test func eachHoldWaitsOnlyForItsOwnModifier() {
        var control = ModifierHold(.control), command = ModifierHold(.command)
        control.modifiersChanged(to: .command, at: 0)
        command.modifiersChanged(to: .control, at: 0)
        #expect(control.dueAt == nil)
        #expect(command.dueAt == nil)
        // ⌘ held first spoils ⌃ until both are up, even after ⌘ is let go with ⌃ still down.
        control.modifiersChanged(to: [.command, .control], at: 0.1)
        control.modifiersChanged(to: .control, at: 0.2)
        #expect(!control.isDue(at: 5))
        control.modifiersChanged(to: [], at: 5)
        control.modifiersChanged(to: .control, at: 6)
        #expect(control.isDue(at: 6.5))
        // ⌥ alone shows nothing for either.
        var underOption = ModifierHold(.control)
        underOption.modifiersChanged(to: .option, at: 0)
        #expect(underOption.dueAt == nil)
    }

    @Test func controlTabOrAControlClickNeverShowsTheSpaces() {
        var hold = ModifierHold(.control)
        hold.modifiersChanged(to: .control, at: 0)
        // ⌃Tab (the tab switcher), ⌃1, or a ⌃-click: spoiled while ⌃ stays down.
        hold.interrupted(holding: .control)
        #expect(hold.dueAt == nil)
        hold.modifiersChanged(to: .control, at: 0.2)
        #expect(!hold.isDue(at: 5))
        // ⇧ added and let go on the way back doesn't free it either.
        hold.modifiersChanged(to: [.control, .shift], at: 5)
        hold.modifiersChanged(to: .control, at: 5.1)
        #expect(!hold.isDue(at: 9))
        hold.modifiersChanged(to: [], at: 9)
        hold.modifiersChanged(to: .control, at: 10)
        #expect(hold.isDue(at: 10.5))
    }

    @Test func spaceNumbersGoToTheirOwnSpaceAndNinthIsTheNinth() {
        #expect(SpaceNumbers.index(for: 1, count: 0) == nil)
        #expect(SpaceNumbers.index(for: 1, count: 3) == 0)
        #expect(SpaceNumbers.index(for: 3, count: 3) == 2)
        // Unlike ⌘9, ⌃9 is the ninth space, and a number with no space goes nowhere.
        #expect(SpaceNumbers.index(for: 9, count: 12) == 8)
        #expect(SpaceNumbers.index(for: 9, count: 3) == nil)
        #expect(SpaceNumbers.index(for: 4, count: 3) == nil)
        #expect(SpaceNumbers.index(for: 0, count: 3) == nil)
        #expect(SpaceNumbers.index(for: 10, count: 12) == nil)
        #expect(SpaceNumbers.labels(count: 0).isEmpty)
        #expect(SpaceNumbers.labels(count: 3) == [1, 2, 3])
        #expect(SpaceNumbers.labels(count: 11) == [1, 2, 3, 4, 5, 6, 7, 8, 9, nil, nil])
        for count in 0...14 {
            for (index, label) in SpaceNumbers.labels(count: count).enumerated() {
                guard let label else { continue }
                #expect(SpaceNumbers.index(for: label, count: count) == index)
            }
        }
    }
}
