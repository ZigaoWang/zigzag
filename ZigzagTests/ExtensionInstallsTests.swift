import AppKit
import Testing
import WebKit
@testable import Zigzag

/// An extension's package record and the first profile's answers about it share one file. Each is written without
/// the other's knowledge, so neither may lose what the other keeps there.
struct ExtensionRecordTests {
    private func file() throws -> URL {
        try FileManager.default.scratchFolder("zigzag-records").appendingPathComponent("state.json")
    }

    private let packageKeys = ["version", "pendingVersion", "unpackedPath"]
    private let stateKeys = ["enabled", "grantedPermissions", "grantedMatchPatterns", "siteAccess", "accessSites"]

    @Test func aFileFromBeforeReadsAsBoth() throws {
        let file = try file()
        try Data(#"{"version":"1.2","enabled":false,"grantedPermissions":["storage"],"siteAccess":"click","accessSites":["example.com"]}"#.utf8).write(to: file)
        let package = try #require(ExtensionStore.read(ExtensionStore.Package.self, from: file))
        let state = try #require(ExtensionStore.read(ExtensionInstalls.State.self, from: file))
        #expect(package.version == "1.2" && package.pendingVersion == nil && package.unpackedPath == nil)
        #expect(!state.enabled && state.grantedPermissions == ["storage"] && state.siteAccess == .click && state.accessSites == ["example.com"])
    }

    @Test func eachWriterKeepsTheOthersKeys() throws {
        let file = try file()
        ExtensionStore.write(ExtensionStore.Package(version: "1.0"), keys: packageKeys, to: file)
        ExtensionStore.write(ExtensionInstalls.State(enabled: false, grantedPermissions: ["tabs"]), keys: stateKeys, to: file)
        ExtensionStore.write(ExtensionStore.Package(version: "2.0", pendingVersion: "3.0"), keys: packageKeys, to: file)
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.pendingVersion == "3.0")
        let state = try #require(ExtensionStore.read(ExtensionInstalls.State.self, from: file))
        #expect(!state.enabled && state.grantedPermissions == ["tabs"])
    }

    @Test func aValueSetBackToNothingGoesFromTheFile() throws {
        let file = try file()
        ExtensionStore.write(ExtensionStore.Package(version: "1.0", pendingVersion: "2.0"), keys: packageKeys, to: file)
        ExtensionStore.write(ExtensionStore.Package(version: "2.0"), keys: packageKeys, to: file)
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.pendingVersion == nil)
    }

    @Test func removingAProfilesAnswersLeavesThePackage() throws {
        let file = try file()
        ExtensionStore.write(ExtensionStore.Package(version: "1.0"), keys: packageKeys, to: file)
        ExtensionStore.write(ExtensionInstalls.State(), keys: stateKeys, to: file)
        ExtensionStore.remove(keys: stateKeys, from: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file) == nil)
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file)?.version == "1.0")
    }

    @Test func noFileIsNoRecord() throws {
        let file = try file()
        #expect(ExtensionStore.read(ExtensionStore.Package.self, from: file) == nil)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file) == nil)
    }
}

/// An extension added to another profile (In Other Profiles, or a new profile Same as another) starts allowed what it
/// is in the profile it comes from, never everything it asks for on every site without the install sheet.
struct CarriedExtensionStateTests {
    @Test func approvalsAndSiteAccessComeAlong() {
        let there = ExtensionInstalls.State(enabled: false, grantedPermissions: ["storage"], grantedMatchPatterns: ["https://github.com/*"],
                                            siteAccess: .sites, accessSites: ["github.com"])
        let here = there.carried(enabled: true)
        #expect(here.enabled)
        #expect(here.grantedPermissions == ["storage"])
        #expect(here.grantedMatchPatterns == ["https://github.com/*"])
        #expect(here.siteAccess == .sites && here.accessSites == ["github.com"])
        #expect(!there.carried(enabled: false).enabled)
    }

    /// On click: it still waits for a click, but the sites it was clicked on there stay there.
    @Test func sitesClickedOnStayInTheirProfile() {
        let there = ExtensionInstalls.State(grantedPermissions: [], grantedMatchPatterns: ["<all_urls>"], siteAccess: .click, accessSites: ["bank.example"])
        let here = there.carried(enabled: true)
        #expect(here.siteAccess == .click)
        #expect(here.accessSites == nil)
        #expect(here.grantedMatchPatterns == ["<all_urls>"])
    }

    /// Unlike a blank state, which `restoreGrants` reads as everything the extension asks for.
    @Test func aCarriedStateIsNeverBlank() {
        let there = ExtensionInstalls.State(grantedPermissions: ["tabs"], grantedMatchPatterns: [])
        let here = there.carried(enabled: true)
        #expect(here.grantedPermissions != nil && here.grantedMatchPatterns != nil)
    }
}

/// Store packages are read off the main actor, up to the cap.
struct ExtensionPackageFetchTests {
    @Test func aPackageIsReadUpToTheCap() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-package-\(UUID().uuidString)")
        let bytes = Data((0..<200_000).map { UInt8($0 % 251) })
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let (whole, _) = try await ExtensionStore.fetch(file, limit: 1 << 20)
        #expect(whole == bytes)
        let (capped, _) = try await ExtensionStore.fetch(file, limit: 100_000)
        #expect(capped == nil)
    }
}

/// Settings › Extensions' Site access rows change the same answers as the address menu's Site Access (#324).
@MainActor
struct SettingsSiteAccessTests {
    private let id = "site-access-settings-test"

    private func withInstalls(_ body: (ExtensionInstalls) throws -> Void) rethrows {
        let library = Library.shared
        let info = library.addProfile(name: "Site access test")
        let installs = Profiles.shared.profile(info.id).installs
        defer {
            installs.remove(id)
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        installs.save(ExtensionInstalls.State(grantedPermissions: [], grantedMatchPatterns: ["<all_urls>"]), for: id)
        try body(installs)
    }

    private func rows(_ installs: ExtensionInstalls, heard: @escaping (String?) -> Void = { _ in }) -> [FormRow] {
        ExtensionSiteAccessRows.make(id: id, name: "Test", installs: installs, add: { _ in }, changed: heard)
    }

    private func menu(in row: FormRow) throws -> DropdownButton {
        try #require(row.control.subviews.compactMap { $0 as? DropdownButton }.first)
    }

    private var click: NSEvent {
        NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func theMenuSetsSiteAccess() throws {
        try withInstalls { installs in
            var heard: [String?] = []
            let shown = rows(installs) { heard.append($0) }
            // The setting, and the Excluded sites list it keeps under On All Sites, empty here.
            #expect(shown.map(\.debugTitle) == ["Site access", "Excluded sites"])
            let menu = try menu(in: shown[0])
            #expect(menu.selectedIndex == 0)
            menu.onSelect?(1)
            #expect(installs.siteAccess(id) == .click)
            menu.onSelect?(2)
            #expect(installs.siteAccess(id) == .sites && installs.accessSites(id).isEmpty)
            menu.onSelect?(0)
            #expect(installs.siteAccess(id) == .all && installs.state(id)?.accessSites == nil)
            #expect(heard.count == 3 && heard.allSatisfy { $0 == nil })
            #expect(try self.menu(in: rows(installs)[0]).selectedIndex == 0)
        }
    }

    @Test func specificSitesAreAddedAndRemoved() throws {
        try withInstalls { installs in
            installs.chooseSiteAccess(id, .sites)
            installs.addAccessSite(id, "github.com")
            installs.addAccessSite(id, "example.com")
            installs.addAccessSite(id, "github.com")
            #expect(installs.accessSites(id) == ["github.com", "example.com"])
            var heard: [String?] = []
            let shown = rows(installs) { heard.append($0) }
            #expect(Array(shown.map(\.debugTitle).dropFirst()) == ["github.com", "example.com"])
            #expect(try menu(in: shown[0]).selectedIndex == 2)
            let remove = try #require(shown[2].control as? IconButton)
            remove.onClick?(click)
            #expect(installs.accessSites(id) == ["github.com"])
            #expect(heard == ["example.com"])
            // Another choice starts over: back on Specific Sites, the list is empty.
            installs.chooseSiteAccess(id, .click)
            installs.chooseSiteAccess(id, .sites)
            #expect(installs.accessSites(id).isEmpty)
        }
    }

    @Test func theAddressMenusSitesShowInSettings() throws {
        try withInstalls { installs in
            installs.setSiteAccess(id, .sites, sites: ["news.example"])
            #expect(rows(installs).map(\.debugTitle).last == "news.example")
            // Sites clicked on with On Click aren't a list to edit, and its own list is empty.
            installs.setSiteAccess(id, .click, sites: ["bank.example"])
            #expect(rows(installs).map(\.debugTitle) == ["Site access", "Excluded sites"])
            installs.addAccessSite(id, "github.com")
            #expect(installs.siteAccess(id) == .sites && installs.accessSites(id) == ["github.com"])
        }
    }
}

/// An extension's Excluded sites (#603): off there and on everywhere else under On All Sites and On Click, not applied
/// under On Specific Sites, kept when the choice changes, and never a restriction when empty. A record from before
/// the list existed has none.
@MainActor
struct ExtensionSiteExclusionTests {
    private let id = "site-exclusion-settings-test"

    private func withInstalls(_ body: (ExtensionInstalls) async throws -> Void) async rethrows {
        let library = Library.shared
        let info = library.addProfile(name: "Site exclusion test")
        let installs = Profiles.shared.profile(info.id).installs
        defer {
            installs.remove(id)
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        installs.save(ExtensionInstalls.State(grantedPermissions: [], grantedMatchPatterns: ["<all_urls>"]), for: id)
        try await body(installs)
    }

    private func rows(_ installs: ExtensionInstalls) -> [FormRow] {
        ExtensionSiteAccessRows.make(id: id, name: "Test", installs: installs, add: { _ in }, changed: { _ in })
    }

    /// An exclusion under On All Sites: WebKit denies the site and its subdomains to this extension, and the other
    /// sites stay granted.
    @Test func anExclusionAppliesUnderAll() async throws {
        try await withInstalls { installs in
            installs.setSiteAccess(id, .all)
            installs.addExcludedSite(id, "youtube.com")
            #expect(installs.excludedSites(id) == ["youtube.com"])
            let context = try await Self.context()
            let approved = Array(context.webExtension.allRequestedMatchPatterns)
            ExtensionHost.applySiteAccess(.all, approved: approved, sites: [], excludedSites: installs.excludedSites(id), offSites: [], approvesActiveTab: false, to: context)
            // The motivating case: music.youtube.com is covered by youtube.com.
            #expect(context.permissionStatus(for: try #require(URL(string: "https://music.youtube.com/watch"))) == .deniedExplicitly, "approved: \(approved.map(\.string))")
            #expect(context.permissionStatus(for: try #require(URL(string: "https://youtube.com/"))) == .deniedExplicitly)
            #expect(Self.isGranted(context.permissionStatus(for: try #require(URL(string: "https://github.com/")))), "approved: \(approved.map(\.string))")
        }
    }

    /// An exclusion under On Click: the click doesn't give the extension the site either.
    @Test func anExclusionRefusesClickAccessOnThatSite() {
        let site = URL(string: "https://music.youtube.com/watch")
        #expect(ExtensionHost.givesTabOnGesture(access: .click, excluded: [], url: site, asksFor: true, approvesActiveTab: false))
        #expect(!ExtensionHost.givesTabOnGesture(access: .click, excluded: ["youtube.com"], url: site, asksFor: true, approvesActiveTab: false))
        // An extension that holds activeTab is refused too, and the rest of the web is unaffected.
        #expect(!ExtensionHost.givesTabOnGesture(access: .click, excluded: ["youtube.com"], url: site, asksFor: true, approvesActiveTab: true))
        #expect(ExtensionHost.givesTabOnGesture(access: .click, excluded: ["youtube.com"], url: URL(string: "https://github.com/"), asksFor: true, approvesActiveTab: false))
        // On All Sites: a click doesn't lend an excluded site either.
        #expect(!ExtensionHost.givesTabOnGesture(access: .all, excluded: ["youtube.com"], url: site, asksFor: true, approvesActiveTab: true))
        #expect(!ExtensionHost.givesTabOnGesture(access: nil, excluded: ["youtube.com"], url: site, asksFor: true, approvesActiveTab: true))
        #expect(ExtensionHost.givesTabOnGesture(access: .all, excluded: ["youtube.com"], url: URL(string: "https://github.com/"), asksFor: false, approvesActiveTab: false))
        // On Specific Sites has no exclusions.
        #expect(ExtensionHost.givesTabOnGesture(access: .sites, excluded: ["youtube.com"], url: site, asksFor: true, approvesActiveTab: false))
    }

    /// On Specific Sites ignores the exclusion list: its own list says where the extension runs, so a site in both
    /// still works, as the person decided (#603).
    @Test func specificSitesIgnoreExclusions() async throws {
        try await withInstalls { installs in
            // Excluded while On All Sites, as a person would, then choosing On Specific Sites keeps that list unused.
            installs.setSiteAccess(id, .all)
            installs.addExcludedSite(id, "youtube.com")
            installs.chooseSiteAccess(id, .sites)
            installs.addAccessSite(id, "youtube.com")
            #expect(installs.siteAccess(id) == .sites)
            let context = try await Self.context()
            let approved = Array(context.webExtension.allRequestedMatchPatterns)
            ExtensionHost.applySiteAccess(.sites, approved: approved, sites: installs.accessSites(id), excludedSites: installs.excludedSites(id),
                                          offSites: [], approvesActiveTab: false, to: context)
            #expect(context.permissionStatus(for: try #require(URL(string: "https://youtube.com/"))) == .grantedExplicitly)
            // The stored list is kept, so it applies again when the choice comes back to it.
            #expect(installs.state(id)?.excludedSites == ["youtube.com"])
            #expect(installs.excludedSites(id).isEmpty)
        }
    }

    /// Switching between the choices keeps the Excluded sites list, so On All Sites and On Click apply it again.
    @Test func switchingModesKeepsTheExclusionList() async throws {
        try await withInstalls { installs in
            installs.setSiteAccess(id, .all)
            installs.addExcludedSite(id, "youtube.com")
            installs.chooseSiteAccess(id, .sites)
            #expect(installs.excludedSites(id).isEmpty)
            #expect(installs.state(id)?.excludedSites == ["youtube.com"])
            installs.chooseSiteAccess(id, .all)
            #expect(installs.excludedSites(id) == ["youtube.com"])
            installs.chooseSiteAccess(id, .click)
            #expect(installs.excludedSites(id) == ["youtube.com"])
        }
    }

    /// A record made before the list existed decodes with none, and On All Sites stays On All Sites.
    @Test func aRecordFromBeforeHasNoExclusions() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-exclusions-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"enabled":true,"siteAccess":"all","accessSites":["clicked.example"]}"#.utf8).write(to: file)
        let state = try #require(ExtensionStore.read(ExtensionInstalls.State.self, from: file))
        #expect(state.excludedSites == nil)
        #expect(state.siteAccess == .all)
        // And one written now keeps it, apart from the sites list.
        ExtensionStore.write(ExtensionInstalls.State(siteAccess: .all, accessSites: ["kept.example"], excludedSites: ["youtube.com"]),
                             keys: ExtensionInstalls.State.keys, to: file)
        let next = try #require(ExtensionStore.read(ExtensionInstalls.State.self, from: file))
        #expect(next.accessSites == ["kept.example"] && next.excludedSites == ["youtube.com"])
    }

    /// An empty list restricts nothing, and the stored denied patterns stay empty, so nothing is denied by accident.
    @Test func anEmptyExclusionListRestrictsNothing() async throws {
        try await withInstalls { installs in
            installs.setSiteAccess(id, .all)
            #expect(installs.excludedSites(id).isEmpty)
            let context = try await Self.context()
            let approved = Array(context.webExtension.allRequestedMatchPatterns)
            ExtensionHost.applySiteAccess(.all, approved: approved, sites: [], excludedSites: installs.excludedSites(id), offSites: [], approvesActiveTab: false, to: context)
            #expect(context.deniedPermissionMatchPatterns.isEmpty)
            #expect(Self.isGranted(context.permissionStatus(for: try #require(URL(string: "https://music.youtube.com/watch")))), "approved: \(approved.map(\.string))")
            // Adding one and taking it away again leaves none.
            installs.addExcludedSite(id, "youtube.com")
            installs.removeExcludedSite(id, "youtube.com")
            #expect(installs.state(id)?.excludedSites?.isEmpty == true)
        }
    }

    /// An entry covers its subdomains, as allowed sites do everywhere else: youtube.com covers music.youtube.com and
    /// www.youtube.com, and a leading www. names the same site. Another site's name is never covered.
    @Test func anExclusionCoversItsSubdomains() {
        let listed = ["youtube.com"]
        #expect(ExtensionInstalls.covers("youtube.com", in: listed))
        #expect(ExtensionInstalls.covers("music.youtube.com", in: listed))
        #expect(ExtensionInstalls.covers("www.youtube.com", in: listed))
        #expect(ExtensionInstalls.covers("m.youtube.com", in: listed))
        #expect(!ExtensionInstalls.covers("github.com", in: listed))
        #expect(!ExtensionInstalls.covers("notyoutube.com", in: listed))
        #expect(ExtensionInstalls.covers("www.youtube.com", in: ["www.youtube.com"]))
        #expect(!ExtensionInstalls.covers("github.com", in: []))
    }

    /// Settings shows the list under On All Sites and On Click, with its heading and Add Site…, and not under On
    /// Specific Sites, which has only its own list.
    @Test func theSettingsRowsShowTheListOnlyWhereItApplies() async throws {
        try await withInstalls { installs in
            installs.setSiteAccess(id, .all)
            #expect(rows(installs).map(\.debugTitle) == ["Site access", "Excluded sites"])
            // Add Site… is on the list it adds to, not beside On All Sites, where it would read as allowing a site.
            #expect(rows(installs)[1].control is PillButton)
            #expect(!rows(installs)[0].control.subviews.contains { $0 is PillButton })
            installs.addExcludedSite(id, "youtube.com")
            #expect(rows(installs).map(\.debugTitle) == ["Site access", "Excluded sites", "youtube.com"])
            installs.chooseSiteAccess(id, .sites)
            installs.addAccessSite(id, "github.com")
            #expect(rows(installs).map(\.debugTitle) == ["Site access", "github.com"])
            #expect(rows(installs)[0].control.subviews.contains { $0 is PillButton })
        }
    }

    /// Taking an excluded site away takes the entry that covers it, as taking back an allowed site covers its
    /// subdomains: the address menu's toggle on music.youtube.com works when youtube.com is the entry.
    @Test func removingACoveringEntryClearsTheSite() async throws {
        try await withInstalls { installs in
            installs.setSiteAccess(id, .all)
            installs.addExcludedSite(id, "youtube.com")
            // Adding the site a cover already covers changes nothing.
            installs.addExcludedSite(id, "music.youtube.com")
            #expect(installs.excludedSites(id) == ["youtube.com"])
            installs.removeExcludedSite(id, "music.youtube.com")
            #expect(installs.excludedSites(id).isEmpty)
        }
    }

    /// The sites the high-energy notice turned it off on are the same list: shown and removed with the Excluded sites,
    /// and the notice adds to it. On Specific Sites has no such list, so there the notice turns it off as before.
    @Test func theEnergyNoticesSitesAreTheExcludedSites() async throws {
        try await withInstalls { installs in
            installs.setSiteAccess(id, .all)
            installs.setOff(id, on: "busy.example", true)
            #expect(installs.excludedSites(id) == ["busy.example"])
            installs.removeExcludedSite(id, "busy.example")
            #expect(installs.excludedSites(id).isEmpty && installs.offSites(id).isEmpty)
            installs.turnOff(id, on: "busy.example")
            #expect(installs.state(id)?.excludedSites == ["busy.example"] && installs.offSites(id).isEmpty)
            installs.chooseSiteAccess(id, .sites)
            installs.turnOff(id, on: "other.example")
            #expect(installs.offSites(id) == ["other.example"])
        }
    }

    /// Another profile that gets the extension keeps its exclusions, as it keeps where the extension may run: they're
    /// answers about the extension, not places the other profile has been.
    @Test func anotherProfileKeepsTheExclusions() {
        let there = ExtensionInstalls.State(grantedPermissions: ["storage"], grantedMatchPatterns: ["<all_urls>"],
                                            siteAccess: .all, excludedSites: ["youtube.com"])
        let here = there.carried(enabled: true)
        #expect(here.excludedSites == ["youtube.com"])
        #expect(here.siteAccess == .all)
    }

    /// Whether WebKit grants a URL, explicitly or because a broader granted pattern covers it: what `permissionStatus`
    /// reports for a page under `<all_urls>`.
    private static func isGranted(_ status: WKWebExtensionContext.PermissionStatus) -> Bool {
        status == .grantedExplicitly || status == .grantedImplicitly
    }

    /// An extension as the tests' probe: it asks for every site, so nothing else narrows it.
    private static func context() async throws -> WKWebExtensionContext {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"manifest_version":3,"name":"Probe","version":"1.0","host_permissions":["<all_urls>"]}"#.utf8)
            .write(to: folder.appendingPathComponent("manifest.json"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        return WKWebExtensionContext(for: ext)
    }
}

/// Allow in private windows (#353): off until you turn it on, kept with the profile's other answers about the
/// extension, asked again in another profile, and gone when the extension is.
@MainActor
struct PrivateWindowAccessTests {
    private let id = "private-access-settings-test"

    private func withInstalls(_ body: (ExtensionInstalls) throws -> Void) rethrows {
        let library = Library.shared
        let info = library.addProfile(name: "Private access test")
        let installs = Profiles.shared.profile(info.id).installs
        defer {
            installs.remove(id)
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        installs.save(ExtensionInstalls.State(grantedPermissions: [], grantedMatchPatterns: ["<all_urls>"]), for: id)
        try body(installs)
    }

    @Test func onlyAnAllowedExtensionSeesPrivateWindows() {
        #expect(PrivateAccess.sees(isPrivate: false, allowed: false))
        #expect(PrivateAccess.sees(isPrivate: false, allowed: true))
        #expect(PrivateAccess.sees(isPrivate: true, allowed: true))
        #expect(!PrivateAccess.sees(isPrivate: true, allowed: false))
    }

    @Test func aRecordFromBeforeIsOff() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-private-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"enabled":true,"grantedPermissions":["tabs"]}"#.utf8).write(to: file)
        #expect(try #require(ExtensionStore.read(ExtensionInstalls.State.self, from: file)).allowsPrivate == nil)
        ExtensionStore.write(ExtensionInstalls.State(allowsPrivate: true), keys: ExtensionInstalls.State.keys, to: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file)?.allowsPrivate == true)
        ExtensionStore.remove(keys: ExtensionInstalls.State.keys, from: file)
        #expect(ExtensionStore.read(ExtensionInstalls.State.self, from: file) == nil)
    }

    @Test func anotherProfileAsksAgain() {
        let there = ExtensionInstalls.State(grantedPermissions: ["tabs"], grantedMatchPatterns: ["<all_urls>"], allowsPrivate: true)
        #expect(there.carried(enabled: true).allowsPrivate == nil)
    }

    @Test func theSwitchIsOffAtFirstAndKeepsItsChoice() throws {
        try withInstalls { installs in
            let row = ExtensionPrivateRow.make(id: id, name: "Test", installs: installs)
            let toggle = try #require(row.control as? Toggle)
            #expect(!toggle.isOn)
            #expect(!installs.allowsPrivate(id))
            toggle.onChange?(true)
            #expect(installs.allowsPrivate(id))
            #expect(installs.state(id)?.allowsPrivate == true)
            #expect(try #require(ExtensionPrivateRow.make(id: id, name: "Test", installs: installs).control as? Toggle).isOn)
            toggle.onChange?(false)
            #expect(!installs.allowsPrivate(id))
            #expect(installs.state(id)?.allowsPrivate == nil)
        }
    }

    @Test func removingTheExtensionForgetsIt() throws {
        try withInstalls { installs in
            installs.setAllowsPrivate(id, true)
            installs.remove(id)
            #expect(!installs.allowsPrivate(id))
            installs.save(ExtensionInstalls.State(), for: id)
            #expect(!installs.allowsPrivate(id))
        }
    }
}

/// What the person granted an extension later (an optional permission, an optional site) stays through an update
/// while the new version still declares it, and through a relaunch after, as in Chrome (#484).
@MainActor
@Suite(.serialized)
struct ExtensionUpdateGrantsTests {
    /// Packages in a temporary folder and a profile no list knows, so nothing lands in the person's own.
    fileprivate final class Workspace {
        let folder: URL
        let profile = Profile(id: UUID())

        init() async throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-update-grants-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("Extensions"), withIntermediateDirectories: true)
            ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
            ExtensionStore.forgetWhatWasRead()
            // The profile's own start reads it later; done before the test ends with it.
            while !profile.extensions.finishedLoading { await Task.yield() }
        }

        func cleanUp() {
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }
    }

    private static let nativeMessaging = WKWebExtension.Permission.nativeMessaging.rawValue

    fileprivate static func manifest(_ gecko: String, _ version: String, permissions: [String] = ["storage"],
                                 optional: [String] = ["nativeMessaging"], hosts: [String] = ["https://a.example/*"],
                                 optionalHosts: [String] = ["https://later.example/*"]) -> [String: Any] {
        XPIArchive.manifest(gecko, version, ["manifest_version": 3, "permissions": permissions, "optional_permissions": optional,
                                             "host_permissions": hosts, "optional_host_permissions": optionalHosts])
    }

    /// Installs through the store's own two steps, as the install sheet does.
    @discardableResult
    fileprivate static func install(_ manifest: [String: Any], files: [String: Data] = [:], fromFile: Bool = false, in profile: Profile) async throws -> String {
        guard case .success(var prepared) = await ExtensionStore.prepareInstallXPI(data: try XPIArchive.xpi(manifest, files: files)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        prepared.fromFile = fromFile
        guard case .success = await ExtensionStore.finishInstall(prepared, in: profile) else { throw CocoaError(.fileWriteUnknown) }
        // No list knows the profile, so the install's own reload doesn't reach it.
        await relaunch(prepared.id, in: profile)
        return prepared.id
    }

    /// What allowing native messaging records (the more-access sheet), with an optional site it asked for.
    private static func grantOptional(_ id: String, in profile: Profile) {
        profile.installs.update(id) {
            $0.grantedPermissions = (($0.grantedPermissions ?? []) + [nativeMessaging]).sorted()
            $0.requestedMatchPatterns = ["https://later.example/*"]
        }
    }

    /// A new version stored beside the current one, as a store download is.
    private static func stage(_ manifest: [String: Any], version: String, for id: String) throws {
        let folder = ExtensionStore.folder(for: id).appendingPathComponent("versions/\(version)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XPIArchive.json(manifest).write(to: folder.appendingPathComponent("manifest.json"))
        ExtensionStore.forgetWhatWasRead()
    }

    /// What a relaunch does: the extension is read again from its record.
    private static func relaunch(_ id: String, in profile: Profile) async {
        profile.extensions.unload(id)
        #expect(await profile.extensions.load(id) != nil)
    }

    private static func keepsOptional(_ id: String, in profile: Profile) {
        #expect(profile.extensions.allowsNativeHosts(id))
        #expect(profile.installs.state(id)?.grantedPermissions?.contains(nativeMessaging) == true)
        #expect(profile.installs.state(id)?.requestedMatchPatterns == ["https://later.example/*"])
    }

    @Test func aHeldBackUpdateKeepsGrantedOptionalPermissions() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let id = try await Self.install(Self.manifest("held@example.com", "1.0"), in: work.profile)
        Self.grantOptional(id, in: work.profile)
        #expect(work.profile.extensions.allowsNativeHosts(id))

        try Self.stage(Self.manifest("held@example.com", "2.0", permissions: ["storage", "tabs"]), version: "2.0", for: id)
        ExtensionStore.update(id) { $0.pendingVersion = "2.0" }
        await ExtensionStore.approvePendingUpdate(id, in: [work.profile])
        #expect(ExtensionStore.package(id)?.version == "2.0")
        // What the update asked for was approved with it.
        #expect(work.profile.installs.state(id)?.grantedPermissions?.contains("tabs") == true)
        Self.keepsOptional(id, in: work.profile)
        await Self.relaunch(id, in: work.profile)
        Self.keepsOptional(id, in: work.profile)
    }

    @Test func aSilentUpdateKeepsGrantedOptionalPermissions() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let id = try await Self.install(Self.manifest("silent@example.com", "1.0"), in: work.profile)
        Self.grantOptional(id, in: work.profile)

        try Self.stage(Self.manifest("silent@example.com", "1.1"), version: "1.1", for: id)
        #expect(await ExtensionStore.switchVersion(of: id, to: "1.1", in: [work.profile]))
        Self.keepsOptional(id, in: work.profile)
        await Self.relaunch(id, in: work.profile)
        Self.keepsOptional(id, in: work.profile)
    }

    @Test func installingOverAnInstallKeepsGrantedOptionalPermissions() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let id = try await Self.install(Self.manifest("again@example.com", "1.0"), in: work.profile)
        Self.grantOptional(id, in: work.profile)

        try await Self.install(Self.manifest("again@example.com", "2.0"), in: work.profile)
        Self.keepsOptional(id, in: work.profile)
        await Self.relaunch(id, in: work.profile)
        Self.keepsOptional(id, in: work.profile)
    }

    /// A rebuilt file can keep its version: it's allowed what its sheet showed.
    @Test func aRebuiltFileOfTheSameVersionIsAllowedWhatItAsksForNow() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let id = try await Self.install(Self.manifest("rebuilt@example.com", "1.0"), fromFile: true, in: work.profile)
        #expect(!work.profile.installs.approves("history", for: id))
        try await Self.install(Self.manifest("rebuilt@example.com", "1.0", permissions: ["storage", "history"]), fromFile: true, in: work.profile)
        #expect(work.profile.installs.approves("history", for: id))
        #expect(work.profile.installs.state(id)?.grantedPermissions?.contains("history") == true)
    }

    @Test func aRebuiltFileOfTheSameVersionRunsItsNewFiles() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let manifest = Self.manifest("files@example.com", "1.0")
        let id = try await Self.install(manifest, files: ["content.js": Data("old();".utf8)], fromFile: true, in: work.profile)
        let script = try #require(work.profile.installs.overlayDirectory(for: id)).appendingPathComponent("content.js")
        #expect(try String(contentsOf: script, encoding: .utf8) == "old();")
        try await Self.install(manifest, files: ["content.js": Data("new();".utf8)], fromFile: true, in: work.profile)
        #expect(try String(contentsOf: script, encoding: .utf8) == "new();")
    }

    @Test func whatTheNewVersionNoLongerDeclaresIsDropped() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let id = try await Self.install(Self.manifest("dropped@example.com", "1.0", hosts: ["https://a.example/*", "https://b.example/*"]),
                                        in: work.profile)
        Self.grantOptional(id, in: work.profile)

        try Self.stage(Self.manifest("dropped@example.com", "1.1", optional: [], optionalHosts: []), version: "1.1", for: id)
        #expect(await ExtensionStore.switchVersion(of: id, to: "1.1", in: [work.profile]))
        let state = try #require(work.profile.installs.state(id))
        #expect(!work.profile.extensions.allowsNativeHosts(id))
        #expect(state.grantedPermissions?.contains(Self.nativeMessaging) == false)
        #expect(state.grantedPermissions?.contains("storage") == true)
        #expect(state.grantedMatchPatterns == ["https://a.example/*"])
        #expect(state.requestedMatchPatterns == nil)
    }

    /// A site stays while a declared pattern covers it, the way WebKit matches one pattern against another.
    @Test func aSiteStaysWhileADeclaredPatternCoversIt() throws {
        let all = try WKWebExtension.MatchPattern(string: "<all_urls>"), one = try WKWebExtension.MatchPattern(string: "https://one.example/*")
        let state = ExtensionInstalls.State(grantedPermissions: ["storage"], grantedMatchPatterns: ["https://one.example/*"],
                                            requestedMatchPatterns: ["<all_urls>"])
        // Every site covers one; one site doesn't cover every site.
        #expect(ExtensionHost.boundedGrants(state, declared: ["storage"], patterns: [all]) == nil)
        let underOne = try #require(ExtensionHost.boundedGrants(state, declared: ["storage"], patterns: [one]))
        #expect(underOne.grantedMatchPatterns == ["https://one.example/*"] && underOne.requestedMatchPatterns == nil)
        #expect(underOne.grantedPermissions == ["storage"])
    }

    /// Permissions WebKit doesn't know and Zigzag answers for: held once allowed, over a relaunch too, until they're
    /// given up. A listener added before that hears from then on.
    @Test func anOptionalPermissionZigzagAnswersForIsKeptOnceAllowed() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        var manifest = Self.manifest("optional@example.com", "1.0", optional: ["idle", "history"])
        manifest["background"] = ["scripts": ["background.js"]]
        let script = "chrome.idle.onStateChanged.addListener(() => {});"
        let id = try await Self.install(manifest, files: ["background.js": Data(script.utf8)], in: work.profile)
        let host = work.profile.extensions
        try await #require(host.context(for: id)).loadBackgroundContent()
        for _ in 0..<200 where !host.bridge.debugAsked("idle.onStateChanged", by: id) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(host.bridge.debugAsked("idle.onStateChanged", by: id))
        #expect(!host.bridge.isListened("idle.onStateChanged", by: id))
        #expect(host.heldPermissions(["idle", "history"], by: id).isEmpty)

        // One Chrome grants quietly needs no sheet; history does, and only after a use of the extension.
        #expect(await host.askForPermissions(["idle"], for: id))
        #expect(!(await host.askForPermissions(["history"], for: id)))
        #expect(!(await host.askForPermissions(["bookmarks"], for: id)))
        #expect(host.heldPermissions(["idle", "history"], by: id) == ["idle"])
        #expect(host.bridge.isListened("idle.onStateChanged", by: id))
        await Self.relaunch(id, in: work.profile)
        #expect(host.heldPermissions(["idle"], by: id) == ["idle"])

        #expect(host.forgetPermissions(["idle"], of: id))
        #expect(!host.forgetPermissions(["storage"], of: id))
        #expect(host.heldPermissions(["idle"], by: id).isEmpty)
        #expect(!host.bridge.isListened("idle.onStateChanged", by: id))
        await Self.relaunch(id, in: work.profile)
        #expect(host.heldPermissions(["idle"], by: id).isEmpty)
    }

    @Test func uninstallingForgetsEveryGrant() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let id = try await Self.install(Self.manifest("gone@example.com", "1.0"), in: work.profile)
        Self.grantOptional(id, in: work.profile)
        ExtensionStore.uninstall(id, from: work.profile)
        try await Self.install(Self.manifest("gone@example.com", "1.0"), in: work.profile)
        #expect(!work.profile.extensions.allowsNativeHosts(id))
        #expect(work.profile.installs.state(id)?.requestedMatchPatterns == nil)
    }
}

/// A profile removed or freed while its extensions are still starting: what was waiting stops, and nothing reads
/// the profile after it's gone.
@MainActor
@Suite(.serialized)
struct ExtensionHostLifetimeTests {
    /// Another profile with the workspace's extension on record, its extensions not started yet.
    private static func profile(having id: String, from work: ExtensionUpdateGrantsTests.Workspace) throws -> Profile {
        let profile = Profile(id: UUID())
        profile.installs.save(try #require(work.profile.installs.state(id)), for: id)
        return profile
    }

    private static func settle() async throws {
        for _ in 0..<20 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test func aProfileFreedAsItsExtensionsStartIsLeftAlone() async throws {
        var profile: Profile? = Profile(id: UUID())
        let folder = try #require(profile).folder
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = try #require(profile).extensions
        profile = nil
        try await Self.settle()
        #expect(host.contexts.isEmpty)
    }

    @Test func aProfileFreedWhileAnExtensionLoadsIsLeftAlone() async throws {
        let work = try await ExtensionUpdateGrantsTests.Workspace()
        defer { work.cleanUp() }
        let id = try await ExtensionUpdateGrantsTests.install(ExtensionUpdateGrantsTests.manifest("freed@example.com", "1.0"), in: work.profile)
        var profile: Profile? = try Self.profile(having: id, from: work)
        let folder = try #require(profile).folder
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = try #require(profile).extensions
        await Task.yield()
        profile = nil
        try await Self.settle()
        #expect(host.context(for: id) == nil)
    }

    @Test func aRemovedProfileLoadsNothingMore() async throws {
        let work = try await ExtensionUpdateGrantsTests.Workspace()
        defer { work.cleanUp() }
        let id = try await ExtensionUpdateGrantsTests.install(ExtensionUpdateGrantsTests.manifest("removed@example.com", "1.0"), in: work.profile)
        let profile = try Self.profile(having: id, from: work)
        defer { try? FileManager.default.removeItem(at: profile.folder) }
        let host = profile.extensions
        await host.shutDown()
        try await Self.settle()
        #expect(host.contexts.isEmpty)
        #expect(await host.load(id) == nil)
    }

    /// A click on a page after the profile is freed: the host's click watcher still runs and must not read it.
    @Test func aClickAfterTheProfileIsFreedIsLeftAlone() throws {
        var profile: Profile? = Profile(id: UUID())
        let folder = try #require(profile).folder
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = try #require(profile).extensions
        weak var freed = profile
        profile = nil
        #expect(freed == nil)
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        content.addSubview(WKWebView(frame: NSRect(x: 300, y: 0, width: 500, height: 500)))
        window.contentView = content
        let watch = try #require(content.superview?.gestureRecognizers.compactMap { $0 as? TouchWatch }.first)
        watch.touchDown(at: NSPoint(x: 500, y: 250))
        #expect(host.profile == nil && host.installs.profileID == host.profileID)
        window.close()
    }
}

/// A site an extension declared and can't reach under On Specific Sites (#688): Settings lists it as wanted with
/// Allow, which grants exactly the declared pattern; its menu says it wants access; a refused background request is
/// logged and asks nothing.
@MainActor
struct DeclaredSiteAccessTests {
    private let id = "declared-site-access-test"

    private func withProfile(_ body: (Profile) async throws -> Void) async rethrows {
        let library = Library.shared
        let info = library.addProfile(name: "Declared site access test")
        let profile = Profiles.shared.profile(info.id)
        defer {
            profile.installs.remove(id)
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        profile.installs.save(ExtensionInstalls.State(grantedPermissions: [], grantedMatchPatterns: declared), for: id)
        try await body(profile)
    }

    // Property Mate's five sites (#688).
    private let declared = ["https://www.realestate.com.au/*", "https://suggest.realestate.com.au/*", "https://www.domain.com.au/*",
                            "https://www.property.com.au/*", "https://*.supabase.co/*"]
    private let wanted = "property.com.au"

    private func rows(_ installs: ExtensionInstalls) -> [FormRow] {
        ExtensionSiteAccessRows.make(id: id, name: "Property Mate", installs: installs, declared: declared, add: { _ in }, changed: { _ in })
    }

    private var click: NSEvent {
        NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// An extension declaring the five sites above.
    private static func context() async throws -> WKWebExtensionContext {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest = #"{"manifest_version":3,"name":"Probe","version":"1.0","host_permissions":["# +
            #""https://www.realestate.com.au/*","https://suggest.realestate.com.au/*","https://www.domain.com.au/*","# +
            #""https://www.property.com.au/*","https://*.supabase.co/*"]}"#
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        return WKWebExtensionContext(for: ext)
    }

    private func matchPatterns(_ patterns: [String]) -> [WKWebExtension.MatchPattern] {
        patterns.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
    }

    /// Under On Specific Sites with nothing listed, every declared site is wanted, each with Allow, and the note says
    /// it runs nowhere until one is allowed or added.
    @Test func settingsShowWantedSitesWithAllow() async throws {
        try await withProfile { profile in
            let installs = profile.installs
            installs.chooseSiteAccess(id, .sites)
            let shown = rows(installs)
            #expect(shown.map(\.debugTitle) == ["Site access", "Wanted by this extension", "domain.com.au", "property.com.au",
                                                "realestate.com.au", "suggest.realestate.com.au", "supabase.co"])
            #expect(!shown[0].detailText.isEmpty)
            let row = try #require(shown.first { $0.debugTitle == wanted })
            #expect((row.control as? PillButton)?.title == "Allow")
        }
    }

    /// Allow grants exactly the pattern it declared, not the whole site: the row moves to the allowed list with its ×,
    /// and a subdomain the pattern doesn't name stays out.
    @Test func allowGrantsExactlyTheDeclaredPattern() async throws {
        let context = try await Self.context()
        try await withProfile { profile in
            let installs = profile.installs
            installs.chooseSiteAccess(id, .sites)
            let allow = try #require(rows(installs).first { $0.debugTitle == wanted }?.control as? PillButton)
            allow.onClick?(click)
            #expect(installs.allowedPatterns(id) == ["https://www.property.com.au/*"])
            #expect(installs.accessSites(id).isEmpty)
            let after = rows(installs)
            let titles = after.map(\.debugTitle)
            let heading = try #require(titles.firstIndex(of: "Wanted by this extension"))
            #expect(titles.firstIndex(of: wanted) == 1 && heading == 2)
            #expect(after[1].control is IconButton)
            ExtensionHost.applySiteAccess(.sites, approved: Array(context.webExtension.allRequestedMatchPatterns), sites: [],
                                          requested: matchPatterns(installs.allowedPatterns(id)), offSites: [], approvesActiveTab: false, to: context)
            #expect(context.hasAccess(to: try #require(URL(string: "https://www.property.com.au/nsw/uki-2484/"))))
            #expect(!context.hasAccess(to: try #require(URL(string: "https://api.property.com.au/"))))
            #expect(!context.hasAccess(to: try #require(URL(string: "http://www.property.com.au/"))))
        }
    }

    /// The allowed site's × takes the pattern back, and the site is wanted again.
    @Test func removingAnAllowedSiteMakesItWantedAgain() async throws {
        try await withProfile { profile in
            let installs = profile.installs
            installs.chooseSiteAccess(id, .sites)
            installs.allowPatterns(id, ["https://www.property.com.au/*"])
            let remove = try #require(rows(installs)[1].control as? IconButton)
            remove.onClick?(click)
            #expect(installs.allowedPatterns(id).isEmpty)
            #expect(installs.state(id)?.requestedMatchPatterns == nil)
            #expect(installs.wantedSites(id, declared: declared).map(\.name).contains(wanted))
        }
    }

    /// What a listed site or an allowed pattern covers isn't wanted; a pattern another wanted one covers is listed
    /// once, under the wider one; every-site patterns and sites where it's off name nothing.
    @Test func wantedSitesLeaveOutWhatItHolds() {
        let wanted = ExtensionInstalls.wantedSites(declared: declared, sites: ["realestate.com.au"],
                                                   allowed: ["https://www.domain.com.au/*"], off: ["supabase.co"])
        #expect(wanted == [ExtensionInstalls.WantedSite(name: "property.com.au", patterns: ["https://www.property.com.au/*"])])
        #expect(ExtensionInstalls.wantedSites(declared: ["*://*.foo.com/*", "https://api.foo.com/*"], sites: [], allowed: [])
                == [ExtensionInstalls.WantedSite(name: "foo.com", patterns: ["*://*.foo.com/*"])])
        #expect(ExtensionInstalls.wantedSites(declared: ["<all_urls>", "*://*/*", "file:///*"], sites: [], allowed: []).isEmpty)
        #expect(ExtensionInstalls.siteName(of: "https://www.property.com.au/*") == "property.com.au")
        #expect(ExtensionInstalls.siteName(of: "*://*.supabase.co/*") == "supabase.co")
    }

    /// Only On Specific Sites has wanted sites: On All Sites holds what it declared, On Click waits for a click.
    @Test func onlySpecificSitesWantsSites() async throws {
        try await withProfile { profile in
            let installs = profile.installs
            #expect(installs.wantedSites(id, declared: declared).isEmpty)
            installs.chooseSiteAccess(id, .click)
            #expect(installs.wantedSites(id, declared: declared).isEmpty)
            installs.chooseSiteAccess(id, .sites)
            #expect(installs.wantedSites(id, declared: declared).count == 5)
        }
    }

    /// Its menu says what it wants, by name for one site and by count for more, and has nothing to say when it wants
    /// none.
    @Test func theMenuSaysItWantsAccess() async throws {
        let context = try await Self.context()
        try await withProfile { profile in
            let installs = profile.installs
            let id = context.uniqueIdentifier
            installs.save(ExtensionInstalls.State(grantedPermissions: [], grantedMatchPatterns: declared), for: id)
            defer { installs.remove(id) }
            #expect(BrowserWindowController.wantsAccessItem(for: context, profile: profile, over: NSView()) == nil)
            installs.chooseSiteAccess(id, .sites)
            #expect(BrowserWindowController.wantsAccessItem(for: context, profile: profile, over: NSView())?.title == "Wants Access to 5 Sites…")
            installs.setSiteAccess(id, .sites, sites: ["realestate.com.au", "suggest.realestate.com.au", "domain.com.au", "supabase.co"])
            #expect(BrowserWindowController.wantsAccessItem(for: context, profile: profile, over: NSView())?.title == "Wants Access to property.com.au…")
            installs.allowPatterns(id, ["https://www.property.com.au/*"])
            #expect(BrowserWindowController.wantsAccessItem(for: context, profile: profile, over: NSView()) == nil)
        }
    }

    /// A background request refused for a declared site is logged once a site, grants nothing and shows no sheet; one
    /// for a site it never declared isn't logged.
    @Test func aRefusedRequestIsLoggedAndAsksNothing() async throws {
        let context = try await Self.context()
        try await withProfile { profile in
            let url = try #require(URL(string: "https://www.property.com.au/nsw/uki-2484/"))
            #expect(profile.extensions.noteRefused(url, of: context))
            #expect(!profile.extensions.noteRefused(url, of: context))
            #expect(!profile.extensions.noteRefused(try #require(URL(string: "https://elsewhere.example/")), of: context))
            #expect(!ExtensionSheet.isShowing)
            #expect(!context.hasAccess(to: url))
            #expect(profile.installs.allowedPatterns(context.uniqueIdentifier).isEmpty)
        }
    }

    /// Granted fewer patterns than declared: the shortfall names exactly the ones no granted pattern covers, sorted.
    @Test func theShortfallNamesTheMissingPatterns() throws {
        let all = Set(matchPatterns(declared))
        let held = Set(matchPatterns(declared.filter { !$0.contains("property.com.au") }))
        let gap = try #require(ExtensionHost.shortfall(declared: all, granted: held))
        #expect(gap.missing == ["https://www.property.com.au/*"])
        #expect(gap.held == 4 && gap.asked == 5)
        #expect(ExtensionHost.shortfall(declared: all, granted: all) == nil)
        // A site list's wider patterns cover what it declared.
        let listed = Set(["realestate.com.au", "domain.com.au", "property.com.au", "supabase.co"].flatMap(ExtensionHost.patterns(for:)))
        #expect(ExtensionHost.shortfall(declared: all, granted: listed) == nil)
    }
}

/// A removed profile's extensions let go of everything (#694): the host, its bridge and every namespace are freed once
/// it's shut down, and what arrives late (a download, a history visit, a click) finds nothing to do.
extension ExtensionHostLifetimeTests {
    private final class Weak {
        weak var value: AnyObject?
        init(_ value: AnyObject) { self.value = value }
    }

    private func makeExtension() async throws -> (WKWebExtensionContext, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("host-lifetime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest = """
        {"manifest_version":3,"name":"Lifetime","version":"1.0","action":{"default_popup":"popup.html"},
         "background":{"service_worker":"background.js"},"permissions":["downloads","history","idle"]}
        """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("self.addEventListener('install', () => {});".utf8).write(to: folder.appendingPathComponent("background.js"))
        try Data("<!doctype html><p>Popup</p>".utf8).write(to: folder.appendingPathComponent("popup.html"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        context.uniqueIdentifier = "host-lifetime-\(UUID().uuidString.prefix(6))"
        return (context, folder)
    }

    private func download(_ name: String, in profile: UUID) -> DownloadItem {
        let item = DownloadItem(filename: name, sourceURL: nil, isPrivate: false, profile: profile)
        DownloadManager.shared.debugSetDestination(FileManager.default.temporaryDirectory.appendingPathComponent(name), of: item)
        DownloadManager.shared.debugSetState(.finished, of: item)
        return item
    }

    /// True once `check` holds, given a moment for work already under way to finish.
    private func eventually(_ check: () -> Bool) async -> Bool {
        for _ in 0..<150 {
            if check() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return check()
    }

    @Test func aRemovedProfilesExtensionsAreFreed() async throws {
        let info = Library.shared.addProfile(name: "Host lifetime test")
        let (context, folder) = try await makeExtension()
        defer { try? FileManager.default.removeItem(at: folder) }
        var refs: [Weak] = []
        var visit: ((URL) -> Void)?
        var removeVisit: (([URL]?) -> Void)?
        let history: HistoryStore
        do {
            let profile = Profiles.shared.profile(info.id)
            let host = profile.extensions
            try host.debugAdopt(context)
            // Its background and popup run, and every namespace watches as if listened to.
            try? await context.loadBackgroundContent()
            _ = context.action(for: nil)?.popupWebView
            host.bridge.debugStartEvents()
            history = profile.history
            visit = history.onVisit
            removeVisit = history.onRemove
            let theirs = download("host-lifetime-before.bin", in: info.id)
            DownloadManager.shared.debugAdd(theirs)
            DownloadManager.shared.debugRemove(theirs)
            refs = [Weak(host), Weak(host.bridge), Weak(host.storms), Weak(host.oldTwitterSolver)] + host.bridge.debugNamespaces.map { Weak($0) }
        }
        #expect(visit != nil)
        #expect(await Profiles.shared.remove(info.id))
        #expect(history.onVisit == nil && history.onRemove == nil)
        #expect(await eventually { refs.allSatisfy { $0.value == nil } })
        #expect(refs.filter { $0.value != nil }.map { String(describing: type(of: $0.value!)) } == [])

        // Late callbacks: a download changing, a visit recorded, a click on a page.
        let late = download("host-lifetime-after.bin", in: info.id)
        DownloadManager.shared.debugAdd(late)
        DownloadManager.shared.debugRemove(late)
        visit?(URL(string: "https://example.com/")!)
        removeVisit?(nil)
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        content.addSubview(WKWebView(frame: NSRect(x: 300, y: 0, width: 500, height: 500)))
        window.contentView = content
        if let watch = content.superview?.gestureRecognizers.compactMap({ $0 as? TouchWatch }).first {
            watch.touchDown(at: NSPoint(x: 500, y: 250))
        }
        window.close()
    }

    /// Shut down but still held (a page's handler, a watcher): every call says the profile is gone, nothing crashes.
    @Test func aShutDownBridgeAnswersNothing() async throws {
        var profile: Profile? = Profile(id: UUID())
        let folder = try #require(profile).folder
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = try #require(profile).extensions
        let bridge = host.bridge
        bridge.debugStartEvents()
        let namespaces = bridge.debugNamespaces
        await host.shutDown()
        profile = nil
        #expect(bridge.host == nil)
        for namespace in namespaces {
            #expect(namespace.host == nil)
            await #expect(throws: (any Error).self) { try await namespace.call("get", args: [], extensionID: "gone") }
            namespace.startEvents()
            namespace.release("gone")
        }
        bridge.emit("history.onVisited", [])
        #expect(!bridge.isListened("history.onVisited"))
    }
}
