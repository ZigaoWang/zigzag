import AppKit

/// What follows the pointer while a row or tile is dragged, the same in the sidebar's list, the favorites grid and
/// Settings: the item itself stays in its place, faint, and this see-through copy of it is carried, turning solid as it
/// lands on its new place. A copy can have a second shape it turns into over somewhere else (a favorite over the tab
/// list becomes the row it would be there).
@MainActor
final class CarriedCopy {
    /// How solid the copy is while carried: enough to read, light enough to see the line or row under it.
    static let opacity: CGFloat = 0.7
    /// How faint the item stays in its place meanwhile.
    static let faint: CGFloat = 0.35

    private let panel: NSPanel
    private let card = NSView()
    private let picture = NSImageView()
    private let alternate: NSView?
    private let size: NSSize, grab: NSPoint
    private let alternateSize: NSSize, alternateGrab: NSPoint
    private let radius: CGFloat, alternateRadius: CGFloat
    /// The panel fits either shape with room for the shadow; the pointer stays at this spot in it.
    private let anchor: NSPoint
    /// The space theme the carried card follows.
    private let spaceTheme: Brand.Theme
    /// The count badge over the carried item, when the drag shows one.
    private var stackBadge: NSTextField?
    private var stackBacks: [NSView] = []
    /// Where the panel was last put: the next follow to the same place does nothing.
    private var origin: NSPoint?
    /// The pointer's last place on screen, so a lead change moves the copy at once.
    private var lastPointer: NSPoint?
    /// How far the card sits from the pointer vertically, so its top lands at the pointer.
    private var lead: CGFloat = 0
    /// How far the card sits to the right of the pointer, so the line's indent shows to its left and the card stays on
    /// screen. Fixed for the whole drag: the card never chases the line's level.
    private var rightLead: CGFloat = 0
    /// Enough to keep the card clear of the line's start and the left edge at every level.
    static let rightLeadDistance: CGFloat = 60
    #if DEBUG
    /// What the deck's count says, read by a test against what moved.
    private let stack: Stack?
    var stackTotal: Int? { stack?.total }
    /// How far the card leads the pointer, read by a test against its own place.
    var debugLead: CGFloat { lead }
    var debugStackBadgeText: String? { stackBadge?.stringValue }
    #endif
    private static let margin: CGFloat = 20

    /// A copy of `view`, held where the pointer pressed it (a point on screen). `ground`: drawn under the picture, for
    /// rows that are see-through on the sidebar. `alternate`: the second shape, the pointer holding it at `grab`.
    convenience init(of view: NSView, picture image: NSImage?, grabbedAt screenPoint: NSPoint, ground: NSColor?, radius: CGFloat,
                     stack: Stack? = nil,
                     alternate: (view: NSView, size: NSSize, grab: NSPoint, radius: CGFloat)? = nil) {
        let rect = view.window?.convertToScreen(view.convert(view.bounds, to: nil)) ?? .zero
        self.init(picture: image, size: rect.size, grab: NSPoint(x: screenPoint.x - rect.minX, y: screenPoint.y - rect.minY),
                  at: screenPoint, appearance: view.effectiveAppearance, ground: ground, radius: radius, stack: stack,
                  theme: Brand.Theme.for(view),
                  alternate: alternate)
    }

    /// How many items a picked set holds: every row and every tab carried with it.
    struct Stack {
        let total: Int
    }

    /// A copy of something not shown at this size (a pane's page, small): `image` at `size`, the pointer holding it at
    /// `grab` (from its bottom-left corner), now at `screenPoint`.
    init(picture image: NSImage?, size: NSSize, grab: NSPoint, at screenPoint: NSPoint, appearance: NSAppearance, ground: NSColor?,
         radius: CGFloat, stack: Stack? = nil,
         theme: Brand.Theme? = nil,
         alternate: (view: NSView, size: NSSize, grab: NSPoint, radius: CGFloat)? = nil) {
        self.size = size
        self.grab = grab
        #if DEBUG
        self.stack = stack
        #endif
        self.alternate = alternate?.view
        alternateSize = alternate?.size ?? size
        alternateGrab = alternate?.grab ?? grab
        self.radius = radius
        alternateRadius = alternate?.radius ?? radius
        spaceTheme = theme ?? Brand.Theme.current
        let m = Self.margin
        anchor = NSPoint(x: m + max(grab.x, alternateGrab.x), y: m + max(grab.y, alternateGrab.y))
        let width = anchor.x + max(size.width - grab.x, alternateSize.width - alternateGrab.x) + m
        let height = anchor.y + max(size.height - grab.y, alternateSize.height - alternateGrab.y) + m
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.setSeeThrough(shadow: false)
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.appearance = appearance
        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        panel.contentView = content

        card.wantsLayer = true
        card.layer?.cornerRadius = radius
        card.layer?.cornerCurve = .continuous
        card.layer?.shadowColor = NSColor.black.cgColor
        card.layer?.shadowOpacity = 0.18
        card.layer?.shadowRadius = 8
        card.layer?.shadowOffset = CGSize(width: 0, height: -3)
        let deck = Self.deckColors(for: spaceTheme, appearance: appearance)
        var fill: CGColor?
        appearance.performAsCurrentDrawingAppearance { fill = ground?.cgColor }
        card.layer?.backgroundColor = fill
        // A carried set takes the space's edge; one row keeps its own look.
        if let stack, stack.total > 1 {
            card.layer?.borderWidth = 1
            card.layer?.borderColor = deck.edge.cgColor
        }
        content.addSubview(card)
        picture.image = image
        picture.imageScaling = .scaleNone
        picture.autoresizingMask = [.width, .height]
        if let alternate = alternate?.view {
            alternate.autoresizingMask = [.width, .height]
            alternate.alphaValue = 0
            card.addSubview(alternate)
        }
        card.addSubview(picture)
        card.frame = frame(alternate: false)
        picture.frame = card.bounds
        alternate?.view.frame = card.bounds
        if let stack, stack.total > 1 { showStack(stack, in: content, fill: fill, appearance: appearance) }
        updateShadow()
        follow(screenPoint)
    }

    /// Draws the count of a carried set, with up to two more cards behind the top one.
    private func showStack(_ stack: Stack, in content: NSView, fill: CGColor?, appearance: NSAppearance) {
        var backFill: CGColor?, edge: CGColor?
        appearance.performAsCurrentDrawingAppearance {
            backFill = fill?.copy(alpha: 0.65) ?? spaceTheme.panel.withAlphaComponent(0.65).cgColor
            edge = spaceTheme.accent.withAlphaComponent(0.45).cgColor
        }
        for step in (1...min(2, stack.total - 1)).reversed() {
            let back = NSView()
            back.wantsLayer = true
            back.layer?.cornerCurve = .continuous
            back.layer?.backgroundColor = backFill
            back.layer?.borderWidth = 1
            back.layer?.borderColor = edge
            content.addSubview(back, positioned: .below, relativeTo: card)
            stackBacks.append(back)
        }
        let colors = Self.badgeColors(for: spaceTheme, appearance: appearance)
        let badge = NSTextField(labelWithString: Self.stackText(for: stack))
        badge.font = .systemFont(ofSize: 11, weight: .semibold)
        badge.textColor = colors.ink
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.backgroundColor = colors.fill.cgColor
        badge.layer?.cornerRadius = 7
        badge.sizeToFit()
        content.addSubview(badge, positioned: .above, relativeTo: card)
        stackBadge = badge
        layoutStack(card.frame)
    }

    /// Puts the deck and the count around the top card's current shape, so they follow a row-shaped set too.
    private func layoutStack(_ frame: NSRect) {
        for (i, back) in stackBacks.enumerated() {
            let step = stackBacks.count - i
            back.frame = frame.insetBy(dx: CGFloat(step) * 3, dy: 0)
                .offsetBy(dx: -CGFloat(step) * 4, dy: CGFloat(step) * 4)
            back.layer?.cornerRadius = showsAlternate ? alternateRadius : radius
        }
        guard let badge = stackBadge else { return }
        let width = max(40, badge.frame.width + 12)
        badge.frame = NSRect(x: frame.maxX - width - 6, y: frame.midY - 8, width: width, height: 16)
    }

    /// The count pill: the space's accent under its own ink, as a primary button is.
    static func badgeColors(for theme: Brand.Theme, appearance: NSAppearance) -> (fill: NSColor, ink: NSColor) {
        var fill = theme.accent, ink = theme.onAccent
        appearance.performAsCurrentDrawingAppearance {
            fill = theme.accent.usingColorSpace(.sRGB) ?? theme.accent
            ink = theme.onAccent.usingColorSpace(.sRGB) ?? theme.onAccent
        }
        return (fill, ink)
    }

    /// The dragged card and its deck take the space frame's tint and accent edge.
    static func deckColors(for theme: Brand.Theme, appearance: NSAppearance) -> (fill: NSColor, edge: NSColor) {
        let frame = theme.frameTint ?? theme.frameGrounds.first ?? theme.panel
        var fill = frame, edge = theme.accent.withAlphaComponent(0.45)
        appearance.performAsCurrentDrawingAppearance {
            fill = frame.usingColorSpace(.sRGB) ?? frame
            edge = theme.accent.withAlphaComponent(0.45).usingColorSpace(.sRGB) ?? theme.accent
        }
        return (fill, edge)
    }

    /// The count a carried set's badge shows: the total number of items, and nothing else. The digits need no
    /// translation, so no language needs a noun or a plural for them.
    static func stackText(for stack: Stack) -> String {
        String(stack.total)
    }

    /// A newer picture of the same thing, clipped to the copy's corners (a page's, taken once the drag began).
    func show(picture image: NSImage?) {
        picture.wantsLayer = true
        picture.layer?.cornerRadius = radius
        picture.layer?.cornerCurve = .continuous
        picture.layer?.masksToBounds = true
        picture.image = image
    }

    /// The item as it looks, from its layers.
    static func picture(of view: NSView) -> NSImage? {
        guard let layer = view.layer else { return nil }
        let scale = view.window?.backingScaleFactor ?? 2
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let cg = context.cgContext
        cg.scaleBy(x: scale, y: scale)
        // Layers draw flipped against the bitmap.
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)
        layer.render(in: cg)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    /// Follows the pointer through a drag in `window` until it's let go, calling `moved` for every step, every
    /// scroll when `scrolls`, and the release. Returns the release, or nil when Esc called the drag off.
    static func track(in window: NSWindow, scrolls: Bool = false, _ moved: (NSEvent) -> Void) -> NSEvent? {
        var result: NSEvent?
        var mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp, .keyDown]
        // Only a drag that moves its list under the pointer takes the wheel.
        if scrolls { mask.insert(.scrollWheel) }
        window.trackEvents(matching: mask, timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            switch event.type {
            case .keyDown:
                // Esc: nothing changes. Other keys wait.
                guard event.keyCode == 53 else { return }
                stop.pointee = true
            case .leftMouseUp:
                moved(event)
                result = event
                stop.pointee = true
            default:
                moved(event)
            }
        }
        return result
    }

    /// Runs a drag in `window`: `moved` for every step and for the release, then `ended` with the release, or nil when
    /// it was called off. By the mouse it's `track`'s loop, over before this returns; picked up by a finger
    /// (`TouchCarry.starting`), the finger drives the same steps and this returns at once. `tracking` stands in for
    /// the mouse's loop in tests.
    static func carry(in window: NSWindow, scrolls: Bool = false,
                      tracking: (@MainActor (NSWindow, (NSEvent) -> Void) -> NSEvent?)? = nil,
                      moved: @escaping (NSEvent) -> Void, ended: @escaping (NSEvent?) -> Void) {
        if let touch = TouchCarry.starting {
            TouchCarry.starting = nil
            touch.attach(to: window, moved: moved, ended: ended)
            return
        }
        if let tracking { ended(tracking(window, moved)) } else { ended(track(in: window, scrolls: scrolls, moved)) }
    }

    private func frame(alternate: Bool) -> NSRect {
        let size = alternate ? alternateSize : self.size, grab = alternate ? alternateGrab : self.grab
        return NSRect(x: anchor.x - grab.x, y: anchor.y - grab.y, width: size.width, height: size.height)
    }

    /// Picked up: it comes off the item and turns see-through.
    func lift() {
        // Picked up by a move already past the press: it starts under the pointer there, not where the press was, so
        // it never jumps to catch up on the next move.
        if let event = NSApp.currentEvent, event.type == .leftMouseDragged, let window = event.window {
            follow(window.convertPoint(toScreen: event.locationInWindow))
        }
        panel.alphaValue = 1
        panel.orderFront(nil)
        Tokens.Motion.animate(Tokens.Motion.feedback) { self.panel.animator().alphaValue = Self.opacity }
    }

    /// Keeps the pointer where it holds the copy, with the card's lead. A move to where the panel already sits is no move.
    func follow(_ screenPoint: NSPoint) {
        lastPointer = screenPoint
        let target = NSPoint(x: screenPoint.x - anchor.x + rightLead, y: screenPoint.y - anchor.y + lead)
        guard origin != target else { return }
        origin = target
        panel.setFrameOrigin(target)
    }

    /// The card on screen, where it shows now.
    var visibleCardFrame: NSRect {
        card.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
    }

    /// Puts the card's top at the pointer and its left a fixed distance to the right. The line's indent shows to its
    /// left and the card stays fully on screen. Set once per drag: the card then moves at the pointer's own step.
    func hangClearOfLine() {
        guard let pointer = lastPointer else { return }
        // The card as the pointer would hold it with no leads, so a second call lands on the same answer.
        let card = visibleCardFrame.offsetBy(dx: -rightLead, dy: -lead)
        lead = pointer.y - card.maxY
        // Only as far as the screen has room, so a sidebar on the right never pushes the card off it.
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let room = screen.map { $0.visibleFrame.maxX - card.maxX } ?? Self.rightLeadDistance
        rightLead = min(Self.rightLeadDistance, max(0, room))
        follow(pointer)
    }

    /// Shows the second shape (true) or the item's own.
    var showsAlternate = false {
        didSet {
            guard showsAlternate != oldValue, let alternate else { return }
            // The lead is the row shape's: back in its own shape, the copy is held where it was picked up again.
            if !showsAlternate, lead != 0 || rightLead != 0, let pointer = lastPointer {
                lead = 0
                rightLead = 0
                follow(pointer)
            }
            let target = frame(alternate: showsAlternate)
            layoutStack(target)
            Tokens.Motion.animate(Tokens.Motion.change, moves: true) {
                self.card.animator().frame = target
                alternate.animator().alphaValue = self.showsAlternate ? 1 : 0
                self.picture.animator().alphaValue = self.showsAlternate ? 0 : 1
                self.card.layer?.cornerRadius = self.showsAlternate ? self.alternateRadius : self.radius
            }
            updateShadow(for: target)
        }
    }

    private func updateShadow(for frame: NSRect? = nil) {
        let size = (frame ?? card.frame).size
        let radius = showsAlternate ? alternateRadius : self.radius
        card.layer?.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Lets go: glides onto `view` (the item in its new place), turning solid as it lands, while the view waits
    /// unseen under it. Without a view on screen to land on (it went to another space, window or kind of place), it
    /// fades where it is.
    func land(on view: NSView?, completion: (@MainActor () -> Void)? = nil) {
        let panel = self.panel
        origin = nil
        guard let view, let window = view.window, window.isVisible, !view.isHiddenOrHasHiddenAncestor else {
            let finish = Self.once {
                panel.orderOut(nil)
                completion?()
            }
            Tokens.Motion.animate(Tokens.Motion.feedback, { panel.animator().alphaValue = 0 }, completion: finish)
            Self.finishLate(finish, after: Tokens.Motion.feedback.duration)
            return
        }
        // Whatever the drop changed (a favorite's new row, a row's new place) settles first, so it flies to where the
        // item really ends up instead of to where it was a moment before and then dropping with the layout.
        window.contentView?.layoutSubtreeIfNeeded()
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        let card = card.frame
        let target = NSRect(x: rect.minX - card.minX, y: rect.minY - card.minY, width: panel.frame.width, height: panel.frame.height)
        view.alphaValue = 0
        let finish = Self.once {
            // Only if nothing else has set it since: picked up again mid-landing, the row stays faint for that drag.
            if view.alphaValue == 0 { view.alphaValue = 1 }
            panel.orderOut(nil)
            completion?()
        }
        Tokens.Motion.animate(Tokens.Motion.snappy, moves: true, {
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }, completion: finish)
        Self.finishLate(finish, after: Tokens.Motion.snappy.duration)
    }

    /// `body` the first time it's called, and never again.
    private static func once(_ body: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        var done = false
        return {
            guard !done else { return }
            done = true
            body()
        }
    }

    /// A landing whose animation never reports back (the display asleep, the window off screen) still finishes, a
    /// little after it would have: the row shows and the copy goes (#969).
    private static func finishLate(_ finish: @escaping @MainActor () -> Void, after duration: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + duration * Tokens.Motion.debugSlowdown + 0.5) {
            MainActor.assumeIsolated { finish() }
        }
    }
}
