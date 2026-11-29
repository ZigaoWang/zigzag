import Foundation

/// Text and code as numbered lines for the file viewer (`FilePage`), with light colors for comments, strings,
/// numbers and keywords in the common languages. A small tokenizer of our own, line by line over the bytes: every
/// byte of the file is escaped, and all it adds around them is `<span class="…">`.
nonisolated enum CodeHTML {
    /// How a language's comments, strings and keywords look, enough to color them; never a parser.
    struct Language: Sendable, Equatable {
        var name: String
        var lineComments: [[UInt8]] = []
        var blockComments: [Pair] = []
        /// Strings that end on their line, with backslash escapes.
        var quotes: [UInt8] = []
        /// Strings that may run over lines: `"""`, `'''`, a backtick.
        var longQuotes: [Pair] = []
        var keywords: Set<String> = []
        var caseInsensitive = false
        /// A diff: each line colored by its first letter.
        var marksLines = false

        struct Pair: Sendable, Equatable {
            let open: [UInt8]
            let close: [UInt8]
            var escapes = true

            init(_ open: String, _ close: String, escapes: Bool = true) {
                self.open = Array(open.utf8)
                self.close = Array(close.utf8)
                self.escapes = escapes
            }
        }
    }

    /// The language a file's name says, or nil for plain text.
    static func language(for url: URL) -> Language? {
        let name = url.lastPathComponent.lowercased()
        if let language = Languages.byName[name] { return language }
        let ext = url.pathExtension.lowercased()
        return ext.isEmpty || ext == name ? nil : Languages.byExtension[ext]
    }

    /// Whether the text viewer shows a file of this name, with colors or without.
    static func isTextName(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if Languages.byName[name] != nil || Languages.plainNames.contains(name) { return true }
        let ext = url.pathExtension.lowercased()
        return !ext.isEmpty && ext != name && (Languages.byExtension[ext] != nil || Languages.plainExtensions.contains(ext))
    }

    // MARK: Writing

    /// Every line of `text` as `<span class="l" data-n="1">…\n</span>`, its words colored for `language`.
    /// Returns the number of lines.
    @discardableResult
    static func lines(_ text: String, language: Language?, into out: inout [UInt8]) -> Int {
        var writer = Writer(bytes: Array(text.utf8), language: language)
        writer.out.reserveCapacity(text.utf8.count * 2 + 64)
        writer.run()
        out += writer.out
        return writer.count
    }

    /// The byte, or its entity for `& < > " '`.
    @inline(__always)
    static func escape(_ byte: UInt8, into out: inout [UInt8]) {
        switch byte {
        case 0x26: out += amp
        case 0x3C: out += lt
        case 0x3E: out += gt
        case 0x22: out += quot
        case 0x27: out += apos
        default: out.append(byte)
        }
    }

    static func escape(_ bytes: some Sequence<UInt8>, into out: inout [UInt8]) {
        for byte in bytes { escape(byte, into: &out) }
    }

    private static let amp = Array("&amp;".utf8), lt = Array("&lt;".utf8), gt = Array("&gt;".utf8)
    private static let quot = Array("&quot;".utf8), apos = Array("&#39;".utf8)

    private struct Writer {
        let bytes: [UInt8]
        let language: Language?
        var out: [UInt8] = []
        var count = 0
        /// A comment or string that runs over lines, and its color.
        private var inside: (pair: Language.Pair, kind: UInt8)?
        private var spanOpen = false
        /// Bytes that may start a comment or string, so most bytes are passed over with one look.
        private var starts = [Bool](repeating: false, count: 256)

        private static let lineOpen = Array("<span class=\"l\" data-n=\"".utf8), spanClose = Array("</span>".utf8)
        private static let indentOpen = Array("\" style=\"--i:".utf8)
        private static let kindOpen = Array("<span class=\"".utf8), kindEnd = Array("\">".utf8)
        private static let added = Array("+++ ".utf8), removed = Array("--- ".utf8)
        private static let diffHeader = Array("diff ".utf8), indexHeader = Array("index ".utf8)
        private static let backslash = UInt8(ascii: "\\")

        init(bytes: [UInt8], language: Language?) {
            self.bytes = bytes
            self.language = language
            guard let language else { return }
            for prefix in language.lineComments { starts[Int(prefix[0])] = true }
            for pair in language.blockComments + language.longQuotes { starts[Int(pair.open[0])] = true }
            for quote in language.quotes { starts[Int(quote)] = true }
        }

        mutating func run() {
            if language?.marksLines == true { return runDiff() }
            var i = 0
            let n = bytes.count
            beginLine(at: 0)
            while i < n {
                let c = bytes[i]
                if c == 0x0A {
                    endLine()
                    i += 1
                    if i < n { beginLine(at: i) }
                    continue
                }
                if c == 0x0D, i + 1 < n, bytes[i + 1] == 0x0A { i += 1; continue }
                guard let language else { CodeHTML.escape(c, into: &out); i += 1; continue }
                if let (pair, _) = inside {
                    if c == Self.backslash, pair.escapes, i + 1 < n, !isLineEnd(at: i + 1) {
                        CodeHTML.escape(c, into: &out); CodeHTML.escape(bytes[i + 1], into: &out); i += 2; continue
                    }
                    if matches(pair.close, at: i) {
                        CodeHTML.escape(pair.close, into: &out)
                        i += pair.close.count
                        close()
                        inside = nil
                        continue
                    }
                    CodeHTML.escape(c, into: &out)
                    i += 1
                    continue
                }
                if starts[Int(c)] {
                    // Block comments first: Lua's `--[[` starts with its line comment's `--`.
                    if let pair = language.blockComments.first(where: { matches($0.open, at: i) }) {
                        open(UInt8(ascii: "c"))
                        CodeHTML.escape(pair.open, into: &out)
                        i += pair.open.count
                        inside = (pair, UInt8(ascii: "c"))
                        continue
                    }
                    if language.lineComments.contains(where: { matches($0, at: i) }) {
                        open(UInt8(ascii: "c"))
                        while i < n, !isLineEnd(at: i) { CodeHTML.escape(bytes[i], into: &out); i += 1 }
                        close()
                        continue
                    }
                    if let pair = language.longQuotes.first(where: { matches($0.open, at: i) }) {
                        open(UInt8(ascii: "s"))
                        CodeHTML.escape(pair.open, into: &out)
                        i += pair.open.count
                        inside = (pair, UInt8(ascii: "s"))
                        continue
                    }
                    if language.quotes.contains(c) {
                        open(UInt8(ascii: "s"))
                        CodeHTML.escape(c, into: &out)
                        i += 1
                        while i < n, !isLineEnd(at: i) {
                            let d = bytes[i]
                            CodeHTML.escape(d, into: &out)
                            i += 1
                            if d == Self.backslash { if i < n, !isLineEnd(at: i) { CodeHTML.escape(bytes[i], into: &out); i += 1 } }
                            else if d == c { break }
                        }
                        close()
                        continue
                    }
                }
                if isDigit(c), i == 0 || (!isWord(bytes[i - 1]) && bytes[i - 1] < 0x80) {
                    open(UInt8(ascii: "n"))
                    while i < n, isWord(bytes[i]) || (bytes[i] == UInt8(ascii: ".") && i + 1 < n && isDigit(bytes[i + 1])) {
                        out.append(bytes[i])
                        i += 1
                    }
                    close()
                    continue
                }
                if isWordStart(c) {
                    let start = i
                    while i < n, isWord(bytes[i]) { i += 1 }
                    // Only a whole word: never part of one with other letters (`café`, `éif`).
                    let whole = (i >= n || bytes[i] < 0x80) && (start == 0 || bytes[start - 1] < 0x80)
                    if whole, i - start <= 16, !language.keywords.isEmpty {
                        var word = String(decoding: bytes[start..<i], as: UTF8.self)
                        if language.caseInsensitive { word = word.lowercased() }
                        if language.keywords.contains(word) {
                            open(UInt8(ascii: "k"))
                            out += bytes[start..<i]
                            close()
                            continue
                        }
                    }
                    out += bytes[start..<i]
                    continue
                }
                CodeHTML.escape(c, into: &out)
                i += 1
            }
            // A last line end starts no line after it.
            if n == 0 || bytes[n - 1] != 0x0A { endLine(newline: false) }
        }

        /// A diff: each line in the color of what it is, added, removed, a hunk or a file's header.
        private mutating func runDiff() {
            var i = 0
            let n = bytes.count
            repeat {
                openLine(at: i)
                let mark: UInt8? = switch i < n ? bytes[i] : 0 {
                case UInt8(ascii: "+"): matches(Self.added, at: i) ? UInt8(ascii: "c") : UInt8(ascii: "i")
                case UInt8(ascii: "-"): matches(Self.removed, at: i) ? UInt8(ascii: "c") : UInt8(ascii: "d")
                case UInt8(ascii: "@"): UInt8(ascii: "n")
                default: matches(Self.diffHeader, at: i) || matches(Self.indexHeader, at: i) ? UInt8(ascii: "c") : nil
                }
                if let mark { open(mark) }
                while i < n, !isLineEnd(at: i) { CodeHTML.escape(bytes[i], into: &out); i += 1 }
                close()
                if i < n { out.append(0x0A) }
                out += Self.spanClose
                if i < n, bytes[i] == 0x0D { i += 1 }
                i += 1
            } while i < n
        }

        private mutating func beginLine(at i: Int) {
            openLine(at: i)
            if let (_, kind) = inside { open(kind) }
        }

        /// A line's span, its number in an attribute the page draws: WebKit stalls on a CSS counter over a few
        /// hundred thousand lines.
        private mutating func openLine(at i: Int) {
            count += 1
            out += Self.lineOpen
            append(count)
            // Its indent, so its wrapped rows hang under its start.
            let columns = indent(at: i)
            if columns > 0 {
                out += Self.indentOpen
                append(columns)
            }
            out += Self.kindEnd
        }

        private mutating func append(_ number: Int) {
            var digits = number
            let start = out.count
            repeat { out.insert(UInt8(48 + digits % 10), at: start); digits /= 10 } while digits > 0
        }

        /// The line's leading spaces and tabs in columns, a tab to the next stop of four; none for a blank line.
        private func indent(at start: Int) -> Int {
            var i = start, columns = 0
            while i < bytes.count, columns < 40 {
                switch bytes[i] {
                case 0x20: columns += 1
                case 0x09: columns += 4 - columns % 4
                case 0x0A, 0x0D: return 0
                default: return columns
                }
                i += 1
            }
            return i < bytes.count ? columns : 0
        }

        /// The line's end inside its span, so a copied line ends where the file's did; the last line has none
        /// unless the file ends with one.
        private mutating func endLine(newline: Bool = true) {
            close()
            if newline { out.append(0x0A) }
            out += Self.spanClose
        }

        private mutating func open(_ kind: UInt8) {
            out += Self.kindOpen
            out.append(kind)
            out += Self.kindEnd
            spanOpen = true
        }

        private mutating func close() {
            guard spanOpen else { return }
            out += Self.spanClose
            spanOpen = false
        }

        @inline(__always)
        private func isLineEnd(at i: Int) -> Bool {
            bytes[i] == 0x0A || (bytes[i] == 0x0D && i + 1 < bytes.count && bytes[i + 1] == 0x0A)
        }

        @inline(__always)
        private func matches(_ prefix: [UInt8], at i: Int) -> Bool {
            guard i + prefix.count <= bytes.count else { return false }
            for k in 0..<prefix.count where bytes[i + k] != prefix[k] { return false }
            return true
        }

        @inline(__always) private func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }
        @inline(__always) private func isWordStart(_ c: UInt8) -> Bool {
            (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F || c == 0x24
        }
        @inline(__always) private func isWord(_ c: UInt8) -> Bool { isWordStart(c) || isDigit(c) }
    }
}

/// The languages the text viewer colors, by file extension and by whole file name.
nonisolated enum Languages {
    typealias Language = CodeHTML.Language
    typealias Pair = CodeHTML.Language.Pair

    static let plainExtensions: Set<String> = ["txt", "text", "log", "lock", "tex", "srt", "nfo", "asc"]
    static let plainNames: Set<String> = ["license", "licence", "readme", "changelog", "authors", "notice", "copying", "contributors", "todo"]

    private static func words(_ text: String) -> Set<String> { Set(text.split(separator: " ").map(String.init)) }

    private static let slash = ["//"].map { Array($0.utf8) }
    private static let hash = ["#"].map { Array($0.utf8) }
    private static let cBlock = [Pair("/*", "*/", escapes: false)]

    static let c = Language(name: "c", lineComments: slash, blockComments: cBlock, quotes: Array("\"'".utf8), keywords: words("""
        auto break case char const continue default do double else enum extern float for goto if inline int long register restrict \
        return short signed sizeof static struct switch typedef union unsigned void volatile while bool true false NULL nullptr class \
        public private protected virtual override template typename namespace using new delete this throw try catch final operator \
        friend mutable explicit constexpr noexcept decltype static_cast dynamic_cast reinterpret_cast const_cast nil self super YES NO \
        id instancetype import include define ifdef ifndef endif pragma
        """))
    static let swift = Language(name: "swift", lineComments: slash, blockComments: cBlock, quotes: Array("\"".utf8),
                                longQuotes: [Pair("\"\"\"", "\"\"\"")], keywords: words("""
        associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private protocol \
        public rethrows static struct subscript typealias var break case continue default defer do else fallthrough for guard if in \
        repeat return switch where while as catch false is nil super self Self throw throws true try async await actor some any \
        nonisolated isolated mutating lazy weak unowned final override required convenience dynamic indirect get set willSet didSet \
        macro consuming borrowing package
        """))
    static let jvm = Language(name: "java", lineComments: slash, blockComments: cBlock, quotes: Array("\"'".utf8),
                              longQuotes: [Pair("\"\"\"", "\"\"\"")], keywords: words("""
        abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally \
        float for goto if implements import instanceof int interface long native new package private protected public return short \
        static strictfp super switch synchronized this throw throws transient try void volatile while true false null var val fun \
        object when is in out override open data sealed companion lateinit suspend inline internal typealias def trait yield with \
        namespace using string bool decimal readonly ref sealed struct async await dynamic late required extension mixin
        """))
    static let javaScript = Language(name: "javascript", lineComments: slash, blockComments: cBlock, quotes: Array("\"'".utf8),
                                     longQuotes: [Pair("`", "`")], keywords: words("""
        break case catch class const continue debugger default delete do else export extends finally for function if import in \
        instanceof let new return super switch this throw try typeof var void while with yield async await of static get set null \
        undefined true false NaN Infinity interface type enum implements private public protected readonly declare namespace \
        abstract as keyof infer never unknown any number string boolean symbol bigint satisfies from
        """))
    static let go = Language(name: "go", lineComments: slash, blockComments: cBlock, quotes: Array("\"'".utf8),
                             longQuotes: [Pair("`", "`", escapes: false)], keywords: words("""
        break case chan const continue default defer else fallthrough for func go goto if import interface map package range return \
        select struct switch type var true false nil iota
        """))
    static let rust = Language(name: "rust", lineComments: slash, blockComments: cBlock, quotes: Array("\"".utf8), keywords: words("""
        as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref \
        return self Self static struct super trait true type unsafe use where while
        """))
    static let php = Language(name: "php", lineComments: slash + hash, blockComments: cBlock, quotes: Array("\"'".utf8), keywords: words("""
        abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty \
        extends final finally fn for foreach function global goto if implements include include_once instanceof interface isset \
        list match namespace new or print private protected public readonly require require_once return static switch throw trait \
        try unset use var while xor yield true false null
        """))
    static let python = Language(name: "python", lineComments: hash, quotes: Array("\"'".utf8),
                                 longQuotes: [Pair("\"\"\"", "\"\"\""), Pair("'''", "'''")], keywords: words("""
        and as assert async await break class continue def del elif else except finally for from global if import in is lambda \
        nonlocal not or pass raise return try while with yield True False None match case self
        """))
    static let ruby = Language(name: "ruby", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("""
        alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo rescue \
        retry return self super then true undef unless until when while yield require attr_accessor attr_reader private
        """))
    static let shell = Language(name: "shell", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("""
        if then else elif fi case esac for while until do done in function select time return exit export local readonly declare \
        unset shift source alias echo cd set true false
        """))
    static let sql = Language(name: "sql", lineComments: ["--"].map { Array($0.utf8) }, blockComments: cBlock, quotes: Array("\"'".utf8),
                              keywords: words("""
        select from where insert into values update set delete create table drop alter add index primary key foreign references \
        join inner left right outer full on as and or not null is in exists between like group by order having limit offset union \
        all distinct case when then else end default unique view begin commit rollback transaction with returning int integer \
        text varchar boolean date timestamp asc desc count
        """), caseInsensitive: true)
    static let lua = Language(name: "lua", lineComments: ["--"].map { Array($0.utf8) }, blockComments: [Pair("--[[", "]]", escapes: false)],
                              quotes: Array("\"'".utf8), keywords: words("""
        and break do else elseif end false for function goto if in local nil not or repeat return then true until while
        """))
    static let yaml = Language(name: "yaml", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("true false null yes no on off"))
    static let toml = Language(name: "toml", lineComments: hash + [";"].map { Array($0.utf8) }, quotes: Array("\"'".utf8),
                               longQuotes: [Pair("\"\"\"", "\"\"\""), Pair("'''", "'''", escapes: false)], keywords: words("true false"))
    static let css = Language(name: "css", blockComments: cBlock, quotes: Array("\"'".utf8), keywords: words("important inherit initial unset none auto"))
    static let scss = Language(name: "scss", lineComments: slash, blockComments: cBlock, quotes: Array("\"'".utf8),
                               keywords: words("important inherit initial unset none auto if else each for mixin include extend use"))
    static let json = Language(name: "json", lineComments: slash, blockComments: cBlock, quotes: Array("\"".utf8), keywords: words("true false null"))
    static let make = Language(name: "make", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("ifeq ifneq ifdef ifndef else endif include define endef export"))
    static let docker = Language(name: "dockerfile", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("""
        from run cmd label expose env add copy entrypoint volume user workdir arg onbuild stopsignal healthcheck shell as
        """), caseInsensitive: true)
    static let r = Language(name: "r", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("if else repeat while function for in next break TRUE FALSE NULL Inf NaN NA library"))
    static let perl = Language(name: "perl", lineComments: hash, quotes: Array("\"'".utf8), keywords: words("my our sub if elsif else unless while for foreach return use package last next local"))
    static let elixir = Language(name: "elixir", lineComments: hash, quotes: Array("\"'".utf8), longQuotes: [Pair("\"\"\"", "\"\"\"")],
                                 keywords: words("def defp defmodule do end if else case cond fn when true false nil import alias require use"))
    static let haskell = Language(name: "haskell", lineComments: ["--"].map { Array($0.utf8) }, blockComments: [Pair("{-", "-}", escapes: false)],
                                  quotes: Array("\"".utf8), keywords: words("""
        case class data deriving do else if import in infix instance let module newtype of then type where True False
        """))
    static let diff = Language(name: "diff", marksLines: true)

    static let byExtension: [String: Language] = {
        var map: [String: Language] = [:]
        func add(_ language: Language, _ extensions: String) { for ext in extensions.split(separator: " ") { map[String(ext)] = language } }
        add(c, "c h cpp cc cxx c++ hpp hh hxx m mm ino")
        add(swift, "swift")
        add(jvm, "java kt kts scala sc groovy gradle dart cs")
        add(javaScript, "js mjs cjs jsx ts tsx mts cts")
        add(go, "go")
        add(rust, "rs")
        add(php, "php")
        add(python, "py pyw pyi")
        add(ruby, "rb rake gemspec")
        add(shell, "sh bash zsh fish ksh command env")
        add(sql, "sql")
        add(lua, "lua")
        add(yaml, "yaml yml")
        add(toml, "toml ini cfg conf properties")
        add(css, "css")
        add(scss, "scss less")
        add(json, "jsonc json5")
        add(r, "r")
        add(perl, "pl pm")
        add(elixir, "ex exs")
        add(haskell, "hs")
        add(diff, "diff patch")
        return map
    }()

    static let byName: [String: Language] = [
        "makefile": make, "gnumakefile": make, "dockerfile": docker, "containerfile": docker,
        "gemfile": ruby, "rakefile": ruby, "podfile": ruby, "fastfile": ruby, "brewfile": ruby, "vagrantfile": ruby,
        ".bashrc": shell, ".zshrc": shell, ".profile": shell, ".bash_profile": shell, ".zprofile": shell, ".env": shell,
        ".gitignore": toml, ".gitattributes": toml, ".dockerignore": toml, ".npmrc": toml, ".editorconfig": toml,
    ]
}
