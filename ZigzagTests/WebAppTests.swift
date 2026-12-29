import AppKit
import Foundation
import os
import Testing
@testable import Zigzag

/// Sites installed as apps (#165): the app Zigzag makes, the links between it and Zigzag, where links in its window
/// go, and that removing one never touches anything Zigzag didn't make.
@MainActor
struct WebAppTests {
    let host = "wang.zigao.zigzag"
    let profile = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    private func scratch() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("WebAppTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func icon() -> CGImage { WebAppIcon.render(nil, name: "Example")! }

    private func spec(id: String? = nil, name: String = "Example", hostTeam: String? = nil, launcher: URL) -> WebAppBundle.Spec {
        let url = URL(string: "https://example.com/")!
        return WebAppBundle.Spec(id: id ?? WebApps.makeID(url: url, profileID: profile), name: name, url: url, host: host,
                                 hostPath: "/Applications/Zigzag.app", hostTeam: hostTeam, launcher: launcher, icns: WebAppIcon.icns(from: icon())!,
                                 missingHostMessage: "Gone")
    }

    /// A stand-in for the launcher: any small executable will do for what's checked here.
    private func fakeLauncher(in dir: URL) -> URL {
        let file = dir.appendingPathComponent("launcher")
        try? Data(contentsOf: URL(fileURLWithPath: "/usr/bin/true")).write(to: file)
        return file
    }

    // MARK: Ids and links

    @Test func idIsStableAndDependsOnSiteAndProfile() {
        let url = URL(string: "https://github.com/")!
        let id = WebApps.makeID(url: url, profileID: profile)
        #expect(WebApps.isValidID(id))
        #expect(id == WebApps.makeID(url: url, profileID: profile))
        #expect(id != WebApps.makeID(url: URL(string: "https://gitlab.com/")!, profileID: profile))
        #expect(id != WebApps.makeID(url: url, profileID: UUID()))
        #expect(WebApps.bundleIdentifier(host: host, id: id) == "wang.zigao.zigzag.app.\(id)")
    }

    @Test func linksRoundTrip() {
        let id = "0123456789abcdef"
        let open = WebAppLink.make(.open, id: id)
        #expect(open.absoluteString == "zigzag-webapp://open/0123456789abcdef")
        #expect(WebAppLink.parse(open)?.action == .open)
        #expect(WebAppLink.parse(open)?.id == id)
        #expect(WebAppLink.parse(WebAppLink.make(.close, id: id))?.action == .close)
    }

    @Test func otherLinksAreRefused() {
        for text in ["https://open/0123456789abcdef", "zigzag-webapp://launch/0123456789abcdef", "zigzag-webapp://open/xyz",
                     "zigzag-webapp://open/0123456789ABCDEF", "zigzag-webapp://open/0123456789abcdef0", "zigzag-webapp://open/",
                     "zigzag-webapp://open/0123456789abcdef?url=https://evil.com", "zigzag-webapp://open/../0123456789abcdef"] {
            #expect(WebAppLink.parse(URL(string: text)!) == nil, "\(text)")
        }
    }

    /// The small app builds its link with the id as one escaped path part (#835), so an id read from a changed
    /// Info.plist can't add a path segment, a query or a fragment.
    @Test func launcherLinksEscapeTheIDAsOnePathPart() {
        let id = "0123456789abcdef"
        #expect(WebAppLauncher.link(.open, id: id)?.absoluteString == "zigzag-webapp://open/0123456789abcdef")
        #expect(WebAppLauncher.link(.close, id: id)?.absoluteString == "zigzag-webapp://close/0123456789abcdef")
        #expect(WebAppLauncher.link(.open, id: "") == nil)
        let weird = WebAppLauncher.link(.open, id: "a/b?c#d")!
        #expect(weird.absoluteString == "zigzag-webapp://open/a%2Fb%3Fc%23d")
        #expect(WebAppLink.parse(weird) == nil)
        #expect(WebAppLink.parse(WebAppLauncher.link(.open, id: "../0123456789abcdef")!) == nil)
    }

    // MARK: Where links go

    @Test func sameSiteStaysAndOtherSitesGoToTheBrowser() {
        let here = URL(string: "https://en.wikipedia.org/wiki/Mac")!
        #expect(!WebApps.opensInBrowser(URL(string: "https://en.wikipedia.org/wiki/Apple")!, from: here, isLinkClick: true))
        #expect(!WebApps.opensInBrowser(URL(string: "https://de.wikipedia.org/wiki/Apple")!, from: here, isLinkClick: true))
        #expect(WebApps.opensInBrowser(URL(string: "https://www.apple.com/")!, from: here, isLinkClick: true))
        #expect(WebApps.opensInBrowser(URL(string: "https://example.co.uk/")!, from: URL(string: "https://other.co.uk/")!, isLinkClick: true))
    }

    @Test func signInsAndRedirectsStay() {
        let here = URL(string: "https://www.notion.so/")!
        #expect(!WebApps.opensInBrowser(URL(string: "https://accounts.google.com/o/oauth2")!, from: here, isLinkClick: true))
        // What the site does on its own (a redirect, a form) isn't a link you clicked.
        #expect(!WebApps.opensInBrowser(URL(string: "https://www.apple.com/")!, from: here, isLinkClick: false))
        #expect(!WebApps.opensInBrowser(URL(string: "mailto:a@b.c")!, from: here, isLinkClick: true))
    }

    /// Open on an installed app's row in Settings (#355) takes the Dock icon's path.
    @Test func settingsOpenButtonLaunchesTheApp() {
        let app = WebApp(id: "0123456789abcdef", name: "GitHub", url: URL(string: "https://github.com/")!, profileID: profile,
                         spaceID: UUID(), bundlePath: "/x.app", created: Date())
        let saved = SettingsView.openWebApp
        defer { SettingsView.openWebApp = saved }
        var opened: [String] = []
        SettingsView.openWebApp = { opened.append($0.id) }
        let button = SettingsView.openButton(for: app)
        #expect(button.title == String(localized: "Open"))
        #expect(button.accessibilityLabel() == String(localized: "Open “\(app.name)”"))
        #expect(button.accessibilityPerformPress())
        #expect(opened == [app.id])
    }

    @Test func stripShowsTheNameOnTheSiteAndTheHostElsewhere() {
        let app = WebApp(id: "0123456789abcdef", name: "GitHub", url: URL(string: "https://github.com/")!, profileID: profile,
                         spaceID: UUID(), bundlePath: "/x.app", created: Date())
        #expect(WebAppWindowController.stripTitle(app: app, page: URL(string: "https://github.com/issues")!) == "GitHub")
        #expect(WebAppWindowController.stripTitle(app: app, page: URL(string: "https://gist.github.com/")!) == "GitHub")
        #expect(WebAppWindowController.stripTitle(app: app, page: URL(string: "https://accounts.google.com/")!) == "accounts.google.com")
        // An app installed from a site on a shared host names other sites there as themselves.
        let hosted = WebApp(id: "0123456789abcdee", name: "My App", url: URL(string: "https://myapp.vercel.app/")!, profileID: profile,
                            spaceID: UUID(), bundlePath: "/y.app", created: Date())
        #expect(WebAppWindowController.stripTitle(app: hosted, page: URL(string: "https://myapp.vercel.app/settings")!) == "My App")
        #expect(WebAppWindowController.stripTitle(app: hosted, page: URL(string: "https://evil.vercel.app/")!) == "evil.vercel.app")
    }

    // MARK: The app Zigzag makes

    @Test func infoPlistNamesTheAppAndItsZigzag() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let spec = spec(launcher: fakeLauncher(in: dir))
        let plist = WebAppBundle.infoPlist(spec)
        #expect(plist["CFBundleIdentifier"] as? String == "wang.zigao.zigzag.app.\(spec.id)")
        #expect(plist["CFBundleName"] as? String == "Example")
        #expect(plist["CFBundleDisplayName"] as? String == "Example")
        #expect(plist["CFBundleExecutable"] as? String == WebApps.launcherName)
        #expect(plist["CFBundleIconFile"] as? String == "AppIcon")
        #expect(plist["CFBundlePackageType"] as? String == "APPL")
        #expect(plist["LSUIElement"] as? Bool == false)
        #expect(plist["ZigzagWebAppID"] as? String == spec.id)
        #expect(plist["ZigzagHostBundleIdentifier"] as? String == host)
        #expect(plist["ZigzagHostPath"] as? String == "/Applications/Zigzag.app")
        #expect(plist["ZigzagHostTeamIdentifier"] == nil)
        // The team that signed the Zigzag making the app is recorded when there is one.
        let signed = WebAppBundle.infoPlist(self.spec(hostTeam: "432GL3WKY2", launcher: fakeLauncher(in: dir)))
        #expect(signed["ZigzagHostTeamIdentifier"] as? String == "432GL3WKY2")
    }

    @Test func iconFileHoldsEverySize() {
        let data = WebAppIcon.icns(from: icon())!
        let contents = WebAppIcon.icnsContents(data)
        #expect(contents.map(\.type) == WebAppIcon.icnsEntries.map(\.type))
        for (entry, found) in zip(WebAppIcon.icnsEntries, contents) {
            #expect(found.width == entry.pixels && found.height == entry.pixels, "\(entry.type)")
        }
        #expect(Set(contents.map(\.width)) == [16, 32, 64, 128, 256, 512, 1024])
        // The file says its own length.
        let length = data.prefix(8).suffix(4).reduce(0) { $0 << 8 | Int($1) }
        #expect(length == data.count)
    }

    @Test func incompleteIconIsNotReused() throws {
        let data = try #require(WebAppIcon.icns(from: icon()))
        #expect(WebAppIcon.icnsContents(data.dropLast()).isEmpty)
        var truncated = Data(data.dropLast())
        // Even if the outer header matches, the last image is still incomplete.
        var length = UInt32(truncated.count).bigEndian
        withUnsafeBytes(of: &length) { truncated.replaceSubrange(4..<8, with: $0) }
        #expect(WebAppIcon.icnsContents(truncated).isEmpty)
    }

    @Test func iconFillsAFullSquareAndSetsAShapeOnWhite() {
        func solid(_ side: Int, alpha: CGFloat) -> CGImage {
            let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(NSColor.red.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            return context.makeImage()!
        }
        #expect(WebAppIcon.isOpaqueSquare(solid(180, alpha: 1)))
        #expect(!WebAppIcon.isOpaqueSquare(solid(180, alpha: 0)))
        let rendered = WebAppIcon.render(solid(180, alpha: 1), name: "A")!
        #expect(rendered.width == 1024 && rendered.height == 1024)
    }

    @Test func iconsAreRankedLargestSquareFirst() {
        let base = URL(string: "https://example.com/")!
        let favicon = WebAppIcon.Candidate(url: URL(string: "https://example.com/favicon.ico")!, size: 32, fillsSquare: false)
        let touch = WebAppIcon.Candidate(url: URL(string: "https://example.com/touch.png")!, size: 180, fillsSquare: true)
        let big = WebAppIcon.Candidate(url: URL(string: "https://example.com/512.png")!, size: 512, fillsSquare: false)
        let ranked = WebAppIcon.ranked([favicon, touch, big], origin: base)
        #expect(ranked.first == big)
        #expect(ranked[1].url == touch.url || ranked[1].url.path == "/apple-touch-icon.png")
        #expect(ranked.last == favicon)
        #expect(WebAppIcon.largestSize("16x16 192x192 48x48") == 192)
    }

    @Test func nameComesFromWhatTheSiteCallsItself() {
        let url = URL(string: "https://www.example.com/")!
        var facts = WebAppIcon.PageFacts(title: "Example Domain")
        #expect(WebAppIcon.name(facts: facts, manifestName: nil, manifestShortName: nil, url: url) == "Example Domain")
        #expect(WebAppIcon.name(facts: facts, manifestName: "Example Site", manifestShortName: "Example", url: url) == "Example")
        facts.appTitle = "Ex"
        #expect(WebAppIcon.name(facts: facts, manifestName: "Example Site", manifestShortName: "Example", url: url) == "Ex")
        #expect(WebAppIcon.name(facts: WebAppIcon.PageFacts(), manifestName: nil, manifestShortName: nil, url: url) == "example.com")
        // A title that ends in the site's name gives just that name.
        let wiki = URL(string: "https://en.wikipedia.org/wiki/Mac_(computer)")!
        #expect(WebAppIcon.name(facts: WebAppIcon.PageFacts(title: "Mac (computer) - Wikipedia"), manifestName: nil, manifestShortName: nil, url: wiki) == "Wikipedia")
        #expect(WebAppIcon.siteName(inTitle: "Inbox (3) | Fastmail", url: URL(string: "https://app.fastmail.com/")!) == "Fastmail")
        #expect(WebAppIcon.siteName(inTitle: "Pull requests · GitHub", url: URL(string: "https://github.com/pulls")!) == "GitHub")
        #expect(WebAppIcon.siteName(inTitle: "Just a page", url: wiki) == nil)
    }

    @Test func manifestIconsResolveAgainstTheManifest() {
        let json = #"{"name":"Wikipedia","short_name":"Wiki","icons":[{"src":"icons/192.png","sizes":"192x192"},{"src":"/mono.png","sizes":"512x512","purpose":"monochrome"},{"src":"https://cdn.example/m.png","sizes":"512x512","purpose":"maskable"}]}"#
        let read = WebAppIcon.manifest(Data(json.utf8), base: URL(string: "https://en.wikipedia.org/w/manifest.json")!)
        #expect(read.name == "Wikipedia")
        #expect(read.shortName == "Wiki")
        #expect(read.icons.map(\.url.absoluteString) == ["https://en.wikipedia.org/w/icons/192.png", "https://cdn.example/m.png"])
        #expect(read.icons.last?.fillsSquare == true)
    }

    /// Add to Dock fetches the manifest and icons a page names as site icons are fetched: a page on the web can't
    /// point them at this Mac; a page on this Mac gets its own (#886).
    @Test func aPageOnTheWebCantPointItsManifestAtThisMac() async throws {
        let hits = OSAllocatedUnfairLock(initialState: [String]())
        let server = try LocalPageServer { _, path in
            hits.withLock { $0.append(path) }
            return .html(#"{"name":"Local App","icons":[]}"#)
        }
        defer { server.stop() }
        let local = try await server.start()
        let manifest = local.appendingPathComponent("manifest.json")
        var facts = WebAppIcon.PageFacts(title: "Example Domain")
        facts.manifest = manifest
        facts.icons = [WebAppIcon.Candidate(url: local.appendingPathComponent("icon.png"), size: 512, fillsSquare: true)]
        let web = try #require(URL(string: "https://example.com/"))
        let fromWeb = await WebAppIconFinder.look(facts: facts, url: web)
        #expect(fromWeb.name == "Example Domain")
        #expect(fromWeb.picture == nil)
        #expect(hits.withLock { $0 }.isEmpty)

        let fromHere = await WebAppIconFinder.look(facts: facts, url: local)
        #expect(fromHere.name == "Local App")
        #expect(hits.withLock { $0 }.contains("/manifest.json"))
    }

    @Test func fileNamesAreSafe() {
        #expect(WebApps.fileName(for: "  ../Mail: Inbox/Work ", fallback: "x") == "-Mail- Inbox-Work")
        #expect(WebApps.fileName(for: "   ", fallback: "example.com") == "example.com")
        #expect(WebApps.fileName(for: String(repeating: "a", count: 100), fallback: "x").count == 60)
    }

    @Test func installsASignedAppThatReplacesItsEarlierCopy() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("Apps", isDirectory: true)
        let first = try WebAppBundle.install(spec(launcher: fakeLauncher(in: dir)), in: folder, replacing: nil)
        #expect(first.lastPathComponent == "Example.app")
        let contents = first.appendingPathComponent("Contents")
        #expect(FileManager.default.isExecutableFile(atPath: contents.appendingPathComponent("MacOS/\(WebApps.launcherName)").path))
        #expect(FileManager.default.fileExists(atPath: contents.appendingPathComponent("Resources/AppIcon.icns").path))
        #expect(WebApps.isMadeByZigzag(first, id: spec(launcher: dir).id, host: host))
        // Signed: codesign checks it whole.
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        check.arguments = ["--verify", "--strict", first.path]
        try check.run()
        check.waitUntilExit()
        #expect(check.terminationStatus == 0)
        // Renamed and installed again: one app, under its new name.
        let second = try WebAppBundle.install(spec(name: "Renamed", launcher: fakeLauncher(in: dir)), in: folder, replacing: first)
        #expect(second.lastPathComponent == "Renamed.app")
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Renamed.app"])
    }

    @Test func anotherAppWithTheSameNameIsLeftAlone() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("Apps", isDirectory: true)
        let stranger = folder.appendingPathComponent("Example.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: stranger, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: stranger.appendingPathComponent("Info.plist"))
        let made = try WebAppBundle.install(spec(launcher: fakeLauncher(in: dir)), in: folder, replacing: nil)
        #expect(made.lastPathComponent == "Example 2.app")
        #expect(try String(contentsOf: stranger.appendingPathComponent("Info.plist"), encoding: .utf8) == "mine")
    }

    // MARK: Removing

    @Test func onlyAppsZigzagMadeCountAsItsOwn() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("Apps", isDirectory: true)
        let spec = spec(launcher: fakeLauncher(in: dir))
        let made = try WebAppBundle.install(spec, in: folder, replacing: nil)
        #expect(WebApps.isMadeByZigzag(made, id: spec.id, host: host))
        // Another id, another Zigzag, not an id at all.
        #expect(!WebApps.isMadeByZigzag(made, id: "ffffffffffffffff", host: host))
        #expect(!WebApps.isMadeByZigzag(made, id: spec.id, host: "wang.zigao.zigzag.dev"))
        #expect(!WebApps.isMadeByZigzag(made, id: "../..", host: host))
        // A link to it.
        let link = dir.appendingPathComponent("Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: made)
        #expect(!WebApps.isMadeByZigzag(link, id: spec.id, host: host))
        // Zigzag itself, a plain folder, an app without the marker, one whose marker was copied into another app.
        #expect(!WebApps.isMadeByZigzag(made, id: spec.id, host: host, zigzag: made))
        #expect(!WebApps.isMadeByZigzag(dir, id: spec.id, host: host))
        #expect(!WebApps.isMadeByZigzag(Bundle.main.bundleURL, id: spec.id, host: host))
        let other = folder.appendingPathComponent("Other.app/Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        #expect(!WebApps.isMadeByZigzag(folder.appendingPathComponent("Other.app"), id: spec.id, host: host))
        try FileManager.default.copyItem(at: made.appendingPathComponent("Contents/Resources/\(WebApps.markerName)"),
                                         to: other.appendingPathComponent(WebApps.markerName))
        #expect(!WebApps.isMadeByZigzag(folder.appendingPathComponent("Other.app"), id: spec.id, host: host))
    }

    @Test func removingLeavesWhatZigzagDidntMake() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WebAppStore(file: dir.appendingPathComponent("WebApps.json"))
        // A record pointing at someone else's app: removing it only drops the record.
        let stranger = dir.appendingPathComponent("Stranger.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: stranger, withIntermediateDirectories: true)
        let id = "0123456789abcdef"
        store.save(WebApp(id: id, name: "Stranger", url: URL(string: "https://example.com/")!, profileID: profile, spaceID: UUID(),
                          bundlePath: dir.appendingPathComponent("Stranger.app").path, created: Date()))
        store.remove(id)
        #expect(store.apps.isEmpty)
        #expect(FileManager.default.fileExists(atPath: stranger.path))
        // Read back from disk.
        #expect(WebAppStore(file: dir.appendingPathComponent("WebApps.json")).apps.isEmpty)
    }

    @Test func zigzagCarriesTheLauncher() {
        #expect(FileManager.default.isExecutableFile(atPath: WebAppInstaller.launcher.path))
    }

    /// The launcher may hand its links only to an app with the recorded bundle id whose code signature is valid and,
    /// when a team is recorded, by that team (#835). Ad hoc signing is valid here; the same-user caveat stays.
    @Test func hostMustBeValidlySignedWithTheRecordedBundleID() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let spec = spec(launcher: fakeLauncher(in: dir))
        let made = try WebAppBundle.install(spec, in: dir.appendingPathComponent("Apps", isDirectory: true), replacing: nil)
        let identifier = WebApps.bundleIdentifier(host: host, id: spec.id)
        #expect(WebAppLauncher.isTrustedHost(made, identifier: identifier, team: nil))
        #expect(WebAppLauncher.team(of: made) == nil)
        #expect(!WebAppLauncher.isTrustedHost(made, identifier: host, team: nil))
        #expect(!WebAppLauncher.isTrustedHost(made, identifier: identifier, team: "432GL3WKY2"))
        #expect(!WebAppLauncher.isTrustedHost(made, identifier: "", team: nil))
        #expect(!WebAppLauncher.isTrustedHost(dir, identifier: identifier, team: nil))
        // A copy with its signature removed is not.
        let unsigned = dir.appendingPathComponent("Unsigned.app", isDirectory: true)
        try FileManager.default.copyItem(at: made, to: unsigned)
        let remove = Process()
        remove.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        remove.arguments = ["--remove-signature", unsigned.path]
        try remove.run()
        remove.waitUntilExit()
        #expect(remove.terminationStatus == 0)
        #expect(!WebAppLauncher.isTrustedHost(unsigned, identifier: identifier, team: nil))
    }

    // MARK: Installing again

    /// An app on the first space in Zigzag's list, and the app itself in `folder`, unsigned, unless it isn't `made`.
    private func installed(at url: URL, in folder: URL, icns: Data? = nil, made: Bool = true) throws -> WebApp {
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        let host = try #require(Bundle.main.bundleIdentifier)
        let app = WebApp(id: WebApps.makeID(url: url, profileID: profile), name: "Example", url: url, profileID: profile, spaceID: space,
                         bundlePath: folder.appendingPathComponent("Example.app").path, created: Date())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if made {
            let spec = WebAppBundle.Spec(id: app.id, name: app.name, url: url, host: host, hostPath: Bundle.main.bundlePath, hostTeam: nil,
                                         launcher: fakeLauncher(in: folder.deletingLastPathComponent()),
                                         icns: icns ?? WebAppIcon.icns(from: icon())!, missingHostMessage: "Gone")
            try WebAppBundle.write(spec, to: URL(fileURLWithPath: app.bundlePath, isDirectory: true))
        }
        WebAppStore.shared.save(app)
        return app
    }

    private func until(_ seconds: Double = 15, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func iconFile(of app: WebApp) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: app.bundlePath).appendingPathComponent("Contents/Resources/AppIcon.icns"))
    }

    /// Reinstall makes a new copy of an app that won't start, with the icon it has.
    @Test func reinstallKeepsTheAppsIcon() async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><title>Example</title>") }
        defer { server.stop() }
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let icns = try #require(WebAppIcon.render(nil, name: "Site", tint: .red).flatMap(WebAppIcon.icns(from:)))
        let app = try installed(at: try await server.start(), in: dir.appendingPathComponent("Apps", isDirectory: true), icns: icns)
        defer { WebAppStore.shared.remove(app.id) }
        WebAppInstaller.reinstall(app)
        #expect(await until { WebAppWindowController.controller(for: app.id) != nil })
        #expect(try iconFile(of: app) == icns)
        #expect(FileManager.default.fileExists(atPath: app.bundlePath + "/Contents/_CodeSignature"), "a new copy, signed")
    }

    /// With no usable icon left, ask the site for one again before drawing a letter.
    @Test(arguments: [false, true])
    func reinstallReplacesMissingOrDamagedIcon(bundleExists: Bool) async throws {
        let picture = SafePicturesTests.png(width: 180)
        let server = try LocalPageServer { _, path in
            path == "/apple-touch-icon.png" ? LocalPageServer.Reply(headers: ["Content-Type": "image/png"], body: picture)
                : .html("<!doctype html><title>Example</title>")
        }
        defer { server.stop() }
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        var damaged = try #require(WebAppIcon.icns(from: icon()))
        damaged[16] = 0 // Break the first PNG signature, leaving all entry headers and lengths intact.
        let app = try installed(at: try await server.start(), in: dir.appendingPathComponent("Apps", isDirectory: true),
                                icns: damaged, made: bundleExists)
        defer { WebAppStore.shared.remove(app.id) }
        WebAppInstaller.reinstall(app)
        #expect(await until { WebAppWindowController.controller(for: app.id) != nil })
        let letter = try #require(WebAppIcon.render(nil, name: app.name).flatMap(WebAppIcon.icns(from:)))
        let repaired = try iconFile(of: app)
        #expect(!WebAppIcon.icnsContents(repaired).isEmpty)
        #expect(repaired != damaged)
        #expect(repaired != letter)
    }

    /// Open waits for the small app of a window that's gone to end first; an open window's stays, and isn't waited for.
    @Test func openBringsAnOpenAppForwardAtOnce() async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><title>Example</title>") }
        defer { server.stop() }
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try installed(at: try await server.start(), in: dir.appendingPathComponent("Apps", isDirectory: true))
        defer { WebAppStore.shared.remove(app.id) }
        let saved = WebAppInstaller.isLauncherRunning
        defer { WebAppInstaller.isLauncherRunning = saved }
        WebAppInstaller.isLauncherRunning = { _ in true }
        WebAppInstaller.launch(app)
        #expect(WebAppWindowController.controller(for: app.id) == nil)
        WebAppInstaller.isLauncherRunning = { _ in false }
        #expect(await until { WebAppWindowController.controller(for: app.id) != nil })

        WebAppInstaller.isLauncherRunning = { _ in true }
        let window = try #require(WebAppWindowController.controller(for: app.id)?.window)
        window.orderOut(nil)
        #expect(!window.isVisible)
        WebAppInstaller.launch(app)
        #expect(window.isVisible)
    }

    /// After Zigzag's own restart an open app's window is back on the page it had, and its small app starting again for
    /// its Dock icon doesn't bring it forward.
    @Test func anOpenAppComesBackOnItsPageAfterARestart() async throws {
        let server = try LocalPageServer { _, path in .html("<!doctype html><title>\(path)</title>") }
        defer { server.stop() }
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try installed(at: try await server.start(), in: dir.appendingPathComponent("Apps", isDirectory: true))
        defer { WebAppStore.shared.remove(app.id) }
        let confirmed = AppDelegate.quitConfirmed
        defer { AppDelegate.quitConfirmed = confirmed }
        WebAppWindowController.show(app)
        let before = try #require(WebAppWindowController.controller(for: app.id))
        #expect(await until { before.tab.webView?.title == "/" && !before.tab.isLoading })
        let inbox = app.url.appendingPathComponent("inbox")
        before.tab.load(inbox)
        #expect(await until { before.tab.webView?.title == "/inbox" && before.tab.canGoBack })
        UpdateBackup.relaunch(restart: { _ in })
        let saved = try #require(UpdateRelaunch.take()?.webApps?.first { $0.id == app.id })
        #expect(saved.url == inbox)
        before.window?.close()
        #expect(WebAppWindowController.controller(for: app.id) == nil)

        let after = try #require(WebAppWindowController.reopen(saved))
        let window = try #require(after.window)
        #expect(window.isVisible)
        #expect(await until { after.tab.webView?.title == "/inbox" && after.tab.canGoBack })
        // The small app asks for the window as it starts; the next ask is you, from the Dock or ⌘Tab.
        window.orderOut(nil)
        let ask = WebAppLink.make(.open, id: app.id)
        WebAppStore.handle(ask)
        #expect(!window.isVisible)
        WebAppStore.handle(ask)
        #expect(window.isVisible)

        // Removed meanwhile, it stays gone.
        WebAppStore.shared.remove(app.id)
        #expect(WebAppWindowController.reopen(saved) == nil)
    }

    @Test(arguments: [false, true])
    func firstOpenAfterBackgroundLaunchFailsBringsTheRestoredWindowForward(bundleDisappears: Bool) throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try #require(URL(string: "http://127.0.0.1:9/\(UUID().uuidString)"))
        let app = try installed(at: url, in: dir.appendingPathComponent("Apps", isDirectory: true))
        defer { WebAppStore.shared.remove(app.id) }

        let running = WebAppInstaller.isLauncherRunning
        let start = WebAppInstaller.startInBackground
        defer {
            WebAppInstaller.isLauncherRunning = running
            WebAppInstaller.startInBackground = start
        }
        let bundle = URL(fileURLWithPath: app.bundlePath)
        let moved = dir.appendingPathComponent("Moved.app")
        var fail: (@MainActor () -> Void)?
        WebAppInstaller.startInBackground = { _, _, failed in fail = failed }
        WebAppInstaller.isLauncherRunning = { id in
            // The window has been restored but the launcher hasn't started yet.
            if id == app.id, bundleDisappears { try? FileManager.default.moveItem(at: bundle, to: moved) }
            return false
        }
        let saved = UpdateRelaunch.WebAppWindow(id: app.id, url: app.url, interactionState: nil)
        let restored = try #require(WebAppWindowController.reopen(saved))
        let window = try #require(restored.window)
        window.orderOut(nil)
        if bundleDisappears {
            #expect(fail == nil)
            try FileManager.default.moveItem(at: moved, to: bundle)
        } else {
            let failed = try #require(fail)
            failed()
        }
        #expect(!window.isVisible)
        WebAppStore.handle(WebAppLink.make(.open, id: app.id))
        #expect(window.isVisible)
        #expect(WebAppWindowController.controller(for: app.id) === restored)
    }

    /// An app you open may start sound on its own; back after Zigzag's own restart, it waits for you (#493).
    @Test func anAppBackAfterARestartStartsNoSoundOnItsOwn() async throws {
        let server = try LocalPageServer { _, _ in .playsOnItsOwn }
        defer { server.stop() }
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try installed(at: try await server.start(), in: dir.appendingPathComponent("Apps", isDirectory: true))
        defer { WebAppStore.shared.remove(app.id) }
        WebAppWindowController.show(app)
        let before = try #require(WebAppWindowController.controller(for: app.id))
        try #require(await until { before.tab.webView?.title == "played" }, "Initial playback: \(before.tab.webView?.title ?? "no title")")
        _ = try await before.tab.webView?.evaluateJavaScript("document.getElementById('a').pause()")
        let saved = before.savedForRelaunch
        before.window?.close()

        let after = try #require(WebAppWindowController.reopen(saved))
        try #require(await until { after.tab.webView?.title == "blocked" }, "\(after.tab.webView?.title ?? "")")
        // Loading it yourself plays as before.
        after.tab.reload()
        #expect(await until { after.tab.webView?.title == "played" }, "\(after.tab.webView?.title ?? "")")
        _ = try await after.tab.webView?.evaluateJavaScript("document.getElementById('a').pause()")
    }

    /// Open that can't open the app now says why, in words that name the app, instead of doing nothing (#875).
    @Test func openingAnAppThatCantBeOpenedSaysWhy() {
        let app = WebApp(id: "0123456789abcdef", name: "GitHub", url: URL(string: "https://github.com/")!, profileID: profile,
                         spaceID: UUID(), bundlePath: "/x.app", created: Date())
        let gone = WebAppOpenFailure.bundleGone
        #expect(gone.title(for: app) == String(localized: "Couldn’t open \(app.name)", comment: "Title of the sheet shown when an installed app can’t be opened. The placeholder is the app’s name."))
        #expect(gone.message == String(localized: "It may have been moved or deleted. Reinstall makes a new copy.", comment: "Message of the sheet shown when an installed app can’t be opened because its app is gone."))
        #expect(WebAppOpenFailure.launchFailed.message == String(localized: "It may have been moved or deleted, or it didn’t start. Reinstall makes a new copy, or Show in Finder opens the app that’s there.", comment: "Message of the sheet shown when an installed app can’t be opened because macOS couldn’t start it."))
        #expect(WebAppOpenFailure.reinstallFailed.message != gone.message)
    }
}

extension WebAppTests {
    /// Apps recovered by bundle id only count if the id is Zigzag's for that web URL on one of your profiles.
    @Test func recoveredAppsMustBeZigzagsOwn() {
        let other = UUID()
        let site = URL(string: "https://mail.example/")!
        let id = WebApps.makeID(url: site, profileID: profile)
        #expect(WebApps.profile(madeID: id, url: site, among: [other, profile]) == profile)
        #expect(WebApps.profile(madeID: id, url: site, among: [other]) == nil)
        #expect(WebApps.profile(madeID: id, url: URL(string: "https://evil.example/")!, among: [profile]) == nil)
        for text in ["file:///Applications/Calculator.app", "javascript:alert(1)", "zigzag://settings", "data:text/html,hi"] {
            let url = URL(string: text)!
            #expect(WebApps.profile(madeID: WebApps.makeID(url: url, profileID: profile), url: url, among: [profile]) == nil, "\(text)")
        }
    }
}

extension WebAppTests {
    /// Gmail's links go through google.com/url: same site, another host, so the browser gets them (#165).
    @Test func onlyTheAppsOwnHostOpensInIt() {
        let gmail = URL(string: "https://mail.google.com/mail/u/0/#inbox")!
        #expect(WebAppWindowController.newTabStaysInApp(URL(string: "https://mail.google.com/mail/u/0/#sent")!, from: gmail))
        #expect(!WebAppWindowController.newTabStaysInApp(URL(string: "https://www.google.com/url?q=https://example.com")!, from: gmail))
        #expect(!WebAppWindowController.newTabStaysInApp(URL(string: "https://example.com/")!, from: gmail))
        #expect(WebAppWindowController.newTabStaysInApp(URL(string: "https://accounts.google.com/signin")!, from: gmail))
        #expect(WebAppWindowController.newTabStaysInApp(URL(string: "https://www.figma.com/file/1")!, from: URL(string: "https://figma.com/")!))
    }
}

/// An app on a disk that isn't connected (#574): it stays listed and saved, and only one gone from a connected disk
/// leaves. The disks are made up; no real one is touched.
extension WebAppTests {
    private func record(at path: String) -> WebApp {
        WebApp(id: "0123456789abcdef", name: "Example", url: URL(string: "https://example.com/")!, profileID: profile,
               spaceID: UUID(), bundlePath: path, created: Date())
    }

    private func madeUpDisk() -> String { "/Volumes/ZigzagTestDisk-\(UUID().uuidString)" }

    @Test func anAppOnADiskThatIsntConnectedStaysListed() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("WebApps.json")
        let disk = madeUpDisk()
        let store = WebAppStore(file: file)
        store.mountedVolumes = { [] }
        store.save(record(at: "\(disk)/Applications/Zigzag Apps/Example.app"))
        #expect(store.place(of: store.apps[0], host: host) == .diskNotConnected)
        store.pruneMissing()
        #expect(store.apps.count == 1)
        #expect(WebAppStore(file: file).apps.count == 1)
    }

    @Test func anAppGoneFromAConnectedDiskLeaves() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = madeUpDisk()
        let store = WebAppStore(file: dir.appendingPathComponent("WebApps.json"))
        store.mountedVolumes = { [disk] }
        store.save(record(at: "\(disk)/Applications/Example.app"))
        #expect(store.place(of: store.apps[0], host: host) == .gone)
        store.pruneMissing()
        #expect(store.apps.isEmpty)
        // On the startup disk, too.
        store.save(record(at: dir.appendingPathComponent("Example.app").path))
        store.pruneMissing()
        #expect(store.apps.isEmpty)
    }

    @Test func aFolderLinkedToADiskThatIsntThereCounts() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = madeUpDisk()
        let link = dir.appendingPathComponent("Applications")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "\(disk)/Applications")
        let path = link.appendingPathComponent("Zigzag Apps/Example.app").path
        #expect(WebApps.volumeRoot(of: path) == disk)
        #expect(WebApps.volumeRoot(of: "\(disk)/Example.app") == disk)
        #expect(WebApps.volumeRoot(of: "/Applications/Zigzag Apps/Example.app") == nil)
        #expect(WebApps.volumeRoot(of: "/Volumes") == nil)
        let store = WebAppStore(file: dir.appendingPathComponent("WebApps.json"))
        store.mountedVolumes = { [] }
        store.save(record(at: path))
        store.pruneMissing()
        #expect(store.apps.count == 1)
    }

    @Test func connectingOrEjectingADiskUpdatesTheList() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let center = NotificationCenter()
        let store = WebAppStore(file: dir.appendingPathComponent("WebApps.json"), volumes: center)
        var heard = 0
        let token = store.changed.observe { heard += 1 }
        center.post(name: NSWorkspace.didMountNotification, object: nil)
        #expect(heard == 1)
        center.post(name: NSWorkspace.didUnmountNotification, object: nil)
        #expect(heard == 2)
        _ = token
    }
}
