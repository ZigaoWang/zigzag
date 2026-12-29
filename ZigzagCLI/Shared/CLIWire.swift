import Foundation

/// What `zigzag` and Zigzag say to each other: an MCP request over the socket in Zigzag's folder, the same bytes the
/// HTTP server reads, on MCP 2026-07-28 so each call stands alone.
nonisolated enum CLIWire {
    /// The socket's name in Zigzag's folder in Application Support.
    static let socketName = "MCP Socket"
    static let protocolVersion = "2026-07-28"
    /// The most of an answer read back; a screenshot is the largest there is.
    static let maxAnswerBytes = 64 * 1024 * 1024

    /// Zigzag's folder for an app with this bundle id: the dev build keeps its own, as Paths does.
    static func supportFolderName(bundleID: String?) -> String {
        (bundleID ?? "").hasSuffix(".dev") ? "Zigzag Dev" : "Zigzag"
    }

    /// The app a `zigzag` binary at this (link-resolved) path belongs to: …/Zigzag.app/Contents/Helpers/zigzag.
    static func appBundle(ofExecutable path: String) -> URL? {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let helpers = url.deletingLastPathComponent()
        let contents = helpers.deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers", contents.lastPathComponent == "Contents",
            contents.deletingLastPathComponent().pathExtension == "app"
        else { return nil }
        return contents.deletingLastPathComponent()
    }

    /// One tools/call, as an HTTP request.
    static func request(tool: String, arguments: [String: JSON], version: String) -> Data {
        let meta: JSON = [
            "io.modelcontextprotocol/protocolVersion": .string(protocolVersion),
            "io.modelcontextprotocol/clientInfo": ["name": "zigzag", "version": .string(version)],
            "io.modelcontextprotocol/clientCapabilities": [:],
        ]
        let body: JSON = [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": .string(tool), "arguments": .object(arguments), "_meta": meta],
        ]
        let bytes = body.data
        let head =
            "POST /mcp HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nAccept: application/json\r\n"
            + "MCP-Protocol-Version: \(protocolVersion)\r\nMcp-Method: tools/call\r\nMcp-Name: \(tool)\r\n"
            + "Content-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + bytes
    }

    struct Answer: Equatable, Sendable {
        var status: Int
        var body: JSON?
    }

    enum Read: Equatable, Sendable {
        case incomplete
        case answer(Answer)
        case invalid
    }

    /// The server's answer, once all of it is here.
    static func answer(_ bytes: Data) -> Read {
        guard let end = bytes.range(of: Data("\r\n\r\n".utf8)) else { return bytes.count > 64 * 1024 ? .invalid : .incomplete }
        guard let head = String(data: bytes[bytes.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ", maxSplits: 2)
        guard start.count >= 2, start[0].hasPrefix("HTTP/1."), let status = Int(start[1]) else { return .invalid }
        var length = 0
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            if line[..<colon].lowercased() == "content-length" {
                guard let value = Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)), value >= 0,
                    value <= maxAnswerBytes
                else { return .invalid }
                length = value
            }
        }
        let bodyStart = end.upperBound
        guard bytes.endIndex - bodyStart >= length else { return .incomplete }
        let body = Data(bytes[bodyStart..<(bodyStart + length)])
        return .answer(Answer(status: status, body: body.isEmpty ? nil : JSON.parse(body)))
    }
}
