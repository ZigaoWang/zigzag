import AppKit
import Foundation
import Security
import Testing
import WebKit
@testable import Zigzag

/// Site Controls (#174): a permission's Ask, Allow or Block, its row only once the site asked; the zoom stepper; the
/// certificate chain read from a trust; and which of This Site's rows show where.
@MainActor
@Suite(.serialized)
struct SiteControlsPermissionTests {
    private let site = "https://meet.example.com"

    private func withDefaults(_ body: () throws -> Void) throws {
        let suite = "zigzag-site-controls-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        SitePermissions.forgetAsked()
        defer {
            SitePermissions.defaults = before
            SitePermissions.forgetAsked()
            defaults.removeScratchSuite(suite)
        }
        try body()
    }

    @Test func choiceFromTheAnswersKept() {
        #expect(PermissionChoice(answers: []) == .ask)
        #expect(PermissionChoice(answers: [true, true]) == .allow)
        #expect(PermissionChoice(answers: [false]) == .block)
        // One no among yeses: blocked, as a camera allowed with the microphone blocked can't take a call.
        #expect(PermissionChoice(answers: [true, false]) == .block)
        #expect(PermissionChoice.ask.allowed == nil)
        #expect(PermissionChoice.allow.allowed == true)
        #expect(PermissionChoice.block.allowed == false)
    }

    /// Screen sharing now follows the common rule: a kept no blocks the site, "this time" keeps asking.
    @Test func aScreenSharingNoCanBeKeptForTheSite() throws {
        try withDefaults {
            #expect(SitePermissions.choice(.screen, origin: site, profile: Profile.defaultID) == .ask)
            #expect(DisplayCaptureChoice(action: SitePermissions.action(PermissionSubject.screen, origin: site, profile: Profile.defaultID)) == nil)

            // "Always" with Don't Allow blocks the site, read back as no next time.
            let always = SitePermissions.rememberAnswer(
                PermissionAnswer(action: DisplayCaptureChoice.deny.action, remember: true),
                subject: PermissionSubject.screen, origin: site, tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(!always)
            #expect(SitePermissions.choice(.screen, origin: site, profile: Profile.defaultID) == .block)
            #expect(DisplayCaptureChoice(action: SitePermissions.action(PermissionSubject.screen, origin: site, profile: Profile.defaultID)) == .deny)

            // A stale prompt cannot override the block. Only resetting the site lets it ask again.
            let stale = SitePermissions.rememberAnswer(PermissionAnswer(action: DisplayCaptureChoice.window.action, remember: true),
                                                       subject: PermissionSubject.screen, origin: site, tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(!stale)
            #expect(SitePermissions.choice(.screen, origin: site, profile: Profile.defaultID) == .block)
            SitePermissions.setChoice(.ask, for: .screen, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.choice(.screen, origin: site, profile: Profile.defaultID) == .ask)

            // A kept yes is Share Window… (the default button); Share Screen… is kept separately.
            SitePermissions.rememberAnswer(PermissionAnswer(action: DisplayCaptureChoice.window.action, remember: true),
                                           subject: PermissionSubject.screen, origin: site, tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.choice(.screen, origin: site, profile: Profile.defaultID) == .allow)
            #expect(DisplayCaptureChoice(action: SitePermissions.action(PermissionSubject.screen, origin: site, profile: Profile.defaultID)) == .window)
            #expect(DisplayCaptureChoice(action: DisplayCaptureChoice.screen.action) == .screen)
        }
    }

    @Test func noRowUntilTheSiteAsks() throws {
        try withDefaults {
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID).isEmpty)
            SitePermissions.noteAsked(.location, origin: site, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.location])
            // Asked and not answered: Ask.
            #expect(SitePermissions.choice(.location, origin: site, profile: Profile.defaultID) == .ask)
            // Another origin on the same host has its own.
            #expect(SitePermissions.shown(origin: "http://meet.example.com", isPrivate: false, profile: Profile.defaultID).isEmpty)
        }
    }

    @Test func aPrivateWindowNotesNothing() throws {
        try withDefaults {
            SitePermissions.noteAsked(.camera, origin: site, isPrivate: true, profile: Profile.defaultID)
            SitePermissions.noteAsked(.microphone, origin: site, isPrivate: true, profile: Profile.defaultID)
            SitePermissions.noteAsked(.location, origin: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID).isEmpty)
        }
    }

    @Test func aSavedAnswerHasARow() throws {
        try withDefaults {
            SitePermissions.setNotifications(true, origin: site, profile: Profile.defaultID)
            SitePermissions.remember(false, origin: site, type: .camera, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.camera, .notifications])
            #expect(SitePermissions.choice(.notifications, origin: site, profile: Profile.defaultID) == .allow)
            #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .block)
            // A private window has no notifications or pop-ups to offer.
            #expect(SitePermissions.shown(origin: site, isPrivate: true, profile: Profile.defaultID) == [.camera])
        }
    }

    /// Ask means ask every time (#174): an answer given to the question holds for that page only, nothing is kept
    /// for the site, and the next page asks again.
    @Test func aQuestionsAnswerHoldsForThePageOnly() throws {
        try withDefaults {
            let tab = Tab(url: URL(string: site), title: "Meet", spaceID: UUID())
            tab.permissionAnswers.note(true, key: site, kind: "notifications")
            tab.permissionAnswers.note(true, key: site, kind: "camera")
            tab.permissionAnswers.note(false, key: site, kind: "microphone")
            tab.permissionAnswers.note(false, key: site, kind: "location")
            #expect(SitePermissions.notifications(origin: site, tab: tab, profile: Profile.defaultID) == true)
            #expect(tab.permissionAnswers.answer(key: site, kind: "camera") == true)
            #expect(tab.permissionAnswers.answer(key: site, kind: "microphone") == false)
            #expect(tab.permissionAnswers.answer(key: site, kind: "location") == false)
            // Nothing kept for the site: it's still Ask, and another tab on it asks.
            #expect(SitePermissions.choices(origin: site, profile: Profile.defaultID).isEmpty)
            // Nothing kept for the site: it's still Ask, and another tab on it asks. WebRTC's row can offer Ask too,
            // but what it reads with nothing kept follows the protection setting; WebRTCChoiceTests covers that.
            for permission in SitePermission.allCases where permission != .webRTC { #expect(SitePermissions.choice(permission, origin: site, profile: Profile.defaultID) == .ask) }
            let other = Tab(url: URL(string: site), title: "Meet", spaceID: UUID())
            #expect(SitePermissions.notifications(origin: site, tab: other, profile: Profile.defaultID) == nil)
            // Another origin's question on the same page has its own answer.
            #expect(tab.permissionAnswers.answer(key: "http://meet.example.com", kind: "camera") == nil)
            // The next page load forgets them.
            tab.permissionAnswers.forget()
            #expect(tab.permissionAnswers.isEmpty)
            #expect(SitePermissions.notifications(origin: site, tab: tab, profile: Profile.defaultID) == nil)
            // A combined answer from before the split isn't read as either.
            tab.permissionAnswers.note(true, key: site, kind: "cameraAndMicrophone")
            #expect(tab.permissionAnswers.answer(key: site, kind: "camera") == nil)
            #expect(tab.permissionAnswers.answer(key: site, kind: "microphone") == nil)
        }
    }

    /// Allow or Block kept for the site wins over an answer given on the page.
    @Test func aKeptChoiceComesBeforeThePagesAnswer() throws {
        try withDefaults {
            let tab = Tab(url: URL(string: site), title: "Meet", spaceID: UUID())
            tab.permissionAnswers.note(true, key: site, kind: "notifications")
            SitePermissions.setChoice(.block, for: .notifications, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.notifications(origin: site, tab: tab, profile: Profile.defaultID) == false)
            SitePermissions.setChoice(.ask, for: .notifications, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.notifications(origin: site, tab: tab, profile: Profile.defaultID) == true)
        }
    }

    @Test func allowAndBlockAreKeptAndAskForgets() throws {
        try withDefaults {
            for permission in SitePermission.allCases {
                SitePermissions.setChoice(.allow, for: permission, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.choice(permission, origin: site, profile: Profile.defaultID) == .allow)
                SitePermissions.setChoice(.block, for: permission, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.choice(permission, origin: site, profile: Profile.defaultID) == .block)
                SitePermissions.setChoice(.ask, for: permission, origin: site, profile: Profile.defaultID)
                // WebRTC has no Ask: forgotten means the setting (off: allowed).
                #expect(SitePermissions.choice(permission, origin: site, profile: Profile.defaultID) == (permission == .webRTC ? .allow : .ask))
                #expect(!SitePermissions.hasDecision(permission, origin: site, profile: Profile.defaultID))
            }
            #expect(SitePermissions.choices(origin: site, profile: Profile.defaultID).isEmpty)
        }
    }

    /// Camera and microphone are separate permissions: one row and answer each.
    @Test func theCameraAndMicrophoneHaveTwoAnswers() throws {
        try withDefaults {
            SitePermissions.remember(false, origin: site, type: .microphone, profile: Profile.defaultID)
            SitePermissions.setChoice(.allow, for: .camera, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: site, type: .camera, profile: Profile.defaultID) == true)
            #expect(SitePermissions.decision(origin: site, type: .microphone, profile: Profile.defaultID) == false)
            #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .allow)
            #expect(SitePermissions.choice(.microphone, origin: site, profile: Profile.defaultID) == .block)
            #expect(SitePermissions.choices(origin: site, profile: Profile.defaultID) == ["camera": true, "microphone": false])
            #expect(SitePermissions.mediaDecisions(origin: site, profile: Profile.defaultID) == [true, false])
            // Ask clears one without touching the other.
            SitePermissions.setChoice(.ask, for: .camera, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: site, type: .camera, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.decision(origin: site, type: .microphone, profile: Profile.defaultID) == false)
        }
    }

    /// A camera-and-microphone request is two questions; the call gets both only if both are allowed.
    @Test func aRequestForBothTakesTwoAnswers() throws {
        try withDefaults {
            #expect(SitePermissions.mediaTypes(for: .camera) == [.camera])
            #expect(SitePermissions.mediaTypes(for: .microphone) == [.microphone])
            #expect(SitePermissions.mediaTypes(for: .cameraAndMicrophone) == [.camera, .microphone])
            // Nothing kept until both are answered.
            #expect(SitePermissions.decision(origin: site, type: .cameraAndMicrophone, profile: Profile.defaultID) == nil)
            SitePermissions.remember(true, origin: site, type: .camera, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: site, type: .cameraAndMicrophone, profile: Profile.defaultID) == nil)
            SitePermissions.remember(false, origin: site, type: .microphone, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: site, type: .cameraAndMicrophone, profile: Profile.defaultID) == false)
            SitePermissions.remember(true, origin: site, type: .microphone, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: site, type: .cameraAndMicrophone, profile: Profile.defaultID) == true)
            // Remembering for both writes one per kind, never a combined one.
            SitePermissions.remember(false, origin: site, type: .cameraAndMicrophone, profile: Profile.defaultID)
            #expect(SitePermissions.choices(origin: site, profile: Profile.defaultID) == ["camera": false, "microphone": false])
        }
    }

    /// A pre-split combined answer becomes one per kind; a kind's own answer wins.
    @Test func anAnswerForBothBecomesOneForEach() throws {
        try withDefaults {
            SitePermissions.defaults.set(["https://meet.example.com|cameraAndMicrophone": true,
                                          "https://other.example|cameraAndMicrophone": false,
                                          "https://meet.example.com|camera": false], forKey: "SitePermissions")
            SitePermissions.migrateMediaAnswers(profile: Profile.defaultID)
            // Written as Bool for older builds: deny false, allow true.
            let now = SitePermissions.defaults.dictionary(forKey: "SitePermissions") as? [String: Bool]
            #expect(now == ["https://meet.example.com|camera": false,
                            "https://meet.example.com|microphone": true,
                            "https://other.example|camera": false,
                            "https://other.example|microphone": false])
            // Idempotent.
            SitePermissions.migrateMediaAnswers(profile: Profile.defaultID)
            #expect(SitePermissions.defaults.dictionary(forKey: "SitePermissions") as? [String: Bool] == now)
        }
    }

    /// Two rows, two dropdowns: blocking the camera leaves the microphone.
    @Test func theCameraAndMicrophoneHaveARowEach() throws {
        try withDefaults {
            SitePermissions.noteAsked(.camera, origin: site, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.camera])
            SitePermissions.noteAsked(.microphone, origin: site, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.camera, .microphone])
            SitePermissions.setChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .block)
            #expect(SitePermissions.choice(.microphone, origin: site, profile: Profile.defaultID) == .ask)
        }
    }

    @Test func popupsAndNotificationsReadTheChoice() throws {
        try withDefaults {
            SitePermissions.setChoice(.allow, for: .popups, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.popups(origin: site, profile: Profile.defaultID))
            SitePermissions.setChoice(.block, for: .popups, origin: site, profile: Profile.defaultID)
            #expect(!SitePermissions.popups(origin: site, profile: Profile.defaultID))
            #expect(SitePermissions.choice(.popups, origin: site, profile: Profile.defaultID) == .block)
            SitePermissions.setChoice(.block, for: .notifications, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.notifications(origin: site, profile: Profile.defaultID) == false)
            #expect(SitePermissions.notificationDecisions(profile: Profile.defaultID)[site] == false)
        }
    }

    /// A frame from elsewhere that answered on the page follows the page's choice, and stays its own key there.
    @Test func embeddedFramesFollowTheSitesChoice() throws {
        try withDefaults {
            let key = try #require(SitePermissions.answerKey(frame: "https://call.example.net", page: site))
            SitePermissions.remember(false, origin: key, type: .camera, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.camera])
            SitePermissions.setChoice(.allow, for: .camera, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: key, type: .camera, profile: Profile.defaultID) == true)
            SitePermissions.setChoice(.ask, for: .camera, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.decision(origin: key, type: .camera, profile: Profile.defaultID) == nil)
        }
    }

    /// Open apps is a permission like the others (#192): no row until the site asks, Always Open on its question
    /// lets in that one app, and Allow or Block chosen for the site covers every app.
    @Test func openAppsIsAPermission() throws {
        try withDefaults {
            #expect(SitePermissions.appDecision(origin: site, scheme: "itms-apps", profile: Profile.defaultID) == nil)
            SitePermissions.noteAsked(.apps, origin: site, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.apps])
            #expect(SitePermissions.choice(.apps, origin: site, profile: Profile.defaultID) == .ask)
            // A private window asks too, so it has the row.
            #expect(SitePermissions.shown(origin: site, isPrivate: true, profile: Profile.defaultID) == [.apps])

            SitePermissions.allowOpeningApp(origin: site, scheme: "zoommtg", profile: Profile.defaultID)
            #expect(SitePermissions.opensApp(origin: site, scheme: "zoommtg", profile: Profile.defaultID))
            #expect(SitePermissions.appDecision(origin: site, scheme: "itms-apps", profile: Profile.defaultID) == nil)
            #expect(SitePermissions.choice(.apps, origin: site, profile: Profile.defaultID) == .allow)

            SitePermissions.setChoice(.block, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.appDecision(origin: site, scheme: "zoommtg", profile: Profile.defaultID) == false)
            #expect(SitePermissions.appDecision(origin: site, scheme: "itms-apps", profile: Profile.defaultID) == false)
            // One key for the site, the app it was told Always Open to gone.
            #expect(SitePermissions.choices(origin: site, profile: Profile.defaultID) == ["apps": false])

            SitePermissions.setChoice(.allow, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.opensApp(origin: site, scheme: "itms-apps", profile: Profile.defaultID))
            SitePermissions.setChoice(.ask, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.appDecision(origin: site, scheme: "zoommtg", profile: Profile.defaultID) == nil)
            #expect(!SitePermissions.hasDecision(.apps, origin: site, profile: Profile.defaultID))
            // Another origin on the host has its own.
            SitePermissions.setChoice(.allow, for: .apps, origin: "http://meet.example.com", profile: Profile.defaultID)
            #expect(SitePermissions.appDecision(origin: site, scheme: "zoommtg", profile: Profile.defaultID) == nil)
        }
    }

    /// A frame from another site on the page is held back by the page's Block, and never let in by its Allow.
    @Test func aFrameFromElsewhereOnlyFollowsBlock() throws {
        try withDefaults {
            // A site-wide Allow covers every app the page opens.
            SitePermissions.setChoice(.allow, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.apps, origin: site, profile: Profile.defaultID) == "allow")
            #expect(ExternalLinks.decision(page: site, foreign: false, stored: "allow") == "allow")
            #expect(ExternalLinks.decision(page: site, foreign: true, stored: "allow") == nil)
            // Always Open on one app is stored under that app's key.
            SitePermissions.allowOpeningApp(origin: site, scheme: "zoommtg", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.app("zoommtg"), origin: site, profile: Profile.defaultID) == "allow")
            SitePermissions.setChoice(.block, for: .apps, origin: site, profile: Profile.defaultID)
            let blocked = SitePermissions.action(PermissionSubject.apps, origin: site, profile: Profile.defaultID)
            #expect(blocked == "deny")
            #expect(ExternalLinks.decision(page: site, foreign: true, stored: blocked) == "deny")
            #expect(ExternalLinks.decision(page: nil, foreign: false, stored: "allow") == nil)
        }
    }

    /// App link lookup order: site-wide row, then the app's key, then the page's "this time" answer. A missing step here let the site-wide Allow regression ship.
    @Test func anAppLinkReadsTheSiteWideRowThenTheAppThenThePage() throws {
        try withDefaults {
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            SitePermissions.setChoice(.allow, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "zoommtg",
                                                  foreign: false, tab: tab, profile: Profile.defaultID)?.action == "allow")
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "itms-apps",
                                                  foreign: false, tab: tab, profile: Profile.defaultID)?.action == "allow")
            // Foreign frames never get the page's site-wide Allow.
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "zoommtg",
                                                  foreign: true, tab: tab, profile: Profile.defaultID) == nil)
            // A page "this time" answer with nothing kept for the site.
            SitePermissions.setChoice(.ask, for: .apps, origin: site, profile: Profile.defaultID)
            SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: false),
                                           subject: PermissionSubject.app("zoommtg"), origin: site, tab: tab, isPrivate: false, profile: Profile.defaultID)
            let pageAnswer = ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "zoommtg",
                                                           foreign: false, tab: tab, profile: Profile.defaultID)
            #expect(pageAnswer?.action == "deny")
            // Page-only: never returned as an answer to keep.
            #expect(pageAnswer?.remember == false)
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "itms-apps",
                                                  foreign: false, tab: tab, profile: Profile.defaultID) == nil)
        }
    }

    /// A page's This-time app answer must never come back as keepable, or the card would store it as the site's Always.
    @Test func aThisTimeAppAnswerNeverBecomesTheSitesAlways() throws {
        try withDefaults {
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false),
                                           subject: PermissionSubject.app("zoommtg"), origin: site, tab: tab, isPrivate: false, profile: Profile.defaultID)
            let kept = ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "zoommtg", foreign: false, tab: tab, profile: Profile.defaultID)
            #expect(kept?.action == "allow")
            #expect(kept?.remember == false)
            // Passing it back to the card as keepable still stays page-only.
            if let kept {
                _ = SitePermissions.rememberAnswer(PermissionAnswer(action: kept.action, remember: kept.remember),
                                                   subject: PermissionSubject.app("zoommtg"), origin: site, tab: tab, isPrivate: false, profile: Profile.defaultID)
            }
            #expect(SitePermissions.action(PermissionSubject.app("zoommtg"), origin: site, profile: Profile.defaultID) == nil)
            #expect(tab.permissionAnswers.action(key: site, kind: PermissionSubject.app("zoommtg")) == "allow")
        }
    }

    /// "Don't Allow" is kept per app, not site-wide, so refusing the App Store link doesn't block Zoom. A Site Controls Block still wins.
    @Test func anAnsweredDenyStaysWithItsApp() throws {
        try withDefaults {
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let deny = PermissionAnswer(action: "deny", remember: true)
            #expect(ExternalLinks.storageSubject(for: deny, scheme: "zoommtg") == PermissionSubject.app("zoommtg"))
            #expect(ExternalLinks.storageSubject(for: PermissionAnswer(action: "allow", remember: true),
                                                 scheme: "zoommtg") == PermissionSubject.app("zoommtg"))
            #expect(ExternalLinks.storageSubject(for: PermissionAnswer(action: "deny", remember: false),
                                                 scheme: "zoommtg") == PermissionSubject.app("zoommtg"))
            SitePermissions.rememberAnswer(deny, subject: ExternalLinks.storageSubject(for: deny, scheme: "zoommtg"),
                                           origin: site, tab: tab, isPrivate: false, profile: Profile.defaultID)
            // That app is refused; the next app asks separately.
            #expect(SitePermissions.appDecision(origin: site, scheme: "zoommtg", profile: Profile.defaultID) == false)
            #expect(SitePermissions.appDecision(origin: site, scheme: "itms-apps", profile: Profile.defaultID) == nil)
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "zoommtg",
                                                  foreign: false, tab: tab, profile: Profile.defaultID)?.action == "deny")
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: site, origin: site, scheme: "itms-apps",
                                                  foreign: false, tab: tab, profile: Profile.defaultID) == nil)
            // A site Block from Site Controls covers every app.
            SitePermissions.setChoice(.block, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.appDecision(origin: site, scheme: "itms-apps", profile: Profile.defaultID) == false)
        }
    }

    /// A page without a site (about:blank written by its opener) inherits the opener's Block, never its Allow.
    @Test func aPageWithNoSiteKeepsItsOpenersBlock() throws {
        try withDefaults {
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: nil, standIns: [site], origin: nil, scheme: "zoommtg", foreign: false, tab: nil, profile: Profile.defaultID) == nil)
            SitePermissions.setChoice(.allow, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: nil, standIns: [site], origin: nil, scheme: "zoommtg", foreign: false, tab: nil, profile: Profile.defaultID) == nil)
            SitePermissions.setChoice(.block, for: .apps, origin: site, profile: Profile.defaultID)
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: nil, standIns: [site], origin: nil, scheme: "zoommtg", foreign: false, tab: nil, profile: Profile.defaultID)?.action == "deny")
            #expect(ExternalLinks.storedAppAnswer(pageOrigin: nil, standIns: [], origin: nil, scheme: "zoommtg", foreign: false, tab: nil, profile: Profile.defaultID) == nil)
        }
    }

    @Test func resetReturnsTheSiteToNoRows() throws {
        try withDefaults {
            let other = "https://other.example.com"
            SitePermissions.noteAsked(.popups, origin: site, isPrivate: false, profile: Profile.defaultID)
            SitePermissions.setChoice(.allow, for: .location, origin: site, profile: Profile.defaultID)
            SitePermissions.allowOpeningApp(origin: site, scheme: "zoommtg", profile: Profile.defaultID)
            SitePermissions.setChoice(.block, for: .location, origin: other, profile: Profile.defaultID)
            SitePermissions.noteAsked(.notifications, origin: other, isPrivate: false, profile: Profile.defaultID)
            SitePermissions.reset(origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID).isEmpty)
            #expect(SitePermissions.choices(origin: site, profile: Profile.defaultID).isEmpty)
            // Only that site.
            #expect(SitePermissions.shown(origin: other, isPrivate: false, profile: Profile.defaultID) == [.location, .notifications])
        }
    }

    @Test func oneDayIsOfferedOnlyForSupportedPermissions() {
        for permission in [SitePermission.camera, .microphone, .location, .notifications, .screen] {
            #expect(permission.rowChoices() == [.ask, .oneDay, .allow, .block])
        }
        for permission in [SitePermission.downloads, .apps, .popups, .webRTC] {
            #expect(permission.rowChoices() == [.ask, .allow, .block])
        }
    }

    @Test func aOneDayChoiceIsKeptAndExpiresToAsk() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .allow)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .oneDay)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(SitePermissions.temporaryLifetime))
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.expireTemporaryGrants()
                #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .ask)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .ask)
            }
        }
    }

    @Test func aOneDayChoiceNeverOverridesAKepBlock() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                SitePermissions.setRowChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
                let tab = Tab(url: URL(string: site), spaceID: UUID())
                _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.media(.camera), origin: site, tab: tab,
                                                   isPrivate: false, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .block)
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: site, profile: Profile.defaultID)
                SitePermissions.setRowChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .block)
            }
        }
    }

    @Test func aExplicitOneDayRowReplacesAKeptBlockWhilePromptRefuses() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                SitePermissions.setChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
                let tab = Tab(url: URL(string: site), spaceID: UUID())
                _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.media(.camera), origin: site, tab: tab,
                                                   isPrivate: false, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .block)
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(SitePermissions.temporaryLifetime))
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .oneDay)
                #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .allow)
                #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: site, profile: Profile.defaultID) == nil)
            }
        }
    }

    @Test func aPrivateWindowOffersNoOneDayChoice() {
        for permission in [SitePermission.camera, .microphone, .location, .notifications, .screen] {
            #expect(permission.rowChoices(isPrivate: true) == [.ask, .allow, .block])
        }
    }

    @Test func aPrivateWindowCannotWriteTemp() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: site, profile: Profile.defaultID, isPrivate: true)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
                let privateTab = Tab(url: URL(string: site), spaceID: UUID())
                privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
                #expect(privateTab.isPrivate)
                _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.media(.camera), origin: site, tab: privateTab,
                                                   isPrivate: false, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
                #expect(privateTab.permissionAnswers.answer(key: site, kind: "camera") == true)
            }
        }
    }

    @Test func aPrivateRowFollowsProfileTempUntilExpiry() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .oneDay)
                #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .allow)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(SitePermissions.temporaryLifetime))
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.expireTemporaryGrants()
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .ask)
                // A kept Block still wins over any temporary grant for the row.
                SitePermissions.setRowChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.rowChoice(.camera, origin: site, profile: Profile.defaultID) == .block)
            }
        }
    }

    @Test func aOneDayChoiceIsRevocable() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
                defer { token.cancel() }
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: site, profile: Profile.defaultID)
                SitePermissions.setRowChoice(.ask, for: .camera, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.choice(.camera, origin: site, profile: Profile.defaultID) == .ask)
                #expect(ended.map(\.0) == [.camera])
            }
        }
    }

    @Test func aOneDayScreenChoiceUsesShareWindow() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                SitePermissions.setRowChoice(.oneDay, for: .screen, origin: site, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: site, profile: Profile.defaultID)?.action == "allow")
                #expect(DisplayCaptureChoice(action: SitePermissions.effectiveAction(PermissionSubject.screen, origin: site,
                                                                                    profile: Profile.defaultID)) == .window)
            }
        }
    }
}

@MainActor
struct ZoomStepperTests {
    @Test func stepsInAndOutThroughTheLevels() {
        #expect(ZoomLevels.step(1, by: 1) == 1.1)
        #expect(ZoomLevels.step(1, by: -1) == 0.9)
        #expect(ZoomLevels.step(1.25, by: 1) == 1.5)
        #expect(ZoomLevels.step(0.67, by: -1) == 0.5)
    }

    /// A zoom between steps (a pinch, an old level) goes to the next step that way, never past it.
    @Test func betweenStepsGoesToTheNearestThatWay() {
        #expect(ZoomLevels.step(1.05, by: 1) == 1.1)
        #expect(ZoomLevels.step(1.05, by: -1) == 1)
        #expect(ZoomLevels.step(1.0004, by: 1) == 1.1)
    }

    /// Page zoom (#273): sites without their own zoom use the default, Actual Size returns to it, and 100% under a larger default is kept as the site's.
    @Test func sitesWithoutTheirOwnZoomOpenAtTheDefault() {
        let before = ZoomLevels.defaultZoom
        let plain = URL(string: "https://default-zoom-plain.example")!, mine = URL(string: "https://default-zoom-mine.example")!
        defer { ZoomLevels.defaultZoom = before; ZoomLevels.forget(host: "default-zoom-plain.example"); ZoomLevels.forget(host: "default-zoom-mine.example") }

        ZoomLevels.defaultZoom = 1.25
        #expect(ZoomLevels.zoom(for: plain) == 1.25)
        #expect(!ZoomLevels.hasOwnZoom(plain))

        // 100% is now the site's; the default needs no entry.
        ZoomLevels.set(1, for: mine)
        #expect(ZoomLevels.zoom(for: mine) == 1)
        #expect(ZoomLevels.hasOwnZoom(mine))
        // Actual Size sets the default (`actualSize(_:)`), which forgets the site's own.
        ZoomLevels.set(ZoomLevels.defaultZoom, for: mine)
        #expect(!ZoomLevels.hasOwnZoom(mine))
        #expect(ZoomLevels.zoom(for: mine) == 1.25)

        // Not a valid step: falls back to 100%.
        UserDefaults.standard.set(1.3, forKey: "DefaultZoom")
        #expect(ZoomLevels.defaultZoom == 1)
    }

    /// Page zoom changed in Settings reaches the page in an installed app's window and in a Mini at once, as it does
    /// a tab's; a site with its own zoom and a Mini's section keep theirs (#1057).
    @Test func pageZoomReachesInstalledAppsAndMinis() throws {
        let before = ZoomLevels.defaultZoom
        let mine = URL(string: "https://zoom-mine.invalid/")!
        ZoomLevels.defaultZoom = 1
        ZoomLevels.set(1.5, for: mine)
        defer {
            ZoomLevels.defaultZoom = before
            ZoomLevels.forget(host: "zoom-mine.invalid")
        }
        let space = Library.shared.spaces[0].id
        let app = WebApp(id: UUID().uuidString, name: "Mail", url: URL(string: "https://zoom-app.invalid/")!,
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Mail.app", created: Date())
        WebAppWindowController.show(app)
        let installed = try #require(WebAppWindowController.controller(for: app.id))
        defer { installed.window?.close() }
        let mini = MiniWindowController.open(url: URL(string: "https://zoom-mini.invalid/")!)
        defer { mini.window?.close() }
        let own = MiniWindowController.open(url: mine)
        defer { own.window?.close() }

        let manager = TabManager(spaceID: space, isPrivate: true)
        defer { manager.invalidate() }
        let part = URL(string: "https://zoom-section.invalid/")!
        let source = manager.newTab(url: part, spaceID: space)
        let browser = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { browser.window?.close() }
        let section = MiniWindowController.open(section: MiniSection(selector: "#s", size: CGSize(width: 300, height: 200)), from: part,
                                                in: browser, opener: source)
        defer {
            if let window = section.window { KeepOnTop.set(false, for: window) }
            section.window?.close()
        }

        let pages = try [installed.tab, mini.tab, own.tab, section.tab].map { try #require($0.webView) }
        pages.forEach { $0.pageZoom = 1 }
        ZoomLevels.defaultZoom = 1.25
        #expect(pages.map(\.pageZoom) == [1.25, 1.25, 1, 1])
    }

    @Test func staysAtEitherEnd() {
        #expect(ZoomLevels.step(3, by: 1) == 3)
        #expect(ZoomLevels.step(0.5, by: -1) == 0.5)
        #expect(!ZoomLevels.canStep(3, by: 1))
        #expect(!ZoomLevels.canStep(0.5, by: -1))
        #expect(ZoomLevels.canStep(3, by: -1))
        #expect(ZoomLevels.canStep(0.5, by: 1))
        #expect(ZoomLevels.canStep(4, by: -1))
    }

    @Test func readsAsAPercentage() {
        #expect(ZoomLevels.percent(1) == "100%")
        #expect(ZoomLevels.percent(0.67) == "67%")
        #expect(ZoomLevels.percent(1.25) == "125%")
    }

    /// A percentage typed in is the zoom itself, not snapped to a preset; the stepper's own ends bound it (#395).
    @Test func aTypedPercentageIsTheZoomItself() {
        #expect(ZoomLevels.typed("130%") == 1.3)
        #expect(ZoomLevels.typed(" 80 % ") == 0.8)
        #expect(ZoomLevels.typed("abc") == nil)
        #expect(ZoomLevels.typed("0") == nil)
        let stepper = ZoomStepper()
        var changes: [CGFloat] = []
        stepper.onChange = { changes.append($0) }
        stepper.debugType("130%")
        #expect(stepper.zoom == 1.3)
        stepper.debugType("1000")
        #expect(stepper.zoom == 3)
        stepper.debugType("10")
        #expect(stepper.zoom == 0.5)
        stepper.debugType("130%")
        #expect(changes == [1.3, 3, 0.5, 1.3])
    }

    /// Esc drops the number being typed and nothing else; the next Esc is the panel's.
    @Test func escDropsATypedPercentage() {
        let stepper = ZoomStepper()
        var changes = 0
        stepper.onChange = { _ in changes += 1 }
        stepper.debugType("130", finishes: false)
        #expect(stepper.cancelTyping())
        #expect(stepper.zoom == 1 && changes == 0)
        #expect(!stepper.cancelTyping())
    }

    @Test func percentageResetsTo100() {
        let stepper = ZoomStepper()
        var changes: [CGFloat] = []
        stepper.onChange = { changes.append($0) }
        stepper.zoom = 1.5
        stepper.debugPress("in")
        stepper.debugPress("out")
        stepper.debugPress("reset")
        // Already at 100%: nothing more to do.
        stepper.debugPress("reset")
        #expect(changes == [1.75, 1.5, 1])
        #expect(stepper.zoom == 1)
    }

    /// The typing tip belongs to the caller, and the parts are a line apart: the sidebar size's tooltip isn't about
    /// typing a zoom (#395).
    @Test func theTypingTipIsTheCallersAndItsPartsAreLinesApart() {
        let stepper = ZoomStepper()
        stepper.resetTip = "Actual Size"
        stepper.typingTip = "⇧-click to type a zoom"
        #expect(stepper.debugPercentToolTip == "Actual Size\n⇧-click to type a zoom")
        stepper.typingTip = nil
        #expect(stepper.debugPercentToolTip == "Actual Size")
        stepper.typingTip = "⇧-click to type a size"
        #expect(stepper.debugPercentToolTip == "Actual Size\n⇧-click to type a size")
    }

    /// The stepper takes the steps of what it sets (#361): the sidebar size's 5% steps from 75% to 150%, its
    /// percentage back to 100%, and the room its widest step needs.
    @Test func takesTheStepsOfWhatItSets() {
        let stepper = ZoomStepper()
        stepper.steps = Tokens.Sidebar.customSteps
        stepper.reset = { 1 }
        var changes: [CGFloat] = []
        stepper.onChange = { changes.append($0) }

        stepper.zoom = 1
        stepper.debugPress("in")
        #expect(stepper.zoom == 1.05)
        stepper.zoom = 0.75
        stepper.debugPress("out")
        #expect(stepper.zoom == 0.75)
        stepper.zoom = 1.5
        stepper.debugPress("in")
        #expect(stepper.zoom == 1.5)
        stepper.debugPress("reset")
        #expect(stepper.zoom == 1)
        #expect(changes == [1.05, 1])

        #expect(ZoomLevels.step(1, by: 1, in: Tokens.Sidebar.customSteps) == 1.05)
        #expect(!ZoomLevels.canStep(1.5, by: 1, in: Tokens.Sidebar.customSteps))
        // A page's stepper keeps its 300% room; one that goes no further than 90% needs less.
        let short = ZoomStepper()
        short.steps = [0.5, 0.9]
        #expect(short.intrinsicContentSize.width < ZoomStepper().intrinsicContentSize.width)
    }
}

/// A test root (EC P-256) and a site certificate it issued (RSA 2048) for test.zigzag.example, valid 1 Jan 2026 to
/// 25 Jan 2027, made with openssl for these tests only.
struct CertificateDetailsTests {
    private static let root = """
    MIIByDCCAW+gAwIBAgIUVqi6sNZQny5uK/LlDK+NoqyjT4owCgYIKoZIzj0EAwIwMjEZMBcGA1UEAwwQWmlnemFnIFRlc3QgUm9v\
    dDEVMBMGA1UECgwMWmlnemFnIFRlc3RzMB4XDTI2MTExMjExNDcxNloXDTQ2MTEwNzExNDcxNlowMjEZMBcGA1UEAwwQWmlnemFn\
    IFRlc3QgUm9vdDEVMBMGA1UECgwMWmlnemFnIFRlc3RzMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEQ/qouNpk5G0ruX0CTtlY\
    Zi9/ct1PUyZ54rPbqfMXjSbC7uXZf9vqx/+HWnXYFnmy3EvUAMjiLqvKovtiZBM5tKNjMGEwHQYDVR0OBBYEFJ51l1XFav0TH9Kx\
    asdr5O6X46GWMB8GA1UdIwQYMBaAFJ51l1XFav0TH9Kxasdr5O6X46GWMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQDAgEG\
    MAoGCCqGSM49BAMCA0cAMEQCIALjyqTgVKH86O/rjV24CTa5SII2q4nb3RngntNeke69AiApJsmOqXe83KaFTE7VpcZHi7QbrR0b\
    y7uSldNmk0ZfiQ==
    """

    private static let leaf = """
    MIICtTCCAlygAwIBAgICA+kwCgYIKoZIzj0EAwIwMjEZMBcGA1UEAwwQWmlnemFnIFRlc3QgUm9vdDEVMBMGA1UECgwMWmlnemFn\
    IFRlc3RzMB4XDTI2MDEwMTAwMDAwMFoXDTI3MDEyNTAwMDAwMFowNTEcMBoGA1UEAwwTdGVzdC56aWd6YWcuZXhhbXBsZTEVMBMG\
    A1UECgwMWmlnemFnIFRlc3RzMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsb/tgFwExed8QFJN+mpiitHd/iF6UW2S\
    HYiOy4GN+s7jb9jL2Q/sZnD09gMlqKio7lfhfczq3uFgcnu8QY7jnszKQXFl4CZI3hd66G1feb3jkpgreEObNm0zLJNLLLoRW/xK\
    xNCVnDs4jNxo7VRIWY6vsg1BVNLyX7g/Qx50+pfS8lc4fH4LLUA8MqOKaxqJqF39BYJNC6TwPhp9UcqlDPpn9Du9ueI/QgaWrII1\
    5DWj88izYDAvOThyi2ycwZgDlDQ2q6an7sTcUMxqwUMxbXU7gZxyUQ2Hopd95kIK6rgk/16YmSl87044mvTXuJC1O3JGs6Ql/el+\
    3N9ed17jKQIDAQABo4GTMIGQMAkGA1UdEwQCMAAwDgYDVR0PAQH/BAQDAgWgMBMGA1UdJQQMMAoGCCsGAQUFBwMBMB4GA1UdEQQX\
    MBWCE3Rlc3QuemlnemFnLmV4YW1wbGUwHQYDVR0OBBYEFO7LINwl8pUz0bI4Vkb9R4p7fZdCMB8GA1UdIwQYMBaAFJ51l1XFav0T\
    H9Kxasdr5O6X46GWMAoGCCqGSM49BAMCA0cAMEQCIACN08T8xuHJ1xQniOy//UtYVTR1jY0ixzi3KYG5fsrnAiBcHK0tG5esjxVp\
    YV7+of499SMBj4oM9v+m7StoKzHEnQ==
    """

    private func certificate(_ base64: String) throws -> SecCertificate {
        let der = try #require(Data(base64Encoded: base64))
        return try #require(SecCertificateCreateWithData(nil, der as CFData))
    }

    private func trust(anchored: Bool) throws -> SecTrust {
        let certificates = [try certificate(Self.leaf), try certificate(Self.root)]
        var trust: SecTrust?
        let policy = SecPolicyCreateSSL(true, "test.zigzag.example" as CFString)
        #expect(SecTrustCreateWithCertificates(certificates as CFArray, policy, &trust) == errSecSuccess)
        let made = try #require(trust)
        // Inside both certificates' dates, whenever the tests run.
        SecTrustSetVerifyDate(made, Date(timeIntervalSince1970: 1_796_000_000) as CFDate)
        SecTrustSetNetworkFetchAllowed(made, false)
        if anchored {
            SecTrustSetAnchorCertificates(made, [try certificate(Self.root)] as CFArray)
            SecTrustSetAnchorCertificatesOnly(made, true)
        }
        return made
    }

    @Test func summarizesTheSiteCertificate() throws {
        let leaf = CertificateDetails.summary(try certificate(Self.leaf))
        #expect(leaf.name == "test.zigzag.example")
        #expect(leaf.organization == "Zigzag Tests")
        #expect(leaf.issuer == "Zigzag Test Root")
        #expect(leaf.keyType == "RSA")
        #expect(leaf.keyBits == 2048)
        #expect(!leaf.isSelfSigned)
        #expect(leaf.sha256 == "AB:92:2E:68:C3:72:58:F9:3E:68:53:62:93:93:A9:92:AA:F3:61:92:10:6B:20:F5:80:35:81:5E:9F:E5:19:80")
        #expect(leaf.validFrom == ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z"))
        #expect(leaf.validUntil == ISO8601DateFormatter().date(from: "2027-01-25T00:00:00Z"))
    }

    @Test func summarizesTheRoot() throws {
        let root = CertificateDetails.summary(try certificate(Self.root))
        #expect(root.name == "Zigzag Test Root")
        #expect(root.issuer == "Zigzag Test Root")
        #expect(root.keyType == "EC")
        #expect(root.keyBits == 256)
        #expect(root.isSelfSigned)
    }

    @Test func readsTheChainFromATrust() throws {
        let details = CertificateDetails.from(try trust(anchored: true))
        #expect(details.isTrusted)
        #expect(details.failure == nil)
        #expect(details.chain.map(\.name) == ["test.zigzag.example", "Zigzag Test Root"])
        #expect(details.role(at: 0) == .site)
        #expect(details.role(at: 1) == .root)
    }

    @Test func anUntrustedChainSaysWhy() throws {
        let details = CertificateDetails.from(try trust(anchored: false))
        #expect(!details.isTrusted)
        #expect(details.failure?.isEmpty == false)
    }

    /// Checking… and a certificate that couldn't be had are one line, with no empty one under it.
    @MainActor @Test func theCertificatePageHasNoEmptyLine() throws {
        let page = CertificatePage()
        page.onRetry = {}
        func lines(_ page: CertificatePage) -> [NSRect] {
            page.setFrameSize(NSSize(width: 300, height: page.height(for: 300, pad: 16)))
            page.layoutSubtreeIfNeeded()
            return page.debugLines
        }
        let checking = lines(page)
        #expect(checking.count == 1 && page.height(for: 300, pad: 16) == checking[0].maxY + 16)
        page.showUnavailable()
        let unavailable = lines(page)
        #expect(unavailable.count == 2 && unavailable[1].minY - unavailable[0].maxY == Tokens.Space.x3)
        // A reason is under its message only where there is one, and goes with the certificate it was about.
        page.details = CertificateDetails.from(try trust(anchored: false))
        #expect(lines(page).count == 3)
        page.showUnavailable()
        #expect(lines(page).count == 2)
    }

    /// The page tells the panel when its height changes: the details came, or another certificate of the chain was
    /// chosen, whose details can be longer (#220).
    @MainActor @Test func choosingAnotherCertificateResizesThePanel() throws {
        let page = CertificatePage()
        var resized = 0
        page.onResize = { resized += 1 }
        let empty = page.height(for: 300, pad: 16)
        page.details = CertificateDetails.from(try trust(anchored: true))
        #expect(resized == 1)
        let site = page.height(for: 300, pad: 16)
        #expect(site > empty)
        page.debugChoose(1)
        #expect(resized == 2)
        #expect((page.debugState["chain"] as? [String])?.last?.hasSuffix(" *") == true)
    }

    @Test func rolesAlongTheChain() {
        #expect(CertificateDetails.role(at: 0, count: 3, selfSigned: false) == .site)
        #expect(CertificateDetails.role(at: 1, count: 3, selfSigned: false) == .intermediate)
        #expect(CertificateDetails.role(at: 2, count: 3, selfSigned: true) == .root)
        // A chain that stops short of its root ends on an intermediate.
        #expect(CertificateDetails.role(at: 1, count: 2, selfSigned: false) == .intermediate)
        // A site that signed its own certificate is still the site.
        #expect(CertificateDetails.role(at: 0, count: 1, selfSigned: true) == .site)
    }
}

@MainActor
struct SitePanelRowsTests {
    private typealias Context = SitePanelRows.Context

    @Test func anOrdinaryPage() {
        #expect(SitePanelRows.everyday(Context()) == [.zoom, .adBlocking, .darkPage])
        #expect(SitePanelRows.more(Context()) == [.keepAwake, .userAgent, .crossSiteCookies, .compatibility])
        #expect(SitePanelRows.rows(Context()) == [.zoom, .adBlocking, .darkPage, .keepAwake, .userAgent, .crossSiteCookies, .compatibility])
        // The connection is a row under the site's name (#221), not a row into a page.
        #expect(SitePanelRows.links(Context()).isEmpty)
    }

    /// This Site holds what's changed every day; what's set once is on More for This Site (#384), compatibility mode
    /// last; permissions, JavaScript and extensions on the Permissions page (#311, #313).
    @Test func everydaySwitchesFirstAndTheRestOnMore() {
        var c = Context()
        c.cookieBanners = true
        c.clearsCookiesOnQuit = true
        c.foreignLanguage = true
        c.fullScreen = true
        c.localApps = true
        c.manySpaces = true
        #expect(SitePanelRows.everyday(c) == [.zoom, .adBlocking, .cookieBanners, .darkPage, .keepCookies, .alwaysTranslate])
        #expect(SitePanelRows.more(c) == [.keepAwake, .userAgent, .crossSiteCookies, .fullScreenFills, .localApps, .openIn, .compatibility])
        // Every row is in one place or the other, never both.
        #expect(Set(SitePanelRows.everyday(c).map { "\($0)" }).isDisjoint(with: SitePanelRows.more(c).map { "\($0)" }))
        // Every web page's Permissions page has JavaScript, so it's always reachable; More once it has rows.
        c.hasPermissions = true
        c.more = true
        #expect(SitePanelRows.links(c) == [.permissions, .more])
    }

    /// Compatibility mode on for the site: its switch is last on the first page, where it's seen and undone, and
    /// not on More for This Site.
    @Test func compatibilityModeOnIsOnTheFirstPage() {
        var c = Context()
        #expect(!SitePanelRows.everyday(c).contains(.compatibility))
        c.compatible = true
        #expect(SitePanelRows.everyday(c).last == .compatibility)
        #expect(!SitePanelRows.more(c).contains(.compatibility))
        // Never in a private window, nor on an extension's own page.
        c.isPrivate = true
        #expect(!SitePanelRows.rows(c).contains(.compatibility))
    }

    /// The full-screen row says what it does, and under it where a video goes with the switch as it is (#385).
    @Test func theFullScreenRowSaysWhereVideosGo() {
        #expect(SitePanel.fullScreenTitle == String(localized: "Keep full screen in the window"))
        #expect(SitePanel.fullScreenStatus(true) == String(localized: "Videos fill the page, not the screen"))
        #expect(SitePanel.fullScreenStatus(false) == String(localized: "Videos fill your screen"))
        #expect(!SitePanel.fullScreenTitle.contains("fills the page"))
    }

    /// Every switch in Site Controls takes one line, the switch itself saying what it's set to. A line under the name
    /// is only for what the switch can't say: where full-screen videos go (#385), or that compatibility mode holds
    /// the switch off (#497). On every page of the panel, with compatibility mode off and on (#656).
    @Test func aSwitchRowIsOneLineUnlessItHasMoreToSay() throws {
        let site = try #require(URL(string: "https://example.com/page"))
        let name = "SitePanelRowsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let boosts = SiteBoosts.defaults, banners = CookieBanners.defaults, fullScreen = PageFullScreen.defaults, cookies = KeptCookies.defaults
        let blocking = ContentBlocker.isEnabled, allowed = ContentBlocker.allowedSites
        SiteBoosts.defaults = defaults
        CookieBanners.defaults = defaults
        PageFullScreen.defaults = defaults
        KeptCookies.defaults = defaults
        ContentBlocker.isEnabled = true
        ContentBlocker.allowedSites = []
        defer {
            SiteBoosts.defaults = boosts
            CookieBanners.defaults = banners
            PageFullScreen.defaults = fullScreen
            KeptCookies.defaults = cookies
            ContentBlocker.isEnabled = blocking
            ContentBlocker.allowedSites = allowed
            defaults.removeScratchSuite(name)
        }
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        // Choices that bring the rows shown only once chosen; a cookie banner choice is kept only when it differs from Settings.
        CookieBanners.setChoice(CookieBanners.mode != .reject, for: site)
        PageFullScreen.setChoice(.page, for: site)
        let tab = Tab(url: site, title: "Example", spaceID: UUID())
        KeptCookies.setClearsOnQuit(true, in: tab.profile.id)
        for compatible in [false, true] {
            SiteCompatibility.set(compatible, for: site)
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            var rows: [PanelRow] = []
            for page in ["main", "morepage", "permissions"] {
                panel.debugPage(page)
                panel.layoutSubtreeIfNeeded()
                for row in all(panel).compactMap({ $0 as? PanelRow }) where !rows.contains(where: { $0 === row }) { rows.append(row) }
            }
            let switches = rows.filter { $0.debugControl is Toggle }
            #expect(switches.count >= 6, "\(switches.map(\.debugTitle))")
            var held = 0, saysMore = 0
            for row in switches {
                let toggle = try #require(row.debugControl as? Toggle)
                if !toggle.isEnabled {
                    held += 1
                    #expect(row.debugNote == SitePanel.offInCompatibility, "\(row.debugTitle)")
                } else if row.debugTitle.hasPrefix(SitePanel.fullScreenTitle + ":") {
                    saysMore += 1
                    #expect(row.debugNote == SitePanel.fullScreenStatus(toggle.isOn))
                } else {
                    #expect(row.debugNote == nil, "\(row.debugTitle) says \(row.debugNote ?? "")")
                }
            }
            #expect(saysMore == 1)
            #expect(held == (compatible ? 2 : 0), "\(switches.map(\.debugTitle))")
        }
    }

    @Test func rowsThatApplyOnlySomewhere() {
        var c = Context()
        c.fullScreen = true
        c.foreignLanguage = true
        #expect(SitePanelRows.rows(c) == [.zoom, .adBlocking, .darkPage, .alwaysTranslate, .keepAwake, .userAgent, .crossSiteCookies, .fullScreenFills, .compatibility])
    }

    /// Cookie banners (#175): there once a pop-up was found or a choice kept, under Ad blocking; never in a private
    /// window, nor on an extension's own page.
    @Test func cookieBannersOnceFoundOrChosen() {
        var c = Context()
        #expect(!SitePanelRows.rows(c).contains(.cookieBanners))
        c.cookieBanners = true
        #expect(SitePanelRows.everyday(c) == [.zoom, .adBlocking, .cookieBanners, .darkPage])
        // Apart from ad blocking: there with ad blocking off too.
        c.adBlocking = false
        #expect(SitePanelRows.everyday(c) == [.zoom, .cookieBanners, .darkPage])
        var privately = c
        privately.isPrivate = true
        #expect(!SitePanelRows.rows(privately).contains(.cookieBanners))
        var extensionPage = c
        extensionPage.isWeb = false
        #expect(!SitePanelRows.rows(extensionPage).contains(.cookieBanners))
    }

    /// Developer Mode (#198): only in the ⋯ menu, never a row of This Site, whatever else the page has.
    @Test func developerModeIsNoRow() {
        var c = Context()
        c.fullScreen = true
        c.foreignLanguage = true
        #expect(SitePanelRows.rows(c) == [.zoom, .adBlocking, .darkPage, .alwaysTranslate, .keepAwake, .userAgent, .crossSiteCookies, .fullScreenFills, .compatibility])
    }

    @Test func noZoomOverReaderOrAPDF() {
        var c = Context()
        c.coveredPage = true
        #expect(!SitePanelRows.rows(c).contains(.zoom))
    }

    /// Keep cookies only while Clear cookies when Zigzag quits is on; otherwise Settings' list is the place (#383).
    @Test func keepCookiesOnlyWhileQuittingClearsThem() {
        var c = Context()
        #expect(!SitePanelRows.rows(c).contains(.keepCookies))
        c.clearsCookiesOnQuit = true
        #expect(SitePanelRows.everyday(c) == [.zoom, .adBlocking, .darkPage, .keepCookies])
        c.isPrivate = true
        c.siteChoices = false
        #expect(!SitePanelRows.rows(c).contains(.keepCookies))
    }

    @Test func aPrivateWindowKeepsNothingForTheSite() {
        var c = Context()
        c.clearsCookiesOnQuit = true
        c.isPrivate = true
        c.siteChoices = false
        // JavaScript moved to the Permissions page, per tab (#282).
        #expect(SitePanelRows.rows(c) == [.zoom])
        #expect(SitePanelRows.links(c).isEmpty)
    }

    @Test func adBlockingOffInSettings() {
        var c = Context()
        c.adBlocking = false
        #expect(!SitePanelRows.rows(c).contains(.adBlocking))
    }

    @Test func anExtensionsOwnPage() {
        var c = Context()
        c.isWeb = false
        c.siteChoices = false
        #expect(SitePanelRows.rows(c).isEmpty)
        // No connection to judge.
        #expect(SitePanelRows.links(c).isEmpty)
    }

    /// Dark page is one dropdown (#134): Automatic, Always, Off and Force Dark, in that order, and no row of its own for Force.
    @Test func darkPageIsOneDropdown() {
        #expect(DarkPages.SiteChoice.allCases == [.automatic, .on, .off, .force])
        #expect(DarkPages.SiteChoice.allCases.map(SitePanel.title(of:)) == ["Automatic", "Always", "Off", "Force Dark"])
        #expect(SitePanelRows.rows(Context()).filter { $0 == .darkPage }.count == 1)
    }

    /// Under Dark page, what it does here now: Automatic says whether Settings has it on, Force Dark that it's
    /// always dark, and Always and Off nothing more, unless the site is dark on its own or the developer tools chose its look.
    @Test func darkPageSaysWhatItDoesNow() {
        typealias S = SitePanel.DarkStatus
        #expect(S.of(.automatic, wanted: true, native: false, developerLook: false) == .nowOn)
        #expect(S.of(.automatic, wanted: false, native: true, developerLook: false) == .nowOff)
        #expect(S.of(.automatic, wanted: true, native: true, developerLook: false) == .darkAlready)
        #expect(S.of(.on, wanted: true, native: false, developerLook: false) == .none)
        #expect(S.of(.on, wanted: true, native: true, developerLook: false) == .darkAlready)
        #expect(S.of(.off, wanted: false, native: true, developerLook: false) == .none)
        #expect(S.of(.force, wanted: true, native: true, developerLook: false) == .alwaysDark)
        #expect(S.of(.force, wanted: true, native: false, developerLook: true) == .developerTools)
        #expect(S.none.text == nil && S.nowOn.text == "Now on")
    }

    @Test func permissionsOnlyOnceAsked() {
        var c = Context()
        #expect(!SitePanelRows.links(c).contains(.permissions))
        c.hasPermissions = true
        #expect(SitePanelRows.links(c) == [.permissions])
    }

    @Test func permissionsSayWhatWasChosen() {
        #expect(PermissionChoice.summary([.allow, .allow]) == "2 allowed")
        #expect(PermissionChoice.summary([.block]) == "1 blocked")
        #expect(PermissionChoice.summary([.allow, .block, .ask]) == "1 allowed, 1 blocked")
        #expect(PermissionChoice.summary([.ask]) == "Ask")
        #expect(PermissionChoice.shortSummary([.allow, .block, .ask]) == "2 set")
        #expect(PermissionChoice.shortSummary([.ask]) == "Ask")
    }
}

/// How tall Site Controls gets, and when a page scrolls under its header (#220).
struct SitePanelSizingTests {
    /// Under the sidebar address the panel aligns with the field (6 pt in), not the window's 8 pt inset.
    @Test func underTheAddressItLinesUpWithTheField() {
        let inset = Tokens.Metric.cardInset
        #expect(SitePanelSizing.x(6, alongAddress: true, inset: inset) == 6)
        #expect(SitePanelSizing.x(1_200, alongAddress: true, inset: inset) == 1_200)
        // Address offscreen (sidebar hidden) or anything else: inset from the window edge.
        #expect(SitePanelSizing.x(-240, alongAddress: true, inset: inset) == inset)
        #expect(SitePanelSizing.x(6, alongAddress: false, inset: inset) == inset)
        // Right sidebar: follows the address as the window resizes, never past the edge.
        #expect(SitePanelSizing.x(1_200 - 6 - 240, alongAddress: true, inset: inset, width: 240, overlayWidth: 1_200) == 954)
        #expect(SitePanelSizing.x(900 - 6 - 240, alongAddress: true, inset: inset, width: 240, overlayWidth: 900) == 654)
        #expect(SitePanelSizing.x(1_250, alongAddress: true, inset: inset, width: 240, overlayWidth: 1_200) == 1_200 - inset - 240)
    }

    /// Fixed width regardless of the sidebar (#335), narrower only in small windows.
    @Test func itKeepsItsOwnWidth() {
        #expect(SitePanel.fittingWidth(in: 1_280) == SitePanel.width)
        #expect(SitePanel.fittingWidth(in: 300) == 300 - Tokens.Metric.cardInset * 2)
        #expect(SitePanel.fittingWidth(in: 200) == SitePanel.minimumWidth)
    }

    @Test func aPageThatFitsDoesntScroll() {
        let fit = SitePanelSizing.fit(band: 52, body: 300, maxHeight: 700)
        #expect(fit.height == 352)
        #expect(fit.viewport == 300)
        #expect(!fit.scrolls)
    }

    /// The certificate's details past the window's bottom: the panel stops there, the header keeps its band, and the
    /// rest scrolls under it.
    @Test func aTallPageScrollsUnderItsHeader() {
        let fit = SitePanelSizing.fit(band: 52, body: 640, maxHeight: 500)
        #expect(fit.height == 500)
        #expect(fit.viewport == 448)
        #expect(fit.scrolls)
        // The first page has no header to keep: all of it scrolls.
        let main = SitePanelSizing.fit(band: 0, body: 640, maxHeight: 500)
        #expect(main.viewport == 500 && main.scrolls)
    }

    @Test func theRoomIsDownToTheWindowsBottom() {
        // A full-screen window, a small one, and one too short for anything: a few rows at least.
        #expect(SitePanelSizing.maxHeight(overlayHeight: 1_000, top: 90) == 1_000 - 90 - Tokens.Metric.cardInset)
        #expect(SitePanelSizing.maxHeight(overlayHeight: 500, top: 90) == 500 - 90 - Tokens.Metric.cardInset)
        #expect(SitePanelSizing.maxHeight(overlayHeight: 120, top: 90) == PanelLinkRow.height * 4)
        // A window made shorter while the panel is open gives it less room, never more than there is.
        let tall = SitePanelSizing.maxHeight(overlayHeight: 900, top: 90)
        let short = SitePanelSizing.maxHeight(overlayHeight: 600, top: 90)
        #expect(SitePanelSizing.fit(band: 52, body: 700, maxHeight: tall).height > SitePanelSizing.fit(band: 52, body: 700, maxHeight: short).height)
    }

    @Test func theHeaderKeepsItsBand() {
        #expect(SitePanelSizing.headerBand(pad: 16, header: 24) == Tokens.Metric.panelButtonInset + 24 + Tokens.Space.x4)
    }
}

/// The connection under the site's name (#221): a small line, the way into the certificate only where there is one.
@MainActor
struct ConnectionLineTests {
    @Test func secureOpensTheCertificate() {
        var opened = false
        let line = ConnectionLine("Secure connection", warns: false, opens: true) { opened = true }
        #expect(line.isEnabled)
        #expect(line.accessibilityRole() == .button)
        #expect(line.accessibilityValue() as? String == "Secure connection")
        #expect(line.debugText == "Secure connection >")
        _ = line.accessibilityPerformPress()
        #expect(opened)
    }

    @Test func plainHTTPOnlySaysSo() {
        let line = ConnectionLine(SitePanel.notSecure, warns: true, opens: false) {}
        #expect(!line.isEnabled)
        #expect(line.accessibilityRole() == .staticText)
        #expect(line.debugText == "Not secure (warns)")
        // Narrower without its chevron: as wide as its words, never the whole header.
        let opening = ConnectionLine(SitePanel.notSecure, warns: true, opens: true) {}
        #expect(opening.fittingWidth > line.fittingWidth)
        #expect(line.fittingWidth < 120)
    }
}
