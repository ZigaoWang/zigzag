import AppKit

/// A permission just granted says where it can be changed (#545). The moment someone allows something is the moment
/// they are thinking about it. One line over the page, in the existing toast; its symbol names the permission, so the
/// sentence is whole in every language.
enum PermissionToast {
    /// The symbol for each permission worth a line; nil for the rest.
    static func symbol(_ subject: String) -> String? {
        switch subject {
        case PermissionSubject.location: "location.fill"
        case PermissionSubject.notifications: "bell.fill"
        case "camera", "cameraAndMicrophone": "video.fill"
        case "microphone": "mic.fill"
        case PermissionSubject.screen: "rectangle.on.rectangle"
        case PermissionSubject.downloads: "arrow.down.circle"
        default: nil
        }
    }

    /// Remembered: kept for the site. Otherwise for this page only. Both name Site Controls, where it's changed.
    static func line(remembered: Bool) -> String {
        remembered
            ? String(localized: "Allowed. You can change this in Site Controls.",
                     comment: "Toast after a site's permission question is answered Allow with Remember checked. Its symbol shows which permission (camera, microphone, location).")
            : String(localized: "Allowed for this page. You can change this in Site Controls.",
                     comment: "Toast after a site's permission question is answered Allow without Remember. Its symbol shows which permission (camera, microphone, location).")
    }

    /// Shows it, if the grant has a window to show it over. Private windows say nothing, since they keep nothing.
    static func show(_ subject: String, remembered: Bool, origin: String, tab: Tab?) {
        guard let symbol = symbol(subject), !(tab?.isPrivate ?? false) else { return }
        guard let controller = tab.flatMap(WindowManager.shared.window(of:))
            ?? WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
        if let tab, !controller.promptShows(tab) { return }
        Toast.show(line(remembered: remembered), symbol: symbol, duration: 3, owner: controller.root.overlay, in: controller)
    }
}
