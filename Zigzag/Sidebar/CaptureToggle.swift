import WebKit

/// The address bar's camera and microphone buttons (#557): a device the page is using shows one, and a click silences
/// it without ending the stream. Stop, in its right-click menu, or a kept Block (`LivePermissions`) ends it.
enum CaptureToggle {
    /// Whether the button shows for this device: in use, muted included.
    static func shows(_ state: WKMediaCaptureState) -> Bool {
        state != .none
    }

    static func isMuted(_ state: WKMediaCaptureState) -> Bool {
        state == .muted
    }
}
