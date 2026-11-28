import Foundation

/// JSON as a tree that folds, for the file viewer (`FilePage`): each object and array a `<details>`, so it folds with
/// no script. The tree's text is the JSON itself, keys in order and numbers and strings as written, so what you
/// select and copy from it is JSON too. Read in one pass with a stack of its own, however deep the file nests.
/// Several values one after another (JSON Lines) show one after another.
nonisolated enum JSONHTML {
    struct Failure: Error, Equatable {
        /// Where the JSON stops making sense, from 1.
        let line: Int
    }

    /// The tree, for inside `<div class="tree">`. Objects and arrays deeper than `openDepth` start folded.
    static func render(_ text: String, openDepth: Int = .max) throws(Failure) -> String {
        var reader = Reader(bytes: Array(text.utf8), openDepth: openDepth)
        do {
            try reader.run()
        } catch {
            throw Failure(line: reader.line(at: reader.i))
        }
        return String(decoding: reader.out, as: UTF8.self)
    }

    private struct Stop: Error {}

    private struct Reader {
        let bytes: [UInt8]
        let openDepth: Int
        var i = 0
        var out: [UInt8] = []

        /// An object or array being read: whether it's an array, and where its tag's "more" mark goes once it's
        /// known whether a comma follows it.
        private struct Open { let isArray: Bool; let mark: Int }
        private var stack: [Open] = []

        init(bytes: [UInt8], openDepth: Int) {
            self.bytes = bytes
            self.openDepth = openDepth
            out.reserveCapacity(bytes.count * 3)
        }

        func line(at offset: Int) -> Int {
            1 + bytes[..<min(offset, bytes.count)].reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
        }

        mutating func run() throws(Stop) {
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 }
            skipSpace()
            guard i < bytes.count else { throw Stop() }
            while i < bytes.count {
                try value(key: nil)
                while let top = stack.last {
                    skipSpace()
                    guard i < bytes.count else { throw Stop() }
                    if bytes[i] == (top.isArray ? 0x5D : 0x7D) {
                        i += 1
                        stack.removeLast()
                        out += Self.childrenEnd
                        out.append(top.isArray ? 0x5D : 0x7D)
                        try end(Self.detailsEnd, mark: top.mark)
                        continue
                    }
                    try next(in: top)
                }
                skipSpace()
            }
        }

        /// The next member of the open object or array.
        private mutating func next(in top: Open) throws(Stop) {
            guard top.isArray else {
                guard i < bytes.count, bytes[i] == 0x22 else { throw Stop() }
                let key = try string()
                skipSpace()
                guard i < bytes.count, bytes[i] == 0x3A else { throw Stop() }
                i += 1
                skipSpace()
                return try value(key: key)
            }
            try value(key: nil)
        }

        /// A value: written whole if it's one word, else opened and left for `run` to fill and close.
        private mutating func value(key: Range<Int>?) throws(Stop) {
            guard i < bytes.count else { throw Stop() }
            let c = bytes[i]
            if c == 0x7B || c == 0x5B {
                let isArray = c == 0x5B
                let start = i
                i += 1
                skipSpace()
                // Empty, so one line.
                if i < bytes.count, bytes[i] == (isArray ? 0x5D : 0x7D) {
                    i += 1
                    out += Self.entryStart
                    writeKey(key)
                    out += Self.punctuationStart
                    out.append(bytes[start]); out.append(bytes[i - 1])
                    out += Self.spanEnd
                    return try end(Self.entryEnd, mark: nil)
                }
                out += Self.detailsStart
                out.append(isArray ? UInt8(ascii: "a") : UInt8(ascii: "o"))
                let mark = out.count
                out.append(0x20)
                out += stack.count < openDepth ? Self.detailsOpen : Self.detailsClosed
                writeKey(key)
                out.append(bytes[start])
                out += Self.summaryEnd
                stack.append(Open(isArray: isArray, mark: mark))
                return
            }
            out += Self.entryStart
            writeKey(key)
            if c == 0x22 {
                let range = try string()
                let raw = bytes[range]
                // A string that is a web address, written plainly, is a link to it.
                if let link = Self.link(raw) {
                    out += Self.linkStart
                    CodeHTML.escape(Array(link.utf8), into: &out)
                    out += Self.linkMiddle
                    CodeHTML.escape(raw, into: &out)
                    out += Self.linkEnd
                } else {
                    out += Self.stringStart
                    CodeHTML.escape(raw, into: &out)
                    out += Self.spanEnd
                }
            } else if c == 0x2D || (c >= 0x30 && c <= 0x39) {
                let range = try number()
                out += Self.numberStart
                out += bytes[range]
                out += Self.spanEnd
            } else if let word = [Self.trueWord, Self.falseWord, Self.nullWord].first(where: { matches($0) }) {
                i += word.count
                out += Self.wordStart
                out += word
                out += Self.spanEnd
            } else {
                throw Stop()
            }
            try end(Self.entryEnd, mark: nil)
        }

        /// After a member: its comma if another follows, then its closing tag. A folded object's mark says it has one.
        private mutating func end(_ tag: [UInt8], mark: Int?) throws(Stop) {
            skipSpace()
            if !stack.isEmpty, i < bytes.count, bytes[i] == 0x2C {
                i += 1
                out += Self.commaStart
                if let mark { out[mark] = UInt8(ascii: "m") }
                // Never a comma before the end.
                skipSpace()
                guard i < bytes.count, bytes[i] != 0x7D, bytes[i] != 0x5D else { throw Stop() }
            } else if let top = stack.last, i < bytes.count, bytes[i] != (top.isArray ? 0x5D : 0x7D) {
                throw Stop()
            }
            out += tag
        }

        private mutating func writeKey(_ key: Range<Int>?) {
            guard let key else { return }
            out += Self.keyStart
            CodeHTML.escape(bytes[key], into: &out)
            out += Self.keyEnd
        }

        /// A string as written, its quotes too.
        private mutating func string() throws(Stop) -> Range<Int> {
            let start = i
            i += 1
            while i < bytes.count {
                let c = bytes[i]
                if c == 0x22 { i += 1; return start..<i }
                if c < 0x20 { throw Stop() }
                if c == 0x5C {
                    guard i + 1 < bytes.count else { throw Stop() }
                    let e = bytes[i + 1]
                    if e == UInt8(ascii: "u") {
                        guard i + 5 < bytes.count, bytes[(i + 2)...(i + 5)].allSatisfy(Self.isHex) else { throw Stop() }
                        i += 6
                        continue
                    }
                    guard Self.escapes.contains(e) else { throw Stop() }
                    i += 2
                    continue
                }
                i += 1
            }
            throw Stop()
        }

        /// `-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?`
        private mutating func number() throws(Stop) -> Range<Int> {
            let start = i
            func digits() -> Int {
                let from = i
                while i < bytes.count, bytes[i] >= 0x30, bytes[i] <= 0x39 { i += 1 }
                return i - from
            }
            if bytes[i] == 0x2D { i += 1 }
            guard i < bytes.count else { throw Stop() }
            if bytes[i] == 0x30 { i += 1 } else if digits() == 0 { throw Stop() }
            if i < bytes.count, bytes[i] == 0x2E {
                i += 1
                guard digits() > 0 else { throw Stop() }
            }
            if i < bytes.count, bytes[i] | 0x20 == 0x65 {
                i += 1
                if i < bytes.count, bytes[i] == 0x2B || bytes[i] == 0x2D { i += 1 }
                guard digits() > 0 else { throw Stop() }
            }
            // A number runs into nothing but punctuation or space.
            if i < bytes.count, !(Self.after.contains(bytes[i])) { throw Stop() }
            return start..<i
        }

        private mutating func skipSpace() {
            while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x0A || bytes[i] == 0x0D || bytes[i] == 0x09 { i += 1 }
        }

        private func matches(_ word: [UInt8]) -> Bool {
            guard i + word.count <= bytes.count else { return false }
            for k in 0..<word.count where bytes[i + k] != word[k] { return false }
            let next = i + word.count
            return next == bytes.count || Self.after.contains(bytes[next])
        }

        /// The string's own text, when it is a whole web address with nothing escaped in it.
        static func link(_ raw: ArraySlice<UInt8>) -> String? {
            guard raw.count > 9, raw.count < 4096, !raw.contains(0x5C), !raw.contains(0x20) else { return nil }
            let text = String(decoding: raw.dropFirst().dropLast(), as: UTF8.self)
            let lower = text.lowercased()
            guard lower.hasPrefix("https://") || lower.hasPrefix("http://"), let url = URL(string: text),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else { return nil }
            return url.absoluteString
        }

        static func isHex(_ c: UInt8) -> Bool { (c >= 0x30 && c <= 0x39) || (c | 0x20 >= 0x61 && c | 0x20 <= 0x66) }
        static let escapes = Set("\"\\/bfnrt".utf8)
        static let after = Set(" \t\r\n,]}:".utf8)
        static let trueWord = Array("true".utf8), falseWord = Array("false".utf8), nullWord = Array("null".utf8)

        static let entryStart = Array("<div class=\"e\">".utf8), entryEnd = Array("</div>\n".utf8)
        static let detailsStart = Array("<details class=\"".utf8)
        static let detailsOpen = Array("\" open><summary>".utf8), detailsClosed = Array("\"><summary>".utf8)
        static let summaryEnd = Array("</summary><div class=\"c\">\n".utf8)
        static let childrenEnd = Array("</div>".utf8), detailsEnd = Array("</details>\n".utf8)
        static let keyStart = Array("<span class=\"key\">".utf8), keyEnd = Array("</span>: ".utf8)
        static let stringStart = Array("<span class=\"s\">".utf8), numberStart = Array("<span class=\"n\">".utf8)
        static let wordStart = Array("<span class=\"k\">".utf8), punctuationStart = Array("<span class=\"p\">".utf8)
        static let spanEnd = Array("</span>".utf8)
        static let linkStart = Array("<a class=\"s\" href=\"".utf8), linkMiddle = Array("\">".utf8), linkEnd = Array("</a>".utf8)
        static let commaStart = Array(",".utf8)
    }
}
