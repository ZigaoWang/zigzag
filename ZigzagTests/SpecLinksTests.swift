import Foundation
import Testing

/// Every `Test: Suite.test` line in specs/*.md names a test that exists, so a spec never points at a renamed or
/// removed test.
struct SpecLinksTests {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// Each test source file's text.
    private static func testSources() throws -> [String] {
        let folder = repo.appendingPathComponent("ZigzagTests")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        return try names.map { try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }
    }

    /// Each suite's body: its declaration and every `extension` of it in any file, each up to the next type declared at
    /// the top level. Only suites a file declares.
    private static func bodies(in sources: [String]) throws -> [String: String] {
        let type = try NSRegularExpression(pattern: "^(?:@\\w+(?:\\([^)]*\\))? )*((?:final |private |fileprivate )*)(struct|class|enum|extension) (\\w+)", options: .anchorsMatchLines)
        var declared: Set<String> = []
        var bodies: [String: String] = [:]
        for source in sources {
            let text = source as NSString
            let found = type.matches(in: source, range: NSRange(location: 0, length: text.length))
            for (i, match) in found.enumerated() {
                let kind = text.substring(with: match.range(at: 2)), name = text.substring(with: match.range(at: 3))
                guard kind != "enum", !text.substring(with: match.range(at: 1)).contains("private") else { continue }
                if kind != "extension" { declared.insert(name) }
                let end = i + 1 < found.count ? found[i + 1].range.location : text.length
                bodies[name, default: ""] += text.substring(with: NSRange(location: match.range.location, length: end - match.range.location)) + "\n"
            }
        }
        return bodies.filter { declared.contains($0.key) }
    }

    @Test func everySpecTestExists() throws {
        let specs = Self.repo.appendingPathComponent("specs")
        let files = try FileManager.default.contentsOfDirectory(atPath: specs.path).filter { $0.hasSuffix(".md") }
        #expect(!files.isEmpty)
        let bodies = try Self.bodies(in: Self.testSources())
        var links = 0
        for file in files {
            let text = try String(contentsOf: specs.appendingPathComponent(file), encoding: .utf8)
            var inExample = false
            for line in text.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                // The format shown in a code block is an example, not a link.
                if trimmed.hasPrefix("```") { inExample.toggle() }
                guard !inExample, trimmed.hasPrefix("Test: ") else { continue }
                let name = trimmed.dropFirst("Test: ".count).trimmingCharacters(in: .whitespaces)
                let parts = name.split(separator: ".")
                guard parts.count == 2 else {
                    Issue.record("\(file): \"\(trimmed)\" isn't Suite.test")
                    continue
                }
                links += 1
                guard let body = bodies[String(parts[0])] else {
                    Issue.record("\(file): no suite \(parts[0]) in ZigzagTests")
                    continue
                }
                #expect(body.contains("func \(parts[1])("), "\(file): \(name) not found")
            }
        }
        #expect(links > 0)
    }
}
