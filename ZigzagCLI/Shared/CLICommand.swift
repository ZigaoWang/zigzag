import Foundation

/// What `zigzag` was asked to do: one of the MCP server's tools with its arguments, or something it answers itself.
/// Plain data, read from the command line before anything is sent, so it's tested on its own.
nonisolated struct CLIInvocation: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        /// A tool on Zigzag's MCP server, by its MCP name.
        case tool(String, [String: JSON])
        case help
        case version
        case skill
    }

    var action: Action
    /// The tool's whole answer as JSON, in place of text.
    var json = false
    /// Where `screenshot` saves its picture; nil picks a file in the temporary folder.
    var output: String?
}

nonisolated struct CLIUsageError: Error, Equatable, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
}

nonisolated enum CLIParser {
    /// A ref from `snapshot`, as the server takes them (MCPTarget.refPattern).
    static func isRef(_ text: String) -> Bool { text.range(of: #"^e[0-9]{1,9}$"#, options: .regularExpression) != nil }

    /// A ref when it looks like one, else a CSS selector.
    static func target(_ text: String) -> [String: JSON] { isRef(text) ? ["ref": .string(text)] : ["selector": .string(text)] }

    /// The commands and the tool each runs, for help and the skill.
    static let commands: [(name: String, tool: String?)] = [
        ("tabs", "list_tabs"), ("open", "open_tab"), ("go", "navigate"), ("back", "go_back"), ("forward", "go_forward"),
        ("reload", "reload"), ("switch", "activate_tab"), ("close", "close_tab"), ("read", "read_page"), ("links", "get_links"),
        ("snapshot", "snapshot"), ("screenshot", "screenshot"), ("click", "click"), ("type", "type"), ("scroll", "scroll"),
        ("wait", "wait_for"), ("press", "press_key"), ("upload", "upload_file"), ("release", "release_tab"),
        ("sign-in", "request_sign_in"), ("skill", nil), ("help", nil), ("version", nil),
    ]

    static func parse(_ arguments: [String], workingDirectory: String = FileManager.default.currentDirectoryPath) -> Result<CLIInvocation, CLIUsageError> {
        do { return .success(try read(arguments, workingDirectory: workingDirectory)) } catch let error as CLIUsageError {
            return .failure(error)
        } catch { return .failure(CLIUsageError("\(error)")) }
    }

    private static func read(_ arguments: [String], workingDirectory: String) throws -> CLIInvocation {
        var words: [String] = []
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var modifiers: [String] = []
        var json = false
        var onlyWords = false
        // Options that take a value, by every name they go by.
        let valued: [String: String] = ["--tab": "tab", "-t": "tab", "--max": "max", "--depth": "depth", "--ref": "ref",
                                        "--output": "output", "-o": "output", "--text": "text", "--gone": "gone",
                                        "--selector": "selector", "--selector-gone": "selector-gone", "--timeout": "timeout",
                                        "--to": "to", "--reason": "reason", "--mod": "mod"]
        let switches: [String: String] = ["--json": "json", "--background": "background", "-b": "background",
                                          "--interactive": "interactive", "-i": "interactive", "--submit": "submit",
                                          "--append": "append", "--load": "load", "--help": "help", "-h": "help",
                                          "--version": "version"]
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            index += 1
            if onlyWords || !word.hasPrefix("-") || word == "-" || Double(word) != nil {
                words.append(word)
                continue
            }
            if word == "--" { onlyWords = true; continue }
            var name = word, inline: String?
            if word.hasPrefix("--"), let equals = word.firstIndex(of: "=") {
                name = String(word[..<equals])
                inline = String(word[word.index(after: equals)...])
            }
            if let key = valued[name] {
                let value: String
                if let inline { value = inline } else {
                    guard index < arguments.count else { throw CLIUsageError("\(name) needs a value.") }
                    value = arguments[index]
                    index += 1
                }
                if key == "mod" { modifiers.append(contentsOf: value.split(separator: ",").map { $0.lowercased() }) } else {
                    guard options[key] == nil else { throw CLIUsageError("\(name) was given twice.") }
                    options[key] = value
                }
            } else if let key = switches[name], inline == nil {
                if key == "json" { json = true } else { flags.insert(key) }
            } else {
                throw CLIUsageError("Unknown option \(word). Run zigzag help.")
            }
        }

        if flags.contains("version") { return CLIInvocation(action: .version) }
        guard let command = words.first, !flags.contains("help") else { return CLIInvocation(action: .help) }
        var rest = Array(words.dropFirst())

        func integer(_ key: String, _ name: String) throws -> Int? {
            guard let text = options[key] else { return nil }
            guard let value = Int(text) else { throw CLIUsageError("\(name) takes a whole number, not \(text).") }
            return value
        }
        func takeWord(_ what: String) throws -> String {
            guard !rest.isEmpty else { throw CLIUsageError("zigzag \(command) needs \(what). Run zigzag help.") }
            return rest.removeFirst()
        }
        func tabID(_ text: String) throws -> Int {
            guard let id = Int(text), id >= 1 else { throw CLIUsageError("A tab's id is a number from zigzag tabs, not \(text).") }
            return id
        }

        var args: [String: JSON] = [:]
        if let tab = options["tab"] { args["id"] = .int(try tabID(tab)) }
        let tool: String
        // What each command may take, beyond --tab and --json; anything else is a mistake worth saying.
        var allowed: Set<String> = ["tab"]
        var allowedFlags: Set<String> = []

        switch command {
        case "help": return CLIInvocation(action: .help)
        case "version": return CLIInvocation(action: .version)
        case "skill":
            guard rest.isEmpty else { throw CLIUsageError("zigzag skill takes nothing more.") }
            return CLIInvocation(action: .skill)
        case "tabs":
            tool = "list_tabs"
            allowed = []
        case "open":
            tool = "open_tab"
            args["url"] = .string(try takeWord("an address"))
            if flags.contains("background") { args["background"] = true }
            allowed = []
            allowedFlags = ["background"]
        case "go":
            tool = "navigate"
            args["url"] = .string(try takeWord("an address"))
        case "back": tool = "go_back"
        case "forward": tool = "go_forward"
        case "reload": tool = "reload"
        case "switch", "close", "release":
            tool = ["switch": "activate_tab", "close": "close_tab", "release": "release_tab"][command]!
            if args["id"] == nil { args["id"] = .int(try tabID(try takeWord("a tab's id"))) }
        case "read":
            tool = "read_page"
            if let max = try integer("max", "--max") { args["max_chars"] = .int(max) }
            allowed.insert("max")
        case "links":
            tool = "get_links"
            if let max = try integer("max", "--max") { args["max"] = .int(max) }
            allowed.insert("max")
        case "snapshot":
            tool = "snapshot"
            if flags.contains("interactive") { args["filter"] = "interactive" }
            if let depth = try integer("depth", "--depth") { args["depth"] = .int(depth) }
            if let max = try integer("max", "--max") { args["max_chars"] = .int(max) }
            if let ref = options["ref"] ?? (rest.isEmpty ? nil : rest.removeFirst()) {
                guard isRef(ref) else { throw CLIUsageError("\(ref) isn't a ref. Refs look like e12.") }
                args["ref"] = .string(ref)
            }
            allowed.formUnion(["depth", "max", "ref"])
            allowedFlags = ["interactive"]
        case "screenshot":
            tool = "screenshot"
            allowed.insert("output")
        case "click":
            tool = "click"
            if let text = options["text"] {
                args["text"] = .string(text)
            } else {
                args.merge(target(try takeWord("a ref, a CSS selector or --text")), uniquingKeysWith: { $1 })
            }
            allowed.insert("text")
        case "type":
            tool = "type"
            args.merge(target(try takeWord("a ref or a CSS selector, then the text")), uniquingKeysWith: { $1 })
            args["text"] = .string(try takeWord("the text to type"))
            if flags.contains("append") { args["clear"] = false }
            if flags.contains("submit") { args["submit"] = true }
            allowedFlags = ["append", "submit"]
        case "scroll":
            tool = "scroll"
            let amount = try takeWord("how far: points, positive down, negative up")
            guard let dy = Double(amount) else { throw CLIUsageError("zigzag scroll takes points, like 600 or -600, not \(amount).") }
            args["dy"] = dy == dy.rounded() && abs(dy) < 1e9 ? .int(Int(dy)) : .double(dy)
            if !rest.isEmpty { args.merge(target(rest.removeFirst()), uniquingKeysWith: { $1 }) }
        case "wait":
            tool = "wait_for"
            if !rest.isEmpty, options["text"] == nil { options["text"] = rest.removeFirst() }
            let kinds: [(option: String, argument: String)] = [("text", "text"), ("gone", "text_gone"), ("selector", "selector"),
                                                               ("selector-gone", "selector_gone")]
            for kind in kinds { if let value = options[kind.option] { args[kind.argument] = .string(value) } }
            if flags.contains("load") { args["load"] = true }
            let given = kinds.filter { options[$0.option] != nil }.count + (flags.contains("load") ? 1 : 0)
            guard given == 1 else { throw CLIUsageError("zigzag wait takes one of: some text, --gone, --selector, --selector-gone or --load.") }
            if let timeout = try integer("timeout", "--timeout") { args["timeout_ms"] = .int(timeout) }
            allowed.formUnion(["text", "gone", "selector", "selector-gone", "timeout"])
            allowedFlags = ["load"]
        case "press":
            tool = "press_key"
            args["key"] = .string(try takeWord("a key, like Enter, Escape, Tab or Shift+Tab"))
            if !rest.isEmpty { args.merge(target(rest.removeFirst()), uniquingKeysWith: { $1 }) }
            if !modifiers.isEmpty { args["modifiers"] = .array(modifiers.map { .string($0) }) }
        case "upload":
            tool = "upload_file"
            guard !rest.isEmpty else { throw CLIUsageError("zigzag upload needs the files to upload. Run zigzag help.") }
            // Full paths, as the server takes them; ~/ it reads itself.
            args["paths"] = .array(rest.map { path in
                path.hasPrefix("/") || path.hasPrefix("~/") ? .string(path)
                    : .string(URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: workingDirectory, isDirectory: true)).standardizedFileURL.path)
            })
            rest = []
            if let to = options["to"] { args.merge(target(to), uniquingKeysWith: { $1 }) }
            allowed.insert("to")
        case "sign-in":
            tool = "request_sign_in"
            args["site"] = .string(try takeWord("a site, like github.com"))
            if let reason = options["reason"] { args["reason"] = .string(reason) }
            allowed = ["reason"]
        default:
            throw CLIUsageError("Unknown command \(command). Run zigzag help.")
        }

        if command != "press", !modifiers.isEmpty { throw CLIUsageError("--mod is for zigzag press.") }
        if let extra = rest.first { throw CLIUsageError("zigzag \(command) didn't expect \(extra). Run zigzag help.") }
        if let stray = options.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw CLIUsageError("zigzag \(command) doesn't take --\(stray).")
        }
        if let stray = flags.sorted().first(where: { !allowedFlags.contains($0) }) {
            throw CLIUsageError("zigzag \(command) doesn't take --\(stray).")
        }
        return CLIInvocation(action: .tool(tool, args), json: json, output: options["output"])
    }
}
