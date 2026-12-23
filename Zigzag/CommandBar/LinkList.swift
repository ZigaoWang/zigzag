import Foundation

/// A list of links copied as text, one a line, as other browsers copy their tabs (#1037).
nonisolated enum LinkList {
    struct Link: Equatable {
        var url: URL
        /// The title written before the link; empty without one.
        var title = ""
    }

    /// More text than this is no list of links.
    static let longest = 1_000_000

    /// The links in `text` when it's two or more of them, one a line, and nothing else; nil for anything else.
    static func links(in text: String) -> [Link]? {
        guard text.utf8.count <= longest, text.contains(where: \.isNewline) else { return nil }
        var links: [Link] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let link = link(in: line) else { return nil }
            links.append(link)
        }
        return links.count > 1 ? links : nil
    }

    /// Whether a field holding `field` after `pasted` went in holds nothing else, however its line breaks were taken.
    static func isOnly(_ pasted: String, in field: String) -> Bool {
        field.filter { !$0.isWhitespace } == pasted.filter { !$0.isWhitespace }
    }

    /// One line: a link, "Title link" or "[Title](link)", after a bullet or number if there is one.
    static func link(in line: String) -> Link? {
        let line = withoutMarker(line)
        if line.hasPrefix("["), line.hasSuffix(")"), let middle = line.range(of: "](") {
            return url(String(line[middle.upperBound...].dropLast())).map { Link(url: $0, title: title(line[line.index(after: line.startIndex)..<middle.lowerBound])) }
        }
        guard let last = line.split(whereSeparator: \.isWhitespace).last, let url = url(String(last)) else { return nil }
        return Link(url: url, title: title(line[..<last.startIndex]))
    }

    /// http and https only, written out, with a site.
    private static func url(_ text: String) -> URL? {
        let bare = text.hasPrefix("<") && text.hasSuffix(">") ? String(text.dropFirst().dropLast()) : text
        let lower = bare.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://"), let url = URL(string: bare),
              url.host()?.isEmpty == false else { return nil }
        return url
    }

    private static func withoutMarker(_ line: String) -> String {
        guard let marker = line.range(of: #"^([-*+•]|\d{1,4}[.)])\s+"#, options: .regularExpression) else { return line }
        return String(line[marker.upperBound...])
    }

    /// The words before the link, without what parted them from it.
    private static func title(_ text: Substring) -> String {
        let words = text.trimmingCharacters(in: .whitespaces)
        let parted = words.replacingOccurrences(of: #"\s+[-–—|:]$|:$"#, with: "", options: .regularExpression)
        return String(parted.prefix(300))
    }
}
