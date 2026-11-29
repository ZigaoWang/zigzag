import AppKit

/// The strip at the top of a page an AI app is using (#631): the app's name and what it's doing, with Stop, and Take
/// Back on a tab you gave. It's part of the card, and the page starts under it.
@MainActor
final class AIUseStripView: NSView {
    /// As tall as a file viewer's bar.
    static let height = FileHeaderView.height
    static let inset = FileHeaderView.inset

    struct State: Equatable {
        /// The app's name in bold; nil on a tab you gave while no app is at work.
        var app: String?
        var doing: String
        var stops: Bool
        var takesBack: Bool
        var isGiven: Bool
        /// What VoiceOver says once as it appears.
        var spoken: String
    }

    private let glyph = NSImageView()
    private let appLabel = Label("", font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
    private let doingLabel = Label("", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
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
        appLabel.lineBreakMode = .byTruncatingTail
        doingLabel.lineBreakMode = .byTruncatingTail
        [glyph, appLabel, doingLabel, takeBackButton, stopButton, edge].forEach { addSubview($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = cgColor(Tokens.Color.surface) }
    override var mouseDownCanMoveWindow: Bool { false }

    func show(_ state: State) {
        guard state != self.state else { return }
        self.state = state
        glyph.image = Tokens.Symbol.image(state.isGiven && state.app == nil ? GivenTabsWords.symbol : AIUseWords.symbol, size: Tokens.TypeSize.body)
        appLabel.stringValue = state.app ?? ""
        appLabel.isHidden = state.app == nil
        doingLabel.stringValue = state.doing
        // A tab you gave, no app at work: the one line is the strip's whole message.
        doingLabel.textColor = state.app == nil ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
        stopButton.isHidden = !state.stops
        takeBackButton.isHidden = !state.takesBack
        setAccessibilityLabel(state.spoken)
        setAccessibilityValue(state.app == nil ? nil : state.doing)
        needsLayout = true
    }

    /// The buttons from the right: Stop, then Take Back; the name and what it's doing fill the rest.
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
        let end = right - Tokens.Space.x2
        var x = glyph.frame.maxX + Tokens.Space.x2 - Label.inset
        if !appLabel.isHidden {
            // The name never takes more than half the room, so what it's doing always shows.
            let room = max(0, end - x)
            let w = min(appLabel.inkWidth + Label.inset * 2, ceil(room / 2))
            appLabel.frame = NSRect(x: x, y: appLabel.centeredY(in: h), width: w, height: appLabel.lineHeight)
            x = appLabel.frame.maxX - Label.inset + Tokens.Space.x2 - Label.inset
        }
        doingLabel.frame = NSRect(x: x, y: doingLabel.centeredY(in: h), width: max(0, end - x), height: doingLabel.lineHeight)
    }

    override func accessibilityChildren() -> [Any]? {
        [takeBackButton, stopButton].filter { !$0.isHidden }
    }

    #if DEBUG
    var debugTexts: [String] { [appLabel.isHidden ? nil : appLabel.stringValue, doingLabel.stringValue].compactMap { $0 } }
    var debugLabels: [Label] { [appLabel, doingLabel].filter { !$0.isHidden } }
    var debugGlyphFrame: NSRect { glyph.frame }
    #endif
}

/// What an app is doing in a tab, in plain words, from the tool it's running.
enum AIUseDoing: Equatable {
    case opening, reading, typing(String?), clicking(String?), scrolling, waiting, picturing, pressing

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
        case .listTabs, .activate, .close, .releaseTab, .requestSignIn: return nil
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

    var words: String {
        switch self {
        case .opening: String(localized: "Opening a page", comment: "On the strip over a tab an AI app is using, after the app's name: it's going to a page.")
        case .reading: String(localized: "Reading the page", comment: "On the strip over a tab an AI app is using, after the app's name: it's reading what's on the page.")
        case .typing(let field?): String(localized: "Typing in “\(field)”", comment: "On the strip over a tab an AI app is using, after the app's name. The placeholder is the name of the field, as the page labels it.")
        case .typing(nil): String(localized: "Typing", comment: "On the strip over a tab an AI app is using, after the app's name: it's typing in a field that has no name.")
        case .clicking(let element?): String(localized: "Clicking “\(element)”", comment: "On the strip over a tab an AI app is using, after the app's name. The placeholder is the name of the button or link, as the page shows it.")
        case .clicking(nil): String(localized: "Clicking", comment: "On the strip over a tab an AI app is using, after the app's name: it's clicking something that has no name.")
        case .scrolling: String(localized: "Scrolling", comment: "On the strip over a tab an AI app is using, after the app's name: it's scrolling the page.")
        case .waiting: String(localized: "Waiting for the page", comment: "On the strip over a tab an AI app is using, after the app's name: it's waiting for something to show on the page.")
        case .picturing: String(localized: "Taking a picture of the page", comment: "On the strip over a tab an AI app is using, after the app's name: it's taking a screenshot.")
        case .pressing: String(localized: "Pressing a key", comment: "On the strip over a tab an AI app is using, after the app's name: it's pressing a key on the keyboard.")
        }
    }
}

enum AIUseWords {
    /// A pointer moving on its own, on the strip and on the tab's sidebar row.
    static let symbol = "cursorarrow.motionlines"

    static var done: String {
        String(localized: "ai-use.done", defaultValue: "Done", comment: "On the strip over a tab an AI app was using, after the app's name, for a moment before the strip goes: the app has finished for now.")
    }
    static var using: String {
        String(localized: "Using this tab", comment: "On the strip over a tab an AI app is using, after the app's name, before it says what it's doing.")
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
