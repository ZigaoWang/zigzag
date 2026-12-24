import AppKit

/// A page's card while the page has nothing to show (#1029): a solid ground in the space's color, and after a moment
/// the site's icon with its name under it, so a wait says what it's for. The page cross-fades from it.
final class LoadingCardView: NSView {
    /// The ground, solid on every space, see-through ones too: close to a page's, so the page arriving is a small
    /// change. The plain card's in a private window, or with no space.
    static func ground(of space: SpaceInfo?, isPrivate: Bool) -> NSColor {
        guard let space, !isPrivate else { return Tokens.Color.cardBackground }
        return Brand.Theme.of(space).wash
    }

    /// What the card says so far.
    enum Stage: Int { case nothing, name, long }

    /// `waited` seconds with nothing to show: a quick page says nothing, and only one still on its way is slow.
    static func stage(waited: TimeInterval, isLoading: Bool) -> Stage {
        if waited < Tokens.Motion.loadingNamed { return .nothing }
        return isLoading && waited >= Tokens.Motion.loadingLong ? .long : .name
    }

    static let iconSide: CGFloat = 32
    /// The globe's own size, its ring as wide as an icon.
    static let globeSize: CGFloat = 28
    /// The least of the page's place the name goes in: smaller, the icon is alone.
    static let nameRoom = NSSize(width: 140, height: 120)

    private let content = FlippedView()
    private let icon = CALayer()
    private let name = Label(font: Tokens.Font.body())
    private let slow = Label(String(localized: "Taking longer than usual", comment: "Quiet line under a site's name, in the page's place, when the page has shown nothing for 8 seconds and is still loading."),
                             font: Tokens.Font.detail())
    /// The page waited for.
    private(set) weak var tab: Tab?
    private var token: SignalToken?
    private var stage = Stage.nothing
    private var next: DispatchWorkItem?
    private var ground = Tokens.Color.cardBackground
    /// In a picture the ground is there already: one more solid layer would thicken the card's rounded corners.
    private var paintsGround = true
    private var shownIcon: NSImage?
    /// The space and the ground it was last painted for.
    private var painted: (space: SpaceInfo?, ground: NSColor)?
    private var page = NSRect.zero
    private var turn = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        content.wantsLayer = true
        content.alphaValue = 0
        icon.contentsGravity = .resizeAspect
        icon.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        content.layer?.addSublayer(icon)
        for label in [name, slow] {
            label.alignment = .center
            label.setAccessibilityElement(false)
            content.addSubview(label)
        }
        slow.alphaValue = 0
        addSubview(content)
        isHidden = true
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { !isHidden && stage != .nothing && !name.stringValue.isEmpty }
    override func accessibilityChildren() -> [Any]? { [] }
    override func accessibilityValue() -> Any? {
        guard tab?.isLoading == true else { return name.stringValue }
        let loading = String(localized: "Loading \(name.stringValue)", comment: "VoiceOver, on a page's place while the page has nothing to show yet. The placeholder is the site's name, like “google.com”.")
        return stage == .long ? "\(loading). \(slow.stringValue)" : loading
    }

    /// Says what `tab` is waiting for, on `ground`, following it until `leave`.
    func show(_ tab: Tab, on ground: NSColor) {
        turn += 1
        let isNew = tab !== self.tab || token == nil
        if isNew {
            self.tab = tab
            stage = .nothing
            shownIcon = nil
            icon.contents = nil
            icon.removeAllAnimations()
            [content, slow].forEach(clear)
            token = tab.changed.observe { [weak self] change in
                switch change {
                case .favicon, .url, .loading: self?.refresh(fades: true)
                default: break
                }
            }
        }
        self.ground = ground
        layer?.removeAnimation(forKey: "leave")
        isHidden = false
        if isNew || !isPainted(for: tab, on: ground) { paint() }
        refresh(fades: !isNew)
    }

    private func isPainted(for tab: Tab, on ground: NSColor) -> Bool {
        painted?.ground == ground && painted?.space == Library.shared.space(tab.spaceID)
    }

    /// Unseen at once, whatever the last wait left it at or was still fading it to.
    private func clear(_ view: NSView) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            view.animator().alphaValue = 0
        }
        view.layer?.removeAllAnimations()
        view.alphaValue = 0
    }

    /// In a picture of a page's card (a space swipe's): the same words over `page` while `tab` has nothing to show there.
    static func picture(_ tab: Tab?, in page: NSView, _ card: inout LoadingCardView?) {
        guard let tab, tab.comesOnSurface, !tab.showsErrorDocument else { card?.leave(fading: false); return }
        let shown = card ?? LoadingCardView()
        if card == nil { shown.paintsGround = false; page.addSubview(shown); card = shown }
        let ground = ground(of: Library.shared.space(tab.spaceID), isPrivate: tab.isPrivate)
        // A swipe asks on every move; the card follows its page's icon, address and wait by itself.
        if shown.tab === tab, shown.token != nil, !shown.isHidden, shown.page == page.bounds, shown.isPainted(for: tab, on: ground) { return }
        shown.place(page.bounds, page: page.bounds)
        shown.show(tab, on: ground)
    }

    /// The page is there, or something else is: gone at once, or `fading` into the page under it.
    func leave(fading: Bool) {
        guard !isHidden, token != nil else {
            if !fading { end() }
            return
        }
        token = nil
        next?.cancel()
        turn += 1
        guard fading, !Tokens.Motion.reduceMotion, window?.isVisible == true, let layer else { end(); return }
        let turn = turn
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown
        fade.timingFunction = Tokens.Motion.easeOut
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "leave")
        DispatchQueue.main.asyncAfter(deadline: .now() + fade.duration) { [weak self] in
            if self?.turn == turn { self?.end() }
        }
    }

    private func end() {
        turn += 1
        token = nil
        tab = nil
        next?.cancel()
        isHidden = true
        layer?.removeAnimation(forKey: "leave")
    }

    // MARK: What it says

    private func refresh(fades: Bool) {
        guard let tab, token != nil else { return }
        next?.cancel()
        var title = AddressView.name(of: tab.url)
        #if DEBUG
        if let debugName = Self.debugName { title = debugName }
        #endif
        if name.stringValue != title { name.stringValue = title }
        let waited = tab.unshownSince.map { CACurrentMediaTime() - $0 } ?? 0
        let now = title.isEmpty ? .nothing : Self.stage(waited: waited, isLoading: tab.isLoading)
        // A load started over keeps what the card says already.
        let shown = now == .nothing && !title.isEmpty && stage != .nothing ? .name : now
        paintIcon(tab.favicon, fades: fades && stage != .nothing)
        if shown != stage {
            stage = shown
            fade(content, to: shown == .nothing ? 0 : 1, animated: fades)
            fade(slow, to: shown == .long ? 1 : 0, animated: fades)
        }
        arrange()
        // Nothing is on its way into this tab yet: the load beginning is heard above.
        guard !title.isEmpty, tab.unshownSince != nil, let wait = [Tokens.Motion.loadingNamed, Tokens.Motion.loadingLong].first(where: { $0 > waited }) else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh(fades: true) }
        next = work
        // A hair after, so the clock has passed it.
        DispatchQueue.main.asyncAfter(deadline: .now() + wait - waited + 0.005, execute: work)
    }

    #if DEBUG
    /// Whether it's coming back by itself to say more.
    var debugLooksAgain: Bool { next.map { !$0.isCancelled } ?? false }
    #endif

    private func fade(_ view: NSView, to alpha: CGFloat, animated: Bool) {
        guard animated, window?.isVisible == true else { view.alphaValue = alpha; return }
        Tokens.Motion.animate(Tokens.Motion.change) { view.animator().alphaValue = alpha }
    }

    /// The site's icon, or the globe a row without one has. A one-color icon takes the words' ink, as in a row.
    private func paintIcon(_ image: NSImage?, fades: Bool) {
        guard icon.contents == nil || image !== shownIcon else { return }
        let theme = inks
        var drawn = Tokens.Symbol.image("globe", size: Self.globeSize)
        if let image {
            drawn = image.isTemplate || FaviconView.isMonochrome(image) ? FaviconView.inked(image, theme.rowInk, appearance: effectiveAppearance) : image
        } else {
            drawn = FaviconView.tinted(drawn, theme.quietInk, appearance: effectiveAppearance)
        }
        if fades, icon.contents != nil, window?.isVisible == true {
            let swap = CATransition()
            swap.type = .fade
            swap.duration = Tokens.Motion.crossfade
            swap.timingFunction = Tokens.Motion.easeOut
            icon.add(swap, forKey: kCATransition)
        }
        shownIcon = image
        icon.contentsScale = window?.backingScaleFactor ?? 2
        icon.contents = drawn.layerContents(forContentsScale: icon.contentsScale)
    }

    /// The space's inks as they read on this ground; the plain ones on a plain card.
    private var inks: Brand.Theme {
        var theme = Brand.Theme.of(tab.flatMap { Library.shared.space($0.spaceID) })
        if ground === Tokens.Color.cardBackground { theme.surfaceHue = nil }
        return theme.onWash
    }

    private func paint() {
        painted = (tab.flatMap { Library.shared.space($0.spaceID) }, ground)
        let ink = inks.quietInk
        name.textColor = ink
        slow.textColor = ink
        Tokens.Motion.withoutAnimation { layer?.backgroundColor = paintsGround ? cgColor(ground) : nil }
        icon.contents = nil
        paintIcon(tab?.favicon, fades: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    // MARK: Where it is

    /// Over the whole card, what it says in the middle of the page's own `place` on it.
    func place(_ frame: NSRect, page place: NSRect) {
        if self.frame != frame { self.frame = frame }
        page = place
        arrange()
    }

    /// The icon and the name in the middle as one; the words of a long wait hang under them, so they move nothing.
    private func arrange() {
        let named = page.width >= Self.nameRoom.width && page.height >= Self.nameRoom.height
        name.isHidden = !named
        slow.isHidden = !named
        let side = Self.iconSide, gap = Tokens.Space.x3
        let line = ceil(name.intrinsicContentSize.height), small = ceil(slow.intrinsicContentSize.height)
        let block = named ? side + gap + line : side
        let width = page.width, height = side + gap + line + Tokens.Space.x1 + small
        // This view counts up from its bottom, as the card's clip does; what's in `content` counts down.
        let top = round(page.midY + block / 2)
        content.frame = NSRect(x: page.minX, y: top - height, width: width, height: height)
        Tokens.Motion.withoutAnimation { icon.frame = CGRect(x: round((width - side) / 2), y: 0, width: side, height: side) }
        let room = max(0, width - 2 * Tokens.Space.x6)
        name.lineBreakMode = AddressView.lineBreak(forName: name.stringValue)
        name.frame = NSRect(x: (width - room) / 2, y: side + gap, width: room, height: line)
        slow.frame = NSRect(x: (width - room) / 2, y: side + gap + line + Tokens.Space.x1, width: room, height: small)
    }

    #if DEBUG
    /// A site's name for pictures, whose pages come from a server on this Mac.
    static var debugName: String?
    var debugStage: Stage { stage }
    var debugWords: (name: String, slow: String?) { (name.isHidden ? "" : name.stringValue, stage == .long && !slow.isHidden ? slow.stringValue : nil) }
    /// The icon's and the name's frames in this view.
    var debugIconFrame: NSRect { content.convert(icon.frame, to: self) }
    var debugNameFrame: NSRect { name.convert(name.bounds, to: self) }
    /// How far the icon and name, and the words of a long wait, are faded in, and whether either is on its way.
    struct Alphas: Equatable { var content, slow: CGFloat }
    var debugAlphas: Alphas { Alphas(content: content.alphaValue, slow: slow.alphaValue) }
    var debugIsFading: Bool { [content, slow].contains { $0.layer?.animationKeys()?.isEmpty == false } }
    var debugIcon: CALayer { icon }
    var debugInk: NSColor? { name.textColor }
    var debugGround: CGColor? { layer?.backgroundColor }
    var debugIsLeaving: Bool { !isHidden && token == nil }
    #endif
}
