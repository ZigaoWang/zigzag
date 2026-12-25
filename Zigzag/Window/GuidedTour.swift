import AppKit

/// Getting started, in the window itself: one step at a time, the place to act lit up, and a small pill beside
/// it with the keys and three words. It follows along as you do the step (the address bar, a Zigzag Mini), then shows
/// you what changed for a moment before moving on, so nothing happens unnoticed.
final class GuidedTour: NSView {
    private static weak var current: GuidedTour?
    private weak var controller: BrowserWindowController?
    /// A border on a layer, so its corners take the same curve as what it rings.
    private let ring = CALayer()
    private let card = FloatingPanelView()
    private let step = Label("", font: Tokens.Font.figures(Tokens.TypeSize.small), color: Tokens.Color.textSecondary)
    private let check = NSImageView()
    private let title = Label("", font: Tokens.Font.title(), color: Tokens.Color.textPrimary)
    private let note = Label("", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    private var caps: [(ColorView, Label)] = []
    private let skip = PillButton(title: String(localized: "Skip", comment: "Button in the getting-started guide, a card in the window: skips the step."))
    private static var endName: String { String(localized: "End Tour", comment: "Button in the getting-started guide, a card in the window: ends the whole guide; Help › Getting Started brings it back.") }
    /// Asks before ending the guide, so a misclick doesn't lose it.
    private let close = TourEndButton(name: endName)
    // The question × asks, in the step's card: Keep Going, the default, and End Tour.
    private let keepGoing = PillButton(title: String(localized: "Keep Going", comment: "Button in the getting-started guide, a card in the window, after its × was clicked: goes back to the step, the guide goes on."), style: .prominent)
    private let endTour = PillButton(title: endName)
    private static var askTitle: String { String(localized: "End the tour?", comment: "Question in the getting-started guide, a card in the window, after its × was clicked. Its buttons are Keep Going and End Tour.") }
    /// Under Close it while a Mini is open: the keys that keep its page, as they are now; nothing when it has none.
    private static var keepMiniNote: String {
        let keys = Shortcuts.keys(for: #selector(BrowserWindowController.openDocument(_:)))
        return keys.isEmpty ? "" : String(localized: "Or press \(keys) to keep it as a tab", comment: "Under the hint to close Zigzag Mini, the small window a shift-clicked link opened in, in the getting-started guide, a card in the window. The placeholder is a keyboard shortcut, like ⌘O.")
    }
    private static var askNote: String { String(localized: "Help › Getting Started brings it back.", comment: "Under the question End the tour? in the getting-started guide, a card in the window. Help › Getting Started is the menu item that starts the guide again.") }
    /// × was clicked: the card asks whether to end, over the card it was, until answered or the guide moves on.
    private var asksToEnd = false
    /// The card's step, done note or hint when × was clicked, its width, and its height when it was stacked.
    private var askedOver = ""
    private var askedWidth: CGFloat = 0
    private var askedHeight: CGFloat = 0
    private let finish = PillButton(title: String(localized: "Start Browsing", comment: "Button that ends the getting-started guide, a card in the window, after its last step."), style: .prominent)
    // The last card: a note from the person who made Zigzag.
    private let wordmark = WordmarkView()
    private let letter = NSTextField(wrappingLabelWithString: "")
    private let signature = Label(String(localized: "Zigao, who makes Zigzag", comment: "Signature under the thank-you note at the end of the getting-started guide, a card in the window. Zigao is the maker's name."), font: Tokens.Font.body(.medium), color: Tokens.Color.textSecondary)
    /// The step shown being done, in the window itself, on your own tabs and buttons.
    private lazy var demo = TourDemo(in: layer!)
    /// Where the ⇧-click step's link is on the page, looked up now and then as you scroll.
    private var shiftClickLink: CGPoint?
    private var shiftClickLinkAsked = Date.distantPast
    private var tokens: [SignalToken] = []
    private var watch: Timer?
    private var ending = false
    /// The app, the window, its being covered or in the Dock: whatever decides whether anyone can see the guide.
    private var observers: [NSObjectProtocol] = []
    /// The card has stepped aside for another panel, and its demo with it.
    private var isAside = false

    /// Showing what a step just did, before the next one.
    private var confirming: Tutorial.Task?
    /// What the pill shows now, so it only redraws when that changes.
    private var shown = ""
    /// The step the pill was last showing, so its note follows it.
    private var lastStepID: String?
    /// The step points at something in the sidebar: with the sidebar hidden, it slides out and stays out meanwhile.
    private var pointsIntoSidebar = false

    /// Whether the guide in this window keeps the hidden sidebar slid out, to point at something in it.
    static func holdsSidebar(in window: NSWindow?) -> Bool {
        guard let current, current.pointsIntoSidebar, !current.ending else { return false }
        return window != nil && current.window === window
    }

    /// The guide is up in a window, or begun and not ended, so it picks up at the next launch.
    static var holdsTheWindow: Bool {
        (current.map { $0.superview != nil && !$0.ending } ?? false)
            || (!Tutorial.isHidden && Tutorial.current != nil && !Tutorial.done.isEmpty)
    }

    /// The guide's card in `overlay`'s coordinates while it shows there, for what sits beside it (the capture card).
    static func cardFrame(in overlay: NSView) -> NSRect? {
        guard let current, !current.ending, current.superview === overlay, !current.isHidden, current.alphaValue > 0,
              !current.card.isHidden else { return nil }
        return current.card.convert(current.card.bounds, to: overlay)
    }

    /// Starts, or picks up at the step you're on. Nothing happens once every step is done or it was ended.
    static func start(in controller: BrowserWindowController) {
        guard Tutorial.current != nil, !Tutorial.isHidden else { return }
        // The tour points into the sidebar: folded to icons (#737), it's shown whole first.
        if controller.root.isFolded { controller.root.setSidebarForm(.full, animated: false) }
        current?.stop()
        current?.removeFromSuperview()
        let tour = GuidedTour(controller: controller)
        current = tour
        tour.frame = controller.root.overlay.bounds
        tour.autoresizingMask = [.width, .height]
        controller.root.overlay.addSubview(tour, positioned: .below, relativeTo: nil)
        tour.refresh(animated: false)
        tour.alphaValue = 0
        Tokens.Motion.animate(Tokens.Motion.gentle, evenFromKeyboard: true) { tour.animator().alphaValue = 1 }
    }

    private init(controller: BrowserWindowController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        // The focus ring's width, crisp, with no glow.
        ring.borderWidth = Tokens.Tour.ringWidth
        ring.isHidden = true
        layer?.addSublayer(ring)
        _ = demo
        applyColors()
        check.image = Tokens.Symbol.image("checkmark.circle.fill", size: Tokens.TypeSize.display)
        // Dark, whatever the page: a white card on a white page disappears.
        card.appearance = NSAppearance(named: .darkAqua)
        card.radius = Tokens.Tour.cardRadius
        // Skip as the quit card's Cancel: a soft fill, no ring, its ends concentric with the card's corners.
        skip.customFill = Tokens.Color.softControlFill
        skip.padding = Tokens.Tour.skipPad
        skip.font = Tokens.Font.body(.medium)
        // The question's buttons as tall as Skip, with its padding.
        endTour.customFill = Tokens.Color.softControlFill
        for button in [keepGoing, endTour] {
            button.padding = Tokens.Tour.skipPad
            button.font = Tokens.Font.body(.medium)
            button.isHidden = true
        }
        [step, check, title, note, skip, close, keepGoing, endTour, finish, wordmark, letter, signature].forEach { card.addSubview($0) }
        // Layers of their own, for the cross-fade when a step's words change in place.
        [title, note].forEach { $0.lineBreakMode = .byTruncatingTail; $0.wantsLayer = true; $0.wrapWhenLong() }
        wordmark.color = .white
        letter.isSelectable = false
        letter.font = Tokens.Font.body()
        // Under the title, which leads.
        letter.textColor = Tokens.Color.textSecondary
        letter.alignment = .center
        signature.alignment = .center
        letter.stringValue = String(localized: "Thanks for trying Zigzag. I made it to be a calm home for everything you do on the web. I hope it feels that way.", comment: "Thank-you note from the maker at the end of the getting-started guide, a card in the window, signed by him.")
        
        addSubview(card)
        skip.onClick = { [weak self] _ in self?.skipShownStep() }
        finish.onClick = { [weak self] _ in self?.end() }
        close.onClick = { [weak self] _ in self?.askToEnd() }
        keepGoing.onClick = { [weak self] _ in self?.keepGoingOn() }
        endTour.onClick = { [weak self] _ in
            Tutorial.isHidden = true
            self?.end()
        }
        tokens.append(Tutorial.changed.observe { [weak self] in self?.stepDone() })
        tokens.append(Brand.themeChanged.observe { [weak self] in self?.applyColors() })
        tokens.append(controller.tabManager.changed.observe { [weak self] _ in
            DispatchQueue.main.async { self?.refresh(animated: true) }
        })
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The guide lives in a browser window, so it's in that window's space accent, resolved for light or dark;
    /// set again whenever either changes.
    private func applyColors() {
        let accent = Brand.Theme.for(self).accent
        // What to click next is ringed in the space's own accent.
        ring.borderColor = cgColor(accent)
        check.contentTintColor = accent
        // Start Browsing is in the accent of the space you're in now, not the one it was first drawn in.
        finish.stateDidChange(animated: false)
        // Keep Going as the quit card's Quit: the deep accent, white words.
        keepGoing.tint = Brand.Theme.for(self).deepAccent
        // Near-black in a light window; in a dark one the usual panel surface, lighter than the page.
        let isDark = effectiveAppearance.isDark
        card.surfaceTint = isDark ? nil : NSColor(white: 0.1, alpha: 1)
        card.tintStrength = isDark ? nil : 0.94
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    isolated deinit {
        watch?.invalidate()
        if let answerKeys { EventMonitors.remove(answerKeys) }
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        applyColors()
        if let window {
            let app: [Notification.Name] = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification]
            let own: [Notification.Name] = [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
            for (names, object) in [(app, nil as NSWindow?), (own, window)] {
                for name in names {
                    observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.pace() }
                    })
                }
            }
        }
        pace()
    }

    /// Whether you could be looking at the guide: Zigzag in front, and this window on screen and not covered.
    private var canBeSeen: Bool {
        guard let window, NSApp.isActive else { return false }
        return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }

    /// Follows along only while it can be seen, and picks up where it was when it can again.
    private func pace() {
        if !ending, canBeSeen {
            if watch == nil {
                // Follows what you're doing: the address bar opening, a Zigzag Mini opening and closing.
                let timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.tick() }
                }
                timer.tolerance = 0.05
                watch = timer
            }
        } else {
            watch?.invalidate()
            watch = nil
        }
    }

    nonisolated override var isFlipped: Bool { true }

    /// Everything outside the pill goes straight to the browser, so you can do the step while the guide is up.
    override func hitTest(_ point: NSPoint) -> NSView? {
        // Out of the way of another panel or on its way out, its card is still there, unseen.
        !isAside && !ending && card.frame.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
    }

    /// One skip per step, and only the step the card shows: a burst of clicks, or one while the card is changing,
    /// never runs past a step you haven't seen.
    func skipShownStep() {
        guard !ending, !swapping, let id = shownStep, Tutorial.current?.id == id, Date().timeIntervalSince(lastSkip) > 0.6 else { return }
        lastSkip = Date()
        Tutorial.skip(id)
    }

    /// Stops following along, for good: ended, or replaced by a guide started again.
    private func stop() {
        ending = true
        watch?.invalidate()
        watch = nil
        tokens = []
        demo.clear()
    }

    /// × asks first: the same card turns into the question, the ring and the demo on the page left as they are.
    private func askToEnd() {
        guard !ending, !swapping, !asksToEnd else { return }
        let d = display
        guard !d.isFinal else { return }
        askedOver = progress(d)
        askedWidth = stacked ? card.frame.width : pillSize(d).width
        askedHeight = stacked ? card.frame.height : 0
        asksToEnd = true
        refresh(animated: true)
    }

    /// Whether the answers have no room side by side in a card this wide, and go one above the other.
    private func answersStack(_ width: CGFloat) -> Bool {
        keepGoing.fittingWidth + Tokens.Tour.answerGap + endTour.fittingWidth > width - Tokens.Tour.inset * 2
    }

    /// While the question is up, Return and Esc both answer Keep Going, so no key ends the guide by accident.
    private func watchAnswerKeys(_ on: Bool) {
        if on, answerKeys == nil {
            answerKeys = EventMonitors.add(matching: .keyDown) { [weak self] event in
                guard let self, self.asksToEnd, event.window === self.window, [36, 76, 53].contains(event.keyCode),
                      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return event }
                self.keepGoingOn()
                return nil
            }
        } else if !on, let answerKeys {
            EventMonitors.remove(answerKeys)
            self.answerKeys = nil
        }
    }
    private var answerKeys: Any?

    /// Back to the card that was showing, nothing skipped.
    private func keepGoingOn() {
        guard asksToEnd else { return }
        asksToEnd = false
        refresh(animated: true)
    }

    /// What the guide is on: a change here (the step done, its note moving on, a hint) answers the question for you.
    private func progress(_ d: Display) -> String {
        "\(Tutorial.current?.id ?? "") \(d.isDone) \(d.isFinal) \(d.target)"
    }

    private func end() {
        stop()
        watchAnswerKeys(false)
        // The note after an update waited for the guide: it comes now, once.
        DispatchQueue.main.async { WhatsNew.offerIfUpdated() }
        Tokens.Motion.animate(Tokens.Motion.leaving, evenFromKeyboard: true, { self.animator().alphaValue = 0 },
                              completion: { [weak self] in self?.removeFromSuperview() })
    }

    // MARK: Following along

    private func tick(animated: Bool = true) {
        guard let controller, !ending else { return }
        // Other panels (site controls, downloads) come first: the guide steps aside.
        let bar = controller.commandBar.isVisible, mini = controller.hasMiniFromPage
        let editing = SpaceEditorPanel.current != nil
        let spaceStep = editingNewSpace || confirming?.id == "space"
        // The tab overview is the overview step's own screen: the guide stays, to say what to do there.
        let overviewStep = controller.desk.isVisible && (Tutorial.current?.id == "overview" || confirming?.id == "overview")
        let relevant = (bar && Tutorial.current?.id == "newTab") || (mini && Tutorial.current?.id == "peek") || (editing && spaceStep) || overviewStep
        let aside = !relevant && (controller.hasFloatingPanel || mini)
        // During the ⇧-click step the card stays on top, beside the Zigzag Mini, so "Close it" is right there;
        // otherwise it stays beneath everything that floats.
        if let overlay = superview {
            // Over the tab overview too, while it's the step: "every tab, at a glance" is said over it.
            let onTop = (mini && Tutorial.current?.id == "peek") || overviewStep
            if onTop, overlay.subviews.last !== self { overlay.addSubview(self) }
            if !onTop, overlay.subviews.first !== self { overlay.addSubview(self, positioned: .below, relativeTo: nil) }
        }
        if isAside != aside { isAside = aside }
        // Back from stepping aside as the step's own card.
        if aside, asksToEnd { asksToEnd = false }
        let alpha: CGFloat = aside ? 0 : 1
        // Faded out it's hidden from VoiceOver too.
        if !aside { card.isHidden = false }
        if alphaValue != alpha {
            if animated {
                Tokens.Motion.animate(Tokens.Motion.snap, evenFromKeyboard: true, { self.animator().alphaValue = alpha },
                                      completion: { [weak self] in if let self, self.isAside { self.card.isHidden = true } })
            } else {
                alphaValue = alpha
                card.isHidden = aside
            }
        }
        refresh(animated: animated)
    }

    /// You did it: the pill turns into a short note on what changed, pointing at it, then the next step.
    private func stepDone() {
        let skipped = Tutorial.skipped
        Tutorial.skipped = nil
        guard confirming == nil else { return }
        // Skipped, not done: straight on to the next step, with nothing said about the skipped one.
        if skipped != nil { refresh(animated: true); return }
        confirming = Tutorial.tasks.first { $0.id == lastStepID && Tutorial.done.contains($0.id) }
        refresh(animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self else { return }
            self.confirming = nil
            self.refresh(animated: true)
        }
    }

    // MARK: What to show

    private struct Display: Equatable {
        var keys: [String]
        var title: String
        var note: String
        var count: String
        var isDone: Bool
        var isFinal: Bool
        var target: String
        /// The step this card is, when it's a step's own card (with its count and Skip).
        var step: String? = nil
        /// × was clicked: the card asks whether to end, over this card.
        var asksToEnd = false
    }

    /// The + made a space and opened its editor. Making it already counted, so the guide is on to "go back" by now,
    /// but the editor is still part of the space step.
    private var editingNewSpace: Bool {
        SpaceEditorPanel.current != nil && [nil, "space", "switch"].contains(Tutorial.current?.id)
    }

    #if DEBUG
    /// A card shown in place of the guide's own, for pictures of it.
    private var debugDisplay: Display?
    #endif

    /// What the card shows: its own card, or the question × asks over it while the guide stays where it was.
    private var display: Display {
        var d = cardDisplay
        guard asksToEnd else { return d }
        if progress(d) != askedOver {
            asksToEnd = false
            return d
        }
        d.asksToEnd = true
        return d
    }

    /// Every card of a step looks the same: a hint in the middle of one keeps its count, with Skip shown but off.
    private var cardDisplay: Display {
        #if DEBUG
        if let debugDisplay { return debugDisplay }
        #endif
        var d = stepDisplay
        guard !d.isDone, !d.isFinal, d.count.isEmpty else { return d }
        let id = editingNewSpace ? "space" : Tutorial.current?.id
        guard let index = Tutorial.tasks.firstIndex(where: { $0.id == id }) else { return d }
        d.count = String(localized: "Step \(index + 1) of \(Tutorial.tasks.count)", comment: "Which step of the getting-started guide, a card in the window this is, like Step 2 of 7.")
        d.step = nil
        return d
    }

    private var stepDisplay: Display {
        guard let controller else { return Display(keys: [], title: "", note: "", count: "", isDone: false, isFinal: true, target: "") }
        // The + opened the new space's editor: say what it's for, and finish once it's closed.
        if editingNewSpace {
            return Display(keys: ["↩"], title: String(localized: "Name it, then pick its color", comment: "A hint in the middle of a step in the getting-started guide, a card in the window, while the new space's editor is open."),
                           note: String(localized: "Return keeps it, Esc cancels", comment: "Under a hint in the getting-started guide, a card in the window, while the new space's editor is open. Return and Esc are keys."), count: "", isDone: false, isFinal: false, target: "editor")
        }
        if let done = confirming {
            return Display(keys: [], title: done.done, note: done.doneNote, count: "", isDone: true, isFinal: false, target: "done." + done.id)
        }
        guard let task = Tutorial.current, let index = Tutorial.tasks.firstIndex(where: { $0.id == task.id }) else {
            return Display(keys: [], title: String(localized: "You’re all set", comment: "Title of the getting-started guide, a card in the window once every step is done."), note: "", count: "", isDone: false, isFinal: true, target: "")
        }
        let step = index + 1, steps = Tutorial.tasks.count
        let count = String(localized: "Step \(step) of \(steps)", comment: "Which step of the getting-started guide, a card in the window this is, like Step 2 of 7.")
        // Mid-step hints, where you are, for the moment you'd otherwise stall.
        // Searching a site, a key at a time: its name, Tab, then what to find.
        if task.id == "newTab", controller.commandBar.isVisible {
            if controller.commandBar.isSearchingSite {
                return Display(keys: ["↩"], title: String(localized: "Type what to find, then Return", comment: "A hint in the middle of a step in the getting-started guide, a card in the window, while searching a site from the command bar. Return is the key."),
                               note: String(localized: "For example: lofi music", comment: "Under a hint in the getting-started guide, a card in the window: something to search YouTube for."), count: "", isDone: false, isFinal: false, target: "bar")
            }
            if controller.commandBar.isOfferingSiteSearch {
                return Display(keys: ["Tab"], title: String(localized: "Press Tab", comment: "A hint in the middle of a step in the getting-started guide, a card in the window, when the command bar offers to search YouTube. Tab is the key."),
                               note: String(localized: "To search YouTube from here", comment: "Under the hint Press Tab in the getting-started guide, a card in the window, when the command bar offers to search YouTube: what pressing Tab is for."), count: "", isDone: false, isFinal: false, target: "bar")
            }
            return Display(keys: [], title: String(localized: "Type “youtube”", comment: "A hint in the middle of a step in the getting-started guide, a card in the window. Keep youtube as it is: it's what to type."),
                           note: String(localized: "Just the word", comment: "Under the hint to type youtube, in the getting-started guide, a card in the window."), count: "", isDone: false, isFinal: false, target: "bar")
        }
        if task.id == "peek", controller.hasMiniFromPage {
            return Display(keys: ["Esc"], title: String(localized: "Close it", comment: "A hint in the middle of a step in the getting-started guide, a card in the window, while a link is open in Zigzag Mini, the small window over the page. The Esc key is shown beside it."),
                           note: Self.keepMiniNote, count: "", isDone: false, isFinal: false, target: "mini")
        }
        if task.id == "peek" { return Display(keys: task.keys, title: task.title, note: task.note, count: count, isDone: false, isFinal: false, target: "article", step: task.id) }
        // In the overview: what it's for is in front of you, so the hint is how to get back to a page.
        if task.id == "overview", controller.desk.isVisible {
            return Display(keys: [], title: String(localized: "Click a tab to go to it", comment: "A hint in the middle of a step in the getting-started guide, a card in the window, while the tab overview (every tab as a card) is open."),
                           note: String(localized: "Or press Esc to go back", comment: "Under a hint in the getting-started guide, a card in the window, while the tab overview is open. Esc is the key."), count: "", isDone: false, isFinal: false, target: "desk")
        }
        // The + opens a menu: the space is its last item.
        if task.id == "space", let menu = MenuPanel.current, menu.anchor === controller.sidebar.newSpaceAnchor {
            return Display(keys: [], title: String(localized: "Choose New Space", comment: "A hint in the middle of a step in the getting-started guide, a card in the window, while the menu of the sidebar's + is open. New Space is an item in that menu."),
                           note: "", count: "", isDone: false, isFinal: false, target: "addmenu")
        }
        // Names the very tab to drag, and a cursor in the window shows the drag on it: a ring alone reads as the tab
        // you're on.
        if task.id == "split" {
            let title = splitCandidate.map {
                let name = Self.shortName($0.title)
                return String(localized: "Drag “\(name)” onto the page", comment: "The split view step's title in the getting-started guide, a card in the window, naming the tab to drag. The name is a page's title.")
            } ?? task.title
            return Display(keys: [], title: title, note: String(localized: "It opens beside this one", comment: "Under the split view step's title in the getting-started guide, a card in the window."),
                           count: count, isDone: false, isFinal: false, target: "split", step: task.id)
        }
        // A space made in Settings leaves you where you were: the last step is then to go to the new one.
        if task.id == "switch", let index = Library.shared.yourSpaces.firstIndex(where: { $0.id == controller.tabManager.currentSpaceID }),
           !Tutorial.switchGoesBack(currentSpaceIndex: index) {
            return Display(keys: [], title: String(localized: "Switch to your new space", comment: "The last step's title in the getting-started guide, a card in the window, when you're still in the space you started in."),
                           note: task.note, count: count, isDone: false, isFinal: false, target: "switchNew", step: task.id)
        }
        return Display(keys: task.keys, title: task.title, note: task.note, count: count, isDone: false, isFinal: false, target: task.id, step: task.id)
    }

    /// Where to point.
    private func view(for target: String) -> NSView? {
        guard let controller else { return nil }
        let row = controller.tabManager.selectedTab.flatMap { controller.sidebar.list.row(for: $0) }
        switch target {
        case "newTab": return controller.sidebar.list.newTabRow
        case "bar": return controller.commandBar.panelView
        case "pin", "done.newTab", "done.pin": return row ?? controller.sidebar.list
        // Zigzag Mini is a window of its own, over the page.
        case "mini", "done.peek", "article": return controller.root.card
        case "split": return splitCandidate.flatMap { controller.sidebar.list.row(for: $0) }
        case "done.split", "overview", "done.overview": return controller.root.card
        case "space": return controller.sidebar.newSpaceAnchor
        case "editor": return SpaceEditorPanel.current
        case "addmenu": return MenuPanel.current
        case "switch": return controller.sidebar.firstDotAnchor
        case "switchNew": return controller.sidebar.lastDotAnchor
        case "done.space", "done.switch": return controller.sidebar.dotsAnchor
        default: return nil
        }
    }

    private func refresh(animated: Bool) {
        let now = display
        let key = "\(now)"
        if key != shown {
            shown = key
            if !now.isDone, !now.isFinal {
                if Tutorial.current?.id == "peek", lastStepID != "peek" {
                    openArticle()
                    if !hasSplitPartner { openSplitPartner() }
                }
                if ["overview", "split"].contains(Tutorial.current?.id), lastStepID != Tutorial.current?.id { openSplitPartner() }
                lastStepID = Tutorial.current?.id
            }
            // A different card (another step, done or finished): the old one leaves first, the new one arrives in its
            // own place. Only small changes within a card, like the bar's typing hints, move in place.
            let swap = animated && (now.isDone != shownDone || now.isFinal || (!now.count.isEmpty && now.count != shownCount))
            shownDone = now.isDone
            shownCount = now.count.isEmpty ? shownCount : now.count
            if swap {
                swapping = true
                swaps += 1
                let id = swaps
                Tokens.Motion.animate(Tokens.Motion.snap, evenFromKeyboard: true, { self.card.animator().alphaValue = 0 },
                                      completion: { [weak self] in self?.finishSwap(id) })
                // AppKit skips the completion of a fade with nothing to fade: the card comes back regardless.
                Timer.scheduledTimer(withTimeInterval: Tokens.Motion.snap.duration * Tokens.Motion.debugSlowdown + 0.1, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.finishSwap(id) }
                }
                // The ring and the demo go to the next step at once; only the card waits for its fade.
                layoutTour(now, animated: animated, movesCard: false)
                return
            }
            apply(now, animated: animated)
        }
        layoutTour(now, animated: animated, movesCard: !swapping)
    }

    /// The old card has faded: the new one arrives, once, for the latest swap only.
    private func finishSwap(_ id: Int) {
        guard swapping, id == swaps, !ending else { return }
        swapping = false
        let latest = display
        apply(latest, animated: false)
        layoutTour(latest, animated: false)
        card.alphaValue = 1
        card.present(arrival: .pop)
    }

    private var shownDone = false
    private var shownCount = ""
    private var swapping = false
    private var swaps = 0
    /// The step the card shows now, which Skip skips.
    private var shownStep: String?

    /// The ⇧-click step needs a page full of links: an article, opened for you, rather than asking you to find one.
    /// One already open in this space (the guide picked up at the next launch) is gone back to.
    private func openArticle() {
        guard let controller, controller.tabManager.selectedTab?.url?.host()?.hasSuffix("wikipedia.org") != true,
              let url = URL(string: "https://en.wikipedia.org/wiki/Web_browser") else { return }
        let manager = controller.tabManager
        if let open = manager.tabs(in: manager.currentSpaceID).first(where: {
            $0.url?.host()?.hasSuffix("wikipedia.org") == true && $0.url?.path == url.path
        }) {
            manager.select(open)
            return
        }
        controller.open(url, disposition: .foregroundTab, allowSwitch: false)
    }

    /// The page the guide opens to go beside yours: its own, so the step never names some other tab of yours.
    /// Wikipedia sends it on to "Split screen (computing)", so any of its Split screen pages counts.
    private static let splitPartnerURL = URL(string: "https://en.wikipedia.org/wiki/Split_screen_(computer_graphics)")!

    /// The guide's own pages: the ⇧-click step's article and the one opened to go beside it.
    private static func isGuidePage(_ url: URL?) -> Bool {
        guard let url, url.host()?.hasSuffix("wikipedia.org") == true else { return false }
        return url.path.hasPrefix("/wiki/Split_screen") || url.path.hasPrefix("/wiki/Web_browser")
    }

    /// The guide's other page, once open, if it can go beside the one you're on. Either one: the overview step
    /// may have left you on the second.
    private var splitCandidate: Tab? {
        guard let controller, let current = controller.tabManager.selectedTab else { return nil }
        let manager = controller.tabManager
        return manager.tabs(in: manager.currentSpaceID).first {
            $0 !== current && Self.isGuidePage($0.url) && manager.split(for: $0) == nil && manager.canSplit(current, with: $0)
        }
    }

    /// A tab's title without its site's name or an aside ("Split screen (computing) - Wikipedia" is "Split screen"),
    /// short enough for the card.
    private static func shortName(_ title: String) -> String {
        var name = title
        for separator in [" - ", " – ", " — ", " | "] {
            if let range = name.range(of: separator, options: .backwards), range.lowerBound > name.startIndex {
                name = String(name[..<range.lowerBound])
                break
            }
        }
        if name.hasSuffix(")"), let open = name.range(of: " (", options: .backwards), open.lowerBound > name.startIndex {
            name = String(name[..<open.lowerBound])
        }
        return name.count > 28 ? String(name.prefix(27)).trimmingCharacters(in: .whitespaces) + "…" : name
    }

    /// The guide's second page is open in this space already.
    private var hasSplitPartner: Bool {
        guard let controller else { return false }
        let manager = controller.tabManager
        return manager.tabs(in: manager.currentSpaceID).contains { $0.url?.host()?.hasSuffix("wikipedia.org") == true && $0.url?.path.hasPrefix("/wiki/Split_screen") == true }
    }

    /// Split View needs a second ordinary tab: the guide opens its own, behind this one.
    private func openSplitPartner() {
        guard let controller, splitCandidate == nil else { return }
        controller.open(Self.splitPartnerURL, disposition: .backgroundTab, allowSwitch: false)
    }

    private func apply(_ d: Display, animated: Bool) {
        caps.forEach { $0.0.removeFromSuperview() }
        caps = []
        let asking = d.asksToEnd
        for key in asking ? [] : d.keys {
            // Drawn as Zigzag's other keycaps are: a faint fill with a hairline edge, the key in the card's ink.
            let cap = ColorView(color: Tokens.Color.keyCapFill)
            cap.wantsLayer = true
            cap.layer?.cornerRadius = Tokens.Tour.controlRadius
            cap.layer?.cornerCurve = .continuous
            cap.layer?.borderWidth = Tokens.Metric.hairline
            card.effectiveAppearance.performAsCurrentDrawingAppearance { cap.layer?.borderColor = Tokens.Color.keyCapEdge.cgColor }
            let label = Label(key, font: Tokens.Font.heading(.medium), color: Tokens.Color.textPrimary)
            label.alignment = .center
            cap.addSubview(label)
            card.addSubview(cap)
            caps.append((cap, label))
        }
        shownStep = asking ? nil : d.step
        let words = asking ? (title: Self.askTitle, note: Self.askNote) : (title: d.title, note: d.note)
        // New words in the same card (the bar's typing hints) cross-fade in rather than swapping in one frame.
        if animated, title.stringValue != words.title || note.stringValue != words.note {
            for label in [title, note] {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = Tokens.Motion.Role.state.duration() * Tokens.Motion.debugSlowdown
                fade.timingFunction = Tokens.Motion.easeOut
                label.layer?.add(fade, forKey: "words")
            }
        }
        title.stringValue = words.title
        note.stringValue = words.note
        step.stringValue = d.count
        check.isHidden = !d.isDone || asking
        // Mid-step hints are part of a step: Skip stays in its place but can't be pressed there.
        skip.isHidden = asking || d.isDone || d.isFinal || d.count.isEmpty
        skip.isEnabled = d.step != nil
        close.isHidden = asking || d.isFinal
        countShown = !(asking || d.isDone || d.isFinal || d.count.isEmpty)
        step.isHidden = !countShown
        [keepGoing, endTour].forEach { $0.isHidden = !asking }
        watchAnswerKeys(asking)
        if asking { keepGoing.stateDidChange(animated: false) }
        finish.isHidden = !d.isFinal
        card.radius = d.isFinal ? Tokens.Radius.large : Tokens.Tour.cardRadius
        if d.isFinal { finish.stateDidChange(animated: false) }
        note.isHidden = d.isFinal || words.note.isEmpty
        [wordmark, letter, signature].forEach { $0.isHidden = !d.isFinal }
        title.alignment = d.isFinal ? .center : .left
        title.font = d.isFinal ? Brand.displayFont(Tokens.TypeSize.display) : Tokens.Font.title()
        if animated {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Tokens.Motion.snap.duration
            fade.timingFunction = Tokens.Motion.snap.timing
            card.layer?.add(fade, forKey: "step")
        }
    }

    override func layout() {
        super.layout()
        layoutTour(display, animated: false)
    }

    /// Whether the card says which step this is, room allowing.
    private var countShown = false
    /// Whether the card is stacked: its words across the whole card, on as many lines as they need, and the keys,
    /// Skip and × in a row under them, where one row has no room for them all.
    private var stacked = false

    /// The card's size, no wider than `room` (the page, less its margins): where one row doesn't fit, the card stacks,
    /// as wide as the steps' words, so every word still reads and the card stays over the page and off the sidebar. The
    /// count gives way only where even a line of its own has no room.
    private func pillSize(_ d: Display, room: CGFloat) -> NSSize {
        guard !d.isFinal else { return pillSize(d) }
        step.isHidden = !countShown
        stacked = false
        var size = pillSize(d)
        // Longer words than the steps' (a done note, a page's name) widen it, and the question over them keeps that width.
        let words = max(title.inkWidth, d.note.isEmpty ? 0 : note.inkWidth) + Tokens.Tour.stackLead * 2
        let asked = d.asksToEnd && askedHeight > 0 ? askedWidth : 0
        let width = max(Tokens.Tour.minCardWidth, min(max(stepsWidths.stacked, words, asked), floor(room)))
        if d.asksToEnd {
            // Over a stacked card, or with no room for one row: the words on top, the answers in a row under them.
            if askedHeight > 0 || size.width > room {
                stacked = true
                // Its own height, not the step's: no gap between the words and the answers. The card glides to it.
                let extra = answersStack(width) ? Tokens.Tour.controlSide + Tokens.Tour.answerGap : 0
                size = NSSize(width: width, height: stackedHeight(d, width: width) + extra)
            }
        } else if size.width > room {
            stacked = true
            if ceil(step.inkWidth) > width - Tokens.Tour.inset * 2 { step.isHidden = true }
            size = NSSize(width: width, height: stackedHeight(d, width: width))
        }
        size.width = max(Tokens.Tour.minCardWidth, min(size.width, floor(room)))
        return size
    }

    /// A stacked card's height at `width`: the count, the title and the note on as many lines as they take, then the
    /// row. As tall as the tallest step's in this language, so it doesn't jump from step to step.
    private func stackedHeight(_ d: Display, width: CGFloat) -> CGFloat {
        typealias T = Tokens.Tour
        let frame = stackedWordsWidth(width)
        // Measured as they'll be drawn: wrapping, not cut at the end of one line.
        [title, note].forEach { $0.fitLines(frame) }
        var words = title.height(forWidth: frame) + (d.note.isEmpty ? 0 : 2 + note.height(forWidth: frame))
        if !step.isHidden { words += ceil(step.lineHeight) + 2 }
        if !d.isDone, !step.isHidden { words = max(words, stepsWords(frame)) }
        return stackedWordsTop + words + T.stackGap + T.controlSide + T.inset
    }

    /// A stacked card's words' frame width: `stackLead` in from both sides.
    private func stackedWordsWidth(_ width: CGFloat) -> CGFloat { width - Tokens.Tour.stackLead * 2 + Label.inset * 2 }

    /// Where a stacked card's first line box starts, so its caps' top is `stackLead` down.
    private var stackedWordsTop: CGFloat {
        let first: NSTextField = step.isHidden ? title : step
        return ((Tokens.Tour.stackLead - first.capsSpan.top) * 2).rounded() / 2
    }

    /// The tallest step's count, title and note, stacked in a frame this wide.
    private func stepsWords(_ frame: CGFloat) -> CGFloat {
        if let known = stepsWordsHeights[frame] { return known }
        let words = Label("", font: title.font ?? Tokens.Font.title(), color: Tokens.Color.textPrimary)
        let under = Label("", font: note.font ?? Tokens.Font.body(), color: Tokens.Color.textPrimary)
        [words, under].forEach { $0.wrapWhenLong() }
        let tallest = Tutorial.tasks.map { task -> CGFloat in
            words.stringValue = task.title
            under.stringValue = task.note
            [words, under].forEach { $0.fitLines(frame) }
            return ceil(step.lineHeight) + 2 + words.height(forWidth: frame) + (task.note.isEmpty ? 0 : 2 + under.height(forWidth: frame))
        }.max() ?? 0
        stepsWordsHeights[frame] = tallest
        return tallest
    }
    private var stepsWordsHeights: [CGFloat: CGFloat] = [:]

    /// The keys' width (or the done mark's), before the words.
    private func leadWidth(_ d: Display) -> CGFloat {
        guard !d.isDone else { return Tokens.Tour.checkInk }
        return caps.map { max(Tokens.Tour.keySide, $0.1.inkWidth + Tokens.Space.x4) }.reduce(0, +) + CGFloat(max(caps.count - 1, 0)) * Tokens.Tour.keyGap
    }

    private func pillSize(_ d: Display) -> NSSize {
        if d.isFinal {
            typealias F = Tokens.Tour
            let inner = F.finalWidth - F.finalPad * 2
            let lh = ceil(letter.sizeThatFits(NSSize(width: inner, height: 400)).height)
            return NSSize(width: F.finalWidth, height: F.finalPad + F.finalWordmark + Tokens.Space.x6 + F.finalTitleHeight + Tokens.Space.x3 + lh
                          + Tokens.Space.x3 + signature.lineHeight + Tokens.Space.x8 + Tokens.Space.x10 + F.finalPad)
        }
        if d.asksToEnd {
            // As wide as the card it asks over, and as every step's.
            return NSSize(width: max(ceil(askWidth(text: max(title.inkWidth, note.inkWidth))), stepsWidths.row, askedWidth), height: Tokens.Tour.rowHeight)
        }
        let text = max(title.inkWidth, d.note.isEmpty ? 0 : note.inkWidth)
        let width = cardWidth(lead: leadWidth(d), text: text, skips: !skip.isHidden, ends: !close.isHidden,
                              count: step.isHidden ? nil : step.inkWidth)
        let row = d.note.isEmpty ? Tokens.Tour.rowHeight : Tokens.Tour.rowWithNoteHeight
        // One width for every step, so the card never jumps; only a longer hint grows it.
        return NSSize(width: max(ceil(width), stepsWidths.row), height: row)
    }

    /// A step card's width for its keys (or check), its words, and what's at its end.
    private func cardWidth(lead: CGFloat, text: CGFloat, skips: Bool, ends: Bool, count: CGFloat?) -> CGFloat {
        typealias T = Tokens.Tour
        var width = T.inset + (lead > 0 ? lead + T.leadGap : 0) + text
        if let count { width += T.wordsGap + ceil(count) + T.countGap } else if skips || ends { width += T.wordsGap }
        if skips { width += skip.fittingWidth + (ends ? T.skipGap : 0) }
        if ends { width += T.controlSide }
        return width + T.inset
    }

    /// The question's width for its words: they, then Keep Going and End Tour.
    private func askWidth(text: CGFloat) -> CGFloat {
        typealias T = Tokens.Tour
        return T.inset + text + T.wordsGap + keepGoing.fittingWidth + T.answerGap + endTour.fittingWidth + T.inset
    }

    /// The widest step's card in this language, on one row (at least `cardWidth`) and stacked, the question × asks
    /// included: every step's card is this wide.
    private lazy var stepsWidths: (row: CGFloat, stacked: CGFloat) = {
        let key = Label("", font: Tokens.Font.heading(.medium), color: Tokens.Color.textPrimary)
        let words = Label("", font: title.font ?? Tokens.Font.title(), color: Tokens.Color.textPrimary)
        let under = Label("", font: note.font ?? Tokens.Font.body(), color: Tokens.Color.textPrimary)
        let count = Label("", font: step.font ?? Tokens.Font.small(), color: Tokens.Color.textPrimary)
        let steps = Tutorial.tasks.count
        var row = Self.cardWidth, stacked: CGFloat = 0
        for (index, task) in Tutorial.tasks.enumerated() {
            let keys = task.keys.map { k -> CGFloat in key.stringValue = k; return max(Tokens.Tour.keySide, key.inkWidth + Tokens.Space.x4) }.reduce(0, +)
                + CGFloat(max(task.keys.count - 1, 0)) * Tokens.Tour.keyGap
            words.stringValue = task.title
            under.stringValue = task.note
            count.stringValue = String(localized: "Step \(index + 1) of \(steps)", comment: "Which step of the getting-started guide, a card in the window this is, like Step 2 of 7.")
            let text = max(words.inkWidth, task.note.isEmpty ? 0 : under.inkWidth)
            row = max(row, ceil(cardWidth(lead: keys, text: text, skips: true, ends: true, count: count.inkWidth)))
            // Stacked, the words have a line of their own, over the row of keys, Skip and ×.
            stacked = max(stacked, text + Tokens.Tour.stackLead * 2, ceil(cardWidth(lead: keys, text: 0, skips: true, ends: true, count: nil)))
        }
        words.stringValue = Self.askTitle
        under.stringValue = Self.askNote
        let ask = max(words.inkWidth, under.inkWidth)
        return (max(row, ceil(askWidth(text: ask))), max(stacked, ask + Tokens.Tour.stackLead * 2))
    }()

    private func layoutTour(_ d: Display, animated: Bool, movesCard: Bool = true) {
        let target = view(for: d.target)
        // Out first, so the ring goes where the sidebar is, not where it hides.
        pointsIntoSidebar = !d.isFinal && controller.map { target?.isDescendant(of: $0.sidebar) == true } ?? false
        if pointsIntoSidebar { controller?.root.reveal(true) }
        if let target, ["newTab", "pin", "split"].contains(d.target) { scrollIntoSight(target) }
        let visible = target.flatMap { $0.window != nil ? shownRect(of: $0) : nil }
        // In the sidebar the ring stays a few points clear of its edges, closing its gap if it must.
        let sidebarArea = controller.map { $0.sidebar.convert($0.sidebar.bounds, to: self).insetBy(dx: Tokens.Space.x1, dy: Tokens.Space.x1) }
        let hole = Tutorial.ringRect(visible: visible, within: pointsIntoSidebar ? sidebarArea ?? bounds : bounds,
                                       margin: pointsIntoSidebar ? 0 : Tokens.Metric.hairline) ?? .zero
        // Nothing is dimmed: the window stays as it is, and a ring marks only small things to click.
        let page = controller?.root.cardFrame ?? bounds
        // Never under a Zigzag Mini or the space editor.
        let covers = coveringRects
        let ringed = hole != .zero && !d.isDone && !d.isFinal && hole.width < page.width * 0.6 && !["bar", "editor", "mini", "addmenu"].contains(d.target)
            && !covers.contains { $0.intersects(hole) }
        // Something as small as a space's dot gets a round ring; anything bigger, its own corner and curve, grown by
        // the gap and the ring.
        let round = max(hole.width, hole.height) < Tokens.Tour.ringRoundBelow
        let radius = round ? min(hole.width, hole.height) / 2
            : visible.map { Tutorial.ringRadius(inner: target?.layer?.cornerRadius ?? 0, visible: $0, ring: hole, fallback: Tokens.Radius.tile) } ?? Tokens.Radius.tile
        let curve: CALayerCornerCurve = round ? .circular : (target?.layer?.cornerRadius ?? 0) > 0 ? target?.layer?.cornerCurve ?? .continuous : .continuous
        // Pulses only when it lands on something new, never on every layout.
        if ringed, d.target != pulsedTarget { pulsedTarget = d.target; pulse(true) } else if !ringed { pulsedTarget = nil; pulse(false) }
        demo.show(covers.isEmpty ? gesture(for: d, target: target, hole: hole, ringed: ringed, page: page) : nil, in: self)
        let motion = Tokens.Motion.gentle
        let wasRinged = !ring.isHidden
        // This runs on every look at what you're doing; touching the layers only when something moved keeps
        // the window from redrawing several times a second while nothing changes.
        Tokens.Motion.withoutAnimation {
            if ring.isHidden == ringed { ring.isHidden = !ringed }
            if ring.cornerCurve != curve { ring.cornerCurve = curve }
        }
        if ringed, ring.frame != hole || ring.cornerRadius != radius {
            // From one thing to the next it glides there; a ring that just showed up is simply there.
            let glides = animated && wasRinged && !Tokens.Motion.reduceMotion
            CATransaction.begin()
            CATransaction.setDisableActions(!glides)
            CATransaction.setAnimationDuration(motion.duration)
            CATransaction.setAnimationTimingFunction(motion.timing)
            ring.frame = hole
            ring.cornerRadius = radius
            CATransaction.commit()
        }
        guard movesCard else { return }

        // The card stays over the page, and off the sidebar where it's slid out over the page to point into it.
        // A window running past the screen's edge keeps it on the part you can see.
        let seen = shownOnScreen
        var cardArea = page.intersection(seen).isNull ? page : page.intersection(seen)
        if let root = controller?.root, root.isSidebarFloatingVisible {
            let sidebar = root.sidebarContainer.convert(root.sidebarContainer.bounds, to: self)
            if root.sidebarOnRight {
                if sidebar.minX > cardArea.minX, sidebar.minX < cardArea.maxX {
                    cardArea = NSRect(x: cardArea.minX, y: cardArea.minY, width: sidebar.minX - cardArea.minX, height: cardArea.height)
                }
            } else if sidebar.maxX > cardArea.minX, sidebar.maxX < cardArea.maxX {
                cardArea = NSRect(x: sidebar.maxX, y: cardArea.minY, width: cardArea.maxX - sidebar.maxX, height: cardArea.height)
            }
        }
        let margin = Tokens.Space.x8
        var size = pillSize(d, room: cardArea.width - margin * 2)
        var frame: NSRect
        if d.isFinal {
            // Centered on the page, its middle a little above the page's.
            frame = NSRect(x: pageCentered(size.width, in: cardArea), y: cardArea.minY + max(Tokens.Space.x12, floor(cardArea.height * 0.4 - size.height / 2)),
                           width: size.width, height: size.height)
        } else if d.target == "bar", hole != .zero {
            // Right under the address bar while it's open, where your eyes are.
            frame = NSRect(x: hole.midX - size.width / 2, y: hole.maxY + Tokens.Space.x3, width: size.width, height: size.height)
        } else {
            // Otherwise a bar at the bottom middle of the page, never over what you need to click.
            frame = NSRect(x: pageCentered(size.width, in: cardArea), y: cardArea.maxY - size.height - margin, width: size.width, height: size.height)
            // Never over the +'s menu: beside it instead.
            if d.target == "addmenu", hole != .zero, frame.intersects(hole) { frame.origin.x = hole.maxX + Tokens.Space.x4 }
        }
        // Beside a Zigzag Mini or the space editor, never under it: they're windows and panels above the guide.
        if !covers.isEmpty, let spot = Tutorial.cardSpot(frame, page: cardArea, window: seen.insetBy(dx: Tokens.Space.x4, dy: Tokens.Space.x4),
                                                          covers: covers, margin: Tokens.Space.x4, minWidth: Tokens.Tour.minCardWidth) {
            if spot.width < size.width { size = pillSize(d, room: spot.width) }
            // Narrower, it takes more lines and grows upward, its foot where it was.
            frame = NSRect(x: floor(spot.midX - size.width / 2), y: spot.maxY - size.height, width: size.width, height: size.height)
        }
        // Whole, on the part of the window you can see.
        let room = seen.insetBy(dx: Tokens.Space.x4, dy: Tokens.Space.x4)
        frame.origin.x = min(max(room.minX, frame.origin.x), room.maxX - size.width)
        frame.origin.y = min(max(room.minY, frame.origin.y), room.maxY - size.height)
        // With Reduce Motion the card simply appears in its new place.
        if animated, card.frame != frame {
            // What's in it is laid out for the new size at once and glides along, so nothing sticks out on the way.
            card.glide(to: frame, duration: motion.duration, timing: motion.timing) { self.layoutPill(d, in: frame.size) }
        } else {
            if card.frame != frame { card.frame = frame }
            layoutPill(d, in: frame.size)
        }
    }

    /// What's over the page while a step is under way, here: a Zigzag Mini from this window and the space editor.
    private var coveringRects: [NSRect] {
        guard let controller, let window else { return [] }
        var rects = MiniWindowController.all.compactMap { mini -> NSRect? in
            guard mini.source === controller, mini.holdsPage, let shown = mini.window, shown !== window else { return nil }
            return convert(window.convertFromScreen(shown.frame), from: nil)
        }
        if let editor = SpaceEditorPanel.current, editor.window === window { rects.append(convert(editor.bounds, from: editor)) }
        return rects.filter { !$0.isEmpty }
    }

    /// Where a view is, here, cut to what the scroll views around it show: a row scrolled half away is ringed only
    /// where you can see it.
    private func shownRect(of view: NSView) -> NSRect {
        var rect = view.convert(view.bounds, to: self)
        var ancestor = view.superview
        while let current = ancestor {
            if current is NSClipView { rect = rect.intersection(current.convert(current.bounds, to: self)) }
            ancestor = current.superview
        }
        return rect.isNull ? .zero : rect
    }

    /// The row to ring, scrolled into sight once if the list has it out of view.
    private weak var scrolledTo: NSView?
    private func scrollIntoSight(_ target: NSView) {
        guard target !== scrolledTo, target.window != nil else { return }
        scrolledTo = target
        if shownRect(of: target).height < target.bounds.height { target.scrollToVisible(target.bounds) }
    }

    static let cardWidth = Tokens.Tour.cardWidth
    /// When Skip was last pressed.
    private var lastSkip = Date.distantPast
    /// The step whose ring last pulsed.
    private var pulsedTarget: String?

    /// The ring breathes until you do what it marks, so it's never missed, however long you take.
    private func pulse(_ on: Bool) {
        guard on, !Tokens.Motion.reduceMotion else {
            if ring.animation(forKey: "pulse") != nil { ring.removeAnimation(forKey: "pulse") }
            return
        }
        guard ring.animation(forKey: "pulse") == nil else { return }
        let beat = CABasicAnimation(keyPath: "opacity")
        beat.fromValue = 1
        beat.toValue = 0.45
        beat.duration = Tokens.Motion.Ambient.beat
        beat.autoreverses = true
        beat.repeatCount = .infinity
        beat.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ring.add(beat, forKey: "pulse")
    }

    /// What the step is shown doing: the drag, click or swipe it asks for, on the real thing.
    private func gesture(for d: Display, target: NSView?, hole: NSRect, ringed: Bool, page: NSRect) -> TourDemo.Gesture? {
        guard !d.isDone, !d.isFinal, !isAside, let controller else { return nil }
        let center = CGPoint(x: hole.midX, y: hole.midY)
        switch d.target {
        case "split":
            // Picks up the ringed tab and drops it on the page's right half, where it would open.
            guard ringed, let target else { return nil }
            let drop = NSRect(x: page.midX, y: page.minY, width: page.width / 2, height: page.height)
                .insetBy(dx: Tokens.Metric.dropInset * 2, dy: Tokens.Metric.dropInset * 2)
            return .drag(row: target, from: CGPoint(x: hole.minX + Tokens.Tour.ringOutset, y: hole.minY + Tokens.Tour.ringOutset), drop: drop)
        case "space":
            return ringed ? .click(at: center, holding: nil) : nil
        case "switch", "switchNew":
            // Two fingers across the sidebar's list, toward the space to go to: back to the first (to the left, so
            // they go right), or on to the new one (to the right, so they go left).
            let list = controller.sidebar.list.convert(controller.sidebar.list.bounds, to: self)
            let band = NSRect(x: list.minX, y: list.minY + min(list.height, 240) / 2 - 20, width: list.width, height: 40)
            return list.width > 0 ? .swipe(across: band, toRight: d.target == "switch") : nil
        case "article":
            findShiftClickLink()
            return shiftClickLink.map { .click(at: $0, holding: "⇧") }
        default:
            return nil
        }
    }

    /// Finds a link in the article you can see, for the ⇧-click step to click on, now and then as you scroll.
    private func findShiftClickLink() {
        guard Date().timeIntervalSince(shiftClickLinkAsked) > 1, let webView = controller?.selectedWebView else { return }
        shiftClickLinkAsked = Date()
        let script = """
        (() => {
          const links = document.querySelectorAll('#mw-content-text p a[href^="/wiki/"], main p a[href], article p a[href], p a[href]');
          for (const a of links) {
            const r = a.getBoundingClientRect();
            if (r.width > 24 && r.top > 80 && r.bottom < innerHeight * 0.6) return [r.left + Math.min(r.width / 2, 40), r.top + r.height / 2];
          }
          return null;
        })()
        """
        webView.runOwnScript(script) { [weak self, weak webView] answer in
            let result = try? answer.get()
            MainActor.assumeIsolated {
                guard let self, let webView, let point = result as? [Double], point.count == 2 else { self?.shiftClickLink = nil; return }
                let zoom = webView.pageZoom * webView.magnification
                let inPage = NSPoint(x: point[0] * zoom, y: point[1] * zoom)
                let flipped = webView.isFlipped ? inPage : NSPoint(x: inPage.x, y: webView.bounds.height - inPage.y)
                let spot = webView.convert(flipped, to: self)
                guard spot != self.shiftClickLink else { return }
                self.shiftClickLink = spot
                self.needsLayout = true
            }
        }
    }

    /// Centered on the page it sits on (the part of it on screen), kept inside it.
    private func pageCentered(_ width: CGFloat, in page: NSRect) -> CGFloat {
        let margin = Tokens.Space.x8
        return min(max(page.minX + margin, floor(page.midX - width / 2)), page.maxX - width - margin)
    }

    /// The part of the window on its screen, here: all of it, unless it runs past the screen's edge.
    private var shownOnScreen: NSRect {
        guard let window, let screen = window.screen else { return bounds }
        let shown = bounds.intersection(convert(window.convertFromScreen(screen.visibleFrame), from: nil))
        return shown.width < Tokens.Tour.minCardWidth || shown.height < Tokens.Space.x16 ? bounds : shown
    }

    /// The narrowest width that keeps the note on as many lines as `inner` does, so its lines come out even.
    private func balancedLetterWidth(_ inner: CGFloat) -> CGFloat {
        func height(_ w: CGFloat) -> CGFloat { ceil(letter.sizeThatFits(NSSize(width: w, height: 400)).height) }
        let goal = height(inner)
        var low = inner / 2, high = inner
        while high - low > 1 {
            let mid = floor((low + high) / 2)
            if height(mid) <= goal { high = mid } else { low = mid }
        }
        return ceil(high)
    }

    private func layoutPill(_ d: Display, in size: NSSize) {
        let width = size.width
        if d.isFinal {
            typealias F = Tokens.Tour
            let pad = F.finalPad, inner = width - pad * 2
            // One calm surface, centered: the wordmark, the title, the note and who wrote it, then the way out.
            let wh = F.finalWordmark
            wordmark.frame = NSRect(x: (width - wh * WordmarkView.aspect) / 2, y: pad, width: wh * WordmarkView.aspect, height: wh)
            title.frame = NSRect(x: pad, y: wordmark.frame.maxY + Tokens.Space.x6, width: inner, height: F.finalTitleHeight)
            let lw = balancedLetterWidth(inner)
            let lh = ceil(letter.sizeThatFits(NSSize(width: lw, height: 400)).height)
            letter.frame = NSRect(x: floor((width - lw) / 2), y: title.frame.maxY + Tokens.Space.x3, width: lw, height: lh)
            signature.frame = NSRect(x: pad, y: letter.frame.maxY + Tokens.Space.x3, width: inner, height: signature.lineHeight)
            finish.frame = NSRect(x: pad, y: signature.frame.maxY + Tokens.Space.x8, width: inner, height: Tokens.Space.x10)
            return
        }
        typealias T = Tokens.Tour
        let p = T.inset, side = T.controlSide
        // Stacked, the keys, Skip and × are the card's usual row at its bottom, the words above it.
        let isStacked = stacked
        let top: CGFloat = isStacked ? size.height - T.rowHeight : 0
        let height = size.height - top
        [title, note].forEach { $0.fitLines(isStacked ? stackedWordsWidth(width) : .greatestFiniteMagnitude) }
        var x = p
        if d.isDone, !d.asksToEnd {
            // The circle, not its frame, `inset` from the edge.
            let c = T.checkSide, margin = (T.checkSide - T.checkInk) / 2
            check.frame = NSRect(x: x - margin, y: top + (height - c) / 2, width: c, height: c)
            x = check.frame.maxX - margin + T.leadGap
        }
        for (cap, label) in caps {
            let w = max(T.keySide, label.inkWidth + Tokens.Space.x4)
            cap.frame = NSRect(x: x, y: top + (height - T.keySide) / 2, width: w, height: T.keySide)
            label.frame = NSRect(x: 0, y: label.centeredY(in: T.keySide), width: w, height: label.lineHeight)
            x += w + T.keyGap
        }
        if !caps.isEmpty { x += T.leadGap - T.keyGap }
        // Nothing before the words on a row with round ends: in by the curve, as the answers' words are at the right.
        if x == p, !isStacked { x = T.wordsLead }
        // From the right edge in: End Tour's ×, Skip, then the step count.
        close.frame = NSRect(x: width - p - side, y: top + (height - side) / 2, width: side, height: side)
        let sw = skip.fittingWidth
        skip.frame = NSRect(x: (close.isHidden ? width - p : close.frame.minX - T.skipGap) - sw, y: top + (height - side) / 2, width: sw, height: side)
        let cw = ceil(step.inkWidth) + Label.inset * 2
        step.frame = NSRect(x: skip.frame.minX - T.countGap - cw + Label.inset, y: top + step.centeredY(in: height), width: cw, height: step.lineHeight)
        // The question's buttons as macOS orders them: Keep Going, the default, at the edge, End Tour before it.
        let ew = endTour.fittingWidth, kw = keepGoing.fittingWidth
        keepGoing.frame = NSRect(x: width - p - kw, y: top + (height - side) / 2, width: kw, height: side)
        endTour.frame = NSRect(x: keepGoing.frame.minX - T.answerGap - ew, y: top + (height - side) / 2, width: ew, height: side)
        // The words take what's left, ending in "…" when the card is as narrow as the page.
        if d.asksToEnd, answersStack(width) {
            // One above the other across the card, the default on top as in Mac alerts.
            endTour.frame = NSRect(x: p, y: size.height - p - side, width: width - p * 2, height: side)
            keepGoing.frame = NSRect(x: p, y: endTour.frame.minY - T.answerGap - side, width: width - p * 2, height: side)
        }
        let right = d.asksToEnd ? endTour.frame.minX : !step.isHidden ? step.frame.minX + Label.inset : !skip.isHidden ? skip.frame.minX
            : !close.isHidden ? close.frame.minX : width - p + T.wordsGap
        let room = max(0, right - T.wordsGap - x)
        // The words' ink starts at `x`, past the label's own inset.
        let lx = x - Label.inset
        if note.isHidden {
            title.frame = NSRect(x: lx, y: top + title.centeredY(in: height), width: min(title.inkWidth, room) + Label.inset * 2, height: title.lineHeight)
        } else {
            // Title, and the why beneath it, as one block in the middle.
            let block = title.lineHeight + 2 + note.lineHeight
            title.frame = NSRect(x: lx, y: top + (height - block) / 2, width: min(title.inkWidth, room) + Label.inset * 2, height: title.lineHeight)
            note.frame = NSRect(x: lx, y: title.frame.maxY + 2, width: min(note.inkWidth, room) + Label.inset * 2, height: note.lineHeight)
        }
        guard isStacked else { return }
        // The count, the title and the note, each across the card, clear of its top corners' curve.
        let frame = stackedWordsWidth(width), lead = T.stackLead - Label.inset
        var y = stackedWordsTop
        if !step.isHidden {
            step.frame = NSRect(x: lead, y: y, width: ceil(step.inkWidth) + Label.inset * 2, height: step.lineHeight)
            y = step.frame.maxY + 2
        }
        let th = title.height(forWidth: frame)
        title.frame = NSRect(x: lead, y: y, width: frame, height: th)
        if !note.isHidden {
            note.frame = NSRect(x: lead, y: title.frame.maxY + 2, width: frame, height: note.height(forWidth: frame))
        }
    }
}

/// End Tour on a step's card: a drawn × in a soft circle, as the quit card's Cancel is filled.
private final class TourEndButton: InteractiveView {
    private let glyph = CrossView()

    init(name: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: Tokens.Tour.controlSide, height: Tokens.Tour.controlSide))
        pressSinks = true
        layer?.cornerRadius = Tokens.Tour.controlSide / 2
        layer?.cornerCurve = .circular
        glyph.side = Tokens.Tour.endGlyph
        glyph.stroke = Tokens.Tour.endStroke
        glyph.setAccessibilityElement(false)
        addSubview(glyph)
        toolTip = name
        setAccessibilityLabel(name)
        setAccessibilityRole(.button)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        glyph.frame = bounds
    }

    override func stateDidChange(animated: Bool) {
        applyButtonLook(.primary, tint: Tokens.Color.softControlFill)
        glyph.tint = isHovered || isPressed ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
    }

    #if DEBUG
    var debugInkBox: NSRect { NSRect(x: bounds.midX - glyph.side / 2, y: bounds.midY - glyph.side / 2, width: glyph.side, height: glyph.side) }
    #endif
}

#if DEBUG
extension GuidedTour {
    static var debugCurrent: GuidedTour? { current }
    /// One look at what you're doing, without animation, as the watch does it.
    func debugTick() { tick(animated: false) }
    /// The card, in screen coordinates.
    var debugCardOnScreen: NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(card.frame, to: nil))
    }
    var debugCardFrame: NSRect { card.frame }
    var debugTitle: String { title.stringValue }
    var debugIsDone: Bool { !check.isHidden }
    var debugShownStep: String? { shownStep }
    var debugIsSwapping: Bool { swapping }
    var debugRing: NSRect? { ring.isHidden ? nil : ring.frame }
    var debugCardAlpha: CGFloat { card.alphaValue }
    var debugFinish: PillButton { finish }
    var debugSkip: PillButton { skip }
    var debugEnd: NSView { close }
    var debugCaps: [NSView] { caps.map(\.0) }
    var debugStepCount: Label { step }
    /// Where the row of keys, Skip and × starts from the card's top: below the words when stacked, else 0.
    var debugRowTop: CGFloat { stacked ? card.bounds.height - Tokens.Tour.rowHeight : 0 }
    var debugWords: [Label] { [title, note].filter { !$0.isHidden } }
    var debugCardRadius: CGFloat { card.radius }
    var debugCardView: NSView { card }
    var debugCheck: NSView { check }
    var debugAsksToEnd: Bool { asksToEnd }
    var debugIsEnding: Bool { ending }
    var debugKeepGoing: PillButton { keepGoing }
    var debugEndTour: PillButton { endTour }
    /// Draws a step's card with these words in place, at the bottom of the page as the guide places it.
    func debugShowCard(keys: [String], title: String, note: String, count: String, done: Bool = false, hint: Bool = false) {
        let d = Display(keys: keys, title: title, note: note, count: count, isDone: done, isFinal: false, target: "", step: done || hint ? nil : "debug")
        debugDisplay = d
        shown = "\(d)"
        apply(d, animated: false)
        layoutTour(d, animated: false)
    }
}
#endif
