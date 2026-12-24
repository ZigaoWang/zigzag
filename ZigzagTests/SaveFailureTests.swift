import Foundation
import Testing
@testable import Zigzag

/// A failed save says why when it's something you can fix, and stays short when it isn't.
struct SaveFailureTests {
    @Test func commonReasons() {
        #expect(SaveFailure.reason(for: NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)) == "Not enough space on your Mac")
        #expect(SaveFailure.reason(for: NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)) == "Zigzag isn’t allowed to save in that folder")
        #expect(SaveFailure.reason(for: NSError(domain: NSPOSIXErrorDomain, code: Int(EBUSY))) == "Another app is using the file")
        #expect(SaveFailure.reason(for: NSError(domain: NSPOSIXErrorDomain, code: Int(EROFS))) == "That disk can’t be written to")
    }

    @Test func theReasonBeneath() {
        let underlying = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSUnderlyingErrorKey: underlying])
        #expect(SaveFailure.message("Couldn’t save the page", error) == "Couldn’t save the page. Not enough space on your Mac.")
    }

    @Test func nothingUsefulToSay() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError)
        #expect(SaveFailure.reason(for: error) == nil)
        #expect(SaveFailure.message("Couldn’t save the PDF", error) == "Couldn’t save the PDF")
    }
}

/// Save Page As goes by what the page is, not by what its address ends in.
struct PageSaveTests {
    private func choice(_ address: String, _ type: String?, title: String = "A title") -> PageSave {
        PageSave.choice(for: URL(string: address)!, type: type, title: title)
    }

    @Test func aPageIsSavedAsAnArchiveWhateverItsAddressEndsIn() {
        #expect(choice("https://example.com/news/", "text/html", title: "News / today") == .archive(name: "News - today.webarchive"))
        #expect(choice("https://example.com/wiki/File:Cat.jpg", "text/html") == .archive(name: "A title.webarchive"))
        #expect(choice("https://example.com/page", "application/xhtml+xml") == .archive(name: "A title.webarchive"))
    }

    @Test func aFileIsSavedAsItselfWithItsTypesEnding() throws {
        func named(_ address: String, _ type: String?) -> String? {
            guard case .file(let url, let name) = choice(address, type) else { return nil }
            #expect(url.absoluteString == address)
            return name
        }
        #expect(named("https://example.com/cat.jpg", "image/jpeg") == "cat.jpg")
        #expect(named("https://example.com/media/ABC?format=jpg", "image/jpeg") == "ABC.jpeg")
        #expect(named("https://example.com/image.php", "image/png") == "image.php.png")
        #expect(named("https://example.com/", "image/png") == "A title.png")
        #expect(named("https://example.com/clip.mp4", "video/mp4") == "clip.mp4")
        #expect(named("https://example.com/sound", "audio/mpeg") == "sound.mp3")
        #expect(named("https://example.com/robots.txt", "text/plain") == "robots.txt")
        #expect(named("https://example.com/server.cfg", "text/plain") == "server.cfg")
        #expect(named("https://example.com/LICENSE", "text/plain") == "LICENSE.txt")
        #expect(named("https://example.com/paper.pdf", "application/pdf") == "paper.pdf")
        #expect(named("https://example.com/view?id=4", "application/pdf") == "A title.pdf")
        // A page too busy to say: its address decides.
        #expect(named("https://example.com/cat.png", nil) == "cat.png")
        #expect(choice("https://example.com/cat", nil) == .archive(name: "A title.webarchive"))
    }

    /// In Zigzag's viewer, the file it shows, from the web or on the Mac.
    @Test func aFileInTheViewerIsSavedAsItself() {
        let web = URL(string: "https://example.com/data/list.csv")!, mac = URL(fileURLWithPath: "/tmp/notes about it.md")
        #expect(PageSave.choice(for: FilePage.address(for: web, kind: .csv), type: "text/html", title: "list.csv") == .file(web, name: "list.csv"))
        #expect(PageSave.choice(for: FilePage.address(for: mac, kind: .markdown), type: "text/html", title: "notes") == .file(mac, name: "notes about it.md"))
    }

    /// A copy over an existing file takes its place whole; one that fails leaves the old file as it was.
    @Test func aCopyReplacesAFileOnlyOnceItIsWhole() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("PageSaveTests-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let source = folder.appendingPathComponent("new.txt"), destination = folder.appendingPathComponent("kept.txt")
        try "new".write(to: source, atomically: true, encoding: .utf8)
        try PageSave.copy(source, to: destination)
        #expect(try String(contentsOf: destination, encoding: .utf8) == "new")
        try "newer".write(to: source, atomically: true, encoding: .utf8)
        try PageSave.copy(source, to: destination)
        #expect(try String(contentsOf: destination, encoding: .utf8) == "newer")
        #expect(throws: (any Error).self) { try PageSave.copy(folder.appendingPathComponent("gone.txt"), to: destination) }
        #expect(try String(contentsOf: destination, encoding: .utf8) == "newer")
        // Onto itself, it stays.
        try PageSave.copy(source, to: source)
        #expect(try String(contentsOf: source, encoding: .utf8) == "newer")
        #expect(try files.contentsOfDirectory(atPath: folder.path).sorted() == ["kept.txt", "new.txt"])
    }
}
