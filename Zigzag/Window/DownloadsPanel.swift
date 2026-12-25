import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// One download, a row in the panel's list: the file's icon or a picture of it, its name, progress or size in quiet
/// text, and its buttons at the trailing end. Rows take the one row look (`applyRowStyle`).
final class DownloadRowView: InteractiveView, NSDraggingSource {
    private let icon = NSImageView()
    private let name = Label("", font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
    private let status = Label("", font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    private let bar = ColorView(color: Tokens.Color.progressTrack)
    private let fill = ColorView(color: Tokens.Color.accent)
    let actionButton = IconButton(symbol: "magnifyingglass", size: .compact, toolTip: String(localized: "Show in Finder", comment: "Tooltip of a download's button in the downloads panel: shows the file in Finder."))
    /// Pause or resume, beside Cancel, while a download is under way or paused.
    let pauseButton = IconButton(symbol: "pause", size: .compact, toolTip: String(localized: "Pause", comment: "Tooltip of a download's button in the downloads panel: pauses the download."))
    /// Says a click on this row opens the file when it finishes, then that it will: a quiet mark, not a button; the
    /// click is the row's.
    private let promiseMark: NSImageView = {
        let mark = NSImageView(image: Tokens.Symbol.image("arrow.up.forward.app", size: Tokens.Symbol.compactGlyph))
        mark.imageScaling = .scaleNone
        mark.frame.size = NSSize(width: Tokens.Metric.compactIconButton, height: Tokens.Metric.compactIconButton)
        mark.setAccessibilityElement(false)
        return mark
    }()
    /// What the trailing button does for this download: Show in Finder, Cancel, Try Again…
    var onAction: (() -> Void)?
    private(set) var item: DownloadItem?
    /// The newest download, finished in the last few minutes: the one you're looking for. Its status says so, in
    /// the space's accent; nothing else about the row changes.
    var isNewest = false
    #if DEBUG
    /// The line under its name, as the row shows it.
    var debugStatus: String { status.stringValue }
    var debugPromiseShown: Bool { !promiseMark.isHidden }
    var debugPromiseMark: (tint: NSColor?, toolTip: String?) { (promiseMark.contentTintColor, promiseMark.toolTip) }
    var debugActionHidden: Bool { actionButton.isHidden }
    var debugBarHidden: Bool { bar.isHidden }
    /// The status label as placed, the lines it may take, the height its whole text needs at its width, and how far
    /// down its drawn text reaches.
    var debugStatusLines: (frame: NSRect, lines: Int, needs: CGFloat, inkBottom: CGFloat) {
        let probe = NSTextField(wrappingLabelWithString: status.stringValue)
        probe.font = status.font
        let needs = ceil(probe.sizeThatFits(NSSize(width: status.frame.width, height: 10_000)).height)
        var inkBottom: CGFloat = 0
        if let rep = status.bitmapImageRepForCachingDisplay(in: status.bounds) {
            status.cacheDisplay(in: status.bounds, to: rep)
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 {
                    inkBottom = CGFloat(y + 1) * status.bounds.height / CGFloat(rep.pixelsHigh)
                    break
                }
            }
        }
        return (status.frame, status.maximumNumberOfLines, needs, inkBottom)
    }
    var debugStatusLineHeight: CGFloat { status.lineHeight }
    #endif
    /// Whether its file was gone when the row was last set, looked at once per `configure`.
    private var fileMissing = false
    private var isFresh: Bool {
        guard isNewest, let item, item.state == .finished, !fileMissing else { return false }
        return Date().timeIntervalSince(item.arrived) < 5 * 60
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = Tokens.Radius.small
        icon.layer?.cornerCurve = .continuous
        icon.layer?.masksToBounds = true
        name.lineBreakMode = .byTruncatingMiddle
        bar.wantsLayer = true
        bar.layer?.cornerRadius = Self.barHeight / 2
        fill.wantsLayer = true
        fill.layer?.cornerRadius = Self.barHeight / 2
        bar.addSubview(fill)
        [icon, name, status, bar, actionButton, pauseButton, promiseMark].forEach { addSubview($0) }
        // Tabbing onto the row brings its button out, so the keyboard reaches it as the pointer does.
        keyboardFocusChanged = { [weak self] _ in self?.refreshAction() }
        actionButton.onClick = { [weak self] _ in self?.onAction?() }
        // Tabbing to a button in a row scrolled out of the list brings the whole row into view, not just the button.
        actionButton.keyboardFocusChanged = { [weak self] focused in
            self?.refreshAction()
            if focused, let self { self.scrollToVisible(self.bounds) }
        }
        pauseButton.keyboardFocusChanged = { [weak self] focused in
            if focused, let self { self.scrollToVisible(self.bounds) }
        }
        // A finished file drags out of the list, into Finder, Mail or any app, like a file in Finder. A handed-off
        // file with its file on disk drags out too (#699).
        onDragStart = { [weak self] event in
            guard let self, let item = self.item, item.state == .finished || item.state == .handedOff,
                  let url = item.destination,
                  FileManager.default.fileExists(atPath: url.path) else { return false }
            let dragItem = NSDraggingItem(pasteboardWriter: url as NSURL)
            let image = NSWorkspace.shared.icon(forFile: url.path)
            dragItem.setDraggingFrame(self.icon.frame, contents: image)
            self.beginDraggingSession(with: [dragItem], event: event, source: self)
            return true
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Onto a page in Zigzag too, as a file from Finder goes.
        context == .outsideApplication ? [.copy, .link, .generic] : .copy
    }

    required init?(coder: NSCoder) { fatalError() }

    /// What the shown icon was made for.
    private struct IconKey: Equatable {
        var item: ObjectIdentifier
        var state: DownloadItem.State
        var path: String
        var missing: Bool
    }
    private var shownIcon: IconKey?
    #if DEBUG
    /// For tests: the icon shown, and how many times it was made.
    var debugIcon: NSImage? { icon.image }
    private(set) var debugIconsMade = 0
    #endif

    /// Previews made for finished files, by path, so reopening the panel doesn't make them again.
    private static var thumbnails: [String: NSImage] = [:]

    /// "3.7 of 9 MB": the unit once when both share it, so it fits beside the buttons.
    static func progress(_ done: Int64, of total: Int64, _ formatter: ByteCountFormatter) -> String {
        let a = formatter.string(fromByteCount: done), b = formatter.string(fromByteCount: total)
        let unitA = a.split(separator: " ").last, unitB = b.split(separator: " ").last
        guard unitA == unitB, let number = a.split(separator: " ").first else {
            return String(localized: "\(a) of \(b)", comment: "Under a download's name in the downloads panel: how much has come of how much, like 3.7 MB of 9 MB.")
        }
        return String(localized: "\(number) of \(b)", comment: "Under a download's name in the downloads panel: how much has come of how much, the unit said once, like 3.7 of 9 MB.")
    }

    #if DEBUG
    /// For tests: a failed download's line in another language.
    static var debugFailedStatus: ((String?) -> String)?
    #endif

    /// What a failed download says under its name: that it didn't finish, then why in a few words, like "Not enough
    /// space on your Mac" or "“Downloads” is on a disk that isn’t connected".
    static func failedStatus(_ failure: String?) -> String {
        #if DEBUG
        if let debugFailedStatus { return debugFailedStatus(failure) }
        #endif
        return failure.map { String(localized: "Didn’t finish. \($0).", comment: "Under a download's name in the downloads panel: the download failed, then why, like Not enough space on your Mac.") }
            ?? String(localized: "Didn’t finish", comment: "Under a download's name in the downloads panel: the download failed.")
    }

    private static func timeLeft(_ seconds: Double) -> String {
        if seconds < 5 { return String(localized: "a few seconds left", comment: "Under a download's name in the downloads panel: time left, after the amount and a comma.") }
        if seconds < 60 {
            let seconds = Int(seconds.rounded())
            return String(localized: "\(seconds) seconds left", comment: "Under a download's name in the downloads panel: time left, after the amount and a comma.")
        }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 {
            return minutes == 1 ? String(localized: "a minute left", comment: "Under a download's name in the downloads panel: time left, after the amount and a comma.")
                                : String(localized: "\(minutes) minutes left", comment: "Under a download's name in the downloads panel: time left, after the amount and a comma.")
        }
        let hours = Int((seconds / 3600).rounded())
        return hours == 1 ? String(localized: "about an hour left", comment: "Under a download's name in the downloads panel: time left, after the amount and a comma.")
                          : String(localized: "about \(hours) hours left", comment: "Under a download's name in the downloads panel: time left, after the amount and a comma.")
    }

    /// The file's own icon, as Finder shows it (a disk image looks like one); a picture of it for images, PDFs and
    /// videos once they're here.
    private func showIcon(for item: DownloadItem) {
        // Rows are configured again on every progress tick: an icon already shown for the same file stays.
        let key = IconKey(item: ObjectIdentifier(item), state: item.state, path: item.destination?.path ?? item.filename, missing: fileMissing)
        guard key != shownIcon || icon.image == nil else { return }
        shownIcon = key
        #if DEBUG
        debugIconsMade += 1
        #endif
        if item.state == .handedOff && item.destination == nil {
            // A glyph at text size, centered in the icon column, not stretched to a file icon's size.
            icon.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 17, weight: .regular))
            icon.imageScaling = .scaleNone
            icon.contentTintColor = Tokens.Color.textSecondary
            return
        }
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = nil
        let path = item.destination?.path ?? item.filename
        let type = UTType(filenameExtension: (path as NSString).pathExtension) ?? .data
        icon.image = NSWorkspace.shared.icon(for: type)
        guard item.state == .finished || item.state == .handedOff, let url = item.destination, !fileMissing else { return }
        icon.image = NSWorkspace.shared.icon(forFile: url.path)
        guard type.conforms(to: .image) || type.conforms(to: .pdf) || type.conforms(to: .movie) else { return }
        if let cached = Self.thumbnails[url.path] { icon.image = cached; return }
        let scale = window?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64), scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] thumbnail, _ in
            guard let image = thumbnail?.nsImage else { return }
            DispatchQueue.main.async {
                Self.thumbnails[url.path] = image
                if self?.item === item { self?.icon.image = image }
            }
        }
    }

    func configure(_ item: DownloadItem) {
        self.item = item
        fileMissing = item.fileIsMissing
        let missingDisk = item.missingDisk
        name.stringValue = item.filename
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        // "0 bytes", as Finder's sizes read, not "Zero KB".
        formatter.allowsNonnumericFormatting = false
        switch item.state {
        case .downloading:
            let done = formatter.string(fromByteCount: item.completedBytes)
            let amount = item.totalBytes > 0 ? Self.progress(item.completedBytes, of: item.totalBytes, formatter) : done
            status.stringValue = item.secondsLeft.map {
                let left = Self.timeLeft($0)
                return String(localized: "\(amount), \(left)", comment: "Under a download's name in the downloads panel: how much has come, then the time left, like 3.7 of 9 MB, a minute left.")
            } ?? amount
            // Clicked, and the site hasn't sent the file yet.
            if item.isStarting {
                status.stringValue = String(localized: "Starting…", comment: "Under a download's name in the downloads panel: the download was clicked and is waiting for the site to send the file.")
            }
            actionButton.symbol = "xmark"
            actionButton.toolTip = String(localized: "Cancel", comment: "Tooltip of a download's button in the downloads panel: stops the download.")
            pauseButton.symbol = "pause"
            pauseButton.toolTip = String(localized: "Pause", comment: "Tooltip of a download's button in the downloads panel: pauses the download.")
        case .paused:
            let done = formatter.string(fromByteCount: item.completedBytes)
            let total = formatter.string(fromByteCount: item.totalBytes)
            status.stringValue = item.totalBytes > 0 ? String(localized: "Paused, \(done) of \(total)", comment: "Under a download's name in the downloads panel: a paused download, and how much of it has come, like 3.7 MB of 9 MB.")
                                                     : String(localized: "Paused", comment: "Under a download's name in the downloads panel: the download is paused.")
            if let missingDisk { status.stringValue = missingDisk }
            actionButton.symbol = "xmark"
            actionButton.toolTip = String(localized: "Cancel", comment: "Tooltip of a download's button in the downloads panel: stops the download.")
            pauseButton.symbol = "play"
            pauseButton.toolTip = String(localized: "Resume", comment: "Tooltip of a download's button in the downloads panel: carries on with a paused download.")
        case .finished, .handedOff:
            // What the row can do follows whether Zigzag has a file, not what the state is called: a URL handoff is
            // a record of a link, while a File handoff downloaded the file itself (#699).
            if item.state == .handedOff && item.destination == nil {
                // A record of a link sent somewhere else: the rule's own words, and nothing to open here.
                status.stringValue = item.handoffLine ?? item.sourceURL?.host() ?? ""
                actionButton.symbol = "link"
                actionButton.toolTip = nil
            } else if fileMissing {
                // Deleted or moved since: say so, and offer to fetch it again when that's possible.
                let canFetch = ["http", "https"].contains(item.sourceURL?.scheme?.lowercased() ?? "")
                // A handed-off file macOS cleared keeps its handoff sentence first.
                let gone = String(localized: "Moved or deleted", comment: "Under a download's name in the downloads panel: the downloaded file is no longer where it was saved.")
                status.stringValue = Words.sentences(item.handoffLine ?? "", gone)
                actionButton.symbol = canFetch ? "arrow.down" : "xmark"
                actionButton.toolTip = canFetch ? String(localized: "Download Again", comment: "Tooltip of a download's button in the downloads panel: downloads the missing file again.") : String(localized: "Remove", comment: "Tooltip of a download's button in the downloads panel: takes the download off the list.")
            } else {
                let size = formatter.string(fromByteCount: max(item.totalBytes, item.completedBytes))
                let site = item.sourceURL.flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0.host() : nil }
                    .map { $0.withoutWWW }
                // A handed-off file says where it went instead of its size.
                if let line = item.handoffLine {
                    status.stringValue = line
                } else {
                    status.stringValue = isFresh ? String(localized: "Just downloaded", comment: "Under a download's name in the downloads panel: the file has just finished downloading.")
                        : site.map { String(localized: "\(size) from \($0)", comment: "Under a download's name in the downloads panel: the file's size and the site it came from, like 9 MB from example.com.") } ?? size
                }
                actionButton.symbol = "magnifyingglass"
                actionButton.toolTip = String(localized: "Show in Finder", comment: "Tooltip of a download's button in the downloads panel: shows the file in Finder.")
            }
        case .failed, .cancelled:
            // Say what happened, and offer to try again rather than only to remove it.
            let canRetry = DownloadManager.shared.canRetry(item)
            status.stringValue = item.state == .failed ? Self.failedStatus(item.failure)
                : String(localized: "Canceled", comment: "Under a download's name in the downloads panel: the download was stopped.")
            actionButton.symbol = canRetry ? "arrow.clockwise" : "xmark"
            actionButton.toolTip = canRetry ? String(localized: "Try Again", comment: "Tooltip of a download's button in the downloads panel: downloads the file again.") : String(localized: "Remove", comment: "Tooltip of a download's button in the downloads panel: takes the download off the list.")
        }
        // Without its disk the row has a sentence instead, which may need the room to wrap.
        bar.isHidden = (item.state != .downloading && item.state != .paused) || missingDisk != nil
        stateDidChange(animated: false)
        pauseButton.isHidden = !(item.state == .paused || DownloadManager.shared.canPause(item))
        // A paused bar is quiet, so it reads as stopped.
        fill.color = item.state == .paused ? Tokens.Color.textTertiary : Tokens.Color.accent
        showIcon(for: item)
        isEnabled = true
        // Something that needs you reads in the caution color.
        status.textColor = item.state == .failed ? Tokens.Color.caution : isFresh ? Brand.Theme.for(self).accent : Tokens.Color.textSecondary
        if item.state == .handedOff && item.destination == nil {
            // A record, not something to open: no button, and nothing it could do.
            setAccessibilityRole(.staticText)
            setAccessibilityCustomActions(nil)
        } else {
            setAccessibilityRole(.button)
            // VoiceOver offers the row's button as an action, hidden or not.
            let title = actionButton.toolTip ?? ""
            setAccessibilityCustomActions(title.isEmpty ? nil : [NSAccessibilityCustomAction(name: title) { [weak self] in
                MainActor.assumeIsolated { self?.onAction?() }
                return true
            }])
        }
        setAccessibilityLabel(String(localized: "\(item.filename), \(status.stringValue)", comment: "VoiceOver name of a download in the downloads panel: the file's name, then what's under it."))
        needsLayout = true
    }

    /// The progress line under a download that's under way, as thick as the update card's.
    private static let barHeight = UpdateBar.height

    /// File icon column from the row edge; the folder row centers its glyph in it so names and title align.
    static let iconColumn: (x: CGFloat, width: CGFloat) = (CardRow.inset - 2, Tokens.Space.x8)

    /// Only a download still coming in, of a type Open doesn't refuse, can be clicked to open when it finishes.
    private var canPromise: Bool { item.map(DownloadManager.mayPromiseOpen) ?? false }

    /// The width of a row under way whose status is a typical one, like "999.9 of 999.9 MB, 59 minutes left": the
    /// panel's width comes from this, not from the rows it has, so it never changes as they do (#740).
    static let typicalWidth: CGFloat = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let amount = progress(999_900_000, of: 999_900_000, formatter)
        let left = timeLeft(59 * 60)
        let sample = Label(String(localized: "\(amount), \(left)", comment: "Under a download's name in the downloads panel: how much has come, then the time left, like 3.7 of 9 MB, a minute left."),
                           font: Tokens.Font.small())
        let x = iconColumn.x + iconColumn.width + CardRow.inset - Label.inset
        // Cancel, Pause and the open-when-finished glyph.
        let buttons = Tokens.Metric.compactIconButton * 3
        return ceil(x + sample.inkWidth + Label.inset * 2 + Tokens.Space.x2 + buttons + iconColumn.x)
    }()

    /// A row's height with its status on one line.
    static let height = Tokens.Space.x12 + Tokens.Space.x2

    /// The most lines a status takes: one too long for a line, like a failure's reason, wraps rather than being cut (#740).
    static let statusLines = 3

    /// Where the name and status start in a row this wide, and how wide they are, clear of the buttons.
    private func textColumn(_ rowWidth: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let pad = Self.iconColumn.x
        let x = pad + Self.iconColumn.width + CardRow.inset - Label.inset
        var right = rowWidth - pad - actionButton.frame.width
        // The glyph's slot is reserved so the name doesn't shorten when it appears.
        if canPromise || !pauseButton.isHidden { right -= pauseButton.frame.width }
        if canPromise { right -= promiseMark.frame.width }
        return (x, max(0, right - Tokens.Space.x2 - x))
    }

    private var measuredLines: (text: String, width: CGFloat, lines: Int)?

    /// The status's lines at this width: one under way or when it fits, else as many as it wraps to, up to `statusLines`.
    private func statusLineCount(_ width: CGFloat) -> Int {
        guard bar.isHidden, !status.fitsOneLine(width) else { return 1 }
        let text = status.stringValue
        if let measuredLines, measuredLines.text == text, measuredLines.width == width { return measuredLines.lines }
        let probe = NSTextField(wrappingLabelWithString: text)
        probe.font = status.font
        let height = probe.sizeThatFits(NSSize(width: width, height: 10_000)).height
        let lines = min(Self.statusLines, max(2, Int((height / status.lineHeight).rounded())))
        measuredLines = (text, width, lines)
        return lines
    }

    /// The row's height at this width: taller by a line for each extra line its status wraps to.
    func height(forWidth rowWidth: CGFloat) -> CGFloat {
        Self.height + CGFloat(statusLineCount(textColumn(rowWidth).width) - 1) * status.lineHeight
    }

    private func wrapStatus(_ lines: Int) {
        guard status.maximumNumberOfLines != lines else { return }
        let wraps = lines > 1
        status.usesSingleLineMode = !wraps
        status.maximumNumberOfLines = lines
        status.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        status.cell?.wraps = wraps
        status.cell?.truncatesLastVisibleLine = true
    }

    override func layout() {
        super.layout()
        // The icon sits as far from the row's edge as a sidebar row's does; the buttons as far from the other end.
        let pad = Self.iconColumn.x
        let iconSize = Self.iconColumn.width
        icon.frame = NSRect(x: pad, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize)
        let b = actionButton.frame.size
        actionButton.frame.origin = NSPoint(x: bounds.width - pad - b.width, y: (bounds.height - b.height) / 2)
        pauseButton.frame.origin = NSPoint(x: actionButton.frame.minX - pauseButton.frame.width, y: actionButton.frame.minY)
        promiseMark.frame.origin = NSPoint(x: pauseButton.frame.minX - promiseMark.frame.width, y: actionButton.frame.minY)
        let (x, width) = textColumn(bounds.width)
        let lines = statusLineCount(width)
        wrapStatus(lines)
        let nameH = name.lineHeight, statusH = status.lineHeight * CGFloat(lines)
        var top = (bounds.height - nameH - statusH - 2) / 2
        if !bar.isHidden {
            // As on the update card: as much room over the name's capitals as under the bar.
            top = round(top - (Tokens.Space.x1 + Self.barHeight + name.capsSpan.top) / 2)
        }
        name.frame = NSRect(x: x, y: top, width: width, height: nameH)
        status.frame = NSRect(x: x, y: name.frame.maxY + 2, width: width, height: statusH)
        // Tooltip with the full name when truncated.
        toolTip = name.inkWidth > width - Label.inset * 2 ? name.stringValue : nil
        if !bar.isHidden {
            // Under the text, lined up with it, as long as the name may run.
            bar.frame = NSRect(x: x + Label.inset, y: status.frame.maxY + Tokens.Space.x1, width: max(0, width - Label.inset * 2), height: Self.barHeight)
            fill.frame = NSRect(x: 0, y: 0, width: bar.bounds.width * CGFloat(item?.fractionCompleted ?? 0), height: Self.barHeight)
        }
    }

    /// A finished file's Show in Finder waits for the pointer, so a list of downloads reads as files, not buttons.
    /// Anything that needs you (under way, paused, failed, missing) keeps its button in view.
    private func refreshAction() {
        // A handed-off link has nothing here to open or find; a handed-off file has its file (#699).
        if item?.state == .handedOff && item?.destination == nil {
            actionButton.isHidden = true
            promiseMark.isHidden = true
            return
        }
        let quiet = (item?.state == .finished || item?.state == .handedOff) && !fileMissing
        actionButton.isHidden = quiet && !isHovered && !hasKeyboardFocus && !actionButton.hasKeyboardFocus
        // Once clicked, the glyph stays and takes the bar's accent, so the click shows it was taken.
        let promised = item?.opensWhenFinished == true
        promiseMark.isHidden = !canPromise || (!promised && !isHovered && !hasKeyboardFocus)
        promiseMark.contentTintColor = promised ? Tokens.Color.accent : Tokens.Color.textTertiary
        let tip = promised
            ? String(localized: "Opens When It Finishes", comment: "Tooltip of the glyph on a download under way in the downloads panel, once its row was clicked: the file opens when it finishes.")
            : String(localized: "Open When It Finishes", comment: "Tooltip of the glyph on a download under way in the downloads panel, before a click on its row: a click opens the file when it finishes.")
        if promiseMark.toolTip != tip { promiseMark.toolTip = tip }
    }

    override func stateDidChange(animated: Bool) {
        applyRowStyle(animated: animated)
        refreshAction()
        needsLayout = true
    }
}

/// Downloads, shown above the sidebar's download button. Closes when you click anywhere else.
enum DownloadsPanel {
    private static weak var current: DownloadsPanelView?
    static var isOpen: Bool { current?.superview != nil }
    static func isOpen(in window: NSWindow?) -> Bool { isOpen && current?.window === window }
    static func closeCurrent() { current?.close() }
    /// Keeps the one open in `window` above its button as the window is laid out again.
    static func reposition(in window: NSWindow?) { if isOpen(in: window) { current?.followLayout() } }
    /// Closes it if the button it hangs from is one of `view`'s.
    static func closeCurrent(hangingFrom view: NSView) { if let current, current.hangs(from: view) { current.close() } }

    /// Opened by a download landing in the button, or by one finishing: it goes away by itself a while after that
    /// download is done, unless you're using it; a click elsewhere closes it sooner, as always.
    static func reveal(from anchor: NSView, in controller: BrowserWindowController, closingAfter item: DownloadItem,
                       arrival: FloatingPanelView.Arrival = .burst) {
        // Already open here: it shows this one too, at the top, marked as new. One leaving, or open in another
        // window, gives way to a new one here.
        if let current, current.superview != nil, !current.dismissing, current.window === controller.window {
            // Showing just one download: the newest takes its place, and the panel goes once it's done.
            if current.focused != nil {
                current.focused = item
                current.closeWhenDone(item)
            }
            current.reload()
            current.scrollToRow(of: item)
            return
        }
        controller.closeFloatingPanels()
        let panel = DownloadsPanelView(controller: controller)
        panel.focused = item
        current = panel
        panel.show(from: anchor, arrival: arrival)
        panel.closeWhenDone(item)
    }

    static func show(from anchor: NSView, in controller: BrowserWindowController, arrival: FloatingPanelView.Arrival = .pop) {
        // Open here: the click closes it. Left open in another window, it goes, and this window's opens.
        if let current, !current.dismissing {
            let here = current.window === controller.window
            current.close()
            if here { return }
        }
        controller.closeFloatingPanels()
        let panel = DownloadsPanelView(controller: controller)
        current = panel
        panel.show(from: anchor, arrival: arrival)
    }

    /// The same panel over the edge sidebar's lane, in the panel's own window, not the browser window behind it.
    static func show(from anchor: NSView, in controller: BrowserWindowController, host: NSView, lane: NSRect,
                     receding: [NSView]) {
        if let current, !current.dismissing {
            let here = current.window === host.window
            current.close()
            if here { return }
        }
        controller.closeFloatingPanels()
        let panel = DownloadsPanelView(controller: controller)
        current = panel
        panel.show(from: anchor, in: host, lane: lane, receding: receding)
    }
}

final class DownloadsPanelView: FloatingPanelView {
    override var replacesExtensionPopup: Bool { true }
    private weak var controller: BrowserWindowController?
    private var rows: [DownloadRowView] = []
    /// The rows, scrolling inside the panel once there are more than fit (#740).
    private let scroll = OverlayScrollView()
    private let list = FlippedView()
    /// While rows fade out, the list keeps the height it had, so they aren't cut off as the panel shrinks.
    private var heldListHeight: CGFloat = 0
    private var heldListCount = 0
    /// Opened by a download landing: just that one (and any others still coming), not the whole list.
    fileprivate var focused: DownloadItem?
    /// Show All Downloads was clicked: the whole list, newest first, as much of it as fits.
    private var showingAll = false
    /// The most it lists when you open it yourself, and the fewest Show All Downloads lists.
    static let recentCount = 5
    /// The most Show All Downloads lists, room allowing; the rest are in the folder.
    static let allCount = 12
    /// How long a download counts as recent: opened yourself, the panel lists these and the ones under way.
    static let recentAge: TimeInterval = 60 * 60

    /// The one that just came in, however long it took: the last to be done, not the last begun.
    static func newest(of all: [DownloadItem]) -> DownloadItem? {
        all.filter { $0.state == .finished }.reduce(nil) { best, item in best.map { $0.arrived >= item.arrived } == true ? best : item }
    }

    /// What the panel lists, newest first, and whether Show All Downloads offers more (#586). Opened on a download:
    /// that one and any still coming in. Opened yourself: the recent ones and any under way or paused, at most
    /// `recentCount`, or the newest alone when none is recent. Show All Downloads: the newest `room`.
    static func shown(_ all: [DownloadItem], focused: DownloadItem?, showingAll: Bool, room: Int = recentCount,
                      now: Date = Date()) -> (items: [DownloadItem], more: Bool) {
        let items: [DownloadItem]
        if showingAll {
            return (Array(all.prefix(max(room, recentCount))), false)
        } else if let focused {
            items = all.filter { $0 === focused || $0.state == .downloading || $0.state == .paused }
        } else {
            let recent = all.filter { [.downloading, .paused].contains($0.state) || now.timeIntervalSince($0.arrived) < recentAge }
            items = recent.isEmpty ? Array(all.prefix(1)) : Array(recent.prefix(recentCount))
        }
        return (items, all.count > items.count)
    }
    private let title: Label = {
        let label = Label("", font: Tokens.Font.voice(), color: Tokens.Color.textPrimary)
        label.attributedStringValue = Tokens.Font.voiceText(String(localized: "Downloads", comment: "Title of the downloads panel."))
        return label
    }()
    private let clearButton = PillButton(title: String(localized: "Clear", comment: "Button in the downloads panel: takes finished downloads off the list."), style: .quiet)
    /// The last row: the folder, or the whole list when the panel opened on one download.
    private let folderButton = CardRow(title: "", symbol: "folder", font: Tokens.Font.body())
    /// The last row's two wordings: the panel is wide enough for either, so it keeps its width when one becomes the other.
    private var folderTitles = (open: String(localized: "Open Downloads Folder", comment: "Last row of the downloads panel: opens the folder downloads are saved to."),
                                showAll: String(localized: "Show All Downloads", comment: "Last row of the downloads panel, opened on one download: shows the rest of the list."))
    /// The folder button shows the rest of the list here, rather than opening the folder.
    private var offersAll = false
    /// Nothing downloaded yet: an arrow and a line, so the panel says what it's for.
    private let emptyIcon = NSImageView(image: Tokens.Symbol.image("arrow.down.circle", size: Tokens.TypeSize.display))
    private let emptyNote = Label(String(localized: "Nothing downloaded yet", comment: "The downloads panel when nothing was downloaded yet."), font: Tokens.Font.body(), color: Tokens.Color.textTertiary)
    /// More: where new downloads are saved (the same choice as in Settings), in a menu rather than on the panel.
    private let more = IconButton(symbol: "ellipsis", toolTip: String(localized: "More", comment: "Tooltip of the … button in the downloads panel."))
    private var token: SignalToken?
    private var monitor: Any?
    /// Hears the app come forward again: a file can be deleted or moved while the panel is open, and macOS clears the
    /// temporary folder as it likes, so the rows ask again rather than waiting for the panel to be reopened.
    private var activationObserver: NSObjectProtocol?
    private weak var anchor: NSView?
    fileprivate func hangs(from view: NSView) -> Bool { anchor?.isDescendant(of: view) == true }
    /// In the edge panel: the view it sits in and the lane it takes there.
    private weak var host: NSView?
    private var hostLane: NSRect?
    private let rowHeight = DownloadRowView.height
    private let rowGap = Tokens.Metric.rowGap
    /// The title's strip, the rows inset `Metric.panelInset` from the panel's sides so their corners run with its corners.
    private let header = Tokens.Space.x10 + Tokens.Space.x1
    private let inset = Tokens.Metric.panelInset
    private var footer: CGFloat { Tokens.Space.x1 + Tokens.Metric.rowHeight + inset }
    private let emptyHeight = Tokens.Space.x10
    /// Where the title and the empty line start: lined up with the rows' icons.
    private var textX: CGFloat { inset + CardRow.inset - 2 - Label.inset }
    /// The narrowest it can be with every label whole (#430): the title beside More, the empty line, the last row in
    /// either wording, and a typical download's status. The rows it has don't count, so it keeps one width (#740): a
    /// long name shortens in the middle, a long status at its end.
    var fittingWidth: CGFloat {
        let header = textX + title.inkWidth + Label.inset * 2 + Tokens.Space.x2 + Tokens.Metric.iconButton + Tokens.Space.x2
        let empty = textX + emptyNote.inkWidth + Label.inset * 2 + Tokens.Space.x3
        let folder = inset * 2 + max(folderButton.fittingWidth(title: folderTitles.open), folderButton.fittingWidth(title: folderTitles.showAll))
        let status = inset * 2 + DownloadRowView.typicalWidth
        return ceil(max(header, empty, folder, status))
    }

    /// As wide as the lane, or as its labels need if that's more, up to the sidebar's widest and the window's edge.
    private func width(lane: CGFloat, room: CGFloat) -> CGFloat {
        let most = min(max(lane, Tokens.Metric.sidebarMaxWidth - Tokens.Sidebar.edge * 2), room)
        return max(lane, min(fittingWidth, most))
    }

    init(controller: BrowserWindowController) {
        self.controller = controller
        super.init(frame: .zero)
        folderButton.iconColumn = DownloadRowView.iconColumn
        scroll.drawsBackground = false
        scroll.verticalScrollElasticity = .none
        scroll.useSlimScroller()
        scroll.documentView = list
        [title, clearButton, more, scroll, folderButton, emptyIcon, emptyNote].forEach { addSubview($0) }
        // Its menu opens as the press goes down, as a pop-up button's does.
        more.clicksOnMouseDown = true
        more.onClick = { [weak self] _ in self?.showMoreMenu() }
        emptyIcon.contentTintColor = Tokens.Color.textTertiary
        emptyNote.alignment = .left
        clearButton.onClick = { [weak self] _ in DownloadManager.shared.clearFinished(isPrivate: self?.isPrivate ?? false) }
        folderButton.onClick = { [weak self] _ in
            guard let self else { return }
            if self.offersAll {
                self.focused = nil
                self.showingAll = true
                self.touched = true
                self.reload()
                return
            }
            NSWorkspace.shared.open(DownloadManager.folder)
            self.close()
        }
        token = DownloadManager.shared.changed.observe { [weak self] _ in
            self?.reload()
            self?.checkWatched()
        }
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    #if DEBUG
    /// For tests: the panel's words in another language.
    func debugRelabel(title text: String, empty: String, open: String, showAll: String) {
        title.attributedStringValue = Tokens.Font.voiceText(text)
        emptyNote.stringValue = empty
        folderTitles = (open, showAll)
        reload()
        layoutSubtreeIfNeeded()
    }

    /// For tests: More and the last row, hovered or not, with their radii and the panel's.
    func debugGeometry(hover: Bool) -> [String: Any] {
        more.isHovered = false
        folderButton.isHovered = hover
        return ["panel": bounds, "radius": radius, "more": more.frame, "moreRadius": more.radius,
                "last": folderButton.frame, "lastRadius": folderButton.layer?.cornerRadius ?? 0]
    }

    /// For tests: each label with the width it was given and the width it needs to show whole.
    var debugLabels: [(name: String, given: CGFloat, needs: CGFloat)] {
        var labels: [(Label, String)] = [(title, "title"), (folderButton.title, "folder")]
        if rows.isEmpty { labels.append((emptyNote, "empty")) }
        return labels.map { ($0.1, $0.0.frame.width, $0.0.inkWidth + Label.inset * 2) }
    }
    #endif

    private var isPrivate: Bool { controller?.tabManager.isPrivate ?? false }

    /// One short menu, like the sidebar's: a "Save Downloads To" heading over Downloads, the picked folder, Ask Each
    /// Time and Choose Folder…, the one in use checked.
    private func showMoreMenu() {
        let chosen = DownloadPlace.chosenIndex
        let places: [MenuPanel.Entry] = DownloadPlace.choices.enumerated().map { index, choice in
            .item(.init(title: DownloadPlace.title(choice), isChecked: index == chosen) { DownloadPlace.pick(index) })
        }
        let all = DownloadManager.shared.items(isPrivate: isPrivate)
        let clearable = all.contains { ![.downloading, .paused].contains($0.state) }
        MenuPanel.show([
            // Clear lives here rather than beside the title, so the title always has its room.
            .item(.init(title: String(localized: "Clear Finished Downloads", comment: "Item in the downloads panel's … menu."), isEnabled: clearable) { [weak self] in
                DownloadManager.shared.clearFinished(isPrivate: self?.isPrivate ?? false)
            }),
            .separator,
            .header(String(localized: "Save Downloads To", comment: "Heading in the downloads panel's … menu, over the folder choices.")),
        ] + places + [
            .item(.init(title: DownloadPlace.chooseTitle) { [weak window = self.window] in DownloadPlace.chooseFolder(in: window) }),
        ], from: more)
    }

    func show(from anchor: NSView, in host: NSView? = nil, lane: NSRect = .zero, receding: [NSView] = [],
              arrival: Arrival = .pop) {
        guard let controller else { return }
        self.anchor = anchor
        if let host {
            self.host = host
            hostLane = lane
            self.recedes = receding
            host.addSubview(self)
        } else {
            // A glass panel over the sidebar's lane, with the tabs under it faded back so nothing shows around it.
            if controller.root.showsWholeSidebar, !controller.root.isSidebarFloatingVisible {
                recedes = [controller.sidebar.list]
            }
            controller.root.overlay.addSubview(self)
        }
        reload()
        // A file can go while the panel is open; coming back to the app is when to look again, without a timer.
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        // Out of its button: at the panel's bottom right from the stand-in in a right sidebar's corner.
        let standIn = !(controller.root.showsWholeSidebar || controller.root.isSidebarFloatingVisible)
        growsFrom = CGPoint(x: standIn && controller.root.sidebarOnRight ? 0.9 : 0.1, y: 1)
        present(arrival: arrival)
        monitor = TouchPress.addMonitor(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            // Only its own window: keys and clicks in Settings or another window are theirs. A menu open over it
            // takes Esc and the click that closes it.
            guard let self, event.window === self.window, MenuPanel.current == nil else { return event }
            if event.type == .keyDown { return self.key(event) ? nil : event }
            let point = self.convert(event.locationInWindow, from: nil)
            if self.bounds.contains(point) { self.touched = true }
            let onAnchor = FoldedControlRow.presses(self.anchor, at: event.locationInWindow)
            if !self.bounds.contains(point) && !onAnchor { self.close() }
            return event
        }
    }

    /// Esc closes it, unless a question over it has the keys.
    func key(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, !ConfirmSheet.isUp(over: self) else { return false }
        close()
        return true
    }

    private weak var watched: DownloadItem?
    /// Clicked inside: it's being used, so it stays until you click away.
    private var touched = false
    /// The close that's counting down: the shown download's alone, never an earlier one's.
    private var closing: DispatchWorkItem?
    /// How long it stays once its download is done.
    static var staysFor: TimeInterval = 6

    fileprivate func closeWhenDone(_ item: DownloadItem) {
        closing?.cancel()
        watched = item
        checkWatched()
    }

    private func checkWatched() {
        guard let item = watched else { return }
        if !DownloadManager.shared.items.contains(where: { $0 === item }) {
            watched = nil
            // Opened only for a download that went away (a cancelled save sheet, a rule's Don't Allow): it goes too.
            if focused === item, !touched { close() }
            return
        }
        guard item.state != .downloading else { return }
        watched = nil
        // Done: it tidies itself away. Paused or failed: it stays, so you see what happened.
        if item.state == .finished || item.state == .handedOff { closeLater() }
    }

    /// Six seconds after the download is done, if nobody has reached for it; with the pointer on it, it waits.
    private func closeLater() {
        closing?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.superview != nil, !self.touched else { return }
            if self.isPointerInside { self.closeLater() } else { self.close() }
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.staysFor, execute: work)
    }

    private var isPointerInside: Bool {
        guard let window else { return false }
        return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    /// The window changed size: it stays above its button, there at once.
    fileprivate func followLayout() {
        guard superview != nil, !dismissing, host == nil, let place = placement(), place != frame else { return }
        frame = place
        needsLayout = true
    }

    func close() {
        closing?.cancel()
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        dismiss()
        // With the sidebar hidden, the Downloads button that stood in for it goes with the panel.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak controller] in controller?.hideFloatingDownloads() }
    }

    #if DEBUG
    /// For tests: the rows, newest first.
    var debugRows: [DownloadRowView] { rows }
    /// For tests: the scroll view the rows are in.
    var debugScroll: NSScrollView { scroll }
    /// For tests: how many times the rows were read again.
    private(set) var debugReloads = 0
    #endif

    fileprivate func reload() {
        #if DEBUG
        debugReloads += 1
        #endif
        let all = DownloadManager.shared.items(isPrivate: isPrivate)
        let (items, more) = Self.shown(all, focused: focused, showingAll: showingAll, room: roomForRows)
        // More to see: the button shows the rest here; otherwise it opens the folder.
        offersAll = more
        folderButton.title.stringValue = more ? folderTitles.showAll : folderTitles.open
        folderButton.symbol = more ? "list.bullet" : "folder"
        folderButton.setAccessibilityLabel(folderButton.title.stringValue)
        // Rows follow their downloads: one that stays keeps its row, a new one gets a row, a gone one's row leaves.
        let kept = rows
        rows = items.map { item in kept.first { $0.item === item } ?? makeRow() }
        let arriving = rows.filter { row in !kept.contains { $0 === row } }
        let leaving = kept.filter { row in !rows.contains { $0 === row } }
        let newest = Self.newest(of: all)
        for (row, item) in zip(rows, items) {
            row.isNewest = item === newest
            row.configure(item)
        }
        clearButton.isEnabled = all.contains { ![.downloading, .paused].contains($0.state) }
        clearButton.isHidden = true
        emptyNote.isHidden = !items.isEmpty
        emptyIcon.isHidden = true
        needsLayout = true
        guard let target = placement() else { leaving.forEach { $0.removeFromSuperview() }; return }
        // Open already: the panel grows or shrinks over its button, new rows fade in, gone ones fade out.
        let open = frame.size != .zero
        let old = frame
        let was = rows.map { ($0, $0.frame) } + leaving.map { ($0, $0.frame) }
        if open, !leaving.isEmpty, !Tokens.Motion.reduceMotion {
            heldListHeight = max(heldListHeight, scroll.frame.height)
            heldListCount += 1
            let count = heldListCount
            let fade = Tokens.Motion.presenceDuration(.inPlace, entering: false, reduceMotion: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + max(fade, Tokens.Motion.standard) * Tokens.Motion.debugSlowdown) { [weak self] in
                guard let self, self.heldListCount == count else { return }
                self.heldListHeight = 0
                self.needsLayout = true
            }
        }
        glide(to: target, arriving: open ? arriving : [], leaving: leaving)
        if open, !Tokens.Motion.reduceMotion { glideRows(was, panelWas: old, leaving: leaving, arriving: arriving) }
        for row in arriving where open { Tokens.Motion.present(row, from: .inPlace, entering: true) }
        for row in leaving { Tokens.Motion.present(row, from: .inPlace, entering: false) { row.removeFromSuperview() } }
    }

    /// The rows ride in the list, not on the panel: as `glide` does for its own views, a kept row moves from where it
    /// was and a leaving one stays put on screen while the panel changes size.
    private func glideRows(_ was: [(DownloadRowView, NSRect)], panelWas old: NSRect, leaving: [DownloadRowView], arriving: [DownloadRowView]) {
        let dx = old.minX - frame.minX, dy = old.minY - frame.minY
        for (row, place) in was where !arriving.contains(where: { $0 === row }) {
            if leaving.contains(where: { $0 === row }) {
                Tokens.Motion.glide(row, to: place.offsetBy(dx: dx, dy: dy))
            } else if row.frame.origin != place.origin {
                let to = row.frame
                Tokens.Motion.withoutAnimation { row.frame.origin = place.origin }
                Tokens.Motion.glide(row, to: to)
            }
        }
    }

    /// A download that just landed: its row, at the top, comes into view however far the list was scrolled, whether
    /// the panel opened on a download or you opened it.
    fileprivate func scrollToRow(of item: DownloadItem) {
        guard let row = rows.first(where: { $0.item === item }) else { return }
        row.scrollToVisible(row.bounds)
    }

    private func makeRow() -> DownloadRowView {
        let row = DownloadRowView()
        row.onClick = { [weak row] _ in
            guard let item = row?.item else { return }
            // A handed-off link is a record, not a file to open; a handed-off file opens like any file (#699).
            if item.state == .handedOff && (item.destination == nil || item.fileIsMissing) { return }
            // Still coming in: opens when it finishes, unless the type is refused.
            if item.state == .downloading || item.state == .paused {
                DownloadManager.shared.queueToOpen(item)
            } else {
                DownloadManager.shared.open(item)
            }
        }
        row.onAction = { [weak self, weak row] in
            guard let item = row?.item else { return }
            // The browser window, also when the panel is in the edge sidebar's own.
            let window = self?.controller?.window
            switch item.state {
            case .downloading, .paused: DownloadManager.shared.cancel(item)
            case .finished, .handedOff:
                // A handed-off link has no file: its button is hidden and does nothing (#699).
                guard item.destination != nil else { return }
                if item.fileIsMissing {
                    if !DownloadManager.shared.downloadAgain(item, in: window) { DownloadManager.shared.remove(item) }
                } else {
                    DownloadManager.shared.reveal(item)
                }
            default:
                // Fetched on the download's own data store, so a private one never uses your cookies.
                if !DownloadManager.shared.retry(item, in: window) { DownloadManager.shared.remove(item) }
            }
        }
        row.pauseButton.onClick = { [weak row] _ in
            guard let item = row?.item else { return }
            if item.state == .paused { DownloadManager.shared.resume(item) } else { DownloadManager.shared.pause(item) }
        }
        list.addSubview(row)
        return row
    }

    /// The height above the button that opened it left for rows.
    private var roomAbove: CGFloat? {
        guard let anchor, let space = host ?? controller?.root.overlay else { return nil }
        return anchor.convert(anchor.bounds, to: space).minY - Tokens.Space.x2 - Tokens.Metric.cardInset - header - footer
    }

    /// How many rows fit above the button that opened it, up to `allCount`.
    private var roomForRows: Int {
        guard let above = roomAbove else { return Self.recentCount }
        return min(Self.allCount, max(0, Int((above + rowGap) / (rowHeight + rowGap))))
    }

    /// Each row's height in a panel this wide: one whose status wraps is taller (#740).
    private func rowHeights(width: CGFloat) -> [CGFloat] { rows.map { $0.height(forWidth: width - inset * 2) } }

    /// The height of these rows with the gaps between them.
    private func rowsHeight(_ heights: ArraySlice<CGFloat>) -> CGFloat {
        heights.isEmpty ? 0 : heights.reduce(0, +) + CGFloat(heights.count - 1) * rowGap
    }

    /// The height of the rows it shows at once: as many whole rows as fit above its button, up to `allCount` and at
    /// least one; more scroll (#740).
    private func shownRowsHeight(_ heights: [CGFloat]) -> CGFloat {
        let room = roomAbove
        var count = 0
        while count < min(heights.count, Self.allCount) {
            let next = rowsHeight(heights.prefix(count + 1))
            if count > 0, next > (room ?? rowsHeight(heights.prefix(Self.recentCount))) + 0.5 { break }
            count += 1
        }
        return rowsHeight(heights.prefix(count))
    }

    /// Where the panel goes for the rows it has: above the button that opened it, its bottom edge fixed there.
    private func placement() -> NSRect? {
        guard let controller, let anchor else { return nil }
        let heightFor = { (width: CGFloat) in
            self.header + (self.rows.isEmpty ? self.emptyHeight : self.shownRowsHeight(self.rowHeights(width: width))) + self.footer
        }
        return BottomBarPanelPlace.frame(from: anchor, in: controller, host: host, hostLane: hostLane,
                                         width: { self.width(lane: $0, room: $1) }, height: heightFor)
    }

    private func layoutContent() {
        let control = Tokens.Page.controlHeight, b = Tokens.Metric.iconButton
        // More sits as far from the top as from the side, so its corner runs with the panel's.
        let edge = Tokens.Metric.panelButtonInset
        more.frame = NSRect(x: bounds.width - edge - b, y: edge, width: b, height: b)
        let cw = clearButton.fittingWidth
        clearButton.frame = NSRect(x: more.frame.minX - Tokens.Space.x1 - cw, y: more.frame.midY - control / 2, width: cw, height: control)
        // The title lines up with the rows' icons below it.
        let h = title.lineHeight
        let x = textX
        let end = clearButton.isHidden ? more.frame.minX : clearButton.frame.minX
        // Caps aligned with More's dots.
        title.frame = NSRect(x: x, y: more.frame.minY + title.centeredY(in: more.frame.height), width: max(0, end - x - Tokens.Space.x2), height: h)
        var y = header
        if rows.isEmpty {
            let icon = Tokens.Space.x8
            emptyIcon.frame = NSRect(x: (bounds.width - icon) / 2, y: y + Tokens.Space.x2, width: icon, height: icon)
            // One quiet line, no picture.
            emptyNote.frame = NSRect(x: x, y: y + emptyNote.centeredY(in: emptyHeight), width: bounds.width - x - Tokens.Space.x3, height: emptyNote.lineHeight)
            y += emptyHeight
        }
        let heights = rowHeights(width: bounds.width)
        let shown = shownRowsHeight(heights)
        scroll.frame = NSRect(x: 0, y: y, width: bounds.width, height: max(shown, heldListHeight))
        list.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(rowsHeight(heights[...]), shown, heldListHeight))
        var rowY: CGFloat = 0
        for (row, height) in zip(rows, heights) {
            row.frame = NSRect(x: inset, y: rowY, width: bounds.width - inset * 2, height: height)
            rowY += height + rowGap
        }
        y += shown
        folderButton.frame = NSRect(x: inset, y: y + Tokens.Space.x1, width: bounds.width - inset * 2, height: Tokens.Metric.rowHeight)
    }
}

/// Where a panel opened from a button in the sidebar's bottom bar goes: above its button, its bottom edge fixed there.
enum BottomBarPanelPlace {
    /// `width` takes the lane's width and the most room there is; `height` the width chosen.
    static func frame(from anchor: NSView, in controller: BrowserWindowController, host: NSView?, hostLane: NSRect?,
                      width widthFor: (_ lane: CGFloat, _ room: CGFloat) -> CGFloat, height heightFor: (CGFloat) -> CGFloat) -> NSRect {
        // In the edge panel: the mirror's lane, above the button that opened it.
        if let host, let hostLane {
            let button = anchor.convert(anchor.bounds, to: host)
            // In the lane, its margins the rows' on both sides: there is no page beside it to run out over.
            let width = widthFor(hostLane.width, hostLane.width)
            let x = hostLane.minX
            let height = heightFor(width)
            return NSRect(x: x, y: button.minY - Tokens.Space.x2 - height, width: width, height: height)
        }
        // Folded (#737): beside the column, out over the page at the sidebar's usual width, its foot on the button's.
        if controller.root.isFolded {
            let button = anchor.convert(anchor.bounds, to: controller.root.overlay)
            let column = controller.root.sidebarContainer.frame, gap = Tokens.Space.x2
            let onRight = controller.root.sidebarOnRight
            let overlay = controller.root.overlay.bounds, margin = Tokens.Metric.cardInset
            let width = widthFor(controller.root.sidebarWidth - Tokens.Metric.sidebarPadding * 2,
                                onRight ? column.minX - gap - margin : overlay.width - margin - column.maxX - gap)
            let x = onRight ? column.minX - gap - width : column.maxX + gap
            let height = heightFor(width)
            return NSRect(x: x, y: max(margin, button.maxY - height), width: width, height: height)
        }
        // Sidebar hidden: above the stand-in Downloads button in the same corner, at the sidebar's usual width.
        guard controller.root.chromeSidebarShown || controller.root.isSidebarFloatingVisible else {
            let button = anchor.convert(anchor.bounds, to: controller.root.overlay)
            let onRight = controller.root.sidebarOnRight
            let overlay = controller.root.overlay.bounds.width, margin = Tokens.Metric.cardInset
            let width = widthFor(controller.root.sidebarWidth - Tokens.Metric.sidebarPadding * 2,
                                onRight ? button.maxX - margin : overlay - margin - button.minX)
            // Its edge in line with the button's outer edge: the left one, or the right one for a sidebar on the right.
            let x = onRight ? button.maxX - width : button.minX
            let height = heightFor(width)
            return NSRect(x: x, y: button.minY - Tokens.Space.x2 - height, width: width, height: height)
        }
        let anchorFrame = anchor.convert(anchor.bounds, to: controller.root.overlay)
        let lane = sidebarLane(controller)
        // Wider than the lane: out over the page, from the sidebar's outer edge.
        let onRight = controller.root.sidebarOnRight
        let overlay = controller.root.overlay.bounds.width, margin = Tokens.Metric.cardInset
        let width = widthFor(lane.width, onRight ? lane.x + lane.width - margin : overlay - margin - lane.x)
        let x = onRight ? lane.x + lane.width - width : lane.x
        let height = heightFor(width)
        return NSRect(x: x, y: anchorFrame.minY - Tokens.Space.x2 - height, width: width, height: height)
    }

    /// Lined up with the sidebar's rows: the same left and right edges, unless its labels need more.
    private static func sidebarLane(_ controller: BrowserWindowController) -> (x: CGFloat, width: CGFloat) {
        // The address bar's edges in the sidebar, the same as the site panel's, wherever the address is.
        let sidebar = controller.sidebar.convert(controller.sidebar.bounds, to: controller.root.overlay)
        let edge = Tokens.Sidebar.edge
        return (sidebar.minX + edge, sidebar.width - edge * 2)
    }
}
