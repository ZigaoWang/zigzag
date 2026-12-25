import AppKit
import UniformTypeIdentifiers

/// The bar over every file viewer (#566): the file's own icon and name at the left, its actions at the right, at the
/// same height, insets and type whatever the format.
@MainActor
final class FileHeaderView: NSView {
    static let height = Tokens.Page.controlHeight + Tokens.Space.x2 * 2
    /// From the bar's edges to the icon and to the last button.
    static let inset = Tokens.Space.x4

    /// What the button after Open does: Show in Finder for a file on your Mac, Download for one from the web.
    enum Place { case finder, download, none }

    let source: URL
    let name: String
    /// The app Open in hands the file to, when there's one other than Zigzag.
    private(set) var app: URL?
    private let icon = NSImageView()
    private let title: Label
    private let edge = ColorView(color: Tokens.Color.separator)
    private(set) var wrapBox: Checkbox?
    private(set) var viewSwitch: SlidingSwitch?
    private(set) var openButton: PillButton?
    private(set) var placeButton: PillButton?
    private var openTitle = ""
    private var openFullWidth: CGFloat = 0

    var onWrap: ((Bool) -> Void)?
    var onRaw: ((Bool) -> Void)?
    /// Open in its app; unset, a file on your Mac opens there as from Finder.
    var onOpen: ((URL) -> Void)?
    var onDownload: (() -> Void)?

    /// `views`: the Preview and Raw (or Source) switch's words, for a file with both.
    init(source: URL, name: String, place: Place, opens: Bool, wraps: Bool = false, views: (preview: String, raw: String)? = nil) {
        self.source = source
        self.name = name
        title = Label(name, font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: Self.height))
        wantsLayer = true
        title.lineBreakMode = .byTruncatingMiddle
        title.toolTip = name
        icon.imageScaling = .scaleProportionallyUpOrDown
        let type = UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
        icon.image = Self.icon(for: source, name: name)
        [icon, title, edge].forEach { addSubview($0) }

        if wraps {
            // A checkbox, so on and off never read as a third segment beside Preview and Raw.
            let wrap = Checkbox(title: FilePage.Labels.current.wrap)
            wrap.isOn = true
            wrap.onChange = { [weak self] on in self?.onWrap?(on) }
            wrapBox = wrap
            addSubview(wrap)
        }
        if let views {
            let view = SlidingSwitch([.text(views.preview), .text(views.raw)])
            view.setAccessibilityLabel(FilePage.Labels.current.group)
            view.onChange = { [weak self] index in self?.onRaw?(index == 1) }
            viewSwitch = view
            addSubview(view)
        }
        if opens {
            var app = source.isFileURL ? NSWorkspace.shared.urlForApplication(toOpen: source) : nil
            if app == nil { app = NSWorkspace.shared.urlForApplication(toOpen: type) }
            // Never Zigzag itself: the file is open here already.
            if let found = app, found.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
                || Bundle(url: found)?.bundleIdentifier == Bundle.main.bundleIdentifier { app = nil }
            self.app = app
            if let app {
                let appName = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
                openTitle = String(localized: "Open in \(appName)", comment: "Button at the top of an Office or Apple document shown in a tab. The placeholder is the app that opens it, like “Pages” or “Microsoft Word”.")
                let button = PillButton(title: openTitle, style: .plain)
                button.image = NSWorkspace.shared.icon(forFile: app.path)
                button.toolTip = openTitle
                button.onClick = { [weak self] _ in self?.open() }
                openFullWidth = button.fittingWidth
                openButton = button
                addSubview(button)
            }
        }
        switch place {
        case .finder:
            let button = PillButton(title: String(localized: "Show in Finder", comment: "Button at the top of an Office or Apple document shown in a tab, for a file on the Mac."), style: .plain)
            button.onClick = { [weak self] _ in
                guard let self else { return }
                NSWorkspace.shared.activateFileViewerSelecting([self.source])
            }
            placeButton = button
        case .download:
            let button = PillButton(title: String(localized: "Download", comment: "Button at the top of an Office or Apple document from the web shown in a tab: saves it to Downloads."), symbol: "arrow.down.circle", style: .plain)
            button.onClick = { [weak self] _ in self?.onDownload?() }
            placeButton = button
        case .none: break
        }
        placeButton.map(addSubview)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(name)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The file's own icon, as Finder shows it; one from the web, its type's.
    static func icon(for source: URL, name: String) -> NSImage {
        if source.isFileURL { return NSWorkspace.shared.icon(forFile: source.path) }
        let ext = (name as NSString).pathExtension
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: ext.isEmpty ? "txt" : ext) ?? .plainText)
    }

    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = cgColor(Tokens.Color.surface) }
    override var mouseDownCanMoveWindow: Bool { false }

    /// The switches as the page's address has them, without telling anyone.
    func show(wrap: Bool, raw: Bool) {
        // Raw's address says nothing of Wrap: the box keeps your choice for Preview.
        if !raw { wrapBox?.isOn = wrap }
        viewSwitch?.selectedIndex = raw ? 1 : 0
        // Raw has no Wrap; its place stays, so nothing beside it moves.
        wrapBox?.isHidden = raw
    }

    private func open() {
        guard let app else { return }
        if let onOpen { onOpen(app); return }
        guard source.isFileURL else { return }
        NSWorkspace.shared.open([source], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The controls from the right: Show in Finder (or Download), Open in, then the switches.
    override func layout() {
        super.layout()
        let h = bounds.height, pad = Self.inset, control = Tokens.Page.controlHeight, y = round((h - control) / 2)
        edge.frame = NSRect(x: 0, y: h - Tokens.Metric.hairline, width: bounds.width, height: Tokens.Metric.hairline)
        let side = Tokens.Space.x4
        icon.frame = NSRect(x: pad, y: round((h - side) / 2), width: side, height: side)
        let nameStart = icon.frame.maxX + Tokens.Space.x2
        let switches: [SlidingSwitch] = [viewSwitch].compactMap { $0 }
        let buttons: [PillButton] = [placeButton, openButton].compactMap { $0 }
        // Short of room, Open in keeps only its app's icon.
        func width(full: Bool) -> CGFloat {
            var total = switches.map(\.fittingWidth).reduce(0, +) + CGFloat(max(switches.count - 1, 0)) * Tokens.Space.x2
            if let placeButton { total += placeButton.fittingWidth }
            if openButton != nil { total += full ? openFullWidth : control }
            total += CGFloat(max(buttons.count - 1, 0)) * Tokens.Space.x2
            if !switches.isEmpty, !buttons.isEmpty { total += Tokens.Space.x4 }
            if let wrapBox { total += wrapBox.fittingWidth + Tokens.Space.x4 }
            return total
        }
        let roomy = bounds.width - pad - nameStart - Tokens.Space.x12 * 2 >= width(full: true)
        if let openButton {
            let wanted = roomy ? openTitle : ""
            if openButton.title != wanted { openButton.title = wanted }
        }
        var right = bounds.width - pad
        for button in buttons {
            let w = button === openButton ? (roomy ? openFullWidth : control) : button.fittingWidth
            button.frame = NSRect(x: right - w, y: y, width: w, height: control)
            right = button.frame.minX - Tokens.Space.x2
        }
        if !buttons.isEmpty { right -= Tokens.Space.x2 }
        for view in switches {
            let w = view.fittingWidth
            view.frame = NSRect(x: right - w, y: y, width: w, height: control)
            right = view.frame.minX - Tokens.Space.x2
        }
        if let wrapBox {
            // A group of its own before the switch; its words centered on the bar by their capitals, as the title's.
            right -= Tokens.Space.x2
            let w = wrapBox.fittingWidth, wh = wrapBox.height(for: w)
            wrapBox.frame = NSRect(x: right - w, y: title.centeredY(in: h) + (title.lineHeight - wh) / 2, width: w, height: wh)
            right = wrapBox.frame.minX - Tokens.Space.x2
        }
        let x = nameStart - Label.inset
        title.frame = NSRect(x: x, y: title.centeredY(in: h), width: max(0, right - Tokens.Space.x2 - x), height: title.lineHeight)
    }

    /// The bar as it shows, for the top of the page's swipe picture.
    /// What decides how the bar draws: its size, light or dark, its switches and its buttons.
    var look: String {
        "\(bounds.size) \(effectiveAppearance.name.rawValue) \(wrapBox?.isOn == true) \(viewSwitch?.selectedIndex ?? -1) \(title.stringValue) \(openButton?.title ?? "") \(placeButton?.title ?? "")"
    }

    func snapshot() -> NSImage? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    #if DEBUG
    var debugTitles: [String] { [title.stringValue] + [openButton, placeButton].compactMap { $0 }.map(\.title) }
    var debugIconFrame: NSRect { icon.frame }
    var debugTitleFrame: NSRect { title.frame }
    var debugControls: [NSView] { [viewSwitch, openButton, placeButton].compactMap { $0 } }
    #endif
}
