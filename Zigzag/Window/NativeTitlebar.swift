import AppKit

/// The visible but empty native toolbar shell behind a browser window's drawn top bar. It owns no items and draws no
/// content of its own; it exists so AppKit gives the window a native toolbar/titlebar host while `TopBarView` stays in
/// the content view. Mini and installed-app windows never attach one.
@MainActor
final class NativeTitlebar: NSObject, NSToolbarDelegate {
    let toolbar: NSToolbar
    /// The window's top safe-area inset captured before the toolbar was attached. Top-bar geometry keeps using this
    /// pre-toolbar value so attaching the native shell does not enlarge the drawn bar.
    let chromeInset: CGFloat
    /// The content's extra top safe area at attach, so later changes to it can still reach the drawn bar.
    let additionalSafeAreaInset: CGFloat

    init(window: NSWindow) {
        let identifier = NSToolbar.Identifier("ZigzagBrowserToolbar.\(UUID().uuidString)")
        let toolbar = NSToolbar(identifier: identifier)
        self.toolbar = toolbar
        chromeInset = window.contentView?.safeAreaInsets.top ?? 0
        additionalSafeAreaInset = window.contentView?.additionalSafeAreaInsets.top ?? 0
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        toolbar.isVisible = true
    }

    /// Full screen uses AppKit's own revealing title bar; the empty shell steps out in every phase that isn't windowed.
    func update(for phase: FullScreenPhase) {
        switch phase {
        case .windowed: toolbar.isVisible = true
        case .entering, .fullScreen, .exiting: toolbar.isVisible = false
        }
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? { nil }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [] }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [] }
}
