import AppKit

/// Zigzag opened straight from its disk image, or from a download macOS keeps apart (App Translocation), can't
/// update itself: Sparkle has nowhere to put the new version. So once it's open, it offers to move itself into
/// Applications and start again from there. Only release builds ask; a developer's build runs where it's built.
enum MoveToApplications {
    private static let destination = URL(fileURLWithPath: "/Applications/Zigzag.app")

    /// Once a browser window is up (after onboarding, on a first run from the disk image), the question is asked.
    static func offerWhenReady(tries: Int = 60) {
        #if !DEBUG
        guard needsMove(Bundle.main.bundleURL), tries > 0 else { return }
        if WelcomeWindowController.shared == nil, let controller = WindowManager.shared.keyController, controller.window?.isVisible == true {
            offerIfNeeded(in: controller)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { offerWhenReady(tries: tries - 1) }
        }
        #endif
    }

    static func offerIfNeeded(in controller: BrowserWindowController) {
        #if !DEBUG
        let here = Bundle.main.bundleURL
        guard needsMove(here) else { return }
        ConfirmSheet.show(in: controller.root.overlay,
                          title: String(localized: "Move Zigzag to Applications?", comment: "Title of the sheet offering to move the app into the Applications folder."),
                          message: String(localized: "Zigzag is running from the disk image or a download, where it can’t update itself. In Applications, updates install on their own.",
                                          comment: "Message of the sheet offering to move the app into the Applications folder."),
                          confirmTitle: String(localized: "Move to Applications", comment: "Button of the sheet offering to move the app into the Applications folder.")) { confirmed in
            guard confirmed else { return }
            move(from: original(of: here), in: controller)
        }
        #endif
    }

    /// Running from somewhere it can't replace itself: a read-only disk (the disk image) or a translocated copy.
    static func needsMove(_ bundle: URL) -> Bool {
        guard !bundle.path.hasPrefix("/Applications/") else { return false }
        let readOnly = (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
        return readOnly || bundle.path.contains("/AppTranslocation/")
    }

    /// Where a translocated copy really is (the Downloads folder, say), so that's what's moved.
    private static func original(of bundle: URL) -> URL {
        guard bundle.path.contains("/AppTranslocation/"),
              let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
              let symbol = dlsym(security, "SecTranslocateCreateOriginalPathForURL") else { return bundle }
        typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        let find = unsafeBitCast(symbol, to: Original.self)
        return find(bundle as CFURL, nil)?.takeRetainedValue() as URL? ?? bundle
    }

    /// Whether `copy` is fully validly signed and meets `app`'s designated requirement.
    nonisolated static func isSigned(like app: URL, _ copy: URL) -> Bool {
        var appCode: SecStaticCode?, copyCode: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &appCode) == errSecSuccess, let appCode,
              SecCodeCopyDesignatedRequirement(appCode, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(copy as CFURL, [], &copyCode) == errSecSuccess, let copyCode else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(copyCode, flags, requirement) == errSecSuccess
    }

    /// Copies `source` to `destination`. The copy is made and verified apart on the same disk, then the Zigzag already in
    /// place is set aside there for it, and goes to the Trash last. A move that fails puts that one back.
    nonisolated static func place(_ source: URL, at destination: URL, verify: (URL) -> Bool,
                                  trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        let manager = FileManager.default
        func newFolder() throws -> URL {
            try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                            appropriateFor: destination.deletingLastPathComponent(), create: true)
        }
        let folder = try newFolder()
        defer { try? manager.removeItem(at: folder) }
        let copy = folder.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        try manager.copyItem(at: source, to: copy)
        guard verify(copy) else { throw PreviousApp.Failure.notSigned }
        guard manager.fileExists(atPath: destination.path) else { return try manager.moveItem(at: copy, to: destination) }
        // rmdir takes only an empty folder, so the old app is never deleted with it.
        let aside = try newFolder()
        defer { rmdir(aside.path) }
        let old = aside.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        try manager.moveItem(at: destination, to: old)
        do {
            try manager.moveItem(at: copy, to: destination)
            try trash(old)
        } catch {
            try? manager.moveItem(at: destination, to: copy)
            try? manager.moveItem(at: old, to: destination)
            throw error
        }
    }

    private static func move(from source: URL, in controller: BrowserWindowController) {
        do {
            try place(source, at: destination) { isSigned(like: Bundle.main.bundleURL, $0) }
        } catch {
            Toast.show(SaveFailure.message(String(localized: "Couldn’t move Zigzag to Applications", comment: "Toast when moving the app into Applications fails."), error), symbol: "exclamationmark.triangle",
                       duration: 6, in: controller)
            return
        }
        // Removes quarantine, which Finder would do on a move; the signature was already checked above.
        let clear = Process()
        clear.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        clear.arguments = ["-dr", "com.apple.quarantine", destination.path]
        try? clear.run()
        clear.waitUntilExit()
        // A download, not a disk image: the old copy goes, so there's only one Zigzag.
        if !((try? source.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? true) {
            try? FileManager.default.trashItem(at: source, resultingItemURL: nil)
        }
        UpdateBackup.relaunch(at: destination)
    }
}
