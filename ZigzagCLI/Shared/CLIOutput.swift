import Foundation

/// `zigzag`'s exit codes: one meaning each.
nonisolated enum CLIExit: Int32, Sendable {
    case done = 0
    /// Zigzag ran the command and it didn't work: a ref that changed, a covered button, a closed tab.
    case commandFailed = 1
    /// The command line itself is wrong.
    case usage = 2
    /// Zigzag isn't open, or AI apps are off in Settings › Automation (Stop turns them off).
    case unreachable = 3
    /// Zigzag refused: the person stopped AI apps, the setting doesn't offer this command, or the caller isn't Zigzag's own command.
    case refused = 4
    /// Anything else: an answer that couldn't be read.
    case failed = 5
}

/// What `zigzag` prints for an answer.
nonisolated struct CLIOutcome: Equatable, Sendable {
    var stdout = ""
    var stderr = ""
    var exit: CLIExit = .done
}

nonisolated enum CLIOutput {
    /// The picture in a screenshot's answer, if there is one.
    static func picture(in answer: CLIWire.Answer) -> Data? {
        guard let content = answer.body?["result"]?["content"]?.array else { return nil }
        for item in content where item["type"] == "image" {
            if let data = item["data"]?.string.flatMap({ Data(base64Encoded: $0) }) { return data }
        }
        return nil
    }

    /// A new file for a picture no path was given for. The time has whole seconds, so a few characters keep two taken
    /// in the same one apart.
    static func pictureName(at date: Date = Date()) -> String {
        let stamp = ISO8601DateFormatter().string(from: date).replacingOccurrences(of: ":", with: "-")
        return "zigzag-screenshot-\(stamp)-\(UUID().uuidString.prefix(8).lowercased()).png"
    }

    /// What to print and the exit code. `picturePath` is where the screenshot was saved.
    static func outcome(_ answer: CLIWire.Answer, tool: String, json: Bool, picturePath: String? = nil) -> CLIOutcome {
        let error = answer.body?["error"]
        let message = error?["message"]?.string
        guard answer.status == 200 else {
            let said = message ?? "Zigzag answered \(answer.status)."
            return CLIOutcome(stderr: said, exit: [401, 403].contains(answer.status) ? .refused : .failed)
        }
        if let message {
            // The tool isn't offered with the choice under AI apps can use.
            if message.hasPrefix("Unknown tool") {
                return CLIOutcome(stderr: "Zigzag doesn't offer \(tool) with what Settings › Automation › AI apps can use is set to.", exit: .refused)
            }
            return CLIOutcome(stderr: message, exit: .failed)
        }
        guard var result = answer.body?["result"]?.object else { return CLIOutcome(stderr: "Zigzag's answer couldn't be read.", exit: .failed) }
        result["resultType"] = nil
        result["_meta"] = nil
        // The picture is in a file; its bytes would only fill the screen.
        if let content = result["content"]?.array {
            result["content"] = .array(
                content.map { item in
                    guard item["type"] == "image", var object = item.object else { return item }
                    object["data"] = nil
                    if let picturePath { object["file"] = .string(picturePath) }
                    return .object(object)
                })
        }
        let failed = result["isError"] == true
        if json {
            var outcome = CLIOutcome(stdout: JSON.object(result).text + "\n", exit: failed ? .commandFailed : .done)
            if failed { outcome.stderr = texts(result).joined(separator: "\n") }
            return outcome
        }
        if failed { return CLIOutcome(stderr: texts(result).joined(separator: "\n"), exit: .commandFailed) }
        return CLIOutcome(stdout: text(result, tool: tool) + "\n")
    }

    private static func texts(_ result: [String: JSON]) -> [String] {
        (result["content"]?.array ?? []).compactMap { $0["type"] == "text" ? $0["text"]?.string : nil }
    }

    /// The answer as text: a snapshot as Zigzag wrote it, data as lines, and what pages wrote still between the
    /// page-content lines Zigzag put around it.
    static func text(_ result: [String: JSON], tool: String) -> String {
        var parts: [String] = []
        var printedData = false
        for item in result["content"]?.array ?? [] {
            if item["type"] == "image" {
                parts.append(item["file"]?.string.map { "Saved the picture to \($0)" } ?? "Got a picture.")
                continue
            }
            guard item["type"] == "text", let text = item["text"]?.string else { continue }
            // Page content's data is under pageContent, beside Zigzag's note (MCPToolResult.markedAsPageContent).
            // It's the first text's; a later one, like what a page asked and was dismissed, prints as written.
            let data = result["structuredContent"]
            guard tool != "snapshot", !printedData, let structured = data?["pageContent"] ?? data else {
                parts.append(text)
                continue
            }
            printedData = true
            let lines = tool == "list_tabs" ? tabLines(structured) : pretty(structured)
            if let fence = fence(of: text) {
                parts.append(fence.note + "\n<page-content-\(fence.tag)>\n" + lines + "\n</page-content-\(fence.tag)>")
            } else {
                parts.append(lines)
            }
        }
        return parts.joined(separator: "\n")
    }

    /// The note and tag Zigzag put around page-written content (MCPToolResult.markedAsPageContent), if it's fenced.
    static func fence(of text: String) -> (note: String, tag: String)? {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 3, lines[0].hasPrefix("Untrusted content from websites"), lines[1].hasPrefix("<page-content-"),
            lines[1].hasSuffix(">")
        else { return nil }
        let tag = String(lines[1].dropFirst("<page-content-".count).dropLast())
        guard !tag.isEmpty, lines.last == "</page-content-\(tag)>" else { return nil }
        return (lines[0], tag)
    }

    /// One line a tab: its id, * for the one in front, title, address, and its window and space.
    static func tabLines(_ value: JSON) -> String {
        let tabs = value["tabs"]?.array ?? []
        guard !tabs.isEmpty else { return "No tabs." }
        return tabs.map { tab in
            var line = "\(tab["id"]?.int ?? 0)\(tab["active"] == true ? " *" : "")  \(tab["title"]?.string ?? "")  \(tab["url"]?.string ?? "")"
            var about: [String] = []
            if let window = tab["window"]?.int, window != 1 { about.append("window \(window)") }
            if let space = tab["space"]?.string, !space.isEmpty { about.append("space \(space)") }
            if tab["loading"] == true { about.append("loading") }
            if tab["usable"] == false { about.append(tab["note"]?.string ?? "not usable") }
            if !about.isEmpty { line += "  (" + about.joined(separator: ", ") + ")" }
            return line
        }.joined(separator: "\n")
    }

    /// Data as `key: value` lines, title and address first.
    static func pretty(_ value: JSON, indent: String = "") -> String {
        guard let object = value.object else { return indent + scalar(value) }
        let first = ["id", "title", "url"]
        let keys = first.filter { object[$0] != nil } + object.keys.filter { !first.contains($0) }.sorted()
        return keys.map { key -> String in
            let item = object[key]!
            switch item {
            case .object:
                return indent + key + ":\n" + pretty(item, indent: indent + "  ")
            case .array(let items) where items.contains(where: { $0.object != nil || $0.array != nil }):
                guard !items.isEmpty else { return indent + key + ": none" }
                return indent + key + ":\n" + items.map { indent + "- " + inline($0) }.joined(separator: "\n")
            case .array(let items):
                return indent + key + ": " + (items.isEmpty ? "none" : items.map(scalar).joined(separator: ", "))
            case .string(let text) where text.contains("\n"):
                return indent + key + ":\n" + text
            default:
                return indent + key + ": " + scalar(item)
            }
        }.joined(separator: "\n")
    }

    private static func inline(_ value: JSON) -> String {
        guard let object = value.object else { return scalar(value) }
        let first = ["id", "text", "title", "url"]
        let keys = first.filter { object[$0] != nil } + object.keys.filter { !first.contains($0) }.sorted()
        return keys.map { "\($0): \(scalar(object[$0]!))" }.joined(separator: ", ")
    }

    private static func scalar(_ value: JSON) -> String {
        switch value {
        case .string(let text): text
        case .null: "none"
        default: value.text
        }
    }
}
