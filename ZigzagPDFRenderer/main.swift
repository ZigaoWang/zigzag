import AppKit
import PDFKit

// Zigzag's PDF helper: renders PDFs in the App Sandbox with no network or file access, answering in plain numbers,
// strings and pixels (PDFService.swift). An XPC service bundled in the app, reachable only by Zigzag. One PDF per
// connection, and each connection gets its own instance (`_MultipleInstances` in Info.plist), so a malicious PDF
// reaches no other. A request past its time limit (a PDF that hangs PDFKit) kills the helper and that PDF fails
// (SafePDF.swift).

/// One PDF, and the answers about it.
final class Renderer: NSObject, PDFRendering, @unchecked Sendable {
    /// One request at a time for each PDF, in the order asked: PDFKit's document isn't shared between threads here.
    private let queue = DispatchQueue(label: "wang.zigao.zigzag.pdfrenderer.document", qos: .userInitiated)
    private var document: PDFDocument?
    /// Each page's shown size, as `open` measured it.
    private var sizes: [CGSize] = []
    /// Where each page asked for dark paints its pictures, found once (`PictureAreas`), kept within a bounded cache.
    private var pictures = PictureAreaCache()
    /// The document's text budget, shared across its `text` and `strings` requests.
    private var textBudget = PDFLimits.TextBudget()

    func ownInstance() { Listener.shared.isOwnInstance() }

    func open(_ data: Data, reply: @escaping @Sendable (RemotePDFInfo?) -> Void) {
        run(PDFLimits.openTime) { [self] in
            document = nil
            sizes = []
            pictures.clear()
            textBudget = PDFLimits.TextBudget()
            #if DEBUG
            // Tests only: a PDF that brings the helper down, and one that keeps it busy, to see each fail alone.
            if data.starts(with: Data("%PDF-ZIGZAG-TEST-CRASH".utf8)) { exit(1) }
            if data.starts(with: Data("%PDF-ZIGZAG-TEST-SLOW".utf8)) { Thread.sleep(forTimeInterval: 4) }
            #endif
            guard data.count <= PDFLimits.maxInputBytes, Self.looksLikePDF(data),
                  let document = PDFDocument(data: data), !document.isLocked,
                  (1...PDFLimits.maxPages).contains(document.pageCount) else { reply(nil); return }
            var sizes: [CGSize] = []
            sizes.reserveCapacity(document.pageCount)
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { reply(nil); return }
                // A form to fill in: Zigzag's viewer only shows its fields, so it's left to WebKit's viewer, where they
                // can be typed into. Declining is how the viewer hands a PDF back.
                if page.annotations.contains(where: { $0.type?.hasSuffix("Widget") == true }) { reply(nil); return }
                let size = Self.shownBox(of: page).size
                let side = 1.0...PDFLimits.maxPageSide
                guard side.contains(size.width), side.contains(size.height) else { reply(nil); return }
                sizes.append(size)
            }
            self.document = document
            self.sizes = sizes
            var packed = Data(capacity: sizes.count * 16)
            for size in sizes {
                withUnsafeBytes(of: Double(size.width)) { packed.append(contentsOf: $0) }
                withUnsafeBytes(of: Double(size.height)) { packed.append(contentsOf: $0) }
            }
            let title = (document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
                .map(PDFLimits.clippedTitle)
            reply(RemotePDFInfo(pageCount: sizes.count, sizes: packed, title: title, outline: outline(of: document),
                                allowsCopying: document.allowsCopying))
        }
    }

    func render(page index: Int, x: Double, y: Double, width: Double, height: Double, scale: Double, dark: Bool, pictures look: Int,
                reply: @escaping @Sendable (RemotePDFTile?, Bool) -> Void) {
        run(PDFLimits.renderTime) { [self] in
            guard let document else { reply(nil, false); return }
            guard sizes.indices.contains(index), let page = document.page(at: index),
                  [x, y, width, height, scale].allSatisfy(\.isFinite), scale > 0, scale <= PDFLimits.maxScale else { reply(nil, true); return }
            let size = sizes[index]
            let rect = CGRect(x: x, y: y, width: width, height: height).intersection(CGRect(origin: .zero, size: size))
            let pixelWidth = Int((rect.width * scale - 0.01).rounded(.up)), pixelHeight = Int((rect.height * scale - 0.01).rounded(.up))
            guard !rect.isNull, (1...PDFLimits.maxTileSide).contains(pixelWidth), (1...PDFLimits.maxTileSide).contains(pixelHeight),
                  pixelWidth * pixelHeight <= PDFLimits.maxTilePixels,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: pixelWidth * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { reply(nil, true); return }
            context.interpolationQuality = .high
            // The page's shown space has y going up from its bottom: the rect's bottom edge is at the bitmap's.
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -rect.minX, y: -(size.height - rect.maxY))
            var kept: [[CGPoint]] = []
            if dark {
                if let found = pictures.shapes(for: index) {
                    kept = found
                } else {
                    kept = PictureAreas.find(on: page, size: size)
                    pictures.store(kept, for: index)
                }
            }
            Self.draw(page, dark: dark, keeping: kept, pictures: PDFPictures(rawValue: look) ?? .asTheyAre, in: context)
            guard let base = context.data else { reply(nil, true); return }
            let tile = RemotePDFTile(pixels: Data(bytes: base, count: pixelWidth * pixelHeight * 4), width: pixelWidth, height: pixelHeight)
            reply(tile.isWellFormed ? tile : nil, true)
        }
    }

    func text(page index: Int, reply: @escaping @Sendable (RemotePageText?, Bool) -> Void) {
        run(PDFLimits.textTime) { [self] in
            guard let document else { reply(nil, false); return }
            guard sizes.indices.contains(index), let page = document.page(at: index) else { reply(nil, true); return }
            guard !textBudget.isExceeded else { reply(nil, true); return }
            let height = sizes[index].height
            let transform = page.transform(for: .cropBox)
            /// From the page's own space to its shown space, y going down.
            func shown(_ rect: CGRect) -> CGRect {
                let up = rect.applying(transform)
                return CGRect(x: up.minX, y: height - up.maxY, width: up.width, height: up.height)
            }
            let string = Self.string(of: page)
            let units = (string as NSString).length
            guard textBudget.take(units) else { reply(nil, true); return }
            var boxes = Data(capacity: units * 16)
            func add(_ rect: CGRect) {
                for value in [rect.minX, rect.minY, rect.width, rect.height] {
                    withUnsafeBytes(of: Float32(value.isFinite ? value : 0)) { boxes.append(contentsOf: $0) }
                }
            }
            // One bound for each composed-character run, not a selection per UTF-16 unit: PDFKit counts its
            // character bounds without the line breaks `page.string` has, so those don't advance the bound.
            let characters = string as NSString
            var bound = 0, unit = 0
            while unit < units {
                let character = characters.character(at: unit)
                if character == 10 || character == 13 {
                    add(.zero)
                    unit += 1
                    continue
                }
                let run = characters.rangeOfComposedCharacterSequence(at: unit)
                let box = page.characterBounds(at: bound)
                bound += 1
                let rect = box.isNull || box.isInfinite || box.width <= 0 || box.height <= 0 ? .zero : shown(box)
                let length = min(max(run.length, 1), units - unit)
                for _ in 0..<length { add(rect) }
                unit += length
            }
            var links: [RemoteLink] = []
            for annotation in page.annotations where annotation.type == "Link" {
                guard links.count < PDFLimits.maxLinks else { break }
                let rect = shown(annotation.bounds)
                guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { continue }
                if let url = annotation.url ?? (annotation.action as? PDFActionURL)?.url {
                    links.append(RemoteLink(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height,
                                            url: String(url.absoluteString.prefix(8192)), page: -1, pageY: .nan))
                } else if let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination,
                          let place = place(of: destination, in: document) {
                    links.append(RemoteLink(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height,
                                            url: nil, page: place.page, pageY: place.y))
                }
            }
            let text = RemotePageText(string: string, boxes: boxes, links: links)
            reply(text.isWellFormed(pages: sizes.count) ? text : nil, true)
        }
    }

    func strings(reply: @escaping @Sendable (RemotePDFStrings?, Bool) -> Void) {
        run(PDFLimits.stringsTime) { [self] in
            guard let document else { reply(nil, false); return }
            guard let strings = PDFLimits.documentStrings(count: sizes.count, budget: &textBudget, page: { index in
                document.page(at: index).map(Self.string(of:)) ?? ""
            }) else { reply(RemotePDFStrings.tooMuch, true); return }
            reply(RemotePDFStrings(strings), true)
        }
    }

    // MARK: Reading

    /// Runs a request in its turn. One that takes past `limit` ends the helper: whatever stuck it can't be stopped.
    private func run(_ limit: TimeInterval, _ work: @escaping @Sendable () -> Void) {
        queue.async {
            let done = Flag()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + limit) {
                if !done.isSet { exit(0) }
            }
            autoreleasepool { work() }
            done.set()
        }
    }

    /// A PDF's header within its first kilobyte, as readers allow; anything else isn't read at all.
    static func looksLikePDF(_ data: Data) -> Bool {
        let head = data.prefix(1024)
        return head.range(of: Data("%PDF-".utf8)) != nil
    }

    /// The page's crop box, rotated as it's shown, from the origin.
    static func shownBox(of page: PDFPage) -> CGRect {
        let box = page.bounds(for: .cropBox).applying(page.transform(for: .cropBox)).standardized
        return CGRect(origin: .zero, size: box.size)
    }

    /// The page's text, cut at the limit: `text` and `strings` always agree on it.
    static func string(of page: PDFPage) -> String {
        let string = (page.string ?? "") as NSString
        guard string.length > PDFLimits.maxPageText else { return string as String }
        return string.substring(with: string.rangeOfComposedCharacterSequences(for: NSRange(location: 0, length: PDFLimits.maxPageText - 8)))
    }

    /// Draws the page on white paper, rotated as it's shown; dark: its brightness flipped against a soft grey (white
    /// paper to #1C1C1E, black ink to #E3E3E3), then drawn again in color blending, which puts back each color's own
    /// hue and strength on the new brightness. A diagram's blue box stays blue, only darker. The pictures in `kept`
    /// (shapes in the page's shown space, from `PictureAreas`) are then drawn again as they are, so a photo is never
    /// a negative, and then dimmed or turned to grays if `pictures` says so.
    static func draw(_ page: PDFPage, dark: Bool, keeping kept: [[CGPoint]] = [], pictures: PDFPictures = .asTheyAre, in context: CGContext) {
        let area = context.boundingBoxOfClipPath
        context.saveGState()
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(area)
        page.draw(with: .cropBox, to: context)
        if dark {
            context.setBlendMode(.difference)
            context.setFillColor(CGColor(gray: 0.89, alpha: 1))
            context.fill(area)
            context.setBlendMode(.color)
            page.draw(with: .cropBox, to: context)
            let shown = kept.filter { Self.bounds(of: $0).intersects(area) }
            if !shown.isEmpty {
                context.setBlendMode(.normal)
                context.beginPath()
                for shape in shown {
                    context.addLines(between: shape)
                    context.closePath()
                }
                context.clip()
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(area)
                page.draw(with: .cropBox, to: context)
                switch pictures {
                case .asTheyAre: break
                case .dimmed:
                    context.setFillColor(CGColor(gray: 0, alpha: 1 - PDFPictures.dimmedBrightness))
                    context.fill(area)
                case .grayscale:
                    // A gray over them in saturation blending leaves each pixel's brightness and takes its color.
                    context.setBlendMode(.saturation)
                    context.setFillColor(CGColor(gray: 0.5, alpha: 1))
                    context.fill(area)
                }
            }
        }
        context.restoreGState()
    }

    static func bounds(of shape: [CGPoint]) -> CGRect {
        let xs = shape.map(\.x), ys = shape.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .null }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Where a destination goes: its page, and how far down the page as shown (NaN for the page's top).
    private func place(of destination: PDFDestination, in document: PDFDocument) -> (page: Int, y: Double)? {
        guard let page = destination.page else { return nil }
        let index = document.index(for: page)
        guard sizes.indices.contains(index) else { return nil }
        let point = destination.point
        guard point.y != kPDFDestinationUnspecifiedValue, point.y.isFinite else { return (index, .nan) }
        let x = point.x == kPDFDestinationUnspecifiedValue || !point.x.isFinite ? 0 : point.x
        let up = CGPoint(x: x, y: point.y).applying(page.transform(for: .cropBox))
        return (index, min(max(sizes[index].height - up.y, 0), sizes[index].height))
    }

    /// The contents, in reading order, each heading with how deep it sits.
    private func outline(of document: PDFDocument) -> [RemoteOutlineEntry] {
        var entries: [RemoteOutlineEntry] = []
        func add(_ item: PDFOutline, level: Int) {
            guard level <= 64 else { return }
            for i in 0..<item.numberOfChildren {
                guard entries.count < PDFLimits.maxOutline, let child = item.child(at: i) else { return }
                let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                let place = destination.flatMap { self.place(of: $0, in: document) }
                entries.append(RemoteOutlineEntry(title: PDFLimits.clippedTitle(child.label ?? ""), level: level,
                                                  page: place?.page ?? -1, y: place?.y ?? .nan))
                add(child, level: level + 1)
            }
        }
        if let root = document.outlineRoot { add(root, level: 0) }
        return entries
    }
}

/// Where a page paints pictures, for dark pages to leave them as they are. The page's content streams, and any
/// forms they draw, are read here a token at a time: the transform `q`, `Q` and `cm` build up, and at each image
/// (`Do` of an Image XObject, or an inline `BI`…`EI`) the square it fills, through that transform. Form XObjects
/// are read inside, with their `/Matrix`. Stencil masks (`/ImageMask`) paint in the ink's color as text does, so
/// they go dark with it. Each shape is in the page's shown space, y going up from its bottom, as `Renderer.draw`
/// draws.
///
/// A picture over more than `pagePart` of the page is the page itself, a scan, and goes dark with the rest. At most
/// `maxAreas` pictures a page, `time` seconds, and `PDFLimits.maxPictureScanBytes`/`Tokens` in all; a page past
/// any keeps the ones found so far. Reading a token at a time lets the deadline and budgets stop a single huge
/// stream or inline image too, not just the gaps between operators.
nonisolated enum PictureAreas {
    static let maxAreas = 200
    static let time: TimeInterval = 2
    static let pagePart = 0.9
    static let maxFormDepth = 8
    static let maxForms = 500
    static let maxSaved = 1024

    static func find(on page: PDFPage, size: CGSize) -> [[CGPoint]] {
        guard let pageRef = page.pageRef else { return [] }
        let scan = Scan(shown: page.transform(for: .cropBox), size: size)
        let content = CGPDFContentStreamCreateWithPage(pageRef)
        scan.read(content)
        return withExtendedLifetime(scan) { scan.shapes }
    }

    private static func numbers(_ array: CGPDFArrayRef) -> [CGFloat]? {
        let count = CGPDFArrayGetCount(array)
        guard count <= 6 else { return nil }
        var values = [CGPDFReal](repeating: 0, count: count)
        for i in 0..<count {
            guard CGPDFArrayGetNumber(array, i, &values[i]), values[i].isFinite else { return nil }
        }
        return values
    }

    private static func isMask(_ dictionary: CGPDFDictionaryRef, keys: [String]) -> Bool {
        keys.contains { key in
            var value: CGPDFBoolean = 0
            return CGPDFDictionaryGetBoolean(dictionary, key, &value) && value != 0
        }
    }

    private static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0 || byte == 9 || byte == 10 || byte == 12 || byte == 13 || byte == 32
    }

    private static func isDelimiter(_ byte: UInt8) -> Bool {
        switch byte {
        case 40, 41, 60, 62, 91, 93, 123, 125, 47, 37: return true // ( ) < > [ ] { } / %
        default: return false
        }
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 48...57: return byte - 48
        case 65...70: return byte - 55
        case 97...102: return byte - 87
        default: return nil
        }
    }

    private final class Scan {
        let shown: CGAffineTransform
        let page: CGRect
        let deadline = CFAbsoluteTimeGetCurrent() + PictureAreas.time
        var ctm = CGAffineTransform.identity
        var saved: [CGAffineTransform] = []
        /// How deep `saved` was as the form being read began: it can't restore past that.
        var floor = 0
        /// `q`s past `maxSaved`, which their `Q`s answer without restoring anything.
        var lost = 0
        var depth = 0
        var forms = 0
        var shapes: [[CGPoint]] = []
        var scannedBytes = 0
        var tokens = 0

        init(shown: CGAffineTransform, size: CGSize) {
            self.shown = shown
            page = CGRect(origin: .zero, size: size)
        }

        var isTimeUp: Bool { CFAbsoluteTimeGetCurrent() > deadline }
        var isDone: Bool {
            shapes.count >= PictureAreas.maxAreas || tokens >= PDFLimits.maxPictureScanTokens
                || scannedBytes > PDFLimits.maxPictureScanBytes || isTimeUp
        }

        /// Reads one content stream's streams in order, unless the byte budget is spent.
        func read(_ content: CGPDFContentStreamRef) {
            guard !isDone, let streams = CGPDFContentStreamGetStreams(content) else { return }
            let count = CFArrayGetCount(streams)
            var data = Data()
            for index in 0..<count {
                if isDone { break }
                let stream = unsafeBitCast(CFArrayGetValueAtIndex(streams, index), to: CGPDFStreamRef.self)
                guard let piece = load(stream) else { break }
                data.append(piece)
                // Streams in a content array read as one, with whitespace between.
                if index + 1 < count { data.append(0x20) }
            }
            guard !data.isEmpty else { return }
            data.withUnsafeBytes { raw in
                var parser = Parser(scan: self, content: content, bytes: raw)
                parser.run()
            }
        }

        /// A stream's decoded bytes, cut at what's left of the page's byte budget.
        private func load(_ stream: CGPDFStreamRef) -> Data? {
            let remaining = PDFLimits.maxPictureScanBytes - scannedBytes
            guard remaining >= 0 else { return nil }
            if let dictionary = CGPDFStreamGetDictionary(stream) {
                var length: CGPDFInteger = 0
                if CGPDFDictionaryGetInteger(dictionary, "Length", &length) {
                    guard length >= 0, length <= remaining else { return nil }
                }
            }
            var format = CGPDFDataFormat.raw
            guard let copied = CGPDFStreamCopyData(stream, &format) else { return nil }
            // The pictures in a long stream's first part are still found.
            let data = (copied as Data).prefix(remaining)
            scannedBytes += data.count
            return data
        }

        private func apply(_ command: String, operands: [Operand], content: CGPDFContentStreamRef) {
            switch command {
            case "q":
                if saved.count < PictureAreas.maxSaved { saved.append(ctm) } else { lost += 1 }
            case "Q":
                if lost > 0 { lost -= 1 } else if saved.count > floor { ctm = saved.removeLast() }
            case "cm":
                let tail = operands.suffix(6)
                guard tail.count == 6 else { return }
                var values = [CGFloat](repeating: 0, count: 6)
                for (index, operand) in tail.enumerated() {
                    guard case .number(let value) = operand, value.isFinite else { return }
                    values[index] = CGFloat(value)
                }
                let matrix = CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
                ctm = matrix.concatenating(ctm)
            case "Do":
                guard let operand = operands.last, case .name(let name) = operand else { return }
                var stream: CGPDFStreamRef?
                var subtype: UnsafePointer<CChar>?
                let object = name.withCString { CGPDFContentStreamGetResource(content, "XObject", $0) }
                guard let object, CGPDFObjectGetValue(object, .stream, &stream), let stream,
                      let dictionary = CGPDFStreamGetDictionary(stream),
                      CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { return }
                switch String(cString: subtype) {
                case "Image":
                    if !PictureAreas.isMask(dictionary, keys: ["ImageMask"]) { add() }
                case "Form":
                    guard depth < PictureAreas.maxFormDepth, forms < PictureAreas.maxForms else { return }
                    forms += 1
                    var matrix = CGAffineTransform.identity
                    var array: CGPDFArrayRef?
                    if CGPDFDictionaryGetArray(dictionary, "Matrix", &array), let array {
                        guard let values = PictureAreas.numbers(array), values.count == 6 else { return }
                        matrix = CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
                    }
                    var resources: CGPDFDictionaryRef?
                    _ = CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources)
                    // Without resources of its own, a form uses those of whatever draws it: the stream's own dictionary
                    // stands in, holding none, and each name is looked for in the parent stream's (`content`) next.
                    let inner = CGPDFContentStreamCreateWithStream(stream, resources ?? dictionary, content)
                    // A form draws inside its own `q`…`Q`: what it leaves saved, or tries to restore past, is its own.
                    let (ctm, saved, floor, lost) = (self.ctm, self.saved, self.floor, self.lost)
                    self.ctm = matrix.concatenating(ctm)
                    self.floor = saved.count
                    self.lost = 0
                    depth += 1
                    read(inner)
                    depth -= 1
                    (self.ctm, self.saved, self.floor, self.lost) = (ctm, saved, floor, lost)
                default:
                    return
                }
            default:
                return
            }
        }

        /// The unit square an image fills, as the page is shown, unless it's (nearly) the whole page or nothing.
        func add() {
            let transform = ctm.concatenating(shown)
            var shape = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)].map { $0.applying(transform) }
            guard shape.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return }
            let seen = Renderer.bounds(of: shape).intersection(page)
            guard !seen.isNull, seen.width * seen.height >= 1,
                  seen.width * seen.height <= PictureAreas.pagePart * page.width * page.height else { return }
            // All one way round, so overlapping pictures add up under the nonzero rule instead of cutting holes.
            if transform.a * transform.d - transform.b * transform.c < 0 { shape.reverse() }
            shapes.append(shape)
        }

        private enum Operand {
            case number(Double)
            case name(String)
            case other
        }

        private enum Token {
            case number(Double)
            case name(String)
            case boolean(Bool)
            case other
            case command(String)
        }

        /// Reads a content stream's tokens, checking budgets and the deadline as it goes.
        private struct Parser {
            let scan: Scan
            let content: CGPDFContentStreamRef
            let bytes: UnsafeRawBufferPointer
            var index = 0
            var operands: [Operand] = []

            mutating func run() {
                while index < bytes.count && !scan.isDone {
                    guard let token = nextToken() else { return }
                    switch token {
                    case .number(let value):
                        operands.append(.number(value))
                    case .name(let name):
                        operands.append(.name(name))
                    case .boolean, .other:
                        operands.append(.other)
                    case .command(let command):
                        if command == "BI" {
                            operands.removeAll(keepingCapacity: true)
                            guard inlineImage() else { return }
                        } else {
                            scan.apply(command, operands: operands, content: content)
                            operands.removeAll(keepingCapacity: true)
                        }
                    }
                }
            }

            private mutating func nextToken() -> Token? {
                guard skipSpaceAndComments(), !scan.isDone, index < bytes.count else { return nil }
                scan.tokens += 1
                let byte = bytes[index]
                if byte == UInt8(ascii: "(") || byte == UInt8(ascii: "[") || byte == UInt8(ascii: "<") {
                    if byte == UInt8(ascii: "<"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "<") {
                        index += 2
                        skipDictionary()
                    } else if byte == UInt8(ascii: "<") {
                        index += 1
                        skipHexString()
                    } else if byte == UInt8(ascii: "(") {
                        index += 1
                        skipLiteralString()
                    } else {
                        index += 1
                        skipArray()
                    }
                    return .other
                }
                if byte == UInt8(ascii: "/") {
                    index += 1
                    return .name(readName())
                }
                if byte == UInt8(ascii: ")") || byte == UInt8(ascii: "]") || byte == UInt8(ascii: ">")
                    || byte == UInt8(ascii: "{") || byte == UInt8(ascii: "}") {
                    index += 1
                    return .other
                }
                let text = readRegularToken()
                guard !text.isEmpty else {
                    index += 1
                    return .other
                }
                if let value = Self.parseNumber(text) { return .number(value) }
                if text == "true" { return .boolean(true) }
                if text == "false" { return .boolean(false) }
                if text == "null" { return .other }
                return .command(text)
            }

            private mutating func skipSpaceAndComments() -> Bool {
                var steps = 0
                while index < bytes.count {
                    if (steps & 0xFF) == 0 && scan.isDone { return false }
                    steps += 1
                    let byte = bytes[index]
                    if PictureAreas.isWhitespace(byte) {
                        index += 1
                    } else if byte == UInt8(ascii: "%") {
                        index += 1
                        while index < bytes.count && bytes[index] != 10 && bytes[index] != 13 {
                            if (steps & 0xFF) == 0 && scan.isDone { return false }
                            steps += 1
                            index += 1
                        }
                    } else {
                        break
                    }
                }
                return !scan.isDone
            }

            private mutating func readRegularToken() -> String {
                let start = index
                while index < bytes.count {
                    let byte = bytes[index]
                    if PictureAreas.isWhitespace(byte) || PictureAreas.isDelimiter(byte) { break }
                    index += 1
                }
                return String(decoding: bytes[start..<index], as: UTF8.self)
            }

            private mutating func readName() -> String {
                var decoded: [UInt8] = []
                while index < bytes.count {
                    let byte = bytes[index]
                    if PictureAreas.isWhitespace(byte) || PictureAreas.isDelimiter(byte) { break }
                    if byte == UInt8(ascii: "#"), index + 2 < bytes.count,
                       let high = PictureAreas.hexValue(bytes[index + 1]), let low = PictureAreas.hexValue(bytes[index + 2]) {
                        decoded.append(high << 4 | low)
                        index += 3
                    } else {
                        decoded.append(byte)
                        index += 1
                    }
                }
                return String(decoding: decoded, as: UTF8.self)
            }

            private static func parseNumber(_ text: String) -> Double? {
                guard let first = text.utf8.first else { return nil }
                let digit = first >= UInt8(ascii: "0") && first <= UInt8(ascii: "9")
                guard digit || first == UInt8(ascii: "+") || first == UInt8(ascii: "-") || first == UInt8(ascii: ".") else { return nil }
                guard let value = Double(text), value.isFinite else { return nil }
                return value
            }

            private mutating func skipLiteralString() {
                var depth = 1
                var steps = 0
                while index < bytes.count, depth > 0 {
                    if (steps & 0xFF) == 0 && scan.isDone { index = bytes.count; return }
                    steps += 1
                    let byte = bytes[index]
                    index += 1
                    if byte == UInt8(ascii: "\\") {
                        if index < bytes.count {
                            if bytes[index] == 13, index + 1 < bytes.count, bytes[index + 1] == 10 { index += 1 }
                            index += 1
                        }
                    } else if byte == UInt8(ascii: "(") {
                        depth += 1
                    } else if byte == UInt8(ascii: ")") {
                        depth -= 1
                    }
                }
            }

            private mutating func skipHexString() {
                var steps = 0
                while index < bytes.count {
                    if (steps & 0xFF) == 0 && scan.isDone { index = bytes.count; return }
                    steps += 1
                    let byte = bytes[index]
                    index += 1
                    if byte == UInt8(ascii: ">") { return }
                }
            }

            private mutating func skipArray() {
                while index < bytes.count {
                    if scan.isDone { index = bytes.count; return }
                    guard skipSpaceAndComments(), index < bytes.count else { return }
                    if bytes[index] == UInt8(ascii: "]") {
                        index += 1
                        return
                    }
                    scan.tokens += 1
                    skipElement()
                }
            }

            private mutating func skipDictionary() {
                while index < bytes.count {
                    if scan.isDone { index = bytes.count; return }
                    guard skipSpaceAndComments(), index < bytes.count else { return }
                    if bytes[index] == UInt8(ascii: ">"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: ">") {
                        index += 2
                        return
                    }
                    scan.tokens += 1
                    skipElement()
                }
            }

            private mutating func skipElement() {
                guard index < bytes.count else { return }
                let byte = bytes[index]
                if byte == UInt8(ascii: "(") {
                    index += 1
                    skipLiteralString()
                } else if byte == UInt8(ascii: "/") {
                    index += 1
                    _ = readName()
                } else if byte == UInt8(ascii: "[") {
                    index += 1
                    skipArray()
                } else if byte == UInt8(ascii: "<") {
                    if index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "<") {
                        index += 2
                        skipDictionary()
                    } else {
                        index += 1
                        skipHexString()
                    }
                } else if byte == UInt8(ascii: "]") || byte == UInt8(ascii: ")") || byte == UInt8(ascii: ">")
                    || byte == UInt8(ascii: "{") || byte == UInt8(ascii: "}") {
                    index += 1
                } else {
                    let start = index
                    _ = readRegularToken()
                    if index == start { index += 1 }
                }
            }

            /// `BI` starts an inline image: read its dictionary to `ID`, then its data to `EI`.
            private mutating func inlineImage() -> Bool {
                var expectingKey = true
                var key = ""
                var mask = false
                while index < bytes.count && !scan.isDone {
                    guard let token = nextToken() else { return false }
                    if case .command(let command) = token, command == "ID" {
                        if index < bytes.count, PictureAreas.isWhitespace(bytes[index]) {
                            let first = bytes[index]
                            index += 1
                            if first == 13, index < bytes.count, bytes[index] == 10 { index += 1 }
                        }
                        return scanInlineImage(mask: mask)
                    }
                    if expectingKey {
                        if case .name(let name) = token {
                            key = name
                            expectingKey = false
                        }
                    } else {
                        if case .boolean(let value) = token, value, key == "IM" || key == "ImageMask" { mask = true }
                        expectingKey = true
                        key = ""
                    }
                }
                return false
            }

            private mutating func scanInlineImage(mask: Bool) -> Bool {
                if index + 1 < bytes.count, bytes[index] == UInt8(ascii: "E"), bytes[index + 1] == UInt8(ascii: "I"),
                   index + 2 == bytes.count || PictureAreas.isWhitespace(bytes[index + 2]) || PictureAreas.isDelimiter(bytes[index + 2]) {
                    index += 2
                    if !mask { scan.add() }
                    return true
                }
                var i = index
                var steps = 0
                while i + 2 < bytes.count {
                    if (steps & 0xFF) == 0 && scan.isDone { index = bytes.count; return false }
                    steps += 1
                    if PictureAreas.isWhitespace(bytes[i]),
                       bytes[i + 1] == UInt8(ascii: "E"), bytes[i + 2] == UInt8(ascii: "I"),
                       i + 3 == bytes.count || PictureAreas.isWhitespace(bytes[i + 3]) || PictureAreas.isDelimiter(bytes[i + 3]) {
                        index = i + 3
                        if !mask { scan.add() }
                        return true
                    }
                    i += 1
                }
                index = bytes.count
                return false
            }
        }
    }
}


final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

/// Accepts Zigzag's connections. A per-PDF helper (told by `ownInstance`) ends when its connection closes; the shared
/// helper stays for the next PDF while Zigzag runs (`HelperLifetime`).
final class Listener: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    static let shared = Listener()
    let lifetime = HelperLifetime()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = PDFService.interface()
        connection.exportedObject = Renderer()
        lifetime.opened(connection)
        connection.resume()
        return true
    }

    func isOwnInstance() { lifetime.endWithLastConnection() }
}

let listener = NSXPCListener.service()
listener.delegate = Listener.shared
listener.resume()
