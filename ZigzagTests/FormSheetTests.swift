import AppKit
import Testing
@testable import Zigzag

/// What keys do while a form is up: typing reaches its fields, Return confirms only what may be confirmed and is
/// never how something gets deleted, and shortcuts don't reach the window behind it.
@MainActor
struct FormSheetTests {
    private func action(_ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String? = nil,
                        destructive: Bool = false, canConfirm: Bool = true, composing: Bool = false) -> FormSheet.KeyAction {
        FormSheet.keyAction(keyCode: keyCode, modifiers: modifiers, characters: characters, destructive: destructive, canConfirm: canConfirm, composing: composing)
    }

    /// In a window the form keeps its width and wide margins; in a host narrower than that, like the screen edge's
    /// sidebar, it takes the room inside a card's margin.
    @Test func aNarrowHostGivesTheFormItsRoom() {
        #expect(FormSheet.width(in: 1200) == Tokens.Dialog.width)
        #expect(FormSheet.width(in: Tokens.Dialog.width + Tokens.Space.x6 * 2) == Tokens.Dialog.width)
        #expect(FormSheet.width(in: 234) == 234 - Tokens.Space.x2 * 2)
    }

    @Test func returnConfirmsAFormThatCanBeConfirmed() {
        #expect(action(36) == .confirm)
        #expect(action(76) == .confirm)
        #expect(action(36, canConfirm: false) == .swallow)
    }

    @Test func returnNeverDeletes() {
        #expect(action(36, destructive: true) == .swallow)
        #expect(action(76, destructive: true, canConfirm: true) == .swallow)
    }

    @Test func escapeCancels() {
        #expect(action(53) == .cancel)
        #expect(action(53, destructive: true, canConfirm: false) == .cancel)
    }

    @Test func typingAndEditingReachTheField() {
        #expect(action(0, [], "a") == .pass)
        #expect(action(51) == .pass)
        // Tab stays in the form, as in a confirmation: on to its next stop, or with Shift back to the one before.
        #expect(action(48) == .moveFocus(backward: false))
        #expect(action(48, .shift) == .moveFocus(backward: true))
        #expect(action(48, .command) == .swallow)
        for key in ["a", "c", "v", "x", "z"] { #expect(action(0, .command, key) == .pass) }
    }

    @Test func tabReachesAFieldNestedBesideItsButton() {
        // App and Script rows wrap the field in a stack with a Choose… button; Tab must still find it.
        let field = FilledField(placeholder: "App")
        let stack = NSStackView(views: [field, PillButton(title: "Choose…")])
        let row = FormSheet.Row(label: "App", view: stack)
        let candidates = FormSheet.focusCandidates(rows: [row])
        #expect(candidates.contains { $0 === field.field })
        // One field, one stop: the row isn't counted too.
        #expect(candidates.filter { $0 === stack }.isEmpty)

    }

    /// Tab goes on from a field that isn't alone in its row while it's typed in: from a page size's width to its height.
    @Test func tabLeavesANestedFieldBeingTypedIn() throws {
        let width = FilledField(placeholder: "Width"), height = FilledField(placeholder: "Height"), name = FilledField(placeholder: "Name")
        let (window, sheet) = try shown([FormSheet.Row(label: "Size", view: NSStackView(views: [width, height])), FormSheet.Row(label: "Name", view: name)], height: 400)
        defer { sheet.close(); window.close() }
        let tab = try NSEvent.key(48, typed: "\t", in: window)
        #expect(window.makeFirstResponder(width.field))
        for next in [height, name] {
            #expect(sheet.handle(tab, in: window) == nil)
            #expect((window.firstResponder as? NSTextView)?.delegate === next.field)
        }
    }

    /// Tab follows the buttons as they're seen: left to right in a row, the main one first once they stack.
    @Test func tabFollowsTheButtonsOnScreen() {
        let cancel = PillButton(title: "Cancel", style: .plain)
        let confirm = PillButton(title: "Remove from This Mac and Every Other Mac", style: .prominent)
        let buttons = DialogButtons()
        buttons.trailing = [cancel, confirm]
        buttons.stacksWhenNarrow = true
        buttons.frame = NSRect(x: 0, y: 0, width: buttons.wantedWidth + 10, height: buttons.height(for: buttons.wantedWidth + 10))
        #expect(buttons.onScreenOrder == [cancel, confirm])
        buttons.frame = NSRect(x: 0, y: 0, width: 160, height: buttons.height(for: 160))
        buttons.layoutSubtreeIfNeeded()
        #expect(buttons.onScreenOrder == [confirm, cancel])
        #expect(confirm.frame.minY < cancel.frame.minY)
    }

    @Test func otherShortcutsStopAtTheForm() {
        #expect(action(13, .command, "w") == .swallow)
        #expect(action(17, .command, "t") == .swallow)
        #expect(action(0, [.command, .option], "a") == .swallow)
        // Redo is an editing key too.
        #expect(action(6, [.command, .shift], "z") == .pass)
        #expect(action(12, .command, "q") == .pass)
    }

    @Test func aWordBeingComposedKeepsItsKeys() {
        #expect(action(36, composing: true) == .pass)
        #expect(action(53, composing: true) == .pass)
    }

    /// A form that can't be confirmed puts the reason in the button's tooltip and, on hover, has the owner mark the blocking fields. A live button says nothing.
    @Test func aFormThatCannotBeConfirmedSaysWhatHoldsItUp() throws {
        var confirmable = false
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 320), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView?.wantsLayer = true
        let host = try #require(window.contentView)
        let sheet = FormSheet.show(in: host, title: "Add", rows: [], confirmTitle: "Add",
                                   canConfirm: { confirmable }, completion: { _ in })
        sheet.heldUpNote = { confirmable ? nil : "Give it a name." }
        sheet.revalidate()

        var hovered: Bool?
        sheet.onConfirmHover = { hovered = $0 }
        let confirm = try #require(sheet.selfAndDescendants(of: PillButton.self).first { $0.title == "Add" })
        #expect(!confirm.isEnabled)
        #expect(confirm.toolTip == "Give it a name.")

        // Hovering the disabled button tells the owner to mark the blocking fields.
        confirm.isHovered = true
        #expect(hovered == true)
        confirm.isHovered = false
        #expect(hovered == false)

        // Nothing blocking: live and silent.
        confirmable = true
        sheet.revalidate()
        #expect(confirm.isEnabled)
        #expect(confirm.toolTip == nil)
    }

    /// A form opened in a window of its own, laid out.
    private func shown(_ rows: [FormSheet.Row], height: CGFloat) throws -> (NSWindow, FormSheet) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let sheet = FormSheet.show(in: try #require(window.contentView), title: "Title", rows: rows, confirmTitle: "OK") { _ in }
        sheet.layoutSubtreeIfNeeded()
        return (window, sheet)
    }

    /// Without Latin letters on the keyboard (Russian: ⌘V types ⌘М), the editing keys and ⌘Q still get to the field and
    /// the menu.
    @Test func editingKeysWorkOnALayoutWithoutLatinLetters() throws {
        let (window, sheet) = try shown([FormSheet.Row(label: nil, view: FilledField(placeholder: "Address"))], height: 400)
        defer { sheet.close(); window.close() }
        // Greek has ; and Hebrew / in Q's place.
        for (code, typed) in [(0, "ф"), (8, "с"), (9, "м"), (7, "ч"), (6, "я"), (12, "й"), (12, ";"), (12, "/")] as [(UInt16, String)] {
            let event = try NSEvent.key(code, .command, typed: typed, in: window)
            #expect(sheet.handle(event, in: window) === event, "⌘\(typed)")
        }
        // ⌘W and ⌘T still stop at the form.
        for (code, typed) in [(13, "ц"), (17, "е")] as [(UInt16, String)] {
            let event = try NSEvent.key(code, .command, typed: typed, in: window)
            #expect(sheet.handle(event, in: window) == nil, "⌘\(typed)")
        }
        // A Latin layout goes by the letter typed: AZERTY has A in Q's place.
        let selectAll = try NSEvent.key(12, .command, typed: "a", in: window)
        #expect(Shortcuts.latinKey(of: selectAll) == "a")
    }

    /// ⌘ with the arrows or Delete works in a form's field as in any other, and goes no further.
    @Test func commandArrowsMoveTheCursorInAField() throws {
        let field = FilledField(placeholder: "Address")
        field.stringValue = "example.com/a page"
        let (window, sheet) = try shown([FormSheet.Row(label: nil, view: field)], height: 400)
        defer { sheet.close(); window.close() }
        let text = try #require(window.firstResponder as? NSTextView)
        let end = field.stringValue.count
        func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags, _ typed: Int) throws -> NSRange {
            let event = try NSEvent.key(code, modifiers.union([.function, .numericPad]), typed: String(UnicodeScalar(UInt16(typed))!), in: window)
            #expect(sheet.handle(event, in: window) == nil)
            return text.selectedRange()
        }
        text.setSelectedRange(NSRange(location: 4, length: 0))
        #expect(try press(124, .command, NSRightArrowFunctionKey) == NSRange(location: end, length: 0))
        #expect(try press(123, .command, NSLeftArrowFunctionKey) == NSRange(location: 0, length: 0))
        #expect(try press(125, .command, NSDownArrowFunctionKey) == NSRange(location: end, length: 0))
        #expect(try press(126, .command, NSUpArrowFunctionKey) == NSRange(location: 0, length: 0))
        text.setSelectedRange(NSRange(location: 4, length: 0))
        #expect(try press(123, [.command, .shift], NSLeftArrowFunctionKey) == NSRange(location: 0, length: 4))
        text.setSelectedRange(NSRange(location: 4, length: 0))
        let delete = try NSEvent.key(51, .command, typed: "\u{7F}", in: window)
        #expect(sheet.handle(delete, in: window) == nil)
        #expect(text.string == "ple.com/a page")
    }

    /// A form with a Choose… button beside its field, a switch and a Delete of its own, with Full Keyboard Access on.
    private func withButtons(destructive: Bool = false, _ body: (NSWindow, FormSheet, _ answers: () -> [Bool]) throws -> Void) throws {
        let access = InteractiveView.debugKeyboardAccess
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = access }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let choose = PillButton(title: "Choose…"), delete = PillButton(title: "Delete", style: .quiet)
        for button in [choose, delete] { button.onClick = { _ in } }
        delete.isDestructive = true
        var answers: [Bool] = []
        let sheet = FormSheet.show(in: try #require(window.contentView), title: "Edit",
                                   rows: [.init(label: "App", view: NSStackView(views: [FilledField(placeholder: "App"), choose])),
                                          .init(label: "On", view: Toggle(isOn: false))],
                                   confirmTitle: "Save", destructive: destructive) { answers.append($0) }
        sheet.leadingButtons = [delete]
        sheet.layoutSubtreeIfNeeded()
        try body(window, sheet) { answers }
        sheet.close()
    }

    private func button(_ title: String, in sheet: FormSheet) throws -> PillButton {
        try #require(sheet.selfAndDescendants(of: PillButton.self).first { $0.title == title })
    }

    /// With Full Keyboard Access, Return on a button Tab reached presses that one, as in a confirmation.
    @Test func returnPressesTheFocusedButton() throws {
        try withButtons { window, sheet, answers in
            let enter = try NSEvent.key(36, typed: "\r", in: window)
            for title in ["Choose…", "Cancel"] {
                #expect(window.makeFirstResponder(try button(title, in: sheet)))
                #expect(sheet.handle(enter, in: window) === enter, "\(title)")
            }
            // Handed on, it presses Cancel.
            window.firstResponder?.keyDown(with: enter)
            #expect(answers() == [false])
        }
    }

    /// With Full Keyboard Access, Tab reaches every button in the form, a Delete at the leading end too.
    @Test func tabReachesEveryButton() throws {
        try withButtons { window, sheet, _ in
            let tab = try NSEvent.key(48, typed: "\t", in: window)
            var reached: Set<String> = []
            for _ in 0..<6 {
                #expect(sheet.handle(tab, in: window) == nil)
                if let button = window.firstResponder as? PillButton { reached.insert(button.title) }
            }
            #expect(reached == ["Choose…", "Delete", "Cancel", "Save"])
        }
    }

    /// One that deletes takes Space or a click, never Return.
    @Test func returnNeverPressesAFocusedDelete() throws {
        try withButtons { window, sheet, answers in
            let enter = try NSEvent.key(36, typed: "\r", in: window), space = try NSEvent.key(49, typed: " ", in: window)
            #expect(window.makeFirstResponder(try button("Delete", in: sheet)))
            #expect(sheet.handle(enter, in: window) == nil)
            #expect(sheet.handle(space, in: window) === space)
            #expect(answers().isEmpty)
        }
        try withButtons(destructive: true) { window, sheet, answers in
            let enter = try NSEvent.key(36, typed: "\r", in: window)
            #expect(window.makeFirstResponder(try button("Save", in: sheet)))
            #expect(sheet.handle(enter, in: window) == nil)
            #expect(answers().isEmpty)
        }
    }

    /// On a switch, as in a field, Return still confirms the form.
    @Test func returnOnASwitchConfirms() throws {
        try withButtons { window, sheet, answers in
            let enter = try NSEvent.key(36, typed: "\r", in: window)
            #expect(window.makeFirstResponder(try #require(sheet.selfAndDescendants(of: Toggle.self).first)))
            #expect(sheet.handle(enter, in: window) == nil)
            #expect(answers() == [true])
        }
    }

    /// With Full Keyboard Access, Tab stops at a sliding switch in a form, ringed while it's there, and passes one
    /// that's off or hidden.
    @Test func tabReachesASlidingSwitch() throws {
        let access = InteractiveView.debugKeyboardAccess
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = access }
        let kinds = (0..<3).map { _ in SlidingSwitch([.text("Feed"), .text("GitHub")]) }, address = FilledField(placeholder: "Address")
        kinds[1].isEnabled = false
        let (window, sheet) = try shown([FormSheet.Row(label: nil, view: kinds[0]), FormSheet.Row(label: nil, view: address),
                                         FormSheet.Row(label: nil, view: kinds[1]), FormSheet.Row(label: nil, view: kinds[2], isHidden: true)], height: 400)
        defer { sheet.close(); window.close() }
        let tab = try NSEvent.key(48, typed: "\t", in: window), back = try NSEvent.key(48, .shift, typed: "\u{19}", in: window)
        #expect(sheet.handle(back, in: window) == nil)
        #expect(window.firstResponder === kinds[0])
        #expect(try showsWholeRing(kinds[0], in: sheet))
        #expect(sheet.handle(tab, in: window) == nil)
        #expect((window.firstResponder as? NSTextView)?.delegate === address.field)
        #expect(ring(of: kinds[0]) == nil)
        #expect(sheet.handle(tab, in: window) == nil)
        #expect(window.firstResponder is PillButton)
    }

    /// Reached at either end of a form that scrolls, a switch shows with its whole ring, and there's no line at that end.
    @Test func aFormScrollsToASwitchsWholeRing() throws {
        let access = InteractiveView.debugKeyboardAccess
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = access }
        let first = SlidingSwitch([.text("Feed"), .text("GitHub")]), last = SlidingSwitch([.text("Feed"), .text("GitHub")])
        let views: [NSView] = [first] + (0..<18).map { FilledField(placeholder: "\($0)") } + [last]
        let (window, sheet) = try shown(views.map { FormSheet.Row(label: nil, view: $0) }, height: 400)
        defer { sheet.close(); window.close() }
        #expect(window.makeFirstResponder(last))
        #expect(try showsWholeRing(last, in: sheet))
        #expect(sheet.debugEdges.top && !sheet.debugEdges.bottom)
        #expect(window.makeFirstResponder(first))
        #expect(try showsWholeRing(first, in: sheet))
        #expect(!sheet.debugEdges.top && sheet.debugEdges.bottom)
    }

    private func ring(of kind: SlidingSwitch) -> CAShapeLayer? {
        kind.layer?.sublayers?.lazy.compactMap { $0 as? CAShapeLayer }.first
    }

    /// Whether `kind` is ringed and the view its rows scroll in cuts none of the ring off.
    private func showsWholeRing(_ kind: SlidingSwitch, in sheet: FormSheet) throws -> Bool {
        let clip = try #require(sheet.selfAndDescendants(of: OverlayScrollView.self).first).contentView
        guard let ring = ring(of: kind), let path = ring.path else { return false }
        let drawn = path.boundingBox.insetBy(dx: -ring.lineWidth / 2, dy: -ring.lineWidth / 2)
        return clip.bounds.insetBy(dx: -0.01, dy: -0.01).contains(kind.convert(drawn, to: clip))
    }

    /// Rows taller than the window scroll under a line over the buttons, and one under the heading once scrolled; a
    /// form that fits has neither.
    @Test func aTallFormShowsThereIsMoreToScroll() throws {
        let rows = (0..<20).map { FormSheet.Row(label: nil, view: FilledField(placeholder: "\($0)")) }
        let (small, short) = try shown(Array(rows.prefix(2)), height: 400)
        defer { short.close(); small.close() }
        #expect(!short.debugEdges.top && !short.debugEdges.bottom)

        let (window, sheet) = try shown(Array(rows.dropFirst(2)), height: 400)
        defer { sheet.close(); window.close() }
        #expect(!sheet.debugEdges.top && sheet.debugEdges.bottom)
        let scroll = try #require(sheet.selfAndDescendants(of: OverlayScrollView.self).first)
        let end = try #require(scroll.documentView).frame.height - scroll.contentView.bounds.height
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 20))
        #expect(sheet.debugEdges.top && sheet.debugEdges.bottom)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: end))
        #expect(sheet.debugEdges.top && !sheet.debugEdges.bottom)
    }

    /// A menu ends where the fields do, however short its choices; a switch keeps its own size.
    @Test func aMenuIsAsWideAsTheFields() throws {
        let field = FilledField(placeholder: "Name"), menu = DropdownButton(), toggle = Toggle(isOn: false)
        menu.options = [DropdownButton.Option(title: "File")]
        let (window, sheet) = try shown([FormSheet.Row(label: "Name", view: field), FormSheet.Row(label: "Hand off", view: menu),
                                         FormSheet.Row(label: "Match case", view: toggle)], height: 400)
        defer { sheet.close(); window.close() }
        #expect(menu.frame.minX == field.frame.minX && menu.frame.maxX == field.frame.maxX, "\(menu.frame) \(field.frame)")
        #expect(toggle.frame.size == Tokens.Metric.toggleSize)
    }

    /// A field on the window's frame takes the sidebar address's fill, and the accent ring while typing, as every field.
    @Test func aFieldOnTheFrameKeepsTheSharedRing() throws {
        let field = FilledField.search("Search tabs")
        field.isOnFrame = true
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView?.addSubview(field)
        field.frame = NSRect(x: 20, y: 20, width: 300, height: Tokens.Metric.controlHeight)
        let fill = try #require(field.layer?.backgroundColor)
        field.effectiveAppearance.performAsCurrentDrawingAppearance {
            #expect(fill == Tokens.Chrome.field.cgColor)
        }
        #expect((field.layer?.borderColor?.alpha ?? 0) == 0)
        #expect(window.makeFirstResponder(field.field))
        #expect((field.layer?.borderColor?.alpha ?? 0) > 0)
        #expect(field.layer?.borderWidth == 1.5)
    }
}

extension NSEvent {
    /// A key pressed in `window`: `code` is its place on the keyboard, `typed` what the layout puts there.
    static func key(_ code: UInt16, _ modifiers: ModifierFlags = [], typed: String = "", in window: NSWindow) throws -> NSEvent {
        try #require(keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                              context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
    }
}

extension NSView {
    /// Finds controls in a sheet so tests can exercise them through their normal actions.
    func selfAndDescendants<T: NSView>(of kind: T.Type) -> [T] {
        ((self as? T).map { [$0] } ?? []) + subviews.flatMap { $0.selfAndDescendants(of: kind) }
    }

    /// A search that finds nothing says so where the results start, or in the middle of a small area.
    @Test func noMatchSitsWhereTheResultsStart() {
        let tall = NSRect(x: 0, y: 40, width: 600, height: 800)
        #expect(Tokens.EmptyState.noMatchY(in: tall, lineHeight: 20) == 40 + Tokens.EmptyState.noMatchTop)
        let short = NSRect(x: 0, y: 0, width: 300, height: 120)
        #expect(Tokens.EmptyState.noMatchY(in: short, lineHeight: 20) == 50)
    }
}

/// The keys in a sliding switch that Tab reached.
@MainActor struct SlidingSwitchTests {
    /// What a switch passes on.
    private final class Page: NSView {
        var keys: [UInt16] = []
        override func keyDown(with event: NSEvent) { keys.append(event.keyCode) }
    }

    /// `body` with a switch on a page, and what choosing in it said.
    private func onPage(_ items: [SlidingSwitch.Item], _ body: (SlidingSwitch, Page, _ press: (UInt16, NSEvent.ModifierFlags) throws -> Void, _ heard: () -> [Int]) throws -> Void) throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let page = Page(frame: NSRect(x: 0, y: 0, width: 400, height: 100)), view = SlidingSwitch(items)
        window.contentView = page
        view.frame = NSRect(x: 20, y: 20, width: 300, height: Tokens.Metric.controlHeight)
        page.addSubview(view)
        var heard: [Int] = []
        view.onChange = { heard.append($0) }
        try body(view, page, { view.keyDown(with: try .key($0, $1, in: window)) }, { heard })
    }

    @Test func theArrowsChooseTheSegmentBesideIt() throws {
        try onPage([.text("System"), .text("Direct"), .text("Manual")]) { view, page, press, heard in
            for _ in 0..<3 { try press(124, []) }
            #expect(heard() == [1, 2])
            for _ in 0..<3 { try press(123, []) }
            #expect(heard() == [1, 2, 1, 0])
            // Up, Down, Space and a shortcut are the page's.
            for key in [126, 125, 49] as [UInt16] { try press(key, []) }
            try press(124, .command)
            #expect(page.keys == [126, 125, 49, 124])
            #expect(view.selectedIndex == 0)
            view.isEnabled = false
            try press(124, [])
            #expect(view.selectedIndex == 0)
        }
    }

    @Test func spaceTurnsAToggleOnAndOff() throws {
        try onPage([.text("Wrap")]) { view, page, press, heard in
            view.toggles = true
            for key in [49, 49, 124] as [UInt16] { try press(key, []) }
            #expect(heard() == [-1, 0])
            #expect(page.keys == [124])
        }
    }
}

/// A button that says what it just did.
@MainActor struct PillButtonTests {
    /// Cookies cleared twice in a row: the button says so for as long after the second, then has its own words and
    /// action back.
    @Test func aWordSaidTwiceStillGoesBack() async throws {
        let button = PillButton(title: "Clear Cookies")
        var clicks = 0
        button.onClick = { _ in clicks += 1 }
        button.flash("Cleared", for: 0.05)
        button.flash("Cleared", for: 60)
        try await Task.sleep(for: .milliseconds(200))
        #expect(button.title == "Cleared")
        _ = button.accessibilityPerformPress()
        #expect(clicks == 0)
        button.flash("Cleared", for: 0.05)
        for _ in 0..<200 where button.title == "Cleared" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(button.title == "Clear Cookies")
        _ = button.accessibilityPerformPress()
        #expect(clicks == 1)
    }
}

/// In English every form sheet keeps its labels beside their controls; only a longer language puts them over.
@MainActor @Suite(.serialized) struct FormSheetLabelTests {
    @Test(.enabled(if: PseudoLocale.language == nil && !PseudoLocale.forTheRun)) func englishLabelsStayBeside() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let url = URL(string: "https://example.com/")!
        let tab = Tab(url: url, title: "Example", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        defer { controller.window?.close() }
        let host = try #require(controller.window?.contentView)
        var stacked: [String] = []
        func check(_ name: String, _ open: () -> Void) {
            let before = Set(host.subviews.map(ObjectIdentifier.init))
            open()
            let opened = host.subviews.compactMap { $0 as? FormSheet }.filter { !before.contains(ObjectIdentifier($0)) }
            if opened.isEmpty { stacked.append("\(name): no sheet opened") }
            for sheet in opened {
                sheet.layoutSubtreeIfNeeded()
                if sheet.debugLabelsAbove { stacked.append(name) }
                sheet.close()
                sheet.removeFromSuperview()
            }
        }
        check("live folder") { LiveFolderSheet.show(in: controller) }
        for kind in DownloadRuleAction.Kind.allCases {
            check("download rule \(kind)") { DownloadRuleSheet.show(in: host, kind: kind) }
        }
        check("space rule") { _ = SiteRouteSheet.edit(SiteRoutes.Route(site: "example.com", spaceID: space), in: host, isNew: true) }
        check("kept cookies") { _ = KeptCookiesSheet.add(in: host, profile: Profiles.shared.default.id) }
        check("development site") { _ = DevelopmentSiteSheet.add(in: host) }
        check("local server") { _ = TrustedCertificateSheet.add(in: host) { _ in } }
        check("custom page size") { _ = PageSizeSheet.custom(in: host, current: nil) { _ in } }
        check("page size") { _ = PageSizeSheet.add(in: host) }
        check("new profile") { _ = ProfileSheets.new(in: host) }
        check("custom user agent") { _ = SiteUserAgents.showCustomSheet(for: url, in: host, tab: tab) }
        check("extension site") { _ = ExtensionSiteAccessRows.addSite(id: "x", name: "Example", installs: Profiles.shared.default.installs, in: host, added: { _ in }, list: .sites) }
        check("save place") { _ = SavePlaceSheet.show(page: .init(url: url, title: "Example"), spaceID: space, in: host) { _ in } }
        #expect(stacked.isEmpty, "\(stacked.joined(separator: "\n"))")
    }
}

/// Panels and sheets draw Zigzag's slim scroll bar, never the standard one (#1007).
@MainActor
struct SlimScrollerTests {
    private func scrolls(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrolls(in: $0) }
    }

    private func expectSlim(_ view: NSView, _ name: String) {
        let found = scrolls(in: view)
        #expect(!found.isEmpty, "\(name) has no scroll view")
        for scroll in found { #expect(scroll.verticalScroller is SlimScroller, "\(name)'s scroller is the standard one") }
    }

    @Test func multilineFieldAndAcknowledgements() {
        expectSlim(MultilineField(text: ""), "MultilineField")
        expectSlim(AcknowledgementsView(frame: NSRect(x: 0, y: 0, width: 400, height: 300)), "Acknowledgements")
    }

    @Test func formSheet() {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let sheet = FormSheet.show(in: host, title: "Title", rows: [], confirmTitle: "OK") { _ in }
        expectSlim(sheet, "FormSheet")
    }

    @Test func sitePanel() throws {
        let tab = Tab(url: try #require(URL(string: "https://example.com/")), title: "Example", spaceID: UUID())
        expectSlim(try #require(SitePanel.forTesting(tab: tab)), "SitePanel")
    }

    @Test func settings() {
        let settings = SettingsView(pane: .appearance)
        #expect(scrolls(in: settings).count == 2)
        expectSlim(settings, "Settings")
    }

    @Test func whatsNew() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        WhatsNewSheet.present(in: controller)
        let host = try #require(controller.window?.contentView)
        let sheet = try #require(host.subviews.first { $0 is WhatsNewSheet })
        expectSlim(sheet, "WhatsNew")
    }
}
