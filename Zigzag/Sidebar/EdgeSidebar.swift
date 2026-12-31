import AppKit

/// What the edge preview shows for a row.
enum EdgeLensPolicy {
    /// A media presentation outside the page's card that moves WebKit's video layer with the page (#985).
    enum Presentation: Equatable {
        case none
        case pictureInPicture
        case fullScreen
    }

    /// Pages the panel previews: the web, local files, and Zigzag's own pages, which are served by a scheme handler
    /// and so are pages like any other. A page that doesn't work in the panel's little window is listed as blocked
    /// rather than by refusing its scheme, so each one can be judged on its own.
    static func previews(url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased() else { return false }
        if internalSchemes.contains(scheme) { return !blockedInternalPages.contains(url.host() ?? "") }
        return ["http", "https", "file"].contains(scheme)
    }

    /// Schemes Zigzag serves itself.
    static let internalSchemes: Set<String> = ["zigzag"]
    /// Zigzag's own pages the panel's window doesn't show well. Empty until one is found: Settings and History are
    /// ordinary pages, so they're previewed with everything else.
    static let blockedInternalPages: Set<String> = []

    /// Resting on a row never starts or stops its media: a page that isn't running, was never shown in a window
    /// (#1032) or is in Picture in Picture (#1017) shows a card, and only a click on it brings the page out.
    static func showsLivePage(isLoaded: Bool, isAsleep: Bool, hasBeenShown: Bool, presentation: Presentation) -> Bool {
        isLoaded && !isAsleep && hasBeenShown && presentation == .none
    }

    @MainActor
    static func showsLivePage(_ tab: Tab) -> Bool {
        showsLivePage(isLoaded: tab.isLoaded, isAsleep: tab.isAsleep, hasBeenShown: tab.webView?.hasBeenShown == true,
                      presentation: presentation(of: tab))
    }

    /// What the tab's page is presenting outside its card.
    @MainActor
    static func presentation(of tab: Tab) -> Presentation {
        #if DEBUG
        if let debugPresentation { return debugPresentation(tab) }
        #endif
        guard let webView = tab.webView else { return .none }
        if PageVideos.shared.isFullScreen(webView) { return .fullScreen }
        if PageVideos.shared.isFloating(webView) { return .pictureInPicture }
        return .none
    }

    /// A page in full screen stays put, with no card either: moving its web view breaks WebKit's video layer (#985).
    @MainActor
    static func lends(_ tab: Tab) -> Bool { presentation(of: tab) != .fullScreen }

    /// Longest to wait for the page to report a presentation has ended.
    static let endingLimit: TimeInterval = 2

    /// Ends Picture in Picture or full screen before the page's web view moves. `done` runs once: when the page's
    /// own state says the presentation has ended, or after `endingLimit`, with whether it ended.
    ///
    /// WebKit's completion only says the presentation UI has closed; its video layer can still be on its way back to
    /// the page, and moving the web view then breaks the layer for good (#985, #1017). The page's report of its
    /// presentation mode (`PageVideos`) is what says the layer is back, so that, not the completion, is waited for.
    @MainActor
    static func endPresentation(of tab: Tab, cancelOnFullScreen: Bool = false, then done: @escaping @MainActor (_ ended: Bool) -> Void) {
        var answered = false
        let answer: @MainActor (Bool) -> Void = { ended in
            guard !answered else { return }
            answered = true
            done(ended)
        }
        let deadline = ProcessInfo.processInfo.systemUptime + endingLimit
        @MainActor func settle() {
            guard !answered else { return }
            let state = presentation(of: tab)
            if state == .none { answer(true); return }
            // A request to borrow a PiP page expires if the page enters full screen.
            if cancelOnFullScreen && state == .fullScreen { answer(false); return }
            if ProcessInfo.processInfo.systemUptime >= deadline { answer(false) }
        }
        @MainActor func poll() {
            settle()
            guard !answered else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
        }
        #if DEBUG
        if let debugEndPresentation {
            debugEndPresentation(tab) { settle() }
            poll()
            return
        }
        #endif
        guard let webView = tab.webView else { answer(true); return }
        webView.endMediaPresentations { settle() }
        poll()
    }

    #if DEBUG
    /// Tests stand in for a page floating its video or showing it full screen, which the test host never does.
    @MainActor static var debugPresentation: ((Tab) -> Presentation)?
    /// Tests stand in for WebKit ending a presentation and say when it has.
    @MainActor static var debugEndPresentation: ((Tab, @escaping @MainActor () -> Void) -> Void)?
    #endif
}

/// The rest on a row before its page comes out beside the panel.
enum EdgePreviewHoverPolicy {
    static let dwell: TimeInterval = 0.2
    static let check: TimeInterval = 0.05
    static let movement: CGFloat = 2
    /// Off the panel this long, the page folds back.
    static let leave: TimeInterval = 0.18
    /// Out this long, a page was looked at, not passed on the way to another row.
    static let look: TimeInterval = 5

    static func rests(now: TimeInterval, since: TimeInterval, moved: Bool) -> Bool {
        !moved && now - since >= dwell
    }

    /// Whether a page put away counts as used there, for the Archive, Clear and its row's fading.
    static func wasUsed(out: TimeInterval, hadKeyboard: Bool) -> Bool { hadKeyboard || out >= look }
}

/// Where and when the screen's edge brings the sidebar out over other apps (#363).
enum EdgeSidebarLayout {
    /// How close to the screen's side the pointer has to be: pushed against it.
    static let edgeWidth: CGFloat = 2
    /// Kept clear at the screen's top and bottom corners, which are the system's hot corners.
    static let cornerReserve: CGFloat = Tokens.Space.x6
    /// How long the pointer rests against the edge before the panel comes out.
    static let dwell: TimeInterval = 0.25
    /// How long the pointer can be off the panel before it goes back.
    static let leaveDelay: TimeInterval = 0.15
    /// Room beside the card for a menu from it and its submenu.
    static let menuRoom: CGFloat = 480

    /// The panel: the visible frame's height, `width` wide against the screen's edge, never wider than the screen.
    static func frame(in visible: NSRect, width: CGFloat, onRight: Bool) -> NSRect {
        let width = min(max(width, 0), visible.width)
        return NSRect(x: onRight ? visible.maxX - width : visible.minX, y: visible.minY, width: width, height: visible.height)
    }

    /// The page's share of the screen beside the sidebar.
    static let pageShare: CGFloat = 1.0 / 3.0
    static func pageWidth(in visible: NSRect) -> CGFloat { floor(visible.width * pageShare) }

    /// The panel's width: the sidebar and its gutter, and the page and its gutters while a page is out.
    static func width(sidebar: CGFloat, page: Bool, inset: CGFloat, in visible: NSRect) -> CGFloat {
        sidebar + inset + (page ? pageWidth(in: visible) + inset * 2 : 0)
    }

    /// The panel while its new-tab bar is out (#560): the whole visible screen, so the bar centers on it as the
    /// window's bar centers on the window. The card stays where it was.
    static func newTabBarFrame(in visible: NSRect, onRight: Bool) -> NSRect {
        frame(in: visible, width: visible.width, onRight: onRight)
    }

    /// The sidebar card against the screen's edge, laid out as the window's floating sidebar, two thirds high with
    /// Shorter floating sidebar on (#732).
    static func cardFrame(in bounds: NSRect, sidebar: CGFloat, onRight: Bool,
                          short: Bool = BrowserRootView.shortFloatingSidebar) -> NSRect {
        var card = BrowserRootView.sidebarFrame(in: bounds, width: sidebar, visible: false, revealed: true, onRight: onRight, short: short)
        card.size.height = max(0, card.height)
        return card
    }

    /// The page beside the sidebar card, as tall as the card.
    static func pageFrame(in bounds: NSRect, sidebar: CGFloat, inset: CGFloat, onRight: Bool,
                          short: Bool = BrowserRootView.shortFloatingSidebar) -> NSRect {
        let width = max(0, bounds.width - sidebar - inset * 3)
        let card = cardFrame(in: bounds, sidebar: sidebar, onRight: onRight, short: short)
        return NSRect(x: onRight ? inset : sidebar + inset * 2, y: card.minY, width: width, height: card.height)
    }

    /// Against the screen's outer side edge, clear of the menu bar, a bottom Dock, the corners and other displays.
    static func opens(at point: NSPoint, screen: NSRect, visible: NSRect, onRight: Bool, screens: [NSRect]) -> Bool {
        let atEdge = onRight ? point.x >= screen.maxX - edgeWidth : point.x < screen.minX + edgeWidth
        let low = max(visible.minY, screen.minY + cornerReserve)
        let high = min(visible.maxY, screen.maxY - cornerReserve)
        guard atEdge, point.y >= low, point.y <= high else { return false }
        let beyond = NSPoint(x: onRight ? screen.maxX + 1 : screen.minX - 1, y: point.y)
        return !screens.contains { $0 != screen && $0.contains(beyond) }
    }

    /// The pointer is on the panel or just around it.
    static func keeps(at point: NSPoint, panel: NSRect) -> Bool {
        panel.insetBy(dx: -Tokens.Space.x2, dy: -Tokens.Space.x2).contains(point)
    }

    /// The Dock and Stage Manager's strip own their side of the screen: the edge never opens there.
    static func sideIsFree(onRight: Bool, dockSide: String, stageManager: Bool) -> Bool {
        let side = onRight ? "right" : "left"
        if dockSide == side { return false }
        // Stage Manager's strip is on the left, or on the right when the Dock is on the left.
        return !(stageManager && (dockSide == "left" ? "right" : "left") == side)
    }

    /// What is in front when the pointer reaches the edge.
    enum Front: Equatable {
        case anotherApp
        /// A Zigzag Mini or an installed app: Zigzag's, with no sidebar of its own (#613).
        case miniOrInstalledApp
        /// Any other Zigzag window, like a browser window, whose own sidebar does the work.
        case zigzag
    }

    /// Only over another app, a Mini or an installed app, with no mouse button down.
    static func canShow(front: Front, buttonsPressed: Bool) -> Bool {
        front != .zigzag && !buttonsPressed
    }

    /// The smallest visible strip of a window, in either direction, that puts it on a display. A window spanning
    /// displays counts on both; the one-point overlap a tiling manager leaves behind does not.
    static let minimumVisibleExtent: CGFloat = 44

    /// Whether enough of a window is on a display to count it there.
    static func isOnDisplay(windowFrame: NSRect, display: NSRect) -> Bool {
        let visible = windowFrame.intersection(display)
        return !visible.isNull && visible.width >= minimumVisibleExtent && visible.height >= minimumVisibleExtent
    }

    /// Whether a browser window is visibly on the active macOS Space and has enough of itself on the display.
    static func isOnActiveScreen(windowIsVisible: Bool, windowIsOnActiveSpace: Bool, windowFrame: NSRect,
                                 screen: NSRect) -> Bool {
        windowIsVisible && windowIsOnActiveSpace && isOnDisplay(windowFrame: windowFrame, display: screen)
    }

    /// The display whose edge the panel belongs to, captured when it opens. Keeping its geometry avoids looking a
    /// display up again by a frame that can change underneath the panel.
    struct Display: Equatable {
        let frame: NSRect
        let visibleFrame: NSRect

        init(_ screen: NSScreen) {
            frame = screen.frame
            visibleFrame = screen.visibleFrame
        }

        init(frame: NSRect, visibleFrame: NSRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
    }

    /// How long an activation change settles before it may put the panel away.
    static let focusGrace: TimeInterval = 0.12
}

/// The sidebar at the screen's edge (#363): a browser window's sidebar, over other apps.
@MainActor
final class EdgeSidebar {
    static let shared = EdgeSidebar()

    static let defaultsKey = "EdgeSidebar"
    static let onlyOnItsSpaceKey = "EdgeSidebarOnlyOnItsSpace"

    #if DEBUG
    /// The debug bridge keeps the panel out with the pointer elsewhere.
    static var debugHoldsOpen = false
    /// Where tests put the pointer, on screen. While set, rows' own hover reports, which follow the real mouse, are
    /// left out.
    static var debugPointer: NSPoint?
    /// Whether tests count the page as having the keyboard, which a test host behind other apps can't give it.
    static var debugPageHasKeyboard: Bool?
    /// Whether tests count Zigzag as the app in front, which a test host behind other apps can't.
    static var debugAppIsActive: Bool?
    /// The app the panel should give the keyboard back to, and the one it did, for tests.
    static var debugAppBeforePanel: NSRunningApplication?
    static var debugRestoredApp: NSRunningApplication?
    /// Tests record the restore instead of activating another app.
    static var debugRecordsRestore = false
    #endif

    /// The app in front, unless it's Zigzag: there is nowhere to give the keyboard back to, then.
    private static func appInFront() -> NSRunningApplication? {
        #if DEBUG
        if let app = debugAppBeforePanel { return app }
        #endif
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return app
    }

    /// Whether the page beside the panel has the keyboard.
    private func pageHasKeyboard(_ mini: MiniWindowController) -> Bool {
        #if DEBUG
        if let has = Self.debugPageHasKeyboard { return has }
        #endif
        return mini.window?.isKeyWindow == true
    }

    /// Whether the panel or its preview page has the keyboard.
    private var sidebarHasKeyboard: Bool {
        #if DEBUG
        if let has = Self.debugPageHasKeyboard { return has }
        #endif
        return preview.map(pageHasKeyboard) == true || panel?.isKeyWindow == true
    }

    private var panelHasKeyboard: Bool {
        #if DEBUG
        if let has = Self.debugPageHasKeyboard { return has }
        #endif
        return panel?.isKeyWindow == true
    }

    /// Whether a name is being typed in the panel's sidebar (a new folder's, or Rename).
    private var isNaming: Bool {
        guard let container = host?.container, let editor = panel?.firstResponder as? NSTextView, editor.isFieldEditor else { return false }
        return (editor.delegate as? NSView)?.isDescendant(of: container) == true
    }

    /// A page asking to be shown waits while the edge sidebar is out, unless its own window was clicked into or it's
    /// being closed and has a question first ("Leave this page?").
    func pageShowWaits(_ tab: Tab, for window: NSWindow?) -> Bool {
        isShowing && window?.isKeyWindow != true && !tab.comesForwardToAsk
    }

    /// Whether Zigzag is the app in front.
    private var appIsActive: Bool {
        #if DEBUG
        if let active = Self.debugAppIsActive { return active }
        #endif
        return NSApp.isActive
    }

    /// The pointer on screen: every read of it here comes through this.
    private var pointer: NSPoint {
        #if DEBUG
        if let point = Self.debugPointer { return point }
        #endif
        return NSEvent.mouseLocation
    }

    /// Off until turned on in Settings › Sidebar.
    static var isOn: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }
    /// Off until turned on in Settings › Sidebar: the edge sidebar stays available on every Space.
    static var isOnlyOnItsSpace: Bool { UserDefaults.standard.bool(forKey: onlyOnItsSpaceKey) }

    /// The last non-private browser window that was in front. When the sidebar is available on every Space and there
    /// is no browser window on this one, its sidebar is the one that comes out.
    private weak var target: BrowserWindowController?
    private var panel: EdgeSidebarPanel?
    private var host: EdgeSidebarHost?
    private(set) var isShowing = false
    /// The new-tab bar over the screen while the panel is out (#560), the window's bar, hosted here.
    private(set) var newTabBar: CommandBarController?
    /// The panel's whole window, card and the room beside it the bar opens in.
    private let barOverlay = PassthroughView()
    /// What had the keyboard before the bar: it gets it back when the bar closes.
    private weak var previousResponder: NSResponder?
    /// Whether the panel's bar is out; the panel keeps its room beside the card while it is, and until it has left.
    private var barRoom = false
    private var resignObserver: NSObjectProtocol?
    /// The bar went because another window took the keyboard, which it keeps.
    private var barLostKeyboard = false
    private var shownOnRight = false
    /// The visible frame the panel is on, and the panel's frame without a menu's room.
    private var shownVisible: NSRect = .zero
    /// The display the panel opened on, to keep a Space-only panel beside its browser window.
    private var shownDisplay: EdgeSidebarLayout.Display?
    private var cardPanelFrame: NSRect = .zero
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var dwellTimer: Timer?
    /// Reads the pointer while a Mini or an installed app is in front.
    private var ownWindowTimer: Timer?
    private var followTimer: Timer?
    /// When the pointer left the panel, while it's on its way back.
    private var leftAt: TimeInterval?
    /// Counts shows, so a slide back only orders out the panel it hid.
    private var generation = 0
    /// An activation change waiting to settle.
    private var activationWork: DispatchWorkItem?
    /// The app in front when the panel came out, to give the keyboard back to if the panel leaves while its page has
    /// it. Nil when Zigzag was already in front.
    private var appInFrontBeforePanel: NSRunningApplication?
    /// The page beside the sidebar: a docked Mini borrowing the row's page, or showing its card.
    private var preview: MiniWindowController?
    private var previewTab: Tab?
    private var previewBookmark: Bookmark?

    /// What a row or tile asks the panel to preview: its live page, or a pinned page with no page running yet.
    private enum PreviewSubject {
        case tab(Tab)
        case bookmark(Bookmark)
        /// A tab that has closed is never previewed (#1012).
        var isClosed: Bool { if case .tab(let tab) = self { tab.isClosed } else { false } }
    }
    private var previewWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    /// Whether the pending hover rest began with the pointer on the panel.
    private var hoverRestStartedOnPanel = false
    /// Counts hovers, so a rest check left from the row before can't preview it.
    private var hoverCheck = 0
    /// The window's list while the panel is out: a closed page or a space switch puts the preview away.
    private var managerToken: SignalToken?
    /// The panel's frame while a page is out.
    private var previewPanelFrame: NSRect = .zero
    /// A menu from the panel is open: the page, a window above the panel, is ordered out so it can't cover it.
    private var menuCoversPage = false
    /// After a space switch, the new space's empty page in the page's place, until a row's page comes out over it.
    private var blank: EdgeBlankPage?
    /// A page, or the empty page, is out beside the sidebar.
    private var pageIsOut: Bool { preview != nil || blank != nil }

    /// The page beside the panel, if one is out.
    var pagePreview: MiniWindowController? { preview }
    /// The empty page standing in the page's place after a space switch, for tests.
    var blankPageSpace: UUID? { blank?.spaceID }
    var blankPageWindow: NSWindow? { blank?.window }

    private init() {}

    // MARK: The switch

    /// Turns the edge on or off; off, nothing watches the pointer and the mirror goes.
    func setOn(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.defaultsKey)
        on ? start() : stop()
    }

    /// Keeps the edge sidebar on its browser window's Space and display, or leaves it available on every Space.
    func setOnlyOnItsSpace(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.onlyOnItsSpaceKey)
        cancelDwell()
        closeIfOutsideScope()
    }

    /// At launch: listens only if the switch is on.
    func startIfOn() {
        if Self.isOn { start() }
    }

    private func start() {
        guard monitor == nil else { return }
        // Mouse moves need no permission; key events would.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.moved() }
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemPutsAway() }
        })
        // A pick brings Zigzag forward, and so does anything else: the panel has done its job. A click into the
        // preview's page brings Zigzag forward too, and keeps the panel.
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.activationChanged() }
        })
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.activationChanged() }
        })
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemPutsAway() }
        })
        // Mouse moves go to Zigzag, not the global monitor, while a Mini or an installed app is in front.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watchOwnWindow() }
            })
        }
        if let key = WindowManager.shared.keyController, Self.comesOut(for: key) { target = key }
        watchOwnWindow()
    }

    /// What is in front: another app, a Mini or an installed app of Zigzag's, or another Zigzag window. A Mini docked
    /// over a page or in the panel is its window's.
    static func front(appIsActive: Bool, window: NSWindow?) -> EdgeSidebarLayout.Front {
        guard appIsActive else { return .anotherApp }
        switch window?.windowController {
        case let mini as MiniWindowController where !mini.isDockedInPage: return .miniOrInstalledApp
        case is WebAppWindowController: return .miniOrInstalledApp
        default: return .zigzag
        }
    }

    private var front: EdgeSidebarLayout.Front {
        Self.front(appIsActive: NSApp.isActive, window: NSApp.keyWindow ?? NSApp.mainWindow)
    }

    /// Reads the pointer while a Mini or an installed app is in front, whose moves the global monitor never sees.
    private func watchOwnWindow() {
        // Key windows settle after the notification that names the change.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let watches = self.monitor != nil && self.front == .miniOrInstalledApp
            if watches, self.ownWindowTimer == nil {
                let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.moved() }
                }
                timer.tolerance = 0.05
                RunLoop.main.add(timer, forMode: .common)
                self.ownWindowTimer = timer
            } else if !watches {
                self.ownWindowTimer?.invalidate()
                self.ownWindowTimer = nil
            }
        }
    }

    /// Whether a window's sidebar may come out at the edge: one of your windows, never a private one or the AI Apps
    /// window, shown or parked, which WindowManager keeps out of yours too.
    static func comesOut(for controller: BrowserWindowController) -> Bool {
        !controller.tabManager.isPrivate && WindowManager.shared.controllers.contains { $0 === controller }
    }

    /// Whether this browser window is visibly on the active Space and display.
    static func isOnActiveScreen(_ controller: BrowserWindowController, display: EdgeSidebarLayout.Display) -> Bool {
        guard let window = controller.window else { return false }
        return EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: window.isVisible, windowIsOnActiveSpace: window.isOnActiveSpace,
                                                  windowFrame: window.frame, screen: display.frame)
    }

    /// Of the eligible browser windows, the most recently focused one on this Space and display. With the Space-only
    /// switch off and no browser window here, keep the old behavior and fall back to the last focused window anywhere.
    static func chooseTarget(from windows: [BrowserWindowController], on display: EdgeSidebarLayout.Display,
                             onlyOnItsSpace: Bool,
                             mostRecent: ([BrowserWindowController]) -> BrowserWindowController?) -> BrowserWindowController? {
        let here = windows.filter { isOnActiveScreen($0, display: display) }
        if let window = mostRecent(here) { return window }
        return onlyOnItsSpace ? nil : mostRecent(windows)
    }

    private func targetForEdge(on screen: NSScreen) -> BrowserWindowController? {
        let eligible = WindowManager.shared.controllers.filter(Self.comesOut)
        return Self.chooseTarget(from: eligible, on: .init(screen), onlyOnItsSpace: Self.isOnlyOnItsSpace) {
            WindowManager.shared.mostRecentlyFocused($0)
        }
    }

    /// Another Space or a display change puts the panel away; a held one stays.
    private func systemPutsAway() {
        #if DEBUG
        if Self.debugHoldsOpen { return }
        #endif
        hide(animated: false)
    }

    /// Gives the keyboard back to the app that was in front when the panel came out. A collapse is not a request to
    /// switch to the browser window. False: there is no app to give it to.
    private func restoreAppInFront() -> Bool {
        defer { appInFrontBeforePanel = nil }
        guard let app = appInFrontBeforePanel, !app.isTerminated else { return false }
        #if DEBUG
        if Self.debugRecordsRestore {
            Self.debugRestoredApp = app
            return true
        }
        #endif
        app.activate()
        return true
    }

    /// The preview's Mini takes the keyboard a moment after a click activates Zigzag, so the verdict waits.
    private func activationChanged() {
        guard isShowing else { return }
        #if DEBUG
        if Self.debugHoldsOpen { return }
        #endif
        activationWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.activationWork = nil
                guard self.isShowing else { return }
                if self.appIsActive, self.sidebarHasKeyboard { return }
                self.hide(animated: false)
            }
        }
        activationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + EdgeSidebarLayout.focusGrace, execute: work)
    }

    private func stop() {
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        cancelDwell()
        ownWindowTimer?.invalidate()
        ownWindowTimer = nil
        hide(animated: false)
        target?.discardEdgeSidebar()
        target = nil
    }

    /// The last of your browser windows to become key; a private window's sidebar never comes out at the edge, nor
    /// the AI Apps window's.
    func noteFocused(_ controller: BrowserWindowController) {
        guard monitor != nil, Self.comesOut(for: controller), target !== controller else { return }
        hide(animated: false)
        target?.discardEdgeSidebar()
        target = controller
    }

    func windowClosed(_ controller: BrowserWindowController) {
        guard target === controller else { return }
        hide(animated: false)
        target = nil
    }

    /// The panel's window, so a menu in it can tell where it is.
    func isPanel(_ window: NSWindow?) -> Bool { window != nil && window === panel }

    // MARK: The pointer

    private func moved() {
        guard !isShowing, front != .zigzag else { return cancelDwell() }
        // The edge first: choosing a window only matters with the pointer against it.
        guard let screen = screenAtPointer(), atEdge(onRight: BrowserRootView.sidebarOnRight, screen: screen),
              targetForEdge(on: screen) != nil else { return cancelDwell() }
        guard dwellTimer == nil else { return }
        armDwellTimer()
    }

    private func armDwellTimer() {
        let timer = Timer(timeInterval: EdgeSidebarLayout.dwell, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.dwelled() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dwellTimer = timer
    }

    /// The display the pointer is on, the one whose edge can open the sidebar.
    private func screenAtPointer() -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
    }

    /// The pointer against the edge now, on a side no part of macOS uses.
    private func atEdge(onRight: Bool, screen: NSScreen) -> Bool {
        let point = pointer
        guard EdgeSidebarLayout.opens(at: point, screen: screen.frame, visible: screen.visibleFrame, onRight: onRight,
                                      screens: NSScreen.screens.map(\.frame)) else { return false }
        // Read only at the edge: the Dock's side and Stage Manager change rarely.
        let dock = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String ?? "bottom"
        let stage = CFPreferencesCopyAppValue("GloballyEnabled" as CFString, "com.apple.WindowManager" as CFString) as? Bool ?? false
        return EdgeSidebarLayout.sideIsFree(onRight: onRight, dockSide: dock, stageManager: stage)
    }

    private func cancelDwell() {
        dwellTimer?.invalidate()
        dwellTimer = nil
    }

    private func dwelled() {
        dwellTimer = nil
        guard !isShowing, let screen = screenAtPointer(), let target = targetForEdge(on: screen),
              atEdge(onRight: target.edgeSidebarOnRight, screen: screen),
              EdgeSidebarLayout.canShow(front: front, buttonsPressed: NSEvent.pressedMouseButtons != 0)
        else { return }
        show(on: .init(screen), for: target)
    }

    #if DEBUG
    /// Tests arm the dwell timer without the pointer reaching the screen's edge.
    func debugScheduleDwell() { cancelDwell(); armDwellTimer() }
    /// Whether a dwell timer is waiting to bring the panel out.
    var debugDwellPending: Bool { dwellTimer != nil }
    #endif

    /// A Space-only panel cannot outlive its browser window's place on this display.
    private func closeIfOutsideScope() {
        guard isShowing, Self.isOnlyOnItsSpace else { return }
        #if DEBUG
        if Self.debugHoldsOpen { return }
        #endif
        guard let shownDisplay, let target, Self.isOnActiveScreen(target, display: shownDisplay) else {
            hide(animated: false)
            return
        }
    }

    private func follow() {
        guard isShowing, let panel else { return }
        closeIfOutsideScope()
        guard isShowing else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A pressed button, a menu from the panel or a sheet keeps it out.
        var held = NSEvent.pressedMouseButtons != 0 || MenuPanel.current != nil
            || RunLoop.current.currentMode == .eventTracking || NSApp.modalWindow != nil
            || host?.overlay.subviews.isEmpty == false || barRoom || (panelHasKeyboard && isNaming)
        #if DEBUG
        if Self.debugHoldsOpen { held = true }
        #endif
        // The menu's room goes with the menu; the bar's room stays while the bar is out; the page's until it has folded.
        let frame = barRoom ? newTabBarFrame : pageIsOut || host?.pageShowing == true ? previewPanelFrame : cardPanelFrame
        if MenuPanel.current == nil, panel.frame != frame { panel.setFrame(frame, display: true) }
        if MenuPanel.current == nil, menuCoversPage {
            menuCoversPage = false
            preview?.layoutInDock()
            if preview == nil { blank?.window.order(.above, relativeTo: panel.windowNumber) }
        }
        // The panel gets no mouse moves with another app in front, so the preview's strip follows from here.
        let point = pointer
        preview?.pointerMoved(toScreen: point)
        let onPanel = EdgeSidebarLayout.keeps(at: point, panel: frame)
        if !onPanel, !pointerIsOnPage(point), hoverRestStartedOnPanel {
            previewWork?.cancel()
            previewWork = nil
            hoverRestStartedOnPanel = false
        }
        if held || onPanel {
            leftAt = nil
            return
        }
        guard let leftAt else { leftAt = now; return }
        if now - leftAt > EdgeSidebarLayout.leaveDelay { hide(restoringFocus: true) }
    }

    // MARK: The preview

    /// A row or tile rested on in the panel: its page comes out beside the sidebar. `bookmark`: a pinned page whose
    /// page isn't running; its saved page shows its card, never loads or wakes anything, and offers to open it. Nil,
    /// off the rows: the page goes unless the pointer is on it.
    func hover(_ tab: Tab?, bookmark: Bookmark? = nil, in controller: BrowserWindowController) {
        previewWork?.cancel()
        previewWork = nil
        hoverRestStartedOnPanel = false
        guard isShowing, target === controller else {
            closePreview(animated: false, panelStays: false)
            return
        }
        closeWork?.cancel()
        closeWork = nil
        hoverCheck += 1
        // Rows report leaving and arriving in either order: the row under the pointer counts. A row of the space just
        // left, still sliding out, is no row.
        let shown = { (tab: Tab?) in tab.flatMap { Self.isInShownSpace($0, of: controller) ? $0 : nil } }
        let shownBookmark = { (bookmark: Bookmark?) -> Bookmark? in
            guard let bookmark, Library.shared.spaceID(ofBookmark: bookmark.id) == controller.tabManager.currentSpaceID else { return nil }
            return bookmark
        }
        func subject(_ tab: Tab?, _ bookmark: Bookmark?) -> PreviewSubject? {
            if let live = tab.flatMap(shown) { return .tab(live) }
            guard let mark = shownBookmark(bookmark) else { return nil }
            if let live = controller.tabManager.bookmarkTab(for: mark.id).flatMap(shown) { return .tab(live) }
            return .bookmark(mark)
        }
        var found = subject(tab, bookmark)
        if found == nil {
            let on = subjectOnRow(at: pointer)
            found = subject(on.tab, on.bookmark)
        }
        guard let chosen = found else {
            schedulePreviewClose()
            return
        }
        switch chosen {
        case .tab(let tab):
            guard tab !== previewTab || preview == nil else { return }
            guard !tab.isPrivate, EdgeLensPolicy.previews(url: tab.url), EdgeLensPolicy.lends(tab) else {
                schedulePreviewClose(evenOnRows: true)
                return
            }
        case .bookmark(let bookmark):
            guard bookmark.id != previewBookmark?.id || preview == nil else { return }
            guard !controller.tabManager.isPrivate, EdgeLensPolicy.previews(url: bookmark.url) else {
                schedulePreviewClose(evenOnRows: true)
                return
            }
        }
        hoverRestStartedOnPanel = panel.map { EdgeSidebarLayout.keeps(at: pointer, panel: $0.frame) } ?? false
        scheduleHoverCheck(subject: chosen, in: controller, pointer: pointer,
                           since: ProcessInfo.processInfo.systemUptime, token: hoverCheck)
    }

    /// A sidebar row's own hover report, from the real mouse's tracking areas.
    func rowHovered(_ tab: Tab?, bookmark: Bookmark? = nil, in controller: BrowserWindowController) {
        #if DEBUG
        if Self.debugPointer != nil { return }
        #endif
        hover(tab, bookmark: bookmark, in: controller)
    }

    /// Esc in the panel puts the page away first.
    @discardableResult
    func dismissPreview() -> Bool {
        guard pageIsOut else { return false }
        closePreview()
        return true
    }

    #if DEBUG
    /// A row's preview without the rest or the pointer, for tests and the debug bridge.
    func previewNow(_ tab: Tab, in controller: BrowserWindowController) {
        guard isShowing, target === controller else { return }
        previewWork?.cancel()
        previewWork = nil
        hoverRestStartedOnPanel = false
        closeWork?.cancel()
        closeWork = nil
        hoverCheck += 1
        showPreview(.tab(tab), in: controller)
    }

    /// A test's activation change, which a test host behind other apps doesn't get.
    func debugActivationChanged() { activationChanged() }
    #endif

    /// A pointer crossing rows previews nothing; one that stops on a row does after a short rest.
    private func scheduleHoverCheck(subject: PreviewSubject, in controller: BrowserWindowController, pointer: NSPoint,
                                    since: TimeInterval, token: Int) {
        let work = DispatchWorkItem { [weak self, weak controller] in
            MainActor.assumeIsolated {
                guard let self, let controller, self.isShowing, self.target === controller, !subject.isClosed,
                      self.hoverCheck == token else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let point = self.pointer
                let moved = abs(point.x - pointer.x) > EdgePreviewHoverPolicy.movement
                    || abs(point.y - pointer.y) > EdgePreviewHoverPolicy.movement
                if self.hoverRestStartedOnPanel {
                    let onPanel = self.panel.map { EdgeSidebarLayout.keeps(at: point, panel: $0.frame) } ?? false
                    let onRow = self.subjectOnRow(at: point)
                    let sameSubject: Bool
                    switch subject {
                    case .tab(let expected):
                        sameSubject = onRow.tab === expected
                    case .bookmark(let expected):
                        sameSubject = onRow.bookmark?.id == expected.id
                    }
                    guard onPanel || self.pointerIsOnPage(point), sameSubject else {
                        self.previewWork = nil
                        self.hoverRestStartedOnPanel = false
                        return
                    }
                }
                if EdgePreviewHoverPolicy.rests(now: now, since: since, moved: moved) {
                    self.previewWork = nil
                    self.hoverRestStartedOnPanel = false
                    self.showPreview(subject, in: controller)
                } else {
                    self.scheduleHoverCheck(subject: subject, in: controller, pointer: point, since: moved ? now : since,
                                            token: token)
                }
            }
        }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + EdgePreviewHoverPolicy.check, execute: work)
    }

    /// The row's page in a docked Mini beside the sidebar, folding in over the page before it. A page that isn't
    /// running shows its card instead, and stays asleep; so does one a rest can't show without touching its media
    /// (`EdgeLensPolicy.showsLivePage`). A pinned page with no page running shows its saved title and
    /// address, and opens from its card or the preview's Open button.
    private func showPreview(_ subject: PreviewSubject, in controller: BrowserWindowController) {
        guard isShowing, !menuCoversPage, !barRoom, let panel, let host else { return }
        let tab: Tab?
        let bookmark: Bookmark?
        let live: Bool
        switch subject {
        case .tab(let page):
            guard !page.isClosed, !page.isPrivate, EdgeLensPolicy.previews(url: page.url),
                  Self.isInShownSpace(page, of: controller), preview?.tab !== page else { return }
            tab = page
            bookmark = nil
            live = EdgeLensPolicy.showsLivePage(page)
        case .bookmark(let page):
            guard !controller.tabManager.isPrivate, EdgeLensPolicy.previews(url: page.url),
                  Library.shared.spaceID(ofBookmark: page.id) == controller.tabManager.currentSpaceID,
                  previewBookmark?.id != page.id || preview == nil else { return }
            tab = nil
            bookmark = page
            live = false
        }
        let previous = preview
        // The panel takes its full width first, so the page is laid out once at its final size.
        let sidebar = controller.edgeSidebarWidth
        let wide = EdgeSidebarLayout.width(sidebar: sidebar, page: true, inset: host.inset, in: shownVisible)
        previewPanelFrame = EdgeSidebarLayout.frame(in: shownVisible, width: wide, onRight: shownOnRight)
        host.cardWidth = sidebar
        host.pageShowing = true
        panel.setFrame(previewPanelFrame, display: true)
        host.layoutSubtreeIfNeeded()
        let opened: MiniWindowController?
        if let tab {
            opened = MiniWindowController.openPreview(of: tab, from: controller, dockedIn: self,
                                                      reveal: false, deferPage: !live)
        } else if let bookmark {
            opened = MiniWindowController.openPreview(of: bookmark, from: controller, dockedIn: self, reveal: false)
        } else {
            opened = nil
        }
        guard let mini = opened else {
            if previous == nil, blank == nil { narrowPanel() }
            return
        }
        if !live {
            // The card is the page's place, so a click on it wakes the page there, in the panel. Resting on it still
            // never wakes anything; only a click does.
            mini.showAsleepCard { [weak mini] in mini?.takeFocusForPage() }
        }
        mini.onInPageMiniClosed = { [weak self, weak mini] in self?.previewClosed(mini) }
        mini.onInPageMiniDetached = { [weak self, weak mini] in self?.previewDetached(mini) }
        preview = mini
        previewTab = mini.tab
        previewBookmark = bookmark
        mini.layoutInDock(force: true)
        mini.revealDockedPage(fromRight: shownOnRight) { [weak self, weak previous, weak mini] in
            // The page before, or the empty page, stays under the fold until it is covered.
            if let self, let mini, self.preview === mini {
                self.blank?.close()
                self.blank = nil
            }
            guard let previous else { return }
            previous.onInPageMiniClosed = nil
            previous.onInPageMiniDetached = nil
            if previous.isLeavingDock {
                previous.endBorrowingNow()
            } else {
                previous.closeInPage(focusBack: self?.pageHasKeyboard(previous) == true, animated: false)
            }
        }
    }

    /// The page folds back a moment after the pointer leaves the panel, and only then: a page outlives the rows, not the
    /// panel. `evenOnRows`: the row under the pointer has no page to show, so the pointer being on a row is not a reason
    /// to keep one out.
    private func schedulePreviewClose(evenOnRows: Bool = false) {
        closeWork?.cancel()
        closeWork = nil
        guard pageIsOut else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.closeWork = nil
                let point = self.pointer
                // The panel's own leave rule has the last word: the page stays out while the pointer is anywhere on the
                // panel, and goes with it. A gap between rows, a slow crossing, a hand reaching for Downloads — none of
                // them is leaving.
                let kept = !evenOnRows && (self.panel.map { EdgeSidebarLayout.keeps(at: point, panel: $0.frame) } ?? false)
                guard EdgeHoverRouting.closesAfterNilHover(pointerOverRows: !evenOnRows && self.rowNear(point) != nil,
                                                           pointerOverPreview: self.pointerIsOnPage(point),
                                                           pointerOnPanel: kept) else { return }
                self.closePreview()
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + EdgePreviewHoverPolicy.leave, execute: work)
    }

    /// Whether the point is on the page beside the sidebar.
    private func pointerIsOnPage(_ point: NSPoint) -> Bool {
        if preview?.window?.frame.contains(point) == true { return true }
        guard let panel, let host, host.pageShowing else { return false }
        return panel.convertToScreen(host.convert(host.pageFrame, to: nil)).contains(point)
    }

    /// The tab row in the panel at a point on screen, or within a row's gap of it, so the gap between two rows counts.
    private func rowNear(_ point: NSPoint) -> TabRowView? {
        guard isShowing, let panel, let host, let container = host.container, panel.frame.contains(point) else { return nil }
        let inWindow = panel.convertPoint(fromScreen: point)
        guard host.cardFrame.contains(host.convert(inWindow, from: nil)) else { return nil }
        let reach = Tokens.Sidebar.rowGap + 1
        for dy in [0, reach, -reach] {
            let probe = NSPoint(x: inWindow.x, y: inWindow.y + dy)
            var view = host.hitTest(host.superview?.convert(probe, from: nil) ?? probe)
            while let current = view, current !== container {
                if let row = current as? TabRowView { return row }
                view = current.superview
            }
        }
        return nil
    }

    /// The page or pinned page of the tab rows or tiles right under a point on screen: a split's or tile group's
    /// part, or its own; a pinned page without a live tab comes back as its bookmark.
    private func subjectOnRow(at point: NSPoint) -> (tab: Tab?, bookmark: Bookmark?) {
        guard let panel, let host, panel.frame.contains(point) else { return (nil, nil) }
        let inWindow = panel.convertPoint(fromScreen: point)
        var view = host.hitTest(host.superview?.convert(inWindow, from: nil) ?? inWindow)
        while let current = view, current !== host {
            if let row = current as? TabRowView {
                let subject = row.hoverSubject(at: row.convert(inWindow, from: nil))
                if subject.tab != nil || subject.bookmark != nil { return subject }
            }
            if let tile = current as? FavoriteTile, let page = tile.page(at: tile.convert(inWindow, from: nil)) {
                if let tab = target?.tabManager.bookmarkTab(for: page.id) { return (tab, nil) }
                return (nil, page)
            }
            view = current.superview
        }
        return (nil, nil)
    }

    /// Puts the page away; the panel narrows to the sidebar and stays out. `animated`: the page folds back first.
    /// `panelStays`: a page with the keyboard hands it to the panel, not to the browser window behind.
    private func closePreview(animated: Bool = true, panelStays: Bool = true) {
        previewWork?.cancel()
        previewWork = nil
        hoverRestStartedOnPanel = false
        closeWork?.cancel()
        closeWork = nil
        if let blank {
            blank.close()
            self.blank = nil
            if preview == nil { narrowPanel() }
        }
        guard let mini = preview else { return }
        preview = nil
        previewTab = nil
        previewBookmark = nil
        // A Mini already leaving may have lost its fade's completion. Finish it here, so the page goes back to its
        // tab rather than staying lent to a window that can no longer be closed.
        if mini.isLeavingDock {
            mini.endBorrowingNow()
            narrowPanel()
            return
        }
        let focusBack = panelStays && pageHasKeyboard(mini)
        if animated {
            mini.closeInPage(focusBack: focusBack, animated: true)
        } else {
            mini.onInPageMiniClosed = nil
            mini.onInPageMiniDetached = nil
            mini.closeInPage(focusBack: focusBack, animated: false)
            narrowPanel()
        }
    }

    /// The preview closed itself (Esc, its close button, Open in Zigzag) or finished folding away.
    private func previewClosed(_ closing: MiniWindowController?) {
        if let closing, let preview, preview !== closing { return }
        // A page that went before the switch never takes the empty page's room away.
        if closing != nil, preview == nil, blank != nil { return }
        let movedOut = preview?.pageMovedOut == true
        preview = nil
        previewTab = nil
        previewBookmark = nil
        narrowPanel()
        if movedOut { hide(animated: false) }
    }

    /// Expand took the page into a window of its own: the panel's job is done.
    private func previewDetached(_ closing: MiniWindowController?) {
        if let closing, let preview, preview !== closing { return }
        preview = nil
        previewTab = nil
        previewBookmark = nil
        narrowPanel()
        hide(animated: false)
    }

    private func narrowPanel() {
        previewPanelFrame = .zero
        guard isShowing, let host, let panel else { return }
        host.pageShowing = false
        if let target { host.cardWidth = target.edgeSidebarWidth }
        panel.setFrame(barRoom ? newTabBarFrame : cardPanelFrame, display: true)
    }

    /// The space's empty page in the page's place, put there before the page leaves so nothing shows through.
    private func showBlankPage(of space: SpaceInfo) {
        guard isShowing, let panel, let host, host.pageShowing else { return }
        let page = blank ?? EdgeBlankPage()
        page.show(space, at: panel.convertToScreen(host.convert(host.pageFrame, to: nil)), over: panel,
                  covered: menuCoversPage)
        blank = page
    }

    /// A tab of the space the panel's list shows; a favorite belongs to every space.
    private static func isInShownSpace(_ tab: Tab, of controller: BrowserWindowController) -> Bool {
        tab.isFavorite || tab.spaceID == controller.tabManager.currentSpaceID
    }

    private func managerChanged(_ change: TabManager.Change) {
        if change == .space {
            // The row it came from is no longer on screen: its page goes back to its tab at once, and a rest begun on
            // a row of the space left never brings that row's page out. The sidebar stays, and so does the page's
            // place: the new space's empty page stands in it until a row's page comes out over it.
            hoverCheck += 1
            previewWork?.cancel()
            previewWork = nil
            hoverRestStartedOnPanel = false
            closeWork?.cancel()
            closeWork = nil
            let wasOut = blank != nil || preview.map { !$0.isLeavingDock } == true
            if wasOut, let target, let space = Library.shared.space(target.tabManager.currentSpaceID) { showBlankPage(of: space) }
            if let mini = preview {
                preview = nil
                previewTab = nil
                previewBookmark = nil
                if !mini.isLeavingDock {
                    mini.onInPageMiniClosed = nil
                    mini.onInPageMiniDetached = nil
                    mini.closeInPage(focusBack: pageHasKeyboard(mini), animated: false)
                }
            }
            // A page still folding back goes home now too, rather than showing through the switch.
            for mini in MiniWindowController.all where mini.isLeavingDock && mini.isDocked(in: self) { mini.endBorrowingNow() }
            if blank == nil { narrowPanel() }
            return
        }
        guard change == .structure, preview != nil else { return }
        if previewTab?.isClosed == true { closePreview(animated: false); return }
        if let mark = previewBookmark,
           Library.shared.bookmark(mark.id) == nil
            || Library.shared.spaceID(ofBookmark: mark.id) != target?.tabManager.currentSpaceID {
            closePreview(animated: false)
        }
    }

    // MARK: The panel

    func show(on display: EdgeSidebarLayout.Display, for target: BrowserWindowController) {
        managerToken?.cancel()
        managerToken = nil
        cancelDwell()
        activationWork?.cancel()
        activationWork = nil
        followTimer?.invalidate()
        followTimer = nil
        hoverRestStartedOnPanel = false
        let visible = display.visibleFrame
        if self.target !== target { self.target?.discardEdgeSidebar() }
        self.target = target
        let container = target.prepareEdgeSidebar()
        let onRight = target.edgeSidebarOnRight
        let panel = panel ?? makePanel()
        guard let host else { return }
        closePreview(animated: false, panelStays: false)
        host.pageShowing = false
        managerToken = target.tabManager.changed.observe { [weak self] change in
            MainActor.assumeIsolated { self?.managerChanged(change) }
        }
        host.onRight = onRight
        host.cardWidth = target.edgeSidebarWidth
        host.set(container)
        generation += 1
        cardPanelFrame = EdgeSidebarLayout.frame(in: visible, width: host.cardWidth + host.inset, onRight: onRight)
        shownVisible = visible
        shownDisplay = display
        panel.setFrame(cardPanelFrame, display: true)
        host.placeCard()
        if !isShowing {
            // The panel comes out under the app you're in, not over it. Remember that app, so the panel can leave the
            // keyboard with it rather than handing it to the browser window when it goes.
            appInFrontBeforePanel = Self.appInFront()
        }
        isShowing = true
        shownOnRight = onRight
        leftAt = nil
        // The keyboard stays with the app in front until the panel is clicked.
        panel.orderFrontRegardless()
        let card = host.cardFrame
        Tokens.Motion.withoutAnimation { container.frame = card }
        container.sidebar.setVisibleForPrefetch(true)
        container.sidebar.refreshVisibleIconPrefetch()
        Tokens.Motion.slide(container, fromOffsetX: (onRight ? 1 : -1) * (card.width + host.inset), curve: Tokens.Motion.edgeSlide)
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        followTimer = timer
    }

    /// Puts the panel away; without the slide when Zigzag is coming forward. `restoringFocus`: the person closed the
    /// panel rather than picking something that should bring the browser forward.
    func hide(animated: Bool = true, restoringFocus: Bool = false) {
        cancelDwell()
        // Before the page closes: closing it while Zigzag is active would bring the browser window forward.
        var restores = false
        if restoringFocus, sidebarHasKeyboard {
            // The other app is only in front a moment later. The panel holds the page's keyboard until then, or the
            // page's window would hand it to the browser window as it closes and bring that forward (#1015).
            if preview.map(pageHasKeyboard) == true { dockFocusPage() }
            restores = restoreAppInFront()
        }
        appInFrontBeforePanel = nil
        followTimer?.invalidate()
        followTimer = nil
        activationWork?.cancel()
        activationWork = nil
        managerToken?.cancel()
        managerToken = nil
        menuCoversPage = false
        closePreview(animated: false, panelStays: false)
        guard isShowing, let panel else { return }
        // A name typed so far is kept, as when a click elsewhere ends it.
        if isNaming { panel.makeFirstResponder(nil) }
        if panel.isVisible { ComingForward.edgeWentAway() }
        isShowing = false
        // The panel keeps its sidebar attached and receives library changes while ordered out.
        host?.container?.sidebar.setVisibleForPrefetch(false)
        shownDisplay = nil
        // The bar is the panel's while it's out: it goes with it, never left open behind (#560).
        newTabBar?.dismiss(restoringFocus: false)
        barRoom = false
        previousResponder = nil
        generation += 1
        if MenuPanel.current?.window === panel { MenuPanel.current?.close(animated: false) }
        // A sheet, editor or the downloads list open in the panel goes with it, never left for its next time out.
        host?.overlay.subviews.forEach { ($0 as? FormSheet)?.close(); ($0 as? SpaceEditorPanel)?.close() }
        host?.overlay.subviews.forEach { $0.removeFromSuperview() }
        if DownloadsPanel.isOpen(in: panel) { DownloadsPanel.closeCurrent() }
        if MiniListPanel.isOpen(in: panel) { MiniListPanel.closeCurrent() }
        guard animated, let host, let container = host.container else { panel.orderOut(nil); return }
        let card = host.cardFrame
        let out = card.offsetBy(dx: (shownOnRight ? 1 : -1) * (card.width + host.inset), dy: 0)
        Tokens.Motion.withoutAnimation { container.frame = out }
        let slide = Tokens.Motion.slide(container, fromOffsetX: card.minX - out.minX, curve: Tokens.Motion.edgeTuck)
        // With no slide, a panel giving the keyboard back still waits, empty, for the other app to come to the front.
        let duration = restores ? max(slide, EdgeSidebarLayout.focusGrace) : slide
        guard duration > 0 else { panel.orderOut(nil); return }
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == current else { return }
                self.panel?.orderOut(nil)
            }
        }
    }

    /// A menu is opening in the panel: it widens on the inner side, the card staying put, so the menu isn't cut off.
    func makeRoomForMenu() {
        guard isShowing, let panel else { return }
        let width = max(cardPanelFrame.width + EdgeSidebarLayout.menuRoom, previewPanelFrame.width,
                        barRoom ? newTabBarFrame.width : 0)
        panel.setFrame(EdgeSidebarLayout.frame(in: shownVisible, width: width, onRight: shownOnRight), display: true)
        menuCoversPage = true
        preview?.layoutInDock()
        blank?.window.orderOut(nil)
    }

    /// Downloads from the panel: the list in the panel's window, over the mirror's lane, not in the window behind.
    func showDownloads(from anchor: NSView, in controller: BrowserWindowController) {
        guard isShowing, let host, let target else { return }
        // The rows' edges in the card, as in the window.
        DownloadsPanel.show(from: anchor, in: controller, host: host, lane: host.cardFrame.insetBy(dx: Tokens.Sidebar.edge, dy: 0),
                            receding: target.edgeSidebar.map { [$0.list] } ?? [])
    }

    /// The open Minis from the panel, as Downloads: over the mirror's lane in the panel's window.
    func showMinis(from anchor: NSView, in controller: BrowserWindowController) {
        guard isShowing, let host, let target else { return }
        MiniListPanel.show(from: anchor, in: controller, host: host, lane: host.cardFrame.insetBy(dx: Tokens.Sidebar.edge, dy: 0),
                           receding: target.edgeSidebar.map { [$0.list] } ?? [])
    }

    /// ⌘T in the panel: the same place the + menu's New Tab goes (#560); again, the bar goes, as in the window.
    func newTab() {
        if let newTabBar, newTabBar.isVisible { newTabBar.dismiss(); return }
        target?.listNewTab()
    }

    /// New Tab's bar over the screen, in the panel (#560): the window's own bar, hosted here, so the window behind
    /// stays behind. It opens in the space the panel shows and gives the panel the keyboard back when it closes.
    func showNewTabBar() {
        guard isShowing, target != nil else { return }
        let bar = newTabBar ?? CommandBarController(host: self)
        newTabBar = bar
        // The panel's window has no page behind the bar, so its glass shows the desktop.
        bar.showsDesktop = true
        barRoom = true
        barLostKeyboard = false
        bar.show(mode: .newTab)
    }

    /// The panel's frame while the bar is out: the whole visible screen (`EdgeSidebarLayout.newTabBarFrame`).
    private var newTabBarFrame: NSRect {
        guard host != nil else { return cardPanelFrame }
        return EdgeSidebarLayout.newTabBarFrame(in: shownVisible, onRight: shownOnRight)
    }

    /// Menu bar actions done where they are, the panel's list showing what they did. Every other one is done in the
    /// window, which comes forward, as for a menu item picked in the panel.
    static let actsInPanel: Set<Selector> = [
        #selector(BrowserWindowController.closeTab(_:)), #selector(BrowserWindowController.closeOtherTabs(_:)),
        #selector(BrowserWindowController.reloadPage(_:)), #selector(BrowserWindowController.reloadPageFromOrigin(_:)),
        #selector(BrowserWindowController.stopLoading(_:)), #selector(BrowserWindowController.nextSpace(_:)),
        #selector(BrowserWindowController.previousSpace(_:)), #selector(BrowserWindowController.selectSpaceByNumber(_:)),
    ]

    /// A menu bar shortcut pressed in the panel or in its page. `own` answers first: the panel's views, or the page's
    /// window and its Mini. The browser's own keys (`BrowserWindow.browserActions`) then go to the browser, as in its
    /// window, and to the app after that. False: the keys are left to the panel.
    func performKeyEquivalent(_ event: NSEvent, own: [NSResponder]) -> Bool {
        guard isShowing, let target, let item = BrowserWindow.menuItem(for: event, in: NSApp.mainMenu),
              let action = item.action else { return false }
        if let answer = own.first(where: { $0.responds(to: action) }) {
            if Self.validates(answer, item) { NSApp.sendAction(action, to: answer, from: item) }
            return true
        }
        // New Tab opens its bar over this screen, whatever keys it has.
        if action == #selector(BrowserWindowController.newTab(_:)) { newTab(); return true }
        guard BrowserWindow.browserActions.contains(NSStringFromSelector(action)) else { return false }
        if target.responds(to: action) {
            if target.validateMenuItem(item) {
                if !Self.actsInPanel.contains(action) { target.bringForwardForEdge() }
                NSApp.sendAction(action, to: target, from: item)
            }
            return true
        }
        guard let app = [NSApp.delegate as AnyObject?, NSApp].compactMap({ $0 as? NSObject }).first(where: { $0.responds(to: action) })
        else { return false }
        if Self.validates(app, item) { NSApp.sendAction(action, to: app, from: item) }
        return true
    }

    /// ⌘Z and ⇧⌘Z in the panel: the browser's undo for its sidebar.
    fileprivate func undo(redo: Bool) -> Bool {
        guard isShowing, let undo = target?.sidebarUndo, redo ? undo.canRedo : undo.canUndo else { return false }
        redo ? undo.redo() : undo.undo()
        return true
    }

    /// The responders a window's keys reach before the browser: its first responder up through its views, and with
    /// `viewsOnly` false the window and its controller too.
    static func responders(of window: NSWindow, viewsOnly: Bool) -> [NSResponder] {
        var found: [NSResponder] = []
        var responder = window.firstResponder
        while let current = responder, current !== window {
            found.append(current)
            responder = current.nextResponder
        }
        if !viewsOnly {
            found.append(window)
            if let controller = window.windowController { found.append(controller) }
        }
        return found
    }

    private static func validates(_ responder: AnyObject, _ item: NSMenuItem) -> Bool {
        if let validating = responder as? NSMenuItemValidation { return validating.validateMenuItem(item) }
        if let validating = responder as? NSUserInterfaceValidations { return validating.validateUserInterfaceItem(item) }
        return true
    }

    /// A menu item picked in the panel: the window comes forward with its sidebar out, where the item acts.
    func chose() {
        guard let target else { return }
        target.bringForwardForEdge()
        target.revealSidebarForEdge()
    }

    /// Where a sheet belongs while the panel is in use: over the panel, above its cards, not in the window behind.
    var sheetHost: NSView? { isShowing ? host?.overlay : nil }

    /// The panel's space name, where an editor opens when a menu bar command started it.
    var headerView: NSView? { isShowing ? target?.edgeSidebar?.list.headerView : nil }

    /// A sideways scroll over the panel's sidebar changes space, as in the window.
    private func intercept(_ event: NSEvent) -> Bool {
        guard event.type == .scrollWheel, isShowing, let host, let container = host.container else { return false }
        let point = host.convert(event.locationInWindow, from: nil)
        guard host.cardFrame.contains(point), host.hitTest(point)?.isDescendant(of: container) == true else { return false }
        return container.sidebar.handleSwipe(event)
    }

    private func makePanel() -> EdgeSidebarPanel {
        let panel = EdgeSidebarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Over other apps and full-screen apps, on every Space, out of Stage Manager and ⌘`.
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setSeeThrough(shadow: false)
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // ⌘H hides Zigzag's windows, not the way back to them.
        panel.canHide = false
        panel.eventInterceptor = { [weak self] event in self?.intercept(event) ?? false }
        let host = EdgeSidebarHost()
        panel.contentView = host
        // The bar's layer over the whole panel: the card and the room beside it it opens in (#560).
        barOverlay.frame = host.bounds
        barOverlay.autoresizingMask = [.width, .height]
        host.addSubview(barOverlay)
        // Another window or app taking the keyboard puts the bar away, as a click beside it does.
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let bar = self.newTabBar, bar.isVisible else { return }
                // The keyboard stays where it went.
                self.barLostKeyboard = true
                bar.dismiss(restoringFocus: false)
            }
        }
        self.host = host
        self.panel = panel
        return panel
    }
}

/// The edge sidebar's panel: over another app without taking the front or the keyboard; a click in it takes the keyboard.
final class EdgeSidebarPanel: NSPanel {
    override var canBecomeKey: Bool { ZigzagApplication.panelMayTakeKeyboard }
    override var canBecomeMain: Bool { false }
    var eventInterceptor: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown { takeKeyboardForClick() }
        if eventInterceptor?(event) == true { return }
        // Esc puts the page away, then the panel, unless a field is being edited.
        if event.type == .keyDown, event.keyCode == 53, !(firstResponder is NSTextView), MenuPanel.current == nil {
            if EdgeSidebar.shared.dismissPreview() { return }
            EdgeSidebar.shared.hide(restoringFocus: true)
            return
        }
        super.sendEvent(event)
    }

    func takeKeyboardForClick() {
        if !isKeyWindow { makeKey() }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Vim keys (Settings › Tabs) come before the menu bar: with New Tab's bar out, ⌃J and ⌃K step its list.
        if EdgeSidebar.shared.newTabBar?.handleVimKey(event) == true { return true }
        // What was last done in the sidebar, as in the window. A name being typed keeps its own undo.
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if Shortcuts.latinKey(of: event) == "z", mods == .command || mods == [.command, .shift],
           !(firstResponder is NSText), EdgeSidebar.shared.undo(redo: mods.contains(.shift)) { return true }
        // A nonactivating panel gets no key equivalents from the menu bar by itself: the rest are routed here.
        if EdgeSidebar.shared.performKeyEquivalent(event, own: EdgeSidebar.responders(of: self, viewsOnly: true)) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// The panel's content: the floating sidebar card, set off the screen's edge as it is from a window's.
final class EdgeSidebarHost: NSView {
    private(set) weak var container: SidebarContainer?
    let inset = Tokens.Metric.cardInset
    var onRight = false { didSet { placeCard() } }
    var cardWidth: CGFloat = 0 { didSet { placeCard() } }
    /// A page is out beside the card.
    var pageShowing = false
    /// The card as a place for sheets and editors: they open here, over it, not in the browser behind.
    let overlay = PassthroughView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        overlay.wantsLayer = true
        overlay.layer?.cornerRadius = Tokens.Radius.card
        overlay.layer?.cornerCurve = .continuous
        overlay.layer?.masksToBounds = true
        addSubview(overlay)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// The room beside the card: where a page comes out, and where the new-tab bar opens (#560).
    var roomFrame: NSRect {
        EdgeSidebarLayout.pageFrame(in: bounds, sidebar: cardWidth, inset: inset, onRight: onRight)
    }

    /// The page's place beside the card.
    var pageFrame: NSRect {
        pageShowing ? roomFrame : .zero
    }

    /// Against the screen's edge, whatever room beside it a menu has.
    var cardFrame: NSRect {
        EdgeSidebarLayout.cardFrame(in: bounds, sidebar: cardWidth, onRight: onRight)
    }

    func set(_ container: SidebarContainer) {
        if self.container !== container {
            self.container?.removeFromSuperview()
            self.container = container
            container.autoresizingMask = []
        }
        if container.superview !== self { addSubview(container, positioned: .below, relativeTo: overlay) }
        placeCard()
    }

    func placeCard() {
        container?.frame = cardFrame
        // Sheets and editors over the panel are centered on the card, their dim inside its corners.
        overlay.frame = cardFrame
    }

    override func layout() {
        super.layout()
        placeCard()
    }

    /// A click beside the card puts the panel away; the gutter by a page that is out is part of the panel.
    override func mouseDown(with event: NSEvent) {
        if container?.frame.contains(convert(event.locationInWindow, from: nil)) != true {
            if pageShowing { return }
            EdgeSidebar.shared.hide(restoringFocus: true)
            return
        }
        super.mouseDown(with: event)
    }
}

extension EdgeSidebar: MiniDockHosting {
    var dockParentWindow: NSWindow? { panel }
    var dockPageView: NSView { host ?? panel?.contentView ?? NSView() }
    var dockPageFrame: NSRect { host?.pageFrame ?? .zero }
    /// The page is its own pill beside the sidebar, floor to ceiling.
    func dockCardFrame(in page: NSRect) -> NSRect { page }
    var dockCardRadius: CGFloat { Tokens.Radius.large }
    var dockCardColor: NSColor? { Tokens.Color.cardBackground }
    var dockHasShadow: Bool { true }
    var dockSlidesPage: Bool { true }
    var dockFollowsParentLevel: Bool { true }
    var dockPageOnRight: Bool { shownOnRight }
    var dockIsCovered: Bool { !isShowing || host?.pageShowing != true || menuCoversPage }
    var dockIsFullScreen: Bool { false }

    /// No page behind it to dim.
    func dockShowDim(owner: AnyObject, onClick: @escaping () -> Void) -> MiniPeekDimView? { nil }
    func dockHideDim(owner: AnyObject) {}
    /// The panel keeps the keyboard while it stays out.
    func dockFocusPage() {
        guard isShowing, let panel else { return }
        panel.makeKey()
    }
}

/// The empty page's window takes its clicks for the panel and brings nothing forward, like the panel's own room.
final class EdgeBlankPageWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            (parent as? EdgeSidebarPanel)?.takeKeyboardForClick()
            return
        case .leftMouseUp, .rightMouseUp, .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
             .otherMouseDragged, .scrollWheel:
            return
        default:
            super.sendEvent(event)
        }
    }
}

/// The page's place beside the sidebar after a space switch: the new space's empty page, its color or picture and the
/// wordmark, as a window shows a space with no tab. A window of its own above the panel, like the page's, so a row's
/// page folds in over it. Over a page rather than the window's frame, it wears the edge sidebar's own glass and color.
final class EdgeBlankPage {
    let window: NSWindow
    private let frost = NSVisualEffectView()
    private var liquidGlass: NSView?
    private let tint = CALayer()
    private let backdrop = EmptyPageBackdrop()
    private let mark = EmptySpaceMark()
    private(set) var spaceID: UUID?

    init() {
        let window = EdgeBlankPageWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        // Never wholly clear while it casts a shadow, or the window server redraws it every frame.
        window.backgroundColor = NSWindow.seeThroughBackground
        window.hasShadow = true
        // The panel under it is clear here, so the empty page itself takes the click.
        window.ignoresMouseEvents = false
        window.hidesOnDeactivate = false
        window.canHide = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        window.isExcludedFromWindowsMenu = true
        let content = NSView()
        content.wantsLayer = true
        content.layer?.cornerRadius = Tokens.Radius.large
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        frost.blendingMode = .behindWindow
        frost.material = .sidebar
        frost.state = .active
        frost.isHidden = true
        content.addSubview(frost)
        let tinted = NSView()
        tinted.wantsLayer = true
        tinted.layer?.addSublayer(tint)
        tint.actions = ["backgroundColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
        content.addSubview(tinted)
        self.tinted = tinted
        content.addSubview(backdrop)
        content.addSubview(mark)
        window.contentView = content
        backdrop.onPictureChange = { [weak mark] shown in mark?.onPicture = shown }
        backdrop.isActive = true
        self.window = window
    }

    private var tinted: NSView?

    /// The space's color over glass as the edge sidebar's card lays it (`SidebarContainer`): Liquid Glass where the
    /// window's glass is clear, the frosting where it's see-through otherwise, its solid color where it's neither.
    private func dressGround(for space: SpaceInfo, in bounds: NSRect) {
        let colors = SpaceFrameView.frameColors(of: space, isPrivate: false)
        let isGlass = !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            && !(SpaceInfo.hasClearGlass && ProcessInfo.processInfo.isLowPowerModeEnabled)
        let liquid = isGlass && SpaceInfo.hasClearGlass && colors.clear && space.usesClearGlass
        var color = colors.color.cgColor
        let look = window.contentView?.effectiveAppearance ?? space.windowAppearance
        look.performAsCurrentDrawingAppearance { color = colors.color.cgColor }
        let cover = look.isDark ? Tokens.Frame.floatingCoverDark : Tokens.Frame.floatingCover
        if isGlass, color.alpha > 0 { color = color.copy(alpha: SidebarContainer.floatingAlpha(of: color.alpha, cover: cover)) ?? color }
        if #available(macOS 26.0, *), liquid {
            let glass = liquidGlass as? NSGlassEffectView ?? {
                let made = NSGlassEffectView()
                made.style = .regular
                made.cornerRadius = 0
                window.contentView?.addSubview(made, positioned: .below, relativeTo: tinted)
                liquidGlass = made
                return made
            }()
            glass.isHidden = false
            glass.frame = bounds
        } else {
            liquidGlass?.isHidden = true
        }
        frost.isHidden = liquid || (!isGlass && color.alpha > 0.99)
        frost.frame = bounds
        tinted?.frame = bounds
        Tokens.Motion.withoutAnimation {
            tint.frame = bounds
            tint.backgroundColor = color
        }
    }

    func show(_ space: SpaceInfo, at frame: NSRect, over parent: NSWindow, covered: Bool) {
        spaceID = space.id
        let kept = Library.shared.space(space.id) ?? space
        backdrop.isActive = true
        backdrop.show(ground: EmptyPage.ground(for: kept, isPrivate: false),
                      picture: EmptyPage.picture(for: kept, isPrivate: false), animated: false)
        mark.onGlass = EmptyPage.onGlass(for: kept, isPrivate: false)
        window.appearance = kept.windowAppearance
        window.level = parent.level
        window.setFrame(frame, display: false)
        let bounds = NSRect(origin: .zero, size: frame.size)
        dressGround(for: kept, in: bounds)
        backdrop.frame = bounds
        let size = EmptySpaceMark.size
        mark.frame = NSRect(x: round(bounds.midX - size.width / 2), y: round(bounds.midY - size.height / 2),
                            width: size.width, height: size.height)
        if window.parent !== parent { parent.addChildWindow(window, ordered: .above) }
        if covered { window.orderOut(nil) } else { window.order(.above, relativeTo: parent.windowNumber) }
        window.display()
        window.invalidateShadow()
    }

    func close() {
        backdrop.isActive = false
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
        spaceID = nil
    }
}

/// Over the preview's room while the row's page isn't running: its name and why, on the card's own ground.
final class EdgeAsleepPageView: NSView {
    private let ground = ColorView(color: Tokens.Color.cardBackground)
    private let icon = NSImageView()
    private let title = Label("", font: Tokens.Font.title(), color: Tokens.Color.textPrimary)
    private let note = Label("", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    /// What the card says, for tests.
    private(set) var shownTitle = ""
    private(set) var shownNote = ""
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        icon.contentTintColor = Tokens.Color.textTertiary
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.alignment = .center
        title.lineBreakMode = .byTruncatingTail
        note.alignment = .center
        note.usesSingleLineMode = false
        note.maximumNumberOfLines = 3
        note.lineBreakMode = .byWordWrapping
        [ground, icon, title, note].forEach(addSubview)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// The page is behind another app when it's clicked: the first click counts, anywhere on the card.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { onClick != nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit != nil && onClick != nil ? self : hit
    }

    override func mouseDown(with event: NSEvent) {
        guard let onClick else { return super.mouseDown(with: event) }
        onClick()
    }

    /// The row's name and why its page isn't running, or that its video is in Picture in Picture. Reads the tab only;
    /// never wakes it.
    func show(tab: Tab) {
        shownTitle = tab.displayTitle
        let floats = tab.isLoaded && EdgeLensPolicy.presentation(of: tab) == .pictureInPicture
        shownNote = floats
            ? String(localized: "Picture in Picture", comment: "Under a tab's title on its card beside the screen-edge sidebar: its video is playing in Picture in Picture.")
            : tab.notLoadedNote ?? ""
        if floats {
            icon.image = NSImage(systemSymbolName: "pip", accessibilityDescription: nil)
        } else {
            // The moon is for a page that isn't running; a running one has its site's icon, or a row's globe.
            let running = tab.isLoaded ? tab.displayIcon ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil) : nil
            icon.image = running ?? NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: nil)
        }
        title.stringValue = shownTitle
        note.stringValue = shownNote
        note.isHidden = shownNote.isEmpty
        setAccessibilityLabel([shownTitle, shownNote].filter { !$0.isEmpty }.joined(separator: ", "))
        needsLayout = true
    }

    override func layout() {
        super.layout()
        ground.frame = bounds
        let width = max(0, min(Tokens.EmptyState.textWidth, bounds.width - Tokens.Space.x8))
        let iconSide = Tokens.Space.x8
        let titleHeight = title.lineHeight
        let noteHeight = note.isHidden ? 0 : ceil(note.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? note.lineHeight)
        let total = iconSide + Tokens.EmptyState.markGap + titleHeight + (note.isHidden ? 0 : Tokens.Space.x2 + noteHeight)
        var y = ((bounds.height - total) / 2).rounded()
        icon.frame = NSRect(x: (bounds.midX - iconSide / 2).rounded(), y: y, width: iconSide, height: iconSide)
        y = icon.frame.maxY + Tokens.EmptyState.markGap
        title.frame = NSRect(x: (bounds.midX - width / 2).rounded(), y: y, width: width, height: titleHeight)
        y = title.frame.maxY + Tokens.Space.x2
        note.frame = NSRect(x: (bounds.midX - width / 2).rounded(), y: y, width: width, height: noteHeight)
    }
}

// MARK: - The new-tab bar over the screen (#560)

/// The panel hosts the same command bar a window does, in its own window over other apps: New Tab typed here opens in
/// the window's tabs, in the space the panel shows, and the keyboard is the panel's again when the bar closes.
extension EdgeSidebar: CommandBarHost {
    var window: NSWindow? { panel }
    var commandBarOverlay: NSView { barOverlay }
    var commandBarPageFrame: NSRect { host?.roomFrame ?? .zero }
    func commandBarAnchor(asked: NSView?) -> NSView? { nil }
    var commandBarTabs: TabManager? { target?.tabManager }
    var commandBarProfile: Profile { target?.tabManager.profile ?? Profiles.shared.default }
    var commandBarTab: Tab? { target?.tabManager.selectedTab }
    var commandBarSpace: SpaceInfo? { target?.tabManager.currentSpace }
    var commandBarIsPrivate: Bool { target?.tabManager.isPrivate ?? false }
    var commandBarBrowser: BrowserWindowController? { target }

    /// One floating thing at a time, as in the window, and room beside the card for the whole bar.
    func commandBarWillShow() {
        guard isShowing, let host, let panel else { return }
        if DownloadsPanel.isOpen(in: panel) { DownloadsPanel.closeCurrent() }
        if MiniListPanel.isOpen(in: panel) { MiniListPanel.closeCurrent() }
        host.overlay.subviews.forEach { ($0 as? FormSheet)?.close(); ($0 as? SpaceEditorPanel)?.close() }
        // Typing is no time for a page beside the panel.
        closePreview(animated: false)
        // Light or dark with the card, which wears the window's, as the window's bar does.
        barOverlay.appearance = host.container?.appearance
        // The bar takes the keyboard as a click in the panel does, without bringing the app in front forward.
        panel.makeKey()
        // Whatever had it gets the keyboard back when the bar closes: a field being edited, or a view in the panel.
        let editing = (panel.firstResponder as? NSTextView)?.delegate as? NSView
        previousResponder = editing ?? panel.firstResponder
        // The bar opens where a page would, so the panel takes that room while it's out.
        panel.setFrame(newTabBarFrame, display: true)
        host.layoutSubtreeIfNeeded()
    }

    /// The bar is gone: the panel has the keyboard again, not the browser window behind.
    func commandBarRestoreFocus() {
        guard isShowing, let panel else { return }
        panel.makeKey()
        if let previous = previousResponder as? NSView, previous.window === panel, previous.superview != nil {
            panel.makeFirstResponder(previous)
        } else {
            panel.makeFirstResponder(nil)
        }
        previousResponder = nil
    }

    /// A chosen result opens in the window, which comes forward with it, as a row clicked in the panel does; ⌘↩
    /// opens it behind and keeps the panel.
    func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool {
        // Links past the few that open at once ask first, in the window.
        let asks = if case .links(let links) = kind { links.count > BrowserWindowController.openAllAsksPast } else { false }
        if asks || !modifiers.contains(.command) { target?.bringForwardForEdge() }
        return false
    }

    func commandBarDidHide() {
        // The bar is gone from the screen: the panel narrows to its card again, and keeps the keyboard (#560).
        barRoom = false
        if isShowing, !barLostKeyboard { panel?.makeKey() }
        barLostKeyboard = false
    }
}
