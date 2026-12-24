import Foundation

/// CSV and TSV as a table for the file viewer (`FilePage`), the first row its header. Fields are read as RFC 4180
/// has them: quoted fields may hold the separator, line breaks and `""` for a quote. The separator is a tab for
/// TSV; for CSV, whichever of comma, semicolon or tab the first line uses most, as spreadsheets export them.
nonisolated enum CSVHTML {
    struct Rendered: Sendable, Equatable {
        /// The `<table>`.
        let table: String
        /// Rows after the header, all of them, and how many the table shows.
        let rows: Int
        let shown: Int
        /// The widest row's columns, and how many the table shows.
        let columns: Int
        let shownColumns: Int
    }

    /// Past this many rows, the rest are in Raw: a table that long is slow to lay out and no one scrolls it.
    static let maxRows = 10_000
    /// Past this many columns, the rest are in Raw: every row is filled out to the table's width, so one very wide
    /// row would make each of the others as wide.
    static let maxColumns = 1_000

    static func separator(for text: String, tabs: Bool) -> UInt8 {
        if tabs { return 0x09 }
        var counts: [UInt8: Int] = [0x2C: 0, 0x3B: 0, 0x09: 0]
        var quoted = false
        for byte in text.utf8.prefix(64 << 10) {
            if byte == 0x22 { quoted.toggle() }
            else if !quoted, byte == 0x0A { break }
            else if !quoted, counts[byte] != nil { counts[byte]! += 1 }
        }
        let comma = counts[0x2C]!, semicolon = counts[0x3B]!, tab = counts[0x09]!
        if semicolon > comma, semicolon >= tab { return 0x3B }
        if tab > comma, tab > semicolon { return 0x09 }
        return 0x2C
    }

    /// The fields of every row.
    static func rows(_ text: String, separator: UInt8, limit: Int = .max) -> (rows: [[String]], total: Int) {
        var rows: [[String]] = []
        var total = 0
        var row: [String] = []
        var field: [UInt8] = []
        var quoted = false
        var bytes = Array(text.utf8)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }
        let n = bytes.count
        var i = 0
        func endField() { row.append(String(decoding: field, as: UTF8.self)); field.removeAll(keepingCapacity: true) }
        func endRow() {
            endField()
            if total < limit { rows.append(row) }
            total += 1
            row.removeAll(keepingCapacity: true)
        }
        while i < n {
            let c = bytes[i]
            if quoted {
                if c == 0x22 {
                    if i + 1 < n, bytes[i + 1] == 0x22 { field.append(0x22); i += 2; continue }
                    quoted = false
                } else {
                    field.append(c)
                }
                i += 1
                continue
            }
            switch c {
            case 0x22 where field.isEmpty: quoted = true
            case separator: endField()
            case 0x0D where i + 1 < n && bytes[i + 1] == 0x0A: break
            case 0x0A: endRow()
            default: field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return (rows, total)
    }

    /// The table: the header's row stays at the top as you scroll, each row has its number, and a column of numbers
    /// lines up on the right, its heading with it.
    static func render(_ text: String, tabs: Bool, maxRows: Int = maxRows) -> Rendered {
        let (rows, total) = Self.rows(text, separator: separator(for: text, tabs: tabs), limit: maxRows + 1)
        guard let header = rows.first else { return Rendered(table: "", rows: 0, shown: 0, columns: 0, shownColumns: 0) }
        let body = rows.dropFirst()
        let widest = rows.reduce(0) { max($0, $1.count) }
        let columns = min(widest, maxColumns)
        // Which columns hold only numbers, blanks aside; nil for one with nothing in it.
        var numbers = [Bool?](repeating: nil, count: columns)
        for row in body {
            for (column, field) in row.prefix(columns).enumerated() where !field.isEmpty && numbers[column] != false {
                numbers[column] = isNumber(field)
            }
        }
        var out = ""
        out.reserveCapacity(text.utf8.count * 2)
        out += "<table class=\"grid\">\n<thead><tr><th class=\"r\"></th>"
        for column in 0..<columns {
            out += numbers[column] == true ? "<th class=\"n\">" : "<th>"
            if column < header.count { MarkdownHTML.escape(header[column], into: &out) }
            out += "</th>"
        }
        out += "</tr></thead>\n<tbody>\n"
        for (number, row) in body.enumerated() {
            out += "<tr><td class=\"r\">\(number + 1)</td>"
            for column in 0..<columns {
                let field = column < row.count ? row[column] : ""
                out += isNumber(field) ? "<td class=\"n\">" : "<td>"
                MarkdownHTML.escape(field, into: &out)
                out += "</td>"
            }
            out += "</tr>\n"
        }
        out += "</tbody>\n</table>\n"
        return Rendered(table: out, rows: max(0, total - 1), shown: body.count, columns: widest, shownColumns: columns)
    }

    /// `12`, `-3.5`, `1,234.50`, `40%`, `$9.99`: a figure to line up on the right.
    static func isNumber(_ field: String) -> Bool {
        var digits = 0
        for (index, scalar) in field.unicodeScalars.enumerated() {
            switch scalar {
            case "0"..."9": digits += 1
            case ".", ",", " ": continue
            case "-", "+", "$", "€", "£", "¥": if index != 0 { return false }
            case "%": if digits == 0 { return false }
            default: return false
            }
        }
        return digits > 0 && field.count <= 32
    }
}
