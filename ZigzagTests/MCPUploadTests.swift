import AppKit
import Foundation
import Network
import Testing
import WebKit
@testable import Zigzag

/// upload_file (#666): which files may go, and what the page gets.
@MainActor
struct MCPUploadFilesTests {
    /// A scratch home with a file, a folder, a guarded folder and links into it.
    private func scratch(_ body: (URL) throws -> Void) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("MCPUploadFiles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".ssh"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Documents/Folder"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try Data("key".utf8).write(to: home.appendingPathComponent(".ssh/id_ed25519"))
        try Data("hello".utf8).write(to: home.appendingPathComponent("Documents/notes.txt"))
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("Documents/innocent.txt"),
                                                   withDestinationURL: home.appendingPathComponent(".ssh/id_ed25519"))
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("Documents/keys"),
                                                   withDestinationURL: home.appendingPathComponent(".ssh"))
        try body(home)
    }

    private func error(_ paths: [String], home: URL) -> String? {
        let folders = MCPUploadFiles.guardedFolders(home: home, support: home.appendingPathComponent("Library/Application Support/Zigzag"))
        if case .failure(let error) = MCPUploadFiles.check(paths, home: home, folders: folders) { return error.message }
        return nil
    }

    @Test func refusedPaths() throws {
        try scratch { home in
            let documents = home.appendingPathComponent("Documents").path
            // Guarded folders, as given or through a link, and whether or not the file is there.
            for path in [home.path + "/.ssh/id_ed25519", "~/.ssh/id_ed25519", home.path + "/.ssh/none", documents + "/innocent.txt",
                         documents + "/keys/id_ed25519", home.path + "/Library/Keychains/login.keychain-db",
                         home.path + "/Library/Application Support/Google/Chrome/Default/Cookies",
                         home.path + "/Library/Application Support/Firefox/Profiles/x/key4.db",
                         home.path + "/Library/Application Support/Zigzag/Library.json", home.path + "/.SSH/id_ed25519"] {
                #expect(error([path], home: home)?.contains("never uploads from") == true, "\(path)")
            }
            #expect(error([documents + "/Folder"], home: home)?.contains("is a folder") == true)
            #expect(error(["Documents/notes.txt"], home: home)?.contains("isn't a full path") == true)
            #expect(error([documents + "/missing.txt"], home: home)?.contains("no file") == true)
            #expect(error(["/dev/null"], home: home)?.contains("isn't a regular file") == true)
            // One refused file stops them all.
            #expect(error([documents + "/notes.txt", home.path + "/.ssh/id_ed25519"], home: home) != nil)
            // A plain file, by its full path, with ~/ or as a file address.
            for path in [documents + "/notes.txt", "~/Documents/notes.txt", URL(fileURLWithPath: documents + "/notes.txt").absoluteString] {
                let folders = MCPUploadFiles.guardedFolders(home: home, support: home.appendingPathComponent("Library/Application Support/Zigzag"))
                let files = try MCPUploadFiles.check([path], home: home, folders: folders).get()
                #expect(files.map(\.name) == ["notes.txt"] && files.first?.size == 5 && files.first?.type == "text/plain", "\(path)")
            }
        }
        // The real list keeps out the person's keychains, keys, Zigzag's data and other browsers'.
        let guarded = MCPUploadFiles.guarded.map(\.path)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for folder in ["/.ssh", "/Library/Keychains", "/Library/Application Support/Google/Chrome", "/Library/Application Support/Arc/User Data",
                       "/Library/Application Support/Firefox", "/Library/Safari"] {
            #expect(guarded.contains(home + folder), "\(folder)")
        }
        #expect(guarded.contains(Paths.support.path))
    }

    @Test func sizeLimit() throws {
        try scratch { home in
            let big = home.appendingPathComponent("Documents/big.bin")
            let half = home.appendingPathComponent("Documents/half.bin")
            FileManager.default.createFile(atPath: big.path, contents: nil)
            try FileHandle(forWritingTo: big).truncate(atOffset: UInt64(MCPUploadFiles.maxBytes + 1))
            FileManager.default.createFile(atPath: half.path, contents: nil)
            try FileHandle(forWritingTo: half).truncate(atOffset: UInt64(MCPUploadFiles.maxBytes / 2 + 1))
            #expect(error([big.path], home: home)?.contains("at most \(MCPUploadFiles.maxMegabytes) MB") == true)
            #expect(error([half.path], home: home) == nil)
            #expect(error([half.path, half.path], home: home)?.contains("together") == true)
        }
        // At most ten at once, said before anything is looked at.
        let eleven = Array(repeating: "/tmp/x", count: MCPUploadFiles.maxFiles + 1)
        if case .success = MCPCommand.parse("upload_file", ["paths": .array(eleven.map { .string($0) })]) { Issue.record("too many files") }
        if case .success = MCPCommand.parse("upload_file", ["paths": []]) { Issue.record("no files") }
        #expect(try MCPCommand.parse("upload_file", ["paths": ["/tmp/a.txt"], "ref": "e3"]).get() == .upload(nil, .ref("e3"), paths: ["/tmp/a.txt"]))
    }
}

/// The page script's part: the files set on an input or dropped on a zone, with the events a page listens for.
@MainActor
struct MCPUploadPageTests {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private func page(_ html: String) async -> (WKWebView, Loading) {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://example.com/"))
        }
        return (webView, loading)
    }

    static let form = """
    <title>Upload</title>
    <script>window.seen = [];</script>
    <form>
      <input id="one" type="file" oninput="seen.push('input')" onchange="seen.push('change:' + this.files[0].name + ':' + this.files[0].size + ':' + this.files[0].type)">
      <input id="many" type="file" multiple onchange="seen.push('many:' + this.files.length)">
      <input id="folder" type="file" webkitdirectory>
      <div class="picker"><button id="choose" type="button" onclick="this.nextElementSibling.click()">Choose a file</button><input id="hidden" type="file" hidden onchange="seen.push('hidden:' + this.files[0].name)"></div>
      <label id="label" for="one">Attach</label>
    </form>
    <div id="zone" style="width:200px;height:100px" ondragover="event.preventDefault()"
         ondrop="event.preventDefault(); seen.push('drop:' + event.dataTransfer.files.length + ':' + event.dataTransfer.files[0].name)">Drop files here</div>
    <div id="plain" style="width:200px;height:100px">Not a zone</div>
    """

    private func files(_ names: [String]) -> [[String: Any]] {
        names.map { ["name": $0, "type": "text/plain", "lastModified": 0, "data": Data("hello".utf8).base64EncodedString()] }
    }

    private func upload(_ args: [String: Any], _ names: [String], in webView: WKWebView) async -> Result<[String: Any], MCPArgumentError> {
        var args = args
        args["count"] = names.count
        args["origin"] = "https://example.com"
        args["files"] = files(names)
        return await MCPPageScript.run("upload", args, in: webView)
    }

    private func seen(_ webView: WKWebView) async throws -> [String] {
        try await webView.evaluateJavaScript("seen") as? [String] ?? []
    }

    @Test func setsFilesAndFiresInputAndChange() async throws {
        let (webView, loading) = await page(Self.form)
        _ = loading
        // Asked first: what it is, and nothing changed.
        let check = try await MCPPageScript.run("upload", ["selector": "#one", "check": true, "count": 1], in: webView).get()
        #expect(check["via"] as? String == "input" && check["origin"] as? String == "https://example.com")
        #expect(try await seen(webView).isEmpty)
        let done = try await upload(["selector": "#one"], ["notes.txt"], in: webView).get()
        #expect(done["via"] as? String == "input" && done["files"] as? Int == 1)
        #expect(try await seen(webView) == ["input", "change:notes.txt:5:text/plain"])
        #expect(try await webView.evaluateJavaScript("document.querySelector('#one').files[0].name") as? String == "notes.txt")
        // Several on a multiple input; one input takes one file only.
        _ = try await upload(["selector": "#many"], ["a.txt", "b.txt"], in: webView).get()
        #expect(try await seen(webView).last == "many:2")
        if case .success = await upload(["selector": "#one"], ["a.txt", "b.txt"], in: webView) { Issue.record("one file only") }
        if case .success = await upload(["selector": "#folder"], ["a.txt"], in: webView) { Issue.record("a folder input") }
        // The button that opens a hidden input, and a label, stand for their input.
        _ = try await upload(["selector": "#choose"], ["c.txt"], in: webView).get()
        #expect(try await seen(webView).last == "hidden:c.txt")
        let labelled = try await upload(["selector": "#label"], ["d.txt"], in: webView).get()
        #expect(labelled["via"] as? String == "input")
        // The page moved on since the person was asked: nothing goes.
        var moved = ["selector": "#one", "count": 1, "origin": "https://other.example", "files": files(["e.txt"])] as [String: Any]
        moved["check"] = nil
        if case .failure(let error) = await MCPPageScript.run("upload", moved, in: webView) { #expect(error.message == "moved") } else { Issue.record("moved") }
        // With no element and several inputs, it asks which.
        if case .success = await upload([:], ["a.txt"], in: webView) { Issue.record("which input") }
    }

    @Test func dropsOnAZone() async throws {
        let (webView, loading) = await page(Self.form)
        _ = loading
        let dropped = try await upload(["selector": "#zone"], ["photo.txt"], in: webView).get()
        #expect(dropped["via"] as? String == "drop")
        #expect(try await seen(webView) == ["drop:1:photo.txt"])
        // Nothing takes a drop there: said so.
        if case .failure(let error) = await upload(["selector": "#plain"], ["photo.txt"], in: webView) {
            #expect(error.message.contains("Nothing on the page took"))
        } else { Issue.record("not a zone") }
    }

    @Test func aClickOnAFileInputSaysToUpload() async throws {
        let (webView, loading) = await page(Self.form)
        _ = loading
        for selector in ["#one", "#label"] {
            let clicked = try await MCPPageScript.run("click", ["selector": selector], in: webView).get()
            #expect(clicked["fileInput"] != nil, "\(selector)")
        }
        #expect(MCPUploadText.fileInput("e4").contains("upload_file with ref e4"))
        // A tool's click or key, and only while it runs, has a chooser refused for it, said once.
        let control = AgentControl()
        let tab = Tab(url: URL(string: "https://example.com"), spaceID: UUID())
        let app = MCPClient(key: "upload-click", name: "Test App")
        #expect(!control.isClicking(tab.id))
        control.began(.clicking(nil), on: tab, by: app)
        #expect(control.isClicking(tab.id))
        control.noteRefusedChooser(tab.id)
        #expect(control.takeRefusedChooser(tab.id) && !control.takeRefusedChooser(tab.id))
        control.ended(on: tab.id)
        #expect(!control.isClicking(tab.id))
        control.began(.reading, on: tab, by: app)
        #expect(!control.isClicking(tab.id))
        control.reset()
    }
}

/// upload_file through the tools: only given tabs, and only with the person's yes.
@MainActor
@Suite(.serialized)
struct MCPUploadTests {
    private let app = MCPClient(key: "upload-test", name: "Test App")

    private func withWindow(_ body: (BrowserWindowController, TabManager, URL) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let saved = [AIAppsUse.accessKey, AIAppsUse.backgroundKey, AIAppsUse.key].map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved { defaults.set(value, forKey: key) }
            MCPBrowser.testWindows = nil
            MCPUpload.testAnswer = nil
            AgentControl.shared.reset()
        }
        defaults.set(true, forKey: AIAppsUse.accessKey)
        AIAppsUse.write(.givenTabs)
        AgentControl.shared.reset()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        _ = manager.newTab(url: URL(string: "https://front.example/"), spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        MCPBrowser.testWindows = [controller]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MCPUpload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("hello".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        try await body(controller, manager, folder)
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// `base` loaded in a tab in front and given to AI apps, for the real card.
    private func front(_ base: URL, in manager: TabManager) async -> Tab {
        let tab = manager.newTab(url: base, select: true)
        let page = tab.ensureWebView()
        #expect(await until(10) { !page.isLoading && page.title == "Upload" })
        AgentControl.shared.give(tab, isPrivate: false)
        return tab
    }

    /// Small files at `names` in `folder`, their paths.
    private func write(_ names: [String], in folder: URL) throws -> [String] {
        try names.map { name in
            let file = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("hello".utf8).write(to: file)
            return file.path
        }
    }

    /// Allow on the card showing, pressed until it takes it (not in its first second).
    private func allow(remember: Bool = false, in controller: BrowserWindowController) async {
        let waiting = PermissionPrompt.questionsWaiting(in: controller)
        #expect(await until {
            PermissionPrompt.debugAnswer(PermissionAnswer(action: "allow", remember: remember), in: controller)
            return PermissionPrompt.questionsWaiting(in: controller) < waiting
        })
    }

    private final class Access { var isOn = true }

    /// Every permission question in the window, up or waiting its turn.
    private func cards(in controller: BrowserWindowController) -> [PermissionPrompt] {
        controller.promptOverlay.subviews.compactMap { $0 as? PermissionPrompt }.filter { !$0.dismissing }
    }

    private func file(_ name: String, in folder: URL) -> MCPUploadFiles.File {
        MCPUploadFiles.File(url: folder.appendingPathComponent(name), name: name, size: 5, type: "text/plain")
    }

    private func said(_ result: MCPToolResult) -> String {
        result.content.compactMap { $0["text"]?.string }.joined() + (result.structured?.text ?? "")
    }

    @Test func allowedUploadSetsTheFiles() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = manager.newTab(url: base, select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            var asked: [(String, [String])] = []
            MCPUpload.testAnswer = { site, files in asked.append((site, files)); return .allowed }
            let path = folder.appendingPathComponent("notes.txt").path
            let result = await MCPBrowser.run(.upload(Scripting.id(for: tab.id), .selector("#one"), paths: [path]), client: app)
            #expect(!result.isError, "\(said(result))")
            #expect(asked.count == 1 && asked.first?.0 == "127.0.0.1" && asked.first?.1 == ["notes.txt"])
            #expect(result.structured?["via"]?.string == "input" && result.structured?["names"] == ["notes.txt"])
            let seen = try await tab.webView?.evaluateJavaScript("seen") as? [String]
            #expect(seen == ["input", "change:notes.txt:5:text/plain"])
            // Allowed for this site until Zigzag quits: not asked again, and Stop ends it.
            let origin = base.absoluteString.hasSuffix("/") ? String(base.absoluteString.dropLast()) : base.absoluteString
            AgentControl.shared.allowUploads(app, to: origin)
            MCPUpload.testAnswer = { _, _ in Issue.record("asked again"); return .declined }
            #expect(!(await MCPBrowser.run(.upload(Scripting.id(for: tab.id), .selector("#many"), paths: [path, path]), client: app)).isError)
            AgentControl.shared.release(app)
            #expect(!AgentControl.shared.mayUpload(app, to: origin))
        }
    }

    @Test func deniedUploadSendsNothing() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = manager.newTab(url: base, select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            let path = folder.appendingPathComponent("notes.txt").path
            for answer in [MCPUpload.Answer.declined, .unanswered] {
                MCPUpload.testAnswer = { _, _ in answer }
                let result = await MCPBrowser.run(.upload(Scripting.id(for: tab.id), .selector("#one"), paths: [path]), client: app)
                #expect(result.isError)
                #expect(said(result) == (answer == .declined ? MCPUploadText.declined(site: "127.0.0.1") : MCPUploadText.unanswered(site: "127.0.0.1", after: 50)))
            }
            let seen = try await tab.webView?.evaluateJavaScript("seen") as? [String]
            #expect(seen == [])
            // A refused path is said before anyone is asked.
            MCPUpload.testAnswer = { _, _ in Issue.record("asked about a refused file"); return .allowed }
            let refused = await MCPBrowser.run(.upload(Scripting.id(for: tab.id), nil, paths: [Paths.support.appendingPathComponent("Library.json").path]), client: app)
            #expect(refused.isError && said(refused).contains("never uploads from"))
            let folderRefused = await MCPBrowser.run(.upload(Scripting.id(for: tab.id), nil, paths: [folder.path]), client: app)
            #expect(folderRefused.isError && said(folderRefused).contains("is a folder"))
        }
    }

    /// Two uploads asked at once: Allow covers only the files its card names, and the others get a card of their own.
    @Test func eachSetOfFilesHasItsOwnQuestion() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let id = Scripting.id(for: tab.id)
            // Several files in each, and one name in two folders.
            for (these, those) in [(["a.txt", "b.txt"], ["c.txt", "d.txt"]), (["one/report.txt"], ["two/report.txt"])] {
                let paths = try write(these, in: folder), others = try write(those, in: folder)
                let first = Task { await MCPBrowser.run(.upload(id, .selector("#many"), paths: paths), client: app) }
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                let second = Task { await MCPBrowser.run(.upload(id, .selector("#many"), paths: others), client: app) }
                #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 2 }, "\(those) shared the card of \(these)")
                await allow(in: controller)
                let allowed = await first.value
                #expect(!allowed.isError, "\(said(allowed))")
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                PermissionPrompt.debugAnswer(PermissionAnswer(action: "deny", remember: false), in: controller)
                #expect(said(await second.value) == MCPUploadText.declined(site: "127.0.0.1"))
            }
            let seen = try await tab.webView?.evaluateJavaScript("seen") as? [String]
            #expect(seen == ["many:2", "many:1"])
        }
    }

    /// The height `label`'s whole text takes at its width.
    private func needed(_ label: Label) -> CGFloat {
        let probe = NSTextField(wrappingLabelWithString: label.stringValue)
        probe.font = label.font
        return probe.sizeThatFits(NSSize(width: label.frame.width, height: 10_000)).height
    }

    /// The card is as tall as its files need: a line for each of ten, and all of a question with one long name.
    @Test func theCardShowsEveryFile() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let origin = try #require(SiteOrigin.of(base))
            let ten = (1...10).map { "Report \($0).pdf" }, long = "Quarterly report for the whole finance team, signed copy.pdf"
            for names in [ten, [long]] {
                let files = names.map { MCPUploadFiles.File(url: folder.appendingPathComponent($0), name: $0, size: 5, type: "application/pdf") }
                let app = MCPClient(key: "upload-test", name: "An App With Quite a Long Name")
                let asked = Task { await MCPUpload.ask(client: app, origin: origin, site: "uploads.example.com", files: files, tab: tab, in: controller) { true } }
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                let card = try #require(controller.promptOverlay.subviews.compactMap { $0 as? PermissionPrompt }.first { !$0.isHidden && !$0.dismissing })
                card.layoutSubtreeIfNeeded()
                // A panel holds its parts in its surface.
                let parts = card.subviews.flatMap(\.subviews)
                let labels = parts.compactMap { $0 as? Label }
                let question = try #require(labels.first { $0.stringValue.hasSuffix("uploads.example.com?") })
                #expect(question.frame.height >= needed(question), "\(question.frame) needs \(needed(question))")
                if names.count > 1 {
                    let list = try #require(labels.first { $0.stringValue == names.joined(separator: "\n") })
                    #expect(list.frame.height >= needed(list), "\(list.frame) needs \(needed(list))")
                    #expect(list.frame.minY >= question.frame.maxY)
                    let buttons = parts.compactMap { $0 as? PillButton }
                    #expect(buttons.count == 2 && buttons.allSatisfy { $0.frame.minY >= list.frame.maxY && $0.frame.maxY <= card.bounds.maxY })
                } else {
                    #expect(question.stringValue.contains(long))
                }
                PermissionPrompt.debugAnswer(nil, in: controller)
                #expect(await asked.value == .declined)
            }
        }
    }

    /// In the lower page of a split, ten files' card moves up so its answers stay in the window; a short one stays at
    /// its page's top.
    @Test func theCardStaysInTheWindow() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let above = try #require(manager.selectedTab)
            let tab = await front(base, in: manager)
            manager.makeSplit(above, with: tab, vertical: true)
            controller.window?.setContentSize(NSSize(width: 900, height: 540))
            controller.root.layoutSubtreeIfNeeded()
            let origin = try #require(SiteOrigin.of(base))
            let window = controller.promptOverlay.bounds, gap = Tokens.Space.x3
            for count in [1, 10] {
                let files = (1...count).map { file("Report \($0).txt", in: folder) }
                let asked = Task { await MCPUpload.ask(client: app, origin: origin, site: "127.0.0.1", files: files, tab: tab, in: controller) { true } }
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                let card = try #require(cards(in: controller).first)
                let page = try #require(controller.pageFrame(showing: tab))
                let top = page.minY + controller.promptTopRoom(for: tab) + gap
                #expect(page.minY > window.midY - gap, "\(page) isn't the lower page of \(window)")
                #expect(card.frame.minY >= gap && card.frame.maxY <= window.maxY - gap, "\(count): \(card.frame) in \(window)")
                #expect(count == 1 ? card.frame.minY == top : card.frame.minY < top, "\(count): \(card.frame) from \(top)")
                PermissionPrompt.debugAnswer(nil, in: controller)
                #expect(await asked.value == .declined)
            }
        }
    }

    /// The very same upload asked twice shares one card; another app, site or file never does.
    @Test func onlyTheSameUploadSharesAQuestion() {
        func key(_ paths: [String], app: MCPClient, origin: String = "https://example.com") -> String {
            MCPUpload.answerKey(client: app, origin: origin, files: paths.map {
                MCPUploadFiles.File(url: URL(fileURLWithPath: $0), name: ($0 as NSString).lastPathComponent, size: 5, type: "text/plain")
            })
        }
        let one = key(["/x/report.pdf"], app: app)
        #expect(one == key(["/x/report.pdf"], app: app))
        #expect(one != key(["/y/report.pdf"], app: app))
        #expect(one != key(["/x/report.pdf", "/y/report.pdf"], app: app))
        #expect(one != key(["/x/report.pdf"], app: app, origin: "https://other.example"))
        #expect(one != key(["/x/report.pdf"], app: MCPClient(key: "another", name: app.name)))
    }

    /// Don't ask again, checked while another upload to the site waits behind: that one is allowed with it, its card
    /// never up.
    @Test func dontAskAgainAnswersTheQuestionBehind() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let id = Scripting.id(for: tab.id)
            let paths = try write(["a.txt", "b.txt"], in: folder), others = try write(["c.txt"], in: folder)
            let first = Task { await MCPBrowser.run(.upload(id, .selector("#many"), paths: paths), client: app) }
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            let second = Task { await MCPBrowser.run(.upload(id, .selector("#many"), paths: others), client: app) }
            #expect(await until { cards(in: controller).count == 2 })
            let behind = try #require(cards(in: controller).first { $0.isHidden })
            await allow(remember: true, in: controller)
            #expect(behind.isHidden)
            #expect(await until { PermissionPrompt.questionsWaiting(in: controller) == 0 })
            PermissionPrompt.debugAnswer(nil, in: controller)
            let results = [await first.value, await second.value]
            #expect(results.allSatisfy { !$0.isError }, "\(results.map(said))")
        }
    }

    /// The question waits 50 seconds, or what a slow page left of the call, and says how long it was.
    @Test func theQuestionNeverOutlastsTheCall() async throws {
        let now = Date()
        #expect(MCPUploadFiles.answerTime(since: now, now: now) == 50)
        #expect(MCPUploadFiles.answerTime(since: now.addingTimeInterval(-20), now: now) == 35)
        #expect(MCPUploadFiles.answerTime(since: now.addingTimeInterval(-45), now: now) == 10)
        #expect(MCPUploadFiles.answerTime(since: now.addingTimeInterval(-90), now: now) == 0)
        #expect(MCPUploadText.unanswered(site: "example.com", after: 34.8).contains("in 35 seconds"))
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let file = MCPUploadFiles.File(url: folder.appendingPathComponent("notes.txt"), name: "notes.txt", size: 5, type: "text/plain")
            let origin = try #require(SiteOrigin.of(base))
            let asked = Task { await MCPUpload.ask(client: app, origin: origin, site: "127.0.0.1", files: [file], tab: tab, in: controller, wait: 1) { true } }
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(await until { !PermissionPrompt.isShowing(in: controller) })
            PermissionPrompt.debugAnswer(nil, in: controller)
            #expect(await asked.value == .unanswered)
        }
    }

    /// AI apps turned off, or the tab taken back, while the question is up: it goes, and nothing is uploaded or kept.
    @Test func theQuestionGoesWithStopAndTakeBack() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let id = Scripting.id(for: tab.id), origin = try #require(SiteOrigin.of(base))
            let path = folder.appendingPathComponent("notes.txt").path
            let control = AgentControl.shared
            let ends: [() -> Void] = [{ control.takeBack(tab.id) }, { control.reset() }]
            for end in ends {
                control.give(tab, isPrivate: false)
                let upload = Task { await MCPBrowser.run(.upload(id, .selector("#one"), paths: [path]), client: app) }
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                end()
                #expect(!PermissionPrompt.isShowing(in: controller))
                PermissionPrompt.debugAnswer(nil, in: controller)
                let result = await upload.value
                #expect(result.isError && said(result) == MCPSafety.message(.notGiven), "\(said(result))")
            }
            // Allow, pressed just as the app loses the tab, keeps nothing for later.
            let access = Access()
            let file = MCPUploadFiles.File(url: URL(fileURLWithPath: path), name: "notes.txt", size: 5, type: "text/plain")
            let asked = Task { await MCPUpload.ask(client: app, origin: origin, site: "127.0.0.1", files: [file], tab: tab, in: controller) { access.isOn } }
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            access.isOn = false
            await allow(remember: true, in: controller)
            #expect(await asked.value == .declined)
            #expect(!control.mayUpload(app, to: origin))
            let seen = try await tab.webView?.evaluateJavaScript("seen") as? [String]
            #expect(seen == [])
        }
    }

    /// The app lost the tab before its question was asked, or while it waited behind another: no card comes up for it.
    @Test func noQuestionOnceTheAppLostTheTab() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let origin = try #require(SiteOrigin.of(base))
            let access = Access()
            @MainActor func ask(_ name: String, wait: TimeInterval) async -> MCPUpload.Answer {
                await MCPUpload.ask(client: app, origin: origin, site: "127.0.0.1", files: [file(name, in: folder)], tab: tab, in: controller,
                                    wait: wait) { access.isOn }
            }
            let first = Task { await ask("a.txt", wait: 30) }
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            let second = Task { await ask("b.txt", wait: 30) }
            #expect(await until { cards(in: controller).count == 2 })
            let behind = try #require(cards(in: controller).first { $0.isHidden })
            access.isOn = false
            PermissionPrompt.debugAnswer(nil, in: controller)
            #expect(behind.isHidden)
            #expect(await first.value == .declined)
            #expect(await second.value == .declined)

            var asked = false
            let waiting = PermissionPrompt.waitingChanged.observe { if PermissionPrompt.questionsWaiting(in: controller) > 0 { asked = true } }
            defer { waiting.cancel() }
            #expect(await ask("c.txt", wait: 1) == .declined)
            #expect(!asked)
        }
    }

    /// The tab taken back after Allow, while the files are read: nothing reaches the page.
    @Test func takenBackDuringTheReadUploadsNothing() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            // Runs once the tool waits for the files.
            MCPUpload.testAnswer = { _, _ in
                Task { AgentControl.shared.takeBack(tab.id) }
                return .allowed
            }
            let path = folder.appendingPathComponent("notes.txt").path
            let result = await MCPBrowser.run(.upload(Scripting.id(for: tab.id), .selector("#one"), paths: [path]), client: app)
            #expect(result.isError && said(result) == MCPSafety.message(.notGiven), "\(said(result))")
            let seen = try await tab.webView?.evaluateJavaScript("seen") as? [String]
            #expect(seen == [])
        }
    }

    /// The tab taken back after Allow, while the page's own question blocks it: nothing reaches the page once it's answered.
    @Test func takenBackWhileThePageIsBlockedUploadsNothing() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = await front(base, in: manager)
            let page = try #require(tab.webView)
            defer { PageDialogSheet.debugConfirm() }
            MCPUpload.testAnswer = { _, _ in
                page.evaluateJavaScript("confirm('Go on?')", completionHandler: nil)
                return .allowed
            }
            let path = folder.appendingPathComponent("notes.txt").path
            let upload = Task { await MCPBrowser.run(.upload(Scripting.id(for: tab.id), .selector("#one"), paths: [path]), client: app) }
            try #require(await until { PageDialogSheet.isUp(on: page) })
            // The files are read by now, and what goes to the page is on its way.
            try await Task.sleep(for: .milliseconds(300))
            AgentControl.shared.takeBack(tab.id)
            PageDialogSheet.debugConfirm()
            let result = await upload.value
            #expect(result.isError && said(result) == MCPSafety.message(.notGiven), "\(said(result))")
            let seen = try await page.evaluateJavaScript("seen") as? [String]
            #expect(seen == [])
        }
    }

    /// The app clicks a button that opens the page's hidden file input: no file panel, and the answer says what to use.
    @Test func aClickThatAsksForAFileOpensNoPanel() async throws {
        let server = try PageServer(MCPUploadPageTests.form)
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager, folder in
            let tab = manager.newTab(url: base, select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            let id = Scripting.id(for: tab.id)
            let clicked = await MCPBrowser.run(.click(id, .selector("#choose")), client: app)
            #expect(!clicked.isError, "\(said(clicked))")
            #expect(clicked.structured?["file_chooser"]?.string == MCPUploadText.chooserRefused)
            #expect(controller.window?.attachedSheet == nil)
            // The input itself isn't clicked at all.
            let input = await MCPBrowser.run(.click(id, .selector("#one")), client: app)
            #expect(input.isError && said(input).contains("upload_file"))
        }
    }

    @Test func ungivenTabRefused() async throws {
        try await withWindow { controller, manager, folder in
            let mine = manager.newTab(url: URL(string: "https://mine.example/"), select: false)
            MCPUpload.testAnswer = { _, _ in Issue.record("asked for a tab not given"); return .allowed }
            let id = Scripting.id(for: mine.id)
            let result = await MCPBrowser.run(.upload(id, nil, paths: [folder.appendingPathComponent("notes.txt").path]), client: app)
            #expect(result.isError && said(result) == MCPSafety.noTab(id))
        }
    }

    /// The card: the app, the site and the files in its words; no default answer, and Allow waits a second.
    @Test func theCardNamesTheAppSiteAndFiles() {
        #expect(MCPUploadWords.question(app: "Test App", site: "example.com", files: ["report.pdf"]) == "Let Test App upload “report.pdf” to example.com")
        #expect(MCPUploadWords.question(app: nil, site: "example.com", files: ["a.png", "b.png"]) == "Let an AI app upload these files to example.com")
        #expect(MCPUploadWords.detail(files: ["a.png", "b.png"]) == "a.png\nb.png")
        #expect(MCPUploadWords.detail(files: ["a.png"]) == nil)
        // A long name keeps its ending, and no name makes a line of its own.
        let long = String(repeating: "a", count: 240) + ".pdf"
        #expect(MCPUploadWords.clipped(long).count == 60 && MCPUploadWords.clipped(long).hasSuffix("a.pdf"))
        #expect(MCPUploadWords.detail(files: [long, "b\nc.png"]) == long + "\nb c.png")
        #expect(SignInCard.allowDelay == 1)
        // Escape is Don't Allow (nothing answered is no); Return answers only on a card with a default.
        #expect(PermissionPrompt.keyAction(keyCode: 53, modified: false, focused: false) == .cancel)
        #expect(AIUseDoing(.upload(1, nil, paths: ["/x/report.pdf"]))?.sentence("Test App") == "Test App is uploading “report.pdf”")
        #expect(AIUseDoing(.upload(1, nil, paths: ["/x/a", "/x/b"]))?.sentence("Test App") == "Test App is uploading files")
    }
}

/// Serves one page at any address, at once.
nonisolated private final class PageServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.page-server")

    init(_ body: String) throws {
        listener = try NWListener(using: .tcp, on: .any)
        let queue = queue
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() { listener.cancel() }
}
