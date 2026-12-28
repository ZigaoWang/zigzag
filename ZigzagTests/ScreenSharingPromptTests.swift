import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Screen sharing (#211): the question offers a window or a screen, as Safari does, and each answer is the number
/// WebKit's `WKDisplayCapturePermissionDecision` takes (Deny 0, ScreenPrompt 1, WindowPrompt 2).
@MainActor
@Suite(.serialized)
struct ScreenSharingPromptTests {
    private func withPermissionsDefaults<T>(_ body: () async throws -> T) async throws -> T {
        try await withIsolatedSitePermissions {
            let suite = "ScreenSharingPromptTests-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let before = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = before
                defaults.removeScratchSuite(suite)
            }
            return try await body()
        }
    }

    private func withWindow(isPrivate: Bool = false,
                            url: URL = URL(string: "https://share.example/page")!,
                            _ body: (BrowserWindowController, Tab) async throws -> Void) async throws {
        let (controller, done) = BookmarkStoreTests.window(isPrivate: isPrivate)
        defer { done() }
        WindowManager.shared.debugController = controller
        defer { WindowManager.shared.debugController = nil }
        let space = Library.shared.spaces[0].id
        let tab = Tab(url: url, title: "Share", spaceID: space)
        if isPrivate { tab.privateStore = WKWebsiteDataStore.nonPersistent() }
        controller.tabManager.adopt([tab], in: space)
        controller.tabManager.select(tab)
        try await body(controller, tab)
    }

    @Test func answersAreWebKitsDecisions() {
        #expect(DisplayCaptureChoice.deny.rawValue == 0)
        #expect(DisplayCaptureChoice.screen.rawValue == 1)
        #expect(DisplayCaptureChoice.window.rawValue == 2)
    }

    @Test func promptAnswersMapToChoices() {
        // The filled answer shares a window; the one beside it, a screen.
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "allow", remember: false)) == .window)
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "screen", remember: false)) == .screen)
        // Don't Allow, and putting it off (Esc, ×, a click elsewhere, the tab moving on), are no.
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "deny", remember: false)) == .deny)
        #expect(DisplayCaptureChoice(nil) == .deny)
        // Unknown actions (an older "always", malformed values) are deny.
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "always", remember: true)) == .deny)
    }

    @Test func promptOffersWindowScreenAndNo() {
        #expect(DisplayCaptureChoice.window.buttonTitle == "Share Window…")
        #expect(DisplayCaptureChoice.screen.buttonTitle == "Share Screen…")
        #expect(DisplayCaptureChoice.deny.buttonTitle == "Don’t Allow")
        #expect(DisplayCaptureChoice.title == "Share your screen")
    }

    @Test func tabAnswersWebKitsQuestion() {
        // A near miss in the selector and WebKit would show its own picker without asking.
        let selector = NSSelectorFromString("_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:")
        #expect(Tab.instancesRespond(to: selector))
    }

    @Test func aOneDayScreenAnswerKeepsItsChosenAction() async throws {
        try await withPermissionsDefaults {
            let origin = "https://screen-one-day.example"
            #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "screen", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.screen, origin: origin, tab: nil,
                                                   isPrivate: false, profile: Profile.defaultID))
            #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: Profile.defaultID)?.action == "screen")
            #expect(SitePermissions.action(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "screen", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.screen, origin: "https://screen-private.example", tab: nil,
                                                   isPrivate: true, profile: Profile.defaultID))
            #expect(SitePermissions.temporaryGrant(for: .screen, origin: "https://screen-private.example", profile: Profile.defaultID) == nil)
            #expect(DisplayCaptureChoice(PermissionAnswer(action: "screen", remember: false, scope: .oneDay)) == .screen)
            #expect(DisplayCaptureChoice(PermissionAnswer(action: "allow", remember: false, scope: .oneDay)) == .window)
        }
    }

    @Test func blockingScreenSharingWhileTheQuestionIsOpenStopsTheRequest() async throws {
        try await withPermissionsDefaults {
            try await withWindow { controller, tab in
                let origin = "https://share.example"
                let task = Task { @MainActor in
                    await SitePermissions.debugRequestDisplayCapture(frame: origin, page: origin, window: controller.window,
                                                                    tab: tab, profile: Profile.defaultID, allowDelay: 0)
                }
                #expect(await promptWaitForShowing(in: controller))
                #expect(PermissionPrompt.debugSelectScope(.oneDay, in: controller))
                SitePermissions.setRowChoice(.block, for: .screen, origin: origin, profile: Profile.defaultID)
                #expect(PermissionPrompt.debugPress("Share Screen…", in: controller)?.scope == .oneDay)
                #expect(await task.value == .deny)
                #expect(tab.permissionAnswers.action(key: origin, kind: PermissionSubject.screen) == nil)
                #expect(SitePermissions.rowChoice(.screen, origin: origin, profile: Profile.defaultID) == .block)
            }
        }
    }

    @Test func aOneDayScreenRequestPathKeepsScopeAndAction() async throws {
        try await withPermissionsDefaults {
            try await withWindow { controller, tab in
                let origin = "https://share.example"
                let task = Task { @MainActor in
                    await SitePermissions.debugRequestDisplayCapture(frame: origin, page: origin, window: controller.window,
                                                                    tab: tab, isPrivate: false,
                                                                    profile: Profile.defaultID, allowDelay: 0)
                }
                #expect(await promptWaitForShowing(in: controller))
                #expect(!PermissionPrompt.debugScopeHidden(in: controller))
                #expect(PermissionPrompt.debugSelectedScope(in: controller) == .page)
                #expect(PermissionPrompt.debugSelectScope(.oneDay, in: controller))
                try await Task.sleep(for: .milliseconds(10))
                let pressed = PermissionPrompt.debugPress("Share Screen…", in: controller)
                #expect(pressed?.scope == .oneDay)
                #expect(pressed?.remember == false)
                #expect(await task.value == .screen)
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: Profile.defaultID)?.action == "screen")
                #expect(SitePermissions.action(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == nil)
                #expect(tab.permissionAnswers.action(key: origin, kind: PermissionSubject.screen) == nil)
            }

            let privateOrigin = "https://private-share.example"
            try await withWindow(url: URL(string: privateOrigin + "/page")!) { controller, tab in
                let privateTask = Task { @MainActor in
                    await SitePermissions.debugRequestDisplayCapture(frame: privateOrigin, page: privateOrigin, window: controller.window,
                                                                     tab: tab, isPrivate: true,
                                                                     profile: Profile.defaultID, allowDelay: 0)
                }
                // The controller is not a private window, so the request being private still forces the page scope.
                #expect(await promptWaitForShowing(in: controller))
                #expect(PermissionPrompt.debugSelectedScope(in: controller) == .page)
                try await Task.sleep(for: .milliseconds(10))
                let privatePressed = PermissionPrompt.debugPress("Share Window…", in: controller)
                #expect(privatePressed?.scope == .page)
                #expect(privatePressed?.remember == false)
                await privateTask.value
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: privateOrigin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.action(PermissionSubject.screen, origin: privateOrigin, profile: Profile.defaultID) == nil)
            }
        }
    }

    @Test func aUnrememberableScreenRequestClampsToPageOnly() async throws {
        try await withPermissionsDefaults {
            let frame = "https://share.example", page = "https://page.example"
            try await withWindow(url: URL(string: page + "/page")!) { controller, tab in
                let key = "\(page)|embed:\(frame)"
                let task = Task { @MainActor in
                    await SitePermissions.debugRequestDisplayCapture(frame: frame, page: page, window: controller.window,
                                                                    tab: tab, isPrivate: false,
                                                                    profile: Profile.defaultID, allowDelay: 0)
                }
                #expect(await promptWaitForShowing(in: controller))
                #expect(PermissionPrompt.debugScopeHidden(in: controller))
                #expect(!PermissionPrompt.debugRememberVisible(in: controller))
                try await Task.sleep(for: .milliseconds(10))
                let pressed = PermissionPrompt.debugPress("Share Window…", in: controller)
                #expect(pressed?.scope == .page)
                #expect(pressed?.remember == false)
                #expect(await task.value == .window)
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: page, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.action(PermissionSubject.screen, origin: key, profile: Profile.defaultID) == nil)
                #expect(tab.permissionAnswers.action(key: key, kind: PermissionSubject.screen) == "allow")
            }
        }
    }

    @Test func aHeadlessScreenRequestIgnoresTemporaryGrant() async throws {
        try await withPermissionsDefaults {
            let library = Library.shared
            let space = library.headlessSpace()
            let profile = try #require(library.directory.headless)
            defer {
                _ = library.removeProfile(profile.id)
                library.finishedRemovingProfile(profile.id)
            }
            let origin = "https://headless-screen.example"
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let defaults = SitePermissions.defaults
            defaults.set(["\(origin)|screen": ["action": "allow", "expiresAt": start.addingTimeInterval(3600).timeIntervalSince1970]],
                         forKey: ProfileKey.sitePermissionTemporary.name(in: profile.id))
            #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: profile.id) == nil)
            #expect(SitePermissions.choice(.screen, origin: origin, profile: profile.id) == .ask)
            #expect(SitePermissions.rowChoice(.screen, origin: origin, profile: profile.id) == .ask)

            let manager = TabManager(spaceID: space.id)
            defer { manager.invalidate() }
            let tab = Tab(url: URL(string: origin), title: "Headless", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
            #expect(tab.profile.getsYourData == false)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { controller.window?.close() }
            WindowManager.shared.debugController = controller
            defer { WindowManager.shared.debugController = nil }

            let task = Task { @MainActor in
                await SitePermissions.debugRequestDisplayCapture(frame: origin, page: origin, window: controller.window,
                                                                tab: tab, isPrivate: false,
                                                                profile: profile.id, allowDelay: 0)
            }
            #expect(await promptWaitForShowing(in: controller))
            try await Task.sleep(for: .milliseconds(10))
            let pressed = PermissionPrompt.debugPress("Don’t Allow", in: controller)
            #expect(pressed?.action == "deny")
            #expect(await task.value == .deny)
            #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: profile.id) == nil)
            #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "screen", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.screen, origin: "https://headless-screen-fallback.example",
                                                   tab: tab, isPrivate: false, profile: profile.id))
            #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: profile.id))?["https://headless-screen-fallback.example|screen"] == nil)
        }
    }
}
