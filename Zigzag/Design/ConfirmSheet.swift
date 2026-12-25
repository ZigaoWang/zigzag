import AppKit

/// A confirmation drawn over a window's content: a dimmed backdrop and a small panel with what will happen and
/// two buttons. Return confirms, Escape cancels. Used where a choice needs a pause, like exporting passwords.
/// It can offer a second way forward too (`choose`), drawn as a quiet button beside the main one.
/// With an app icon (quitting), it's the compact card: the icon on top, the words centered, the two answers sharing the row.
/// A destructive one (deleting, clearing) never goes ahead on Return: it takes a click, or Tab to the button and
/// Space, so a Return meant for something else can't throw anything away. While it's up it has the keyboard: typing
/// and shortcuts like ⌘W don't reach the page or window behind it.
final class ConfirmSheet: NSView {
    enum Choice { case confirm, alternate, cancel }

    private let panel = FloatingPanelView()
    private let header: DialogHeader
    private let body: NSTextField
    /// The compact card's icon, centered on top; nil for the usual dialog.
    private let icon: NSImageView?
    /// Where the icon's opaque art sits in its square, as shares of its side, read off its own pixels.
    private let iconInk: NSRect
    /// The compact card's title, centered under the icon.
    private let compactTitle: NSTextField
    /// The message as written, before the compact card breaks it into even lines.
    private let message: String
    private let buttons = DialogButtons()
    private let confirm: PillButton
    private let cancel = PillButton(title: String(localized: "Cancel", comment: "Button in a sheet that asks before doing something."), style: .plain)
    private let alternate: PillButton?
    private var monitor: Any?
    private let isDestructive: Bool
    /// Where the keyboard was, given back when the sheet goes.
    private weak var previousResponder: NSResponder?
    private var completion: (Choice) -> Void

    private init(title: String, message: String, confirmTitle: String, alternateTitle: String? = nil, picture: NSImage? = nil, destructive: Bool,
                 completion: @escaping (Choice) -> Void) {
        header = DialogHeader(title: title)
        body = .dialogText(message)
        self.message = message
        icon = picture.map { NSImageView(image: $0) }
        iconInk = picture.map { Self.inkShare(of: $0) } ?? NSRect(x: 0, y: 0, width: 1, height: 1)
        compactTitle = .dialogText(title, font: Tokens.Dialog.compactTitleFont())
        compactTitle.textColor = Tokens.Color.textPrimary
        compactTitle.maximumNumberOfLines = 2
        if let icon {
            icon.imageScaling = .scaleProportionallyUpOrDown
            body.font = Tokens.Dialog.compactTextFont()
            for field in [compactTitle, body] { field.alignment = .center }
        }
        confirm = PillButton(title: confirmTitle, style: .prominent)
        confirm.isDestructive = destructive
        isDestructive = destructive
        alternate = alternateTitle.map { PillButton(title: $0, style: .plain) }
        self.completion = completion
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(panel)
        [header, body, buttons].forEach { panel.addSubview($0) }
        if let icon {
            [icon, compactTitle].forEach { panel.addSubview($0) }
            header.isHidden = true
            buttons.fillsRow = true
            buttons.rowHeight = Tokens.Dialog.compactButtonHeight
            buttons.gap = Tokens.Dialog.compactButtonGap
            panel.radius = Self.compactRadius
            panel.edgeColor = Tokens.Color.cardEdge
            panel.edgeWidth = Tokens.Metric.hairline
            // Cancel is a soft fill with no ring; the default is set in the deep accent once the sheet has a window.
            cancel.customFill = Tokens.Color.softControlFill
            [cancel, confirm].forEach { $0.font = Tokens.Dialog.compactTextFont(.medium) }
        }
        buttons.trailing = [cancel, alternate, confirm].compactMap { $0 }
        buttons.stacksWhenNarrow = true
        confirm.onClick = { [weak self] _ in self?.finish(.confirm) }
        alternate?.onClick = { [weak self] _ in self?.finish(.alternate) }
        cancel.onClick = { [weak self] _ in self?.finish(.cancel) }
        panel.onLayout = { [weak self] in self?.layoutPanel() }
        panel.onBarePress = { [weak self] _ in self?.takeSheetKeyboard() }
        setAccessibilityRole(.sheet)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError() }
    /// Clicks pass through while it fades out.
    private var isLeaving = false
    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }
    nonisolated override var isFlipped: Bool { true }

    static func show(in host: NSView, title: String, message: String, confirmTitle: String, picture: NSImage? = nil, destructive: Bool = false,
                     completion: @escaping (Bool) -> Void) {
        present(ConfirmSheet(title: title, message: message, confirmTitle: confirmTitle, picture: picture, destructive: destructive) { completion($0 == .confirm) }, in: host)
    }

    /// Two ways forward and Cancel: Return picks `confirmTitle`, Escape cancels.
    static func choose(in host: NSView, title: String, message: String, confirmTitle: String, alternateTitle: String, completion: @escaping (Choice) -> Void) {
        present(ConfirmSheet(title: title, message: message, confirmTitle: confirmTitle, alternateTitle: alternateTitle, destructive: false, completion: completion), in: host)
    }

    private static func present(_ sheet: ConfirmSheet, in host: NSView) {
        // One sheet at a time: What's New gives way.
        WhatsNewSheet.makeRoom(in: host.window)
        sheet.frame = host.bounds
        sheet.autoresizingMask = [.width, .height]
        host.addSubview(sheet)
        shown.add(sheet)
        // The compact card's default keeps the deep accent with white words in dark mode too, as a tactile primary does.
        if sheet.icon != nil, !sheet.isDestructive { sheet.confirm.tint = Brand.Theme.for(host).deepAccent }
        sheet.updateBackdrop()
        sheet.alphaValue = 0
        // A question that interrupts you always eases in and out, even when a key brought it: unlike a menu you call
        // up many times a day, it should never just snap onto the window.
        Tokens.Motion.fadeBackdrop(sheet, entering: true)
        sheet.layoutSubtreeIfNeeded()
        sheet.panel.growsFrom = Tokens.Motion.sheetOrigin
        sheet.panel.present(arrival: .pop)
        Announcement.post(Words.sentences(sheet.header.title.stringValue, sheet.message), priority: .high)
        // The keyboard comes to the sheet, so typing doesn't go on into the page or field behind it.
        if let window = host.window {
            sheet.previousResponder = window.firstResponder
            window.makeFirstResponder(sheet)
        }
        sheet.monitor = EventMonitors.add(matching: .keyDown) { [weak sheet] event in
            guard let sheet, let window = sheet.window, event.window === window else { return event }
            return sheet.handle(event, in: window)
        }
    }

    /// The ones shown that are still around.
    private static let shown = NSHashTable<ConfirmSheet>.weakObjects()

    /// Whether one is up in front of `view`, in its window: the keys are that one's. Key monitors run in no set order,
    /// so a form's or a panel's steps aside for it.
    static func isUp(over view: NSView) -> Bool {
        guard let window = view.window else { return false }
        return shown.allObjects.contains { $0.window === window && !$0.isLeaving && stackOrder(of: view).lexicographicallyPrecedes(stackOrder(of: $0)) }
    }

    /// Where a view is in its window, back to front.
    private static func stackOrder(of view: NSView) -> [Int] {
        guard let parent = view.superview else { return [] }
        return stackOrder(of: parent) + [parent.subviews.firstIndex(of: view) ?? 0]
    }

    /// What a key does while a sheet is up.
    enum KeyAction: Equatable {
        case confirm, cancel
        /// Tab or Shift-Tab: to the sheet's next (or previous) button.
        case moveFocus(backward: Bool)
        /// To the button Tab reached, which presses it.
        case press
        /// Nothing: no key gets past the sheet to the page or window behind it.
        case swallow
        /// On to the app as usual (⌘Q, which asks about quitting itself).
        case pass
    }

    /// Return and Escape answer, Tab moves between its buttons, Space presses the one with the focus ring. A
    /// destructive sheet never confirms on Return: its button takes a click, or Tab to it and Space. `focused` is the
    /// button Tab reached, if any: `confirmFocused` says whether it's the main one.
    static func keyAction(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, characters: String?, destructive: Bool,
                          buttonFocused: Bool, confirmFocused: Bool) -> KeyAction {
        let mods = modifiers.intersection([.command, .option, .control])
        if mods == .command, characters?.lowercased() == "q" { return .pass }
        switch keyCode {
        case 53:
            return .cancel
        case 48:
            return mods.isEmpty ? .moveFocus(backward: modifiers.contains(.shift)) : .swallow
        case 49:
            return mods.isEmpty && buttonFocused ? .press : .swallow
        case 36, 76:
            guard mods.isEmpty else { return .swallow }
            if buttonFocused { return destructive && confirmFocused ? .swallow : .press }
            return destructive ? .swallow : .confirm
        default:
            return .swallow
        }
    }

    /// Every key while it's up goes through here; ⌘W and other shortcuts don't reach the page behind it.
    func handle(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
        guard sheetHasKeyboard, !Self.isUp(over: self) else { return event }
        // Quit's shortcut as it is now: it asks about quitting or, pressed again, means yes.
        if AppDelegate.isQuitKey(event) { return event }
        let focused = (window.firstResponder as? InteractiveView).flatMap { $0.isDescendant(of: panel) && $0.hasKeyboardFocus ? $0 : nil }
        switch Self.keyAction(keyCode: event.keyCode, modifiers: event.modifierFlags, characters: Shortcuts.latinKey(of: event),
                              destructive: isDestructive, buttonFocused: focused != nil, confirmFocused: focused === confirm) {
        case .confirm: finish(.confirm)
        case .cancel: finish(.cancel)
        case .moveFocus(let backward): moveFocus(backward: backward, in: window)
        case .press, .pass: return event
        case .swallow: break
        }
        return nil
    }

    /// Tab and Shift-Tab go round the sheet's own buttons, never out to the page behind. With Full Keyboard Access
    /// off, buttons don't take focus, so there's nowhere to go.
    private func moveFocus(backward: Bool, in window: NSWindow) {
        // In the order they're seen: stacked, the main one on top comes first.
        let stops = buttons.onScreenOrder.filter(\.canBecomeKeyView)
        guard !stops.isEmpty else { return }
        let current = stops.firstIndex { $0 === window.firstResponder }
        let next: Int
        if let current {
            next = (current + (backward ? stops.count - 1 : 1)) % stops.count
        } else {
            next = backward ? stops.count - 1 : 0
        }
        window.makeFirstResponder(stops[next])
    }

    override var acceptsFirstResponder: Bool { true }

    /// Removing an extension deletes its data too, and can't be undone, so it asks first, from Settings and from the
    /// extension's own menu alike.
    static func removeExtension(id: String, name: String?, from profile: Profile, in host: NSView, done: ((Bool) -> Void)? = nil) {
        let title = name.map { name in String(localized: "Remove \(name)?", comment: "Title of the sheet that asks before removing an extension. The placeholder is the extension's name.") }
            ?? String(localized: "Remove this extension?", comment: "Title of the sheet that asks before removing an extension without a name.")
        // Synced with your other Macs (#595): from this Mac only, or from all of them.
        if ICloudSync.shared.syncsExtension(id, in: profile) {
            let sheet = SyncExtensionsHost.removeSheet
            choose(in: host, title: title, message: sheet.message, confirmTitle: sheet.here, alternateTitle: sheet.everywhere) { choice in
                guard choice != .cancel else { done?(false); return }
                ExtensionStore.uninstall(id, from: profile)
                SyncExtensionsHost.shared.removed(id, from: profile, everywhere: choice == .alternate)
                done?(true)
            }
            return
        }
        show(in: host, title: title, message: removalMessage(kind: ExtensionStore.kind(of: id), staysOnThisMac: ExtensionStore.staysOnThisMac(id)),
             confirmTitle: String(localized: "Remove", comment: "Button of the sheet that asks before removing an extension."), destructive: true) { confirmed in
            if confirmed { ExtensionStore.uninstall(id, from: profile) }
            done?(confirmed)
        }
    }

    /// The Chrome Web Store is named only for an extension that came from it.
    static func removalMessage(kind: ExtensionKind, staysOnThisMac: Bool) -> String {
        guard kind == .chromium, !staysOnThisMac else {
            return String(localized: "Its settings and data on this Mac are deleted too.", comment: "Message of the sheet that asks before removing an extension that didn’t come from the Chrome Web Store.")
        }
        return String(localized: "Its settings and data on this Mac are deleted too. You can add it again from the Chrome Web Store.", comment: "Message of the sheet that asks before removing an extension.")
    }

    /// Something that didn't work, said plainly, with one button to acknowledge it.
    static func notice(in host: NSView, title: String, message: String) {
        show(in: host, title: title, message: message, confirmTitle: String(localized: "OK", comment: "Button of a sheet that says something didn't work.")) { _ in }
        (host.subviews.last as? ConfirmSheet)?.cancel.isHidden = true
    }

    /// Cancels each one up in `view`, as Escape does.
    static func cancelAll(in view: NSView) {
        for child in view.subviews {
            guard let sheet = child as? ConfirmSheet else { cancelAll(in: child); continue }
            if !sheet.isLeaving { sheet.finish(.cancel) }
        }
    }

    #if DEBUG
    func debugCancel() { finish(.cancel) }
    func debugConfirm() { finish(.confirm) }
    func debugAlternate() { finish(.alternate) }
    /// The compact card's icon, title and message.
    var debugCompact: (icon: NSImageView, title: NSTextField, message: NSTextField)? { icon.map { ($0, compactTitle, body) } }
    #endif

    private func finish(_ choice: Choice) {
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        giveBackKeyboard()
        let completion = self.completion
        self.completion = { _ in }
        panel.dismiss()
        isLeaving = true
        Tokens.Motion.fadeBackdrop(self, entering: false) { self.removeFromSuperview() }
        completion(choice)
    }

    /// The keyboard goes back where it was, if that's still in the window.
    private func giveBackKeyboard() {
        guard let window, let responder = window.firstResponder as? NSView, responder === self || responder.isDescendant(of: self) else { return }
        var previous = previousResponder as? NSView
        // Typing in a field was in its field editor, which isn't the field's for long: the field itself takes it back.
        if let editor = previous as? NSTextView, editor.isFieldEditor { previous = editor.delegate as? NSView }
        if let view = previous, view.window === window, !view.isDescendant(of: self) {
            window.makeFirstResponder(view)
        } else {
            window.makeFirstResponder(nil)
        }
    }

    /// Taken away without an answer (its host went, or ⌘Q a second time took it down): the key monitor goes with it,
    /// rather than eating keys for a sheet no one can see. Whoever took it away answers for it.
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

    /// The dialog's width: the shared one (the compact card's), the wide one when that fits buttons a row of the shared
    /// one can't, narrower only in a small window. Buttons that fit neither stack.
    private var width: CGFloat {
        let room = bounds.width - Tokens.Space.x6 * 2
        guard icon == nil else { return min(Tokens.Dialog.compactWidth, room) }
        return min(buttons.dialogWidth(), room)
    }

    /// The compact card's corners: concentric with its buttons' corners, `compactInset` in from them.
    static var compactRadius: CGFloat { Tokens.Dialog.compactInset + Tokens.Metric.buttonRadius(height: Tokens.Dialog.compactButtonHeight) }

    private func height(for width: CGFloat) -> CGFloat {
        if icon != nil { return compactFrames(width: width).height }
        let pad = Tokens.Dialog.padding, inner = width - pad * 2
        return pad - header.topSlack(for: inner) + header.height(for: inner) + Tokens.Space.x2 + body.wrappedHeight(inner + Label.inset * 2) + Tokens.Dialog.gap + Tokens.Space.x1
            + buttons.height(for: inner) + pad
    }

    /// The narrowest width at most `width` that wraps `field` to as few lines as `width` does, so its lines come out even.
    private static func balancedWidth(_ field: NSTextField, _ width: CGFloat) -> CGFloat {
        let height = field.wrappedHeight(width)
        var low = width / 2, high = width
        while high - low > 1 {
            let mid = (low + high) / 2
            if field.wrappedHeight(mid) > height { low = mid } else { high = mid }
        }
        return ceil(high)
    }

    /// A sentence that wraps to two lines, broken where the lines come out most even, the second the longer of two
    /// near-equal choices and never a lone word; nil for one line, more than two, or a language without spaces.
    static func twoLines(_ text: String, font: NSFont, room: CGFloat) -> (text: String, width: CGFloat)? {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 3 else { return nil }
        func width(_ line: String) -> CGFloat { ceil((line as NSString).size(withAttributes: [.font: font]).width) }
        guard width(text) > room else { return nil }
        var best: (text: String, width: CGFloat, score: CGFloat)?
        for split in 1..<(words.count - 1) {
            let first = words[..<split].joined(separator: " "), second = words[split...].joined(separator: " ")
            let a = width(first), b = width(second)
            guard a <= room, b <= room else { continue }
            let score = max(a, b) + (a > b ? (a - b) / 4 : 0)
            if best.map({ score < $0.score }) ?? true { best = (first + "\n" + second, max(a, b), score) }
        }
        return best.map { ($0.text, $0.width) }
    }

    /// The box of `image`'s opaque art as shares of its square (top-left origin), read off its pixels drawn at the
    /// card's size on a 2x screen: an app icon's art sits inside a clear margin of its own.
    static func inkShare(of image: NSImage) -> NSRect {
        let px = Int(Tokens.Dialog.appIconInkSide * 1.25 * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return NSRect(x: 0, y: 0, width: 1, height: 1) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData else { return NSRect(x: 0, y: 0, width: 1, height: 1) }
        var minX = px, maxX = -1, minY = px, maxY = -1
        for y in 0..<px { for x in 0..<px where data[y * rep.bytesPerRow + x * 4 + 3] >= 128 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxY >= minY else { return NSRect(x: 0, y: 0, width: 1, height: 1) }
        let side = CGFloat(px)
        return NSRect(x: CGFloat(minX) / side, y: CGFloat(minY) / side, width: CGFloat(maxX - minX + 1) / side, height: CGFloat(maxY - minY + 1) / side)
    }

    /// Where the compact card's parts go, and its height: the icon's ink, the text's sides and the buttons' edges all
    /// `compactInset` from the card's.
    private func compactFrames(width: CGFloat) -> (icon: NSRect, title: NSRect, message: NSRect, buttons: NSRect, height: CGFloat) {
        Self.compactLayout(width: width, iconInk: iconInk, title: compactTitle, body: body, message: message,
                           buttonsHeight: buttons.height(for: width - Tokens.Dialog.compactInset * 2))
    }

    /// The compact card's layout for any card in its style (quitting, the note after an update): `message` as
    /// written, set into `body` broken into even lines.
    static func compactLayout(width: CGFloat, iconInk: NSRect, title compactTitle: NSTextField, body: NSTextField, message: String,
                              buttonsHeight: CGFloat = Tokens.Dialog.compactButtonHeight)
        -> (icon: NSRect, title: NSRect, message: NSRect, buttons: NSRect, height: CGFloat) {
        let inset = Tokens.Dialog.compactInset, ink = Tokens.Dialog.appIconInkSide
        // The frame grows by the icon's clear margin, so its art, not its frame, is `ink` tall, `inset` down and centered.
        let side = ink / iconInk.height
        let iconFrame = NSRect(x: width / 2 - iconInk.midX * side, y: inset - iconInk.minY * side, width: side, height: side)
        let room = width - inset * 2 + Label.inset * 2
        func centered(_ field: NSTextField, at y: CGFloat) -> NSRect {
            let w = Self.balancedWidth(field, room)
            return NSRect(x: round((width - w) / 2), y: y, width: w, height: field.wrappedHeight(w))
        }
        let font = compactTitle.font ?? Tokens.Dialog.compactTitleFont()
        let capsTop = inset + ink + Tokens.Dialog.compactIconGap
        // On half points: the field draws its caps a point and a half above where its font's metrics put them.
        func half(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }
        let title = centered(compactTitle, at: half(capsTop - (font.ascender - font.capHeight) + 1.5))
        let messageFont = body.font ?? Tokens.Dialog.compactTextFont()
        let lines = Self.twoLines(message, font: messageFont, room: room - Label.inset * 2)
        if body.stringValue != lines?.text ?? message { body.stringValue = lines?.text ?? message }
        // The message's caps a step under the title's descenders, by ink rather than line boxes.
        let titleDescent = title.minY + font.ascender - font.descender
        // Measured from the title's descender line to the message's caps by their metrics, as drawn.
        var message = centered(body, at: half(titleDescent + Tokens.Dialog.compactTitleGap - (messageFont.ascender - messageFont.capHeight)))
        if let lines {
            // As narrow as the longer line, give or take the cell's own rounding.
            let twoLines = body.wrappedHeight(room)
            var w = lines.width + Label.inset * 2
            while w < room, body.wrappedHeight(w) > twoLines { w += 1 }
            message = NSRect(x: round((width - w) / 2), y: message.minY, width: w, height: body.wrappedHeight(w))
        }
        // Measured from the last line's descenders, not its line box, so the gap reads as set.
        let lastBaseline = message.maxY - (NSLayoutManager().defaultLineHeight(for: messageFont) - messageFont.ascender)
        // Drawn descenders end half a point below the descender line.
        let buttonsY = half(lastBaseline - messageFont.descender + Tokens.Dialog.compactTextGap - 0.5)
        let buttons = NSRect(x: inset, y: buttonsY, width: width - inset * 2, height: buttonsHeight)
        return (iconFrame, title, message, buttons, buttons.maxY + inset)
    }

    override func layout() {
        super.layout()
        let height = height(for: width)
        panel.frame = NSRect(x: round((bounds.width - width) / 2), y: round((bounds.height - height) / 2.4), width: width, height: height)
    }

    private func layoutPanel() {
        if let icon {
            let frames = compactFrames(width: panel.bounds.width)
            icon.frame = frames.icon
            compactTitle.frame = frames.title
            body.frame = frames.message
            buttons.frame = frames.buttons
            return
        }
        let pad = Tokens.Dialog.padding
        let inner = panel.bounds.width - pad * 2
        // The title's caps, not its line, as far from the top as the buttons are from the foot.
        header.frame = NSRect(x: pad, y: pad - header.topSlack(for: inner), width: inner, height: header.height(for: inner))
        // Set out by the label inset, so its first letter lines up with the title's.
        body.frame = NSRect(x: pad - Label.inset, y: header.frame.maxY + Tokens.Space.x2, width: inner + Label.inset * 2, height: body.wrappedHeight(inner + Label.inset * 2))
        let buttonsHeight = buttons.height(for: inner)
        buttons.frame = NSRect(x: pad, y: panel.bounds.height - pad - buttonsHeight, width: inner, height: buttonsHeight)
    }
}

extension NSWindow {
    /// Tab in a sheet: on to the next of `views` that takes the keyboard, round and round, or back to the one before.
    func moveFocus(among views: [NSView], backward: Bool) {
        let stops = views.filter(\.canBecomeKeyView)
        guard !stops.isEmpty else { return }
        // A field being typed in has the keyboard through its editor.
        var responder = firstResponder as? NSView
        if let editor = responder as? NSTextView, editor.isFieldEditor { responder = editor.delegate as? NSView }
        let current = stops.firstIndex { $0 === responder }
        let next = current.map { ($0 + (backward ? stops.count - 1 : 1)) % stops.count } ?? (backward ? stops.count - 1 : 0)
        makeFirstResponder(stops[next])
    }
}

extension NSView {
    /// Whether this sheet has the window's keys. Over a page of a browser window (Settings), it leaves them to whatever
    /// has the keyboard outside that page: the new tab bar, the sidebar, the page beside it. A view around the page has
    /// it when nothing does, as after a rename in the sidebar.
    var sheetHasKeyboard: Bool {
        guard let page = sequence(first: self, next: { $0.superview }).first(where: { $0 is PageCardView }),
              let responder = window?.firstResponder as? NSView else { return true }
        return responder.isDescendant(of: page) || page.isDescendant(of: responder)
    }

    /// A click on the sheet or around it brings the keyboard back from outside the page.
    func takeSheetKeyboard() {
        if !sheetHasKeyboard { window?.makeFirstResponder(self) }
    }
}
