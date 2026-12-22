import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A slow download's row counts what has come, whether or not the server says how big the file is (#1040).
@MainActor
@Suite(.serialized)
struct DownloadProgressTests {
    nonisolated private static let size = 2_400_000

    /// `/told/`, `/untold/`, `/chunked/` and `/gzip/`: the same file, 80 KB every tenth of a second.
    nonisolated private static func respond(_ path: String) -> LocalPageServer.Reply {
        var headers = ["Content-Type": "application/octet-stream",
                       "Content-Disposition": "attachment; filename=\"\((path as NSString).lastPathComponent)\""]
        var body = Data(repeating: 7, count: size)
        var length = LocalPageServer.Reply.Length.told
        if path.hasPrefix("/chunked/") { length = .chunked }
        if path.hasPrefix("/untold/") { length = .untold }
        if path.hasPrefix("/gzip/") {
            body = gzip(body)
            headers["Content-Encoding"] = "gzip"
        }
        return LocalPageServer.Reply(headers: headers, body: body, length: length, pace: (80_000, 0.1))
    }

    /// In stored blocks, so it comes in as slowly as the plain file. WebKit doesn't check the sum at the end.
    nonisolated private static func gzip(_ data: Data) -> Data {
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3]), rest = data[...]
        while !rest.isEmpty {
            let block = rest.prefix(65535)
            rest = rest.dropFirst(65535)
            let count = UInt16(block.count)
            out.append(contentsOf: [rest.isEmpty ? 1 : 0, UInt8(count & 255), UInt8(count >> 8), UInt8(~count & 255), UInt8(~count >> 8)])
            out.append(block)
        }
        return out
    }

    private final class Setup {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadProgress-\(UUID().uuidString)", isDirectory: true)
        let server: LocalPageServer
        let site: URL
        let webView = WKWebView(frame: .zero)
        private var items: [DownloadItem] = []

        init() async throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DownloadManager.folder = folder
            DownloadManager.asksWhereToSave = false
            server = try LocalPageServer { _, path in DownloadProgressTests.respond(path) }
            site = try await server.start()
        }

        func download(_ kind: String) async -> DownloadItem {
            let url = site.appendingPathComponent("\(kind)/\(kind)-\(UUID().uuidString.prefix(6)).bin")
            let item = await withCheckedContinuation { done in
                webView.startDownload(using: URLRequest(url: url)) { done.resume(returning: DownloadManager.shared.track($0, window: nil)) }
            }
            items.append(item)
            return item
        }

        func wait(_ seconds: Double = 15, until done: () -> Bool) async throws {
            for _ in 0..<Int(seconds * 50) where !done() { try await Task.sleep(for: .milliseconds(20)) }
        }

        func end() {
            items.forEach { DownloadManager.shared.remove($0) }
            server.stop()
            DownloadManager.folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func status(_ item: DownloadItem) -> String {
        let row = DownloadRowView()
        row.configure(item)
        return row.debugStatus
    }

    @Test(arguments: ["told", "untold", "chunked", "gzip"])
    func theRowCountsWhatHasCome(kind: String) async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let item = await setup.download(kind)
        try await setup.wait { item.completedBytes > 0 || item.state != .downloading }
        let first = item.completedBytes, line = status(item)
        #expect(item.state == .downloading)
        #expect(first > 0 && first < Self.size)
        #expect(DownloadManager.shared.canPause(item))
        try await setup.wait { item.completedBytes > first || item.state != .downloading }
        #expect(item.state == .downloading, "nothing more was counted before the end")
        #expect(item.completedBytes > first)
        #expect(status(item) != line)
        #expect((item.totalBytes > 0) == (kind == "told"))
    }

    @Test func twoAtOnceEachCountTheirOwn() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let one = await setup.download("told"), two = await setup.download("untold")
        try await setup.wait { one.completedBytes > 0 && two.completedBytes > 0 }
        let (a, b) = (one.completedBytes, two.completedBytes)
        #expect(a > 0 && b > 0)
        try await setup.wait { one.completedBytes > a && two.completedBytes > b }
        #expect(one.completedBytes > a && two.completedBytes > b)
    }

    /// A sample held back by the throttle comes up to a quarter of a second after the end.
    @Test func nothingChangesTheRowAfterTheEnd() async throws {
        let setup = try await Setup()
        defer { setup.end() }
        let item = await setup.download("untold")
        try await setup.wait { item.state == .finished }
        #expect(item.state == .finished)
        var changes = 0
        let token = DownloadManager.shared.changed.observe { if $0 === item { changes += 1 } }
        defer { token.cancel() }
        try await Task.sleep(for: .milliseconds(600))
        #expect(changes == 0)
        #expect(item.totalBytes == Self.size && item.completedBytes == Self.size && item.fractionCompleted == 1)
    }
}
