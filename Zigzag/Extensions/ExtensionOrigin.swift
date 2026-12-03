import Foundation
import WebKit

/// The address an extension's pages are at (#668). A Chrome extension added now is at chrome-extension://<id>/, as
/// in Chrome, so a site that lets only Chrome's extensions frame it (Meta's Muse) loads in its pages. Every package
/// added before keeps WebKit's webkit-extension://<id>/, where what it stored is kept. Firefox add-ons and Safari
/// extensions stay at WebKit's. Both schemes are served by WebKit for loaded extensions only, never by a site.
enum ExtensionOrigin {
    nonisolated static let webKit = "webkit-extension"
    nonisolated static let chrome = "chrome-extension"
    nonisolated static let schemes: Set<String> = [webKit, chrome]

    /// For checks in page scripts: true only on an extension's own page.
    nonisolated static let pageCheck = "(location.protocol === 'webkit-extension:' || location.protocol === 'chrome-extension:')"

    nonisolated static func isExtensionScheme(_ scheme: String?) -> Bool {
        guard let scheme else { return false }
        return schemes.contains(scheme.lowercased())
    }

    nonisolated static func isExtensionURL(_ url: URL?) -> Bool { isExtensionScheme(url?.scheme) }

    /// Tells WebKit chrome-extension: is an extension scheme. Before any web view exists, so every page process
    /// treats it as WebKit's own: secure, and served only by the extension controller.
    static func registerSchemes() {
        guard !registered, #available(macOS 15.4, *) else { return }
        registered = true
        WKWebExtension.MatchPattern.registerCustomURLScheme(chrome)
    }

    private static var registered = false

    /// The scheme a new package is given: Chrome's for a Chrome extension (store, .crx or folder), nil (WebKit's)
    /// for a Firefox add-on or a Safari extension.
    static func scheme(forNew kind: ExtensionKind) -> String? { kind == .chromium ? chrome : nil }

    /// The scheme an installed extension's pages are at. One with no record, or one from before, is WebKit's.
    static func scheme(for id: String) -> String {
        ExtensionStore.package(id)?.pageScheme == chrome ? chrome : webKit
    }

    static func baseURL(for id: String) -> URL? { URL(string: "\(scheme(for: id))://\(id)/") }

    /// An extension's page at the address its extension is at here: chrome-extension://<id>/… for one at WebKit's
    /// address opens there, and the other way round. Anything else comes back as it was.
    static func address(_ url: URL) -> URL {
        guard isExtensionURL(url), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let id = parts.host?.lowercased(), !id.isEmpty else { return url }
        let scheme = scheme(for: id)
        guard url.scheme?.lowercased() != scheme || parts.host != id || parts.percentEncodedPath.isEmpty
                || parts.user != nil || parts.password != nil || parts.port != nil else { return url }
        parts.scheme = scheme
        parts.host = id
        parts.user = nil
        parts.password = nil
        parts.port = nil
        if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
        return parts.url ?? url
    }

    // MARK: Removing

    /// What an extension's own pages kept in a store, localStorage and IndexedDB at either address, removed with it,
    /// as Chrome does. WebKit lists no records for extension addresses, so its data is first moved to an https
    /// address that's no site's (`.invalid` never resolves), then removed as a site's is. Nothing else's is touched.
    static func removeWebsiteData(of id: String, in store: WKWebsiteDataStore) async {
        let id = id.lowercased()
        guard ExtensionStore.isExtensionID(id) else { return }
        guard store.responds(to: renameSelector), let method = class_getInstanceMethod(type(of: store), renameSelector) else {
            ExtensionLog.write("couldn't remove what \(id)'s pages stored: this WebKit can't move it")
            return
        }
        typealias Rename = @convention(c) (AnyObject, Selector, NSURL, NSURL, NSSet, @escaping @convention(block) () -> Void) -> Void
        let rename = unsafeBitCast(method_getImplementation(method), to: Rename.self)
        let types: NSSet = [WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeIndexedDBDatabases]
        let parked = parkingHost(for: id)
        for scheme in [webKit, chrome] {
            guard let from = URL(string: "\(scheme)://\(id)"), let to = URL(string: "https://\(scheme).\(parked)") else { continue }
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                rename(store, renameSelector, from as NSURL, to as NSURL, types) { done.resume() }
            }
        }
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        let mine = records.filter { isParked($0, for: id) }
        if !mine.isEmpty { await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: mine) }
    }

    /// _renameOrigin:to:forDataOfTypes:completionHandler:, which moves an origin's storage in the network process.
    private static let renameSelector = NSSelectorFromString("_renameOrigin:to:forDataOfTypes:completionHandler:")

    /// The address an extension's data is moved to for removing it, never a real site's.
    static func parkingHost(for id: String) -> String { "\(id.lowercased()).invalid" }

    /// A record of an extension's moved data: named by its parking host, or by a name WebKit gives it.
    static func isParked(_ record: WKWebsiteDataRecord, for id: String) -> Bool {
        let host = parkingHost(for: id)
        let name = record.displayName.lowercased()
        return name == host || name.hasSuffix("." + host)
    }
}
