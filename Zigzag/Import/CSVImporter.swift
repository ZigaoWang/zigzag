import Foundation

/// Password exports: Apple Passwords, Chrome and its relatives, Firefox, Bitwarden, LastPass, 1Password's CSV.
/// The format is told apart by its header row; fields are found by name, not position.
nonisolated enum CSVImporter {
    enum Format: String, Sendable {
        case applePasswords = "Apple Passwords"
        case chrome = "Chrome"
        case firefox = "Firefox"
        case bitwarden = "Bitwarden"
        case lastPass = "LastPass"
        case onePassword = "1Password"
    }

    /// Column names for each field, in each format (all compared in lower case).
    private struct Columns {
        let url: String
        let username: String
        let password: String
        var title: String?
        var notes: String?
        var otp: String?
    }

    private static let formats: [(Format, Set<String>, Columns)] = [
        (.applePasswords, ["title", "url", "username", "password", "otpauth"], Columns(url: "url", username: "username", password: "password", title: "title", notes: "notes", otp: "otpauth")),
        (.bitwarden, ["login_uri", "login_username", "login_password"], Columns(url: "login_uri", username: "login_username", password: "login_password", title: "name", notes: "notes", otp: "login_totp")),
        (.lastPass, ["url", "username", "password", "extra", "grouping"], Columns(url: "url", username: "username", password: "password", title: "name", notes: "extra", otp: "totp")),
        (.firefox, ["url", "username", "password", "httprealm", "formactionorigin"], Columns(url: "url", username: "username", password: "password")),
        (.onePassword, ["title", "url", "username", "password"], Columns(url: "url", username: "username", password: "password", title: "title", notes: "notes", otp: "otpauth")),
        (.chrome, ["name", "url", "username", "password"], Columns(url: "url", username: "username", password: "password", title: "name", notes: "note", otp: "otpauth")),
    ]

    enum Failure: Error { case unreadable, unknownFormat, empty }

    static func read(_ file: URL) -> Result<(Format, ImportBatch), Failure> {
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return .failure(.unreadable)
        }
        return parse(text)
    }

    static func parse(_ text: String) -> Result<(Format, ImportBatch), Failure> {
        let table = rows(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard let header = table.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) else { return .failure(.empty) }
        let names = Set(header)
        guard let (format, _, columns) = formats.first(where: { $0.1.isSubset(of: names) }) else { return .failure(.unknownFormat) }
        func index(_ name: String?) -> Int? { name.flatMap { header.firstIndex(of: $0) } }
        guard let urlIndex = index(columns.url), let userIndex = index(columns.username), let passIndex = index(columns.password) else {
            return .failure(.unknownFormat)
        }
        let notesIndex = index(columns.notes), otpIndex = index(columns.otp)
        // Zigzag's export prefixes formula-like text with ' for spreadsheets; strip it here.
        let isOwnExport = header == zigzagExportHeader
        func restore(_ text: String) -> String { isOwnExport ? unneutralized(text) : text }
        var batch = ImportBatch()
        var skipped = 0
        for row in table.dropFirst() where row.count > max(urlIndex, userIndex, passIndex) {
            let password = row[passIndex]
            let sites = (format == .bitwarden ? addresses(in: row[urlIndex]) : [row[urlIndex]]).compactMap(website)
            guard !password.isEmpty, !sites.isEmpty else { skipped += 1; continue }
            // A login fills all over its site (`Origin.fills`), so addresses of one site share one.
            var origins: [Origin] = []
            for site in sites {
                guard let origin = Origin(site), !origins.contains(where: { $0.fills(on: origin) }) else { continue }
                origins.append(origin)
                var login = ImportBatch.Login(url: site, username: restore(row[userIndex]), password: SecretString(password), created: nil)
                if let notesIndex, notesIndex < row.count { login.notes = restore(row[notesIndex]) }
                if let otpIndex, otpIndex < row.count { login.otpAuth = restore(row[otpIndex]) }
                batch.logins.append(login)
            }
        }
        if skipped > 0 {
            batch.problems.append(ImportProblem(message: String(localized: "\(skipped) entries had no website or no password, so they were left out.",
                                                                    comment: "Problem in the Import window after reading a passwords file: how many entries were left out."),
                                                fix: .none))
        }
        return batch.logins.isEmpty && skipped == 0 ? .failure(.empty) : .success((format, batch))
    }

    /// The website a login is for.
    private static func website(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let url = bareAddress(text) ?? URL(string: text), Origin(url) != nil else { return nil }
        return url
    }

    /// "twitter.com", "nas.local:5000/login" or "192.168.1.1" with the scheme the address bar opens it with; nil for
    /// anything else.
    private static func bareAddress(_ text: String) -> URL? {
        let host = text.prefix { !":/?#".contains($0) }.lowercased()
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ label in
            !label.isEmpty && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }) else { return nil }
        if CommandRanker.opensOverHTTP(host) { return URL(string: "http://" + text) }
        guard labels.count > 1, let last = labels.last, CommandRanker.isTopLevelDomain(String(last)) else { return nil }
        return URL(string: "https://" + text)
    }

    /// Bitwarden puts all of a login's addresses in one cell, with commas between. A path can hold a comma too: there it
    /// parts two addresses only before one that stands on its own.
    private static func addresses(in cell: String) -> [String] {
        var found: [String] = []
        for piece in cell.components(separatedBy: ",") {
            let start = piece.trimmingCharacters(in: .whitespaces)
            let inPath = found.last?.split(separator: "://", maxSplits: 1).last?.contains { "/?#".contains($0) } == true
            if inPath, bareAddress(start) == nil, !start.contains(#/^[\w+.-]+:///#) {
                found[found.count - 1] += "," + piece
            } else {
                found.append(piece)
            }
        }
        return found
    }

    /// Header of Zigzag's own password export (`PasswordExport`).
    static let zigzagExportHeader = ["name", "url", "username", "password", "note", "otpauth"]

    /// Strips the ' `PasswordExport.field` puts before =, +, -, @, tab or return; other quotes are kept.
    static func unneutralized(_ text: String) -> String {
        guard text.hasPrefix("'"), let next = text.unicodeScalars.dropFirst().first, "=+-@\t\r".unicodeScalars.contains(next) else { return text }
        return String(text.dropFirst())
    }

    /// RFC 4180: quoted fields may hold commas, quotes ("") and line breaks.
    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = text.makeIterator()
        var pending: Character?
        while let char = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else { quoted = false }
                } else {
                    field.append(char)
                }
                continue
            }
            switch char {
            case "\"" where field.isEmpty: quoted = true
            case ",": row.append(field); field = ""
            case "\n", "\r\n", "\r":
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            default: field.append(char)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}
