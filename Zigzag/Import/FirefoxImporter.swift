import CommonCrypto
import CryptoKit
import Foundation

/// Firefox and browsers built on it (Zen). Profiles come from `profiles.ini`; passwords from `logins.json`,
/// encrypted with keys kept in `key4.db`; bookmarks and history from `places.sqlite`.
///
/// Without a primary password the keys open with an empty one, so nothing needs asking. With one, the person
/// types it and it's used once, in memory.
nonisolated enum FirefoxImporter {
    struct Browser: Sendable, Hashable {
        let name: String
        /// Its app, then others keeping their profiles in the same folder.
        let bundleIDs: [String]
        /// Under ~/Library/Application Support.
        let root: String

        /// The app on this Mac, for its icon.
        var bundleID: String { BrowserFolders.installedApp(bundleIDs) }
    }

    static let browsers: [Browser] = [
        // Developer Edition and Nightly list their own profiles in Firefox's profiles.ini: one source brings all.
        Browser(name: "Firefox", bundleIDs: ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"], root: "Firefox"),
        Browser(name: "Zen", bundleIDs: ["app.zen-browser.zen"], root: "zen"),
    ]

    static func rootURL(of browser: Browser) -> URL {
        BrowserFolders.applicationSupport.appendingPathComponent(browser.root, isDirectory: true)
    }

    /// Profile folders with data in them, the one the browser opens first. `root`: the browser's folder, when not its
    /// own (a test's made-up one).
    static func profiles(of browser: Browser, in root: URL? = nil) -> [URL] {
        let root = root ?? rootURL(of: browser)
        guard let ini = try? String(contentsOf: root.appendingPathComponent("profiles.ini"), encoding: .utf8) else { return [] }
        var paths: [String] = []
        var installDefaults: [String] = []
        var section = ""
        for line in ini.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { section = line; continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq], value = String(line[line.index(after: eq)...])
            if section.hasPrefix("[Install"), key == "Default" { installDefaults.append(value) }
            if section.hasPrefix("[Profile"), key == "Path" { paths.append(value) }
        }
        // The [Install…] default is the profile the browser actually uses; it goes first.
        let ordered = installDefaults + paths.filter { !installDefaults.contains($0) }
        return ordered.map { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : root.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("places.sqlite").path) }
    }

    static func isInstalled(_ browser: Browser) -> Bool { !profiles(of: browser).isEmpty }

    static func read(_ browser: Browser, _ choice: ChromiumImporter.Choice, primaryPassword: String = "", in root: URL? = nil) -> ImportBatch {
        var batch = ImportBatch()
        var unopened = 0
        for profile in profiles(of: browser, in: root) {
            if choice.contains(.passwords) { unopened += readLogins(browser, profile, primaryPassword, into: &batch) }
            if choice.contains(.bookmarks) { batch.bookmarks += bookmarks(at: profile.appendingPathComponent("places.sqlite")) }
            if choice.contains(.history) { batch.history += history(at: profile.appendingPathComponent("places.sqlite")) }
            if choice.contains(.cookies) {
                let read = SignInImporter.firefox(at: profile.appendingPathComponent("cookies.sqlite"))
                batch.cookies += read.cookies
                batch.unreadableCookies += read.unreadable
            }
        }
        // Never a quiet zero: passwords that are there but wouldn't open are said, as Chrome's are.
        if unopened > 0 {
            let message = batch.logins.isEmpty
                ? String(localized: "\(browser.name)’s passwords are in a format Zigzag can’t read. Export them from \(browser.name)’s Passwords page as a CSV file, then choose it here.",
                         comment: "Problem in the Import window. The placeholder is a browser's name, like Firefox.")
                : String(localized: "\(unopened) passwords from \(browser.name) couldn’t be opened. Export your passwords from \(browser.name)’s Passwords page as a CSV file, then choose it here.",
                         comment: "Problem in the Import window: how many passwords couldn't be opened, then a browser's name, like Firefox.")
            batch.problems.append(ImportProblem(message: message, fix: .exportFromApplePasswords))
        }
        return batch
    }

    /// How much a browser holds, without reading any password.
    static func counts(_ browser: Browser) -> (passwords: Int, bookmarks: Int, history: Int) {
        var passwords = 0, bookmarks = 0, history = 0
        for profile in profiles(of: browser) {
            if let data = try? Data(contentsOf: profile.appendingPathComponent("logins.json")),
               let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                passwords += (file["logins"] as? [Any])?.count ?? 0
            } else if FileManager.default.fileExists(atPath: profile.appendingPathComponent("logins.db").path),
                      let db = SQLiteReader(profile.appendingPathComponent("logins.db")) {
                db.rows("SELECT (SELECT count(*) FROM loginsL WHERE is_deleted = 0) + (SELECT count(*) FROM loginsM WHERE is_deleted = 0)") { passwords += Int($0.int(0)) }
            }
            let places = profile.appendingPathComponent("places.sqlite")
            if let db = SQLiteReader(places) {
                db.rows("SELECT count(*) FROM moz_bookmarks WHERE type = 1") { bookmarks += Int($0.int(0)) }
                db.rows("SELECT count(*) FROM moz_places WHERE last_visit_date IS NOT NULL") { history += Int($0.int(0)) }
            }
        }
        return (passwords, bookmarks, history)
    }

    // MARK: Passwords

    /// Adds a profile's logins to `batch`; how many are there but wouldn't open.
    private static func readLogins(_ browser: Browser, _ profile: URL, _ primaryPassword: String, into batch: inout ImportBatch) -> Int {
        let json = profile.appendingPathComponent("logins.json")
        if let data = try? Data(contentsOf: json), let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let logins = file["logins"] as? [[String: Any]], !logins.isEmpty {
            switch keys(in: profile, primaryPassword: primaryPassword) {
            case .failure(.primaryPassword):
                if !batch.problems.contains(where: { $0.fix == .primaryPassword }) {
                    let message = primaryPassword.isEmpty
                        ? String(localized: "\(browser.name) has a primary password. Type it to bring its passwords over.",
                                 comment: "Problem in the Import window. The placeholder is a browser's name, like Firefox; primary password is Firefox's own term.")
                        : String(localized: "That isn’t \(browser.name)’s primary password. Check it and try again.",
                                 comment: "Problem in the Import window. The placeholder is a browser's name, like Firefox; primary password is Firefox's own term.")
                    batch.problems.append(ImportProblem(message: message, fix: .primaryPassword))
                }
                return 0
            case .failure(.unreadable):
                return logins.count { $0["encryptedPassword"] is String }
            case .success(let keys):
                var unopened = 0
                for login in logins {
                    // A login deleted with Sync on stays listed, without a password.
                    guard let host = login["hostname"] as? String, let url = URL(string: host),
                          let encrypted = login["encryptedPassword"] as? String else { continue }
                    guard let user = (login["encryptedUsername"] as? String).flatMap({ decryptField($0, keys: keys) }),
                          let password = decryptField(encrypted, keys: keys) else { unopened += 1; continue }
                    guard !password.isEmpty else { continue }
                    let created = (login["timeCreated"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
                    var imported = ImportBatch.Login(url: url, username: user.withUnsafeString { $0 }, password: password, created: created)
                    imported.changed = (login["timePasswordChanged"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
                    batch.logins.append(imported)
                }
                return unopened
            }
        }
        // Newer builds keep logins in a database with a different scheme. Say so rather than guess.
        let db = profile.appendingPathComponent("logins.db")
        if FileManager.default.fileExists(atPath: db.path), let reader = SQLiteReader(db) {
            var count: Int64 = 0
            reader.rows("SELECT (SELECT count(*) FROM loginsL WHERE is_deleted = 0) + (SELECT count(*) FROM loginsM WHERE is_deleted = 0)") { count = $0.int(0) }
            if count > 0 {
                batch.problems.append(ImportProblem(message: String(localized: "\(browser.name) keeps its \(count) passwords in a newer format Zigzag can’t read yet. Export them from \(browser.name)’s Passwords page as a CSV file, then choose it here.",
                                                                    comment: "Problem in the Import window. The placeholders are a browser's name, like Firefox, and how many passwords it has."),
                                                    fix: .exportFromApplePasswords))
            }
        }
        return 0
    }

    enum KeyError: Error { case primaryPassword, unreadable }

    /// A key and the id a login names it by.
    struct Key { let id: Data; let value: Data }

    /// The keys in key4.db. Firefox 144 added an AES one beside the 3DES one, under the same id.
    static func keys(in profile: URL, primaryPassword: String) -> Result<[Key], KeyError> {
        guard let db = SQLiteReader(profile.appendingPathComponent("key4.db")) else { return .failure(.unreadable) }
        var globalSalt = Data(), check = Data()
        db.rows("SELECT item1, item2 FROM metaData WHERE id = 'password'") { globalSalt = $0.data(0); check = $0.data(1) }
        guard !globalSalt.isEmpty, !check.isEmpty else { return .failure(.unreadable) }
        // If the check value doesn't come out as "password-check", the primary password is missing or wrong. Each
        // profile has its own: one without any opens with an empty one, whatever was typed for another.
        let opens = { (password: String) in decryptPBE(check, globalSalt: globalSalt, password: password)?.prefix(14) == Data("password-check".utf8) }
        guard let password = ["", primaryPassword].first(where: opens) else { return .failure(.primaryPassword) }
        var keys: [Key] = []
        db.rows("SELECT a11, a102 FROM nssPrivate") { row in
            if let value = decryptPBE(row.data(0), globalSalt: globalSalt, password: password) { keys.append(Key(id: row.data(1), value: value)) }
        }
        return keys.isEmpty ? .failure(.unreadable) : .success(keys)
    }

    /// A value in key4.db: PBES2 (PBKDF2-HMAC-SHA256 + AES-256-CBC) since Firefox 72, SHA-1 and 3DES before. Updating
    /// Firefox leaves the older ones as they were.
    static func decryptPBE(_ der: Data, globalSalt: Data, password: String) -> Data? {
        guard let root = NSSDER.parse(der), root.children.count == 2,
              let algorithm = root.children.first, let ciphertext = root.children.last?.bytes,
              let params = algorithm.children.dropFirst().first, params.children.count == 2 else { return nil }
        // NSS picks the hash by the salt's length: newer Firefox makes a longer one when a primary password is set.
        let salted = globalSalt + Data(password.utf8)
        let base = globalSalt.count == SHA384.byteCount ? Data(SHA384.hash(data: salted)) : Data(Insecure.SHA1.hash(data: salted))
        // From a file on disk: numbers out of any sensible range mean it's damaged, never a reason to crash or stall.
        let sensible = 1...10_000_000
        if algorithm.children.first?.oid == "1.2.840.113549.1.12.5.1.3" {
            guard let salt = params.children[0].bytes, let iterations = params.children[1].integer, sensible.contains(iterations) else { return nil }
            let (key, iv) = pbeSHA1(password: base, salt: salt, iterations: iterations)
            return crypt(CCAlgorithm(kCCAlgorithm3DES), key: key, iv: iv, data: ciphertext)
        }
        guard algorithm.children.first?.oid == "1.2.840.113549.1.5.13" else { return nil }
        let kdf = params.children[0], cipher = params.children[1]
        guard kdf.children.first?.oid == "1.2.840.113549.1.5.12", let kdfParams = kdf.children.dropFirst().first,
              let salt = kdfParams.children.first?.bytes, kdfParams.children.count >= 2,
              let iterations = kdfParams.children[1].integer,
              cipher.children.first?.oid == "2.16.840.1.101.3.4.1.42", let ivTail = cipher.children.dropFirst().first?.bytes else { return nil }
        let keyLength = kdfParams.children.count >= 3 ? (kdfParams.children[2].integer ?? 32) : 32
        guard sensible.contains(iterations), (16...64).contains(keyLength) else { return nil }
        let key = pbkdf2SHA256(password: base, salt: salt, iterations: iterations, length: keyLength)
        // NSS stores 14 bytes of the IV and the DER prefix of an OCTET STRING (04 0e) supplies the rest.
        let iv = ivTail.count == 16 ? ivTail : Data([0x04, 0x0e]) + ivTail
        return crypt(CCAlgorithm(kCCAlgorithmAES), key: key, iv: iv, data: ciphertext)
    }

    /// A logins.json field: base64 DER of (key id, algorithm with IV, ciphertext); 3DES or AES-256.
    static func decryptField(_ base64: String, keys: [Key]) -> SecretString? {
        guard let der = Data(base64Encoded: base64), let root = NSSDER.parse(der), root.children.count == 3,
              let oid = root.children[1].children.first?.oid, let iv = root.children[1].children.dropFirst().first?.bytes,
              let ciphertext = root.children[2].bytes else { return nil }
        let cipher: (algorithm: Int, keyLength: Int)
        switch oid {
        case "1.2.840.113549.3.7": cipher = (kCCAlgorithm3DES, kCCKeySize3DES)
        case "2.16.840.1.101.3.4.1.42": cipher = (kCCAlgorithmAES, kCCKeySizeAES256)
        default: return nil
        }
        // The key it names, then the others, as NSS does. A certificate's key can be as long as an AES one.
        let id = root.children[0].bytes
        for key in keys.filter({ $0.id == id }) + keys.filter({ $0.id != id }) where key.value.count == cipher.keyLength {
            guard var plain = crypt(CCAlgorithm(cipher.algorithm), key: key.value, iv: iv, data: ciphertext) else { continue }
            defer { plain.resetBytes(in: 0..<plain.count) }
            // The wrong key can still end in valid padding; a username or password is always UTF-8. Checked byte by byte,
            // so it never becomes a String; control characters are fine, Firefox saves them.
            let damaged = transcode(plain.makeIterator(), from: UTF8.self, to: UTF8.self, stoppingOnError: true) { _ in }
            if !damaged { return SecretString(data: plain) }
        }
        return nil
    }

    /// NSS's own key derivation for SHA-1 and 3DES (nsspkcs5_PBKDF1Extended): a 24-byte key and an 8-byte IV.
    private static func pbeSHA1(password: Data, salt: Data, iterations: Int) -> (key: Data, iv: Data) {
        var hash = password + salt
        for _ in 0..<iterations { hash = Data(Insecure.SHA1.hash(data: hash)) }
        let hmac = { (data: Data) in Data(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: SymmetricKey(data: hash))) }
        let state = salt + Data(count: max(0, Insecure.SHA1.byteCount - salt.count))
        let bits = hmac(state + salt) + hmac(hmac(state) + salt)
        return (bits.prefix(kCCKeySize3DES), bits.suffix(kCCBlockSize3DES))
    }

    private static func pbkdf2SHA256(password: Data, salt: Data, iterations: Int, length: Int) -> Data {
        var out = Data(count: length)
        _ = out.withUnsafeMutableBytes { o in
            password.withUnsafeBytes { p in
                salt.withUnsafeBytes { s in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress?.assumingMemoryBound(to: CChar.self), password.count,
                                         s.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations),
                                         o.baseAddress?.assumingMemoryBound(to: UInt8.self), length)
                }
            }
        }
        return out
    }

    private static func crypt(_ algorithm: CCAlgorithm, key: Data, iv: Data, data: Data) -> Data? {
        // CCCrypt isn't told how long the IV is: it would read past the end of a short one.
        let block = algorithm == CCAlgorithm(kCCAlgorithm3DES) ? kCCBlockSize3DES : kCCBlockSizeAES128
        guard iv.count == block, data.count % block == 0 else { return nil }
        var out = Data(count: data.count)
        var moved = 0
        let outCount = out.count
        let status = out.withUnsafeMutableBytes { o in
            data.withUnsafeBytes { d in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
                CCCrypt(CCOperation(kCCDecrypt), algorithm, CCOptions(0), k.baseAddress, key.count, v.baseAddress,
                        d.baseAddress, data.count, o.baseAddress, outCount, &moved)
            } } }
        }
        defer { out.resetBytes(in: 0..<out.count) }
        // The padding is checked here: CCCrypt also succeeds with the wrong key.
        guard status == kCCSuccess, let pad = out.last, (1...block).contains(Int(pad)),
              out.suffix(Int(pad)).allSatisfy({ $0 == pad }) else { return nil }
        // A copy of its own, so clearing `out` doesn't clear what's handed back.
        return Data(out.dropLast(Int(pad)))
    }

    // MARK: Bookmarks and history

    static func bookmarks(at file: URL) -> [ImportBatch.Bookmark] {
        guard FileManager.default.fileExists(atPath: file.path), let db = SQLiteReader(file) else { return [] }
        // Every row, walked from the root in each folder's position order, so pages and folders come in the order
        // Firefox and Zen show them (#630). Firefox's own roots (the menu, the toolbar, Other Bookmarks) have guids
        // ending in "_____" and aren't folders of yours; the tags root holds tags, not bookmarks.
        struct Row { let id: Int64; let type: Int64; let parent: Int64; let position: Int64; let title: String; let guid: String; let url: String }
        var rows: [Int64: Row] = [:]
        db.rows("SELECT b.id, b.type, b.parent, b.position, b.title, b.guid, p.url FROM moz_bookmarks b LEFT JOIN moz_places p ON p.id = b.fk") { row in
            let item = Row(id: row.int(0), type: row.int(1), parent: row.int(2), position: row.int(3), title: row.string(4), guid: row.string(5), url: row.string(6))
            rows[item.id] = item
        }
        var children: [Int64: [Row]] = [:]
        var tops: [Row] = []
        for row in rows.values {
            if row.parent != row.id, rows[row.parent] != nil { children[row.parent, default: []].append(row) } else { tops.append(row) }
        }
        let topIDs = Set(tops.map(\.id))
        func ordered(_ list: [Row]) -> [Row] { list.sorted { ($0.position, $0.id) < ($1.position, $1.id) } }
        var result: [ImportBatch.Bookmark] = []
        var seen: Set<Int64> = []
        func walk(_ row: Row, in path: [String], onBar: Bool, depth: Int) {
            guard seen.insert(row.id).inserted, depth < 64 else { return }
            switch row.type {
            case 2:
                guard row.guid != "tags________" else { return }
                let isRoot = row.guid.hasSuffix("_____") || topIDs.contains(row.id)
                let bar = onBar || row.guid == "toolbar_____"
                let name = row.title.isEmpty ? String(localized: "Folder", comment: "Name of an imported folder that had none.") : row.title
                let inner = isRoot || path.count >= 32 ? path : path + [name]
                for child in ordered(children[row.id] ?? []) { walk(child, in: inner, onBar: bar, depth: depth + 1) }
            case 1:
                // A bookmark without a name stays without one, as Firefox and Zen show it: just its icon.
                guard let url = URL(string: row.url), url.scheme == "http" || url.scheme == "https" else { return }
                result.append(ImportBatch.Bookmark(url: url, title: row.title, folders: path, onBar: onBar))
            default:
                break
            }
        }
        for top in ordered(tops) { walk(top, in: [], onBar: false, depth: 0) }
        return result
    }

    private static func history(at file: URL) -> [(URL, String, Int, Date)] {
        guard FileManager.default.fileExists(atPath: file.path), let db = SQLiteReader(file) else { return [] }
        var result: [(URL, String, Int, Date)] = []
        db.rows("SELECT url, title, visit_count, last_visit_date FROM moz_places WHERE hidden = 0 AND last_visit_date IS NOT NULL ORDER BY last_visit_date DESC LIMIT 50000") { row in
            guard let url = URL(string: row.string(0)), HistoryStore.shouldRecord(url), row.int(3) > 0 else { return }
            result.append((url, row.string(1), Int(row.int(2)), Date(timeIntervalSince1970: Double(row.int(3)) / 1_000_000)))
        }
        return result
    }
}

/// Just enough DER to read NSS's structures: sequences, OIDs, integers, octet strings.
nonisolated struct NSSDER {
    let tag: UInt8
    /// The bytes of a plain value; empty for a sequence, whose content is in `children`.
    let value: Data
    let children: [NSSDER]

    var bytes: Data? { tag == 0x04 ? value : nil }
    var integer: Int? {
        guard tag == 0x02, value.count <= 8 else { return nil }
        return value.reduce(0) { $0 << 8 | Int($1) }
    }
    var oid: String? {
        guard tag == 0x06, let first = value.first else { return nil }
        var parts = [Int(first) / 40, Int(first) % 40]
        var current = 0
        for byte in value.dropFirst() {
            current = current << 7 | Int(byte & 0x7F)
            if byte & 0x80 == 0 { parts.append(current); current = 0 }
        }
        return parts.map(String.init).joined(separator: ".")
    }

    static func parse(_ data: Data) -> NSSDER? {
        var index = data.startIndex
        return read(data, &index, end: data.endIndex, depth: 0)
    }

    private static func read(_ data: Data, _ index: inout Data.Index, end: Data.Index, depth: Int) -> NSSDER? {
        // NSS nests five deep. A damaged file nested without end must not run the stack out.
        guard depth <= 32, index < end else { return nil }
        let tag = data[index]
        index += 1
        guard index < end else { return nil }
        var length = Int(data[index])
        index += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, end - index >= count else { return nil }
            length = 0
            for _ in 0..<count { length = length << 8 | Int(data[index]); index += 1 }
        }
        guard end - index >= length else { return nil }
        let valueEnd = index + length
        defer { index = valueEnd }
        guard tag & 0x20 != 0 else { return NSSDER(tag: tag, value: data.subdata(in: index..<valueEnd), children: []) }
        // Constructed (SEQUENCE, SET): read in place, so a nested value isn't copied once per level.
        var children: [NSSDER] = []
        var inner = index
        while inner < valueEnd, let child = read(data, &inner, end: valueEnd, depth: depth + 1) { children.append(child) }
        return NSSDER(tag: tag, value: Data(), children: children)
    }
}
