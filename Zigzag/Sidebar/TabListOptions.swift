import Foundation

/// What stands over the open tabs in the sidebar, from Settings › Appearance (#1030). Both on until turned off.
enum TabListOptions {
    static let labelKey = "ShowsTabsLabel", newTabKey = "ShowsNewTabRow"
    static let changed = Notification.Name("TabListOptionsChanged")

    /// The word Tabs over the open tabs; off, a hairline.
    static var showsLabel: Bool {
        get { UserDefaults.standard.object(forKey: labelKey) as? Bool ?? true }
        set { set(newValue, labelKey) }
    }

    /// The New Tab row over the open tabs; off, it shows only in a space with no tabs.
    static var showsNewTabRow: Bool {
        get { UserDefaults.standard.object(forKey: newTabKey) as? Bool ?? true }
        set { set(newValue, newTabKey) }
    }

    private static func set(_ on: Bool, _ key: String) {
        UserDefaults.standard.set(on, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }
}
