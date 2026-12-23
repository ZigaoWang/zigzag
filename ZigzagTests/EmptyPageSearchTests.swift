import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The search field and the favorites on the empty page (#1035).
@MainActor @Suite(.serialized)
struct EmptyPageSearchTests {
    private static let light = NSAppearance(named: .aqua)!, dark = NSAppearance(named: .darkAqua)!

    static func with(_ values: [String: Any], _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard, saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(saved.merging(values) { $1 }, forName: UserDefaults.argumentDomain)
        NotificationCenter.default.post(name: EmptyPageOptions.changed, object: nil)
        defer {
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
            NotificationCenter.default.post(name: EmptyPageOptions.changed, object: nil)
        }
        try body()
    }

    static func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    static let sites = ["Mail", "Calendar", "GitHub", "Hacker News", "Wikipedia", "Linear", "Design notes for the spring release", "Weather",
                        "Maps", "Reading list", "YouTube", "Music"]

    /// A window on an empty space with `count` favorites, `size` large.
    static func window(favorites count: Int = 3, size: NSSize = NSSize(width: 1100, height: 720), isPrivate: Bool = false,
                       position: [String: Double] = [:], look: ((inout SpaceInfo) -> Void)? = nil, _ body: (BrowserWindowController) throws -> Void) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var space = Library.shared.addSpace(name: "Reading", color: .slate)
        if let look { look(&space); Library.shared.setLook(space) }
        let profile = Library.shared.profileID(ofSpace: space.id)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        let icons = ["envelope", "calendar", "📓", "flame", "🌍", "square.stack", "🌷", "cloud.sun", "map", "book", "play.rectangle", "🎧"]
        for (name, icon) in zip(sites, icons).prefix(count) {
            _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/\(name.prefix(4))")!, title: name, icon: icon, in: profile)
        }
        try with([EmptyPageOptions.searchKey: true, CommandBarPlacement.defaultsKey: position, "sidebarOnRight": false]) {
            let manager = isPrivate ? TabManager(isPrivate: true) : TabManager(spaceID: space.id)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(origin: NSPoint(x: -6000, y: 200), size: size))
            defer { controller.window?.close() }
            controller.root.layoutSubtreeIfNeeded()
            pump(0.2)
            try body(controller)
        }
    }

    private func key(_ characters: String, code: UInt16 = 0, flags: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    /// The field in the window's root, as laid out.
    private func field(_ controller: BrowserWindowController) -> NSRect {
        let field = controller.root.emptySearch.field
        return field.convert(field.bounds, to: controller.root)
    }

    /// The wordmark's letters, in the window's root.
    private func letters(_ controller: BrowserWindowController) -> NSRect {
        controller.root.emptyHint.frame.insetBy(dx: EmptySpaceMark.inkInset, dy: EmptySpaceMark.inkInset)
    }

    @Test func itStartsOffWithTheWordmarkAlone() throws {
        #expect(!EmptyPageOptions.showsSearch)
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let off = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { off.window?.close() }
        #expect(!off.root.emptySearch.isShown && off.root.emptySearch.field.debugPanel == nil && off.root.swipeIncoming.debugSearch.field.debugPanel == nil)
        try Self.window { controller in
            Self.with([EmptyPageOptions.searchKey: false]) {
                let root = controller.root, page = root.cardFrame, size = EmptySpaceMark.size
                #expect(root.emptySearch.isHidden && !root.emptyHint.isHidden)
                #expect(root.emptyHint.frame == NSRect(x: round(page.midX - size.width / 2), y: round(page.midY - size.height / 2), width: size.width, height: size.height))
            }
        }
    }

    @Test func itShowsAndGoesInEveryWindowAtOnce() throws {
        try Self.window { first in
            let manager = TabManager(spaceID: first.tabManager.currentSpaceID)
            defer { manager.invalidate() }
            let second = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { second.window?.close() }
            second.root.layoutSubtreeIfNeeded()
            let windows = [first, second]
            #expect(windows.allSatisfy { $0.root.emptySearch.isShown && !$0.root.emptySearch.isHidden })
            let up = windows.map { $0.root.emptyHint.frame }
            Self.with([EmptyPageOptions.searchKey: false]) {
                #expect(windows.allSatisfy { !$0.root.emptySearch.isShown && $0.root.emptySearch.isHidden })
                #expect(zip(windows, up).allSatisfy { $0.root.emptyHint.frame != $1 })
            }
            #expect(windows.allSatisfy { $0.root.emptySearch.isShown && $0.root.emptySearch.alphaValue == 1 })
            #expect(windows.map { $0.root.emptyHint.frame } == up)
        }
    }

    @Test func theGroupSharesThePagesCenter() throws {
        for size in [NSSize(width: 1100, height: 720), NSSize(width: 1401, height: 900), NSSize(width: 560, height: 400)] {
            for onRight in [false, true] {
                for form in [BrowserRootView.SidebarForm.full, .folded, .hidden] {
                    try Self.window(favorites: 12, size: size) { controller in
                        let root = controller.root
                        root.setSidebarForm(form, animated: false)
                        root.setSidebarOnRight(onRight, animated: false)
                        Self.pump(0.1)
                        root.layoutSubtreeIfNeeded()
                        let page = root.cardFrame, at = "\(size) \(form) right \(onRight)", search = root.emptySearch
                        let field = field(controller), mark = letters(controller)
                        let shown = search.favorites.filter { !$0.isHidden }.map { search.convert($0.frame, to: root) }
                        #expect(abs(field.midX - page.midX) <= 0.5, "\(at): \(field) \(page)")
                        #expect(abs(mark.midX - field.midX) <= 0.5, "\(at): \(mark) \(field)")
                        #expect(!shown.isEmpty, "\(at)")
                        for row in Dictionary(grouping: shown, by: \.minY).values {
                            let all = row.dropFirst().reduce(row[0]) { $0.union($1) }
                            #expect(abs(all.midX - field.midX) <= 0.5, "\(at): \(all) \(field)")
                        }
                        #expect(field.minY - mark.maxY == EmptyPagePlan.markGap)
                    }
                }
            }
        }
    }

    @Test func theBarOpensOnTheField() throws {
        // A place it was dragged to is for over a page.
        for (size, position) in [(NSSize(width: 1100, height: 720), [:]), (NSSize(width: 620, height: 420), [:]),
                                 (NSSize(width: 1100, height: 720), ["x": 0.1, "top": 0.7])] as [(NSSize, [String: Double])] {
            try Self.window(size: size, position: position) { controller in
                let rest = field(controller), search = controller.root.emptySearch.field, mark = controller.root.emptyHint
                let markAt = mark.frame, bar = controller.commandBar
                bar.show(mode: .newTab)
                #expect(bar.debugPanelFrame.origin == rest.origin && bar.debugPanelFrame.width == rest.width, "\(size) \(position): \(rest) \(bar.debugPanelFrame)")
                #expect(search.debugPrompt.frame == bar.debugFieldPlaces.text)
                #expect(search.debugIcon.frame == bar.debugFieldPlaces.icon)
                #expect(controller.root.emptySearch.isHidden)
                #expect(!mark.isHidden && mark.frame == markAt)
                bar.debugEscape()
                #expect(!bar.isVisible)
            }
        }
    }

    @Test func theFieldIsTheBarsOwnPanel() throws {
        for color in [SpaceColor.coral, .navy, .snow, .slate] {
            try Self.window(look: { $0 = $0.withDefaultColors(color) }) { controller in
                let rest = try #require(controller.root.emptySearch.field.debugPanel)
                controller.commandBar.show(mode: .newTab)
                let bar = controller.commandBar.debugPanel
                #expect(rest.debugFace == bar.debugFace, "\(color)")
                #expect(rest.radius == bar.radius)
                #expect(rest.layer?.shadowOpacity == 0 && bar.layer?.shadowOpacity == 1)
                controller.commandBar.dismiss()
            }
        }
    }

    @Test func draggingFromTheFieldKeepsNoPlace() throws {
        let kept = ["x": 0.6, "top": 0.4]
        try Self.window(position: kept) { controller in
            let rest = field(controller), bar = controller.commandBar
            bar.show(mode: .newTab)
            bar.debugDrag(60, 90, ending: true)
            #expect(bar.debugPanelFrame.minX == rest.minX + 60 && bar.debugPanelFrame.minY == rest.minY + 90, "\(bar.debugPanelFrame) \(rest)")
            #expect(CommandBarPlacement.load() == .init(centerX: 0.6, top: 0.4))
            bar.dismiss()
            bar.show(mode: .newTab)
            #expect(bar.debugPanelFrame.origin == rest.origin)
            // Near the field it snaps back onto it, and a double-click takes it there.
            bar.debugDrag(5, 5, ending: true)
            #expect(bar.debugPanelFrame.origin == rest.origin)
            bar.debugDrag(60, 90, ending: true)
            bar.debugResetPosition()
            #expect(CommandBarPlacement.load() == .init(centerX: 0.6, top: 0.4))
            bar.dismiss()
        }
    }

    @Test func withAPageOpenOrTheSettingOffTheBarsPlaceIsAsBefore() throws {
        for position in [[:], ["x": 0.6, "top": 0.4]] as [[String: Double]] {
            try Self.window(position: position) { controller in
                let bar = controller.commandBar, root = controller.root
                let usual = CommandBarPlacement(bounds: root.bounds, page: root.cardFrame, minimumHeight: Tokens.Metric.commandBarFieldHeight + 8 + 4 * Tokens.Metric.commandBarRowHeight)
                let expected = usual.origin(for: CommandBarPlacement.load())
                Self.with([EmptyPageOptions.searchKey: false]) {
                    bar.show(mode: .newTab)
                    #expect(bar.debugPanelFrame.origin == expected && bar.debugPanelFrame.width == usual.width, "off \(position)")
                    bar.dismiss()
                }
                let tab = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: controller.tabManager.currentSpaceID)
                controller.tabManager.select(tab)
                Self.pump(0.3)
                #expect(!root.isEmpty && !root.emptySearch.isShown)
                bar.show(mode: .newTab)
                #expect(bar.debugPanelFrame.origin == expected && bar.debugPanelFrame.width == usual.width, "page \(position)")
                bar.dismiss()
            }
        }
    }

    @Test func theBarStandsInForTheField() throws {
        try Self.window { controller in
            let search = controller.root.emptySearch
            for close in [{ controller.commandBar.debugEscape() }, { controller.commandBar.dismiss() }] {
                controller.commandBar.show(mode: .newTab)
                #expect(!search.isShown && search.isHidden)
                close()
                #expect(search.isShown && !search.isHidden && search.alphaValue == 1)
            }
        }
    }

    @Test func aPressOpensTheBarInPlace() throws {
        try Self.window { controller in
            let rest = field(controller)
            #expect(controller.root.emptySearch.field.accessibilityPerformPress())
            #expect(controller.commandBar.isVisible && controller.commandBar.debugFieldHasKeys)
            #expect(controller.commandBar.debugPanelFrame.origin == rest.origin)
        }
    }

    @Test func typingOpensTheBarWithItsFirstCharacter() throws {
        for text in ["z", "7", "é", "拼"] {
            try Self.window { controller in
                let window = try #require(controller.window)
                window.sendEvent(try key(text, in: window))
                #expect(controller.commandBar.isVisible)
                #expect(controller.commandBar.debugState["typed"] as? String == text, "\(text)")
            }
        }
    }

    /// The key that opened the bar reaches its field's editor, and what's composed there after it lands whole.
    @Test func anInputMethodComposesInTheBarAKeyOpened() throws {
        try Self.window { controller in
            let window = try #require(controller.window), none = NSRange(location: NSNotFound, length: 0)
            window.sendEvent(try key("n", in: window))
            let editor = try #require(window.firstResponder as? NSTextView)
            #expect(controller.commandBar.isVisible && editor.string.hasPrefix("n"))
            // The input method takes the key back as its own first letter.
            editor.setMarkedText("n", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            editor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: none)
            #expect(editor.hasMarkedText() && editor.string == "ni")
            Self.pump(0.2)
            #expect(editor.hasMarkedText() && editor.string == "ni", "results arriving leave it alone")
            editor.insertText("你", replacementRange: none)
            #expect(!editor.hasMarkedText())
            #expect(controller.commandBar.debugState["typed"] as? String == "你")
            controller.commandBar.dismiss()
        }
    }

    @Test func shortcutsAndArrowsOpenNothing() throws {
        try Self.window { controller in
            let window = try #require(controller.window)
            for (text, code, flags) in [("\r", 36, []), ("\t", 48, []), (" ", 49, []), ("\u{1b}", 53, []), ("\u{F700}", 126, [.function, .numericPad]),
                                        ("\u{7f}", 51, []), ("j", 38, .control)] as [(String, UInt16, NSEvent.ModifierFlags)] {
                window.sendEvent(try key(text, code: code, flags: flags, in: window))
                #expect(!controller.commandBar.isVisible, "\(code)")
            }
        }
    }

    @Test func theFavoritesAreTheSidebarsInTwoRowsAtMost() throws {
        for count in [0, 3, 12] {
            try Self.window(favorites: count) { controller in
                let profile = controller.tabManager.profile.id
                #expect(controller.root.emptySearch.favorites.map(\.pages) == Library.shared.favoriteTiles(in: profile).map { [$0.0] + $0.partners })
                let shown = controller.root.emptySearch.favorites.filter { !$0.isHidden }
                #expect(shown.map { $0.pages[0].title } == Array(Self.sites.prefix(shown.count)))
                #expect(Set(shown.map(\.frame.minY)).count == min(2, (count + 2) / 3))
                let field = controller.root.emptySearch.field.frame
                #expect(shown.allSatisfy { $0.frame.minX >= field.minX && $0.frame.maxX <= field.maxX })
                // One taken out of the sidebar goes from here at once.
                if let first = shown.first {
                    Library.shared.removeBookmark(first.pages[0].id)
                    #expect(controller.root.emptySearch.favorites.count == count - 1)
                }
            }
        }
    }

    @Test func aFavoriteOpensAndHasItsTilesMenu() throws {
        try Self.window { controller in
            let manager = controller.tabManager, first = try #require(controller.root.emptySearch.favorites.first)
            let menu = try #require(controller.root.emptySearch.onMenu?(first.pages[0]))
            #expect(!menu.items.isEmpty)
            #expect(menu.items.map(\.title) == controller.sidebar.favorites.onMenu?(first.pages[0])?.items.map(\.title))
            #expect(first.onRightClick != nil)
            #expect(first.accessibilityPerformPress())
            let live = try #require(manager.liveTab(of: .pinned(first.pages[0].id)))
            #expect(manager.selectedTab === live)
            Self.pump(0.3)
            #expect(!controller.root.isEmpty && !controller.root.emptySearch.isShown)
        }
    }

    @Test func aPrivateWindowHasTheFieldAlone() throws {
        try Self.window(favorites: 12, isPrivate: true) { controller in
            #expect(controller.root.emptySearch.isShown && controller.root.emptySearch.favorites.isEmpty)
            let rest = field(controller)
            controller.commandBar.show(mode: .newTab)
            #expect(controller.commandBar.debugPanelFrame.origin == rest.origin)
            #expect(controller.root.emptySearch.field.debugPanel?.debugFace == controller.commandBar.debugPanel.debugFace)
            controller.commandBar.dismiss()
        }
    }

    @Test func nothingOverlapsAtAnySize() {
        let widths: [CGFloat] = [90, 110, 100, 130, 120, 90, 160, 100, 80, 120, 100, 90]
        for width in [CGFloat(320), 545, 844, 1500] {
            var before: (mark: Bool, rows: Int) = (false, 0)
            for height in stride(from: CGFloat(80), through: 1200, by: 1) {
                let page = NSRect(x: 240, y: 79, width: width, height: height)
                let plan = EmptyPagePlan.plan(page: page, widths: widths), mark = EmptyPagePlan.showsMark(in: page)
                let all = [plan.field] + plan.favorites + (mark ? [EmptyPagePlan.markFrame(in: page).insetBy(dx: EmptySpaceMark.inkInset, dy: EmptySpaceMark.inkInset)] : [])
                for (i, a) in all.enumerated() {
                    #expect(page.contains(a), "\(page) \(a)")
                    for b in all.dropFirst(i + 1) where a.intersects(b) { Issue.record("\(page): \(a) \(b)") }
                }
                let rows = Set(plan.favorites.map(\.minY)).count
                #expect(rows <= 2 && (mark || rows == 0), "the favorites go first: \(page)")
                #expect(rows >= before.rows && (mark || !before.mark), "a taller page never has less: \(page)")
                before = (mark, rows)
            }
            #expect(before == (true, 2))
        }
        // The whole list under the field, wherever the wordmark leaves room for both.
        for height in stride(from: CGFloat(480), through: 1200, by: 1) {
            #expect(EmptyPagePlan.fieldFrame(in: NSRect(x: 0, y: 0, width: 800, height: height)).minY + CommandBarController.fullHeight <= height, "\(height)")
        }
    }

    /// The words' contrast on what they lie on, at rest, under the pointer and pressed.
    static func worst(_ colors: EmptyPageColors, panel: NSColor, grounds: [NSColor], in look: NSAppearance) -> (prompt: Double, name: Double) {
        func least(_ ink: NSColor, _ fills: [NSColor]) -> Double {
            fills.flatMap { fill in grounds.map { ground in
                let under = EmptyPageColors.blend(fill.resolved(in: look), over: ground.resolved(in: look))
                return Brand.contrast(EmptyPageColors.blend(ink.resolved(in: look), over: under), under)
            } }.min() ?? 0
        }
        return (least(colors.prompt, [panel]), least(colors.name, [colors.tile, colors.tileHover, colors.tilePressed]))
    }

    @Test func theWordsReadOnEverySpace() {
        var least: [String: (Double, String)] = [:]
        for color in SpaceColor.allCases {
            for see in [nil, 0.3, 0.6, 1.0] as [Double?] {
                var space = SpaceInfo(name: "S", color: color)
                space.translucency = see
                for picture in [false, true] {
                    // The window takes the light or dark its space reads in.
                    let looks = [Self.light, Self.dark]
                    for look in looks where picture || see != nil || space.windowAppearance.isDark == look.isDark {
                        let theme = Brand.Theme.of(space), grounds = picture ? [NSColor.black, .white] : theme.washGrounds
                        let (prompt, name) = Self.worst(EmptyPageColors(space: space, isPrivate: false, onPicture: picture), panel: FloatingPanelView.surface(of: theme), grounds: grounds, in: look)
                        let kind = picture ? "picture" : see == nil ? "solid" : "glass"
                        let at = "\(color) \(see ?? 0) \(look.isDark ? "dark" : "light")"
                        for (part, value) in [("prompt", prompt), ("name", name)] {
                            if value < least["\(kind) \(part)"]?.0 ?? 99 { least["\(kind) \(part)"] = (value, at) }
                            #expect(value >= 4.5, "\(kind) \(part) \(at) \(value)")
                        }
                    }
                }
            }
        }
        for look in [Self.light, Self.dark] {
            let (prompt, _) = Self.worst(EmptyPageColors(space: nil, isPrivate: true, onPicture: false), panel: FloatingPanelView.surface(of: .of(nil)), grounds: [Tokens.Color.cardBackground], in: look)
            #expect(prompt >= 4.5)
            least["private \(look.isDark ? "dark" : "light")"] = (prompt, "")
        }
        for (key, value) in least.sorted(by: { $0.key < $1.key }) { print("empty page contrast, \(key): \(value.0) \(value.1)") }
    }

    @Test func theKeyboardReachesTheFieldThenEachFavorite() throws {
        try Self.window { controller in
            let search = controller.root.emptySearch, access = InteractiveView.debugKeyboardAccess
            InteractiveView.debugKeyboardAccess = true
            defer { InteractiveView.debugKeyboardAccess = access }
            controller.window?.recalculateKeyViewLoop()
            var stop: NSView? = search.field
            for next in search.favorites {
                stop = stop?.nextValidKeyView
                #expect(stop === next, "\(String(describing: stop))")
            }
            let read = (search.accessibilityChildren() ?? []).compactMap { ($0 as? NSView)?.accessibilityLabel() }
            #expect(read == [CommandBarController.addressPrompt] + Self.sites.prefix(3))
            #expect(([search.field] + search.favorites).allSatisfy { $0.isAccessibilityElement() && $0.accessibilityRole() == .button })
            // Space on the field opens the bar.
            let window = try #require(controller.window)
            #expect(window.makeFirstResponder(search.field))
            window.sendEvent(try key(" ", code: 49, in: window))
            #expect(controller.commandBar.isVisible)
            #expect(controller.commandBar.debugState["typed"] as? String == "")
            controller.commandBar.dismiss()
        }
    }

    @Test func theChoiceTravelsAndStartsOff() {
        #expect(!EmptyPageOptions.showsSearch)
        #expect(ZigzagBackup.settingKeys.contains(EmptyPageOptions.searchKey))
        #expect(SyncPreferences.owner(EmptyPageOptions.searchKey).carried)
    }

    /// The wordmark the served page draws, measured in the page itself, against the window's own.
    @Test func theServedPagesWordmarkIsWhereTheWindowsIs() async throws {
        for search in [true, false] {
            for size in [NSSize(width: 860, height: 720), NSSize(width: 861, height: 641), NSSize(width: 344, height: 400), NSSize(width: 700, height: 1003), NSSize(width: 700, height: 140)] {
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .nonPersistent()
                configuration.setURLSchemeHandler(HistoryPage.SchemeHandler.shared, forURLScheme: HistoryPage.scheme)
                let page = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
                page.load(URLRequest(url: ViewportPage.blankURL(for: UUID(), isPrivate: false, ground: "FFFFFFFF,000000FF", search: search)))
                var got: [Double] = []
                for _ in 0..<100 where got.isEmpty {
                    try await Task.sleep(for: .milliseconds(50))
                    got = (try? await page.evaluateJavaScript("(()=>{if(document.readyState!=='complete'||!document.querySelector('.mark'))return [];const m=[...document.querySelectorAll('.mark img')].map(i=>i.getBoundingClientRect()).find(r=>r.width>0);return m?[m.left,m.top]:[-1,-1]})()") as? [Double]) ?? []
                }
                try #require(got.count == 2)
                let bounds = NSRect(origin: .zero, size: size), mark = EmptySpaceMark.size
                let want = search ? EmptyPagePlan.markFrame(in: bounds) : NSRect(x: round(bounds.midX - mark.width / 2), y: round(bounds.midY - mark.height / 2), width: mark.width, height: mark.height)
                if search, !EmptyPagePlan.showsMark(in: bounds) { #expect(got == [-1, -1], "\(size)"); continue }
                #expect(got[0] == want.minX && got[1] == want.minY, "\(search) \(size): \(got) \(want)")
            }
        }
    }

    @Test func theSwipesPictureIsTheLivePage() throws {
        try Self.window(favorites: 12) { controller in
            let root = controller.root, live = root.emptySearch
            controller.window?.layoutIfNeeded()
            root.slidePages(share: 1, side: -1, incoming: nil, of: controller.tabManager.currentSpace)
            let picture = root.swipeIncoming.debugSearch
            func places(_ view: EmptyPageSearch) -> [NSRect] {
                ([view.field] + view.favorites.filter { !$0.isHidden }).map { part in part.convert(part.bounds, to: view).offsetBy(dx: view.frame.minX, dy: view.frame.minY) }
            }
            let origin = root.swipeIncoming.frame.origin
            #expect(places(picture).map { $0.offsetBy(dx: origin.x, dy: origin.y) } == places(live))
            #expect(places(live).count > 4)
            #expect(root.swipeIncoming.debugMarkFrame == root.emptyHint.convert(root.emptyHint.bounds, to: nil))
            root.restPages()
        }
    }
}
