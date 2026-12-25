import AppKit

// The design language's shared parts. Values come from `Tokens`; these put them together the one way everything
// in Zigzag draws them:
// - a row: the hover fill under the pointer, a step darker pressed, and the soft card when it's the chosen one;
// - a section label: small, gray, never bold, with room above it instead of a line;
// - a glass tile: a see-through fill with a faint light edge, the card when chosen;
// - a pill button and a pill field;
// - a floating panel (`FloatingPanelView`): opaque, leaning toward the space, one small shadow.

// MARK: - Rows

extension InteractiveView {
    /// The one look for a row in a list: nothing at rest, the hover fill under the pointer, the pressed fill while
    /// held, and the soft card (`Tokens.Color.selectedFill`, a hairline edge, a faint shadow) when chosen.
    /// Hover is instant; a change of selection eases out in `Tokens.Motion.selection`.
    func applyRowStyle(animated: Bool) {
        let fill: NSColor? = isSelected ? (isHovered ? Tokens.Color.selectedHoverFill : Tokens.Color.selectedFill)
            : isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.hoverFill : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: animated && !isHovered, duration: Tokens.Motion.selection)
        setLifted(isSelected)
    }
}

/// A row: a symbol or an image, a title, and optional quiet text at the trailing end. The chosen one is the soft
/// card. `Tokens.Metric.rowHeight` tall in the sidebar's scale; any height works.
class CardRow: InteractiveView {
    let iconView = NSImageView()
    let title: Label
    /// Quiet text at the trailing end: a count, a shortcut, a domain.
    let detail = Label("", font: Tokens.Font.body(), color: Tokens.Color.textTertiary)

    /// A symbol, tinted like the rest of the app's icons.
    var symbol: String? = nil {
        didSet { iconView.image = symbol.map { Tokens.Symbol.image($0, size: Tokens.Symbol.row) }; needsLayout = true }
    }
    /// A picture (a favicon) in place of a symbol.
    var image: NSImage? {
        didSet { iconView.image = image; needsLayout = true }
    }

    init(title: String, symbol: String? = nil, detail: String = "", font: NSFont = Tokens.Font.row()) {
        self.title = Label(title, font: font, color: Tokens.Color.textPrimary)
        super.init(frame: .zero)
        pressScales = true
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        iconView.imageScaling = .scaleProportionallyDown
        iconView.contentTintColor = Tokens.Color.icon
        self.detail.stringValue = detail
        self.detail.alignment = .right
        [iconView, self.title, self.detail].forEach { addSubview($0) }
        // Set here directly: an observer doesn't run for a property set in its own class's init.
        self.symbol = symbol
        iconView.image = symbol.map { Tokens.Symbol.image($0, size: Tokens.Symbol.row) }
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// From the row's edge to its icon, and from the icon to the title: the sidebar's rows use the same.
    static let inset: CGFloat = Tokens.Space.x2 + 2

    /// For rows with larger icons (download file icons): centers the icon in this column and aligns titles down the
    /// list.
    var iconColumn: (x: CGFloat, width: CGFloat)? { didSet { needsLayout = true } }

    /// The narrowest the row can be with `text` as its whole title, no detail.
    func fittingWidth(title text: String) -> CGFloat {
        let ink = ceil((text as NSString).size(withAttributes: [.font: title.font ?? Tokens.Font.row()]).width)
        var x = Self.inset - Label.inset
        if iconView.image != nil {
            x = (iconColumn.map { $0.x + $0.width } ?? Self.inset + Tokens.Metric.favicon) + Self.inset - Label.inset
        }
        return ceil(x + ink + Label.inset * 2 + Self.inset)
    }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon
        var x = Self.inset - Label.inset
        if iconView.image != nil {
            if let column = iconColumn {
                iconView.frame = NSRect(x: column.x + (column.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
                x = column.x + column.width + Self.inset - Label.inset
            } else {
                iconView.frame = NSRect(x: Self.inset, y: (bounds.height - side) / 2, width: side, height: side)
                x = iconView.frame.maxX + Self.inset - Label.inset
            }
        }
        let detailWidth = detail.stringValue.isEmpty ? 0 : detail.inkWidth + Label.inset * 2
        detail.frame = NSRect(x: bounds.width - Self.inset + Label.inset - detailWidth, y: detail.centeredY(in: bounds.height),
                              width: detailWidth, height: detail.lineHeight)
        let end = detailWidth > 0 ? detail.frame.minX - Tokens.Space.x2 : bounds.width - Self.inset
        title.frame = NSRect(x: x, y: title.centeredY(in: bounds.height), width: max(0, end - x), height: title.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        applyRowStyle(animated: animated)
        alphaValue = isEnabled ? 1 : Tokens.Opacity.disabled
    }
}

// MARK: - Section labels

extension Label {
    /// A section's label ("Pinned", "Tabs", a group in a panel): small, gray, never bold. Give it generous room
    /// above, `Tokens.Metric.sectionLabelHeight` with the label low in it, in place of a divider.
    static func section(_ text: String) -> Label {
        let label = Label(text, font: Tokens.Font.label(), color: Tokens.Color.textTertiary)
        label.setAccessibilityRole(.staticText)
        return label
    }
}

// MARK: - Glass tiles

/// A tile of soft glass: a see-through fill with a faint light edge and round corners (the favorites). Under the
/// pointer the glass brightens; the chosen one is the soft card. Put content in it as subviews.
class GlassTile: InteractiveView {
    /// A fine darker edge in place of the light one: the favorite's page is open in the background.
    var showsOpenEdge = false { didSet { if oldValue != showsOpenEdge { stateDidChange(animated: false) } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = Tokens.Radius.tile
        layer?.cornerCurve = .continuous
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func stateDidChange(animated: Bool) {
        let fill = isSelected ? (isHovered ? Tokens.Color.selectedHoverFill : Tokens.Color.selectedFill)
            : isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.glassHover : Tokens.Color.glassFill
        layer?.set(backgroundColor: cgColor(fill), animated: animated && !isHovered, duration: Tokens.Motion.selection)
        setLifted(isSelected)
        guard !isSelected else { return }
        layer?.borderWidth = Tokens.Metric.hairline
        layer?.borderColor = cgColor(showsOpenEdge ? Tokens.Color.openEdge : Tokens.Color.glassEdge)
    }
}

// MARK: - Press

extension NSView {
    /// The tactile press, shared by every button and row (`InteractiveView.pressScales`): down to
    /// `Motion.pressScale` around its middle as it's pressed, eased out at once, and eased back over `Motion.pressSettle`
    /// when let go, from wherever it is, so quick taps never queue or jump. Nothing waits on it. Not with Reduce Motion,
    /// and not for a press from the keyboard, where the darker fill says it.
    func showPress(_ pressed: Bool) {
        guard let layer else { return }
        let still = Tokens.Motion.reduceMotion || (pressed && Tokens.Motion.isFromKey)
        let target = pressed && !still ? Tokens.Motion.scale(Tokens.Motion.pressScale, of: layer) : CATransform3DIdentity
        let shown = layer.presentation()?.transform ?? layer.transform
        Tokens.Motion.withoutAnimation { layer.transform = target }
        guard !still, !CATransform3DEqualToTransform(shown, target) else { layer.removeAnimation(forKey: "press"); return }
        let animation: CABasicAnimation
        if pressed {
            animation = CABasicAnimation(keyPath: "transform")
            animation.duration = Tokens.Motion.pressIn
            animation.timingFunction = Tokens.Motion.easeOut
        } else {
            animation = Tokens.Motion.easeAnimation(keyPath: "transform", duration: Tokens.Motion.pressSettle)
        }
        animation.fromValue = NSValue(caTransform3D: shown)
        animation.toValue = NSValue(caTransform3D: target)
        layer.add(animation, forKey: "press")
    }
}

extension NSView {
    /// The sink, for things that read as objects (a space key, a pill button, a favorite): down `Motion.pressSink`
    /// as it's pressed, eased out at once, and back over `Motion.pressSettle` when let go, eased out, from wherever it
    /// is. The darker pressed fill goes with it. From the keyboard it doesn't move; with Reduce Motion, never.
    func showSink(_ pressed: Bool) {
        guard let layer else { return }
        let still = Tokens.Motion.reduceMotion || Tokens.Motion.isFromKey
        // The move is in the superview's layer, so "down" follows which way that one runs.
        let flipped = superview?.isFlipped ?? isFlipped
        let down = CATransform3DMakeTranslation(0, flipped ? Tokens.Motion.pressSink : -Tokens.Motion.pressSink, 0)
        let target = pressed && !still ? down : CATransform3DIdentity
        let shown = layer.presentation()?.transform ?? layer.transform
        Tokens.Motion.withoutAnimation { layer.transform = target }
        guard !still, !CATransform3DEqualToTransform(shown, target) else { layer.removeAnimation(forKey: "press"); return }
        let animation = CABasicAnimation(keyPath: "transform")
        animation.fromValue = NSValue(caTransform3D: shown)
        animation.toValue = NSValue(caTransform3D: target)
        animation.duration = pressed ? Tokens.Motion.pressIn : Tokens.Motion.pressSettle
        animation.timingFunction = Tokens.Motion.easeOut
        layer.add(animation, forKey: "press")
    }
}

// MARK: - Button looks

/// The looks a button takes, the same everywhere (`PillButton`, `TextButton.form`, `DropdownButton`):
/// - `.secondary`: white with a hairline edge and a faint shadow (a lighter step of the surface in dark mode);
/// - `.primary`: the one thing to do on a surface, a dark filled pill (light in dark mode), whatever the space;
/// - `.quiet`: no fill until the pointer is over it.
/// Hover is instant and a hair grayer; pressed is a step darker, at once, never a scale or a bounce.
enum ButtonLook { case secondary, primary, quiet }

extension InteractiveView {
    /// Paints the look for the control's state and returns the color its text and symbol take. `tint` replaces the
    /// primary's dark fill (a light button on the brand's blue, a destructive red), with `ink` on it.
    @discardableResult
    func applyButtonLook(_ look: ButtonLook, tint: NSColor? = nil, ink: NSColor? = nil) -> NSColor {
        // A disabled primary takes the disabled secondary look, as a Mac's default button goes gray, in both appearances.
        let look = look == .primary && !isEnabled ? .secondary : look
        // Disabled: no hover look.
        let hovered = isEnabled && isHovered
        let pressed = isEnabled && isPressed
        let fill: NSColor?
        var text = Tokens.Color.textPrimary
        switch look {
        case .secondary:
            fill = pressed ? Tokens.Color.controlPressed : hovered || isSelected ? Tokens.Color.controlHover : Tokens.Color.controlFill
        case .primary:
            if let tint {
                // Lighter or deeper steps of the color as this view shows it, not as the app's appearance would; hovered about `washContrast.hover` off it.
                let base = resolved(tint)
                fill = pressed ? (base.shadow(withLevel: 0.15) ?? base) : hovered ? (base.highlight(withLevel: 0.2) ?? base) : base
                text = ink ?? .white
            } else {
                fill = pressed ? Tokens.Color.primaryPressed : hovered ? Tokens.Color.primaryHover : Tokens.Color.primaryFill
                text = ink ?? Tokens.Color.onPrimary
            }
        case .quiet:
            // Disabled: no hover fill.
            fill = !isEnabled ? nil : isPressed ? Tokens.Color.pressedFill : isHovered || isSelected ? Tokens.Color.hoverFill : nil
            text = !isEnabled ? Tokens.Color.textDisabled : isHovered || isSelected ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
        }
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false)
        let edged = look == .secondary
        Tokens.Motion.withoutAnimation {
            layer?.borderWidth = edged ? Tokens.Metric.hairline : 0
            layer?.borderColor = cgColor(Tokens.Color.controlEdge)
            layer?.shadowOpacity = edged && isEnabled ? 1 : 0
            layer?.shadowColor = cgColor(Tokens.Color.controlShadow)
            layer?.shadowRadius = Tokens.Shadow.controlRadius
            layer?.shadowOffset = CGSize(width: 0, height: isFlipped ? Tokens.Shadow.controlDrop : -Tokens.Shadow.controlDrop)
        }
        // Text can't fade further and stay readable, so quiet buttons use the disabled ink instead.
        alphaValue = isEnabled || look == .quiet ? 1 : Tokens.Opacity.disabled
        return text
    }

    /// The faint shadow's shape, set once the control has its size so it isn't worked out from its contents.
    func updateButtonShadowPath() {
        let radius = layer?.cornerRadius ?? 0
        // A capsule's ends are half circles: a continuous curve there pulls the edge off the shadow's round ends.
        layer?.cornerCurve = radius >= min(bounds.width, bounds.height) / 2 - 0.5 ? .circular : .continuous
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}

// MARK: - Pill buttons

/// A capsule button: a symbol, a title, or both. `.plain` is the secondary look (white, a hairline, a faint shadow),
/// `.quiet` shows a fill only under the pointer, `.prominent` is the primary, a dark filled pill (one per surface,
/// for the thing to do).
final class PillButton: InteractiveView {
    enum Style { case plain, quiet, prominent }
    let style: Style
    private let label: Label
    private let iconView = NSImageView()
    /// What it says, which can change (a toast's action, "Try Again"): the row around it lays out again.
    private var written = ""
    var title: String {
        get { written }
        set {
            written = newValue
            label.stringValue = newValue
            label.isHidden = newValue.isEmpty
            setAccessibilityLabel(newValue.isEmpty ? accessibilityLabel() : newValue)
            invalidateIntrinsicContentSize(); needsLayout = true; superview?.needsLayout = true
        }
    }
    /// A picture beside the title, or alone: the saved toast's chevron has no title. Changing it lays the row out
    /// again, as the title does.
    var symbol: String? {
        didSet {
            iconView.image = symbol.map { Tokens.Symbol.image($0, size: Tokens.TypeSize.body) }
            iconView.isHidden = symbol == nil
            invalidateIntrinsicContentSize(); needsLayout = true; superview?.needsLayout = true
        }
    }
    /// A picture in its own colors in place of a symbol: an app's icon (Open in Pages).
    var image: NSImage? {
        didSet {
            iconView.image = image ?? symbol.map { Tokens.Symbol.image($0, size: Tokens.TypeSize.body) }
            iconView.imageScaling = image == nil ? .scaleNone : .scaleProportionallyUpOrDown
            iconView.isHidden = iconView.image == nil
            invalidateIntrinsicContentSize(); needsLayout = true; superview?.needsLayout = true
        }
    }
    /// A fill for `.prominent` in place of the dark one (a red for what can't be undone); nil is the primary's.
    var tint: NSColor? { didSet { stateDidChange(animated: false) } }
    /// For an action that can't be undone (Delete): `.prominent` turns red, the others take red ink.
    var isDestructive = false { didSet { stateDidChange(animated: false) } }
    /// Set both to draw the button in other colors: a light pill on the brand's blue frame (the welcome). `customInk`
    /// alone colors a `.quiet` button's words (Back on the welcome's blue).
    var customFill: NSColor? { didSet { stateDidChange(animated: false) } }
    var customInk: NSColor? { didSet { stateDidChange(animated: false) } }
    /// A hairline in this color around it, kept through hover and press (the welcome's unpicked answer).
    var customEdge: NSColor? { didSet { stateDidChange(animated: false) } }

    init(title: String = "", symbol: String? = nil, style: Style = .plain) {
        self.style = style
        self.symbol = symbol
        written = title
        label = Label(title, font: Tokens.Font.control(), color: Tokens.Color.textPrimary)
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: Tokens.Page.controlHeight))
        pressSinks = true
        layer?.cornerCurve = .continuous
        iconView.image = symbol.map { Tokens.Symbol.image($0, size: Tokens.TypeSize.body) }
        iconView.imageScaling = .scaleNone
        iconView.isHidden = symbol == nil
        label.isHidden = title.isEmpty
        [iconView, label].forEach { addSubview($0) }
        setAccessibilityRole(.button)
        setAccessibilityLabel(title.isEmpty ? symbol : title)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var hasIcon: Bool { !iconView.isHidden }
    private var hasTitle: Bool { !label.isHidden }

    /// Says what just happened in place of the title for a moment ("Cleared"), then goes back.
    /// Keeps its look while it says it: clicks in the meantime do nothing, rather than the button graying out.
    func flash(_ text: String, for seconds: TimeInterval = 1.6) {
        // Said again before it went back: only the words and the time are new.
        if beforeFlash == nil { beforeFlash = (title, onClick) }
        title = text
        onClick = { _ in }
        flashEnd.cancel()
        flashEnd.schedule(after: seconds) { [weak self] in
            guard let self, let before = beforeFlash else { return }
            beforeFlash = nil
            title = before.title
            onClick = before.onClick
        }
    }
    private var beforeFlash: (title: String, onClick: ((NSEvent) -> Void)?)?
    private let flashEnd = Coalescer()

    /// The title's font.
    var font: NSFont? {
        get { label.font }
        set { label.font = newValue; invalidateIntrinsicContentSize(); needsLayout = true }
    }

    /// Room on each side of the title: a touch more for the outlined and filled looks, which read as objects.
    private var sidePad: CGFloat { padding ?? (style == .quiet ? Tokens.Space.x3 : Tokens.Space.x4 - 2) }
    /// Room each side of the title in place of the style's own (the guide's Skip).
    var padding: CGFloat? { didSet { invalidateIntrinsicContentSize(); needsLayout = true } }

    /// From the edge to the title at fitting width, so a quiet button's words can line up with text above it.
    var textInset: CGFloat { sidePad }

    #if DEBUG
    /// The color its words are drawn in now.
    var debugInk: NSColor? { label.textColor }
    #endif

    var fittingWidth: CGFloat {
        guard hasTitle else { return Tokens.Page.controlHeight }
        return ceil(sidePad * 2 + label.inkWidth + (hasIcon ? Tokens.Space.x4 + Tokens.Space.x1 + 2 : 0))
    }

    override var intrinsicContentSize: NSSize { NSSize(width: fittingWidth, height: Tokens.Page.controlHeight) }

    // Sized by hand (a toast's action): the ends and shadow follow at once, not at the next layout.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layer?.cornerRadius = Tokens.Metric.buttonRadius(height: bounds.height)
        updateButtonShadowPath()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = Tokens.Metric.buttonRadius(height: bounds.height)
        updateButtonShadowPath()
        let side = Tokens.Space.x4
        guard hasTitle else {
            iconView.frame = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
            return
        }
        let total = label.inkWidth + (hasIcon ? side + Tokens.Space.x1 + 2 : 0)
        var x = round((bounds.width - total) / 2)
        if hasIcon {
            iconView.frame = NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side)
            x = iconView.frame.maxX + Tokens.Space.x1 + 2
        }
        label.frame = NSRect(x: x - Label.inset, y: label.centeredY(in: bounds.height), width: label.inkWidth + Label.inset * 2, height: label.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        let ink: NSColor
        switch style {
        case _ where customFill != nil:
            ink = applyButtonLook(.primary, tint: customFill, ink: customInk ?? Tokens.Color.textPrimary)
        case .prominent:
            ink = isDestructive ? applyButtonLook(.primary, tint: Tokens.Color.destructive, ink: .white)
                // The space's own accent, as a switch that's on: one color for "this is the thing to do".
                : applyButtonLook(.primary, tint: tint ?? Brand.Theme.for(self).accent, ink: tint.map(Brand.ink(on:)) ?? Brand.Theme.for(self).onAccent)
        case .plain: ink = applyButtonLook(.secondary)
        case .quiet: ink = applyButtonLook(.quiet)
        }
        let tinted = style == .prominent || customFill != nil
        label.textColor = isDestructive && !tinted && isEnabled ? Tokens.Color.destructive : ink
        if !tinted, let customInk { label.textColor = isEnabled ? customInk : TextButton.disabledInk(customInk) }
        if let customEdge {
            Tokens.Motion.withoutAnimation {
                layer?.borderWidth = 1
                layer?.borderColor = cgColor(customEdge)
            }
        }
        iconView.contentTintColor = tinted ? ink : !isEnabled && style == .quiet ? Tokens.Color.textDisabled
            : isHovered || isSelected || style == .plain ? Tokens.Color.textPrimary : Tokens.Color.icon
    }
}

// MARK: - Split pill buttons

/// A filled pill in two parts, as a Mac split button: the main part does the choice it shows in one click, and the
/// narrow chevron after a hairline opens the drawn menu of every choice, the shown one checked, where one click
/// chooses. `PillButton.prominent`'s look, each part lighting on its own. Its frame reaches past the pill to
/// `TouchGestures.target` tall, for a finger only; place it with `pillFrame`.
final class SplitPillButton: NSView {
    /// One part of the pill: paints itself through its owner.
    final class Segment: InteractiveView {
        fileprivate var paint: (() -> Void)?
        fileprivate var showMenu: (() -> Bool)?

        override func stateDidChange(animated: Bool) { paint?() }
        override var offersMenu: Bool { showMenu != nil }
        override func accessibilityPerformShowMenu() -> Bool { showMenu?() ?? false }

        override func keyDown(with event: NSEvent) {
            // Up or Down opens the chevron's menu, as a pop-up button does.
            if hasKeyboardFocus, showMenu != nil, [125, 126].contains(event.keyCode) { _ = showMenu?(); return }
            super.keyDown(with: event)
        }
    }

    let main = Segment()
    let more = Segment()
    /// The two parts, at the pill's size; the menu hangs from it.
    private let pill = NSView()
    private let label = Label("", font: Tokens.Font.control(), color: Tokens.Color.textPrimary)
    private let chevron = NSImageView()
    private let divider = ColorView(color: .clear)

    var choices: [String] = [] { didSet { refresh() } }
    /// The choice the main part shows and does.
    var selectedIndex = 0 { didSet { refresh() } }
    /// The fill in place of the space's accent.
    var tint: NSColor? { didSet { paint() } }
    /// The menu follows the button's appearance, not the window's (a card in the page's look).
    var menuTakesOwnLook = false
    /// Whether a click counts now; a click while it's false does nothing (a question's first half second).
    var accepts: () -> Bool = { true }
    /// A choice was made, from the main part or the menu: its index.
    var onChoose: ((Int) -> Void)?

    static let chevronWidth: CGFloat = Tokens.Space.x7Height
    private static let sidePad: CGFloat = Tokens.Space.x4 - 2

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        pill.wantsLayer = true
        addSubview(pill)
        for segment in [main, more] {
            // Each part's outer end is half a circle: a continuous curve there leaves flat sides.
            segment.layer?.cornerCurve = .circular
            segment.paint = { [weak self] in self?.paint() }
            segment.pressChanged = { [weak self] _ in self?.showPressed() }
            pill.addSubview(segment)
        }
        main.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        more.layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        main.addSubview(label)
        chevron.image = Tokens.Symbol.image("chevron.down", size: Tokens.Symbol.inline)
        chevron.imageScaling = .scaleNone
        more.addSubview(chevron)
        pill.addSubview(divider)
        main.onClick = { [weak self] _ in self?.chooseShown() }
        more.clicksOnMouseDown = true
        more.onClick = { [weak self] _ in self?.openMenu() }
        more.showMenu = { [weak self] in self?.openMenu() ?? false }
        main.setAccessibilityRole(.button)
        more.setAccessibilityRole(.popUpButton)
        more.setAccessibilityLabel(String(localized: "More Choices", comment: "VoiceOver name of the chevron beside a filled answer, like where a pop-up opens: opens a menu of the other choices."))
        paint()
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    private var current: String { choices.indices.contains(selectedIndex) ? choices[selectedIndex] : "" }

    private func refresh() {
        label.stringValue = current
        main.setAccessibilityLabel(current)
        invalidateIntrinsicContentSize()
        needsLayout = true
        superview?.needsLayout = true
    }

    /// The main part fits the shown choice, as a pill button its title.
    var fittingWidth: CGFloat { ceil(Self.sidePad * 2 + label.inkWidth) + Self.chevronWidth }

    override var intrinsicContentSize: NSSize { NSSize(width: fittingWidth, height: Tokens.Page.controlHeight) }

    /// Where the pill goes, in the superview; the frame grows around it to a finger's reach.
    var pillFrame: NSRect {
        get { convert(pill.frame, to: superview) }
        set {
            let chevron = NSRect(x: newValue.maxX - Self.chevronWidth, y: newValue.minY, width: Self.chevronWidth, height: newValue.height)
            let reach = TouchGestures.box(around: newValue, minimum: 0, minimumHeight: TouchGestures.target)
                .union(TouchGestures.box(around: chevron))
            frame = reach
            pill.frame = NSRect(x: newValue.minX - reach.minX, y: newValue.minY - reach.minY, width: newValue.width, height: newValue.height)
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        let h = pill.bounds.height, w = pill.bounds.width
        let split = max(0, w - Self.chevronWidth)
        main.frame = NSRect(x: 0, y: 0, width: split, height: h)
        more.frame = NSRect(x: split, y: 0, width: w - split, height: h)
        for segment in [main, more] { segment.layer?.cornerRadius = Tokens.Metric.buttonRadius(height: h) }
        let inset = Tokens.Space.x2
        divider.frame = NSRect(x: split - Tokens.Metric.hairline / 2, y: inset, width: Tokens.Metric.hairline, height: max(0, h - inset * 2))
        label.frame = NSRect(x: round((split - label.inkWidth) / 2) - Label.inset, y: label.centeredY(in: h),
                             width: label.inkWidth + Label.inset * 2, height: label.lineHeight)
        let side = Tokens.Space.x4
        chevron.frame = NSRect(x: round((more.bounds.width - side) / 2), y: round((h - side) / 2), width: side, height: side)
        // A finger lifting anywhere in its reach still counts.
        let top = pill.frame.minY, bottom = bounds.height - pill.frame.maxY
        main.pressOutset = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        more.pressOutset = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: bounds.width - pill.frame.maxX)
    }

    /// The pill takes the pointer; the reach around it only a finger.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local), !isHidden else { return nil }
        let inPill = pill.frame.contains(local)
        if !inPill {
            guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type),
                  TouchDoubleTap.isFromFinger(event.timestamp, landedAt: TouchPress.landedAt) else { return nil }
        }
        return segment(at: local)
    }

    /// The part a point in its own coordinates falls to: on the pill, the side of the hairline it's on; around it,
    /// the chevron within a finger's box of it, else the main part.
    func segment(at point: NSPoint) -> Segment {
        let chevron = more.convert(more.bounds, to: self)
        if pill.frame.contains(point) { return point.x >= chevron.minX ? more : main }
        return TouchGestures.box(around: chevron).contains(point) ? more : main
    }

    /// The main part's choice, as a click on it or Return.
    func chooseShown() {
        guard accepts(), choices.indices.contains(selectedIndex) else { return }
        onChoose?(selectedIndex)
    }

    /// Opens the menu of every choice under the pill.
    @discardableResult
    func openMenu() -> Bool {
        guard accepts(), !choices.isEmpty, MenuPanel.current?.anchor !== pill else { return false }
        let items: [MenuPanel.Entry] = choices.enumerated().map { index, title in
            .item(MenuPanel.Item(title: title, isChecked: index == selectedIndex) { [weak self] in
                guard let self, self.accepts() else { return }
                self.onChoose?(index)
            })
        }
        MenuPanel.show(items, from: pill, placement: .below, minWidth: pill.bounds.width,
                       appearance: menuTakesOwnLook ? effectiveAppearance : nil)
        return true
    }

    private func showPressed() { pill.showSink(main.isPressed || more.isPressed) }

    private func paint() {
        let theme = Brand.Theme.for(self)
        let fill = tint ?? theme.accent
        let ink = tint.map(Brand.ink(on:)) ?? theme.onAccent
        main.applyButtonLook(.primary, tint: fill, ink: ink)
        more.applyButtonLook(.primary, tint: fill, ink: ink)
        label.textColor = ink
        chevron.contentTintColor = ink
        divider.color = ink.withAlphaComponent(0.35)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }
}

// MARK: - Keycaps

/// A key, drawn small: Return on a chosen result, Tab beside "Search YouTube", a shortcut in a hint. A word or a
/// symbol on a faint fill with a hairline edge, `Tokens.Metric.keyCapHeight` tall. Never takes clicks.
final class KeyCap: NSView {
    private let label = Label("", font: Tokens.Font.small(.medium), color: Tokens.Color.textSecondary)
    private let iconView = NSImageView()

    /// `key` is a word ("Tab", "esc"); `symbol` an SF Symbol ("return", "command") in its place.
    init(_ key: String = "", symbol: String? = nil) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Radius.small
        layer?.cornerCurve = .continuous
        layer?.borderWidth = Tokens.Metric.hairline
        // Globe key as the globe symbol, as the menu bar draws it, not an emoji; Hyper (⌃⌥⇧⌘) as a sparkle.
        let symbol = symbol ?? (key == Shortcuts.globe ? "globe" : key == Shortcuts.hyper ? "sparkle" : nil)
        label.stringValue = key
        label.alignment = .center
        iconView.image = symbol.map { Tokens.Symbol.image($0, size: Tokens.Symbol.inline) }
        iconView.imageScaling = .scaleNone
        iconView.contentTintColor = Tokens.Color.textSecondary
        label.isHidden = symbol != nil
        iconView.isHidden = symbol == nil
        [label, iconView].forEach { addSubview($0) }
        setAccessibilityElement(false)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var width: CGFloat { iconView.isHidden ? max(Tokens.Metric.keyCapHeight + 4, label.inkWidth + Tokens.Space.x2 + 2) : Tokens.Metric.keyCapHeight + 4 }
    override var intrinsicContentSize: NSSize { NSSize(width: width, height: Tokens.Metric.keyCapHeight) }

    override func layout() {
        super.layout()
        label.frame = NSRect(x: 0, y: label.centeredY(in: bounds.height), width: bounds.width, height: label.lineHeight)
        iconView.frame = bounds
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    private func refresh() {
        Tokens.Motion.withoutAnimation {
            layer?.backgroundColor = cgColor(Tokens.Color.keyCapFill)
            layer?.borderColor = cgColor(Tokens.Color.keyCapEdge)
        }
    }
}

// MARK: - Line drawings

/// Zigzag's own glyphs where a stock symbol says too little: thin precise lines, one stroke (`stroke`), round caps and
/// joins, on a 16pt square with the same 1.5pt margin, so they sit together like one set of drawings. Templates, so
/// they take whatever ink they're given.
enum LineGlyph {
    static let stroke: CGFloat = 1.1
    static let side: CGFloat = 16

    private static func draw(_ body: @escaping (NSBezierPath) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            NSColor.black.setStroke()
            let path = NSBezierPath()
            path.lineWidth = stroke
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            body(path)
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Something new: a plus, shorter and lighter than type's, its arms the same length.
    static let plus = draw { path in
        path.move(to: NSPoint(x: 8, y: 3.5)); path.line(to: NSPoint(x: 8, y: 12.5))
        path.move(to: NSPoint(x: 3.5, y: 8)); path.line(to: NSPoint(x: 12.5, y: 8))
    }
}

// MARK: - Panel material

/// A panel's blur: only something to see through, never something to click.
final class PanelFrost: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Frost for a brand moment's glass (`GlassSurface`): Liquid Glass on macOS 26, a frosted popover material before it.
/// `FloatingPanelView.isGlass` puts one behind a panel's content; this makes one for a surface of your own.
enum PanelMaterial {
    /// A real blur on every macOS, with the panel's wash drawn over it. Liquid Glass draws above its sibling views,
    /// so the wash never landed on it and a busy page read straight through text panels like the address bar.
    static func make(radius: CGFloat) -> NSView {
        let frost = PanelFrost()
        frost.material = .popover
        frost.blendingMode = .withinWindow
        frost.state = .followsWindowActiveState
        frost.wantsLayer = true
        frost.layer?.cornerRadius = radius
        frost.layer?.cornerCurve = .continuous
        frost.layer?.masksToBounds = true
        // The effect view can redo its own layer, so the layer's corners alone don't reliably hold its blur: the
        // mask is what it keeps to.
        frost.maskImage = mask(radius: radius)
        return frost
    }

    static func setRadius(_ radius: CGFloat, of view: NSView) {
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView { glass.cornerRadius = radius; return }
        guard view.layer?.cornerRadius != radius else { return }
        view.layer?.cornerRadius = radius
        (view as? NSVisualEffectView)?.maskImage = mask(radius: radius)
    }

    /// A rounded rectangle that stretches to any size, its corners kept at `radius`.
    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

// MARK: - Dialogs

/// The top of every dialog (`Tokens.Dialog`): a picture (a site's or an app's icon, or a symbol on a soft circle),
/// the question in the heading's weight, and a quiet line under it (the site, the version).
final class DialogHeader: NSView {
    private let picture = NSImageView()
    /// The part of the picture that fills its place, as shares of its side: all of it, or an app icon's art.
    private var pictureInk = DialogHeader.wholePicture
    private static let wholePicture = NSRect(x: 0, y: 0, width: 1, height: 1)
    private let circle = ColorView(color: .clear)
    let title: NSTextField
    let subtitle = Label("", font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    /// Room kept at the trailing end for a close button in the panel's corner.
    var trailingRoom: CGFloat = 0 { didSet { needsLayout = true } }
    /// A sentence under the title wraps to as many lines as it needs; a site or version stays on one line.
    var wrapsSubtitle = false {
        didSet {
            subtitle.usesSingleLineMode = !wrapsSubtitle
            subtitle.maximumNumberOfLines = wrapsSubtitle ? 0 : 1
            subtitle.lineBreakMode = wrapsSubtitle ? .byWordWrapping : .byTruncatingMiddle
            subtitle.cell?.wraps = wrapsSubtitle
            subtitle.cell?.truncatesLastVisibleLine = !wrapsSubtitle
            needsLayout = true
        }
    }

    init(title text: String, subtitle detail: String = "") {
        title = NSTextField(wrappingLabelWithString: text)
        title.font = Tokens.Font.heading()
        title.textColor = Tokens.Color.textPrimary
        title.isSelectable = false
        title.maximumNumberOfLines = 3
        super.init(frame: .zero)
        subtitle.stringValue = detail
        subtitle.lineBreakMode = .byTruncatingMiddle
        circle.wantsLayer = true
        circle.layer?.cornerRadius = Tokens.Dialog.iconSide / 2
        circle.isHidden = true
        picture.isHidden = true
        [circle, picture, title, subtitle].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    /// A picture of its own: a favicon, an app's or an extension's icon.
    func setImage(_ image: NSImage?) {
        picture.image = image
        pictureInk = Self.wholePicture
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.contentTintColor = nil
        picture.isHidden = image == nil
        circle.isHidden = true
        syncButton()
        needsLayout = true
    }

    /// An app's icon, drawn larger by its own clear margin so its art fills the picture's place.
    func setAppIcon(_ image: NSImage) {
        setImage(image)
        pictureInk = ConfirmSheet.inkShare(of: image)
    }

    /// The picture as a button, as the space editor's icon is: a hover wash on its circle, `toolTip`, and `action`.
    private(set) var pictureButton: IconButton?

    func makePictureClickable(toolTip: String, _ action: @escaping () -> Void) {
        let side = Tokens.Dialog.iconSide
        let button = IconButton(symbol: "circle", size: side, symbolSize: Tokens.TypeSize.heading, toolTip: toolTip)
        button.radius = side / 2
        button.imageSide = Tokens.Metric.favicon + Tokens.Space.x1
        button.onClick = { _ in action() }
        addSubview(button)
        pictureButton = button
        syncButton()
    }

    /// A clickable picture is drawn by its button, on the soft circle: a template tinted as a symbol, else in its own colors.
    private func syncButton() {
        guard let button = pictureButton else { return }
        let image = picture.image
        picture.isHidden = true
        button.isHidden = image == nil
        let tint = picture.contentTintColor ?? Tokens.Color.icon
        if let image, image.isTemplate || picture.contentTintColor != nil {
            button.image = nil
            button.glyph = image
            button.tint = tint
        } else {
            button.glyph = nil
            button.image = image
        }
        circle.color = tint.withAlphaComponent(Tokens.Color.selectionAlpha)
        circle.isHidden = image == nil
    }

    /// A symbol in `tint` on a soft circle of it.
    func setSymbol(_ name: String, tint: NSColor) {
        setTemplate(Tokens.Symbol.image(name, size: Tokens.TypeSize.heading), tint: tint)
    }

    /// A one-color picture drawn as a symbol is: in `tint` on a soft circle of it.
    func setTemplate(_ image: NSImage, tint: NSColor) {
        picture.image = image
        pictureInk = Self.wholePicture
        picture.imageScaling = .scaleNone
        picture.contentTintColor = tint
        picture.isHidden = false
        circle.color = tint.withAlphaComponent(Tokens.Color.selectionAlpha)
        circle.isHidden = false
        syncButton()
        needsLayout = true
    }

    /// The picture showing, as an image (a favicon) or a symbol.
    var pictureImage: NSImage? { picture.image }

    private var hasPicture: Bool { pictureButton.map { !$0.isHidden } ?? !picture.isHidden }
    private var textX: CGFloat { hasPicture ? Tokens.Dialog.iconSide + Tokens.Space.x3 : 0 }

    private func titleHeight(_ width: CGFloat) -> CGFloat {
        ceil(title.sizeThatFits(NSSize(width: max(0, width - textX - trailingRoom) + Label.inset * 2, height: 400)).height)
    }

    private func subtitleHeight(_ width: CGFloat) -> CGFloat {
        guard wrapsSubtitle else { return subtitle.lineHeight }
        return ceil(subtitle.sizeThatFits(NSSize(width: max(0, width - textX - trailingRoom) + Label.inset * 2, height: 400)).height)
    }

    private func textHeight(_ width: CGFloat) -> CGFloat {
        titleHeight(width) + (subtitle.stringValue.isEmpty ? 0 : 2 + subtitleHeight(width))
    }

    func height(for width: CGFloat) -> CGFloat { max(hasPicture ? Tokens.Dialog.iconSide : 0, textHeight(width)) }

    /// From its top to the title's capitals when the title starts it, so a dialog measures its top margin to the ink.
    func topSlack(for width: CGFloat) -> CGFloat {
        guard !hasPicture || textHeight(width) > Tokens.Dialog.iconSide, let font = title.font else { return 0 }
        return (max(0, font.ascender - font.capHeight) * 2).rounded() / 2
    }

    override func layout() {
        super.layout()
        let side = Tokens.Dialog.iconSide
        let text = textHeight(bounds.width)
        let total = height(for: bounds.width)
        circle.frame = NSRect(x: 0, y: round((total - side) / 2), width: side, height: side)
        let drawn = side / pictureInk.height
        picture.frame = NSRect(x: circle.frame.minX - pictureInk.minX * drawn, y: circle.frame.minY - pictureInk.minY * drawn, width: drawn, height: drawn)
        pictureButton?.frame = circle.frame
        let width = max(0, bounds.width - textX - trailingRoom)
        // The title draws its text Label.inset in from its edges, as the subtitle does: both are set that much wider, so
        // their first letters line up where the text starts.
        title.frame = NSRect(x: textX - Label.inset, y: round((total - text) / 2), width: width + Label.inset * 2, height: titleHeight(bounds.width))
        subtitle.isHidden = subtitle.stringValue.isEmpty
        subtitle.frame = NSRect(x: textX - Label.inset, y: title.frame.maxY + 2, width: width + Label.inset * 2, height: subtitleHeight(bounds.width))
    }
}

/// A dialog's answers: pill buttons at the trailing end, the main one last and filled; a quiet choice can sit
/// alone at the leading end. When they don't fit side by side, the trailing ones share the row evenly, or with
/// `stacksWhenNarrow` they stack full width, the main one on top and the first trailing one (Cancel) last.
final class DialogButtons: NSView {
    var leading: [PillButton] = [] { didSet { replace(oldValue, with: leading) } }
    var trailing: [PillButton] = [] { didSet { replace(oldValue, with: trailing) } }
    /// The trailing answers share the whole row evenly, as on a compact card.
    var fillsRow = false { didSet { needsLayout = true } }
    /// The row's height and the space between its buttons, when not the shared ones (the compact card's).
    var rowHeight: CGFloat? { didSet { needsLayout = true } }
    var gap: CGFloat? { didSet { needsLayout = true } }
    /// Stacks the answers when a row can't show each one's words whole; the host sizes it by `height(for:)`.
    var stacksWhenNarrow = false { didSet { needsLayout = true } }

    private func replace(_ old: [PillButton], with new: [PillButton]) {
        old.forEach { if !new.contains($0) { $0.removeFromSuperview() } }
        new.forEach { if $0.superview !== self { addSubview($0) } }
        needsLayout = true
    }

    nonisolated override var isFlipped: Bool { true }
    static var height: CGFloat { Tokens.Page.controlHeight }

    private static func width(_ button: PillButton) -> CGFloat { max(button.fittingWidth, Tokens.Dialog.minButtonWidth) }
    private var shown: [PillButton] { trailing.filter { !$0.isHidden } }
    private var lead: [PillButton] { leading.filter { !$0.isHidden } }
    private var spacing: CGFloat { gap ?? Tokens.Dialog.buttonGap }

    /// The row with every answer at its own width, the leading ones included.
    var wantedWidth: CGFloat {
        let buttons = lead.map(\.fittingWidth) + shown.map(Self.width)
        return buttons.reduce(0, +) + spacing * CGFloat(max(0, buttons.count - 1))
    }

    /// A dialog's width for these answers: `base`, or `wide` when a row of them fits there but not in `base`. Answers
    /// that fit neither stack at `base`.
    func dialogWidth(base: CGFloat = Tokens.Dialog.width, wide: CGFloat = Tokens.Dialog.wideWidth, padding: CGFloat = Tokens.Dialog.padding) -> CGFloat {
        let wanted = wantedWidth
        return wanted > base - padding * 2 && wanted <= wide - padding * 2 ? max(base, wide) : base
    }

    /// Whether the answers stack at `width`: only with `stacksWhenNarrow`, when a row would cut a button's words.
    func isStacked(in width: CGFloat) -> Bool {
        guard stacksWhenNarrow else { return false }
        guard fillsRow else { return wantedWidth > width }
        let each = (width - spacing * CGFloat(max(0, shown.count - 1))) / CGFloat(max(1, shown.count))
        return shown.contains { $0.fittingWidth > each }
    }

    /// Top to bottom when stacked: the main one first, Cancel last, a leading choice just above it. A lone main one
    /// stays on top.
    private var stack: [PillButton] {
        guard shown.count > 1, let first = shown.first else { return shown + lead }
        return shown.dropFirst().reversed() + lead + [first]
    }

    /// The answers as they're seen, for Tab: left to right in a row, top to bottom when stacked.
    var onScreenOrder: [PillButton] { isStacked(in: bounds.width) ? stack : lead + shown }
    /// The one Tab reached: Return is its own.
    var focused: PillButton? { (leading + trailing).first(where: \.hasKeyboardFocus) }

    func height(for width: CGFloat) -> CGFloat {
        let h = rowHeight ?? Self.height
        guard isStacked(in: width) else { return h }
        let count = CGFloat(stack.count)
        return h * count + spacing * max(0, count - 1)
    }

    override func layout() {
        super.layout()
        let gap = spacing, h = rowHeight ?? Self.height
        if isStacked(in: bounds.width) {
            var y: CGFloat = 0
            for button in stack {
                button.alphaValue = 1
                button.frame = NSRect(x: 0, y: y, width: bounds.width, height: h)
                y += h + gap
            }
            return
        }
        let shown = shown, lead = lead
        let leadWidth = lead.reduce(0) { $0 + $1.fittingWidth + gap }
        let wanted = shown.reduce(0) { $0 + Self.width($1) } + gap * CGFloat(max(0, shown.count - 1))
        let even = fillsRow || wanted > bounds.width - leadWidth
        let each = (bounds.width - gap * CGFloat(max(0, shown.count - 1))) / CGFloat(max(1, shown.count))
        var x = bounds.width
        for button in shown.reversed() {
            let w = even ? each : Self.width(button)
            x -= w
            button.frame = NSRect(x: x, y: 0, width: w, height: h)
            x -= gap
        }
        // A quiet choice's fill starts on the row's edge, as far in from the panel as the main button's on the other side.
        var lx: CGFloat = 0
        for button in lead {
            // No room beside the answers: the quiet choice steps aside rather than squeeze them.
            button.alphaValue = even ? 0 : 1
            button.frame = NSRect(x: lx, y: 0, width: button.fittingWidth, height: h)
            lx += button.fittingWidth + gap
        }
    }
}

extension NSTextField {
    /// A dialog's or a page's explaining sentence: body size, secondary, wrapping.
    static func dialogText(_ text: String, font: NSFont = Tokens.Font.body()) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = font
        field.textColor = Tokens.Color.textSecondary
        field.isSelectable = false
        return field
    }

    /// Its height when wrapped to `width`.
    func wrappedHeight(_ width: CGFloat) -> CGFloat { ceil(sizeThatFits(NSSize(width: max(0, width), height: 2000)).height) }
}
