import AppKit

/// Settings › Appearance › Search on the empty page (#1035): off, the empty page has its wordmark alone.
enum EmptyPageOptions {
    static let searchKey = "SearchOnEmptyPage"
    static let changed = Notification.Name("EmptyPageOptionsChanged")

    static var showsSearch: Bool {
        get { UserDefaults.standard.bool(forKey: searchKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: searchKey)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }
}
