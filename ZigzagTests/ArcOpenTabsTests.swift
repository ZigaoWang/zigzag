import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Each of Arc's spaces' open tabs (its unpinned container, Today) come over in Arc's order as tabs that wait to
/// load, split views side by side; pinned pages stay pins and archived tabs stay behind (#210).
@MainActor struct ArcOpenTabsTests {
    private func tab(_ id: String, _ url: String, title: String? = nil, saved: String? = nil, parent: String? = nil) -> [String: Any] {
        var tab: [String: Any] = ["savedURL": url]
        if let saved { tab["savedTitle"] = saved }
        var node: [String: Any] = ["id": id, "data": ["tab": tab], "childrenIds": [String]()]
        if let title { node["title"] = title }
        if let parent { node["parentID"] = parent }
        return node
    }

    /// Two spaces, each with pins and open tabs: one with a split view, a renamed tab, a file that isn't on the web,
    /// pages in a list, and a closed tab that names the container without being in its list.
    private func sidebar(wrapped: Bool = false) throws -> Data {
        let items: [[String: Any]] = [
            ["id": "pinA", "childrenIds": ["p1"], "data": ["itemContainer": [:]]],
            tab("p1", "https://example.com/pinned"),
            ["id": "openA", "childrenIds": ["o1", "split", "o2", "file", "folder"], "data": ["itemContainer": [:]]],
            tab("o1", "https://example.com/1", saved: "One"),
            ["id": "split", "data": ["splitView": [:]], "childrenIds": ["s1", "s2"]],
            tab("s1", "https://example.com/left", saved: "Left"),
            tab("s2", "https://example.com/right", saved: "Right"),
            tab("o2", "https://example.com/2", title: "Mine", saved: "Two"),
            tab("file", "file:///Users/someone/notes.txt"),
            ["id": "folder", "data": ["list": [:]], "childrenIds": ["f1"]],
            tab("f1", "https://example.com/inside"),
            // Names the container but isn't in its list: closed since, left behind.
            tab("late", "https://example.com/late", parent: "openA"),
            ["id": "pinB", "childrenIds": [String](), "data": ["itemContainer": [:]]],
            ["id": "openB", "childrenIds": ["b1"], "data": ["itemContainer": [:]]],
            tab("b1", "https://example.org/b"),
            // Archived: under no container Arc still shows.
            tab("old", "https://example.com/archived", parent: "gone"),
        ]
        func space(_ id: String, _ title: String, _ pinned: String, _ open: String) -> [String: Any] {
            let ids: [Any] = wrapped ? [["unpinned": ["_0": [:]]], open, ["pinned": ["_0": [:]]], pinned] : ["unpinned", open, "pinned", pinned]
            return ["id": id, "title": title, "containerIDs": ids]
        }
        let spaces: [Any] = ["a", space("a", "Home", "pinA", "openA"), "b", space("b", "Work", "pinB", "openB")]
        let list: [Any] = wrapped ? items.flatMap { [$0["id"]!, ["value": $0]] } : items
        let root: [String: Any] = ["sidebar": ["containers": [["global": [:]], ["spaces": spaces, "items": list]]]]
        return try JSONSerialization.data(withJSONObject: root)
    }

    @Test func openTabsInArcsOrder() throws {
        for wrapped in [false, true] {
            let parsed = try ArcImporter.readSidebar(sidebar(wrapped: wrapped))
            #expect(parsed.spaces.map(\.name) == ["Home", "Work"])
            // Pinned pages stay pins, never open tabs too.
            #expect(parsed.spaces[0].bookmarks.map(\.url.lastPathComponent) == ["pinned"])
            let home = parsed.openTabs[parsed.spaces[0].id] ?? []
            #expect(home.map { $0.pages.map(\.url.lastPathComponent) } == [["1"], ["left", "right"], ["2"], ["inside"]])
            #expect(home.first?.pages.first?.title == "One")
            #expect(home.first?.pages.first?.customTitle == nil)
            // A tab renamed in Arc keeps its name, over the page's own title.
            #expect(home.count > 2 && home[2].pages[0].title == "Two" && home[2].pages[0].customTitle == "Mine")
            #expect(parsed.openTabs[parsed.spaces[1].id]?.map { $0.pages.map { $0.url.host() } } == [["example.org"]])
            // Archived tabs and files on the Mac don't come over.
            let all = parsed.openTabs.values.flatMap { $0.flatMap(\.pages) }.map(\.url.absoluteString)
            #expect(!all.contains { $0.contains("archived") || $0.hasPrefix("file:") })
        }
    }

    /// The sidebar's three parts come over only as chosen: Spaces and Pinned Tabs, Bookmarks (Arc's Favorites) and
    /// Open Tabs, every combination of them.
    @Test func eachChoiceBringsOnlyItsOwnPart() throws {
        var root = try #require(JSONSerialization.jsonObject(with: sidebar()) as? [String: Any])
        var sidebarRoot = try #require(root["sidebar"] as? [String: Any])
        var containers = try #require(sidebarRoot["containers"] as? [[String: Any]])
        var items = try #require(containers[1]["items"] as? [Any])
        items += [["id": "top", "childrenIds": ["fav"], "data": ["itemContainer": [:]]], tab("fav", "https://example.com/favorite")]
        containers[1]["items"] = items
        containers[1]["topAppsContainerIDs"] = ["top"]
        sidebarRoot["containers"] = containers
        root["sidebar"] = sidebarRoot
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root))
        #expect(parsed.favorites.map(\.url.lastPathComponent) == ["favorite"])

        let options: [ImportCoordinator.Choice] = [.tabs, .bookmarks, .openTabs]
        for mask in 0..<8 {
            var choice: ImportCoordinator.Choice = [.passwords, .history]
            for (bit, option) in options.enumerated() where mask & (1 << bit) != 0 { choice.insert(option) }
            let parts = ArcImporter.Parts(choice)
            #expect(parts.contains(.spaces) == choice.contains(.tabs))
            #expect(parts.contains(.favorites) == choice.contains(.bookmarks))
            #expect(parts.contains(.openTabs) == choice.contains(.openTabs))
            let plan = ArcImporter.plan(parsed, parts: parts, existing: [])
            #expect(plan.spaces.isEmpty != choice.contains(.tabs), "spaces for \(mask)")
            #expect(plan.favorites.isEmpty != choice.contains(.bookmarks), "favorites for \(mask)")
            #expect(plan.openTabs.isEmpty != choice.contains(.openTabs), "open tabs for \(mask)")
            for (space, tabs) in plan.openTabs {
                #expect(!tabs.isEmpty)
                // With the spaces, each into its own; without, none made for them: the space you're in.
                #expect(space == (choice.contains(.tabs) ? parsed.spaces.first { parsed.openTabs[$0.id] == tabs }?.id : nil))
            }
        }
        #expect(ArcImporter.Parts([.passwords, .history, .signIns, .extensions]).isEmpty)
    }

    /// Open tabs on their own go into the space here with the same name, when there is one.
    @Test func openTabsAloneGoToTheSpaceWithTheirName() throws {
        let parsed = try ArcImporter.readSidebar(sidebar())
        let work = SpaceInfo(name: "Work", color: .sky)
        let plan = ArcImporter.plan(parsed, parts: .openTabs, existing: [work])
        #expect(plan.spaces.isEmpty && plan.favorites.isEmpty)
        #expect(plan.openTabs.count == 2)
        #expect(plan.openTabs.first?.space == nil)
        #expect(plan.openTabs.last?.space == work.id)
        // With spaces chosen too, a space here of the same name still takes them, as importing again merges.
        let both = ArcImporter.plan(parsed, parts: [.spaces, .openTabs], existing: [work])
        #expect(both.openTabs.map(\.space) == [parsed.spaces[0].id, work.id])
    }

    /// A tab closed long ago, still in an older copy of the sidebar, never comes back: only what the fullest copy's
    /// container lists is open.
    @Test func aClosedTabInAnOlderCopyStaysClosed() throws {
        let space: [Any] = ["a", ["id": "a", "title": "Home", "containerIDs": ["unpinned", "openA"]]]
        let older: [String: Any] = ["spaces": space, "items": [
            ["id": "openA", "childrenIds": ["now", "closed"], "data": ["itemContainer": [:]]],
            tab("now", "https://example.com/now", parent: "openA"),
            tab("closed", "https://example.com/closed", parent: "openA"),
        ]]
        let current: [String: Any] = ["spaces": space, "items": [
            ["id": "openA", "childrenIds": ["now", "new"], "data": ["itemContainer": [:]]],
            tab("now", "https://example.com/now", parent: "openA"),
            tab("new", "https://example.com/new", parent: "openA"),
            ["id": "pins", "childrenIds": [String](), "data": ["itemContainer": [:]]],
        ]]
        let root: [String: Any] = ["sidebar": ["containers": [["global": [:]], older, current]]]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root))
        let open = parsed.openTabs[try #require(parsed.spaces.first).id] ?? []
        #expect(open.map { $0.pages.map(\.url.lastPathComponent) } == [["now"], ["new"]])
    }

    /// A sidebar from before open tabs were read still gives its spaces and pins, with no open tabs.
    @Test func noUnpinnedContainer() throws {
        let root: [String: Any] = ["sidebar": ["containers": [["global": [:]], [
            "spaces": ["a", ["id": "a", "title": "Home", "containerIDs": ["pinned", "pinA"]]],
            "items": [["id": "pinA", "childrenIds": ["p1"], "data": ["itemContainer": [:]]], tab("p1", "https://example.com/pinned")],
        ]]]]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root))
        #expect(parsed.spaces.first?.bookmarks.count == 1)
        #expect(parsed.openTabs.isEmpty)
    }

    @Test func splitViewsOfMoreThanTwo() {
        let ids = (0..<5).map { _ in UUID() }
        #expect(ArcImporter.splitPair(Array(ids.prefix(2)))?.count == 2)
        #expect(ArcImporter.splitPair(Array(ids.prefix(3)))?.count == 3)
        // Four at most, as a group holds.
        #expect(ArcImporter.splitPair(ids).map { Set($0.ids) } == Set(ids.prefix(4)))
    }

    /// They open as tabs that wait to load, after what's there, and importing again adds nothing twice.
    @Test func openWithoutLoadingAndOnlyOnce() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        manager.adopt([Tab(url: URL(string: "https://example.com/1")!, spaceID: space)], in: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        let parsed = try ArcImporter.readSidebar(sidebar())
        let rows = parsed.openTabs[parsed.spaces[0].id] ?? []
        #expect(ArcImporter.open([(space, rows)], in: manager) == 4)
        let tabs = manager.tabs(in: space)
        #expect(tabs.map { $0.url?.lastPathComponent ?? "" } == ["1", "left", "right", "2", "inside"])
        #expect(tabs.allSatisfy { !$0.isLoaded })
        #expect(tabs.first { $0.url?.lastPathComponent == "2" }?.customTitle == "Mine")
        let left = try #require(tabs.first { $0.url?.lastPathComponent == "left" })
        #expect(manager.partner(of: left)?.url?.lastPathComponent == "right")
        #expect(ArcImporter.open([(space, rows)], in: manager) == 0)
        #expect(manager.tabs(in: space).count == 5)
    }

    /// Two views of a web app are two tabs. Importing again, one that has moved on to another view isn't opened twice.
    @Test func tabsThatDifferOnlyAfterTheHashAllOpen() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        func rows(_ views: String...) -> [ArcImporter.OpenTab] {
            views.map { ArcImporter.OpenTab(pages: [ArcImporter.OpenPage(url: URL(string: "https://app.example.com/#/\($0)")!, title: $0)]) }
        }
        #expect(ArcImporter.open([(space, rows("inbox", "calendar", "inbox"))], in: manager) == 2)
        #expect(manager.tabs(in: space).map { $0.url?.fragment() } == ["/inbox", "/calendar"])
        #expect(ArcImporter.open([(space, rows("settings", "calendar"))], in: manager) == 0)
    }

    /// Open Tabs alone puts every space of Arc's that isn't here in the current one: a view in one of them doesn't stand
    /// in for another view in the next, and a page in both opens once.
    @Test func tabsOfTwoSpacesInOneThatDifferOnlyAfterTheHashAllOpen() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.allTabs.forEach { $0.close() }; manager.invalidate() }
        func rows(_ views: String...) -> [ArcImporter.OpenTab] {
            views.map { ArcImporter.OpenTab(pages: [ArcImporter.OpenPage(url: URL(string: "https://app.example.com/#/\($0)")!, title: $0)]) }
        }
        #expect(ArcImporter.open([(space, rows("inbox")), (space, rows("calendar", "inbox"))], in: manager) == 2)
        #expect(manager.tabs(in: space).map { $0.url?.fragment() } == ["/inbox", "/calendar"])
        #expect(ArcImporter.open([(space, rows("inbox")), (space, rows("calendar"))], in: manager) == 0)
    }
}

/// Arc profiles map to separate profiles; with one Arc profile everything goes to one (#279).
@MainActor struct ArcProfilesTests {
    private static let custom: [String: Any] = ["custom": ["_0": ["directoryBasename": "Profile 1"]]]
    private static let standard: [String: Any] = ["default": [String: Any]()]

    private func tab(_ id: String, _ url: String) -> [String: Any] {
        ["id": id, "data": ["tab": ["savedURL": url]], "childrenIds": [String]()]
    }

    /// Home on Arc's default profile and Work on "Profile 1", each with a Favorites container.
    private func sidebar(homeProfile: [String: Any] = standard, workProfile: [String: Any] = custom) throws -> ArcImporter.Sidebar {
        let items: [[String: Any]] = [
            ["id": "pinA", "childrenIds": ["p1"], "data": ["itemContainer": [:]]],
            tab("p1", "https://example.com/home"),
            ["id": "pinB", "childrenIds": ["p2"], "data": ["itemContainer": [:]]],
            tab("p2", "https://example.com/work"),
            ["id": "topA", "childrenIds": ["fa1", "fa2"], "data": ["itemContainer": [:]]],
            tab("fa1", "https://mail.example.com/"),
            tab("fa2", "https://news.example.com/"),
            ["id": "topB", "childrenIds": ["fb1"], "data": ["itemContainer": [:]]],
            tab("fb1", "https://tracker.example.com/"),
        ]
        let spaces: [Any] = [
            "a", ["id": "a", "title": "Home", "containerIDs": ["pinned", "pinA"], "profile": homeProfile],
            "b", ["id": "b", "title": "Work", "containerIDs": ["pinned", "pinB"], "profile": workProfile],
        ]
        let top: [Any] = [homeProfile, "topA", workProfile, "topB"]
        let root: [String: Any] = ["sidebar": ["containers": [["global": [:]], ["spaces": spaces, "items": items, "topAppsContainerIDs": top]]]]
        return try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root))
    }

    @Test func profileMarkers() {
        #expect(ArcImporter.arcProfile(Self.custom) == "Profile 1")
        #expect(ArcImporter.arcProfile(["value": Self.custom]) == "Profile 1")
        #expect(ArcImporter.arcProfile(Self.standard) == nil)
        #expect(ArcImporter.arcProfile("default") == nil)
        #expect(ArcImporter.arcProfile(nil) == nil)
        #expect(ArcImporter.arcProfile(["custom": ["_0": ["directoryBasename": "Default"]]]) == nil)
    }

    @Test func twoProfilesStayApart() throws {
        let parsed = try sidebar()
        #expect(parsed.spaces.map(\.name) == ["Home", "Work"])
        #expect(parsed.profilesInUse == ["Profile 1"])
        #expect(parsed.profile(of: parsed.spaces[0].id) == nil)
        #expect(parsed.profile(of: parsed.spaces[1].id) == "Profile 1")
        // All favorites import, per profile.
        #expect(parsed.favorites.count == 3)
        let groups = parsed.favoriteGroups
        #expect(groups.map(\.profile) == [nil, "Profile 1"])
        #expect(groups.first?.favorites.compactMap { $0.url.host() } == ["mail.example.com", "news.example.com"])
        #expect(groups.last?.favorites.compactMap { $0.url.host() } == ["tracker.example.com"])
        let plan = ArcImporter.plan(parsed, parts: .all, existing: [])
        #expect(plan.favoriteGroups.map(\.favorites.count) == [2, 1])
        #expect(ArcImporter.plan(parsed, parts: .spaces, existing: []).favoriteGroups.isEmpty)
    }

    /// One Arc profile: all favorites together.
    @Test func oneProfileAsBefore() throws {
        for (home, work) in [(Self.standard, Self.standard), (Self.custom, Self.custom)] {
            let parsed = try sidebar(homeProfile: home, workProfile: work)
            #expect(parsed.profilesInUse.isEmpty)
            #expect(parsed.spaces.allSatisfy { parsed.profile(of: $0.id) == nil })
            #expect(parsed.favoriteGroups.count == 1)
            #expect(parsed.favoriteGroups.first?.profile == nil)
            #expect(parsed.favoriteGroups.first?.favorites.map(\.id) == parsed.favorites.map(\.id))
            #expect(parsed.favorites.count == 3)
        }
    }

    private func profile(_ folder: String, machine: String) -> [String: Any] {
        ["custom": ["_0": ["directoryBasename": folder, "machineID": machine]]]
    }

    /// Test sidebar with one Favorites container per profile, in either Arc encoding.
    private func favoritesCopy(spaces: [[String: Any]], groups: [(profile: [String: Any], urls: [String])]) -> [String: Any] {
        var items: [[String: Any]] = [], top: [Any] = []
        for (i, group) in groups.enumerated() {
            let children = group.urls.indices.map { "favorite-\(i)-\($0)" }
            items.append(["id": "top-\(i)", "childrenIds": children, "data": ["itemContainer": [:]]])
            items += zip(children, group.urls).map { tab($0.0, $0.1) }
            top += [group.profile, "top-\(i)"]
        }
        return ["spaces": spaces, "items": items, "topAppsContainerIDs": top]
    }

    private func synced(_ copy: [String: Any]) -> [String: Any] {
        let spaces = copy["spaces"] as? [[String: Any]] ?? []
        let items = copy["items"] as? [[String: Any]] ?? []
        return ["spaceModels": spaces.map { ["value": $0] }, "items": items.map { ["value": $0] },
                "container": ["value": ["orderedSpaceIDs": spaces.compactMap { $0["id"] as? String },
                                         "topAppsContainerIDs": copy["topAppsContainerIDs"] ?? []]]]
    }

    /// Arc Sync keeps other Macs' Favorites; only profiles of visible spaces are imported.
    @Test(arguments: [false, true], [false, true])
    func favoritesFollowTheirSpacesMachine(useSync: Bool, oneProfile: Bool) throws {
        let local = profile("Profile 4", machine: "mac-a"), remote = profile("Profile 4", machine: "mac-b")
        let unused = profile("Profile 9", machine: "mac-a")
        var spaces: [[String: Any]] = [
            ["id": "work", "title": "Work", "profile": local],
            ["id": "focus", "title": "Focus", "profile": ["value": local]],
        ]
        if !oneProfile { spaces.insert(["id": "home", "title": "Home", "profile": Self.standard], at: 0) }
        let copy = favoritesCopy(spaces: spaces, groups: [
            (remote, ["https://example.com/remote"]),
            (local, ["https://example.com/mail", "https://example.com/docs"]),
            (unused, ["https://example.com/unused"]),
            (Self.standard, ["https://example.com/home"]),
        ])
        let root: [String: Any] = useSync ? ["sidebarSyncState": synced(copy)] : ["sidebar": ["containers": [copy]]]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root))
        let plan = ArcImporter.plan(parsed, parts: .all, existing: [])
        #expect(parsed.favorites.map(\.url.lastPathComponent) == (oneProfile ? ["mail", "docs"] : ["mail", "docs", "home"]))
        #expect(plan.favoriteGroups.map(\.profile) == (oneProfile ? [nil] : [nil, "Profile 4"]))
        #expect(plan.favoriteGroups.map { $0.favorites.map(\.url.lastPathComponent) } == (oneProfile ? [["mail", "docs"]] : [["home"], ["mail", "docs"]]))
        #expect(parsed.spaces.filter { $0.name == "Work" || $0.name == "Focus" }.allSatisfy {
            parsed.profile(of: $0.id) == (oneProfile ? nil : "Profile 4")
        })
    }

    /// A newer Favorites container wins, even when empty.
    @Test(arguments: [false, true])
    func olderFavoritesContainersStayBehind(empty: Bool) throws {
        let local = profile("Profile 4", machine: "mac-a")
        let spaces: [[String: Any]] = [["id": "work", "title": "Work", "profile": local]]
        let older = favoritesCopy(spaces: spaces, groups: [(local, ["https://example.com/old"])])
        var current = favoritesCopy(spaces: spaces, groups: [(local, empty ? [] : ["https://example.com/new"])])
        var items = try #require(current["items"] as? [[String: Any]])
        items[0]["id"] = "replacement-top"
        items[0]["childrenIds"] = empty ? [String]() : ["new-favorite"]
        if !empty { items[1]["id"] = "new-favorite" }
        current["topAppsContainerIDs"] = [local, "replacement-top"]
        items += (0..<3).map { tab("extra-\($0)", "https://example.com/extra-\($0)") }
        current["items"] = items
        let root: [String: Any] = ["sidebar": ["containers": [older]], "sidebarSyncState": synced(current)]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root))
        #expect(parsed.favorites.map(\.url.lastPathComponent) == (empty ? [] : ["new"]))
    }

    /// A marker without a machine ID still matches its folder.
    @Test(arguments: [false, true])
    func favoritesMatchAFolderWithoutAMachine(spaceHasMachine: Bool) throws {
        let withMachine = profile("Profile 4", machine: "mac-a")
        let bare: [String: Any] = ["custom": ["_0": ["directoryBasename": "Profile 4"]]]
        let spaces: [[String: Any]] = [
            ["id": "home", "title": "Home", "profile": Self.standard],
            ["id": "work", "title": "Work", "profile": spaceHasMachine ? withMachine : bare],
        ]
        let copy = favoritesCopy(spaces: spaces, groups: [
            (spaceHasMachine ? bare : withMachine, ["https://example.com/mail"]),
            (Self.standard, ["https://example.com/home"]),
        ])
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: ["sidebar": ["containers": [copy]]]))
        let plan = ArcImporter.plan(parsed, parts: .all, existing: [])
        #expect(plan.favoriteGroups.map(\.profile) == [nil, "Profile 4"])
        #expect(plan.favoriteGroups.map { $0.favorites.map(\.url.lastPathComponent) } == [["home"], ["mail"]])
    }

    /// Reimporting merges into the same-named space on its profile, else any same-named space.
    @Test func importingAgainMergesOnItsProfile() {
        let work = UUID()
        let onDefault = SpaceInfo(name: "Work", color: .sky), onWork = SpaceInfo(name: "Work", color: .sky)
        let profileOf: (UUID) -> UUID = { $0 == onWork.id ? work : Profile.defaultID }
        let incoming = SpaceInfo(name: "Work", color: .sky)
        #expect(ArcImporter.match(incoming, in: [onDefault, onWork], wants: work, profileOf: profileOf)?.id == onWork.id)
        #expect(ArcImporter.match(incoming, in: [onDefault, onWork], wants: Profile.defaultID, profileOf: profileOf)?.id == onDefault.id)
        #expect(ArcImporter.match(incoming, in: [onDefault], wants: work, profileOf: profileOf)?.id == onDefault.id)
        #expect(ArcImporter.match(SpaceInfo(name: "Other", color: .sky), in: [onDefault, onWork], wants: work, profileOf: profileOf) == nil)
    }

    /// Profile names come from Arc, else the folder; existing names are reused.
    @Test func profileNames() {
        #expect(ArcImporter.profileName("Profile 1", names: ["Profile 1": "School"]) == "School")
        #expect(ArcImporter.profileName("Profile 2", names: ["Profile 1": "School"]) == "Profile 2")
        #expect(ArcImporter.profileName("Profile 1", names: ["Profile 1": " "]) == "Profile 1")
        let school = ProfileInfo(id: UUID(), name: "School")
        let profiles = [ProfileInfo(id: Profile.defaultID), school]
        #expect(ArcImporter.profile(named: "school", in: profiles)?.id == school.id)
        #expect(ArcImporter.profile(named: "Work", in: profiles) == nil)
    }

    /// Sign-ins follow their Arc profile; the rest go to the importing one.
    @Test func signInsFollowTheirProfile() {
        func cookie(_ name: String) -> SignInImporter.Cookie {
            SignInImporter.Cookie(domain: ".example.com", name: name, value: "v", path: "/", expires: nil, secure: true, httpOnly: false, sameSite: .lax)
        }
        var batch = ImportBatch()
        batch.cookies = [cookie("a"), cookie("b"), cookie("c")]
        batch.cookieProfiles = ["Default": [0..<1], "Profile 1": [1..<3]]
        let into = UUID(), work = UUID()
        let groups = ImportCoordinator.cookieGroups(batch, apart: ["Profile 1": work], into: into)
        #expect(groups.map(\.profile) == [into, work])
        #expect(groups.map { $0.cookies.map(\.name) } == [["a"], ["b", "c"]])
        let one = ImportCoordinator.cookieGroups(batch, apart: [:], into: into)
        #expect(one.map(\.profile) == [into] && one.first?.cookies.count == 3)
    }
}

/// Sidebar files as Arc writes them in the wild: odd, partial, unknown or very large, never a crash or a lost page.
@MainActor struct ArcSidebarShapesTests {
    private func tab(_ id: String, _ url: String, title: Any? = nil, saved: String? = nil) -> [String: Any] {
        var tab: [String: Any] = ["savedURL": url]
        if let saved { tab["savedTitle"] = saved }
        var node: [String: Any] = ["id": id, "data": ["tab": tab], "childrenIds": [String]()]
        if let title { node["title"] = title }
        return node
    }

    private func root(spaces: [Any], items: [Any], top: [Any] = []) -> [String: Any] {
        ["sidebar": ["containers": [["global": [:]], ["spaces": spaces, "items": items, "topAppsContainerIDs": top]]]]
    }

    /// Easels, Notes and item kinds from newer Arc stay behind; nulls and missing fields read as absent.
    @Test func unknownAndPartialItemsStayBehind() throws {
        let items: [Any] = [
            ["id": "pin", "childrenIds": ["easel", "note", "future", "t1", "folder", "nulls"], "data": ["itemContainer": [:]]],
            ["id": "easel", "title": "Board", "data": ["easel": ["easelID": "x"]], "childrenIds": [String]()],
            ["id": "note", "title": "Notes", "data": ["arcDocument": ["arcDocumentID": "y"]]],
            ["id": "future", "title": "New Thing", "data": ["somethingNew": [:]], "childrenIds": NSNull()],
            tab("t1", "https://example.com/1", title: NSNull(), saved: "One"),
            ["id": "folder", "title": "Mixed", "data": ["list": [:]], "childrenIds": ["easel2", "t2", "missing"]],
            ["id": "easel2", "title": "Inner Board", "data": ["easel": [:]], "childrenIds": [String]()],
            tab("t2", "https://example.com/2"),
            ["id": "nulls", "title": NSNull(), "data": NSNull(), "childrenIds": NSNull()],
            ["id": "open", "childrenIds": ["t3", "easel3"], "data": ["itemContainer": [:]]],
            tab("t3", "https://example.com/3"),
            ["id": "easel3", "data": ["easel": [:]]],
            "a stray string", 42, NSNull(),
        ]
        let spaces: [Any] = ["s", ["id": "s", "title": NSNull(), "containerIDs": ["pinned", "pin", "unpinned", "open"]],
                             "bad", ["id": "bad", "containerIDs": NSNull()], 7]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root(spaces: spaces, items: items, top: [NSNull(), "nowhere"])))
        let space = try #require(parsed.spaces.first)
        #expect(space.bookmarks.map(\.url.lastPathComponent) == ["1", "2"])
        #expect(space.bookmarks.first?.title == "One")
        #expect((space.folders ?? []).map(\.name) == ["Mixed"])
        #expect(parsed.openTabs[space.id]?.map { $0.pages.map(\.url.lastPathComponent) } == [["3"]])
    }

    /// A space named only by its emoji keeps it; one with no name is numbered; titles in any script come over as they are.
    @Test func namesAndTitlesInAnyScript() throws {
        let items: [Any] = [
            ["id": "p1", "childrenIds": ["t1", "t2"], "data": ["itemContainer": [:]]],
            tab("t1", "https://例子.测试/路径?q=中文", title: "日本語のタイトル 🎌"),
            tab("t2", "https://example.com/é", title: "", saved: "Café"),
            ["id": "p2", "childrenIds": [String](), "data": ["itemContainer": [:]]],
        ]
        let spaces: [Any] = ["a", ["id": "a", "title": "🏠", "containerIDs": ["pinned", "p1"]],
                             "b", ["id": "b", "title": "", "containerIDs": ["pinned", "p2"]]]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root(spaces: spaces, items: items)))
        #expect(parsed.spaces.map(\.name) == ["🏠", String(localized: "Space \(2)")])
        let pins = parsed.spaces[0].bookmarks
        #expect(pins.count == 2)
        #expect(pins.first?.title == "日本語のタイトル 🎌")
        #expect(pins.first?.url.host()?.isEmpty == false)
        // An empty name reads as none, as for open tabs: the page's own title.
        #expect(pins.last?.title == "Café")
    }

    /// A file cut short, empty, or not Arc's sidebar at all is an error to report, never a crash or an empty success.
    @Test func malformedFilesThrow() throws {
        let good = try JSONSerialization.data(withJSONObject: root(spaces: ["a", ["id": "a", "title": "Home", "containerIDs": [String]()]], items: []))
        for data in [good.prefix(good.count / 2), Data(), Data("[]".utf8), Data("{}".utf8), Data("{\"sidebar\": {}}".utf8), Data("null".utf8)] {
            #expect(throws: (any Error).self) { try ArcImporter.readSidebar(Data(data)) }
        }
    }

    /// Children that loop back on themselves end instead of hanging.
    @Test func loopsEnd() throws {
        let items: [Any] = [
            ["id": "pin", "childrenIds": ["f1"], "data": ["itemContainer": [:]]],
            ["id": "f1", "title": "One", "data": ["list": [:]], "childrenIds": ["f2", "t1"]],
            ["id": "f2", "title": "Two", "data": ["list": [:]], "childrenIds": ["f1", "t2"]],
            tab("t1", "https://example.com/1"), tab("t2", "https://example.com/2"),
            ["id": "open", "childrenIds": ["loop"], "data": ["itemContainer": [:]]],
            ["id": "loop", "data": ["list": [:]], "childrenIds": ["loop", "t1"]],
        ]
        let parsed = try ArcImporter.readSidebar(JSONSerialization.data(withJSONObject: root(
            spaces: ["a", ["id": "a", "title": "Home", "containerIDs": ["pinned", "pin", "unpinned", "open"]]], items: items)))
        #expect(parsed.spaces.count == 1)
        #expect(!(parsed.spaces[0].bookmarks.isEmpty))
    }

    /// Importing again with two Arc spaces of one name merges each into its own space here, never both into the first.
    @Test func spacesOfOneNameMergeIntoOneEach() {
        let first = SpaceInfo(name: "Work", color: .sky), second = SpaceInfo(name: "Work", color: .sky)
        let a = SpaceInfo(name: "Work", color: .sky), b = SpaceInfo(name: "Work", color: .sky)
        let found = ArcImporter.matches([a, b], in: [first, second], wants: { _ in nil }, profileOf: { _ in Profile.defaultID })
        #expect(found[a.id]?.id == first.id && found[b.id]?.id == second.id)
        // A third has none left, so it comes over as a space of its own.
        let c = SpaceInfo(name: "Work", color: .sky)
        #expect(ArcImporter.matches([a, b, c], in: [first, second], wants: { _ in nil }, profileOf: { _ in Profile.defaultID })[c.id] == nil)
        // One on its own profile takes that profile's space, even listed after one that would take any.
        let work = UUID()
        let mine = ArcImporter.matches([a, b], in: [first, second], wants: { $0 == b.id ? work : nil },
                                       profileOf: { $0 == first.id ? work : Profile.defaultID })
        #expect(mine[b.id]?.id == first.id && mine[a.id]?.id == second.id)
    }

    /// Arc set up but never past sign-in has no sidebar file: said plainly, not as a read to try again blindly.
    @Test func noSidebarFileSaysArcHasNoSpacesYet() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-arc-\(UUID().uuidString).json")
        let loaded = await ArcImporter.loadSidebar(missing)
        #expect(throws: (any Error).self) { try loaded.get() }
        let result = ArcImporter.importSidebar(parts: .all, from: loaded).result
        #expect(result.spaces == 0 && result.bookmarks == 0 && result.tabs == 0)
        #expect(result.problems.map(\.message) == [String(localized: "Arc hasn’t saved any spaces on this Mac yet. Open Arc and sign in, then try again.")])
        #expect(result.problems.first?.fix == .retry)
    }

    /// The file is read and parsed before the import, off the main thread, and the import uses what was read.
    @Test func theImportUsesTheFileReadOffTheMainThread() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let name = "Arc Loaded \(UUID().uuidString)"
        let items: [Any] = [["id": "pin", "childrenIds": ["t1"], "data": ["itemContainer": [:]]], tab("t1", "https://example.com/loaded")]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("arc-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: root(spaces: ["a", ["id": "a", "title": name, "containerIDs": ["pinned", "pin"]]], items: items)).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let loaded = await ArcImporter.loadSidebar(file)
        let result = ArcImporter.importSidebar(parts: .spaces, from: loaded).result
        #expect(result.problems.isEmpty)
        #expect(result.spaces == 1 && result.bookmarks == 1)
        #expect(Library.shared.spaces.first { $0.name == name }?.bookmarks.map(\.url.lastPathComponent) == ["loaded"])
        // A file cut short is an error to show.
        try Data("{\"sidebar\": {\"contain".utf8).write(to: file)
        #expect(ArcImporter.importSidebar(parts: .spaces, from: await ArcImporter.loadSidebar(file)).result.problems.count == 1)
    }

    /// A new Zigzag's one empty space gives way to Arc's, but one named like a space of Arc's stays: that space's open
    /// tabs come into it.
    @Test(arguments: [true, false])
    func aNewZigzagsFirstSpaceKeepsItsNamesakesOpenTabs(sameName: Bool) throws {
        let before = Library.shared.contents
        defer { Library.shared.replaceContents(before) }
        let first = SpaceInfo(name: "First \(UUID().uuidString)", color: .sky)
        var fresh = before
        fresh.spaces = [first]
        Library.shared.replaceContents(fresh)
        let controller = WindowManager.shared.newWindow(spaceID: first.id, showCommandBar: false, placement: .behind)
        controller.window?.setFrameOrigin(NSPoint(x: -6000, y: 200))
        WindowManager.shared.debugTarget = controller
        defer {
            WindowManager.shared.debugTarget = nil
            controller.window?.close()
        }
        let name = sameName ? first.name : "Arc \(UUID().uuidString)"
        let items: [Any] = [["id": "open", "childrenIds": ["t1", "t2"], "data": ["itemContainer": [:]]],
                            tab("t1", "https://example.com/1"), tab("t2", "https://example.com/2"),
                            ["id": "pin", "childrenIds": ["t3"], "data": ["itemContainer": [:]]], tab("t3", "https://example.com/3")]
        let sidebar = root(spaces: ["a", ["id": "a", "title": name, "containerIDs": ["unpinned", "open"]],
                                    "b", ["id": "b", "title": "Work \(UUID().uuidString)", "containerIDs": ["pinned", "pin"]]], items: items)
        let result = ArcImporter.importSidebar(parts: [.spaces, .openTabs], from: .success(ArcImporter.ParsedJSON(root: sidebar))).result
        #expect(result.tabs == 2)
        #expect(Library.shared.spaces.count == 2)
        #expect((Library.shared.space(first.id) != nil) == sameName)
        let space = try #require(Library.shared.spaces.first { $0.name == name })
        #expect(controller.tabManager.tabs(in: space.id).map { $0.url?.lastPathComponent } == ["1", "2"])
    }

    /// Thousands of pins in folders across many spaces all come over, read quickly.
    @Test func thousandsOfPins() throws {
        var items: [Any] = [], spaces: [Any] = []
        let perSpace = 400, spaceCount = 15
        for s in 0..<spaceCount {
            var top: [String] = []
            for f in 0..<20 {
                let folder = "f\(s)-\(f)", inner = "i\(s)-\(f)"
                let pages = (0..<(perSpace / 20)).map { "t\(s)-\(f)-\($0)" }
                top.append(folder)
                items.append(["id": folder, "title": "Folder \(f)", "data": ["list": [:]], "childrenIds": [inner] + pages.prefix(10)])
                items.append(["id": inner, "title": "Inner", "data": ["list": [:]], "childrenIds": Array(pages.dropFirst(10))])
                items += pages.map { tab($0, "https://example.com/\($0)", title: "Página \($0)") }
            }
            items.append(["id": "pin\(s)", "childrenIds": top, "data": ["itemContainer": [:]]])
            spaces += ["s\(s)", ["id": "s\(s)", "title": "Space \(s)", "containerIDs": ["pinned", "pin\(s)"]]]
        }
        let data = try JSONSerialization.data(withJSONObject: root(spaces: spaces, items: items))
        let start = Date()
        let parsed = try ArcImporter.readSidebar(data)
        let took = Date().timeIntervalSince(start)
        #expect(parsed.spaces.count == spaceCount)
        #expect(parsed.spaces.map(\.bookmarks.count).reduce(0, +) == perSpace * spaceCount)
        #expect(parsed.spaces.allSatisfy { Set(($0.folders ?? []).flatMap(\.bookmarkIDs)) == Set($0.bookmarks.map(\.id)) })
        #expect(took < 2)
    }
}

/// Arc's History files: one that can't be read is a problem to show, never an import of nothing.
struct ArcHistoryReadTests {
    private func arcFolder(_ profiles: [String: Data]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("arc-history-\(UUID().uuidString)", isDirectory: true)
        for (name, data) in profiles {
            let folder = root.appendingPathComponent("User Data/\(name)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("History"))
        }
        return root
    }

    @Test func aHistoryFileThatIsntADatabaseIsAProblem() throws {
        let root = try arcFolder(["Default": Data("not a database at all, just bytes".utf8)])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: (any Error).self) { try ArcImporter.readHistory(apart: [:], root: root) }
    }

    @Test func noHistoryFilesIsNothingToImportNotAProblem() throws {
        let root = try arcFolder([:])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try ArcImporter.readHistory(apart: [:], root: root).isEmpty)
    }
}
