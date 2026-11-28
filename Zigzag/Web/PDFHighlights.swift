import AppKit

/// A highlight in a PDF, as Zigzag's viewer holds it: the lines it covers on its page (the page's shown points, y
/// going down), its color and its note. Zigzag draws it over the pages itself; the helper writes it into the file as a
/// standard highlight annotation (`SafePDF.save`), which Preview and other apps show.
nonisolated struct PDFHighlight: Equatable, Sendable {
    var id = UUID()
    var page: Int
    var lines: [CGRect]
    var color: PDFHighlightColor
    var note = ""
    /// Its place among the file's own highlights, for one that came with the file: the helper keeps that one as it
    /// was, and changes only its color and note.
    var original: Int?

    init(page: Int, lines: [CGRect], color: PDFHighlightColor, note: String = "", original: Int? = nil) {
        self.page = page
        self.lines = lines
        self.color = color
        self.note = note
        self.original = original
    }

    init(remote: RemoteHighlight) {
        self.init(page: remote.page, lines: remote.lines,
                  color: PDFHighlightColor(red: remote.red, green: remote.green, blue: remote.blue), note: remote.note,
                  original: remote.original >= 0 ? remote.original : nil)
    }

    var remote: RemoteHighlight {
        RemoteHighlight(page: page, lines: Array(lines.prefix(PDFLimits.maxHighlightRects)), red: color.red, green: color.green, blue: color.blue,
                        note: PDFLimits.clipped(note, to: PDFLimits.maxNote), original: original ?? -1)
    }

    var hasNote: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// All its lines together.
    var bounds: CGRect { lines.dropFirst().reduce(lines.first ?? .zero) { $0.union($1) } }

    /// Whether `point` (on its page, in its points) is on one of its lines, give or take `slop`.
    func contains(_ point: CGPoint, slop: CGFloat = 1) -> Bool {
        lines.contains { $0.insetBy(dx: -slop, dy: -slop).contains(point) }
    }
}

/// A highlight's color: one of Zigzag's few (`Choice`), or whatever another app gave a highlight in the file.
nonisolated struct PDFHighlightColor: Equatable, Sendable {
    let red: Double, green: Double, blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    @MainActor init(_ choice: Choice) {
        let color = choice.color.usingColorSpace(.sRGB) ?? .yellow
        self.init(red: Double(color.redComponent), green: Double(color.greenComponent), blue: Double(color.blueComponent))
    }

    /// The colors the bar offers, calm ones, yellow first as on paper.
    @MainActor enum Choice: Int, CaseIterable {
        case yellow, green, blue, pink, purple

        var color: NSColor {
            switch self {
            case .yellow: Tokens.Color.pdfHighlightYellow
            case .green: Tokens.Color.pdfHighlightGreen
            case .blue: Tokens.Color.pdfHighlightBlue
            case .pink: Tokens.Color.pdfHighlightPink
            case .purple: Tokens.Color.pdfHighlightPurple
            }
        }

        var name: String {
            switch self {
            case .yellow: String(localized: "Yellow", comment: "VoiceOver, in the space editor's color wheel: a color's family.")
            case .green: String(localized: "Green", comment: "VoiceOver, in the space editor's color wheel: a color's family.")
            case .blue: String(localized: "Blue", comment: "VoiceOver, in the space editor's color wheel: a color's family.")
            case .pink: String(localized: "Pink", comment: "VoiceOver, in the space editor's color wheel: a color's family.")
            case .purple: String(localized: "Purple", comment: "VoiceOver, in the space editor's color wheel: a color's family.")
            }
        }
    }

    /// The choice it is, if it's one of Zigzag's.
    @MainActor var choice: Choice? { Choice.allCases.first { PDFHighlightColor($0).isClose(to: self) } }

    private func isClose(to other: PDFHighlightColor) -> Bool {
        abs(red - other.red) < 0.01 && abs(green - other.green) < 0.01 && abs(blue - other.blue) < 0.01
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    /// How it's laid over the page: see-through, so the words read through it, a little less on dark pages.
    func fill(dark: Bool) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: dark ? 0.36 : 0.42) }

    /// The color you highlight with next: the last one you picked.
    @MainActor static var current: Choice {
        get { Choice(rawValue: UserDefaults.standard.integer(forKey: "pdfHighlightColor")) ?? .yellow }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "pdfHighlightColor") }
    }

    /// A round swatch of the color, for menus and the bar.
    @MainActor static func swatch(_ color: NSColor, side: CGFloat = 12) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor.black.withAlphaComponent(0.14).setStroke()
            let edge = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            edge.stroke()
            return true
        }
    }
}

/// A highlight's note, in a small Zigzag panel by its marker: type, and it's kept when the panel closes (Done, Esc,
/// or a click elsewhere). Emptied, the note goes.
final class PDFNotePanel: FloatingPanelView {
    private let field: MultilineField
    private let done = PillButton(title: String(localized: "Done", comment: "Tooltip of the find bar's close button."), style: .prominent)
    private var finish: ((String) -> Void)?
    private var monitor: Any?
    static weak var shown: PDFNotePanel?

    static let size = NSSize(width: 280, height: 168)

    /// Opens over `host` beside `anchor` (in `host`'s coordinates), with `note` to edit.
    @discardableResult
    static func show(note: String, near anchor: NSRect, in host: NSView, finish: @escaping (String) -> Void) -> PDFNotePanel {
        shown?.close()
        let panel = PDFNotePanel(note: note)
        panel.finish = finish
        let size = NSSize(width: min(size.width, host.bounds.width - Tokens.Space.x4), height: size.height)
        // Under the marker, or above it near the bottom; never off the page's view.
        var y = anchor.maxY + Tokens.Space.x1
        if y + size.height > host.bounds.height - Tokens.Space.x2 { y = anchor.minY - Tokens.Space.x1 - size.height }
        let x = min(max(Tokens.Space.x2, anchor.minX - Tokens.Space.x2), host.bounds.width - size.width - Tokens.Space.x2)
        panel.frame = NSRect(x: round(x), y: round(max(Tokens.Space.x2, y)), width: size.width, height: size.height)
        host.addSubview(panel)
        panel.present()
        panel.field.focus()
        shown = panel
        panel.monitor = TouchPress.addMonitor(matching: [.keyDown, .leftMouseDown]) { [weak panel] event in
            guard let panel, event.window === panel.window else { return event }
            if event.type == .keyDown {
                if (panel.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
                if event.keyCode == 53 { panel.close(); return nil }
                // ⌘Return, as in Notes and Messages: Return alone is a new line.
                if event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.contains(.command) { panel.close(); return nil }
                return event
            }
            if !panel.bounds.contains(panel.convert(event.locationInWindow, from: nil)) { panel.close() }
            return event
        }
        return panel
    }

    private init(note: String) {
        field = MultilineField(text: note)
        super.init(frame: .zero)
        field.setAccessibilityLabel(String(localized: "Note", comment: "VoiceOver label of the field where you type a note on a highlight in the PDF viewer."))
        [field, done].forEach { addSubview($0) }
        done.onClick = { [weak self] _ in self?.close() }
        onLayout = { [weak self] in
            guard let self else { return }
            let pad = Tokens.Space.x3, h = Tokens.Metric.controlHeight
            let bw = max(self.done.fittingWidth, Tokens.Dialog.minButtonWidth)
            self.done.frame = NSRect(x: self.bounds.width - pad - bw, y: self.bounds.height - pad - h, width: bw, height: h)
            self.field.frame = NSRect(x: pad, y: pad, width: self.bounds.width - pad * 2, height: self.done.frame.minY - pad - Tokens.Space.x2)
        }
        setAccessibilityRole(.popover)
        setAccessibilityLabel(String(localized: "Note", comment: "VoiceOver label of the field where you type a note on a highlight in the PDF viewer."))
    }

    required init?(coder: NSCoder) { fatalError() }

    var text: String { field.text }

    func close() {
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        let finish = self.finish
        self.finish = nil
        if Self.shown === self { Self.shown = nil }
        field.forgetUndo()
        finish?(field.text.trimmingCharacters(in: .whitespacesAndNewlines))
        dismiss()
    }
}
