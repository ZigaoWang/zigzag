import Foundation
import Testing
@testable import Zigzag

/// The toast after a permission is allowed (#545): one line saying where it can be changed, its symbol naming the
/// permission.
@MainActor
@Suite(.serialized)
struct PermissionToastTests {
    @Test func aRememberedAnswerSaysItCanBeChanged() {
        #expect(PermissionToast.line(remembered: true) == "Allowed. You can change this in Site Controls.")
    }

    @Test func aPageOnlyAnswerSaysItCanBeChanged() {
        #expect(PermissionToast.line(remembered: false) == "Allowed for this page. You can change this in Site Controls.")
    }

    @Test func everyLivePermissionHasASymbol() {
        #expect(PermissionToast.symbol("camera") == "video.fill")
        #expect(PermissionToast.symbol("microphone") == "mic.fill")
        #expect(PermissionToast.symbol(PermissionSubject.location) == "location.fill")
        #expect(PermissionToast.symbol(PermissionSubject.notifications) == "bell.fill")
        #expect(PermissionToast.symbol(PermissionSubject.screen) != nil)
        // Nothing to say for the rest.
        #expect(PermissionToast.symbol("popups") == nil)
        #expect(PermissionToast.symbol("apps") == nil)
    }
}
