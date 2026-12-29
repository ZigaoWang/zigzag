import AppKit
import Darwin
import ImageIO

// Zigzag's picture helper: reads the pictures websites send, in the App Sandbox with no network and no files, and
// hands back plain pixels (PictureService.swift). Only Zigzag itself can reach it: an XPC service bundled in the app
// is visible to that app alone.

/// Reads one picture into pixels.
enum PictureReader {
    static func read(_ data: Data, maxSide requested: Int, limits: PictureLimits = .icon) -> DecodedPicture? {
        let maxSide = min(max(requested, 1), limits.maxSide)
        guard let format = PictureFormat.sniff(data, limits: limits), limits.allows(format) else { return nil }
        if format == .svg { return readSVG(data, maxSide: maxSide) }
        return readBitmap(data, format: format, maxSide: maxSide, limits: limits)
    }

    private static func readBitmap(_ data: Data, format: PictureFormat, maxSide: Int, limits: PictureLimits) -> DecodedPicture? {
        guard let expected = format.imageIOType else { return nil }
        let options = [kCGImageSourceTypeIdentifierHint: expected, kCGImageSourceShouldCache: false] as CFDictionary
        // ImageIO must read it as the same kind the bytes said: a PNG name on a PDF's bytes is never read as a PDF.
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            CGImageSourceGetType(source) as String? == expected
        else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        // An icon file holds several sizes: the largest, scaled down to fit. A GIF's first frame.
        var sizes: [(index: Int, pixels: Int)] = []
        for index in 0..<(format == .ico ? min(count, 64) : 1) {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                let pixels = PictureFormat.sourcePixels(width: width, height: height, limit: limits.maxSourcePixels)
            else { continue }
            sizes.append((index, pixels))
        }
        guard let pick = sizes.max(by: { $0.pixels < $1.pixels }) else { return nil }
        let thumbnail =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
            ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, pick.index, thumbnail) else { return nil }
        let width = min(image.width, maxSide), height = min(image.height, maxSide)
        return pixels(width: width, height: height, pointWidth: Double(width), pointHeight: Double(height), isVector: false, limits: limits) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// An SVG, drawn by AppKit at its own size, scaled down to fit `maxSide`, or at `maxSide` when it has no size.
    private static func readSVG(_ data: Data, maxSide: Int) -> DecodedPicture? {
        guard SVGBudget.allows(data), HelperMemory.isWithinBudget() else { return nil }
        guard let image = NSImage(data: data), !image.representations.isEmpty,
            // Only AppKit's SVG reader: whatever else NSImage could make of the bytes isn't drawn.
            image.representations.allSatisfy({ String(describing: type(of: $0)).localizedCaseInsensitiveContains("svg") }),
            HelperMemory.isWithinBudget()
        else { return nil }
        let size = image.size
        guard PictureFormat.declaredSizeIsSane(width: size.width, height: size.height) else { return nil }
        let scale = Double(maxSide) / max(size.width, size.height)
        let width = max(1, min(maxSide, Int((size.width * scale).rounded())))
        let height = max(1, min(maxSide, Int((size.height * scale).rounded())))
        return pixels(width: width, height: height, pointWidth: size.width, pointHeight: size.height, isVector: true) { context in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Draws into a fresh RGBA bitmap and hands its bytes back.
    private static func pixels(
        width: Int, height: Int, pointWidth: Double, pointHeight: Double, isVector: Bool,
        limits: PictureLimits = .icon, draw: (CGContext) -> Void
    ) -> DecodedPicture? {
        let bytes = width * height * 4
        // Bitmaps are bounded by their pixel limits; a large backup background is more than this budget.
        guard !isVector || HelperMemory.isWithinBudget(needed: bytes),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        draw(context)
        guard !isVector || HelperMemory.isWithinBudget(), let base = context.data else { return nil }
        let picture = DecodedPicture(
            pixels: Data(bytes: base, count: bytes), width: width, height: height,
            pointWidth: pointWidth, pointHeight: pointHeight, isVector: isVector)
        return picture.isWellFormed(limits) ? picture : nil
    }
}

/// How much the helper may hold before it fails pictures rather than the Mac's memory: its own physical footprint
/// stays well under this for ordinary icons, and a drawing that needs more is turned away like any unreadable one.
enum HelperMemory {
    static let limit: UInt64 = 256 * 1024 * 1024

    /// Whether the helper's footprint, plus `needed` more bytes for the picture at hand, stays under the limit.
    static func isWithinBudget(needed: Int = 0) -> Bool {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return true }
        let footprint = info.phys_footprint
        guard footprint <= limit else { return false }
        let extra = UInt64(max(needed, 0))
        return extra <= limit - footprint
    }
}

final class Decoder: NSObject, PictureDecoding {
    /// How long one picture may take once it's being read. A decoder stuck past it (a picture made to hang it) ends
    /// the helper; Zigzag starts it again and asks again for the others that were in it.
    static let limit: TimeInterval = 5
    /// A backup's background: inside the 16 s the app waits for it.
    static let largeLimit: TimeInterval = 15

    /// A few pictures read at a time, the rest waiting their turn: the clock for each starts when it's read, so a
    /// burst of them (every tab's icon at launch) never ends the helper by waiting alone.
    static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .utility
        return queue
    }()

    func decode(_ data: Data, maxSide: Int, reply: @escaping @Sendable (DecodedPicture?) -> Void) {
        read(data, maxSide: maxSide, limits: .icon, reply: reply)
    }

    func decodeLarge(_ data: Data, maxSide: Int, reply: @escaping @Sendable (DecodedPicture?) -> Void) {
        read(data, maxSide: maxSide, limits: .large, reply: reply)
    }

    private func read(_ data: Data, maxSide: Int, limits: PictureLimits, reply: @escaping @Sendable (DecodedPicture?) -> Void) {
        Self.queue.addOperation {
            let done = Flag()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (limits == .large ? Self.largeLimit : Self.limit)) {
                if !done.isSet { exit(0) }
            }
            let picture = autoreleasepool { PictureReader.read(data, maxSide: maxSide, limits: limits) }
            done.set()
            reply(picture)
        }
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

final class Listener: NSObject, NSXPCListenerDelegate {
    let lifetime = HelperLifetime()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = PictureService.interface()
        connection.exportedObject = Decoder()
        lifetime.opened(connection)
        connection.resume()
        return true
    }
}

let delegate = Listener()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
