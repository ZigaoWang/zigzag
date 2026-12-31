import Foundation
import JavaScriptCore
import WebKit
import Testing
@testable import Zigzag

/// The rules behind fixes that people would only notice going wrong: what Try Again re-runs, which saved logins
/// may fill where, and old data from a newer version still reading.
@MainActor
struct ShipFixesTests {
    @Test func tryAgainRunsOnlyWhatFailed() {
        let all: ImportCoordinator.Choice = [.passwords, .bookmarks, .history]
        // Chrome's passwords stayed locked: only passwords again, never history (which would double the counts).
        let locked = ImportProblem(message: "", fix: .retry, retries: ImportCoordinator.Choice.passwords.rawValue)
        #expect(ImportCoordinator.Choice.retrying([locked], else: all) == .passwords)
        // A primary password is about passwords too.
        let primary = ImportProblem(message: "", fix: .primaryPassword)
        #expect(ImportCoordinator.Choice.retrying([primary], else: all) == .passwords)
        // A problem that doesn't say what failed: everything, as before.
        let unknown = ImportProblem(message: "", fix: .retry)
        #expect(ImportCoordinator.Choice.retrying([unknown], else: all) == all)
        // Nothing to retry: everything.
        #expect(ImportCoordinator.Choice.retrying([], else: all) == all)
    }

    /// #272: with the sidebar hidden, a background new tab shows a note; with it visible the new row does, and over the desk there's no page for it.
    @Test func newTabNoteOnlyWithTheSidebarOutOfSight() {
        #expect(NewTabNote.shows(sidebarVisible: false, sidebarFloating: false, deskVisible: false))
        #expect(!NewTabNote.shows(sidebarVisible: true, sidebarFloating: false, deskVisible: false))
        #expect(!NewTabNote.shows(sidebarVisible: false, sidebarFloating: true, deskVisible: false))
        #expect(!NewTabNote.shows(sidebarVisible: false, sidebarFloating: false, deskVisible: true))
    }

    /// #272: a page's link opened behind it shows one, whatever the page passed along with the link.
    @Test func aPagesLinkOpenedBehindShowsItsRow() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.root.sidebarVisible = false
        controller.tab(tab, openURL: try #require(URL(string: "about:blank#behind")), disposition: .backgroundTab, by: tab.linkSender(wasClicked: true))
        #expect(controller.newTabNote.isShowing)
    }

    /// #272: WebKit's empty tab shows the site it's about to load; once the tab has a page, its own title, live.
    @Test func newTabRowFollowsTheTabsTitle() {
        let site = URL(string: "https://www.youtube.com/watch?v=1")!
        let empty = Tab(url: nil, spaceID: UUID())
        #expect(NewTabNote.placeholder(for: empty, site: site) == "www.youtube.com")
        #expect(NewTabNote.placeholder(for: Tab(url: site, spaceID: UUID()), site: site) == nil)

        let peek = NewTabPeekView(tab: empty, site: site)
        #expect(peek.row.title.stringValue == "www.youtube.com")
        empty.customTitle = "A Video"
        #expect(peek.row.title.stringValue == "A Video")
        let titled = Tab(url: site, title: "YouTube", spaceID: UUID())
        let live = NewTabPeekView(tab: titled, site: site)
        #expect(live.row.title.stringValue == "YouTube")
        titled.customTitle = "Another Video"
        #expect(live.row.title.stringValue == "Another Video")
        #expect(NewTabNote.announcement(for: "A Video").contains("A Video"))
    }

    /// #272: each new tab's row comes out at its own place in the list; one scrolled past comes out at that end of the
    /// list in sight, stacked inward in list order and clear of the others.
    @Test func newTabRowsEachTakeTheirOwnPlace() {
        let h: CGFloat = 30, gap: CGFloat = 2, sight: ClosedRange<CGFloat> = 100...400
        #expect(NewTabNote.slots(rows: [120, 152, 184], visible: sight, height: h, gap: gap) == [120, 152, 184])
        // Below the fold: up from the bottom, the last lowest.
        #expect(NewTabNote.slots(rows: [500, 532], visible: sight, height: h, gap: gap) == [338, 370])
        // Above: down from the top. Nowhere (in a closed folder): the bottom.
        #expect(NewTabNote.slots(rows: [10, nil], visible: sight, height: h, gap: gap) == [100, 370])
        // A stacked one steps past a row already there.
        #expect(NewTabNote.slots(rows: [370, 600], visible: sight, height: h, gap: gap) == [370, 338])
    }

    @Test func oldHTTPLoginsFillOnTheSecureSiteOnly() throws {
        let http = try #require(Origin(URL(string: "http://example.com/login")))
        let https = try #require(Origin(URL(string: "https://example.com/")))
        let other = try #require(Origin(URL(string: "https://example.org/")))
        let port = try #require(Origin(URL(string: "https://example.com:8443/")))
        #expect(https.fills(on: https))
        #expect(http.fills(on: https))       // upgraded to the secure page
        #expect(!https.fills(on: http))      // never the other way round
        #expect(!http.fills(on: other))      // never another site
        #expect(!http.fills(on: port))       // nor another port
    }

    @Test func unknownSpaceColourStillReads() throws {
        let json = Data(#"["sky", "ultraviolet", "mint"]"#.utf8)
        let colours = try JSONDecoder().decode([SpaceColor].self, from: json)
        #expect(colours == [.sky, .graphite, .mint])
    }

    @Test func aPageInFullScreenKeepsTheSizeWebKitGaveIt() {
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        // The tab is kept for the whole test: the card shows a page in its tab's holder, and finds none without the tab.
        let tab = Tab(url: nil, spaceID: UUID(), configuration: WKWebViewConfiguration())
        let webView = tab.ensureWebView()
        card.show(webView)
        card.layoutSubtreeIfNeeded()
        #expect(webView.frame.size == NSSize(width: 800, height: 600))
        // A video goes full screen: WebKit takes the page into a window of its own, the size of the screen.
        let screen = NSView(frame: NSRect(x: 0, y: 0, width: 1512, height: 949))
        screen.addSubview(webView)
        webView.frame = screen.bounds
        // The card lays itself out meanwhile (the page shown changes, the window resizes): the page isn’t its to size.
        card.showsHeader = false
        card.setFrameSize(NSSize(width: 700, height: 500))
        card.layoutSubtreeIfNeeded()
        #expect(webView.frame == screen.bounds)
    }

    @Test func aPageBackFromFullScreenBehindAnotherLeavesTheCard() throws {
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let videoTab = Tab(url: nil, spaceID: UUID(), configuration: WKWebViewConfiguration())
        let otherTab = Tab(url: nil, spaceID: UUID(), configuration: WKWebViewConfiguration())
        let video = videoTab.ensureWebView(), other = otherTab.ensureWebView()
        card.show(video)
        let holder = try #require(videoTab.pageHolder), clip = try #require(holder.superview)
        // In full screen, in WebKit's window, while you switch to another tab in the browser window: its holder stays
        // in the card, under the page now shown, for WebKit to put it back in.
        let fullScreen = NSView()
        fullScreen.addSubview(video)
        card.show(other)
        clip.addSubview(holder, positioned: .below, relativeTo: otherTab.pageHolder)
        // Its full screen ends: WebKit puts it back where it was.
        holder.addSubview(video)
        #expect(video.isDescendant(of: card))
        card.pageLeftFullScreen(video)
        #expect(!video.isDescendant(of: card))
        #expect(holder.superview == nil)
        #expect(other.isDescendant(of: card))
        // The page shown is never taken out.
        card.pageLeftFullScreen(other)
        #expect(other.isDescendant(of: card))
    }
}

/// Passwords across one site's parts, never across sites, by the Public Suffix List.
struct SiteMatchingTests {
    @Test func findsTheRegistrableDomain() {
        #expect(PublicSuffix.registrableDomain("www.netflix.com") == "netflix.com")
        #expect(PublicSuffix.registrableDomain("news.bbc.co.uk") == "bbc.co.uk")
        #expect(PublicSuffix.registrableDomain("alice.github.io") == "alice.github.io")
        #expect(PublicSuffix.registrableDomain("co.uk") == nil)
        #expect(PublicSuffix.registrableDomain("github.io") == nil)
        #expect(PublicSuffix.registrableDomain("192.168.1.1") == nil)
        #expect(PublicSuffix.registrableDomain("localhost") == nil)
    }

    @Test func fillsAcrossOneSiteOnly() {
        func origin(_ s: String) -> Origin { Origin(URL(string: s))! }
        #expect(origin("https://www.netflix.com").fills(on: origin("https://netflix.com")))
        #expect(origin("https://m.facebook.com").fills(on: origin("https://www.facebook.com")))
        #expect(origin("http://www.example.com").fills(on: origin("https://login.example.com")))
        #expect(!origin("https://login.example.com").fills(on: origin("http://www.example.com")))   // never onto an insecure page
        #expect(!origin("https://alice.github.io").fills(on: origin("https://bob.github.io")))     // different owners
        #expect(!origin("https://bbc.co.uk").fills(on: origin("https://evil.co.uk")))
        #expect(!origin("https://example.com").fills(on: origin("https://example.com.evil.net")))
        #expect(!origin("https://example.com:8443").fills(on: origin("https://www.example.com")))
    }
}

/// Folders of pinned pages: kept together, in order, never holding pages that are gone.
struct BookmarkFolderTests {
    private func pages(_ names: String...) -> [Bookmark] { names.map { Bookmark(url: URL(string: "https://\($0).com")!, title: $0) } }

    @Test func gathersAFoldersPagesWhereTheFirstIs() {
        let b = pages("a", "b", "c", "d", "e")
        let folder = BookmarkFolder(name: "Work", bookmarkIDs: [b[3].id, b[1].id])
        let (list, folders) = Library.tidied(b, [folder])
        #expect(list.map(\.title) == ["a", "b", "d", "c", "e"])
        #expect(folders[0].bookmarkIDs == [b[1].id, b[3].id])   // the list's order
    }

    @Test func forgetsPagesThatAreGone() {
        let b = pages("a", "b")
        let gone = UUID()
        let (list, folders) = Library.tidied(b, [BookmarkFolder(name: "F", bookmarkIDs: [gone, b[1].id])])
        #expect(list.map(\.title) == ["a", "b"])
        #expect(folders[0].bookmarkIDs == [b[1].id])
    }

    @Test func leavesLoosePagesAndEmptyFoldersAlone() {
        let b = pages("a", "b", "c")
        let (list, folders) = Library.tidied(b, [BookmarkFolder(name: "Empty")])
        #expect(list.map(\.title) == ["a", "b", "c"])
        #expect(folders.count == 1 && folders[0].bookmarkIDs.isEmpty)
    }

    @Test func keepsTwoFoldersApart() {
        let b = pages("a", "b", "c", "d")
        let one = BookmarkFolder(name: "1", bookmarkIDs: [b[0].id, b[2].id])
        let two = BookmarkFolder(name: "2", bookmarkIDs: [b[1].id, b[3].id])
        let (list, _) = Library.tidied(b, [one, two])
        #expect(list.map(\.title) == ["a", "c", "b", "d"])
    }

    @Test func keepsASubfolderInsideItsParent() {
        let b = pages("a", "b", "c", "d", "e")
        let outer = BookmarkFolder(name: "Outer", bookmarkIDs: [b[1].id])
        var inner = BookmarkFolder(name: "Inner", bookmarkIDs: [b[4].id, b[3].id])
        inner.parentID = outer.id
        let (list, folders) = Library.tidied(b, [outer, inner])
        // Outer's own page, then Inner's pages, all together where Outer's first page was.
        #expect(list.map(\.title) == ["a", "b", "d", "e", "c"])
        #expect(folders.pages(in: outer.id) == Set([b[1].id, b[3].id, b[4].id]))
        #expect(folders.depth(of: inner.id) == 1)
    }

    @Test func aFolderNeverEndsUpInsideItself() {
        let b = pages("a", "b")
        var one = BookmarkFolder(name: "1", bookmarkIDs: [b[0].id])
        var two = BookmarkFolder(name: "2", bookmarkIDs: [b[1].id])
        one.parentID = two.id
        two.parentID = one.id
        let (list, folders) = Library.tidied(b, [one, two])
        #expect(list.count == 2)
        #expect(folders.contains { $0.parentID == nil })
    }

    @Test func anEmptySubfolderSitsAtTheTopOfItsParent() {
        let b = pages("a", "b")
        let outer = BookmarkFolder(name: "Outer", bookmarkIDs: [b[0].id, b[1].id])
        var empty = BookmarkFolder(name: "Empty")
        empty.parentID = outer.id
        let (list, folders) = Library.tidied(b, [outer, empty])
        #expect(list.map(\.title) == ["a", "b"])
        #expect(folders.children(of: outer.id).map(\.name) == ["Empty"])
    }

    @Test func olderLibrariesWithoutFoldersStillLoad() throws {
        let json = Data(#"{"id":"6B1E4C1E-0000-4000-8000-000000000002","name":"Home","color":"sky","bookmarks":[]}"#.utf8)
        let space = try JSONDecoder().decode(SpaceInfo.self, from: json)
        #expect(space.folders == nil)
    }

    // MARK: Swiping back and forward

    /// Back, the page slides right off the page before, which comes from a quarter of the width behind, dimmed at one
    /// level until it covers the card; forward, the next page slides in from the right over this one, which goes a quarter back and dims.
    /// The moving edge's shadow goes with it, and nothing ever goes past the page.
    @Test func theSlidesLayoutBackAndForward() {
        let back = { (offset: CGFloat) in SwipeSlide.layout(offset: offset, width: 800, direction: -1) }
        #expect(back(0) == SwipeSlide.Layout(page: 0, target: -200, shade: 0, dim: 1))
        #expect(back(400) == SwipeSlide.Layout(page: 400, target: -100, shade: 400, dim: 1))
        #expect(back(800) == SwipeSlide.Layout(page: 800, target: 0, shade: 800, dim: 0))
        #expect(back(-30) == back(0) && back(1200) == back(800))
        let forward = { (offset: CGFloat) in SwipeSlide.layout(offset: offset, width: 800, direction: 1) }
        #expect(forward(0) == SwipeSlide.Layout(page: 0, target: 800, shade: 800, dim: 0))
        #expect(forward(-400) == SwipeSlide.Layout(page: -100, target: 400, shade: 400, dim: 0.5))
        #expect(forward(-800) == SwipeSlide.Layout(page: -200, target: 0, shade: 0, dim: 1))
        #expect(SwipeSlide.edge(back(120), direction: -1) == 120 && SwipeSlide.edge(forward(-120), direction: 1) == 680)
    }

    private func decide(dx: CGFloat, dy: CGFloat = 0, back: Bool = true, forward: Bool = false,
                        scrolls: (left: Bool, right: Bool)? = (false, false), page: SwipeDecision.Page = .left,
                        waited: TimeInterval = 0.02, overFrame: Bool = false) -> SwipeDecision {
        SwipeDecision.decide(dx: dx, dy: dy, canGoBack: back, canGoForward: forward, pageScrolls: scrolls, page: page,
                             waited: waited, overFrame: overFrame)
    }

    @Test func onlyTheStartAndEndOfAScrollCanStartOrEndASwipe() {
        #expect(!SwipeNavigator.isMidGesture(.began))
        #expect(!SwipeNavigator.isMidGesture(.ended))
        #expect(!SwipeNavigator.isMidGesture(.cancelled))
        #expect(SwipeNavigator.isMidGesture(.changed))
        #expect(SwipeNavigator.isMidGesture(.stationary))
        #expect(SwipeNavigator.isMidGesture(.mayBegin))
        // A wheel's turn and the glide after a gesture carry no phase.
        #expect(SwipeNavigator.isMidGesture([]))
    }

    @Test func swipeGoesBackOnAPlainPage() {
        // A scroll toward the left edge goes back (fingers to the right, with natural scrolling), once it has gone
        // far enough to tell.
        #expect(decide(dx: 4) == .undecided)
        #expect(decide(dx: 14) == .track(-1))
        #expect(decide(dx: -14, forward: true) == .track(1))
        // Nowhere to go, or mostly down the page: a scroll.
        #expect(decide(dx: -14) == .ignore)
        #expect(decide(dx: 14, dy: 13) == .ignore)
        // A page that scrolls sideways that way keeps it.
        #expect(decide(dx: 14, scrolls: (true, false)) == .ignore)
        #expect(decide(dx: 14, scrolls: (false, true)) == .track(-1))
    }

    @Test func swipeFollowsTheMacsScrollingDirection() {
        // dx is the scroll, as macOS reports it after its scrolling direction setting: back is a scroll toward the
        // page's left edge, as in Safari. With natural scrolling that's fingers to the right; without it, fingers to
        // the left. Either way, a page with room on its left keeps a back swipe, and room on its right a forward one.
        #expect(decide(dx: 14, back: true, forward: true) == .track(-1))
        #expect(decide(dx: -14, back: true, forward: true) == .track(1))
        #expect(decide(dx: 14, back: true, forward: true, scrolls: (true, false)) == .ignore)
        #expect(decide(dx: 14, back: true, forward: true, scrolls: (false, true)) == .track(-1))
        #expect(decide(dx: -14, back: true, forward: true, scrolls: (false, true)) == .ignore)
        #expect(decide(dx: -14, back: true, forward: true, scrolls: (true, false)) == .track(1))
    }

    @Test func swipeLeavesPagesThatPanThemselves() {
        // Canva, Figma, Google Maps: the page cancelled the gesture's sideways scrolls, so it has the gesture, even
        // before the fingers have gone far.
        #expect(decide(dx: 4, page: .took) == .ignore)
        #expect(decide(dx: 40, page: .took) == .ignore)
        #expect(decide(dx: -40, forward: true, page: .took) == .ignore)
    }

    @Test func swipeWaitsBrieflyForThePagesAnswer() {
        // Not heard from the page yet: a moment's wait, with the page still getting the gesture, then on without it.
        #expect(decide(dx: 14, page: .unknown, waited: 0.01) == .undecided)
        #expect(decide(dx: 14, page: .unknown, waited: SwipeDecision.answerWait) == .track(-1))
        // An answer that it left them ends the wait at once.
        #expect(decide(dx: 14, page: .left, waited: 0.001) == .track(-1))
        // Nothing to wait for when the swipe couldn't go anyway.
        #expect(decide(dx: -14, page: .unknown, waited: 0.001) == .ignore)
    }

    @Test func swipeOverAFrameWaitsForTheFramesAnswer() {
        // Excel's sheet is in a frame the page around it can't see into: the frame's answer decides, and a busy
        // web app gets a little longer to give it than a plain page.
        #expect(decide(dx: 14, page: .unknown, waited: SwipeDecision.answerWait, overFrame: true) == .undecided)
        #expect(decide(dx: 14, page: .unknown, waited: SwipeDecision.frameWait, overFrame: true) == .track(-1))
        // The frame kept it (its sheet scrolls there, or it asked for no overscroll), or left it.
        #expect(decide(dx: 14, page: .took, waited: 0.001, overFrame: true) == .ignore)
        #expect(decide(dx: 14, page: .left, waited: 0.001, overFrame: true) == .track(-1))
        // Not yet known what's under the pointer: the longer wait too.
        #expect(decide(dx: 14, scrolls: nil, page: .unknown, waited: SwipeDecision.answerWait) == .undecided)
        #expect(decide(dx: 14, scrolls: nil, page: .left, waited: 0.001) == .track(-1))
    }

    @Test func swipeArrowLeansInWhileThePageAnswers() {
        func lean(dx: CGFloat, dy: CGFloat = 0, scrolls: (left: Bool, right: Bool)? = (false, false), page: SwipeDecision.Page = .unknown,
                  waited: TimeInterval = 0.01, overFrame: Bool = false, leans: Bool = true) -> SwipeDecision {
            SwipeDecision.decide(dx: dx, dy: dy, canGoBack: true, canGoForward: true, pageScrolls: scrolls, page: page,
                                 waited: waited, overFrame: overFrame, leans: leans)
        }
        // Nothing sideways under the pointer: the arrow comes with the first sideways steps, the page not yet heard from (#508).
        #expect(lean(dx: 12) == .lean(-1))
        #expect(lean(dx: -12) == .lean(1))
        // The page's answer, or the end of the wait, makes it the swipe's.
        #expect(lean(dx: 12, page: .left) == .track(-1))
        #expect(lean(dx: 12, waited: SwipeDecision.answerWait) == .track(-1))
        // A carousel or wide table with room that way keeps it, and one that cancelled the scrolls takes it back.
        #expect(lean(dx: 12, scrolls: (true, false)) == .ignore)
        #expect(lean(dx: 12, page: .took) == .ignore)
        // Up and down the page never shows it.
        #expect(lean(dx: 2, dy: 14) == .ignore)
        #expect(lean(dx: 12, dy: 11) == .ignore)
        #expect(lean(dx: 4) == .undecided)
        // Over a frame, not yet probed, or on a page that cancelled sideways scrolls before: it waits as before.
        #expect(lean(dx: 12, overFrame: true) == .undecided)
        #expect(lean(dx: 12, scrolls: nil) == .undecided)
        #expect(lean(dx: 12, leans: false) == .undecided)
    }

    /// The commit distance is the short one it was; the page moves with the fingers point for point up to it, then
    /// holds back, so a short swipe reads as complete and the page never has to cross the window first.
    @Test func theCommitDistanceIsUnchangedAndThePageHoldsBackPastIt() {
        #expect(SwipeDecision.distance(forWidth: 300) == 120)
        #expect(SwipeDecision.distance(forWidth: 800) == 180)
        #expect(SwipeDecision.distance(forWidth: 1600) == 180)
        #expect(SwipeDecision.touchDistance(forWidth: 1200) == 100)
        #expect(SwipeDecision.commits(progress: 0.3, speed: 500) && !SwipeDecision.commits(progress: 0.3, speed: 300))
        for pulled: CGFloat in [0, 4, 60, 180] { #expect(SwipeSlide.travel(pulled: pulled, distance: 180) == pulled) }
        let past = SwipeSlide.travel(pulled: 300, distance: 180)
        #expect(past > 180 && past < 180 + 180 * SwipeSlide.resistance)
        #expect(SwipeSlide.travel(pulled: 2000, distance: 180) <= 180 * (1 + SwipeSlide.resistance))
        #expect(SwipeSlide.travelRate(pulled: 100, distance: 180) == 1)
        #expect(SwipeSlide.travelRate(pulled: 300, distance: 180) < 0.5)
        #expect(SwipeSlide.travel(pulled: -5, distance: 180) == 0)
    }

    /// A page's picture is as sharp as the screen, its longest side capped, and shrinking it gives that size.
    @Test func picturesAreAsSharpAsTheScreenWithinTheirSize() throws {
        #expect(SwipeSnapshots.pixelSize(points: CGSize(width: 1000, height: 700), scale: 2) == (2000, 1400))
        #expect(SwipeSnapshots.pixelSize(points: CGSize(width: 1000, height: 700), scale: 1) == (1000, 700))
        let wide = SwipeSnapshots.pixelSize(points: CGSize(width: 2400, height: 1200), scale: 2)
        #expect(wide.width == SwipeSnapshots.longestSide && wide.height == SwipeSnapshots.longestSide / 2)
        let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        let image = try #require(context.makeImage())
        let small = try #require(SwipeSnapshots.downscale(image, to: (200, 150)))
        #expect(small.width == 200 && small.height == 150)
        #expect(SwipeSnapshots.downscale(image, to: (400, 300)) === image)
    }

    /// tabs.md: a tab keeps pictures of its last six pages, a large display's included, while other tabs take theirs,
    /// all under the one budget; the pages one swipe away are kept drawn, ready for a swipe's first frame.
    @MainActor @Test func aTabKeepsItsSixPicturesWhileOthersTakeTheirs() async throws {
        let server = try LocalPageServer { _, path in .html("<title>\(path)</title><p>\(path)") }
        let base = try await server.start()
        defer { server.stop() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        let a = try await history(6, from: base, in: window), b = try await history(6, from: base, in: window)
        let mine = SwipeSnapshots(), theirs = SwipeSnapshots()
        let size = SwipeSnapshots.pixelSize(points: CGSize(width: 2400, height: 1350), scale: 2)
        let items = a.backForwardList.backList + [a.backForwardList.currentItem].compactMap { $0 }
        #expect(items.count == 6)
        mine.nearby = { [items[4], items[5]] }
        for (i, item) in items.enumerated() { mine.keep(try screenful(size, seed: i), for: item) }
        for (i, item) in (b.backForwardList.backList + [b.backForwardList.currentItem].compactMap { $0 }).enumerated() {
            theirs.keep(try screenful(size, seed: 10 + i), for: item)
        }
        #expect(mine.entries[ObjectIdentifier(items[4])]?.image != nil && mine.entries[ObjectIdentifier(items[5])]?.image != nil,
                "the pages one swipe away are drawn")
        #expect(mine.entries[ObjectIdentifier(items[0])]?.image == nil, "the rest are kept compressed")
        let kept = items.filter { mine.entry(for: $0)?.image != nil }.count
        #expect(kept == 6, "\(kept) of the tab's six pages keep their pictures")
        #expect(SwipeSnapshots.totalBytes <= SwipeSnapshots.budget, "\(SwipeSnapshots.totalBytes >> 20) MB")
        _ = (a, b, window)
    }

    /// tabs.md: memory short, or Zigzag in the background a while: pages out of sight keep only their compressed
    /// pictures; the page in sight keeps the ones a swipe needs drawn.
    @MainActor @Test func memoryShortLeavesPagesOutOfSightTheirCompressedPictures() async throws {
        let server = try LocalPageServer { _, path in .html("<title>\(path)</title><p>\(path)") }
        let base = try await server.start()
        defer { server.stop() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        let a = try await history(3, from: base, in: window), b = try await history(3, from: base, in: window)
        let shown = SwipeSnapshots(), hidden = SwipeSnapshots()
        hidden.isShown = { false }
        let size = SwipeSnapshots.pixelSize(points: CGSize(width: 400, height: 300), scale: 2)
        for (store, page) in [(shown, a), (hidden, b)] {
            let items = page.backForwardList.backList + [page.backForwardList.currentItem].compactMap { $0 }
            store.nearby = { items }
            for (i, item) in items.enumerated() { store.keep(try screenful(size, seed: i), for: item) }
        }
        #expect(hidden.entries.values.allSatisfy { $0.image != nil })
        SwipeSnapshots.trimMemory()
        #expect(hidden.entries.count == 3 && hidden.entries.values.allSatisfy { $0.image == nil && $0.packed != nil })
        #expect(shown.entries.count == 3 && shown.entries.values.allSatisfy { $0.image != nil })
        _ = (a, b, window)
    }

    /// tabs.md: tab pictures kept in memory past each tab's own stay within a budget of bytes, the latest kept; memory
    /// short lets them go, and each is read back from disk.
    @MainActor @Test func tabPicturesInMemoryStayWithinTheirBudget() throws {
        let side = 2048
        let picture = try screenful((side, side), seed: 1)
        let ids = (0..<(SnapshotStore.memoryBudget / (side * side * 4) + 4)).map { _ in UUID() }
        defer {
            ids.forEach(SnapshotStore.remove)
            SnapshotStore.finishWriting()
        }
        for id in ids { SnapshotStore.save(NSImage(cgImage: picture, size: NSSize(width: side / 2, height: side / 2)), for: id) }
        SnapshotStore.finishWriting()
        #expect(SnapshotStore.debugMemoryBytes <= SnapshotStore.memoryBudget, "\(SnapshotStore.debugMemoryBytes >> 20) MB")
        #expect(SnapshotStore.debugMemoryCount < ids.count)
        let latest = try #require(ids.last)
        let before = DiskWatch.count
        #expect(SnapshotStore.load(latest) != nil)
        #expect(DiskWatch.count == before, "the latest is still in memory")
        SnapshotStore.trimMemory()
        #expect(SnapshotStore.debugMemoryCount == 0)
        #expect(SnapshotStore.load(latest) != nil, "read back from disk")
        #expect(DiskWatch.count > before)
    }

    /// tabs.md: tabs' drawn pictures stay within a budget of bytes, the tabs pictured last kept; past it the oldest out
    /// of sight are packed, never one in sight.
    @Test func tabsPicturedLastKeepTheirPictureDrawnWithinTheBudget() {
        let bytes = [10, 10, 10, 10, 10]
        let canPack: (Int) -> Bool = { $0 != 1 && $0 != 4 }
        #expect(TabPictures.toPack(bytes, budget: 30, canPack: canPack) == [0, 2])
        #expect(TabPictures.toPack(bytes, budget: 50, canPack: canPack).isEmpty)
        #expect(TabPictures.toPack(bytes, budget: 0, canPack: canPack) == [0, 2, 3])
    }

    @Test func picturePackingOnlyChecksWindowsWhileOverBudget() {
        var checked: [Int] = []
        let bytes = [0, 20, 15, 30]
        let canPack: (Int) -> Bool = { i in
            checked.append(i)
            return i != 1
        }
        #expect(TabPictures.toPack(bytes, budget: 65, canPack: canPack).isEmpty)
        #expect(checked.isEmpty)
        #expect(TabPictures.toPack(bytes, budget: 50, canPack: canPack) == [2])
        #expect(checked == [1, 2])
    }

    /// A tab's picture packed: kept compressed at its size, no longer drawn, its blankness known; drawn again when asked.
    @MainActor @Test func aPackedPictureIsCompressedAndDrawnAgainWhenAsked() async throws {
        let tab = Tab(url: nil, spaceID: UUID())
        let picture = NSImage(cgImage: try screenful((640, 400), seed: 3), size: NSSize(width: 320, height: 200))
        tab.debugTakePicture(picture)
        #expect(tab.drawnPictureBytes >= 640 * 400 * 4)
        tab.packPicture()
        for _ in 0..<150 where tab.drawnPictureBytes > 0 { try await Task.sleep(for: .milliseconds(20)) }
        let packed = try #require(tab.snapshot)
        #expect(tab.drawnPictureBytes == 0 && tab.readySnapshot == nil && packed !== picture)
        #expect(packed.size == NSSize(width: 320, height: 200))
        #expect(TabThumbnailView.knownBlank(packed) == false)
        tab.prepareReadySnapshot()
        for _ in 0..<150 where tab.readySnapshot == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.readySnapshot?.width == 640)
        tab.packPicture()
        #expect(tab.readySnapshot == nil && tab.snapshot === packed, "the compressed one kept, not made again")
    }

    /// Packed after the tab overview showed it, a picture keeps the card's copy it had: none is drawn again for it.
    @MainActor @Test func aPackedPictureKeepsItsCardsCopy() async throws {
        let tab = Tab(url: nil, spaceID: UUID())
        let picture = NSImage(cgImage: try screenful((1200, 800), seed: 5), size: NSSize(width: 600, height: 400))
        tab.debugTakePicture(picture)
        await withCheckedContinuation { done in ReadyPictures.prepare([picture], for: .card, in: nil) { done.resume() } }
        let copy = try #require(ReadyPictures.copy(of: picture, for: .card))
        tab.packPicture()
        for _ in 0..<150 where tab.drawnPictureBytes > 0 { try await Task.sleep(for: .milliseconds(20)) }
        let packed = try #require(tab.snapshot)
        #expect(packed !== picture && ReadyPictures.copy(of: packed, for: .card) === copy)
        // Let go when memory was short, it isn't made again by packing.
        let next = NSImage(cgImage: try screenful((1200, 800), seed: 6), size: NSSize(width: 600, height: 400))
        ReadyPictures.forget(packed)
        tab.debugTakePicture(next)
        tab.packPicture()
        for _ in 0..<150 where tab.drawnPictureBytes > 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tab.snapshot !== next)
        #expect(tab.snapshot.map { !ReadyPictures.isReady($0, for: .card) } == true)
    }

    /// Each space's chosen tab and the pages beside it keep their pictures drawn for a swipe; other tabs don't.
    @MainActor @Test func eachSpacesChosenTabKeepsItsPictureDrawn() {
        let a = UUID(), b = UUID()
        let manager = TabManager(spaceID: a)
        defer { manager.invalidate() }
        let url = URL(string: "http://127.0.0.1:9/")!
        let (a1, a2) = (Tab(url: url, spaceID: a), Tab(url: url, spaceID: a))
        let (b1, b2, b3) = (Tab(url: url, spaceID: b), Tab(url: url, spaceID: b), Tab(url: url, spaceID: b))
        manager.adopt([a1, a2], in: a)
        manager.adopt([b1, b2, b3], in: b)
        manager.select(b1)
        manager.select(a1)
        #expect(manager.keepsPictureDrawn(a1) && manager.keepsPictureDrawn(b1))
        #expect(!manager.keepsPictureDrawn(a2) && !manager.keepsPictureDrawn(b2) && !manager.keepsPictureDrawn(b3))
        manager.makeSplit(b1, with: b2)
        #expect(manager.keepsPictureDrawn(b2) && !manager.keepsPictureDrawn(b3))
    }

    /// The page that opened the tab in sight keeps its picture drawn, for a swipe back to it.
    @MainActor @Test func theOpenerOfTheTabInSightKeepsItsPictureDrawn() {
        let space = UUID()
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let url = URL(string: "http://127.0.0.1:9/")!
        let (opener, opened, other) = (Tab(url: url, spaceID: space), Tab(url: url, spaceID: space), Tab(url: url, spaceID: space))
        manager.adopt([opener, opened, other], in: space)
        opened.opener = opener
        manager.select(opened)
        #expect(manager.keepsPictureDrawn(opener) && !manager.keepsPictureDrawn(other))
        manager.select(other)
        #expect(!manager.keepsPictureDrawn(opener))
    }

    /// A tab's picture used again while it's being packed stays drawn.
    @MainActor @Test func aPictureUsedWhileItsPackedStaysDrawn() async throws {
        let tab = Tab(url: nil, spaceID: UUID())
        let picture = NSImage(cgImage: try screenful((640, 400), seed: 4), size: NSSize(width: 320, height: 200))
        tab.debugTakePicture(picture)
        let ready = try #require(tab.readySnapshot)
        tab.packPicture()
        tab.prepareReadySnapshot()
        try await Task.sleep(for: .milliseconds(600))
        #expect(tab.snapshot === picture && tab.readySnapshot === ready)
    }

    /// A web view in `window` that has been to `pages` pages of its own.
    @MainActor private func history(_ pages: Int, from base: URL, in window: NSWindow) async throws -> WKWebView {
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        window.contentView?.addSubview(page)
        let run = UUID().uuidString
        for i in 0..<pages {
            let url = base.appendingPathComponent("\(run)/\(i)")
            page.load(URLRequest(url: url))
            for _ in 0..<250 where page.isLoading || page.url != url { try await Task.sleep(for: .milliseconds(20)) }
        }
        return page
    }

    /// A page-like picture `size` pixels: a light ground with lines of dark marks, as text is.
    private func screenful(_ size: (width: Int, height: Int), seed: Int) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.setFillColor(CGColor(red: 0.98, green: 0.97, blue: 0.95, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.15, alpha: 1))
        var x = 120, y = 80, n = seed
        while y < size.height - 80 {
            n = (n &* 1103515245 &+ 12345) & 0x7fffffff
            let word = 20 + n % 90
            context.fill(CGRect(x: x, y: y, width: word, height: 22))
            x += word + 14
            if x > size.width - 240 { x = 120; y += 44 }
        }
        return try #require(context.makeImage())
    }

    /// Letting go snaps: a quick critically damped spring that starts at the fingers' speed, capped where it would
    /// overshoot, and settles within a third of a second.
    @Test func theSnapIsQuickAndStartsAtTheFingersSpeed() {
        #expect(SwipeSlide.snap <= 0.2)
        let spring = SwipeSlide.spring("transform", from: 0, to: 1, velocity: 0)
        #expect(spring.damping >= 2 * sqrt(spring.stiffness * spring.mass) - 0.001)
        #expect(spring.settlingDuration < 0.34)
        // 1240 points a second with 620 to go: two distances a second.
        #expect(abs(SwipeSlide.velocity(speed: 1240, from: 180, to: 800) - 2) < 0.001)
        // Going the other way as it springs back, and never past what would overshoot.
        #expect(SwipeSlide.velocity(speed: 300, from: 150, to: 0) < 0)
        let natural = sqrt(spring.stiffness / spring.mass)
        #expect(SwipeSlide.velocity(speed: 1_000_000, from: 180, to: 800) == natural)
        #expect(SwipeSlide.velocity(speed: 500, from: 0, to: 0) == 0)
    }

    /// Milliseconds from a gesture's first scroll to its arrow showing: `step` points toward back every 8 ms, the probe
    /// answering after `probe` ms and the page after `answer` ms, as SwipeNavigator decides each step.
    private func arrowAfter(step: CGFloat, probe: Double, answer: Double, leans: Bool) -> Double? {
        var dx: CGFloat = 0
        for index in 1...40 {
            let ms = Double(index) * 8
            dx += step
            let decision = SwipeDecision.decide(dx: dx, dy: 0, canGoBack: true, canGoForward: false,
                                                pageScrolls: ms >= probe ? (false, false) : nil, page: ms >= answer ? .left : .unknown,
                                                waited: ms / 1000, leans: leans)
            if case .track = decision { return ms }
            if case .lean = decision { return ms }
        }
        return nil
    }

    @Test func swipeArrowDoesntWaitOnABusyPage() {
        // A page that answers in a frame: the arrow comes with the step that crosses 10 points either way.
        #expect(arrowAfter(step: 3, probe: 4, answer: 12, leans: true) == 32)
        #expect(arrowAfter(step: 3, probe: 4, answer: 12, leans: false) == 32)
        // A busy page slow to answer the scroll: before, the arrow waited out the 50 ms; now it comes at 10 points (#508).
        #expect(arrowAfter(step: 3, probe: 4, answer: 90, leans: false) == 56)
        #expect(arrowAfter(step: 3, probe: 4, answer: 90, leans: true) == 32)
        // The probe asked at touch-down is back before the scroll begins; one not back within a frame doesn't hold
        // the arrow back either, unless the page has cancelled sideways scrolls before.
        #expect(arrowAfter(step: 3, probe: 200, answer: 200, leans: true) == 32)
        #expect(arrowAfter(step: 3, probe: 200, answer: 200, leans: false) == 120)
    }

    @Test func aTouchDownsProbeIsForTheGestureAtItsSpot() {
        // Two-finger scrolls leave the pointer where it is: the answer from the touch-down holds for that gesture.
        #expect(SwipeNavigator.sameSpot(NSPoint(x: 100, y: 200), NSPoint(x: 101, y: 200)))
        #expect(!SwipeNavigator.sameSpot(NSPoint(x: 100, y: 200), NSPoint(x: 140, y: 200)))
    }

    /// A two-finger scroll at `phase` (1 began, 2 changed, 4 ended), `dx` and `dy` points.
    private func scroll(phase: Int64, dx: Int32 = 0, dy: Int32 = 0) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        return try #require(NSEvent(cgEvent: cg))
    }

    @MainActor @Test func aSwipesPageListensOnlyUntilItsGestureIsDecided() throws {
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled, SwipeNavigator.isOn else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        let page = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView?.addSubview(page)
        let swipe = page.swipeNavigator
        // Up and down: the page never listens.
        _ = swipe.handle(try scroll(phase: 1, dy: -6))
        #expect(!swipe.pageListens)
        _ = swipe.handle(try scroll(phase: 2, dy: -12))
        #expect(!swipe.pageListens)
        _ = swipe.handle(try scroll(phase: 4))
        // Sideways, it listens; with nowhere to go it's decided as a scroll, and it stops.
        _ = swipe.handle(try scroll(phase: 1, dx: 6))
        #expect(swipe.pageListens)
        _ = swipe.handle(try scroll(phase: 2, dx: 12))
        #expect(!swipe.pageListens)
        // Let go before deciding.
        _ = swipe.handle(try scroll(phase: 1, dx: 2))
        #expect(swipe.pageListens)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(!swipe.pageListens)
    }

    @MainActor @Test func theSwipeScriptListensOnlyWhenAsked() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(SwipeAnswers.script)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = webView
        webView.loadHTMLString("<iframe srcdoc='<p>frame</p>'></iframe>", baseURL: URL(string: "https://example.com"))
        for _ in 0..<100 where webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        func run(_ js: String) async throws -> Bool? {
            try await webView.callAsyncJavaScript("return \(js)", arguments: [:], in: nil, contentWorld: .defaultClient) as? Bool
        }
        let listen = "window.\(SwipeAnswers.listen)"
        // The page itself: not until Zigzag asks, and no longer once told to stop.
        #expect(try await run("\(listen)()") == false)
        #expect(try await run("\(listen)(true)") == true)
        #expect(try await run("\(listen)(false)") == false)
        // A frame, which Zigzag can't ask: while the pointer is in it.
        let frame = "document.querySelector('iframe').contentWindow"
        #expect(try await run("\(frame).\(SwipeAnswers.listen)()") == true)
        let left = "(\(frame).document.dispatchEvent(new MouseEvent('mouseout', { bubbles: true, relatedTarget: null })), \(frame).\(SwipeAnswers.listen)())"
        #expect(try await run(left) == false)
        let back = "(\(frame).document.body.dispatchEvent(new MouseEvent('mouseover', { bubbles: true })), \(frame).\(SwipeAnswers.listen)())"
        #expect(try await run(back) == true)
    }

    @Test func swipeAnswersBelongToTheirGesture() {
        let began = 1_000_000.0
        // The first answer decides; one about the last gesture's momentum, answered late, doesn't count.
        #expect(SwipeDecision.page(.unknown, answered: true, at: began - 30, began: began) == .unknown)
        #expect(SwipeDecision.page(.unknown, answered: false, at: began + 8, began: began) == .left)
        #expect(SwipeDecision.page(.unknown, answered: true, at: began + 8, began: began) == .took)
        // Kept once, kept for the rest: a sheet that had room when the gesture started stays the page's after the
        // gesture scrolls it to its edge.
        #expect(SwipeDecision.page(.took, answered: false, at: began + 200, began: began) == .took)
        // Left at first, kept later (a page that cancels the scrolls after a few, or answers late while the arrow
        // shows): the page has it, and the arrow goes.
        #expect(SwipeDecision.page(.left, answered: true, at: began + 60, began: began) == .took)
    }

    /// Runs the swipe script's own decision in JavaScriptCore over made-up elements: `chain` from the one under the
    /// pointer outward, each a JavaScript object literal with its style.
    private func keeps(_ chain: [String], root: String = "null", ends: String = "[]", view: String = "null",
                       deltaX: Double, prevented: Bool = false) throws -> Bool {
        let context = try #require(JSContext())
        let result = context.evaluateScript("""
        const chain = [\(chain.joined(separator: ", "))];
        chain.forEach((el, i) => { el.parentElement = chain[i + 1] || null; });
        const style = (el) => Object.assign({ overflowX: 'visible', overflowY: 'visible', overscrollBehaviorX: 'auto', direction: 'ltr' }, el.style);
        const room = (\(SwipeAnswers.sideways))(chain[0], style, \(root), \(ends), \(view));
        (\(SwipeAnswers.keeps))(room, \(deltaX), \(prevented))
        """)
        #expect(context.exception == nil)
        return try #require(result?.toBool() as Bool?)
    }

    private func grid(scrollLeft: Double, overscroll: String = "auto") -> String {
        "{ scrollWidth: 3000, clientWidth: 800, scrollHeight: 600, clientHeight: 600, scrollLeft: \(scrollLeft), style: { overflowX: 'auto', overscrollBehaviorX: '\(overscroll)' } }"
    }
    private let cell = "{ scrollWidth: 80, clientWidth: 80, style: {} }"

    @Test func swipeScriptKeepsWhatScrollsThatWay() throws {
        // Fingers to the right (back) move the content toward its left edge: the page's deltaX is negative, and the
        // sheet needs room on its left.
        #expect(try keeps([cell, grid(scrollLeft: 300)], deltaX: -12))
        #expect(try !keeps([cell, grid(scrollLeft: 0)], deltaX: -12))
        // At its left edge it still scrolls right, the other way.
        #expect(try keeps([cell, grid(scrollLeft: 0)], deltaX: 12))
        #expect(try !keeps([cell, grid(scrollLeft: 2200)], deltaX: 12))
        // Right to left, the start is at the right: scrollLeft runs from 0 down to minus the overflow.
        let rtl = "{ scrollWidth: 3000, clientWidth: 800, scrollLeft: 0, style: { overflowX: 'auto', direction: 'rtl' } }"
        #expect(try keeps([cell, rtl], deltaX: -12))
        #expect(try !keeps([cell, rtl], deltaX: 12))
        // A page a little too wide by accident has no room ahead; scrolled along, it has room behind (#377).
        #expect(try !keeps([cell], root: "{ scrollWidth: 1040, clientWidth: 1000, scrollLeft: 0, style: {} }", deltaX: 12))
        #expect(try !keeps([cell], root: "{ scrollWidth: 1040, clientWidth: 1000, scrollLeft: 0, style: {} }", deltaX: -12))
        #expect(try keeps([cell], root: "{ scrollWidth: 1040, clientWidth: 1000, scrollLeft: 20, style: {} }", deltaX: -12))
        #expect(try keeps([cell], root: "{ scrollWidth: 3000, clientWidth: 1000, scrollLeft: 20, style: {} }", deltaX: -12))
        // Nothing scrolls: a plain page leaves it to the swipe.
        #expect(try !keeps([cell, "{ scrollWidth: 1000, clientWidth: 1000, style: {} }"], deltaX: -12))
    }

    @Test func swipeScriptKeepsWhatAskedForNoOverscroll() throws {
        // A sheet at its edge that asked to keep its overscroll (Excel): no going back past it, either way.
        #expect(try keeps([cell, grid(scrollLeft: 0, overscroll: "none")], deltaX: -12))
        #expect(try keeps([cell, grid(scrollLeft: 0, overscroll: "contain")], deltaX: -12))
        // Only something that scrolls passes its overscroll on: the setting on a box that doesn't is nothing.
        #expect(try !keeps([cell, "{ scrollWidth: 800, clientWidth: 800, style: { overflowX: 'auto', overscrollBehaviorX: 'none' } }"], deltaX: -12))
        // The page's root or body asking for it turns off going back and forward there.
        #expect(try keeps([cell], ends: "[{ style: { overscrollBehaviorX: 'none' } }, null]", deltaX: -12))
        #expect(try keeps([cell], ends: "[{ style: {} }, { style: { overscrollBehaviorX: 'contain' } }]", deltaX: 12))
        #expect(try !keeps([cell], ends: "[{ style: {} }, { style: {} }]", deltaX: -12))
        // A page that cancels the scrolls itself (Canva) keeps them, whatever scrolls.
        #expect(try keeps([cell], deltaX: -12, prevented: true))
    }

    @Test func swipeScriptKeepsWhatPansWhenPinchedIn() throws {
        // Pinched in to twice the size, the visible half pans across a page no wider than the window (#377).
        let root = "{ scrollWidth: 832, clientWidth: 832, scrollLeft: 0, style: {} }"
        let panned = "{ scale: 2, pageLeft: 200, width: 416 }"
        #expect(try keeps([cell], root: root, view: panned, deltaX: -12))
        #expect(try keeps([cell], root: root, view: panned, deltaX: 12))
        // At its left edge it goes back; at its right edge it goes forward.
        #expect(try !keeps([cell], root: root, view: "{ scale: 2, pageLeft: 0, width: 416 }", deltaX: -12))
        #expect(try !keeps([cell], root: root, view: "{ scale: 2, pageLeft: 416, width: 416 }", deltaX: 12))
        // Not pinched in: the page's own width decides.
        #expect(try !keeps([cell], root: root, view: "{ scale: 1, pageLeft: 0, width: 832 }", deltaX: 12))
    }

    @Test func swipeScriptLeavesAPageAFewPixelsOffAlone() throws {
        // Nudged a pixel or two by a diagonal scroll: back still goes back.
        let nudged = "{ scrollWidth: 1040, clientWidth: 1000, scrollLeft: 3, style: {} }"
        #expect(try !keeps([cell], root: nudged, deltaX: -12))
        // Right to left, at its start on the right, 10 pixels too wide: back goes back, forward too.
        let rtl = "{ scrollWidth: 1010, clientWidth: 1000, scrollLeft: 0, style: { direction: 'rtl' } }"
        #expect(try !keeps([cell], root: rtl, deltaX: -12))
        #expect(try !keeps([cell], root: rtl, deltaX: 12))
        // Scrolled along to its left end, it has room behind it, on the right.
        let rtlAlong = "{ scrollWidth: 1040, clientWidth: 1000, scrollLeft: -40, style: { direction: 'rtl' } }"
        #expect(try keeps([cell], root: rtlAlong, deltaX: 12))
        #expect(try !keeps([cell], root: rtlAlong, deltaX: -12))
        // A really wide one keeps the way it can scroll, either way scrollLeft counts.
        let wide = "{ scrollWidth: 3000, clientWidth: 1000, scrollLeft: 0, style: { direction: 'rtl' } }"
        #expect(try keeps([cell], root: wide, deltaX: -12))
        #expect(try !keeps([cell], root: wide, deltaX: 12))
        let legacy = "{ scrollWidth: 3000, clientWidth: 1000, scrollLeft: 2000, style: { direction: 'rtl' } }"
        #expect(try keeps([cell], root: legacy, deltaX: -12))
        #expect(try !keeps([cell], root: legacy, deltaX: 12))
        // An element right to left, at its start, a few pixels too wide.
        let box = "{ scrollWidth: 810, clientWidth: 800, scrollLeft: 0, style: { overflowX: 'auto', direction: 'rtl' } }"
        #expect(try !keeps([cell, box], deltaX: -12))
    }

    @Test func swipeScriptSkipsAPageThatHidesItsSidewaysScroll() throws {
        // overflow-x: hidden on the root or the body: the page can't be scrolled sideways, so back goes back.
        let along = "{ scrollWidth: 1400, clientWidth: 1000, scrollLeft: 200, style: {} }"
        #expect(try !keeps([cell], root: along, ends: "[{ style: { overflowX: 'hidden' } }, { style: {} }]", deltaX: -12))
        #expect(try !keeps([cell], root: along, ends: "[{ style: {} }, { style: { overflowX: 'hidden' } }]", deltaX: -12))
        #expect(try !keeps([cell], root: along, ends: "[{ style: { overflowX: 'clip' } }, { style: {} }]", deltaX: 12))
        // The body's own overflow doesn't count once the root scrolls itself.
        #expect(try keeps([cell], root: along, ends: "[{ style: { overflowX: 'auto' } }, { style: { overflowX: 'hidden' } }]", deltaX: -12))
        // Pinched in, the visible part still pans.
        let view = "{ scale: 2, pageLeft: 200, width: 500 }"
        #expect(try keeps([cell], root: along, ends: "[{ style: { overflowX: 'hidden' } }, { style: {} }]", view: view, deltaX: -12))
    }

    @Test func aFlickIsMeasuredUpToTheRelease() {
        // 20 points every 8 ms toward back: 2500 points a second.
        let samples: [(time: TimeInterval, dx: CGFloat)] = (0..<8).map { (time: 1 + Double($0) * 0.008, dx: CGFloat($0) * 20) }
        let last = samples[7].time
        #expect(abs(SwipeDecision.speed(samples, at: last, direction: -1) - 2500) < 1)
        #expect(SwipeDecision.speed(samples, at: last, direction: 1) < 0)
        // Fingers that stopped before letting go aren't flicking.
        #expect(SwipeDecision.speed(samples, at: last + SwipeDecision.flickWindow * 2, direction: -1) == 0)
        #expect(SwipeDecision.speed([], at: last, direction: -1) == 0)
    }

    @Test func swipeNeedsAThirdOfThePage() {
        // A third of a narrow page, at most 180 points however wide the window (#377).
        #expect(SwipeDecision.distance(forWidth: 450) == 150)
        #expect(SwipeDecision.distance(forWidth: 900) == 180)
        #expect(SwipeDecision.distance(forWidth: 300) == 120)
        #expect(SwipeDecision.distance(forWidth: 2000) == 180)
        // All the way, or a flick that got started.
        #expect(SwipeDecision.commits(progress: 1, speed: 0))
        #expect(SwipeDecision.commits(progress: 0.5, speed: 1000))
        // Short, slow, or pulled back before letting go: no.
        #expect(!SwipeDecision.commits(progress: 0.2, speed: 2000))
        #expect(!SwipeDecision.commits(progress: 0.9, speed: 0))
        #expect(!SwipeDecision.commits(progress: 0.6, speed: -800))
    }

    /// Taps a swipe would give over these steps of progress, and whether letting go at the end navigates at `speed`.
    private func arm(_ steps: [CGFloat], speed: CGFloat = 0) -> (taps: Int, goes: Bool) {
        var arming = SwipeArming()
        let taps = steps.filter { arming.step(progress: $0) }.count
        return (taps, arming.release(progress: steps.last ?? 0, speed: speed))
    }

    @Test func aFlickHoveringAtTheCutoffTapsOnce() {
        // Speed going either side of 450 points a second, a little further each step: armed once, and it stays.
        var arming = SwipeArming(), taps = 0
        for (index, speed) in [440, 460, 440, 460, 445, 455, 440].enumerated() {
            let progress = 0.35 + CGFloat(index) * 0.02
            if arming.step(progress: progress, speed: CGFloat(speed), going: true) { taps += 1 }
            if index > 0 { #expect(arming.armed) }
        }
        #expect(taps == 1)
        // Let go still going: it goes. Stopped first: it springs back, as in Safari.
        var going = arming, stopped = arming
        let goes = going.release(progress: 0.47, speed: 440), backs = !stopped.release(progress: 0.47, speed: 0)
        #expect(goes)
        #expect(backs)
    }

    @Test func aFlickDisarmsOnlyPastTheMarginBack() {
        var arming = SwipeArming()
        let armed = arming.step(progress: 0.5, speed: 900, going: true)
        #expect(armed)
        // Back a little, still moving quickly: still armed.
        let near = arming.step(progress: 0.4, speed: 400, going: false)
        #expect(!near && arming.armed)
        // Past the margin from the furthest: empty, no tap, and letting go doesn't go.
        let past = arming.step(progress: 0.34, speed: 400, going: false)
        #expect(!past && !arming.armed)
        let goes = arming.release(progress: 0.34, speed: 0)
        #expect(!goes)
    }

    @Test func swipeTapsOnceAsItArms() {
        // Slow, hovering right at the distance: one tap (#377).
        #expect(arm([0.9, 1.01, 0.98, 1.02, 0.96, 1.0]) == (1, true))
        // Fast past the distance.
        #expect(arm([0.2, 0.45, 0.8, 1.2]) == (1, true))
        // Pulled well back, it disarms, and crossing again is a second tap.
        #expect(arm([1.05, 0.7, 1.05]) == (2, true))
        #expect(arm([1.05, 0.7]) == (1, false))
        // Short of the distance and stopped: no tap, and letting go doesn't navigate.
        #expect(arm([0.2, 0.5, 0.8]) == (0, false))
        // A flick still moving as the fingers lift goes, short of the distance.
        #expect(arm([0.2, 0.5], speed: 900) == (0, true))
        #expect(!arm([0.2, 0.5], speed: -900).goes)
    }

    /// What the arrow shows (ring, filled) after each scroll of `deltas`, one every 8 ms toward back, then at each of
    /// `rest` later moments with no new events, the taps, and whether letting go at the end navigates, as SwipeNavigator
    /// does: each scroll's speed can arm it as a flick, and while a flick has it filled, it looks again as time passes.
    private func replay(_ deltas: [CGFloat], rest: [TimeInterval], distance: CGFloat = 200)
        -> (shown: [(ring: CGFloat, filled: Bool)], taps: Int, goes: Bool) {
        var arming = SwipeArming(), dx: CGFloat = 0, now: TimeInterval = 1, taps = 0
        var shown: [(ring: CGFloat, filled: Bool)] = []
        var samples: [(time: TimeInterval, dx: CGFloat)] = []
        for delta in deltas {
            now += 0.008
            dx += delta
            samples.append((now, dx))
            let speed = SwipeDecision.speed(samples, at: now, direction: -1)
            if arming.step(progress: dx / distance, speed: speed, going: SwipeDecision.going(samples, direction: -1)) { taps += 1 }
            shown.append((min(dx / distance, 1), arming.armed))
        }
        let last = now
        for wait in rest {
            now = last + wait
            if arming.step(progress: dx / distance, speed: SwipeDecision.speed(samples, at: now, direction: -1), going: false) { taps += 1 }
            shown.append((min(dx / distance, 1), arming.armed))
        }
        let goes = arming.release(progress: dx / distance, speed: SwipeDecision.speed(samples, at: now, direction: -1))
        return (shown, taps, goes)
    }

    @Test func aFlickFillsOnlyWhileTheFingersKeepGoing() {
        // The tester's swipe: fast to about halfway, a zero-delta scroll or two, then the fingers rest (#377).
        let fast = replay(Array(repeating: 12, count: 9) + [0, 0], rest: [0.05, 0.1, 0.5, 1.5])
        // The flick filled it, with one tap, and a zero-delta scroll mid-flick doesn't empty it.
        #expect(fast.shown[8].filled && fast.shown[10].filled)
        #expect(fast.taps == 1)
        // Resting short of the distance empties it, with no tap, and letting go springs back, as in Safari.
        #expect(fast.shown.suffix(2).allSatisfy { !$0.filled && $0.ring == fast.shown[8].ring })
        #expect(!fast.goes)
        // Slow to halfway: never filled, and letting go doesn't navigate.
        let slow = replay(Array(repeating: 2, count: 50), rest: [0.5])
        #expect(slow.shown.allSatisfy { !$0.filled })
        #expect(slow.taps == 0 && !slow.goes)
        // Past the distance, then resting: the full ring and fill stay, and letting go goes.
        let far = replay(Array(repeating: 25, count: 9) + [0], rest: [0.05, 0.1, 1.5])
        #expect(far.shown.dropFirst(8).allSatisfy { $0.ring == 1 && $0.filled })
        #expect(far.goes)
        // Only moving back takes them away.
        let back = replay(Array(repeating: 25, count: 9) + [-40, -40, -40], rest: [0.2])
        #expect(back.shown.last.map { !$0.filled && $0.ring < 1 } == true)
        #expect(back.taps == 1)
        #expect(!back.goes)
        // A flick let go while still moving goes, though it never reached the distance.
        #expect(replay(Array(repeating: 12, count: 9), rest: []).goes)
        // An ordinary swipe to about a third, a pause, then letting go: back home.
        let paused = replay(Array(repeating: 7, count: 10), rest: [0.3])
        #expect(paused.shown[9].filled && !(paused.shown.last?.filled ?? true))
        #expect(!paused.goes)
    }

    @Test func swipeScriptLooksPastShadowRoots() throws {
        // A sheet inside a web component: the cell's parent chain goes through the shadow root to its host.
        let context = try #require(JSContext())
        let result = context.evaluateScript("""
        const host = { scrollWidth: 3000, clientWidth: 800, scrollLeft: 300, style: { overflowX: 'auto' }, parentElement: null };
        const cell = { scrollWidth: 80, clientWidth: 80, style: {}, parentElement: null, parentNode: { host } };
        const style = (el) => Object.assign({ overflowX: 'visible', overflowY: 'visible', overscrollBehaviorX: 'auto' }, el.style);
        (\(SwipeAnswers.sideways))(cell, style, null, []).left
        """)
        #expect(context.exception == nil)
        #expect(result?.toBool() == true)
    }

    // MARK: Swiping between spaces

    @Test func swipeFollowsTheFingersAndComesBack() {
        // One to one toward a neighbor, so a small move and back leaves the list where it was.
        #expect(SpaceSwipe.offset(forTravel: 12, width: 300, hasLeft: true, hasRight: true) == 12)
        #expect(SpaceSwipe.offset(forTravel: -40, width: 300, hasLeft: true, hasRight: true) == -40)
        #expect(SpaceSwipe.landing(offset: 12, velocity: 0, width: 300) == 0)
        // Never more than a full width.
        #expect(SpaceSwipe.offset(forTravel: 900, width: 300, hasLeft: true, hasRight: true) == 300)
    }

    @Test func swipeTapsOnceAtTheLandingPoint() {
        func taps(_ offsets: [CGFloat], hasLeft: Bool = true, hasRight: Bool = true) -> Int {
            var crossing = SpaceSwipe.Crossing()
            return offsets.filter { crossing.update(offset: $0, width: 300, hasLeft: hasLeft, hasRight: hasRight) }.count
        }
        // Past the landing point (105 of 300) taps once, however far on.
        #expect(taps([20, 60, 100, 110, 200, 300]) == 1)
        // Jitter right at it doesn't tap again.
        #expect(taps([100, 106, 104, 107, 103, 106, 95, 108]) == 1)
        // Clearly back under it taps once more, and crossing again taps again.
        #expect(taps([60, 110, 80, 40]) == 2)
        #expect(taps([110, 80, 110]) == 3)
        // The other way too.
        #expect(taps([-50, -120, -60]) == 2)
        // At the first or last space nothing can switch: no tap.
        #expect(taps([60, 140, 150, 60], hasLeft: false) == 0)
        #expect(taps([-60, -140, -150, -60], hasRight: false) == 0)
        // Picked up already past it, as a swipe still landing is: no tap until it comes back under.
        var crossing = SpaceSwipe.Crossing()
        crossing.reset(offset: 200, width: 300, hasLeft: true, hasRight: true)
        #expect(crossing.side == -1)
        let stillPast = crossing.update(offset: 180, width: 300, hasLeft: true, hasRight: true)
        let backUnder = crossing.update(offset: 50, width: 300, hasLeft: true, hasRight: true)
        #expect(!stillPast)
        #expect(backUnder)
    }

    @Test func swipeLandsPastAThirdOrOnAFlick() {
        // Moving right brings in the space on the left.
        #expect(SpaceSwipe.landing(offset: 106, velocity: 0, width: 300) == -1)
        #expect(SpaceSwipe.landing(offset: -106, velocity: 0, width: 300) == 1)
        #expect(SpaceSwipe.landing(offset: 104, velocity: 0, width: 300) == 0)
        // A short flick that way lands; flicking back home doesn't, however far it went.
        #expect(SpaceSwipe.landing(offset: -30, velocity: -900, width: 300) == 1)
        #expect(SpaceSwipe.landing(offset: 200, velocity: -900, width: 300) == 0)
        // A flick that picks up a swipe still landing counts by its own way, wherever the list was (#650).
        #expect(SpaceSwipe.landing(offset: -76, velocity: 1700, width: 300, moved: 90) == -1)
        #expect(SpaceSwipe.landing(offset: 80, velocity: -1700, width: 300, moved: -90) == 1)
    }

    @Test func swipeHoldsBackAtTheEnds() {
        // No space on the left: the list gives less and less, and never past half the width.
        let small = SpaceSwipe.offset(forTravel: 30, width: 300, hasLeft: false, hasRight: true)
        let far = SpaceSwipe.offset(forTravel: 3000, width: 300, hasLeft: false, hasRight: true)
        #expect(small > 0 && small < 30)
        #expect(far > small && far < 150)
        #expect(SpaceSwipe.offset(forTravel: -30, width: 300, hasLeft: true, hasRight: false) == -small)
        // Picking a held-back list up again puts it where it was.
        let travel = SpaceSwipe.travel(toOffset: small, width: 300, hasLeft: false, hasRight: true)
        #expect(abs(travel - 30) < 0.001)
    }

    @Test func swipeSpeedComesFromTheLastMoment() {
        let samples: [(time: TimeInterval, dx: CGFloat)] = [(0, 50), (0.95, 0), (0.96, 10), (0.97, 10), (0.98, 10)]
        #expect(abs(SpaceSwipe.velocity(samples, at: 0.98) - 1000) < 0.001)
        // Fingers that stopped before letting go aren't moving.
        #expect(SpaceSwipe.velocity(samples, at: 2) == 0)
    }

    @Test func errorPagesSayItPlainly() throws {
        let url = try #require(URL(string: "https://example.com:25/"))
        let errors = [NSError(domain: "WebKitErrorDomain", code: 103, userInfo: [NSLocalizedDescriptionKey: "Not allowed to use restricted network port"]),
                      NSError(domain: NSURLErrorDomain, code: NSURLErrorDNSLookupFailed),
                      NSError(domain: NSURLErrorDomain, code: -99999, userInfo: [NSLocalizedDescriptionKey: "raw system text"])]
        for error in errors {
            let (title, message) = ErrorPage.describe(error, url: url)
            #expect(!title.isEmpty)
            #expect(message.hasSuffix("."))
            #expect(message != error.localizedDescription)
        }
        // A lookup failure names both likely causes.
        let dns = ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost), url: url).1
        #expect(dns.contains("internet") && dns.contains("typo"))
    }

    @Test func clearingTheLastHourKeepsOlderPDFPlaces() {
        let now = Date()
        let all: [String: Any] = [
            "old.pdf": [3, now.addingTimeInterval(-7200).timeIntervalSince1970],
            "new.pdf": [5, now.addingTimeInterval(-60).timeIntervalSince1970],
            "untimed.pdf": [7],
        ]
        let kept = PDFViewerView.places(all, readBefore: now.addingTimeInterval(-3600))
        #expect(Set(kept.keys) == ["old.pdf", "untimed.pdf"])
    }

    @Test func certificateProceedNeedsTheNonceAndTheWarnedHost() throws {
        let page = try #require(URL(string: "https://router.local:8443/admin?tab=1"))
        let link = try #require(CertificateExceptions.proceedLink(for: page, nonce: "abc"))
        #expect(link.scheme == CertificateExceptions.scheme)
        // The warning's own link goes back to the page it was for, nonce stripped.
        #expect(CertificateExceptions.destination(of: link, warnedHost: "router.local", nonce: "abc") == page)
        // A made-up link: no nonce, the wrong one, or a host the tab never warned about.
        let bare = try #require(URL(string: "zigzag-proceed://router.local:8443/admin"))
        #expect(CertificateExceptions.destination(of: bare, warnedHost: "router.local", nonce: "abc") == nil)
        #expect(CertificateExceptions.destination(of: link, warnedHost: "router.local", nonce: "xyz") == nil)
        #expect(CertificateExceptions.destination(of: link, warnedHost: "bank.com", nonce: "abc") == nil)
        #expect(CertificateExceptions.destination(of: link, warnedHost: nil, nonce: "abc") == nil)
        let plain = try #require(URL(string: "https://router.local/"))
        let plainLink = try #require(CertificateExceptions.proceedLink(for: plain, nonce: "abc"))
        #expect(CertificateExceptions.destination(of: plainLink, warnedHost: "router.local", nonce: "abc") == plain)
    }

    @Test func buttonNamesLeaveOutTheirShortcut() {
        #expect(IconButton.withoutShortcut("Back (⌘[)") == "Back")
        #expect(IconButton.withoutShortcut("Hide Sidebar (⌥⌘S)") == "Hide Sidebar")
        #expect(IconButton.withoutShortcut("Downloads") == "Downloads")
    }

    @Test func onlyFrontPagesReplaceASitesIcon() throws {
        let artifact = try #require(URL(string: "https://claude.ai/artifact/4TsSgQ42Jkne"))
        // An artifact wears its own icon; once Claude has one, the artifact's never replaces it.
        #expect(!FaviconStore.speaksForSite(artifact, hasIcon: true))
        // With no icon yet, any page's is better than a globe.
        #expect(FaviconStore.speaksForSite(artifact, hasIcon: false))
        // The front page (where claude.ai lands) and the bare host do replace it.
        #expect(FaviconStore.speaksForSite(try #require(URL(string: "https://claude.ai/new")), hasIcon: true))
        #expect(FaviconStore.speaksForSite(try #require(URL(string: "https://github.com")), hasIcon: true))
    }

    @Test func suggestionsStayOnTheMacWhenOff() throws {
        // On: a search is sent to the engine for suggestions.
        #expect(SuggestionFetcher.url(for: "shanghai metro", engine: .google, isOn: true) != nil)
        // Off: nothing is sent, for any engine.
        for engine in SearchEngine.allCases {
            #expect(SuggestionFetcher.url(for: "shanghai metro", engine: engine, isOn: false) == nil)
        }
        // Addresses and single letters never were.
        #expect(SuggestionFetcher.url(for: "github.com", engine: .google, isOn: true) == nil)
        #expect(SuggestionFetcher.url(for: "s", engine: .google, isOn: true) == nil)
    }

    @Test func linkStatusShowsTheWholeAddress() throws {
        let link = try #require(URL(string: "https://www.iana.org/domains/reserved/rfc6761?x=1"))
        #expect(LinkStatusController.describe(link) == "iana.org/domains/reserved/rfc6761?x=1")
        #expect(LinkStatusController.describe(try #require(URL(string: "https://example.com/")))  == "example.com")
        #expect(LinkStatusController.describe(try #require(URL(string: "mailto:a@example.com"))) == "Email a@example.com")
    }

    /// The pill follows the pointer: it shows a link only while the pointer is on one, and a press, a move off the
    /// link, or a scroll clears it (#449).
    @Test func theHoverScriptOnlyShowsALinkUnderThePointer() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var posted = [];
        var listeners = {};
        function listen(name, fn) { listeners[name] = fn; }
        var window = {
          webkit: { messageHandlers: { zigzagHover: { postMessage: function (m) { posted.push(m); } } } },
          addEventListener: listen
        };
        var document = { addEventListener: listen };
        var link = { href: 'https://example.com/a', getAttribute: function () { return null; }, textContent: 'A', closest: function () { return this; } };
        var plain = { closest: function () { return null; } };
        """)
        context.evaluateScript(PageScripts.linkHover)
        #expect(context.exception == nil)
        let result = context.evaluateScript("""
        listeners['mouseover']({ target: link });
        var shows = posted.length === 1 && posted[0].url === 'https://example.com/a';
        listeners['mousedown']({});
        var press = posted[posted.length - 1] === '';
        listeners['mouseover']({ target: link });
        listeners['mousemove']({ target: plain });
        var move = posted[posted.length - 1] === '';
        listeners['mouseover']({ target: link });
        listeners['mouseout']({ relatedTarget: plain });
        var out = posted[posted.length - 1] === '';
        listeners['mouseover']({ target: link });
        listeners['scroll']({});
        var scrolled = posted[posted.length - 1] === '';
        shows && press && move && out && scrolled;
        """)
        #expect(result?.toBool() == true)
    }

    @Test func aCutOffSecureConnectionIsNotCalledAnImpostor() throws {
        let url = try #require(URL(string: "https://example.com/"))
        let cutOff = ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorSecureConnectionFailed), url: url)
        #expect(!cutOff.0.contains("private"))
        let forged = ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), url: url)
        #expect(forged.0 == "This connection isn’t private")
    }

    @Test func theEmojiFieldTakesEmojiOfEveryKind() {
        for emoji in ["😀", "❤️", "☀️", "✈️", "✌️", "1️⃣", "👍🏽", "🇯🇵"] {
            #expect(IconGrid.lastEmoji(in: emoji) == emoji)
        }
        // The last one typed.
        #expect(IconGrid.lastEmoji(in: "😀a🚀b") == "🚀")
        // A plain digit, "#" or "*" counts as emoji in Unicode, but isn't one to look at.
        for text in ["abc", "1", "#", "*", "©", ""] {
            #expect(IconGrid.lastEmoji(in: text) == nil)
        }
    }

    @Test func anImportSaysWhichPasswordsItKept() {
        var summary = ImportCoordinator.Summary(source: "Passwords.csv")
        summary.passwords = 2
        summary.keptPasswords = 3
        #expect(summary.sentence == "Imported 2 passwords from Passwords.csv. Kept 3 passwords already in Zigzag instead of the imported ones.")
        summary.passwords = 0
        summary.keptPasswords = 1
        #expect(summary.sentence == "Nothing new to bring over from Passwords.csv. Kept 1 password already in Zigzag instead of the imported one.")
    }
}

/// The backup made when a new version first runs, and the restore that puts one back: in a folder of their
/// own, never the real profile.
struct UpdateBackupTests {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    @Test func backsUpOnceWhenTheBuildChanges() throws {
        let root = try makeRoot()
        let suite = "zigzag-backup-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: root); defaults.removeScratchSuite(suite) }
        // A first run, with no profile yet: nothing to back up, only the build noted.
        UpdateBackup.backUpIfUpdated(build: "18", version: "0.4.0", defaults: defaults, root: root)
        #expect(UpdateBackup.all(in: root).isEmpty)
        try "spaces".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        // The same build again: still nothing.
        UpdateBackup.backUpIfUpdated(build: "18", version: "0.4.0", defaults: defaults, root: root)
        #expect(UpdateBackup.all(in: root).isEmpty)
        // A new build: one backup, named for the version it came from.
        UpdateBackup.backUpIfUpdated(build: "19", version: "0.5.0", defaults: defaults, root: root)
        let backups = UpdateBackup.updates(in: root)
        #expect(backups.count == 1)
        #expect(backups.first?.lastPathComponent.hasSuffix("Z 0.4.0") == true)
        #expect(backups.first.flatMap { read($0.appendingPathComponent("Library.json")) } == "spaces")
        UpdateBackup.backUpIfUpdated(build: "19", version: "0.5.0", defaults: defaults, root: root)
        #expect(UpdateBackup.all(in: root).count == 1)
    }

    /// An empty data folder makes no backup, even after another build ran, so General never offers an empty restore.
    @Test func freshDataIsNeverOfferedAsABackup() throws {
        let root = try makeRoot()
        let suite = "zigzag-backup-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: root); defaults.removeScratchSuite(suite) }
        defaults.set("104", forKey: "LastRunBuild")
        defaults.set("0.9.1", forKey: "LastRunVersion")
        UpdateBackup.backUpIfUpdated(build: "105", version: "0.9.1", defaults: defaults, root: root)
        #expect(UpdateBackup.all(in: root).isEmpty)
        #expect(defaults.string(forKey: "LastRunBuild") == "105")
        // Nor empty backups from earlier versions.
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("2026-11-15T02-00-00Z 0.9.1"), withIntermediateDirectories: true)
        #expect(UpdateBackup.restorable(in: root) == nil)
        let real = folder.appendingPathComponent("2026-11-14T02-00-00Z 0.9.0")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try "spaces".write(to: real.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        #expect(UpdateBackup.restorable(in: root)?.lastPathComponent == real.lastPathComponent)
    }

    @Test func namesSortByTimeAcrossTheOldAndNewStamps() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        let names = ["2026-10-01T10-00-00 0.3.0", "2026-10-03T08-00-00Z 0.5.0 before restore", "2026-10-02T09-00-00Z 0.4.0"]
        for name in names { try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true) }
        #expect(UpdateBackup.all(in: root).map(\.lastPathComponent) == [names[1], names[2], names[0]])
        // A restore puts back an update's backup, never the one made just before a restore.
        #expect(UpdateBackup.updates(in: root).map(\.lastPathComponent) == [names[2], names[0]])
        #expect(UpdateBackup.date(of: names[2]) == ISO8601DateFormatter().date(from: "2026-10-02T09:00:00Z"))
        #expect(UpdateBackup.date(of: "not a backup") == nil)
    }

    /// A backup from before there were profiles has no Profiles.json: putting it back leaves the one there is, so
    /// spaces stay on their profiles.
    /// The restore marker names a backup folder; paths escaping Backups are ignored.
    @Test func restoreRefusesAPathOutOfTheBackups() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try "now".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        let elsewhere = root.appendingPathComponent("Elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try "planted".write(to: elsewhere.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "../Elsewhere".write(to: folder.appendingPathComponent("Restore"), atomically: true, encoding: .utf8)

        UpdateBackup.restoreIfAsked(root: root)

        #expect(read(root.appendingPathComponent("Library.json")) == "now")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Restore").path))
        #expect(UpdateBackup.isBackupName("2026-10-02T09-00-00Z 0.4.0"))
        for name in ["", ".", "..", "../Elsewhere", "2026-10-02T09-00-00Z 0.4.0/../../x", "/tmp/x", ".hidden"] {
            #expect(!UpdateBackup.isBackupName(name))
        }
    }

    @Test func restoreLeavesProfilesWhenTheBackupHasNone() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try "now".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try "profiles now".write(to: root.appendingPathComponent("Profiles.json"), atomically: true, encoding: .utf8)
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        let old = "2026-10-02T09-00-00Z 0.4.0"
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(old), withIntermediateDirectories: true)
        try "then".write(to: folder.appendingPathComponent(old).appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try old.write(to: folder.appendingPathComponent("Restore"), atomically: true, encoding: .utf8)

        UpdateBackup.restoreIfAsked(root: root)

        #expect(read(root.appendingPathComponent("Library.json")) == "then")
        #expect(read(root.appendingPathComponent("Profiles.json")) == "profiles now")
    }

    @Test func restorePutsBackTheProfilesABackupHas() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try "now".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try "profiles now".write(to: root.appendingPathComponent("Profiles.json"), atomically: true, encoding: .utf8)
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        let newer = "2026-11-02T09-00-00Z 0.8.0"
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(newer), withIntermediateDirectories: true)
        try "later".write(to: folder.appendingPathComponent(newer).appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try "profiles then".write(to: folder.appendingPathComponent(newer).appendingPathComponent("Profiles.json"), atomically: true, encoding: .utf8)
        try newer.write(to: folder.appendingPathComponent("Restore"), atomically: true, encoding: .utf8)

        UpdateBackup.restoreIfAsked(root: root)

        #expect(read(root.appendingPathComponent("Profiles.json")) == "profiles then")
    }

    /// Each profile's history is backed up in its own folder, put back with the rest, and goes from the backups
    /// when its profile is removed.
    @Test func otherProfilesHistoriesAreBackedUpRestoredAndForgotten() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        let kept = UUID(), made = UUID()
        func history(_ id: UUID, in base: URL) -> URL { base.appendingPathComponent("Profiles/\(id.uuidString)/History.sqlite") }
        try "library".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try "profiles".write(to: root.appendingPathComponent("Profiles.json"), atomically: true, encoding: .utf8)
        try manager.createDirectory(at: history(kept, in: root).deletingLastPathComponent(), withIntermediateDirectories: true)
        try "then".write(to: history(kept, in: root), atomically: true, encoding: .utf8)

        let backup = try #require(UpdateBackup.make(from: "0.9.0", in: root))
        #expect(read(history(kept, in: backup)) == "then")

        // Since the backup: more history in that profile, and a profile the backup has never heard of.
        try "now".write(to: history(kept, in: root), atomically: true, encoding: .utf8)
        try manager.createDirectory(at: history(made, in: root).deletingLastPathComponent(), withIntermediateDirectories: true)
        try "new".write(to: history(made, in: root), atomically: true, encoding: .utf8)
        try backup.lastPathComponent.write(to: root.appendingPathComponent("Backups/Restore"), atomically: true, encoding: .utf8)
        UpdateBackup.restoreIfAsked(root: root)

        #expect(read(history(kept, in: root)) == "then")
        #expect(!manager.fileExists(atPath: history(made, in: root).path))
        let before = try #require(UpdateBackup.all(in: root).first { $0.lastPathComponent.hasSuffix("before restore") })
        #expect(read(history(kept, in: before)) == "now")
        #expect(read(history(made, in: before)) == "new")
        let leftovers = try manager.contentsOfDirectory(atPath: history(kept, in: root).deletingLastPathComponent().path).filter { $0.hasSuffix(".restoring") }
        #expect(leftovers.isEmpty)

        UpdateBackup.forget(profile: kept, in: root)
        #expect(!manager.fileExists(atPath: history(kept, in: backup).path))
        #expect(!manager.fileExists(atPath: history(kept, in: before).path))
        #expect(read(history(made, in: before)) == "new")
    }

    /// A removed profile is taken out of each backup's own lists too, with its favorites: a restore can't bring
    /// back what the removal said was gone.
    @Test func aRemovedProfileGoesFromABackupsLists() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        var directory = ProfileDirectory()
        let gone = directory.add(name: "Gone"), kept = directory.add(name: "Kept")
        let space = UUID(), keptSpace = UUID(), favorite = UUID(), keptFavorite = UUID(), firstFavorite = UUID()
        directory.assign(space: space, to: gone.id)
        directory.assign(space: keptSpace, to: kept.id)
        directory.assign(favorite: favorite, to: gone.id)
        directory.assign(favorite: keptFavorite, to: kept.id)
        try JSONEncoder().encode(directory).write(to: root.appendingPathComponent("Profiles.json"))
        let library: [String: Any] = ["spaces": [], "searchEngine": "google",
                                      "favorites": [favorite, keptFavorite, firstFavorite].map { ["id": $0.uuidString, "url": "https://example.com/", "title": ""] },
                                      "favoriteSplits": [["left": favorite.uuidString, "right": firstFavorite.uuidString]]]
        try JSONSerialization.data(withJSONObject: library).write(to: root.appendingPathComponent("Library.json"))
        let backup = try #require(UpdateBackup.make(from: "0.9.0", in: root))

        UpdateBackup.forget(profile: gone.id, in: root)

        let read = try JSONDecoder().decode(ProfileDirectory.self, from: Data(contentsOf: backup.appendingPathComponent("Profiles.json")))
        #expect(read.all.map(\.id) == [Profile.defaultID, kept.id])
        #expect(read.profileID(ofSpace: space) == Profile.defaultID && read.profileID(ofSpace: keptSpace) == kept.id)
        #expect(read.assignments.favorites == [keptFavorite.uuidString: kept.id])
        let after = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: backup.appendingPathComponent("Library.json"))) as? [String: Any])
        #expect((after["favorites"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == [keptFavorite.uuidString, firstFavorite.uuidString])
        #expect((after["favoriteSplits"] as? [[String: Any]])?.isEmpty == true)
        // What's in use now is untouched.
        let live = try JSONDecoder().decode(ProfileDirectory.self, from: Data(contentsOf: root.appendingPathComponent("Profiles.json")))
        #expect(live == directory)
    }

    /// A data folder with spaces and `profiles`' bookmarks.
    private func makeRoot(bookmarks profiles: [UUID: BookmarkTree]) throws -> URL {
        let root = try makeRoot()
        try "spaces".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        write(profiles, in: root)
        return root
    }

    private func write(_ profiles: [UUID: BookmarkTree], in root: URL) {
        JSONStore.saveVersioned(BookmarkStore.Stored(profiles: profiles.map { BookmarkStore.Stored.Profile(profile: $0.key, tree: $0.value) }),
                                to: root.appendingPathComponent("Bookmarks.json"))
    }

    private func bookmarks(in root: URL) throws -> [UUID: BookmarkTree] {
        let stored = try #require(JSONStore.decode(BookmarkStore.Stored.self, from: Data(contentsOf: root.appendingPathComponent("Bookmarks.json"))))
        return Dictionary(uniqueKeysWithValues: stored.profiles.map { ($0.profile, $0.tree) })
    }

    private func restore(_ backup: URL, in root: URL) -> UpdateBackup.RestoreOutcome {
        UpdateBackup.askToRestore(backup.lastPathComponent, in: root)
        return UpdateBackup.restoreIfAsked(root: root)
    }

    /// Bookmarks lost since the update come back, and the ones made since stay.
    @Test func aRestoreAddsBackMissingBookmarks() throws {
        let work = UUID()
        var then = BookmarkTree(), other = BookmarkTree()
        let docs = BookmarkItem.folder("Docs"), guide = BookmarkStoreTests.page("guide", "Guide")
        then.add(docs, to: then.bar)
        then.add(guide, to: docs.id)
        then.add(BookmarkStoreTests.page("news", "News"), to: then.bar)
        other.add(BookmarkStoreTests.page("work", "Work"), to: other.bar)
        let root = try makeRoot(bookmarks: [Profile.defaultID: then, work: other])
        defer { try? FileManager.default.removeItem(at: root) }
        let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
        #expect(try bookmarks(in: backup) == [Profile.defaultID: then, work: other])

        var now = then
        now.remove([guide.id])
        now.add(BookmarkStoreTests.page("new", "New"), to: now.bar)
        write([Profile.defaultID: now], in: root)
        #expect(restore(backup, in: root) == .restored)

        let after = try bookmarks(in: root), tree = try #require(after[Profile.defaultID])
        #expect(tree.children(of: tree.bar).map(\.title) == ["Docs", "News", "New"])
        #expect(tree.children(of: docs.id).map(\.title) == ["Guide"])
        #expect(after[work] == other)
    }

    @Test func bookmarksThatCantBeReadComeBackFromTheBackup() throws {
        var tree = BookmarkTree()
        tree.add(BookmarkStoreTests.page("news", "News"), to: tree.bar)
        for gone in [false, true] {
            let root = try makeRoot(bookmarks: [Profile.defaultID: tree])
            defer { try? FileManager.default.removeItem(at: root) }
            let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
            let file = root.appendingPathComponent("Bookmarks.json")
            if gone { try FileManager.default.removeItem(at: file) } else { try "cut sh".write(to: file, atomically: true, encoding: .utf8) }
            #expect(restore(backup, in: root) == .restored)
            #expect(try bookmarks(in: root) == [Profile.defaultID: tree])
        }
    }

    /// A backup from before bookmarks were copied says nothing of them.
    @Test func aBackupWithoutBookmarksLeavesTheOnesHere() throws {
        var tree = BookmarkTree()
        tree.add(BookmarkStoreTests.page("news", "News"), to: tree.bar)
        let root = try makeRoot(bookmarks: [Profile.defaultID: tree])
        defer { try? FileManager.default.removeItem(at: root) }
        let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
        try FileManager.default.removeItem(at: backup.appendingPathComponent("Bookmarks.json"))
        #expect(restore(backup, in: root) == .restored)
        #expect(try bookmarks(in: root) == [Profile.defaultID: tree])
    }

    /// Spaces and history are still backed up when the bookmarks can't be copied.
    @Test func bookmarksThatCantBeCopiedDontCostTheBackup() throws {
        let root = try makeRoot(bookmarks: [Profile.defaultID: BookmarkTree()])
        let file = root.appendingPathComponent("Bookmarks.json")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
        #expect(read(backup.appendingPathComponent("Library.json")) == "spaces")
        #expect(!FileManager.default.fileExists(atPath: backup.appendingPathComponent("Bookmarks.json").path))
    }

    /// Bookmarks in the backup that can't be read are said, and today's stay.
    @Test func aBackupsDamagedBookmarksAreSaid() throws {
        var tree = BookmarkTree()
        tree.add(BookmarkStoreTests.page("news", "News"), to: tree.bar)
        let root = try makeRoot(bookmarks: [Profile.defaultID: tree])
        defer { try? FileManager.default.removeItem(at: root) }
        let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
        try "cut sh".write(to: backup.appendingPathComponent("Bookmarks.json"), atomically: true, encoding: .utf8)
        try "now".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        #expect(restore(backup, in: root) == .partlyRestored)
        #expect(read(root.appendingPathComponent("Library.json")) == "spaces")
        #expect(try bookmarks(in: root) == [Profile.defaultID: tree])
    }

    @Test func aRemovedProfilesBookmarksGoFromTheBackups() throws {
        let gone = UUID()
        var tree = BookmarkTree(), other = BookmarkTree()
        tree.add(BookmarkStoreTests.page("news", "News"), to: tree.bar)
        other.add(BookmarkStoreTests.page("gone", "Gone"), to: other.bar)
        let root = try makeRoot(bookmarks: [Profile.defaultID: tree, gone: other])
        defer { try? FileManager.default.removeItem(at: root) }
        let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
        #expect(UpdateBackup.forget(profile: gone, in: root))
        #expect(try bookmarks(in: backup) == [Profile.defaultID: tree])
    }

    /// Bookmarks damaged before the update don't leave a removal waiting at every launch.
    @Test func aDamagedCopyOfTheBookmarksGoesWithTheProfile() throws {
        for damaged in ["cut sh", "[]"] {
            let root = try makeRoot(bookmarks: [:])
            defer { try? FileManager.default.removeItem(at: root) }
            try damaged.write(to: root.appendingPathComponent("Bookmarks.json"), atomically: true, encoding: .utf8)
            let backup = try #require(UpdateBackup.make(from: "1.0.0", in: root))
            #expect(UpdateBackup.forget(profile: UUID(), in: root))
            #expect(!FileManager.default.fileExists(atPath: backup.appendingPathComponent("Bookmarks.json").path))
            #expect(read(backup.appendingPathComponent("Library.json")) == "spaces")
            #expect(read(root.appendingPathComponent("Bookmarks.json")) == damaged)
        }
    }

    /// `forget` reports when a backup can't be changed, so the caller keeps the removal pending instead of
    /// clearing the record while the profile is still in a backup.
    @Test func forgetReportsABackupThatCannotBeChanged() throws {
        let root = try makeRoot()
        let manager = FileManager.default
        defer {
            let backups = (try? manager.contentsOfDirectory(at: root.appendingPathComponent("Backups", isDirectory: true), includingPropertiesForKeys: nil)) ?? []
            for backup in backups {
                try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backup.path)
                try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backup.appendingPathComponent("Profiles").path)
            }
            try? manager.removeItem(at: root)
        }
        var directory = ProfileDirectory()
        let gone = directory.add(name: "Gone"), kept = directory.add(name: "Kept")
        let space = UUID(), favorite = UUID()
        directory.assign(space: space, to: gone.id)
        directory.assign(favorite: favorite, to: gone.id)
        try JSONEncoder().encode(directory).write(to: root.appendingPathComponent("Profiles.json"))
        let library: [String: Any] = ["spaces": [], "searchEngine": "google",
                                      "favorites": [["id": favorite.uuidString, "url": "https://example.com/", "title": ""]]]
        try JSONSerialization.data(withJSONObject: library).write(to: root.appendingPathComponent("Library.json"))
        let backup = try #require(UpdateBackup.make(from: "0.9.0", in: root))
        let goneFolder = backup.appendingPathComponent("Profiles/\(gone.id.uuidString)", isDirectory: true)
        try manager.createDirectory(at: goneFolder, withIntermediateDirectories: true)
        try "secret".write(to: goneFolder.appendingPathComponent("History.sqlite"), atomically: true, encoding: .utf8)
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: backup.appendingPathComponent("Profiles").path)
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: backup.path)

        #expect(!UpdateBackup.forget(profile: gone.id, in: root))
        let profiles = try JSONDecoder().decode(ProfileDirectory.self, from: Data(contentsOf: backup.appendingPathComponent("Profiles.json")))
        #expect(profiles.profileID(ofSpace: space) == gone.id)
        #expect(manager.fileExists(atPath: goneFolder.path))
        #expect(kept.id != gone.id)
    }

    /// A backup from before profiles says nothing of the other profiles' histories: they stay.
    @Test func restoreLeavesOtherProfilesHistoriesWhenTheBackupHasNoProfiles() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let history = root.appendingPathComponent("Profiles/\(id.uuidString)/History.sqlite")
        try FileManager.default.createDirectory(at: history.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "kept".write(to: history, atomically: true, encoding: .utf8)
        try "now".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        let old = "2026-10-02T09-00-00Z 0.4.0"
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(old), withIntermediateDirectories: true)
        try "then".write(to: folder.appendingPathComponent(old).appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try old.write(to: folder.appendingPathComponent("Restore"), atomically: true, encoding: .utf8)

        UpdateBackup.restoreIfAsked(root: root)

        #expect(read(root.appendingPathComponent("Library.json")) == "then")
        #expect(read(history) == "kept")
    }

    @Test func restoreKeepsWhatWasThereAndSwapsWholeFiles() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try "now".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try "journal".write(to: root.appendingPathComponent("History.sqlite-wal"), atomically: true, encoding: .utf8)
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        let name = "2026-10-02T09-00-00Z 0.4.0"
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        try "then".write(to: folder.appendingPathComponent(name).appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try name.write(to: folder.appendingPathComponent("Restore"), atomically: true, encoding: .utf8)

        UpdateBackup.restoreIfAsked(root: root)

        #expect(read(root.appendingPathComponent("Library.json")) == "then")
        // The journal didn't come with the backup, so it no longer belongs.
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("History.sqlite-wal").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Restore").path))
        // What was there is kept, so the restore can be undone.
        let before = try #require(UpdateBackup.all(in: root).first { $0.lastPathComponent.hasSuffix("before restore") })
        #expect(read(before.appendingPathComponent("Library.json")) == "now")
        #expect(read(before.appendingPathComponent("History.sqlite-wal")) == "journal")
        // Nothing staged is left lying around.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".restoring") }
        #expect(leftovers.isEmpty)
    }

    /// release.sh replaces the beta feed only once the stable version has caught up with its betas.
    @Test func versionComparisonIsNumeric() throws {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/version-at-least.sh")
        func atLeast(_ a: String, _ b: String) throws -> Bool {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [script.path, a, b]
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        }
        #expect(try atLeast("0.5.0", "0.5.0"))
        #expect(try atLeast("0.10.0", "0.9.2"))
        #expect(try atLeast("0.5", "0.5.0"))
        #expect(try atLeast("1.0", "0.99.99"))
        #expect(try !atLeast("0.4.9", "0.5.0"))
        #expect(try !atLeast("0.5.0", "0.5.1"))
    }
}

/// The app kept at an update and going back to it (#720): in temporary folders, never Applications.
struct PreviousAppTests {
    private let manager = FileManager.default

    private func makeRoot() throws -> URL {
        let root = manager.temporaryDirectory.appendingPathComponent("zigzag-previous-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// A stand-in app: its versions, an executable, a framework link and an extended attribute.
    @discardableResult
    private func makeApp(at url: URL, version: String, build: String, id: String = "com.example.zigzag") throws -> URL {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try manager.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try manager.createDirectory(at: contents.appendingPathComponent("Frameworks/Kit/Versions/A"), withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version, "CFBundleVersion": build, "CFBundleIdentifier": id], format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try "build \(build)".write(to: contents.appendingPathComponent("MacOS/Zigzag"), atomically: true, encoding: .utf8)
        try manager.createSymbolicLink(atPath: contents.appendingPathComponent("Frameworks/Kit/Versions/Current").path, withDestinationPath: "A")
        let value = Array("signed".utf8)
        #expect(setxattr(contents.appendingPathComponent("MacOS/Zigzag").path, "com.example.test", value, value.count, 0, 0) == 0)
        return url
    }

    private func executable(_ app: URL) -> String? {
        try? String(contentsOf: app.appendingPathComponent("Contents/MacOS/Zigzag"), encoding: .utf8)
    }

    private func makeBackup(_ name: String, in root: URL) throws {
        let backup = root.appendingPathComponent("Backups/\(name)", isDirectory: true)
        try manager.createDirectory(at: backup, withIntermediateDirectories: true)
        try "spaces from \(name)".write(to: backup.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
    }

    @Test func keepsOneCopyPerBuildAndReplacesTheOlderOne() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        let first = try makeApp(at: apps.appendingPathComponent("A.app"), version: "1.0.0-beta.11", build: "190")
        #expect(PreviousApp.keep(first, in: root))
        let kept = try #require(PreviousApp.kept(in: root))
        #expect(kept.version == "1.0.0-beta.11" && kept.build == "190")
        #expect(kept.url.pathExtension.isEmpty)
        #expect(executable(kept.url) == "build 190")
        // The copy is as it was: links stay links, attributes come along.
        #expect((try? manager.destinationOfSymbolicLink(atPath: kept.url.appendingPathComponent("Contents/Frameworks/Kit/Versions/Current").path)) == "A")
        #expect(getxattr(kept.url.appendingPathComponent("Contents/MacOS/Zigzag").path, "com.example.test", nil, 0, 0, 0) == 6)
        #expect((try? PreviousApp.folder(in: root).resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true)

        // The same build again copies nothing.
        try "mark".write(to: kept.url.appendingPathComponent("mark"), atomically: true, encoding: .utf8)
        #expect(PreviousApp.keep(first, in: root))
        #expect(manager.fileExists(atPath: kept.url.appendingPathComponent("mark").path))

        // A newer build replaces it: still one copy, nothing left over.
        let second = try makeApp(at: apps.appendingPathComponent("B.app"), version: "1.0.0-beta.15", build: "195")
        #expect(PreviousApp.keep(second, in: root))
        #expect(PreviousApp.kept(in: root)?.build == "195")
        #expect(!manager.fileExists(atPath: kept.url.appendingPathComponent("mark").path))
        #expect(try manager.contentsOfDirectory(atPath: PreviousApp.folder(in: root).path) == ["Zigzag"])
    }

    @Test func anAppThatCantBeReadLeavesTheKeptOne() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        try makeApp(at: apps.appendingPathComponent("A.app"), version: "1.0.0", build: "190")
        #expect(PreviousApp.keep(apps.appendingPathComponent("A.app"), in: root))
        let broken = apps.appendingPathComponent("Broken.app", isDirectory: true)
        try manager.createDirectory(at: broken, withIntermediateDirectories: true)
        #expect(!PreviousApp.keep(broken, in: root))
        #expect(PreviousApp.kept(in: root)?.build == "190")
    }

    /// Offered only for an older app, with the backup made as it was updated from.
    @Test func goingBackNeedsAnOlderAppAndItsBackup() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root) == nil)
        try makeApp(at: apps.appendingPathComponent("A.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(apps.appendingPathComponent("A.app"), in: root)
        // No backup of its data yet.
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root) == nil)
        try makeBackup("2026-12-07T10-00-00Z 1.0.0-beta.9", in: root)
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root) == nil)
        try makeBackup("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root)
        try makeBackup("2026-12-08T09-00-00Z 1.0.0-beta.15 before restore", in: root)
        let offer = try #require(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root))
        #expect(offer.app.build == "190")
        #expect(offer.backup.lastPathComponent == "2026-12-07T18-52-00Z 1.0.0-beta.11")
        // The kept app is this one, or newer: nothing to go back to.
        #expect(PreviousApp.offer(runningBuild: "190", updatedFrom: "190", in: root) == nil)
        #expect(PreviousApp.offer(runningBuild: "185", updatedFrom: "190", in: root) == nil)
    }

    /// The backup going back asks for is the one put back, even with a newer one beside it.
    @Test func goingBackPutsBackTheDataFromBeforeTheUpdate() throws {
        let root = try makeRoot()
        defer { try? manager.removeItem(at: root) }
        try "beta 15's spaces".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try makeBackup("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root)
        try makeBackup("2026-12-09T09-00-00Z 1.0.0-beta.14", in: root)
        let backup = try #require(UpdateBackup.restorable(from: "1.0.0-beta.11", in: root))
        #expect(UpdateBackup.askToRestore(backup.lastPathComponent, in: root))
        UpdateBackup.restoreIfAsked(root: root)
        #expect((try? String(contentsOf: root.appendingPathComponent("Library.json"), encoding: .utf8)) == "spaces from 2026-12-07T18-52-00Z 1.0.0-beta.11")
        // What the newer version had is kept.
        let before = try #require(UpdateBackup.all(in: root).first { $0.lastPathComponent.hasSuffix("before restore") })
        #expect((try? String(contentsOf: before.appendingPathComponent("Library.json"), encoding: .utf8)) == "beta 15's spaces")
    }

    @Test func swapPutsTheKeptAppInPlaceInOneStep() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        let app = try makeApp(at: apps.appendingPathComponent("Zigzag.app"), version: "1.0.0-beta.15", build: "195")
        try makeApp(at: apps.appendingPathComponent("Old.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(apps.appendingPathComponent("Old.app"), in: root)
        try manager.removeItem(at: apps.appendingPathComponent("Old.app"))
        let kept = try #require(PreviousApp.kept(in: root))

        var checked: URL?
        let outgoing = try PreviousApp.swap(into: app, from: kept.url) { checked = $0; return true }.outgoing
        #expect(checked?.deletingLastPathComponent().standardizedFileURL == apps.standardizedFileURL)
        #expect(executable(app) == "build 190")
        #expect((try? manager.destinationOfSymbolicLink(atPath: app.appendingPathComponent("Contents/Frameworks/Kit/Versions/Current").path)) == "A")
        #expect(executable(outgoing) == "build 195")
        // The kept copy is still whole until the one it replaced takes its place.
        #expect(executable(kept.url) == "build 190")
        PreviousApp.setAside(outgoing, in: root)
        #expect(PreviousApp.kept(in: root)?.build == "195")
        #expect(try manager.contentsOfDirectory(atPath: apps.path) == ["Zigzag.app"])
    }

    @Test func aCopyThatFailsTheCheckLeavesTheAppAsItWas() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        let app = try makeApp(at: apps.appendingPathComponent("Zigzag.app"), version: "1.0.0-beta.15", build: "195")
        try makeApp(at: apps.appendingPathComponent("Old.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(apps.appendingPathComponent("Old.app"), in: root)
        try manager.removeItem(at: apps.appendingPathComponent("Old.app"))
        let kept = try #require(PreviousApp.kept(in: root))
        #expect(throws: PreviousApp.Failure.notSigned) { try PreviousApp.swap(into: app, from: kept.url) { _ in false } }
        #expect(executable(app) == "build 195")
        #expect(try manager.contentsOfDirectory(atPath: apps.path) == ["Zigzag.app"])
    }

    @Test func aFolderThatCantBeWrittenLeavesTheAppAsItWas() throws {
        let root = try makeRoot(), apps = try makeRoot()
        let app = try makeApp(at: apps.appendingPathComponent("Zigzag.app"), version: "1.0.0-beta.15", build: "195")
        let old = try makeRoot()
        try makeApp(at: old.appendingPathComponent("Old.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(old.appendingPathComponent("Old.app"), in: root)
        let kept = try #require(PreviousApp.kept(in: root))
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: apps.path)
        defer {
            try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: apps.path)
            for folder in [root, apps, old] { try? manager.removeItem(at: folder) }
        }
        #expect(throws: PreviousApp.Failure.self) { try PreviousApp.swap(into: app, from: kept.url) { _ in true } }
        #expect(executable(app) == "build 195")
        #expect(try manager.contentsOfDirectory(atPath: apps.path) == ["Zigzag.app"])
    }

    /// Only the app this version was updated from, and only with the newest backup: never one from further back.
    @Test func goingBackIsOnlyToTheVersionJustLeft() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        try makeApp(at: apps.appendingPathComponent("A.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(apps.appendingPathComponent("A.app"), in: root)
        try makeBackup("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root)
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root) != nil)
        // Updated by hand since, from another build: the kept app is older than what this one replaced.
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: "193", in: root) == nil)
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: nil, in: root) == nil)
        // A newer backup from another version: the kept app's data is no longer the latest.
        try makeBackup("2026-12-09T09-00-00Z 1.0.0-beta.13", in: root)
        #expect(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root) == nil)
    }

    /// The first run of a new build notes the build it came after; the same build again changes nothing.
    @Test func aNewBuildNotesTheBuildItReplaced() throws {
        let root = try makeRoot()
        let suite = "zigzag-previous-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { try? manager.removeItem(at: root); defaults.removeScratchSuite(suite) }
        UpdateBackup.backUpIfUpdated(build: "190", version: "1.0.0-beta.11", defaults: defaults, root: root)
        #expect(UpdateBackup.updatedFromBuild(defaults: defaults) == nil)
        UpdateBackup.backUpIfUpdated(build: "195", version: "1.0.0-beta.15", defaults: defaults, root: root)
        #expect(UpdateBackup.updatedFromBuild(defaults: defaults) == "190")
        UpdateBackup.backUpIfUpdated(build: "195", version: "1.0.0-beta.15", defaults: defaults, root: root)
        #expect(UpdateBackup.updatedFromBuild(defaults: defaults) == "190")
    }

    /// The old app's first launch backs up first: the backup waiting to be put back is never the one pruned.
    @Test func theBackupAskedForIsNeverPruned() throws {
        let root = try makeRoot()
        defer { try? manager.removeItem(at: root) }
        try "beta 15's spaces".write(to: root.appendingPathComponent("Library.json"), atomically: true, encoding: .utf8)
        try makeBackup("2026-12-01T09-00-00Z 1.0.0-beta.11", in: root)
        try makeBackup("2026-12-02T09-00-00Z 1.0.0-beta.12", in: root)
        try makeBackup("2026-12-03T09-00-00Z 1.0.0-beta.13", in: root)
        #expect(UpdateBackup.askToRestore("2026-12-01T09-00-00Z 1.0.0-beta.11", in: root))
        #expect(UpdateBackup.make(from: "1.0.0-beta.15", in: root) != nil)
        #expect(UpdateBackup.restoreIfAsked(root: root) == .restored)
        #expect((try? String(contentsOf: root.appendingPathComponent("Library.json"), encoding: .utf8)) == "spaces from 2026-12-01T09-00-00Z 1.0.0-beta.11")
    }

    /// With no room for the backup before restoring, the one made this launch stands in; with neither, nothing is
    /// put back and the data stays as it was.
    @Test func aRestoreWithoutABackupOfNowLeavesTheData() throws {
        let root = try makeRoot()
        let backups = root.appendingPathComponent("Backups", isDirectory: true)
        defer { try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups.path); try? manager.removeItem(at: root) }
        let library = root.appendingPathComponent("Library.json")
        try "beta 15's spaces".write(to: library, atomically: true, encoding: .utf8)
        try makeBackup("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root)
        #expect(UpdateBackup.askToRestore("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root))
        // Backups can't be added to, so the backup before restoring can't be made.
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: backups.path)
        #expect(UpdateBackup.restoreIfAsked(root: root) == .notRestored)
        #expect((try? String(contentsOf: library, encoding: .utf8)) == "beta 15's spaces")

        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups.path)
        let current = try #require(UpdateBackup.make(from: "1.0.0-beta.15", in: root))
        #expect(UpdateBackup.askToRestore("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root))
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: backups.path)
        #expect(UpdateBackup.restoreIfAsked(root: root, current: current) == .restored)
        #expect((try? String(contentsOf: library, encoding: .utf8)) == "spaces from 2026-12-07T18-52-00Z 1.0.0-beta.11")
    }

    /// A file that can't be swapped in leaves a restore partly done: said as such, never as put back, and the
    /// backup of the data from before it stays (#837).
    @Test func aRestoreThatSwapsOnlySomeFilesSaysSo() throws {
        let root = try makeRoot()
        let session = root.appendingPathComponent("Session.json")
        defer {
            // A copy of the locked file may be locked too.
            for case let file as URL in manager.enumerator(at: root, includingPropertiesForKeys: nil) ?? FileManager.DirectoryEnumerator() {
                try? manager.setAttributes([.immutable: false], ofItemAtPath: file.path)
            }
            try? manager.removeItem(at: root)
        }
        let library = root.appendingPathComponent("Library.json")
        try "beta 15's spaces".write(to: library, atomically: true, encoding: .utf8)
        try "beta 15's tabs".write(to: session, atomically: true, encoding: .utf8)
        let name = "2026-12-07T18-52-00Z 1.0.0-beta.11"
        try makeBackup(name, in: root)
        try "tabs from beta 11".write(to: root.appendingPathComponent("Backups/\(name)/Session.json"), atomically: true, encoding: .utf8)
        #expect(UpdateBackup.askToRestore(name, in: root))
        try manager.setAttributes([.immutable: true], ofItemAtPath: session.path)
        #expect(UpdateBackup.restoreIfAsked(root: root) == .partlyRestored)
        #expect((try? String(contentsOf: library, encoding: .utf8)) == "spaces from \(name)")
        #expect((try? String(contentsOf: session, encoding: .utf8)) == "beta 15's tabs")
        let before = try #require(UpdateBackup.all(in: root).first { $0.lastPathComponent.hasSuffix("before restore") })
        #expect((try? String(contentsOf: before.appendingPathComponent("Library.json"), encoding: .utf8)) == "beta 15's spaces")
        #expect(AppDelegate.restoreNote(.partlyRestored) != nil)
        #expect(AppDelegate.restoreNote(.partlyRestored) != AppDelegate.restoreNote(.notRestored))
        #expect(AppDelegate.restoreNote(.restored) == nil)
    }

    /// A restore that can't be asked for doesn't restart Zigzag as if it would run (#837).
    @MainActor @Test func aRestoreThatCantBeAskedForDoesntRestart() throws {
        let root = try makeRoot()
        let backups = root.appendingPathComponent("Backups", isDirectory: true)
        defer { try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups.path); try? manager.removeItem(at: root) }
        try makeBackup("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root)
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: backups.path)
        let confirmed = AppDelegate.quitConfirmed
        defer { AppDelegate.quitConfirmed = confirmed }
        _ = UpdateRelaunch.take()
        var restarted = false
        #expect(!UpdateBackup.restoreLatestAndRelaunch(in: root) { _ in restarted = true })
        #expect(!restarted)
        #expect(UpdateRelaunch.take() == nil)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups.path)
        #expect(UpdateBackup.restoreLatestAndRelaunch(in: root) { _ in restarted = true })
        #expect(restarted)
        // The next launch shows the restored windows, whatever is open now.
        #expect(UpdateRelaunch.take()?.browserWindowsOpen == true)
    }

    @Test func goingBackNeedsRoomForTheDataAndTheCopy() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        let app = try makeApp(at: apps.appendingPathComponent("Zigzag.app"), version: "1.0.0-beta.15", build: "195")
        try makeApp(at: apps.appendingPathComponent("Old.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(apps.appendingPathComponent("Old.app"), in: root)
        try makeBackup("2026-12-07T18-52-00Z 1.0.0-beta.11", in: root)
        let offer = try #require(PreviousApp.offer(runningBuild: "195", updatedFrom: "190", in: root))
        #expect(!PreviousApp.hasRoom(for: offer, app: app, in: root) { _ in PreviousApp.margin })
        #expect(PreviousApp.hasRoom(for: offer, app: app, in: root) { _ in 10 * PreviousApp.margin })
        #expect(PreviousApp.hasRoom(for: offer, app: app, in: root) { _ in nil })
    }

    /// An update that got going during the copy: the app it replaced goes back, nothing left over.
    @Test func unswapPutsTheAppBackAsItWas() throws {
        let root = try makeRoot(), apps = try makeRoot()
        defer { try? manager.removeItem(at: root); try? manager.removeItem(at: apps) }
        let app = try makeApp(at: apps.appendingPathComponent("Zigzag.app"), version: "1.0.0-beta.15", build: "195")
        let old = try makeRoot()
        defer { try? manager.removeItem(at: old) }
        try makeApp(at: old.appendingPathComponent("Old.app"), version: "1.0.0-beta.11", build: "190")
        PreviousApp.keep(old.appendingPathComponent("Old.app"), in: root)
        let kept = try #require(PreviousApp.kept(in: root))
        let swapped = try PreviousApp.swap(into: app, from: kept.url) { _ in true }
        #expect(executable(app) == "build 190")
        #expect(PreviousApp.unswap(swapped))
        #expect(executable(app) == "build 195")
        #expect(try manager.contentsOfDirectory(atPath: apps.path) == ["Zigzag.app"])
        #expect(PreviousApp.kept(in: root)?.build == "190")
    }

    /// At launch, only Zigzag's own copies with those names go.
    @Test func leftoversBesideTheAppAreClearedOnlyIfTheyreZigzags() throws {
        let apps = try makeRoot()
        defer { try? manager.removeItem(at: apps) }
        let app = try makeApp(at: apps.appendingPathComponent("Zigzag.app"), version: "1.0.0", build: "200")
        try makeApp(at: apps.appendingPathComponent(".Zigzag.app.going-back-1"), version: "1.0.0", build: "190")
        try makeApp(at: apps.appendingPathComponent(".Zigzag.app.outgoing-2"), version: "1.0.0", build: "190")
        try makeApp(at: apps.appendingPathComponent(".Zigzag.app.going-back-3"), version: "1.0.0", build: "190", id: "com.example.other")
        try makeApp(at: apps.appendingPathComponent(".Zigzag.app.mine"), version: "1.0.0", build: "190")
        PreviousApp.clearLeftovers(beside: app, bundleID: "com.example.zigzag")
        #expect(Set(try manager.contentsOfDirectory(atPath: apps.path)) == ["Zigzag.app", ".Zigzag.app.going-back-3", ".Zigzag.app.mine"])
    }

    /// The version gone back from is skipped by background checks; a newer skip already there stays.
    @Test func goingBackSkipsTheVersionLeft() throws {
        let suite = "zigzag-previous-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        PreviousApp.skip(build: "195", defaults: defaults)
        #expect(defaults.string(forKey: "SUSkippedVersion") == "195")
        PreviousApp.skip(build: "193", defaults: defaults)
        #expect(defaults.string(forKey: "SUSkippedVersion") == "195")
        PreviousApp.skip(build: "201", defaults: defaults)
        #expect(defaults.string(forKey: "SUSkippedVersion") == "201")
    }

    /// Sparkle skips a beta it drops; what was skipped before, or nothing, is put back.
    @Test(arguments: [nil, "195"] as [String?]) func aDroppedBetaIsntLeftSkipped(skipped: String?) throws {
        let suite = "zigzag-previous-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        defaults.set(skipped, forKey: "SUSkippedVersion")
        var record = SkipRecord()
        record.dropping("230", defaults: defaults)
        defaults.set("230", forKey: "SUSkippedVersion")
        record.putBack(defaults: defaults)
        #expect(defaults.string(forKey: "SUSkippedVersion") == skipped)
    }

    /// A stable version dropped for a beta, then the beta dropped too: neither stays skipped.
    @Test(arguments: [nil, "195"] as [String?]) func aStableVersionDroppedForABetaIsOfferedAgain(skipped: String?) throws {
        let suite = "zigzag-previous-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        defaults.set(skipped, forKey: "SUSkippedVersion")
        var record = SkipRecord()
        for build in ["240", "241"] {
            record.dropping(build, defaults: defaults)
            defaults.set(build, forKey: "SUSkippedVersion")
        }
        record.putBack(defaults: defaults)
        #expect(defaults.string(forKey: "SUSkippedVersion") == skipped)
    }

    /// Skip on the card, or a check you asked for (which clears the record), counts over what was there before.
    @Test(arguments: [nil, "250"] as [String?]) func whatYouSkippedSinceTheDropStays(since: String?) throws {
        let suite = "zigzag-previous-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        defaults.set("195", forKey: "SUSkippedVersion")
        var record = SkipRecord()
        record.dropping("240", defaults: defaults)
        defaults.set(since, forKey: "SUSkippedVersion")
        record.putBack(defaults: defaults)
        #expect(defaults.string(forKey: "SUSkippedVersion") == since)
    }
}

/// A link Zigzag hands to macOS comes back as its own, so it opens in a tab rather than Zigzag Mini.
@MainActor
struct LinksFromZigzagTests {
    @Test func onlyZigzagsOwnLinksCountAsItsOwn() {
        #expect(AppDelegate.isZigzag(senderPID: ProcessInfo.processInfo.processIdentifier))
        #expect(!AppDelegate.isZigzag(senderPID: 1))
        #expect(!AppDelegate.isZigzag(senderPID: nil))
    }
}

/// A long site name keeps the end that says whose site it is, the same way in the address and Site Controls.
@MainActor
struct SiteNameShorteningTests {
    @Test func subdomainsGoFirstAndADomainKeepsItsEnds() {
        #expect(AddressView.lineBreak(forName: "physicsandmathstutor.com") == .byTruncatingMiddle)
        #expect(AddressView.lineBreak(forName: "www.physicsandmathstutor.com") == .byTruncatingHead)
        #expect(AddressView.lineBreak(forName: "paypal.com.secure-login.example.co.uk") == .byTruncatingHead)
        #expect(AddressView.lineBreak(forName: "example.co.uk") == .byTruncatingMiddle)
        #expect(AddressView.lineBreak(forName: "Settings") == .byTruncatingTail)
    }
}

/// ⌥⌘ and nothing else moves the window from the page, so ⌘-clicks and other shortcuts still reach it.
@MainActor
struct MoveWindowChordTests {
    @Test func onlyOptionCommandMovesTheWindow() {
        #expect(BrowserWindow.isMoveChord([.command, .option]))
        #expect(BrowserWindow.isMoveChord([.command, .option, .capsLock, .function]))
        #expect(!BrowserWindow.isMoveChord([.command]))
        #expect(!BrowserWindow.isMoveChord([.option]))
        #expect(!BrowserWindow.isMoveChord([.command, .option, .shift]))
        #expect(!BrowserWindow.isMoveChord([.command, .option, .control]))
    }
}

/// Text typed into a page stays as typed: `--` never becomes `—`, so GitHub's upload placeholders survive.
@MainActor
struct PageTextSubstitutionTests {
    @Test func dashesAndQuotesStayAsTyped() async throws {
        UserDefaults.standard.register(defaults: AppDelegate.pageTextDefaults)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = webView
        webView.loadHTMLString("<textarea id=t></textarea>", baseURL: URL(string: "https://example.com"))
        for _ in 0..<100 where webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        window.makeFirstResponder(webView)
        let typed = #"<!-- Uploading "a.png"... --> and "quotes""#
        let value = try await webView.evaluateJavaScript("""
            (() => { const t = document.getElementById('t'); t.focus(); document.execCommand('insertText', false, \(String(reflecting: typed))); return t.value })()
            """) as? String
        #expect(value == typed)
    }

    @Test func yourOwnTextReplacementsStillApply() {
        #expect(AppDelegate.pageTextDefaults["WebAutomaticTextReplacementEnabled"] as? Bool == true)
    }
}

/// Spelling and substitution changes in one page apply to every open page (#296).
@MainActor
struct PageTextCheckingTests {
    private func page(_ site: String) async throws -> (WKWebView, NSWindow) {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = webView
        webView.loadHTMLString("<textarea id=t></textarea>", baseURL: URL(string: site))
        for _ in 0..<100 where webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        return (webView, window)
    }

    private func type(_ text: String, in webView: WKWebView, window: NSWindow) async throws -> String? {
        window.makeFirstResponder(webView)
        return try await webView.evaluateJavaScript("""
            (() => { const t = document.getElementById('t'); t.value = ''; t.focus(); for (const c of \(String(reflecting: text))) document.execCommand('insertText', false, c); return t.value })()
            """) as? String
    }

    @Test func aChoiceInOnePageReachesTheOthers() async throws {
        UserDefaults.standard.register(defaults: AppDelegate.pageTextDefaults)
        let key = "WebAutomaticDashSubstitutionEnabled"
        let domain = Bundle.main.bundleIdentifier ?? ""
        let saved = UserDefaults.standard.persistentDomain(forName: domain)?[key]
        let (first, firstWindow) = try await page("https://example.com")
        let (second, secondWindow) = try await page("https://example.org")
        first.perform(#selector(NSTextView.toggleAutomaticDashSubstitution(_:)), with: nil)
        let on = UserDefaults.standard.bool(forKey: key)
        let expected = on ? "a — b" : "a -- b"
        let inFirst = try await type("a -- b", in: first, window: firstWindow)
        let inSecond = try await type("a -- b", in: second, window: secondWindow)
        first.perform(#selector(NSTextView.toggleAutomaticDashSubstitution(_:)), with: nil)
        if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        #expect(inFirst == expected)
        #expect(inSecond == expected)
    }

    private func scratchDefaults() -> (UserDefaults, String) {
        let name = "PageTextCheckingTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func correctingFollowsTheMacUntilYouChoose() {
        // Registered defaults are app-wide, so only the system value is used here.
        let mac = NSSpellChecker.isAutomaticSpellingCorrectionEnabled
        let registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
        #expect(registered[PageTextChecking.spellingCorrectionKey] as? Bool == mac)
        let (defaults, name) = scratchDefaults()
        defer { defaults.removeScratchSuite(name) }
        let checking = PageTextChecking(defaults: defaults, center: NotificationCenter(), systemCorrects: { mac })
        checking.start()
        #expect(defaults.bool(forKey: PageTextChecking.spellingCorrectionKey) == mac)
        // A user choice overrides the system's.
        defaults.set(!mac, forKey: PageTextChecking.spellingCorrectionKey)
        checking.followSystem()
        #expect(defaults.bool(forKey: PageTextChecking.spellingCorrectionKey) == !mac)
    }

    @Test func aChangedChoiceIsSentToThePagesOnce() async throws {
        let (defaults, name) = scratchDefaults()
        defer { defaults.removeScratchSuite(name) }
        // The notification UserDefaults posts on change.
        let center = NotificationCenter.default
        var posted = 0
        let watch = center.addObserver(forName: NSSpellChecker.didChangeAutomaticSpellingCorrectionNotification, object: nil, queue: nil) { _ in posted += 1 }
        defer { center.removeObserver(watch) }
        // A choice of this suite's own, above the Mac's setting, so the last change below always counts as one.
        defaults.set(true, forKey: PageTextChecking.spellingCorrectionKey)
        let checking = PageTextChecking(defaults: defaults, center: center, systemCorrects: { true })
        checking.start()
        func settle() async throws { try await Task.sleep(for: .milliseconds(100)) }
        defaults.set(true, forKey: "WebAutomaticDashSubstitutionEnabled")
        try await settle()
        #expect(checking.sent == 1)
        #expect(posted >= 1)
        defaults.set(true, forKey: "WebAutomaticDashSubstitutionEnabled")
        defaults.set("x", forKey: "SomethingElse")
        try await settle()
        #expect(checking.sent == 1)
        defaults.set(false, forKey: "WebContinuousSpellCheckingEnabled")
        try await settle()
        defaults.set(false, forKey: PageTextChecking.spellingCorrectionKey)
        try await settle()
        #expect(checking.sent == 3)
        #expect(posted >= 3)
    }

    @Test func zigzagsOwnFieldsKeepTheirChoices() {
        let field = MultilineField(text: "")
        func textView(in view: NSView) -> NSTextView? {
            if let found = view as? NSTextView { return found }
            return view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        NotificationCenter.default.post(name: NSSpellChecker.didChangeAutomaticSpellingCorrectionNotification, object: nil)
        let view = textView(in: field)
        #expect(view != nil)
        #expect(view?.isAutomaticSpellingCorrectionEnabled == false)
        #expect(view?.isAutomaticQuoteSubstitutionEnabled == false)
    }
}

/// Every control's menu reaches the keyboard and VoiceOver, not only the mouse.
@MainActor
struct ControlMenuTests {
    private func rightClick() -> NSEvent {
        NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    }

    @Test func aSpaceRowInSettingsOffersItsMenuEverywhere() {
        let row = SpaceSettingsRow(space: SpaceInfo(name: "Work", color: .sky))
        #expect(row.offersMenu)
        #expect(row.isAccessibilitySelectorAllowed(#selector(NSView.accessibilityPerformShowMenu)))
        let edit = String(localized: "Edit Space…", comment: "Item in the menu of a space's row in Settings › Spaces.")
        // A right-click finds the same menu.
        #expect(row.menu(for: rightClick())?.items.first?.title == edit)
    }

    @Test func reorderMenuMovesOnePlaceAndOmitsUnavailableDirections() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let order = [a, b, c, d]
        let up = String(localized: "Move Up", comment: "Move a row one place up in Settings.")
        let down = String(localized: "Move Down", comment: "Move a row one place down in Settings.")
        var destinations: [UUID?] = []
        func menu(_ id: UUID, in ids: [UUID]) -> NSMenu {
            let menu = NSMenu()
            SiteRouteReorderMenu.addMoves(to: menu, for: id, in: ids) { destinations.append($0) }
            return menu
        }
        #expect(menu(a, in: [a]).items.isEmpty)
        #expect(menu(UUID(), in: order).items.isEmpty)
        let first = menu(a, in: order), middle = menu(b, in: order), last = menu(d, in: order)
        #expect(first.items.map(\.title) == [down])
        #expect(middle.items.map(\.title) == [up, down])
        #expect(last.items.map(\.title) == [up])
        first.performActionForItem(at: 0)
        middle.performActionForItem(at: 0)
        middle.performActionForItem(at: 1)
        menu(c, in: order).performActionForItem(at: 1)
        last.performActionForItem(at: 0)
        #expect(destinations == [c, a, d, nil, c])
    }

    @Test func aControlWithoutAMenuOffersNone() {
        let button = IconButton(symbol: "trash", toolTip: "Delete")
        #expect(!button.offersMenu)
        #expect(!button.isAccessibilitySelectorAllowed(#selector(NSView.accessibilityPerformShowMenu)))
        #expect(button.menu(for: rightClick()) == nil)
    }
}

/// Your Zigzag Card: when you started, kept once and never moved; the beta line; the saved picture's size.
@MainActor
@Suite(.serialized)
struct ZigzagCardTests {
    private let day: TimeInterval = 24 * 60 * 60
    private let now = Date(timeIntervalSince1970: 1_795_000_000)

    private func withDefaults(_ body: (URL) throws -> Void) throws {
        let name = "ZigzagCardTests-\(UUID().uuidString)"
        let saved = CardStart.defaults
        CardStart.defaults = try #require(UserDefaults(suiteName: name))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-card-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            CardStart.defaults.removeScratchSuite(name)
            CardStart.defaults = saved
            try? FileManager.default.removeItem(at: root)
        }
        try body(root)
    }

    @Test func aFreshInstallKeepsThisVersionExactly() {
        let record = CardStart.choose(now: now, version: "0.9.4", dates: [now - 30], lastRun: nil, backups: [], launches: 0)
        #expect(record == CardStart.Record(date: now - 30, version: "0.9.4", isExact: true))
    }

    /// Used before the card existed: the earliest date on disk, and the earliest version on record, said as such.
    @Test func anEarlierInstallTakesTheEarliestItKnows() {
        let folder = now - 40 * day, backup = now - 20 * day
        let record = CardStart.choose(now: now, version: "0.9.4", dates: [backup, folder, now - day], lastRun: "0.9.3",
                                      backups: ["0.9.0-beta.1", "0.8.7"], launches: 12)
        #expect(record == CardStart.Record(date: folder, version: "0.8.7", isExact: false))
        // Nothing on record but this version: this version, still not claimed as the first.
        let only = CardStart.choose(now: now, version: "0.9.4", dates: [folder], lastRun: nil, backups: [], launches: 0)
        #expect(only == CardStart.Record(date: folder, version: "0.9.4", isExact: false))
    }

    /// A date from before Zigzag existed, or from the future, is a copied or odd file, never a start.
    @Test func impossibleDatesAreIgnored() {
        let record = CardStart.choose(now: now, version: "0.9.4", dates: [Date(timeIntervalSince1970: 0), now + day], lastRun: nil,
                                      backups: [], launches: 0)
        #expect(record.date == now)
        #expect(record.isExact)
    }

    /// The data folder's creation date and an update backup's date both count, and the kept start never moves.
    @Test func theStartIsReadFromDiskOnceAndKept() throws {
        try withDefaults { root in
            let made = now - 30 * day
            try FileManager.default.setAttributes([.creationDate: made], ofItemAtPath: root.path)
            let backups = root.appendingPathComponent("Backups/2026-11-01T09-00-00Z 0.9.1", isDirectory: true)
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            let first = CardStart.settle(now: now, version: "0.9.4", root: root)
            #expect(first == CardStart.Record(date: made, version: "0.9.1", isExact: false))
            #expect(CardStart.defaults.object(forKey: CardStart.dateKey) as? Date == made)
            // Later, with newer data and another version: still the same start.
            try FileManager.default.setAttributes([.creationDate: now - 90 * day], ofItemAtPath: root.path)
            #expect(CardStart.settle(now: now + 10 * day, version: "1.0.0", root: root) == first)
            #expect(CardStart.stored == first)
        }
    }

    @Test func theBackupsDateCountsWhenItsEarliest() throws {
        try withDefaults { root in
            try FileManager.default.setAttributes([.creationDate: now - day], ofItemAtPath: root.path)
            let backups = root.appendingPathComponent("Backups/2026-10-30T09-00-00Z 0.9.0", isDirectory: true)
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            let record = CardStart.settle(now: now, version: "0.9.4", root: root)
            #expect(record.date == UpdateBackup.date(of: "2026-10-30T09-00-00Z"))
            #expect(record.version == "0.9.0")
        }
    }

    @Test func betaIsEverythingBeforeOnePointOh() {
        #expect(CardStart.isBeta("0.9.4"))
        #expect(CardStart.isBeta("0.1.3"))
        #expect(CardStart.isBeta("0.9.2-beta.1"))
        #expect(!CardStart.isBeta("1.0"))
        #expect(!CardStart.isBeta("1.0.0-beta.2"))
        #expect(!CardStart.isBeta("2.1.0"))
        #expect(!CardStart.isBeta(""))
        let face = CardFace(name: "", start: now, version: "1.0.0", isExact: true, day: 1)
    }

    @Test func versionsCompareAsReleasesDo() {
        #expect(CardStart.isEarlier("0.9.2-beta.1", than: "0.9.2"))
        #expect(CardStart.isEarlier("0.9.2", than: "0.10.0"))
        #expect(CardStart.isEarlier("0.9.2-beta.1", than: "0.9.2-beta.2"))
        #expect(!CardStart.isEarlier("0.9.2", than: "0.9.2"))
        #expect(!CardStart.isEarlier("1.0", than: "0.9.9"))
    }

    @Test func daysCountFromOne() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        #expect(CardFace.day(from: now, to: now, calendar: calendar) == 1)
        #expect(CardFace.day(from: now - 13 * day, to: now, calendar: calendar) == 14)
        // A clock set back never reads below Day 1.
        #expect(CardFace.day(from: now + 3 * day, to: now, calendar: calendar) == 1)
    }

    /// The finish picked under the card is kept, and an unknown one reads as Space.
    @Test func theFinishIsKept() throws {
        let name = "ZigzagCardFinish-\(UUID().uuidString)"
        let saved = CardFinish.defaults
        CardFinish.defaults = try #require(UserDefaults(suiteName: name))
        defer {
            CardFinish.defaults.removeScratchSuite(name)
            CardFinish.defaults = saved
        }
        #expect(CardFinish.chosen == .space)
        for finish in CardFinish.allCases {
            CardFinish.chosen = finish
            #expect(CardFinish.chosen == finish)
            #expect(CardFinish.defaults.string(forKey: CardFinish.key) == finish.rawValue)
        }
        CardFinish.defaults.set("chrome", forKey: CardFinish.key)
        #expect(CardFinish.chosen == .space)
    }

    /// The saved picture is a 2400 × 1500 scene, solid to its edges on a ground of the card's finish, with the card
    /// about six tenths of its width in the middle and its own round corners, in every finish, by day and at night.
    @Test func theSavedPictureIsASixteenByTenScene() throws {
        let face = CardFace(name: "Ada Lovelace", start: now, version: "0.9.4", isExact: true, day: 14)
        let k = Tokens.Keepsake.self
        for finish in CardFinish.allCases {
            for dark in [false, true] {
                let data = try #require(CardArt.png(face, finish: finish, palette: CardPalette(hue: 0.6, hue2: nil), dark: dark))
                let rep = try #require(NSBitmapImageRep(data: data))
                #expect(rep.pixelsWide == 2400 && rep.pixelsHigh == 1500, "\(finish)")
                #expect(rep.size == k.exportScene)
                for (x, y) in [(0, 0), (rep.pixelsWide - 1, rep.pixelsHigh - 1), (rep.pixelsWide / 2, rep.pixelsHigh / 2)] {
                    #expect(rep.colorAt(x: x, y: y)?.alphaComponent == 1, "\(finish) \(x),\(y)")
                }
                let card = k.size.width * k.exportGrow / k.exportScene.width
                #expect(card > 0.55 && card < 0.65)
                // Just inside the card's top left corner is the ground, not the card: its corner is round.
                let width = k.size.width * k.exportGrow * k.exportScale, height = k.size.height * k.exportGrow * k.exportScale
                let left = Int((CGFloat(rep.pixelsWide) - width) / 2), top = Int((CGFloat(rep.pixelsHigh) - height) / 2) - Int(4 * k.exportScale)
                let corner = try #require(rep.colorAt(x: left + 3, y: top + 3)?.usingColorSpace(.sRGB))
                let ground = try #require(rep.colorAt(x: left - 6, y: top - 6)?.usingColorSpace(.sRGB))
                #expect(abs(corner.redComponent - ground.redComponent) < 0.05, "\(finish) dark: \(dark)")
            }
        }
    }

    /// "Since" gives the month and year, the month in the form a date uses in languages that change it.
    @Test func sinceGivesTheMonthAndYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 12)))
        #expect(CardFace.monthAndYear(date, locale: Locale(identifier: "en_US")) == "November 2026")
        #expect(CardFace.monthAndYear(date, locale: Locale(identifier: "ru")).hasPrefix("ноября 2026"))
        #expect(CardFace.monthAndYear(date, locale: Locale(identifier: "pl")) == "listopada 2026")
        #expect(CardFace.monthAndYear(date, locale: Locale(identifier: "zh_Hans")) == "2026年11月")
    }

    /// A long name gets smaller to fit on one line, down to a floor; a short one keeps the full size.
    @Test func aLongNameShrinksToFit() {
        let k = Tokens.Keepsake.self
        #expect(CardArt.nameSize(for: "Ada Lovelace") == k.nameSize)
        let long = CardArt.nameSize(for: "Augusta Ada King, Countess of Lovelace")
        #expect(long < k.nameSize && long >= k.nameSmallest)
        #expect(CardArt.nameSize(for: String(repeating: "W", count: 80)) == k.nameSmallest)
    }

    /// The pressed Z sits inside the margins, on the bottom and right ones, clear of the wordmark.
    @Test func theZSitsOnTheMargins() {
        let k = Tokens.Keepsake.self
        let ink = CardArt.emblemPath().boundingBoxOfPath
        #expect(abs(ink.maxX - (k.size.width - k.pad)) < 0.5)
        #expect(abs(ink.maxY - (k.size.height - k.pad)) < 0.5)
        #expect(!ink.intersects(CardArt.markRect(.front)))
    }

    /// "Since" reads at AA and the name well above it on every finish, by day and at night, wherever the light is.
    @Test func theWordsReadOnEveryFinish() throws {
        let face = CardFace(name: "Ada Lovelace", start: now, version: "0.9.4", isExact: true, day: 14)
        let rects = CardArt.wordRects()
        let lights = [CardLight.rest] + [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: 1), CGPoint(x: -1, y: 1), CGPoint(x: 1, y: -1), .zero]
            .map(CardLight.init(point:))
        for finish in CardFinish.allCases {
            for dark in [false, true] {
                let look = CardLook.of(finish, palette: CardPalette(hue: 0.6, hue2: nil), dark: dark)
                for light in lights {
                    let image = try #require(CardArt.image(face, look: look, light: light, parts: [.surface, .light], scale: 1))
                    let rep = NSBitmapImageRep(cgImage: image)
                    var worst = (ink: Double.infinity, quiet: Double.infinity)
                    for (rect, quiet) in [(rects.name, false), (rects.since, true)] {
                        // The ground as an eye reads it behind a letter: averaged over a few points, past the grain.
                        let cell = 6
                        for x in stride(from: Int(rect.minX), to: Int(min(rect.maxX, rect.minX + 200)) - cell, by: cell) {
                            for y in stride(from: Int(rect.minY), to: Int(rect.maxY) - cell, by: cell) {
                                var sum = (r: 0.0, g: 0.0, b: 0.0)
                                for i in 0..<cell { for j in 0..<cell {
                                    guard let c = rep.colorAt(x: x + i, y: y + j)?.usingColorSpace(.sRGB) else { continue }
                                    sum = (sum.r + c.redComponent, sum.g + c.greenComponent, sum.b + c.blueComponent)
                                } }
                                let n = Double(cell * cell)
                                let ground = NSColor(srgbRed: sum.r / n, green: sum.g / n, blue: sum.b / n, alpha: 1)
                                let color = (quiet ? look.quiet : look.ink).usingColorSpace(.sRGB)!
                                let contrast = Brand.contrast(color, ground)
                                if quiet { worst.quiet = min(worst.quiet, contrast) } else { worst.ink = min(worst.ink, contrast) }
                            }
                        }
                    }
                    #expect(worst.ink >= 5.5, "\(finish) dark: \(dark) \(light.point) ink \(worst.ink)")
                    #expect(worst.quiet >= 4.5, "\(finish) dark: \(dark) \(light.point) quiet \(worst.quiet)")
                }
            }
        }
    }

    /// The quiet lines read at AA on both ends of the face, in every curated hue, by day and at night.
    @Test func theWordsReadOnEveryColor() throws {
        for color in SpaceColor.allCases {
            let palette = CardPalette(hue: color.hue, hue2: nil)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                    for ground in [palette.top, palette.bottom] {
                        let g = ground.usingColorSpace(.sRGB)!
                        #expect(Brand.contrast(palette.quiet.usingColorSpace(.sRGB)!, g) >= 4.5, "\(color) \(name.rawValue)")
                        #expect(Brand.contrast(palette.ink.usingColorSpace(.sRGB)!, g) >= 7, "\(color) \(name.rawValue)")
                    }
                }
            }
        }
    }

    @Test func theChosenFinishHasTheAccentRingAsReadersColorsDo() throws {
        let swatches = CardFinishSwatches(selected: .graphite, palette: CardPalette(hue: Brand.navyHue, hue2: nil))
        swatches.frame = NSRect(origin: .zero, size: swatches.fittingSize)
        swatches.layoutSubtreeIfNeeded()
        let tiles = swatches.subviews.filter { !($0 is NSTextField) }
        #expect(tiles.count == CardFinish.allCases.count)
        // The chosen finish is named beside the swatches, and each swatch names its own for VoiceOver and the pointer.
        let name = try #require(swatches.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(name.stringValue == CardFinish.graphite.name)
        for (tile, finish) in zip(tiles, CardFinish.allCases) {
            #expect(tile.accessibilityLabel() == finish.name)
            #expect(tile.toolTip == finish.name)
            tile.layout()
            let ring = try #require(tile.layer?.sublayers?.first)
            var accent: CGColor?
            tile.effectiveAppearance.performAsCurrentDrawingAppearance { accent = Tokens.Color.accent.cgColor }
            if finish == .graphite {
                #expect(ring.borderColor == accent)
            } else {
                #expect(ring.borderColor != accent)
            }
        }
    }
}

/// Animations on while a test or suite runs, as on a Mac without Reduce Motion, so the checks of motion run on a Mac
/// with it on too. Reduce Motion set by the test itself still wins.
nonisolated struct AnimationsOn: SuiteTrait, TestTrait, TestScoping {
    /// Once around the whole suite or test it's on.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? { testCase == nil ? self : nil }

    @concurrent func provideScope(for test: Test, testCase: Test.Case?,
                                  performing function: @concurrent @Sendable () async throws -> Void) async throws {
        let saved = await MainActor.run {
            defer { (Tokens.Motion.debugAnimationsOn, Tokens.Motion.debugReduceMotion) = (true, false) }
            return (Tokens.Motion.debugAnimationsOn, Tokens.Motion.debugReduceMotion)
        }
        do {
            try await function()
        } catch {
            await MainActor.run { (Tokens.Motion.debugAnimationsOn, Tokens.Motion.debugReduceMotion) = saved }
            throw error
        }
        await MainActor.run { (Tokens.Motion.debugAnimationsOn, Tokens.Motion.debugReduceMotion) = saved }
    }
}

extension Trait where Self == AnimationsOn {
    static var animationsOn: Self { Self() }
}

/// A swipe that went back or forward carries the page on until the next one arrives; one called off springs back (#508).
@MainActor
@Suite(.serialized, .animationsOn)
struct SwipeExitTests {
    private final class Host: NSWindowController {
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    /// A page in a window that shows the arrow, swiped `dx` points toward back.
    private func swiping(dx: CGFloat) -> (BrowserWebView, Host) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        let host = Host(window: window)
        let page = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        page.wantsLayer = true
        window.contentView?.addSubview(page)
        window.contentView?.addSubview(host.overlay)
        page.swipeNavigator.touchBegan(direction: -1)
        page.swipeNavigator.touchMoved(dx: dx, at: 1)
        return (page, host)
    }

    private func offset(_ page: BrowserWebView) -> CGFloat { page.layer?.affineTransform().tx ?? 0 }

    @Test func goingCarriesThePageOnUntilTheNextArrives() {
        #expect(SwipeExit.offset(from: 50, direction: -1) == 50 + SwipeExit.travel)
        #expect(SwipeExit.offset(from: -50, direction: 1) == -50 - SwipeExit.travel)
        let (page, host) = swiping(dx: 150)
        let held = offset(page)
        #expect(held > 0)
        page.swipeNavigator.touchEnded(at: 1.05, cancelled: false)
        // Not settled: further the swipe's way, dimmed.
        #expect(page.swipeNavigator.isCarryingOn)
        #expect(abs(offset(page) - (held + SwipeExit.travel)) < 0.5)
        #expect(page.layer?.opacity == SwipeExit.dim)
        // The next page arrives: in place at once.
        page.swipeNavigator.pageArrived()
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(offset(page) == 0 && page.layer?.opacity == 1)
        #expect(page.layer?.animation(forKey: "swipe.settle") == nil)
        _ = host
    }

    @Test func aPageThatNeverArrivesStillGoesBackInPlace() async throws {
        let (page, host) = swiping(dx: 150)
        page.swipeNavigator.touchEnded(at: 1.05, cancelled: false)
        #expect(page.swipeNavigator.isCarryingOn)
        try await Task.sleep(for: .seconds(SwipeExit.wait))
        // Its timer can fire late on a busy Mac.
        for _ in 0..<100 where page.swipeNavigator.isCarryingOn { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(offset(page) == 0 && page.layer?.opacity == 1)
        _ = host
    }

    @Test func callingItOffStillSpringsBack() {
        let (page, host) = swiping(dx: 150)
        page.swipeNavigator.touchEnded(at: 1.05, cancelled: true)
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(offset(page) == 0 && page.layer?.opacity == 1)
        #expect(page.layer?.animation(forKey: "swipe.settle") != nil)
        _ = host
    }

    @Test func aNewSwipePutsACarriedPageBackFirst() {
        let (page, host) = swiping(dx: 150)
        page.swipeNavigator.touchEnded(at: 1.05, cancelled: false)
        page.swipeNavigator.touchBegan(direction: -1)
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(page.layer?.opacity == 1)
        _ = host
    }

    /// A tab's page in a card, swiped `dx` points toward back by fingers on the screen.
    private func swipingInACard(dx: CGFloat, direction: Int = -1) throws -> (BrowserWebView, PageCardView, Tab, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        let tab = Tab(url: URL(string: "about:blank"), spaceID: UUID())
        let page = try #require(tab.ensureWebView() as? BrowserWebView)
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView?.addSubview(card)
        card.show(page)
        card.layoutSubtreeIfNeeded()
        page.swipeNavigator.touchBegan(direction: direction)
        page.swipeNavigator.touchMoved(dx: dx, at: 1)
        return (page, card, tab, window)
    }

    /// tabs.md: once a swipe that goes has finished sliding, the page gone to covers the whole card, x 0 and its full
    /// width, and nothing of the page that left shows beside it, going forward as much as back (a see-through space
    /// shows anything not covered).
    @Test func afterGoingThePageGoneToCoversTheWholeCard() async throws {
        for direction in [1, -1] {
            let (page, card, tab, window) = try swipingInACard(dx: CGFloat(-direction) * 120, direction: direction)
            page.swipeNavigator.touchMoved(dx: CGFloat(-direction) * 130, at: 1.02)
            page.swipeNavigator.touchEnded(at: 1.03, cancelled: false)
            #expect(await until(1) { card.debugSnappedAt != nil }, "direction \(direction)")
            let stage = try #require(card.debugSwipeStage)
            let frames = card.debugSwipeStageFrame
            #expect(frames.stage.minX == 0 && frames.stage.width == frames.clip.width, "direction \(direction)")
            #expect(frames.stage.minY == frames.clip.minY)
            #expect(stage.debugTargetX == 0, "direction \(direction)")
            #expect(!card.debugSwipeLeavingPageShows, "nothing of the page that left shows, direction \(direction)")
            // The page itself arrives: it shows again, in place.
            page.swipeNavigator.pageArrived()
            #expect(await until(2) { card.debugSwipeStage == nil })
            #expect(card.debugSwipeLeavingPageShows && card.debugSwipePageX == 0)
            _ = (tab, window)
        }
    }

    /// tabs.md: let go once it would go and the page snaps the rest of the way off at the fingers' speed, the page
    /// before settling in under it; the page itself takes over from its picture once it arrives, and nothing is left.
    @Test func goingSnapsTheRestOfTheWayAndThePageTakesOver() async throws {
        let (page, card, tab, window) = try swipingInACard(dx: 120)
        #expect(card.debugSwipePageX > 100 && card.debugSwipePageX < 120, "past the 100 points it holds back")
        page.swipeNavigator.touchMoved(dx: 130, at: 1.02)
        page.swipeNavigator.touchEnded(at: 1.03, cancelled: false)
        #expect(page.swipeNavigator.isCarryingOn)
        let stage = try #require(card.debugSwipeStage)
        // Finishing: the page's model is fully off, easing there from where the fingers left it, in a fixed 0.18 s.
        #expect(card.debugSwipePageX == stage.bounds.width)
        #expect(stage.debugTargetX == 0 && stage.debugDim == 0)
        let holder = try #require(page.superview?.layer)
        let snap = try #require(holder.animation(forKey: "swipe.settle") as? CABasicAnimation)
        #expect(snap.duration == SwipeSlide.finish && SwipeSlide.finish < 0.25)
        page.swipeNavigator.pageArrived()
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(await until(2) { card.debugSwipeStage == nil })
        #expect(card.debugSwipePageX == 0 && holder.opacity == 1)
        _ = (tab, window)
    }

    @Test func callingItOffInACardSpringsBackAndLeavesNothing() async throws {
        let (page, card, tab, window) = try swipingInACard(dx: 40)
        page.swipeNavigator.touchEnded(at: 1.3, cancelled: false)
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(card.debugSwipePageX == 0)
        #expect(await until(2) { card.debugSwipeStage == nil })
        _ = (tab, window)
    }

    /// Reduce Motion: nothing slides; the page gone to fades in over the page with the fingers, and away again.
    @Test func reduceMotionFadesThePageGoneToInstead() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let (page, card, tab, window) = try swipingInACard(dx: 50)
        let stage = try #require(card.debugSwipeStage)
        #expect(card.debugSwipePageX == 0 && stage.debugTargetX == 0)
        #expect(!card.debugSwipeStageUnderPage)
        #expect(abs((stage.layer?.opacity ?? 0) - 0.5) < 0.01)
        page.swipeNavigator.touchEnded(at: 1.3, cancelled: true)
        #expect(await until(2) { card.debugSwipeStage == nil })
        _ = (tab, window)
    }

    /// tabs.md: the picture of the page gone to takes clicks and scrolls until the page itself commits, under Reduce
    /// Motion too, where it fades in rather than slides.
    @Test func reduceMotionThePageGoneToTakesThePointerUntilItArrives() async throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let (page, card, tab, window) = try swipingInACard(dx: 120)
        page.swipeNavigator.touchMoved(dx: 130, at: 1.02)
        page.swipeNavigator.touchEnded(at: 1.03, cancelled: false)
        #expect(page.swipeNavigator.isCarryingOn)
        let stage = try #require(card.debugSwipeStage)
        #expect(stage.holdsPointer)
        let middle = NSPoint(x: stage.frame.midX, y: stage.frame.midY)
        #expect(stage.hitTest(middle) === stage, "a click lands on the picture, not the page that left")
        page.swipeNavigator.pageArrived()
        #expect(await until(2) { card.debugSwipeStage == nil })
        #expect(!stage.holdsPointer)
        _ = (tab, window)
    }

    private func until(_ seconds: Double, _ check: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if check() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return check()
    }

    @Test func reduceMotionLeavesThePageWhereItIs() {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let (page, host) = swiping(dx: 150)
        #expect(offset(page) == 0)
        page.swipeNavigator.touchEnded(at: 1.05, cancelled: false)
        #expect(!page.swipeNavigator.isCarryingOn)
        #expect(offset(page) == 0 && page.layer?.opacity == 1)
        _ = host
    }
}

/// A trackpad swipe driven through its phases in-process: it goes back past its distance or with a flick, leaves pages
/// that scroll or pan sideways alone, and every path, lost ends included, finishes with nothing left over.
@MainActor
@Suite(.serialized, .animationsOn)
struct SwipeGestureTests {
    @Test func lookUpSkipsSwipeSnapshotsUntilTheNextEvent() {
        let enabled = SwipeNavigator.isOn
        let tracking = SwipeNavigator.swipeTrackingOverride
        defer {
            SwipeNavigator.isOn = enabled
            SwipeNavigator.swipeTrackingOverride = tracking
        }
        SwipeNavigator.isOn = true
        SwipeNavigator.swipeTrackingOverride = true
        #expect(!SwipeNavigator.anyOn(during: .quickLook))
        #expect(SwipeNavigator.anyOn(during: .scrollWheel))
        #expect(SwipeNavigator.anyOn(during: nil))
    }


    private final class Host: NSWindowController {
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        var tab: Tab?
    }

    /// A page 800 points wide in a window that shows the arrow, with somewhere to go back to; a tab's, in a card, if `card`.
    private func page(card: Bool = false) throws -> (BrowserWebView, Host) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        let host = Host(window: window)
        var page = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        if card {
            let tab = Tab(url: URL(string: "about:blank"), spaceID: UUID())
            page = try #require(tab.ensureWebView() as? BrowserWebView)
            host.tab = tab
            let holder = PageCardView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            window.contentView?.addSubview(holder)
            holder.show(page)
            holder.layoutSubtreeIfNeeded()
        } else {
            page.wantsLayer = true
            window.contentView?.addSubview(page)
        }
        window.contentView?.addSubview(host.overlay)
        page.swipeNavigator.debugCanGo = (true, false)
        return (page, host)
    }

    private var now: TimeInterval = ProcessInfo.processInfo.systemUptime

    /// A two-finger scroll at CGEvent's `phase` (128 may begin, 1 began, 2 changed, 4 ended, 8 cancelled) or
    /// `momentum` (1 began, 2 going, 3 ended), `dx` and `dy` points, `after` seconds past the last one.
    private mutating func scroll(phase: Int64 = 0, momentum: Int64 = 0, dx: Int32 = 0, dy: Int32 = 0, after: TimeInterval = 0.008) throws -> NSEvent {
        now += after
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        cg.timestamp = CGEventTimestamp(now * 1_000_000_000)
        return try #require(NSEvent(cgEvent: cg))
    }

    /// Fingers down and `steps` moves of `dx` (positive goes back) and `dy`, the page having said what it can scroll.
    private mutating func drag(_ page: BrowserWebView, steps: Int, dx: Int32, dy: Int32 = 0,
                                room: (left: Bool, right: Bool) = (false, false)) throws {
        let swipe = page.swipeNavigator
        _ = swipe.handle(try scroll(phase: 1, dx: dx, dy: dy))
        swipe.debugHeard(left: room.left, right: room.right)
        for _ in 0..<steps { _ = swipe.handle(try scroll(phase: 2, dx: dx, dy: dy)) }
    }

    private var on: Bool { NSEvent.isSwipeTrackingFromScrollEventsEnabled && SwipeNavigator.isOn }

    @Test func swipeGoesAtAThirdCappedOrAFlick() {
        // A third of the page, between 120 and 180 scrolled points.
        #expect(SwipeDecision.distance(forWidth: 300) == 120)
        #expect(SwipeDecision.distance(forWidth: 450) == 150)
        #expect(SwipeDecision.distance(forWidth: 1600) == 180)
        // A flick a third of the way at a moderate speed goes; a slow or short one doesn't.
        #expect(SwipeDecision.commits(progress: 0.3, speed: 500))
        #expect(!SwipeDecision.commits(progress: 0.3, speed: 300))
        #expect(!SwipeDecision.commits(progress: 0.2, speed: 2000))
        // Fingers on the screen: their 100 points, or a third of a narrow pane.
        #expect(SwipeDecision.touchDistance(forWidth: 1200) == 100)
        #expect(SwipeDecision.touchDistance(forWidth: 240) == 80)
        #expect(SwipeDecision.commits(progress: 0.3, touchSpeed: 320))
    }

    @Test mutating func aPlainPageGoesBackAndEndsClean() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        // 200 points, past the 180 an 800 point page needs, slowly enough to stop before letting go.
        try drag(page, steps: 20, dx: 10)
        #expect(swipe.isTracking)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(swipe.isCarryingOn)
        swipe.pageArrived()
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aShortSwipeSpringsBackAndEndsClean() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        // 48 points: short of the distance and of a flick's third.
        try drag(page, steps: 5, dx: 8)
        #expect(swipe.isShowing)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(!swipe.isCarryingOn)
        #expect(swipe.isClean)
        #expect(page.layer?.animation(forKey: "swipe.settle") != nil)
        _ = host
    }

    @Test mutating func aFlickGoesShortOfTheDistance() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        // 66 points, over a third of the way, at 1500 points a second as the fingers lift.
        try drag(page, steps: 10, dx: 6)
        _ = swipe.handle(try scroll(phase: 2, dx: 12))
        _ = swipe.handle(try scroll(phase: 4, after: 0.004))
        #expect(swipe.isCarryingOn)
        swipe.pageArrived()
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aFlickArmsWithOneTapBeforeLettingGo() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        var taps = 0
        swipe.tap = { taps += 1 }
        // 66 points of 180 at 750 points a second: letting go would go, so it arms now.
        try drag(page, steps: 10, dx: 6)
        #expect(swipe.isTracking && swipe.isArmed)
        #expect(taps == 1)
        // Letting go while still moving: it goes, with no second tap.
        _ = swipe.handle(try scroll(phase: 4, after: 0.004))
        #expect(swipe.isCarryingOn)
        #expect(taps == 1)
        swipe.pageArrived()
        _ = host
    }

    @Test mutating func aPauseShortOfTheDistanceSpringsBack() async throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        var taps = 0
        swipe.tap = { taps += 1 }
        // An ordinary swipe to a third of the way, armed while it's moving.
        try drag(page, steps: 10, dx: 6)
        #expect(swipe.isArmed && taps == 1)
        // The fingers stop: the arrow empties by itself, with no tap.
        let stopped = ProcessInfo.processInfo.systemUptime
        now = stopped
        try await Task.sleep(for: .milliseconds(300))
        #expect(!swipe.isArmed)
        // Letting go now springs back, as in Safari and Chrome.
        _ = swipe.handle(try scroll(phase: 4, after: ProcessInfo.processInfo.systemUptime - stopped))
        #expect(!swipe.isCarryingOn)
        #expect(swipe.isClean)
        #expect(taps == 1)
        _ = host
    }

    @Test mutating func noTapWhileThePageMayStillKeepTheSwipe() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        var taps = 0
        swipe.tap = { taps += 1 }
        // A quick flick in the page's first moments, nothing sideways under the pointer: the arrow leans in while the
        // page may still keep it.
        _ = swipe.handle(try scroll(phase: 1, dx: 14))
        swipe.debugHeard(left: false, right: false)
        for _ in 0..<4 { _ = swipe.handle(try scroll(phase: 2, dx: 14)) }
        #expect(swipe.isShowing && !swipe.isTracking)
        #expect(!swipe.isArmed && taps == 0)
        // The page keeps it: no tap ever came for a swipe that was never Zigzag's.
        swipe.pageAnswered(kept: true, at: Date().timeIntervalSince1970 * 1000 + 1000)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(!swipe.isCarryingOn && taps == 0)
        // Left to Zigzag, the same flick taps once as it becomes the swipe's.
        _ = swipe.handle(try scroll(phase: 1, dx: 14))
        swipe.debugHeard(left: false, right: false)
        for _ in 0..<4 { _ = swipe.handle(try scroll(phase: 2, dx: 14)) }
        swipe.pageAnswered(kept: false, at: Date().timeIntervalSince1970 * 1000 + 1000)
        _ = swipe.handle(try scroll(phase: 2, dx: 14))
        #expect(swipe.isTracking && swipe.isArmed && taps == 1)
        _ = swipe.handle(try scroll(phase: 8))
        _ = host
    }

    @Test mutating func movingBackPastTheMarginDisarmsWithNoTap() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        var taps = 0
        swipe.tap = { taps += 1 }
        try drag(page, steps: 10, dx: 6)
        #expect(swipe.isArmed)
        // Back to 30 points, well past the margin from 66.
        for _ in 0..<6 { _ = swipe.handle(try scroll(phase: 2, dx: -6)) }
        #expect(!swipe.isArmed)
        #expect(taps == 1)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(!swipe.isCarryingOn)
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aSlowSwipeTapsOnceAtTheFullDistance() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        var taps = 0
        swipe.tap = { taps += 1 }
        _ = swipe.handle(try scroll(phase: 1, dx: 10))
        swipe.debugHeard(left: false, right: false)
        // 200 points per second, too slow to flick: it arms only once at 180 points.
        for step in 1...20 {
            _ = swipe.handle(try scroll(phase: 2, dx: 10, after: 0.05))
            #expect(swipe.isArmed == (step >= 17))
        }
        #expect(taps == 1)
        _ = swipe.handle(try scroll(phase: 4, after: 0.05))
        #expect(swipe.isCarryingOn)
        swipe.pageArrived()
        _ = host
    }

    @Test func touchSwipesNeverTap() throws {
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        var taps = 0
        swipe.tap = { taps += 1 }
        // A flick on the screen arms it, and so does the full distance, with no tap either way.
        swipe.touchBegan(direction: -1)
        swipe.touchMoved(dx: 40, at: 1)
        swipe.touchMoved(dx: 60, at: 1.02)
        #expect(swipe.isArmed)
        swipe.touchMoved(dx: 150, at: 1.1)
        #expect(swipe.isArmed)
        #expect(taps == 0)
        swipe.touchEnded(at: 1.15, cancelled: false)
        #expect(swipe.isCarryingOn)
        swipe.pageArrived()
        _ = host
    }

    @Test mutating func aSidewaysScrollerKeepsTheGestureUntilANewOneAtItsEdge() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        // Room to scroll back: the page has the gesture, all of it, even once it reaches its edge.
        _ = swipe.handle(try scroll(phase: 1, dx: 10))
        swipe.debugHeard(left: true, right: true)
        for _ in 0..<10 { #expect(!swipe.handle(try scroll(phase: 2, dx: 10))) }
        swipe.debugHeard(left: false, right: true)
        for _ in 0..<20 { #expect(!swipe.handle(try scroll(phase: 2, dx: 10))) }
        #expect(!swipe.isShowing)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        // A new gesture at the edge goes back.
        try drag(page, steps: 20, dx: 10, room: (false, true))
        #expect(swipe.isTracking)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        swipe.pageArrived()
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aPageThatCancelsWheelsNeverSwipes() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        // A canvas: nothing scrolls, but it calls preventDefault on the first scroll.
        _ = swipe.handle(try scroll(phase: 1, dx: 10))
        swipe.debugHeard(left: false, right: false)
        swipe.pageAnswered(kept: true, at: 1e15)
        for _ in 0..<30 { #expect(!swipe.handle(try scroll(phase: 2, dx: 10))) }
        #expect(!swipe.isShowing)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        // Answering late, mid-swipe: the arrow goes and the page has the rest.
        try drag(page, steps: 12, dx: 10)
        #expect(swipe.isShowing)
        swipe.pageAnswered(kept: true, at: 1e15)
        #expect(!swipe.isShowing)
        for _ in 0..<5 { #expect(!swipe.handle(try scroll(phase: 2, dx: 10))) }
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func upAndDownAndTurningSidewaysLaterScroll() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 10, dx: 0, dy: -12)
        #expect(!swipe.isShowing)
        // Turning sideways in the same gesture stays a scroll.
        for _ in 0..<30 { #expect(!swipe.handle(try scroll(phase: 2, dx: 12))) }
        #expect(!swipe.isShowing)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        // Mostly up and down with a little sideways: a scroll too.
        try drag(page, steps: 20, dx: 6, dy: 10)
        #expect(!swipe.isShowing)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func whileTheArrowLeansInThePageOnlyGetsTheSidewaysPart() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 1, dx: 12, dy: 3)
        #expect(swipe.isShowing && !swipe.isTracking)
        let step = try scroll(phase: 2, dx: 12, dy: 3)
        #expect(!swipe.handle(step))
        let level = swipe.forPage(step)
        #expect(level.scrollingDeltaY == 0 && level.scrollingDeltaX == step.scrollingDeltaX && level.phase == step.phase)
        // Up and down is the page's as ever.
        _ = swipe.handle(try scroll(phase: 4))
        _ = swipe.handle(try scroll(phase: 1, dy: -12))
        let down = try scroll(phase: 2, dy: -12)
        _ = swipe.handle(down)
        #expect(swipe.forPage(down) === down)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aLostEndIsClearedByTheNextGesture() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        // Short of the distance and of a flick, so the lost end springs it back.
        try drag(page, steps: 5, dx: 8, room: (false, false))
        #expect(page.layer?.affineTransform() != .identity)
        // No end; the next gesture is up and down: the page doesn't stay shifted.
        _ = swipe.handle(try scroll(phase: 128, after: 0.05))
        _ = swipe.handle(try scroll(phase: 1, dy: -12))
        #expect(page.layer?.affineTransform() == .identity)
        _ = swipe.handle(try scroll(phase: 2, dy: -12))
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func momentumWithNoEndIsTheRelease() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 20, dx: 10)
        // The end was lost; the glide after it says the fingers lifted.
        #expect(swipe.handle(try scroll(momentum: 1, dx: 20)))
        #expect(swipe.isCarryingOn)
        #expect(swipe.handle(try scroll(momentum: 2, dx: 10)))
        _ = swipe.handle(try scroll(momentum: 3))
        swipe.pageArrived()
        #expect(swipe.isClean)
        // The next scroll is the page's again.
        _ = swipe.handle(try scroll(phase: 1, dy: -10))
        #expect(!swipe.handle(try scroll(phase: 2, dy: -10)))
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aRestHoldsUntilTheWindowGoesOrItRunsOut() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 10, dx: 10)
        // Resting: the swipe holds and watches for the hand doing something else.
        swipe.debugRest()
        #expect(swipe.isShowing)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: page.window)
        #expect(!swipe.isShowing)
        #expect(swipe.isClean)
        // Resting with nothing else happening: it runs out.
        try drag(page, steps: 10, dx: 10)
        swipe.debugRest()
        swipe.debugRest()
        #expect(swipe.isClean)
        _ = host
    }

    /// Swiping on: still for a moment, it watches for the hand doing something else, and the window going ends it.
    private func expectRestWatched(_ page: BrowserWebView) {
        let swipe = page.swipeNavigator
        #expect(swipe.isShowing)
        swipe.debugRest()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: page.window)
        #expect(swipe.isClean)
    }

    @Test mutating func aSwipeAfterANewGestureStillHasItsWatchdog() throws {
        guard on else { return }
        let (page, host) = try page()
        // A swipe, then another gesture starting over it: the second swipe's lost end is still caught.
        try drag(page, steps: 10, dx: 10)
        try drag(page, steps: 10, dx: 10)
        expectRestWatched(page)
        _ = host
    }

    @Test mutating func aSwipeAfterItsPageLeftTheWindowStillHasItsWatchdog() throws {
        guard on else { return }
        let (page, host) = try page()
        try drag(page, steps: 10, dx: 10)
        page.swipeNavigator.leftWindow()
        try drag(page, steps: 10, dx: 10)
        expectRestWatched(page)
        _ = host
    }

    @Test mutating func aSwipeAfterATouchSwipeStillHasItsWatchdog() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 10, dx: 10)
        swipe.touchBegan(direction: -1)
        swipe.touchEnded(at: ProcessInfo.processInfo.systemUptime, cancelled: true)
        try drag(page, steps: 10, dx: 10)
        expectRestWatched(page)
        _ = host
    }

    @Test mutating func aRestEndsWhenThePointerMovesInAWindowThatDoesntTrackIt() async throws {
        guard on else { return }
        // A standalone Zigzag Mini that isn't key gets no pointer moves as events.
        let (page, host) = try page()
        page.window?.acceptsMouseMovedEvents = false
        let swipe = page.swipeNavigator
        var at = NSPoint(x: 400, y: 300)
        swipe.pointer = { at }
        try drag(page, steps: 10, dx: 10)
        swipe.debugRest()
        try await Task.sleep(for: .milliseconds(250))
        #expect(swipe.isShowing)
        at.x += 30
        try await Task.sleep(for: .milliseconds(250))
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aNewSwipeTracksAtOnceAfterOneCalledOff() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 8, dx: 8)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(page.layer?.animation(forKey: "swipe.settle") != nil)
        // The spring back still running doesn't hide the next swipe's movement.
        try drag(page, steps: 8, dx: 8, room: (false, false))
        #expect(swipe.isShowing)
        #expect(page.layer?.animation(forKey: "swipe.settle") == nil)
        #expect(page.layer?.affineTransform() != .identity)
        _ = swipe.handle(try scroll(phase: 8))
        #expect(swipe.isClean)
        // And straight after one that went.
        try drag(page, steps: 20, dx: 10)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(swipe.isCarryingOn)
        _ = swipe.handle(try scroll(phase: 1, dx: 10))
        swipe.debugHeard(left: false, right: false)
        _ = swipe.handle(try scroll(phase: 2, dx: 10))
        #expect(!swipe.isCarryingOn)
        _ = swipe.handle(try scroll(phase: 4))
        #expect(swipe.isClean)
        _ = host
    }

    /// Scrolling straight after a swipe that went leaves the page carried on until the next one arrives, rather than
    /// putting the old page back in place for a moment.
    @Test mutating func scrollingAfterGoingLeavesThePageCarriedOn() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 20, dx: 10)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(swipe.isCarryingOn)
        _ = swipe.handle(try scroll(phase: 1, dy: -12))
        _ = swipe.handle(try scroll(phase: 2, dy: -12))
        #expect(swipe.isCarryingOn)
        _ = swipe.handle(try scroll(phase: 4))
        swipe.pageArrived()
        #expect(swipe.isClean)
        _ = host
    }

    /// The end of a swipe filled at the full distance is lost and the fingers touch down again: letting go happened,
    /// so it goes, rather than springing back.
    @Test mutating func aLostEndWithTheArrowFilledGoesWhenTheFingersTouchAgain() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 20, dx: 10)
        #expect(swipe.isArmed)
        _ = swipe.handle(try scroll(phase: 128, after: 0.3))
        #expect(swipe.isCarryingOn)
        #expect(!swipe.isShowing)
        swipe.pageArrived()
        #expect(swipe.isClean)
        _ = host
    }

    /// Fingers lifting while it's still deciding, the end lost and the glide coming: nothing is left listening or
    /// waiting.
    @Test mutating func aGlideWhileDecidingEndsClean() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        _ = swipe.handle(try scroll(phase: 1, dx: 4))
        _ = swipe.handle(try scroll(phase: 2, dx: 3))
        #expect(!swipe.handle(try scroll(momentum: 1, dx: 6)))
        #expect(swipe.isClean)
        _ = host
    }

    /// The page gone to never takes the pointer: with the pointer over it, a gesture's steps still go to the page.
    @Test mutating func theSlideNeverTakesThePointer() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        try drag(page, steps: 10, dx: 10)
        let card = try #require(cardOf(page))
        let stage = try #require(card.debugSwipeStage)
        #expect(stage.hitTest(NSPoint(x: stage.bounds.midX, y: stage.bounds.midY)) == nil)
        _ = page.swipeNavigator.handle(try scroll(phase: 8))
        _ = host
    }

    private func cardOf(_ page: NSView) -> PageCardView? {
        sequence(first: page.superview, next: { $0?.superview }).compactMap { $0 as? PageCardView }.first
    }

    /// tabs.md: the page slides with the fingers over the page before, which lies under it with the dim, and the
    /// moving edge casts the soft panel shadow; letting go short of the distance springs it all back and leaves nothing.
    @Test mutating func aBackSwipeSlidesThePageOffTheOneBefore() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        let card = try #require(cardOf(page))
        // 90 points of the 180: the page moves with the fingers, point for point.
        _ = page.swipeNavigator.handle(try scroll(phase: 1, dx: 9))
        page.swipeNavigator.debugHeard(left: false, right: false)
        for _ in 0..<9 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        let stage = try #require(card.debugSwipeStage)
        #expect(card.debugSwipeStageUnderPage)
        #expect(stage.debugTargetUnder)
        let width = stage.bounds.width, x: CGFloat = 90
        #expect(abs(card.debugSwipePageX - x) < 0.5)
        #expect(abs(stage.debugTargetX - (-(1 - x / width) * width * SwipeSlide.parallax)) < 0.5)
        #expect(abs(stage.debugShadeX - x) < 0.5)
        #expect(stage.debugDim == 1)
        let shadow = stage.debugShadow
        #expect(shadow.radius == Tokens.Shadow.panelRadius && shadow.opacity == 1)
        #expect(shadow.color == stage.cgColor(Tokens.Color.panelShadow))
        #expect(shadow.path == CGRect(origin: .zero, size: stage.bounds.size))
        // The page gone to has no picture here: never blank, its color with its title.
        #expect(!stage.debugShowsPicture && stage.debugGround != nil)
        _ = page.swipeNavigator.handle(try scroll(phase: 4, after: 0.2))
        #expect(page.swipeNavigator.isClean)
        _ = host
    }

    /// Forward, the next page comes in from the right over this one, which dims under it.
    /// tabs.md: at the point letting go would go back, with the haptic, the page gone to brightens fully and settles a
    /// few points nearer with a small detent, the moving edge's shadow firms up, and the page's icon and name show on a
    /// small panel in the part uncovered; coming back under the line undoes it all.
    @Test mutating func crossingThePointThatGoesShowsOnThePage() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        let card = try #require(cardOf(page))
        var taps = 0
        page.swipeNavigator.tap = { taps += 1 }
        _ = page.swipeNavigator.handle(try scroll(phase: 1, dx: 9))
        page.swipeNavigator.debugHeard(left: false, right: false)
        // Slowly to 162 of the 180: not yet.
        for _ in 0..<17 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        let stage = try #require(card.debugSwipeStage)
        let width = stage.bounds.width
        #expect(!stage.armed && taps == 0)
        #expect(stage.debugBadge.opacity == 0 && stage.debugShadowRadius == Tokens.Shadow.panelRadius)
        #expect(stage.debugDim > 0)
        // Across the line: the tap and the look together.
        _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 27, after: 0.05))
        #expect(taps == 1 && stage.armed)
        #expect(stage.debugDim == 0)
        let parallax = SwipeSlide.layout(offset: card.debugSwipePageX, width: width, direction: -1).target
        #expect(abs(stage.debugTargetX - (parallax + SwipeSlide.detent)) < 0.5)
        #expect(stage.debugShadowRadius == Tokens.Shadow.panelRadius / 2)
        let badge = stage.debugBadge
        #expect(badge.opacity == 1 && !badge.hidden)
        // At the left edge, in the part uncovered, never across the page's edge.
        #expect(badge.frame.minX == Tokens.Space.x3 && badge.frame.maxX <= card.debugSwipePageX)
        #expect(abs(badge.frame.midY - stage.bounds.midY) < 1)
        // Back under the line, past the margin: undone.
        _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: -60, after: 0.05))
        #expect(!stage.armed)
        #expect(stage.debugBadge.opacity == 0 && stage.debugDim > 0 && stage.debugShadowRadius == Tokens.Shadow.panelRadius)
        _ = page.swipeNavigator.handle(try scroll(phase: 8))
        _ = host
    }

    /// #625: with no picture of the page gone to, only its color shows as it slides, the panel carrying its name; once
    /// it goes, its icon and title come in the middle of the card. Back and forward, going or called off.
    @Test mutating func thePlaceholderShowsOnlyItsColorWhileThePanelHasTheName() throws {
        guard on else { return }
        for (direction, goes) in [(-1, true), (-1, false), (1, true)] {
            let (page, host) = try page(card: true)
            page.window?.orderFrontRegardless()
            defer { page.window?.orderOut(nil) }
            let card = try #require(cardOf(page))
            let swipe = page.swipeNavigator
            swipe.debugCanGo = direction < 0 ? (true, false) : (false, true)
            swipe.debugTarget = SwipeTarget(color: .black, title: "GitHub")
            let dx = Int32(-direction * 9)
            var misses: [String] = []
            func check(_ label: String) {
                guard let stage = card.debugSwipeStage else { return }
                if stage.debugPlaceholderShown > 0.01 { misses.append("\(label): icon and title showing \(stage.debugPlaceholderShown)") }
            }
            _ = swipe.handle(try scroll(phase: 1, dx: dx))
            swipe.debugHeard(left: false, right: false)
            check("down")
            for step in 1...(goes ? 26 : 6) {
                _ = swipe.handle(try scroll(phase: 2, dx: dx, after: 0.05))
                CATransaction.flush()
                check("step \(step)")
            }
            #expect(card.debugSwipeStage?.debugHasIcon == true && card.debugSwipeStage?.debugTitle == "GitHub")
            if goes { #expect(card.debugSwipeStage?.debugBadge.title == "GitHub" && card.debugSwipeStage?.armed == true) }
            _ = swipe.handle(try scroll(phase: 4, after: 0.2))
            #expect(swipe.isCarryingOn == goes)
            let lift = Date()
            while !goes, Date().timeIntervalSince(lift) < SwipeSlide.snap * Tokens.Motion.debugSlowdown + 0.3 {
                RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 60))
                check("after \(Int(Date().timeIntervalSince(lift) * 1000)) ms")
            }
            if goes {
                RunLoop.current.run(until: Date().addingTimeInterval(SwipeSlide.finish * Tokens.Motion.debugSlowdown + 0.2))
                let stage = try #require(card.debugSwipeStage)
                let shown = stage.debugPlaceholder
                #expect(stage.debugPlaceholderShown == 1 && stage.debugPresented.badge == 0, "the name moved to the page")
                #expect(abs(shown.icon.midX - stage.bounds.width / 2) < 1, "settled in the middle of the card: \(shown.icon)")
                swipe.pageArrived()
            }
            #expect(misses.isEmpty, "direction \(direction), goes \(goes): \(misses)")
            _ = host
        }
    }

    /// #625: a one-color site icon (GitHub's black mark) takes the surface's own ink on the badge and the placeholder,
    /// as the sidebar draws it, so it reads on a dark panel and a dark page.
    @Test mutating func aOneColorIconTakesTheInkOfWhatItsOn() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        page.window?.appearance = NSAppearance(named: .darkAqua)
        page.window?.orderFrontRegardless()
        defer { page.window?.orderOut(nil) }
        let card = try #require(cardOf(page))
        let mark = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4)).fill()
            return true
        }
        let swipe = page.swipeNavigator
        swipe.debugTarget = SwipeTarget(color: .black, title: "GitHub", icon: mark)
        _ = swipe.handle(try scroll(phase: 1, dx: 9))
        swipe.debugHeard(left: false, right: false)
        for _ in 0..<26 { _ = swipe.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        let icons = try #require(card.debugSwipeStage).debugIcons
        /// How bright the middle of `image` is, 0 to 255.
        func middle(_ image: NSImage?) -> Int {
            guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
            context.draw(cg, in: CGRect(x: -CGFloat(cg.width) / 2 + 0.5, y: -CGFloat(cg.height) / 2 + 0.5, width: CGFloat(cg.width), height: CGFloat(cg.height)))
            guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return -1 }
            return (Int(data[0]) + Int(data[1]) + Int(data[2])) / 3
        }
        #expect(middle(icons.badge) > 160, "light on the dark panel: \(middle(icons.badge))")
        #expect(middle(icons.placeholder) > 160, "light on the dark page: \(middle(icons.placeholder))")
        _ = swipe.handle(try scroll(phase: 8))
        _ = host
    }

    /// One gesture crossing the line again and again: each time in, the same cue (the tap, the badge with the name, the
    /// page gone to bright and settled, the firmer shadow); each time back under, all of it undone, on screen too.
    @Test mutating func crossingThePointAgainAndAgainShowsTheSameCueEachTime() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        page.window?.orderFrontRegardless()
        defer { page.window?.orderOut(nil) }
        let card = try #require(cardOf(page))
        var taps = 0
        page.swipeNavigator.tap = { taps += 1 }
        page.swipeNavigator.debugTarget = SwipeTarget(color: .white, title: "Example Domain")
        _ = page.swipeNavigator.handle(try scroll(phase: 1, dx: 9))
        page.swipeNavigator.debugHeard(left: false, right: false)
        for _ in 0..<17 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        let stage = try #require(card.debugSwipeStage)
        let width = stage.bounds.width
        let name = stage.debugBadge.title
        #expect(!name.isEmpty)
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(SwipeSlide.cue * Tokens.Motion.debugSlowdown + 0.4)) }
        for round in 1...5 {
            // In: slowly past the line, never a flick.
            for _ in 0..<(round == 1 ? 7 : 10) { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
            settle()
            let parallax = SwipeSlide.layout(offset: card.debugSwipePageX, width: width, direction: -1).target
            let badge = stage.debugBadge, shown = stage.debugPresented
            #expect(stage.armed && taps == round, "in \(round): armed with one tap each time, \(taps) taps")
            #expect(badge.opacity == 1 && !badge.hidden && badge.title == name, "in \(round): the badge with the name")
            #expect(badge.frame.minX >= 0 && badge.frame.maxX <= card.debugSwipePageX, "in \(round): in the part uncovered")
            #expect(stage.debugBadgeTitleInk > 0, "in \(round): the name drawn")
            #expect(stage.debugDim == 0 && abs(stage.debugTargetX - (parallax + SwipeSlide.detent)) < 0.5, "in \(round): bright and settled")
            #expect(stage.debugShadowRadius == Tokens.Shadow.panelRadius / 2, "in \(round): the shadow firmer")
            #expect(shown.stage == 1 && shown.badge == 1 && shown.dim == 0, "in \(round): on screen \(shown)")
            #expect(abs(shown.targetX - (parallax + SwipeSlide.detent)) < 0.5 && shown.shadow == Tokens.Shadow.panelRadius / 2, "in \(round): on screen \(shown)")
            #expect(stage.debugShowsPicture || (stage.debugGround != nil && stage.debugTitleInk > 0), "in \(round): the page gone to shows")
            guard round < 5 else { break }
            // Out: back under the line, past the margin.
            for _ in 0..<10 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: -9, after: 0.05)) }
            settle()
            let under = SwipeSlide.layout(offset: card.debugSwipePageX, width: width, direction: -1)
            let out = stage.debugPresented
            #expect(!stage.armed && taps == round, "out \(round): disarmed, no tap")
            #expect(stage.debugBadge.opacity == 0 && abs(CGFloat(stage.debugDim) - under.dim) < 0.01, "out \(round): undone")
            #expect(abs(stage.debugTargetX - under.target) < 0.5 && stage.debugShadowRadius == Tokens.Shadow.panelRadius, "out \(round): undone")
            #expect(out.stage == 1 && out.badge == 0 && abs(CGFloat(out.dim) - under.dim) < 0.01, "out \(round): on screen \(out)")
            #expect(abs(out.targetX - under.target) < 0.5 && out.shadow == Tokens.Shadow.panelRadius, "out \(round): on screen \(out)")
            #expect(stage.debugShowsPicture || (stage.debugGround != nil && stage.debugTitleInk > 0), "out \(round): the page gone to shows")
        }
        // Out and straight back in before the cue has finished going: it carries on from what shows, never a jump.
        for _ in 0..<10 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: -9, after: 0.05)) }
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(SwipeSlide.cue * Tokens.Motion.debugSlowdown / 3))
        let going = stage.debugPresented
        #expect(!stage.armed && going.badge > 0.05 && going.badge < 0.95, "mid-way out \(going)")
        for _ in 0..<10 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.008)) }
        CATransaction.flush()
        let back = stage.debugPresented
        #expect(stage.armed && abs(back.badge - going.badge) < 0.2, "the badge goes on from \(going.badge), not \(back.badge)")
        settle()
        #expect(stage.debugPresented.badge == 1 && stage.debugPresented.dim == 0)
        _ = page.swipeNavigator.handle(try scroll(phase: 8))
        _ = host
    }

    /// The badge's name is centered by its caps on the pill, as every drawn label is, not by its line box.
    @Test mutating func theBadgesNameIsCenteredByItsCaps() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        let card = try #require(cardOf(page))
        page.swipeNavigator.debugTarget = SwipeTarget(color: .white, title: "HOEX")
        _ = page.swipeNavigator.handle(try scroll(phase: 1, dx: 9))
        page.swipeNavigator.debugHeard(left: false, right: false)
        for _ in 0..<21 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        let stage = try #require(card.debugSwipeStage)
        #expect(stage.armed)
        let middle = try #require(stage.debugBadgeInkMiddle)
        #expect(abs(middle - SwipeSlide.badgeHeight / 2) <= 0.5, "caps' middle \(middle) of \(SwipeSlide.badgeHeight)")
        _ = page.swipeNavigator.handle(try scroll(phase: 8))
        _ = host
    }

    /// Reduce Motion: the cue is an opacity change only. The page gone to shows fully and the badge comes, nothing moves.
    @Test mutating func crossingThePointUnderReduceMotionOnlyFades() throws {
        guard on else { return }
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let (page, host) = try page(card: true)
        let card = try #require(cardOf(page))
        _ = page.swipeNavigator.handle(try scroll(phase: 1, dx: 9))
        page.swipeNavigator.debugHeard(left: false, right: false)
        for _ in 0..<9 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        let stage = try #require(card.debugSwipeStage)
        #expect(!stage.armed && (stage.layer?.opacity ?? 1) < 0.6)
        for _ in 0..<12 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: 9, after: 0.05)) }
        #expect(stage.armed)
        #expect(stage.layer?.opacity == 1 && stage.debugBadge.opacity == 1)
        #expect(stage.debugTargetX == 0 && card.debugSwipePageX == 0)
        #expect(stage.debugBadge.frame.minX == Tokens.Space.x3)
        _ = page.swipeNavigator.handle(try scroll(phase: 8))
        _ = host
    }

    /// The panel sits at the edge swiped from with one frame on every frame of a swipe, from the fingers going down to
    /// the slide settled, slow or fast, and the cue (the panel, the page before brightening) comes exactly as the fingers
    /// reach the distance letting go goes at, the page under them point for point, back and forward; until then the
    /// page before stays at one dim. Resting there and letting go goes; resting just short springs back.
    @Test mutating func thePanelAndTheGoBackPointAreTheSameEverySwipe() throws {
        guard on else { return }
        for direction in [-1, 1] {
            var frames: [CGRect] = []
            for (step, after) in [(Int32(6), 0.05), (Int32(30), 0.016)] {
                let (page, host) = try page(card: true)
                page.window?.orderFrontRegardless()
                defer { page.window?.orderOut(nil) }
                let card = try #require(cardOf(page))
                let swipe = page.swipeNavigator
                swipe.debugCanGo = direction < 0 ? (true, false) : (false, true)
                swipe.debugTarget = SwipeTarget(color: .white, title: "A page with a long name that never fits the panel")
                var misses: [String] = [], flickedEarly = false, cued = false
                func look(_ label: String, fingers: Bool) {
                    guard let stage = card.debugSwipeStage else { return }
                    let width = stage.bounds.width, point = SwipeDecision.distance(forWidth: width)
                    frames.append(stage.debugBadge.frame)
                    if abs(stage.debugBadge.frame.midY - stage.bounds.midY) > 1 { misses.append("\(label): off the middle") }
                    frames.append(stage.debugBadgeShown)
                    guard fingers else { return }
                    // How far the moving edge has come from the edge swiped from.
                    let edge = direction < 0 ? card.debugSwipePageX : width - stage.debugTargetX
                    if stage.armed != (edge >= point - 0.5) { misses.append("\(label): cue \(stage.armed) at \(edge) of \(point)") }
                    if stage.armed != (swipe.isArmed && edge >= point - 0.5) { misses.append("\(label): cue \(stage.armed) but armed \(swipe.isArmed)") }
                    if stage.armed { cued = true }
                    if direction < 0, !stage.armed, stage.debugDim != 1 { misses.append("\(label): dim \(stage.debugDim) before the point") }
                    if swipe.isArmed, !stage.armed { flickedEarly = true }
                }
                _ = swipe.handle(try scroll(phase: 1, dx: Int32(-direction) * step))
                swipe.debugHeard(left: false, right: false)
                look("down", fingers: true)
                for index in 1...(360 / Int(step)) {
                    _ = swipe.handle(try scroll(phase: 2, dx: Int32(-direction) * step, after: after))
                    CATransaction.flush()
                    look("step \(index)", fingers: true)
                }
                #expect(cued, "the cue came, direction \(direction) step \(step)")
                if step > 10 { #expect(flickedEarly, "a fast swipe arms by a flick before the point and shows nothing then") }
                _ = swipe.handle(try scroll(phase: 4, after: 0.2))
                let lift = Date()
                while Date().timeIntervalSince(lift) < SwipeSlide.finish * Tokens.Motion.debugSlowdown + 0.2 {
                    RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 60))
                    look("settling", fingers: false)
                }
                #expect(swipe.isCarryingOn)
                swipe.pageArrived()
                #expect(misses.isEmpty, "direction \(direction) step \(step): \(misses)")
                _ = host
            }
            let first = try #require(frames.first)
            #expect(frames.allSatisfy { $0 == first }, "one frame every frame, direction \(direction): \(Set(frames.map { "\($0)" }))")
            #expect(first.width == min(SwipeSlide.badgeWidth, SwipeDecision.distance(forWidth: 800) - 2 * Tokens.Space.x3))
            if direction < 0 { #expect(first.minX == Tokens.Space.x3) } else { #expect(first.maxX == 800 - Tokens.Space.x3) }
        }
        // Slowly to just short of the point, no cue, and letting go springs back.
        for direction in [-1, 1] {
            let (page, host) = try page(card: true)
            let card = try #require(cardOf(page))
            let swipe = page.swipeNavigator
            swipe.debugCanGo = direction < 0 ? (true, false) : (false, true)
            _ = swipe.handle(try scroll(phase: 1, dx: Int32(-direction) * 6))
            swipe.debugHeard(left: false, right: false)
            for _ in 0..<28 { _ = swipe.handle(try scroll(phase: 2, dx: Int32(-direction) * 6, after: 0.05)) }
            #expect(card.debugSwipeStage?.armed == false && !swipe.isArmed, "174 of 180: no cue")
            _ = swipe.handle(try scroll(phase: 4, after: 0.2))
            #expect(!swipe.isCarryingOn, "short of the point it springs back, direction \(direction)")
            _ = host
        }
    }

    /// Pictures of a swipe just short of the go-back point and just past it, back and forward, light and dark, with and
    /// without a picture of the page gone to, drawn from the card's layers to build/test-logs/shots.
    @Test mutating func shotsOfTheSwipeAroundTheGoBackPoint() throws {
        guard on else { return }
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let size = NSSize(width: 1100, height: 700)
        func picture(_ ground: NSColor, _ bar: NSColor, _ lines: NSColor) -> CGImage? {
            let image = NSImage(size: size, flipped: true) { rect in
                ground.setFill(); rect.fill()
                bar.setFill(); NSRect(x: 0, y: 0, width: rect.width, height: 56).fill()
                lines.setFill()
                for i in 0..<14 { NSRect(x: 48, y: 100 + CGFloat(i) * 36, width: rect.width * (i % 3 == 2 ? 0.4 : 0.7), height: 14).fill() }
                return true
            }
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        for dark in [false, true] {
            let ground = dark ? NSColor(white: 0.12, alpha: 1) : .white, ink = dark ? NSColor(white: 0.3, alpha: 1) : NSColor(white: 0.82, alpha: 1)
            for (direction, name) in [(-1, "back"), (1, "forward"), (-1, "back-nopicture")] {
                for (progress, when) in [(CGFloat(0.8), "before"), (1.15, "after")] {
                    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
                    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    let tab = Tab(url: URL(string: "about:blank"), spaceID: UUID())
                    let page = try #require(tab.ensureWebView() as? BrowserWebView)
                    let card = PageCardView(frame: NSRect(origin: .zero, size: size))
                    window.contentView?.addSubview(card)
                    card.show(page)
                    card.layoutSubtreeIfNeeded()
                    // On screen before the fingers move: AppKit places a new view's layer at its first commit.
                    CATransaction.flush()
                    // The page with the fingers, drawn in, since WebKit's own layers don't render here.
                    let face = CALayer()
                    face.frame = page.bounds
                    face.contents = picture(ground, NSColor(srgbRed: 0.2, green: 0.4, blue: 0.85, alpha: 1), ink)
                    page.layer?.addSublayer(face)
                    let swipe = page.swipeNavigator
                    swipe.debugCanGo = direction < 0 ? (true, false) : (false, true)
                    let other = name.hasSuffix("nopicture") ? nil : picture(ground, NSColor(srgbRed: 0.85, green: 0.35, blue: 0.2, alpha: 1), ink)
                    swipe.debugTarget = SwipeTarget(image: other, color: ground, title: "Example Domain, a page you were on before")
                    swipe.debugHold(direction: direction, progress: progress)
                    CATransaction.flush()
                    // Still loading, its card goes with it.
                    let loading = try #require(card.debugLoadingCard?.layer)
                    #expect(card.debugSwipePageX != 0 || direction > 0)
                    #expect(loading.affineTransform().tx == card.debugSwipePageX, "the loading card stayed behind, \(name) \(when)")
                    if progress > 1 { #expect(try #require(card.debugSwipeStage).debugBadgeTitleTailInk > 0, "the cut name ends in …, \(name) \(dark)") }
                    let layer = try #require(card.layer)
                    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                    let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
                    context.scaleBy(x: 2, y: 2)
                    if card.isFlipped { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
                    layer.render(in: context)
                    // The moving page's edge: a hairline just outside it in the card's edge color, light and dark, so a white
                    // page shows its edge on a white one.
                    let stage = try #require(card.debugSwipeStage)
                    let line = stage.debugEdgeLine, edgeX = stage.debugShadeX
                    #expect(abs(line.frame.maxX - edgeX) < 0.01 && line.frame.width == Tokens.Metric.hairline, "\(line.frame) at \(edgeX), \(name) \(dark)")
                    #expect(line.frame.height == stage.bounds.height)
                    let want = NSColor(cgColor: stage.cgColor(Tokens.Color.cardEdge))?.usingColorSpace(.sRGB)
                    let got = line.color.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
                    #expect(got != nil && got?.redComponent == want?.redComponent && got?.alphaComponent == want?.alphaComponent, "edge color, \(name) \(dark)")
                    if !dark, name.hasSuffix("nopicture"), edgeX > 2 {
                        // On white beside white, the line still shows.
                        let x = Int(stage.convert(NSPoint(x: edgeX - 0.5, y: 0), to: card).x * 2), y = Int(size.height)
                        let pixel = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                        #expect(pixel.redComponent < 0.97, "edge pixel \(pixel), \(name) \(when)")
                    }
                    let png = try #require(rep.representation(using: .png, properties: [:]))
                    try png.write(to: dir.appendingPathComponent("swipepill-\(name)-\(when)-\(dark ? "dark" : "light").png"))
                    swipe.debugHold(direction: direction, progress: nil)
                    face.removeFromSuperlayer()
                    _ = tab
                }
            }
        }
    }

    @Test mutating func aForwardSwipeBringsTheNextPageOverThisOne() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        page.swipeNavigator.debugCanGo = (false, true)
        let card = try #require(cardOf(page))
        _ = page.swipeNavigator.handle(try scroll(phase: 1, dx: -9))
        page.swipeNavigator.debugHeard(left: false, right: false)
        for _ in 0..<9 { _ = page.swipeNavigator.handle(try scroll(phase: 2, dx: -9, after: 0.05)) }
        let stage = try #require(card.debugSwipeStage)
        let width = stage.bounds.width
        #expect(!card.debugSwipeStageUnderPage && !stage.debugTargetUnder)
        let x: CGFloat = 90
        #expect(abs(stage.debugTargetX - (width - x)) < 0.5)
        #expect(abs(card.debugSwipePageX + x * SwipeSlide.parallax) < 0.5)
        #expect(abs(CGFloat(stage.debugDim) - x / width) < 0.01)
        _ = page.swipeNavigator.handle(try scroll(phase: 8))
        _ = host
    }

    @Test mutating func leavingTheWindowMidSwipeEndsClean() throws {
        guard on else { return }
        let (page, host) = try page()
        let swipe = page.swipeNavigator
        try drag(page, steps: 12, dx: 10)
        #expect(swipe.isShowing)
        page.removeFromSuperview()
        #expect(swipe.isClean)
        _ = host
    }

    @Test mutating func aPageInACardSwipesTheSameWay() async throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        let swipe = page.swipeNavigator
        try drag(page, steps: 5, dx: 8)
        #expect(swipe.isShowing)
        let moved = try #require(page.superview?.layer)
        #expect(moved.affineTransform() != .identity)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(swipe.isClean)
        #expect(moved.affineTransform() == .identity)
        try drag(page, steps: 20, dx: 10)
        _ = swipe.handle(try scroll(phase: 4, after: 0.2))
        #expect(swipe.isCarryingOn)
        swipe.pageArrived()
        #expect(swipe.isClean)
        // The page takes over once the snap is done.
        for _ in 0..<100 where moved.affineTransform() != .identity { try await Task.sleep(for: .milliseconds(20)) }
        #expect(moved.affineTransform() == .identity)
        _ = host
    }

    @Test mutating func eachStepOfASwipeIsCheap() throws {
        guard on else { return }
        let (page, host) = try page(card: true)
        let swipe = page.swipeNavigator
        try drag(page, steps: 10, dx: 2)
        var times: [Double] = []
        for _ in 0..<240 {
            let event = try scroll(phase: 2, dx: 1)
            // CPU time on this thread, so other processes sharing the Mac don't make it look slow.
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            _ = swipe.handle(event)
            CATransaction.flush()
            times.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1000)
        }
        let sorted = times.sorted()
        print("swipe step µs of CPU: median \(Int(sorted[sorted.count / 2])) p95 \(Int(sorted[sorted.count * 95 / 100])) max \(Int(sorted.last ?? 0))")
        // Well inside one 120 Hz frame.
        #expect(sorted[sorted.count / 2] < 1000)
        _ = swipe.handle(try scroll(phase: 8))
        _ = host
    }
}

/// A trackpad swipe driven at the trackpad's 120 Hz in real time over a tab's page in a card, a busy one included:
/// what each step costs, how soon the page first moves, and whether anything animates against the fingers.
@MainActor
@Suite(.serialized, .animationsOn)
struct SwipeSmoothnessTests {
    private final class Host: NSWindowController {
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        var tab: Tab?
    }

    /// A tab's page 800 points wide in a card, showing `html`.
    private func page(_ html: String) async throws -> (BrowserWebView, Host) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        let host = Host(window: window)
        let tab = Tab(url: URL(string: "about:blank"), spaceID: UUID())
        let page = try #require(tab.ensureWebView() as? BrowserWebView)
        host.tab = tab
        let card = PageCardView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView?.addSubview(card)
        card.show(page)
        card.layoutSubtreeIfNeeded()
        window.contentView?.addSubview(host.overlay)
        page.swipeNavigator.debugCanGo = (true, false)
        page.loadHTMLString(html, baseURL: nil)
        for _ in 0..<60 where page.isLoading || page.url == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))
        return (page, host)
    }

    /// Lots of page, and a script that keeps the page's main thread busy 150 ms at a time.
    private static let busy = """
    <html><body><div id=list></div><script>
    const list = document.getElementById('list');
    for (let i = 0; i < 20000; i++) { const d = document.createElement('div'); d.textContent = 'Row ' + i; list.appendChild(d); }
    function work() { const t = performance.now(); while (performance.now() - t < 150) {} setTimeout(work, 5); }
    setTimeout(work, 0);
    </script></body></html>
    """
    private static let plain = "<html><body><p>Plain</p></body></html>"

    private func scroll(phase: Int64, dx: Int32, at time: TimeInterval) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        cg.timestamp = CGEventTimestamp(time * 1_000_000_000)
        return try #require(NSEvent(cgEvent: cg))
    }

    private var on: Bool { NSEvent.isSwipeTrackingFromScrollEventsEnabled && SwipeNavigator.isOn }

    private func animates(_ layer: CALayer?) -> Bool {
        guard let layer else { return false }
        if !(layer.animationKeys() ?? []).isEmpty { return true }
        return (layer.sublayers ?? []).contains { animates($0) }
    }

    /// A step of `dx` for each of `steps` at 120 Hz in real time, the run loop turning between them as it does for a
    /// trackpad, then the fingers lifting on the next frame.
    private func drive(_ page: BrowserWebView, host: Host, steps: [Int32]) async throws -> Run {
        var run = Run()
        let swipe = page.swipeNavigator
        let moved = try #require(page.superview?.layer)
        final class Count { var value = 0 }
        let wakes = Count()
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0) { _, _ in wakes.value += 1 }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        let start = ProcessInfo.processInfo.systemUptime
        _ = swipe.handle(try scroll(phase: 1, dx: steps[0], at: start))
        // A trackpad timestamps samples before the main thread delivers them. A delayed
        // run loop can deliver several together without turning a calm swipe into a flick.
        func sampleTime(_ index: Int) -> TimeInterval { start + Double(index) / 120 }
        var offsets: [(time: TimeInterval, tx: CGFloat)] = []
        for (index, dx) in steps.enumerated().dropFirst() {
            let wait = sampleTime(index) - ProcessInfo.processInfo.systemUptime
            if wait > 0 { try await Task.sleep(for: .microseconds(Int(wait * 1_000_000))) }
            let event = try scroll(phase: 2, dx: dx, at: sampleTime(index))
            let t = DispatchTime.now().uptimeNanoseconds
            _ = swipe.handle(event)
            let handled = DispatchTime.now().uptimeNanoseconds
            CATransaction.flush()
            let committed = DispatchTime.now().uptimeNanoseconds
            run.steps.append(Double(committed - t) / 1000)
            let tx = moved.affineTransform().tx
            offsets.append((event.timestamp, tx))
            if run.firstMove == nil, tx != 0 { run.firstMove = (ProcessInfo.processInfo.systemUptime - start) * 1000 }
            if committed - t > 1_000_000_000 / 120 {
                print("swipe step \(index): handle \((handled - t) / 1000) µs, flush \((committed - handled) / 1000) µs")
            }
            if !swipe.isArmed, animates(moved) || animates(moved.superlayer) { run.animated += 1 }
        }
        run.wakeups = Double(wakes.value) / (ProcessInfo.processInfo.systemUptime - start)
        #if DEBUG
        run.timers = swipe.debugWatchdogTimers
        #endif
        let lift = sampleTime(steps.count)
        let remaining = lift - ProcessInfo.processInfo.systemUptime
        if remaining > 0 { try await Task.sleep(for: .seconds(remaining)) }
        // The page's own speed over the last few steps, and the spring back's as it starts.
        if let last = offsets.last, let before = offsets.dropLast(3).last, last.time > before.time {
            run.pageSpeed = (last.tx - before.tx) / CGFloat(last.time - before.time)
        }
        // Held in a transaction of its own: committed, a window that was never shown ends its animations at once.
        CATransaction.begin()
        defer { CATransaction.commit() }
        _ = swipe.handle(try scroll(phase: 4, dx: 0, at: lift))
        if let spring = moved.animation(forKey: "swipe.settle") as? CASpringAnimation,
           let from = (spring.fromValue as? NSValue)?.caTransform3DValue.m41 {
            // Toward home, in whole distances a second: as a speed in points, the way the page was going.
            run.settleSpeed = -spring.initialVelocity * from
        }
        swipe.pageArrived()
        return run
    }

    struct Run {
        /// Milliseconds from the gesture's first scroll to the page first moving.
        var firstMove: Double?
        /// Each step's handling, layers committed, in µs.
        var steps: [Double] = []
        /// Main thread run loop wakeups a second while the fingers moved.
        var wakeups = 0.0
        /// Timers the swipe set while the fingers moved.
        var timers = 0
        /// Steps after which something the swipe moves had an animation on it.
        var animated = 0
        /// Points a second the page moved as the fingers lifted, and the spring back's speed as it starts.
        var pageSpeed: CGFloat = 0
        var settleSpeed: CGFloat = 0
    }

    private func report(_ name: String, _ run: Run) {
        let s = run.steps.sorted()
        let first = run.firstMove.map { String(format: "%.1f ms", $0) } ?? "never"
        print("swipe bench \(name): first move \(first), step µs median \(Int(s[s.count / 2])) p95 \(Int(s[s.count * 95 / 100])) max \(Int(s.last ?? 0)) (step \(run.steps.firstIndex(of: s.last ?? 0) ?? -1), first 4: \(run.steps.prefix(4).map { Int($0) })), wakeups \(Int(run.wakeups))/s, timers \(run.timers), steps with animations \(run.animated), page \(Int(run.pageSpeed)) pt/s, spring back starts \(Int(run.settleSpeed)) pt/s")
    }

    /// Keeps the page's main thread busy for `ms`, as a heavy page's script does, without waiting for it.
    private func busy(_ page: BrowserWebView, ms: Int) {
        page.evaluateJavaScript("{ const t = performance.now(); while (performance.now() - t < \(ms)) {} }", in: nil, in: .page) { _ in }
    }

    /// A calm swipe: past the 10 points that decide it in four steps, a point a step for most of a second, then a little
    /// quicker as the fingers lift, short of arming.
    private static let calm: [Int32] = [3, 3, 3, 3] + Array(repeating: 1, count: 96) + Array(repeating: 3, count: 10)

    @Test func aSwipeAtTheTrackpadsRate() async throws {
        guard on else { return }
        var runs: [Run] = []
        for (name, html, busyFor) in [("plain", Self.plain, 0), ("busy", Self.busy, 300)] {
            let (page, host) = try await page(html)
            if busyFor > 0 { busy(page, ms: busyFor) }
            let run = try await drive(page, host: host, steps: Self.calm)
            report(name, run)
            runs.append(run)
            _ = host
        }
        for run in runs {
            // Nothing animates against the fingers, and a second of steps sets a timer or two, not one a step.
            #expect(run.animated == 0)
            #expect(run.timers <= 3)
            // The spring back starts at about the page's own speed.
            #expect(run.pageSpeed > 10)
            #expect(abs(run.settleSpeed - run.pageSpeed) <= run.pageSpeed * 0.3)
        }
        // A page too busy to answer moves within a frame of a quick one.
        let plain = try #require(runs[0].firstMove), busy = try #require(runs[1].firstMove)
        #expect(busy <= plain + 1000.0 / 60 + 2)
    }

    @Test func aBusyPageLeansWithinAFrame() {
        func decide(waited: TimeInterval, leans: Bool = true, overFrame: Bool = false) -> SwipeDecision {
            SwipeDecision.decide(dx: 12, dy: 0, canGoBack: true, canGoForward: true, pageScrolls: nil, page: .unknown,
                                 waited: waited, overFrame: overFrame, leans: leans)
        }
        #expect(SwipeDecision.probeWait <= 1.0 / 60)
        #expect(decide(waited: 0.01) == .undecided)
        #expect(decide(waited: SwipeDecision.probeWait) == .lean(-1))
        // A page that cancelled sideways scrolls before, or one over a frame, waits for its answer as before.
        #expect(decide(waited: SwipeDecision.probeWait, leans: false) == .undecided)
        #expect(decide(waited: SwipeDecision.probeWait, overFrame: true) == .undecided)
        // Not heard from by the usual wait, it's the swipe's.
        #expect(decide(waited: SwipeDecision.frameWait) == .track(-1))
    }

    @Test func lettingGoCarriesOnAtThePagesSpeed() {
        // Unknown speed: the house ease-out, as before.
        #expect(SwipeExit.carryTiming(distance: 44, velocity: nil) === Tokens.Motion.easeOut)
        func slope(_ velocity: CGFloat) -> Float {
            var first: [Float] = [0, 0]
            SwipeExit.carryTiming(distance: 44, velocity: velocity).getControlPoint(at: 1, values: &first)
            return first[1] / first[0]
        }
        // Starting at the page's speed: 44 points in 0.18 s at an even pace is 244 points a second.
        #expect(abs(slope(400) - Float(400 * SwipeExit.duration / 44)) < 0.01)
        // Never slower than an even pace, nor faster than the house ease-out starts.
        #expect(slope(0) == 1)
        #expect(slope(-300) == 1)
        #expect(abs(slope(5000) - 1 / 0.23) < 0.01)
        // The spring back: toward home at the page's speed, capped where it would go past home.
        let from = CGAffineTransform(translationX: 40, y: 0)
        let still = SwipeExit.springHome(from: from, velocity: 0)
        #expect(still.initialVelocity == 0)
        let coming = SwipeExit.springHome(from: from, velocity: -80)
        #expect(abs(coming.initialVelocity - 2) < 0.001)
        let going = SwipeExit.springHome(from: from, velocity: 80)
        #expect(abs(going.initialVelocity + 2) < 0.001)
        let natural = sqrt(still.stiffness / still.mass)
        #expect(SwipeExit.springHome(from: from, velocity: -100_000).initialVelocity == natural)
    }
}
