import AppKit
import Foundation
import Testing
import SQLite3
import os
import WebKit
@testable import Zigzag

/// Known answers made outside Zigzag (Python's PBKDF2 and openssl), so these check Chromium's real scheme,
/// not just that our code agrees with itself.
struct ChromiumDecryptionTests {
    static let secret = Data("test-safe-storage".utf8)
    static let expectedKey = "a2b53d31770eef94e94ed19844dc81a6"
    static let ciphertext = "fe2d7ad3b89d89b78c3f5d1bf852fc72dea43804f5c1b5946dde430a212b45da"

    @Test func derivesChromiumsKey() {
        #expect(ChromiumImporter.deriveKey(Self.secret).hex == Self.expectedKey)
    }

    @Test func decryptsAV10Value() throws {
        let value = Data("v10".utf8) + Data(hex: Self.ciphertext)
        let password = try #require(ChromiumImporter.decrypt(value, key: ChromiumImporter.deriveKey(Self.secret)))
        #expect(password.matches(SecretString("zigzag-test-password")))
    }

    @Test func refusesTheWrongKeyAndOtherFormats() {
        let value = Data("v10".utf8) + Data(hex: Self.ciphertext)
        #expect(ChromiumImporter.decrypt(value, key: ChromiumImporter.deriveKey(Data("wrong".utf8)))?.matches(SecretString("zigzag-test-password")) != true)
        #expect(ChromiumImporter.decrypt(Data("v11".utf8) + Data(hex: Self.ciphertext), key: ChromiumImporter.deriveKey(Self.secret)) == nil)
    }

    /// A password file with one login that opens, one that won't, and a sign-in with no password: the one that
    /// won't is counted, so the import can say so instead of quietly bringing fewer.
    @Test func countsPasswordsThatWontOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Login Data")
        let good = "76313" + "0" + Self.ciphertext  // "v10" + the known ciphertext
        let bad = "763130" + String(repeating: "ab", count: 32)
        let sql = """
        CREATE TABLE logins (origin_url TEXT, username_value TEXT, password_value BLOB, date_created INTEGER, date_password_modified INTEGER, blacklisted_by_user INTEGER);
        INSERT INTO logins VALUES ('https://example.com/login', 'a', X'\(good)', 0, 0, 0);
        INSERT INTO logins VALUES ('https://example.com/login', 'b', X'\(bad)', 0, 0, 0);
        INSERT INTO logins VALUES ('https://example.com/login', 'c', X'', 0, 0, 0);
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [file.path, sql]
        try process.run()
        process.waitUntilExit()
        let read = ChromiumImporter.logins(at: file, key: ChromiumImporter.deriveKey(Self.secret))
        #expect(read.logins.map(\.username) == ["a"])
        #expect(read.unreadable == 1)
    }

    @Test func convertsChromiumTime() {
        // 2026-01-01 00:00:00 UTC in microseconds since 1601.
        let date = ChromiumImporter.date(13_411_699_200_000_000)
        #expect(date == ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z"))
        #expect(ChromiumImporter.date(0) == nil)
    }
}

private extension Data {
    init(hex: String) {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        self = data
    }

    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

struct CSVImportTests {
    func logins(_ text: String) throws -> (CSVImporter.Format, [ImportBatch.Login]) {
        guard case .success(let (format, batch)) = CSVImporter.parse(text) else { throw CSVImporter.Failure.unknownFormat }
        return (format, batch.logins)
    }

    @Test func readsApplePasswords() throws {
        let (format, logins) = try logins("Title,URL,Username,Password,Notes,OTPAuth\ngithub.com,https://github.com/,octo,p@ss,\"line one\nline two\",otpauth://totp/x\n")
        #expect(format == .applePasswords)
        #expect(logins.count == 1)
        #expect(logins[0].username == "octo")
        #expect(logins[0].password.matches(SecretString("p@ss")))
        #expect(logins[0].notes == "line one\nline two")
        #expect(logins[0].otpAuth == "otpauth://totp/x")
    }

    @Test func readsChromeWithQuotesAndCommas() throws {
        let (format, logins) = try logins("name,url,username,password,note\r\nExample,https://example.com,\"a, b\",\"he said \"\"hi\"\"\",\r\n")
        #expect(format == .chrome)
        #expect(logins[0].username == "a, b")
        #expect(logins[0].password.matches(SecretString("he said \"hi\"")))
    }

    /// Imported bookmarks keep their folders, nested as they were, and pages in the same folder share it.
    @Test func bookmarkFoldersComeOver() {
        let ids = (0..<4).map { _ in UUID() }
        let folders = Library.filed(ids, paths: [["Work"], ["Work", "Docs"], [], ["Work"]], into: [])
        #expect(folders.count == 2)
        let work = folders.first { $0.name == "Work" }, docs = folders.first { $0.name == "Docs" }
        #expect(work?.parentID == nil)
        #expect(docs?.parentID == work?.id)
        #expect(work?.bookmarkIDs == [ids[0], ids[3]])
        #expect(docs?.bookmarkIDs == [ids[1]])
        #expect(Library.filed([UUID()], paths: [["A", "B", "C", "D", "E", "F"]], into: []).count == 6)
    }

    /// Firefox's bookmarks come with their folders, its own roots left out.
    @Test func firefoxBookmarksKeepTheirFolders() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("places-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        var db: OpaquePointer?
        #expect(sqlite3_open(file.path, &db) == SQLITE_OK)
        sqlite3_exec(db, """
        CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT);
        CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, guid TEXT);
        INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 0, 0, '', 'root________');
        INSERT INTO moz_bookmarks VALUES (3, 2, NULL, 1, 0, 'toolbar', 'toolbar_____');
        INSERT INTO moz_bookmarks VALUES (10, 2, NULL, 3, 0, 'Work', 'aaaaaaaaaaaa');
        INSERT INTO moz_bookmarks VALUES (11, 2, NULL, 10, 0, 'Docs', 'bbbbbbbbbbbb');
        INSERT INTO moz_places VALUES (1, 'https://a.test/'), (2, 'https://b.test/'), (3, 'https://c.test/');
        INSERT INTO moz_bookmarks VALUES (20, 1, 1, 3, 1, 'Top', 'cccccccccccc');
        INSERT INTO moz_bookmarks VALUES (21, 1, 2, 10, 1, 'In Work', 'dddddddddddd');
        INSERT INTO moz_bookmarks VALUES (22, 1, 3, 11, 0, 'In Docs', 'eeeeeeeeeeee');
        """, nil, nil, nil)
        sqlite3_close(db)
        let found = Dictionary(uniqueKeysWithValues: FirefoxImporter.bookmarks(at: file).map { ($0.title, $0.folders) })
        #expect(found["Top"] == [])
        #expect(found["In Work"] == ["Work"])
        #expect(found["In Docs"] == ["Work", "Docs"])
    }

    /// What Passwords › Export writes comes back whole, one-time codes included.
    @Test func readsZigzagsOwnExport() throws {
        let (format, logins) = try logins("name,url,username,password,note,otpauth\nGitHub,https://github.com,octo,p,,otpauth://totp/x\n")
        #expect(format == .chrome)
        #expect(logins[0].otpAuth == "otpauth://totp/x")
    }

    @Test func readsFirefoxBitwardenAndLastPass() throws {
        #expect(try logins("\"url\",\"username\",\"password\",\"httpRealm\",\"formActionOrigin\",\"guid\",\"timeCreated\",\"timeLastUsed\",\"timePasswordChanged\"\n\"https://a.test\",\"u\",\"p\",,\"https://a.test\",\"{1}\",\"1\",\"1\",\"1\"").0 == .firefox)
        #expect(try logins("folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n,,login,A,,,0,https://a.test,u,p,").0 == .bitwarden)
        #expect(try logins("url,username,password,totp,extra,name,grouping,fav\nhttps://a.test,u,p,,,A,,0").0 == .lastPass)
    }

    /// A website typed as "twitter.com" is one, over http where the address bar opens it so; what isn't a website is still
    /// left out and counted.
    @Test(arguments: [
        ("twitter.com", "https://twitter.com"), ("Example.com/login", "https://example.com"), ("nas.local:5000/login", "http://nas.local:5000"),
        ("localhost:3000", "http://localhost:3000"), ("192.168.1.1", "http://192.168.1.1"),
        ("http://old.test/a", "http://old.test"), ("HTTPS://Caps.test", "https://caps.test"),
        ("me@mail.com", nil), ("*.wild.com", nil), ("n/a", nil), ("version 3.5", nil), ("androidapp://com.app", nil), ("com.facebook.katana", nil),
    ] as [(String, String?)])
    func aWebsiteWithoutItsSchemeComesOver(cell: String, origin: String?) throws {
        // KeePassXC's columns.
        let file = "\"Group\",\"Title\",\"Username\",\"Password\",\"URL\",\"Notes\"\n\"Root\",\"A\",\"u\",\"p\",\"\(cell)\",\"\"\n"
        guard case .success(let (_, batch)) = CSVImporter.parse(file) else { Issue.record("didn't parse"); return }
        #expect(batch.logins.map { Origin($0.url)?.description } == (origin.map { [$0] } ?? []))
        #expect(batch.problems.count == (origin == nil ? 1 : 0))
    }

    /// Bitwarden's one cell for all of a login's addresses gives a login for each; a comma in a path parts nothing.
    @Test(arguments: [
        ("https://a.test,https://b.test", ["https://a.test", "https://b.test"]),
        ("https://a.test/login,example.com", ["https://a.test", "https://example.com"]),
        ("example.com, 192.168.1.1", ["https://example.com", "http://192.168.1.1"]),
        ("https://a.test/login,https://www.a.test,http://a.test", ["https://a.test", "http://a.test"]),
        ("androidapp://com.app,https://a.test/", ["https://a.test"]),
        ("https://maps.test/@31.2,121.5,17z?hl=en", ["https://maps.test"]),
        ("https://maps.test/@31.2,121.5,14.75z", ["https://maps.test"]),
        ("https://maps.test/@40.7,-74.0,17.5z/data=!3m1", ["https://maps.test"]),
        ("https://a.test/docs/1,index.html", ["https://a.test"]),
        ("https://a.test/go?to=1,2&next=http://c.test/", ["https://a.test"]),
        ("https://a.test,", ["https://a.test"]),
    ])
    func eachOfABitwardenLoginsWebsitesComesOver(cell: String, origins: [String]) throws {
        let (format, logins) = try logins("folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n,,login,A,,,0,\"\(cell)\",u,p,otpauth://totp/x")
        #expect(format == .bitwarden)
        #expect(logins.map { Origin($0.url)?.description } == origins)
        #expect(logins.allSatisfy { $0.username == "u" && $0.password.matches(SecretString("p")) && $0.otpAuth == "otpauth://totp/x" })
    }

    @Test func leavesOutRowsWithoutAWebsiteOrPassword() {
        guard case .success(let (_, batch)) = CSVImporter.parse("name,url,username,password\nA,https://a.test,u,p\nB,,u,p\nC,https://c.test,u,\n") else {
            Issue.record("didn't parse"); return
        }
        #expect(batch.logins.count == 1)
        #expect(batch.problems.count == 1)
    }

    /// Zigzag's export prefixes formula-like text with ' (PasswordExport.field); importing removes it.
    @Test func zigzagsOwnExportComesBackAsItWas() throws {
        let row = ["Site", "https://a.test", "=sam", "-pw", "@note", "'quoted"].map { PasswordExport.field($0, neutralized: $0 != "-pw") }
        let (format, own) = try logins("name,url,username,password,note,otpauth\n" + row.joined(separator: ",") + "\n")
        #expect(format == .chrome)
        #expect(own[0].username == "=sam")
        #expect(own[0].password.matches(SecretString("-pw")))
        #expect(own[0].notes == "@note")
        #expect(own[0].otpAuth == "'quoted")
        // Other apps' files are taken as written.
        let (_, other) = try logins("name,url,username,password,note\nSite,https://a.test,'=sam,p,\n")
        #expect(other[0].username == "'=sam")
    }

    @Test func refusesAnUnknownFile() {
        if case .success = CSVImporter.parse("a,b,c\n1,2,3") { Issue.record("should not parse") }
    }
}

/// Against profiles built outside Zigzag by scripts/make_firefox_fixture.py from NSS's formats.
struct FirefoxDecryptionTests {
    var profile: URL {
        get throws {
            let key4 = try #require(Bundle(for: FixtureMarker.self).url(forResource: "key4", withExtension: "db"))
            return key4.deletingLastPathComponent()
        }
    }

    private static let fixtures: URL = {
        let repo = ProcessInfo.processInfo.environment["ZZ_REPO"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return repo.appendingPathComponent("ZigzagTests/Fixtures", isDirectory: true)
    }()

    /// Firefox's folder with copies of these profiles in it, each one's logins.json passed through `change`.
    private func makeRoot(_ names: [String], change: (String, inout [[String: Any]]) -> Void = { _, _ in }) throws -> URL {
        let root = try FileManager.default.scratchFolder("FirefoxDecryptionTests")
        var ini = ""
        for (i, name) in names.enumerated() {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent(name), to: folder)
            // Only a folder with one is a profile in use.
            try Data().write(to: folder.appendingPathComponent("places.sqlite"))
            let file = folder.appendingPathComponent("logins.json")
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            var logins = try #require(json["logins"] as? [[String: Any]])
            change(name, &logins)
            json["logins"] = logins
            try JSONSerialization.data(withJSONObject: json).write(to: file)
            ini += "[Profile\(i)]\nName=\(name)\nIsRelative=1\nPath=\(name)\n\n"
        }
        try Data(ini.utf8).write(to: root.appendingPathComponent("profiles.ini"))
        return root
    }

    private func read(_ root: URL, primaryPassword: String = "") throws -> ImportBatch {
        let firefox = try #require(FirefoxImporter.browsers.first { $0.name == "Firefox" })
        return FirefoxImporter.read(firefox, [.passwords], primaryPassword: primaryPassword, in: root)
    }

    /// A field with one encrypted byte changed, this many from its end. In the last block it breaks the padding, before
    /// it only the text.
    private func damaged(_ field: Any?, fromEnd: Int = 1) throws -> String {
        var data = try #require((field as? String).flatMap { Data(base64Encoded: $0) })
        data[data.count - fromEnd] ^= 0xFF
        return data.base64EncodedString()
    }

    @Test func unwrapsTheLoginKeyWithNoPrimaryPassword() throws {
        guard case .success(let keys) = FirefoxImporter.keys(in: try profile, primaryPassword: "") else { Issue.record("no key"); return }
        #expect(keys.map(\.value) == [Data(100..<124)])
    }

    @Test func decryptsALogin() throws {
        guard case .success(let keys) = FirefoxImporter.keys(in: try profile, primaryPassword: "") else { Issue.record("no key"); return }
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: try profile.appendingPathComponent("logins.json"))) as? [String: Any]
        let login = try #require((json?["logins"] as? [[String: Any]])?.first)
        let user = try #require(FirefoxImporter.decryptField(login["encryptedUsername"] as! String, keys: keys))
        let password = try #require(FirefoxImporter.decryptField(login["encryptedPassword"] as! String, keys: keys))
        #expect(user.matches(SecretString("octocat")))
        #expect(password.matches(SecretString("zigzag-firefox-test")))
    }

    /// One primary password is typed for every profile; a profile without one still opens, whatever was typed.
    @Test func aProfileWithoutAPrimaryPasswordOpensWhateverWasTyped() throws {
        guard case .success(let keys) = FirefoxImporter.keys(in: try profile, primaryPassword: "another profile's") else {
            Issue.record("a profile with no primary password must open"); return
        }
        #expect(keys.map(\.value) == [Data(100..<124)])
    }

    /// Updated to Firefox 144: its AES key was added after the 3DES one, under the same id, with a certificate's key
    /// of the same length between them. A login deleted with Sync on has nothing to bring over.
    @Test func bothKeysOfAnUpdatedProfileOpenTheirLogins() throws {
        let root = try makeRoot(["firefox-two-keys"])
        defer { try? FileManager.default.removeItem(at: root) }
        let batch = try read(root)
        #expect(batch.logins.map(\.url.absoluteString) == ["https://older.example", "https://newer.example"])
        #expect(batch.logins.map(\.username) == ["octocat", "hubot"])
        #expect(batch.logins.first?.password.matches(SecretString("zigzag-3des-test")) == true)
        #expect(batch.logins.last?.password.matches(SecretString("zigzag-aes-test")) == true)
        #expect(batch.problems.isEmpty)
    }

    /// NSS tries its other keys when the one a login names isn't there.
    @Test func aLoginNamingNoKeyOfTheProfileStillOpens() throws {
        guard case .success(let keys) = FirefoxImporter.keys(in: Self.fixtures.appendingPathComponent("firefox-two-keys"), primaryPassword: "") else {
            Issue.record("no key"); return
        }
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.fixtures.appendingPathComponent("firefox-two-keys/logins.json"))) as? [String: Any]
        let field = try #require((json?["logins"] as? [[String: Any]])?[1]["encryptedPassword"] as? String)
        let renamed = keys.map { FirefoxImporter.Key(id: Data([1]) + $0.id, value: $0.value) }
        #expect(FirefoxImporter.decryptField(field, keys: renamed)?.matches(SecretString("zigzag-aes-test")) == true)
    }

    @Test func passwordsThatWontOpenAreCountedAcrossProfiles() throws {
        let root = try makeRoot(["firefox-profile", "firefox-two-keys"]) { name, logins in
            logins[0]["encryptedPassword"] = try? damaged(logins[0]["encryptedPassword"], fromEnd: name == "firefox-profile" ? 1 : 24)
        }
        defer { try? FileManager.default.removeItem(at: root) }
        let batch = try read(root)
        #expect(batch.logins.map(\.username) == ["hubot"])
        #expect(batch.problems.map(\.fix) == [.exportFromApplePasswords])
        #expect(batch.problems.first?.message.contains("2") == true)
    }

    @Test func noPasswordOpeningIsSaidOnce() throws {
        let root = try makeRoot(["firefox-profile", "firefox-two-keys"]) { _, logins in
            for i in logins.indices where logins[i]["encryptedPassword"] != nil {
                logins[i]["encryptedPassword"] = try? damaged(logins[i]["encryptedPassword"])
            }
        }
        defer { try? FileManager.default.removeItem(at: root) }
        let batch = try read(root)
        #expect(batch.logins.isEmpty)
        #expect(batch.problems.map(\.fix) == [.exportFromApplePasswords])
    }

    /// Set in a newer Firefox: a 48-byte salt, hashed with SHA-384.
    @Test func aPrimaryPasswordSetInANewerFirefoxOpensItsLogins() throws {
        let root = try makeRoot(["firefox-primary-password"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try read(root).problems.map(\.fix) == [.primaryPassword])
        #expect(try read(root, primaryPassword: "not it").problems.map(\.fix) == [.primaryPassword])
        let batch = try read(root, primaryPassword: "zigzag-primary")
        #expect(batch.logins.map(\.username) == ["octocat"])
        #expect(batch.logins.first?.password.matches(SecretString("zigzag-primary-test")) == true)
        #expect(batch.problems.isEmpty)
    }

    /// Made before Firefox 72, which sealed its key and check value with SHA-1 and 3DES, then updated to 144. It has no
    /// primary password, so none is asked for.
    @Test func aProfileFromBeforeFirefox72OpensItsLogins() throws {
        let root = try makeRoot(["firefox-older"])
        defer { try? FileManager.default.removeItem(at: root) }
        let batch = try read(root)
        #expect(batch.problems.isEmpty)
        #expect(batch.logins.map(\.username) == ["octocat", "hubot"])
        #expect(batch.logins.first?.password.matches(SecretString("zigzag-3des-test")) == true)
        #expect(batch.logins.last?.password.matches(SecretString("zigzag-aes-test")) == true)
    }

    /// The check value of a primary password set before Firefox 72, written as the fixtures are.
    @Test func aPrimaryPasswordSetBeforeFirefox72IsAccepted() throws {
        let check = try #require(Data(base64Encoded: "MDwwKAYLKoZIhvcNAQwFAQMwGQQUAAECAwQFBgcICQoLDA0ODxAREhMCAQEEECAewHFiJYUI7B+mtO/taas="))
        #expect(FirefoxImporter.decryptPBE(check, globalSalt: Data(0..<20), password: "zigzag-primary") == Data("password-check".utf8))
        #expect(FirefoxImporter.decryptPBE(check, globalSalt: Data(0..<20), password: "not it") != Data("password-check".utf8))
    }

    /// Firefox saves a password with a tab in it, so one isn't taken for damaged.
    @Test func aPasswordWithATabStillOpens() {
        let field = "MDoEEPgAAAAAAAAAAAAAAAAAAAEwFAYIKoZIhvcNAwcECAABAgMEBQYHBBA6w/ZB8pAKmN9B7UvJ1QNq"
        let key = FirefoxImporter.Key(id: Data([1]), value: Data(100..<124))
        #expect(FirefoxImporter.decryptField(field, keys: [key])?.matches(SecretString("zigzag\ttab-test")) == true)
    }

    /// CCCrypt isn't told the IV's length and would read past the end of a short one. This one is too long and starts with
    /// the right bytes, so only the length check refuses it.
    @Test func aFieldWhoseIVHasTheWrongLengthIsRefused() throws {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.fixtures.appendingPathComponent("firefox-profile/logins.json"))) as? [String: Any]
        let base64 = try #require((json?["logins"] as? [[String: Any]])?.first?["encryptedPassword"] as? String)
        let key = FirefoxImporter.Key(id: Data([1]), value: Data(100..<124))
        #expect(FirefoxImporter.decryptField(base64, keys: [key])?.matches(SecretString("zigzag-firefox-test")) == true)
        // The lengths of the whole field, its cipher and its IV, then the IV itself: 8 bytes at 34.
        var field = try #require(Data(base64Encoded: base64))
        for length in [1, 21, 33] { field[length] += 8 }
        field.insert(contentsOf: Data(count: 8), at: 42)
        #expect(NSSDER.parse(field)?.children[1].children[1].bytes?.count == 16)
        #expect(FirefoxImporter.decryptField(field.base64EncodedString(), keys: [key]) == nil)
    }
}

private final class FixtureMarker {}

struct SafariExportTests {
    /// Zips a folder as Safari's export is: a plain zip holding its files.
    private static func zip(_ folder: URL, to file: URL) throws {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", folder.path, file.path]
        try ditto.run()
        ditto.waitUntilExit()
        #expect(ditto.terminationStatus == 0)
    }

    @Test func decodesEntitiesInBookmarks() {
        #expect(BookmarksHTML.decodeEntities("Tom &amp; Jerry&#39;s &#x263A; &lt;b&gt;") == "Tom & Jerry's ☺ <b>")
        #expect(BookmarksHTML.decodeEntities("a?x=1&amp;y=2") == "a?x=1&y=2")
        #expect(BookmarksHTML.decodeEntities("R&D & more &bogus;") == "R&D & more &bogus;")
    }

    @Test func readsASafariExportZip() throws {
        let work = try FileManager.default.scratchFolder("SafariExportTests")
        defer { try? FileManager.default.removeItem(at: work) }
        let source = work.appendingPathComponent("export")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("name,url,username,password\nExample,https://example.com/,alice,secret\n".utf8)
            .write(to: source.appendingPathComponent("Passwords.csv"))
        try Data(#"<DL><p><DT><A HREF="https://bookmark.example/">Bookmark</A></DL><p>"#.utf8)
            .write(to: source.appendingPathComponent("Bookmarks.html"))
        try Data(#"[{"url":"https://history.example/","title":"History","visit_count":2,"time_usec":1700000000000000}]"#.utf8)
            .write(to: source.appendingPathComponent("History.json"))
        let zip = work.appendingPathComponent("Safari Export.zip")
        try Self.zip(source, to: zip)

        let batch = SafariImporter.readExport(zip)
        #expect(batch.problems.isEmpty)
        #expect(batch.logins.count == 1)
        #expect(batch.logins.first?.username == "alice")
        #expect(batch.bookmarks.map(\.url.absoluteString) == ["https://bookmark.example/"])
        #expect(batch.history.map { $0.0.absoluteString } == ["https://history.example/"])
    }

    /// A link in the zip isn't followed to a file outside it, nor unpacked at all.
    @Test func refusesALinkedExportEntry() throws {
        let work = try FileManager.default.scratchFolder("SafariExportTests")
        defer { try? FileManager.default.removeItem(at: work) }
        let secret = work.appendingPathComponent("secret.csv")
        try Data("name,url,username,password\nSecret,https://secret.example/,mallory,outside\n".utf8).write(to: secret)
        let source = work.appendingPathComponent("export")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: source.appendingPathComponent("Passwords.csv").path, withDestinationPath: secret.path)
        let zip = work.appendingPathComponent("linked.zip")
        try Self.zip(source, to: zip)

        let batch = SafariImporter.readExport(zip)
        #expect(batch.logins.isEmpty)
        #expect(batch.bookmarks.isEmpty)
        #expect(batch.history.isEmpty)
        #expect(batch.problems.count == 1)
    }

    /// A zip claiming more entries or bytes than the export allows is refused before anything is unpacked.
    @Test func refusesAnExportOverItsQuotas() throws {
        let work = try FileManager.default.scratchFolder("SafariExportTests")
        defer { try? FileManager.default.removeItem(at: work) }

        let oversized = SafariExportZip(items: [
            .init(name: "History.json", data: Data([0x03, 0x00]), method: 8,
                  claimedSize: UInt32(SafariImporter.exportLimits.maxEntrySize + 1)),
        ])
        let oversizeZip = work.appendingPathComponent("oversized.zip")
        try oversized.data.write(to: oversizeZip)
        #expect(SafariImporter.readExport(oversizeZip).problems.count == 1)

        // Each under the per-file cap, three together over the total cap.
        let chunk = Data(repeating: 0, count: 102_000)
        let block = UInt32(100 << 20)
        let total = SafariExportZip(items: (0..<3).map { .init(name: "part\($0).json", data: chunk, method: 8, claimedSize: block) })
        let totalZip = work.appendingPathComponent("total.zip")
        try total.data.write(to: totalZip)
        #expect(SafariImporter.readExport(totalZip).problems.count == 1)

        let many = SafariExportZip(items: (0...SafariImporter.exportLimits.maxEntries).map { .init(name: "file\($0).txt") })
        let manyZip = work.appendingPathComponent("many.zip")
        try many.data.write(to: manyZip)
        #expect(SafariImporter.readExport(manyZip).problems.count == 1)
    }

    /// Extraction gives up once its deadline has passed, before writing anything.
    @Test func anExportPastItsTimeoutIsRefused() throws {
        let work = try FileManager.default.scratchFolder("SafariExportTests")
        defer { try? FileManager.default.removeItem(at: work) }
        let folder = work.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let archive = SafariExportZip(items: [.init(name: "History.json", data: Data("[]".utf8))])
        #expect(throws: PackageZip.Failure.timedOut) {
            try SafariImporter.unpackExport(archive.data, into: folder,
                                            now: Date(timeIntervalSinceNow: -SafariImporter.exportTimeout - 1))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

/// A zip made byte by byte, as a zip bomb would be: an entry's claimed size is independent of the bytes stored.
private struct SafariExportZip {
    struct Item {
        var name: String
        var data = Data()
        var mode: UInt32 = 0o100644
        var method: UInt16 = 0
        var claimedSize: UInt32? = nil
    }

    var items: [Item]

    var data: Data {
        var out = Data(), index = Data()
        func u16(_ value: UInt16, _ into: inout Data) { withUnsafeBytes(of: value.littleEndian) { into.append(contentsOf: $0) } }
        func u32(_ value: UInt32, _ into: inout Data) { withUnsafeBytes(of: value.littleEndian) { into.append(contentsOf: $0) } }
        for item in items {
            let name = Data(item.name.utf8), crc = PackageZip.crc32([UInt8](item.data)), offset = UInt32(out.count)
            u32(0x0403_4B50, &out); u16(20, &out); u16(0, &out); u16(item.method, &out); u16(0, &out); u16(0, &out)
            u32(crc, &out); u32(UInt32(item.data.count), &out); u32(item.claimedSize ?? UInt32(item.data.count), &out)
            u16(UInt16(name.count), &out); u16(0, &out); out.append(name); out.append(item.data)
            u32(0x0201_4B50, &index); u16(0x0314, &index); u16(20, &index); u16(0, &index); u16(item.method, &index)
            u16(0, &index); u16(0, &index); u32(crc, &index); u32(UInt32(item.data.count), &index); u32(item.claimedSize ?? UInt32(item.data.count), &index)
            u16(UInt16(name.count), &index); u16(0, &index); u16(0, &index); u16(0, &index); u16(0, &index)
            u32(item.mode << 16, &index); u32(offset, &index); index.append(name)
        }
        let start = UInt32(out.count)
        out.append(index)
        u32(0x0605_4B50, &out); u16(0, &out); u16(0, &out); u16(UInt16(items.count), &out); u16(UInt16(items.count), &out)
        u32(UInt32(index.count), &out); u32(start, &out); u16(0, &out)
        return out
    }
}

/// bookmarks.html import (#330): pages with folders, as Firefox and Safari export them.
struct BookmarksHTMLTests {
    static func fixture(_ name: String) throws -> URL {
        try #require(Bundle(for: FixtureMarker.self).url(forResource: name, withExtension: "html"))
    }

    static func summary(_ bookmarks: [ImportBatch.Bookmark]) -> [String] {
        bookmarks.map { ($0.folders + [$0.title]).joined(separator: " / ") }
    }

    /// Firefox/LibreWolf: roots flattened, nesting and entities kept, feeds and non-web links skipped.
    @Test func readsAFirefoxExport() throws {
        let batch = BookmarksHTML.read(try Self.fixture("firefox-bookmarks"))
        #expect(batch.problems.isEmpty)
        #expect(Self.summary(batch.bookmarks) == ["Get Help", "LibreWolf / LibreWolf", "GitHub", "Work / Docs & Notes / Tom & Jerry's — docs",
                                                  "Work / Plan", "", "中文页面"])
        #expect(batch.bookmarks[3].url.absoluteString == "https://example.com/a?x=1&y=2")
        #expect(batch.bookmarks[6].url.host() == "example.com")
    }

    /// Safari: no outer list, roots flattened, Reading List skipped.
    @Test func readsASafariExport() throws {
        let batch = BookmarksHTML.read(try Self.fixture("safari-bookmarks"))
        #expect(Self.summary(batch.bookmarks) == ["Apple", "Reading / Example Net", "In the menu", "Travel / Maps",
                                                  "Travel / \(String(localized: "Folder", comment: "Name of an imported folder that had none.")) / Trains"])
    }

    /// The file in Safari's exported data, whose folders aren't marked FOLDED: its Favorites are still the bar.
    @Test func readsTheBookmarksInSafarisExportedData() {
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <HTML>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DT><H3>Favorites</H3>
        <DL><p>
        <DT><A HREF="https://a.example/">A</A>
        </DL><p>
        <DT><H3>Travel</H3>
        <DL><p>
        <DT><A HREF="https://b.example/">B</A>
        </DL><p>
        <DT><H3 id="com.apple.ReadingList">Reading List</H3>
        <DL><p>
        <DT><A HREF="https://later.example/">Later</A>
        </DL><p>
        </HTML>
        """
        let read = BookmarksHTML.bookmarks(in: html)
        #expect(Self.summary(read) == ["A", "Travel / B"])
        #expect(read.map(\.onBar) == [true, false])
    }

    /// Chrome/Edge style, with lowercase tags and missing closing tags.
    @Test func readsAChromeExport() {
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <TITLE>Bookmarks</TITLE><H1>Bookmarks</H1>
        <DL><p>
            <DT><H3 ADD_DATE="1" LAST_MODIFIED="2" PERSONAL_TOOLBAR_FOLDER="true">Bookmarks bar</H3>
            <DL><p>
                <dt><a href='https://a.example/' add_date=1>A
                <DT><H3>Empty</H3>
                <DT><H3>Full</H3>
                <DL><p><DT><A HREF="https://b.example/">B</A></DL><p>
            </DL><p>
            <DT><A HREF="https://c.example/">C</A>
        </DL><p>
        """
        #expect(Self.summary(BookmarksHTML.bookmarks(in: html)) == ["A", "Full / B", "C"])
    }

    @Test func aFileWithoutBookmarksIsAProblem() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString).html")
        try Data("<html><body><p>Hello</p></body></html>".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let batch = BookmarksHTML.read(file)
        #expect(batch.bookmarks.isEmpty)
        #expect(batch.problems.count == 1)
    }
}

/// Importing the same profile again: what its space already has stays once, and a space deleted since comes back.
struct ImportAgainTests {
    /// "From Chrome (A)", in whichever language the Mac reads.
    static var name: String { ImportCoordinator.placement(for: nil, source: "Chrome (A)", in: [], on: Profile.defaultID, profileOf: { _ in Profile.defaultID }).name }
    static let bookmarks = [ImportBatch.Bookmark(url: URL(string: "https://example.com/")!, title: "Example"),
                            ImportBatch.Bookmark(url: URL(string: "https://example.org/")!, title: "Example Org", folders: ["Work"])]
    static let personal = SpaceInfo(name: "Personal", color: .sky)

    /// The space as an import of `bookmarks` leaves it.
    static func imported(_ new: [ImportBatch.Bookmark]) -> SpaceInfo {
        var space = SpaceInfo(name: name, color: .mint)
        space.bookmarks = new.map { Bookmark(url: $0.url, title: $0.title) }
        return space
    }

    /// What a space a browser profile was placed in gains: only the pages it doesn't have yet, once each.
    static func merged(_ bookmarks: [ImportBatch.Bookmark], into space: SpaceInfo?) -> [ImportBatch.Bookmark] {
        var known = Set((space?.bookmarks ?? []).map { TabManager.normalize($0.url) })
        return bookmarks.filter { known.insert(TabManager.normalize($0.url)).inserted }
    }

    /// Where "Chrome (A)"'s bookmarks go among `spaces`, all on the first profile.
    static func place(_ spaces: [SpaceInfo]) -> SpaceInfo? {
        let place = ImportCoordinator.placement(for: nil, source: "Chrome (A)", in: spaces, on: Profile.defaultID, profileOf: { _ in Profile.defaultID })
        #expect(place.name.contains("Chrome (A)"))
        return place.space
    }

    @Test func aDeletedSpaceComesBackWithItsPages() {
        #expect(Self.place([Self.personal]) == nil)
        let first = Self.merged(Self.bookmarks, into: nil)
        #expect(first.count == 2)
        // Deleted: only Personal is left, so all of it is new again, its folder too.
        let space = Self.imported(first)
        let left = [Self.personal, space].filter { $0.id != space.id }
        #expect(Self.place(left) == nil)
        let again = Self.merged(Self.bookmarks, into: Self.place(left))
        #expect(again.map(\.title) == ["Example", "Example Org"])
        #expect(again.last?.folders == ["Work"])
    }

    @Test func importingTwiceAddsNothingTwice() {
        let space = Self.imported(Self.merged(Self.bookmarks, into: nil))
        let same = ImportBatch.Bookmark(url: URL(string: "http://www.example.com")!, title: "Same page")
        let found = Self.place([Self.personal, space])
        #expect(found?.id == space.id)
        #expect(Self.merged(Self.bookmarks + [same], into: found).isEmpty)
    }

    /// History brought over again says nothing new came, not every page once more.
    @Test func historyAgainCountsOnlyNewPages() {
        let store = HistoryStore(path: ":memory:")
        let visits = [(URL(string: "https://example.com/")!, "Example", 2, Date()), (URL(string: "https://example.org/")!, "Org", 1, Date())]
        #expect(store.importVisits(visits).imported == 2)
        #expect(store.importVisits(visits).imported == 0)
        #expect(store.importVisits(visits + [(URL(string: "https://example.net/")!, "Net", 1, Date())]).imported == 1)
    }

    /// Each browser's history is read to its end, so what's left out over the cap can be counted and said.
    @Test func aLongHistoryIsReadToItsEnd() throws {
        let root = try FileManager.default.scratchFolder("ImportAgainTests")
        defer { try? FileManager.default.removeItem(at: root) }
        let pages = 50_003
        func write(_ table: String, _ columns: [String], to path: String) throws -> URL {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var db: OpaquePointer?
            #expect(sqlite3_open(file.path, &db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            #expect(sqlite3_exec(db, """
            CREATE TABLE \(table) AS WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < \(pages))
            SELECT 'https://long.test/' || i AS \(columns[0]), 'Page' AS \(columns[1]), 1 AS \(columns[2]),
                   13300000000000000 + i AS \(columns[3]), 0 AS hidden FROM n
            """, nil, nil, nil) == SQLITE_OK)
            return file
        }
        let chromium = ["url", "title", "visit_count", "last_visit_time"]
        _ = try write("urls", chromium, to: "Chrome/Default/History")
        let chrome = try #require(ChromiumImporter.browsers.first { $0.name == "Chrome" })
        #expect(ChromiumImporter.read(chrome, [.history], in: root.appendingPathComponent("Chrome")).history.count == pages)

        _ = try write("urls", chromium, to: "Arc/User Data/Default/History")
        #expect(try ArcImporter.readHistory(apart: [:], root: root.appendingPathComponent("Arc"))[nil]?.count == pages)

        _ = try write("moz_places", ["url", "title", "visit_count", "last_visit_date"], to: "Firefox/main/places.sqlite")
        try Data("[Profile0]\nPath=main\n".utf8).write(to: root.appendingPathComponent("Firefox/profiles.ini"))
        let firefox = try #require(FirefoxImporter.browsers.first { $0.name == "Firefox" })
        #expect(FirefoxImporter.read(firefox, [.history], in: root.appendingPathComponent("Firefox")).history.count == pages)

        let orion = try write("history_items", ["URL", "TITLE", "VISIT_COUNT", "LAST_VISIT_TIME"], to: "Orion/history")
        #expect(OrionImporter.history(at: orion).count == pages)
    }

    /// History that failed to go in says so, and one over the cap says how many pages were left out.
    @Test func aHistoryImportSaysWhatItCouldAndCouldntAdd() {
        var failed = ImportCoordinator.Summary(source: "Chrome")
        failed.addHistory(HistoryImport(failed: true))
        #expect(failed.history == 0)
        #expect(failed.problems.count == 1 && failed.problems[0].fix == .retry)

        var capped = ImportCoordinator.Summary(source: "Chrome")
        capped.addHistory(HistoryImport(imported: 2, skipped: 5))
        #expect(capped.history == 2)
        #expect(capped.notes.count == 1)
    }

    /// A finished Import window asked for again starts over, so importing again really imports.
    @Test func aFinishedImportWindowStartsOver() {
        #expect(ImportWindowController.startsOver(.done))
        #expect(!ImportWindowController.startsOver(.choose))
        #expect(!ImportWindowController.startsOver(.importing))
        #expect(!ImportWindowController.startsOver(nil))
    }
}

/// Stopping an import: the Stop path asks, keeps or takes back what came over, and a close waits for the answer.
@MainActor
struct ImportStopTests {
    private func summary(_ source: String, passwords: Int = 0, bookmarks: Int = 0) -> ImportCoordinator.Summary {
        var summary = ImportCoordinator.Summary(source: source)
        summary.passwords = passwords
        summary.bookmarks = bookmarks
        return summary
    }

    /// The question names what has come over and what is still at it, so stopping never hides a partial import.
    @Test func theStopQuestionSaysWhatCameAndWhatIsStillComing() {
        let message = ImportView.stopMessage(summaries: [summary("Arc", passwords: 214, bookmarks: 86)],
                                             working: "Chrome", waiting: ["Safari"])
        #expect(message.contains("214 passwords") && message.contains("86 bookmarks"))
        #expect(message.contains("Chrome is still coming over."))
        #expect(message.contains("Safari hasn’t started yet."))
        #expect(ImportView.stopMessage(summaries: [], working: nil, waiting: []).contains("Nothing has come over yet."))
        #expect(ImportView.stopMessage(summaries: [], working: nil, waiting: ["Chrome", "Safari"]).contains("haven’t started yet."))
    }

    /// The Stop button is offered while importing, and closing the window asks rather than closing.
    @Test func stopIsOfferedAndClosingAsksFirst() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = ImportView(presentation: .window, detect: { [] })
        window.contentView = view
        let controller = ImportWindowController(window: window)
        view.debugBeginImporting()
        #expect(view.debugStage == .importing)
        #expect(!view.debugStopButton.isHidden)
        #expect(!controller.windowShouldClose(window))
        #expect(view.subviews.contains { $0 is ConfirmSheet })
        // Cancel goes on importing: the window still may not close.
        (view.subviews.last as? ConfirmSheet)?.debugCancel()
        #expect(view.debugStage == .importing)
        #expect(!controller.windowShouldClose(window))
    }

    /// Keep What Came stops and leaves the summary on screen, rather than throwing it away with the window.
    @Test func keepWhatCameShowsTheSummary() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = ImportView(presentation: .window, detect: { [] })
        window.contentView = view
        view.debugBeginImporting()
        #expect(view.stopBeforeClosing())
        (view.subviews.last as? ConfirmSheet)?.debugConfirm()
        for _ in 0..<20 where view.debugStage != .done { await Task.yield() }
        #expect(view.debugStage == .done)
        #expect(view.debugTitleText.contains("stopped"))
        #expect(view.debugSubtitleText.contains("Nothing came over"))
        #expect(view.debugPrimaryTitle == "Done")
    }

    /// Keep What Came also clears an extensions row that was still preparing or adding.
    @Test func keepWhatCameHidesAnUnfinishedExtensionsRow() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = ImportView(presentation: .window, detect: { [] })
        window.contentView = view
        view.debugBeginImporting()
        view.debugShowExtensionsPreparing()
        #expect(!view.debugExtensionsRowHidden)
        #expect(view.stopBeforeClosing())
        (view.subviews.last as? ConfirmSheet)?.debugConfirm()
        for _ in 0..<20 where view.debugStage != .done { await Task.yield() }
        #expect(view.debugStage == .done)
        #expect(view.debugExtensionsRowHidden)
    }

    /// Undo It with nothing behind it says so, and still leaves a screen that can be read.
    @Test func undoWithNothingToTakeBackSaysSo() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = ImportView(presentation: .window, detect: { [] })
        window.contentView = view
        view.debugBeginImporting()
        #expect(view.stopBeforeClosing())
        (view.subviews.last as? ConfirmSheet)?.debugAlternate()
        for _ in 0..<20 where view.debugStage != .done { await Task.yield() }
        #expect(view.debugStage == .done)
        #expect(view.debugSubtitleText.contains("nothing to remove"))
    }

    /// The import finishes while the question is up: the finished screen waits for the answer, so Undo It still takes
    /// everything back, and Keep What Came or Cancel shows what came.
    @Test func anImportEndingUnderTheQuestionWaitsForItsAnswer() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for answer in [ConfirmSheet.Choice.confirm, .cancel, .alternate] {
            let view = ImportView(presentation: .window, detect: { [] })
            window.contentView = view
            let undo = ImportUndo()
            let mark = undo.mark()
            let space = Library.shared.addSpace(name: "Imported \(UUID().uuidString)")
            undo.record(since: mark)
            view.debugBeginImporting(summaries: [summary("Arc", bookmarks: 86)], undo: undo)
            view.debugAskToStop()
            view.debugImportEnded()
            #expect(view.debugStage == .importing)
            let sheet = try #require(view.subviews.last as? ConfirmSheet)
            switch answer {
            case .confirm: sheet.debugConfirm()
            case .cancel: sheet.debugCancel()
            case .alternate: sheet.debugAlternate()
            }
            for _ in 0..<200 where view.debugStage != .done { try? await Task.sleep(for: .milliseconds(10)) }
            #expect(view.debugStage == .done)
            if answer == .alternate {
                #expect(view.debugTitleText == "Import stopped")
                #expect(view.debugSubtitleText.contains("Removed what came over"))
                #expect(Library.shared.space(space.id) == nil)
            } else {
                #expect(view.debugTitleText == "You’re all set")
            }
        }
    }

    /// Bookmarks take back only the pages and folders they added, where they are still as the import left them.
    @Test func bookmarksUndoRemovesAddedPagesAndFolders() async throws {
        await BookmarkStoreTests.loaded()
        let store = BookmarkStore.shared
        let before = store.snapshot
        defer { store.restore(before) }
        let profile = UUID()
        let pages = [
            BookmarkExchange.Incoming(url: URL(string: "https://one.test/")!, title: "One", folders: ["Imported Folder"]),
            BookmarkExchange.Incoming(url: URL(string: "https://two.test/")!, title: "Two", folders: ["Imported Folder"]),
        ]
        let added = await BookmarkExchange.importPages(pages, into: profile, in: nil)
        #expect(added.pages.count == 2 && added.folders.count == 1)
        let folderID = try #require(added.folders.first)
        let undo = ImportUndo()
        undo.recordBookmarks(profile: profile, added: added)
        let report = await undo.undo()
        let left = store.tree(profile)
        #expect(left.allPages.isEmpty)
        #expect(left[folderID] == nil)
        #expect(report.takenBack.contains { $0.contains("2 bookmarks") })
        #expect(report.stayed.isEmpty)
    }

    /// Undo It takes back what another profile brought; that profile keeps its own.
    @Test func anotherProfilesBookmarksComeBackOut() async throws {
        await BookmarkStoreTests.loaded()
        let (work, home, done) = BookmarkImportTests.twoProfiles()
        defer { done() }
        let store = BookmarkStore.shared
        let homeBefore = store.tree(home.id), workBefore = store.tree(work.id)
        let undo = ImportUndo()
        let summary = await ImportCoordinator.run(try BookmarkImportTests.source(work), [.bookmarks], into: Profiles.shared.profile(home.id), undo: undo)
        #expect(summary.bookmarks == 2)
        let report = await undo.undo()
        #expect(report.takenBack.contains { $0.contains("2 bookmarks") })
        #expect(store.tree(home.id).allPages.map(\.title) == homeBefore.allPages.map(\.title))
        #expect(store.tree(home.id).folders.count == homeBefore.folders.count)
        #expect(store.tree(work.id) == workBefore)
    }

    /// A bookmark edited, moved or deleted later, or a folder with a later bookmark added in it, stays as it is now.
    @Test func bookmarksUndoLeavesChangedMovedLaterAndDeletedAlone() async throws {
        await BookmarkStoreTests.loaded()
        let store = BookmarkStore.shared
        let before = store.snapshot
        defer { store.restore(before) }
        let profile = UUID()
        let pages = [
            BookmarkExchange.Incoming(url: URL(string: "https://keep.test/")!, title: "Keep", folders: ["Imported Folder"]),
            BookmarkExchange.Incoming(url: URL(string: "https://edit.test/")!, title: "Edit", folders: ["Imported Folder"]),
            BookmarkExchange.Incoming(url: URL(string: "https://move.test/")!, title: "Move", folders: ["Imported Folder"]),
            BookmarkExchange.Incoming(url: URL(string: "https://delete.test/")!, title: "Delete", folders: ["Imported Folder"]),
        ]
        let added = await BookmarkExchange.importPages(pages, into: profile, in: nil)
        #expect(added.pages.count == 4 && added.folders.count == 1)
        let folderID = try #require(added.folders.first)
        let undo = ImportUndo()
        undo.recordBookmarks(profile: profile, added: added)
        var tree = store.tree(profile)
        let edit = try #require(tree.allPages.first { $0.title == "Edit" })
        let move = try #require(tree.allPages.first { $0.title == "Move" })
        let delete = try #require(tree.allPages.first { $0.title == "Delete" })
        tree.rename(edit.id, to: "Edited Later")
        tree.move([move.id], to: tree.other, at: 0)
        tree.remove([delete.id])
        let later = BookmarkItem.page(URL(string: "https://later.test/")!, title: "Added Later")
        tree.add(later, to: folderID)
        store.set(tree, for: profile)
        let report = await undo.undo()
        let left = store.tree(profile)
        #expect(!left.allPages.contains { $0.title == "Keep" })
        #expect(left.allPages.contains { $0.title == "Edited Later" })
        #expect(left.allPages.contains { $0.title == "Move" } && left.parent(of: move.id) == left.other)
        #expect(!left.allPages.contains { $0.title == "Delete" })
        #expect(left.allPages.contains { $0.title == "Added Later" } && left.parent(of: later.id) == folderID)
        #expect(left[folderID] != nil)
        #expect(report.takenBack.contains { $0.contains("1 bookmark") })
        #expect(report.stayed.contains { $0.contains("bookmarks") })
    }

    /// History takes back exactly what the import added, and puts back a visit it changed.
    @Test func historyUndoTakesBackOnlyTheImportsRows() async {
        let store = HistoryStore(path: ":memory:")
        let old = URL(string: "https://old.test/")!, fresh = URL(string: "https://new.test/")!
        #expect(store.importVisits([(old, "Old", 3, Date(timeIntervalSince1970: 1_000))]).imported == 1)
        let (result, changes) = await store.importVisits([
            (old, "Imported Old", 5, Date(timeIntervalSince1970: 2_000)),
            (fresh, "New", 1, Date(timeIntervalSince1970: 2_000)),
        ], recording: true)
        #expect(result.imported == 1)
        #expect(changes.count == 2)
        let back = await store.undoImport(changes)
        #expect(back.restored == 2)
        #expect(back.skipped == 0)
        let left = Dictionary(uniqueKeysWithValues: store.recent(limit: 10).map { ($0.url, $0) })
        #expect(left[old]?.title == "Old" && left[old]?.visitCount == 3)
        #expect(left[fresh] == nil)
    }

    /// Arc's history, read per target profile, is recorded so Undo It takes its rows back too.
    @Test func arcHistoryIsRecordedForUndo() async {
        let profile = Profiles.shared.default
        let url = URL(string: "https://arc-history-\(UUID().uuidString).test/")!
        let undo = ImportUndo()
        // Visited just now, so what other tests visited doesn't push it out of the newest ten.
        var summary = ImportCoordinator.Summary(source: "Arc")
        await ImportCoordinator.applyArcHistory([nil: [(url, "Arc History", 1, Date())]],
                                                into: profile, undo: undo, summary: &summary)
        #expect(summary.history == 1)
        #expect(profile.history.recent(limit: 10).contains { $0.url == url })
        let report = await undo.undo()
        #expect(report.takenBack.contains { $0.contains("history") })
        #expect(!profile.history.recent(limit: 10).contains { $0.url == url })
    }

    /// What's waiting on the main thread runs before a browser's history is all in: the window answers meanwhile.
    @Test func theWindowAnswersWhileHistoryIsWritten() async {
        let site = "while-writing-\(UUID().uuidString.lowercased()).test"
        let visits = (0..<2_000).map { (URL(string: "https://\(site)/\($0)")!, "Page \($0)", 1, Date()) }
        let undo = ImportUndo()
        var summary = ImportCoordinator.Summary(source: "Arc")
        let answered = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.main.async { answered.withLock { $0 = true } }
        await ImportCoordinator.applyArcHistory([nil: visits], into: Profiles.shared.default, undo: undo, summary: &summary)
        #expect(answered.withLock { $0 })
        #expect(summary.history == 2_000)
        _ = await undo.undo()
    }

    /// Undo It on a long history doesn't hold up the window either.
    @Test func theWindowAnswersWhileHistoryIsTakenBack() async {
        let site = "taken-back-\(UUID().uuidString.lowercased()).test"
        let visits = (0..<2_000).map { (URL(string: "https://\(site)/\($0)")!, "Page \($0)", 1, Date()) }
        let undo = ImportUndo()
        var summary = ImportCoordinator.Summary(source: "Arc")
        await ImportCoordinator.applyArcHistory([nil: visits], into: Profiles.shared.default, undo: undo, summary: &summary)
        #expect(summary.history == 2_000)
        let answered = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.main.async { answered.withLock { $0 = true } }
        let report = await undo.undo()
        #expect(answered.withLock { $0 })
        #expect(report.takenBack.count == 1 && report.stayed.isEmpty)
        #expect(!Profiles.shared.default.history.recent(limit: 100).contains { $0.url.host() == site })
    }

    /// Spaces and pins are back as they were before history is, so quitting during a long one leaves none behind.
    @Test func spacesAreTakenBackBeforeHistory() async {
        let before = Library.shared.snapshot
        let history = Profiles.shared.default.history, told = history.onRemove
        defer {
            history.onRemove = told
            Library.shared.restore(before)
        }
        let undo = ImportUndo()
        let mark = undo.mark()
        let space = Library.shared.addSpace(name: "Imported \(UUID().uuidString)")
        undo.record(since: mark)
        var summary = ImportCoordinator.Summary(source: "Arc")
        let page = URL(string: "https://before-history-\(UUID().uuidString.lowercased()).test/")!
        await ImportCoordinator.applyArcHistory([nil: [(page, "Page", 1, Date())]], into: Profiles.shared.default, undo: undo, summary: &summary)
        var spaceWasGone: Bool?
        history.onRemove = { removed in
            if removed?.contains(page) == true { spaceWasGone = Library.shared.space(space.id) == nil }
            told?(removed)
        }
        let report = await undo.undo()
        #expect(spaceWasGone == true)
        #expect(report.takenBack.count == 2 && report.stayed.isEmpty)
    }

    /// A page visited again since the import is newer than what came over, so it stays.
    @Test func historyUndoLeavesAPageVisitedAgain() async {
        let store = HistoryStore(path: ":memory:")
        let url = URL(string: "https://again.test/")!
        let (_, changes) = await store.importVisits([(url, "Imported", 1, Date(timeIntervalSince1970: 1_000))], recording: true)
        #expect(store.importVisits([(url, "Later", 4, Date(timeIntervalSince1970: 3_000))]).imported == 0)
        let back = await store.undoImport(changes)
        #expect(back.restored == 0 && back.skipped == 1)
        #expect(store.recent(limit: 1).first?.title == "Later")
    }

    /// A password the import added goes; one it changed gets its old password back.
    @Test func passwordsComeBack() async throws {
        let store = PasswordStore(label: "Zigzag Test memory", synchronizable: false)
        let origin = try #require(Origin(URL(string: "https://example.com/")))
        let added = try await store.addImported(origin: origin, username: "new", password: SecretString("one"), notes: "", otpAuth: "",
                                                created: Date(timeIntervalSince1970: 1_000), modified: Date(timeIntervalSince1970: 1_000))
        let old = try await store.addImported(origin: origin, username: "old", password: SecretString("before"), notes: "", otpAuth: "",
                                             created: Date(timeIntervalSince1970: 1_000), modified: Date(timeIntervalSince1970: 1_000))
        var changed = old
        changed.modified = Date(timeIntervalSince1970: 2_000)
        try await store.replaceImported(changed, password: SecretString("after"))
        let undo = ImportUndo(passwords: store)
        undo.record(passwordAdded: added)
        undo.record(passwordUpdated: old, was: SecretString("before"), after: changed, now: SecretString("after"))
        let report = await undo.undo()
        #expect(report.takenBack.contains { $0.contains("2 passwords") })
        let left = try await store.all()
        #expect(left.map(\.username) == ["old"])
        #expect(try await store.password(for: old.id).matches(SecretString("before")))
    }

    /// A space and a favorite the import added go, and the library is as it was before it.
    @Test func theLibraryComesBack() async {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let undo = ImportUndo()
        let mark = undo.mark()
        let space = Library.shared.addSpace(name: "Imported \(UUID().uuidString)")
        let pinned = Library.shared.addBookmark(url: URL(string: "https://example.com/pinned")!, title: "Pinned", to: space.id)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/favorite")!, title: "Favorite", in: Profile.defaultID)
        undo.record(since: mark)
        let report = await undo.undo()
        #expect(Library.shared.space(space.id) == nil)
        #expect(Library.shared.favorites.allSatisfy { $0.id != favorite.id })
        _ = pinned
        #expect(report.takenBack.contains { $0.contains("space") })
        #expect(report.takenBack.contains { $0.contains("bookmark") })
    }

    /// A profile the import made goes too, but not with a bookmark the import didn't bring (#1057).
    @Test func aProfileWithABookmarkOfYoursStays() async throws {
        await BookmarkStoreTests.loaded()
        let library = Library.shared, store = BookmarkStore.shared, before = store.snapshot
        let undo = ImportUndo(), mark = undo.mark()
        let empty = library.addProfile(name: "Imported Home").id, work = library.addProfile(name: "Imported Work").id
        undo.record(since: mark)
        defer {
            store.restore(before)
            for id in [empty, work] {
                library.removeProfile(id)
                library.finishedRemovingProfile(id)
            }
        }
        store.update(work) { tree in tree.add(.page(URL(string: "https://mine.test/")!, title: "Mine"), to: tree.bar) }
        // Removing a store before WebKit has started crashes in WebKit.
        _ = WKWebsiteDataStore.nonPersistent()
        let report = await undo.undo()
        #expect(library.directory.profile(empty) == nil)
        #expect(library.directory.profile(work) != nil)
        #expect(store.tree(work).allPages.map(\.title) == ["Mine"])
        #expect(report.stayed == ["A profile made for the import stays."])
    }

    /// A pinned page, a favorite and two Bookmarks taken back are "4 bookmarks", never "2 bookmarks" twice.
    @Test func pinsAndBookmarksTakenBackAreOneNumber() async {
        await BookmarkStoreTests.loaded()
        let before = Library.shared.snapshot, bookmarksBefore = BookmarkStore.shared.snapshot
        defer {
            Library.shared.restore(before)
            BookmarkStore.shared.restore(bookmarksBefore)
        }
        let undo = ImportUndo(), profile = UUID()
        let mark = undo.mark()
        let space = Library.shared.addSpace(name: "Imported \(UUID().uuidString)")
        Library.shared.addBookmark(url: URL(string: "https://example.com/pinned")!, title: "Pinned", to: space.id)
        Library.shared.addFavorite(url: URL(string: "https://example.com/favorite-\(space.id)")!, title: "Favorite", in: Profile.defaultID)
        undo.record(since: mark)
        let pages = ["one", "two"].map { BookmarkExchange.Incoming(url: URL(string: "https://\($0).test/")!, title: $0, folders: []) }
        undo.recordBookmarks(profile: profile, added: await BookmarkExchange.importPages(pages, into: profile, in: nil))
        let report = await undo.undo()
        #expect(report.takenBack.filter { $0.contains("bookmark") } == ["4 bookmarks"])
        #expect(report.stayed.isEmpty)
    }
}

/// Try Again in the Import window: one browser's import run once more, from the finished screen.
@MainActor
struct ImportRetryTests {
    /// A finished import of a made-up file that isn't there, so trying again reads nothing.
    private func finished(_ summary: (inout ImportCoordinator.Summary) -> Void, data: ImportCoordinator.Choice) -> ImportView {
        let file = ImportCoordinator.fileSource(FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-retry-\(UUID().uuidString).csv"))
        let view = ImportView(presentation: .window, detect: { [file] })
        var came = ImportCoordinator.Summary(source: file.name)
        summary(&came)
        view.debugFinish(file.name, came, data: data)
        return view
    }

    private func button(_ title: String, in view: ImportView) -> PillButton? {
        view.selfAndDescendants(of: PillButton.self).first { $0.title == title && !$0.isHidden }
    }

    private func done(_ view: ImportView) async -> Bool {
        for _ in 0..<500 where view.debugStage != .done { try? await Task.sleep(for: .milliseconds(10)) }
        return view.debugStage == .done
    }

    private static let locked = ImportProblem(message: "It stayed locked.", fix: .retry, retries: ImportCoordinator.Choice.history.rawValue)

    /// The window shows the import again, with Stop where Show Passwords was, not over it.
    @Test func tryAgainLooksLikeImporting() async throws {
        let view = finished({ $0.passwords = 5; $0.problems = [Self.locked] }, data: [.passwords, .history])
        ImportLayoutTests.expectNothingPiled(ImportLayoutTests.laidOut(view))
        #expect(button("Show Passwords", in: view) != nil)
        #expect(try #require(button("Try Again", in: view)).accessibilityPerformPress())
        #expect(view.debugStage == .importing)
        ImportLayoutTests.expectNothingPiled(ImportLayoutTests.laidOut(view))
        #expect(button("Stop", in: view) != nil && button("Show Passwords", in: view) == nil)
        #expect(view.debugTitleText == "Bringing it over…" && view.debugPrimaryTitle == "Importing…")
        let ended = await done(view)
        #expect(ended)
        ImportLayoutTests.expectNothingPiled(ImportLayoutTests.laidOut(view))
    }

    /// The passwords come the second time: the bookmarks of the first still count, once, and only what still stands
    /// in the way is left of the problems.
    @Test func aLaterRunAddsToTheFirst() {
        var first = ImportCoordinator.Summary(source: "Chrome")
        (first.passwords, first.updatedPasswords, first.keptPasswords, first.bookmarks) = (2, 1, 4, 86)
        (first.history, first.spaces, first.tabs, first.signedInSites, first.extensions) = (300, 3, 5, 9, 2)
        first.notes = ["Left out."]
        first.problems = [Self.locked]
        var second = ImportCoordinator.Summary(source: "Chrome")
        (second.passwords, second.keptPasswords, second.signedInSites) = (210, 6, 7)
        second.notes = ["Left out.", "Signed out."]
        second.add(earlier: first)
        #expect(second.passwords == 212 && second.updatedPasswords == 1 && second.keptPasswords == 6)
        #expect(second.bookmarks == 86 && second.history == 300 && second.spaces == 3 && second.tabs == 5)
        #expect(second.signedInSites == 9 && second.extensions == 2)
        #expect(second.notes == ["Left out.", "Signed out."])
        #expect(second.problems.isEmpty)
    }

    /// Trying again and getting nowhere still says what came the first time.
    @Test func tryAgainKeepsWhatCameBefore() async throws {
        let view = finished({ $0.bookmarks = 86; $0.problems = [Self.locked] }, data: [.bookmarks, .history])
        #expect(try #require(button("Try Again", in: view)).accessibilityPerformPress())
        let ended = await done(view)
        #expect(ended)
        #expect(view.debugTitleText == "Not everything came over yet")
        #expect(view.selfAndDescendants(of: NSTextField.self).contains { $0.stringValue.contains("86 bookmarks") })
    }

    /// A browser macOS kept private says "then try again": the button for that is beside the one to System Settings.
    @Test func aPrivateBrowserCanBeTriedAgain() async throws {
        let kept = ImportProblem(message: "macOS keeps it private.", fix: .fullDiskAccess)
        let view = finished({ $0.problems = [kept] }, data: [.bookmarks, .history])
        #expect(button("Open System Settings", in: view) != nil)
        ImportLayoutTests.expectNothingPiled(ImportLayoutTests.laidOut(view))
        #expect(try #require(button("Try Again", in: view)).accessibilityPerformPress())
        #expect(view.debugStage == .importing)
        let ended = await done(view)
        #expect(ended)
        #expect(button("Open System Settings", in: view) == nil)
    }

    /// Kept private, a browser is brought over whole, extensions too, as nothing of it was read. Arc's sidebar or
    /// history alone runs only that part again.
    @Test func whatAPrivateBrowserBringsAgain() {
        let all: ImportCoordinator.Choice = [.passwords, .bookmarks, .history, .tabs, .openTabs, .extensions]
        let kept = ImportProblem(message: "", fix: .fullDiskAccess)
        #expect(ImportCoordinator.Choice.retrying([kept], else: all) == all)
        let denied = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)
        let history = ArcImporter.historyProblem(denied), tabs = DiaImporter.problem(denied)
        #expect(history.fix == .fullDiskAccess && tabs.fix == .fullDiskAccess)
        #expect(ImportCoordinator.Choice.retrying([history], else: all) == .history)
        #expect(ImportCoordinator.Choice.retrying([tabs], else: all) == [.bookmarks, .tabs, .openTabs])
        #expect(ImportCoordinator.Choice.retrying([history, kept], else: all) == all)
        // Any other problem never asks about extensions a second time.
        #expect(ImportCoordinator.Choice.retrying([ImportProblem(message: "", fix: .retry)], else: all) == all.subtracting(.extensions))
    }

    /// A stopped import hides its extensions; tried again, the window lists them, with why one couldn't be added.
    @Test func tryAgainAfterAStopListsTheExtensions() async throws {
        let file = ImportCoordinator.fileSource(FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-retry-\(UUID().uuidString).csv"))
        let view = ImportView(presentation: .window, detect: { [file] })
        var arc = ImportCoordinator.Summary(source: "Arc")
        // Not an ID the Chrome Web Store has, so it fails without a download.
        arc.foundExtensions = [ChromiumExtensions.Found(id: "none", name: "Dark Reader", source: "Arc")]
        view.debugBeginImporting(summaries: [arc])
        var kept = ImportCoordinator.Summary(source: file.name)
        kept.problems = [ImportProblem(message: "macOS keeps it private.", fix: .fullDiskAccess)]
        view.debugFinish(file.name, kept, data: [.bookmarks, .extensions])
        view.debugFinishStopped()
        #expect(view.debugExtensionsRowHidden)
        #expect(try #require(button("Try Again", in: view)).accessibilityPerformPress())
        let ended = await done(view)
        #expect(ended)
        #expect(!view.debugExtensionsRowHidden)
        #expect(view.selfAndDescendants(of: NSTextField.self).contains { $0.stringValue.contains("Dark Reader") })
    }
}

/// The welcome's steps, each opened on its own with nothing read from this Mac's browsers.
@MainActor
struct WelcomeStepTests {
    private static func open(_ step: OnboardingView.Step, sources: [ImportCoordinator.Source] = []) -> (view: OnboardingView, window: NSWindow) {
        let detect = OnboardingView.detectSources
        defer { OnboardingView.detectSources = detect }
        OnboardingView.detectSources = { sources }
        let size = NSSize(width: 1000, height: 660)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = OnboardingView(frame: NSRect(origin: .zero, size: size))
        window.contentView = view
        view.show(step, animated: false)
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    private static func button(_ title: String, in view: OnboardingView) -> PillButton? {
        view.selfAndDescendants(of: PillButton.self).first { $0.title == title && !$0.isHidden }
    }

    private static func says(_ words: String, in view: OnboardingView) -> Bool {
        view.selfAndDescendants(of: NSTextField.self).contains { $0.stringValue.contains(words) && !$0.isHidden }
    }

    /// Whether the step comes to say `words`.
    private static func said(_ words: String, in view: OnboardingView) async -> Bool {
        for _ in 0..<1000 where !says(words, in: view) { try? await Task.sleep(for: .milliseconds(10)) }
        return says(words, in: view)
    }

    /// Continue is back once an import ended.
    private static func ended(_ view: OnboardingView) async -> Bool {
        for _ in 0..<1000 where button("Continue", in: view)?.isEnabled != true { try? await Task.sleep(for: .milliseconds(10)) }
        return button("Continue", in: view)?.isEnabled == true
    }

    private static func missing() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-welcome-\(UUID().uuidString).csv")
    }

    /// Long enough on a step for its buttons to take a press.
    private static func settle() async { try? await Task.sleep(for: .milliseconds(700)) }

    /// Return held on one step's Continue opens the next step and stops there, and so does Esc going back.
    @Test func aHeldReturnGoesOneStep() async throws {
        let (view, window) = Self.open(.sites)
        defer { window.close() }
        func key(_ code: UInt16, _ typed: String, held: Bool) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, characters: typed, charactersIgnoringModifiers: typed,
                                          isARepeat: held, keyCode: code))
        }
        try #require(try key(36, "\r", held: false).window === window)
        await Self.settle()
        #expect(view.debugKey(try key(36, "\r", held: false)))
        #expect(view.step == .ads)
        await Self.settle()
        #expect(view.debugKey(try key(36, "\r", held: true)))
        #expect(view.step == .ads)
        #expect(view.debugKey(try key(53, "\u{1b}", held: false)))
        #expect(view.step == .sites)
        #expect(view.debugKey(try key(53, "\u{1b}", held: true)))
        #expect(view.step == .sites)
    }

    /// The second click of a double-click on Continue, or a click on Skip right after it, answers nothing.
    @Test func aDoubleClickOnContinueGoesOneStep() async throws {
        let (view, window) = Self.open(.bring)
        defer { window.close() }
        await Self.settle()
        for _ in 0..<2 { #expect(try #require(Self.button("Continue", in: view)).accessibilityPerformPress()) }
        #expect(view.step == .sites)
        #expect(try #require(Self.button("Skip", in: view)).accessibilityPerformPress())
        #expect(view.step == .sites)
        await Self.settle()
        #expect(try #require(Self.button("Skip", in: view)).accessibilityPerformPress())
        #expect(view.step == .ads)
    }

    /// Back on Block ads? the answer already given is the one picked, so Continue keeps it.
    @Test func backKeepsTheAdsAnswer() {
        let blocking = ContentBlocker.isEnabled
        defer { ContentBlocker.isEnabled = blocking }
        for answer in [false, true] {
            ContentBlocker.isEnabled = answer
            let (view, window) = Self.open(.ads)
            defer { window.close() }
            view.debugCommit()
            #expect(ContentBlocker.isEnabled == answer)
        }
    }

    /// Back on the sites, one unpicked is no favorite anymore; those without a tile and those still picked stay.
    @Test func anUnpickedSiteIsNoFavorite() throws {
        let library = Library.shared, before = library.snapshot
        defer { library.restore(before) }
        let gmail = URL(string: "https://mail.google.com")!, other = URL(string: "https://example.com/\(UUID().uuidString)")!
        library.removeBookmarks(library.favorites.filter { TabManager.normalize($0.url) == TabManager.normalize(gmail) }.map(\.id))
        let kept = library.addFavorite(url: other, title: "Other", in: Profile.defaultID)
        func tile(_ view: OnboardingView) throws -> InteractiveView {
            try #require(view.selfAndDescendants(of: InteractiveView.self).first { $0.accessibilityLabel() == "Gmail" })
        }
        func isFavorite() -> Bool { library.favorites(in: Profile.defaultID).contains { $0.url == gmail } }

        let (first, firstWindow) = Self.open(.sites)
        defer { firstWindow.close() }
        #expect(try tile(first).accessibilityPerformPress())
        first.debugCommit()
        #expect(isFavorite())

        let (again, againWindow) = Self.open(.sites)
        defer { againWindow.close() }
        again.debugCommit()
        #expect(isFavorite())
        #expect(try tile(again).accessibilityPerformPress())
        again.debugCommit()
        #expect(!isFavorite())
        #expect(library.favorites.contains { $0.id == kept.id })
    }

    /// The line about the Mac's password shows only for what macOS will ask about: Chrome's and its kin's passwords
    /// and sign-ins, never a file's, Safari's or Firefox's.
    @Test func thePasswordLineShowsOnlyWhereMacOSAsks() async throws {
        let line = "macOS will ask for your Mac’s password", id = UUID().uuidString
        // Like Chrome, with no folder on this Mac: without its passwords, nothing asks the Keychain.
        let browser = ChromiumImporter.Browser(name: "Made Up", bundleID: "none.\(id)", root: "zigzag-none-\(id)",
                                               keychainService: "Zigzag Test \(id)", keychainAccount: "None")
        let chrome = ImportCoordinator.Source(kind: .chromium(browser), name: "Made Up", bundleID: nil)
        for (source, asks) in [(chrome, true), (ImportCoordinator.fileSource(Self.missing()), false)] {
            let (view, window) = Self.open(.bring, sources: [source])
            defer { window.close() }
            view.debugChoose(source.name, on: true)
            view.debugChoose("Passwords", on: false)
            #expect(!Self.says(line, in: view))
            view.debugCommit()
            #expect(Self.button("Importing…", in: view) != nil)
            #expect(Self.says(line, in: view) == asks)
            let ended = await Self.ended(view)
            #expect(ended)
            #expect(!Self.says(line, in: view))
        }

        func source(_ name: String) throws -> ImportCoordinator.Source {
            ImportCoordinator.Source(kind: .chromium(try #require(ChromiumImporter.browsers.first { $0.name == name })), name: name, bundleID: nil)
        }
        let safari = ImportCoordinator.Source(kind: .safari, name: "Safari", bundleID: nil)
        let firefox = ImportCoordinator.Source(kind: .firefox(try #require(FirefoxImporter.browsers.first)), name: "Firefox", bundleID: nil)
        let all: ImportCoordinator.Choice = [.passwords, .bookmarks, .history, .signIns]
        #expect(ImportCoordinator.behindKeychain([safari, firefox, try source("Comet"), ImportCoordinator.fileSource(Self.missing())], all) == [])
        #expect(ImportCoordinator.behindKeychain([safari, try source("Chrome")], all) == [.passwords, .signIns])
        #expect(ImportCoordinator.behindKeychain([try source("Chrome")], [.bookmarks, .history]) == [])
    }

    /// Trying again and getting nowhere doesn't say nothing came over when the first time brought bookmarks.
    @Test func tryAgainKeepsWhatCameBefore() async throws {
        let (view, window) = Self.open(.bring)
        defer { window.close() }
        let file = Self.missing()
        var came = ImportCoordinator.Summary(source: file.lastPathComponent)
        came.bookmarks = 86
        came.problems = [ImportProblem(message: "It stayed locked.", fix: .retry, retries: ImportCoordinator.Choice.history.rawValue)]
        view.debugBring(file, summary: came)
        #expect(Self.says("Not everything came over yet.", in: view))
        #expect(try #require(Self.button("Try Again", in: view)).accessibilityPerformPress())
        let ended = await Self.ended(view)
        #expect(ended)
        #expect(!Self.says("It stayed locked.", in: view))
        #expect(Self.says("Not everything came over yet.", in: view))
    }

    /// The moment the last browser is done, so is the step: no wait on top of a quick import.
    @Test func aQuickImportIsOverAtOnce() async throws {
        let (view, window) = Self.open(.bring)
        defer { window.close() }
        let file = Self.missing()
        var came = ImportCoordinator.Summary(source: file.lastPathComponent)
        came.problems = [ImportProblem(message: "It stayed locked.", fix: .retry, retries: ImportCoordinator.Choice.history.rawValue)]
        view.debugBring(file, summary: came)
        #expect(try #require(Self.button("Try Again", in: view)).accessibilityPerformPress())
        #expect(Self.button("Importing…", in: view) != nil)
        for _ in 0..<1000 where !Self.says("isn’t a password export", in: view) { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(Self.says("isn’t a password export", in: view))
        #expect(Self.button("Continue", in: view)?.isEnabled == true)
    }

    /// Import pressed before macOS's no was known: Allow Access asks for the OK, and the import goes ahead once it's given.
    @Test func allowingAccessBringsTheBrowserOver() async throws {
        let (view, window) = Self.open(.bring)
        defer { window.close() }
        let file = Self.missing()
        var came = ImportCoordinator.Summary(source: file.lastPathComponent)
        came.problems = [ImportProblem(message: "macOS keeps it private.", fix: .fullDiskAccess)]
        view.debugBring(file, summary: came)
        view.debugChoose("Passwords", on: false)
        // A file has no panel of macOS's, so the test answers in its place.
        #expect(try #require(Self.button("Allow Access", in: view)).accessibilityPerformPress())
        #expect(Self.says("Needs your OK once", in: view) && !Self.says("macOS keeps it private.", in: view))
        #expect(Self.button("Import", in: view) != nil)
        view.debugAllowed(file.lastPathComponent)
        let ended = await Self.ended(view)
        #expect(ended)
        // It ran: the file that isn't there is what's in the way now.
        let ran = await Self.said("isn’t a password export", in: view)
        #expect(ran)
    }

    /// Allowed or tried again while another browser is still coming over, one waits its turn, and the other isn't
    /// started again.
    @Test func aFixDuringAnImportWaitsItsTurn() async throws {
        for fix in [ImportProblem.Fix.fullDiskAccess, .retry] {
            let (view, window) = Self.open(.bring)
            defer { window.close() }
            let failed = Self.missing(), other = Self.missing()
            var came = ImportCoordinator.Summary(source: failed.lastPathComponent)
            came.problems = [ImportProblem(message: "It stayed private.", fix: fix, retries: ImportCoordinator.Choice.history.rawValue)]
            view.debugBring(failed, summary: came)
            view.debugBring(other)
            view.debugChoose("Passwords", on: false)
            #expect(try #require(Self.button(fix == .retry ? "Try Again" : "Allow Access", in: view)).accessibilityPerformPress())
            if fix == .fullDiskAccess { view.debugAllowed(failed.lastPathComponent) }
            let waits = await Self.said("Waiting", in: view)
            #expect(waits)
            // Long enough for either file to be read, had one been started.
            try? await Task.sleep(for: .milliseconds(300))
            #expect(Self.says("Waiting", in: view) && !Self.says("isn’t a password export", in: view))
            #expect(Self.button("Importing…", in: view) != nil)
            // The other one is done: now it's this one's turn.
            came = ImportCoordinator.Summary(source: other.lastPathComponent)
            came.bookmarks = 86
            view.debugBring(other, summary: came)
            #expect(Self.button("Importing…", in: view) != nil)
            let ended = await Self.ended(view)
            #expect(ended)
            let ran = await Self.said("isn’t a password export", in: view)
            #expect(ran)
            #expect(Self.says("86 bookmarks", in: view))
        }
    }
}

/// Choose File… in the Import window.
@MainActor
struct ImportFileTests {
    private static func missing(_ kind: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-file-\(UUID().uuidString).\(kind)")
    }

    private func button(_ title: String, in view: ImportView) -> PillButton? {
        view.selfAndDescendants(of: PillButton.self).first { $0.title == title && !$0.isHidden }
    }

    /// A backup takes a moment to read: the window says so, and nothing else can be started meanwhile.
    @Test func aBackupBeingReadHoldsTheButtons() async throws {
        let view = ImportView(presentation: .window, detect: { ImportLayoutTests.files(1) })
        view.debugPick(Self.missing("zigzagbackup"))
        #expect(view.debugStage == .choose)
        #expect(try #require(button("Reading the Backup…", in: view)).isEnabled == false)
        #expect(try #require(button("Choose File…", in: view)).isEnabled == false)
        ImportLayoutTests.expectNothingPiled(ImportLayoutTests.laidOut(view))
        // There is no such file, so it ends without restoring anything.
        for _ in 0..<500 where view.debugStage != .done { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(view.debugStage == .done)
        #expect(view.debugPrimaryTitle == "Done")
    }

    /// A file chosen while an import runs doesn't start another beside it.
    @Test func aFileDuringAnImportStartsNothing() {
        let view = ImportView(presentation: .window, detect: { [] })
        view.debugBeginImporting()
        view.debugPick(Self.missing("csv"))
        #expect(view.debugListedSources.isEmpty)
        #expect(view.debugStage == .importing)
    }
}

/// The Import window laid out with no browser, with some, and going from one to the other: everything it shows has
/// a place of its own. With none found, its choices once drew piled in the top-left corner (#212).
@MainActor
struct ImportLayoutTests {
    /// Made-up files, so no run reads a real browser's folders.
    static func files(_ count: Int) -> [ImportCoordinator.Source] {
        (0..<count).map { ImportCoordinator.fileSource(FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-layout-\($0).csv")) }
    }

    /// The view's own subviews plus those in the scrolling body between heading and buttons.
    static func laidOut(_ view: ImportView, height: CGFloat = 2000) -> [NSView] {
        view.frame = NSRect(x: 0, y: 0, width: 560, height: height)
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        let own = view.subviews.filter { !$0.isHidden }
        let body = own.compactMap { ($0 as? NSScrollView)?.documentView }.flatMap { $0.subviews.filter { !$0.isHidden } }
        return own.filter { !($0 is NSScrollView) } + body
    }

    /// A view's frame in window coordinates.
    static func place(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }

    static func expectNothingPiled(_ shown: [NSView], sourceLocation: SourceLocation = #_sourceLocation) {
        for view in shown {
            #expect(view.frame.width > 0 && view.frame.height > 0, "\(type(of: view)) has no size", sourceLocation: sourceLocation)
        }
        for (i, a) in shown.enumerated() {
            for b in shown[(i + 1)...] {
                #expect(!place(a).intersects(place(b)), "\(type(of: a)) \(place(a)) overlaps \(type(of: b)) \(place(b))", sourceLocation: sourceLocation)
            }
        }
    }

    /// Tall content scrolls and Import stays visible at the bottom (#293).
    @Test func importStaysInViewWhenTheContentIsTall() throws {
        let view = ImportView(presentation: .window, detect: { Self.files(12) })
        for height: CGFloat in [2000, 520, 360] {
            // Scrolled rows run under the buttons clipped, so they're checked laid out whole.
            let shown = Self.laidOut(view, height: height)
            if height == 2000 { Self.expectNothingPiled(shown) }
            let primary = try #require(view.subviews.first { ($0 as? PillButton)?.style == .prominent })
            let scroll = try #require(view.subviews.first { $0 is NSScrollView } as? NSScrollView)
            let content = try #require(scroll.documentView)
            #expect(!primary.isHidden)
            #expect(primary.frame.maxY <= view.bounds.height, "Import ends at \(primary.frame.maxY) in a view \(view.bounds.height) tall")
            #expect(primary.frame.minY >= scroll.frame.maxY, "Import overlaps the body")
            let list = try #require(content.subviews.first { $0 is NSScrollView } as? NSScrollView)
            let rows = try #require(list.documentView)
            if view.naturalHeight <= height {
                // Everything fits: no scrolling.
                #expect(content.frame.height == scroll.frame.height)
                #expect(rows.frame.height == list.frame.height)
            } else {
                // The browser list scrolls first so the choices stay visible.
                #expect(rows.frame.height > list.frame.height)
            }
            if height == 520 {
                let pill = try #require(content.subviews.first { $0 is ChoicePill && !$0.isHidden })
                #expect(pill.frame.maxY <= scroll.frame.height, "The choices are scrolled out of view")
            }
            if height == 360 {
                // Too short even for that: everything scrolls.
                #expect(content.frame.height > scroll.frame.height)
            }
        }
        #expect(view.naturalHeight > 520)
    }

    @Test func noBrowsersShowsTheEmptyStateAndNoChoices() {
        let view = ImportView(presentation: .window, detect: { [] })
        let shown = Self.laidOut(view)
        Self.expectNothingPiled(shown)
        #expect(shown.contains { $0 is ImportEmptyState })
        #expect(!shown.contains { $0 is ChoicePill })
        #expect(view.foundNone)
    }

    @Test func oneAndManyBrowsersShowTheirChoices() {
        for count in [1, 6] {
            let view = ImportView(presentation: .window, detect: { Self.files(count) })
            let shown = Self.laidOut(view)
            Self.expectNothingPiled(shown)
            #expect(!shown.contains { $0 is ImportEmptyState })
            #expect(shown.contains { $0 is ChoicePill })
        }
    }

    /// Every browser has a circle at its end, empty until it's picked.
    @Test func everyBrowserShowsWhetherItsPicked() throws {
        let view = ImportView(presentation: .window, detect: { Self.files(2) })
        view.debugChoose("zigzag-layout-0.csv", on: true)
        _ = Self.laidOut(view)
        let rows = PanelPolishShots.all(view).filter { String(describing: type(of: $0)) == "SourceRow" }
        #expect(rows.count == 2)
        let circles = try rows.map { row in try #require(row.subviews.compactMap { $0 as? NSImageView }.max { $0.frame.minX < $1.frame.minX }) }
        for (row, circle) in zip(rows, circles) {
            #expect(!circle.isHidden)
            #expect(circle.frame.maxX == row.bounds.width - Tokens.Space.x3)
        }
        #expect(circles.map { $0.contentTintColor == Tokens.Color.textTertiary } == [false, true])
    }

    @Test func goingFromNoneToSomeAndBackLaysOutAgain() {
        var found: [ImportCoordinator.Source] = []
        let view = ImportView(presentation: .window, detect: { found })
        Self.expectNothingPiled(Self.laidOut(view))
        found = Self.files(2)
        view.reloadSources()
        let some = Self.laidOut(view)
        Self.expectNothingPiled(some)
        #expect(!some.contains { $0 is ImportEmptyState })
        #expect(some.contains { $0 is ChoicePill })
        found = []
        view.reloadSources()
        let none = Self.laidOut(view)
        Self.expectNothingPiled(none)
        #expect(none.contains { $0 is ImportEmptyState })
        #expect(!none.contains { $0 is ChoicePill })
    }

    /// Onboarding's unpicked answer keeps its outline through hover and press, which redraw the button's look.
    @Test func outlinedButtonKeepsItsEdge() {
        let button = PillButton(title: "Show Ads", style: .prominent)
        button.customFill = .clear
        button.customEdge = .white
        button.stateDidChange(animated: false)
        #expect(button.layer?.borderWidth == 1)
        button.customEdge = nil
        #expect(button.layer?.borderWidth == 0)
    }
}

/// The table of browsers Zigzag reads: each one once, and passwords only where the Keychain item is known (#41).
struct BrowserTableTests {
    static var chromium: [ChromiumImporter.Browser] { ChromiumImporter.browsers }
    static var firefox: [FirefoxImporter.Browser] { FirefoxImporter.browsers }

    /// Two entries for one app or one folder would list a browser twice and import it twice.
    @Test func everyBrowserOnce() {
        let bundleIDs = Self.chromium.flatMap(\.bundleIDs) + Self.firefox.flatMap(\.bundleIDs)
        #expect(Set(bundleIDs).count == bundleIDs.count)
        let roots = Self.chromium.map(\.root) + Self.firefox.map(\.root)
        #expect(Set(roots).count == roots.count)
        // A source is known by its name.
        let names = Self.chromium.map(\.name) + Self.firefox.map(\.name)
        #expect(Set(names).count == names.count)
    }

    /// A folder under Application Support, never a path out of it, and a bundle id shaped like one.
    @Test func plausibleFoldersAndBundleIDs() {
        let entries = Self.chromium.map { ($0.root, $0.bundleIDs) } + Self.firefox.map { ($0.root, $0.bundleIDs) }
        for (root, bundleIDs) in entries {
            #expect(!root.isEmpty && !root.hasPrefix("/") && !root.hasSuffix("/") && !root.split(separator: "/").contains(".."), "\(root)")
            #expect(!bundleIDs.isEmpty)
            for id in bundleIDs { #expect(id.split(separator: ".").count >= 3 && !id.contains(" "), "\(id)") }
        }
    }

    @Test func newBrowsersReadFromTheirOwnFolders() throws {
        func entry(_ name: String) throws -> ChromiumImporter.Browser { try #require(Self.chromium.first { $0.name == name }) }
        let helium = try entry("Helium")
        #expect(helium.root == "net.imput.helium" && helium.bundleIDs == ["net.imput.helium"])
        #expect(helium.safeStorage == ChromiumImporter.SafeStorage(service: "Helium Storage Key", account: "Helium"))
        let comet = try entry("Comet")
        #expect(comet.root == "Comet" && comet.bundleIDs == ["ai.perplexity.comet"])
        #expect(try entry("Chromium").bundleIDs.contains("io.ungoogled-software.ungoogled-chromium"))
        #expect(try entry("Chrome Canary").safeStorage == entry("Chrome").safeStorage)
        #expect(try entry("Brave Nightly").root == "BraveSoftware/Brave-Browser-Nightly")
        #expect(try entry("Yandex").safeStorage?.service == "Yandex Safe Storage")
        let firefox = try #require(Self.firefox.first { $0.name == "Firefox" })
        #expect(firefox.bundleIDs.first == "org.mozilla.firefox" && firefox.bundleIDs.contains("org.mozilla.firefoxdeveloperedition"))
    }

    /// Only these have no known Keychain item: their passwords and sign-ins stay behind, the rest still comes.
    @Test func unknownKeychainItemsBringNoPasswords() throws {
        #expect(Set(Self.chromium.filter { $0.safeStorage == nil }.map(\.name)) == ["Comet", "Thorium"])
        let comet = try #require(Self.chromium.first { $0.name == "Comet" })
        let offers = ImportCoordinator.Source(kind: .chromium(comet), name: comet.name, bundleID: comet.bundleID).offers
        #expect(!offers.contains(.passwords) && !offers.contains(.signIns))
        #expect(offers.contains(.bookmarks) && offers.contains(.history) && offers.contains(.extensions))
        // Never asks the Keychain for an item it only guessed.
        guard case .failure(.missing) = ChromiumImporter.safeStorageKey(comet) else { Issue.record("asked the Keychain for Comet"); return }
        let chrome = try #require(Self.chromium.first { $0.name == "Chrome" })
        #expect(ImportCoordinator.Source(kind: .chromium(chrome), name: chrome.name, bundleID: chrome.bundleID).offers.contains(.passwords))
    }
}
