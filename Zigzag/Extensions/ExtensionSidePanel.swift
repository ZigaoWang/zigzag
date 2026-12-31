import AppKit
import WebKit

/// An extension's side panel (`chrome.sidePanel`), docked on the window's right beside the page, as in Chrome.
/// One per window; it stays while you move between tabs, and its header says whose it is, with a way to close it.
final class ExtensionSidePanelView: NSView, PageUndo, NSUserInterfaceValidations {
    static let width: CGFloat = 380
    private let header = NSView()
    private let icon = NSImageView()
    private let title = Label("", font: Tokens.Font.body(.semibold))
    private let close = IconButton(symbol: "xmark", size: .compact, toolTip: String(localized: "Close Side Panel", comment: "Tooltip of the close button on an extension's side panel."))
    private let separator = CALayer()
    private(set) var webView: WKWebView?
    private(set) var pendingURL: URL?
    private var backgroundToken: SignalToken?
    private var startupButton: TextButton?
    private var startupLabel: Label?
    /// The window reuses this view. Each page it shows is a new context for runtime.getContexts.
    private(set) var contextID: String?
    /// The extension the panel belongs to.
    private(set) var extensionID: String?
    /// The tab (the extension's id for it) the panel was opened for, with options for that tab; nil for every tab.
    private(set) var tabID: Int?
    var onClose: (() -> Void)?

    // WebKit needs a tab for the sending page before it delivers a frame's external message.
    private final class FrameSender: NSObject, WKWebExtensionTab {
        weak var owner: WKWebExtensionContext?
        weak var page: WKWebView?

        func webView(for context: WKWebExtensionContext) -> WKWebView? {
            context === owner ? page : nil
        }
    }

    private var sender: FrameSender?

    // WebKit can open a frame before the extension has installed its message listeners.
    func load(_ url: URL, after background: ExtensionBackgroundStart) {
        stopWaiting()
        pendingURL = url
        guard let start = background.forPanel() else { openPendingPage(); return }
        backgroundToken = start.observe { [weak self, weak page = webView, weak background] loaded in
            guard let self, let page, self.webView === page, let background else { return }
            self.backgroundToken = nil
            if loaded {
                self.openPendingPage()
            } else {
                // Open may already have shown the page without a working background.
                if self.pendingURL == nil {
                    page.isHidden = true
                    self.pendingURL = url
                }
                self.showStartupAction(
                    String(localized: "Couldn’t load this extension", comment: "Side panel when the extension background failed to start."),
                    button: String(localized: "Try Again", comment: "Retry starting the extension for its side panel.")
                ) { [weak background] panel in
                    if let background { panel.load(url, after: background) }
                }
            }
        }
        // Only this attempt can offer an early open. A failure or retry drops its token.
        Task { [weak self, weak token = backgroundToken] in
            try await Task.sleep(for: .seconds(2))
            guard let self, let token, self.backgroundToken === token else { return }
            self.showStartupAction(
                String(localized: "Loading…", comment: "An extension is still starting."),
                button: String(localized: "Open", comment: "Open an extension panel while its background is still starting.")
            ) { $0.openPendingPage() }
        }
    }

    private func showStartupAction(_ message: String, button title: String, action: @escaping (ExtensionSidePanelView) -> Void) {
        startupLabel?.removeFromSuperview()
        startupButton?.removeFromSuperview()
        let button = TextButton.form(title)
        button.onClick = { [weak self, weak button] _ in
            guard let self, let button, self.startupButton === button else { return }
            action(self)
        }
        let label = Label(message, font: Tokens.Font.control(), color: Tokens.Color.textSecondary)
        label.alignment = .center
        label.wrapWhenLong()
        startupLabel = label
        addSubview(label)
        startupButton = button
        addSubview(button)
        needsLayout = true
    }

    private func openPendingPage() {
        guard let pendingURL else { return }
        // An early Open still needs the background's retry. Success won't load this page twice.
        self.pendingURL = nil
        removeStartupAction()
        webView?.isHidden = false
        webView?.load(URLRequest(url: pendingURL))
    }

    private func stopWaiting() {
        pendingURL = nil
        backgroundToken = nil
        removeStartupAction()
    }

    private func removeStartupAction() {
        startupLabel?.removeFromSuperview()
        startupLabel = nil
        startupButton?.removeFromSuperview()
        startupButton = nil
    }

    func registerFrameSender(in context: WKWebExtensionContext) {
        guard sender == nil, let webView else { return }
        let sender = FrameSender()
        sender.owner = context
        sender.page = webView
        self.sender = sender
        context.didOpenTab(sender)
    }

    let typingUndo = WindowUndoManager()
    override var undoManager: UndoManager? { typingUndo }
    @objc func undo(_ sender: Any?) { takeUndoStep(redo: false) }
    @objc func redo(_ sender: Any?) { takeUndoStep(redo: true) }
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool { offersUndo(item) ?? true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Radius.card
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        icon.imageScaling = .scaleProportionallyUpOrDown
        header.addSubview(icon)
        header.addSubview(title)
        header.addSubview(close)
        header.wantsLayer = true
        header.layer?.addSublayer(separator)
        addSubview(header)
        close.onClick = { [weak self] _ in self?.onClose?() }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    /// Shows an extension's page in the panel, replacing whatever was there.
    func show(_ webView: WKWebView, extensionID: String, name: String, image: NSImage?, tabID: Int? = nil) {
        removePage()
        self.webView = webView
        contextID = UUID().uuidString
        self.extensionID = extensionID
        self.tabID = tabID
        title.stringValue = name
        icon.image = image ?? Tokens.Symbol.image("puzzlepiece.extension", size: 14)
        setAccessibilityLabel(String(localized: "\(name) side panel", comment: "What VoiceOver calls an extension's side panel. The placeholder is the extension's name."))
        addSubview(webView, positioned: .below, relativeTo: header)
        needsLayout = true
    }

    /// The corner radius, with the right corners squared where the window rounds them itself.
    func setShape(radius: CGFloat, squareRight: (top: Bool, bottom: Bool)) {
        Tokens.Motion.withoutAnimation {
            layer?.cornerRadius = radius
            // In this flipped view, "min Y" is the top.
            var corners: CACornerMask = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            if !squareRight.top { corners.insert(.layerMaxXMinYCorner) }
            if !squareRight.bottom { corners.insert(.layerMaxXMaxYCorner) }
            layer?.maskedCorners = corners
            layer?.borderWidth = radius == 0 ? 0 : 1
        }
    }

    func clear() {
        removePage()
        extensionID = nil
        tabID = nil
    }

    /// Its page goes: what it was asking answers "cancel".
    private func removePage() {
        guard let webView else { return }
        stopWaiting()
        if let sender {
            self.sender = nil
            sender.owner?.didCloseTab(sender, windowIsClosing: false)
        }
        PageDialogSheet.cancel(for: webView)
        webView.removeFromSuperview()
        self.webView = nil
        contextID = nil
        typingUndo.removeAllActions()
    }

    override func layout() {
        super.layout()
        let height: CGFloat = 40, pad = Tokens.Space.x3
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: height)
        icon.frame = NSRect(x: pad, y: (height - 16) / 2, width: 16, height: 16)
        let closeSide = IconButton.Size.compact.side
        close.frame = NSRect(x: bounds.width - pad - closeSide + 4, y: (height - closeSide) / 2, width: closeSide, height: closeSide)
        let titleHeight = ceil(title.intrinsicContentSize.height)
        title.frame = NSRect(x: icon.frame.maxX + Tokens.Space.x2, y: (height - titleHeight) / 2, width: close.frame.minX - icon.frame.maxX - Tokens.Space.x3, height: titleHeight)
        Tokens.Motion.withoutAnimation { separator.frame = NSRect(x: 0, y: height - 1, width: bounds.width, height: 1) }
        let content = NSRect(x: 0, y: height, width: bounds.width, height: max(0, bounds.height - height))
        webView?.frame = content
        if let startupButton, let loading = startupLabel {
            let size = startupButton.intrinsicContentSize
            let width = max(0, content.width - 2 * pad)
            loading.fitLines(width)
            let height = loading.height(forWidth: width)
            let y = round(content.midY - (size.height + Tokens.Space.x3 + height) / 2)
            loading.frame = NSRect(x: pad, y: y, width: width, height: height)
            startupButton.frame = NSRect(x: round(content.midX - size.width / 2), y: loading.frame.maxY + Tokens.Space.x3,
                                         width: size.width, height: size.height)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        layer?.backgroundColor = cgColor(Tokens.Color.cardBackground)
        layer?.borderColor = cgColor(Tokens.Color.panelEdge)
        separator.backgroundColor = cgColor(Tokens.Color.separator)
    }
}
