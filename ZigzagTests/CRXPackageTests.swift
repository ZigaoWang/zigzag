import CryptoKit
import Foundation
import Testing
@testable import Zigzag

/// A real Chrome Web Store package (Custom Progress Bar for YouTube), used to check that only an intact,
/// correctly signed package for the expected extension is accepted.
struct CRXPackageTests {
    /// The real package is a third-party extension, kept out of the public repository; the tests that need it
    /// run only where it's present.
    nonisolated static var hasFixture: Bool { Bundle(for: Marker.self).url(forResource: "custom-progress-bar", withExtension: "crx") != nil }

    static let id = "nbkomboflhdlliegkaiepilnfmophgfg"

    static var fixture: Data {
        get throws {
            let url = try #require(Bundle(for: Marker.self).url(forResource: "custom-progress-bar", withExtension: "crx"))
            return try Data(contentsOf: url)
        }
    }

    @Test(.enabled(if: hasFixture)) func acceptsTheRealPackage() throws {
        let package = try CRXPackage(Self.fixture, expectedID: Self.id)
        #expect(package.id == Self.id)
        #expect(package.zip.prefix(2) == Data("PK".utf8))
    }

    @Test(.enabled(if: hasFixture)) func refusesAPackageForAnotherExtension() throws {
        #expect(throws: CRXPackage.Failure.wrongExtension) {
            try CRXPackage(Self.fixture, expectedID: "aeblfdkhhhdcdjpifhhbdiojplfjncoa")
        }
    }

    @Test(.enabled(if: hasFixture)) func refusesATamperedPackage() throws {
        var data = try Self.fixture
        // Flip one byte near the end of the zip: the signature no longer covers what we'd unpack.
        let index = data.count - 100
        data[index] ^= 0xFF
        #expect(throws: CRXPackage.Failure.unsigned) {
            try CRXPackage(data, expectedID: Self.id)
        }
    }

    // MARK: The store's own signature

    /// A package signed by the developer and optionally a stand-in store key.
    static func signed(by developer: P256.Signing.PrivateKey, publisher: P256.Signing.PrivateKey?, publisherSignsSomethingElse: Bool = false,
                       archive: Data = Data("PK\u{3}\u{4} the zip".utf8)) throws -> (data: Data, id: String) {
        func varint(_ value: Int) -> [UInt8] {
            var value = UInt64(value), out: [UInt8] = []
            while value >= 0x80 { out.append(UInt8(value & 0x7F) | 0x80); value >>= 7 }
            return out + [UInt8(value)]
        }
        func field(_ number: Int, _ bytes: [UInt8]) -> [UInt8] { varint(number << 3 | 2) + varint(bytes.count) + bytes }
        let developerKey = [UInt8](developer.publicKey.derRepresentation)
        let crxID = Array(SHA256.hash(data: developerKey).prefix(16))
        let signedData = field(1, crxID)
        var message = Data("CRX3 SignedData".utf8) + Data([0])
        var length = UInt32(signedData.count).littleEndian
        message.append(Data(bytes: &length, count: 4))
        message.append(contentsOf: signedData)
        message.append(archive)
        func proof(_ key: P256.Signing.PrivateKey, over signed: Data) throws -> [UInt8] {
            field(3, field(1, [UInt8](key.publicKey.derRepresentation)) + field(2, [UInt8](try key.signature(for: signed).derRepresentation)))
        }
        var header = try proof(developer, over: message)
        if let publisher { header += try proof(publisher, over: publisherSignsSomethingElse ? message + Data([1]) : message) }
        header += field(10000, signedData)
        var bytes: [UInt8] = Array("Cr24".utf8) + [3, 0, 0, 0]
        var headerLength = UInt32(header.count).littleEndian
        bytes += withUnsafeBytes(of: &headerLength) { Array($0) }
        return (Data(bytes + header) + archive, CRXPackage.extensionID(crxID))
    }

    @Test func takesAPackageOnlyWithTheStoresSignatureToo() throws {
        let developer = P256.Signing.PrivateKey(), store = P256.Signing.PrivateKey()
        let storeHash = Array(SHA256.hash(data: store.publicKey.derRepresentation))
        let both = try Self.signed(by: developer, publisher: store)
        #expect(try CRXPackage(both.data, expectedID: both.id, publisherKeyHash: storeHash).id == both.id)
        // Developer signature only.
        let alone = try Self.signed(by: developer, publisher: nil)
        #expect(throws: CRXPackage.Failure.notFromStore) { try CRXPackage(alone.data, expectedID: alone.id, publisherKeyHash: storeHash) }
        // Store key, but the signature covers something else.
        let wrong = try Self.signed(by: developer, publisher: store, publisherSignsSomethingElse: true)
        #expect(throws: CRXPackage.Failure.notFromStore) { try CRXPackage(wrong.data, expectedID: wrong.id, publisherKeyHash: storeHash) }
        // A key other than the store's.
        let other = try Self.signed(by: developer, publisher: P256.Signing.PrivateKey())
        #expect(throws: CRXPackage.Failure.notFromStore) { try CRXPackage(other.data, expectedID: other.id, publisherKeyHash: storeHash) }
        // Defaults to the Chrome Web Store key.
        #expect(throws: CRXPackage.Failure.notFromStore) { try CRXPackage(both.data, expectedID: both.id) }
        #expect(CRXPackage.webStoreKeyHash.map { String(format: "%02x", $0) }.joined() == "61f7f2a6bfcf74cd0bc1fe2497cc9b04254c658f79f2145392867ea8366367cf")
    }

    /// A .crx from a file: the developer's signature alone names and covers it, as in Chrome; the store's is noted.
    @Test func aFileIsCheckedByItsDevelopersKeyAlone() throws {
        let developer = P256.Signing.PrivateKey(), store = P256.Signing.PrivateKey()
        let storeHash = Array(SHA256.hash(data: store.publicKey.derRepresentation))
        let alone = try Self.signed(by: developer, publisher: nil)
        let package = try CRXPackage(file: alone.data, publisherKeyHash: storeHash)
        #expect(package.id == alone.id)
        #expect(package.id == CRXPackage.extensionID(Array(SHA256.hash(data: developer.publicKey.derRepresentation).prefix(16))))
        #expect(!package.isStoreSigned)
        let both = try Self.signed(by: developer, publisher: store)
        #expect(try CRXPackage(file: both.data, publisherKeyHash: storeHash).isStoreSigned)
        // One byte of the zip changed: the developer's signature no longer covers it.
        var tampered = alone.data
        tampered[tampered.count - 3] ^= 0xFF
        #expect(throws: CRXPackage.Failure.unsigned) { try CRXPackage(file: tampered, publisherKeyHash: storeHash) }
        // CRX2 is named, not just refused.
        let crx2 = Data(Array("Cr24".utf8) + [2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) + Data("PK".utf8)
        #expect(throws: CRXPackage.Failure.crx2) { try CRXPackage(file: crx2) }
        #expect(throws: CRXPackage.Failure.notCRX3) { try CRXPackage(file: Data("PK\u{3}\u{4} just a zip".utf8)) }
    }

    @Test func refusesAHeaderWithAnImpossibleLength() {
        // Field 2, length-delimited, with a length of 2^63 - 1: must be refused, never overflow.
        let header: [UInt8] = [0x12, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F]
        var bytes: [UInt8] = Array("Cr24".utf8) + [3, 0, 0, 0, UInt8(header.count), 0, 0, 0] + header
        bytes += [0x50, 0x4B]
        #expect(throws: CRXPackage.Failure.malformed) {
            try CRXPackage(Data(bytes), expectedID: Self.id)
        }
    }

    @Test func refusesSomethingThatIsntAPackage() {
        #expect(throws: CRXPackage.Failure.notCRX3) {
            try CRXPackage(Data("PK\u{3}\u{4} just a zip".utf8), expectedID: Self.id)
        }
    }

    @Test(.enabled(if: hasFixture)) func refusesATruncatedHeader() throws {
        let data = try Self.fixture.prefix(40)
        #expect(throws: CRXPackage.Failure.self) {
            try CRXPackage(Data(data), expectedID: Self.id)
        }
    }

    @Test func comparesChromeVersions() {
        #expect(ExtensionStore.isVersion("2026.1021.1354", newerThan: "2026.1015.900"))
        #expect(ExtensionStore.isVersion("1.10", newerThan: "1.9"))
        #expect(ExtensionStore.isVersion("1.0.1", newerThan: "1.0"))
        #expect(!ExtensionStore.isVersion("1.0", newerThan: "1.0.0"))
        #expect(!ExtensionStore.isVersion("8.12.42.36", newerThan: "8.12.42.36"))
    }

    @Test func readsTheStoresUpdateCheck() {
        let app = { (check: String) in #"<gupdate><app appid="x" status="ok">"# + check + "</app></gupdate>" }
        #expect(ExtensionStore.latestVersion(inUpdateCheck: app(#"<updatecheck codebase="https://a/b.crx" status="ok" version="5.18.1"/>"#), current: "5.0") == "5.18.1")
        #expect(ExtensionStore.latestVersion(inUpdateCheck: app(#"<updatecheck _esbAllowlist="true" status="noupdate"/>"#), current: "5.18.1") == "5.18.1")
        // An extension the store no longer lists has no update check at all.
        #expect(ExtensionStore.latestVersion(inUpdateCheck: #"<gupdate><app appid="x" status="error-unknownApplication"/></gupdate>"#, current: "1.0") == nil)
        #expect(ExtensionStore.latestVersion(inUpdateCheck: app(#"<updatecheck status="error-internal"/>"#), current: "1.0") == nil)
    }

    @Test func checkForUpdatesSaysWhatHappened() {
        func check(_ outcomes: [ExtensionStore.UpdateOutcome]) -> ExtensionStore.UpdateCheck {
            var check = ExtensionStore.UpdateCheck()
            for (i, outcome) in outcomes.enumerated() { check.add(outcome, for: "id\(i)") }
            return check
        }
        #expect(check([]).summary == "No extensions from the Chrome Web Store to check.")
        #expect(check([.upToDate, .upToDate]).summary == "All extensions are up to date.")
        #expect(check([.updated, .upToDate]).summary == "Updated 1 extension.")
        #expect(check([.updated, .updated]).summary == "Updated 2 extensions.")
        #expect(check([.waitingForApproval]).summary == "1 update needs your approval.")
        #expect(check([.waitingForApproval, .upToDate, .waitingForApproval]).waiting == ["id0", "id2"])
        #expect(check([.failed]).summary == "Couldn’t check 1 extension.")
        #expect(check([.updated, .waitingForApproval, .waitingForApproval, .failed, .failed]).summary
            == "Updated 1 extension. 2 updates need your approval. Couldn’t check 2 extensions.")
    }

    /// A check that reached nothing, or left out an extension in use, is tried again in an hour, not tomorrow.
    @Test func aCheckThatReachedNothingIsTriedAgainInAnHour() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000), hour = 3600.0
        func isDue(_ outcomes: [ExtensionStore.UpdateOutcome], leftOut: Int = 0, after hours: Double) -> Bool {
            var check = ExtensionStore.UpdateCheck()
            for (i, outcome) in outcomes.enumerated() { check.add(outcome, for: "id\(i)") }
            return ExtensionStore.isCheckDue(last: ExtensionStore.checkedAt(check, leftOut: leftOut, now: now), now: now.addingTimeInterval(hours * hour))
        }
        #expect(!isDue([.upToDate, .failed], after: 23))
        #expect(isDue([.upToDate, .failed], after: 24.1))
        #expect(!isDue([], after: 2))
        #expect(!isDue([.failed, .failed], after: 0.9))
        #expect(isDue([.failed, .failed], after: 1.1))
        #expect(isDue([.updated], leftOut: 1, after: 1.1))
        // The clock was set back since.
        #expect(ExtensionStore.isCheckDue(last: now.addingTimeInterval(48 * hour), now: now))
    }
}

private final class Marker {}

/// Installing a .crx from a file (Install from File…, a drop on Settings › Extensions, or opening it with Zigzag).
@MainActor
@Suite(.serialized)
struct CRXFileInstallTests {
    private final class Workspace {
        let folder: URL
        let profile: Profile

        init() throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-crx-install-\(UUID().uuidString)")
            let root = folder.appendingPathComponent("Extensions", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            profile = Profile(id: UUID())
            ExtensionStore.rootOverride = root
            ExtensionStore.forgetWhatWasRead()
        }

        func cleanUp() {
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }
    }

    private static let developer = P256.Signing.PrivateKey()
    private static let store = P256.Signing.PrivateKey()
    private static var storeHash: [UInt8] { Array(SHA256.hash(data: store.publicKey.derRepresentation)) }

    /// A Chrome package of a small MV3 extension at `version`, signed by the test developer.
    private static func crx(_ version: String, storeSigned: Bool = false) throws -> (data: Data, id: String) {
        let manifest: [String: Any] = ["manifest_version": 3, "name": "Test", "version": version]
        return try CRXPackageTests.signed(by: developer, publisher: storeSigned ? store : nil, archive: try XPIArchive.xpi(manifest))
    }

    @available(macOS 15.4, *)
    private static func prepared(_ data: Data) async throws -> ExtensionStore.PreparedInstall {
        switch await ExtensionStore.prepareInstallCRX(data: data, publisherKeyHash: storeHash) {
        case .success(let prepared): return prepared
        case .failure(let error): throw error
        }
    }

    @Test func anUpdateWaitsIfTheExtensionWasOpenedOrReplacedDuringTheDownload() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try Workspace()
        defer { work.cleanUp() }
        let id = CRXPackageTests.id
        let original = ExtensionStore.Package(version: "1.0")
        let download = work.folder.appendingPathComponent("download", isDirectory: true)
        let installed = ExtensionStore.folder(for: id).appendingPathComponent("versions/2.0")
        func stage(_ folder: URL, version: String, permissions: [String]) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let manifest = try XPIArchive.json(["manifest_version": 3, "name": "Test", "version": version, "permissions": permissions])
            try manifest.write(to: folder.appendingPathComponent("manifest.json"))
        }
        func finish(with current: ExtensionStore.Package?, inUse: Bool) async throws {
            if let current { ExtensionStore.save(current, for: id) }
            try stage(download, version: "2.0", permissions: ["tabs"])
            let result = await ExtensionStore.finishUpdate((download, "2.0"), for: id, replacing: original, inUse: inUse)
            #expect(result == nil)
            #expect(ExtensionStore.package(id) == current)
            #expect(!FileManager.default.fileExists(atPath: download.path))
            #expect(!FileManager.default.fileExists(atPath: installed.path))
        }
        // Removed, opened, updated elsewhere, or replaced from a file under the same ID and version.
        try await finish(with: nil, inUse: false)
        try await finish(with: original, inUse: true)
        try await finish(with: .init(version: "3.0"), inUse: false)
        try await finish(with: .init(version: "1.0", fromFile: true), inUse: false)

        // Once idle, the same download reaches the ordinary permission check.
        ExtensionStore.save(original, for: id)
        try stage(ExtensionStore.folder(for: id).appendingPathComponent("versions/1.0"), version: "1.0", permissions: [])
        try stage(download, version: "2.0", permissions: ["tabs"])
        let result = await ExtensionStore.finishUpdate((download, "2.0"), for: id, replacing: original, inUse: false)
        #expect(result == .waitingForApproval)
        #expect(ExtensionStore.package(id)?.pendingVersion == "2.0")
    }

    @Test func launchNeverActivatesAMissingOrMorePrivilegedWorkerUpdate() throws {
        let work = try Workspace()
        defer { work.cleanUp() }
        let id = CRXPackageTests.id
        func stage(_ version: String, permissions: [String]) throws {
            let folder = ExtensionStore.folder(for: id).appendingPathComponent("versions/\(version)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let manifest = try XPIArchive.json(["manifest_version": 3, "name": "Test", "version": version, "permissions": permissions])
            try manifest.write(to: folder.appendingPathComponent("manifest.json"))
        }
        try stage("1.0", permissions: [])
        try stage("2.0", permissions: ["tabs"])
        for version in ["2.0", "3.0", "../2.0"] {
            var record = ExtensionStore.Package(version: "1.0")
            record.nextLaunchVersion = version
            ExtensionStore.save(record, for: id)
            ExtensionStore.activateWorkerUpdates()
            #expect(ExtensionStore.package(id)?.version == "1.0")
            #expect(ExtensionStore.package(id)?.nextLaunchVersion == nil)
            #expect(ExtensionStore.packageDirectory(for: id) != nil)
        }
    }

    @Test func aCRXFileInstallsUnderItsKeysIDAndIsntUpdatedFromTheStore() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try Workspace()
        defer { work.cleanUp() }
        let file = try Self.crx("1.0")
        let prepared = try await Self.prepared(file.data)
        #expect(prepared.id == file.id)
        #expect(prepared.fromFile && !prepared.isStoreSigned)
        let content = ExtensionSheet.content(for: prepared, installedVersion: nil)
        #expect(!content.returnConfirms)
        #expect(content.note == "This file isn’t from the Chrome Web Store. Add it only if you trust where it came from. Zigzag won’t update it.")
        guard case .success = await ExtensionStore.finishInstall(prepared, in: work.profile) else {
            Issue.record("the file didn't install")
            return
        }
        #expect(ExtensionStore.package(file.id)?.fromFile == true)
        #expect(SettingsView.packageKindDetail(file.id) == ["From a file"])
        #expect(ExtensionStore.updateCandidates([file.id]).isEmpty)
        #expect(await ExtensionStore.updateIfNewer(file.id) == .upToDate)
    }

    @Test func aBrokenOrTamperedCRXFileIsRefusedAndSaysWhy() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try Workspace()
        defer { work.cleanUp() }
        var tampered = try Self.crx("1.0").data
        tampered[tampered.count - 30] ^= 0xFF
        let crx2 = Data(Array("Cr24".utf8) + [2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        let cases: [(Data, ExtensionStore.InstallError)] = [(tampered, .tampered), (crx2, .oldCRX), (Data("not a package".utf8), .notCRX)]
        for (data, expected) in cases {
            switch await ExtensionStore.prepareInstallCRX(data: data, publisherKeyHash: Self.storeHash) {
            case .success: Issue.record("\(expected) installed")
            case .failure(let error):
                #expect(error == expected)
                #expect(!error.message.isEmpty)
            }
        }
        #expect(ExtensionStore.packageIDs.isEmpty)
    }

    @Test func anOlderFileOverAStoreInstallSaysSoAndLeavesTheStore() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try Workspace()
        defer { work.cleanUp() }
        // The store's 2.0 is installed under the same ID.
        let newer = try await Self.prepared(try Self.crx("2.0", storeSigned: true).data)
        var fromStore = newer
        fromStore.fromFile = false
        guard case .success = await ExtensionStore.finishInstall(fromStore, in: work.profile) else {
            Issue.record("the store's version didn't install")
            return
        }
        #expect(ExtensionStore.updateCandidates([newer.id]) == [newer.id])

        let older = try await Self.prepared(try Self.crx("1.0", storeSigned: true).data)
        #expect(older.id == newer.id && older.isStoreSigned)
        let content = ExtensionSheet.content(for: older, installedVersion: ExtensionStore.package(older.id)?.version)
        #expect(content.note == "Added from a file, so Zigzag won’t update it from the Chrome Web Store. It replaces the version installed now: 2.0 → 1.0.")
        #expect(!content.returnConfirms)
        guard case .success = await ExtensionStore.finishInstall(older, in: work.profile) else {
            Issue.record("the file didn't replace it")
            return
        }
        #expect(ExtensionStore.package(older.id)?.version == "1.0")
        #expect(ExtensionStore.package(older.id)?.fromFile == true)
        #expect(ExtensionStore.updateCandidates([older.id]).isEmpty)
        // Installed from the store again, it's the store's once more.
        var again = try await Self.prepared(try Self.crx("2.0", storeSigned: true).data)
        again.fromFile = false
        _ = await ExtensionStore.finishInstall(again, in: work.profile)
        #expect(ExtensionStore.package(again.id)?.fromFile == nil)
    }

    /// A .crx or a picked .xpi stays on this Mac for sync, as a folder does; the store's packages don't.
    @Test func aFileInstallStaysOnThisMacForSync() async throws {
        guard #available(macOS 15.4, *) else { return }
        let work = try Workspace()
        defer { work.cleanUp() }
        let file = try await Self.prepared(try Self.crx("1.0").data)
        _ = await ExtensionStore.finishInstall(file, in: work.profile)
        #expect(ExtensionStore.staysOnThisMac(file.id))
        var store = try await Self.prepared(try Self.crx("1.1", storeSigned: true).data)
        store.fromFile = false
        _ = await ExtensionStore.finishInstall(store, in: work.profile)
        #expect(!ExtensionStore.staysOnThisMac(store.id))

        let xpi = try XPIArchive.xpi(XPIArchive.manifest("picked@example.com", "1.0"))
        let url = work.folder.appendingPathComponent("picked.xpi")
        try xpi.write(to: url)
        guard case .success(let picked) = await ExtensionStore.prepareInstallXPI(at: url) else {
            Issue.record("the .xpi didn't prepare"); return
        }
        // Its sheet says what it is, and nothing about the Chrome Web Store.
        let sheet = ExtensionSheet.content(for: picked, installedVersion: nil)
        #expect(sheet.subtitle == "Firefox extension, version 1.0" && sheet.note == nil && !sheet.returnConfirms)
        #expect(ExtensionSheet.content(for: picked, installedVersion: "0.9").note == "It replaces the version installed now: 0.9 → 1.0.")
        _ = await ExtensionStore.finishInstall(picked, in: work.profile)
        #expect(ExtensionStore.staysOnThisMac(picked.id))
        #expect(SettingsView.packageKindDetail(picked.id) == ["Firefox"])
        guard case .success(let fromAMO) = await ExtensionStore.prepareInstallXPI(data: try XPIArchive.xpi(XPIArchive.manifest("amo@example.com", "1.0")),
                                                                                 storeID: "amo@example.com") else {
            Issue.record("the store's .xpi didn't prepare"); return
        }
        _ = await ExtensionStore.finishInstall(fromAMO, in: work.profile)
        #expect(!ExtensionStore.staysOnThisMac(fromAMO.id))
    }

    @Test func aCRXOpenedWithZigzagGoesToItsInstallSheet() {
        #expect(AppDelegate.documentRoute(URL(fileURLWithPath: "/tmp/my-extension.crx")) == .installExtension)
        #expect(AppDelegate.documentRoute(URL(fileURLWithPath: "/tmp/OLD.CRX")) == .installExtension)
        #expect(AppDelegate.documentRoute(URL(string: "https://example.com/a.crx")!) == .page)
        #expect(ExtensionFilePicker.isPackage(URL(fileURLWithPath: "/tmp/a.crx")))
        #expect(ExtensionFilePicker.isPackage(URL(fileURLWithPath: "/tmp/a.xpi")))
        #expect(!ExtensionFilePicker.isPackage(URL(fileURLWithPath: "/tmp/a.zip")))
    }
}
