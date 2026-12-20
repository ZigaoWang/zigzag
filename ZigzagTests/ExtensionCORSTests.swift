import Foundation
import Network
import Testing
import WebKit
import os
@testable import Zigzag

/// An extension at WebKit's address (added before #668) reaches a site it has no access to as it would at Chrome's:
/// the request says chrome-extension://<id>, and the site's CORS answer decides, as in Chrome (#1011).
@MainActor
@Suite(.serialized)
struct ExtensionCORSTests {
    private func response(_ headers: [String: String], status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://api.example/")!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    private let origin = "chrome-extension://test"

    private static func write() -> [String: Any] {
        ["method": "PUT", "body": "{}", "headers": [["Content-Type", "application/json"]], "credentials": "include"]
    }

    @Test func onlyAnAnswerAllowingTheOriginIsRead() {
        #expect(ExtensionCORS.allows(response(["Access-Control-Allow-Origin": origin]), origin: origin, credentialed: false))
        #expect(ExtensionCORS.allows(response(["Access-Control-Allow-Origin": "*"]), origin: origin, credentialed: false))
        #expect(!ExtensionCORS.allows(response(["Access-Control-Allow-Origin": "webkit-extension://test"]), origin: origin, credentialed: false))
        #expect(!ExtensionCORS.allows(response([:]), origin: origin, credentialed: false))
        // With cookies: the exact origin and an explicit yes, never a wildcard.
        #expect(ExtensionCORS.allows(response(["Access-Control-Allow-Origin": origin, "Access-Control-Allow-Credentials": "true"]), origin: origin, credentialed: true))
        #expect(!ExtensionCORS.allows(response(["Access-Control-Allow-Origin": origin]), origin: origin, credentialed: true))
        #expect(!ExtensionCORS.allows(response(["Access-Control-Allow-Origin": "*", "Access-Control-Allow-Credentials": "true"]), origin: origin, credentialed: true))
    }

    @Test func aPreflightGoesFirstOnlyWhereTheStandardAsks() {
        #expect(!ExtensionCORS.needsPreflight(method: "GET", headers: [["Accept", "application/json"]]))
        #expect(!ExtensionCORS.needsPreflight(method: "POST", headers: [["Content-Type", "text/plain;charset=UTF-8"]]))
        #expect(!ExtensionCORS.needsPreflight(method: "GET", headers: [["User-Agent", "Zigzag"]]))
        #expect(ExtensionCORS.needsPreflight(method: "PUT", headers: []))
        #expect(ExtensionCORS.needsPreflight(method: "POST", headers: [["Content-Type", "application/json"]]))
        #expect(ExtensionCORS.needsPreflight(method: "GET", headers: [["Authorization", "Bearer x"]]))
        #expect(ExtensionCORS.unsafeHeaderNames([["X-B", "1"], ["Content-Type", "application/json"], ["x-b", "2"]]) == ["content-type", "x-b"])

        let headers = [["Content-Type", "application/json"]]
        let allowed = response(["Access-Control-Allow-Origin": origin, "Access-Control-Allow-Methods": "GET, PUT", "Access-Control-Allow-Headers": "Content-Type"], status: 204)
        #expect(ExtensionCORS.preflightAllows(allowed, origin: origin, credentialed: false, method: "PUT", headers: headers))
        #expect(!ExtensionCORS.preflightAllows(allowed, origin: origin, credentialed: false, method: "DELETE", headers: headers))
        #expect(!ExtensionCORS.preflightAllows(allowed, origin: origin, credentialed: false, method: "PUT", headers: headers + [["X-Other", "1"]]))
        let failed = response(["Access-Control-Allow-Origin": origin, "Access-Control-Allow-Methods": "PUT", "Access-Control-Allow-Headers": "content-type"], status: 403)
        #expect(!ExtensionCORS.preflightAllows(failed, origin: origin, credentialed: false, method: "PUT", headers: headers))
        // A wildcard covers methods and headers only without cookies, and never Authorization.
        let wild = response(["Access-Control-Allow-Origin": origin, "Access-Control-Allow-Credentials": "true", "Access-Control-Allow-Methods": "*", "Access-Control-Allow-Headers": "*"])
        #expect(!ExtensionCORS.preflightAllows(wild, origin: origin, credentialed: true, method: "PUT", headers: headers))
        #expect(ExtensionCORS.preflightAllows(wild, origin: origin, credentialed: false, method: "PUT", headers: headers))
        #expect(!ExtensionCORS.preflightAllows(wild, origin: origin, credentialed: false, method: "GET", headers: [["Authorization", "Bearer x"]]))
    }

    @Test func aPageReadsOnlySafelistedAndExposedHeaders() {
        let headers = [["content-type", "application/json"], ["etag", "\"1\""], ["x-secret", "1"]]
        let answer = response(["Access-Control-Expose-Headers": "ETag"])
        #expect(ExtensionCORS.exposed(headers, response: answer, credentialed: false) == [["content-type", "application/json"], ["etag", "\"1\""]])
        #expect(ExtensionCORS.exposed(headers, response: response(["Access-Control-Expose-Headers": "*"]), credentialed: false) == headers)
        #expect(ExtensionCORS.exposed(headers, response: response(["Access-Control-Expose-Headers": "*"]), credentialed: true) == [["content-type", "application/json"]])
    }

    @Test func onlyCrossSiteCookiesGoWithIt() throws {
        func cookie(_ name: String, secure: Bool, sameSite: String?) throws -> HTTPCookie {
            var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "1", .domain: "api.example", .path: "/"]
            if secure { properties[.secure] = "TRUE" }
            if let sameSite { properties[.init("SameSite")] = sameSite }
            return try #require(HTTPCookie(properties: properties))
        }
        let cookies = [try cookie("none", secure: true, sameSite: "None"), try cookie("lax", secure: true, sameSite: "Lax"),
                       try cookie("strict", secure: true, sameSite: "Strict"), try cookie("plain", secure: false, sameSite: nil)]
        #expect(ExtensionCORS.crossSite(cookies).map(\.name) == ["none"])
    }

    /// Only a Chrome extension at WebKit's address, and only over https, is sent from Chrome's address.
    @Test func onlyAChromeExtensionAtWebKitsAddressIsSentFromChromes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-cors-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        ExtensionStore.rootOverride = folder
        ExtensionStore.forgetWhatWasRead()
        defer {
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            try? FileManager.default.removeItem(at: folder)
        }
        let legacy = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", chrome = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", firefox = "cccccccccccccccccccccccccccccccc"
        ExtensionStore.save(ExtensionStore.Package(version: "1.0"), for: legacy)
        ExtensionStore.save(ExtensionStore.Package(version: "1.0", pageScheme: ExtensionOrigin.chrome), for: chrome)
        ExtensionStore.save(ExtensionStore.Package(version: "1.0", kind: ExtensionKind.firefox.rawValue), for: firefox)
        let api = try #require(URL(string: "https://api.example/v1/user"))
        #expect(BridgeExtensionFetch.sendsFromChromesAddress(api, extensionID: legacy))
        #expect(!BridgeExtensionFetch.sendsFromChromesAddress(api, extensionID: chrome))
        #expect(!BridgeExtensionFetch.sendsFromChromesAddress(api, extensionID: firefox))
        #expect(!BridgeExtensionFetch.sendsFromChromesAddress(try #require(URL(string: "http://api.example/v1/user")), extensionID: legacy))
        #expect(!BridgeExtensionFetch.sendsFromChromesAddress(try #require(URL(string: "http://127.0.0.1:9/")), extensionID: legacy))
    }

    /// The request goes out as Chrome's, and what the site allows is read; what it doesn't is a network error, as in Chrome.
    @Test func aSiteAllowingOnlyChromesAddressAnswersTheExtension() async throws {
        let server = try CORSTestServer(allowed: "chrome-extension://test")
        let base = try await server.start()
        defer { server.listener.cancel() }
        let requests = ExtensionFetchRequests(), store = WKWebsiteDataStore.nonPersistent()
        let answer = try #require(try await requests.crossOrigin(["credentials": "include"], url: base.appendingPathComponent("user"), extensionID: "test",
                                                                 store: store, authorize: { _ in true }) as? [String: Any])
        #expect(answer["status"] as? Int == 200)
        #expect(String(decoding: Data(base64Encoded: answer["body"] as? String ?? "") ?? Data(), as: UTF8.self) == "{\"result\":false}")
        let headers = try #require(answer["headers"] as? [[String]])
        #expect(headers.contains { $0[0] == "etag" } && !headers.contains { $0[0] == "x-internal" })
        #expect(server.seen.withLock { $0 }.last == "GET /user chrome-extension://test")

        // Another extension's origin isn't allowed: the page gets a failed fetch.
        await #expect(throws: BridgeError.self) {
            _ = try await requests.crossOrigin([:], url: base.appendingPathComponent("user"), extensionID: "other", store: store, authorize: { _ in true })
        }
        // A JSON write asks first, then goes; refused first, it never goes.
        _ = try await requests.crossOrigin(Self.write(), url: base.appendingPathComponent("user"), extensionID: "test", store: store, authorize: { _ in true })
        #expect(server.seen.withLock { Array($0.suffix(2)) } == ["OPTIONS /user chrome-extension://test", "PUT /user chrome-extension://test"])
        let before = server.seen.withLock { $0.count }
        await #expect(throws: BridgeError.self) {
            _ = try await requests.crossOrigin(Self.write(), url: base.appendingPathComponent("refuse"), extensionID: "test", store: store, authorize: { _ in true })
        }
        #expect(server.seen.withLock { Array($0.dropFirst(before)) } == ["OPTIONS /refuse chrome-extension://test"])
        // Unloaded meanwhile: nothing goes.
        await #expect(throws: BridgeError.self) {
            _ = try await requests.crossOrigin([:], url: base.appendingPathComponent("user"), extensionID: "test", store: store, authorize: { _ in false })
        }
        #expect(server.seen.withLock { $0.count } == before + 1)
    }
}

/// An API that allows one extension's origin, as Raindrop.io's allows only its Chrome one, and records each request.
nonisolated private final class CORSTestServer: @unchecked Sendable {
    let listener: NWListener
    let seen = OSAllocatedUnfairLock(initialState: [String]())
    private let queue = DispatchQueue(label: "zigzag.tests.cors")

    init(allowed: String) throws {
        listener = try NWListener(using: .tcp, on: .any)
        let queue = queue, seen = seen
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            Self.receive(connection, bytes: Data(), allowed: allowed, seen: seen)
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

    private static func receive(_ connection: NWConnection, bytes: Data, allowed: String, seen: OSAllocatedUnfairLock<[String]>) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, complete, error in
            var bytes = bytes
            if let data { bytes.append(data) }
            guard let boundary = bytes.range(of: Data("\r\n\r\n".utf8)) else {
                if !complete && error == nil && bytes.count < 65536 { receive(connection, bytes: bytes, allowed: allowed, seen: seen) } else { connection.cancel() }
                return
            }
            let lines = String(decoding: bytes[..<boundary.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let length = lines.first { $0.lowercased().hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst("Content-Length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
            guard bytes.count >= boundary.upperBound + length else {
                if !complete && error == nil { receive(connection, bytes: bytes, allowed: allowed, seen: seen) } else { connection.cancel() }
                return
            }
            let words = (lines.first ?? "").components(separatedBy: " ")
            let method = words.first ?? "", path = words.dropFirst().first ?? "/"
            let origin = lines.first { $0.lowercased().hasPrefix("origin:") }.map { $0.dropFirst("Origin:".count).trimmingCharacters(in: .whitespaces) } ?? ""
            seen.withLock { $0.append("\(method) \(path) \(origin)") }
            // As Raindrop's API: the origin echoed only when it's the one allowed.
            var head = "Content-Type: application/json\r\nETag: \"1\"\r\nX-Internal: 1\r\nAccess-Control-Expose-Headers: ETag\r\n"
            if origin == allowed { head += "Access-Control-Allow-Origin: \(origin)\r\nAccess-Control-Allow-Credentials: true\r\n" }
            if method == "OPTIONS", path != "/refuse" { head += "Access-Control-Allow-Methods: GET, PUT, POST\r\nAccess-Control-Allow-Headers: Content-Type\r\n" }
            let body = method == "OPTIONS" ? Data() : Data("{\"result\":false}".utf8)
            let status = method == "OPTIONS" ? "204 No Content" : "200 OK"
            let reply = "HTTP/1.1 \(status)\r\n\(head)Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(reply.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
