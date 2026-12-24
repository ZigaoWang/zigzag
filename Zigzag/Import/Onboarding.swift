import AppKit

/// First launch: a hello, then a few short steps on the brand's blue. Each has a title and one line, the thing to
/// do in the middle, and the same bottom row: Back, Skip, Next.
final class OnboardingView: NSView {
    var onFinish: (() -> Void)?

    /// The space's color comes later, in the browser itself, where you can see it on the real thing.
    enum Step: Int, CaseIterable { case hello, bring, sites, ads, ready }
    private(set) var step = Step.hello

    private let surface = BrandSurface()
    private var page: NSView?

    /// The browsers the import step lists; tests give it their own.
    static var detectSources: () -> [ImportCoordinator.Source] = { ImportCoordinator.detectedSources() }

    /// Set if Zigzag has to reopen to pick up a permission: onboarding then picks up on the import step.
    static var resumeOnBring: Bool {
        get { UserDefaults.standard.bool(forKey: "OnboardingResumeOnBring") }
        set { UserDefaults.standard.set(newValue, forKey: "OnboardingResumeOnBring") }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        surface.cornerRadius = 0
        surface.layer?.borderWidth = 0
        surface.showsWatermark = false
        addSubview(surface)
        SitesPicker.preload()
        PageShots.shared.start()
        show(Self.resumeOnBring ? .bring : .hello, animated: false)
        Self.resumeOnBring = false
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private var shell: StepPage?
    private var keyMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor { EventMonitors.remove(keyMonitor) }
        keyMonitor = nil
        guard window != nil else { return }
        keyMonitor = EventMonitors.add(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) == true ? nil : event
        }
    }

    /// Return presses Get Started or Continue, and Esc goes Back where there's a Back. Not while you type in a
    /// field or an input method is mid-word, nor from a control you've tabbed to, which presses itself.
    #if DEBUG
    /// For the debug bridge: Continue (or Import) on the current step, and the import step's choices.
    func debugNext() { _ = shell?.pressNext() }
    func debugKey(_ event: NSEvent) -> Bool { handleKey(event) }
    /// For tests: what Continue does with the step's answers, staying on it.
    func debugCommit() { shell?.debugContent.commit {} }
    func debugChoose(_ name: String, on: Bool) { (shell?.debugContent as? BringPicker)?.debugChoose(name, on: on) }
    /// For tests: macOS's panel answered with Allow for the named browser.
    func debugAllowed(_ name: String) { (shell?.debugContent as? BringPicker)?.debugAllowed(name) }
    /// For tests: a chosen file coming over, or done with `summary`, without reading it.
    func debugBring(_ file: URL, summary: ImportCoordinator.Summary? = nil) { (shell?.debugContent as? BringPicker)?.debugBring(file, summary: summary) }
    #endif

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let responder = window.firstResponder
        if responder is NSText || responder is InteractiveView || (responder as? NSTextInputClient)?.hasMarkedText() == true { return false }
        // Held a moment too long, it presses once, not the next step's button too.
        if event.isARepeat, [36, 76, 53].contains(event.keyCode) { return true }
        switch event.keyCode {
        case 36, 76: return (page as? HelloPage)?.pressStart() ?? shell?.pressNext() ?? false
        case 53: return shell?.pressBack() ?? false
        default: return false
        }
    }

    func show(_ next: Step, animated: Bool) {
        let forward = next.rawValue >= step.rawValue
        step = next
        window?.makeFirstResponder(nil)
        if next == .hello {
            let hello = HelloPage()
            hello.onStart = { [weak self] in self?.show(.bring, animated: true) }
            let old = page
            page = hello
            shell = nil
            hello.frame = bounds
            hello.autoresizingMask = [.width, .height]
            addSubview(hello)
            if animated, let old { slide(from: old, to: hello, forward: false) } else { old?.removeFromSuperview() }
            return
        }
        let content: StepContent
        let title: String, body: String
        switch next {
        case .bring:
            content = BringPicker()
            title = String(localized: "Bring your stuff over", comment: "Title of the welcome window’s import step.")
            body = String(localized: "Passwords, bookmarks and history. Your old browser stays as it is.", comment: "Line under the title of the welcome window’s import step.")
        case .sites:
            content = SitesPicker()
            title = String(localized: "Choose your favorite sites", comment: "Title of the welcome window’s step that picks favorite sites.")
            body = String(localized: "Each one stays at the top of your sidebar.", comment: "Line under the title of the welcome window’s step that picks favorite sites.")
        case .ads:
            content = AdsPicker()
            title = String(localized: "Block ads?", comment: "Title of the welcome window’s ad blocking step.")
            body = String(localized: "Zigzag has a blocker built in. Pages load faster, with fewer trackers.", comment: "Line under the title of the welcome window’s ad blocking step.")
        default:
            content = ReadyPicker()
            title = String(localized: "Make Zigzag your default browser?", comment: "Title of the welcome window’s last step.")
            body = String(localized: "Links from Mail, Messages and other apps will open here.", comment: "Line under the title of the welcome window’s last step. Mail and Messages are Apple’s apps.")
        }
        // The steps share one frame: moving between them changes only what's on it.
        let isNew = shell == nil
        let stepPage = shell ?? StepPage(count: Step.allCases.count - 1)
        shell = stepPage
        stepPage.onBack = { [weak self] in
            guard let self, let back = Step(rawValue: next.rawValue - 1) else { return }
            self.show(back, animated: true)
        }
        stepPage.onNext = { [weak self] in
            guard let self else { return }
            if let after = Step(rawValue: next.rawValue + 1) { self.show(after, animated: true) } else { self.onFinish?() }
        }
        if isNew {
            let old = page
            page = stepPage
            stepPage.frame = bounds
            stepPage.autoresizingMask = [.width, .height]
            addSubview(stepPage)
            stepPage.present(title: title, body: body, content: content, index: next.rawValue - 1, showsSkip: next != .ready,
                             forward: forward, animated: false)
            if animated, let old { arrive(from: old, to: stepPage) } else { old?.removeFromSuperview() }
        } else {
            stepPage.present(title: title, body: body, content: content, index: next.rawValue - 1, showsSkip: next != .ready,
                             forward: forward, animated: animated)
        }
    }

    /// From the welcome into the steps: one crossfade.
    private func arrive(from hello: NSView, to steps: StepPage) {
        addSubview(hello, positioned: .above, relativeTo: steps)
        steps.rise()
        Motion.fade(hello, from: 1, to: 0, duration: Tokens.Motion.standard, remove: true)
    }

    /// Moving on: the screen you're leaving drifts a little aside as it fades, the next arrives from the other
    /// side. One smooth ease-out, short, no bounce.
    private func slide(from old: NSView, to new: NSView, forward: Bool) {
        [old, new].forEach { $0.wantsLayer = true }
        guard let oldLayer = old.layer, let newLayer = new.layer else { old.removeFromSuperview(); return }
        // Going on, the next screen comes in from the right; going back, from the left. With Reduce Motion, a
        // cross-fade in place.
        let distance: CGFloat = Tokens.Motion.reduceMotion ? 0 : forward ? 24 : -24
        let curve = Tokens.Motion.gentle
        func animation(_ key: String, _ from: Any, _ to: Any, _ duration: CFTimeInterval) -> CABasicAnimation {
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = to
            a.duration = duration
            a.timingFunction = curve.timing
            return a
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { old.removeFromSuperview() }
        oldLayer.opacity = 0
        oldLayer.add(animation("opacity", 1, 0, Tokens.Motion.snappy.duration), forKey: "leave.fade")
        oldLayer.add(animation("transform.translation.x", 0, -distance, curve.duration), forKey: "leave.move")
        newLayer.add(animation("opacity", 0, 1, curve.duration), forKey: "arrive.fade")
        newLayer.add(animation("transform.translation.x", distance, 0, curve.duration), forKey: "arrive.move")
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        surface.frame = bounds
        page?.frame = bounds
    }
}

// MARK: - The step layout

/// One step's choice (left), and the picture of what it does (right).
class StepContent: NSView {
    var onChange: (() -> Void)?
    var primaryTitle: String { String(localized: "Continue", comment: "Main button of a step in the welcome window.") }
    var primaryEnabled: Bool { true }
    var isBusy: Bool { false }
    /// What the step shows on the right: a Zigzag window that changes as you choose.
    let preview = LiveBrowser()
    /// A picture of its own instead of the window, when the window wouldn't explain this step.
    var picture: NSView? { nil }
    /// The main button: do what the step needs, then call `done` to move on (now, or once it's finished).
    func commit(_ done: @escaping () -> Void) { done() }
    /// How tall the step's choice wants to be on the card at this width; the card shrinks or scrolls past that.
    func preferredHeight(for width: CGFloat) -> CGFloat { 300 }
    /// A yes-or-no step: two answers on the blue, without the card; Continue goes with the one picked.
    var isQuestion: Bool { false }
    /// Called by a question once it's answered.
    var onAnswer: (() -> Void)?
    override var isFlipped: Bool { true }
}

/// Every step the same way: on the left, progress, a title and one line, the choice, and Back · Skip · Continue;
/// on the right, on the brand's blue, a Zigzag window showing what your choice does, so it explains itself.
private final class StepPage: NSView {
    var onBack: (() -> Void)?
    var onNext: (() -> Void)?
    /// The white card the choice sits on, floating on the blue. It stays from step to step and reshapes to fit.
    private let card = ColorView(color: Onboard.paper)
    private var dots: [ColorView] = []
    private var title = Onboard.title("")
    private var body = Onboard.subtitle("")
    private let back = Onboard.quietLight(String(localized: "onboarding.back", defaultValue: "Back", comment: "Button of a step in the welcome window: the step before. Not the browser’s Back: in Chinese, the previous step (上一步)."))
    private let next = Onboard.light(String(localized: "Continue", comment: "Main button of a step in the welcome window."))
    private let skip = Onboard.quietLight(String(localized: "Skip", comment: "Button of a step in the welcome window: go on without choosing."))
    private var content = StepContent()
    private var index = 0

    static let cardWidth: CGFloat = 560
    static let cardPad: CGFloat = 20

    init(count: Int) {
        super.init(frame: .zero)
        card.wantsLayer = true
        card.layer?.cornerRadius = Tokens.Welcome.cardRadius
        card.layer?.cornerCurve = .continuous
        card.shadow = {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowBlurRadius = 34
            shadow.shadowOffset = NSSize(width: 0, height: -14)
            return shadow
        }()
        for _ in 0..<count {
            let dot = ColorView(color: Brand.ribbon)
            dot.wantsLayer = true
            dot.layer?.cornerRadius = Tokens.Welcome.dot / 2
            dots.append(dot)
        }
        (dots + [card, back, skip, next] as [NSView]).forEach { addSubview($0) }
        back.onClick = { [weak self] _ in self?.onBack?() }
        skip.onClick = { [weak self] _ in
            guard let self, self.takesPress() else { return }
            self.onNext?()
        }
        next.onClick = { [weak self] _ in
            guard let self, self.takesPress() else { return }
            self.content.commit { [weak self] in self?.onNext?() }
            self.refresh()
        }
    }

    /// When the step came up, or its Continue or Skip was last pressed.
    private var lastPress = Date.distantPast

    /// One press per step: a double-click never answers the step that comes up under it, as in the guide.
    private func takesPress() -> Bool {
        guard Date().timeIntervalSince(lastPress) > 0.6 else { return false }
        lastPress = Date()
        return true
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    #if DEBUG
    /// For the debug bridge: the step's own content.
    var debugContent: StepContent { content }
    #endif

    // MARK: Changing step

    func present(title text: String, body bodyText: String, content newContent: StepContent, index newIndex: Int,
                 showsSkip: Bool, forward: Bool, animated: Bool) {
        let old = (title: title, body: body, content: content)
        let first = old.content.superview == nil
        let oldCard = card.frame
        title = Onboard.title(text)
        body = Onboard.subtitle(bodyText)
        content = newContent
        index = newIndex
        lastPress = Date()
        [title, body].forEach { addSubview($0) }
        card.addSubview(newContent)
        newContent.onChange = { [weak self] in self?.refresh() }
        newContent.onAnswer = { [weak self] in self?.onNext?() }
        // A question answers itself: its buttons sit on the blue, without the card or Continue.
        let question = newContent.isQuestion
        card.color = question ? .clear : Onboard.paper
        card.layer?.shadowOpacity = question ? 0 : 1
        skip.isHidden = !showsSkip
        refresh()
        let oldDots = dots.map(\.frame)
        needsLayout = true
        layoutSubtreeIfNeeded()
        let moving = animated && !first && !Tokens.Motion.reduceMotion
        guard moving else {
            [old.title, old.body, old.content].forEach { if $0 !== newContent && $0 !== title && $0 !== body { $0.removeFromSuperview() } }
            return
        }
        // Quiet: the card eases to its new size while the old step fades out and the new one fades in.
        Motion.easeFrame(card, from: oldCard, to: card.frame)
        for (i, view) in dots.enumerated() { Motion.easeFrame(view, from: oldDots[i], to: view.frame) }
        for view in [old.title, old.body, old.content] { Motion.fade(view, from: 1, to: 0, duration: Tokens.Motion.selection, remove: true) }
        for view in [title, body, newContent] as [NSView] { Motion.fade(view, from: 0, to: 1, duration: Tokens.Motion.standard, delay: 0.1) }
    }

    /// Return and Esc: the main button, and Back, as a click on them would.
    func pressNext() -> Bool { next.accessibilityPerformPress() }
    func pressBack() -> Bool { back.accessibilityPerformPress() }

    /// Arriving from the welcome: everything fades in together.
    func rise() {
        guard !Tokens.Motion.reduceMotion else { return }
        Motion.fade(self, from: 0, to: 1, duration: Tokens.Motion.large, delay: 0.1)
    }

    private func refresh() {
        next.title = content.primaryTitle
        next.isEnabled = content.primaryEnabled && !content.isBusy
        skip.isEnabled = !content.isBusy
        back.isEnabled = !content.isBusy
        needsLayout = true
    }

    /// Where every step's title starts.
    private static let titleTop: CGFloat = 88

    override func layout() {
        super.layout()
        let width = Self.cardWidth
        let x = round((bounds.width - width) / 2)
        // Progress at the top: dots, the step you're on drawn long, like the space dots in the sidebar.
        let dotY: CGFloat = 22
        let total = CGFloat(dots.count - 1) * 12 + 22
        var dx = round((bounds.width - total) / 2)
        for (i, dot) in dots.enumerated() {
            let w: CGFloat = i == index ? 22 : 6
            dot.frame = NSRect(x: dx, y: dotY, width: w, height: 6)
            // The step you're on is a short pill, as the sidebar marks the space you're in; all in the ribbon's color.
            dot.color = Brand.ribbon
            dot.alphaValue = i == index ? 1 : i < index ? 0.55 : 0.28
            dx += w + 6
        }
        // Skip's text on the dots' center line.
        let skipY = dotY + Tokens.Welcome.dot / 2 - Tokens.Space.x8 / 2
        skip.frame = NSRect(x: bounds.width - 28 - skip.fittingWidth, y: skipY, width: skip.fittingWidth, height: Tokens.Space.x8)
        let th = ceil(title.sizeThatFits(NSSize(width: width, height: 200)).height)
        let bh0 = ceil(body.sizeThatFits(NSSize(width: width - 80, height: 200)).height)
        let footY = bounds.height - 40 - Tokens.Space.x10
        let head = th + 10 + bh0 + 28
        let want = head + content.preferredHeight(for: width - Self.cardPad * 2) + Self.cardPad * 2
        // The title sits at the same height on every step, so going from one to the next only changes what's under
        // it; a step with a tall card starts a little higher to make room, never under the progress.
        var y = max(76, min(Self.titleTop, round(footY - 28 - want)))
        if content.isQuestion {
            // A question's few lines and its answers sit in the middle, between the progress and the bottom row.
            let shown = head + Self.cardPad + content.preferredHeight(for: width - Self.cardPad * 2)
            let top = dotY + Tokens.Welcome.dot
            y = max(76, round(top + (footY - top - shown) / 2))
        }
        title.frame = NSRect(x: x, y: y, width: width, height: th)
        y = title.frame.maxY + 10
        let bh = ceil(body.sizeThatFits(NSSize(width: width - 80, height: 200)).height)
        body.frame = NSRect(x: x + 40, y: y, width: width - 80, height: bh)
        y = body.frame.maxY + 28
        let h = Tokens.Space.x10
        let fy = bounds.height - 40 - h
        let inner = width - Self.cardPad * 2
        let room = fy - 28 - y
        let ch = min(room, content.preferredHeight(for: inner) + Self.cardPad * 2)
        card.frame = NSRect(x: x, y: y, width: width, height: ch)
        content.frame = NSRect(x: Self.cardPad, y: Self.cardPad, width: inner, height: ch - Self.cardPad * 2)
        let nw = max(next.fittingWidth + 24, 150)
        next.frame = NSRect(x: x + width - nw, y: fy, width: nw, height: h)
        // Back's text starts on the card's edge.
        back.frame = NSRect(x: x - back.textInset, y: fy + (h - Tokens.Space.x8) / 2, width: back.fittingWidth, height: Tokens.Space.x8)
    }
}

/// The few fades and resizes onboarding uses, on layers so nothing waits on layout.
private enum Motion {
    static let curve = Tokens.Motion.easeOut

    static func fade(_ view: NSView, from: Float, to: Float, duration: CFTimeInterval, delay: CFTimeInterval = 0, remove: Bool = false) {
        view.wantsLayer = true
        guard let layer = view.layer else { if remove { view.removeFromSuperview() }; return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.beginTime = CACurrentMediaTime() + delay
        a.fillMode = .backwards
        a.timingFunction = curve
        CATransaction.begin()
        if remove {
            layer.opacity = to
            CATransaction.setCompletionBlock { view.removeFromSuperview() }
        }
        layer.add(a, forKey: "m.fade")
        CATransaction.commit()
    }

    /// From one frame to another, for something that stays and changes shape.
    static func easeFrame(_ view: NSView, from old: NSRect, to new: NSRect) {
        guard old != new, old != .zero, let layer = view.layer else { return }
        for (key, from, to) in [("bounds.size", NSValue(size: old.size), NSValue(size: new.size)),
                                ("position", NSValue(point: layer.position(for: old, in: view)), NSValue(point: layer.position))] {
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = to
            a.duration = Tokens.Motion.large
            a.timingFunction = curve
            layer.add(a, forKey: "m.\(key)")
        }
    }
}

private extension CALayer {
    /// Where this layer's position would be with its view at `frame` (the view's parent is flipped, as all of these are).
    func position(for frame: NSRect, in view: NSView) -> CGPoint {
        let current = view.frame
        return CGPoint(x: position.x + (frame.minX - current.minX) + (frame.width - current.width) * anchorPoint.x,
                       y: position.y + (frame.minY - current.minY) + (frame.height - current.height) * anchorPoint.y)
    }
}

/// Colors and controls for the steps (dark on the light left side) and the welcome (light on blue).
private enum Onboard {
    static let paper = Tokens.Color.dynamic(light: .white, dark: Tokens.Color.hex(0x1C1F25))
    static let ink = Tokens.Color.textPrimary
    static let accent = Brand.Theme.brand.accent
    /// A tick or text on the accent: white on the deep light-mode accent, dark on the light dark-mode one.
    static let onAccent = Brand.Theme.brand.onAccent
    /// Fills and outlines on the light side, used with alpha.
    static let tint = Tokens.Color.dynamic(light: Tokens.Color.hex(0x1E3A5F), dark: Tokens.Color.hex(0xDAE5F2))
    static func dim(_ alpha: CGFloat = 0.72) -> NSColor { Tokens.Color.textPrimary.withAlphaComponent(alpha * 0.85) }
    /// Every checkbox in the welcome: checked, all accent, with no darker ring around it; unchecked, a soft outline.
    /// The box keeps the colors and redraws them itself when light or dark changes.
    static func tintCheckbox(_ box: ColorView, on: Bool) {
        box.color = on ? accent : .clear
        box.edgeColor = on ? accent : tint.withAlphaComponent(0.45)
    }

    /// A step's title, on the blue: large and light, set a little tight, as the space's name is.
    static func title(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.isSelectable = false
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        field.attributedStringValue = Tokens.Font.voiceText(text, size: Tokens.Welcome.titleSize, color: Brand.ribbon, paragraph: paragraph)
        return field
    }

    /// The line under a step's title, on the blue.
    static func subtitle(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.isSelectable = false
        field.font = Tokens.Font.body()
        field.textColor = Brand.ribbon.withAlphaComponent(0.72)
        field.alignment = .center
        return field
    }

    /// Plain text on the white card.
    static func line(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.isSelectable = false
        field.font = Tokens.Font.body()
        field.textColor = Tokens.Color.textSecondary
        return field
    }

    /// The second answer to a question: an outline on the blue.
    static func outline(_ title: String) -> PillButton {
        let button = PillButton(title: title, style: .prominent)
        button.customFill = Brand.ribbon.withAlphaComponent(0.12)
        button.customInk = Brand.ribbon
        return button
    }

    static let answerHeight: CGFloat = 44

    /// The picked answer is outlined and lit; the other stays quiet. Neither looks like Continue, which is solid.
    static func mark(chosen: PillButton, other: PillButton) {
        // The answer you're on is plainly picked: solid, in the ribbon's pale with deep ink. The other is just its
        // outline, so there's no doubt which Continue goes with.
        chosen.customEdge = nil
        chosen.customFill = Brand.ribbon
        chosen.customInk = Brand.navy
        other.customEdge = Brand.ribbon.withAlphaComponent(0.45)
        other.customFill = .clear
        other.customInk = Brand.ribbon.withAlphaComponent(0.85)
    }

    /// A question's answers, side by side in the middle, the same width.
    static func layoutAnswers(_ buttons: [NSView], in bounds: NSRect) {
        let w: CGFloat = 200, gap: CGFloat = 12
        var x = round((bounds.width - CGFloat(buttons.count) * w - CGFloat(buttons.count - 1) * gap) / 2)
        for button in buttons {
            button.frame = NSRect(x: x, y: 0, width: w, height: answerHeight)
            x += w + gap
        }
    }

    /// Back and Skip, quiet on the blue.
    static func quietLight(_ title: String) -> PillButton {
        let button = PillButton(title: title, style: .quiet)
        button.customInk = Brand.ribbon.withAlphaComponent(0.75)
        return button
    }

    /// The main action on a step: the brand's blue.
    static func primary(_ title: String) -> PillButton {
        PillButton(title: title, style: .prominent)
    }

    /// The welcome's one button: light on the blue.
    static func light(_ title: String) -> PillButton {
        let button = PillButton(title: title, style: .prominent)
        button.customFill = Brand.ribbon
        button.customInk = Brand.navy
        return button
    }

    static func quiet(_ title: String) -> PillButton {
        PillButton(title: title, style: .quiet)
    }
}

// MARK: - 1. Hello

/// "Welcome to", then the wordmark writing itself in, then one button. Nothing else on the screen moves.
private final class HelloPage: NSView {
    var onStart: (() -> Void)?
    private let welcome = Label(String(localized: "Welcome to", comment: "First words of the welcome window, above the drawn ZIGZAG wordmark."), font: Tokens.Font.title(.light), color: Brand.ribbon.withAlphaComponent(0.78))
    private let wordmark = WordmarkView()
    private let start = Onboard.light(String(localized: "Get Started", comment: "Button on the first screen of the welcome window."))
    private var drewIn = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        welcome.alignment = .center
        wordmark.color = Brand.ribbon
        start.onClick = { [weak self] _ in self?.onStart?() }
        [welcome, wordmark, start].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// Return: as a click on Get Started.
    func pressStart() -> Bool { start.accessibilityPerformPress() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !drewIn else { return }
        drewIn = true
        layoutSubtreeIfNeeded()
        welcome.alphaValue = 0
        start.alphaValue = 0
        let ease = Tokens.Motion.easeOut
        func fadeIn(_ view: NSView, after delay: TimeInterval) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = Tokens.Motion.large
                    ctx.timingFunction = ease
                    view.animator().alphaValue = 1
                }
            }
        }
        fadeIn(welcome, after: 0.15)
        wordmark.drawIn(delay: 0.4, total: 1.1)
        fadeIn(start, after: 1.6)
    }

    override func layout() {
        super.layout()
        let markHeight: CGFloat = 72
        let markWidth = markHeight * WordmarkView.aspect
        let h = Tokens.Space.x10
        let total = welcome.lineHeight + Tokens.Space.x5 + markHeight + Tokens.Space.x16 + h
        var y = round((bounds.height - total) / 2) - Tokens.Space.x4
        welcome.frame = NSRect(x: 0, y: y, width: bounds.width, height: welcome.lineHeight)
        y = welcome.frame.maxY + Tokens.Space.x5
        wordmark.frame = NSRect(x: round((bounds.width - markWidth) / 2), y: y, width: markWidth, height: markHeight)
        y = wordmark.frame.maxY + Tokens.Space.x16
        let w: CGFloat = 176
        start.frame = NSRect(x: round((bounds.width - w) / 2), y: y, width: w, height: h)
    }
}

/// One kind of data to bring (passwords, bookmarks…): a check and a word, light on the blue.
private final class DataToggle: InteractiveView {
    var isOn = true { didSet { refresh() } }
    override func accessibilityValue() -> Any? { isOn ? 1 : 0 }
    var isLocked = false { didSet { refresh() } }
    var onChange: (() -> Void)?
    private let check = NSImageView()
    private let label: Label

    init(_ title: String) {
        label = Label(title, font: Tokens.Font.small(.medium), color: Onboard.ink)
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.control
        layer?.cornerCurve = .continuous
        check.image = Tokens.Symbol.image("checkmark", size: Tokens.Symbol.inline - 2)
        [check, label].forEach { addSubview($0) }
        onClick = { [weak self] _ in
            guard let self, !self.isLocked else { return }
            self.isOn.toggle()
            self.onChange?()
        }
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    var fittingWidth: CGFloat { ceil(Tokens.Space.x3 + 10 + Tokens.Space.x1 + label.inkWidth + Tokens.Space.x3) }

    private func refresh() {
        layer?.backgroundColor = cgColor(Onboard.tint.withAlphaComponent(isOn ? 0.16 : 0))
        layer?.borderWidth = 1
        layer?.borderColor = cgColor(Onboard.tint.withAlphaComponent(isOn ? 0 : 0.25))
        label.textColor = isOn ? Onboard.ink : Onboard.dim(0.55)
        check.contentTintColor = Onboard.ink
        check.isHidden = !isOn
        alphaValue = isLocked ? 0.5 : 1
        needsLayout = true
    }

    override func stateDidChange(animated: Bool) {
        guard !isLocked else { return }
        if isHovered && !isOn { layer?.backgroundColor = cgColor(Onboard.tint.withAlphaComponent(0.07)) } else { refresh() }
    }

    /// Locked toggles skip hover, so a switch between light and dark redraws them here.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if isLocked { refresh() }
    }

    override func layout() {
        super.layout()
        let x = Tokens.Space.x3
        check.frame = NSRect(x: x, y: (bounds.height - 10) / 2, width: 10, height: 10)
        let lx = isOn ? check.frame.maxX + Tokens.Space.x1 : x + 7
        label.frame = NSRect(x: lx - Label.inset, y: label.centeredY(in: bounds.height), width: label.inkWidth + Label.inset * 2, height: label.lineHeight)
    }
}

/// One browser: checkbox, icon, name and what it holds; then progress, what came over, or the problem in full.
/// A choice about the import itself (staying signed in), under the browser list: a quiet strip of its own, set
/// apart from the browsers so it never reads as one more place to bring things from. Its checkbox is a browser
/// row's, its words lighter: a setting for the import, not something to import.
private final class OptionRow: InteractiveView {
    var isOn = true { didSet { refresh() } }
    override func accessibilityValue() -> Any? { isOn ? 1 : 0 }
    var isLocked = false { didSet { refresh() } }
    var onChange: (() -> Void)?
    static let height: CGFloat = 52
    private let box = ColorView(color: .clear)
    private let tick = NSImageView()
    private let name: Label
    private let detail: Label

    init(_ title: String, detail text: String) {
        name = Label(title, font: Tokens.Font.body(), color: Onboard.ink)
        detail = Label(text, font: Tokens.Font.small(), color: Onboard.dim(0.62))
        super.init(frame: .zero)
        // The same corners as the list of browsers above it.
        layer?.cornerRadius = Tokens.Radius.tile
        layer?.cornerCurve = .continuous
        box.wantsLayer = true
        box.layer?.cornerRadius = Tokens.Radius.control
        box.layer?.borderWidth = Tokens.Metric.fieldRing
        tick.image = Tokens.Symbol.image("checkmark", size: 10)
        tick.contentTintColor = Onboard.onAccent
        box.addSubview(tick)
        detail.lineBreakMode = .byTruncatingTail
        [box, name, detail].forEach { addSubview($0) }
        onClick = { [weak self] _ in
            guard let self, !self.isLocked else { return }
            self.isOn.toggle()
            self.onChange?()
        }
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
        setAccessibilityHelp(text)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private func refresh() {
        Onboard.tintCheckbox(box, on: isOn)
        tick.isHidden = !isOn
        alphaValue = isLocked ? 0.5 : 1
        stateDidChange(animated: false)
    }

    /// Always a faint wash, so it reads as its own place; a step more under the pointer.
    override func stateDidChange(animated: Bool) {
        let step: CGFloat = isLocked ? 0.04 : isPressed ? 0.1 : isHovered ? 0.07 : 0.04
        layer?.backgroundColor = cgColor(Onboard.tint.withAlphaComponent(step))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func layout() {
        super.layout()
        // The checkbox in the browser rows' column; the words right after it, the note under the name, so a longer
        // language never cuts it short.
        let pad = Tokens.Space.x4, mid = bounds.height / 2
        box.frame = NSRect(x: pad, y: mid - 9, width: 18, height: 18)
        tick.frame = box.bounds.insetBy(dx: 3, dy: 3)
        let x = box.frame.maxX + Tokens.Space.x3, width = max(0, bounds.width - x - pad)
        let block = name.lineHeight + 1 + detail.lineHeight
        name.frame = NSRect(x: x, y: mid - block / 2, width: width, height: name.lineHeight)
        detail.frame = NSRect(x: x, y: name.frame.maxY + 1, width: width, height: detail.lineHeight)
    }
}

private final class BrowserRow: InteractiveView {
    enum State { case idle, waiting, working, done(ImportCoordinator.Summary) }
    private(set) var source: ImportCoordinator.Source
    var isChosen = false { didSet { refresh() } }
    override func accessibilityValue() -> Any? { isChosen ? 1 : 0 }
    var isLocked = false { didSet { refresh() } }
    var onChange: (() -> Void)?
    var onFix: ((ImportProblem.Fix) -> Void)?
    var state = State.idle {
        didSet {
            if case .done(let summary) = state { came = summary }
            refresh()
        }
    }
    /// What has come over from it so far, for a Try Again to add to.
    private(set) var came: ImportCoordinator.Summary?
    /// macOS keeps this browser's files private until you allow Zigzag (macOS 27 does this for Chrome and others).
    private(set) var needsAccess = false

    var isFinished: Bool { if case .done(let s) = state { s.problems.isEmpty } else { false } }

    private let box = ColorView(color: .clear)
    private let tick = NSImageView()
    private let icon = NSImageView()
    private let name: Label
    private let detail = Label(String(localized: "Looking…", comment: "Under a browser's name in the Import window while counting what it holds."), font: Tokens.Font.small(), color: Onboard.dim(0.62))
    /// Whether the line under the name says what it holds or brought; until then it says what's happening.
    private var isCounted = false
    private let status = Label("", font: Tokens.Font.small(.medium), color: Onboard.ink)
    private let doneMark = NSImageView(image: Tokens.Symbol.image("checkmark.circle.fill", size: 18))
    private let spinner = RibbonView()
    private let fixButton = Onboard.primary("")
    private let problem = NSTextField(wrappingLabelWithString: "")
    private var fixKind = ImportProblem.Fix.none

    init(source: ImportCoordinator.Source) {
        self.source = source
        name = Label(source.name, font: Tokens.Font.body(.semibold), color: Onboard.ink)
        super.init(frame: .zero)
        // The hover fill rounds as the list's box does, on every row, not just where the box clips the first.
        layer?.cornerRadius = Tokens.Radius.tile
        layer?.cornerCurve = .continuous
        box.wantsLayer = true
        box.layer?.cornerRadius = Tokens.Radius.control
        box.layer?.borderWidth = Tokens.Metric.fieldRing
        tick.image = Tokens.Symbol.image("checkmark", size: 10)
        tick.contentTintColor = Onboard.onAccent
        box.addSubview(tick)
        icon.image = source.icon
        icon.imageScaling = .scaleProportionallyUpOrDown
        detail.lineBreakMode = .byTruncatingTail
        status.alignment = .right
        spinner.color = Onboard.ink
        fixButton.onClick = { [weak self] _ in
            guard let self else { return }
            if self.waitingForSettings { self.recheckAccess(); return }
            self.onFix?(self.fixKind)
        }
        problem.font = Tokens.Font.small()
        problem.textColor = Tokens.Color.caution
        problem.isSelectable = false
        doneMark.contentTintColor = Tokens.Color.success
        doneMark.isHidden = true
        [box, icon, name, detail, status, spinner, fixButton, problem, doneMark].forEach { addSubview($0) }
        onClick = { [weak self] _ in
            guard let self, !self.isLocked, !self.isFinished else { return }
            self.isChosen.toggle()
            self.onChange?()
        }
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(source.name)
        Task { @MainActor [weak self] in
            let text = await ImportCoordinator.preview(source)
            guard let self else { return }
            let isPrivate = ImportCoordinator.asksPermission(text)
            switch self.state {
            case .idle: break
            case .waiting where !isPrivate: break
            default: return
            }
            self.isCounted = true
            if isPrivate {
                // Found before starting, so it's fixed first instead of failing midway. A browser you use stays
                // checked: Import asks for the OK, then carries on, rather than quietly leaving it behind.
                self.needAccess()
                self.onChange?()
            } else {
                self.detail.stringValue = text.replacingOccurrences(of: " Passwords come from the Passwords app.", with: "")
            }
            self.refresh()
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// macOS keeps its files private: the row asks for the OK, whether that was found before importing or by it.
    func needAccess() {
        needsAccess = true
        isCounted = true
        detail.stringValue = String(localized: "Needs your OK once", comment: "Under a browser’s name in the welcome window: macOS has to allow reading it first.")
        problem.stringValue = ""
        fixKind = .fullDiskAccess
        state = .idle
    }

    private static func isSafari(_ source: ImportCoordinator.Source) -> Bool { if case .safari = source.kind { true } else { false } }

    private var isSafari: Bool { if case .safari = source.kind { true } else { false } }
    /// Allowing through the folder panel comes first; if macOS still says no, the switch in System Settings.
    var triedPicker = false
    /// Access was just allowed: the list may now split this browser into its profiles.
    var onGranted: (() -> Void)?
    private var waitingForSettings = false
    private var returnObserver: NSObjectProtocol?

    /// System Settings is open on the switch: coming back to Zigzag checks again by itself, as Check Again does.
    func awaitSettings() {
        waitingForSettings = true
        refresh()
        guard returnObserver == nil else { return }
        returnObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.waitingForSettings, self.window != nil else { return }
                self.recheckAccess()
            }
        }
    }

    isolated deinit { returnObserver.map(NotificationCenter.default.removeObserver) }

    /// Opens one of the browser's files for real, so macOS records the attempt (and lists the browser under
    /// Zigzag in Files & Folders) instead of only being asked whether it would be allowed.
    private func touchFiles() async {
        guard case .chromium(let browser) = source.kind else { return }
        let root = BrowserFolders.applicationSupport.appendingPathComponent(browser.root)
        await Task.detached {
            for name in ["Local State", "Default/Bookmarks"] {
                if let handle = try? FileHandle(forReadingFrom: root.appendingPathComponent(name)) { try? handle.close() }
            }
        }.value
    }

    /// After you've allowed it: read what it holds again, and pick it if it can come over now.
    func recheckAccess() {
        Task { @MainActor in
            await touchFiles()
            let text = await ImportCoordinator.preview(source)
            if ImportCoordinator.asksPermission(text) {
                note(waitingForSettings ? String(localized: "Not yet. In Files & Folders, under Zigzag, turn on \(source.name), then click Check Again.",
                                                 comment: "Under a browser in the welcome window. The placeholder is a browser’s name; Files & Folders is a pane in macOS’s System Settings, Check Again a button here.")
                                        : String(localized: "macOS still keeps it private. One switch in System Settings fixes it.", comment: "Under a browser in the welcome window."))
            } else {
                needsAccess = false
                waitingForSettings = false
                onGranted?()
                problem.stringValue = ""
                detail.stringValue = text
                isCounted = true
                isChosen = true
                onChange?()
            }
            refresh()
            superview?.superview?.needsLayout = true
        }
    }

    /// A line under the row, for a step to take.
    func note(_ text: String) {
        problem.stringValue = text
        problem.textColor = Onboard.dim(0.8)
        needsLayout = true
        superview?.superview?.needsLayout = true
    }

    private static let rowHeight: CGFloat = 50
    static let pad = Tokens.Space.x4
    /// Text start in a row: past the checkbox and icon (labels keep their own inset).
    static let textInset: CGFloat = pad + 18 + Tokens.Space.x3 + 30 + Tokens.Space.x3 + Label.inset

    func height(for width: CGFloat) -> CGFloat {
        guard !problem.stringValue.isEmpty else { return Self.rowHeight }
        // Measured at the layout width so long problems aren't cut off.
        let h = ceil(problem.sizeThatFits(NSSize(width: width - (Self.textInset - Label.inset) - Self.pad, height: 200)).height)
        return Self.rowHeight + h + Tokens.Space.x3
    }

    private func refresh() {
        spinner.stopLooping()
        spinner.isHidden = true
        status.isHidden = true
        fixButton.isHidden = true
        switch state {
        case .idle:
            if needsAccess {
                fixButton.title = waitingForSettings ? String(localized: "Check Again", comment: "Button by a browser in the welcome window: check again whether macOS allows reading it.")
                    : triedPicker && !isSafari ? String(localized: "Open System Settings", comment: "Button by a browser in the welcome window. System Settings is macOS’s app.")
                    : String(localized: "Allow", comment: "Button by a browser in the welcome window: let Zigzag read it.")
                fixButton.isHidden = false
            }
        case .waiting:
            status.stringValue = String(localized: "Waiting", comment: "By a browser in the welcome window while another one is imported first.")
            status.textColor = Onboard.dim(0.6)
            status.isHidden = !isChosen
        case .working:
            spinner.isHidden = false
            spinner.startLooping()
            if !isCounted { detail.stringValue = String(localized: "Bringing it over…", comment: "Under a browser's name in the Import window while importing from it.") }
        case .done(let summary):
            if let first = summary.problems.first {
                if !isCounted { detail.stringValue = summary.sentence }
                problem.stringValue = Self.sentences(summary.problems.map(\.message) + summary.notes)
                problem.textColor = Tokens.Color.caution
                fixKind = first.fix
                switch first.fix {
                case .retry: fixButton.title = String(localized: "Try Again", comment: "Button under a problem in the Import window.")
                case .fullDiskAccess: fixButton.title = String(localized: "Allow Access", comment: "Button under a problem in the welcome window: let Zigzag read a browser’s data.")
                case .primaryPassword: fixButton.title = String(localized: "Unlock", comment: "Button in the Import window after typing Firefox’s primary password.")
                case .exportFromApplePasswords: fixButton.title = String(localized: "Show Me How", comment: "Button under a note in the welcome window: show how to export passwords.")
                case .none: break
                }
                fixButton.isHidden = first.fix == .none
            } else {
                // A note (some sign-ins stayed behind) reads quietly under a row that went fine.
                problem.stringValue = Self.sentences(summary.notes)
                problem.textColor = Onboard.dim(0.8)
                status.stringValue = ""
                status.isHidden = true
                doneMark.isHidden = false
                detail.stringValue = Self.sentence(summary)
            }
        }
        let on = isChosen || isFinished
        tintBox()
        tick.isHidden = !on
        box.alphaValue = (needsAccess || isLocked) && !isChosen ? 0.35 : 1
        stateDidChange(animated: false)
        needsLayout = true
    }

    /// The checkbox's colors, resolved for light or dark; set again whenever that changes.
    private func tintBox() {
        let on = isChosen || isFinished
        Onboard.tintCheckbox(box, on: on)
    }

    /// "6 passwords, 3 spaces and 58 bookmarks".
    private static func sentence(_ s: ImportCoordinator.Summary) -> String {
        let passwords = s.passwords + s.updatedPasswords
        let parts = [
            passwords > 0 ? String(localized: "\(passwords) passwords", comment: "Item in a list of what a browser holds or what came over, in the Import window.") : nil,
            s.spaces > 0 ? String(localized: "\(s.spaces) spaces", comment: "Item in the list of what came over, in the Import window.") : nil,
            s.bookmarks > 0 ? String(localized: "\(s.bookmarks) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.") : nil,
            s.signedInSites > 0 ? String(localized: "\(s.signedInSites) sites with sign-ins", comment: "Item in the list of what came over, in the Import window.") : nil,
            s.history > 0 ? String(localized: "\(s.history) pages of history", comment: "Item in the list of what came over, in the Import window.") : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Nothing new: it was already here", comment: "By a browser in the welcome window after importing, when nothing new came over.")
            : Words.list(parts)
    }

    /// Sentences one after another, as the language writes them.
    private static func sentences(_ list: [String]) -> String {
        guard let first = list.first else { return "" }
        return list.dropFirst().reduce(first) {
            String(localized: "\($0) \($1)", comment: "Joins two sentences, one after the other. Leave out the space if your language doesn't put one between sentences.")
        }
    }

    override func stateDidChange(animated: Bool) {
        let interactive = !isLocked && !isFinished
        layer?.backgroundColor = interactive && isHovered ? cgColor(Onboard.tint.withAlphaComponent(isPressed ? 0.1 : 0.05)) : nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        tintBox()
    }

    override func layout() {
        super.layout()
        let pad = Self.pad
        let top = Self.rowHeight
        box.frame = NSRect(x: pad, y: (top - 18) / 2, width: 18, height: 18)
        tick.frame = box.bounds.insetBy(dx: 3, dy: 3)
        icon.frame = NSRect(x: box.frame.maxX + Tokens.Space.x3, y: (top - 30) / 2, width: 30, height: 30)
        let x = icon.frame.maxX + Tokens.Space.x3
        var right = bounds.width - pad
        // The fix sits on the browser's line, at the right; what went wrong reads underneath.
        if !fixButton.isHidden {
            let w = fixButton.fittingWidth
            right -= w
            fixButton.frame = NSRect(x: right, y: (top - Tokens.Space.x7Height) / 2, width: w, height: Tokens.Space.x7Height)
            right -= Tokens.Space.x3
        }
        if !spinner.isHidden {
            right -= 18
            spinner.frame = NSRect(x: right, y: (top - 18) / 2, width: 18, height: 18)
            right -= Tokens.Space.x3
        }
        if !doneMark.isHidden {
            right -= 18
            doneMark.frame = NSRect(x: right, y: (top - 18) / 2, width: 18, height: 18)
            right -= Tokens.Space.x3
        }
        if !status.isHidden {
            let w = status.textWidth + 2
            right -= w
            status.frame = NSRect(x: right, y: (top - status.lineHeight) / 2, width: w, height: status.lineHeight)
            right -= Tokens.Space.x3
        }
        let block = name.lineHeight + 1 + detail.lineHeight
        name.frame = NSRect(x: x, y: (top - block) / 2, width: right - x, height: name.lineHeight)
        detail.frame = NSRect(x: x, y: name.frame.maxY + 1, width: right - x, height: detail.lineHeight)
        problem.isHidden = problem.stringValue.isEmpty
        let ph = ceil(problem.sizeThatFits(NSSize(width: bounds.width - x - pad, height: 200)).height)
        problem.frame = NSRect(x: x, y: top - Tokens.Space.x2, width: bounds.width - x - pad, height: ph)
    }
}

// MARK: - Bring your stuff

/// The browsers on this Mac, each with a checkbox, what it holds, and how its import went. Anything macOS keeps
/// private says so before you start, with the fix beside it.
private final class BringPicker: StepContent {
    private let arrow = IntoZigzag()
    override var picture: NSView? { arrow }
    private let list = ColorView(color: .clear)
    private var rows: [BrowserRow] = []
    private var separators: [ColorView] = []
    /// With no browser to bring from: what can still come over, and the button for it, in the list's place.
    private let emptyHeading = Label(ImportEmptyState.headingText, font: Tokens.Font.body(.medium), color: Onboard.ink)
    private let emptyNote = Onboard.line(ImportEmptyState.noteText)
    private let chooseFile = PillButton(title: String(localized: "Choose File…", comment: "Button in the Import window: choose a passwords export or Safari export file."), style: .plain)
    private let hint = Label("", font: Tokens.Font.small(), color: Onboard.dim(0.7))
    private let bringLabel = Label(String(localized: "Bring", comment: "Label in the Import window, before the choices of what to bring over: Passwords, Bookmarks…"), font: Tokens.Font.small(.medium), color: Onboard.dim(0.6))
    private var pills: [(ImportCoordinator.Choice, DataToggle)] = []
    private let fileLink = Onboard.quiet(String(localized: "Import a password file…", comment: "Link in the welcome window’s import step: choose a passwords export file."))
    /// The one choice shown here: unlike bookmarks or history, sign-ins open your accounts, so you see it and can
    /// leave it off. On to start with, as passwords are.
    private let signIns = OptionRow(String(localized: "Stay signed in to your sites", comment: "Row with a checkbox in the welcome window’s import step: bring over the sites you’re signed in to."),
                                    detail: String(localized: "Brings over your sign-ins from this Mac. Nothing leaves it.", comment: "Under Stay signed in to your sites, in the welcome window’s import step."))
    private var isImporting = false
    /// What the import now running opens with the Mac's password.
    private var unlocking: ImportCoordinator.Choice = []
    /// Many browsers or profiles: the list scrolls inside its box instead of running into the buttons.
    private let scroll = NSScrollView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = Tokens.Radius.tile
        scroll.layer?.cornerCurve = .continuous
        scroll.layer?.borderWidth = 0
        scroll.layer?.masksToBounds = true
        scroll.drawsBackground = false
        scroll.useSlimScroller()
        scroll.verticalScrollElasticity = .allowed
        scroll.horizontalScrollElasticity = .none
        scroll.contentView = FlippedClipView()
        scroll.contentView.drawsBackground = false
        scroll.documentView = list
        hint.alignment = .center
        [scroll, bringLabel, fileLink, hint, signIns].forEach { addSubview($0) }
        signIns.onChange = { [weak self] in self?.refresh() }
        let sources = OnboardingView.detectSources()
        let suggested = ImportCoordinator.suggested(sources)
        // The browser you use comes first, already checked.
        for source in sources.filter({ suggested.contains($0.id) }) + sources.filter({ !suggested.contains($0.id) }) {
            add(source, chosen: suggested.contains(source.id))
        }
        if rows.isEmpty { [emptyHeading, emptyNote, chooseFile].forEach { addSubview($0) } }
        for (choice, name) in [(ImportCoordinator.Choice.passwords, String(localized: "Passwords", comment: "Choice in the Import window: bring passwords over.")),
                               (.bookmarks, String(localized: "Bookmarks", comment: "Choice in the Import window: bring bookmarks over.")),
                               (.history, String(localized: "History", comment: "Choice in the Import window: bring browsing history over.")),
                               (.tabs, String(localized: "Spaces and Pinned Tabs", comment: "Choice in the Import window: bring Arc's spaces and pinned tabs over.")),
                               (.openTabs, String(localized: "Open Tabs", comment: "Choice in the Import window: bring the tabs open in each of Arc's spaces over, not pinned ones."))] {
            let pill = DataToggle(name)
            pill.onChange = { [weak self] in self?.refresh() }
            addSubview(pill)
            pills.append((choice, pill))
        }
        [fileLink, chooseFile].forEach { $0.onClick = { [weak self] _ in self?.pickFile() } }
        // Everything comes over; choosing what lives in the Import window in Settings. The file link shows once
        // Safari's passwords are the only thing left, which only come over as a file.
        pills.forEach { $0.1.isHidden = true }
        fileLink.isHidden = true
        if rows.isEmpty { fileLink.title = chooseFile.title }
        bringLabel.isHidden = true
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var primaryTitle: String {
        isImporting ? String(localized: "Importing…", comment: "Main button in the Import window while importing.")
            : waiting.isEmpty ? String(localized: "Continue", comment: "Main button of a step in the welcome window.")
            : String(localized: "Import", comment: "Main button in the Import window.")
    }
    override var primaryEnabled: Bool { waiting.isEmpty || !choice.isEmpty }
    override var isBusy: Bool { isImporting }

    override func commit(_ done: @escaping () -> Void) {
        let toDo = waiting
        if toDo.isEmpty { done(); return }
        // A checked browser macOS still keeps private: ask for the OK first, and import once it's given.
        if let locked = toDo.first(where: \.needsAccess) {
            importAfterAccess = true
            allow(locked)
            return
        }
        // Importing stays on this step, so you see what came over; Next then moves on.
        run(toDo)
    }

    @discardableResult
    private func add(_ source: ImportCoordinator.Source, chosen: Bool) -> BrowserRow {
        let row = BrowserRow(source: source)
        row.isChosen = chosen
        row.onChange = { [weak self] in self?.refresh() }
        row.onFix = { [weak self, weak row] fix in
            guard let self, let row else { return }
            self.fix(fix, row)
        }
        row.onGranted = { [weak self, weak row] in
            guard let self, let row else { return }
            self.splitIntoProfiles(row)
            if self.importAfterAccess, !self.waiting.contains(where: \.needsAccess) {
                self.importAfterAccess = false
                if !self.waiting.isEmpty { self.run(self.waiting) }
            }
        }
        list.addSubview(row)
        rows.append(row)
        if rows.count > 1 {
            let line = ColorView(color: Onboard.tint.withAlphaComponent(0.09))
            list.addSubview(line)
            separators.append(line)
        }
        return row
    }

    /// Once a browser can be read, several profiles become several rows ("Chrome (Work)"), each its own choice.
    private func splitIntoProfiles(_ row: BrowserRow) {
        guard case .chromium(let browser) = row.source.kind, browser.profile == nil, browser.name != "Arc",
              let index = rows.firstIndex(where: { $0 === row }) else { return }
        let profiles = ChromiumImporter.profileNames(of: browser)
        guard profiles.count > 1 else { return }
        let split = profiles.map { folder, name in
            ImportCoordinator.Source(kind: .chromium(browser.only(folder, named: name)), name: "\(browser.name) (\(name))", bundleID: browser.bundleID)
        }
        // The profiles in use stay checked; an old, empty one doesn't come along.
        let wanted = row.isChosen ? ImportCoordinator.suggested(split) : []
        row.removeFromSuperview()
        rows.remove(at: index)
        separators.forEach { $0.removeFromSuperview() }
        separators = []
        let all = rows
        rows = []
        for (k, old) in all.enumerated() {
            if k == index { for source in split { add(source, chosen: wanted.contains(source.id)) } }
            old.removeFromSuperview()
            rows.append(old)
            list.addSubview(old)
            if rows.count > 1 { let line = ColorView(color: Onboard.tint.withAlphaComponent(0.09)); list.addSubview(line); separators.append(line) }
        }
        if index >= all.count { for source in split { add(source, chosen: wanted.contains(source.id)) } }
        refresh()
    }

    /// Import was pressed while a checked browser still needed macOS's OK: it goes ahead once that's given.
    private var importAfterAccess = false

    /// Chosen and not yet imported. A row that came over with a problem is retried from its own fix, never by
    /// importing everything from it again.
    private var waiting: [BrowserRow] { rows.filter { row in if case .done = row.state { false } else { row.isChosen } } }
    private var choice: ImportCoordinator.Choice {
        var choice: ImportCoordinator.Choice = pills.reduce(into: []) { r, p in if p.1.isOn { r.insert(p.0) } }
        if signIns.isOn { choice.insert(.signIns) }
        return choice
    }

    /// Shown while a browser still to import has sign-ins to bring (Safari's stay behind).
    private var offersSignIns: Bool { !isImporting && waiting.contains { $0.source.offers.contains(.signIns) } }

    #if DEBUG
    /// A choice by name ("Passwords", or "Sign-ins" for the toggle), hidden or not, or a browser ("Chrome").
    func debugChoose(_ name: String, on: Bool) {
        if name == "Sign-ins" { signIns.isOn = on }
        pills.first { $0.1.accessibilityLabel() == name }?.1.isOn = on
        rows.first { $0.source.name == name }?.isChosen = on
        refresh()
    }

    /// A browser's files as just allowed in macOS's panel.
    func debugAllowed(_ name: String) { rows.first { $0.source.name == name }?.recheckAccess() }

    func debugBring(_ file: URL, summary: ImportCoordinator.Summary?) {
        let row = rows.first { $0.source.name == file.lastPathComponent } ?? addFile(file)
        isImporting = summary == nil
        row.state = summary.map { BrowserRow.State.done($0) } ?? .working
        refresh()
    }
    #endif

    private func refresh() {
        pills.forEach { $0.1.isHidden = true }
        arrow.show(rows.filter(\.isChosen).map(\.source.icon))
        rows.forEach { $0.isLocked = isImporting }
        let problems = rows.contains { if case .done(let s) = $0.state { !s.problems.isEmpty } else { false } }
        let broughtAny = rows.contains { if case .done(let s) = $0.state { s.broughtAny } else { false } }
        signIns.isHidden = !offersSignIns
        [emptyHeading, emptyNote, chooseFile].forEach { $0.isHidden = !rows.isEmpty }
        // One line: with sign-ins too, it says the one prompt covers both rather than listing them.
        hint.stringValue = isImporting
            ? (unlocking.contains(.signIns) ? String(localized: "macOS will ask for your Mac’s password once. Type it, then click Allow.",
                                                     comment: "Welcome window’s import step while importing. Allow is macOS's own button.")
                : unlocking.contains(.passwords) ? String(localized: "macOS will ask for your Mac’s password to open your passwords. Type it, then click Allow.",
                                                          comment: "Import window while importing from Chrome or a browser like it. Allow is macOS's own button.")
                : "")
            : !problems ? ""
            : broughtAny ? String(localized: "Not everything came over yet.", comment: "Welcome window’s import step when something didn’t come over.")
            : String(localized: "Nothing came over yet.", comment: "Welcome window’s import step when nothing came over because of a problem, explained under each browser.")
        needsLayout = true
        onChange?()
    }

    private func run(_ rows: [BrowserRow], only: ImportCoordinator.Choice? = nil) {
        let choice = only ?? self.choice
        isImporting = true
        unlocking = ImportCoordinator.behindKeychain(rows.map(\.source), choice)
        arrow.set(.importing)
        rows.forEach { $0.state = .waiting }
        refresh()
        let started = Date()
        Task { @MainActor in
            for row in rows {
                row.state = .working
                var wanted = choice.intersection(row.source.offers)
                let isSafari: Bool = { if case .safari = row.source.kind { true } else { false } }()
                let isOrion: Bool = { if case .orion = row.source.kind { true } else { false } }()
                // Safari's passwords live in the Passwords app, Orion's in its own Keychain, which only they can
                // read; the row says how to bring them.
                if isSafari || isOrion { wanted.remove(.passwords) }
                var summary = await ImportCoordinator.run(row.source, wanted)
                if let earlier = row.came { summary.add(earlier: earlier) }
                row.state = .done(summary)
                if isSafari, choice.contains(.passwords), summary.problems.isEmpty {
                    row.note(String(localized: "Safari’s passwords are in the Passwords app. Export them there, then use Import a password file.", comment: "Under Safari in the welcome window. Passwords is Apple’s app; Import a password file is a link here."))
                    self.fileLink.isHidden = false
                }
                if isOrion, choice.contains(.passwords), summary.problems.isEmpty {
                    row.note(String(localized: "Orion’s passwords stay in Orion. Export them there (File › Export › Passwords), then use Import a password file.",
                                    comment: "Under Orion in the welcome window. File › Export › Passwords is Orion’s own menu wording; Import a password file is a link here."))
                    self.fileLink.isHidden = false
                }
                self.needsLayout = true
            }
            // A quick import still shows the wave for two full rounds, so it reads as work done, not a flicker.
            let shortest = IntoZigzag.wave * 2
            let elapsed = Date().timeIntervalSince(started)
            if elapsed < shortest { try? await Task.sleep(for: .seconds(shortest - elapsed)) }
            self.isImporting = false
            let failed = rows.contains { if case .done(let s) = $0.state { !s.problems.isEmpty } else { false } }
            self.arrow.set(failed ? .idle : .done)
            self.refresh()
        }
    }

    private func fix(_ fix: ImportProblem.Fix, _ row: BrowserRow) {
        switch fix {
        case .retry:
            row.isChosen = true
            var only: ImportCoordinator.Choice?
            if case .done(let summary) = row.state { only = ImportCoordinator.Choice.retrying(summary.problems, else: choice) }
            run([row], only: only)
        case .fullDiskAccess:
            // Import went ahead before macOS's no was known: it's done over once the OK is given.
            if case .done = row.state {
                row.needAccess()
                row.isChosen = true
                importAfterAccess = true
                refresh()
            }
            allow(row)
        case .primaryPassword, .exportFromApplePasswords:
            // These need a password or an export file; the Import window walks through both.
            ImportWindowController.show()
        case .none:
            break
        }
        needsLayout = true
    }

    /// macOS opens a browser's private folder to an app once you pick that folder yourself. The panel opens on
    /// it already, so it's one click on Allow.
    private func allow(_ row: BrowserRow) {
        guard let window else { return }
        switch row.source.kind {
        case .chromium(let browser) where row.triedPicker:
            // macOS 27 keeps some browsers' folders private unless you switch them on, under Zigzag, in
            // Privacy & Security › Files & Folders.
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
            row.note(String(localized: "In Files & Folders, find Zigzag and turn on \(browser.name). Then come back and click Check Again.",
                             comment: "Under a browser in the welcome window. The placeholder is a browser’s name; Files & Folders is a pane in macOS’s System Settings, Check Again a button here."))
            row.awaitSettings()
        case .chromium(let browser):
            row.triedPicker = true
            let folder = BrowserFolders.applicationSupport.appendingPathComponent(browser.root)
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.directoryURL = folder.deletingLastPathComponent()
            panel.prompt = String(localized: "Allow", comment: "Button of the folder panel that lets Zigzag read a browser’s data, from the welcome window.")
            panel.message = String(localized: "Click Allow to let Zigzag read \(browser.name)’s bookmarks and passwords. Nothing in \(browser.name) changes.",
                                   comment: "Message of the folder panel that lets Zigzag read a browser’s data. The placeholder is a browser’s name.")
            panel.beginSheetModal(for: window) { [weak self, weak row] _ in
                guard let self, let row else { return }
                row.recheckAccess()
                self.refresh()
            }
            DispatchQueue.main.async { panel.directoryURL = folder }
        case .safari:
            let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari", isDirectory: true)
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.directoryURL = folder
            panel.prompt = String(localized: "Allow", comment: "Button of the folder panel that lets Zigzag read a browser’s data, from the welcome window.")
            panel.message = String(localized: "Click Allow to let Zigzag read Safari’s bookmarks and history. Nothing in Safari changes.",
                                   comment: "Message of the folder panel that lets Zigzag read Safari’s data.")
            panel.beginSheetModal(for: window) { [weak self, weak row] _ in
                guard let self, let row else { return }
                row.recheckAccess()
                self.refresh()
            }
        case .orion:
            // Its folder has no picker step of its own here: macOS's switch for it is in Files & Folders.
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
            row.note(String(localized: "In Files & Folders, find Zigzag and turn on \(OrionImporter.name). Then come back and click Check Again.",
                             comment: "Under a browser in the welcome window. The placeholder is a browser’s name; Files & Folders is a pane in macOS’s System Settings, Check Again a button here."))
            row.awaitSettings()
        default:
            break
        }
    }

    /// A CSV from a password manager (1Password, Bitwarden…) or Safari's export.
    private func pickFile() {
        guard let window, !isImporting else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .zip, .html]
        panel.message = String(localized: "Choose a password export (a .csv file), a bookmarks export (an .html file) or Safari’s exported browsing data (a .zip file).",
                               comment: "Message of the open panel from the welcome window’s Import a password file… link.")
        panel.prompt = String(localized: "Import", comment: "Main button in the Import window.")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.run([self.addFile(url)])
        }
    }

    /// The chosen file's row. The first takes the empty note's place, with a link under it to choose another.
    private func addFile(_ url: URL) -> BrowserRow {
        if rows.isEmpty { fileLink.isHidden = false }
        return add(ImportCoordinator.fileSource(url), chosen: true)
    }

    override func preferredHeight(for width: CGFloat) -> CGFloat {
        let list = rows.isEmpty ? emptyFrames(for: width).button.maxY : rows.map { $0.height(for: width) }.reduce(0, +)
        return list + linkHeight + (hint.stringValue.isEmpty ? 0 : hint.lineHeight + Tokens.Space.x3)
    }

    /// The empty note's places. The heading's capitals sit on the card's padding as the button's foot does, and the
    /// button's edge on the words' edge.
    private func emptyFrames(for width: CGFloat) -> (heading: NSRect, note: NSRect, button: NSRect) {
        let scale = window?.backingScaleFactor ?? 2
        let capsTop = (emptyHeading.capsSpan.top * scale).rounded() / scale
        let heading = NSRect(x: 0, y: -capsTop, width: width, height: emptyHeading.lineHeight)
        let noteHeight = ceil(emptyNote.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude)).height)
        let note = NSRect(x: 0, y: heading.maxY + Tokens.Space.x1, width: width, height: noteHeight)
        let button = NSRect(x: Label.inset, y: note.maxY + Tokens.Space.x4, width: chooseFile.fittingWidth, height: Tokens.Space.x8)
        return (heading, note, button)
    }

    /// Room for the file link under the list, while it shows.
    private var linkHeight: CGFloat { (fileLink.isHidden ? 0 : Tokens.Space.x3 + Tokens.Space.x8) + signInsHeight }

    /// Room for the sign-ins choice and its line under the list, while they show.
    private var signInsHeight: CGFloat { signIns.isHidden ? 0 : Tokens.Space.x3 + OptionRow.height }

    override func layout() {
        super.layout()
        let pad: CGFloat = 0
        let width = bounds.width
        var ry: CGFloat = 0
        for (i, row) in rows.enumerated() {
            let h = row.height(for: width)
            row.frame = NSRect(x: 0, y: ry, width: width, height: h)
            ry += h
            // Separators run from the rows' text to where their marks and buttons end.
            if i < separators.count { separators[i].frame = NSRect(x: BrowserRow.textInset, y: ry, width: width - BrowserRow.textInset - BrowserRow.pad, height: Tokens.Metric.hairline) }
        }
        scroll.isHidden = rows.isEmpty
        let room = bounds.height - linkHeight - (hint.stringValue.isEmpty ? 0 : hint.lineHeight + Tokens.Space.x3)
        scroll.frame = NSRect(x: pad, y: 0, width: width, height: min(ry, max(room, 0)))
        list.frame = NSRect(x: 0, y: 0, width: width, height: ry)
        if rows.isEmpty {
            let empty = emptyFrames(for: width)
            emptyHeading.frame = empty.heading
            emptyNote.frame = empty.note
            chooseFile.frame = empty.button
        }
        // Right under the list, lined up with its text.
        let below = scroll.frame.maxY
        if !signIns.isHidden {
            // Its own strip a little below the list: about the import, not one more browser in it.
            signIns.frame = NSRect(x: pad, y: below + Tokens.Space.x3, width: width, height: OptionRow.height)
        }
        fileLink.frame = NSRect(x: pad - Tokens.Space.x2, y: below + signInsHeight + Tokens.Space.x3, width: fileLink.fittingWidth, height: Tokens.Space.x8)
        hint.alignment = .left
        hint.frame = NSRect(x: 0, y: bounds.height - hint.lineHeight, width: width, height: hint.lineHeight)
    }
}

/// The import step's picture: the browsers you've picked, the way across, and Zigzag. While importing, dots
/// run along the way across; when it's done, Zigzag gets a check.
final class IntoZigzag: NSView {
    enum State { case idle, importing, done }
    /// One round of the importing wave, in seconds.
    static let wave: Double = 1.6
    #if DEBUG
    static weak var shown: IntoZigzag?
    #endif
    private var sources: [NSImageView] = []
    private let zigzag = NSImageView()
    private var dots: [CALayer] = []
    private let badge = NSImageView()
    private let caption = Label("", font: Tokens.Font.title(.semibold), color: Brand.ribbon)
    private var state = State.idle

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        zigzag.image = NSApp.applicationIconImage
        zigzag.wantsLayer = true
        #if DEBUG
        Self.shown = self
        #endif
        badge.image = Tokens.Symbol.image("checkmark.circle.fill", size: 38)
        badge.contentTintColor = Tokens.Color.success
        badge.wantsLayer = true
        badge.isHidden = true
        caption.alignment = .center
        [zigzag, badge, caption].forEach { addSubview($0) }
        for _ in 0..<3 {
            let dot = CALayer()
            dot.backgroundColor = Brand.ribbon.withAlphaComponent(0.6).cgColor
            dot.cornerRadius = 4
            layer?.addSublayer(dot)
            dots.append(dot)
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func show(_ icons: [NSImage]) {
        sources.forEach { $0.removeFromSuperview() }
        sources = icons.map { image in
            let view = NSImageView(image: image)
            view.imageScaling = .scaleProportionallyUpOrDown
            addSubview(view)
            return view
        }
        needsLayout = true
    }

    func set(_ new: State) {
        guard new != state else { return }
        state = new
        // One wave rolls toward Zigzag over and over while it works: every dot is already moving, each a step
        // behind the one before.
        let period = Self.wave
        let now = CACurrentMediaTime()
        // Where each dot is right now, so finishing fades from there instead of snapping.
        let showing = dots.map { $0.presentation()?.opacity ?? $0.opacity }
        for (i, dot) in dots.enumerated() {
            dot.removeAllAnimations()
            guard new == .importing else { continue }
            // A ripple: each dot swells and fades in turn, overlapping the next, then all three rest a moment
            // before the next ripple, so it breathes instead of chasing its tail.
            let samples = 64
            let start = Double(i) * 0.17, width = 0.42
            let bump = (0...samples).map { k -> Double in
                let t = (Double(k) / Double(samples) - start) / width
                guard t > 0, t < 1 else { return 0 }
                return 0.5 - 0.5 * cos(2 * .pi * t)
            }
            let glow = CAKeyframeAnimation(keyPath: "opacity")
            glow.values = bump.map { 0.25 + 0.75 * $0 }
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = bump.map { 1 + 0.3 * $0 }
            let both = CAAnimationGroup()
            // With Reduce Motion, the dots only glow in turn; nothing swells.
            both.animations = Tokens.Motion.reduceMotion ? [glow] : [glow, grow]
            both.duration = period
            both.repeatCount = .infinity
            both.timingFunction = CAMediaTimingFunction(name: .linear)
            both.beginTime = now
            dot.add(both, forKey: "run")
        }
        caption.stringValue = new == .importing ? String(localized: "Bringing it over…", comment: "Title of the Import window while importing.")
            : new == .done ? String(localized: "All in Zigzag", comment: "Welcome window’s import step, once everything came over.") : ""
        badge.isHidden = true
        if new == .done {
            // Each browser glides into Zigzag and fades, one after another; then Zigzag gets a little pop.
            let target = zigzag.frame
            for (k, view) in sources.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.07) {
                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = Tokens.Motion.large
                        ctx.timingFunction = Tokens.Motion.easeOut
                        if !Tokens.Motion.reduceMotion { view.animator().frame = target.insetBy(dx: 26, dy: 26) }
                        view.animator().alphaValue = 0
                    }, completionHandler: { MainActor.assumeIsolated { view.removeFromSuperview() } })
                }
            }
            // The wave fades out where it is, rather than vanishing mid-step.
            for (dot, from) in zip(dots, showing) {
                let out = CABasicAnimation(keyPath: "opacity")
                out.fromValue = from
                out.toValue = 0
                out.duration = Tokens.Motion.large
                out.timingFunction = Tokens.Motion.easeOut
                dot.add(out, forKey: "out")
                dot.opacity = 0
            }
            let delay = 0.45 + Double(max(sources.count - 1, 0)) * 0.07
            sources = []
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let layer = self.zigzag.layer else { return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = Tokens.Motion.reduceMotion ? 0 : Tokens.Motion.large
                    ctx.timingFunction = Tokens.Motion.easeOut
                    ctx.allowsImplicitAnimation = true
                    self.layoutSubtreeIfNeeded()
                }
                guard !Tokens.Motion.reduceMotion else { self.needsLayout = true; return }
                let pop = CABasicAnimation(keyPath: "transform.scale")
                pop.fromValue = 0.9
                pop.toValue = 1
                pop.duration = Tokens.Motion.large
                pop.timingFunction = Tokens.Motion.easeOut
                layer.add(pop, forKey: "pop")
                self.needsLayout = true
            }
            return
        }
        if new == .done, let layer = badge.layer, !Tokens.Motion.reduceMotion {
            // The check lands once, eased out, no bounce.
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            let pop = CABasicAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.6
            pop.toValue = 1
            pop.duration = Tokens.Motion.large
            pop.timingFunction = Tokens.Motion.easeOut
            layer.add(pop, forKey: "pop")
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // Every icon the same size: the browsers in a little fanned stack, then the way across, then Zigzag.
        let size: CGFloat = 104, way: CGFloat = 96
        // Every browser you picked, however many: the stack tightens to keep the row inside the panel.
        let room = bounds.width - 64 - way - size - size
        let step = sources.count > 1 ? min(30, max(10, room / CGFloat(sources.count - 1))) : 0
        let stack = sources.isEmpty ? 0 : size + CGFloat(sources.count - 1) * step
        let row = sources.isEmpty ? size : stack + way + size
        var x = round((bounds.width - row) / 2)
        let top = round(bounds.height / 2 - size / 2) - 16
        for (k, view) in sources.enumerated() {
            view.frame = NSRect(x: x + CGFloat(k) * step, y: top, width: size, height: size)
            view.wantsLayer = true
            // A slight fan: each one turned a touch, the newest flat on top.
            let turn = CGFloat(sources.count - 1 - k) * -0.06
            view.frameCenterRotation = turn * 180 / .pi
        }
        x += stack
        let mid = top + size / 2
        Tokens.Motion.withoutAnimation {
            for (i, dot) in dots.enumerated() {
                dot.isHidden = sources.isEmpty && state != .done
                dot.frame = CGRect(x: x + (way - 8 * 3 - 12 * 2) / 2 + CGFloat(i) * 20, y: mid - 4, width: 8, height: 8)
                dot.opacity = state == .importing ? 0.2 : state == .done ? 0 : 0.6
            }
        }
        if !sources.isEmpty { x += way }
        zigzag.frame = NSRect(x: x, y: top, width: size, height: size)
        // Done: the dots give way to one check, halfway across.
        badge.frame = NSRect(x: x - way / 2 - 20, y: mid - 20, width: 40, height: 40)
        caption.frame = NSRect(x: 0, y: top + size + 28, width: bounds.width, height: caption.lineHeight)
        if state == .done {
            let check = NSTextAttachment()
            let symbol = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: Tokens.TypeSize.title, weight: .semibold).applying(.init(paletteColors: [.white, Tokens.Color.success])))
            check.image = symbol
            let text = NSMutableAttributedString(attachment: check)
            text.append(NSAttributedString(string: "  " + String(localized: "All in Zigzag", comment: "Welcome window’s import step, once everything came over."), attributes: [.font: Tokens.Font.title(.semibold), .foregroundColor: Brand.ribbon]))
            let style = NSMutableParagraphStyle(); style.alignment = .center
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
            caption.attributedStringValue = text
        }
    }
}

// MARK: - Tiles

/// A square you tap to pick: an icon over a name, and a check when it's picked. Light on the blue.
private final class PickTile: InteractiveView {
    var isPicked = false { didSet { refresh() } }
    override func accessibilityValue() -> Any? { isPicked ? 1 : 0 }
    var isLocked = false { didSet { refresh() } }
    var onToggle: (() -> Void)?
    let icon = NSImageView()
    private let name: Label
    let detail = Label("", font: Tokens.Font.small(), color: Onboard.dim(0.6))
    private let check = NSImageView()
    private let spinner = RibbonView()
    private let horizontal: Bool

    init(name text: String, horizontal: Bool = false) {
        name = Label(text, font: Tokens.Font.body(.medium), color: Onboard.ink)
        self.horizontal = horizontal
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.panel
        layer?.cornerCurve = .continuous
        icon.imageScaling = .scaleProportionallyUpOrDown
        name.alignment = horizontal ? .left : .center
        check.image = Tokens.Symbol.image("checkmark.circle.fill", size: 18)
        check.wantsLayer = true
        check.layer?.cornerRadius = 9
        check.contentTintColor = Onboard.ink
        spinner.color = Onboard.ink
        spinner.isHidden = true
        [icon, name, detail, check, spinner].forEach { addSubview($0) }
        onClick = { [weak self] _ in
            guard let self, !self.isLocked else { return }
            self.isPicked.toggle()
            self.onToggle?()
        }
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(text)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private func refresh() {
        // Quiet at rest, a soft accent wash and a check when picked: the icon does the talking.
        let fill = isPicked ? Onboard.accent.withAlphaComponent(0.12) : Onboard.tint.withAlphaComponent(isHovered && !isLocked ? 0.06 : 0)
        layer?.backgroundColor = cgColor(fill)
        layer?.borderWidth = 0
        check.contentTintColor = Onboard.accent
        // Behind the symbol's cut-out tick, so the tick reads in either appearance.
        check.layer?.backgroundColor = cgColor(Onboard.onAccent)
        check.isHidden = !isPicked || !spinner.isHidden
    }

    override func stateDidChange(animated: Bool) { refresh() }

    override func layout() {
        super.layout()
        spinner.frame = NSRect(x: bounds.width - 16 - 8, y: 8, width: 16, height: 16)
        if horizontal {
            let s: CGFloat = 30
            icon.frame = NSRect(x: 14, y: (bounds.height - s) / 2, width: s, height: s)
            let x = icon.frame.maxX + 12
            let block = name.lineHeight + 1 + detail.lineHeight
            name.frame = NSRect(x: x, y: (bounds.height - block) / 2, width: bounds.width - x - 28, height: name.lineHeight)
            detail.frame = NSRect(x: x, y: name.frame.maxY + 1, width: bounds.width - x - 12, height: detail.lineHeight)
        } else {
            let s: CGFloat = 40
            // The icon and name centered as one block, so a picked tile's wash has even room above and below.
            let top = round((bounds.height - s - 8 - name.lineHeight) / 2)
            icon.frame = NSRect(x: (bounds.width - s) / 2, y: top, width: s, height: s)
            // Picked: a small check on the icon's bottom-right corner, like a selected photo.
            check.frame = NSRect(x: icon.frame.maxX - 13, y: icon.frame.maxY - 13, width: 18, height: 18)
            name.frame = NSRect(x: 4, y: icon.frame.maxY + 8, width: bounds.width - 8, height: name.lineHeight)
        }
    }
}

/// A site you might use every day, with the Mac app that goes with it (for its icon) when there is one.
private struct Suggestion {
    let name: String
    let url: URL
    let app: String?
    var icon: URL?
    /// No sharp icon on the web: suggested only when its app is here, to borrow the app's icon.
    var onlyWithApp = false
    /// An icon shipped with Zigzag, by resource name.
    var bundled: String? = nil
    /// Always suggested, whatever's installed.
    var always = false
    var appURL: URL? { app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }
}

/// Icons, sharp at tile size: the Mac app's own icon if it's installed, else the site's large icon, fetched by
/// domain from one icon service (nothing about you is sent). A globe shows until each arrives.
@MainActor private var iconCache: [URL: NSImage] = [:]
@MainActor private var iconWaiters: [URL: [(NSImage) -> Void]] = [:]

/// Fetches an icon once, sharing it with everyone who asked; started early so it's there when the step opens.
@MainActor private func fetchIcon(_ source: URL, then: ((NSImage) -> Void)? = nil) {
    if let image = iconCache[source] { then?(image); return }
    let first = iconWaiters[source] == nil
    iconWaiters[source, default: []].append(then ?? { _ in })
    guard first else { return }
    Task { @MainActor in
        // Read by the sandboxed picture helper, like any picture a site sends.
        guard let (data, _) = try? await URLSession.cookieless.data(for: WebKitSetup.pageLikeRequest(source)),
              let image = await SafePictures.shared.decode(data, maxSide: 256)?.nsImage else {
            iconWaiters[source] = nil
            return
        }
        iconCache[source] = image
        iconWaiters.removeValue(forKey: source)?.forEach { $0(image) }
    }
}

private func iconSource(site: URL, explicit: URL?) -> URL? {
    explicit ?? site.host().flatMap { URL(string: "https://www.google.com/s2/favicons?domain=\($0)&sz=128") }
}

/// A web logo set in a white rounded tile the size of a Mac app icon's artwork, so logos and app icons read as
/// one set side by side.
private func appTile(_ logo: NSImage) -> NSImage {
    NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
        let tile = rect.insetBy(dx: 12, dy: 12)
        NSGraphicsContext.current?.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: tile, xRadius: 24, yRadius: 24).fill()
        NSGraphicsContext.current?.restoreGraphicsState()
        logo.draw(in: tile.insetBy(dx: 20, dy: 20), from: .zero, operation: .sourceOver, fraction: 1)
        return true
    }
}

private func loadIcon(_ tile: PickTile, site: URL, app: URL? = nil, explicit: URL? = nil, bundled: String? = nil) {
    if let bundled, let url = Bundle.main.url(forResource: bundled, withExtension: "png"), let image = NSImage(contentsOf: url) {
        FaviconStore.shared.remember(image, for: site)
        tile.icon.image = image.size.width >= 128 && bundled == "avoidxray" ? appTileFull(image) : appTile(image)
        tile.icon.contentTintColor = nil
        return
    }
    if let app {
        tile.icon.image = NSWorkspace.shared.icon(forFile: app.path)
        tile.icon.contentTintColor = nil
        // The sidebar still wants the site's own icon, for the favorite.
        if let source = iconSource(site: site, explicit: explicit) { fetchIcon(source) { image in FaviconStore.shared.remember(image, for: site) } }
        return
    }
    tile.icon.image = Tokens.Symbol.image("globe", size: 22)
    tile.icon.contentTintColor = Onboard.dim(0.7)
    guard let source = iconSource(site: site, explicit: explicit) else { return }
    fetchIcon(source) { image in FaviconStore.shared.remember(image, for: site) }
    fetchIcon(source) { [weak tile] image in
        tile?.icon.image = appTile(image)
        tile?.icon.contentTintColor = nil
    }
}

/// An icon that's already a full square design, rounded and sized like an app icon.
private func appTileFull(_ art: NSImage) -> NSImage {
    NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
        let tile = rect.insetBy(dx: 12, dy: 12)
        NSBezierPath(roundedRect: tile, xRadius: 24, yRadius: 24).addClip()
        art.draw(in: tile, from: .zero, operation: .sourceOver, fraction: 1)
        return true
    }
}

// MARK: - Everyday sites

/// The sites people open every day, as tiles: the ones you pick become favorites at the top of the sidebar.
final class SitesPicker: StepContent {
    private static let all: [Suggestion] = [
        Suggestion(name: "Gmail", url: URL(string: "https://mail.google.com")!, app: nil,
                   icon: URL(string: "https://www.gstatic.com/images/branding/product/2x/gmail_2020q4_48dp.png")),
        Suggestion(name: String(localized: "onboarding.site.calendar", defaultValue: "Calendar", comment: "A site to pin in the welcome window: Google Calendar, named as Google names it in your language."), url: URL(string: "https://calendar.google.com")!, app: nil,
                   icon: URL(string: "https://ssl.gstatic.com/calendar/images/dynamiclogo_2020q4/calendar_31_2x.png")),
        Suggestion(name: "YouTube", url: URL(string: "https://www.youtube.com")!, app: nil),
        Suggestion(name: String(localized: "onboarding.site.drive", defaultValue: "Drive", comment: "A site to pin in the welcome window: Google Drive, named as Google names it in your language."), url: URL(string: "https://drive.google.com")!, app: "com.google.drivefs",
                   icon: URL(string: "https://www.gstatic.com/images/branding/product/2x/drive_2020q4_48dp.png")),
        Suggestion(name: "Notion", url: URL(string: "https://www.notion.so")!, app: "notion.id"),
        Suggestion(name: "ChatGPT", url: URL(string: "https://chatgpt.com")!, app: "com.openai.chat"),
        Suggestion(name: "Claude", url: URL(string: "https://claude.ai")!, app: "com.anthropic.claudefordesktop"),
        Suggestion(name: "Spotify", url: URL(string: "https://open.spotify.com")!, app: "com.spotify.client"),
        Suggestion(name: "Slack", url: URL(string: "https://app.slack.com")!, app: "com.tinyspeck.slackmacgap"),
        Suggestion(name: "Figma", url: URL(string: "https://www.figma.com")!, app: "com.figma.Desktop"),
        Suggestion(name: "GitHub", url: URL(string: "https://github.com")!, app: nil),
        Suggestion(name: "AvoidXray", url: URL(string: "https://avoidxray.com")!, app: nil, bundled: "avoidxray", always: true),
        Suggestion(name: "WhatsApp", url: URL(string: "https://web.whatsapp.com")!, app: "net.whatsapp.WhatsApp", onlyWithApp: true),
        Suggestion(name: "Discord", url: URL(string: "https://discord.com/app")!, app: "com.hnc.Discord"),
        Suggestion(name: "X", url: URL(string: "https://x.com")!, app: nil),
        Suggestion(name: "Instagram", url: URL(string: "https://www.instagram.com")!, app: nil),
    ]
    /// Starts the icons while you're still on the first screens.
    static func preload() {
        for site in sites where site.appURL == nil { if let source = iconSource(site: site.url, explicit: site.icon) { fetchIcon(source) } }
    }

    /// Twelve: the ones whose apps are on this Mac first, since those are the ones you use.
    private static var sites: [Suggestion] {
        let pinned = all.filter(\.always)
        let (have, rest) = (all.filter { $0.appURL != nil && !$0.always }, all.filter { $0.appURL == nil && !$0.onlyWithApp && !$0.always })
        return Array((have + pinned + rest).prefix(12))
    }
    private var tiles: [(PickTile, URL, String)] = []
    /// The sites that were favorites already as the step opened.
    private var had: Set<URL> = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        let have = Set(Library.shared.favorites(in: Profile.defaultID).map { TabManager.normalize($0.url) })
        for site in Self.sites {
            let tile = PickTile(name: site.name)
            tile.isPicked = have.contains(TabManager.normalize(site.url))
            if tile.isPicked { had.insert(site.url) }
            tile.onToggle = { [weak self] in self?.showPicked() }
            addSubview(tile)
            tiles.append((tile, site.url, site.name))
            loadIcon(tile, site: site.url, app: site.appURL, explicit: site.icon, bundled: site.bundled)
        }
        preview.page = .blank
        preview.tabs = [String(localized: "New Tab", comment: "A tab’s title before it has a page, in the sidebar.")]
        preview.favoritesView.onReorder = { [weak self] bookmark, index in
            guard let self, let from = self.order.firstIndex(where: { $0.id == bookmark.id }) else { return }
            self.order.remove(at: from)
            self.order.insert(bookmark, at: min(index, self.order.count))
            self.preview.liveFavorites = self.order
        }
        // Icons can still be arriving; the window catches up.
        for delay in [0.4, 1.2, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.showPicked() } }
    }

    required init?(coder: NSCoder) { fatalError() }

    private var picked: [(URL, String)] { tiles.filter { $0.0.isPicked }.map { ($0.1, $0.2) } }

    /// Picked sites in the order you've arranged them (drag them in the window on the right).
    private var order: [Bookmark] = []
    private var ids: [URL: UUID] = [:]

    /// The window on the right gains each site you pick as a favorite, as you pick it.
    private func showPicked() {
        let picked = tiles.filter { $0.0.isPicked }
        let urls = Set(picked.map(\.1))
        order.removeAll { !urls.contains($0.url) }
        for (_, url, name) in picked where !order.contains(where: { $0.url == url }) {
            let id = ids[url] ?? UUID()
            ids[url] = id
            order.append(Bookmark(id: id, url: url, title: name))
        }
        preview.liveFavorites = order
        onChange?()
    }
    override var primaryTitle: String { String(localized: "Continue", comment: "Main button of a step in the welcome window.") }

    override func commit(_ done: @escaping () -> Void) {
        let favorites = Library.shared.favorites(in: Profile.defaultID)
        let have = Set(favorites.map { TabManager.normalize($0.url) })
        for bookmark in order where !have.contains(TabManager.normalize(bookmark.url)) { _ = Library.shared.addFavorite(url: bookmark.url, title: bookmark.title, in: Profile.defaultID) }
        // One that was a favorite already and is picked no more goes.
        let unpicked = Set(tiles.filter { had.contains($0.1) && !$0.0.isPicked }.map { TabManager.normalize($0.1) })
        let gone = favorites.filter { unpicked.contains(TabManager.normalize($0.url)) }.map(\.id)
        if !gone.isEmpty { Library.shared.removeBookmarks(gone) }
        done()
    }

    private static let columns = 6
    override func preferredHeight(for width: CGFloat) -> CGFloat {
        let size = floor((width - CGFloat(Self.columns - 1) * 8) / CGFloat(Self.columns))
        let lines = CGFloat((tiles.count + Self.columns - 1) / Self.columns)
        return lines * size + (lines - 1) * 8
    }

    override func layout() {
        super.layout()
        let columns = Self.columns, gap: CGFloat = 8
        let size = floor((bounds.width - CGFloat(columns - 1) * gap) / CGFloat(columns))
        let x0: CGFloat = 0, y0: CGFloat = 0
        for (i, (tile, _, _)) in tiles.enumerated() {
            tile.frame = NSRect(x: x0 + CGFloat(i % columns) * (size + gap), y: y0 + CGFloat(i / columns) * (size + gap), width: size, height: size)
        }
    }
}

// MARK: - Ads

/// Two clear answers, one picked, over a page that shows the difference: with ads, banners and a pop-up crowd
/// the article; blocked, it's just the article.
private final class AdsPicker: StepContent {
    private let yes = Onboard.outline(String(localized: "Block Ads", comment: "Answer in the welcome window’s ad blocking step."))
    private let no = Onboard.outline(String(localized: "Show Ads", comment: "Answer in the welcome window’s ad blocking step."))
    /// What's set now: Back to this step shows the answer already given.
    private var block = ContentBlocker.isEnabled { didSet { Onboard.mark(chosen: block ? yes : no, other: block ? no : yes) } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        yes.onClick = { [weak self] _ in self?.block = true }
        no.onClick = { [weak self] _ in self?.block = false }
        [yes, no].forEach { addSubview($0) }
        Onboard.mark(chosen: block ? yes : no, other: block ? no : yes)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isQuestion: Bool { true }
    override func preferredHeight(for width: CGFloat) -> CGFloat { Onboard.answerHeight }

    override func commit(_ done: @escaping () -> Void) {
        ContentBlocker.isEnabled = block
        done()
    }

    override func layout() {
        super.layout()
        Onboard.layoutAnswers([yes, no], in: bounds)
    }
}

/// The window on the right of every step: a drawing of Zigzag in your space's color that shows what each choice
/// does: the favorites you pick, the extensions you add, a page with or without ads.
final class LiveBrowser: NSView {
    enum Page: Equatable { case blank, wikipedia, news(ads: Bool) }
    var favorites: [NSImage]? { didSet { needsDisplay = true } }
    /// Favorites drawn with a ring: the ones you just picked.
    var highlightsFavorites = false { didSet { needsDisplay = true } }
    var extensions: [NSImage] = [] { didSet { needsDisplay = true } }
    /// Zigzag's own favorites grid, for the step where you pick them: it looks and drags exactly like the app's.
    let favoritesView = FavoritesView()
    var liveFavorites: [Bookmark]? {
        didSet {
            favoritesView.isHidden = liveFavorites == nil
            favoritesView.reload(favorites: (liveFavorites ?? []).map { ($0, partners: []) }, selectedID: nil)
            needsLayout = true
            needsDisplay = true
        }
    }
    private let side: CGFloat = 170
    private var shotsToken: SignalToken?
    var page: Page = .wikipedia { didSet { needsDisplay = true } }
    var tabs = ["Wikipedia", String(localized: "Recipes", comment: "A sample tab’s title in the welcome window’s picture of Zigzag."),
                String(localized: "Trip ideas", comment: "A sample tab’s title in the welcome window’s picture of Zigzag.")] { didSet { needsDisplay = true } }
    private var background: NSColor = SpaceColor.sky.background
    /// Where a gradient ends, which way it runs, how grainy, and whether it's see-through: the frame as the real one draws it.
    private var background2: NSColor?
    private var angle: Double = 90
    private var grain: Double = 0
    private var texture: String?
    private var glass = false
    private var accent: NSColor = Brand.Theme.brand.accent
    private var isDark = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 30
        layer?.shadowOffset = CGSize(width: 0, height: -16)
        favoritesView.isHidden = true
        addSubview(favoritesView)
        shotsToken = PageShots.shared.changed.observe { [weak self] in self?.needsDisplay = true }
        refreshColors()
    }

    override func layout() {
        super.layout()
        favoritesView.frame = NSRect(x: 12, y: 64, width: side - 24, height: max(favoritesView.preferredHeight, 1))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// Takes on the first space's color and look.
    func refreshColors() {
        let space = Library.shared.spaces.first
        let look = space?.readableAppearance
        appearance = look == "dark" ? NSAppearance(named: .darkAqua) : look == "light" ? NSAppearance(named: .aqua) : nil
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.isDark = self.effectiveAppearance.isDark
            self.glass = space?.isSeeThrough == true
            let bg = space?.frameColor ?? SpaceColor.sky.background
            self.background = bg.usingColorSpace(.sRGB) ?? bg
            self.background2 = space?.frameColor2.map { $0.usingColorSpace(.sRGB) ?? $0 }
            self.angle = space?.gradientAngle ?? 90
            self.grain = space?.grain ?? 0
            self.texture = space?.texture
            self.accent = Brand.Theme.of(space).accent.usingColorSpace(.sRGB) ?? Brand.Theme.brand.accent
        }
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12)
        shape.addClip()
        let ink = isDark ? NSColor.white : NSColor.black
        if let background2, let gradient = NSGradient(starting: background, ending: background2) {
            // Flipped, so 90° runs top to bottom, as in the window.
            gradient.draw(in: bounds, angle: CGFloat(angle))
        } else {
            // Glass lets the backdrop behind this little window through, washed white or smoked.
            background.setFill()
            bounds.fill(using: glass ? .sourceOver : .copy)
        }
        if grain > 0.01, let context = NSGraphicsContext.current?.cgContext {
            // The space's own texture at the window's strength (`SpaceFrameView.setGrain`).
            context.saveGState()
            context.setAlpha(CGFloat(min(grain, 1)) * 0.18)
            MaterialImages.texture(texture).setFill()
            bounds.fill(using: .sourceOver)
            context.restoreGState()
        }
        func box(_ r: NSRect, _ color: NSColor, _ radius: CGFloat) {
            color.setFill()
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
        }
        func text(_ string: String, _ point: NSPoint, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor, width: CGFloat = 200) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
                .draw(with: NSRect(x: point.x, y: point.y, width: width, height: size * 1.4), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        let pad: CGFloat = 12
        for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            c.setFill()
            NSBezierPath(ovalIn: NSRect(x: pad + CGFloat(i) * 14, y: 13, width: 9, height: 9)).fill()
        }
        // Address field, with extension icons at its end once you've added some.
        let address = NSRect(x: pad, y: 32, width: side - pad * 2, height: 24)
        box(address, ink.withAlphaComponent(0.07), 7)
        let label: String = { switch page { case .news: "thedailyfield.com"; case .wikipedia: "wikipedia.org"; case .blank: String(localized: "Search or enter address", comment: "Placeholder of the address field, in the welcome window’s picture of Zigzag.") } }()
        text(label, NSPoint(x: address.minX + 8, y: address.minY + 5), size: 10.5, color: ink.withAlphaComponent(0.5), width: address.width - 16)
        // Favorites: the sites you picked, with their own icons.
        let favs = liveFavorites != nil ? [] : favorites ?? Library.shared.favorites.prefix(8).compactMap { FaviconStore.shared.cachedIcon(for: $0.url) }
        let slots = liveFavorites != nil ? 0 : max(4, min(favs.count, 8))
        let cols = 4
        let favW = (side - pad * 2 - CGFloat(cols - 1) * 5) / CGFloat(cols)
        var y: CGFloat = 64
        if liveFavorites != nil { y += favoritesView.preferredHeight + 8 - 37 }
        for i in 0..<slots {
            let r = NSRect(x: pad + CGFloat(i % cols) * (favW + 5), y: y + CGFloat(i / cols) * 37, width: favW, height: 32)
            box(r, ink.withAlphaComponent(0.06), 8)
            if i < favs.count {
                if highlightsFavorites {
                    accent.setStroke()
                    let ring = NSBezierPath(roundedRect: r.insetBy(dx: 0.75, dy: 0.75), xRadius: 8, yRadius: 8)
                    ring.lineWidth = 1.5
                    ring.stroke()
                }
                favs[i].draw(in: NSRect(x: r.midX - 8, y: r.midY - 8, width: 16, height: 16))
            }
        }
        y += CGFloat(max(1, (slots + cols - 1) / cols)) * 37 + 8
        text(Library.shared.spaces.first?.name ?? String(localized: "Personal", comment: "Name of the first space, in the welcome window’s picture of Zigzag."), NSPoint(x: pad + 2, y: y), size: 9.5, weight: .semibold, color: ink.withAlphaComponent(0.5))
        y += 18
        for (i, title) in tabs.enumerated() {
            let r = NSRect(x: pad - 3, y: y + CGFloat(i) * 26, width: side - pad * 2 + 6, height: 23)
            if i == 0 { box(r, isDark ? NSColor.white.withAlphaComponent(0.12) : NSColor.white.withAlphaComponent(0.85), 7) }
            box(NSRect(x: r.minX + 7, y: r.midY - 4, width: 8, height: 8), i == 0 ? accent : ink.withAlphaComponent(0.25), 2)
            text(title, NSPoint(x: r.minX + 22, y: r.minY + 5), size: 11, weight: i == 0 ? .medium : .regular,
                 color: ink.withAlphaComponent(i == 0 ? 0.85 : 0.6), width: r.width - 28)
        }
        var extensionPanel: NSRect?
        if !extensions.isEmpty {
            // Where the app keeps them: site controls, from the button at the end of the address.
            let button = NSRect(x: address.maxX - 22, y: address.minY + 4, width: 16, height: 16)
            box(button, accent.withAlphaComponent(0.2), 4)
            extensionPanel = NSRect(x: address.minX, y: address.maxY + 8, width: 236, height: 150)
        }
        // The page.
        let pageRect = NSRect(x: side, y: 10, width: bounds.width - side - 10, height: bounds.height - 20)
        let pageInk = isDark ? NSColor.white : NSColor.black
        box(pageRect, isDark ? NSColor(white: 0.12, alpha: 1) : .white, 9)
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(roundedRect: pageRect, xRadius: 9, yRadius: 9).addClip()
        let px = pageRect.minX + 22
        let shot: PageShots.Shot? = { switch page { case .wikipedia: .wikipedia; case .news(let ads): ads ? .adsShown : .adsBlocked; case .blank: nil } }()
        if let shot, let image = PageShots.shared.images[shot] {
            // The real page, scaled to the window's width, from the top.
            let scale = max(pageRect.width / image.size.width, pageRect.height / image.size.height)
            image.draw(in: NSRect(x: pageRect.minX, y: pageRect.minY, width: image.size.width * scale, height: image.size.height * scale),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            if case .news(false) = page {
                let badge = NSRect(x: pageRect.minX + 16, y: pageRect.maxY - 42, width: 180, height: 26)
                box(badge, accent, 8)
                text(String(localized: "Ads and trackers blocked", comment: "Badge on a sample page in the welcome window’s picture of Zigzag."), NSPoint(x: badge.minX + 12, y: badge.minY + 6), size: 10.5, weight: .semibold, color: .white, width: 170)
            }
        } else {
        switch page {
        case .blank:
            break
        case .wikipedia:
            text("Wikipedia", NSPoint(x: px, y: pageRect.minY + 20), size: 18, weight: .semibold, color: pageInk.withAlphaComponent(0.85), width: pageRect.width - 44)
            text(String(localized: "The free encyclopedia", comment: "Wikipedia’s tagline, on a sample page in the welcome window’s picture of Zigzag."), NSPoint(x: px, y: pageRect.minY + 46), size: 11, color: pageInk.withAlphaComponent(0.5), width: pageRect.width - 44)
            for (k, w) in [0.9, 0.82, 0.86, 0.64].enumerated() {
                box(NSRect(x: px, y: pageRect.minY + 76 + CGFloat(k) * 13, width: (pageRect.width - 44) * w, height: 6), pageInk.withAlphaComponent(0.12), 3)
            }
            let card = NSRect(x: px, y: pageRect.minY + 142, width: pageRect.width - 44, height: pageRect.height - 162)
            box(card, accent.withAlphaComponent(0.16), 9)
            box(NSRect(x: card.minX + 14, y: card.minY + 14, width: 78, height: 22), accent, 6)
            text(String(localized: "Read more", comment: "A button on a sample news page in the welcome window’s picture of Zigzag."), NSPoint(x: card.minX + 23, y: card.minY + 18), size: 10, weight: .semibold, color: .white, width: 70)
        case .news(let ads):
            text(String(localized: "Today’s news", comment: "Heading of a sample news page in the welcome window’s picture of Zigzag."), NSPoint(x: px, y: pageRect.minY + 20), size: 18, weight: .semibold, color: pageInk.withAlphaComponent(0.85), width: pageRect.width - 44)
            for (k, w) in [0.92, 0.84, 0.88, 0.7, 0.9, 0.8, 0.86, 0.6, 0.88, 0.75].enumerated() {
                box(NSRect(x: px, y: pageRect.minY + 58 + CGFloat(k) * 15 + (k > 4 ? 12 : 0), width: (pageRect.width - 44) * w, height: 6), pageInk.withAlphaComponent(0.12), 3)
            }
            if ads {
                func ad(_ r: NSRect, _ c: NSColor) {
                    box(r, c, 6)
                    text(String(localized: "AD", comment: "Label on a sample ad in the welcome window’s picture of Zigzag."), NSPoint(x: r.minX + 8, y: r.minY + 6), size: 10, weight: .heavy, color: .white.withAlphaComponent(0.9))
                }
                ad(NSRect(x: px, y: pageRect.minY + 50, width: pageRect.width - 44, height: 40), NSColor.systemOrange)
                ad(NSRect(x: pageRect.maxX - 140, y: pageRect.minY + 110, width: 118, height: 110), NSColor.systemPink)
                ad(NSRect(x: pageRect.minX, y: pageRect.maxY - 34, width: pageRect.width, height: 34), NSColor.systemPurple)
                NSColor.black.withAlphaComponent(0.25).setFill()
                pageRect.fill()
                let popup = NSRect(x: pageRect.midX - 100, y: pageRect.midY - 50, width: 200, height: 96)
                box(popup, .white, 12)
                ad(NSRect(x: popup.minX + 14, y: popup.minY + 14, width: popup.width - 28, height: 40), NSColor.systemBlue)
                box(NSRect(x: popup.minX + 14, y: popup.minY + 66, width: 100, height: 8), NSColor(white: 0.85, alpha: 1), 3)
            } else {
                let badge = NSRect(x: pageRect.maxX - 196, y: pageRect.maxY - 40, width: 180, height: 26)
                box(badge, accent.withAlphaComponent(0.14), 8)
                text(String(localized: "Ads and trackers blocked", comment: "Badge on a sample page in the welcome window’s picture of Zigzag."), NSPoint(x: badge.minX + 12, y: badge.minY + 6), size: 10.5, weight: .semibold, color: accent, width: 170)
            }
        }
        }
        NSGraphicsContext.current?.restoreGraphicsState()
        if let panel = extensionPanel {
            NSGraphicsContext.current?.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
            shadow.shadowBlurRadius = 12
            shadow.shadowOffset = NSSize(width: 0, height: -4)
            shadow.set()
            box(panel, isDark ? NSColor(white: 0.17, alpha: 1) : .white, 10)
            NSGraphicsContext.current?.restoreGraphicsState()
            // As the app's site controls draw it: the site, its extensions, then its switches.
            let inset = panel.minX + 14
            if let favicon = FaviconStore.shared.cachedIcon(for: URL(string: "https://www.wikipedia.org")!) {
                favicon.draw(in: NSRect(x: inset, y: panel.minY + 12, width: 16, height: 16))
            }
            text("wikipedia.org", NSPoint(x: inset + 24, y: panel.minY + 11), size: 11.5, weight: .semibold, color: pageInk.withAlphaComponent(0.85))
            text(String(localized: "Secure connection", comment: "In the site panel, in the welcome window’s picture of Zigzag."), NSPoint(x: inset + 24, y: panel.minY + 26), size: 9.5, color: pageInk.withAlphaComponent(0.45))
            box(NSRect(x: inset, y: panel.minY + 46, width: panel.width - 28, height: 1), pageInk.withAlphaComponent(0.08), 0)
            text(String(localized: "Extensions", comment: "Heading in the site panel, in the welcome window’s picture of Zigzag."), NSPoint(x: inset, y: panel.minY + 54), size: 9.5, weight: .semibold, color: pageInk.withAlphaComponent(0.45))
            for (k, icon) in extensions.prefix(6).enumerated() {
                let r = NSRect(x: inset + CGFloat(k) * 32, y: panel.minY + 70, width: 28, height: 28)
                box(r, pageInk.withAlphaComponent(0.06), 8)
                icon.draw(in: r.insetBy(dx: 5, dy: 5))
            }
            text(String(localized: "Block ads and trackers", comment: "Switch in the site panel, in the welcome window’s picture of Zigzag."), NSPoint(x: inset, y: panel.minY + 112), size: 10.5, color: pageInk.withAlphaComponent(0.75))
            let toggle = NSRect(x: panel.maxX - 14 - 26, y: panel.minY + 110, width: 26, height: 16)
            box(toggle, accent, 8)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: toggle.maxX - 14, y: toggle.minY + 2, width: 12, height: 12)).fill()
        }
    }
}

// MARK: - Ready

/// The last step: make Zigzag the browser links open in, then start.
private final class ReadyPicker: StepContent {
    private let yes = Onboard.outline(String(localized: "Set as Default", comment: "Answer in the welcome window’s default browser step."))
    private let no = Onboard.outline(String(localized: "Not Now", comment: "Answer in the welcome window’s default browser step."))
    private var makeDefault = true { didSet { Onboard.mark(chosen: makeDefault ? yes : no, other: makeDefault ? no : yes) } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        yes.onClick = { [weak self] _ in self?.makeDefault = true }
        no.onClick = { [weak self] _ in self?.makeDefault = false }
        [yes, no].forEach { addSubview($0) }
        Onboard.mark(chosen: yes, other: no)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isQuestion: Bool { true }
    override var primaryTitle: String { String(localized: "Start Browsing", comment: "Last button of the welcome window, after importing.") }
    override func preferredHeight(for width: CGFloat) -> CGFloat { Onboard.answerHeight }

    override func commit(_ done: @escaping () -> Void) {
        if makeDefault, !DefaultBrowser.isDefault { DefaultBrowser.make() }
        done()
    }

    override func layout() {
        super.layout()
        Onboard.layoutAnswers([yes, no], in: bounds)
    }
}


/// A clip view whose content starts at the top, so a scrolling list reads top-down.
final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
