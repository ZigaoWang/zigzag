import AppKit

/// The strip at the top of a page an AI app is using (#631): the app's name and what it's doing, with Stop, and Take
/// Back on a tab you gave. It's part of the card, and the page starts under it.
@MainActor
final class AIUseStripView: NSView {
    /// As tall as a file viewer's bar.
    static let height = FileHeaderView.height
    static let inset = FileHeaderView.inset

    struct State: Equatable {
        /// One sentence: “Test App is reading the page”, or on a tab you gave, “You gave this tab to AI apps”.
        var line: String
        /// The app's name in the sentence, in medium weight; nil when no app is at work.
        var app: String?
        var stops: Bool
        var takesBack: Bool
        var isGiven: Bool
        /// What VoiceOver says once as it appears.
        var spoken: String
    }

    private let glyph = NSImageView()
    private let label = Label("", font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
    let stopButton = PillButton(title: String(localized: "Stop", comment: "Button on the bar over a tab an AI app is using: stops it and disconnects the app."), style: .plain)
    let takeBackButton = PillButton(title: AgentControl.takeBackTitle, style: .plain)
    private let edge = ColorView(color: Tokens.Color.separator)
    private(set) var state: State?
    /// On its way out: the card takes it away once it has gone.
    var isLeaving = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        glyph.imageScaling = .scaleNone
        glyph.contentTintColor = Tokens.Color.textSecondary
        label.lineBreakMode = .byTruncatingTail
        [glyph, label, takeBackButton, stopButton, edge].forEach { addSubview($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = cgColor(Tokens.Color.surface) }
    override var mouseDownCanMoveWindow: Bool { false }

    func show(_ state: State) {
        guard state != self.state else { return }
        self.state = state
        glyph.image = Tokens.Symbol.image(state.app == nil ? GivenTabsWords.symbol : AIUseWords.symbol, size: Tokens.TypeSize.body)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let text = NSMutableAttributedString(string: state.line, attributes: [.font: Tokens.Font.body(), .foregroundColor: Tokens.Color.textPrimary, .paragraphStyle: paragraph])
        // The name in medium, the rest of the sentence as written.
        if let app = state.app, let range = state.line.range(of: app) {
            text.addAttribute(.font, value: Tokens.Font.body(.medium), range: NSRange(range, in: state.line))
        }
        label.attributedStringValue = text
        stopButton.isHidden = !state.stops
        takeBackButton.isHidden = !state.takesBack
        setAccessibilityLabel(state.spoken)
        setAccessibilityValue(state.app == nil ? nil : state.line)
        needsLayout = true
    }

    /// The buttons from the right: Stop, then Take Back; the sentence fills the rest.
    override func layout() {
        super.layout()
        let h = bounds.height, pad = Self.inset, control = Tokens.Page.controlHeight, y = round((h - control) / 2)
        edge.frame = NSRect(x: 0, y: h - Tokens.Metric.hairline, width: bounds.width, height: Tokens.Metric.hairline)
        let side = Tokens.Space.x4
        glyph.frame = NSRect(x: pad, y: round((h - side) / 2), width: side, height: side)
        var right = bounds.width - pad
        for button in [stopButton, takeBackButton] where !button.isHidden {
            let w = button.fittingWidth
            button.frame = NSRect(x: right - w, y: y, width: w, height: control)
            right = button.frame.minX - Tokens.Space.x2
        }
        let x = glyph.frame.maxX + Tokens.Space.x2 - Label.inset
        label.frame = NSRect(x: x, y: label.centeredY(in: h), width: max(0, right - Tokens.Space.x2 - x), height: label.lineHeight)
    }

    override func accessibilityChildren() -> [Any]? {
        [takeBackButton, stopButton].filter { !$0.isHidden }
    }

    #if DEBUG
    var debugText: String { label.stringValue }
    var debugLabels: [Label] { [label] }
    var debugGlyphFrame: NSRect { glyph.frame }
    #endif
}

/// What an app is doing in a tab, in plain words, from the tool it's running.
enum AIUseDoing: Equatable {
    case opening, reading, typing(String?), clicking(String?), scrolling, waiting, picturing, pressing
    /// The file's name with one, nil with several.
    case uploading(String?)

    init?(_ command: MCPCommand) {
        switch command {
        case .navigate, .goBack, .goForward, .reload, .openTab: self = .opening
        case .read, .links, .snapshot: self = .reading
        case .type: self = .typing(nil)
        case .click(_, let target): self = .clicking(Self.named(target))
        case .scroll: self = .scrolling
        case .waitFor: self = .waiting
        case .screenshot: self = .picturing
        case .pressKey: self = .pressing
        case .upload(_, _, let paths): self = .uploading(paths.count == 1 ? paths.first.flatMap { Self.name(($0 as NSString).lastPathComponent) } : nil)
        case .listTabs, .activate, .close, .releaseTab, .requestSignIn: return nil
        }
    }

    /// Clicks, types or presses a key, which a page may answer by opening a tab.
    var acts: Bool {
        switch self {
        case .clicking, .typing, .pressing: true
        default: false
        }
    }

    /// Text an app clicks by is already the element's words; a ref or a selector is named by the page.
    static func named(_ target: MCPTarget) -> String? {
        if case .text(let text) = target { return name(text) }
        return nil
    }

    /// An element's name as the strip shows it: on one line, cut short.
    static func name(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let plain = MCPBrowser.plain(raw)
        guard !plain.isEmpty else { return nil }
        return plain.count > 32 ? String(plain.prefix(31)).trimmingCharacters(in: .whitespaces) + "…" : plain
    }

    /// The sentence on the strip, with the app's name.
    func sentence(_ app: String) -> String {
        switch self {
        case .opening: String(localized: "\(app) is opening a page", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's going to a page.")
        case .reading: String(localized: "\(app) is reading the page", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's reading what's on the page.")
        case .typing(let field?): String(localized: "\(app) is typing in “\(field)”", comment: "On the strip over a tab an AI app is using. The first placeholder is the app's name, the second the name of the field, as the page labels it.")
        case .typing(nil): String(localized: "\(app) is typing", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's typing in a field that has no name.")
        case .clicking(let element?): String(localized: "\(app) is clicking “\(element)”", comment: "On the strip over a tab an AI app is using. The first placeholder is the app's name, the second the name of the button or link, as the page shows it.")
        case .clicking(nil): String(localized: "\(app) is clicking", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's clicking something that has no name.")
        case .scrolling: String(localized: "\(app) is scrolling", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's scrolling the page.")
        case .waiting: String(localized: "\(app) is waiting for the page", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's waiting for something to show on the page.")
        case .picturing: String(localized: "\(app) is taking a picture of the page", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's taking a screenshot.")
        case .pressing: String(localized: "\(app) is pressing a key", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's pressing a key on the keyboard.")
        case .uploading(let file?): String(localized: "\(app) is uploading “\(file)”", comment: "On the strip over a tab an AI app is using. The first placeholder is the app's name, the second the name of the file from your Mac it's uploading to the page.")
        case .uploading(nil): String(localized: "\(app) is uploading files", comment: "On the strip over a tab an AI app is using. The placeholder is the app's name: it's uploading several files from your Mac to the page.")
        }
    }
}

enum AIUseWords {
    /// The AI apps' pointer moving on its own, on the strip and on the tab's sidebar row.
    static let symbol = "cursorarrow.motionlines"

    /// The strip's sentence for a moment before it goes: the app has finished for now.
    static func done(_ app: String) -> String {
        String(localized: "\(app) is done", comment: "On the strip over a tab an AI app was using, for a moment before the strip goes. The placeholder is the app's name: it has finished for now.")
    }
    static var unnamedApp: String {
        String(localized: "An AI app", comment: "On the strip over a tab an AI app is using, in place of the app's name when it gave none.")
    }
    /// VoiceOver's name for the glyph on the row of a tab an app is using.
    static var glyphLabel: String { AgentControl.line(for: nil) }
    static var rowState: String {
        String(localized: "an AI app is using it", comment: "Spoken by VoiceOver after a tab row's name: an AI app is working in the tab right now.")
    }
}
