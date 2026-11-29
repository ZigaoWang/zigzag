import AppKit
import WebKit
import os

/// PDFs in Zigzag's own viewer, from the web or your Mac: the pages, with our controls in a pill at the bottom: the
/// pages or contents down the side, where you are (click it to jump), zoom, two pages side by side, dark pages,
/// highlighting, and saving. It reopens a PDF where you left off.
///
/// Highlights and their notes go into the PDF itself, as standard annotations Preview reads too. A PDF on your Mac
/// takes each change as it's made, and ⌘Z takes it back (the window's undo). One from the web, or a file that can't
/// be written, keeps them until it's closed: Save a Copy… keeps them, and closing its tab asks first. The helper
/// writes the PDF's bytes; Zigzag checks they're a PDF's and writes them only to the file you opened, so nothing in
/// Zigzag reads the PDF for this either.
///
/// The PDF is never read here: Zigzag runs outside WebKit's sandbox, so the sandboxed PDF helper opens it
/// (`SafePDF`), and the pages are drawn from what it sends back (`ZigzagPDFView`). Zigzag only holds the bytes, to
/// send them there and to save them as they came. If the helper can't read a PDF, or fails on it, WebKit's own
/// viewer shows it instead.
///
/// WebKit still loads the PDF underneath, so Back, Forward, history, printing and reopening after a restart work as
/// for any page. The viewer fetches the same file with the page's cookies (PDFs behind a sign-in) and covers
/// WebKit's own, a quiet blank while it loads.
@MainActor
final class PDFViewerView: NSView {
    let url: URL
    private(set) var data: Data?
    private(set) var document: SafePDF?
    /// The title the PDF gives itself, once it's loaded and if it has one.
    var documentTitle: String?
    private let isPrivate: Bool
    /// The profile of the tab it's in: a copy downloaded from it is that profile's.
    private let profile: UUID
    let pdfView = ZigzagPDFView()
    /// Zigzag's own spinner, the ribbon flowing, as everywhere else in the app.
    private let spinner = Spinner()

    private let sidebar = NSView()
    private let sidebarEdge = ColorView(color: Tokens.Color.separator)
    private let thumbnails = PDFThumbnailsView()
    private let sidebarSwitch = SlidingSwitch([.text(String(localized: "Pages", comment: "Switch in the PDF viewer's sidebar: shows the pages as thumbnails.")), .text(String(localized: "Contents", comment: "Switch in the PDF viewer's sidebar: shows the document's table of contents."))])
    private let contents = PDFContentsView()

    private let bar = FloatingPanelView()
    private let sidebarButton = IconButton(symbol: "sidebar.left", toolTip: String(localized: "Pages and Contents", comment: "Toolbar button tooltip in the PDF viewer."))
    private let pageButton = PageNumberButton()
    private let zoomOutButton = IconButton(symbol: "minus.magnifyingglass", toolTip: String(localized: "Zoom Out", comment: "Toolbar button tooltip in the PDF viewer."))
    private let zoomInButton = IconButton(symbol: "plus.magnifyingglass", toolTip: String(localized: "Zoom In", comment: "Toolbar button tooltip in the PDF viewer."))
    private let twoPagesButton = IconButton(symbol: "book", toolTip: String(localized: "Two Pages", comment: "Toolbar button tooltip in the PDF viewer. Shows two pages side by side."))
    private let darkButton = IconButton(symbol: "moon", toolTip: String(localized: "Dark Pages", comment: "Toolbar button tooltip in the PDF viewer. Shows the pages dark."))
    private let saveButton = IconButton(symbol: "arrow.down.circle", toolTip: String(localized: "Download PDF", comment: "Toolbar button tooltip in the PDF viewer."))
    private let highlightButton = IconButton(symbol: "highlighter", toolTip: ZigzagPDFView.highlightTitle)
    private let colorButton = IconButton(symbol: "circle.fill", toolTip: String(localized: "Highlight Color", comment: "Toolbar button tooltip in the PDF viewer: picks the color highlights are made in."))
    private var showsSidebar = false
    private var saveWork: DispatchWorkItem?

    // MARK: Highlights' state

    /// Highlighting from the bar: text you select becomes a highlight.
    private(set) var isHighlighting = false
    /// The file's own highlights as it opened: a copy saved with just these is the file as it came.
    private var originalHighlights: [PDFHighlight] = []
    /// The highlights where they're kept: as last written into the file, or as saved in a copy.
    private var keptHighlights: [PDFHighlight] = []
    /// A PDF on your Mac that Zigzag can write: each change goes into the file. Off for one from the web, and for a
    /// file that changed under it or couldn't be written.
    private(set) var savesIntoFile = false
    /// The file's date and size as last read or written, to notice another app changing it.
    private var fileStamp: FileStamp?
    private var saving: Task<Void, Never>?
    private var savesAgain = false
    private var closesWhenSaved = false
    private var hasLeft = false
    /// The undo manager the changes went to, to take them out of it when the viewer goes.
    private weak var changesUndo: UndoManager?
    private var toldWhereHighlightsStay = false

    /// The PDF's highlights now.
    var highlights: [PDFHighlight] { pdfView.highlights }
    /// Highlights or notes that would be lost on closing: a PDF from the web, or one not saved into its file.
    var hasUnsavedHighlights: Bool { !savesIntoFile && highlights != keptHighlights }

    /// Links in the PDF open like links on a page: web links here, other apps' links through `onExternalLink`.
    var onOpenLink: ((URL) -> Void)?
    var onExternalLink: ((URL) -> Void)?
    /// The helper failed on this PDF after it showed: WebKit's viewer takes over.
    var onFail: (() -> Void)?
    /// Swipes to go back or forward, handed to the page underneath with which way the pages can still scroll.
    var onSwipe: ((NSEvent, (left: Bool, right: Bool)) -> Bool)? {
        get { pdfView.onSwipe }
        set { pdfView.onSwipe = newValue }
    }

    private static let sidebarWidth: CGFloat = 196
    private static let barHeight = Tokens.Space.x10
    private static let backdrop = Tokens.Color.pdfBackdrop

    private static var twoPages: Bool {
        get { UserDefaults.standard.bool(forKey: "pdfTwoPages") }
        set { UserDefaults.standard.set(newValue, forKey: "pdfTwoPages") }
    }
    /// Set by the bar's moon button: overrides dark pages for this PDF until it closes.
    private var chosenDark: Bool?
    private var darkPagesToken: SignalToken?
    /// So a crossfade only runs on a real change.
    private var shownDark: Bool?

    /// Shown at once, blank while the PDF loads; `show(_:info:)` puts the pages in.
    init(url: URL, isPrivate: Bool, profile: UUID = Profile.defaultID) {
        self.url = url
        self.isPrivate = isPrivate
        self.profile = profile
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = cgColor(Self.backdrop)

        pdfView.backdrop = Self.backdrop
        pdfView.bottomInset = Self.barHeight + Tokens.Space.x4
        pdfView.alphaValue = 0
        pdfView.onPageChanged = { [weak self] in self?.pageChanged() }
        pdfView.onOpenURL = { [weak self] url in self?.openLink(url) }
        pdfView.onThumbnail = { [weak self] page in self?.thumbnails.thumbnailArrived(page) }
        addSubview(pdfView)

        addSubview(spinner)
        // Most PDFs are here before a spinner would mean anything.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.pdfView.document == nil else { return }
            self.spinner.startAnimation(nil)
        }

        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = cgColor(Self.backdrop)
        thumbnails.onPick = { [weak self] page in self?.jump(toPage: page + 1) }
        contents.isHidden = true
        contents.onPick = { [weak self] item in
            guard let self, let page = item.page else { return }
            self.pdfView.go(toPage: page, y: item.y, animated: true)
        }
        sidebarSwitch.onChange = { [weak self] index in
            self?.thumbnails.isHidden = index != 0
            self?.contents.isHidden = index != 1
        }
        [thumbnails, contents, sidebarSwitch].forEach { sidebar.addSubview($0) }
        sidebar.isHidden = true
        sidebarEdge.isHidden = true
        addSubview(sidebar)
        addSubview(sidebarEdge)

        // A capsule, as the Reader's bar is, rising those few points from the page's bottom as the PDF opens.
        bar.radius = Self.barHeight / 2
        bar.attachedEdge = .maxY
        [sidebarButton, pageButton, zoomOutButton, zoomInButton, twoPagesButton, darkButton, highlightButton, colorButton, saveButton].forEach { bar.addSubview($0) }
        bar.isHidden = true
        addSubview(bar)
        bar.onLayout = { [weak self] in self?.layoutBar() }
        sidebarButton.onClick = { [weak self] _ in self?.toggleSidebar() }
        zoomOutButton.onClick = { [weak self] _ in self?.zoomOut() }
        zoomInButton.onClick = { [weak self] _ in self?.zoomIn() }
        twoPagesButton.onClick = { [weak self] _ in self?.toggleTwoPages() }
        darkButton.onClick = { [weak self] _ in self?.toggleDarkPages() }
        saveButton.onClick = { [weak self] _ in self?.save() }
        highlightButton.onClick = { [weak self] _ in self?.highlightClicked() }
        colorButton.onClick = { [weak self] _ in self?.showColors() }
        colorButton.imageSide = Self.swatchSide
        colorButton.image = PDFHighlightColor.swatch(PDFHighlightColor.current.color, side: Self.swatchSide)
        colorButton.setAccessibilityValue(PDFHighlightColor.current.name)
        pdfView.onHighlight = { [weak self] choice in _ = self?.highlightSelection(choice) }
        pdfView.onRemoveHighlight = { [weak self] id in self?.removeHighlight(id) }
        pdfView.onRecolorHighlight = { [weak self] id, choice in self?.recolor(id, choice) }
        pdfView.onOpenNote = { [weak self] id in self?.openNote(id) }
        pdfView.onEscape = { [weak self] in self?.setHighlighting(false) }
        pdfView.onHighlightsChanged = { [weak self] in self?.thumbnails.reload() }
        // A PDF already on your Mac has nothing to download; the button saves a copy elsewhere.
        if url.isFileURL {
            saveButton.toolTip = String(localized: "Save a Copy…", comment: "Toolbar button tooltip in the PDF viewer. For a PDF already on the Mac.")
            saveButton.symbol = "square.and.arrow.down"
        }
        pageButton.onJump = { [weak self] number in self?.jump(toPage: number) }
        pageButton.onDone = { [weak self] in guard let self else { return }; self.window?.makeFirstResponder(self.pdfView) }
        darkPagesToken = DarkPages.changed.observe { [weak self] in self?.followDarkPages() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The pages are here: on the page you left off at, faded in over the blank once they're drawn. `kept`: the
    /// highlights this tab had on it before, not saved anywhere, in place of the file's.
    func show(_ document: SafePDF, info: SafePDF.Info, kept: [PDFHighlight]? = nil) {
        self.document = document
        data = document.data
        originalHighlights = info.highlights
        keptHighlights = info.highlights
        savesIntoFile = url.isFileURL && info.allowsCommenting && FileManager.default.isWritableFile(atPath: url.path)
        pdfView.highlights = (savesIntoFile ? nil : kept) ?? info.highlights
        if savesIntoFile { fileStamp = FileStamp(url) }
        highlightButton.isHidden = !info.allowsCommenting
        colorButton.isHidden = !info.allowsCommenting
        document.onFail = { [weak self] in self?.onFail?() }
        spinner.stopAnimation(nil)
        // Sized first, so the pages are scaled for the window they're in and open at their top.
        layoutSubtreeIfNeeded()
        pdfView.twoUp = Self.twoPages
        twoPagesButton.showsFillAtRest = Self.twoPages
        // Dark from its first draw, if that's how you read PDFs.
        applyDarkPages()
        let saved = Self.place(for: url).flatMap { $0 < info.pageSizes.count ? $0 : nil } ?? 0
        pdfView.show(document, info: info, startPage: saved)
        thumbnails.pages = pdfView
        contents.outline = info.outline
        // The Pages and Contents switch only when there are contents to show.
        sidebarSwitch.isHidden = !contents.hasEntries
        pageChanged()
        bar.isHidden = false
        needsLayout = true
        pdfView.whenShown { [weak self] in
            guard let self else { return }
            Tokens.Motion.animate(Tokens.Motion.Curve(duration: Tokens.Motion.large), evenFromKeyboard: true) {
                self.pdfView.animator().alphaValue = 1
            }
        }
        bar.present(arrival: .pop)
    }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Layers keep the color they were given: light or dark, they take it again.
        layer?.backgroundColor = cgColor(Self.around(dark: shownDark ?? false))
        sidebar.layer?.backgroundColor = cgColor(Self.backdrop)
        // The window's appearance changed (its space, the Mac).
        followDarkPages()
    }

    override func layout() {
        super.layout()
        layoutPanes()
        let s = NSSize(width: 24, height: 24)
        spinner.frame = NSRect(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2, width: s.width, height: s.height)
    }

    private func layoutPanes() {
        let side = showsSidebar ? Self.sidebarWidth : 0
        // The sidebar slides in from the left edge; it waits just off it while closed.
        sidebar.frame = NSRect(x: side - Self.sidebarWidth, y: 0, width: Self.sidebarWidth, height: bounds.height)
        sidebarEdge.frame = NSRect(x: side - Tokens.Metric.hairline, y: 0, width: Tokens.Metric.hairline, height: bounds.height)
        pdfView.frame = NSRect(x: side, y: 0, width: bounds.width - side, height: bounds.height)
        let switchHeight: CGFloat = sidebarSwitch.isHidden ? 0 : Tokens.Page.controlHeight
        let top = sidebarSwitch.isHidden ? 0 : Tokens.Space.x3 + switchHeight + Tokens.Space.x2
        sidebarSwitch.frame = NSRect(x: Tokens.Space.x3, y: sidebar.bounds.height - Tokens.Space.x3 - switchHeight,
                                     width: Self.sidebarWidth - Tokens.Space.x6, height: switchHeight)
        let below = NSRect(x: 0, y: 0, width: Self.sidebarWidth, height: sidebar.bounds.height - top)
        thumbnails.frame = below
        contents.frame = below
        let width = barWidth
        let h = Self.barHeight
        bar.frame = NSRect(x: round(side + (bounds.width - side - width) / 2), y: bounds.height - h - Tokens.Space.x4, width: width, height: h)
    }

    private static let swatchSide: CGFloat = 12
    /// The color button: narrower than the others, its dot right after the highlighter.
    private static let colorWidth = Tokens.Space.x5

    private var barWidth: CGFloat {
        let highlighting = highlightButton.isHidden ? 0 : Tokens.Metric.iconButton + Self.colorWidth
        return Tokens.Space.x2 * 2 + Tokens.Metric.iconButton * 6 + highlighting + pageButton.fittingWidth(pages: pdfView.pageCount) + Tokens.Space.x1 * 2
    }

    private func layoutBar() {
        let b = Tokens.Metric.iconButton, h = bar.bounds.height, y = (h - b) / 2
        var x = Tokens.Space.x2
        func place(_ view: NSView, _ width: CGFloat) { view.frame = NSRect(x: x, y: y, width: width, height: b); x += width }
        place(sidebarButton, b)
        x += Tokens.Space.x1
        place(pageButton, pageButton.fittingWidth(pages: pdfView.pageCount))
        x += Tokens.Space.x1
        [zoomOutButton, zoomInButton, twoPagesButton, darkButton].forEach { place($0, b) }
        if !highlightButton.isHidden {
            place(highlightButton, b)
            place(colorButton, Self.colorWidth)
        }
        place(saveButton, b)
    }

    private var shownPage = -1

    private func pageChanged() {
        guard pdfView.pageCount > 0 else { return }
        let index = pdfView.currentPage
        guard index != shownPage else { return }
        shownPage = index
        pageButton.set(page: index + 1, of: pdfView.pageCount)
        contents.markCurrent(index)
        thumbnails.markCurrent(index)
        rememberPlace(index)
    }

    /// What's on screen, for the tab's picture in the switcher and all-tabs view.
    func snapshot() -> NSImage? {
        guard pdfView.document != nil else { return nil }
        return pdfView.snapshot()
    }

    // MARK: Moving around

    private func jump(toPage number: Int) {
        guard pdfView.pageCount > 0 else { return }
        pdfView.go(toPage: min(max(number, 1), pdfView.pageCount) - 1, y: nil, animated: true)
        window?.makeFirstResponder(pdfView)
    }

    /// Never a file on your Mac: a local PDF's relative links would otherwise reach the files beside it.
    private func openLink(_ url: URL) {
        switch Reader.route(for: url) {
        case .browse: onOpenLink?(url)
        case .externalApp: onExternalLink?(url)
        case .ignore: break
        }
    }

    private func toggleSidebar() {
        showsSidebar.toggle()
        sidebarButton.showsFillAtRest = showsSidebar
        if showsSidebar { sidebar.isHidden = false; sidebarEdge.isHidden = false }
        Tokens.Motion.animate(Tokens.Motion.snappy, evenFromKeyboard: true, moves: true, {
            let side = self.showsSidebar ? Self.sidebarWidth : 0
            self.sidebar.animator().frame.origin.x = side - Self.sidebarWidth
            self.sidebarEdge.animator().frame.origin.x = side - Tokens.Metric.hairline
            self.pdfView.animator().frame = NSRect(x: side, y: 0, width: self.bounds.width - side, height: self.bounds.height)
            var frame = self.bar.frame
            frame.origin.x = round(side + (self.bounds.width - side - frame.width) / 2)
            self.bar.animator().frame = frame
        }, completion: { [weak self] in
            guard let self, !self.showsSidebar else { return }
            self.sidebar.isHidden = true
            self.sidebarEdge.isHidden = true
        })
    }

    private func toggleTwoPages() {
        Self.twoPages.toggle()
        pdfView.twoUp = Self.twoPages
        twoPagesButton.showsFillAtRest = Self.twoPages
    }

    /// Dark as dark pages would show a web page at this address (Settings › Appearance › Dark pages, the site's
    /// choice) in this window's appearance, not the Mac's; the moon overrides it.
    static func isDark(chosen: Bool?, mode: DarkPages.Mode, windowIsDark: Bool, site: Bool?) -> Bool {
        if let chosen { return chosen }
        return DarkPages.wants(mode: mode, systemIsDark: windowIsDark, site: site)
    }

    private var isDark: Bool {
        Self.isDark(chosen: chosenDark, mode: DarkPages.mode, windowIsDark: effectiveAppearance.isDark, site: DarkPages.choice(for: url))
    }

    /// Flips this PDF from how it's shown.
    private func toggleDarkPages() {
        chosenDark = !isDark
        followDarkPages()
    }

    private func followDarkPages() {
        guard isDark != shownDark else { return }
        // A soft crossfade from the pages as they were, rather than a flash, where you can see it: the old look stays
        // until the new one is drawn.
        guard window != nil, pdfView.document != nil, let image = pdfView.snapshot() else {
            applyDarkPages()
            return
        }
        let still = NSImageView(frame: pdfView.frame)
        still.image = image
        still.imageScaling = .scaleAxesIndependently
        addSubview(still, positioned: .above, relativeTo: pdfView)
        applyDarkPages()
        pdfView.whenShown {
            Tokens.Motion.animate(Tokens.Motion.change, evenFromKeyboard: true, { still.animator().alphaValue = 0 }, completion: { still.removeFromSuperview() })
        }
    }

    private static func around(dark: Bool) -> NSColor { dark ? Tokens.Color.pdfBackdropDarkPages : backdrop }

    /// Dark pages: each page drawn dark by the helper (soft dark paper, light ink, its colors kept), and no page
    /// shadows, which would glow.
    private func applyDarkPages() {
        let dark = isDark
        shownDark = dark
        darkButton.showsFillAtRest = dark
        darkButton.symbol = dark ? "moon.fill" : "moon"
        pdfView.isDark = dark
        pdfView.pageShadows = !dark
        let around = Self.around(dark: dark)
        pdfView.backdrop = around
        layer?.backgroundColor = cgColor(around)
        thumbnails.reload()
    }

    // MARK: Remembering your place

    private static let placesKey = "pdfPlaces"

    /// The PDF's address without what follows `?` or `#`: a web PDF's query often carries a sign-in token, which
    /// has no business sitting in your settings.
    private static func key(for url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        if !url.isFileURL { parts?.query = nil }
        return parts?.string ?? url.absoluteString
    }

    /// Clearing history forgets where you were in PDFs too: all of them, or those read since `date`. Handed back
    /// so ⌘Z can put them back.
    static func takePlaces(since date: Date? = nil) -> [String: Any] {
        let all = UserDefaults.standard.dictionary(forKey: placesKey) ?? [:]
        let kept = date.map { places(all, readBefore: $0) } ?? [:]
        if kept.isEmpty { UserDefaults.standard.removeObject(forKey: placesKey) } else { UserDefaults.standard.set(kept, forKey: placesKey) }
        return all.filter { kept[$0.key] == nil }
    }

    static func putBackPlaces(_ taken: [String: Any]) {
        guard !taken.isEmpty else { return }
        let all = UserDefaults.standard.dictionary(forKey: placesKey) ?? [:]
        UserDefaults.standard.set(taken.merging(all) { _, now in now }, forKey: placesKey)
    }

    /// The saved places (page, then when) last read before `date`. One without a time is older than any, so it stays.
    static func places(_ all: [String: Any], readBefore date: Date) -> [String: Any] {
        all.filter { (($0.value as? [Any])?.last as? Double ?? 0) < date.timeIntervalSince1970 }
    }

    private static func place(for url: URL) -> Int? {
        (UserDefaults.standard.dictionary(forKey: placesKey)?[key(for: url)] as? [Any])?.first as? Int
    }

    /// The page you're on, kept a moment after you stop (not while scrolling past), for the last 200 PDFs.
    private func rememberPlace(_ index: Int) {
        guard !isPrivate, pdfView.document != nil else { return }
        saveWork?.cancel()
        let key = Self.key(for: url)
        let work = DispatchWorkItem {
            var all = UserDefaults.standard.dictionary(forKey: Self.placesKey) ?? [:]
            all[key] = [index, Date().timeIntervalSince1970]
            if all.count > 200 {
                let oldest = all.min { (($0.value as? [Any])?.last as? Double ?? 0) < (($1.value as? [Any])?.last as? Double ?? 0) }
                if let oldest { all[oldest.key] = nil }
            }
            UserDefaults.standard.set(all, forKey: Self.placesKey)
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    // MARK: Actions

    func zoomIn() { pdfView.zoomIn() }
    func zoomOut() { pdfView.zoomOut() }
    /// The pages at their printed size, as in Preview (it still opens fitting the window).
    func actualSize() { pdfView.actualSize() }
    /// Back to fitting the window, as it opened: ⌘0.
    func fitWidth() { pdfView.fitWidth() }

    /// Downloaded like any file: into Downloads (or where you choose, with that setting), with the usual flight into
    /// the Downloads button, which opens to show it. The tab stays on the web copy you were reading; opening the file
    /// from Downloads opens it on the same page. A PDF that's already a file on your Mac has nothing to download: Save
    /// As asks where a copy goes. Either way, the bytes as they came, with any highlights you made in them.
    func save() {
        if url.isFileURL { saveCopy(); return }
        guard let window else { return }
        let controller = WindowManager.shared.controller(for: window)
        let page = pdfView.currentPage
        Task { @MainActor [weak self] in
            guard let self else { return }
            let wanted = self.highlights
            guard let data = await self.bytes(with: wanted) else { self.couldntSave(nil); return }
            do {
                guard let item = try await DownloadManager.shared.save(data, named: self.fileName, from: self.url, isPrivate: self.isPrivate, profile: self.profile, window: window),
                      let file = item.destination else { return }
                self.keptHighlights = wanted
                // The saved copy, opened later, opens on the same page.
                if !self.isPrivate { Self.setPlace(page, for: file) }
            } catch {
                if let controller { Toast.show(SaveFailure.message(String(localized: "Couldn’t download the PDF", comment: "Toast when downloading a PDF fails; a reason may follow as its own sentence."), error), symbol: "exclamationmark.triangle", duration: 4, in: controller) }
            }
        }
    }

    private var fileName: String { url.lastPathComponent.lowercased().hasSuffix(".pdf") ? url.lastPathComponent : "Document.pdf" }

    /// Save As for a copy, with the highlights as they are now, on `sheetWindow` when it isn't in one. `done` says whether it was saved.
    func saveCopy(in sheetWindow: NSWindow? = nil, done: ((Bool) -> Void)? = nil) {
        guard let window = window ?? sheetWindow else { done?(false); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = fileName
        panel.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self, response == .OK, let target = panel.url else { done?(false); return }
                Task { @MainActor in
                    let wanted = self.highlights
                    guard let data = await self.bytes(with: wanted) else { self.couldntSave(nil); done?(false); return }
                    do {
                        try data.write(to: target, options: .atomic)
                        if !self.savesIntoFile { self.keptHighlights = wanted }
                        done?(true)
                    } catch {
                        self.couldntSave(error)
                        done?(false)
                    }
                }
            }
        }
    }

    /// The PDF's bytes with these highlights: as they came, when they're the file's own.
    private func bytes(with highlights: [PDFHighlight]) async -> Data? {
        if highlights == originalHighlights { return data }
        return await document?.save(highlights)
    }

    private func couldntSave(_ error: Error?) {
        guard let window, let controller = WindowManager.shared.controller(for: window) else { return }
        let message = String(localized: "Couldn’t save the PDF", comment: "Toast when saving a copy of a PDF fails; a reason may follow as its own sentence.")
        Toast.show(error.map { SaveFailure.message(message, $0) } ?? message, symbol: "exclamationmark.triangle", duration: 4, in: controller)
    }

    private static func setPlace(_ index: Int, for url: URL) {
        var all = UserDefaults.standard.dictionary(forKey: placesKey) ?? [:]
        all[key(for: url)] = [index, Date().timeIntervalSince1970]
        UserDefaults.standard.set(all, forKey: placesKey)
    }

    // MARK: Find

    private var matches: [(page: Int, range: NSRange)] = []
    private var matchIndex = 0
    private var matchedQuery = ""
    private var finding = 0

    /// Finds `query`, moving to the next (or previous) match. Returns where you are and how many there are; nil when
    /// a newer search came while this one waited for the PDF's text.
    func find(_ query: String, backwards: Bool, fromStart: Bool) async -> (place: Int, count: Int)? {
        finding += 1
        let search = finding
        guard pdfView.document != nil, !query.isEmpty else { clearFind(); return (0, 0) }
        if query != matchedQuery || fromStart {
            let found = await pdfView.matches(of: query)
            guard search == finding else { return nil }
            matches = found
            matchedQuery = query
            matchIndex = backwards ? found.count - 1 : 0
        } else if !matches.isEmpty {
            matchIndex = (matchIndex + (backwards ? -1 : 1) + matches.count) % matches.count
        }
        guard matches.indices.contains(matchIndex) else { pdfView.showMatches([], current: nil); return (0, 0) }
        pdfView.showMatches(matches, current: matchIndex)
        return (matchIndex + 1, matches.count)
    }

    func clearFind() {
        finding += 1
        matches = []
        matchedQuery = ""
        pdfView.clearFind()
    }

    #if DEBUG
    /// DebugBridge's `pdf` command: the bar's buttons, a page, or a search, from a test copy.
    func debug(_ command: String) {
        let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
        switch parts.first ?? "" {
        case "in": zoomIn()
        case "out": zoomOut()
        case "actual": actualSize()
        case "dark": toggleDarkPages()
        case "twoup": toggleTwoPages()
        case "sidebar": toggleSidebar()
        case "page": jump(toPage: Int(parts.last ?? "") ?? 1)
        case "highlight": highlightClicked()
        case "find": Task { _ = await find(parts.count > 1 ? parts[1] : "", backwards: false, fromStart: true) }
        default: break
        }
    }
    #endif

    // MARK: Highlighting

    /// The bar's highlighter: the selected text becomes a highlight; with nothing selected, it turns highlighting on
    /// or off, so the next text you select becomes one.
    func highlightClicked() {
        if pdfView.hasSelection { highlightSelection(nil); return }
        setHighlighting(!isHighlighting)
    }

    func setHighlighting(_ on: Bool) {
        isHighlighting = on
        pdfView.highlightsSelections = on
        highlightButton.showsFillAtRest = on
        highlightButton.setAccessibilityValue(on ? 1 : 0)
    }

    /// The highlight colors, from the bar's dot: the one picked is what comes next, and goes to the picked
    /// highlight or the selected text at once.
    private func showColors() {
        let entries: [MenuPanel.Entry] = PDFHighlightColor.Choice.allCases.map { choice in
            .item(MenuPanel.Item(title: choice.name, image: PDFHighlightColor.swatch(choice.color), isChecked: choice == PDFHighlightColor.current) { [weak self] in
                self?.pick(choice)
            })
        }
        MenuPanel.show(entries, from: colorButton, placement: .aboveTrailing)
    }

    func pick(_ choice: PDFHighlightColor.Choice) {
        PDFHighlightColor.current = choice
        colorButton.image = PDFHighlightColor.swatch(choice.color, side: Self.swatchSide)
        colorButton.setAccessibilityValue(choice.name)
        if let id = pdfView.selectedHighlight { recolor(id, choice) } else if pdfView.hasSelection { highlightSelection(choice) }
    }

    /// The selected text, highlighted in `choice` (the color picked last when nil): one highlight a page.
    @discardableResult
    func highlightSelection(_ choice: PDFHighlightColor.Choice?) -> Task<Void, Never>? {
        guard pdfView.allowsCommenting else { return nil }
        let color = PDFHighlightColor(choice ?? PDFHighlightColor.current)
        return Task { @MainActor [weak self] in
            guard let self else { return }
            let lines = await self.pdfView.selectedLines()
            guard !lines.isEmpty else { return }
            self.pdfView.clearSelection()
            let added = lines.map { PDFHighlight(page: $0.page, lines: $0.lines, color: color) }
            self.change(ZigzagPDFView.highlightTitle, to: self.highlights + added)
        }
    }

    func removeHighlight(_ id: UUID) {
        change(ZigzagPDFView.removeTitle, to: highlights.filter { $0.id != id })
    }

    func recolor(_ id: UUID, _ choice: PDFHighlightColor.Choice) {
        PDFHighlightColor.current = choice
        colorButton.image = PDFHighlightColor.swatch(choice.color, side: Self.swatchSide)
        colorButton.setAccessibilityValue(choice.name)
        change(String(localized: "Change Highlight Color", comment: "Undo action name, shown in the Edit menu as Undo Change Highlight Color."),
               to: highlights.map { $0.id == id ? Self.with($0) { $0.color = PDFHighlightColor(choice) } : $0 })
    }

    /// A highlight's note, as you'd write it; emptied, it goes.
    func setNote(_ note: String, for id: UUID) {
        change(String(localized: "Edit Note", comment: "Undo action name, shown in the Edit menu as Undo Edit Note. For a note on a highlight in a PDF."),
               to: highlights.map { $0.id == id ? Self.with($0) { $0.note = note } : $0 })
    }

    private static func with(_ highlight: PDFHighlight, _ change: (inout PDFHighlight) -> Void) -> PDFHighlight {
        var changed = highlight
        change(&changed)
        return changed
    }

    /// The note's panel, by its marker (or its first line, for a note not yet written).
    func openNote(_ id: UUID) {
        guard let highlight = highlights.first(where: { $0.id == id }) else { return }
        pdfView.selectedHighlight = id
        pdfView.reveal(highlight: id)
        layoutSubtreeIfNeeded()
        guard let anchor = pdfView.noteAnchor(of: id) else { return }
        PDFNotePanel.show(note: highlight.note, near: convert(anchor, from: pdfView), in: self) { [weak self] note in
            guard let self, let now = self.highlights.first(where: { $0.id == id }), now.note != note else { return }
            self.setNote(note, for: id)
            self.window?.makeFirstResponder(self.pdfView)
        }
    }

    /// One change to the highlights, which ⌘Z takes back (and ⇧⌘Z does again), saved into the file when it can be.
    private func change(_ name: String, to new: [PDFHighlight]) {
        let old = highlights
        guard new != old, !hasLeft else { return }
        pdfView.highlights = new
        if let undo = window?.undoManager {
            changesUndo = undo
            undo.registerUndo(withTarget: self) { viewer in viewer.change(name, to: old) }
            undo.setActionName(name)
        }
        if savesIntoFile { saveIntoFile() } else { tellWhereHighlightsStay() }
    }

    /// A PDF from the web keeps its highlights only while it's open: said once, with the way to keep them.
    private func tellWhereHighlightsStay() {
        guard !toldWhereHighlightsStay, hasUnsavedHighlights, let window, let controller = WindowManager.shared.controller(for: window) else { return }
        toldWhereHighlightsStay = true
        Toast.show(String(localized: "Highlights stay until you close this PDF", comment: "Toast after the first highlight on a PDF from the web, which can't be saved into the file. A Save a Copy… button follows."),
                   symbol: "highlighter",
                   action: (String(localized: "Save a Copy…", comment: "Toolbar button tooltip in the PDF viewer. For a PDF already on the Mac."), { [weak self] in self?.saveCopy() }),
                   duration: 5, in: controller)
    }

    /// The highlights as they are now, written into the file, one save at a time; a change during one is saved
    /// right after.
    private func saveIntoFile() {
        guard saving == nil else { savesAgain = true; return }
        saving = Task { @MainActor [weak self] in
            guard let self else { return }
            repeat {
                self.savesAgain = false
                let wanted = self.highlights
                guard self.savesIntoFile, let document = self.document, let data = await document.save(wanted) else { self.stopSavingIntoFile(nil); break }
                do {
                    self.fileStamp = try await Self.write(data, to: self.url, expecting: self.fileStamp)
                    self.keptHighlights = wanted
                } catch {
                    self.stopSavingIntoFile(error)
                    break
                }
            } while self.savesAgain
            self.saving = nil
            if self.closesWhenSaved { self.document?.close() }
        }
    }

    /// Waits for a save into the file under way. For tests.
    func saved() async { await saving?.value }

    /// The file's date and size, as Zigzag last saw them.
    nonisolated struct FileStamp: Equatable, Sendable {
        let date: Date?
        let size: Int?

        init?(_ url: URL) {
            // As the disk has them now, not as this address last read them.
            var fresh = url
            fresh.removeAllCachedResourceValues()
            guard let values = try? fresh.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
            date = values.contentModificationDate
            size = values.fileSize
        }
    }

    #if DEBUG
    /// Whether the last write into a file ran on the main thread. For tests.
    nonisolated(unsafe) static var debugWroteOnMain: Bool?
    #endif

    /// Into the file you opened and no other, keeping its place, name, Finder tags and other details, unless another
    /// app changed it since Zigzag read it. Off the main thread, so a big PDF doesn't hold up the window; returns the
    /// file's new stamp.
    private nonisolated static func write(_ data: Data, to url: URL, expecting stamp: FileStamp?) async throws -> FileStamp? {
        try await Task.detached(priority: .userInitiated) { try writeNow(data, to: url, expecting: stamp) }.value
    }

    private nonisolated static func writeNow(_ data: Data, to url: URL, expecting stamp: FileStamp?) throws -> FileStamp? {
        #if DEBUG
        debugWroteOnMain = Thread.isMainThread
        #endif
        guard url.isFileURL else { throw CocoaError(.fileWriteUnknown) }
        guard FileStamp(url) == stamp else { throw CocoaError(.fileWriteFileExists) }
        let room = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? FileManager.default.removeItem(at: room) }
        let staged = room.appendingPathComponent(url.lastPathComponent)
        try data.write(to: staged)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: staged)
        return FileStamp(url)
    }

    /// The file can't take the highlights (changed by another app, locked, its disk read only): they're kept here
    /// until the PDF closes, as a web PDF's are, and Save a Copy… keeps them.
    private func stopSavingIntoFile(_ error: Error?) {
        guard savesIntoFile else { return }
        savesIntoFile = false
        Diagnostics.note("PDF highlights not saved into the file", error.map { ($0 as NSError).domain + " \(($0 as NSError).code)" } ?? "the helper wrote nothing")
        guard let window, let controller = WindowManager.shared.controller(for: window) else { return }
        Toast.show(String(localized: "Couldn’t save the highlights in this PDF", comment: "Toast when highlights can't be written into a PDF on the Mac (changed by another app, or locked). A Save a Copy… button follows."),
                   symbol: "exclamationmark.triangle",
                   action: (String(localized: "Save a Copy…", comment: "Toolbar button tooltip in the PDF viewer. For a PDF already on the Mac."), { [weak self] in self?.saveCopy() }),
                   duration: 6, in: controller)
    }

    /// Closing without them: nothing more asks to keep them.
    func discardUnsavedHighlights() { keptHighlights = highlights }

    /// The viewer goes (its tab closed, or the tab went elsewhere): its note is kept, its changes leave the undo
    /// menu, and its PDF's connection to the helper ends, once a save into the file under way is done.
    func leave() {
        guard !hasLeft else { return }
        if let panel = PDFNotePanel.shown, panel.isDescendant(of: self) { panel.close() }
        hasLeft = true
        changesUndo?.removeAllActions(withTarget: self)
        if saving != nil { closesWhenSaved = true } else { document?.close() }
    }

    // MARK: Loading

    /// Fetches the PDF the way the page did: its cookies and the browser's user agent, so a PDF behind a sign-in
    /// comes too; a file on your Mac is read as it is. Nil when it can't, or it's past `limit` bytes (WebKit's own
    /// viewer shows then). Only the bytes: the helper is what reads them (`open`). `read` reads a file on your Mac.
    static func load(_ url: URL, from webView: WKWebView, userAgent: String?, limit: Int = SafePDF.maxInputBytes,
                     read: @escaping @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }) async -> Data? {
        if url.isFileURL {
            return await Task.detached {
                // Its size first: one past the limit is never read in.
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { return nil }
                return try? read(url)
            }.value
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        // WebKit's own copy first, once it has all of it: no second download, and nothing a fetch of our own could
        // get differently (a link that works once).
        switch await mainResourceData(of: webView, at: url) {
        case .data(let data): return data
        // Refetching would hit the same limit.
        case .tooLarge: return nil
        case .unavailable: break
        }
        return await fetch(url, from: webView, userAgent: userAgent, limit: limit)
    }

    /// A file on the web fetched again with the page's cookies and user agent, up to `limit` bytes.
    static func fetch(_ url: URL, from webView: WKWebView, userAgent: String?, limit: Int) async -> Data? {
        await fetchNamingEncoding(url, from: webView, userAgent: userAgent, limit: limit)?.data
    }

    /// Same, with the charset the reply named, if any.
    static func fetchNamingEncoding(_ url: URL, from webView: WKWebView, userAgent: String?, limit: Int) async -> (data: Data, encoding: String?)? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        // Only the cookies a link from another site would carry too: a "Strict" one, held back from the page's own
        // load when another site sent you there, isn't sent behind its back now.
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            .filter { $0.sameSitePolicy != .sameSiteStrict }
        let configuration = URLSessionConfiguration.ephemeral
        let storage = HTTPCookieStorage()
        cookies.forEach { storage.setCookie($0) }
        configuration.httpCookieStorage = storage
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent(userAgent, of: webView), forHTTPHeaderField: "User-Agent")
        let download = CappedDownload(limit: limit)
        guard let data = await download.fetch(request, configuration: configuration) else { return nil }
        return (data, download.textEncodingName)
    }

    /// The user agent the page was loaded with: what it said, else what the web view sends. Never CFNetwork's own,
    /// which bot checks turn away.
    static func userAgent(_ said: String?, of webView: WKWebView) -> String {
        if let said, !said.isEmpty { return said }
        if let custom = webView.customUserAgent, !custom.isEmpty { return custom }
        return WebKitSetup.userAgent
    }

    /// The bytes WebKit loaded for the page, once it's done loading them (WebKit's own unpublished call, as Safari
    /// has it). Nil if it can't say, or they aren't a PDF's: the viewer fetches the file itself then.
    private enum MainResource { case data(Data), tooLarge, unavailable }

    /// Whether the response's declared length (-1 if none) exceeds the viewer's limit.
    nonisolated static func isTooLarge(said length: Int64, limit: Int = PDFLimits.maxInputBytes) -> Bool { length > Int64(limit) }

    private static func mainResourceData(of webView: WKWebView, at url: URL) async -> MainResource {
        let selector = NSSelectorFromString("_getMainResourceDataWithCompletionHandler:")
        guard webView.responds(to: selector) else { return .unavailable }
        while webView.isLoading, webView.url == url, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard webView.url == url, !Task.isCancelled else { return .unavailable }
        typealias Call = @convention(c) (AnyObject, Selector, @escaping @convention(block) (NSData?, NSError?) -> Void) -> Void
        let call = unsafeBitCast(webView.method(for: selector), to: Call.self)
        let data: Data? = await withCheckedContinuation { continuation in
            let once = OSAllocatedUnfairLock(initialState: false)
            call(webView, selector) { data, _ in
                guard once.withLock({ done in defer { done = true }; return !done }) else { return }
                continuation.resume(returning: data as Data?)
            }
        }
        guard let data, data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil else { return .unavailable }
        return data.count <= SafePDF.maxInputBytes ? .data(data) : .tooLarge
    }

    /// The PDF opened in the helper. Nil when the helper can't read it (not a PDF, behind a password, or it failed):
    /// WebKit's viewer, which asks for a password, shows it instead.
    static func open(_ data: Data, from url: URL? = nil) async -> (SafePDF, SafePDF.Info)? {
        let document = SafePDF(data: data, source: url)
        guard let info = await document.open() else { return nil }
        return (document, info)
    }
}

/// One download, given up as soon as it says or shows it's past `limit` bytes: nothing more of it is held. With
/// `mayFollow`, a redirect is followed only where it says (a site icon's, FaviconStore).
nonisolated final class CappedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private let mayFollow: (@Sendable (URL) async -> Bool)?
    private let lock = NSLock()
    private var body = Data()
    private var tooBig = false
    private var done: CheckedContinuation<Data?, Never>?
    private var encoding: String?
    /// The charset the reply named, once it's in.
    var textEncodingName: String? { lock.withLock { encoding } }

    init(limit: Int, mayFollow: (@Sendable (URL) async -> Bool)? = nil) {
        self.limit = limit
        self.mayFollow = mayFollow
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let mayFollow else { completionHandler(request); return }
        guard let url = request.url else { completionHandler(nil); return }
        Task { completionHandler(await mayFollow(url) ? request : nil) }
    }

    func fetch(_ request: URLRequest, configuration: URLSessionConfiguration) async -> Data? {
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                lock.withLock { done = continuation }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        // An error, or a redirect not followed: not the file.
        let failed = ((response as? HTTPURLResponse)?.statusCode ?? 200) >= 300
        let said = response.expectedContentLength
        lock.withLock {
            if said > limit { tooBig = true }
            encoding = response.textEncodingName
        }
        completionHandler(failed || said > limit ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let over = lock.withLock { () -> Bool in
            guard !tooBig else { return true }
            if body.count + data.count > limit {
                tooBig = true
                body = Data()
                return true
            }
            body.append(data)
            return false
        }
        if over { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, result) = lock.withLock { () -> (CheckedContinuation<Data?, Never>?, Data?) in
            defer { done = nil }
            return (done, error == nil && !tooBig ? body : nil)
        }
        continuation?.resume(returning: result)
    }
}

/// The PDF's own table of contents, indented by level. Click a heading to go there; the one you're reading is marked.
private final class PDFContentsView: NSView {
    private let scroll = NSScrollView()
    private let stack = FlippedView()
    private var rows: [(row: ContentsRow, page: Int?)] = []
    var onPick: ((SafePDF.OutlineItem) -> Void)?
    var hasEntries: Bool { !rows.isEmpty }

    var outline: [SafePDF.OutlineItem] = [] {
        didSet { rebuild() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = stack
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func rebuild() {
        rows.forEach { $0.row.removeFromSuperview() }
        rows = []
        for item in outline {
            let row = ContentsRow(title: item.title, level: item.level)
            row.onClick = { [weak self] _ in self?.onPick?(item) }
            stack.addSubview(row)
            rows.append((row, item.page))
        }
        needsLayout = true
    }

    /// The section you're reading: the first heading on this page, or the last one before it.
    func markCurrent(_ index: Int) {
        let placed = rows.compactMap { row, page in page.map { (row, $0) } }
        let current = placed.first { $0.1 == index }?.0 ?? placed.last { $0.1 < index }?.0
        rows.forEach { $0.row.isSelected = $0.row === current }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        // The sidebar's rhythm: rows 8pt in from the edges, a hairline apart.
        let pad = Tokens.Metric.sidebarPadding
        var y = Tokens.Space.x1
        for (row, _) in rows {
            row.frame = NSRect(x: pad, y: y, width: bounds.width - pad * 2, height: Tokens.Metric.rowHeight)
            y += Tokens.Metric.rowHeight + Tokens.Metric.rowGap
        }
        stack.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(y + Tokens.Space.x2, bounds.height))
    }
}

/// "3 of 42" in the bar. Click it and type a page number to go there.
private final class PageNumberButton: InteractiveView, NSTextFieldDelegate {
    private let label = Label("", font: Tokens.Font.small(.medium), color: Tokens.Color.textSecondary)
    private let field = PlainTextField(font: Tokens.Font.small(.medium), placeholder: String(localized: "Page", comment: "Placeholder of the page number field in the PDF viewer's toolbar."))
    private var page = 0, count = 0
    var onJump: ((Int) -> Void)?
    /// Return or Esc in the field: typing goes back to the pages, not to a hidden field.
    var onDone: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = Tokens.Radius.control
        label.alignment = .center
        field.alignment = .center
        field.isHidden = true
        field.delegate = self
        [label, field].forEach { addSubview($0) }
        toolTip = String(localized: "Go to Page", comment: "Tooltip of the page number in the PDF viewer's toolbar.")
        setAccessibilityRole(.button)
        onClick = { [weak self] _ in self?.beginTyping() }
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(page: Int, of count: Int) {
        self.page = page
        self.count = count
        label.stringValue = String(localized: "\(page) of \(count)", comment: "The page you're on in the PDF viewer's toolbar, like “3 of 12”.")
        setAccessibilityLabel(String(localized: "Page \(page) of \(count)", comment: "VoiceOver label of the page number in the PDF viewer's toolbar."))
    }

    func fittingWidth(pages: Int) -> CGFloat {
        let widest = Label(String(localized: "\(pages) of \(pages)", comment: "The page you're on in the PDF viewer's toolbar, like “3 of 12”."), font: Tokens.Font.small(.medium), color: .clear)
        return ceil(widest.textWidth) + Tokens.Space.x4
    }

    override func layout() {
        super.layout()
        let h = label.lineHeight
        label.frame = NSRect(x: 0, y: label.centeredY(in: bounds.height), width: bounds.width, height: h)
        let fh = ceil(field.intrinsicContentSize.height)
        field.frame = NSRect(x: Tokens.Space.x1, y: field.centeredY(in: bounds.height), width: bounds.width - Tokens.Space.x2, height: fh)
    }

    override func stateDidChange(animated: Bool) {
        let fill: NSColor? = !field.isHidden ? Tokens.Color.fieldFill : isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.hoverFill : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false)
    }

    private func beginTyping() {
        field.stringValue = ""
        field.placeholderString = "\(page)"
        field.isHidden = false
        label.isHidden = true
        stateDidChange(animated: false)
        window?.makeFirstResponder(field)
    }

    private func endTyping() {
        field.isHidden = true
        label.isHidden = false
        stateDidChange(animated: false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let number = Int(field.stringValue.trimmingCharacters(in: .whitespaces))
            endTyping()
            onDone?()
            if let number { onJump?(number) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            endTyping()
            onDone?()
            return true
        default:
            return false
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) { endTyping() }
}


private final class ContentsRow: InteractiveView {
    private let label: Label
    private let level: Int

    init(title: String, level: Int) {
        self.level = level
        label = Label(title, font: level == 0 ? Tokens.Font.body(.medium) : Tokens.Font.body(), color: Tokens.Color.textPrimary)
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        toolTip = title
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let x = CardRow.inset - Label.inset + CGFloat(min(level, 4)) * Tokens.Space.x3
        let h = label.lineHeight
        label.frame = NSRect(x: x, y: label.centeredY(in: bounds.height), width: max(0, bounds.width - x - CardRow.inset), height: h)
    }

    override func stateDidChange(animated: Bool) {
        applyRowStyle(animated: animated)
        label.textColor = level == 0 || isSelected ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
    }
}
