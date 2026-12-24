import AppKit

/// "Let *App* use your sign-in to github.com?" (#607): drawn by Zigzag over the top of your front window's page, never
/// in a page. It names the app and the site, says what's copied and from which profile, and quotes the app's reason
/// in its own quieter line. Neither answer is the default: Return does nothing, Escape is Don't Allow, and Allow
/// takes no click for its first second.
final class SignInCard: FloatingPanelView {
    private let picture = NSImageView()
    private let questionLabel = Label("", font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
    private let bodyLabel = Label("", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    private let warningLabel = Label("", font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
    private let quoteLabel = Label("", font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private let fromLabel = Label(String(localized: "From", comment: "Beside the profile menu on the card where an AI app asks for your sign-in to a site: which of your profiles the sign-in is copied from."),
                                  font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    private let fromMenu = DropdownButton()
    private let denyButton = PillButton(title: String(localized: "Don’t Allow", comment: "Button on a site's permission question."))
    private let allowButton = PillButton(title: String(localized: "Allow", comment: "Button on a site's permission question."))

    private var request: SignInRequests.Pending?
    private weak var controller: BrowserWindowController?
    private var monitor: Any?
    private(set) var shownAt = Date.distantFuture
    /// Allow takes no click for its first second, so a click meant for the page under it can't land on it.
    static let allowDelay: TimeInterval = 1
    /// Only in a window in front, a second after it came there: the click that brings Zigzag forward isn't Allow.
    var acceptsAllow: Bool { isInFront && Date().timeIntervalSince(shownAt) >= Self.allowDelay }
    private var frontObservers: [NSObjectProtocol] = []

    private var isInFront: Bool {
        #if DEBUG
        if let debugInFront { return debugInFront }
        #endif
        return NSApp.isActive && window?.isKeyWindow == true
    }

    // MARK: Words

    static func question(app: String?, site: String) -> String {
        guard let app = SignInRequest.line(app, max: SignInRequest.nameMax) else {
            return String(localized: "Let an AI app use your sign-in to \(site)?", comment: "Question on the card when an AI app that gave no name asks for your sign-in to a site. The placeholder is the site, like github.com.")
        }
        return String(localized: "Let \(app) use your sign-in to \(site)?", comment: "Question on the card when an AI app asks for your sign-in to a site. The first placeholder is the app's name as it gives it, the second the site, like github.com.")
    }

    static func body(app: String?, site: String, profile: String) -> String {
        guard let app = SignInRequest.line(app, max: SignInRequest.nameMax) else {
            return String(localized: "Zigzag copies \(site)’s cookies from your \(profile) profile into the AI Apps profile, so AI apps are signed in to \(site) as you and can do there what you can. Your passwords, passkeys and other sites stay out of it.",
                          comment: "On the card when an AI app that gave no name asks for your sign-in. Placeholders: the site, your profile's name, the site again. AI Apps is the name of the profile AI apps use.")
        }
        return String(localized: "Zigzag copies \(site)’s cookies from your \(profile) profile into the AI Apps profile, so \(app) is signed in to \(site) as you and can do there what you can. Your passwords, passkeys and other sites stay out of it.",
                      comment: "On the card when an AI app asks for your sign-in. Placeholders: the site, your profile's name, the app's name, the site again. AI Apps is the name of the profile AI apps use.")
    }

    /// The extra line for a sign-in that opens much more than the site.
    static func warning(for account: SignInRequest.Account?) -> String? {
        switch account {
        case .google?: String(localized: "A Google sign-in also opens your Gmail, Drive and YouTube.", comment: "Extra line on the card when an AI app asks for your sign-in to google.com.")
        case .apple?: String(localized: "An Apple Account sign-in also opens your iCloud data.", comment: "Extra line on the card when an AI app asks for your sign-in to apple.com or icloud.com.")
        case .microsoft?: String(localized: "A Microsoft sign-in also opens your Outlook, OneDrive and Office files.", comment: "Extra line on the card when an AI app asks for your sign-in to a Microsoft site.")
        case .facebook?: String(localized: "A Facebook sign-in also opens Messenger and the sites you sign in to with Facebook.", comment: "Extra line on the card when an AI app asks for your sign-in to facebook.com or instagram.com.")
        case nil: nil
        }
    }

    static func quote(app: String?, reason: String) -> String {
        guard let app = SignInRequest.line(app, max: SignInRequest.nameMax) else {
            return String(localized: "The app says: “\(reason)”", comment: "On the card where an AI app that gave no name asks for your sign-in: the reason it gave, in its own words, in quotes.")
        }
        return String(localized: "\(app) says: “\(reason)”", comment: "On the card where an AI app asks for your sign-in: the app's name, then the reason it gave, in its own words, in quotes.")
    }

    // MARK: Showing

    /// The card for `request` in `controller`, over the top of its page. One card per window at a time; another
    /// waits behind it and comes up when it's answered.
    @discardableResult
    static func show(_ request: SignInRequests.Pending, in controller: BrowserWindowController) -> SignInCard? {
        if let card = request.card, card.window != nil { return card }
        let overlay = controller.root.overlay
        if overlay.subviews.contains(where: { ($0 as? SignInCard)?.isUp == true }) { return nil }
        let card = SignInCard(frame: .zero)
        card.fill(request, profile: preferredSource(request, in: controller))
        card.controller = controller
        request.card = card
        overlay.addSubview(card)
        card.place()
        card.slidesFromTop = true
        card.present()
        card.shownAt = Date()
        card.listen()
        Announcement.post(card.questionLabel.stringValue, priority: .high)
        return card
    }

    /// Up and waiting for an answer.
    var isUp: Bool { request != nil && !dismissing }

    /// The profile of the space you're in, when it has the sign-in, else the first that has it.
    private static func preferredSource(_ request: SignInRequests.Pending, in controller: BrowserWindowController) -> Int {
        let yours = Library.shared.profileID(ofSpace: controller.tabManager.currentSpaceID)
        return request.sources.firstIndex { $0.profile.id == yours } ?? 0
    }

    func fill(_ request: SignInRequests.Pending, profile index: Int) {
        self.request = request
        questionLabel.stringValue = Self.question(app: request.client.name, site: request.site)
        let warning = Self.warning(for: SignInRequest.account(for: request.site))
        warningLabel.stringValue = warning ?? ""
        warningLabel.isHidden = warning == nil
        quoteLabel.stringValue = request.reason.map { Self.quote(app: request.client.name, reason: $0) } ?? ""
        quoteLabel.isHidden = request.reason == nil
        let names = request.sources.map { Library.shared.directory.profile($0.profile.id)?.displayName ?? "" }
        fromMenu.options = names.map { DropdownButton.Option(title: $0) }
        fromMenu.selectedIndex = min(max(0, index), max(0, names.count - 1))
        // With one profile there's nothing to choose: the text names it.
        fromMenu.isHidden = names.count < 2
        fromLabel.isHidden = fromMenu.isHidden
        refreshBody()
        setAccessibilityLabel(questionLabel.stringValue)
    }

    private var chosenIndex: Int { fromMenu.isHidden ? 0 : fromMenu.selectedIndex }
    private var chosenName: String { fromMenu.options.indices.contains(chosenIndex) ? fromMenu.options[chosenIndex].title : "" }

    private func refreshBody() {
        guard let request else { return }
        bodyLabel.stringValue = Self.body(app: request.client.name, site: request.site, profile: chosenName)
        needsLayout = true
        // Another profile's name can take the text to one more line.
        place()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isElevated = true
        radius = Tokens.Radius.panel
        picture.image = Tokens.Symbol.image("person.badge.key", size: Tokens.TypeSize.heading)
        picture.imageScaling = .scaleNone
        picture.contentTintColor = Tokens.Color.textPrimary
        for label in [questionLabel, bodyLabel, warningLabel, quoteLabel] {
            label.lineBreakMode = .byWordWrapping
            label.usesSingleLineMode = false
            label.maximumNumberOfLines = 0
        }
        questionLabel.maximumNumberOfLines = 2
        // The app's words: one line, its end cut, so they can't run on as if Zigzag's.
        quoteLabel.lineBreakMode = .byTruncatingTail
        quoteLabel.usesSingleLineMode = true
        quoteLabel.maximumNumberOfLines = 1
        fromMenu.menuTakesOwnLook = true
        fromMenu.onSelect = { [weak self] _ in self?.refreshBody() }
        denyButton.onClick = { [weak self] _ in self?.answer(allow: false) }
        allowButton.onClick = { [weak self] _ in self?.answer(allow: true) }
        allowButton.isEnabled = false
        [picture, questionLabel, bodyLabel, warningLabel, quoteLabel, fromLabel, fromMenu, denyButton, allowButton].forEach { addSubview($0) }
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func listen() {
        enableAllowLater()
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSApplication.didBecomeActiveNotification] {
            frontObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let fromApp = note.object is NSApplication
                let source = (note.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, fromApp || (self.window.map(ObjectIdentifier.init) == source && source != nil) else { return }
                    self.cameToFront()
                }
            })
        }
        for name in [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification] {
            frontObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let fromApp = note.object is NSApplication
                let source = (note.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, fromApp || (self.window.map(ObjectIdentifier.init) == source && source != nil) else { return }
                    self.allowButton.isEnabled = false
                }
            })
        }
        monitor = EventMonitors.add(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    /// A key while it's up: Escape is Don't Allow; Return isn't an answer at all, so it goes where it would have. Nil when
    /// the card took it.
    func handle(_ event: NSEvent) -> NSEvent? {
        guard isUp, let window, event.window === window,
              event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
        // What's in front of it takes Escape first: What's New, the command bar, a menu (the card's own too), or a word
        // being composed.
        if WhatsNewSheet.isShowing(in: window) || controller?.promptIsCovered == true || MenuPanel.isOpen(in: window)
            || (window.firstResponder as? NSTextInputClient)?.hasMarkedText() == true { return event }
        answer(allow: false)
        return nil
    }

    /// Its window came in front: Allow's second starts over.
    func cameToFront() {
        shownAt = Date()
        allowButton.isEnabled = false
        enableAllowLater()
    }

    private func enableAllowLater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.allowDelay + 0.05) { [weak self] in
            guard let self, self.isUp else { return }
            self.allowButton.isEnabled = self.acceptsAllow
        }
    }

    private func stopListening() {
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        frontObservers.forEach(NotificationCenter.default.removeObserver)
        frontObservers = []
    }

    /// A click on Allow before its first second is over does nothing.
    func answer(allow: Bool) {
        guard let request, !allow || acceptsAllow else { return }
        let profile = request.sources.indices.contains(chosenIndex) ? request.sources[chosenIndex].profile : nil
        Task { await SignInRequests.shared.answer(request, allow: allow, from: profile) }
    }

    /// Answered, or put away with its window: gone, and the next ask waiting in this window comes up.
    func close() {
        guard request != nil else { return }
        request = nil
        stopListening()
        dismiss()
        DispatchQueue.main.async { SignInRequests.shared.showWaiting() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Its window closed with it up: as Don't Allow.
        if window == nil, let request {
            self.request = nil
            stopListening()
            Task { await SignInRequests.shared.answer(request, allow: false, from: nil) }
        }
    }

    // MARK: Layout

    private static let pad = CardOverThePage.pad
    private static let width: CGFloat = 460
    private var textX: CGFloat { Self.pad + CardOverThePage.symbolSide + Tokens.Space.x3 }
    private func textWidth(_ width: CGFloat) -> CGFloat { width - textX - Self.pad }

    private func wrapped(_ label: Label, _ width: CGFloat) -> CGFloat {
        guard !label.isHidden else { return 0 }
        guard !label.usesSingleLineMode else { return label.lineHeight }
        return ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width + Label.inset * 2, height: 400)).height ?? label.lineHeight)
    }

    private var lines: [(Label, CGFloat)] {
        [(questionLabel, 0), (bodyLabel, Tokens.Space.x1), (warningLabel, Tokens.Space.x2), (quoteLabel, Tokens.Space.x2)]
    }

    func height(for width: CGFloat) -> CGFloat {
        let text = textWidth(width)
        var y = Self.pad
        for (label, gap) in lines where !label.isHidden { y += gap + wrapped(label, text) }
        if !fromMenu.isHidden { y += Tokens.Space.x3 + Tokens.Page.controlHeight }
        y += Tokens.Space.x4 + Tokens.Page.controlHeight + Self.pad
        return ceil(y)
    }

    func place() {
        guard let controller else { return }
        let area = controller.root.cardFrame
        let width = min(Self.width, area.width - Tokens.Space.x6)
        // Under an AI app's strip or a file's bar on any page it's over.
        let room = controller.root.paneCards.filter { !$0.isHidden }.map { $0.aiStripRoom + $0.fileBarRoom }.max() ?? 0
        frame = NSRect(x: round(area.midX - width / 2), y: area.minY + room + Tokens.Space.x3, width: width, height: height(for: width))
    }

    /// The sidebar, the window or what's at the page's top changed: the card goes with the page, as a question does.
    static func reposition(in controller: BrowserWindowController, slide: TimeInterval? = nil, timing: CAMediaTimingFunction = Tokens.Motion.drawer) {
        guard let card = controller.root.overlay.subviews.lazy.compactMap({ $0 as? SignInCard }).first(where: \.isUp) else { return }
        card.rePlace(slide: slide, timing: timing) { card.place() }
    }

    private func layoutContent() {
        let text = textWidth(bounds.width)
        // On the question's first line, by its caps.
        let caps = questionLabel.capsSpan
        picture.frame = CardOverThePage.symbolFrame(midY: (Self.pad + (caps.top + caps.bottom) / 2).rounded())
        var y = Self.pad
        for (label, gap) in lines where !label.isHidden {
            y += gap
            let h = wrapped(label, text)
            label.frame = NSRect(x: textX - Label.inset, y: y, width: text + Label.inset * 2, height: h)
            y += h
        }
        let control = Tokens.Page.controlHeight
        if !fromMenu.isHidden {
            y += Tokens.Space.x3
            let fromWidth = ceil(fromLabel.inkWidth) + Label.inset * 2
            fromLabel.frame = NSRect(x: textX - Label.inset, y: y + fromLabel.centeredY(in: control), width: fromWidth, height: fromLabel.lineHeight)
            let pickX = textX + ceil(fromLabel.inkWidth) + Tokens.Space.x2
            let width = min(fromMenu.intrinsicContentSize.width, bounds.width - pickX - Self.pad)
            fromMenu.frame = NSRect(x: pickX, y: y, width: width, height: control)
            y += control
        }
        y += Tokens.Space.x4
        let allowWidth = max(allowButton.fittingWidth, Tokens.Dialog.minButtonWidth)
        let denyWidth = max(denyButton.fittingWidth, Tokens.Dialog.minButtonWidth)
        allowButton.frame = NSRect(x: bounds.width - Self.pad - allowWidth, y: y, width: allowWidth, height: control)
        denyButton.frame = NSRect(x: allowButton.frame.minX - Tokens.Dialog.buttonGap - denyWidth, y: y, width: denyWidth, height: control)
    }

    #if DEBUG
    var debugQuestion: String { questionLabel.stringValue }
    var debugBody: String { bodyLabel.stringValue }
    var debugWarning: String? { warningLabel.isHidden ? nil : warningLabel.stringValue }
    var debugQuote: String? { quoteLabel.isHidden ? nil : quoteLabel.stringValue }
    var debugAllowEnabled: Bool { allowButton.isEnabled }
    func debugStartClock(_ date: Date) { shownAt = date }
    var debugInFront: Bool?
    #endif
}
