import AppKit

/// The developer tools' sheets for a page's size (#141): a size of your own for the page you're on, and a size
/// added to the list in Settings › Developer.
enum PageSizeSheet {
    private static func field(_ value: CGFloat?, placeholder: String) -> FilledField {
        let field = FilledField(placeholder: placeholder)
        if let value { field.stringValue = String(Int(value)) }
        field.field.setAccessibilityLabel(placeholder == "393" ? widthLabel : heightLabel)
        return field
    }

    private static var widthLabel: String { String(localized: "Width", comment: "Label of the width field in the sheet that asks for a page's size, in points.") }
    private static var heightLabel: String { String(localized: "Height", comment: "Label of the height field in the sheet that asks for a page's size, in points.") }
    private static var sizeLabel: String { String(localized: "Page Size", comment: "Tooltip and menu heading of a button among the developer tools above a development site's page: gives the page the size of a phone, a tablet or one of your own.") }
    private static var limitsNote: String {
        String(localized: "In points, from \(String(PageSizes.limits.lowerBound)) to \(String(PageSizes.limits.upperBound)).", comment: "Note under the width and height fields in the sheet that asks for a page's size: the least and the most a side can be.")
    }

    /// View › Developer › Custom Page Size…: asks for a width and a height, starting from `current`.
    @discardableResult
    static func custom(in host: NSView, current: CGSize?, done: @escaping (CGSize) -> Void) -> FormSheet {
        let width = field(current?.width, placeholder: "393"), height = field(current?.height, placeholder: "852")
        let sheet = FormSheet.show(in: host, title: String(localized: "Custom Page Size", comment: "Title of the sheet that asks for a size of your own for the page, with the developer tools."), symbol: "ipad.and.iphone",
                              rows: [FormSheet.Row(label: sizeLabel, view: SizeFields(width: width, height: height)), .note(limitsNote)],
                              confirmTitle: String(localized: "Set Size", comment: "Button that gives the page the size typed, in the sheet that asks for a page's size."),
                              canConfirm: { [weak width, weak height] in PageSizes.size(width: width?.stringValue ?? "", height: height?.stringValue ?? "") != nil }) { confirmed in
            guard confirmed, let size = PageSizes.size(width: width.stringValue, height: height.stringValue) else { return }
            done(size)
        }
        // Straight into the width, as when it had a row of its own.
        if let window = host.window {
            window.makeFirstResponder(width.field)
            width.field.currentEditor()?.selectAll(nil)
        }
        return sheet
    }

    /// Settings › Developer › Add Size…: a name, a width and a height, added to the list.
    @discardableResult
    static func add(in host: NSView) -> FormSheet {
        let name = FilledField(placeholder: String(localized: "Name this size", comment: "Placeholder of the name field in the sheet that adds a page size to the list in Settings › Developer."))
        let width = field(nil, placeholder: "393"), height = field(nil, placeholder: "852")
        return FormSheet.show(in: host, title: String(localized: "Add a Page Size", comment: "Title of the sheet that adds a page size to the list in Settings › Developer."), symbol: "ipad.and.iphone",
                              rows: [FormSheet.Row(label: nil, view: name), FormSheet.Row(label: sizeLabel, view: SizeFields(width: width, height: height)), .note(limitsNote)],
                              confirmTitle: String(localized: "Add", comment: "Button that adds the size, in the sheet that adds a page size."),
                              canConfirm: { [weak name, weak width, weak height] in
            !(name?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                && PageSizes.size(width: width?.stringValue ?? "", height: height?.stringValue ?? "") != nil
        }) { confirmed in
            guard confirmed, let size = PageSizes.size(width: width.stringValue, height: height.stringValue) else { return }
            PageSizes.add(PageSizes.Size(name: name.stringValue, width: Int(size.width), height: Int(size.height)))
        }
    }
}

/// A width and a height side by side, "×" between them, each field as wide as five digits.
final class SizeFields: NSView {
    private let width: FilledField
    private let height: FilledField
    private let times = Label("×", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    /// Five digits at the field's size, and its padding.
    static let fieldWidth: CGFloat = Tokens.Space.x16 + Tokens.Space.x4

    init(width: FilledField, height: FilledField) {
        self.width = width
        self.height = height
        super.init(frame: .zero)
        [width, times, height].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let w = Self.fieldWidth, h = bounds.height
        width.frame = NSRect(x: 0, y: 0, width: w, height: h)
        let tw = times.inkWidth + Label.inset * 2
        times.frame = NSRect(x: width.frame.maxX + Tokens.Space.x2 - Label.inset, y: times.centeredY(in: h), width: tw, height: times.lineHeight)
        height.frame = NSRect(x: times.frame.maxX - Label.inset + Tokens.Space.x2, y: 0, width: w, height: h)
    }
}
