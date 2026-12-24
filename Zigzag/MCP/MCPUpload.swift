import AppKit
import UniformTypeIdentifiers
import WebKit

/// upload_file (#666): which files an app may hand a page. Only regular files your account can read, never from
/// your keychains, SSH keys, Zigzag's own data or another browser's profiles, and only so much at once.
nonisolated enum MCPUploadFiles {
    static let maxFiles = 10
    static let maxMegabytes = 25
    static let maxBytes = maxMegabytes * 1_024 * 1_024
    /// How long the tool waits for the person to answer.
    static let answerWait: TimeInterval = 50
    /// Kept of the tool's time for reading the files and handing them to the page.
    static let uploadTime: TimeInterval = 5

    /// How long the person has in a call that began at `start`: less after a slow page, so the question never outlasts
    /// the call.
    static func answerTime(since start: Date, now: Date = Date()) -> TimeInterval {
        max(0, min(answerWait, MCPEndpoint.toolTimeout - uploadTime - now.timeIntervalSince(start)))
    }

    struct File: Equatable, Sendable {
        /// Where it really is, symlinks followed.
        let url: URL
        let name: String
        let size: Int
        let type: String
    }

    /// Folders no upload is ever taken from, under `home`, with `support` for Zigzag's own data.
    static func guardedFolders(home: URL, support: URL) -> [URL] {
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let appSupport = library.appendingPathComponent("Application Support", isDirectory: true)
        let browsers = ChromiumImporter.browsers.map(\.root) + FirefoxImporter.browsers.map(\.root)
            + ["Microsoft Edge Beta", "Microsoft Edge Dev", "Microsoft Edge Canary", "Orion", "Zigzag", "Zigzag Dev"]
        return [home.appendingPathComponent(".ssh"), home.appendingPathComponent(".gnupg"),
                library.appendingPathComponent("Keychains"), URL(fileURLWithPath: "/Library/Keychains"),
                library.appendingPathComponent("Safari"), library.appendingPathComponent("Containers/com.apple.Safari"),
                library.appendingPathComponent("Cookies"), library.appendingPathComponent("WebKit"),
                library.appendingPathComponent("HTTPStorages"), support]
            + browsers.map { appSupport.appendingPathComponent($0, isDirectory: true) }
    }

    static var guarded: [URL] { guardedFolders(home: FileManager.default.homeDirectoryForCurrentUser, support: Paths.support) }

    /// The path as one to compare: symlinks followed where it exists, the data volume's alias dropped, lowercased (the
    /// Mac's disk ignores case).
    static func comparable(_ path: String) -> String {
        var real = path
        if let resolved = realpath(path, nil) {
            real = String(cString: resolved)
            free(resolved)
        }
        let data = "/System/Volumes/Data/"
        if real.hasPrefix(data) { real = "/" + real.dropFirst(data.count) }
        let standard = (real as NSString).standardizingPath
        return (standard.hasSuffix("/") ? standard : standard + "/").lowercased()
    }

    /// Whether `path` is in one of `folders`, as given or wherever its links lead.
    static func isGuarded(_ path: String, resolved: String, folders: [URL]) -> Bool {
        let candidates = [comparable(path), comparable(resolved), ((path as NSString).standardizingPath + "/").lowercased()]
        return folders.contains { folder in
            let guarded = comparable(folder.path)
            return candidates.contains { $0.hasPrefix(guarded) }
        }
    }

    /// The files at `paths`, checked, or why one can't go.
    static func check(_ paths: [String], home: URL = FileManager.default.homeDirectoryForCurrentUser,
                      folders: [URL]? = nil) -> Result<[File], MCPArgumentError> {
        let folders = folders ?? guarded
        var files: [File] = []
        var total = 0
        for given in paths {
            var path = given.trimmingCharacters(in: .whitespacesAndNewlines)
            if path.hasPrefix("file://"), let url = URL(string: path), url.isFileURL { path = url.path }
            if path == "~" || path.hasPrefix("~/") { path = home.path + path.dropFirst() }
            guard path.hasPrefix("/") else {
                return .failure(.init("\(given) isn't a full path. Give the whole path, like \(home.path)/Documents/report.pdf."))
            }
            let shown = (path as NSString).lastPathComponent
            let refused = MCPArgumentError("\(shown) is in a folder Zigzag never uploads from: keychains, SSH and GPG keys, Zigzag's own data and other browsers' profiles stay on this Mac.")
            // Before anything else, so nothing is told of what's there.
            if isGuarded(path, resolved: path, folders: folders) { return .failure(refused) }
            var info = stat()
            guard lstat(path, &info) == 0 else { return .failure(.init("There's no file at \(path).")) }
            guard let resolved = realpath(path, nil) else { return .failure(.init("There's no file at \(path): it's a link to nothing.")) }
            let real = String(cString: resolved)
            free(resolved)
            if isGuarded(path, resolved: real, folders: folders) { return .failure(refused) }
            guard stat(real, &info) == 0 else { return .failure(.init("There's no file at \(path).")) }
            switch info.st_mode & S_IFMT {
            case S_IFREG: break
            case S_IFDIR: return .failure(.init("\(shown) is a folder. Zigzag uploads files only: give the files in it."))
            default: return .failure(.init("\(shown) isn't a regular file, so it can't be uploaded."))
            }
            guard FileManager.default.isReadableFile(atPath: real) else {
                return .failure(.init("\(shown) can't be read with the person's account, so it can't be uploaded."))
            }
            let size = Int(info.st_size)
            guard size <= maxBytes else { return .failure(.init("\(shown) is \(megabytes(size)) MB. Zigzag uploads at most \(maxMegabytes) MB at once.")) }
            total += size
            guard total <= maxBytes else { return .failure(.init("Those files come to more than \(maxMegabytes) MB together, the most Zigzag uploads at once. Upload fewer.")) }
            let ext = (real as NSString).pathExtension
            let type = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            files.append(File(url: URL(fileURLWithPath: real), name: shown, size: size, type: type))
        }
        return .success(files)
    }

    private static func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f", Double(bytes) / 1_048_576)
    }

    /// A file as the page script takes it, its bytes in base64.
    struct Payload: Sendable {
        let name: String, type: String, lastModified: Double, data: String
        var args: [String: Any] { ["name": name, "type": type, "lastModified": lastModified, "data": data] }
    }

    /// Each file's bytes, read without following a link put there since the check, for the page script. Off the
    /// main thread.
    static func read(_ files: [File]) async -> Result<[Payload], MCPArgumentError> {
        await Task.detached(priority: .userInitiated) { () -> Result<[Payload], MCPArgumentError> in
            var out: [Payload] = []
            var total = 0
            for file in files {
                let fd = open(file.url.path, O_RDONLY | O_NOFOLLOW)
                guard fd >= 0 else { return .failure(.init("\(file.name) couldn't be opened.")) }
                let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return .failure(.init("\(file.name) isn't a regular file now.")) }
                guard let data = try? handle.read(upToCount: maxBytes + 1) ?? Data() else { return .failure(.init("\(file.name) couldn't be read.")) }
                total += data.count
                guard data.count <= maxBytes, total <= maxBytes else { return .failure(.init("Those files come to more than \(maxMegabytes) MB together now.")) }
                let modified = Double(info.st_mtimespec.tv_sec) * 1000 + Double(info.st_mtimespec.tv_nsec) / 1_000_000
                out.append(Payload(name: file.name, type: file.type, lastModified: modified, data: data.base64EncodedString()))
            }
            return .success(out)
        }.value
    }
}

/// What upload_file says to apps, in Zigzag's own words.
nonisolated enum MCPUploadText {
    static let ownWindow = "upload_file isn't there while AI apps work in their own window: no one is there to allow it."
    static func declined(site: String) -> String {
        "The person didn't allow the upload to \(site). Don't try again unless they ask you to."
    }
    static func unanswered(site: String, after wait: TimeInterval) -> String {
        "The person didn't answer in \(Int(wait.rounded())) seconds, so nothing was uploaded to \(site). Zigzag asks on the tab itself, so they see it when the tab is in front of them: ask them to look, then try again."
    }
    static let siteChanged = "The tab went to another page while the person was asked, so nothing was uploaded. Take a new snapshot."
    /// The click landed on a file input.
    static func fileInput(_ ref: String?) -> String {
        "That's a file input. Clicking it would open the Mac's file panel, which AI apps can't use. Use upload_file with "
            + (ref.map { "ref \($0)" } ?? "its ref") + " and the files' paths."
    }
    /// The click made the page ask for a file.
    static let chooserRefused = "The click opened a file chooser. AI apps can't use the Mac's file panel, so Zigzag closed it: use upload_file with the ref of the button you clicked, or of the page's file input, and the files' paths."
}

/// Asking you before an app uploads, and what you allowed.
@MainActor
enum MCPUpload {
    enum Answer: Equatable { case allowed, declined, unanswered }

    #if DEBUG
    /// Tests: the person's answer, in place of the card.
    static var testAnswer: ((_ site: String, _ files: [String]) -> Answer)?
    #endif

    /// The card on the tab: the app, the site and the files. Neither answer is the default, Escape is Don't Allow,
    /// and Allow takes no click for its first second. Uploads of different files each have their own card, one after the
    /// other. Allowed with the box checked, the app uploads to the site without asking until Zigzag quits.
    /// The card goes, and nothing is kept, once the app may no longer use the tab (`mayUse`).
    static func ask(client: MCPClient, origin: String, site: String, files: [MCPUploadFiles.File], tab: Tab, in controller: BrowserWindowController,
                    wait: TimeInterval = MCPUploadFiles.answerWait, mayUse: @escaping () -> Bool) async -> Answer {
        if AgentControl.shared.mayUpload(client, to: origin) { return .allowed }
        let names = files.map(\.name)
        #if DEBUG
        if let testAnswer { return testAnswer(site, names) }
        #endif
        let cancellation = QuestionCancellation()
        let timer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { cancellation.cancel() }
        }
        defer { timer.cancel() }
        // Don't ask again, checked on a card before this one, answers this one too; Stop or Take Back ends it.
        let control = AgentControl.shared.changed.observe {
            if AgentControl.shared.mayUpload(client, to: origin) || !mayUse() { cancellation.cancel() }
        }
        defer { control.cancel() }
        let answer = await PermissionPrompt.ask(host: site, origin: origin, answerKey: answerKey(client: client, origin: origin, files: files),
                                                what: "", symbol: "arrow.up.doc", in: controller, tab: tab,
                                                title: MCPUploadWords.question(app: client.name, site: site, files: names),
                                                actions: [.deny, .allow], canRemember: true, rememberTitle: MCPUploadWords.remember,
                                                detail: MCPUploadWords.detail(files: names), showsEveryLine: true,
                                                cancellation: cancellation, hasDefault: false, allowDelay: SignInCard.allowDelay,
                                                // Lost before it was asked, or while it waited behind another: no card.
                                                answered: { mayUse() ? nil : PermissionAnswer(action: PermissionAction.deny.id, remember: false) },
                                                onAnswer: { answer in
                                                    guard answer.action == PermissionAction.allow.id, answer.remember, mayUse() else { return }
                                                    AgentControl.shared.allowUploads(client, to: origin)
                                                })
        guard mayUse() else { return .declined }
        guard let answer else {
            guard cancellation.isCancelled else { return .declined }
            return AgentControl.shared.mayUpload(client, to: origin) ? .allowed : .unanswered
        }
        return answer.action == PermissionAction.allow.id ? .allowed : .declined
    }

    /// Asks that may share one card and its answer: the same app, site and files by their real paths.
    static func answerKey(client: MCPClient, origin: String, files: [MCPUploadFiles.File]) -> String {
        ([client.key, origin] + files.map(\.url.path)).joined(separator: "\0")
    }
}

/// The card's words.
enum MCPUploadWords {
    static func question(app: String?, site: String, files: [String]) -> String {
        let name = app.map(AgentControl.shownName)
        if files.count == 1, let file = files.first.map(clipped) {
            guard let name, app?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                return String(localized: "Let an AI app upload “\(file)” to \(site)", comment: "Question on the card when an AI app that gave no name wants to upload a file from your Mac to a site; a question mark follows. Placeholders: the file's name, the site, like example.com.")
            }
            return String(localized: "Let \(name) upload “\(file)” to \(site)", comment: "Question on the card when an AI app wants to upload a file from your Mac to a site; a question mark follows. Placeholders: the app's name as it gives it, the file's name, the site, like example.com.")
        }
        guard let name, app?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return String(localized: "Let an AI app upload these files to \(site)", comment: "Question on the card when an AI app that gave no name wants to upload several files from your Mac to a site; a question mark follows, and the files' names are listed under it. The placeholder is the site, like example.com.")
        }
        return String(localized: "Let \(name) upload these files to \(site)", comment: "Question on the card when an AI app wants to upload several files from your Mac to a site; a question mark follows, and the files' names are listed under it. Placeholders: the app's name as it gives it, the site, like example.com.")
    }

    /// Under the question: the files by name, one a line, or with one, the site.
    static func detail(files: [String]) -> String? {
        files.count > 1 ? files.map(whole).joined(separator: "\n") : nil
    }

    static var remember: String {
        String(localized: "Don’t ask again for this site until Zigzag quits", comment: "Checkbox on the card where an AI app wants to upload files to a site: allowed, the same app uploads to this site without asking until you quit Zigzag.")
    }

    /// A file's whole name on one line; no name is longer than 255.
    private static func whole(_ name: String) -> String { MCPBrowser.plain(name, to: 255) }

    /// A long name is cut in its middle: its ending says what kind of file it is.
    static func clipped(_ name: String) -> String {
        let name = whole(name)
        return name.count > 60 ? String(name.prefix(30)) + "…" + String(name.suffix(29)) : name
    }
}
