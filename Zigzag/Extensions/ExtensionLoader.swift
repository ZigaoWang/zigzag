import Foundation
import WebKit

/// The one place that decides how WebKit is handed an extension. A plain folder is a resource base; a Safari
/// web extension is an .appex bundle, which WebKit reads through its own extension point, with the manifest inside
/// `Contents/Resources`. Every call site that can be given either goes through here, so there is one answer to "which
/// initialiser" rather than seven.
nonisolated enum ExtensionLoader {
    /// Whether a path is a Safari web extension's bundle. An install keeps the bundle's own path, so this is also how a
    /// record's package is known to be one.
    nonisolated static func isAppex(_ url: URL) -> Bool { url.pathExtension.lowercased() == "appex" }

    /// Where an extension's own files are: an .appex keeps its manifest in `Contents/Resources`, a folder at its root.
    nonisolated static func manifestFolder(for url: URL) -> URL {
        isAppex(url) ? url.appendingPathComponent("Contents/Resources", isDirectory: true) : url
    }

    /// WebKit's own extension for the one at `url`.
    @MainActor
    @available(macOS 15.4, *)
    static func load(_ url: URL) async throws -> WKWebExtension {
        // An .appex is loaded as the bundle it is, read where it lies: its manifest is inside it, and the bundle's
        // signature and its host app's updates stay its own (R6). Everything else is a folder — or an archive, for a
        // package — with a manifest.json at its root.
        if isAppex(url), let bundle = Bundle(url: url) {
            return try await WKWebExtension(appExtensionBundle: bundle)
        }
        return try await WKWebExtension(resourceBaseURL: url)
    }

    /// The same for one From Apps on This Mac found.
    @MainActor
    @available(macOS 15.4, *)
    static func load(_ found: AppBundledExtensions.Found) async throws -> WKWebExtension {
        try await load(found.folder)
    }
}
