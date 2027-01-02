import AppKit

/// A link, an address or words dropped on an address field (#182): the sidebar's, the bar above the page's, a split
/// pane's strip's and Zigzag Mini's. A link or an address loads in that field's page; any other text is searched for
/// with the default search engine, as typed into the command bar would be. While something that can drop is over the
/// field, an accent ring around it says it'll land there, the same ring the sidebar and the page show for a drop.
@MainActor
final class AddressDrop: NSObject, NSDraggingSource {
    var pageURL: URL?

    var link: NSPasteboardItem? {
        guard (view as? AddressView)?.buttonsOnly != true, let url = pageURL,
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .URL)
        item.setString(url.absoluteString, forType: .string)
        item.setString(host, forType: NSPasteboard.PasteboardType("public.url-name"))
        return item
    }

    func startDrag(_ event: NSEvent) -> Bool {
        guard let view, let link, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(bitmap)
        let item = NSDraggingItem(pasteboardWriter: link)
        item.setDraggingFrame(view.bounds, contents: image)
        view.beginDraggingSession(with: [item], event: event, source: self)
        return true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    private func accepts(_ info: NSDraggingInfo) -> Bool {
        guard let source = info.draggingSource as? AddressDrop else { return true }
        return source !== self && source.pageURL != pageURL
    }

    /// A drop's destination: the first URL (web or file), else the text as an address, else a search. Nil for nothing
    /// usable (empty, `javascript:`). Scheme-less addresses get the http fallback, as when typed.
    static func destination(urls: [URL], text: String?, engine: SearchEngine) -> CommandRanker.Destination? {
        if let url = urls.first(where: { ["http", "https", "file"].contains($0.scheme?.lowercased() ?? "") }) { return .init(url: url) }
        guard urls.isEmpty, let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        // Text broken over lines is one search, words apart.
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let words = lines.joined(separator: " ")
        if lines.count == 1, let destination = CommandRanker.destination(from: words) {
            return ["http", "https", "file"].contains(destination.url.scheme?.lowercased() ?? "") ? destination : nil
        }
        return .init(url: engine.searchURL(words))
    }

    /// Where a drag would go: what its pasteboard carries.
    static func destination(of info: NSDraggingInfo) -> CommandRanker.Destination? {
        let board = info.draggingPasteboard
        let urls = board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
        return destination(urls: urls, text: board.string(forType: .string), engine: Library.shared.searchEngine)
    }

    static let types: [NSPasteboard.PasteboardType] = [.URL, .fileURL, .string]

    private weak var view: NSView?
    private let ring = CALayer()
    /// Goes to the dropped address in the field's page; false when there's no page to load it in.
    var onDrop: ((CommandRanker.Destination) -> Bool)?

    init(_ view: NSView) {
        self.view = view
        super.init()
        view.registerForDraggedTypes(Self.types)
        ring.borderWidth = 2
        ring.cornerCurve = .continuous
        ring.opacity = 0
        ring.zPosition = 50
    }

    func entered(_ info: NSDraggingInfo) -> NSDragOperation {
        guard accepts(info), onDrop != nil, Self.destination(of: info) != nil else { show(false); return [] }
        show(true)
        return .copy
    }

    func exited() { show(false) }

    func perform(_ info: NSDraggingInfo) -> Bool {
        show(false)
        guard accepts(info), let destination = Self.destination(of: info) else { return false }
        return onDrop?(destination) ?? false
    }

    #if DEBUG
    /// addressdrop: the ring while something is held over the field (`hold`), or text let go on it.
    func debugHold(_ on: Bool) { show(on) }
    func debugDrop(_ text: String) -> Bool {
        show(false)
        guard let destination = Self.destination(urls: URL(string: text).map { $0.scheme == "http" || $0.scheme == "https" ? [$0] : [] } ?? [],
                                                 text: text, engine: Library.shared.searchEngine) else { return false }
        return onDrop?(destination) ?? false
    }
    #endif

    /// The ring around the field, fading in or out.
    private func show(_ on: Bool) {
        guard let view, let layer = view.layer else { return }
        if ring.superlayer !== layer { layer.addSublayer(ring) }
        Tokens.Motion.withoutAnimation {
            ring.frame = view.bounds
            ring.cornerRadius = layer.cornerRadius
            ring.borderColor = view.cgColor(Brand.Theme.for(view).accent)
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = ring.presentation()?.opacity ?? ring.opacity
        fade.toValue = on ? 1 : 0
        fade.duration = Tokens.Motion.selection
        fade.timingFunction = Tokens.Motion.easeOut
        Tokens.Motion.withoutAnimation { ring.opacity = on ? 1 : 0 }
        ring.add(fade, forKey: "fade")
    }
}
