import AppKit

/// One open Zigzag Mini in the sidebar's Mini list: its page's icon and title, and a × that closes it (#304).
final class MiniListRow: CardRow {
    let tabID: UUID
    let closeButton = IconButton(symbol: "xmark", size: .compact, toolTip: String(localized: "Close Window", comment: "Tooltip of the × on a row in the sidebar's Zigzag Mini list: closes that Mini window."))
    /// Brings the Mini forward.
    var onOpen: (() -> Void)?
    /// Closes the Mini, as its window's close button does.
    var onClose: (() -> Void)?
    /// Picked with ↑ or ↓: drawn as under the pointer, its × out.
    var isHighlighted = false { didSet { if oldValue != isHighlighted { stateDidChange(animated: false) } } }

    init(tab: Tab) {
        tabID = tab.id
        super.init(title: tab.displayTitle, font: Tokens.Font.body())
        title.lineBreakMode = .byTruncatingTail
        closeButton.onClick = { [weak self] _ in self?.onClose?() }
        closeButton.keyboardFocusChanged = { [weak self] _ in self?.stateDidChange(animated: false) }
        keyboardFocusChanged = { [weak self] _ in self?.stateDidChange(animated: false) }
        onClick = { [weak self] _ in self?.onOpen?() }
        addSubview(closeButton)
        show(tab)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The page's title and icon as they are now.
    func show(_ tab: Tab) {
        title.stringValue = tab.displayTitle
        image = tab.displayIcon ?? Tokens.Symbol.image("globe", size: Tokens.Symbol.row)
        iconView.contentTintColor = tab.displayIcon == nil ? Tokens.Color.icon : nil
        setAccessibilityLabel(tab.displayTitle)
        needsLayout = true
    }

    /// As far from the row's top, bottom and trailing edge.
    private var closeInset: CGFloat { (bounds.height - closeButton.frame.height) / 2 }

    override func layout() {
        super.layout()
        let b = closeButton.frame.size
        closeButton.frame.origin = NSPoint(x: bounds.width - closeInset - b.width, y: closeInset)
        // The ×'s slot is kept, so the title doesn't shorten when it shows.
        title.frame.size.width = max(0, closeButton.frame.minX - Tokens.Space.x1 - title.frame.minX)
    }

    override func stateDidChange(animated: Bool) {
        let shown = isHovered || isHighlighted
        let fill: NSColor? = isPressed ? Tokens.Color.pressedFill : shown ? Tokens.Color.hoverFill : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false, duration: Tokens.Motion.selection)
        closeButton.isHidden = !(shown || hasKeyboardFocus || closeButton.hasKeyboardFocus)
    }
}

/// The open Zigzag Minis, shown above the sidebar's Mini button as Downloads is above its own (#304).
enum MiniListPanel {
    private static weak var current: MiniListPanelView?
    static var isOpen: Bool { current?.superview != nil }
    static func isOpen(in window: NSWindow?) -> Bool { isOpen && current?.window === window }
    static func closeCurrent() { current?.close() }
    /// Keeps the one open in `window` above its button as the window is laid out again.
    static func reposition(in window: NSWindow?) { if isOpen(in: window) { current?.followLayout() } }
    /// Closes it if the button it hangs from is one of `view`'s.
    static func closeCurrent(hangingFrom view: NSView) { if let current, current.hangs(from: view) { current.close() } }
    #if DEBUG
    /// For tests: the one open.
    static var debugCurrent: MiniListPanelView? { isOpen ? current : nil }
    #endif

    static func show(from anchor: NSView, in controller: BrowserWindowController) {
        // Open here: the click closes it. Left open in another window, it goes, and this window's opens.
        if let current, !current.dismissing {
            let here = current.window === controller.window
            current.close()
            if here { return }
        }
        controller.closeFloatingPanels()
        let panel = MiniListPanelView(controller: controller)
        current = panel
        panel.show(from: anchor)
    }

    /// The same panel over the edge sidebar's lane, in the panel's own window.
    static func show(from anchor: NSView, in controller: BrowserWindowController, host: NSView, lane: NSRect,
                     receding: [NSView]) {
        if let current, !current.dismissing {
            let here = current.window === host.window
            current.close()
            if here { return }
        }
        controller.closeFloatingPanels()
        let panel = MiniListPanelView(controller: controller)
        current = panel
        panel.show(from: anchor, in: host, lane: lane, receding: receding)
    }
}

final class MiniListPanelView: FloatingPanelView {
    override var replacesExtensionPopup: Bool { true }
    private weak var controller: BrowserWindowController?
    private(set) var rows: [MiniListRow] = []
    /// The rows, scrolling inside the panel once there are more than fit above the button.
    private let scroll = OverlayScrollView()
    private let list = FlippedView()
    private let title: Label = {
        let label = Label("", font: Tokens.Font.voice(), color: Tokens.Color.textPrimary)
        label.attributedStringValue = Tokens.Font.voiceText(MiniWindowController.name)
        return label
    }()
    private var token: SignalToken?
    private var monitor: Any?
    private weak var anchor: NSView?
    fileprivate func hangs(from view: NSView) -> Bool { anchor?.isDescendant(of: view) == true }
    /// In the edge panel: the view it sits in and the lane it takes there.
    private weak var host: NSView?
    private var hostLane: NSRect?
    /// The row ↑ and ↓ picked.
    private var highlighted: Int?
    private let rowHeight = Tokens.Metric.rowHeight
    private let rowGap = Tokens.Metric.rowGap
    /// The title's strip, as tall as the downloads panel's.
    private let header = Tokens.Space.x10 + Tokens.Space.x1
    private let inset = Tokens.Metric.panelInset
    /// The most rows it shows at once; more scroll.
    static let mostRows = 12
    /// The title lines up with the rows' icons.
    private var textX: CGFloat { inset + CardRow.inset - Label.inset }
    /// The narrowest it can be with its title whole.
    var fittingWidth: CGFloat { ceil(textX + title.inkWidth + Label.inset * 2 + Tokens.Space.x3) }

    init(controller: BrowserWindowController) {
        self.controller = controller
        super.init(frame: .zero)
        scroll.drawsBackground = false
        scroll.verticalScrollElasticity = .none
        scroll.useSlimScroller()
        scroll.documentView = list
        [title, scroll].forEach { addSubview($0) }
        token = MiniWindowController.switchableChanged.observe { [weak self] in self?.reload() }
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(from anchor: NSView, in host: NSView? = nil, lane: NSRect = .zero, receding: [NSView] = []) {
        guard let controller else { return }
        self.anchor = anchor
        if let host {
            self.host = host
            hostLane = lane
            recedes = receding
            host.addSubview(self)
        } else {
            // A glass panel over the sidebar's lane, with the tabs under it faded back, as Downloads.
            if controller.root.showsWholeSidebar, !controller.root.isSidebarFloatingVisible {
                recedes = [controller.sidebar.list]
            }
            controller.root.overlay.addSubview(self)
        }
        reload()
        growsFrom = CGPoint(x: 0.1, y: 1)
        present(arrival: .pop)
        monitor = TouchPress.addMonitor(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            // Only its own window; a menu open over it takes the keys and the click that closes it.
            guard let self, event.window === self.window, MenuPanel.current == nil else { return event }
            if event.type == .keyDown { return self.key(event) ? nil : event }
            let point = self.convert(event.locationInWindow, from: nil)
            let onAnchor = FoldedControlRow.presses(self.anchor, at: event.locationInWindow)
            if !self.bounds.contains(point) && !onAnchor { self.close() }
            return event
        }
    }

    /// Esc closes it; ↑ and ↓ pick a row; Return brings the picked one forward. A question over it has them all.
    @discardableResult
    func key(_ event: NSEvent) -> Bool {
        if ConfirmSheet.isUp(over: self) { return false }
        switch event.keyCode {
        case 53: close(); return true
        case 125: moveHighlight(by: 1); return true
        case 126: moveHighlight(by: -1); return true
        case 36, 76:
            guard let highlighted, rows.indices.contains(highlighted) else { return false }
            open(rows[highlighted].tabID)
            return true
        default: return false
        }
    }

    private func moveHighlight(by step: Int) {
        guard !rows.isEmpty else { return }
        let next = highlighted.map { min(max($0 + step, 0), rows.count - 1) } ?? (step > 0 ? 0 : rows.count - 1)
        highlighted = next
        for (index, row) in rows.enumerated() { row.isHighlighted = index == next }
        rows[next].scrollToVisible(rows[next].bounds)
    }

    private func open(_ id: UUID) {
        MiniWindowController.bringForward(tabID: id)
        close()
    }

    func close() {
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        token = nil
        dismiss()
    }

    /// The window changed size: it stays above its button, there at once.
    fileprivate func followLayout() {
        guard superview != nil, !dismissing, host == nil, let place = placement(), place != frame else { return }
        frame = place
        needsLayout = true
    }

    /// The Minis it lists: the window's own, as its sidebar's button counts them.
    private var minis: [Tab] { controller?.openMinis ?? [] }

    fileprivate func reload() {
        let tabs = minis
        // The last one gone: the panel goes with the button.
        guard !tabs.isEmpty else { close(); return }
        let kept = rows
        rows = tabs.map { tab in kept.first { $0.tabID == tab.id } ?? makeRow(tab) }
        for (row, tab) in zip(rows, tabs) { row.show(tab) }
        let arriving = rows.filter { row in !kept.contains { $0 === row } }
        let leaving = kept.filter { row in !rows.contains { $0 === row } }
        if let picked = highlighted, !rows.indices.contains(picked) { highlighted = rows.isEmpty ? nil : rows.count - 1 }
        for (index, row) in rows.enumerated() { row.isHighlighted = index == highlighted }
        needsLayout = true
        guard let target = placement() else { leaving.forEach { $0.removeFromSuperview() }; return }
        let open = frame.size != .zero
        glide(to: target)
        for row in arriving where open { Tokens.Motion.present(row, from: .inPlace, entering: true) }
        for row in leaving { Tokens.Motion.present(row, from: .inPlace, entering: false) { row.removeFromSuperview() } }
    }

    private func makeRow(_ tab: Tab) -> MiniListRow {
        let row = MiniListRow(tab: tab)
        row.onOpen = { [weak self, weak row] in
            guard let self, let row else { return }
            self.open(row.tabID)
        }
        // The row stays until the Mini has gone; the list follows it.
        row.onClose = { [weak row] in
            guard let row else { return }
            MiniWindowController.close(tabID: row.tabID)
        }
        list.addSubview(row)
        return row
    }

    /// The height above the button left for rows.
    private var roomAbove: CGFloat? {
        guard let anchor, let space = host ?? controller?.root.overlay else { return nil }
        return anchor.convert(anchor.bounds, to: space).minY - Tokens.Space.x2 - Tokens.Metric.cardInset - header - inset
    }

    /// The rows shown at once: as many whole ones as fit above the button, up to `mostRows`, at least one.
    private var shownRows: Int {
        let fit = roomAbove.map { Int(($0 + rowGap) / (rowHeight + rowGap)) } ?? Self.mostRows
        return max(1, min(rows.count, Self.mostRows, fit))
    }

    private func rowsHeight(_ count: Int) -> CGFloat { count == 0 ? 0 : CGFloat(count) * rowHeight + CGFloat(count - 1) * rowGap }

    private func width(lane: CGFloat, room: CGFloat) -> CGFloat {
        let most = min(max(lane, Tokens.Metric.sidebarMaxWidth - Tokens.Sidebar.edge * 2), room)
        return max(lane, min(fittingWidth, most))
    }

    /// Above the button that opened it, its bottom edge fixed there, placed as the downloads panel is.
    private func placement() -> NSRect? {
        guard let controller, let anchor else { return nil }
        let height = header + rowsHeight(shownRows) + inset
        return BottomBarPanelPlace.frame(from: anchor, in: controller, host: host, hostLane: hostLane,
                                         width: { self.width(lane: $0, room: $1) }, height: { _ in height })
    }

    private func layoutContent() {
        let b = Tokens.Metric.iconButton, edge = Tokens.Metric.panelButtonInset
        // Caps where the downloads panel's title has them.
        title.frame = NSRect(x: textX, y: edge + title.centeredY(in: b), width: max(0, bounds.width - textX - Tokens.Space.x3), height: title.lineHeight)
        let shown = rowsHeight(shownRows)
        scroll.frame = NSRect(x: 0, y: header, width: bounds.width, height: shown)
        list.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(rowsHeight(rows.count), shown))
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(x: inset, y: CGFloat(index) * (rowHeight + rowGap), width: bounds.width - inset * 2, height: rowHeight)
        }
    }
}
