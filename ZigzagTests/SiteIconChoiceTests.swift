import AppKit
import Testing
@testable import Zigzag

/// One site, one icon: its own small icon over its home-screen one, in every tab, whatever the order things load in (#386).
@MainActor
struct SiteIconChoiceTests {
    private static func svg(_ shape: String) -> String {
        let text = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'>\(shape)</svg>"
        return "data:image/svg+xml;base64," + Data(text.utf8).base64EncodedString()
    }
    /// A green circle for the site's own icon, a red square for its home-screen icon.
    private let own = ["rel": "icon", "type": "image/svg+xml", "href": svg("<circle cx='16' cy='16' r='14' fill='#00c000'/>")]
    private let touch = ["rel": "apple-touch-icon", "sizes": "180x180", "href": svg("<rect width='32' height='32' fill='#e00000'/>")]

    private func resolve(_ page: String, _ links: [[String: String]], fromFront: Bool = false) async -> NSImage? {
        await withCheckedContinuation { done in
            FaviconStore.shared.resolve(pageURL: URL(string: page)!, links: links, fromFront: fromFront, route: PageFetchRoute()) { done.resume(returning: $0) }
        }
    }

    /// Green or red, by the icon's middle pixel.
    private func color(_ image: NSImage?) -> String {
        guard let rep = image?.representations.first as? NSBitmapImageRep,
              let c = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB) else { return "none" }
        return c.greenComponent > 0.5 && c.redComponent < 0.4 ? "green" : c.redComponent > 0.5 && c.greenComponent < 0.4 ? "red" : "other"
    }

    private func files(_ host: String) -> (own: URL, standIn: URL) {
        (Paths.favicons.appendingPathComponent(host + ".png"), Paths.favicons.appendingPathComponent(host + ".touch.png"))
    }

    private func clear(_ host: String) {
        FaviconStore.finishWriting()
        let (a, b) = files(host)
        try? FileManager.default.removeItem(at: a)
        try? FileManager.default.removeItem(at: b)
    }

    @Test func theOwnIconWinsWhicheverOrderTheLinksComeIn() async {
        let host = "own-first-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host) }
        #expect(color(await resolve("https://\(host)/", [touch, own])) == "green")
        #expect(color(await resolve("https://\(host)/", [own, touch])) == "green")
        FaviconStore.finishWriting()
        #expect(FileManager.default.fileExists(atPath: files(host).own.path))
        #expect(!FileManager.default.fileExists(atPath: files(host).standIn.path))
    }

    @Test func everyTabOnTheSiteWearsItsOwnIcon() async {
        let host = "tabs-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host) }
        #expect(color(await resolve("https://\(host)/", [own, touch])) == "green")
        // A deep page whose own icon didn't load this time, only the home-screen one: still the site's own.
        #expect(color(await resolve("https://\(host)/repo/issues", [touch])) == "green")
        // Early in a load, before the head is read: the site's own, not a fresh guess at /favicon.ico.
        #expect(color(await resolve("https://\(host)/repo/pulls", [])) == "green")
        // And a tab restored without loading.
        #expect(color(FaviconStore.shared.cachedIcon(for: URL(string: "https://\(host)/repo")!)) == "green")
    }

    @Test func aHomeScreenIconStandsInOnlyUntilTheSiteShowsItsOwn() async {
        let host = "stand-in-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host) }
        #expect(color(await resolve("https://\(host)/deep/page", [touch])) == "red")
        FaviconStore.finishWriting()
        #expect(FileManager.default.fileExists(atPath: files(host).standIn.path))
        #expect(!FileManager.default.fileExists(atPath: files(host).own.path))
        // A deep page with the site's own icon replaces the stand-in, which a deep page's icon never does otherwise.
        #expect(color(await resolve("https://\(host)/other/page", [own, touch])) == "green")
        FaviconStore.finishWriting()
        #expect(FileManager.default.fileExists(atPath: files(host).own.path))
        #expect(!FileManager.default.fileExists(atPath: files(host).standIn.path))
        #expect(color(FaviconStore.shared.cachedIcon(for: URL(string: "https://\(host)/")!)) == "green")
        // Back to only the home-screen icon: it never takes over again.
        #expect(color(await resolve("https://\(host)/", [touch])) == "green")
        FaviconStore.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: files(host).standIn.path))
    }

    /// A section's front page (nytimes.com/athletic) with an icon unlike its site's keeps it apart (#734).
    @Test func aSectionWithItsOwnIconLeavesItsSitesIcon() async {
        let host = "section-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host); clear(host + "_athletic") }
        let red = ["rel": "icon", "type": "image/svg+xml", "href": Self.svg("<rect width='32' height='32' fill='#e00000'/>")]
        func cached(_ path: String) -> String { color(FaviconStore.shared.cachedIcon(for: URL(string: "https://\(host)\(path)")!)) }
        #expect(color(await resolve("https://\(host)/", [own])) == "green")
        #expect(color(await resolve("https://\(host)/athletic/", [red])) == "red")
        FaviconStore.finishWriting()
        #expect(FileManager.default.fileExists(atPath: files(host + "_athletic").own.path))
        // The site's favorite and its other pages keep the site's icon; the section's pages wear the section's.
        #expect(cached("/") == "green")
        #expect(cached("/world") == "green")
        #expect(cached("/athletic") == "red")
        #expect(cached("/athletic/2026/12/story") == "red")
        // A section front showing the site's icon again goes back to the site's.
        #expect(color(await resolve("https://\(host)/athletic", [own])) == "green")
        FaviconStore.finishWriting()
        #expect(!FileManager.default.fileExists(atPath: files(host + "_athletic").own.path))
        #expect(cached("/athletic/2026/12/story") == "green")
    }

    /// Clearing history forgets a section's own icon with the rest, and ⌘Z brings both back (#734).
    @Test func clearingHistoryForgetsASectionsIcon() async throws {
        let host = "cleared-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host); clear(host + "_athletic") }
        let red = ["rel": "icon", "type": "image/svg+xml", "href": Self.svg("<rect width='32' height='32' fill='#e00000'/>")]
        func cached(_ path: String) -> String { color(FaviconStore.shared.cachedIcon(for: URL(string: "https://\(host)\(path)")!)) }
        let start = Date().addingTimeInterval(-1)
        #expect(color(await resolve("https://\(host)/", [own])) == "green")
        #expect(color(await resolve("https://\(host)/athletic/", [red])) == "red")
        FaviconStore.finishWriting()
        let page = URL(string: "https://\(host)/athletic/story")!
        #expect(FaviconStore.shared.keys(for: page).count == 2)
        let aside = try #require(FaviconStore.shared.setAsideVisited(since: start))
        #expect(FaviconStore.shared.keys(for: page).count == 1)
        FaviconStore.shared.putBack(aside)
        #expect(FaviconStore.shared.keys(for: page).count == 2)
        #expect(cached("/athletic/story") == "red")
    }

    /// However many icons go or stay, the right ones do, and what was saved again since stays as it is.
    @Test(arguments: [(40, 2), (2, 40), (5, 0), (0, 5)])
    func iconsMoveAsideAndBack(going: Int, staying: Int) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Icons"), aside = root.appendingPathComponent("Aside")
        for place in [folder, aside] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        func names(in place: URL) throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath: place.path)) }
        func save(_ name: String, _ text: String) throws -> URL {
            let file = folder.appendingPathComponent(name)
            try Data(text.utf8).write(to: file)
            return file
        }
        // The mark that says its icons are the sites' own stays in the folder in use.
        let mark = try save(".own-first", "")
        let gone = try (0..<going).map { try save("gone\($0)", "old") }, left = try (0..<staying).map { try save("left\($0)", "old") }
        FaviconStore.setAside(gone, of: gone + left, in: folder, to: aside)
        #expect(try names(in: folder) == Set((left + [mark]).map(\.lastPathComponent)))
        #expect(try names(in: aside) == Set(gone.map(\.lastPathComponent)))
        let again = try save("gone0", "new"), new = try save("new", "new")
        FaviconStore.putBack(aside, into: folder)
        #expect(try names(in: folder) == Set((gone + left + [mark, again, new]).map(\.lastPathComponent)))
        #expect(try String(contentsOf: again, encoding: .utf8) == "new")
        #expect(!FileManager.default.fileExists(atPath: aside.path))
    }

    /// Clearing the last hour leaves the icon of a site an open tab, a bookmark or an older page in History still names.
    /// A private window's tab doesn't count, and neither does another port of the same host (#1057).
    @Test func clearingTheLastHourKeepsTheIconsStillNeeded() async throws {
        let id = UUID().uuidString.prefix(8).lowercased()
        let sites = ["open", "bookmarked", "older", "older:8443", "gone", "private"].map { name in
            let parts = name.split(separator: ":")
            return (name: name, host: "\(parts[0])-\(id).test" + (parts.count > 1 ? ":\(parts[1])" : ""))
        }
        func page(_ name: String) throws -> URL {
            let site = try #require(sites.first { $0.name == name })
            return try #require(URL(string: "https://\(site.host)/"))
        }
        func left() -> Set<String> {
            Set(sites.filter { FileManager.default.fileExists(atPath: FaviconStore.files(forKey: $0.host).own.path) }.map(\.name))
        }
        defer { sites.forEach { clear($0.host) } }
        for site in sites { #expect(color(await resolve("https://\(site.host)/", [own])) == "green") }
        FaviconStore.finishWriting()
        #expect(left().count == sites.count)

        let bookmarks = BookmarkStore.shared.snapshot
        defer { BookmarkStore.shared.restore(bookmarks) }
        var tree = BookmarkStore.shared.tree(Profile.defaultID)
        tree.add(.page(try page("bookmarked"), title: "Kept"), to: tree.bar)
        BookmarkStore.shared.set(tree, for: Profile.defaultID)
        let window = WindowManager.shared.newWindow(showCommandBar: false, placement: .behind)
        let privately = WindowManager.shared.newWindow(showCommandBar: false, isPrivate: true, placement: .behind)
        defer { window.window?.close(); privately.window?.close() }
        _ = window.tabManager.newTab(url: try page("open"), select: false)
        _ = privately.tabManager.newTab(url: try page("private"), select: false)

        let history = HistoryStore(path: ":memory:"), now = Date()
        history.recordVisit(url: try page("older").appendingPathComponent("story"), title: "Yesterday", at: now.addingTimeInterval(-86_400))
        for name in ["older", "older:8443", "gone"] { history.recordVisit(url: try page(name), title: name, at: now) }
        let removal = history.remove(since: now.addingTimeInterval(-3600))
        #expect(left() == ["open", "bookmarked", "older"])
        history.restore(removal)
        #expect(left().count == sites.count)
    }

    /// The page behind a pin with no icon is read only as far as its icons can be, and a stream or a file not at all.
    @Test func aPinsPageIsReadOnlyAsFarAsItsIconsCanBe() async throws {
        let head = "<!doctype html><link rel=icon href=/kept.png>"
        let server = try LocalPageServer { _, path in
            switch path {
            // An endless page whose limit falls inside a character.
            case "/page": .init(body: Data((head + String(repeating: "图标", count: 2000)).utf8), endless: true)
            default: .init(headers: ["Content-Type": "audio/mpeg"], body: Data(repeating: 1, count: 4096), endless: true)
            }
        }
        let site = try await server.start()
        defer { server.stop() }
        let session = FaviconStore.makeSession()
        defer { session.invalidateAndCancel() }
        let page = try #require(await FaviconStore.head(URLRequest(url: site.appendingPathComponent("page"), timeoutInterval: 10), in: session, limit: 10_000))
        #expect(FaviconStore.iconLinks(in: page.html).first?["href"] == "/kept.png")
        #expect(page.html.utf8.count < 10_010)
        #expect(await FaviconStore.head(URLRequest(url: site.appendingPathComponent("radio"), timeoutInterval: 10), in: session) == nil)
    }

    @Test func aPageOneLevelDownWithTheSitesIconStillSpeaksForIt() async {
        let host = "one-level-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host); clear(host + "_home") }
        #expect(color(await resolve("https://\(host)/home", [own])) == "green")
        #expect(color(await resolve("https://\(host)/home", [own])) == "green")
        FaviconStore.finishWriting()
        #expect(FileManager.default.fileExists(atPath: files(host).own.path))
        #expect(!FileManager.default.fileExists(atPath: files(host + "_home").own.path))
    }

    /// A site whose front page lands on a page of its own (x.com on /home) and changes its logo: the new one is the site's.
    @Test func whereTheFrontPageLandsSpeaksForTheSiteWhenItsLogoChanges() async {
        let host = "logo-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host); clear(host + "_home") }
        let red = ["rel": "icon", "type": "image/svg+xml", "href": Self.svg("<rect width='32' height='32' fill='#e00000'/>")]
        func cached(_ path: String) -> String { color(FaviconStore.shared.cachedIcon(for: URL(string: "https://\(host)\(path)")!)) }
        #expect(color(await resolve("https://\(host)/", [own])) == "green")
        // Opened directly, /home's new logo stays its own.
        #expect(color(await resolve("https://\(host)/home", [red])) == "red")
        #expect(cached("/") == "green")
        // Landed on from the front page: the new logo is the site's, and /home's own goes.
        #expect(color(await resolve("https://\(host)/home", [red], fromFront: true)) == "red")
        FaviconStore.finishWriting()
        #expect(cached("/") == "red")
        #expect(!FileManager.default.fileExists(atPath: files(host + "_home").own.path))
    }

    @Test func onlyItsOwnSitesFrontPageLandsOnAPage() throws {
        let home = try #require(URL(string: "https://x.com/home"))
        let athletic = try #require(URL(string: "https://www.nytimes.com/athletic/"))
        func landed(_ page: URL, start: String? = nil, holds: Bool = true, saved: String? = nil, landing: URL? = nil) -> Bool {
            FaviconStore.landedFromFront(page: page, start: start.flatMap(URL.init(string:)), startHolds: holds,
                                         saved: saved.flatMap(URL.init(string:)), landing: landing)
        }
        // Begun at its own site's front page, while the load lasts.
        #expect(landed(home, start: "https://x.com/"))
        #expect(landed(home, start: "https://www.x.com"))
        #expect(!landed(home, start: "https://x.com/", holds: false))
        // Another site's front page that redirects here (theathletic.com), or a page of its own, isn't.
        #expect(!landed(athletic, start: "https://theathletic.com/"))
        #expect(!landed(athletic, start: "https://www.nytimes.com/athletic/"))
        // A pinned front page's landing.
        #expect(landed(home, holds: false, saved: "https://x.com", landing: home))
        #expect(!landed(athletic, holds: false, saved: "https://theathletic.com", landing: athletic))
        #expect(!landed(athletic, holds: false, saved: "https://www.nytimes.com/", landing: URL(string: "https://www.nytimes.com/")))
    }

    @Test func aRouteYouTakeEndsTheFrontPagesLanding() {
        let (anchor, push, replace, pop) = (0, 1, 2, 3)
        // The page's own redirect with no click or key since the load began, however late (x.com to /home), lands.
        #expect(!FaviconStore.routeEndsLanding(type: push, inputSinceLoad: false))
        #expect(!FaviconStore.routeEndsLanding(type: replace, inputSinceLoad: false))
        // A route pushed after your click, or Back and Forward after input, is yours.
        #expect(FaviconStore.routeEndsLanding(type: push, inputSinceLoad: true))
        #expect(FaviconStore.routeEndsLanding(type: pop, inputSinceLoad: true))
        // A replaced address or a jump to an anchor stays the page's landing.
        #expect(!FaviconStore.routeEndsLanding(type: replace, inputSinceLoad: true))
        #expect(!FaviconStore.routeEndsLanding(type: anchor, inputSinceLoad: true))
    }

    @Test func iconsLookAlikeOnlyWhenTheyShowTheSamePicture() {
        func drawn(_ side: CGFloat, _ draw: @escaping (NSRect) -> Void) -> NSImage {
            NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in draw(rect); return true }
        }
        func letter(_ text: String, _ side: CGFloat) -> NSImage {
            drawn(side) { rect in
                let font = NSFont.boldSystemFont(ofSize: side * 0.9)
                (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: NSColor.black])
            }
        }
        let circle = { (side: CGFloat) in drawn(side) { NSColor.systemGreen.setFill(); NSBezierPath(ovalIn: $0.insetBy(dx: side / 16, dy: side / 16)).fill() } }
        #expect(FaviconStore.looksAlike(circle(16), circle(128)))
        #expect(FaviconStore.looksAlike(letter("T", 32), letter("T", 64)))
        #expect(!FaviconStore.looksAlike(letter("T", 32), letter("A", 32)))
        #expect(!FaviconStore.looksAlike(circle(32), drawn(32) { NSColor.systemRed.setFill(); $0.fill() }))
    }

    /// Compare the source pixels independently of the display's backing scale.
    @Test func aSmallIconMatchesItsLargerBitmap() throws {
        func circle(_ side: Int) throws -> NSImage {
            let bitmap = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            bitmap.setFillColor(CGColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1))
            let inset = CGFloat(side) / 16
            bitmap.fillEllipse(in: CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset))
            return NSImage(cgImage: try #require(bitmap.makeImage()), size: NSSize(width: 16, height: 16))
        }
        let small = try circle(16), large = try circle(128)
        #expect(FaviconStore.looksAlike(small, large))
    }

    @Test func aSectionIsTheFirstPartOfThePath() {
        #expect(FaviconStore.sectionKey(for: URL(string: "https://www.nytimes.com/athletic/")!) == "nytimes.com/athletic")
        #expect(FaviconStore.sectionKey(for: URL(string: "https://www.nytimes.com/Athletic/2026/story")!) == "nytimes.com/athletic")
        #expect(FaviconStore.sectionKey(for: URL(string: "https://www.nytimes.com/")!) == nil)
        #expect(FaviconStore.sectionKey(for: URL(string: "https://theathletic.com")!) == nil)
        // Google's apps are sites of their own already.
        #expect(FaviconStore.sectionKey(for: URL(string: "https://www.google.com/maps/place/x")!) == nil)
        #expect(FaviconStore.sectionFront(of: URL(string: "https://www.nytimes.com/athletic/")!) == "nytimes.com/athletic")
        #expect(FaviconStore.sectionFront(of: URL(string: "https://www.nytimes.com/athletic/2026/story")!) == nil)
    }

    /// A red square saved the way icons were before #386.
    private func oldIcon(at url: URL) throws {
        let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor(red: 0.9, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    @Test func iconsKeptBeforeTheUpdateStayUntilTheSiteShowsItsOwn() async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("old-icons-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let host = "old-icons-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { clear(host) }
        try oldIcon(at: folder.appendingPathComponent(host + ".png"))
        try oldIcon(at: folder.appendingPathComponent("imported.test.png"))

        FaviconStore.keepOldIconsAsStandIns(in: folder)
        // Nothing thrown away: every icon is still there, as a stand-in.
        #expect(fm.fileExists(atPath: folder.appendingPathComponent(host + ".touch.png").path))
        #expect(fm.fileExists(atPath: folder.appendingPathComponent("imported.test.touch.png").path))
        #expect(!fm.fileExists(atPath: folder.appendingPathComponent(host + ".png").path))
        #expect(fm.fileExists(atPath: folder.appendingPathComponent(".own-first").path))
        // Only once: an own icon saved after the update stays one.
        try oldIcon(at: folder.appendingPathComponent("later.test.png"))
        FaviconStore.keepOldIconsAsStandIns(in: folder)
        #expect(fm.fileExists(atPath: folder.appendingPathComponent("later.test.png").path))

        // In the real folder, the old icon shows until a page of the site shows its own, which then wins.
        try fm.moveItem(at: folder.appendingPathComponent(host + ".touch.png"), to: files(host).standIn)
        #expect(color(FaviconStore.shared.cachedIcon(for: URL(string: "https://\(host)/")!)) == "red")
        #expect(color(await resolve("https://\(host)/page", [own, touch])) == "green")
        FaviconStore.finishWriting()
        #expect(fm.fileExists(atPath: files(host).own.path))
        #expect(!fm.fileExists(atPath: files(host).standIn.path))
    }
}

// MARK: - One service per port

extension SiteIconChoiceTests {
    private func files(for url: URL) -> (own: URL, standIn: URL)? {
        guard let key = FaviconStore.siteKey(for: url) else { return nil }
        let base = key.replacingOccurrences(of: "/", with: "_")
        return (Paths.favicons.appendingPathComponent(base + ".png"), Paths.favicons.appendingPathComponent(base + ".touch.png"))
    }

    private func clear(_ urls: [URL]) {
        FaviconStore.finishWriting()
        for url in urls {
            guard let files = files(for: url) else { continue }
            try? FileManager.default.removeItem(at: files.own)
            try? FileManager.default.removeItem(at: files.standIn)
        }
    }

    @Test func aPortIsPartOfTheSite() {
        func key(_ text: String) -> String? { FaviconStore.siteKey(for: URL(string: text)!) }
        #expect(key("http://10.0.0.10:8080/") == "10.0.0.10:8080")
        #expect(key("http://10.0.0.10:8081/") == "10.0.0.10:8081")
        // The port a scheme uses by default is the same site with or without it.
        #expect(key("http://10.0.0.10/") == "10.0.0.10")
        #expect(key("http://10.0.0.10:80/") == "10.0.0.10")
        #expect(key("https://example.com:443/") == "example.com")
        // Another port is another site, even on the same host.
        #expect(key("https://example.com:8443/") == "example.com:8443")
        // As before: www. is left out, and Google's apps stay apart.
        #expect(key("https://www.example.com:8443/") == "example.com:8443")
        #expect(key("https://www.google.com:8443/maps") == "google.com:8443/maps")
    }

    @Test func eachPortKeepsItsOwnIcon() async throws {
        let host = "favicon-ports-\(UUID().uuidString.prefix(8).lowercased()).test"
        let firstService = try #require(URL(string: "http://\(host):8080/"))
        let secondService = try #require(URL(string: "http://\(host):8081/"))
        defer { clear([firstService, secondService]) }
        // One address, two services, a different icon on each.
        #expect(color(await resolve(firstService.absoluteString, [own])) == "green")
        #expect(color(await resolve(secondService.absoluteString, [touch])) == "red")
        #expect(color(FaviconStore.shared.cachedIcon(for: firstService)) == "green")
        #expect(color(FaviconStore.shared.cachedIcon(for: secondService)) == "red")
    }

    @Test func anotherPortNeverStartsWithTheLastOneIcon() async throws {
        let host = "favicon-ports-\(UUID().uuidString.prefix(8).lowercased()).test"
        let first = try #require(URL(string: "http://\(host):8080/"))
        let second = try #require(URL(string: "http://\(host):8081/"))
        defer { clear([first, second]) }
        #expect(color(await resolve(first.absoluteString, [own])) == "green")
        #expect(FaviconStore.shared.cachedIcon(for: second) == nil)
        #expect(!Tab.keepsIcon(from: first, to: second))
        #expect(Tab.keepsIcon(from: first, to: URL(string: "http://\(host):8080/deeper")!))
        // The scheme's own port is the same site, so its icon stays across the move.
        #expect(Tab.keepsIcon(from: URL(string: "http://\(host)/")!, to: URL(string: "http://\(host):80/")!))
        // A page with no host is its scheme's.
        #expect(!Tab.keepsIcon(from: URL(string: "file:///tmp/a.html")!, to: URL(string: "about:blank")!))
    }
}
