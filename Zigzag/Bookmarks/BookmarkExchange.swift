import AppKit
import UniformTypeIdentifiers

/// Bookmarks in and out (#630): from the browsers on this Mac or an HTML bookmarks file, and out as one. Read and
/// merged off the main thread, so ten thousand of them never stall a window.
@MainActor
enum BookmarkExchange {
    static var importTitle: String { String(localized: "Import Bookmarks…", comment: "Bookmarks menu item, and an item in the Bookmarks page's ⋯ menu: brings bookmarks over from another browser or a file.") }
    static var exportTitle: String { String(localized: "Export Bookmarks…", comment: "Bookmarks menu item, and an item in the Bookmarks page's ⋯ menu: saves the bookmarks as an HTML file other browsers import.") }

    /// A bookmark coming in, with the folders it was in and whether it was in its browser's bookmarks bar.
    nonisolated struct Incoming: Sendable, Equatable {
        var url: URL
        var title: String
        var folders: [String] = []
        var onBar = false

        init(url: URL, title: String, folders: [String] = [], onBar: Bool = false) {
            self.url = url; self.title = title; self.folders = folders; self.onBar = onBar
        }

        init(_ bookmark: ImportBatch.Bookmark) {
            self.init(url: bookmark.url, title: bookmark.title, folders: bookmark.folders, onBar: bookmark.onBar)
        }
    }

    /// What an import added to the bookmarks: the pages, and the folders it made for them, in the order added.
    nonisolated struct Added: Sendable, Equatable {
        var pages: [UUID] = []
        var folders: [UUID] = []
        /// How many bookmarks (not folders) came.
        var count: Int { pages.count }
        var isEmpty: Bool { pages.isEmpty && folders.isEmpty }
    }

    // MARK: Merging

    /// `incoming` added to `tree`: a browser's bar into the Bookmarks Bar, the rest into Other Bookmarks, each in its
    /// folders (made where they aren't yet). One already in the same folder isn't added again. Only web addresses come
    /// in, as `BookmarkAddress.canBookmark` has it, whatever a source hands over. How many came.
    @discardableResult
    nonisolated static func merge(_ incoming: [Incoming], into tree: inout BookmarkTree) -> Int {
        mergeAdded(incoming, into: &tree).pages.count
    }

    /// `merge`, also naming every page and folder it added, in the order it added them.
    nonisolated static func mergeAdded(_ incoming: [Incoming], into tree: inout BookmarkTree) -> Added {
        var folders: [String: UUID] = [:]
        var known: [UUID: Set<String>] = [:]
        var added = Added()
        func folder(_ path: [String], under root: UUID) -> UUID {
            var at = root
            for name in path {
                let key = at.uuidString + "/" + name
                if let found = folders[key] { at = found; continue }
                if let existing = tree.children(of: at).first(where: { $0.isFolder && $0.title == name }) {
                    folders[key] = existing.id
                    at = existing.id
                    continue
                }
                let made = BookmarkItem.folder(name)
                guard let id = tree.add(made, to: at) else { continue }
                added.folders.append(id)
                folders[key] = id
                at = id
            }
            return at
        }
        for page in incoming {
            // The sources already keep to web addresses; this guard keeps a new one from making a `javascript:` or
            // `file:` bookmark the page would later open.
            guard BookmarkAddress.canBookmark(page.url) else { continue }
            let target = folder(Array(page.folders.prefix(32)), under: page.onBar ? tree.bar : tree.other)
            if known[target] == nil {
                known[target] = Set(tree.children(of: target).compactMap { $0.url.map(BookmarkAddress.keyWithFragment) })
            }
            let key = BookmarkAddress.keyWithFragment(page.url)
            guard known[target]?.insert(key).inserted == true else { continue }
            if let id = tree.add(.page(page.url, title: page.title), to: target) {
                added.pages.append(id)
            }
        }
        return added
    }

    /// A backup's bookmarks and folders added to `tree` where they aren't yet, with their names, dates and order, empty
    /// folders too. A folder is the one it was, wherever it is now, or else one of its name in the same folder; a
    /// bookmark that's still here, or whose address is in its folder, isn't added again.
    nonisolated static func mergeAdded(_ backup: BookmarkTree, into tree: inout BookmarkTree) -> Added {
        var added = Added()
        // Folders as a stack, not by recursion: a chain thousands deep would run out of stack (#941).
        var folders = [(from: backup.bar, to: tree.bar), (from: backup.other, to: tree.other)]
        while let (from, to) = folders.popLast() {
            let here = tree.children(of: to)
            let known = Set(here.compactMap { $0.url.map(BookmarkAddress.keyWithFragment) })
            var named = Dictionary(grouping: here.reversed().filter { $0.isFolder && backup[$0.id] == nil }, by: \.title)
            for item in backup.children(of: from) {
                let same = tree[item.id]
                var copy = item
                if same != nil { copy.id = UUID() }
                if let url = item.url {
                    let key = BookmarkAddress.keyWithFragment(url)
                    guard !known.contains(key), same?.url.map(BookmarkAddress.keyWithFragment) != key else { continue }
                    if let id = tree.add(copy, to: to) { added.pages.append(id) }
                } else if item.isFolder {
                    if let folder = same?.isFolder == true ? item.id : named[item.title]?.popLast()?.id {
                        folders.append((item.id, folder))
                        continue
                    }
                    copy.children = []
                    guard let id = tree.add(copy, to: to) else { continue }
                    added.folders.append(id)
                    folders.append((item.id, id))
                }
            }
        }
        return added
    }

    // MARK: Where from

    /// A place bookmarks come from: a browser on this Mac (`ImportCoordinator`'s), or a file.
    struct Source {
        let name: String
        let kind: ImportCoordinator.Kind
        var bundleID: String? = nil
        var isArc: Bool { if case .chromium(let browser) = kind { browser.name == "Arc" } else { false } }
    }

    /// The browsers on this Mac with bookmarks, as the Import window finds them.
    static func sources() -> [Source] {
        ImportCoordinator.detectedSources().filter { $0.offers.contains(.bookmarks) }.map { Source(name: $0.name, kind: $0.kind, bundleID: $0.bundleID) }
    }

    /// Your other profiles, after the browsers in Import Bookmarks…; none with only one.
    static func otherProfiles(than profile: UUID, in directory: ProfileDirectory = Library.shared.directory) -> [Source] {
        ImportCoordinator.profileSources(in: directory).filter { $0.kind != .profile(profile) }.map { Source(name: $0.name, kind: $0.kind) }
    }

    /// What a source holds, read off the main thread; Arc's sidebar is read as Arc keeps it.
    nonisolated static func read(_ kind: ImportCoordinator.Kind) -> (pages: [Incoming], problems: [ImportProblem]) {
        let batch: ImportBatch
        switch kind {
        case .chromium(let browser): batch = ChromiumImporter.read(browser, [.bookmarks])
        case .firefox(let browser): batch = FirefoxImporter.read(browser, [.bookmarks])
        case .safari: batch = SafariImporter.read([.bookmarks])
        case .orion(let browser): batch = OrionImporter.read(browser, [.bookmarks])
        case .file(let url):
            batch = url.pathExtension.lowercased() == "zip" ? SafariImporter.readExport(url) : BookmarksHTML.read(url)
        // Read from its store by `pages(ofProfile:)`.
        case .profile: batch = ImportBatch()
        }
        return (batch.bookmarks.map(Incoming.init), batch.problems)
    }

    /// A profile's bookmarks as they come in: the Bookmarks Bar's onto the bar, the rest into Other Bookmarks, each
    /// in its folders. Only read, never changed.
    static func pages(ofProfile id: UUID) async -> [Incoming] {
        let store = BookmarkStore.shared
        await withCheckedContinuation { done in store.whenLoaded { done.resume() } }
        let tree = store.tree(id)
        return await Task.detached(priority: .userInitiated) { pages(of: tree) }.value
    }

    nonisolated static func pages(of tree: BookmarkTree) -> [Incoming] {
        var pages: [Incoming] = []
        for (root, onBar) in [(tree.bar, true), (tree.other, false)] {
            var path: [String] = []
            for (depth, item) in outline(tree.children(of: root), in: tree) {
                path = Array(path.prefix(depth))
                if let url = item.url { pages.append(Incoming(url: url, title: item.title, folders: path, onBar: onBar)) }
                else { path.append(item.title) }
            }
        }
        return pages
    }

    /// Arc's spaces as folders named after them, their pinned pages and folders inside as its sidebar has them, and
    /// its favorites in an Arc Favorites folder.
    static func arcPages(_ sidebar: ArcImporter.Sidebar) -> [Incoming] {
        var pages: [Incoming] = []
        func walk(_ nodes: [BookmarksExport.Node], _ path: [String]) {
            for node in nodes {
                switch node {
                case .page(let title, let url): pages.append(Incoming(url: url, title: title, folders: path))
                case .folder(let name, let children): walk(children, path + [name])
                }
            }
        }
        if !sidebar.favorites.isEmpty {
            let favorites = String(localized: "Arc Favorites", comment: "Folder that Arc's favorites come into when bookmarks are imported from Arc. Arc is a browser's name.")
            pages += sidebar.favorites.map { Incoming(url: $0.url, title: $0.title, folders: [favorites]) }
        }
        for space in sidebar.spaces { walk(BookmarksExport.pinned(space), [space.name]) }
        return pages
    }

    // MARK: Importing

    /// Bookmarks › Import Bookmarks…: a sheet with the browsers to bring them from, and an HTML file.
    static func askToImport(in controller: BrowserWindowController) {
        guard !controller.tabManager.isPrivate else { return }
        let found = sources() + otherProfiles(than: controller.bookmarkProfile)
        let choice = DropdownButton()
        choice.options = found.map { DropdownButton.Option(title: $0.name, image: ImportCoordinator.Source(kind: $0.kind, name: $0.name, bundleID: $0.bundleID).icon) }
            + [DropdownButton.Option(title: String(localized: "Bookmarks File…", comment: "The last choice in the sheet that imports bookmarks: an HTML bookmarks file exported from another browser, chosen next."),
                                     image: Tokens.Symbol.image("doc"))]
        FormSheet.show(in: controller.root.overlay, title: String(localized: "Import Bookmarks", comment: "Title of the sheet that imports bookmarks from another browser or a file."), symbol: "square.and.arrow.down",
                       message: String(localized: "A browser’s bookmarks bar comes into your Bookmarks Bar and the rest into Other Bookmarks. Nothing already here is added twice.", comment: "Under the title of the sheet that imports bookmarks."),
                       rows: [FormSheet.Row(label: String(localized: "bookmarks.import-from", defaultValue: "From", comment: "Label of the menu of browsers in the sheet that imports bookmarks: where they come from."), view: choice)],
                       confirmTitle: String(localized: "Import", comment: "Button of the sheet that imports bookmarks.")) { [weak controller] confirmed in
            guard confirmed, let controller else { return }
            if found.indices.contains(choice.selectedIndex) {
                run(found[choice.selectedIndex], in: controller)
            } else {
                chooseFile(in: controller)
            }
        }
    }

    private static func chooseFile(in controller: BrowserWindowController) {
        guard let window = controller.window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .zip]
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak controller] answer in
            guard answer == .OK, let url = panel.url, let controller else { return }
            run(Source(name: url.lastPathComponent, kind: .file(url)), in: controller)
        }
    }

    /// Reads `source` and merges it into the window's bookmarks, one ⌘Z, with a toast saying what came.
    static func run(_ source: Source, in controller: BrowserWindowController) {
        let profile = controller.bookmarkProfile
        // Held until they're in, so the profile isn't deleted meanwhile and its bookmarks written back.
        guard Profiles.shared.hold(profile) else { return }
        Task { [weak controller] in
            defer { Profiles.shared.done(profile) }
            let read: (pages: [Incoming], problems: [ImportProblem])
            if source.isArc {
                read = await arcRead()
            } else if case .profile(let id) = source.kind {
                read = (await pages(ofProfile: id), [])
            } else {
                let kind = source.kind
                read = await Task.detached(priority: .userInitiated) { Self.read(kind) }.value
            }
            guard let controller else { return }
            if let problem = read.problems.first, read.pages.isEmpty {
                Toast.show(problem.message, symbol: "exclamationmark.triangle", duration: 8, in: controller)
                return
            }
            let added = await importPages(read.pages, into: profile, in: controller)
            let text = added.count > 0
                ? String(localized: "Imported \(Words.list([String(localized: "\(added.count) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.")])) from \(source.name).",
                         comment: "Import window: a list like “214 passwords and 86 bookmarks”, then a browser's name, like Chrome.")
                : String(localized: "Nothing new to bring over from \(source.name).", comment: "Import window. The placeholder is a browser's name, like Chrome.")
            Toast.show(text, symbol: "book", duration: Toast.confirmationDuration, in: controller)
        }
    }

    private static func arcRead() async -> (pages: [Incoming], problems: [ImportProblem]) {
        // Read and parsed off the main thread; only its spaces and pages are picked out here.
        guard let parsed = await ArcImporter.parsedSidebar(), let sidebar = try? ArcImporter.readSidebar(root: parsed.root) else {
            return ([], [ImportProblem(message: String(localized: "Zigzag couldn’t read Arc’s spaces and pinned tabs. Try again.", comment: "Problem in the Import window. Arc is a browser's name."), fix: .retry)])
        }
        return (arcPages(sidebar), [])
    }

    @discardableResult
    static func importPages(_ pages: [Incoming], into profile: UUID, in controller: BrowserWindowController?) async -> Added {
        await change(profile, in: controller) { mergeAdded(pages, into: &$0) }
    }

    /// A backup's bookmarks put back into a profile's.
    static func restore(_ bookmarks: BookmarkTree, into profile: UUID) async -> Added {
        await change(profile, in: nil) { mergeAdded(bookmarks, into: &$0) }
    }

    /// Merges off the main thread into the bookmarks as they are, and puts the result in as one change; merged again
    /// if they changed meanwhile, and after three times on the main thread, where they can't. Returns the exact pages
    /// and folders it added, or an empty result.
    private static func change(_ profile: UUID, in controller: BrowserWindowController?,
                               _ merge: @escaping @Sendable (inout BookmarkTree) -> Added) async -> Added {
        let store = BookmarkStore.shared
        await withCheckedContinuation { done in store.whenLoaded { done.resume() } }
        var tries = 0
        while true {
            tries += 1
            let before = store.tree(profile)
            let (after, added, entries) = tries > 3 ? merged(before, merge)
                                                    : await Task.detached(priority: .userInitiated) { merged(before, merge) }.value
            guard store.tree(profile) == before else { continue }
            guard !added.isEmpty else { return added }
            store.importing.send((true, profile))
            store.set(after, for: profile, entries: entries)
            store.importing.send((false, profile))
            controller?.registerBookmarkUndo(String(localized: "Import Bookmarks", comment: "Undo action name, shown in the Edit menu as Undo Import Bookmarks."),
                                             profile: profile, from: after, to: before)
            return added
        }
    }

    nonisolated private static func merged(_ before: BookmarkTree, _ merge: (inout BookmarkTree) -> Added)
        -> (tree: BookmarkTree, added: Added, entries: [UUID: BookmarkStore.Entry]) {
        var tree = before
        let added = merge(&tree)
        var entries: [UUID: BookmarkStore.Entry] = [:]
        for id in added.pages {
            if let page = tree[id] { entries[id] = BookmarkStore.Entry(page) }
        }
        return (tree, added, entries)
    }

    // MARK: Exporting

    /// Bookmarks › Export Bookmarks…: the window's bookmarks as the HTML file every browser imports, written off the
    /// main thread.
    static func export(from controller: BrowserWindowController) {
        guard let window = controller.window else { return }
        let tree = BookmarkStore.shared.tree(controller.bookmarkProfile)
        let names = (bar: BookmarkStore.barName, other: BookmarkStore.otherName)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = DataExport.bookmarksName()
        panel.beginSheetModal(for: window) { [weak controller] answer in
            guard answer == .OK, let file = panel.url else { return }
            Task { [weak controller] in
                let written = await Task.detached(priority: .userInitiated) { () -> Bool in
                    (try? Data(html(tree, barName: names.bar).utf8).write(to: file, options: .atomic)) != nil
                }.value
                guard let controller else { return }
                Toast.show(written ? String(localized: "Bookmarks exported", comment: "Toast after the bookmarks are saved as an HTML file.")
                                   : String(localized: "Couldn’t save the bookmarks file", comment: "Toast when the exported bookmarks file can't be written."),
                           symbol: written ? "square.and.arrow.up" : "exclamationmark.triangle", duration: Toast.confirmationDuration, in: controller)
            }
        }
    }

    /// The Netscape bookmarks file: the Bookmarks Bar as the toolbar folder, then Other Bookmarks' contents at the
    /// top level, as Chrome writes them.
    nonisolated static func html(_ tree: BookmarkTree, barName: String) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <!-- This is an automatically generated file.
             It will be read and overwritten.
             DO NOT EDIT! -->
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """
        func stamp(_ date: Date) -> String { String(Int(date.timeIntervalSince1970)) }
        // Indents stop growing at a hundred levels, as the data export's do (#961).
        func indent(_ depth: Int) -> String { String(repeating: "    ", count: min(depth, 100)) }
        func write(_ items: [BookmarkItem], depth: Int) {
            var open = 0
            for (level, item) in outline(items, in: tree) {
                while open > level { out += "\(indent(depth + open - 1))</DL><p>\n"; open -= 1 }
                let pad = indent(depth + level)
                if let url = item.url {
                    out += "\(pad)<DT><A HREF=\"\(escape(url.absoluteString, quotes: true))\" ADD_DATE=\"\(stamp(item.added))\">\(escape(item.title))</A>\n"
                } else {
                    out += "\(pad)<DT><H3 ADD_DATE=\"\(stamp(item.added))\">\(escape(item.title))</H3>\n\(pad)<DL><p>\n"
                    open += 1
                }
            }
            while open > 0 { out += "\(indent(depth + open - 1))</DL><p>\n"; open -= 1 }
        }
        out += "    <DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">\(escape(barName))</H3>\n    <DL><p>\n"
        write(tree.children(of: tree.bar), depth: 2)
        out += "    </DL><p>\n"
        write(tree.children(of: tree.other), depth: 1)
        return out + "</DL><p>\n"
    }

    /// `items` and what's in them as a list: each with how many folders down it is, a folder's contents right after
    /// it. Flat, so folders thousands deep are written without recursion (#961).
    nonisolated static func outline(_ items: [BookmarkItem], in tree: BookmarkTree) -> [(depth: Int, item: BookmarkItem)] {
        var result: [(depth: Int, item: BookmarkItem)] = []
        var levels = [(items: items, next: 0)], opened: Set<UUID> = []
        while let top = levels.indices.last {
            guard levels[top].next < levels[top].items.count else { levels.removeLast(); continue }
            let item = levels[top].items[levels[top].next]
            levels[top].next += 1
            result.append((top, item))
            // A folder is in one place in a tree; the check only keeps a broken one from listing forever.
            if item.url == nil, opened.insert(item.id).inserted { levels.append((tree.children(of: item.id), 0)) }
        }
        return result
    }

    /// Text for HTML: `&`, `<` and `>`, and in an attribute `"` too; a line break as a space.
    nonisolated static func escape(_ text: String, quotes: Bool = false) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"" where quotes: result += "&quot;"
            case "\n", "\r": result += " "
            default: result.append(character)
            }
        }
        return result
    }
}
