import AppKit

/// Zigzag › Install Command Line Tool… (#214): links the `zigzag` command in Zigzag.app/Contents/Helpers into
/// ~/.local/bin, which needs no administrator, once you say so. A link into the app, so it updates with Zigzag.
enum CommandLineTool {
    nonisolated enum Outcome: Equatable {
        case installed
        /// Running from the disk image or a translocated copy: a link there would break.
        case appNotInPlace
        /// A file, or a link to something other than a Zigzag, is already there; it's left alone.
        case somethingElseThere
        /// This copy of Zigzag has no command inside it.
        case commandMissing
        case failed(String)
    }

    /// The dev build's command is zigzag-dev, so it never takes the place of Zigzag's own.
    static var linkName: String { (Bundle.main.bundleIdentifier ?? "").hasSuffix(".dev") ? "zigzag-dev" : "zigzag" }
    static var binary: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/zigzag") }
    static var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin", isDirectory: true) }
    /// As people write it, for the sheets.
    static var shownPath: String { "~/.local/bin/" + linkName }

    /// Makes the link. One that already leads to a Zigzag's command (this one, or a copy since moved) is replaced.
    nonisolated static func install(binary: URL, in folder: URL, name: String, appInPlace: Bool) -> Outcome {
        let manager = FileManager.default
        guard appInPlace else { return .appNotInPlace }
        guard manager.isExecutableFile(atPath: binary.path) else { return .commandMissing }
        let link = folder.appendingPathComponent(name)
        if let existing = try? manager.destinationOfSymbolicLink(atPath: link.path) {
            guard existing == binary.path || existing.hasSuffix(".app/Contents/Helpers/zigzag") else { return .somethingElseThere }
            if existing == binary.path { return .installed }
            do { try manager.removeItem(at: link) } catch { return .failed(error.localizedDescription) }
        } else if (try? link.checkResourceIsReachable()) == true {
            return .somethingElseThere
        }
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try manager.createSymbolicLink(atPath: link.path, withDestinationPath: binary.path)
        } catch {
            return .failed(error.localizedDescription)
        }
        return .installed
    }

    /// Asks first, then links and says how it went.
    static func offer(in controller: BrowserWindowController) {
        let host = controller.root.overlay
        ConfirmSheet.show(in: host,
                          title: String(localized: "Install the zigzag command?", comment: "Title of the sheet Zigzag › Install Command Line Tool… shows. zigzag is the command's name, typed in a terminal: keep it as is."),
                          message: String(localized: "Zigzag links it into \(shownPath), so coding agents in your terminal can use your tabs the way AI apps do: only while Let AI apps use Zigzag is on, and only the tabs you allow in Settings › Automation. It updates with Zigzag.",
                                          comment: "Message of the sheet Zigzag › Install Command Line Tool… shows. The placeholder is where the command goes, like ~/.local/bin/zigzag. Let AI apps use Zigzag is a setting's name."),
                          confirmTitle: String(localized: "Install", comment: "Button of the sheet that installs the zigzag command.")) { confirmed in
            guard confirmed else { return }
            let outcome = install(binary: binary, in: folder, name: linkName, appInPlace: !MoveToApplications.needsMove(Bundle.main.bundleURL))
            ConfirmSheet.notice(in: host, title: title(outcome), message: message(outcome))
        }
    }

    static func title(_ outcome: Outcome) -> String {
        switch outcome {
        case .installed: String(localized: "The zigzag command is installed", comment: "Title of the notice after Zigzag › Install Command Line Tool… worked. zigzag is the command's name: keep it as is.")
        case .appNotInPlace: String(localized: "Move Zigzag to Applications first", comment: "Title of the notice when the zigzag command can't be installed because Zigzag runs from its disk image or a download.")
        case .somethingElseThere, .commandMissing, .failed: String(localized: "Couldn’t install the zigzag command", comment: "Title of the notice when Zigzag › Install Command Line Tool… didn't work. zigzag is the command's name: keep it as is.")
        }
    }

    static func message(_ outcome: Outcome) -> String {
        switch outcome {
        case .installed:
            String(localized: "Open a new terminal window and run \(linkName) help. If it isn’t found, add ~/.local/bin to your PATH.",
                   comment: "Message of the notice after the zigzag command was installed. The placeholder is the command, zigzag. PATH is the shell's setting: keep it as is.")
        case .appNotInPlace:
            String(localized: "Zigzag is running from the disk image or a download, so a link to it would break. Move it to Applications, open it from there, and try again.",
                   comment: "Message of the notice when the zigzag command can't be installed because Zigzag runs from its disk image or a download.")
        case .somethingElseThere:
            String(localized: "Something else is already at \(shownPath). Zigzag leaves it as it is.",
                   comment: "Message of the notice when another file already has the zigzag command's place. The placeholder is the place, like ~/.local/bin/zigzag.")
        case .commandMissing:
            String(localized: "This copy of Zigzag doesn’t have the zigzag command. Download Zigzag again, then try once more.",
                   comment: "Message of the notice when the zigzag command can't be installed because it's missing from the app. zigzag is the command's name: keep it as is.")
        case .failed(let reason):
            String(localized: "Zigzag couldn’t make the link: \(reason)", comment: "Message of the notice when linking the zigzag command failed. The placeholder is the system's reason.")
        }
    }
}
