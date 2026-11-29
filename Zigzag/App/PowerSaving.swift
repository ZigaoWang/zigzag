import Foundation

/// Whether to go easy on energy: Low Power Mode. Clear glass gives way to frosted meanwhile, and comes back when it's
/// turned off. On battery alone the glass stays clear, as macOS's own see-through sidebars do. `changed` fires when
/// Low Power Mode changes.
@MainActor
enum PowerSaving {
    nonisolated static let changed = Notification.Name("PowerSavingChanged")

    #if DEBUG
    /// A test copy started with `ZIGZAG_IGNORE_POWER=1` keeps clear glass in Low Power Mode.
    static var isOn: Bool { ProcessInfo.processInfo.environment["ZIGZAG_IGNORE_POWER"] == "1" ? false : lowPowerMode }
    #else
    static var isOn: Bool { lowPowerMode }
    #endif

    /// Whether Low Power Mode is on.
    static var lowPowerMode: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    private static var started = false

    /// Starts watching Low Power Mode.
    static func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }
}
