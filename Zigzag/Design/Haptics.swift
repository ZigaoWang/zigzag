import AppKit
import AudioToolbox
import os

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

/// The Mac's alert sound, as `NSSound.beep()` plays it, but never on the main thread: macOS plays it through
/// coreaudiod, which may not answer (#664). While one hasn't come back, more are skipped.
nonisolated enum AlertSound {
    typealias Play = @Sendable () -> Void
    private static let queue = DispatchQueue(label: "app.zigzag.alert-sound", qos: .userInitiated)
    private static let state = OSAllocatedUnfairLock(initialState: (playing: false, play: Play?.none))

    /// Plays the user's alert sound, flashing the screen instead where they chose that. Silent in tests.
    static let system: Play = {
        let quiet = NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !quiet else { return }
        AudioServicesPlayAlertSound(kSystemSoundID_UserPreferredAlert)
    }

    /// What plays it; tests give their own, nil puts the Mac's back.
    static func use(_ play: Play?) { state.withLock { $0.play = play } }

    /// False when the last one is still playing, so this one is skipped.
    @discardableResult
    static func beep() -> Bool {
        guard let play = state.withLock({ s -> Play? in
            guard !s.playing else { return nil }
            s.playing = true
            return s.play ?? system
        }) else { return false }
        queue.async {
            play()
            state.withLock { $0.playing = false }
        }
        return true
    }
}
