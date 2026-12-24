import Darwin
import Foundation
import Security

/// The `zigzag` command's way in (#214): a socket in Zigzag's folder, there only while the HTTP server is, that only
/// Zigzag's own signed command may use. Its requests go to the same endpoint, past the same checks and to the same
/// tools; being that command stands in for the key, which it never reads.
nonisolated final class MCPSocketServer: @unchecked Sendable {
    /// At most this many commands at once.
    static let maxConnections = 16
    /// How long a request may take to arrive whole.
    static let requestTimeout: TimeInterval = 15

    let endpoint: MCPEndpoint
    let path: String
    /// Whether the far end of a connection is Zigzag's own command. Tests put in their own.
    private let isTrusted: @Sendable (Int32) -> Bool
    private let queue = DispatchQueue(label: "app.zigzag.mcp.socket", qos: .userInitiated)
    private var listener: DispatchSourceRead?
    private var clients: Set<Int32> = []
    /// Who the command is, as the strip names it.
    private let client: MCPClient

    init(path: String, endpoint: MCPEndpoint, client: MCPClient, isTrusted: @escaping @Sendable (Int32) -> Bool = MCPCommandCheck.isZigzagCommand) {
        self.path = path
        self.endpoint = endpoint
        self.client = client
        self.isTrusted = isTrusted
    }

    /// Listens; false when the socket can't be made.
    @discardableResult
    func start() -> Bool {
        queue.sync { startOnQueue() }
    }

    private func startOnQueue() -> Bool {
        guard listener == nil else { return true }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        // One left by a Zigzag that didn't quit cleanly; anything that isn't a socket is left alone.
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFSOCK else { return false }
            unlink(path)
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            close(fd)
            unlink(path)
            return false
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptAll(fd) }
        source.setCancelHandler { close(fd) }
        listener = source
        source.resume()
        return true
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            // Commands under way are cut off too.
            clients.forEach { shutdown($0, SHUT_RDWR) }
            unlink(path)
        }
    }

    /// As Zigzag quits: its file goes, without waiting on a command under way.
    func removeFile() { unlink(path) }

    private func acceptAll(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            // Accepted sockets take the listener's non-blocking mode; each command is read with blocking reads.
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            guard clients.count < Self.maxConnections else { close(client); continue }
            // Another program, even one of yours: refused before it's read.
            guard isTrusted(client) else {
                let refusal = HTTPResponse.json(403, RPCError.response(id: nil, code: RPCError.invalidRequest,
                                                                       message: "Forbidden: only Zigzag's own zigzag command may use this socket."))
                Self.write(refusal.serialized(keepAlive: false), to: client)
                close(client)
                continue
            }
            clients.insert(client)
            serve(client)
        }
    }

    private func serve(_ fd: Int32) {
        let endpoint = self.endpoint, caller = self.client
        DispatchQueue.global(qos: .userInitiated).async {
            switch Self.readRequest(fd) {
            case .request(let request):
                Task {
                    let response = await endpoint.handle(request, command: caller)
                    self.finish(fd, with: response)
                }
            case .failure(let status):
                self.finish(fd, with: .json(status, RPCError.response(id: nil, code: RPCError.invalidRequest, message: HTTPResponse.reason(status))))
            case .incomplete, nil:
                self.finish(fd, with: nil)
            }
        }
    }

    private func finish(_ fd: Int32, with response: HTTPResponse?) {
        if let response { Self.write(response.serialized(keepAlive: false), to: fd) }
        queue.async {
            self.clients.remove(fd)
            close(fd)
        }
    }

    /// The request, read with blocking reads on a worker thread, given up after `requestTimeout`.
    private static func readRequest(_ fd: Int32) -> HTTPRequestReader.Outcome? {
        var wait = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var reader = HTTPRequestReader()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        let deadline = Date(timeIntervalSinceNow: requestTimeout)
        while Date() < deadline {
            let count = read(fd, &buffer, buffer.count)
            if count < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { continue }
            guard count > 0 else { return nil }
            guard reader.append(Data(buffer[0..<count])) else { return .failure(413) }
            switch reader.next() {
            case .incomplete: continue
            case let outcome: return outcome
            }
        }
        return .failure(408)
    }

    private static func write(_ data: Data, to fd: Int32) {
        var wait = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var sent = 0
        data.withUnsafeBytes { raw in
            while sent < data.count {
                let wrote = Darwin.write(fd, raw.baseAddress! + sent, data.count - sent)
                if wrote <= 0 { return }
                sent += wrote
            }
        }
    }
}

/// Whether a socket's far end is Zigzag's own `zigzag` command: the same user, signed by the same team as this
/// Zigzag, with the command's identifier. Checked by the kernel's audit token, not a path or a pid that could be reused.
nonisolated enum MCPCommandCheck {
    /// The command's signing identifier for an app with this bundle id.
    static func identifier(forApp bundleID: String) -> String { bundleID + ".cli" }

    /// The requirement the command must meet, or nil when this Zigzag has no team (an unsigned or ad-hoc build): then
    /// no program is trusted.
    static func requirementText(bundleID: String?, team: String?) -> String? {
        guard let bundleID, !bundleID.isEmpty, let team, !team.isEmpty,
              team.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return "identifier \"\(identifier(forApp: bundleID))\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }

    /// This Zigzag's signing team.
    static let team: String? = {
        var me: SecCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(me, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any] else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }()

    /// An immutable CF object, made once.
    nonisolated(unsafe) private static let requirement: SecRequirement? = {
        guard let text = requirementText(bundleID: Bundle.main.bundleIdentifier, team: team) else { return nil }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }()

    static func isZigzagCommand(_ fd: Int32) -> Bool {
        guard let requirement else { return false }
        var credentials = xucred()
        var size = socklen_t(MemoryLayout<xucred>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERCRED, &credentials, &size) == 0, credentials.cr_uid == geteuid() else { return false }
        var token = audit_token_t()
        size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return false }
        let data = withUnsafeBytes(of: &token) { Data($0) }
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: data] as CFDictionary, [], &code) == errSecSuccess,
              let code else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}
