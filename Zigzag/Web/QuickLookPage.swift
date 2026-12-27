import AppKit
import os
import QuickLookUI
import UniformTypeIdentifiers
import WebKit

/// Office and Apple documents in a tab (#566), read-only, in macOS's own Quick Look view: zigzag://quicklook?url=<the
/// file>. The address bar shows the file's own address. A local file opens as it is; one from the web is fetched
/// again with the tab's cookies, as the PDF viewer does, into a private temporary folder, marked as downloaded, and
/// shown from there. A file sent as an attachment downloads as before.
///
/// The page under the viewer is a blank of Zigzag's own that runs nothing, so Back, Forward, history and reopening
/// work as for any page. Quick Look reads the file out of process, in macOS's sandboxed previewers, exactly as
/// Finder's preview does: Zigzag only hands it the file.
@MainActor
enum QuickLookPage {
    nonisolated static let host = "quicklook"
    /// Past this, a file from the web downloads as it would without the viewer.
    nonisolated static let maxBytes = 200 << 20

    /// The documents shown here, by name: Word, Excel, PowerPoint, Pages, Numbers, Keynote and rich text.
    nonisolated static let extensions: Set<String> = ["doc", "docx", "dotx", "xls", "xlsx", "xltx", "ppt", "pptx", "potx", "ppsx",
                                                      "pages", "numbers", "key", "rtf", "rtfd"]
    /// The same, as the web sends them, with the name each is saved under when its address has none.
    nonisolated static let mimeTypes: [String: String] = [
        "application/msword": "doc",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "docx",
        "application/vnd.ms-excel": "xls",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "xlsx",
        "application/vnd.ms-powerpoint": "ppt",
        "application/vnd.openxmlformats-officedocument.presentationml.presentation": "pptx",
        "application/vnd.apple.pages": "pages", "application/x-iwork-pages-sffpages": "pages",
        "application/vnd.apple.numbers": "numbers", "application/x-iwork-numbers-sffnumbers": "numbers",
        "application/vnd.apple.keynote": "key", "application/x-iwork-keynote-sffkey": "key",
        "application/rtf": "rtf", "text/rtf": "rtf",
    ]
    /// Types a server sends any file as: the name at the address says what it is.
    nonisolated static let genericMimeTypes: Set<String> = ["", "application/octet-stream", "binary/octet-stream", "application/x-download",
                                                            "application/download", "application/zip", "application/x-zip-compressed"]

    nonisolated static func isDocumentName(_ name: String) -> Bool {
        extensions.contains((name as NSString).pathExtension.lowercased())
    }

    nonisolated static func documentType(_ type: UTType) -> Bool {
        type.preferredFilenameExtension.map { extensions.contains($0.lowercased()) } ?? false
    }

    // MARK: Addresses

    /// Where the viewer shows a file. `name`: what a file from the web is called, when its address doesn't say.
    nonisolated static func address(for source: URL, name: String? = nil) -> URL {
        FilePages.address(host: host, for: source, extra: name.map { [("name", $0)] } ?? [])
    }

    nonisolated static func source(of page: URL?) -> URL? {
        FilePages.source(of: page, host: host, schemes: ["file", "http", "https"])
    }

    /// The file's name: a local file's own, else the one the server gave, else the address's, always ending in the
    /// document's extension, so Quick Look knows what it is.
    nonisolated static func name(of page: URL?) -> String {
        guard let source = source(of: page) else { return "" }
        let given = FilePages.value("name", in: page, host: host).map(DownloadManager.safeFilename)
        let own = source.lastPathComponent.removingPercentEncoding ?? source.lastPathComponent
        if source.isFileURL { return own }
        return [given, own].compactMap { $0 }.first { isDocumentName($0) } ?? given ?? (own.isEmpty || own == "/" ? "Document" : own)
    }

    /// A local file that opens here when a tab goes to it.
    nonisolated static func showsFile(_ url: URL) -> Bool {
        url.isFileURL && isDocumentName(url.path)
    }

    /// Whether a web page's response is a document for the viewer: a whole reply to a GET, not an attachment, not
    /// past `maxBytes`, sent as one of the types or as any file at a document's address. The name it's saved under,
    /// or nil.
    nonisolated static func shows(_ response: URLResponse, isGet: Bool) -> String? {
        guard isGet, let url = response.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        if let http = response as? HTTPURLResponse {
            guard http.statusCode == 200 else { return nil }
            let disposition = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
            if disposition.hasPrefix("attachment") { return nil }
        }
        if response.expectedContentLength > Int64(maxBytes) { return nil }
        let mime = (response.mimeType ?? "").lowercased()
        let suggested = HistoryStore.suggestedName(of: response).map(DownloadManager.safeFilename)
        let named = [suggested, url.lastPathComponent].compactMap { $0 }.first(where: isDocumentName)
        if let ext = mimeTypes[mime] {
            let base = (suggested ?? url.lastPathComponent).isEmpty ? "Document" : (suggested ?? url.lastPathComponent)
            return named ?? (base == "/" ? "Document" : base) + "." + ext
        }
        return genericMimeTypes.contains(mime) ? named : nil
    }

    /// Whether the viewer's own fetch got a web page, such as the site's sign-in, and not the document.
    nonisolated static func isWebPage(type: String?) -> Bool {
        ["text/html", "application/xhtml+xml"].contains((type ?? "").lowercased())
    }

    // MARK: Serving

    /// The page under the viewer: the file's name as its title, the viewer's color, nothing else.
    static func serve(_ task: any WKURLSchemeTask, in webView: WKWebView) {
        guard let url = task.request.url, source(of: url) != nil else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let page = "<!doctype html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<meta http-equiv=\"Content-Security-Policy\" content=\"\(FolderPage.policy)\">\n"
            + "<title>\(MarkdownHTML.escape(name(of: url)))</title>\n<style>\n\(PageStyle.variables(theme: HistoryPage.theme(for: webView)))"
            + "html { background: var(--bg); }</style>\n</head>\n<body></body>\n</html>\n"
        let data = Data(page.utf8)
        let headers = ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count), "Content-Security-Policy": FolderPage.policy,
                       "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }
}

/// Copies of web documents while tabs show them, each in a folder of its own, readable only by you. One goes when its
/// tab leaves it, or when Zigzag quits.
nonisolated struct DocumentCopies: Sendable {
    static let shared = DocumentCopies(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Quick Look", isDirectory: true),
                                       privateFolder: Paths.support.appendingPathComponent("Caches/Private Documents", isDirectory: true))

    let folder: URL
    /// Private windows' copies, in Zigzag's own data so a launch can empty it: no other copy of Zigzag uses it.
    let privateFolder: URL
    /// The folders of the copies there are now.
    private let kept = OSAllocatedUnfairLock(initialState: Set<URL>())

    init(folder: URL, privateFolder: URL) {
        self.folder = folder
        self.privateFolder = privateFolder
    }

    func write(_ data: Data, named name: String, isPrivate: Bool) -> URL? {
        removeOld()
        let manager = FileManager.default
        var root = isPrivate ? privateFolder : folder
        let own = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = own.appendingPathComponent(DownloadManager.safeFilename(name))
        kept.withLock { _ = $0.insert(own) }
        do {
            try manager.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            if isPrivate {
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? root.setResourceValues(values)
            }
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            remove(file)
            return nil
        }
    }

    func remove(_ copy: URL) {
        let own = copy.deletingLastPathComponent()
        kept.withLock { _ = $0.remove(own) }
        try? FileManager.default.removeItem(at: own)
    }

    /// At quit, when tabs are still open.
    func removeAll() {
        let all = kept.withLock { folders in
            let all = folders
            folders = []
            return all
        }
        for own in all { try? FileManager.default.removeItem(at: own) }
    }

    /// Copies a crash left: a private window's all go, any other after a day.
    func cleanUpAtLaunch() {
        try? FileManager.default.removeItem(at: privateFolder)
        removeOld()
    }

    private func removeOld() {
        let manager = FileManager.default
        guard let old = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey]) else { return }
        // By name: the listing can spell their path another way.
        let shown = kept.withLock { Set($0.map(\.lastPathComponent)) }
        for own in old where !shown.contains(own.lastPathComponent)
            && ((try? own.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast) < Date().addingTimeInterval(-86_400) {
            try? manager.removeItem(at: own)
        }
    }
}

/// The document in Quick Look's own view, under a slim header: its name, Open in its app, and Show in Finder for a
/// file on your Mac or Download for one from the web.
@MainActor
final class QuickLookViewerView: NSView {
    let source: URL
    let name: String
    private let isPrivate: Bool
    private let profile: UUID
    /// The file Quick Look shows: the local file, or the one it links to, or the copy of a web file.
    private(set) var file: URL?
    /// A web file's bytes, to download as they came, held only when its copy couldn't be written.
    private(set) var data: Data?
    private(set) var preview: QLPreviewView?
    private var loading: Task<Void, Never>?

    private let header: FileHeaderView
    private let spinner = Spinner()
    private let message = Label(String(localized: "This document couldn’t be shown.", comment: "Shown in a tab in place of an Office or Apple document Quick Look couldn't open, under the bar with its name."),
                                font: Tokens.Font.body(), color: Tokens.Color.textTertiary)

    /// Download for a web file with no bytes in hand (its fetch failed): the tab downloads it from its page.
    var onDownloadFromPage: (() -> Void)?
    /// The site sent an error or a web page in place of the document, or couldn't be reached.
    var onFetchFailed: (() -> Void)?

    static let headerHeight = FileHeaderView.height

    init(source: URL, name: String, isPrivate: Bool, profile: UUID = Profile.defaultID) {
        self.source = source
        self.name = name
        self.isPrivate = isPrivate
        self.profile = profile
        header = FileHeaderView(source: source, name: name, place: source.isFileURL ? .finder : .download, opens: true)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = cgColor(Self.ground)
        header.onOpen = { [weak self] app in self?.openInApp(app) }
        header.onDownload = { [weak self] in self?.download() }
        addSubview(header)
        message.alignment = .center
        message.isHidden = true
        addSubview(message)
        addSubview(spinner)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.preview == nil, self.message.isHidden else { return }
            self.spinner.startAnimation(nil)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(name)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// Preview's gray around the pages, in light and dark.
    static let ground = Tokens.Color.dynamic(light: Tokens.Color.hex(0xECECEC), dark: Tokens.Color.hex(0x262628))

    /// AppKit gives a scroll view moved to a window the system's scroll bars again, thick with a mouse: ours go back.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.applyZoom() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = cgColor(Self.ground)
    }

    override func layout() {
        super.layout()
        let h = Self.headerHeight
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: h)
        let below = NSRect(x: 0, y: h, width: bounds.width, height: max(0, bounds.height - h))
        preview?.frame = below
        applyZoom()
        let pad = FileHeaderView.inset
        message.frame = NSRect(x: pad, y: below.midY - message.lineHeight / 2, width: max(0, bounds.width - pad * 2), height: message.lineHeight)
        let s: CGFloat = 24
        spinner.frame = NSRect(x: (bounds.width - s) / 2, y: below.midY - s / 2, width: s, height: s)
    }

    // MARK: Loading

    /// Fetches a web file with the page's cookies, or checks a local one is there, then shows it.
    func load(from webView: WKWebView) {
        loading?.cancel()
        let source = source, name = name, isPrivate = isPrivate
        let userAgent = webView.customUserAgent
        loading = Task { [weak self, weak webView] in
            var shown: URL?
            if source.isFileURL {
                // Quick Look shows only an icon for a symbolic link.
                shown = await Task.detached { FileManager.default.isReadableFile(atPath: source.path) ? FolderPage.target(of: source) : nil }.value
            } else if let webView,
                      let reply = await PDFViewerView.fetchNamingEncoding(source, from: webView, userAgent: userAgent, limit: QuickLookPage.maxBytes),
                      !QuickLookPage.isWebPage(type: reply.type) {
                let bytes = reply.data
                shown = await Task.detached { DocumentCopies.shared.write(bytes, named: name, isPrivate: isPrivate) }.value
                // The copy on disk is what Download saves; the bytes stay in memory only without one.
                if shown == nil { self?.data = bytes }
                // Marked as from the web, as a download is, before anything reads it.
                if let shown { DownloadManager.markDownloaded(shown, from: source, page: source, isPrivate: isPrivate) }
            }
            guard let self, !Task.isCancelled else {
                if let shown, !source.isFileURL { DocumentCopies.shared.remove(shown) }
                return
            }
            self.show(shown)
            // Last: the tab may leave the document and close this.
            if shown == nil, self.data == nil { self.onFetchFailed?() }
        }
    }

    private func show(_ file: URL?) {
        spinner.stopAnimation(nil)
        self.file = file
        // At its size from the start: Quick Look lays the document out for the frame it's first given.
        let below = NSRect(x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight))
        guard let file, let preview = DocumentPreview(frame: below, style: .normal) else {
            message.isHidden = false
            return
        }
        // The tab can move to another window, and closes it itself (`close`).
        preview.shouldCloseWithWindow = false
        preview.autostarts = true
        preview.previewItem = file as NSURL
        self.preview = preview
        addSubview(preview, positioned: .below, relativeTo: header)
        needsLayout = true
        waitForZoomTarget()
        watchLoading(preview)
        if let window, window.firstResponder === self || window.firstResponder === window { window.makeFirstResponder(preview) }
    }

    /// How long Quick Look gets to start showing a document before the tab says it couldn't.
    nonisolated static let loadTimeout: Duration = .seconds(10)
    private var loadWatch: Task<Void, Never>?

    /// Whether the tab shows that the document couldn't be shown.
    var showsMessage: Bool { !message.isHidden }

    /// No preview in time, or only Quick Look's file icon: the message instead, under the bar with Open in its app.
    private func watchLoading(_ preview: QLPreviewView) {
        loadWatch?.cancel()
        loadWatch = Task { @MainActor [weak self, weak preview] in
            let start = ContinuousClock.now
            var generic = 0
            while ContinuousClock.now - start < Self.loadTimeout {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let preview else { return }
                guard let shown = DocumentPreview.displayBundleID(of: preview) else { continue }
                // Quick Look shows its icon while it tries another way: given a second to settle.
                guard shown == DocumentPreview.generic else { return }
                generic += 1
                if generic >= 4 { break }
            }
            guard !Task.isCancelled, let self, self.preview === preview else { return }
            self.couldNotShow()
        }
    }

    private func couldNotShow() {
        loadWatch?.cancel()
        loadWatch = nil
        spinner.stopAnimation(nil)
        preview?.close()
        preview?.removeFromSuperview()
        preview = nil
        message.isHidden = false
    }

    /// Typing goes to the document, as it went to the page.
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool {
        if let preview { DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(preview) } }
        return true
    }

    /// Ends Quick Look's look at the file, and drops a web file's copy.
    func close() {
        loading?.cancel()
        loading = nil
        loadWatch?.cancel()
        loadWatch = nil
        zoomWait?.cancel()
        zoomWait = nil
        if let scrollerToken { NotificationCenter.default.removeObserver(scrollerToken) }
        scrollerToken = nil
        zoomWatch.forEach { NotificationCenter.default.removeObserver($0) }
        zoomWatch = []
        loadingWatch = nil
        preview?.close()
        preview?.removeFromSuperview()
        preview = nil
        if !source.isFileURL, let file { DocumentCopies.shared.remove(file) }
        file = nil
    }

    /// What's on screen, for the tab's picture: the header, over Quick Look's own drawing where it gives one.
    func snapshot() -> NSImage? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    // MARK: Zoom

    /// How far in the document is: 1 fits its page to the width, as it opens. ⌘+ and ⌘− step it as a page's zoom.
    private(set) var zoom: CGFloat = 1
    /// Each change, for the tab to keep the document's zoom through Back and Forward.
    var onZoom: ((CGFloat) -> Void)?
    /// What zooms in Quick Look's view: its WebKit page for Office documents, its text view for rich text. Nil while
    /// it loads, and for a document Quick Look draws out of process, which takes the pinch itself.
    private weak var zoomWeb: WKWebView?
    private weak var zoomScroll: NSScrollView?
    private var zoomWait: Task<Void, Never>?
    private var scrollerToken: NSObjectProtocol?
    private var zoomWatch: [NSObjectProtocol] = []
    private var loadingWatch: NSKeyValueObservation?

    /// Whether ⌘+, ⌘− and a pinch zoom the document.
    var zooms: Bool { findZoomTarget() }

    /// Back can restore a saved zoom before Quick Look creates the view that draws the document.
    /// A reset changes the saved value immediately. The view picks it up when it arrives.
    var canResetZoom: Bool { zoom != 1 || zooms }

    /// To `value`, kept within a page's zoom levels.
    func setZoom(_ value: CGFloat) {
        zoom = min(max(value, ZoomLevels.steps.first!), ZoomLevels.steps.last!)
        applyZoom()
        onZoom?(zoom)
    }

    /// A pinch over the document (`BrowserWindow.sendEvent`); false when Quick Look takes it itself.
    func pinch(_ event: NSEvent) -> Bool {
        guard zooms else { return false }
        if event.type == .smartMagnify { setZoom(abs(zoom - 1) < 0.01 ? 2 : 1) } else { setZoom(zoom * (1 + event.magnification)) }
        return true
    }

    /// Scroll bars thin and shown while scrolling, unless System Settings shows them always.
    nonisolated static var scrollerStyle: NSScroller.Style {
        UserDefaults.standard.string(forKey: "AppleShowScrollBars") == "Always" ? .legacy : .overlay
    }

    /// Quick Look builds its view after the file loads: zoom it once it's there.
    private func waitForZoomTarget() {
        zoomWait?.cancel()
        zoomWait = Task { @MainActor [weak self] in
            // Two seconds more once it's there: Quick Look sets its own scroll bars again as it finishes.
            var settled = 0
            for _ in 0..<100 where settled < 10 {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self else { return }
                if self.findZoomTarget() && self.zoomWeb?.isLoading != true { settled += 1 }
                self.applyZoom()
            }
        }
        if scrollerToken == nil {
            scrollerToken = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyZoom() }
            }
        }
    }

    /// What draws the document here, a page or a text: what prints. Nil for one Quick Look draws out of process.
    var printedView: NSView? {
        findZoomTarget()
        return zoomWeb ?? zoomScroll?.documentView
    }

    /// The document as a page Find can search: Word and Excel. Rich text is a text view, which it can't.
    var searchedPage: WKWebView? { printedView as? WKWebView }

    @discardableResult
    private func findZoomTarget() -> Bool {
        guard let preview else { return false }
        if let web = zoomWeb, web.isDescendant(of: preview) { return true }
        if let scroll = zoomScroll, scroll.isDescendant(of: preview) { return true }
        zoomWeb = Self.first(WKWebView.self, in: preview)
        zoomScroll = zoomWeb == nil ? Self.first(NSScrollView.self, in: preview, where: { $0.documentView is NSTextView }) : nil
        watchZoomTarget()
        return zoomWeb != nil || zoomScroll != nil
    }

    /// Quick Look sets its page's size and its scroll bars again as it loads and lays out: the zoom goes back on.
    private func watchZoomTarget() {
        zoomWatch.forEach { NotificationCenter.default.removeObserver($0) }
        zoomWatch = []
        loadingWatch = nil
        let resized: NSView? = zoomWeb ?? zoomScroll?.contentView
        guard let resized else { return }
        resized.postsFrameChangedNotifications = true
        zoomWatch.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: resized, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyZoom() }
        })
        loadingWatch = zoomWeb?.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.applyZoom() } }
        }
    }

    private static func first<T: NSView>(_ type: T.Type, in view: NSView, where test: (T) -> Bool = { _ in true }) -> T? {
        if let match = view as? T, test(match) { return match }
        for sub in view.subviews { if let match = first(type, in: sub, where: test) { return match } }
        return nil
    }

    /// The column Quick Look centers a Word page in, which sizes it by its scale; nil for a sheet or slides.
    private static func column(of web: WKWebView) -> NSView? {
        guard let column = web.superview, WebKitPrivateAPI.canScaleQuickLookColumn(column),
              WebKitPrivateAPI.quickLookPageSize(of: web) != nil else { return nil }
        return column
    }

    /// The page's width at 100%, as Quick Look laid it out.
    private static func pageWidth(of web: WKWebView) -> CGFloat? {
        WebKitPrivateAPI.quickLookPageSize(of: web)?.width
    }

    /// A Word page fits the width at 1, as a PDF does, and WebKit lays it out again at each zoom, so it stays sharp;
    /// rich text zooms in its own text view, drawn again at each zoom.
    private func applyZoom() {
        guard let preview else { return }
        let style = Self.scrollerStyle
        for scroll in Self.all(NSScrollView.self, in: preview) where scroll.scrollerStyle != style { scroll.scrollerStyle = style }
        guard findZoomTarget() else { return }
        if let web = zoomWeb {
            // Pinches come to the viewer instead (`pinch`).
            if web.allowsMagnification { web.allowsMagnification = false }
            if web.magnification != 1 { web.magnification = 1 }
            var scale = zoom
            if let column = Self.column(of: web), let page = Self.pageWidth(of: web), column.bounds.width > 0 {
                scale = PDFLayout.fitScale(sizes: [CGSize(width: page, height: 1)], twoUp: false, width: column.bounds.width) * zoom
                WebKitPrivateAPI.setQuickLookScale(scale, on: column)
            }
            if abs(web.pageZoom - scale) > 0.0001 { web.pageZoom = scale }
        }
        if let scroll = zoomScroll {
            if scroll.allowsMagnification { scroll.allowsMagnification = false }
            guard abs(scroll.magnification - zoom) > 0.0001 else { return }
            // Kept at the same place in the text.
            let clip = scroll.contentView
            let at = NSPoint(x: clip.bounds.midX, y: clip.bounds.minY)
            scroll.setMagnification(zoom, centeredAt: at)
            clip.scroll(to: NSPoint(x: max(0, at.x - clip.bounds.width / 2), y: at.y))
            scroll.reflectScrolledClipView(clip)
        }
    }

    private static func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        var found = view.subviews.flatMap { all(type, in: $0) }
        if let match = view as? T { found.insert(match, at: 0) }
        return found
    }

    #if DEBUG
    var debugZoomWeb: WKWebView? { _ = findZoomTarget(); return zoomWeb }
    var debugZoomScroll: NSScrollView? { _ = findZoomTarget(); return zoomScroll }
    #endif

    // MARK: Actions

    /// A local file opens in its app as from Finder. A web file is downloaded first, so what you change in the app
    /// is kept in Downloads, not in a copy that goes away.
    private func openInApp(_ app: URL) {
        if source.isFileURL {
            NSWorkspace.shared.open([source], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        Task { @MainActor [weak self] in
            guard let self, let saved = await self.save() else { return }
            _ = try? await NSWorkspace.shared.open([saved], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Downloaded like any file: the bytes as they came, into Downloads with the usual flight to the Downloads button.
    func download() {
        guard data != nil || webCopy != nil else { onDownloadFromPage?(); return }
        Task { @MainActor [weak self] in _ = await self?.save() }
    }

    /// A web file's copy, which holds the bytes as they came.
    private var webCopy: URL? { source.isFileURL ? nil : file }

    /// The bytes to download: from the copy, or those held when there's none.
    private func bytes() async -> Data? {
        if let data { return data }
        guard let copy = webCopy else { return nil }
        return await Task.detached { try? Data(contentsOf: copy) }.value
    }

    private func save() async -> URL? {
        guard let window, let data = await bytes() else { return nil }
        let host = WindowManager.shared.promptHost(for: window)
        do {
            return try await DownloadManager.shared.save(data, named: name, from: source, isPrivate: isPrivate, profile: profile, window: window)?.destination
        } catch {
            host?.promptToast(SaveFailure.message(String(localized: "Couldn’t download the document", comment: "Toast when downloading an Office or Apple document shown in a tab fails; a reason may follow as its own sentence."), error), symbol: "exclamationmark.triangle", duration: 4)
            return nil
        }
    }

    #if DEBUG
    func debugDownloadBytes() async -> Data? { await bytes() }
    var debugTitles: [String] { header.debugTitles }
    var debugHeader: FileHeaderView { header }
    #endif
}

/// Quick Look's view with its older web view, which slides use, kept out of process: in the app it can hang the main thread (#652).
final class DocumentPreview: QLPreviewView {
    nonisolated static let legacyWeb = "com.apple.qldisplay.Web"
    nonisolated static let generic = "com.apple.qldisplay.Generic"
    private static let acceptSelector = NSSelectorFromString("shouldAcceptDisplayBundleID:")
    private static let remoteSelector = NSSelectorFromString("shouldRemoteDisplayBundleID:")

    /// The kind of view Quick Look shows the document in, once it has one; empty when Quick Look doesn't say.
    static func displayBundleID(of preview: QLPreviewView) -> String? {
        guard preview.responds(to: NSSelectorFromString("displayBundleID")) else { return "" }
        return preview.value(forKey: "displayBundleID") as? String
    }

    /// The older web view only where Quick Look can put it in a process of its own.
    @objc(shouldAcceptDisplayBundleID:) func shouldAccept(_ id: NSString) -> Bool {
        guard id as String == Self.legacyWeb else { return Self.base(Self.acceptSelector, self, id, otherwise: true) }
        return QLPreviewView.instancesRespond(to: Self.remoteSelector) && supportsRemoteViews
    }

    @objc(shouldRemoteDisplayBundleID:) func shouldRemote(_ id: NSString) -> Bool {
        id as String == Self.legacyWeb || Self.base(Self.remoteSelector, self, id, otherwise: false)
    }

    private var supportsRemoteViews: Bool {
        guard responds(to: NSSelectorFromString("windowSupportsRemoteViews")) else { return false }
        return (value(forKey: "windowSupportsRemoteViews") as? Bool) ?? false
    }

    /// Quick Look's own answer, for every other kind of view.
    private static func base(_ selector: Selector, _ view: QLPreviewView, _ id: NSString, otherwise: Bool) -> Bool {
        guard QLPreviewView.instancesRespond(to: selector), let imp = class_getMethodImplementation(QLPreviewView.self, selector) else { return otherwise }
        typealias Answer = @convention(c) (AnyObject, Selector, NSString) -> Bool
        return unsafeBitCast(imp, to: Answer.self)(view, selector, id)
    }
}
