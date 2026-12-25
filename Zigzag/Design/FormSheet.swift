import AppKit

/// A small form drawn over a window's content, as ConfirmSheet is: a dimmed backdrop and a panel with a heading, a
/// few things to fill in or choose, and two buttons. For what needs more than yes or no: naming a new profile, or
/// typing a name to show you mean to delete it.
///
/// Return confirms once the form can be confirmed, unless that's destructive: then, as in ConfirmSheet, it takes a
/// click, so a Return meant for the field can't throw anything away. On another button Tab reached, it presses that
/// one. Escape cancels. While it's up it has the keyboard: typing goes to its fields, and shortcuts like ⌘W don't
/// reach the page or window behind it.
final class FormSheet: NSView, NSTextFieldDelegate {
    /// One line of the form: a control with its label before it, or, with no label, something as wide as the form
    /// (a field, a line of text). With an empty label, a control starts on the others' edge with nothing before it.
    struct Row {
        var label: String?
        var view: NSView
        var height: CGFloat = Tokens.Metric.controlHeight
        /// Hidden rows take no room and Tab skips them. Toggle with `setHidden(_:forRow:)` when a choice makes a row
        /// pointless, rather than graying it.
        var isHidden = false

        /// A quiet line of words, wrapped to the form's width.
        static func note(_ text: String) -> Row {
            let field = NSTextField.dialogText(text, font: Tokens.Font.detail())
            return Row(label: nil, view: field, height: 0)
        }
    }

    private let panel = FloatingPanelView()
    private let scroll = OverlayScrollView()
    /// Scrolls rows between a fixed heading and buttons when the form is taller than the screen.
    private let content = FlippedView()
    /// Hairlines where the rows run under the heading or the buttons, only while there's more that way.
    private let topEdge = ColorView(color: Tokens.Color.separator)
    private let bottomEdge = ColorView(color: Tokens.Color.separator)
    let header: DialogHeader
    private let body: NSTextField?
    private var rows: [Row]
    private var labels: [Label?] = []
    private let buttons = DialogButtons()
    private let confirm: PillButton
    private let cancel = PillButton(title: String(localized: "Cancel", comment: "Button in a sheet that asks before doing something."), style: .plain)
    private let isDestructive: Bool
    private let canConfirm: () -> Bool
    private var completion: (Bool) -> Void
    /// Hears that it closed without being confirmed, for whoever needs to know either way.
    var onCancel: (() -> Void)?
    /// Hover over the (maybe disabled) main button, so the owner can mark the fields blocking it.
    var onConfirmHover: ((Bool) -> Void)?
    /// The disabled main button's tooltip explaining why; re-asked on each revalidation.
    var heldUpNote: (() -> String?)? { didSet { refreshHeldUpNote() } }
    private var monitor: Any?
    private weak var previousResponder: NSResponder?

    private init(title: String, symbol: String?, message: String?, rows: [Row], confirmTitle: String, destructive: Bool, showsCancel: Bool,
                 canConfirm: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
        header = DialogHeader(title: title)
        body = message.map { .dialogText($0) }
        self.rows = rows
        confirm = PillButton(title: confirmTitle, style: .prominent)
        confirm.isDestructive = destructive
        isDestructive = destructive
        self.canConfirm = canConfirm
        self.completion = completion
        super.init(frame: .zero)
        wantsLayer = true
        if let symbol { header.setSymbol(symbol, tint: destructive ? Tokens.Color.destructive : Tokens.Color.icon) }
        addSubview(panel)
        panel.addSubview(header)
        scroll.drawsBackground = false
        scroll.useSlimScroller()
        scroll.borderType = .noBorder
        content.setBoundsOrigin(NSPoint(x: -Self.ringRoom, y: -Self.ringRoom))
        scroll.documentView = content
        panel.addSubview(scroll)
        [topEdge, bottomEdge].forEach { $0.isHidden = true; panel.addSubview($0) }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(rowsScrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        if let body { panel.addSubview(body) }
        for row in rows {
            let label = row.label.map { Label($0, font: Tokens.Font.body(), color: Tokens.Color.textPrimary) }
            labels.append(label)
            if let label { content.addSubview(label) }
            // An empty label only keeps the column: VoiceOver has nothing to read there.
            if row.label == "" { label?.setAccessibilityElement(false) }
            content.addSubview(row.view)
            Self.nameControl(of: row)
            row.view.isHidden = row.isHidden
            label?.isHidden = row.isHidden
            // Typing in any field of the row can change whether it validates, including a field nested beside a Choose…
            // button.
            for field in row.view.selfAndDescendants(of: FilledField.self) { field.field.delegate = self }
        }
        panel.addSubview(buttons)
        buttons.trailing = showsCancel ? [cancel, confirm] : [confirm]
        buttons.stacksWhenNarrow = true
        confirm.onClick = { [weak self] _ in self?.finish(true) }
        cancel.onClick = { [weak self] _ in self?.finish(false) }
        confirm.hoverChanged = { [weak self] over in self?.onConfirmHover?(over) }
        panel.onLayout = { [weak self] in self?.layoutPanel() }
        panel.onBarePress = { [weak self] _ in self?.takeSheetKeyboard() }
        setAccessibilityRole(.sheet)
        setAccessibilityLabel(title)
        revalidate()
    }

    required init?(coder: NSCoder) { fatalError() }
    /// Clicks pass through while it fades out.
    private var isLeaving = false
    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }
    nonisolated override var isFlipped: Bool { true }

    /// Shows the form over `host`. `canConfirm` is asked whenever something in it changes (call `revalidate` after
    /// changing a control that isn't a field). `completion` hears true for the main button, false for Cancel.
    /// Without Cancel (a list whose rows act on their own), the main button and Escape both close it.
    @discardableResult
    static func show(in host: NSView, title: String, symbol: String? = nil, message: String? = nil, rows: [Row], confirmTitle: String,
                     destructive: Bool = false, showsCancel: Bool = true, width: CGFloat = Tokens.Dialog.width, canConfirm: @escaping () -> Bool = { true },
                     completion: @escaping (Bool) -> Void) -> FormSheet {
        let sheet = FormSheet(title: title, symbol: symbol, message: message, rows: rows, confirmTitle: confirmTitle, destructive: destructive,
                              showsCancel: showsCancel, canConfirm: canConfirm, completion: completion)
        sheet.preferredWidth = width
        // One sheet at a time: What's New gives way.
        WhatsNewSheet.makeRoom(in: host.window)
        sheet.frame = host.bounds
        sheet.autoresizingMask = [.width, .height]
        host.addSubview(sheet)
        sheet.updateBackdrop()
        sheet.alphaValue = 0
        Tokens.Motion.fadeBackdrop(sheet, entering: true)
        sheet.layoutSubtreeIfNeeded()
        sheet.panel.growsFrom = Tokens.Motion.sheetOrigin
        sheet.panel.present(arrival: .pop)
        Announcement.post(Words.sentences(title, message), priority: .high)
        if let window = host.window {
            sheet.previousResponder = window.firstResponder
            // Straight into its first field, when it has one.
            let first = rows.lazy.compactMap { $0.view as? FilledField }.first
            window.makeFirstResponder(first?.field ?? sheet)
            first?.field.currentEditor()?.selectAll(nil)
        }
        sheet.monitor = EventMonitors.add(matching: .keyDown) { [weak sheet] event in
            guard let sheet, let window = sheet.window, event.window === window else { return event }
            return sheet.handle(event, in: window)
        }
        return sheet
    }

    /// The main button follows what's been filled in.
    func revalidate() {
        confirm.isEnabled = canConfirm()
        refreshHeldUpNote()
    }

    /// Only a disabled button gets the note.
    private func refreshHeldUpNote() { confirm.toolTip = confirm.isEnabled ? nil : heldUpNote?() }

    func controlTextDidChange(_ obj: Notification) { revalidate() }

    /// Hides or shows a row while the form is up, resizing the panel to fit.
    func setHidden(_ hidden: Bool, forRow index: Int) {
        guard rows.indices.contains(index), rows[index].isHidden != hidden else { return }
        rows[index].isHidden = hidden
        rows[index].view.isHidden = hidden
        labels[index]?.isHidden = hidden
        needsLayout = true
        layoutSubtreeIfNeeded()
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
    }

    /// Renames a row after the form is built, for a choice that changes what its field means (an address, or the
    /// file extensions to catch).
    func setLabel(_ label: String?, forRow index: Int) {
        guard rows.indices.contains(index), rows[index].label != label else { return }
        let old = rows[index].label
        rows[index].label = label
        Self.nameControl(of: rows[index], was: old)
        labels[index]?.stringValue = label ?? ""
        labels[index]?.isHidden = label == nil || rows[index].isHidden
        needsLayout = true
        layoutSubtreeIfNeeded()
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
    }

    /// VoiceOver calls a row's control by the label before it, or a field with none by its placeholder. One the caller
    /// named keeps its name.
    private static func nameControl(of row: Row, was old: String? = nil) {
        guard let control = control(in: row.view) else { return }
        let given = if let drawn = control as? InteractiveView { drawn.givenAccessibilityLabel } else { control.accessibilityLabel() }
        guard (given ?? "").isEmpty || given == old else { return }
        let placeholder = (control.superview as? FilledField)?.placeholder
        let name = (row.label ?? "").isEmpty ? placeholder : row.label
        if let name { control.setAccessibilityLabel(name) }
    }

    /// What a row's label is for: its field, menu or switch, alone or beside a button.
    private static func control(in view: NSView) -> NSView? {
        switch view {
        case let filled as FilledField: filled.field
        case is InteractiveView, is SlidingSwitch, is MultilineField: view
        default: view.subviews.compactMap { control(in: $0) }.first
        }
    }

    /// What a key does while a form is up.
    enum KeyAction: Equatable {
        case confirm, cancel
        /// Tab and Shift-Tab: on to the form's next field or control, or back to the one before.
        case moveFocus(backward: Bool)
        /// On to whatever has the keyboard: a field being typed in, or a button Tab reached.
        case pass
        /// Nothing: it goes no further.
        case swallow
    }

    /// Escape cancels. Return confirms a form that can be confirmed, never a destructive one. Tab moves within the
    /// form. Typing and editing keys
    /// (⌘A, ⌘C, ⌘V, ⌘X, ⌘Z) go to the field; any other shortcut stops here, except ⌘Q, which asks about quitting itself.
    static func keyAction(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, characters: String?, destructive: Bool, canConfirm: Bool,
                          composing: Bool) -> KeyAction {
        // Mid-word in a Chinese or Japanese input method, Return and Escape belong to it.
        if composing { return .pass }
        let mods = modifiers.intersection([.command, .option, .control])
        if mods.contains(.command) {
            guard mods == .command, let key = characters?.lowercased() else { return .swallow }
            return ["a", "c", "v", "x", "z", "q"].contains(key) ? .pass : .swallow
        }
        switch keyCode {
        case 53: return .cancel
        // As in ConfirmSheet: round the form's own stops, never out to the page behind.
        case 48: return mods.isEmpty ? .moveFocus(backward: modifiers.contains(.shift)) : .swallow
        case 36, 76: return mods.isEmpty && canConfirm && !destructive ? .confirm : .swallow
        default: return .pass
        }
    }

    /// ⌘ with an arrow moves the cursor, with ⇧ too it selects, and ⌘Delete clears to the line's start.
    private static func isCursorKey(_ event: NSEvent) -> Bool {
        switch event.modifierFlags.intersection([.command, .shift, .option, .control]) {
        case .command: [51, 123, 124, 125, 126].contains(event.keyCode)
        case [.command, .shift]: [123, 124, 125, 126].contains(event.keyCode)
        default: false
        }
    }

    /// Every key while the form is up goes through here.
    func handle(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
        guard sheetHasKeyboard, !ConfirmSheet.isUp(over: self) else { return event }
        // Quit's shortcut as it is now asks about quitting itself.
        if AppDelegate.isQuitKey(event) { return event }
        // A dropdown's menu, open over the form, has the keys while it's up.
        if MenuPanel.current != nil { return event }
        // So does an icon grid opened from its heading.
        if let picker = IconPickerPanel.current, picker.isDescendant(of: self) { return event }
        let composing = (window.firstResponder as? NSTextView)?.hasMarkedText() == true
        // Return in a MultilineField inserts a newline.
        if [36, 76].contains(event.keyCode), let text = window.firstResponder as? NSTextView, !text.isFieldEditor, text.isEditable,
           MultilineField.owning(text)?.returnSubmits != true,
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            return event
        }
        // A button Tab reached takes Return itself, as in ConfirmSheet; one that deletes takes Space.
        if [36, 76].contains(event.keyCode), event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let button = focusedButton(in: window), button !== confirm {
            return (button as? PillButton)?.isDestructive == true ? nil : event
        }
        // Straight to the text: the menu bar's Back and Forward are on ⌘← and ⌘→ too.
        if !composing, Self.isCursorKey(event), let text = window.firstResponder as? NSTextView, text.isEditable, text.isDescendant(of: self) {
            text.keyDown(with: event)
            return nil
        }
        switch Self.keyAction(keyCode: event.keyCode, modifiers: event.modifierFlags, characters: Shortcuts.latinKey(of: event),
                              destructive: isDestructive, canConfirm: canConfirm(), composing: composing) {
        case .confirm: finish(true)
        case .cancel: finish(false)
        case .moveFocus(let backward): moveFocus(backward: backward, in: window)
        case .pass: return event
        case .swallow: break
        }
        return nil
    }

    /// The button with the focus ring, if it's one of the form's; not a switch, a menu or a color.
    private func focusedButton(in window: NSWindow) -> InteractiveView? {
        guard let view = window.firstResponder as? InteractiveView, view.hasKeyboardFocus, view.accessibilityRole() == .button,
              view.isDescendant(of: self) else { return nil }
        return view
    }

    /// Tab order: each row's field (then a Choose… button nested beside it), then the form's buttons as they're seen.
    /// A focusable row is one stop, and so is a field with its editor in it.
    static func focusCandidates(rows: [Row]) -> [NSView] {
        rows.filter { !$0.isHidden }.flatMap { row -> [NSView] in
            if let filled = row.view as? FilledField { return [filled.field] }
            let nested = row.view.selfAndDescendants(of: NSView.self).filter { $0.acceptsFirstResponder && ($0 as? NSTextView)?.isFieldEditor != true }
            return nested.isEmpty ? (row.view.acceptsFirstResponder ? [row.view] : []) : nested
        }
    }

    /// Tab goes round the form's fields, then whichever of its controls and buttons take the keyboard (with Full
    /// Keyboard Access off, only the fields do), and never leaves it.
    private func moveFocus(backward: Bool, in window: NSWindow) {
        // The buttons as they're seen: stacked, the main one on top comes first.
        window.moveFocus(among: Self.focusCandidates(rows: rows) + buttons.onScreenOrder, backward: backward)
    }

    /// Closes it as Cancel does: for a button in a row that goes somewhere else.
    func close() { finish(false) }

    /// Buttons at the leading end, apart from Cancel and the main one: a Delete in a sheet that edits something.
    var leadingButtons: [PillButton] {
        get { buttons.leading }
        set { buttons.leading = newValue }
    }

    #if DEBUG
    /// Answers the form as its buttons would, for scripted checks. Confirming one that can't be confirmed does nothing.
    func debugAnswer(_ confirmed: Bool) {
        if confirmed, !canConfirm() { return }
        finish(confirmed)
    }
    #endif

    private func finish(_ confirmed: Bool) {
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        giveBackKeyboard()
        let completion = self.completion
        self.completion = { _ in }
        panel.dismiss()
        isLeaving = true
        Tokens.Motion.fadeBackdrop(self, entering: false) { self.removeFromSuperview() }
        completion(confirmed)
        if !confirmed { onCancel?() }
    }

    private func giveBackKeyboard() {
        guard let window, let responder = window.firstResponder as? NSView, responder === self || responder.isDescendant(of: self) else { return }
        var previous = previousResponder as? NSView
        if let editor = previous as? NSTextView, editor.isFieldEditor { previous = editor.delegate as? NSView }
        if let view = previous, view.window === window, !view.isDescendant(of: self) {
            window.makeFirstResponder(view)
        } else {
            window.makeFirstResponder(nil)
        }
    }

    /// Taken away without an answer (its host went): the key monitor goes with it.
    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if newSuperview == nil, let monitor {
            EventMonitors.remove(monitor)
            self.monitor = nil
            giveBackKeyboard()
        }
        super.viewWillMove(toSuperview: newSuperview)
    }

    // Clicks on the backdrop don't reach the window underneath.
    override func mouseDown(with event: NSEvent) { takeSheetKeyboard() }

    private func updateBackdrop() {
        layer?.backgroundColor = cgColor(Tokens.Color.scrim)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackdrop()
    }

    // MARK: Layout

    /// Wider than a dialog for a form with a long field, like a web address.
    private var preferredWidth = Tokens.Dialog.width
    private var width: CGFloat { Self.width(in: bounds.width, preferred: preferredWidth) }

    /// The form's width over a host this wide. A host narrower than the form and its margins, like the screen edge's
    /// sidebar, gives it the room a card's own margin leaves.
    static func width(in room: CGFloat, preferred: CGFloat = Tokens.Dialog.width) -> CGFloat {
        let margin = room < preferred + Tokens.Space.x6 * 2 ? Tokens.Space.x2 : Tokens.Space.x6
        return min(preferred, room - margin * 2)
    }
    private let rowGap = Tokens.Space.x3
    /// The rows scroll in a view this much bigger than they are on every side, so a control's focus ring shows whole.
    private static let ringRoom = Tokens.Metric.focusGap + Tokens.Metric.focusRing

    private func height(of row: Row, width: CGFloat) -> CGFloat {
        if row.height > 0 { return row.height }
        if let sized = row.view as? FormSheetSizing { return sized.height(for: width) }
        return (row.view as? NSTextField)?.wrappedHeight(width + Label.inset) ?? Tokens.Metric.controlHeight
    }

    /// Rows only: no heading, message or buttons.
    private func rowsHeight(width: CGFloat) -> CGFloat {
        let above = labelsAbove(width)
        var height: CGFloat = 0
        for (row, label) in zip(rows, labels) where !row.isHidden {
            height += self.height(of: row, width: width) + rowGap
            if above, let label { height += ceil(label.intrinsicContentSize.height) + Self.labelGap }
        }
        return max(0, height - rowGap)
    }

    /// The labels' column, as wide as the widest label, so the controls after them line up. A switch's label is left
    /// out: the switch sits at the row's end, so its label never sets where the other controls start.
    private var labelColumn: CGFloat {
        zip(rows, labels).compactMap { row, label in row.view is Toggle ? nil : label?.intrinsicContentSize.width }.max().map { ceil($0) + Tokens.Space.x3 } ?? 0
    }

    /// Labels too long to sit beside their controls (a longer language) go over them instead. A dropdown may shrink,
    /// its choice ending in "…" with the whole of it in its tooltip.
    private func labelsAbove(_ inner: CGFloat) -> Bool {
        let column = labelColumn
        return zip(rows, labels).contains { row, label in
            guard let label, !row.isHidden else { return false }
            if row.view is Toggle { return ceil(label.intrinsicContentSize.width) + Tokens.Space.x3 + row.view.intrinsicContentSize.width > inner }
            let least = (row.view as? DropdownButton).map { min($0.intrinsicContentSize.width, Self.minimumDropdown) } ?? Self.minimumFill
            return column + least > inner
        }
    }

    #if DEBUG
    /// Whether the labels are over their controls, for tests.
    var debugLabelsAbove: Bool { labelsAbove(width - Tokens.Dialog.padding * 2) }
    /// Whether the lines at the rows' top and bottom show, for tests.
    var debugEdges: (top: Bool, bottom: Bool) { (!topEdge.isHidden, !bottomEdge.isHidden) }
    #endif

    /// The narrowest a field beside its label may get.
    private static let minimumFill: CGFloat = 160
    /// The narrowest a dropdown beside its label may get.
    private static let minimumDropdown: CGFloat = 120
    /// Between a label and the control under it.
    private static let labelGap = Tokens.Space.x1
    /// The width a vertical scroller of `style` leaves its clip view in a scroll view `inner` wide.
    static func clipWidth(inner: CGFloat, height: CGFloat, style: NSScroller.Style) -> CGFloat {
        NSScrollView.contentSize(forFrameSize: NSSize(width: inner, height: height), horizontalScrollerClass: nil,
                                 verticalScrollerClass: NSScroller.self, borderType: .noBorder, controlSize: .regular, scrollerStyle: style).width
    }

    private func height(for width: CGFloat) -> CGFloat {
        let pad = Tokens.Dialog.padding, inner = width - pad * 2
        var height = pad - header.topSlack(for: inner) + header.height(for: inner)
        if let body { height += Tokens.Space.x2 + body.wrappedHeight(inner + Label.inset * 2) }
        height += Tokens.Dialog.gap
        height += rowsHeight(width: inner)
        return height + Tokens.Dialog.gap + buttons.height(for: inner) + pad
    }

    override func layout() {
        super.layout()
        // Never taller than the window; the rows scroll.
        let height = min(height(for: width), max(Tokens.Metric.controlHeight * 4, bounds.height - Tokens.Space.x6))
        panel.frame = NSRect(x: round((bounds.width - width) / 2), y: round((bounds.height - height) / 2.4), width: width, height: height)
    }

    private func layoutPanel() {
        let pad = Tokens.Dialog.padding
        let inner = panel.bounds.width - pad * 2
        // The title's caps, not its line, as far from the top as the buttons are from the foot.
        header.frame = NSRect(x: pad, y: pad - header.topSlack(for: inner), width: inner, height: header.height(for: inner))
        var y = header.frame.maxY
        if let body {
            // Set out by the label inset, so its first letter lines up with the title's.
            body.frame = NSRect(x: pad - Label.inset, y: y + Tokens.Space.x2, width: inner + Label.inset * 2, height: body.wrappedHeight(inner + Label.inset * 2))
            y = body.frame.maxY
        }
        y += Tokens.Dialog.gap
        let buttonsHeight = buttons.height(for: inner)
        let buttonsTop = panel.bounds.height - pad - buttonsHeight
        let viewport = max(0, buttonsTop - Tokens.Dialog.gap - y)
        // Rows that scroll end where the clip view does, so a scroller that takes room never cuts a control or a note.
        let scrolls = self.rowsHeight(width: inner) > viewport
        let rowsWidth = scrolls ? Self.clipWidth(inner: inner, height: viewport, style: scroll.scrollerStyle) : inner
        let rowsHeight = self.rowsHeight(width: rowsWidth)
        let ring = Self.ringRoom
        scroll.frame = NSRect(x: pad, y: y, width: inner, height: viewport).insetBy(dx: -ring, dy: -ring)
        content.frame = NSRect(x: 0, y: 0, width: rowsWidth + ring * 2, height: max(rowsHeight, viewport) + ring * 2)
        // Labels share a column, and every control runs from its edge to the row's end, where switches sit. Whether
        // labels go above is decided at the full width, so a scroller showing never moves them.
        let labelWidth = labelColumn
        let above = labelsAbove(inner)
        var rowY: CGFloat = 0
        for (row, label) in zip(rows, labels) {
            if row.isHidden { continue }
            let height = self.height(of: row, width: rowsWidth)
            let toggle = row.view is Toggle ? row.view.intrinsicContentSize : nil
            if let label, above {
                let lh = ceil(label.intrinsicContentSize.height)
                label.frame = NSRect(x: -Label.inset, y: rowY, width: rowsWidth + Label.inset, height: lh)
                rowY += lh + Self.labelGap
                if let toggle {
                    row.view.frame = NSRect(x: 0, y: rowY + round((height - toggle.height) / 2), width: toggle.width, height: toggle.height)
                } else {
                    row.view.frame = NSRect(x: 0, y: rowY, width: rowsWidth, height: height)
                }
            } else if let label {
                let lh = ceil(label.intrinsicContentSize.height)
                // Beside a tall field, the label lines up with its first line.
                let labelY = label.centeredY(in: min(height, Tokens.Metric.controlHeight))
                let room = toggle.map { rowsWidth - $0.width - Tokens.Space.x3 } ?? labelWidth
                label.frame = NSRect(x: -Label.inset, y: rowY + labelY, width: room + Label.inset, height: lh)
                if let toggle {
                    row.view.frame = NSRect(x: rowsWidth - toggle.width, y: rowY + round((height - toggle.height) / 2), width: toggle.width, height: toggle.height)
                } else {
                    row.view.frame = NSRect(x: labelWidth, y: rowY, width: rowsWidth - labelWidth, height: height)
                }
            } else if row.view is NSTextField {
                // Set out by the label inset, so a note's first letter lines up with the labels' and the message's.
                row.view.frame = NSRect(x: -Label.inset, y: rowY, width: rowsWidth + Label.inset, height: height)
            } else {
                row.view.frame = NSRect(x: 0, y: rowY, width: rowsWidth, height: height)
            }
            rowY += height + rowGap
        }
        let line = Tokens.Metric.hairline
        topEdge.frame = NSRect(x: 0, y: scroll.frame.minY, width: panel.bounds.width, height: line)
        bottomEdge.frame = NSRect(x: 0, y: scroll.frame.maxY - line, width: panel.bounds.width, height: line)
        rowsScrolled()
        buttons.frame = NSRect(x: pad, y: buttonsTop, width: inner, height: buttonsHeight)
    }

    @objc private func rowsScrolled() {
        let clip = scroll.contentView.bounds
        topEdge.isHidden = clip.minY <= Self.ringRoom
        bottomEdge.isHidden = content.frame.height - clip.maxY <= Self.ringRoom + 1
    }
}

/// A full-width row whose height follows the form's width (wrapped words under a choice).
protocol FormSheetSizing: NSView {
    func height(for width: CGFloat) -> CGFloat
}

private extension NSView {
    /// This view and its descendants of `kind`, outermost first.
    func selfAndDescendants<T: NSView>(of kind: T.Type) -> [T] {
        ((self as? T).map { [$0] } ?? []) + subviews.flatMap { $0.selfAndDescendants(of: kind) }
    }
}
