import AppKit

/// Where downloads go, as one menu shared by Settings and the downloads panel, so the two always agree: Downloads and
/// the folder you picked, each with its Finder icon, Ask Each Time, then Choose Folder… after a line, as Safari has it.
enum DownloadPlace {
    enum Choice: Equatable { case downloads, folder(URL), ask }

    static var downloads: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    /// Downloads, the picked folder when it isn't Downloads, and Ask Each Time.
    static var choices: [Choice] {
        let folder = DownloadManager.folder
        let picked = folder.standardizedFileURL != downloads.standardizedFileURL
        return [.downloads] + (picked ? [.folder(folder)] : []) + [.ask]
    }

    /// The choice in use, in `choices`.
    static var chosenIndex: Int {
        let all = choices
        if DownloadManager.asksWhereToSave { return all.count - 1 }
        return all.count > 2 ? 1 : 0
    }

    static var chooseTitle: String {
        String(localized: "Choose Folder…", comment: "Choice in the menu of where downloads go, in Settings and the downloads panel.")
    }

    static func title(_ choice: Choice) -> String {
        switch choice {
        case .downloads: shown(downloads).name
        case .folder(let url): shown(url).name
        case .ask: String(localized: "Ask Each Time", comment: "Choice in the menu of where downloads go, in Settings and the downloads panel.")
        }
    }

    /// A folder's Finder icon; none for Ask Each Time.
    static func image(_ choice: Choice) -> NSImage? {
        switch choice {
        case .downloads: shown(downloads).icon
        case .folder(let url): shown(url).icon
        case .ask: nil
        }
    }

    static func configure(_ button: DropdownButton) {
        button.options = choices.map { DropdownButton.Option(title: title($0), image: image($0)) }
        button.actions = [DropdownButton.Action(title: chooseTitle, symbol: nil) { [weak button] in chooseFolder(in: button?.window) }]
        button.selectedIndex = chosenIndex
    }

    /// Applies a pick from `choices`. Every menu showing the choice is updated.
    static func pick(_ index: Int) {
        let all = choices
        guard all.indices.contains(index) else { return }
        switch all[index] {
        case .downloads:
            DownloadManager.folder = downloads
            DownloadManager.asksWhereToSave = false
        case .folder: DownloadManager.asksWhereToSave = false
        case .ask: DownloadManager.asksWhereToSave = true
        }
        changed.send(())
    }

    /// Asks for a folder, on `window` as a sheet, and saves there from then on.
    static func chooseFolder(in window: NSWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Choose", comment: "Button of the panel that picks the downloads folder.")
        panel.message = String(localized: "Choose where downloads are saved.", comment: "Message of the panel that picks the downloads folder.")
        panel.directoryURL = DownloadManager.folder
        panel.choose(on: window) { url in
            if let url {
                DownloadManager.folder = url
                DownloadManager.asksWhereToSave = false
            }
            changed.send(())
        }
    }

    @MainActor static let changed = Signal<Void>()

    /// A folder's name and icon as Finder shows them, asked of Launch Services once per folder, not at every refresh.
    static func shown(_ folder: URL) -> (name: String, icon: NSImage) {
        if let known = shownFolders[folder.path] { return known }
        let icon = NSWorkspace.shared.icon(forFile: folder.path)
        icon.size = NSSize(width: DropdownButton.iconSide, height: DropdownButton.iconSide)
        let name = FileManager.default.displayName(atPath: folder.path)
        shownFolders[folder.path] = (name, icon)
        lookups += 1
        return (name, icon)
    }

    private static var shownFolders: [String: (name: String, icon: NSImage)] = [:]
    /// How many times Launch Services was asked, for tests.
    private(set) static var lookups = 0
}

extension NSOpenPanel {
    /// A sheet on `window`, so other windows stay usable; on its own without one. `done` gets the pick, or nil.
    func choose(on window: NSWindow?, _ done: @escaping @MainActor (URL?) -> Void) {
        guard let window else { done(runModal() == .OK ? url : nil); return }
        beginSheetModal(for: window) { [self] response in
            MainActor.assumeIsolated { done(response == .OK ? url : nil) }
        }
    }
}
