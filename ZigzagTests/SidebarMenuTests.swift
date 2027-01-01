import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The sidebar's own menus, the + and a right-click on its empty space: Zigzag's drawn menu, the same items in the
/// same order, with the shortcuts the menu bar gives them, and the keys a menu takes.
@MainActor
struct SidebarMenuTests {
    @Test func plusOffersTabFolderThenSpace() {
        #expect(SidebarMenus.addEntries(isPrivate: false) == [.newTab, .newFolder, .newLiveFolder, .newSpace])
    }

    @Test func emptySpaceMatchesThePlusWithEditSpace() {
        #expect(SidebarMenus.blankEntries(isPrivate: false) == [.newTab, .newFolder, .newLiveFolder, .separator, .editSpace, .newSpace])
        // The same items as the +, in the same order.
        #expect(SidebarMenus.blankEntries(isPrivate: false).filter { $0 != .separator && $0 != .editSpace } == SidebarMenus.addEntries(isPrivate: false))
    }

    @Test func privateWindowOnlyMakesTabs() {
        #expect(SidebarMenus.blankEntries(isPrivate: true) == [.newTab])
        #expect(SidebarMenus.addEntries(isPrivate: true) == [.newTab])
    }

    @Test func everyItemHasASymbolAndTheMenuBarsShortcut() {
        for entry in SidebarMenus.blankEntries(isPrivate: false) where entry != .separator {
            #expect(SidebarMenus.symbol(of: entry) != nil)
            #expect(!SidebarMenus.title(of: entry).isEmpty)
        }
        #expect(SidebarMenus.action(of: .newTab) == #selector(BrowserWindowController.newTab(_:)))
        #expect(SidebarMenus.action(of: .newSpace) == #selector(BrowserWindowController.newSpace(_:)))
        #expect(SidebarMenus.action(of: .editSpace) == #selector(BrowserWindowController.renameSpace(_:)))
        // No menu bar item makes a folder, so it shows no shortcut rather than an invented one.
        #expect(SidebarMenus.action(of: .newFolder) == nil)
        #expect(SidebarMenus.action(of: .newLiveFolder) == nil)
        // It opens a sheet first.
        #expect(SidebarMenus.title(of: .newLiveFolder).hasSuffix("…"))
        // New Space makes the space at once, as New Folder does: no ellipsis, the same as in the menu bar.
        #expect(SidebarMenus.title(of: .newSpace) == String(localized: "New Space", comment: "View menu item."))
        #expect(SidebarMenus.title(of: .editSpace).hasSuffix("…"))
    }

    @Test func aShortcutIsFoundAsTheFullListFindsIt() {
        let items = Shortcuts.allItems
        #expect(!items.isEmpty)
        for action in Set(items.compactMap(\.action)) {
            #expect(Shortcuts.item(for: action) === items.first { $0.action == action }, "\(action)")
        }
        #expect(Shortcuts.item(for: #selector(NSObject.description)) == nil)
    }

    // MARK: The drawn menu

    private func host(width: CGFloat = 800) -> (NSWindow, NSView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        window.contentView = content
        let anchor = NSView(frame: NSRect(x: 200, y: 20, width: 26, height: 26))
        content.addSubview(anchor)
        return (window, anchor)
    }

    private func key(_ code: UInt16, _ characters: String = "", in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private func entries(_ chosen: @escaping (String) -> Void) -> [MenuPanel.Entry] {
        ["New Tab", "New Folder", "New Space"].map { title in
            .item(MenuPanel.Item(title: title, symbol: "plus", shortcut: title == "New Tab" ? "⌘T" : "") { chosen(title) })
        }
    }

    @Test func opensJustAboveThePlusAlignedToIt() throws {
        let (window, anchor) = host()
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .aboveTrailing))
        defer { menu.close(animated: false) }
        let frame = menu.convert(menu.bounds, to: nil)
        let button = anchor.convert(anchor.bounds, to: nil)
        #expect(abs(frame.maxX - button.maxX) < 0.5)
        #expect(frame.minY >= button.maxY)
        #expect(frame.minY - button.maxY <= Tokens.Space.x1 + 0.5)
        #expect(menu.itemTitles == ["New Tab", "New Folder", "New Space"])
        _ = window
    }

    @Test func rightClickOpensUnderThePointer() throws {
        let (_, anchor) = host()
        let point = NSPoint(x: 120, y: 400)
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .at(point)))
        defer { menu.close(animated: false) }
        let frame = menu.convert(menu.bounds, to: nil)
        #expect(abs(frame.minX - point.x) < 0.5)
        #expect(abs(frame.maxY - point.y) < 0.5)
    }

    /// Short of room below, the menu slides up only as far as it must, as macOS's does, never flipped whole above.
    @Test func rightClickNearTheBottomSlidesUpJustEnough() throws {
        let (window, anchor) = host()
        let area = try #require(window.contentView).bounds
        let point = NSPoint(x: 120, y: area.minY + 40)
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .at(point)))
        defer { menu.close(animated: false) }
        let frame = menu.convert(menu.bounds, to: nil)
        // Its bottom rests on the window's margin, so its top is no higher than it needs to be.
        #expect(frame.minY >= area.minY)
        #expect(frame.minY - area.minY <= 12)
        #expect(frame.maxY > point.y)
    }

    @Test func aShortcutWidensTheMenuToFitIt() throws {
        let (_, anchor) = host()
        let plain = try #require(MenuPanel.show([.item(MenuPanel.Item(title: "New Tab") {})], from: anchor))
        let plainWidth = plain.frame.width
        plain.close(animated: false)
        let keyed = try #require(MenuPanel.show([.item(MenuPanel.Item(title: "New Tab", shortcut: "⌥⌘N") {})], from: anchor))
        defer { keyed.close(animated: false) }
        #expect(keyed.frame.width > plainWidth)
    }

    @Test func aMenuCannotTakeEscapeOrConfirmFromAnotherWindow() throws {
        let (window, anchor) = host()
        let (other, _) = host()
        other.isReleasedWhenClosed = false
        other.setFrameOrigin(NSPoint(x: -6000, y: 200))
        other.orderBack(nil)
        defer { other.close() }
        let escape = key(53, "\u{1b}", in: other)
        let confirm = key(36, "\r", in: other)
        try #require(escape.window === other && confirm.window === other)
        var picked: String?
        let menu = try #require(MenuPanel.show(entries { picked = $0 }, from: anchor))
        defer { menu.close(animated: false) }
        try #require(menu.handleKey(key(125, in: window)))
        #expect(!menu.handleKey(confirm))
        #expect(!menu.handleKey(escape))
        #expect(picked == nil)
        #expect(MenuPanel.current === menu)
        #expect(menu.handleKey(key(53, in: window)))
        #expect(MenuPanel.current == nil)
    }

    @Test func arrowsMoveReturnPicksEscapeCloses() throws {
        let (window, anchor) = host()
        var picked: String?
        let menu = try #require(MenuPanel.show(entries { picked = $0 }, from: anchor, placement: .aboveTrailing))
        #expect(menu.highlightedIndex == nil)
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.highlightedIndex == 0)
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.highlightedIndex == 1)
        #expect(menu.handleKey(key(126, in: window)))
        #expect(menu.highlightedIndex == 0)
        // Up from the first stays there; End goes to the last.
        #expect(menu.handleKey(key(126, in: window)))
        #expect(menu.highlightedIndex == 0)
        #expect(menu.handleKey(key(119, in: window)))
        #expect(menu.highlightedIndex == 2)
        #expect(menu.handleKey(key(36, "\r", in: window)))
        #expect(picked == "New Space")
        #expect(MenuPanel.current == nil)

        let again = try #require(MenuPanel.show(entries { picked = $0 }, from: anchor, placement: .aboveTrailing))
        picked = nil
        #expect(again.handleKey(key(53, in: window)))
        #expect(picked == nil)
        #expect(MenuPanel.current == nil)
    }

    /// Before anything is lit, Home and End still go to their own ends, past the dimmed items there.
    @Test func homeAndEndGoToTheirEndsOfAMenuJustOpened() throws {
        let (window, anchor) = host()
        var picked: String?
        let dimmed: [MenuPanel.Entry] = [.item(MenuPanel.Item(title: "Off", isEnabled: false) {})]
        let list = dimmed + entries { picked = $0 } + dimmed
        let menu = try #require(MenuPanel.show(list, from: anchor, placement: .aboveTrailing))
        #expect(menu.handleKey(key(115, in: window)))
        #expect(menu.highlightedIndex == 1)
        menu.close(animated: false)
        let again = try #require(MenuPanel.show(list, from: anchor, placement: .aboveTrailing))
        defer { again.close(animated: false) }
        #expect(again.handleKey(key(119, in: window)))
        #expect(again.highlightedIndex == 3)
        #expect(again.handleKey(key(36, "\r", in: window)))
        #expect(picked == "New Space")
    }

    @Test func keysGoOnPastAPointerLeftStill() throws {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 100, y: 250, width: 28, height: 28))
        window.contentView?.addSubview(anchor)
        window.orderBack(nil)
        var pointer = NSPoint.zero
        let held = InteractiveView.heldButtons
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { 0 }
        defer {
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = held
            window.close()
        }
        let menu = try #require(MenuPanel.show(numbered(40), from: anchor, placement: .at(NSPoint(x: 100, y: 290))))
        defer { menu.close(animated: false) }
        /// What AppKit does once rows have moved or the pointer has.
        func lookUnderPointer() { rows(menu).forEach { $0.updateTrackingAreas() } }
        let frame = menu.convert(menu.bounds, to: nil)
        pointer = NSPoint(x: frame.midX, y: frame.midY)
        lookUnderPointer()
        let first = try #require(menu.highlightedIndex)
        for step in 1...20 {
            #expect(menu.handleKey(key(125, in: window)))
            lookUnderPointer()
            #expect(menu.highlightedIndex == first + step)
        }
        // The pointer moves two rows down: the item under it lights.
        pointer.y -= menu.rowHeight * 2
        lookUnderPointer()
        let lit = rows(menu)[try #require(menu.highlightedIndex)]
        #expect(lit.bounds.contains(lit.convert(pointer, from: nil)))
    }

    @Test func aButtonsMenuOpensInwardFromTheRightHalf() throws {
        let (_, left) = host()
        let leftMenu = try #require(MenuPanel.show(entries { _ in }, from: left))
        let leftFrame = leftMenu.convert(leftMenu.bounds, to: nil), leftButton = left.convert(left.bounds, to: nil)
        leftMenu.close(animated: false)
        #expect(abs(leftFrame.minX - leftButton.minX) < 0.5)

        let (window, _) = host()
        let right = NSView(frame: NSRect(x: 680, y: 500, width: 110, height: 28))
        window.contentView?.addSubview(right)
        let rightMenu = try #require(MenuPanel.show(entries { _ in }, from: right))
        defer { rightMenu.close(animated: false) }
        let frame = rightMenu.convert(rightMenu.bounds, to: nil), button = right.convert(right.bounds, to: nil)
        #expect(abs(frame.maxX - button.maxX) < 0.5)
        #expect(abs(frame.maxY - (button.minY - Tokens.Space.x1)) < 0.5)
        #expect(frame.maxX <= 800)
    }

    // MARK: Long titles

    private let longTitle = String(repeating: "A page's title that goes on ", count: 8)

    private func rows(_ menu: MenuPanel) -> [NSView] { (menu.accessibilityChildren() ?? []).compactMap { $0 as? NSView } }

    @Test func aLongTitleIsCutShortAndSubmenusStayBesideIt() throws {
        let (window, anchor) = host(width: 1200)
        let inside: [MenuPanel.Entry] = [.item(MenuPanel.Item(title: longTitle, symbol: "globe") {})]
        // Sixty letters still fit.
        let sixty = "The quick brown fox jumps over the lazy dog and runs away on"
        let menu = try #require(MenuPanel.show([.item(MenuPanel.Item(title: sixty, symbol: "globe") {}),
                                                .item(MenuPanel.Item(title: longTitle, symbol: "folder", submenu: inside) {})], from: anchor))
        defer { menu.close(animated: false) }
        let frame = menu.convert(menu.bounds, to: nil)
        #expect(frame.width > Tokens.Metric.menuTitleWidth && frame.width < Tokens.Metric.menuTitleWidth + 100)
        #expect(rows(menu).map(\.toolTip) == [nil, longTitle])
        menu.debugOpenSubmenu(longTitle)
        let sub = try #require(menu.openSubmenu)
        #expect(sub.convert(sub.bounds, to: nil).minX >= frame.maxX)
        #expect(sub.convert(sub.bounds, to: nil).maxX <= 1200)
        _ = window
    }

    @Test func aMenuIsNeverWiderThanItsWindow() throws {
        let (window, anchor) = host(width: 360)
        anchor.frame.origin.x = 20
        let long: [MenuPanel.Entry] = [.item(MenuPanel.Item(title: longTitle, submenu: [.item(MenuPanel.Item(title: longTitle) {})]) {})]
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor))
        defer { menu.close(animated: false) }
        // Opened short, then given a long title.
        menu.update(long)
        menu.debugOpenSubmenu(longTitle)
        let again = try #require(menu.openSubmenu)
        for panel in [menu, again] {
            let frame = panel.convert(panel.bounds, to: nil)
            #expect(frame.minX >= 0 && frame.maxX <= 360)
        }
        menu.close(animated: false)
        let opened = try #require(MenuPanel.show(long, from: anchor))
        defer { opened.close(animated: false) }
        let frame = opened.convert(opened.bounds, to: nil)
        #expect(frame.minX >= 0 && frame.maxX <= 360)
        _ = window
    }

    // MARK: Windows partly off the screen

    /// Runs `body` with one screen for the menus: its frame, and the part clear of the Dock, both in `window`'s terms.
    private func withScreen(_ frame: NSRect, clear: NSRect, for window: NSWindow, _ body: () throws -> Void) rethrows {
        let saved = MenuPanel.screens
        defer { MenuPanel.screens = saved }
        let screen = (frame: window.convertToScreen(frame), visible: window.convertToScreen(clear))
        MenuPanel.screens = { [screen] }
        try body()
    }

    private func numbered(_ count: Int, submenu: [MenuPanel.Entry]? = nil) -> [MenuPanel.Entry] {
        (1...count).map { .item(MenuPanel.Item(title: "Item \($0)", submenu: submenu) {}) }
    }

    @Test func aMenuStaysOnTheScreenWhenItsWindowDoesnt() throws {
        let (window, anchor) = host()
        // The window's bottom 200 points and its right 300 are off the screen.
        let screen = NSRect(x: -400, y: 200, width: 900, height: 800)
        try withScreen(screen, clear: screen, for: window) {
            let menu = try #require(MenuPanel.show(numbered(8, submenu: numbered(12)), from: anchor, placement: .at(NSPoint(x: 460, y: 330))))
            defer { menu.close(animated: false) }
            var frame = menu.convert(menu.bounds, to: nil)
            #expect(screen.contains(frame))
            // Only as far up as it must go.
            #expect(frame.minY <= 210)
            menu.debugOpenSubmenu("Item 8")
            let sub = try #require(menu.openSubmenu)
            #expect(screen.contains(sub.convert(sub.bounds, to: nil)))
            #expect(sub.convert(sub.bounds, to: nil).maxX <= frame.minX)
            // More items while it's open.
            menu.update(numbered(11))
            frame = menu.convert(menu.bounds, to: nil)
            #expect(screen.contains(frame))
            #expect(menu.itemTitles.count == 11 && frame.height > 300)
        }
        // So little of the window in sight that no menu fits there: the window's own edges, as with no screen.
        let sliver = NSRect(x: -400, y: 0, width: 500, height: 800)
        try withScreen(sliver, clear: sliver, for: window) {
            let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .at(NSPoint(x: 90, y: 400))))
            defer { menu.close(animated: false) }
            #expect(abs(menu.convert(menu.bounds, to: nil).minX - 90) < 0.5)
        }
    }

    @Test func besideTheDockAMenuStaysByItsButton() throws {
        let (window, anchor) = host()
        let button = anchor.convert(anchor.bounds, to: nil)
        // The Dock takes the bottom 70 points, the button beside it.
        try withScreen(NSRect(x: 0, y: 0, width: 1400, height: 900), clear: NSRect(x: 0, y: 70, width: 1400, height: 800), for: window) {
            let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .aboveTrailing))
            #expect(abs(menu.convert(menu.bounds, to: nil).minY - (button.maxY + Tokens.Space.x1)) < 0.5)
            menu.close(animated: false)
            // Higher up in the window, a menu ends above the Dock.
            let clicked = try #require(MenuPanel.show(numbered(12), from: anchor, placement: .at(NSPoint(x: 120, y: 300))))
            defer { clicked.close(animated: false) }
            #expect(clicked.convert(clicked.bounds, to: nil).minY >= 70)
        }
    }

    /// A dropdown wider than the widest title keeps its menu as wide as itself.
    @Test func aDropdownsMenuIsAsWideAsItsButton() throws {
        let (window, anchor) = host()
        let menu = try #require(MenuPanel.show([.item(MenuPanel.Item(title: longTitle) {})], from: anchor, minWidth: 600))
        defer { menu.close(animated: false) }
        #expect(menu.frame.width >= 600)
        _ = window
    }

    @Test func isAMenuOfMenuItemsForVoiceOver() throws {
        let (_, anchor) = host()
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .aboveTrailing))
        defer { menu.close(animated: false) }
        #expect(menu.accessibilityRole() == .menu)
        let items = (menu.accessibilityChildren() ?? []).compactMap { $0 as? NSView }
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.accessibilityRole() == .menuItem })
        #expect(items.first?.accessibilityLabel() == "New Tab")
    }

    // MARK: What the menu covered

    /// A menu over a row, the test's own pointer on both; `button` stands in for the mouse button.
    private func menuOverARow(_ body: (NSWindow, MenuPanel, InteractiveView, _ button: (Bool) -> Void) throws -> Void) throws {
        let (window, anchor) = host()
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        var isDown = false, pointer = NSPoint.zero
        let active = SidebarView.appIsActive, landed = TouchPress.landedAt
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { isDown ? 1 : 0 }
        SidebarView.appIsActive = { true }
        TouchPress.landedAt = nil
        defer {
            MenuPanel.current?.close(animated: false)
            HoverHold.release()
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            SidebarView.appIsActive = active
            TouchPress.landedAt = landed
            window.close()
        }
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor, placement: .at(NSPoint(x: 100, y: 400))))
        let row = InteractiveView(frame: menu.frame)
        anchor.superview?.addSubview(row, positioned: .below, relativeTo: menu)
        pointer = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        // Its tracking area is set up while the menu covers it, so that doesn't light it afterward.
        pump()
        row.mouseEntered(with: try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: pointer, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                                   context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)))
        try #require(!row.isHovered, "covered by the menu")
        try body(window, menu, row) { isDown = $0 }
    }

    private func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

    /// The pointer went into the row under the menu, so nothing tells the row once the menu is gone.
    @Test func theRowUnderAClosedMenuIsHovered() throws {
        try menuOverARow { window, menu, row, _ in
            #expect(menu.handleKey(key(53, in: window)))
            pump()
            #expect(row.isHovered)
        }
    }

    /// A click elsewhere closes the menu: nothing lights under the button held, and the row does as it lifts.
    @Test func theRowUnderAMenuClosedByAClickIsHoveredOnceItLifts() throws {
        try menuOverARow { window, menu, row, button in
            button(true)
            menu.close()
            pump()
            #expect(!row.isHovered)
            button(false)
            HoverHold.pointer(try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 0)))
            #expect(row.isHovered)
        }
    }

    /// Under a panel still up the row stays unlit, until that goes too.
    @Test func theRowUnderASecondPanelWaitsForIt() throws {
        try menuOverARow { _, menu, row, _ in
            let panel = FloatingPanelView(frame: row.frame)
            row.superview?.addSubview(panel, positioned: .below, relativeTo: menu)
            menu.close(animated: false)
            pump()
            #expect(!row.isHovered)
            panel.dismiss(instantly: true)
            pump()
            #expect(row.isHovered)
        }
    }

    /// Right-clicked in a window behind another app, a click back in that app closes the menu: nothing else tells an
    /// app that isn't in front.
    @Test func aMenuBehindAnotherAppClosesOnAClickInThatApp() throws {
        let watch = MenuPanel.watchOtherApps, active = SidebarView.appIsActive
        defer { MenuPanel.watchOtherApps = watch; SidebarView.appIsActive = active; MenuPanel.current?.close(animated: false) }
        var click: (@MainActor () -> Void)?
        MenuPanel.watchOtherApps = { click = $0; return nil }
        let (_, anchor) = host()
        SidebarView.appIsActive = { false }
        let menu = try #require(MenuPanel.show(entries { _ in }, from: anchor))
        click?()
        #expect(MenuPanel.current == nil && menu.superview == nil)
        // In front, losing the front closes it.
        click = nil
        SidebarView.appIsActive = { true }
        try #require(MenuPanel.show(entries { _ in }, from: anchor) != nil)
        #expect(click == nil)
    }

    // MARK: Submenus

    /// "Copy Link", then "Move To" with "Work" and "Home" inside.
    private func nested(_ chosen: @escaping (String) -> Void) -> [MenuPanel.Entry] {
        let spaces: [MenuPanel.Entry] = ["Work", "Home"].map { title in .item(MenuPanel.Item(title: title, symbol: "square") { chosen(title) }) }
        return [.item(MenuPanel.Item(title: "Copy Link", symbol: "link") { chosen("Copy Link") }),
                .item(MenuPanel.Item(title: "Move To", symbol: "arrow.right.square", submenu: spaces) { chosen("Move To") })]
    }

    @Test func rightOpensASubmenuLeftClosesOnlyIt() throws {
        let (window, anchor) = host()
        var picked: String?
        let menu = try #require(MenuPanel.show(nested { picked = $0 }, from: anchor, placement: .at(NSPoint(x: 100, y: 400))))
        defer { menu.close(animated: false) }
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.highlightedIndex == 1)
        // Right on Move To: its submenu, first item lit, beside it on the right.
        #expect(menu.handleKey(key(124, in: window)))
        let sub = try #require(menu.openSubmenu)
        #expect(sub.itemTitles == ["Work", "Home"])
        #expect(sub.highlightedIndex == 0)
        #expect(sub.convert(sub.bounds, to: nil).minX >= menu.convert(menu.bounds, to: nil).maxX)
        // The keys go to it now.
        #expect(menu.handleKey(key(125, in: window)))
        #expect(sub.highlightedIndex == 1)
        // Left closes the submenu alone; Move To stays lit.
        #expect(menu.handleKey(key(123, in: window)))
        #expect(menu.openSubmenu == nil)
        #expect(MenuPanel.current === menu)
        #expect(menu.highlightedIndex == 1)
        #expect(picked == nil)
    }

    @Test func returnOpensASubmenuAndChoosingInsideClosesEveryMenu() throws {
        let (window, anchor) = host()
        var picked: String?
        let menu = try #require(MenuPanel.show(nested { picked = $0 }, from: anchor, placement: .at(NSPoint(x: 100, y: 400))))
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.handleKey(key(119, in: window)))
        // Return on an item with a submenu opens it rather than running anything.
        #expect(menu.handleKey(key(36, "\r", in: window)))
        let sub = try #require(menu.openSubmenu)
        #expect(picked == nil)
        // Esc in the submenu closes only it.
        #expect(menu.handleKey(key(53, in: window)))
        #expect(menu.openSubmenu == nil)
        #expect(MenuPanel.current === menu)
        #expect(menu.handleKey(key(124, in: window)))
        #expect(menu.openSubmenu !== sub)
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.handleKey(key(36, "\r", in: window)))
        #expect(picked == "Home")
        #expect(MenuPanel.current == nil)
        #expect(menu.superview == nil || menu.openSubmenu == nil)
    }

    @Test func aSubmenuOpensInwardAtTheWindowsRightEdge() throws {
        let (window, anchor) = host()
        let menu = try #require(MenuPanel.show(nested { _ in }, from: anchor, placement: .at(NSPoint(x: 700, y: 400))))
        defer { menu.close(animated: false) }
        #expect(menu.handleKey(key(125, in: window)))
        #expect(menu.handleKey(key(119, in: window)))
        #expect(menu.handleKey(key(124, in: window)))
        let sub = try #require(menu.openSubmenu)
        let frame = sub.convert(sub.bounds, to: nil)
        #expect(frame.maxX <= menu.convert(menu.bounds, to: nil).minX)
        #expect(frame.maxX <= 800)
    }

    @Test func aSubmenuItemShowsAChevronNotACheck() throws {
        let (_, anchor) = host()
        let menu = try #require(MenuPanel.show(nested { _ in }, from: anchor))
        defer { menu.close(animated: false) }
        let items = (menu.accessibilityChildren() ?? []).compactMap { $0 as? NSView }
        #expect(items.map { $0.accessibilityRole() } == [.menuItem, .menuButton])
    }

    // MARK: AppKit menus drawn

    @Test func anAppKitMenuKeepsItsItemsWhenDrawn() throws {
        var ran: [String] = []
        let menu = SidebarMenus.menu([
            [SidebarMenus.Item("Reload Page", symbol: "arrow.clockwise") { ran.append("reload") }],
            [SidebarMenus.Item("Delete Space", symbol: "trash", destructive: true, enabled: false) { ran.append("delete") }],
            [SidebarMenus.Submenu("Move To", symbol: "arrow.right.square", [SidebarMenus.Item("Work") { ran.append("work") }])],
        ])
        let large = SidebarMenus.Item("Large Space Names", symbol: "textformat.size") {}
        large.state = .on
        menu.addItem(large)
        let keyed = SidebarMenus.withShortcut(SidebarMenus.Item("Close Tab", symbol: "xmark") {}, of: #selector(BrowserWindowController.closeTab(_:)))
        menu.addItem(keyed)
        menu.insertItem(.sectionHeader(title: "Profile"), at: 0)

        let entries = MenuPanel.entries(from: menu)
        var titles: [String] = []
        var items: [MenuPanel.Item] = []
        for entry in entries {
            switch entry {
            case .item(let item): titles.append(item.title); items.append(item)
            case .header(let text): titles.append("# " + text)
            case .separator: titles.append("-")
            case .note: titles.append("note")
            }
        }
        #expect(titles == ["# Profile", "Reload Page", "-", "Delete Space", "-", "Move To", "Large Space Names", "Close Tab"])
        #expect(items.allSatisfy { $0.symbol != nil })
        let delete = try #require(items.first { $0.title == "Delete Space" })
        #expect(delete.isDestructive && !delete.isEnabled)
        #expect(items.first { $0.title == "Large Space Names" }?.isChecked == true)
        #expect(items.first { $0.title == "Close Tab" }?.shortcut == Shortcuts.keys(for: #selector(BrowserWindowController.closeTab(_:))))
        let move = try #require(items.first { $0.title == "Move To" })
        guard case .item(let work)? = move.submenu?.first else { Issue.record("no submenu"); return }
        items.first { $0.title == "Reload Page" }?.action()
        work.action()
        #expect(ran == ["reload", "work"])
    }

    /// A help button's lines open in the drawn menu's panel, not a system popover: wrapped to its width, read as a
    /// popover, closed by Esc or the button again.
    @Test func aNoteOpensInTheDrawnPanel() throws {
        let (window, anchor) = host()
        let text = NSAttributedString(string: String(repeating: "Matches pages on the exact hostname you enter. ", count: 4))
        let menu = try #require(MenuPanel.show([.note(text)], from: anchor, minWidth: 300))
        #expect(MenuPanel.current === menu)
        #expect(menu.accessibilityRole() == .popover)
        #expect(menu.itemTitles.isEmpty)
        #expect(menu.frame.width >= 300)
        // Several lines, all inside it.
        #expect(menu.frame.height > Tokens.Page.controlHeight * 2)
        #expect(menu.handleKey(key(53, "\u{1b}", in: window)))
        #expect(MenuPanel.current == nil)
    }

    @Test func theMatchTypeHelpTogglesItsPanel() throws {
        let (window, anchor) = host()
        let help = SiteRouteSheet.matchHelpButton()
        help.frame = anchor.frame
        anchor.superview?.addSubview(help)
        #expect(help.accessibilityPerformPress())
        let menu = try #require(MenuPanel.current)
        #expect(menu.anchor === help)
        #expect(menu.accessibilityRole() == .popover)
        #expect(help.accessibilityPerformPress())
        #expect(MenuPanel.current == nil)
        _ = window
    }
}

/// The right-click menus of the sidebar's rows (#327): what's about this row first, then sections in a set order
/// with close last, only items that would do something, and the menu bar's keys on the tab you're on.
@MainActor
struct SidebarRowMenuTests {
    /// A window over a fresh manager with tabs `titles` in the first space and a second space to move to; the
    /// library is restored after.
    /// `local`: blank pages, so tabs can be woken without reaching the network.
    private func inWindow(_ titles: [String], isPrivate: Bool = false, local: Bool = false, _ body: (BrowserWindowController, [Tab], UUID) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        // A library this Mac already has may keep folders in its first space, which turns these menus' "Add … to New
        // Folder" into "Add … to Folder". The snapshot puts them back afterwards.
        for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
        if Library.shared.spaces.count < 2 { _ = Library.shared.addSpace(name: "Other") }
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate() }
        let tabs = titles.enumerated().map { i, title in Tab(url: URL(string: local ? "about:blank#\(i)" : "https://example.com/menu/\(i)")!, title: title, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try body(controller, tabs, space)
    }

    /// Titles, "-" for a separator.
    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }

    private func run(_ item: NSMenuItem?) throws {
        let item = try #require(item)
        NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    }

    @Test func aTabsMenuIsGroupedWithCloseLast() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)
            #expect(titles(menu) == ["Reload Page", "Duplicate Tab", "Mute Tab", "Copy Link", "-",
                                     "Pin Tab", "Bookmark Page…", "Add to Favorites", "New Group with Tab", "Move to Space", "-",
                                     "Open in Split View", "Move Tab to New Window", "Open in Zigzag Mini", "-",
                                     "Rename", "Change Icon…", "-",
                                     "Close Tab", "Close Tabs Below", "Close Other Tabs", "Delete Tab"])
            // Translate is the page's own now, and nothing shows dimmed.
            #expect(!titles(menu).contains(PageTranslator.menuTitle(translated: false)))
            #expect(menu.items.allSatisfy { $0.isSeparatorItem || $0.isEnabled })
            // The spaces it can move to, worded and placed as a pinned page's.
            let spaces = try #require(menu.items.first { $0.title == "Move to Space" }?.submenu)
            #expect(!spaces.items.isEmpty)
            // Every tab's menu shows the menu bar's keys, the one you're on or not.
            #expect(menu.items.first { $0.title == "Reload Page" }?.keyEquivalent == "r")
            #expect(menu.items.first { $0.title == "Close Tab" }?.keyEquivalent == "w")
        }
    }

    @Test func aRunningTabCanBePutToSleepFromItsMenu() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, _ in
            // Not running: nothing to put to sleep.
            #expect(!titles(SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)).contains("Suspend Page"))
            tabs[1].ensureWebView()
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)
            #expect(Array(titles(menu).prefix(3)) == ["Reload Page", "Suspend Page", "Duplicate Tab"])
            try run(menu.items.first { $0.title == "Suspend Page" })
            #expect(tabs[1].isAsleep && !tabs[1].isLoaded)
            #expect(tabs[1].notLoadedNote == "You put it to sleep. Loads when you click it.")
            #expect(controller.tabManager.selectedTab === tabs[0])
        }
    }

    @Test func aTabCanBeMutedBeforeItPlays() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, space in
            // Not running and silent: Mute Tab is with the page's actions.
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)
            #expect(Array(titles(menu).prefix(3)) == ["Reload Page", "Duplicate Tab", "Mute Tab"])
            try run(menu.items.first { $0.title == "Mute Tab" })
            #expect(tabs[1].isMuted)
            // Muted, Unmute Tab leads the menu as it always has.
            #expect(Array(titles(SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)).prefix(2)) == ["Unmute Tab", "-"])
            // Its page starts muted, and stays muted after a reload and after sleeping.
            let webView = tabs[1].ensureWebView()
            #expect(webView.pageMutedState.map(WKWebView.isAudioMuted) == true)
            tabs[1].reload()
            #expect(webView.pageMutedState.map(WKWebView.isAudioMuted) == true)
            controller.suspendWithToast([tabs[1]])
            #expect(tabs[1].isAsleep && tabs[1].isMuted)
            #expect(tabs[1].ensureWebView().pageMutedState.map(WKWebView.isAudioMuted) == true)
            // A pinned page that's open has it too.
            controller.tabManager.bookmarkTab(tabs[2], in: space)
            let pin = try #require(tabs[2].bookmarkID.flatMap(Library.shared.bookmark))
            try run(SidebarMenus.itemMenu(for: .pinned((pin).id), controller: controller).items.first { $0.title == "Mute Tab" })
            #expect(tabs[2].isMuted)
            #expect(SidebarMenus.itemMenu(for: .pinned((pin).id), controller: controller).items.first?.title == "Unmute Tab")
        }
    }

    @Test func theTabYoureOnGoesOutOfSightAsItSleeps() throws {
        try inWindow(["A", "B"], local: true) { controller, tabs, _ in
            tabs[0].ensureWebView()
            #expect(controller.tabManager.maySuspend(tabs[0]))
            controller.suspendPage(nil)
            #expect(controller.tabManager.selectedTab === tabs[1])
            #expect(tabs[0].isAsleep)
        }
    }

    /// A pinned page sleeps from its menu and from the menu bar as a tab does, and stays pinned with its page.
    @Test func aPinnedPageSleepsAndStaysPinned() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, space in
            let manager = controller.tabManager
            manager.bookmarkTab(tabs[2], in: space)
            let pin = try #require(tabs[2].bookmarkID)
            tabs[2].ensureWebView()
            #expect(manager.maySuspend(tabs[2]))
            try run(SidebarMenus.itemMenu(for: .pinned(pin), controller: controller).items.first { $0.title == "Suspend Page" })
            #expect(tabs[2].isAsleep)
            #expect(manager.bookmarkTab(for: pin) === tabs[2] && Library.shared.bookmark(pin) != nil)
            #expect(!titles(SidebarMenus.itemMenu(for: .pinned(pin), controller: controller)).contains("Suspend Page"))
            // On it, you go to another tab as it sleeps.
            manager.openBookmark(try #require(Library.shared.bookmark(pin)))
            #expect(manager.selectedTab === tabs[2] && !tabs[2].isAsleep)
            controller.suspendPage(nil)
            #expect(tabs[2].isAsleep && manager.selectedTab !== tabs[2])
            #expect(manager.bookmarkTab(for: pin) === tabs[2])
        }
    }

    @Test func theOnlyTabHasNowhereToGoAndStaysAwake() throws {
        try inWindow(["A"], local: true) { controller, tabs, _ in
            tabs[0].ensureWebView()
            #expect(!controller.tabManager.maySuspend(tabs[0]))
            #expect(!titles(SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller)).contains("Suspend Page"))
        }
    }

    @Test func aGroupDoesNotCountTowardAddToFolder() throws {
        try inWindow(["A", "B", "C", "D"], local: true) { controller, tabs, _ in
            let id = try #require(controller.tabManager.makeGroup(with: [tabs[1], tabs[2]], name: "Reading"))
            let group = SidebarItem.tabGroup(id)
            let one = SidebarMenus.markedMenu(for: [group, .tab(tabs[3].id)], controller: controller)
            #expect(titles(one).contains("Add 1 to New Folder"))
            let two = SidebarMenus.markedMenu(for: [.tab(tabs[0].id), group, .tab(tabs[3].id)], controller: controller)
            #expect(titles(two).contains("Add 2 to New Folder"))
        }
    }

    @Test func moveToSpaceKeepsPickedGroupsAndTabsTogetherAtTheTop() throws {
        try inWindow(["Stay", "B", "C", "D"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "Reading"))
            let other = Library.shared.addSpace(name: "Other").id
            let existing = manager.newTab(url: nil, spaceID: other, select: false)
            oneStep(controller.sidebarUndo) {
                controller.moveMarked([.tabGroup(group), .tab(tabs[3].id)], to: other)
            }
            #expect(manager.tabs(in: other).map(\.id) == [tabs[1].id, tabs[2].id, tabs[3].id, existing.id])
            #expect(manager.tabs(inGroup: group).map(\.id) == [tabs[1].id, tabs[2].id])
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.id) == tabs.map(\.id))
            #expect(manager.tabs(in: other).map(\.id) == [existing.id])
        }
    }

    @Test func pickedTabsSleepTogether() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, _ in
            tabs[1].ensureWebView()
            tabs[2].ensureWebView()
            let menu = SidebarMenus.markedMenu(for: [.tab(tabs[1].id), .tab(tabs[2].id)], controller: controller)
            #expect(Array(titles(menu).prefix(2)) == ["Suspend 2 Pages", "-"])
            try run(menu.items.first)
            #expect(tabs[1].isAsleep && tabs[2].isAsleep)
        }
    }

    /// One page of a split you're on sleeps and leaves the split; you stay on the other.
    @Test func onePageOfASplitSleepsAndTheOtherStaysShown() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            tabs[0].ensureWebView()
            #expect(manager.maySuspend(tabs[0]))
            controller.suspendPage(nil)
            #expect(tabs[0].isAsleep)
            #expect(manager.split(for: tabs[1]) == nil)
            #expect(manager.selectedTab === tabs[1])
            #expect(!tabs[1].isAsleep)
        }
    }

    @Test func theSplitPageYoureNotInSleepsAndYouStay() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            controller.suspendWithToast([tabs[1]])
            #expect(tabs[1].isAsleep)
            #expect(manager.split(for: tabs[0]) == nil)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// Text you typed keeps the page awake, and you're not moved off it first.
    @Test func aPageWithTypedTextKeepsYouOnIt() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        // A library this Mac already has may keep folders in its first space, which turns these menus' "Add … to New
        // Folder" into "Add … to Folder". The snapshot puts them back afterwards.
        for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["A", "B"].enumerated().map { i, title in Tab(url: URL(string: "about:blank#\(i)")!, title: title, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let page = tabs[0].ensureWebView()
        page.loadHTMLString("<html><body><input id='note'></body></html>", baseURL: URL(string: "https://example.com/"))
        var ready = false
        for _ in 0..<200 where !ready {
            try await Task.sleep(for: .milliseconds(50))
            guard tabs[0].hasLoadedOnce, !page.isLoading else { continue }
            ready = (try? await page.evaluateJavaScript("!!document.getElementById('note')")) as? Bool == true
        }
        try #require(ready)
        _ = try await page.evaluateJavaScript("const el = document.getElementById('note'); el.value = 'half written'; window.__zigzagTyped.add(el); true",
                                              in: nil, contentWorld: .defaultClient)
        let why = await withCheckedContinuation { (done: CheckedContinuation<Tab.StaysAwake, Never>) in
            manager.suspend(chosen: [tabs[0]]) { _, why in done.resume(returning: why) }
        }
        #expect(why == .typedText)
        #expect(manager.selectedTab === tabs[0])
        #expect(tabs[0].isLoaded && !tabs[0].isAsleep)
    }

    @Test func theTabYoureOnShowsTheMenuBarsKeys() throws {
        try inWindow(["A", "B"]) { controller, tabs, _ in
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller)
            // Nothing to split it with but itself.
            #expect(!titles(menu).contains("Open in Split View"))
            // Nothing below the last tab to close.
            #expect(!titles(SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)).contains("Close Tabs Below"))
            let keyed: [(String, Selector)] = [("Reload Page", #selector(BrowserWindowController.reloadPage(_:))), ("Copy Link", #selector(BrowserWindowController.copyPageURL(_:))),
                                               ("Pin Tab", #selector(BrowserWindowController.toggleBookmark(_:))), ("Close Tab", #selector(BrowserWindowController.closeTab(_:)))]
            for (title, action) in keyed {
                let bar = Shortcuts.allItems.first { $0.action == action }
                let item = try #require(menu.items.first { $0.title == title })
                #expect(item.keyEquivalent == (bar?.keyEquivalent ?? ""), "\(title)")
                if let bar { #expect(item.keyEquivalentModifierMask == bar.keyEquivalentModifierMask, "\(title)") }
            }
        }
    }

    @Test func aPinnedPageOnItsAddressOffersNoWayBack() throws {
        try inWindow(["A", "B"]) { controller, tabs, space in
            controller.tabManager.bookmarkTab(tabs[0], in: space)
            let id = try #require(tabs[0].bookmarkID)
            controller.tabManager.select(tabs[1])
            let menu = SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(id))).id), controller: controller)
            #expect(titles(menu) == ["Reload Page", "Suspend Page", "Duplicate Tab", "Mute Tab", "Copy Link", "-",
                                     "Unpin Tab", "Bookmark Page…", "Add to Favorites", "Add to New Folder", "Move to Space", "-",
                                     "Open in Split View", "Show as Tile", "-",
                                     "Rename", "Change Icon…", "-",
                                     "Unload Page", "Remove Pinned Page", "Delete Pinned Page"])
        }
    }

    @Test func aPinnedPageThatWanderedOffLeadsWithGoingBackOrKeepingIt() throws {
        try inWindow(["A", "B"]) { controller, tabs, space in
            controller.tabManager.bookmarkTab(tabs[0], in: space)
            let id = try #require(tabs[0].bookmarkID)
            Library.shared.updateBookmark(id, url: URL(string: "https://example.com/home")!)
            let menu = SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(id))).id), controller: controller)
            #expect(Array(titles(menu).prefix(4)) == ["Back to Pinned Page", "Set Current Page as Pinned", "Separate from Pinned Tab", "-"])
            // Kept: the pinned address becomes the page it shows now, and there's nothing to go back to.
            try run(menu.items.first { $0.title == "Set Current Page as Pinned" })
            #expect(Library.shared.bookmark(id)?.url == tabs[0].url)
            #expect(!titles(SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(id))).id), controller: controller)).contains("Back to Pinned Page"))
        }
    }

    private func pins(_ names: [String], in space: UUID) -> [Bookmark] {
        names.compactMap { Library.shared.addBookmark(url: URL(string: "https://example.com/pin/\($0)")!, title: $0, to: space) }
    }

    enum PickedAct: String, CaseIterable, Sendable { case file, remove }

    /// ⌘A, then Add to New Folder or ⌫: an open folder keeps the pages in it.
    @Test(arguments: PickedAct.allCases) func afterSelectAllAFolderKeepsItsPages(act: PickedAct) throws {
        try inWindow(["A"]) { controller, _, space in
            let pages = pins(["x", "y", "z"], in: space).map(\.id)
            let folder = try #require(Library.shared.addFolder(named: "F", with: [pages[0], pages[1]], in: space)).id
            controller.listSetFolderOpen(folder, true)
            let list = controller.sidebar.list
            list.mark(pins: [pages[2]])
            list.selectAll(nil)
            #expect(list.marked.contains(.folder(folder)))
            switch act {
            case .file:
                controller.fileMarked(list.marked, in: nil)
                let made = Library.shared.folder(folder)?.parentID
                #expect(made != nil)
                #expect(Library.shared.folderID(containing: pages[2]) == made)
                #expect(Library.shared.folders(in: space).pages(in: folder) == [pages[0], pages[1]])
            case .remove:
                controller.listDelete(list.marked)
                #expect(Library.shared.bookmark(pages[2]) == nil)
                #expect(Library.shared.folder(folder) == nil)
                #expect(Library.shared.bookmark(pages[0]) == nil && Library.shared.bookmark(pages[1]) == nil)
            }
        }
    }

    /// ⌘W with only a folder of unloaded pages and an unloaded pinned page picked: a beep, and nothing changes.
    @Test func commandWWithNothingToCloseAmongThePickedRowsBeeps() throws {
        try inWindow(["A", "B"]) { controller, tabs, space in
            let pages = pins(["x", "y"], in: space).map(\.id)
            let folder = try #require(Library.shared.addFolder(named: "F", with: [pages[0]], in: space)).id
            let list = controller.sidebar.list
            list.mark(pins: [pages[1]], folders: [folder])
            #expect(list.marksHaveFocus)
            let heard = DispatchSemaphore(value: 0)
            AlertSound.use { heard.signal() }
            defer { AlertSound.use(nil) }
            controller.closeTab(nil)
            #expect(heard.wait(timeout: .now() + 2) == .success)
            #expect(Set(list.marked) == [.folder(folder), .bookmark(pages[1])])
            #expect(controller.tabManager.currentTabs.map(\.id) == tabs.map(\.id))
        }
    }

    /// ⌘W on a folder, picked with ⌘A or alone: its open pages on show unload and stay in it, as the menu's Unload does.
    /// A page open out of sight in a shut folder stays open.
    @Test func commandWOnAPickedFolderUnloadsItsOpenPages() throws {
        try inWindow(["A"], local: true) { controller, tabs, space in
            let manager = controller.tabManager, list = controller.sidebar.list
            let marks = ["in", "idle", "shut", "loose"].compactMap { Library.shared.addBookmark(url: URL(string: "about:blank#\($0)")!, title: $0, to: space) }
            let open = try #require(Library.shared.addFolder(named: "Open", with: [marks[0].id, marks[1].id], in: space)).id
            let shut = try #require(Library.shared.addFolder(named: "Shut", with: [marks[2].id], in: space)).id
            Library.shared.setFolderOpen(open, true)
            for mark in [marks[0], marks[2], marks[3]] { _ = manager.pageTab(for: mark) }
            Library.shared.setFolderOpen(shut, false, tucking: [marks[2].id])
            #expect(!list.itemOrder().contains(.bookmark(marks[2].id)))

            list.mark(pins: [marks[3].id])
            list.selectAll(nil)
            #expect(list.marksHaveFocus)
            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.closeTab(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
            #expect(item.title == "Close 2 Tabs")
            #expect(titles(SidebarMenus.markedMenu(for: list.marked, controller: controller)).contains("Unload 2 Pages"))
            controller.closeTab(nil)
            #expect(marks.filter { manager.bookmarkTab(for: $0.id) != nil }.map(\.title) == ["shut"])
            #expect(Library.shared.folders(in: space).pages(in: open) == [marks[0].id, marks[1].id])
            #expect(manager.currentTabs.map(\.id) == tabs.map(\.id))

            _ = manager.pageTab(for: marks[0])
            list.clearMarks()
            list.mark(folders: [open])
            controller.closeTab(nil)
            #expect(manager.bookmarkTab(for: marks[0].id) == nil)
        }
    }

    /// A folder of pages and more pinned pages into the tabs: in order, redrawn a few times rather than once a page, one ⌘Z.
    @Test func manyPinnedPagesIntoTheTabsRedrawTheListAFewTimes() throws {
        try inWindow(["A"]) { controller, _, space in
            let manager = controller.tabManager, list = controller.sidebar.list, undo = controller.sidebarUndo
            let names = (0..<12).map { "p\($0)" }
            let pages = pins(names, in: space).map(\.id)
            let folder = try #require(Library.shared.addFolder(named: "F", with: Array(pages[..<8]), in: space)).id
            let reloads = list.debugReloads
            oneStep(undo) { controller.movePickedSidebarSetToTabs([.folder(folder)] + pages[8...].map { .bookmark($0) }) }
            #expect(list.debugReloads - reloads < 6, "\(list.debugReloads - reloads) redraws")
            #expect(manager.currentTabs.map(\.displayTitle) == ["A"] + names)
            #expect(Library.shared.folder(folder) == nil)
            #expect(pages.allSatisfy { Library.shared.bookmark($0) == nil })
            undo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["A"])
            #expect(Library.shared.folders(in: space).pages(in: folder) == Set(pages[..<8]))
            #expect(!undo.canUndo)
        }
    }

    /// Picked pinned pages of another space let go among this one's tabs: the open one is the same page, here.
    @Test func pickedPagesFromAnotherSpaceBecomeTabsHere() throws {
        try inWindow(["A"], local: true) { controller, tabs, space in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "From").id
            let pages = ["x", "y", "z"].compactMap { Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/\($0)")!, title: $0, to: other)?.id }
            let folder = try #require(Library.shared.addFolder(named: "F", with: [pages[1], pages[2]], in: other)).id
            let open = manager.pageTab(for: try #require(Library.shared.bookmark(pages[1])))
            #expect(open.spaceID == other)
            controller.listMovePickedToTabs([.bookmark(pages[0]), .folder(folder)], at: 0, in: space, from: other)
            #expect(manager.tabs(in: space).map(\.displayTitle) == ["x", "y", "z", "A"])
            #expect(manager.tabs(in: space)[1] === open)
            #expect(open.spaceID == space)
            #expect(manager.tabs(in: other).isEmpty)
            #expect(Library.shared.bookmarks(in: other).isEmpty)
        }
    }

    /// Many picked tabs let go among another space's pinned rows: in order, the list redrawn a few times rather than once a
    /// tab, one ⌘Z.
    @Test func manyPickedTabsAmongAnotherSpacesPinsRedrawTheListAFewTimes() throws {
        let names = (0..<10).map { "T\($0)" }
        try inWindow(names, local: true) { controller, tabs, space in
            let manager = controller.tabManager, list = controller.sidebar.list, undo = controller.sidebarUndo
            let other = Library.shared.addSpace(name: "Pins").id
            let picked = tabs[1...].map { SidebarItem.tab($0.id) }
            let top = SidebarDrop(section: .bookmarks, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            let reloads = list.debugReloads
            oneStep(undo) { controller.listMovePicked(picked, around: picked[0], to: top, in: other) }
            #expect(list.debugReloads - reloads < 6, "\(list.debugReloads - reloads) redraws")
            #expect(Library.shared.bookmarks(in: other).map(\.title) == Array(names[1...]))
            #expect(manager.tabs(in: space).map(\.displayTitle) == ["T0"])
            undo.undo()
            #expect(manager.tabs(in: space).map(\.displayTitle) == names)
            #expect(Library.shared.bookmarks(in: other).isEmpty)
        }
    }

    /// ⌘Z after deleting a space of many tabs: all back in order, the list redrawn a few times rather than once a tab.
    @Test func aDeletedSpacesTabsComeBackInAFewRedraws() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let gone = Library.shared.addSpace(name: "Gone").id
        let controller = WindowManager.shared.newWindow(spaceID: Library.shared.spaces[0].id, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        let manager = controller.tabManager, list = controller.sidebar.list, undo = controller.sidebarUndo
        let pages = (0..<20).compactMap { URL(string: "http://127.0.0.1:9/gone/\($0)") }
        manager.adopt(pages.map { Tab(url: $0, title: $0.lastPathComponent, spaceID: gone) }, in: gone)
        oneStep(undo) { controller.removeSpaceWithUndo(gone) }
        #expect(Library.shared.space(gone) == nil)
        let reloads = list.debugReloads
        undo.undo()
        #expect(manager.tabs(in: gone).compactMap(\.url) == pages)
        #expect(list.debugReloads - reloads < pages.count, "\(list.debugReloads - reloads) redraws")
    }

    /// ⌘Z after deleting a space: its open pinned pages are open again at the page they were on, and you're on the one
    /// you were on.
    @Test func aDeletedSpacesPinnedPagesComeBackOpen() async throws {
        let server = try LocalPageServer { _, path in .html("<title>\(path)</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let gone = Library.shared.addSpace(name: "Gone").id
        let controller = WindowManager.shared.newWindow(spaceID: gone, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        let manager = controller.tabManager, undo = controller.sidebarUndo
        let home = site.appending(path: "pin"), deeper = home.appending(path: "deeper")
        let pin = try #require(Library.shared.addBookmark(url: home, title: "Pin", to: gone))
        let other = try #require(Library.shared.addBookmark(url: home.appending(path: "other"), title: "Other", to: gone))
        manager.adopt([Tab(url: home.appending(path: "tab"), title: "Tab", spaceID: gone)], in: gone)
        manager.openBookmark(other)
        manager.openBookmark(pin)
        let open = try #require(manager.bookmarkTab(for: pin.id))
        for page in [home, deeper] {
            if page != home { open.load(page) }
            for _ in 0..<250 where open.webView?.title != page.path { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(manager.selectedTab === open && open.url == deeper)
        oneStep(undo) { controller.removeSpaceWithUndo(gone) }
        #expect(Library.shared.space(gone) == nil && open.isClosed)
        undo.undo()
        #expect(manager.currentSpaceID == gone)
        #expect(manager.bookmarkTab(for: other.id) != nil)
        let back = try #require(manager.bookmarkTab(for: pin.id))
        #expect(back.url == deeper && manager.selectedTab === back)
        #expect(manager.tabs(in: gone).map(\.displayTitle) == ["Tab"])
    }

    /// Two windows sharing tabs (#162), the space deleted from the second: ⌘Z there goes back to the tab it was on.
    @Test func aDeletedSpaceComesBackAtYourTabInTheSecondSharingWindow() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let gone = Library.shared.addSpace(name: "Gone").id
        let first = WindowManager.shared.newWindow(spaceID: gone, showCommandBar: false, placement: .behind)
        defer { first.window?.close() }
        let second = WindowManager.shared.newWindow(spaceID: gone, showCommandBar: false, placement: .behind)
        defer { second.window?.close() }
        TabStore.share([first.tabManager, second.tabManager])
        let pages = (0..<3).compactMap { URL(string: "http://127.0.0.1:9/shared/\($0)") }
        let tabs = pages.map { Tab(url: $0, title: $0.lastPathComponent, spaceID: gone) }
        first.tabManager.adopt(tabs, in: gone)
        first.tabManager.select(tabs[0])
        second.tabManager.select(tabs[1])
        oneStep(second.sidebarUndo) { second.removeSpaceWithUndo(gone) }
        #expect(tabs.allSatisfy { $0.isClosed })
        second.sidebarUndo.undo()
        #expect(second.tabManager.tabs(in: gone).compactMap(\.url) == pages)
        #expect(second.tabManager.currentSpaceID == gone)
        #expect(second.tabManager.selectedTab?.url == pages[1])
    }

    /// ⌘Z puts back only what was removed, so folding a folder since doesn't stop it.
    @Test func removedPinsComeBackAfterAFolderFolds() throws {
        try inWindow(["A"]) { controller, _, space in
            let pages = pins(["x", "y", "z"], in: space)
            let folder = try #require(Library.shared.addFolder(named: "F", with: [pages[2].id], in: space))
            let order = Library.shared.bookmarks(in: space).map(\.id)
            controller.removePinnedWithUndo([pages[1].id])
            #expect(Library.shared.bookmark(pages[1].id) == nil)
            controller.listSetFolderOpen(folder.id, false)
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmarks(in: space).map(\.id) == order)
            #expect(Library.shared.folder(folder.id)?.isOpen == false)
            controller.sidebarUndo.redo()
            #expect(Library.shared.bookmark(pages[1].id) == nil)
        }
    }

    /// A pinned split removed and put back is where it was among the splits, so the step before undoes too.
    @Test func theStepBeforeARemovedSplitStillUndoes() throws {
        try inWindow(["A"]) { controller, _, space in
            let undo = controller.sidebarUndo, pages = pins(["v", "w", "x", "y", "z"], in: space)
            for (page, onto) in [(1, 0), (3, 2)] {
                Library.shared.joinKept(try #require(Library.shared.bookmark(pages[page].id)), onto: pages[onto].id, .pair(onRight: true))
            }
            try #require(Library.shared.pinnedSplits(in: space).count == 2)
            oneStep(undo) { controller.setIconWithUndo("star", forBookmark: pages[4].id) }
            oneStep(undo) { controller.removePinnedWithUndo([pages[0].id]) }
            try #require(Library.shared.pinnedSplits(in: space).count == 1)
            undo.undo()
            #expect(Library.shared.pinnedSplits(in: space).map(\.left) == [pages[0].id, pages[2].id])
            undo.undo()
            #expect(Library.shared.bookmark(pages[4].id)?.icon == nil)
        }
    }

    /// ⌫ on a picked tab and an open pinned page is one step: one ⌘Z brings back both, the page open.
    @Test func aPickedTabAndAnOpenPinComeBackWithOneUndo() throws {
        try inWindow(["A", "B"]) { controller, tabs, space in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/pin")!, title: "Pin", to: space))
            manager.openBookmark(pin)
            manager.select(tabs[0])
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            controller.listDelete([.bookmark(pin.id), .tab(tabs[1].id)])
            undo.endUndoGrouping()
            #expect(Library.shared.bookmark(pin.id) == nil)
            #expect(manager.currentTabs.map(\.displayTitle) == ["A"])
            #expect(undo.undoActionName == "Delete 2 items")
            for _ in 0..<2 {
                undo.undo()
                #expect(Library.shared.bookmark(pin.id) != nil)
                #expect(manager.bookmarkTab(for: pin.id) != nil)
                #expect(manager.currentTabs.map(\.displayTitle) == ["A", "B"])
                #expect(manager.selectedTab === tabs[0])
                undo.redo()
                #expect(Library.shared.bookmark(pin.id) == nil)
                #expect(manager.currentTabs.map(\.displayTitle) == ["A"])
            }
        }
    }

    /// Runs `step` as one event's worth of undo, as a key or a click is.
    private func oneStep(_ undo: UndoManager, _ step: () throws -> Void) rethrows {
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        try step()
    }

    enum SidebarStep: String, CaseIterable, Sendable { case move, nest, pin, favorite, remove, group, split }

    /// ⌘Z brings a closed tab back, then takes back the step before it, whichever tab closed; ⇧⌘Z does both again.
    @Test(arguments: SidebarStep.allCases) func theStepBeforeAClosedTabStillUndoes(step: SidebarStep) throws {
        for closing in 0..<4 {
            try inWindow(["A", "B", "C", "D"], local: true) { controller, tabs, space in
                let manager = controller.tabManager, undo = controller.sidebarUndo
                let favorite = Library.shared.addFavorite(url: URL(string: "about:blank#favorite")!, title: "Favorite", in: manager.profile.id)
                if step == .remove { manager.openBookmark(favorite) }
                /// The tabs in order, each with what it's under, its group and the pages beside it, then what's kept and open.
                @MainActor func state() -> [String] {
                    let list = manager.currentTabs.map { tab in
                        let parent = tab.parentID.flatMap(manager.tab(with:))?.displayTitle ?? "", group = tab.groupID.flatMap(manager.group)?.name ?? ""
                        return "\(tab.displayTitle) under \(parent) in \(group) beside \(manager.partners(of: tab).map(\.displayTitle))"
                    }
                    let kept = Library.shared.bookmarks(in: space) + Library.shared.favorites(in: manager.profile.id)
                    return list + kept.map { "\($0.title) kept, open as \(manager.bookmarkTab(for: $0.id)?.displayTitle ?? "")" }
                }
                let before = state()
                oneStep(undo) {
                    switch step {
                    case .move: controller.moveWithUndo(tabs[1], to: 3, in: space)
                    case .nest: controller.listAsOne("Nest") { manager.nest(tabs[1], deeper: true) }
                    case .pin: controller.move(.tab(tabs[1].id), to: .pinned)
                    case .favorite: controller.move(.tab(tabs[1].id), to: .favorites)
                    case .remove: controller.removeKept(.pinned(favorite.id))
                    case .group: controller.listAsOne("Group") { manager.makeGroup(with: [tabs[1], tabs[2]], name: "Group") }
                    case .split: controller.splitWithUndo(tabs[1], with: tabs[2])
                    }
                }
                let after = state(), label = "\(step), \(tabs[closing].displayTitle) closed"
                try #require(after != before)
                oneStep(undo) { controller.closeWithUndo(tabs[closing]) }
                let closed = state()
                #expect(tabs[closing].isClosed && closed != after, "\(label)")
                for _ in 0..<2 {
                    undo.undo()
                    #expect(state() == after, "\(label): it's back")
                    undo.undo()
                    #expect(state() == before, "\(label): the step before it is undone")
                    undo.redo()
                    #expect(state() == after, "\(label): the step again")
                    undo.redo()
                    #expect(state() == closed, "\(label): closed again")
                }
                #expect(manager.allTabs.allSatisfy { !$0.isClosed })
            }
        }
    }

    enum FolderStep: CaseIterable, Sendable { case moveTab, fileInFolder, rename }

    /// Opening or shutting a folder isn't an edit: ⌘Z still takes back the step before it, and ⇧⌘Z does it again.
    @Test(arguments: FolderStep.allCases) func aStepStillUndoesAfterAFolderOpensOrShuts(step: FolderStep) throws {
        try inWindow(["A", "B", "C", "D"], local: true) { controller, tabs, space in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let pages = pins(["x", "y"], in: space)
            let folder = try #require(Library.shared.addFolder(named: "F", with: [pages[0].id], in: space))
            /// The tabs, the folder's name and its pages.
            @MainActor func state() -> [String] {
                manager.currentTabs.map(\.displayTitle) + [Library.shared.folder(folder.id)?.name ?? ""]
                    + Library.shared.allBookmarkIDs(inFolder: folder.id).map { Library.shared.bookmark($0)?.title ?? "" }
            }
            for opens in [false, true] {
                Library.shared.setFolderOpen(folder.id, !opens)
                let before = state()
                oneStep(undo) {
                    switch step {
                    case .moveTab: controller.moveWithUndo(tabs[1], to: 3, in: space)
                    case .fileInFolder: controller.move(.pinned(pages[1].id), to: .folder, folder: folder.id)
                    case .rename: controller.listRenameFolder(folder.id, to: "Renamed")
                    }
                }
                let after = state()
                try #require(after != before)
                controller.listSetFolderOpen(folder.id, opens)
                undo.undo()
                #expect(state() == before)
                #expect(Library.shared.folder(folder.id)?.isOpen == opens, "the folder stays as it is")
                undo.redo()
                #expect(state() == after)
                #expect(Library.shared.folder(folder.id)?.isOpen == opens)
                undo.undo()
                #expect(state() == before)
            }
        }
    }

    /// Nor is opening a page a shut folder hid.
    @Test func aStepStillUndoesAfterAPageInAShutFolderOpens() throws {
        try inWindow(["A", "B", "C", "D"], local: true) { controller, tabs, space in
            let page = try #require(pins(["x"], in: space).first)
            let folder = try #require(Library.shared.addFolder(named: "F", with: [page.id], in: space))
            Library.shared.setFolderOpen(folder.id, false, tucking: [page.id])
            let before = controller.tabManager.currentTabs.map(\.id)
            oneStep(controller.sidebarUndo) { controller.moveWithUndo(tabs[1], to: 3, in: space) }
            try #require(controller.tabManager.currentTabs.map(\.id) != before)
            Library.shared.untuck(page.id)
            controller.sidebarUndo.undo()
            #expect(controller.tabManager.currentTabs.map(\.id) == before)
            #expect(Library.shared.folder(folder.id)?.tucked == nil)
        }
    }

    /// A folder a step opened shuts again with ⌘Z, and one you shut since stays shut.
    @Test func aFolderAMoveOpenedShutsAgainWithUndo() throws {
        try inWindow(["A"]) { controller, _, space in
            let undo = controller.sidebarUndo
            let outer = try #require(Library.shared.addFolder(named: "Outer", with: pins(["x"], in: space).map(\.id), in: space))
            let inner = try #require(Library.shared.addFolder(named: "Inner", with: pins(["y"], in: space).map(\.id), in: space))
            Library.shared.setFolderOpen(outer.id, false)
            oneStep(undo) { controller.listMoveFolder(inner.id, to: .max, in: space, parent: outer.id) }
            for shutsSince in [false, true] {
                #expect(Library.shared.folder(inner.id)?.parentID == outer.id)
                #expect(Library.shared.folder(outer.id)?.isOpen == true)
                if shutsSince { controller.listSetFolderOpen(outer.id, false) }
                undo.undo()
                #expect(Library.shared.folder(inner.id)?.parentID == nil)
                #expect(Library.shared.folder(outer.id)?.isOpen == false)
                undo.redo()
            }
        }
    }

    /// A real change to the pins since still leaves ⌘Z alone.
    @Test func aStepStaysAfterTheFolderIsRenamedElsewhere() throws {
        try inWindow(["A", "B", "C", "D"], local: true) { controller, tabs, space in
            let folder = try #require(Library.shared.addFolder(named: "F", with: pins(["x"], in: space).map(\.id), in: space))
            oneStep(controller.sidebarUndo) { controller.moveWithUndo(tabs[1], to: 3, in: space) }
            let moved = controller.tabManager.currentTabs.map(\.id)
            Library.shared.renameFolder(folder.id, to: "Renamed")
            controller.sidebarUndo.undo()
            #expect(controller.tabManager.currentTabs.map(\.id) == moved)
        }
    }

    /// ⌘Z after Pin Tab makes the page a tab again, and it stays one if that pin comes back another way (a backup).
    @Test func aTabUnpinnedWithUndoStaysATabWhenItsPinComesBack() throws {
        try inWindow(["A", "B"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            controller.move(.tab(tabs[1].id), to: .pinned)
            let pin = try #require(tabs[1].bookmarkID), pinned = Library.shared.snapshot
            controller.sidebarUndo.undo()
            #expect(tabs[1].bookmarkID == nil && Library.shared.bookmark(pin) == nil)
            Library.shared.restore(pinned)
            #expect(Library.shared.bookmark(pin) != nil && manager.bookmarkTab(for: pin) == nil)
            #expect(manager.currentTabs.map(\.id) == tabs.map(\.id))
        }
    }

    /// Two splits, a page of the first closed and brought back: the step before it still undoes.
    @Test func aStepBeforeASplitCameBackStillUndoes() throws {
        try inWindow(["A", "B", "C", "D", "E"], local: true) { controller, tabs, space in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.makeSplit(tabs[2], with: tabs[3])
            oneStep(undo) { controller.moveWithUndo(tabs[4], to: 0, in: space) }
            oneStep(undo) { controller.closeWithUndo(tabs[0]) }
            undo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["E", "A", "B", "C", "D"])
            undo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "B", "C", "D", "E"])
            #expect(manager.split(for: tabs[1]) != nil && manager.split(for: tabs[3]) != nil)
        }
    }

    /// Several closed at once, the one you were on brought back with ⇧⌘T: ⌘Z brings the rest back and leaves you on the
    /// tab you've gone to since.
    @Test func undoingSeveralClosedTabsStaysWhereYouWentAfterReopeningYours() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            controller.closeManyWithUndo([tabs[0], tabs[1]])
            #expect(manager.reopenClosedTab()?.displayTitle == "A")
            manager.select(tabs[2])
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "B", "C"])
            #expect(manager.selectedTab === tabs[2])
        }
    }

    /// A split turned and its line moved, or a tab given an icon, then a page of it closed and brought back: ⌘Z still
    /// takes those back.
    @Test func aSplitsLayoutAndATabsIconUndoAfterThePageCameBack() throws {
        try inWindow(["A", "B"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            manager.makeSplit(tabs[0], with: tabs[1])
            @MainActor func split() throws -> TabManager.SplitPair { try #require(manager.split(for: tabs[0])) }
            oneStep(undo) { controller.setIconWithUndo("star", for: tabs[1]) }
            oneStep(undo) { controller.toggleSplitOrientationWithUndo(tabs[0]) }
            let even = try split().shape
            var lower = even
            lower.moveRowLine(in: 0, to: 0.6, length: 600, minimum: 100)
            oneStep(undo) { controller.applyTileShape(lower, undoTo: even) }
            oneStep(undo) { controller.closeWithUndo(tabs[1]) }
            undo.undo()
            let back = try #require(manager.partner(of: tabs[0]))
            #expect(back !== tabs[1] && back.customIcon == "star")
            #expect(try split().shape.rowShares == [0.6, 0.6])
            undo.undo()
            #expect(try split().shape == even)
            undo.undo()
            #expect(try !split().vertical)
            undo.undo()
            #expect(back.customIcon == nil)
            undo.redo()
            #expect(back.customIcon == "star")
            undo.redo()
            #expect(try split().vertical)
        }
    }

    /// A page of a split moved to another window, closed and brought back there: ⌘Z there still sends it back into its
    /// split, and ⌘Z here then takes back what came before the move.
    @Test func aTabMovedToAWindowGoesBackAfterItClosedAndCameBack() throws {
        try inWindow(["A", "B", "C"], local: true) { controller, tabs, space in
            let there = TabManager(spaceID: space)
            defer { there.invalidate() }
            there.adopt([Tab(url: URL(string: "about:blank#there")!, title: "X", spaceID: space)], in: space)
            let target = BrowserWindowController(tabManager: there, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { target.window?.close() }
            let manager = controller.tabManager, undo = target.sidebarUndo
            manager.makeSplit(tabs[0], with: tabs[1])
            oneStep(controller.sidebarUndo) { controller.moveWithUndo(tabs[2], to: 0, in: space) }
            oneStep(undo) { controller.move([tabs[1]], to: target, at: 0, alone: true) }
            #expect(there.currentTabs.map(\.displayTitle) == ["B", "X"] && manager.split(for: tabs[0]) == nil)
            oneStep(undo) { target.closeWithUndo(tabs[1]) }
            undo.undo()
            undo.undo()
            #expect(there.currentTabs.map(\.displayTitle) == ["X"])
            #expect(manager.currentTabs.map(\.displayTitle) == ["C", "A", "B"])
            #expect(manager.partner(of: tabs[0])?.displayTitle == "B")
            let reopened = try #require(manager.partner(of: tabs[0]))
            #expect(reopened !== tabs[1])
            undo.redo()
            #expect(there.currentTabs.first === reopened && manager.split(for: tabs[0]) == nil)
            undo.undo()
            #expect(manager.partner(of: tabs[0]) === reopened)
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "B", "C"])
            #expect(manager.partner(of: tabs[0])?.displayTitle == "B")
        }
    }

    @Test func aRemovedFolderComesBackAfterALiveFolderFetches() throws {
        try inWindow(["A"]) { controller, _, space in
            let pages = pins(["x", "y"], in: space)
            let folder = try #require(Library.shared.addFolder(named: "F", with: pages.map(\.id), in: space))
            let live = try #require(Library.shared.addLiveFolder(named: "Feed", source: .feed(URL(string: "https://example.com/feed")!), limit: 25, namedByFeed: false, in: space))
            try run(SidebarMenus.folderMenu(for: folder, controller: controller).items.first { $0.title == "Remove Folder" })
            #expect(Library.shared.folder(folder.id) == nil)
            #expect(pages.allSatisfy { Library.shared.bookmark($0.id) != nil })
            Library.shared.setLiveItems([LiveItem(key: "1", url: URL(string: "https://example.com/1")!, title: "One", bookmarkID: UUID())], ofFolder: live.id)
            controller.sidebarUndo.undo()
            #expect(Library.shared.folder(folder.id)?.bookmarkIDs == pages.map(\.id))
            #expect(Library.shared.allBookmarkIDs(inFolder: live.id).count == 1)
        }
    }

    /// A change elsewhere in the library, as a sync makes, leaves Unpin's ⌘Z working.
    @Test func unpinnedTabsGoBackAfterAChangeInAnotherSpace() throws {
        try inWindow(["A", "B"]) { controller, tabs, space in
            controller.tabManager.bookmarkTab(tabs[0], in: space)
            let id = try #require(tabs[0].bookmarkID)
            let other = try #require(Library.shared.spaces.first { $0.id != space }).id
            controller.unpinMarked([id])
            #expect(tabs[0].bookmarkID == nil && Library.shared.bookmark(id) == nil)
            let synced = try #require(pins(["synced"], in: other).first)
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmark(id) != nil)
            #expect(tabs[0].bookmarkID == id)
            #expect(Library.shared.bookmark(synced.id) != nil)
            // One page's own Unpin Tab the same.
            try run(SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(id))).id), controller: controller).items.first { $0.title == "Unpin Tab" })
            #expect(Library.shared.bookmark(id) == nil)
            Library.shared.removeBookmark(synced.id)
            controller.sidebarUndo.undo()
            #expect(tabs[0].bookmarkID == id && Library.shared.bookmark(id) != nil)
        }
    }

    /// Either half of a pinned split removes both pages, and the item says so.
    @Test func removingHalfAPinnedSplitCountsBothPages() throws {
        try inWindow(["A"]) { controller, _, space in
            let pages = pins(["x", "y"], in: space)
            Library.shared.joinKept(try #require(Library.shared.bookmark(pages[1].id)), onto: pages[0].id, .pair(onRight: true))
            try #require(Library.shared.pinnedSplit(containing: pages[1].id) != nil)
            let menu = SidebarMenus.itemMenu(for: .pinned((pages[1]).id), controller: controller)
            #expect(!titles(menu).contains("Remove Pinned Page"))
            try run(menu.items.first { $0.title == "Remove 2 Pinned Pages" })
            #expect(pages.allSatisfy { Library.shared.bookmark($0.id) == nil })
        }
    }

    @Test func aSplitLeadsWithSeparatingItAndEachPageGetsItsOwnMenu() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            // The right half of the row: its own menu, not the left page's.
            let menu = try #require(controller.listMenu(for: .tab(tabs[0].id), page: tabs[1]))
            #expect(Array(titles(menu).prefix(2)) == ["Separate Tabs", "-"])
            #expect(titles(menu).contains("Pin Split View"))
            #expect(!titles(menu).contains("Remove from Split View"))
            #expect(!titles(menu).contains("Open in Split View"))
            try run(menu.items.first)
            #expect(manager.split(for: tabs[0]) == nil)
        }
    }

    @Test func onePageOfThreeCanLeaveTheRestSideBySide() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            let placed = try #require(TileShape.placing(.bottomRight, beside: manager.split(for: tabs[0])?.shape.regions ?? []))
            manager.tile(tabs[2], beside: tabs[0], .place(region: .bottomRight, regions: placed))
            #expect(manager.split(for: tabs[2])?.isGroup == true)
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[2]).id), controller: controller)
            #expect(Array(titles(menu).prefix(3)) == ["Remove from Split View", "Separate Tabs", "-"])
            try run(menu.items.first)
            #expect(manager.split(for: tabs[2]) == nil)
            #expect(manager.split(for: tabs[0])?.ids.count == 2)
        }
    }

    @Test func groupsAreOneItemOrOneSubmenu() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: [tabs[0]], name: "Reading"))
            // With another group, joining one or starting one is one submenu, New Group first.
            let outside = SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)
            #expect(!titles(outside).contains("New Group with Tab"))
            let add = try #require(outside.items.first { $0.title == "Add to Group" }?.submenu)
            #expect(titles(add) == ["New Group", "-", "Reading"])
            #expect(titles(SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller)).contains("Remove from Group"))
            let header = SidebarMenus.groupMenu(for: try #require(manager.group(group)), controller: controller)
            #expect(titles(header) == ["Collapse Group", "-", "Ungroup", "Move to Space", "-", "Rename", "-", "Pin and Close Group", "Close Group", "Delete Tab"])
        }
    }

    /// Put a group away from its header and bring it back from the folder (#1074). Each click is one step,
    /// including the split and the change of selection. Undo may recreate the tabs.
    @Test func pinAndCloseGroupAndUnpinGroupEachUndoInOneStep() throws {
        try inWindow(["Outside", "Reading", "Left", "Right"], local: true) { controller, tabs, space in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            manager.makeSplit(tabs[2], with: tabs[3])
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Research"))
            manager.select(tabs[3])
            let urls = tabs.dropFirst().map(\.keptURL)
            @MainActor func putAway() throws -> BookmarkFolder {
                let folder = try #require(Library.shared.folders(in: space).first { $0.groupID == group })
                #expect(folder.name == "Research")
                #expect(folder.bookmarkIDs.compactMap { Library.shared.bookmark($0)?.url } == urls)
                #expect(folder.bookmarkIDs.allSatisfy { manager.bookmarkTab(for: $0) == nil })
                let right = try #require(folder.bookmarkIDs.last)
                #expect(Library.shared.pinnedSplit(containing: right)?.ids == Array(folder.bookmarkIDs.suffix(2)))
                #expect(manager.currentTabs.map(\.id) == [tabs[0].id])
                #expect(manager.selectedTab === tabs[0])
                return folder
            }
            @MainActor func open(selected: Int) throws {
                #expect(!Library.shared.folders(in: space).contains { $0.groupID == group })
                #expect(manager.group(group)?.name == "Research")
                let pages = manager.tabs(inGroup: group)
                try #require(pages.map(\.keptURL) == urls)
                #expect(manager.split(for: pages[1])?.ids == [pages[1].id, pages[2].id])
                #expect(manager.selectedTab === pages[selected])
            }
            let header = SidebarMenus.groupMenu(for: try #require(manager.group(group)), controller: controller)
            undo.removeAllActions()
            try oneStep(undo) { try run(header.items.first { $0.title == "Pin and Close Group" }) }
            _ = try putAway()
            #expect(tabs.dropFirst().allSatisfy { $0.isClosed })
            try #require(undo.undoActionName == "Pin and Close Group")
            undo.undo()
            try open(selected: 2)
            #expect(!undo.canUndo)
            let other = try #require(Library.shared.spaces.first { $0.id != space })
            manager.switchToSpace(other.id)
            undo.redo()
            #expect(undo.canRedo)
            #expect(manager.currentSpaceID == other.id)
            manager.switchToSpace(space)
            undo.redo()
            let folder = try putAway()
            let menu = SidebarMenus.folderMenu(for: folder, controller: controller)
            #expect(Array(titles(menu).prefix(2)) == ["Open All in Tabs", "Unpin Group"])
            try oneStep(undo) { try run(menu.items.first { $0.title == "Unpin Group" }) }
            try open(selected: 0)
            try #require(undo.undoActionName == "Unpin Group")
            undo.undo()
            _ = try putAway()
            undo.redo()
            try open(selected: 0)
        }
    }

    /// A new window with only the saved library has no closed tabs or undo stack to draw on.
    @Test func aSavedGroupReopensFromTheLibraryAlone() throws {
        let library = Library.shared
        var saved = Data(), urls: [URL] = []
        try inWindow(["Outside", "Notes", "Left", "Right"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            manager.makeSplit(tabs[2], with: tabs[3])
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Later"))
            urls = tabs.dropFirst().map(\.keptURL)
            controller.pinAndCloseGroup(group)
            saved = try JSONEncoder().encode(Library.Stored(spaces: library.spaces, searchEngine: library.searchEngine))
        }
        try inWindow(["Outside"], local: true) { controller, _, space in
            var restored = library.contents
            restored.spaces = try JSONDecoder().decode(Library.Stored.self, from: saved).spaces
            library.replaceContents(restored)
            let manager = controller.tabManager
            try #require(manager.recentlyClosedTabs.isEmpty)
            let folder = try #require(library.folders(in: space).first { $0.name == "Later" })
            let group = try #require(folder.groupID)
            controller.unpinGroup(folder.id)
            let pages = manager.tabs(inGroup: group)
            try #require(pages.map(\.keptURL) == urls)
            #expect(manager.group(group)?.name == "Later")
            #expect(manager.selectedTab === pages[0])
            #expect(manager.split(for: pages[1])?.ids == [pages[1].id, pages[2].id])
        }
    }

    @Test func unpinGroupKeepsTheSelectedPage() throws {
        try inWindow(["First", "Second"], local: true) { controller, tabs, _ in
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: tabs, name: "Reading"))
            manager.select(tabs[1])
            let pin = SidebarMenus.itemMenu(for: .tab(tabs[1].id), controller: controller)
            try run(pin.items.first { $0.title == "Pin Group" })
            let id = try #require(tabs[1].bookmarkID)
            let folder = try #require(Library.shared.pinnedGroup(containing: id))
            #expect(manager.selectedTab === tabs[1])
            let menu = SidebarMenus.folderMenu(for: folder, controller: controller)
            try run(menu.items.first { $0.title == "Unpin Group" })
            #expect(manager.tabs(inGroup: group).map(\.id) == tabs.map(\.id))
            #expect(manager.selectedTab === tabs[1])
        }
    }

    /// A group can contain folders and even another saved group. Unpin Group acts on its own pages;
    /// moving the whole folder to Tabs explicitly takes its contents too.
    @Test(arguments: [false, true])
    func unpinningAGroupKeepsItsSubfoldersIntact(moveFolder: Bool) throws {
        try inWindow(["Outside", "First", "Second", "Left", "Right"], local: true) { controller, tabs, space in
            let manager = controller.tabManager, library = Library.shared, undo = controller.sidebarUndo
            let outer = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "Work"))
            manager.makeSplit(tabs[3], with: tabs[4])
            let inner = try #require(manager.makeGroup(with: [tabs[3], tabs[4]], name: "Sources"))
            let work = try #require(manager.pinGroup(outer))
            let sources = try #require(manager.pinGroup(inner))
            library.moveFolder(sources.id, to: .max, in: space, parent: .some(work.id))
            let first = try #require(sources.bookmarkIDs.first)
            try #require(library.allBookmarkIDs(inFolder: work.id) == work.bookmarkIDs + sources.bookmarkIDs)
            oneStep(undo) {
                if moveFolder {
                    controller.listMovePickedToTabs([.folder(work.id)], at: 0, in: space, from: space)
                } else {
                    controller.unpinGroup(work.id)
                }
            }
            @MainActor func check() {
                #expect(library.folder(work.id) == nil)
                #expect(manager.tabs(inGroup: outer).map(\.id) == [tabs[1].id, tabs[2].id])
                #expect(manager.split(for: tabs[3])?.ids == [tabs[3].id, tabs[4].id])
                if moveFolder {
                    #expect(manager.tabs(in: space).map(\.id) == [tabs[1].id, tabs[2].id, tabs[3].id, tabs[4].id, tabs[0].id])
                    #expect(manager.tabs(inGroup: inner).map(\.id) == [tabs[3].id, tabs[4].id])
                    #expect(library.folder(sources.id) == nil)
                } else {
                    #expect(library.folder(sources.id)?.parentID == nil)
                    #expect(library.pinnedGroup(containing: first)?.groupID == inner)
                    #expect(library.pinnedSplit(containing: first)?.ids == sources.bookmarkIDs)
                    #expect(manager.bookmarkTab(for: first) === tabs[3])
                }
            }
            check()
            undo.undo()
            #expect(library.folder(sources.id)?.parentID == work.id)
            #expect(library.allBookmarkIDs(inFolder: work.id) == work.bookmarkIDs + sources.bookmarkIDs)
            undo.redo()
            check()
        }
    }

    @Test func onlyASinglePinnedGroupOffersUnpinGroup() throws {
        try inWindow(["Outside", "First", "Second"], local: true) { controller, tabs, space in
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Reading"))
            let folder = try #require(manager.pinGroup(group))
            let marks = pins(["Extra"], in: space)
            let plain = try #require(Library.shared.addFolder(named: "Other", with: marks.map(\.id), in: space))
            #expect(!titles(SidebarMenus.folderMenu(for: plain, controller: controller)).contains("Unpin Group"))
            let list = controller.sidebar.list
            list.mark(folders: [folder.id, plain.id])
            #expect(Set(list.marked) == [.folder(folder.id), .folder(plain.id)])
            #expect(!titles(SidebarMenus.folderMenu(for: folder, controller: controller)).contains("Unpin Group"))
        }
    }

    @Test func privateWindowsLeavePinnedGroupsAlone() throws {
        try inWindow(["First", "Second"], isPrivate: true, local: true) { controller, tabs, space in
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: tabs, name: "Private"))
            let header = SidebarMenus.groupMenu(for: try #require(manager.group(group)), controller: controller)
            #expect(!titles(header).contains("Pin and Close Group"))
            #expect(titles(header).last == "Delete Tab")
            let pin = Bookmark(url: Bookmark.emptyTab, title: "Saved")
            Library.shared.addPinnedGroup([pin], named: "Saved", group: UUID(), isOpen: true, to: space)
            let folder = try #require(Library.shared.pinnedGroup(containing: pin.id))
            #expect(!titles(SidebarMenus.folderMenu(for: folder, controller: controller)).contains("Unpin Group"))
            let before = Library.shared.snapshot
            controller.pinAndCloseGroup(group)
            controller.unpinGroup(folder.id)
            #expect(Library.shared.snapshot == before)
            #expect(manager.tabs(inGroup: group).map(\.id) == tabs.map(\.id))
        }
    }

    /// A tab whose group has Settings in it pins the group and adds to Favorites like any other: every tab pins.
    @Test func aTabInAGroupWithSettingsPinsAndAddsToFavorites() throws {
        try inWindow(["A"]) { controller, tabs, space in
            let manager = controller.tabManager
            let settings = Tab(url: try #require(URL(string: "zigzag://settings")), title: "Settings", spaceID: space)
            manager.adopt([settings], in: space)
            _ = try #require(manager.makeGroup(with: [tabs[0], settings], name: "Mixed"))
            manager.select(tabs[0])
            let menu = titles(SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller))
            #expect(menu.contains("Pin Group"))
            #expect(menu.contains("Add to Favorites"))
            let actions = CommandRanker.contextActions(CommandRanker.context(for: manager)).map(\.id)
            #expect(actions.contains("pin") && actions.contains("favorite"))
            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.addToFavorites(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
        }
    }

    @Test func pickedRowsOrganizeThenClose() {
        inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let menu = SidebarMenus.markedMenu(for: [.tab(tabs[0].id), .tab(tabs[1].id)], controller: controller)
            // Only the tab you're on is running, so only it can be suspended.
            #expect(titles(menu) == ["Suspend Page", "-", "Pin 2 Tabs", "Add 2 to Favorites", "Add 2 to New Folder", "Group 2 Tabs", "Move 2 to Space", "-", "Close 2 Tabs", "Delete 2 Tabs"])
        }
    }

    @Test func aPrivateWindowsTabKeepsOutOfSavesAndWindows() throws {
        try inWindow(["A", "B"], isPrivate: true) { controller, tabs, _ in
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)
            #expect(!titles(menu).contains("Pin Tab") && !titles(menu).contains("Add to Favorites"))
            #expect(!titles(menu).contains("Move Tab to New Window") && !titles(menu).contains("Open in Zigzag Mini"))
            #expect(titles(menu).contains("Move to Space"))
        }
    }

    /// A private window leaves your pins and favorites as they are: no Add to Favorites, Rename or Change Icon on
    /// them, File › Add to Favorites is off, and a rename that gets through anyway writes nothing.
    @Test func aPrivateWindowNeitherFavoritesNorRenamesYourPins() throws {
        try inWindow(["A", "B"], isPrivate: true) { controller, _, space in
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu/pin")!, title: "Pin", to: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/menu/favorite")!, title: "Favorite", in: controller.tabManager.profile.id)
            let writes = ["Add to Favorites", "Rename", "Rename…", SidebarMenus.changeIconTitle]
            let pinned = titles(SidebarMenus.itemMenu(for: .pinned((pin).id), controller: controller))
            #expect(!pinned.contains { writes.contains($0) }, "\(pinned)")
            let favorites = titles(SidebarMenus.itemMenu(for: .pinned((favorite).id), controller: controller))
            #expect(!favorites.contains { writes.contains($0) }, "\(favorites)")

            // On the pinned page itself, File › Add to Favorites is off and does nothing.
            let manager = controller.tabManager
            let tab = manager.pageTab(for: pin)
            manager.select(tab)
            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.addToFavorites(_:)), keyEquivalent: "")
            #expect(!controller.validateMenuItem(item))
            controller.addToFavorites(item)
            #expect(!Library.shared.isFavorite(pin.id))

            BookmarkEditor.edit(pin.id, in: controller)
            controller.listRenameBookmark(pin.id, to: "Renamed")
            #expect(Library.shared.bookmark(pin.id)?.title == "Pin")
        }
    }

    /// A private window leaves your pins where they are: no filing, moving or folder edits in its menus, and a drop
    /// or a menu action that gets through anyway changes nothing.
    @Test func aPrivateWindowLeavesYourPinsWhereTheyAre() throws {
        try inWindow(["A", "B"], isPrivate: true) { controller, _, space in
            let first = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu/first")!, title: "First", to: space))
            let second = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu/second")!, title: "Second", to: space))
            let folder = try #require(Library.shared.addFolder(named: "Kept", with: [first.id], in: space))
            let other = try #require(Library.shared.spaces.first { $0.id != space }?.id)
            let before = Library.shared.snapshot

            let pinned = titles(SidebarMenus.itemMenu(for: .pinned((first).id), controller: controller))
            for title in ["Add to New Folder", "Add to Folder", "Remove from Folder", "Move to Space"] { #expect(!pinned.contains(title), "\(title)") }
            let picked = titles(SidebarMenus.markedMenu(for: [.bookmark(first.id), .bookmark(second.id)], controller: controller))
            #expect(!picked.contains { $0.hasPrefix("Add 2 to") || $0.hasPrefix("Unpin") }, "\(picked)")
            let shelf = titles(SidebarMenus.folderMenu(for: folder, controller: controller))
            for title in ["New Folder Inside", "Rename", SidebarMenus.changeIconTitle, "Remove Folder"] { #expect(!shelf.contains(title), "\(title)") }
            #expect(shelf.contains("Open All in Tabs"))

            controller.move(.pinned(second.id), to: .pinned, at: TabManager.ItemLanding(space: space, index: 0))
            controller.move(.pinned(second.id), to: .pinned, at: TabManager.ItemLanding(space: other))
            controller.move(.pinned(second.id), to: .folder, folder: folder.id)
            controller.listMoveFolder(folder.id, to: Int.max, in: other, parent: nil)
            controller.listRenameFolder(folder.id, to: "Renamed")
            controller.newFolder(with: [second.id])
            controller.fileMarked([.bookmark(second.id)], in: nil)
            controller.unpinMarked([second.id])
            controller.favoriteMarked([.bookmark(second.id)])
            #expect(Library.shared.snapshot == before)
        }
    }

    /// A live folder's menu: what's new, its source and deleting it, never filing into it; its pages' menu: read or
    /// unread, and no renaming, filing or removing.
    @Test func aLiveFoldersMenuReadsRefreshesEditsAndDeletes() throws {
        try inWindow(["A"]) { controller, _, space in
            let folder = try #require(Library.shared.addLiveFolder(named: "News", source: .feed(URL(string: "https://example.com/menu/feed")!), limit: 25,
                                                                   namedByFeed: false, in: space))
            LiveFolders.shared.apply(.entries([LiveFeed.Entry(key: "n1", url: URL(string: "https://example.com/menu/n1")!, title: "N1")], title: nil, feed: nil,
                                              validators: .init()), to: folder.id)
            let shown = try #require(Library.shared.folder(folder.id))
            #expect(titles(SidebarMenus.folderMenu(for: shown, controller: controller))
                    == ["Updated Just Now", "-", "Open All in Tabs", "-", "Close Folder", "-", "Mark All as Read", "Refresh Now", "-", "Edit…", SidebarMenus.changeIconTitle, "-", "Delete Live Folder"])
            let page = try #require(shown.bookmarkIDs.first.flatMap(Library.shared.bookmark))
            let pageMenu = titles(SidebarMenus.itemMenu(for: .pinned((page).id), controller: controller))
            #expect(pageMenu.contains("Mark as Read"))
            for title in ["Rename", "Unpin Tab", "Add to Folder", "Add to New Folder", "Move to Space", SidebarMenus.removePinsTitle(1)] { #expect(!pageMenu.contains(title), "\(title)") }
            // Couldn't refresh: when it last could, why not, and Try Again in Refresh Now's place.
            LiveFolders.shared.apply(.failed(.status(500), retryAfter: nil), to: folder.id)
            let failed = titles(SidebarMenus.folderMenu(for: shown, controller: controller))
            #expect(Array(failed.prefix(5)) == ["Updated Just Now", "-", "Couldn’t Refresh", LiveProblem.status(500).message, "Try Again"])
            #expect(!failed.contains("Refresh Now"))
            LiveFolders.shared.apply(.offline, to: folder.id)
            #expect(Array(titles(SidebarMenus.folderMenu(for: shown, controller: controller)).prefix(5)) == ["Updated Just Now", "-", "Couldn’t Refresh", "You’re offline.", "Try Again"])
            // Deleted with its pages, and back with ⌘Z.
            let menu = SidebarMenus.folderMenu(for: shown, controller: controller)
            try run(menu.item(withTitle: "Delete Live Folder"))
            #expect(Library.shared.folder(folder.id) == nil)
            #expect(Library.shared.bookmark(page.id) == nil)
            controller.sidebarUndo.undo()
            #expect(Library.shared.folder(folder.id)?.bookmarkIDs == shown.bookmarkIDs)
        }
    }

    /// Picked pages of a live folder have no Remove, and ⌫ leaves them, as they're their feed's; with a pinned page of
    /// your own picked too, only that one goes.
    @Test func pickedPagesOfALiveFolderArentRemoved() throws {
        try inWindow(["A"]) { controller, _, space in
            let folder = try liveFolder(in: space)
            let own = try #require(pins(["own"], in: space).first)
            let picked = Library.shared.allBookmarkIDs(inFolder: folder).prefix(2).map { SidebarItem.bookmark($0) }
            @MainActor func order() -> [UUID] { Library.shared.bookmarks(in: space).map(\.id) }
            let before = order()
            #expect(!titles(SidebarMenus.markedMenu(for: picked, controller: controller)).contains { $0.hasPrefix("Remove") })
            controller.listDelete(picked)
            #expect(order() == before && !controller.sidebarUndo.canUndo)
            let mixed = picked + [.bookmark(own.id)]
            try run(SidebarMenus.markedMenu(for: mixed, controller: controller).items.first { $0.title == "Remove Pinned Page" })
            #expect(order() == before.filter { $0 != own.id })
            controller.sidebarUndo.undo()
            #expect(order() == before)
            controller.listDelete(mixed)
            #expect(order() == before.filter { $0 != own.id })
            controller.sidebarUndo.undo()
            #expect(order() == before)
        }
    }

    /// Unpinned, a live folder's pages are tabs and the folder keeps its own; ⌘Z takes the tabs back, an open one into
    /// the folder, and leaves no copies among the pins.
    @Test func unpinnedPagesOfALiveFolderGoBackWithNoCopies() throws {
        try inWindow(["A"], local: true) { controller, tabs, space in
            let manager = controller.tabManager
            let folder = try liveFolder(in: space)
            let pages = Library.shared.allBookmarkIDs(inFolder: folder)
            manager.openBookmark(try #require(Library.shared.bookmark(pages[0])))
            let open = try #require(manager.bookmarkTab(for: pages[0]))
            manager.select(tabs[0])
            for _ in 0..<2 {
                controller.unpinMarked(Array(pages.prefix(2)))
                #expect(manager.currentTabs.count == 3 && open.bookmarkID == nil)
                #expect(Library.shared.bookmarks(in: space).count == 3)
                controller.sidebarUndo.undo()
                #expect(manager.currentTabs.map(\.displayTitle) == ["A"])
                #expect(manager.bookmarkTab(for: pages[0]) === open)
                #expect(Library.shared.bookmarks(in: space).map(\.id) == pages)
                #expect(Library.shared.allBookmarkIDs(inFolder: folder) == pages)
            }
        }
    }

    /// A live folder with three pages, the space's only pinned pages.
    private func liveFolder(in space: UUID) throws -> UUID {
        Library.shared.removeBookmarks(Library.shared.bookmarks(in: space).map(\.id))
        let folder = try #require(Library.shared.addLiveFolder(named: "News", source: .feed(URL(string: "https://example.com/menu/picked")!), limit: 25, namedByFeed: false, in: space))
        Library.shared.setLiveItems((1...3).map { LiveItem(key: "\($0)", url: URL(string: "http://127.0.0.1:9/live/\($0)")!, title: "N\($0)", bookmarkID: UUID()) }, ofFolder: folder.id)
        return folder.id
    }

    /// A live folder's menu opens with when it was last updated, or Updating… while it fetches, and Refresh Now
    /// fetches it.
    @Test func aLiveFoldersMenuSaysWhenItWasUpdated() async throws {
        let live = LiveFolders.shared
        let (clock, fetcher) = (live.now, live.fetcher)
        defer { live.now = clock; live.fetcher = fetcher; LiveFoldersTests.Server.reset() }
        let config = LiveFetcher.configuration(userAgent: "Zigzag tests")
        config.protocolClasses = [LiveFoldersTests.Server.self]
        live.fetcher = LiveFetcher(configuration: config)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/menu/0")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let folder = try #require(Library.shared.addLiveFolder(named: "News", source: .feed(URL(string: "https://example.com/menu/updated")!), limit: 25,
                                                               namedByFeed: false, in: space))
        // Never fetched: no line.
        #expect(titles(SidebarMenus.folderMenu(for: folder, controller: controller)).first != "Updating…")
        #expect(!titles(SidebarMenus.folderMenu(for: folder, controller: controller)).contains { $0.hasPrefix("Updated") })
        let fetched = Date()
        live.now = { fetched }
        live.apply(.unchanged, to: folder.id)
        live.now = { fetched.addingTimeInterval(5 * 60) }
        let menu = SidebarMenus.folderMenu(for: folder, controller: controller)
        #expect(Array(titles(menu).prefix(2)) == ["Updated 5 Minutes Ago", "-"])
        #expect(menu.items.first?.isEnabled == false)
        // Refresh Now fetches, and the menu says so while it does.
        try run(menu.items.first { $0.title == "Refresh Now" })
        for _ in 0..<1000 where !live.isRefreshing(folder.id) { await Task.yield() }
        #expect(titles(SidebarMenus.folderMenu(for: folder, controller: controller)).first == "Updating…")
        for _ in 0..<500 where live.isRefreshing(folder.id) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(LiveFoldersTests.Server.requests.last?.url?.absoluteString == "https://example.com/menu/updated")
    }

    /// A live folder in a window of its own, fetched from the test server, which holds each request until `gate`
    /// lets it through.
    private func withLiveFolder(_ address: String, _ body: (BrowserWindowController, BookmarkFolder, DispatchSemaphore) async throws -> Void) async throws {
        let live = LiveFolders.shared
        let (clock, fetcher) = (live.now, live.fetcher)
        defer { live.now = clock; live.fetcher = fetcher; LiveFoldersTests.Server.reset() }
        let config = LiveFetcher.configuration(userAgent: "Zigzag tests")
        config.protocolClasses = [LiveFoldersTests.Server.self]
        live.fetcher = LiveFetcher(configuration: config)
        let gate = DispatchSemaphore(value: 0)
        LiveFoldersTests.Server.gate = gate
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/menu/0")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let folder = try #require(Library.shared.addLiveFolder(named: "News", source: .feed(URL(string: address)!), limit: 25, namedByFeed: false, in: space))
        controller.sidebar.list.reload(animated: false)
        try await body(controller, folder, gate)
    }

    private func waitForFetch(_ id: UUID, running: Bool) async throws {
        for _ in 0..<500 where LiveFolders.shared.isRefreshing(id) != running { try await Task.sleep(for: .milliseconds(10)) }
        #expect(LiveFolders.shared.isRefreshing(id) == running)
    }

    /// Saves the open live folder sheet with this address.
    private func saveLiveFolderSheet(_ address: String) throws {
        func fields(_ view: NSView) -> [FilledField] { view.subviews.flatMap { (($0 as? FilledField).map { [$0] } ?? []) + fields($0) } }
        let sheet = try #require(LiveFolderSheet.current)
        try #require(fields(sheet).first).stringValue = address
        sheet.revalidate()
        sheet.debugAnswer(true)
    }

    private func pageTitles(_ folder: UUID) -> [String] {
        Library.shared.allBookmarkIDs(inFolder: folder).compactMap { Library.shared.bookmark($0)?.title }
    }

    private func waitForPages(_ titles: [String], in folder: UUID) async throws {
        for _ in 0..<500 where pageTitles(folder) != titles || LiveFolders.shared.isRefreshing(folder) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(pageTitles(folder) == titles)
    }

    private func answerFeed(_ address: String, _ titles: [String]) {
        let items = titles.map { "<item><title>\($0)</title><link>https://example.com/menu/\($0)</link><guid>\($0)</guid></item>" }.joined()
        LiveFoldersTests.Server.answer(address, .init(headers: ["ETag": "\"\(address)\""], body: Data("<rss version=\"2.0\"><channel><title>T</title>\(items)</channel></rss>".utf8)))
    }

    /// ⌘Z takes a new live folder away once its feed has come too, and only that: a page pinned since stays, and the
    /// folder that opened for it is shut again. ⇧⌘Z brings it back with its pages.
    @Test func aNewLiveFolderIsUndoneOnceItsFeedCame() async throws {
        try await withLiveFolder("https://example.com/menu/other") { controller, _, _ in
            LiveFoldersTests.Server.gate = nil
            let address = "https://example.com/menu/added.xml", undo = controller.sidebarUndo
            answerFeed(address, ["One", "Two"])
            let space = controller.tabManager.currentSpaceID
            let first = try #require(pins(["first"], in: space).first)
            let home = try #require(Library.shared.addFolder(named: "Home", with: [first.id], in: space))
            Library.shared.setFolderOpen(home.id, false)
            controller.newLiveFolder(inside: home.id)
            try saveLiveFolderSheet(address)
            let made = try #require(Library.shared.liveFolders.first { $0.live?.source.address?.absoluteString == address })
            #expect(Library.shared.folder(home.id)?.isOpen == true)
            try await waitForPages(["One", "Two"], in: made.id)
            let since = try #require(pins(["since"], in: space).first)
            let kept = Library.shared.bookmarks(in: space).map(\.id).filter { !Library.shared.isLivePage($0) }
            for _ in 0..<2 {
                undo.undo()
                #expect(Library.shared.folder(made.id) == nil)
                #expect(Library.shared.bookmarks(in: space).map(\.id) == kept && kept.contains(since.id))
                #expect(Library.shared.folder(home.id)?.isOpen == false)
                undo.redo()
                #expect(Library.shared.folder(made.id)?.parentID == home.id)
                #expect(pageTitles(made.id) == ["One", "Two"])
            }
            undo.undo()
            let later = try #require(pins(["later"], in: space).first)
            undo.redo()
            #expect(pageTitles(made.id) == ["One", "Two"] && Library.shared.bookmark(later.id) != nil)
        }
    }

    /// Saved before its address was looked up, the sheet leaves the feed to the folder's fetch: it's asked for once.
    @Test func aSavedLiveFolderSheetLooksNothingUp() async throws {
        try await withLiveFolder("https://example.com/menu/quiet") { controller, _, _ in
            LiveFoldersTests.Server.gate = nil
            let address = "https://example.com/menu/once.xml"
            answerFeed(address, ["One"])
            controller.newLiveFolder()
            try saveLiveFolderSheet(address)
            let made = try #require(Library.shared.liveFolders.first { $0.live?.source.address?.absoluteString == address })
            try await waitForPages(["One"], in: made.id)
            // Past the 0.6 seconds a lookup waits.
            try await Task.sleep(for: .milliseconds(800))
            #expect(LiveFoldersTests.Server.requests.filter { $0.url?.absoluteString == address }.count == 1)
        }
    }

    /// ⌘Z takes back a live folder's new source once its feed has come too: the old feed's pages come back, the ones
    /// read still read. ⇧⌘Z changes it again.
    @Test func anEditedLiveFolderIsUndoneOnceItsFeedCame() async throws {
        let old = "https://example.com/menu/old.xml", new = "https://example.com/menu/new.xml"
        try await withLiveFolder(old) { controller, folder, _ in
            LiveFoldersTests.Server.gate = nil
            let live = LiveFolders.shared, undo = controller.sidebarUndo
            answerFeed(old, ["One", "Two"])
            answerFeed(new, ["Other"])
            @MainActor func address() -> String? { Library.shared.folder(folder.id)?.live?.source.address?.absoluteString }
            live.refreshNow(folder.id)
            try await waitForPages(["One", "Two"], in: folder.id)
            live.markRead(bookmark: try #require(Library.shared.allBookmarkIDs(inFolder: folder.id).first))
            #expect(live.unreadCount(folder.id) == 1)
            controller.editLiveFolder(folder.id)
            try saveLiveFolderSheet(new)
            try await waitForPages(["Other"], in: folder.id)
            for _ in 0..<2 {
                undo.undo()
                #expect(address() == old)
                try await waitForPages(["One", "Two"], in: folder.id)
                #expect(live.unreadCount(folder.id) == 1)
                undo.redo()
                #expect(address() == new)
                try await waitForPages(["Other"], in: folder.id)
            }
        }
    }

    /// ⌘Z takes back only what the edit changed: a name, an icon or a count the folder was given since stays.
    @Test func undoingALiveFolderEditKeepsWhatChangedSince() async throws {
        let address = "https://example.com/menu/since"
        try await withLiveFolder(address) { controller, folder, _ in
            LiveFoldersTests.Server.gate = nil
            let library = Library.shared, undo = controller.sidebarUndo
            @MainActor func all<T: NSView>(_ kind: T.Type, in view: NSView) -> [T] { view.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + all(kind, in: $0) } }
            @MainActor func shown() -> String { library.folder(folder.id).map { "\($0.name) \($0.icon ?? "none") \($0.live?.limit ?? 0)" } ?? "gone" }
            controller.editLiveFolder(folder.id)
            var sheet = try #require(LiveFolderSheet.current)
            let count = try #require(all(DropdownButton.self, in: sheet).first { $0.options.first?.title == LiveFolderSheet.limitTitle(LiveFolder.limits[0]) })
            count.selectedIndex = try #require(LiveFolder.limits.firstIndex(of: 50))
            sheet.debugAnswer(true)
            #expect(shown() == "News none 50")
            library.renameFolder(folder.id, to: "Daily")
            library.setIcon("star", forFolder: folder.id)
            undo.undo()
            #expect(shown() == "Daily star 25")
            undo.redo()
            #expect(shown() == "Daily star 50")
            undo.undo()

            controller.editLiveFolder(folder.id)
            sheet = try #require(LiveFolderSheet.current)
            try #require(all(FilledField.self, in: sheet).first { $0.stringValue == "Daily" }).stringValue = "Weekly"
            sheet.debugAnswer(true)
            #expect(shown() == "Weekly star 25")
            library.updateLiveFolder(folder.id, name: "Weekly", namedByFeed: false, source: .feed(URL(string: address)!), limit: 10)
            undo.undo()
            #expect(shown() == "Daily star 10")
        }
    }

    /// ⌘Z before the feed has come: the library is exactly as it was, with the same pages.
    @Test func aLiveFolderChangeIsUndoneExactlyBeforeItsFetch() async throws {
        try await withLiveFolder("https://example.com/menu/exact") { controller, folder, _ in
            let undo = controller.sidebarUndo
            Library.shared.setLiveItems((1...3).map { LiveItem(key: "\($0)", url: URL(string: "https://example.com/menu/\($0)")!, title: "N\($0)", bookmarkID: UUID()) }, ofFolder: folder.id)
            let before = Library.shared.snapshot
            controller.editLiveFolder(folder.id)
            try saveLiveFolderSheet("https://example.com/menu/changed")
            let edited = Library.shared.snapshot
            #expect(pageTitles(folder.id).isEmpty)
            undo.undo()
            #expect(Library.shared.snapshot == before)
            undo.redo()
            #expect(Library.shared.snapshot == edited)
            undo.undo()
            controller.newLiveFolder()
            try saveLiveFolderSheet("https://example.com/menu/fresh")
            let added = Library.shared.snapshot
            undo.undo()
            #expect(Library.shared.snapshot == before)
            undo.redo()
            #expect(Library.shared.snapshot == added)
            undo.undo()
            #expect(Library.shared.snapshot == before)
        }
    }

    /// The open menu's first line follows the fetch: Updating…, then Updated Just Now, or Couldn’t Refresh, without
    /// closing, and the item the keys were on stays lit.
    @Test func anOpenLiveFoldersMenuFollowsItsFetch() async throws {
        try await withLiveFolder("https://example.com/menu/open") { controller, folder, gate in
            let rss = Data("<rss version=\"2.0\"><channel><title>T</title><item><title>N</title><link>https://example.com/menu/n</link><guid>n</guid></item></channel></rss>".utf8)
            LiveFoldersTests.Server.answer("https://example.com/menu/open", .init(body: rss))
            let row = try #require(controller.sidebar.list.folderRow(folder.id))
            LiveFolders.shared.refreshNow(folder.id)
            try await waitForFetch(folder.id, running: true)
            let panel = try #require(MenuPanel.show(menu: SidebarMenus.folderMenu(for: folder, controller: controller), from: row))
            defer { panel.close(animated: false) }
            #expect(panel.itemTitles.first == "Updating…")
            #expect(panel.debugIsEnabled("Mark All as Read") == false)
            panel.debugKey(125)
            let lit = try #require(panel.highlightedIndex.map { panel.itemTitles[$0] })
            gate.signal()
            try await waitForFetch(folder.id, running: false)
            #expect(MenuPanel.current === panel)
            #expect(panel.itemTitles.first == "Updated Just Now")
            #expect(panel.highlightedIndex.map { panel.itemTitles[$0] } == lit)
            // Its new page: Mark All as Read can be chosen now.
            #expect(panel.debugIsEnabled("Mark All as Read") == true)
            // A failure shows in place: why, and Try Again.
            LiveFoldersTests.Server.answer("https://example.com/menu/open", .init(status: 500))
            LiveFolders.shared.refreshNow(folder.id)
            try await waitForFetch(folder.id, running: true)
            #expect(panel.itemTitles.first == "Updating…")
            gate.signal()
            try await waitForFetch(folder.id, running: false)
            #expect(MenuPanel.current === panel)
            #expect(Array(panel.itemTitles.prefix(3)) == ["Updated Just Now", LiveProblem.status(500).message, "Try Again"])
            #expect(panel.highlightedIndex.map { panel.itemTitles[$0] } == lit)
        }
    }

    /// The row's chip turns only while its folder fetches, and nothing is left animating after; with Reduce Motion it
    /// shows the updating mark standing still.
    @Test(.animationsOn) func aLiveFoldersRowSpinsOnlyWhileItFetches() async throws {
        try await withLiveFolder("https://example.com/menu/spin") { controller, folder, gate in
            let row = try #require(controller.sidebar.list.folderRow(folder.id) as? FolderRowView)
            #expect(!row.isUpdating && !row.isChipSpinning)
            LiveFolders.shared.refreshNow(folder.id)
            try await waitForFetch(folder.id, running: true)
            #expect(row.isUpdating && row.isChipSpinning)
            gate.signal()
            try await waitForFetch(folder.id, running: false)
            #expect(!row.isUpdating && !row.isChipSpinning)
            func animating(_ layer: CALayer?) -> Bool {
                guard let layer else { return false }
                return !(layer.animationKeys() ?? []).isEmpty || (layer.sublayers ?? []).contains(where: animating)
            }
            #expect(!animating(row.layer))
            Tokens.Motion.debugReduceMotion = true
            defer { Tokens.Motion.debugReduceMotion = false }
            LiveFolders.shared.refreshNow(folder.id)
            try await waitForFetch(folder.id, running: true)
            #expect(row.isUpdating && !row.isChipSpinning)
            gate.signal()
            try await waitForFetch(folder.id, running: false)
            #expect(!row.isUpdating)
        }
    }

    /// The sheet's heading wears the folder's icon as its row does, and clicking it opens the folder's icon grid;
    /// what's picked there is kept on Save, and a new folder takes it when it's added.
    @Test func theLiveFolderSheetsIconIsTheFoldersAndChangesIt() throws {
        try inWindow(["A"]) { controller, _, space in
            let site = try #require(URL(string: "https://github.com/"))
            FaviconStore.shared.remember(NSImage(size: NSSize(width: 16, height: 16)), for: site)
            let mark = try #require(FaviconStore.shared.cachedIcon(for: site))
            let folder = try #require(Library.shared.addLiveFolder(named: "Mine", source: .gitHub(.issues, user: "octocat"), limit: 10,
                                                                   namedByFeed: false, in: space))
            controller.sidebar.list.reload(animated: false)
            let row = try #require(controller.sidebar.list.folderRow(folder.id) as? FolderRowView)
            controller.editLiveFolder(folder.id)
            let sheet = try #require(LiveFolderSheet.current)
            sheet.layoutSubtreeIfNeeded()
            #expect(sheet.header.pictureImage === mark)
            #expect(row.icon.image === mark)
            let button = try #require(sheet.header.pictureButton)
            #expect(button.toolTip == SidebarMenus.changeIconTitle)
            #expect(button.accessibilityPerformPress())
            let picker = try #require(IconPickerPanel.current)
            #expect(picker.isDescendant(of: sheet))
            picker.grid.pick("star")
            #expect(sheet.header.pictureImage !== mark)
            sheet.debugAnswer(true)
            #expect(Library.shared.folder(folder.id)?.icon == "star")
            // A new one: the feed mark until there's a source, then the picked icon once added.
            controller.newLiveFolder()
            let fresh = try #require(LiveFolderSheet.current)
            defer { fresh.close() }
            #expect(fresh.header.pictureImage != nil)
            #expect(try #require(fresh.header.pictureButton).accessibilityPerformPress())
            try #require(IconPickerPanel.current).grid.pick("flame")
            func fields(_ view: NSView) -> [FilledField] { view.subviews.flatMap { (($0 as? FilledField).map { [$0] } ?? []) + fields($0) } }
            let field = try #require(fields(fresh).first)
            field.stringValue = "example.com/menu/new.xml"
            fresh.revalidate()
            fresh.debugAnswer(true)
            let made = try #require(Library.shared.liveFolders.first { $0.live?.source.address?.absoluteString == "https://example.com/menu/new.xml" })
            #expect(made.icon == "flame")
        }
    }

    /// The live folder sheet: the source first, then what to show; dropdowns as wide as the fields; a note that says
    /// what the list shows and how often it checks; the name it will use when left empty; a username GitHub can't
    /// have keeps Save off.
    @Test func theLiveFolderSheetSaysWhatItShowsAndHowOften() throws {
        try inWindow(["A"]) { controller, _, space in
            let folder = try #require(Library.shared.addLiveFolder(named: "Mine", source: .gitHub(.repositoryIssues, user: "octocat"), limit: 10,
                                                                   namedByFeed: false, in: space))
            controller.editLiveFolder(folder.id)
            let sheet = try #require(LiveFolderSheet.current)
            defer { sheet.close() }
            sheet.layoutSubtreeIfNeeded()
            func all<T: NSView>(_ kind: T.Type, in view: NSView) -> [T] { view.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + all(kind, in: $0) } }
            func note() -> String? { all(NSTextField.self, in: sheet).map { $0.stringValue }.first { $0.contains("Checks every") } }
            #expect(note() == "Open issues in public repositories octocat owns, newest activity first. Checks every 30 minutes, or hourly in Low Power Mode.")
            let fields = all(FilledField.self, in: sheet)
            let user = try #require(fields.first { $0.stringValue == "octocat" })
            let name = try #require(fields.first { $0.stringValue == "Mine" })
            let dropdowns = all(DropdownButton.self, in: sheet).filter { !$0.isHidden }
            #expect(dropdowns.count == 2)
            // Username above List, every control the width of the fields.
            for dropdown in dropdowns {
                #expect(dropdown.frame.width == user.frame.width)
                #expect(dropdown.frame.minY > user.frame.minY)
            }
            name.stringValue = ""
            sheet.revalidate()
            #expect(name.placeholder == LiveFolderSheet.listTitle(.repositoryIssues))
            user.stringValue = "not a user!"
            sheet.revalidate()
            #expect(user.isInvalid)
            #expect(note()?.hasPrefix("Open issues in public repositories this user owns") == true)
            sheet.debugAnswer(true)
            #expect(Library.shared.folder(folder.id)?.live?.source == .gitHub(.repositoryIssues, user: "octocat"))
        }
    }

    /// Every item of a drawn menu, submenus' too, with whether it has a picture.
    private func drawn(_ menu: NSMenu) -> [(title: String, pictured: Bool)] {
        func walk(_ entries: [MenuPanel.Entry]) -> [(title: String, pictured: Bool)] {
            entries.flatMap { entry -> [(title: String, pictured: Bool)] in
                guard case .item(let item) = entry else { return [] }
                return [(item.title, item.symbol != nil || item.image != nil)] + walk(item.submenu ?? [])
            }
        }
        return walk(MenuPanel.entries(from: menu))
    }

    private func item(_ title: String, in menu: NSMenu) -> MenuPanel.Item? {
        MenuPanel.entries(from: menu).compactMap { entry -> MenuPanel.Item? in
            if case .item(let item) = entry, item.title == title { item } else { nil }
        }.first
    }

    /// The sidebar's right-click menus are Zigzag's own: the AppKit menu's items in order, each with its symbol.
    @Test func everySidebarMenuItemHasAPicture() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, space in
            let manager = controller.tabManager
            manager.bookmarkTab(tabs[2], in: space)
            let pin = try #require(tabs[2].bookmarkID.flatMap { Library.shared.bookmark($0) })
            let folder = try #require(Library.shared.addFolder(named: "Shelf", with: [pin.id], in: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/menu/favorite")!, title: "Favorite", in: manager.profile.id)
            let menus: [NSMenu] = [
                SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller),
                SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller),
                SidebarMenus.itemMenu(for: .pinned((pin).id), controller: controller),
                SidebarMenus.folderMenu(for: folder, controller: controller),
                SidebarMenus.itemMenu(for: .pinned((favorite).id), controller: controller),
                SidebarMenus.spaceMenu(for: space, controller: controller),
                SidebarMenus.markedMenu(for: [.tab(tabs[0].id), .tab(tabs[1].id)], controller: controller),
            ]
            for menu in menus {
                let items = drawn(menu)
                #expect(!items.isEmpty)
                for item in items { #expect(item.pictured, "\(item.title)") }
                let top = MenuPanel.entries(from: menu).compactMap { entry -> String? in if case .item(let item) = entry { item.title } else { nil } }
                #expect(top == menu.items.filter { !$0.isSeparatorItem && !$0.isSectionHeader }.map(\.title))
            }
            #expect(item("Delete Space", in: SidebarMenus.spaceMenu(for: space, controller: controller))?.isDestructive == true)
        }
    }

    /// Every tab's drawn menu shows the menu bar's keys, as they are now.
    @Test func theDrawnMenuShowsTheMenuBarsKeys() throws {
        try inWindow(["A", "B"]) { controller, tabs, _ in
            let close = item("Close Tab", in: SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller))
            #expect(close?.shortcut == Shortcuts.keys(for: #selector(BrowserWindowController.closeTab(_:))))
            #expect(close?.shortcut.isEmpty == false)
            #expect(item("Close Tab", in: SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller))?.shortcut == close?.shortcut)
        }
    }

    /// Every drawn sidebar menu shows the menu bar's keys on an item for the same action: a tab's, a pinned page's
    /// (loaded or not), a favorite's, a space's, picked rows' and the +'s.
    @Test func everySidebarMenuShowsTheMenuBarsKeysForTheSameAction() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, space in
            typealias C = BrowserWindowController
            let manager = controller.tabManager
            manager.bookmarkTab(tabs[2], in: space)
            let pin = try #require(tabs[2].bookmarkID.flatMap { Library.shared.bookmark($0) })
            let resting = Library.shared.addBookmark(url: URL(string: "https://example.com/menu/resting")!, title: "Resting", to: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/menu/favorite")!, title: "Favorite", in: manager.profile.id)
            let actions: [String: Selector] = [
                "Reload Page": #selector(C.reloadPage(_:)), "Duplicate Tab": #selector(C.duplicateTab(_:)), "Suspend Page": #selector(C.suspendPage(_:)),
                "Mute Tab": #selector(C.toggleMute(_:)), "Unmute Tab": #selector(C.toggleMute(_:)), "Copy Link": #selector(C.copyPageURL(_:)),
                "Pin Tab": #selector(C.toggleBookmark(_:)), "Unpin Tab": #selector(C.toggleBookmark(_:)), "Move to Tabs": #selector(C.toggleBookmark(_:)),
                "Add to Favorites": #selector(C.addToFavorites(_:)), "Close Tab": #selector(C.closeTab(_:)), "Close Tabs Below": #selector(C.closeTabsBelow(_:)),
                "Close Other Tabs": #selector(C.closeOtherTabs(_:)), "Edit Space…": #selector(C.renameSpace(_:)), "New Space": #selector(C.newSpace(_:)),
                "New Tab": #selector(C.newTab(_:)),
            ]
            var menus: [[MenuPanel.Entry]] = [
                SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller), SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller),
                SidebarMenus.itemMenu(for: .pinned((pin).id), controller: controller), SidebarMenus.itemMenu(for: .pinned((favorite).id), controller: controller),
                SidebarMenus.spaceMenu(for: space, controller: controller),
                SidebarMenus.markedMenu(for: [.tab(tabs[0].id), .tab(tabs[1].id)], controller: controller),
            ].map(MenuPanel.entries(from:))
            if let resting { menus.append(MenuPanel.entries(from: SidebarMenus.itemMenu(for: .pinned((resting).id), controller: controller))) }
            menus += [SidebarMenus.addPanel(controller: controller), SidebarMenus.blankPanel(controller: controller)]
            @MainActor func items(_ entries: [MenuPanel.Entry]) -> [MenuPanel.Item] {
                entries.flatMap { entry -> [MenuPanel.Item] in
                    guard case .item(let item) = entry else { return [] }
                    return [item] + items(item.submenu ?? [])
                }
            }
            var checked = Set<String>()
            for item in menus.flatMap(items) {
                guard let action = actions[item.title] else { continue }
                #expect(item.shortcut == Shortcuts.keys(for: action), "\(item.title)")
                checked.insert(item.title)
            }
            #expect(checked.isSuperset(of: ["Copy Link", "Unpin Tab", "Move to Tabs", "Close Tab", "New Tab", "Edit Space…"]))
        }
    }

    /// A right-click on a tab's row opens the drawn menu and gives AppKit none.
    @Test func aRightClickOnARowOpensTheDrawnMenu() throws {
        try inWindow(["A", "B"]) { controller, tabs, _ in
            controller.sidebar.list.reload(animated: false)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.tabRow(tabs[1].id) as? InteractiveView)
            #expect(row.drawsMenu)
            let point = row.convert(NSPoint(x: 20, y: row.bounds.midY), to: nil)
            let click = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                        windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            #expect(row.menu(for: click) == nil)
            row.rightMouseDown(with: click)
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            #expect(menu.anchor === row)
            #expect(menu.itemTitles.first == "Reload Page")
            #expect(menu.itemTitles.last == "Delete Tab")
        }
    }

    // MARK: Holding Back or Forward (#509)

    /// A Back button in a window, listing three pages the way `showsHistory` does.
    private func heldBack(_ chosen: @escaping (String) -> Void) -> (NSWindow, IconButton) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let button = IconButton(symbol: "chevron.left", toolTip: "Back")
        button.frame = NSRect(x: 40, y: 500, width: 28, height: 28)
        window.contentView?.addSubview(button)
        BrowserWindowController.showsHistory(button, back: true) { nil }
        // Held still on the button, whatever this Mac's own mouse is doing.
        let held = window.convertPoint(toScreen: NSPoint(x: button.frame.midX, y: button.frame.midY))
        button.heldPointer = { (held, true) }
        button.onRightClick = { _ in
            let menu = NSMenu()
            for title in ["One", "Two", "Three"] { menu.addItem(SidebarMenus.Item(title) { chosen(title) }) }
            return menu
        }
        return (window, button)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func middle(of view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func holdingBackOpensItsListUnderItAfterTheDelay() async throws {
        var chosen: [String] = []
        let (window, button) = heldBack { chosen.append($0) }
        button.mouseDown(with: mouse(.leftMouseDown, at: middle(of: button), in: window))
        #expect(MenuPanel.current == nil)
        // Held past the delay; a busy Mac can show it later.
        try await Task.sleep(for: .seconds(InteractiveView.holdMenuDelay))
        try #require(await until { MenuPanel.current != nil })
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        #expect(menu.anchor === button)
        #expect(menu.itemTitles == ["One", "Two", "Three"])
        // Under the button.
        #expect(menu.convert(menu.bounds, to: nil).maxY <= button.convert(button.bounds, to: nil).minY)
        // Let go on the button: it stays open to click, and doesn't go back a step.
        var clicked = false
        button.onClick = { _ in clicked = true }
        button.mouseUp(with: mouse(.leftMouseUp, at: middle(of: button), in: window))
        #expect(MenuPanel.current === menu)
        #expect(!clicked && chosen.isEmpty)
    }

    @Test func aQuickClickOnBackGoesOneStepWithNoList() {
        let (window, button) = heldBack { _ in }
        var clicks = 0
        button.onClick = { _ in clicks += 1 }
        button.mouseDown(with: mouse(.leftMouseDown, at: middle(of: button), in: window))
        button.mouseUp(with: mouse(.leftMouseUp, at: middle(of: button), in: window))
        #expect(clicks == 1)
        // The hold that never came stays away.
        button.holdElapsed()
        #expect(MenuPanel.current == nil)
    }

    @Test func pressDragAndReleaseOnAPageGoesThere() throws {
        var chosen: [String] = []
        var clicks = 0
        let (window, button) = heldBack { chosen.append($0) }
        button.onClick = { _ in clicks += 1 }
        button.mouseDown(with: mouse(.leftMouseDown, at: middle(of: button), in: window))
        button.holdElapsed()
        let menu = try #require(MenuPanel.current)
        button.mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(1), in: window))
        #expect(menu.highlightedIndex == 1)
        button.mouseUp(with: mouse(.leftMouseUp, at: menu.debugItemPoint(1), in: window))
        #expect(chosen == ["Two"])
        #expect(clicks == 0)
        #expect(MenuPanel.current == nil)
    }

    @Test func aDisabledBackOpensNothing() {
        let (window, button) = heldBack { _ in }
        button.isEnabled = false
        button.mouseDown(with: mouse(.leftMouseDown, at: middle(of: button), in: window))
        button.holdElapsed()
        #expect(MenuPanel.current == nil)
        // With no pages that way there's no list either.
        BrowserWindowController.showsHistory(button, back: false) { nil }
        button.isEnabled = true
        button.mouseDown(with: mouse(.leftMouseDown, at: middle(of: button), in: window))
        button.holdElapsed()
        #expect(MenuPanel.current == nil)
        button.mouseUp(with: mouse(.leftMouseUp, at: middle(of: button), in: window))
    }

    @Test func aFingerHeldOnBackOpensTheSameList() throws {
        var chosen: [String] = []
        let (_, button) = heldBack { chosen.append($0) }
        let hold = try #require(button.beginTouchHold(at: middle(of: button)))
        hold.showMenu()
        let menu = try #require(MenuPanel.current)
        #expect(menu.anchor === button && menu.itemTitles == ["One", "Two", "Three"])
        hold.moved(to: menu.debugItemPoint(2))
        hold.lifted(at: menu.debugItemPoint(2))
        #expect(chosen == ["Three"])
    }

    @Test func everyBackAndForwardInAWindowListsItsPages() {
        inWindow(["A"]) { controller, _, _ in
            for button in [controller.sidebar.backButton, controller.sidebar.forwardButton] {
                #expect(button.drawsMenu && button.holdOpensMenu && button.offersMenu)
            }
            for card in controller.root.paneCards {
                #expect(card.header.back.holdOpensMenu && card.header.forward.holdOpensMenu)
            }
        }
    }
}

/// Back held with the mouse through the window's own event path, onto a real page's history (#509).
@MainActor
struct BackHoldEventTests {
    private func pages(_ names: [String], _ body: ([URL]) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hold-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = try names.map { name in
            let url = folder.appendingPathComponent("\(name).html")
            try "<title>\(name)</title><p>\(name)".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        try await body(urls)
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// A window whose tab went through `urls`, on the last.
    private func inWindow(_ urls: [URL], _ body: (BrowserWindowController, Tab) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: urls[0], title: "0", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        // Off screen, out of the pointer's way, and in front of this process's other windows only.
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        if let top = NSApp.orderedWindows.first(where: { $0 !== window }) {
            window.order(.above, relativeTo: top.windowNumber)
        } else {
            window.orderBack(nil)
        }
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        #expect(MenuPanel.current == nil, "a menu left open by an earlier test")
        for url in urls {
            if url != urls[0] { tab.load(url) }
            #expect(await until { tab.webView?.url == url && tab.webView?.isLoading == false })
        }
        window.layoutIfNeeded()
        try await body(controller, tab)
    }

    /// The pointer and left button the control reads, moved by the events sent.
    private final class Pointer {
        var location = NSPoint.zero
        var leftDown = false
    }

    /// Straight to the window, as AppKit hands it a click; `delivered` false drops the drags and release, as the window server can.
    private func send(_ type: NSEvent.EventType, at point: NSPoint, to window: NSWindow, pointer: Pointer, delivered: Bool = true) {
        pointer.location = window.convertPoint(toScreen: point)
        pointer.leftDown = type != .leftMouseUp
        guard delivered || type == .leftMouseDown,
              let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        else { return }
        if type == .leftMouseDown, let frame = window.contentView?.superview {
            let hit = frame.hitTest(frame.convert(point, from: nil))
            #expect(hit is InteractiveView, "the press lands on \(hit.map { "\(Swift.type(of: $0))" } ?? "nothing")")
        }
        window.sendEvent(event)
    }

    private func middle(of view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    /// Down on Back, held past the delay, dragged onto the second page in the list and let go there.
    private func pressDragRelease(_ button: InteractiveView, in window: NSWindow, delivered: Bool = true) async throws {
        let pointer = Pointer()
        button.heldPointer = { (pointer.location, pointer.leftDown) }
        let start = middle(of: button)
        send(.leftMouseDown, at: start, to: window, pointer: pointer)
        // Held past the delay; a busy Mac can show it later.
        try await Task.sleep(for: .seconds(InteractiveView.holdMenuDelay))
        try #require(await until { MenuPanel.current != nil })
        let menu = try #require(MenuPanel.current)
        #expect(menu.anchor === button)
        #expect(menu.itemTitles == ["two", "one"])
        send(.leftMouseDragged, at: NSPoint(x: start.x + 2, y: start.y - 6), to: window, pointer: pointer, delivered: delivered)
        send(.leftMouseDragged, at: menu.debugItemPoint(1), to: window, pointer: pointer, delivered: delivered)
        // The row under the pointer lights as it does under a finger.
        #expect(await until { menu.highlightedIndex == 1 })
        send(.leftMouseUp, at: menu.debugItemPoint(1), to: window, pointer: pointer, delivered: delivered)
    }

    @Test func pressDragAndReleaseOnTheSidebarsBackGoesThere() async throws {
        try await pages(["one", "two", "three"]) { urls in
            try await inWindow(urls) { controller, tab in
                let window = try #require(controller.window)
                let button = controller.sidebar.backButton
                #expect(button.isEnabled)
                try await pressDragRelease(button, in: window)
                #expect(await until { tab.webView?.url == urls[0] && tab.webView?.isLoading == false })
                #expect(MenuPanel.current == nil)
            }
        }
    }

    @Test func aPagesLongTitleInTheListShowsWholeUnderThePointer() async throws {
        let long = String(repeating: "long-title-", count: 12)
        try await pages([long, "two"]) { urls in
            try await inWindow(urls) { controller, tab in
                #expect(await until { tab.webView?.backForwardList.backItem?.title == long })
                #expect(controller.sidebar.backButton.showContextMenu())
                let menu = try #require(MenuPanel.current)
                defer { menu.close(animated: false) }
                #expect(menu.itemTitles == [long])
                #expect(menu.frame.width < Tokens.Metric.menuTitleWidth + 100)
                #expect((menu.accessibilityChildren()?.first as? NSView)?.toolTip == long)
            }
        }
    }

    /// Back and Forward sit in the title bar's band: a press held and slid from them never moves the window.
    @Test func backAndForwardAreNotWindowDragArea() async throws {
        try await pages(["one", "two"]) { urls in
            try await inWindow(urls) { controller, _ in
                let window = try #require(controller.window)
                window.orderFrontRegardless()
                window.setFrameOrigin(NSPoint(x: -6000, y: 200))
                window.displayIfNeeded()
                @MainActor func moves(_ point: NSPoint) -> Bool? {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
                    return DebugBridge.windowServerMoves(window, at: point)
                }
                let back = middle(of: controller.sidebar.backButton)
                // AppKit's own region, unpublished: where it can't be read, nothing to check.
                guard let backMoves = moves(back) else { return }
                #expect(backMoves == false)
                #expect(moves(middle(of: controller.sidebar.forwardButton)) == false)
            }
        }
    }

    /// The window server counts the sidebar's top row as window drag area, so the drag may never arrive.
    @Test func pressDragAndReleaseGoesThereWhenTheDragNeverArrives() async throws {
        try await pages(["one", "two", "three"]) { urls in
            try await inWindow(urls) { controller, tab in
                let window = try #require(controller.window)
                try await pressDragRelease(controller.sidebar.backButton, in: window, delivered: false)
                #expect(await until { tab.webView?.url == urls[0] && tab.webView?.isLoading == false })
                #expect(MenuPanel.current == nil)
            }
        }
    }

    @Test func holdAndReleaseOnBackLeavesTheListOpen() async throws {
        try await pages(["one", "two", "three"]) { urls in
            try await inWindow(urls) { controller, tab in
                let window = try #require(controller.window)
                let button = controller.sidebar.backButton
                let pointer = Pointer()
                button.heldPointer = { (pointer.location, pointer.leftDown) }
                let point = middle(of: button)
                send(.leftMouseDown, at: point, to: window, pointer: pointer)
                try await Task.sleep(for: .seconds(InteractiveView.holdMenuDelay))
                try #require(await until { MenuPanel.current != nil })
                let menu = try #require(MenuPanel.current)
                defer { menu.close(animated: false) }
                send(.leftMouseUp, at: point, to: window, pointer: pointer)
                try await Task.sleep(for: .milliseconds(200))
                #expect(MenuPanel.current === menu)
                #expect(tab.webView?.url == urls[2])
            }
        }
    }

    @Test func pressDragAndReleaseOnTheTopBarsBackGoesThere() async throws {
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        try await pages(["one", "two", "three"]) { urls in
            try await inWindow(urls) { controller, tab in
                controller.placeAddress()
                controller.window?.layoutIfNeeded()
                let window = try #require(controller.window)
                let button = controller.sidebar.backButton
                #expect(button.isDescendant(of: controller.root.topBar))
                try await pressDragRelease(button, in: window, delivered: false)
                #expect(await until { tab.webView?.url == urls[0] && tab.webView?.isLoading == false })
                #expect(MenuPanel.current == nil)
            }
        }
    }

    /// A right-press on Back in the title bar's strip opens its list at once; slide onto a page and let go.
    @Test func aRightPressOnTheSidebarsBackSlidesToAPage() async throws {
        try await pages(["one", "two", "three"]) { urls in
            try await inWindow(urls) { controller, tab in
                let window = try #require(controller.window)
                func right(_ type: NSEvent.EventType, at point: NSPoint) {
                    window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                }
                right(.rightMouseDown, at: middle(of: controller.sidebar.backButton))
                let menu = try #require(MenuPanel.current)
                defer { menu.close(animated: false) }
                #expect(menu.itemTitles == ["two", "one"])
                right(.rightMouseDragged, at: menu.debugItemPoint(0))
                right(.rightMouseDragged, at: menu.debugItemPoint(1))
                #expect(menu.highlightedIndex == 1)
                try await Task.sleep(for: .milliseconds(250))
                right(.rightMouseUp, at: menu.debugItemPoint(1))
                #expect(await until { tab.webView?.url == urls[0] && tab.webView?.isLoading == false })
                #expect(MenuPanel.current == nil)
            }
        }
    }

    @Test func aPlainClickOnTheSidebarsBackGoesOneStep() async throws {
        try await pages(["one", "two", "three"]) { urls in
            try await inWindow(urls) { controller, tab in
                let window = try #require(controller.window)
                let pointer = Pointer()
                let point = middle(of: controller.sidebar.backButton)
                send(.leftMouseDown, at: point, to: window, pointer: pointer)
                send(.leftMouseUp, at: point, to: window, pointer: pointer)
                #expect(await until { tab.webView?.url == urls[1] && tab.webView?.isLoading == false })
                #expect(MenuPanel.current == nil)
            }
        }
    }
}

/// A press held into a drawn menu, slid onto an item and let go, as in every Mac menu: a right-press (a two-finger
/// click held on the trackpad), a Control-press, or a press on a menu button.
@MainActor
struct MenuPressTests {
    private final class Log {
        var chosen: [String] = []
        var clicks = 0
    }

    private func window() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        return window
    }

    /// A window with a row whose right-click opens One, Two, a line, Off (dimmed) and More, with Inner in it.
    private func host(_ log: Log) -> (NSWindow, InteractiveView) {
        let window = window()
        let row = InteractiveView(frame: NSRect(x: 100, y: 300, width: 200, height: 30))
        row.drawsMenu = true
        row.onClick = { _ in log.clicks += 1 }
        row.onRightClick = { _ in
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(SidebarMenus.Item("One") { log.chosen.append("One") })
            menu.addItem(SidebarMenus.Item("Two") { log.chosen.append("Two") })
            menu.addItem(.separator())
            menu.addItem(SidebarMenus.Item("Off", enabled: false) { log.chosen.append("Off") })
            let more = SidebarMenus.Item("More") {}
            let inner = NSMenu()
            inner.addItem(SidebarMenus.Item("Inner") { log.chosen.append("Inner") })
            more.submenu = inner
            menu.addItem(more)
            return menu
        }
        window.contentView?.addSubview(row)
        return (window, row)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func middle(of view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    private func until(_ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(10)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Long enough held that letting go is a choice, not a click.
    private func hold() async throws { try await Task.sleep(for: .milliseconds(250)) }

    @Test func aRightPressSlidOntoAnItemAndLetGoChoosesIt() async throws {
        let log = Log()
        let (window, row) = host(log)
        let start = middle(of: row)
        row.rightMouseDown(with: mouse(.rightMouseDown, at: start, in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        #expect(menu.anchor === row)
        row.rightMouseDragged(with: mouse(.rightMouseDragged, at: NSPoint(x: start.x + 3, y: start.y - 8), in: window))
        row.rightMouseDragged(with: mouse(.rightMouseDragged, at: menu.debugItemPoint(1), in: window))
        // The item under the pointer lights while the press is down.
        #expect(menu.highlightedIndex == 1)
        try await hold()
        row.rightMouseUp(with: mouse(.rightMouseUp, at: menu.debugItemPoint(1), in: window))
        #expect(log.chosen == ["Two"])
        #expect(log.clicks == 0)
        #expect(MenuPanel.current == nil)
    }

    @Test func aRightClickInPlaceLeavesTheMenuOpenToClick() async throws {
        let log = Log()
        let (window, row) = host(log)
        let start = middle(of: row)
        row.rightMouseDown(with: mouse(.rightMouseDown, at: start, in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        try await hold()
        row.rightMouseUp(with: mouse(.rightMouseUp, at: start, in: window))
        #expect(MenuPanel.current === menu)
        #expect(log.chosen.isEmpty && log.clicks == 0)
    }

    @Test func aQuickWobblyClickLeavesTheMenuOpen() throws {
        let log = Log()
        let (window, row) = host(log)
        let start = middle(of: row)
        row.rightMouseDown(with: mouse(.rightMouseDown, at: start, in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        // Up at once, a few points down onto the first item: a click, not a choice.
        row.rightMouseDragged(with: mouse(.rightMouseDragged, at: menu.debugItemPoint(0), in: window))
        row.rightMouseUp(with: mouse(.rightMouseUp, at: menu.debugItemPoint(0), in: window))
        #expect(MenuPanel.current === menu)
        #expect(log.chosen.isEmpty)
    }

    @Test func lettingGoOnALineOrADimmedItemLeavesItOpenAndOutsideClosesIt() async throws {
        for target in ["line", "dimmed", "outside"] {
            let log = Log()
            let (window, row) = host(log)
            row.rightMouseDown(with: mouse(.rightMouseDown, at: middle(of: row), in: window))
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            let frame = menu.convert(menu.bounds, to: nil)
            let two = menu.debugItemPoint(1), off = menu.debugItemPoint(2)
            let point = switch target {
            case "line": NSPoint(x: two.x, y: (two.y + off.y) / 2)
            case "dimmed": off
            default: NSPoint(x: frame.maxX + 60, y: frame.midY)
            }
            row.rightMouseDragged(with: mouse(.rightMouseDragged, at: menu.debugItemPoint(0), in: window))
            row.rightMouseDragged(with: mouse(.rightMouseDragged, at: point, in: window))
            try await hold()
            row.rightMouseUp(with: mouse(.rightMouseUp, at: point, in: window))
            #expect(log.chosen.isEmpty, "\(target)")
            if target == "outside" {
                #expect(MenuPanel.current == nil, "\(target)")
            } else {
                #expect(MenuPanel.current === menu, "\(target)")
            }
        }
    }

    @Test func slidingOntoASubmenuOpensItAndLettingGoInItChooses() async throws {
        let log = Log()
        let (window, row) = host(log)
        row.rightMouseDown(with: mouse(.rightMouseDown, at: middle(of: row), in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        row.rightMouseDragged(with: mouse(.rightMouseDragged, at: menu.debugItemPoint(0), in: window))
        row.rightMouseDragged(with: mouse(.rightMouseDragged, at: menu.debugItemPoint(3), in: window))
        #expect(menu.highlightedIndex == 3)
        try await Task.sleep(for: .milliseconds(400))
        let sub = try #require(menu.openSubmenu)
        #expect(sub.itemTitles == ["Inner"])
        row.rightMouseDragged(with: mouse(.rightMouseDragged, at: sub.debugItemPoint(0), in: window))
        #expect(sub.highlightedIndex == 0)
        #expect(menu.highlightedIndex == 3)
        row.rightMouseUp(with: mouse(.rightMouseUp, at: sub.debugItemPoint(0), in: window))
        #expect(log.chosen == ["Inner"])
        #expect(MenuPanel.current == nil)
    }

    /// The menu of `host`, opened by a right-click and left open, and its rows.
    private func opened(_ log: Log) throws -> (NSWindow, MenuPanel, [InteractiveView]) {
        let (window, row) = host(log)
        let start = middle(of: row)
        row.rightMouseDown(with: mouse(.rightMouseDown, at: start, in: window))
        row.rightMouseUp(with: mouse(.rightMouseUp, at: start, in: window))
        let menu = try #require(MenuPanel.current)
        return (window, menu, (menu.accessibilityChildren() ?? []).compactMap { $0 as? InteractiveView })
    }

    @Test func anItemPressedAndSlidToAnotherRunsThatOne() async throws {
        // Off the pressed item and back onto it is still that item, once.
        for (path, runs) in [([1], "Two"), ([1, 0], "One")] {
            let log = Log()
            let (window, menu, rows) = try opened(log)
            defer { menu.close(animated: false) }
            rows[0].mouseDown(with: mouse(.leftMouseDown, at: menu.debugItemPoint(0), in: window))
            #expect(rows[0].isPressed)
            for index in path {
                rows[0].mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(index), in: window))
                #expect(menu.highlightedIndex == index)
                #expect(!rows[0].isPressed)
            }
            let end = try #require(path.last)
            rows[0].mouseUp(with: mouse(.leftMouseUp, at: menu.debugItemPoint(end), in: window))
            #expect(log.chosen == [runs])
            #expect(log.clicks == 0)
            #expect(MenuPanel.current == nil)
        }
        // Onto an item with a submenu, then into it.
        let log = Log()
        let (window, menu, rows) = try opened(log)
        defer { menu.close(animated: false) }
        rows[0].mouseDown(with: mouse(.leftMouseDown, at: menu.debugItemPoint(0), in: window))
        rows[0].mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(3), in: window))
        try #require(await until { menu.openSubmenu != nil })
        let sub = try #require(menu.openSubmenu)
        rows[0].mouseDragged(with: mouse(.leftMouseDragged, at: sub.debugItemPoint(0), in: window))
        rows[0].mouseUp(with: mouse(.leftMouseUp, at: sub.debugItemPoint(0), in: window))
        #expect(log.chosen == ["Inner"])
        #expect(MenuPanel.current == nil)
    }

    @Test func slidOffEveryItemNothingRunsAndTheMenuStays() throws {
        let log = Log()
        let (window, menu, rows) = try opened(log)
        defer { menu.close(animated: false) }
        let frame = menu.convert(menu.bounds, to: nil)
        for point in [menu.debugItemPoint(2), NSPoint(x: frame.maxX + 60, y: frame.midY)] {
            rows[0].mouseDown(with: mouse(.leftMouseDown, at: menu.debugItemPoint(0), in: window))
            rows[0].mouseDragged(with: mouse(.leftMouseDragged, at: point, in: window))
            #expect(menu.highlightedIndex == nil)
            rows[0].mouseUp(with: mouse(.leftMouseUp, at: point, in: window))
            #expect(MenuPanel.current === menu)
            #expect(!menu.debugFollowsPress)
        }
        #expect(log.chosen.isEmpty)
        // A plain click still runs its item.
        rows[1].mouseDown(with: mouse(.leftMouseDown, at: menu.debugItemPoint(1), in: window))
        rows[1].mouseUp(with: mouse(.leftMouseUp, at: menu.debugItemPoint(1), in: window))
        #expect(log.chosen == ["Two"])

        // Past the edge of a menu that scrolls, the items out of sight there aren't under the pointer.
        let many: [MenuPanel.Entry] = (1...60).map { .item(MenuPanel.Item(title: "Item \($0)") { log.chosen.append("long") }) }
        let content = try #require(window.contentView)
        let long = try #require(MenuPanel.show(many, from: content, placement: .at(NSPoint(x: 100, y: 400))))
        defer { long.close(animated: false) }
        let row = try #require(long.accessibilityChildren()?.first as? InteractiveView)
        let below = NSPoint(x: long.debugItemPoint(0).x, y: 2)
        row.mouseDown(with: mouse(.leftMouseDown, at: long.debugItemPoint(0), in: window))
        row.mouseDragged(with: mouse(.leftMouseDragged, at: below, in: window))
        #expect(long.highlightedIndex == nil)
        row.mouseUp(with: mouse(.leftMouseUp, at: below, in: window))
        #expect(log.chosen == ["Two"])
        #expect(MenuPanel.current === long)
    }

    /// AppKit stops sending a press's drags and release once its view leaves the window.
    @Test func slidOutOfASubmenuThatClosesStillChooses() async throws {
        let saved = MenuPanel.pressPointer
        defer { MenuPanel.pressPointer = saved }
        let log = Log()
        let (window, menu, _) = try opened(log)
        defer { menu.close(animated: false) }
        menu.debugOpenSubmenu("More")
        let sub = try #require(menu.openSubmenu)
        let inner = try #require(sub.accessibilityChildren()?.first as? InteractiveView)
        let one = menu.debugItemPoint(0)
        var pointer = (location: window.convertPoint(toScreen: one), buttons: 1)
        MenuPanel.pressPointer = { pointer }
        inner.mouseDown(with: mouse(.leftMouseDown, at: sub.debugItemPoint(0), in: window))
        inner.mouseDragged(with: mouse(.leftMouseDragged, at: one, in: window))
        #expect(menu.highlightedIndex == 0)
        try #require(await until { menu.openSubmenu == nil })
        pointer.buttons = 0
        try #require(await until { MenuPanel.current == nil })
        #expect(log.chosen == ["One"])
    }

    @Test func aControlPressSlidOntoAnItemChoosesItWithoutAClick() async throws {
        let log = Log()
        let (window, row) = host(log)
        row.mouseDown(with: mouse(.leftMouseDown, at: middle(of: row), in: window, flags: .control))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        row.mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(0), in: window, flags: .control))
        #expect(menu.highlightedIndex == 0)
        try await hold()
        row.mouseUp(with: mouse(.leftMouseUp, at: menu.debugItemPoint(0), in: window, flags: .control))
        #expect(log.chosen == ["One"])
        #expect(log.clicks == 0)
    }

    /// The window server can keep a press's drags and release: the menu reads the pointer and the button instead.
    @Test func aPressWhoseDragsNeverArriveStillChooses() async throws {
        let saved = MenuPanel.pressPointer
        defer { MenuPanel.pressPointer = saved }
        let log = Log()
        let (window, row) = host(log)
        let start = middle(of: row)
        var pointer = (location: window.convertPoint(toScreen: start), buttons: 2)
        MenuPanel.pressPointer = { pointer }
        row.rightMouseDown(with: mouse(.rightMouseDown, at: start, in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        #expect(menu.debugFollowsPress)
        pointer.location = window.convertPoint(toScreen: menu.debugItemPoint(1))
        try await hold()
        #expect(menu.highlightedIndex == 1)
        pointer.buttons = 0
        try await Task.sleep(for: .milliseconds(150))
        #expect(log.chosen == ["Two"])
        #expect(MenuPanel.current == nil)
        // The release that comes late goes nowhere.
        row.rightMouseUp(with: mouse(.rightMouseUp, at: menu.debugItemPoint(1), in: window))
        #expect(log.chosen == ["Two"] && log.clicks == 0)
    }

    /// A finger's hold has its own slide and lift (`TouchHold`); a press of the mouse doesn't take its menu.
    @Test func aMenuAFingerOpensDoesntFollowAPress() throws {
        let log = Log()
        let (_, row) = host(log)
        let hold = try #require(row.beginTouchHold(at: middle(of: row)))
        hold.showMenu()
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        #expect(!menu.debugFollowsPress)
    }

    @Test func aDropdownPressedSlidAndLetGoChoosesOnce() async throws {
        let window = window()
        let dropdown = DropdownButton()
        dropdown.options = ["Red", "Green", "Blue"].map { DropdownButton.Option(title: $0) }
        dropdown.frame = NSRect(x: 200, y: 300, width: 160, height: Tokens.Page.controlHeight)
        window.contentView?.addSubview(dropdown)
        var picked: [Int] = []
        dropdown.onSelect = { picked.append($0) }
        dropdown.mouseDown(with: mouse(.leftMouseDown, at: middle(of: dropdown), in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        dropdown.mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(2), in: window))
        #expect(menu.highlightedIndex == 2)
        try await hold()
        dropdown.mouseUp(with: mouse(.leftMouseUp, at: menu.debugItemPoint(2), in: window))
        #expect(picked == [2])
        #expect(dropdown.selectedIndex == 2)
        #expect(MenuPanel.current == nil)
    }

    @Test func aMenuButtonPressedSlidAndLetGoChoosesOnce() async throws {
        let window = window()
        let button = IconButton(symbol: "ellipsis", toolTip: "More")
        button.frame = NSRect(x: 200, y: 300, width: 28, height: 28)
        window.contentView?.addSubview(button)
        var chosen: [String] = []
        var opened = 0
        button.clicksOnMouseDown = true
        button.onClick = { _ in
            opened += 1
            MenuPanel.show(["Copy", "Paste"].map { title in .item(MenuPanel.Item(title: title) { chosen.append(title) }) }, from: button)
        }
        button.mouseDown(with: mouse(.leftMouseDown, at: middle(of: button), in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        button.mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(1), in: window))
        #expect(menu.highlightedIndex == 1)
        try await hold()
        button.mouseUp(with: mouse(.leftMouseUp, at: menu.debugItemPoint(1), in: window))
        #expect(chosen == ["Paste"])
        #expect(opened == 1)
        #expect(MenuPanel.current == nil)
        #expect(!button.isPressed)
    }

    @Test func aShakyClickOnAMenuButtonLeavesItsMenuOpen() async throws {
        let window = window()
        let button = IconButton(symbol: "ellipsis", toolTip: "More")
        button.frame = NSRect(x: 200, y: 300, width: 28, height: 28)
        var chosen: [String] = []
        button.clicksOnMouseDown = true
        button.onClick = { [weak button] _ in
            guard let button else { return }
            MenuPanel.show([.item(MenuPanel.Item(title: "Copy") { chosen.append("Copy") })], from: button)
        }
        // A dropdown's menu opens right over it.
        let dropdown = DropdownButton()
        dropdown.options = ["Red", "Green", "Blue"].map { DropdownButton.Option(title: $0) }
        dropdown.selectedIndex = 1
        dropdown.frame = NSRect(x: 400, y: 300, width: 160, height: Tokens.Page.controlHeight)
        dropdown.onSelect = { chosen.append("\($0)") }
        for control in [button, dropdown] as [InteractiveView] {
            window.contentView?.addSubview(control)
            let start = middle(of: control), near = NSPoint(x: start.x + 8, y: start.y - 5)
            control.mouseDown(with: mouse(.leftMouseDown, at: start, in: window))
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            control.mouseDragged(with: mouse(.leftMouseDragged, at: near, in: window))
            try await hold()
            control.mouseUp(with: mouse(.leftMouseUp, at: near, in: window))
            #expect(MenuPanel.current === menu)
            #expect(!menu.debugFollowsPress)
        }
        #expect(chosen.isEmpty)
        // Off the button and let go beside the menu: it closes, as before.
        let start = middle(of: button)
        button.mouseDown(with: mouse(.leftMouseDown, at: start, in: window))
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        button.mouseDragged(with: mouse(.leftMouseDragged, at: NSPoint(x: start.x - 60, y: start.y), in: window))
        try await hold()
        button.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: start.x - 60, y: start.y), in: window))
        #expect(MenuPanel.current == nil)
        #expect(chosen.isEmpty)
    }

    /// A window over a fresh manager with one blank tab; the library is restored after.
    private func inWindow(_ body: (BrowserWindowController, NSWindow) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        // Off screen, out of the pointer's way, and in front of this process's other windows only.
        if let top = NSApp.orderedWindows.first(where: { $0 !== window }) {
            window.order(.above, relativeTo: top.windowNumber)
        } else {
            window.orderBack(nil)
        }
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        window.layoutIfNeeded()
        try await body(controller, window)
    }

    private func enabledItem(after index: Int, in menu: MenuPanel) -> Int? {
        menu.itemTitles.indices.first { $0 > index && menu.debugIsEnabled(menu.itemTitles[$0]) == true }
    }

    /// The sidebar's +, a pane's …, the address bar's translate button and the rest open their menu as the press goes
    /// down. The camera and microphone buttons are plain toggles rather than menus, so they are not in this list.
    @Test func menuButtonsOpenOnThePress() async throws {
        try await inWindow { controller, _ in
            let sidebar = controller.sidebar
            for button in [sidebar.newSpaceButton, sidebar.address.translateButton] {
                #expect(button.clicksOnMouseDown)
            }
            for card in controller.root.paneCards { #expect(card.header.more.clicksOnMouseDown) }
        }
    }

    @Test func aRightPressOnTheSidebarsEmptySpaceSlidesThroughItsMenu() async throws {
        try await inWindow { controller, window in
            let sidebar = controller.sidebar
            let point = sidebar.convert(NSPoint(x: sidebar.bounds.midX, y: sidebar.bounds.maxY - 80), to: nil)
            sidebar.rightMouseDown(with: mouse(.rightMouseDown, at: point, in: window))
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            #expect(menu.anchor === sidebar)
            let index = try #require(enabledItem(after: 0, in: menu))
            sidebar.rightMouseDragged(with: mouse(.rightMouseDragged, at: menu.debugItemPoint(index), in: window))
            #expect(menu.highlightedIndex == index)
            let frame = menu.convert(menu.bounds, to: nil)
            try await hold()
            sidebar.rightMouseUp(with: mouse(.rightMouseUp, at: NSPoint(x: frame.maxX + 200, y: frame.midY), in: window))
            #expect(MenuPanel.current == nil)
        }
    }

    /// A Control-press there does the same with the left button.
    @Test func aControlPressOnTheSidebarsEmptySpaceSlidesThroughItsMenu() async throws {
        try await inWindow { controller, window in
            let sidebar = controller.sidebar
            let point = sidebar.convert(NSPoint(x: sidebar.bounds.midX, y: sidebar.bounds.maxY - 80), to: nil)
            sidebar.mouseDown(with: mouse(.leftMouseDown, at: point, in: window, flags: .control))
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            #expect(menu.anchor === sidebar)
            let index = try #require(enabledItem(after: 0, in: menu))
            sidebar.mouseDragged(with: mouse(.leftMouseDragged, at: menu.debugItemPoint(index), in: window, flags: .control))
            #expect(menu.highlightedIndex == index)
            let frame = menu.convert(menu.bounds, to: nil)
            try await hold()
            sidebar.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: frame.maxX + 200, y: frame.midY), in: window, flags: .control))
            #expect(MenuPanel.current == nil)
        }
    }

    /// A tab row in a real window, through the window's own event path: the drags and the release reach the menu.
    @Test func aTabRowsMenuFollowsAPressThroughTheWindow() async throws {
        try await inWindow { controller, window in
            controller.sidebar.list.reload(animated: false)
            window.contentView?.layoutSubtreeIfNeeded()
            let tab = try #require(controller.tabManager.selectedTab)
            let row = try #require(controller.sidebar.list.tabRow(tab.id))
            let start = row.convert(NSPoint(x: 20, y: row.bounds.midY), to: nil)
            window.sendEvent(mouse(.rightMouseDown, at: start, in: window))
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            #expect(menu.anchor === row)
            window.sendEvent(mouse(.rightMouseDragged, at: menu.debugItemPoint(0), in: window))
            let index = try #require(enabledItem(after: 0, in: menu))
            window.sendEvent(mouse(.rightMouseDragged, at: menu.debugItemPoint(index), in: window))
            #expect(menu.highlightedIndex == index)
            let frame = menu.convert(menu.bounds, to: nil)
            try await hold()
            window.sendEvent(mouse(.rightMouseUp, at: NSPoint(x: frame.maxX + 100, y: frame.midY), in: window))
            #expect(MenuPanel.current == nil)
        }
    }
}
