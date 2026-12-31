import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Settings as a tab: its address names the section, and the section comes back from the address.
@MainActor
struct SettingsPageTests {
    @Test func eachSectionHasAnAddress() {
        #expect(SettingsPage.url(for: .general).absoluteString == "zigzag://settings")
        #expect(SettingsPage.url(for: .privacy).absoluteString == "zigzag://settings/privacy")
        for pane in SettingsPane.allCases {
            #expect(SettingsPage.pane(for: SettingsPage.url(for: pane)) == pane)
        }
    }

    /// Its space's color changed while Settings is open: switches that are on and the chosen section take the new accent
    /// at once, not when the pointer next passes over them.
    @Test func switchesTakeTheSpacesNewColorAtOnce() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Changing", color: .sky)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        let settings = SettingsView(pane: .sidebar)
        settings.frame = controller.root.bounds
        controller.root.addSubview(settings)
        defer { settings.removeFromSuperview() }
        settings.layoutSubtreeIfNeeded()
        let toggle = settings.debugEdgeSidebarToggle
        toggle.isOn = true
        let section = try #require(settings.selfAndDescendants(of: SelectionGlide.self).first)
        func accent() -> CGColor { settings.cgColor(Brand.Theme.for(settings).accent) }
        let old = accent()
        #expect(toggle.layer?.backgroundColor == old)

        Library.shared.setLook(space.withDefaultColors(.coral))
        for _ in 0..<100 where toggle.layer?.backgroundColor == old { try await Task.sleep(for: .milliseconds(20)) }
        #expect(accent() != old)
        #expect(toggle.layer?.backgroundColor == accent())
        #expect(section.tint.map { settings.cgColor($0) } == accent())
    }

    @Test func readsTheAddressAPageLeaves() {
        // What history.replaceState leaves for General, and an address typed by hand.
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/")) == .general)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/nothing")) == .general)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/shortcuts")) == .shortcuts)
    }

    @Test func addressesFromBeforeTheNewSectionsStillOpen() {
        // A Settings tab kept with the session names its section, so every name it may have saved still opens it.
        let saved: [String: SettingsPane] = ["general": .general, "spaces": .spaces, "passwords": .passwords, "privacy": .privacy,
                                             "translation": .translation, "extensions": .extensions, "shortcuts": .shortcuts]
        for (name, pane) in saved {
            #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/\(name)")) == pane)
        }
    }

    @Test func theNewSectionsHaveTheirOwnAddresses() {
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/appearance")) == .appearance)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/sidebar")) == .sidebar)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/tabs")) == .tabs)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/search")) == .search)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/mini")) == .mini)
        #expect(SettingsPage.url(for: .mini).absoluteString == "zigzag://settings/mini")
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/automation")) == .automation)
        #expect(SettingsPage.pane(for: URL(string: "zigzag://settings/developer")) == .developer)
    }

    @Test func theColumnKeepsItsOrder() {
        // The enum's order is the column's: a section added to it needs no second list, only its place.
        #expect(SettingsPane.allCases == [.general, .downloads, .appearance, .sidebar, .tabs, .spaces, .profiles, .search, .mini, .translation, .passwords,
                                          .privacy, .websiteData, .extensions, .network, .shortcuts, .automation, .developer])
    }

    @Test func theColumnIsInGroups() {
        let groups = SettingsPane.columnGroups(manyProfiles: false)
        #expect(groups.shared == [[.general, .downloads, .appearance, .sidebar, .tabs, .spaces, .profiles], [.search, .mini, .translation],
                                  [.passwords, .privacy], [.extensions, .network, .shortcuts, .automation, .developer]])
        #expect(groups.profile.isEmpty)
        // A gap before each group but the first.
        #expect(SettingsPane.groupStarts(manyProfiles: false) == [.search, .passwords, .extensions])
    }

    @Test func withMoreProfilesExtensionsLeavesItsGroup() {
        let groups = SettingsPane.columnGroups(manyProfiles: true)
        #expect(groups.shared == [[.general, .downloads, .appearance, .sidebar, .tabs, .spaces, .profiles], [.search, .mini, .translation],
                                  [.passwords, .privacy], [.shortcuts, .automation, .developer]])
        #expect(groups.profile == [.extensions, .network, .websiteData])
        #expect(SettingsPane.groupStarts(manyProfiles: true) == [.search, .passwords, .shortcuts])
    }

    @Test func eachGroupHasAHeading() {
        let one = SettingsPane.headings(manyProfiles: false)
        #expect(one.map { $0.pane } == [.general, .search, .passwords, .extensions])
        #expect(SettingsPane.headings(manyProfiles: true).map { $0.pane } == [.general, .search, .passwords, .shortcuts])
        // Each group's heading, in the column's order.
        #expect(one.map { $0.title } == SettingsPane.Group.allCases.map { $0.title })
        // Extensions starts the last group alone, and Shortcuts starts it with more than one profile: the same heading.
        #expect(one.last?.title == SettingsPane.headings(manyProfiles: true).last?.title)
        // A section after the first in its group has no heading over it.
        #expect(!one.map { $0.pane }.contains(.tabs))
        #expect(!one.map { $0.pane }.contains(.shortcuts))
    }

    @Test func withOneProfileTheColumnIsAsItWasBeforeProfiles() {
        let column = SettingsPane.column(manyProfiles: false)
        #expect(column.shared == [.general, .downloads, .appearance, .sidebar, .tabs, .spaces, .profiles, .search, .mini, .translation, .passwords, .privacy,
                                  .extensions, .network, .shortcuts, .automation, .developer])
        #expect(column.profile.isEmpty)
        // What websites keep is in Privacy, and an address that names Website Data opens it there.
        #expect(SettingsPane.websiteData(manyProfiles: false) == .privacy)
        #expect(SettingsPane.websiteData.shown(manyProfiles: false) == .privacy)
        #expect(SettingsPane.privacy.shown(manyProfiles: false) == .privacy)
    }

    @Test func withMoreProfilesTheSectionsAboutOneStandApart() {
        let column = SettingsPane.column(manyProfiles: true)
        #expect(column.profile == [.extensions, .network, .websiteData])
        #expect(column.shared == [.general, .downloads, .appearance, .sidebar, .tabs, .spaces, .profiles, .search, .mini, .translation, .passwords, .privacy,
                                  .shortcuts, .automation, .developer])
        #expect(SettingsPane.websiteData(manyProfiles: true) == .websiteData)
        #expect(SettingsPane.websiteData.shown(manyProfiles: true) == .websiteData)
        #expect(SettingsPage.url(for: .websiteData).absoluteString == "zigzag://settings/website-data")
    }

    @Test func everySectionIsInTheColumn() {
        // With more than one profile, the column is every section there is.
        let many = SettingsPane.column(manyProfiles: true)
        #expect(Set(many.shared + many.profile) == Set(SettingsPane.allCases))
        // With one, every section but Website Data is in the column: what it holds is in Privacy.
        let one = SettingsPane.column(manyProfiles: false)
        #expect(Set(one.shared) == Set(SettingsPane.allCases.filter { $0.place.placement != .profileOnly }))
        #expect(one.profile.isEmpty)
    }

    /// Appearance and Sidebar (#1048): every row Appearance had is in one of the two, once, under a named group, and
    /// is found by its name. The sidebar's are found by "appearance" too, where they were.
    @Test func appearanceAndSidebarHoldEveryRowAppearanceHad() {
        func rows(_ pane: SettingsPane) -> [String] {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            return all(SettingsView(pane: pane)).compactMap { ($0 as? FormRow)?.debugTitle }
        }
        let look = ["Sidebar appearance", "Borderless page", "Bookmarks bar", "Show bookmark icons only", "Search on the empty page", "Dock icon follows the space", "Reduce motion",
                    "Address bar above the page", "Hide automatically", "Top bar size", "Address bar width", "Address shows", "Star in the address",
                    "Page zoom", "Dark pages", "Pure black backgrounds", "Pictures in dark PDFs", "Show link address on hover"]
        let sidebar = ["Sidebar position", "When the sidebar is closed", "Sidebar size", "Shorter floating sidebar",
                       "Space names", "Large space names", "Tabs label", "New Tab row", "Favorites per row", "Pinned tabs as tiles", "Double-click the sidebar for a new tab",
                       "Sidebar from the screen edge", "Only on its window’s Space"]
        #expect(rows(.appearance) == look)
        #expect(rows(.sidebar) == sidebar)
        let settings = SettingsView(pane: .general)
        #expect(SettingsPane.allCases.filter { [.appearance, .sidebar].contains($0) }.allSatisfy { settings.debugHeadings(of: $0).allSatisfy { $0 != nil } })
        // Rows that show only with another setting on are found only then.
        for title in look + sidebar where !["Show bookmark icons only", "Hide automatically", "Top bar size", "Address bar width", "Pure black backgrounds", "Only on its window’s Space"].contains(title) {
            settings.debugFind(title)
            #expect(settings.debugFound.contains(title), "\(title)")
        }
        settings.debugFind("appearance")
        #expect(settings.debugFound.contains("Sidebar position") && settings.debugFound.contains("Borderless page"))
        settings.debugFind("sidebar")
        #expect(settings.debugFound.contains("Favorites per row"))
    }

    /// Settings › Appearance's Top bar size row (#495): changes every open window at once, shows what changed
    /// elsewhere, persists, and travels with Settings in sync and backups.
    @Test func topBarSizeSettingFollowsAndTravels() throws {
        let defaults = UserDefaults.standard
        let sizeKey = TopBarView.sizeKey
        let savedSize = defaults.object(forKey: sizeKey)
        let savedPlace = BrowserRootView.addressBarPlace
        defer {
            if let savedSize { defaults.set(savedSize, forKey: sizeKey) } else { defaults.removeObject(forKey: sizeKey) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
            BrowserRootView.addressBarPlace = savedPlace
        }
        BrowserRootView.addressBarPlace = .always
        let settings = SettingsView(pane: .appearance)
        let size = settings.debugTopBarSize
        #expect(size.options.map(\.title) == ["Full", "Compact"])
        size.selectedIndex = 1
        size.onSelect?(1)
        #expect(TopBarView.size == .compact && defaults.string(forKey: sizeKey) == TopBarSize.compact.rawValue)

        // Changed from another window, sync or a backup-restored file: the control follows.
        TopBarView.size = .full
        #expect(size.selectedIndex == 0)
        // The key travels with Settings in iCloud sync and backups.
        #expect(ZigzagBackup.settingKeys.contains(sizeKey) && SyncPreferences.owner(sizeKey).carried)
    }

    @Test func theAddressBarTogglesMapTheThreePlaces() throws {
        let defaults = UserDefaults.standard
        let savedPlace = defaults.object(forKey: "addressBarPlace")
        let savedAbove = defaults.object(forKey: "addressAbovePage")
        defer {
            if let savedPlace { defaults.set(savedPlace, forKey: "addressBarPlace") } else { defaults.removeObject(forKey: "addressBarPlace") }
            if let savedAbove { defaults.set(savedAbove, forKey: "addressAbovePage") } else { defaults.removeObject(forKey: "addressAbovePage") }
            NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
        }

        BrowserRootView.addressBarPlace = .off
        let settings = SettingsView(pane: .appearance)
        let bar = settings.debugAddressBarToggle
        let hide = settings.debugAddressHideToggle
        let barRow = try #require(settings.debugAddressBarRow)
        let hideRow = try #require(settings.debugAddressHideRow)
        #expect(barRow.debugTitle == "Address bar above the page")
        #expect(barRow.detailText == "Off leaves the address in the sidebar, with no bar above the page. On shows back, forward, reload and the address in a bar above the page.")
        #expect(hideRow.debugTitle == "Hide automatically")
        #expect(hideRow.detailText == "Off keeps the bar above the page. On hides it as you scroll down, and brings it back when you scroll up or point at the window’s top.")
        #expect(barRow.control is Toggle && hideRow.control is Toggle)
        #expect(!(barRow.control is DropdownButton) && !(hideRow.control is DropdownButton))
        #expect(!bar.isOn && !hide.isOn && hideRow.isHidden)

        // Off -> on is Always, with Hide automatically off. Off remembers no Autohide.
        bar.isOn = true
        bar.onChange?(true)
        #expect(BrowserRootView.addressBarPlace == .always)
        #expect(!hideRow.isHidden && !hide.isOn)
        #expect(defaults.string(forKey: "addressBarPlace") == "always")
        #expect(defaults.bool(forKey: "addressAbovePage"))

        hide.isOn = true
        hide.onChange?(true)
        #expect(BrowserRootView.addressBarPlace == .autohide)
        #expect(defaults.string(forKey: "addressBarPlace") == "autohide")
        #expect(defaults.bool(forKey: "addressAbovePage"))

        hide.isOn = false
        hide.onChange?(false)
        #expect(BrowserRootView.addressBarPlace == .always)

        bar.isOn = false
        bar.onChange?(false)
        #expect(BrowserRootView.addressBarPlace == .off)
        #expect(!defaults.bool(forKey: "addressAbovePage"))
        #expect(hideRow.isHidden)

        // Another window, sync, or a restored backup: both controls and the row follow.
        BrowserRootView.addressBarPlace = .autohide
        #expect(bar.isOn && hide.isOn && !hideRow.isHidden)
        BrowserRootView.addressBarPlace = .off
        #expect(!bar.isOn && !hide.isOn && hideRow.isHidden)

        // The old key alone still reads as Always, and both raw keys still travel.
        let suite = "SettingsPageTests.\(UUID().uuidString)"
        let scratch = try #require(UserDefaults(suiteName: suite))
        defer { scratch.removeScratchSuite(suite) }
        scratch.set(true, forKey: "addressAbovePage")
        #expect(BrowserRootView.addressBarPlace(in: scratch) == .always)
        for key in ["addressBarPlace", "addressAbovePage"] {
            #expect(ZigzagBackup.settingKeys.contains(key), "\(key)")
            #expect(SyncPreferences.owner(key).carried, "\(key)")
        }
    }

    @Test func sidebarAppearanceUpdatesAnOpenWindow() throws {
        let defaults = UserDefaults.standard, key = SidebarAppearance.key
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key); SidebarAppearance.reload() }
        SidebarAppearance.choose(.light)
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let privateManager = TabManager(spaceID: manager.currentSpaceID, isPrivate: true)
        defer { privateManager.invalidate() }
        let privateWindow = BrowserWindowController(tabManager: privateManager, frame: nil)
        defer { privateWindow.window?.close() }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        controller.window?.contentView?.addSubview(webView)
        DarkPages.attach(to: webView)
        let pageAppearance = try #require(webView.appearance?.name)
        let settings = SettingsView(pane: .appearance)
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let row = try #require(all(settings).compactMap { $0 as? FormRow }.first { $0.debugTitle == "Sidebar appearance" })
        let menu = try #require(row.control as? DropdownButton)
        #expect(menu.selectedIndex == SidebarAppearance.light.menuIndex)
        #expect(controller.window?.appearance?.name == .aqua)
        #expect(privateWindow.window?.appearance?.name == .darkAqua)
        menu.onSelect?(SidebarAppearance.dark.menuIndex)
        #expect(controller.window?.appearance?.name == .darkAqua)
        defaults.set("system", forKey: key)
        SidebarAppearance.reload()
        #expect(menu.selectedIndex == SidebarAppearance.system.menuIndex)
        #expect(controller.window?.appearance == nil)
        #expect(privateWindow.window?.appearance?.name == .darkAqua)
        #expect(webView.appearance?.name == pageAppearance)
    }

    /// Settings › Network (#996): the mode, and with Manual the server's rows, lined up with the rows' controls.
    @Test func theNetworkPaneShowsTheProxyRows() throws {
        let suite = "SettingsPageTests-\(UUID().uuidString)"
        let saved = ProxySettings.defaults
        ProxySettings.defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            ProxySignIns.set(nil, for: Profile.defaultID)
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved
        }
        #expect(SettingsPage.url(for: .network).absoluteString == "zigzag://settings/network")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .network)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        let rows = settings.debugProxyRows
        let id = rows.profile
        // System: the mode alone, and Secure DNS; its switch at the row's end like every row's control.
        let shown = rows.group.rows.filter { !$0.isHidden }
        #expect(shown.count == 2 && shown.first === rows.modeRow && shown.last === rows.dnsRow)
        let edge = rows.modeRow.bounds.width - Tokens.Page.groupPad
        #expect(rows.modeRow.control.frame.maxX == edge)
        #expect(rows.modeRow.detailText == "Pages use your Mac’s network settings.")

        rows.debugMode.selectedIndex = 2
        rows.debugMode.onChange?(2)
        settings.layoutSubtreeIfNeeded()
        #expect(ProxySettings.setting(for: id).mode == .manual)
        #expect(rows.group.rows.filter { !$0.isHidden }.count == 7)
        #expect(rows.serverRow.detailText == "Until a server is entered, pages use your Mac’s network settings.")
        // The host and port side by side at the row's end, the gap between them the stack's.
        let host = rows.debugHost.frame, port = rows.debugPort.frame
        #expect(rows.serverRow.control.frame.maxX == edge)
        #expect(port.minX - host.maxX == Tokens.Space.x2)
        #expect(host.height == Tokens.Page.controlHeight && port.height == Tokens.Page.controlHeight)
        #expect(rows.serverRow.control.frame.minY >= 0 && rows.serverRow.control.frame.maxY <= rows.serverRow.bounds.height)

        // A host or port it can't use is marked and not kept.
        rows.debugHost.stringValue = "http://proxy example"
        rows.debugPort.stringValue = "99999"
        rows.debugCommitServer()
        #expect(rows.debugHost.isInvalid && rows.debugPort.isInvalid)
        #expect(ProxySettings.setting(for: id).server == nil)
        #expect(rows.serverRow.detailText == "Enter a host name or IP address, and a port from 1 to 65535.")
        rows.debugHost.stringValue = "127.0.0.1"
        rows.debugPort.stringValue = "7890"
        rows.debugCommitServer()
        #expect(!rows.debugHost.isInvalid && !rows.debugPort.isInvalid)
        #expect(ProxySettings.setting(for: id).server == ProxyServer(kind: .http, host: "127.0.0.1", port: 7890))
        #expect(rows.serverRow.detailText.isEmpty)

        // The sign-in goes to the Keychain (here, the test vault), never into the settings.
        rows.debugUsername.stringValue = "me"
        rows.debugPassword.stringValue = "secret"
        rows.debugCommitSignIn()
        #expect(ProxySignIns.signIn(for: id) == ProxySignIns.SignIn(username: "me", password: "secret"))
        let kept = ProxySettings.defaults.data(forKey: ProfileKey.proxy.name(in: id)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        #expect(kept.contains("7890") && !kept.contains("secret") && !kept.contains("\"me\""))

        // Find a setting reaches it.
        settings.debugFind("socks")
        #expect(settings.debugFound.contains("Proxy"))
    }

    /// What's chosen in another window's Settings, or on another Mac, shows once this window is in front again (#1057).
    @Test func choicesMadeElsewhereShowOnceTheWindowIsBack() throws {
        let suite = "SettingsPageTests-\(UUID().uuidString)"
        let launch = LaunchChoice.defaults, permissions = SitePermissions.defaults, standard = UserDefaults.standard
        LaunchChoice.defaults = try #require(UserDefaults(suiteName: suite))
        SitePermissions.defaults = LaunchChoice.defaults
        let switches: [(pane: SettingsPane, row: String, key: String)] = [
            (.general, "Install updates automatically", "SUAutomaticallyUpdate"), (.general, "Beta updates", "BetaUpdates"),
            (.privacy, "Show Favorites and pinned tabs in private windows", SidebarView.privatePinsKey),
            (.passwords, "Fill forms from My Card", "FormsAutofill")
        ]
        let kept = (switches.map(\.key) + ["TranslateInto"]).map { ($0, standard.object(forKey: $0)) }
        defer {
            for (key, value) in kept { standard.set(value, forKey: key) }
            LaunchChoice.defaults.removeScratchSuite(suite)
            LaunchChoice.defaults = launch
            SitePermissions.defaults = permissions
        }
        standard.removeObject(forKey: "TranslateInto")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .general)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        func control<Control: NSView>(_ title: String, in pane: SettingsPane) throws -> Control {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            settings.show(pane)
            settings.layoutSubtreeIfNeeded()
            settings.debugReadNow()
            return try #require(all(settings).lazy.compactMap { $0 as? FormRow }.first { $0.debugTitle == title }?.control as? Control)
        }
        let toggles: [Toggle] = try switches.map { try control($0.row, in: $0.pane) }
        let onLaunch: DropdownButton = try control("On launch", in: .general)
        let into: DropdownButton = try control("Translate pages into", in: .translation)
        let asks: Toggle = try control("Ask before a site downloads files", in: .privacy)
        settings.debugShowLanguages([("de", "German"), ("fr", "French")])
        #expect(onLaunch.selectedIndex == 0 && into.selectedIndex == 0 && !asks.isOn)

        let flipped = toggles.map { !$0.isOn }
        for (index, item) in switches.enumerated() { standard.set(flipped[index], forKey: item.key) }
        LaunchChoice.choice = .fresh
        PageTranslator.chosenLanguage = "fr"
        SitePermissions.asksBeforeDownloads = true
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        #expect(toggles.map(\.isOn) == flipped)
        #expect(onLaunch.selectedIndex == 1 && into.selectedIndex == 2 && asks.isOn)
    }

    /// A space's tabs are counted in every window but a private one, so one open elsewhere never reads Empty (#1057).
    @Test func aSpacesOpenTabsAreCountedInEveryWindow() throws {
        let before = Library.shared.snapshot
        let space = Library.shared.addSpace(name: "Counted", color: .fern)
        func open(isPrivate: Bool = false) -> BrowserWindowController {
            WindowManager.shared.newWindow(spaceID: space.id, showCommandBar: false, isPrivate: isPrivate, placement: .behind)
        }
        let front = open(), other = open(), hidden = open(isPrivate: true)
        WindowManager.shared.debugTarget = front
        defer {
            WindowManager.shared.debugTarget = nil
            [hidden, other, front].forEach { $0.window?.close() }
            Library.shared.restore(before)
        }
        func count() -> Int { Set([front, other].flatMap { $0.tabManager.tabs(in: space.id).map(\.id) }).count }
        let started = count()
        let row = SpaceSettingsRow(space: space)
        for window in [front, other, other, hidden] { window.tabManager.newTab(url: URL(string: "about:blank"), spaceID: space.id) }
        #expect(count() == started + 3)
        row.refreshSummary()
        #expect(row.detail.stringValue.contains("\(count()) open tabs"))
        #expect(SpaceSettingsRow(space: space).detail.stringValue == row.detail.stringValue)
    }

    /// An address typed for a custom search engine is kept when its field is left, as with Return; one Zigzag can't use
    /// is marked and not kept. Emptied, it's cleared with Return alone. One changed in another window's Settings shows
    /// here, and an unedited field left puts nothing back over it. A refused one is said once, and again only for Return
    /// (#1057).
    @Test func aCustomSearchAddressIsKeptWhenItsFieldIsLeft() throws {
        let library = Library.shared
        let engine = library.searchEngine, template = UserDefaults.standard.object(forKey: "CustomSearchTemplate")
        defer {
            library.searchEngine = engine
            UserDefaults.standard.set(template, forKey: "CustomSearchTemplate")
        }
        SearchEngine.customTemplate = ""
        library.searchEngine = .custom
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .search)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let field = try #require(all(settings).lazy.compactMap { $0 as? FormRow }.first { $0.debugTitle == "Search address" }?.control as? FilledField)
        func enter(_ text: String) throws {
            #expect(window.makeFirstResponder(field.field))
            let editor = try #require(field.field.currentEditor() as? NSTextView)
            editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        }
        let first = "http://127.0.0.1/first?q=%s", second = "http://127.0.0.1/second?q=%s"
        try enter(first)
        #expect(window.makeFirstResponder(nil))
        #expect(SearchEngine.customTemplate == first && !field.isInvalid)
        try enter("no words here")
        #expect(window.makeFirstResponder(nil))
        #expect(SearchEngine.customTemplate == first && field.isInvalid && field.stringValue == "no words here")
        #expect(Toast.showsAnother(over: settings))
        Toast.hide(over: settings)
        #expect(window.makeFirstResponder(field.field))
        #expect(window.makeFirstResponder(nil))
        #expect(!Toast.showsAnother(over: settings) && field.isInvalid)
        #expect(window.makeFirstResponder(field.field))
        try #require(field.field.currentEditor() as? NSTextView).insertNewline(nil)
        #expect(Toast.showsAnother(over: settings))
        Toast.hide(over: settings)
        #expect(window.makeFirstResponder(nil))
        #expect(!Toast.showsAnother(over: settings) && field.isInvalid)
        try enter("")
        #expect(window.makeFirstResponder(nil))
        #expect(SearchEngine.customTemplate == first && !field.isInvalid && field.stringValue == first)
        try enter("")
        try #require(field.field.currentEditor() as? NSTextView).insertNewline(nil)
        #expect(window.makeFirstResponder(nil))
        #expect(SearchEngine.customTemplate.isEmpty && field.stringValue.isEmpty)

        SearchEngine.customTemplate = second
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        #expect(field.stringValue == second && !field.isInvalid)
        #expect(window.makeFirstResponder(field.field))
        SearchEngine.customTemplate = first
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        #expect(field.stringValue == second)
        #expect(window.makeFirstResponder(nil))
        #expect(SearchEngine.customTemplate == first && field.stringValue == first)
    }

    /// Proxy and Secure DNS changed in another window's Settings show here at once, so a change made here never puts the
    /// old ones back. What's being typed stays, and so does an address that was refused (#1057).
    @Test func aProxyChangedInAnotherWindowShowsHereAtOnce() throws {
        let suite = "SettingsPageTests-\(UUID().uuidString)"
        let saved = ProxySettings.defaults
        ProxySettings.defaults = try #require(UserDefaults(suiteName: suite))
        let library = Library.shared
        let work = library.addProfile(name: "Network test work")
        defer {
            if library.removeProfile(work.id) { library.finishedRemovingProfile(work.id) }
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .network)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.choose(profile: work.id)
        let rows = settings.debugProxyRows, other = ProxySettingsRows()
        other.show(profile: work.id)
        other.debugMode.selectedIndex = 2
        other.debugHost.stringValue = "proxy.example"
        other.debugPort.stringValue = "1080"
        other.debugBypass.stringValue = "localhost"
        other.debugCommitServer()
        other.debugChooseDNS(.quad9)
        #expect(rows.debugMode.selectedIndex == 2 && rows.debugDNS.selectedIndex == 3)
        #expect([rows.debugHost, rows.debugPort, rows.debugBypass].map { $0.stringValue } == ["proxy.example", "1080", "localhost"])

        settings.layoutSubtreeIfNeeded()
        #expect(window.makeFirstResponder(rows.debugHost.field))
        let editor = try #require(rows.debugHost.field.currentEditor() as? NSTextView)
        // Nothing typed in it yet, the field being edited follows too.
        other.debugHost.stringValue = "second.example"
        other.debugCommitServer()
        #expect(rows.debugHost.stringValue == "second.example")
        editor.insertText("typed.example", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        other.debugHost.stringValue = "third.example"
        other.debugPort.stringValue = "8080"
        other.debugCommitServer()
        #expect(rows.debugHost.stringValue == "typed.example" && rows.debugPort.stringValue == "8080")
        #expect(window.makeFirstResponder(nil))
        #expect(ProxySettings.setting(for: work.id) == ProxySetting(mode: .manual, host: "typed.example", port: 8080, bypass: ["localhost"]))

        rows.debugHost.stringValue = "not a host"
        rows.debugCommitServer()
        other.debugChooseDNS(.google)
        #expect(rows.debugDNS.selectedIndex == 2 && rows.debugHost.isInvalid && rows.debugHost.stringValue == "not a host")
    }

    /// A proxy's rows over a profile of their own, in a window, with `body` told the profile.
    private func withProxyRows(_ body: (ProxySettingsRows, UUID, UUID) throws -> Void) throws {
        let suite = "zigzag-tests-proxy-rows"
        let saved = ProxySettings.defaults
        ProxySettings.defaults = try #require(UserDefaults(suiteName: suite))
        let work = UUID(), other = UUID()
        defer {
            [work, other].forEach { ProxySignIns.set(nil, for: $0) }
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved
        }
        ProxySettings.set(ProxySetting(mode: .manual, host: "proxy.example", port: 8080), for: work)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        let rows = ProxySettingsRows()
        rows.group.frame = NSRect(x: 0, y: 0, width: 720, height: 600)
        window.contentView?.addSubview(rows.group)
        rows.show(profile: work)
        rows.group.layoutSubtreeIfNeeded()
        try body(rows, work, other)
    }

    @Test func whatsBeingTypedIsKeptForItsOwnProfile() throws {
        try withProxyRows { rows, work, other in
            let window = try #require(rows.group.window)
            #expect(window.makeFirstResponder(rows.debugPort.field))
            let editor = try #require(rows.debugPort.field.currentEditor() as? NSTextView)
            editor.insertText("1080", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
            rows.show(profile: other)
            #expect(rows.debugPort.stringValue.isEmpty)
            #expect(ProxySettings.setting(for: work).port == 1080)
            #expect(ProxySettings.setting(for: other) == ProxySetting())
            rows.show(profile: work)
            #expect(rows.debugPort.stringValue == "1080")
        }
    }

    @Test func aRangeOnTheBypassListIsNamedAsNotUsed() throws {
        try withProxyRows { rows, work, other in
            let usual = rows.bypassRow.detailText
            rows.debugBypass.stringValue = "192.168.0.0/16, 10.0.0.1, *.example.com, 10.*"
            rows.debugCommitServer()
            #expect(rows.debugBypass.isInvalid)
            #expect(rows.bypassRow.detailText.contains("192.168.0.0/16") && rows.bypassRow.detailText.contains("10.*"))
            #expect(!rows.bypassRow.detailText.contains("10.0.0.1"))
            // Kept as typed, and said again the next time it shows.
            #expect(ProxySettings.setting(for: work).bypass.count == 4)
            rows.show(profile: other)
            #expect(!rows.debugBypass.isInvalid && rows.bypassRow.detailText == usual)
            rows.show(profile: work)
            #expect(rows.debugBypass.isInvalid && rows.bypassRow.detailText != usual)
            rows.debugBypass.stringValue = "10.0.0.1, *.example.com"
            rows.debugCommitServer()
            #expect(!rows.debugBypass.isInvalid && rows.bypassRow.detailText == usual)
        }
    }

    @Test func eachProxyFieldSaysWhichItIs() throws {
        try withProxyRows { rows, _, _ in
            let labels = [rows.debugHost, rows.debugPort, rows.debugUsername, rows.debugPassword, rows.debugBypass, rows.debugDNSAddress]
                .map { $0.field.accessibilityLabel() ?? "" }
            #expect(Set(labels).count == labels.count && !labels.contains(""), "\(labels)")
        }
    }

    /// The profile chosen in the column is deleted: Proxy goes to the profile then shown, and a change there is
    /// never kept for the one that's gone (#1057).
    @Test func aDeletedProfilesProxyRowsGoToTheProfileShown() throws {
        let suite = "SettingsPageTests-\(UUID().uuidString)"
        let saved = ProxySettings.defaults
        ProxySettings.defaults = try #require(UserDefaults(suiteName: suite))
        let library = Library.shared
        let work = library.addProfile(name: "Network test work")
        defer {
            if library.removeProfile(work.id) { library.finishedRemovingProfile(work.id) }
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved
        }
        ProxySettings.set(ProxySetting(mode: .direct), for: work.id)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .network)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        let rows = settings.debugProxyRows, before = rows.profile
        settings.choose(profile: work.id)
        #expect(rows.profile == work.id && rows.debugMode.selectedIndex == 1)
        // Another change to the library leaves what's being typed alone.
        rows.debugHost.stringValue = "half.typed"
        library.changed.send()
        #expect(rows.profile == work.id && rows.debugHost.stringValue == "half.typed")
        #expect(library.removeProfile(work.id))
        library.finishedRemovingProfile(work.id)
        #expect(rows.profile == before && rows.debugMode.selectedIndex == 0 && rows.debugHost.stringValue.isEmpty)
    }

    @Test func theNetworkPaneShowsSecureDNS() throws {
        let suite = "SettingsPageTests-\(UUID().uuidString)"
        let saved = ProxySettings.defaults
        let savedMac = ProfileProxy.systemProxySettings
        ProxySettings.defaults = try #require(UserDefaults(suiteName: suite))
        ProfileProxy.systemProxySettings = { [:] }
        defer {
            ProxySettings.setSecureDNS(SecureDNSSetting(), for: Profile.defaultID)
            ProxySettings.set(ProxySetting(), for: Profile.defaultID)
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved
            ProfileProxy.systemProxySettings = savedMac
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .network)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        let rows = settings.debugProxyRows
        let id = rows.profile
        let edge = rows.dnsRow.bounds.width - Tokens.Page.groupPad
        #expect(rows.dnsRow.control.frame.maxX == edge)
        #expect(rows.debugDNS.options.map(\.title) == ["Off", "Cloudflare", "Google", "Quad9", "Custom"])
        #expect(rows.dnsRow.detailText == "Pages look up addresses with your Mac’s DNS settings.")
        #expect(rows.dnsAddressRow.isHidden)

        rows.debugChooseDNS(.cloudflare)
        #expect(ProxySettings.secureDNS(for: id).mode == .cloudflare)
        #expect(rows.dnsRow.detailText == "Pages and Zigzag’s own requests look up addresses with Cloudflare, encrypted. If it can’t be reached, pages don’t load.")

        // Custom: its address row, an address it can't use marked and not kept.
        rows.debugChooseDNS(.custom)
        settings.layoutSubtreeIfNeeded()
        #expect(!rows.dnsAddressRow.isHidden)
        #expect(rows.dnsRow.detailText == "Until an address is entered, Secure DNS is off.")
        rows.debugDNSAddress.stringValue = "http://dns.example/dns-query"
        rows.debugCommitDNSAddress()
        #expect(rows.debugDNSAddress.isInvalid)
        #expect(ProxySettings.secureDNS(for: id).custom.isEmpty)
        #expect(rows.dnsAddressRow.detailText == "Enter an https address, like https://dns.example/dns-query.")
        rows.debugDNSAddress.stringValue = "https://dns.example/dns-query"
        rows.debugCommitDNSAddress()
        #expect(!rows.debugDNSAddress.isInvalid && rows.dnsAddressRow.detailText.isEmpty)
        #expect(ProxySettings.secureDNS(for: id) == SecureDNSSetting(mode: .custom, custom: "https://dns.example/dns-query"))
        #expect(rows.dnsRow.detailText.contains("dns.example"))
        let field = rows.debugDNSAddress.frame
        #expect(rows.dnsAddressRow.control.frame.maxX == edge && field.height == Tokens.Page.controlHeight)

        // Manual: the server looks names up, and it says so.
        rows.debugMode.selectedIndex = 2
        rows.debugMode.onChange?(2)
        rows.debugHost.stringValue = "127.0.0.1"
        rows.debugPort.stringValue = "7890"
        rows.debugCommitServer()
        #expect(rows.dnsRow.detailText == "The proxy server looks up addresses, so Secure DNS doesn’t apply.")
        // Find a setting reaches it.
        settings.debugFind("doh")
        #expect(settings.debugFound.contains("Secure DNS"))
    }

    @Test func onlyItsOwnAddressIsSettings() {
        #expect(SettingsPage.isSettings(URL(string: "zigzag://settings/spaces")))
        #expect(!SettingsPage.isSettings(URL(string: "zigzag://history")))
        #expect(!SettingsPage.isSettings(URL(string: "https://settings.example.com")))
        #expect(!HistoryPage.isHistory(URL(string: "zigzag://settings")))
        #expect(HistoryPage.isInternal(URL(string: "zigzag://settings")))
    }
}

/// A group whose rows are read a moment after they're asked for is filled again only when what it lists changes.
struct GroupListingTests {
    @Test func theSameRowsAreNeverReadTwice() {
        var listing = GroupListing<[String]>()
        let answer1 = listing.needs(["a", "b"])
        #expect(answer1)
        // Asked again while they're being read: nothing more to do.
        let answer2 = listing.needs(["a", "b"])
        #expect(!answer2)
        let answer3 = listing.arrived(["a", "b"])
        #expect(answer3)
        #expect(listing.shown == ["a", "b"])
        // Asked again once they show: they stay as they are.
        let answer4 = listing.needs(["a", "b"])
        #expect(!answer4)
        // Something else: read.
        let answer5 = listing.needs(["a"])
        #expect(answer5)
    }

    @Test func rowsReadForSomethingNoLongerWantedAreDropped() {
        var listing = GroupListing<[String]>()
        let answer6 = listing.needs(["a"])
        #expect(answer6)
        let answer7 = listing.needs(["b"])
        #expect(answer7)
        // The first answer comes in after the second was asked for.
        let answer8 = listing.arrived(["a"])
        #expect(!answer8)
        #expect(listing.shown == nil)
        let answer9 = listing.arrived(["b"])
        #expect(answer9)
        #expect(listing.shown == ["b"])
    }

    @Test func aGroupShownAtOnceOrEmptiedStartsOver() {
        var listing = GroupListing<[String]>()
        let answer10 = listing.needs(["a"])
        #expect(answer10)
        // Nothing to list after all: shown empty at once, and the answer still coming is dropped.
        listing.show([])
        let answer11 = listing.arrived(["a"])
        #expect(!answer11)
        #expect(listing.shown == [])
        let answer12 = listing.needs([])
        #expect(!answer12)
        // Its rows taken out (another profile is shown): the same list has to be read again.
        let answer13 = listing.needs(["a"])
        #expect(answer13)
        let answer14 = listing.arrived(["a"])
        #expect(answer14)
        listing.forget()
        let answer15 = listing.needs(["a"])
        #expect(answer15)
    }

}

/// Settings' picture, taken for a tab's preview when you leave it.
@MainActor
struct SettingsSnapshotTests {
    /// The picture is taken with the shadows off, since drawing them on the CPU froze Zigzag on Developer, and every
    /// shadow is back as it was afterward.
    @Test func snapshotLeavesShadowsAsTheyWere() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView?.wantsLayer = true
        let settings = SettingsView(pane: .general)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()

        let shadowed = SettingsView.shadowedLayers(in: settings)
        let before = shadowed.map(\.shadowOpacity)
        try #require(!shadowed.isEmpty, "General has switches, whose knobs have shadows")
        let image = try #require(settings.snapshot())
        #expect(image.size == settings.bounds.size)
        #expect(shadowed.map(\.shadowOpacity) == before)
    }
}

/// Find a setting, in Settings' header.
@MainActor
struct SettingsSearchTests {
    /// Find a setting knows the words people look for, and leads to the nearest row where there's no such setting.
    @Test func findsCommonWords() {
        let settings = SettingsView(pane: .general)
        let expected = ["startup": "On launch", "launch": "On launch", "quit": "Ask before quitting", "homepage": "New tabs open",
                        "home page": "New tabs open", "new tab": "New tabs open", "dark mode": "Dark pages",
                        "appearance": "Dark pages", "default app": "Default browser"]
        for (words, row) in expected {
            settings.debugFind(words)
            #expect(settings.debugFound.contains(row), "“\(words)” should find \(row)")
        }
    }

    @Test func findsHideAutomatically() {
        let defaults = UserDefaults.standard
        let savedRaw = defaults.object(forKey: "addressBarPlace")
        let savedAbove = defaults.object(forKey: "addressAbovePage")
        defer {
            if let savedRaw { defaults.set(savedRaw, forKey: "addressBarPlace") } else { defaults.removeObject(forKey: "addressBarPlace") }
            if let savedAbove { defaults.set(savedAbove, forKey: "addressAbovePage") } else { defaults.removeObject(forKey: "addressAbovePage") }
            NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
        }
        let settings = SettingsView(pane: .general)

        BrowserRootView.addressBarPlace = .off
        settings.debugFind("hide automatically")
        #expect(settings.debugFound.contains("Address bar above the page"))
        settings.debugFind("show hide")
        #expect(settings.debugFound.contains("Address bar above the page"))

        BrowserRootView.addressBarPlace = .autohide
        settings.debugFind("hide automatically")
        #expect(settings.debugFound.contains("Hide automatically"))
        settings.debugFind("autohide")
        #expect(settings.debugFound.contains("Hide automatically"))

        PseudoLocale.install()
        PseudoLocale.$speaking.withValue("de") {
            BrowserRootView.addressBarPlace = .off
            let german = SettingsView(pane: .general)
            german.debugFind("Automatisch ausblenden")
            #expect(german.debugFound.contains(String(localized: "Address bar above the page", comment: "A setting in Settings › Appearance.")))
        }
        PseudoLocale.$speaking.withValue("zh-Hans") {
            let chinese = SettingsView(pane: .general)
            chinese.debugFind("侧边栏")
            #expect(chinese.debugFound.contains(String(localized: "Sidebar position", comment: "A setting in Settings › Appearance.")))
            let address = String(localized: "Address bar above the page", comment: "A setting in Settings › Appearance.")
            let hide = String(localized: "Hide automatically", comment: "A setting in Settings › Appearance, under “Address bar above the page”: off keeps the bar above the page; on hides it as you scroll down, and brings it back when you scroll up or point at the window’s top.")
            BrowserRootView.addressBarPlace = .off
            chinese.debugFind("自动隐藏")
            #expect(chinese.debugFound.contains(address))
            BrowserRootView.addressBarPlace = .autohide
            chinese.debugFind("自动隐藏")
            #expect(chinese.debugFound.contains(hide))
            chinese.debugFind("autohide")
            #expect(chinese.debugFound.contains(hide))
        }
    }

    @Test func numberShortcutsCanSkipUnopenedPages() {
        let key = TabNumbers.openOnlyKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)

        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 820, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let settings = SettingsView(pane: .tabs)
        window.contentView = settings
        let toggle = settings.debugNumberOpenTabsToggle
        let title = "⌘1–⌘9 count only open tabs"
        #expect(toggle.accessibilityLabel() == title)
        #expect(!toggle.isOn)
        #expect(toggle.accessibilityPerformPress())
        #expect(TabNumbers.openOnly)
        #expect(ZigzagBackup.settingKeys.contains(key))
        #expect(SyncPreferences.owner(key).carried)

        let reopened = SettingsView(pane: .tabs)
        window.contentView = reopened
        #expect(reopened.debugNumberOpenTabsToggle.isOn)
        for words in ["cmd+1", "number shortcuts", "open tabs", "pinned pages"] {
            reopened.debugFind(words)
            #expect(reopened.debugFound.contains(title), "“\(words)” should find \(title)")
        }
    }

    /// A row a search hid stays hidden when it's told again that it's available, as iCloud's rows are (#1057).
    @Test func aRowASearchHidStaysHiddenWhenReadAgain() {
        let group = FormGroup()
        let sync = FormRow(title: "Sync with iCloud", control: NSView()), tabs = FormRow(title: "Open tabs", control: NSView())
        [sync, tabs].forEach(group.add)
        #expect(group.filter(["icloud"]) == 1)
        tabs.isAvailable = true
        #expect(!sync.isHidden && tabs.isHidden)
        // Off for now, then back, it shows again.
        tabs.isAvailable = false
        group.filter([])
        #expect(tabs.isHidden)
        tabs.isAvailable = true
        #expect(!tabs.isHidden)
    }

    /// Automation is found by the words people use for it, and its rows still are once they moved out of General.
    @Test func findsAutomation() {
        let settings = SettingsView(pane: .general)
        for words in ["mcp", "ai", "agent", "automation", "api"] {
            settings.debugFind(words)
            #expect(settings.debugFound.contains("Let AI apps use Zigzag"), "“\(words)” should find Let AI apps use Zigzag")
        }
        settings.debugFind("apple events")
        #expect(settings.debugFound.contains("Allow JavaScript from Apple Events"))
        settings.debugFind("applescript")
        #expect(settings.debugFound.contains("Allow JavaScript from Apple Events"))
        settings.debugFind("mcp guide")
        #expect(settings.debugFound.contains("How it works"))
    }

    /// The Mac's languages arriving during a search bring back no row it doesn't match (#1057).
    @Test func languagesArrivingDuringASearchKeepToIt() {
        let settings = SettingsView(pane: .general)
        settings.debugFind("pages into")
        settings.debugShowLanguages([("de", "German"), ("fr", "French")])
        #expect(settings.debugFound.contains("Translate pages into"))
        #expect(!settings.debugFound.contains("Offer to translate"))
    }

    /// Globe key shortcuts (Enter Full Screen) show the Globe first.
    @Test func globeKeyShowsInAShortcut() {
        let fullScreen = Shortcuts.Combo(key: "f", modifiers: NSEvent.ModifierFlags.function.rawValue)
        #expect(Shortcuts.caps(fullScreen) == [Shortcuts.globe, "F"])
        let both = Shortcuts.Combo(key: "f", modifiers: NSEvent.ModifierFlags([.function, .control, .command]).rawValue)
        #expect(Shortcuts.caps(both) == [Shortcuts.globe, "⌃", "⌘", "F"])
    }

    /// ⌃⌥⇧⌘ together summarize as the Hyper key.
    @Test func hyperKeyShowsInAShortcut() {
        let hyper = Shortcuts.Combo(key: "t", modifiers: Shortcuts.hyperFlags.rawValue)
        #expect(Shortcuts.caps(hyper) == [Shortcuts.hyper, "T"])
        let withGlobe = Shortcuts.Combo(key: "t", modifiers: Shortcuts.hyperFlags.union(.function).rawValue)
        #expect(Shortcuts.caps(withGlobe) == [Shortcuts.globe, Shortcuts.hyper, "T"])
        let row = ShortcutRow(title: "New Tab", keys: Shortcuts.caps(hyper))
        for query in ["hyper", "hypr", "command", "cmd", "shift", "option", "control", "✦T"] {
            #expect(row.searchText.localizedCaseInsensitiveContains(query), "“\(query)” should match \(row.searchText)")
        }
    }

    /// Bookmark Page… ships with no keys, but Settings › Shortcuts lists it so it can be given some.
    @Test func bookmarkPageCanHaveAShortcut() throws {
        let menu = MainMenu.build()
        func items(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { $0.submenu.map(items) ?? [$0] } }
        let bookmark = try #require(items(menu).first { $0.action == #selector(BrowserWindowController.bookmarkPage(_:)) })
        #expect(bookmark.keyEquivalent.isEmpty)
        #expect(Shortcuts.isListed(bookmark))
        let export = try #require(items(menu).first { $0.action == #selector(BrowserWindowController.exportBookmarks(_:)) })
        #expect(!Shortcuts.isListed(export))
    }

    /// Close Tabs Below has no line in the menu bar and no keys, but Settings › Shortcuts lists it and it can take
    /// keys of yours, which work and aren't fixed ones; the other hidden aliases stay unlisted.
    @Test func closeTabsBelowCanHaveAShortcut() throws {
        let menu = MainMenu.build()
        func items(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { $0.submenu.map(items) ?? [$0] } }
        let below = try #require(items(menu).first { $0.action == #selector(BrowserWindowController.closeTabsBelow(_:)) })
        #expect(below.isHidden && below.keyEquivalent.isEmpty)
        #expect(Shortcuts.id(below) != nil)
        #expect(Shortcuts.isListed(below))
        below.keyEquivalent = "j"
        below.keyEquivalentModifierMask = [.command, .option]
        #expect(below.allowsKeyEquivalentWhenHidden)
        #expect(Shortcuts.reserved(Shortcuts.Combo(key: "j", modifiers: below.keyEquivalentModifierMask.rawValue), in: menu) == nil)
        let next = try #require(items(menu).first { $0.action == #selector(BrowserWindowController.selectNextTab(_:)) && $0.isHidden })
        #expect(Shortcuts.id(next) == nil)
        #expect(!Shortcuts.isListed(next))
    }
}

/// Settings reads a section's slow rows when it's first shown or searched, never all of them on opening (#357).
@MainActor
struct SettingsReadingTests {
    @Test func openingGeneralReadsNoOtherSection() {
        let settings = SettingsView(pane: .general)
        #expect(settings.debugReads.isEmpty)
        settings.debugReadNow()
        #expect(settings.debugReads["webApps"] == 1)
        #expect(settings.debugReads["siteData"] == nil)
        #expect(settings.debugReads["extensions"] == nil)
        #expect(settings.debugReads["orphans"] == nil)
        #expect(settings.debugReads["privacy"] == nil)
    }

    /// Typing in the search bar keeps the shortcut rows, made again only after shortcut changes.
    @Test func shortcutsAreReadOnlyWhenChanged() throws {
        let settings = SettingsView(pane: .general)
        settings.debugFind("d")
        settings.debugFind("do")
        #expect(settings.debugReads["shortcuts"] == 1)

        let item = try #require(Shortcuts.allItems.first { !$0.keyEquivalent.isEmpty })
        let mask = item.keyEquivalentModifierMask
        defer { item.keyEquivalentModifierMask = mask }
        item.keyEquivalentModifierMask = mask.symmetricDifference(.option)
        settings.debugFind("dow")
        #expect(settings.debugReads["shortcuts"] == 2)
    }

    @Test func websiteDataIsReadWhenShown() {
        let settings = SettingsView(pane: .general)
        settings.show(SettingsPane.websiteData(manyProfiles: Library.shared.hasManyProfiles))
        // Read once the page has drawn, not while it's asked for.
        #expect(settings.debugReads["siteData"] == nil)
        settings.debugReadNow()
        #expect(settings.debugReads["siteData"] == 1)
        #expect(settings.debugReads["privacy"] == 1)
        #expect(settings.debugReads["extensions"] == nil)
        #expect(settings.debugReads["orphans"] == nil)
    }

    @Test func extensionsAreReadWhenShown() {
        let settings = SettingsView(pane: .extensions)
        settings.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        func words(_ view: NSView) -> [String] {
            ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.filter { !$0.isHidden }.flatMap(words)
        }
        settings.layoutSubtreeIfNeeded()
        #expect(settings.debugReads["extensions"] == nil)
        // Before the list is read, no Installed heading over an empty list.
        let installed = String(localized: "Installed", comment: "A heading in Settings › Extensions: the extensions you have.")
        #expect(!words(settings).contains { $0.hasPrefix(installed) }, "\(words(settings))")
        settings.debugReadNow()
        settings.layoutSubtreeIfNeeded()
        #expect(settings.debugReads["extensions"] == 1)
        #expect(settings.debugReads["siteData"] == nil)
        #expect(settings.debugReads["orphans"] == nil)
        // Read: the heading, and with nothing installed, the row that says where to get one.
        #expect(words(settings).contains { $0.hasPrefix(installed) }, "\(words(settings))")
        if settings.debugExtensionBoxes.isEmpty {
            #expect(words(settings).contains(String(localized: "Find one in the Chrome Web Store or Firefox Add-ons and choose Add to Zigzag.", comment: "Explanation under “No extensions yet” in Settings › Extensions. Firefox Add-ons is addons.mozilla.org.")), "\(words(settings))")
        }
    }

    @Test func searchFindsRowsInSectionsNotShownYet() throws {
        let settings = SettingsView(pane: .general)
        let name = try #require(Library.shared.profiles.first?.displayName)
        #expect(!settings.debugFound.contains(name))
        settings.debugFind(name)
        #expect(settings.debugFound.contains(name))
        #expect(settings.debugReads["orphans"] == 1)
    }
}

/// Settings › Privacy › Site Permissions lists what Site Controls keeps, and a change in either shows in the other
/// (#420).
@MainActor
@Suite(.serialized)
struct SettingsSitePermissionsTests {
    private func withStore(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "SettingsSitePermissionsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        try body(defaults)
    }

    private func withIsolatedStore(_ body: () async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let name = "SettingsSitePermissionsTests-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            let before = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = before
                defaults.removeScratchSuite(name)
            }
            try await body()
        }
    }

    private func privacy() -> SettingsView {
        let settings = SettingsView(pane: .privacy)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        settings.debugReadNow()
        return settings
    }

    @Test func eachSectionIsLaidOutOnceWithItsRowsUnderIt() throws {
        try withStore { _ in
            SitePermissions.setChoice(.allow, for: .camera, origin: "https://example.com", profile: Profile.defaultID)
            let settings = privacy()
            let headings = settings.debugHeadings
            // It names the profile when another test's is still there.
            #expect(headings.filter { $0.hasPrefix("Site Permissions") }.count == 1)
            #expect(headings.contains("Apps on This Mac"))
            // The rows start right under their heading, not a section's height further down.
            let gap = try #require(settings.debugSitesGap)
            #expect(gap >= 0 && gap < Tokens.Metric.sectionLabelHeight)
        }
    }

    /// With more than one profile, the heading names the profile whose permissions it lists (#802), and a long name
    /// wraps beside Reset All rather than running under it.
    @Test func withProfilesTheHeadingNamesTheProfile() throws {
        let library = Library.shared
        let info = library.addProfile(name: "Work Profile With A Rather Long Name For Its Heading")
        defer {
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        try withStore { _ in
            SitePermissions.setChoice(.allow, for: .camera, origin: "https://example.com", profile: info.id)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
            let settings = SettingsView(pane: .privacy)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            window.contentView?.addSubview(settings)
            settings.choose(profile: info.id)
            settings.debugReadNow()
            settings.layoutSubtreeIfNeeded()
            let heading = "Site Permissions in \(info.displayName)"
            #expect(settings.debugHeadings.filter { $0 == heading }.count == 1)
            #expect(!settings.debugHeadings.contains("Site Permissions"))
            #expect(settings.debugSiteRows.contains("example.com"))
            let parts = try #require(settings.debugHeadingControls[heading])
            #expect(parts.label.maxX <= parts.controls.minX, "the heading runs under Reset All")
            let gap = try #require(settings.debugSitesGap)
            #expect(gap >= 0)
        }
    }

    @Test func listsWhatSiteControlsKeeps() {
        withStore { _ in
            SitePermissions.setChoice(.allow, for: .camera, origin: "https://example.com", profile: Profile.defaultID)
            SitePermissions.setChoice(.block, for: .notifications, origin: "https://example.org", profile: Profile.defaultID)
            let rows = privacy().debugSiteRows
            #expect(rows.contains("example.com"))
            #expect(rows.contains("Camera: Allow"))
            #expect(rows.contains("example.org"))
            #expect(rows.contains("Notifications: Block"))
        }
    }

    /// Answers kept by beta 5 and earlier, Bools in the old store, list and still apply.
    @Test func listsAnswersKeptByEarlierBuilds() {
        withStore { defaults in
            defaults.set(["https://example.com|camera": true, "https://example.com|location": false], forKey: "SitePermissions")
            let rows = privacy().debugSiteRows
            #expect(rows.contains("example.com"))
            #expect(rows.contains("Camera: Allow"))
            #expect(rows.contains("Location: Block"))
            #expect(SitePermissions.choice(.camera, origin: "https://example.com", profile: Profile.defaultID) == .allow)
            #expect(SitePermissions.location(origin: "https://example.com", profile: Profile.defaultID) == false)
        }
    }

    @Test func aChangeInEitherShowsInTheOther() {
        withStore { _ in
            let origin = "https://example.com"
            SitePermissions.setChoice(.allow, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()

            // Site Controls, while Settings shows: its row follows without Settings being opened again.
            SitePermissions.setChoice(.block, for: .camera, origin: origin, profile: Profile.defaultID)
            #expect(settings.debugSiteRows.contains("Camera: Block"))

            // Settings: Site Controls reads the same choice.
            settings.debugChooseSitePermission("Camera", "Allow")
            #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .allow)
            #expect(settings.debugSiteRows.contains("Camera: Allow"))
        }
    }

    @Test func listsOneDayGrantWithExpiry() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            #expect(settings.debugSiteRows.contains("Camera: For One Day"))
            let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SitePermission.camera.title })
            #expect(row.debugDetail.stringValue.contains("Allowed until"))
            #expect(!row.debugDetail.stringValue.contains("For One Day (Allowed until"))
        }
    }

    @Test func aOneDayGrantChangesInEitherAndClears() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            // Seed the row with an ordinary choice, then switch it to For One Day in Settings.
            SitePermissions.setChoice(.allow, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            settings.debugChooseSitePermission("Camera", "For One Day")
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)?.expiresAt
                    == start.addingTimeInterval(SitePermissions.temporaryLifetime))
            #expect(SitePermissions.rowChoice(.camera, origin: origin, profile: Profile.defaultID) == .oneDay)
            #expect(settings.debugSiteRows.contains("Camera: For One Day"))
            settings.debugChooseSitePermission("Camera", "Ask")
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .ask)
        }
    }

    @Test func aOneDayChoiceReplacesAKeptBlock() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setChoice(.block, for: .camera, origin: origin, profile: Profile.defaultID)
            let tab = Tab(url: URL(string: origin), spaceID: UUID())
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                               subject: PermissionSubject.media(.camera), origin: origin, tab: tab,
                                               isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.rowChoice(.camera, origin: origin, profile: Profile.defaultID) == .block)
            let settings = privacy()
            settings.debugChooseSitePermission("Camera", "For One Day")
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) != nil)
            #expect(SitePermissions.rowChoice(.camera, origin: origin, profile: Profile.defaultID) == .oneDay)
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: origin, profile: Profile.defaultID) == nil)
        }
    }

    @Test func aOneDayGrantIsClearedByForgetAndResetAll() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            SitePermissions.forgetEverything(origin: origin, profile: Profile.defaultID)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            SitePermissions.forgetAll(profile: Profile.defaultID)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
        }
    }

    @Test func aOneDayGrantIsPerProfile() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://work-only.example"
            SitePermissions.now = { start }
            let work = UUID()
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: work)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: work) != nil)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
            #expect(!privacy().debugSiteRows.contains { $0.contains("work-only") })
        }
    }

    @Test func aOneDayGrantRevokeActionEndsIt() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            var ended: [(SitePermission, String, UUID)] = []
            let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
            defer { token.cancel() }
            let settings = privacy()
            settings.debugRevokeSitePermission("Camera")
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
            #expect(!settings.debugSiteRows.contains("Camera: For One Day"))
            #expect(ended.map(\.1) == [origin])
            #expect(!settings.debugSiteBoxes.contains { $0.headerRow.debugTitle == "example.com" })
        }
    }

    @Test func revokingAFrameGrantKeepsTheHostsBlock() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            let host = "https://meet.example", frame = "\(host)|embed:https://call.example"
            SitePermissions.now = { start }
            SitePermissions.remember("deny", subject: "camera", origin: host, profile: Profile.defaultID)
            try #require(SitePermissions.rememberTemporary("allow", subject: "camera", origin: frame, profile: Profile.defaultID))
            let settings = privacy()
            let title = SitePermission.camera.title
            let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == title })
            let expiry = SitePermissions.expiryText(start.addingTimeInterval(SitePermissions.temporaryLifetime))
            #expect(row.debugDetail.stringValue == "call.example · \(expiry)")
            settings.debugRevokeSitePermission(title)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.action("camera", origin: host, profile: Profile.defaultID) == "deny")
            #expect(settings.debugSiteRows.contains("Camera: Block"))
            let after = try #require(settings.debugSiteFormRows.first { $0.debugTitle == title })
            #expect(!after.debugDetail.stringValue.contains(expiry))
        }
    }

    @Test func aEmbeddedTempGrantShowsInHostRowAndRevokes() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            let host = "https://meet.example", embed = "\(host)|embed:https://call.example"
            SitePermissions.now = { start }
            SitePermissions.noteAsked(.camera, origin: host, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: host, profile: Profile.defaultID,
                                                       now: start.addingTimeInterval(1200)))
            let earliest = try #require(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID))
            let settings = privacy()
            #expect(settings.debugSiteRows.contains("Camera: For One Day"))
            let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SitePermission.camera.title })
            #expect(row.debugDetail.stringValue == SitePermissions.expiryText(earliest.expiresAt))
            #expect(SitePermissions.choice(.camera, origin: host, profile: Profile.defaultID) == .allow)
            // Re-selecting For One Day keeps each key's own expiry; revoking removes them all and signals each.
            settings.debugChooseSitePermission("Camera", "For One Day")
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID)?.expiresAt == earliest.expiresAt)
            #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true).count == 2)
            var ended: [(SitePermission, String, UUID)] = []
            let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
            defer { token.cancel() }
            settings.debugRevokeSitePermission("Camera")
            #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true).isEmpty)
            #expect(Set(ended.map(\.1)) == Set([host, embed]))
            #expect(settings.debugSiteRows.contains("Camera: Ask"))
            let after = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SitePermission.camera.title })
            #expect(!after.debugDetail.stringValue.contains("Allowed until"))
        }
    }

    @Test func aOneDayGrantIsNotOfferedInPrivate() {
        #expect(SitePermission.camera.rowChoices(isPrivate: true) == [.ask, .allow, .block])
        #expect(SitePermission.screen.rowChoices(isPrivate: true) == [.ask, .allow, .block])
    }

    @Test func aOneDayGrantExpiryRemovesSiteFromOpenSettings() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            #expect(settings.debugSiteBoxes.contains { $0.headerRow.debugTitle == "example.com" })
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(!settings.debugSiteBoxes.contains { $0.headerRow.debugTitle == "example.com" })
            #expect(!settings.debugSiteRows.contains { $0.contains("Camera") || $0.contains("Allowed until") })
        }
    }

    @Test func aOneDayGrantExpiryRefreshesOpenSettingsRowWhenAnotherChoiceExists() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setChoice(.allow, for: .notifications, origin: origin, profile: Profile.defaultID)
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(settings.debugSiteBoxes.contains { $0.headerRow.debugTitle == "example.com" })
            #expect(settings.debugSiteRows.contains("Notifications: Allow"))
            #expect(!settings.debugSiteRows.contains { $0.contains("Camera") || $0.contains("Allowed until") })
        }
    }

    @Test func aOneDayGrantExpiryRefreshesChangedRowToAsk() async throws {
        try await withIsolatedStore {
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            settings.debugChooseSitePermission("Camera", "For One Day")
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(settings.debugSiteRows.contains("Camera: Ask"))
            let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SitePermission.camera.title })
            #expect(!row.debugDetail.stringValue.contains("Allowed until"))
        }
    }
}

/// A box that folds (#368): one per site, extension or site's stored data, headed by its row with a chevron.
@MainActor
struct FoldBoxTests {
    private func row(_ title: String, keywords: String = "") -> FormRow {
        let row = FormRow(title: title, control: Toggle(isOn: true))
        row.keywords = keywords
        return row
    }

    private func box(_ name: String = "example.com", open: Bool = false) -> FoldBox {
        let header = FormRow(title: name, detail: FoldStyle.settingsSummary(2), icon: SettingsIcon.symbol("globe"), control: PillButton(title: "Forget"))
        let box = FoldBox(key: "site \(name)", header: header, rows: [row("Camera", keywords: name), row("Zoom", keywords: name)], isOpen: open)
        box.frame = NSRect(x: 0, y: 0, width: 600, height: box.height(for: 600))
        box.onToggle = { box, open in box.isOpen = open }
        return box
    }

    @Test func shortListsOpenAndLongOnesStartFolded() {
        #expect(FoldStyle.opensByDefault(count: 1))
        #expect(FoldStyle.opensByDefault(count: FoldStyle.openUpTo))
        #expect(!FoldStyle.opensByDefault(count: FoldStyle.openUpTo + 1))
    }

    @Test func aBoxOpensToItsRowsAndFoldsToItsHeader() throws {
        let box = box()
        let header = box.height(for: 600)
        #expect(header == box.headerRow.height(for: 600 - FoldStyle.chevronRoom))
        #expect(box.shownRows.isEmpty)
        // A click on the header, as VoiceOver's press does.
        #expect(box.header.accessibilityPerformPress())
        #expect(box.isOpen)
        #expect(box.height(for: 600) == header + box.rows.map { $0.height(for: 600 - FoldStyle.chevronRoom) }.reduce(0, +))
        #expect(box.shownRows.map(\.debugTitle) == ["Camera", "Zoom"])
        // Its rows' text starts where the name's does, past the picture.
        #expect(box.rows.allSatisfy { $0.textInset == box.headerRow.textInset })
    }

    @Test func voiceOverReadsADisclosureTriangleOpenOrNot() {
        let box = box()
        #expect(box.header.accessibilityRole() == .disclosureTriangle)
        #expect(box.header.accessibilityLabel() == "example.com")
        #expect(box.header.isAccessibilityExpanded() == false)
        #expect(box.header.accessibilityValue() as? Int == 0)
        box.isOpen = true
        #expect(box.header.isAccessibilityExpanded())
        #expect(box.header.accessibilityValue() as? Int == 1)
        box.layoutSubtreeIfNeeded()
        // The box lists the triangle, the header's button, then its rows.
        let children = box.accessibilityChildren() ?? []
        #expect((children.first as? NSView) === box.header)
        #expect(children.contains { ($0 as? PillButton)?.title == "Forget" })
    }

    @Test func foldingKeepsItsRowsUntilTheBoxHasClosed() {
        let box = box(open: true)
        box.layoutSubtreeIfNeeded()
        #expect(box.rows.allSatisfy { !$0.isHidden })
        box.isOpen = false
        box.layoutSubtreeIfNeeded()
        // Still there while the box closes over them, then gone from Tab and VoiceOver.
        #expect(box.rows.allSatisfy { !$0.isHidden })
        box.settle()
        box.layoutSubtreeIfNeeded()
        #expect(box.rows.allSatisfy { $0.isHidden })
    }

    @Test func aSearchOpensTheBoxToTheRowsThatMatch() {
        let box = box()
        #expect(box.find(["camera"]))
        #expect(box.showsOpen && !box.isOpen)
        #expect(box.shownRows.map(\.debugTitle) == ["Camera"])
        // Its own name found: the whole box, folded as it was.
        #expect(box.find(["example"]))
        #expect(!box.showsOpen)
        #expect(!box.find(["microphone"]))
        // The search gone, it's as you left it.
        #expect(box.find([]))
        #expect(!box.showsOpen)
    }

    /// Opened by a search, its header says so, and a click folds it over the rows found (#1057).
    @Test func aBoxASearchOpensReadsAsOpenAndFolds() {
        let box = box()
        let folded = box.height(for: 600)
        #expect(box.find(["camera"]))
        #expect(box.header.isOpen && box.header.isAccessibilityExpanded())
        #expect(box.header.accessibilityValue() as? Int == 1)
        box.setOpen(false)
        box.settle()
        #expect(!box.header.isOpen && box.shownRows.isEmpty && box.height(for: 600) == folded)
        // The page laid out again under the same search keeps it folded; other rows found open it.
        #expect(box.find(["camera"]) && !box.showsOpen)
        #expect(box.find(["zoom"]) && box.header.isOpen)
        #expect(box.shownRows.map(\.debugTitle) == ["Zoom"])
        // The search gone, it's as you left it.
        #expect(box.find([]))
        #expect(!box.isOpen && !box.header.isOpen)
    }

    @Test func keysOpenFoldAndMoveBetweenBoxes() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        let group = FormGroup(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        let first = box("a.example"), second = box("b.example")
        group.add(first)
        group.add(second)
        window.contentView = group
        group.layoutSubtreeIfNeeded()
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = false }
        func key(_ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        #expect(window.makeFirstResponder(first.header))
        first.header.keyDown(with: key(124))
        #expect(first.isOpen)
        first.header.keyDown(with: key(123))
        #expect(!first.isOpen)
        // Space presses it, as every drawn control.
        first.header.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                    characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!)
        #expect(first.isOpen)
        group.layoutSubtreeIfNeeded()
        first.header.keyDown(with: key(125))
        #expect(window.firstResponder === second.header)
        second.header.keyDown(with: key(126))
        #expect(window.firstResponder === first.header)
    }

    @Test func aFoldedBoxMakesNothingUntilOpenedOrSearched() {
        var made = 0
        let header = FormRow(title: "View", detail: "2 shortcuts", control: NSView())
        let box = FoldBox(key: "shortcuts View", header: header, contents: "Reload Page Zoom In", isOpen: false) {
            made += 1
            return [self.row("Reload Page"), self.row("Zoom In")]
        }
        box.frame = NSRect(x: 0, y: 0, width: 600, height: box.height(for: 600))
        box.layoutSubtreeIfNeeded()
        #expect(made == 0 && !box.isBuilt)
        // Words none of its rows have: passed over, still unmade.
        #expect(!box.find(["camera"]))
        #expect(made == 0)
        // Words one has: made, and open to it.
        #expect(box.find(["zoom"]))
        #expect(made == 1 && box.isBuilt)
        #expect(box.shownRows.map(\.debugTitle) == ["Zoom In"])
        // Opened, another box makes its rows once.
        var other = 0
        let second = FoldBox(key: "shortcuts Edit", header: FormRow(title: "Edit", control: NSView()), contents: nil, isOpen: false) {
            other += 1
            return [self.row("Copy")]
        }
        #expect(other == 0)
        second.isOpen = true
        second.isOpen = false
        second.isOpen = true
        #expect(other == 1 && second.shownRows.map(\.debugTitle) == ["Copy"])
        // Nothing inside: a card with no chevron, which isn't a disclosure triangle.
        let card = FoldBox(key: "type pdf", header: FormRow(title: "pdf", control: NSView()), contents: nil, isOpen: false, build: nil)
        #expect(card.header.isLeaf && !card.header.isAccessibilityElement())
    }

    @Test func boxesKeepAGapWhereRowsHaveAHairline() {
        let group = FormGroup(frame: NSRect(x: 0, y: 0, width: 600, height: 0))
        let plain = row("Ask before a site downloads files")
        let first = box("a.example"), second = box("b.example")
        [plain, first, second].forEach(group.add)
        let rows = plain.height(for: 600) + first.height(for: 600) + second.height(for: 600)
        #expect(group.fittingHeight(for: 600) == rows + FoldStyle.gap * 2)
        group.frame.size.height = group.fittingHeight(for: 600)
        group.layoutSubtreeIfNeeded()
        #expect(second.frame.minY == first.frame.maxY + FoldStyle.gap)
        // No hairline beside a box: its edge does that.
        let lines = group.subviews.compactMap { $0 as? ColorView }.filter { !$0.isHidden && $0.frame.height == Tokens.Metric.hairline }
        #expect(lines.isEmpty)
    }

    @Test func aListsOwnSearchNarrowsOnlyItsBoxes() {
        let group = FormGroup(frame: NSRect(x: 0, y: 0, width: 600, height: 0))
        let plain = row("Ask before a site downloads files")
        let alpha = box("alpha.example"), beta = box("beta.example")
        [plain, alpha, beta].forEach(group.add)
        group.boxFilter = ["alpha"]
        #expect(group.filter([]) == 2)
        #expect(!plain.isHidden && !alpha.isHidden && beta.isHidden)
        // A choice inside a box finds it too, opened to that row.
        group.boxFilter = ["beta", "zoom"]
        group.filter([])
        #expect(alpha.isHidden && !beta.isHidden)
        #expect(beta.shownRows.map(\.debugTitle) == ["Zoom"])
        group.boxFilter = []
        #expect(group.filter([]) == 3)
    }
}

/// Settings' long lists as boxes that fold (#368): Site Permissions' sites and Installed's extensions.
@MainActor
@Suite(.serialized)
struct SettingsFoldingTests {
    private func withSites(_ count: Int, _ body: ([String]) throws -> Void) rethrows {
        let name = "SettingsFoldingTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        let sites = (0..<count).map { "fold-\($0).example" }
        for site in sites { SitePermissions.setChoice(.allow, for: .camera, origin: "https://\(site)", profile: Profile.defaultID) }
        SitePermissions.setChoice(.block, for: .notifications, origin: "https://\(sites[0])", profile: Profile.defaultID)
        try body(sites)
    }

    private func privacy() -> SettingsView {
        let settings = SettingsView(pane: .privacy)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        settings.debugReadNow()
        return settings
    }

    private func box(_ site: String, in settings: SettingsView) throws -> FoldBox {
        try #require(settings.debugSiteBoxes.first { $0.headerRow.debugTitle == site })
    }

    @Test func eachSiteIsABoxHeadedByItsNameAndHowManyChoices() throws {
        try withSites(5) { sites in
            let settings = privacy()
            let first = try box(sites[0], in: settings)
            #expect(first.headerRow.debugDetail.stringValue == FoldStyle.settingsSummary(2))
            let second = try box(sites[1], in: settings)
            #expect(second.headerRow.debugDetail.stringValue == FoldStyle.settingsSummary(1))
            #expect(first.rows.map(\.debugTitle) == ["Camera", "Notifications"])
            // Forget stays on the header.
            #expect((first.headerRow.control as? PillButton)?.title == "Forget")
            // A long list starts folded.
            #expect(settings.debugSiteBoxes.count >= 5)
            #expect(settings.debugSiteBoxes.allSatisfy { !$0.isOpen })
        }
    }

    @Test func aFoldIsKeptWhileSettingsStaysOpen() throws {
        try withSites(5) { sites in
            let settings = privacy()
            let first = try box(sites[0], in: settings)
            #expect(first.header.accessibilityPerformPress())
            #expect(first.isOpen)
            // A choice changed rebuilds the list: the box stays open.
            settings.debugChooseSitePermission("Notifications", "Allow")
            let rebuilt = try box(sites[0], in: settings), second = try box(sites[1], in: settings)
            #expect(rebuilt !== first && rebuilt.isOpen)
            #expect(!second.isOpen)
            // Settings opened again starts as long lists do.
            let again = try box(sites[0], in: privacy())
            #expect(!again.isOpen)
        }
    }

    @Test func findASettingOpensTheBoxAMatchIsIn() throws {
        try withSites(5) { sites in
            let settings = privacy()
            settings.debugFind("notifications \(sites[0])")
            let first = try box(sites[0], in: settings)
            #expect(!first.isHidden && first.showsOpen)
            #expect(first.shownRows.map(\.debugTitle) == ["Notifications"])
            #expect(settings.debugFound.contains("Notifications"))
            settings.debugFind("")
            #expect(!first.showsOpen)
        }
    }

    /// A click on a box a search opened folds it, and the fold it had is back once the search is cleared (#1057).
    @Test func aClickDuringASearchLeavesTheFoldAsItWas() throws {
        try withSites(5) { sites in
            let settings = privacy()
            let first = try box(sites[0], in: settings), second = try box(sites[1], in: settings)
            #expect(second.header.accessibilityPerformPress())
            settings.debugFind("camera example")
            #expect(first.header.isOpen && second.header.isOpen)
            for box in [first, second] {
                #expect(box.header.accessibilityPerformPress())
                #expect(!box.showsOpen && !box.header.isOpen)
            }
            #expect(first.header.accessibilityPerformPress())
            #expect(first.showsOpen && first.shownRows.map(\.debugTitle) == ["Camera"])
            settings.debugFind("")
            #expect(!first.showsOpen && !first.header.isOpen)
            #expect(second.showsOpen && second.header.isOpen)
        }
    }

    @Test func manySitesGetASearchOfTheirOwn() throws {
        try withSites(FoldStyle.searchFrom) { sites in
            let settings = privacy()
            #expect(settings.debugSitesSearchShows)
            settings.debugSearchSites("fold-3")
            let shown = settings.debugSiteBoxes.filter { !$0.isHidden }.map(\.headerRow.debugTitle)
            #expect(shown == ["fold-3.example"])
            settings.debugSearchSites("")
            #expect(settings.debugSiteBoxes.filter { !$0.isHidden }.count >= sites.count)
        }
    }

    /// The boxes Find a setting leaves showing.
    private func shown(_ settings: SettingsView) -> [String] {
        settings.debugSiteBoxes.filter { !$0.isHidden }.map(\.headerRow.debugTitle)
    }

    /// A list shows its first 30 sites; Find a setting looks through every one of them, by name and by choice.
    @Test func findASettingFindsSitesPastTheFirstThirty() throws {
        try withSites(40) { sites in
            let settings = privacy()
            #expect(shown(settings).count == 30)
            // By name fold-9.example sorts last.
            settings.debugFind(sites[9])
            #expect(shown(settings) == [sites[9]])
            settings.debugFind("camera fold-")
            #expect(Set(shown(settings)).isSuperset(of: sites))
            settings.debugFind("")
            #expect(shown(settings).count == 30)
        }
    }

    /// The list's own search stops counting once its field is gone, as when a site was forgotten and few are left.
    @Test func aListTooShortForItsSearchShowsWhole() throws {
        try withSites(FoldStyle.searchFrom) { sites in
            let settings = privacy()
            settings.debugSearchSites(sites[2])
            #expect(shown(settings) == [sites[2]])
            for site in sites[3...6] { SitePermissions.forgetEverything(origin: "https://\(site)", profile: Profile.defaultID) }
            #expect(!settings.debugSitesSearchShows)
            #expect(Set(shown(settings)).isSuperset(of: [sites[0], sites[1], sites[2], sites[7]]))
        }
    }

    /// Found from another section, a change shows at once, as it does in Privacy.
    @Test func aChangeShowsAmongWhatFindASettingFound() throws {
        try withSites(5) { sites in
            let settings = SettingsView(pane: .general)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.debugFind("camera")
            settings.debugReadNow()
            #expect(shown(settings).contains(sites[1]))
            SitePermissions.setChoice(.ask, for: .camera, origin: "https://\(sites[1])", profile: Profile.defaultID)
            #expect(!settings.debugSiteBoxes.map(\.headerRow.debugTitle).contains(sites[1]))
        }
    }

    /// A site that may reach apps on this Mac is listed with a switch, and turned off keeps its row to turn on again.
    @Test func aSiteThatReachesAppsOnThisMacIsListed() throws {
        try withSites(2) { sites in
            let origin = "https://apps.example"
            SitePermissions.setLocalReceivers(true, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            @MainActor func toggle() throws -> Toggle {
                let site = try box("apps.example", in: settings)
                #expect(site.rows.map { $0.debugTitle } == [SitePanel.localAppsTitle])
                return try #require(site.rows.first?.control.selfAndDescendants(of: Toggle.self).first)
            }
            #expect(try toggle().isOn)
            try toggle().onChange?(false)
            #expect(!SitePermissions.localReceivers(origin: origin, profile: Profile.defaultID))
            #expect(try !toggle().isOn)
            let clear = try #require(box("apps.example", in: settings).rows.first?.control.selfAndDescendants(of: IconButton.self).first)
            clear.onClick?(NSEvent())
            #expect(!settings.debugSiteBoxes.map(\.headerRow.debugTitle).contains("apps.example"))
        }
    }

    @available(macOS 15.4, *)
    private func fixture(_ name: String) async throws -> WKWebExtension {
        let folder = try FileManager.default.scratchFolder("fold")
        let manifest = #"{"manifest_version": 3, "name": "\#(name)", "version": "1.2", "host_permissions": ["<all_urls>"]}"#
        try manifest.write(to: folder.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        return try await WKWebExtension(resourceBaseURL: folder)
    }

    @Test func eachExtensionIsABoxWithItsSettingsInside() async throws {
        guard #available(macOS 15.4, *) else { return }
        let ext = try await fixture("Fold Test")
        let settings = SettingsView(pane: .extensions)
        let box = settings.debugExtensionFold(id: "fold-test", ext: ext, in: 5)
        #expect(box.headerRow.debugTitle == "Fold Test")
        #expect(box.headerRow.debugDetail.stringValue.contains("1.2"))
        #expect(box.rows.map(\.debugTitle).contains("Site access"))
        #expect(box.rows.last?.debugTitle == "Allow in private windows")
        #expect(!box.isOpen)
        // A short list opens.
        #expect(settings.debugExtensionFold(id: "fold-test", ext: ext, in: 2).isOpen)
        // Find a setting opens it to what matches.
        #expect(box.find(["private"]))
        #expect(box.shownRows.map(\.debugTitle) == ["Allow in private windows"])
        // Its own search narrows to the extensions named.
        let group = FormGroup()
        let other = settings.debugExtensionFold(id: "other", ext: try await fixture("Another"), in: 5)
        [box, other].forEach(group.add)
        group.boxFilter = ["another"]
        group.filter([])
        #expect(box.isHidden && !other.isHidden)
    }

    /// The sites shown by the list's own search, each with the titles of the rows open in it.
    private func found(_ settings: SettingsView, _ text: String) -> [String: [String]] {
        settings.debugSearchSites(text)
        return Dictionary(uniqueKeysWithValues: settings.debugSiteBoxes.filter { !$0.isHidden }.map { ($0.headerRow.debugTitle, $0.shownRows.map(\.debugTitle)) })
    }

    @Test func aPermissionsNameFindsItsSites() throws {
        try withSites(FoldStyle.searchFrom) { sites in
            let settings = privacy()
            // Every site with a camera choice, each under its own name, opened to that row alone.
            let camera = found(settings, "camera")
            #expect(camera.count == sites.count && camera.values.allSatisfy { $0 == ["Camera"] })
            // A choice finds the permissions that have it.
            #expect(found(settings, "notifications") == [sites[0]: ["Notifications"]])
            #expect(found(settings, "block") == [sites[0]: ["Notifications"]])
            #expect(found(settings, "blocked") == [sites[0]: ["Notifications"]])
            #expect(found(settings, "camera allow").count == sites.count)
            #expect(found(settings, "camera block").isEmpty)
            // A site's name still finds its whole box, folded as it was.
            #expect(found(settings, sites[3]) == [sites[3]: []])
        }
    }

    @Test func aOneDayChoiceFindsItsSite() async throws {
        try await withIsolatedSitePermissions {
            let name = "SettingsFoldingTests-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            let before = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = before
                defaults.removeScratchSuite(name)
            }
            let origin = "https://one-day.example"
            SitePermissions.setRowChoice(.oneDay, for: .camera, origin: origin, profile: Profile.defaultID)
            let settings = privacy()
            #expect(found(settings, "one day") == ["one-day.example": ["Camera"]])
            #expect(found(settings, "camera one day") == ["one-day.example": ["Camera"]])
        }
    }

    @Test func aPermissionsNameFindsItsSitesInItsLanguage() throws {
        PseudoLocale.install()
        try PseudoLocale.$speaking.withValue("de") {
            try withSites(FoldStyle.searchFrom) { sites in
                let settings = privacy()
                let camera = SitePermission.camera.title, notifications = SitePermission.notifications.title
                #expect(camera == "Kamera")
                let byName = found(settings, camera)
                #expect(byName.count == sites.count && byName.values.allSatisfy { $0 == [camera] })
                #expect(found(settings, PermissionChoice.block.title) == [sites[0]: [notifications]])
                // The English name isn't what the rows say.
                #expect(found(settings, "camera").isEmpty)
            }
        }
    }

    @Test func findASettingReachesAFoldedRowAndOpensItsBox() throws {
        let name = "SettingsFoldingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let before = DeveloperTools.defaults
        DeveloperTools.defaults = defaults
        defer {
            DeveloperTools.defaults = before
            defaults.removeScratchSuite(name)
        }
        let sites = (0..<5).map { "fold-dev-\($0).example" }
        DevelopmentSites.sites = sites
        let settings = SettingsView(pane: .general)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        settings.show(.developer)
        // More than three: one box headed by how many, folded, its rows not made.
        let box = try #require(settings.debugDeveloperSitesBox)
        #expect(box.headerRow.debugTitle == "5 sites")
        #expect(!box.isOpen && !box.isBuilt)
        settings.debugFind("fold-dev-3")
        #expect(box.isBuilt && box.showsOpen && !box.isOpen)
        #expect(box.shownRows.map(\.debugTitle) == ["fold-dev-3.example"])
        #expect(settings.debugFound.contains("fold-dev-3.example"))
        settings.debugFind("")
        #expect(!box.showsOpen)
    }
}

/// A Settings list with nothing in it says how it fills, never a blank box under its heading, and the button beside
/// a heading names what it adds (#656).
@MainActor
@Suite(.serialized)
struct SettingsEmptyListTests {
    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private func settings(_ pane: SettingsPane) -> SettingsView {
        let settings = SettingsView(pane: pane)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        settings.layoutSubtreeIfNeeded()
        settings.debugReadNow()
        settings.layoutSubtreeIfNeeded()
        return settings
    }

    /// Settings › Developer's lists with nothing in them, on defaults of their own.
    private func withEmptyDeveloperLists(_ body: () throws -> Void) throws {
        let name = "SettingsEmptyListTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let tools = DeveloperTools.defaults, certificates = CertificateExceptions.defaults
        DeveloperTools.defaults = defaults
        CertificateExceptions.defaults = defaults
        defer {
            DeveloperTools.defaults = tools
            CertificateExceptions.defaults = certificates
            defaults.removeScratchSuite(name)
        }
        DevelopmentSites.sites = []
        PageSizes.all = []
        try body()
    }

    /// The lists laid out in the pane, top to bottom.
    private func groups(_ settings: SettingsView) -> [FormGroup] {
        all(settings).compactMap { $0 as? FormGroup }.filter { !$0.isHiddenOrHasHiddenAncestor && $0.superview != nil }.sorted { $0.frame.minY < $1.frame.minY }
    }

    /// The button beside each heading that has one, by heading, and the list under that heading.
    private func headed(_ settings: SettingsView) -> [String: (button: PillButton, group: FormGroup)] {
        let groups = groups(settings)
        let pills = all(settings).compactMap { $0 as? PillButton }.filter { pill in groups.contains { $0.superview === pill.superview } }
        var found: [String: (button: PillButton, group: FormGroup)] = [:]
        for (heading, parts) in settings.debugHeadingControls {
            guard let button = pills.first(where: { $0.frame == parts.controls }),
                  let group = groups.first(where: { $0.superview === button.superview && $0.frame.minY >= parts.label.maxY }) else { continue }
            found[heading] = (button, group)
        }
        return found
    }

    /// Each of Developer's lists, empty: one quiet line saying how it fills, and a button named for what it adds.
    @Test func developersEmptyListsSayHowTheyFillAndWhatTheirButtonsAdd() throws {
        try withEmptyDeveloperLists {
            let headed = headed(settings(.developer))
            let lists = [(String(localized: "Sites in Developer Mode"), String(localized: "Sites you turn Developer Mode on for show up here."), String(localized: "Add Site…")),
                         (String(localized: "Trusted Certificates"), String(localized: "Servers whose certificate you trust show up here."), String(localized: "Add Server…")),
                         (String(localized: "Page Sizes"), String(localized: "Sizes you add show up here."), String(localized: "Add Size…"))]
            #expect(Set(headed.keys) == Set(lists.map(\.0)))
            for (heading, empty, add) in lists {
                let list = try #require(headed[heading], "\(heading)")
                #expect(list.button.title == add, "\(heading)")
                let rows = list.group.rows.compactMap { $0 as? FormRow }
                #expect(list.group.rows.count == 1 && rows.first?.isEmptyState == true, "\(heading)")
                #expect(rows.first?.debugTitle == empty, "\(heading)")
            }
        }
    }

    /// In every pane: no list is a blank box, an empty one's line has words, and no two buttons that open a sheet
    /// to add something say the same thing.
    @Test func noListIsABlankBoxAndNoTwoAddButtonsSayTheSame() throws {
        try withEmptyDeveloperLists {
            var lists = 0, empties = 0, buttons = 0
            for pane in SettingsPane.allCases {
                let settings = settings(pane)
                for group in groups(settings) {
                    lists += 1
                    #expect(!group.rows.isEmpty, "a blank box in \(pane)")
                    for row in group.rows.compactMap({ $0 as? FormRow }) where row.isEmptyState {
                        empties += 1
                        #expect(!row.debugTitle.trimmingCharacters(in: .whitespaces).isEmpty, "an empty list in \(pane) says nothing")
                    }
                }
                let adds = headed(settings).values.map(\.button.title).filter { $0.hasSuffix("…") }
                buttons += adds.count
                #expect(Set(adds).count == adds.count, "\(pane): \(adds.sorted())")
            }
            #expect(lists >= SettingsPane.allCases.count && empties >= 3 && buttons >= 3)
        }
    }

    /// Presses the × of the row named `name`, which says what it removes.
    private func removeWithX(_ name: String, in settings: SettingsView) throws {
        let row = try #require(all(settings).compactMap { $0 as? FormRow }.first { $0.debugTitle == name }, "no row for \(name)")
        let remove = try #require(row.control as? IconButton, "\(name) has no ×")
        #expect(remove.symbol == "xmark")
        #expect(remove.toolTip == "Remove \(name)")
        #expect(remove.accessibilityPerformPress())
    }

    /// An entry of each of Developer's lists comes off with a small ×, as a site does in Privacy and Extensions (#1057).
    @Test func developersListsRemoveWithAnX() throws {
        try withEmptyDeveloperLists {
            DevelopmentSites.sites = ["localhost"]
            PageSizes.all = [PageSizes.Size(name: "Phone", width: 393, height: 852)]
            CertificateExceptions.defaults.set(["10.0.0.10|8443": Data([1]).base64EncodedString()], forKey: "TrustedCertificates")
            let settings = settings(.developer)
            for name in ["localhost", "Phone", "10.0.0.10:8443"] { try removeWithX(name, in: settings) }
            #expect(DevelopmentSites.sites.isEmpty)
            #expect(PageSizes.all.isEmpty)
            #expect(CertificateExceptions.rememberedSites(in: Profile.defaultID).isEmpty)
        }
    }

    /// So does a site never translated (#1057).
    @Test func translationsListsRemoveWithAnX() throws {
        let choices = PageTranslator.Choices()
        let kept = choices.neverSites
        defer { choices.neverSites = kept }
        choices.neverSites = ["example.com"]
        try removeWithX("example.com", in: settings(.translation))
        #expect(choices.neverSites.isEmpty)
    }
}

/// Settings › Search › Search Includes: every source is on by default, the group sits above Your Sites, each
/// toggle has a VoiceOver label, the rows are findable, and changes persist in the one defaults key.
@MainActor
struct CommandBarSourcesSettingsTests {
    private func makeSettings() -> SettingsView {
        let settings = SettingsView(pane: .search)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        settings.layoutSubtreeIfNeeded()
        return settings
    }

    @Test func searchIncludesSitsAboveYourSitesWithEverySourceOn() throws {
        let previous = CommandBarSources.current
        defer { previous.write() }
        CommandBarSources.all.write()
        let settings = makeSettings()
        let headings = settings.debugHeadings
        let includes = try #require(headings.firstIndex(of: SettingsView.searchIncludesHeading))
        let yourSites = try #require(headings.firstIndex(of: String(localized: "Your Sites")))
        #expect(includes < yourSites)
        #expect(headings.firstIndex(of: "Search Includes") == includes)
        #expect(headings.firstIndex(of: "Your Sites") == yourSites)

        let rows = settings.debugSearchIncludeRows
        #expect(rows.map(\.debugTitle) == CommandBarSource.allCases.map(\.title))
        #expect(rows.map(\.debugTitle) == ["Open tabs", "Favorites", "Pinned tabs", "Bookmarks", "History", "Archived tabs", "Commands"])
        for (source, row) in zip(CommandBarSource.allCases, rows) {
            let toggle = try #require(row.control as? Toggle)
            #expect(toggle.isOn, "\(source.rawValue)")
            #expect(toggle.accessibilityLabel() == source.title, "\(source.rawValue) label")
            #expect(!row.keywords.isEmpty, "\(source.rawValue) keywords")
        }
    }

    @Test func togglesPersistAndTakeEffectWithoutARelaunch() throws {
        let previous = CommandBarSources.current
        defer { previous.write() }
        CommandBarSources.all.write()
        let settings = makeSettings()
        let toggle = try #require(settings.debugSearchIncludeToggle(for: .history))
        #expect(toggle.isOn)
        #expect(toggle.accessibilityPerformPress())
        #expect(!toggle.isOn)
        #expect(!CommandBarSources.current.history)
        #expect(CommandBarSources.current.commands)

        let relaunched = makeSettings()
        #expect(relaunched.debugSearchIncludeToggle(for: .history)?.isOn == false)
        #expect(relaunched.debugSearchIncludeToggle(for: .commands)?.isOn == true)
        let pressBack = try #require(relaunched.debugSearchIncludeToggle(for: .history))
        #expect(pressBack.accessibilityPerformPress())
        #expect(CommandBarSources.current.history)
    }

    @Test func findASettingFindsEverySourceByItsWords() {
        let settings = makeSettings()
        let expected: [(String, [String])] = [
            ("history", ["History"]),
            ("tabs", ["Open tabs", "Pinned tabs", "Archived tabs"]),
            ("pinned", ["Pinned tabs"]),
            ("favorites", ["Favorites"]),
            ("archive", ["Archived tabs"]),
            ("commands", ["Commands"]),
            ("bookmarks", ["Bookmarks"])
        ]
        for (query, rows) in expected {
            settings.debugFind(query)
            let found = settings.debugSearchIncludeRows.filter { !$0.isHidden }.map(\.debugTitle)
            for row in rows { #expect(found.contains(row), "“\(query)” should find \(row), found \(found)") }
        }
    }
}

/// Settings makes a pane's rows the first time it's shown or searched, and a box's when it opens (#536).
@MainActor
struct SettingsLazyBuildTests {
    private func settings(_ pane: SettingsPane) -> SettingsView {
        let settings = SettingsView(pane: pane)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        settings.layoutSubtreeIfNeeded()
        settings.debugReadNow()
        return settings
    }

    @Test func openingOnGeneralMakesNoRowsForTheOtherPanes() {
        let settings = settings(.general)
        #expect(settings.debugBuiltPanes == [.general])
        #expect(settings.debugRowCount(.general) > 0)
        for pane in SettingsPane.allCases where pane != .general {
            #expect(settings.debugRowCount(pane) == 0, "\(pane)")
        }
        // Shown, a pane is made; a deep link to one is made the same way.
        settings.show(.downloads)
        #expect(settings.debugRowCount(.downloads) > 0)
        #expect(self.settings(.developer).debugRowCount(.developer) > 0)
        #expect(settings.debugRowCount(.shortcuts) == 0)
    }

    @Test func eachDownloadRuleIsABoxWithItsAnswersInside() throws {
        let answered = DownloadRule(name: "Answered", pattern: "answered.example", action: DownloadRuleAction(kind: .openURL))
        let plain = DownloadRule(name: "Plain", pattern: "plain.example", action: DownloadRuleAction(kind: .openURL))
        try withRules([answered, plain]) {
            SitePermissions.remember("handOff", subject: PermissionSubject.handoff(answered.id), origin: "https://answered.example", profile: Profile.defaultID)
            let boxes = settings(.downloads).debugRuleBoxes
            #expect(boxes.map(\.headerRow.debugTitle) == ["Answered", "Plain"])
            // Its saved answer inside, under the rule's own row.
            let answer = try #require(boxes.first?.rows.first)
            #expect(answer.debugDetail.stringValue.contains("answered.example"))
            // Nothing saved: a card with no chevron.
            #expect(boxes.last?.header.isLeaf == true)
            // Each is dragged by its header to change the order.
            #expect(boxes.allSatisfy { $0.header.onDragStart != nil })
        }
    }

    /// The download rules swapped for these, and answers kept apart, while `body` runs.
    private func withRules(_ rules: [DownloadRule], _ body: () throws -> Void) throws {
        let name = "SettingsLazyBuildTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let store = DownloadRulesStore.shared
        let kept = store.rules
        defer {
            store.replace(kept)
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        store.replace(rules)
        try body()
    }

    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    /// A rule's switch stays the same one as it's flipped, there or elsewhere, so the keyboard stays on it and its knob
    /// slides (#1057). What's done from its row afterwards keeps the switch as it is now.
    @Test func aRulesSwitchStaysPutWhenFlipped() throws {
        var rule = DownloadRule(name: "Handed", pattern: "handed.example", action: DownloadRuleAction(kind: .openURL))
        rule.handoffAnswer = "handOff"
        let type = DownloadRule(name: "", match: .fileType, pattern: "pdf", action: DownloadRuleAction(kind: .saveToFolder))
        try withRules([rule, type]) {
            let store = DownloadRulesStore.shared
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
            let settings = settings(.downloads)
            window.contentView?.addSubview(settings)
            settings.layoutSubtreeIfNeeded()
            let toggles = try [rule, type].map { try #require(settings.debugRuleToggle($0.id)) }
            for (index, toggle) in toggles.enumerated() {
                #expect(toggle.accessibilityPerformPress())
                #expect(!toggle.isOn && !store.rules[index].isEnabled)
                #expect(toggle.window === window && settings.debugRuleToggle(store.rules[index].id) === toggle)
            }
            // Flipped elsewhere, the same switch follows.
            store.setEnabled(true, for: type.id)
            #expect(toggles[1].isOn && settings.debugRuleToggle(type.id) === toggles[1])
            let row = try #require(settings.debugRuleBoxes.first?.rows.first)
            #expect(try #require(all(row.control).compactMap { $0 as? IconButton }.first).accessibilityPerformPress())
            #expect(store.rules[0].handoffAnswer == nil && !store.rules[0].isEnabled)
            #expect(settings.debugRuleToggle(rule.id)?.isOn == false)
        }
    }

    /// Another profile chosen in the column: the rules list its answers, and × forgets the one it lists (#1057).
    @Test func theRulesListTheAnswersOfTheProfileChosen() throws {
        let rule = DownloadRule(name: "Shared", pattern: "shared.example", action: DownloadRuleAction(kind: .openURL))
        let library = Library.shared
        let work = library.addProfile(name: "Download rules test work")
        defer {
            _ = library.removeProfile(work.id)
            library.finishedRemovingProfile(work.id)
        }
        try withRules([rule]) {
            let subject = PermissionSubject.handoff(rule.id)
            SitePermissions.remember("handOff", subject: subject, origin: "https://home.example", profile: Profile.defaultID)
            SitePermissions.remember("handOff", subject: subject, origin: "https://work.example", profile: work.id)
            let settings = settings(.downloads)
            let listed: @MainActor () -> [String] = { settings.debugRuleBoxes.flatMap { $0.rows }.map { $0.debugDetail.stringValue } }
            #expect(listed().count == 1 && listed()[0].contains("home.example"))
            settings.choose(profile: work.id)
            #expect(listed().count == 1 && listed()[0].contains("work.example"))
            let row = try #require(settings.debugRuleBoxes.first?.rows.first)
            #expect(try #require(all(row.control).compactMap { $0 as? IconButton }.first).accessibilityPerformPress())
            #expect(SitePermissions.decisions(prefix: subject, profile: work.id).isEmpty)
            #expect(SitePermissions.decisions(prefix: subject, profile: Profile.defaultID).count == 1)
        }
    }

    /// × on a rule's saved answer takes that answer, and the list keeps its room, its note and its clicks (#1057).
    @Test func forgettingARulesAnswerKeepsTheListLaidOut() throws {
        var everywhere = DownloadRule(name: "Everywhere", pattern: "everywhere.example", action: DownloadRuleAction(kind: .openURL))
        everywhere.handoffAnswer = "handOff"
        let answered = DownloadRule(name: "Answered", pattern: "answered.example", action: DownloadRuleAction(kind: .openURL))
        try withRules([everywhere, answered]) {
            SitePermissions.remember("handOff", subject: PermissionSubject.handoff(answered.id), origin: "https://answered.example", profile: Profile.defaultID)
            let settings = settings(.downloads)
            for index in [0, 1] {
                let row = try #require(settings.debugRuleBoxes[index].rows.first)
                let forget = try #require(all(row.control).compactMap { $0 as? IconButton }.first)
                #expect(forget.accessibilityPerformPress())
                settings.layoutSubtreeIfNeeded()
                let boxes = settings.debugRuleBoxes
                #expect(boxes.count == 2 && boxes[index].header.isLeaf)
                let group = try #require(boxes.first?.superview), last = try #require(boxes.last)
                #expect(last.frame.height > 0 && group.frame.height >= last.frame.maxY)
                #expect(all(settings).contains { ($0 as? NSTextField)?.stringValue == SettingsView.downloadRulesOrderNote })
            }
            #expect(DownloadRulesStore.shared.rules.first?.handoffAnswer == nil)
            #expect(SitePermissions.decisions(prefix: PermissionSubject.handoff(answered.id), profile: Profile.defaultID).isEmpty)
        }
    }

    @Test func shortcutsAreABoxForEachMenu() throws {
        let settings = settings(.shortcuts)
        let boxes = settings.debugShortcutBoxes
        let menus = (NSApp.mainMenu?.items ?? []).filter { top in top.submenu?.items.contains(where: Shortcuts.isListed) == true }
        #expect(boxes.count >= menus.count && boxes.count > FoldStyle.openUpTo)
        // A long list starts folded, and nothing in it is made.
        #expect(boxes.allSatisfy { !$0.isOpen && !$0.isBuilt })
        let first = try #require(boxes.first)
        #expect(first.headerRow.debugDetail.stringValue == SettingsView.shortcutsSummary(first.content.count))
    }

    /// A shortcut in a submenu is listed under its menu, named with the submenu it's in (#585).
    @Test func aShortcutInASubmenuIsListedWithItsPath() throws {
        let settings = settings(.general)
        settings.debugFind("Nest Tab")
        let titles = settings.debugShortcutBoxes.filter(\.isBuilt).flatMap(\.shownContent).compactMap { ($0 as? ShortcutRow)?.debugTitle }
        #expect(titles.contains("Tabs › Nest Tab"), "\(titles)")
    }

    @Test func findASettingOpensTheMenuAShortcutIsIn() throws {
        let settings = settings(.general)
        // The longest name of a shortcut straight in a menu, so few other menus have every word of it.
        let items = (NSApp.mainMenu?.items ?? []).compactMap(\.submenu).flatMap(\.items).filter(Shortcuts.isListed)
        let item = try #require(items.max { $0.title.count < $1.title.count })
        let title = item.title.hasSuffix("…") ? String(item.title.dropLast()) : item.title
        settings.debugFind(title)
        let box = try #require(settings.debugShortcutBoxes.first { $0.isBuilt && $0.shownContent.contains { ($0 as? ShortcutRow)?.debugTitle == title } })
        #expect(!box.isHidden && box.showsOpen && !box.isOpen)
        // Menus without those words stay unmade.
        #expect(settings.debugShortcutBoxes.contains { !$0.isBuilt })
    }
}

/// Settings › Profiles with data on this Mac from many profiles in no list.
@MainActor
struct SettingsUnlistedTests {
    private func settings() -> (SettingsView, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .profiles)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        settings.debugReadNow()
        return (settings, window)
    }

    /// Thousands of rows froze Settings for over a minute in Auto Layout as the group joined the page.
    @Test func manyUnlistedProfilesFoldIntoOneBoxAndShowAtOnce() throws {
        let (settings, window) = settings()
        let start = Date()
        settings.debugShowUnlisted((0..<2000).map { _ in UUID() })
        settings.layoutSubtreeIfNeeded()
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        #expect(ms < 300, "\(ms) ms")
        let box = try #require(settings.debugUnlistedRows.first as? FoldBox)
        #expect(settings.debugUnlistedRows.count == 1)
        #expect(!box.isOpen && !box.isBuilt)
        #expect(box.headerRow.debugTitle.contains(2000.formatted()))
        _ = window
    }

    @Test func upToThreeAreRowsAndMoreAreABoxThatOpensToThem() throws {
        let (settings, window) = settings()
        settings.debugShowUnlisted([UUID(), UUID(), UUID()])
        #expect(settings.debugUnlistedRows.count == 3)
        #expect(settings.debugUnlistedRows.allSatisfy { $0 is FormRow })
        settings.debugShowUnlisted((0..<5).map { _ in UUID() })
        let box = try #require(settings.debugUnlistedRows.first as? FoldBox)
        settings.debugFold("open \(box.headerRow.debugTitle)")
        #expect(box.isOpen && box.rows.count == 5)
        _ = window
    }
}

/// The sheet after picking a language: Cancel keeps the language Zigzag is in, Later saves the pick for next time.
@MainActor
struct LanguageChoiceTests {
    @Test func cancelKeepsTheLanguageAndLaterSavesItForNextTime() throws {
        let id = try #require(Bundle.main.bundleIdentifier)
        let kept = UserDefaults.standard.persistentDomain(forName: id)?["AppleLanguages"]
        defer { UserDefaults.standard.set(kept, forKey: "AppleLanguages") }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let settings = SettingsView(pane: .general)
        settings.frame = window.contentView?.bounds ?? .zero
        window.contentView?.addSubview(settings)
        func sheet() -> ConfirmSheet? { window.contentView?.subviews.compactMap { $0 as? ConfirmSheet }.last }
        let picker = settings.debugLanguagePicker
        let before = AppLanguage.chosen
        let stored = UserDefaults.standard.stringArray(forKey: "AppleLanguages")
        let shown = picker.selectedIndex
        let other = try #require(AppLanguage.choices.firstIndex { $0.code != before && $0.code != nil })
        let code = try #require(AppLanguage.choices[other].code)

        picker.selectedIndex = other
        picker.onSelect?(other)
        try #require(sheet()).debugCancel()
        #expect(AppLanguage.chosen == before)
        #expect(UserDefaults.standard.stringArray(forKey: "AppleLanguages") == stored)
        #expect(picker.selectedIndex == shown)

        picker.selectedIndex = other
        picker.onSelect?(other)
        try #require(sheet()).debugAlternate()
        // Saved where macOS reads it at the next launch.
        #expect(UserDefaults.standard.stringArray(forKey: "AppleLanguages") == [code])
        #expect(picker.selectedIndex == other)
    }
}

/// Settings › Profiles in their order, the ones after the first dragged among themselves, each with its icon or the
/// person it always had.
@MainActor
struct ProfileListSettingsTests {
    private func settings() -> (SettingsView, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 776), styleMask: [.borderless], backing: .buffered, defer: false)
        let settings = SettingsView(pane: .profiles)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        settings.debugReadNow()
        return (settings, window)
    }

    /// Two profiles made for the test, the second with an icon, removed after it.
    private func withProfiles(_ body: (ProfileInfo, ProfileInfo) throws -> Void) rethrows {
        let library = Library.shared
        let plain = library.addProfile(name: "Order test plain")
        let starred = library.addProfile(name: "Order test starred", icon: "star.fill")
        defer {
            for id in [plain.id, starred.id] {
                library.removeProfile(id)
                library.finishedRemovingProfile(id)
            }
        }
        try body(plain, starred)
    }

    /// The image as drawn at 2x on light: its pixels, and the box its ink covers, in points.
    private func drawn(_ image: NSImage) throws -> (bytes: [UInt8], ink: NSRect) {
        let w = Int((image.size.width * 2).rounded(.up)), h = Int((image.size.height * 2).rounded(.up))
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32))
        rep.size = NSSize(width: CGFloat(w) / 2, height: CGFloat(h) / 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { image.draw(in: NSRect(origin: .zero, size: image.size)) }
        NSGraphicsContext.restoreGraphicsState()
        let data = try #require(rep.bitmapData)
        let bytes = Array(UnsafeBufferPointer(start: data, count: w * h * 4))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where bytes[(y * w + x) * 4 + 3] > 24 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let ink = maxX < 0 ? NSRect.zero : NSRect(x: CGFloat(minX) / 2, y: CGFloat(minY) / 2, width: CGFloat(maxX - minX + 1) / 2, height: CGFloat(maxY - minY + 1) / 2)
        return (bytes, ink)
    }

    /// The person in the profile's color, drawn on light as the tile always was.
    private func person(_ swatch: NSColor, side: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let glyph = Tokens.Symbol.image("person.crop.circle", size: side * 0.84)
            let size = glyph.size
            glyph.lockFocus()
            let c = swatch.usingColorSpace(.sRGB) ?? swatch
            let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
            (luminance > 0.55 ? c.blended(withFraction: min(0.7, (luminance - 0.55) * 1.6), of: .black) ?? c : c).set()
            NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
            glyph.unlockFocus()
            glyph.draw(in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            return true
        }
    }

    @Test func theOthersDragAmongThemselvesAndTheFirstStaysFirst() throws {
        try withProfiles { plain, starred in
            let (settings, window) = settings()
            var rows = settings.debugProfileRows
            #expect(rows.map(\.profileID) == Library.shared.profiles.map(\.id))
            #expect(rows.first?.profileID == Profile.defaultID && rows.first?.onDragStart == nil)
            #expect(rows.dropFirst().allSatisfy { $0.onDragStart != nil })
            // The first place a carried profile can take is under the first profile's row, never over it.
            let others = rows.dropFirst().map(\.frame)
            let line = SettingsView.carriedLine(target: 0, others: others, width: 300)
            #expect(line.midY == round(rows[1].frame.minY) && line.midY >= rows[0].frame.maxY)
            #expect(SettingsView.carriedTarget(at: rows[0].frame.minY, middles: others.map(\.midY)) == 0)
            #expect(SettingsView.carriedTarget(at: rows[rows.count - 1].frame.maxY, middles: others.map(\.midY)) == others.count)
            // Dropped before the plain one: listed there everywhere, the plain one keeping the color it showed.
            let shown = Library.shared.color(of: plain)
            let place = try #require(Library.shared.profiles.dropFirst().firstIndex { $0.id == plain.id }) - 1
            Library.shared.moveProfile(starred.id, to: place)
            let order = Library.shared.profiles.map(\.id)
            let plainIndex = try #require(order.firstIndex(of: plain.id))
            #expect(order.firstIndex(of: starred.id) == plainIndex - 1)
            let moved = try #require(Library.shared.directory.profile(plain.id))
            #expect(Library.shared.color(of: moved) == shown)
            rows = settings.debugProfileRows
            #expect(rows.map(\.profileID) == order)
            #expect(ProfileChoice.options().map(\.title) == Library.shared.profiles.map(\.displayName))
            _ = window
        }
    }

    @Test func anIconShowsWhereThePersonWasAndNoneLooksAsBefore() throws {
        try withProfiles { plain, starred in
            let (settings, window) = settings()
            let side = SettingsItemRow.tileSide
            let rows = settings.debugProfileRows
            let plainRow = try #require(rows.first { $0.profileID == plain.id })
            let starredRow = try #require(rows.first { $0.profileID == starred.id })
            // No icon: the person, pixel for pixel as it was drawn before.
            let plainTile = try drawn(try #require(plainRow.tile.image))
            let before = try drawn(person(Library.shared.color(of: plain).swatch, side: side))
            #expect(plainTile.bytes == before.bytes)
            // An icon: in the person's place, no bigger, its ink in the middle of the tile.
            let starredTile = try drawn(try #require(starredRow.tile.image))
            let personThere = try drawn(person(Library.shared.color(of: starred).swatch, side: side))
            #expect(starredTile.bytes != personThere.bytes)
            #expect(abs(starredTile.ink.midX - side / 2) <= 1 && abs(starredTile.ink.midY - side / 2) <= 1)
            #expect(starredTile.ink.width <= side * 0.84 + 1 && starredTile.ink.height <= side * 0.84 + 1)
            #expect(starredRow.tile.frame == plainRow.tile.frame)
            // The menus that choose a profile show the same picture.
            let index = try #require(Library.shared.profiles.firstIndex { $0.id == starred.id })
            let option = try drawn(try #require(ProfileChoice.options()[index].image))
            let tile = try drawn(ProfileSheets.tile(for: try #require(Library.shared.directory.profile(starred.id))))
            #expect(option.bytes == tile.bytes)
            // An emoji keeps its own colors, whatever the profile's.
            let onBlue = try drawn(ProfileSheets.tile(swatch: .systemBlue, icon: "🐙", side: side))
            let onRed = try drawn(ProfileSheets.tile(swatch: .systemRed, icon: "🐙", side: side))
            #expect(onBlue.bytes == onRed.bytes)
            _ = window
        }
    }

    @Test func theSheetShowsTheIconInItsHeadingAndKeepsIt() throws {
        try withProfiles { plain, starred in
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            let starredSheet = try #require(ProfileSheets.edit(starred.id, in: host))
            let button = try #require(starredSheet.header.pictureButton)
            let star = try drawn(IconChoice.mark("star.fill", side: Tokens.TypeSize.heading))
            let heading = try drawn(try #require(starredSheet.header.pictureImage))
            #expect(!button.isHidden && heading.bytes == star.bytes)
            starredSheet.debugAnswer(true)
            #expect(Library.shared.directory.profile(starred.id)?.icon == "star.fill")
            // No icon: the person, as the sheet always showed.
            let plainSheet = try #require(ProfileSheets.edit(plain.id, in: host))
            let personMark = try drawn(Tokens.Symbol.image("person", size: Tokens.TypeSize.heading))
            let plainHeading = try drawn(try #require(plainSheet.header.pictureImage))
            #expect(plainHeading.bytes == personMark.bytes)
            plainSheet.debugAnswer(true)
            #expect(Library.shared.directory.profile(plain.id)?.icon == nil)
        }
    }

    /// New Profile says what comes along with extensions only while they come from another profile.
    @Test func theNewProfileSheetsNoteFollowsItsChoice() throws {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let sheet = ProfileSheets.new(in: host)
        defer { sheet.close() }
        let start = try #require(sheet.selfAndDescendants(of: DropdownButton.self).first)
        let words = String(localized: "Extensions are added fresh. Nothing they’ve stored in another profile comes along.", comment: "Note in the sheet that makes a profile, under the choice of which extensions it starts with.")
        let note = try #require(sheet.selfAndDescendants(of: NSTextField.self).first { $0.stringValue == words })
        #expect(start.selectedIndex == 0 && note.isHidden)
        start.onSelect?(1)
        #expect(!note.isHidden)
        start.onSelect?(0)
        #expect(note.isHidden)
    }
}

/// Rows carried in Settings' lists of spaces, profiles and rules.
@MainActor
struct SettingsListDragTests {
    private func settings(_ pane: SettingsPane, height: CGFloat = 776) -> (SettingsView, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let settings = SettingsView(pane: pane)
        settings.frame = NSRect(x: 0, y: 0, width: 1040, height: height)
        window.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        settings.debugReadNow()
        settings.layoutSubtreeIfNeeded()
        return (settings, window)
    }

    /// Settings with only what `words` find shown.
    private func find(_ words: String, in settings: SettingsView) {
        settings.debugFind(words)
        settings.layoutSubtreeIfNeeded()
    }

    private func middle(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    /// The finger carrying `row`, picked up by its middle; nil when the row doesn't come.
    private func pickUp(_ row: InteractiveView, in window: NSWindow) throws -> TouchCarry? {
        window.contentView?.layoutSubtreeIfNeeded()
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: middle(row), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { TouchCarry.starting = nil }
        return row.onDragStart?(down) == true ? finger : nil
    }

    /// Carries `row` to just under or just over the middle of `other` and lets go.
    private func carry(_ row: InteractiveView, under: Bool, _ other: NSView, in window: NSWindow) throws {
        let finger = try #require(try pickUp(row, in: window))
        let place = middle(other)
        finger.release(at: NSPoint(x: place.x, y: place.y + (under ? -4 : 4)))
    }

    @Test func aSpaceFoundByASearchLandsAmongTheRowsShown() throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }
        let made = Set(["Dragtest apple", "Between", "Dragtest mango", "Dragtest zebra", "After"].map { library.addSpace(name: $0).id })
        let (settings, window) = settings(.spaces)
        defer { window.close() }
        func order() -> [String] { library.yourSpaces.filter { made.contains($0.id) }.map(\.name) }
        func row(_ name: String) throws -> SpaceSettingsRow { try #require(settings.debugSpaceRows.first { $0.name.stringValue == name }) }

        // The only one shown: a slip of the hand in a click picks nothing up.
        find("zebra", in: settings)
        #expect(settings.debugSpaceRows.filter { !$0.isHidden }.map(\.name.stringValue) == ["Dragtest zebra"])
        let slipped = try pickUp(try row("Dragtest zebra"), in: window)
        #expect(slipped == nil)

        find("dragtest", in: settings)
        #expect(settings.debugSpaceRows.filter { !$0.isHidden }.map(\.name.stringValue) == ["Dragtest apple", "Dragtest mango", "Dragtest zebra"])
        // Last of those shown, right after the one before it: what the search hides keeps its place.
        try carry(try row("Dragtest apple"), under: true, try row("Dragtest zebra"), in: window)
        #expect(order() == ["Between", "Dragtest mango", "Dragtest zebra", "Dragtest apple", "After"])
        try carry(try row("Dragtest zebra"), under: false, try row("Dragtest mango"), in: window)
        #expect(order() == ["Between", "Dragtest zebra", "Dragtest mango", "Dragtest apple", "After"])
    }

    /// AI Apps' space has no row here. Yours still land where the line shows, and one dropped last stays before theirs
    /// when that's the library's last.
    @Test func aSpaceLandsWhereTheLineShowsWithAIAppsSpaceThere() throws {
        let library = Library.shared
        let before = library.snapshot
        library.addSpace(name: "Dragtest apple")
        let theirs = library.headlessSpace().id
        let profile = try #require(library.directory.headless)
        defer {
            library.restore(before)
            _ = library.removeProfile(profile.id)
            library.finishedRemovingProfile(profile.id)
        }
        try #require(library.spaces.last?.id == theirs)

        /// The first space listed dropped last, and the order the rows then have.
        func firstGoesLast(_ settings: SettingsView, _ window: NSWindow) throws -> [UUID] {
            let rows = settings.debugSpaceRows
            try carry(try #require(rows.first), under: true, try #require(rows.last), in: window)
            return rows.dropFirst().map(\.spaceID) + [rows[0].spaceID]
        }
        do {
            let (settings, window) = settings(.spaces)
            defer { window.close() }
            for _ in library.yourSpaces {
                let order = try firstGoesLast(settings, window)
                #expect(library.spaces.map(\.id) == order + [theirs])
            }
        }
        // One made after theirs: theirs is among yours now.
        library.addSpace(name: "Dragtest mango")
        let (settings, window) = settings(.spaces)
        defer { window.close() }
        let order = try firstGoesLast(settings, window)
        #expect(library.yourSpaces.map(\.id) == order && library.space(theirs) != nil)
    }

    @Test func aProfileFoundByASearchLandsAmongTheRowsShown() throws {
        let library = Library.shared
        let made = ["Dragtest apple", "Between", "Dragtest mango", "After"].map { library.addProfile(name: $0).id }
        defer {
            for id in made {
                library.removeProfile(id)
                library.finishedRemovingProfile(id)
            }
        }
        let (settings, window) = settings(.profiles)
        defer { window.close() }
        find("dragtest", in: settings)
        let rows = settings.debugProfileRows.filter { !$0.isHidden }
        try #require(rows.map(\.profileID) == [made[0], made[2]])
        try carry(rows[0], under: true, rows[1], in: window)
        #expect(library.profiles.map(\.id).filter(made.contains) == [made[1], made[2], made[0], made[3]])
    }

    @Test func aSpaceRuleFoundByASearchLandsAmongTheRowsShown() throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }
        // With one space there are no rules to show.
        while library.yourSpaces.count < 2 { library.addSpace(name: "Rules") }
        let made = ["dragtest-apple.example", "between.example", "dragtest-mango.example", "after.example"].map { SiteRoutes.Route(site: $0, spaceID: library.spaces[0].id) }
        made.forEach(library.saveRoute)
        let (settings, window) = settings(.spaces)
        defer { window.close() }
        // With its dash: a rule is found by its space's name too, and other tests' spaces are called Dragtest.
        find("dragtest-", in: settings)
        let rows = settings.debugRouteRows.filter { !$0.isHidden }
        try #require(rows.count == 2)
        try carry(rows[0], under: true, rows[1], in: window)
        let order = library.siteRoutes.map(\.id).filter { id in made.contains { $0.id == id } }
        #expect(order == [made[1].id, made[2].id, made[0].id, made[3].id])
    }

    /// Download rules named `names`, in place of the ones there, for `body`.
    private func withRules(_ names: [String], _ body: (SettingsView, NSWindow) throws -> Void) throws {
        let store = DownloadRulesStore.shared
        let kept = store.rules
        defer { store.replace(kept) }
        store.replace(names.enumerated().map { DownloadRule(name: $1, pattern: "rule\($0).example", action: DownloadRuleAction(kind: .openURL)) })
        let (settings, window) = settings(.downloads)
        defer { window.close() }
        try body(settings, window)
    }

    @Test func aDownloadRuleFoundByASearchLandsAmongTheRowsShown() throws {
        try withRules(["Dragtest apple", "Between", "Dragtest mango", "After"]) { settings, window in
            find("mango", in: settings)
            let only = try #require(settings.debugRuleBoxes.first { !$0.isHidden })
            let slipped = try pickUp(only.header, in: window)
            #expect(slipped == nil)

            find("dragtest", in: settings)
            let boxes = settings.debugRuleBoxes.filter { !$0.isHidden }
            try #require(boxes.map(\.headerRow.debugTitle) == ["Dragtest apple", "Dragtest mango"])
            try carry(boxes[0].header, under: true, boxes[1], in: window)
            #expect(DownloadRulesStore.shared.rules.map(\.name) == ["Between", "Dragtest mango", "Dragtest apple", "After"])
        }
    }

    /// Rules that go while one is carried (another window, a restored backup) leave nothing to move.
    @Test func rulesGoneWhileOneIsCarriedStayGone() throws {
        try withRules(["Dragtest apple", "Dragtest mango"]) { settings, window in
            let boxes = settings.debugRuleBoxes, first = middle(boxes[0])
            let finger = try #require(try pickUp(boxes[1].header, in: window))
            DownloadRulesStore.shared.replace([])
            finger.release(at: first)
            #expect(DownloadRulesStore.shared.rules.isEmpty && settings.debugRuleBoxes.isEmpty)
        }
    }

    /// Lets the run loop go on with the pointer still, until `done` or a few seconds of looking.
    private func hold(until done: () -> Bool) -> Bool {
        for _ in 0..<150 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            if done() { return true }
        }
        return false
    }

    /// Held still near the page's edge, or past it, a carried row keeps the page scrolling, the line stays by the
    /// pointer, and the row lands there. Away from the edge, or once it's let go, nothing scrolls.
    @Test func aRowHeldAtTheEdgeKeepsThePageScrolling() throws {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }
        for index in 0..<14 { library.addSpace(name: "Dragtest \(index)") }
        let (settings, window) = settings(.spaces, height: 420)
        defer { window.close() }
        window.orderFront(nil)
        let clip = try #require(settings.debugScroll).contentView
        let page = clip.convert(clip.bounds, to: nil)
        let carried = try #require(settings.debugSpaceRows.first).spaceID
        for (inset, drops) in [(6, false), (-60, true)] as [(CGFloat, Bool)] {
            clip.scroll(to: .zero)
            let row = try #require(settings.debugSpaceRows.first { $0.spaceID == carried })
            let others = settings.debugSpaceRows.filter { $0 !== row }
            let finger = try #require(try pickUp(row, in: window))
            defer { finger.cancel() }
            finger.move(to: NSPoint(x: page.midX, y: page.midY))
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            #expect(clip.bounds.minY == 0, "in the middle of the page nothing scrolls")

            let edge = NSPoint(x: page.midX, y: page.minY + inset)
            finger.move(to: edge)
            let scrolled = hold { clip.bounds.minY > 120 }
            #expect(scrolled, "held \(inset) points in from the edge")
            let line = try #require(row.superview?.subviews.first { $0 is InsertionLineView })
            #expect(!line.isHidden && abs(middle(line).y - edge.y) <= row.frame.height, "line \(middle(line)) pointer \(edge)")

            let place = others.filter { middle($0).y > edge.y }.count
            if drops { finger.release(at: edge) } else { finger.cancel() }
            #expect(library.yourSpaces.firstIndex { $0.id == carried } == (drops ? place : 0))
            let left = clip.bounds.minY
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            #expect(clip.bounds.minY == left, "nothing scrolls after the drag")
        }
    }
}
