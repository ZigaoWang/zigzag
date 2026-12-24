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

    /// In Zigzag Mini an extension's command answers to its keys, by the page's own profile; the one that opens its popup
    /// leaves them to the page, and the edge preview, a tab of the browser's, has none of its own.
    @Test func aCommandAnswersInZigzagMini() async throws {
        try await clean {
            let work = try ExtensionFolderTests.Workspace(["action": ["default_popup": "popup.html"],
                                                           "background": ["service_worker": "background.js"],
                                                           "commands": ["_execute_action": ["suggested_key": ["default": "Alt+Shift+Y"]] as [String: Any],
                                                                        "toggle": ["suggested_key": ["default": "Alt+Shift+K"], "description": "Toggle it"] as [String: Any],
                                                                        "read": ["suggested_key": ["default": "Alt+Shift+R"], "description": "Read it"] as [String: Any]]],
                                                          files: ["popup.html": "<p>popup</p>", "background.js": "browser.commands.onCommand.addListener(() => {});"])
            defer { work.cleanUp() }
            let profile = await work.addProfile()
            #expect(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
            let space = Library.shared.addSpace(name: "Keys", profile: profile.id)
            let mini = MiniWindowController.open(moving: Tab(url: URL(string: "about:blank"), title: "Page", spaceID: space.id), from: nil)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            func key(_ typed: String, _ code: UInt16) throws -> NSEvent {
                try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option, .shift], timestamp: 0, windowNumber: window.windowNumber,
                                              context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
            }
            let toggle = try key("K", 40)
            try #require(toggle.window === window && mini.tab.extensionHost === profile.extensions)
            #expect(ExtensionCenter.performCommand(for: toggle))
            #expect(!ExtensionCenter.performCommand(for: try key("Y", 16)))
            #expect(!ExtensionCenter.performCommand(for: try key("J", 38)))
            // A function key alone, as its event comes from a keyboard; one no extension has stays the page's, as typing does.
            func alone(_ character: Int, _ code: UInt16, _ flags: NSEvent.ModifierFlags = .function) throws -> NSEvent {
                let typed = String(try #require(UnicodeScalar(character)))
                return try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                                     context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
            }
            // Given to it in Settings, and Zigzag's to run: WebKit holds no F key alone.
            let f8 = Shortcuts.Combo(key: String(try #require(UnicodeScalar(NSF8FunctionKey))), modifiers: 0)
            let contexts = ExtensionShortcuts.contexts(in: [profile.extensions])
            let read = try #require(contexts.first?.context.commands.first { $0.id == "read" })
            try ExtensionShortcuts.set(f8, for: "read", of: work.id, in: contexts, menu: nil)
            #expect(ExtensionShortcuts.combo(of: read) == f8 && ExtensionShortcuts.isCustom(commandID: "read", of: work.id))
            #expect(ExtensionCenter.performCommand(for: try alone(NSF8FunctionKey, 100)))
            #expect(!ExtensionCenter.performCommand(for: try alone(NSF8FunctionKey, 100, [.function, .shift])))
            #expect(throws: ExtensionShortcuts.Refusal.otherExtension(contexts[0].name)) {
                try ExtensionShortcuts.set(f8, for: "toggle", of: work.id, in: contexts, menu: nil)
            }
            #expect(throws: ExtensionShortcuts.Refusal.needsModifier) {
                try ExtensionShortcuts.set(Shortcuts.Combo(key: String(UnicodeScalar(UInt8(107))), modifiers: NSEvent.ModifierFlags.shift.rawValue),
                                           for: "toggle", of: work.id, in: contexts, menu: nil)
            }
            #expect(ExtensionCenter.performCommand(for: toggle), "a refusal leaves the keys it had")
            #expect(!ExtensionCenter.performCommand(for: try alone(NSF9FunctionKey, 101)))
            #expect(!ExtensionCenter.mayBeCommand(try alone(NSUpArrowFunctionKey, 126)))
            #expect(!ExtensionCenter.mayBeCommand(try alone(107, 40, [])))
            ExtensionShortcuts.reset("read", of: work.id, in: contexts, menu: nil)
            #expect(!ExtensionCenter.performCommand(for: try alone(NSF8FunctionKey, 100)))
            #expect(ExtensionCenter.performCommand(for: try key("R", 15)), "its own keys again")
        }
    }

    /// An extension's question still up as its window closes is answered no, once: nothing goes on waiting for it.
    @Test func aQuestionInAWindowThatClosesIsANo() {
        let content = ExtensionSheet.Content(icon: nil, title: "Allow more?", subtitle: "", heading: "It will be able to",
                                             report: ExtensionReport(requesting: ["tabs"], patterns: [], id: "keys-question"), confirm: "Allow", cancel: "Cancel")
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 600, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 600, height: 500))
        var answers: [Bool] = []
        ExtensionSheet.present(content, over: window.contentView!, onConfirm: { answers.append(true) }, onCancel: { answers.append(false) })
        #expect(ExtensionSheet.isShowing)
        window.close()
        #expect(answers == [false] && !ExtensionSheet.isShowing)
        window.close()
        #expect(answers == [false])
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

    /// A key as a keyboard sends it: `code` is its place, `typed` what it types there, ⇧ counted.
    private func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags, typed: String) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
    }

    /// ⇧⌘2 as a U.S. keyboard types it, "@": refused to an extension while Zigzag's menu writes it as 2.
    @Test func keysWithShiftAndANumberAreRefusedHoweverTheyreWritten() async throws {
        try await clean {
            let id = "keys-shift-\(UUID().uuidString.prefix(6))"
            let (context, folder) = try await makeExtension(id, name: "Shifted")
            defer { try? FileManager.default.removeItem(at: folder) }
            let keys = Shortcuts.spellings(of: try press(19, [.command, .shift], typed: "@"))
            #expect(throws: ExtensionShortcuts.Refusal.zigzag("Capture")) {
                try ExtensionShortcuts.set(keys[0], alsoWritten: Array(keys.dropFirst()), for: "_execute_action", of: id,
                                           in: [("Shifted", context)], menu: MainMenu.build())
            }
            #expect(ExtensionShortcuts.combo(of: try command("_execute_action", in: context)).key == "y")
        }
    }

    /// An extension's ⇧⌘, runs on ⇧⌘, so it keeps the keys and is named. Its ⇧⌘9 never runs where ⇧9 types "(", so
    /// Show Reader can have ⇧⌘9.
    @Test(arguments: [("9", 25, "(", false), ("Comma", 43, "<", true), ("Period", 47, ">", true)] as [(String, UInt16, String, Bool)])
    func onlyKeysAnExtensionRunsOnAreKeptFromAnItem(shipped: String, code: UInt16, typed: String, runs: Bool) async throws {
        try await clean {
            let profile = Profiles.shared.default
            let (context, folder) = try await makeExtension("keys-runs-\(UUID().uuidString.prefix(6))", name: "Shifted", toggleKey: "Ctrl+Shift+" + shipped)
            defer { try? FileManager.default.removeItem(at: folder) }
            let event = try press(code, [.command, .shift], typed: typed)
            #expect((context.command(for: event) != nil) == runs)
            try profile.extensions.debugAdopt(context)
            defer { profile.extensions.unload(context.uniqueIdentifier) }
            try MenuShortcutsTests.changingShortcuts {
                let reader = try #require(Shortcuts.item(for: #selector(BrowserWindowController.toggleReader(_:)))), before = Shortcuts.combo(of: reader)
                let row = ShortcutRow(title: "Show Reader", item: reader)
                row.debugRecord()
                row.debugPress(event)
                if runs {
                    #expect(row.debugField == "Used by “Shifted”")
                    #expect(Shortcuts.combo(of: reader) == before)
                    row.debugPress(try press(53, [], typed: "\u{1b}"))
                } else {
                    #expect(reader.keyEquivalent == "9" && reader.keyEquivalentModifierMask == [.command, .shift])
                }
            }
        }
    }

    /// Keys WebKit has no command on are refused on an extension's row, which says so. ⇧⌘, is given as it runs, "," though
    /// ⇧ types "<".
    @Test func anExtensionsRowTakesOnlyKeysItsCommandCanHave() async throws {
        try await clean {
            let profile = Profiles.shared.default
            let (context, folder) = try await makeExtension("keys-row-\(UUID().uuidString.prefix(6))", name: "Row")
            defer { try? FileManager.default.removeItem(at: folder) }
            try profile.extensions.debugAdopt(context)
            defer { profile.extensions.unload(context.uniqueIdentifier) }
            let settings = SettingsView(pane: .shortcuts)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            settings.debugReadNow()
            let box = try #require(settings.debugExtensionShortcutBoxes.first { $0.headerRow.debugTitle == "Row" })
            let row = try #require(box.content.compactMap { $0 as? ShortcutRow }.first { $0.debugTitle == "Toggle it" })
            let toggle = try command("toggle", in: context), shipped = ExtensionShortcuts.combo(of: toggle)
            row.debugRecord()
            for (event, says) in [
                (try press(44, .command, typed: "/"), "Can’t be used here"),
                (try press(25, [.command, .shift], typed: "("), "Can’t be used here"),
                (try press(51, .command, typed: "\u{7F}"), "Can’t be used here"),
                (try press(41, [.command, .shift], typed: ":"), "Used for “Show Spelling and Grammar”"),
            ] {
                row.debugPress(event)
                #expect(row.debugField == says)
                #expect(ExtensionShortcuts.combo(of: toggle) == shipped)
            }
            let comma = try press(43, [.command, .shift], typed: "<")
            row.debugPress(comma)
            #expect(ExtensionShortcuts.combo(of: toggle) == Shortcuts.Combo(key: ",", modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue))
            #expect(context.command(for: comma)?.id == "toggle")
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
