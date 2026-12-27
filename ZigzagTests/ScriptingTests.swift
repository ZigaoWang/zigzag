import AppKit
import Foundation
import Testing
@testable import Zigzag

/// AppleScript's view of Zigzag: what it may open, which tabs and windows it sees, and when it may run JavaScript.
@MainActor
struct ScriptingTests {
    @Test func opensOnlyWebAddresses() {
        #expect(Scripting.webAddress("https://example.com/a?b=1")?.absoluteString == "https://example.com/a?b=1")
        #expect(Scripting.webAddress("  http://127.0.0.1:8000/\n")?.host() == "127.0.0.1")
        for address in ["javascript:alert(1)", "data:text/html,hi", "file:///etc/hosts", "zigzag://settings", "webkit-extension://abc/page.html",
                        "example.com", "https://", "", "about:blank"] {
            #expect(Scripting.webAddress(address) == nil, "\(address)")
        }
    }

    /// Local pages handed over by other apps or scripts open; folders, missing files and other file types don't.
    @Test func opensLocalPagesFromOtherApps() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zz-localpage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appendingPathComponent("plot.html"), app = folder.appendingPathComponent("run.command")
        try Data("<p>plot</p>".utf8).write(to: page)
        try Data("echo hi".utf8).write(to: app)
        #expect(AppDelegate.localPage(page.absoluteString) == page.standardizedFileURL)
        #expect(AppDelegate.localPage(app.absoluteString) == nil)
        #expect(AppDelegate.localPage(folder.absoluteString) == nil)
        #expect(AppDelegate.localPage(folder.appendingPathComponent("missing.html").absoluteString) == nil)
        #expect(AppDelegate.localPage("https://example.com/plot.html") == nil)
        #expect(AppDelegate.localPage("zigzag://settings") == nil)
    }

    @Test func tabsInSidebarOrder() {
        let favorite = UUID(), pinnedA = UUID(), pinnedB = UUID(), closedPin = UUID(), spaceA = UUID(), spaceB = UUID()
        let live: [UUID: String] = [favorite: "favorite", pinnedA: "pinned A", pinnedB: "pinned B"]
        let tabs: [UUID: [String]] = [spaceA: ["a1", "a2"], spaceB: ["b1"]]
        let ordered = Scripting.ordered(favorites: [favorite], spaces: [(spaceA, [pinnedA, closedPin]), (spaceB, [pinnedB])],
                                        bookmarkTabs: live, tabs: { tabs[$0] ?? [] })
        #expect(ordered == ["favorite", "pinned A", "a1", "a2", "pinned B", "b1"])
    }

    @Test func tabIDsStayTheSameAndFindTheirTab() {
        let first = UUID(), second = UUID()
        let one = Scripting.id(for: first), two = Scripting.id(for: second)
        #expect(two > one)
        #expect(Scripting.id(for: first) == one)
        let tabs = [(first, "first"), (second, "second")]
        #expect(Scripting.tab(withID: two, in: tabs, uuid: \.0)?.1 == "second")
        #expect(Scripting.tab(withID: one, in: tabs, uuid: \.0)?.1 == "first")
        #expect(Scripting.tab(withID: two + 1000, in: tabs, uuid: \.0) == nil)
    }

    @Test func groupCommandsResolveOnlyTheRequestedIDs() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let pages = (0..<3).map { Tab(url: nil, title: String($0), spaceID: space) }
        manager.adopt(pages, in: space)
        let ids = pages.map { Scripting.id(for: $0.id) }
        @discardableResult
        func send(_ verb: String, _ value: Any, name: String? = nil, group: String? = nil) throws -> String? {
            try Scripting.changeGroup(verb, value: value, name: name, group: group, in: manager)
        }
        #expect(throws: ScriptTabGroups.Failure.missingTab) { _ = try send("group tabs", [ids[0], -1], name: "Research") }
        #expect(pages.allSatisfy { $0.groupID == nil })
        let id = try #require(try send("group tabs", [ids[0], ids[1]], name: "Research"))
        try send("assign tab", ids[2], group: id)
        #expect(pages.allSatisfy { $0.groupID?.uuidString == id })
        try send("rename tab group", id, name: "Archive")
        let group = try #require(UUID(uuidString: id))
        #expect(manager.group(group)?.name == "Archive")
        #expect(throws: ScriptTabGroups.Failure.missingGroup) { _ = try send("assign tab", ids[1], group: "") }
        try send("ungroup tab", ids[0])
        #expect(pages[0].groupID == nil && pages[1].groupID?.uuidString == id)
    }

    @Test func privateWindowsAreNeverListed() {
        let windows = [("work", false), ("private", true), ("home", false)]
        #expect(Scripting.scriptable(windows, isPrivate: \.1).map(\.0) == ["work", "home"])
    }

    @Test(.serialized, arguments: [false, true])
    func groupPropertiesFollowRenamesWithoutWakingTabs(isPrivate: Bool) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate() }
        let first = Tab(url: nil, spaceID: space)
        let sleeping = Tab(url: URL(string: "https://example.invalid/"), spaceID: space)
        let other = Tab(url: nil, spaceID: space)
        manager.adopt([first, sleeping, other], in: space)
        manager.select(first)
        let controller = BrowserWindowController(tabManager: manager, frame: nil)
        defer { controller.window?.close() }
        let tab = ScriptTab(sleeping, in: controller)
        #expect(tab.scriptGroupID.isEmpty && tab.scriptGroupName.isEmpty)
        let group = try #require(manager.makeGroup(with: [sleeping], name: "Research"))
        let second = try #require(manager.makeGroup(with: [other], name: "Research"))
        let peer = ScriptTab(other, in: controller)
        #expect(tab.scriptGroupID == (isPrivate ? "" : group.uuidString))
        #expect(peer.scriptGroupID == (isPrivate ? "" : second.uuidString))
        #expect(tab.scriptGroupName == (isPrivate ? "" : "Research"))
        manager.renameGroup(group, to: "Notes")
        #expect(tab.scriptGroupID == (isPrivate ? "" : group.uuidString))
        #expect(tab.scriptGroupName == (isPrivate ? "" : "Notes"))
        #expect(peer.scriptGroupName == (isPrivate ? "" : "Research"))
        manager.ungroup(group)
        #expect(tab.scriptGroupID.isEmpty && tab.scriptGroupName.isEmpty)
        #expect(sleeping.webView == nil)
        #expect(manager.selectedTab === first)
    }

    @Test func javaScriptWaitsForTheSetting() {
        let page = URL(string: "https://example.com")
        #expect(Scripting.javaScriptRefusal(url: page, isPrivate: false, allowed: false) == .turnedOff)
        #expect(Scripting.javaScriptRefusal(url: page, isPrivate: false, allowed: true) == nil)
        #expect(Scripting.javaScriptRefusal(url: URL(fileURLWithPath: "/tmp/a.html"), isPrivate: false, allowed: true) == nil)
    }

    @Test func javaScriptNeverInPrivateWindowsOrZigzagsOwnPages() {
        #expect(Scripting.javaScriptRefusal(url: URL(string: "https://example.com"), isPrivate: true, allowed: true) == .privateWindow)
        for address in ["zigzag://settings", "zigzag://history", "webkit-extension://abc/popup.html"] {
            #expect(Scripting.javaScriptRefusal(url: URL(string: address), isPrivate: false, allowed: true) == .notAWebPage, "\(address)")
        }
        #expect(Scripting.javaScriptRefusal(url: nil, isPrivate: false, allowed: true) == .notAWebPage)
    }

    /// The error and certificate warning page is Zigzag's, shown at the site's address: its "Visit anyway" is the person's.
    @Test func javaScriptNeverInTheErrorPage() {
        let page = URL(string: "https://expired.example")
        #expect(Scripting.javaScriptRefusal(url: page, isPrivate: false, allowed: true, errorPage: true) == .errorPage)
        #expect(Scripting.javaScriptRefusal(url: page, isPrivate: false, allowed: false, errorPage: true) == .turnedOff)
        #expect(!Scripting.message(for: .errorPage).isEmpty)
    }

    @Test func readsOnlyWebPagesOutsidePrivateWindows() {
        #expect(Scripting.isReadable(url: URL(string: "https://example.com"), isPrivate: false))
        #expect(!Scripting.isReadable(url: URL(string: "https://example.com"), isPrivate: true))
        #expect(!Scripting.isReadable(url: URL(string: "zigzag://history"), isPrivate: false))
    }

    @Test func awaitOrReturnRunsAsAFunction() {
        #expect(Scripting.runsAsFunction(source: "const r = await fetch('/'); return r.status", exceptionMessage: "SyntaxError: Unexpected identifier 'fetch'"))
        #expect(Scripting.runsAsFunction(source: "return 1", exceptionMessage: "SyntaxError: Return statements are only valid inside functions."))
        // A mistake of another kind ran (or failed) already, and never runs twice.
        #expect(!Scripting.runsAsFunction(source: "return nope()", exceptionMessage: "ReferenceError: Can't find variable: nope"))
        #expect(!Scripting.runsAsFunction(source: "1 +", exceptionMessage: "SyntaxError: Unexpected end of script"))
        #expect(!Scripting.runsAsFunction(source: "returned = 1; (", exceptionMessage: "SyntaxError: Unexpected end of script"))
    }

    @Test func resultsAsText() {
        #expect(Scripting.text(of: "hi") == "hi")
        #expect(Scripting.text(of: NSNumber(value: 42)) == "42")
        #expect(Scripting.text(of: NSNumber(value: 1.5)) == "1.5")
        #expect(Scripting.text(of: NSNumber(value: true)) == "true")
        #expect(Scripting.text(of: [1, ["a": 2]] as [Any]) == #"[1,{"a":2}]"#)
        #expect(Scripting.text(of: nil) == nil)
        #expect(Scripting.text(of: NSNull()) == nil)
        let nothing: Any? = nil
        #expect(Scripting.text(of: nothing as Any) == nil)
    }
}

extension ScriptingTests {
    @Test func groupAppleEvents() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let controller = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        let pages = (0..<3).map { Tab(url: nil, title: String($0), spaceID: space) }
        controller.tabManager.adopt(pages, in: space)
        let ids = pages.map { Scripting.id(for: $0.id) }
        let savedID = UUID()
        Library.shared.addPinnedGroup([Bookmark(url: Bookmark.emptyTab, title: "Page")], named: "Later",
                                      group: savedID, isOpen: false, to: space)
        let script = try #require(NSAppleScript(source: """
            using terms from application "\(Bundle.main.bundlePath)"
                tell current application
                    set w to window id \(window.windowNumber)
                    set savedIDs to group id of every saved tab group of w
                    if savedIDs does not contain "\(savedID.uuidString)" then error "Missing saved group"
                    set thirdTab to tab id \(ids[2]) of w
                    set researchID to group tabs {\(ids[0]), \(ids[1])} in w named "Research"
                    assign tab \(ids[2]) in w to group researchID
                    rename tab group researchID in w named "Reading"
                    if (group name of thirdTab) is not "Reading" then error "Rename missing"
                    if (group id of thirdTab) is not researchID then error "Group ID changed"
                    ungroup tab \(ids[2]) in w
                    if (group id of thirdTab) is not "" then error "Group ID still present"
                    return researchID
                end tell
            end using terms from
            """))
        var error: NSDictionary?
        let reply = script.executeAndReturnError(&error)
        try #require(error == nil, "\(String(describing: error))")
        let id = try #require(pages[0].groupID)
        #expect(reply.stringValue == id.uuidString)
        #expect(controller.tabManager.group(id)?.name == "Reading")
        #expect(pages[1].groupID == id && pages[2].groupID == nil)
    }
}
