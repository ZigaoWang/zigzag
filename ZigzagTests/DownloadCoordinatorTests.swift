import Foundation
import Testing
import WebKit
@testable import Zigzag

/// The download seam shared by tabs and pop-ups: policy state, response names and the site-permission gate, exercised
/// with no window or controller graph.
@MainActor
struct DownloadCoordinatorTests {
    @Test func policyStateAndDecisionsLiveInTheCoordinator() {
        let coordinator = DownloadCoordinator()
        let now = Date()
        #expect(coordinator.decide(shouldDownload: true, clicked: false, isMainFrame: true, now: now) == .download)
        #expect(!coordinator.mainFrameWasClicked)
        #expect(coordinator.decide(shouldDownload: true, clicked: false, isMainFrame: true, now: now.addingTimeInterval(1)) == .cancel)
        // A click in the page allows the next unrequested download.
        #expect(coordinator.decide(shouldDownload: true, clicked: false, isMainFrame: true, now: now.addingTimeInterval(2),
                                   lastInput: now.addingTimeInterval(1)) == .download)
        #expect(coordinator.decide(shouldDownload: false, clicked: true, isMainFrame: true, now: now.addingTimeInterval(3)) == nil)
        #expect(coordinator.mainFrameWasClicked)
        // Each coordinator keeps its own state.
        let other = DownloadCoordinator()
        #expect(other.decide(shouldDownload: true, clicked: false, isMainFrame: true, now: now) == .download)
    }

    @Test func frameSitesComeFromTheSharedPolicy() {
        let coordinator = DownloadCoordinator()
        let file = URL(string: "https://files.example/export.docx")!
        #expect(coordinator.frameSites(for: file) == ["https://files.example"])
        coordinator.noteFrame(navigatingTo: file, from: "https://ads.example")
        #expect(coordinator.frameSites(for: file) == ["https://ads.example", "https://files.example"])
    }

    /// What a page knew of a link Zigzag opens goes with the load of its own address, once: not with a restored page
    /// decided before it, nor with a later one.
    @Test func aLinkGoesWithItsOwnAddressOnce() throws {
        let coordinator = DownloadCoordinator(), webView = WKWebView()
        let results = try #require(URL(string: "https://search.example/?q=report"))
        let file = try #require(URL(string: "https://files.example/export.docx"))
        let link = PageLink(site: "https://search.example", wasClicked: true, askedRule: UUID())
        DownloadCoordinator.expect(link, to: file, in: webView)
        coordinator.noteMainFrame(nil, to: results, in: webView, by: PageLink())
        #expect(coordinator.mainFrameLink == PageLink())
        coordinator.noteMainFrame(nil, to: file, in: webView, by: PageLink())
        #expect(coordinator.mainFrameLink == link)
        coordinator.noteMainFrame(nil, to: file, in: webView, by: PageLink())
        #expect(coordinator.mainFrameLink == PageLink())
        // Another load of Zigzag's takes its place.
        DownloadCoordinator.expect(link, to: file, in: webView)
        DownloadCoordinator.expect(nil, to: file, in: webView)
        coordinator.noteMainFrame(nil, to: file, in: webView, by: PageLink())
        #expect(coordinator.mainFrameLink == PageLink())
    }

    @Test func responseDecisionsAndFilenames() {
        let coordinator = DownloadCoordinator()
        #expect(coordinator.decide(mimeType: "text/html", contentDisposition: "attachment; filename=\"page.html\"",
                                  canShowMIMEType: true, isMainFrame: true) == .download)
        #expect(coordinator.decide(mimeType: "text/html", contentDisposition: nil, canShowMIMEType: true, isMainFrame: true) == .allow)
        // A second unclicked file this soon is held back; a fresh page saves it.
        #expect(coordinator.decide(mimeType: "application/zip", contentDisposition: nil, canShowMIMEType: false, isMainFrame: true) == .cancel)
        #expect(DownloadCoordinator().decide(mimeType: "application/zip", contentDisposition: nil, canShowMIMEType: false,
                                             isMainFrame: true) == .download)

        #expect(DownloadCoordinator.filename(from: #"attachment; filename="Report.PDF""#) == "Report.PDF")
        #expect(DownloadCoordinator.filename(from: #"attachment; FILENAME="Report.PDF""#) == "Report.PDF")
        #expect(DownloadCoordinator.filename(from: "attachment; filename*=UTF-8''two%20words.pdf") == "two words.pdf")
        #expect(DownloadCoordinator.filename(from: "attachment") == nil)
        #expect(DownloadCoordinator.filename(from: #"attachment; filename="""#) == nil)
    }

    @Test func theGateAsksTheHostForThePagesSite() async {
        let coordinator = DownloadCoordinator()
        let target = URL(string: "https://files.example/export.docx")!
        let page = URL(string: "https://page.example/start")!
        var asked: [DownloadCoordinator.PermissionRequest] = []
        let outcome = await coordinator.requestPermission(targetURL: target, pageURL: page,
                                                          frameSites: ["https://frame.example"], asking: false) { request in
            asked.append(request)
            return true
        }
        #expect(outcome == .allowed)
        #expect(asked == [DownloadCoordinator.PermissionRequest(origin: "https://page.example",
                                                               frameSites: ["https://frame.example"], asking: false)])
    }

    @Test func theGateFallsBackToTheFilesSiteWithoutAPage() async {
        let coordinator = DownloadCoordinator()
        let target = URL(string: "https://files.example/export.docx")!
        var asked: [DownloadCoordinator.PermissionRequest] = []
        let outcome = await coordinator.requestPermission(targetURL: target, pageURL: nil) { request in
            asked.append(request)
            return false
        }
        #expect(asked.map(\.origin) == ["https://files.example"])
        #expect(outcome == .refused(DownloadCoordinator.Refusal(reason: .siteDenied, text: DownloadPolicy.blockedText,
                                                               note: "This site is not allowed to save files",
                                                               origin: "https://files.example")))
    }

    @Test func aPageWithNoSiteNeedsAskingOffOrAFile() async throws {
        let suite = "DownloadCoordinatorTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        let coordinator = DownloadCoordinator()
        let target = URL(string: "https://files.example/export.docx")!
        let page = URL(string: "data:text/html,<title>page</title>")!
        var asks = 0
        let noSite = await coordinator.requestPermission(targetURL: target, pageURL: page) { _ in
            asks += 1
            return true
        }
        #expect(asks == 0)
        #expect(noSite == .allowed)
        SitePermissions.asksBeforeDownloads = true
        let refused = await coordinator.requestPermission(targetURL: target, pageURL: page) { _ in
            asks += 1
            return true
        }
        #expect(asks == 0)
        #expect(refused == .refused(DownloadCoordinator.Refusal(reason: .pageWithoutSite, text: DownloadPolicy.blockedText,
                                                               note: "A page with no site of its own tried to save a file", origin: nil)))
        // A local file always may download.
        let file = URL(fileURLWithPath: "/tmp/report.pdf")
        let local = await coordinator.requestPermission(targetURL: target, pageURL: file) { _ in
            asks += 1
            return false
        }
        #expect(asks == 0)
        #expect(local == .allowed)
    }
}
