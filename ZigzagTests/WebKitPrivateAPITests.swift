import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// The non-public WebKit calls in `WebKitPrivateAPI`. Each selector can vanish in a WebKit update: every one is
/// checked first, and with it simulated as unanswered the feature keeps its safe fallback instead of raising.
@MainActor
@Suite(.serialized)
struct WebKitPrivateAPITests {
    private func withUnavailable<T>(_ selectors: Set<String>, _ body: () async throws -> T) async rethrows -> T {
        try await WebKitPrivateAPI.$debugUnavailable.withValue(selectors, operation: body)
    }

    static func ephemeralConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        return configuration
    }

    private static func viewScale(of webView: WKWebView) -> Double? {
        (webView.value(forKey: "viewScale") as? NSNumber)?.doubleValue
    }

    private final class Hit: NSObject {
        @objc var absoluteLinkURL: URL?
    }

    @Test func anAlternateErrorNeedsBothWebKitMethods() async {
        let page = WKWebView(frame: .zero, configuration: Self.ephemeralConfiguration())
        let url = URL(string: "https://example.org/")!
        for missing in ["_loadAlternateHTMLString:baseURL:forUnreachableURL:", "_unreachableURL"] {
            await withUnavailable([missing]) {
                #expect(!WebKitPrivateAPI.loadAlternatePage("Offline", for: url, in: page))
                #expect(WebKitPrivateAPI.unreachableURL(of: page) == nil)
                #expect(!page.isLoading && page.url == nil)
            }
        }
    }

    @Test func onlyWebLinkLookupsArePreviewed() async {
        let hit = Hit()
        for address in ["https://example.org/page#section", "http://example.org/"] {
            hit.absoluteLinkURL = URL(string: address)
            #expect(WebKitPrivateAPI.previewURL(hit: hit, type: 1) == hit.absoluteLinkURL)
        }
        for type in [0, 2, 3, 4, 5, 99] {
            #expect(WebKitPrivateAPI.previewURL(hit: hit, type: type) == nil)
        }
        await withUnavailable(["absoluteLinkURL"]) {
            #expect(WebKitPrivateAPI.previewURL(hit: hit, type: 1) == nil)
        }
        for address in ["mailto:test@example.org", "tel:123", "javascript:void(0)", "file:///tmp", "https:relative"] {
            hit.absoluteLinkURL = URL(string: address)
            #expect(WebKitPrivateAPI.previewURL(hit: hit, type: 1) == nil)
        }
        #expect(WebKitPrivateAPI.previewURL(hit: NSObject(), type: 1) == nil)
    }

    @Test func previewRequiresCompatibleWebKitAndAppKit() async {
        for name in ["_immediateActionAnimationControllerForHitTestResult:withType:userData:", "absoluteLinkURL",
                     "recognizerDidCompleteAnimation:", "recognizerDidCancelAnimation:"] {
            await withUnavailable([name]) {
                #expect(WebKitPrivateAPI.linkPreviewProtocol() == nil)
            }
        }
        if let proto = WebKitPrivateAPI.linkPreviewProtocol() {
            #expect(WebKitPrivateAPI.linkPreviewInstalled)
            #expect(LinkPreviewAction(clearIndicator: {}, open: {}).conforms(to: proto))
        }
    }

    @Test func previewRequiresIndicatorCleanup() async {
        let view = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 500),
                                  configuration: Self.ephemeralConfiguration())
        let window = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        await withUnavailable(["_clearImmediateActionState"]) {
            #expect(WebKitPrivateAPI.linkPreviewCleanup(in: view) == nil)
        }
        if view.gestureRecognizers.contains(where: { $0.delegate.map { NSStringFromClass(type(of: $0)) } == "WKImmediateActionController" }) {
            let cleanup = WebKitPrivateAPI.linkPreviewCleanup(in: view)
            #expect(cleanup != nil)
            cleanup?()
        }
    }

    @Test func previewClearsTheIndicatorOnceBeforeOpening() {
        var events: [String] = []
        let recognizer = NSObject()
        func action() -> LinkPreviewAction {
            LinkPreviewAction(clearIndicator: { events.append("clear") }) { events.append("open") }
        }
        let cancelled = action()
        cancelled.recognizerDidCancelAnimation(recognizer)
        cancelled.recognizerDidCompleteAnimation(recognizer)
        let completed = action()
        #expect(events.isEmpty)
        completed.recognizerDidCompleteAnimation(recognizer)
        completed.recognizerDidCompleteAnimation(recognizer)
        #expect(events == ["clear", "open"])
    }

    // MARK: Power and data-sharing setup

    /// Without `setProcessPool:`, a configuration keeps its own pool rather than failing at set-up (#653).
    @Test func aMissingProcessPoolSetterKeepsEachConfigurationsOwnPool() async throws {
        let configuration = WKWebViewConfiguration()
        let own = try #require(configuration.value(forKey: "processPool") as AnyObject?)
        let shared = WebKitPrivateAPI.processPool
        #expect(own !== shared)
        try await withUnavailable(["setProcessPool:"]) {
            WebKitSetup.share(configuration)
            #expect(configuration.value(forKey: "processPool") as AnyObject? === own)
            #expect(WebKitPrivateAPI.processPool(of: configuration) === own)
            let made = WebKitSetup.newConfiguration()
            let madePool = try #require(WebKitPrivateAPI.processPool(of: made))
            #expect(madePool !== shared)
        }
    }

    /// Without `processPool`, a page isn't attached to a pool that can't be read, and nothing is raised.
    @Test func aMissingProcessPoolGetterLeavesLocationUnattached() async {
        let configuration = WebKitSetup.newConfiguration()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let before = PageLocation.attachedPools
        await withUnavailable(["processPool"]) {
            #expect(WebKitPrivateAPI.processPool(of: configuration) == nil)
            PageLocation.attach(toPoolOf: webView)
        }
        #expect(PageLocation.attachedPools == before)
    }

    /// Without `_setLinkedOnOrAfterEverything`, sharing user-script sources does nothing and doesn't raise.
    @Test func aMissingSourceSharingCallIsHarmless() async {
        await withUnavailable(["_setLinkedOnOrAfterEverything"]) {
            WebKitSetup.shareUserScriptSources()
        }
    }

    // MARK: Private preferences and page policies

    /// Without `_setAutoplayPolicy:`, the page keeps WebKit's default autoplay policy.
    @Test func aMissingAutoplaySetterKeepsTheDefaultPolicy() async throws {
        let defaultPolicy = (WKWebpagePreferences().value(forKey: "autoplayPolicy") as? Int) ?? 0
        let preferences = WKWebpagePreferences()
        await withUnavailable(["_setAutoplayPolicy:"]) {
            WebKitSetup.autoplayWithoutSound(preferences)
        }
        #expect((preferences.value(forKey: "autoplayPolicy") as? Int) == defaultPolicy)
        let available = WKWebpagePreferences()
        WebKitSetup.autoplayWithoutSound(available)
        #expect((available.value(forKey: "autoplayPolicy") as? Int) == 2)
    }

    /// A private preference keeps its default without its setter; a missing getter skips only the equal-value check.
    @Test func privatePreferencesFallBackWhenTheirSelectorsAreMissing() async throws {
        let key = "developerExtrasEnabled"
        let missing = WKPreferences()
        let before = try #require(missing.value(forKey: key) as? Bool)
        await withUnavailable(["_setDeveloperExtrasEnabled:"]) {
            #expect(!WebKitSetup.hasPreference(key))
            WebKitSetup.setIfAvailable(!before, key: key, in: missing)
        }
        #expect(missing.value(forKey: key) as? Bool == before)
        #expect(missing.responds(to: NSSelectorFromString("_developerExtrasEnabled")))

        let getterless = WKPreferences()
        let initial = try #require(getterless.value(forKey: key) as? Bool)
        await withUnavailable(["_developerExtrasEnabled"]) {
            #expect(WebKitSetup.hasPreference(key))
            WebKitSetup.setIfAvailable(!initial, key: key, in: getterless)
        }
        #expect(getterless.value(forKey: key) as? Bool == !initial)

        let normal = WKPreferences()
        WebKitSetup.setIfAvailable(true, key: key, in: normal)
        #expect(normal.value(forKey: key) as? Bool == true)
        WebKitSetup.setIfAvailable(false, key: key, in: normal)
        #expect(normal.value(forKey: key) as? Bool == false)
    }

    /// Without `_isUserInitiated`, pop-up policy falls back to the input Zigzag saw itself instead of raising.
    @Test func aMissingUserGestureSelectorFallsBackToTheInputItSaw() async throws {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: Self.ephemeralConfiguration())
        let catcher = ActionCatcher()
        webView.navigationDelegate = catcher
        await catcher.capture(from: webView)
        let action = try #require(catcher.action)
        #expect(WebKitPrivateAPI.isUserInitiated(action) != nil)
        await withUnavailable(["_isUserInitiated"]) {
            #expect(WebKitPrivateAPI.isUserInitiated(action) == nil)
            let fallback: Bool = {
                guard let event = NSApp.currentEvent, ProcessInfo.processInfo.systemUptime - event.timestamp < 1 else { return false }
                return [.leftMouseUp, .leftMouseDown, .otherMouseUp, .keyDown].contains(event.type)
            }()
            #expect(PopupNotice.isUserInitiated(action) == fallback)
        }
    }

    /// Without `_isRedirect`, a redirect is treated as the click it began with instead of raising.
    @Test func aMissingRedirectSelectorReportsNil() async throws {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: Self.ephemeralConfiguration())
        let catcher = ActionCatcher()
        webView.navigationDelegate = catcher
        await catcher.capture(from: webView)
        let action = try #require(catcher.action)
        #expect(WebKitPrivateAPI.isRedirect(action) == false)
        await withUnavailable(["_isRedirect"]) {
            #expect(WebKitPrivateAPI.isRedirect(action) == nil)
        }
    }

    // MARK: Web process and site data

    /// Without `_webProcessIdentifier`, callers see no process instead of guessing one.
    @Test func aMissingProcessIdentifierReportsNil() async {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: Self.ephemeralConfiguration())
        await withUnavailable(["_webProcessIdentifier"]) {
            #expect(WebKitPrivateAPI.webProcessIdentifier(of: webView) == nil)
            #expect(EnergyWatch.processID(of: webView) == nil)
        }
    }

    /// Without the size-computing fetch, or its `_dataSize`/`totalSize` calls, Settings lists sites without sizes.
    @Test func siteDataSizesFallBackWhenTheirSelectorsAreMissing() async throws {
        let (store, webView) = try await Self.storeWithLocalStorage()
        defer { webView.stopLoading() }
        let data = WebKitSiteData(store: store)
        for _ in 0..<20 {
            if await data.sizes()["site.example"] != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(await data.sizes()["site.example"] != nil)
        await withUnavailable(["_fetchDataRecordsOfTypes:withOptions:completionHandler:"]) {
            #expect(await WebKitPrivateAPI.dataRecordsWithSizes(of: store) == nil)
            #expect(await data.sizes().isEmpty)
        }
        await withUnavailable(["_dataSize"]) {
            #expect(await data.sizes().isEmpty)
        }
        await withUnavailable(["totalSize"]) {
            #expect(await data.sizes().isEmpty)
        }
    }

    private static func storeWithLocalStorage() async throws -> (WKWebsiteDataStore, WKWebView) {
        let store = WKWebsiteDataStore.nonPersistent()
        let configuration = ephemeralConfiguration()
        configuration.websiteDataStore = store
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
        webView.loadHTMLString("<script>localStorage.setItem('k','v'); document.cookie='c=d'</script>", baseURL: URL(string: "https://site.example/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("localStorage.getItem('k')")) as? String == "v" { break }
        }
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        #expect(!records.isEmpty)
        return (store, webView)
    }

    // MARK: Drawing and page scale

    /// A missing background setter leaves WebKit's ground as it was; a missing getter only skips the equal check.
    @Test func backgroundDrawingFallsBackWhenItsSelectorsAreMissing() async {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: Self.ephemeralConfiguration())
        #expect(WebKitPrivateAPI.drawsBackground(of: webView) == true)
        await withUnavailable(["_drawsBackground"]) {
            #expect(WebKitPrivateAPI.drawsBackground(of: webView) == nil)
            WebKitPrivateAPI.setDrawsBackground(false, of: webView)
        }
        #expect(webView.value(forKey: "drawsBackground") as? Bool == false)
        await withUnavailable(["_setDrawsBackground:"]) {
            #expect(WebKitPrivateAPI.drawsBackground(of: webView) == false)
            WebKitPrivateAPI.setDrawsBackground(true, of: webView)
        }
        #expect(webView.value(forKey: "drawsBackground") as? Bool == false)
        await withUnavailable(["_setDrawsBackground:", "_drawsBackground"]) {
            WebKitPrivateAPI.setDrawsBackground(true, of: webView)
        }
        #expect(webView.value(forKey: "drawsBackground") as? Bool == false)
    }

    /// Without the view-scale pair, reads are nil, writes are no-ops, and cards don't scale a page.
    @Test func viewScaleFallsBackWhenItsSelectorsAreMissing() async throws {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: Self.ephemeralConfiguration())
        #expect(WebKitPrivateAPI.canScale(webView))
        WebKitPrivateAPI.setViewScale(0.5, of: webView)
        #expect(abs((Self.viewScale(of: webView) ?? 0) - 0.5) < 0.0001)
        await withUnavailable(["_viewScale"]) {
            #expect(!WebKitPrivateAPI.canScale(webView))
            #expect(WebKitPrivateAPI.viewScale(of: webView) == nil)
            WebKitPrivateAPI.setViewScale(1, of: webView)
            #expect(!PageCardView.canScale(webView))
        }
        #expect(abs((Self.viewScale(of: webView) ?? 0) - 0.5) < 0.0001)
        await withUnavailable(["_setViewScale:"]) {
            #expect(!WebKitPrivateAPI.canScale(webView))
            WebKitPrivateAPI.setViewScale(0.25, of: webView)
            #expect(!PageCardView.canScale(webView))
        }
        #expect(abs((Self.viewScale(of: webView) ?? 0) - 0.5) < 0.0001)
    }

    /// A page larger than its card is cut to the room when either view-scale call is missing.
    @Test(arguments: ["_viewScale", "_setViewScale:"])
    func aSizedPageIsCutToItsRoomWithoutViewScale(selector: String) async {
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        let tab = Tab(url: nil, spaceID: UUID())
        defer { tab.close() }
        let webView = tab.ensureWebView()
        card.show(webView)
        await withUnavailable([selector]) {
            card.pageSize = CGSize(width: 1440, height: 900)
            card.layoutSubtreeIfNeeded()
            #expect(card.pageScale == 1)
            #expect(tab.pageHolder?.frame == NSRect(x: 0, y: 0, width: 1000, height: 700))
            #expect(abs((Self.viewScale(of: webView) ?? 0) - 1) < 0.0001)
        }
    }

    // MARK: Quick Look's web page

    /// Without `pageSize`, Quick Look's page has no width to fit to; a plain web view has none either.
    @Test func quickLookPageSizeFallsBackWhenMissing() async {
        let quickLook = QuickLookWebViewStub()
        #expect(WebKitPrivateAPI.quickLookPageSize(of: quickLook) == CGSize(width: 800, height: 600))
        #expect(WebKitPrivateAPI.quickLookPageSize(of: WKWebView(frame: .zero)) == nil)
        await withUnavailable(["pageSize"]) {
            #expect(WebKitPrivateAPI.quickLookPageSize(of: quickLook) == nil)
        }
        quickLook.pageSize = NSValue(size: CGSize(width: 0, height: 600))
        #expect(WebKitPrivateAPI.quickLookPageSize(of: quickLook) == nil)
    }

    /// Without `scale` or `setScale:`, Quick Look's column isn't scaled, and reading or writing it doesn't raise.
    @Test func quickLookColumnScaleFallsBackWhenItsSelectorsAreMissing() async {
        let column = QuickLookColumnStub(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        #expect(WebKitPrivateAPI.canScaleQuickLookColumn(column))
        #expect(WebKitPrivateAPI.quickLookScale(of: column) == 1)
        WebKitPrivateAPI.setQuickLookScale(2, on: column)
        #expect(column.scale == 2)
        await withUnavailable(["scale"]) {
            #expect(!WebKitPrivateAPI.canScaleQuickLookColumn(column))
            #expect(WebKitPrivateAPI.quickLookScale(of: column) == nil)
            WebKitPrivateAPI.setQuickLookScale(0.5, on: column)
        }
        #expect(column.scale == 2)
        await withUnavailable(["setScale:"]) {
            #expect(!WebKitPrivateAPI.canScaleQuickLookColumn(column))
            WebKitPrivateAPI.setQuickLookScale(0.5, on: column)
        }
        #expect(column.scale == 2)
    }

    // MARK: PDFs

    /// Without `_getMainResourceDataWithCompletionHandler:`, WebKit's bytes are unavailable and the viewer fetches
    /// the file itself.
    @Test func mainResourceDataFallsBackToTheViewersOwnFetch() async throws {
        let body = Data("%PDF-1.4 zigzag".utf8)
        let server = try LocalPageServer { _, path in
            path == "/a.pdf" ? LocalPageServer.Reply(headers: ["Content-Type": "text/plain"], body: body) : nil
        }
        let base = try await server.start()
        defer { server.stop() }
        let url = base.appendingPathComponent("a.pdf")
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 300), configuration: Self.ephemeralConfiguration())
        webView.load(URLRequest(url: url))
        for _ in 0..<200 {
            try await Task.sleep(for: .milliseconds(25))
            if webView.url == url, !webView.isLoading { break }
        }
        #expect(webView.url == url)
        let loaded = try #require(await WebKitPrivateAPI.mainResourceData(of: webView))
        #expect(loaded == body)
        try await withUnavailable(["_getMainResourceDataWithCompletionHandler:"]) {
            #expect(await WebKitPrivateAPI.mainResourceData(of: webView) == nil)
            let fetched = try #require(await PDFViewerView.load(url, from: webView, userAgent: nil))
            #expect(fetched == body)
        }
    }

    /// Without `_setUUID:`, an own-helper PDF connection can't be made; only the explicit shared test helper is.
    @Test func aMissingUUIDSetterFailsClosedForOwnPDFHelpers() async {
        let normal = NSXPCConnection(serviceName: PDFService.name)
        #expect(WebKitPrivateAPI.ownInstanceUUID(for: normal) != nil)
        await withUnavailable(["_setUUID:"]) {
            let connection = NSXPCConnection(serviceName: PDFService.name)
            #expect(WebKitPrivateAPI.ownInstanceUUID(for: connection) == nil)
            #expect(XPCPDFLink(serviceName: PDFService.name) == nil)
            #expect(XPCPDFLink(serviceName: PDFService.name, ownHelper: false) != nil)
        }
    }
}

/// A navigation delegate that cancels its first navigation and hands back the action for inspection.
private final class ActionCatcher: NSObject, WKNavigationDelegate {
    var action: WKNavigationAction?
    private var done: CheckedContinuation<Void, Never>?

    func capture(from webView: WKWebView) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            done = continuation
            webView.loadHTMLString("<p>capture</p>", baseURL: URL(string: "https://example.com/"))
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard action == nil else { decisionHandler(.allow); return }
        action = navigationAction
        decisionHandler(.cancel)
        done?.resume()
        done = nil
    }
}

/// The page size Quick Look's own web view gives its page.
private final class QuickLookWebViewStub: WKWebView {
    @objc dynamic var pageSize = NSValue(size: CGSize(width: 800, height: 600))

    override init(frame: NSRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
    }

    required init?(coder: NSCoder) {
        fatalError("not used in tests")
    }

    convenience init() {
        self.init(frame: .zero, configuration: WebKitPrivateAPITests.ephemeralConfiguration())
    }
}

/// The zoom column Quick Look centers its page in.
private final class QuickLookColumnStub: NSView {
    @objc dynamic var scale: CGFloat = 1
}
