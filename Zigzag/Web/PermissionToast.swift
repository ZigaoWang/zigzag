import AppKit

/// A permission just granted says where it can be changed (#545). The moment someone allows something is the moment
/// they are thinking about it. One line over the page, in the existing toast; its symbol names the permission, so the
/// sentence is whole in every language.
enum PermissionToast {
    /// The symbol for each permission worth a line, as its question draws it; nil for the rest.
    static func symbol(_ subject: String) -> String? {
        switch subject {
        case PermissionSubject.location: "location"
        case PermissionSubject.notifications: "bell"
        case "camera", "cameraAndMicrophone": "video"
        case "microphone": "mic"
        case PermissionSubject.screen: "rectangle.on.rectangle"
        case PermissionSubject.downloads: "arrow.down.circle"
        case PermissionSubject.installedApp: "arrow.up.forward.app"
        default: nil
        }
    }

    /// Remembered for the site, allowed for one day, or for this page only. All name Site Controls, where it's changed.
    static func line(remembered: Bool, temporary: Bool = false) -> String {
        if temporary {
            return String(localized: "Allowed for one day. You can change this in Site Controls.",
                          comment: "Toast after a site's permission question is answered Allow for one day. Its symbol shows which permission (camera, microphone, location).")
        }
        return remembered
            ? String(localized: "Allowed. You can change this in Site Controls.",
                     comment: "Toast after a site's permission question is answered Allow with Remember checked. Its symbol shows which permission (camera, microphone, location).")
            : String(localized: "Allowed for this page. You can change this in Site Controls.",
                     comment: "Toast after a site's permission question is answered Allow without Remember. Its symbol shows which permission (camera, microphone, location).")
    }

    /// Shows it, if the grant has a window to show it over. Private windows say nothing, since they keep nothing.
    static func show(_ subject: String, remembered: Bool, temporary: Bool = false, origin: String, tab: Tab?) {
        // App links grant access to the destination. The source tab’s Site Controls can’t revoke that grant.
        guard subject != PermissionSubject.installedApp else { return }
        guard let symbol = symbol(subject), !(tab?.isPrivate ?? false) else { return }
        guard let controller = tab.flatMap(WindowManager.shared.window(of:))
            ?? WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
        if let tab, !controller.promptShows(tab) { return }
        Toast.show(line(remembered: remembered, temporary: temporary), symbol: symbol, duration: 3, owner: controller.root.overlay, in: controller)
    }
}
