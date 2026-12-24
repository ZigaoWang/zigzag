import AppKit

/// Page pictures made ready for the screen ahead of time, off the main thread: decoded, drawn in the window's colors
/// and no bigger than they're shown. Handed a page's picture as it is, Core Animation decodes it and converts its
/// colors on the main thread as it first draws it, which held the tab overview's first frame back by as much as a
/// tenth of a second, and every new picture cost a little more the next time.
enum ReadyPictures {
    /// How a picture shows: in a card, at most a desk card's width, or filling the page area as it flies.
    enum Size { case card, full }

    private final class Entry {
        let image: CGImage
        let full: Bool
        init(image: CGImage, full: Bool) {
            self.image = image
            self.full = full
        }
    }

    /// Kept on the picture itself, so a ready copy goes exactly when its picture does (the tab took a new one, or
    /// closed).
    nonisolated(unsafe) private static var key: UInt8 = 0
    private static func entry(of image: NSImage) -> Entry? { objc_getAssociatedObject(image, &key) as? Entry }

    /// The ready copy of `image`, if there's one big enough for `size`.
    static func copy(of image: NSImage, for size: Size) -> CGImage? {
        guard let entry = entry(of: image), size == .card || entry.full else { return nil }
        return entry.image
    }

    /// Whether `image` has a ready copy big enough for `size`.
    static func isReady(_ image: NSImage, for size: Size) -> Bool { copy(of: image, for: size) != nil }

    /// Lets go of a picture's ready copy: it's made again when it's next needed.
    static func forget(_ image: NSImage) { objc_setAssociatedObject(image, &key, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }

    /// `packed` is `image` compressed: a card's copy of the one is the other's too, with nothing drawn again. One as big
    /// as the whole picture goes with it, or nothing would be saved.
    static func carry(from image: NSImage?, to packed: NSImage) {
        guard let image, let entry = entry(of: image), !entry.full else { return }
        objc_setAssociatedObject(packed, &key, entry, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// Makes ready copies of `images` for showing in `window`, off the main thread, all at once, then calls
    /// `completion` on the main thread. Their blankness is noted on the way, so asking it later costs nothing.
    static func prepare(_ images: [NSImage], for size: Size, in window: NSWindow?, qos: DispatchQoS.QoSClass = .userInitiated,
                        completion: @escaping () -> Void) {
        var seen = Set<ObjectIdentifier>()
        let wanted = images.filter { !isReady($0, for: size) && seen.insert(ObjectIdentifier($0)).inserted }
        let sources = wanted.map { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        guard sources.contains(where: { $0 != nil }) else { completion(); return }
        let scale = window?.backingScaleFactor ?? 2
        let width = size == .full ? nil : Int(ceil(Tokens.Metric.deskCardMaxWidth * scale))
        let space = colorSpace(of: window)
        nonisolated(unsafe) let done = completion
        DispatchQueue.global(qos: qos).async {
            var made = [(CGImage, Bool)?](repeating: nil, count: sources.count)
            made.withUnsafeMutableBufferPointer { buffer in
                nonisolated(unsafe) let out = buffer
                DispatchQueue.concurrentPerform(iterations: sources.count) { i in
                    guard let source = sources[i], let image = render(source, width: width, in: space) else { return }
                    out[i] = (image, TabThumbnailView.isBlank(image))
                }
            }
            let results = made
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for (i, picture) in wanted.enumerated() {
                        guard let (image, blank) = results[i] else { continue }
                        // Smaller than a card's picture, it's the whole of it, and good for flying too.
                        let entry = Entry(image: image, full: size == .full || image.width >= (sources[i]?.width ?? 0))
                        objc_setAssociatedObject(picture, &key, entry, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                        TabThumbnailView.remember(picture, blank: blank)
                    }
                    done()
                }
            }
        }
    }

    /// A tab's new picture, in place of one the tab overview has shown: its card's copy is made now, in the background,
    /// so the overview doesn't wait for it as it opens. Pictures it never showed are left alone. True when it started.
    @discardableResult
    static func renew(_ picture: NSImage?, replacing old: NSImage?, in window: NSWindow?, completion: (() -> Void)? = nil) -> Bool {
        guard let picture, let old, picture !== old, isReady(old, for: .card), !isReady(picture, for: .card) else { return false }
        prepare([picture], for: .card, in: window, qos: .utility) { completion?() }
        return true
    }

    /// A page's picture as WebKit gives it (read back from the GPU, in the screen's colors) drawn once into a plain
    /// bitmap off the main thread, then handed to `completion` on the main thread: as an NSImage of the same size
    /// whose bitmap is that one, and the bitmap itself. Nil when it couldn't be drawn.
    static func settle(_ image: NSImage, in window: NSWindow?, completion: @escaping @MainActor (NSImage?, CGImage?) -> Void) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { completion(nil, nil); return }
        let widest = image.representations.map(\.pixelsWide).max() ?? 0
        let scale = widest > 0 ? CGFloat(widest) / size.width : (window?.backingScaleFactor ?? 2)
        let pixels = (width: max(1, Int((size.width * scale).rounded())), height: max(1, Int((size.height * scale).rounded())))
        let space = colorSpace(of: window)
        nonisolated(unsafe) let source = image
        nonisolated(unsafe) let done = completion
        DispatchQueue.global(qos: .userInitiated).async {
            let made = draw(source, width: pixels.width, height: pixels.height, in: space)
            nonisolated(unsafe) let result = made
            DispatchQueue.main.async {
                MainActor.assumeIsolated { done(result.map { NSImage(cgImage: $0, size: size) }, result) }
            }
        }
    }

    /// `settle` for a page wider than its picture is kept: as `width` points across, and compressed at its own size,
    /// with what it's of; no compressed copy of one with see-through parts.
    static func settle(wide image: NSImage, to width: CGFloat, about: SnapshotStore.Kept, in window: NSWindow?,
                       completion: @escaping @MainActor (NSImage?, CGImage?, Data?) -> Void) {
        let size = image.size
        guard size.width > width, size.height > 0 else {
            settle(image, in: window) { completion($0, $1, nil) }
            return
        }
        let widest = image.representations.map(\.pixelsWide).max() ?? 0
        let scale = widest > 0 ? CGFloat(widest) / size.width : (window?.backingScaleFactor ?? 2)
        let pixels = (width: max(1, Int((size.width * scale).rounded())), height: max(1, Int((size.height * scale).rounded())))
        let kept = NSSize(width: width, height: size.height * width / size.width)
        let space = colorSpace(of: window)
        nonisolated(unsafe) let source = image
        nonisolated(unsafe) let done = completion
        DispatchQueue.global(qos: .userInitiated).async {
            let whole = draw(source, width: pixels.width, height: pixels.height, in: space)
            nonisolated(unsafe) let small = whole.flatMap { render($0, width: Int((width * scale).rounded()), in: space) }
            let sharp = whole.flatMap { SwipeSnapshots.isOpaque($0) ? SnapshotStore.jpeg($0, quality: 0.85, about: about) : nil }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { done(small.map { NSImage(cgImage: $0, size: kept) }, small, sharp) }
            }
        }
    }

    /// `image` drawn whole into a bitmap `width` by `height` pixels in `space`. Off the main thread.
    nonisolated static func draw(_ image: NSImage, width: Int, height: Int, in space: CGColorSpace) -> CGImage? {
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
            ?? CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info) else { return nil }
        context.interpolationQuality = .medium
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// The colors the window is drawn in, so Core Animation has nothing to convert; plain sRGB when it's another
    /// kind of space a bitmap can't be drawn in.
    static func colorSpace(of window: NSWindow?) -> CGColorSpace {
        let space = (window?.colorSpace ?? window?.screen?.colorSpace ?? NSScreen.main?.colorSpace)?.cgColorSpace
        if let space, space.model == .rgb { return space }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    /// `source` decoded into a bitmap in `space`, `width` pixels across at most (nil: its own size), in the pixel
    /// order the screen uses. Drawn in bands at once, one per core, so even a whole page's picture is quick.
    nonisolated static func render(_ source: CGImage, width: Int?, in space: CGColorSpace) -> CGImage? {
        guard source.width > 0, source.height > 0 else { return nil }
        let w = min(width ?? source.width, source.width)
        let h = max(1, Int((CGFloat(source.height) * CGFloat(w) / CGFloat(source.width)).rounded()))
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let space = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) != nil
            ? space : CGColorSpace(name: CGColorSpace.sRGB)!
        let bytesPerRow = (w * 4 + 63) / 64 * 64
        guard let data = CFDataCreateMutable(nil, bytesPerRow * h) else { return nil }
        CFDataSetLength(data, bytesPerRow * h)
        guard let base = CFDataGetMutableBytePtr(data) else { return nil }
        nonisolated(unsafe) let pixels = base
        let bands = max(1, min(ProcessInfo.processInfo.activeProcessorCount, h / 96))
        DispatchQueue.concurrentPerform(iterations: bands) { band in
            // Rows run down from the picture's top; each band draws the whole picture, placed so its own rows land.
            let top = band * h / bands, bottom = (band + 1) * h / bands
            guard let context = CGContext(data: pixels + top * bytesPerRow, width: w, height: bottom - top, bitsPerComponent: 8,
                                          bytesPerRow: bytesPerRow, space: space, bitmapInfo: info) else { return }
            context.interpolationQuality = .medium
            context.draw(source, in: CGRect(x: 0, y: -CGFloat(h - bottom), width: CGFloat(w), height: CGFloat(h)))
        }
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }
}

/// What WebKit's `takeSnapshot` calls back. WebKit can call it from inside its own work, a closing page's teardown
/// among it (with no picture), and more than once: it keeps the picture and nothing else, and `use` gets it once, on
/// the next turn of the main loop, where it can look at its tab, views and tokens safely.
nonisolated enum SnapshotReply {
    static func later(_ use: @escaping @MainActor (NSImage?) -> Void) -> @Sendable (NSImage?, (any Error)?) -> Void {
        let reply = Reply(use)
        #if DEBUG
        debugLast = reply.handler
        #endif
        return reply.handler
    }

    private final class Reply: @unchecked Sendable {
        private let lock = NSLock()
        private var use: (@MainActor (NSImage?) -> Void)?
        init(_ use: @escaping @MainActor (NSImage?) -> Void) { self.use = use }
        var handler: @Sendable (NSImage?, (any Error)?) -> Void {
            { image, _ in
                self.lock.lock()
                let use = self.use
                self.use = nil
                self.lock.unlock()
                guard let use else { return }
                let picture = Picture(image: image)
                DispatchQueue.main.async { MainActor.assumeIsolated { use(picture.image) } }
            }
        }
    }

    private struct Picture: @unchecked Sendable { let image: NSImage? }

    #if DEBUG
    /// Scripted checks: the last handler given to WebKit, to call as WebKit would.
    nonisolated(unsafe) static var debugLast: (@Sendable (NSImage?, (any Error)?) -> Void)?
    #endif
}
