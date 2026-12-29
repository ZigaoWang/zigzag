import Foundation

// What Zigzag and its picture helper (ZigzagImageDecoder.xpc) say to each other. This file is built into both.
//
// Pictures a website sends (site icons, home-screen and app icons, the store's extension icons, the SVGs Dark Pages
// looks at) are read by the helper, never by Zigzag: it runs in the App Sandbox with no network and no files, so a
// picture made to break the system's image decoders breaks only the helper. It sends back plain pixels, which Zigzag
// takes as they are, with nothing left to decode.

/// The helper's one request: read a picture, at most `maxSide` pixels across, and reply with its pixels, or nil.
@objc(ZigzagPictureDecoding) nonisolated protocol PictureDecoding {
    func decode(_ data: Data, maxSide: Int, reply: @escaping @Sendable (DecodedPicture?) -> Void)
    /// A large picture (a space's background from a backup): a JPEG or PNG only, within the `large` limits.
    func decodeLarge(_ data: Data, maxSide: Int, reply: @escaping @Sendable (DecodedPicture?) -> Void)
}

nonisolated enum PictureService {
    /// The helper's bundle identifier, which is also its service name.
    static let name = "wang.zigao.zigzag.imagedecoder"

    /// The interface both ends use: the reply may carry a `DecodedPicture` and nothing else.
    static func interface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: PictureDecoding.self)
        interface.setClasses(
            NSSet(object: DecodedPicture.self) as! Set<AnyHashable>, for: #selector(PictureDecoding.decode(_:maxSide:reply:)), argumentIndex: 0, ofReply: true)
        interface.setClasses(
            NSSet(object: DecodedPicture.self) as! Set<AnyHashable>, for: #selector(PictureDecoding.decodeLarge(_:maxSide:reply:)), argumentIndex: 0,
            ofReply: true)
        return interface
    }
}

/// A picture as plain pixels: 8-bit RGBA, premultiplied, sRGB, rows top to bottom with no padding.
@objc(ZigzagDecodedPicture) nonisolated final class DecodedPicture: NSObject, NSSecureCoding, @unchecked Sendable {
    let pixels: Data
    let width: Int
    let height: Int
    /// Its own size: the pixels for a bitmap, the size an SVG says it is (drawn at most `maxSide` across).
    let pointWidth: Double
    let pointHeight: Double
    /// An SVG, drawn for the size asked rather than at pixels of its own.
    let isVector: Bool

    init(pixels: Data, width: Int, height: Int, pointWidth: Double, pointHeight: Double, isVector: Bool) {
        self.pixels = pixels
        self.width = width
        self.height = height
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
        self.isVector = isVector
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {
        coder.encode(pixels as NSData, forKey: "pixels")
        coder.encode(width, forKey: "width")
        coder.encode(height, forKey: "height")
        coder.encode(pointWidth, forKey: "pointWidth")
        coder.encode(pointHeight, forKey: "pointHeight")
        coder.encode(isVector, forKey: "isVector")
    }

    init?(coder: NSCoder) {
        guard let pixels = coder.decodeObject(of: NSData.self, forKey: "pixels") as Data? else { return nil }
        self.pixels = pixels
        width = coder.decodeInteger(forKey: "width")
        height = coder.decodeInteger(forKey: "height")
        pointWidth = coder.decodeDouble(forKey: "pointWidth")
        pointHeight = coder.decodeDouble(forKey: "pointHeight")
        isVector = coder.decodeBool(forKey: "isVector")
    }

    /// Whether the pixels are what they say: a size within the limit and exactly that many bytes.
    var isWellFormed: Bool { isWellFormed(.icon) }

    func isWellFormed(_ limits: PictureLimits) -> Bool {
        (1...limits.maxSide).contains(width) && (1...limits.maxSide).contains(height)
            && PictureFormat.sourcePixels(width: width, height: height, limit: limits.maxSourcePixels) != nil
            && pixels.count == width * height * 4 && pointWidth.isFinite && pointHeight.isFinite && pointWidth > 0 && pointHeight > 0
            && (!isVector || PictureFormat.declaredSizeIsSane(width: pointWidth, height: pointHeight))
    }
}

/// The kinds of picture the helper reads, told by their first bytes (never by what the site says they are). Anything
/// else, a PDF above all, is turned away before any decoder sees it.
nonisolated enum PictureFormat: String, CaseIterable, Sendable {
    case png, jpeg, gif, ico, bmp, webp, svg

    /// The most a request may send, and the most pixels across a reply may have.
    static let maxInputBytes = 8 * 1024 * 1024
    static let maxSide = 1024
    /// The largest bitmap read at all: past this a picture is too big to be an icon, and too big to decode safely.
    static let maxSourcePixels = 4096 * 4096

    /// The largest size an SVG may claim per side. It's drawn scaled to the size asked for, so this only keeps the
    /// size it reports a sane number; large drawings and maps stay well within it.
    static let maxDeclaredSide = 1_000_000.0

    static func declaredSizeIsSane(width: Double, height: Double) -> Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0 && width <= maxDeclaredSide && height <= maxDeclaredSide
    }

    /// How many pixels a picture's header says it has, or nil if that is not a size to read: a width and height
    /// that aren't positive, or more than `maxSourcePixels` in all. The size comes from the picture, so the two
    /// are multiplied with overflow checked rather than as they are: an overflowing size is turned away like any
    /// other.
    static func sourcePixels(width: Int, height: Int, limit: Int = maxSourcePixels) -> Int? {
        guard width > 0, height > 0 else { return nil }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixels <= limit else { return nil }
        return pixels
    }

    /// The type ImageIO must find in the data too; nil for SVG, which ImageIO doesn't read.
    var imageIOType: String? {
        switch self {
        case .png: "public.png"
        case .jpeg: "public.jpeg"
        case .gif: "com.compuserve.gif"
        case .ico: "com.microsoft.ico"
        case .bmp: "com.microsoft.bmp"
        case .webp: "org.webmproject.webp"
        case .svg: nil
        }
    }

    static func sniff(_ data: Data, limits: PictureLimits = .icon) -> PictureFormat? {
        guard !data.isEmpty, data.count <= limits.maxInputBytes else { return nil }
        let head = [UInt8](data.prefix(16))
        func starts(_ bytes: [UInt8]) -> Bool { head.count >= bytes.count && Array(head.prefix(bytes.count)) == bytes }
        if starts([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if starts([0xFF, 0xD8, 0xFF]) { return .jpeg }
        if starts(Array("GIF87a".utf8)) || starts(Array("GIF89a".utf8)) { return .gif }
        // An icon file with at least one picture in it.
        if head.count >= 6, starts([0x00, 0x00, 0x01, 0x00]), head[4] | head[5] != 0 { return .ico }
        if head.count >= 12, starts(Array("RIFF".utf8)), Array(head[8..<12]) == Array("WEBP".utf8) { return .webp }
        if head.count >= 14, starts(Array("BM".utf8)) { return .bmp }
        if isSVG(data) { return .svg }
        return nil
    }

    /// SVG is text: an `<svg` element near the start, after at most an XML declaration, comments and a doctype.
    private static func isSVG(_ data: Data) -> Bool {
        var bytes = data.prefix(4096)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        // Cut at 4 KB, the last character may be split: decoded leniently.
        let text = String(decoding: bytes, as: UTF8.self)
        let trimmed = text.drop { $0.isWhitespace }
        guard trimmed.hasPrefix("<") else { return false }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("<svg") { return true }
        return (lower.hasPrefix("<?xml") || lower.hasPrefix("<!--") || lower.hasPrefix("<!doctype svg")) && lower.contains("<svg")
    }
}

/// What one kind of request may send and get back.
nonisolated struct PictureLimits: Sendable, Equatable {
    let maxInputBytes: Int
    let maxSide: Int
    let maxSourcePixels: Int
    /// The kinds read; nil for every one.
    let formats: Set<PictureFormat>?

    static let icon = PictureLimits(
        maxInputBytes: PictureFormat.maxInputBytes, maxSide: PictureFormat.maxSide,
        maxSourcePixels: PictureFormat.maxSourcePixels, formats: nil)
    /// A space background is kept at most a little past the largest screen (a 6K display is 20 million pixels), so
    /// its JPEG is a few MB: these are several times that.
    static let large = PictureLimits(maxInputBytes: 32 << 20, maxSide: 16_384, maxSourcePixels: 8192 * 8192, formats: [.jpeg, .png])

    func allows(_ format: PictureFormat) -> Bool { formats?.contains(format) ?? true }
}

/// What an SVG must fit before the helper hands it to CoreSVG: a small file can otherwise describe an enormous
/// drawing through many elements, deeply nested or repeated `<use>` references, an oversized filter region, or a
/// huge declared size. The scan reads the markup itself, without resolving entities or laying out anything.
nonisolated enum SVGBudget {
    /// The most elements an SVG may hold.
    static let maxElements = 50_000
    /// The most elements nested in each other an SVG may go.
    static let maxDepth = 256
    /// The deepest a `<use>` chain may go, directly nested or through the elements they refer to.
    static let maxUseDepth = 16
    /// The most elements the drawing may expand to when every `<use>` is followed.
    static let maxExpandedElements = 200_000
    /// The most a filter's region may cover compared with the picture's own viewport.
    static let maxFilterAreaRatio = 16.0

    /// Whether the bytes are an SVG within every budget. The bytes must already have passed `PictureFormat.sniff`.
    static func allows(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= PictureFormat.maxInputBytes else { return false }
        return SVGScan(data).withinBudget()
    }

    /// A length's number and whether it is a percentage; nil when it doesn't start with a number at all.
    fileprivate static func length(_ raw: String) -> SVGLengthValue? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let characters = Array(trimmed)
        var i = 0
        if i < characters.count, characters[i] == "+" || characters[i] == "-" { i += 1 }
        func digit(_ character: Character) -> Bool { character >= "0" && character <= "9" }
        var sawDigit = false
        while i < characters.count, digit(characters[i]) { sawDigit = true; i += 1 }
        if i < characters.count, characters[i] == "." {
            i += 1
            while i < characters.count, digit(characters[i]) { sawDigit = true; i += 1 }
        }
        guard sawDigit else { return nil }
        if i < characters.count, characters[i] == "e" || characters[i] == "E" {
            var j = i + 1
            if j < characters.count, characters[j] == "+" || characters[j] == "-" { j += 1 }
            if j < characters.count, digit(characters[j]) {
                while j < characters.count, digit(characters[j]) { j += 1 }
                i = j
            }
        }
        var prefix = String(characters[..<i])
        if prefix.hasPrefix(".") {
            prefix = "0" + prefix
        } else if prefix.hasPrefix("+.") {
            prefix = "+0." + String(prefix.dropFirst(2))
        } else if prefix.hasPrefix("-.") {
            prefix = "-0." + String(prefix.dropFirst(2))
        }
        if prefix.hasSuffix(".") { prefix += "0" }
        return SVGLengthValue(value: Double(prefix) ?? .infinity, isPercent: characters.last == "%")
    }

    /// A viewBox's four numbers, or nil when it isn't four numbers.
    fileprivate static func viewBox(_ raw: String) -> SVGViewBoxValue? {
        let parts = raw.split(whereSeparator: { $0.isWhitespace || $0 == "," })
        guard parts.count == 4 else { return nil }
        var values: [Double] = []
        for part in parts {
            guard let length = length(String(part)) else { return nil }
            values.append(length.value)
        }
        return SVGViewBoxValue(x: values[0], y: values[1], width: values[2], height: values[3])
    }
}

nonisolated fileprivate struct SVGLengthValue {
    var value: Double
    var isPercent: Bool
}

nonisolated fileprivate struct SVGViewBoxValue {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

/// A bounded scanner over SVG's markup: counts elements, follows `<use>` references, measures filter regions and
/// checks declared sizes, without expanding entities or allocating the drawing CoreSVG would.
nonisolated fileprivate final class SVGScan {
    nonisolated private struct Node {
        var isUse = false
        var id: String?
        var useTarget: String?
        var children: [Int] = []
        var isFilter = false
        var filterUnitsUserSpace = false
        var filterWidth: SVGLengthValue?
        var filterHeight: SVGLengthValue?
    }

    nonisolated private struct Frame {
        var index: Int
        var name: String
        var isUse: Bool
    }

    nonisolated private struct Attributes {
        var id: String?
        var href: String?
        var width: String?
        var height: String?
        var viewBox: String?
        var filterUnits: String?
    }

    private let bytes: [UInt8]
    private var nodes: [Node] = []
    private var stack: [Frame] = []
    private var activeUseDepth = 0
    private var elements = 0
    private var rejected = false
    private var sawRoot = false
    private var rootWidth: SVGLengthValue?
    private var rootHeight: SVGLengthValue?
    private var rootViewBox: SVGViewBoxValue?

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    func withinBudget() -> Bool {
        scan()
        guard !rejected, sawRoot else { return false }
        guard filtersWithinBudget() else { return false }
        return usesWithinBudget()
    }

    // MARK: Reading the markup

    private func scan() {
        let n = bytes.count
        var i = 0
        while i < n && !rejected {
            guard let lt = find([0x3C], from: i) else { break }
            i = lt + 1
            guard i < n else { break }
            let c = bytes[i]
            if c == 0x21 {  // '!': comment, CDATA or declaration
                if matches([0x2D, 0x2D], at: i + 1) {
                    guard let end = find([0x2D, 0x2D, 0x3E], from: i + 3) else { break }
                    i = end + 3
                } else if matches([0x5B, 0x43, 0x44, 0x41, 0x54, 0x41, 0x5B], at: i + 1) {
                    guard let end = find([0x5D, 0x5D, 0x3E], from: i + 8) else { break }
                    i = end + 3
                } else {
                    guard let end = skipDeclaration(from: i + 1) else { break }
                    i = end
                }
            } else if c == 0x3F {  // '?': XML declaration or processing instruction
                guard let end = find([0x3F, 0x3E], from: i + 1) else { break }
                i = end + 2
            } else if c == 0x2F {  // '/': end tag
                i = endTag(from: i + 1)
            } else if isNameByte(c) {
                i = startTag(from: i)
            } else {
                i += 1
            }
        }
    }

    private func startTag(from start: Int) -> Int {
        let n = bytes.count
        var j = start
        while j < n && isNameByte(bytes[j]) { j += 1 }
        let name = lower(start, j)
        guard !name.isEmpty else { return max(j, start + 1) }
        elements += 1
        if elements > SVGBudget.maxElements { rejected = true; return n }
        let element = localName(name)
        let (attrs, selfClosing, next) = attributes(element, from: j)
        if rejected { return n }
        let isUse = element == "use"
        let isFilter = element == "filter"
        let isSVG = element == "svg"
        if isSVG {
            let root = nodes.isEmpty
            if root { sawRoot = true }
            checkSVG(attrs, isRoot: root)
            if rejected { return n }
        }
        let useTarget = isUse ? fragmentTarget(attrs.href) : nil
        let filterUnitsUserSpace = isFilter && attrs.filterUnits?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "userspaceonuse"
        let node = Node(
            isUse: isUse, id: attrs.id, useTarget: useTarget,
            isFilter: isFilter, filterUnitsUserSpace: filterUnitsUserSpace,
            filterWidth: isFilter ? attrs.width.flatMap(SVGBudget.length) : nil,
            filterHeight: isFilter ? attrs.height.flatMap(SVGBudget.length) : nil)
        let index = nodes.count
        nodes.append(node)
        if let parent = stack.last { nodes[parent.index].children.append(index) }
        if isUse {
            activeUseDepth += 1
            if activeUseDepth > SVGBudget.maxUseDepth { rejected = true; return n }
        }
        guard stack.count + 1 <= SVGBudget.maxDepth else { rejected = true; return n }
        if selfClosing {
            if isUse { activeUseDepth -= 1 }
        } else {
            stack.append(Frame(index: index, name: name, isUse: isUse))
        }
        return next
    }

    private func endTag(from start: Int) -> Int {
        let n = bytes.count
        var j = start
        while j < n && isSpace(bytes[j]) { j += 1 }
        let nameStart = j
        while j < n && isNameByte(bytes[j]) { j += 1 }
        let name = lower(nameStart, j)
        while j < n && bytes[j] != 0x3E { j += 1 }
        popStack(named: name)
        return j < n ? j + 1 : n
    }

    private func popStack(named name: String) {
        guard let position = stack.lastIndex(where: { $0.name == name }) else { return }
        while stack.count > position {
            let frame = stack.removeLast()
            if frame.isUse { activeUseDepth -= 1 }
        }
    }

    private func skipDeclaration(from start: Int) -> Int? {
        let n = bytes.count
        var i = start
        var bracketDepth = 0
        var internalSubset = false
        var quote: UInt8?
        while i < n {
            let b = bytes[i]
            if let q = quote {
                // An entity in the internal subset that holds markup or other entities could hide them from this
                // scan; plain text ones (Illustrator's namespace names) can't.
                if bracketDepth > 0, b == 0x3C || b == 0x26 || b == 0x25 { rejected = true; return nil }
                if b == q { quote = nil }
                i += 1
                continue
            }
            if b == 0x22 || b == 0x27 { quote = b; i += 1; continue }
            if b == 0x5B { bracketDepth += 1; internalSubset = true; i += 1; continue }
            if b == 0x5D && bracketDepth > 0 { bracketDepth -= 1; i += 1; continue }
            if bracketDepth > 0 {
                // Parameter entities, and entities read from elsewhere, aren't read here either.
                if b == 0x25 || matches(Array("SYSTEM".utf8), at: i) || matches(Array("PUBLIC".utf8), at: i) {
                    rejected = true
                    return nil
                }
            }
            if b == 0x3E && bracketDepth == 0 { return i + 1 }
            i += 1
        }
        if internalSubset { rejected = true }
        return nil
    }

    private func attributes(_ element: String, from start: Int) -> (Attributes, selfClosing: Bool, next: Int) {
        let n = bytes.count
        let wantsUseHref = element == "use"
        let wantsSVG = element == "svg"
        let wantsFilter = element == "filter"
        var attrs = Attributes()
        var selfClosing = false
        var i = start
        while i < n {
            while i < n && isSpace(bytes[i]) { i += 1 }
            guard i < n else { break }
            let b = bytes[i]
            if b == 0x3E { i += 1; break }
            if b == 0x2F {
                if i + 1 < n && bytes[i + 1] == 0x3E { selfClosing = true; i += 2; break }
                i += 1
                continue
            }
            if b == 0x3C { return (attrs, selfClosing, i) }
            let nameStart = i
            while i < n && !isSpace(bytes[i]) && bytes[i] != 0x3D && bytes[i] != 0x3E && bytes[i] != 0x2F && bytes[i] != 0x3C { i += 1 }
            if i == nameStart { i += 1; continue }
            let name = localName(lower(nameStart, i))
            while i < n && isSpace(bytes[i]) { i += 1 }
            var value: String?
            if i < n && bytes[i] == 0x3D {
                i += 1
                while i < n && isSpace(bytes[i]) { i += 1 }
                guard i < n else { break }
                let quote = bytes[i]
                if quote == 0x22 || quote == 0x27 {
                    i += 1
                    let valueStart = i
                    while i < n && bytes[i] != quote { i += 1 }
                    value = text(valueStart, i)
                    if i < n { i += 1 }
                } else {
                    let valueStart = i
                    while i < n && !isSpace(bytes[i]) && bytes[i] != 0x3E && bytes[i] != 0x2F && bytes[i] != 0x3C { i += 1 }
                    value = text(valueStart, i)
                }
            }
            guard let value else { continue }
            if name == "id" {
                if attrs.id == nil { attrs.id = value }
            } else if name == "href" && wantsUseHref {
                if attrs.href == nil { attrs.href = value }
            } else if name == "width" && (wantsSVG || wantsFilter) {
                if attrs.width == nil { attrs.width = value }
            } else if name == "height" && (wantsSVG || wantsFilter) {
                if attrs.height == nil { attrs.height = value }
            } else if name == "viewbox" && wantsSVG {
                if attrs.viewBox == nil { attrs.viewBox = value }
            } else if name == "filterunits" && wantsFilter {
                if attrs.filterUnits == nil { attrs.filterUnits = value }
            }
        }
        return (attrs, selfClosing, i)
    }

    private func checkSVG(_ attrs: Attributes, isRoot: Bool) {
        let width = attrs.width.flatMap(SVGBudget.length)
        let height = attrs.height.flatMap(SVGBudget.length)
        if let width, !lengthWithinSide(width) { rejected = true; return }
        if let height, !lengthWithinSide(height) { rejected = true; return }
        if let raw = attrs.viewBox, let box = SVGBudget.viewBox(raw) {
            for value in [box.x, box.y, box.width, box.height] {
                guard value.isFinite, abs(value) <= PictureFormat.maxDeclaredSide else { rejected = true; return }
            }
            if isRoot { rootViewBox = box }
        }
        if isRoot {
            rootWidth = width
            rootHeight = height
        }
    }

    private func lengthWithinSide(_ length: SVGLengthValue) -> Bool {
        length.value.isFinite && abs(length.value) <= PictureFormat.maxDeclaredSide
    }

    private func fragmentTarget(_ href: String?) -> String? {
        guard let href else { return nil }
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#"), trimmed.count > 1 else { return nil }
        let fragment = String(trimmed.dropFirst())
        return fragment.removingPercentEncoding ?? fragment
    }

    // MARK: Filters

    private func filtersWithinBudget() -> Bool {
        let viewport = viewportSize()
        for node in nodes where node.isFilter {
            let width = node.filterWidth ?? SVGLengthValue(value: 1.2, isPercent: false)
            let height = node.filterHeight ?? SVGLengthValue(value: 1.2, isPercent: false)
            let scaleWidth = filterScale(width, viewport: viewport.width, userSpace: node.filterUnitsUserSpace)
            let scaleHeight = filterScale(height, viewport: viewport.height, userSpace: node.filterUnitsUserSpace)
            guard scaleWidth.isFinite, scaleHeight.isFinite else { return false }
            let area = abs(scaleWidth) * abs(scaleHeight)
            guard area.isFinite, area <= SVGBudget.maxFilterAreaRatio else { return false }
        }
        return true
    }

    private func filterScale(_ length: SVGLengthValue, viewport: Double, userSpace: Bool) -> Double {
        if length.isPercent { return length.value / 100 }
        if userSpace { return viewport > 0 ? length.value / viewport : length.value }
        return length.value
    }

    /// In user units, which a `userSpaceOnUse` filter's size is in: the viewBox's when there is one.
    private func viewportSize() -> (width: Double, height: Double) {
        func side(_ length: SVGLengthValue?, viewBox: Double?, fallback: Double) -> Double {
            if let viewBox, viewBox > 0, viewBox.isFinite { return viewBox }
            if let length, !length.isPercent, length.value.isFinite, length.value > 0 { return length.value }
            return fallback
        }
        return (
            side(rootWidth, viewBox: rootViewBox?.width, fallback: 300),
            side(rootHeight, viewBox: rootViewBox?.height, fallback: 150)
        )
    }

    // MARK: Uses

    private func usesWithinBudget() -> Bool {
        var ids: [String: Int] = [:]
        for (index, node) in nodes.enumerated() {
            if let id = node.id, !id.isEmpty, ids[id] == nil { ids[id] = index }
        }
        let cap = SVGBudget.maxExpandedElements + 1
        var state = [UInt8](repeating: 0, count: nodes.count)
        var depths = [Int](repeating: 0, count: nodes.count)
        var expands = [Int](repeating: 0, count: nodes.count)
        var rejected = false
        func cappedAdd(_ a: Int, _ b: Int) -> Int {
            if a >= cap || b >= cap { return cap }
            let (sum, overflow) = a.addingReportingOverflow(b)
            return overflow || sum > SVGBudget.maxExpandedElements ? cap : sum
        }
        func evaluate(_ index: Int, level: Int) -> (depth: Int, count: Int) {
            if rejected { return (0, 0) }
            if state[index] == 1 { rejected = true; return (0, 0) }
            if state[index] == 2 { return (depths[index], expands[index]) }
            let node = nodes[index]
            let nextLevel = node.isUse ? level + 1 : level
            if nextLevel > SVGBudget.maxUseDepth { rejected = true; return (0, 0) }
            state[index] = 1
            var innerDepth = 0
            var count = 1
            if node.isUse, let target = node.useTarget, let targetIndex = ids[target] {
                let (depth, expanded) = evaluate(targetIndex, level: nextLevel)
                if rejected { return (0, 0) }
                innerDepth = max(innerDepth, depth)
                count = cappedAdd(count, expanded)
            }
            for child in node.children {
                let (depth, expanded) = evaluate(child, level: nextLevel)
                if rejected { return (0, 0) }
                innerDepth = max(innerDepth, depth)
                count = cappedAdd(count, expanded)
            }
            let depth = node.isUse ? innerDepth + 1 : innerDepth
            if depth > SVGBudget.maxUseDepth || count > SVGBudget.maxExpandedElements {
                rejected = true
                return (0, 0)
            }
            state[index] = 2
            depths[index] = depth
            expands[index] = count
            return (depth, count)
        }
        for index in nodes.indices where state[index] == 0 {
            _ = evaluate(index, level: 0)
            if rejected { return false }
        }
        return true
    }

    // MARK: Bytes

    private func matches(_ pattern: [UInt8], at index: Int) -> Bool {
        guard index >= 0, index + pattern.count <= bytes.count else { return false }
        for offset in pattern.indices where bytes[index + offset] != pattern[offset] { return false }
        return true
    }

    private func find(_ pattern: [UInt8], from start: Int) -> Int? {
        guard !pattern.isEmpty, start >= 0 else { return nil }
        var i = start
        while i + pattern.count <= bytes.count {
            if matches(pattern, at: i) { return i }
            i += 1
        }
        return nil
    }

    private func isSpace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C
    }

    private func isNameByte(_ b: UInt8) -> Bool {
        !isSpace(b) && b != 0x2F && b != 0x3E && b != 0x3C && b != 0x3D && b != 0x22 && b != 0x27
    }

    private func lower(_ start: Int, _ end: Int) -> String {
        let a = max(0, min(start, bytes.count))
        let b = max(a, min(end, bytes.count))
        var out: [UInt8] = []
        out.reserveCapacity(b - a)
        var i = a
        while i < b {
            let byte = bytes[i]
            out.append(byte >= 0x41 && byte <= 0x5A ? byte + 0x20 : byte)
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    private func text(_ start: Int, _ end: Int) -> String {
        let a = max(0, min(start, bytes.count))
        let b = max(a, min(end, bytes.count))
        return String(decoding: bytes[a..<b], as: UTF8.self)
    }

    private func localName(_ name: String) -> String {
        if let colon = name.lastIndex(of: ":") { return String(name[name.index(after: colon)...]) }
        return name
    }
}
