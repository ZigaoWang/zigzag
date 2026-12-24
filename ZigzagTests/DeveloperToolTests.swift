import AppKit
import Testing
@testable import Zigzag

/// The developer tools' commands (#141): where each is offered, and that the menu bar has them only while Developer
/// tools is on.
@MainActor
@Suite(.serialized)
struct DeveloperToolTests {
    private func withDefaults(_ body: () throws -> Void) rethrows {
        let name = "DeveloperToolTests-\(UUID().uuidString)"
        let saved = DeveloperTools.defaults
        DeveloperTools.defaults = UserDefaults(suiteName: name)!
        defer {
            DeveloperTools.defaults.removeScratchSuite(name)
            DeveloperTools.defaults = saved
            DeveloperTools.changed.send()
        }
        try body()
    }

    private let local = URL(string: "http://localhost:3000/")
    private let other = URL(string: "https://example.com/")

    @Test func listingASiteIsOfferedOnAnyWebPageWhileTheToolsAreOn() {
        func offered(isOn: Bool = true, url: URL?, isPrivate: Bool = false) -> Bool {
            DeveloperTool.isOffered(.site, isOn: isOn, isDevelopment: false, url: url, isPrivate: isPrivate)
        }
        #expect(offered(url: other))
        #expect(offered(url: local))
        #expect(!offered(isOn: false, url: other))
        #expect(!offered(url: other, isPrivate: true))
        #expect(!offered(url: URL(string: "file:///index.html")))
        #expect(!offered(url: nil))
    }

    @Test func theOtherToolsAreOfferedOnlyOnADevelopmentTab() {
        for tool in DeveloperTool.allCases where tool != .site {
            #expect(DeveloperTool.isOffered(tool, isOn: true, isDevelopment: true, url: local, isPrivate: false))
            #expect(!DeveloperTool.isOffered(tool, isOn: true, isDevelopment: false, url: other, isPrivate: false))
            // A private window keeps nothing to clear; the rest work there as anywhere.
            let clears = tool == .clearCache || tool == .clearCookies
            #expect(DeveloperTool.isOffered(tool, isOn: true, isDevelopment: true, url: local, isPrivate: true) == !clears)
        }
    }

    @Test func aPageInAPrivateWindowIsNotOfferedTheList() {
        #expect(DevelopmentSites.isOffered(for: local, isPrivate: false))
        #expect(!DevelopmentSites.isOffered(for: local, isPrivate: true))
        #expect(!DevelopmentSites.isOffered(for: URL(string: "file:///index.html"), isPrivate: false))
        #expect(!DevelopmentSites.isOffered(for: nil, isPrivate: false))
    }

    @Test func aPagePutsItsSiteOnTheListAndTakesOffWhatCoversIt() {
        withDefaults {
            #expect(DevelopmentSites.entry(covering: URL(string: "http://api.localhost:8080/")) == "localhost")
            #expect(DevelopmentSites.entry(covering: other) == nil)
            #expect(DevelopmentSites.name(for: URL(string: "http://www.app.localtest.me:3000/x")) == "app.localtest.me")
            DevelopmentSites.set(true, for: URL(string: "http://www.app.localtest.me:3000/x"))
            #expect(DevelopmentSites.sites == ["127.0.0.1", "app.localtest.me", "localhost"])
            DevelopmentSites.set(false, for: URL(string: "http://api.localhost:8080/"))
            #expect(DevelopmentSites.sites == ["127.0.0.1", "app.localtest.me"])
            DevelopmentSites.set(false, for: other)
            #expect(DevelopmentSites.sites == ["127.0.0.1", "app.localtest.me"])
        }
    }

    @Test func eachToolIsACommandUnderItsOwnName() {
        for tool in DeveloperTool.allCases {
            #expect(DeveloperTool(commandID: tool.commandID) == tool)
            #expect(!tool.title.isEmpty && !tool.keywords.isEmpty)
        }
        #expect(DeveloperTool(commandID: "clear-cache") == nil)
        #expect(DeveloperTool(commandID: "developer:nothing") == nil)
        // "Clear Cache…" and clear-cache are every site's; this site's have their own.
        #expect(!CommandRanker.actions.map(\.id).contains(DeveloperTool.clearCache.commandID))
    }

    @Test func theCommandBarOffersTheToolsThatApply() {
        var context = CommandRanker.Context()
        #expect(!CommandRanker.contextActions(context).contains { $0.id.hasPrefix(DeveloperTool.commandPrefix) })
        context.developerTools = [.site, .clearCache]
        let ids = CommandRanker.contextActions(context).map(\.id)
        // Developer Mode for the site is named for what it will do.
        #expect(CommandRanker.contextActions(context).first { $0.id == "developer:site" }?.title == DeveloperTool.siteShortTitle(listed: false))
        context.isDevelopmentSite = true
        #expect(CommandRanker.contextActions(context).first { $0.id == "developer:site" }?.title == DeveloperTool.siteShortTitle(listed: true))
        #expect(DeveloperTool.siteTitle(listed: true) != DeveloperTool.siteTitle(listed: false))
        #expect(ids.contains("developer:site") && ids.contains("developer:clear-cache") && !ids.contains("developer:clear-cookies"))
        // In a private window too, where the spaces' commands are left out.
        context.isPrivate = true
        #expect(CommandRanker.contextActions(context).map(\.id).contains("developer:clear-cache"))
    }

    /// As the menus gray them out: Rotate Page needs a page size, and an unstyled page has no print styles or outlines.
    @Test func theCommandBarLeavesOutToolsThatWouldDoNothing() {
        withDefaults {
            let manager = TabManager(spaceID: Library.shared.spaces[0].id)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: "http://localhost:1/"))
            @MainActor func offered(_ tool: DeveloperTool) -> Bool {
                CommandRanker.contextActions(CommandRanker.context(for: manager)).contains { $0.id == tool.commandID }
            }
            #expect(!offered(.rotate) && offered(.sizeCustom) && offered(.printStyles) && offered(.outlines))
            tab.developer.size = CGSize(width: 393, height: 852)
            #expect(offered(.rotate))
            tab.developer.stylesOff = true
            #expect(!offered(.printStyles) && !offered(.outlines) && offered(.rotate))
        }
    }

    private func sizeCommands(_ context: CommandRanker.Context) -> [CommandRanker.Action] {
        CommandRanker.contextActions(context).filter { $0.id.hasPrefix("developer-size:") }
    }
    private static func isIPhone16(_ action: CommandRanker.Action) -> Bool { action.keywords.contains("iphone") && action.keywords.contains("16") }

    /// The listed sizes are commands by name, where Page Size is offered, and each id leads back to its size.
    @Test func theCommandBarOffersEachListedSizeByName() {
        withDefaults {
            var context = CommandRanker.Context()
            context.pageSizes = PageSizes.all
            #expect(sizeCommands(context).isEmpty)
            context.developerTools = [.sizeFill, .sizeCustom]
            let sizes = sizeCommands(context)
            #expect(sizes.count == PageSizes.all.count)
            let phone = sizes.first(where: Self.isIPhone16)
            #expect(phone?.symbol == "iphone")
            #expect(phone.flatMap { PageSizes.size(commandID: $0.id) }?.size == CGSize(width: 393, height: 852))
            #expect(PageSizes.size(commandID: "developer-size:999") == nil && PageSizes.size(commandID: "developer:size-fill") == nil)
        }
    }

    private func items(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { $0.submenu.map(items) ?? [$0] } }
    private func actions(_ menu: NSMenu) -> [Selector] { items(menu).compactMap(\.action) }

    private func sizeItems(_ menu: NSMenu) -> [NSMenuItem] { items(menu).filter { $0.identifier == MainMenu.pageSizeItemID } }

    /// View › Developer › Page Size lists the sizes from Settings › Developer after Fill the Window, follows the list,
    /// and leaves them out of Settings › Shortcuts; Toggle Page Size has ⌥⇧⌘M.
    @Test func thePageSizeMenuListsTheSizes() throws {
        try withDefaults {
            DeveloperTools.isOn = false
            let menu = MainMenu.build()
            #expect(sizeItems(menu).isEmpty)
            MainMenu.setDeveloperTools(true, in: menu)
            let listed = sizeItems(menu)
            #expect(listed.map(\.title) == PageSizes.all.map(PageSizes.menuTitle))
            #expect(listed.map(\.tag) == Array(PageSizes.all.indices))
            let submenu = try #require(listed.first?.menu)
            let fill = try #require(submenu.items.firstIndex { $0.action == DeveloperTool.sizeFill.action })
            #expect(submenu.items[fill + 1] === listed.first)
            #expect(listed.allSatisfy { Shortcuts.id($0) == nil })
            let toggle = items(menu).first { $0.action == DeveloperTool.sizeToggle.action }
            #expect(toggle?.keyEquivalent == "m" && toggle?.keyEquivalentModifierMask == [.command, .option, .shift])
            // A size added or removed in Settings shows here.
            PageSizes.add(PageSizes.Size(name: "Watch", width: 205, height: 251))
            MainMenu.refreshPageSizes(in: menu)
            #expect(sizeItems(menu).last?.title == PageSizes.menuTitle(PageSizes.Size(name: "Watch", width: 205, height: 251)))
            #expect(sizeItems(menu).count == PageSizes.all.count)
            MainMenu.setDeveloperTools(false, in: menu)
            #expect(sizeItems(menu).isEmpty)
        }
    }

    /// Toggle Page Size gives a page that never had a size the first phone listed.
    @Test func toggleStartsFromAPhone() {
        withDefaults {
            #expect(PageSizes.firstToggled == CGSize(width: 375, height: 667))
            PageSizes.all = [PageSizes.Size(name: "Laptop", width: 1280, height: 800)]
            #expect(PageSizes.firstToggled == CGSize(width: 1280, height: 800))
            PageSizes.all = []
            #expect(PageSizes.firstToggled == nil)
        }
    }

    @Test func theMenuBarHasTheToolsOnlyWhileDeveloperToolsIsOn() {
        withDefaults {
            DeveloperTools.isOn = false
            let menu = MainMenu.build()
            let without = items(menu).map(\.title)
            for tool in DeveloperTool.menuItems { #expect(!actions(menu).contains(tool.action)) }

            #expect(MainMenu.setDeveloperTools(true, in: menu))
            #expect(!MainMenu.setDeveloperTools(true, in: menu))
            for tool in DeveloperTool.menuItems { #expect(actions(menu).filter { $0 == tool.action }.count == 1) }
            let site = items(menu).first { $0.action == DeveloperTool.site.action }
            #expect(site?.keyEquivalent == "d" && site?.keyEquivalentModifierMask == [.command, .option, .shift])
            // After the ones always there, under a line of their own.
            let developer = site?.menu?.items ?? []
            #expect(developer.first?.action == #selector(BrowserWindowController.showWebInspector(_:)))
            #expect(developer.filter(\.isSeparatorItem).count == 1)

            #expect(MainMenu.setDeveloperTools(false, in: menu))
            #expect(!MainMenu.setDeveloperTools(false, in: menu))
            #expect(items(menu).map(\.title) == without)
        }
    }

    @Test func builtWithDeveloperToolsOnTheMenuBarHasThem() {
        withDefaults {
            let menu = MainMenu.build()
            // Every tool has an item, the ones that were always there included.
            for tool in DeveloperTool.allCases where tool != .settings { #expect(actions(menu).contains(tool.action)) }
        }
    }

    /// ⇧⌘R reloads ignoring the cache, as in Chrome and Arc, and Reader has ⌥⌘R; installed apps' menus match.
    @Test func shiftCommandRReloadsIgnoringTheCache() throws {
        try withDefaults {
            for menu in [MainMenu.build(), MainMenu.buildWebApp(name: "App").menu] {
                let hard = try #require(items(menu).first { $0.action == #selector(BrowserWindowController.reloadPageFromOrigin(_:)) })
                #expect(hard.keyEquivalent == "r" && hard.keyEquivalentModifierMask == [.command, .shift])
            }
            let reader = try #require(items(MainMenu.build()).first { $0.action == #selector(BrowserWindowController.toggleReader(_:)) })
            #expect(reader.keyEquivalent == "r" && reader.keyEquivalentModifierMask == [.command, .option])
        }
    }

    /// Keys you gave another item stay yours when they become an item's shipped keys; that item comes in without.
    @Test func shippedKeysYouGaveAwayStayYours() {
        let shiftR = Shortcuts.Combo(key: "r", modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        let optionR = Shortcuts.Combo(key: "r", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
        let shipped = [(id: "reloadPageFromOrigin:#0", combo: shiftR), (id: "toggleReader:#0", combo: optionR),
                       (id: "selectNextTab:#0", combo: Shortcuts.Combo(key: "]", modifiers: NSEvent.ModifierFlags.command.rawValue))]
        #expect(Shortcuts.shippedKeysTaken(shipped: shipped, saved: [:]).isEmpty)
        // Yours on another item: the shipped one gives way.
        #expect(Shortcuts.shippedKeysTaken(shipped: shipped, saved: ["copyPageURL:#0": shiftR]) == ["reloadPageFromOrigin:#0"])
        // Your own keys for the item itself, or none, are kept as they are.
        #expect(Shortcuts.shippedKeysTaken(shipped: shipped, saved: ["toggleReader:#0": shiftR]) == ["reloadPageFromOrigin:#0"])
        #expect(Shortcuts.shippedKeysTaken(shipped: shipped, saved: ["reloadPageFromOrigin:#0": optionR, "toggleReader:#0": shiftR]).isEmpty)
        #expect(Shortcuts.shippedKeysTaken(shipped: shipped, saved: ["copyPageURL:#0": .none]).isEmpty)
    }

    @Test func clearingASiteWithAPortSaysEveryPortGoes() {
        let note = BrowserWindowController.everyPortNote(for: URL(string: "http://www.app.test:3000/admin")!, site: "app.test")
        #expect(note?.contains("app.test") == true && note?.contains("3000") == true && note?.contains("www") == false)
        #expect(BrowserWindowController.everyPortNote(for: URL(string: "https://example.com/")!, site: "example.com") == nil)
        #expect(BrowserWindowController.everyPortNote(for: URL(string: "http://localhost/")!, site: "localhost") == nil)
        // The port every address of its kind has says nothing.
        #expect(BrowserWindowController.everyPortNote(for: URL(string: "https://localhost:443/")!, site: "localhost") == nil)
        #expect(BrowserWindowController.everyPortNote(for: URL(string: "http://localhost:80/")!, site: "localhost") == nil)
        #expect(BrowserWindowController.everyPortNote(for: URL(string: "http://localhost:443/")!, site: "localhost") != nil)
    }
}
