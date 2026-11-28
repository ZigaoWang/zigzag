import Foundation
import WebKit

/// A local text file that names no charset, read as Chrome reads it: a byte-order mark wins, else UTF-8 when the
/// bytes are valid UTF-8, else WebKit's own default (Windows Latin 1). WebKit alone shows UTF-8 text as Latin 1.
enum PlainTextEncoding {
    /// Past this, the file is left to WebKit rather than read into memory a second time.
    nonisolated static let maxBytes: Int64 = 16 << 20

    /// Types WebKit shows as plain text. HTML and XML say their own encoding and are left alone.
    nonisolated private static let textTypes: Set<String> = [
        "application/json", "application/javascript", "application/x-javascript", "application/x-sh",
    ]

    /// Whether this main-frame response is one to read here: a local file of a text type with no charset.
    nonisolated static func reads(_ response: URLResponse) -> Bool {
        guard let url = response.url, url.isFileURL, response.textEncodingName == nil,
              response.expectedContentLength <= maxBytes else { return false }
        let mime = (response.mimeType ?? "").lowercased()
        if textTypes.contains(mime) { return true }
        return mime.hasPrefix("text/") && !["text/html", "text/xml", "text/xsl"].contains(mime)
    }

    /// The charset to show the bytes in, or nil to leave them to WebKit: plain ASCII reads the same either way.
    nonisolated static func charset(of data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return "utf-8" }
        if data.starts(with: [0xFF, 0xFE, 0x00, 0x00]) { return nil }
        if data.starts(with: [0xFF, 0xFE]) { return "utf-16le" }
        if data.starts(with: [0xFE, 0xFF]) { return "utf-16be" }
        guard !data.allSatisfy({ $0 < 0x80 }) else { return nil }
        return String(data: data, encoding: .utf8) == nil ? nil : "utf-8"
    }

    /// Reads `file` off the main thread and shows it in `webView` with its charset; false if WebKit should show it.
    static func show(_ response: URLResponse, in webView: WKWebView) async -> Bool {
        guard let file = response.url else { return false }
        let read = await Task.detached(priority: .userInitiated) { () -> (Data, String)? in
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(size) <= maxBytes,
                  let data = try? Data(contentsOf: file), let charset = charset(of: data) else { return nil }
            return (data, charset)
        }.value
        guard let (data, charset) = read else { return false }
        let named = URLResponse(url: file, mimeType: response.mimeType ?? "text/plain", expectedContentLength: data.count, textEncodingName: charset)
        DispatchQueue.main.async { [weak webView] in
            webView?.loadSimulatedRequest(URLRequest(url: file), response: named, responseData: data)
        }
        return true
    }
}
