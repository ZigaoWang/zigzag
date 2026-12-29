import AppKit
import WebKit

/// What Chrome and Firefox say of a tab that WebKit doesn't: whether it's asleep (`discarded`) and when it was last
/// used (`lastAccessed`); `tabs.discard`; and Firefox's `sessions.setTabValue`, a value an extension keeps with a tab
/// (#1043). An extension with the `tabs` permission is also told a tab's address and title on sites it can't reach, as in
/// both; WebKit leaves them empty. WebKit names a tab by an ID only the extension's own tabs API knows, so each call carries what that API
/// says of the tabs, and they're found by it.
@available(macOS 15.4, *)
@MainActor
final class BridgeTabState: BridgeNamespace {
    static let name = "tabState"
    static let permission = ""
    /// The extensions it answers: one profile's.
    weak var host: ExtensionHost?
    /// The profile's extension settings, kept so a write never needs the host.
    private let installs: ExtensionInstalls
    /// Values per extension, read from disk once.
    private var kept: [String: Values] = [:]
    /// The values of private windows' tabs: never on disk.
    private var keptPrivately: [String: Values] = [:]
    private static let disk = DispatchQueue(label: "app.zigzag.tab-values", qos: .utility)

    init(host: ExtensionHost) {
        self.host = host
        installs = host.installs
    }

    /// One tab as the extension's tabs API says it is.
    nonisolated struct Hint: Equatable {
        let window: Int
        let index: Int
        /// Nil for a tab whose address the extension isn't told.
        let url: String?
        let active: Bool
        let pinned: Bool

        init(window: Int, index: Int, url: String?, active: Bool, pinned: Bool) {
            self.window = window
            self.index = index
            self.url = url
            self.active = active
            self.pinned = pinned
        }

        init?(_ value: Any) {
            guard let value = value as? [String: Any], let window = (value["window"] as? NSNumber)?.intValue,
                  let index = (value["index"] as? NSNumber)?.intValue, index >= 0 else { return nil }
            self.init(window: window, index: index, url: (value["url"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                      active: value["active"] as? Bool ?? false, pinned: value["pinned"] as? Bool ?? false)
        }
    }

    /// One of the tabs an extension sees, as a hint is matched against it.
    nonisolated struct Seen {
        let url: String?
        let active: Bool
        let pinned: Bool
    }

    /// A window's left edge and size, as the extension's windows API says them.
    nonisolated struct Outline: Equatable {
        let left: Double, width: Double, height: Double

        init(left: Double, width: Double, height: Double) {
            self.left = left
            self.width = width
            self.height = height
        }

        init?(_ value: Any?) {
            guard let value = value as? [String: Any], let left = (value["left"] as? NSNumber)?.doubleValue,
                  let width = (value["width"] as? NSNumber)?.doubleValue, let height = (value["height"] as? NSNumber)?.doubleValue else { return nil }
            self.init(left: left, width: width, height: height)
        }

        func matches(_ other: Outline) -> Bool {
            abs(left - other.left) < 1.5 && abs(width - other.width) < 1.5 && abs(height - other.height) < 1.5
        }
    }

    /// Where each hint's tab is among the windows the extension sees (each a list of its tabs): hints of one window
    /// belong to the one window whose tabs read so at those places. Of several that do, the one of that window's
    /// outline (`said`, by its ID) among `outlines`. Nil where none or more than one is left.
    nonisolated static func places(of hints: [Hint?], in windows: [[Seen]], said: [Int: Outline] = [:],
                                   outlines: [Outline?] = []) -> [(window: Int, index: Int)?] {
        func fits(_ hint: Hint, _ tabs: [Seen]) -> Bool {
            guard tabs.indices.contains(hint.index) else { return false }
            let tab = tabs[hint.index]
            return tab.active == hint.active && tab.pinned == hint.pinned && (hint.url == nil || tab.url == nil || hint.url == tab.url)
        }
        var found: [Int: Int] = [:]
        for (window, hints) in Dictionary(grouping: hints.compactMap { $0 }, by: \.window) {
            var candidates = windows.indices.filter { w in hints.allSatisfy { fits($0, windows[w]) } }
            if candidates.count > 1, let outline = said[window] {
                candidates.removeAll { !outlines.indices.contains($0) || outlines[$0]?.matches(outline) != true }
            }
            if candidates.count == 1 { found[window] = candidates[0] }
        }
        return hints.map { hint in hint.flatMap { hint in found[hint.window].map { ($0, hint.index) } } }
    }

    func call(_ fn: String, args: [Any], extensionID: String) async throws -> Any? {
        guard let context = try liveHost().context(for: extensionID) else { throw BridgeError.gone }
        let hints = (args.first as? [Any] ?? []).map(Hint.init)
        // Beside the tabs, for a call of the extension's with several windows open: each window's outline, by its ID.
        let outlines = (args.count > 1 ? args[1] as? [String: Any] : nil) ?? [:]
        let said = Dictionary(outlines.compactMap { id, outline in Int(id).flatMap { id in Outline(outline).map { (id, $0) } } }, uniquingKeysWith: { a, _ in a })
        let tabs = tabs(hints, said: said, for: context)
        if fn == "facts" { return tabs.map { tab -> Any in tab.map { facts($0, for: context) } ?? NSNull() as Any } }
        // The rest of the call's own: `at`, then what it's about.
        let args = [args.first ?? []] + args.dropFirst(2)
        // The others are about one of the tabs, the rest of its window there to know it by.
        guard let at = (args.dropFirst().first as? NSNumber)?.intValue, tabs.indices.contains(at), let tab = tabs[at] else {
            throw BridgeError("Cannot find the tab for this request.")
        }
        switch fn {
        case "setAutoDiscardable":
            guard let value = args.dropFirst(2).first as? Bool else { throw BridgeError("autoDiscardable must be a boolean.") }
            guard tab.autoDiscardable != value else { return false }
            tab.autoDiscardable = value
            return true
        case "discard":
            return await discard(tab, automatic: args.dropFirst(2).first as? Bool ?? false)
        case "getValue", "setValue", "removeValue":
            guard ExtensionBridge.allows(BridgeSessions.permission, for: context) else { throw BridgeError("sessions needs the “sessions” permission") }
            guard args.count > 2, let key = args[2] as? String else { throw BridgeError("The key must be a string.") }
            var values = values(of: extensionID, isPrivate: tab.isPrivate)
            if fn == "getValue" { return values[tab.id, key].map { ["value": $0] } }
            try values.set(fn == "setValue" ? args.dropFirst(3).first ?? NSNull() : nil, for: key, of: tab.id)
            save(values, of: extensionID, isPrivate: tab.isPrivate)
            return nil
        default:
            throw BridgeError.unsupported(Self.name, fn)
        }
    }

    /// The tabs the hints name, nil where one isn't clear or isn't a browser tab.
    private func tabs(_ hints: [Hint?], said: [Int: Outline], for context: WKWebExtensionContext) -> [Tab?] {
        guard let host, let controller = context.webExtensionController else { return hints.map { _ in nil } }
        let windows = host.webExtensionController(controller, openWindowsFor: context)
        let lists = windows.map { window -> [any WKWebExtensionTab] in
            (window.isPrivate?(for: context) ?? false) && !context.hasAccessToPrivateData ? [] : window.tabs?(for: context) ?? []
        }
        let readsAll = context.hasPermission(.tabs)
        let seen = zip(windows, lists).map { window, tabs in
            let active = window.activeTab?(for: context)
            return tabs.map { tab in
                Seen(url: tab.url?(for: context).flatMap { readsAll || context.hasAccess(to: $0, in: tab) ? $0.absoluteString : nil },
                     active: active.map { $0 === tab } ?? tab.isSelected?(for: context) ?? false, pinned: tab.isPinned?(for: context) ?? false)
            }
        }
        let outlines = windows.map { window -> Outline? in
            guard let frame = window.frame?(for: context), !frame.isNull else { return nil }
            return Outline(left: frame.minX, width: frame.width, height: frame.height)
        }
        return Self.places(of: hints, in: seen, said: said, outlines: outlines).map { place in place.flatMap { lists[$0.window][$0.index] as? Tab } }
    }

    /// Chrome's `discarded` and `lastAccessed`: now for a tab on screen, else when you last left it. With the `tabs`
    /// permission, a web page's address and title too, except on a site where extensions are off.
    private func facts(_ tab: Tab, for context: WKWebExtensionContext) -> [String: Any] {
        let shown = tab.webView?.window != nil
        var facts: [String: Any] = ["discarded": Self.isDiscarded(tab), "autoDiscardable": tab.autoDiscardable,
                                    "lastAccessed": ((shown ? Date() : tab.lastActivated).timeIntervalSince1970 * 1000).rounded()]
        if let url = (tab as any WKWebExtensionTab).url?(for: context), ["http", "https"].contains(url.scheme?.lowercased()),
           context.hasPermission(.tabs),
           BridgeTabCapture.siteAllows(url, offSites: host?.profile.map(ExtensionStore.extensionsOffSitesInEffect(in:)) ?? SiteCompatibility.sites,
                                       hasAccess: true, allSites: false) {
            facts["url"] = url.absoluteString
            facts["title"] = tab.title
        }
        return facts
    }

    /// Asleep, or back from a relaunch and not loaded yet. A blank tab has no page to come back.
    private static func isDiscarded(_ tab: Tab) -> Bool { tab.isSuspended && tab.url != nil }

    // MARK: Discarding

    /// Longest a discard waits for the page to say what it holds, and then for its last picture.
    static let discardWait: TimeInterval = 5

    /// A page can change while WebKit collects its state and snapshot. Only a discard by ID
    /// may override autoDiscardable. Neither kind should interrupt a tab used in the meantime.
    static func discardEligibility(for tab: Tab, automatic: Bool) -> (Tab) -> Bool {
        let seen = tab.lastSeen, commit = tab.documentCommits, url = tab.url, profile = tab.profile.id
        return { page in
            page.lastSeen == seen && page.documentCommits == commit && page.url == url && page.profile.id == profile
                && (!automatic || page.autoDiscardable) && !page.notifiesUser && !KeepAwake.isOn(for: page.url)
        }
    }

    private func discard(_ tab: Tab, automatic: Bool) async -> Bool {
        if Self.isDiscarded(tab) { return true }
        let eligible = Self.discardEligibility(for: tab, automatic: automatic)
        guard !Task.isCancelled, TabManager.mayStillSleep(tab), tab.staysAwake == nil, !tab.isInUse, eligible(tab) else { return false }
        let end = ContinuousClock.now.advanced(by: .seconds(Self.discardWait))
        // A late snapshot must not put a tab to sleep after we reported failure.
        var pending = true
        defer { pending = false }
        tab.suspend(because: TabSleep.extensionReason, chosen: false, refused: { _ in pending = false }, stillEligible: { page in
            pending = pending && ContinuousClock.now < end && eligible(page)
            return pending
        })
        while pending, !tab.isSuspended, ContinuousClock.now < end {
            do { try await Task.sleep(for: .milliseconds(30)) } catch { return false }
        }
        return Self.isDiscarded(tab)
    }

    // MARK: Values

    /// An extension's values, by tab: the latest tabs given one last, the oldest dropped past `maxTabs`.
    struct Values {
        static let maxTabs = 1000
        /// The most one tab's values take, as JSON.
        static let maxBytes = 64 * 1024
        private(set) var tabs: [(id: UUID, values: [String: Any])] = []

        init() {}

        init(_ data: Data) {
            guard let saved = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
            tabs = saved.compactMap { entry in
                guard let id = (entry["tab"] as? String).flatMap(UUID.init(uuidString:)), let values = entry["values"] as? [String: Any] else { return nil }
                return (id, values)
            }
        }

        var data: Data? {
            try? JSONSerialization.data(withJSONObject: tabs.map { ["tab": $0.id.uuidString, "values": $0.values] as [String: Any] })
        }

        subscript(id: UUID, key: String) -> Any? { tabs.first { $0.id == id }?.values[key] }

        /// Nil takes the value away.
        mutating func set(_ value: Any?, for key: String, of id: UUID) throws {
            var values = tabs.first { $0.id == id }?.values ?? [:]
            values[key] = value
            guard let data = try? JSONSerialization.data(withJSONObject: values), data.count <= Self.maxBytes else {
                throw BridgeError("The value is too large to keep with the tab.")
            }
            tabs.removeAll { $0.id == id }
            if !values.isEmpty { tabs.append((id, values)) }
            if tabs.count > Self.maxTabs { tabs.removeFirst(tabs.count - Self.maxTabs) }
        }
    }

    private func file(for extensionID: String) -> URL {
        installs.folder(for: extensionID).appendingPathComponent("TabValues.json")
    }

    private func values(of extensionID: String, isPrivate: Bool) -> Values {
        if isPrivate { return keptPrivately[extensionID] ?? Values() }
        if let values = kept[extensionID] { return values }
        let file = file(for: extensionID)
        // After any write still on its way.
        let values = Self.disk.sync { try? Data(contentsOf: file) }.map(Values.init) ?? Values()
        kept[extensionID] = values
        return values
    }

    private func save(_ values: Values, of extensionID: String, isPrivate: Bool) {
        guard !isPrivate else { keptPrivately[extensionID] = values; return }
        kept[extensionID] = values
        guard let data = values.data else { return }
        let folder = installs.folder(for: extensionID), file = file(for: extensionID)
        Self.disk.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    /// Turned off or removed: a write under way ends before its folder can go.
    func release(_ extensionID: String) {
        Self.disk.sync {}
        kept[extensionID] = nil
        keptPrivately[extensionID] = nil
    }

    func shutDown() {
        Self.disk.sync {}
        kept = [:]
        keptPrivately = [:]
        host = nil
    }
}
