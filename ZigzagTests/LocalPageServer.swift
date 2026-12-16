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

        static func html(_ text: String) -> Reply { Reply(body: Data(text.utf8)) }
    }

    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.local-page-server")
    /// Connections left waiting, kept so they stay open until the server stops.
    private var held: [NWConnection] = []

    init(_ respond: @escaping @Sendable (_ method: String, _ path: String) -> Reply?) throws {
        listener = try NWListener(using: .tcp, on: .any)
        let queue = queue
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                let words = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: " ")
                guard words.count > 1, let reply = respond(words[0], words[1]) else {
                    self?.held.append(connection)
                    return
                }
                var head = "HTTP/1.1 \(reply.status)\r\n"
                for (name, value) in reply.headers { head += "\(name): \(value)\r\n" }
                // An endless answer says it is far longer than it will ever send, and then streams.
                head += reply.endless ? "Content-Length: 1073741824\r\nConnection: close\r\n\r\n"
                    : "Content-Length: \(reply.body.count)\r\nConnection: close\r\n\r\n"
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

    /// Starts listening; the address is on 127.0.0.1.
    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!)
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
