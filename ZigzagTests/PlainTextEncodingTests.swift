import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Local text files with no declared charset: read as UTF-8 when they are, as Chrome does.
@MainActor
struct PlainTextEncodingTests {
    private let text = "简体中文 → 繁體中文, 日本語"

    @Test func utf8MarkdownAndTextFilesShowAsUTF8() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["README.md", "notes.txt"] {
            let file = folder.appendingPathComponent(name)
            try Data("# \(text)\n".utf8).write(to: file)
            #expect(try await shownText(of: file).contains(text), "\(name)")
        }
    }

    @Test func aUTF16FileWithAByteOrderMarkShows() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("wide.txt")
        try ([0xFF, 0xFE] + Data(text.data(using: .utf16LittleEndian)!)).write(to: file)
        #expect(try await shownText(of: file).contains(text))
    }

    @Test func aLatin1FileStillShows() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("old.txt")
        try "Café crème, déjà vu".data(using: .isoLatin1)!.write(to: file)
        #expect(try await shownText(of: file).contains("Café crème, déjà vu"))
    }

    @Test func aReloadShowsTheFileAsItIsNow() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("log.txt")
        try Data("first → 一".utf8).write(to: file)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(file)
        #expect(try await body(of: tab, contains: "first → 一"))
        try Data("second → 二".utf8).write(to: file)
        tab.reload()
        #expect(try await body(of: tab, contains: "second → 二"))
        #expect(tab.webView?.url == file)
        #expect(tab.webView?.canGoBack == false)
    }

    @Test func backAndForwardShowTheFileAsUTF8Again() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("first.txt"), second = folder.appendingPathComponent("second.md")
        try Data("一 → first".utf8).write(to: first)
        try Data("二 → second".utf8).write(to: second)
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(first)
        #expect(try await body(of: tab, contains: "一 → first"))
        tab.load(second)
        #expect(try await body(of: tab, contains: "二 → second"))
        tab.webView?.goBack()
        #expect(try await body(of: tab, contains: "一 → first"))
        tab.webView?.goForward()
        #expect(try await body(of: tab, contains: "二 → second"))
    }

    @Test func theEncodingIsTheMarkElseUTF8WhenValid() {
        #expect(PlainTextEncoding.charset(of: Data([0xEF, 0xBB, 0xBF]) + Data("abc".utf8)) == "utf-8")
        #expect(PlainTextEncoding.charset(of: Data([0xFF, 0xFE, 0x61, 0x00])) == "utf-16le")
        #expect(PlainTextEncoding.charset(of: Data([0xFE, 0xFF, 0x00, 0x61])) == "utf-16be")
        #expect(PlainTextEncoding.charset(of: Data(text.utf8)) == "utf-8")
        // Plain ASCII reads the same either way, and anything else is WebKit's to read.
        #expect(PlainTextEncoding.charset(of: Data("plain".utf8)) == nil)
        #expect(PlainTextEncoding.charset(of: "Café".data(using: .isoLatin1)!) == nil)
    }

    @Test func onlyLocalTextWithNoCharsetIsRead() {
        let file = URL(fileURLWithPath: "/tmp/notes.txt")
        func response(_ url: URL, _ mime: String, _ charset: String? = nil) -> URLResponse {
            URLResponse(url: url, mimeType: mime, expectedContentLength: 10, textEncodingName: charset)
        }
        #expect(PlainTextEncoding.reads(response(file, "text/plain")))
        #expect(PlainTextEncoding.reads(response(URL(fileURLWithPath: "/tmp/README.md"), "text/markdown")))
        #expect(PlainTextEncoding.reads(response(URL(fileURLWithPath: "/tmp/data.json"), "application/json")))
        #expect(!PlainTextEncoding.reads(response(file, "text/plain", "utf-8")))
        #expect(!PlainTextEncoding.reads(response(URL(fileURLWithPath: "/tmp/page.html"), "text/html")))
        #expect(!PlainTextEncoding.reads(response(URL(fileURLWithPath: "/tmp/feed.xml"), "text/xml")))
        #expect(!PlainTextEncoding.reads(response(URL(string: "https://example.com/notes.txt")!, "text/plain")))
        #expect(!PlainTextEncoding.reads(URLResponse(url: file, mimeType: "text/plain", expectedContentLength: Int(PlainTextEncoding.maxBytes) + 1,
                                                     textEncodingName: nil)))
    }

    // MARK: Helpers

    private func body(of tab: Tab, contains text: String) async throws -> Bool {
        let page = tab.ensureWebView()
        for _ in 0..<200 {
            let shown = try? await page.evaluateJavaScript("document.body ? document.body.innerText : ''", in: nil, contentWorld: .defaultClient) as? String
            if !page.isLoading, shown?.contains(text) == true { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func shownText(of file: URL) async throws -> String {
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        tab.load(file)
        let page = tab.ensureWebView()
        var shown = ""
        for _ in 0..<200 {
            if !page.isLoading, page.url?.isFileURL == true {
                shown = try await page.evaluateJavaScript("document.body ? document.body.innerText : ''", in: nil, contentWorld: .defaultClient) as? String ?? ""
                if !shown.isEmpty { break }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        // A second look, once any reload has settled.
        try await Task.sleep(for: .milliseconds(300))
        return try await page.evaluateJavaScript("document.body ? document.body.innerText : ''", in: nil, contentWorld: .defaultClient) as? String ?? shown
    }

    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PlainText-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.resolvingSymlinksInPath()
    }
}
