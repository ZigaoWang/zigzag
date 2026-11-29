import Foundation
import Testing
@testable import Zigzag

/// Extensions that come inside apps (#194): found in an app's Resources, in the Resources of the apps one level
/// inside it, and in those apps' PlugIns when they are Safari web extensions; never deeper, and only a manifest.json
/// that says it's an extension. Made-up apps in a folder of their own, so the Mac's real Applications is never looked
/// at.
struct AppBundledExtensionsTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-app-extensions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func manifest(_ version: Int = 3, name: String = "Madness") -> String {
        #"{"manifest_version": \#(version), "name": "\#(name)", "version": "1.0"}"#
    }

    /// An .appex bundle as an app ships one: its Info.plist, declaring `point` when it has one, and its manifest in
    /// Resources when it has one.
    private func writeAppex(_ bundle: URL, point: String?, manifest: String? = nil) throws {
        let extensionInfo = point.map {
            "<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>\($0)</string></dict>"
        } ?? ""
        try write("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.appex</string>\(extensionInfo)</dict></plist>
        """, to: bundle.appendingPathComponent("Contents/Info.plist"))
        if let manifest { try write(manifest, to: bundle.appendingPathComponent("Contents/Resources/manifest.json")) }
    }

    @Test func findsOneInsideAHelperApp() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        // As StopTheMadness Pro ships it.
        let folder = apps.appendingPathComponent("StopTheMadness Pro.app/Contents/MacOS/StopTheMadness Chrome.app/Contents/Resources/chromium", isDirectory: true)
        try write(manifest(), to: folder.appendingPathComponent("manifest.json"))
        let found = AppBundledExtensions.find(in: apps)
        #expect(found.count == 1)
        #expect(found.first?.folder.standardizedFileURL == folder.standardizedFileURL)
        #expect(found.first?.appName == "StopTheMadness Pro")
        #expect(found.first?.kind == .chromium)
        #expect(AppBundledExtensions.app(containing: folder.path) == "StopTheMadness Pro")
    }

    @Test func findsOneInAnAppsOwnResources() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        try write(manifest(2), to: apps.appendingPathComponent("Helper.app/Contents/Resources/extension/manifest.json"))
        try write(manifest(), to: apps.appendingPathComponent("Other.app/Contents/Resources/Inside.app/Contents/Resources/chrome/manifest.json"))
        #expect(AppBundledExtensions.find(in: apps).map(\.appName) == ["Helper", "Other"])
    }

    @Test func leavesEverythingElse() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        let resources = apps.appendingPathComponent("Plain.app/Contents/Resources", isDirectory: true)
        // Not an extension's manifest: no manifest_version, an unknown one, no name, or not JSON.
        try write(#"{"name": "Web App", "start_url": "/"}"#, to: resources.appendingPathComponent("webapp/manifest.json"))
        try write(manifest(7), to: resources.appendingPathComponent("future/manifest.json"))
        try write(#"{"manifest_version": 3}"#, to: resources.appendingPathComponent("nameless/manifest.json"))
        try write("not json", to: resources.appendingPathComponent("broken/manifest.json"))
        // Too deep, a language's folder, a plug-in that declares no extension point, a file at the top, an app
        // outside Applications' top.
        try write(manifest(), to: resources.appendingPathComponent("a/b/manifest.json"))
        try write(manifest(), to: resources.appendingPathComponent("en.lproj/manifest.json"))
        try write(manifest(), to: apps.appendingPathComponent("Plain.app/Contents/PlugIns/Ext.appex/Contents/Resources/manifest.json"))
        try write(manifest(), to: resources.appendingPathComponent("manifest.json"))
        try write(manifest(), to: apps.appendingPathComponent("Utilities/Deep.app/Contents/Resources/chromium/manifest.json"))
        // Two levels of apps inside an app is one too many.
        try write(manifest(), to: apps.appendingPathComponent("Nest.app/Contents/MacOS/One.app/Contents/MacOS/Two.app/Contents/Resources/chromium/manifest.json"))
        #expect(AppBundledExtensions.find(in: apps).isEmpty)
    }

    @Test func nothingWhereThereAreNoApps() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-no-such-\(UUID().uuidString)")
        #expect(AppBundledExtensions.find(in: missing).isEmpty)
        #expect(AppBundledExtensions.app(containing: "/Users/me/Code/my-extension") == nil)
    }

    /// An .appex that declares Safari's web-extension point and carries a manifest is a Safari extension, and the
    /// bundle itself is what WebKit is handed: its manifest is inside it.
    @Test func findsASafariWebExtensionInAnAppsPlugIns() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        let appex = apps.appendingPathComponent("Madness.app/Contents/PlugIns/Madness for Web Apps.appex", isDirectory: true)
        try writeAppex(appex, point: "com.apple.Safari.web-extension", manifest: manifest())
        let found = AppBundledExtensions.find(in: apps)
        #expect(found.count == 1)
        #expect(found.first?.kind == .safari)
        #expect(found.first?.appName == "Madness")
        #expect(found.first?.folder.standardizedFileURL == appex.standardizedFileURL)
    }

    /// LanguageTool ships Safari's older native extension point (com.apple.Safari.extension) and a valid MV3
    /// manifest. WebKit loads it and its background load never returns, so it must not be offered, manifest or no
    /// manifest.
    @Test func refusesANativeSafariExtensionEvenWithAManifest() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        try writeAppex(apps.appendingPathComponent("LanguageTool.app/Contents/PlugIns/LanguageTool.appex", isDirectory: true),
                       point: "com.apple.Safari.extension", manifest: manifest())
        #expect(AppBundledExtensions.find(in: apps).isEmpty)
    }

    /// A Safari extension's manifest is its own, never a folder's: the right extension point with no manifest is not
    /// an extension.
    @Test func refusesAnAppexWithNoManifest() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        try writeAppex(apps.appendingPathComponent("Madness.app/Contents/PlugIns/Empty.appex", isDirectory: true),
                       point: "com.apple.Safari.web-extension")
        #expect(AppBundledExtensions.find(in: apps).isEmpty)
    }

    /// An app's PlugIns hold share extensions, action extensions and other bundles: without the extension point a
    /// manifest alone doesn't make one a Safari extension.
    @Test func refusesAnAppexWithNoExtensionPoint() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        try writeAppex(apps.appendingPathComponent("Madness.app/Contents/PlugIns/Share.appex", isDirectory: true),
                       point: nil, manifest: manifest())
        #expect(AppBundledExtensions.find(in: apps).isEmpty)
    }

    /// The StopTheMadness Pro layout in one app: Safari's extension in PlugIns, Chrome's in a helper app's Resources.
    /// Both are offered, told apart by kind and by folder, so either can be installed.
    @MainActor
    @Test func oneAppOffersItsSafariAndChromeExtensionsSeparately() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        let appex = apps.appendingPathComponent("StopTheMadness Pro.app/Contents/PlugIns/StopTheMadness Pro for Web Apps.appex", isDirectory: true)
        try writeAppex(appex, point: "com.apple.Safari.web-extension", manifest: manifest())
        let chrome = apps.appendingPathComponent("StopTheMadness Pro.app/Contents/MacOS/StopTheMadness Chrome.app/Contents/Resources/chromium", isDirectory: true)
        try write(manifest(), to: chrome.appendingPathComponent("manifest.json"))

        let found = AppBundledExtensions.find(in: apps)
        #expect(found.count == 2)
        #expect(found.map(\.kind) == [.safari, .chromium])
        #expect(found.map(\.appName) == ["StopTheMadness Pro", "StopTheMadness Pro"])
        #expect(Set(found.map(\.folder.standardizedFileURL)).count == 2)
        // Each installs as its own extension: the .appex and the folder get different IDs.
        #expect(Set(found.map { ExtensionStore.unpackedID(for: $0.folder) }).count == 2)
    }

    /// The kind is the extension point's, never the manifest's keys: an .appex carrying Firefox's own keys is still
    /// Safari's.
    @Test func anAppexIsSafariWhateverItsManifestCarries() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        let firefox = #"{"manifest_version": 3, "name": "Both", "version": "1.0", "browser_specific_settings": {"gecko": {"id": "both@example.com"}}}"#
        try writeAppex(apps.appendingPathComponent("Madness.app/Contents/PlugIns/Madness.appex", isDirectory: true),
                       point: "com.apple.Safari.web-extension", manifest: firefox)
        let found = AppBundledExtensions.find(in: apps)
        #expect(found.count == 1)
        #expect(found.first?.kind == .safari)
        // The bundle is what's offered, not the folder its manifest sits in.
        #expect(found.first?.folder.lastPathComponent == "Madness.appex")
    }

    /// A folder is offered as Chrome's, as Install from Folder records it, even with Firefox's keys: many
    /// cross-browser builds carry them, and only a .xpi install is Firefox's.
    @Test func aFolderIsChromesWhateverItsManifestCarries() throws {
        let apps = try makeFolder()
        defer { try? FileManager.default.removeItem(at: apps) }
        let firefox = #"{"manifest_version": 3, "name": "Both", "version": "1.0", "browser_specific_settings": {"gecko": {"id": "both@example.com"}}}"#
        try write(firefox, to: apps.appendingPathComponent("Helper.app/Contents/Resources/cross-browser/manifest.json"))
        try write(manifest(), to: apps.appendingPathComponent("Helper.app/Contents/Resources/for-chrome/manifest.json"))

        let found = AppBundledExtensions.find(in: apps)
        #expect(found.count == 2)
        #expect(found.allSatisfy { $0.kind == .chromium })
        #expect(found.allSatisfy { ExtensionStore.unpackedPackage(for: $0.folder).kind == $0.kind.rawValue })
    }

    /// A row from one app can be told from the other's before either is installed: each names its browser and its
    /// app in one line. Installed, a Safari one says Safari under its name, as a Firefox one says Firefox.
    @Test func everyOfferNamesItsBrowserAndItsApp() {
        let app = URL(fileURLWithPath: "/Applications/StopTheMadness Pro.app")
        let safari = AppBundledExtensions.Found(app: app, folder: app.appendingPathComponent("Contents/PlugIns/Web.appex"), kind: .safari)
        let chrome = AppBundledExtensions.Found(app: app, folder: app.appendingPathComponent("Contents/Resources/chromium"), kind: .chromium)
        #expect(safari.detail == "Safari extension that comes with StopTheMadness Pro")
        #expect(chrome.detail == "Chrome extension that comes with StopTheMadness Pro")
        #expect(ExtensionKind.safari.installedDetail == "Safari")
        #expect(ExtensionKind.firefox.installedDetail == "Firefox")
        #expect(ExtensionKind.chromium.installedDetail == nil)
    }

    /// A Safari extension is recorded at its .appex, read where it is, with its files inside its Resources.
    @MainActor
    @Test func anAppexIsRecordedWhereItIs() {
        let appex = URL(fileURLWithPath: "/Applications/Madness.app/Contents/PlugIns/Web.appex")
        let package = ExtensionStore.unpackedPackage(for: appex)
        #expect(package.unpackedPath == appex.standardizedFileURL.path)
        #expect(package.kind == ExtensionKind.safari.rawValue)
        #expect(ExtensionLoader.manifestFolder(for: appex).path == appex.path + "/Contents/Resources")
    }

    /// Installed from an app, its ID comes from the folder's path, so the same folder is the same extension.
    @MainActor
    @Test func theSameFolderIsTheSameExtension() {
        let folder = URL(fileURLWithPath: "/Applications/StopTheMadness Pro.app/Contents/MacOS/StopTheMadness Chrome.app/Contents/Resources/chromium")
        #expect(ExtensionStore.unpackedID(for: folder) == ExtensionStore.unpackedID(for: folder.appendingPathComponent(".").standardizedFileURL))
        #expect(ExtensionStore.unpackedID(for: folder) != ExtensionStore.unpackedID(for: folder.deletingLastPathComponent()))
        #expect(ExtensionStore.unpackedID(for: folder).count == 32)
    }
}
