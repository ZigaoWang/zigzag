import Foundation
import Testing
@testable import Zigzag

/// The DER reader behind Firefox's key4.db and logins.json: files on disk that may be cut short or damaged.
struct FirefoxDERTests {
    /// One DER value with a short or one-byte long-form length, as NSS writes them.
    private func der(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        [tag] + (content.count < 0x80 ? [UInt8(content.count)] : [0x81, UInt8(content.count)]) + content
    }

    @Test func aValueCutShortIsRefused() {
        #expect(NSSDER.parse(Data()) == nil)
        #expect(NSSDER.parse(Data([0x30])) == nil)
        // Says five bytes, has one.
        #expect(NSSDER.parse(Data([0x04, 0x05, 0x01])) == nil)
        // A long-form length whose own bytes are missing.
        #expect(NSSDER.parse(Data([0x04, 0x82, 0x01])) == nil)
    }

    @Test func aSequenceKeepsItsChildrenAndStopsAtADamagedOne() throws {
        let whole = try #require(NSSDER.parse(Data([0x30, 0x08, 0x02, 0x01, 0x2A, 0x06, 0x03, 0x2A, 0x86, 0x48])))
        #expect(whole.children.map(\.tag) == [0x02, 0x06])
        #expect(whole.children.first?.integer == 42)
        #expect(whole.children.last?.oid == "1.2.840")
        // The second child says it is longer than the sequence that holds it.
        let damaged = try #require(NSSDER.parse(Data([0x30, 0x06, 0x02, 0x01, 0x2A, 0x04, 0x09, 0x01])))
        #expect(damaged.children.map(\.tag) == [0x02])
    }

    @Test func aKeyShapedLikeNSSStillReadsToTheBottom() throws {
        // key4.db's PBES2 blob: (algorithm (pbes2, (pbkdf2 (salt, iterations, key length, hmac)), (aes-256-cbc, iv)), ciphertext).
        let salt = [UInt8](repeating: 0xA5, count: 32), iv = [UInt8](repeating: 0x5A, count: 14)
        let hmac = der(0x30, der(0x06, [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x02, 0x09]) + [0x05, 0x00])
        let kdf = der(0x30, der(0x06, [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x05, 0x0C])
                      + der(0x30, der(0x04, salt) + der(0x02, [0x27, 0x10]) + der(0x02, [0x20]) + hmac))
        let cipher = der(0x30, der(0x06, [0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x01, 0x2A]) + der(0x04, iv))
        let algorithm = der(0x30, der(0x06, [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x05, 0x0D]) + der(0x30, kdf + cipher))
        let root = try #require(NSSDER.parse(Data(der(0x30, algorithm + der(0x04, [UInt8](repeating: 1, count: 16))))))

        #expect(root.children.count == 2)
        #expect(root.children[0].children.first?.oid == "1.2.840.113549.1.5.13")
        let params = try #require(root.children[0].children.last)
        let kdfParams = try #require(params.children.first?.children.last)
        #expect(kdfParams.children.first?.bytes == Data(salt))
        #expect(kdfParams.children.dropFirst().first?.integer == 10_000)
        #expect(params.children.last?.children.first?.oid == "2.16.840.1.101.3.4.1.42")
        #expect(params.children.last?.children.last?.bytes == Data(iv))
        #expect(root.children[1].bytes?.count == 16)
    }

    @Test func nestingWithoutEndStopsInsteadOfRunningTheStackOut() throws {
        // 100,000 sequences, each holding the next: every header says "the rest of the file is mine".
        let levels = 100_000
        var data = Data(capacity: levels * 6)
        for level in 1...levels {
            let rest = UInt32((levels - level) * 6)
            data.append(contentsOf: [0x30, 0x84, UInt8(rest >> 24), UInt8(rest >> 16 & 0xFF), UInt8(rest >> 8 & 0xFF), UInt8(rest & 0xFF)])
        }
        var node = try #require(NSSDER.parse(data))
        var depth = 0
        while let child = node.children.first { node = child; depth += 1 }
        #expect(depth < 64)
    }
}
