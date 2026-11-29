import Foundation

/// Extensions that come inside an app on this Mac (#194). StopTheMadness Pro, bought in the App Store, carries
/// one for Chrome at StopTheMadness Pro.app/Contents/MacOS/StopTheMadness Chrome.app/Contents/Resources/chromium, and
/// one for Safari at StopTheMadness Pro.app/Contents/PlugIns/StopTheMadness Pro for Web Apps.appex, and
/// Settings › Extensions offers both, and any like them, under From Apps on This Mac, each naming its browser.
///
/// Found by looking, not from a list of apps: the folders right inside an app's Resources, and inside the Resources
/// of the apps it holds one level down, that have a manifest.json with a manifest_version; and the Safari web
/// extensions in its PlugIns, and in those helper apps' PlugIns, whose Info.plist declares Safari's web-extension
/// point. Nothing deeper, so a look through Applications takes a moment. Installed, one is read where it is, as
/// Install from Folder reads any folder: never copied and never changed, so the app's own updates update the
/// extension.
nonisolated enum AppBundledExtensions {
    struct Found: Equatable, Sendable {
        /// The app in Applications it comes with.
        let app: URL
        /// The extension's own folder, or an .appex bundle: what WebKit is handed. A folder's manifest.json is in it;
        /// a bundle's is inside Contents/Resources.
        let folder: URL
        /// Which browser it was built for.
        let kind: ExtensionKind

        /// The app as Finder names it ("StopTheMadness Pro").
        var appName: String { AppBundledExtensions.name(of: app) }

        /// Its row's line in Settings: the browser it was built for and the app it comes with.
        var detail: String {
            switch kind {
            case .safari: String(localized: "Safari extension that comes with \(appName)", comment: "Under an extension in Settings › Extensions › From Apps on This Mac: a Safari web extension inside an app on this Mac, like StopTheMadness Pro.")
            case .chromium, .firefox: String(localized: "Chrome extension that comes with \(appName)", comment: "Under an extension in Settings › Extensions › From Apps on This Mac: a Chrome extension inside an app on this Mac, like StopTheMadness Pro.")
            }
        }
    }

    /// /Applications, or in a debug test copy, ZIGZAG_APPLICATIONS_DIR's folder of made-up apps.
    static let applications: URL = {
        #if DEBUG
        if let custom = ProcessInfo.processInfo.environment["ZIGZAG_APPLICATIONS_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        #endif
        return URL(fileURLWithPath: "/Applications", isDirectory: true)
    }()

    /// Where an app keeps the apps that come inside it.
    private static let helperPlaces = ["MacOS", "Resources", "Helpers", "Applications", "Library/LoginItems", "SharedSupport"]

    /// Safari's web-extension point. An .appex declaring anything else is not a web extension Zigzag can run.
    static let safariWebExtensionPoint = "com.apple.Safari.web-extension"

    /// Every app's extensions, the apps by name.
    static func find(in folder: URL = applications) -> [Found] {
        let apps = children(of: folder).filter { $0.pathExtension == "app" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        return apps.flatMap(find(inApp:))
    }

    /// The extensions in one app: its Safari web extensions, then the folders in its own Resources and in the
    /// Resources of the apps inside it.
    static func find(inApp app: URL) -> [Found] {
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        var resources: [URL] = []
        var plugIns = [contents.appendingPathComponent("PlugIns", isDirectory: true)]
        for place in helperPlaces {
            for helper in children(of: contents.appendingPathComponent(place, isDirectory: true)) where helper.pathExtension == "app" {
                resources.append(helper.appendingPathComponent("Contents/Resources", isDirectory: true))
                plugIns.append(helper.appendingPathComponent("Contents/PlugIns", isDirectory: true))
            }
        }
        resources.insert(contents.appendingPathComponent("Resources", isDirectory: true), at: 0)
        // An app's own PlugIns is looked at first: Safari's extension is the one the app itself is for, and it sorts
        // before the Chrome ones carried inside its helper apps.
        var found: [Found] = []
        for place in plugIns {
            for appex in children(of: place) where isSafariWebExtension(appex) {
                found.append(Found(app: app, folder: appex, kind: .safari))
            }
        }
        // A folder is Chrome's, as Install from Folder records it: Firefox's keys are in many cross-browser builds.
        for folder in resources.flatMap(children(of:)) where isCandidate(folder) && isExtension(folder) {
            found.append(Found(app: app, folder: folder, kind: .chromium))
        }
        return found
    }

    /// A Safari web extension: an .appex whose Info.plist declares Safari's web-extension point and which carries a
    /// manifest WebKit can read.
    ///
    /// `com.apple.Safari.extension` is refused even when the bundle also ships a manifest. LanguageTool declares that
    /// older point and carries a valid MV3 manifest; WebKit loads it and its background load then never returns,
    /// which would leave the extension wedged for that person. Only `com.apple.Safari.web-extension` is accepted.
    static func isSafariWebExtension(_ bundle: URL) -> Bool {
        guard bundle.pathExtension.lowercased() == "appex", extensionPoint(of: bundle) == safariWebExtensionPoint else { return false }
        return isExtension(bundle)
    }

    /// The extension point a bundle's Info.plist declares, read as a plist rather than by opening the bundle.
    private static func extensionPoint(of bundle: URL) -> String? {
        let info = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: info),
              let propertyList = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let plist = propertyList as? [String: Any],
              let extensionInfo = plist["NSExtension"] as? [String: Any] else { return nil }
        return extensionInfo["NSExtensionPointIdentifier"] as? String
    }

    /// A folder that could hold an extension: not a language's strings, a bundle or another app.
    private static func isCandidate(_ folder: URL) -> Bool {
        let skipped: Set<String> = ["lproj", "bundle", "framework", "app", "appex", "plugin", "nib", "storyboardc", "car", "xpc"]
        guard !skipped.contains(folder.pathExtension.lowercased()), !folder.lastPathComponent.hasPrefix(".") else { return false }
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// A package whose manifest.json says it's an extension: a manifest_version of 2 or 3, and a name.
    static func isExtension(_ package: URL) -> Bool {
        guard let json = manifest(inPackage: package),
              let version = json["manifest_version"] as? Int, (2...3).contains(version),
              let name = json["name"] as? String, !name.isEmpty else { return false }
        return true
    }

    /// An extension's manifest, wherever its package keeps it: at the root of a folder, in `Contents/Resources` of
    /// an .appex.
    private static func manifest(inPackage package: URL) -> [String: Any]? {
        let file = ExtensionLoader.manifestFolder(for: package).appendingPathComponent("manifest.json")
        guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int, size < 1_000_000,
              let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// The app an extension's folder is inside, by name, when it's in one: the outermost app on its path.
    static func app(containing path: String) -> String? {
        let parts = URL(fileURLWithPath: path).pathComponents
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return name(of: URL(fileURLWithPath: NSString.path(withComponents: Array(parts[...index]))))
    }

    static func name(of app: URL) -> String {
        let shown = FileManager.default.displayName(atPath: app.path)
        return shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }

    private static func children(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }
}
