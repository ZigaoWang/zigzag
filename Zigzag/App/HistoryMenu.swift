import AppKit

/// Groups history for the History menu (#271), as Safari does: today's latest in the menu, the rest of today and the
/// last week's days in submenus. One entry per page per day.
nonisolated enum HistoryMenuDays {
    struct Day: Equatable {
        let start: Date
        let entries: [HistoryEntry]

        static func == (a: Day, b: Day) -> Bool { a.start == b.start && same(a.entries, b.entries) }
    }

    struct Grouped: Equatable {
        var today: [HistoryEntry] = []
        var earlierToday: [HistoryEntry] = []
        /// Newest first.
        var earlier: [Day] = []

        static func == (a: Grouped, b: Grouped) -> Bool {
            same(a.today, b.today) && same(a.earlierToday, b.earlierToday) && a.earlier == b.earlier
        }
    }

    /// Same pages with the same titles, in the same order.
    static func same(_ a: [HistoryEntry], _ b: [HistoryEntry]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.url == $1.url && $0.title == $1.title }
    }

    /// Drops future entries (clock set back) and ones older than `earlierDays`.
    static func group(_ entries: [HistoryEntry], now: Date, calendar: Calendar = .current, todayLimit: Int = 15,
                      dayLimit: Int = 40, earlierDays: Int = 7) -> Grouped {
        let today = calendar.startOfDay(for: now)
        var byDay: [Int: [HistoryEntry]] = [:]
        var seen: [Int: Set<String>] = [:]
        for entry in entries.sorted(by: { $0.lastVisit > $1.lastVisit }) where isListed(entry) {
            let start = calendar.startOfDay(for: entry.lastVisit)
            guard let ago = calendar.dateComponents([.day], from: start, to: today).day, (0...earlierDays).contains(ago),
                  seen[ago, default: []].insert(entry.url.absoluteString).inserted else { continue }
            // The same title on the same site that day (a search's address filling in) is one page.
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, !seen[ago, default: []].insert("\(HistoryStore.normalizedHost(entry.url))\n\(title)").inserted { continue }
            byDay[ago, default: []].append(entry)
        }
        var grouped = Grouped()
        let todays = byDay[0] ?? []
        grouped.today = Array(todays.prefix(todayLimit))
        grouped.earlierToday = Array(todays.dropFirst(todayLimit).prefix(dayLimit))
        grouped.earlier = byDay.keys.filter { $0 > 0 }.sorted().compactMap { ago in
            guard let start = calendar.date(byAdding: .day, value: -ago, to: today), let pages = byDay[ago] else { return nil }
            return Day(start: start, entries: Array(pages.prefix(dayLimit)))
        }
        return grouped
    }

    /// Whether a visit is a page you saw: not a redirect hop, a sign-in bounce, or an address nobody titled.
    static func isListed(_ entry: HistoryEntry) -> Bool {
        let url = entry.url
        let host = HistoryStore.normalizedHost(url), path = url.path.lowercased()
        if redirectHosts.union(signInHosts).contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return false }
        if host.hasPrefix("google.") || host.contains(".google."), ["/url", "/aclk", "/imgres", "/sorry/index"].contains(path) { return false }
        if host == "youtube.com", path == "/redirect" { return false }
        if signInPaths.contains(where: { path.hasPrefix($0) }) { return false }
        // No title and an address with a query: a hop that never drew a page.
        let untitled = entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && HistoryStore.fileName(of: url) == nil
        return !(untitled && (url.query != nil || url.fragment != nil))
    }

    private static let redirectHosts: Set<String> = ["t.co", "l.facebook.com", "lm.facebook.com", "l.instagram.com", "l.messenger.com",
                                                     "out.reddit.com", "link.zhihu.com", "weixin110.qq.com", "safelinks.protection.outlook.com"]
    private static let signInHosts: Set<String> = ["accounts.google.com", "login.microsoftonline.com", "login.microsoft.com", "login.live.com",
                                                   "appleid.apple.com", "idmsa.apple.com", "accounts.youtube.com"]
    private static let signInPaths = ["/login/oauth", "/oauth/", "/oauth2/", "/o/oauth2", "/saml", "/sso/", "/signin-oidc", "/auth/callback"]

    /// Title on one line, truncated past `limit` characters; with no title, the site and path.
    static func menuTitle(_ entry: HistoryEntry, limit: Int = 60) -> String {
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = entry.url
        guard title.isEmpty, HistoryStore.fileName(of: url) == nil, let host = url.host() else {
            return shortened(HistoryStore.shownTitle(title, url: url), limit: limit)
        }
        var path = url.path.removingPercentEncoding ?? url.path
        while path.hasSuffix("/") { path.removeLast() }
        return shortened(host.lowercased().withoutWWW + path, limit: limit)
    }

    static func shortened(_ text: String, limit: Int = 60) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard line.count > limit else { return line }
        return line.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Yesterday, else weekday and date, localized.
    static func title(of day: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)), calendar.isDate(day, inSameDayAs: yesterday) {
            // Said of the real yesterday, as the formatter only knows it.
            formatter.dateStyle = .full
            formatter.doesRelativeDateFormatting = true
            return formatter.string(from: calendar.date(byAdding: .day, value: -1, to: Date()) ?? day)
        }
        formatter.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        return formatter.string(from: day)
    }
}

/// Builds the History menu on open (#271): Recently Closed, today's pages, and a submenu per earlier day. Private
/// windows' tabs are never listed.
final class HistoryMenu: NSObject, NSMenuDelegate {
    static let shared = HistoryMenu()

    /// Tags filled items so the next open removes them.
    private static let pageID = NSUserInterfaceItemIdentifier("ZigzagHistoryMenuPage")

    private static let recentlyClosedID = NSUserInterfaceItemIdentifier("ZigzagHistoryMenuRecentlyClosed")
    private static var recentlyClosedTitle: String {
        String(localized: "Recently Closed", comment: "History menu item: a submenu of the tabs and windows you closed lately.")
    }

    /// Dimmed when empty.
    static func makeRecentlyClosedItem() -> NSMenuItem {
        let item = NSMenuItem(title: recentlyClosedTitle, action: nil, keyEquivalent: "")
        item.identifier = recentlyClosedID
        return item
    }

    private let noShortcuts = Pages()
    /// Day submenus' delegates, held here since menus hold them weakly.
    private var days: [Pages] = []

    /// The last pages read, shown at once while a fresh read runs off the main thread.
    private var shown: (profile: UUID, day: Date, grouped: HistoryMenuDays.Grouped)?
    private var reading: Task<Void, Never>?

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Skip during shortcut lookups (⌘ key down); every shortcut is on a fixed item.
        if let event = NSApp.currentEvent, event.type == .keyDown, event.modifierFlags.contains(.command) { return }
        let controller = WindowManager.shared.keyController
        if let index = menu.items.firstIndex(where: { $0.identifier == Self.recentlyClosedID }) {
            fillRecentlyClosed(menu.items[index], from: controller)
        }
        let history = (controller?.tabManager.profile ?? Profiles.shared.default).history
        let now = Date(), day = Calendar.current.startOfDay(for: now)
        if let shown, shown.profile == history.profile, shown.day == day {
            fillPages(menu, shown.grouped, now: now)
        } else {
            fillPages(menu, HistoryMenuDays.Grouped(), now: now)
        }
        reading?.cancel()
        reading = Task { [weak self, weak menu] in
            let since = Calendar.current.date(byAdding: .day, value: -7, to: day) ?? day
            let entries = await history.pages(since: since, limit: 3000)
            // Sorting and sifting a week of visits is the slow part: off the main thread too, like the read.
            let grouped = await Task.detached(priority: .userInitiated) { HistoryMenuDays.group(entries, now: now) }.value
            guard let self, !Task.isCancelled else { return }
            let changed = self.shown.map { $0.profile != history.profile || $0.day != day || $0.grouped != grouped } ?? true
            self.shown = (history.profile, day, grouped)
            // Filled again only when it differs, so an open menu doesn't redraw under the pointer.
            if changed, let menu { self.fillPages(menu, grouped, now: now) }
        }
    }

    /// Today's pages after Recently Closed, then Earlier Today and a submenu per earlier day.
    private func fillPages(_ menu: NSMenu, _ grouped: HistoryMenuDays.Grouped, now: Date) {
        for item in menu.items where item.identifier == Self.pageID { menu.removeItem(item) }
        days.removeAll()
        guard let index = menu.items.firstIndex(where: { $0.identifier == Self.recentlyClosedID }) else { return }
        var at = index + 1
        func add(_ item: NSMenuItem) {
            item.identifier = Self.pageID
            menu.insertItem(item, at: at)
            at += 1
        }
        if !grouped.today.isEmpty {
            add(.separator())
            grouped.today.forEach { add(Self.pageItem($0)) }
            if !grouped.earlierToday.isEmpty {
                add(Self.dayItem(String(localized: "Earlier Today", comment: "History menu item: a submenu of the pages visited today before the ones listed above it."), grouped.earlierToday))
            }
        }
        if !grouped.earlier.isEmpty {
            add(.separator())
            for day in grouped.earlier { add(Self.dayItem(HistoryMenuDays.title(of: day.start, now: now), day.entries)) }
        }
    }

    private func fillRecentlyClosed(_ recentlyClosedItem: NSMenuItem, from controller: BrowserWindowController?) {
        let recentlyClosed = NSMenu(title: Self.recentlyClosedTitle)
        recentlyClosed.delegate = noShortcuts
        // Private windows' closed tabs are never listed.
        if let controller, !controller.tabManager.isPrivate {
            for closed in controller.tabManager.recentlyClosedTabs.prefix(10) {
                let item = SidebarMenus.Item(HistoryMenuDays.shortened(HistoryStore.shownTitle(closed.title, url: closed.url))) { [weak controller] in
                    guard let controller else { return }
                    controller.window?.makeKeyAndOrderFront(nil)
                    controller.tabManager.reopenClosedTab(closed.id)
                }
                item.image = Self.icon(for: closed.url)
                recentlyClosed.addItem(item)
            }
        }
        let windows = WindowManager.shared.recentlyClosedWindows.prefix(5)
        if !windows.isEmpty, !recentlyClosed.items.isEmpty { recentlyClosed.addItem(.separator()) }
        for window in windows {
            let item = SidebarMenus.Item(String(localized: "Window with \(window.tabCount) Tabs", comment: "History › Recently Closed: a closed window, with how many tabs it had.")) {
                WindowManager.shared.reopenClosedWindow(window.id)
            }
            item.image = Tokens.Symbol.image("macwindow", size: 13)
            // Tooltip with the page it showed, to tell windows apart.
            if let shown = window.shown, let url = shown.url { item.toolTip = HistoryStore.shownTitle(shown.customTitle ?? shown.title, url: url) }
            recentlyClosed.addItem(item)
        }
        recentlyClosedItem.submenu = recentlyClosed.items.isEmpty ? nil : recentlyClosed
    }

    private static func pageItem(_ entry: HistoryEntry) -> NSMenuItem {
        let url = entry.url
        let item = SidebarMenus.Item(HistoryMenuDays.menuTitle(entry)) { open(url) }
        item.image = icon(for: url)
        item.toolTip = url.absoluteString
        return item
    }

    /// Filled when the submenu opens.
    private static func dayItem(_ title: String, _ entries: [HistoryEntry]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        let pages = Pages { menu in
            entries.forEach { menu.addItem(pageItem($0)) }
            menu.addItem(.separator())
            menu.addItem(SidebarMenus.Item(String(localized: "Show History", comment: "History menu item.")) {
                NSApp.sendAction(#selector(AppDelegate.showHistory(_:)), to: nil, from: nil)
            })
        }
        menu.delegate = pages
        shared.days.append(pages)
        item.submenu = menu
        return item
    }

    /// Opens in the current tab, as Chrome does; ⌘-click opens a new tab.
    private static func open(_ url: URL) {
        let newTab = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        guard let controller = WindowManager.shared.keyController else { WindowManager.shared.openFromZigzag(url); return }
        controller.window?.makeKeyAndOrderFront(nil)
        controller.open(url, disposition: newTab ? .foregroundTab : .currentTab)
    }

    private static func icon(for url: URL) -> NSImage {
        guard let icon = SiteIcons.shownIcon(for: url)?.copy() as? NSImage else { return Tokens.Symbol.image("globe", size: 13) }
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    /// Fills itself on first open, so shortcut lookups never build it.
    final class Pages: NSObject, NSMenuDelegate {
        var fill: ((NSMenu) -> Void)?

        init(fill: ((NSMenu) -> Void)? = nil) { self.fill = fill }

        func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                                  action: UnsafeMutablePointer<Selector?>) -> Bool { false }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let fill else { return }
            self.fill = nil
            fill(menu)
        }
    }
}
