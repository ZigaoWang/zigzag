import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Zigzag

/// The empty page: the sidebar's own surface showing through, and a resized copy of the chosen picture.
struct EmptyPageTests {
    private static let light = NSAppearance(named: .aqua)!
    private static let dark = NSAppearance(named: .darkAqua)!

    private func resolved(_ color: NSColor, _ appearance: NSAppearance) -> NSColor {
        var out = color
        appearance.performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
        return out
    }

    // MARK: The ground

    @Test func aSpacesEmptyPageIsTheSidebarsOwnSurface() {
        // No ground of its own: the window's frame (glass, wash or solid color) shows through, as beside the sidebar.
        let spaces = SpaceColor.allCases.map { SpaceInfo(name: "S", color: $0) }
            + SpaceColor.palette.map { SpaceInfo(name: "G", color: $0, defaultColor: $0).withDefaultColors($0) }
        for space in spaces {
            #expect(EmptyPage.showsFrame(for: space, isPrivate: false))
            for appearance in [Self.light, Self.dark] {
                #expect(resolved(EmptyPage.ground(for: space, isPrivate: false), appearance).alphaComponent == 0, "\(space.color)")
            }
        }
    }

    @Test func theMarkTakesThePlainInkOnlyOnASeeThroughFrame() {
        var glass = SpaceInfo(name: "G", color: .sky)
        glass.translucency = 1
        #expect(EmptyPage.onGlass(for: glass, isPrivate: false) == SpaceFrameView.frameColors(of: glass, isPrivate: false).clear)
        var solid = glass
        solid.translucency = 0
        #expect(!EmptyPage.onGlass(for: solid, isPrivate: false))
        #expect(!EmptyPage.onGlass(for: glass, isPrivate: true))
    }

    @Test func privateWindowsKeepThePlainCard() {
        #expect(EmptyPage.ground(for: SpaceInfo(name: "S", color: .sky), isPrivate: true) == Tokens.Color.cardBackground)
        #expect(EmptyPage.ground(for: nil, isPrivate: false) == Tokens.Color.cardBackground)
        #expect(!EmptyPage.showsFrame(for: SpaceInfo(name: "S", color: .sky), isPrivate: true))
        var space = SpaceInfo(name: "S", color: .rose)
        space.backgroundImage = "x.jpg"
        #expect(EmptyPage.picture(for: space, isPrivate: false) == "x.jpg")
        #expect(EmptyPage.picture(for: space, isPrivate: true) == nil)
    }

    // MARK: Keeping the picture

    private func scratch() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("EmptyPageTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A PNG of `width` x `height` pixels.
    private func picture(width: Int, height: Int, in dir: URL) -> URL {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let url = dir.appendingPathComponent("source-\(UUID().uuidString).png")
        let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(out, context.makeImage()!, nil)
        CGImageDestinationFinalize(out)
        return url
    }

    @Test func keptSizeStillCoversTheScreenAndNeverGrows() {
        let screen = CGSize(width: 3024, height: 1964)
        // A large landscape shrinks to the screen height.
        #expect(SpaceBackground.keptLongestSide(of: CGSize(width: 6000, height: 4000), covering: screen) == 3024)
        // A panorama keeps enough width for its height to cover the screen.
        #expect(SpaceBackground.keptLongestSide(of: CGSize(width: 8000, height: 1000), covering: screen) == 8000)
        #expect(SpaceBackground.keptLongestSide(of: CGSize(width: 12000, height: 3000), covering: screen) == 7856)
        // Small pictures are kept as is.
        #expect(SpaceBackground.keptLongestSide(of: CGSize(width: 800, height: 600), covering: screen) == 800)
        #expect(SpaceBackground.keptLongestSide(of: .zero, covering: screen) == 0)
    }

    @Test func storingCopiesAndShrinksThePicture() throws {
        let dir = scratch(), folder = dir.appendingPathComponent("Backgrounds", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = picture(width: 4000, height: 2000, in: dir)
        let id = UUID()
        let name = try #require(SpaceBackground.store(source, for: id, screen: CGSize(width: 1000, height: 800), in: folder))
        #expect(name.hasPrefix(id.uuidString))
        #expect(name.hasSuffix(".jpg"))
        // A copy: removing the original leaves it.
        try FileManager.default.removeItem(at: source)
        #expect(SpaceBackground.isKept(name, in: folder))
        let image = try #require(SpaceBackground.load(name, in: folder))
        // 2000 high scaled to 800: 1600x800, still covering the 1000 wide screen.
        #expect(image.width == 1600)
        #expect(image.height == 800)
    }

    @Test func choosingAgainGivesANewNameAndANonPictureIsRefused() throws {
        let dir = scratch(), folder = dir.appendingPathComponent("Backgrounds", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = picture(width: 200, height: 100, in: dir)
        let id = UUID()
        let first = try #require(SpaceBackground.store(source, for: id, screen: CGSize(width: 100, height: 100), in: folder))
        let second = try #require(SpaceBackground.store(source, for: id, screen: CGSize(width: 100, height: 100), in: folder))
        #expect(first != second)
        let text = dir.appendingPathComponent("notes.txt")
        try "not a picture".write(to: text, atomically: true, encoding: .utf8)
        #expect(SpaceBackground.store(text, for: id, screen: CGSize(width: 100, height: 100), in: folder) == nil)
    }

    @Test func removeDeletesTheCopyAndOnlyIt() throws {
        let dir = scratch(), folder = dir.appendingPathComponent("Backgrounds", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = picture(width: 120, height: 80, in: dir)
        let name = try #require(SpaceBackground.store(source, for: UUID(), screen: CGSize(width: 100, height: 100), in: folder))
        // Paths outside the folder never delete anything.
        SpaceBackground.remove("../" + source.lastPathComponent, in: folder)
        #expect(FileManager.default.fileExists(atPath: source.path))
        SpaceBackground.remove(name, in: folder)
        #expect(!SpaceBackground.isKept(name, in: folder))
        #expect(SpaceBackground.load(name, in: folder) == nil)
    }

    /// ⌘Z after Remove, or after choosing another, shows the picture again (#1057).
    @Test func undoingRemoveFindsThePictureAgain() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = Library.shared
        let start = library.snapshot
        let id = library.addSpace(name: "Work").id
        let name = try #require(SpaceBackground.store(picture(width: 120, height: 80, in: dir), for: id, screen: CGSize(width: 100, height: 100)))
        let other = try #require(SpaceBackground.store(picture(width: 80, height: 80, in: dir), for: id, screen: CGSize(width: 100, height: 100)))
        defer {
            library.restore(start)
            SpaceBackground.remove(name)
            SpaceBackground.remove(other)
        }
        library.setBackgroundImage(name, forSpace: id)
        let before = library.snapshot
        for next in [nil, other] {
            library.setBackgroundImage(next, forSpace: id)
            let after = library.snapshot
            library.restore(before)
            #expect(library.space(id)?.backgroundImage == name && SpaceBackground.isKept(name))
            library.restore(after)
            #expect(library.space(id)?.backgroundImage == next)
            library.restore(before)
        }
    }

    @Test func pruneKeepsOnlyPicturesASpaceNames() throws {
        let dir = scratch(), folder = dir.appendingPathComponent("Backgrounds", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = picture(width: 120, height: 80, in: dir)
        let kept = try #require(SpaceBackground.store(source, for: UUID(), screen: CGSize(width: 100, height: 100), in: folder))
        let orphan = try #require(SpaceBackground.store(source, for: UUID(), screen: CGSize(width: 100, height: 100), in: folder))
        SpaceBackground.prune(keeping: [kept], in: folder)
        #expect(SpaceBackground.isKept(kept, in: folder))
        #expect(!SpaceBackground.isKept(orphan, in: folder))
    }

    /// A library that couldn't be read is set aside, and a fresh one takes its place: put back later, its spaces still
    /// have their pictures (#1057).
    @Test func pruneKeepsThePicturesOfALibrarySetAside() throws {
        let dir = scratch(), folder = dir.appendingPathComponent("Backgrounds", isDirectory: true)
        let library = dir.appendingPathComponent("Library.json")
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = picture(width: 120, height: 80, in: dir)
        let named = try #require(SpaceBackground.store(source, for: UUID(), screen: CGSize(width: 100, height: 100), in: folder))
        let orphan = try #require(SpaceBackground.store(source, for: UUID(), screen: CGSize(width: 100, height: 100), in: folder))
        try Data(#"{"spaces":[{"name":"Work","backgroundImage":"\#(named)""#.utf8).write(to: library)
        JSONStore.setAside(library)
        try Data(#"{"spaces":[{"name":"Personal"}]}"#.utf8).write(to: library)
        let aside = try #require(try FileManager.default.contentsOfDirectory(atPath: dir.path).first { $0.hasPrefix("Library.unreadable-") })
        let path = dir.appendingPathComponent(aside).path
        // One that can't be opened says nothing of what it uses: nothing goes.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        SpaceBackground.prune(keeping: [], library: library, in: folder)
        #expect(SpaceBackground.isKept(named, in: folder) && SpaceBackground.isKept(orphan, in: folder))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        SpaceBackground.prune(keeping: [], library: library, in: folder)
        #expect(SpaceBackground.isKept(named, in: folder) && !SpaceBackground.isKept(orphan, in: folder))
    }

    @Test func theSpaceKeepsItsPictureNameThroughSaving() throws {
        var space = SpaceInfo(name: "S", color: .sage)
        space.backgroundImage = "abc.jpg"
        let data = try JSONEncoder().encode(space)
        #expect(try JSONDecoder().decode(SpaceInfo.self, from: data).backgroundImage == "abc.jpg")
        // Older libraries have none.
        let older = try JSONDecoder().decode(SpaceInfo.self, from: Data(#"{"id":"\#(UUID().uuidString)","name":"Old","color":"sky","bookmarks":[]}"#.utf8))
        #expect(older.backgroundImage == nil)
    }
}
