import AppKit
import WebKit
import Testing
@testable import Zigzag

/// Sidebar Now Playing cards: which tabs, order, hiding, and reappearing.
@MainActor
struct NowPlayingTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()

    private func tab(_ id: UUID, _ page: String = "https://video.example/watch?v=1", sounding: Bool = true, selected: Bool = false) -> NowPlayingChoice.Candidate {
        .init(id: id, page: page, sounding: sounding, isInView: selected)
    }

    @Test func showsTheSoundingTabsYouAreNotOn() {
        var choice = NowPlayingChoice()
        #expect(choice.pick(from: [tab(a, selected: true), tab(b, sounding: false), tab(c)]) == [c])
        // b starts after c: b's card on top, c's by the dots.
        #expect(choice.pick(from: [tab(a, sounding: false, selected: true), tab(b), tab(c)]) == [b, c])
        #expect(choice.pick(from: [tab(a, selected: true)]).isEmpty)
        #expect(choice.pick(from: []).isEmpty)
    }

    /// A paused embedded video whose page WebKit still says plays (its sound went through Web Audio): its card goes
    /// once the sound is over, and the tab playing now gets the card when you leave it.
    @Test func aPausedVideosCardGoesAndThePlayingTabGetsIt() {
        let start = Date()
        var embed = PageSound()
        var choice = NowPlayingChoice()
        func pick(webKit: Bool, media: Bool, at time: TimeInterval, onVideo: Bool) -> [UUID] {
            let sounding = embed.update(webKit: webKit, media: media, now: start + time).playing
            return choice.pick(from: [tab(b, "https://videos.example/", sounding: true, selected: onVideo), tab(a, "https://news.example/", sounding: sounding)])
        }
        #expect(pick(webKit: true, media: true, at: 0, onVideo: false) == [b, a])
        #expect(pick(webKit: true, media: false, at: 10, onVideo: true) == [a])
        #expect(pick(webKit: true, media: false, at: 10 + PageSound.hold, onVideo: true).isEmpty)
        #expect(pick(webKit: true, media: false, at: 600, onVideo: false) == [b])
    }

    @Test func everyTabThatStartsGetsACardOnTopAndNoneMove() {
        var choice = NowPlayingChoice()
        let on = tab(e, sounding: false, selected: true)
        #expect(choice.pick(from: [on, tab(a)]) == [a])
        // Recent order puts b first, but a started first: a stays at the bottom.
        #expect(choice.pick(from: [on, tab(b), tab(a)]) == [b, a])
        #expect(choice.pick(from: [on, tab(a), tab(c), tab(b)]) == [c, b, a])
        // One goes quiet: the others keep their order.
        #expect(choice.pick(from: [on, tab(a), tab(c), tab(b, sounding: false)]) == [c, a])
        // Starting again makes it newest.
        #expect(choice.pick(from: [on, tab(a), tab(c), tab(b)]) == [b, c, a])
    }

    @Test func severalStartingAtOnceTheOneUsedLastIsTheNewest() {
        var choice = NowPlayingChoice()
        #expect(choice.pick(from: [tab(e, sounding: false, selected: true), tab(a), tab(b), tab(c)]) == [a, b, c])
    }

    @Test func atMostThreeTheMostRecent() {
        #expect(NowPlayingChoice.limit == 3)
        var choice = NowPlayingChoice()
        let on = tab(e, sounding: false, selected: true)
        _ = choice.pick(from: [on, tab(a)])
        _ = choice.pick(from: [on, tab(b), tab(a)])
        _ = choice.pick(from: [on, tab(c), tab(b), tab(a)])
        #expect(choice.pick(from: [on, tab(d), tab(c), tab(b), tab(a)]) == [d, c, b])
        // The newest goes quiet: the one it pushed out returns.
        #expect(choice.pick(from: [on, tab(d, sounding: false), tab(c), tab(b), tab(a)]) == [c, b, a])
    }

    @Test func goingToATabTakesOnlyItsCardAndItComesBackInItsPlace() {
        var choice = NowPlayingChoice()
        _ = choice.pick(from: [tab(e, sounding: false, selected: true), tab(a)])
        _ = choice.pick(from: [tab(e, sounding: false, selected: true), tab(b), tab(a)])
        #expect(choice.pick(from: [tab(e, sounding: false, selected: true), tab(c), tab(b), tab(a)]) == [c, b, a])
        #expect(choice.pick(from: [tab(b, selected: true), tab(e, sounding: false), tab(c), tab(a)]) == [c, a])
        #expect(choice.pick(from: [tab(e, sounding: false, selected: true), tab(b), tab(c), tab(a)]) == [c, b, a])
    }

    @Test func hidingOneCardLeavesTheOthers() {
        var choice = NowPlayingChoice()
        let on = tab(e, sounding: false, selected: true)
        _ = choice.pick(from: [on, tab(a)])
        #expect(choice.pick(from: [on, tab(b), tab(a)]) == [b, a])
        choice.hide(b, page: "https://video.example/watch?v=1")
        #expect(choice.pick(from: [on, tab(b), tab(a)]) == [a])
        // Hidden past the limit, the next most recent takes its place.
        _ = choice.pick(from: [on, tab(c), tab(b), tab(a)])
        #expect(choice.pick(from: [on, tab(d), tab(c), tab(b), tab(a)]) == [d, c, a])
    }

    @Test func pausedInTheMiniPlayerKeepsTheCard() {
        // Paused in the mini player: no sound, but the card stays and shows Play.
        #expect(NowPlayingChoice.isSounding(playing: false, pausedFromCard: false, inMiniPlayer: true))
        #expect(NowPlayingChoice.isPaused(playing: false, pausedFromCard: false, inMiniPlayer: true))
        // Playing there again: Pause.
        #expect(!NowPlayingChoice.isPaused(playing: true, pausedFromCard: false, inMiniPlayer: true))
        // Paused from the card, as before.
        #expect(NowPlayingChoice.isSounding(playing: false, pausedFromCard: true, inMiniPlayer: false))
        #expect(NowPlayingChoice.isPaused(playing: false, pausedFromCard: true, inMiniPlayer: false))
        // Stopped by the page with no mini player: no card.
        #expect(!NowPlayingChoice.isSounding(playing: false, pausedFromCard: false, inMiniPlayer: false))
        var choice = NowPlayingChoice()
        let paused = NowPlayingChoice.isSounding(playing: false, pausedFromCard: false, inMiniPlayer: true)
        #expect(choice.pick(from: [tab(a, sounding: false, selected: true), tab(b, sounding: paused)]) == [b])
    }

    @Test func aMutedVideoPlayingInTheMiniPlayerShowsPause() {
        // A muted playing video makes no sound; the card shows Pause, then Play once paused.
        let playing = NowPlayingChoice.isPlaying(sound: false, miniPlayerVideo: true)
        #expect(!NowPlayingChoice.isPaused(playing: playing, pausedFromCard: false, inMiniPlayer: true))
        let stopped = NowPlayingChoice.isPlaying(sound: false, miniPlayerVideo: false)
        #expect(NowPlayingChoice.isPaused(playing: stopped, pausedFromCard: false, inMiniPlayer: true))
        // Outside the mini player, the tab's sound decides.
        #expect(NowPlayingChoice.isPlaying(sound: true, miniPlayerVideo: nil))
        #expect(!NowPlayingChoice.isPlaying(sound: false, miniPlayerVideo: nil))
    }

    @Test func hiddenItStaysAwayWhileTheTabPlaysOn() {
        var choice = NowPlayingChoice()
        let page = "https://video.example/watch?v=1"
        choice.hide(a, page: page)
        #expect(choice.pick(from: [tab(c, sounding: false, selected: true), tab(a, page)]).isEmpty)
        // Paused in the page and played again, on the same page: still away.
        #expect(choice.pick(from: [tab(c, sounding: false, selected: true), tab(a, page, sounding: false)]).isEmpty)
        #expect(choice.pick(from: [tab(c, sounding: false, selected: true), tab(a, page)]).isEmpty)
        // Going to the tab and leaving it again doesn't bring it back either.
        #expect(choice.pick(from: [tab(a, page, selected: true)]).isEmpty)
        #expect(choice.pick(from: [tab(c, sounding: false, selected: true), tab(a, page)]).isEmpty)
    }

    @Test func anotherTabMakingSoundGetsTheCard() {
        var choice = NowPlayingChoice()
        choice.hide(a, page: "https://video.example/watch?v=1")
        #expect(choice.pick(from: [tab(c, sounding: false, selected: true), tab(a), tab(b, "https://music.example/")]) == [b])
        // That one quiet again: the hidden one stays hidden.
        #expect(choice.pick(from: [tab(c, sounding: false, selected: true), tab(a), tab(b, "https://music.example/", sounding: false)]).isEmpty)
    }

    @Test func itComesBackWhenTheTabGoesToAnotherPage() {
        var choice = NowPlayingChoice()
        choice.hide(a, page: "https://video.example/watch?v=1")
        #expect(choice.pick(from: [tab(c, selected: true), tab(a, "https://video.example/watch?v=2")]) == [a])
        #expect(choice.hidden.isEmpty)
        // Back on the first page, it's something new again: it doesn't hide by itself.
        #expect(choice.pick(from: [tab(c, selected: true), tab(a, "https://video.example/watch?v=1")]) == [a])
    }

    @Test func aJumpWithinThePageIsNotSomethingNew() {
        #expect(NowPlayingChoice.page(of: URL(string: "https://video.example/watch?v=1#t=30")) == "https://video.example/watch?v=1")
        #expect(NowPlayingChoice.page(of: nil) == "")
        var choice = NowPlayingChoice()
        choice.hide(a, page: NowPlayingChoice.page(of: URL(string: "https://video.example/watch?v=1")))
        let jumped = NowPlayingChoice.page(of: URL(string: "https://video.example/watch?v=1#chapter-2"))
        #expect(choice.pick(from: [tab(c, selected: true), tab(a, jumped)]).isEmpty)
    }

    @Test func aClosedTabIsForgotten() {
        var choice = NowPlayingChoice()
        choice.hide(a, page: "https://video.example/watch?v=1")
        #expect(choice.pick(from: [tab(c, selected: true)]).isEmpty)
        #expect(choice.hidden.isEmpty)
    }

    @Test func theCardIsARowsHeightAtEverySize() {
        let was = Tokens.Sidebar.size
        defer { Tokens.Sidebar.size = was }
        for size in Tokens.Sidebar.Size.allCases {
            Tokens.Sidebar.size = size
            #expect(Tokens.Sidebar.nowPlayingHeight == Tokens.Sidebar.rowHeight)
            #expect(Tokens.Sidebar.nowPlayingHeight >= Tokens.Sidebar.rowButton + 2 * SidebarRowView.buttonEdge)
        }
    }

    @Test func theButtonsLineUpWithARowsAndTheCloseComesLast() {
        let view = NowPlayingView(frame: NSRect(x: 0, y: 0, width: 228, height: Tokens.Sidebar.nowPlayingHeight))
        view.layoutSubtreeIfNeeded()
        view.layout()
        let b = Tokens.Sidebar.rowButton
        #expect(view.hideButton.frame.maxX == 228 - SidebarRowView.buttonEdge)
        #expect(view.hideButton.frame.width == b)
        #expect(view.muteButton.frame.maxX == view.hideButton.frame.minX - 2)
        #expect(view.playButton.frame.maxX == view.muteButton.frame.minX - 2)
        // Nothing moves or appears as the pointer comes: a click aimed at mute lands on mute.
        let frames = [view.playButton.frame, view.muteButton.frame, view.hideButton.frame]
        view.isHovered = true
        view.layout()
        #expect([view.playButton.frame, view.muteButton.frame, view.hideButton.frame] == frames)
        #expect(view.hideButton.alphaValue == 1)
        #expect(view.hitTest(NSPoint(x: view.hideButton.frame.midX, y: view.hideButton.frame.midY)) === view.hideButton)
    }

    @Test func aTitleFadesBeforeTheButtonsAndReadsWholeInItsTooltip() {
        let space = Library.shared.spaces[0].id
        let tab = Tab(url: URL(string: "https://video.example/watch"), title: "Big Buck Bunny in the Meadow", spaceID: space)
        for control in [nil, MiniPlayerLayout.DockControl.undock] {
            for width in stride(from: CGFloat(180), through: 360, by: 2) {
                let view = NowPlayingView(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Sidebar.nowPlayingHeight))
                view.dockControl = control
                view.show(tab)
                view.layoutSubtreeIfNeeded()
                let title = view.debugTitle
                let first = control == nil ? view.playButton : view.dockButton
                // As a tab row's: up to the first button, fading out just before it.
                #expect(title.frame.maxX == first.frame.minX, "\(width)")
                // Faded at all, it reads whole in the tooltip; whole, it has none.
                let faded = title.layer?.mask != nil
                #expect((view.toolTip == tab.displayTitle) == faded && (view.toolTip == nil) == !faded, "\(width)")
            }
        }
        // Wide enough: no fade and no tooltip; narrow: both.
        let wide = NowPlayingView(frame: NSRect(x: 0, y: 0, width: 400, height: Tokens.Sidebar.nowPlayingHeight))
        wide.show(tab)
        wide.layoutSubtreeIfNeeded()
        #expect(wide.toolTip == nil)
        let narrow = NowPlayingView(frame: NSRect(x: 0, y: 0, width: 190, height: Tokens.Sidebar.nowPlayingHeight))
        narrow.show(tab)
        narrow.layoutSubtreeIfNeeded()
        #expect(narrow.toolTip == tab.displayTitle)
    }

    @Test func hidingCallsBackAndVoiceOverCanHideIt() {
        let view = NowPlayingView(frame: NSRect(x: 0, y: 0, width: 228, height: Tokens.Sidebar.nowPlayingHeight))
        var hidden = 0
        view.onHide = { hidden += 1 }
        view.hideButton.accessibilityPerformPress()
        #expect(hidden == 1)
        let actions = view.accessibilityCustomActions() ?? []
        #expect(actions.count == 2)
        _ = actions.last?.handler?()
        #expect(hidden == 2)
        #expect(view.hideButton.accessibilityLabel() == "Hide")
    }

    @Test func theSidebarStacksACardForEachTabAndEachHidesItsOwn() {
        let was = Tokens.Sidebar.size
        defer { Tokens.Sidebar.size = was }
        let tabs = ["One", "Two", "Three"].map { Tab(url: URL(string: "https://\($0.lowercased()).example/"), title: $0, spaceID: UUID()) }
        for size in Tokens.Sidebar.Size.allCases {
            Tokens.Sidebar.size = size
            let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 700))
            var hidden: [UUID] = []
            sidebar.onNowPlayingHide = { hidden.append($0.id) }
            sidebar.setNowPlaying(tabs.map { (tab: $0, paused: false) })
            sidebar.layoutSubtreeIfNeeded()
            let cards = sidebar.nowPlayingCards
            #expect(cards.map { $0.tab?.id } == tabs.map(\.id))
            // Top to bottom: row height each, small gaps, same width.
            for (upper, lower) in zip(cards, cards.dropFirst()) {
                #expect(lower.frame.minY == upper.frame.maxY + Tokens.Space.x1)
                #expect(lower.frame.width == upper.frame.width)
            }
            #expect(cards.allSatisfy { $0.frame.height == Tokens.Sidebar.nowPlayingHeight })
            // Each has a VoiceOver label naming its tab.
            #expect(cards.map { $0.accessibilityLabel() ?? "" } == tabs.map { "Now playing: \($0.displayTitle)" })
            cards[1].hideButton.accessibilityPerformPress()
            #expect(hidden == [tabs[1].id])
            // Same tabs keep their cards; removing one leaves the others in place.
            sidebar.setNowPlaying([(tab: tabs[0], paused: true), (tab: tabs[2], paused: false)], hiding: tabs[1].id)
            #expect(sidebar.nowPlayingCards.first === cards[0])
            #expect(sidebar.nowPlayingCards.last === cards[2])
            #expect(cards[0].isPaused)
            #expect(cards[1].isLeaving)
        }
    }

    private func wait(_ what: String, seconds: Double = 8, until done: () async throws -> Bool) async throws {
        let start = Date()
        while !(try await done()) {
            if Date().timeIntervalSince(start) > seconds { Issue.record("timed out: \(what)"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// A page with a Play of its own at its top, in a window's tab, paused from its Now Playing card from another tab.
    /// The page is muted and its audio is silence, too short for WebKit to make the test host the Mac's Now Playing app.
    private func pausedFromItsCard(playing: String = "a.play(); 1", once ready: String = "true", _ body: (BrowserWindowController, _ tab: Tab, _ other: Tab, WKWebView) async throws -> Void) async throws {
        let html = """
        <!doctype html><title>Music</title><style>body { margin: 0 } button { display: block; width: 200px; height: 100px }</style>
        <button onclick="a.paused ? a.play() : a.pause()">Play</button>
        <script>\(NowPlayingCaptureTests.helpers) window.a = new Audio(wav(0.5)); a.loop = true;</script>
        """
        let server = try LocalPageServer { _, _ in .html(html) }
        let address = try await server.start()
        defer { server.stop() }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
        let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: false)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        tab.load(address.appendingPathComponent("music"))
        try await LongVideoSessionTests.Session.waitUntilLoaded(tab)
        let webView = try #require(tab.webView)
        try #require(webView.setPageAudioMuted(true) == true, "this WebKit can't mute the page, so it isn't run with sound")
        try await wait("the page is up") { try await webView.evaluateJavaScript("!!window.a") as? Bool == true }
        _ = try await webView.evaluateJavaScript(playing)
        try await wait("it plays") { try await webView.evaluateJavaScript("!!(\(ready))") as? Bool == true && tab.soundsForNowPlaying }
        manager.select(other)
        try await wait("its card shows") { card(of: tab, in: controller) != nil }
        let shown = try #require(card(of: tab, in: controller))
        shown.playButton.accessibilityPerformPress()
        #expect(tab.isPlaybackPaused && shown.isPaused)
        try await wait("paused from its card") { try await isPaused(webView) }
        try await body(controller, tab, other, webView)
    }

    private func card(of tab: Tab, in controller: BrowserWindowController) -> NowPlayingView? {
        controller.sidebar.nowPlayingCards.first { $0.tab === tab && !$0.isLeaving }
    }

    private func isPaused(_ webView: WKWebView) async throws -> Bool { try await webView.evaluateJavaScript("a.paused") as? Bool == true }

    /// The page is laid out: a click on one still without a size hits nothing.
    private func hasSize(_ webView: WKWebView) async throws -> Bool { (try await webView.evaluateJavaScript("innerHeight") as? Double ?? 0) > 100 }

    /// A real click `y` points from the page's top.
    private func click(_ webView: WKWebView, y: CGFloat) throws {
        let window = try #require(webView.window)
        let point = webView.convert(NSPoint(x: 100, y: webView.isFlipped ? y : webView.bounds.height - y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
    }

    /// A press in the page gives it its Play back and starts nothing by itself; the card comes back with the sound.
    @Test func aTabPausedFromItsCardPlaysAgainFromItsPage() async throws {
        try await pausedFromItsCard { controller, tab, other, webView in
            controller.tabManager.select(tab)
            try await wait("its page shows") { webView.window != nil }
            try await wait("its page has its size") { try await hasSize(webView) }
            try click(webView, y: 300)
            #expect(!tab.isPlaybackPaused)
            try await Task.sleep(for: .milliseconds(500))
            #expect(try await isPaused(webView))
            try click(webView, y: 50)
            try await wait("the page's Play plays it") { try await !isPaused(webView) && tab.soundsForNowPlaying }
            controller.tabManager.select(other)
            try await wait("its card is back") { card(of: tab, in: controller)?.isPaused == false }
        }
    }

    @Test func aSongAlreadySuspendedByWebKitStillCountsAsAFile() async throws {
        try await pausedFromItsCard { _, _, _, webView in
            // WebKit can suspend playback before the frame runs the card's script.
            let file = try await webView.runOwnScript("(\(PageCalls.find("captureSound"))).hold()", world: .page)
            #expect(file as? Bool == true)
        }
    }

    @Test func handingControlBackStopsAFileWebKitResumed() async throws {
        try await pausedFromItsCard { controller, tab, _, webView in
            controller.tabManager.select(tab)
            try await wait("its page has its size") { try await hasSize(webView) }
            // Exercise the case where lifting WebKit's suspension restarts the song before the click.
            tab.setPlaybackPaused(false)
            try await wait("WebKit resumed the song") { try await !isPaused(webView) }
            CaptureSound.shared.goOn(in: webView, withRefused: false)
            #expect(try await isPaused(webView))
            try click(webView, y: 50)
            try await wait("the page's Play still works") { try await !isPaused(webView) }
        }
    }

    @Test func aPressBeforeTheFramesAnswerKeepsTheSongPaused() async throws {
        try await pausedFromItsCard { controller, tab, _, webView in
            controller.tabManager.select(tab)
            try await wait("its page has its size") { try await hasSize(webView) }
            tab.setPlaybackPaused(false)
            try await wait("the song plays again") { try await !isPaused(webView) }
            try await wait("the frame reported the song") {
                CaptureSound.shared.heard(in: webView).contains { $0.heard == .other }
            }
            // Give control back in the same turn, before any frame can answer hold().
            tab.setPlaybackPaused(true)
            tab.givePlaybackBack()
            #expect(!tab.isPlaybackPaused)
            try await Task.sleep(for: .milliseconds(500))
            #expect(try await isPaused(webView))
            try click(webView, y: 50)
            try await wait("the page's Play plays it") { try await !isPaused(webView) }
        }
    }

    /// Paused before the page said what it plays: it counts as a file, so a press in the page doesn't start it again.
    @Test func aPageThatHasntSaidWhatItPlaysCountsAsAFile() {
        let webView = WKWebView()
        #expect(CaptureSound.shared.hold(in: webView).mayPlayFile)
    }

    /// A file the page plays through Web Audio: a press beside its Play starts nothing, not even its audio context, and
    /// Play brings both back.
    @Test func aFilePlayedThroughWebAudioStaysPausedWithItsContext() async throws {
        let playing = "window.c = new AudioContext(); c.createMediaElementSource(a).connect(c.destination); c.resume(); a.play(); 1"
        try await pausedFromItsCard(playing: playing, once: "c.state === 'running'") { controller, tab, _, webView in
            controller.tabManager.select(tab)
            try await wait("its page shows") { webView.window != nil }
            try await wait("its page has its size") { try await hasSize(webView) }
            try click(webView, y: 300)
            #expect(!tab.isPlaybackPaused)
            try await Task.sleep(for: .milliseconds(500))
            #expect(try await isPaused(webView))
            #expect(try await webView.evaluateJavaScript("c.state") as? String != "running")
            try click(webView, y: 50)
            try await wait("the page's Play plays it") { try await !isPaused(webView) }
            try await wait("its context runs again") { try await webView.evaluateJavaScript("c.state") as? String == "running" }
        }
    }

    /// Landed on without a press in the page (the tab beside it closed, ⌃Tab going by): still paused from its card.
    @Test func passingThroughATabPausedFromItsCardKeepsTheCard() async throws {
        try await pausedFromItsCard { controller, tab, other, webView in
            controller.tabManager.select(tab)
            try await wait("its page shows") { webView.window != nil }
            #expect(tab.isPlaybackPaused && card(of: tab, in: controller) == nil)
            controller.tabManager.select(other)
            try await wait("its card is back, paused") { card(of: tab, in: controller)?.isPaused == true }
            card(of: tab, in: controller)?.playButton.accessibilityPerformPress()
            try await wait("the card plays it") { try await !isPaused(webView) }
        }
    }

    /// VoiceOver presses the page's Play inside the page: the web view gets no click.
    @Test func aPressThatIsntAClickPlaysATabPausedFromItsCard() async throws {
        try await pausedFromItsCard { controller, tab, _, webView in
            controller.tabManager.select(tab)
            try await wait("its page shows") { webView.window != nil }
            // Run with a user gesture, as VoiceOver's press is.
            _ = try await webView.evaluateJavaScript("document.querySelector('button').click(); 1")
            try await wait("the page's Play plays it") { try await !isPaused(webView) }
            #expect(!tab.isPlaybackPaused)
        }
    }

    /// ⌘R or an address typed in the tab: no press in the page, and nothing of the page you paused is left.
    @Test func anotherPageInATabPausedFromItsCardPlays() async throws {
        try await pausedFromItsCard { controller, tab, _, webView in
            controller.tabManager.select(tab)
            try await wait("its page shows") { webView.window != nil }
            #expect(tab.isPlaybackPaused)
            tab.reload()
            try await wait("the page is let go") { !tab.isPlaybackPaused }
        }
    }

    /// Asleep, it has no page left for the card's Play to play: the card goes.
    @Test func aTabPausedFromItsCardThatFallsAsleepHasNoCard() async throws {
        try await pausedFromItsCard { controller, tab, _, _ in
            tab.debugSleepNow()
            #expect(tab.isAsleep && !tab.isPlaybackPaused)
            try await wait("its card goes") { card(of: tab, in: controller) == nil }
        }
    }

    /// Out of the tab list there's no card at all: one click on the page's Play plays it.
    @Test func aTabPausedFromItsCardPlaysInZigzagMini() async throws {
        try await pausedFromItsCard { controller, tab, _, webView in
            controller.openInMini(tab)
            try await wait("its page is in the Mini") { webView.window != nil && webView.window !== controller.window }
            let mini = try #require(webView.window)
            defer { mini.close() }
            try await wait("its page has its size") { try await hasSize(webView) }
            #expect(tab.isPlaybackPaused)
            try click(webView, y: 50)
            try await wait("the page's Play plays it") { try await !isPaused(webView) }
        }
    }
}

/// A page playing only its own camera or microphone, on a real page with WebKit's stand-in devices (nothing real is
/// opened, and the page is muted): no speaker and no Now Playing card. Real sound, and a call's remote audio, keep it.
@MainActor
@Suite(.serialized)
struct NowPlayingCaptureTests {
    private let site = "https://meet.example.com"

    nonisolated fileprivate static let helpers = """
    window.mic = () => navigator.mediaDevices.getUserMedia({ audio: true });
    window.wav = (seconds) => { const rate = 8000, n = rate * seconds, b = new ArrayBuffer(44 + n * 2), v = new DataView(b);
      const s = (o, t) => { for (let i = 0; i < t.length; i++) v.setUint8(o + i, t.charCodeAt(i)); };
      s(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); s(8, 'WAVE'); s(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);
      v.setUint16(22, 1, true); v.setUint32(24, rate, true); v.setUint32(28, rate * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
      s(36, 'data'); v.setUint32(40, n * 2, true);
      return URL.createObjectURL(new Blob([b], { type: 'audio/wav' })); };
    window.worklet = async (c) => {
      const code = "registerProcessor('quiet', class extends AudioWorkletProcessor { process() { return true; } });";
      await c.audioWorklet.addModule(URL.createObjectURL(new Blob([code], { type: 'application/javascript' })));
      return new AudioWorkletNode(c, 'quiet');
    };
    window.loopback = async (s, onTrack) => {
      const a = new RTCPeerConnection(), b = new RTCPeerConnection();
      a.onicecandidate = (e) => e.candidate && b.addIceCandidate(e.candidate);
      b.onicecandidate = (e) => e.candidate && a.addIceCandidate(e.candidate);
      b.ontrack = (e) => onTrack(e.streams[0]);
      s.getTracks().forEach((t) => a.addTrack(t, s));
      const o = await a.createOffer(); await a.setLocalDescription(o); await b.setRemoteDescription(o);
      const r = await b.createAnswer(); await b.setLocalDescription(r); await a.setRemoteDescription(r);
      window.peers = [a, b];
    };
    """

    /// Each page: what it runs once the page is up.
    nonisolated static let captureOnly: [String: String] = [
        "microphone": "window.s = await mic();",
        "camera": "window.s = await navigator.mediaDevices.getUserMedia({ video: true });",
        "microphone through Web Audio at zero gain": """
            window.s = await mic(); const c = window.c = new AudioContext(), g = c.createGain(); g.gain.value = 0;
            c.createMediaStreamSource(s).connect(g).connect(c.destination); await c.resume();
            """,
        "microphone through a script processor": """
            window.s = await mic(); const c = window.c = new AudioContext(), p = c.createScriptProcessor(4096, 1, 1);
            p.onaudioprocess = () => {}; c.createMediaStreamSource(s).connect(p); p.connect(c.destination); await c.resume();
            """,
        "microphone through a worklet": """
            window.s = await mic(); const c = window.c = new AudioContext(), n = await worklet(c);
            c.createMediaStreamSource(s).connect(n); n.connect(c.destination); await c.resume();
            """,
        "recorder with a level meter": """
            window.s = await mic(); window.r = new MediaRecorder(s); r.start(250);
            const c = window.c = new AudioContext(), a = c.createAnalyser(); c.createMediaStreamSource(s).connect(a); a.connect(c.destination); await c.resume();
            """,
        "muted preview": """
            window.s = await navigator.mediaDevices.getUserMedia({ audio: true, video: true });
            const v = document.createElement('video'); v.muted = true; v.srcObject = s; document.body.append(v); await v.play();
            """,
        "audio element playing the microphone": """
            window.s = await mic(); const a = new Audio(); a.srcObject = s; await a.play();
            """,
    ]

    nonisolated static let sound: [String: String] = [
        "silent audio file": "window.a = new Audio(wav(0.5)); a.loop = true; await a.play();",
        "a call's remote audio": """
            window.s = await mic(); await loopback(s, (remote) => { const a = window.a = new Audio(); a.srcObject = remote; a.play(); });
            """,
        "a call's remote audio through Web Audio": """
            window.s = await mic(); const c = window.c = new AudioContext(), n = await worklet(c);
            c.createMediaStreamSource(s).connect(n); n.connect(c.destination); await c.resume();
            await loopback(s, (remote) => c.createMediaStreamSource(remote).connect(c.destination));
            """,
        "a game's sound beside the microphone": """
            window.s = await mic(); const c = window.c = new AudioContext(), n = await worklet(c);
            c.createMediaStreamSource(s).connect(n); n.connect(c.destination);
            const o = c.createOscillator(); o.connect(c.destination); o.start(); await c.resume();
            """,
        "audio in a frame beside a microphone meter": """
            window.s = await mic(); const c = window.c = new AudioContext(), n = await worklet(c);
            c.createMediaStreamSource(s).connect(n); n.connect(c.destination); await c.resume();
            const f = document.createElement('iframe'); f.srcdoc = '<audio loop></audio>'; document.body.append(f);
            await new Promise((done) => f.onload = done);
            const a = f.contentDocument.querySelector('audio'); a.src = wav(0.5); await a.play();
            """,
        "Web Audio in a blank frame beside a microphone meter": """
            window.s = await mic(); const c = window.c = new AudioContext(), n = await worklet(c);
            c.createMediaStreamSource(s).connect(n); n.connect(c.destination); await c.resume();
            const f = document.createElement('iframe'); document.body.append(f);
            const w = f.contentWindow, g = new w.AudioContext(), o = g.createOscillator(); o.connect(g.destination); o.start(); await g.resume();
            """,
        "a page saying it plays only its capture without using one": """
            window.a = new Audio(wav(0.5)); a.loop = true; await a.play();
            setInterval(() => webkit.messageHandlers.\(CaptureSound.messageName).postMessage({ id: 'made-up', heard: 'capture' }), 100);
            """,
    ]

    /// `body` run on a muted page that may use WebKit's stand-in camera and microphone; the tab, once it has run. Its
    /// sound files last half a second, too short for WebKit to make the test host the Mac's Now Playing app.
    private func page(running body: String, _ check: (Tab, WKWebView) async throws -> Void) async throws {
        let suite = "zigzag-capture-sound-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer { SitePermissions.defaults = was; defaults.removePersistentDomain(forName: suite) }
        SitePermissions.setChoice(.allow, for: .camera, origin: site, profile: Profile.defaultID)
        SitePermissions.setChoice(.allow, for: .microphone, origin: site, profile: Profile.defaultID)
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = tab.ensureWebView()
        let preferences = webView.configuration.preferences
        WebKitSetup.setIfAvailable(true, key: "mockCaptureDevicesEnabled", in: preferences)
        WebKitSetup.setIfAvailable(false, key: "mediaCaptureRequiresSecureConnection", in: preferences)
        WebKitSetup.setIfAvailable(false, key: "getUserMediaRequiresFocus", in: preferences)
        try #require(webView.setPageAudioMuted(true) == true, "this WebKit can't mute the page, so it isn't run with sound")
        // On screen, as capture needs, far off to the side.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.orderFrontRegardless()
        defer {
            webView.evaluateJavaScript("window.s && s.getTracks().forEach((t) => t.stop()); window.c && c.close(); window.a && a.pause(); 1")
            window.close()
        }
        webView.loadHTMLString("<p id='ready'></p><script>\(Self.helpers)</script>", baseURL: URL(string: site + "/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('ready')")) as? Bool == true { break }
        }
        let ran = try await webView.callAsyncJavaScript("try { \(body) return 'ran'; } catch (e) { return String(e); }", contentWorld: .page) as? String
        try #require(ran == "ran", "the page didn't run: \(ran ?? "?")")
        try await check(tab, webView)
    }

    @Test(arguments: captureOnly.keys.sorted())
    func aPagePlayingOnlyItsCaptureGetsNoCard(_ name: String) async throws {
        try await page(running: Self.captureOnly[name]!) { tab, webView in
            // Long enough for WebKit to say what it says of a Web Audio graph, and the page what it plays.
            try await Task.sleep(for: .seconds(2))
            #expect(!tab.soundsForNowPlaying, "\(name)")
            #expect(!NowPlayingChoice.isSounding(playing: tab.soundsForNowPlaying, pausedFromCard: false, inMiniPlayer: false))
            #expect(!tab.showsSpeaker)
            #expect(TabRowView.soundWords(for: tab, page: nil) == nil)
            // Keep WebKit's activity signal for tab lifecycle decisions.
            #expect(tab.isPlayingAudio == (webView.value(forKey: "_isPlayingAudio") as? Bool ?? false), "\(name)")
        }
    }

    /// WebKit collects the page's unused objects between the microphone coming and playing: its tracks are still known.
    @Test(arguments: [
        "const a = window.a = new Audio(); a.srcObject = s; await a.play();",
        "const c = window.c = new AudioContext(), n = await worklet(c); c.createMediaStreamSource(s).connect(n); n.connect(c.destination); await c.resume();",
    ])
    func aMicrophoneIsKnownAfterACollection(_ play: String) async throws {
        try await page(running: """
            window.s = await mic();
            const pause = () => new Promise((done) => setTimeout(done, 10));
            const unused = new WeakRef({});
            await pause();
            for (let i = 0; i < 300 && unused.deref(); i++) { for (let k = 0; k < 20; k++) new Array(200000).fill({}); await pause(); }
            window.collected = !unused.deref();
            \(play)
            """) { tab, webView in
            #expect(try await webView.evaluateJavaScript("window.collected") as? Bool == true)
            for _ in 0..<60 where !tab.isPlayingAudio || !tab.playsOnlyItsCapture { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.isPlayingAudio)
            #expect(tab.playsOnlyItsCapture)
            #expect(!tab.soundsForNowPlaying)
            let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
            row.configure(tab: tab)
            #expect(!row.showsAudio)
            #expect(TabRowView.captureMark(for: tab) == .microphone)
            tab.setMuted(true)
            #expect(row.showsAudio)
            #expect(TabRowView.soundWords(for: tab, page: nil) != nil)
        }
    }

    @Test(arguments: sound.keys.sorted())
    func realSoundAndACallsAudioKeepTheirCard(_ name: String) async throws {
        try await page(running: Self.sound[name]!) { tab, _ in
            for _ in 0..<100 where !tab.soundsForNowPlaying { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.soundsForNowPlaying, "\(name)")
            #expect(tab.showsSpeaker)
            // And it stays.
            try await Task.sleep(for: .seconds(1))
            #expect(tab.soundsForNowPlaying, "\(name)")
        }
    }

    /// Sound with no Play on its page: what the page runs, and whether it's heard.
    nonisolated static let live: [String: (run: String, heard: String)] = [
        "a call": (sound["a call's remote audio"]!, "window.a && !a.paused"),
        "a call you only listen to": ("""
            const c = window.c = new AudioContext(), d = c.createMediaStreamDestination(), o = c.createOscillator(); o.connect(d); o.start(); await c.resume();
            window.a = new Audio(); a.srcObject = d.stream; await a.play();
            """, "!a.paused && c.state === 'running'"),
        "a game": (game, "c.state === 'running'"),
        "a game beside an unused player": (game + "document.body.append(new Audio(wav(0.5)));", "c.state === 'running'"),
        "a game beside a song": (game + "window.a = new Audio(wav(0.5)); a.loop = true; window.song = a; await a.play();", "c.state === 'running'"),
    ]
    nonisolated private static let game = """
        const c = window.c = new AudioContext(), o = c.createOscillator(); o.connect(c.destination); o.start(); await c.resume();

        """

    /// Paused from its card, it goes on once you press in the page. A song beside it has a Play and stays paused.
    @Test(arguments: live.keys.sorted())
    func whatHasNoPlayOnItsPageGoesOnOnceYouPressInIt(_ name: String) async throws {
        let sound = Self.live[name]!
        try await page(running: sound.run) { tab, webView in
            @MainActor func waitUntil(heard: Bool) async throws -> Bool {
                for _ in 0..<100 {
                    if try await webView.evaluateJavaScript("!!(\(sound.heard))") as? Bool == heard { return true }
                    try await Task.sleep(for: .milliseconds(50))
                }
                return false
            }
            for _ in 0..<100 where !tab.soundsForNowPlaying { try await Task.sleep(for: .milliseconds(50)) }
            try #require(tab.soundsForNowPlaying)
            try #require(try await waitUntil(heard: true))
            tab.setPlaybackPaused(true)
            #expect(try await waitUntil(heard: false))
            tab.givePlaybackBack()
            #expect(!tab.isPlaybackPaused)
            #expect(try await waitUntil(heard: true))
            #expect(try await webView.evaluateJavaScript("!window.song || song.paused") as? Bool == true)

            // The main frame can still be waiting to send its first report when both presses arrive.
            CaptureSound.shared.forget(webView)
            tab.setPlaybackPaused(true)
            tab.givePlaybackBack()
            #expect(try await waitUntil(heard: true))
            #expect(try await webView.evaluateJavaScript("!window.song || song.paused") as? Bool == true)
        }
    }

    /// A page's word counts only while it holds a device, only from the page itself, and never over another frame's
    /// sound.
    @Test func theWordIsTakenOnlyWhileADeviceIsInUse() {
        typealias Frame = (main: Bool, heard: CaptureSound.Heard)
        let main: [Frame] = [(true, .capture)]
        #expect(CaptureSound.playsOnlyCapture(holdingDevice: true, frames: main, otherFrameMedia: false))
        #expect(!CaptureSound.playsOnlyCapture(holdingDevice: false, frames: main, otherFrameMedia: false))
        #expect(!CaptureSound.playsOnlyCapture(holdingDevice: true, frames: main, otherFrameMedia: true))
        #expect(!CaptureSound.playsOnlyCapture(holdingDevice: true, frames: main + [(false, .other)], otherFrameMedia: false))
        #expect(CaptureSound.playsOnlyCapture(holdingDevice: true, frames: main + [(false, .nothing)], otherFrameMedia: false))
        #expect(!CaptureSound.playsOnlyCapture(holdingDevice: true, frames: [(false, .capture)], otherFrameMedia: false))
        #expect(!CaptureSound.playsOnlyCapture(holdingDevice: true, frames: [], otherFrameMedia: false))
    }

    /// The microphone stopped while its meter's graph still runs: the page's word goes with the device.
    @Test func aStoppedMicrophonesWordIsDropped() async throws {
        try await page(running: Self.captureOnly["microphone through a worklet"]!) { tab, webView in
            for _ in 0..<60 where !tab.playsOnlyItsCapture { try await Task.sleep(for: .milliseconds(50)) }
            #expect(tab.playsOnlyItsCapture)
            _ = try await webView.evaluateJavaScript("s.getTracks().forEach((t) => t.stop()); 1")
            // WebKit says the device is free a few seconds after.
            for _ in 0..<60 where tab.playsOnlyItsCapture { try await Task.sleep(for: .milliseconds(250)) }
            #expect(webView.microphoneCaptureState == .none)
            #expect(!tab.playsOnlyItsCapture)
        }
    }

    /// The page's own promise still settles as before: a refusal it doesn't catch is reported to it as unhandled.
    @Test func aRefusedRequestStaysUnhandledForThePage() async throws {
        try await page(running: """
            window.unhandled = 'none';
            addEventListener('unhandledrejection', (e) => { window.unhandled = e.reason && e.reason.name; });
            navigator.mediaDevices.getUserMedia({});
            """) { _, webView in
            var unhandled = "none"
            for _ in 0..<40 where unhandled == "none" {
                try await Task.sleep(for: .milliseconds(50))
                unhandled = (try? await webView.evaluateJavaScript("window.unhandled")) as? String ?? "none"
            }
            #expect(unhandled == "TypeError")
        }
    }
}
