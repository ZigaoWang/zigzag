import AppKit
import Testing
import WebKit
@testable import Zigzag

/// What a page's card says while the page has nothing to show (#1029): when, what, where, and what takes it away.
@MainActor @Suite(.serialized)
struct LoadingCardTests {
    private func alphas(_ content: CGFloat, _ slow: CGFloat) -> LoadingCardView.Alphas { .init(content: content, slow: slow) }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async throws {
        let start = Date()
        while !condition(), Date().timeIntervalSince(start) < seconds { try await Task.sleep(for: .milliseconds(5)) }
    }

    /// A window with a page that never answers on its way in front, and another tab.
    private func waiting(_ path: String = "d0e8ff/never", dark: Bool = false,
                         _ body: (BrowserWindowController, TabManager, Tab, URL) async throws -> Void) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = Tab(url: URL(string: "about:blank"), title: "First", spaceID: space)
        manager.adopt([first], in: space)
        manager.select(first)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.window?.orderBack(nil)
        let tab = manager.newTab(url: address.appendingPathComponent(path), select: true)
        controller.root.layoutSubtreeIfNeeded()
        try await body(controller, manager, tab, address)
    }

    /// A card on its own in a window, for tabs whose web views are out of sight.
    private func alone(_ body: (LoadingCardView, NSWindow, [Tab]) async throws -> Void) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 600, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        window.orderBack(nil)
        let tabs = (0..<2).map { _ in Tab(url: address.appendingPathComponent("d0e8ff/never"), spaceID: Library.shared.spaces[0].id) }
        tabs.forEach { $0.ensureWebView() }
        defer { tabs.forEach { $0.close() } }
        try await until { tabs.allSatisfy(\.isLoading) }
        try #require(tabs.allSatisfy { $0.isLoading && $0.unshownSince != nil })
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        let card = LoadingCardView(), bounds = NSRect(x: 0, y: 0, width: 600, height: 400)
        window.contentView?.addSubview(card)
        card.place(bounds, page: bounds)
        try await body(card, window, tabs)
    }

    /// A card that said everything about one page says nothing of the next until that one has waited too, whether the
    /// last left at once, is still cross-fading out or was on the way in, and for the same tab waiting again.
    @Test(arguments: ["gone", "fading out", "fading in", "straight over"], [false, true])
    func aNewWaitStartsWithNothingSaid(how: String, sameTab: Bool) async throws {
        if how == "straight over", sameTab { return }
        try await alone { card, _, tabs in
            let ground = Tokens.Color.cardBackground
            tabs[0].debugWaited(how == "fading in" ? 0.39 : 9)
            card.show(tabs[0], on: ground)
            if how == "fading in" {
                try await until { card.debugStage == .name }
                #expect(card.debugAlphas.content == 1)
            } else {
                #expect(card.debugStage == .long && card.debugAlphas == alphas(1, 1), "\(card.debugAlphas)")
            }
            if how != "straight over" { card.leave(fading: how == "fading out") }
            if how == "fading out" { #expect(card.debugIsLeaving && card.layer?.animation(forKey: "leave") != nil) }

            let next = tabs[sameTab ? 0 : 1]
            next.debugWaited(0)
            card.show(next, on: ground)
            #expect(card.debugStage == .nothing && card.debugAlphas == alphas(0, 0), "said from the first moment: \(card.debugStage), \(card.debugAlphas)")
            #expect(!card.debugIsFading, "a fade of the wait before still ran")
            #expect(!card.isHidden && !card.debugIsLeaving && card.layer?.animation(forKey: "leave") == nil && card.layer?.opacity == 1)
            #expect(!card.isAccessibilityElement())
            // Past the last one's cross-fade: still there, still quiet.
            try await Task.sleep(for: .milliseconds(200))
            let waited = next.unshownSince.map { CACurrentMediaTime() - $0 } ?? 0
            #expect(!card.isHidden)
            if waited < Tokens.Motion.loadingNamed { #expect(card.debugStage == .nothing && card.debugAlphas == alphas(0, 0)) }
            // Then its name, and not the words of a long wait.
            try await until(3) { card.debugStage == .name }
            #expect(card.debugStage == .name && card.debugAlphas == alphas(1, 0), "\(card.debugAlphas)")
        }
    }

    @Test func whatTheCardSaysByTheWait() {
        let named = Tokens.Motion.loadingNamed, long = Tokens.Motion.loadingLong
        #expect(named == 0.4 && long == 8 && Tokens.Motion.crossfade == 0.12)
        #expect(LoadingCardView.stage(waited: 0, isLoading: true) == .nothing)
        #expect(LoadingCardView.stage(waited: named - 0.01, isLoading: true) == .nothing)
        #expect(LoadingCardView.stage(waited: named, isLoading: true) == .name)
        #expect(LoadingCardView.stage(waited: long - 0.01, isLoading: true) == .name)
        #expect(LoadingCardView.stage(waited: long, isLoading: true) == .long)
        #expect(LoadingCardView.stage(waited: long, isLoading: false) == .name)
    }

    /// A tab that isn't loading, drawn ahead for a swipe, waits for nothing: its card doesn't keep looking.
    @Test func aTabNotLoadingIsntLookedAtAgain() {
        let tab = Tab(url: URL(string: "https://example.com/asleep"), spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        let card = LoadingCardView(), bounds = NSRect(x: 0, y: 0, width: 600, height: 400)
        card.place(bounds, page: bounds)
        card.show(tab, on: .white)
        #expect(tab.unshownSince == nil && !card.debugLooksAgain)
    }

    /// Nothing for 0.4 s, then the icon and the name in the middle of the page's place; never the words of a long wait.
    @Test func theNameComesAfterAMoment() async throws {
        try await waiting { controller, _, tab, _ in
            let card = try #require(controller.root.card.debugLoadingCard)
            #expect(!card.isHidden)
            var early = 0
            let start = Date()
            while card.debugStage == .nothing, Date().timeIntervalSince(start) < 5 {
                #expect(card.debugAlphas == alphas(0, 0))
                early += 1
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(early > 0 && card.debugStage == .name && card.debugAlphas == alphas(1, 0))
            #expect(CACurrentMediaTime() - (tab.unshownSince ?? 0) >= Tokens.Motion.loadingNamed, "too soon")
            #expect(card.debugWords.name == AddressView.name(of: tab.url) && !card.debugWords.name.isEmpty && card.debugWords.slow == nil)
            // The two as one, in the middle of the page's own place.
            #expect(card.debugIconFrame.size == NSSize(width: 32, height: 32))
            let block = card.debugIconFrame.union(card.debugNameFrame), place = NSRect(x: 0, y: 0, width: card.bounds.width, height: card.bounds.height - controller.root.card.pageTop)
            #expect(abs(card.debugIconFrame.midX - place.midX) <= 0.5 && abs(block.midX - place.midX) <= 0.5 && abs(block.midY - place.midY) <= 0.5, "\(block) in \(place)")
        }
    }

    /// After 8 s, one more line, moving nothing; Stop takes it away and leaves the name.
    @Test func aLongWaitGetsWordsUntilStopped() async throws {
        try await waiting { controller, _, tab, _ in
            let card = try #require(controller.root.card.debugLoadingCard)
            try await until { card.debugStage == .name }
            let icon = card.debugIconFrame, name = card.debugNameFrame
            tab.debugWaited(Tokens.Motion.loadingLong - 0.3)
            tab.changed.send(.loading)
            #expect(card.debugStage == .name && card.debugAlphas.slow == 0)
            try await until(3) { card.debugStage == .long }
            #expect(card.debugStage == .long && card.debugAlphas == alphas(1, 1) && card.debugWords.slow?.isEmpty == false)
            #expect(card.debugIconFrame == icon && card.debugNameFrame == name, "something moved for it")
            tab.stopLoading()
            try await until(3) { card.debugStage == .name }
            #expect(!tab.isLoading && card.debugStage == .name && card.debugAlphas == alphas(1, 0), "after Stop: \(card.debugStage) \(card.debugAlphas)")
            #expect(!card.isHidden && card.debugIconFrame == icon && card.debugWords.name == AddressView.name(of: tab.url))
        }
    }

    /// The page asks before any of it shows (a site's sign-in): its sheet is seen, with no card over it.
    @Test func aQuestionTakesTheCardsPlace() async throws {
        try await waiting { controller, _, tab, _ in
            let window = try #require(controller.window), page = try #require(tab.webView), holder = try #require(tab.pageHolder)
            let card = try #require(controller.root.card.debugLoadingCard)
            #expect(tab.isAwaited && !card.isHidden && page.alphaValue == 0)
            let asked = Task { await PageDialogSheet.ask(in: window, title: "Sign in", message: "Name and password", showsCancel: true, offersBlock: false, page: page) }
            try await until(3) { PageDialogSheet.isUp(on: page) }
            let sheet = try #require(holder.subviews.first { $0 is PageDialogSheet }, "in the page, which can't be seen")
            #expect(sheet.frame == page.frame && PageDialogSheet.isShowing(in: window))
            try await until(1) { card.isHidden }
            #expect(!tab.isAwaited && card.isHidden)
            PageDialogSheet.cancel(for: page)
            #expect(!PageDialogSheet.isUp(on: page))
            // A refresh while the sheet fades must not bring the card back early.
            tab.standInChanged()
            #expect(sheet.superview === holder && !tab.isAwaited && card.isHidden, "over the sheet as it fades out")
            _ = await asked.value
            try await until(1) { !card.isHidden }
            #expect(tab.isAwaited && !card.isHidden && sheet.superview == nil)
        }
    }

    /// Gone to when it has been on its way behind the others for a while: its name is there at once, with no fade.
    @Test func aTabGoneToLateSaysItsNameAtOnce() async throws {
        try await waiting("ffe0c0") { controller, manager, _, address in
            let late = manager.newTab(url: address.appendingPathComponent("d0e8ff/never"), select: false)
            late.ensureWebView()
            try await until { late.isLoading }
            late.debugWaited(3)
            manager.select(late)
            controller.root.layoutSubtreeIfNeeded()
            let card = try #require(controller.root.card.debugLoadingCard)
            #expect(!card.isHidden && card.tab === late && card.debugStage == .name && card.debugAlphas == alphas(1, 0) && !card.debugIsFading)
        }
    }

    /// No room for the name: the icon alone, in the middle.
    @Test func aSmallPlaceHasTheIconAlone() async throws {
        try await alone { card, _, tabs in
            tabs[0].debugWaited(9)
            card.show(tabs[0], on: Tokens.Color.cardBackground)
            #expect(!card.debugWords.name.isEmpty && card.debugWords.slow != nil)
            for size in [NSSize(width: 139, height: 400), NSSize(width: 600, height: 119), NSSize(width: 60, height: 60)] {
                let place = NSRect(origin: .zero, size: size)
                card.place(place, page: place)
                #expect(card.debugWords.name.isEmpty && card.debugWords.slow == nil, "\(size)")
                #expect(abs(card.debugIconFrame.midX - place.midX) <= 0.5 && abs(card.debugIconFrame.midY - place.midY) <= 0.5, "\(size): \(card.debugIconFrame)")
                // VoiceOver still has it.
                #expect(card.isAccessibilityElement())
            }
            let least = NSRect(x: 0, y: 0, width: 140, height: 120)
            card.place(least, page: least)
            #expect(!card.debugWords.name.isEmpty && least.contains(card.debugIconFrame.union(card.debugNameFrame)))
        }
    }

    /// The globe until the site's icon is known, which cross-fades in where it was.
    @Test func theSitesIconTakesTheGlobesPlace() async throws {
        try await alone { card, _, tabs in
            tabs[0].debugUseFavicon(nil)
            tabs[0].debugWaited(2)
            card.show(tabs[0], on: Tokens.Color.cardBackground)
            let globe = try #require(card.debugIcon.contents as AnyObject?), frame = card.debugIconFrame
            #expect(card.debugIcon.animation(forKey: kCATransition) == nil)
            tabs[0].debugUseFavicon(NSImage(size: NSSize(width: 32, height: 32), flipped: false) { NSColor.systemBlue.setFill(); $0.fill(); return true })
            tabs[0].changed.send(.favicon)
            #expect(card.debugIcon.contents as AnyObject? !== globe, "the globe stayed")
            #expect(card.debugIcon.animation(forKey: kCATransition)?.duration == Tokens.Motion.crossfade)
            #expect(card.debugIconFrame == frame)
        }
    }

    /// The page that comes cross-fades from its card; with Reduce Motion it's there at once.
    @Test(arguments: [false, true])
    func thePageCrossFadesFromItsCard(reduced: Bool) async throws {
        Tokens.Motion.debugReduceMotion = reduced
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugReduceMotion = false; Tokens.Motion.debugAnimationsOn = false }
        try await waiting("d0e8ff/slow") { controller, _, tab, _ in
            let root = controller.root, card = try #require(root.card.debugLoadingCard)
            var came: (leaving: Bool, hidden: Bool, fade: CAAnimation?)?
            let token = tab.changed.observe { _ in
                guard tab.pageShows, came == nil else { return }
                came = (false, false, nil)
                // Once everyone has heard.
                DispatchQueue.main.async { came = (card.debugIsLeaving, card.isHidden, card.layer?.animation(forKey: "leave")) }
            }
            defer { withExtendedLifetime(token) {} }
            try await until { tab.pageShows && came != nil }
            try await Task.sleep(for: .milliseconds(20))
            let seen = try #require(came)
            #expect(tab.webView?.alphaValue == 1 && !root.card.showsSurface)
            #expect(seen.hidden == reduced && seen.leaving == !reduced, "\(seen)")
            #expect((seen.fade?.duration ?? 0) == (reduced ? 0 : Tokens.Motion.crossfade))
            try await until(2) { card.isHidden }
            #expect(card.isHidden && card.tab == nil)
        }
    }

    /// Another tab gone to: this one's card goes with it at once, with no cross-fade from the wrong page.
    @Test func goingToAnotherTabTakesTheCardAtOnce() async throws {
        try await waiting { controller, manager, tab, _ in
            let card = try #require(controller.root.card.debugLoadingCard)
            tab.debugWaited(9)
            tab.changed.send(.loading)
            let other = try #require(manager.tabsBySpace[tab.spaceID]?.first { $0 !== tab })
            try await until { other.pageShows }
            manager.select(other)
            controller.root.layoutSubtreeIfNeeded()
            #expect(card.isHidden || card.tab === other && card.debugStage == .nothing, "\(card.debugStage)")
            manager.select(tab)
            controller.root.layoutSubtreeIfNeeded()
            #expect(card.tab === tab && !card.isHidden && card.debugStage == .long)
        }
    }

    /// VoiceOver finds one thing on the card, which says what's loading, then that it's slow, then only the name.
    @Test func voiceOverHearsItOnce() async throws {
        try await waiting { controller, _, tab, _ in
            let card = try #require(controller.root.card.debugLoadingCard)
            func elements(_ view: NSView) -> [NSView] { (view.isAccessibilityElement() ? [view] : []) + view.subviews.flatMap(elements) }
            #expect(card.debugStage != .nothing || elements(card).isEmpty, "said before anything shows")
            // Waited for real: Stop pressed before WebKit has begun the load stops nothing.
            try await until { card.debugStage == .name }
            let name = AddressView.name(of: tab.url)
            #expect(elements(card).map { $0 === card } == [true] && card.accessibilityChildren()?.isEmpty == true)
            #expect(card.accessibilityRole() == .staticText && card.accessibilityLabel() == nil)
            #expect(card.accessibilityValue() as? String == String(localized: "Loading \(name)"))
            tab.debugWaited(9)
            tab.changed.send(.loading)
            #expect(card.accessibilityValue() as? String == String(localized: "Loading \(name)") + ". " + String(localized: "Taking longer than usual"))
            tab.stopLoading()
            try await until(3) { !tab.isLoading && card.debugStage == .name }
            #expect(card.accessibilityValue() as? String == name)
            card.leave(fading: false)
            #expect(elements(card).isEmpty)
        }
    }

    /// On clear glass the card is as solid as on any space, in its color, and no glass is wanted under it.
    @Test(arguments: [false, true])
    func theCardIsSolidOnClearGlass(dark: Bool) async throws {
        try await waiting(dark: dark) { controller, manager, tab, _ in
            var space = try #require(Library.shared.space(tab.spaceID))
            (space.translucency, space.clearGlass, space.appearance) = (1, true, dark ? "dark" : "light")
            Library.shared.setLook(space)
            controller.root.paint(space, isPrivate: false, animated: false)
            controller.root.layoutSubtreeIfNeeded()
            try #require(EmptyPage.showsFrame(for: space, isPrivate: false))
            let card = try #require(controller.root.card.debugLoadingCard)
            #expect(PageSurfaceTests.isSolid(controller.root.card, for: tab))
            #expect(card.debugGround?.alpha == 1 && card.layer?.opacity == 1 && card.frame == card.superview?.bounds)
            #expect(card.debugGround == card.cgColor(Brand.Theme.of(space).wash))
            // Neutral on a gray space, and in a private window the plain card.
            for color in [SpaceColor.snow, .graphite, .ink] {
                #expect(LoadingCardView.ground(of: SpaceInfo(name: "Gray", color: color).withDefaultColors(color), isPrivate: false) === Tokens.Color.formBackground, "\(color)")
            }
            #expect(LoadingCardView.ground(of: space, isPrivate: true) === Tokens.Color.cardBackground)
        }
    }
}
