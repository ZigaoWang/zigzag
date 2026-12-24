import AppKit

/// On an extension's Chrome Web Store page: the extension itself (its icon and name), that it works in Zigzag,
/// and one button to add it. The store's own button only works in Chrome, so this stands in for it.
final class WebStoreOffer: FloatingPanelView {
    private static weak var current: WebStoreOffer?
    private weak var controller: BrowserWindowController?
    private let icon = NSImageView()
    private let name = Label("", font: Tokens.Font.body(.semibold), color: Tokens.Color.textPrimary)
    private let line = Label(String(localized: "Works in Zigzag", comment: "On the bar over a Chrome Web Store page for an extension that works in Zigzag."), font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    private let add = PillButton(title: String(localized: "Add to Zigzag", comment: "The Chrome Web Store's own button, and the bar over its page: installs the extension."), style: .prominent)
    private let close = IconButton(symbol: "xmark", toolTip: String(localized: "Not Now", comment: "Tooltip of the close button on the bar over a Chrome Web Store page."))
    private let id: String
    private let spinner = Spinner()
    private let done = NSImageView(image: Tokens.Symbol.image("checkmark.circle.fill", size: Tokens.TypeSize.display))
    private var tabToken: SignalToken?
    private var frameObservers: [Any] = []

    static let size = NSSize(width: 400, height: 64)
    /// Widest it grows for a long line before the line wraps.
    static let maxWidth = CardOverThePage.maxWidth

    static func show(_ id: String, in controller: BrowserWindowController) {
        current?.dismiss()
        let offer = WebStoreOffer(id: id, controller: controller)
        current = offer
        controller.root.overlay.addSubview(offer)
        offer.place()
        // The window resizing, the sidebar coming or going, or a split: it stays over the page and fits it.
        for card in controller.promptPageViews {
            offer.frameObservers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: card, queue: .main) { [weak offer] _ in
                MainActor.assumeIsolated { offer?.place() }
            })
        }
        offer.slidesFromTop = true
        offer.present(arrival: .pop)
    }

    #if DEBUG
    static func debugAdd() { current?.install() }

    /// For tests: a line and the button's title (nil hides the button), as a stage would set them.
    static func debugSay(_ text: String, button: String?) {
        guard let current else { return }
        current.add.isHidden = button == nil
        if let button { current.add.title = button }
        current.line.stringValue = text
        current.place()
    }

    /// For tests: a stage, as an install reports it.
    static func debugStage(_ stage: BrowserWindowController.InstallStage) { current?.follow(stage, name: "") }

    static var debugCurrent: WebStoreOffer? { current }
    var debugLine: Label { line }
    var debugButton: PillButton { add }
    #endif

    static func hide() {
        current?.dismiss()
        current = nil
    }

    private init(id: String, controller: BrowserWindowController) {
        self.id = id
        self.controller = controller
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        radius = Tokens.Radius.panel
        icon.image = Tokens.Symbol.image("puzzlepiece.extension", size: Tokens.TypeSize.display)
        icon.contentTintColor = Tokens.Color.textSecondary
        icon.imageScaling = .scaleProportionallyUpOrDown
        refreshName()
        // With more than one profile, the button says which it's added to: the one of the space you're in.
        if Library.shared.hasManyProfiles, let profile = Library.shared.directory.profile(controller.tabManager.profile.id) {
            add.title = String(localized: "Add to \(profile.displayName)", comment: "Button on the bar over a Chrome Web Store page, with more than one profile: installs the extension in the profile named.")
        }
        name.lineBreakMode = .byTruncatingTail
        // A long line (a failure, the theme note, a longer language) wraps; the bar grows to show all of it.
        line.wrapWhenLong()
        done.contentTintColor = Tokens.Color.success
        done.isHidden = true
        [icon, name, line, add, close, spinner, done].forEach { addSubview($0) }
        add.onClick = { [weak self] _ in self?.install() }
        // The store page names the extension once it has loaded; follow it.
        tabToken = controller.tabManager.selectedTab?.changed.observe { [weak self] change in
            guard let self, change == .title || change == .loading else { return }
            self.refreshName()
            // A new title is a new listing too (the store changes listings without loading a page).
            if self.controller?.tabManager.selectedTab?.isLoading == false { self.loadIcon() }
        }
        close.onClick = { _ in Self.hide() }
        onLayout = { [weak self] in self?.layoutContent() }
        loadIcon()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func refreshName() {
        let title = controller?.tabManager.selectedTab?.title ?? ""
        // "Dark Reader - Chrome Web Store" → "Dark Reader"; until the page has a title, a plain stand-in.
        let clean = title.components(separatedBy: " - Chrome Web Store").first ?? ""
        name.stringValue = clean.isEmpty || clean.contains("chromewebstore") ? String(localized: "This extension", comment: "Stands in for an extension's name on the bar over a Chrome Web Store page, before the page has a title.") : clean
    }

    private func install() {
        let shown = name.stringValue
        controller?.installExtension(id) { [weak self] stage in self?.follow(stage, name: shown) }
    }

    /// Each stage on the bar itself: downloading, then the review sheet, then adding, then done or what failed.
    /// `shown`: the name on the bar when you pressed.
    private func follow(_ stage: BrowserWindowController.InstallStage, name shown: String) {
        // The review sheet is the one thing to look at while it's up: the bar steps aside, and comes back
        // with whatever you chose.
        step(aside: stage.isReviewing)
        switch stage {
        case .downloading: busy(String(localized: "Downloading…", comment: "On the bar over a Chrome Web Store page while the extension downloads."))
        case .reviewing:
            busy(String(localized: "Review what it can do, then Add", comment: "On the bar over a Chrome Web Store page while the install sheet is up. Add is the sheet's button."))
            spinner.stopAnimation(nil)
        case .adding: busy(String(localized: "Adding to Zigzag…", comment: "On the bar over a Chrome Web Store page while the extension installs."))
        case .added(let added):
            spinner.stopAnimation(nil)
            add.isHidden = true
            done.isHidden = false
            name.stringValue = added.isEmpty ? shown : added
            line.stringValue = String(localized: "Added. Find it in Site Controls, by the address.", comment: "On the bar over a Chrome Web Store page once the extension is installed. Site controls is the panel by the address.")
            line.textColor = Tokens.Color.textSecondary
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Self.hide() }
        case .failed(let message, let canRetry):
            spinner.stopAnimation(nil)
            add.isHidden = !canRetry
            add.title = String(localized: "Try Again", comment: "Button on the bar over a Chrome Web Store page after installing failed.")
            line.stringValue = message
            line.textColor = Tokens.Color.caution
        case .cancelled:
            spinner.stopAnimation(nil)
            add.isHidden = false
            line.stringValue = String(localized: "Works in Zigzag", comment: "On the bar over a Chrome Web Store page for an extension that works in Zigzag.")
            line.textColor = Tokens.Color.textSecondary
        case .theme:
            // The store's page is a theme, not an extension: the bar stops offering Add and says so (#454).
            spinner.stopAnimation(nil)
            add.isHidden = true
            line.stringValue = ExtensionStore.InstallError.theme.reason
            line.textColor = Tokens.Color.caution
        }
        place()
    }

    private func step(aside: Bool) {
        let alpha: CGFloat = aside ? 0 : 1
        guard alphaValue != alpha else { return }
        Tokens.Motion.animate(Tokens.Motion.change, evenFromKeyboard: true) { self.animator().alphaValue = alpha }
    }

    private func busy(_ text: String) {
        add.isHidden = true
        spinner.startAnimation(nil)
        line.stringValue = text
        line.textColor = Tokens.Color.textSecondary
        place()
    }

    /// The extension's own icon, from the store page.
    private func loadIcon() {
        // Only from this extension's own page, so a previous page's icon never shows.
        guard let tab = controller?.tabManager.selectedTab, ExtensionStore.webStoreID(from: tab.url) == id, !tab.isLoading else { return }
        // The listing's own logo, named for the listing on screen. The store moves between listings without loading
        // a page, so the page's preview image (og:image) can still be the first listing's: never trusted on its own.
        let script = """
            (() => {
              const name = document.title.split(' - Chrome Web Store')[0];
              const logo = [...document.images].find((i) => i.alt === 'Item logo image for ' + name);
              return logo ? logo.src : '';
            })()
            """
        let profile = tab.profile.id
        tab.webView?.evaluateJavaScript(script) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let string = result as? String, let url = URL(string: string), url.scheme == "https" else { return }
                Task { @MainActor [weak self] in
                    // Read by the sandboxed picture helper, like any picture a site sends.
                    guard let (data, _) = try? await SecureDNSRoutes.cookielessSession(for: profile).data(from: url),
                          let image = await SafePictures.shared.decode(data, maxSide: 256)?.nsImage, let self else { return }
                    self.icon.image = image
                    self.icon.contentTintColor = nil
                    // Store icons come square, often on white: set on a rounded tile with a hairline, like an app icon,
                    // so a square one never reads as a pasted box.
                    self.icon.wantsLayer = true
                    self.icon.layer?.cornerCurve = .continuous
                    self.icon.layer?.masksToBounds = true
                    self.icon.layer?.borderWidth = 1 / (self.window?.backingScaleFactor ?? 2)
                    self.needsLayout = true
                }
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        frameObservers.forEach { NotificationCenter.default.removeObserver($0) }
        frameObservers = []
    }

    private static let pad = Tokens.Space.x4
    private static let gap = Tokens.Space.x2
    private static let iconSide = Tokens.Space.x8 + Tokens.Space.x1

    /// Where the text starts.
    private var textX: CGFloat { Self.pad + Self.iconSide + Tokens.Space.x3 }

    /// Room from the text's end to the bar's right edge: the button, check or spinner, and the ×.
    private var rightRoom: CGFloat {
        let thing = !add.isHidden ? add.fittingWidth : (done.isHidden ? Tokens.Space.x4 + 2 : Tokens.Space.x6)
        return Tokens.Space.x3 + thing + Self.gap + close.frame.width + Self.pad - Tokens.Space.x1
    }

    /// Height of the name over the line at a text width.
    private func block(for width: CGFloat) -> CGFloat {
        line.fitLines(width)
        return name.lineHeight + 1 + line.height(forWidth: width)
    }

    /// At the top of the page, in the middle: as wide as the line needs to stay on one line, up to the page's width,
    /// and as tall as its lines once it wraps.
    private func place() {
        guard let card = controller?.root.cardFrame else { return }
        let fixed = textX + rightRoom
        let wanted = max(Self.size.width, ceil(fixed + line.inkWidth + Label.inset * 2))
        let width = max(0, min(wanted, Self.maxWidth, card.width - Tokens.Space.x6))
        let height = max(Self.size.height, ceil(block(for: width - fixed) + Tokens.Space.x3 * 2))
        frame = NSRect(x: round(card.midX - width / 2), y: card.minY + Tokens.Space.x3, width: width, height: height)
        needsLayout = true
    }

    private func layoutContent() {
        let h = bounds.height, pad = Self.pad, gap = Self.gap
        let iconSide = Self.iconSide
        icon.frame = NSRect(x: pad, y: (h - iconSide) / 2, width: iconSide, height: iconSide)
        icon.layer?.cornerRadius = iconSide * 0.26
        icon.layer?.borderColor = Tokens.Color.textPrimary.withAlphaComponent(0.1).cgColor
        let cb = close.frame.width
        close.frame.origin = NSPoint(x: bounds.width - pad + Tokens.Space.x1 - cb, y: (h - cb) / 2)
        let aw = add.fittingWidth, bh = Tokens.Page.controlHeight
        add.frame = NSRect(x: close.frame.minX - gap - aw, y: (h - bh) / 2, width: aw, height: bh)
        let spin = Tokens.Space.x4 + 2, check = Tokens.Space.x6
        spinner.frame = NSRect(x: close.frame.minX - gap - spin, y: (h - spin) / 2, width: spin, height: spin)
        done.frame = NSRect(x: close.frame.minX - gap - check, y: (h - check) / 2, width: check, height: check)
        let x = textX, w = max(0, bounds.width - x - rightRoom)
        let top = round((h - block(for: w)) / 2)
        name.frame = NSRect(x: x, y: top, width: w, height: name.lineHeight)
        line.frame = NSRect(x: x, y: name.frame.maxY + 1, width: w, height: line.height(forWidth: w))
    }
}
