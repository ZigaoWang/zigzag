import Foundation
import WebKit

/// How WebKit is handed an extension: a plain folder as a resource base, a Safari web extension as its .appex bundle,
/// whose manifest is inside `Contents/Resources`. Everything that can be given either goes through here.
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
        // An .appex is read where it lies, so its signature and its app's updates stay its own. Everything else is a
        // folder with a manifest.json at its root.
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
