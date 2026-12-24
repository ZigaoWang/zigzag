import AppKit
import CryptoKit

/// Parses PDFs in the sandboxed helper (ZigzagPDFRenderer), never in Zigzag; the viewer draws only what this returns.
/// Zigzag holds the bytes only to send and save them. Each PDF gets its own connection and helper process
/// (`XPCPDFLink`), so a PDF that compromises its helper can't reach any other. When a helper dies (crash, or
/// self-termination over a stuck request), its PDF fails. When Foundation can't give each PDF its own helper, the PDF
/// fails at once and WebKit's own viewer shows it, never sharing a helper with another. Where a test gives PDFs one
/// shared helper, a PDF whose request was alone in it fails; one that shared becomes a suspect whose later requests
/// run alone, and fails if the helper dies again during one. A request past its time limit fails its PDF. A failed
/// PDF hands over to WebKit's viewer (`onFail`). PDFs that crashed or stalled a helper are remembered for the session
/// by bytes and source, and fail at once if opened again. The helper serves one request per PDF at a time, so the
/// rest queue here (`Gate`) and a request's timeout only runs while the helper works on it. Images go before page
/// text, and that before find's full-text requests. Across PDFs, `PDFBudget` caps their total bytes and count, and
/// how many open at once.
@MainActor
final class SafePDF {
    nonisolated struct Info: @unchecked Sendable {
        let pageSizes: [CGSize]
        let title: String?
        let outline: [OutlineItem]
        let allowsCopying: Bool
    }

    nonisolated struct OutlineItem: @unchecked Sendable {
        let title: String
        let level: Int
        /// The page it goes to, and how far down that page (nil: its top).
        let page: Int?
        let y: CGFloat?
    }

    /// A page's text: each UTF-16 unit's box on the page (zero for a space with no place), and its links.
    nonisolated struct PageText: @unchecked Sendable {
        let string: NSString
        let boxes: [CGRect]
        let links: [Link]
    }

    nonisolated struct Link: @unchecked Sendable {
        let rect: CGRect
        let url: URL?
        let page: Int?
        let y: CGFloat?
    }

    static let maxInputBytes = PDFLimits.maxInputBytes

    let data: Data
    private(set) var info: Info?
    /// Where the PDF came from, to remember it by if it brings the helper down.
    let source: URL?
    /// Once true, nothing more is asked: the helper couldn't read it, crashed on it, or took too long.
    private(set) var hasFailed = false
    var onFail: (() -> Void)?

    /// How much of each request's time limit in the helper Zigzag waits, and a little more: the helper ends itself
    /// first. Tests make it shorter.
    private let timeScale: Double
    private let budget: PDFBudget
    private let makeLink: () -> PDFLink?
    private var link: PDFLink?
    /// This PDF's share of the budget, once it is admitted.
    private var reservation: PDFReservation?
    /// The helper holds this PDF (`open` answered since it last started).
    private var isOpen = false
    private var opening: Task<Bool, Never>?
    private var isSuspect = false
    private let gate = Gate()

    /// Shared across PDFs: a request takes one turn, a suspect all of them. Caps how many helpers work at once.
    nonisolated static let turns = 6
    nonisolated private static let slots = Slots(turns)

    /// The PDFs that brought the helper down this session: each one's size and digest, and the addresses they came
    /// from. Only in memory.
    private static var harmful: [(count: Int, digest: Task<SHA256.Digest, Never>)] = []
    private static var harmfulSources: Set<URL> = []

    /// A PDF from `url` brought the helper down this session: WebKit's viewer shows it from now on.
    static func broughtDownTheHelper(_ url: URL) -> Bool { harmfulSources.contains(url) }

    convenience init(data: Data, source: URL? = nil, serviceName: String = PDFService.name, timeScale: Double = 1,
                     budget: PDFBudget = .shared) {
        self.init(data: data, source: source, timeScale: timeScale, budget: budget) { XPCPDFLink(serviceName: serviceName) }
    }

    init(data: Data, source: URL? = nil, timeScale: Double = 1, budget: PDFBudget = .shared,
         makeLink: @escaping () -> PDFLink?) {
        self.data = data
        self.source = source
        self.timeScale = timeScale
        self.budget = budget
        self.makeLink = makeLink
    }

    // The connection goes with this object (`XPCPDFLink` invalidates it), and the helper lets the PDF go with it.
    // `close` ends it sooner, when the viewer goes, even while a request still holds this object.

    private var isClosed = false

    /// Its viewer went: the connection ends now, the helper lets the PDF go, and its budget is returned.
    /// Nothing more is asked.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        isOpen = false
        releaseReservation()
        link?.invalidate()
        link = nil
    }

    private func releaseReservation() {
        reservation?.release()
        reservation = nil
    }

    /// Nil until a request reaches it. For tests.
    var helperProcess: pid_t? {
        guard let pid = (link as? XPCPDFLink)?.processIdentifier, pid > 0 else { return nil }
        return pid
    }

    // MARK: Asking

    /// Opens the PDF in the helper. Nil when it can't be read there (not a PDF, locked, past the limits, the open
    /// budget is full, or the helper failed on it): WebKit's viewer shows it instead.
    func open() async -> Info? {
        if let info { return info }
        guard data.count <= Self.maxInputBytes, !hasFailed, !isClosed else { return nil }
        guard await reopen() else { return nil }
        return info
    }

    /// A picture of `rect` (in the page's points as shown) at `scale` pixels a point, or nil. `pictures` is how a
    /// dark page shows its pictures.
    func render(page: Int, rect: CGRect, scale: CGFloat, dark: Bool, pictures: PDFPictures = .asTheyAre) async -> CGImage? {
        let width = Int((rect.width * scale).rounded(.up)), height = Int((rect.height * scale).rounded(.up))
        let tile: RemotePDFTile? = await ask(PDFLimits.renderTime, .picture) { proxy, reply in
            proxy.render(page: page, x: rect.minX, y: rect.minY, width: rect.width, height: rect.height, scale: scale, dark: dark, pictures: pictures.rawValue, reply: reply)
        }
        guard let tile else { return nil }
        // Pixels that don't add up are no answer the helper gives: something else is answering, and the PDF fails.
        guard tile.isWellFormed else { reject(); return nil }
        // At most the size asked for (a pixel more for rounding), checked before it's taken as pixels.
        guard tile.width <= width + 1, tile.height <= height + 1 else { return nil }
        return Self.image(from: tile)
    }

    func text(page: Int) async -> PageText? {
        guard let info, info.pageSizes.indices.contains(page) else { return nil }
        let text: RemotePageText? = await ask(PDFLimits.textTime, .text) { proxy, reply in proxy.text(page: page, reply: reply) }
        guard let text else { return nil }
        guard text.isWellFormed(pages: info.pageSizes.count) else { reject(); return nil }
        return Self.pageText(from: text, pageSize: info.pageSizes[page])
    }

    /// Every page's text, for find: some pages at a time, so pictures of the pages you scroll to go in between. Nil when
    /// the helper sends none, including when it has too much for its document budget: that is a limit, not a malformed
    /// reply, and the PDF stays open.
    func strings() async -> [String]? {
        guard let info, !hasTooMuchText else { return nil }
        let pages = info.pageSizes.count
        var strings: [String] = [], left = PDFLimits.maxDocumentText
        while strings.count < pages {
            let first = strings.count, count = min(PDFLimits.stringsBatch, pages - first), budget = left
            let reply: RemotePDFStrings? = await ask(PDFLimits.stringsTime, .find) { proxy, reply in
                proxy.strings(from: first, count: count, budget: budget, reply: reply)
            }
            guard let reply else { return nil }
            guard reply.isWellFormed(pages: count, maxText: left) else { reject(); return nil }
            // Not asked again: each search would read it all once more.
            guard let some = reply.strings else { hasTooMuchText = true; return nil }
            left -= some.reduce(0) { $0 + $1.utf16.count }
            strings += some
        }
        return strings
    }

    private var hasTooMuchText = false

    // MARK: Taking the answers

    /// The helper's pixels as an image. Nothing here decodes anything.
    nonisolated static func image(from tile: RemotePDFTile) -> CGImage? {
        guard tile.isWellFormed, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: tile.pixels as CFData) else { return nil }
        return CGImage(width: tile.width, height: tile.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: tile.width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    nonisolated static func info(from remote: RemotePDFInfo) -> Info? {
        guard let pageSizes = remote.checkedPageSizes() else { return nil }
        let outline = remote.outline.map {
            OutlineItem(title: $0.title, level: $0.level, page: $0.page >= 0 ? $0.page : nil, y: $0.y.isNaN ? nil : $0.y)
        }
        let title = remote.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Info(pageSizes: pageSizes, title: title?.isEmpty == false ? title : nil, outline: outline, allowsCopying: remote.allowsCopying)
    }

    /// A link may cover at most this much of its page: one over most of it would open on any click there.
    nonisolated static let maxLinkShare = 0.5

    /// `pageSize`: the page's size as shown, to leave out links that cover most of it.
    nonisolated static func pageText(from remote: RemotePageText, pageSize: CGSize? = nil) -> PageText {
        // Read whole boxes only: a box is four Float32s, and half of one isn't a place.
        let values = remote.boxes.littleEndianFloat32s
        let boxes: [CGRect] = (0..<(values.count / 4)).map { box in
            let index = box * 4
            return CGRect(x: CGFloat(values[index]), y: CGFloat(values[index + 1]),
                          width: CGFloat(values[index + 2]), height: CGFloat(values[index + 3]))
        }
        let page = pageSize.map { CGRect(origin: .zero, size: $0) }
        let links = remote.links.compactMap { link -> Link? in
            let url = link.url.flatMap(URL.init(string:))
            guard url != nil || link.page >= 0 else { return nil }
            if let page {
                let covered = CGRect(x: link.x, y: link.y, width: link.width, height: link.height).intersection(page)
                if !covered.isNull, covered.width * covered.height > page.width * page.height * maxLinkShare { return nil }
            }
            return Link(rect: CGRect(x: link.x, y: link.y, width: link.width, height: link.height), url: url,
                        page: url == nil ? link.page : nil, y: link.pageY.isNaN ? nil : link.pageY)
        }
        return PageText(string: remote.string as NSString, boxes: boxes, links: links)
    }

    // MARK: The helper

    /// The PDF sent to the helper (again, if it started afresh since); the same sending shared by everyone waiting.
    /// One not yet admitted waits for its turn to open, then reserves its bytes and a document slot.
    private func reopen() async -> Bool {
        if isOpen { return true }
        if let opening { return await opening.value }
        let task = Task { @MainActor [self] () -> Bool in
            await budget.acquireOpen()
            defer { budget.releaseOpen() }
            guard !hasFailed, !isClosed else { return false }
            if reservation == nil {
                guard budget.reserve(bytes: data.count) else { return false }
                reservation = PDFReservation(budget: budget, bytes: data.count)
            }
            if await isKnownHarmful() { fail(harmful: false); return false }
            let data = self.data
            let remote: RemotePDFInfo? = await ask(PDFLimits.openTime, .open) { proxy, reply in
                proxy.open(data) { reply($0, true) }
            }
            guard let remote, let info = Self.info(from: remote),
                  self.info == nil || self.info?.pageSizes == info.pageSizes else {
                fail(harmful: false)
                return false
            }
            self.info = info
            isOpen = true
            return true
        }
        opening = task
        let opened = await task.value
        opening = nil
        return opened
    }

    private enum Outcome<T: Sendable>: Sendable {
        /// The helper's answer, and whether it still had the PDF.
        case answered(T?, held: Bool)
        /// The connection broke: the helper went (`interrupted`), or couldn't be reached at all.
        case broken(interrupted: Bool)
        case timedOut
        /// The answer wasn't of the one class asked for: the helper isn't answering as it does.
        case wrongClass
    }

    /// One request, in its turn: this PDF's one request in the helper (`gate`), then a turn there. Opens the PDF in
    /// the helper first when it isn't there.
    private func ask<T: NSObject & Sendable>(_ limit: TimeInterval, _ priority: Gate.Priority,
                                  _ request: @escaping @Sendable (PDFRendering, @escaping @Sendable (T?, Bool) -> Void) -> Void) async -> T? {
        let opens = priority == .open
        var sent = 0
        while sent < 3 {
            guard !hasFailed, !isClosed else { return nil }
            if !opens, !isOpen { guard await reopen() else { return nil } }
            await gate.enter(priority)
            // While it waited, the helper may have started afresh without the PDF, or the PDF failed.
            guard !hasFailed, !isClosed, opens || isOpen else { gate.leave(); continue }
            guard let link = currentLink() else { gate.leave(); fail(harmful: false); return nil }
            sent += 1
            let alone = isSuspect
            let weight = alone ? Self.turns : 1
            await Self.slots.acquire(weight)
            let turn = Turn(self, in: link.helper)
            let outcome = await send(link, limit, request)
            turn.end()
            Self.slots.release(weight)
            gate.leave()
            // Closed while it was in the helper: whatever came back has nowhere to go.
            guard !isClosed else { return nil }
            switch outcome {
            case .answered(let value, let held):
                if alone { isSuspect = false }
                // The helper started afresh since the PDF was sent: again, once it has it.
                guard held else { isOpen = false; continue }
                return value
            case .broken(let interrupted):
                isOpen = false
                // No helper to be had: nothing this PDF did.
                guard interrupted else { fail(harmful: false); return nil }
                // Alone in the helper (always true with its own helper), so it's the cause. Failing now also avoids a
                // quick restart, which the system delays for seconds.
                if alone || !turn.sharedTheHelper { fail(harmful: true); return nil }
                isSuspect = true
            case .timedOut:
                // The helper terminates itself over it (taking a shared helper's other requests with it).
                fail(harmful: true)
                return nil
            case .wrongClass:
                reject()
                return nil
            }
        }
        return nil
    }

    private func send<T: NSObject & Sendable>(_ link: PDFLink, _ limit: TimeInterval,
                                   _ request: @escaping @Sendable (PDFRendering, @escaping @Sendable (T?, Bool) -> Void) -> Void) async -> Outcome<T> {
        let once = AnswerOnce()
        let wait = limit * timeScale + (timeScale < 1 ? 0 : 3)
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<Outcome<T>, Never>) in
            let finish: @Sendable (Outcome<T>) -> Void = { outcome in
                if once.claim() { continuation.resume(returning: outcome) }
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + wait) { finish(.timedOut) }
            link.send({ proxy in
                request(proxy) { value, held in
                    // Exactly the class asked for, read from the object itself: the reply's type is only what the
                    // helper was meant to send.
                    if let value, !Self.isExactly(value, T.self) { finish(.wrongClass); return }
                    finish(.answered(value, held: held))
                }
            },
                      failed: { interrupted in finish(.broken(interrupted: interrupted)) })
        }
        if case .broken = outcome { drop(link) }
        return outcome
    }

    /// Whether `object` is of `type` itself, asked of the object at run time rather than taken from its static type.
    nonisolated static func isExactly(_ object: AnyObject, _ type: AnyClass) -> Bool {
        guard let actual: AnyClass = object_getClass(object) else { return false }
        return ObjectIdentifier(actual) == ObjectIdentifier(type)
    }

    /// The helper answered with something it never sends: this PDF fails, and asks nothing more of it.
    private func reject() {
        Diagnostics.note("PDF helper sent a malformed reply")
        fail(harmful: false)
    }

    private func currentLink() -> PDFLink? {
        if let link { return link }
        guard let made = makeLink() else { return nil }
        link = made
        return made
    }

    /// A connection that broke goes; the next request makes a fresh one, which starts the helper again.
    private func drop(_ broken: PDFLink) {
        guard link === broken else { return }
        link = nil
        broken.invalidate()
    }

    /// Whether these bytes brought the helper down before. Only hashed when one the same size did.
    private func isKnownHarmful() async -> Bool {
        let count = data.count
        let digests = Self.harmful.filter { $0.count == count }.map(\.digest)
        guard !digests.isEmpty else { return false }
        let data = self.data
        let digest = await Task.detached(priority: .userInitiated) { SHA256.hash(data: data) }.value
        for known in digests { if await known.value == digest { return true } }
        return false
    }

    /// `harmful`: it crashed or stalled the helper, and is remembered so it never does again this session.
    private func fail(harmful: Bool) {
        guard !hasFailed else { return }
        if harmful {
            // Hashed off the main thread (up to `maxInputBytes`); a check meanwhile waits for it.
            let data = self.data
            Self.harmful.append((data.count, Task.detached(priority: .userInitiated) { SHA256.hash(data: data) }))
            if let source { Self.harmfulSources.insert(source) }
        }
        hasFailed = true
        isOpen = false
        releaseReservation()
        link?.invalidate()
        link = nil
        onFail?()
    }
}

/// Shared across open PDFs: caps their bytes and document count, and how many may be opening in their helpers at
/// once. A PDF past either cap isn't opened (WebKit's viewer shows it); one past the opening limit waits its turn.
nonisolated final class PDFBudget: @unchecked Sendable {
    static let shared = PDFBudget(maxOpenBytes: PDFLimits.maxOpenBytes, maxDocuments: PDFLimits.maxOpenDocuments,
                                  maxConcurrentOpens: PDFLimits.maxConcurrentOpens)

    let maxOpenBytes: Int
    let maxDocuments: Int
    let maxConcurrentOpens: Int
    private let lock = NSLock()
    private var reservedBytes = 0
    private var documents = 0
    private var opening = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(maxOpenBytes: Int, maxDocuments: Int, maxConcurrentOpens: Int) {
        self.maxOpenBytes = maxOpenBytes
        self.maxDocuments = maxDocuments
        self.maxConcurrentOpens = max(maxConcurrentOpens, 1)
    }

    /// Reserves `bytes` and a document slot for a new open PDF; false when either cap is full.
    func reserve(bytes: Int) -> Bool {
        lock.withLock {
            guard bytes >= 0, bytes <= maxOpenBytes - reservedBytes, documents < maxDocuments else { return false }
            reservedBytes += bytes
            documents += 1
            return true
        }
    }

    /// Gives back a reservation made by `reserve(bytes:)`.
    func release(bytes: Int) {
        lock.withLock {
            reservedBytes -= bytes
            documents -= 1
        }
    }

    /// Waits for a turn to open a PDF in its helper, at most `maxConcurrentOpens` at once.
    func acquireOpen() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let now = lock.withLock { () -> Bool in
                if waiting.isEmpty, opening < maxConcurrentOpens {
                    opening += 1
                    return true
                }
                waiting.append(continuation)
                return false
            }
            if now { continuation.resume() }
        }
    }

    /// Frees the opening turn, handing it to the next waiting PDF.
    func releaseOpen() {
        let next = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            guard !waiting.isEmpty else { opening -= 1; return nil }
            return waiting.removeFirst()
        }
        next?.resume()
    }
}

/// Holds an open PDF's share of `PDFBudget`; releasing it returns the bytes and document slot, once.
nonisolated final class PDFReservation: @unchecked Sendable {
    private let budget: PDFBudget
    private let bytes: Int
    private let lock = NSLock()
    private var released = false

    init(budget: PDFBudget, bytes: Int) {
        self.budget = budget
        self.bytes = bytes
    }

    func release() {
        let now = lock.withLock { () -> Bool in
            guard !released else { return false }
            released = true
            return true
        }
        if now { budget.release(bytes: bytes) }
    }

    deinit { release() }
}

/// One request at a time for each PDF: the helper answers them one at a time anyway, so the rest wait here, where
/// their clocks haven't started. The most urgent waiting goes next, in the order asked among equals.
@MainActor
private final class Gate {
    enum Priority: Int {
        case find, text, picture, open
    }

    private var busy = false
    private var waiting: [(priority: Priority, continuation: CheckedContinuation<Void, Never>)] = []

    func enter(_ priority: Priority) async {
        guard busy else { busy = true; return }
        await withCheckedContinuation { waiting.append((priority, $0)) }
    }

    /// Hands the turn to the most urgent waiting, the first asked among equals; or frees it.
    func leave() {
        var next: Int?
        for index in waiting.indices where next.map({ waiting[index].priority.rawValue > waiting[$0].priority.rawValue }) ?? true {
            next = index
        }
        guard let next else { busy = false; return }
        waiting.remove(at: next).continuation.resume()
    }
}

/// A request in a helper, and whether another PDF's request shared the helper while it ran; a request that was alone
/// caused a crash. `helper` nil: the shared helper.
@MainActor
private final class Turn {
    private static var open: [Turn] = []
    private let owner: ObjectIdentifier
    private let helper: UUID?
    private(set) var sharedTheHelper = false

    init(_ document: SafePDF, in helper: UUID?) {
        owner = ObjectIdentifier(document)
        self.helper = helper
        for other in Self.open where other.owner != owner && other.helper == helper {
            other.sharedTheHelper = true
            sharedTheHelper = true
        }
        Self.open.append(self)
    }

    func end() { Self.open.removeAll { $0 === self } }
}

/// One connection to the PDF helper. `failed` is called when it breaks before the answer comes: true when the
/// helper went (crashed, or ended itself), false when it couldn't be reached at all.
nonisolated protocol PDFLink: AnyObject, Sendable {
    func send(_ request: @escaping @Sendable (PDFRendering) -> Void, failed: @escaping @Sendable (Bool) -> Void)
    func invalidate()
    /// Nil when sharing the one helper.
    var helper: UUID? { get }
}

extension PDFLink {
    nonisolated var helper: UUID? { nil }
}

/// The helper over XPC. Each connection gets its own process: the service allows multiple instances
/// (`_MultipleInstances` in Info.plist), each picked by a UUID set before the connection starts, as WebKit does for
/// its XPC services. The process ends with the connection.
nonisolated final class XPCPDFLink: PDFLink, @unchecked Sendable {
    private let connection: NSXPCConnection
    let helper: UUID?

    /// `ownHelper` false uses the shared helper (tests compare the two). The app asks for its own: where Foundation no
    /// longer answers `_setUUID:`, init returns nil and the PDF fails over to WebKit's viewer instead.
    convenience init?(serviceName: String, ownHelper: Bool = true) {
        let connection = NSXPCConnection(serviceName: serviceName)
        var helper: UUID?
        if ownHelper {
            guard let own = WebKitPrivateAPI.ownInstanceUUID(for: connection) else { return nil }
            helper = own
        }
        self.init(connection, helper: helper)
    }

    /// A helper reached by an endpoint rather than by name: tests' stand-ins.
    convenience init(endpoint: NSXPCListenerEndpoint) {
        self.init(NSXPCConnection(listenerEndpoint: endpoint), helper: nil)
    }

    private init(_ connection: NSXPCConnection, helper: UUID?) {
        self.connection = connection
        self.helper = helper
        connection.remoteObjectInterface = PDFService.interface()
        connection.resume()
        // An own helper ends with the connection; sent first since XPC keeps message order. Not sent to the shared
        // helper, which serves the next PDF.
        if helper != nil {
            (connection.remoteObjectProxyWithErrorHandler { _ in } as? PDFRendering)?.ownInstance()
        }
    }

    /// 0 until a message reaches it.
    var processIdentifier: pid_t { connection.processIdentifier }

    /// The helper keeps each connection's PDF (up to `PDFLimits.maxInputBytes`) until the connection goes.
    deinit { connection.invalidate() }

    func send(_ request: @escaping @Sendable (PDFRendering) -> Void, failed: @escaping @Sendable (Bool) -> Void) {
        // Interrupted (the helper crashed or ended itself) or invalid (it can't be found): every request waiting on
        // it hears so here. So does one whose reply wasn't the one class allowed for it (`NSXPCConnectionReplyInvalid`),
        // which XPC drops before it gets here: that PDF fails.
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
            failed((error as NSError).code == NSXPCConnectionInterrupted)
        }) as? PDFRendering else { failed(false); return }
        request(proxy)
    }

    func invalidate() { connection.invalidate() }
}

/// True for the first caller only.
nonisolated private final class AnswerOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool { lock.withLock { if claimed { return false }; claimed = true; return true } }
}
