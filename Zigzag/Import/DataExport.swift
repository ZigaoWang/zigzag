import AppKit
import UniformTypeIdentifiers

/// File › Export Your Data…: a sheet that saves a bookmarks file any browser imports, a Zigzag backup File › Import
/// restores, or both. Passwords export from the Passwords window, with its own warning.
enum DataExport {
    #if DEBUG
    private(set) static weak var current: FormSheet?
    #endif

    static var title: String { String(localized: "Export Your Data…", comment: "File menu item, Settings button and command bar command: opens the sheet that saves your bookmarks and a Zigzag backup to files.") }

    struct Choice: Equatable {
        var bookmarks = true
        var backup = true
        var openTabs = false
        var history = false
    }

    static func show(in controller: BrowserWindowController) {
        let host = controller.root.overlay
        let bookmarks = ExportChoice(title: String(localized: "Bookmarks file (HTML)", comment: "Choice in the Export Your Data sheet."),
                                     detail: String(localized: "Your spaces as folders of pinned tabs, with your favorites. Any browser can import it. Bookmarks export from the Bookmarks menu.",
                                                    comment: "Under the Bookmarks file choice in the Export Your Data sheet."), isOn: true)
        let backup = ExportChoice(title: String(localized: "Zigzag backup", comment: "Choice in the Export Your Data sheet."),
                                  detail: String(localized: "Spaces, pinned tabs, favorites, bookmarks and settings. Restore it from the Import window.",
                                                 comment: "Under the Zigzag backup choice in the Export Your Data sheet. Choose File… is the Import window's button."), isOn: true)
        let openTabs = ExportChoice(title: String(localized: "Open tabs", comment: "Choice in the Export Your Data sheet."),
                                    detail: String(localized: "The tabs open in each space, besides the pinned ones.", comment: "Under the Open tabs choice in the Export Your Data sheet."), isOn: false)
        let history = ExportChoice(title: String(localized: "History", comment: "Choice in the Export Your Data sheet."),
                                   detail: String(localized: "Every page you’ve visited, in the backup only.", comment: "Under the History choice in the Export Your Data sheet."), isOn: false)
        let line = ColorView(color: Tokens.Color.separator)
        let passwords = ExportPasswordsRow()
        let rows = [
            FormSheet.Row(label: nil, view: bookmarks, height: 0),
            FormSheet.Row(label: nil, view: backup, height: 0),
            FormSheet.Row(label: nil, view: openTabs, height: 0),
            FormSheet.Row(label: nil, view: history, height: 0),
            FormSheet.Row(label: nil, view: line, height: Tokens.Metric.hairline),
            FormSheet.Row(label: nil, view: passwords, height: 0),
        ]
        func choice() -> Choice { Choice(bookmarks: bookmarks.isOn, backup: backup.isOn, openTabs: openTabs.isOn, history: history.isOn) }
        let sheet = FormSheet.show(in: host, title: String(localized: "Export Your Data", comment: "Title of the Export Your Data sheet."), symbol: "square.and.arrow.up",
                                   message: String(localized: "Save your spaces and pinned tabs to files you can keep or take to another browser.",
                                                   comment: "Under the title of the Export Your Data sheet."),
                                   rows: rows, confirmTitle: String(localized: "Export…", comment: "Main button of the Export Your Data sheet."),
                                   canConfirm: { bookmarks.isOn || backup.isOn }) { [weak controller] confirmed in
            guard confirmed, let controller else { return }
            save(choice(), from: controller)
        }
        // History goes only in the backup.
        let follow = { [weak sheet] in
            history.isEnabled = backup.isOn
            sheet?.revalidate()
        }
        for option in [bookmarks, backup] { option.onChange = { _ in follow() } }
        passwords.onOpen = { [weak sheet] in
            sheet?.close()
            PasswordsWindowController.show()
        }
        follow()
        #if DEBUG
        current = sheet
        #endif
    }

    // MARK: Saving

    /// "2026-11-24", in any language.
    static func stamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func bookmarksName(_ date: Date = Date()) -> String {
        String(localized: "Zigzag Bookmarks \(stamp(date)).html", comment: "Name of the exported bookmarks file. The placeholder is the date, like 2026-11-24. Zigzag is a name.")
    }

    static func backupName(_ date: Date = Date()) -> String {
        String(localized: "Zigzag Backup \(stamp(date)).\(ZigzagBackup.fileExtension)", comment: "Name of the exported Zigzag backup file. The first placeholder is the date, like 2026-11-24; the second the file's extension. Zigzag is a name.")
    }

    /// The files' contents, made after Export is clicked: what's here at that moment. The backup, with its pictures and
    /// History, is read and encoded off the main actor, where a multi-year History neither freezes the window nor has
    /// to fit in it all at once (#839).
    struct Made {
        var bookmarks: Data? = nil
        var backup: Data? = nil
    }

    static func files(_ choice: Choice, managers: [TabManager],
                      progress: @escaping @Sendable (ZigzagBackup.Stage) -> Void = { _ in }) async throws -> Made {
        var made = Made()
        if choice.bookmarks {
            let pages = ZigzagBackup.make(managers: managers, openTabs: choice.openTabs, history: false, pagesOnly: true)
            made.bookmarks = Data(BookmarksExport.html(BookmarksExport.outline(pages)).utf8)
        }
        guard choice.backup else { return made }
        // Bookmarks are read off the main thread as Zigzag opens: a backup made right then waits for them.
        await withCheckedContinuation { done in BookmarkStore.shared.whenLoaded { done.resume() } }
        let draft = ZigzagBackup.draft(managers: managers, openTabs: choice.openTabs, history: choice.history)
        let histories = draft.profiles.map { Profiles.shared.profile($0).history }
        // Cancel reaches the work too: the detached task is cancelled with the export, so History stops between pages
        // and nothing is encoded or written for it.
        let work = Task.detached(priority: .userInitiated) {
            try ZigzagBackup.prepared(draft, histories: histories, progress: progress)
        }
        made.backup = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
        return made
    }

    /// One file: a save panel with its name. Both: a folder to put them in, each under its own name. The files are made
    /// first, with a notice and Cancel for a backup that takes a moment.
    private static func save(_ choice: Choice, from controller: BrowserWindowController) {
        guard let window = controller.window else { return }
        let managers = WindowManager.shared.controllers.map(\.tabManager)
        let run = ExportRun()
        run.task = Task { @MainActor [run, controller] in
            do {
                let made = try await files(choice, managers: managers) { [weak run, weak controller] stage in
                    guard let run, let controller else { return }
                    Task { @MainActor in run.progress(stage, in: controller) }
                }
                run.finish(in: controller)
                guard !run.cancelled else { return }
                panels(made, window: window, controller: controller)
            } catch is CancellationError {
                run.finish(in: controller)
            } catch {
                run.finish(in: controller)
                failed(in: controller)
            }
        }
        // The notice only once making the files takes a moment, so a small export doesn't flash one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak run, weak controller] in
            MainActor.assumeIsolated {
                guard let run, let controller else { return }
                run.show(in: controller)
            }
        }
    }

    /// The save panel for the one file chosen, or the folder panel for both; each writes what it's given when it's put away.
    private static func panels(_ made: Made, window: NSWindow, controller: BrowserWindowController) {
        if let bookmarks = made.bookmarks, let backup = made.backup {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.prompt = String(localized: "Export", comment: "Button of the folder panel from the Export Your Data sheet, when both files are saved.")
            panel.message = String(localized: "Choose a folder for your bookmarks file and your Zigzag backup.", comment: "Message of the folder panel from the Export Your Data sheet.")
            panel.beginSheetModal(for: window) { [weak controller] response in
                guard response == .OK, let folder = panel.url, let controller else { return }
                let urls = [(bookmarksName(), bookmarks), (backupName(), backup)].map { (unusedFile(named: $0.0, in: folder), $0.1) }
                Task { await write(urls, in: controller) }
            }
        } else if let one = made.bookmarks.map({ (bookmarksName(), $0, UTType.html) }) ?? made.backup.map({ (backupName(), $0, ZigzagBackup.contentType) }) {
            let (name, data, type) = one
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name
            panel.allowedContentTypes = [type]
            panel.canCreateDirectories = true
            panel.beginSheetModal(for: window) { [weak controller] response in
                guard response == .OK, let url = panel.url, let controller else { return }
                Task { await write([(url, data)], in: controller) }
            }
        }
    }

    /// `name` in `folder`, or with a number after it when that's taken ("… 2.html").
    static func unusedFile(named name: String, in folder: URL, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        let first = folder.appendingPathComponent(name)
        guard exists(first) else { return first }
        let ext = first.pathExtension, base = first.deletingPathExtension().lastPathComponent
        var n = 2
        while exists(folder.appendingPathComponent("\(base) \(n).\(ext)")) { n += 1 }
        return folder.appendingPathComponent("\(base) \(n).\(ext)")
    }

    /// A USB stick or a server can take a while: the files are written off the main thread, with a notice once it does.
    static func write(_ files: [(URL, Data)], in controller: BrowserWindowController) async {
        let notice = DispatchWorkItem { [weak controller] in
            MainActor.assumeIsolated {
                guard let controller else { return }
                Toast.working(String(localized: "Writing your backup…", comment: "Notice while Zigzag writes the backup file for Export Your Data."), in: controller)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: notice)
        let failure = await ExportWriter.writeInBackground(files.map { (url: $0.0, data: $0.1) })
        notice.cancel()
        // The window may have been closed meanwhile: the front one says how it went, so a failure isn't missed.
        let windows = WindowManager.shared
        let controller = windows.controllers.contains { $0 === controller } ? controller : windows.keyController ?? controller
        if let failure {
            failed(failure, in: controller)
            return
        }
        let urls = files.map(\.0)
        Toast.show(String(localized: "Your data is exported", comment: "Toast after Export Your Data saved its files."), symbol: "checkmark.circle",
                   action: (String(localized: "Show in Finder", comment: "Button in the toast after Export Your Data: shows the saved files in Finder."),
                            { NSWorkspace.shared.activateFileViewerSelecting(urls) }),
                   duration: 6, closes: true, in: controller)
    }

    private static func failed(in controller: BrowserWindowController) {
        Toast.show(String(localized: "Couldn’t save the export. Try another folder.", comment: "Toast when Export Your Data couldn't write its files."),
                   symbol: "exclamationmark.triangle", duration: 4, in: controller)
    }

    /// An export that got as far as leaving some files: it says which, so nobody thinks nothing was saved (#876).
    private static func failed(_ failure: ExportWriter.Failure, in controller: BrowserWindowController) {
        guard !failure.leftBehind.isEmpty else { failed(in: controller); return }
        let names = ListFormatter.localizedString(byJoining: failure.leftBehind)
        Toast.show(String(localized: "Couldn’t save the export. These files stayed in the folder: \(names).",
                          comment: "Toast when Export Your Data couldn't write every file and couldn't take the ones it had written back out either. The placeholder lists the files it left in the folder."),
                   symbol: "exclamationmark.triangle", duration: 6, in: controller)
    }

    /// One export being made: its task, whether Cancel was pressed, and the notice showing how it's getting on.
    @MainActor private final class ExportRun {
        var task: Task<Void, Never>?
        private(set) var cancelled = false
        private var finished = false
        private var noticing = false
        private var stage: ZigzagBackup.Stage?

        /// The notice, once making the files is taking a moment: what's happening, and Cancel.
        func show(in controller: BrowserWindowController) {
            guard !finished, !noticing else { return }
            notice(stage.map(Self.text) ?? String(localized: "Preparing your backup…",
                                                  comment: "Notice while Zigzag makes the files for Export Your Data."), in: controller)
        }

        func progress(_ stage: ZigzagBackup.Stage, in controller: BrowserWindowController) {
            guard !finished else { return }
            self.stage = stage
            // Before the notice is up, this is only kept for it: a small export never shows one.
            guard noticing else { return }
            notice(Self.text(stage), in: controller)
        }

        func finish(in controller: BrowserWindowController) {
            finished = true
            if noticing { Toast.hide(for: self, in: controller); noticing = false }
        }

        /// Cancel: no files are made or saved, and the notice goes.
        func cancel(in controller: BrowserWindowController) {
            cancelled = true
            task?.cancel()
            finish(in: controller)
        }

        private func notice(_ text: String, in controller: BrowserWindowController) {
            let first = !noticing
            noticing = true
            Toast.show(text, action: (title: String(localized: "Cancel", comment: "Button in a sheet that asks before doing something."),
                                      run: { [weak self, weak controller] in
                                          guard let self, let controller else { return }
                                          self.cancel(in: controller)
                                      }),
                       duration: .greatestFiniteMagnitude, owner: self, announces: first, in: controller, busy: true)
        }

        /// What the notice says at each stage.
        private static func text(_ stage: ZigzagBackup.Stage) -> String {
            switch stage {
            case .history:
                String(localized: "Reading your History…", comment: "Notice while Zigzag reads History for Export Your Data.")
            case .encoding:
                String(localized: "Writing your backup…", comment: "Notice while Zigzag writes the backup file for Export Your Data.")
            }
        }
    }
}

/// Writes an export's files into the folder they share: all of them, or none. Each is written into a staging folder
/// beside the others and moved into place after, so a failure leaves nothing behind and can't say nothing was saved
/// while earlier files sit there (#876). Should even taking a file back out fail, the failure names what stayed.
nonisolated enum ExportWriter {
    struct Failure: Error, Equatable {
        /// The file that couldn't be written.
        var failed: String
        /// Files this export left in the folder, only when taking them back out failed too.
        var leftBehind: [String] = []
    }

    /// Puts a staged file at `url`, replacing what's there as a save panel's Replace does.
    static func place(_ staged: URL, at url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: url)
        }
    }

    private static let queue = DispatchQueue(label: "app.zigzag.export", qos: .userInitiated)

    /// `write`, one export after another, without the caller's thread waiting.
    static func writeInBackground(_ files: [(url: URL, data: Data)]) async -> Failure? {
        await withCheckedContinuation { done in queue.async { done.resume(returning: write(files)) } }
    }

    /// Waits for an export still being written.
    static func finishWriting() { queue.sync {} }

    /// Writes every file or none. `place`, `remove` and `exists` are the file system's, given for tests.
    static func write(_ files: [(url: URL, data: Data)],
                      place: (URL, URL) throws -> Void = ExportWriter.place,
                      remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
                      exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> Failure? {
        guard let first = files.first else { return nil }
        let folder = first.url.deletingLastPathComponent()
        let staging = folder.appendingPathComponent(".Zigzag Export \(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)) != nil else {
            return Failure(failed: first.url.lastPathComponent)
        }
        defer { try? FileManager.default.removeItem(at: staging) }
        for (url, data) in files {
            guard (try? data.write(to: staging.appendingPathComponent(url.lastPathComponent), options: .atomic)) != nil else {
                // Nothing has moved into place yet: the staging folder goes and the folder is as it was.
                return Failure(failed: url.lastPathComponent)
            }
        }
        var placed: [(url: URL, wasThere: Bool)] = []
        for (url, _) in files {
            let wasThere = exists(url)
            do {
                try place(staging.appendingPathComponent(url.lastPathComponent), url)
            } catch {
                // Take back what's been put, so nothing is left half exported. A file that was replaced can't be put
                // back, so it stays and is named.
                var left: [String] = []
                for done in placed.reversed() {
                    if done.wasThere { left.append(done.url.lastPathComponent); continue }
                    do { try remove(done.url) } catch { left.append(done.url.lastPathComponent) }
                }
                return Failure(failed: url.lastPathComponent, leftBehind: Array(left.reversed()))
            }
            placed.append((url, wasThere))
        }
        return nil
    }
}

/// A choice in the Export sheet: a checkbox and, under its words, a line saying what it brings.
final class ExportChoice: NSView, FormSheetSizing {
    private let box: Checkbox
    private let detail: NSTextField
    var onChange: ((Bool) -> Void)? { didSet { box.onChange = onChange } }
    var isOn: Bool {
        get { box.isOn && box.isEnabled }
        set { box.isOn = newValue }
    }
    var isEnabled: Bool {
        get { box.isEnabled }
        set {
            box.isEnabled = newValue
            detail.alphaValue = newValue ? 1 : Tokens.Opacity.disabled
        }
    }

    init(title: String, detail text: String, isOn: Bool) {
        box = Checkbox(title: title)
        box.isOn = isOn
        detail = .dialogText(text, font: Tokens.Font.detail())
        super.init(frame: .zero)
        [box, detail].forEach(addSubview)
        box.setAccessibilityHelp(text)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    private static var textX: CGFloat { Checkbox.side + Checkbox.gap }
    private func detailWidth(_ width: CGFloat) -> CGFloat { width - Self.textX + Label.inset * 2 }

    func height(for width: CGFloat) -> CGFloat {
        box.height(for: width) + Tokens.Space.x1 / 2 + detail.wrappedHeight(detailWidth(width))
    }

    override func layout() {
        super.layout()
        let top = box.height(for: bounds.width)
        box.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        detail.frame = NSRect(x: Self.textX - Label.inset, y: top + Tokens.Space.x1 / 2, width: detailWidth(bounds.width), height: detail.wrappedHeight(detailWidth(bounds.width)))
    }
}

/// The Export sheet's last line: passwords aren't in these files, and a button to where they're exported.
final class ExportPasswordsRow: NSView, FormSheetSizing {
    private let icon = NSImageView()
    private let text = NSTextField.dialogText(String(localized: "Passwords export from the Passwords window.",
                                                     comment: "Last line of the Export Your Data sheet, beside the Open Passwords button."), font: Tokens.Font.detail())
    private let button = PillButton(title: String(localized: "Open Passwords", comment: "Button in the Export Your Data sheet: opens the Passwords window, where passwords are exported."))
    var onOpen: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        icon.image = Tokens.Symbol.image("key", size: Tokens.TypeSize.body)
        icon.contentTintColor = Tokens.Color.icon
        [icon, text, button].forEach(addSubview)
        button.onClick = { [weak self] _ in self?.onOpen?() }
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    private var textX: CGFloat { Checkbox.side + Checkbox.gap }
    private func textWidth(_ width: CGFloat) -> CGFloat { width - textX - Tokens.Space.x3 - button.fittingWidth + Label.inset * 2 }

    func height(for width: CGFloat) -> CGFloat { max(Tokens.Metric.controlHeight, text.wrappedHeight(textWidth(width))) }

    override func layout() {
        super.layout()
        let buttonWidth = button.fittingWidth
        button.frame = NSRect(x: bounds.width - buttonWidth, y: round((bounds.height - Tokens.Metric.controlHeight) / 2), width: buttonWidth, height: Tokens.Metric.controlHeight)
        let h = text.wrappedHeight(textWidth(bounds.width))
        text.frame = NSRect(x: textX - Label.inset, y: round((bounds.height - h) / 2), width: textWidth(bounds.width), height: h)
        let side = Checkbox.side
        icon.frame = NSRect(x: 0, y: round((bounds.height - side) / 2), width: side, height: side)
    }
}
