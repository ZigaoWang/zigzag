import AppKit
import WebKit

/// PDFs in Zigzag's own viewer, from the web or your Mac: the pages, with our controls in a pill at the bottom: the
/// pages or contents down the side, where you are (click it to jump), zoom, two pages side by side, dark pages, and
/// Download for one from the web. One on your Mac has the file viewers' bar at the top instead: Open in its app and
/// Show in Finder. It reopens a PDF where you left off.
///
/// The PDF is never read here: Zigzag runs outside WebKit's sandbox, so the sandboxed PDF helper opens it
/// (`SafePDF`), and the pages are drawn from what it sends back (`ZigzagPDFView`). Zigzag only holds the bytes, to
/// send them there and to save them as they came. If the helper can't read a PDF, or fails on it, WebKit's own
/// viewer shows it instead.
///
/// WebKit still loads the PDF underneath, so Back, Forward, history, printing and reopening after a restart work as
/// for any page. The viewer fetches the same file with the page's cookies (PDFs behind a sign-in) and covers
/// WebKit's own, a quiet blank while it loads.
extension PDFPictures {
    static let key = "PDFDarkPictures"
    /// The choice changed.
    static let changed = Signal<Void>()

    /// Settings › Appearance › Pictures in dark PDFs.
    static var chosen: PDFPictures {
        get { PDFPictures(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .asTheyAre }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key); changed.send() }
    }
}

@MainActor
final class PDFViewerView: NSView {
    let url: URL
    private(set) var data: Data?
    private(set) var document: SafePDF?
    /// The title the PDF gives itself, once it's loaded and if it has one.
    var documentTitle: String?
    /// What the server named the file, if it did.
    var serverName: String?
    /// The page its address names (`#page=42`) comes before the one you left.
    var opensAtNamedPage = false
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
    /// The file viewers' bar, for a PDF on your Mac.
    private let header: FileHeaderView?
    private var showsSidebar = false
    private var saveWork: DispatchWorkItem?

    /// Links in the PDF open like links on a page: web links here, with their click; other apps' through `onExternalLink`.
    var onOpenLink: ((URL, NSEvent) -> Void)?
    var onExternalLink: ((URL) -> Void)?
    /// The PDF is here, its pages placed and its text ready to be asked for.
    var onShown: (() -> Void)?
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
    private var picturesToken: SignalToken?
    /// So a crossfade only runs on a real change.
    private var shownDark: Bool?

    /// Shown at once, blank while the PDF loads; `show(_:info:)` puts the pages in.
    init(url: URL, isPrivate: Bool, profile: UUID = Profile.defaultID) {
        self.url = url
        self.isPrivate = isPrivate
        self.profile = profile
        if url.isFileURL {
            let source = url.withoutFragment
            let name = source.lastPathComponent.removingPercentEncoding ?? source.lastPathComponent
            header = FileHeaderView(source: source, name: name, place: .finder, opens: true)
        } else {
            header = nil
        }
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = cgColor(Self.backdrop)

        pdfView.backdrop = Self.backdrop
        pdfView.bottomInset = Self.barHeight + Tokens.Space.x4
        pdfView.alphaValue = 0
        pdfView.onPageChanged = { [weak self] in self?.pageChanged() }
        pdfView.onOpenURL = { [weak self] url, click in self?.openLink(url, click: click) }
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
            if index == 0 { self?.thumbnails.showCurrent() }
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
        barItems.forEach { bar.addSubview($0) }
        // Round in the round bar: lit or hovered, each is a circle concentric with the capsule's ends.
        [sidebarButton, zoomOutButton, zoomInButton, twoPagesButton, darkButton, saveButton].forEach { $0.radius = Tokens.Metric.iconButton / 2 }
        bar.isHidden = true
        addSubview(bar)
        header.map(addSubview)
        bar.onLayout = { [weak self] in self?.layoutBar() }
        sidebarButton.onClick = { [weak self] _ in self?.toggleSidebar() }
        zoomOutButton.onClick = { [weak self] _ in self?.zoomOut() }
        zoomInButton.onClick = { [weak self] _ in self?.zoomIn() }
        twoPagesButton.onClick = { [weak self] _ in self?.toggleTwoPages() }
        darkButton.onClick = { [weak self] _ in self?.toggleDarkPages() }
        saveButton.onClick = { [weak self] _ in self?.save() }
        pageButton.onJump = { [weak self] number in self?.jump(toPage: number) }
        pageButton.onDone = { [weak self] in guard let self else { return }; self.window?.makeFirstResponder(self.pdfView) }
        darkPagesToken = DarkPages.changed.observe { [weak self] in self?.followDarkPages() }
        picturesToken = PDFPictures.changed.observe { [weak self] in self?.followDarkPages() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The pages are here: on the page its address names or you left off at, faded in over the blank once they're drawn.
    func show(_ document: SafePDF, info: SafePDF.Info) {
        self.document = document
        data = document.data
        document.onFail = { [weak self] in self?.onFail?() }
        spinner.stopAnimation(nil)
        // Sized first, so the pages are scaled for the window they're in and open at their top.
        layoutSubtreeIfNeeded()
        pdfView.twoUp = Self.twoPages
        twoPagesButton.showsFillAtRest = Self.twoPages
        // Dark from its first draw, if that's how you read PDFs.
        applyDarkPages()
        let saved = Self.place(for: url, size: document.data.count, isPrivate: isPrivate).flatMap { $0 < info.pageSizes.count ? $0 : nil }
        let named = Self.page(namedIn: url)
        pdfView.show(document, info: info, startPage: (opensAtNamedPage ? named ?? saved : saved ?? named) ?? 0)
        thumbnails.pages = pdfView
        contents.outline = info.outline
        // The Pages and Contents switch only when there are contents to show.
        sidebarSwitch.isHidden = !contents.hasEntries
        // The page was told as it showed, before its headings were here to mark one.
        shownPage = -1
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
        onShown?()
    }

    nonisolated override var isFlipped: Bool { true }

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
        let s = NSSize(width: 24, height: 24), top = headerHeight
        spinner.frame = NSRect(x: (bounds.width - s.width) / 2, y: top + (bounds.height - top - s.height) / 2, width: s.width, height: s.height)
    }

    /// What the bar over a PDF on your Mac takes of the top.
    var headerHeight: CGFloat { header == nil ? 0 : FileHeaderView.height }

    private func pagesFrame(side: CGFloat) -> NSRect {
        let top = headerHeight
        return NSRect(x: side, y: top, width: bounds.width - side, height: max(0, bounds.height - top))
    }

    private func layoutPanes() {
        let side = showsSidebar ? Self.sidebarWidth : 0, under = headerHeight, height = max(0, bounds.height - under)
        header?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: under)
        // The sidebar slides in from the left edge; it waits just off it while closed.
        sidebar.frame = NSRect(x: side - Self.sidebarWidth, y: under, width: Self.sidebarWidth, height: height)
        sidebarEdge.frame = NSRect(x: side - Tokens.Metric.hairline, y: under, width: Tokens.Metric.hairline, height: height)
        pdfView.frame = pagesFrame(side: side)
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

    /// The bar's buttons, in order; the page number is the one that isn't round. Download only for a PDF from the web.
    private var barItems: [NSView] {
        let items: [NSView] = [sidebarButton, pageButton, zoomOutButton, zoomInButton, twoPagesButton, darkButton]
        return header == nil ? items + [saveButton] : items
    }
    /// Round buttons the capsule's own inset from its edge: one margin all round, top, bottom, ends and between, so a
    /// lit button sits concentric in the capsule and never touches the next.
    private static var barInset: CGFloat { (barHeight - Tokens.Metric.iconButton) / 2 }

    private var barWidth: CGFloat {
        let items = barItems
        return Self.barInset * CGFloat(items.count + 1) + Tokens.Metric.iconButton * CGFloat(items.count - 1)
            + pageButton.fittingWidth(pages: pdfView.pageCount)
    }

    private func layoutBar() {
        let b = Tokens.Metric.iconButton, inset = Self.barInset
        var x = inset
        for item in barItems {
            let width = item === pageButton ? pageButton.fittingWidth(pages: pdfView.pageCount) : b
            item.frame = NSRect(x: x, y: inset, width: width, height: b)
            x += width + inset
        }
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
        guard pdfView.document != nil, let pages = pdfView.snapshot() else { return nil }
        guard let header, let strip = header.snapshot() else { return pages }
        // Drawn now, not lazily: the picture is drawn later off the main thread. Beside an open sidebar, the PDF's ground.
        let scale = window?.backingScaleFactor ?? 2
        guard bounds.width >= 1, bounds.height >= 1,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return pages }
        rep.size = bounds.size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return pages }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        context.cgContext.translateBy(x: 0, y: bounds.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        (layer?.backgroundColor.flatMap(NSColor.init(cgColor:)) ?? Self.backdrop).setFill()
        bounds.fill()
        strip.draw(in: header.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        pages.draw(in: pdfView.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    // MARK: Moving around

    private func jump(toPage number: Int) {
        guard pdfView.pageCount > 0 else { return }
        pdfView.go(toPage: min(max(number, 1), pdfView.pageCount) - 1, y: nil, animated: true)
        window?.makeFirstResponder(pdfView)
    }

    /// Never a file on your Mac: a local PDF's relative links would otherwise reach the files beside it.
    private func openLink(_ url: URL, click: NSEvent) {
        switch Reader.route(for: url) {
        case .browse: onOpenLink?(url, click)
        case .externalApp: onExternalLink?(url)
        case .ignore: break
        }
    }

    private func toggleSidebar() {
        showsSidebar.toggle()
        sidebarButton.showsFillAtRest = showsSidebar
        if showsSidebar {
            thumbnails.showCurrent()
            sidebar.isHidden = false
            sidebarEdge.isHidden = false
        }
        Tokens.Motion.animate(Tokens.Motion.snappy, evenFromKeyboard: true, moves: true, {
            let side = self.showsSidebar ? Self.sidebarWidth : 0
            self.sidebar.animator().frame.origin.x = side - Self.sidebarWidth
            self.sidebarEdge.animator().frame.origin.x = side - Tokens.Metric.hairline
            self.pdfView.animator().frame = self.pagesFrame(side: side)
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
        let dark = isDark
        guard dark != shownDark || PDFPictures.chosen != pdfView.darkPictures else { return }
        // A soft crossfade from the pages as they were, rather than a flash, where you can see it: the old look stays
        // until the new one is drawn. Light pages look the same whatever their pictures would do dark.
        guard dark != shownDark || dark, window != nil, pdfView.document != nil, let image = pdfView.snapshot() else {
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

    /// Around dark pages, the color the card and the pane's strip take from the PDF, so the title over it reads light
    /// even in a light window; nil around light pages, which sit on the card's own ground.
    private(set) var darkGround: NSColor?
    /// The pages went dark or light.
    var onDarkGroundChange: (() -> Void)?

    /// Dark pages: each page drawn dark by the helper (soft dark paper, light ink, its colors kept), and no page
    /// shadows, which would glow.
    private func applyDarkPages() {
        let dark = isDark
        shownDark = dark
        darkButton.showsFillAtRest = dark
        darkButton.symbol = dark ? "moon.fill" : "moon"
        pdfView.darkPictures = PDFPictures.chosen
        pdfView.isDark = dark
        pdfView.pageShadows = !dark
        let around = Self.around(dark: dark)
        pdfView.backdrop = around
        layer?.backgroundColor = cgColor(around)
        // Over dark pages the bar is dark too, as in a dark window; light pages give it back to the window's look.
        bar.appearance = dark ? NSAppearance(named: .darkAqua) : nil
        let ground = dark ? around : nil
        if ground != darkGround {
            darkGround = ground
            onDarkGroundChange?()
        }
        thumbnails.reload()
    }

    /// The page `#page=42` names, counted from 0, other parameters beside it or not (`#page=42&zoom=100`).
    static func page(namedIn url: URL) -> Int? {
        for parameter in (url.fragment ?? "").split(separator: "&") {
            let pair = parameter.split(separator: "=", maxSplits: 1)
            if pair.count == 2, pair[0].lowercased() == "page", let number = Int(pair[1]) { return max(number, 1) - 1 }
        }
        return nil
    }

    // MARK: Remembering your place

    private static let placesKey = "pdfPlaces"

    /// The PDF's address without what follows `?` or `#`: a web PDF's query often carries a sign-in token, which
    /// has no business sitting in your settings. The file's size stands in for it: the query may be all that tells
    /// one PDF from another.
    private static func key(for url: URL, size: Int) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        if !url.isFileURL, parts?.query != nil {
            parts?.query = nil
            parts?.fragment = String(size)
        }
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

    private static func place(for url: URL, size: Int, isPrivate: Bool) -> Int? {
        var all = UserDefaults.standard.dictionary(forKey: placesKey) ?? [:]
        let own = key(for: url, size: size)
        if let kept = all[own] as? [Any] { return kept.first as? Int }
        // Kept without the size, up to 1.1.0 beta 12: the first PDF opened at that address takes it over.
        guard !url.isFileURL, let end = own.lastIndex(of: "#"), url.query() != nil else { return nil }
        let old = String(own[..<end])
        guard let kept = all[old] as? [Any] else { return nil }
        if !isPrivate {
            all[old] = nil
            all[own] = kept
            UserDefaults.standard.set(all, forKey: placesKey)
        }
        return kept.first as? Int
    }

    /// The page you're on, kept a moment after you stop (not while scrolling past), for the last 200 PDFs.
    private func rememberPlace(_ index: Int) {
        guard !isPrivate, let data else { return }
        saveWork?.cancel()
        let key = Self.key(for: url, size: data.count)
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
    /// Page As (⌘S) asks where a copy goes. Either way, the bytes as they came, untouched.
    func save() {
        guard let data, let window else { return }
        let name = Self.fileName(of: url, serverName: serverName)
        let host = WindowManager.shared.promptHost(for: window)
        if url.isFileURL {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = name
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let target = panel.url else { return }
                MainActor.assumeIsolated {
                    do { try data.write(to: target, options: .atomic) } catch {
                        host?.promptToast(SaveFailure.message(String(localized: "Couldn’t save the PDF", comment: "Toast when saving a copy of a PDF fails; a reason may follow as its own sentence."), error), symbol: "exclamationmark.triangle", duration: 4)
                    }
                }
            }
            return
        }
        let page = pdfView.currentPage
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                guard let item = try await DownloadManager.shared.save(data, named: name, from: self.url, isPrivate: self.isPrivate, profile: self.profile, window: window),
                      let file = item.destination else { return }
                // The saved copy, opened later, opens on the same page.
                if !self.isPrivate { Self.setPlace(page, for: file, size: data.count) }
            } catch {
                host?.promptToast(SaveFailure.message(String(localized: "Couldn’t download the PDF", comment: "Toast when downloading a PDF fails; a reason may follow as its own sentence."), error), symbol: "exclamationmark.triangle", duration: 4)
            }
        }
    }

    /// What a copy is saved as: the server's name, else the address's own .pdf name.
    static func fileName(of url: URL, serverName: String?) -> String {
        if let given = serverName?.trimmingCharacters(in: .whitespacesAndNewlines), !given.isEmpty {
            return given.lowercased().hasSuffix(".pdf") ? given : given + ".pdf"
        }
        return url.lastPathComponent.lowercased().hasSuffix(".pdf") ? url.lastPathComponent : "Document.pdf"
    }

    private static func setPlace(_ index: Int, for url: URL, size: Int) {
        var all = UserDefaults.standard.dictionary(forKey: placesKey) ?? [:]
        all[key(for: url, size: size)] = [index, Date().timeIntervalSince1970]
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
            matchIndex = backwards ? found.count - 1 : fromStart ? 0 : pdfView.match(fromSelectionIn: found) ?? 0
        } else if !matches.isEmpty {
            matchIndex = (matchIndex + (backwards ? -1 : 1) + matches.count) % matches.count
        }
        guard matches.indices.contains(matchIndex) else { pdfView.showMatches([], current: nil); return (0, 0) }
        pdfView.showMatches(matches, current: matchIndex)
        return (matchIndex + 1, matches.count)
    }

    /// The match you're on, from 0.
    var findPlace: Int? { matches.indices.contains(matchIndex) ? matchIndex : nil }

    /// The selected text for Use Selection for Find, which starts from it even for the words already searched.
    func selectionToFind() async -> String? {
        matchedQuery = ""
        return await pdfView.selectionToFind()
    }

    /// Marks what `find` found before, back on this tab: `at` is the match you were on, and the pages stay where they are.
    func findAgain(_ query: String, at index: Int) async -> (place: Int, count: Int)? {
        finding += 1
        let search = finding
        let found = await pdfView.matches(of: query)
        guard search == finding else { return nil }
        matches = found
        matchedQuery = query
        matchIndex = found.indices.contains(index) ? index : 0
        pdfView.showMatches(found, current: findPlace, reveals: false)
        return findPlace.map { ($0 + 1, found.count) } ?? (0, 0)
    }

    func clearFind() {
        finding += 1
        matches = []
        matchedQuery = ""
        pdfView.clearFind()
    }

    #if DEBUG
    /// The bar and its buttons, in the bar's terms, and each button's corner radius.
    var debugBarIsDark: Bool { bar.effectiveAppearance.isDark }

    var debugBar: (bounds: NSRect, items: [(frame: NSRect, radius: CGFloat)]) {
        layoutSubtreeIfNeeded()
        return (bar.bounds, barItems.map { ($0.frame, $0.layer?.cornerRadius ?? 0) })
    }
    var debugHasDownload: Bool { barItems.contains { $0 === saveButton } && saveButton.superview != nil }
    var debugHeader: FileHeaderView? { header }
    /// The headings that have a row in Contents now, and the one marked.
    var debugContents: (titles: [String], marked: String?) { (contents.debugTitles, contents.debugMarked) }
    func debugScrollContents(to index: Int) { contents.debugScroll(to: index) }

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
        case "find": Task { _ = await find(parts.count > 1 ? parts[1] : "", backwards: false, fromStart: true) }
        default: break
        }
    }
    #endif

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
    static func fetchNamingEncoding(_ url: URL, from webView: WKWebView, userAgent: String?, limit: Int) async -> (data: Data, encoding: String?, type: String?)? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        // Only the cookies a link from another site would carry too: a "Strict" one, held back from the page's own
        // load when another site sent you there, isn't sent behind its back now.
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            .filter { $0.sameSitePolicy != .sameSiteStrict }
        let configuration = URLSessionConfiguration.ephemeral
        let storage = HTTPCookieStorage()
        cookies.forEach { storage.setCookie($0) }
        configuration.httpCookieStorage = storage
        configuration.followsProxies(of: webView.configuration.websiteDataStore)
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent(userAgent, of: webView), forHTTPHeaderField: "User-Agent")
        let download = CappedDownload(limit: limit)
        guard let data = await download.fetch(request, configuration: configuration) else { return nil }
        return (data, download.textEncodingName, download.mimeType)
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
        while webView.isLoading, webView.url == url, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard webView.url == url, !Task.isCancelled else { return .unavailable }
        guard let data = await WebKitPrivateAPI.mainResourceData(of: webView),
              data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil else { return .unavailable }
        return data.count <= SafePDF.maxInputBytes ? .data(data) : .tooLarge
    }

    /// The PDF opened in the helper. Nil when the helper can't read it (not a PDF, behind a password, or it failed),
    /// or the open budget is full: WebKit's viewer, which asks for a password, shows it instead.
    static func open(_ data: Data, from url: URL? = nil) async -> (SafePDF, SafePDF.Info)? {
        await open(SafePDF(data: data, source: url))
    }

    static func open(_ document: SafePDF) async -> (SafePDF, SafePDF.Info)? {
        // Its tab closed meanwhile: the next PDF doesn't wait for this one.
        let info = await withTaskCancellationHandler { await document.open() } onCancel: { Task { @MainActor in document.close() } }
        guard let info else { return nil }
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
    private var type: String?
    /// The charset the reply named, once it's in.
    var textEncodingName: String? { lock.withLock { encoding } }
    /// The type the reply named, once it's in.
    var mimeType: String? { lock.withLock { type } }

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
            type = response.mimeType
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
/// Only the headings near the ones in view have a row: a long manual has thousands.
private final class PDFContentsView: NSView {
    private let scroll = NSScrollView()
    private let stack = FlippedView()
    /// By the heading's place in the outline.
    private var rows: [Int: ContentsRow] = [:]
    private var current: Int?
    var onPick: ((SafePDF.OutlineItem) -> Void)?
    var hasEntries: Bool { !outline.isEmpty }

    var outline: [SafePDF.OutlineItem] = [] {
        didSet {
            rows.values.forEach { $0.removeFromSuperview() }
            rows = [:]
            current = nil
            needsLayout = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = stack
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(fillNear), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// The section you're reading: the first heading on this page, or the last one before it.
    func markCurrent(_ page: Int) {
        let now = outline.firstIndex { $0.page == page } ?? outline.lastIndex { $0.page.map { $0 < page } ?? false }
        guard now != current else { return }
        if let current { rows[current]?.isSelected = false }
        if let now { rows[now]?.isSelected = true }
        current = now
    }

    // The sidebar's rhythm: rows 8pt in from the edges, a hairline apart.
    private static let step = Tokens.Metric.rowHeight + Tokens.Metric.rowGap

    private func rowFrame(_ index: Int) -> NSRect {
        let pad = Tokens.Metric.sidebarPadding
        return NSRect(x: pad, y: Tokens.Space.x1 + CGFloat(index) * Self.step, width: bounds.width - pad * 2, height: Tokens.Metric.rowHeight)
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        let height = Tokens.Space.x1 + CGFloat(outline.count) * Self.step + Tokens.Space.x2
        stack.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(height, bounds.height))
        for (index, row) in rows { row.frame = rowFrame(index) }
        fillNear()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        fillNear()
    }

    /// Rows for the headings in view and as many again either side; those farther away go. None while the list is out
    /// of sight.
    @objc private func fillNear() {
        guard hasEntries, !isHiddenOrHasHiddenAncestor else { return }
        let seen = scroll.contentView.bounds.insetBy(dx: 0, dy: -scroll.contentView.bounds.height)
        let first = Int((seen.minY / Self.step).rounded(.down)), last = Int((seen.maxY / Self.step).rounded(.up))
        let near = (first..<last + 1).clamped(to: outline.indices)
        // One being pressed or typed at stays until it's let go.
        for (index, row) in rows where !near.contains(index) && !row.isPressed && window?.firstResponder !== row {
            row.removeFromSuperview()
            rows[index] = nil
        }
        // From the last one up, each behind the one after it, so VoiceOver reads them in order.
        var next = rows.keys.filter { $0 >= near.upperBound }.min().flatMap { rows[$0] }
        for index in near.reversed() {
            if let row = rows[index] { next = row; continue }
            let item = outline[index], row = ContentsRow(title: item.title, level: item.level)
            row.onClick = { [weak self] _ in self?.onPick?(item) }
            row.isSelected = index == current
            row.frame = rowFrame(index)
            stack.addSubview(row, positioned: next == nil ? .above : .below, relativeTo: next)
            rows[index] = row
            next = row
        }
    }

    #if DEBUG
    var debugTitles: [String] { stack.subviews.compactMap { $0.accessibilityLabel() } }
    var debugMarked: String? { stack.subviews.first { ($0 as? ContentsRow)?.isSelected == true }?.accessibilityLabel() }
    func debugScroll(to index: Int) {
        scroll.contentView.scroll(to: NSPoint(x: 0, y: rowFrame(index).minY))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
    #endif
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
        // A pill, as round as the bar's other buttons.
        layer?.cornerRadius = Tokens.Metric.iconButton / 2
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
        setAccessibilityLabel(ZigzagPDFView.name(ofPage: page, of: count))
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
