import Foundation

/// The browser's layout choices (#707), shared by every UI that lays out the same window. No view imports: each
/// choice is a plain value, and its stored-choice accessor takes the `UserDefaults` it reads and writes instead of
/// reaching for `.standard`, so another UI or a test can use a suite of its own.

/// Where the browser's bar sits: the top, as a desktop browser has it, or the bottom.
enum BarPlacement: String, CaseIterable, Sendable {
    case top
    case bottom

    static let defaultsKey = "BarPlacement"

    /// Top unless chosen otherwise; an unknown stored value reads as the default.
    static func stored(in defaults: UserDefaults) -> BarPlacement {
        defaults.string(forKey: defaultsKey).flatMap(BarPlacement.init(rawValue:)) ?? .top
    }

    func store(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

/// Which edge of the window the sidebar runs along: leading (left in a left-to-right layout) or trailing (right).
enum SidebarEdge: String, CaseIterable, Sendable {
    case leading
    case trailing

    /// The setting's key since #166, kept as a bool so existing settings, backups and sync keep reading it.
    static let defaultsKey = "sidebarOnRight"

    /// Leading (off) unless the stored bool is on; a raw value written by a newer caller is understood too.
    static func stored(in defaults: UserDefaults) -> SidebarEdge {
        if let raw = defaults.string(forKey: defaultsKey), let edge = SidebarEdge(rawValue: raw) { return edge }
        return defaults.bool(forKey: defaultsKey) ? .trailing : .leading
    }

    func store(in defaults: UserDefaults) {
        defaults.set(self == .trailing, forKey: Self.defaultsKey)
    }

    /// The other edge: what View › Move Sidebar to Right/Left switches to.
    var opposite: SidebarEdge { self == .leading ? .trailing : .leading }
    var isTrailing: Bool { self == .trailing }
}

/// Which end the sidebar's list starts from. `bottomUp` is the same layout read the other way.
enum SidebarOrder: String, CaseIterable, Sendable {
    case topDown
    case bottomUp

    static let defaultsKey = "SidebarOrder"

    /// Top-down unless chosen otherwise; an unknown stored value reads as the default.
    static func stored(in defaults: UserDefaults) -> SidebarOrder {
        defaults.string(forKey: defaultsKey).flatMap(SidebarOrder.init(rawValue:)) ?? .topDown
    }

    func store(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

/// How much of the sidebar shows while it is shown: the whole sidebar or the compact column of icons (#737). Hidden is
/// the window's own visibility state (`SidebarForm.hidden`), not a style, so hiding never changes the stored style.
enum SidebarStyle: String, CaseIterable, Sendable {
    case full
    case compact

    /// The key a new window's folded state since #737 is kept under, as a bool so existing defaults keep reading it.
    static let defaultsKey = "SidebarFolded"

    /// Full (off) unless the stored bool says compact; a raw value written by a newer caller is understood too.
    static func stored(in defaults: UserDefaults) -> SidebarStyle {
        if let raw = defaults.string(forKey: defaultsKey), let style = SidebarStyle(rawValue: raw) { return style }
        return defaults.bool(forKey: defaultsKey) ? .compact : .full
    }

    func store(in defaults: UserDefaults) {
        defaults.set(self == .compact, forKey: Self.defaultsKey)
    }
}
