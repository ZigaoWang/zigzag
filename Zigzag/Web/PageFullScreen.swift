import AppKit
import WebKit

/// Full screen for a page (#168, #462): Zigzag handles it, not the page. Settings › Tabs › Full screen videos fill
/// decides only where the browser puts it: The Page fills the page's own area in the window (its pane in a split),
/// with the chrome around it; The Whole Screen fills that and takes the browser into its own macOS full-screen space,
/// with the chrome out of the way. Either way the page itself is filled by page-fullscreen.js, in the page's own
/// world: it answers requestFullscreen and the webkit names for it, and a video's webkitEnterFullscreen, by fixing
/// the element over the page's viewport, telling the page it's in full screen (fullscreenElement, fullscreenchange),
/// matching the page's own :fullscreen rules through a mark, and leaving on Esc or exitFullscreen. A frame (an
/// embedded player) has the page around it fill with the frame. A page never takes the screen by itself: the expand
/// button is the one explicit hand-off to WebKit's own full screen.
///
/// Settings › Tabs › Hold Esc to leave full screen (#942) is an opt-in for a native macOS full-screen window: off,
/// plain Esc keeps today's behavior and AppKit leaves the space; on, a quick Esc is passed to the focused page but
/// never leaves full screen, and holding Esc about a second then releasing leaves whatever page handlers do. The
/// page-fill path is untouched.
enum PageFullScreen {
    enum Fill: String, CaseIterable {
        /// The whole screen: the browser's own full-screen space, with the chrome out of the way.
        case screen
        /// The page's own area in the window.
        case page
    }

    /// Where the choices are kept; tests use their own.
    static var defaults: UserDefaults = .standard
    /// The setting or a site's choice changed: the window showing the page follows.
    static let changed = Signal<Void>()

    private static let fillKey = "FullScreenFills"
    private static let pageKey = "FullScreenPageSites"
    private static let screenKey = "FullScreenScreenSites"

    /// Settings › Tabs › Full screen videos fill. The whole screen until changed, as it always was.
    static var fill: Fill {
        get { defaults.string(forKey: fillKey).flatMap(Fill.init(rawValue:)) ?? .screen }
        set { defaults.set(newValue.rawValue, forKey: fillKey); changed.send() }
    }

    /// Sites (hosts without "www.") whose full screen fills the page, or the whole screen, whatever the setting.
    /// A site covers its subdomains.
    static var pageSites: Set<String> {
        get { Set(defaults.stringArray(forKey: pageKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: pageKey) }
    }

    static var screenSites: Set<String> {
        get { Set(defaults.stringArray(forKey: screenKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: screenKey) }
    }

    private static let holdOnlyKey = "FullScreenHoldEscOnly"

    /// Settings › Tabs › Hold Esc to leave full screen (#942). Off, plain Esc keeps today's behavior everywhere.
    /// On, in a native macOS full-screen window only, a quick Esc is passed to the focused page but never leaves
    /// full screen, and holding Esc about a second then releasing leaves.
    static var holdEscapeOnly: Bool {
        get { defaults.bool(forKey: holdOnlyKey) }
        set { defaults.set(newValue, forKey: holdOnlyKey) }
    }

    private static func covers(_ sites: Set<String>, _ site: String) -> Bool {
        sites.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// The site's own choice, or nil to follow the setting.
    static func choice(for url: URL?) -> Fill? {
        guard let site = ContentBlocker.site(of: url) else { return nil }
        if covers(pageSites, site) { return .page }
        if covers(screenSites, site) { return .screen }
        return nil
    }

    /// The site's own choice first, then the setting.
    static func fills(setting: Fill, site: Fill?) -> Fill { site ?? setting }

    static func fills(for url: URL?) -> Fill { fills(setting: fill, site: choice(for: url)) }

    /// Sets a site's choice, or back to following the setting (nil). A choice the same as the setting's isn't kept:
    /// the site simply follows it. Whatever covered the site before (its parent domain's choice too) goes.
    static func setChoice(_ choice: Fill?, for url: URL?) {
        guard let site = ContentBlocker.site(of: url) else { return }
        var page = pageSites.filter { !(site == $0 || site.hasSuffix("." + $0)) }
        var screen = screenSites.filter { !(site == $0 || site.hasSuffix("." + $0)) }
        if let choice, choice != fill {
            if choice == .page { page.insert(site) } else { screen.insert(site) }
        }
        pageSites = page
        screenSites = screen
        changed.send()
    }

    /// Every site's choice forgotten (Settings › Privacy › Sites › Reset All).
    static func forgetAll() {
        pageSites = []
        screenSites = []
        changed.send()
    }

    /// Whether the site controls offer the choice: for a web page, and not in a private window, whose site would be
    /// kept in Settings › Privacy › Sites. A private window's pages still follow the choices made elsewhere.
    static func isOffered(for url: URL?, isPrivate: Bool) -> Bool {
        !isPrivate && ["http", "https"].contains(url?.scheme?.lowercased() ?? "")
    }

    // MARK: Pages

    nonisolated static let messageName = PageBridgeName.random()
    /// The first line of the page script, to tell it from a web view's other scripts.
    static let scriptMark = "/* zigzag page full screen */\n"

    private static let template: String = {
        guard let url = Bundle.main.url(forResource: "page-fullscreen", withExtension: "js") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }()

    /// The page script.
    static func source() -> String {
        scriptMark + template.replacingOccurrences(of: "__PAGE_CALLS__", with: PageCalls.runtime)
            .replacingOccurrences(of: "__HANDLER__", with: messageName)
    }

    /// In the page's own world, where a site's player asks for full screen, and in every frame, for embedded players.
    static func script() -> WKUserScript {
        WKUserScript(source: source(), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)
    }

    static func isOurs(_ script: WKUserScript) -> Bool { (script.source as NSString).hasPrefix(scriptMark) }

    static let exitCall = "\(PageCalls.find("fullscreen"))?.exit() ?? false"
    static let expandCall = "\(PageCalls.find("fullscreen"))?.expand() ?? false"

    /// A tab's new web view: the page script, and the page telling it when it fills itself.
    static func attach(to webView: WKWebView) {
        let controller = webView.configuration.userContentController
        install(in: controller)
        controller.removeScriptMessageHandler(forName: messageName, contentWorld: .page)
        controller.add(Messages.shared, contentWorld: .page, name: messageName)
        watchEsc()
    }

    private static var escMonitor: Any?

    /// How long plain Esc is held before the HUD appears; a quick tap never shows it (#942).
    nonisolated static let holdEscapeHUDDelay: TimeInterval = 0.2

    /// How long plain Esc is held before release is dedicated to leaving full screen whatever the page does.
    nonisolated static let holdEscapeDuration: TimeInterval = 1

    nonisolated static func escapeHeld(_ seconds: TimeInterval) -> Bool { seconds >= holdEscapeDuration }

    private final class EscapeGesture {
        let id = UUID()
        let windowKey: ObjectIdentifier
        weak var window: NSWindow?
        weak var webView: BrowserWebView?
        let start: TimeInterval
        var armed = false
        var hudStarted = false

        init(window: NSWindow, webView: BrowserWebView) {
            windowKey = ObjectIdentifier(window)
            self.window = window
            self.webView = webView
            start = ProcessInfo.processInfo.systemUptime
        }
    }
    private static var escapeGesture: EscapeGesture?

    private static func isPlainEsc(_ event: NSEvent) -> Bool {
        event.keyCode == 53 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
    }

    /// Esc with the keyboard somewhere else in the window (the sidebar, a pane beside it) leaves a page's full
    /// screen too: the one you're on first, else one beside it in a split. That outside-page path keeps its old
    /// immediate behavior. In a native full-screen window, Settings › Tabs › Hold Esc to leave full screen makes
    /// plain Esc a hold-to-exit gesture for the focused page: a quick Esc goes to the page and stays, holding about
    /// a second then releasing leaves. The page receives the key-down, repeats and key-up; the HUD appears only
    /// after the hold passes holdEscapeHUDDelay. Panels, the command bar, the find bar, Reader, marked text and
    /// fields keep Esc first, as before. Off, plain Esc passes through exactly as it does today.
    private static func watchEsc() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { event in
            if event.type == .flagsChanged || (event.type == .keyDown && event.keyCode != 53) {
                if let gesture = escapeGesture, let window = gesture.window { cancelEscape(in: window) }
                return event
            }
            if event.type == .keyUp {
                guard let gesture = escapeGesture else { return event }
                guard event.keyCode == 53 else {
                    if let window = gesture.window { cancelEscape(in: window) }
                    return event
                }
                if let eventWindow = event.window, gesture.windowKey != ObjectIdentifier(eventWindow) {
                    return event
                }
                guard isPlainEsc(event) else {
                    if let window = gesture.window { cancelEscape(in: window) }
                    return event
                }
                releaseEscape(gesture, event: event)
                return nil
            }
            guard event.type == .keyDown, event.keyCode == 53, isPlainEsc(event),
                  let window = event.window, let controller = window.windowController as? BrowserWindowController else {
                return event
            }
            if event.isARepeat, let gesture = escapeGesture,
               gesture.windowKey == ObjectIdentifier(window) {
                deliverKeyDown(event, for: gesture)
                if !gesture.armed, escapeHeld(ProcessInfo.processInfo.systemUptime - gesture.start) { arm(gesture) }
                return nil
            }
            let fullTab = pageInFullScreen(in: controller)
            let responder = window.firstResponder as? NSView
            if let tab = fullTab {
                let inPage = tab.webView.map { responder?.isDescendant(of: $0) == true } ?? false
                if !inPage {
                    guard !event.isARepeat, !controller.hasFloatingPanel, !controller.commandBar.isVisible,
                          !(window.firstResponder is NSText) else { return event }
                    exit(tab)
                    return nil
                }
                // A page filling itself keeps its old Esc exit; this opt-in is only for a native full-screen window.
                return event
            }
            guard holdEscapeOnly, window.styleMask.contains(.fullScreen), controller.focusedPageTakesEscape,
                  let responder = window.firstResponder as? NSView,
                  let webView = BrowserWindowController.pageWebView(containing: responder),
                  webView.owner != nil else { return event }
            if let old = escapeGesture, let oldWindow = old.window { cancelEscape(in: oldWindow) }
            let gesture = EscapeGesture(window: window, webView: webView)
            escapeGesture = gesture
            deliverKeyDown(event, for: gesture)
            scheduleHUD(for: gesture)
            let id = gesture.id
            DispatchQueue.main.asyncAfter(deadline: .now() + holdEscapeDuration) {
                guard let current = escapeGesture, current.id == id else { return }
                arm(current)
            }
            return nil
        }
    }

    private static func scheduleHUD(for gesture: EscapeGesture) {
        let id = gesture.id
        DispatchQueue.main.asyncAfter(deadline: .now() + holdEscapeHUDDelay) {
            guard let current = escapeGesture, current.id == id, !current.armed else { return }
            showHUD(for: current)
        }
    }

    private static func showHUD(for gesture: EscapeGesture) {
        guard !gesture.hudStarted, let window = gesture.window else { return }
        gesture.hudStarted = true
        FullScreenEscapeHUD.begin(in: window, startedAt: gesture.start)
    }

    private static func arm(_ gesture: EscapeGesture) {
        guard !gesture.armed, escapeGesture === gesture else { return }
        gesture.armed = true
        guard let window = gesture.window else { return }
        if !gesture.hudStarted { showHUD(for: gesture) }
        FullScreenEscapeHUD.arm(in: window)
    }

    private static func releaseEscape(_ gesture: EscapeGesture, event: NSEvent) {
        escapeGesture = nil
        guard let window = gesture.window, let webView = gesture.webView, webView.window === window else {
            if let window = gesture.window { FullScreenEscapeHUD.cancel(in: window) }
            return
        }
        deliverKeyUp(event, for: gesture)
        let elapsed = ProcessInfo.processInfo.systemUptime - gesture.start
        if gesture.armed || escapeHeld(elapsed) {
            if !gesture.hudStarted { showHUD(for: gesture) }
            FullScreenEscapeHUD.pulse(.exit, in: window)
            if let controller = window.windowController as? BrowserWindowController {
                controller.leaveFullScreenAfterHoldingEscape()
            } else {
                FullScreenEscapeHUD.dismiss(in: window)
            }
        } else {
            FullScreenEscapeHUD.cancel(in: window)
        }
    }

    private static func deliverKeyDown(_ event: NSEvent, for gesture: EscapeGesture) {
        guard let window = gesture.window as? BrowserWindow, let webView = gesture.webView else { return }
        window.suppressEscapeCancel = true
        defer { window.suppressEscapeCancel = false }
        webView.keyDown(with: event)
    }

    private static func deliverKeyUp(_ event: NSEvent, for gesture: EscapeGesture) {
        guard let window = gesture.window as? BrowserWindow, let webView = gesture.webView else { return }
        window.suppressEscapeCancel = true
        defer { window.suppressEscapeCancel = false }
        webView.keyUp(with: event)
    }

    /// The page on screen in this window that fills itself: the tab you're on, else another of its split.
    static func pageInFullScreen(in controller: BrowserWindowController) -> Tab? {
        guard let selected = controller.tabManager.selectedTab else { return nil }
        if selected.isInPageFullScreen { return selected }
        let panes = controller.tabManager.split(for: selected)?.ids.compactMap { controller.tabManager.tab(with: $0) } ?? []
        return panes.first { $0.isInPageFullScreen && $0.webView != nil }
    }

    /// Puts the script in place, for pages loaded from now on.
    private static func install(in controller: WKUserContentController) {
        OwnScripts.remove(from: controller, where: isOurs)
        controller.addUserScript(script())
    }

    /// Esc in Zigzag's window, while a page there fills itself: it leaves.
    static func exit(_ tab: Tab) {
        guard tab.isInPageFullScreen, let webView = tab.webView else { return }
        webView.runOwnScript(exitCall, world: .page)
        tab.isInPageFullScreen = false
        if let window = webView.window { cancelEscape(in: window) }
    }

    /// Cancels an in-progress Esc hold in this window (window resigned key, full screen left, another key): hides
    /// the HUD and drops the gesture so it can't fire a late full-screen toggle.
    static func cancelEscape(in window: NSWindow) {
        if let gesture = escapeGesture, gesture.windowKey == ObjectIdentifier(window) { escapeGesture = nil }
        FullScreenEscapeHUD.cancel(in: window)
    }

    /// Drops Esc state and the HUD at once, for a closing window.
    static func dismissEscape(in window: NSWindow) {
        if let gesture = escapeGesture, gesture.windowKey == ObjectIdentifier(window) { escapeGesture = nil }
        FullScreenEscapeHUD.dismiss(in: window)
    }

    /// The expand button over a page-filled element (#257) sends it to WebKit's own full screen. WebKit only allows
    /// full screen from a click or key and treats an app script as one, so the press counts as yours.
    static func expand(_ tab: Tab) {
        guard tab.isInPageFullScreen, let webView = tab.webView else { return }
        if let window = webView.window { cancelEscape(in: window) }
        tab.isInPageFullScreen = false
        webView.evaluateJavaScript(expandCall, in: nil, in: .page) { _ in }
    }

    /// The same, from where the page has only just started to fill: once that change is through.
    static func handToWebKit(_ tab: Tab) {
        DispatchQueue.main.async { [weak tab] in tab.map(expand) }
    }

    private final class Messages: NSObject, WKScriptMessageHandler {
        static let shared = Messages()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let on = message.body as? Bool else { return }
            guard message.frameInfo.isMainFrame, let tab = (message.webView as? BrowserWebView)?.owner else { return }
            tab.isInPageFullScreen = on
        }
    }
}

/// Native HUD for the opt-in hold-to-exit gesture in a full-screen window (#942). It is a non-activating,
/// click-through child panel in the top-left of the browser window, shown only after Esc has been held past the
/// HUD delay: a ring fills over the rest of the hold, shows release-to-exit at full, pulses on the way out and
/// hides. It never takes keyboard or mouse events. Reduce Motion keeps the ring static and acknowledges the exit
/// with a short opacity change instead of filling or pulsing.
@MainActor
enum FullScreenEscapeHUD {
    enum Action: Equatable { case exit }

    nonisolated enum Phase: Equatable {
        case hidden
        case holding(progress: Double)
        case releaseToExit
        case pulseOnExit

        var isVisible: Bool { self != .hidden }
        var isPulse: Bool { self == .pulseOnExit }
        var isHolding: Bool {
            switch self {
            case .holding, .releaseToExit: return true
            default: return false
            }
        }
    }

    nonisolated enum Event: Equatable {
        case held(elapsed: TimeInterval)
        case holdRelease
        case cancel
        case pulseFinished
    }

    enum Motion: Equatable { case animatedRing, staticWithOpacity }

    nonisolated static let pulseDuration: TimeInterval = 0.24

    nonisolated static func progress(elapsed: TimeInterval) -> Double {
        guard elapsed > 0 else { return 0 }
        return min(elapsed / PageFullScreen.holdEscapeDuration, 1)
    }

    nonisolated static func phaseWhileHeld(elapsed: TimeInterval) -> Phase {
        let fraction = progress(elapsed: elapsed)
        return fraction >= 1 ? .releaseToExit : .holding(progress: fraction)
    }

    nonisolated static func isVisible(_ phase: Phase) -> Bool {
        phase != .hidden
    }

    nonisolated static func next(_ phase: Phase, _ event: Event) -> Phase {
        switch event {
        case .held(let elapsed):
            guard case .holding = phase else { return phase }
            return phaseWhileHeld(elapsed: elapsed)
        case .holdRelease:
            return isVisible(phase) ? .pulseOnExit : .hidden
        case .cancel, .pulseFinished:
            return .hidden
        }
    }

    nonisolated static func motion(reduceMotion: Bool) -> Motion {
        reduceMotion ? .staticWithOpacity : .animatedRing
    }

    nonisolated static func ringProgress(_ phase: Phase, reduceMotion: Bool) -> Double {
        switch phase {
        case .hidden:
            return 0
        case .holding(let progress):
            return reduceMotion ? 1 : progress
        case .releaseToExit, .pulseOnExit:
            return 1
        }
    }

    private static var holdText: String {
        String(localized: "Hold Esc to exit full screen",
               comment: "HUD label while Esc is held in a full-screen window; holding about a second and releasing exits full screen.")
    }

    private static var releaseText: String {
        String(localized: "Release to exit full screen",
               comment: "HUD label once Esc has been held long enough in a full-screen window; releasing exits full screen even if the page uses Esc.")
    }

    private final class Session {
        weak var parent: NSWindow?
        let panel: FullScreenEscapeHUDPanel
        let view: FullScreenEscapeHUDContentView
        var phase: Phase = .hidden
        var reduceMotion = false
        var start: TimeInterval = 0
        var progressTimer: Timer?
        var hideTimer: Timer?

        init(parent: NSWindow) {
            self.parent = parent
            let view = FullScreenEscapeHUDContentView(frame: .zero)
            self.view = view
            let panel = FullScreenEscapeHUDPanel()
            panel.contentView = view
            self.panel = panel
        }

        func stopProgressTimer() {
            progressTimer?.invalidate()
            progressTimer = nil
        }

        func stopTimers() {
            hideTimer?.invalidate()
            hideTimer = nil
            stopProgressTimer()
        }
    }

    private static var current: Session?
    private static var announced = false

    static func begin(in window: NSWindow, startedAt: TimeInterval) {
        let reduceMotion = Tokens.Motion.reduceMotion
        let session = prepare(for: window, reduceMotion: reduceMotion)
        session.stopTimers()
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - startedAt)
        session.start = startedAt
        session.phase = phaseWhileHeld(elapsed: elapsed)
        let text = holdText
        let size = FullScreenEscapeHUDContentView.preferredCardSize(text: text)
        place(session, cardSize: size)
        session.view.render(text: text, progress: ringProgress(session.phase, reduceMotion: reduceMotion), reduceMotion: reduceMotion)
        show(session, in: window)
        if !reduceMotion {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak session] _ in
                MainActor.assumeIsolated { tick(session) }
            }
            RunLoop.main.add(timer, forMode: .common)
            session.progressTimer = timer
        }
        if !announced {
            announced = true
            Announcement.post(holdText)
        }
    }

    private static func prepare(for window: NSWindow, reduceMotion: Bool) -> Session {
        if let session = current, session.parent === window {
            session.reduceMotion = reduceMotion
            return session
        }
        if let session = current { dismiss(session) }
        let session = Session(parent: window)
        session.reduceMotion = reduceMotion
        current = session
        return session
    }

    private static func tick(_ session: Session?) {
        guard let session, current === session, let parent = session.parent, parent.isVisible else { return }
        guard case .holding = session.phase else {
            session.stopProgressTimer()
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - session.start
        let phase = phaseWhileHeld(elapsed: elapsed)
        session.phase = phase
        if phase == .releaseToExit {
            session.stopProgressTimer()
            let text = releaseText
            let size = FullScreenEscapeHUDContentView.preferredCardSize(text: text)
            place(session, cardSize: size)
            session.view.render(text: text, progress: ringProgress(phase, reduceMotion: session.reduceMotion), reduceMotion: session.reduceMotion)
        } else {
            session.view.render(text: session.view.text, progress: ringProgress(phase, reduceMotion: session.reduceMotion), reduceMotion: session.reduceMotion)
        }
    }

    static func arm(in window: NSWindow) {
        guard let session = current, session.parent === window, session.phase.isHolding else { return }
        session.stopProgressTimer()
        session.phase = FullScreenEscapeHUD.next(session.phase, .held(elapsed: PageFullScreen.holdEscapeDuration))
        let text = releaseText
        let size = FullScreenEscapeHUDContentView.preferredCardSize(text: text)
        place(session, cardSize: size)
        session.view.render(text: text, progress: ringProgress(session.phase, reduceMotion: session.reduceMotion), reduceMotion: session.reduceMotion)
    }

    static func freezeHold(in window: NSWindow) {
        guard let session = current, session.parent === window else { return }
        session.stopProgressTimer()
    }


    static func pulse(_ action: Action, in window: NSWindow) {
        guard action == .exit, let session = current, session.parent === window, session.phase.isVisible,
              !session.phase.isPulse else { return }
        session.stopTimers()
        session.phase = FullScreenEscapeHUD.next(session.phase, .holdRelease)
        let progress = ringProgress(session.phase, reduceMotion: session.reduceMotion)
        session.view.pulse(phase: session.phase, progress: progress, reduceMotion: session.reduceMotion)
        let timer = Timer(timeInterval: pulseDuration, repeats: false) { [weak session] _ in
            MainActor.assumeIsolated { finishPulse(session) }
        }
        RunLoop.main.add(timer, forMode: .common)
        session.hideTimer = timer
    }

    private static func finishPulse(_ session: Session?) {
        guard let session, current === session else { return }
        session.stopTimers()
        session.phase = FullScreenEscapeHUD.next(session.phase, .pulseFinished)
        dismiss(session)
    }

    static func cancel(in window: NSWindow) {
        guard let session = current, session.parent === window else { return }
        if session.phase.isPulse { return }
        dismiss(session)
    }

    static func dismiss(in window: NSWindow) {
        guard let session = current, session.parent === window else { return }
        dismiss(session)
    }

    private static func dismiss(_ session: Session) {
        session.stopTimers()
        session.phase = .hidden
        session.panel.parent?.removeChildWindow(session.panel)
        session.panel.orderOut(nil)
        if current === session { current = nil }
    }

    private static func show(_ session: Session, in window: NSWindow) {
        if session.panel.parent !== window {
            window.addChildWindow(session.panel, ordered: .above)
        }
        session.panel.order(.above, relativeTo: window.windowNumber)
    }

    private static func place(_ session: Session, cardSize: NSSize) {
        guard let parent = session.parent else { return }
        let inset = FullScreenEscapeHUDContentView.shadowInset
        let cardX = parent.frame.minX + 18
        let cardY = parent.frame.maxY - 18 - cardSize.height
        let panelFrame = NSRect(x: cardX - inset, y: cardY - inset,
                                width: cardSize.width + inset * 2, height: cardSize.height + inset * 2)
        session.panel.setFrame(panelFrame, display: true)
        session.view.frame = NSRect(origin: .zero, size: panelFrame.size)
        session.view.needsLayout = true
        session.view.layoutSubtreeIfNeeded()
    }
}

private final class FullScreenEscapeHUDPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        tabbingMode = .disallowed
        becomesKeyOnlyIfNeeded = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FullScreenEscapeHUDRing: NSView {
    private let track = CAShapeLayer()
    private let progressLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        track.fillColor = NSColor.clear.cgColor
        progressLayer.fillColor = NSColor.clear.cgColor
        track.lineWidth = 2.5
        progressLayer.lineWidth = 2.5
        track.lineCap = .round
        progressLayer.lineCap = .round
        progressLayer.strokeEnd = 0
        layer?.addSublayer(track)
        layer?.addSublayer(progressLayer)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let path = CGPath(ellipseIn: bounds.insetBy(dx: 2.5, dy: 2.5), transform: nil)
        track.path = path
        progressLayer.path = path
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.strokeColor = NSColor.labelColor.withAlphaComponent(0.22).cgColor
            progressLayer.strokeColor = NSColor.controlAccentColor.cgColor
        }
    }

    func setProgress(_ value: CGFloat, reduceMotion: Bool) {
        let clamped = min(max(value, 0), 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressLayer.strokeEnd = reduceMotion ? 1 : clamped
        CATransaction.commit()
    }

    func snapProgress() {
        let from = progressLayer.presentation()?.strokeEnd ?? progressLayer.strokeEnd
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressLayer.strokeEnd = 1
        CATransaction.commit()
        guard from < 1 else { return }
        let snap = CABasicAnimation(keyPath: "strokeEnd")
        snap.fromValue = from
        snap.toValue = 1
        snap.duration = 0.08
        progressLayer.add(snap, forKey: "escapeSnap")
    }
}

private final class FullScreenEscapeHUDContentView: NSView {
    static let shadowInset: CGFloat = 14
    static let ringSize: CGFloat = 24
    static let padding: CGFloat = 12
    static let gap: CGFloat = 9
    static let cardHeight: CGFloat = 46
    static let maxTextWidth: CGFloat = 280
    static let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)

    private let card = NSVisualEffectView()
    private let ring = FullScreenEscapeHUDRing(frame: .zero)
    private let label = NSTextField(labelWithString: "")
    private(set) var text: String = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.24
        layer?.shadowRadius = 9
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        card.material = .hudWindow
        card.blendingMode = .behindWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        addSubview(card)
        label.font = Self.font
        label.textColor = .labelColor
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.isSelectable = false
        label.isEditable = false
        label.drawsBackground = false
        label.isBezeled = false
        card.addSubview(ring)
        card.addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func preferredCardSize(text: String) -> NSSize {
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 4
        let width = padding + ringSize + gap + min(measured, maxTextWidth) + padding
        return NSSize(width: width, height: cardHeight)
    }

    func render(text: String, progress: Double, reduceMotion: Bool) {
        self.text = text
        label.stringValue = text
        ring.setProgress(CGFloat(progress), reduceMotion: reduceMotion)
        needsLayout = true
    }

    func pulse(phase: FullScreenEscapeHUD.Phase, progress: Double, reduceMotion: Bool) {
        ring.setProgress(CGFloat(progress), reduceMotion: reduceMotion)
        if reduceMotion {
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            flash.values = [1.0, 0.45, 1.0]
            flash.keyTimes = [0, 0.5, 1]
            flash.duration = FullScreenEscapeHUD.pulseDuration
            card.layer?.add(flash, forKey: "escapePulse")
        } else {
            ring.snapProgress()
            let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
            pulse.values = [1.0, 1.08, 1.0]
            pulse.keyTimes = [0, 0.45, 1]
            pulse.duration = FullScreenEscapeHUD.pulseDuration
            card.layer?.add(pulse, forKey: "escapePulse")
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let cardFrame = bounds.insetBy(dx: Self.shadowInset, dy: Self.shadowInset)
        card.frame = cardFrame
        let ringFrame = NSRect(x: Self.padding, y: round((cardFrame.height - Self.ringSize) / 2),
                               width: Self.ringSize, height: Self.ringSize)
        ring.frame = ringFrame
        let labelX = ringFrame.maxX + Self.gap
        let labelHeight = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(
            x: labelX,
            y: round((cardFrame.height - labelHeight) / 2),
            width: max(0, cardFrame.width - labelX - Self.padding),
            height: labelHeight
        )
        layer?.shadowPath = CGPath(roundedRect: cardFrame, cornerWidth: 12, cornerHeight: 12, transform: nil)
    }
}
