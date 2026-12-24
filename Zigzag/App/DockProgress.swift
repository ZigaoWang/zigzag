import AppKit

/// Download progress on the Dock icon: a slim bar along the bottom, like Safari and Finder.
final class DockProgress {
    static let shared = DockProgress()
    private let tileView = DockTileView()
    private var token: SignalToken?
    private var showsBar = false

    func start() {
        token = DownloadManager.shared.changed.observe { [weak self] item in self?.update(finished: item) }
    }

    /// The app icon was set, which takes the Dock tile: the bar goes back on it while something downloads.
    func iconChanged() {
        guard showsBar else { return }
        NSApp.dockTile.contentView = tileView
        NSApp.dockTile.display()
    }

    #if DEBUG
    func debugStop() { token = nil }
    #endif

    private func update(finished item: DownloadItem?) {
        let manager = DownloadManager.shared
        let tile = NSApp.dockTile
        if manager.yourActiveCount > 0 {
            tileView.progress = manager.overallProgress
            tileView.frame = NSRect(origin: .zero, size: tile.size)
            tile.contentView = tileView
            showsBar = true
            tile.badgeLabel = manager.yourActiveCount > 1 ? "\(manager.yourActiveCount)" : nil
            tile.display()
        } else if showsBar {
            showsBar = false
            tile.badgeLabel = nil
            // The space's icon is the tile's content too: clearing it alone would leave the normal icon (#1034).
            if !AppIconTint.shared.putBack() {
                tile.contentView = nil
                tile.display()
            }
        }
        guard let item else { return }
        // Tried again in the same row: how it ends this time is said too.
        if item.state == .downloading { announced.remove(item.id) }
        // A finished download says so once, in a window of its own kind (a private one's name never shows in a
        // normal window, nor the other way round), unless the downloads panel is open there and already shows it. One
        // still flying to the button is announced after it lands, when that panel has opened. A failed one says so
        // too, with Try Again: otherwise it would only stop, unnoticed.
        guard !item.isForAIApps, !item.isForgotten, item.state == .finished || item.state == .failed, !announced.contains(item.id),
              let controller = Self.window(for: item) else { return }
        announced.insert(item.id)
        let failed = item.state == .failed
        let announce: @MainActor () -> Void = { [weak controller] in
            guard let controller, !DownloadsPanel.isOpen(in: controller.window) else { return }
            if failed {
                Toast.show(String(localized: "Couldn’t download \(item.filename)", comment: "Toast when a download fails; the file's name."),
                           symbol: "exclamationmark.triangle",
                           action: DownloadManager.shared.canRetry(item)
                               ? (String(localized: "Try Again", comment: "Button in the toast when a download fails."), { [weak controller] in DownloadManager.shared.retry(item, in: controller?.window) }) : nil,
                           duration: 5, in: controller)
            } else {
                Toast.show(String(localized: "Downloaded \(item.filename)", comment: "Toast when a download finishes; the file's name."),
                           symbol: "arrow.down.circle",
                           action: (String(localized: "Show", comment: "Button in the toast when a download finishes: shows the file in Finder."),
                                    { DownloadManager.shared.reveal(item) }), duration: 3, in: controller)
            }
        }
        if !failed, controller.flyingDownloads.contains(item.id) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4 * Tokens.Motion.debugSlowdown, execute: announce)
        } else {
            announce()
        }
    }

    /// A handoff's Dock bounce is for when Zigzag is behind another app; the sidebar's ring covers the in-app case.
    static func shouldBounce(isActive: Bool) -> Bool { !isActive }

    #if DEBUG
    /// For tests: hears the request instead of the real Dock.
    static var debugUserAttentionRequested: (() -> Void)?
    #endif

    /// Bounces the Dock once for a finished handoff, only when Zigzag isn't frontmost.
    static func requestHandoffAttention(isActive: Bool? = nil) {
        guard shouldBounce(isActive: isActive ?? NSApp.isActive) else { return }
        #if DEBUG
        if let debugUserAttentionRequested { debugUserAttentionRequested(); return }
        // A test host never touches the real Dock; a test sees the request through the hook above.
        if DevDefaults.testsData != nil { return }
        #endif
        NSApp.requestUserAttention(.informationalRequest)
    }

    /// The window you're using if it's private when the download is (or isn't when it isn't), else another that is.
    private static func window(for item: DownloadItem) -> BrowserWindowController? {
        let all = WindowManager.shared.controllers.filter { $0.tabManager.isPrivate == item.isPrivate }
        if let key = WindowManager.shared.keyController, all.contains(where: { $0 === key }) { return key }
        return all.first
    }

    private var announced: Set<UUID> = []
}

final class DockTileView: NSView {
    var progress: Double = 0

    /// Zigzag's icon, asked of the system once rather than on every progress tick.
    static let appIcon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)

    override func draw(_ dirtyRect: NSRect) {
        (AppIconTint.shared.image ?? Self.appIcon).draw(in: bounds)
        let barHeight = bounds.height * 0.09
        let inset = bounds.width * 0.14
        let track = NSRect(x: inset, y: bounds.height * 0.12, width: bounds.width - inset * 2, height: barHeight)
        let trackPath = NSBezierPath(roundedRect: track, xRadius: barHeight / 2, yRadius: barHeight / 2)
        NSColor.black.withAlphaComponent(0.45).setFill()
        trackPath.fill()
        var fill = track.insetBy(dx: 2, dy: 2)
        fill.size.width = max(fill.height, fill.width * CGFloat(min(max(progress, 0), 1)))
        NSColor.white.setFill()
        NSBezierPath(roundedRect: fill, xRadius: fill.height / 2, yRadius: fill.height / 2).fill()
    }
}
