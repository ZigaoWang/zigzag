import Darwin
import Foundation
import Testing
@testable import Zigzag

/// The `zigzag` command's socket (#214): only Zigzag's own signed command gets in, its calls go to the same endpoint
/// as AI apps', and Stop and turning AI apps off end it the same way.
@Suite(.serialized)
struct MCPSocketTests {
    nonisolated struct TabsRunner: MCPToolRunner {
        var tools: [JSON] { [["name": "list_tabs", "inputSchema": ["type": "object"]], ["name": "echo", "inputSchema": ["type": "object"]]] }
        func call(_ name: String, arguments: [String: JSON], client: MCPClient) async -> MCPToolResult {
            if name == "list_tabs" { return .data(["tabs": [["id": 5, "title": "Example", "url": "https://example.com/", "active": true, "window": 1]]]) }
            return .data(["client": .string(client.name ?? ""), "key": .string(client.key), "arguments": .object(arguments)])
        }
    }

    private static let command = MCPClient(key: "cli:zigzag", name: "Command Line Tool")

    /// A short folder of its own: a socket's path has to fit in 104 bytes.
    private func folder() -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("zz-" + UUID().uuidString.prefix(8), isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func endpoint() -> MCPEndpoint { MCPEndpoint(token: MCPServerTests.token, runner: TabsRunner(), serverVersion: "1.0") }

    /// Sends the bytes and reads until the server closes; nil if it can't connect.
    private func exchange(_ path: String, _ bytes: Data) -> Data? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: Array(path.utf8))
            raw[path.utf8.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
        var wait = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress!, bytes.count) }
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { break }
            received.append(contentsOf: buffer[0..<count])
        }
        return received
    }

    private func answer(_ data: Data?) -> CLIWire.Answer? {
        guard let data, case .answer(let answer) = CLIWire.answer(data) else { return nil }
        return answer
    }

    /// Any program but the signed command, even one running as you (here, the test host), is refused unread.
    @Test func otherProgramsAreRefused() {
        let path = folder().appendingPathComponent(CLIWire.socketName).path
        let server = MCPSocketServer(path: path, endpoint: endpoint(), client: Self.command)
        #expect(server.start())
        defer { server.stop() }
        let refused = answer(exchange(path, CLIWire.request(tool: "echo", arguments: [:], version: "1")))
        #expect(refused?.status == 403)
        #expect(refused?.body?["error"]?["message"]?.string?.contains("only Zigzag's own zigzag command") == true)
    }

    /// The command's calls take the endpoint's path, as the command, never as an app that named itself so.
    @Test func theCommandUsesTheSameEndpoint() {
        let path = folder().appendingPathComponent(CLIWire.socketName).path
        let endpoint = endpoint()
        let server = MCPSocketServer(path: path, endpoint: endpoint, client: Self.command, isTrusted: { _ in true })
        #expect(server.start())
        defer { server.stop() }
        let mode = (try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int) ?? 0
        #expect(mode == 0o600)
        let echoed = answer(exchange(path, CLIWire.request(tool: "echo", arguments: ["ref": "e4"], version: "1")))
        #expect(echoed?.status == 200)
        #expect(echoed?.body?["result"]?["structuredContent"]?["key"] == "cli:zigzag")
        #expect(echoed?.body?["result"]?["structuredContent"]?["client"] == "Command Line Tool")
        // Stop: the same refusal as for every AI app.
        endpoint.refuseAll()
        let stopped = answer(exchange(path, CLIWire.request(tool: "echo", arguments: [:], version: "1")))
        #expect(stopped?.status == 403)
        #expect(stopped.map { CLIOutput.outcome($0, tool: "echo", json: false).exit } == .refused)
    }

    /// Sessions and the older versions are for apps; the command sends each call alone.
    @Test func theCommandHasNoSessions() async {
        let initialize: JSON = ["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18", "clientInfo": ["name": "x"]]]
        let request = HTTPRequest(method: "POST", path: "/mcp", headers: ["host": "localhost", "content-type": "application/json"], body: initialize.data)
        #expect(await endpoint().handle(request, command: Self.command).status == 400)
        // And an app over HTTP is never the command, whatever it calls itself.
        let endpoint = endpoint()
        let named = HTTPRequest(method: "POST", path: "/mcp",
                                headers: ["host": "127.0.0.1", "content-type": "application/json", "authorization": "Bearer \(MCPServerTests.token)",
                                          "mcp-protocol-version": "2026-07-28", "mcp-method": "tools/call", "mcp-name": "echo"],
                                body: JSON.object(["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                                   "params": ["name": "echo", "_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                                                                                        "io.modelcontextprotocol/clientInfo": ["name": "zigzag"]]]]).data)
        let response = JSON.parse(await endpoint.handle(named).body)
        #expect(response?["result"]?["structuredContent"]?["key"] == "app:zigzag")
    }

    /// Turned off, nothing is there to connect to, and a socket left from before is replaced, not reused.
    @Test func stoppingRemovesTheSocket() {
        let path = folder().appendingPathComponent(CLIWire.socketName).path
        let server = MCPSocketServer(path: path, endpoint: endpoint(), client: Self.command, isTrusted: { _ in true })
        #expect(server.start())
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(exchange(path, Data("x".utf8)) == nil)
        // A file that isn't a socket is never deleted to make room.
        FileManager.default.createFile(atPath: path, contents: Data("mine".utf8))
        #expect(!MCPSocketServer(path: path, endpoint: endpoint(), client: Self.command).start())
        #expect(FileManager.default.contents(atPath: path) == Data("mine".utf8))
    }

    /// Quitting leaves no socket behind.
    @Test func quittingRemovesTheSocket() {
        let path = folder().appendingPathComponent(CLIWire.socketName).path
        let server = MCPSocketServer(path: path, endpoint: endpoint(), client: Self.command, isTrusted: { _ in true })
        #expect(server.start())
        server.removeFile()
        #expect(!FileManager.default.fileExists(atPath: path))
        server.stop()
    }

    @Test func theRequirementNamesTheTeamAndTheCommand() {
        #expect(MCPCommandCheck.requirementText(bundleID: "wang.zigao.zigzag", team: "432GL3WKY2")
                == #"identifier "wang.zigao.zigzag.cli" and anchor apple generic and certificate leaf[subject.OU] = "432GL3WKY2""#)
        // Without a team (an ad-hoc build) no program is trusted.
        #expect(MCPCommandCheck.requirementText(bundleID: "wang.zigao.zigzag", team: nil) == nil)
        #expect(MCPCommandCheck.requirementText(bundleID: "wang.zigao.zigzag", team: "\" or true") == nil)
        #expect(MCPCommandCheck.requirementText(bundleID: nil, team: "432GL3WKY2") == nil)
    }

    /// The real command, signed in this build, through the real check: what an agent's shell runs.
    @Test(.enabled(if: MCPCommandCheck.team != nil, "needs a build signed with a team"))
    func theSignedCommandGetsIn() throws {
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/zigzag")
        try #require(FileManager.default.isExecutableFile(atPath: binary.path))
        let data = folder()
        let server = MCPSocketServer(path: data.appendingPathComponent(CLIWire.socketName).path, endpoint: endpoint(), client: Self.command)
        #expect(server.start())
        defer { server.stop() }
        func run(_ arguments: [String]) throws -> (Int32, String, String) {
            let process = Process()
            process.executableURL = binary
            process.arguments = arguments
            process.environment = ["ZIGZAG_DATA_DIR": data.path, "HOME": NSHomeDirectory()]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            try process.run()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                    String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        }
        let (status, out, err) = try run(["tabs"])
        #expect(status == 0, "\(err)")
        // The stand-in runner doesn't fence page content as the browser's does.
        #expect(out == "5 *  Example  https://example.com/\n")
        // Usage mistakes never reach Zigzag.
        #expect(try run(["fly"]).0 == 2)
        // Off: no socket.
        server.stop()
        #expect(try run(["tabs"]).0 == 3)
    }
}
