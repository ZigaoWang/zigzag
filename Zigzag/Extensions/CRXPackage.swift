import Compression
import CryptoKit
import Foundation
import Security

/// A Chrome Web Store package (CRX3): protobuf signature header, then a zip. Opening verifies the header's ID matches a
/// key's hash and that key signs the zip. Like Chrome, the store's own signature is required too; anything else is
/// refused. A .crx the person picks (`init(file:)`) needs only the developer's signature, as Chrome's own.
nonisolated struct CRXPackage {
    let id: String
    let zip: Data
    /// Whether the store's signature is there and covers it too.
    let isStoreSigned: Bool

    enum Failure: Error { case notCRX3, malformed, wrongExtension, unsigned, notFromStore, crx2 }

    /// Far above any real header (a few keys and signatures, a few KB).
    static let maxHeaderLength = 1 << 20

    /// SHA-256 of the Chrome Web Store signing key, from Chrome's kPublisherKeyHash.
    static let webStoreKeyHash: [UInt8] = [
        0x61, 0xF7, 0xF2, 0xA6, 0xBF, 0xCF, 0x74, 0xCD, 0x0B, 0xC1, 0xFE, 0x24, 0x97, 0xCC, 0x9B, 0x04,
        0x25, 0x4C, 0x65, 0x8F, 0x79, 0xF2, 0x14, 0x53, 0x92, 0x86, 0x7E, 0xA8, 0x36, 0x63, 0x67, 0xCF,
    ]

    /// `publisherKeyHash`: the key required besides the developer's; the store's unless a test signs as the store.
    init(_ data: Data, expectedID: String, publisherKeyHash: [UInt8] = webStoreKeyHash) throws {
        try self.init(data, expectedID: expectedID as String?, publisherKeyHash: publisherKeyHash)
        guard isStoreSigned else { throw Failure.notFromStore }
    }

    /// A package from a file: its ID is the hash of the developer's key, which must sign it; the store's signature may
    /// be missing. CRX2, which Chrome stopped installing, is named as such.
    init(file data: Data, publisherKeyHash: [UInt8] = webStoreKeyHash) throws {
        let bytes = [UInt8](data.prefix(8))
        if bytes.count == 8, bytes[0..<4] == [0x43, 0x72, 0x32, 0x34], Self.uint32(bytes, at: 4) == 2 { throw Failure.crx2 }
        try self.init(data, expectedID: nil, publisherKeyHash: publisherKeyHash)
    }

    private init(_ data: Data, expectedID: String?, publisherKeyHash: [UInt8]) throws {
        let start = [UInt8](data.prefix(12))
        guard data.count > 12, start[0..<4] == [0x43, 0x72, 0x32, 0x34] /* "Cr24" */ else { throw Failure.notCRX3 }
        guard Self.uint32(start, at: 4) == 3 else { throw Failure.notCRX3 }
        let headerLength = Int(Self.uint32(start, at: 8))
        guard headerLength <= Self.maxHeaderLength, data.count - 12 >= headerLength else { throw Failure.malformed }
        let zipStart = data.startIndex + 12 + headerLength
        let header = [UInt8](data[(data.startIndex + 12)..<zipStart])
        // A slice of the package, not a copy of it.
        let archive = data[zipStart...]

        var proofs: [(rsa: Bool, key: [UInt8], signature: [UInt8])] = []
        var signedData: [UInt8]?
        for field in try Self.fields(header) {
            switch field.number {
            case 2, 3:
                var key: [UInt8]?, signature: [UInt8]?
                for sub in try Self.fields(field.value) {
                    if sub.number == 1 { key = sub.value } else if sub.number == 2 { signature = sub.value }
                }
                if let key, let signature { proofs.append((field.number == 2, key, signature)) }
            case 10000:
                signedData = field.value
            default:
                break
            }
        }
        guard let signedData, let crxID = try Self.fields(signedData).first(where: { $0.number == 1 })?.value, crxID.count == 16 else {
            throw Failure.malformed
        }
        let id = Self.extensionID(crxID)
        if let expectedID, id != expectedID { throw Failure.wrongExtension }

        // What every signature in the header covers, hashed as it's read rather than copied into one message.
        var hasher = SHA256()
        hasher.update(data: Data("CRX3 SignedData".utf8) + Data([0]))
        withUnsafeBytes(of: UInt32(signedData.count).littleEndian) { hasher.update(bufferPointer: $0) }
        hasher.update(data: signedData)
        hasher.update(data: archive)
        let message = hasher.finalize()

        // The developer's key is the one whose hash is the ID; its signature is the one that matters.
        let developer = proofs.filter { Array(SHA256.hash(data: $0.key).prefix(16)) == crxID }
        guard developer.contains(where: { Self.verify($0, message: message) }) else { throw Failure.unsigned }
        // And the store's: a developer-only signature means it didn't come from the store.
        let publisher = proofs.filter { Array(SHA256.hash(data: $0.key)) == publisherKeyHash }
        isStoreSigned = publisher.contains(where: { Self.verify($0, message: message) })
        self.id = id
        self.zip = archive
    }

    /// Chrome's ID alphabet: each hex digit of the key hash becomes a letter from a to p.
    static func extensionID(_ hash: [UInt8]) -> String {
        String(hash.flatMap { [$0 >> 4, $0 & 0x0F] }.map { Character(UnicodeScalar(UInt8(ascii: "a") + $0)) })
    }

    private static func verify(_ proof: (rsa: Bool, key: [UInt8], signature: [UInt8]), message: SHA256.Digest) -> Bool {
        if proof.rsa {
            guard let pkcs1 = rsaPublicKey(fromSPKI: proof.key),
                  let key = SecKeyCreateWithData(Data(pkcs1) as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil) else { return false }
            return SecKeyVerifySignature(key, .rsaSignatureDigestPKCS1v15SHA256, Data(message) as CFData, Data(proof.signature) as CFData, nil)
        }
        guard let key = try? P256.Signing.PublicKey(derRepresentation: proof.key),
              let signature = try? P256.Signing.ECDSASignature(derRepresentation: proof.signature) else { return false }
        return key.isValidSignature(signature, for: message)
    }

    /// Security wants the bare RSA key; the package carries it wrapped in a SubjectPublicKeyInfo.
    private static func rsaPublicKey(fromSPKI der: [UInt8]) -> [UInt8]? {
        var reader = DER(der)
        guard var spki = reader.read(tag: 0x30) else { return nil }
        guard spki.read(tag: 0x30) != nil, let bitString = spki.readValue(tag: 0x03), bitString.first == 0 else { return nil }
        return Array(bitString.dropFirst())
    }

    // MARK: Protobuf, just enough for the header

    private static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }

    private static func fields(_ bytes: [UInt8]) throws -> [(number: Int, value: [UInt8])] {
        var result: [(Int, [UInt8])] = []
        var index = 0
        func varint() throws -> UInt64 {
            var value: UInt64 = 0, shift: UInt64 = 0
            while true {
                guard index < bytes.count, shift < 64 else { throw Failure.malformed }
                let byte = bytes[index]
                index += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
        }
        while index < bytes.count {
            let key = try varint()
            switch key & 7 {
            case 0: _ = try varint()
            case 2:
                guard let length = Int(exactly: try varint()), length <= bytes.count - index else { throw Failure.malformed }
                result.append((Int(key >> 3), Array(bytes[index..<(index + length)])))
                index += length
            default: throw Failure.malformed
            }
        }
        return result
    }
}

/// Reads DER tag-length-value items in order.
nonisolated private struct DER {
    private var bytes: ArraySlice<UInt8>
    init(_ bytes: [UInt8]) { self.bytes = bytes[...] }
    private init(slice: ArraySlice<UInt8>) { bytes = slice }

    mutating func read(tag: UInt8) -> DER? { readValue(tag: tag).map { DER(slice: $0[...]) } }

    mutating func readValue(tag: UInt8) -> [UInt8]? {
        guard bytes.count >= 2, bytes.first == tag else { return nil }
        var index = bytes.startIndex + 1
        var length = Int(bytes[index])
        index += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, bytes.endIndex - index >= count else { return nil }
            length = 0
            for _ in 0..<count { length = length << 8 | Int(bytes[index]); index += 1 }
        }
        guard bytes.endIndex - index >= length else { return nil }
        let value = Array(bytes[index..<(index + length)])
        bytes = bytes[(index + length)...]
        return value
    }
}

/// The zip inside a package, unpacked by Zigzag itself rather than by a tool that writes first and is checked after.
/// Every entry is read from the archive's own index and checked before anything is written: a name that is absolute,
/// climbs out with `..` or has a backslash in it; a symbolic link, or any other entry that isn't a plain file or folder;
/// two entries for the same file; encryption, or a way of packing other than none and deflate; sizes that don't add
/// up. Any of these and nothing is unpacked at all. Files are then written only into the new folder, never over one
/// already there, and each one's bytes must match the size and checksum the index gives them.
nonisolated enum PackageZip {
    struct Entry: Equatable {
        /// The path inside the package, its parts checked.
        var path: [String]
        var isDirectory: Bool
        var method: UInt16
        var compressedSize: Int
        var size: Int
        var crc: UInt32
        var localHeader: Int
    }

    enum Failure: Error, Equatable {
        case malformed
        /// Packed in a way Zigzag doesn't read (encrypted, zip64, a method other than stored or deflate).
        case unsupported
        /// A name that would land outside the folder, or isn't a plain one.
        case unsafeName(String)
        /// A link, a device, or anything else that isn't a plain file or folder.
        case notAFile(String)
        case duplicate(String)
        case tooLarge
        /// Bytes that don't match what the index says of them.
        case damaged(String)
        /// Reading or unpacking took longer than the caller allowed.
        case timedOut
    }

    /// How much an archive may hold. Packages get room for a store-sized extension; Safari's export is a few text
    /// files and passes much tighter limits.
    struct Limits: Equatable {
        var maxEntries: Int
        var maxTotalSize: Int
        var maxEntrySize: Int
        var maxDeflateRatio: Int

        static let standard = Limits(maxEntries: PackageZip.maxEntries, maxTotalSize: PackageZip.maxTotalSize,
                                     maxEntrySize: PackageZip.maxEntrySize, maxDeflateRatio: PackageZip.maxDeflateRatio)
    }

    /// Far more than any extension: the largest in the store unpack to a few hundred megabytes.
    static let maxTotalSize = 2 << 30
    static let maxEntries = 65_000
    /// Per-file unpacked size cap, whatever the entry claims.
    static let maxEntrySize = 512 << 20
    /// Deflate expands at most about 1,032x; a larger claimed ratio is a lie and would make Zigzag reserve that much.
    static let maxDeflateRatio = 1_032

    /// The entries, from the archive's index, each checked.
    static func entries(_ data: Data, limits: Limits = .standard, deadline: Date? = nil) throws -> [Entry] {
        try data.withUnsafeBytes { try entries(in: $0, limits: limits, deadline: deadline) }
    }

    private static func entries(in bytes: UnsafeRawBufferPointer, limits: Limits, deadline: Date?) throws -> [Entry] {
        try checkDeadline(deadline)
        // The end-of-index record: 22 bytes and a comment of up to 64 KB, at the very end.
        guard bytes.count >= 22 else { throw Failure.malformed }
        var end = -1
        var at = bytes.count - 22
        let earliest = max(0, bytes.count - 22 - 0xFFFF)
        while at >= earliest {
            if uint32(bytes, at) == 0x0605_4B50, at + 22 + Int(uint16(bytes, at + 20)) == bytes.count { end = at; break }
            at -= 1
        }
        guard end >= 0 else { throw Failure.malformed }
        let count = Int(uint16(bytes, end + 10)), size = Int(uint32(bytes, end + 12)), offset = Int(uint32(bytes, end + 16))
        // One disk only, and no zip64, whose markers are these largest values.
        guard uint16(bytes, end + 4) == 0, uint16(bytes, end + 6) == 0, Int(uint16(bytes, end + 8)) == count else { throw Failure.unsupported }
        guard count != 0xFFFF, size != 0xFFFF_FFFF, offset != 0xFFFF_FFFF else { throw Failure.unsupported }
        guard count <= limits.maxEntries else { throw Failure.tooLarge }
        guard offset <= end, size <= end - offset else { throw Failure.malformed }

        var entries: [Entry] = []
        var seen = Set<String>()
        var total = 0
        var index = offset
        for _ in 0..<count {
            try checkDeadline(deadline)
            guard index + 46 <= offset + size, uint32(bytes, index) == 0x0201_4B50 else { throw Failure.malformed }
            let madeBy = uint16(bytes, index + 4) >> 8
            let flags = uint16(bytes, index + 8), method = uint16(bytes, index + 10)
            let crc = uint32(bytes, index + 16)
            let compressedSize = Int(uint32(bytes, index + 20)), entrySize = Int(uint32(bytes, index + 24))
            let nameLength = Int(uint16(bytes, index + 28)), extraLength = Int(uint16(bytes, index + 30))
            let commentLength = Int(uint16(bytes, index + 32))
            let external = uint32(bytes, index + 38), localHeader = Int(uint32(bytes, index + 42))
            let next = index + 46 + nameLength + extraLength + commentLength
            guard next <= offset + size else { throw Failure.malformed }
            let raw = Array(bytes[(index + 46)..<(index + 46 + nameLength)])
            let name = String(bytes: raw, encoding: .utf8) ?? String(bytes: raw, encoding: .isoLatin1) ?? ""
            index = next

            // Encrypted, or strongly encrypted.
            guard flags & 0x1 == 0, flags & 0x40 == 0 else { throw Failure.unsupported }
            guard method == 0 || method == 8 else { throw Failure.unsupported }
            guard compressedSize != 0xFFFF_FFFF, entrySize != 0xFFFF_FFFF, localHeader != 0xFFFF_FFFF else { throw Failure.unsupported }
            guard let path = safePath(name) else { throw Failure.unsafeName(name) }
            let isDirectory = name.hasSuffix("/")
            // Made on a Unix system, an entry says what it is: only plain files and folders are taken.
            if madeBy == 3 {
                let type = (external >> 16) & 0o170000
                if type != 0, type != (isDirectory ? 0o040000 : 0o100000) { throw Failure.notAFile(name) }
            }
            if isDirectory, entrySize != 0 { throw Failure.malformed }
            // The Mac's file system ignores case: two names that differ only in it are the same file.
            guard seen.insert(path.joined(separator: "/").lowercased()).inserted else { throw Failure.duplicate(name) }
            guard localHeader < offset, compressedSize <= offset - localHeader else { throw Failure.malformed }
            if method == 0, compressedSize != entrySize { throw Failure.damaged(name) }
            guard entrySize <= limits.maxEntrySize else { throw Failure.tooLarge }
            if method == 8, entrySize / limits.maxDeflateRatio > compressedSize { throw Failure.damaged(name) }
            total += entrySize
            guard total <= limits.maxTotalSize else { throw Failure.tooLarge }
            entries.append(Entry(path: path, isDirectory: isDirectory, method: method, compressedSize: compressedSize,
                                 size: entrySize, crc: crc, localHeader: localHeader))
        }
        // No file is also the folder of another entry.
        let files = Set(entries.filter { !$0.isDirectory }.map { $0.path.joined(separator: "/").lowercased() })
        for entry in entries where entry.path.count > 1 {
            for depth in 1..<entry.path.count where files.contains(entry.path.prefix(depth).joined(separator: "/").lowercased()) {
                throw Failure.duplicate(entry.path.joined(separator: "/"))
            }
        }
        return entries
    }

    /// The parts of a name that stays inside the folder, or nil: no absolute name, no `.`, `..` or empty part, no
    /// backslash (a separator elsewhere), no control characters.
    static func safePath(_ name: String) -> [String]? {
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"),
              !name.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return nil }
        var parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if name.hasSuffix("/") { parts.removeLast() }
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        return parts
    }

    /// Unpacks every entry into `folder`, which must be new or empty. Throws at the first entry that isn't right, with
    /// nothing written if the index itself isn't; the caller removes the folder.
    static func unpack(_ data: Data, into folder: URL, limits: Limits = .standard, deadline: Date? = nil) throws {
        try data.withUnsafeBytes { bytes in
            let entries = try entries(in: bytes, limits: limits, deadline: deadline)
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            guard try fileManager.contentsOfDirectory(atPath: folder.path).isEmpty else { throw Failure.malformed }
            for entry in entries {
                try autoreleasepool {
                    try checkDeadline(deadline)
                    let url = entry.path.reduce(folder) { $0.appendingPathComponent($1, isDirectory: false) }
                    if entry.isDirectory {
                        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
                        return
                    }
                    try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try write(entry, in: bytes, to: url, deadline: deadline)
                }
            }
        }
    }

    /// An entry's bytes, checked against its size and checksum. Only what really inflates is held, never the size
    /// the index claims.
    static func content(of entry: Entry, in data: Data, deadline: Date? = nil) throws -> [UInt8] {
        try data.withUnsafeBytes { bytes in
            var content: [UInt8] = []
            var crc: UInt32 = 0xFFFF_FFFF
            try read(entry, in: bytes, deadline: deadline) { piece in
                content.append(contentsOf: piece)
                crc = crc32(crc, piece)
            }
            guard crc ^ 0xFFFF_FFFF == entry.crc else { throw Failure.damaged(entry.path.joined(separator: "/")) }
            return content
        }
    }

    /// Writes an entry a piece at a time, never over something already there, so nothing written can be made to
    /// land through another entry.
    private static func write(_ entry: Entry, in bytes: UnsafeRawBufferPointer, to url: URL, deadline: Date?) throws {
        let name = entry.path.joined(separator: "/")
        let file = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o666)
        guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(file) }
        var crc: UInt32 = 0xFFFF_FFFF
        try read(entry, in: bytes, deadline: deadline) { piece in
            crc = crc32(crc, piece)
            var offset = 0
            while offset < piece.count {
                let written = Darwin.write(file, piece.baseAddress! + offset, piece.count - offset)
                guard written > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                offset += written
            }
        }
        guard crc ^ 0xFFFF_FFFF == entry.crc else { throw Failure.damaged(name) }
    }

    /// Hands an entry's unpacked bytes to `take` a piece at a time; throws if they come to more or less than its size.
    private static func read(_ entry: Entry, in bytes: UnsafeRawBufferPointer, deadline: Date?,
                             _ take: (UnsafeRawBufferPointer) throws -> Void) throws {
        try checkDeadline(deadline)
        let name = entry.path.joined(separator: "/")
        let header = entry.localHeader
        guard header + 30 <= bytes.count, uint32(bytes, header) == 0x0403_4B50 else { throw Failure.malformed }
        let start = header + 30 + Int(uint16(bytes, header + 26)) + Int(uint16(bytes, header + 28))
        guard start <= bytes.count, entry.compressedSize <= bytes.count - start else { throw Failure.malformed }
        let packed = UnsafeRawBufferPointer(rebasing: bytes[start..<(start + entry.compressedSize)])
        if entry.method == 0 {
            var offset = 0
            while offset < packed.count {
                try checkDeadline(deadline)
                let end = min(offset + chunkSize, packed.count)
                try take(UnsafeRawBufferPointer(rebasing: packed[offset..<end]))
                offset = end
            }
            return
        }
        guard entry.size > 0 else { return }
        guard !packed.isEmpty else { throw Failure.damaged(name) }
        try inflate(packed, size: entry.size, name: name, deadline: deadline, take)
    }

    private static let chunkSize = 64 << 10

    /// Raw deflate, a chunk at a time: exactly `size` bytes or it throws.
    private static func inflate(_ packed: UnsafeRawBufferPointer, size: Int, name: String, deadline: Date?,
                                _ take: (UnsafeRawBufferPointer) throws -> Void) throws {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw Failure.damaged(name) }
        defer { compression_stream_destroy(stream) }
        let chunk = UnsafeMutableRawBufferPointer.allocate(byteCount: chunkSize, alignment: 1)
        defer { chunk.deallocate() }
        stream.pointee.src_ptr = packed.baseAddress!.assumingMemoryBound(to: UInt8.self)
        stream.pointee.src_size = packed.count
        var total = 0
        while true {
            try checkDeadline(deadline)
            stream.pointee.dst_ptr = chunk.baseAddress!.assumingMemoryBound(to: UInt8.self)
            stream.pointee.dst_size = chunkSize
            let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
            let produced = chunkSize - stream.pointee.dst_size
            total += produced
            guard status != COMPRESSION_STATUS_ERROR, total <= size else { throw Failure.damaged(name) }
            if produced > 0 { try take(UnsafeRawBufferPointer(rebasing: chunk[0..<produced])) }
            if status == COMPRESSION_STATUS_END { break }
            // Out of input with the stream unfinished: cut short.
            guard produced > 0 else { throw Failure.damaged(name) }
        }
        guard total == size else { throw Failure.damaged(name) }
    }

    private static let crcTable: [UInt32] = (0..<256).map { value -> UInt32 in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
        return crc
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        bytes.withUnsafeBytes { crc32(0xFFFF_FFFF, $0) } ^ 0xFFFF_FFFF
    }

    /// Carries a running checksum over more bytes.
    private static func crc32(_ start: UInt32, _ bytes: UnsafeRawBufferPointer) -> UInt32 {
        var crc = start
        crcTable.withUnsafeBufferPointer { table in
            for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
        return crc
    }

    private static func checkDeadline(_ deadline: Date?) throws {
        if let deadline, Date() >= deadline { throw Failure.timedOut }
    }

    private static func uint16(_ bytes: UnsafeRawBufferPointer, _ at: Int) -> UInt16 { UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8 }
    private static func uint32(_ bytes: UnsafeRawBufferPointer, _ at: Int) -> UInt32 {
        UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
    }
}
