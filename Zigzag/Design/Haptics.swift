import AppKit

/// The trackpad's small taps, used sparingly: only when something being dragged snaps onto a place it can land,
/// the way Finder and Keynote do. Nothing taps for ordinary movement.
enum Haptics {
    /// Tests drive drags and swipes on a real Mac; they must never tap the person's trackpad.
    static let isQuiet = NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static func snap() {
        guard !isQuiet else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// A finger's hold lifted something to drag.
    static func lift() {
        guard !isQuiet else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}
