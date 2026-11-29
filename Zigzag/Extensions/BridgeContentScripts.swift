import Foundation
import WebKit

/// Firefox's contentScripts.register for Firefox packages, run in their own world or MAIN, kept in memory only (#629).
@available(macOS 15.4, *)
@MainActor
final class BridgeContentScripts: BridgeNamespace {
    static let name = "contentScripts"
    /// Host access limits it, as in Firefox.
    static let permission = ""
    unowned let host: ExtensionHost
    init(host: ExtensionHost) { self.host = host }

    struct Registration {
        let id: String
        /// The page that registered it.
        let session: String
        let background: Bool
        let options: [String: Any]
    }
    private(set) var registrations: [String: [Registration]] = [:]
    /// uBlock Origin keeps about 150 sites, two scripts each.
    static let limit = 1_000

    func call(_ fn: String, args: [Any], extensionID: String) async throws -> Any? {
        guard ExtensionStore.kind(of: extensionID) == .firefox else { throw BridgeError.unsupported(Self.name, fn) }
        switch fn {
        case "register":
            let options = args.object(0), session = args.string(1) ?? "", background = (args.count > 2 ? args[2] as? Bool : nil) ?? false
            try Self.check(options)
            let id = UUID().uuidString
            add(Registration(id: id, session: session, background: background, options: options), for: extensionID)
            return id
        case "unregister":
            let id = args.string(0) ?? ""
            change(extensionID) { $0.removeAll { $0.id == id } }
            return nil
        case "started":
            // A new background drops an earlier one's.
            let session = args.string(0) ?? ""
            change(extensionID) { $0.removeAll { $0.background && $0.session != session } }
            return nil
        case "forget":
            let session = args.string(0) ?? ""
            change(extensionID) { $0.removeAll { $0.session == session } }
            return nil
        default:
            throw BridgeError.unsupported(Self.name, fn)
        }
    }

    func release(_ extensionID: String) {
        change(extensionID) { $0.removeAll() }
    }

    /// Adds one, dropping a background's registrations from before it started.
    func add(_ registration: Registration, for extensionID: String) {
        change(extensionID) { list in
            if registration.background { list.removeAll { $0.background && $0.session != registration.session } }
            if list.count >= Self.limit { list.removeFirst(list.count - Self.limit + 1) }
            list.append(registration)
        }
    }

    private func change(_ extensionID: String, _ body: (inout [Registration]) -> Void) {
        var list = registrations[extensionID] ?? []
        let before = list.map(\.id)
        body(&list)
        registrations[extensionID] = list.isEmpty ? nil : list
        if list.map(\.id) != before { host.bridge.userScripts.refresh() }
    }

    /// Firefox's checks on contentScriptOptions, in its words.
    static func check(_ options: [String: Any]) throws {
        let call = "Invalid call to contentScripts.register()."
        guard let matches = options["matches"] as? [String], !matches.isEmpty else { throw BridgeError("\(call) Property \"matches\" is required.") }
        for key in ["excludeMatches", "includeGlobs", "excludeGlobs"] where options[key] != nil && !(options[key] is [String]) {
            throw BridgeError("\(call) Property \"\(key)\" must be an array of strings.")
        }
        for key in ["js", "css"] {
            guard let value = options[key] else { continue }
            guard let sources = value as? [[String: Any]] else { throw BridgeError("\(call) Property \"\(key)\" must be an array.") }
            for source in sources where (source["code"] is String) == (source["file"] is String) {
                throw BridgeError("\(call) Each \"\(key)\" entry must have exactly one of \"code\" or \"file\".")
            }
        }
        if let world = options["world"], world as? String != "MAIN", world as? String != "ISOLATED" {
            throw BridgeError("\(call) Property \"world\" must be \"ISOLATED\" or \"MAIN\".")
        }
    }

    /// CSS as an adopted sheet, so nothing is added to the page's DOM.
    static func styleCode(_ css: String) -> String {
        "(() => { try { const sheet = new CSSStyleSheet(); sheet.replaceSync(\(BridgeUserScripts.jsonString(css))); "
            + "document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]; } catch (e) {} })();"
    }
}
