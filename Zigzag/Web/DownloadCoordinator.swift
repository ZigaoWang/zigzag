import Foundation
import WebKit

/// Coordinates downloads for a tab's page and a pop-up window's page: owns the `DownloadPolicy` state, reads a
/// response's filename, and runs the shared site-permission gate. The host supplies the permission question as a
/// closure, so the flow can be tested without an NSWindow graph.
@MainActor
final class DownloadCoordinator {
    /// What asking a site for a download is about: the page's origin, any frame sites whose Block also refuses it, and
    /// whether the page-started download may be asked about at all.
    struct PermissionRequest: Equatable {
        let origin: String
        let frameSites: [String]
        let asking: Bool
    }

    /// Why a download was refused, and the notice the host shows for it.
    struct Refusal: Equatable {
        enum Reason: Equatable { case pageWithoutSite, siteDenied }
        let reason: Reason
        let text: String
        let note: String
        /// The page's site for Allow Once; nil when there is no site to ask.
        let origin: String?
    }

    enum PermissionOutcome: Equatable {
        case allowed
        case refused(Refusal)
    }

    private let policy = DownloadPolicy()

    var mainFrameWasClicked: Bool { policy.mainFrameWasClicked }

    /// The site whose page sent the main frame where it's going: by its response, WebKit already gives the new page's
    /// address as the web view's. Nil for a load of Zigzag's own.
    private(set) var mainFrameAsker: String?
    private weak var askedNavigation: WKNavigation?

    /// A redirect is decided again as part of the same navigation and keeps the site that asked for it.
    func noteMainFrame(_ navigation: WKNavigation?, askedBy site: String?) {
        if let navigation, navigation === askedNavigation { return }
        askedNavigation = navigation
        // Unknown where WebKit doesn't say which navigation it is: a redirect couldn't be told from a new one.
        mainFrameAsker = navigation == nil ? nil : site
    }

    func noteFrame(navigatingTo url: URL?, from site: String?) {
        policy.noteFrame(navigatingTo: url, from: site)
    }

    func frameSites(for url: URL) -> [String] { policy.frameSites(for: url) }

    /// Records a navigation and decides a `download`-attribute link (`DownloadPolicy.decide`).
    func decide(shouldDownload: Bool, clicked: Bool, isMainFrame: Bool, now: Date = Date(),
                lastInput: Date? = nil) -> WKNavigationActionPolicy? {
        policy.decide(shouldDownload: shouldDownload, clicked: clicked, isMainFrame: isMainFrame, now: now, lastInput: lastInput)
    }

    /// Decides a response: show it, save it, or refuse an unrequested burst (`DownloadPolicy.decide`).
    func decide(mimeType: String?, contentDisposition: String?, canShowMIMEType: Bool, isMainFrame: Bool, now: Date = Date(),
                lastInput: Date? = nil) -> WKNavigationResponsePolicy {
        policy.decide(mimeType: mimeType, contentDisposition: contentDisposition, canShowMIMEType: canShowMIMEType,
                      isMainFrame: isMainFrame, now: now, lastInput: lastInput)
    }

    /// The filename in a Content-Disposition header (extended or plain), as `DownloadHandoff.name` uses it.
    nonisolated static func filename(from disposition: String) -> String? {
        if let star = disposition.range(of: "filename*=", options: .caseInsensitive) {
            let rest = disposition[star.upperBound...]
            let value = rest.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
            let encoded = value.split(separator: "'", maxSplits: 2).last.map(String.init) ?? value
            return encoded.removingPercentEncoding ?? encoded
        }
        guard let plain = disposition.range(of: "filename=", options: .caseInsensitive) else { return nil }
        var value = disposition[plain.upperBound...].split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
        value = value.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 { value = String(value.dropFirst().dropLast()) }
        return value.isEmpty ? nil : value
    }

    /// Whether `targetURL` may download from a page at `pageURL`. A page with no site follows `SitePermissions`'s rule
    /// for that; otherwise `ask` answers for the page's site, with the frame sites and asking mode the host passes.
    func requestPermission(targetURL: URL, pageURL: URL?, frameSites: [String] = [], asking: Bool = true,
                           ask: (PermissionRequest) async -> Bool) async -> PermissionOutcome {
        let page = pageURL ?? targetURL
        guard let origin = SiteOrigin.of(page) else {
            // Local files always may; a page with no nameable origin (about:blank, data:) can't download when asking
            // is on.
            guard SitePermissions.pageWithoutSiteMayDownload(isFile: page.isFileURL) else {
                return .refused(Refusal(reason: .pageWithoutSite, text: DownloadPolicy.blockedText,
                                        note: "A page with no site of its own tried to save a file", origin: nil))
            }
            return .allowed
        }
        let request = PermissionRequest(origin: origin, frameSites: frameSites, asking: asking)
        guard await ask(request) else {
            return .refused(Refusal(reason: .siteDenied, text: DownloadPolicy.blockedText,
                                    note: "This site is not allowed to save files", origin: origin))
        }
        return .allowed
    }
}
