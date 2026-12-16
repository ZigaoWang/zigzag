import CryptoKit
import Foundation
import Testing
@testable import Zigzag

// MARK: - Packages

/// A zip made byte by byte, as an attacker would: names, kinds and flags exactly as given, stored, no compression.
private struct HostileZip {
    struct Item {
        var name: String
        var data = Data()
        var mode: UInt32 = 0o100644
        var flags: UInt16 = 0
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
            u32(0x0403_4B50, &out); u16(20, &out); u16(item.flags, &out); u16(item.method, &out); u16(0, &out); u16(0, &out)
            u32(crc, &out); u32(UInt32(item.data.count), &out); u32(item.claimedSize ?? UInt32(item.data.count), &out)
            u16(UInt16(name.count), &out); u16(0, &out); out.append(name); out.append(item.data)
            u32(0x0201_4B50, &index); u16(0x0314, &index); u16(20, &index); u16(item.flags, &index); u16(item.method, &index)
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

private func write16(_ value: UInt16, into data: inout Data, at offset: Int) {
    data[offset] = UInt8(truncatingIfNeeded: value)
    data[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
}

private func write32(_ value: UInt32, into data: inout Data, at offset: Int) {
    for index in 0..<4 { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
}

struct PackageZipHostileInputTests {
    @Test func emptyTruncatedAndTrailingBytesAreMalformed() {
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(Data()) }
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(Data(repeating: 0x41, count: 21)) }
        let valid = HostileZip(items: [.init(name: "a.txt", data: Data("a".utf8))]).data
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(Data(valid.prefix(valid.count - 1))) }
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(valid + Data([0x00])) }
    }

    @Test func endRecordCommentsAreAcceptedOnlyWhenTheyMatch() throws {
        var data = HostileZip(items: [.init(name: "a.txt", data: Data("a".utf8))]).data
        let end = data.count - 22
        write16(1, into: &data, at: end + 20)
        data.append(0x21)
        #expect(try PackageZip.entries(data).count == 1)
        // One byte past the comment the record says it has: the end record isn't at the end any more.
        data.append(0x21)
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(data) }
    }

    @Test func indexesThatClaimAnotherDiskOrZip64AreUnsupported() {
        let valid = HostileZip(items: [.init(name: "a.txt", data: Data("a".utf8))]).data
        let end = valid.count - 22
        var multiDisk = valid
        write16(1, into: &multiDisk, at: end + 4)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(multiDisk) }
        var otherDisk = valid
        write16(1, into: &otherDisk, at: end + 6)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(otherDisk) }
        var mismatchedCount = valid
        write16(0, into: &mismatchedCount, at: end + 8)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(mismatchedCount) }
        var zip64Count = valid
        write16(0xFFFF, into: &zip64Count, at: end + 8)
        write16(0xFFFF, into: &zip64Count, at: end + 10)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(zip64Count) }
        var zip64Size = valid
        write32(0xFFFF_FFFF, into: &zip64Size, at: end + 12)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(zip64Size) }
        var zip64Offset = valid
        write32(0xFFFF_FFFF, into: &zip64Offset, at: end + 16)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(zip64Offset) }
    }

    @Test func tooManyEntriesAndUnsafeNamesAreRefused() {
        let valid = HostileZip(items: [.init(name: "a.txt", data: Data("a".utf8))]).data
        let end = valid.count - 22
        var tooMany = valid
        write16(UInt16(PackageZip.maxEntries + 1), into: &tooMany, at: end + 8)
        write16(UInt16(PackageZip.maxEntries + 1), into: &tooMany, at: end + 10)
        #expect(throws: PackageZip.Failure.tooLarge) { try PackageZip.entries(tooMany) }
        for name in ["a\tb.js", "a\u{7F}b.js"] {
            let data = HostileZip(items: [.init(name: name, data: Data("x".utf8))]).data
            #expect(throws: PackageZip.Failure.unsafeName(name)) { try PackageZip.entries(data) }
        }
    }

    @Test func centralDirectoryPointersMustStayInsideTheArchive() {
        let valid = HostileZip(items: [.init(name: "a.txt", data: Data("a".utf8))]).data
        let end = valid.count - 22
        var offsetPastEnd = valid
        write32(UInt32(end + 1), into: &offsetPastEnd, at: end + 16)
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(offsetPastEnd) }
        var sizePastEnd = valid
        write32(0x7FFF_FFFF, into: &sizePastEnd, at: end + 12)
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(sizePastEnd) }
        var countPastIndex = valid
        write16(2, into: &countPastIndex, at: end + 8)
        write16(2, into: &countPastIndex, at: end + 10)
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(countPastIndex) }

        let directory = Int(read32(valid, at: end + 16))
        var badSignature = valid
        badSignature[directory] = 0
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(badSignature) }
        var localHeaderInIndex = valid
        write32(UInt32(directory), into: &localHeaderInIndex, at: directory + 42)
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(localHeaderInIndex) }
    }

    @Test func zip64MarkersInsideEntriesAreUnsupported() {
        let valid = HostileZip(items: [.init(name: "a.txt", data: Data("a".utf8))]).data
        let end = valid.count - 22
        let directory = Int(read32(valid, at: end + 16))
        var compressed = valid
        write32(0xFFFF_FFFF, into: &compressed, at: directory + 20)
        #expect(throws: PackageZip.Failure.unsupported) { _ = try PackageZip.entries(compressed) }
        var local = valid
        write32(0xFFFF_FFFF, into: &local, at: directory + 42)
        #expect(throws: PackageZip.Failure.unsupported) { try PackageZip.entries(local) }
        var encrypted = valid
        write16(0x40, into: &encrypted, at: directory + 8)
        #expect(throws: PackageZip.Failure.unsupported) { _ = try PackageZip.entries(encrypted) }
        let directoryEntry = HostileZip(items: [.init(name: "dir/", data: Data("x".utf8), mode: 0o040755)]).data
        #expect(throws: PackageZip.Failure.malformed) { try PackageZip.entries(directoryEntry) }
    }

    @Test func totalUnpackedSizeIsCapped() throws {
        let chunk = PackageZip.maxEntrySize / PackageZip.maxDeflateRatio + 1
        let items = (0..<5).map { index in
            HostileZip.Item(name: "f\(index).bin", data: Data(repeating: 0, count: chunk), method: 8, claimedSize: UInt32(PackageZip.maxEntrySize))
        }
        let data = HostileZip(items: items).data
        #expect(throws: PackageZip.Failure.tooLarge) { try PackageZip.entries(data) }
    }

    @Test func contentRejectsLocalHeadersAndTruncatedBytes() throws {
        let zip = HostileZip(items: [.init(name: "a.bin", data: Data("hello".utf8))]).data
        let entries = try PackageZip.entries(zip)
        let entry = try #require(entries.first)
        #expect(try PackageZip.content(of: entry, in: zip) == [UInt8]("hello".utf8))
        var badHeader = zip
        badHeader[entry.localHeader] = 0
        #expect(throws: PackageZip.Failure.malformed) { _ = try PackageZip.content(of: entry, in: badHeader) }
        let truncatedHeader = Data(zip.prefix(entry.localHeader + 30))
        #expect(throws: PackageZip.Failure.malformed) { _ = try PackageZip.content(of: entry, in: truncatedHeader) }
        let start = entry.localHeader + 30 + 5
        let truncatedData = Data(zip.prefix(start + entry.compressedSize - 1))
        #expect(throws: PackageZip.Failure.malformed) { _ = try PackageZip.content(of: entry, in: truncatedData) }
    }

    @Test func theChecksumIsTheStandardOne() {
        #expect(PackageZip.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
    }
}

private func read32(_ data: Data, at offset: Int) -> UInt32 {
    UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
}

// MARK: - CRX headers

struct CRXHeaderHostileInputTests {
    private func varint(_ value: Int) -> [UInt8] {
        var value = UInt64(value), out: [UInt8] = []
        while value >= 0x80 { out.append(UInt8(value & 0x7F) | 0x80); value >>= 7 }
        return out + [UInt8(value)]
    }

    private func field(_ number: Int, _ bytes: [UInt8]) -> [UInt8] {
        varint(number << 3 | 2) + varint(bytes.count) + bytes
    }

    private func rawCRX(header: [UInt8], archive: Data = Data([0x50, 0x4B]), version: UInt32 = 3, headerLength: UInt32? = nil) -> Data {
        var bytes = Array("Cr24".utf8)
        var version = version.littleEndian
        withUnsafeBytes(of: &version) { bytes += Array($0) }
        var length = (headerLength ?? UInt32(header.count)).littleEndian
        withUnsafeBytes(of: &length) { bytes += Array($0) }
        return Data(bytes) + Data(header) + archive
    }

    @Test func truncatedAndForeignHeadersAreRefused() {
        #expect(throws: CRXPackage.Failure.notCRX3) { try CRXPackage(file: Data()) }
        #expect(throws: CRXPackage.Failure.notCRX3) { try CRXPackage(file: Data("PK\u{3}\u{4} just a zip".utf8)) }
        #expect(throws: CRXPackage.Failure.notCRX3) { try CRXPackage(file: Data("Cr24".utf8)) }
        let wrongVersion = rawCRX(header: [], version: 4)
        #expect(throws: CRXPackage.Failure.notCRX3) { try CRXPackage(file: wrongVersion) }
        #expect(throws: CRXPackage.Failure.crx2) { try CRXPackage(file: rawCRX(header: [], version: 2)) }
        #expect(throws: CRXPackage.Failure.malformed) { try CRXPackage(file: rawCRX(header: [])) }
        #expect(throws: CRXPackage.Failure.malformed) { try CRXPackage(file: rawCRX(header: [0x08, 0x01], headerLength: 5)) }
    }

    @Test func malformedProtobufHeadersAreRefused() {
        let malformedHeaders: [[UInt8]] = [
            [0x80], // a varint cut off
            Array(repeating: 0x80, count: 11), // a varint that never ends
            [0x12, 0x05, 0x01], // a length past the header's end
            [0x0B], // wire type 3
            [0x15], // wire type 5
            [0x08, 0x01], // an unknown field is read, then there is no signed data
            [0x12, 0x00], // an empty proof, and no signed data
            field(10000, []), // signed data with no ID
            field(10000, field(1, Array(repeating: 0, count: 15))), // an ID that isn't 16 bytes
            field(10000, [0x08, 0x01]), // signed data whose field 1 isn't length-delimited
        ]
        for header in malformedHeaders {
            #expect(throws: CRXPackage.Failure.malformed) { try CRXPackage(file: rawCRX(header: header)) }
        }
    }

    @Test func aHeaderWithoutAProofIsUnsigned() {
        let header = field(10000, field(1, Array(repeating: 0, count: 16)))
        #expect(throws: CRXPackage.Failure.unsigned) { try CRXPackage(file: rawCRX(header: header)) }
    }

    private func signedPackage(key: [UInt8], signature: [UInt8], rsa: Bool) -> Data {
        let crxID = Array(SHA256.hash(data: key).prefix(16))
        let signedData = field(1, crxID)
        let proof = field(rsa ? 2 : 3, field(1, key) + field(2, signature))
        return rawCRX(header: proof + field(10000, signedData))
    }

    @Test func malformedProofKeysAndSignaturesAreRefusedWithoutCrashing() throws {
        let developer = P256.Signing.PrivateKey()
        let signed = try CRXPackageTests.signed(by: developer, publisher: nil)
        let wrongID = String(signed.id.dropLast()) + (signed.id.hasSuffix("a") ? "b" : "a")
        #expect(signed.id.count == 32 && signed.id != wrongID)
        #expect(throws: CRXPackage.Failure.wrongExtension) { try CRXPackage(signed.data, expectedID: wrongID) }

        // Malformed RSA SubjectPublicKeyInfo DER: wrong tags, indefinite and over-long lengths, cut-off values,
        // an empty BIT STRING, and a BIT STRING without its leading zero or with unusable key bytes.
        let badKeys: [[UInt8]] = [
            [],
            [0x30],
            [0x30, 0x80],
            [0x30, 0x85, 0x00, 0x00, 0x00, 0x00, 0x00],
            [0x30, 0x84, 0x00, 0x00],
            [0x30, 0x04, 0x30, 0x00, 0x04, 0x00],
            [0x30, 0x04, 0x30, 0x00, 0x03, 0x00],
            [0x30, 0x09, 0x30, 0x00, 0x03, 0x05, 0x00, 0x01, 0x02, 0x03, 0x04],
            [0x30, 0x09, 0x30, 0x00, 0x03, 0x05, 0x01, 0x00, 0x00, 0x00, 0x00],
            [0x30, 0x82, 0x00, 0x01, 0x00],
        ]
        for key in badKeys {
            let data = signedPackage(key: key, signature: [0x01, 0x02, 0x03], rsa: true)
            #expect(throws: CRXPackage.Failure.unsigned) { try CRXPackage(file: data) }
        }

        // An ECDSA key that isn't DER, and a valid ECDSA key with a malformed DER signature.
        let notAKey = [UInt8](Data("not a public key".utf8))
        #expect(throws: CRXPackage.Failure.unsigned) {
            try CRXPackage(file: signedPackage(key: notAKey, signature: [0x01, 0x02, 0x03], rsa: false))
        }
        let validKey = [UInt8](P256.Signing.PrivateKey().publicKey.derRepresentation)
        let badSignatures: [[UInt8]] = [[], [0x30], [0x30, 0x80], [0x30, 0x82, 0x00, 0x00]]
        for signature in badSignatures {
            #expect(throws: CRXPackage.Failure.unsigned) {
                try CRXPackage(file: signedPackage(key: validKey, signature: signature, rsa: false))
            }
        }

        // A proof with only one of its two fields is dropped before verification.
        let crxID = Array(SHA256.hash(data: validKey).prefix(16))
        let halfProof = field(3, field(1, validKey)) + field(10000, field(1, crxID))
        #expect(throws: CRXPackage.Failure.unsigned) { try CRXPackage(file: rawCRX(header: halfProof)) }
    }

    @Test func extensionIDsUseChromesAlphabet() {
        #expect(CRXPackage.extensionID(Array(repeating: UInt8(0), count: 16)) == String(repeating: "a", count: 32))
        #expect(CRXPackage.extensionID(Array(repeating: UInt8(0xFF), count: 16)) == String(repeating: "p", count: 32))
        #expect(CRXPackage.extensionID(Array(UInt8(0)..<UInt8(16))) == "aaabacadaeafagahaiajakalamanaoap")
    }
}

// MARK: - Bookmarks HTML

struct BookmarksHTMLHostileInputTests {
    @Test func unclosedMarkupDoesNotLoseEarlierBookmarks() {
        let html = """
        <A HREF="https://first.example/">First</A>
        <A HREF="https://second.example/"
        """
        let found = BookmarksHTML.bookmarks(in: html)
        #expect(found.map(\.url.absoluteString) == ["https://first.example/"])
        #expect(found.map(\.title) == ["First"])
        #expect(BookmarksHTML.bookmarks(in: "<A HREF=\"https://unclosed.example/").isEmpty)
        #expect(BookmarksHTML.bookmarks(in: "<DL><p><DT><H3>No close").isEmpty)
    }

    @Test func nonWebAndEncodedSchemesAreSkipped() {
        let html = """
        <DL><p>
        <DT><A HREF="javascript:alert(1)">JS</A>
        <DT><A HREF="data:text/html,hi">Data</A>
        <DT><A HREF="file:///etc/passwd">File</A>
        <DT><A HREF="//example.com/relative">Relative</A>
        <DT><A HREF="https://feed.example/" FEEDURL="true">Feed</A>
        <DT><A HREF="&#106;avascript:alert(1)">Entity JS</A>
        <DT><A HREF="https://ok.example/?a=1&amp;b=2">Ok &amp; safe</A>
        </DL>
        """
        let found = BookmarksHTML.bookmarks(in: html)
        #expect(found.map(\.url.absoluteString) == ["https://ok.example/?a=1&b=2"])
        #expect(found.map(\.title) == ["Ok & safe"])
    }

    @Test func attributesReadSingleQuotesBareValuesAndSpacing() {
        let html = """
        <DL><p>
        <DT><A HREF='https://single.example/'>Single</A>
        <DT><A HREF=https://bare.example/ add_date=1>Bare</A>
        <DT><A HREF = "https://spaced.example/" >Spaced</A>
        </DL>
        """
        let found = BookmarksHTML.bookmarks(in: html)
        #expect(found.map(\.url.absoluteString) == ["https://single.example/", "https://bare.example/", "https://spaced.example/"])
        #expect(found.map(\.title) == ["Single", "Bare", "Spaced"])
    }

    @Test func entityDecodingIsBoundedAndLeavesInvalidOnesAlone() {
        #expect(BookmarksHTML.decodeEntities("&#x110000;") == "&#x110000;")
        #expect(BookmarksHTML.decodeEntities("&#xD800;") == "&#xD800;")
        #expect(BookmarksHTML.decodeEntities("&abcdefghijkl;") == "&abcdefghijkl;")
        #expect(BookmarksHTML.decodeEntities("&amp;amp;") == "&amp;")
        #expect(BookmarksHTML.decodeEntities("&#x1F600;") == "😀")
    }

    @Test func deepFolderNestingAndUnmatchedCloseTagsAreHandledIteratively() {
        let depth = 500
        var html = String(repeating: "<H3>F</H3><DL>", count: depth)
        html += "<A HREF=\"https://deep.example/\">Deep</A>"
        html += String(repeating: "</DL>", count: depth)
        let deep = BookmarksHTML.bookmarks(in: html)
        #expect(deep.count == 1)
        #expect(deep.first?.folders == Array(repeating: "F", count: depth))
        #expect(deep.first?.url.absoluteString == "https://deep.example/")

        let unmatched = "</DL></A></H3><DL><A HREF=\"https://after.example/\">After</A></DL>"
        let found = BookmarksHTML.bookmarks(in: unmatched)
        #expect(found.count == 1)
        #expect(found.first?.folders == [])
        #expect(found.first?.url.absoluteString == "https://after.example/")
    }

    @Test func textFallsBackToLatin1AndAMissingFileIsAProblem() {
        #expect(BookmarksHTML.text(of: Data([0x63, 0x61, 0x66, 0xE9])) == "café")
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-\(UUID().uuidString).html")
        let batch = BookmarksHTML.read(missing)
        #expect(batch.bookmarks.isEmpty)
        #expect(batch.problems.count == 1)
    }
}

// MARK: - Backups

@MainActor
struct BackupHostileInputTests {
    private func contents(_ spaces: [SpaceInfo] = []) -> Library.Contents {
        Library.Contents(spaces: spaces, favorites: [], favoriteSplits: [], siteRoutes: [], directory: ProfileDirectory())
    }

    private func readError(_ data: Data) -> ZigzagBackup.ReadError? {
        if case .failure(let error) = ZigzagBackup.decode(data) { return error }
        return nil
    }

    @Test func headersAreCheckedBeforeAnyContent() {
        let bad: [Data] = [
            Data(),
            Data("not json".utf8),
            Data("null".utf8),
            Data("[]".utf8),
            Data("{\"format\":\"Zigzag Backup\"}".utf8),
            Data("{\"format\":\"Zigzag Backup\",\"version\":\"1\"}".utf8),
            Data("{\"format\":42,\"version\":1}".utf8),
            Data("{\"format\":\"Other\",\"version\":1}".utf8),
            Data([0xFF, 0xFE, 0x00]),
        ]
        for data in bad { #expect(readError(data) == .unreadable, "\(String(decoding: data, as: UTF8.self))") }
        for version in [ZigzagBackup.currentVersion + 1, 999] {
            let data = Data("{\"format\":\"Zigzag Backup\",\"version\":\(version)}".utf8)
            #expect(readError(data) == .newer, "version \(version)")
        }
    }

    @Test func cyclicAndDanglingFoldersAndSplitsMergeSafely() {
        let pageA = Bookmark(url: URL(string: "https://a.example/")!, title: "A")
        let pageB = Bookmark(url: URL(string: "https://b.example/")!, title: "B")
        let danglingPage = UUID(), danglingLeft = UUID(), danglingRight = UUID()
        var folderA = BookmarkFolder(name: "A", bookmarkIDs: [pageA.id, danglingPage])
        var folderB = BookmarkFolder(name: "B", bookmarkIDs: [pageB.id])
        folderA.parentID = folderB.id
        folderB.parentID = folderA.id
        var space = SpaceInfo(name: "Hostile", color: .sky)
        space.bookmarks = [pageA, pageB]
        space.folders = [folderA, folderB]
        space.pinnedSplits = [PinnedSplit(left: danglingLeft, right: danglingRight)]
        space.backgroundImage = "../secret.png"
        space.icon = "image:\(UUID().uuidString).png"

        var backup = ZigzagBackup()
        backup.spaces = [space]
        backup.spaceProfiles = ["not-a-uuid": Profile.defaultID]
        let merge = backup.merged(into: contents([SpaceInfo(name: "Here", color: .rose)]))
        #expect(merge.spaces == 1)
        #expect(merge.pinned == 2)
        let restored = merge.contents.spaces[1]
        #expect(restored.name == "Hostile")
        #expect(restored.bookmarks.map(\.title).sorted() == ["A", "B"])
        #expect(restored.folders?.count == 2)
        #expect(restored.folders?.allSatisfy { $0.parentID == nil } == true)
        #expect(restored.folders?.first { $0.name == "A" }?.bookmarkIDs.count == 1)
        #expect(restored.pinnedSplits == nil)
        #expect(restored.backgroundImage == nil)
        #expect(restored.icon == nil)
    }

    @Test func unknownOrRepeatedFavoriteSplitsAndUnknownProfilesAreIgnored() {
        let favorite = Bookmark(url: URL(string: "https://fav.example/")!, title: "Fav")
        var backup = ZigzagBackup()
        backup.favorites = [favorite]
        backup.favoriteProfiles = ["not-a-uuid": Profile.defaultID, favorite.id.uuidString: UUID()]
        backup.favoriteSplits = [
            PinnedSplit(left: favorite.id, right: UUID()),
            PinnedSplit(left: favorite.id, right: favorite.id),
        ]
        let merge = backup.merged(into: contents())
        #expect(merge.favorites == 1)
        #expect(merge.contents.favorites.count == 1)
        #expect(merge.contents.favoriteSplits.isEmpty)
        #expect(merge.contents.directory.profileID(ofFavorite: favorite.id) == Profile.defaultID)
    }
}

// MARK: - Safari exports

struct SafariExportHostileInputTests {
    private func zip(_ folder: URL, to file: URL) throws {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", folder.path, file.path]
        try ditto.run()
        ditto.waitUntilExit()
        #expect(ditto.terminationStatus == 0)
    }

    @Test func aDittoZippedSafariExportReadsItsBookmarksHistoryAndPasswords() throws {
        let work = try FileManager.default.scratchFolder("SafariExportHostileInputTests")
        defer { try? FileManager.default.removeItem(at: work) }
        let source = work.appendingPathComponent("export")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("""
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <DL><p><DT><A HREF="https://example.com/a">A</A></DL>
        """.utf8).write(to: source.appendingPathComponent("Bookmarks.html"))
        try Data("""
        [{"url":"https://safari.example/page","title":"Page","time_usec":1700000000000000}]
        """.utf8).write(to: source.appendingPathComponent("History.json"))
        try Data("Title,URL,Username,Password,OTPAuth\nExample,https://login.example/,octo,secret,\n".utf8)
            .write(to: source.appendingPathComponent("Passwords.csv"))
        let file = work.appendingPathComponent("Safari.zip")
        try zip(source, to: file)

        let batch = SafariImporter.readExport(file)
        #expect(batch.problems.isEmpty)
        #expect(batch.bookmarks.map(\.url.absoluteString) == ["https://example.com/a"])
        let visit = try #require(batch.history.first)
        #expect(visit.0.absoluteString == "https://safari.example/page")
        #expect(visit.1 == "Page")
        let login = try #require(batch.logins.first)
        #expect(login.username == "octo")
    }

    @Test func aBrokenOrEmptyZipSaysItCantBeOpened() throws {
        let work = try FileManager.default.scratchFolder("SafariExportHostileInputTests")
        defer { try? FileManager.default.removeItem(at: work) }
        let broken = work.appendingPathComponent("broken.zip")
        try Data("not a zip archive".utf8).write(to: broken)
        let failed = SafariImporter.readExport(broken)
        #expect(failed.problems.count == 1)
        #expect(failed.bookmarks.isEmpty && failed.history.isEmpty && failed.logins.isEmpty)

        let source = work.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("nothing to import".utf8).write(to: source.appendingPathComponent("notes.txt"))
        let emptyZip = work.appendingPathComponent("empty.zip")
        try zip(source, to: emptyZip)
        let empty = SafariImporter.readExport(emptyZip)
        #expect(empty.problems.count == 1)
        #expect(empty.bookmarks.isEmpty && empty.history.isEmpty && empty.logins.isEmpty)
    }

    @Test func malformedSafariBookmarksPlistIsIgnored() throws {
        let work = try FileManager.default.scratchFolder("SafariExportHostileInputTests")
        defer { try? FileManager.default.removeItem(at: work) }
        let file = work.appendingPathComponent("Bookmarks.plist")
        try Data("not a plist".utf8).write(to: file)
        #expect(SafariImporter.bookmarks(at: file).isEmpty)
        #expect(SafariImporter.bookmarks(at: work.appendingPathComponent("missing.plist")).isEmpty)
    }
}

// MARK: - Image and PDF helpers

@MainActor
struct ParserHelperHostileInputTests {
    @Test func malformedDecodedPicturesAndPictureFormatsAreRefused() {
        let malformed: [DecodedPicture] = [
            DecodedPicture(pixels: Data(count: 10), width: 2, height: 2, pointWidth: 2, pointHeight: 2, isVector: false),
            DecodedPicture(pixels: Data(count: 4), width: 0, height: 1, pointWidth: 1, pointHeight: 1, isVector: false),
            DecodedPicture(pixels: Data(count: 4), width: -1, height: 1, pointWidth: 1, pointHeight: 1, isVector: false),
            DecodedPicture(pixels: Data(count: 16), width: 2, height: 2, pointWidth: .nan, pointHeight: 2, isVector: false),
            DecodedPicture(pixels: Data(count: 16), width: 2, height: 2, pointWidth: 2, pointHeight: .infinity, isVector: false),
            DecodedPicture(pixels: Data(count: 16), width: 2, height: 2, pointWidth: 0, pointHeight: 2, isVector: false),
            DecodedPicture(pixels: Data(count: (PictureFormat.maxSide + 1) * 4), width: PictureFormat.maxSide + 1, height: 1,
                            pointWidth: 1, pointHeight: 1, isVector: false),
        ]
        for picture in malformed {
            #expect(!picture.isWellFormed)
            #expect(SafePictures.picture(from: picture) == nil)
        }
        let valid = DecodedPicture(pixels: Data(count: 16), width: 2, height: 2, pointWidth: 2, pointHeight: 2, isVector: false)
        #expect(valid.isWellFormed)
        #expect(SafePictures.picture(from: valid)?.image.width == 2)

        // Text before an SVG is never a picture; an SVG after 4 KB of comment isn't sniffed either.
        #expect(PictureFormat.sniff(Data("<html><body><svg></svg></body></html>".utf8)) == nil)
        let delayed = "<!--" + String(repeating: "a", count: 4096) + "--><svg xmlns=\"http://www.w3.org/2000/svg\"/>"
        #expect(PictureFormat.sniff(Data(delayed.utf8)) == nil)
    }

    @Test func aDeeplyNestedSVGIsStillCappedAtTheRequestedSide() async {
        var markup = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"512\" height=\"512\">"
        markup += String(repeating: "<g>", count: 200)
        markup += "<rect width=\"512\" height=\"512\" fill=\"red\"/>"
        markup += String(repeating: "</g>", count: 200)
        markup += "</svg>"
        let picture = await SafePictures.shared.decode(Data(markup.utf8), maxSide: 64)
        if let picture {
            #expect(picture.image.width <= 64 && picture.image.height <= 64)
            #expect(picture.image.width > 0 && picture.image.height > 0)
            #expect(picture.isVector)
        }
        // The helper still reads an ordinary SVG after the complex one.
        #expect(await SafePictures.shared.decode(SafePicturesTests.svg, maxSide: 64) != nil)
    }

    @Test func aPDFTextReplyPastThePageLimitIsRefused() {
        let long = String(repeating: "a", count: PDFLimits.maxPageText + 1)
        let atLimit = String(repeating: "a", count: PDFLimits.maxPageText)
        #expect(!RemotePDFStrings([long]).isWellFormed(pages: 1))
        #expect(RemotePDFStrings([atLimit]).isWellFormed(pages: 1))
        #expect(!RemotePDFStrings(["a", "b"]).isWellFormed(pages: 1))
        #expect(!RemotePageText(string: long, boxes: Data(), links: []).isWellFormed(pages: 1))
        #expect(RemotePageText(string: "a", boxes: Data(count: 16), links: []).isWellFormed(pages: 1))
        #expect(!RemotePageText(string: "a", boxes: Data(count: 15), links: []).isWellFormed(pages: 1))
        let link = RemoteLink(x: 0, y: 0, width: 1, height: 1, url: "https://example.com/", page: -1, pageY: .nan)
        let tooManyLinks = Array(repeating: link, count: PDFLimits.maxLinks + 1)
        #expect(!RemotePageText(string: "", boxes: Data(), links: tooManyLinks).isWellFormed(pages: 1))
    }

    @Test func aWrongPictureReplyClassFailsThatPictureAlone() async {
        let data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 0, count: 16)
        for reply in LoosePictureReply.allCases {
            let helper = LoosePictureHelper(reply)
            defer { helper.stop() }
            let pictures = SafePictures(timeout: 2) { [helper] in LoosePictureLink(endpoint: helper.endpoint) }
            let read = await pictures.read(data, maxSide: 16)
            switch reply {
            case .data, .array:
                if case .unavailable = read {} else { Issue.record("\(reply) wasn't refused") }
            case .malformed:
                if case .notAPicture = read {} else { Issue.record("\(reply) wasn't refused") }
            }
        }
        // The real helper still reads pictures afterwards.
        let real = SafePictures(serviceName: PictureService.name)
        #expect(await real.decode(SafePicturesTests.png(width: 8), maxSide: 16)?.image.width == 8)
    }
}

// MARK: - A picture helper that answers what it shouldn't

nonisolated enum LoosePictureReply: CaseIterable, Sendable {
    case data, array, malformed
}

@objc(ZigzagTestsLoosePictureDecoding) nonisolated protocol LoosePictureDecoding {
    func decode(_ data: Data, maxSide: Int, reply: @escaping @Sendable (NSObject?) -> Void)
}

nonisolated private final class LoosePictureAnswers: NSObject, LoosePictureDecoding, @unchecked Sendable {
    let reply: LoosePictureReply
    init(_ reply: LoosePictureReply) { self.reply = reply }

    func decode(_ data: Data, maxSide: Int, reply: @escaping @Sendable (NSObject?) -> Void) {
        switch self.reply {
        case .data:
            reply(NSData(data: Data(count: 4)))
        case .array:
            reply([NSData()] as NSArray)
        case .malformed:
            reply(DecodedPicture(pixels: Data(count: 10), width: 4, height: 4, pointWidth: 4, pointHeight: 4, isVector: false))
        }
    }
}

nonisolated private final class LoosePictureHelper: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private let listener = NSXPCListener.anonymous()
    private let answers: LoosePictureAnswers

    init(_ reply: LoosePictureReply) {
        answers = LoosePictureAnswers(reply)
        super.init()
        listener.delegate = self
        listener.resume()
    }

    var endpoint: NSXPCListenerEndpoint { listener.endpoint }
    func stop() { listener.invalidate() }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let interface = PictureService.interface()
        let anything = NSSet(array: [NSArray.self, NSData.self, NSString.self, DecodedPicture.self]) as! Set<AnyHashable>
        interface.setClasses(anything, for: #selector(PictureDecoding.decode(_:maxSide:reply:)), argumentIndex: 0, ofReply: true)
        connection.exportedInterface = interface
        connection.exportedObject = answers
        connection.resume()
        return true
    }
}

nonisolated private final class LoosePictureLink: PictureLink, @unchecked Sendable {
    private let connection: NSXPCConnection

    init(endpoint: NSXPCListenerEndpoint) {
        connection = NSXPCConnection(listenerEndpoint: endpoint)
        connection.remoteObjectInterface = PictureService.interface()
        connection.resume()
    }

    func decode(_ data: Data, maxSide: Int, reply: @escaping @Sendable (DecodedPicture?) -> Void, failed: @escaping @Sendable () -> Void) {
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in failed() }) as? PictureDecoding else { failed(); return }
        proxy.decode(data, maxSide: maxSide, reply: reply)
    }

    func invalidate() { connection.invalidate() }
}
