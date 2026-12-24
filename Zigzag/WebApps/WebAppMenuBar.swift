import AppKit

/// The menu bar follows the window in front (#165): an installed app's window gets the app's own menus
/// (`MainMenu.buildWebApp`), named for it, so ⌘Q quits that app alone and the browser's File › New Tab and the rest
/// aren't there to open things by surprise; any other window gets Zigzag's menus back. A sheet or a pop-up over an
/// app's window counts as that window.
final class WebAppMenuBar {
    /// A menu bar and the menus `NSApp` is told about while it shows.
    struct Bar {
        var menu: NSMenu
        var windows: NSMenu?
        var services: NSMenu?
        var help: NSMenu?
    }

    enum Kind: Equatable {
        case browser
        /// `isPopup`: a pop-up over the app's window, with its own commands beside the app's.
        case webApp(name: String, isPopup: Bool = false)
    }

    static private(set) var shared: WebAppMenuBar?

    private let browser: Bar
    private let makeWebApp: (String, _ isPopup: Bool) -> Bar
    private let install: (Bar) -> Void
    private(set) var shown: Kind = .browser
    private var tokens: [NSObjectProtocol] = []

    init(browser: Bar, makeWebApp: @escaping (String, _ isPopup: Bool) -> Bar, install: @escaping (Bar) -> Void) {
        self.browser = browser
        self.makeWebApp = makeWebApp
        self.install = install
    }

    /// Once the menu bar is built: it's the browser's, and from here on it follows the key window.
    static func start() {
        guard shared == nil, let menu = NSApp.mainMenu else { return }
        let bar = WebAppMenuBar(browser: Bar(menu: menu, windows: NSApp.windowsMenu, services: NSApp.servicesMenu, help: NSApp.helpMenu),
                                makeWebApp: { name, isPopup in
                                    let built = MainMenu.buildWebApp(name: name, isPopup: isPopup)
                                    Shortcuts.applySaved(to: built.menu)
                                    return Bar(menu: built.menu, windows: built.windows, services: built.services, help: nil)
                                },
                                install: { bar in
                                    NSApp.mainMenu = bar.menu
                                    NSApp.windowsMenu = bar.windows
                                    NSApp.servicesMenu = bar.services
                                    NSApp.helpMenu = bar.help
                                })
        shared = bar
        let center = NotificationCenter.default
        // The window just made key is the key window.
        bar.tokens.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { shared?.follow(NSApp.keyWindow) }
        })
        // The app's window going with nothing else made key: Zigzag's menus come back, once it's gone.
        bar.tokens.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { shared?.follow(NSApp.keyWindow) } }
        })
    }

    /// Shows the menus for the window now in front; nil (none) is Zigzag's own.
    func follow(_ window: NSWindow?) {
        show(window.map { Self.kind(of: $0) } ?? .browser)
    }

    func show(_ kind: Kind) {
        guard kind != shown else { return }
        shown = kind
        switch kind {
        case .browser: install(browser)
        case .webApp(let name, let isPopup): install(makeWebApp(name, isPopup))
        }
    }

    /// Which menus a window wants: an installed app's window, or a sheet, child window or pop-up over one, the app's.
    static func kind(of window: NSWindow) -> Kind {
        let windows = windows(from: window)
        guard let name = windows.lazy.compactMap(appName).first else { return .browser }
        return .webApp(name: name, isPopup: windows.contains { $0.windowController is PopupWindowController })
    }

    /// `window`, then each window it's over: a sheet's or child window's parent, the one that opened a pop-up.
    static func windows(from window: NSWindow) -> [NSWindow] {
        Array(sequence(first: window) { $0.sheetParent ?? $0.parent ?? ($0.windowController as? PopupWindowController)?.openerWindow })
    }

    /// The app's name, for an installed app's own window while it's open.
    static var appName: (NSWindow) -> String? = { window in
        WebAppWindowController.all.first { $0.window === window }?.app.name
    }
}
