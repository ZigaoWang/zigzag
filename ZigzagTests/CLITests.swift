import Foundation
import Testing
@testable import Zigzag

/// The `zigzag` command (#214): reading its command line, what it sends, and what it prints for each answer.
struct CLITests {
    private func tool(_ words: String...) -> (String, [String: JSON])? {
        guard case .success(let invocation) = CLIParser.parse(words, workingDirectory: "/Users/me/project"),
              case .tool(let name, let arguments) = invocation.action else { return nil }
        return (name, arguments)
    }

    private func usageError(_ words: String...) -> String? {
        if case .failure(let error) = CLIParser.parse(words) { return error.message }
        return nil
    }

    // MARK: Arguments

    @Test func eachCommandRunsItsTool() {
        #expect(tool("tabs")! == ("list_tabs", [:]))
        #expect(tool("open", "example.com")! == ("open_tab", ["url": "example.com"]))
        #expect(tool("open", "-b", "example.com")! == ("open_tab", ["url": "example.com", "background": true]))
        #expect(tool("go", "https://example.com")! == ("navigate", ["url": "https://example.com"]))
        #expect(tool("back")! == ("go_back", [:]))
        #expect(tool("forward", "--tab", "4")! == ("go_forward", ["id": 4]))
        #expect(tool("reload")! == ("reload", [:]))
        #expect(tool("switch", "7")! == ("activate_tab", ["id": 7]))
        #expect(tool("close", "7")! == ("close_tab", ["id": 7]))
        #expect(tool("release", "--tab", "7")! == ("release_tab", ["id": 7]))
        #expect(tool("read", "--max", "5000")! == ("read_page", ["max_chars": 5000]))
        #expect(tool("links", "--max=20")! == ("get_links", ["max": 20]))
        #expect(tool("snapshot", "-i")! == ("snapshot", ["filter": "interactive"]))
        #expect(tool("snapshot", "e40", "--depth", "3", "--max", "2000")! == ("snapshot", ["ref": "e40", "depth": 3, "max_chars": 2000]))
        #expect(tool("screenshot")! == ("screenshot", [:]))
        #expect(tool("click", "e12")! == ("click", ["ref": "e12"]))
        #expect(tool("click", "--text", "Sign in")! == ("click", ["text": "Sign in"]))
        #expect(tool("type", "e14", "hello", "--submit")! == ("type", ["ref": "e14", "text": "hello", "submit": true]))
        #expect(tool("type", "#q", "more", "--append")! == ("type", ["selector": "#q", "text": "more", "clear": false]))
        #expect(tool("scroll", "-600")! == ("scroll", ["dy": -600]))
        #expect(tool("scroll", "300", "e9")! == ("scroll", ["dy": 300, "ref": "e9"]))
        #expect(tool("wait", "Results")! == ("wait_for", ["text": "Results"]))
        #expect(tool("wait", "--gone", "Loading", "--timeout", "8000")! == ("wait_for", ["text_gone": "Loading", "timeout_ms": 8000]))
        #expect(tool("wait", "--selector-gone", ".spinner")! == ("wait_for", ["selector_gone": ".spinner"]))
        #expect(tool("wait", "--load")! == ("wait_for", ["load": true]))
        #expect(tool("press", "Enter")! == ("press_key", ["key": "Enter"]))
        #expect(tool("press", "a", "e3", "--mod", "meta,shift")! == ("press_key", ["key": "a", "ref": "e3", "modifiers": ["meta", "shift"]]))
        #expect(tool("sign-in", "github.com", "--reason", "To read your issues")! == ("request_sign_in", ["site": "github.com", "reason": "To read your issues"]))
    }

    /// A target that looks like a ref is one; anything else is a CSS selector, never guessed at.
    @Test func refsAndSelectors() {
        #expect(CLIParser.isRef("e12") && CLIParser.isRef("e123456789"))
        #expect(!CLIParser.isRef("e") && !CLIParser.isRef("E12") && !CLIParser.isRef("e12x") && !CLIParser.isRef("e1234567890"))
        #expect(CLIParser.target("e5") == ["ref": "e5"])
        #expect(CLIParser.target("button.primary") == ["selector": "button.primary"])
        #expect(tool("click", "e12x")! == ("click", ["selector": "e12x"]))
        #expect(usageError("snapshot", "#main")?.contains("isn't a ref") == true)
    }

    @Test func optionsGoAnywhere() {
        let a = CLIParser.parse(["--json", "snapshot", "-i", "--tab", "3"])
        let b = CLIParser.parse(["snapshot", "--tab=3", "-i", "--json"])
        #expect(a == b)
        guard case .success(let invocation) = a else { Issue.record("not parsed"); return }
        #expect(invocation.json && invocation.action == .tool("snapshot", ["id": 3, "filter": "interactive"]))
        // After --, words that start with a dash are text.
        #expect(tool("type", "e2", "--", "-5 degrees")! == ("type", ["ref": "e2", "text": "-5 degrees"]))
        if case .success(let shot) = CLIParser.parse(["screenshot", "-o", "page.png"]) { #expect(shot.output == "page.png") }
    }

    @Test func mistakesAreSaid() {
        #expect(usageError("fly")?.contains("Unknown command") == true)
        #expect(usageError("open")?.contains("needs an address") == true)
        #expect(usageError("type", "e3")?.contains("needs the text") == true)
        #expect(usageError("close", "first")?.contains("is a number") == true)
        #expect(usageError("read", "--tab", "0")?.contains("is a number") == true)
        #expect(usageError("read", "--max", "lots")?.contains("whole number") == true)
        #expect(usageError("tabs", "--tab", "2")?.contains("doesn't take --tab") == true)
        #expect(usageError("click", "e1", "--submit")?.contains("doesn't take --submit") == true)
        #expect(usageError("wait", "a", "--load")?.contains("takes one of") == true)
        #expect(usageError("wait")?.contains("takes one of") == true)
        #expect(usageError("reload", "now")?.contains("didn't expect now") == true)
        #expect(usageError("click", "e1", "--mod", "shift")?.contains("--mod is for zigzag press") == true)
        #expect(usageError("snapshot", "--frobnicate")?.contains("Unknown option") == true)
        #expect(usageError("read", "--max")?.contains("needs a value") == true)
        #expect(usageError("scroll", "down")?.contains("takes points") == true)
    }

    @Test func helpVersionAndSkillNeedNoZigzag() {
        #expect(CLIParser.parse([]) == .success(CLIInvocation(action: .help)))
        #expect(CLIParser.parse(["help"]) == .success(CLIInvocation(action: .help)))
        #expect(CLIParser.parse(["click", "--help"]) == .success(CLIInvocation(action: .help)))
        #expect(CLIParser.parse(["--version"]) == .success(CLIInvocation(action: .version)))
        #expect(CLIParser.parse(["skill"]) == .success(CLIInvocation(action: .skill)))
    }

    /// Files to upload go as whole paths, as the server takes them; ~/ it reads itself.
    @Test func uploadPathsAreMadeWhole() {
        #expect(tool("upload", "report.pdf", "../shared/a.png", "~/b.txt", "/tmp/c", "--to", "e20")!
                == ("upload_file", ["paths": ["/Users/me/project/report.pdf", "/Users/me/shared/a.png", "~/b.txt", "/tmp/c"], "ref": "e20"]))
    }

    /// The command runs only the MCP server's tools, and has one for each of them.
    @Test func everyCommandIsAServerTool() {
        let served = Set(MCPTools.names + ["release_tab", "request_sign_in"])
        let run = Set(CLIParser.commands.compactMap(\.tool))
        #expect(run == served)
        for command in CLIParser.commands {
            #expect(CLIText.help.contains(command.name), "help leaves out \(command.name)")
        }
        let skill = CLIText.skill(version: "1.2.3")
        #expect(skill.hasPrefix("---\nname: zigzag\ndescription: "))
        #expect(skill.contains("# zigzag 1.2.3"))
        for command in CLIParser.commands where command.tool != nil && !["switch", "close", "forward", "reload", "sign-in"].contains(command.name) {
            #expect(skill.contains("zigzag \(command.name)"), "the skill leaves out \(command.name)")
        }
    }

    // MARK: What goes over the socket

    @Test func theRequestIsTheServersOwn() async {
        let bytes = CLIWire.request(tool: "click", arguments: ["ref": "e12"], version: "1.0.0")
        var reader = HTTPRequestReader()
        reader.append(bytes)
        guard case .request(let request) = reader.next() else { Issue.record("not a request"); return }
        #expect(request.method == "POST" && request.path == MCPEndpoint.path && request.header("mcp-name") == "click")
        #expect(request.header("authorization") == nil)
        let endpoint = MCPEndpoint(token: MCPServerTests.token, runner: MCPServerTests.StubRunner(), serverVersion: "1.0")
        // Without being the command, it's a request with no key.
        #expect(await endpoint.handle(request).status == 401)
        let command = MCPClient(key: "cli:zigzag", name: "Command Line Tool")
        let echo = CLIWire.request(tool: "echo", arguments: ["ref": "e12"], version: "1.0.0")
        var again = HTTPRequestReader()
        again.append(echo)
        guard case .request(let call) = again.next() else { Issue.record("not a request"); return }
        let response = await endpoint.handle(call, command: command)
        guard case .answer(let answer) = CLIWire.answer(response.serialized(keepAlive: false)) else { Issue.record("not read back"); return }
        #expect(answer.status == 200)
        #expect(answer.body?["result"]?["structuredContent"]?["client"] == "Command Line Tool")
        #expect(answer.body?["result"]?["structuredContent"]?["arguments"]?["ref"] == "e12")
    }

    @Test func answersAreReadWhole() {
        let whole = HTTPResponse.json(200, ["jsonrpc": "2.0", "id": 1, "result": ["content": []]]).serialized(keepAlive: false)
        #expect(CLIWire.answer(whole.prefix(10)) == .incomplete)
        #expect(CLIWire.answer(whole.dropLast(3)) == .incomplete)
        guard case .answer(let answer) = CLIWire.answer(whole) else { Issue.record("not read"); return }
        #expect(answer.status == 200 && answer.body?["id"] == 1)
        #expect(CLIWire.answer(Data("SSH-2.0\r\n\r\n".utf8)) == .invalid)
        #expect(CLIWire.answer(Data("HTTP/1.1 200 OK\r\nContent-Length: 99999999999\r\n\r\n".utf8)) == .invalid)
    }

    @Test func theAppIsFoundFromItsCommand() {
        #expect(CLIWire.appBundle(ofExecutable: "/Applications/Zigzag.app/Contents/Helpers/zigzag")?.path == "/Applications/Zigzag.app")
        #expect(CLIWire.appBundle(ofExecutable: "/Users/me/.local/bin/zigzag") == nil)
        #expect(CLIWire.appBundle(ofExecutable: "/Applications/Zigzag.app/Contents/MacOS/zigzag") == nil)
        #expect(CLIWire.supportFolderName(bundleID: "wang.zigao.zigzag") == "Zigzag")
        #expect(CLIWire.supportFolderName(bundleID: "wang.zigao.zigzag.dev") == "Zigzag Dev")
    }

    // MARK: What it prints

    private func answer(_ result: MCPToolResult, tag: String = "t4g") -> CLIWire.Answer {
        CLIWire.Answer(status: 200, body: ["jsonrpc": "2.0", "id": 1, "result": .object(result.markedAsPageContent(tag: tag).json)])
    }

    /// A snapshot prints as Zigzag wrote it: refs as they are, the page's words still fenced as the sites'.
    @Test func snapshotsPrintAsWritten() {
        let written = "Page \"Sign in\" at \"https://example.com/login\"\n\n- textbox \"Email\" [ref=e3]\n- button \"Sign in\" [ref=e6]"
        let result = MCPToolResult(content: [["type": "text", "text": .string(written)]], structured: ["title": "Sign in", "refs": 2, "truncated": false])
        let out = CLIOutput.outcome(answer(result), tool: "snapshot", json: false)
        #expect(out.exit == .done && out.stderr.isEmpty)
        #expect(out.stdout == MCPToolResult.pageContentNote(tag: "t4g") + "\n<page-content-t4g>\n" + written + "\n</page-content-t4g>\n")
        #expect(CLIOutput.fence(of: String(out.stdout.dropLast()))?.tag == "t4g")
    }

    /// Data prints as lines, inside the same fence.
    @Test func dataPrintsAsLinesInsideTheFence() {
        let tabs = MCPToolResult.data(["tabs": [["id": 3, "title": "Docs", "url": "https://a.dev/", "active": true, "window": 1, "space": "Work", "loading": false],
                                                ["id": 9, "title": "Mail", "url": "https://m.dev/", "active": false, "window": 2, "space": "", "loading": true]]])
        let out = CLIOutput.outcome(answer(tabs), tool: "list_tabs", json: false)
        let lines = out.stdout.components(separatedBy: "\n")
        #expect(lines[1] == "<page-content-t4g>" && lines[4] == "</page-content-t4g>")
        #expect(lines[2] == "3 *  Docs  https://a.dev/  (space Work)")
        #expect(lines[3] == "9  Mail  https://m.dev/  (window 2, loading)")
        let page = MCPToolResult.data(["title": "T", "url": "https://a.dev/", "text": "One\nTwo", "fields": [["name": "q", "value": "x"]]])
        let read = CLIOutput.outcome(answer(page), tool: "read_page", json: false).stdout
        #expect(read.contains("\ntitle: T\nurl: https://a.dev/\nfields:\n- name: q, value: x\ntext:\nOne\nTwo\n</page-content-t4g>"))
        // Zigzag's own words aren't fenced.
        let own = CLIOutput.outcome(answer(.text("Stopped.")), tool: "reload", json: false)
        #expect(own.stdout == "Stopped.\n")
    }

    /// What a page asked and was dismissed comes after the answer's data, not as the data again.
    @Test func aDismissedDialogIsSaidOnceAfterTheAnswer() {
        let clicked = MCPToolResult.data(["clicked": "button Delete"])
        let told = MCPBrowser.telling(clicked, of: [(kind: "confirm", message: "Delete it?", page: "https://a.dev/")])
        let out = CLIOutput.outcome(answer(told), tool: "click", json: false).stdout
        #expect(out.components(separatedBy: "clicked: button Delete").count == 2)
        #expect(out.components(separatedBy: "No one was there to answer").count == 2)
        #expect(out.components(separatedBy: "\n<page-content-t4g>\n").count == 3 && out.hasSuffix("</page-content-t4g>\n"))
    }

    /// Several pictures taken in one second are several files.
    @Test func picturesTakenAtOnceHaveNamesOfTheirOwn() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let names = (0..<20).map { _ in CLIOutput.pictureName(at: now) }
        #expect(Set(names).count == 20)
        #expect(names.allSatisfy { $0.hasPrefix("zigzag-screenshot-2026-12-") && $0.hasSuffix(".png") && !$0.contains(":") })
    }

    @Test func jsonIsTheWholeAnswer() {
        let result = MCPToolResult.data(["closed": true])
        let out = CLIOutput.outcome(answer(result), tool: "close_tab", json: true)
        let printed = JSON.parse(Data(out.stdout.utf8))
        #expect(printed?["structuredContent"]?["pageContent"] == ["closed": true] && printed?["content"]?.array?.count == 1)
        #expect(printed?["resultType"] == nil && out.exit == .done)
    }

    @Test func exitCodesMeanOneThingEach() {
        let stale = CLIOutput.outcome(answer(.pageError("That ref changed. Take a new snapshot.")), tool: "click", json: false)
        #expect(stale.exit == .commandFailed && stale.stdout.isEmpty && stale.stderr.contains("Take a new snapshot."))
        let stopped = CLIWire.Answer(status: 403, body: RPCError.response(id: nil, code: RPCError.invalidRequest, message: "Forbidden: the person stopped AI apps."))
        #expect(CLIOutput.outcome(stopped, tool: "click", json: false) == CLIOutcome(stderr: "Forbidden: the person stopped AI apps.", exit: .refused))
        let unoffered = CLIWire.Answer(status: 200, body: RPCError.response(id: 1, code: RPCError.invalidParams, message: "Unknown tool: release_tab"))
        let notHere = CLIOutput.outcome(unoffered, tool: "release_tab", json: false)
        #expect(notHere.exit == .refused && notHere.stderr.contains("AI apps can use"))
        let odd = CLIWire.Answer(status: 200, body: ["jsonrpc": "2.0", "id": 1])
        #expect(CLIOutput.outcome(odd, tool: "reload", json: false).exit == .failed)
        #expect(CLIExit.done.rawValue == 0 && CLIExit.commandFailed.rawValue == 1 && CLIExit.usage.rawValue == 2
                && CLIExit.unreachable.rawValue == 3 && CLIExit.refused.rawValue == 4 && CLIExit.failed.rawValue == 5)
    }

    @Test func picturesGoToAFile() {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let result = MCPToolResult(content: [["type": "image", "data": .string(png.base64EncodedString()), "mimeType": "image/png"],
                                             ["type": "text", "text": "The page as it shows."]], fromPages: false)
        let shot = answer(result)
        #expect(CLIOutput.picture(in: shot) == png)
        let out = CLIOutput.outcome(shot, tool: "screenshot", json: false, picturePath: "/tmp/p.png")
        #expect(out.stdout == "Saved the picture to /tmp/p.png\nThe page as it shows.\n")
        let json = JSON.parse(Data(CLIOutput.outcome(shot, tool: "screenshot", json: true, picturePath: "/tmp/p.png").stdout.utf8))
        #expect(json?["content"]?.array?.first?["file"] == "/tmp/p.png" && json?["content"]?.array?.first?["data"] == nil)
    }
}
