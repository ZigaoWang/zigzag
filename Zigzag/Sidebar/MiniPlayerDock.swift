import AppKit

/// Where the mini player's card sits docked in the sidebar (#711): a slot above its tab's now-playing row, as wide as
/// the rows and the picture's shape from 16:9 to square, black beside a picture wider or taller. The card inside keeps
/// the slot's full size while the slot opens or folds, so the page in it is never scaled to a sliver.
final class MiniPlayerDock: NSView {
    /// The tab whose now-playing row it sits above.
    weak var tab: Tab?
    private(set) weak var card: MiniPlayerView?
    /// The picture's shape, which the sidebar sizes the slot by (`MiniPlayerLayout.dockSlot`).
    var aspect: CGFloat = MiniPlayerLayout.dockAspect {
        didSet { if aspect != oldValue { needsLayout = true } }
    }
    /// Folded into its row by minimize.
    var isFolded = false
    /// The floating card is held over the sidebar: the slot shows where it would go.
    var isTarget = false {
        didSet { if isTarget != oldValue { refresh() } }
    }
    /// The slot's full size, whatever of it shows.
    var slot: CGSize = .zero {
        didSet { if slot != oldValue { needsLayout = true } }
    }
    /// A card is in it or on its way, or one is held over the sidebar: the sidebar keeps room for it.
    var isWanted: Bool { card != nil || isReserved || isTarget }
    /// The floating card is gliding to the slot.
    var isReserved = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true
        layer?.cornerRadius = Tokens.Sidebar.rowRadius
        layer?.cornerCurve = .continuous
        isHidden = true
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    // Folded, nothing of it is there to press; the slot itself never takes a press, only the card in it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isShown || isTarget, let hit = super.hitTest(point), hit !== self else { return nil }
        return hit
    }

    /// Takes the card in, at its place in the slot.
    func adopt(_ card: MiniPlayerView) {
        self.card = card
        isReserved = false
        card.autoresizingMask = []
        addSubview(card)
        refresh()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// The slot shows: not folded, and the tab list keeps its rows (`SidebarView.dockShows`). Otherwise nothing of
    /// the card is there to point at or press.
    var isShown = false

    /// A card on its way out lets go only of itself: the dock may hold the next one by then.
    func release(_ leaving: MiniPlayerView) {
        guard card === leaving else {
            if leaving.superview === self { leaving.removeFromSuperview() }
            return
        }
        release()
    }

    /// Lets the card go, unless something else has taken it already, and gives its room back.
    func release() {
        let had = isWanted
        if let card, card.superview === self { card.removeFromSuperview() }
        card = nil
        tab = nil
        isReserved = false
        isFolded = false
        isTarget = false
        refresh()
        if had { onEmptied?() }
    }
    /// Emptied: the sidebar lays its rows out again.
    var onEmptied: (() -> Void)?

    /// The card's place in the whole slot, in the sidebar's terms when the slot is at `frame`.
    func cardFrame(inSlotAt frame: NSRect) -> NSRect {
        MiniPlayerLayout.dockedCard(aspect: aspect, in: frame.size).offsetBy(dx: frame.minX, dy: frame.minY)
    }

    override func layout() {
        super.layout()
        guard let card else { return }
        // Against the slot's bottom edge, by its row, however much of the slot shows.
        let place = MiniPlayerLayout.dockedCard(aspect: aspect, in: slot).offsetBy(dx: 0, dy: bounds.height - slot.height)
        guard card.frame != place else { return }
        let old = card.frame
        // A new shape while the slot moves: the card moves with its bottom edge, which stays by its row.
        guard isShown, old.height > 0, old.width == place.width, old.height != place.height,
              NSAnimationContext.current.allowsImplicitAnimation else {
            Tokens.Motion.withoutAnimation { card.frame = place }
            return
        }
        Tokens.Motion.withoutAnimation { card.frame = place.offsetBy(dx: 0, dy: old.maxY - place.maxY) }
        card.frame = place
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    private func refresh() {
        Tokens.Motion.withoutAnimation {
            let target = isTarget && card == nil
            let accent = Tokens.Color.accent
            // Clear while the card is on its way, so the slot never shows as a black box.
            layer?.backgroundColor = target ? cgColor(accent.withAlphaComponent(Tokens.Color.dropAlpha)) : card == nil ? nil : .black
            layer?.borderWidth = target ? Tokens.Metric.dropEdge : 0
            layer?.borderColor = target ? cgColor(accent.withAlphaComponent(Tokens.Color.dropEdgeAlpha)) : nil
        }
    }
}
