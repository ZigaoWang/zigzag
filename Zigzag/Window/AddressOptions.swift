import AppKit

/// How the resting address looks, from Settings › Appearance (#1030, #1036). Each starts as Zigzag has always been.
enum AddressOptions {
    static let fullKey = "ShowsFullAddress", wideKey = "WideAddressBar", starKey = "StarOnHover"
    static let changed = Notification.Name("AddressOptionsChanged")

    /// Address shows › Full address: the path too, not only the site.
    static var showsFull: Bool {
        get { UserDefaults.standard.bool(forKey: fullKey) }
        set { set(newValue, fullKey) }
    }

    /// Address bar width › Wide, for the bar above the page.
    static var isWide: Bool {
        get { UserDefaults.standard.bool(forKey: wideKey) }
        set { set(newValue, wideKey) }
    }

    /// Star in the address › On hover.
    static var starOnHover: Bool {
        get { UserDefaults.standard.bool(forKey: starKey) }
        set { set(newValue, starKey) }
    }

    private static func set(_ on: Bool, _ key: String) {
        UserDefaults.standard.set(on, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// The full address of `url` when it's shown and the page has a site; nil: its name.
    static func fullAddress(of url: URL?) -> FullAddress.Parts? {
        // A page Zigzag names itself (a viewer's file, an extension's page) keeps that name.
        guard showsFull, let url, let host = url.host(),
              AddressView.name(of: url) == AddressView.site(host, port: url.port, scheme: url.scheme) else { return nil }
        return FullAddress.parts(of: url)
    }
}
