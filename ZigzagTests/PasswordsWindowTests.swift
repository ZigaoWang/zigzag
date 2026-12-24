import AppKit
import Testing
@testable import Zigzag

/// The Passwords window on a vault held in memory, never the keychain, in a window that's never shown.
@MainActor @Suite(.serialized) struct PasswordsWindowTests {
    private let vault = PasswordStore(label: "Zigzag Test memory", synchronizable: false)

    private static let icon = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:])

    /// `host`'s address, its icon already here so that no one is asked for it.
    private func site(_ host: String) throws -> Origin {
        FaviconStore.shared.take(host, own: Self.icon, standIn: nil)
        return try #require(Origin(URL(string: "https://\(host)")))
    }

    @discardableResult
    private func save(_ host: String, _ username: String = "sam", password: String? = nil, notes: String = "") async throws -> Credential {
        try await vault.save(origin: site(host), username: username, password: SecretString(password ?? "Correct-Horse-\(host)"), notes: notes)
    }

    /// The window with its list open, as after Touch ID.
    private func open() -> (NSWindow, PasswordsView) {
        let view = PasswordsView(frame: NSRect(x: 0, y: 0, width: 1040, height: 640), vault: vault)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.debugShow("open")
        return (window, view)
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    private func rows(_ view: PasswordsView) -> [InteractiveView] {
        view.selfAndDescendants(of: InteractiveView.self).filter { $0.accessibilityRole() == .row }
    }

    /// Waits for the list to have exactly these rows, each as VoiceOver says it.
    private func expect(_ names: [String], in view: PasswordsView, sourceLocation: SourceLocation = #_sourceLocation) async {
        _ = await until { rows(view).map { $0.accessibilityLabel() } == names }
        #expect(rows(view).map { $0.accessibilityLabel() } == names, sourceLocation: sourceLocation)
        view.layoutSubtreeIfNeeded()
    }

    private func chosen(in view: PasswordsView) -> String? { rows(view).first(where: \.isSelected)?.accessibilityLabel() }

    private func button(_ title: String, in view: NSView) throws -> PillButton {
        try #require(view.selfAndDescendants(of: PillButton.self).first { $0.title == title && !$0.isHiddenOrHasHiddenAncestor }, "no \(title) button")
    }

    private func press(_ title: String, in view: NSView) throws {
        #expect(try button(title, in: view).accessibilityPerformPress())
    }

    private func toast(in view: PasswordsView) -> ToastView? {
        view.subviews.lazy.compactMap { $0 as? ToastView }.first { !$0.dismissing }
    }

    // MARK: Keeping up with the vault

    /// An unlock lasts 15 minutes; a window left open longer goes on following the vault (#1057).
    @Test func theListKeepsUpAfterTheUnlockRanOut() async throws {
        try await save("a.test")
        let (window, view) = open()
        defer { window.close() }
        await expect(["a.test, sam"], in: view)
        PasswordAuthentication.lock()
        try await save("b.test")
        await expect(["a.test, sam", "b.test, sam"], in: view)
    }

    @Test func aSiteYouChooseNeverForIsListedAtOnce() async throws {
        let (window, view) = open()
        defer { window.close() }
        view.debugShow("never")
        let origin = try site("a.test")
        await vault.setNeverSave(true, on: origin)
        await expect(["a.test, Never offer to save"], in: view)
        try press("Allow Saving", in: view)
        await expect([], in: view)
        let isNever = await vault.neverSaves(on: origin)
        #expect(!isNever)
    }

    /// Being used leaves a shown password shown; changed, it isn't the one on screen anymore (#1057).
    @Test func aShownPasswordGoesBackToDotsOnceItChanges() async throws {
        var changed = try await save("a.test", password: "Long-Password-1")
        let (window, view) = open()
        defer { window.close() }
        await expect(["a.test, sam"], in: view)
        PasswordAuthentication.unlockForTesting()
        view.debugShow("reveal")
        _ = await until { shown(in: view).contains("Long-Password-1") }
        PasswordAuthentication.lock()
        try await vault.markUsed(changed.id)
        try await save("b.test")
        await expect(["a.test, sam", "b.test, sam"], in: view)
        #expect(shown(in: view).contains("Long-Password-1"))
        changed.modified = Date()
        try await vault.update(changed, password: SecretString("Long-Password-2"))
        _ = await until { !shown(in: view).contains("Long-Password-1") }
        #expect(!shown(in: view).contains { $0.hasPrefix("Long-Password") })
    }

    /// What the chosen login's rows say.
    private func shown(in view: PasswordsView) -> [String] {
        view.selfAndDescendants(of: FormGroup.self).flatMap { $0.selfAndDescendants(of: Label.self) }.map(\.stringValue)
    }

    /// The names beside a login's fields fit in every language (#1057).
    @Test(.enabled(if: PseudoLocale.language == nil && !PseudoLocale.forTheRun),
          arguments: ["en", "de", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "zh-Hans", "zh-Hant"])
    func theFieldNamesFit(language: String) async throws {
        try await save("a.test", notes: "note")
        PseudoLocale.install()
        let (window, view) = PseudoLocale.$speaking.withValue(language) { open() }
        defer { window.close() }
        _ = await until { !rows(view).isEmpty }
        view.layoutSubtreeIfNeeded()
        let names = PseudoLocale.$speaking.withValue(language) {
            [String(localized: "Website"), String(localized: "Username"), String(localized: "Password"), String(localized: "Notes")]
        }
        let labels = view.selfAndDescendants(of: FormGroup.self).flatMap { $0.selfAndDescendants(of: Label.self) }.filter { names.contains($0.stringValue) }
        #expect(labels.map(\.stringValue) == names)
        for label in labels { #expect(label.fitsOneLine(label.frame.width), "\(label.stringValue) in \(label.frame.width)") }
        #expect(Set(labels.map(\.frame.width)).count == 1)
    }

    // MARK: Site icons

    /// An icon that arrives shows in its row and beside it, and one far down the list isn't asked for until it's
    /// scrolled to (#1057).
    @Test func iconsShowAsTheyArriveAndOnlyForRowsInView() async throws {
        let server = try await ProxyTunnelTests.PacServer(script: "", failing: 0)
        defer { server.stop() }
        let address = try #require(URL(string: "http://127.0.0.1:\(server.port)")), origin = try #require(Origin(address))
        defer {
            FaviconStore.finishWriting()
            for key in FaviconStore.shared.keys(for: address) { try? FileManager.default.removeItem(at: FaviconStore.files(forKey: key).own) }
        }
        // These sort before 127.0.0.1, whose row is then the last.
        for number in 10..<40 { try await save("1.site\(number).test") }
        try await vault.save(origin: origin, username: "sam", password: SecretString("Long-Password-1"))
        let (window, view) = open()
        defer { window.close() }
        _ = await until { rows(view).count == 31 }
        view.layoutSubtreeIfNeeded()
        let last = try #require(rows(view).last)
        #expect(last.accessibilityLabel() == "127.0.0.1, sam")
        try await Task.sleep(for: .milliseconds(500))
        #expect(server.requests == 0)
        last.scrollToVisible(last.bounds)
        let asked = await until { server.requests > 0 }
        #expect(asked)
        view.debugShow("row 30")
        let icon = try #require(last.selfAndDescendants(of: FaviconView.self).first)
        let beside = try #require(view.selfAndDescendants(of: FaviconView.self).last)
        #expect(beside !== icon)
        let green = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { NSColor.green.setFill(); $0.fill(); return true }
        FaviconStore.shared.remember(green, for: address)
        let arrived = try #require(FaviconStore.shared.cachedIcon(for: address))
        #expect(icon.image === arrived && beside.image === arrived)
    }

    // MARK: Searching

    /// A search takes rows out and puts them back; only a login that changed gets a new one (#1057).
    @Test func searchingKeepsTheRowsAlreadyMade() async throws {
        try await save("a.test")
        var changed = try await save("b.test")
        try await save("c.test")
        let (window, view) = open()
        defer { window.close() }
        await expect(["a.test, sam", "b.test, sam", "c.test, sam"], in: view)
        let made = rows(view)
        try #require(made.count == 3)
        view.search(for: "b.t")
        #expect(rows(view).elementsEqual([made[1]], by: ===))
        view.search(for: "")
        #expect(rows(view).elementsEqual(made, by: ===))
        changed.username = "bob"
        try await vault.update(changed)
        await expect(["a.test, sam", "b.test, bob", "c.test, sam"], in: view)
        let now = rows(view)
        try #require(now.count == 3)
        #expect(now[0] === made[0] && now[1] !== made[1] && now[2] === made[2])
    }

    /// ⌘F goes to the search, and Esc clears one that found nothing (#1057).
    @Test func findGoesToTheSearchAndEscClearsIt() async throws {
        try await save("a.test")
        let (window, view) = open()
        defer { window.close() }
        await expect(["a.test, sam"], in: view)
        let controller = PasswordsWindowController(window: window)
        let find = NSMenuItem(title: "Find…", action: #selector(PasswordsWindowController.showFindBar(_:)), keyEquivalent: "")
        let search = try #require(view.selfAndDescendants(of: FilledField.self).first).field
        #expect(controller.validateMenuItem(find))
        controller.showFindBar(nil)
        #expect(search.currentEditor() != nil)
        view.search(for: "nowhere")
        #expect(rows(view).isEmpty)
        #expect(view.control(search, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(search.stringValue.isEmpty && rows(view).count == 1)
        view.debugShow("lock")
        #expect(!controller.validateMenuItem(find))
    }

    // MARK: Editing

    /// The window with `credential` chosen and its fields open.
    private func openEditing(_ credential: Credential) async throws -> (NSWindow, PasswordsView) {
        let (window, view) = open()
        let name = "\(credential.origin.displayName), \(credential.shownUsername)"
        _ = await until { rows(view).contains { $0.accessibilityLabel() == name } }
        let index = try #require(rows(view).firstIndex { $0.accessibilityLabel() == name })
        view.debugShow("row \(index)")
        try await beginEditing(in: view)
        return (window, view)
    }

    private func beginEditing(in view: PasswordsView) async throws {
        // Stands in for Touch ID, which a test never asks for.
        PasswordAuthentication.unlockForTesting()
        view.debugShow("edit")
        _ = await until { !fields(view).isEmpty }
        PasswordAuthentication.lock()
        view.layoutSubtreeIfNeeded()
        try #require(fields(view).count == 3)
    }

    /// The username, password and notes fields of the login being edited.
    private func fields(_ view: PasswordsView) -> [NSTextField] {
        view.selfAndDescendants(of: FormGroup.self).flatMap { $0.selfAndDescendants(of: FilledField.self) }.map(\.field)
    }

    /// A sign-in in a browser window marks its login as used, and the window reads the vault again (#1057).
    @Test func theCursorStaysInTheFieldWhileTheListUpdates() async throws {
        let edited = try await save("a.test")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        let notes = fields(view)[2]
        #expect(window.makeFirstResponder(notes))
        let editor = try #require(notes.currentEditor() as? NSTextView)
        editor.insertText("half a no", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await vault.markUsed(edited.id)
        try await save("b.test")
        await expect(["a.test, sam", "b.test, sam"], in: view)
        #expect(notes.currentEditor() === editor && window.firstResponder === editor)
        #expect(notes.stringValue == "half a no")
        // Copy and Show Password stay out of the fields' way; Open Website is beside no field.
        let buttons = view.selfAndDescendants(of: FormGroup.self).flatMap { $0.selfAndDescendants(of: IconButton.self) }
        #expect(buttons.filter { !$0.isHiddenOrHasHiddenAncestor }.count == 1)
    }

    /// Trying again could never work: another login has that username (#1057).
    @Test func aUsernameTheSiteAlreadyHasSaysSo() async throws {
        try await save("a.test", "sam")
        let edited = try await save("a.test", "bob")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        fields(view)[0].stringValue = "sam"
        try press("Save", in: view)
        _ = await until { toast(in: view) != nil }
        #expect(toast(in: view)?.label.stringValue == String(localized: "This site already has a saved password for that username."))
        #expect(fields(view).count == 3)
        let names = try await vault.all().map(\.username).sorted()
        #expect(names == ["bob", "sam"])
    }

    /// Only a password you changed is written; one a page updated since the fields opened stays (#1057).
    @Test func savingANoteKeepsAPasswordUpdatedMeanwhile() async throws {
        let edited = try await save("a.test", password: "Correct-Horse-1")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        try await vault.update(edited, password: SecretString("Correct-Horse-2"))
        fields(view)[2].stringValue = "a note"
        try press("Save", in: view)
        _ = await until { fields(view).isEmpty }
        let notes = try await vault.all().map(\.notes)
        #expect(notes == ["a note"])
        let kept = try await vault.password(for: edited.id)
        #expect(kept.matches(SecretString("Correct-Horse-2")))
        _ = await until { shown(in: view).contains("a note") }
        try await beginEditing(in: view)
        fields(view)[1].stringValue = "Correct-Horse-3"
        try press("Save", in: view)
        _ = await until { fields(view).isEmpty }
        let changed = try await vault.password(for: edited.id)
        #expect(changed.matches(SecretString("Correct-Horse-3")))
    }

    private func question(in view: PasswordsView) throws -> ConfirmSheet {
        try #require(view.subviews.lazy.compactMap { $0 as? ConfirmSheet }.last, "no question")
    }

    /// Another login, or a search that leaves this one out, doesn't throw away what was typed (#1057).
    @Test func leavingUnsavedChangesAsksFirst() async throws {
        let edited = try await save("a.test")
        try await save("b.test")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        // Nothing changed: it goes on as before.
        view.debugShow("row 1")
        #expect(chosen(in: view) == "b.test, sam" && fields(view).isEmpty)
        #expect(!view.subviews.contains { $0 is ConfirmSheet })
        view.debugShow("row 0")
        try await beginEditing(in: view)
        fields(view)[2].stringValue = "a note"
        view.search(for: "b.t")
        #expect(rows(view).count == 1 && chosen(in: view) == nil)
        try #require(fields(view).count == 3)
        #expect(fields(view)[2].stringValue == "a note")
        view.debugShow("row 0")
        let asked = try question(in: view)
        asked.debugCancel()
        asked.removeFromSuperview()
        #expect(chosen(in: view) == nil && fields(view).last?.stringValue == "a note")
        view.debugShow("row 0")
        try question(in: view).debugConfirm()
        _ = await until { chosen(in: view) == "b.test, sam" }
        #expect(chosen(in: view) == "b.test, sam" && fields(view).isEmpty)
        let saved = try await vault.all().first { $0.id == edited.id }
        #expect(saved?.notes == "a note")
    }

    /// It says so beside the fields, not over them (#1057).
    @Test func aSearchThatFindsNothingLeavesTheFieldsInView() async throws {
        let edited = try await save("a.test")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        let notes = fields(view)[2]
        notes.stringValue = "a note"
        view.search(for: "nowhere")
        view.layoutSubtreeIfNeeded()
        #expect(rows(view).isEmpty && notes.stringValue == "a note")
        let middle = notes.convert(NSPoint(x: notes.bounds.midX, y: notes.bounds.midY), to: view.superview)
        #expect(view.hitTest(middle)?.isDescendant(of: notes) == true)
        view.search(for: "")
        #expect(chosen(in: view) == "a.test, sam" && fields(view).last?.stringValue == "a note")
        view.search(for: "nowhere")
        try press("Cancel", in: view)
        let edit = try #require(view.selfAndDescendants(of: PillButton.self).first { $0.title == "Edit" })
        #expect(edit.isHiddenOrHasHiddenAncestor)
    }

    /// The login a search left out gives way to what it found, and a press meant for it deletes nothing (#1057).
    @Test(arguments: ["Save", "Cancel"]) func theSearchTakesOverOnceTheEditIsOver(ending: String) async throws {
        let edited = try await save("a.test")
        try await save("b.test")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        fields(view)[2].stringValue = "a note"
        view.search(for: "b.t")
        let start = Date()
        try press(ending, in: view)
        _ = await until { chosen(in: view) == "b.test, sam" }
        #expect(chosen(in: view) == "b.test, sam" && fields(view).isEmpty)
        // Left out when the Mac was too busy to get here within the half second.
        if Date().timeIntervalSince(start) < 0.5 { try press("Delete", in: view) }
        try await Task.sleep(for: .milliseconds(600))
        let kept = try await vault.all().count
        #expect(kept == 2)
    }

    @Test func closingWithUnsavedChangesAsksFirst() async throws {
        let edited = try await save("a.test")
        let (window, view) = try await openEditing(edited)
        let controller = PasswordsWindowController(window: window)
        window.delegate = controller
        PasswordsWindowController.shared = controller
        defer { window.close() }
        #expect(controller.windowShouldClose(window))
        fields(view)[0].stringValue = "bob"
        #expect(!controller.windowShouldClose(window))
        // The red light again, the question still up: it's asked once.
        #expect(!controller.windowShouldClose(window))
        #expect(view.subviews.filter { $0 is ConfirmSheet }.count == 1)
        try question(in: view).debugAlternate()
        #expect(PasswordsWindowController.shared == nil)
        let names = try await vault.all().map(\.username)
        #expect(names == ["sam"])
    }

    @Test func lockingDropsTheEditAndItsQuestion() async throws {
        let edited = try await save("a.test")
        try await save("b.test")
        let (window, view) = try await openEditing(edited)
        defer { window.close() }
        fields(view)[0].stringValue = "bob"
        view.debugShow("row 1")
        let asked = try question(in: view)
        view.debugShow("lock")
        #expect(fields(view).isEmpty)
        // On its way out, it takes no more clicks.
        #expect(asked.hitTest(NSPoint(x: asked.frame.midX, y: asked.frame.midY)) == nil)
    }

    // MARK: Deleting

    /// The next login is chosen, and a press meant for the one before doesn't delete it (#1057).
    @Test func deletingGoesOnToTheNextLogin() async throws {
        for host in ["a.test", "b.test", "c.test", "d.test"] { try await save(host) }
        let (window, view) = open()
        defer { window.close() }
        await expect(["a.test, sam", "b.test, sam", "c.test, sam", "d.test, sam"], in: view)
        view.debugShow("row 1")
        let start = Date()
        try press("Delete", in: view)
        try press("Delete", in: view)
        await expect(["a.test, sam", "c.test, sam", "d.test, sam"], in: view)
        #expect(chosen(in: view) == "c.test, sam")
        // Left out when the Mac was too busy to get here within the half second.
        if Date().timeIntervalSince(start) < 0.5 { try press("Delete", in: view) }
        try await Task.sleep(for: .milliseconds(600))
        await expect(["a.test, sam", "c.test, sam", "d.test, sam"], in: view)
        #expect(toast(in: view)?.actionButton.isHidden == false)
        try press("Delete", in: view)
        await expect(["a.test, sam", "d.test, sam"], in: view)
        #expect(chosen(in: view) == "d.test, sam")
        try await Task.sleep(for: .milliseconds(600))
        try press("Delete", in: view)
        await expect(["a.test, sam"], in: view)
        #expect(chosen(in: view) == "a.test, sam")
    }

    @Test func allowingASiteGoesOnToTheNextOne() async throws {
        for origin in [try site("a.test"), try site("b.test"), try site("c.test")] { await vault.setNeverSave(true, on: origin) }
        let (window, view) = open()
        defer { window.close() }
        view.debugShow("never")
        let all = ["a.test", "b.test", "c.test"].map { $0 + ", Never offer to save" }
        await expect(all, in: view)
        view.debugShow("row 1")
        try press("Allow Saving", in: view)
        await expect([all[0], all[2]], in: view)
        #expect(chosen(in: view) == all[2])
    }

    @Test func aPasswordThatIsntWeakAnymoreGivesWayToTheNext() async throws {
        try await save("a.test", password: "abc")
        var changed = try await save("b.test", password: "abcd")
        try await save("c.test", password: "abcde")
        let (window, view) = open()
        defer { window.close() }
        await expect(["a.test, sam", "b.test, sam", "c.test, sam"], in: view)
        view.debugShow("weak")
        view.debugShow("row 1")
        changed.modified = Date()
        try await vault.update(changed, password: SecretString("Correct-Horse-b.test"))
        await expect(["a.test, sam", "c.test, sam"], in: view)
        #expect(chosen(in: view) == "c.test, sam")
    }

    @Test func undoPutsADeletedLoginBackAsItWas() async throws {
        let origin = try site("a.test")
        try await save("a.test", "", password: "Plain-Password-1")
        let pending = try await vault.saveGenerated(origin: origin, for: "sam", password: SecretString("Strong-Password-1"))
        let (window, view) = open()
        defer { window.close() }
        let generated = "a.test, " + pending.shownUsername
        _ = await until { rows(view).count == 2 }
        let index = try #require(rows(view).firstIndex { $0.accessibilityLabel() == generated })
        view.debugShow("row \(index)")
        try press("Delete", in: view)
        _ = await until { rows(view).count == 1 && toast(in: view) != nil }
        // Undo takes no click in its first half second.
        try await Task.sleep(for: .milliseconds(600))
        let undo = try #require(toast(in: view)).actionButton
        #expect(undo.accessibilityPerformPress())
        _ = await until { rows(view).count == 2 }
        let back = try #require(try await vault.all().first { $0.id == pending.id })
        #expect(back.isPendingGenerated && back.generatedFor == "sam" && back.modified == pending.modified)
        let kept = try await vault.credentials(for: origin).count
        #expect(kept == 2)
    }
}
