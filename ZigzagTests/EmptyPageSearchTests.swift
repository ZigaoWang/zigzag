import AppKit
import Testing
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

    @Test func theFieldIsWhereTheBarOpens() throws {
        for (size, position) in [(NSSize(width: 1100, height: 720), [:]), (NSSize(width: 620, height: 420), [:]),
                                 (NSSize(width: 1100, height: 720), ["x": 0.6, "top": 0.4])] as [(NSSize, [String: Double])] {
            try Self.window(size: size, position: position) { controller in
                let rest = field(controller), search = controller.root.emptySearch.field
                controller.commandBar.show(mode: .newTab)
                let bar = controller.commandBar.debugPanelFrame
                #expect(bar.origin == rest.origin && bar.width == rest.width, "\(size) \(position): \(rest) \(bar)")
                #expect(search.layer?.cornerRadius == controller.commandBar.debugFieldPlaces.radius)
                #expect(search.debugPrompt.frame == controller.commandBar.debugFieldPlaces.text)
                #expect(search.debugIcon.frame == controller.commandBar.debugFieldPlaces.icon)
                #expect(controller.root.emptySearch.isHidden)
                controller.commandBar.debugEscape()
                #expect(controller.root.emptySearch.isShown && !controller.root.emptySearch.isHidden && controller.root.emptySearch.alphaValue == 1)
            }
        }
    }

    @Test func aBarDraggedOffThePageKeepsTheFieldOnIt() throws {
        try Self.window(position: ["x": 0.05, "top": 0.02]) { controller in
            let rest = field(controller), page = controller.root.cardFrame
            #expect(page.contains(rest), "\(rest) in \(page)")
            controller.commandBar.show(mode: .newTab)
            #expect(controller.commandBar.debugPanelFrame.origin == rest.origin)
            controller.commandBar.dismiss()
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

    @Test func nothingOverlapsAtAnySize() {
        let widths: [CGFloat] = [90, 110, 100, 130, 120, 90, 160, 100, 80, 120, 100, 90]
        for height in stride(from: CGFloat(200), through: 1200, by: 1) {
            for width in [CGFloat(320), 545, 844, 1500] {
                let page = NSSize(width: width, height: height)
                let usual = CommandBarPlacement(bounds: NSRect(origin: .zero, size: page), page: NSRect(origin: .zero, size: page), minimumHeight: 200)
                let at = NSRect(origin: usual.origin(for: .standard), size: NSSize(width: usual.width, height: 56))
                for field in [at] + [0.05, 0.3, 0.45, 0.6, 0.9].map({ NSRect(origin: usual.originOnPage(for: .init(centerX: 0.4, top: $0)), size: at.size) }) {
                    let plan = EmptyPagePlan.plan(page: page, field: field, usual: at, widths: widths)
                    let all = [plan.field] + plan.favorites + (plan.showsMark ? [EmptyPagePlan.markInk(in: page)] : [])
                    for (i, a) in all.enumerated() {
                        #expect(NSRect(origin: .zero, size: page).contains(a), "\(page) \(a)")
                        for b in all.dropFirst(i + 1) where a.intersects(b) { Issue.record("\(page) \(field): \(a) \(b)") }
                    }
                    #expect(Set(plan.favorites.map(\.minY)).count <= 2)
                }
            }
        }
    }

    /// The words' contrast on what they lie on, at rest, under the pointer and pressed.
    static func worst(_ colors: EmptyPageColors, grounds: [NSColor], in look: NSAppearance) -> (prompt: Double, name: Double) {
        func least(_ ink: NSColor, _ fills: [NSColor]) -> Double {
            fills.flatMap { fill in grounds.map { ground in
                let under = EmptyPageColors.blend(fill.resolved(in: look), over: ground.resolved(in: look))
                return Brand.contrast(EmptyPageColors.blend(ink.resolved(in: look), over: under), under)
            } }.min() ?? 0
        }
        return (least(colors.prompt, [colors.fieldFill, colors.fieldHover, colors.fieldPressed]), least(colors.name, [colors.tile, colors.tileHover, colors.tilePressed]))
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
                        let (prompt, name) = Self.worst(EmptyPageColors(space: space, isPrivate: false, onPicture: picture), grounds: grounds, in: look)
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
            let (prompt, _) = Self.worst(EmptyPageColors(space: nil, isPrivate: true, onPicture: false), grounds: [Tokens.Color.cardBackground], in: look)
            #expect(prompt >= 4.5)
            least["private \(look.isDark ? "dark" : "light")"] = (prompt, "")
        }
        for (key, value) in least.sorted(by: { $0.key < $1.key }) { print("empty page contrast, \(key): \(value.0) \(value.1)") }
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
