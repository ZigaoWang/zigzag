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
        try await vault.save(origin: site(host), username: username, password: SecretString(password ?? "Long-Password-\(host)"), notes: notes)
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

    // MARK: Deleting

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
