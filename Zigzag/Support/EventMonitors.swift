import AppKit

/// Zigzag's local event monitors, counted by the file that added each, for Help › Report a Problem (#993).
@MainActor
enum EventMonitors {
    private static var owners: [ObjectIdentifier: String] = [:]

    /// `NSEvent.addLocalMonitorForEvents`, noted under `owner` until `remove`.
    static func add(matching mask: NSEvent.EventTypeMask, owner: String = #fileID,
                    handler: @escaping (NSEvent) -> NSEvent?) -> Any? {
        let token = NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler)
        if let token { owners[ObjectIdentifier(token as AnyObject)] = name(owner) }
        return token
    }

    /// `NSEvent.removeMonitor`, for any monitor, noted or not.
    static func remove(_ token: Any) {
        owners[ObjectIdentifier(token as AnyObject)] = nil
        NSEvent.removeMonitor(token)
    }

    /// How many are installed now, by owner.
    static var counts: [String: Int] { owners.values.reduce(into: [:]) { $0[$1, default: 0] += 1 } }

    /// "Zigzag/Window/FindBar.swift" → "FindBar".
    nonisolated static func name(_ fileID: String) -> String {
        let file = fileID.split(separator: "/").last.map(String.init) ?? fileID
        return file.hasSuffix(".swift") ? String(file.dropLast(6)) : file
    }
}
