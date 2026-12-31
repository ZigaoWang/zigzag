import CoreGraphics
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// The mini player's arithmetic and its rules: which video follows you out of a tab, the card's size and corner, how
/// the page is placed in it, and what happens as you move between tabs.
struct MiniPlayerTests {
    private let viewport = CGSize(width: 1280, height: 800)

    /// Started by you unless `user` is false, with a sound track.
    private func video(_ index: Int, _ rect: CGRect, playing: Bool = true, muted: Bool = false, user: Bool = true) -> PageVideo {
        PageVideo(index: index, rect: rect, natural: CGSize(width: 1920, height: 1080), isPlaying: playing, isMuted: muted, isStartedByUser: user, hasAudio: true)
    }

    // MARK: Choosing the video

    @Test func thePlayingVideoIsChosenOverAPausedOne() {
        let paused = video(0, CGRect(x: 0, y: 0, width: 960, height: 540), playing: false)
        let playing = video(1, CGRect(x: 0, y: 600, width: 320, height: 180))
        #expect(MiniPlayerLayout.choose([paused, playing], viewport: viewport)?.index == 1)
    }

    /// In a short-video feed the card follows the next video once its own stops, and stays on a paused one when nothing else plays.
    @Test func theCardMovesOnToAFeedsNextVideo() {
        let r = CGRect(x: 0, y: 0, width: 640, height: 360)
        let shown = video(0, r, playing: false), next = video(1, r, playing: true)
        #expect(!MiniPlayerLayout.keeps(shown, whilePlaying: next))
        #expect(MiniPlayerLayout.keeps(shown, whilePlaying: nil))
        #expect(MiniPlayerLayout.keeps(video(0, r, playing: true), whilePlaying: next))
    }

    @Test func nothingIsChosenWhenNothingPlays() {
        let ended = PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 640, height: 360), natural: CGSize(width: 640, height: 360),
                              isPlaying: true, hasEnded: true)
        #expect(MiniPlayerLayout.choose([video(1, CGRect(x: 0, y: 0, width: 640, height: 360), playing: false), ended], viewport: viewport) == nil)
    }

    @Test func theLargestVisibleOneWins() {
        let small = video(0, CGRect(x: 0, y: 0, width: 320, height: 180))
        let big = video(1, CGRect(x: 0, y: 200, width: 960, height: 540))
        // Bigger still, but scrolled almost out of sight.
        let offscreen = video(2, CGRect(x: 0, y: 780, width: 1280, height: 720))
        #expect(MiniPlayerLayout.choose([small, big, offscreen], viewport: viewport)?.index == 1)
    }

    @Test func oneYouCanHearComesFirst() {
        // Once the card shows a page, it goes on with a silent video you started, but one you can hear first.
        var silentBig = video(0, CGRect(x: 0, y: 0, width: 960, height: 540), muted: true)
        silentBig.isStartedByUser = true
        let audible = video(1, CGRect(x: 0, y: 560, width: 320, height: 180), user: false)
        #expect(MiniPlayerLayout.choose([silentBig, audible], viewport: viewport, by: MiniPlayerLayout.carriesOn)?.index == 1)
    }

    @Test func aPagesMovingBackgroundAndThumbnailsNeverFollow() {
        var background = video(0, CGRect(x: 0, y: 0, width: 1280, height: 720), muted: true)
        background.loops = true
        var autoplaying = video(1, CGRect(x: 0, y: 0, width: 1280, height: 720), muted: true)
        autoplaying.autoplays = true
        let thumbnail = video(2, CGRect(x: 0, y: 0, width: 100, height: 56))
        #expect(MiniPlayerLayout.choose([background, autoplaying, thumbnail], viewport: viewport) == nil)
        // Controls showing don't make a muted autoplay one you're watching.
        background.hasControls = true
        #expect(!MiniPlayerLayout.follows(background, in: viewport))
    }

    // MARK: Which video follows you out (#156, #582)

    private func page(_ videos: PageVideo...) -> [(viewport: CGSize, videos: [PageVideo])] { [(viewport, videos)] }
    private func follows(_ videos: PageVideo..., now: Date = Date()) -> Int? {
        MiniPlayerLayout.followed(in: [(viewport, videos)], leavingPage: false, presentingItself: false, now: now)?.video.index
    }

    /// A feed's muted autoplay never follows, even one you pressed play on or one the page made silent.
    @Test func aMutedAutoplayFeedNeverFollows() {
        let feed = (0..<3).map { i in
            PageVideo(index: i, rect: CGRect(x: 380, y: CGFloat(i) * 420 - 100, width: 516, height: 290), natural: CGSize(width: 1280, height: 720),
                      isPlaying: true, isMuted: true, autoplays: true)
        }
        #expect(MiniPlayerLayout.followed(in: [(viewport, feed)], leavingPage: false, presentingItself: false) == nil)
        var pressed = feed[1]
        pressed.isStartedByUser = true
        #expect(follows(pressed) == nil)
    }

    /// A shop's product video playing with its sound on by itself, small beside the product's pictures: never.
    @Test func aSmallProductVideoNeverFollows() {
        let now = Date()
        let product = PageVideo(index: 0, rect: CGRect(x: 120, y: 160, width: 300, height: 170), natural: CGSize(width: 1280, height: 720),
                                isPlaying: true, autoplays: true, hasAudio: true, heardSince: now.addingTimeInterval(-60), duration: 45)
        #expect(follows(product, now: now) == nil)
        // Pressed play on it yourself, still too small to be what you're watching.
        var pressed = product
        pressed.isStartedByUser = true
        #expect(follows(pressed, now: now) == nil)
        // As big as a player, with sound you can hear: it follows.
        var big = product
        big.rect = CGRect(x: 120, y: 160, width: 420, height: 420)
        #expect(follows(big, now: now) == 0)
        // The same with no sound track, left unmuted and looping (#582): never.
        big.hasAudio = false
        big.loops = true
        #expect(follows(big, now: now) == nil)
    }

    /// A page's own moving picture, unmuted but with no sound track (a hero video, a clip shown as a GIF): never,
    /// however big, however long it has played and even pressed.
    @Test func aSilentUnmutedLoopNeverFollows() {
        let now = Date()
        var hero = PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 1280, height: 720), natural: CGSize(width: 1920, height: 1080),
                             isPlaying: true, loops: true, autoplays: true, heardSince: now.addingTimeInterval(-120), duration: 12)
        #expect(!hero.isMuted && follows(hero, now: now) == nil)
        hero.isStartedByUser = true
        #expect(follows(hero, now: now) == nil)
        hero.hasAudio = true
        #expect(follows(hero, now: now) == 0)
    }

    /// A video you started, with its sound on, big enough and in view: it follows at once.
    @Test func aVideoYouStartedFollows() {
        let yours = video(0, CGRect(x: 0, y: 0, width: 960, height: 540))
        #expect(follows(yours) == 0)
        // Muted, it doesn't.
        var muted = yours
        muted.isMuted = true
        #expect(follows(muted) == nil)
        // Scrolled on past it to the comments: more than half out of view, it stays.
        let below = video(0, CGRect(x: 0, y: -300, width: 960, height: 540))
        #expect(follows(below) == nil)
        let half = video(0, CGRect(x: 0, y: -200, width: 960, height: 540))
        #expect(follows(half) == 0)
    }

    /// One the page started with its sound on (YouTube from a link, a thumbnail or the video before it, Bilibili): it
    /// follows the first time you leave, just started or not, short, long or live (#711).
    @Test func aVideoThePageStartedFollows() {
        let now = Date()
        var watch = video(0, CGRect(x: 0, y: 0, width: 854, height: 480), user: false)
        watch.duration = 600
        watch.heardSince = now.addingTimeInterval(-3)
        #expect(follows(watch, now: now) == 0)
        watch.heardSince = now.addingTimeInterval(-15)
        #expect(follows(watch, now: now) == 0)
        // Thirty seconds long.
        watch.duration = 30
        #expect(follows(watch, now: now) == 0)
        // Live.
        watch.duration = nil
        #expect(follows(watch, now: now) == 0)
        // Said to play before it was said to be heard.
        watch.heardSince = nil
        #expect(follows(watch, now: now) == 0)
        // Paused, muted, or scrolled more than half out of view: it stays.
        var paused = watch
        paused.isPlaying = false
        #expect(follows(paused, now: now) == nil)
        var muted = watch
        muted.isMuted = true
        #expect(follows(muted, now: now) == nil)
        var below = watch
        below.rect.origin.y = -300
        #expect(follows(below, now: now) == nil)
    }

    /// Leaving Zigzag keeps its own rule: one you started, or a long or live one heard a while.
    @Test func leavingZigzagTakesOnlyAWatchedVideo() {
        let now = Date()
        func leaves(_ video: PageVideo) -> Bool {
            MiniPlayerLayout.followed(in: [(viewport, [video])], leavingPage: false, presentingItself: false, anywhere: true, now: now) != nil
        }
        var watch = video(0, CGRect(x: 0, y: 0, width: 854, height: 480), user: false)
        watch.duration = 600
        watch.heardSince = now.addingTimeInterval(-3)
        #expect(!leaves(watch))
        watch.heardSince = now.addingTimeInterval(-MiniPlayerLayout.heardLong)
        #expect(leaves(watch))
        // Never said to be heard: it stays.
        var unheard = watch
        unheard.heardSince = nil
        #expect(!leaves(unheard))
        watch.duration = 30
        #expect(!leaves(watch))
        watch.isStartedByUser = true
        #expect(leaves(watch))
    }

    @Test func aHomepagesHoverPreviewNeverFollows() {
        // A card's preview, playing under the pointer as you click through to the video's own page.
        var preview = video(0, CGRect(x: 300, y: 200, width: 290, height: 163), muted: true, user: false)
        preview.isInLink = true
        #expect(follows(preview) == nil)
        // With its sound on, or turned on by you: still a preview in a link.
        preview.isMuted = false
        preview.isStartedByUser = true
        #expect(follows(preview) == nil)
        // A muted autoplay beside a video you started: yours follows, however much bigger the other is.
        let mine = video(1, CGRect(x: 0, y: 580, width: 320, height: 180))
        let other = video(2, CGRect(x: 0, y: 0, width: 960, height: 540), muted: true, user: false)
        #expect(follows(mine, other) == 1)
    }

    @Test func nothingFollowsAPageOnItsWayOut() {
        let audible = video(0, CGRect(x: 0, y: 0, width: 960, height: 540))
        #expect(MiniPlayerLayout.followed(in: page(audible), leavingPage: true, presentingItself: false) == nil)
        // Floating or filling the screen with it itself: the page's own player has it.
        #expect(MiniPlayerLayout.followed(in: page(audible), leavingPage: false, presentingItself: true) == nil)
    }

    @Test func theBestOfAllFramesFollows() {
        let ad = video(0, CGRect(x: 0, y: 0, width: 300, height: 250), muted: true)
        let player = video(0, CGRect(x: 0, y: 0, width: 640, height: 360))
        let frames: [(viewport: CGSize, videos: [PageVideo])] = [(viewport, [ad]), (CGSize(width: 640, height: 360), [player])]
        let found = MiniPlayerLayout.followed(in: frames, leavingPage: false, presentingItself: false)
        #expect(found?.frame == 1)
        #expect(found?.video == player)
        #expect(MiniPlayerLayout.followed(in: [], leavingPage: false, presentingItself: false) == nil)
    }

    @Test func readsWhatThePageSays() {
        let parsed = PageVideo(["i": 2, "x": 10, "y": 20.5, "w": 640, "h": 360, "vw": 1280, "vh": 720, "playing": true, "ended": false,
                                "muted": false, "loop": false, "autoplay": true, "controls": false, "user": true, "link": true, "fit": "cover",
                                "t": 12.5, "d": -1, "a": 1_700_000_000_000, "au": true] as [String: Any])
        #expect(parsed?.index == 2)
        #expect(parsed?.rect == CGRect(x: 10, y: 20.5, width: 640, height: 360))
        #expect(parsed?.fit == "cover")
        #expect(parsed?.isStartedByUser == true)
        #expect(parsed?.isInLink == true)
        #expect(parsed?.hasAudio == true)
        #expect(parsed?.duration == nil)
        #expect(parsed?.heardSince == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(PageVideo(["x": 1]) == nil)
    }

    // MARK: The picture inside its element

    @Test func aLetterboxedPictureIsFoundInsideItsElement() {
        // A 16:9 picture in a square element: bars above and below.
        let v = PageVideo(index: 0, rect: CGRect(x: 100, y: 100, width: 400, height: 400), natural: CGSize(width: 1600, height: 900), isPlaying: true)
        #expect(MiniPlayerLayout.pictureRect(of: v) == CGRect(x: 100, y: 187.5, width: 400, height: 225))
        var cover = v
        cover.fit = "cover"
        #expect(MiniPlayerLayout.pictureRect(of: cover) == v.rect)
    }

    // MARK: The card

    @Test func theCardIsAThirdOfThePageWithinItsLimits() {
        #expect(MiniPlayerLayout.cardSize(aspect: 16 / 9, in: CGSize(width: 1040, height: 805)) == CGSize(width: 333, height: 187))
        // A big window: no wider than 480.
        #expect(MiniPlayerLayout.cardSize(aspect: 16 / 9, in: CGSize(width: 2400, height: 1400)).width == 480)
        // A small one: no narrower than 240.
        #expect(MiniPlayerLayout.cardSize(aspect: 16 / 9, in: CGSize(width: 500, height: 600)).width == 240)
    }

    @Test func aTallVideoIsKeptToHalfThePageHeight() {
        let size = MiniPlayerLayout.cardSize(aspect: 9 / 16, in: CGSize(width: 1040, height: 600))
        #expect(size.height == 300)
        #expect(size.width == round(300 * 9 / 16))
    }

    @Test func theCardNeverOutgrowsATinyPage() {
        let size = MiniPlayerLayout.cardSize(aspect: 16 / 9, in: CGSize(width: 200, height: 400))
        #expect(size.width <= 200 - MiniPlayerLayout.margin * 2)
    }

    @Test func thePictureFillsTheCard() {
        let picture = CGRect(x: 40, y: 120, width: 720, height: 405)
        let card = CGSize(width: 360, height: 202.5)
        let placement = MiniPlayerLayout.placement(showing: picture, in: card)
        #expect(placement.scale == 0.5)
        #expect(placement.visible(in: card) == picture)
    }

    @Test func aPictureOfAnotherShapeIsCroppedEvenly() {
        // A 2:1 picture in a 16:9 card: the scale fills the card's height, the sides are cut alike.
        let picture = CGRect(x: 0, y: 0, width: 800, height: 400)
        let card = CGSize(width: 320, height: 180)
        let seen = MiniPlayerLayout.placement(showing: picture, in: card).visible(in: card)
        #expect(abs(seen.height - 400) < 0.001)
        #expect(abs(seen.midX - picture.midX) < 0.001)
        #expect(abs(seen.minX - (800 - seen.width) / 2) < 0.001)
    }

    @Test func aFramesVideosArePlacedByItsSize() {
        let frames: [(rect: CGRect, host: String, path: String)] = [(CGRect(x: 0, y: 0, width: 300, height: 250), "ads.example", "/ad"),
                                                                    (CGRect(x: 40, y: 300, width: 640, height: 360), "www.youtube.com", "/embed/a")]
        #expect(MiniPlayerLayout.frameOrigin(viewport: CGSize(width: 640, height: 360), host: "www.youtube.com", among: frames) == CGPoint(x: 40, y: 300))
        // Two of the same size: the one from the frame's own site.
        let twins = frames + [(CGRect(x: 40, y: 900, width: 640, height: 360), "player.vimeo.com", "/video/1")]
        #expect(MiniPlayerLayout.frameOrigin(viewport: CGSize(width: 640, height: 360), host: "player.vimeo.com", among: twins) == CGPoint(x: 40, y: 900))
        #expect(MiniPlayerLayout.frameOrigin(viewport: CGSize(width: 500, height: 500), host: "x", among: frames) == nil)
    }

    /// A page of video solutions, each its own player from one site and the same size (savemyexams.com): the card
    /// shows the one playing, found by its address, not the first player on the page (#582).
    @Test func aFrameAmongSameSizedPlayersIsFoundByItsAddress() {
        let size = CGSize(width: 640, height: 360)
        let players: [(rect: CGRect, host: String, path: String)] = (0..<3).map { i in
            (CGRect(origin: CGPoint(x: 40, y: 100 + CGFloat(i) * 500), size: size), "player.vimeo.com", "/video/\(100 + i)")
        }
        #expect(MiniPlayerLayout.frameOrigin(viewport: size, host: "player.vimeo.com", path: "/video/102", among: players) == CGPoint(x: 40, y: 1100))
        #expect(MiniPlayerLayout.frameOrigin(viewport: size, host: "player.vimeo.com", path: "/video/9", among: players) == CGPoint(x: 40, y: 100))
    }

    /// A protected video, or one in a frame the page doesn't show where it can be found, can't be shown in the card:
    /// it shows the site's name over a calm dark card instead of a black picture (#582).
    @Test func aPictureTheCardCantShowIsKnown() {
        var video = PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 640, height: 360), natural: CGSize(width: 1280, height: 720), isPlaying: true)
        #expect(MiniPlayerLayout.showsPicture(video, inFrame: false, frameFound: false))
        #expect(MiniPlayerLayout.showsPicture(video, inFrame: true, frameFound: true))
        #expect(!MiniPlayerLayout.showsPicture(video, inFrame: true, frameFound: false))
        video.isProtected = true
        #expect(!MiniPlayerLayout.showsPicture(video, inFrame: false, frameFound: false))
        #expect(PageVideo(["i": 0, "drm": true] as [String: Any])?.isProtected == true)
    }

    // MARK: Corners

    @Test func theCardSitsInItsCornerAMarginIn() {
        let area = CGRect(x: 240, y: 0, width: 1040, height: 805)
        let size = CGSize(width: 333, height: 187)
        #expect(MiniPlayerLayout.frame(at: .bottomRight, size: size, in: area) == CGRect(x: 935, y: 606, width: 333, height: 187))
        #expect(MiniPlayerLayout.frame(at: .topLeft, size: size, in: area) == CGRect(x: 252, y: 12, width: 333, height: 187))
    }

    @Test func theNearestCornerIsFoundFromAnywhere() {
        let area = CGRect(x: 240, y: 0, width: 1040, height: 805)
        #expect(MiniPlayerLayout.nearestCorner(to: CGPoint(x: 300, y: 100), in: area) == .topLeft)
        #expect(MiniPlayerLayout.nearestCorner(to: CGPoint(x: 1200, y: 100), in: area) == .topRight)
        #expect(MiniPlayerLayout.nearestCorner(to: CGPoint(x: 300, y: 700), in: area) == .bottomLeft)
        #expect(MiniPlayerLayout.nearestCorner(to: CGPoint(x: 1200, y: 700), in: area) == .bottomRight)
        #expect(MiniPlayerLayout.nearestCorner(to: CGPoint(x: 5000, y: -300), in: area) == .topRight)
    }

    // MARK: Moving it anywhere

    /// A 1280 by 805 screen's usable part, its edges `edgeInset` in: the card floats anywhere on it (#172).
    private let window = MiniPlayerLayout.movableArea(onScreen: CGRect(x: 0, y: 0, width: 1280, height: 805))
    private let card = CGSize(width: 333, height: 187)

    @Test func itGoesAnywhereInTheWindowOverTheSidebarToo() {
        #expect(window == CGRect(x: 4, y: 4, width: 1272, height: 797))
        // Over the sidebar, in the middle of nowhere: it stays where it was let go.
        let there = CGRect(x: 60, y: 300, width: 333, height: 187)
        #expect(MiniPlayerLayout.dropped(there, in: window) == there)
    }

    @Test func itNeverLeavesTheWindow() {
        let out = CGRect(x: -200, y: 900, width: 333, height: 187)
        let clamped = MiniPlayerLayout.clamp(out, in: window)
        #expect(clamped == CGRect(x: 4, y: 805 - 4 - 187, width: 333, height: 187))
        #expect(window.contains(MiniPlayerLayout.dropped(out, in: window)))
    }

    @Test func letGoNearAnEdgeItStaysWhereItWasLetGo() {
        // Near an edge or a corner, it doesn't jump onto it: it rests exactly where it was let go.
        let near = CGRect(x: 15, y: 300, width: 333, height: 187)
        #expect(MiniPlayerLayout.dropped(near, in: window) == near)
        let corner = CGRect(x: 1280 - 333 - 20, y: 805 - 187 - 5, width: 333, height: 187)
        #expect(MiniPlayerLayout.dropped(corner, in: window) == corner)
    }

    @Test func aPressNearItsEdgesResizes() {
        let size = CGSize(width: 333, height: 187)
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 6, y: 90), in: size) == [.left])
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 327, y: 90), in: size) == [.right])
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 10, y: 10), in: size) == [.top, .left])
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 160, y: 90), in: size).isEmpty)
    }

    @Test func itKeepsToItsCornerAsTheWindowResizes() {
        let dropped = CGRect(x: 900, y: 580, width: 333, height: 187)
        let anchor = MiniPlayerLayout.anchor(of: dropped, in: window)
        #expect(anchor.corner == .bottomRight)
        #expect(MiniPlayerLayout.frame(for: anchor, size: card, in: window) == dropped)
        // A smaller window: the same distance from the bottom right.
        let smaller = MiniPlayerLayout.movableArea(onScreen: CGRect(x: 0, y: 0, width: 1000, height: 700))
        let moved = MiniPlayerLayout.frame(for: anchor, size: card, in: smaller)
        #expect(1000 - moved.maxX == 1280 - dropped.maxX)
        #expect(700 - moved.maxY == 805 - dropped.maxY)
        // Too small for that distance: still wholly inside.
        let tiny = MiniPlayerLayout.movableArea(onScreen: CGRect(x: 0, y: 0, width: 400, height: 260))
        #expect(tiny.contains(MiniPlayerLayout.frame(for: MiniPlayerLayout.Anchor(corner: .topLeft, offset: CGSize(width: 300, height: 300)), size: card, in: tiny)))
    }

    @Test func itsPlaceIsKeptAsText() {
        let anchor = MiniPlayerLayout.Anchor(corner: .bottomLeft, offset: CGSize(width: 51, height: 258))
        #expect(MiniPlayerLayout.Anchor(stored: anchor.stored) == anchor)
        #expect(MiniPlayerLayout.Anchor(stored: "middle 1 2") == nil)
        #expect(MiniPlayerLayout.Anchor(stored: "topLeft x 2") == nil)
    }

    @Test func screenCoordinatesTurnOverAndBack() {
        // The Mac's screen coordinates run up from the main screen's bottom; the card's arithmetic runs down from its top.
        let cocoa = CGRect(x: 100, y: 50, width: 320, height: 180)
        let down = MiniPlayerLayout.flipped(cocoa, mainScreenHeight: 900)
        #expect(down == CGRect(x: 100, y: 900 - 50 - 180, width: 320, height: 180))
        #expect(MiniPlayerLayout.flipped(down, mainScreenHeight: 900) == cocoa)
        // A screen above the main one is above its top: negative.
        #expect(MiniPlayerLayout.flipped(CGRect(x: 0, y: 900, width: 1440, height: 900), mainScreenHeight: 900).minY == -900)
    }

    // MARK: Snapping to a corner

    /// A browser window on that screen, and its page area beside a 240-point sidebar.
    private let browser = CGRect(x: 0, y: 0, width: 1280, height: 805)
    private let pageArea = CGRect(x: 240, y: 4, width: 1036, height: 797)

    @Test func letGoItGlidesIntoThePagesNearestCorner() {
        // Let go a little up and left of the bottom right: into that corner, a margin in.
        let there = CGRect(x: 800, y: 500, width: 333, height: 187)
        let (frame, place) = MiniPlayerLayout.rest(there, free: false, page: pageArea, window: browser, in: window)
        #expect(place == .corner(.bottomRight))
        #expect(frame == CGRect(x: 1276 - 12 - 333, y: 801 - 12 - 187, width: 333, height: 187))
        // Over the sidebar at the top: the page's top left, not the sidebar's.
        let sidebar = MiniPlayerLayout.rest(CGRect(x: 10, y: 60, width: 333, height: 187), free: false, page: pageArea, window: browser, in: window)
        #expect(sidebar.place == .corner(.topLeft))
        #expect(sidebar.frame.origin == CGPoint(x: 252, y: 16))
    }

    @Test func letGoOutsideTheWindowItGlidesIntoTheScreensCorner() {
        // A 2560 by 1415 screen's usable part, the window in its top left: let go off the window, toward the bottom right.
        let screen = MiniPlayerLayout.movableArea(onScreen: CGRect(x: 0, y: 25, width: 2560, height: 1415))
        let there = CGRect(x: 1900, y: 1000, width: 333, height: 187)
        let (frame, place) = MiniPlayerLayout.rest(there, free: false, page: pageArea, window: browser, in: screen)
        #expect(place == .screen(.bottomRight))
        // A margin in from the screen's usable edges, as the Mac's Picture in Picture rests.
        #expect(frame == CGRect(x: 2560 - 12 - 333, y: 25 + 1415 - 12 - 187, width: 333, height: 187))
        // With no window on screen (put away in the Dock), anywhere is the screen's.
        #expect(MiniPlayerLayout.rest(CGRect(x: 800, y: 500, width: 333, height: 187), free: false, page: pageArea, window: nil, in: screen).place == .screen(.topLeft))
        // The screen's corner stays the screen's whatever the window does.
        #expect(MiniPlayerLayout.frame(for: .screen(.topLeft), size: card, page: pageArea, in: screen).origin == CGPoint(x: 12, y: 37))
    }

    @Test func letGoWithCommandItStaysWhereItWas() {
        let there = CGRect(x: 600, y: 300, width: 333, height: 187)
        let (frame, place) = MiniPlayerLayout.rest(there, free: true, page: pageArea, window: browser, in: window)
        #expect(frame == there)
        #expect(place == .free(MiniPlayerLayout.anchor(of: there, in: window)))
    }

    @Test func aCornerKeepsToThePageAsTheWindowChanges() {
        let size = CGSize(width: 333, height: 187)
        let frame = MiniPlayerLayout.frame(for: .corner(.bottomLeft), size: size, page: pageArea, in: window)
        #expect(frame.origin == CGPoint(x: 252, y: 801 - 12 - 187))
        // The sidebar hidden: the page is the whole window, and the card goes with its corner.
        let whole = MiniPlayerLayout.frame(for: .corner(.bottomLeft), size: size, page: window, in: window)
        #expect(whole.minX == 16)
    }

    @Test func aCardOverTheRevealedSidebarMovesClear() {
        // A sidebar at the left edge: a card covering it moves just past its inner side, a margin away.
        let left = CGRect(x: 16, y: 12, width: 240, height: 777)
        let overLeft = CGRect(x: 100, y: 400, width: 333, height: 187)
        let movedLeft = MiniPlayerLayout.clearOfSidebar(overLeft, sidebar: left, onRight: false, in: window)
        #expect(movedLeft == CGRect(x: left.maxX + MiniPlayerLayout.margin, y: overLeft.minY, width: 333, height: 187))
        #expect(MiniPlayerLayout.clearOfSidebar(movedLeft, sidebar: left, onRight: false, in: window) == movedLeft)
        // On the right, it moves left of the sidebar.
        let right = CGRect(x: 1024, y: 12, width: 240, height: 777)
        let overRight = CGRect(x: 900, y: 400, width: 333, height: 187)
        let movedRight = MiniPlayerLayout.clearOfSidebar(overRight, sidebar: right, onRight: true, in: window)
        #expect(movedRight == CGRect(x: right.minX - MiniPlayerLayout.margin - 333, y: overRight.minY, width: 333, height: 187))
        // A card the shorter floating sidebar doesn't cover stays where it is, and so does a card away from it.
        let short = CGRect(x: 16, y: 200, width: 240, height: 380)
        let below = CGRect(x: 100, y: 590, width: 333, height: 187)
        #expect(MiniPlayerLayout.clearOfSidebar(below, sidebar: short, onRight: false, in: window) == below)
        let away = CGRect(x: 700, y: 400, width: 333, height: 187)
        #expect(MiniPlayerLayout.clearOfSidebar(away, sidebar: left, onRight: false, in: window) == away)
    }

    @Test func aCardAtTheScreenEdgeMovesAboveAShorterSidebar() {
        // Too narrow to clear the sidebar to its inner side: the card goes above (or below) the shorter sidebar,
        // whichever is nearer its old place.
        let narrow = CGRect(x: 0, y: 0, width: 520, height: 800)
        let short = CGRect(x: 16, y: 240, width: 240, height: 320)
        let over = CGRect(x: 120, y: 300, width: 333, height: 187)
        let moved = MiniPlayerLayout.clearOfSidebar(over, sidebar: short, onRight: false, in: narrow)
        #expect(moved == CGRect(x: 120, y: short.minY - MiniPlayerLayout.margin - 187, width: 333, height: 187))
        #expect(narrow.contains(moved))
        #expect(moved.height == over.height && moved.width == over.width)
    }

    @Test func aCardThatCannotClearStaysOnScreen() {
        let narrow = CGRect(x: 0, y: 0, width: 400, height: 400)
        let fullHeight = CGRect(x: 16, y: 12, width: 240, height: 376)
        let over = CGRect(x: 100, y: 100, width: 333, height: 187)
        let moved = MiniPlayerLayout.clearOfSidebar(over, sidebar: fullHeight, onRight: false, in: narrow)
        #expect(narrow.contains(moved))
        #expect(moved.size == over.size)
    }

    @Test func itsRestingPlaceIsKeptAsText() {
        #expect(MiniPlayerLayout.Place(stored: MiniPlayerLayout.Place.corner(.topRight).stored) == .corner(.topRight))
        #expect(MiniPlayerLayout.Place.screen(.bottomLeft).stored == "screen bottomLeft")
        #expect(MiniPlayerLayout.Place(stored: "screen bottomLeft") == .screen(.bottomLeft))
        #expect(MiniPlayerLayout.Place(stored: "screen middle") == nil)
        let anchor = MiniPlayerLayout.Anchor(corner: .bottomLeft, offset: CGSize(width: 51, height: 258))
        #expect(MiniPlayerLayout.Place(stored: MiniPlayerLayout.Place.free(anchor).stored) == .free(anchor))
        // A place saved before the card snapped stays where it was.
        #expect(MiniPlayerLayout.Place(stored: "bottomRight 8 8") == .free(MiniPlayerLayout.Anchor(corner: .bottomRight, offset: CGSize(width: 8, height: 8))))
        #expect(MiniPlayerLayout.Place(stored: "middle") == nil)
    }

    // MARK: Resizing

    @Test func aSizeYouChoseKeepsForAnyShape() {
        let area = window.size
        #expect(MiniPlayerLayout.cardSize(aspect: 16 / 9, extent: 400, in: area) == CGSize(width: 400, height: 225))
        // A tall video: the same longer side, standing up.
        #expect(MiniPlayerLayout.cardSize(aspect: 9 / 16, extent: 400, in: area) == CGSize(width: 225, height: 400))
        // Never smaller than its controls need, nor more than most of the window.
        #expect(MiniPlayerLayout.cardSize(aspect: 16 / 9, extent: 50, in: area).width == MiniPlayerLayout.smallestCard.width)
        let huge = MiniPlayerLayout.cardSize(aspect: 16 / 9, extent: 5000, in: area)
        #expect(huge.width <= area.width * MiniPlayerLayout.largestShare)
        #expect(huge.height <= area.height * MiniPlayerLayout.largestShare)
    }

    @Test func itsEdgesAndCornersTakeHold() {
        let size = CGSize(width: 320, height: 180)
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 2, y: 90), in: size) == .left)
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 318, y: 90), in: size) == .right)
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 160, y: 1), in: size) == .top)
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 160, y: 178), in: size) == .bottom)
        // A corner reaches a little further in than an edge.
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 9, y: 9), in: size) == [.left, .top])
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 312, y: 172), in: size) == [.right, .bottom])
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: 160, y: 90), in: size).isEmpty)
        #expect(MiniPlayerLayout.edges(at: CGPoint(x: -3, y: 90), in: size).isEmpty)
    }

    @Test func draggingACornerKeepsTheShapeAndTheOppositeCorner() {
        let card = CGRect(x: 931, y: 602, width: 320, height: 180)
        let bigger = MiniPlayerLayout.resized(card, from: [.left, .top], by: CGSize(width: -160, height: -10), in: window)
        #expect(bigger.maxX == card.maxX)
        #expect(bigger.maxY == card.maxY)
        #expect(bigger.width == 480)
        #expect(bigger.height == 270)
        // The other way: down to the smallest, no further.
        let smaller = MiniPlayerLayout.resized(card, from: [.left, .top], by: CGSize(width: 400, height: 400), in: window)
        #expect(smaller.width == MiniPlayerLayout.smallestCard.width)
        #expect(smaller.maxX == card.maxX)
    }

    @Test func draggingAnEdgeKeepsTheCardInItsCorner() {
        let card = CGRect(x: 931, y: 602, width: 320, height: 180)
        // The left edge out: the right stays, and the bottom, the side nearer the window's edge.
        let wider = MiniPlayerLayout.resized(card, from: .left, by: CGSize(width: -80, height: 0), in: window)
        #expect(wider == CGRect(x: 851, y: 557, width: 400, height: 225))
        // The top edge up: height leads.
        let taller = MiniPlayerLayout.resized(card, from: .top, by: CGSize(width: 0, height: -45), in: window)
        #expect(taller == CGRect(x: 851, y: 557, width: 400, height: 225))
    }

    @Test func itNeverGrowsOutOfTheWindow() {
        let card = CGRect(x: 931, y: 602, width: 320, height: 180)
        // The bottom right corner pulled far out: only as far as the window goes.
        let pulled = MiniPlayerLayout.resized(card, from: [.right, .bottom], by: CGSize(width: 900, height: 900), in: window)
        #expect(window.contains(pulled))
        #expect(pulled.minX == card.minX)
        #expect(pulled.minY == card.minY)
        #expect(abs(pulled.width / pulled.height - 16 / 9) < 0.02)
    }

    // MARK: Minimized

    @Test func minimizingHidesItAndTheVideoPlaysOn() {
        var model = MiniPlayerModel()
        // Nothing showing: nothing to minimize.
        #expect(model.minimize() == [])
        _ = model.switched(shown: [b], playing: a)
        // The card goes; nothing is paused.
        #expect(model.minimize() == [.hide(a)])
        #expect(model.tab == nil)
        #expect(model.minimize() == [])
    }

    @Test func aMinimizedVideoComesBackOnlyWhenYouLeaveItsTabAgain() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        _ = model.minimize()
        // Moving among other tabs while it plays on out of sight never brings the card back.
        #expect(model.switched(shown: [c], playing: nil) == [])
        #expect(model.switched(shown: [b], playing: nil) == [])
        // Back on its tab, the page simply shows; leaving it again while it plays brings the card.
        #expect(model.switched(shown: [a], playing: nil) == [])
        #expect(model.switched(shown: [b], playing: a) == [.show(a)])
    }

    @Test func anotherVideoAfterAMinimizeTakesTheCardWithoutStoppingIt() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        _ = model.minimize()
        // a is no longer the player's: leaving b playing shows b, and a, hidden, isn't paused by it.
        #expect(model.switched(shown: [c], playing: b) == [.show(b)])
    }

    @Test func backToTheTabInAnotherSpaceEndsIt() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        // Selecting it (switching spaces first) shows it alone: the player lets it go, nothing paused.
        #expect(model.switched(shown: [a], playing: nil) == [.end(a)])
        #expect(model.tab == nil)
    }

    // MARK: Kept in the window

    @Test func aPageYouLeavePlayingSoundStaysInTheWindow() {
        // Out of the window, WebKit won't load or start a playlist's next song (#199).
        #expect(MiniPlayerLayout.keepsInWindow(playingSound: true, followed: false, inFullScreen: false))
        // A quiet page goes as ever; the mini player's card and a video's full screen hold the page themselves.
        #expect(!MiniPlayerLayout.keepsInWindow(playingSound: false, followed: false, inFullScreen: false))
        #expect(!MiniPlayerLayout.keepsInWindow(playingSound: true, followed: true, inFullScreen: false))
        #expect(!MiniPlayerLayout.keepsInWindow(playingSound: true, followed: false, inFullScreen: true))
    }

    @Test func aPagePlayingSoundStaysOnScreenInACoveredWindow() {
        // Covered, WebKit counts the page as hidden and won't start a playlist's next song (#199).
        #expect(MiniPlayerLayout.ignoresCover(playingSound: true, showingVideo: false, quiet: nil))
        // Between two songs it's still counted as on screen.
        #expect(MiniPlayerLayout.ignoresCover(playingSound: false, showingVideo: false, quiet: 5))
        // Quiet for a while, or never played: a covered window hides it again, as ever.
        #expect(!MiniPlayerLayout.ignoresCover(playingSound: false, showingVideo: false, quiet: MiniPlayerLayout.nextItemWait))
        #expect(!MiniPlayerLayout.ignoresCover(playingSound: false, showingVideo: false, quiet: nil))
    }

    @Test func aCoveredWindowStillHidesAPlayingVideo() {
        // A covered video would keep drawing every frame, so it's hidden as before #199.
        #expect(!MiniPlayerLayout.ignoresCover(playingSound: true, showingVideo: true, quiet: nil))
        #expect(!MiniPlayerLayout.ignoresCover(playingSound: false, showingVideo: true, quiet: 5))
    }

    @Test func aPlaylistHasTimeForItsNextSong() {
        // YouTube Music took up to 8 seconds from the end of one song to the start of the next.
        #expect(MiniPlayerLayout.nextItemWait >= 20)
        // Not kept for good: a page paused for a while leaves the window again.
        #expect(MiniPlayerLayout.nextItemWait <= 120)
    }

    // MARK: Moving between tabs

    private let a = UUID(), b = UUID(), c = UUID()

    @Test func leavingAPlayingTabStartsIt() {
        var model = MiniPlayerModel()
        #expect(model.switched(shown: [b], playing: a) == [.show(a)])
        #expect(model.tab == a)
    }

    @Test func leavingAQuietTabDoesNothing() {
        var model = MiniPlayerModel()
        #expect(model.switched(shown: [b], playing: nil) == [])
        #expect(model.tab == nil)
    }

    @Test func comingBackPutsTheVideoBackInItsPage() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        // Nothing stops: the video carries on in the page.
        #expect(model.switched(shown: [a], playing: nil) == [.end(a)])
        #expect(model.tab == nil)
    }

    @Test func anotherPlayingTabReplacesItAndTheOldOneStops() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        #expect(model.switched(shown: [c], playing: b) == [.pause(a), .end(a), .show(b)])
        #expect(model.tab == b)
    }

    @Test func comingBackFromAnotherPlayingTabSwapsThem() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        // Back to a, leaving b playing: a's video goes back in its page, b's takes the card.
        #expect(model.switched(shown: [a], playing: b) == [.end(a), .show(b)])
        #expect(model.tab == b)
    }

    @Test func movingBetweenQuietTabsKeepsIt() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        #expect(model.switched(shown: [c], playing: nil) == [])
        #expect(model.tab == a)
    }

    @Test func splitBesideItsPageEndsIt() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        #expect(model.switched(shown: [b, a], playing: nil) == [.end(a)])
    }

    @Test func aTabStillOnScreenNeverStartsIt() {
        var model = MiniPlayerModel()
        // Into the other half of a split: both pages stay on screen.
        #expect(model.switched(shown: [a, b], playing: a) == [])
    }

    @Test func closingItStopsTheVideo() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        #expect(model.close() == [.pause(a), .end(a)])
        #expect(model.tab == nil)
        #expect(model.close() == [])
    }

    @Test func itsTabClosingEndsItQuietly() {
        var model = MiniPlayerModel()
        _ = model.switched(shown: [b], playing: a)
        #expect(model.lost(c) == [])
        #expect(model.lost(a) == [.end(a)])
        #expect(model.tab == nil)
    }

    @Test func thePagesPreviousAndNextSitOutsideTheSkipsWhileTheyFit() {
        func row(_ width: CGFloat, seekable: Bool = true, tracks: Bool = true) -> MiniPlayerLayout.CenterRow {
            MiniPlayerLayout.centerRow(width: width, side: 44, least: 52, inset: 8, seekable: seekable, tracks: tracks)
        }
        // Without them, the row is as it was.
        #expect(row(400, tracks: false) == .init(skips: true, tracks: false, gap: 72))
        #expect(row(240, tracks: false) == .init(skips: true, tracks: false, gap: 52))
        // With them, five in a row while they fit; on a narrow card the skips give way.
        #expect(row(480) == .init(skips: true, tracks: true, gap: 64))
        #expect(row(400) == .init(skips: true, tracks: true, gap: 56))
        #expect(row(240) == .init(skips: false, tracks: true, gap: 52))
        // A live stream has no skips: previous and next sit beside play.
        #expect(row(400, seekable: false) == .init(skips: false, tracks: true, gap: 72))
    }

    @MainActor @Test func itsButtonsTakeTheSameWashesAsItsSiteName() throws {
        let button = IconButton(symbol: "xmark", size: 28, symbolSize: 13)
        button.isOverMedia = true
        let glyph = try #require(button.inkLayers.first)
        #expect(button.layer?.backgroundColor == nil)
        #expect(button.layer?.cornerRadius == 14)
        button.isHovered = true
        #expect(button.layer?.backgroundColor == Tokens.Color.mediaHover.cgColor)
        // The glyph keeps its shadow on a wash, and the wash has none around it.
        #expect(glyph.shadowOpacity == 0.6 && button.layer?.shadowOpacity == 0)
        button.isPressed = true
        #expect(button.layer?.backgroundColor == Tokens.Color.mediaPressed.cgColor)
        #expect(glyph.shadowOpacity == 0.6 && button.layer?.shadowOpacity == 0)
        button.isPressed = false
        button.isHovered = false
        #expect(glyph.shadowOpacity == 0.6)
        let site = MiniPlayerSiteButton()
        site.isHovered = true
        #expect(site.layer?.backgroundColor == Tokens.Color.mediaHover.cgColor)
        #expect(site.subviews.allSatisfy { $0.layer?.shadowOpacity == 0.6 })
    }

    /// Paused with the pointer away, play is alone on the picture with no dim under it: its shadow is full, and back to
    /// the others' as the controls and their dim come, or as it plays.
    @MainActor @Test func playAloneOnThePictureTakesAFullShadow() throws {
        let card = MiniPlayerView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        let glyph = try #require(card.debugPlayButton.inkLayers.first)
        func video(playing: Bool) -> PageVideo {
            PageVideo(index: 0, rect: CGRect(x: 0, y: 0, width: 640, height: 360), natural: CGSize(width: 1280, height: 720), isPlaying: playing)
        }
        card.update(video(playing: false))
        #expect(glyph.shadowOpacity == 1)
        card.setControls(true, animated: true)
        #expect(glyph.shadowOpacity == 0.6)
        card.setControls(false, animated: true)
        #expect(glyph.shadowOpacity == 1)
        card.update(video(playing: true))
        #expect(glyph.shadowOpacity == 0.6)
    }

    @MainActor @Test func videoReportsReachOnlyWindowsSharingTheCurrentPage() {
        let space = Library.shared.spaces[0].id
        let here = TabManager(spaceID: space)
        let shared = TabManager(spaceID: space, store: here.store)
        let other = TabManager(spaceID: space)
        defer { other.invalidate(); shared.invalidate(); here.invalidate() }

        let tab = here.newTab(url: nil, spaceID: space, select: false)
        let page = tab.ensureWebView()
        other.adopt([Tab(id: tab.id, url: nil, spaceID: space)], in: space)
        #expect(MiniPlayer.reportingTab(for: page, in: here) === tab)
        #expect(MiniPlayer.reportingTab(for: page, in: shared) === tab)
        #expect(MiniPlayer.reportingTab(for: page, in: other) == nil)
        tab.replaceWebViewForTesting()
        #expect(MiniPlayer.reportingTab(for: page, in: here) == nil)

        let bookmark = UUID()
        let pinned = Tab(url: nil, spaceID: space)
        here.adoptBookmarkTab(pinned, bookmarkID: bookmark)
        other.adoptBookmarkTab(Tab(url: nil, spaceID: space), bookmarkID: bookmark)
        let pinnedPage = pinned.ensureWebView()
        #expect(MiniPlayer.reportingTab(for: pinnedPage, in: shared) === pinned)
        #expect(MiniPlayer.reportingTab(for: pinnedPage, in: other) == nil)
        _ = here.detachBookmarkTab(bookmark)
        defer { pinned.close() }
        #expect(MiniPlayer.reportingTab(for: pinnedPage, in: shared) == nil)
    }

    // MARK: Second looks

    /// A second look asks its tab's page only while the tab is open and still shows it; closing the tab or calling
    /// the look off stops it before another ask.
    @MainActor @Test func aSecondLookStopsWithItsPage() {
        let tab = Tab(url: nil, title: "Video", spaceID: Library.shared.spaces[0].id)
        let page = tab.ensureWebView()
        let look = MiniPlayer.SecondLook(tab: tab, page: page)
        #expect(look.goesOn)
        // Another page in its place (a swap): not asked.
        #expect(!MiniPlayer.SecondLook(tab: tab, page: WKWebView(frame: .zero)).goesOn)
        // Called off as its page goes.
        look.cancel()
        #expect(!look.goesOn)
        // Navigation can replace the document without replacing the web view.
        let navigating = MiniPlayer.SecondLook(tab: tab, page: page)
        tab.webView(page, didCommit: nil)
        #expect(!navigating.goesOn)
        // Its tab closed.
        let closing = MiniPlayer.SecondLook(tab: tab, page: page)
        #expect(closing.goesOn)
        tab.close()
        #expect(!closing.goesOn)
    }
}

/// The back arrow's tab lookup (#333).
@MainActor struct MiniPlayerReturnTests {
    private var space: UUID { Library.shared.spaces[0].id }

    @Test func findsTheTabInWhicheverWindowHoldsIt() {
        let here = TabManager(spaceID: space), there = TabManager(spaceID: space)
        defer { here.invalidate(); there.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/video"), title: "Video", spaceID: space)
        here.adopt([tab], in: space)
        let holds: (TabManager, Tab) -> Bool = { $0.tab(with: $1.id) === $1 }
        #expect(MiniPlayer.home(of: tab, here: here, in: [here, there], holds: holds) === here)
        // Moved to the other window: found there.
        _ = there.take(tab, from: here, at: 0)
        #expect(here.tab(with: tab.id) == nil)
        #expect(MiniPlayer.home(of: tab, here: here, in: [here, there], holds: holds) === there)
        // Closed or no tab: not found.
        there.close(tab)
        #expect(MiniPlayer.home(of: tab, here: here, in: [here, there], holds: holds) == nil)
        #expect(MiniPlayer.home(of: nil, here: here, in: [here, there], holds: holds) == nil)
    }
}
