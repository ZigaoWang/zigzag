import AppKit
import WebKit

/// A window controller whose Back and Forward list their pages for a held side button (#515).
@MainActor protocol SideButtonHistory: AnyObject {
    func sideButtonHistory(back: Bool) -> NSMenu?
}

/// A window whose chrome is drawn by the sidebar and top bar. Browser windows opt into an empty native toolbar shell
/// behind that content; Mini and installed-app windows stay toolbar-free. The traffic lights live in the sidebar's top row.
final class BrowserWindow: NSWindow {
    /// Where the traffic lights should sit, in window coordinates (top-left of the close button), or nil to hide them.
    var trafficLightOrigin: NSPoint? { didSet { layoutTrafficLights() } }
    /// The empty native toolbar shell attached to browser windows; nil for every other window.
    private(set) var nativeTitlebar: NativeTitlebar?
    /// The top-bar chrome inset captured before any native toolbar was attached.
    var topBarChromeInset: CGFloat { nativeTitlebar?.chromeInset ?? contentView?.safeAreaInsets.top ?? 0 }
    /// The lights one above the other in the folded sidebar's column (#737): the column's left edge and width, so the
    /// title bar's band covers the column alone and never the page beside it.
    private var titlebarNarrowed = false
    var trafficLightsColumn: (x: CGFloat, width: CGFloat)? {
        didSet { if trafficLightsColumn?.x != oldValue?.x || trafficLightsColumn?.width != oldValue?.width { layoutTrafficLights() } }
    }
    /// Intercepts events before the web view sees them (Control+Tab, the back and forward mouse buttons).
    var eventInterceptor: ((NSEvent) -> Bool)?
    /// For Select All after a sidebar click (#302).
    weak var sidebar: SidebarView?
    /// The last click was in the sidebar with no typing since: Select All selects its tabs, as in Arc and Finder
    /// (#302).
    private(set) var sidebarHasTheClick = false

    init(contentRect: NSRect, attachingNativeToolbar: Bool = false) {
        super.init(contentRect: contentRect,
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovableByWindowBackground = true
        tabbingMode = .disallowed
        isReleasedWhenClosed = false
        collectionBehavior.insert(.fullScreenPrimary)
        minSize = Tokens.Metric.windowMinSize
        animationBehavior = .documentWindow
        titlebarSeparatorStyle = .none
        // Rows and buttons come and go; Tab (with Full Keyboard Access) follows whatever is on screen now.
        autorecalculatesKeyViewLoop = true
        // The browser window's native host goes on before the traffic light keeper sees the title bar, so the keeper
        // follows AppKit's layout with the toolbar in place.
        if attachingNativeToolbar { nativeTitlebar = NativeTitlebar(window: self) }
        // AppKit resets the buttons on every title bar layout; move them back.
        TrafficLightKeeper.install(in: self) { [weak self] in self?.layoutTrafficLights() }
        // Watch the frame once. AppKit reads contentView on WebKit’s print thread, so its getter must stay inherited.
        TouchPress.watch(self)
    }

    private var buttonSpacing: CGFloat?

    override var title: String {
        didSet { if title != oldValue { layoutTrafficLights() } }
    }

    /// Parked for AI apps (Headless.park): stays off screen, never key or main.
    var isParked = false
    /// A Mini docked over a page: a borderless child of the browser window. It takes the keyboard when clicked, but it
    /// is never the window you are "in" for the Window menu or ⌘`, and never a main window of its own.
    var isOverlayChild = false

    #if DEBUG
    /// A test copy started with `ZIGZAG_ORDER_BACK=1` puts its windows behind every other app's, never in front.
    static let ordersBack = ProcessInfo.processInfo.environment["ZIGZAG_ORDER_BACK"] == "1"
    override func makeKeyAndOrderFront(_ sender: Any?) { Self.ordersBack ? orderBack(sender) : super.makeKeyAndOrderFront(sender) }
    override func orderFront(_ sender: Any?) { Self.ordersBack ? orderBack(sender) : super.orderFront(sender) }
    override func orderFrontRegardless() { Self.ordersBack ? orderBack(nil) : super.orderFrontRegardless() }
    #endif

    override var canBecomeKey: Bool { !isParked }
    override var canBecomeMain: Bool { !isParked && !isOverlayChild }

    /// A Mini docked over a page is borderless and has no close button for AppKit to press, so ⌘W, ⇧⌘W, a page's
    /// `window.close()` and an extension closing it all take this one way out.
    override func performClose(_ sender: Any?) {
        if let mini = windowController as? MiniWindowController, mini.isDockedInPage {
            mini.closeInPage(asking: true)
            return
        }
        super.performClose(sender)
    }

    /// AppKit turns Close Window off for a window with no close button; a docked Mini still closes (`performClose`).
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(performClose(_:)), (windowController as? MiniWindowController)?.isDockedInPage == true {
            return true
        }
        return super.validateMenuItem(item)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        isParked ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    #if DEBUG
    /// Tests stand in for the window server: hears the press a window drag starts from.
    var debugDrag: ((NSEvent) -> Void)?

    override func performDrag(with event: NSEvent) {
        if let debugDrag { debugDrag(event) } else { super.performDrag(with: event) }
    }
    #endif

    /// AppKit's drag by an empty space stays off in full screen (#483).
    override var isMovableByWindowBackground: Bool {
        get { super.isMovableByWindowBackground && dragMovesWindow }
        set { super.isMovableByWindowBackground = newValue }
    }

    /// Browser shortcuts win over the page: the menu bar sees key equivalents before the web view does.
    /// The last ⌘← or ⌘→ answered, to know it when WebKit hands it back, and whether it went to a page.
    private var lastArrow: (timestamp: TimeInterval, keyCode: UInt16, toPage: Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⌘Z / ⇧⌘Z: the sidebar's undo, unless you were just typing on the page or in a field.
        // Only the four modifier keys count: arrow keys always carry .function and .numericPad, and Caps Lock may be
        // on, so comparing all of the flags would never match and the guards below would never run.
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // ⌃Tab often comes this way instead of through sendEvent: once a page has the focus, AppKit offers it as a key
        // equivalent first, and the page would take it.
        if event.keyCode == 48, mods.contains(.control), let controller = windowController as? BrowserWindowController,
           controller.switcher.handle(event) {
            return true
        }
        // Vim keys (Settings › Tabs) come before the menu bar and the page. With the command bar open, ⌃J and ⌃K are
        // its list's even when you gave them to Next Tab and Previous Tab.
        if let controller = windowController as? BrowserWindowController, controller.commandBar.isVisible,
           let move = VimKeys.listMove(for: event), controller.handleVimKey(move) {
            return true
        }
        if let mini = windowController as? MiniWindowController, mini.handleVimKey(event) { return true }
        if let move = VimKeys.move(for: event), let controller = windowController as? BrowserWindowController,
           controller.handleVimKey(move) {
            return true
        }
        if Shortcuts.latinKey(of: event) == "z", mods == .command || mods == [.command, .shift] {
            // On a page, the page hears it first, as in Safari and Chrome: web apps (Sheets, Docs, Figma) undo their own
            // document on ⌘Z. One that lets it pass gets it back from WebKit, and then the last step goes: what you
            // typed there or the sidebar's.
            if let view = firstResponder as? NSView, Self.isInPage(view), super.performKeyEquivalent(with: event) { return true }
            if let controller = windowController as? BrowserWindowController, controller.handleUndoKey(redo: mods.contains(.shift)) {
                return true
            }
        }
        // ⌘← / ⌘→ move the cursor while you're typing; only away from a text field do they mean Back and Forward.
        // The key goes to the field or page here and is taken: let through, the menu bar would get it next, and its
        // Back on the same keys would go back from inside a text box.
        if mods == .command, event.keyCode == 123 || event.keyCode == 124 {
            let back = event.keyCode == 123
            // A key the page and WebKit left alone comes back here a second time: nothing went back or forward, so
            // Zigzag does (to the page that opened the tab).
            if event.timestamp == lastArrow?.timestamp, event.keyCode == lastArrow?.keyCode {
                if lastArrow?.toPage == true, let controller = windowController as? BrowserWindowController {
                    back ? controller.goBack(nil) : controller.goForward(nil)
                }
                lastArrow = nil
                return true
            }
            if let text = firstResponder as? NSText {
                lastArrow = (event.timestamp, event.keyCode, false)
                text.keyDown(with: event)
                return true
            }
            if let webView = firstResponder as? WKWebView, windowController is BrowserWindowController {
                lastArrow = (event.timestamp, event.keyCode, true)
                // Away from a text field WebKit goes back or forward itself; going again here went two pages (#709).
                (webView as? BrowserWebView)?.owner?.keyMayGoThroughHistory(back: back)
                webView.keyDown(with: event)
                return true
            }
        }
        // A page's own shortcuts come first, as in Safari and Chrome: ⌘A and ⌘B in Google Docs, ⌘K in Slack, Linear
        // and Notion, ⌘S in GitHub's editor, ⌘D in a design tool. Only the browser's own keys (tabs, windows, the
        // address, reload, quitting) stay Zigzag's whatever the page wants, by what they do, so a shortcut you
        // changed in Settings › Shortcuts stays the browser's on its new keys. When the page lets a key pass, WebKit
        // sends it again and the menu takes it.
        if mods.contains(.command), let view = firstResponder as? NSView, Self.isInPage(view),
           !Self.browserKeeps(event, in: NSApp.mainMenu) {
            return super.performKeyEquivalent(with: event)
        }
        // The edge preview's page is part of the panel: what its Mini doesn't answer goes where the panel sends it.
        if let mini = windowController as? MiniWindowController, EdgeSidebar.shared.pagePreview === mini,
           EdgeSidebar.shared.performKeyEquivalent(event, own: EdgeSidebar.responders(of: self, viewsOnly: false)) {
            return true
        }

        if let menu = NSApp.mainMenu, menu.performKeyEquivalent(with: event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// What the browser keeps for itself whatever a page wants: tabs, windows, spaces, the address, reload and stop,
    /// quitting and hiding, the sidebar and the tab overview, and Zigzag's own windows. Everything else a page may use
    /// for its document first, as in Safari and Chrome.
    static let browserActions: Set<String> = [
        "showSettings:", "showPasswords:", "hide:", "hideOtherApplications:", "terminate:", "quitFromMenu:",
        "newTab:", "newWindow:", "newPrivateWindow:", "openLocation:", "closeTab:", "closeOtherTabs:", "performClose:",
        "reopenClosedTab:", "selectNextTab:", "selectPreviousTab:", "selectTabByNumber:", "showNextTabInPane:", "showPreviousTabInPane:",
        "nextSpace:", "previousSpace:", "selectSpaceByNumber:", "showSpaceSwitcher:", "newSpace:", "reloadPage:", "reloadPageFromOrigin:", "stopLoading:",
        "performMiniaturize:", "toggleFullScreen:", "toggleBrowserSidebar:", "toggleDeskView:", "showWebInspector:",
        "showDownloads:", "showHistory:", "hideWebApp:", "quitWebApp:",
        // ⇧⌘C copies the page's link, as in Arc, even where the page has its own (GitHub copies a file's raw text).
        "copyPageURL:", "copyPageURLAsMarkdown:",
    ]

    /// Whether the menu item these keys belong to is one the browser keeps (`browserActions`). Keys no item has are
    /// the page's.
    static func browserKeeps(_ event: NSEvent, in menu: NSMenu?) -> Bool {
        guard let item = menuItem(for: event, in: menu), let action = item.action else { return false }
        return browserActions.contains(NSStringFromSelector(action))
    }

    /// The menu bar item these keys belong to, if any.
    static func menuItem(for event: NSEvent, in menu: NSMenu?) -> NSMenuItem? {
        let pressed = Shortcuts.spellings(of: event)
        guard let menu, !pressed.isEmpty else { return nil }
        func combo(of item: NSMenuItem) -> Shortcuts.Combo? {
            let combo = Shortcuts.combo(of: item)
            guard !combo.key.isEmpty else { return nil }
            var key = combo.key
            var flags = combo.flags.intersection([.command, .option, .control, .shift])
            // An uppercase letter means ⇧, as a menu reads it.
            if key.count == 1, key.lowercased() != key { key = key.lowercased(); flags.insert(.shift) }
            return Shortcuts.Combo(key: key, modifiers: flags.rawValue)
        }
        func walk(_ menu: NSMenu, for pressed: [Shortcuts.Combo]) -> NSMenuItem? {
            for item in menu.items {
                if let sub = item.submenu, let found = walk(sub, for: pressed) { return found }
                if let combo = combo(of: item), pressed.contains(combo) { return item }
            }
            return nil
        }
        if let found = walk(menu, for: pressed) { return found }
        // A layout without Latin letters types its own there; the menu takes the key as a Latin one, so this does.
        guard let latin = Shortcuts.latinKey(of: event), let typed = pressed.first, latin != typed.key else { return nil }
        return walk(menu, for: [Shortcuts.Combo(key: latin, modifiers: typed.modifiers)])
    }

    /// A text field or editor becoming first responder takes ⌘A back from the sidebar.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if responder is NSText || responder is NSTextField { sidebarHasTheClick = false }
        let made = super.makeFirstResponder(responder)
        keysMoved()
        return made
    }

    /// Tests: acts as the key window, which a window in the test host never becomes.
    var debugActsKey = false
    override var isKeyWindow: Bool { debugActsKey || super.isKeyWindow }

    /// Typing is in one of Zigzag's own fields (the command bar, find, a rename): a page asking for the keyboard as it
    /// loads, an autofocus field say, doesn't take it (#739).
    private(set) var fieldHasKeys = false

    private func keysMoved() {
        let now = (firstResponder as? NSView).map { $0 is NSText && !Self.isInPage($0) } ?? false
        guard now != fieldHasKeys else { return }
        fieldHasKeys = now
        func walk(_ view: NSView) {
            if let page = view as? BrowserWebView { page.holdsFocusRequests(now); return }
            view.subviews.forEach(walk)
        }
        contentView.map(walk)
    }

    /// Select All with no page or field to take it after a sidebar click selects the sidebar's tabs. False otherwise.
    func selectAllInSidebar() -> Bool {
        guard sidebarHasTheClick, let sidebar, !sidebar.isHiddenOrHasHiddenAncestor else { return false }
        sidebar.list.selectAll(nil)
        return true
    }

    private static func isInPage(_ view: NSView) -> Bool {
        var view: NSView? = view
        while let current = view {
            if current is WKWebView || current is ZigzagPDFView { return true }
            view = current.superview
        }
        return false
    }

    /// A key nothing took (an arrow at a page's end, Return on picked sidebar rows) goes by quietly, as in Safari and
    /// Chrome: AppKit's beep there says nothing useful. A ⌘ shortcut that matches nothing still beeps, as on any Mac.
    /// The window's controller is the last to be asked, after the window, so it asks this too (`QuietKeys`).
    override func noResponder(for eventSelector: Selector) {
        if QuietKeys.answer(eventSelector, currentEvent) { return }
        super.noResponder(for: eventSelector)
    }

    /// Tests: stands in for macOS full screen, which a test window never enters.
    var debugInFullScreen: Bool?

    /// Tests: how many Esc presses reached AppKit's own handling, which leaves full screen.
    private(set) var debugAppKitCancels = 0

    /// Tests: how many key-downs reached AppKit's own handling.
    private(set) var debugAppKitKeyDowns = 0

    /// Tests: how many key-ups reached AppKit's own handling.
    private(set) var debugAppKitKeyUps = 0

    /// Tests: how many Esc presses the window kept in full screen.
    private(set) var debugEscKept = 0

    /// Plain Esc in macOS full screen with no page filling itself stays with the page, as in Safari and Chrome (#942).
    override func cancelOperation(_ sender: Any?) {
        if keepsFullScreen(on: NSApp.currentEvent) { debugEscKept += 1; return }
        debugAppKitCancels += 1
        super.cancelOperation(sender)
    }

    /// On macOS 27 an Esc that reaches the window's keyDown: is no longer turned into cancelOperation:, so a key
    /// WebKit hands back because the page left it unused reaches the window here (#1013).
    override func keyDown(with event: NSEvent) {
        if keepsFullScreen(on: event) { debugEscKept += 1; return }
        debugAppKitKeyDowns += 1
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if keepsFullScreen(on: event) { debugEscKept += 1; return }
        debugAppKitKeyUps += 1
        super.keyUp(with: event)
    }

    /// When the last plain Esc went down. WebKit hands a key the page left unused to AppKit only after the page has
    /// answered, so by then the current event may be that Esc's key-up or any later event (#1013).
    private var lastPlainEscDown: TimeInterval?
    private static let escAnswerWindow: TimeInterval = 1.5

    /// Whether AppKit is kept from leaving full screen on this key.
    func keepsFullScreen(on event: NSEvent?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard debugInFullScreen ?? styleMask.contains(.fullScreen), Self.isPlainEsc(event) || answersRecentEsc(event, now: now) else { return false }
        guard let controller = windowController as? BrowserWindowController else { return true }
        return PageFullScreen.pageInFullScreen(in: controller) == nil
    }

    private static func isPlainEsc(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .keyDown || event.type == .keyUp, event.keyCode == 53 else { return false }
        return event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
    }

    /// An event that isn't a key (the page's answer arrives on whatever event is current) within a moment of an Esc.
    private func answersRecentEsc(_ event: NSEvent?, now: TimeInterval) -> Bool {
        guard let lastPlainEscDown, now - lastPlainEscDown < Self.escAnswerWindow else { return false }
        guard let event else { return true }
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged: return false
        default: return true
        }
    }

    /// Set when Delete closes picked sidebar rows: the rest of that press, held down, goes nowhere (#375).
    var holdsBackDeleteRepeats = false

    /// Whether a key is the rest of a Delete press that closed picked rows, and whether to keep holding them back.
    nonisolated static func holdsBack(_ type: NSEvent.EventType, keyCode: UInt16, isRepeat: Bool, holding: Bool) -> (drop: Bool, keep: Bool) {
        guard holding else { return (false, false) }
        switch type {
        case .keyDown: return isRepeat && SidebarListView.isDeleteKey(keyCode) ? (true, true) : (false, false)
        case .keyUp: return SidebarListView.isDeleteKey(keyCode) ? (true, false) : (false, true)
        default: return (false, true)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, Self.isPlainEsc(event), !event.isARepeat { lastPlainEscDown = ProcessInfo.processInfo.systemUptime }
        if holdsBackDeleteRepeats, event.type == .keyDown || event.type == .keyUp {
            let (drop, keep) = Self.holdsBack(event.type, keyCode: event.keyCode, isRepeat: event.isARepeat, holding: true)
            holdsBackDeleteRepeats = keep
            if drop { return }
        }
        if event.type == .keyDown, !event.modifierFlags.contains(.command), firstResponder is WKWebView {
            sidebarHasTheClick = false
        }
        if dropsSpentClick(event) { return }
        if event.type == .mouseMoved, let controller = windowController as? BrowserWindowController {
            FloatingPanelView.quietPages(controller.shownPages, at: event.locationInWindow, in: self)
        }
        if event.type == .leftMouseDown {
            lastLeftMouseDown = ProcessInfo.processInfo.systemUptime
            notePress(at: event.locationInWindow)
        }
        if let eventInterceptor, eventInterceptor(event) { return }
        if let side = SideButton(event.type, button: event.buttonNumber) {
            // Over a docked Mini that is ordered out under the chrome, the button is the Mini's own Back and Forward.
            if sideHeldMenu == nil, let controller = windowController as? BrowserWindowController,
               controller.peekHandlesSideButton(side, at: event.locationInWindow) { return }
            handleSideButton(side, event)
            return
        }
        if event.type == .otherMouseDragged, let sideHeldMenu, MenuPanel.current === sideHeldMenu {
            sideHeldMenu.track(windowPoint: event.locationInWindow)
            return
        }
        if movesWindow(for: event) { return }
        if event.type == .scrollWheel, pdfView(at: event.locationInWindow)?.takesSwipe(event) == true { return }
        if event.type == .magnify || event.type == .smartMagnify, quickLookViewer(at: event.locationInWindow)?.pinch(event) == true { return }
        if routeTitlebarEvent(event) { return }
        if swallowsPanelPress(event) { return }
        super.sendEvent(event)
    }

    /// AppKit's click from a finger whose tap already did its one thing, and the window's tap from it (`TouchPress`).
    private var spentClick = TouchSwallow()
    private var spentTap = TouchSwallow()
    private var spentAt: TimeInterval = 0
    /// The click dropped went down: its drags and lift go too.
    private var dropsClick = false

    /// The finger at `points` (window coordinates) has done what it does: the click AppKit makes from it, unless
    /// that's what is running now (`clickToCome` false), and its tap go nowhere else.
    func spendTouch(at points: [NSPoint], clickToCome: Bool = true) {
        spentAt = ProcessInfo.processInfo.systemUptime
        if clickToCome { spentClick.arm(at: points) }
        spentTap.arm(at: points)
    }

    /// A finger's click on chrome did its tap's one thing: the tap that follows goes nowhere.
    func spendFingerClick(_ event: NSEvent?) {
        guard let event, event.windowNumber == windowNumber, isFingerClick(event) else { return }
        spendTouch(at: [event.locationInWindow], clickToCome: false)
    }

    private func isFingerClick(_ event: NSEvent) -> Bool {
        TouchPress.fingerDown || TouchDoubleTap.isFromFinger(event.timestamp, landedAt: TouchPress.landedAt)
            || ProcessInfo.processInfo.systemUptime - spentAt < 0.3
    }

    private func dropsSpentClick(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            dropsClick = isFingerClick(event) && spentClick.takes(at: event.locationInWindow)
            if dropsClick { TouchLog.note("dropped a spent click at \(Int(event.locationInWindow.x)),\(Int(event.locationInWindow.y))") }
            return dropsClick
        case .leftMouseDragged:
            return dropsClick
        case .leftMouseUp:
            defer { dropsClick = false }
            return dropsClick
        default:
            return false
        }
    }

    /// A press at `point`: whether the sidebar has the click.
    private func notePress(at point: NSPoint) {
        let hit = contentView?.hitTest(point)
        sidebarHasTheClick = sidebar.map { hit?.isDescendant(of: $0) == true } ?? false
    }

    /// The side button held down now, and where it went down, while its hold runs (#515).
    private var sideHold: (back: Bool, point: NSPoint)?
    private var sideHoldTimer: Timer?
    /// The list a held side button opened, while that button is still down.
    private(set) weak var sideHeldMenu: MenuPanel?

    /// A quick press goes one step on release; held, the pages that way open at the pointer, as Back's do (#515).
    private func handleSideButton(_ side: SideButton, _ event: NSEvent) {
        sideHoldTimer?.invalidate()
        sideHoldTimer = nil
        guard side != .press else {
            sideHold = (event.buttonNumber == 3, event.locationInWindow)
            sideHeldMenu = nil
            let timer = Timer(timeInterval: InteractiveView.holdMenuDelay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.sideHoldElapsed() }
            }
            RunLoop.main.add(timer, forMode: .common)
            sideHoldTimer = timer
            return
        }
        sideHold = nil
        if let sideHeldMenu {
            self.sideHeldMenu = nil
            // Let go over a page, it's chosen; anywhere else the list stays open to click.
            if MenuPanel.current === sideHeldMenu { sideHeldMenu.chooseTracked(windowPoint: event.locationInWindow) }
            return
        }
        if let action = side.action { windowController?.tryToPerform(action, with: nil) }
    }

    /// Still held once the hold is up: the window's pages that way open under the pointer.
    func sideHoldElapsed() {
        sideHoldTimer?.invalidate()
        sideHoldTimer = nil
        guard let (back, point) = sideHold, MenuPanel.current == nil, let anchor = contentView,
              let menu = (windowController as? SideButtonHistory)?.sideButtonHistory(back: back) else { return }
        let entries = MenuPanel.entries(from: menu)
        guard !entries.isEmpty else { return }
        sideHeldMenu = MenuPanel.show(entries, from: anchor, placement: .at(point))
    }

    /// Side buttons go back and forward in every page window, as in Chrome; on release, with the press taken too (#345).
    enum SideButton: Equatable {
        case press, back, forward

        init?(_ type: NSEvent.EventType, button: Int) {
            guard type == .otherMouseDown || type == .otherMouseUp, button == 3 || button == 4 else { return nil }
            self = type == .otherMouseDown ? .press : button == 3 ? .back : .forward
        }

        /// The window controller's action: each window's own Back and Forward.
        var action: Selector? {
            switch self {
            case .press: nil
            case .back: #selector(MiniWindowController.goBack(_:))
            case .forward: #selector(MiniWindowController.goForward(_:))
            }
        }
    }

    /// A press on a floating panel's own surface (a gap between its rows, a label, its corner) stays the panel's: the
    /// window is movable by its background, so AppKit would otherwise take it as a drag of the window or a double-click
    /// on the title bar, and nothing behind the panel ever hears it (#216).
    private func swallowsPanelPress(_ event: NSEvent) -> Bool {
        guard [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type), let content = contentView,
              let frame = content.superview else { return false }
        guard let panel = FloatingPanelView.bareSurfacePanel(frame.hitTest(frame.convert(event.locationInWindow, from: nil))) else { return false }
        if event.type == .leftMouseDown { panel.onBarePress?(event) }
        return true
    }

    // MARK: Moving the window from the page

    /// ⌥⌘ held anywhere in the window (a page, Settings, the sidebar, an empty space): a drag moves the window, as a
    /// title bar would, since a borderless page leaves nothing else to hold. Both keys sit side by side, and no page,
    /// control or macOS gesture uses them for dragging.
    static func isMoveChord(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .option, .control, .shift]) == [.command, .option]
    }

    private var showsMoveHand = false

    private func movesWindow(for event: NSEvent) -> Bool {
        switch event.type {
        case .flagsChanged, .mouseMoved:
            updateMoveHand(flags: event.modifierFlags, at: event.locationInWindow)
            return false
        case .leftMouseDown:
            guard Self.isMoveChord(event.modifierFlags), dragMovesWindow, isInContent(event.locationInWindow) else { return false }
            // Twice, as on a title bar: the window zooms.
            if event.clickCount == 2 { performZoom(nil) } else { trackMove(from: event) }
            return true
        default:
            return false
        }
    }

    /// Moves the window with the pointer until the button comes up. Not `performDrag`: the system's drag sees ⌥
    /// held and turns the move into window tiling, which only goes left or right.
    private func trackMove(from down: NSEvent) {
        let start = NSEvent.mouseLocation, origin = frame.origin
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }
        while let event = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if event.type == .leftMouseUp { break }
            let now = NSEvent.mouseLocation
            setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
        }
    }

    /// Anywhere in the window's content, whatever is under the pointer.
    private func isInContent(_ point: NSPoint) -> Bool {
        guard let content = contentView else { return false }
        return content.bounds.contains(content.convert(point, from: nil))
    }

    /// The open hand while ⌥⌘ is held over the window, so it's clear a drag will move the window.
    private func updateMoveHand(flags: NSEvent.ModifierFlags, at point: NSPoint) {
        let wanted = isKeyWindow && Self.isMoveChord(flags) && dragMovesWindow && isInContent(point)
        guard wanted != showsMoveHand else { if wanted { NSCursor.openHand.set() }; return }
        showsMoveHand = wanted
        if wanted { NSCursor.openHand.push() } else { NSCursor.pop() }
    }

    /// The PDF under the pointer, when one is: its scrolls go to its swipe before the pages' scroll view.
    private func pdfView(at point: NSPoint) -> ZigzagPDFView? {
        // No viewer in this window: no hit test for every scroll.
        guard ZigzagPDFView.isShown(in: self) else { return nil }
        var view = contentView?.hitTest(contentView?.convert(point, from: nil) ?? .zero)
        while let current = view, !(current is ZigzagPDFView) { view = current.superview }
        return view as? ZigzagPDFView
    }

    /// The Quick Look document under a pinch, which zooms it as ⌘+ and ⌘− do.
    private func quickLookViewer(at point: NSPoint) -> QuickLookViewerView? {
        var view = contentView?.hitTest(contentView?.convert(point, from: nil) ?? .zero)
        while let current = view, !(current is QuickLookViewerView) { view = current.superview }
        return view as? QuickLookViewerView
    }

    /// Our controls sit in the title bar area, where AppKit sends presses to the title bar first, so presses on them
    /// are delivered directly.
    private weak var pressTarget: NSView?
    private weak var rightPressTarget: NSView?
    /// When a press last went to one of them that way, so a tap there isn't clicked twice.
    private var lastTitlebarPress: TimeInterval = 0
    /// When the window last got a left mouse-down, so a finger's tap can tell whether AppKit's click came.
    private(set) var lastLeftMouseDown: TimeInterval = 0
    /// A finger's last tap on the strip's empty space, for a double tap.
    private var lastTitlebarTap: (time: TimeInterval, point: NSPoint)?

    /// A finger's two taps on the title bar strip's empty space. AppKit's title bar is what a finger there lands on,
    /// so it's watched there; the window's own watch never hears those touches.
    private(set) var titlebarDoubleTap: NSClickGestureRecognizer?
    private let titlebarTouchOnly = TouchOnly()

    /// On the title bar AppKit has now, again after it makes a new one (full screen).
    func attachTitlebarDoubleTap() {
        guard TouchGestures.isAvailable, let container = standardWindowButton(.closeButton)?.superview?.superview,
              container.window === self, titlebarDoubleTap?.view !== container else { return }
        let tap = titlebarDoubleTap ?? {
            let tap = NSClickGestureRecognizer(target: self, action: #selector(titlebarDoubleTapped(_:)))
            tap.numberOfClicksRequired = 2
            TouchGestures.configure(tap, titlebarTouchOnly)
            titlebarTouchOnly.simultaneous = true
            titlebarTouchOnly.accepts = { [weak self, weak tap] point in
                guard let self, let view = tap?.view else { return false }
                return self.isOnEmptyTitlebar(view.convert(point, to: nil))
            }
            titlebarDoubleTap = tap
            return tap
        }()
        tap.view?.removeGestureRecognizer(tap)
        container.addGestureRecognizer(tap)
    }

    @objc private func titlebarDoubleTapped(_ tap: NSClickGestureRecognizer) {
        titlebarDoubleTapped(at: tap.location(in: nil))
    }

    /// Two taps at `point` (window coordinates) on the strip: what a double-click there does.
    func titlebarDoubleTapped(at point: NSPoint) {
        guard isOnEmptyTitlebar(point), let event = TouchPress.mouseDown(at: point, in: self) else { return }
        lastTitlebarTap = nil
        titleBarMouseDown(event, clicks: 2)
    }

    /// The full-screen title bar slides in its own window. Its local frame near y = 0
    /// isn't a strip along the bottom of the browser window.
    func titlebarContains(_ point: NSPoint, container: NSView) -> Bool {
        container.window === self && container.convert(container.bounds, to: nil).contains(point)
    }

    private func hitsTrafficLight(_ point: NSPoint, padding: CGFloat = 0) -> Bool {
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let b = standardWindowButton(button), b.window === self, !b.isHidden else { continue }
            if b.convert(b.bounds, to: nil).insetBy(dx: -padding, dy: -padding).contains(point) { return true }
        }
        return false
    }

    /// Whether `point` is on the title bar strip, off the window's own buttons and ours.
    func isOnEmptyTitlebar(_ point: NSPoint) -> Bool {
        guard let container = standardWindowButton(.closeButton)?.superview?.superview,
              titlebarContains(point, container: container), !hitsTrafficLight(point, padding: 4) else { return false }
        return control(at: point) == nil && TouchTargets.point(for: point, in: self) == nil
    }

    private func routeTitlebarEvent(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            // A new press: the last one's release never came if its target is still here (a menu's or a drag's loop
            // took it), and this one's isn't that target's (#1028).
            if event.type == .leftMouseDown { pressTarget = nil } else { rightPressTarget = nil }
            guard let target = control(at: event.locationInWindow) else { return false }
            // A double-click on the sidebar's edge under the title bar zooms the window, as the title bar does.
            if target is ResizeHandle, event.type == .leftMouseDown, event.clickCount >= 2 { return false }
            lastTitlebarPress = ProcessInfo.processInfo.systemUptime
            if event.type == .leftMouseDown { pressTarget = target } else { rightPressTarget = target }
            if event.type == .leftMouseDown {
                makeKeyAndOrderFront(nil)
                target.mouseDown(with: event)
            } else if (target as? InteractiveView)?.drawsMenu == true {
                // Zigzag's own menu, which follows the press from here.
                target.rightMouseDown(with: event)
            } else if let menu = target.menu(for: event) {
                NSMenu.popUpContextMenu(menu, with: event, for: target)
            }
            return true
        case .leftMouseDragged:
            guard let target = pressTarget else { return false }
            target.mouseDragged(with: event)
            return true
        case .leftMouseUp:
            guard let target = pressTarget else { return false }
            pressTarget = nil
            target.mouseUp(with: event)
            return true
        case .rightMouseDragged:
            guard let target = rightPressTarget else { return false }
            target.rightMouseDragged(with: event)
            return true
        case .rightMouseUp:
            guard let target = rightPressTarget else { return false }
            rightPressTarget = nil
            target.rightMouseUp(with: event)
            return true
        default:
            return false
        }
    }

    /// The control under a point in the title bar strip, if it's one of ours.
    #if DEBUG
    /// What a press under the title bar at `point` (window terms) goes to, if not the title bar itself.
    func debugTitlebarTarget(at point: NSPoint) -> NSView? { control(at: point) }
    #endif

    private func control(at point: NSPoint) -> NSView? {
        guard let container = standardWindowButton(.closeButton)?.superview?.superview, let content = contentView else { return nil }
        let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        // The title bar is as wide as the folded column; the controls beside the lights in it widened, and in a bar for a
        // page's tools, lie in the same band, where AppKit takes a press as a window move before any view sees it: routed
        // here too (#1010).
        guard titlebarContains(point, container: container) || Self.isBesideTheLights(hit) else { return nil }
        guard !hitsTrafficLight(point) else { return nil }
        var view = hit
        while let current = view, current !== content {
            // The sidebar's edge too, which reaches up under the title bar (#737).
            if current is InteractiveView || current is ResizeHandle { return current }
            if let strip = current as? PaneHeaderView, strip.isInBar, strip.takesPanePress(at: strip.convert(point, from: nil)) { return strip }
            view = current.superview
        }
        return nil
    }

    private static func isBesideTheLights(_ hit: NSView?) -> Bool {
        var view = hit
        while let current = view, !(current is SidebarView) {
            if current is TopBarView { return true }
            view = current.superview
        }
        return hit.map { (view as? SidebarView)?.isBesideTheLights($0) == true } ?? false
    }

    private var buttons: [NSButton] {
        [.closeButton, .miniaturizeButton, .zoomButton].compactMap { standardWindowButton($0) }
    }

    /// Where the window is on its way into or out of full screen, from the controller's notifications (#401).
    var fullScreenPhase = FullScreenPhase.windowed {
        didSet {
            if fullScreenPhase != oldValue {
                nativeTitlebar?.update(for: fullScreenPhase)
                updateFullScreenTitlebarBackdrop()
            }
        }
    }

    /// Hidden while the sidebar is collapsed or sliding; shown in full screen only when AppKit wants them. Left as
    /// they are while AppKit moves them into or out of full screen.
    var trafficLightsHidden = false {
        didSet { refreshHiddenTrafficLights() }
    }

    /// A Zigzag Mini too narrow for all three shows the close button alone (#1045).
    var showsOnlyClose = false {
        didSet { refreshHiddenTrafficLights() }
    }

    private func refreshHiddenTrafficLights() {
        guard !fullScreenPhase.isMoving else { return }
        let close = standardWindowButton(.closeButton)
        buttons.forEach { $0.isHidden = (trafficLightsHidden || (showsOnlyClose && $0 !== close)) && !styleMask.contains(.fullScreen) }
    }

    /// Moves the system buttons into our top row. AppKit re-lays them out on resize, so this runs often.
    func layoutTrafficLights() {
        attachTitlebarDoubleTap()
        guard let origin = trafficLightOrigin else { return }
        // AppKit moves the title bar between the window and the full screen bar meanwhile; resizing it then could
        // leave full screen half made (#401). The controller lays them out once it's done.
        guard !fullScreenPhase.isMoving else { return }
        // In full screen they belong to the title bar that slides down with the menu bar, where AppKit puts them,
        // so you can always leave full screen. The bar and sidebar keep their room, so they sit beside the app's
        // controls rather than over them.
        guard !styleMask.contains(.fullScreen) else {
            buttons.forEach { if $0.isHidden { $0.isHidden = false } }
            watchFullScreenTitlebar()
            return
        }
        watchFullScreenTitlebar()
        // Narrowed to the column, and back across the window once, after; otherwise as AppKit has it.
        let restores = titlebarNarrowed && trafficLightsColumn == nil
        titlebarNarrowed = trafficLightsColumn != nil
        buttonSpacing = placeTrafficLights(at: origin, spacing: buttonSpacing, column: trafficLightsColumn, restoresWidth: restores)
    }

    /// Whether AppKit's full screen title bar is down with the menu bar: the traffic lights are on screen there.
    var isFullScreenTitlebarShown: Bool { styleMask.contains(.fullScreen) && fullScreenPhase == .fullScreen && fullScreenTitlebarShown }
    /// Whether the buttons are on screen: always windowed, in full screen only with the menu bar down (#542).
    var trafficLightsOnScreen: Bool { !styleMask.contains(.fullScreen) || fullScreenTitlebarShown }
    /// Called as full screen's title bar comes down with the menu bar or goes back up.
    var onTrafficLightsOnScreenChange: (() -> Void)?
    private var fullScreenTitlebarShown = false
    private let titlebarWatch = FullScreenTitlebarWatch()
    private let fullScreenBackdrop = FullScreenTitlebarBackdrop()

    /// Watches full screen's title bar, which AppKit slides down with the menu bar.
    private func watchFullScreenTitlebar() {
        let fullScreen = styleMask.contains(.fullScreen)
        let container = fullScreen ? standardWindowButton(.closeButton)?.superview?.superview : nil
        if container !== titlebarWatch.container { fullScreenBackdrop.restore() }
        titlebarWatch.follow(container, owner: self) { [weak self] in self?.refreshFullScreenTitlebar() }
        refreshFullScreenTitlebar()
    }

    private func refreshFullScreenTitlebar() {
        updateFullScreenTitlebarBackdrop()
        titlebarVisibilityChanged(titlebarWatch.container != nil && isShown(standardWindowButton(.closeButton)))
    }

    /// Mini and web apps watch AppKit's title bar too, without the browser controller's full-screen phases.
    func titlebarVisibilityChanged(_ shown: Bool) {
        guard shown != fullScreenTitlebarShown else { return }
        fullScreenTitlebarShown = shown
        onTrafficLightsOnScreenChange?()
    }

    /// Hides the views AppKit draws behind the buttons in full screen's title bar (its backdrop and separator), so
    /// only the real traffic lights show, over Zigzag's chrome or page (#1083).
    private func updateFullScreenTitlebarBackdrop() {
        guard styleMask.contains(.fullScreen), fullScreenPhase == .fullScreen,
              let close = standardWindowButton(.closeButton), let bar = close.superview, let container = bar.superview else {
            fullScreenBackdrop.restore()
            return
        }
        fullScreenBackdrop.hide(in: container, keeping: bar)
    }

    private func isShown(_ button: NSButton?) -> Bool {
        guard let button, let window = button.window, window.isVisible, !button.isHidden else { return false }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        return Self.trafficLightIsVisible(rect, in: window.frame, on: screen?.frame ?? frame)
    }

    /// The moving title bar can cross onto a display above the browser. Count only the
    /// part of a button inside both its own window and the browser's display (#1083).
    static func trafficLightIsVisible(_ button: NSRect, in titlebarWindow: NSRect, on display: NSRect) -> Bool {
        !button.intersection(titlebarWindow).intersection(display).isEmpty
    }

    /// A picture of the three buttons, so they can travel with the sidebar while it slides.
    func trafficLightsImage() -> NSImage? {
        guard let close = standardWindowButton(.closeButton), let zoom = standardWindowButton(.zoomButton),
              let titlebar = close.superview, !close.isHidden, trafficLightsColumn == nil else { return nil }
        let rect = NSRect(x: close.frame.minX, y: close.frame.minY, width: zoom.frame.maxX - close.frame.minX, height: close.frame.height)
        guard let rep = titlebar.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        titlebar.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        return image
    }

    /// The window's measured traffic-light metrics: the span AppKit's buttons take and their height, from the one
    /// shared definition.
    var chromeMetrics: WindowChromeMetrics {
        WindowChromeMetrics(close: standardWindowButton(.closeButton), zoom: standardWindowButton(.zoomButton), spacing: buttonSpacing)
    }

    /// Width the traffic lights take up, including their trailing gap. From their spacing once it's measured: read
    /// mid-move (AppKit putting them back at the window's left while they sit by a sidebar on the right), the
    /// buttons' own frames can come out bunched up or reversed.
    var trafficLightsWidth: CGFloat { chromeMetrics.trafficLightsWidth }

    var trafficLightHeight: CGFloat { chromeMetrics.trafficLightHeight }
}

/// A browser window's way into and out of full screen. Every will is followed by its did or did-fail, and a full
/// screen that doesn't start (or end) gives back the title bar the window had (#401).
enum FullScreenPhase: Equatable {
    case windowed, entering, fullScreen, exiting

    enum Event { case willEnter, didEnter, didFailToEnter, willExit, didExit, didFailToExit }

    func after(_ event: Event) -> FullScreenPhase {
        switch event {
        case .willEnter: .entering
        case .didEnter, .didFailToExit: .fullScreen
        case .willExit: .exiting
        case .didExit, .didFailToEnter: .windowed
        }
    }

    /// AppKit is moving the title bar and its buttons: Zigzag leaves them alone.
    var isMoving: Bool { self == .entering || self == .exiting }
    /// Transparent as everywhere in Zigzag, full screen included: the buttons come down with the menu bar and sit on
    /// the bar above the page, not on a bar of the system's own.
    var titlebarAppearsTransparent: Bool { true }
}

/// The views AppKit draws behind the buttons in full screen's title bar (its backdrop and separator): hidden while
/// in full screen so the real traffic lights float over Zigzag's chrome or page (#1083).
final class FullScreenTitlebarBackdrop {
    private let hidden = NSHashTable<NSView>.weakObjects()

    /// Both the background and the hairline span the title bar. AppKit can reuse
    /// a layer for controls while the menu is moving.
    func hide(in container: NSView, keeping bar: NSView) {
        guard bar.superview === container, container.bounds.width > 0 else { return }
        for view in container.subviews {
            let wasBackdrop = hidden.contains(view)
            guard wasBackdrop || !view.isHidden else { continue }
            let spansBar = view.frame.minX <= container.bounds.minX && view.frame.maxX >= container.bounds.maxX
            if view !== bar && spansBar && !containsControls(view) {
                if !wasBackdrop { hidden.add(view) }
                if !view.isHidden { view.isHidden = true }
            } else if wasBackdrop {
                hidden.remove(view)
                view.isHidden = false
            }
        }
    }

    private func containsControls(_ view: NSView) -> Bool {
        view is NSControl || view.subviews.contains { containsControls($0) }
    }

    /// Shows the hidden views again when leaving full screen.
    func restore() {
        for view in hidden.allObjects { view.isHidden = false }
        hidden.removeAllObjects()
    }
}

/// AppKit can attach the same title bar to another window during a full-screen transition.
@MainActor
final class FullScreenTitlebarWatch {
    private(set) weak var container: NSView?
    private weak var window: NSWindow?
    private var tokens: [NSObjectProtocol] = []

    isolated deinit { tokens.forEach(NotificationCenter.default.removeObserver) }

    func follow(_ view: NSView?, owner: NSWindow, changed: @escaping @MainActor () -> Void) {
        guard view !== container || view?.window !== window || (view == nil && !tokens.isEmpty) else { return }
        let center = NotificationCenter.default
        tokens.forEach(center.removeObserver)
        tokens.removeAll()
        container = view
        window = view?.window
        guard let view, let window else { return }
        view.postsFrameChangedNotifications = true
        let notify: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { changed() } }
        tokens.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main, using: notify))
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeOcclusionStateNotification,
                     NSWindow.didChangeScreenNotification] {
            tokens.append(center.addObserver(forName: name, object: window, queue: .main, using: notify))
        }
        if owner !== window {
            tokens.append(center.addObserver(forName: NSWindow.didChangeScreenNotification, object: owner, queue: .main, using: notify))
        }
    }
}

/// Keeps traffic lights where Zigzag places them. AppKit resets them on every title bar layout (title, key window,
/// resize). Moving them back immediately misses the zoom button: AppKit moves it last, and a move from inside its own
/// move notification doesn't stick. Deferring to the next run loop showed it misplaced for a frame. So this view,
/// inside the title bar, moves them again in the layout pass before drawing.
final class TrafficLightKeeper: NSView {
    private let place: () -> Void
    private var isPlacing = false

    /// `place` moves the buttons; called after each AppKit move.
    @discardableResult
    static func install(in window: NSWindow, place: @escaping () -> Void) -> TrafficLightKeeper? {
        guard let close = window.standardWindowButton(.closeButton), let titlebar = close.superview else { return nil }
        let keeper = TrafficLightKeeper(place: place)
        titlebar.addSubview(keeper)
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        for view in buttons + [titlebar.superview].compactMap({ $0 }) {
            view.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(keeper, selector: #selector(moved(_:)), name: NSView.frameDidChangeNotification, object: view)
        }
        return keeper
    }

    private init(place: @escaping () -> Void) {
        self.place = place
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    @objc private func moved(_ note: Notification) {
        guard !isPlacing else { return }
        #if DEBUG
        if let view = note.object as? NSView, let window { TrafficLightWatch.moved(view, in: window) }
        #endif
        placeNow()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        placeNow()
    }

    private func placeNow() {
        guard !isPlacing else { return }
        isPlacing = true
        place()
        isPlacing = false
    }
}

extension NSWindow {
    /// Clear to the eye; a wholly clear window with a shadow is redrawn by the window server every frame.
    static let seeThroughBackground = NSColor(white: 0, alpha: 1.0 / 255)

    /// See-through around what it draws; without a shadow it stays wholly clear, so clicks there pass through.
    func setSeeThrough(shadow: Bool) {
        isOpaque = false
        hasShadow = shadow
        backgroundColor = shadow ? Self.seeThroughBackground : .clear
    }

    /// Opened from a full-screen window, or from Zigzag Mini over a full-screen app, it opens over it in the same Space.
    func joinSpace(of parent: NSWindow) {
        guard parent.styleMask.contains(.fullScreen) || parent.collectionBehavior.contains(.fullScreenAuxiliary) else { return }
        collectionBehavior.insert(.fullScreenAuxiliary)
    }

    /// Places the system buttons with the close button's top left at `origin` (window coordinates from the top left).
    /// `spacing` is measured once from AppKit's layout and kept by the caller: read mid-move it can be wrong. Moving
    /// can re-enter, so it's not inout.
    /// `column`: stacked one above the other, the title bar's band only as wide as that column (#737).
    @discardableResult
    func placeTrafficLights(at origin: NSPoint, spacing known: CGFloat?, column: (x: CGFloat, width: CGFloat)? = nil, restoresWidth: Bool = false) -> CGFloat? {
        guard let close = standardWindowButton(.closeButton), let titlebar = close.superview else { return known }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { standardWindowButton($0) }
        let height = close.frame.height
        var spacing = known
        if spacing == nil, let mini = standardWindowButton(.miniaturizeButton), mini.frame.minX > close.frame.minX {
            spacing = mini.frame.minX - close.frame.minX
        }
        // Grow the title bar so the buttons sit lower than AppKit's default. Pin its top every time: a programmatic
        // resize moves the top without changing the height.
        let step = spacing ?? 20
        if let container = titlebar.superview {
            let wanted = column == nil ? NSWindow.titlebarHeight(forTrafficLightsAt: origin, buttonHeight: height)
                : NSWindow.titlebarHeight(forTrafficLightsAt: NSPoint(x: origin.x, y: origin.y + step * 2), buttonHeight: height)
            var frame = container.frame
            frame.size.height = wanted
            frame.origin.y = (contentView?.frame.height ?? frame.maxY) - wanted
            if let column {
                frame.origin.x = column.x
                frame.size.width = column.width
            } else if restoresWidth {
                // Back across the window once they're side by side again.
                frame.origin.x = 0
                frame.size.width = contentView?.frame.width ?? frame.width
            }
            if container.frame != frame { container.frame = frame }
        }
        let origins = column.map { NSWindow.stackedTrafficLightOrigins(at: NSPoint(x: origin.x - $0.x, y: origin.y), step: step, buttonHeight: height,
                                                                         titlebarHeight: titlebar.frame.height) }
            ?? NSWindow.trafficLightOrigins(at: origin, step: step, buttonHeight: height, titlebarHeight: titlebar.frame.height)
        for (button, point) in zip(buttons, origins) where button.frame.origin != point {
            button.setFrameOrigin(point)
        }
        return spacing
    }

    /// Title bar height for buttons with their top left at `origin`, plus a little room below.
    static func titlebarHeight(forTrafficLightsAt origin: NSPoint, buttonHeight: CGFloat) -> CGFloat {
        origin.y + buttonHeight + Tokens.Space.x1
    }

    /// Close, minimize and zoom origins in a `titlebarHeight` title bar (bottom-up coordinates), close button's top
    /// left at `origin` from the window's top left, `step` apart.
    static func trafficLightOrigins(at origin: NSPoint, step: CGFloat, buttonHeight: CGFloat, titlebarHeight: CGFloat) -> [NSPoint] {
        (0..<3).map { NSPoint(x: origin.x + CGFloat($0) * step, y: titlebarHeight - origin.y - buttonHeight) }
    }

    /// The same one above the other, close at the top, `step` apart (#737).
    static func stackedTrafficLightOrigins(at origin: NSPoint, step: CGFloat, buttonHeight: CGFloat, titlebarHeight: CGFloat) -> [NSPoint] {
        (0..<3).map { NSPoint(x: origin.x, y: titlebarHeight - origin.y - CGFloat($0) * step - buttonHeight) }
    }

    /// A full screen window stays put, also on its way in or out (#483).
    static func dragMovesWindow(fullScreen: Bool, phase: FullScreenPhase) -> Bool {
        !fullScreen && !phase.isMoving
    }

    var dragMovesWindow: Bool {
        isMovable && Self.dragMovesWindow(fullScreen: styleMask.contains(.fullScreen),
                                          phase: (self as? BrowserWindow)?.fullScreenPhase ?? .windowed)
    }

    /// A press on chrome that stands in for the title bar (the sidebar, the bar above the page): a drag moves the
    /// window, and a double-click zooms it, or does whatever the Mac's title bar double-click is set to do.
    func titleBarMouseDown(_ event: NSEvent, clicks: Int? = nil) {
        guard (clicks ?? TouchDoubleTap.clickCount(for: event)) == 2 else { if dragMovesWindow { performDrag(with: event) }; return }
        // One finger double tap can reach both the title bar strip and the view under it; it acts once.
        let now = ProcessInfo.processInfo.systemUptime
        guard event.clickCount >= 2 || now - TitleBarAction.lastAt > 0.5 else { return }
        TitleBarAction.lastAt = now
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": miniaturize(nil)
        case "None": break
        default: zoom(nil)
        }
    }
}

/// Keys no one took go by without AppKit's beep, except a ⌘ shortcut that matches nothing. Pages pass back keys they
/// use too (YouTube seeks on ← and →), so without this every arrow on a video would beep.
enum QuietKeys {
    static func passQuietly(_ selector: Selector, _ event: NSEvent?) -> Bool {
        guard selector == #selector(NSResponder.keyDown(with:)), let event, event.type == .keyDown else { return false }
        return !event.modifierFlags.contains(.command)
    }

    /// A key nothing took: passed quietly, or the alert sound played off the main thread (`AlertSound`). False for
    /// anything else, which AppKit answers.
    static func answer(_ selector: Selector, _ event: NSEvent?) -> Bool {
        guard selector == #selector(NSResponder.keyDown(with:)) else { return false }
        if !passQuietly(selector, event) { AlertSound.beep() }
        return true
    }
}

/// When chrome standing in for the title bar last zoomed or minimized the window.
enum TitleBarAction {
    static var lastAt: TimeInterval = 0
}

extension BrowserWindow: TouchPress.Handling {
    /// A finger landing: the press hooks `sendEvent` runs for a mouse-down (the window controller's included).
    func touchPressed(_ event: NSEvent) {
        notePress(at: event.locationInWindow)
        _ = eventInterceptor?(event)
    }

    /// A tap on one of our controls in the title bar strip, where AppKit's click from it went to the title bar and
    /// never reached `routeTitlebarEvent`: the control is clicked.
    func touchTapped(_ event: NSEvent, downAt time: TimeInterval) {
        if spentTap.takes(at: event.locationInWindow) { return }
        // Beside a small control, the tap is that control's (`TouchTargets`).
        let point = TouchTargets.point(for: event.locationInWindow, in: self) ?? event.locationInWindow
        let event = point == event.locationInWindow ? event : TouchPress.mouseDown(at: point, in: self) ?? event
        // Two taps on the title bar strip's empty space: AppKit's own title bar takes them as single clicks.
        if isOnEmptyTitlebar(point) {
            let previous = lastTitlebarTap
            lastTitlebarTap = (time, point)
            if TouchDoubleTap.isSecondTap(after: previous, at: time, point: point, interval: NSEvent.doubleClickInterval) {
                lastTitlebarTap = nil
                titleBarMouseDown(event, clicks: 2)
            }
            return
        }
        if lastLeftMouseDown < time, clickWithoutItsClick(event) { return }
        guard lastTitlebarPress < time, let target = control(at: point) as? InteractiveView, target.isEnabled,
              let frame = contentView?.superview, let hit = frame.hitTest(point), !hit.isDescendant(of: target) else { return }
        target.onClick?(event)
        // Clicked from here, there's no click of its own to come.
        spentTap.disarm()
    }

    /// A tap AppKit made no click from: the drawn control under it gets its click all the same, and a late click is dropped.
    private func clickWithoutItsClick(_ event: NSEvent) -> Bool {
        let point = event.locationInWindow
        guard let content = contentView, var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point) else { return false }
        while !(view is InteractiveView) {
            guard !(view is WKWebView), let parent = view.superview, parent !== content else { return false }
            view = parent
        }
        guard let target = view as? InteractiveView, target.isEnabled, let onClick = target.onClick else { return false }
        TouchLog.note("tap with no click: clicked \(type(of: target))")
        // Only a late click is dropped: the next tap, even on the row next to it, still counts.
        spentAt = ProcessInfo.processInfo.systemUptime
        spentClick.arm(at: [point])
        onClick(event)
        return true
    }
}

/// Where windows go on the displays there are. `areas`: each display's usable area (`NSScreen.visibleFrame`).
enum WindowPlace {
    static var areas: [NSRect] { NSScreen.screens.map(\.visibleFrame) }

    /// `frame` whole inside `area`, made smaller only if it's bigger than that.
    static func fitted(_ frame: NSRect, in area: NSRect) -> NSRect {
        let size = NSSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
        return NSRect(x: min(max(frame.minX, area.minX), area.maxX - size.width),
                      y: min(max(frame.minY, area.minY), area.maxY - size.height), width: size.width, height: size.height)
    }

    /// The area showing the most of `frame`; nil when none shows any.
    static func area(showing frame: NSRect, of areas: [NSRect]) -> NSRect? {
        areas.filter { $0.intersects(frame) }.max { shared($0, frame) < shared($1, frame) }
    }

    /// Whether the areas show all of `frame`, one display or several together. Rounding aside.
    static func isWhole(_ frame: NSRect, in areas: [NSRect]) -> Bool {
        areas.reduce(0) { $0 + shared($1, frame) } >= (frame.width - 1) * (frame.height - 1)
    }

    private static func shared(_ area: NSRect, _ frame: NSRect) -> CGFloat {
        let both = area.intersection(frame)
        return both.width * both.height
    }

    /// Where a window opened from one at `frame` goes: a step down and to the right. Past the right edge it starts
    /// again at the left, past the bottom at the top, so it's always whole.
    static func next(after frame: NSRect, in areas: [NSRect]) -> NSRect {
        var next = frame.offsetBy(dx: Tokens.Space.x6, dy: -Tokens.Space.x6)
        guard !isWhole(next, in: areas), let area = Self.area(showing: frame, of: areas) else { return next }
        if next.maxX > area.maxX { next.origin.x = area.minX }
        if next.minY < area.minY { next.origin.y = area.maxY - next.height }
        return fitted(next, in: area)
    }

    /// `frame`, or a few steps on from it when windows (`taken`) are already right there.
    static func free(_ frame: NSRect, taken: [NSRect], in areas: [NSRect]) -> NSRect {
        var frame = frame
        for _ in taken where taken.contains(where: { abs($0.minX - frame.minX) < 2 && abs($0.maxY - frame.maxY) < 2 }) {
            frame = next(after: frame, in: areas)
        }
        return frame
    }

    /// The displays showing any of `frame`, saved with it (`restored`).
    static func displays(showing frame: NSRect) -> [[Double]] {
        NSScreen.screens.map(\.frame).filter { $0.intersects(frame) }.map(numbers)
    }

    /// A saved frame on the displays there are now. It stays as it was while the ones it was on are still there, hanging
    /// off an edge or not, or where it's whole anyway. Otherwise it's made whole on the one showing most of it. nil:
    /// none shows any of it.
    static func restored(_ frame: NSRect, savedOn displays: [NSRect]?, now: [(frame: NSRect, area: NSRect)]) -> NSRect? {
        let areas = now.map(\.area)
        guard let area = Self.area(showing: frame, of: areas) else { return nil }
        // An older session doesn't say which displays: left as it was.
        guard let displays, !displays.allSatisfy({ display in now.contains { $0.frame == display } }) else { return frame }
        return isWhole(frame, in: areas) ? frame : fitted(frame, in: area)
    }

    /// The same, from the numbers a file keeps.
    static func restored(_ frame: [Double], savedOn displays: [[Double]]?) -> NSRect? {
        rect(frame).flatMap { restored($0, savedOn: displays?.compactMap(rect), now: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }) }
    }

    static func numbers(_ frame: NSRect) -> [Double] { [frame.origin.x, frame.origin.y, frame.width, frame.height] }

    private static func rect(_ numbers: [Double]) -> NSRect? {
        numbers.count == 4 ? NSRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]) : nil
    }
}

extension NSWindow {
    /// On the desktop in front of you: neither minimized nor on another one, where a drop would go into it unseen.
    var isInView: Bool { isVisible && !isMiniaturized && isOnActiveSpace }
}
