import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Extensions' keyboard shortcuts: changed in Settings › Shortcuts or by the extension, kept, and never two commands on
/// the same keys (#660).
@MainActor
@Suite(.serialized)
struct ExtensionShortcutsTests {
    private static let store = "ExtensionShortcuts"

    /// Runs `body` with no kept keys, and puts back whatever was kept before.
    private func clean(_ body: () async throws -> Void) async rethrows {
        let saved = UserDefaults.standard.object(forKey: Self.store)
        UserDefaults.standard.removeObject(forKey: Self.store)
        defer { UserDefaults.standard.set(saved, forKey: Self.store) }
        try await body()
    }

    /// An extension with two commands: the one that opens its button, on ⌘⇧Y, and Toggle on ⌥⇧K.
    private func makeExtension(_ id: String, name: String, toggleKey: String = "Alt+Shift+K") async throws -> (WKWebExtensionContext, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest = """
        {"manifest_version":3,"name":"\(name)","version":"1.0","action":{},
         "commands":{"_execute_action":{"suggested_key":{"default":"Ctrl+Shift+Y"}},
                     "toggle":{"suggested_key":{"default":"\(toggleKey)"},"description":"Toggle it"}}}
        """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        context.uniqueIdentifier = id
        return (context, folder)
    }

    private func command(_ id: String, in context: WKWebExtensionContext) throws -> WKWebExtension.Command {
        try #require(context.commands.first { $0.id == id })
    }

    @Test func firefoxShortcutStringsAreRead() {
        let cmd = NSEvent.ModifierFlags.command.rawValue, shift = NSEvent.ModifierFlags.shift.rawValue
        #expect(ExtensionShortcuts.combo(fromFirefox: "Ctrl+Shift+Y") == Shortcuts.Combo(key: "y", modifiers: cmd | shift))
        #expect(ExtensionShortcuts.combo(fromFirefox: "MacCtrl+Alt+Comma") == Shortcuts.Combo(key: ",", modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue))
        #expect(ExtensionShortcuts.combo(fromFirefox: "F5")?.modifiers == 0)
        #expect(ExtensionShortcuts.combo(fromFirefox: "") == Shortcuts.Combo.none)
        // A plain letter, or ⇧ alone, would go off while typing.
        #expect(ExtensionShortcuts.combo(fromFirefox: "Y") == nil)
        #expect(ExtensionShortcuts.combo(fromFirefox: "Shift+Y") == nil)
        #expect(ExtensionShortcuts.combo(fromFirefox: "Hyper+Y") == nil)
    }

    @Test func keysGivenAreKeptAndPutBackWhenItLoadsAgain() async throws {
        try await clean {
            let (context, folder) = try await makeExtension("keys-kept", name: "Kept")
            defer { try? FileManager.default.removeItem(at: folder) }
            ExtensionShortcuts.restore(context)
            let toggle = try command("toggle", in: context)
            #expect(ExtensionShortcuts.combo(of: toggle).key == "k")
            let new = Shortcuts.Combo(key: "j", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
            try ExtensionShortcuts.set(new, for: "toggle", of: "keys-kept", in: [("Kept", context)], menu: nil)
            #expect(ExtensionShortcuts.combo(of: toggle) == new)
            #expect(ExtensionShortcuts.isCustom(commandID: "toggle", of: "keys-kept"))
            // Loaded again (the next launch): the keys you gave it, not its manifest's.
            let (again, folder2) = try await makeExtension("keys-kept", name: "Kept")
            defer { try? FileManager.default.removeItem(at: folder2) }
            ExtensionShortcuts.restore(again)
            #expect(ExtensionShortcuts.combo(of: try command("toggle", in: again)) == new)
            // Put back: the manifest's own.
            ExtensionShortcuts.reset("toggle", of: "keys-kept", in: [("Kept", again)], menu: nil)
            #expect(ExtensionShortcuts.combo(of: try command("toggle", in: again)).key == "k")
            #expect(!ExtensionShortcuts.isCustom(commandID: "toggle", of: "keys-kept"))
            // Cleared: no keys at all, kept so.
            try ExtensionShortcuts.set(.none, for: "toggle", of: "keys-kept", in: [("Kept", again)], menu: nil)
            #expect(try command("toggle", in: again).activationKey == nil)
            // Reset All: every extension's own keys again, nothing kept.
            ExtensionShortcuts.resetAll(in: [("Kept", again)], menu: nil)
            #expect(ExtensionShortcuts.combo(of: try command("toggle", in: again)).key == "k")
            #expect(!ExtensionShortcuts.hasChanges)
        }
    }

    @Test func removedFromOneProfileItsKeysStayInTheOther() async throws {
        try await clean {
            let work = try ExtensionFolderTests.Workspace(["action": [String: Any](),
                                                           "commands": ["toggle": ["suggested_key": ["default": "Alt+Shift+K"], "description": "Toggle it"] as [String: Any]]])
            defer { work.cleanUp() }
            let kept = await work.addProfile(), other = await work.addProfile(), id = work.id
            for profile in [kept, other] { #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil) }
            let new = Shortcuts.Combo(key: "j", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
            try ExtensionShortcuts.set(new, for: "toggle", of: id, in: ExtensionShortcuts.contexts(in: [kept.extensions, other.extensions]), menu: nil)

            ExtensionStore.uninstall(id, from: other)
            #expect(ExtensionShortcuts.isCustom(commandID: "toggle", of: id))
            // The next launch.
            kept.extensions.unload(id)
            let context = try #require(await kept.extensions.load(id))
            #expect(ExtensionShortcuts.combo(of: try command("toggle", in: context)) == new)

            // Removed from the last one, they're gone.
            ExtensionStore.uninstall(id, from: kept)
            #expect(!ExtensionShortcuts.isCustom(commandID: "toggle", of: id))
        }
    }

    @Test func deletingTheLastProfileThatHasItForgetsItsKeys() async throws {
        try await clean {
            let work = try ExtensionFolderTests.Workspace(["action": [String: Any](),
                                                           "commands": ["toggle": ["suggested_key": ["default": "Alt+Shift+K"], "description": "Toggle it"] as [String: Any]]])
            defer { work.cleanUp() }
            let first = await work.addProfile(), last = await work.addProfile(), id = work.id
            for profile in [first, last] { #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil) }
            let new = Shortcuts.Combo(key: "j", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
            try ExtensionShortcuts.set(new, for: "toggle", of: id, in: ExtensionShortcuts.contexts(in: [first.extensions, last.extensions]), menu: nil)

            #expect(await Profiles.shared.remove(first.id))
            #expect(ExtensionShortcuts.isCustom(commandID: "toggle", of: id))
            #expect(await Profiles.shared.remove(last.id))
            #expect(!ExtensionShortcuts.isCustom(commandID: "toggle", of: id))
        }
    }

    @Test func keysAnotherCommandAnswersToAreRefused() async throws {
        try await clean {
            let (first, a) = try await makeExtension("keys-first", name: "First")
            let (second, b) = try await makeExtension("keys-second", name: "Second", toggleKey: "Alt+Shift+L")
            defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
            let all: [(name: String, context: WKWebExtensionContext)] = [("First", first), ("Second", second)]
            let taken = ExtensionShortcuts.combo(of: try command("toggle", in: first))
            #expect(throws: ExtensionShortcuts.Refusal.otherExtension("First")) {
                try ExtensionShortcuts.set(taken, for: "toggle", of: "keys-second", in: all, menu: nil)
            }
            // Zigzag's own keys too: the menu's, by its name.
            let menu = NSMenu(), top = NSMenuItem(title: "View", action: nil, keyEquivalent: ""), sub = NSMenu(title: "View")
            sub.addItem(NSMenuItem(title: "Reload Page", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "r"))
            top.submenu = sub
            menu.addItem(top)
            let reload = Shortcuts.Combo(key: "r", modifiers: NSEvent.ModifierFlags.command.rawValue)
            #expect(throws: ExtensionShortcuts.Refusal.zigzag("Reload Page")) {
                try ExtensionShortcuts.set(reload, for: "toggle", of: "keys-second", in: all, menu: menu)
            }
            // Neither changed what it had.
            #expect(ExtensionShortcuts.combo(of: try command("toggle", in: second)).key == "l")
            #expect(!ExtensionShortcuts.hasChanges)
        }
    }

    /// ⇧⌘2 as a U.S. keyboard types it, "@": refused to an extension while Zigzag's menu writes it as 2, and to a menu
    /// item while an extension does.
    @Test func keysWithShiftAndANumberAreRefusedHoweverTheyreWritten() async throws {
        try await clean {
            let profile = Profiles.shared.default
            let id = "keys-shift-\(UUID().uuidString.prefix(6))"
            let (context, folder) = try await makeExtension(id, name: "Shifted", toggleKey: "Ctrl+Shift+2")
            defer { try? FileManager.default.removeItem(at: folder) }
            let press = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
                                                      context: nil, characters: "@", charactersIgnoringModifiers: "@", isARepeat: false, keyCode: 19))
            let keys = Shortcuts.spellings(of: press)
            #expect(throws: ExtensionShortcuts.Refusal.zigzag("Capture")) {
                try ExtensionShortcuts.set(keys[0], alsoWritten: Array(keys.dropFirst()), for: "_execute_action", of: id,
                                           in: [("Shifted", context)], menu: MainMenu.build())
            }
            #expect(ExtensionShortcuts.combo(of: try command("_execute_action", in: context)).key == "y")

            try profile.extensions.debugAdopt(context)
            defer { profile.extensions.unload(context.uniqueIdentifier) }
            let reader = try #require(Shortcuts.item(for: #selector(BrowserWindowController.toggleReader(_:)))), before = Shortcuts.combo(of: reader)
            let row = ShortcutRow(title: "Show Reader", item: reader)
            row.debugRecord()
            row.debugPress(press)
            #expect(row.debugField == "Used by “Shifted”")
            #expect(Shortcuts.combo(of: reader) == before)
            row.debugPress(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                         characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)))
        }
    }

    @Test func settingsListsAnExtensionsCommandsUnderShortcuts() async throws {
        try await clean {
            let profile = Profiles.shared.default
            let (context, folder) = try await makeExtension("keys-listed-\(UUID().uuidString.prefix(6))", name: "Listed")
            defer { try? FileManager.default.removeItem(at: folder) }
            try profile.extensions.debugAdopt(context)
            defer { profile.extensions.unload(context.uniqueIdentifier) }
            let settings = SettingsView(pane: .shortcuts)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            settings.debugReadNow()
            let box = try #require(settings.debugExtensionShortcutBoxes.first { $0.headerRow.debugTitle == "Listed" })
            let rows = box.content.compactMap { $0 as? ShortcutRow }
            #expect(rows.map(\.debugTitle).sorted() == ["Open the extension", "Toggle it"])
            // Pictured open, for a look at its rows beside the menus' own.
            box.isOpen = true
            box.onToggle?(box, true)
            settings.layoutSubtreeIfNeeded()
            try PanelPolishShots.save(box, "extension-shortcuts", dark: false)
        }
    }
}
