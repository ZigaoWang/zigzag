import AppKit
import Testing
import WebKit
@testable import Zigzag

/// What's in a page's place before it shows (#1029): its last picture, else the space's own surface, never WebKit's
/// white; Zigzag's error page on that surface too.
@MainActor @Suite(.serialized)
struct PageSurfaceTests {
    /// What one frame of the window held for a tab.
    struct Look: CustomStringConvertible {
        var ms: Double
        var cover: PageHolder.Cover?
        var alpha: CGFloat
        var shows: Bool
        var frame: Bool
        var error: Bool
        var drawn: Bool
        var description: String {
            String(format: "%.0f ms: cover %@, alpha %.0f, shows %@, frame %@, error %@, drawn %@", ms, cover.map { "\($0)" } ?? "none", alpha,
                   "\(shows)", "\(frame)", "\(error)", "\(drawn)")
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
                              shows: tab.pageShows, frame: controller.root.card.showsFrame, error: tab.showsErrorDocument, drawn: tab.hasDrawnPage))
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

    /// No frame shows WebKit's blank page: the web view is unseen until something of its page is there, and while it
    /// is, a picture covers it or the card shows the frame.
    private func noWhite(_ looks: [Look], frameShown: Bool, _ what: String) {
        for look in looks {
            #expect(look.shows || look.alpha == 0, "\(what): a page not shown yet was visible at \(look)")
            if !look.shows, look.cover != .picture {
                #expect(look.frame == frameShown, "\(what): the card's frame at \(look)")
            }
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
        print("SURFACE ENDED BY " + PageHolder.debugStandInEnded)
        print("SURFACE WOKEN \(dark ? "dark" : "light"): declined \(PageHolder.debugLastDecline?.rawValue ?? "no"), \(looks.count) frames: " + looks.prefix(8).map(\.description).joined(separator: " | "))
        #expect(looks.first?.cover == .picture, "the first frame: \(looks.first.map { "\($0)" } ?? "none")")
        #expect(PageHolder.debugLastDecline == nil, "declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
        // The page answers 0.3 s late: the picture is still there past the first tenth of a second, and goes only as
        // the page shows.
        #expect(looks.contains { $0.cover == .picture && $0.ms > 200 }, "the picture went before the page came")
        #expect(looks.filter { $0.cover == .picture }.allSatisfy { !$0.shows }, "the picture stayed over a page already shown")
        let went = looks.first { $0.cover == nil }
        #expect(went?.shows == true && went?.alpha == 1, "the page as the picture went: \(went.map { "\($0)" } ?? "never")")
        #expect(looks.last?.cover == nil && looks.last?.shows == true)
        // With a picture, the card is the page's card: never the frame.
        #expect(looks.allSatisfy { !$0.frame }, "the card showed the frame over a pictured page")
        noWhite(looks, frameShown: true, "woken")
    }

    /// A page opened in front, or a woken one with no picture: the space's surface (the frame through the card, as
    /// on the empty card), light or dark, until the page has drawn; in a private window, the plain private card.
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
        noWhite(looks, frameShown: !isPrivate, "\(what) opened")
        #expect(!tab.pageShows && tab.showsSpaceSurface, "\(what): the page counted as shown before it came")
        #expect(tab.webView?.alphaValue == 0)
        #expect(controller.root.card.webView === tab.webView)
        #expect(controller.root.card.showsFrame == !isPrivate, "\(what): the card's frame")
        #expect(controller.root.card.pageColor == nil, "\(what): the card took a page color")
        if isPrivate {
            #expect(PageSurfaceTests.hex(controller.root.card.debugGroundColor, dark: dark) == PageSurfaceTests.hex(Tokens.Color.cardBackground, dark: dark))
        } else {
            #expect(controller.root.glassFrame == controller.root.bounds, "\(what): no glass under the frame showing through")
            #expect(!controller.root.glassIsCovered)
        }
        try await until { tab.pageShows }
        #expect(tab.pageShows && tab.webView?.alphaValue == 1, "\(what): the page never showed")
        #expect(!controller.root.card.showsFrame && !tab.showsSpaceSurface)
        #expect(PageSurfaceTests.hex(controller.root.card.pageColor, dark: dark) == "d0e8ff", "\(what): the card's color once the page came")

        // Woken with no picture: the surface too.
        manager.select(first)
        try await Task.sleep(for: .milliseconds(300))
        tab.suspend(because: "test", chosen: true)
        try await until { tab.webView == nil }
        tab.debugUseSnapshot(nil)
        let woken = try await frames(of: tab, in: controller, seconds: 0.5) { manager.select(tab) }
        print("SURFACE WOKEN BARE \(what): declined \(PageHolder.debugLastDecline?.rawValue ?? "no"), " + woken.prefix(5).map(\.description).joined(separator: " | "))
        #expect(woken.first?.cover == .surface, "\(what): woken with no picture: \(woken.first.map { "\($0)" } ?? "none")")
        noWhite(woken, frameShown: !isPrivate, "\(what) woken")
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
        #expect(looks.allSatisfy { $0.shows && $0.alpha == 1 && $0.cover == nil && !$0.frame }, "\(looks.first { !$0.shows || $0.alpha != 1 || $0.frame }.map { "\($0)" } ?? "")")
    }

    /// A page that can't load: Zigzag's error page lies on the space's surface, with no ground of its own and dark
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
        noWhite(opening, frameShown: true, "loading to the error page")
        #expect(opening.allSatisfy { $0.frame }, "a frame off the surface on the way to the error page")
        try await until { tab.showsErrorDocument && tab.pageShows }
        #expect(tab.showsErrorDocument, "no error page came")
        let page = try #require(tab.webView)
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.alphaValue == 1)
        #expect(controller.root.card.showsFrame, "the error page's card didn't show the frame")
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
        #expect(!controller.root.card.showsFrame)
        // Every frame: the error page on the frame, the frame alone, or the page.
        for look in looks {
            #expect(look.frame || (look.shows && !look.error), "a frame off the surface before the page came: \(look)")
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
