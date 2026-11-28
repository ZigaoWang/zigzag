import Foundation

// What Zigzag and its PDF helper (ZigzagPDFRenderer.xpc) say to each other. This file is built into both.
//
// A PDF is read by the helper, never by Zigzag: it runs in the App Sandbox with no network and no files, so a PDF
// made to break PDFKit or CoreGraphics breaks only the helper. Zigzag sends the PDF's bytes once, then asks for what
// its viewer draws: the pages' sizes, pictures of parts of pages, each page's text with where each character is,
// its links, and the contents. All of it comes back as plain numbers, strings and pixels, checked on arrival
// (`isWellFormed`), with nothing left for Zigzag to parse.
//
// Places on a page are in the page's own points as it's shown: rotated as the PDF says, its origin at the top left,
// y going down.
//
// Highlights are the one thing the helper hands back as a whole PDF: `open` lists the file's own highlights and keeps
// them off the pages it draws (Zigzag draws every highlight itself), and `save` writes the PDF again with the
// highlights Zigzag sends, as standard annotations other apps read. Zigzag only checks those bytes and writes them to
// the file you opened.

/// The helper's requests, for the one PDF each connection holds. Each reply's last value says whether the helper
/// has the PDF at all: false when it started afresh since (`open` again, then ask again).
@objc(ZigzagPDFRendering) nonisolated protocol PDFRendering {
    /// Sent first, only when the connection has its own helper process, which then exits when the connection closes.
    /// The shared helper isn't told and stays running.
    func ownInstance()
    /// Reads the PDF. Nil when it isn't one, is empty, is locked with a password, or is past the limits.
    func open(_ data: Data, reply: @escaping @Sendable (RemotePDFInfo?) -> Void)
    /// A picture of `rect` (in the page's points) on page `page`, `scale` pixels to a point.
    func render(page: Int, x: Double, y: Double, width: Double, height: Double, scale: Double, dark: Bool,
                reply: @escaping @Sendable (RemotePDFTile?, Bool) -> Void)
    /// A page's text, where each of its characters is, and its links.
    func text(page: Int, reply: @escaping @Sendable (RemotePageText?, Bool) -> Void)
    /// Every page's text, without positions: what find searches.
    func strings(reply: @escaping @Sendable (RemotePDFStrings?, Bool) -> Void)
    /// The PDF as a file again, its highlights replaced by these.
    func save(_ highlights: RemoteHighlights, reply: @escaping @Sendable (RemotePDFData?, Bool) -> Void)
}

nonisolated enum PDFService {
    /// The helper's bundle identifier, which is also its service name.
    static let name = "wang.zigao.zigzag.pdfrenderer"

    /// The interface both ends use: each reply carries its own one class and nothing else at the top. What's inside
    /// it names its own classes as it's read (`init(coder:)`), so nothing else gets in anywhere.
    static func interface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: PDFRendering.self)
        func allow(_ only: AnyClass, _ selector: Selector) {
            interface.setClasses(NSSet(object: only) as! Set<AnyHashable>, for: selector, argumentIndex: 0, ofReply: true)
        }
        allow(RemotePDFInfo.self, #selector(PDFRendering.open(_:reply:)))
        allow(RemotePDFTile.self, #selector(PDFRendering.render(page:x:y:width:height:scale:dark:reply:)))
        allow(RemotePageText.self, #selector(PDFRendering.text(page:reply:)))
        allow(RemotePDFStrings.self, #selector(PDFRendering.strings(reply:)))
        allow(RemotePDFData.self, #selector(PDFRendering.save(_:reply:)))
        interface.setClasses(NSSet(object: RemoteHighlights.self) as! Set<AnyHashable>, for: #selector(PDFRendering.save(_:reply:)),
                             argumentIndex: 0, ofReply: false)
        return interface
    }
}

/// What the helper may be sent and send back, and how long each request may take there.
nonisolated enum PDFLimits {
    static let maxInputBytes = 512 * 1024 * 1024
    static let maxPages = 20_000
    /// A page's own size, in points, either way: past PDF's own limit is no page.
    static let maxPageSide = 14_400.0
    /// A picture is at most this many pixels across, and this many in all.
    static let maxTileSide = 4096
    static let maxTilePixels = 4096 * 4096
    static let maxScale = 16.0
    static let maxPageText = 500_000
    static let maxLinks = 5_000
    static let maxOutline = 10_000
    /// UTF-16 units, like page text, so stacked combining marks can't exceed it.
    static let maxTitle = 1_000
    static let maxHighlights = 20_000
    /// Lines one highlight covers.
    static let maxHighlightRects = 2_000
    /// A note's UTF-16 units.
    static let maxNote = 20_000

    /// `text` clipped to `maxTitle` UTF-16 units, at a character boundary.
    static func clippedTitle(_ text: String) -> String { clipped(text, to: maxTitle) }

    /// `text` clipped to `limit` UTF-16 units, at a character boundary.
    static func clipped(_ text: String, to limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        var clipped = "", used = 0
        for character in text {
            let length = character.utf16.count
            guard used + length <= limit else { break }
            clipped.append(character)
            used += length
        }
        return clipped
    }

    /// Seconds each request may run in the helper before it ends itself.
    static let openTime: TimeInterval = 20
    static let renderTime: TimeInterval = 12
    static let textTime: TimeInterval = 12
    static let stringsTime: TimeInterval = 40
    static let saveTime: TimeInterval = 60
}

/// The PDF as a whole.
@objc(ZigzagRemotePDFInfo) nonisolated final class RemotePDFInfo: NSObject, NSSecureCoding, @unchecked Sendable {
    let pageCount: Int
    /// Each page's shown size, width then height, as Float64s.
    let sizes: Data
    let title: String?
    let outline: [RemoteOutlineEntry]
    /// The PDF lets its text be copied.
    let allowsCopying: Bool
    /// The PDF lets highlights and notes be added.
    let allowsCommenting: Bool
    /// The file's own highlights, in order.
    let highlights: [RemoteHighlight]

    init(pageCount: Int, sizes: Data, title: String?, outline: [RemoteOutlineEntry], allowsCopying: Bool,
         allowsCommenting: Bool = true, highlights: [RemoteHighlight] = []) {
        self.pageCount = pageCount
        self.sizes = sizes
        self.title = title
        self.outline = outline
        self.allowsCopying = allowsCopying
        self.allowsCommenting = allowsCommenting
        self.highlights = highlights
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(pageCount, forKey: "pageCount")
        coder.encode(sizes as NSData, forKey: "sizes")
        coder.encode(title as NSString?, forKey: "title")
        coder.encode(outline as NSArray, forKey: "outline")
        coder.encode(allowsCopying, forKey: "allowsCopying")
        coder.encode(allowsCommenting, forKey: "allowsCommenting")
        coder.encode(highlights as NSArray, forKey: "highlights")
    }

    init?(coder: NSCoder) {
        guard let sizes = coder.decodeObject(of: NSData.self, forKey: "sizes") as Data?,
              let outline = coder.decodeArrayOfObjects(ofClass: RemoteOutlineEntry.self, forKey: "outline"),
              let highlights = coder.decodeArrayOfObjects(ofClass: RemoteHighlight.self, forKey: "highlights") else { return nil }
        pageCount = coder.decodeInteger(forKey: "pageCount")
        self.sizes = sizes
        title = coder.decodeObject(of: NSString.self, forKey: "title") as String?
        self.outline = outline
        allowsCopying = coder.decodeBool(forKey: "allowsCopying")
        allowsCommenting = coder.decodeBool(forKey: "allowsCommenting")
        self.highlights = highlights
    }

    /// The pages' sizes, read from `sizes`.
    var pageSizes: [CGSize] {
        sizes.withUnsafeBytes { raw in
            let values = raw.bindMemory(to: Double.self)
            return stride(from: 0, to: values.count - 1, by: 2).map { CGSize(width: values[$0], height: values[$0 + 1]) }
        }
    }

    var isWellFormed: Bool { checkedPageSizes() != nil }

    /// The pages' sizes, read once, if everything sent is within the limits; nil otherwise.
    func checkedPageSizes() -> [CGSize]? {
        guard (1...PDFLimits.maxPages).contains(pageCount), sizes.count == pageCount * 16,
              outline.count <= PDFLimits.maxOutline, (title?.utf16.count ?? 0) <= PDFLimits.maxTitle else { return nil }
        let side = 1.0...PDFLimits.maxPageSide
        let pageSizes = self.pageSizes
        guard pageSizes.allSatisfy({ side.contains($0.width) && side.contains($0.height) }),
              outline.allSatisfy({ $0.isWellFormed(pages: pageCount) }),
              highlights.count <= PDFLimits.maxHighlights, highlights.allSatisfy({ $0.isWellFormed(pages: pageCount) }) else { return nil }
        return pageSizes
    }
}

/// One heading of the contents, in order, with how deep it sits.
@objc(ZigzagRemoteOutlineEntry) nonisolated final class RemoteOutlineEntry: NSObject, NSSecureCoding, @unchecked Sendable {
    let title: String
    let level: Int
    /// The page it goes to, or -1; and how far down it, or NaN for its top.
    let page: Int
    let y: Double

    init(title: String, level: Int, page: Int, y: Double) {
        self.title = title
        self.level = level
        self.page = page
        self.y = y
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(title as NSString, forKey: "title")
        coder.encode(level, forKey: "level")
        coder.encode(page, forKey: "page")
        coder.encode(y, forKey: "y")
    }

    init?(coder: NSCoder) {
        guard let title = coder.decodeObject(of: NSString.self, forKey: "title") as String? else { return nil }
        self.title = title
        level = coder.decodeInteger(forKey: "level")
        page = coder.decodeInteger(forKey: "page")
        y = coder.decodeDouble(forKey: "y")
    }

    func isWellFormed(pages: Int) -> Bool {
        title.utf16.count <= PDFLimits.maxTitle && (0...64).contains(level) && (-1..<pages).contains(page) && (y.isNaN || y.isFinite)
    }
}

/// Part of a page as plain pixels: 8-bit RGBA, premultiplied, sRGB, rows top to bottom with no padding.
@objc(ZigzagRemotePDFTile) nonisolated final class RemotePDFTile: NSObject, NSSecureCoding, @unchecked Sendable {
    let pixels: Data
    let width: Int
    let height: Int

    init(pixels: Data, width: Int, height: Int) {
        self.pixels = pixels
        self.width = width
        self.height = height
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(pixels as NSData, forKey: "pixels")
        coder.encode(width, forKey: "width")
        coder.encode(height, forKey: "height")
    }

    init?(coder: NSCoder) {
        guard let pixels = coder.decodeObject(of: NSData.self, forKey: "pixels") as Data? else { return nil }
        self.pixels = pixels
        width = coder.decodeInteger(forKey: "width")
        height = coder.decodeInteger(forKey: "height")
    }

    var isWellFormed: Bool {
        (1...PDFLimits.maxTileSide).contains(width) && (1...PDFLimits.maxTileSide).contains(height)
            && width * height <= PDFLimits.maxTilePixels && pixels.count == width * height * 4
    }
}

/// A page's text: the string, each of its UTF-16 units' box (x, y, width, height as Float32s; empty for a space
/// the PDF doesn't place), and its links.
@objc(ZigzagRemotePageText) nonisolated final class RemotePageText: NSObject, NSSecureCoding, @unchecked Sendable {
    let string: String
    let boxes: Data
    let links: [RemoteLink]

    init(string: String, boxes: Data, links: [RemoteLink]) {
        self.string = string
        self.boxes = boxes
        self.links = links
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(string as NSString, forKey: "string")
        coder.encode(boxes as NSData, forKey: "boxes")
        coder.encode(links as NSArray, forKey: "links")
    }

    init?(coder: NSCoder) {
        guard let string = coder.decodeObject(of: NSString.self, forKey: "string") as String?,
              let boxes = coder.decodeObject(of: NSData.self, forKey: "boxes") as Data?,
              let links = coder.decodeArrayOfObjects(ofClass: RemoteLink.self, forKey: "links") else { return nil }
        self.string = string
        self.boxes = boxes
        self.links = links
    }

    func isWellFormed(pages: Int) -> Bool {
        let units = (string as NSString).length
        guard units <= PDFLimits.maxPageText, boxes.count == units * 16, links.count <= PDFLimits.maxLinks,
              links.allSatisfy({ $0.isWellFormed(pages: pages) }) else { return false }
        // Every box a real place: NaN or infinity would reach the layers that mark text, which refuse them.
        return boxes.withUnsafeBytes { raw in
            let values = raw.bindMemory(to: Float32.self)
            return stride(from: 0, to: values.count, by: 4).allSatisfy { index in
                values[index].isFinite && values[index + 1].isFinite && values[index + 2].isFinite && values[index + 3].isFinite
                    && values[index + 2] >= 0 && values[index + 3] >= 0
            }
        }
    }
}

/// A link on a page: where it is, and a web address or a place in the PDF (page, and how far down it or NaN).
@objc(ZigzagRemoteLink) nonisolated final class RemoteLink: NSObject, NSSecureCoding, @unchecked Sendable {
    let x: Double, y: Double, width: Double, height: Double
    let url: String?
    let page: Int
    let pageY: Double

    init(x: Double, y: Double, width: Double, height: Double, url: String?, page: Int, pageY: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.url = url
        self.page = page
        self.pageY = pageY
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(x, forKey: "x")
        coder.encode(y, forKey: "y")
        coder.encode(width, forKey: "width")
        coder.encode(height, forKey: "height")
        coder.encode(url as NSString?, forKey: "url")
        coder.encode(page, forKey: "page")
        coder.encode(pageY, forKey: "pageY")
    }

    init?(coder: NSCoder) {
        x = coder.decodeDouble(forKey: "x")
        y = coder.decodeDouble(forKey: "y")
        width = coder.decodeDouble(forKey: "width")
        height = coder.decodeDouble(forKey: "height")
        url = coder.decodeObject(of: NSString.self, forKey: "url") as String?
        page = coder.decodeInteger(forKey: "page")
        pageY = coder.decodeDouble(forKey: "pageY")
    }

    func isWellFormed(pages: Int) -> Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && width >= 0 && height >= 0 && (url?.utf8.count ?? 0) <= 8192
            && (-1..<pages).contains(page) && (pageY.isNaN || pageY.isFinite) && (url != nil || page >= 0)
    }
}

/// Every page's text, without positions, for find: one string a page. Read as an array of strings and nothing else;
/// anything else sent (an array inside it, another class) leaves `strings` nil, which isn't well formed.
@objc(ZigzagRemotePDFStrings) nonisolated final class RemotePDFStrings: NSObject, NSSecureCoding, @unchecked Sendable {
    let strings: [String]?

    init(_ strings: [String]) { self.strings = strings }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode((strings ?? []) as NSArray, forKey: "strings")
    }

    init?(coder: NSCoder) {
        strings = coder.decodeArrayOfObjects(ofClass: NSString.self, forKey: "strings")?.map { $0 as String }
    }

    func isWellFormed(pages: Int) -> Bool {
        guard let strings else { return false }
        return strings.count == pages && strings.allSatisfy { ($0 as NSString).length <= PDFLimits.maxPageText }
    }
}

/// A highlight: its page, the lines it covers (x, y, width, height as Float64s, in the page's shown points), its color
/// (sRGB, 0 to 1) and its note. `original` is its place among the file's own highlights as `open` listed them, or -1
/// for one added since.
@objc(ZigzagRemoteHighlight) nonisolated final class RemoteHighlight: NSObject, NSSecureCoding, @unchecked Sendable {
    let page: Int
    let rects: Data
    let red: Double, green: Double, blue: Double
    let note: String
    let original: Int

    init(page: Int, rects: Data, red: Double, green: Double, blue: Double, note: String, original: Int) {
        self.page = page
        self.rects = rects
        self.red = red
        self.green = green
        self.blue = blue
        self.note = note
        self.original = original
    }

    convenience init(page: Int, lines: [CGRect], red: Double, green: Double, blue: Double, note: String, original: Int) {
        var packed = Data(capacity: lines.count * 32)
        for rect in lines {
            for value in [rect.minX, rect.minY, rect.width, rect.height] {
                withUnsafeBytes(of: Double(value)) { packed.append(contentsOf: $0) }
            }
        }
        self.init(page: page, rects: packed, red: red, green: green, blue: blue, note: note, original: original)
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(page, forKey: "page")
        coder.encode(rects as NSData, forKey: "rects")
        coder.encode(red, forKey: "red")
        coder.encode(green, forKey: "green")
        coder.encode(blue, forKey: "blue")
        coder.encode(note as NSString, forKey: "note")
        coder.encode(original, forKey: "original")
    }

    init?(coder: NSCoder) {
        guard let rects = coder.decodeObject(of: NSData.self, forKey: "rects") as Data?,
              let note = coder.decodeObject(of: NSString.self, forKey: "note") as String? else { return nil }
        page = coder.decodeInteger(forKey: "page")
        self.rects = rects
        red = coder.decodeDouble(forKey: "red")
        green = coder.decodeDouble(forKey: "green")
        blue = coder.decodeDouble(forKey: "blue")
        self.note = note
        original = coder.decodeInteger(forKey: "original")
    }

    /// The lines, read from `rects`.
    var lines: [CGRect] {
        rects.withUnsafeBytes { raw in
            let values = raw.bindMemory(to: Double.self)
            return stride(from: 0, to: values.count - 3, by: 4).map { CGRect(x: values[$0], y: values[$0 + 1], width: values[$0 + 2], height: values[$0 + 3]) }
        }
    }

    func isWellFormed(pages: Int) -> Bool {
        let far = PDFLimits.maxPageSide * 2
        guard (0..<pages).contains(page), rects.count % 32 == 0, (1...PDFLimits.maxHighlightRects).contains(rects.count / 32),
              (note as NSString).length <= PDFLimits.maxNote, (-1..<PDFLimits.maxHighlights).contains(original),
              [red, green, blue].allSatisfy({ (0...1).contains($0) }) else { return false }
        return lines.allSatisfy { rect in
            [rect.minX, rect.minY, rect.width, rect.height].allSatisfy { $0.isFinite && abs($0) <= far } && rect.width >= 0 && rect.height >= 0
        }
    }
}

/// The highlights `save` writes, and nothing else.
@objc(ZigzagRemoteHighlights) nonisolated final class RemoteHighlights: NSObject, NSSecureCoding, @unchecked Sendable {
    let highlights: [RemoteHighlight]?

    init(_ highlights: [RemoteHighlight]) { self.highlights = highlights }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode((highlights ?? []) as NSArray, forKey: "highlights")
    }

    init?(coder: NSCoder) {
        highlights = coder.decodeArrayOfObjects(ofClass: RemoteHighlight.self, forKey: "highlights")
    }

    func isWellFormed(pages: Int) -> Bool {
        guard let highlights else { return false }
        return highlights.count <= PDFLimits.maxHighlights && highlights.allSatisfy { $0.isWellFormed(pages: pages) }
    }
}

/// A PDF the helper wrote: a file's bytes, up to `PDFLimits.maxInputBytes`.
@objc(ZigzagRemotePDFData) nonisolated final class RemotePDFData: NSObject, NSSecureCoding, @unchecked Sendable {
    let data: Data

    init(_ data: Data) { self.data = data }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(data as NSData, forKey: "data")
    }

    init?(coder: NSCoder) {
        guard let data = coder.decodeObject(of: NSData.self, forKey: "data") as Data? else { return nil }
        self.data = data
    }

    /// A PDF's header within its first kilobyte, and within the limit.
    var isWellFormed: Bool {
        (1...PDFLimits.maxInputBytes).contains(data.count) && data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
    }
}
