import AppKit
import WebKit

/// The keys you gave an extension's commands (Settings › Shortcuts, or the extension's own `commands.update`), kept by
/// extension and command and put back each time it loads. WebKit holds a command's keys only while it's loaded.
@available(macOS 15.4, *)
@MainActor
enum ExtensionShortcuts {
    private static let storeKey = "ExtensionShortcuts"
    /// Each command's keys as its manifest gives them, read as it first loads, before any change.
    private static var shipped: [String: Shortcuts.Combo] = [:]
    static let changed = Signal<Void>()

    /// Why keys can't be given to a command.
    enum Refusal: Error, Equatable {
        /// Zigzag's own command, by its name.
        case zigzag(String)
        /// Another extension's command: the extension's name.
        case otherExtension(String)
        case needsModifier
        /// Keys WebKit doesn't take for a command: a sign, or ⌫.
        case notForExtensions
    }

    private static func key(_ extensionID: String, _ command: String) -> String { extensionID + "\n" + command }

    private static var saved: [String: Shortcuts.Combo] {
        get {
            guard let data = UserDefaults.standard.data(forKey: storeKey),
                  let decoded = try? JSONDecoder().decode([String: Shortcuts.Combo].self, from: data) else { return [:] }
            return decoded
        }
        set {
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: storeKey); return }
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: storeKey)
        }
    }

    /// A command's keys as Zigzag reads them: the key as a menu item's, ⇧ written as a modifier.
    static func combo(of command: WKWebExtension.Command) -> Shortcuts.Combo {
        let held = heldCombo(of: command)
        guard held == .none, let id = command.webExtensionContext?.uniqueIdentifier, let kept = saved[key(id, command.id)],
              isFunctionKeyAlone(kept) else { return held }
        return kept
    }

    /// F1 to F12 with no modifier. WebKit keeps no such key for a command, so Zigzag does and runs the command itself.
    static func isFunctionKeyAlone(_ combo: Shortcuts.Combo) -> Bool {
        guard combo.modifiers == 0, let key = combo.key.unicodeScalars.first else { return false }
        return (NSF1FunctionKey...NSF12FunctionKey).contains(Int(key.value))
    }

    /// The command a press of F1 to F12 alone runs, among one extension's.
    static func command(forFunctionKeyAlone event: NSEvent, in context: WKWebExtensionContext) -> WKWebExtension.Command? {
        guard event.type == .keyDown, !event.isARepeat, let combo = combo(from: event), isFunctionKeyAlone(combo) else { return nil }
        return context.commands.first { Self.combo(of: $0) == combo }
    }

    /// The keys WebKit has for a command.
    private static func heldCombo(of command: WKWebExtension.Command) -> Shortcuts.Combo {
        guard let key = command.activationKey, !key.isEmpty else { return .none }
        let flags = command.modifierFlags.intersection([.command, .option, .control, .shift])
        return Shortcuts.Combo(key: key.lowercased(), modifiers: flags.rawValue)
    }

    /// A press as WebKit matches it to a command's keys: the key as typed, or a comma or period by its place. ⇧2 types
    /// "@" on a U.S. keyboard, so a command on ⇧⌘2 never runs there.
    static func combo(from event: NSEvent) -> Shortcuts.Combo? {
        let place = event.keyCode == 43 ? "," : event.keyCode == 47 ? "." : nil
        let keys = Shortcuts.spellings(of: event)
        return keys.first { $0.key == place } ?? keys.first
    }

    /// False if WebKit doesn't take the key, which it raises an exception for: the command keeps what it had.
    @discardableResult
    private static func write(_ combo: Shortcuts.Combo, to command: WKWebExtension.Command) -> Bool {
        guard catchingException({ command.activationKey = combo.key.isEmpty ? nil : combo.key }) == nil else { return false }
        command.modifierFlags = combo.key.isEmpty ? [] : combo.flags
        return true
    }

    /// Puts back the keys you gave this extension's commands; called as it loads.
    static func restore(_ context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier, kept = saved
        for command in context.commands {
            let name = key(id, command.id)
            if shipped[name] == nil { shipped[name] = heldCombo(of: command) }
            if let combo = kept[name] { write(combo, to: command) }
        }
    }

    /// Whether you changed this command's keys from what the extension ships.
    static func isCustom(commandID: String, of extensionID: String) -> Bool {
        saved[key(extensionID, commandID)] != nil
    }

    /// Whether any extension's keys were changed.
    static var hasChanges: Bool { !saved.isEmpty }

    /// Every extension's commands back to their own keys, for Reset All.
    static func resetAll(in contexts: [(name: String, context: WKWebExtensionContext)], menu: NSMenu? = NSApp.mainMenu) {
        let changedKeys = saved.keys
        for name in changedKeys {
            let parts = name.split(separator: "\n", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            reset(parts[1], of: parts[0], in: contexts, menu: menu)
        }
        saved = [:]
        changed.send(())
    }

    /// Who else answers to these keys, if anyone: a Zigzag command or another extension's.
    static func owner(of combo: Shortcuts.Combo, besides command: WKWebExtension.Command, of extensionID: String,
                      in contexts: [(name: String, context: WKWebExtensionContext)], menu: NSMenu? = NSApp.mainMenu) -> Refusal? {
        guard !combo.key.isEmpty else { return nil }
        if let fixed = Shortcuts.reserved(combo, in: menu) { return .zigzag(fixed) }
        if let item = Shortcuts.item(for: combo, in: menu) {
            return .zigzag(item.title.hasSuffix("…") ? String(item.title.dropLast()) : item.title)
        }
        for (name, context) in contexts {
            for other in context.commands where !(context.uniqueIdentifier == extensionID && other.id == command.id) {
                if Self.combo(of: other) == combo { return .otherExtension(name) }
            }
        }
        return nil
    }

    /// The extension one of whose commands answers to these keys, by name: a Zigzag command can't take them then.
    static func extensionUsing(_ combo: Shortcuts.Combo, in contexts: [(name: String, context: WKWebExtensionContext)]? = nil) -> String? {
        guard !combo.key.isEmpty else { return nil }
        let all = contexts ?? self.contexts(in: ExtensionCenter.loadedHosts)
        return all.first { $0.context.commands.contains { Self.combo(of: $0) == combo } }?.name
    }

    /// Gives a command these keys, in every profile it's loaded in, and keeps them. Keys another command answers to,
    /// in any of their `Shortcuts.itemKeys`, are refused: one of the two would silently stop working.
    static func set(_ combo: Shortcuts.Combo, alsoWritten others: [Shortcuts.Combo] = [], for commandID: String, of extensionID: String,
                    in contexts: [(name: String, context: WKWebExtensionContext)], menu: NSMenu? = NSApp.mainMenu) throws(Refusal) {
        let mine = contexts.filter { $0.context.uniqueIdentifier == extensionID }
        guard let command = mine.lazy.compactMap({ $0.context.commands.first { $0.id == commandID } }).first else { return }
        // An arrow or Home alone, or with ⇧, moves the cursor or the page: no press of it reaches an extension.
        guard combo.key.isEmpty || !combo.flags.isDisjoint(with: [.command, .option, .control])
                || isFunctionKeyAlone(Shortcuts.Combo(key: combo.key, modifiers: 0)) else { throw .needsModifier }
        for keys in [combo] + others {
            if let refusal = owner(of: keys, besides: command, of: extensionID, in: contexts, menu: menu) { throw refusal }
        }
        for (_, context) in mine {
            for each in context.commands where each.id == commandID {
                guard write(combo, to: each) else { throw .notForExtensions }
            }
        }
        var kept = saved
        let name = key(extensionID, commandID)
        kept[name] = combo == shipped[name] ? nil : combo
        saved = kept
        changed.send(())
    }

    /// Back to the keys the extension ships, unless something else answers to them now: then it's left with none.
    static func reset(_ commandID: String, of extensionID: String, in contexts: [(name: String, context: WKWebExtensionContext)],
                      menu: NSMenu? = NSApp.mainMenu) {
        let name = key(extensionID, commandID)
        var kept = saved
        kept[name] = nil
        saved = kept
        let original = shipped[name] ?? .none
        for (_, context) in contexts where context.uniqueIdentifier == extensionID {
            for command in context.commands where command.id == commandID {
                let free = owner(of: original, besides: command, of: extensionID, in: contexts, menu: menu) == nil
                write(free ? original : .none, to: command)
            }
        }
        changed.send(())
    }

    /// Forgets an extension's keys, once no profile has it.
    static func forget(_ extensionID: String) {
        saved = saved.filter { !$0.key.hasPrefix(extensionID + "\n") }
        shipped = shipped.filter { !$0.key.hasPrefix(extensionID + "\n") }
    }

    // MARK: Firefox's shortcut strings

    /// Reads a shortcut as Firefox's `commands.update` writes it ("Ctrl+Shift+Y", "MacCtrl+Alt+Comma", "F5"). On a
    /// Mac, Ctrl and Command are ⌘ and MacCtrl is ⌃. Empty clears it; anything Firefox would refuse is nil.
    static func combo(fromFirefox text: String) -> Shortcuts.Combo? {
        let parts = text.split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return Shortcuts.Combo.none }
        guard let last = parts.last, !last.isEmpty else { return nil }
        var flags: NSEvent.ModifierFlags = []
        for part in parts.dropLast() {
            switch part {
            case "Ctrl", "Command": flags.insert(.command)
            case "MacCtrl": flags.insert(.control)
            case "Alt": flags.insert(.option)
            case "Shift": flags.insert(.shift)
            default: return nil
            }
        }
        let named: [String: Int] = [
            "Up": NSUpArrowFunctionKey, "Down": NSDownArrowFunctionKey, "Left": NSLeftArrowFunctionKey, "Right": NSRightArrowFunctionKey,
            "Home": NSHomeFunctionKey, "End": NSEndFunctionKey, "PageUp": NSPageUpFunctionKey, "PageDown": NSPageDownFunctionKey,
            "Insert": NSInsertFunctionKey, "Delete": NSDeleteFunctionKey,
        ]
        let key: String
        if let code = named[last], let scalar = UnicodeScalar(code) {
            key = String(Character(scalar))
        } else if last.hasPrefix("F"), let n = Int(last.dropFirst()), (1...12).contains(n), let scalar = UnicodeScalar(NSF1FunctionKey + n - 1) {
            key = String(Character(scalar))
        } else if let word = ["Comma": ",", "Period": ".", "Space": " "][last] {
            key = word
        } else if last.count == 1, last.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) && $0.isASCII }) {
            key = last.lowercased()
        } else {
            return nil
        }
        let isFunction = key.unicodeScalars.first.map { (0xF700...0xF8FF).contains(Int($0.value)) } ?? false
        // As Zigzag's own recorder: a plain key needs a modifier other than ⇧, so typing can't set one off.
        guard isFunction || !flags.subtracting(.shift).isEmpty else { return nil }
        return Shortcuts.Combo(key: key, modifiers: flags.rawValue)
    }

    // MARK: The list in Settings

    /// An extension with commands, as Settings › Shortcuts lists it.
    struct Listed {
        let extensionID: String
        let name: String
        let commands: [WKWebExtension.Command]
    }

    /// Every extension with commands, in any profile that has it loaded, by name.
    static func listed(in hosts: [ExtensionHost]) -> [Listed] {
        var seen: Set<String> = []
        var found: [Listed] = []
        for host in hosts {
            for context in host.contexts where !context.commands.isEmpty && !seen.contains(context.uniqueIdentifier) {
                seen.insert(context.uniqueIdentifier)
                found.append(Listed(extensionID: context.uniqueIdentifier, name: host.displayName(for: context.uniqueIdentifier),
                                    commands: context.commands))
            }
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Every loaded extension, named, for checking keys against.
    static func contexts(in hosts: [ExtensionHost]) -> [(name: String, context: WKWebExtensionContext)] {
        hosts.flatMap { host in host.contexts.map { (host.displayName(for: $0.uniqueIdentifier), $0) } }
    }

    /// Whether a command is the one that presses the extension's button.
    static func opensButton(_ id: String) -> Bool { ["_execute_action", "_execute_browser_action", "_execute_page_action"].contains(id) }

    /// What a command is called in the list: its own description, or for the one that opens the extension's
    /// button, what Chrome calls it.
    static func title(of command: WKWebExtension.Command) -> String {
        if opensButton(command.id) || command.title.isEmpty {
            return String(localized: "Open the extension", comment: "In Settings › Shortcuts, under an extension's name: the shortcut that opens its button's popup, as Chrome's “Activate the extension”.")
        }
        return command.title
    }

    /// The plain sentence for a refusal, under the row.
    static func message(for refusal: Refusal) -> String {
        switch refusal {
        case .zigzag(let name):
            String(localized: "Used for “\(name)”", comment: "In Settings › Shortcuts while recording, when the keys belong to a fixed command; its name.")
        case .otherExtension(let name):
            String(localized: "Used by “\(name)”", comment: "In Settings › Shortcuts while recording an extension's shortcut, when another extension already uses the keys; its name.")
        case .needsModifier:
            String(localized: "Add ⌘, ⌥ or ⌃", comment: "In Settings › Shortcuts while recording, when the keys need a modifier.")
        case .notForExtensions:
            String(localized: "Can’t be used here", comment: "In Settings › Shortcuts while recording an extension's shortcut, when extensions can't have those keys, like ⌘/. The field is narrow: keep it short.")
        }
    }
}
