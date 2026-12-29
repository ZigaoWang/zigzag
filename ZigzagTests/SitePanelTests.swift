import AppKit
import Testing
import WebKit
@testable import Zigzag

/// How Site Controls lays out its actions: one row when the names fit, even rows otherwise, never one alone.
@MainActor
struct SitePanelTests {
    /// The names' widths: with room around them, and whole but snug.
    private let comfortable: CGFloat = 63, tightest: CGFloat = 55

    private func rows(_ count: Int, _ width: CGFloat) -> [Int] {
        SitePanel.actionRows(count: count, width: width, comfortable: comfortable, tightest: tightest)
    }

    @Test func allOnOneRowWhenTheyFit() {
        for count in 2...5 {
            #expect(rows(count, comfortable * CGFloat(count)) == [count])
        }
    }

    /// Names that show whole but snugly still keep one row: Share, Copy Link, Capture and Translate across a 300pt panel.
    @Test func oneRowWhileTheNamesShowWhole() {
        #expect(rows(4, tightest * 4) == [4])
        #expect(rows(4, tightest * 4 - 1) == [2, 2])
    }

    /// The narrowest sidebar (a 176pt lane) used to leave Reader alone on a third row.
    @Test func fiveInANarrowPanelAreThreeOverTwo() {
        #expect(rows(5, 176) == [3, 2])
        #expect(rows(5, 200) == [3, 2])
        #expect(rows(5, 268) == [3, 2])
    }

    @Test func noActionSitsAloneUnderTheOthers() {
        for count in 2...5 {
            for width in stride(from: CGFloat(110), through: 340, by: 2) {
                let layout = rows(count, width)
                #expect(layout.reduce(0, +) == count)
                // Every row as full as the first, or one shorter, and the shorter ones last.
                #expect(layout == layout.sorted(by: >))
                #expect(layout.first! - layout.last! <= 1)
                if layout.count > 1 { #expect(layout.last! > 1, "count \(count) width \(width): \(layout)") }
            }
        }
    }

    @Test func fewerActionsWhenSomeAreHidden() {
        // Translate or Reader gone: four, three, two.
        #expect(rows(4, 176) == [2, 2])
        #expect(rows(3, 176) == [3])
        #expect(rows(2, 176) == [2])
        // Narrow enough for two to a row: two over two, and three keep one row snugly rather than two over one.
        #expect(rows(4, 130) == [2, 2])
        #expect(rows(3, 170) == [3])
    }

    @Test func tooNarrowForAnyNameStillLaysOut() {
        #expect(rows(5, 40) == [3, 2])
        #expect(rows(3, 40) == [3])
        #expect(rows(1, 40) == [1])
        #expect(rows(0, 200) == [])
    }

    @Test func theCookieScopeFitsAboveItsMenu() throws {
        let scope = SiteCookiePolicy.Choice.allowSignIn.detail
        let row = PanelRow.choice("Cookies", options: ["Block", "Allow"], selected: 1,
                                  status: { $0 == 1 ? scope : "Blocked" }) { _ in }
        let note = try #require(row.subviews.compactMap { $0 as? Label }.first { $0.stringValue == scope })
        for width: CGFloat in [240, 200, 268] {
            row.frame.size = NSSize(width: width, height: row.height(for: width))
            row.layoutSubtreeIfNeeded()
            #expect(note.frame.height > note.lineHeight)
            #expect(note.cell?.wraps == true)
            #expect(note.frame.maxY < row.debugControl.frame.minY)
            #expect(row.debugControl.frame.maxY <= row.bounds.maxY)
        }
        row.debugChoose(0)
        row.frame.size.height = row.height(for: row.bounds.width)
        row.layoutSubtreeIfNeeded()
        #expect(note.frame.height == note.lineHeight)
        #expect(note.usesSingleLineMode)
    }

    /// The panel's margins count from a row's ink: a dropdown's box, or the caps and baseline of its words.
    @Test func rowSlackCountsFromTheInk() {
        let dropdown = PanelRow.choice("Open in", options: ["Any Space"], selected: 0) { _ in }
        #expect(dropdown.topSlack == (PanelRow.height - Tokens.Page.controlHeight) / 2)
        #expect(dropdown.bottomSlack == (PanelRow.height - Tokens.Page.controlHeight) / 2)
        let toggle = PanelRow.toggle("Ad blocking", on: true, status: { _ in "On for this site" }) { _ in }
        #expect(toggle.bottomSlack > 0 && toggle.bottomSlack <= (PanelRow.height - Tokens.Metric.toggleSize.height) / 2)
        let link = PanelLinkRow("Permissions", goes: true) {}
        #expect(link.topSlack > 0 && link.bottomSlack > 0)
        #expect(link.topSlack + link.bottomSlack < PanelLinkRow.height - Tokens.TypeSize.body / 2)
    }
}

/// Site Controls says when it closes, so Settings' list of sites shows what was chosen in it.
@MainActor
struct SitePanelClosingTests {
    @Test func closingSaysSo() throws {
        let tab = Tab(url: try #require(URL(string: "https://example.com/")), title: "Example", spaceID: UUID())
        let panel = try #require(SitePanel.forTesting(tab: tab))
        var heard = 0
        let token = SitePanel.closed.observe { heard += 1 }
        defer { token.cancel() }
        panel.close()
        #expect(heard == 1)
    }
}

/// Site Controls reads top down (#384): the site and its connection, the actions, This Site's everyday switches with
/// what the site asked for, the lines into the other pages, and the extensions last; what's set once is on More for
/// This Site, where each control still works.
@MainActor
@Suite(.serialized)
struct SitePanelLayoutTests {
    private let url = URL(string: "https://layout-384.example.com/page")!

    /// Each kept choice the panel can change, in a scratch store for the test.
    private func beginStores() throws -> () -> Void {
        let suite = "zigzag-site-panel-layout-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = (SitePermissions.defaults, KeepAwake.defaults, SiteUserAgents.defaults, SiteCookiePolicy.defaults)
        let savedRuleStore = SiteCookiePolicy.ruleStore
        let savedIfMade = SiteCookiePolicy.storeIfMade, savedRevoke = SiteCookiePolicy.storeForRevoke
        let savedLog = SiteCookiePolicy.logInteraction, savedClear = SiteCookiePolicy.clearStatistics
        let savedTabs = SiteControl.openTabs, savedReload = SiteControl.reload
        let savedToast = SiteCookiePrompt.presentToast
        SitePermissions.defaults = defaults
        KeepAwake.defaults = defaults
        SiteUserAgents.defaults = defaults
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.ruleStore = nil
        SiteCookiePolicy.storeIfMade = { _ in nil }
        SiteCookiePolicy.storeForRevoke = { _ in nil }
        SiteCookiePolicy.logInteraction = { _, _, done in done() }
        SiteCookiePolicy.clearStatistics = { _, _ in }
        SiteControl.openTabs = { [] }
        SiteControl.reload = { _ in }
        SiteCookiePrompt.presentToast = { _, _, _ in }
        SitePermissions.forgetAsked()
        return {
            (SitePermissions.defaults, KeepAwake.defaults, SiteUserAgents.defaults, SiteCookiePolicy.defaults) = before
            SiteCookiePolicy.ruleStore = savedRuleStore
            SiteCookiePolicy.storeIfMade = savedIfMade
            SiteCookiePolicy.storeForRevoke = savedRevoke
            SiteCookiePolicy.logInteraction = savedLog
            SiteCookiePolicy.clearStatistics = savedClear
            SiteControl.openTabs = savedTabs
            SiteControl.reload = savedReload
            SiteCookiePrompt.presentToast = savedToast
            SitePermissions.forgetAsked()
            defaults.removeScratchSuite(suite)
        }
    }

    private func withStores(_ body: () throws -> Void) throws {
        let restore = try beginStores()
        defer { restore() }
        try body()
    }

    private func withStores(_ body: () async throws -> Void) async throws {
        let restore = try beginStores()
        defer { restore() }
        try await body()
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func panel(touch: Bool = false) throws -> SitePanel {
        let tab = Tab(url: url, title: "Example", spaceID: UUID())
        let panel = try #require(SitePanel.forTesting(tab: tab, touch: touch))
        panel.frame = NSRect(x: 0, y: 0, width: SitePanel.width, height: 900)
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    @Test func theFirstPageReadsTopDown() throws {
        try withStores {
            let panel = try panel()
            defer { panel.close() }
            let order = panel.debugState["order"] as? [String] ?? []
            #expect(order == ["site", "connection", "This Site", "Permissions", "More for This Site"])
            let rows = panel.debugState["rows"] as? [String] ?? []
            // Compatibility mode, while off, on More for This Site.
            #expect(!rows.contains { $0.hasPrefix(SitePanel.compatibilityTitle) })
            #expect((panel.debugState["more"] as? [String] ?? []).last == "\(SitePanel.compatibilityTitle): off")
            #expect(rows.contains("Ad blocking: on"))
            #expect(rows.contains { $0.hasPrefix("Dark page: ") })
        }
    }

    /// A site without an icon has a globe as large as other sites' icons, so it starts where the rows do.
    @Test func theGlobeFillsTheIconsPlace() throws {
        try withStores {
            let panel = try panel()
            defer { panel.close() }
            let icon = try #require(PanelPolishShots.all(panel).compactMap { $0 as? FaviconView }.first)
            let ink = Tokens.Symbol.inkSize("globe", size: icon.globeSize)
            #expect(abs(ink.width - icon.frame.width) <= 1, "globe \(ink.width), icon \(icon.frame.width)")
        }
    }

    @Test func theRareChoicesAreOnTheirOwnPage() throws {
        try withStores {
            let panel = try panel()
            defer { panel.close() }
            let rows = panel.debugState["rows"] as? [String] ?? []
            let more = panel.debugState["more"] as? [String] ?? []
            #expect(more.contains("Keep tabs awake: off"))
            #expect(more.contains { $0.hasPrefix("\(SiteUserAgents.title): ") })
            #expect(!rows.contains { $0.hasPrefix("Keep tabs awake") || $0.hasPrefix(SiteUserAgents.title) })
            // Its line opens it, with a way back.
            #expect((panel.debugState["links"] as? [String] ?? []).contains(SitePanel.moreTitle))
            panel.debugPage("morepage")
            #expect(panel.page == .more)
            panel.show(.main)
            #expect(panel.page == .main)
        }
    }

    @Test func eachControlOnMoreStillWorks() throws {
        try withStores {
            let panel = try panel()
            defer { panel.close() }
            panel.debugPage("morepage")
            panel.debugChooseRow("1 Keep tabs awake")
            #expect(KeepAwake.isOn(for: url))
            panel.debugChooseRow("0 Keep tabs awake")
            #expect(!KeepAwake.isOn(for: url))
            panel.debugChooseRow("1 \(SiteUserAgents.title)")
            #expect(SiteUserAgents.choice(for: url) == SiteUserAgents.offered(with: nil)[1])
            panel.debugChooseRow("0 \(SiteUserAgents.title)")
            #expect(SiteUserAgents.choice(for: url) == nil)
        }
    }

    /// Choosing Third-party cookies on More for This Site keeps the choice and reloads the page once.
    @Test func choosingThirdPartyCookiesInSiteControlsReloadsThePage() throws {
        try withStores {
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            // Give the panel a live page without starting a network request.
            let tab = Tab(url: nil, title: "Example", spaceID: UUID())
            defer { tab.close() }
            tab.ensureWebView()
            tab.debugShow(url)
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            panel.frame = NSRect(x: 0, y: 0, width: SitePanel.width, height: 900)
            panel.layoutSubtreeIfNeeded()
            panel.debugPage("morepage")
            panel.debugChooseRow("1 \(SiteControl.crossSiteCookies.title)")
            #expect(SiteCookiePolicy.choice(forSite: "layout-384.example.com") == .allowSignIn)
            #expect(reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)])
        }
    }

    @Test func clearingACookieOverrideShowsTheParentRule() throws {
        try withStores {
            SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com")
            let panel = try panel()
            defer { panel.close() }
            panel.debugPage("morepage")
            let title = SiteControl.crossSiteCookies.title
            @MainActor func row() -> String? {
                (panel.debugState["more"] as? [String])?.first { $0.hasPrefix(title + ": ") }
            }
            let inherited = "\(title): Use setting from example.com (\(SiteCookiePolicy.Choice.blockThirdParty.detail))"
            #expect(row() == inherited)
            let originalHeight = panel.frame.height
            panel.debugChooseRow("1 \(title)")
            #expect(SiteCookiePolicy.choice(for: url) == .allowSignIn)
            panel.layoutSubtreeIfNeeded()
            let scroll = try #require(panel.debugState["scroll"] as? [String: CGFloat])
            let body = try #require(scroll["body"])
            let viewport = try #require(scroll["viewport"])
            #expect(body <= viewport)
            panel.debugChooseRow("0 \(title)")
            #expect(panel.frame.height == originalHeight)
            #expect(SiteCookiePolicy.choice(forSite: "layout-384.example.com") == nil)
            #expect(SiteCookiePolicy.choice(for: url) == .blockThirdParty)
            #expect(row() == inherited)
        }
    }

    /// The explicit Ask About Cookies… action opens the prompt without changing the site's current choice.
    @Test func promptActionOpensQuestionWithoutChangingChoice() async throws {
        try await withStores {
            let before = Library.shared.snapshot
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            let tab = Tab(url: url, title: "Example", spaceID: space)
            manager.adopt([tab], in: space)
            manager.restoreSelection([space: tab.id], currentSpaceID: space)
            defer {
                controller.window?.close()
                manager.invalidate()
                Library.shared.restore(before)
            }
            let panel = try #require(SitePanel.forTesting(tab: tab, controller: controller))
            defer { panel.close() }
            panel.frame = NSRect(x: 0, y: 0, width: SitePanel.width, height: 900)
            panel.layoutSubtreeIfNeeded()
            panel.debugPage("morepage")
            panel.debugRowMenu("action \(SiteControl.crossSiteCookies.title)")
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(PermissionPrompt.debugButtons(in: controller) == ["Not now", "Block all", "Allow embedded sign-in"])
            #expect(SiteCookiePolicy.choice(forSite: "layout-384.example.com") == nil)
            PermissionPrompt.debugAnswer(nil, in: controller)
            #expect(await until { !PermissionPrompt.isShowing(in: controller) })
        }
    }

    /// On Slack with an older Safari, the row says what it's sent and why, and its menu replaces it (#715).
    @Test func theUserAgentRowSaysWhatSlackIsSent() throws {
        try withStores {
            let before = SiteUserAgents.installedSafari
            SiteUserAgents.installedSafari = "18.6"
            defer { SiteUserAgents.installedSafari = before }
            let slack = try #require(URL(string: "https://app.slack.com/client"))
            let note = try #require(SiteUserAgents.builtIn(for: slack)?.status)
            let tab = Tab(url: slack, title: "Slack", spaceID: UUID())
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            panel.frame = NSRect(x: 0, y: 0, width: SitePanel.width, height: 900)
            panel.layoutSubtreeIfNeeded()
            @MainActor func row() -> String? { (panel.debugState["more"] as? [String] ?? []).first { $0.hasPrefix(SiteUserAgents.title + ": ") } }
            let shown = "Safari \(SiteUserAgents.latestSafari())"
            #expect(row() == "\(SiteUserAgents.title): \(shown) (\(note))")
            panel.debugChooseRow("1 \(SiteUserAgents.title)")
            #expect(SiteUserAgents.choice(for: slack) == .own)
            #expect(row() == "\(SiteUserAgents.title): \(SiteUserAgents.ownTitle)")
            panel.debugChooseRow("3 \(SiteUserAgents.title)")
            #expect(SiteUserAgents.choice(for: slack) == .safariLatest)
            #expect(row() == "\(SiteUserAgents.title): \(SiteUserAgents.safariLatestTitle)")
            panel.debugChooseRow("4 \(SiteUserAgents.title)")
            #expect(SiteUserAgents.choice(for: slack) == .chrome)
            panel.debugChooseRow("0 \(SiteUserAgents.title)")
            #expect(SiteUserAgents.choice(for: slack) == nil)
            #expect(row() == "\(SiteUserAgents.title): \(shown) (\(note))")
            // Any other site keeps Default and no line.
            let other = try self.panel()
            defer { other.close() }
            #expect((other.debugState["more"] as? [String] ?? []).contains("\(SiteUserAgents.title): \(SiteUserAgents.defaultTitle)"))
        }
    }

    /// What the site asked for is on the first page too, and a choice there is the one the Permissions page shows.
    @Test func anAskedPermissionIsOnThePermissionsPage() throws {
        try withStores {
            let origin = try #require(SiteOrigin.of(url))
            SitePermissions.noteAsked(.notifications, origin: origin, isPrivate: false, profile: Profile.defaultID)
            SitePermissions.setChoice(.allow, for: .notifications, origin: origin, profile: Profile.defaultID)
            let panel = try panel()
            defer { panel.close() }
            let notifications = SitePermission.notifications.title
            // Not a row of This Site: Permissions says it in its summary, and the row is on its page.
            #expect(!(panel.debugState["rows"] as? [String] ?? []).contains { $0.hasPrefix(notifications) })
            #expect((panel.debugState["permissions"] as? [String] ?? []).contains { $0.hasPrefix(notifications + ":") })
            #expect(panel.debugState["permissionsValue"] as? String == PermissionChoice.summary([.allow]))
        }
    }

    /// JavaScript blocked on the Permissions page is counted on the line that led there at once.
    @Test func theJavaScriptChoiceIsInThePermissionsLine() throws {
        try withStores {
            let scratch = "zigzag-site-panel-scripts-\(UUID().uuidString)", before = SiteJavaScript.defaults
            let defaults = try #require(UserDefaults(suiteName: scratch))
            SiteJavaScript.defaults = defaults
            defer { SiteJavaScript.defaults = before; defaults.removeScratchSuite(scratch) }
            let panel = try panel()
            defer { panel.close() }
            #expect(panel.debugState["permissionsValue"] as? String == "")
            panel.debugPage("permissions")
            panel.debugChooseRow("1 JavaScript")
            #expect(panel.debugState["permissionsValue"] as? String == PermissionChoice.summary([.block]))
            #expect(panel.page == .permissions)
        }
    }

    /// The next video, or Back, on the same site: Copy Link and Share take the page that's there now.
    @Test func theLinkIsThePagesOwnNow() throws {
        try withStores {
            let tab = Tab(url: url, title: "Example", spaceID: UUID())
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            #expect(panel.pageURL == url)
            let next = url.appending(path: "next")
            tab.debugShow(next)
            #expect(panel.pageURL == next)
        }
    }

    /// ⌘+ and ⌘− work with the panel open: its Zoom row says where they left the page, and steps on from there.
    @Test func theZoomRowFollowsThePage() throws {
        try withStores {
            let tab = Tab(url: url, title: "Example", spaceID: UUID())
            defer { tab.close(); ZoomLevels.forget(host: "layout-384.example.com") }
            let page = tab.ensureWebView()
            page.pageZoom = 1
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            #expect(panel.debugState["zoom"] as? String == "100%")
            page.pageZoom = 1.25
            #expect(panel.debugState["zoom"] as? String == "125%")
            panel.debugZoom("in")
            #expect(page.pageZoom == 1.5)
        }
    }

    /// Closed after a zoom was typed, or anything else was pressed in it, the page has the keyboard again.
    @Test func closingGivesThePageTheKeyboard() throws {
        try withStores {
            let tab = Tab(url: url, title: "Example", spaceID: UUID())
            defer { tab.close() }
            let page = tab.ensureWebView()
            let window = NSWindow(contentRect: NSRect(x: -5000, y: 200, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let content = try #require(window.contentView)
            page.frame = content.bounds
            content.addSubview(page)
            window.orderBack(nil)
            let other = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
            content.addSubview(other)

            let first = try #require(SitePanel.forTesting(tab: tab))
            content.addSubview(first)
            window.makeFirstResponder(nil)
            first.close()
            #expect(window.firstResponder === page)

            // A field you went to since keeps it.
            let second = try #require(SitePanel.forTesting(tab: tab))
            content.addSubview(second)
            window.makeFirstResponder(other)
            second.close()
            #expect(window.firstResponder !== page && window.firstResponder !== window)
        }
    }

    /// Reset Permissions acts on every row over it, so it stands apart from them.
    @Test func resetStandsApartFromThePermissions() throws {
        try withStores {
            let origin = try #require(SiteOrigin.of(url))
            SitePermissions.noteAsked(.notifications, origin: origin, isPrivate: false, profile: Profile.defaultID)
            SitePermissions.setChoice(.allow, for: .notifications, origin: origin, profile: Profile.defaultID)
            let panel = try panel()
            defer { panel.close() }
            panel.debugPage("permissions")
            panel.layoutSubtreeIfNeeded()
            @MainActor func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: panel) }
            let shown = PanelPolishShots.all(panel).filter { !$0.isHiddenOrHasHiddenAncestor }
            let rows = shown.compactMap { $0 as? PanelRow }.map { frame($0) }
            let reset = try #require(shown.compactMap { $0 as? PanelLinkRow }.first { $0.debugTitle == "Reset Permissions" })
            try #require(rows.count >= 2)
            #expect(abs(rows[1].minY - rows[0].maxY) <= 0.5)
            #expect(abs(frame(reset).minY - rows[rows.count - 1].maxY - Tokens.Space.x6) <= 0.5, "\(rows), Reset Permissions \(frame(reset))")
        }
    }

    /// Opened by a finger, its rows into pages are 44 points tall, as This Site's are.
    @Test func aFingerGetsTallRows() throws {
        try withStores {
            let touched = try panel(touch: true)
            #expect(PanelLinkRow.height == TouchTargets.size)
            #expect(ConnectionLine.height == TouchTargets.size)
            #expect(PanelRow.height >= TouchTargets.size)
            touched.close()
            let clicked = try panel()
            defer { clicked.close() }
            #expect(PanelLinkRow.height == Tokens.Page.rowHeight)
        }
    }

    private func panel(for tab: Tab) throws -> SitePanel {
        let panel = try #require(SitePanel.forTesting(tab: tab))
        panel.frame = NSRect(x: 0, y: 0, width: SitePanel.width, height: 900)
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    @Test func aOneDayGrantShowsExpiryAndRevokesToAsk() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let origin = try #require(SiteOrigin.of(url))
                SitePermissions.noteAsked(.notifications, origin: origin, isPrivate: false, profile: Profile.defaultID)
                SitePermissions.setRowChoice(.oneDay, for: .notifications, origin: origin, profile: Profile.defaultID)
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
                defer { token.cancel() }
                let panel = try panel()
                defer { panel.close() }
                panel.debugPage("permissions")
                let rows = panel.debugState["permissions"] as? [String] ?? []
                let expected = "\(SitePermission.notifications.title): For One Day (\(SitePermissions.expiryText(start.addingTimeInterval(SitePermissions.temporaryLifetime))))"
                #expect(rows.contains(expected))
                #expect(!rows.contains { $0.contains("For One Day (For One Day") })
                #expect(panel.debugPermissionOptions(SitePermission.notifications.title).contains(PermissionRowChoice.oneDay.title))
                #expect(panel.debugPermissionActions(SitePermission.notifications.title) == [SitePanel.revokeOneDayTitle])
                panel.debugPermissionRevoke(SitePermission.notifications.title)
                #expect(SitePermissions.temporaryGrant(for: .notifications, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.choice(.notifications, origin: origin, profile: Profile.defaultID) == .ask)
                #expect(ended.map(\.1) == [origin])
                let after = panel.debugState["permissions"] as? [String] ?? []
                #expect(after.contains("\(SitePermission.notifications.title): Ask"))
                #expect(!after.contains { $0.contains("Allowed until") })
            }
        }
    }

    @Test func aOneDayGrantExpiryRemovesRowWhenNotAsked() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let origin = try #require(SiteOrigin.of(url))
                SitePermissions.setRowChoice(.oneDay, for: .notifications, origin: origin, profile: Profile.defaultID)
                let panel = try panel()
                defer { panel.close() }
                panel.debugPage("permissions")
                #expect((panel.debugState["permissions"] as? [String] ?? []).contains { $0.hasPrefix(SitePermission.notifications.title + ":") })
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.expireTemporaryGrants()
                let rows = panel.debugState["permissions"] as? [String] ?? []
                #expect(!rows.contains { $0.hasPrefix(SitePermission.notifications.title + ":") })
                #expect(!rows.contains { $0.contains("Allowed until") })
                #expect(panel.debugState["permissionsValue"] as? String == "")
            }
        }
    }

    @Test func aOneDayGrantExpiryRefreshesOpenPanelToAskWhenAsked() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let origin = try #require(SiteOrigin.of(url))
                SitePermissions.noteAsked(.notifications, origin: origin, isPrivate: false, profile: Profile.defaultID)
                SitePermissions.setRowChoice(.oneDay, for: .notifications, origin: origin, profile: Profile.defaultID)
                let panel = try panel()
                defer { panel.close() }
                panel.debugPage("permissions")
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.expireTemporaryGrants()
                let rows = panel.debugState["permissions"] as? [String] ?? []
                #expect(rows.contains("\(SitePermission.notifications.title): Ask"))
                #expect(!rows.contains { $0.contains("Allowed until") })
            }
        }
    }

    @Test func aOneDayGrantIsNotOfferedInAPrivateWindow() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let origin = try #require(SiteOrigin.of(url))
                SitePermissions.setChoice(.allow, for: .camera, origin: origin, profile: Profile.defaultID)
                let privateTab = Tab(url: url, title: "Example", spaceID: UUID())
                privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
                let panel = try panel(for: privateTab)
                defer { panel.close() }
                panel.debugPage("permissions")
                #expect(panel.debugPermissionOptions(SitePermission.camera.title) == ["Ask", "Allow", "Block"])
                panel.debugPermissionRow("0 oneday")
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
            }
        }
    }

    @Test func aPrivateWindowRowFollowsProfileTempUntilExpiry() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let origin = try #require(SiteOrigin.of(url))
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
                let privateTab = Tab(url: url, title: "Example", spaceID: UUID())
                privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
                let panel = try panel(for: privateTab)
                defer { panel.close() }
                panel.debugPage("permissions")
                let title = SitePermission.camera.title
                let expected = "\(title): Allow (\(SitePermissions.expiryText(start.addingTimeInterval(SitePermissions.temporaryLifetime))))"
                #expect((panel.debugState["permissions"] as? [String] ?? []).contains(expected))
                #expect(panel.debugPermissionOptions(title) == ["Ask", "Allow", "Block"])
                #expect(!panel.debugPermissionEnabled(title))
                #expect(panel.debugPermissionActions(title).isEmpty)
                for arg in ["0 ask", "0 allow", "0 block", "0 oneday", "0 revoke"] {
                    panel.debugPermissionRow(arg)
                    #expect((panel.debugState["permissions"] as? [String] ?? []).contains(expected))
                    #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) != nil)
                }
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.expireTemporaryGrants()
                let rows = panel.debugState["permissions"] as? [String] ?? []
                #expect(!rows.contains { $0.hasPrefix(title + ":") })
            }
        }
    }

    @Test func aPrivateWindowCannotResetOrChangeAMixedPermission() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let host = try #require(SiteOrigin.of(url))
                let frame = "\(host)|embed:https://call.example"
                SitePermissions.remember("deny", subject: "camera", origin: host, profile: Profile.defaultID)
                try #require(SitePermissions.rememberTemporary("allow", subject: "camera", origin: frame, profile: Profile.defaultID))
                let tab = Tab(url: url, title: "Example", spaceID: UUID())
                tab.privateStore = .nonPersistent()
                let panel = try panel(for: tab)
                defer { panel.close() }
                panel.debugPage("permissions")
                let title = SitePermission.camera.title
                let expiry = SitePermissions.expiryText(start.addingTimeInterval(SitePermissions.temporaryLifetime))
                #expect((panel.debugState["permissions"] as? [String] ?? []).contains("\(title): Block (call.example · \(expiry))"))
                #expect(!panel.debugPermissionEnabled(title))
                #expect(panel.debugPermissionActions(title).isEmpty)
                panel.debugPermissionRow("reset")
                #expect(SitePermissions.temporaryAction("camera", origin: frame, profile: Profile.defaultID) == "allow")
                #expect(SitePermissions.action("camera", origin: host, profile: Profile.defaultID) == "deny")
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.expireTemporaryGrants()
                #expect(panel.debugPermissionEnabled(title))
                #expect((panel.debugState["permissions"] as? [String] ?? []).contains("\(title): Block"))
            }
        }
    }

    @Test func aEmbeddedTempGrantShowsInHostRowAndRevokes() async throws {
        try await withIsolatedSitePermissions {
            try withStores {
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let host = "https://meet.example", embed = "\(host)|embed:https://call.example"
                SitePermissions.noteAsked(.camera, origin: host, isPrivate: false, profile: Profile.defaultID)
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: host, profile: Profile.defaultID,
                                                           now: start.addingTimeInterval(1200)))
                let earliest = try #require(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID))
                let tab = Tab(url: URL(string: host + "/page"), title: "Meet", spaceID: UUID())
                let panel = try panel(for: tab)
                defer { panel.close() }
                panel.debugPage("permissions")
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
                defer { token.cancel() }
                let title = SitePermission.camera.title
                let expected = "\(title): For One Day (\(SitePermissions.expiryText(earliest.expiresAt)))"
                #expect((panel.debugState["permissions"] as? [String] ?? []).contains(expected))
                #expect(panel.debugPermissionActions(title) == [SitePanel.revokeOneDayTitle])
                #expect(panel.debugState["permissionsValue"] as? String == PermissionChoice.summary([.allow]))
                panel.debugPermissionRevoke(title)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: embed, profile: Profile.defaultID) == nil)
                #expect(Set(ended.map(\.1)) == Set([host, embed]))
                #expect((panel.debugState["permissions"] as? [String] ?? []).contains("\(title): Ask"))
                #expect(!(panel.debugState["permissions"] as? [String] ?? []).contains { $0.contains("Allowed until") })
            }
        }
    }
}
