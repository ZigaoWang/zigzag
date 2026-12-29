import AppKit
import WebKit

/// History as a page in a tab, as in Chrome: zigzag://history. Served by Zigzag itself (never the network), in the
/// space's own accent, light or dark with the window. The page asks for its rows through a message only it can send.
@MainActor
enum HistoryPage {
    static let host = "history"
    static let url = URL(string: "\(InternalPage.scheme)://\(host)")!
    static let scheme = InternalPage.scheme

    static func isHistory(_ url: URL?) -> Bool { isInternal(url) && url?.host() == host }
    /// One of Zigzag's own pages (History, Settings): never a visit, never fetched from the network.
    static func isInternal(_ url: URL?) -> Bool { url?.scheme == scheme }
    /// Zigzag's own pages that are part of the app, not a document: History, the Archive, Settings, a folder's list
    /// and the blank under Quick Look. Light or dark with the window, as the sidebar and Settings' views are, never
    /// with the Mac alone.
    static func followsWindow(_ url: URL?) -> Bool {
        guard isInternal(url), let host = url?.host() else { return false }
        return host == "history" || host == ArchivePage.host || host == BookmarksPage.host || host == SettingsPage.host || host == FolderPage.host || host == QuickLookPage.host
    }

    /// Lets a page configuration show History. A configuration WebKit hands over for a popup already has it.
    static func attach(to configuration: WKWebViewConfiguration) {
        guard configuration.urlSchemeHandler(forURLScheme: scheme) == nil else { return }
        configuration.setURLSchemeHandler(SchemeHandler.shared, forURLScheme: scheme)
        configuration.userContentController.addScriptMessageHandler(Bridge.shared, contentWorld: .page, name: Bridge.messageName)
        configuration.userContentController.addScriptMessageHandler(ArchivePage.Bridge.shared, contentWorld: .page, name: ArchivePage.Bridge.messageName)
        configuration.userContentController.addScriptMessageHandler(BookmarksPage.Bridge.shared, contentWorld: .page, name: BookmarksPage.Bridge.messageName)
    }

    /// ⌘Y: the History tab this space has, or a new one. Private windows keep no
    /// History, so it opens in a normal window.
    static func open(in controller: BrowserWindowController) {
        _ = InternalPage.history.open(in: controller)
    }

    // MARK: Serving

    final class SchemeHandler: NSObject, WKURLSchemeHandler {
        static let shared = SchemeHandler()

        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url else { return }
            // Only Zigzag's own pages may load from here. A web page embedding zigzag://icon could otherwise learn which
            // sites are in the icon cache, and so which you've visited.
            let document = task.request.mainDocumentURL ?? url
            guard document.scheme == HistoryPage.scheme else {
                task.didFailWithError(URLError(.noPermissionsToReadFile))
                return
            }
            // A file in a viewer, and the pictures beside a Markdown file: read and set off the main thread, answered when ready.
            if FilePage.Kind(rawValue: url.host() ?? "") != nil { FilePage.serve(task, in: webView); return }
            if url.host() == FilePage.pictureHost { FilePage.servePicture(task); return }
            // A folder's list, its files' icons, and the blank under Quick Look.
            if url.host() == FolderPage.host { FolderPage.serve(task, in: webView); return }
            if url.host() == FolderPage.iconHost { FolderPage.serveIcon(task); return }
            if url.host() == QuickLookPage.host { QuickLookPage.serve(task, in: webView); return }
            let data: Data
            let type: String
            if url.host() == "icon", let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems, let target = asked.first?.value.flatMap(URL.init(string:)),
               let png = HistoryPage.icon(for: target, dark: asked.contains { $0.name == "dark" }) {
                data = png
                type = "image/png"
            } else if url.host() == "history" {
                data = Data(HistoryPage.html(for: webView).utf8)
                type = "text/html"
            } else if url.host() == ArchivePage.host {
                data = Data(ArchivePage.html(for: webView).utf8)
                type = "text/html"
            } else if url.host() == BookmarksPage.host {
                data = Data(BookmarksPage.html(for: webView).utf8)
                type = "text/html"
            } else if url.host() == SettingsPage.host {
                data = Data(SettingsPage.html.utf8)
                type = "text/html"
            } else if url.host() == ViewportPage.blankHost {
                // The page a space starts on, as a document so the card shows it the one way it shows any page. The
                // address names the space and whether the window is private, so the page draws what was asked for
                // rather than guessing from whichever window happens to be key.
                data = Data(ViewportPage.html(for: url).utf8)
                type = "text/html"
            } else if let mark = ViewportPage.markRequest(in: url),
                      let png = ViewportPage.markPNG(mark.ink, dark: mark.dark, scale: mark.scale) {
                data = png
                type = "image/png"
            } else if let name = ViewportPage.pictureName(in: url),
                      let jpeg = try? Data(contentsOf: SpaceBackground.folder.appendingPathComponent(name)) {
                // The stored picture as it was saved: already scaled for the screen when it was chosen.
                data = jpeg
                type = "image/jpeg"
            } else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            task.didReceive(URLResponse(url: url, mimeType: type, expectedContentLength: data.count, textEncodingName: "utf-8"))
            task.didReceive(data)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
            FilePage.stop(task)
            FolderPage.stop(task)
        }
    }

    /// A site icon for the page. PNGs are cached while the store returns the same icon, so a new or cleared icon is
    /// never stale. A Site Controls icon (`SiteIcons`) wins; symbols use the page text color.
    private static func icon(for target: URL, dark: Bool) -> Data? {
        let chosen = SiteIcons.icon(for: target)
        guard let icon = chosen.map(IconChoice.pageIcon) ?? FaviconStore.shared.cachedIcon(for: target) else { return nil }
        let key = (chosen.map { "site " + $0 } ?? FaviconStore.shared.iconKey(for: target) ?? target.absoluteString) + (dark ? " dark" : "")
        if let kept = icons[key], kept.image === icon { return kept.png }
        guard let png = png(icon.isTemplate || FaviconView.isMonochrome(icon) ? inked(icon, dark: dark) : icon) else { return nil }
        if icons.count >= 500 { icons.removeAll(keepingCapacity: true) }
        icons[key] = (icon, png)
        return png
    }

    private static var icons: [String: (image: NSImage, png: Data)] = [:]

    /// A site with no icon gets the sidebar's fallback, the globe: drawn black at 2x, set in the page as a mask that
    /// takes the page's own muted text color.
    static let globe: Data? = {
        guard let symbol = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 26, weight: Tokens.Symbol.weight)) else { return nil }
        let side: CGFloat = 32
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let size = symbol.size
            let place = NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)
            symbol.draw(in: place)
            NSColor.black.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return png(image)
    }()

    /// An icon in one colorless ink (GitHub, ChatGPT) redrawn in the page's text color, as the sidebar draws it, so
    /// a white mark never sits on a white page or a black one on a dark page.
    private static func inked(_ icon: NSImage, dark: Bool) -> NSImage {
        let size = NSSize(width: 32, height: 32)
        return NSImage(size: size, flipped: false) { rect in
            icon.draw(in: rect)
            (dark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.12, alpha: 1)).setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    private static func png(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: The page's questions

    final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
        static let shared = Bridge()
        nonisolated static let messageName = PageBridgeName.random()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            // Only History itself may ask: never a website's page or frame.
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == HistoryPage.scheme,
                  message.frameInfo.securityOrigin.host == "history",
                  let body = message.body as? [String: Any], let action = body["action"] as? String else {
                replyHandler(nil, "Not allowed")
                return
            }
            switch action {
            case "page":
                let last = HistoryPage.place(of: body["after"])
                Task { [history = HistoryPage.profile(of: message.webView).history] in
                    replyHandler(await HistoryPage.page(after: last, in: history), nil)
                }
            case "search":
                let query = (body["query"] as? String) ?? ""
                // Read and grouped off the main thread, and handed over as one string, so each letter typed shows at
                // once however big History is. A search the same tab typed over answers nothing; the page drops it.
                let asker = message.webView.map { ObjectIdentifier($0).hashValue } ?? 0
                Task {
                    let json = await HistoryPage.profile(of: message.webView).history.pageSearch(query, asker: asker) { found in
                        (try? JSONSerialization.data(withJSONObject: HistoryPage.sessions(found, stacks: false))).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                    }
                    replyHandler(json, nil)
                }
            case "open":
                // ⌘Return: the chosen pages in tabs behind this one.
                let urls = ((body["urls"] as? [String]) ?? []).compactMap(URL.init(string:)).filter { $0.scheme == "http" || $0.scheme == "https" }
                if let controller = HistoryPage.controller(for: message.webView) {
                    for url in urls { controller.open(url, disposition: .backgroundTab) }
                }
                replyHandler(true, nil)
            case "menu":
                // Said as a row's right-click menu opens: what its Remove items name.
                HistoryPage.menuContext = MenuContext(page: message.webView, count: body["count"] as? Int ?? 1,
                                                      host: body["host"] as? String ?? "", at: Date())
                replyHandler(true, nil)
            case "deleteSite":
                let host = (body["host"] as? String) ?? ""
                guard !host.isEmpty else { replyHandler(false, nil); return }
                HistoryPage.change(String(localized: "Remove Pages from History", comment: "Name of the undoable change in the Edit menu, as in “Undo Remove Pages from History”."),
                                   from: message.webView, refresh: true) { [history = HistoryPage.profile(of: message.webView).history] in
                    history.remove(host: host)
                }
                replyHandler(true, nil)
            case "delete":
                // One page, or every page in a cluster.
                let strings = (body["urls"] as? [String]) ?? [body["url"] as? String].compactMap { $0 }
                let urls = strings.compactMap(URL.init(string:))
                HistoryPage.change(urls.count == 1 ? String(localized: "Remove Page from History", comment: "Name of the undoable change in the Edit menu, as in “Undo Remove Page from History”.")
                                                     : String(localized: "Remove Pages from History", comment: "Name of the undoable change in the Edit menu, as in “Undo Remove Pages from History”."),
                                   from: message.webView) { [history = HistoryPage.profile(of: message.webView).history] in
                    history.remove(urls)
                }
                replyHandler(true, nil)
            case "clear":
                HistoryPage.confirmClear(body["range"] as? String ?? "all", from: message.webView, reply: replyHandler)
            case "forget":
                // Every page a search found, selected with ⌘A: asked first, as clearing is.
                let urls = ((body["urls"] as? [String]) ?? []).compactMap(URL.init(string:))
                HistoryPage.confirmForget(urls, from: message.webView, reply: replyHandler)
            default:
                replyHandler(nil, "Unknown")
            }
        }
    }

    /// Where the page's last row, as `row(_:)` gave it, is in History; nil for none yet.
    static func place(of row: Any?) -> (when: Double, url: String)? {
        guard let row = row as? [String: Any], let when = row["time"] as? Double, let url = row["url"] as? String else { return nil }
        return (when, url)
    }

    /// The sessions after `last`, or the newest.
    static func page(after last: (when: Double, url: String)?, in history: HistoryStore) async -> [[String: Any]] {
        sessions(await batch(after: last, in: history))
    }

    /// The next stretch of history after `after`, ending where a session ends: a batch that stopped halfway
    /// through an afternoon would show it as two sessions, and removing one would leave the other. Read off the main thread.
    static func batch(after: (when: Double, url: String)? = nil, limit: Int = 200, in history: HistoryStore) async -> [HistoryEntry] {
        var entries = await history.pages(after: after, limit: limit)
        guard entries.count == limit else { return entries }
        while let last = entries.last {
            let more = await history.pages(after: (last.lastVisit.timeIntervalSince1970, last.url.absoluteString), limit: 50)
            var joining = 0
            while joining < more.count, HistoryClusters.continues(joining == 0 ? last : more[joining - 1], with: more[joining]) { joining += 1 }
            entries += more.prefix(joining)
            if joining < more.count || more.count < 50 { break }
        }
        return entries
    }

    /// Sessions of clusters, as the page draws them; a search's without stacks.
    nonisolated static func sessions(_ entries: [HistoryEntry], stacks: Bool = true) -> [[String: Any]] {
        HistoryClusters.group(entries, stacks: stacks).map { session in
            [
                "title": HistoryClusters.title(startingAt: session.start),
                "clusters": session.clusters.map { cluster in
                    ["host": cluster.host, "items": cluster.entries.map(row)] as [String: Any]
                },
            ]
        }
    }

    nonisolated private static func row(_ entry: HistoryEntry) -> [String: Any] {
        [
            "url": entry.url.absoluteString,
            "title": HistoryStore.shownTitle(entry.title, url: entry.url),
            // In seconds, as it's kept: the page asks for what comes after its last row by it, so it's never rounded.
            "time": entry.lastVisit.timeIntervalSince1970,
        ]
    }

    private static func confirmClear(_ range: String, from webView: WKWebView?, reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let host = webView?.window?.contentView else { reply(false, nil); return }
        let calendar = Calendar.current, now = Date()
        let (title, message, since): (String, String, Date?) = switch range {
        case "hour": (String(localized: "Clear history from the last hour?", comment: "Title of the sheet that asks before clearing part of History."),
                      String(localized: "Pages you visited in the last hour are forgotten on this Mac. Tabs, pinned tabs and passwords stay.", comment: "Message of the sheet that asks before clearing part of History."),
                      now.addingTimeInterval(-3600))
        case "today": (String(localized: "Clear history from today?", comment: "Title of the sheet that asks before clearing part of History."),
                       String(localized: "Pages you visited today are forgotten on this Mac. Tabs, pinned tabs and passwords stay.", comment: "Message of the sheet that asks before clearing part of History."),
                       calendar.startOfDay(for: now))
        case "yesterday": (String(localized: "Clear history from today and yesterday?", comment: "Title of the sheet that asks before clearing part of History."),
                           String(localized: "Pages you visited today and yesterday are forgotten on this Mac. Tabs, pinned tabs and passwords stay.", comment: "Message of the sheet that asks before clearing part of History."),
                           calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)))
        default: (clearTitle, clearMessage, nil)
        }
        let profile = profile(of: webView)
        ConfirmSheet.show(in: host, title: title, message: Words.sentences(message, whoseNote(profile.id)), confirmTitle: clearHistory, destructive: true) { confirmed in
            if confirmed {
                change(clearHistory, from: webView) { profile.history.remove(since: since) }
                if let controller = controller(for: webView) { clearedToast(in: controller) }
            }
            reply(confirmed, nil)
        }
    }

    private static func confirmForget(_ urls: [URL], from webView: WKWebView?, reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let host = webView?.window?.contentView, !urls.isEmpty else { reply(false, nil); return }
        let title = urls.count == 1 ? String(localized: "Remove this page from History?", comment: "Title of the sheet that asks before removing one page a search found from History.")
            : String(localized: "Remove these \(urls.count) pages from History?", comment: "Title of the sheet that asks before removing the pages a search found from History. Always two or more.")
        ConfirmSheet.show(in: host, title: title,
                          message: String(localized: "They’re forgotten on this Mac. Tabs, pinned tabs and passwords stay.", comment: "Message of the sheet that asks before removing pages a search found from History."),
                          confirmTitle: String(localized: "Remove", comment: "Button of the sheet that asks before removing pages from History."), destructive: true) { confirmed in
            if confirmed { change(String(localized: "Remove Pages from History", comment: "Name of the undoable change in the Edit menu, as in “Undo Remove Pages from History”."), from: webView) { [history = profile(of: webView).history] in history.remove(urls) } }
            reply(confirmed, nil)
        }
    }

    /// Clearing all history asks the same way, and says it's done the same way, from the menu, Settings and here.
    /// The profile a History page shows: the one its tab is in, so the space it's opened in decides whose history
    /// it is.
    static func profile(of webView: WKWebView?) -> Profile {
        Profiles.shared.profile(ofPage: webView)
    }

    /// With more than one profile, added to what a sheet that clears history says: whose history goes.
    static func whoseNote(_ profile: UUID) -> String? {
        guard Library.shared.hasManyProfiles, let info = Library.shared.directory.profile(profile) else { return nil }
        return String(localized: "Only \(info.displayName)’s history is cleared; other profiles keep theirs.", comment: "Added to the message of a sheet that asks before clearing History, when there's more than one profile. The placeholder is the profile's name.")
    }

    static var clearTitle: String { String(localized: "Clear all history?", comment: "Title of the sheet that asks before clearing all of History, from the History page, the menu or Settings.") }
    static var clearMessage: String {
        String(localized: "Every page you’ve visited is forgotten on this Mac, and the command bar stops suggesting them. Tabs, pinned tabs and passwords stay.", comment: "Message of the sheet that asks before clearing all of History.")
    }
    /// The sheet's button, and the change's name in Edit › Undo, which the toast's Undo looks for.
    static var clearHistory: String { String(localized: "Clear History", comment: "Button that clears History, and the name of that change in the Edit menu, as in “Undo Clear History”.") }
    /// With Undo right there, as ⌘Z does.
    static func clearedToast(in controller: BrowserWindowController) {
        Toast.show(String(localized: "History cleared", comment: "Toast after History is cleared."), symbol: "clock.arrow.circlepath",
                   action: controller.undoButton(for: clearHistory), duration: Toast.undoDuration, in: controller)
    }

    static func controller(for webView: WKWebView?) -> BrowserWindowController? {
        WindowManager.shared.controllers.first { $0.window != nil && $0.window === webView?.window }
    }

    /// A change to History from this page, undoable with ⌘Z in its window. The page shows it itself.
    private static func change(_ name: String, from webView: WKWebView?, refresh: Bool = false, _ take: @escaping () -> HistoryRemoval) {
        if let controller = controller(for: webView) { controller.historyChange(name, shownBy: refresh ? nil : webView, take) } else { BrowserWindowController.historyChange(name, take) }
    }

    // MARK: The right-click menu

    struct MenuContext {
        weak var page: WKWebView?
        let count: Int
        let host: String
        let at: Date
    }

    /// The rows a right-click on the page is about, as the page said just before its menu opened.
    static var menuContext: MenuContext?

    /// Remove items at the end of a row's right-click menu: the row, or the rows chosen with it, and its whole site.
    static func addMenuItems(to menu: NSMenu, in webView: WKWebView) {
        guard let context = menuContext, context.page === webView, Date().timeIntervalSince(context.at) < 2 else { return }
        menuContext = nil
        let remove = context.count > 1
            ? String(localized: "Remove \(context.count) Pages from History", comment: "Tooltip of the × on a site's group of pages on the History page. Always two or more.")
            : String(localized: "Remove from History", comment: "Tooltip of the × on a page on the History page.")
        var items = [MenuTarget.item(remove, script: "remove", in: webView)]
        if !context.host.isEmpty {
            items.append(MenuTarget.item(String(localized: "Remove All Pages from \(context.host)", comment: "Item in the right-click menu of a row on the History page: removes every page on that site from History. The placeholder is the site, like “github.com”."),
                                         script: "site", in: webView))
        }
        if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
        items.forEach(menu.addItem)
    }

    /// Hands a chosen Remove item back to the page, which knows its rows.
    final class MenuTarget: NSObject {
        static let shared = MenuTarget()

        static func item(_ title: String, script: String, in webView: WKWebView) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(chosen(_:)), keyEquivalent: "")
            item.target = shared
            item.representedObject = (webView, script)
            return item
        }

        @objc func chosen(_ sender: NSMenuItem) {
            guard let (webView, what) = sender.representedObject as? (WKWebView, String) else { return }
            webView.evaluateJavaScript("window.zigzagMenu && window.zigzagMenu('\(what)')")
        }
    }

    /// ⌘F on History: its own search field, as in Safari, not the find bar.
    static func focusSearch(in webView: WKWebView) {
        webView.window?.makeFirstResponder(webView)
        webView.evaluateJavaScript("window.zigzagFocusSearch && window.zigzagFocusSearch()")
    }

    /// Every open History page shows History as it is now, after a change made elsewhere or undone.
    static func refreshOpenPages(except page: WKWebView? = nil) {
        for tab in WindowManager.shared.everyOpenTab where isHistory(tab.url) && (page == nil || tab.webView !== page) {
            tab.webView?.evaluateJavaScript("window.zigzagRefresh && window.zigzagRefresh()")
        }
    }

    // MARK: The page

    /// The space this page is in, for its accent and the wordmark's color, as the page is made. Once it's open it's
    /// given its colors again as its space's or the contrast changes.
    static func theme(for webView: WKWebView) -> Brand.Theme {
        _ = themeToken
        colored.setObject(ErrorPage.Colored(ErrorPage.Look(of: webView)), forKey: webView)
        return themeNow(for: webView)
    }

    /// The look each page was last styled in.
    private static let colored = NSMapTable<WKWebView, ErrorPage.Colored>.weakToStrongObjects()
    private static let themeToken = Brand.themeChanged.observe {
        // Another space coming in front says so too: only a page whose own space looks different is styled again.
        for case let webView as WKWebView in colored.keyEnumerator().allObjects
        where isInternal(webView.url) && colored.object(forKey: webView)?.look != ErrorPage.Look(of: webView) { recolor(webView) }
    }

    /// Gives a page already open its space's colors as they are now.
    static func recolor(_ webView: WKWebView, _ done: (() -> Void)? = nil) {
        colored.setObject(ErrorPage.Colored(ErrorPage.Look(of: webView)), forKey: webView)
        guard let style = try? JSONEncoder().encode([PageStyle.recolor(theme: themeNow(for: webView))]) else { done?(); return }
        webView.evaluateJavaScript("""
        { let e = document.getElementById('zigzag-colors');
          if (!e) { e = document.createElement('style'); e.id = 'zigzag-colors'; document.head.append(e); }
          e.textContent = \(String(decoding: style, as: UTF8.self))[0]; }
        """) { _, _ in done?() }
    }

    private static func themeNow(for webView: WKWebView) -> Brand.Theme {
        // A private window's own space isn't the library's.
        if let tab = (webView as? BrowserWebView)?.owner, !tab.isPrivate, let space = Library.shared.space(tab.spaceID) { return Brand.Theme.of(space) }
        let controller = WindowManager.shared.controller(for: webView.window) ?? WindowManager.shared.keyController
        return controller.map { Brand.Theme.of($0.tabManager.currentSpace) } ?? .brand
    }

    /// The policy the pages served from here are read under, the Bookmarks and Archive pages too: nothing loads, except
    /// the page's own script, allowed by its `nonce`, and the icons Zigzag serves and the pictures drawn as `data:`. A
    /// page that one day slips markup past `HTMLEscape` still can't run it.
    static func policy(nonce: String) -> String {
        "default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-\(nonce)'; img-src \(scheme): data:; base-uri 'none'; form-action 'none'"
    }

    /// The page, its one script allowed by `nonce` and nothing else loaded. `nonce` is fixed here only by tests.
    static func html(for webView: WKWebView, nonce: String = UUID().uuidString) -> String {
        // With more than one profile, the heading says whose history this is.
        let info = Library.shared.hasManyProfiles ? Library.shared.directory.profile(profile(of: webView).id) : nil
        let history = info.map { String(localized: "History in \($0.displayName)", comment: "Title of the History page when there's more than one profile. The placeholder is the profile's name.") }
            ?? String(localized: "History", comment: "Title of the History page.")
        // Between tags in the title, and inside the list's aria-label: escaped for the attribute.
        let heading = HTMLEscape.attribute(history)
        let clear = HTMLEscape.attribute(clearHistory)
        return PageTemplate.fill(template, with: [
            "LANG": HTMLEscape.attribute(Bundle.main.preferredLocalizations.first ?? "en"),
            "CSP": policy(nonce: nonce),
            "NONCE": HTMLEscape.attribute(nonce),
            "PAGETITLE": heading,
            "CLEAR": clear,
            "LASTHOUR": HTMLEscape.text(String(localized: "The Last Hour…", comment: "Item in the Clear History menu on the History page.")),
            "TODAY": HTMLEscape.text(String(localized: "Today…", comment: "Item in the Clear History menu on the History page.")),
            "YESTERDAY": HTMLEscape.text(String(localized: "Today and Yesterday…", comment: "Item in the Clear History menu on the History page.")),
            "ALL": HTMLEscape.text(String(localized: "All History…", comment: "Item in the Clear History menu on the History page.")),
            "WORDS": words,
            "STYLE": PageStyle.css(theme: theme(for: webView)),
            "ICON": PageStyle.iconScript,
            "COUNTED": PageCount.script,
            "TITLE": PageStyle.title(heading),
            "SEARCH": PageStyle.search(id: "query", placeholder: HTMLEscape.attribute(String(localized: "Search history", comment: "Placeholder of the search field on the History page."))),
            "MARK": WordmarkView.svg(class: "mark", label: nil),
            "GLOBE": globe?.base64EncodedString() ?? "",
            "HANDLER": Bridge.messageName,
        ])
    }

    /// What the page's script says, in Zigzag's language: {n}, {from}, {to} and {query} stand for what it fills in.
    /// The pages of a stack or a session come in each plural form, since the script counts again as pages are removed.
    private static var words: String {
        // A number no translation holds, to find where the count goes.
        let many = 1_000_000_007
        // As written in the sentence, with the language's digit grouping ("1,000,000,007"), or plain where it has none.
        func counted(_ text: (Int) -> String) -> String {
            text(many).replacingOccurrences(of: String.localizedStringWithFormat("%lld", many), with: "{n}")
                .replacingOccurrences(of: String(many), with: "{n}")
        }
        func pages(_ n: Int) -> String { String(localized: "\(n) pages", comment: "Count of pages in a session, or under a site, on the History page.") }
        let words: [String: Any] = [
            // The locale the page writes times in, like "en-US" ("2:10 PM") or "zh-Hans" ("14:10").
            "locale": Words.dates.identifier(.bcp47),
            "span": String(localized: "\("{from}") to \("{to}")", comment: "The time a session or a site's pages span on the History page, like “2:10 to 4:45 PM”."),
            "pages": PageCount.forms(pages),
            "removePages": counted { n in String(localized: "Remove \(n) Pages from History", comment: "Tooltip of the × on a site's group of pages on the History page. Always two or more.") },
            "showMore": counted { n in String(localized: "Show \(n) More", comment: "Button under a site's first hundred pages on the History page.") },
            "removePage": String(localized: "Remove from History", comment: "Tooltip of the × on a page on the History page."),
            "removeSession": String(localized: "Remove Session from History", comment: "Tooltip of the × on a session's heading on the History page."),
            "noMatch": String(localized: "No pages in your history match “\("{query}")”.", comment: "On the History page when a search finds nothing. The placeholder is what was typed."),
            "empty": String(localized: "Pages you visit show up here.", comment: "On the History page while History is empty."),
        ]
        let json = (try? JSONSerialization.data(withJSONObject: words, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return json.replacingOccurrences(of: "</", with: "<\\/")
    }

    static let template = #"""
<!doctype html>
<html lang="%LANG%">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="%CSP%">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>%PAGETITLE%</title>
<style>
%STYLE%
/* History's own: sessions of pages, in one grid, under the shared header. */
main { max-width: calc(var(--max) + 2 * var(--gutter)); margin: 0 auto; }
/* Its right edge on the rows' times, past their × column (20px and the 10px gap), the edge the eye follows down;
   with History empty, on the gutter, as the Archive's controls. */
.clear { position: relative; margin-right: 30px; }
body.none .clear { margin-right: 0; }

#list { padding: 4px calc(var(--gutter) - var(--row-inset)) 48px; }
/* A part of a day: its label stays in view while its pages scroll. Parts are set apart by room and a quiet label,
   never a line. */
.session { margin-bottom: var(--group-gap); }
.session-head { position: sticky; top: var(--header, 56px); z-index: 2; background: var(--bg); display: flex; align-items: baseline;
                gap: var(--space-2); padding: var(--space-3) var(--row-inset) var(--space-1); color: var(--faint); font-size: var(--label); font-weight: 500; }
.session-head h2 { font-size: inherit; font-weight: inherit; margin: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.session-head .count { margin-left: auto; color: var(--muted); font-size: var(--small); white-space: nowrap; }
/* A row's own small button, as the sidebar's: a 20px target with a thin drawn ×, the app's one line weight. */
.remove { flex: none; width: 20px; height: 20px; padding: 0; display: grid; place-items: center; border-radius: var(--radius-small); color: var(--muted); }
.remove svg { width: 10px; height: 10px; }
.remove:hover { background: var(--hover); color: var(--text); }
.remove:active { background: var(--pressed); }
/* As far from the count as a row's × is from its time (the rows' column gap), so counts and times end on one edge. */
.session-head .remove { align-self: center; margin-left: calc(10px - var(--space-2)); }
.session-head:not(:hover):not(:focus-within) .remove { opacity: 0; }
@media (max-width: 520px) { .session-head .count { display: none; } .session-head .remove { margin-left: auto; } }

/* One grid for every row, so titles, addresses and times line up down the whole page at any width:
   disclosure, icon, title, address, time, remove. */
.row { display: grid; grid-template-columns: 12px var(--favicon) minmax(0, 1fr) minmax(0, 34%) 120px 20px; align-items: center; column-gap: 10px;
       min-height: var(--row); padding: 0 var(--row-inset); border-radius: var(--radius-row); color: inherit; text-decoration: none;
       width: 100%; text-align: left; scroll-margin: calc(var(--header, 56px) + 36px) 0 var(--space-2); }
.row:hover { background: var(--hover); }
.row:active { background: var(--pressed); }
/* Chosen with a click, the arrows or ⇧: a soft fill of the accent, as the sidebar's selection. */
.row.selected { background: color-mix(in srgb, var(--accent) var(--selection), transparent); }
.row:focus-visible { outline: none; }
.row:focus-visible:not(.selected) { box-shadow: inset 0 0 0 2px color-mix(in srgb, var(--accent) var(--focus), transparent); }
/* Everything selected (⌘A): each part's pages as one lit block, as Finder shows a selection, not a stack of pills. */
.rows { border-radius: var(--radius-row); }
.all-selected .rows { background: color-mix(in srgb, var(--accent) var(--selection), transparent); }
.all-selected .row:hover, .all-selected .row.selected { background: none; }
/* Keep the picture itself in the icon column. With display: contents, WebKit can put a
   stack's chevron on a separate grid row above the image and title. */
.row picture, .row .dot { display: block; grid-column: 2; width: var(--favicon); height: var(--favicon); }
.row img { display: block; width: 100%; height: 100%; border-radius: var(--radius-small); }
.row .dot { background: var(--muted); -webkit-mask: url(data:image/png;base64,%GLOBE%) center / 17px no-repeat; }
/* One-color icons (GitHub, ChatGPT) come drawn in the page's own ink, so no icon needs a tile. */
.row .title { grid-column: 3; font-size: var(--row-text); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.row .where { grid-column: 4; color: var(--muted); font-size: var(--label); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.row time { grid-column: 5; color: var(--muted); font-size: var(--small); font-variant-numeric: tabular-nums; text-align: right; white-space: nowrap; }
.row .remove { grid-column: 6; }
/* What a search found, in the words typed: set in the row's heavier weight, as the address bar marks it. */
mark { background: none; color: inherit; font-weight: 600; }
.row .where mark { color: var(--text); }
/* Out of sight until the pointer or keyboard focus reaches the row, but still in the Tab order. */
.row:not(:hover):not(:focus-within) .remove { opacity: 0; }
@media (max-width: 640px) {
  .row { grid-template-columns: 12px var(--favicon) minmax(0, 1fr) auto 20px; }
  .row .where { display: none; }
  .row time { grid-column: 4; }
  .row .remove { grid-column: 5; }
  /* A stack keeps its count, in the time's place. */
  .row.head .where { display: block; grid-column: 4; text-align: right; }
  .row.head time { display: none; }
}

/* A stack: one site, several pages in a row. Its pages sit under it, indented past the icon. */
.cluster > .head .title { font-weight: 500; }
.cluster > .head .chevron { grid-column: 1; width: 12px; height: 12px; color: var(--muted); transition: transform var(--motion-move) var(--ease-out); }
.cluster.open > .head .chevron { transform: rotate(90deg); }
/* Indented by a wider first column rather than padding, so the address and time columns still line up with the rows above. */
.pages .row { grid-template-columns: 38px var(--favicon) minmax(0, 1fr) minmax(0, 34%) 120px 20px; }
.pages .more { display: block; color: var(--accent); padding: 6px 8px 6px 84px; font-size: var(--label); }
.pages .more:hover { text-decoration: underline; }
@media (max-width: 640px) { .pages .row { grid-template-columns: 38px var(--favicon) minmax(0, 1fr) auto 20px; } }

.empty { text-align: center; padding: var(--no-match-top) 0; color: var(--muted); }
.empty.searching svg { display: none; }
.empty svg { width: var(--empty-mark); height: auto; color: var(--text); opacity: var(--empty-mark-opacity); display: block; margin: 0 auto var(--empty-gap); }
#more { height: 1px; }
</style>
</head>
<body>
<header class="page-header" id="bar"><div class="inner">
  %TITLE%
  %SEARCH%
  <div class="clear">
    <button class="button" id="clearButton" aria-haspopup="menu" aria-expanded="false" aria-controls="clearMenu">%CLEAR%</button>
    <div class="menu" id="clearMenu" role="menu" aria-label="%CLEAR%">
      <button role="menuitem" data-range="hour">%LASTHOUR%</button>
      <button role="menuitem" data-range="today">%TODAY%</button>
      <button role="menuitem" data-range="yesterday">%YESTERDAY%</button>
      <hr role="separator">
      <button role="menuitem" class="destructive" data-range="all">%ALL%</button>
    </div>
  </div>
</div></header>
<main>
  <div id="list" role="listbox" aria-multiselectable="true" aria-label="%PAGETITLE%"></div>
  <div class="empty" id="empty" hidden>%MARK%<div id="emptyText"></div></div>
  <div id="more"></div>
</main>
<script nonce="%NONCE%">
const ask = (body) => window.webkit.messageHandlers.%HANDLER%.postMessage(body);
// Zigzag's words, in its language; fill() puts in what {n}, {from}, {to} or {query} stand for.
const words = %WORDS%;
const fill = (text, values) => text.replace(/\{(\w+)\}/g, (m, k) => (k in values ? String(values[k]) : m));
%COUNTED%
const pages = (n) => counted(words.pages, n);
const list = document.getElementById('list');
const empty = document.getElementById('empty');
const query = document.getElementById('query');
const bar = document.getElementById('bar');
// Parts of days, newest first, each holding stacks of pages on one site: { title, clusters: [{ host, items }] }.
let sessions = [], done = false, loading = false, searching = '';
const batch = 100;

const timeOf = (seconds) => new Date(seconds * 1000).toLocaleTimeString(words.locale, { hour: 'numeric', minute: '2-digit' });
// "2:10 to 4:45 PM", or "11:40 AM to 1:05 PM" across noon; items are newest first.
const span = (items) => {
  const newest = timeOf(items[0].time), oldest = timeOf(items[items.length - 1].time);
  if (newest === oldest) return newest;
  const suffix = / [AP]M$/;
  const from = oldest.match(suffix)?.[0] === newest.match(suffix)?.[0] ? oldest.replace(suffix, '') : oldest;
  return fill(words.span, { from, to: newest });
};
// The address without its scheme, decoded, as the address bar shows it.
const where = (url) => {
  const short = url.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '');
  try { return decodeURI(short); } catch { return short; }
};
const hostOf = (url) => { try { return new URL(url).hostname.replace(/^www\./, ''); } catch { return ''; } };
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
%ICON%
// The × is for the pointer. It sits inside its row, and a control inside another can't be reached with VoiceOver or
// Tab, so it's left out for them: the row itself takes Delete instead.
const removeButton = (label, action) => {
  const b = el('button', 'remove'); b.title = label; b.tabIndex = -1; b.setAttribute('aria-hidden', 'true');
  b.innerHTML = '<svg viewBox="0 0 10 10" aria-hidden="true"><path d="M1.5 1.5l7 7M8.5 1.5l-7 7" fill="none" stroke="currentColor" stroke-width="1.1" stroke-linecap="round"/></svg>';
  b.onclick = (e) => { e.preventDefault(); e.stopPropagation(); action(); };
  return b;
};

// Matches are marked as the store finds them: case, accents and full-width letters aside.
const foldChar = (c) => c.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase();
const foldWords = (text) => text.split(/\s+/).map((w) => [...w].map(foldChar).join('')).filter(Boolean);
let marks = [];
function marked(text) {
  const out = document.createDocumentFragment();
  if (!marks.length) { out.append(text); return out; }
  // Where in the text each folded letter came from.
  let folded = '', offset = 0;
  const from = [];
  for (const c of text) { const f = foldChar(c); for (let k = 0; k < f.length; k++) from.push(offset); folded += f; offset += c.length; }
  from.push(text.length);
  const hit = new Uint8Array(text.length);
  for (const w of marks) {
    for (let i = folded.indexOf(w); i >= 0; i = folded.indexOf(w, i + w.length)) hit.fill(1, from[i], from[i + w.length] ?? text.length);
  }
  let start = 0;
  for (let i = 1; i <= text.length; i++) {
    if (i < text.length && hit[i] === hit[start]) continue;
    const part = text.slice(start, i);
    out.append(hit[start] ? el('mark', null, part) : part);
    start = i;
  }
  return out;
}

// The chosen rows, by key, so a row drawn again (a stack opened, more loaded) comes back chosen.
const selected = new Set();
let anchor = null, focusing = false;
const rowsNow = () => [...list.querySelectorAll('.row')];
// The row that answers the keys while nothing on the page has focus: a stack just clicked, as a click gives it none, or
// the row that had the keyboard before the list was drawn again.
let keyed = null;
const currentRow = () => (document.activeElement === document.body ? rowsNow().find((r) => r.key === keyed && selected.has(r.key)) : document.activeElement?.closest?.('#list .row')) || null;
function paint() {
  for (const r of rowsNow()) { const on = selected.has(r.key); r.classList.toggle('selected', on); r.setAttribute('aria-selected', on); }
}
// Chooses a row (`extend`: and every row from the anchor to it, as ⇧ does) and gives it the focus.
function choose(row, extend) {
  if (!row) return;
  selectAll(false);
  const rows = rowsNow(), a = rows.findIndex((r) => r.key === anchor);
  if (extend && a >= 0) {
    const b = rows.indexOf(row);
    selected.clear();
    for (let i = Math.min(a, b); i <= Math.max(a, b); i++) selected.add(rows[i].key);
  } else {
    selected.clear(); selected.add(row.key); anchor = row.key;
  }
  paint();
  focusing = true; row.focus({ preventScroll: true }); focusing = false;
  row.scrollIntoView({ block: 'nearest' });
}
function clearSelection() { selected.clear(); anchor = null; paint(); }
// Every page the chosen rows stand for: a stack's are all of its own.
const chosenRows = () => rowsNow().filter((r) => selected.has(r.key));
const urlsOf = (rows) => [...new Set(rows.flatMap((r) => r.urls))];
const keep = (row, key, urls, host) => { row.key = key; row.urls = urls; row.host = host; if (selected.has(key)) row.classList.add('selected'); row.setAttribute('aria-selected', selected.has(key)); };

const pageKey = (url) => 'p ' + url;
function page(item) {
  const a = el('a', 'row'); a.href = item.url; a.title = item.url;
  a.setAttribute('role', 'option'); a.setAttribute('aria-keyshortcuts', 'Delete');
  const title = el('span', 'title'); title.append(marked(item.title));
  const address = el('span', 'where'); address.append(marked(where(item.url)));
  a.append(icon(item.url), title, address, el('time', null, timeOf(item.time)), removeButton(words.removePage, () => forget([item.url])));
  keep(a, pageKey(item.url), [item.url], hostOf(item.url));
  return a;
}

// Stacks opened by hand stay open when History is shown again (a removal undone, a change elsewhere).
const opened = new Set();
const stackKey = (cluster) => cluster.host + ' ' + cluster.items[cluster.items.length - 1].url;

function clusterElement(cluster) {
  const box = el('div', 'cluster' + (cluster.open ? ' open' : ''));
  box.setAttribute('role', 'none');
  const head = el('button', 'row head');
  head.setAttribute('role', 'option'); head.setAttribute('aria-expanded', !!cluster.open); head.setAttribute('aria-keyshortcuts', 'Delete');
  const chevron = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  chevron.setAttribute('class', 'chevron'); chevron.setAttribute('viewBox', '0 0 12 12');
  chevron.innerHTML = '<path d="M4.5 2.5L8 6l-3.5 3.5" fill="none" stroke="currentColor" stroke-width="1.1" stroke-linecap="round" stroke-linejoin="round"/>';
  const count = cluster.items.length;
  head.append(chevron, icon(cluster.items[0].url), el('span', 'title', cluster.host), el('span', 'where', pages(count)),
              el('time', null, span(cluster.items)),
              removeButton(fill(words.removePages, { n: count }), () => forget(cluster.items.map((i) => i.url))));
  keep(head, 'h ' + stackKey(cluster), cluster.items.map((i) => i.url), cluster.host);
  head.onclick = () => toggle(cluster, box);
  box.cluster = cluster;
  box.append(head);
  if (cluster.open) {
    // A long afternoon on one site can be hundreds of pages: draw them a hundred at a time.
    const pages = el('div', 'pages');
    pages.setAttribute('role', 'none');
    const shown = cluster.shown || batch;
    cluster.items.slice(0, shown).forEach((i) => pages.append(page(i)));
    if (count > shown) {
      const more = el('button', 'more', fill(words.showMore, { n: Math.min(batch, count - shown) }));
      more.onclick = () => { cluster.shown = shown + batch; box.replaceWith(clusterElement(cluster)); };
      pages.append(more);
    }
    box.append(pages);
  }
  return box;
}

// Opens or closes a stack in place; its heading keeps the focus, so the arrows carry on from it.
function toggle(cluster, box, open = !cluster.open) {
  const focused = box.contains(document.activeElement);
  cluster.open = open;
  if (open) opened.add(stackKey(cluster)); else opened.delete(stackKey(cluster));
  const fresh = clusterElement(cluster);
  box.replaceWith(fresh);
  if (focused) { focusing = true; fresh.firstChild.focus({ preventScroll: true }); focusing = false; } else keyed = fresh.firstChild.key;
  return fresh;
}

function sessionElement(session) {
  const section = el('section', 'session');
  section.setAttribute('role', 'group'); section.setAttribute('aria-label', session.title);
  const items = session.clusters.flatMap((c) => c.items);
  const head = el('div', 'session-head');
  head.setAttribute('aria-hidden', 'true');
  // The heading names the day and time of day; times are on the rows. Count only for multiple rows, since a single
  // site row already shows its page count.
  head.append(el('h2', null, session.title),
              el('span', 'count', session.clusters.length > 1 ? pages(items.length) : ''),
              removeButton(words.removeSession, () => forget(items.map((i) => i.url))));
  const rows = el('div', 'rows');
  rows.setAttribute('role', 'none');
  for (const c of session.clusters) {
    if (c.items.length > 1) c.open = c.open || opened.has(stackKey(c));
    rows.append(c.items.length > 1 ? clusterElement(c) : page(c.items[0]));
  }
  section.append(head, rows);
  return section;
}

// Draws one part again in place: only the one that changed, so a long history never redraws as a whole.
function redraw(session) {
  const fresh = session.clusters.length ? sessionElement(session) : null;
  if (session.el && fresh) session.el.replaceWith(fresh); else if (session.el) session.el.remove(); else if (fresh) list.append(fresh);
  session.el = fresh;
}

// A search can find hundreds of pages: they're drawn a screenful ahead at a time, as browsing loads them, so a
// letter typed never waits on rows far below.
function render(through) {
  keyed = currentRow()?.key;
  list.textContent = '';
  for (const s of sessions) s.el = null;
  drawMore(through);
  showEmpty();
}

// Whether what's drawn reaches a screenful past the bottom of the window.
const filled = () => (list.lastElementChild?.getBoundingClientRect().bottom ?? 0) > innerHeight + 600;

function drawMore(through = -1) {
  for (const [index, s] of sessions.entries()) {
    if (s.el) continue;
    if (index > through && filled()) break;
    redraw(s);
  }
}

function showEmpty() {
  empty.hidden = sessions.length > 0 || (!done && !searching);
  document.getElementById('emptyText').textContent = searching ? fill(words.noMatch, { query: searching }) : words.empty;
  empty.classList.toggle('searching', !!searching);
  document.body.classList.toggle('none', !empty.hidden && !searching);
  // Nothing to clear: dimmed, so it never asks to clear an empty History.
  document.getElementById('clearButton').disabled = !empty.hidden && !searching;
}

// Removes pages from History (⌘Z puts them back), then from the parts they were drawn in. A stack left with too few
// pages to stack becomes its rows.
async function forget(urls) {
  if (!urls.length) return;
  await ask({ action: 'delete', urls });
  const gone = new Set(urls);
  for (const session of [...sessions]) {
    const before = session.clusters.reduce((n, c) => n + c.items.length, 0);
    for (const c of session.clusters) c.items = c.items.filter((i) => !gone.has(i.url));
    session.clusters = session.clusters.filter((c) => c.items.length)
      .flatMap((c) => c.items.length > 1 && c.items.length < 3 ? c.items.map((i) => ({ host: c.host, items: [i] })) : [c]);
    if (session.clusters.reduce((n, c) => n + c.items.length, 0) === before) continue;
    if (session.el) redraw(session);
    if (!session.clusters.length) sessions = sessions.filter((s) => s !== session);
  }
  showEmpty();
}

// Delete: the chosen rows go, and the row after them is chosen next, as in Finder and Mail.
async function removeChosen() {
  const rows = rowsNow(), chosen = rows.filter((r) => selected.has(r.key));
  if (!chosen.length) return;
  const urls = urlsOf(chosen), gone = new Set(urls);
  const stays = (r) => !r.urls.every((u) => gone.has(u));
  const next = rows.slice(rows.indexOf(chosen[chosen.length - 1]) + 1).find(stays) || rows.slice(0, rows.indexOf(chosen[0])).reverse().find(stays);
  const nextKey = next?.key;
  await forget(urls);
  const again = rowsNow().find((r) => r.key === nextKey);
  if (again) choose(again); else { clearSelection(); query.focus(); }
}

// Each reload or search starts a new generation; an answer that comes back for an older one is dropped, so a slow
// search or page never lands on top of what you asked for since.
let generation = 0;
// Drawn again in place (a change undone), the page holds its height until it's filled back to where you were.
let holding = false;

async function loadMore() {
  if (done || loading || searching) return;
  loading = true;
  const mine = generation;
  const last = sessions[sessions.length - 1]?.clusters.slice(-1)[0].items.slice(-1)[0];
  const more = await ask({ action: 'page', after: last ? { url: last.url, time: last.time } : null });
  loading = false;
  if (mine !== generation) { if (!searching) loadMore(); return; }
  if (searching) return;
  if (!more.length) { done = true; release(); showEmpty(); return; }
  // Batches end where a part of a day ends, so each one only adds.
  for (const s of more) { sessions.push(s); redraw(s); }
  showEmpty();
  // Stacks take little room, so one batch may not fill a tall window: keep going until it does.
  requestAnimationFrame(() => { if (!filled()) loadMore(); else release(); });
}
function hold() { holding = true; list.style.minHeight = list.offsetHeight + 'px'; }
function release() { if (holding) { holding = false; list.style.minHeight = ''; } }

async function reload(inPlace) {
  generation++;
  if (inPlace) hold(); else release();
  keyed = currentRow()?.key;
  sessions = []; done = false; shown = ''; list.textContent = '';
  await loadMore();
}
// The browser asks after History changed (a clear, a site removed, or ⌘Z bringing pages back): shown again as it is
// now, where it was, the search kept.
window.zigzagRefresh = () => { selectAll(false); return query.value.trim() ? search(true) : reload(true); };
// ⌘F: the search field, its text chosen to type over.
window.zigzagFocusSearch = () => { query.focus(); query.select(); };

// `shown` is the search the rows drawn answer: '' is all of History. `running` is the last one asked for.
let timer, shown = '', running = null;
// Shows what matches the search field now. Typing waits a moment before calling it; Return calls it at once.
// `again`: History changed, so the same search is drawn in place, its chosen rows still chosen.
function search(again) { return running = drawMatches(again); }
async function drawMatches(again) {
  clearTimeout(timer); timer = null;
  searching = query.value.trim();
  if (searching) {
    const mine = ++generation;
    const answer = await ask({ action: 'search', query: searching });
    if (mine !== generation || answer == null) return;
    marks = foldWords(searching);
    sessions = JSON.parse(answer); done = true;
    const inPlace = again && shown === searching;
    shown = searching;
    // Undo can put enough rows above the selection to push it past the part we normally draw.
    // Keep those rows available to the keyboard without moving the viewport.
    const kept = new Set();
    let through = -1;
    if (inPlace && selected.size) {
      for (const [index, session] of sessions.entries()) {
        for (const cluster of session.clusters) {
          const key = pageKey(cluster.items[0].url); // Search results are never stacked.
          if (selected.has(key)) { kept.add(key); through = index; }
        }
      }
    }
    for (const key of [...selected]) if (!kept.has(key)) selected.delete(key);
    if (inPlace) hold();
    render(through);
    release();
    if (selected.size) { if (!selected.has(anchor)) anchor = [...selected][0]; return; }
    // The first match is chosen, so Return opens what's lit.
    anchor = null;
    const first = list.querySelector('.row');
    if (first) { selected.add(first.key); anchor = first.key; paint(); }
  } else { marks = []; clearSelection(); await reload(); }
}
query.addEventListener('input', () => {
  clearTimeout(timer);
  timer = setTimeout(search, 120);
});
query.addEventListener('keydown', async (e) => {
  // Return and Escape while composing (Japanese, Chinese) belong to the input method, not to History.
  if (e.isComposing || e.keyCode === 229) return;
  if (e.key === 'Enter') {
    e.preventDefault();
    // Until the search typed is the one drawn, the top row is another list's: run it, or wait for the one on its way.
    if (timer || query.value.trim() !== searching) search();
    await running;
    if (query.value.trim() !== shown) return;
    const chosen = chosenRows().filter((r) => r.matches('a.row'));
    if (e.metaKey) { const urls = urlsOf(chosenRows()); if (urls.length) ask({ action: 'open', urls }); return; }
    const target = chosen[0] || list.querySelector('a.row');
    if (target) location.href = target.href;
  }
  if (e.key === 'Escape' && query.value) { query.value = ''; query.dispatchEvent(new Event('input')); e.preventDefault(); }
});

// The keyboard, as in a Mac list: the arrows choose (⇧ adds), → and ← open and close stacks, Return opens (⌘Return
// in tabs behind this one), Delete removes, Esc lets go, and typing goes to the search field.
document.addEventListener('keydown', (e) => {
  if (e.isComposing || e.keyCode === 229 || menu.classList.contains('open') || allSelected) return;
  const inQuery = document.activeElement === query;
  const rows = rowsNow(), row = currentRow();
  const modified = e.metaKey || e.ctrlKey || e.altKey;
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
    if (modified) return;
    if (inQuery) {
      if (e.key === 'ArrowDown' && rows.length) { e.preventDefault(); choose(chosenRows()[0] || rows[0]); }
      return;
    }
    if (!row) { if (rows.length && document.activeElement === document.body) { e.preventDefault(); choose(rows[0]); } return; }
    e.preventDefault();
    const at = rows.indexOf(row);
    if (searching && e.key === 'ArrowDown' && at === rows.length - 1) {
      const next = sessions.find(s => !s.el);
      if (next) { redraw(next); choose(next.el.querySelector('.row'), e.shiftKey); return; }
    }
    if (e.key === 'ArrowUp' && at === 0 && !e.shiftKey) { clearSelection(); query.focus(); return; }
    choose(rows[Math.max(0, Math.min(rows.length - 1, at + (e.key === 'ArrowDown' ? 1 : -1)))], e.shiftKey);
    return;
  }
  if (inQuery || !row) {
    if (!inQuery && !modified && e.key.length === 1 && e.key.trim() && document.activeElement === document.body) { e.preventDefault(); query.focus(); query.value += e.key; query.dispatchEvent(new Event('input')); }
    return;
  }
  const box = row.closest('.cluster');
  if ((e.key === 'ArrowRight' || e.key === 'ArrowLeft') && !modified && !e.shiftKey) {
    e.preventDefault();
    if (row.classList.contains('head')) {
      const open = box.cluster.open;
      if (e.key === 'ArrowRight' && open) choose(box.querySelector('.pages .row'));
      else if (e.key === 'ArrowRight' || open) { const fresh = toggle(box.cluster, box, e.key === 'ArrowRight'); choose(fresh.firstChild); }
    } else if (e.key === 'ArrowLeft' && box) {
      choose(box.querySelector('.head'));
    }
    return;
  }
  if (e.key === 'Enter') {
    e.preventDefault();
    if (e.metaKey) { const urls = urlsOf(chosenRows().length ? chosenRows() : [row]); if (urls.length) ask({ action: 'open', urls }); return; }
    if (modified) return;
    if (row.classList.contains('head')) choose(toggle(box.cluster, box).firstChild); else location.href = row.href;
    return;
  }
  if ((e.key === 'Backspace' || e.key === 'Delete') && !e.ctrlKey && !e.altKey) {
    e.preventDefault();
    if (!selected.has(row.key)) choose(row);
    removeChosen();
    return;
  }
  if (e.key === 'Escape' && selected.size) { e.preventDefault(); clearSelection(); return; }
  if (!modified && e.key.length === 1 && e.key.trim()) { e.preventDefault(); query.focus(); query.value += e.key; query.dispatchEvent(new Event('input')); }
});

// The pointer: a click opens a page (⌘-click in a tab behind this one, as on any page), or a stack; ⇧-click chooses
// every row from the last one chosen. A row reached with Tab is chosen too.
list.addEventListener('click', (e) => {
  const row = e.target.closest('.row');
  if (!row || e.target.closest('.remove') || !e.shiftKey) return;
  e.preventDefault(); e.stopPropagation();
  choose(row, true);
}, true);
list.addEventListener('focusin', (e) => {
  const row = e.target.closest('.row');
  if (row && !focusing && !selected.has(row.key)) choose(row);
});
document.addEventListener('mousedown', (e) => {
  if (allSelected) selectAll(false);
  const row = e.target.closest?.('.row');
  if (row && e.button === 0 && !e.shiftKey && !e.metaKey) { selected.clear(); selected.add(row.key); anchor = row.key; paint(); }
  else if (!row && !e.target.closest?.('.menu, #clearButton, .search')) clearSelection();
});
// A right-click chooses the row under it, unless it's one of those chosen, and tells the browser what its menu's
// Remove items are about.
list.addEventListener('contextmenu', (e) => {
  const row = e.target.closest('.row');
  if (!row) return;
  if (!selected.has(row.key)) choose(row);
  const chosen = chosenRows();
  menuHost = row.host;
  ask({ action: 'menu', count: urlsOf(chosen).length, host: chosen.every((r) => r.host === row.host) ? row.host : '' });
});
let menuHost = '';
window.zigzagMenu = (what) => {
  if (what === 'remove') removeChosen();
  else if (what === 'site' && menuHost) ask({ action: 'deleteSite', host: menuHost });
};

// ⌘A selects every row, as in Safari, and Delete then clears them, after asking: all of History, or while searching,
// just what it found. Esc, a click or typing lets go. In the search field with something typed, ⌘A selects that text.
let allSelected = false;
const selectAll = (on) => { allSelected = on; list.classList.toggle('all-selected', on); };
// Edit › Select All comes here from the browser (it takes ⌘A before the page sees it). False: select as usual.
window.zigzagSelectAll = () => {
  if ((document.activeElement === query && query.value) || !list.querySelector('.row')) return false;
  if (document.activeElement === query) query.blur();
  clearSelection();
  selectAll(true);
  return true;
};
document.addEventListener('keydown', async (e) => {
  if (e.isComposing || e.keyCode === 229) return;
  if (e.metaKey && !e.shiftKey && !e.altKey && !e.ctrlKey && e.key.toLowerCase() === 'a') {
    if (window.zigzagSelectAll()) e.preventDefault();
    return;
  }
  if (!allSelected) return;
  // Typing in the search field is about the search: the selection lets go rather than being cleared.
  if (e.target === query) { selectAll(false); return; }
  if (e.key === 'Escape') { e.preventDefault(); selectAll(false); return; }
  if (e.key !== 'Backspace' && e.key !== 'Delete') return;
  e.preventDefault();
  const urls = sessions.flatMap((s) => s.clusters.flatMap((c) => c.items.map((i) => i.url)));
  const cleared = searching ? await ask({ action: 'forget', urls }) : await ask({ action: 'clear', range: 'all' });
  selectAll(false);
  if (cleared) { searching = ''; marks = []; query.value = ''; await reload(); }
});
query.addEventListener('input', () => selectAll(false));
query.addEventListener('focus', () => selectAll(false));

// Clear History…: a menu as Zigzag's panels draw it, opened by click, Return or the arrow keys, walked with the arrows.
const menu = document.getElementById('clearMenu');
const clearButton = document.getElementById('clearButton');
const items = [...menu.querySelectorAll('[role="menuitem"]')];
// It leaves as Zigzag's menus do: quicker and subtler than it came, then gone.
const setMenu = (open, focusFirst) => {
  if (!open && menu.classList.contains('open')) {
    menu.classList.add('closing');
    setTimeout(() => menu.classList.remove('closing'), 120);
  }
  menu.classList.toggle('open', open);
  clearButton.setAttribute('aria-expanded', open);
  if (open && focusFirst) items[0].focus();
};
clearButton.onclick = (e) => { e.stopPropagation(); setMenu(!menu.classList.contains('open'), e.detail === 0); };
clearButton.addEventListener('keydown', (e) => { if (e.key === 'ArrowDown') { e.preventDefault(); setMenu(true, true); } });
menu.addEventListener('keydown', (e) => {
  const at = items.indexOf(document.activeElement);
  if (e.key === 'ArrowDown') { e.preventDefault(); items[(at + 1) % items.length].focus(); }
  else if (e.key === 'ArrowUp') { e.preventDefault(); items[(at - 1 + items.length) % items.length].focus(); }
  else if (e.key === 'Tab') setMenu(false);
});
document.addEventListener('click', () => setMenu(false));
document.addEventListener('keydown', (e) => {
  if (e.key !== 'Escape' || !menu.classList.contains('open')) return;
  const inside = menu.contains(document.activeElement);
  setMenu(false);
  if (inside) clearButton.focus();
});
items.forEach((b) => b.onclick = async (e) => {
  e.stopPropagation(); setMenu(false);
  if (await ask({ action: 'clear', range: b.dataset.range })) { searching = ''; marks = []; query.value = ''; await reload(); }
});

// Headings stick just under the toolbar, which grows when a narrow window wraps the search field.
new ResizeObserver(() => document.documentElement.style.setProperty('--header', bar.offsetHeight + 'px')).observe(bar);
addEventListener('scroll', () => bar.classList.toggle('scrolled', scrollY > 0), { passive: true });
new IntersectionObserver((entries) => { if (entries.some((e) => e.isIntersecting)) searching ? drawMore() : loadMore(); }, { rootMargin: '600px' })
  .observe(document.getElementById('more'));
loadMore();
</script>
</body>
</html>
"""#
}
