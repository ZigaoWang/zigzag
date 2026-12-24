import AppKit

/// Keyboard shortcuts you've changed in Settings. The menu bar is the one source of truth: changes are written onto
/// its items, so the menus, the Shortcuts pane and the keys themselves always agree.
enum Shortcuts {
    struct Combo: Codable, Equatable {
        /// The key, as a menu item's key equivalent; empty means no shortcut.
        var key: String
        var modifiers: UInt

        var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }
        static let none = Combo(key: "", modifiers: 0)
    }

    private static let storeKey = "ShortcutOverrides"
    /// Each item's shortcut as Zigzag ships it, read before any change is applied.
    private static var defaults: [String: Combo] = [:]
    static let changed = Signal<Void>()

    /// An item is known by what it does (its action and tag), since some titles change with state.
    static func id(_ item: NSMenuItem) -> String? {
        // Hidden aliases (⌘= beside ⌘+, ⌘← beside ⌘[) share their item's action and tag; they keep their own keys and
        // aren't listed, so changing or resetting the visible one never rewrites them.
        guard let action = item.action, !item.isAlternate,
              !(item.isHidden && item.allowsKeyEquivalentWhenHidden && !isListedWhenHidden(item)),
              item.identifier != MainMenu.pageSizeItemID else { return nil }
        return NSStringFromSelector(action) + "#\(item.tag)"
    }

    /// Close Tabs Below has no line in the menu bar and no shipped keys, but is listed in Settings › Shortcuts so it
    /// can be given some.
    static func isListedWhenHidden(_ item: NSMenuItem) -> Bool {
        item.action == #selector(BrowserWindowController.closeTabsBelow(_:))
    }

    /// Items shipped with no keys that are listed anyway, so keys can be given to them.
    static func isListedWithoutKeys(_ item: NSMenuItem) -> Bool {
        item.action == #selector(BrowserWindowController.bookmarkPage(_:))
    }

    /// Whether Settings › Shortcuts lists this item: ones with keys, ones whose keys you took away (so you can give
    /// them back), Bookmark Page…, and Close Tabs Below.
    static func isListed(_ item: NSMenuItem) -> Bool {
        guard !item.isAlternate, item.submenu == nil, !item.isSeparatorItem else { return false }
        if isListedWhenHidden(item) { return id(item) != nil }
        return !item.isHidden && (!item.keyEquivalent.isEmpty || isCustom(item) || isListedWithoutKeys(item))
    }

    private static var overrides: [String: Combo] {
        get {
            guard let data = UserDefaults.standard.data(forKey: storeKey) else { return [:] }
            return (try? JSONDecoder().decode([String: Combo].self, from: data)) ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: storeKey) }
    }

    static var allItems: [NSMenuItem] {
        var result: [NSMenuItem] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { walk(sub) } else if id(item) != nil { result.append(item) }
            }
        }
        if let menu = NSApp.mainMenu { walk(menu) }
        return result
    }

    /// A menu item writes ⌫ as U+0008, and a press of it types U+007F, which is ⌦ to a menu item.
    private static let menuDelete = "\u{8}", typedDelete = "\u{7F}"

    /// The item's keys, as a press types them.
    static func combo(of item: NSMenuItem) -> Combo {
        Combo(key: item.keyEquivalent == menuDelete ? typedDelete : item.keyEquivalent,
              modifiers: item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask).rawValue)
    }

    private static func write(_ combo: Combo, to item: NSMenuItem) {
        item.keyEquivalent = combo.key == typedDelete ? menuDelete : combo.key
        item.keyEquivalentModifierMask = combo.flags
    }

    /// Call once the menu bar is built: remembers the shipped shortcuts, then applies yours. An item whose new
    /// shipped keys you'd already given to something else comes in without them, so your choice stands.
    static func apply() {
        var saved = renamed(overrides)
        let items = allItems
        for item in items {
            guard let id = id(item) else { continue }
            if defaults[id] == nil { defaults[id] = combo(of: item) }
        }
        let shipped = items.compactMap { item in id(item).map { (id: $0, combo: combo(of: item)) } }
        let losing = shippedKeysTaken(shipped: shipped, saved: saved)
        for item in items {
            guard let id = id(item) else { continue }
            if let combo = saved[id] {
                write(combo, to: item)
            } else if losing.contains(id) {
                write(Combo.none, to: item)
                saved[id] = Combo.none
            }
        }
        if saved != overrides { overrides = saved }
    }

    /// Your shortcuts changed in the defaults (on another Mac, through Sync with iCloud): items you didn't change get
    /// their shipped keys back, then yours are applied, as at launch.
    static func reapply() {
        let saved = renamed(overrides)
        for item in allItems {
            guard let id = id(item), let shipped = defaults[id] else { continue }
            write(saved[id] ?? shipped, to: item)
        }
        apply()
        changed.send(())
    }

    /// Items whose action was renamed, old id to new: what you gave the old one stays yours.
    static let renamedIDs = ["terminate:#0": "quitFromMenu:#0"]

    /// Your changes under the ids their items have now.
    static func renamed(_ saved: [String: Combo]) -> [String: Combo] {
        var saved = saved
        for (old, new) in renamedIDs {
            guard let combo = saved.removeValue(forKey: old) else { continue }
            if saved[new] == nil { saved[new] = combo }
        }
        return saved
    }

    /// Items with no change of yours whose shipped keys you gave to another item.
    static func shippedKeysTaken(shipped: [(id: String, combo: Combo)], saved: [String: Combo]) -> Set<String> {
        let yours = saved.values.filter { !$0.key.isEmpty }
        return Set(shipped.filter { saved[$0.id] == nil && !$0.combo.key.isEmpty && yours.contains($0.combo) }.map(\.id))
    }

    /// Your shortcuts on another menu bar's items that do the same (an installed app's, `MainMenu.buildWebApp`), so
    /// a key you changed is the same there.
    static func applySaved(to menu: NSMenu) {
        let saved = overrides
        // A pop-up's Close Window there is hidden, but the keys are still that item's.
        let closeWindow = #selector(NSWindow.performClose(_:))
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu {
                    walk(sub)
                } else if let id = id(item) ?? (item.action == closeWindow ? NSStringFromSelector(closeWindow) + "#0" : nil), let combo = saved[id] {
                    write(combo, to: item)
                }
            }
        }
        walk(menu)
    }

    /// Items that came into the menu bar after launch (Developer tools turned on): they get the keys you gave them
    /// before, as at launch. One whose keys you've since given to something else comes in without them, so your
    /// choice stands, and that is kept, as taking its keys away in Settings is: its row stays there, and Reset
    /// gives them back.
    static func applyToNew(_ items: [NSMenuItem]) {
        apply()
        var saved = overrides
        for item in items {
            guard let id = id(item), owner(of: combo(of: item), besides: item) != nil else { continue }
            write(Combo.none, to: item)
            saved[id] = Combo.none
        }
        if saved != overrides { overrides = saved }
    }

    /// Changed by you, going by what's saved rather than the item's keys: macOS adjusts some of its own items
    /// (Enter Full Screen) after launch, which isn't a change of yours.
    static func isCustom(_ item: NSMenuItem) -> Bool {
        guard let id = id(item), let saved = overrides[id] else { return false }
        return saved != defaults[id]
    }

    /// A fixed shortcut Zigzag keeps for itself (⌘1–9 for tabs, ⌃1–9 for spaces, ⌘= beside ⌘+, ⌃Tab, the Vim keys while
    /// they're on): its title, if
    /// these keys are one. They can't be given to anything else, or one of the two would silently stop working.
    static func reserved(_ combo: Combo, in menu: NSMenu? = NSApp.mainMenu) -> String? {
        guard !combo.key.isEmpty else { return nil }
        if VimKeys.isOn, VimKeys.combos.contains(combo), item(for: combo, in: menu) == nil { return VimKeys.title }
        // The tab switcher takes Tab (U+0019 with ⇧) before the menu bar whenever ⌃ is held.
        if combo.flags.contains(.control), ["\t", "\u{19}"].contains(combo.key) { return TabSwitcher.order.title }
        func walk(_ menu: NSMenu) -> String? {
            for item in menu.items {
                if let sub = item.submenu, let found = walk(sub) { return found }
                if item.isHidden, item.allowsKeyEquivalentWhenHidden, !isListedWhenHidden(item), Self.combo(of: item) == combo { return item.title }
            }
            return nil
        }
        return menu.flatMap(walk)
    }

    /// The menu item that answers to these keys, if any.
    static func item(for combo: Combo, in menu: NSMenu?) -> NSMenuItem? {
        guard !combo.key.isEmpty, let menu else { return nil }
        for item in menu.items {
            if let sub = item.submenu {
                if let found = self.item(for: combo, in: sub) { return found }
            } else if !item.isHidden || item.allowsKeyEquivalentWhenHidden, Self.combo(of: item) == combo {
                return item
            }
        }
        return nil
    }

    /// The item that already answers to these keys, other than `item`.
    static func owner(of combo: Combo, besides item: NSMenuItem) -> NSMenuItem? {
        guard !combo.key.isEmpty else { return nil }
        return allItems.first { $0 !== item && Self.combo(of: $0) == combo }
    }

    /// Gives `item` the keys pressed, in any of their `spellings`. If another item had them, it loses them, and is
    /// returned so the change can be said.
    @discardableResult
    static func set(_ spellings: [Combo], for item: NSMenuItem) -> NSMenuItem? {
        guard let id = id(item) else { return nil }
        var saved = overrides
        let combo = menuSpelling(of: spellings)
        let previous = take(itemKeys(for: spellings), for: item, in: &saved)
        write(combo, to: item)
        saved[id] = combo == defaults[id] ? nil : combo
        overrides = saved
        changed.send(())
        return previous
    }

    /// Leaves the other items on any of these keys with none; the first of them.
    @discardableResult
    private static func take(_ keys: [Combo], for item: NSMenuItem, in saved: inout [String: Combo]) -> NSMenuItem? {
        let others = allItems.filter { $0 !== item && !$0.keyEquivalent.isEmpty && keys.contains(combo(of: $0)) }
        for other in others {
            guard let id = id(other) else { continue }
            write(Combo.none, to: other)
            saved[id] = Combo.none
        }
        return others.first
    }

    static func reset(_ item: NSMenuItem) {
        guard let id = id(item), let shipped = defaults[id] else { return }
        var saved = overrides
        // Its shipped keys may have gone to something else since; they come back here.
        take([shipped] + spellings(typing: shipped), for: item, in: &saved)
        write(shipped, to: item)
        saved[id] = nil
        overrides = saved
        changed.send(())
    }

    static var hasChanges: Bool { allItems.contains(where: isCustom) }

    static func resetAll() {
        for item in allItems { if let id = id(item), let shipped = defaults[id] { write(shipped, to: item) } }
        overrides = [:]
        changed.send(())
    }

    /// The Globe (fn) key as macOS writes it; keycaps draw it as the globe symbol.
    static let globe = "\u{1F310}\u{FE0E}"
    /// The Hyper key (⌃⌥⇧⌘ held together); keycaps draw it as the sparkle symbol.
    static let hyper = "✦"
    static let hyperFlags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// The keys to draw for a combo, modifiers first in the order macOS shows them.
    static func caps(_ combo: Combo) -> [String] {
        guard !combo.key.isEmpty else { return [] }
        var keys: [String] = []
        let m = combo.flags
        let shiftedLetter = combo.key.uppercased() == combo.key && combo.key.lowercased() != combo.key
        // Globe first, as the menu bar shows (Enter Full Screen is 🌐F).
        if m.contains(.function) { keys.append(globe) }
        if m.isSuperset(of: hyperFlags) {
            keys.append(hyper)
        } else {
            if m.contains(.control) { keys.append("⌃") }
            if m.contains(.option) { keys.append("⌥") }
            if m.contains(.shift) || shiftedLetter { keys.append("⇧") }
            if m.contains(.command) { keys.append("⌘") }
        }
        keys.append(name(of: combo.key))
        return keys
    }

    static func caps(_ item: NSMenuItem) -> [String] { caps(combo(of: item)) }

    /// "Reload (⌘R)" for a tooltip: the name with the shortcut as it is now (set in Settings), or just the name if
    /// there isn't one.
    static func tooltip(_ title: String, for action: Selector) -> String {
        let shortcut = keys(for: action)
        guard !shortcut.isEmpty else { return title }
        return String(localized: "\(title) (\(shortcut))", comment: "A button's tooltip: its name, then its keyboard shortcut in parentheses, like “Reload (⌘R)”.")
    }

    /// "⌘O": the menu item's shortcut as it is now, or empty if it has none.
    static func keys(for action: Selector) -> String {
        caps(for: action).joined()
    }

    /// The menu item's shortcut as it is now, one key per cap, or none.
    static func caps(for action: Selector) -> [String] {
        item(for: action).map { caps($0) } ?? []
    }

    /// The first of `allItems` doing `action`, found without listing them all.
    static func item(for action: Selector) -> NSMenuItem? {
        func walk(_ menu: NSMenu) -> NSMenuItem? {
            for item in menu.items {
                if let sub = item.submenu {
                    if let found = walk(sub) { return found }
                } else if item.action == action, id(item) != nil {
                    return item
                }
            }
            return nil
        }
        return NSApp.mainMenu.flatMap(walk)
    }

    private static func name(of key: String) -> String {
        let special: [Int: String] = [
            NSUpArrowFunctionKey: "↑", NSDownArrowFunctionKey: "↓", NSLeftArrowFunctionKey: "←", NSRightArrowFunctionKey: "→",
            NSDeleteCharacter: "⌫", NSDeleteFunctionKey: "⌦", NSCarriageReturnCharacter: "↩", NSTabCharacter: "⇥",
            NSHomeFunctionKey: "↖", NSEndFunctionKey: "↘", NSPageUpFunctionKey: "⇞", NSPageDownFunctionKey: "⇟",
        ]
        guard let scalar = key.unicodeScalars.first else { return key }
        if let name = special[Int(scalar.value)] { return name }
        if (NSF1FunctionKey...NSF20FunctionKey).contains(Int(scalar.value)) { return "F\(Int(scalar.value) - NSF1FunctionKey + 1)" }
        if key == " " { return String(localized: "key.space-bar", defaultValue: "Space",
                                                    comment: "The space bar's name in a keyboard shortcut, like ⌥Space. Not a Zigzag space.") }
        return key.uppercased()
    }

    /// Reads a pressed key as a shortcut. Plain keys need a modifier (other than ⇧ alone), so typing can't
    /// accidentally take over a letter; function keys and arrows may stand on their own.
    static func combo(from event: NSEvent) -> Combo? {
        guard let chars = event.charactersIgnoringModifiers?.lowercased(), let scalar = chars.unicodeScalars.first else { return nil }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isFunction = (0xF700...0xF8FF).contains(Int(scalar.value))
        guard isFunction || !flags.subtracting(.shift).isEmpty else { return nil }
        return Combo(key: chars, modifiers: flags.rawValue)
    }

    /// The ways a menu item may write a pressed key, as typed first: ⇧2 on a US keyboard types "@", and the menu bar's
    /// own items say 2 with ⇧. The menu takes either with ⇧⌘ alone, and only the key without ⇧ with ⌃ or ⌥.
    static func spellings(of event: NSEvent) -> [Combo] {
        combo(from: event).map { spellings(typed: $0, withoutShift: event.characters(byApplyingModifiers: [])) } ?? []
    }

    static func spellings(typed: Combo, withoutShift: String?) -> [Combo] {
        guard typed.flags.contains(.shift), let key = typed.key.first, key.isNumber || key.isPunctuation || key.isSymbol,
              let plain = withoutShift?.lowercased(), !plain.isEmpty, plain != typed.key else { return [typed] }
        return [typed, Combo(key: plain, modifiers: typed.modifiers)]
    }

    /// What a keypad types without ⇧.
    private static let keypad = "0123456789.,+-*/="

    /// `spellings`, and the sign alone: Show Spelling and Grammar is ":" with ⌘, and ⇧⌘; runs it. Not a sign a keypad
    /// types, so Zoom In keeps ⌘+.
    static func itemKeys(for spellings: [Combo]) -> [Combo] {
        guard spellings.count > 1, let typed = spellings.first, !keypad.contains(typed.key) else { return spellings }
        return spellings + [Combo(key: typed.key, modifiers: typed.flags.subtracting(.shift).rawValue)]
    }

    /// The `spellings` of the press that types an item's sign with ⇧ on this keyboard: ⇧⌘; for ":" with ⌘.
    private static func spellings(typing combo: Combo) -> [Combo] {
        guard !combo.flags.contains(.shift), !keypad.contains(combo.key) else { return [] }
        for code in UInt16(0)...50 {
            guard let press = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: combo.flags.union(.shift), timestamp: 0, windowNumber: 0,
                                               context: nil, characters: combo.key, charactersIgnoringModifiers: combo.key, isARepeat: false, keyCode: code),
                  press.characters(byApplyingModifiers: .shift) == combo.key else { continue }
            let keys = spellings(of: press)
            if keys.count > 1 { return keys }
        }
        return []
    }

    /// The spelling an item is given: the digit, which a French keyboard types with ⇧, or else the key without ⇧.
    static func menuSpelling(of spellings: [Combo]) -> Combo {
        spellings.first { Int($0.key) != nil } ?? spellings.last { $0.key.allSatisfy(\.isASCII) } ?? spellings.first ?? Combo.none
    }

    /// The key a ⌘ shortcut goes by, as the menu takes it.
    static func latinKey(of event: NSEvent) -> String? {
        event.charactersIgnoringModifiers.map { latinKey(typed: $0, withCommand: event.characters(byApplyingModifiers: .command), keyCode: event.keyCode) }
    }

    /// The letter or digit typed or, on a layout without Latin letters (Russian, Greek, Hebrew), the one it types there
    /// with ⌘ held: Greek has ; at Q, and ⌘ makes it q. Failing that, the one a US keyboard has there.
    static func latinKey(typed: String, withCommand: String?, keyCode: UInt16) -> String {
        let typed = typed.lowercased()
        if AppDelegate.ansiKeyCode(typed) != nil { return typed }
        if let held = withCommand?.lowercased(), AppDelegate.ansiKeyCode(held) != nil { return held }
        return typed.unicodeScalars.allSatisfy(\.isASCII) ? typed : AppDelegate.ansiKey(at: keyCode) ?? typed
    }
}

/// Settings › Tabs › Vim keys: ⌃J and ⌃K go down and up the sidebar, ⌃H and ⌃L to the previous and next space, beside
/// the shortcuts those have in the menu bar. Off as Zigzag ships, since pages and text fields use these keys too. A key
/// you gave a menu item in Settings › Shortcuts stays that item's.
enum VimKeys {
    enum Move: Equatable { case nextTab, previousTab, previousSpace, nextSpace }

    static let key = "VimKeys"
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    private static let moves: [String: Move] = ["j": .nextTab, "k": .previousTab, "h": .previousSpace, "l": .nextSpace]
    static let combos = moves.keys.map { Shortcuts.Combo(key: $0, modifiers: NSEvent.ModifierFlags.control.rawValue) }
    static var title: String { String(localized: "Vim keys", comment: "A setting in Settings › Tabs: Control with H, J, K and L move between tabs and spaces, as in the Vim editor. Also named in Settings › Shortcuts when these keys are tried for something else.") }

    /// The move a pressed key asks for: Control alone with H, J, K or L, while the setting is on and no menu item
    /// has those keys.
    static func move(for event: NSEvent, menu: NSMenu? = NSApp.mainMenu) -> Move? {
        guard let (move, item) = pressed(event, menu: menu) else { return nil }
        return item == nil ? move : nil
    }

    /// The move ⌃J or ⌃K asks of the command bar's list: as `move(for:)`, and when the menu item with those keys is
    /// Next Tab or Previous Tab, the same move in the sidebar.
    static func listMove(for event: NSEvent, menu: NSMenu? = NSApp.mainMenu) -> Move? {
        guard let (move, item) = pressed(event, menu: menu) else { return nil }
        switch move {
        case .nextTab: return item == nil || item?.action == #selector(BrowserWindowController.selectNextTab(_:)) ? move : nil
        case .previousTab: return item == nil || item?.action == #selector(BrowserWindowController.selectPreviousTab(_:)) ? move : nil
        case .previousSpace, .nextSpace: return nil
        }
    }

    /// A Vim key pressed while the setting is on: its move, and the menu item that has those keys.
    private static func pressed(_ event: NSEvent, menu: NSMenu?) -> (Move, NSMenuItem?)? {
        guard isOn, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .control,
              let key = event.charactersIgnoringModifiers?.lowercased(), let move = moves[key] else { return nil }
        let combo = Shortcuts.Combo(key: key, modifiers: NSEvent.ModifierFlags.control.rawValue)
        return (move, Shortcuts.item(for: combo, in: menu))
    }
}
