import AppKit
import Testing
import WebKit
@testable import Zigzag

/// What's in a page's place before it shows (#1029): its last picture, else its card on a solid ground in the space's
/// color, never WebKit's white; Zigzag's error page on that card too.
@MainActor @Suite(.serialized)
struct PageSurfaceTests {
    /// What one frame of the window held for a tab.
    struct Look: CustomStringConvertible {
        var ms: Double
        var cover: PageHolder.Cover?
        var alpha: CGFloat
        var shows: Bool
        /// The card is on its own solid ground, as before a page shows; the window's frame shows through it.
        var surface: Bool
        var frame: Bool
        var error: Bool
        var drawn: Bool
        var description: String {
            String(format: "%.0f ms: cover %@, alpha %.0f, shows %@, surface %@, frame %@, error %@, drawn %@", ms, cover.map { "\($0)" } ?? "none", alpha,
                   "\(shows)", "\(surface)", "\(frame)", "\(error)", "\(drawn)")
        }
    }

    final class Watch: NSObject {
        var look: () -> Void = {}
        @objc func tick(_ link: CADisplayLink) { look() }
    }

    /// Every frame for `seconds` after `go`, as `tab`'s card holds it.
    private func frames(of tab: Tab, in controller: BrowserWindowController, seconds: Double, _ go: () -> Void) async throws -> [Look] {
        try await frames(of: { tab }, in: controller, seconds: seconds, go)
    }

    /// The same, for the tab `which` says, made by `go`.
    private func frames(of which: @escaping () -> Tab?, in controller: BrowserWindowController, seconds: Double, _ go: () -> Void) async throws -> [Look] {
        let window = try #require(controller.window), content = try #require(window.contentView)
        var looks: [Look] = []
        let start = CACurrentMediaTime()
        func look() {
            guard let tab = which(), let page = tab.webView, controller.root.card.webView === page else { return }
            looks.append(Look(ms: (CACurrentMediaTime() - start) * 1000, cover: tab.pageHolder?.covering, alpha: page.alphaValue,
                              shows: tab.pageShows, surface: Self.isSolid(controller.root.card, for: tab),
                              frame: controller.root.card.showsFrame, error: tab.showsErrorDocument, drawn: tab.hasDrawnPage))
        }
        let watch = Watch()
        watch.look = look
        let link = content.displayLink(target: watch, selector: #selector(Watch.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        go()
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        look()
        try await Task.sleep(for: .seconds(seconds))
        return looks
    }

    /// `card` stands on the ground a page not shown yet has: the space's own color, solid, nothing showing through it.
    static func isSolid(_ card: PageCardView, for tab: Tab) -> Bool {
        guard card.showsSurface, !card.showsFrame, card.debugSurface.layer?.backgroundColor?.alpha == 1 else { return false }
        let wanted = LoadingCardView.ground(of: Library.shared.space(tab.spaceID), isPrivate: tab.isPrivate)
        return [false, true].allSatisfy { hex(card.debugGroundColor, dark: $0) == hex(wanted, dark: $0) }
    }

    /// No frame shows WebKit's blank page: the web view is unseen until something of its page is there, and while it
    /// is, a picture covers it or the card is on its own ground. The window's frame never shows through.
    private func noWhite(_ looks: [Look], _ what: String) {
        for look in looks {
            #expect(look.shows || look.alpha == 0, "\(what): a page not shown yet was visible at \(look)")
            if !look.shows, look.cover != .picture {
                #expect(look.surface, "\(what): off the card's ground at \(look)")
            }
            #expect(!look.frame, "\(what): the window's frame showed through at \(look)")
        }
    }

    private func window(_ manager: TabManager, dark: Bool) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.window?.orderBack(nil)
        return controller
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async throws {
        let start = Date()
        while !condition(), Date().timeIntervalSince(start) < seconds { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// A tab woken from sleep: its picture of the page stands in from the first frame until the page has drawn, then
    /// the page at once; nothing white in between.
    @Test(arguments: [false, true])
    func aWokenTabShowsItsPictureUntilItsPageHasDrawn(dark: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let color = dark ? "16181d" : "d0e8ff"
        let sleeper = Tab(url: address.appendingPathComponent("\(color)/late"), title: "Sleeper", spaceID: space)
        let other = Tab(url: address.appendingPathComponent("ffe0c0"), title: "Other", spaceID: space)
        manager.adopt([sleeper, other], in: space)
        manager.select(sleeper)
        let controller = window(manager, dark: dark)
        defer { controller.window?.close() }
        try await until { sleeper.pageShows && sleeper.webView?.isLoading == false }
        try await Task.sleep(for: .milliseconds(1200))
        manager.select(other)
        try await until { sleeper.pictured != nil }
        #expect(sleeper.pictured != nil, "pictured as it was left")
        sleeper.suspend(because: "test", chosen: true)
        try await until { sleeper.webView == nil }
        #expect(sleeper.isAsleep)

        let looks = try await frames(of: sleeper, in: controller, seconds: 1.6) { manager.select(sleeper) }
        #expect(looks.first?.cover == .picture, "the first frame: \(looks.first.map { "\($0)" } ?? "none")")
        #expect(PageHolder.debugLastDecline == nil, "declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
        // The picture goes only as the page shows.
        #expect(looks.filter { $0.cover == .picture }.count >= 3, "the picture went at once")
        #expect(looks.filter { $0.cover == .picture }.allSatisfy { !$0.shows }, "the picture stayed over a page already shown")
        let went = looks.first { $0.cover == nil }
        #expect(went?.shows == true && went?.alpha == 1, "the page as the picture went: \(went.map { "\($0)" } ?? "never")")
        #expect(looks.last?.cover == nil && looks.last?.shows == true)
        // With a picture, the card is the page's card, in the page's color.
        #expect(looks.allSatisfy { !$0.surface && !$0.frame }, "the card left the page's color over a pictured page")
        noWhite(looks, "woken")
    }

    /// A page opened in front, or a woken one with no picture: its card, solid in the space's color, light or dark, with
    /// a card's edge and shadow, until the page has drawn; in a private window, the plain private card. On clear glass
    /// too, where nothing shows through.
    @Test(arguments: [false, true], [false, true])
    func aPageNotShownYetShowsTheSpacesSurface(dark: Bool, isPrivate: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate() }
        let first = Tab(url: address.appendingPathComponent("ffe0c0"), title: "First", spaceID: space)
        manager.adopt([first], in: space)
        manager.select(first)
        let controller = window(manager, dark: dark)
        defer { controller.window?.close() }
        try await until { first.pageShows && first.webView?.isLoading == false }
        let what = "\(dark ? "dark" : "light")\(isPrivate ? " private" : "")"

        // Opened in front, its site 3 s slow.
        var opened: Tab?
        let looks = try await frames(of: { opened }, in: controller, seconds: 0.8) {
            opened = manager.newTab(url: address.appendingPathComponent("d0e8ff/slow"), select: true)
        }
        let tab = try #require(opened)
        #expect(!looks.isEmpty)
        noWhite(looks, "\(what) opened")
        #expect(!tab.pageShows && tab.showsSpaceSurface, "\(what): the page counted as shown before it came")
        #expect(tab.webView?.alphaValue == 0)
        #expect(controller.root.card.webView === tab.webView)
        let card = controller.root.card
        #expect(Self.isSolid(card, for: tab), "\(what): the card's ground")
        // The edge and shadow of a card with a page.
        #expect((card.layer?.shadowOpacity ?? 0) > 0, "\(what): no shadow")
        #expect(controller.root.card.pageColor == nil, "\(what): the card took a page color")
        if isPrivate {
            #expect(PageSurfaceTests.hex(controller.root.card.debugGroundColor, dark: dark) == PageSurfaceTests.hex(Tokens.Color.cardBackground, dark: dark))
        } else {
            // Of the space's hue, close to a page's depth: never plain white, never light at night.
            let ground = try #require(card.debugGroundColor.resolved(in: dark ? .init(named: .darkAqua)! : .init(named: .aqua)!).usingColorSpace(.sRGB))
            #expect(PageSurfaceTests.hex(card.debugGroundColor, dark: dark) != "ffffff")
            #expect(dark ? Brand.relativeLuminance(ground) < 0.03 : Brand.relativeLuminance(ground) > 0.8, "\(what): \(ground)")
        }
        try await until { tab.pageShows }
        #expect(tab.pageShows && tab.webView?.alphaValue == 1, "\(what): the page never showed")
        #expect(!card.showsFrame && !card.showsSurface && !tab.showsSpaceSurface)
        #expect(PageSurfaceTests.hex(controller.root.card.pageColor, dark: dark) == "d0e8ff", "\(what): the card's color once the page came")

        // Woken with no picture: its card alone too.
        manager.select(first)
        try await Task.sleep(for: .milliseconds(300))
        tab.suspend(because: "test", chosen: true)
        try await until { tab.webView == nil }
        tab.debugUseSnapshot(nil)
        let woken = try await frames(of: tab, in: controller, seconds: 0.5) { manager.select(tab) }
        #expect(woken.first?.cover == .surface, "\(what): woken with no picture: \(woken.first.map { "\($0)" } ?? "none")")
        noWhite(woken, "\(what) woken")
    }

    /// A link followed in the same tab: the page before stays as WebKit keeps it, with nothing over it.
    @Test func aLinkInTheSameTabKeepsThePageBefore() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: address.appendingPathComponent("ffe0c0"), title: "Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        try await until { tab.pageShows && tab.webView?.isLoading == false }
        let looks = try await frames(of: tab, in: controller, seconds: 1.2) {
            _ = tab.load(address.appendingPathComponent("d0e8ff/slow"))
        }
        #expect(!looks.isEmpty)
        #expect(looks.allSatisfy { $0.shows && $0.alpha == 1 && $0.cover == nil && !$0.surface && !$0.frame }, "\(looks.first { !$0.shows || $0.alpha != 1 || $0.surface || $0.frame }.map { "\($0)" } ?? "")")
    }

    /// A page that can't load: Zigzag's error page lies on the card the page was waited for on, with no ground of its own and dark
    /// pages leaving it alone; a page arriving after it is unseen until drawn. Nothing white between them.
    @Test(arguments: [false, true])
    func anErrorPageLiesOnTheSpacesSurface(dark: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        // A port nothing listens on: refused at once.
        let closed = try NWListenerPort.free()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = Tab(url: address.appendingPathComponent("ffe0c0"), title: "First", spaceID: space)
        manager.adopt([first], in: space)
        manager.select(first)
        let controller = window(manager, dark: dark)
        defer { controller.window?.close() }
        try await until { first.pageShows && first.webView?.isLoading == false }

        var opened: Tab?
        let failing = try #require(URL(string: "http://127.0.0.1:\(closed)/"))
        let opening = try await frames(of: { opened }, in: controller, seconds: 1) { opened = manager.newTab(url: failing, select: true) }
        let tab = try #require(opened)
        noWhite(opening, "loading to the error page")
        #expect(opening.allSatisfy { $0.surface }, "a frame off the surface on the way to the error page")
        try await until { tab.showsErrorDocument && tab.pageShows }
        #expect(tab.showsErrorDocument, "no error page came")
        let page = try #require(tab.webView)
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.alphaValue == 1)
        #expect(Self.isSolid(controller.root.card, for: tab), "the error page's card left the ground")
        #expect(WebKitPrivateAPI.drawsBackground(of: page) != true, "WebKit drew its own ground under the error page")
        #expect(page.appearance == nil, "the error page didn't follow its window")
        let ground = try await page.callAsyncJavaScript("return [getComputedStyle(document.documentElement).backgroundColor, getComputedStyle(document.body).backgroundColor, document.documentElement.getAttribute('data-darkreader-mode')]", contentWorld: .page) as? [Any]
        #expect((ground?[0] as? String) == "rgba(0, 0, 0, 0)" && (ground?[1] as? String) == "rgba(0, 0, 0, 0)", "the error page's ground: \(String(describing: ground))")
        #expect(ground?[2] is NSNull, "dark pages darkened the error page")

        // Try Again where the site answers now: the surface stays until the page draws, then the page.
        let looks = try await frames(of: tab, in: controller, seconds: 1.5) {
            _ = tab.load(address.appendingPathComponent("d0e8ff/late"))
        }
        try await until { tab.pageShows && !tab.showsErrorDocument }
        #expect(!tab.showsErrorDocument && tab.pageShows)
        #expect(!controller.root.card.showsFrame && !controller.root.card.showsSurface)
        // Every frame: the error page on the card's ground, that alone, or the page.
        for look in looks {
            #expect(!look.frame && look.surface || (look.shows && !look.error), "a frame off the surface before the page came: \(look)")
            #expect(look.shows || look.alpha == 0, "a page not shown yet was visible: \(look)")
        }
        #expect(looks.contains { !$0.shows && !$0.error }, "the page after the error page was never held until drawn")
    }

    /// What a kept picture is of goes into its file and comes back out, for the picture to stand in after a relaunch
    /// only for that page.
    @Test func aKeptPictureSaysWhatItIsOf() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kept-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let kept = SnapshotStore.Kept(url: URL(string: "https://example.com/a?b=1"), dark: true)
        let file = folder.appendingPathComponent("a.jpg")
        SnapshotStore.writeJPEG(image, to: file, about: kept)
        #expect(SnapshotStore.readAbout(file) == kept)
        let plain = folder.appendingPathComponent("b.jpg")
        SnapshotStore.writeJPEG(image, to: plain)
        #expect(SnapshotStore.readAbout(plain) == nil)
    }

    /// A custom color light in a dark Mac, and a deep one in a light Mac: the window takes the color's own light or dark,
    /// so everything on its frame reads there: the sidebar's words at 4.5:1, its icons at 3:1. Folded too.
    /// A private window is dark on its own dark gray, whatever its space's color.
    @Test(arguments: [false, true], [false, true])
    func theSidebarReadsOnACustomColorAgainstTheMacsMode(light: Bool, isPrivate: Bool) async throws {
        let mac = NSApp.appearance
        NSApp.appearance = NSAppearance(named: light ? .darkAqua : .aqua)
        defer { NSApp.appearance = mac }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        func all(_ view: NSView) -> [NSView] { view.isHidden || view.alphaValue < 0.05 ? [] : [view] + view.subviews.flatMap(all) }
        for hue in [0.03, 0.15, 0.35, 0.6, 0.8] {
            var space = Library.shared.addSpace(name: "Custom", color: .graphite).withDefaultColors(.graphite)
            space.hue = hue
            space.tint = nil
            space.brightness = light ? 0.15 : 0.85
            Library.shared.setLook(space)
            space = try #require(Library.shared.space(space.id))
            let manager = TabManager(spaceID: space.id, isPrivate: isPrivate)
            defer { manager.invalidate() }
            let tabs = ["First", "Second"].map { Tab(url: URL(string: "about:blank"), title: $0, spaceID: space.id) }
            manager.adopt(tabs, in: space.id)
            manager.select(tabs[0])
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
            defer { controller.window?.close() }
            controller.window?.orderBack(nil)
            for folded in [false, true] {
                if folded { controller.root.setSidebarForm(.folded, animated: false) }
                try await Task.sleep(for: .milliseconds(300))
                controller.root.layoutSubtreeIfNeeded()
                let look = try #require(controller.window).effectiveAppearance
                #expect(look.isDark == (isPrivate || !light), "hue \(hue): the window is \(look.isDark ? "dark" : "light")")
                var ground = NSColor.white
                look.performAsCurrentDrawingAppearance { ground = (isPrivate ? SpaceColor.graphite.background : space.background).usingColorSpace(.sRGB) ?? ground }
                func ratio(_ ink: NSColor, _ view: NSView) -> Double {
                    var c = ink
                    view.effectiveAppearance.performAsCurrentDrawingAppearance { c = ink.usingColorSpace(.sRGB) ?? ink }
                    let a = c.alphaComponent * view.alphaValue
                    let laid = NSColor(srgbRed: c.redComponent * a + ground.redComponent * (1 - a), green: c.greenComponent * a + ground.greenComponent * (1 - a),
                                       blue: c.blueComponent * a + ground.blueComponent * (1 - a), alpha: 1)
                    return Brand.contrast(laid, ground)
                }
                let views = all(controller.sidebar)
                let words = views.compactMap { $0 as? NSTextField }.filter { !$0.stringValue.isEmpty && $0.frame.width > 1 && $0.textColor != nil }
                let icons = views.compactMap { $0 as? IconButton }.filter { $0.isEnabled && $0.image != nil || $0.isEnabled && !$0.symbol.isEmpty }
                #expect(folded || words.count >= 3, "hue \(hue): \(words.count) words")
                #expect(!icons.isEmpty, "hue \(hue): no icons")
                for word in words { #expect(ratio(word.textColor ?? .clear, word) >= 4.5, "hue \(hue) \(word.stringValue): \(ratio(word.textColor ?? .clear, word))") }
                for dot in views.compactMap({ $0 as? SpaceDotView }) where !dot.isSelected && dot.icon == nil && dot.initialOf == nil {
                    let ink = try #require(dot.inkLayers.first?.backgroundColor.flatMap(NSColor.init(cgColor:)))
                    #expect(ratio(ink, dot) >= 3, "hue \(hue): a dot at \(ratio(ink, dot))")
                }
                for icon in icons { #expect(ratio(icon.tint, icon) >= 3, "hue \(hue) \(icon.symbol): \(ratio(icon.tint, icon))") }
            }
        }
    }

    /// A gradient's words are light or dark as its window is, wherever its two ends fall.
    @Test func aGradientsWordsAgreeWithItsWindow() {
        for hue in stride(from: 0.0, to: 1.0, by: 0.25) {
            for (from, to) in [(0.2, 0.9), (0.9, 0.2), (0.5, 0.75), (0.45, 0.9), (0.6, 0.6)] {
                var space = SpaceInfo(name: "Gradient", color: .sky)
                space.hue = hue
                space.hue2 = hue + 0.1
                space.brightness = from
                space.brightness2 = to
                #expect((SpaceInfo.readable(on: Brand.Theme.of(space).inkGrounds) == "light") == (space.readableAppearance == "light"), "\(hue) \(from) to \(to)")
            }
        }
    }

    /// Mid-swipe, a page with nothing to show yet is its card on its space's ground, saying what it says once landed, in
    /// the same place; one with a picture is that.
    @Test func aSwipeDrawsAPageNotLoadedYetAsTheSurface() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let home = Library.shared.addSpace(name: "Home", color: .sky), work = Library.shared.addSpace(name: "Work", color: .ink)
        let manager = TabManager(spaceID: home.id)
        defer { manager.invalidate() }
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let first = Tab(url: address.appendingPathComponent("ffe0c0"), title: "First", spaceID: home.id)
        let late = Tab(url: address.appendingPathComponent("d0e8ff/slow"), title: "Late", spaceID: work.id)
        manager.adopt([first], in: home.id)
        manager.adopt([late], in: work.id)
        manager.select(first)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        let root = controller.root
        root.slidePages(share: 0.5, side: -1, incoming: late, of: work)
        let ground = LoadingCardView.ground(of: Library.shared.space(work.id), isPrivate: false)
        var coming = try #require(root.swipeIncoming.debugLoadingCard)
        #expect(!root.swipeIncoming.showsFrame && !coming.isHidden && root.swipeIncoming.debugGround == coming.cgColor(ground), "a page never loaded slid in on another ground")
        #expect(coming.debugStage == .nothing && coming.debugAlphas.content == 0, "asleep, nothing is waited for yet")
        root.restPages()
        try await until(3) { coming.isHidden }
        #expect(coming.isHidden, "left on the picture once it was home")
        // On its way behind the others for a while: its name is there as it slides, and stays as it lands.
        late.ensureWebView()
        late.debugWaited(2)
        root.slidePages(share: 0.5, side: -1, incoming: late, of: work)
        coming = try #require(root.swipeIncoming.debugLoadingCard)
        #expect(coming.debugStage == .name && coming.debugAlphas.content == 1 && !coming.debugIsFading)
        root.swipeIncoming.layoutSubtreeIfNeeded()
        let slid = coming.convert(coming.debugIconFrame, to: root.swipeIncoming), size = root.swipeIncoming.frame.size
        let slidOn = root.swipeIncoming.debugGround
        #expect(coming.debugGround == nil, "the ground is laid twice, which thickens the card's corners")
        root.restPages()
        manager.switchToSpace(work.id)
        manager.select(late)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.webView != nil && root.card.webView === late.webView)
        let landed = try #require(root.card.debugLoadingCard)
        #expect(landed.debugStage == .name && landed.debugAlphas.content == 1 && !landed.debugIsFading, "the name came again as it landed")
        #expect(slidOn != nil && landed.debugGround == slidOn && root.card.frame.size == size)
        #expect(landed.convert(landed.debugIconFrame, to: root.card) == slid, "the icon moved as it landed: \(slid)")
        #expect(late.showsSpaceSurface && Self.isSolid(root.card, for: late), "landed: page shown \(late.pageShows), covered as \(late.pageHolder?.covering.map { "\($0)" } ?? "nothing")")
        manager.switchToSpace(home.id)
        late.debugTakePicture(NSImage(size: NSSize(width: 40, height: 40), flipped: false) { NSColor.red.setFill(); $0.fill(); return true })
        late.suspend(because: "test", chosen: true)
        try await until { late.webView == nil }
        root.slidePages(share: 0.5, side: -1, incoming: late, of: work)
        #expect(!root.swipeIncoming.showsFrame && root.swipeIncoming.debugLoadingCard?.isHidden != false, "a pictured page slid in as one still coming")
        root.restPages()
        // Its web view made ahead, still out of sight and with nothing of the page: the same.
        late.ensureWebView()
        #expect(!late.pageShows && late.webView?.window == nil && !late.comesOnSurface && late.restingPageColor != nil)
        root.slidePages(share: 0.5, side: -1, incoming: late, of: work)
        #expect(!root.swipeIncoming.showsFrame && root.swipeIncoming.debugLoadingCard?.isHidden != false, "a pictured page already waking slid in as one still coming")
        root.restPages()
    }

    /// An error page's picture is kept for its thumbnail but never stands in for the page at its address, on a switch or
    /// a wake.
    @Test func anErrorPagesPictureNeverStandsInForThePage() async throws {
        let closed = try NWListenerPort.free()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let failing = Tab(url: URL(string: "http://127.0.0.1:\(closed)/"), title: "Failing", spaceID: space)
        let other = Tab(url: URL(string: "about:blank"), title: "Other", spaceID: space)
        manager.adopt([failing, other], in: space)
        manager.select(failing)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        try await until { failing.showsErrorDocument && failing.pageShows }
        try await Task.sleep(for: .milliseconds(300))
        manager.select(other)
        try await until { failing.snapshot != nil && !failing.isTakingPicture }
        #expect(failing.snapshot != nil && failing.pictured == nil)
        manager.select(failing)
        #expect(failing.pageHolder?.covering != .picture, "the error page's picture lay over it on a switch")
        manager.select(other)
        failing.suspend(because: "test", chosen: true)
        try await until { failing.webView == nil }
        manager.select(failing)
        #expect(failing.pageHolder?.covering == .surface, "woken, covered as \(failing.pageHolder?.covering.map { "\($0)" } ?? "nothing")")
    }

    /// A see-through picture kept on disk lies on the color it's given.
    @Test func aSeeThroughPictureIsKeptOnItsColor() throws {
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let clear = try #require(context.makeImage())
        let laid = try #require(SnapshotStore.laid(clear, on: NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1).cgColor))
        let bytes = try #require(laid.dataProvider?.data as Data?)
        #expect(bytes[0] == 255 && abs(Int(bytes[1]) - 128) <= 1 && bytes[2] == 0, "\(Array(bytes.prefix(4)))")
    }

    /// On a card with no frame showing through (a private window, Zigzag Mini), the error page's words follow the card's
    /// light or dark, whatever its space's color.
    @Test func anErrorPageOnAPlainCardFollowsTheCard() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var space = Library.shared.addSpace(name: "Light", color: .sky)
        space.hue = 0.03
        space.brightness = 0.1
        Library.shared.setLook(space)
        for mini in [false, true] {
            let tab = Tab(url: URL(string: "about:blank"), title: "Private", spaceID: space.id)
            if mini { tab.isOutsideTabList = true } else { tab.privateStore = .nonPersistent() }
            let page = tab.ensureWebView()
            defer { tab.close() }
            let night = try #require(ErrorPage.style(for: page).range(of: "prefers-color-scheme: dark) { :root { --accent", options: .backwards).map { ErrorPage.style(for: page)[$0.lowerBound...] })
            let text = try #require(night.range(of: "--text: rgba(", options: .backwards)).upperBound
            #expect(night[text...].hasPrefix("255,255,255"), "\(mini ? "Mini" : "private"): \(night[text...].prefix(24))")
        }
    }

    /// A pop-up's page has nothing of Zigzag's behind it: its error page keeps a ground of its own.
    @Test func aPopUpsErrorPageKeepsItsGround() {
        #expect(!ErrorPage.style(for: WKWebView()).contains("transparent; }"))
    }

    /// The space's color changes under an error page: its words follow at once.
    @Test func anErrorPagesWordsFollowTheSpacesColor() async throws {
        let closed = try NWListenerPort.free()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var space = Library.shared.addSpace(name: "Changing", color: .sky)
        space.hue = 0.03
        space.brightness = 0.1
        Library.shared.setLook(space)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "http://127.0.0.1:\(closed)/"), title: "Failing", spaceID: space.id)
        manager.adopt([tab], in: space.id)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await until { tab.showsErrorDocument && tab.pageShows }
        let page = try #require(tab.webView)
        func red() async throws -> Double {
            let color = try await page.evaluateJavaScript("getComputedStyle(document.querySelector('h1')).color") as? String ?? ""
            return color.drop { !$0.isNumber }.split(separator: ",").first.flatMap { Double($0) } ?? -1
        }
        let day = try await red()
        #expect(day >= 0 && day < 110, "on a light color: \(day)")
        space.brightness = 0.9
        Library.shared.setLook(space)
        controller.root.paint(space, isPrivate: false, animated: false)
        var night = 0.0
        for _ in 0..<50 where night < 200 { try await Task.sleep(for: .milliseconds(40)); night = try await red() }
        #expect(night > 200, "on a deep one: \(night)")
    }

    /// A page that never answers: Stop takes its picture away at once, leaving its card with the site's name, and a click
    /// goes to the page under it meanwhile. Left and come back to quickly, the picture stands in again.
    @Test func aPictureOfAPageThatNeverComesLetsGo() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let sleeper = Tab(url: address.appendingPathComponent("d0e8ff/slow"), title: "Sleeper", spaceID: space)
        let other = Tab(url: address.appendingPathComponent("ffe0c0"), title: "Other", spaceID: space)
        manager.adopt([sleeper, other], in: space)
        manager.select(sleeper)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        try await until { sleeper.pageShows && sleeper.webView?.isLoading == false }
        try await Task.sleep(for: .milliseconds(500))
        manager.select(other)
        try await until { sleeper.pictured != nil }
        sleeper.suspend(because: "test", chosen: true)
        try await until { sleeper.webView == nil }
        manager.select(sleeper)
        let holder = try #require(sleeper.pageHolder), page = try #require(sleeper.webView)
        #expect(holder.covering == .picture)
        let hit = holder.hitTest(NSPoint(x: holder.frame.midX, y: holder.frame.midY))
        #expect(hit === page || hit?.isDescendant(of: page) == true, "the picture took the click: \(String(describing: hit))")
        // Away and back, three times in a row: still the page's own picture.
        let good = try #require(Self.middle(sleeper.wakePicture))
        #expect(good != "fff", "the page's picture is blank")
        for _ in 0..<3 {
            manager.select(other)
            #expect(holder.coverView == nil && controller.root.card.webView === other.webView)
            manager.select(sleeper)
            #expect(holder.covering == .picture && !controller.root.card.showsFrame && !controller.root.card.showsSurface)
            #expect(Self.middle(sleeper.wakePicture) == good, "a picture of something else: \(Self.middle(sleeper.wakePicture) ?? "none")")
        }
        // Long enough for the card to say its name at once.
        sleeper.debugWaited(1)
        sleeper.stopLoading()
        #expect(holder.coverView == nil, "the picture stayed after Stop")
        let card = try #require(controller.root.card.debugLoadingCard)
        #expect(Self.isSolid(controller.root.card, for: sleeper) && !card.isHidden && card.tab === sleeper, "a blank card after Stop")
        #expect(card.debugStage == .name && card.debugWords.name == AddressView.name(of: sleeper.url) && !card.debugWords.name.isEmpty)
        #expect(PageHolder.unshownPictureLimit <= 15)
    }

    /// A split's sleeping pages woken together: each has its own picture or the surface in its own card.
    @Test func aWokenSplitCoversEachPageInItsOwnCard() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let panes = ["d0e8ff/late", "e0ffd0/late"].map { Tab(url: address.appendingPathComponent($0), title: $0, spaceID: space) }
        // Come from a split of the same shape, so the cards are at their places from the first frame.
        let others = ["ffe0c0", "ffe0f0"].map { Tab(url: address.appendingPathComponent($0), title: $0, spaceID: space) }
        let other = others[0]
        manager.adopt(panes + others, in: space)
        manager.makeSplit(panes[0], with: panes[1])
        manager.makeSplit(others[0], with: others[1])
        manager.select(panes[0])
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        try await until { panes.allSatisfy { $0.pageShows && $0.webView?.isLoading == false } }
        try await Task.sleep(for: .milliseconds(500))
        for pane in panes { pane.captureSnapshot() }
        try await until { panes.allSatisfy { $0.pictured != nil } }
        manager.select(other)
        try await until { others.allSatisfy { $0.pageShows } }
        try await Task.sleep(for: .milliseconds(500))
        try await until { panes.allSatisfy { $0.pictured != nil && !$0.isTakingPicture } }
        panes.forEach { $0.suspend(because: "test", chosen: true) }
        try await until { panes.allSatisfy { $0.webView == nil } }
        // The second has lost its picture.
        panes[1].debugUseSnapshot(nil)
        manager.select(panes[0])
        #expect(panes.allSatisfy { !$0.pageShows && $0.webView?.alphaValue == 0 }, "a page not shown yet was visible")
        for _ in 0..<2 {
            controller.root.paneCards.forEach { $0.needsLayout = true }
            controller.window?.contentView?.layoutSubtreeIfNeeded()
        }
        let cards = controller.root.paneCards.filter { !$0.isHidden }
        try #require(cards.count == 2)
        let byTab = Dictionary(uniqueKeysWithValues: cards.compactMap { card in card.header.tab.map { ($0.id, card) } })
        #expect(byTab[panes[0].id]?.showsFrame == false && byTab[panes[0].id]?.showsSurface == false && panes[0].pageHolder?.covering == .picture, "covered as \(panes[0].pageHolder?.covering.map { "\($0)" } ?? "nothing"), page \(panes[0].webView?.frame.size ?? .zero), picture \(panes[0].wakePicture.map { "\($0.width)x\($0.height)" } ?? "none") of \(panes[0].wakePictured?.url?.path ?? "nothing"), dark \(String(describing: panes[0].wakePictured?.dark))")
        #expect(byTab[panes[1].id].map { Self.isSolid($0, for: panes[1]) } == true && panes[1].pageHolder?.covering == .surface)
        try await until { panes.allSatisfy { $0.pageShows } }
        try await Task.sleep(for: .milliseconds(100))
        #expect(cards.allSatisfy { !$0.showsFrame && !$0.showsSurface } && panes.allSatisfy { $0.pageHolder?.coverView == nil })
    }

    /// An error page in a page of `size`, its words `title` and so on read from the page.
    private func errorPage(_ size: NSSize, url: String = "https://example.com/some/page", code: Int = NSURLErrorServerCertificateUntrusted,
                           _ body: (WKWebView, (String) async throws -> [Double]) async throws -> Void) async throws {
        let page = WKWebView(frame: NSRect(origin: .zero, size: size))
        let host = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = page
        host.orderBack(nil)
        defer { host.close() }
        let html = ErrorPage.html(error: NSError(domain: NSURLErrorDomain, code: code), url: try #require(URL(string: url)), canGoBack: true,
                                  proceedLink: URL(string: "https://example.com/"), style: ErrorPage.style(theme: .brand), nonce: "n")
        page.loadHTMLString(html, baseURL: nil)
        try await Task.sleep(for: .milliseconds(100))
        try await until { !page.isLoading }
        try await body(page) { script in
            (try await page.evaluateJavaScript(script) as? [NSNumber] ?? []).map(\.doubleValue)
        }
    }

    private static let above = "['h1', '.site', '.message', '.actions', '.prominent', '#toggle'].flatMap(q => { const r = document.querySelector(q).getBoundingClientRect(); return [r.x, r.y, r.width, r.height]; })"

    /// Details open from its button, by keyboard as by click, under the actions: nothing above moves or widens, and the
    /// button says whether they're open.
    @Test func detailsOpenWithoutMovingThePage() async throws {
        for size in [NSSize(width: 860, height: 720), NSSize(width: 428, height: 700), NSSize(width: 860, height: 300)] {
            for code in [NSURLErrorServerCertificateUntrusted, NSURLErrorTimedOut] {
                try await errorPage(size, code: code) { page, read in
                    let shut = try await read(Self.above)
                    #expect(shut.count == 24)
                    let said = "[+(document.getElementById('toggle').getAttribute('aria-expanded') === 'true'), +!document.getElementById('details').hidden]"
                    #expect(try await read(said) == [0, 0])
                    #expect(try await read("(document.getElementById('toggle').click(), scrollTo(0, 0), \(said))") == [1, 1])
                    #expect(try await read(Self.above) == shut, "\(size) \(code)")
                    // All of it can be reached, and none of it runs past the page's sides.
                    let end = try await read("(() => { const r = document.getElementById('details').getBoundingClientRect(); return [r.left, r.right, r.bottom, document.documentElement.scrollHeight, document.documentElement.scrollWidth, innerWidth]; })()")
                    try #require(end.count == 6)
                    #expect(end[0] >= 0 && end[1] <= end[5] && end[2] <= end[3] + 1 && end[4] <= end[5], "\(size) \(code): \(end)")
                    #expect(try await read("(document.getElementById('toggle').click(), \(said))") == [0, 0])
                    // Tab reaches every control in the order they're read: the first action, the other, Details.
                    let order = try await page.evaluateJavaScript("[...document.querySelectorAll('button, a')].filter(e => e.offsetParent && e.tabIndex >= 0).map(e => e.dataset.action || e.id).join(' ')") as? String
                    #expect(order == (code == NSURLErrorTimedOut ? "try-again go-back toggle" : "go-back try-again toggle"), "\(order ?? "")")
                }
            }
        }
    }

    /// Copy copies what the system said and says Copied for a moment, then Copy again; pressed twice, one moment from
    /// the second press. What's beside it stays put.
    @Test func copySaysCopiedForAMoment() async throws {
        try await errorPage(NSSize(width: 860, height: 720)) { page, _ in
            // Nothing reaches the Mac's clipboard, and the timers run by hand.
            let result = try await page.evaluateJavaScript("""
            (() => {
              document.getElementById('toggle').click();
              const button = document.getElementById('copy'), timers = new Map(), said = [button.textContent];
              const beside = () => document.querySelector('.anyway').getBoundingClientRect().x, place = beside();
              let last = 0, copied = '';
              document.execCommand = what => { copied = what + ' ' + getSelection(); return true; };
              window.setTimeout = run => { timers.set(++last, run); return last; };
              window.clearTimeout = id => { timers.delete(id); };
              for (let i = 0; i < 2; i++) { button.click(); said.push(button.textContent); }
              said.push(timers.size, Math.abs(beside() - place) < 0.5 ? 'still' : 'moved');
              timers.forEach(run => run());
              said.push(button.textContent);
              // Where Copy is the longer word, as in German.
              const words = button.parentElement.dataset;
              words.word = button.textContent = 'Kopieren';
              words.done = 'Kopiert';
              const long = beside();
              button.click();
              said.push(button.textContent, Math.abs(beside() - long) < 0.5 ? 'still' : 'moved');
              return [said.join(' '), copied];
            })()
            """) as? [String]
            let got = try #require(result)
            try #require(got.count == 2)
            #expect(got[0] == "Copy Copied Copied 1 still Copy Kopiert still")
            #expect(got[1].hasPrefix("copy ") && got[1].contains("NSURLErrorDomain -1202") && got[1].contains("https://example.com/some/page"), "\(got[1])")
        }
    }

    /// The path to a setting stays on one line however wide the page is, in Chinese, which breaks between any two characters.
    @Test func thePathToASettingStaysOnOneLine() async throws {
        let messages = [("zh-Hans", "请检查网络连接，或在“设置 › 网络”中选择其他服务器，然后重试。"),
                        ("zh-Hant", "請檢查網路連線，或在「設定 › 網路」中選擇其他伺服器，然後再試一次。")]
        try await errorPage(NSSize(width: 860, height: 700)) { _, read in
            for (language, message) in messages {
                let lines = try await read("""
                (() => {
                  document.documentElement.lang = '\(language)';
                  const message = document.querySelector('.message'), lines = [];
                  message.innerHTML = '\(ErrorPage.phrased(message, language: language))';
                  for (let width = 160; width <= 400; width += 10) {
                    message.style.width = width + 'px';
                    lines.push(message.querySelector('.path').getClientRects().length);
                  }
                  return lines;
                })()
                """)
                #expect(lines.count == 25 && lines.allSatisfy { $0 == 1 }, "\(language): \(lines)")
            }
        }
    }

    /// What Details say wraps inside a narrow page: a reason with nowhere marked to break, a long host in one, and the
    /// system's words, whose bracket stays with the word after it.
    @Test func theReasonStaysInsideANarrowPage() async throws {
        let host = "a-very-long-subdomain-name-for-a-preview-deploy-of-some-project-1234567890.example-deploys.app"
        let reasons = [("ja", "このサイトの証明書は2026年12月24日に期限切れになりました。サイトが更新していないか、Macの日付と時刻が正しくない可能性があります。"),
                       ("ko", "사이트의 인증서가 다른 주소 \(host)용입니다."), ("en", "The site’s certificate is for a different address, \(host).")]
        for (language, reason) in reasons {
            for width: CGFloat in [320, 860] {
                try await errorPage(NSSize(width: width, height: 700)) { page, read in
                    let r = try await read("""
                    (() => {
                      document.documentElement.lang = '\(language)';
                      const why = document.getElementById('why'), words = document.getElementById('technical').firstChild;
                      why.textContent = '\(reason)';
                      document.getElementById('toggle').click();
                      const top = at => { const r = document.createRange(); r.setStart(words, at); r.setEnd(words, at + 1); return r.getBoundingClientRect().top; };
                      const bracket = words.data.indexOf('(');
                      return [why.scrollWidth, why.clientWidth, bracket, top(bracket), top(bracket + 1)];
                    })()
                    """)
                    try #require(r.count == 5)
                    #expect(r[0] <= r[1], "\(language) at \(width): \(r)")
                    #expect(r[2] > 0 && r[3] == r[4], "\(language) at \(width): \(r)")
                }
            }
        }
    }

    /// The error page keeps to its place: the column in the middle of the page and 34% down, higher on a short page, with
    /// a long host and long words wrapped; the shield in the margin, or over the headline where there's none.
    @Test func theErrorPageFitsItsPlace() async throws {
        let long = "https://a-very-long-subdomain-name-for-a-preview-deploy-of-some-project-1234567890.preview.example-deploys.app/x"
        for url in ["https://example.com/", long] {
            for size in [NSSize(width: 1100, height: 720), NSSize(width: 428, height: 700), NSSize(width: 320, height: 480), NSSize(width: 860, height: 220)] {
                try await errorPage(size, url: url) { page, read in
                    let r = try await read("(() => { const b = q => document.querySelector(q).getBoundingClientRect(), m = b('main'), s = b('.shield'), h = b('h1'); return [m.left, innerWidth - m.right, m.width, h.top, s.left, s.bottom, h.top, document.documentElement.scrollWidth, innerWidth, innerHeight]; })()")
                    try #require(r.count == 10)
                    let what = "\(size) \(url.count): \(r)"
                    #expect(abs(r[0] - r[1]) <= 1, "off the middle, \(what)")
                    #expect(r[2] <= 400.5 && r[0] >= 12 && r[4] >= 8 && r[7] <= r[8], "out of the page, \(what)")
                    #expect(r[3] <= r[9] * 0.34 + 1 && r[3] >= 12, "at the wrong height, \(what)")
                    if size.height >= 700 { #expect(abs(r[3] - r[9] * 0.34) <= 1, "not 34% down, \(what)") }
                    // The host on one line, its end whole.
                    let end = try await read("(() => { const e = document.querySelector('.site .end'), b = e.getBoundingClientRect(), m = document.querySelector('main').getBoundingClientRect(); const s = document.querySelector('.site .start'); return [e.scrollWidth - e.clientWidth, b.right - m.right, document.querySelector('.site').clientHeight, s.scrollWidth - s.clientWidth]; })()")
                    try #require(end.count == 4)
                    #expect(end[0] <= 0 && end[1] <= 0.5 && end[2] == 20 && end[3] <= 0, "the host's line, \(what): \(end)")
                    #expect((r[4] < r[0] - 10) == (size.width > 500), "the shield, \(what)")
                }
            }
        }
    }

    /// The color in the middle of a picture near its foot, as hex: what page it's of.
    private static func middle(_ image: CGImage?) -> String? {
        guard let image, let color = NSBitmapImageRep(cgImage: image).colorAt(x: image.width - 30, y: image.height - 20)?.usingColorSpace(.sRGB) else { return nil }
        // To the nearest 16: a JPEG and the screen's colors shift it a little.
        return [color.redComponent, color.greenComponent, color.blueComponent].map { String(Int(($0 * 15).rounded()), radix: 16) }.joined()
    }

    /// Two tabs of a window, the first in front and shown.
    private func pair(_ first: URL, _ other: URL) async throws -> (controller: BrowserWindowController, manager: TabManager, first: Tab, other: Tab) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let one = Tab(url: first, title: "One", spaceID: space), two = Tab(url: other, title: "Two", spaceID: space)
        manager.adopt([one, two], in: space)
        manager.select(one)
        let controller = window(manager, dark: false)
        try await until { one.pageShows && one.webView?.isLoading == false }
        try await Task.sleep(for: .milliseconds(400))
        return (controller, manager, one, two)
    }

    /// A page left while the next is on its way: its picture is never taken for the next page's, whether that one then
    /// comes after a sleep, a relaunch or a crash, and isn't kept on disk under its address.
    @Test(arguments: ["sleep", "relaunch", "crash"])
    func aPictureNeverStandsInForThePageOnItsWay(how: String) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let bank = address.appendingPathComponent("d0e8ff/held")
        let (controller, manager, tab, other) = try await pair(address.appendingPathComponent("0000ff/evil"), address.appendingPathComponent("ffe0c0"))
        defer { controller.window?.close(); manager.invalidate() }
        _ = tab.load(bank)
        try await Task.sleep(for: .milliseconds(150))
        #expect(tab.webView?.url == bank, "the next page isn't on its way")
        manager.select(other)
        try await until(1.5) { tab.snapshot != nil && !tab.isTakingPicture }
        // Blue, as the screen's colors give it.
        #expect(Self.middle(tab.wakePicture).map { $0.hasPrefix("0") && $0.hasSuffix("f") } == true, "not the page that was showing: \(Self.middle(tab.wakePicture) ?? "none")")
        #expect(tab.pictured?.url != bank, "named for the page on its way")
        try await Task.sleep(for: .milliseconds(300))
        #expect(SnapshotStore.readAbout(SnapshotStore.file(tab.id))?.url != bank, "kept on disk under it")
        var shown = tab
        switch how {
        case "crash": tab.webView?.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
        case "sleep":
            tab.suspend(because: "test", chosen: true)
            try await until { tab.webView == nil }
        default:
            shown = Tab(id: tab.id, url: bank, title: "Bank", spaceID: tab.spaceID)
            manager.adopt([shown], in: tab.spaceID)
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(shown.url == bank)
        manager.select(shown)
        #expect(shown.pageHolder?.covering != .picture, "\(how): the page before stood in under the new address")
    }

    /// A picture kept with no trustworthy name (by an earlier build) never stands in.
    @Test func aPictureKeptByAnEarlierBuildNeverStandsIn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("old-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage()), file = folder.appendingPathComponent("a.jpg")
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: #"{"url":"https:\/\/bank.example\/","dark":false}"#]] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        #expect(SnapshotStore.readAbout(file) == nil)
    }

    /// Woken and left again before its page came: the good picture stays, on the tab and on disk, never one of the
    /// blank web view.
    @Test func aPageNotShownYetIsNeverPictured() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab, other) = try await pair(address.appendingPathComponent("d0e8ff/held"), address.appendingPathComponent("ffe0c0"))
        defer { controller.window?.close(); manager.invalidate() }
        manager.select(other)
        try await until { tab.pictured != nil }
        let good = try #require(Self.middle(tab.wakePicture))
        tab.suspend(because: "test", chosen: true)
        try await until { tab.webView == nil }
        // Three times: come to it, and away before it answers.
        for turn in 1...3 {
            manager.select(tab)
            #expect(tab.pageHolder?.covering == .picture && Self.middle(tab.wakePicture) == good, "turn \(turn): \(Self.middle(tab.wakePicture) ?? "none")")
            try await Task.sleep(for: .milliseconds(250))
            #expect(!tab.pageShows, "turn \(turn): the page came too soon to say")
            manager.select(other)
            try await Task.sleep(for: .milliseconds(350))
            #expect(Self.middle(tab.wakePicture) == good && tab.pictured?.url == tab.url, "turn \(turn), left: \(Self.middle(tab.wakePicture) ?? "none")")
        }
        let kept = try #require(NSImage(contentsOf: SnapshotStore.file(tab.id))?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(Self.middle(kept) == good)
    }

    /// Left for a slow page as it finishes, before it's seen: pictured for a swipe back once it is, not before.
    @Test func aPageLeftBeforeItIsSeenIsPicturedOnceItIs() async throws {
        guard SwipeNavigator.anyOn else { return }
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = address.appendingPathComponent("0000ff"), next = address.appendingPathComponent("d0e8ff/held")
        let tab = Tab(url: first, title: "First", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        let page = try #require(tab.webView as? BrowserWebView)
        let start = Date()
        while page.isLoading || page.backForwardList.currentItem == nil, Date().timeIntervalSince(start) < 10 { try await Task.sleep(for: .milliseconds(1)) }
        try #require(!tab.pageShows, "seen too soon to say")
        let item = try #require(page.backForwardList.currentItem)
        _ = tab.load(next)
        tab.keepPictureForSwipes()
        #expect(page.snapshots.entry(for: item) == nil, "pictured before it was seen")
        try await until(2) { page.snapshots.entry(for: item)?.image != nil }
        #expect(tab.pageShows && WebKitPrivateAPI.committedURL(of: page) == first)
        let picture = page.snapshots.entry(for: item)?.image
        #expect(Self.middle(picture).map { $0.hasPrefix("0") && $0.hasSuffix("f") } == true, "not the page left: \(Self.middle(picture) ?? "none")")
    }

    /// An error page come back to, by Back or Forward: Zigzag's own again, on the surface, its words in the space's
    /// colors as they are now.
    @Test(arguments: [false, true])
    func anErrorPageComeBackToIsAnErrorPage(recolored: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), closed = try NWListenerPort.free()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        var space = Library.shared.addSpace(name: "Pale", color: .sky)
        (space.hue, space.brightness) = (0.6, 0.12)
        Library.shared.setLook(space)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "http://127.0.0.1:\(closed)/"), title: "Failing", spaceID: space.id)
        manager.adopt([tab], in: space.id)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await until { tab.showsErrorDocument && tab.pageShows }
        let page = try #require(tab.webView)
        func light() async throws -> Bool {
            let color = try await page.evaluateJavaScript("getComputedStyle(document.querySelector('h1')).color") as? String ?? ""
            return (color.drop { !$0.isNumber }.split(separator: ",").first.flatMap { Double($0) } ?? -1) > 200
        }
        func check(_ what: String, light wanted: Bool) async throws {
            try await until(4) { tab.showsErrorDocument && tab.pageShows }
            try await Task.sleep(for: .milliseconds(300))
            #expect(tab.showsErrorDocument && tab.showsErrorPage && tab.pageShows && page.alphaValue == 1, "\(what): not known as an error page")
            #expect(Self.isSolid(controller.root.card, for: tab) && WebKitPrivateAPI.drawsBackground(of: page) == false, "\(what): off the surface")
            #expect(try await light() == wanted, "\(what): words in the wrong light")
        }
        try await check("first", light: false)
        let next = address.appendingPathComponent("d0e8ff")
        _ = tab.load(next)
        try await until { tab.pageShows && !tab.showsErrorDocument && page.url == next && !page.isLoading }
        #expect(!tab.showsErrorDocument)
        if recolored {
            space.brightness = 0.9
            Library.shared.setLook(space)
            controller.root.paint(space, isPrivate: false, animated: false)
            try await Task.sleep(for: .milliseconds(200))
        }
        page.goBack()
        try await check("back", light: recolored)
        #expect(page.backForwardList.forwardItem?.url == next)
        #expect(page.goForward() != nil)
        try await until { page.url == next && !page.isLoading }
        try await Task.sleep(for: .milliseconds(500))
        #expect(!tab.showsErrorDocument && !tab.showsErrorPage && tab.pageShows && !controller.root.card.showsFrame && !controller.root.card.showsSurface, "the page taken for an error page")
        tab.goBack()
        try await check("back again", light: recolored)
        // Restored after a sleep: loaded again, and failing again.
        tab.suspend(because: "test", chosen: true)
        try await until { tab.webView == nil }
        manager.select(tab)
        try await until { tab.showsErrorDocument && tab.pageShows }
        #expect(tab.showsErrorDocument && Self.isSolid(controller.root.card, for: tab), "restored")
    }

    /// Without a cached document, WebKit visits the address again. Filling the failed entry must leave both
    /// its neighbors in place, whether reached from the next page or the previous one.
    @Test func anUncachedErrorKeepsBothHistoryNeighbors() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), closed = try NWListenerPort.free()
        let first = address.appendingPathComponent("ffe0c0"), next = address.appendingPathComponent("d0e8ff")
        let failing = try #require(URL(string: "http://127.0.0.1:\(closed)/"))
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: first, title: "First", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        let page = try #require(tab.webView)
        let prefs = page.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
        guard prefs.responds(to: noCache) else { return }
        typealias SetCache = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(prefs.method(for: noCache), to: SetCache.self)(prefs, noCache, false)
        func shown(_ url: URL) async throws {
            try await until { !page.isLoading && page.url == url && tab.pageShows && tab.showsErrorDocument == (url == failing) }
            try #require(page.url == url && tab.pageShows && !page.isLoading)
            #expect(tab.showsErrorDocument == (url == failing))
        }
        try await shown(first)
        _ = tab.load(failing)
        try await shown(failing)
        let entry = try #require(page.backForwardList.currentItem)
        _ = tab.load(next)
        try await shown(next)
        for fromNext in [true, false] {
            let navigation = fromNext ? page.goBack() : page.goForward()
            try #require(navigation != nil)
            try await shown(failing)
            #expect(page.backForwardList.currentItem === entry)
            #expect(page.backForwardList.backItem?.url == first)
            #expect(page.backForwardList.forwardItem?.url == next)
            #expect(WebKitPrivateAPI.unreachableURL(of: page) == failing)
            #expect(try await page.evaluateJavaScript("location.href") as? String == failing.absoluteString)
            if fromNext {
                try #require(page.goBack() != nil)
                try await shown(first)
            }
        }
        // A successful response for that very address must be treated as a site's document.
        _ = page.loadSimulatedRequest(URLRequest(url: failing), responseHTML: "<title>Recovered</title><p>Online</p>")
        try await until { page.title == "Recovered" && !page.isLoading && !tab.showsErrorDocument }
        #expect(page.title == "Recovered" && !tab.showsErrorDocument && !tab.showsErrorPage)
        #expect(WebKitPrivateAPI.unreachableURL(of: page) == nil && !ErrorPage.isComing(in: page))
    }

    /// A page that overtakes an error page on its way is a page like any other, however close behind; an error page that
    /// overtakes a page is an error page.
    @Test(arguments: [0, 3, 8, 15, 30])
    func whicheverPageComesIsWhatItIs(gap: Int) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab, _) = try await pair(address.appendingPathComponent("ffe0c0"), address.appendingPathComponent("ffe0c0"))
        defer { controller.window?.close(); manager.invalidate() }
        let page = try #require(tab.webView), next = address.appendingPathComponent("d0e8ff")
        let failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        // At the same address as the page, so nothing but the navigation tells them apart.
        ErrorPage.show(error: failure, url: next, in: page)
        if gap > 0 { try await Task.sleep(for: .milliseconds(gap)) }
        _ = tab.load(next)
        try await until { page.title?.hasPrefix("Page") == true && page.url == next && !page.isLoading }
        try await Task.sleep(for: .milliseconds(400))
        #expect(page.title == "Page d0e8ff")
        #expect(!tab.showsErrorDocument && !tab.showsErrorPage && !controller.root.card.showsFrame && !controller.root.card.showsSurface, "a page taken for an error page")
        #expect(WebKitPrivateAPI.drawsBackground(of: page) != false, "a page with no ground")
        #expect(!ErrorPage.isComing(in: page), "an error page still expected")
        // The other way round.
        _ = tab.load(address.appendingPathComponent("e0ffd0/slow"))
        if gap > 0 { try await Task.sleep(for: .milliseconds(gap)) }
        ErrorPage.show(error: failure, url: next, in: page)
        try await until(2) { tab.showsErrorDocument && tab.pageShows }
        #expect(tab.showsErrorDocument && Self.isSolid(controller.root.card, for: tab), "an error page taken for a page")
    }

    /// A page that says a few words and never ends, which WebKit may never call drawn: seen within a few seconds of
    /// coming, opened, or after an error page.
    @Test func aPageHeldOpenIsSeenSoonAfterItComes() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), closed = try NWListenerPort.free()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let open = address.appendingPathComponent("d0e8ff/open")
        for start in [open, try #require(URL(string: "http://127.0.0.1:\(closed)/"))] {
            let tab = Tab(url: start, title: "Open", spaceID: space)
            manager.adopt([tab], in: space)
            manager.select(tab)
            let controller = window(manager, dark: false)
            defer { controller.window?.close() }
            if start != open {
                try await until { tab.showsErrorDocument && tab.pageShows }
                _ = tab.load(open)
            }
            try await until(4) { tab.documentCommits > 0 && tab.webView?.url == open && !tab.showsErrorDocument }
            try await until(Tab.longestUnshown + 1) { tab.pageShows }
            #expect(tab.pageShows && tab.webView?.alphaValue == 1 && !controller.root.card.showsFrame && !controller.root.card.showsSurface, "from \(start == open ? "the start" : "an error page")")
        }
        #expect(Tab.longestUnshown <= 3)
    }

    /// Swiped back to, an error page is one too, seen once the swipe has landed.
    @Test func anErrorPageSwipedBackToIsAnErrorPage() async throws {
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled, SwipeNavigator.isOn else { return }
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start(), closed = try NWListenerPort.free()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let failing = try #require(URL(string: "http://127.0.0.1:\(closed)/")), next = address.appendingPathComponent("d0e8ff")
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: failing, title: "Failing", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = window(manager, dark: false)
        defer { controller.window?.close() }
        try await until { tab.showsErrorDocument && tab.pageShows }
        _ = tab.load(next)
        try await until { tab.pageShows && !tab.showsErrorDocument && tab.webView?.url == next && tab.webView?.isLoading == false }
        try await Task.sleep(for: .milliseconds(300))
        let page = try #require(tab.webView as? BrowserWebView), swipe = page.swipeNavigator
        swipe.tap = {}
        var now = ProcessInfo.processInfo.systemUptime
        func scroll(_ phase: Int64, dx: Int32 = 0) throws -> NSEvent {
            now += 0.05
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0))
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
            event.timestamp = CGEventTimestamp(now * 1_000_000_000)
            return try #require(NSEvent(cgEvent: event))
        }
        _ = swipe.handle(try scroll(1, dx: 12))
        swipe.debugHeard(left: false, right: false)
        for _ in 0..<24 { _ = swipe.handle(try scroll(2, dx: 12)) }
        _ = swipe.handle(try scroll(4))
        try await until(4) { tab.showsErrorDocument && tab.pageShows && swipe.isClean }
        #expect(page.url == failing, "the swipe didn't go back")
        #expect(tab.showsErrorDocument && tab.pageShows && page.alphaValue == 1 && Self.isSolid(controller.root.card, for: tab))
        #expect(swipe.isClean, "the swipe never landed")
    }

    /// Scripts are off for a site: its page has none however close behind an error page it comes, and the error page's
    /// own still work.
    @Test(arguments: [0, 5, 15])
    func aSitesPageNeverGetsAnErrorPagesScripts(gap: Int) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab, _) = try await pair(address.appendingPathComponent("ffe0c0"), address.appendingPathComponent("ffe0c0"))
        defer { controller.window?.close(); manager.invalidate() }
        let page = try #require(tab.webView), next = address.appendingPathComponent("d0e8ff")
        tab.javaScriptHere[try #require(SiteJavaScript.site(of: next))] = false
        let failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        ErrorPage.show(error: failure, url: next, in: page)
        if gap > 0 { try await Task.sleep(for: .milliseconds(gap)) }
        _ = tab.load(next)
        try await until { page.title == "Page d0e8ff" && !page.isLoading }
        let lines = try await page.evaluateJavaScript("document.querySelectorAll('.r').length") as? Int
        #expect(lines == 0, "the site's scripts ran: \(lines ?? -1) lines")
        ErrorPage.show(error: failure, url: next, in: page)
        try await until { tab.showsErrorDocument && tab.pageShows }
        let opens = try await page.evaluateJavaScript("(document.getElementById('toggle').click(), !document.getElementById('details').hidden)") as? Bool
        #expect(opens == true, "the error page's own scripts are off")
    }

    static func hex(_ color: NSColor?, dark: Bool) -> String? {
        guard let color else { return nil }
        var out: String?
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            guard let c = color.usingColorSpace(.sRGB) else { return }
            out = [c.redComponent, c.greenComponent, c.blueComponent].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
        }
        return out
    }
}

/// A local port with nothing listening on it.
enum NWListenerPort {
    static func free() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, length) } }
        guard bound == 0 else { throw CocoaError(.featureUnsupported) }
        _ = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) } }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}
