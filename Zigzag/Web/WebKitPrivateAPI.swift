import AppKit
import os
import WebKit

/// The WebKit calls Zigzag makes outside its public API, in one place. Each asks whether the object still answers its
/// selector before calling it, and says what Zigzag does when WebKit stops: a missing call never raises or guesses
/// another type. A new macOS or WebKit release needs its changes checked here, not across unrelated features.
nonisolated enum WebKitPrivateAPI {
    #if DEBUG
    /// For tests: selectors treated as unanswered, as if WebKit no longer had them.
    @TaskLocal static var debugUnavailable: Set<String> = []
    #endif

    private static func answers(_ object: AnyObject, _ name: String) -> Bool {
        #if DEBUG
        if debugUnavailable.contains(name) { return false }
        #endif
        return object.responds(to: NSSelectorFromString(name))
    }

    private static func answers(_ type: NSObject.Type, _ name: String) -> Bool {
        #if DEBUG
        if debugUnavailable.contains(name) { return false }
        #endif
        return type.instancesRespond(to: NSSelectorFromString(name))
    }

    // MARK: Power and data-sharing setup

    /// The one process pool every web view shares; nil where WebKit has no `WKProcessPool`. WebKit objects are made
    /// and used on the main thread; the pool itself never changes.
    nonisolated(unsafe) static let processPool: NSObject? = (NSClassFromString("WKProcessPool") as? NSObject.Type)?.init()

    /// Puts `configuration` in the shared process pool. Where WebKit no longer answers `setProcessPool:`, the
    /// configuration keeps its own pool: tabs still work, just with a pool each (#653).
    static func shareProcessPool(_ configuration: WKWebViewConfiguration) {
        guard let processPool, answers(configuration, "setProcessPool:") else { return }
        configuration.setValue(processPool, forKey: "processPool")
    }

    /// The process pool a made web view is using. Where WebKit no longer answers `processPool`, nil: callers that
    /// attach to it leave it alone.
    static func processPool(of configuration: WKWebViewConfiguration) -> AnyObject? {
        guard answers(configuration, "processPool") else { return nil }
        return configuration.value(forKey: "processPool") as AnyObject?
    }

    /// Shares one copy of each user script's source between page processes on macOS 27 (Safari does, #485). Where the
    /// selector is gone, each process gets its own copy as before; nothing else changes.
    static func shareUserScriptSources() {
        // A class method: asked before any pool is made, as the instance doesn't answer it.
        guard #available(macOS 27, *), let pool = NSClassFromString("WKProcessPool") as AnyObject?,
              answers(pool, "_setLinkedOnOrAfterEverything") else { return }
        _ = pool.perform(NSSelectorFromString("_setLinkedOnOrAfterEverything"))
    }

    // MARK: Private preferences and page policies

    /// Media with sound waits for a click or key, muted media still plays: WebKit's `_WKWebsiteAutoplayPolicyAllowWithoutSound`,
    /// set through `_setAutoplayPolicy:`. Where WebKit doesn't answer it, the page keeps WebKit's default policy.
    static func autoplayWithoutSound(_ preferences: WKWebpagePreferences) {
        guard answers(preferences, "_setAutoplayPolicy:") else { return }
        preferences.setValue(2, forKey: "autoplayPolicy")
    }

    /// Whether one page can load without some of its web view's content rule lists.
    static var canLeaveOutRuleLists: Bool { answers(WKWebpagePreferences.self, "_setContentRuleListsEnabled:exceptions:") }

    /// Loads a page without the content rule lists of these names, keeping any others
    /// (`_setContentRuleListsEnabled:exceptions:`). It goes with the page, not its web view. Where WebKit doesn't
    /// answer it, the page has every list its web view has.
    static func leaveOutRuleLists(_ names: Set<String>, of preferences: WKWebpagePreferences) {
        let name = "_setContentRuleListsEnabled:exceptions:"
        guard answers(preferences, name) else { return }
        typealias SetEnabled = @convention(c) (AnyObject, Selector, Bool, NSSet) -> Void
        let selector = NSSelectorFromString(name)
        unsafeBitCast(preferences.method(for: selector), to: SetEnabled.self)(preferences, selector, true, names as NSSet)
    }

    private static func setterName(for key: String) -> String {
        "_set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
    }

    /// Whether this WebKit has a private preference with this key (`_set<Key>:`).
    static func hasPreference(_ key: String) -> Bool {
        answers(WKPreferences.self, setterName(for: key))
    }

    /// Sets a private WebKit preference if WebKit still answers its setter, and only when it differs (reading through
    /// the getter when that is there too). Once the setter is gone, the preference keeps WebKit's default.
    static func setPreferenceIfAvailable(_ on: Bool, key: String, in preferences: WKPreferences) {
        guard hasPreference(key), answers(preferences, setterName(for: key)) else { return }
        if answers(preferences, "_" + key), preferences.value(forKey: key) as? Bool == on { return }
        preferences.setValue(on, forKey: key)
    }

    /// WebKit's own record of whether a click or a key started a navigation (`_isUserInitiated`). Nil where WebKit
    /// no longer answers it, so the caller falls back to the input it saw itself.
    static func isUserInitiated(_ action: WKNavigationAction) -> Bool? {
        guard answers(action, "_isUserInitiated") else { return nil }
        return action.value(forKey: "_isUserInitiated") as? Bool
    }

    /// Whether a server's redirect sent a navigation on, which keeps the type and the click it began with
    /// (`_isRedirect`). Nil where WebKit no longer answers it: it's treated as the click itself then.
    static func isRedirect(_ action: WKNavigationAction) -> Bool? {
        guard answers(action, "_isRedirect") else { return nil }
        return action.value(forKey: "_isRedirect") as? Bool
    }

    // MARK: Web process and site data

    /// The web content process showing a page, or 0 when it has none. Nil where WebKit no longer answers
    /// `_webProcessIdentifier`, so callers can't track or blame a process they can't see.
    static func webProcessIdentifier(of webView: WKWebView) -> Int32? {
        guard answers(webView, "_webProcessIdentifier"),
              let value = webView.value(forKey: "_webProcessIdentifier") else { return nil }
        if let number = value as? NSNumber { return number.int32Value }
        return value as? Int32
    }

    /// WebKit's records with their sizes computed (`_fetchDataRecordsOfTypes:withOptions:completionHandler:`,
    /// _WKWebsiteDataStoreFetchOptionComputeSizes). Nil where WebKit doesn't answer it; Settings then lists the sites
    /// without sizes.
    @MainActor
    static func dataRecordsWithSizes(of store: WKWebsiteDataStore) async -> [WKWebsiteDataRecord]? {
        let name = "_fetchDataRecordsOfTypes:withOptions:completionHandler:"
        guard answers(store, name), let method = class_getInstanceMethod(type(of: store), NSSelectorFromString(name)) else { return nil }
        typealias Fetch = @convention(c) (AnyObject, Selector, NSSet, UInt, @escaping @convention(block) (NSArray) -> Void) -> Void
        let selector = NSSelectorFromString(name)
        let fetch = unsafeBitCast(method_getImplementation(method), to: Fetch.self)
        let types = WKWebsiteDataStore.allWebsiteDataTypes() as NSSet
        return await withCheckedContinuation { done in
            fetch(store, selector, types, 1 << 0) { array in
                done.resume(returning: array.compactMap { $0 as? WKWebsiteDataRecord })
            }
        }
    }

    /// One record's data size, from `_dataSize`'s `totalSize`. Nil where either is gone, leaving that site unsized.
    static func dataSize(of record: WKWebsiteDataRecord) -> Int64? {
        guard answers(record, "_dataSize"),
              let size = record.value(forKey: "_dataSize") as? NSObject,
              answers(size, "totalSize"),
              let total = size.value(forKey: "totalSize") as? NSNumber else { return nil }
        return total.int64Value
    }

    // MARK: Which page

    /// The address of the page the web view holds, never one still on its way as `url` can be. Nil where WebKit no
    /// longer says (`_committedURL`).
    @MainActor static func committedURL(of webView: WKWebView) -> URL? {
        guard answers(webView, "_committedURL") else { return nil }
        return webView.value(forKey: "_committedURL") as? URL
    }

    /// The navigation a main-frame action is of. Nil for a frame's, or where WebKit no longer says
    /// (`_mainFrameNavigation`).
    @MainActor static func mainFrameNavigation(of action: WKNavigationAction) -> WKNavigation? {
        guard answers(action, "_mainFrameNavigation") else { return nil }
        return action.value(forKey: "_mainFrameNavigation") as? WKNavigation
    }

    /// During a provisional failure, WebKit can fill the history entry being visited without adding a new one.
    /// Require its way of identifying that document too. Without either call, use the usual simulated request.
    @MainActor static func loadAlternatePage(_ html: String, for url: URL, in webView: WKWebView) -> Bool {
        let name = "_loadAlternateHTMLString:baseURL:forUnreachableURL:"
        guard answers(webView, name), answers(webView, "_unreachableURL") else { return false }
        let selector = NSSelectorFromString(name)
        typealias Load = @convention(c) (AnyObject, Selector, NSString, NSURL, NSURL) -> Void
        let load = unsafeBitCast(webView.method(for: selector), to: Load.self)
        // A nil base would make Try Again reload about:blank.
        load(webView, selector, html as NSString, url as NSURL, url as NSURL)
        return true
    }

    /// Only an alternate document carries WebKit's unreachable URL. A real response at the same address has none.
    @MainActor static func unreachableURL(of webView: WKWebView) -> URL? {
        guard answers(webView, "_unreachableURL") else { return nil }
        return webView.value(forKey: "_unreachableURL") as? URL
    }

    // MARK: Drawing and page scale

    /// Whether the web view draws WebKit's own background. Nil where WebKit no longer answers `_drawsBackground`.
    static func drawsBackground(of webView: WKWebView) -> Bool? {
        guard answers(webView, "_drawsBackground") else { return nil }
        return webView.value(forKey: "drawsBackground") as? Bool
    }

    /// Sets whether the web view draws WebKit's own background (`_setDrawsBackground:`). Where that is gone, the
    /// page keeps WebKit's white ground instead of crashing. A missing getter just skips the "already so" check.
    static func setDrawsBackground(_ draws: Bool, of webView: WKWebView) {
        guard answers(webView, "_setDrawsBackground:") else { return }
        if let now = drawsBackground(of: webView), now == draws { return }
        webView.setValue(draws, forKey: "drawsBackground")
    }

    /// Whether WebKit has the view scale (`_viewScale` and `_setViewScale:`): a page larger than its card is fitted
    /// by scaling it. Without both, cards show it cut to their room as before (#141).
    static func canScale(_ webView: WKWebView?) -> Bool {
        guard let webView else { return false }
        return answers(webView, "_viewScale") && answers(webView, "_setViewScale:")
    }

    /// A page's view scale, or nil where WebKit no longer answers `_viewScale`.
    static func viewScale(of webView: WKWebView) -> CGFloat? {
        guard answers(webView, "_viewScale") else { return nil }
        let value = webView.value(forKey: "viewScale")
        if let scale = value as? CGFloat { return scale }
        return (value as? NSNumber).map { CGFloat($0.doubleValue) }
    }

    /// Gives a page its view scale (`_setViewScale:`), only when it changes; a no-op without both calls.
    static func setViewScale(_ scale: CGFloat, of webView: WKWebView) {
        guard canScale(webView) else { return }
        if let now = viewScale(of: webView), abs(now - scale) <= 0.0001 { return }
        webView.setValue(scale, forKey: "viewScale")
    }

    // MARK: Quick Look's web page

    /// The page size Quick Look gives its web page, as laid out at 100%, or nil where it isn't there.
    static func quickLookPageSize(of webView: WKWebView) -> CGSize? {
        guard answers(webView, "pageSize"), let size = (webView.value(forKey: "pageSize") as? NSValue)?.sizeValue,
              size.width > 1 else { return nil }
        return size
    }

    /// Whether Quick Look's zoom column can be read and resized.
    static func canScaleQuickLookColumn(_ column: NSView) -> Bool {
        answers(column, "scale") && answers(column, "setScale:")
    }

    /// Quick Look's zoom column's scale, or nil where it isn't there.
    static func quickLookScale(of column: NSView) -> CGFloat? {
        guard answers(column, "scale"), let number = column.value(forKey: "scale") as? NSNumber else { return nil }
        return CGFloat(number.doubleValue)
    }

    /// Sets Quick Look's zoom column's scale, only when it changes; a no-op without both calls.
    static func setQuickLookScale(_ scale: CGFloat, on column: NSView) {
        guard canScaleQuickLookColumn(column) else { return }
        if let now = quickLookScale(of: column), abs(now - scale) <= 0.0001 { return }
        column.setValue(scale, forKey: "scale")
    }

    // MARK: PDFs

    /// The bytes WebKit loaded for a page (`_getMainResourceDataWithCompletionHandler:`). Nil where WebKit no longer
    /// answers it or has none, so the PDF viewer fetches the file itself.
    static func mainResourceData(of webView: WKWebView) async -> Data? {
        let name = "_getMainResourceDataWithCompletionHandler:"
        guard answers(webView, name) else { return nil }
        let selector = NSSelectorFromString(name)
        typealias Call = @convention(c) (AnyObject, Selector, @escaping @convention(block) (NSData?, NSError?) -> Void) -> Void
        let call = unsafeBitCast(webView.method(for: selector), to: Call.self)
        return await withCheckedContinuation { continuation in
            let once = OSAllocatedUnfairLock(initialState: false)
            call(webView, selector) { data, _ in
                guard once.withLock({ done in defer { done = true }; return !done }) else { return }
                continuation.resume(returning: data as Data?)
            }
        }
    }

    /// Gives an XPC connection a UUID before it starts, so its helper is its own (`_setUUID:`). Nil where Foundation
    /// no longer answers it: the PDF then fails over to WebKit's viewer instead of sharing a helper.
    nonisolated static func ownInstanceUUID(for connection: NSXPCConnection) -> UUID? {
        let name = "_setUUID:"
        guard answers(connection, name) else { return nil }
        let selector = NSSelectorFromString(name)
        let uuid = UUID()
        typealias Call = @convention(c) (AnyObject, Selector, NSUUID) -> Void
        unsafeBitCast(connection.method(for: selector), to: Call.self)(connection, selector, uuid as NSUUID)
        return uuid
    }

    // MARK: Tracking prevention

    /// Revocation must reach the network process even when it removes the last interaction.
    /// Leave WebKit's default cookie policy intact if any part of that round trip is unavailable.
    static var supportsCookieExceptions: Bool {
        answers(WKWebsiteDataStore.self, "_setResourceLoadStatisticsEnabled:") &&
        answers(WKWebsiteDataStore.self, "_setThirdPartyCookieBlockingMode:onlyOnSitesWithoutUserInteraction:completionHandler:") &&
        answers(WKHTTPCookieStore.self, "_setCookieAcceptPolicy:completionHandler:") &&
        answers(WKWebsiteDataStore.self, "_logUserInteraction:completionHandler:") &&
        answers(WKWebsiteDataStore.self, "_scheduleCookieBlockingUpdate:") &&
        answers(WKWebsiteDataStore.self, "_setPrevalentDomain:completionHandler:")
    }

    /// Tells WebKit a site was used as the first party, as clicking in its pages does. Its tracking prevention then
    /// lets third-party cookies through on that site as its own list decides. A no-op where WebKit doesn't answer the
    /// selector; `completion` runs once WebKit has applied it.
    static func logUserInteraction(for url: URL, in store: WKWebsiteDataStore, completion: @escaping () -> Void = {}) {
        guard supportsCookieExceptions, answers(store, "_logUserInteraction:completionHandler:") else { completion(); return }
        let selector = NSSelectorFromString("_logUserInteraction:completionHandler:")
        typealias Log = @convention(c) (AnyObject, Selector, NSURL, @escaping @convention(block) () -> Void) -> Void
        unsafeBitCast(store.method(for: selector), to: Log.self)(store, selector, url as NSURL, completion)
    }

    /// WebKit groups these records by registrable domain. Restrict both the lookup and removal
    /// to this one data type so removing an exception leaves cookies and other site data alone.
    static let trackingStatisticsType = "_WKWebsiteDataTypeResourceLoadStatistics"

    @MainActor static func clearResourceLoadStatistics(in store: WKWebsiteDataStore, domains: Set<String>) async {
        guard !domains.isEmpty else { return }
        let types: Set<String> = [trackingStatisticsType]
        let records = await store.dataRecords(ofTypes: types)
        let affected = records.filter { domains.contains($0.displayName.lowercased()) }
        guard !affected.isEmpty else { return }
        await store.removeData(ofTypes: types, for: affected)

        // Removing records alone leaves the network process using its old cookie policy.
        // WebKit skips the network update if both lists are empty. Temporarily block a
        // unique .invalid host so the last revocation reaches the network process too.
        // No page loads and no user interaction is logged for this host.
        let name = "_scheduleCookieBlockingUpdate:"
        guard answers(store, name) else { return }
        let selector = NSSelectorFromString(name)
        let temporary = await temporaryBlockingRecord(in: store)
        typealias Update = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
        let update = unsafeBitCast(store.method(for: selector), to: Update.self)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            update(store, selector) { done.resume() }
        }
        if let temporary {
            let matches = await store.dataRecords(ofTypes: types).filter { $0.displayName == temporary }
            if !matches.isEmpty { await store.removeData(ofTypes: types, for: matches) }
        }
    }

    @MainActor private static func temporaryBlockingRecord(in store: WKWebsiteDataStore) async -> String? {
        let name = "_setPrevalentDomain:completionHandler:"
        guard answers(store, name) else { return nil }
        let host = UUID().uuidString.lowercased() + ".invalid"
        guard let url = URL(string: "https://" + host) else { return nil }
        let selector = NSSelectorFromString(name)
        typealias Mark = @convention(c) (AnyObject, Selector, NSURL, @escaping @convention(block) () -> Void) -> Void
        let mark = unsafeBitCast(store.method(for: selector), to: Mark.self)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            mark(store, selector, url as NSURL) { done.resume() }
        }
        return host
    }
}

// MARK: Link Look Up (macOS)

extension WebKitPrivateAPI {
    private static let immediateAction = "_immediateActionAnimationControllerForHitTestResult:withType:userData:"
    private static let linkGetter = "absoluteLinkURL"

    /// Install only on our subclass, leaving WKWebView untouched if any signature changes.
    @MainActor static let linkPreviewInstalled: Bool = {
        guard let proto = linkPreviewProtocol(),
              let method = class_getInstanceMethod(BrowserWebView.self, #selector(BrowserWebView.zzImmediateAction(_:type:userData:))),
              class_conformsToProtocol(LinkPreviewAction.self, proto) || class_addProtocol(LinkPreviewAction.self, proto)
        else { return false }
        return class_addMethod(BrowserWebView.self, NSSelectorFromString(immediateAction),
                               method_getImplementation(method), method_getTypeEncoding(method))
    }()

    @MainActor static func linkPreviewProtocol() -> Protocol? {
        func encoding(_ cls: AnyClass, _ selector: Selector) -> String? {
            guard let method = class_getInstanceMethod(cls, selector), let types = method_getTypeEncoding(method) else { return nil }
            return String(cString: types)
        }
        guard answers(WKWebView.self, immediateAction),
              encoding(WKWebView.self, NSSelectorFromString(immediateAction)) == "@40@0:8@16q24@32",
              let hit = NSClassFromString("_WKHitTestResult") as? NSObject.Type, answers(hit, linkGetter),
              encoding(hit, NSSelectorFromString(linkGetter)) == "@16@0:8",
              let proto = NSProtocolFromString("NSImmediateActionAnimationController") else { return nil }
        for selector in [#selector(LinkPreviewAction.recognizerDidCompleteAnimation(_:)),
                         #selector(LinkPreviewAction.recognizerDidCancelAnimation(_:))] {
            guard answers(LinkPreviewAction.self, NSStringFromSelector(selector)),
                  let types = protocol_getMethodDescription(proto, selector, false, true).types,
                  String(cString: types) == encoding(LinkPreviewAction.self, selector) else { return nil }
        }
        return proto
    }

    /// WebKit installs a permanent text indicator before asking for our controller. Normally
    /// menuItemDidClose: clears it, but the Quick Look menu never opens when Mini takes its place.
    @MainActor static func linkPreviewCleanup(in view: WKWebView) -> (() -> Void)? {
        let name = "_clearImmediateActionState"
        let selector = NSSelectorFromString(name)
        guard let type = NSClassFromString("WKImmediateActionController") as? NSObject.Type,
              let controller = view.gestureRecognizers.compactMap({ $0.delegate as? NSObject })
                  .first(where: { $0.isKind(of: type) }),
              answers(controller, name),
              let method = class_getInstanceMethod(type, selector),
              let encoding = method_getTypeEncoding(method), String(cString: encoding) == "v16@0:8"
        else { return nil }
        return { [weak controller] in
            _ = controller?.perform(selector)
        }
    }

    /// The hit rectangle is in view coordinates. Older WebKit versions can use the gesture location instead.
    @MainActor static func linkAnchor(hit: NSObject?, in view: WKWebView) -> NSRect {
        let name = "elementBoundingBox"
        if let hit, answers(hit, name),
           let method = class_getInstanceMethod(type(of: hit), NSSelectorFromString(name)),
           let encoding = method_getTypeEncoding(method),
           String(cString: encoding) == "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8",
           let rect = (hit.value(forKey: name) as? NSValue)?.rectValue, rect.intersects(view.visibleRect) {
            return rect.intersection(view.visibleRect)
        }
        let point = view.window?.mouseLocationOutsideOfEventStream ?? .zero
        return NSRect(origin: view.convert(point, from: nil), size: .zero)
    }

    /// Only _WKImmediateActionLinkPreview. Text lookup, data detectors and other actions keep WebKit's controller.
    static func previewURL(hit: NSObject?, type: Int) -> URL? {
        guard type == 1, let hit, answers(hit, linkGetter),
              let url = hit.value(forKey: linkGetter) as? URL,
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

extension BrowserWebView {
    /// WebKit has already given the page a chance to prevent the default action. Returning nil keeps its default.
    @objc fileprivate func zzImmediateAction(_ hit: NSObject?, type: Int, userData: AnyObject?) -> AnyObject? {
        guard let url = WebKitPrivateAPI.previewURL(hit: hit, type: type) else { return nil }
        return linkPreview(for: url, anchor: WebKitPrivateAPI.linkAnchor(hit: hit, in: self))
    }
}

@MainActor
final class LinkPreviewAction: NSObject {
    private var open: (() -> Void)?

    init(clearIndicator: @escaping () -> Void, open: @escaping () -> Void) {
        // Clear synchronously before Mini changes focus, even if the source tab can no longer open it.
        // On cancellation WebKit clears the indicator itself.
        self.open = {
            clearIndicator()
            open()
        }
    }

    @objc func recognizerDidCancelAnimation(_ recognizer: AnyObject) { open = nil }

    @objc func recognizerDidCompleteAnimation(_ recognizer: AnyObject) {
        let action = open
        open = nil
        action?()
    }
}
