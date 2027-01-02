import AppKit

protocol SidebarDelegate: SidebarListDelegate {
    func sidebarOpenCommandBar()
    func sidebarSwitchSpace(_ id: UUID)
    /// The + at the bottom: what it can add.
    func sidebarAddMenu() -> [MenuPanel.Entry]
    /// Right-click on the sidebar where there's no row or button of its own.
    func sidebarBlankMenu() -> [MenuPanel.Entry]
    /// A double-click on the empty space among the tabs (`SidebarView.doubleClickOpensNewTab`).
    func sidebarDoubleClickedBlank()
    func sidebarShowDownloads(from view: NSView)
    /// The Zigzag Mini button beside Downloads: the open Minis (#304).
    func sidebarShowMinis(from view: NSView)
    func sidebarSpaceMenu(for id: UUID) -> NSMenu?
}

/// The address at the top of the sidebar. Shows the site, or the full address (`AddressOptions`); clicking opens the
/// command bar.
final class AddressView: InteractiveView {
    /// In the bar above the page, on the page's own color: a page's neutral field rather than the frame's wash.
    var isOnPage = false { didSet { if isOnPage != oldValue { stateDidChange(animated: false); needsLayout = true } } }
    private let label = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textSecondary)
    private var sizeObserver: NSObjectProtocol?
    private var optionsObserver: NSObjectProtocol?
    isolated deinit { [sizeObserver, optionsObserver].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver) }
    private let lock = NSImageView()
    /// Shows while the page uses the camera or microphone; click for options.
    /// Buttons inside the field: the same size, the same gap all round, corners that follow the field's.
    static var buttonSide: CGFloat { Tokens.Sidebar.addressButton }
    static var buttonInset: CGFloat { (Tokens.Sidebar.addressHeight - buttonSide) / 2 }
    static func button(_ symbol: String, toolTip: String) -> IconButton {
        IconButton(symbol: symbol, size: buttonSide, symbolSize: Tokens.Sidebar.addressGlyph, toolTip: toolTip)
    }
    /// In the field, buttons are squares `fieldInset` from the field's rim on every side, `fieldGap` apart, so two
    /// pressed ones never merge.
    static let fieldInset = Tokens.Space.x1
    static let fieldGap: CGFloat = 2
    static var fieldSide: CGFloat { Tokens.Sidebar.addressHeight - fieldInset * 2 }
    /// From the field's end to Site Controls' middle, where reload stands above it.
    static var siteControlsCenterFromEnd: CGFloat { fieldInset + fieldSide / 2 }

    /// One button per device the page is using, each a toggle: pressed while the page has it, a slash while it's
    /// muted. A click mutes or picks it up again without ending the call.
    let cameraButton = AddressView.button("video.fill", toolTip: String(localized: "Camera", comment: "Tooltip of the address bar's camera button, which shows while a page uses the camera."))
    let microphoneButton = AddressView.button("mic.fill", toolTip: String(localized: "Microphone", comment: "Tooltip of the address bar's microphone button, which shows while a page uses the microphone."))
    /// Shown on articles: turns Reader on and off.
    let readerButton = AddressView.button("doc.plaintext", toolTip: String(localized: "Show Reader", comment: "Tooltip of the address bar's Reader button."))
    /// Shown on pages in another language, in the accent while translating, pressed while translated: opens the
    /// translate menu.
    let translateButton = AddressView.button("translate", toolTip: String(localized: "Translate", comment: "Action in the site panel: translates the page."))

    func setTranslation(available: Bool, translated: Bool, translating: Bool = false) {
        wantsTranslate = available || translated || translating
        isTranslating = translating
        translateButton.isSelected = translated
        translateButton.tint = translating ? accent : Tokens.Color.icon
        translateButton.toolTip = translating ? String(localized: "Translating Page…", comment: "Tooltip of the address bar's translate button while the page is being translated.")
            : translated ? String(localized: "Translated", comment: "Tooltip of the address bar's translate button on a translated page.")
            : String(localized: "Translate", comment: "Action in the site panel: translates the page.")
        reflow(animated: true)
    }

    /// A device shows only while the page is capturing it — a blocked device never gets that far, so there is nothing
    /// to show a blocked state on. The slash is the universal sign for off: the page muted it, and one click picks it
    /// back up.
    func setCapture(camera: Bool, microphone: Bool, cameraMuted: Bool = false, microphoneMuted: Bool = false) {
        wantsCamera = camera
        wantsMicrophone = microphone
        cameraButton.symbol = cameraMuted ? "video.slash" : "video.fill"
        microphoneButton.symbol = microphoneMuted ? "mic.slash" : "mic.fill"
        cameraButton.isSelected = camera && !cameraMuted
        microphoneButton.isSelected = microphone && !microphoneMuted
        // Orange is the colour of a page using the hardware, whether or not it's muted: it's still holding the device.
        cameraButton.tint = .systemOrange
        microphoneButton.tint = .systemOrange
        cameraButton.toolTip = cameraMuted
            ? String(localized: "Camera Muted", comment: "Tooltip of the address bar's camera button while the page's camera is muted: clicking turns it back on.")
            : String(localized: "Camera", comment: "Tooltip of the address bar's camera button, which shows while a page uses the camera; clicking mutes it.")
        microphoneButton.toolTip = microphoneMuted
            ? String(localized: "Microphone Muted", comment: "Tooltip of the address bar's microphone button while the page's microphone is muted: clicking turns it back on.")
            : String(localized: "Microphone", comment: "Tooltip of the address bar's microphone button, which shows while a page uses the microphone; clicking mutes it.")
        reflow(animated: true)
    }

    /// Everything about this page, at the field's right end: always there, even on a new tab.
    let siteControlsButton = AddressView.button("slider.horizontal.3", toolTip: String(localized: "Site Controls", comment: "Name of the button by the address that opens the site panel: its tooltip and VoiceOver name."))
    private var siteControlsBadge: BadgeView?

    /// The star at the field's right end (#326): outline while the page isn't pinned, filled while it is. A click pins
    /// it into the space you're in; ⇧-click asks where.
    let saveButton = AddressView.button("star", toolTip: String(localized: "Pin Page", comment: "Tooltip of the address bar's star button: pins the page you're on, and with ⇧ held, asks where."))
    /// What the star shows: filled and accent for a page that's pinned, outline for one that isn't.
    private(set) var isSaved = false
    /// Whether the page can be pinned at all (a new tab has no address).
    private(set) var canSave = false

    /// Whether the star is offered for a tab: a page with something to pin, in a window that keeps pins (#442).
    /// The same rule the save path uses, so the star, ⌘D and the menus can't disagree. A pinned tab can always unpin.
    static func canSave(for tab: Tab?) -> Bool {
        guard let tab, !tab.isPrivate else { return false }
        return tab.bookmarkID != nil || SavePath.Page(tab: tab) != nil
    }

    /// The star's state for the page in the field. A page that isn't pinned, or is a private window's, keeps the star.
    func setSaved(_ saved: Bool, canSave: Bool) {
        guard isSaved != saved || self.canSave != canSave else { return }
        isSaved = saved
        self.canSave = canSave
        saveButton.symbol = saved ? "star.fill" : "star"
        saveButton.tint = saved ? accent : Tokens.Color.icon
        saveButton.isEnabled = canSave
        // Nothing to pin, nothing to offer: the star goes rather than sitting greyed out (#442).
        saveButton.isHidden = !canSave
        saveButton.toolTip = saved
            ? String(localized: "Pinned", comment: "Tooltip of the address bar's star button for a page that's pinned: it says the page is pinned.")
            : String(localized: "Pin Page", comment: "Tooltip of the address bar's star button: pins the page you're on, and with ⇧ held, asks where.")
        reflow(animated: true)
    }

    private var isTranslating = false
    private var themeToken: SignalToken?
    /// The space whose page it shows beside the window's own, mid-swipe; nil for the window's.
    var space: UUID? { didSet { if space != oldValue { followTheme() } } }
    private var accent: NSColor {
        (space.flatMap { Library.shared.space($0) }.map { Brand.Theme.of($0) } ?? Brand.Theme.for(self)).accent
    }

    /// A pinned page's star and the translate button at work take the space's color again.
    func followTheme() {
        if isSaved { saveButton.tint = accent }
        if isTranslating { translateButton.tint = accent }
    }

    /// Whether the star is in sight: always, or with Star in the address on On hover, for a pinned page and while the
    /// pointer is on the address or the keyboard's focus on the star.
    var showsStar: Bool { !AddressOptions.starOnHover || isSaved || isHovered || saveButton.hasKeyboardFocus }

    private func refreshStar() {
        guard !starInPill, saveButton.hidesGlyph == showsStar else { return }
        reflow(animated: false)
    }

    /// The dot on Site Controls while an extension can't work until you do something.
    func setSiteControls(needsAttention: Bool) {
        guard needsAttention != (siteControlsBadge != nil) else { return }
        siteControlsBadge?.removeFromSuperview()
        siteControlsBadge = nil
        guard needsAttention else { return }
        let badge = BadgeView(text: "!", attention: true)
        siteControlsButton.addSubview(badge)
        siteControlsBadge = badge
    }

    /// An extension pinned to the address, as its button should look now.
    struct Pin {
        let id: String
        var image: NSImage?
        var label: String
        /// A short count or word in the corner.
        var badge = ""
        var needsAttention = false
        /// Its popup is open in this window.
        var isActive = false
        var action: (IconButton) -> Void
        var menu: () -> NSMenu?
    }

    /// A pin's button lives as long as the pin: updates change it in place, so nothing flickers and a popup opened
    /// from it stays where it is.
    private final class PinEntry {
        let button: IconButton
        var badge: BadgeView?
        var pin: Pin
        init(pin: Pin, button: IconButton) {
            self.pin = pin
            self.button = button
        }
    }
    private var pinEntries: [PinEntry] = []
    /// The pins showing now, left to right. Past the three, the rest wait behind the overflow button.
    private(set) var visiblePinIDs: [String] = []
    /// Pins past the bar's three, left to right, as the store gives them.
    private var overflowPins: [Pin] = []
    /// Every pin behind the overflow button now, left to right: past the three, and with them those with no room.
    private(set) var hiddenPins: [Pin] = []
    var hiddenPinIDs: [String] { hiddenPins.map(\.id) }
    /// After the pins while more are pinned than the bar shows (#596): opens a menu of the rest.
    let overflowButton = AddressView.button("chevron.right.2", toolTip: String(localized: "More Extensions", comment: "Tooltip and VoiceOver name of the address bar's » button, shown when more extensions are pinned than fit there: opens a menu of the rest."))
    private var overflowBadge: BadgeView?
    /// Whether the overflow button wears the attention dot: a pin behind it can't work until you do something.
    var overflowNeedsAttention: Bool { overflowBadge != nil }
    /// Manage Extensions… at the bottom of the overflow menu.
    var onManageExtensions: (() -> Void)?

    /// Pinned buttons moved, or some started or stopped showing.
    var onPinsMoved: (() -> Void)?
    /// Turned light or dark, with its window or with the bar above the page it moved into.
    var onAppearanceChanged: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChanged?()
    }

    func pinButton(for id: String) -> IconButton? { pinEntries.first { $0.pin.id == id }?.button }

    /// While above 0, what changes is put in place at once, with nothing gliding or popping in.
    private var placesAtOnce = 0
    func atOnce(_ body: () -> Void) {
        placesAtOnce += 1
        defer { placesAtOnce -= 1 }
        body()
    }

    /// The pins as they are now, left to right; `hidden`: those past the bar's three, also left to right.
    func setPins(_ pins: [Pin], hidden: [Pin] = [], animated: Bool) {
        // An id twice (a pins list in defaults edited by hand or left by an older build) is one button: two trapped below.
        var seen = Set<String>()
        let pins = pins.filter { seen.insert($0.id).inserted }
        // Mid-drag, what a button says still changes at once; which buttons there are waits for the drop.
        if pinDrag != nil {
            for pin in pins { if let entry = pinEntries.first(where: { $0.pin.id == pin.id }) { update(entry, to: pin) } }
            pendingPins = (pins, hidden, animated)
            return
        }
        // No extension pinned, before or after: nothing moves.
        if pins.isEmpty, pinEntries.isEmpty, hidden.isEmpty, overflowPins.isEmpty { return }
        let animated = animated && placesAtOnce == 0
        overflowPins = hidden
        let kept = Set(pins.map(\.id))
        for gone in pinEntries where !kept.contains(gone.pin.id) { takeAway(gone.button, animated: animated, removing: true) }
        let existing = Dictionary(uniqueKeysWithValues: pinEntries.map { ($0.pin.id, $0) })
        pinEntries = pins.map { pin in
            let entry = existing[pin.id] ?? makeEntry(pin)
            update(entry, to: pin)
            return entry
        }
        reflow(animated: animated)
    }

    private func makeEntry(_ pin: Pin) -> PinEntry {
        let button = AddressView.button("puzzlepiece.extension", toolTip: pin.label)
        button.isHidden = true
        let entry = PinEntry(pin: pin, button: button)
        button.onClick = { [weak entry, weak button] _ in if let entry, let button { entry.pin.action(button) } }
        button.onRightClick = { [weak entry] _ in entry?.pin.menu() }
        button.dragsHorizontally = true
        // AppKit can move the window while the top bar is already carrying the pin (#1105).
        button.guardTitleBand()
        // A site's icon's size, in the middle, so it reads as big as Reader's and Site Controls' glyphs beside it.
        button.imageSide = Tokens.Sidebar.addressIcon
        addSubview(button)
        return entry
    }

    private func update(_ entry: PinEntry, to pin: Pin) {
        entry.pin = pin
        let button = entry.button
        button.image = pin.image
        button.isSelected = pin.isActive
        button.toolTip = pin.needsAttention ? String(localized: "\(pin.label): needs attention", comment: "Tooltip of an extension's button in the site panel when the extension asks for attention. The name is the extension's.") : pin.label
        // VoiceOver reads the extension's name, then what its badge says.
        button.setAccessibilityLabel(pin.label)
        button.setAccessibilityValue(pin.needsAttention ? String(localized: "Needs attention", comment: "VoiceOver value of an extension's button in the site panel when the extension asks for attention.") : pin.badge.isEmpty ? nil : pin.badge)
        let text = pin.needsAttention ? "!" : pin.badge
        if text.isEmpty {
            entry.badge?.removeFromSuperview()
            entry.badge = nil
        } else if let badge = entry.badge {
            badge.update(text: text, attention: pin.needsAttention)
        } else {
            // The count in the button's bottom-right corner, over the icon's, inside the button.
            let badge = BadgeView(text: text, attention: pin.needsAttention)
            button.addSubview(badge)
            entry.badge = badge
        }
    }

    /// How many of `count` pins can show when `otherButtons` share the end of a field with `room` for text and
    /// buttons: the site's name keeps its minimum, and every button takes its width and a gap.
    /// `text`: full width of the site name or prompt; pins hide before it truncates. Nil for buttons alone (`buttonsOnly`).
    static func pinsThatFit(count: Int, otherButtons: Int, room: CGFloat, text: CGFloat? = 0) -> Int {
        let site = text.map { max(Tokens.Sidebar.addressMinText, ceil($0)) } ?? 0
        let spare = room - site - CGFloat(otherButtons) * pinStep
        return max(0, min(count, Int(floor(spare / pinStep))))
    }

    /// From one button in the field to the next.
    private static let pinStep = buttonSide + 2

    // MARK: Reordering pins

    /// The showing pins in the order they were dropped in.
    var onPinsReordered: (([String]) -> Void)?
    /// A pinned button was picked up.
    var onPinDragBegan: (() -> Void)?

    /// A pin being carried along the field: the showing pins when it was picked up, its copy (none outside a window),
    /// and the gap it would drop into (nil: off the field).
    private struct PinDrag {
        let entry: PinEntry
        let order: [PinEntry]
        let from: Int
        let copy: CarriedCopy?
        var slot: Int?
    }
    private var pinDrag: PinDrag?
    private var pendingPins: (pins: [Pin], hidden: [Pin], animated: Bool)?
    /// Where a carried pin would go, between two others: the space icons' line, at the field's buttons' size.
    private let pinDropLine: ColorView = {
        let line = ColorView()
        line.wantsLayer = true
        line.layer?.cornerRadius = 1
        line.isHidden = true
        return line
    }()

    private var showingEntries: [PinEntry] { Array(pinEntries.suffix(visiblePinIDs.count)) }

    /// Picks a pin up, as a space icon is: it stays in its place, faint, a see-through copy follows the pointer, and a
    /// line between two pins shows where it would go. Let go on the field, it moves there; off it, or with Esc, it
    /// goes back.
    private func dragPin(_ entry: PinEntry, event: NSEvent) -> Bool {
        guard let window, beginPinDrag(entry.pin.id, at: event.locationInWindow) else { return false }
        CarriedCopy.carry(in: window, moved: { self.movePinDrag(to: $0.locationInWindow) }) { released in
            self.endPinDrag(drop: released != nil)
        }
        return true
    }

    /// Picks up a showing pin, the pointer at `point` in the window.
    @discardableResult
    func beginPinDrag(_ id: String, at point: NSPoint) -> Bool {
        let order = showingEntries
        guard pinDrag == nil, order.count > 1, let from = order.firstIndex(where: { $0.pin.id == id }) else { return false }
        let entry = order[from]
        onPinDragBegan?()
        let button = entry.button
        var copy: CarriedCopy?
        if let window {
            copy = CarriedCopy(of: button, picture: CarriedCopy.picture(of: button), grabbedAt: window.convertPoint(toScreen: point),
                               ground: Tokens.Color.panelBackground, radius: button.radius)
        }
        button.isPressed = false
        button.isHovered = false
        button.alphaValue = CarriedCopy.faint
        copy?.lift()
        pinDrag = PinDrag(entry: entry, order: order, from: from, copy: copy, slot: nil)
        return true
    }

    /// Whether a pointer at this window point is on the field: anywhere along it, a little above and below it too;
    /// past either end of the pins is the first or last place.
    private func isOnField(_ point: NSPoint) -> Bool {
        bounds.insetBy(dx: 0, dy: -Tokens.Space.x2).contains(convert(point, from: nil))
    }

    /// The copy follows the pointer; nothing in the field moves, only the line shows where the pin would go.
    func movePinDrag(to point: NSPoint) {
        guard var drag = pinDrag else { return }
        if let window { drag.copy?.follow(window.convertPoint(toScreen: point)) }
        drag.slot = isOnField(point) ? SpaceReorder.slot(at: convert(point, from: nil).x, middles: drag.order.map(\.button.frame.midX)) : nil
        pinDrag = drag
        let from = drag.from
        placePinDropLine(drag.slot.flatMap { SpaceReorder.destination(slot: $0, from: from) == nil ? nil : $0 }, among: drag.order)
    }

    /// Where the drag would drop the pin now; nil where it would stay.
    var pinDropDestination: Int? {
        guard let drag = pinDrag, let slot = drag.slot else { return nil }
        return SpaceReorder.destination(slot: slot, from: drag.from)
    }

    /// The line in the gap before pin `slot` (after the last for the end); nil hides it.
    private func placePinDropLine(_ slot: Int?, among order: [PinEntry]) {
        guard let slot, let first = order.first?.button, let last = order.last?.button else { pinDropLine.isHidden = true; return }
        // The middle of the gap between two buttons.
        let x = slot < order.count ? order[slot].button.frame.minX - 1 : last.frame.maxX + 1
        let width: CGFloat = 2, height = max(Tokens.Space.x2, first.frame.height - 12)
        if pinDropLine.superview == nil { addSubview(pinDropLine) }
        pinDropLine.color = Brand.Theme.for(self).accent
        Tokens.Motion.withoutAnimation {
            pinDropLine.frame = NSRect(x: x - width / 2, y: first.frame.midY - height / 2, width: width, height: height)
        }
        pinDropLine.isHidden = false
    }

    /// Lets go: dropped on the field (`drop`) the pin moves to the gap the line showed and the copy lands in its new
    /// place; called off, it lands back where it was.
    func endPinDrag(drop: Bool) {
        guard let drag = pinDrag else { return }
        let to = drop ? pinDropDestination : nil
        pinDrag = nil
        placePinDropLine(nil, among: [])
        var order = drag.order
        if let to {
            order.remove(at: drag.from)
            order.insert(drag.entry, at: to)
            pinEntries = pinEntries.dropLast(order.count) + order
        }
        let dropped = order.map(\.pin.id)
        // What waited for the drop lands now, in the dropped order, whatever the store goes on to say.
        if let pending = pendingPins {
            pendingPins = nil
            let ids = ExtensionPins(ids: pending.pins.map(\.id)).reordered(visible: dropped).ids
            setPins(ids.compactMap { id in pending.pins.first { $0.id == id } }, hidden: pending.hidden, animated: pending.animated)
        }
        if to != nil { onPinsReordered?(dropped) }
        reflow(animated: true)
        let button = drag.entry.button
        button.alphaValue = 1
        if let copy = drag.copy {
            copy.land(on: button.superview === self && !button.isHidden ? button : nil)
        }
    }

    #if DEBUG
    /// pindump <path>: every view in the field, one a line, to check that each pin has one button and nothing is left over.
    func debugDump(to path: String) {
        let pins = Dictionary(uniqueKeysWithValues: pinEntries.map { (ObjectIdentifier($0.button), $0.pin.id) })
        var lines = ["visible \(visiblePinIDs.joined(separator: ",")) entries \(pinEntries.count) dragging \(pinDrag != nil)"]
        for view in subviews {
            let name = pins[ObjectIdentifier(view)].map { "pin \($0)" } ?? String(describing: type(of: view))
            lines.append("\(name) frame=\(view.frame) hidden=\(view.isHidden) alpha=\(view.alphaValue) opacity=\(view.layer?.opacity ?? -1) anims=\(view.layer?.animationKeys() ?? [])")
        }
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// pindrag begin <id> | move <x> [y] (window points, top-left; y defaults to the field's middle) | drop | cancel:
    /// the drag a pointer would make, through the same steps.
    func debugPinDrag(_ arg: String) {
        guard let window else { return }
        let f = arg.split(separator: " ").map(String.init)
        let middle = convert(NSPoint(x: 0, y: bounds.midY), to: nil).y
        switch f.first {
        case "begin":
            guard f.count >= 2, let button = pinButton(for: f[1]) else { return }
            _ = beginPinDrag(f[1], at: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil))
        case "move":
            guard f.count >= 2, let x = Double(f[1]) else { return }
            let y = f.count >= 3 ? Double(f[2]).map { window.frame.height - $0 } ?? middle : middle
            movePinDrag(to: NSPoint(x: x, y: y))
        case "drop": endPinDrag(drop: true)
        case "cancel": endPinDrag(drop: false)
        default: break
        }
    }
    #endif

    /// Moves a showing pin one place, as a drag does: Move Left and Move Right, by menu or VoiceOver.
    func movePin(_ id: String, by offset: Int) {
        var order = visiblePinIDs
        guard let from = order.firstIndex(of: id), order.indices.contains(from + offset) else { return }
        order.swapAt(from, from + offset)
        onPinsReordered?(order)
    }

    /// Named for VoiceOver, as the space dots are.
    private func updatePinControls(_ showing: [PinEntry]) {
        for entry in pinEntries { entry.button.onDragStart = nil; entry.button.setAccessibilityCustomActions(nil) }
        guard showing.count > 1 else { return }
        for (index, entry) in showing.enumerated() {
            entry.button.onDragStart = { [weak self, weak entry] event in
                guard let self, let entry else { return false }
                return self.dragPin(entry, event: event)
            }
            entry.button.dragsByTouch = true
            let id = entry.pin.id
            var actions: [NSAccessibilityCustomAction] = []
            if index > 0 { actions.append(moveAction(id, by: -1)) }
            if index < showing.count - 1 { actions.append(moveAction(id, by: 1)) }
            entry.button.setAccessibilityCustomActions(actions)
        }
    }

    private func moveAction(_ id: String, by offset: Int) -> NSAccessibilityCustomAction {
        NSAccessibilityCustomAction(name: offset < 0 ? Self.moveLeftTitle : Self.moveRightTitle) { [weak self] in
            MainActor.assumeIsolated { self?.movePin(id, by: offset) }
            return true
        }
    }

    /// The pins with no button in the bar, each opening as its button does, then Manage Extensions.
    func overflowEntries() -> [MenuPanel.Entry] {
        var entries: [MenuPanel.Entry] = hiddenPins.map { pin in
            let badge: (text: String, attention: Bool)? = pin.needsAttention ? ("!", true) : pin.badge.isEmpty ? nil : (pin.badge, false)
            return .item(MenuPanel.Item(title: pin.label, image: pin.image, symbol: pin.image == nil ? "puzzlepiece.extension" : nil, badge: badge) { [weak self] in
                guard let self else { return }
                pin.action(self.overflowButton)
            })
        }
        entries.append(.separator)
        entries.append(.item(MenuPanel.Item(title: String(localized: "Manage Extensions…", comment: "Item at the bottom of the extensions menu: opens Settings › Extensions."),
                                            symbol: "puzzlepiece.extension") { [weak self] in self?.onManageExtensions?() }))
        return entries
    }

    /// Opens the overflow menu under its button; clicked again while it's open, closes it.
    func showOverflowMenu() {
        if let open = MenuPanel.current, open.anchor === overflowButton { open.close(); return }
        guard !hiddenPins.isEmpty else { return }
        overflowButton.isSelected = true
        MenuPanel.show(overflowEntries(), from: overflowButton) { [weak self] in self?.overflowButton.isSelected = false }
    }

    /// The attention dot on the overflow button, as on a pin's.
    private func setOverflow(needsAttention: Bool) {
        guard needsAttention != (overflowBadge != nil) else { return }
        overflowBadge?.removeFromSuperview()
        overflowBadge = nil
        guard needsAttention else { return }
        let badge = BadgeView(text: "!", attention: true)
        overflowButton.addSubview(badge)
        overflowBadge = badge
    }

    /// The same words as the space icons' actions.
    static let moveLeftTitle = String(localized: "Move Left", comment: "Item in the menu of an extension pinned to the address bar, and VoiceOver action on its button there: moves it one place to the left.")
    static let moveRightTitle = String(localized: "Move Right", comment: "Item in the menu of an extension pinned to the address bar, and VoiceOver action on its button there: moves it one place to the right.")

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = Tokens.Sidebar.addressRadius
        layer?.cornerCurve = .continuous
        // Settings › Sidebar › Sidebar size: the host at the new size, the field the new height (its holder lays it).
        sizeObserver = NotificationCenter.default.addObserver(forName: Tokens.Sidebar.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.label.font = Tokens.Font.sidebarRow()
                self.needsLayout = true
            }
        }
        optionsObserver = NotificationCenter.default.addObserver(forName: AddressOptions.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.show(url: self.page.url, notSecure: self.page.notSecure)
                self.reflow(animated: false)
            }
        }
        themeToken = Brand.themeChanged.observe { [weak self] in self?.followTheme() }
        // Keyboard focus: the accent ring, as a field's.
        lock.imageScaling = .scaleNone
        lock.contentTintColor = Tokens.Color.textTertiary
        addSubview(lock)
        // Set with each name (`lineBreak(forName:)`): a long host never loses the end that says whose site it is.
        label.lineBreakMode = .byTruncatingHead
        addSubview(label)
        cameraButton.isHidden = true
        microphoneButton.isHidden = true
        addSubview(cameraButton)
        addSubview(microphoneButton)
        readerButton.isHidden = true
        addSubview(readerButton)
        translateButton.isHidden = true
        addSubview(translateButton)
        saveButton.tint = Tokens.Color.icon
        // Two points smaller: the star's ink then matches Site Controls' beside it.
        saveButton.symbolSize = Tokens.Sidebar.addressGlyph - 2
        saveButton.isHidden = true
        saveButton.keyboardFocusChanged = { [weak self] _ in
            self?.refreshStar()
            (self?.saveButton.superview as? PaneAddressView)?.refreshPin()
        }
        addSubview(saveButton)
        overflowButton.isHidden = true
        overflowButton.onClick = { [weak self] _ in self?.showOverflowMenu() }
        addSubview(overflowButton)
        addSubview(siteControlsButton)
        _ = drop
        onDragStart = { [weak self] event in self?.drop.startDrag(event) ?? false }
        setAccessibilityRole(.button)
        setAccessibilityHelp(String(localized: "Opens the command bar", comment: "Accessibility help of the address in the sidebar."))
        // Named before its first page loads: the new tab title.
        setAccessibilityLabel(Self.prompt)
    }

    required init?(coder: NSCoder) { fatalError() }


    // MARK: Dropping a link or words (#182)

    /// Where a link, an address or words dropped on the field go (`AddressDrop`).
    private(set) lazy var drop = AddressDrop(self)
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { drop.entered(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { drop.exited() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { drop.perform(sender) }

    func setReader(available: Bool, active: Bool) {
        wantsReader = available || active
        // A toggle: pressed while Reader is on. How it reads is chosen from the page's own Aa button.
        readerButton.isSelected = active
        let title = active ? String(localized: "Hide Reader", comment: "Menu bar item: closes Reader.")
            : String(localized: "Show Reader", comment: "Tooltip of the address bar's Reader button.")
        readerButton.toolTip = Shortcuts.tooltip(title, for: #selector(BrowserWindowController.toggleReader(_:)))
        reflow(animated: true)
    }

    /// The site's name as the address shows it: without "www.", with a port that isn't the usual one, so
    /// "accounts.google.com:81" never reads as Google's own.
    static func site(_ host: String, port: Int?, scheme: String?) -> String {
        let name = host.withoutWWW
        let usual = scheme == "https" ? 443 : scheme == "http" ? 80 : nil
        guard let port, port != usual else { return name }
        return "\(name):\(port)"
    }

    /// The page's name as the address shows it: its site, or what a page with no site is (History, an extension's
    /// own page, a file). Empty for a blank page.
    static func name(of url: URL?) -> String {
        if #available(macOS 15.4, *), let ext = ExtensionCenter.webExtension(ofPage: url) {
            // An extension's own page (its settings) is named after the extension, not its random address.
            return ext.displayName ?? String(localized: "Extension", comment: "The address bar's name for an extension's own page, when the extension has no name.")
        } else if let source = FilePages.source(of: url) {
            // A file in one of Zigzag's viewers is named as the file itself would be.
            return name(of: source)
        } else if HistoryPage.isHistory(url) {
            return String(localized: "History", comment: "The address bar's name for Zigzag's History page.")
        } else if ArchivePage.isArchive(url) {
            return ArchivePage.title
        } else if BookmarksPage.isBookmarks(url) {
            return BookmarksPage.title
        } else if SettingsPage.isSettings(url) {
            return String(localized: "Settings", comment: "The address bar's name for Zigzag's Settings page.")
        } else if let url, let host = url.host() {
            return site(host, port: url.port, scheme: url.scheme)
        } else if let url, url.isFileURL {
            return url.lastPathComponent
        } else if let url, url.scheme == "blob", let inner = URL(string: url.path), let host = inner.host() {
            // A page made by a site's own script: named for the site that made it.
            return site(host, port: inner.port, scheme: inner.scheme)
        } else if let url, let scheme = url.scheme, scheme != "about" || url.absoluteString != "about:blank" {
            // A page with no site (data:): said so, never left looking like an empty address bar.
            return scheme == "about" ? url.absoluteString : String(localized: "\(scheme): page", comment: "The address bar's name for a page with no site, like a data: page. The placeholder is the address's scheme, like “data”.")
        }
        return ""
    }

    /// How a site's name too long for its room is shortened. Its subdomains go first, from the start, so the domain
    /// that says whose site it is stays whole ("…mail.google.com"). A domain that alone is too long keeps its start and
    /// its end ("physicsandm…tutor.com"), so it reads as itself and its ending still shows.
    /// Hosts with no known domain (a port, an unlisted "xn--" label) still truncate at the start, never the end:
    /// "accounts.google.com.…evil.example" must not read as "accounts.google.com…".
    static func lineBreak(forName name: String) -> NSLineBreakMode {
        guard name.contains("."), !name.contains(" ") else { return .byTruncatingTail }
        let parts = HostText.parts(of: name.lowercased())
        guard parts.subdomain.isEmpty, HostText.registrableDomain(of: parts.domain) != nil else { return .byTruncatingHead }
        return .byTruncatingMiddle
    }

    /// In the top bar (#275) the site shows in the bar's center pill (`TopBarView.pill`), and the field keeps only its
    /// buttons at the bar's end, unframed: Reader, camera, pinned extensions and Site Controls.
    var buttonsOnly = false {
        didSet {
            guard buttonsOnly != oldValue else { return }
            label.isHidden = buttonsOnly
            lock.isHidden = buttonsOnly || lock.image == nil
            setAccessibilityElement(!buttonsOnly)
            stateDidChange(animated: false)
            needsLayout = true
        }
    }

    /// Whether the star is in the top bar's pill instead, with the address above the page (#437).
    var starInPill = false {
        didSet {
            guard starInPill != oldValue else { return }
            // However the pill left the star, the field draws it from scratch when it comes back, by its own rule (#443).
            drawn.remove(ObjectIdentifier(saveButton))
            if starInPill { saveButton.removeFromSuperview() } else { saveButton.isHidden = !canSave; addSubview(saveButton) }
            reflow(animated: true)
        }
    }

    /// The buttons always at the field's end, after the pins.
    private var endButtons: [IconButton] {
        (starInPill ? [siteControlsButton] : [saveButton, siteControlsButton]).filter { !$0.isHidden }
    }

    /// The most the unframed buttons may take (`buttonsOnly`), which leaves the site room beside them: pins past it
    /// give way, as they do in the field.
    var buttonsRoom: CGFloat = .infinity

    /// Width of the unframed buttons with every pin `buttonsRoom` has room for (`buttonsOnly`).
    var buttonsWidth: CGFloat {
        let others = (wantsTranslate ? 1 : 0) + (wantsReader ? 1 : 0) + (wantsCamera ? 1 : 0) + (wantsMicrophone ? 1 : 0)
            + (overflowPins.isEmpty ? 0 : 1) + endButtons.count
        let pins = buttonsRoom.isFinite ? Self.pinsThatFit(count: pinEntries.count, otherButtons: others, room: buttonsRoom + 2, text: nil) : pinEntries.count
        return CGFloat(others + pins) * Self.pinStep - 2
    }

    /// What `show` last put up: the site's name, whether it's marked not secure, and the full address if that's shown.
    private var shown: (name: String, insecure: Bool, full: FullAddress.Parts?)?
    private var page: (url: URL?, notSecure: Bool) = (nil, false)

    /// What a new tab's address says, and the word it says where the whole prompt would be cut.
    private static var prompt: String { String(localized: "Search or enter address", comment: "Placeholder of the address in the sidebar, on a new tab.") }
    private static var shortPrompt: String { String(localized: "Search", comment: "Placeholder of the address in the sidebar, on a new tab, where there’s no room for Search or enter address.") }

    func show(url: URL?, notSecure: Bool) {
        // The same site as it was: a page moving its address as you scroll it (a forum's post number) redraws nothing.
        page = (url, notSecure)
        drop.pageURL = url
        let now = (name: Self.name(of: url), insecure: notSecure && url != nil, full: AddressOptions.fullAddress(of: url))
        let same = shown.map { $0 == now } ?? false
        // The host crisp, in the text's own color; the prompt quiet, in the space's quiet ink. A full address has both.
        if same, now.full != nil { showFullAddress() } else { label.textColor = now.name.isEmpty ? Brand.Theme.for(self).quietInk : Tokens.Color.textPrimary }
        if same { return }
        shown = now
        label.stringValue = now.name
        label.lineBreakMode = Self.lineBreak(forName: label.stringValue)
        if label.stringValue.isEmpty { label.stringValue = Self.prompt }
        // Only a page that isn't secure marks itself, with the not-secure symbol before the host: plain http, or a
        // certificate let through on the warning page, for as long as it's in use.
        let insecure = notSecure && url != nil
        lock.image = insecure ? Tokens.Symbol.image(SitePanel.notSecureSymbol, size: Tokens.Symbol.inline) : nil
        lock.isHidden = !insecure || buttonsOnly
        lock.toolTip = insecure ? SitePanel.notSecure : nil
        let spoken = now.full?.whole ?? label.stringValue
        setAccessibilityLabel(insecure ? String(localized: "\(spoken), \(SitePanel.notSecure)", comment: "Accessibility label of the address in the sidebar on a plain http page: the site, then that it's not secure.") : spoken)
        reflow(animated: true)
    }

    /// The full address in the label's room, its end cut to fit; no-op with only the site shown.
    private func showFullAddress() {
        guard let full = shown?.full else { return }
        FullAddress.show(full, in: label, room: label.frame.width - Label.inset * 2, quiet: Brand.Theme.for(self).quietInk)
    }

    override func layout() {
        super.layout()
        // A resize follows the pointer, so nothing here animates; changes of what's showing go through `reflow`.
        reflow(animated: false)
    }

    private var wantsReader = false
    private var wantsTranslate = false
    private var wantsCamera = false
    private var wantsMicrophone = false
    /// The buttons drawn in the field, those leaving aside.
    private var drawn = Set<ObjectIdentifier>()
    /// The host's text at the last reflow.
    private var reflowedText: String?

    /// Works out what fits and puts everything in its place. The one place the field is laid out, so a button and the
    /// text beside it never disagree; when nothing changed it does nothing, as it runs throughout a page load.
    private func reflow(animated requested: Bool) {
        // Buttons alone: the bar sets their width, which changes as buttons come and go.
        if buttonsOnly, abs(buttonsWidth - bounds.width) > 0.5 { superview?.needsLayout = true }
        // While a pin is carried the places are held still; the drop catches up.
        guard bounds.width > 0, pinDrag == nil else { return }
        // A new page's host is placed at once; it glides only on the page it was on.
        let prompt = shown?.name.isEmpty == true ? Self.prompt : nil
        let resting = shown?.full?.whole ?? prompt ?? label.stringValue
        let textChanged = resting != reflowedText
        reflowedText = resting
        defer { showFullAddress() }
        let animated = requested && placesAtOnce == 0 && window != nil && !Tokens.Motion.isFromKey
        let side = AddressView.buttonSide, inset = (bounds.height - side) / 2
        // Unframed, the buttons reach the ends, like the bar's other buttons.
        let end = buttonsOnly ? 0 : Self.fieldInset
        // In the sidebar the host starts on the rows' icon column, so the address and the rows share one leading
        // edge (#587); above the page, clear of the field's rounded edge. After the not-secure mark when there is one.
        var x = isOnPage ? Tokens.Space.x3 : Tokens.Sidebar.rowInset
        let lockFrame = NSRect(x: x, y: 0, width: Tokens.Space.x3, height: bounds.height)
        if !lock.isHidden { x = lockFrame.maxX + Tokens.Space.x1 }

        var others: [IconButton] = []
        for (button, wanted) in [(translateButton, wantsTranslate), (readerButton, wantsReader),
                                 (cameraButton, wantsCamera), (microphoneButton, wantsMicrophone)] {
            if wanted { others.append(button) } else { takeAway(button, animated: animated, removing: false) }
        }
        // Without the site, buttons get the whole width, including a gap after the last.
        let room = buttonsOnly ? bounds.width + 2 : bounds.width - x - end - Tokens.Space.x1
        // Pins make room for the site.
        let text = ((shown?.full?.host ?? prompt ?? label.stringValue) as NSString).size(withAttributes: [.font: label.font ?? Tokens.Font.sidebarRow()]).width
        // With pins past the three, the overflow button takes a button's room, and pins with no room join it there.
        let overflow = overflowPins.isEmpty ? [] : [overflowButton]
        let fit = Self.pinsThatFit(count: pinEntries.count, otherButtons: others.count + overflow.count + endButtons.count, room: room, text: buttonsOnly ? nil : text)
        // The one furthest from Site Controls gives way first.
        let showing = pinEntries.suffix(fit)
        for entry in pinEntries.dropLast(fit) { takeAway(entry.button, animated: animated, removing: false) }
        hiddenPins = overflow.isEmpty ? [] : overflowPins + pinEntries.dropLast(fit).map(\.pin)
        if overflow.isEmpty { takeAway(overflowButton, animated: animated, removing: false) }
        setOverflow(needsAttention: hiddenPins.contains { $0.needsAttention })
        let showingChanged = visiblePinIDs != showing.map(\.pin.id)
        visiblePinIDs = showing.map(\.pin.id)
        let pinFramesBefore = showing.map(\.button.frame)
        if showingChanged { updatePinControls(Array(showing)) }

        // A star that comes and goes is the first of them, so nothing else moves and no gap is left while it's away.
        let starWaits = AddressOptions.starOnHover && !starInPill && !saveButton.isHidden
        if !starInPill { saveButton.hidesGlyph = !showsStar }
        let trailing = (starWaits ? [saveButton] : []) + others + showing.map(\.button) + overflow + endButtons.filter { !starWaits || $0 !== saveButton }
        var right = bounds.width - end
        for (index, button) in trailing.enumerated().reversed() {
            let square = bounds.height - end * 2
            let frame = buttonsOnly ? NSRect(x: right - side, y: inset, width: side, height: side)
                : NSRect(x: right - square, y: end, width: square, height: square)
            // Concentric with the field's corners; unframed, the button's own radius.
            button.radius = buttonsOnly ? Tokens.Radius.control : Tokens.Sidebar.addressRadius - end
            // The field's rim around it presses it too: top to bottom, out to the field's end, half the gap to a
            // neighbor.
            let half: CGFloat = buttonsOnly ? 1 : Self.fieldGap / 2
            button.pressOutset = NSEdgeInsets(top: end, left: half, bottom: end, right: index == trailing.count - 1 ? end : half)
            place(button, at: frame, animated: animated)
            // Away, the star leaves its room to the site.
            if button !== saveButton || showsStar { right = frame.minX - half * 2 }
        }
        if showingChanged || pinFramesBefore != showing.map(\.button.frame) { onPinsMoved?() }

        let h = label.lineHeight
        let labelFrame = NSRect(x: x - Label.inset, y: label.centeredY(in: bounds.height), width: max(0, right - Tokens.Space.x1 - x + Label.inset * 2), height: h)
        if let prompt {
            // Clear of a star that comes with the pointer too, so the words don't change as it does.
            let star = starWaits && !showsStar ? bounds.height - end * 2 + Self.fieldGap : 0
            let words = ceil(text) <= labelFrame.width - Label.inset * 2 - star ? prompt : Self.shortPrompt
            if label.stringValue != words { label.stringValue = words }
        }
        // A mark appearing starts in its place rather than flying in from the corner.
        if lock.frame.width == 0 { lock.frame = lockFrame }
        guard label.frame != labelFrame || lock.frame != lockFrame else { return }
        if animated, let start = Self.labelGlideStart(from: label.frame, to: labelFrame, sameText: !textChanged) {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                label.animator().frame = start
            }
            Tokens.Motion.animate(Tokens.Motion.snappy, moves: true) {
                self.label.animator().frame = labelFrame
                self.lock.animator().frame = lockFrame
            }
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                label.animator().frame = labelFrame
                lock.animator().frame = lockFrame
            }
        }
    }

    /// Start of a glide to `new`, nil to place it at once: same text moving right, its end already at `new`'s.
    static func labelGlideStart(from old: NSRect, to new: NSRect, sameText: Bool) -> NSRect? {
        guard sameText, old.width > 0, new.minX > old.minX + 0.5 else { return nil }
        return NSRect(x: old.minX, y: new.minY, width: new.maxX - old.minX, height: new.height)
    }

    /// The host's frame as laid out.
    var labelFrame: NSRect { label.frame }

    private func place(_ button: IconButton, at frame: NSRect, animated: Bool) {
        guard drawn.insert(ObjectIdentifier(button)).inserted else {
            guard button.frame != frame else { return }
            if animated {
                Tokens.Motion.glide(button, to: frame)
            } else {
                Tokens.Motion.withoutAnimation { button.frame = frame }
            }
            return
        }
        button.isHidden = false
        Tokens.Motion.withoutAnimation { button.frame = frame }
        // Shows up the shared way, out of its own middle; or, all at once, takes away what a going left on it.
        if animated { Tokens.Motion.present(button, from: Self.buttonOrigin, entering: true) } else { Tokens.Motion.settle(button) }
    }

    private static let buttonOrigin = Tokens.Motion.Origin.point(CGPoint(x: 0.5, y: 0.5))

    /// Takes a button out of the field, if it's in it. `removing`: its pin is gone for good, so the button goes
    /// whether or not it was showing.
    private func takeAway(_ button: IconButton, animated: Bool, removing: Bool) {
        let wasDrawn = drawn.remove(ObjectIdentifier(button)) != nil
        guard wasDrawn || removing else { return }
        button.isPressed = false
        button.isHovered = false
        let finish = { [weak self, weak button] in
            // Back in the field meanwhile: it stays.
            guard let self, let button, !self.drawn.contains(ObjectIdentifier(button)) else { return }
            button.isHidden = true
            Tokens.Motion.settle(button)
            if removing { button.removeFromSuperview() }
        }
        guard wasDrawn, animated else { finish(); return }
        Tokens.Motion.present(button, from: Self.buttonOrigin, entering: false, completion: finish)
    }

    /// The field's trailing end belongs to its buttons (`pressOutset`): a press on the rim around one presses it
    /// rather than opening the command bar.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        for button in [translateButton, readerButton, cameraButton, microphoneButton, saveButton, overflowButton, siteControlsButton] + pinEntries.map(\.button)
            where !button.isHidden && !(button === saveButton && !showsStar) {
            if button.pressArea.contains(button.convert(local, from: self)) { return button }
        }
        // Buttons alone: the gaps belong to the bar and drag the window.
        guard !buttonsOnly else { return nil }
        let hit = super.hitTest(point)
        return hit === saveButton ? self : hit
    }


    override func stateDidChange(animated: Bool) {
        refreshStar()
        // The space's tinted field, lighter on hover and press. In the top bar, a neutral field that also shows on white.
        // None for buttons alone.
        let fill = buttonsOnly ? NSColor.clear : isOnPage ? (isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.highlight : Tokens.Color.fieldFill)
            : isPressed ? Tokens.Chrome.fieldPressed : isHovered ? Tokens.Chrome.fieldHover : Tokens.Chrome.field
        layer?.set(backgroundColor: cgColor(fill), animated: animated && !isHovered)
        Tokens.Motion.withoutAnimation {
            layer?.borderWidth = 0
        }
    }
}

/// A name beside the sidebar folded to icons (#737): the thing under the pointer's name on a small floating panel,
/// a capsule, never in the pointer's way.
final class FoldedLabel: FloatingPanelView {
    private let label = Label("", font: Tokens.Font.body(), color: Tokens.Color.textPrimary)

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.fadesTail = true
        addSubview(label)
        setAccessibilityElement(false)
        onLayout = { [weak self] in
            guard let self else { return }
            self.radius = self.bounds.height / 2
            let inset = Tokens.Space.x3
            self.label.frame = NSRect(x: inset - Label.inset, y: self.label.centeredY(in: self.bounds.height),
                                      width: max(0, self.bounds.width - inset * 2 + Label.inset * 2), height: self.label.lineHeight)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    var text: String {
        get { label.stringValue }
        set { if label.stringValue != newValue { label.stringValue = newValue; needsLayout = true } }
    }

    override var fittingSize: NSSize { NSSize(width: ceil(label.inkWidth) + Tokens.Space.x3 * 2, height: Tokens.Sidebar.button) }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// One dot per space at the bottom of the sidebar.
final class SpaceDotView: InteractiveView {
    /// The folded column's key follows the space you're in (#737); the bottom bar's keep theirs.
    var spaceID: UUID
    private let dot = CALayer()
    /// A space with an icon shows it here instead of a dot, quiet until it's the space you're in.
    private let iconView = NSImageView()
    var icon: String? {
        didSet {
            guard icon != oldValue else { return }
            iconSize = 0
            stateDidChange(animated: false)
        }
    }
    /// The folded column's key (#737): a space without an icon shows this name's first letter instead of its dot.
    var initialOf: String? {
        didSet {
            guard initialOf != oldValue else { return }
            iconSize = 0
            stateDidChange(animated: false)
        }
    }
    /// The letter stands in for an icon.
    private var showsInitial: Bool { icon == nil && initialOf?.contains { !$0.isWhitespace } == true }
    private var showsMark: Bool { icon != nil || showsInitial }
    /// The side the icon's image was drawn for: drawn again when Settings › Sidebar › Sidebar size changes it.
    private var iconSize: CGFloat = 0
    var color: NSColor = .gray { didSet { stateDidChange(animated: false) } }
    var isDropTarget = false { didSet { stateDidChange(animated: true) } }
    /// While a swipe pulls toward or away from this space: how much it looks like the space you're in, 0 to 1,
    /// following the fingers. Nil the rest of the time; clearing it eases back to what's really selected.
    var swipeShare: CGFloat? {
        didSet {
            guard oldValue != swipeShare else { return }
            settlesFromSwipe = swipeShare == nil
            stateDidChange(animated: false)
        }
    }
    private var settlesFromSwipe = false
    /// The layers its ink sets mid-swipe: the dot, and the icon's.
    var inkLayers: [CALayer] { [dot] + (showsMark ? [iconView.layer].compactMap { $0 } : []) }
    /// How strong a space you're not in shows: 3:1 or more on every space color, under the pointer a step more.
    private var restingInk: CGFloat { isHovered ? 0.68 : 0.52 }
    /// Looked up once: a swipe sets the dots' state every frame.
    private static let currentSpace = String(localized: "current space", comment: "Spoken by VoiceOver after a space's button at the bottom of the sidebar: it's the space you're in.")
    /// While ⌃ is held: the number that goes to this space with ⌃. The sidebar shows it just above the icon
    /// (`SidebarView.refreshSpaceNumbers`), outside this row, which clips; the icon stays in sight, since it's what
    /// says which space is which as you choose.
    var hint: Int? { didSet { if oldValue != hint { stateDidChange(animated: false) } } }

    init(spaceID: UUID) {
        self.spaceID = spaceID
        super.init(frame: NSRect(x: 0, y: 0, width: Tokens.Sidebar.button, height: Tokens.Sidebar.button))
        drawsMenu = true
        // Pressed as the toolbar's buttons are: around its middle, so the icon never moves off its line.
        pressScales = true
        layer?.cornerRadius = Tokens.Radius.control
        layer?.addSublayer(dot)
        // Every icon fit to the same square and centered in it, whatever its drawing's own width (a book is wider
        // than a flame), so the row reads as evenly spaced marks.
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.imageAlignment = .alignCenter
        iconView.isHidden = true
        addSubview(iconView)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        stateDidChange(animated: false)
    }

    /// Each space is a small key with its number, set in tabular figures like a dial marking. The space you're in
    /// is pressed in: a lighter, lit face of the frame's color;
    /// the others are quiet keys, their numbers faint. A space with an icon shows the icon in place of its number.
    var number = 0 { didSet { if oldValue != number { numberLayer.string = "\(number)"; stateDidChange(animated: false) } } }
    private lazy var numberLayer: CATextLayer = {
        let text = CATextLayer()
        text.alignmentMode = .center
        text.contentsScale = window?.backingScaleFactor ?? 2
        text.font = Tokens.Font.figures(10, weight: .regular)
        text.fontSize = 10
        layer?.addSublayer(text)
        return text
    }()
    private let tick = CALayer()
    private var wasSelected: Bool?
    /// Mid-swipe: the ink moving with the fingers from this space's light or dark to the next's.
    var inkOverride: NSColor? {
        didSet {
            guard inkOverride != nil || oldValue != nil else { return }
            // On the way, only the dot's color and the icon's tint move.
            if let ink = inkOverride, oldValue != nil {
                let share = swipeShare ?? (isSelected ? 1 : 0)
                let resting = restingInk
                let fill = ink.withAlphaComponent((isPressed ? 0.6 : 1) * (resting + (0.86 - resting) * share))
                Tokens.Motion.withoutAnimation { dot.backgroundColor = cgColor(fill) }
                if icon != nil { iconView.contentTintColor = ink.withAlphaComponent(resting + (0.86 - resting) * share) }
                if showsInitial { iconView.contentTintColor = ink }
                return
            }
            stateDidChange(animated: false)
        }
    }

    override func stateDidChange(animated: Bool) {
        // VoiceOver says which space you're in.
        setAccessibilityValue(isSelected ? Self.currentSpace : nil)
        setAccessibilitySelected(isSelected)
        let side = Tokens.Sidebar.spaceKey
        let share = swipeShare ?? (isSelected ? 1 : 0)
        let ink = inkOverride ?? Tokens.Color.textPrimary
        let resting = restingInk
        let tint = ink.withAlphaComponent(resting + (0.86 - resting) * share)
        let changed = (wasSelected != nil && wasSelected != isSelected && swipeShare == nil) || settlesFromSwipe
        wasSelected = isSelected
        settlesFromSwipe = false
        // A quiet dot per space; the one you're in stretches into a short pill in full ink. No boxes, no numbers:
        // the dot's tooltip names the space and its ⌃ key.
        // A space with an icon shows the icon, small, in place of its dot; the one you're in is simply the brightest.
        _ = side
        // The icon follows Settings › Sidebar › Sidebar size; never larger than its key leaves room for.
        let iconSide = min(Tokens.Sidebar.spaceIcon, max(10, min(bounds.width, bounds.height) - Tokens.Sidebar.spaceIconRoom))
        let marked = showsMark
        if marked, iconSize != iconSide {
            iconSize = iconSide
            iconView.image = icon.map { IconChoice.mark($0, side: iconSide) } ?? initialOf.flatMap { IconChoice.initial(of: $0, side: iconSide) }
        } else if !marked {
            iconView.image = nil
        }
        let dotSide: CGFloat = marked ? 2 : 6
        let width = marked ? 0 : dotSide + 10 * share
        let dotY = !marked ? bounds.midY - dotSide / 2
            : (isFlipped ? bounds.midY + iconSide / 2 + 3 : bounds.midY - iconSide / 2 - 3 - dotSide)
        let key = CGRect(x: bounds.midX - width / 2, y: dotY, width: width, height: dotSide)
        let dotFill = ink.withAlphaComponent((isPressed ? 0.6 : 1) * (resting + (0.86 - resting) * share))
        let apply = {
            self.dot.frame = key
            self.dot.cornerRadius = dotSide / 2
            self.dot.cornerCurve = .continuous
            self.dot.backgroundColor = self.cgColor(dotFill)
            self.dot.borderWidth = 0
            self.dot.shadowOpacity = 0
            self.dot.opacity = marked ? 0 : 1
            self.numberLayer.isHidden = true
            self.tick.opacity = 0
        }
        if tick.superlayer == nil { layer?.addSublayer(tick) }
        numberLayer.isHidden = true
        numberLayer.contentsScale = window?.backingScaleFactor ?? 2
        iconView.frame = NSRect(x: bounds.midX - iconSide / 2, y: bounds.midY - iconSide / 2, width: iconSide, height: iconSide)
        iconView.isHidden = !marked
        // The letter in the label color, as a name is.
        iconView.contentTintColor = showsInitial ? ink : tint
        // An emoji keeps its colors, so it says which space is yours by how strongly it shows.
        iconView.alphaValue = icon.map(IconChoice.isSymbol) == false ? 0.45 + 0.55 * share : 1
        if changed && !Tokens.Motion.reduceMotion {
            CATransaction.begin()
            CATransaction.setAnimationDuration(Tokens.Motion.state)
            CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
            apply()
            CATransaction.commit()
        } else {
            Tokens.Motion.withoutAnimation(apply)
        }
        // The key answers the pointer as the toolbar's buttons do; a drop over it lights it as the drop target.
        let fill: NSColor? = isDropTarget || isPressed ? Tokens.Chrome.buttonWash(pressed: true, on: frameGrounds)
            : isHovered ? Tokens.Chrome.buttonWash(pressed: false, on: frameGrounds) : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: animated && !isHovered)
    }
}

/// The sidebar: navigation, address, bookmarks, tabs and spaces. Drawn entirely by us.
final class SidebarView: NSView {
    weak var delegate: SidebarDelegate? {
        didSet { list.delegate = delegate; panes.left.list.delegate = delegate; panes.right.list.delegate = delegate }
    }

    /// The top row's and bottom bar's buttons: 26pt, 14pt glyphs, every glyph's ink on the traffic lights' line.
    static let toolbarButton: CGFloat = Tokens.Sidebar.button
    /// The sidebar toggle's glyph: the panel drawn on the side the sidebar is on.
    static func toggleSymbol(onRight: Bool) -> String { onRight ? "sidebar.right" : "sidebar.left" }

    static func chromeButton(_ symbol: String, toolTip: String) -> IconButton {
        let button = IconButton(symbol: symbol, size: toolbarButton, symbolSize: Tokens.Sidebar.glyph, toolTip: toolTip)
        button.isChrome = true
        return button
    }
    // The four top controls are one set: Apple's own symbols, drawn at one size and weight, so they match and line up.
    let backButton = SidebarView.chromeButton("chevron.left", toolTip: String(localized: "Back", comment: "Tooltip of the sidebar's back button."))
    let forwardButton = SidebarView.chromeButton("chevron.right", toolTip: String(localized: "Forward", comment: "Tooltip of the sidebar's forward button."))
    let reloadButton = SidebarView.chromeButton("arrow.clockwise", toolTip: String(localized: "Reload", comment: "Tooltip of the sidebar's reload button."))
    /// Stand-in for the traffic lights while the sidebar slides.
    private let trafficLightsPicture = NSImageView()
    let sidebarButton = SidebarView.chromeButton(SidebarView.toggleSymbol(onRight: false), toolTip: String(localized: "Hide Sidebar", comment: "Tooltip of the sidebar button while the sidebar shows."))
    let address = AddressView()
    let favorites = FavoritesView()
    /// The space's pinned pages in no folder, as tiles under the favorites (#539); empty while that's off.
    let pinnedTiles = FavoritesView()
    /// The fine line between the favorites and the pinned tiles.
    private let pinnedLine = ColorView(color: Tokens.Color.separator)
    /// Holds the grid; past its cap the grid scrolls inside it, so the list and footer keep their room.
    let favoritesScroll = NSScrollView()
    /// Tiles running on below the grid's cap fade out there, as tabs do at the list's foot.
    private let favoritesFade = CAGradientLayer()
    /// The list of the space on show, in its scroll view. A space switch's landing swaps it with the pane that slid
    /// the space in, so the lists trade places rather than rows (`endHandOff`).
    private var main = SpacePane()
    var list: SidebarListView { main.list }
    private var scrollView: NSScrollView { main.scroll }
    /// Tabs running on below the bottom of the list fade out there, rather than being sliced off by the footer.
    private var bottomFade: CAGradientLayer { main.fade }
    /// The spaces either side, each in a list of its own: the one a swipe pulls in beside the current list, and the
    /// one a switch slides in. Made ahead of time, so a swipe never waits for a list to be built.
    private var panes = (left: SpacePane(), right: SpacePane())
    private func pane(_ side: CGFloat) -> SpacePane { side < 0 ? panes.left : panes.right }

    private let bottomBar = NSView()
    /// The dots, between Downloads and +. Too many to fit at a size you can click, they scroll sideways, keeping
    /// the space you're in in view, with their ends faded.
    private let dotStrip = DotStrip()
    /// Now Playing cards top to bottom, one per background tab playing (`NowPlayingChoice`), including fading ones.
    private(set) var nowPlayingCards: [NowPlayingView] = []
    /// Card title, play button or Play, and close or Hide; with the card's tab.
    var onNowPlayingShow: ((Tab) -> Void)?
    var onNowPlayingToggle: ((Tab) -> Void)?
    var onNowPlayingHide: ((Tab) -> Void)?
    /// A card's right-click menu.
    var onNowPlayingMenu: ((Tab) -> NSMenu?)?
    /// A card's dock button: docks its video above it, floats it again, or shows it (#711).
    var onNowPlayingDock: ((Tab) -> Void)?
    /// The mini player's place when docked, above its tab's now-playing card.
    let playerDock = MiniPlayerDock()
    /// Whether the docked video shows: not folded, and the tab list keeps its room (`layout`).
    private(set) var dockShows = false
    /// Whether a video docked now would show: the tab list keeps its room under it, as last laid out. Never lays the
    /// sidebar out itself: it's asked from the docked card's own layout.
    private(set) var dockFits = false
    /// `dockFits` has been told once.
    private var dockFitsKnown = false
    /// Whether the rows have made room for the docked video (not while it shows over them, its page not yet in it).
    private(set) var dockOpen = false

    /// The dock above the now-playing rows, for a card that shows over them.
    func raiseDock() { addSubview(playerDock, positioned: .below, relativeTo: updateCard) }
    /// `dockFits` changed.
    var onDockFits: (() -> Void)?
    /// Ready update above the dots; Restart installs it.
    let updateCard = UpdateCard()

    /// A circle with an arrow, drawn in code so the progress ring lies exactly on the circle: one center, one size.
    /// The arrow is the button's glyph; the circle is `downloadsCircle`.
    let downloadsButton: IconButton = {
        let button = SidebarView.chromeButton("arrow.down.circle", toolTip: String(localized: "Downloads", comment: "Tooltip of the sidebar's downloads button."))
        button.glyph = DownloadGlyph.image(.arrow)
        return button
    }()
    /// Zigzag Mini, beside Downloads while standalone Minis are open, with how many (#304).
    let miniButton: IconButton = {
        let button = SidebarView.chromeButton(SidebarMenus.Symbol.mini, toolTip: MiniWindowController.name)
        button.isHidden = true
        return button
    }()
    /// The count on the Mini button, drawn as an extension's.
    private let miniBadge = BadgeView(text: "", attention: false)
    #if DEBUG
    /// For tests: the count's pill, as placed on the button.
    var debugMiniBadge: (text: String, frame: NSRect) { (miniBadge.text, miniBadge.frame) }
    /// For tests: the space keys' strip, in the bottom bar.
    var debugDotStripFrame: NSRect { dotStrip.frame }
    #endif
    /// How many standalone Minis this window's profile and private state have open; none hides the button.
    var miniCount = 0 {
        didSet {
            guard miniCount != oldValue else { return }
            miniButton.isHidden = miniCount == 0
            miniBadge.update(text: "\(miniCount)", attention: false)
            miniButton.setAccessibilityValue(miniCount > 0 ? "\(miniCount)" : nil)
            needsLayout = true
        }
    }
    let newSpaceButton: IconButton = {
        let button = SidebarView.chromeButton("plus", toolTip: SidebarView.addTip)
        // VoiceOver: a button that opens a menu.
        button.setAccessibilityRole(.menuButton)
        button.glyph = LineGlyph.plus
        return button
    }()
    private var dots: [SpaceDotView] = []
    /// Their space's key after yours, while AI apps work in the background (`Headless.switcherShowsTheirSpace`).
    private(set) var theirSpaceDot: SpaceDotView?
    var showsTheirSpace: () -> Bool = { false }
    /// Their space chosen, by its key or a swipe past your last space: the window shows theirs.
    var onShowTheirSpace: (() -> Void)?
    /// While ⌃ is held: each space shows the number ⌃ goes to it with. Spaces added, removed or moved meanwhile
    /// follow.
    var showsSpaceNumbers = false { didSet { if oldValue != showsSpaceNumbers { refreshSpaceNumbers() } } }
    private var spaceHints: [NumberHintView] = []
    private func refreshSpaceNumbers() {
        let old = spaceHints
        spaceHints = []
        old.forEach { $0.show(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.exit) { old.forEach { $0.removeFromSuperview() } }
        for (dot, label) in zip(dots, SpaceNumbers.labels(count: dots.count)) {
            dot.hint = showsSpaceNumbers ? label : nil
            guard showsSpaceNumbers, let label else { continue }
            let view = NumberHintView()
            view.showsCommand = false
            view.number = label
            addSubview(view)
            spaceHints.append(view)
            view.show(true)
        }
        layoutSpaceHints()
    }
    /// Each number just above its space's icon, centered on it.
    private func layoutSpaceHints() {
        let numbered = dots.filter { $0.hint != nil }
        for (dot, view) in zip(numbered, spaceHints) {
            let key = dot.convert(dot.bounds, to: self), height = NumberHintView.height, gap: CGFloat = 2
            view.frame = NSRect(x: key.midX - view.width / 2, y: isFlipped ? key.minY - height - gap : key.maxY + gap,
                                width: view.width, height: height).integral
        }
    }
    /// Whether the space keys are there to show numbers on: more than one space, in a window that switches them, and
    /// not the folded column, which has the current space's alone.
    var hasSpaceKeys: Bool { !isFolded && !isPrivate && dots.count > 1 }
    /// The spaces its window lists (`TabManager.listedSpaces`): all, unless it keeps to one profile.
    var listedSpaces: () -> [SpaceInfo] = { Library.shared.yourSpaces }
    /// A private window keeps to one space and makes none: no dots to switch, no button to add one.
    var isPrivate = false {
        didSet {
            newSpaceButton.isHidden = isFolded || isPrivate
            dots.forEach { $0.isHidden = isPrivate }
        }
    }
    /// Hairline under the space name while the list is scrolled, like a Mac scroll edge. Folded, there's no name.
    let topSeparator = ColorView(color: Tokens.Color.separator)
    /// Width reserved on the left of the top row for the traffic lights.
    var trafficLightsWidth: CGFloat = 52 { didSet { needsLayout = true } }
    /// The sidebar is on the window's right: its toggle's glyph shows that, and while the bar above the page holds the
    /// address and the traffic lights its top row is the left one's mirror image (`topRowFrames`).
    var isOnRight = false {
        didSet {
            guard isOnRight != oldValue else { return }
            sidebarButton.symbol = Self.toggleSymbol(onRight: isOnRight)
            needsLayout = true
        }
    }
    /// Back, forward, reload and the address are here, under the traffic lights; false while they're in the bar above
    /// the page (`TopBarView`), and the favorites and tabs move up into the address's place.
    var holdsAddress = true {
        didSet {
            guard holdsAddress != oldValue else { return }
            // Leaving the top bar: back to the field with the site.
            if holdsAddress {
                address.buttonsOnly = false
                for view in addressViews { view === address ? addressClip.addSubview(view) : addSubview(view) }
            } else {
                // The bar shows them whatever the column at rest had put away.
                addressButtons.forEach { $0.isHidden = false }
            }
            needsLayout = true
        }
    }
    /// Where the favorites start while the address is above the page: the page's top, so the two line up under the
    /// top row (set by the window as it lays out the page).
    var contentTop: CGFloat = TopBarView.height { didSet { if contentTop != oldValue { needsLayout = true } } }
    /// Off in the screen edge's sidebar, a list to pick from: the address row stays in the window.
    var showsAddressRow = true {
        didSet {
            guard showsAddressRow != oldValue else { return }
            holdsAddress = showsAddressRow
            (addressViews + [sidebarButton]).forEach { $0.isHidden = !showsAddressRow }
            contentTop = showsAddressRow ? TopBarView.geometry(for: window).height : Tokens.Space.x2
        }
    }
    /// The screen edge's sidebar answers hover while another app is in front.
    var hoversWhileInactive = false

    // MARK: Folded to icons (#737)

    /// Folded to a column of icons: the traffic lights one above the other, the favorites, pinned pages and tabs as
    /// square tiles, Downloads and the space you're in at the foot.
    var isFolded = false {
        didSet {
            guard isFolded != oldValue else { return }
            for pane in [main, panes.left, panes.right] { pane.list.iconOnly = isFolded }
            matchColumnTitles()
            favorites.foldedSide = isFolded ? Tokens.Sidebar.foldedTile : nil
            pinnedTiles.foldedSide = isFolded ? Tokens.Sidebar.foldedTile : nil
            addressClip.isHidden = isFolded
            dotStrip.isHidden = isFolded
            newSpaceButton.isHidden = isFolded || isPrivate
            foldedSpaceButton.isHidden = !isFolded || isPrivate
            if isFolded {
                topSeparator.alphaValue = 0
            } else {
                hideFoldedLabel()
                showControlRows(false)
                sidebarButton.isHidden = !showsAddressRow
                if holdsAddress { addressButtons.forEach { $0.isHidden = false } }
            }
            for pane in [main, panes.left, panes.right] { pane.scroll.verticalScrollElasticity = .allowed }
            updateCard.alphaValue = isFolded ? 0 : 1
            for card in nowPlayingCards { card.alphaValue = isFolded ? 0 : 1 }
            updateTrackingAreas()
            needsLayout = true
        }
    }
    /// Folded and widened over the page (#1010): the column as it stands, every item where it was, with its title.
    var isWidened = false {
        didSet {
            guard isWidened != oldValue else { return }
            matchColumnTitles()
            if isWidened {
                hideFoldedLabel()
            } else {
                endEdgeTravel()
                if isFolded { onTucked?() }
            }
            needsLayout = true
        }
    }

    /// The column at rest, even while its wider overlay is out.
    var dockedColumnWidth: CGFloat = Tokens.Sidebar.foldedWidth
    var showsCompactTitles: Bool { isFolded && !isWidened && bounds.width >= Tokens.Sidebar.compactMinWidth }

    /// Only redress the rows when crossing a width boundary or changing sides, never on every drag tick.
    private func matchColumnTitles() {
        let compact = showsCompactTitles
        let titled = isFolded && (isWidened || compact)
        let trailing = titled && isOnRight
        guard list.compactTitles != compact || favorites.showsTitles != titled || favorites.iconsTrailing != trailing else { return }
        matchLists()
        for grid in [favorites, pinnedTiles] {
            grid.showsTitles = titled
            grid.iconsTrailing = trailing
        }
    }

    /// The widened column is back to its tiles (set by the window).
    var onTucked: (() -> Void)?

    private var matchWork: DispatchWorkItem?

    /// The lists in sight take their titles with the column. A neighboring space's, out of sight, follow once it's
    /// still, so they cost its opening nothing; a swipe that comes sooner brings the one it shows up to date itself.
    private func matchLists() {
        for pane in [main, panes.left, panes.right] where !pane.scroll.isHidden { match(pane) }
        matchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            for pane in [self.panes.left, self.panes.right] { self.match(pane) }
        }
        matchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.columnWiden.duration * 2, execute: work)
    }

    private func match(_ pane: SpacePane) {
        let compact = showsCompactTitles, wide = isFolded && isWidened
        pane.list.showTitles(wide, iconsTrailing: isOnRight && (wide || compact), compact: compact)
    }

    // MARK: The widened column's edge travelling (#1010)

    /// What a travel left animating, to take off when it ends.
    private let travelled = NSHashTable<NSView>.weakObjects()
    private static let travelKeys = ["widen.opacity", "widen.bounds", "widen.position", "widen.shadowPath"]

    /// Widened, what the column doesn't hold: the names, the address and the buttons past its middle line. And what
    /// reaches across from it, the rows' inset short of the far edge: rows, tiles and the lines in them.
    /// `drawn`: each name's frame is its words' own, which only a name going needs.
    private func widenedParts(drawn: Bool = true) -> (names: [(view: NSView, frame: NSRect)], wide: [(view: NSView, frame: NSRect)]) {
        let pad = Tokens.Sidebar.edge, column = Tokens.Sidebar.foldedWidth, width = bounds.width
        var names: [(view: NSView, frame: NSRect)] = [], wide: [(view: NSView, frame: NSRect)] = []
        func walk(_ view: NSView) {
            for part in view.subviews where !part.isHidden && part.layer != nil && part.bounds.width > 0 {
                // Only what shows, whole or in part: rows scrolled out of sight have nothing to animate.
                guard !part.visibleRect.isEmpty else { continue }
                // The address's clip draws nothing: the field in it is the part.
                if part === addressClip { walk(part); continue }
                let frame = part.convert(part.bounds, to: self)
                let near = isOnRight ? width - frame.maxX : frame.minX, far = isOnRight ? width - frame.minX : frame.maxX
                if near >= column / 2 {
                    // A compact column keeps its titles as the edge travels back over them.
                    if dockedColumnWidth >= Tokens.Sidebar.compactMinWidth, part is Label,
                       view is SidebarRowView || view is FavoriteTile || view is FoldedControlRow { continue }
                    // A field past the column shrinks with the edge as a fill does, what's in it fading; a button fades whole.
                    if !(part is IconButton || part is ClearTabsButton), far <= width - pad + 0.5, !part.subviews.isEmpty, (part.layer?.cornerRadius ?? 0) > 0 {
                        wide.append((part, frame))
                        walk(part)
                    } else {
                        names.append((part, drawn ? Self.drawn(part, frame) : frame))
                    }
                    continue
                }
                if far > column + 0.5, far <= width - pad + 0.5, part.subviews.isEmpty || (part.layer?.cornerRadius ?? 0) > 0 { wide.append((part, frame)) }
                walk(part)
            }
        }
        walk(self)
        return (names, wide)
    }

    /// Where a name is drawn: a label's words, which start at its near end, not the room it's given.
    private static func drawn(_ view: NSView, _ frame: NSRect) -> NSRect {
        guard let label = view as? NSTextField else { return frame }
        let words = ((label as? Label)?.inkWidth ?? ceil(label.attributedStringValue.size().width)) + Label.inset * 2
        return NSRect(x: frame.minX, y: frame.minY, width: min(frame.width, words), height: frame.height)
    }

    /// A wide part's frame with the sidebar's edge at `edge`: as far short of it as it's laid out widened, and at the
    /// column's as the column lays it out, a tile or a line centered there, so it lands without a jump.
    private func reach(_ frame: NSRect, edge: CGFloat) -> NSRect {
        let column = dockedColumnWidth, width = bounds.width
        let near = isOnRight ? width - frame.maxX : frame.minX, wide = isOnRight ? frame.minX : width - frame.maxX
        let open = isOnRight ? width - edge : edge, rest = near < Tokens.Sidebar.foldedWidth / 2 ? near : Tokens.Sidebar.edge
        let part = min(1, max(0, (open - column) / max(1, width - column)))
        let length = max(1, open - (rest + (wide - rest) * part) - near)
        return NSRect(x: isOnRight ? frame.maxX - length : frame.minX, y: frame.minY, width: length, height: frame.height)
    }

    /// The longest a name takes to fade going back, of the edge's time.
    static let nameFade: CGFloat = 0.4

    /// How long the name at `frame` has to fade with the edge going from `from` to `to` on `curve`: gone before the
    /// rows' end, an inset ahead of the edge, reaches it, and in `nameFade` of the way at most. Seconds of the
    /// curve's own time.
    private func fadeTime(_ frame: NSRect, from: CGFloat, to: CGFloat, curve: Tokens.Motion.Curve) -> TimeInterval {
        let pad = Tokens.Sidebar.edge, far = isOnRight ? frame.minX - pad : frame.maxX + pad
        guard abs(to - from) > 0.5 else { return 0 }
        let reached = (far - from) / (to - from)
        guard reached > 0 else { return 0 }
        return min(curve.time(for: min(1, reached)) * 0.8, Self.nameFade) * curve.duration
    }

    /// The edge travels from `from` to `to` on `curve`, the sidebar laid out wide: rows and tiles reach as far as it
    /// lets them, their fills ending round an inset short of it as at rest. `leaving`, each name fades as the edge
    /// sets off, gone before it gets there; coming, a name that had faded comes back.
    func travelEdge(from: CGFloat, to: CGFloat, curve: Tokens.Motion.Curve, leaving: Bool) {
        let parts = widenedParts(drawn: leaving)
        let shown = parts.names.map { ($0.view.layer?.presentation() ?? $0.view.layer)?.opacity ?? 1 }
        endEdgeTravel()
        let now = CACurrentMediaTime(), slow = Tokens.Motion.debugSlowdown
        for (name, shown) in zip(parts.names, shown) {
            guard let layer = name.view.layer else { continue }
            let end: Float = leaving ? 0 : layer.opacity
            guard shown != end else { continue }
            let change = CABasicAnimation(keyPath: "opacity")
            change.fromValue = shown
            change.toValue = end
            change.duration = max(Tokens.Motion.minimumDuration, (leaving ? fadeTime(name.frame, from: from, to: to, curve: curve) : Tokens.Motion.crossfade) * slow)
            // From the moment the edge starts, however late it's drawn.
            change.beginTime = layer.convertTime(now, from: nil)
            change.fillMode = .both
            change.isRemovedOnCompletion = !leaving
            layer.add(change, forKey: "widen.opacity")
            travelled.add(name.view)
        }
        for (view, frame) in parts.wide {
            guard let layer = view.layer else { continue }
            let start = view.convert(reach(frame, edge: from), from: self), end = view.convert(reach(frame, edge: to), from: self)
            let anchor = layer.anchorPoint.x, home = layer.bounds.minX + anchor * layer.bounds.width
            // The layer's own points stay where they are in the sidebar; only how far it reaches changes.
            func position(_ bounds: NSRect) -> NSPoint { NSPoint(x: layer.position.x + bounds.minX + anchor * bounds.width - home, y: layer.position.y) }
            func shadow(_ bounds: NSRect) -> CGPath {
                let radius = min(layer.cornerRadius, bounds.width / 2, bounds.height / 2)
                // A solid shadow shows through a translucent card as the column widens or tucks.
                if view is SidebarRowView || view is FavoriteTile || view is SelectionCardView {
                    return Self.cardShadowPath(in: bounds, cornerRadius: radius)
                }
                return CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
            }
            var moves: [(String, Any, Any)] = [("bounds", NSValue(rect: start), NSValue(rect: end)), ("position", NSValue(point: position(start)), NSValue(point: position(end)))]
            if layer.shadowPath != nil { moves.append(("shadowPath", shadow(start), shadow(end))) }
            for (key, a, b) in moves {
                let move = CABasicAnimation(keyPath: key)
                move.fromValue = a
                move.toValue = b
                move.duration = curve.duration * slow
                move.timingFunction = curve.timing
                move.beginTime = layer.convertTime(now, from: nil)
                move.fillMode = .both
                // Going back it holds at the tile until the column is laid out.
                move.isRemovedOnCompletion = !leaving
                layer.add(move, forKey: "widen." + key)
            }
            travelled.add(view)
        }
    }

    /// The travel is over, or cut short: every part as it's laid out.
    func endEdgeTravel() {
        for view in travelled.allObjects { Self.travelKeys.forEach { view.layer?.removeAnimation(forKey: $0) } }
        travelled.removeAllObjects()
    }

    #if DEBUG
    private var debugHeld: [(view: NSView, frame: NSRect, own: NSRect, alpha: CGFloat?)] = []

    /// The way back at rest for pictures, `time` of the curve's own: each name as faded, the edge where it is then.
    func debugTravel(at time: CGFloat, from: CGFloat, to: CGFloat, curve: Tokens.Motion.Curve) {
        if debugHeld.isEmpty {
            let parts = widenedParts()
            debugHeld = parts.names.map { ($0.view, $0.frame, $0.view.frame, $0.view.alphaValue) } + parts.wide.map { ($0.view, $0.frame, $0.view.frame, nil) }
        }
        let edge = from + (to - from) * curve.progress(at: time)
        for held in debugHeld {
            if let alpha = held.alpha {
                let fade = fadeTime(held.frame, from: from, to: to, curve: curve)
                held.view.alphaValue = fade > 0 ? alpha * max(0, 1 - time * curve.duration / fade) : 0
                continue
            }
            guard let parent = held.view.superview else { continue }
            held.view.frame = parent.convert(reach(held.frame, edge: edge), from: self)
        }
    }

    func debugTravelEnd() {
        for held in debugHeld {
            if let alpha = held.alpha { held.view.alphaValue = alpha } else { held.view.frame = held.own }
        }
        debugHeld = []
    }

    /// The names a travel fades, and the parts that reach with the edge.
    /// Where each name is drawn, in the sidebar's terms.
    var debugNameExtents: [(view: NSView, frame: NSRect)] { widenedParts().names }
    var debugWidenedParts: (names: [NSView], wide: [NSView]) { let parts = widenedParts(); return (parts.names.map(\.view), parts.wide.map(\.view)) }
    #endif
    /// The space you're in at the column's foot: its menu has the spaces, then what the + adds.
    let foldedSpaceButton = SpaceDotView(spaceID: UUID())
    /// Over the key while the lists slide between spaces: the other space's key, the two cross-fading with the lists.
    private let foldedSpaceGhost = SpaceDotView(spaceID: UUID())
    /// The traffic lights' side, and from the first one's top to the last one's foot stacked in the column (set by the
    /// window, in full screen too).
    var trafficLightSide: CGFloat = 14 { didSet { if trafficLightSide != oldValue { needsLayout = true } } }
    var trafficLightsStack: CGFloat = WindowChromeMetrics.fallbackTrafficLightsWidth { didSet { if trafficLightsStack != oldValue { needsLayout = true } } }
    /// Where the column's name labels go, and whether something bigger is showing there (a hover card, a menu).
    var foldedLabelHost: (() -> NSView?)?
    var foldedLabelBlocked: (() -> Bool)?
    /// The spaces to switch to, and what the + adds, for the folded space button's menu.
    var foldedSpaceMenu: (() -> [MenuPanel.Entry])?
    private var foldedLabel: FoldedLabel?
    private var foldedTracking: NSTrackingArea?
    /// What moves to the bar above the page: the three buttons in order, then the address.
    var addressButtons: [IconButton] { [backButton, forwardButton, reloadButton] }
    private var addressViews: [NSView] { addressButtons + [address] }
    private var sizeObserver: NSObjectProtocol?
    isolated deinit { sizeObserver.map(NotificationCenter.default.removeObserver) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for pane in [main, panes.left, panes.right] {
            pane.list.unfoldForRename = { [weak self] item in self?.unfoldForRename(item) }
            // Picked up while the lists slide: the switch lands first, so the row is carried in the sidebar's own list.
            pane.list.onDragWillStart = { [weak self] in self?.endHandOff(showing: nil) }
            pane.list.onTileFocus = { [weak self] _, tile, focused in self?.tileFocused(tile, focused) }
        }

        for button in [sidebarButton, backButton, forwardButton, reloadButton] { addSubview(button) }
        trafficLightsPicture.imageScaling = .scaleNone
        trafficLightsPicture.isHidden = true
        addSubview(trafficLightsPicture)
        swipeAddress.isHidden = true
        addressClip.inert = swipeAddress
        addressClip.addSubview(swipeAddress)
        addressClip.addSubview(address)
        addSubview(addressClip)
        favoritesScroll.drawsBackground = false
        favoritesScroll.hasHorizontalScroller = false
        favoritesScroll.useSlimScroller()
        favoritesScroll.horizontalScrollElasticity = .none
        favoritesScroll.verticalScrollElasticity = .none
        favoritesScroll.automaticallyAdjustsContentInsets = false
        // Room above and right of the grid for a favorite's × on its corner; the tiles stay where they were.
        let out = FavoriteTile.badgeOverhang
        favoritesScroll.contentInsets = NSEdgeInsets(top: out, left: 0, bottom: 0, right: 0)
        favoritesScroll.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: out)
        favoritesScroll.contentView.postsBoundsChangedNotifications = true
        favoritesScroll.documentView = favorites
        favoritesScroll.wantsLayer = true
        favoritesScroll.layer?.mask = favoritesFade
        addSubview(favoritesScroll)
        NotificationCenter.default.addObserver(self, selector: #selector(favoritesScrolled), name: NSView.boundsDidChangeNotification, object: favoritesScroll.contentView)
        favorites.onHeightChange = { [weak self] in self?.tilesHeightChanged(gliding: $0) }
        // Inside the favorites' grid, so the two scroll as one.
        pinnedTiles.isHidden = true
        pinnedTiles.onHeightChange = { [weak self] in self?.tilesHeightChanged(gliding: $0) }
        pinnedLine.isHidden = true
        favorites.addSubview(pinnedLine)
        favorites.addSubview(pinnedTiles)
        favorites.below = pinnedTiles
        for grid in [favorites, pinnedTiles] {
            grid.isInList = { [weak self] point in self?.list.isPointInPinnedSection(point) == true }
            grid.dropAccent = { [weak self] in self?.dropAccent }
            grid.onTileFocus = { [weak self] tile, focused in self?.tileFocused(tile, focused) }
        }
        list.pinnedTile = { [weak self] id in self?.pinnedTiles.tile(for: id) }
        // Settings › Sidebar › Sidebar size: the address and favorites take their new heights, the list moves.
        sizeObserver = NotificationCenter.default.addObserver(forName: Tokens.Sidebar.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.needsLayout = true
                // The spaces' icons take their new size even where their keys keep theirs.
                self?.dots.forEach { $0.needsLayout = true }
            }
        }

        main.scroll.isHidden = false
        main.list.fillsAhead = false
        addSubview(scrollView)
        addSubview(panes.left.scroll)
        addSubview(panes.right.scroll)
        // One set of spare rows for the three lists: a row one lets go can show in another.
        panes.left.list.spares = list.spares
        panes.right.list.spares = list.spares
        topSeparator.alphaValue = 0
        addSubview(topSeparator)
        // Any of the three lists can be the one on show (`endHandOff`): each is watched, and only that one counts.
        for pane in [main, panes.left, panes.right] {
            // Making room for the tiles, the list is where it's going, over a tab's hover and its drop alike.
            pane.list.isAboveGoal = { [weak self] point in
                guard let self, self.glides != 0 else { return false }
                return self.convert(point, from: nil).y < self.listGoal.minY
            }
            NotificationCenter.default.addObserver(self, selector: #selector(listScrolled(_:)), name: NSView.boundsDidChangeNotification, object: pane.scroll.contentView)
            // Tabs opened or closed: the fade at the list's foot shows only while some run on under it.
            pane.list.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(listScrolled(_:)), name: NSView.frameDidChangeNotification, object: pane.list)
        }

        updateCard.isHidden = true
        addSubview(updateCard)
        addSubview(playerDock, positioned: .below, relativeTo: updateCard)
        playerDock.onEmptied = { [weak self] in self?.dockChanged(animated: true) }

        bottomBar.addSubview(dotStrip)
        bottomBar.addSubview(downloadsButton)
        miniButton.addSubview(miniBadge)
        bottomBar.addSubview(miniButton)
        bottomBar.addSubview(newSpaceButton)
        foldedSpaceButton.isHidden = true
        foldedSpaceButton.onClick = { [weak self] _ in self?.showFoldedSpaceMenu() }
        foldedSpaceButton.onRightClick = { [weak self] _ in
            guard let self else { return nil }
            return self.delegate?.sidebarSpaceMenu(for: self.foldedSpaceButton.spaceID)
        }
        bottomBar.addSubview(foldedSpaceButton)
        foldedSpaceGhost.isHidden = true
        foldedSpaceGhost.setAccessibilityElement(false)
        bottomBar.addSubview(foldedSpaceGhost)
        addSubview(bottomBar)
        downloadsButton.onClick = { [weak self] _ in
            guard let self else { return }
            self.delegate?.sidebarShowDownloads(from: self.downloadsButton)
        }
        miniButton.onClick = { [weak self] _ in
            guard let self else { return }
            self.delegate?.sidebarShowMinis(from: self.miniButton)
        }
        // A menu, as Arc's + is: a tab, a folder or a space, which a single space has no other button for.
        // Its menu opens as the press goes down, as a pop-up button's does.
        newSpaceButton.clicksOnMouseDown = true
        newSpaceButton.onClick = { [weak self] _ in self?.showAddMenu() }
        address.onClick = { [weak self] _ in self?.delegate?.sidebarOpenCommandBar() }
        themeToken = Brand.themeChanged.observe { [weak self] in Tokens.Motion.withoutAnimation { self?.tintDownloadsRing() } }
        // A finger held where a right-click opens the blank menu opens it too.
        TouchGestures.addMenuPress(to: self) { [weak self] event in _ = self?.showBlankMenu(for: event) }
        if TouchGestures.isAvailable { addTouchSwipe() }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    /// What the + says it does, for its tooltip and VoiceOver.
    static var addTip: String {
        String(localized: "New Tab, Folder or Space", comment: "Tooltip of the + button at the bottom of the sidebar: opens a menu to add a tab, a folder or a space.")
    }

    /// Opens just above the +, its trailing edge on the button's, so it covers neither the button nor the spaces.
    /// Clicked again while it's open, the + closes it.
    func showAddMenu() {
        if let open = MenuPanel.current, open.anchor === newSpaceButton { open.close(); return }
        guard let entries = delegate?.sidebarAddMenu(), !entries.isEmpty else { return }
        let button = newSpaceButton
        button.isSelected = true
        MenuPanel.show(entries, from: button, placement: .aboveTrailing) { [weak button] in button?.isSelected = false }
    }

    /// Right-click where no row or button has a menu of its own (below the tabs, between the favorites, the bar at
    /// the bottom): what you'd make here, in the same menu as the +. Not on the address or the buttons above it,
    /// which belong to the page. On the + itself, its own menu.
    func showBlankMenu(for event: NSEvent) -> Bool {
        guard isBelowTheTop(event) else { return false }
        if !newSpaceButton.isHidden, newSpaceButton.bounds.contains(newSpaceButton.convert(event.locationInWindow, from: nil)) {
            showAddMenu()
            return true
        }
        guard let entries = delegate?.sidebarBlankMenu(), !entries.isEmpty else { return false }
        MenuPanel.show(entries, from: self, placement: .at(event.locationInWindow))
        return true
    }

    /// Below the address or the top row, which belong to the page and the title bar.
    private func isBelowTheTop(_ event: NSEvent) -> Bool {
        convert(event.locationInWindow, from: nil).y >= (!holdsAddress ? contentTop : isFolded ? foldedHead().bottom : address.frame.maxY)
    }

    /// A plain press on empty sidebar space lets go of picked rows and picked cards, as in a Finder list; ⌘ and ⇧ keep them.
    func letGoOfPickedRows(for event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .shift]).isEmpty, isBelowTheTop(event) else { return }
        list.clearMarks()
        list.clearPickedCards?()
    }

    /// The empty space's menu for a press on it, which goes on through the menu.
    private func pressOpensBlankMenu(_ event: NSEvent) -> Bool {
        var shown = false
        MenuPanel.opening(from: event) { shown = showBlankMenu(for: event) }
        return shown
    }

    override func rightMouseDown(with event: NSEvent) {
        if !pressOpensBlankMenu(event) { super.rightMouseDown(with: event) }
    }

    override func rightMouseDragged(with event: NSEvent) {
        if !MenuPanel.pressDragged(event) { super.rightMouseDragged(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if !MenuPanel.pressReleased(event) { super.rightMouseUp(with: event) }
    }

    /// The sidebar acts as the title bar: drag to move, double-click to zoom (or the system setting). Control-click is a
    /// right-click. Double-click in empty tab space opens a new tab, as in Arc (#262), unless turned off.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), pressOpensBlankMenu(event) { return }
        letGoOfPickedRows(for: event)
        // The first click was on a × that has gone with its tab.
        if InteractiveView.continuesButtonPress(event) { return }
        let clicks = TouchDoubleTap.clickCount(for: event)
        if clicks == 2, Self.doubleClickOpensNewTab, isInList(event) {
            delegate?.sidebarDoubleClickedBlank()
            return
        }
        window?.titleBarMouseDown(event, clicks: clicks)
    }

    override func mouseDragged(with event: NSEvent) {
        if !MenuPanel.pressDragged(event) { super.mouseDragged(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        if !MenuPanel.pressReleased(event) { super.mouseUp(with: event) }
    }

    /// Settings › Sidebar › Pinned tabs as tiles (#539). Off by default.
    static var pinnedTabsAsTiles: Bool {
        get { UserDefaults.standard.bool(forKey: pinnedTilesKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: pinnedTilesKey)
            NotificationCenter.default.post(name: pinnedTilesChanged, object: nil)
        }
    }
    static let pinnedTilesKey = "PinnedTabsAsTiles"
    static let pinnedTilesChanged = Notification.Name("PinnedTabsAsTilesChanged")

    /// Settings › Privacy › Show Favorites and pinned tabs in private windows (#885). On by default.
    static var pinsInPrivateWindows: Bool {
        get { UserDefaults.standard.object(forKey: privatePinsKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: privatePinsKey)
            NotificationCenter.default.post(name: privatePinsChanged, object: nil)
        }
    }
    static let privatePinsKey = "PinsInPrivateWindows"
    static let privatePinsChanged = Notification.Name("PinsInPrivateWindowsChanged")

    /// Whether a window shows your favorites, pinned tabs and folders: a private one not with the setting off.
    static func showsSavedPages(isPrivate: Bool) -> Bool { !isPrivate || pinsInPrivateWindows }

    /// A favorite's or pinned page's tile.
    func tile(for bookmarkID: UUID) -> NSView? { favorites.tile(for: bookmarkID) ?? pinnedTiles.tile(for: bookmarkID) }

    /// The gap above and below the line between the favorites and the pinned tiles.
    static let pinnedLineGap = Tokens.Space.x2

    /// Settings › Sidebar › Double-click the sidebar for a new tab. On by default.
    static var doubleClickOpensNewTab: Bool {
        get { UserDefaults.standard.object(forKey: "sidebarDoubleClickNewTab") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sidebarDoubleClickNewTab") }
    }

    /// A press in empty tab list space (rows would have taken it). Not the top row, address or bottom bar, which stay
    /// title bar.
    private func isInList(_ event: NSEvent) -> Bool {
        !scrollView.isHidden && scrollView.frame.contains(convert(event.locationInWindow, from: nil))
    }

    @objc private func listScrolled(_ note: Notification) {
        guard note.object as AnyObject? === scrollView.contentView || note.object as AnyObject? === list else { return }
        list.pinHeader()
        updateBottomFade()
        updateTopSeparator()
    }

    private func updateTopSeparator() {
        // Below the pinned space name.
        // In the folded column, as wide as its other lines.
        let inset = Tokens.Sidebar.edge + (isFolded ? Tokens.Space.x1 : Tokens.Sidebar.edge)
        let line = NSRect(x: inset, y: scrollView.frame.minY + list.headerHeight, width: bounds.width - inset * 2, height: Tokens.Metric.hairline)
        if topSeparator.frame != line { topSeparator.frame = line }
        let shows = !isFolded && scrollView.contentView.bounds.minY > 1
        if (topSeparator.alphaValue > 0) != shows {
            Tokens.Motion.animate(Tokens.Motion.feedback) { self.topSeparator.animator().alphaValue = shows ? 1 : 0 }
        }
    }

    // MARK: Layout

    /// The top row across the sidebar's width, x only: the toggle, and back, forward and reload, in that order.
    /// The toggle sits right after the traffic lights, where Arc and Safari put it, its glyph `Sidebar.lightsGap`
    /// after them (the button's own padding inside that); without them (full screen) it starts the row,
    /// `Sidebar.edge` in. Back, forward and reload are at the trailing end, their glyphs a button apart, reload centered
    /// over the address field's Site Controls button. A sidebar on the right has the same row, the
    /// lights at its left end, as Arc's has (#166).
    /// `mirrored` (on the right, with the bar above the page holding the address and the lights): the mirror image,
    /// the toggle at the sidebar's outer (right) end, where the bar keeps it while the sidebar is hidden, and back
    /// (when they're there) where reload is on the left, mirrored.
    static func topRowFrames(width: CGFloat, trafficLightsWidth: CGFloat, onRight: Bool, mirrored: Bool = false) -> (toggle: NSRect, buttons: [NSRect]) {
        let b = toolbarButton, pad = Tokens.Sidebar.edge
        func at(_ x: CGFloat) -> NSRect { NSRect(x: x, y: 0, width: b, height: b) }
        // Reload stands right over the Site Controls button at the address field's end, centered on it, as the lights
        // stand over the lock at its start.
        let controlsMid = width - pad - AddressView.siteControlsCenterFromEnd
        let x = round(controlsMid - b / 2)
        if mirrored {
            // Back where reload is on the left, mirrored.
            let back = width - (x + b)
            return (at(width - pad - b), (0..<3).map { at(back + CGFloat($0) * b) })
        }
        let glyph = Tokens.Symbol.inkSize(toggleSymbol(onRight: onRight), size: Tokens.Sidebar.glyph).width
        let lead = trafficLightsWidth > 0 ? round(trafficLightsX + trafficLightsWidth + Tokens.Sidebar.lightsGap - (b - glyph) / 2) : pad
        return (at(lead), (0..<3).map { at(x - CGFloat(2 - $0) * b) })
    }

    /// Where the traffic lights start, from the sidebar's left edge.
    static var trafficLightsX: CGFloat { WindowChromeMetrics.defaultLightsX }

    /// The y position (from the top) where the traffic lights should be centered: midway down to the address when the
    /// sidebar holds it, so the row has as much room above as below; on the bar's line when the bar holds it.
    var trafficLightCenterY: CGFloat { (holdsAddress ? Tokens.Sidebar.addressTop / 2 : TopBarView.geometry(for: window).midY) + topRowDrop }
    /// How far the top row sits below its usual line: framed, the bar above the page starts the frame's inset down,
    /// and the lights and the sidebar's toggle stay on its middle line with its buttons (set by the window).
    var topRowDrop: CGFloat = 0 { didSet { if topRowDrop != oldValue { needsLayout = true } } }

    override func layout() {
        super.layout()
        if isFolded { layoutFolded(); refreshHoverSoon(); return }
        defer { if showsSpaceNumbers { layoutSpaceHints() } }
        let pad = Tokens.Sidebar.edge
        let width = bounds.width
        let rowCenter = trafficLightCenterY
        let button = Self.toolbarButton
        let row = Self.topRowFrames(width: width, trafficLightsWidth: trafficLightsWidth, onRight: isOnRight, mirrored: isOnRight && !holdsAddress)
        func onLine(_ rect: NSRect) -> NSRect { NSRect(x: rect.minX, y: rowCenter - button / 2, width: button, height: button) }
        for (b, rect) in zip([backButton, forwardButton, reloadButton], row.buttons) where holdsAddress { b.frame = onLine(rect) }
        sidebarButton.frame = onLine(row.toggle)
        addressClip.frame = bounds
        if holdsAddress {
            address.frame = NSRect(x: pad, y: Tokens.Sidebar.addressTop, width: width - pad * 2, height: Tokens.Sidebar.addressHeight)
        }
        // With the address above the page, the favorites (or the tabs, without any) start where the page does.
        let topEdge = holdsAddress ? address.frame.maxY + Tokens.Space.x2 : contentTop

        let bottomHeight = Tokens.Sidebar.bottomBarHeight
        // Its buttons sit as far from the bottom edge as from the side.
        let buttonInset = (bottomHeight - Tokens.Sidebar.button) / 2
        bottomBar.frame = NSRect(x: 0, y: bounds.height - bottomHeight + buttonInset - pad, width: width, height: bottomHeight)
        let gridWidth = width - pad * 2
        let ownHeight = favorites.preferredHeight(for: gridWidth), pinnedHeight = pinnedTiles.preferredHeight(for: gridWidth)
        let lineRoom = ownHeight > 0 && pinnedHeight > 0 ? Self.pinnedLineGap * 2 + Tokens.Metric.hairline : 0
        let gridHeight = ownHeight + lineRoom + pinnedHeight
        // Where the tab list starts under favorites this tall.
        func listStart(_ favoritesHeight: CGFloat) -> CGFloat {
            favoritesHeight > 0 ? topEdge + favoritesHeight + Tokens.Sidebar.sectionGap
                : holdsAddress ? topEdge - Tokens.Space.x2 + Tokens.Sidebar.sectionGap : topEdge
        }
        // The docked video shows only where the tab list keeps its rows under it: at 16:9 at least, taller for a
        // taller picture where there's room.
        let plain = bottomFrames(dock: false)
        let plainList = plain.listBottom - listStart(min(gridHeight, Self.favoritesCap(room: plain.listBottom - topEdge)))
        let listRows = MiniPlayerLayout.dockListRows
        let least = Tokens.Sidebar.rowHeight * listRows + Tokens.Sidebar.rowGap * (listRows - 1)
        // Whether it fits is told as with one now-playing row, the video's own, whatever rows come and go.
        let oneRow = plain.listBottom + CGFloat(nowPlayingCards.count - 1) * (Tokens.Sidebar.nowPlayingHeight + Tokens.Space.x1)
        let fitList = oneRow - listStart(min(gridHeight, Self.favoritesCap(room: oneRow - topEdge)))
        let fit = MiniPlayerLayout.dockFits(spare: fitList - MiniPlayerLayout.dockSize(width: gridWidth).height - Tokens.Sidebar.rowGap - least,
                                            fitted: dockFitsKnown ? dockFits : nil)
        if bounds.height > 0 { dockFitsKnown = true }
        if fit != dockFits {
            dockFits = fit
            // The mini player docks or floats by it, once this layout is done.
            DispatchQueue.main.async { [weak self] in self?.onDockFits?() }
        }
        playerDock.slot = MiniPlayerLayout.dockSlot(width: gridWidth, aspect: playerDock.aspect, room: plainList, gap: Tokens.Sidebar.rowGap, least: least)
        dockShows = playerDock.isWanted && !playerDock.isFolded && dockFits
        // Over the rows until its page is in it: room is made only then.
        dockOpen = dockShows && !playerDock.isOverlay
        // The docked video's row is its caption: its controls are the card's.
        let captioned = dockShows && (playerDock.card != nil || playerDock.isReserved) ? playerDock.tab : nil
        for card in nowPlayingCards where !card.isLeaving { card.isCaption = captioned != nil && card.tab === captioned }
        let frames = bottomFrames(dock: dockOpen)
        let dockFrame = dockShows && !dockOpen ? bottomFrames(dock: true).dock : frames.dock
        let favoritesHeight = min(gridHeight, Self.favoritesCap(room: frames.listBottom - topEdge))
        favorites.isHidden = gridHeight == 0
        favorites.reachAbove = holdsAddress && favorites.tileIDs.isEmpty ? Tokens.Space.x4 : Tokens.Space.x2
        favoritesScroll.isHidden = gridHeight == 0
        let out = FavoriteTile.badgeOverhang
        favoritesScroll.frame = NSRect(x: pad, y: topEdge - out, width: width - pad * 2 + out, height: favoritesHeight + out)
        favoritesScroll.verticalScrollElasticity = gridHeight > favoritesHeight ? .allowed : .none
        favorites.frame = NSRect(x: 0, y: 0, width: gridWidth, height: gridHeight)
        pinnedTiles.isHidden = pinnedHeight == 0
        pinnedTiles.frame = NSRect(x: 0, y: ownHeight + lineRoom, width: gridWidth, height: pinnedHeight)
        pinnedLine.isHidden = lineRoom == 0
        pinnedLine.frame = NSRect(x: 0, y: ownHeight + Self.pinnedLineGap, width: gridWidth, height: Tokens.Metric.hairline)
        updateFavoritesFade()
        let listTop = listStart(favoritesHeight)
        for (card, frame) in zip(nowPlayingCards, frames.nowPlaying) {
            // A new row starts where it goes, fading in there; the others move.
            if card.frame == .zero { Tokens.Motion.withoutAnimation { card.frame = frame } } else { card.frame = frame }
        }
        playerDock.isHidden = !playerDock.isWanted
        // Coming into sight, the slot is at its place at once while the rows around it move: what's in it shows
        // itself there (the card fades in as it's presented; an empty drop target fades in).
        let appearing = dockShows && !playerDock.isShown
        if appearing {
            Tokens.Motion.withoutAnimation {
                playerDock.frame = dockFrame
                if playerDock.card != nil || playerDock.isReserved { playerDock.alphaValue = 1 }
            }
        } else {
            playerDock.frame = dockFrame
        }
        // Folded, the card plays on in the window, out of sight.
        playerDock.alphaValue = dockShows ? 1 : 0
        playerDock.isShown = dockShows
        updateCard.frame = frames.update
        let listBottom = frames.listBottom
        let goal = NSRect(x: pad, y: listTop, width: width - pad * 2, height: listBottom - listTop)
        // On its way there already: a layout meanwhile, with nothing moved, lets it arrive.
        if glides == 0 || goal != listGoal || scrollView.frame.minX != goal.minX || scrollView.frame.width != goal.width { scrollView.frame = goal }
        listGoal = goal
        updateTopSeparator()
        if list.frame.width != scrollView.contentSize.width {
            list.setFrameSize(NSSize(width: scrollView.contentSize.width, height: max(list.frame.height, scrollView.contentSize.height)))
        }
        layoutBottomBar()
        updateBottomFade()
        placePanes()
        followLists()
        refreshVisibleIconPrefetch()
    }

    private func updateBottomFade() {
        Self.fade(bottomFade, for: scrollView, list: list)
    }

    /// The most of `room` (from the grid's top to the list's foot) the favorites take: whole rows in half of it, at
    /// least one. Past that the grid scrolls.
    static func favoritesCap(room: CGFloat) -> CGFloat {
        let gap = Tokens.Sidebar.favoriteGap, stride = FavoritesView.tileHeight + gap
        let rows = max(1, Int((room / 2 + gap) / stride))
        return CGFloat(rows) * stride - gap
    }

    private func updateFavoritesFade() {
        // The room above the grid shows only a ×; scrolled, tiles passing under it are hidden there.
        let top = favoritesScroll.contentInsets.top
        Self.fade(favoritesFade, for: favoritesScroll, list: favorites, top: top, clearsTop: favoritesScroll.contentView.bounds.minY > -top + 0.5)
    }

    @objc private func favoritesScrolled() {
        updateFavoritesFade()
        favorites.prefetchVisibleIcons()
        pinnedTiles.prefetchVisibleIcons()
    }

    /// Wider than the list by the sidebar's edge.
    private static func fadeFrame(of scrollView: NSScrollView) -> NSRect { scrollView.bounds.insetBy(dx: -Tokens.Sidebar.edge, dy: 0) }

    /// Fade tabs at the bottom of a list only; the top has the pinned space name and its hairline.
    private static func fade(_ mask: CAGradientLayer, for scrollView: NSScrollView, list: NSView, top: CGFloat = 0, clearsTop: Bool = false) {
        let bounds = scrollView.bounds
        let clip = scrollView.contentView.bounds
        let moreBelow = list.frame.height - clip.maxY > 1
        let fade = bounds.height > 0 ? min(Tokens.Space.x6 / bounds.height, 0.5) : 0
        let clear = NSColor.clear.cgColor, solid = NSColor.black.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = fadeFrame(of: scrollView)
        // Drawn top to bottom in the list's own terms; the gradient's y runs the other way in an unflipped layer.
        let band = bounds.height > 0 ? Double(top / bounds.height) : 0
        mask.colors = [clearsTop ? clear : solid, clearsTop ? clear : solid, solid, solid, moreBelow ? clear : solid]
        mask.locations = [0, NSNumber(value: band), NSNumber(value: band), NSNumber(value: Double(1 - fade)), 1]
        let flipped = scrollView.layer?.isGeometryFlipped == true || scrollView.isFlipped
        mask.startPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
        mask.endPoint = CGPoint(x: 0.5, y: flipped ? 1 : 0)
        CATransaction.commit()
    }

    private func layoutBottomBar() {
        let button = Tokens.Sidebar.button
        // Downloads' glyph centered on the icon column, + mirrored at the other end.
        let pad = round(Tokens.Sidebar.iconColumn + Tokens.Sidebar.favicon / 2 - button / 2)
        let h = bottomBar.bounds.height
        downloadsButton.frame = NSRect(x: pad, y: (h - button) / 2, width: button, height: button)
        placeDownloadsRing()
        newSpaceButton.frame = NSRect(x: bottomBar.bounds.width - pad - button, y: (h - button) / 2, width: button, height: button)
        // Zigzag Mini right after Downloads, a button's width on, as the top row's buttons follow each other.
        miniButton.frame = NSRect(x: downloadsButton.frame.maxX, y: (h - button) / 2, width: button, height: button)
        let lead = miniButton.isHidden ? downloadsButton.frame.maxX : miniButton.frame.maxX
        let available = newSpaceButton.frame.minX - lead - Tokens.Space.x2
        dotStrip.frame = NSRect(x: lead + Tokens.Space.x1, y: 0, width: max(0, available), height: h)
        // Never smaller than a comfortable target; past that, the row scrolls.
        let keys = dots + [theirSpaceDot].compactMap { $0 }
        let dotSize = Tokens.Sidebar.spaceKeyWidth(available: available, count: keys.count, hasIcons: keys.contains { $0.icon != nil },
                                                   smallest: DotStrip.smallest, size: Tokens.Sidebar.size)
        let total = CGFloat(keys.count) * dotSize
        dotStrip.contentWidth = total
        var x = max(0, (available - total) / 2)
        for dot in keys {
            let frame = NSRect(x: x, y: (h - dotSize) / 2, width: dotSize, height: dotSize)
            if glidesDots, dot.frame.size == frame.size { Tokens.Motion.glide(dot, to: frame) } else { dot.frame = frame }
            x += dotSize
        }
        guard let current = dots.first(where: \.isSelected) else { return }
        let place = CurrentDot(space: current.spaceID, frame: current.frame, rowWidth: dotStrip.bounds.width)
        guard place != revealedDot else { return }
        revealedDot = place
        dotStrip.reveal(current.frame)
    }

    /// The current space's dot as last brought into sight: a row you scroll stays put until one of these changes.
    private struct CurrentDot: Equatable { let space: UUID, frame: NSRect, rowWidth: CGFloat }
    private var revealedDot: CurrentDot?

    /// The foot's buttons as rows while the column is widened (#1010): the space you're in, Zigzag Mini and Downloads,
    /// each where the column has it.
    private lazy var controlRows: [FoldedControlRow] = ([foldedSpaceButton, miniButton, downloadsButton] as [InteractiveView]).map { button in
        // Commands are named in the quiet ink New Tab has; the space, a place, in a row's.
        let row = FoldedControlRow(button: button, quiet: button !== foldedSpaceButton)
        row.isHidden = true
        (button.superview ?? self).addSubview(row, positioned: .below, relativeTo: button)
        return row
    }

    /// A button's name on its row, in the words its tip has.
    private func controlName(_ button: InteractiveView) -> String {
        if button === downloadsButton { return String(localized: "Downloads", comment: "Tooltip of the sidebar's downloads button.") }
        if button === miniButton { return MiniWindowController.name }
        return Library.shared.space(foldedSpaceButton.spaceID)?.name ?? ""
    }

    /// The rows show or go; showing, each button leaves the hover to its row.
    private func showControlRows(_ shows: Bool) {
        for row in controlRows {
            guard let button = row.button else { continue }
            let own = shows && !button.isHidden
            row.isHidden = !own
            button.isInert = own
            // A row put away under the pointer gets no exit: it's not left hovered or pressed for the next widening.
            guard own else { row.isHovered = false; row.isPressed = false; continue }
            let name = controlName(button)
            if row.title.stringValue != name { row.title.stringValue = name; row.needsLayout = true }
            // Its menu as the button's: Zigzag's drawn one, and held open where the button's is.
            if row.drawsMenu != button.drawsMenu { row.drawsMenu = button.drawsMenu }
            if row.holdOpensMenu != button.holdOpensMenu { row.holdOpensMenu = button.holdOpensMenu }
        }
    }

    /// Each row on its button's line, across the sidebar.
    private func placeControlRows(pad: CGFloat, across: CGFloat) {
        for row in controlRows where !row.isHidden {
            guard let button = row.button, let parent = row.superview else { continue }
            let height = Tokens.Sidebar.foldedTile
            row.frame = NSRect(x: parent.convert(NSPoint(x: pad, y: 0), from: self).x, y: button.frame.midY - height / 2, width: across, height: height)
            row.iconTrailing = isOnRight
        }
    }

    #if DEBUG
    var debugControlRows: [FoldedControlRow] { controlRows }
    #endif

    /// The folded column's head: widened, the open sidebar's top row and address where the open sidebar has them, with
    /// the lights' column kept clear. The same at rest and widened.
    private struct FoldedHead {
        var toggle: NSRect
        /// Back, Forward and Reload.
        var buttons: [NSRect]
        var address: NSRect
        /// Under the lights and the address; the first tile is `Sidebar.foldedHeadGap` below.
        var bottom: CGFloat
    }

    private func foldedHead() -> FoldedHead {
        let b = Self.toolbarButton, pad = Tokens.Sidebar.edge, column = Tokens.Sidebar.foldedWidth, width = bounds.width
        let center = trafficLightCenterY, hasLights = trafficLightsWidth > 0
        let row = Self.topRowFrames(width: width, trafficLightsWidth: trafficLightsWidth, onRight: isOnRight, mirrored: isOnRight)
        // Right after the lights; without them (full screen) in the column, in their place.
        let near = hasLights ? column : round((column - b) / 2)
        let toggle = NSRect(x: isOnRight ? width - near - b : near, y: center - b / 2, width: b, height: b)
        let lead = hasLights ? column : pad
        let address = NSRect(x: isOnRight ? pad : lead, y: Tokens.Sidebar.addressTop, width: max(0, width - lead - pad), height: Tokens.Sidebar.addressHeight)
        return FoldedHead(toggle: toggle, buttons: row.buttons.map { NSRect(x: $0.minX, y: center - b / 2, width: b, height: b) }, address: address,
                          bottom: round(max(center - trafficLightSide / 2 + trafficLightsStack, address.maxY)))
    }

    /// The column: the lights' room, then the tiles, Downloads and the space key at its foot. Every icon on the docked
    /// sidebar's icon column.
    private func layoutFolded() {
        let pad = Tokens.Sidebar.edge, width = bounds.width, b = Self.toolbarButton
        let tile = Tokens.Sidebar.foldedTile
        matchColumnTitles()
        // Keep the icon column against the outside edge. Titles use the remaining room,
        // but only widening over the page brings out the full address and navigation controls.
        let titled = isWidened || showsCompactTitles
        let column = Tokens.Sidebar.foldedWidth, across = titled ? max(tile, width - pad * 2) : tile
        let columnX = titled && isOnRight ? width - column : 0
        // The bar above the page has its own toggle and the page's buttons, not ours to place.
        let head = foldedHead(), inColumn = isWidened || trafficLightsWidth == 0
        sidebarButton.isHidden = !holdsAddress || !inColumn
        sidebarButton.frame = head.toggle
        if holdsAddress {
            for (button, frame) in zip(addressButtons, head.buttons) { button.frame = frame }
            addressButtons.forEach { $0.isHidden = !isWidened }
        }
        addressClip.isHidden = !(isWidened && holdsAddress)
        if isWidened, holdsAddress {
            // The clip is the address's own frame here: across the sidebar it lies over the buttons, and its ground,
            // which moves the window, would take their presses.
            addressClip.frame = head.address
            address.frame = addressClip.bounds
        }
        trafficLightsPicture.isHidden = true
        let lineGap = Tokens.Sidebar.sectionGap / 2
        let topEdge = holdsAddress ? head.bottom + Tokens.Sidebar.foldedHeadGap : contentTop

        // At the foot Downloads in the corner, Zigzag Mini above it while Minis are open, then the space you're in on a
        // tile: as far apart as the tiles above.
        let step = tile + Tokens.Sidebar.foldedGap, under = (tile - b) / 2
        let miniRoom = miniButton.isHidden ? 0 : step, spaceRoom = foldedSpaceButton.isHidden ? 0 : step
        let footHeight = tile + miniRoom + spaceRoom
        bottomBar.frame = NSRect(x: 0, y: bounds.height - pad + under - footHeight, width: width, height: footHeight)
        downloadsButton.frame = NSRect(x: columnX + round((column - b) / 2), y: under, width: b, height: b)
        placeDownloadsRing()
        miniButton.frame = NSRect(x: columnX + round((column - b) / 2), y: step + under, width: b, height: b)
        foldedSpaceButton.frame = NSRect(x: columnX + pad, y: miniRoom + step, width: tile, height: tile)
        foldedSpaceGhost.frame = foldedSpaceButton.frame
        // Widened, each of the foot's buttons is a row: the button where it stands, its name beside it (#1010).
        showControlRows(titled)
        placeControlRows(pad: pad, across: across)

        // The favorites and pinned tiles, at most half the column, then a hairline, then the list.
        let listBottom = bottomBar.frame.minY - Tokens.Space.x2
        let ownHeight = favorites.preferredHeight(for: tile), pinnedHeight = pinnedTiles.preferredHeight(for: tile)
        let lineRoom = ownHeight > 0 && pinnedHeight > 0 ? Tokens.Sidebar.foldedBreak : 0
        let gridHeight = ownHeight + lineRoom + pinnedHeight
        let gridShown = min(gridHeight, max(0, (listBottom - topEdge) / 2))
        favorites.isHidden = gridHeight == 0
        // Folded with no tiles, the list starts above where they would, so the reach is the whole gap under the lights.
        favorites.reachAbove = holdsAddress && favorites.tileIDs.isEmpty ? Tokens.Sidebar.foldedHeadGap : Tokens.Space.x2
        favoritesScroll.isHidden = gridHeight == 0
        let out = FavoriteTile.badgeOverhang
        favoritesScroll.frame = NSRect(x: pad, y: topEdge - out, width: across + out, height: gridShown + out)
        favoritesScroll.verticalScrollElasticity = gridHeight > gridShown ? .allowed : .none
        favorites.frame = NSRect(x: 0, y: 0, width: across, height: gridHeight)
        pinnedTiles.isHidden = pinnedHeight == 0
        pinnedTiles.frame = NSRect(x: 0, y: ownHeight + lineRoom, width: across, height: pinnedHeight)
        pinnedLine.isHidden = lineRoom == 0
        pinnedLine.frame = NSRect(x: Tokens.Space.x1, y: ownHeight + lineGap, width: across - Tokens.Space.x2, height: Tokens.Metric.hairline)
        updateFavoritesFade()
        // A row's gap under what's above, as under a tile; each list keeps the break after it (a hairline under the
        // favorites), so every space's list starts in the same place.
        let above = gridHeight > 0 ? topEdge + gridShown : holdsAddress ? topEdge - Tokens.Sidebar.foldedBreak : nil
        let listTop = above.map { $0 + Tokens.Sidebar.foldedGap } ?? topEdge
        let lead: SidebarListView.FoldedLead = above == nil ? .none : gridHeight > 0 ? .line : .gap
        for pane in [main, panes.left, panes.right] { pane.list.foldedLead = lead }

        // What the docked sidebar shows below its tabs waits for it: the video floats, the update card floats.
        if dockFits {
            dockFits = false
            DispatchQueue.main.async { [weak self] in self?.onDockFits?() }
        }
        dockShows = false
        dockOpen = false
        playerDock.alphaValue = 0
        playerDock.isShown = false
        let away = NSRect(x: width * 4, y: 0, width: max(1, width), height: 1)
        for card in nowPlayingCards { card.frame = away }
        updateCard.frame = away
        topSeparator.alphaValue = 0

        let listHead = listTop - list.headroom
        listGoal = .null
        scrollView.frame = NSRect(x: pad, y: listHead, width: across, height: max(0, listBottom - listHead))
        // The tiles' own height, not what the whole list was: tiles that fit stay put, with no give at the ends, and
        // a place scrolled to with the whole list is brought back into reach.
        let clip = scrollView.contentView, rows = list.contentHeight, height = max(rows, clip.bounds.height)
        if list.frame.size != NSSize(width: scrollView.contentSize.width, height: height) {
            list.setFrameSize(NSSize(width: scrollView.contentSize.width, height: height))
        }
        scrollView.verticalScrollElasticity = rows > clip.bounds.height ? .allowed : .none
        let reach = max(0, height - clip.bounds.height)
        if clip.bounds.origin.y > reach || clip.bounds.origin.y < 0 {
            clip.scroll(to: NSPoint(x: 0, y: min(max(0, clip.bounds.origin.y), reach)))
            scrollView.reflectScrolledClipView(clip)
        }
        updateBottomFade()
        placePanes()
        followLists()
        refreshVisibleIconPrefetch()
    }

    /// The sidebar and its grids may become visible without their own bounds changing (a hidden sidebar is moved
    /// offscreen), so ask every surface for the icons its frames now show.
    func setVisibleForPrefetch(_ visible: Bool) {
        favorites.isVisibleForPrefetch = visible
        pinnedTiles.isVisibleForPrefetch = visible
        for pane in [main, panes.left, panes.right] {
            pane.list.isVisibleForPrefetch = visible
        }
    }

    func refreshVisibleIconPrefetch() {
        favoritesScroll.layoutSubtreeIfNeeded()
        favorites.prefetchVisibleIcons()
        pinnedTiles.prefetchVisibleIcons()
        for pane in [main, panes.left, panes.right] {
            pane.list.prefetchVisibleIcons()
        }
    }

    /// The spaces, the one you're in checked, with their ⌃ keys; then New Tab, New Folder and New Space as the + has
    /// them. Above the key, opening inward from the column's side.
    func showFoldedSpaceMenu() {
        if let open = MenuPanel.current, open.anchor === foldedSpaceButton { open.close(); return }
        guard let entries = foldedSpaceMenu?(), !entries.isEmpty else { return }
        hideFoldedLabel()
        foldedSpaceButton.isPressed = false
        MenuPanel.show(entries, from: foldedSpaceButton, placement: .below)
    }

    /// Whether `view` is one of the controls beside the lights in the widened column, or in its address.
    func isBesideTheLights(_ view: NSView) -> Bool {
        isWidened && holdsAddress && (view.isDescendant(of: address) || ([sidebarButton] + addressButtons).contains { view.isDescendant(of: $0) })
    }

    // MARK: Names beside the column

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let foldedTracking { removeTrackingArea(foldedTracking) }
        foldedTracking = nil
        guard isFolded else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        foldedTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard isFolded else { return }
        foldedPointer(at: event.locationInWindow, mouse: !TouchPress.isTouchScroll(at: event.timestamp))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        foldedPointer(at: event.locationInWindow)
        if isWidened { onPointerExit?() }
    }

    /// The pointer left the widened column (set by the window).
    var onPointerExit: (() -> Void)?

    /// Where the sidebar's edge takes the pointer, in window terms (set by the window): no name or rest there.
    var foldedEdgeStrip: (() -> NSRect?)?

    /// The pointer at `point` (window terms) over the column (#1010): it widens over the page at once. Kept as it is
    /// (a panel out, something pressed), its buttons are named beside it; off it, or at the edge, neither.
    /// `mouse`: moved by the mouse, not put there by a finger, which never widens it.
    func foldedPointer(at point: NSPoint, mouse: Bool = true) {
        guard isFolded, !isWidened || tucksBack, !listsMaySlide, Self.pressedButtons() == 0, !isCarrying else {
            hideFoldedLabel(); return
        }
        let hit = window?.contentView.flatMap { content in content.hitTest(content.superview?.convert(point, from: nil) ?? point) }
        let onEdge = foldedEdgeStrip?()?.contains(point) ?? false
        guard let hit, hit.isDescendant(of: self), !onEdge else { hideFoldedLabel(); return }
        if tucksBack {
            // On its way back only the column itself turns it round, not what is left of the names.
            let x = convert(point, from: nil).x, column = dockedColumnWidth
            guard isOnRight ? x >= bounds.width - column : x <= column else { return }
        }
        if mouse, widenForPointer() { return }
        if !isWidened { labelThing(at: point) }
    }

    private var hoverRefreshQueued = false

    /// Once what's laid out now is in its place, lists and tiles too: they moved under a pointer that didn't.
    private func refreshHoverSoon() {
        guard !hoverRefreshQueued else { return }
        hoverRefreshQueued = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hoverRefreshQueued = false
                if self.isFolded { self.refreshHover() }
            }
        }
    }

    /// Every row, tile and button hovered as the pointer stands now (#1028): called as the column settles, so no
    /// hover a tracking event missed is left drawn.
    func refreshHover() {
        guard let window else { return }
        let point = Self.pointerInWindow?() ?? InteractiveView.pointer(in: window)
        for control in InteractiveView.hovered.allObjects where control.isDescendant(of: self) {
            // Out of sight, nothing is under the pointer.
            if window.isVisible { control.refreshHover(at: point) } else { control.isHovered = false }
        }
        // No hover shows in an app that isn't in front; what was lit there has been looked at above.
        guard Self.appIsActive() else { return }
        refreshHover(under: point)
    }

    /// A row or tile of its lists is being carried, by the button held down or a finger: not one whose end was lost.
    var isCarrying: Bool { (Self.pressedButtons() != 0 || TouchCarry.current != nil) && ([main, panes.left, panes.right].contains { $0.list.isDragging } || favorites.isDragging || pinnedTiles.isDragging) }

    /// The mouse buttons held down, as AppKit says; tests stand in for the hand.
    static var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }

    /// The column widens over the page (set by the window).
    var onRest: (() -> Void)?
    /// Something keeps it as it is: a panel or card out over the page (set by the window).
    var foldedRestBlocked: (() -> Bool)?
    /// On its way back to the column, still laid out wide (set by the window).
    var tucksBack = false

    /// Only the icon column widens on hover. During a tuck the current bounds are still wide.
    private func widenForPointer() -> Bool {
        guard isFolded, dockedColumnWidth < Tokens.Sidebar.compactMinWidth, !isWidened || tucksBack,
              Self.appIsActive(), window != nil, Self.pressedButtons() == 0, !isCarrying,
              MenuPanel.current == nil, foldedRestBlocked?() != true else { return false }
        hideFoldedLabel()
        onRest?()
        return true
    }

    /// Keyboard focus onto a tile (#1010): the column widens at once, the focus staying on the tile, now a row.
    /// Leaving the sidebar with the focus lets it go back (`BrowserRootView.SidebarHold`).
    private func tileFocused(_ tile: NSView, _ focused: Bool) {
        guard focused, isFolded, !isWidened, foldedRestBlocked?() != true else { return }
        onFocusUnfold?()
        hideFoldedLabel()
        onRest?()
        if isWidened, window?.firstResponder !== tile { window?.makeFirstResponder(tile) }
    }
    /// The keyboard widens the column (set by the window).
    var onFocusUnfold: (() -> Void)?

    /// Tests stand in for the pointer, in window terms, and for Zigzag being in front.
    static var pointerInWindow: (() -> NSPoint?)?
    static var appIsActive: () -> Bool = { NSApp.isActive }

    /// Renaming a tile (Rename in a menu, a new folder): the column widens, and the name is typed in its row.
    private func unfoldForRename(_ item: SidebarItem) -> NSView? {
        guard isFolded else { return nil }
        if !isWidened { hideFoldedLabel(); onRest?() }
        guard isWidened else { return nil }
        layoutSubtreeIfNeeded()
        return list.shownView(for: item)
    }

    /// What a name beside the column says for the view under `point` (window terms), and where it's centered: the
    /// foot's buttons' names, as the tiles are named by their rows in the whole sidebar out over the column (#1010).
    func foldedName(at point: NSPoint) -> (name: String, around: NSRect)? {
        guard isFolded, let content = window?.contentView, let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point),
              hit.isDescendant(of: self) else { return nil }
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is TabRowView { return nil }
            view = current.superview
        }
        view = hit
        while let current = view, current !== self {
            if let row = current as? SidebarRowView {
                return (row.title.stringValue.isEmpty ? row.accessibilityLabel() ?? "" : row.title.stringValue, row.convert(row.bounds, to: nil))
            }
            if let tile = current as? FavoriteTile {
                return (tile.accessibilityLabel() ?? "", tile.convert(tile.bounds, to: nil))
            }
            if current === foldedSpaceButton, let space = Library.shared.space(foldedSpaceButton.spaceID) {
                return (space.name, current.convert(current.bounds, to: nil))
            }
            if let button = current as? IconButton, let name = button.accessibilityLabel(), !name.isEmpty {
                return (name, button.convert(button.bounds, to: nil))
            }
            view = current.superview
        }
        return nil
    }

    private func labelThing(at point: NSPoint) {
        guard foldedLabelBlocked?() != true, Self.pressedButtons() == 0, swipeState != .tracking, swipeState != .deciding,
              let found = foldedName(at: point), !found.name.isEmpty, let host = foldedLabelHost?() else { hideFoldedLabel(); return }
        let label = foldedLabel ?? FoldedLabel()
        let isNew = foldedLabel == nil || label.superview !== host
        foldedLabel = label
        label.text = found.name
        let size = label.fittingSize
        let around = host.convert(found.around, from: nil)
        let column = host.convert(convert(bounds, to: nil), from: nil)
        let gap = Tokens.Space.x2
        let maxWidth = max(Tokens.Space.x16, isOnRight ? column.minX - gap * 2 : host.bounds.width - column.maxX - gap * 2)
        let width = min(size.width, maxWidth)
        let frame = NSRect(x: isOnRight ? column.minX - gap - width : column.maxX + gap, y: round(around.midY - size.height / 2), width: width, height: size.height)
        if isNew {
            label.frame = frame
            host.addSubview(label)
            label.growsFrom = CGPoint(x: isOnRight ? 1 : 0, y: 0.5)
            label.present(arrival: .instant)
        } else {
            label.frame = frame
        }
    }

    /// The name goes: the pointer left the column, a card or menu came, or the column unfolded.
    func hideFoldedLabel() {
        guard let label = foldedLabel else { return }
        foldedLabel = nil
        label.removeFromSuperview()
    }

    func showTrafficLightsPicture(_ image: NSImage?) {
        trafficLightsPicture.image = image
        trafficLightsPicture.isHidden = image == nil
        if let image {
            let x = Self.trafficLightsX
            trafficLightsPicture.frame = NSRect(x: x, y: trafficLightCenterY - image.size.height / 2, width: image.size.width, height: image.size.height)
        }
    }

    // MARK: Updating

    /// Whether the reload button's tip says Stop (`update`).
    private var tipLoading: Bool?

    func update(tab: Tab?) {
        restingTab = tab
        restingTabSet = true
        show(tab)
    }

    /// The page the window's own space shows, for the bar when a swipe gives it back.
    private weak var restingTab: Tab?
    private var restingTabSet = false
    /// The selected page of a space, for its address and buttons mid-swipe; set by the window.
    var selectedTab: ((UUID) -> Tab?)?
    /// Puts a space's page's own buttons in a field, at once: its extensions', Reader, translate and the camera; set by
    /// the window.
    var dressAddress: ((AddressView, UUID) -> Void)?

    private func show(_ tab: Tab?) {
        showButtons(tab)
        showAddress(tab)
    }

    private func showAddress(_ tab: Tab?) {
        address.show(url: tab?.url, notSecure: tab?.isNotSecure ?? false)
    }

    /// The buttons for `tab`: back, forward, reload, and the address's star and site controls.
    private func showButtons(_ tab: Tab?) {
        backButton.isEnabled = tab?.canGoBackOrReturn ?? false
        forwardButton.isEnabled = tab?.canGoForward ?? false
        reloadButton.isEnabled = tab != nil
        reloadButton.symbol = (tab?.isLoading ?? false) ? "xmark" : "arrow.clockwise"
        // Worked out again only when it changes: the tip reads the menus for its shortcut.
        let loading = tab?.isLoading ?? false
        if loading != tipLoading {
            tipLoading = loading
            reloadButton.toolTip = Self.reloadTip(loading: loading)
        }
        address.setSaved(tab?.bookmarkID != nil && tab?.isPrivate != true, canSave: AddressView.canSave(for: tab))
        SitePanel.markCompatibility(address.siteControlsButton, url: tab?.url)
    }

    /// "Reload (⌘R)", or "Stop (⌘.)" while the page loads: what the button does now, with its shortcut.
    static func reloadTip(loading: Bool) -> String {
        loading ? Shortcuts.tooltip(stopTitle, for: #selector(BrowserWindowController.stopLoading(_:)))
                : Shortcuts.tooltip(reloadTitle, for: #selector(BrowserWindowController.reloadPage(_:)))
    }
    static var stopTitle: String { String(localized: "Stop", comment: "Tooltip of the sidebar's reload button while the page loads: stops loading.") }
    static var reloadTitle: String { String(localized: "Reload", comment: "Tooltip of the sidebar's reload button.") }

    func reloadSpaces(current: UUID) {
        let spaces = listedSpaces()
        if dots.map(\.spaceID) != spaces.map(\.id) {
            // The same spaces in a new order (a drag, its undo) keep their dots, which glide to their new places.
            var kept = Dictionary(dots.map { ($0.spaceID, $0) }, uniquingKeysWith: { first, _ in first })
            glidesDots = Set(kept.keys) == Set(spaces.map(\.id)) && window != nil
            for dot in dots where !spaces.contains(where: { $0.id == dot.spaceID }) {
                dot.removeFromSuperview()
                kept[dot.spaceID] = nil
            }
            dots = spaces.map { space in
                if let dot = kept[space.id] { return dot }
                let dot = SpaceDotView(spaceID: space.id)
                dot.onClick = { [weak self, weak dot] _ in
                    guard let self, let dot else { return }
                    // Clicking the space you're in edits it; clicking another switches to it.
                    if dot.isSelected { self.onEditSpace?(space.id) } else { self.delegate?.sidebarSwitchSpace(space.id) }
                }
                dot.onDoubleClick = { [weak self] in
                    guard let self else { return }
                    // The first click may have opened it: asked for again, it would close.
                    if let open = SpaceEditorPanel.current, open.spaceID == space.id, open.window === self.window { return }
                    self.onEditSpace?(space.id)
                }
                dot.onRightClick = { [weak self] _ in
                    // A finger held on it: a right-click has closed the editor by now.
                    self?.closeSpaceEditor()
                    return self?.delegate?.sidebarSpaceMenu(for: space.id)
                }
                dot.onDragStart = { [weak self, weak dot] event in
                    guard let self, let dot else { return false }
                    return self.dragSpace(dot, event: event)
                }
                dot.dragsByTouch = true
                dotStrip.addSubview(dot)
                return dot
            }
        }
        for (i, dot) in dots.enumerated() {
            guard let space = Library.shared.space(dot.spaceID) else { continue }
            dot.number = i + 1
            dot.color = space.swatch
            dot.icon = space.icon
            dot.isSelected = space.id == current
            // The first nine have ⌃1 to ⌃9 (fixed keys, not in Settings › Shortcuts), so the name says which.
            let shortcut = "⌃\(i + 1)"
            dot.toolTip = i < 9 ? String(localized: "\(space.name) (\(shortcut))", comment: "A button's tooltip: its name, then its keyboard shortcut in parentheses, like “Reload (⌘R)”.") : space.name
            dot.setAccessibilityLabel(String(localized: "Space \(space.name)", comment: "Accessibility label of a space's button at the bottom of the sidebar. The placeholder is the space's name."))
            // VoiceOver moves a space as a drag does, one place at a time.
            let id = space.id, count = dots.count
            var actions: [NSAccessibilityCustomAction] = []
            if i > 0 {
                actions.append(NSAccessibilityCustomAction(name: String(localized: "Move Left", comment: "VoiceOver action on a space's button at the bottom of the sidebar: moves the space one place to the left.")) { [weak self] in
                    MainActor.assumeIsolated { self?.onMoveSpace?(id, i - 1) }
                    return true
                })
            }
            if i < count - 1 {
                actions.append(NSAccessibilityCustomAction(name: String(localized: "Move Right", comment: "VoiceOver action on a space's button at the bottom of the sidebar: moves the space one place to the right.")) { [weak self] in
                    MainActor.assumeIsolated { self?.onMoveSpace?(id, i + 1) }
                    return true
                })
            }
            dot.setAccessibilityCustomActions(isPrivate ? nil : actions)
        }
        if let space = Library.shared.space(current) {
            dressFoldedKey(foldedSpaceButton, for: current)
            foldedSpaceButton.setAccessibilityLabel(String(localized: "Space \(space.name)", comment: "Accessibility label of a space's button at the bottom of the sidebar. The placeholder is the space's name."))
            foldedSpaceButton.setAccessibilityHelp(String(localized: "Shows your spaces", comment: "VoiceOver hint of the space button at the foot of the sidebar folded to icons: it opens a menu of the spaces."))
        }
        foldedSpaceButton.isHidden = !isFolded || isPrivate
        reloadTheirSpaceDot()
        // A single space needs no switcher, and a private window switches nothing.
        let keys = dots.count + (theirSpaceDot == nil ? 0 : 1)
        dots.forEach { $0.isHidden = isPrivate || keys < 2 }
        refreshSpaceNumbers()
        // Folded, the foot is the column's to lay out.
        if isFolded { needsLayout = true } else { layoutBottomBar() }
        glidesDots = false
    }

    /// Their space's key, last in the row: a sparkle, never selected here, since choosing it shows their window.
    private func reloadTheirSpaceDot() {
        guard !isPrivate, showsTheirSpace() else {
            theirSpaceDot?.removeFromSuperview()
            theirSpaceDot = nil
            return
        }
        guard theirSpaceDot == nil else { return }
        let dot = SpaceDotView(spaceID: Headless.spaceID)
        dot.icon = Headless.spaceSymbol
        dot.toolTip = Headless.spaceTitle
        dot.setAccessibilityLabel(Headless.spaceTitle)
        dot.onClick = { [weak self] _ in self?.onShowTheirSpace?() }
        dotStrip.addSubview(dot)
        theirSpaceDot = dot
    }

    // MARK: Reordering spaces

    /// A space dropped in a new place along the row: its id and new index. The window makes the move, undoably.
    var onMoveSpace: ((UUID, Int) -> Void)?
    /// While the order of the dots changes, those already in place glide to their new places.
    private var glidesDots = false
    /// A dot being carried along the row: where it started, its copy, and the gap it would drop into (nil: off the row).
    private struct SpaceDrag {
        let dot: SpaceDotView
        let from: Int
        let copy: CarriedCopy
        var slot: Int?
        /// Where the pointer is, on screen.
        var point: NSPoint
        /// Scrolls the row while the pointer rests near either end of a row too long to show at once.
        var edgeTimer: Timer?
    }
    private var spaceDrag: SpaceDrag?
    /// Where a carried dot would go, between two others: the favorites' bar, at the dots' size.
    private let spaceDropBar: ColorView = {
        let bar = ColorView()
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 1
        bar.isHidden = true
        return bar
    }()

    /// Picks a dot up, as a favorite is: it stays in its place, faint, a see-through copy follows the pointer, and a
    /// bar between two dots shows where it would go. Let go on the row, it moves there; off it, or with Esc, it goes back.
    private func dragSpace(_ dot: SpaceDotView, event: NSEvent) -> Bool {
        guard let window, beginSpaceDrag(dot, at: window.convertPoint(toScreen: event.locationInWindow)) else { return false }
        CarriedCopy.carry(in: window, moved: { event in
            self.moveSpaceDrag(to: window.convertPoint(toScreen: event.locationInWindow))
        }) { released in
            self.endSpaceDrag(drop: released != nil)
        }
        return true
    }

    private func beginSpaceDrag(_ dot: SpaceDotView, at screenPoint: NSPoint) -> Bool {
        guard spaceDrag == nil, !isPrivate, dots.count > 1, let from = dots.firstIndex(where: { $0 === dot }) else { return false }
        closeSpaceEditor()
        let copy = CarriedCopy(of: dot, picture: CarriedCopy.picture(of: dot), grabbedAt: screenPoint,
                               ground: Tokens.Color.panelBackground, radius: Tokens.Radius.control)
        dot.isHovered = false
        dot.alphaValue = CarriedCopy.faint
        copy.lift()
        var drag = SpaceDrag(dot: dot, from: from, copy: copy, slot: nil, point: screenPoint)
        if dotStrip.scrolls {
            // In the tracking loop's mode too, so it runs while the button is held.
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.carrySpaceDragToEdge() }
            }
            RunLoop.main.add(timer, forMode: .common)
            drag.edgeTimer = timer
        }
        spaceDrag = drag
        return true
    }

    private func closeSpaceEditor() {
        if let editor = SpaceEditorPanel.current, editor.window === window { editor.close() }
    }

    /// Whether a pointer at this window point is on the row: anywhere along the bar, a little above and below it
    /// too; past its ends is the first or last place.
    private func isOnSpaceRow(_ point: NSPoint) -> Bool {
        bottomBar.bounds.insetBy(dx: 0, dy: -Tokens.Space.x2).contains(bottomBar.convert(point, from: nil))
    }

    private func carrySpaceDragToEdge() {
        guard let drag = spaceDrag, let window else { return }
        let point = window.convertPoint(fromScreen: drag.point)
        guard isOnSpaceRow(point), dotStrip.carry(at: dotStrip.convert(point, from: nil).x) else { return }
        moveSpaceDrag(to: drag.point)
    }

    private func moveSpaceDrag(to screenPoint: NSPoint) {
        guard var drag = spaceDrag, let window else { return }
        drag.copy.follow(screenPoint)
        drag.point = screenPoint
        let point = window.convertPoint(fromScreen: screenPoint)
        if isOnSpaceRow(point) {
            let x = drag.dot.superview?.convert(point, from: nil).x ?? 0
            drag.slot = SpaceReorder.slot(at: x, middles: dots.map(\.frame.midX))
        } else {
            drag.slot = nil
        }
        spaceDrag = drag
        let from = drag.from
        placeSpaceDropBar(drag.slot.flatMap { SpaceReorder.destination(slot: $0, from: from) == nil ? nil : $0 })
    }

    /// Lets go: dropped on the row (`drop`) the space moves to the gap the bar showed and the copy lands in its new
    /// place; called off, it lands back where it was.
    private func endSpaceDrag(drop: Bool) {
        guard let drag = spaceDrag else { return }
        spaceDrag = nil
        drag.edgeTimer?.invalidate()
        placeSpaceDropBar(nil)
        if drop, let slot = drag.slot, let to = SpaceReorder.destination(slot: slot, from: drag.from) {
            onMoveSpace?(drag.dot.spaceID, to)
        }
        drag.dot.alphaValue = 1
        drag.copy.land(on: drag.dot)
    }

    /// The accent of the space this sidebar shows. The one from the screen edge is in a panel, which is no space's window.
    private var dropAccent: NSColor { Brand.Theme.of(currentSpaceID.flatMap { Library.shared.space($0) }).accent }

    /// The bar in the gap before dot `slot` (after the last for the end); nil hides it.
    private func placeSpaceDropBar(_ slot: Int?) {
        guard let slot, let first = dots.first, let last = dots.last else { spaceDropBar.isHidden = true; return }
        let size = first.frame.height
        let x = slot < dots.count ? dots[slot].frame.minX : last.frame.maxX
        let width: CGFloat = 2, height = max(Tokens.Space.x2, size - 12)
        if spaceDropBar.superview == nil { dotStrip.addSubview(spaceDropBar) }
        spaceDropBar.color = dropAccent
        let room = spaceDropBar.superview?.bounds.width ?? x
        Tokens.Motion.withoutAnimation {
            spaceDropBar.frame = NSRect(x: min(max(x - width / 2, 0), room - width), y: first.frame.midY - height / 2, width: width, height: height)
        }
        spaceDropBar.isHidden = false
    }

    #if DEBUG
    /// chromestate <toggle|back|forward|reload|site|downloads|mini|plus|dot<i>> <hover|press|off>: one of the sidebar's
    /// buttons as if the pointer were on it or pressing it; every other one let go.
    func debugChromeState(_ arg: String) {
        let f = arg.split(separator: " ").map(String.init)
        var all: [String: InteractiveView] = ["toggle": sidebarButton, "back": backButton, "forward": forwardButton, "reload": reloadButton,
                                              "site": address.siteControlsButton, "downloads": downloadsButton, "mini": miniButton, "plus": newSpaceButton]
        for (i, dot) in dots.enumerated() { all["dot\(i)"] = dot }
        for view in all.values { view.isPressed = false; view.isHovered = false }
        guard f.count == 2, let view = all[f[0]] else { return }
        view.isHovered = f[1] != "off"
        view.isPressed = f[1] == "press"
    }

    /// spacedrag begin <i> | move <x> [y] (window points, top-left; y defaults to the bar's middle) | drop | cancel:
    /// the drag a pointer would make, through the same steps.
    func debugSpaceDrag(_ arg: String) {
        guard let window else { return }
        let f = arg.split(separator: " ").map(String.init)
        let barMiddle = bottomBar.convert(NSPoint(x: 0, y: bottomBar.bounds.midY), to: nil).y
        switch f.first {
        case "begin":
            guard let i = f.dropFirst().first.flatMap({ Int($0) }), dots.indices.contains(i) else { return }
            let dot = dots[i]
            _ = beginSpaceDrag(dot, at: window.convertPoint(toScreen: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)))
        case "move":
            guard f.count >= 2, let x = Double(f[1]) else { return }
            let y = f.count >= 3 ? Double(f[2]).map { window.frame.height - $0 } ?? barMiddle : barMiddle
            moveSpaceDrag(to: window.convertPoint(toScreen: NSPoint(x: x, y: y)))
        case "drop": endSpaceDrag(drop: true)
        case "cancel": endSpaceDrag(drop: false)
        default: break
        }
    }
    #endif

    func dot(for spaceID: UUID) -> NSView? { dots.first { $0.spaceID == spaceID } }

    #if DEBUG
    func debugDots() -> [(String, NSRect)] {
        guard let window else { return [] }
        return dots.filter { !$0.isHidden }.map { ("dot:" + (Library.shared.space($0.spaceID)?.name ?? ""), $0.convert($0.bounds, to: nil).flippedIn(window)) }
    }
    #endif

    /// The row of space dots.
    var dotsAnchor: NSView { bottomBar }
    /// The first space's dot, or the row when there's only one.
    var firstDotAnchor: NSView { dots.count > 1 ? dots[0] : bottomBar }
    /// The newest space's dot, or the row when there's only one.
    var lastDotAnchor: NSView { dots.count > 1 ? dots[dots.count - 1] : bottomBar }
    /// The + that makes a space.
    var newSpaceAnchor: NSView { newSpaceButton }
    var onEditSpace: ((UUID) -> Void)?

    /// Bottom stack: the update card right above the dots, then Now Playing cards above it, newest nearest the dots.
    /// `showsDock`: the docked video's slot sits right above its tab's card; folded, it's a sliver in the gap there.
    private func bottomFrames(dock showsDock: Bool) -> (nowPlaying: [NSRect], update: NSRect, dock: NSRect, listBottom: CGFloat) {
        let pad = Tokens.Sidebar.edge
        var bottom = bottomBar.frame.minY
        let updateHeight = UpdateCard.height(for: updateCard.state)
        let update = NSRect(x: pad, y: bottom - (updateCard.isHidden ? 0 : updateHeight), width: bounds.width - pad * 2, height: updateHeight)
        if !updateCard.isHidden { bottom = update.minY - Tokens.Space.x1 }
        let playingHeight = Tokens.Sidebar.nowPlayingHeight
        var playing: [NSRect] = []
        var dock: NSRect?
        let slot = playerDock.slot
        func placeDock() {
            if showsDock {
                // As close to its row as the rows are to each other, not the cards' gap: the two read as one.
                let frame = NSRect(x: pad, y: bottom + Tokens.Space.x1 - Tokens.Sidebar.rowGap - slot.height, width: slot.width, height: slot.height)
                dock = frame
                bottom = frame.minY - Tokens.Space.x1
            } else {
                dock = NSRect(x: pad, y: bottom, width: slot.width, height: 1)
            }
        }
        for shown in nowPlayingCards.reversed() {
            let card = NSRect(x: pad, y: bottom - playingHeight, width: bounds.width - pad * 2, height: playingHeight)
            playing.insert(card, at: 0)
            bottom = card.minY - Tokens.Space.x1
            if playerDock.isWanted, dock == nil, !shown.isLeaving, shown.tab === playerDock.tab { placeDock() }
        }
        // Its card not there yet: above them all.
        if playerDock.isWanted, dock == nil { placeDock() }
        return (playing, update, dock ?? .zero, bottom)
    }

    /// Shows the update card or hides it (nil); `hiding`: closed by you, so it animates out like a Now Playing card.
    /// Already shown, it resizes in place for the new state.
    func setUpdateCard(_ state: UpdateCardState?, hiding: Bool = false) {
        let oldHeight = UpdateCard.height(for: updateCard.state)
        if let state { updateCard.show(state) }
        let show = state != nil
        if show, !updateCard.isHidden, !updateCardFadingOut, UpdateCard.height(for: state) != oldHeight {
            needsLayout = true
            let target = bottomFrames(dock: dockShows).update
            Tokens.Motion.animate(Tokens.Motion.snappy, moves: true) { self.updateCard.animator().frame = target }
        }
        guard show == (updateCard.isHidden || updateCardFadingOut) else { return }
        updateCardFadingOut = false
        if show {
            Tokens.Motion.settle(updateCard)
            updateCard.isHidden = false
            if isFolded {
                needsLayout = true
                layoutSubtreeIfNeeded()
            } else {
                // It starts where it goes, as a Now Playing row does; the others move.
                let target = bottomFrames(dock: dockShows).update
                Tokens.Motion.withoutAnimation { updateCard.frame = target }
                makeRoom()
            }
            // Scale up slightly while fading in (fade only with Reduce Motion).
            Tokens.Motion.present(updateCard, from: .point(CGPoint(x: 0.5, y: 0.5)), entering: true)
            return
        }
        updateCardFadingOut = true
        let done: @MainActor () -> Void = {
            guard self.updateCardFadingOut else { return }
            self.updateCardFadingOut = false
            self.updateCard.isHidden = true
            self.updateCard.isHovered = false
            Tokens.Motion.settle(self.updateCard)
            self.updateCard.alphaValue = 1
            self.makeRoom()
        }
        if hiding {
            if Tokens.Motion.isFromKey { done(); return }
            Tokens.Motion.present(updateCard, from: .point(CGPoint(x: 0.5, y: 0.5)), entering: false) { MainActor.assumeIsolated { done() } }
            return
        }
        Tokens.Motion.animate(Tokens.Motion.leaving, { self.updateCard.animator().alphaValue = 0 }, completion: done)
    }

    private var updateCardFadingOut = false

    /// Shows a Now Playing card per tab, with paused state, above the dots; removes cards for gone tabs. `hiding`: you hid
    /// it, so it shrinks slightly while fading (fade only with Reduce Motion, instant from a key).
    /// `dock`: the tab whose video is in the mini player, and what its card's dock button does (#711). `showable`: tabs
    /// whose video the mini player isn't showing, whose rows offer Show Video.
    func setNowPlaying(_ playing: [(tab: Tab, paused: Bool)], dock: (tab: Tab, control: MiniPlayerLayout.DockControl)? = nil,
                       showable: Set<UUID> = [], showDocks: Bool = false, hiding: UUID? = nil) {
        var live: [NowPlayingView] = []
        for (tab, paused) in playing {
            let existing = nowPlayingCards.first { $0.tab === tab }
            let card = existing ?? makeNowPlayingCard()
            card.isPaused = paused
            card.showDocks = showDocks
            card.dockControl = dock?.tab === tab ? dock?.control : showable.contains(tab.id) ? .show : nil
            card.show(tab)
            live.append(card)
            guard existing == nil || card.isLeaving else { continue }
            // New, or playing again mid-fade: clear leftover hide state and fade in.
            card.isLeaving = false
            Tokens.Motion.settle(card)
            card.alphaValue = 0
            Tokens.Motion.animate(Tokens.Motion.change) { card.animator().alphaValue = 1 }
        }
        // Fade out in place first, then reclaim the room, so nothing vanishes abruptly.
        var cards = live
        for (index, card) in nowPlayingCards.enumerated() where !live.contains(where: { $0 === card }) {
            cards.insert(card, at: min(index, cards.count))
            if !card.isLeaving { dismissNowPlaying(card, hiding: hiding != nil && card.tab?.id == hiding) }
        }
        nowPlayingCards = cards
        // A row more: the rows and the video above it move up. Folded, there are none.
        if !isFolded, cards.contains(where: { $0.frame == .zero }) { makeRoom() } else { needsLayout = true }
    }

    /// The docked video came, went, folded or changed shape: the rows make room, or take it back.
    func dockChanged(animated: Bool) {
        if animated { makeRoom() } else { needsLayout = true }
    }

    /// Something came or went, or changed its height: the rest of the sidebar moves to make room, or takes it back.
    private func makeRoom() {
        needsLayout = true
        guard window != nil else { return }
        glides += 1
        Tokens.Motion.animate(Tokens.Motion.snappy, moves: true, { self.layoutSubtreeIfNeeded() }, completion: { [weak self] in
            guard let self else { return }
            self.glides -= 1
            if self.glides == 0 { self.needsLayout = true }
        })
    }

    /// How many times room is being made now, and where the list goes: its own frame gets there as it glides.
    private var glides = 0
    private var listGoal = NSRect.null

    private func tilesHeightChanged(gliding: Bool) {
        if gliding { makeRoom() } else { needsLayout = true }
        tilesShown = tilesShown.map { ($0.space, tilesHeight) }
    }

    /// How tall the favorites and pinned tiles were as last put up, and in which space.
    private var tilesShown: (space: UUID, height: CGFloat)?
    private var tilesHeight: CGFloat {
        let width = bounds.width - Tokens.Sidebar.edge * 2
        return favorites.preferredHeight(for: width) + pinnedTiles.preferredHeight(for: width)
    }

    /// The favorites or pinned tiles of `space` were put up again. A row of them more or less moves the list there;
    /// another space's are in place at once.
    func tilesReloaded(for space: UUID) {
        let height = tilesHeight, last = tilesShown
        tilesShown = (space, height)
        if let last, last.space == space, abs(last.height - height) > 0.5 { makeRoom() } else { needsLayout = true }
    }

    /// Where the docked card goes, in the sidebar's own terms: its slot as it would be laid out showing.
    var dockCardFrame: NSRect {
        layoutSubtreeIfNeeded()
        return playerDock.cardFrame(inSlotAt: bottomFrames(dock: true).dock)
    }

    private func makeNowPlayingCard() -> NowPlayingView {
        let card = NowPlayingView()
        card.onClick = { [weak self, weak card] event in
            // A click where Show Video just was never goes to the tab.
            if let card, !card.isStray(event), let tab = card.tab { self?.onNowPlayingShow?(tab) }
        }
        card.playButton.onClick = { [weak self, weak card] _ in
            if let tab = card?.tab { self?.onNowPlayingToggle?(tab) }
        }
        card.muteButton.onClick = { [weak card] _ in
            if let tab = card?.tab { tab.setMuted(!tab.isMuted) }
        }
        card.onHide = { [weak self, weak card] in
            if let tab = card?.tab { self?.onNowPlayingHide?(tab) }
        }
        card.dockButton.onClick = { [weak self, weak card] event in
            // A double-click presses it once.
            if card?.isSecondDockClick(event) == true { return }
            card?.dockPressed()
            if let tab = card?.tab { self?.onNowPlayingDock?(tab) }
        }
        card.onRightClick = { [weak self, weak card] _ in
            guard let tab = card?.tab else { return nil }
            return self?.onNowPlayingMenu?(tab)
        }
        addSubview(card, positioned: .below, relativeTo: updateCard)
        return card
    }

    /// Fades a card out, removes it, and gives its room back.
    private func dismissNowPlaying(_ card: NowPlayingView, hiding: Bool) {
        card.isLeaving = true
        card.leaves += 1
        let leave = card.leaves
        let done: @MainActor () -> Void = { [weak self, weak card] in
            // Playing again mid-fade: keep it.
            guard let self, let card, card.isLeaving, card.leaves == leave else { return }
            card.removeFromSuperview()
            self.nowPlayingCards.removeAll { $0 === card }
            self.makeRoom()
        }
        if hiding {
            if Tokens.Motion.isFromKey { done(); return }
            Tokens.Motion.present(card, from: .point(CGPoint(x: 0.5, y: 0.5)), entering: false) { MainActor.assumeIsolated { done() } }
            return
        }
        Tokens.Motion.animate(Tokens.Motion.leaving, { card.animator().alphaValue = 0 }, completion: done)
    }

    func previewDotColor(_ color: NSColor, for spaceID: UUID) {
        dots.first { $0.spaceID == spaceID }?.color = color
    }

    /// The download icon's circle, drawn under its arrow: in the icon's own ink at rest, and while something
    /// downloads the progress ring's track, a quiet full circle as heavy as the ring. The progress runs over it in the
    /// space's accent, or the row's ink where the accent wouldn't read on this space (`Theme.badge`). One center and
    /// one radius for both, the arrow's center, so nothing moves as a download starts or ends; a check in the same
    /// circle for a moment when they're done.
    let downloadsCircle: CAShapeLayer = {
        let layer = CAShapeLayer()
        layer.fillColor = nil
        layer.lineWidth = DownloadGlyph.line
        return layer
    }()
    let downloadsRing: CAShapeLayer = {
        let layer = CAShapeLayer()
        layer.fillColor = nil
        layer.lineCap = .round
        layer.lineWidth = DownloadGlyph.ring
        layer.strokeEnd = 0
        layer.opacity = 0
        return layer
    }()
    private var wasDownloading = false
    private(set) var shownMark = DownloadGlyph.Mark.arrow
    private var themeToken: SignalToken?
    /// The newest handoff pulse, so an older one's reset doesn't cut a newer one short.
    private var pulseGeneration = 0
    #if DEBUG
    /// How many handoff pulses this sidebar has shown.
    private(set) var debugPulses = 0
    #endif

    /// Puts the circle and the ring on the button, centered on it as the mark is; once, and again if it's resized.
    /// Either may already be showing a download, when the sidebar heard of it before it was laid out.
    private func placeDownloadsRing() {
        guard let host = downloadsButton.layer else { return }
        if downloadsRing.superlayer == nil {
            host.addSublayer(downloadsCircle)
            host.addSublayer(downloadsRing)
            Tokens.Motion.withoutAnimation { tintDownloadsRing() }
        }
        let b = downloadsButton.bounds
        guard downloadsRing.frame != b else { return }
        // Starts at the top and runs clockwise, like the system's own progress rings. The button's layer counts y
        // downward, so the top is -90° and growing angles turn clockwise on screen.
        let ring = CGMutablePath()
        ring.addArc(center: CGPoint(x: b.midX, y: b.midY), radius: DownloadGlyph.circle / 2, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        Tokens.Motion.withoutAnimation {
            for layer in [downloadsCircle, downloadsRing] {
                layer.path = ring
                layer.frame = b
            }
        }
    }

    /// `completed`: with none left under way, whether the last ended with its file.
    func updateDownloads(active: Int, hasAny: Bool, progress: Double = 1, completed: Bool = true) {
        // Always there, in the same place, so the space dots never shift; with nothing downloaded, its panel says so.
        downloadsButton.isHidden = false
        let downloading = active > 0
        let starts = downloading && !wasDownloading, arrived = wasDownloading && !downloading && completed
        placeDownloadsRing()
        // A download starting ends a handoff's pulse, so the ring shows its progress.
        if downloading { downloadsRing.removeAnimation(forKey: "handoffPulse") }
        // Colors are set as they are: animating them on every progress tick restarted a fade a few times a second,
        // which is what made the ring jump.
        Tokens.Motion.withoutAnimation { tintDownloadsRing() }
        // The fill only moves forward while a download runs, from empty as it starts, then easing from wherever it is on
        // screen to the new amount. One that ends without its file leaves it where it stands, to fade.
        let filled = downloadsRing.strokeEnd, amount = CGFloat(max(0.04, min(progress, 1)))
        let to = starts ? amount : downloading ? max(amount, filled) : arrived ? 1 : filled
        if starts || to != filled {
            let ease = CABasicAnimation(keyPath: "strokeEnd")
            ease.fromValue = starts ? CGFloat(0) : downloadsRing.presentation()?.strokeEnd ?? filled
            ease.toValue = to
            ease.duration = downloading ? 0.35 : 0.2
            ease.timingFunction = CAMediaTimingFunction(name: downloading ? .linear : .easeOut)
            Tokens.Motion.withoutAnimation { downloadsRing.strokeEnd = to }
            downloadsRing.add(ease, forKey: "progress")
        }
        // Comes and goes with a short fade, never in a single frame; the circle turns into the track and back with it.
        let opacity: Float = downloading ? 1 : 0
        if downloadsRing.opacity != opacity {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = downloadsRing.presentation()?.opacity ?? downloadsRing.opacity
            fade.toValue = opacity
            let width = downloading ? DownloadGlyph.ring : DownloadGlyph.line
            let weight = CABasicAnimation(keyPath: "lineWidth")
            weight.fromValue = downloadsCircle.presentation()?.lineWidth ?? downloadsCircle.lineWidth
            weight.toValue = width
            let color = CABasicAnimation(keyPath: "strokeColor")
            color.fromValue = downloadsCircle.presentation()?.strokeColor ?? downloadsCircle.strokeColor
            Tokens.Motion.withoutAnimation {
                downloadsRing.opacity = opacity
                downloadsCircle.lineWidth = width
                tintDownloadsRing(downloading: downloading)
            }
            color.toValue = downloadsCircle.strokeColor
            for (layer, change) in [(downloadsRing, fade), (downloadsCircle, weight), (downloadsCircle, color)] {
                change.duration = Tokens.Motion.selection
                change.timingFunction = Tokens.Motion.easeOut
                layer.add(change, forKey: change.keyPath)
            }
        }
        let mark: DownloadGlyph.Mark = arrived ? .check : .arrow
        if shownMark != mark {
            shownMark = mark
            downloadsButton.glyph = DownloadGlyph.image(mark)
        }
        if arrived {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self, !self.wasDownloading else { return }
                self.shownMark = .arrow
                self.downloadsButton.glyph = DownloadGlyph.image(.arrow)
            }
        }
        wasDownloading = downloading
    }

    /// A handoff finished, with no download to show: the ring flashes once, so the Downloads button marks the moment
    /// without a toast or a panel.
    func pulseDownloads() {
        // A download under way already shows on the ring; a pulse would hide its progress.
        guard !wasDownloading else { return }
        placeDownloadsRing()
        #if DEBUG
        debugPulses += 1
        #endif
        guard downloadsRing.superlayer != nil else { return }
        pulseGeneration += 1
        let generation = pulseGeneration
        Tokens.Motion.withoutAnimation {
            downloadsRing.strokeEnd = 1
            downloadsRing.opacity = 0
            tintDownloadsRing(downloading: true)
        }
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [0, 1, 1, 0]
        pulse.keyTimes = [0, 0.12, 0.7, 1]
        pulse.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear),
                                 CAMediaTimingFunction(name: .easeIn)]
        pulse.duration = Tokens.Motion.handoffPulse
        downloadsRing.add(pulse, forKey: "handoffPulse")
        // Back to rest for the next download, unless one started meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + pulse.duration) { [weak self] in
            guard let self, !self.wasDownloading, self.pulseGeneration == generation else { return }
            Tokens.Motion.withoutAnimation {
                self.downloadsRing.opacity = 0
                self.downloadsRing.strokeEnd = 0
                self.tintDownloadsRing()
            }
        }
    }

    /// The circle in the icon's ink, or the track's while downloading; the ring in this window's `Theme.badge`,
    /// resolved for light or dark. Set again when either changes.
    private func tintDownloadsRing(downloading: Bool? = nil, ringToo: Bool = true) {
        let track = downloading ?? (downloadsRing.opacity > 0)
        downloadsCircle.strokeColor = cgColor(track ? Tokens.Color.progressTrack : downloadsButton.inkShown ?? downloadsButton.tint)
        if ringToo { downloadsRing.strokeColor = cgColor(Brand.Theme.for(self).badge) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // At once, with the arrow drawn over it, so the circle never shows in the old ink for a moment.
        Tokens.Motion.withoutAnimation { tintDownloadsRing() }
        if chromeBlend != nil { showChromeBlend() }
    }

    var downloadsAnchor: NSView { downloadsButton }

    /// Highlights the space dot under a window point during a drag, returning its space.
    func spaceDot(at windowPoint: NSPoint) -> UUID? {
        var found: UUID?
        for dot in dots where !dot.isHidden {
            let inside = isDot(dot, at: windowPoint)
            dot.isDropTarget = inside
            if inside { found = dot.spaceID }
        }
        return found
    }

    /// Whether a space's dot is in sight under a window point: never while folded, nor scrolled past the row's ends.
    func isDot(_ dot: SpaceDotView, at windowPoint: NSPoint) -> Bool {
        !dot.isHidden && !dotStrip.isHidden && dotStrip.bounds.contains(dotStrip.convert(windowPoint, from: nil))
            && dot.bounds.contains(dot.convert(windowPoint, from: nil))
    }

    func clearDropTargets() { dots.forEach { $0.isDropTarget = false } }

    // MARK: Space transition

    /// Slides the old list out and the new one in, in the direction of travel. Both are real lists, not pictures of
    /// them: the new space comes in on the pane beside the list (already there mid-swipe, so it carries on from the
    /// fingers), and the list keeps showing the space you left until it's out of sight. Then the list takes the new
    /// space and the pane goes, a swap that doesn't show, made once nothing is moving. `snapshot`, a picture of the old
    /// list, is only for a switch in the middle of a drag, when the list itself has to change at once.
    func transitionList(direction: CGFloat, from old: UUID?, snapshot: NSImage? = nil) {
        let width = bounds.width
        let home = Tokens.Sidebar.edge
        // Where the list on screen is now: as the fingers left it, or partway through the last switch.
        var from = scrollView.frame.minX - home + Self.shownSlide(scrollView)
        if let pending = handOff {
            // A switch on top of a switch: the space coming in is the one on screen, and it leaves from where it is.
            from = pending.pane.scroll.frame.minX - home + Self.shownSlide(pending.pane.scroll)
            endHandOff(showing: old)
        }
        swipeGhost?.removeFromSuperview()
        let landing = landingVelocity
        landingVelocity = nil
        // Set off already as the fingers lifted: from there, on the same clock.
        let started = landing == nil ? nil : landingStart
        landingStart = nil
        landingPane = nil
        if let started { from = started.offset }
        // Switched some other way under the fingers: the window's swipe pictures go back too.
        if swipeState == .tracking {
            onSwipeLook?(nil, 0, 0)
            endChromeBlend()
            swipeState = .finished
        }
        swipeEndWork?.cancel()
        swipeOffset = 0
        landFoldedKey(from: old, curve: landing == nil ? Tokens.Motion.spaceSwitch : Tokens.Motion.swipeSettle)
        clearSwipeDots()
        scrollView.layer?.removeAnimation(forKey: "slide")
        Tokens.Motion.withoutAnimation { scrollView.frame.origin.x = home }
        let side: CGFloat = direction < 0 ? -1 : 1
        let incoming = pane(side)
        hidePane(pane(-side))

        // In the middle of a drag the list itself takes the new space at once, so the drag carries on in it.
        if list.isDragging {
            hidePane(incoming)
            list.refreshDuringDrag()
            if let snapshot, direction != 0 { slideGhost(snapshot, direction: direction, from: from) }
            return
        }
        guard direction != 0, let old, let target = currentSpaceID, width > 0 else {
            hidePane(incoming)
            list.reload(animated: false)
            restoreListScroll()
            updateBottomFade()
            scheduleNeighbors()
            return
        }

        // The new space beside the list, where the fingers had it, or a width away.
        if incoming.scroll.isHidden || incoming.space != target { load(incoming, space: target) }
        incoming.list.fillNow()
        incoming.scroll.isHidden = false
        incoming.scroll.layer?.removeAnimation(forKey: "slide")
        incoming.scroll.layer?.removeAnimation(forKey: "fade")
        Tokens.Motion.withoutAnimation { incoming.scroll.frame = scrollView.frame }
        // The list holds on to the space you left while it goes.
        list.spaceOverride = old
        let work = DispatchWorkItem { [weak self] in self?.endHandOff(showing: nil) }
        handOff = (incoming, work)
        holdHover()
        followLists()

        if Tokens.Motion.reduceMotion {
            // Nothing slides: the two lists cross-fade where they stand, the old going as the new comes, so their
            // rows never show on top of each other.
            Self.fadeIn(incoming.scroll, duration: Tokens.Motion.crossfade)
            Self.fadeOut(scrollView, duration: Tokens.Motion.exit)
            followLists()
            DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.crossfade + 0.02, execute: work)
            return
        }
        let curve = landing == nil ? Tokens.Motion.spaceSwitch : Tokens.Motion.swipeSettle
        let velocity = landing ?? 0
        // The new list arrives from beside the old, at the fingers' speed after a swipe.
        let duration = Tokens.Motion.slide(incoming.scroll, fromOffsetX: side * width + from, curve: curve, fromKeyboard: true,
                                           velocity: velocity, began: started?.began)
        // The old one leaves the other way, a width over, side by side with it.
        Self.slideOut(scrollView, from: from, to: -side * width, like: incoming.scroll)
        // A swipe keeps both lists solid, as the fingers had them; otherwise the one leaving fades, so the two never
        // compete.
        if landing == nil { Self.fadeOut(scrollView, duration: Tokens.Motion.drawerOut) }
        followLists()
        // The swap waits for the slide to look done, not for a spring's last fraction of a point: then a swipe soon
        // after starts on the list itself, not on finishing this swap first (#650).
        let looksDone = min(duration, curve.duration * 4)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(looksDone, landing == nil ? Tokens.Motion.drawerOut : 0) + 0.02, execute: work)
    }

    /// A switch in progress: the pane bringing the new space in, and the swap to make once it's home.
    private var handOff: (pane: SpacePane, work: DispatchWorkItem)?

    /// The rows as they are now, in the list still sliding in for another space too.
    func refreshRows() {
        list.refreshRows()
        handOff?.pane.list.refreshRows()
    }

    /// The list sliding away has left on screen only, and may still lie over the one coming in: a press goes to that one.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard let incoming = handOff?.pane.scroll, let hit, hit.isDescendant(of: scrollView) else { return hit }
        return incoming.hitTest(convert(point, from: superview)) ?? self
    }

    #if DEBUG
    /// A space switch is still sliding its list in.
    var debugIsHandingOff: Bool { handOff != nil }
    /// How far the controls are blended to the look of the space a swipe brings in; nil while they show the window's own.
    var debugChromeBlendShare: CGFloat? { chromeBlend == nil ? nil : chromeShare }
    var debugChromeInkLayers: [(String, CALayer)] { chromeInkLayers }
    /// The lists' scroll views' layers: the sidebar's own and the panes beside it.
    var debugListLayers: [(String, CALayer)] {
        [("list", scrollView), ("left pane", panes.left.scroll), ("right pane", panes.right.scroll)].compactMap { name, view in view.layer.map { (name, $0) } }
    }
    /// Whether a swipe is under way: deciding, following the fingers, or its fingers just lifted.
    var debugSwipeState: String { "\(swipeState)" }
    /// Where the list showing `space` is drawn, from where a list rests; nil while none shows it.
    func debugListX(of space: UUID) -> CGFloat? {
        let shown = listScrolls.filter { scroll, list in !scroll.isHidden && (list.spaceOverride ?? currentSpaceID) == space }
        return shown.map { scroll, _ in scroll.frame.minX - Tokens.Sidebar.edge + Self.shownSlide(scroll) }.first
    }
    /// The field showing `space`'s page and where it's drawn, from where the field rests; nil while none shows it.
    func debugAddress(of space: UUID) -> (text: String, x: CGFloat)? {
        debugAddressView(of: space).map { ($0.accessibilityLabel() ?? "", Self.shownSlide($0)) }
    }
    func debugAddressView(of space: UUID) -> AddressView? {
        space == currentSpaceID ? address : swipeAddressShows?.space == space && !swipeAddress.isHidden ? swipeAddress : nil
    }
    /// The list showing beside the sidebar's own: the space a swipe pulls in, or a switch slides in.
    /// The other space's key over the folded column's while the lists slide (#737).
    var debugFoldedSpaceGhost: SpaceDotView { foldedSpaceGhost }
    var debugShownPane: SidebarListView? { [panes.left, panes.right].first { !$0.scroll.isHidden }?.list }
    /// Folded: the tops of the tiles and hairlines the column shows with `shown` as its list, in the sidebar's terms.
    func debugColumn(with shown: SidebarListView) -> (tiles: [CGFloat], lines: [CGFloat]) {
        func top(_ view: NSView) -> CGFloat { (view.convert(view.bounds, to: self).minY * 2).rounded() / 2 }
        func lines(in view: NSView) -> [NSView] {
            view.subviews.filter { !$0.isHidden }.flatMap { sub in
                sub is ColorView && sub.frame.height == Tokens.Metric.hairline ? [sub] : lines(in: sub)
            }
        }
        let grids = [favorites, pinnedTiles].filter { !$0.isHidden }.flatMap { $0.subviews.compactMap { $0 as? FavoriteTile }.filter { !$0.isHidden && $0.frame.width > 0 } }
        let rows = shown.subviews.filter { !$0.isHidden && $0.frame.height > 0 && !($0 is SeparatorRowView) && $0 is SidebarRowView }
        var drawn = lines(in: shown)
        if !pinnedLine.isHidden { drawn.append(pinnedLine) }
        return ((grids + rows).map(top).sorted(), drawn.map(top).sorted())
    }
    /// Where a list is drawn, in the sidebar's terms, and the column it's clipped to there.
    func debugListClip(of shown: SidebarListView) -> (drawn: NSRect, column: NSRect)? {
        guard let scroll = shown.enclosingScrollView, !scroll.isHidden, let layer = scroll.layer else { return nil }
        let slide = Tokens.Motion.shownSlide(layer) ?? 0
        let drawn = scroll.frame.offsetBy(dx: slide, dy: 0)
        return (drawn, self.layer?.masksToBounds == true ? bounds.intersection(drawn) : drawn)
    }
    #endif

    /// The swap: the list takes the space the pane brought in (or `showing`, when another switch is already on its
    /// way and the list has to stand in for the space on screen), in the same place and scrolled the same, and the pane
    /// goes.
    private func endHandOff(showing space: UUID?) {
        guard let pending = handOff else { return }
        handOff = nil
        pending.work.cancel()
        let override = space == currentSpaceID ? nil : space
        if override == nil, pending.pane.space == currentSpaceID, !list.isDragging, !pending.pane.list.isDragging {
            trade(with: pending.pane)
            scheduleNeighbors()
            followLists()
            return
        }
        let shown = pending.pane.scroll.contentView.bounds.origin.y
        scrollView.layer?.removeAnimation(forKey: "slide")
        scrollView.layer?.removeAnimation(forKey: "fade")
        list.spaceOverride = override
        Tokens.Motion.withoutAnimation {
            scrollView.frame.origin.x = Tokens.Sidebar.edge
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let maxY = max(0, list.frame.height - scrollView.contentView.bounds.height)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(shown, maxY)))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            updateBottomFade()
            hidePane(pending.pane)
        }
        if space == nil { scheduleNeighbors() }
        followLists()
    }

    /// A landing on the space `incoming` slid in: the lists trade places instead of rows. The pane, set up and drawn
    /// for that space where the list rests and scrolled the same, becomes the sidebar's list, and the list that slid
    /// out becomes a pane that still shows the space it left. Nothing on screen moves or is drawn again, where taking
    /// the space into the old list made and drew every row on the frame the switch landed (#651).
    private func trade(with incoming: SpacePane) {
        let old = main
        // Nothing changed since the pane was filled: its rows are as the list would set them.
        let asIs = incoming.loadedAt == SidebarListView.changes
        // The space left behind is now on the other side, where the next swipe back looks for it: its list goes
        // there, and the pane that was there takes the side the new space came from.
        panes = panes.left === incoming ? (left: panes.right, right: old) : (left: old, right: panes.left)
        main = incoming
        incoming.list.rowsPerTurn = nil
        incoming.list.takeOver(from: old.list, asIs: asIs)
        Tokens.Motion.withoutAnimation {
            // The list coming in keeps its slide's last sliver to rest, so it never jumps it.
            old.scroll.layer?.removeAnimation(forKey: "slide")
            for view in [incoming.scroll, old.scroll] { view.layer?.removeAnimation(forKey: "fade") }
            var frame = old.scroll.frame
            frame.origin.x = Tokens.Sidebar.edge
            if incoming.scroll.frame != frame { incoming.scroll.frame = frame }
            list.spaceOverride = nil
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            updateBottomFade()
            hidePane(old)
        }
        // The list that left showed its space up to now.
        old.loadedAt = SidebarListView.changes
        list.pinHeader()
        updateTopSeparator()
    }

    /// How far a view is drawn from its frame by a slide still running.
    private static func shownSlide(_ view: NSView) -> CGFloat {
        view.layer.flatMap(Tokens.Motion.shownSlide) ?? 0
    }

    /// Moves a view from `from` to `to` (offsets from where it stands) on the same curve and in the same time as
    /// `partner`'s slide, staying there until the swap takes it back.
    private static func slideOut(_ view: NSView, from: CGFloat, to: CGFloat, like partner: NSView) {
        guard let layer = view.layer else { return }
        let animation: CABasicAnimation
        if let lead = partner.layer?.animation(forKey: "slide") as? CABasicAnimation, let copy = lead.copy() as? CABasicAnimation {
            animation = copy
        } else {
            animation = CABasicAnimation()
            animation.duration = Tokens.Motion.spaceSwitch.duration
            animation.timingFunction = Tokens.Motion.spaceSwitch.timing
        }
        animation.keyPath = "transform.translation.x"
        animation.fromValue = from
        animation.toValue = to
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "slide")
    }

    private static func fadeOut(_ view: NSView, duration: TimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = duration
        fade.timingFunction = Tokens.Motion.easeOut
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        view.layer?.add(fade, forKey: "fade")
    }

    private static func fadeIn(_ view: NSView, duration: TimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = duration
        fade.timingFunction = Tokens.Motion.easeOut
        fade.fillMode = .backwards
        view.layer?.add(fade, forKey: "fade")
    }

    /// Mid-drag only: a picture of the old list slides out and fades, and the list, already the new space's, comes in.
    private func slideGhost(_ snapshot: NSImage, direction: CGFloat, from: CGFloat) {
        let width = bounds.width
        var end = scrollView.frame
        end.origin.x -= direction * width
        let ghost = NSImageView(frame: end)
        ghost.image = snapshot
        ghost.imageScaling = .scaleNone
        ghost.imageAlignment = .alignTopLeft
        ghost.wantsLayer = true
        addSubview(ghost)
        swipeGhost = ghost
        guard !Tokens.Motion.reduceMotion else { ghost.removeFromSuperview(); return }
        let duration = Tokens.Motion.slide(ghost, fromOffsetX: direction * width + from, curve: Tokens.Motion.spaceSwitch, fromKeyboard: true)
        Tokens.Motion.slide(scrollView, fromOffsetX: direction * width + from, curve: Tokens.Motion.spaceSwitch, fromKeyboard: true)
        Self.fadeOut(ghost, duration: Tokens.Motion.drawerOut)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(duration, Tokens.Motion.drawerOut) + 0.02) { ghost.removeFromSuperview() }
    }

    /// Fills a pane with a space's list, scrolled where you left that space.
    /// `ahead`: filled out of sight for a swipe to come, a row a turn (`SidebarListView.rowsPerTurn`).
    private func load(_ pane: SpacePane, space: UUID, ahead: Bool = false) {
        pane.list.privateLabel = list.privateLabel
        match(pane)
        pane.list.rowsPerTurn = ahead ? 1 : nil
        Tokens.Motion.withoutAnimation {
            pane.scroll.frame = scrollView.frame
            pane.list.spaceOverride = space
            pane.list.setFrameSize(NSSize(width: pane.scroll.contentSize.width, height: max(pane.list.frame.height, pane.scroll.contentSize.height)))
            pane.list.reload(animated: false)
            pane.list.layoutSubtreeIfNeeded()
            let maxY = max(0, pane.list.frame.height - pane.scroll.contentView.bounds.height)
            pane.scroll.contentView.scroll(to: NSPoint(x: 0, y: min(listScroll[space] ?? 0, maxY)))
            pane.scroll.reflectScrolledClipView(pane.scroll.contentView)
            Self.fade(pane.fade, for: pane.scroll, list: pane.list)
        }
        pane.loadedAt = SidebarListView.changes
    }

    private func hidePane(_ pane: SpacePane) {
        pane.scroll.layer?.removeAnimation(forKey: "slide")
        pane.scroll.layer?.removeAnimation(forKey: "fade")
        pane.scroll.isHidden = true
        followLists()
    }

    private var listScrolls: [(NSScrollView, SidebarListView)] {
        [(scrollView, list), (panes.left.scroll, panes.left.list), (panes.right.scroll, panes.right.list)]
    }

    /// Mid-switch the lists slide over the window's own color as it blends from one space's to the next, one surface
    /// (#649), clipped by the sidebar, so a list going out slides off the window's edge or under the page.
    private func followLists() {
        // A list whose place changed keeps its fade over all of it.
        for pane in [main, panes.left, panes.right] where !pane.scroll.isHidden && pane.fade.frame != Self.fadeFrame(of: pane.scroll) {
            Self.fade(pane.fade, for: pane.scroll, list: pane.list)
        }
        inkChromeOverLists()
    }

    /// Mid-swipe the address belongs to its space, as the rows do: each space's own field, in its own light or dark
    /// and on its own page, slides with its list, the one going out and the one coming in side by side, clipped to the
    /// sidebar. The row of buttons above it, the bar below and the favorites stay put, their ink moving from this
    /// space's light or dark to the next's with the fingers, as the color under them does. Let go, the rest of it rides
    /// the lists' own settle; called off, back the same way.
    private func inkChromeOverLists() {
        followAddresses()
        let width = bounds.width
        guard swipeState == .tracking, width > 0 else { return }
        if chromeFade != nil {
            // A swipe over the last one's landing starts from the window's look as it is now.
            chromeFade = nil
            endChromeBlend()
        }
        let incoming = swipeOffset > 0 ? swipeNeighbors.left : swipeOffset < 0 ? swipeNeighbors.right : nil
        blendChrome(toward: incoming, share: min(abs(swipeOffset) / width, 1))
    }

    /// A swipe's blend of the controls from the window's look to the look of the space coming in, and that space's
    /// page for the buttons and favorite for the favorites.
    private struct ChromeBlend {
        let space: UUID
        let from: NSAppearance, to: NSAppearance
        weak var tab: Tab?
        let favorite: UUID??
        /// Each button's ink in both looks, worked out once.
        var inks: [ObjectIdentifier: (NSColor, NSColor)] = [:]
        var dotInks: (NSColor, NSColor)
    }
    private var chromeBlend: ChromeBlend?
    /// How far the controls are toward the space coming in.
    private var chromeShare: CGFloat = 0
    /// The rest of the way after the fingers lift, on the lists' own settle.
    private var chromeFade: (from: CGFloat, to: CGFloat, began: CFTimeInterval, duration: TimeInterval,
                             progress: (TimeInterval) -> CGFloat, done: () -> Void)?

    /// The layers the controls' ink blend sets, named.
    private var chromeInkLayers: [(String, CALayer)] {
        let buttons = inkButtons.flatMap { button in button.inkLayers.enumerated().map { ("\(button.toolTip ?? "button") \($0.offset)", $0.element) } }
        let keys = (dots + [theirSpaceDot].compactMap { $0 }).enumerated().flatMap { i, dot in dot.inkLayers.enumerated().map { ("dot \(i) \($0.offset)", $0.element) } }
        let grids = [("favorite", favorites), ("pinned", pinnedTiles)].flatMap { name, grid in grid.inkLayers.enumerated().map { ("\(name) \($0.offset)", $0.element) } }
        return buttons + [("downloads circle", downloadsCircle)] + keys + grids
    }

    /// The buttons that stay put while the lists slide: the top row's and the bottom bar's.
    private var inkButtons: [IconButton] {
        [sidebarButton, backButton, forwardButton, reloadButton, downloadsButton, miniButton, newSpaceButton].filter { $0.isDescendant(of: self) }
    }

    private func blendChrome(toward space: UUID?, share: CGFloat) {
        guard let space, share > 0, let window else { endChromeBlend(); return }
        if chromeBlend?.space != space {
            let from = chromeBlend?.from ?? NSAppearance(named: window.effectiveAppearance.isDark ? .darkAqua : .aqua) ?? window.effectiveAppearance
            // Theirs opens its own window: this one keeps its look.
            let to = Library.shared.space(space)?.windowAppearance ?? from
            let picked = selectedFavorite?(space)
            var blend = ChromeBlend(space: space, from: from, to: to, tab: selectedTab?(space),
                                    favorite: picked != favorites.selectedID ? .some(picked) : .none,
                                    dotInks: (Tokens.Color.textPrimary.resolved(in: from), Tokens.Color.textPrimary.resolved(in: to)))
            for button in inkButtons { blend.inks[ObjectIdentifier(button)] = (button.tint.resolved(in: from), button.tint.resolved(in: to)) }
            chromeBlend = blend
        }
        chromeShare = share
        showChromeBlend()
    }

    private func showChromeBlend() {
        guard let blend = chromeBlend else { return }
        let t = chromeShare
        let there = blend.tab
        for button in inkButtons {
            guard let (here, away) = blend.inks[ObjectIdentifier(button)] else { continue }
            // Whether it's on there: the page there can go back or forward, or there's a page to reload.
            let on = button === backButton ? there?.canGoBackOrReturn ?? false : button === forwardButton ? there?.canGoForward ?? false
                : button === reloadButton ? there != nil : button.isEnabled
            let from: CGFloat = button.isEnabled ? 1 : Tokens.Opacity.disabled, to: CGFloat = on ? 1 : Tokens.Opacity.disabled
            button.blendInk(from: here, to: away, share: t, shown: from + (to - from) * t)
        }
        // Only the circle follows the buttons' ink; the ring's color is the window's, the same all the way.
        Tokens.Motion.withoutAnimation { tintDownloadsRing(ringToo: false) }
        let dotInk = blend.dotInks.0.mixed(t, with: blend.dotInks.1)
        for dot in dots + [theirSpaceDot].compactMap({ $0 }) { dot.inkOverride = dotInk }
        for grid in [favorites, pinnedTiles] { grid.blendLook(from: blend.from, to: blend.to, space: blend.space, share: t, selecting: blend.favorite, icons: !chromeSampling) }
    }
    /// While a landing samples the ink: the icons' pictures, never read, stay as they are.
    private var chromeSampling = false

    /// The controls in the window's own look again.
    private func endChromeBlend() {
        endChromeLanding()
        chromeFade = nil
        guard chromeBlend != nil else { return }
        chromeBlend = nil
        chromeShare = 0
        for button in [sidebarButton, backButton, forwardButton, reloadButton, downloadsButton, miniButton, newSpaceButton] { button.endInkBlend() }
        Tokens.Motion.withoutAnimation { tintDownloadsRing() }
        for dot in dots + [theirSpaceDot].compactMap({ $0 }) { dot.inkOverride = nil }
        for grid in [favorites, pinnedTiles] { grid.endBlend() }
    }

    /// After the fingers lift: the rest of the blend to `target` along the lists' own `settle` from `began`, so the
    /// controls arrive when the lists do and nothing changes after.
    private func finishChromeBlend(to target: CGFloat, began: CFTimeInterval,
                                   _ settle: (duration: TimeInterval, progress: (TimeInterval) -> CGFloat), then done: @escaping () -> Void) {
        endChromeLanding()
        let from = chromeShare
        guard chromeBlend != nil else { done(); return }
        guard abs(target - from) > 0.001, !Tokens.Motion.reduceMotion else {
            // Already there (the fingers held it all the way over, then lifted): the controls keep that look until
            // the switch this lift starts has given the window the same one, a turn of the run loop on. Ended now,
            // they showed in the look of the space being left for the frames the switch's work takes (#649).
            chromeFade = (target, target, began, 0, { _ in 1 }, done)
            DispatchQueue.main.async { [weak self] in self?.stepChromeFade() }
            return
        }
        chromeFade = (from, target, began, settle.duration, settle.progress, done)
        landChromeBlend()
    }

    /// A landing's ink on the render server: what it animates and the work still due.
    private var chromeLanding: (layers: [(CALayer, String)], end: DispatchWorkItem, turn: DispatchWorkItem?, again: DispatchWorkItem?)?
    private static let chromeLandingKey = "chromeLanding."

    /// The rest of the ink blend as keyframes sampled at 60 Hz from `start`; at the lift only the first quarter second.
    private func landChromeBlend(from start: CFTimeInterval? = nil) {
        guard let fade = chromeFade, chromeBlend != nil else { return }
        let lifting = start == nil
        let start = start ?? fade.began, finish = fade.began + fade.duration
        let until = lifting ? min(finish, start + 0.25) : finish
        guard until > start else { return }
        let count = max(2, Int((until - start) * 60))
        let shares = (0...count).map { i -> CGFloat in
            let t = start - fade.began + (until - start) * Double(i) / Double(count)
            return fade.from + (fade.to - fade.from) * (t >= fade.duration ? 1 : fade.progress(t))
        }
        let keys = dots + [theirSpaceDot].compactMap { $0 }
        var layers: [(layer: CALayer, values: [String: [Any?]])] = []
        func show(_ index: Int, recording: Bool) {
            chromeShare = shares[index]
            chromeSampling = recording
            defer { chromeSampling = false }
            showChromeBlend()
            for key in keys { key.displayIfNeeded() }
            guard recording else { return }
            for (_, layer) in chromeInkLayers {
                let at = layers.firstIndex { $0.layer === layer } ?? {
                    layers.append((layer, [:]))
                    return layers.count - 1
                }()
                for path in Self.inkKeyPaths(of: layer) {
                    var column = layers[at].values[path] ?? Array(repeating: nil, count: shares.count)
                    column[index] = path == "opacity" ? NSNumber(value: layer.isHidden ? 0 : layer.opacity) : layer.value(forKey: path)
                    layers[at].values[path] = column
                }
            }
        }
        let previous = chromeLanding
        chromeLanding = nil
        previous?.end.cancel()
        previous?.turn?.cancel()
        previous?.again?.cancel()
        Tokens.Motion.withoutAnimation {
            for index in shares.indices { show(index, recording: true) }
            // Where it is now, as the window shows it until the next change.
            show(0, recording: false)
        }
        var animated: [(CALayer, String)] = []
        for (layer, values) in layers {
            for (path, column) in values {
                guard let first = column.first(where: { $0 != nil }) ?? nil else { continue }
                let isColor = CFGetTypeID(first as CFTypeRef) == CGColor.typeID
                var filled: [Any] = column.map { value in
                    value ?? (path == "opacity" ? NSNumber(value: 0) : isColor ? CGColor.clear : first)
                }
                let key = Self.chromeLandingKey + path
                // A key's own ease from the switch is folded into the frames, as it showed over the stepped ink.
                if !lifting {
                    for name in layer.animationKeys() ?? [] where name != key {
                        guard let ease = layer.animation(forKey: name) as? CABasicAnimation, ease.keyPath == path,
                              ease.toValue == nil, ease.byValue == nil, ease.duration > 0 else { continue }
                        let began = ease.beginTime > 0 ? layer.convertTime(ease.beginTime, to: nil) : start
                        let lead = layer.animation(forKey: key) as? CAKeyframeAnimation
                        guard let from = ease.fromValue ?? lead.flatMap({ Self.value(of: $0, at: began, in: layer) }) else { continue }
                        let curve = ease.timingFunction ?? CAMediaTimingFunction(name: .linear)
                        filled = filled.enumerated().map { i, value in
                            let t = start + (until - start) * Double(i) / Double(count)
                            let p = Self.ease(curve, min(max((t - began) / ease.duration, 0), 1))
                            return Self.mix(from, value, by: p) ?? value
                        }
                        layer.removeAnimation(forKey: name)
                    }
                }
                guard zip(filled, filled.dropFirst()).contains(where: { !CFEqual($0 as CFTypeRef, $1 as CFTypeRef) }) else {
                    layer.removeAnimation(forKey: key)
                    continue
                }
                // A plain layer hidden now but shown on the way is shown by its opacity alone.
                if path == "opacity", layer.isHidden, !(layer.delegate is NSView) { layer.isHidden = false }
                let frames = CAKeyframeAnimation(keyPath: path)
                frames.values = filled
                frames.calculationMode = path == "contents" || path == "borderWidth" ? .discrete : .linear
                frames.duration = until - start
                frames.beginTime = layer.convertTime(start, from: nil)
                frames.fillMode = .both
                frames.isRemovedOnCompletion = false
                // Other moves of the same property stay on top, as they were over the stepped ink.
                let over = (layer.animationKeys() ?? []).filter { $0 != key && (layer.animation(forKey: $0) as? CAPropertyAnimation)?.keyPath == path }
                    .compactMap { name in layer.animation(forKey: name).map { (name, $0) } }
                layer.add(frames, forKey: key)
                for (name, animation) in over {
                    layer.removeAnimation(forKey: name)
                    layer.add(animation, forKey: name)
                }
                animated.append((layer, path))
            }
        }
        for (layer, path) in previous?.layers ?? [] where !animated.contains(where: { $0.0 === layer && $0.1 == path }) {
            layer.removeAnimation(forKey: Self.chromeLandingKey + path)
        }
        // The favorites' icons are pictures: they turn to the new look once, at halfway, on the main thread.
        var turn: DispatchWorkItem?
        if let cross = shares.firstIndex(where: { ($0 >= 0.5) != (shares[0] >= 0.5) }) {
            let work = DispatchWorkItem { [weak self] in
                guard let self, let blend = self.chromeBlend else { return }
                Tokens.Motion.withoutAnimation {
                    for grid in [self.favorites, self.pinnedTiles] {
                        grid.blendLook(from: blend.from, to: blend.to, space: blend.space, share: shares[cross], selecting: blend.favorite)
                    }
                }
            }
            turn = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, start + (until - start) * Double(cross) / Double(count) - CACurrentMediaTime()), execute: work)
        }
        // Sampled again once the switch has run, if `chromeSwitched` didn't.
        var again: DispatchWorkItem?
        if lifting {
            let work = DispatchWorkItem { [weak self] in self?.landChromeBlend(from: CACurrentMediaTime()) }
            again = work
            DispatchQueue.main.async(execute: work)
        }
        let end = DispatchWorkItem { [weak self] in self?.finishChromeLanding() }
        chromeLanding = (animated, end, turn, again)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, finish - CACurrentMediaTime()), execute: end)
    }

    /// A keyframe animation's value at media time `time`: its frames are evenly spaced and linear.
    private static func value(of frames: CAKeyframeAnimation, at time: CFTimeInterval, in layer: CALayer) -> Any? {
        guard let values = frames.values, values.count > 1, frames.duration > 0 else { return frames.values?.first }
        let local = layer.convertTime(time, from: nil) - frames.beginTime
        let x = min(max(local / frames.duration, 0), 1) * Double(values.count - 1)
        let i = min(Int(x), values.count - 2)
        if frames.calculationMode == .discrete { return values[Int(x.rounded(.down))] }
        return mix(values[i], values[i + 1], by: x - Double(i))
    }

    /// Two numbers or colors `share` of the way from `a` to `b`; nil for anything else.
    private static func mix(_ a: Any, _ b: Any, by share: Double) -> Any? {
        if let a = a as? NSNumber, let b = b as? NSNumber { return NSNumber(value: a.doubleValue + (b.doubleValue - a.doubleValue) * share) }
        guard CFGetTypeID(a as CFTypeRef) == CGColor.typeID, CFGetTypeID(b as CFTypeRef) == CGColor.typeID,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let x = (a as! CGColor).converted(to: space, intent: .defaultIntent, options: nil)?.components,
              let y = (b as! CGColor).converted(to: space, intent: .defaultIntent, options: nil)?.components, x.count == y.count else { return nil }
        return CGColor(colorSpace: space, components: zip(x, y).map { $0 + ($1 - $0) * CGFloat(share) })
    }

    /// How far along a timing curve is `x` of the way through its time.
    private static func ease(_ curve: CAMediaTimingFunction, _ x: Double) -> Double {
        var p1: [Float] = [0, 0], p2: [Float] = [0, 0]
        curve.getControlPoint(at: 1, values: &p1)
        curve.getControlPoint(at: 2, values: &p2)
        func bezier(_ u: Double, _ a: Float, _ b: Float) -> Double {
            3 * (1 - u) * (1 - u) * u * Double(a) + 3 * (1 - u) * u * u * Double(b) + u * u * u
        }
        var low = 0.0, high = 1.0
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if bezier(mid, p1[0], p2[0]) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, p1[1], p2[1])
    }

    /// The switch has run: the ink sampled again from now, before the next frame.
    func chromeSwitched() {
        guard let again = chromeLanding?.again, !again.isCancelled else { return }
        again.cancel()
        landChromeBlend(from: CACurrentMediaTime())
    }

    private static func inkKeyPaths(of layer: CALayer) -> [String] {
        ["opacity", "backgroundColor", "borderColor", "borderWidth", "shadowOpacity", "contents"] + (layer is CAShapeLayer ? ["strokeColor"] : [])
    }

    /// The landing's ink done: the controls set where it ended and its animations gone, in one transaction.
    private func finishChromeLanding() {
        guard let fade = chromeFade else { endChromeLanding(); return }
        CATransaction.begin()
        chromeShare = fade.to
        Tokens.Motion.withoutAnimation { showChromeBlend() }
        endChromeLanding()
        CATransaction.commit()
        chromeFade = nil
        fade.done()
    }

    private func endChromeLanding() {
        guard let landing = chromeLanding else { return }
        chromeLanding = nil
        landing.end.cancel()
        landing.turn?.cancel()
        landing.again?.cancel()
        for (layer, path) in landing.layers { layer.removeAnimation(forKey: Self.chromeLandingKey + path) }
    }

    private func stepChromeFade() {
        guard let fade = chromeFade else { return }
        let t = CACurrentMediaTime() - fade.began
        let p = t >= fade.duration ? 1 : fade.progress(t)
        chromeShare = fade.from + (fade.to - fade.from) * p
        CATransaction.begin()
        showChromeBlend()
        CATransaction.commit()
        guard p < 1 else {
            chromeFade = nil
            fade.done()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 120) { [weak self] in self?.stepChromeFade() }
    }

    /// The favorite you're on in a space, if you're on one there.
    var selectedFavorite: ((UUID) -> UUID?)?

    /// The field of the space beside the one you're in, mid-swipe or mid-switch: its own page in its own look, sliding
    /// with its list as the sidebar's own field slides with yours (`followAddresses`).
    private let swipeAddress = AddressView()
    private var swipeAddressShows: (space: UUID, tab: Tab?, url: URL?)?
    /// Both fields, clipped to the sidebar as they slide, as the lists are.
    private let addressClip = SlideClip()

    /// Each field where its space's list is: the sidebar's own with the list showing the space you're in, the other
    /// with the list beside it, sliding on the same curve, or held where the fingers have it.
    private func followAddresses() {
        guard address.superview === addressClip else { swipeAddress.isHidden = true; return }
        let current = currentSpaceID
        let shown = listScrolls.filter { scroll, _ in !scroll.isHidden }
        func offset(_ scroll: NSScrollView) -> CGFloat { scroll.frame.minX - Tokens.Sidebar.edge }
        let own = shown.first { ($0.1.spaceOverride ?? current) == current }
        Self.mirror(address, like: own?.0, by: own.map { offset($0.0) } ?? 0)
        guard let other = shown.first(where: { ($0.1.spaceOverride ?? current) != current }),
              let space = other.1.spaceOverride ?? current, space != Headless.spaceID else {
            swipeAddress.isHidden = true
            swipeAddress.layer?.removeAllAnimations()
            return
        }
        dressSwipeAddress(for: space)
        swipeAddress.isHidden = false
        Self.mirror(swipeAddress, like: other.0, by: offset(other.0))
    }

    /// `view` drawn where `scroll` is, `delta` over from it: the same slide or hold, the same fade, on the same clock.
    private static func mirror(_ view: NSView, like scroll: NSScrollView?, by delta: CGFloat) {
        guard let layer = view.layer else { return }
        for key in ["slide", "fade"] {
            if let running = scroll?.layer?.animation(forKey: key) as? CABasicAnimation, let copy = running.copy() as? CABasicAnimation {
                if key == "slide", delta != 0 {
                    if let from = copy.fromValue as? NSNumber { copy.fromValue = from.doubleValue + Double(delta) }
                    if let to = copy.toValue as? NSNumber { copy.toValue = to.doubleValue + Double(delta) }
                }
                // Where a slide ends the field stays, out of sight with its list, until the next look puts it right.
                if key == "slide" {
                    copy.fillMode = .both
                    copy.isRemovedOnCompletion = false
                }
                layer.add(copy, forKey: key)
            } else if key == "slide", delta != 0 {
                hold(view, at: delta)
            } else if layer.animation(forKey: key) != nil {
                layer.removeAnimation(forKey: key)
            }
        }
    }

    #if DEBUG
    /// How much of a sidebar button shows, as drawn now.
    func debugShown(_ view: NSView) -> Float { (view.layer?.presentation() ?? view.layer)?.opacity ?? 1 }
    #endif

    /// While the lists slide under the pointer nothing lights up or opens a preview, until the pointer itself moves.
    private func holdHover() {
        HoverHold.hold(self) { [weak self] in self.map { $0.swipeState != .tracking && $0.handOff == nil } ?? true }
        for shown in [list, panes.left.list, panes.right.list] { shown.clearHover() }
    }

    /// The slide bringing the new space's list in, after a swipe lands: the page follows it on the same curve.
    var landingSlide: CABasicAnimation? {
        (handOff?.pane ?? landingPane)?.scroll.layer?.animation(forKey: "slide") as? CABasicAnimation
    }
    #if DEBUG
    /// When the slide bringing the new list in began, in media time, while it runs.
    var debugLandingBegan: CFTimeInterval? {
        guard let layer = (handOff?.pane ?? landingPane)?.scroll.layer, let slide = layer.animation(forKey: "slide"), slide.beginTime > 0 else { return nil }
        return layer.convertTime(slide.beginTime, to: nil)
    }
    #endif
    /// The pane a landing set off with, before the switch hands it over.
    private weak var landingPane: SpacePane?

    private var neighborWork: DispatchWorkItem?

    // In a window, once things are still, the spaces either side get ready for a swipe, as after a switch.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { scheduleNeighbors() }
    }

    /// After a switch, once things are still, the spaces either side are put in their panes, out of sight, so the next
    /// swipe finds them made and only has to bring them up to date.
    private func scheduleNeighbors(postponed: Int = 0) {
        neighborWork?.cancel()
        let seen = SidebarListView.changes
        let work = DispatchWorkItem { [weak self] in
            // The list changed meanwhile (a tab closed, one opened) and its rows may still be moving: the neighbors
            // wait for a still moment, a few times at most.
            if SidebarListView.changes != seen, postponed < 4 { self?.scheduleNeighbors(postponed: postponed + 1); return }
            self?.prepareNeighbors(next: 0)
        }
        neighborWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// One side per turn of the run loop, so neither holds up a scroll that has just started.
    private func prepareNeighbors(next index: Int) {
        guard !isPrivate, handOff == nil, swipeState != .tracking, let current = currentSpaceID else { return }
        guard index < 2 else {
            // Once their rows, filled a few a turn, are all made.
            let work = DispatchWorkItem { [weak self] in self?.drawNeighborsAhead(step: 0) }
            neighborWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            return
        }
        if index == 0 {
            let near = Self.neighbors(of: current, in: listedSpaces().map(\.id), theirs: false)
            onSwipeMayStart?([near.left, near.right].compactMap { $0 })
        }
        let spaces = listedSpaces()
        guard let at = spaces.firstIndex(where: { $0.id == current }) else { return }
        let side: CGFloat = index == 0 ? 1 : -1
        let neighbor = at + Int(side)
        let pane = pane(side)
        if pane.scroll.isHidden, spaces.indices.contains(neighbor), pane.space != spaces[neighbor].id || pane.list.subviews.isEmpty {
            load(pane, space: spaces[neighbor].id, ahead: true)
        }
        let work = DispatchWorkItem { [weak self] in self?.prepareNeighbors(next: index + 1) }
        neighborWork = work
        DispatchQueue.main.async(execute: work)
    }

    /// Then, a step per turn while nothing moves, each neighbor's list is drawn out of sight, and the window is asked
    /// to draw its page, so the first swipe only shows them.
    private func drawNeighborsAhead(step: Int, postponed: Int = 0) {
        guard step < 6, handOff == nil, swipeState == .idle, let current = currentSpaceID, window != nil else { return }
        if SwipeAhead.inputIsRecent {
            guard postponed < 6 else { return }
            let work = DispatchWorkItem { [weak self] in self?.drawNeighborsAhead(step: step, postponed: postponed + 1) }
            neighborWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
            return
        }
        let near = Self.neighbors(of: current, in: listedSpaces().map(\.id), theirs: false)
        let side: CGFloat = step % 2 == 0 ? -1 : 1
        if let neighbor = side < 0 ? near.left : near.right {
            if step < 2 {
                let pane = pane(side)
                // Only a list filled for that space as things are now, where it shows: anything else is filled again on the swipe.
                let key = "\(neighbor) \(pane.loadedAt) \(pane.scroll.frame) \(effectiveAppearance.name.rawValue)"
                if pane.scroll.isHidden, pane.space == neighbor, pane.loadedAt == SidebarListView.changes, !pane.list.subviews.isEmpty,
                   pane.scroll.frame == scrollView.frame, pane.drawnAhead != key {
                    SwipeAhead.step {
                        pane.list.fillNow()
                        SwipeAhead.draw(pane.scroll)
                    }
                    pane.drawnAhead = key
                }
            } else if step < 4 {
                // Its field, which slides in with its list; one field for both sides, so the right's is kept.
                SwipeAhead.step { drawAddressAhead(for: neighbor) }
            } else {
                onSwipeDrawAhead?(neighbor)
            }
        }
        let work = DispatchWorkItem { [weak self] in self?.drawNeighborsAhead(step: step + 1) }
        neighborWork = work
        DispatchQueue.main.async(execute: work)
    }

    /// `space`'s field as a swipe shows it, drawn out of sight; the swipe shows it again if its page has changed since.
    private func drawAddressAhead(for space: UUID) {
        guard address.superview === addressClip, swipeAddress.isHidden else { return }
        dressSwipeAddress(for: space)
        SwipeAhead.draw(swipeAddress)
    }

    /// The other field showing `space`'s page, where the sidebar's own field is; left as it is if it shows it already.
    private func dressSwipeAddress(for space: UUID) {
        let tab = selectedTab?(space), look = Library.shared.space(space)?.windowAppearance
        if swipeAddressShows?.space != space || swipeAddressShows?.tab !== tab || swipeAddressShows?.url != tab?.url
            || swipeAddress.appearance?.name != look?.name {
            swipeAddressShows = (space, tab, tab?.url)
            swipeAddress.appearance = look
            swipeAddress.space = space
            if swipeAddress.frame != address.frame { swipeAddress.frame = address.frame }
            swipeAddress.atOnce {
                swipeAddress.show(url: tab?.url, notSecure: tab?.isNotSecure ?? false)
                swipeAddress.setSaved(tab?.bookmarkID != nil && tab?.isPrivate != true, canSave: AddressView.canSave(for: tab))
                dressAddress?(swipeAddress, space)
            }
        }
        if swipeAddress.frame != address.frame { swipeAddress.frame = address.frame }
    }

    /// While the window is still: a space either side, its page to draw ahead, out of sight.
    var onSwipeDrawAhead: ((UUID) -> Void)?

    func listSnapshot() -> NSImage? {
        let rect = scrollView.bounds
        guard let rep = scrollView.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        scrollView.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        return image
    }

    // MARK: Two-finger swipe between spaces

    var onSwipeSpace: ((Int) -> Bool)?
    /// Mid-swipe: the space coming in, how far, 0 to 1, and which way the list moves (1 right, -1 left); nil and 0
    /// once the list springs home.
    var onSwipeLook: ((UUID?, CGFloat, CGFloat) -> Void)?
    /// The window and floating sidebar ride the lists' spring. Nil means the lists are going home.
    typealias SwipeSettle = (began: CFTimeInterval, duration: TimeInterval, progress: (TimeInterval) -> CGFloat)
    var onSwipeSettle: ((UUID?, SwipeSettle) -> Void)?
    /// Fingers down on the sidebar, a swipe maybe to come: the spaces either side, to get their pages ready.
    var onSwipeMayStart: (([UUID]) -> Void)?

    /// Where a gesture over the sidebar is: not yet known to be sideways or up and down, following the fingers
    /// sideways, scrolling the list, or let go (its momentum still to swallow).
    private enum SwipeState { case idle, deciding, tracking, scrolling, finished }
    private var swipeState = SwipeState.idle
    /// The lists slide between spaces, or fingers just down may be about to. Fingers whose lift went elsewhere stop
    /// counting a moment after their last event (#1028).
    private var listsMaySlide: Bool {
        swipeState == .tracking || (swipeState == .deciding && ProcessInfo.processInfo.systemUptime - lastSwipeEventTime < 0.5)
    }

    /// Called by the window for every scroll over the sidebar. From the first sideways movement the list follows
    /// the fingers, with the next space sliding in beside it, so you can move a little and come back. Letting go
    /// lands on whichever space is nearer, or the next one after a flick that way; otherwise the list springs home.
    /// Up and down scrolls the list as usual: the first few points decide which way a gesture goes, for all of it.
    /// Returns true when it handled the event.
    func handleSwipe(_ event: NSEvent) -> Bool {
        // The lists are about to slide: nothing waits to unfold from a tile that's leaving (#1010).
        if event.phase == .began || event.phase == .mayBegin { hideFoldedLabel() }
        let now = event.timestamp > 0 ? event.timestamp : ProcessInfo.processInfo.systemUptime
        let gap = now - lastSwipeEventTime
        lastSwipeEventTime = now

        // A mouse: a notched wheel tilted sideways or turned with Shift, or one that scrolls smoothly (Logi Options+,
        // Mos) and so sends fine steps with no gesture phases. A tiny nudge sideways switches straight away.
        let momentum = event.momentumPhase != []
        if !event.hasPreciseScrollingDeltas || (event.phase == [] && !momentum) {
            return handleWheel(event, now: now, gap: gap)
        }

        // A new gesture starts on its first phase.
        if event.phase == .began || event.phase == .mayBegin {
            // The last one's end never came: it lets go where it is before this one starts.
            if swipeState == .tracking { finishSwipe(velocity: 0) }
            beginSwipe()
        }

        switch swipeState {
        case .idle:
            // Momentum from a scroll that's over, or a gesture that started before the pointer came over the sidebar.
            if momentum { return false }
            beginSwipe()
        case .scrolling:
            // Its momentum, if any, scrolls the list too (idle lets it through).
            if event.phase == .ended || event.phase == .cancelled { swipeState = .idle }
            return false
        case .finished:
            // The rest of a sideways gesture is part of it, momentum included, so the list never drifts after it.
            if event.momentumPhase == .ended || event.momentumPhase == .cancelled { swipeState = .idle; return true }
            // Fingers still down after the end went missing: pick the list back up.
            guard event.phase == .changed else { return true }
            // It may have landed on another space meanwhile: its neighbors are the ones now.
            swipeGeneration += 1
            findNeighbors()
            startTracking()
        case .deciding, .tracking:
            break
        }
        if momentum { return true }

        if swipeState == .deciding {
            if event.phase == .ended || event.phase == .cancelled { swipeState = .idle; return false }
            swipeAccumX += event.scrollingDeltaX
            swipeAccumY += event.scrollingDeltaY
            if abs(swipeAccumY) >= SpaceSwipe.axisLock, abs(swipeAccumY) > abs(swipeAccumX) {
                swipeState = .scrolling
                return false
            }
            guard abs(swipeAccumX) >= SpaceSwipe.axisLock, abs(swipeAccumX) > abs(swipeAccumY) else {
                // Still deciding; hold sideways movement so the list doesn't twitch.
                return abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            }
            startTracking()
            swipeTravel += swipeAccumX
            swipeSamples.append((now, swipeAccumX))
            moveSwipe()
            scheduleSwipeEnd()
            return true
        }

        // Following the fingers.
        if event.phase == .ended || event.phase == .cancelled {
            swipeSamples.append((now, 0))
            finishSwipe(velocity: event.phase == .ended ? SpaceSwipe.velocity(swipeSamples, at: now) : 0, cancelled: event.phase == .cancelled)
            return true
        }
        swipeTravel += event.scrollingDeltaX
        swipeSamples.append((now, event.scrollingDeltaX))
        swipeSamples.removeAll { now - $0.time > SpaceSwipe.velocityWindow }
        moveSwipe()
        scheduleSwipeEnd()
        return true
    }

    // MARK: A finger across the sidebar

    /// One finger sideways across the sidebar: the same swipe two fingers make on the trackpad. Up and down still
    /// scrolls the list, which waits only until the finger has gone far enough to show which way it goes.
    private(set) var touchSwipe: TouchSwipeRecognizer?
    private var touchSwipeX: CGFloat = 0

    private func addTouchSwipe() {
        let swipe = TouchSwipeRecognizer { [weak self] swipe in self?.touchSwipeChanged(swipe) }
        // Two fingers too, as on the trackpad.
        swipe.maxFingers = 2
        swipe.landed = { [weak self] swipe in
            TouchLog.note("sidebar landed seen by \(TouchLog.recognizers(from: self?.hitTest(self?.superview?.convert(swipe.start, from: self) ?? .zero)))")
        }
        swipe.failed = { [weak swipe] in
            TouchLog.note("sidebar swipe failed fingers=\(swipe?.fingers ?? 0) moved=\(Int(swipe?.translation.x ?? 0)),\(Int(swipe?.translation.y ?? 0))")
        }
        swipe.decides = { swipe in
            TouchHold.current == nil && TouchSwipe.verdict(swipe.translation, forgiving: true) == .sideways
        }
        // At its edge a finger resizes the sidebar instead.
        swipe.touchOnly.accepts = { [weak self] point in self?.touchSwipeTakes(at: point) ?? false }
        swipe.touchOnly.outranks = { [weak self] other in
            guard let self, #available(macOS 27, *) else { return false }
            return [self.scrollView, self.panes.left.scroll, self.panes.right.scroll].contains { $0.scrollGestureForRelationships === other }
        }
        addGestureRecognizer(swipe)
        touchSwipe = swipe
    }

    /// Whether a finger landing at `point` (own coordinates) may switch spaces: not where the window's sidebar edge takes it.
    func touchSwipeTakes(at point: NSPoint) -> Bool {
        var view = superview
        while let current = view, !(current is BrowserRootView) { view = current.superview }
        guard let root = view as? BrowserRootView else { return true }
        return !root.sidebarEdgeTakesTouch(at: root.convert(point, from: self))
    }

    private func touchSwipeChanged(_ swipe: TouchSwipeRecognizer) {
        let x = swipe.translation.x
        let now = ProcessInfo.processInfo.systemUptime
        switch swipe.state {
        case .began:
            // From where the finger is now: the travel it took to decide counts, so nothing jumps.
            touchSwipeX = x
            touchSwipeBegan()
            touchSwipeMoved(by: x, at: now)
        case .changed:
            touchSwipeMoved(by: x - touchSwipeX, at: now)
            touchSwipeX = x
        case .ended:
            touchSwipeEnded(velocity: swipe.velocity.x, cancelled: false)
        case .cancelled, .failed:
            touchSwipeEnded(velocity: 0, cancelled: true)
        default:
            break
        }
    }

    /// The finger is going sideways: from here the list follows it, as it follows two fingers on the trackpad.
    func touchSwipeBegan() {
        if swipeState == .tracking { finishSwipe(velocity: 0) }
        beginSwipe()
        startTracking()
    }

    /// The finger moved `dx` points (positive to the right) at `time`.
    func touchSwipeMoved(by dx: CGFloat, at time: TimeInterval) {
        guard swipeState == .tracking else { return }
        swipeTravel += dx
        swipeSamples.append((time, dx))
        swipeSamples.removeAll { time - $0.time > SpaceSwipe.velocityWindow }
        moveSwipe()
    }

    /// Lifted going `velocity` points a second: lands on the next space or springs home, as letting go of a trackpad
    /// swipe does.
    func touchSwipeEnded(velocity: CGFloat, cancelled: Bool) {
        guard swipeState == .tracking else { return }
        finishSwipe(velocity: velocity, cancelled: cancelled)
        swipeState = .idle
    }

    /// One turn of the wheel, however many notches or fine steps it sends, moves one space: steps closer together
    /// than a moment belong to the same turn, so a free spinning wheel never races through every space.
    private func handleWheel(_ event: NSEvent, now: TimeInterval, gap: TimeInterval) -> Bool {
        if gap > SpaceSwipe.wheelTurnGap {
            wheelAccumX = 0
            wheelAccumY = 0
            wheelTurnSwitched = false
        }
        wheelAccumX += event.scrollingDeltaX
        wheelAccumY += event.scrollingDeltaY
        // Up and down scrolls the list as usual.
        guard abs(wheelAccumX) > abs(wheelAccumY) else { return false }
        // A notch is enough; fine steps need the same few points that tell a trackpad gesture is sideways.
        if !wheelTurnSwitched, abs(wheelAccumX) > (event.hasPreciseScrollingDeltas ? SpaceSwipe.axisLock : 0) {
            wheelTurnSwitched = true
            _ = onSwipeSpace?(wheelAccumX > 0 ? -1 : 1)
        }
        return true
    }

    private var lastSwipeEventTime: TimeInterval = 0

    /// For Help › Report a Problem: where its space swipe stands, read only (#775).
    var swipeStatus: ProblemReport.SpaceSwipeStatus {
        let now = ProcessInfo.processInfo.systemUptime
        return .init(state: "\(swipeState)", lastScroll: lastSwipeEventTime > 0 ? now - lastSwipeEventTime : nil,
                     landing: landingPane != nil, handOff: handOff != nil, listDragging: list.isDragging,
                     fingerSwipe: touchSwipe?.isEnabled)
    }
    private var wheelAccumX: CGFloat = 0
    private var wheelAccumY: CGFloat = 0
    private var wheelTurnSwitched = false
    private var swipeAccumX: CGFloat = 0
    private var swipeAccumY: CGFloat = 0
    /// How far the fingers have moved sideways since the list started following them.
    private var swipeTravel: CGFloat = 0
    /// Where that puts the list: the travel, held back past the first and last space.
    private var swipeTarget: CGFloat = 0
    /// How far the list is drawn from home right now (stays 0 with Reduce Motion, where nothing moves until it lands).
    private var swipeOffset: CGFloat = 0
    private var swipeSamples: [(time: TimeInterval, dx: CGFloat)] = []
    /// The spaces on either side of the one this gesture started in.
    private var swipeNeighbors: (left: UUID?, right: UUID?) = (nil, nil)
    /// False with one space: a swipe is still followed, so the list never drifts, but nothing moves (#1052).
    private var swipeHasSomewhereToGo: Bool { swipeNeighbors.left != nil || swipeNeighbors.right != nil }
    /// Where the list was when these fingers picked it up: home, or partway in from a swipe still landing.
    private var swipeBase: CGFloat = 0
    /// Set while a swipe lands, so the new list carries on at the fingers' speed.
    private var landingVelocity: CGFloat?
    private weak var swipeGhost: NSView?
    private var swipeEndWork: DispatchWorkItem?
    /// Counts gestures, so a spring-back finishing late doesn't hide the neighbor a newer gesture is showing.
    private var swipeGeneration = 0
    /// Taps once as the fingers pass the point where letting go would switch, and again coming back under it.
    private var swipeCrossing = SpaceSwipe.Crossing()

    private func beginSwipe() {
        swipeGeneration += 1
        swipeState = .deciding
        swipeAccumX = 0
        swipeAccumY = 0
        swipeEndWork?.cancel()
        findNeighbors()
        onSwipeMayStart?([swipeNeighbors.left, swipeNeighbors.right].compactMap { $0 })
    }

    /// The spaces either side of the one in front now. A private window switches to none.
    private func findNeighbors() {
        guard !isPrivate, let current = currentSpaceID else { swipeNeighbors = (nil, nil); return }
        swipeNeighbors = Self.neighbors(of: current, in: listedSpaces().map(\.id), theirs: showsTheirSpace())
    }

    /// The spaces either side of `current`; past your last one, theirs while it's in the row.
    static func neighbors(of current: UUID, in spaces: [UUID], theirs: Bool) -> (left: UUID?, right: UUID?) {
        guard let index = spaces.firstIndex(of: current) else { return (nil, nil) }
        return (index > 0 ? spaces[index - 1] : nil,
                index + 1 < spaces.count ? spaces[index + 1] : theirs ? Headless.spaceID : nil)
    }

    /// The gesture is sideways: from here the list follows the fingers. Caught while still settling from the last
    /// swipe, it's picked up from where it is on screen.
    private func startTracking() {
        swipeState = .tracking
        swipeSamples = []
        guard swipeHasSomewhereToGo else { return }
        holdHover()
        var shown = Self.shownSlide(scrollView)
        if let pending = handOff {
            // Still sliding in from the last switch: the space coming in is the one picked up, from where it is.
            shown = pending.pane.scroll.frame.minX - Tokens.Sidebar.edge + Self.shownSlide(pending.pane.scroll) - swipeOffset
            endHandOff(showing: nil)
        }
        scrollView.layer?.removeAnimation(forKey: "slide")
        for pane in [panes.left, panes.right] { pane.scroll.layer?.removeAnimation(forKey: "slide") }
        swipeGhost?.removeFromSuperview()
        swipeTravel = SpaceSwipe.travel(toOffset: swipeOffset + shown, width: bounds.width,
                                        hasLeft: swipeNeighbors.left != nil, hasRight: swipeNeighbors.right != nil)
        // Picked up mid-landing, the list starts away from home: these fingers' own movement is from there.
        swipeBase = SpaceSwipe.offset(forTravel: swipeTravel, width: bounds.width,
                                      hasLeft: swipeNeighbors.left != nil, hasRight: swipeNeighbors.right != nil)
        swipeCrossing.reset(offset: swipeBase, width: bounds.width, hasLeft: swipeNeighbors.left != nil, hasRight: swipeNeighbors.right != nil)
        moveSwipe()
    }

    private func moveSwipe() {
        guard swipeHasSomewhereToGo else { return }
        swipeTarget = SpaceSwipe.offset(forTravel: swipeTravel, width: bounds.width,
                                        hasLeft: swipeNeighbors.left != nil, hasRight: swipeNeighbors.right != nil)
        if swipeCrossing.update(offset: swipeTarget, width: bounds.width,
                                hasLeft: swipeNeighbors.left != nil, hasRight: swipeNeighbors.right != nil) { Haptics.snap() }
        // With Reduce Motion nothing slides: the gesture still decides, and the space changes in place.
        guard !Tokens.Motion.reduceMotion else { return }
        // One transaction for the whole move: each nested change would otherwise go to the render server on its own.
        CATransaction.begin()
        defer { CATransaction.commit() }
        swipeOffset = swipeTarget
        // The lists follow the fingers by their layers alone: frames stay put, so nothing is laid out again and the
        // window's regions aren't worked out again on every event.
        Tokens.Motion.withoutAnimation {
            if scrollView.frame.minX != Tokens.Sidebar.edge { scrollView.frame.origin.x = Tokens.Sidebar.edge }
            Self.hold(scrollView, at: swipeOffset)
            showNeighbor()
        }
        followLists()
        // The dots follow too: the pill shrinks on this space and grows on the one coming in.
        let width = bounds.width
        let share = width > 0 ? min(abs(swipeOffset) / width, 1) : 0
        let incoming = swipeOffset > 0 ? swipeNeighbors.left : swipeOffset < 0 ? swipeNeighbors.right : nil
        for dot in dots + [theirSpaceDot].compactMap({ $0 }) {
            dot.swipeShare = dot.spaceID == currentSpaceID ? 1 - share : dot.spaceID == incoming ? share : nil
        }
        // Folded, the space key gives way to the one coming in as far as the fingers have brought it.
        if isFolded, !foldedSpaceButton.isHidden { crossFadeFoldedKey(to: incoming, share: share) }
        // And the window's color, from this space's toward the one coming in.
        onSwipeLook?(incoming, share, swipeOffset < 0 ? -1 : 1)
    }

    /// The folded column's key for the space `id`: its icon, or its name's first letter.
    private func dressFoldedKey(_ key: SpaceDotView, for id: UUID) {
        if id == Headless.spaceID {
            key.spaceID = id
            key.color = .gray
            key.icon = Headless.spaceSymbol
            key.initialOf = nil
            key.isSelected = false
            return
        }
        guard let space = Library.shared.space(id) else { return }
        key.spaceID = id
        key.color = space.swatch
        key.icon = space.icon
        key.initialOf = space.name
        key.isSelected = true
    }

    /// The key at `1 - share` and the space `incoming`'s over it at `share`; none coming in, the key alone.
    private func crossFadeFoldedKey(to incoming: UUID?, share: CGFloat) {
        Tokens.Motion.withoutAnimation {
            guard let incoming, incoming != foldedSpaceButton.spaceID else {
                foldedSpaceGhost.isHidden = true
                foldedSpaceButton.alphaValue = 1
                return
            }
            dressFoldedKey(foldedSpaceGhost, for: incoming)
            foldedSpaceGhost.isHidden = false
            foldedSpaceGhost.alphaValue = share
            foldedSpaceButton.alphaValue = 1 - share
        }
    }

    /// A switch landing: the key shows the space come in, fading up from where the fingers left it as the space
    /// left fades out over it, with the lists' slide.
    private func landFoldedKey(from old: UUID?, curve: Tokens.Motion.Curve) {
        guard isFolded, !foldedSpaceButton.isHidden, let old, let current = currentSpaceID, old != current else {
            foldedSpaceGhost.isHidden = true
            foldedSpaceButton.alphaValue = 1
            return
        }
        // How far the new space's key had come in under the fingers: none for a switch by key or click.
        let came = !foldedSpaceGhost.isHidden && foldedSpaceGhost.spaceID == current ? foldedSpaceGhost.alphaValue : 0
        Tokens.Motion.withoutAnimation {
            dressFoldedKey(foldedSpaceButton, for: current)
            dressFoldedKey(foldedSpaceGhost, for: old)
            foldedSpaceGhost.isHidden = false
            foldedSpaceButton.alphaValue = came
            foldedSpaceGhost.alphaValue = 1 - came
        }
        let ghost = foldedSpaceGhost
        Tokens.Motion.animate(curve, evenFromKeyboard: true, {
            self.foldedSpaceButton.animator().alphaValue = 1
            ghost.animator().alphaValue = 0
        }, completion: {
            if ghost.alphaValue == 0 { ghost.isHidden = true }
        })
    }

    /// The dots go back to showing only the space you're in.
    private func clearSwipeDots() { (dots + [theirSpaceDot].compactMap { $0 }).forEach { $0.swipeShare = nil } }

    /// Puts the space the fingers are pulling in one sidebar width beside the current list. Its pane was filled ahead
    /// of time; here it's only brought up to date, a row at a time where anything changed.
    private func showNeighbor() {
        let side: CGFloat = swipeOffset > 0 ? -1 : 1
        if !pane(-side).scroll.isHidden { hidePane(pane(-side)) }
        let shown = pane(side)
        // Their space has no list here: their tabs are in their window, which comes up as the swipe lands.
        guard swipeOffset != 0, let neighbor = side < 0 ? swipeNeighbors.left : swipeNeighbors.right, neighbor != Headless.spaceID else {
            if !shown.scroll.isHidden { hidePane(shown) }
            return
        }
        if shown.scroll.isHidden {
            match(shown)
            // Filled ahead (prepareNeighbors) and nothing has changed since: shown as it is, with no work.
            if shown.space != neighbor || shown.loadedAt != SidebarListView.changes || shown.list.subviews.isEmpty
                || shown.list.frame.width != shown.scroll.contentSize.width {
                load(shown, space: neighbor)
            }
            // Filled ahead a few rows a turn: what's left comes now.
            shown.list.fillNow()
            shown.scroll.isHidden = false
        } else if shown.space != neighbor {
            load(shown, space: neighbor)
        }
        placePanes()
    }

    /// Each pane out during a swipe sits a sidebar width beside the list, on its side; one bringing a switch in is
    /// where the list is.
    /// Holds `view` `x` points over from its frame, as a slide would, with no animation: a swipe's lists follow the
    /// fingers this way.
    private static func hold(_ view: NSView, at x: CGFloat) {
        guard let layer = view.layer else { return }
        // On whole device pixels, as a frame would be, so the rows' text stays crisp and lands where it rests.
        let scale = view.window?.backingScaleFactor ?? 2
        let x = (x * scale).rounded() / scale
        let still = CABasicAnimation(keyPath: "transform.translation.x")
        still.fromValue = x
        still.toValue = x
        still.duration = Tokens.Motion.hold
        still.fillMode = .both
        still.isRemovedOnCompletion = false
        layer.add(still, forKey: "slide")
    }

    private func placePanes() {
        for (side, pane) in [(CGFloat(-1), panes.left), (1, panes.right)] where !pane.scroll.isHidden {
            var frame = scrollView.frame
            // While the fingers hold it, it's where the list is and its layer carries it beside: a view out of sight
            // by its frame isn't drawn, and its rows would come in blank.
            let held = swipeState == .tracking && handOff?.pane !== pane
            if handOff?.pane !== pane, !held { frame.origin.x += side * bounds.width }
            if pane.scroll.frame != frame { pane.scroll.frame = frame }
            if held { Self.hold(pane.scroll, at: side * bounds.width + swipeOffset) }
        }
    }

    /// A safety net for an end that never arrives (macOS sometimes drops it): resting fingers send nothing, so it
    /// waits long, and then only springs home, never switching space under fingers that may still be down.
    private func scheduleSwipeEnd() {
        swipeEndWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.swipeState == .tracking else { return }
            self.finishSwipe(velocity: 0, cancelled: true)
        }
        swipeEndWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    /// Letting go: lands on the next space or springs home, carrying on at the fingers' speed either way.
    private func finishSwipe(velocity: CGFloat, cancelled: Bool = false) {
        swipeEndWork?.cancel()
        guard swipeState == .tracking else { return }
        swipeState = .finished
        guard swipeHasSomewhereToGo else { return }
        let direction = cancelled ? 0 : SpaceSwipe.landing(offset: swipeTarget, velocity: velocity, width: bounds.width,
                                                           moved: swipeTarget - swipeBase)
        let neighbor = direction < 0 ? swipeNeighbors.left : direction > 0 ? swipeNeighbors.right : nil
        if let neighbor {
            // The rest of the blend to the space it lands on, from as far as the fingers took it.
            if chromeBlend?.space != neighbor { blendChrome(toward: neighbor, share: max(0.001, min(abs(swipeOffset) / max(bounds.width, 1), 1))) }
            // The switch slides the new list in from where the neighbor is now (transitionList).
            landingVelocity = velocity
            let side: CGFloat = direction < 0 ? -1 : 1, from = swipeOffset
            startLanding(direction: CGFloat(direction))
            // The rest of the blend rides the same slide, so it's done the moment the lists settle.
            let settle = Tokens.Motion.settling(Tokens.Motion.swipeSettle, offset: side * bounds.width + from, velocity: velocity)
            let timing: SwipeSettle = (landingStart?.began ?? CACurrentMediaTime(), settle.duration, settle.progress)
            landingSettle = timing
            defer { landingSettle = nil }
            // Send the wash with the lists, before sampling the controls' ink can cost the first frames.
            onSwipeSettle?(neighbor, timing)
            if landingStart != nil { CATransaction.flush() }
            finishChromeBlend(to: 1, began: timing.began, settle) { [weak self] in self?.endChromeBlend() }
            // Already tapped as the fingers crossed to this side; a flick that never crossed taps here.
            let tapped = swipeCrossing.side == direction
            if onSwipeSpace?(direction) == true { if !tapped { Haptics.snap() }; return }
            landingVelocity = nil
            landingStart = nil
            landingPane = nil
        }
        // Called off: back the same way to how they were.
        let settle = Tokens.Motion.settling(Tokens.Motion.swipeSettle, offset: swipeOffset, velocity: velocity)
        let began = CACurrentMediaTime()
        onSwipeSettle?(nil, (began, settle.duration, settle.progress))
        settleHome(velocity: velocity)
        finishChromeBlend(to: 0, began: began, settle) { [weak self] in self?.endChromeBlend() }
    }

    /// While the fingers' landing is handed to the window: when the lists set off and their settle, for the window's look.
    private(set) var landingSettle: SwipeSettle?

    /// When the fingers lift to land, the lists set off at once, before the switch's work: the slides `transitionList`
    /// makes once the space has changed are the same ones, from the same moment, so they carry straight on (#649).
    private var landingStart: (began: CFTimeInterval, offset: CGFloat)?

    private func startLanding(direction: CGFloat) {
        guard !Tokens.Motion.reduceMotion, !list.isDragging, handOff == nil else { return }
        let side: CGFloat = direction < 0 ? -1 : 1
        let incoming = pane(side)
        guard !incoming.scroll.isHidden else { return }
        let began = CACurrentMediaTime(), from = swipeOffset
        landingStart = (began, from)
        landingPane = incoming
        incoming.scroll.layer?.removeAnimation(forKey: "slide")
        scrollView.layer?.removeAnimation(forKey: "slide")
        Tokens.Motion.withoutAnimation { incoming.scroll.frame = scrollView.frame }
        Tokens.Motion.slide(incoming.scroll, fromOffsetX: side * bounds.width + from, curve: Tokens.Motion.swipeSettle,
                            fromKeyboard: true, velocity: landingVelocity ?? 0, began: began)
        Self.slideOut(scrollView, from: from, to: -side * bounds.width, like: incoming.scroll)
        followLists()
    }

    private func settleHome(velocity: CGFloat) {
        let offset = swipeOffset
        swipeOffset = 0
        swipeTarget = 0
        clearSwipeDots()
        // Called off: the key comes back as it was.
        if !foldedSpaceGhost.isHidden {
            let ghost = foldedSpaceGhost
            Tokens.Motion.animate(Tokens.Motion.swipeSettle, evenFromKeyboard: true, {
                self.foldedSpaceButton.animator().alphaValue = 1
                ghost.animator().alphaValue = 0
            }, completion: {
                if ghost.alphaValue == 0 { ghost.isHidden = true }
            })
        }
        onSwipeLook?(nil, 0, 0)
        let out = [panes.left, panes.right].filter { !$0.scroll.isHidden }
        guard offset != 0 else { out.forEach(hidePane); return }
        for view in [scrollView] + out.map(\.scroll) { view.layer?.removeAnimation(forKey: "slide") }
        Tokens.Motion.withoutAnimation {
            scrollView.frame.origin.x = Tokens.Sidebar.edge
            placePanes()
        }
        let curve = Tokens.Motion.swipeSettle
        // Let Core Animation set the start on commit. Until then a second swipe needs
        // the starting offset, since the presentation layer still shows the old list.
        defer { CATransaction.flush() }
        Tokens.Motion.slide(scrollView, fromOffsetX: offset, curve: curve, velocity: velocity)
        guard let pane = out.first else { followLists(); return }
        let duration = Tokens.Motion.slide(pane.scroll, fromOffsetX: offset, curve: curve, velocity: velocity)
        followLists()
        // Hidden once home, unless a new swipe has it out again; it stays filled, and is brought up to date when it
        // next shows.
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak pane] in
            guard let self, let pane, self.swipeState != .tracking, self.handOff?.pane !== pane else { return }
            self.hidePane(pane)
        }
    }

    /// The space this sidebar shows; set by the window. Leaving one remembers how far down its list was scrolled.
    var currentSpaceID: UUID? {
        didSet {
            // The sidebar's own field and buttons show the new space's page from the switch on, before the window
            // tells them: they slide in with its list, and must never show the page of the space that's leaving.
            if oldValue != currentSpaceID, let id = currentSpaceID, let pick = selectedTab {
                // In the new space's light or dark from now too: the window takes it a moment later in the same
                // switch, and the field must not show the new page in the old space's look meanwhile (#649).
                // A private window is dark whatever its space is.
                if !isPrivate, let look = Library.shared.space(id)?.windowAppearance, look.isDark != effectiveAppearance.isDark {
                    address.appearance = look
                    DispatchQueue.main.async { [weak self] in self?.address.appearance = nil }
                }
                // With the buttons that page has, in place at once: they'd pop in as the switch lands (#649).
                address.atOnce {
                    show(pick(id))
                    dressAddress?(address, id)
                    address.followTheme()
                }
            }
            guard let old = oldValue, old != currentSpaceID else { return }
            // Mid-switch the space on screen is the one in the pane coming in.
            if let pending = handOff, pending.pane.space == old {
                listScroll[old] = pending.pane.scroll.contentView.bounds.origin.y
            } else {
                listScroll[old] = scrollView.contentView.bounds.origin.y
            }
        }
    }
    /// How far down each space's list was, so coming back to a space finds it where you left it.
    private var listScroll: [UUID: CGFloat] = [:]

    /// The list where it was when you last left this space, or at the top for one you haven't scrolled.
    #if DEBUG
    /// listscroll <y>: the list scrolled to y, or with no number, how far it's scrolled (in debug.log).
    func debugListScroll(_ y: CGFloat?) {
        if let y { scrollView.contentView.scroll(to: NSPoint(x: 0, y: y)); scrollView.reflectScrolledClipView(scrollView.contentView) }
        debugLog("listscroll \(scrollView.contentView.bounds.origin.y) of \(list.frame.height)")
    }
    #endif

    private func restoreListScroll() {
        list.layoutSubtreeIfNeeded()
        let saved = currentSpaceID.flatMap { listScroll[$0] } ?? 0
        let maxY = max(0, list.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(saved, maxY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

}

/// The rules of a swipe between spaces, apart from the views so they can be checked on their own. Offsets and
/// velocities are in points, positive when the list moves right (which brings in the space on the left).
enum SpaceSwipe {
    /// How far the fingers move before a gesture counts as sideways or up and down, for the rest of it.
    nonisolated static let axisLock: CGFloat = 4
    /// Letting go past this share of the width lands on the next space: a third of the way is enough to mean it.
    static let landingShare: CGFloat = 0.35
    /// A flick at least this fast (points per second) lands, however short: an easy flick, not a hard one.
    nonisolated static let flickSpeed: CGFloat = 300
    /// How much recent movement counts toward the speed at letting go.
    nonisolated static let velocityWindow: TimeInterval = 0.08
    /// A mouse wheel going quiet this long ends one turn of it; the next turn can move another space.
    static let wheelTurnGap: TimeInterval = 0.25
    /// Past the first or last space the list gives less the further it's pulled, up to this share of the width.
    static let edgeGive: CGFloat = 0.5
    private static let edgeStiffness: CGFloat = 0.55

    /// Where the fingers' travel puts the list: one to one toward a neighbor (at most a full width), held back
    /// like a rubber band where there's none.
    static func offset(forTravel travel: CGFloat, width: CGFloat, hasLeft: Bool, hasRight: Bool) -> CGFloat {
        guard width > 0 else { return 0 }
        if travel > 0 ? hasLeft : hasRight { return max(-width, min(width, travel)) }
        let limit = width * edgeGive
        let pulled = (1 - 1 / (abs(travel) * edgeStiffness / limit + 1)) * limit
        return travel < 0 ? -pulled : pulled
    }

    /// The travel that puts the list at `offset`: the reverse of `offset(forTravel:)`, to pick a moving list up.
    static func travel(toOffset offset: CGFloat, width: CGFloat, hasLeft: Bool, hasRight: Bool) -> CGFloat {
        guard width > 0 else { return 0 }
        if offset > 0 ? hasLeft : hasRight { return offset }
        let limit = width * edgeGive
        let share = min(abs(offset) / limit, 0.95)
        let travel = (1 / (1 - share) - 1) * limit / edgeStiffness
        return offset < 0 ? -travel : travel
    }

    /// Which way letting go goes: -1 to the space on the left, 1 to the right, 0 back home. A flick decides on its
    /// own, by the way these fingers moved it (`moved`, from where they picked it up): on that way lands, back toward
    /// where it was doesn't. So a flick that picks up a swipe still landing goes on a space more, however far the last
    /// had to go (#663). Otherwise it's how far it went.
    static func landing(offset: CGFloat, velocity: CGFloat, width: CGFloat, moved: CGFloat? = nil) -> Int {
        let moved = moved ?? offset
        if abs(velocity) >= flickSpeed, moved != 0 {
            guard (velocity > 0) == (moved > 0) else { return offset != 0 && (velocity > 0) == (offset > 0) ? (offset > 0 ? -1 : 1) : 0 }
            return velocity > 0 ? -1 : 1
        }
        guard offset != 0 else { return 0 }
        return abs(offset) >= width * landingShare ? (offset > 0 ? -1 : 1) : 0
    }

    /// How far back under the landing point the fingers go before passing it again taps again.
    static let crossingGive: CGFloat = 0.05

    /// Follows the list's offset through a swipe and says when it passes the landing point toward a space it can
    /// switch to, or comes clearly back under it. None past the first or last space.
    struct Crossing {
        /// The way letting go would switch now by position: -1 left, 1 right, 0 none.
        private(set) var side = 0

        /// Picks up at `offset` without a tap.
        mutating func reset(offset: CGFloat, width: CGFloat, hasLeft: Bool, hasRight: Bool) {
            side = 0
            _ = update(offset: offset, width: width, hasLeft: hasLeft, hasRight: hasRight)
        }

        /// True when this move crosses the landing point either way.
        mutating func update(offset: CGFloat, width: CGFloat, hasLeft: Bool, hasRight: Bool) -> Bool {
            guard width > 0 else { return false }
            let way = offset > 0 ? -1 : offset < 0 ? 1 : 0
            let open = way < 0 ? hasLeft : way > 0 ? hasRight : false
            let share = abs(offset) / width
            let next: Int
            if open, share >= landingShare {
                next = way
            } else if side != 0, side == way, share > landingShare - crossingGive {
                next = side
            } else {
                next = 0
            }
            defer { side = next }
            return next != side
        }
    }

    /// The fingers' speed at `now`, in points per second, from the movement in the last moment.
    static func velocity(_ samples: [(time: TimeInterval, dx: CGFloat)], at now: TimeInterval) -> CGFloat {
        let recent = samples.filter { now - $0.time <= velocityWindow }
        guard let first = recent.first, recent.count > 1, now > first.time else { return 0 }
        // The first sample's movement happened before its time, so it's the start of the span, not part of it.
        return recent.dropFirst().reduce(0) { $0 + $1.dx } / CGFloat(now - first.time)
    }
}

/// The count on an extension's button, the same in the address and in Site Controls: a small dark pill with white
/// figures in the button's bottom-right corner, over the icon's corner and inside the button, as Chrome and Safari
/// draw it. "!" when the extension needs you is a small dot in the top-right corner instead.
final class BadgeView: NSView {
    private(set) var text: String
    private var attention: Bool
    /// From the button's bottom and right edges to the pill (top and right to the dot).
    var inset: CGFloat = BadgeView.buttonInset { didSet { needsLayout = true } }

    /// The pill: 12pt tall, 9pt semibold figures, 3pt either side, never narrower than it's tall.
    static let height: CGFloat = 12
    static let padding: CGFloat = 3
    static let dot: CGFloat = 7
    /// In an address button: a point in from its edges, inside its rounded corner.
    static let buttonInset: CGFloat = 1
    /// At most this many characters, as Chrome shows.
    static let maxLength = 4
    static var font: NSFont { .systemFont(ofSize: Tokens.TypeSize.badge, weight: .semibold) }

    /// The pill's size for `text`, no wider than `limit`.
    static func size(for text: String, limit: CGFloat = .greatestFiniteMagnitude) -> NSSize {
        let ink = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        return NSSize(width: min(limit, max(height, ink + padding * 2)), height: height)
    }

    /// Where the pill for `text` sits in a button of `bounds` (top-left origin): its bottom-right corner, `inset` in.
    static func frame(for text: String, in bounds: NSRect, inset: CGFloat) -> NSRect {
        let size = size(for: text, limit: bounds.width - inset * 2)
        return NSRect(x: bounds.maxX - inset - size.width, y: bounds.maxY - inset - size.height, width: size.width, height: size.height)
    }

    /// Where the attention dot sits: the top-right corner, `inset` in.
    static func dotFrame(in bounds: NSRect, inset: CGFloat) -> NSRect {
        NSRect(x: bounds.maxX - inset - dot, y: bounds.minY + inset, width: dot, height: dot)
    }

    init(text: String, attention: Bool) {
        self.text = String(text.prefix(Self.maxLength))
        self.attention = attention
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// What it says now, in place.
    func update(text: String, attention: Bool) {
        self.text = String(text.prefix(Self.maxLength))
        self.attention = attention
        needsLayout = true
        needsDisplay = true
    }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        needsLayout = true
    }

    /// Places itself in its button, so whoever holds it never has to.
    override func layout() {
        super.layout()
        guard let superview else { return }
        // In the button's own top-left terms, whichever way it counts.
        var rect = attention ? Self.dotFrame(in: superview.bounds, inset: inset) : Self.frame(for: text, in: superview.bounds, inset: inset)
        if !superview.isFlipped { rect.origin.y = superview.bounds.height - rect.maxY }
        if frame != rect { frame = rect; needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds
        (attention ? NSColor.systemOrange : Tokens.Color.badge).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        guard !attention, !text.isEmpty else { return }
        let font = Self.font
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
        let width = string.size().width
        // The figures' cap height centered in the pill, not the line box, so they sit in its optical middle.
        let baseline = ((rect.height + font.capHeight) / 2).rounded()
        string.draw(at: NSPoint(x: (rect.width - width) / 2, y: baseline - font.ascender))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// The download button's picture, drawn to match the sidebar's 13pt symbols in size and weight: a circle, and an
/// arrow or (for a moment, when downloads finish) a check in it.
enum DownloadGlyph {
    enum Mark { case arrow, check }
    /// Drawn to the size of the bottom bar's other symbols (`Sidebar.glyph`): the circle's diameter through the middle
    /// of its line, and the line, as SF's arrow.down.circle has them.
    static let circle: CGFloat = (Tokens.Sidebar.glyph * 1.046 * 10).rounded() / 10
    static let line: CGFloat = LineGlyph.stroke
    /// The progress ring's weight, its track's too: about Safari's download progress at this size, heavy enough to
    /// read at a glance on any space.
    static let ring: CGFloat = 2
    /// The mark's image: whole points and even, so the button centers it exactly where the circle is (`circle` is
    /// drawn by the sidebar, centered on the button).
    static let side: CGFloat = 16
    /// The arrow and the check were drawn for a 13.6pt circle; they grow with it.
    private static let k = circle / 13.6

    /// The arrow or the check alone; the circle around it is a layer of its own, which the progress ring lies on.
    static func image(_ mark: Mark) -> NSImage {
        let line = Self.line, k = Self.k
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            NSColor.black.setStroke()
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let path = NSBezierPath()
            path.lineWidth = line
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: c.x + x * k, y: c.y + y * k) }
            switch mark {
            case .arrow:
                path.move(to: p(0, -3.6))
                path.line(to: p(0, 3.4))
                path.move(to: p(-2.9, 0.6))
                path.line(to: p(0, 3.5))
                path.line(to: p(2.9, 0.6))
            case .check:
                path.move(to: p(-3.1, 0.2))
                path.line(to: p(-0.9, 2.5))
                path.line(to: p(3.3, -2.4))
            }
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// A space's list, beside the sidebar's own: where a swipe shows the space it's pulling in, and where a switch slides
/// the next space in from.
@MainActor
private final class SpacePane {
    let list = SidebarListView()
    /// `SidebarListView.changes` when the list was last filled.
    var loadedAt = -1
    /// What it was last drawn ahead as: its space, fill, frame and light or dark.
    var drawnAhead: String?
    let scroll = NSScrollView()
    let fade = CAGradientLayer()

    /// Set up alike, so the sidebar's own list and a pane's can trade places.
    init() {
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.useSlimScroller()
        scroll.verticalScrollElasticity = .allowed
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentView.postsBoundsChangedNotifications = true
        scroll.documentView = list
        // Like Arc, the sidebar scrolls without showing a scroll bar.
        scroll.hasVerticalScroller = false
        list.fillsAhead = true
        scroll.isHidden = true
        scroll.wantsLayer = true
        scroll.layer?.mask = fade
    }

    /// The space it shows, once loaded.
    var space: UUID? { list.spaceOverride }
}

/// The space dots' row: it clips them, and scrolls sideways (a trackpad swipe or the wheel) when there are more than
/// fit, its ends fading so you can tell there's more.
private final class DotStrip: NSView {
    /// The smallest a dot's target gets before the row scrolls instead.
    static let smallest = Tokens.Space.x4
    private let content = NSView()
    private let fade = CAGradientLayer()
    var contentWidth: CGFloat = 0 { didSet { scroll(to: offset, animated: false) } }
    private var offset: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        super.addSubview(content)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
    override func addSubview(_ view: NSView) { content.addSubview(view) }

    override func layout() {
        super.layout()
        scroll(to: offset, animated: false)
    }

    /// Brings a dot (in the row's own terms) into view, as little as it takes.
    func reveal(_ rect: NSRect) {
        var target = offset
        if rect.minX < target { target = rect.minX - Self.smallest / 2 }
        if rect.maxX > target + bounds.width { target = rect.maxX - bounds.width + Self.smallest / 2 }
        scroll(to: target, animated: window != nil)
    }

    override func scrollWheel(with event: NSEvent) {
        guard contentWidth > bounds.width else { super.scrollWheel(with: event); return }
        // Sideways or up and down, both move along the row.
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        scroll(to: offset - delta * (event.hasPreciseScrollingDeltas ? 1 : Tokens.Space.x4), animated: false)
    }

    /// More dots than fit: the row scrolls.
    var scrolls: Bool { contentWidth > bounds.width }

    /// A dot held near either end (`x` in the row's own terms) scrolls the row on toward it, a step a frame, faster
    /// the closer it is. Returns whether it moved.
    func carry(at x: CGFloat) -> Bool {
        guard scrolls else { return false }
        let edge = Tokens.Space.x6
        let depth = x < edge ? x - edge : x > bounds.width - edge ? x - (bounds.width - edge) : 0
        guard depth != 0 else { return false }
        let before = offset
        let step = min(abs(depth), edge) / edge * 4 + 1
        scroll(to: offset + (depth < 0 ? -step : step), animated: false)
        return offset != before
    }

    private func scroll(to target: CGFloat, animated: Bool) {
        offset = min(max(0, target), max(0, contentWidth - bounds.width))
        let frame = NSRect(x: -offset, y: 0, width: max(contentWidth, bounds.width), height: bounds.height)
        if animated, !Tokens.Motion.reduceMotion {
            Tokens.Motion.animate(Tokens.Motion.snappy) { self.content.animator().frame = frame }
        } else {
            content.frame = frame
        }
        // A soft edge only where more dots wait past it.
        guard contentWidth > bounds.width, bounds.width > 0 else { layer?.mask = nil; return }
        let edge = min(Self.smallest / bounds.width, 0.3)
        let start = offset > 0.5 ? 0.0 : 1.0, end = offset < contentWidth - bounds.width - 0.5 ? 0.0 : 1.0
        let opaque = NSColor.black.cgColor
        fade.colors = [NSColor.black.withAlphaComponent(start).cgColor, opaque, opaque, NSColor.black.withAlphaComponent(end).cgColor]
        fade.locations = [0, NSNumber(value: edge), NSNumber(value: 1 - edge), 1]
        Tokens.Motion.withoutAnimation { fade.frame = bounds }
        layer?.mask = fade
    }
}

/// Where a space's dot carried along the row lands.
enum SpaceReorder {
    /// The gap a pointer at `x` is over, among dots whose middles are `middles`, left to right: 0 before the first,
    /// `middles.count` after the last. The carried dot's own middle counts, as it still holds its place.
    static func slot(at x: CGFloat, middles: [CGFloat]) -> Int { middles.filter { $0 < x }.count }

    /// The index the space carried from `from` ends up at when dropped in `slot`; nil where it wouldn't move (the
    /// gaps either side of it).
    static func destination(slot: Int, from: Int) -> Int? {
        let to = slot > from ? slot - 1 : slot
        return to == from ? nil : to
    }

    /// What `item` goes before in the whole `order` when it lands at `index` among `listed`, the others its list shows;
    /// nil: the end. Last of them, it goes right after the one before it, so what isn't listed keeps its place.
    static func next(_ item: UUID, at index: Int, among listed: [UUID], in order: [UUID]) -> UUID? {
        if index < listed.count { return listed[index] }
        guard let last = listed.last, let place = order.firstIndex(of: last) else { return nil }
        return order.dropFirst(place + 1).first { $0 != item }
    }
}

extension SidebarView: HoverTrackingWhileInactive {}

/// Clips what slides in it to its bounds, the sidebar's, with a plain rectangle; clicks on its own empty space, and on
/// `inert`, go through to what's under it.
private final class SlideClip: NSView {
    weak var inert: NSView?
    nonisolated override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === self { return nil }
        if let inert, let hit, hit === inert || hit.isDescendant(of: inert) { return nil }
        return hit
    }
}

/// A button of the folded column's foot as a row while the column is widened (#1010): the button stays where it stands,
/// its name beside it, and the whole row presses it.
final class FoldedControlRow: InteractiveView {
    let title = Label(font: Tokens.Font.sidebarRow())
    private(set) weak var button: InteractiveView?
    /// A command's name, in the quiet ink the New Tab row has; a place's is in a row's own.
    let isQuiet: Bool
    /// The column, and so the button, is at the row's trailing end.
    var iconTrailing = false { didSet { if iconTrailing != oldValue { needsLayout = true } } }

    init(button: InteractiveView, quiet: Bool) {
        self.button = button
        isQuiet = quiet
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Sidebar.rowRadius
        layer?.cornerCurve = .continuous
        title.fadesTail = true
        addSubview(title)
        // The button is the element; this is only more of it to press.
        setAccessibilityElement(false)
        onClick = { [weak button] event in button?.onClick?(event) }
        onRightClick = { [weak button] event in button?.onRightClick?(event) }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Whether a press at `point` (window terms) is on `anchor` or on its row: the release closes the panel it opened,
    /// so the press leaves it be.
    static func presses(_ anchor: NSView?, at point: NSPoint) -> Bool {
        guard let anchor else { return false }
        if anchor.bounds.contains(anchor.convert(point, from: nil)) { return true }
        guard let content = anchor.window?.contentView else { return false }
        var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        while let current = view {
            if let row = current as? FoldedControlRow { return row.button === anchor }
            view = current.superview
        }
        return false
    }

    nonisolated override var isFlipped: Bool { true }

    override func stateDidChange(animated: Bool) {
        super.stateDidChange(animated: animated)
        let fill: NSColor? = isPressed ? Tokens.Chrome.pressed : isHovered ? Tokens.Chrome.hover : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false)
        let theme = Brand.Theme.for(self)
        if isQuiet {
            // As New Tab: quieter than the pages, coming up under the pointer.
            title.textColor = isHovered || isPressed ? theme.rowInk : theme.quietInk
        } else {
            title.textColor = theme.rowInk
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stateDidChange(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        stateDidChange(animated: false)
    }

    override func layout() {
        super.layout()
        // The name starts where a tab's does beside its icon.
        let start = Tokens.Sidebar.iconColumn + Tokens.Sidebar.favicon + TabRowView.titleOffset - Tokens.Sidebar.edge
        let width = min(max(0, bounds.width - start - Tokens.Sidebar.rowInset), ceil(title.fittingSize.width))
        title.isHidden = title.stringValue.isEmpty
        title.frame = NSRect(x: iconTrailing ? bounds.width - start - width : start, y: title.centeredY(in: bounds.height), width: width, height: title.lineHeight)
        title.fadeTail()
    }
}
