import AppKit
import os
import UniformTypeIdentifiers

/// The picture a capture leaves in the page's corner, as macOS leaves its screenshot's: already copied, to drag into
/// another app. Under the pointer it dims and offers Copy and Save, with close and Share in its top corners. It goes
/// by itself after a few seconds unless the pointer is on it, or at a click anywhere else or Esc.
final class CapturePreview: FloatingPanelView {
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?
    var onClose: (() -> Void)?
    /// Kept up while a sheet or the share picker it opened is up; then it has its full time again.
    var holds = false {
        didSet { if oldValue, !holds { restartTimer() } }
    }
    /// The tallest it may be: the page it sits in, less its margins.
    var heightLimit: CGFloat = .greatestFiniteMagnitude { didSet { needsLayout = true } }

    private let image: NSImage
    private let data: Data
    private let name: String
    private let thumbnail: CaptureThumbnail
    private let note: Label?
    /// The note's dark band along the picture's foot, always showing.
    private let noteBand = NoteBand()
    /// What shows under the pointer: the dimmed picture, the actions and the corner buttons.
    private let controls = CaptureControls()
    private let copyButton: PillButton
    private let saveButton: PillButton
    private let closeButton = PictureButton(symbol: nil, label: String(localized: "Close", comment: "Tooltip of the × on the card a capture leaves in the page's corner: puts the card away."))
    private let shareButton = PictureButton(symbol: "square.and.arrow.up", label: String(localized: "Share", comment: "Action in the site panel: shares the page."))
    /// Copied, on a dark capsule for a moment after a copy: at the picture's foot, or its top when a note is there.
    private let copiedBadge = CopiedBadge(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."))
    private var tracking: NSTrackingArea?
    private var monitors: [Any] = []
    private var hideWork: DispatchWorkItem?
    private var closed = false
    private let sharing = SharingWatch()

    /// How long it stays on its own.
    static let duration: TimeInterval = 6

    /// Where its drag file goes: a private window's own folder; nil for the shared one.
    private let dragFolder: URL?

    init(image: NSImage, data: Data, name: String, note text: String?, dragFolder: URL? = nil) {
        self.image = image
        self.data = data
        self.name = name
        self.dragFolder = dragFolder
        thumbnail = CaptureThumbnail(image: image)
        note = text.map { Label($0, font: Tokens.Font.small(.medium), color: .white) }
        copyButton = PillButton(title: String(localized: "Copy", comment: "Button that copies something to the clipboard."))
        saveButton = PillButton(title: DownloadManager.asksWhereToSave
                                ? String(localized: "Save…", comment: "Under a capture's picture: saves it, asking where.")
                                : String(localized: "Save", comment: "Under a capture's picture: saves it to the download folder."))
        super.init(frame: .zero)
        radius = Self.cornerRadius
        if !DownloadManager.asksWhereToSave { saveButton.toolTip = String(localized: "Save to the Download Folder", comment: "Tooltip of Save under a capture's picture.") }
        thumbnail.setAccessibilityLabel(String(localized: "Captured picture", comment: "VoiceOver name of a capture's picture on the card after Capture."))
        thumbnail.setAccessibilityHelp(String(localized: "Drag into Another App", comment: "Tooltip of a capture's picture on the card after Capture."))
        thumbnail.layer?.cornerRadius = Self.cornerRadius
        addSubview(thumbnail)
        for button in [copyButton, saveButton] {
            button.font = .systemFont(ofSize: Tokens.TypeSize.heading, weight: .semibold)
            button.customFill = Self.actionFill
            button.customInk = Self.actionInk
            // Above the shadows the controls draw under them.
            button.layer?.zPosition = 1
            controls.addSubview(button)
        }
        [closeButton, shareButton].forEach { controls.addSubview($0) }
        if let note {
            note.usesSingleLineMode = false
            note.maximumNumberOfLines = 3
            note.alignment = .center
            note.lineBreakMode = .byWordWrapping
            note.cell?.wraps = true
            noteBand.addSubview(note)
        }
        addSubview(controls)
        // Over the controls, whose dim would make the note harder to read.
        if note != nil { addSubview(noteBand) }
        addSubview(copiedBadge)
        controls.alphaValue = 0
        controls.isActive = false
        copiedBadge.alphaValue = 0
        if TouchGestures.isAvailable {
            // A tap on it shows its controls, as the pointer over it does.
            let watch = TouchWatch()
            watch.onTap = { [weak self] _ in self?.showControls(true) }
            addGestureRecognizer(watch)
        }
        closeButton.onClick = { [weak self] _ in self?.close() }
        shareButton.onClick = { [weak self] _ in self?.share() }
        copyButton.onClick = { [weak self] _ in self?.copyAgain() }
        saveButton.onClick = { [weak self] _ in self?.onSave?() }
        thumbnail.onDragStart = { [weak self] event in self?.beginDrag(event) ?? false }
        thumbnail.onEnded = { [weak self] _ in
            guard let self else { return }
            // Dropped or not, it stays: only ×, Esc, a click elsewhere or the time puts it away.
            self.holds = false
            self.thumbnail.alphaValue = 1
        }
        sharing.done = { [weak self] in self?.holds = false }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Screenshot copied", comment: "Toast after taking a screenshot of the whole page."))
        setAccessibilityCustomActions([
            action(copyButton.title) { $0.copyAgain() },
            action(saveButton.title) { $0.onSave?() },
            action(shareButton.accessibilityLabel() ?? "") { $0.share() },
            action(closeButton.accessibilityLabel() ?? "") { $0.close() },
        ])
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func action(_ name: String, _ run: @escaping (CapturePreview) -> Void) -> NSAccessibilityCustomAction {
        NSAccessibilityCustomAction(name: name) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return false }
                run(self)
                return true
            }
        }
    }

    override var replacesExtensionPopup: Bool { true }

    /// A floating panel's corners; its edge and shadow are a panel's too.
    static let cornerRadius = Tokens.Radius.panel
    /// From the picture's edges to its corner buttons, and between the actions.
    private static let inset = Tokens.Space.x2
    /// The actions' white on the dimmed picture.
    private static let actionFill = NSColor(white: 1, alpha: 0.92)
    private static let actionInk = NSColor(white: 0.1, alpha: 1)
    /// The least room each side of an action's title.
    private static let titleRoom = Tokens.Space.x4

    private var pictureWidth: CGFloat { Tokens.Metric.capturePreviewWidth }
    private var pictureSize: NSSize {
        let room = max(Tokens.Metric.capturePreviewMinImage, min(Tokens.Metric.capturePreviewMaxImage, heightLimit))
        return CaptureGeometry.thumbnailSize(for: image.size, width: pictureWidth, maxHeight: room,
                                             minSide: Tokens.Metric.capturePreviewMinImage)
    }

    override var fittingSize: NSSize { pictureSize }

    /// One action's width for these titles: wide enough for the longest with room each side, at least a third of the
    /// picture, never wider than it allows.
    static func actionWidth(titles: [String]) -> CGFloat {
        let font = NSFont.systemFont(ofSize: Tokens.TypeSize.heading, weight: .medium)
        let widest = titles.map { Label($0, font: font).inkWidth }.max() ?? 0
        let most = Tokens.Metric.capturePreviewWidth - (inset * 2 + Tokens.Metric.capturePictureButton) * 2
        return min(most, max(Tokens.Space.x16 + Tokens.Space.x8, ceil(widest + titleRoom * 2)))
    }

    private var inset: CGFloat { Self.inset }

    private func layoutContent() {
        thumbnail.frame = bounds
        controls.frame = bounds
        let width = Self.actionWidth(titles: [copyButton.title, saveButton.title])
        let h = Tokens.Metric.captureActionHeight, side = Tokens.Metric.capturePictureButton
        let noteHeight = note.map { ceil($0.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: bounds.width - inset * 4, height: 200)).height ?? 0) } ?? 0
        let band = note == nil ? 0 : noteHeight + inset * 2
        noteBand.frame = NSRect(x: 0, y: bounds.height - band, width: bounds.width, height: band)
        note?.frame = NSRect(x: inset * 2, y: inset, width: bounds.width - inset * 4, height: noteHeight)
        closeButton.frame = NSRect(x: inset, y: inset, width: side, height: side)
        shareButton.frame = NSRect(x: bounds.width - inset - side, y: inset, width: side, height: side)
        // The actions' room: from the corner buttons down to the note, or as far from the picture's foot.
        let top = closeButton.frame.maxY, bottom = note == nil ? bounds.height - top : noteBand.frame.minY
        let block = h * 2 + inset
        if bottom - top < block + inset * 2 {
            // Too short to stack them.
            let rowWidth = min(width, (bounds.width - inset * 3) / 2)
            let x = (bounds.width - rowWidth * 2 - inset) / 2
            let y = round((top + bottom - h) / 2)
            copyButton.frame = NSRect(x: x, y: y, width: rowWidth, height: h)
            saveButton.frame = NSRect(x: x + rowWidth + inset, y: y, width: rowWidth, height: h)
        } else {
            let x = round((bounds.width - width) / 2), y = round((top + bottom - block) / 2)
            copyButton.frame = NSRect(x: x, y: y, width: width, height: h)
            saveButton.frame = NSRect(x: x, y: y + h + inset, width: width, height: h)
        }
        controls.raise([copyButton.frame, saveButton.frame])
        let badge = copiedBadge.fittingSize
        // With a note at the foot, Copied goes between the corner buttons, clear of the actions at any height.
        copiedBadge.frame = NSRect(x: round((bounds.width - badge.width) / 2), y: note == nil ? bounds.height - inset - badge.height : inset,
                                   width: badge.width, height: badge.height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { showControls(true) }
    override func mouseExited(with event: NSEvent) { showControls(false) }

    /// The dimmed picture with its actions, in the quick hover fade.
    func showControls(_ shown: Bool, animated: Bool = true) {
        controls.isActive = shown
        fade(controls, to: shown ? 1 : 0, animated: animated)
    }

    private func fade(_ view: NSView, to alpha: CGFloat, animated: Bool) {
        guard animated, window != nil else {
            view.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = (alpha > 0 ? Tokens.Motion.enter : Tokens.Motion.exit) * Tokens.Motion.debugSlowdown
            context.timingFunction = Tokens.Motion.easeOut
            view.animator().alphaValue = alpha
        }
    }

    private func copyAgain() {
        onCopy?()
        showCopied()
        Announcement.post(String(localized: "Copied to the Clipboard", comment: "Tooltip of Copied under a capture's picture."))
        restartTimer()
    }

    private var copiedWork: DispatchWorkItem?
    /// Copied for a moment after it goes on the clipboard.
    private func showCopied(animated: Bool = true) {
        copiedWork?.cancel()
        fade(copiedBadge, to: 1, animated: animated)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fade(self.copiedBadge, to: 0, animated: true)
            }
        }
        copiedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedFor, execute: work)
    }

    /// How long Copied shows.
    static let copiedFor: TimeInterval = 1.5

    /// Out of its corner, as the app's other floating cards come, then it waits; a click elsewhere or Esc puts it away.
    func show(in controller: BrowserWindowController) {
        appear()
        showCopied()
        let clicks = TouchPress.addMonitor(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, !self.holds, event.window === self.window else { return event }
            if !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.close() }
            return event
        }
        let keys = EventMonitors.add(matching: .keyDown) { [weak self] event in
            guard let self, !self.holds, event.window === self.window, event.keyCode == 53, !self.escIsForWhatsInFront else { return event }
            self.close()
            return nil
        }
        monitors = [clicks, keys].compactMap { $0 }
        restartTimer()
    }

    /// The command bar or a menu is open over the card, or a word is being composed: Esc is theirs.
    var escIsForWhatsInFront: Bool {
        (window?.windowController as? PromptHost)?.promptIsCovered == true || MenuPanel.isOpen(in: window)
            || (window?.firstResponder as? NSTextInputClient)?.hasMarkedText() == true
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

    /// The shared panel motion, grown out of its bottom-right corner, the page's corner it sits in.
    private func appear() {
        growsFrom = CGPoint(x: 1, y: 1)
        layoutSubtreeIfNeeded()
        present(arrival: .pop)
    }

    func close(animated: Bool = true) {
        guard !closed else { return }
        closed = true
        hideWork?.cancel()
        monitors.forEach { TouchPress.removeMonitor($0) }
        monitors = []
        dismiss(instantly: !animated)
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
    /// app that takes pictures. The picture left behind dims while it's carried.
    /// The file it's dragged out as, written at its first drag.
    private var dragFile: URL?

    /// The file to drag, written once and kept for later drags while it's still there.
    private func fileToDrag() -> URL? {
        if let dragFile, FileManager.default.fileExists(atPath: dragFile.path) { return dragFile }
        let folder = dragFolder ?? CaptureDragFiles.folder
        dragFile = try? CaptureDragFiles.write(data, name: name, in: folder)
        if dragFolder == nil { DispatchQueue.global(qos: .utility).async { CaptureDragFiles.cleanUp() } }
        return dragFile
    }

    /// What a drag carries: the file and the picture; the picture alone if the file couldn't be written.
    private func dragItem() -> NSPasteboardWriting {
        guard let file = fileToDrag() else {
            let item = NSPasteboardItem()
            item.setData(data, forType: .png)
            return item
        }
        return CaptureDragFiles.pasteboardItem(file: file, data: data)
    }

    private func beginDrag(_ event: NSEvent) -> Bool {
        let item = NSDraggingItem(pasteboardWriter: dragItem())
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
        showControls(false, animated: false)
        thumbnail.alphaValue = Tokens.Opacity.receded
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

    /// As it appears when shown.
    func debugAppear() { appear() }

    /// As a drag of the picture ending, dropped somewhere or not.
    func debugDragEnded(dropped: Bool) { thumbnail.onEnded?(dropped) }

    /// As when its time is up.
    func debugTimeUp() { closeWhenClear() }

    var debugClosed: Bool { closed }
    var debugPictureAlpha: CGFloat { thumbnail.alphaValue }

    /// What a drag of it carries.
    func debugDragItem() -> NSPasteboardWriting { dragItem() }

    /// The actions' titles in another language, as that language's catalog has them.
    func debugRetitle(copy: String, copied: String, save: String) {
        copyButton.title = copy
        saveButton.title = save
        copiedBadge.title = copied
        needsLayout = true
    }

    /// Copied, as just after a copy, for a picture.
    func debugShowCopied() { showCopied(animated: false) }

    /// The controls as under the pointer, at once, for a picture.
    func debugHover() { showControls(true, animated: false) }


    var debugActions: [PillButton] { [copyButton, saveButton] }
    var debugCorners: [PictureButton] { [closeButton, shareButton] }
    var debugBadge: NSView { copiedBadge }
    /// The checkmark's and the word's frames in the Copied capsule.
    var debugBadgeParts: (check: NSRect, word: NSRect) { copiedBadge.parts }
    #endif
}

/// What shows over the capture under the pointer: the picture dimmed and blurred, with the actions on it. Only its
/// buttons take the pointer; a press anywhere else goes to the picture, to drag it out.
final class CaptureControls: NSView {
    var isActive = false
    private let blur: NSVisualEffectView = {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .withinWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.alphaValue = 0.6
        return view
    }()
    private let dim = ColorView(color: NSColor(white: 0, alpha: 0.4))
    /// Shadows under the light actions, so they sit above the dimmed picture.
    private var raised: [CALayer] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(blur)
        addSubview(dim)
    }

    /// A soft shadow under each of these capsules (own coordinates).
    func raise(_ frames: [NSRect]) {
        guard let layer else { return }
        while raised.count < frames.count {
            let shadow = CALayer()
            shadow.zPosition = 0.5
            layer.addSublayer(shadow)
            raised.append(shadow)
        }
        Tokens.Motion.withoutAnimation {
            for (shadow, frame) in zip(raised, frames) {
                shadow.frame = frame
                let r = frame.height / 2
                shadow.shadowPath = CGPath(roundedRect: shadow.bounds, cornerWidth: r, cornerHeight: r, transform: nil)
                shadow.shadowColor = NSColor.black.cgColor
                shadow.shadowOpacity = 0.3
                shadow.shadowRadius = Tokens.Shadow.raisedRadius
                shadow.shadowOffset = CGSize(width: 0, height: isFlipped ? Tokens.Shadow.raisedDrop : -Tokens.Shadow.raisedDrop)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        blur.frame = bounds
        dim.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isActive, let hit = super.hitTest(point) else { return nil }
        return hit === self || hit === dim || hit.isDescendant(of: blur) ? nil : hit
    }
}

/// The dark blurred band a note's words go on; it leaves presses to the picture, to drag it out.
final class NoteBand: NSView {
    private let blur = PictureButton.darkBlur()
    private let shade = ColorView(color: PictureButton.shade)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(blur)
        addSubview(shade)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        blur.frame = bounds
        shade.frame = bounds
    }
}

/// Copied with a checkmark, white on a dark blurred capsule.
final class CopiedBadge: NSView {
    private let blur = PictureButton.darkBlur()
    private let shade = ColorView(color: PictureButton.shade)
    private let check = NSImageView()
    private let label: Label

    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue; needsLayout = true }
    }

    init(_ text: String) {
        label = Label(text, font: Tokens.Font.small(.semibold), color: .white)
        super.init(frame: .zero)
        wantsLayer = true
        // As heavy as the word beside it.
        check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: Tokens.TypeSize.small, weight: .bold))
        check.contentTintColor = .white
        check.imageScaling = .scaleNone
        [blur, shade, check, label].forEach { addSubview($0) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    private static let mark = Tokens.Space.x3
    /// From each end to the checkmark's ink and the word's.
    private static let side = Tokens.Space.x2 + 2

    override var fittingSize: NSSize {
        NSSize(width: ceil(Self.side * 2 + Self.mark + Tokens.Space.x1 + label.inkWidth), height: Tokens.Space.x6)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var parts: (check: NSRect, word: NSRect) { (check.frame, label.frame) }

    override func layout() {
        super.layout()
        let r = bounds.height / 2
        for view in [blur, shade] as [NSView] {
            view.frame = bounds
            view.layer?.cornerRadius = r
        }
        let x = Self.side
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let offset = check.image.map { Tokens.Symbol.inkWeightOffset(of: $0, key: "capture-checkmark-bold", scale: scale).height } ?? 0
        let y = ((r - Self.mark / 2 + offset) * scale).rounded() / scale
        check.frame = NSRect(x: x, y: y, width: Self.mark, height: Self.mark)
        label.frame = NSRect(x: check.frame.maxX + Tokens.Space.x1 - Label.inset, y: label.centeredY(in: bounds.height),
                             width: label.inkWidth + Label.inset * 2, height: label.lineHeight)
    }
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
    /// When a drag out ends: whether somewhere took it.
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
        // A strip shorter than the frame sits on a quiet backdrop.
        if rect.height < bounds.height - 0.5 {
            Tokens.Color.panelBackground.setFill()
            bounds.fill()
            Tokens.Color.fieldFill.setFill()
            bounds.fill()
        }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnded?(operation != [])
    }
}

/// The files a capture is dragged out as: written once, under its own name, to a folder of Zigzag's that keeps them a
/// day (a chat app may read one after the drop), so any app can take a plain file: Finder copies it, a terminal pastes
/// its path, a chat app or an upload field attaches it. A private window's go in a folder of their own, emptied when
/// the window closes.
nonisolated enum CaptureDragFiles {
    /// How long a dragged file is kept.
    static let keep: TimeInterval = 24 * 60 * 60

    static var folder: URL { Paths.privateDirectory("Captures", in: caches) }

    /// Private windows' folders, each under its window's own name.
    static var privateFolders: URL { Paths.privateDirectory("Private Captures", in: caches) }

    static func privateFolder(_ id: UUID) -> URL { Paths.privateDirectory(id.uuidString, in: privateFolders) }

    private static var caches: URL { Paths.privateDirectory("Caches") }

    #if DEBUG
    /// How many files have been written, for tests.
    static let writes = OSAllocatedUnfairLock(initialState: 0)
    #endif

    /// `data` as `name` in a folder of its own inside `folder`, so captures with the same name never meet.
    static func write(_ data: Data, name: String, in folder: URL) throws -> URL {
        let own = Paths.privateDirectory(UUID().uuidString, in: folder)
        let file = own.appendingPathComponent(name)
        try data.write(to: file, options: .atomic)
        Paths.makePrivate(file)
        #if DEBUG
        writes.withLock { $0 += 1 }
        #endif
        return file
    }

    /// Takes out what's in `folder` older than `keep`; newer files stay for the app they were dropped in.
    static func cleanUp(_ folder: URL = folder, now: Date = Date()) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for entry in entries {
            let changed = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(changed) > keep { try? fm.removeItem(at: entry) }
        }
    }

    /// At launch: the old ones out, and every private window's, since none is open.
    static func cleanUpAtLaunch() {
        cleanUp()
        try? FileManager.default.removeItem(at: privateFolders)
    }

    /// One dragged item: the file's URL, and the picture as PNG for apps that take only images.
    static func pasteboardItem(file: URL, data: Data) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(file.absoluteString, forType: .fileURL)
        // Older apps read the path list.
        item.setPropertyList([file.path], forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
        item.setData(data, forType: .png)
        return item
    }
}

/// A round button over a capture: a white × or symbol on a dark blurred disc in light and dark alike, so it reads on
/// any picture. `symbol` nil draws the ×.
final class PictureButton: InteractiveView {
    static let shade = NSColor(white: 0, alpha: 0.45)
    /// The blur that goes under `shade`, for everything dark on the picture.
    static func darkBlur() -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .withinWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        return view
    }
    private let blur = PictureButton.darkBlur()
    private let fill = ColorView()
    private let cross = CrossView()
    private let icon = NSImageView()
    /// How far the symbol's ink sits from its image's middle.
    private var iconInk: CGSize = .zero
    /// A symbol about the ×'s size, a weight up from the mini player's glyphs so its strokes look as thick as the ×'s.
    private static let glyph: CGFloat = 10
    private static let weight = MiniPlayerView.heavier(MiniPlayerView.weight)

    init(symbol: String?, label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: Tokens.Metric.capturePictureButton, height: Tokens.Metric.capturePictureButton))
        pressScales = true
        cross.tint = .white
        cross.isHidden = symbol != nil
        if let symbol {
            let image = MiniPlayerView.overlayGlyph(symbol, size: Self.glyph, weight: Self.weight)
            icon.image = image
            iconInk = Tokens.Symbol.inkOffset(of: image, key: "overlay \(symbol) \(Self.glyph) \(Self.weight.rawValue)")
        }
        icon.contentTintColor = .white
        icon.imageScaling = .scaleNone
        icon.isHidden = symbol == nil
        [blur, fill, cross, icon].forEach {
            $0.setAccessibilityElement(false)
            addSubview($0)
        }
        setAccessibilityLabel(label)
        setAccessibilityRole(.button)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        for view in [blur, fill] as [NSView] {
            view.frame = bounds
            view.layer?.cornerRadius = bounds.width / 2
        }
        cross.frame = bounds
        guard let size = icon.image?.size else { return }
        let scale = window?.backingScaleFactor ?? 2
        let x = bounds.midX - size.width / 2 - iconInk.width, y = bounds.midY - size.height / 2 + iconInk.height
        icon.frame = NSRect(x: round(x * scale) / scale, y: round(y * scale) / scale, width: size.width, height: size.height)
    }

    override func stateDidChange(animated: Bool) {
        fill.color = NSColor(white: 0, alpha: isPressed ? 0.62 : isHovered ? 0.3 : 0.45)
    }
}
