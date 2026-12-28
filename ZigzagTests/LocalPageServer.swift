import Foundation
import Network

/// A web server on this Mac for tests that load real pages: each request's method and path go to `respond`, and what
/// it returns is sent as the whole reply. Nil leaves the request unanswered, a server that never replies.
nonisolated final class LocalPageServer: @unchecked Sendable {
    struct Reply {
        var status = "200 OK"
        var headers: [String: String] = ["Content-Type": "text/html"]
        var body = Data()
        /// Seconds before anything is sent back, a server slow to answer.
        var delay: Double = 0
        /// Seconds between the headers and the body, a server slow to finish sending.
        var bodyDelay: Double = 0
        /// Sends only this many bytes of the body, then keeps the connection open: a download cut off partway.
        var sendsOnly: Int?
        /// Sends the body again and again with an answer that never ends, until the client goes: a helper that
        /// streams without a last byte.
        var endless = false
        /// How the length is told: a Content-Length, chunked, or not at all (the connection closing ends the body).
        enum Length { case told, chunked, untold }
        var length = Length.told
        /// Sends the body in pieces of `bytes`, `every` so many seconds: a slow download.
        var pace: (bytes: Int, every: Double)?
        /// Sends only the rest when asked for it, so a download stopped partway can go on.
        var resumable = false

        static func html(_ text: String) -> Reply { Reply(body: Data(text.utf8)) }

        /// Only a policy refusal counts as blocked. Inline the half-second silent WAV so the autoplay
        /// check doesn't also depend on WebKit registering a new blob URL.
        static let playsOnItsOwn = html("""
        <!doctype html><title>waiting</title><audio id="a" loop></audio><script>
        const bytes = 8000, b = new ArrayBuffer(44 + bytes), v = new DataView(b);
        const text = (o, t) => { for (let i = 0; i < t.length; i++) v.setUint8(o + i, t.charCodeAt(i)); };
        text(0, 'RIFF'); v.setUint32(4, 36 + bytes, true); text(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);
        v.setUint16(22, 1, true); v.setUint32(24, 8000, true); v.setUint32(28, 16000, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
        text(36, 'data'); v.setUint32(40, bytes, true);
        const a = document.getElementById('a');
        a.src = 'data:audio/wav;base64,' + btoa(String.fromCharCode(...new Uint8Array(b)));
        a.play().then(() => document.title = 'played', error => {
            document.title = error.name === 'NotAllowedError' ? 'blocked' : 'play failed: ' + error.name;
        });
        </script>
        """)

        /// When `resumable`: says so, and leaves out what the request says is there already.
        fileprivate func goingOn(as request: String) -> Reply {
            guard resumable else { return self }
            var reply = self
            reply.headers["Accept-Ranges"] = "bytes"
            reply.headers["ETag"] = "\"file\""
            let range = "range: bytes="
            guard let line = request.components(separatedBy: "\r\n").first(where: { $0.lowercased().hasPrefix(range) }),
                  let start = Int(line.dropFirst(range.count).prefix(while: \.isNumber)), start < body.count else { return reply }
            reply.status = "206 Partial Content"
            reply.headers["Content-Range"] = "bytes \(start)-\(body.count - 1)/\(body.count)"
            reply.body = Data(body.dropFirst(start))
            return reply
        }
    }

    let listener: NWListener
    private let scheme: String
    private let queue = DispatchQueue(label: "zigzag.tests.local-page-server")
    /// Connections left waiting, kept so they stay open until the server stops.
    private var held: [NWConnection] = []

    /// `identity`: served over https with its certificate.
    init(identity: SecIdentity? = nil, _ respond: @escaping @Sendable (_ method: String, _ path: String) -> Reply?) throws {
        var parameters = NWParameters.tcp
        if let identity = identity.flatMap({ sec_identity_create($0) }) {
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
            parameters = NWParameters(tls: tls)
        }
        scheme = identity == nil ? "http" : "https"
        listener = try NWListener(using: parameters, on: .any)
        let queue = queue
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let words = request.components(separatedBy: " ")
                guard words.count > 1, let reply = respond(words[0], words[1])?.goingOn(as: request) else {
                    self?.held.append(connection)
                    return
                }
                var head = "HTTP/1.1 \(reply.status)\r\n"
                for (name, value) in reply.headers { head += "\(name): \(value)\r\n" }
                switch reply.length {
                // An endless answer says it is far longer than it will ever send, and then streams.
                case .told: head += "Content-Length: \(reply.endless ? 1_073_741_824 : reply.body.count)\r\n"
                case .chunked: head += "Transfer-Encoding: chunked\r\n"
                case .untold: break
                }
                head += "Connection: close\r\n\r\n"
                queue.asyncAfter(deadline: .now() + reply.delay) {
                    if reply.endless {
                        // Kept so stopping the server closes it, and its streaming ends with the connection.
                        self?.held.append(connection)
                        let first = Data(head.utf8)
                        connection.send(content: first, completion: .contentProcessed { _ in
                            self?.stream(reply.body, to: connection)
                        })
                        return
                    }
                    if let pace = reply.pace {
                        self?.held.append(connection)
                        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                            self?.drip(reply.body[...], pace: pace, chunked: reply.length == .chunked, to: connection)
                        })
                        return
                    }
                    if let part = reply.sendsOnly {
                        connection.send(content: Data(head.utf8) + reply.body.prefix(part), completion: .contentProcessed { _ in })
                        self?.held.append(connection)
                        return
                    }
                    // The headers go at once, the body later: a download under way while its file changes.
                    if reply.bodyDelay > 0 {
                        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                            queue.asyncAfter(deadline: .now() + reply.bodyDelay) {
                                connection.send(content: reply.body, completion: .contentProcessed { _ in connection.cancel() })
                            }
                        })
                        return
                    }
                    connection.send(content: Data(head.utf8) + reply.body, completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
    }

    /// Sends `body` again and again until the client goes, as a helper that never finishes its answer.
    private func stream(_ body: Data, to connection: NWConnection) {
        connection.send(content: body, completion: .contentProcessed { error in
            guard error == nil else {
                connection.cancel()
                return
            }
            self.stream(body, to: connection)
        })
    }

    /// Sends the rest of a paced body, a piece at a time, then closes.
    private func drip(_ rest: Data.SubSequence, pace: (bytes: Int, every: Double), chunked: Bool, to connection: NWConnection) {
        let piece = rest.prefix(pace.bytes), left = rest.dropFirst(pace.bytes)
        var data = Data(piece)
        if chunked {
            data = Data("\(String(piece.count, radix: 16))\r\n".utf8) + data + Data("\r\n".utf8)
            if left.isEmpty { data += Data("0\r\n\r\n".utf8) }
        }
        connection.send(content: data, completion: .contentProcessed { error in
            guard error == nil, !left.isEmpty else {
                connection.cancel()
                return
            }
            self.queue.asyncAfter(deadline: .now() + pace.every) { self.drip(left, pace: pace, chunked: chunked, to: connection) }
        })
    }

    /// Starts listening; the address is on 127.0.0.1.
    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener, scheme] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "\(scheme)://127.0.0.1:\(listener.port!.rawValue)")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
        queue.sync {
            held.forEach { $0.cancel() }
            held = []
        }
    }
}
