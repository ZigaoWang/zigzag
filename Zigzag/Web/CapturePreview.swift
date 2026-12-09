import AppKit
import UniformTypeIdentifiers

/// The card a capture leaves in the page's corner, as macOS leaves its screenshot's: the picture, already copied,
/// to drag into another app, with Copy, Save and Share under it. It goes by itself after a few seconds unless the
/// pointer is on it, or at a click anywhere else or Esc.
final class CapturePreview: FloatingPanelView {
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?
    var onClose: (() -> Void)?
    /// Kept up while a sheet or the share picker it opened is up.
    var holds = false
    /// The tallest the card may be: the page it sits in, less its margins.
    var heightLimit: CGFloat = .greatestFiniteMagnitude { didSet { needsLayout = true } }

    private let image: NSImage
    private let data: Data
    private let name: String
    private let thumbnail: CaptureThumbnail
    private let note: Label?
    private let copyButton: PillButton
    private let saveButton: PillButton
    private let shareButton: PillButton
    /// In the picture's top-right corner while the pointer is on the card.
    private let closeButton = PictureCloseButton(toolTip: String(localized: "Close", comment: "Tooltip of the × on the card a capture leaves in the page's corner: puts the card away."))
    private var tracking: NSTrackingArea?
    private var monitors: [Any] = []
    private var hideWork: DispatchWorkItem?
    private var closed = false
    private let sharing = SharingWatch()

    /// How long it stays on its own.
    static let duration: TimeInterval = 6

    private var copyTitle = String(localized: "Copy", comment: "Button that copies something to the clipboard.")
    private var copiedTitle = String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies.")

    init(image: NSImage, data: Data, name: String, note text: String?) {
        self.image = image
        self.data = data
        self.name = name
        thumbnail = CaptureThumbnail(image: image)
        note = text.map { Label($0, font: Tokens.Font.small(), color: Tokens.Color.textSecondary) }
        copyButton = PillButton()
        saveButton = PillButton(title: DownloadManager.asksWhereToSave
                                ? String(localized: "Save…", comment: "Under a capture's picture: saves it, asking where.")
                                : String(localized: "Save", comment: "Under a capture's picture: saves it to the download folder."))
        shareButton = PillButton(title: String(localized: "Share", comment: "Action in the site panel: shares the page."))
        super.init(frame: .zero)
        copyButton.title = copyTitle
        if !DownloadManager.asksWhereToSave { saveButton.toolTip = String(localized: "Save to the Download Folder", comment: "Tooltip of Save under a capture's picture.") }
        thumbnail.setAccessibilityLabel(String(localized: "Captured picture", comment: "VoiceOver name of a capture's picture on the card after Capture."))
        thumbnail.setAccessibilityHelp(String(localized: "Drag into Another App", comment: "Tooltip of a capture's picture on the card after Capture."))
        for button in buttons {
            button.cornerRadius = Self.innerRadius
            // The compact card's soft fill with no ring, as the quit card's Cancel.
            button.customFill = Tokens.Color.softControlFill
            button.padding = Self.labelRoom
            addSubview(button)
        }
        addSubview(thumbnail)
        closeButton.isHidden = true
        closeButton.onClick = { [weak self] _ in self?.close() }
        if let note {
            note.usesSingleLineMode = false
            note.maximumNumberOfLines = 2
            note.lineBreakMode = .byWordWrapping
            note.cell?.wraps = true
            addSubview(note)
        }
        addSubview(closeButton)
        if TouchGestures.isAvailable {
            // A tap on it shows its ×, as the pointer over it does.
            let watch = TouchWatch()
            watch.onTap = { [weak self] _ in self?.showClose(true) }
            addGestureRecognizer(watch)
        }
        copyButton.onClick = { [weak self] _ in self?.copyAgain() }
        saveButton.onClick = { [weak self] _ in self?.onSave?() }
        shareButton.onClick = { [weak self] _ in self?.share() }
        thumbnail.onDragStart = { [weak self] event in self?.beginDrag(event) ?? false }
        thumbnail.onEnded = { [weak self] dropped in
            guard let self else { return }
            self.holds = false
            if dropped { self.close() } else { self.restartTimer() }
        }
        sharing.done = { [weak self] in
            self?.holds = false
            self?.restartTimer()
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Screenshot copied", comment: "Toast after taking a screenshot of the whole page."))
        setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: closeButton.toolTip ?? "") { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return false }
                    self.close()
                    return true
                }
            },
        ])
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var replacesExtensionPopup: Bool { true }

    private var buttons: [PillButton] { [copyButton, saveButton, shareButton] }

    /// From the card's edges to the picture and the buttons, and between them.
    private static let pad = Tokens.Metric.panelButtonInset
    /// The picture's and the buttons' corners, concentric with the card's.
    private static let innerRadius = Tokens.Radius.panel - pad
    /// The least room each side of a button's title.
    private static let labelRoom = Tokens.Space.x2
    private static let checkmark = "checkmark"

    /// Ink width of a button title.
    private static func titleWidth(_ text: String) -> CGFloat { Label(text, font: Tokens.Font.control()).inkWidth }

    /// The checkmark beside Copied and the gap to it, as `PillButton` lays them out.
    private static let checkmarkRoom = Tokens.Space.x4 + Tokens.Space.x1 + 2

    /// One button's width for these titles: the card's share, or wider for a longer one (Russian, Japanese), the card
    /// growing with it.
    static func buttonWidth(titles: [String]) -> CGFloat {
        let share = (Tokens.Metric.capturePreviewWidth - pad * 4) / 3
        let widest = titles.map(titleWidth).max() ?? 0
        return max(share, ceil(widest + labelRoom * 2))
    }

    /// Whether Copied fits its checkmark in a button `width` wide.
    static func checkmarkFits(_ copied: String, width: CGFloat) -> Bool {
        titleWidth(copied) + checkmarkRoom + labelRoom * 2 <= width
    }

    private var buttonWidth: CGFloat { Self.buttonWidth(titles: [copyTitle, copiedTitle, saveButton.title, shareButton.title]) }
    private var copiedHasCheckmark: Bool { Self.checkmarkFits(copiedTitle, width: buttonWidth) }
    private var cardWidth: CGFloat { buttonWidth * 3 + Self.pad * 4 }
    private var pictureWidth: CGFloat { cardWidth - Self.pad * 2 }
    private var noteHeight: CGFloat {
        guard let note else { return 0 }
        let size = note.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: pictureWidth + Label.inset * 2, height: 200)) ?? .zero
        return ceil(size.height) + Self.pad
    }
    /// Everything on the card but the picture.
    private var chromeHeight: CGFloat { Self.pad * 3 + noteHeight + Tokens.Metric.controlHeight }
    private var pictureSize: NSSize {
        let room = max(Tokens.Space.x12, min(Tokens.Metric.capturePreviewMaxImage, heightLimit - chromeHeight))
        return CaptureGeometry.thumbnailSize(for: image.size, width: pictureWidth, maxHeight: room)
    }

    override var fittingSize: NSSize {
        NSSize(width: cardWidth, height: pictureSize.height + chromeHeight)
    }

    private func layoutContent() {
        let picture = pictureSize
        thumbnail.frame = NSRect(x: Self.pad, y: Self.pad, width: picture.width, height: picture.height)
        thumbnail.layer?.cornerRadius = Self.innerRadius
        var y = thumbnail.frame.maxY + Self.pad
        if let note {
            note.frame = NSRect(x: Self.pad - Label.inset, y: y, width: pictureWidth + Label.inset * 2, height: noteHeight - Self.pad)
            y += noteHeight
        }
        let width = buttonWidth
        for (i, button) in buttons.enumerated() {
            button.frame = NSRect(x: Self.pad + CGFloat(i) * (width + Self.pad), y: y, width: width, height: Tokens.Metric.controlHeight)
        }
        let side = PictureCloseButton.side
        closeButton.frame = NSRect(x: thumbnail.frame.maxX - Self.pad - side, y: thumbnail.frame.minY + Self.pad, width: side, height: side)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { showClose(true) }
    override func mouseExited(with event: NSEvent) { showClose(false) }

    func showClose(_ shown: Bool) {
        closeButton.isHidden = !shown
    }

    private func copyAgain() {
        onCopy?()
        showCopied()
        Announcement.post(String(localized: "Copied to the Clipboard", comment: "Tooltip of Copied under a capture's picture."))
        restartTimer()
    }

    private var copiedWork: DispatchWorkItem?
    /// Copy says Copied, with a checkmark where it fits, for a moment after the picture goes on the clipboard.
    private func showCopied() {
        copiedWork?.cancel()
        copyButton.title = copiedTitle
        copyButton.symbol = copiedHasCheckmark ? Self.checkmark : nil
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.copyButton.title = self.copyTitle
                self.copyButton.symbol = nil
            }
        }
        copiedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedFor, execute: work)
    }

    /// How long Copy says Copied.
    static let copiedFor: TimeInterval = 1.5

    /// Out of the corner, then it waits; a click elsewhere or Esc puts it away.
    func show(in controller: BrowserWindowController) {
        growsFrom = CGPoint(x: 1, y: 1)
        layoutSubtreeIfNeeded()
        present(arrival: .pop)
        showCopied()
        let clicks = TouchPress.addMonitor(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, !self.holds, event.window === self.window else { return event }
            if !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.close() }
            return event
        }
        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !self.holds, event.window === self.window, event.keyCode == 53 else { return event }
            self.close()
            return nil
        }
        monitors = [clicks, keys].compactMap { $0 }
        restartTimer()
    }

    private func restartTimer() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.closeWhenClear() } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration, execute: work)
    }

    /// Waits while the pointer is on it or something it opened is up, as a toast with an action does.
    private func closeWhenClear() {
        guard !closed else { return }
        let pointer = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        if holds || bounds.contains(pointer) {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.closeWhenClear() } }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
            return
        }
        close()
    }

    func close() {
        guard !closed else { return }
        closed = true
        hideWork?.cancel()
        monitors.forEach { TouchPress.removeMonitor($0) }
        monitors = []
        dismiss()
        onClose?()
    }

    /// The share picker under Share, with the picture and its name; nothing is written for it.
    func share() {
        holds = true
        let provider = NSItemProvider(item: data as NSData, typeIdentifier: UTType.png.identifier)
        provider.suggestedName = name
        let picker = NSSharingServicePicker(items: [provider])
        picker.delegate = sharing
        picker.show(relativeTo: shareButton.bounds, of: shareButton, preferredEdge: .minY)
    }

    /// The picture as a file to drop in Finder or a folder (written only where it lands), or as image data for an
    /// app that takes pictures.
    private func beginDrag(_ event: NSEvent) -> Bool {
        let promise = CaptureFilePromise(data: data, name: name)
        let item = NSDraggingItem(pasteboardWriter: promise)
        if thumbnail.showsTop, let rep = thumbnail.bitmapImageRepForCachingDisplay(in: thumbnail.bounds) {
            // The top it shows, as it looks on the card.
            thumbnail.cacheDisplay(in: thumbnail.bounds, to: rep)
            let shown = NSImage(size: thumbnail.bounds.size)
            shown.addRepresentation(rep)
            item.setDraggingFrame(thumbnail.bounds, contents: shown)
        } else {
            item.setDraggingFrame(thumbnail.picture, contents: image)
        }
        holds = true
        thumbnail.beginDraggingSession(with: [item], event: event, source: thumbnail)
        return true
    }

    #if DEBUG
    /// `capture card copy|save|share|close`: as a click on that part of the card.
    func debugPress(_ part: String) {
        switch part {
        case "copy": copyAgain()
        case "save": onSave?()
        case "share": share()
        case "close": close()
        default: break
        }
    }

    /// The buttons' titles in another language, as that language's catalog has them.
    func debugRetitle(copy: String, copied: String, save: String, share: String) {
        copyTitle = copy
        copiedTitle = copied
        copyButton.title = copy
        saveButton.title = save
        shareButton.title = share
        needsLayout = true
    }

    /// Copy as it is after a copy, for a picture.
    func debugShowCopied() { showCopied() }

    #endif
}

/// Hears when the share picker is done, chosen or put away.
final class SharingWatch: NSObject, NSSharingServicePickerDelegate {
    var done: (() -> Void)?

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) { done?() }
}

/// The capture on the card, never stretched, its corners rounded and a hairline round it, picked up to drag out: all
/// of it, or a tall one's top cut cleanly.
final class CaptureThumbnail: InteractiveView, NSDraggingSource {
    private let image: NSImage
    /// When a drag ends: whether somewhere took it.
    var onEnded: ((Bool) -> Void)?

    init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.small
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    /// Showing only a tall capture's top.
    var showsTop: Bool { CaptureGeometry.thumbnailShowsTop(for: image.size, in: bounds.size) }

    override func stateDidChange(animated: Bool) {}

    /// Where the picture is drawn in the frame.
    var picture: NSRect { CaptureGeometry.thumbnailPicture(for: image.size, in: bounds.size) }

    override func draw(_ dirtyRect: NSRect) {
        guard image.size.width > 0, image.size.height > 0, bounds.width > 0 else { return }
        let rect = picture
        let radius = layer?.cornerRadius ?? Tokens.Radius.small
        // Clipped to the frame's corners however it is drawn (a drag image, a picture of the card).
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).addClip()
        // A strip thinner than the frame sits on a quiet backdrop.
        if rect.height < bounds.height - 0.5 {
            Tokens.Color.fieldFill.setFill()
            bounds.fill()
        }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high.rawValue])
        // One device pixel inside the edge, so a white capture keeps its shape on a light card.
        let line = 1 / (window?.backingScaleFactor ?? 2)
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: line / 2, dy: line / 2), xRadius: radius - line / 2, yRadius: radius - line / 2)
        edge.lineWidth = line
        Tokens.Color.separator.setStroke()
        edge.stroke()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // Let go somewhere that took it: the card's done, as macOS's goes once dragged out.
        onEnded?(operation != [])
    }
}

/// The capture as a file promised to where it's dropped, so no copy is written anywhere else, and as PNG data for
/// apps that take a picture rather than a file.
nonisolated final class CaptureFilePromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    private let data: Data
    private let name: String

    init(data: Data, name: String) {
        self.data = data
        self.name = name
        super.init()
        fileType = UTType.png.identifier
        delegate = self
    }

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + [.png]
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == .png ? data : super.pasteboardPropertyList(forType: type)
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { name }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        do {
            try data.write(to: url)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }
}

/// The × over a capture: a white × on a dark blurred disc in light and dark alike, so it reads on any picture.
final class PictureCloseButton: InteractiveView {
    static let side = Tokens.Space.x6
    private let blur: NSVisualEffectView = {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .withinWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = PictureCloseButton.side / 2
        view.layer?.masksToBounds = true
        return view
    }()
    private let shade = ColorView()
    private let glyph = CrossView()

    init(toolTip: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        pressScales = true
        shade.layer?.cornerRadius = Self.side / 2
        glyph.tint = .white
        glyph.setAccessibilityElement(false)
        [blur, shade, glyph].forEach { addSubview($0) }
        self.toolTip = toolTip
        setAccessibilityLabel(toolTip)
        setAccessibilityRole(.button)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        [blur, shade, glyph].forEach { $0.frame = bounds }
    }

    override func stateDidChange(animated: Bool) {
        shade.color = NSColor(white: 0, alpha: isPressed ? 0.62 : isHovered ? 0.55 : 0.45)
    }
}
