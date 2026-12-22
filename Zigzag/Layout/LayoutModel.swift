import Foundation

/// The sidebar's layout choices (#707), shared by every UI that lays out the same window. No view imports: each
/// choice is a plain value, and its stored-choice accessor takes the `UserDefaults` it reads and writes instead of
/// reaching for `.standard`, so another UI or a test can use a suite of its own.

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

/// What closing the sidebar gives (#1028): nothing docked, or its column of icons. Settings › Appearance › When the
/// sidebar is closed; ⌃S and the toggle close to it, and a fold or hide by a drag or a menu sets it.
enum SidebarClosedForm: String, CaseIterable, Sendable {
    case hidden
    case folded

    static let defaultsKey = "SidebarClosedForm"

    /// Hidden until chosen. Unset, a sidebar the last drag left folded reads folded, so nothing changes for it.
    static func stored(in defaults: UserDefaults) -> SidebarClosedForm {
        if let raw = defaults.string(forKey: defaultsKey), let form = SidebarClosedForm(rawValue: raw) { return form }
        return SidebarStyle.stored(in: defaults) == .compact ? .folded : .hidden
    }

    /// Whether it has been chosen or settled yet.
    static func isStored(in defaults: UserDefaults) -> Bool { defaults.string(forKey: defaultsKey) != nil }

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
