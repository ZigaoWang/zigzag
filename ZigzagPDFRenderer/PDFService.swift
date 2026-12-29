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

/// The helper's requests, for the one PDF each connection holds. Each reply's last value says whether the helper
/// has the PDF at all: false when it started afresh since (`open` again, then ask again).
@objc(ZigzagPDFRendering) nonisolated protocol PDFRendering {
    /// Sent first, only when the connection has its own helper process, which then exits when the connection closes.
    /// The shared helper isn't told and stays running.
    func ownInstance()
    /// Reads the PDF. Nil when it isn't one, is empty, is locked with a password, or is past the limits.
    func open(_ data: Data, reply: @escaping @Sendable (RemotePDFInfo?) -> Void)
    /// A picture of `rect` (in the page's points) on page `page`, `scale` pixels to a point. `pictures` is a
    /// `PDFPictures`, for a dark page.
    func render(
        page: Int, x: Double, y: Double, width: Double, height: Double, scale: Double, dark: Bool, pictures: Int,
        reply: @escaping @Sendable (RemotePDFTile?, Bool) -> Void)
    /// A page's text, where each of its characters is, and its links.
    func text(page: Int, reply: @escaping @Sendable (RemotePageText?, Bool) -> Void)
    /// The text of `count` pages from page `first`, without positions: what find searches. `budget`: how much text the
    /// document has left (`PDFLimits.maxDocumentText`).
    func strings(from first: Int, count: Int, budget: Int, reply: @escaping @Sendable (RemotePDFStrings?, Bool) -> Void)
}

/// How a dark page shows its pictures. A light page shows them as they are.
nonisolated enum PDFPictures: Int, CaseIterable, Sendable {
    case asTheyAre, dimmed, grayscale

    /// What's left of a dimmed picture's brightness.
    static let dimmedBrightness: CGFloat = 0.6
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
        allow(RemotePDFTile.self, #selector(PDFRendering.render(page:x:y:width:height:scale:dark:pictures:reply:)))
        allow(RemotePageText.self, #selector(PDFRendering.text(page:reply:)))
        allow(RemotePDFStrings.self, #selector(PDFRendering.strings(from:count:budget:reply:)))
        return interface
    }
}

/// What the helper may be sent and send back, and how long each request may take there.
nonisolated enum PDFLimits {
    /// The most one PDF may be, as before: big scanned books stay in Zigzag's viewer.
    static let maxInputBytes = 512 * 1024 * 1024
    /// The most bytes all open PDFs together may hold, and how many may be open at once (each with its helper):
    /// two of the largest, or many PDF tabs.
    static let maxOpenBytes = 1024 * 1024 * 1024
    static let maxOpenDocuments = 32
    /// How many PDFs may open in their helpers at once; the rest wait in Zigzag.
    static let maxConcurrentOpens = 2
    static let maxPages = 20_000
    /// A page's own size, in points, either way: past PDF's own limit is no page.
    static let maxPageSide = 14_400.0
    /// A picture is at most this many pixels across, and this many in all.
    static let maxTileSide = 4096
    static let maxTilePixels = 4096 * 4096
    static let maxScale = 16.0
    static let maxPageText = 500_000
    /// All of a document's text together, in UTF-16 units like page text: about 32 MB.
    static let maxDocumentText = 16 * 1024 * 1024
    /// How many pages' text find asks for at a time. Pictures of the pages go in between.
    static let stringsBatch = 50
    static let maxLinks = 5_000
    static let maxOutline = 10_000
    /// UTF-16 units, like page text, so stacked combining marks can't exceed it.
    static let maxTitle = 1_000

    /// `text` clipped to `maxTitle` UTF-16 units, at a character boundary.
    static func clippedTitle(_ text: String) -> String {
        guard text.utf16.count > maxTitle else { return text }
        var clipped = "", used = 0
        for character in text {
            let length = character.utf16.count
            guard used + length <= maxTitle else { break }
            clipped.append(character)
            used += length
        }
        return clipped
    }

    /// What's left of one request's text budget, in UTF-16 units. Once a page would cross it, the budget is spent.
    nonisolated struct TextBudget: Sendable {
        private let limit: Int
        private(set) var used = 0
        private(set) var isExceeded = false

        init(limit: Int = PDFLimits.maxDocumentText) { self.limit = limit }

        var remaining: Int { max(0, limit - used) }

        /// Takes `units` from the budget when they fit; otherwise takes nothing and marks the budget exceeded.
        mutating func take(_ units: Int) -> Bool {
            guard !isExceeded, units >= 0, units <= limit - used else {
                isExceeded = true
                return false
            }
            used += units
            return true
        }
    }

    /// Each page's text in order while the document's budget lasts; nil as soon as one page doesn't fit, rather
    /// than the pages before it. The budget is left exceeded and none of that page is taken.
    static func documentStrings(count: Int, budget: inout TextBudget, page: (Int) -> String) -> [String]? {
        guard !budget.isExceeded else { return nil }
        var strings: [String] = []
        strings.reserveCapacity(count)
        for index in 0..<count {
            let string = page(index)
            guard budget.take((string as NSString).length) else { return nil }
            strings.append(string)
        }
        return strings
    }

    /// Seconds each request may run in the helper before it ends itself.
    static let openTime: TimeInterval = 20
    static let renderTime: TimeInterval = 12
    static let textTime: TimeInterval = 12
    static let stringsTime: TimeInterval = 40

    /// The most bytes and tokens the picture-area scan reads for one page, its content streams and forms together.
    static let maxPictureScanBytes = 32 * 1024 * 1024
    static let maxPictureScanTokens = 4_000_000
}

/// Where each page's pictures were found, for dark renders of a PDF: at most `maxPoints` points in all and
/// `maxPages` pages. Leaving either drops the least lately asked page, points and all, so a long PDF stays bounded.
nonisolated struct PictureAreaCache {
    static let maxPoints = 16_000
    static let maxPages = 256

    private var shapes: [Int: [[CGPoint]]] = [:]
    /// Pages, least lately asked first.
    private var order: [Int] = []
    private var points = 0

    /// Internal so tests can see the bounds hold.
    var pageCount: Int { shapes.count }
    var pointCount: Int { points }

    mutating func clear() {
        shapes.removeAll()
        order.removeAll()
        points = 0
    }

    /// The shapes found for `page`, or nil when none were kept; asking makes the page the latest.
    mutating func shapes(for page: Int) -> [[CGPoint]]? {
        guard let found = shapes[page] else { return nil }
        touch(page)
        return found
    }

    mutating func store(_ found: [[CGPoint]], for page: Int) {
        if shapes[page] != nil { remove(page) }
        shapes[page] = found
        order.append(page)
        points += found.reduce(0) { $0 + $1.count }
        while points > Self.maxPoints || shapes.count > Self.maxPages {
            guard let oldest = order.first else { break }
            remove(oldest)
        }
    }

    private mutating func touch(_ page: Int) {
        if let index = order.firstIndex(of: page) {
            order.remove(at: index)
            order.append(page)
        }
    }

    private mutating func remove(_ page: Int) {
        if let kept = shapes.removeValue(forKey: page) {
            points -= kept.reduce(0) { $0 + $1.count }
        }
        if let index = order.firstIndex(of: page) {
            order.remove(at: index)
        }
    }
}

nonisolated extension Data {
    /// This data's bytes as little-endian `Double`s, at whatever alignment the bytes happen to have. A trailing
    /// partial one isn't a number and is left out; callers that need every byte to be one check the count first.
    var littleEndianDoubles: [Double] {
        withUnsafeBytes { raw in
            (0..<(raw.count / 8)).map { Double(bitPattern: raw.loadUnaligned(fromByteOffset: $0 * 8, as: UInt64.self).littleEndian) }
        }
    }

    /// This data's bytes as little-endian `Float32`s, at whatever alignment the bytes happen to have. A trailing
    /// partial one isn't a number and is left out.
    var littleEndianFloat32s: [Float32] {
        withUnsafeBytes { raw in
            (0..<(raw.count / 4)).map { Float32(bitPattern: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self).littleEndian) }
        }
    }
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

    init(pageCount: Int, sizes: Data, title: String?, outline: [RemoteOutlineEntry], allowsCopying: Bool) {
        self.pageCount = pageCount
        self.sizes = sizes
        self.title = title
        self.outline = outline
        self.allowsCopying = allowsCopying
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(pageCount, forKey: "pageCount")
        coder.encode(sizes as NSData, forKey: "sizes")
        coder.encode(title as NSString?, forKey: "title")
        coder.encode(outline as NSArray, forKey: "outline")
        coder.encode(allowsCopying, forKey: "allowsCopying")
    }

    init?(coder: NSCoder) {
        guard let sizes = coder.decodeObject(of: NSData.self, forKey: "sizes") as Data?,
            let outline = coder.decodeArrayOfObjects(ofClass: RemoteOutlineEntry.self, forKey: "outline")
        else { return nil }
        pageCount = coder.decodeInteger(forKey: "pageCount")
        self.sizes = sizes
        title = coder.decodeObject(of: NSString.self, forKey: "title") as String?
        self.outline = outline
        allowsCopying = coder.decodeBool(forKey: "allowsCopying")
    }

    /// The pages' sizes, read from `sizes`.
    var pageSizes: [CGSize] {
        let values = sizes.littleEndianDoubles
        // A page's width and height come together: a lone Double is half a size, and no page's.
        guard values.count.isMultiple(of: 2) else { return [] }
        return (0..<(values.count / 2)).map { CGSize(width: values[$0 * 2], height: values[$0 * 2 + 1]) }
    }

    var isWellFormed: Bool { checkedPageSizes() != nil }

    /// The pages' sizes, read once, if everything sent is within the limits; nil otherwise.
    func checkedPageSizes() -> [CGSize]? {
        guard (1...PDFLimits.maxPages).contains(pageCount), sizes.count == pageCount * 16,
            outline.count <= PDFLimits.maxOutline, (title?.utf16.count ?? 0) <= PDFLimits.maxTitle
        else { return nil }
        let side = 1.0...PDFLimits.maxPageSide
        let pageSizes = self.pageSizes
        guard pageSizes.allSatisfy({ side.contains($0.width) && side.contains($0.height) }),
            outline.allSatisfy({ $0.isWellFormed(pages: pageCount) })
        else { return nil }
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
            let links = coder.decodeArrayOfObjects(ofClass: RemoteLink.self, forKey: "links")
        else { return nil }
        self.string = string
        self.boxes = boxes
        self.links = links
    }

    func isWellFormed(pages: Int) -> Bool {
        let units = (string as NSString).length
        guard units <= PDFLimits.maxPageText, boxes.count == units * 16, links.count <= PDFLimits.maxLinks,
            links.allSatisfy({ $0.isWellFormed(pages: pages) })
        else { return false }
        // Every box a real place: NaN or infinity would reach the layers that mark text, which refuse them.
        let values = boxes.littleEndianFloat32s
        return (0..<(values.count / 4)).allSatisfy { box in
            let index = box * 4
            return values[index].isFinite && values[index + 1].isFinite && values[index + 2].isFinite && values[index + 3].isFinite
                && values[index + 2] >= 0 && values[index + 3] >= 0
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

/// Some pages' text, without positions, for find: one string a page. Read as an array of strings and nothing else;
/// anything else sent (an array inside it, another class) leaves `strings` nil, which isn't well formed.
@objc(ZigzagRemotePDFStrings) nonisolated final class RemotePDFStrings: NSObject, NSSecureCoding, @unchecked Sendable {
    let strings: [String]?
    /// The document's text is past its budget: there is no array, not even part of one, and that is a complete answer.
    let tooMuchText: Bool

    init(_ strings: [String]) {
        self.strings = strings
        tooMuchText = false
    }

    /// The answer when a document has too much text to send under its budget.
    static let tooMuch = RemotePDFStrings(tooMuch: true)

    private init(tooMuch: Bool) {
        strings = nil
        tooMuchText = tooMuch
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(tooMuchText, forKey: "tooMuchText")
        coder.encode((strings ?? []) as NSArray, forKey: "strings")
    }

    init?(coder: NSCoder) {
        let tooMuch = coder.decodeBool(forKey: "tooMuchText")
        guard let decoded = coder.decodeArrayOfObjects(ofClass: NSString.self, forKey: "strings")?.map({ $0 as String }) else { return nil }
        if tooMuch {
            guard decoded.isEmpty else { return nil }
            strings = nil
        } else {
            strings = decoded
        }
        tooMuchText = tooMuch
    }

    /// Within `maxText` UTF-16 units in all as well as `maxPageText` a page, when there are `pages` of them.
    func isWellFormed(pages: Int, maxText: Int = PDFLimits.maxDocumentText) -> Bool {
        guard !tooMuchText else { return strings == nil }
        guard let strings, strings.count == pages, maxText >= 0 else { return false }
        var used = 0
        for string in strings {
            let length = (string as NSString).length
            guard length <= PDFLimits.maxPageText, length <= maxText, used <= maxText - length else { return false }
            used += length
        }
        return true
    }
}
