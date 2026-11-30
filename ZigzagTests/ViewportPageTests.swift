import AppKit
import Foundation
import Testing
@testable import Zigzag

/// The page a space shows with no tab open: a `zigzag://` document, so the card shows it the one way it shows any
/// page, and nothing is drawn over a page as a view.
@MainActor
@Suite(.serialized)
struct ViewportPageTests {
    @Test func theBlankPageIsAZigzagPage() {
        #expect(ViewportPage.blank.scheme == HistoryPage.scheme)
        #expect(ViewportPage.blank.host() == "blank")
        #expect(ViewportPage.isBlank(ViewportPage.blank))
        #expect(!ViewportPage.isBlank(URL(string: "zigzag://history")!))
        #expect(!ViewportPage.isBlank(URL(string: "https://example.com/")!))
    }

    @Test func theBlankPageDrawsTheWordmarkItSays() {
        // The page shows the native mark's own drawing, light and dark, cut into a ground or lifted on a picture.
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false)
        #expect(html.contains("zigzag://blank-mark?on=ground&dark=0&scale=2 2x"))
        #expect(html.contains("zigzag://blank-mark?on=ground&dark=1&scale=1 1x"))
        #expect(html.contains("prefers-color-scheme: dark"))
    }

    @Test func theMarkIsTheNativeMarksSize() throws {
        // The page draws over the native mark once it loads, so the two have to be the same pixels to swap unseen.
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false)
        #expect(html.contains(String(format: "width:%.3fpx;height:%.3fpx", EmptySpaceMark.size.width, EmptySpaceMark.size.height)))
        let png = try #require(ViewportPage.markPNG(.ground, dark: false, scale: 2))
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsHigh == Int(EmptySpaceMark.size.height) * 2)
        #expect(ViewportPage.markRequest(in: URL(string: "zigzag://blank-mark?on=picture&dark=1&scale=2")!)! == (.picture, true, 2))
        #expect(ViewportPage.markRequest(in: URL(string: "zigzag://blank-mark?on=glass&dark=0&scale=1")!)! == (.glass, false, 1))
        #expect(ViewportPage.markRequest(in: URL(string: "zigzag://blank-mark?on=ground&dark=0&scale=9")!) == nil)
    }

    @Test func theAddressCarriesTheGroundTheWindowDraws() {
        // A look being edited isn't saved yet, so the page takes the window's ground from its address.
        let id = UUID()
        let url = ViewportPage.blankURL(for: id, isPrivate: false, ground: "11223344,AABBCCDD")
        #expect(ViewportPage.blankRequest(in: url)?.ground?.light == "#11223344")
        #expect(ViewportPage.blankRequest(in: url)?.ground?.dark == "#AABBCCDD")
        let html = ViewportPage.html(for: url) { _ in SpaceInfo(name: "Sky", color: .sky) }
        #expect(html.contains("--ground:#11223344"))
        #expect(html.contains("--ground:#AABBCCDD"))
        // Anything but two colors is ignored, never written into the page.
        let bad = ViewportPage.blankURL(for: id, isPrivate: false, ground: "red;}body{x,11223344")
        #expect(ViewportPage.blankRequest(in: bad)?.ground == nil)
        #expect(ViewportPage.ground(.white).count == 17)
    }

    @Test func onASeeThroughFrameThePageIsClearAndTheMarkTakesThePlainInk() {
        // The card shows the window's glass through the page: no ground of its own, and the mark the sidebar's ink.
        let id = UUID()
        let url = ViewportPage.blankURL(for: id, isPrivate: false, ground: ViewportPage.ground(.clear), glass: true)
        #expect(ViewportPage.blankRequest(in: url)?.glass == true)
        let html = ViewportPage.html(for: url) { _ in nil }
        #expect(html.contains("--ground:#00000000"))
        #expect(html.contains("blank-mark?on=glass&dark=1&scale=2 2x"))
        // A private window never takes it.
        #expect(ViewportPage.blankRequest(in: ViewportPage.blankURL(for: id, isPrivate: true, glass: true))?.glass == false)
        let light = ViewportPage.markPNG(.glass, dark: false, scale: 1)
        #expect(light != nil && light != ViewportPage.markPNG(.ground, dark: false, scale: 1))
    }

    @Test func theBlankPageLoadsNothingButZigzags() {
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false)
        #expect(html.contains("default-src 'none'; img-src zigzag:;"))
    }

    @Test func theBlankPageIsWrittenForBothAppearances() {
        // One document follows the window between light and dark, as the other zigzag:// pages do, so turning the
        // window dark never has to serve the page again.
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false)
        #expect(html.contains("prefers-color-scheme: dark"))
        #expect(html.contains("--ground:"))
    }

    @Test func aPrivateWindowIgnoresTheSpace() {
        // A private window is the same whatever space it's in, as the native empty card is: its ground is the plain
        // card, never the space's wash or picture.
        let tinted = SpaceInfo(name: "Sky", color: .sky)
        #expect(ViewportPage.blankHTML(for: tinted, isPrivate: true) == ViewportPage.blankHTML(for: nil, isPrivate: true))
        #expect(ViewportPage.blankHTML(for: tinted, isPrivate: true) != ViewportPage.blankHTML(for: tinted, isPrivate: false))
    }

    @Test func aBlankAddressNamesTheSpaceItIsFor() {
        // What the card and the Mini ask for is the whole request: the page is served to a child window too, so no
        // part of it may come from whichever window is key.
        let id = UUID()
        #expect(ViewportPage.blankRequest(in: ViewportPage.blankURL(for: id, isPrivate: false))?.space == id)
        #expect(ViewportPage.blankRequest(in: ViewportPage.blankURL(for: id, isPrivate: false))?.isPrivate == false)
        #expect(ViewportPage.blankRequest(in: ViewportPage.blankURL(for: id, isPrivate: true))?.isPrivate == true)
        // A bare `zigzag://blank` asks for no space: the plain card, not a guess.
        #expect(ViewportPage.blankRequest(in: ViewportPage.blank)?.space == nil)
        #expect(ViewportPage.blankRequest(in: URL(string: "zigzag://history")!) == nil)
    }

    @Test func aPageIsDrawnForTheSpaceInItsAddress() {
        // The address names the space, and the page is drawn from it. The resolver stands in for the Library, so a
        // lookup that read a window (or the Library) instead of the address could not draw this space at all: it is
        // not in the Library, and no window is key here.
        let wanted = SpaceInfo(name: "Sky", color: .sky)
        // Every space's ground is clear now, so the other one differs by its picture.
        var other = SpaceInfo(name: "Mint", color: .mint)
        other.backgroundImage = "x.jpg"
        let html = ViewportPage.html(for: ViewportPage.blankURL(for: wanted.id, isPrivate: false)) { id in
            id == wanted.id ? wanted : other
        }
        #expect(html == ViewportPage.blankHTML(for: wanted, isPrivate: false))
        #expect(html != ViewportPage.blankHTML(for: other, isPrivate: false))
        #expect(html != ViewportPage.blankHTML(for: nil, isPrivate: false), "the plain card, as a guess would draw")
        // The address carries the privacy too, so a private window's page is the private one whichever window is key.
        let privateHTML = ViewportPage.html(for: ViewportPage.blankURL(for: wanted.id, isPrivate: true)) { _ in wanted }
        #expect(privateHTML == ViewportPage.blankHTML(for: wanted, isPrivate: true))
    }

    @Test func theAddressCarriesThePictureItDraws() {
        // A picture change must be a different address, or a reload could hand back the document with the old photo.
        // Only a picture Zigzag actually kept goes in it, and a private window's address never names one.
        let id = UUID()
        let kept = SpaceBackground.freshName(for: id)
        #expect(ViewportPage.blankRequest(in: ViewportPage.blankURL(for: id, isPrivate: false, picture: kept))?.picture == nil,
                "nothing was stored under this name")
        #expect(ViewportPage.blankRequest(in: ViewportPage.blankURL(for: id, isPrivate: true, picture: kept))?.picture == nil)
        // The page draws the picture its address names.
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false, picture: kept)
        #expect(html.contains("\(ViewportPage.pictureHost)?name=\(kept)"))
        #expect(!ViewportPage.blankHTML(for: nil, isPrivate: true, picture: kept).contains("blank-picture?name="))
    }

    @Test func theBlankPageHasNoChromeOfItsOwn() {
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false)
        // Nothing to press, nothing to select, nothing to scroll: the card is a page, not a control.
        #expect(!html.contains("<button"))
        #expect(!html.contains("<a "))
        #expect(html.contains("-webkit-user-select:none"))
        #expect(html.contains("overflow:hidden"))
    }

    @Test func theBlankPageHasNoBridge() {
        // It asks Zigzag for nothing, so it registers no message handler and needs no script of its own.
        let html = ViewportPage.blankHTML(for: nil, isPrivate: false)
        #expect(!html.contains("messageHandlers"))
        #expect(!html.contains("<script"))
    }

    @Test func aPictureIsServedFromZigzagsOwnFolder() {
        // The stored name is a file in Zigzag's folder, which a page can't read: the page asks for it by name and the
        // route answers with its bytes. A name that is not one of Zigzag's own is never served.
        let name = SpaceBackground.freshName(for: UUID())
        let url = URL(string: "zigzag://\(ViewportPage.pictureHost)?name=\(name)")!
        #expect(ViewportPage.pictureName(in: url) == nil, "nothing was stored under this name")
        #expect(ViewportPage.pictureName(in: URL(string: "zigzag://\(ViewportPage.pictureHost)?name=../../etc/passwd")!) == nil)
        #expect(ViewportPage.pictureName(in: URL(string: "zigzag://\(ViewportPage.pictureHost)")!) == nil)
        #expect(ViewportPage.pictureName(in: URL(string: "zigzag://icon?name=\(name)")!) == nil)
    }
    /// The blank page's web process ending (memory pressure, a crash) shows the native mark again and serves the page
    /// anew, rather than leaving the card told it is covered by a page that is gone.
    @Test func aBlankPageWhosePageStoppedShowsTheMarkAndIsServedAgain() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        let view = BlankPageView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        window.contentView?.addSubview(view)
        var told: [Bool] = []
        view.onCover = { told.append($0) }
        view.request(space: SpaceInfo(name: "Sky", color: .sky), isPrivate: false, ground: .white)
        view.setActive(true)
        #expect(await until(10) { view.isCovering }, "the page is drawn over the card")
        let page = try #require(view.page)
        told = []
        // Ended as macOS ends it; where this process may not signal WebKit's, WebKit's word that it ended stands in.
        let pid = (page.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value ?? 0
        let killed = pid > 0 && kill(pid, SIGKILL) == 0
        let ended = killed ? await until(3) { !told.isEmpty } : false
        if !ended { view.webViewWebContentProcessDidTerminate(page) }
        #expect(await until(10) { told.first == false }, "the native mark shows once the page is gone: \(told)")
        #expect(await until(10) { view.isCovering && told.last == true }, "the page is served again: \(told)")
        // Shown again later, it covers the card as it did.
        view.setActive(false)
        view.setActive(true)
        #expect(view.isCovering)
    }

    private func until(_ seconds: Double, _ check: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if check() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return check()
    }
}
