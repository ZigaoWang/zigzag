import Foundation
import Testing
@testable import Zigzag

/// Zigzag › Install Command Line Tool… (#214): a link into the app, made only where nothing else is.
@MainActor
struct CommandLineToolTests {
    private func place() -> (binary: URL, folder: URL) {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cli-" + UUID().uuidString, isDirectory: true)
        let helpers = root.appendingPathComponent("Zigzag.app/Contents/Helpers", isDirectory: true)
        try? FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        let binary = helpers.appendingPathComponent("zigzag")
        FileManager.default.createFile(atPath: binary.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        return (binary, root.appendingPathComponent("home/.local/bin", isDirectory: true))
    }

    @Test func linksTheCommandIntoTheFolder() throws {
        let (binary, folder) = place()
        #expect(CommandLineTool.install(binary: binary, in: folder, name: "zigzag", appInPlace: true) == .installed)
        let link = folder.appendingPathComponent("zigzag").path
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link) == binary.path)
        // Again: nothing changes.
        #expect(CommandLineTool.install(binary: binary, in: folder, name: "zigzag", appInPlace: true) == .installed)
    }

    /// A link to a Zigzag that has since moved follows the one asking.
    @Test func aLinkToAnotherZigzagIsReplaced() throws {
        let (binary, folder) = place()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = folder.appendingPathComponent("zigzag")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/Volumes/Zigzag/Zigzag.app/Contents/Helpers/zigzag")
        #expect(CommandLineTool.install(binary: binary, in: folder, name: "zigzag", appInPlace: true) == .installed)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == binary.path)
    }

    @Test func somethingElseThereIsLeftAlone() throws {
        let (binary, folder) = place()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = folder.appendingPathComponent("zigzag")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/usr/bin/true")
        #expect(CommandLineTool.install(binary: binary, in: folder, name: "zigzag", appInPlace: true) == .somethingElseThere)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "/usr/bin/true")
        let file = folder.appendingPathComponent("zigzag-dev")
        FileManager.default.createFile(atPath: file.path, contents: Data("mine".utf8))
        #expect(CommandLineTool.install(binary: binary, in: folder, name: "zigzag-dev", appInPlace: true) == .somethingElseThere)
        #expect(FileManager.default.contents(atPath: file.path) == Data("mine".utf8))
    }

    /// From the disk image or a translocated copy the link would break, so none is made.
    @Test func notFromTheDiskImage() {
        let (binary, folder) = place()
        #expect(CommandLineTool.install(binary: binary, in: folder, name: "zigzag", appInPlace: false) == .appNotInPlace)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("zigzag").path))
        #expect(CommandLineTool.install(binary: folder.appendingPathComponent("missing"), in: folder, name: "zigzag", appInPlace: true)
                != .installed)
    }

    /// A copy without the command says so in a sentence of its own, translated whole, not with English inside (#878).
    @Test func aMissingCommandIsSaidInItsOwnWords() throws {
        let (_, folder) = place()
        #expect(CommandLineTool.install(binary: folder.appendingPathComponent("missing"), in: folder, name: "zigzag", appInPlace: true)
                == .commandMissing)
        let key = "This copy of Zigzag doesn’t have the zigzag command. Download Zigzag again, then try once more."
        #expect(CommandLineTool.message(.commandMissing) == key)
        let japanese = try #require(Bundle.main.path(forResource: "ja", ofType: "lproj").flatMap(Bundle.init(path:)))
        #expect(japanese.localizedString(forKey: key, value: nil, table: nil) != key)
    }

    /// The command ships inside the app, where the link points.
    @Test func theAppCarriesTheCommand() {
        #expect(FileManager.default.isExecutableFile(atPath: CommandLineTool.binary.path))
        #expect(CommandLineTool.linkName == "zigzag-dev")
        #expect(CommandLineTool.shownPath == "~/.local/bin/zigzag-dev")
    }
}
