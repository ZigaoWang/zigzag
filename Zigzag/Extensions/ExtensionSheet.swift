import AppKit
import UniformTypeIdentifiers
import WebKit

/// The kinds of file the extension picker offers: a folder to read in place, a Firefox package (.xpi) or a Chrome
/// one (.crx). Neither file has a system type of its own on every Mac, so both are named by their extension.
nonisolated enum ExtensionFilePicker {
    static let packageExtensions = ["xpi", "crx"]

    static var types: [UTType] {
        [.folder] + packageExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    /// Whether a file is a package Install from File takes, by its extension.
    static func isPackage(_ url: URL) -> Bool {
        url.isFileURL && packageExtensions.contains(url.pathExtension.lowercased())
    }
}

/// The one place an extension asks for something: before it's added, and when an update wants more access.
/// It floats over the top of the page like the other panels. Return confirms, Escape cancels.
@available(macOS 15.4, *)
final class ExtensionSheet: FloatingPanelView {
    struct Content {
        var icon: NSImage?
        var title: String
        var subtitle: String
        var heading: String
        var report: ExtensionReport
        var confirm: String
        var cancel: String
        /// A sentence of its own under the list, for what the list can't say: a Safari extension's parts that need
        /// Safari itself.
        var note: String?
        /// Where it's going, when there's a choice (which profile an extension is added to): a label, the places,
        /// and the one chosen to begin with.
        var destination: Destination?
        /// False for a package from outside the store: the confirm button is never the default, and Return does nothing.
        var returnConfirms = true
    }

    struct Destination {
        var label: String
        var options: [DropdownButton.Option]
        var selected: Int
    }

    private let destinationLabel = Label("", font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
    private let destinationButton = DropdownButton()
    /// The place chosen, when the sheet offered a choice.
    var destinationIndex: Int { destinationButton.selectedIndex }

    private static weak var current: ExtensionSheet?
    /// Whether one is up, so an extension's own question never takes the place of one you're answering.
    static var isShowing: Bool { current != nil }

    private let header: DialogHeader
    private let headingLabel: Label
    private var rows: [(NSImageView, NSTextField)] = []
    private let limitsBox = ColorView(color: Tokens.Color.fieldFill)
    private let limitsIcon = NSImageView()
    private let limitsText = NSTextField(wrappingLabelWithString: "")
    private let noteText = NSTextField(wrappingLabelWithString: "")
    private let buttons = DialogButtons()
    private let confirmButton: PillButton
    private let cancelButton: PillButton
    private var monitor: Any?
    private var closeToken: NSObjectProtocol?
    private var onConfirm: () -> Void = {}
    private var onCancel: () -> Void = {}
    private var returnConfirms = true

    /// The shared dialog width, or the wide one when its buttons need it, never past the window; there its buttons stack.
    private var width: CGFloat { min(buttons.dialogWidth(), maxWidth) }
    private var maxWidth = CGFloat.greatestFiniteMagnitude

    private init(_ content: Content) {
        // The title wraps: an extension's name, or an update's sentence, can be longer than one line.
        header = DialogHeader(title: content.title, subtitle: content.subtitle)
        headingLabel = Label(content.heading, font: Tokens.Font.small(.medium), color: Tokens.Color.textSecondary)
        confirmButton = content.returnConfirms ? PillButton(title: content.confirm, style: .prominent) : PillButton(title: content.confirm)
        returnConfirms = content.returnConfirms
        cancelButton = PillButton(title: content.cancel, style: .plain)
        super.init(frame: .zero)
        header.wrapsSubtitle = true
        if let icon = content.icon {
            header.setImage(icon)
        } else {
            header.setSymbol("puzzlepiece.extension", tint: Tokens.Color.icon)
        }
        addSubview(header)
        if !content.report.abilities.isEmpty { addSubview(headingLabel) }
        for line in content.report.abilities {
            let symbol = NSImageView(image: Tokens.Symbol.image(line.symbol))
            symbol.contentTintColor = Tokens.Color.icon
            let text = NSTextField(wrappingLabelWithString: AddressText.keepingHostsWhole(line.text))
            text.font = Tokens.Font.body()
            text.textColor = Tokens.Color.textPrimary
            text.isSelectable = false
            addSubview(symbol)
            addSubview(text)
            rows.append((symbol, text))
        }
        if !content.report.limits.isEmpty {
            limitsBox.wantsLayer = true
            limitsBox.layer?.cornerRadius = Tokens.Radius.row
            limitsBox.layer?.cornerCurve = .continuous
            limitsIcon.image = Tokens.Symbol.image("exclamationmark.triangle", size: Tokens.Symbol.inline)
            limitsIcon.contentTintColor = Tokens.Color.textSecondary
            // One sentence: English names in lower case ("…: side panel, notifications.").
            let names = content.report.limits.map { Words.lowercasedForList($0.text) }
            let list = Words.list(names)
            limitsText.stringValue = String(localized: "Won’t work in Zigzag: \(list).",
                                            comment: "In the extension install sheet. The placeholder lists features the extension uses that Zigzag lacks, like “side panel and notifications”.")
            limitsText.font = Tokens.Font.small()
            limitsText.textColor = Tokens.Color.textSecondary
            limitsText.isSelectable = false
            addSubview(limitsBox)
            limitsBox.addSubview(limitsIcon)
            limitsBox.addSubview(limitsText)
        }
        if let note = content.note {
            noteText.stringValue = note
            noteText.font = Tokens.Font.small()
            noteText.textColor = Tokens.Color.textSecondary
            noteText.isSelectable = false
            addSubview(noteText)
        }
        if let destination = content.destination {
            destinationLabel.stringValue = destination.label
            destinationButton.options = destination.options
            destinationButton.selectedIndex = destination.selected
            addSubview(destinationLabel)
            addSubview(destinationButton)
        }
        addSubview(buttons)
        buttons.trailing = [cancelButton, confirmButton]
        buttons.stacksWhenNarrow = true
        confirmButton.onClick = { [weak self] _ in self?.confirm() }
        cancelButton.onClick = { [weak self] _ in self?.finish(confirmed: false) }
        frame.size = NSSize(width: width, height: layoutContent(dryRun: true))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Shows the sheet over the page of a window, replacing any other one.
    @discardableResult
    static func present(_ content: Content, in controller: BrowserWindowController,
                        onConfirm: @escaping () -> Void, onCancel: @escaping () -> Void = {}) -> ExtensionSheet {
        present(content, over: controller.root.overlay, card: controller.root.cardFrame, onConfirm: onConfirm, onCancel: onCancel)
    }

    /// Same, over any window's view (non-browser windows such as Settings), at the top.
    @discardableResult
    static func present(_ content: Content, over host: NSView,
                        onConfirm: @escaping () -> Void, onCancel: @escaping () -> Void = {}) -> ExtensionSheet {
        present(content, over: host, card: host.bounds, onConfirm: onConfirm, onCancel: onCancel)
    }

    private static func present(_ content: Content, over host: NSView, card: NSRect,
                                onConfirm: @escaping () -> Void, onCancel: @escaping () -> Void) -> ExtensionSheet {
        current?.finish(confirmed: false)
        // One sheet at a time: What's New is informational, so it closes.
        WhatsNewSheet.makeRoom(in: host.window)
        let sheet = ExtensionSheet(content)
        sheet.maxWidth = max(240, card.width - Tokens.Space.x4 * 2)
        sheet.frame.size = NSSize(width: sheet.width, height: sheet.layoutContent(dryRun: true))
        sheet.onConfirm = onConfirm
        sheet.onCancel = onCancel
        let top = host.isFlipped ? card.minY + Tokens.Space.x3 : card.maxY - Tokens.Space.x3 - sheet.frame.height
        sheet.frame.origin = NSPoint(x: round(card.midX - sheet.frame.width / 2), y: top)
        // Stays top-centered as the window resizes.
        if !host.isFlipped { sheet.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin] }
        host.addSubview(sheet)
        sheet.needsLayout = true
        sheet.present()
        sheet.shownAt = Date()
        current = sheet
        sheet.monitor = EventMonitors.add(matching: .keyDown) { [weak sheet] event in
            guard let sheet, let window = sheet.window, event.window === window else { return event }
            return sheet.handle(event, in: window)
        }
        // Its window closed under it is a no: whoever asked is waiting for an answer.
        if let window = host.window {
            sheet.closeToken = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak sheet] _ in
                MainActor.assumeIsolated { sheet?.finish(confirmed: false) }
            }
        }
        return sheet
    }

    /// Return adds it, where it may, and Esc cancels.
    func handle(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
        // A question over it, or its menu of places while open, has the keys.
        if ConfirmSheet.isUp(over: self) || MenuPanel.current != nil { return event }
        // Return goes to whatever you're typing in (a page's field, a word being composed), never to "Add".
        var view = window.firstResponder as? NSView
        while let current = view, !(current is WKWebView) { view = current.superview }
        let typing = window.firstResponder is NSTextView || view != nil
        switch event.keyCode {
        case 36 where !typing, 76 where !typing:   // Return, Enter
            guard returnConfirms else { return nil }
            confirm(); return nil
        case 53:   // Escape
            // The command bar over it, or a word being composed, has its own.
            if (window.windowController as? PromptHost)?.promptIsCovered == true
                || (window.firstResponder as? NSTextInputClient)?.hasMarkedText() == true { return event }
            finish(confirmed: false); return nil
        default: return event
        }
    }

    #if DEBUG
    static func debugCancel() { current?.finish(confirmed: false) }
    static func debugConfirm() { current?.finish(confirmed: true) }
    static func debugChoose(destination index: Int) { current?.destinationButton.selectedIndex = index }
    #endif

    /// When it came up. An extension's page chooses the moment it asks, so for the first half second a double-click or
    /// Return meant for the page doesn't allow anything.
    var shownAt = Date.distantPast

    private func confirm() {
        guard Toast.acceptsAction(shownAt: shownAt) else { return }
        finish(confirmed: true)
    }

    private func finish(confirmed: Bool) {
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        closeToken.map(NotificationCenter.default.removeObserver)
        closeToken = nil
        if Self.current === self { Self.current = nil }
        dismiss()
        confirmed ? onConfirm() : onCancel()
        onConfirm = {}
        onCancel = {}
    }

    override func layout() {
        super.layout()
        _ = layoutContent(dryRun: false)
    }

    /// Lays everything out top to bottom and returns the height it needs.
    private func layoutContent(dryRun: Bool) -> CGFloat {
        let pad = Tokens.Dialog.padding
        let inner = width - pad * 2
        func place(_ view: NSView, _ rect: NSRect) { if !dryRun { view.frame = rect } }
        var y = pad
        let headerHeight = header.height(for: inner)
        place(header, NSRect(x: pad, y: y, width: inner, height: headerHeight))
        y += headerHeight + Tokens.Dialog.gap
        if !rows.isEmpty {
            place(headingLabel, NSRect(x: pad, y: y, width: inner, height: headingLabel.lineHeight))
            y += headingLabel.lineHeight + Tokens.Space.x2
            for (symbol, text) in rows {
                let textWidth = inner - Tokens.Space.x6
                text.preferredMaxLayoutWidth = textWidth
                let h = ceil(text.sizeThatFits(NSSize(width: textWidth, height: 200)).height)
                // The symbol sits on the first line, however many lines the text takes.
                let firstLine = ceil(text.font?.boundingRectForFont.height ?? Tokens.Space.x4)
                place(symbol, NSRect(x: pad, y: y, width: Tokens.Space.x4, height: min(firstLine, h)))
                place(text, NSRect(x: pad + Tokens.Space.x6, y: y, width: textWidth, height: h))
                y += h + Tokens.Space.x2
            }
            y += Tokens.Space.x1
        }
        if limitsBox.superview != nil {
            let boxPad = Tokens.Space.x3
            let textWidth = inner - boxPad * 2 - Tokens.Space.x5
            limitsText.preferredMaxLayoutWidth = textWidth
            // Sized to its lines; a capped box silently clipped long lists.
            let h = ceil(limitsText.sizeThatFits(NSSize(width: textWidth, height: .greatestFiniteMagnitude)).height)
            let boxHeight = h + boxPad * 2
            place(limitsBox, NSRect(x: pad, y: y, width: inner, height: boxHeight))
            let firstLine = ceil(limitsText.font?.boundingRectForFont.height ?? Tokens.Space.x4)
            place(limitsIcon, NSRect(x: boxPad, y: boxPad, width: Tokens.Space.x4, height: min(firstLine, h)))
            place(limitsText, NSRect(x: boxPad + Tokens.Space.x5, y: boxPad, width: textWidth, height: h))
            y += boxHeight + Tokens.Space.x4
        } else {
            y += Tokens.Space.x2
        }
        if noteText.superview != nil {
            noteText.preferredMaxLayoutWidth = inner
            let h = ceil(noteText.sizeThatFits(NSSize(width: inner, height: .greatestFiniteMagnitude)).height)
            place(noteText, NSRect(x: pad, y: y, width: inner, height: h))
            y += h + Tokens.Space.x4
        }
        if destinationButton.superview != nil {
            let h = Tokens.Page.controlHeight
            let menuWidth = min(destinationButton.intrinsicContentSize.width, inner - destinationLabel.textWidth - Tokens.Space.x3)
            place(destinationLabel, NSRect(x: pad - Label.inset, y: y + destinationLabel.centeredY(in: h), width: inner - menuWidth, height: destinationLabel.lineHeight))
            place(destinationButton, NSRect(x: pad + inner - menuWidth, y: y, width: menuWidth, height: h))
            y += h + Tokens.Space.x4
        }
        let buttonsHeight = buttons.height(for: inner)
        place(buttons, NSRect(x: pad, y: y, width: inner, height: buttonsHeight))
        y += buttonsHeight + pad
        return y
    }
}

@available(macOS 15.4, *)
extension ExtensionSheet {
    /// Offers a prepared package — a picked `.xpi`, or one found in another browser — with the store's own sheet,
    /// and installs it once confirmed. Cancel discards the staged copy. The caller reloads on the way back.
    @MainActor
    static func offer(_ prepared: ExtensionStore.PreparedInstall, in profile: Profile, over host: NSView,
                      onInstalled: @escaping @MainActor (Result<String, ExtensionStore.InstallError>) -> Void,
                      onDeclined: @escaping @MainActor () -> Void = {}) {
        let content = Self.content(for: prepared, installedVersion: ExtensionStore.package(prepared.id)?.version)
        present(content, over: host, onConfirm: {
            Task { @MainActor in onInstalled(await ExtensionStore.finishInstall(prepared, in: profile)) }
        }, onCancel: {
            ExtensionStore.discard(prepared)
            onDeclined()
        })
    }

    /// A picked or dropped package file (.xpi or .crx): prepared, offered with the install sheet, then added. Every
    /// way it can fail is said in a notice over `host`.
    @MainActor
    static func installFile(_ url: URL, in profile: Profile, over host: NSView, onDone: @escaping @MainActor () -> Void = {}) {
        Task { @MainActor in
            let result = url.pathExtension.lowercased() == "crx"
                ? await ExtensionStore.prepareInstallCRX(at: url) : await ExtensionStore.prepareInstallXPI(at: url)
            switch result {
            case .failure(let error):
                noticeCouldNotAdd(error.message, over: host)
                onDone()
            case .success(let prepared):
                offer(prepared, in: profile, over: host, onInstalled: { result in
                    if case .failure(let error) = result { noticeCouldNotAdd(error.message, over: host) }
                    ExtensionCenter.noteChanged()
                    onDone()
                })
            }
        }
    }

    /// Why a picked extension file couldn't be added, in the app's own words.
    @MainActor
    static func noticeCouldNotAdd(_ message: String, over host: NSView) {
        ConfirmSheet.notice(in: host, title: String(localized: "Couldn’t add this extension", comment: "Title of the notice when a picked extension file can't be added."),
                            message: message)
    }

    /// The sheet for a prepared package. A .crx from a file says it isn't from the Chrome Web Store (or that it won't
    /// be updated from there), and what it replaces; its Add is never the default.
    static func content(for prepared: ExtensionStore.PreparedInstall, installedVersion: String?) -> Content {
        let info = prepared.extensionInfo
        var content = Content(
            icon: info.icon(for: NSSize(width: 40, height: 40)),
            title: info.displayName.map { String(localized: "Add \($0)?", comment: "Title of the sheet that asks before adding an extension. The name is the extension's.") }
                ?? String(localized: "Add this extension?", comment: "Title of the sheet that asks before adding an extension that has no name."),
            // One short line: the header gives the subtitle a single line, and two sentences ran past it.
            subtitle: String(localized: "Firefox extension, version \(prepared.version)",
                             comment: "Under the title of the sheet that asks before adding a Firefox extension (.xpi)."),
            heading: String(localized: "It will be able to", comment: "Heading over the list of what an extension can do, in the sheet that asks before adding it."),
            report: prepared.report,
            confirm: String(localized: "Add Extension", comment: "Button that adds the extension, in the sheet that asks first."),
            cancel: String(localized: "Cancel", comment: "Button that closes a sheet without doing anything."))
        guard prepared.fromFile else { return content }
        var lines: [String] = []
        // The Chrome Web Store has nothing to do with a Firefox package.
        if prepared.kind != .firefox {
            content.subtitle = String(localized: "Chrome extension from a file, version \(prepared.version)",
                                      comment: "Under the title of the sheet that asks before adding a Chrome extension from a .crx file.")
            lines.append(prepared.isStoreSigned
                ? String(localized: "Added from a file, so Zigzag won’t update it from the Chrome Web Store.",
                         comment: "In the sheet before adding a .crx file that the Chrome Web Store signed. Chrome Web Store is Google's name.")
                : String(localized: "This file isn’t from the Chrome Web Store. Add it only if you trust where it came from. Zigzag won’t update it.",
                         comment: "In the sheet before adding a .crx file the Chrome Web Store didn't sign. Chrome Web Store is Google's name."))
        }
        if let installedVersion {
            lines.append(String(localized: "It replaces the version installed now: \(installedVersion) → \(prepared.version).",
                                comment: "In the sheet before adding a .crx file of an extension already installed. The placeholders are the installed version and the file's, like “2.1 → 1.9”."))
        }
        if !lines.isEmpty { content.note = lines.reduce("") { Words.sentences($0, $1) } }
        content.returnConfirms = false
        return content
    }
}
